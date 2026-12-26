import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/test_app.dart';

typedef _Zeilen = List<Map<String, Object?>>;

/// Liest alle Zeilen von [tabelle] in der Reihenfolge, in der sie entstanden.
Future<_Zeilen> _zeilen(AppDatenbank db, String tabelle) async => [
      for (final zeile in await db.customSelect('SELECT * FROM "$tabelle" ORDER BY rowid').get())
        zeile.data,
    ];

void main() {
  // Die Tests öffnen dieselbe Datei nacheinander mit mehreren Verbindungen.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-offen-ab'));
  tearDown(() async {
    // Eine im Hintergrund geöffnete Datenbank gibt ihre Datei erst frei, wenn
    // sie geschlossen ist.
    for (var versuch = 0;; versuch++) {
      try {
        ordner.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (versuch == 60) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  File datei() => File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  File altstand(int stand) => File('test/fixtures/schema/finanzplanung-v$stand.sqlite')
      .copySync(datei().path);

  /// Öffnet [datei] mit der Uhr [jetzt] und gibt die Datenbank geöffnet zurück.
  Future<AppDatenbank> oeffne(File datei, DateTime jetzt) async {
    final db = AppDatenbank(NativeDatabase(datei), uhr: () => jetzt);
    await db.customSelect('SELECT 1').get();
    return db;
  }

  Future<String> offenAbIn(File datei, DateTime jetzt) async {
    final db = await oeffne(datei, jetzt);
    try {
      return await db.einstellung(Einstellung.einmaligOffenAb);
    } finally {
      await db.close();
    }
  }

  test('der Tag „offen ab“ steht als letzte Einstellung und hat keine feste Vorgabe', () {
    expect(Einstellung.values.last, Einstellung.einmaligOffenAb);
    expect(Einstellung.einmaligOffenAb.schluessel, 'einmalig_offen_ab');
    expect(Einstellung.einmaligOffenAb.vorgabe, isNull);
  });

  test('davor steht das bestätigte Planjahr des Wohngelds, anfangs leer', () {
    expect(Einstellung.values[Einstellung.values.length - 2], Einstellung.wohngeldGeprueftAb);
    expect(Einstellung.wohngeldGeprueftAb.schluessel, 'wohngeld_geprueft_ab');
    expect(Einstellung.wohngeldGeprueftAb.vorgabe, '');
  });

  group('eine neue Datenbank', () {
    test('bekommt den Tag der Uhr – um 23:30 noch den Tag selbst – und das Jahr als Planjahr',
        () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 3, 15, 23, 30));
      addTearDown(db.close);

      expect(await db.einstellung(Einstellung.einmaligOffenAb), '2027-03-15');
      expect(await db.einstellung(Einstellung.planjahr), '2027');
    });

    test('kurz nach Mitternacht zählt schon der neue Tag', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 3, 16, 0, 5));
      addTearDown(db.close);

      expect(await db.einstellung(Einstellung.einmaligOffenAb), '2027-03-16');
    });

    test('das Planjahr kommt aus derselben Uhr wie der Tag „offen ab“', () async {
      // Eine Uhr, die bei jedem Blick weiterläuft – über Silvester: Läse das
      // Öffnen sie je Einstellung neu, fielen Planjahr und Tag in zwei Jahre.
      final zeiten = [DateTime(2031, 12, 31, 23, 59, 59), DateTime(2032, 1, 1, 0, 0, 1)];
      var blicke = 0;
      final db = AppDatenbank(NativeDatabase.memory(),
          uhr: () => zeiten[(blicke++).clamp(0, zeiten.length - 1)]);
      addTearDown(db.close);

      expect(await db.einstellung(Einstellung.planjahr), '2031');
      expect(await db.einstellung(Einstellung.einmaligOffenAb), '2031-12-31');
      expect(blicke, 1);
    });

    test('jede Einstellung ohne feste Vorgabe entsteht beim Öffnen', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 1, 2, 12));
      addTearDown(db.close);

      for (final e in Einstellung.values.where((e) => e.vorgabe == null)) {
        expect(await db.einstellung(e), AppDatenbank.vorgabeAmTag(e, DateTime(2027, 1, 2, 12)),
            reason: e.schluessel);
      }
    });
  });

  group('ein vorhandener Wert bleibt', () {
    test('bei jedem weiteren Öffnen mit späterer Uhr', () async {
      await (await oeffne(datei(), DateTime(2027, 3, 15, 23, 30))).close();

      expect(await offenAbIn(datei(), DateTime(2027, 4, 1, 8)), '2027-03-15');
      expect(await offenAbIn(datei(), DateTime(2028, 1, 1, 0, 1)), '2027-03-15');
    });

    for (final (name, wert) in [('ein leerer', ''), ('ein unlesbarer', '15.03.2027')]) {
      test('auch $name', () async {
        final db = await oeffne(datei(), DateTime(2027, 3, 15, 10));
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, wert);
        await db.close();

        expect(await offenAbIn(datei(), DateTime(2027, 4, 1, 8)), wert);
      });
    }
  });

  group('ein Altstand', () {
    test('im heutigen Stand bekommt den Tag der Uhr; alles andere bleibt, wie es war', () async {
      // Der Altstand bringt den Tag mit; hier fehlt er, wie in einer Datenbank
      // aus einer Version, die ihn noch nicht kannte.
      final schluessel = Einstellung.einmaligOffenAb.schluessel;
      final kopie = altstand(AppDatenbank.schema);
      final ohneTag = await oeffne(kopie, DateTime(2026, 12, 3, 10));
      final geloescht = await (ohneTag.delete(ohneTag.einstellungen)
            ..where((e) => e.schluessel.equals(schluessel)))
          .go();
      expect(geloescht, 1);
      await ohneTag.close();
      final vorher = <String, _Zeilen>{};
      final db = AppDatenbank(NativeDatabase(kopie, setup: (roh) {
        for (final tabelle in roh.select(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")) {
          final name = tabelle['name'] as String;
          vorher[name] = [
            for (final zeile in roh.select('SELECT * FROM "$name" ORDER BY rowid')) Map.of(zeile),
          ];
        }
      }), uhr: () => DateTime(2027, 1, 10, 7));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      expect(vorher['einstellungen']!.map((z) => z['schluessel']), isNot(contains(schluessel)));
      expect(await db.einstellung(Einstellung.einmaligOffenAb), '2027-01-10');
      // Nichts war umzustellen.
      expect(db.umstellung, isNull);
      expect(await db.umstellungsbericht(), isNull);
      // Die Einstellungen von vorher stehen unverändert vorn; dazu kommt nur
      // der Tag „offen ab“.
      final einstellungen = await _zeilen(db, 'einstellungen');
      expect(einstellungen.take(vorher['einstellungen']!.length), vorher['einstellungen']);
      expect(einstellungen.skip(vorher['einstellungen']!.length).map((z) => z['schluessel']),
          [schluessel]);
      // Jede andere Tabelle bleibt, wie sie war; die Parameterwerte bekommen
      // höchstens spätere Lieferungen dazu.
      for (final MapEntry(key: tabelle, value: zeilen) in vorher.entries) {
        if (tabelle == 'einstellungen') continue;
        final nachher = await _zeilen(db, tabelle);
        if (tabelle == 'parameterwerte') {
          expect(nachher.take(zeilen.length), zeilen, reason: tabelle);
        } else {
          expect(nachher, zeilen, reason: tabelle);
        }
      }
    });

    for (final stand in [14, 20, 21]) {
      test('im Stand $stand bekommt nach der Umstellung den Tag der Uhr', () async {
        final db = await oeffne(altstand(stand), DateTime(2027, 2, 3, 22, 45));
        addTearDown(db.close);

        expect(db.umstellung, isNotNull);
        expect(db.umstellung!.von, stand);
        expect(await db.einstellung(Einstellung.einmaligOffenAb), '2027-02-03');
      });
    }
  });

  group('die App öffnet ihre Datenbank mit ihrer Uhr', () {
    // Die Datenbank fragt beim Öffnen nach dem Ordner für temporäre Dateien.
    const kanal = MethodChannel('plugins.flutter.io/path_provider');

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kanal, (_) async => Directory.systemTemp.path);
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, null));

    test('eine neue Datenbank im Datenordner bekommt den Tag der Uhr der App', () async {
      final c = ProviderContainer(overrides: [
        speicherortdienstProvider.overrideWithValue(Speicherortdienst(
          standardordner: () async => ordner.path,
          umgebung: const {},
          uhr: () => DateTime(2031, 5, 6, 23, 50),
        )),
        uhrProvider.overrideWithValue(() => DateTime(2031, 5, 6, 23, 50)),
      ]);
      addTearDown(c.dispose);

      final db = c.read(datenbankProvider);
      expect(await db.einstellung(Einstellung.einmaligOffenAb), '2031-05-06');
      expect(await db.einstellung(Einstellung.planjahr), '2031');
    });

    testWidgets('in Oberflächentests gilt die Uhr des Tests', (tester) async {
      final db = await starteApp(tester);

      expect(await tester.runAsync(() => db.einstellung(Einstellung.einmaligOffenAb)),
          '2026-12-03');
      await beendeApp(tester);
    });
  });

  group('vorgabeAmTag', () {
    test('nennt beim Tag „offen ab“ den Kalendertag, auch spät am Abend', () {
      expect(AppDatenbank.vorgabeAmTag(Einstellung.einmaligOffenAb, DateTime(2027, 1, 2)),
          '2027-01-02');
      expect(AppDatenbank.vorgabeAmTag(Einstellung.einmaligOffenAb, DateTime(2027, 1, 2, 23, 30)),
          '2027-01-02');
      expect(AppDatenbank.vorgabeAmTag(Einstellung.einmaligOffenAb, DateTime(812, 11, 9)),
          '0812-11-09');
    });

    test('nennt beim Planjahr das Jahr', () {
      expect(AppDatenbank.vorgabeAmTag(Einstellung.planjahr, DateTime(2027, 1, 2)), '2027');
      expect(AppDatenbank.vorgabeAmTag(Einstellung.planjahr, DateTime(2027, 12, 31, 23, 59)),
          '2027');
    });

    test('wirft bei einer Einstellung mit fester Vorgabe', () {
      expect(
        () => AppDatenbank.vorgabeAmTag(Einstellung.anfangssaldo, DateTime(2027, 1, 2)),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('anfangssaldo'))),
      );
      for (final e in Einstellung.values.where((e) => e.vorgabe != null)) {
        expect(() => AppDatenbank.vorgabeAmTag(e, DateTime(2027, 1, 2)), throwsStateError,
            reason: e.schluessel);
      }
    });
  });
}
