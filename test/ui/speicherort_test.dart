import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/einstellungen/ordnerwahl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Ob der Hauptbutton [text] des Dialogs bedienbar ist.
bool _bereit(WidgetTester tester, String text) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, text)).onPressed != null;

void main() {
  // Die Tests öffnen neben der App-Datenbank die Dateien in den Ordnern.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory wurzel;
  late String standard;
  late String ziel;

  String pfad(String ordner, String name) => '$ordner${Platform.pathSeparator}$name';

  Speicherortdienst dienst({Map<String, String> umgebung = const {}}) => Speicherortdienst(
        standardordner: () async => standard,
        umgebung: umgebung,
        uhr: () => DateTime(2026, 12, 3, 9, 30),
      );

  /// Legt in [ordner] eine Datenbank der App mit dem Planjahr [planjahr] an.
  Future<void> legeDatenbankAn(WidgetTester tester, String ordner, String planjahr) =>
      tester.runAsync(() async {
        Directory(ordner).createSync(recursive: true);
        final db = AppDatenbank(NativeDatabase(File(pfad(ordner, datenbankdatei))));
        await db.setzeEinstellung(Einstellung.planjahr, planjahr);
        await db.close();
      });

  Future<String?> planjahrIn(WidgetTester tester, String datei) => tester.runAsync(() async {
        final db = AppDatenbank(NativeDatabase(File(datei)));
        try {
          return await db.einstellung(Einstellung.planjahr);
        } finally {
          await db.close();
        }
      });

  Future<void> starte(
    WidgetTester tester, {
    String? gewaehlt,
    Map<String, String> umgebung = const {},
  }) =>
      starteApp(
        tester,
        vorbereiten: ladeMappe,
        speicherort: dienst(umgebung: umgebung),
        ueberschreiben: [ordnerwahlProvider.overrideWithValue(() async => gewaehlt)],
      );

  Future<void> oeffneDialog(WidgetTester tester) async {
    await _tippe(tester, find.text('Einstellungen'));
    await _tippe(tester, find.text('Speicherort der Daten'));
  }

  setUp(() {
    wurzel = Directory.systemTemp.createTempSync('finanzplanung_speicherort_ui');
    standard = pfad(wurzel.path, 'standard');
    ziel = pfad(wurzel.path, 'ziel');
    Directory(standard).createSync();
  });
  tearDown(() => wurzel.deleteSync(recursive: true));

  test('ein gewählter Ordner steht da wie im Explorer', () {
    // Windows liefert den Ordner mit Trennzeichen am Ende.
    Uri gewaehlt(String ordner) => Uri.directory(ordner, windows: true);
    String pfadVon(String ordner) => ordnerpfad(gewaehlt(ordner), windows: true);
    expect(gewaehlt(r'D:\Finanzdaten').toFilePath(windows: true), r'D:\Finanzdaten\');
    expect(pfadVon(r'D:\Finanzdaten'), r'D:\Finanzdaten');
    expect(pfadVon(r'D:\Meine Daten\Finanzen\'), r'D:\Meine Daten\Finanzen');
    expect(pfadVon(r'D:\'), r'D:\');
    expect(pfadVon(r'\\nas\freigabe\Finanzen'), r'\\nas\freigabe\Finanzen');
  });

  testWidgets('die Daten ziehen in einen leeren Ordner um und wieder zurück', (tester) async {
    File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).writeAsStringSync('Archiv 2025');
    await starte(tester, gewaehlt: ziel);

    await _tippe(tester, find.text('Einstellungen'));
    expect(find.text(standard), findsOneWidget);
    expect(find.text('Standardordner'), findsOneWidget);

    await _tippe(tester, find.text('Speicherort der Daten'));
    expect(find.text('Aktueller Ordner · Standardordner'), findsOneWidget);
    expect(find.text('Standardordner verwenden'), findsNothing);
    expect(_bereit(tester, 'Umziehen'), isFalse);

    await _tippe(tester, find.text('Ordner wählen …'));
    expect(find.text('Neuer Ordner'), findsOneWidget);
    expect(find.text(ziel), findsOneWidget);
    expect(
      find.text('Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert: die '
          'Datenbank und 1 Jahresarchiv. Die bisherigen Dateien bleiben am alten Ort liegen.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Umziehen'));

    expect(find.text('Neuer Ordner'), findsNothing);
    expect(
      find.text('Deine Daten liegen jetzt in $ziel. Die bisherigen Dateien sind am alten Ort '
          'geblieben.'),
      findsOneWidget,
    );
    expect(find.text(ziel), findsOneWidget);
    expect(find.text('Eigener Ordner'), findsOneWidget);
    expect(File(pfad(standard, merkdatei)).readAsStringSync(), ziel);
    expect(await planjahrIn(tester, pfad(ziel, datenbankdatei)), '2026');
    expect(File(pfad(ziel, 'finanzplanung-archiv-2025.sqlite')).readAsStringSync(), 'Archiv 2025');
    expect(File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).existsSync(), isTrue);

    // Zurück in den Standardordner.
    await _tippe(tester, find.text('Speicherort der Daten'));
    expect(find.text('Aktueller Ordner · Eigener Ordner'), findsOneWidget);
    await _tippe(tester, find.text('Standardordner verwenden'));
    expect(find.text(standard), findsOneWidget);
    await _tippe(tester, find.text('Umziehen'));
    expect(find.text('Standardordner'), findsOneWidget);
    expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);
    expect(await planjahrIn(tester, pfad(standard, datenbankdatei)), '2026');
    // Am alten Ort wird nichts gelöscht.
    expect(File(pfad(ziel, datenbankdatei)).existsSync(), isTrue);
    await beendeApp(tester);
  });

  testWidgets('liegt im Ordner schon eine Datenbank, entscheidet der Nutzer', (tester) async {
    await legeDatenbankAn(tester, ziel, '2020');
    await starte(tester, gewaehlt: ziel);
    await oeffneDialog(tester);
    await _tippe(tester, find.text('Ordner wählen …'));

    expect(
      find.textContaining('In diesem Ordner liegt schon eine Datenbank der App, zuletzt '
          'geändert am '),
      findsOneWidget,
    );
    expect(_bereit(tester, 'Umziehen'), isFalse);

    await _tippe(tester, find.text('Durch meine jetzigen Daten ersetzen'));
    expect(
      find.text('Die vorhandene Datei wird nicht gelöscht, sondern in '
          'finanzplanung-ersetzt-2026-12-03.sqlite umbenannt.'),
      findsOneWidget,
    );
    expect(_bereit(tester, 'Umziehen'), isTrue);

    await _tippe(tester, find.text('Diese Datenbank verwenden'));
    expect(find.text('Umziehen'), findsNothing);
    await _tippe(tester, find.text('Verwenden'));

    expect(find.text('Die App arbeitet jetzt mit den Daten in $ziel.'), findsOneWidget);
    expect(find.text('Eigener Ordner'), findsOneWidget);
    expect(File(pfad(standard, merkdatei)).readAsStringSync(), ziel);
    // Die Datenbank im Ordner bleibt, wie sie war.
    expect(Directory(ziel).listSync(), hasLength(1));
    expect(await planjahrIn(tester, pfad(ziel, datenbankdatei)), '2020');
    await beendeApp(tester);
  });

  testWidgets('„ersetzen“ legt die vorhandene Datenbank unter anderem Namen ab', (tester) async {
    await legeDatenbankAn(tester, ziel, '2020');
    await starte(tester, gewaehlt: ziel);
    await oeffneDialog(tester);
    await _tippe(tester, find.text('Ordner wählen …'));
    await _tippe(tester, find.text('Durch meine jetzigen Daten ersetzen'));
    await _tippe(tester, find.text('Umziehen'));

    expect(find.text('Eigener Ordner'), findsOneWidget);
    expect(await planjahrIn(tester, pfad(ziel, datenbankdatei)), '2026');
    expect(
      await planjahrIn(tester, pfad(ziel, 'finanzplanung-ersetzt-2026-12-03.sqlite')),
      '2020',
    );
    await beendeApp(tester);
  });

  testWidgets('ungeeignete Ordner lassen sich nicht übernehmen', (tester) async {
    Directory(ziel).createSync();
    File(pfad(ziel, datenbankdatei)).writeAsStringSync('Das ist keine Datenbank. ' * 8);
    await starte(tester, gewaehlt: ziel);
    await oeffneDialog(tester);
    await _tippe(tester, find.text('Ordner wählen …'));

    expect(
      find.text('Die Datei finanzplanung.sqlite in diesem Ordner ist keine Datenbank der App. '
          'Wähle einen anderen Ordner.'),
      findsOneWidget,
    );
    expect(_bereit(tester, 'Umziehen'), isFalse);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Standardordner'), findsOneWidget);
    expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);
    await beendeApp(tester);
  });

  testWidgets('ein fest vorgegebener Ordner lässt sich nicht ändern', (tester) async {
    await starte(tester, umgebung: {datenordnerVariable: ziel});
    await _tippe(tester, find.text('Einstellungen'));
    expect(find.text('Fest vorgegeben'), findsOneWidget);
    expect(find.text(ziel), findsOneWidget);

    await _tippe(tester, find.text('Speicherort der Daten'));
    expect(find.text('Aktueller Ordner · Fest vorgegeben'), findsOneWidget);
    expect(
      find.text('Der Ordner ist über die Umgebungsvariable FINANZPLANUNG_DATEN festgelegt und '
          'lässt sich hier nicht ändern.'),
      findsOneWidget,
    );
    expect(find.text('Ordner wählen …'), findsNothing);
    expect(_bereit(tester, 'Umziehen'), isFalse);
    await beendeApp(tester);
  });

  group('Datenbank nicht gefunden', () {
    late String anderer;

    setUp(() {
      anderer = pfad(wurzel.path, 'anderer');
      Directory(anderer).createSync();
      // Der gewählte Ordner ist nicht erreichbar – etwa ein getrenntes Laufwerk.
      File(pfad(standard, merkdatei)).writeAsStringSync(ziel);
    });

    testWidgets('die App startet nicht mit leeren Daten, sondern fragt nach', (tester) async {
      await starte(tester, gewaehlt: anderer);

      expect(find.text('Die Datenbank wurde nicht gefunden'), findsOneWidget);
      expect(find.text(ziel), findsOneWidget);
      expect(find.text('Dashboard'), findsNothing);

      await _tippe(tester, find.text('Erneut versuchen'));
      expect(find.text('Die Datenbank ist weiterhin nicht zu finden.'), findsOneWidget);

      await _tippe(tester, find.text('Anderen Ordner wählen …'));
      expect(find.text('Im Ordner $anderer liegt keine Datenbank der App.'), findsOneWidget);
      expect(File(pfad(standard, merkdatei)).readAsStringSync(), ziel);
      expect(Directory(ziel).existsSync(), isFalse);

      await _tippe(tester, find.text('Standardordner verwenden'));
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);
      await beendeApp(tester);
    });

    testWidgets('ist das Laufwerk wieder da, startet „Erneut versuchen“ die App', (tester) async {
      await starte(tester);
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsOneWidget);

      await legeDatenbankAn(tester, ziel, '2026');
      await _tippe(tester, find.text('Erneut versuchen'));
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(File(pfad(standard, merkdatei)).readAsStringSync(), ziel);
      await beendeApp(tester);
    });

    testWidgets('ein anderer Ordner mit Datenbank lässt die App starten', (tester) async {
      await legeDatenbankAn(tester, anderer, '2026');
      await starte(tester, gewaehlt: anderer);

      await _tippe(tester, find.text('Anderen Ordner wählen …'));
      expect(find.text('Dashboard'), findsWidgets);
      expect(File(pfad(standard, merkdatei)).readAsStringSync(), anderer);
      await beendeApp(tester);
    });
  });
}
