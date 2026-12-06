import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/app/system.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/app/version.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/ui/einstellungen/ordnerwahl.dart';
import 'package:finanzplanung/ui/einstellungen/sicherungen_dialog.dart';
import 'package:finanzplanung/ui/einstellungen/sicherungswaechter.dart';
import 'package:finanzplanung/ui/einstellungen/speicherort_dialog.dart';
import 'package:finanzplanung/ui/hilfe/update_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/aktualisierung_test.dart' show githubAntwort;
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

/// Eine Suche nach Updates, die erst endet, wenn der Test es will.
class _WartendeSuche extends TestAktualisierung {
  _WartendeSuche({super.angebot});

  final fertig = Completer<void>();

  @override
  Future<Veroeffentlichung?> neueste() async {
    await fertig.future;
    return super.neueste();
  }
}

const _gesichert = 'finanzplanung-sicherung-2026-12-02-195500.sqlite';

/// Die Sicherung [_gesichert] in [ordner], wie der Sicherungsdienst sie
/// beschreibt.
Sicherung _sicherungIn(String ordner) => Sicherung(
      pfad: '$ordner${Platform.pathSeparator}$_gesichert',
      art: Dateiart.sicherung,
      zeitpunkt: DateTime(2026, 12, 2, 19, 55),
      groesse: 204800,
      stand: AppDatenbank.schema,
    );

/// Ein Sicherungslauf, der beim Zurückholen nur die Datei der Datenbank
/// anlegt – wie ein gelungener Tausch.
class _LegtZurueck extends Sicherungslauf {
  _LegtZurueck(this.datei);

  final String datei;
  final geholt = <String>[];

  @override
  Future<Sicherung?> stelleWiederHer(Sicherung s) async {
    geholt.add(s.name);
    File(datei).createSync();
    // Wie nach einem echten Tausch öffnet die App die Datenbank neu.
    ref
      ..invalidate(speicherortProvider)
      ..invalidate(datenbankProvider)
      ..invalidate(datenbankstartProvider);
    return null;
  }
}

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

  /// [gewaehlt] ist der Ordner, den die Ordnerwahl liefert; [wahl] nennt ihn
  /// stattdessen bei jedem Aufruf neu.
  Future<void> starte(
    WidgetTester tester, {
    String? gewaehlt,
    String? Function()? wahl,
    Map<String, String> umgebung = const {},
    Aktualisierungsdienst? aktualisierung,
    Sicherungsdienst? sicherung,
    List<Override> ueberschreiben = const [],
  }) =>
      starteApp(
        tester,
        vorbereiten: ladeMappe,
        speicherort: dienst(umgebung: umgebung),
        aktualisierung: aktualisierung,
        sicherung: sicherung,
        ueberschreiben: [
          ordnerwahlProvider.overrideWithValue(() async => wahl == null ? gewaehlt : wahl()),
          ...ueberschreiben,
        ],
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

  testWidgets('der Dialog nennt, was mit umzieht – auch Sicherungen und Kopien vor Updates',
      (tester) async {
    const kopie = 'finanzplanung-vor-update-schema14-2026-12-01.sqlite';
    await starte(tester, gewaehlt: ziel);
    await oeffneDialog(tester);
    expect(
      find.text('In diesem Ordner liegt die Datenbank der App: die Datei finanzplanung.sqlite '
          'samt Sicherungen, Jahresarchiven und Kopien vor Updates und Wiederherstellungen.'),
      findsOneWidget,
    );

    // Ohne Archive und Kopien zieht nur die Datenbank um.
    await _tippe(tester, find.text('Ordner wählen …'));
    expect(
      find.text('Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert. Die '
          'bisherige Datei bleibt am alten Ort liegen.'),
      findsOneWidget,
    );

    File(pfad(standard, kopie)).writeAsStringSync('Stand 14');
    await _tippe(tester, find.text('Ordner wählen …'));
    expect(
      find.text('Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert: die '
          'Datenbank und 1 Kopie vor Updates. Die bisherigen Dateien bleiben am alten Ort '
          'liegen.'),
      findsOneWidget,
    );

    File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).writeAsStringSync('Archiv 2025');
    await _tippe(tester, find.text('Ordner wählen …'));
    expect(
      find.text('Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert: die '
          'Datenbank, 1 Jahresarchiv und 1 Kopie vor Updates. Die bisherigen Dateien bleiben '
          'am alten Ort liegen.'),
      findsOneWidget,
    );

    File(pfad(standard, 'finanzplanung-archiv-2024.sqlite')).writeAsStringSync('Archiv 2024');
    File(pfad(standard, kopie.replaceFirst('-01.', '-02.'))).writeAsStringSync('Stand 14');
    await _tippe(tester, find.text('Ordner wählen …'));
    expect(
      find.text('Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert: die '
          'Datenbank, 2 Jahresarchive und 2 Kopien vor Updates. Die bisherigen Dateien bleiben '
          'am alten Ort liegen.'),
      findsOneWidget,
    );

    const gesichert = 'finanzplanung-sicherung-2026-12-02-081200.sqlite';
    for (final name in [gesichert, gesichert.replaceFirst('-02-', '-03-')]) {
      File(pfad(standard, name)).writeAsStringSync('Sicherung');
    }
    File(pfad(standard, 'finanzplanung-vor-wiederherstellung-2026-12-02-190000.sqlite'))
        .writeAsStringSync('Stand von eben');
    File(pfad(standard, 'finanzplanung-jahresende-2025.sqlite')).writeAsStringSync('Jahresende');
    await _tippe(tester, find.text('Ordner wählen …'));
    expect(
      find.text('Dort liegt noch keine Datenbank. Deine Daten werden hineinkopiert: die '
          'Datenbank, 2 Jahresarchive, 1 Stand zum Jahresende, 2 Sicherungen, 2 Kopien vor '
          'Updates und 1 Stand vor einer Wiederherstellung. Die bisherigen Dateien bleiben am '
          'alten Ort liegen.'),
      findsOneWidget,
    );

    await _tippe(tester, find.text('Umziehen'));
    expect(find.text('Eigener Ordner'), findsOneWidget);
    expect(File(pfad(ziel, kopie)).readAsStringSync(), 'Stand 14');
    expect(File(pfad(ziel, 'finanzplanung-archiv-2025.sqlite')).existsSync(), isTrue);
    expect(File(pfad(ziel, gesichert)).readAsStringSync(), 'Sicherung');
    expect(
      File(pfad(ziel, 'finanzplanung-jahresende-2025.sqlite')).readAsStringSync(),
      'Jahresende',
    );
    // Am alten Ort bleibt alles liegen.
    expect(File(pfad(standard, kopie)).existsSync(), isTrue);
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

  testWidgets('nach dem Wechsel prüft die App die Datenbank am neuen Ort sofort', (tester) async {
    await legeDatenbankAn(tester, ziel, '2020');
    final sicherung = TestSicherung(datei: pfad(standard, datenbankdatei))..heil = false;
    await starte(tester, gewaehlt: ziel, sicherung: sicherung);
    final lauf = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    // Der erste Lauf des Tages findet Schäden an der bisherigen Datei.
    await tester.pump(Sicherungswaechter.wartezeit);
    await tester.pumpAndSettle();
    expect(lauf.read(sicherungslaufProvider).beschaedigt, isTrue);
    expect(sicherung.aufrufe, ['prüfe gründlich']);

    // Die Datei am neuen Ort ist heil – das gilt, ohne dass eine Stunde vergeht.
    sicherung.heil = true;
    await oeffneDialog(tester);
    await _tippe(tester, find.text('Ordner wählen …'));
    await _tippe(tester, find.text('Diese Datenbank verwenden'));
    await _tippe(tester, find.text('Verwenden'));

    expect(find.text('Die App arbeitet jetzt mit den Daten in $ziel.'), findsOneWidget);
    expect(lauf.read(sicherungslaufProvider).beschaedigt, isFalse);
    expect(
      sicherung.aufrufe,
      ['prüfe gründlich', 'prüfe gründlich', 'sichere', 'räume $standard auf, 14 bleiben'],
    );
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
      // Ohne Sicherungen im Ordner gibt es nichts zurückzuholen.
      expect(find.text('Sicherung wiederherstellen …'), findsNothing);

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

    testWidgets('liegen im gewählten Ordner Sicherungen, lässt sich eine zurückholen',
        (tester) async {
      Directory(ziel).createSync();
      File(pfad(ziel, _gesichert)).writeAsStringSync('Sicherung');
      await starte(tester, sicherung: TestSicherung(vorhanden: [_sicherungIn(ziel)]));

      expect(find.text('Im gewählten Ordner liegt keine Datei finanzplanung.sqlite. Ist das '
          'Laufwerk oder der Cloud-Ordner verbunden?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Sicherung wiederherstellen …'));
      expect(find.byType(SicherungenDialog), findsOneWidget);
      expect(find.text('Gestern, 19:55 Uhr'), findsOneWidget);
      expect(find.text('Jetzt sichern'), findsNothing);
      await _tippe(tester, find.text('Schließen'));
      expect(find.text('Anderen Ordner wählen …'), findsOneWidget);
      expect(find.text('Standardordner verwenden'), findsOneWidget);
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

  group('keine leere Datenbank, solange Sicherungen da sind', () {
    testWidgets('beim ersten Start im leeren Standardordner beginnt die App einfach',
        (tester) async {
      await starte(tester);
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      await beendeApp(tester);
    });

    testWidgets('liegen im Standardordner nur Sicherungen, fragt die App nach', (tester) async {
      File(pfad(standard, _gesichert)).writeAsStringSync('Sicherung');
      await starte(tester, sicherung: TestSicherung(vorhanden: [_sicherungIn(standard)]));

      expect(find.text('Die Datenbank wurde nicht gefunden'), findsOneWidget);
      expect(
        find.text('Im Datenordner liegt keine Datei finanzplanung.sqlite, aber es gibt dort '
            'Sicherungen. Vielleicht wurde die Datei verschoben oder gelöscht.'),
        findsOneWidget,
      );
      expect(find.text('Datenordner · ${speicherortquelleText(Speicherortquelle.standard)}'),
          findsOneWidget);
      expect(find.text(standard), findsOneWidget);
      expect(find.text('Dashboard'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Sicherung wiederherstellen …'), findsOneWidget);

      await _tippe(tester, find.text('Sicherung wiederherstellen …'));
      expect(find.byType(SicherungenDialog), findsOneWidget);
      expect(find.text('Gestern, 19:55 Uhr'), findsOneWidget);
      expect(find.text('Aus Datei wiederherstellen …'), findsOneWidget);
      expect(find.text('Jetzt sichern'), findsNothing);
      expect(find.text('Aufheben'), findsNothing);
      await _tippe(tester, find.text('Schließen'));

      await _tippe(tester, find.text('Erneut versuchen'));
      expect(find.text('Die Datenbank ist weiterhin nicht zu finden.'), findsOneWidget);
      expect(File(pfad(standard, datenbankdatei)).existsSync(), isFalse);

      // Bewusst neu beginnen geht – ohne Rückfrage.
      await _tippe(tester, find.text('Leere Datenbank anlegen'));
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(File(pfad(standard, datenbankdatei)).lengthSync(), 0);
      expect(File(pfad(standard, _gesichert)).existsSync(), isTrue);
      await beendeApp(tester);
    });

    testWidgets('gelingt das Zurückholen, startet die App mit dem Stand', (tester) async {
      File(pfad(standard, _gesichert)).writeAsStringSync('Sicherung');
      final lauf = _LegtZurueck(pfad(standard, datenbankdatei));
      await starte(
        tester,
        sicherung: TestSicherung(vorhanden: [_sicherungIn(standard)]),
        ueberschreiben: [sicherungslaufProvider.overrideWith(() => lauf)],
      );

      await _tippe(tester, find.text('Sicherung wiederherstellen …'));
      await _tippe(tester, find.text('Wiederherstellen …'));
      expect(find.text('Sicherung wiederherstellen?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Wiederherstellen'));

      expect(lauf.geholt, [_gesichert]);
      expect(find.text('Die Datenbank wurde nicht gefunden'), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(find.text('Stand vom 02.12.2026, 19:55 Uhr wiederhergestellt.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('auch im vorgegebenen Ordner', (tester) async {
      final fest = pfad(wurzel.path, 'fest');
      Directory(fest).createSync();
      File(pfad(fest, _gesichert)).writeAsStringSync('Sicherung');
      await starte(tester, umgebung: {datenordnerVariable: fest});

      expect(find.text('Die Datenbank wurde nicht gefunden'), findsOneWidget);
      expect(find.text('Datenordner · ${speicherortquelleText(Speicherortquelle.umgebung)}'),
          findsOneWidget);
      expect(find.text('Leere Datenbank anlegen'), findsOneWidget);
      expect(find.text('Anderen Ordner wählen …'), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Datenbank aus einer neueren Version', () {
    const titel = 'Die Datenbank stammt aus einer neueren Version';
    const keineNeuere = 'Es ist keine neuere Version veröffentlicht. Öffne die Datenbank mit '
        'der Version der App, mit der du zuletzt gearbeitet hast.';

    /// Die laufende App gilt als 1.0.0 – so bleibt 1.1.0 ein Update, gleich
    /// welche Version das Projekt inzwischen trägt.
    final laufend = installierteVersionProvider.overrideWithValue(const Versionsnummer(1, 0, 0));

    /// Version 1.1.0, wie GitHub sie meldet.
    Veroeffentlichung neu({bool mitInstaller = true}) => Veroeffentlichung.ausGithub(
          githubAntwort(anhaenge: mitInstaller ? null : const []),
        )!;

    /// Legt in [ordner] eine Datenbank an, deren Kopf einen Stand nennt, den
    /// diese Version der App noch nicht kennt.
    Future<void> legeNeuereAn(WidgetTester tester, String ordner) async {
      await legeDatenbankAn(tester, ordner, '2026');
      final datei = File(pfad(ordner, datenbankdatei));
      final bytes = datei.readAsBytesSync();
      bytes.setRange(60, 64, [0, 0, 0, AppDatenbank.schema + 1]);
      datei.writeAsBytesSync(bytes);
    }

    testWidgets('die App öffnet sie nicht, sondern verweist auf das Update', (tester) async {
      await legeNeuereAn(tester, standard);
      final suche = TestAktualisierung();
      await starte(tester, aktualisierung: suche);

      expect(find.text(titel), findsOneWidget);
      expect(
        find.text('Sie wurde zuletzt mit einer neueren Version der App geöffnet. Diese '
            'Version ($appVersion) öffnet sie nicht, damit dabei nichts verloren geht.'),
        findsOneWidget,
      );
      expect(find.text('Datenordner · Standardordner'), findsOneWidget);
      expect(find.text(standard), findsOneWidget);
      expect(
        find.text('Mit der neuesten Version der App geht es weiter – deine Daten bleiben, '
            'wie sie sind.'),
        findsOneWidget,
      );
      expect(find.text('Dashboard'), findsNothing);
      // Gesucht wird erst auf Wunsch.
      expect(suche.suchen, 0);
      expect(_bereit(tester, 'Nach Update suchen'), isTrue);
      expect(find.widgetWithText(OutlinedButton, 'Anderen Ordner wählen …'), findsOneWidget);
      // Der Standardordner ist schon der Datenordner.
      expect(find.text('Standardordner verwenden'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Suche findet das Update, und es lässt sich gleich einspielen',
        (tester) async {
      await legeNeuereAn(tester, standard);
      final suche = _WartendeSuche(angebot: neu());
      await starte(tester, aktualisierung: suche, ueberschreiben: [laufend]);

      await tester.tap(find.text('Nach Update suchen'));
      await tester.pump();
      expect(_bereit(tester, 'Suche läuft …'), isFalse);
      expect(find.text('Nach Update suchen'), findsNothing);

      suche.fertig.complete();
      await tester.pumpAndSettle();
      expect(suche.suchen, 1);
      expect(find.text('Version 1.1.0 ist verfügbar.'), findsOneWidget);
      expect(find.text('Nach Update suchen'), findsNothing);
      expect(_bereit(tester, 'Update installieren …'), isTrue);
      expect(find.text(titel), findsOneWidget);

      await _tippe(tester, find.text('Update installieren …'));
      expect(find.byType(UpdateDialog), findsOneWidget);
      expect(find.text('Update auf Version 1.1.0'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.byType(UpdateDialog), findsNothing);
      expect(find.text(titel), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Installationsprogramm führt das Update in den Browser', (tester) async {
      await legeNeuereAn(tester, standard);
      final adressen = <String>[];
      await starte(
        tester,
        aktualisierung: TestAktualisierung(angebot: neu(mitInstaller: false)),
        ueberschreiben: [
          laufend,
          adresseOeffnenProvider.overrideWithValue((adresse) async => adressen.add(adresse)),
        ],
      );

      await _tippe(tester, find.text('Nach Update suchen'));
      expect(find.text('Version 1.1.0 ist verfügbar.'), findsOneWidget);
      expect(find.text('Update installieren …'), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Im Browser ansehen'));
      expect(adressen, ['https://github.com/pabsmk/finanzplanung/releases/tag/v1.1.0']);
      await beendeApp(tester);
    });

    testWidgets('gibt es keine neuere Version, rät die App zur zuletzt benutzten',
        (tester) async {
      await legeNeuereAn(tester, standard);
      final suche = TestAktualisierung(
        angebot: Veroeffentlichung.ausGithub(githubAntwort(tag: 'v$appVersion')),
      );
      await starte(tester, aktualisierung: suche);
      expect(find.text(keineNeuere), findsNothing);

      await _tippe(tester, find.text('Nach Update suchen'));
      expect(suche.suchen, 1);
      expect(find.text(keineNeuere), findsOneWidget);
      expect(find.text('Update installieren …'), findsNothing);
      // Später noch einmal zu suchen bleibt möglich.
      expect(_bereit(tester, 'Nach Update suchen'), isTrue);
      await beendeApp(tester);
    });

    testWidgets('scheitert die Suche, steht die Meldung da', (tester) async {
      await legeNeuereAn(tester, standard);
      const meldung = 'GitHub ist nicht erreichbar. Bitte prüfe die Internetverbindung.';
      final suche = TestAktualisierung(fehler: const Aktualisierungsfehler(meldung));
      await starte(tester, aktualisierung: suche);

      await _tippe(tester, find.text('Nach Update suchen'));
      expect(find.text(meldung), findsOneWidget);
      expect(find.text(keineNeuere), findsNothing);

      // Beim nächsten Versuch ist das Netz wieder da.
      suche
        ..fehler = null
        ..angebot = neu();
      await _tippe(tester, find.text('Nach Update suchen'));
      expect(suche.suchen, 2);
      expect(find.text(meldung), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein anderer Ordner mit passender Datenbank lässt die App starten',
        (tester) async {
      await legeNeuereAn(tester, standard);
      await legeDatenbankAn(tester, ziel, '2026');
      await starte(tester, gewaehlt: ziel);
      expect(find.text(titel), findsOneWidget);

      await _tippe(tester, find.text('Anderen Ordner wählen …'));
      expect(find.text(titel), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(File(pfad(standard, merkdatei)).readAsStringSync(), ziel);
      // Die neuere Datenbank liegt unverändert am alten Ort.
      expect(
        AppDatenbank.standImKopf(pfad(standard, datenbankdatei)),
        AppDatenbank.schema + 1,
      );
      await beendeApp(tester);
    });

    testWidgets('ein Ordner, der nicht weiterhilft, wird mit Begründung abgelehnt',
        (tester) async {
      await legeNeuereAn(tester, standard);
      await legeNeuereAn(tester, ziel);
      var gewaehlt = ziel;
      await starte(tester, wahl: () => gewaehlt);

      await _tippe(tester, find.text('Anderen Ordner wählen …'));
      expect(
        find.text('Die Datenbank in $ziel stammt von einer neueren Version der App.'),
        findsOneWidget,
      );
      expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);

      gewaehlt = standard;
      await _tippe(tester, find.text('Anderen Ordner wählen …'));
      expect(find.text('Das ist schon der aktuelle Ordner.'), findsOneWidget);

      gewaehlt = pfad(wurzel.path, 'leer');
      await _tippe(tester, find.text('Anderen Ordner wählen …'));
      expect(find.text('Im Ordner $gewaehlt liegt keine Datenbank der App.'), findsOneWidget);
      expect(find.text(titel), findsOneWidget);
      expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);
      await beendeApp(tester);
    });

    testWidgets('aus einem eigenen Ordner führt der Weg zurück in den Standardordner',
        (tester) async {
      await legeNeuereAn(tester, ziel);
      File(pfad(standard, merkdatei)).writeAsStringSync(ziel);
      await starte(tester);

      expect(find.text(titel), findsOneWidget);
      expect(find.text('Datenordner · Eigener Ordner'), findsOneWidget);
      expect(find.text(ziel), findsOneWidget);

      await _tippe(tester, find.text('Standardordner verwenden'));
      expect(find.text(titel), findsNothing);
      expect(find.text('Dashboard'), findsWidgets);
      expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);
      expect(AppDatenbank.standImKopf(pfad(ziel, datenbankdatei)), AppDatenbank.schema + 1);
      await beendeApp(tester);
    });

    testWidgets('ein fest vorgegebener Ordner lässt nur das Update zu', (tester) async {
      await legeNeuereAn(tester, ziel);
      await starte(tester, umgebung: {datenordnerVariable: ziel});

      expect(find.text(titel), findsOneWidget);
      expect(find.text('Datenordner · Fest vorgegeben'), findsOneWidget);
      expect(
        find.text('Der Ordner ist über die Umgebungsvariable FINANZPLANUNG_DATEN festgelegt '
            'und lässt sich hier nicht ändern.'),
        findsOneWidget,
      );
      expect(find.text('Anderen Ordner wählen …'), findsNothing);
      expect(find.text('Standardordner verwenden'), findsNothing);
      expect(_bereit(tester, 'Nach Update suchen'), isTrue);
      await beendeApp(tester);
    });
  });
}
