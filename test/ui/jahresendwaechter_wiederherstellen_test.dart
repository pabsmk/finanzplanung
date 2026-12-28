import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/vermoegen/jahresendwaechter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Das Zusammenspiel von Wiederherstellen und Jahresendwächter mit echten
/// Dateien: Die zurückgeholte Sicherung stammt aus der Zeit vor dem Update und
/// wird beim Öffnen umgestellt. Der Wächter bleibt dabei eingehängt.
void main() {
  // Der Test öffnet dieselbe Datei nacheinander mit mehreren Datenbanken.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Die Datenbank fragt beim Öffnen nach dem Ordner für temporäre Dateien.
  const kanal = MethodChannel('plugins.flutter.io/path_provider');

  final jetzt = DateTime(2027, 1, 3, 9, 30);

  late Directory wurzel;
  late String standard;

  String pfad(String ordner, String name) => '$ordner${Platform.pathSeparator}$name';

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, (_) async => Directory.systemTemp.path);
    wurzel = Directory.systemTemp.createTempSync('finanzplanung_jahresendwaechter');
    standard = pfad(wurzel.path, 'standard');
    Directory(standard).createSync();
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, null);
    // Eine im Hintergrund geöffnete Datenbank gibt ihre Datei erst frei, wenn
    // sie geschlossen ist.
    for (var versuch = 0;; versuch++) {
      try {
        wurzel.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (versuch == 60) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  /// Lässt Dateien, Hintergrund und Bildaufbau abwechselnd laufen, bis
  /// [erfuellt] zutrifft.
  Future<void> bis(WidgetTester tester, Future<bool> Function() erfuellt) async {
    final uhr = Stopwatch()..start();
    while (!(await tester.runAsync(erfuellt))!) {
      if (uhr.elapsed >= const Duration(seconds: 20)) {
        fail('Darauf hat der Test vergeblich gewartet.');
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets(
      'eine Sicherung aus der Zeit vor dem Update im Januar zurückgeholt: Die Prüfung nach '
      'der Umstellung bleibt ohne Befund, danach entsteht der Stand zum 31.12.',
      (tester) async {
    final hauptdatei = pfad(standard, datenbankdatei);
    final sicherung = pfad(standard, 'finanzplanung-vor-update-schema15-2026-12-01.sqlite');
    await tester.runAsync(() async {
      // Die Datenbank von heute: Der Stand zum 31.12. ist schon festgehalten.
      final db = AppDatenbank(NativeDatabase(File(hauptdatei)));
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      await db.close();
      // Die Sicherung: Planjahr 2026, Positionen, Kredite, Sparziele und elf
      // Monatsstände bis November – den Merker gibt es darin noch nicht.
      File('test/fixtures/schema/finanzplanung-v15.sqlite').copySync(sicherung);
    });

    final c = ProviderContainer(
      overrides: [
        speicherortdienstProvider.overrideWithValue(Speicherortdienst(
          standardordner: () async => standard,
          umgebung: const {},
          uhr: () => jetzt,
        )),
        uhrProvider.overrideWithValue(() => jetzt),
        stichtagProvider.overrideWithValue(DateTime.utc(2027, 1, 3)),
      ],
    );
    addTearDown(c.dispose);
    // Wie die Startprüfung der App hält das den Start am Leben.
    final start = (await tester.runAsync(() async => c.listen(datenbankstartProvider, (_, _) {})))!;
    addTearDown(start.close);
    await bis(tester, () async => start.read().hasValue);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const Jahresendwaechter(child: SizedBox()),
    ));

    await tester.runAsync(() async {
      final gesichert = c.read(sicherungsdienstProvider).beschreibe(sicherung)!;
      await c.read(sicherungslaufProvider.notifier).stelleWiederHer(gesichert);
    });
    await bis(tester, () async => !start.read().isLoading);

    final bericht = start.read().requireValue.bericht!;
    expect((bericht.von, bericht.nach), (15, AppDatenbank.schema));
    expect(bericht.pruefung!.abweichungen, isEmpty);
    expect(bericht.pruefung!.inOrdnung, isTrue);
    expect(start.read().requireValue.befund, isFalse);
    expect(c.read(sitzungsbefundProvider).gefunden, isFalse);

    // Danach hält der Wächter den Stand zum 31.12. fest.
    final db = c.read(datenbankProvider);
    Future<List<VermoegensstandZeile>> dezember() => (db.select(db.vermoegensstaende)
          ..where((s) => s.monat.equalsValue(DateTime.utc(2026, 12, 31))))
        .get();
    await bis(tester, () async => (await dezember()).isNotEmpty);
    await bis(
      tester,
      () async => await db.einstellung(Einstellung.jahresendstandJahr) == '2026',
    );
    final s = (await tester.runAsync(dezember))!.single;
    expect(s.automatischAm, DateTime.utc(2027, 1, 3));
    expect((await tester.runAsync(() => db.select(db.vermoegensstaende).get()))!, hasLength(12));

    await tester.pumpWidget(const SizedBox());
  });
}
