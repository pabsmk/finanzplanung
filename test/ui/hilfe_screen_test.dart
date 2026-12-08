import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/system.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/app/version.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/ui/hilfe/hilfethemen.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/fortschrittsbalken.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/aktualisierung_test.dart' show githubAntwort;
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _navEintrag(String titel) =>
    find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel));

Future<void> _oeffneHilfe(WidgetTester tester) => _tippe(tester, _navEintrag('Hilfe'));

/// Das gezeigte Modul.
Modul _modul(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)))
        .read(ausgewaehltesModulProvider);

/// Der Status neben der Version.
String _chip(WidgetTester tester) => tester.widget<StatusChip>(find.byType(StatusChip)).text;

/// Version 1.1.0, wie GitHub sie meldet.
Veroeffentlichung _neu({bool mitInstaller = true}) => Veroeffentlichung.ausGithub(
      githubAntwort(anhaenge: mitInstaller ? null : const []),
    )!;

/// Die laufende App gilt als 1.0.0 – so bleibt 1.1.0 ein Update, gleich welche
/// Version das Projekt inzwischen trägt.
final Override _laufend =
    installierteVersionProvider.overrideWithValue(const Versionsnummer(1, 0, 0));

/// Merkt sich, was die App außerhalb ihres Fensters anstößt.
class _System {
  final adressen = <String>[];
  final ordner = <String>[];
  var beendet = 0;
  bool installiert = true;

  List<Override> get anbieter => [
        adresseOeffnenProvider.overrideWithValue((adresse) async => adressen.add(adresse)),
        ordnerOeffnenProvider.overrideWithValue((pfad) async => ordner.add(pfad)),
        beendenProvider.overrideWithValue(() async => beendet++),
        installiertProvider.overrideWithValue(installiert),
      ];
}

void main() {
  testWidgets('die Hilfe steht unter den Einstellungen in der Seitenleiste', (tester) async {
    await starteApp(tester);
    expect(Modul.values.last, Modul.hilfe);
    expect(
      tester.getTopLeft(_navEintrag('Hilfe')).dy,
      greaterThan(tester.getTopLeft(_navEintrag('Einstellungen')).dy),
    );
    await _oeffneHilfe(tester);
    expect(_modul(tester), Modul.hilfe);
    expect(find.text('$appName $appVersion'), findsOneWidget);
    expect(find.text('Kurzanleitung'), findsOneWidget);
    expect(find.text('Über die App'), findsOneWidget);
    expect(find.text('Deine Daten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('F1 öffnet die Hilfe – außer über einem Dialog', (tester) async {
    await starteApp(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(_modul(tester), Modul.hilfe);

    await _tippe(tester, _navEintrag('Einstellungen'));
    await _tippe(tester, find.text('Planjahr'));
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(_modul(tester), Modul.einstellungen);
    await beendeApp(tester);
  });

  group('Version & Updates', () {
    testWidgets('ohne Suche steht da, dass noch nicht geprüft wurde', (tester) async {
      final dienst = TestAktualisierung();
      await starteApp(tester, aktualisierung: dienst);
      await _oeffneHilfe(tester);
      expect(dienst.suchen, 0);
      expect(_chip(tester), 'Noch nicht geprüft');
      expect(find.text('Noch nicht nach Updates gesucht'), findsOneWidget);
      expect(find.text('Jetzt aktualisieren'), findsNothing);
      expect(find.byKey(const ValueKey('hinweispunkt')), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Suche von Hand meldet die aktuelle Version', (tester) async {
      final dienst = TestAktualisierung(
        angebot: Veroeffentlichung.ausGithub(githubAntwort(tag: 'v$appVersion')),
      );
      await starteApp(tester, aktualisierung: dienst);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(dienst.suchen, 1);
      expect(_chip(tester), 'Aktuell');
      expect(find.text('Zuletzt geprüft am 03.12.2026 um 08:00 Uhr'), findsOneWidget);
      expect(find.text('Jetzt aktualisieren'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine neue Version zeigt sich mit Hinweisen und Punkt', (tester) async {
      final system = _System();
      await starteApp(
        tester,
        aktualisierung: TestAktualisierung(angebot: _neu()),
        ueberschreiben: [...system.anbieter, _laufend],
      );
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));

      expect(_chip(tester), 'Update verfügbar');
      expect(find.text('Version 1.1.0 ist da – veröffentlicht am 12.01.2027'), findsOneWidget);
      expect(find.text('Was ist neu in 1.1.0'), findsOneWidget);
      expect(find.textContaining('• Zahlungen lassen sich ändern und löschen'), findsOneWidget);
      expect(find.byKey(const ValueKey('hinweispunkt')), findsOneWidget);

      await _tippe(tester, find.text('Im Browser ansehen'));
      expect(system.adressen, ['https://github.com/pabsmk/finanzplanung/releases/tag/v1.1.0']);
      await beendeApp(tester);
    });

    testWidgets('ohne Installationsprogramm bleibt nur der Weg in den Browser', (tester) async {
      await starteApp(
        tester,
        aktualisierung: TestAktualisierung(angebot: _neu(mitInstaller: false)),
        ueberschreiben: [_laufend],
      );
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(_chip(tester), 'Update verfügbar');
      expect(find.text('Jetzt aktualisieren'), findsNothing);
      expect(find.text('Im Browser ansehen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine gescheiterte Suche sagt warum', (tester) async {
      final dienst = TestAktualisierung(
        fehler: const Aktualisierungsfehler('GitHub ist nicht erreichbar. Bitte prüfe die '
            'Internetverbindung.'),
      );
      await starteApp(tester, aktualisierung: dienst);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(_chip(tester), 'Suche gescheitert');
      expect(find.textContaining('GitHub ist nicht erreichbar'), findsOneWidget);

      dienst.fehler = null;
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(_chip(tester), 'Aktuell');
      expect(find.textContaining('GitHub ist nicht erreichbar'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('der Schalter für die Suche beim Start wird gemerkt', (tester) async {
      final ablage = Speicherablage(const Updatemerker(automatisch: false));
      await starteApp(tester, updateablage: ablage);
      await _oeffneHilfe(tester);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await _tippe(tester, find.byType(Switch));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(ablage.merker.automatisch, isTrue);
      await beendeApp(tester);
    });

    testWidgets('beim Start gefunden: Hinweis mit Sprung in die Hilfe', (tester) async {
      final dienst = TestAktualisierung(angebot: _neu());
      await starteApp(
        tester,
        aktualisierung: dienst,
        updateablage: Speicherablage(),
        ueberschreiben: [_laufend],
      );
      expect(dienst.suchen, 1);
      expect(_modul(tester), Modul.dashboard);
      expect(find.text('Version 1.1.0 der App ist verfügbar.'), findsOneWidget);
      expect(find.byKey(const ValueKey('hinweispunkt')), findsOneWidget);

      await tester.tap(find.text('Anzeigen'));
      await tester.pumpAndSettle();
      expect(_modul(tester), Modul.hilfe);
      expect(_chip(tester), 'Update verfügbar');
      await beendeApp(tester);
    });

    testWidgets('heute schon gesucht: kein zweites Mal, kein Hinweis ohne Neues', (tester) async {
      final dienst = TestAktualisierung(angebot: _neu());
      await starteApp(
        tester,
        aktualisierung: dienst,
        updateablage: Speicherablage(Updatemerker(geprueft: DateTime(2026, 12, 3, 7))),
        ueberschreiben: [_laufend],
      );
      expect(dienst.suchen, 0);
      expect(find.byType(SnackBar), findsNothing);
      await _oeffneHilfe(tester);
      expect(_chip(tester), 'Aktuell');
      expect(find.text('Zuletzt geprüft am 03.12.2026 um 07:00 Uhr'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Update einspielen', () {
    Future<(TestAktualisierung, _System)> bisZumDialog(
      WidgetTester tester, {
      bool installiert = true,
      Aktualisierungsfehler? fehler,
    }) async {
      final dienst = TestAktualisierung(angebot: _neu());
      final system = _System()..installiert = installiert;
      await starteApp(
        tester,
        aktualisierung: dienst,
        ueberschreiben: [...system.anbieter, _laufend],
      );
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      dienst.fehler = fehler;
      await _tippe(tester, find.text('Jetzt aktualisieren'));
      expect(find.text('Update auf Version 1.1.0'), findsOneWidget);
      return (dienst, system);
    }

    testWidgets('laden, prüfen, starten, App beenden', (tester) async {
      final (dienst, system) = await bisZumDialog(tester);
      expect(find.textContaining('Installationsprogramm (22,8 MB) von GitHub'), findsOneWidget);
      expect(find.textContaining('öffnet sich wieder'), findsOneWidget);
      expect(find.byType(Fortschrittsbalken), findsNothing);

      await _tippe(tester, find.text('Installieren'));
      // Das Herunterladen hängt, bis der Test es freigibt.
      expect(find.text('Wird heruntergeladen …'), findsOneWidget);
      expect(find.text('11,4 von 22,8 MB'), findsOneWidget);
      expect(tester.widget<Fortschrittsbalken>(find.byType(Fortschrittsbalken)).anteil, 0.5);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Installieren')).onPressed,
        isNull,
      );
      expect(dienst.gestartet, isEmpty);

      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet, [(datei: 'Finanzplanung-Setup-1.1.0.exe', still: true)]);
      expect(system.beendet, 1);
      await beendeApp(tester);
    });

    testWidgets('ohne Installation läuft das Installationsprogramm mit Rückfragen', (tester) async {
      final (dienst, system) = await bisZumDialog(tester, installiert: false);
      expect(find.textContaining('ohne Installationsprogramm eingerichtet'), findsOneWidget);
      await _tippe(tester, find.text('Installieren'));
      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet.single.still, isFalse);
      expect(system.beendet, 1);
      await beendeApp(tester);
    });

    testWidgets('Abbrechen beendet das Herunterladen, nichts wird gestartet', (tester) async {
      final (dienst, system) = await bisZumDialog(tester);
      await _tippe(tester, find.text('Installieren'));
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Update auf Version 1.1.0'), findsNothing);
      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet, isEmpty);
      expect(system.beendet, 0);
      expect(_modul(tester), Modul.hilfe);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Herunterladen, bleibt die App offen', (tester) async {
      final (dienst, system) = await bisZumDialog(
        tester,
        fehler: const Aktualisierungsfehler('Die Prüfsumme der geladenen Datei stimmt nicht – '
            'sie wird nicht gestartet.'),
      );
      await _tippe(tester, find.text('Installieren'));
      expect(find.textContaining('Die Prüfsumme der geladenen Datei stimmt nicht'), findsOneWidget);
      expect(find.byType(Fortschrittsbalken), findsNothing);
      expect(dienst.gestartet, isEmpty);
      expect(system.beendet, 0);

      await _tippe(tester, find.text('Im Browser laden'));
      expect(system.adressen, ['https://github.com/pabsmk/finanzplanung/releases/tag/v1.1.0']);

      // Der zweite Versuch gelingt.
      dienst
        ..fehler = null
        ..inhalt = null;
      await _tippe(tester, find.text('Erneut versuchen'));
      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet, hasLength(1));
      expect(system.beendet, 1);
      await beendeApp(tester);
    });
  });

  group('Kurzanleitung', () {
    testWidgets('ein Thema ist offen, ein Klick wechselt es', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      for (final thema in hilfethemen) {
        expect(find.text(thema.titel), findsOneWidget);
      }
      expect(find.text(hilfethemen[0].text), findsOneWidget);
      expect(find.text(hilfethemen[2].text), findsNothing);

      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(find.text(hilfethemen[0].text), findsNothing);
      expect(find.text(hilfethemen[2].text), findsOneWidget);

      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(find.text(hilfethemen[2].text), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('jedes Thema passt in die Karte und führt in seine Module', (tester) async {
      await starteApp(tester);
      for (final thema in hilfethemen) {
        await _oeffneHilfe(tester);
        if (find.text(thema.text).evaluate().isEmpty) {
          await _tippe(tester, find.text(thema.titel));
        }
        expect(tester.takeException(), isNull, reason: thema.titel);
        expect(thema.module, isNotEmpty, reason: thema.titel);
        final ziel = thema.module.last;
        await _tippe(tester, find.widgetWithText(TextButton, ziel.titel));
        expect(_modul(tester), ziel, reason: thema.titel);
      }
      await beendeApp(tester);
    });

    test('die Kurzanleitung nennt die Tastenkürzel im letzten Thema', () {
      expect(
        hilfethemen.where(
          (t) => t.text.contains('F1') && t.text.contains('Strg+N') && t.text.contains('Strg+F'),
        ),
        [hilfethemen.last],
      );
    });

    test('die Eingabetaste: genau die Dialoge, in denen sie aus einem Textfeld nicht speichert',
        () {
      final tastatur = hilfethemen.singleWhere((t) => t.titel == 'Tastatur und schnelle Eingabe');
      expect(
        tastatur.text.replaceAll('\n', ' '),
        contains('außer beim Abschließen eines Jahres, beim Übernehmen von Abrechnungen, beim '
            'Speicherort und beim Einlesen eines Kontoauszugs;'),
      );
    });

    test('mitgelieferte Werte, die du nicht geändert hast, berichtigt ein späteres Update', () {
      final daten = hilfethemen.singleWhere((t) => t.text.contains('Werte 2027 ansehen'));
      expect(
        daten.text,
        contains('mitgelieferte Werte, die du nicht geändert hast, berichtigt ein späteres '
            'Update.'),
      );
      expect(daten.text, isNot(contains('vorläufige Werte ersetzt ein späteres Update')));
    });

    test('die Kurzanleitung nennt die Begriffe der Verträge', () {
      final text = hilfethemen.map((t) => t.text).join('\n\n');
      for (final begriff in [
        'Endet am',
        'Erhöhung durch den Anbieter',
        'Vertragsjahr beginnt am',
        'jederzeit kündbar',
        'Frist geprüft – läuft weiter',
        'Vertrag endet',
        'Sonderkündigung prüfen',
        '01.04.',
        'Versicherungsbeiträge im Jahr',
      ]) {
        expect(text, contains(begriff));
      }
    });

    test('die Kurzanleitung beschreibt Betragsverlauf, Umschalter und Zahlungen', () {
      final text = hilfethemen.map((t) => t.text).join('\n\n');
      for (final teil in [
        '„Betrag ändern ab …“',
        'Karte „Betragsverlauf“',
        'Solange es Betragsänderungen gibt, bleibt das Intervall fest.',
        '„pro Monat“',
        'unter dem Feld steht dann der Betrag, der gespeichert wird',
        'zusammenzuführen',
        '„Tilgungsplan“',
        '„Zahlung bearbeiten“',
        '„Erlaubte Abweichung“',
        'über die Vertragsnummer im Verwendungszweck',
        'der vor dem Buchungstag geendet hat',
        'in der Detailansicht eines Vertrags oder Kredits eine Zahlung,',
        'in der Notiz eines Vertrags beginnt sie eine neue Zeile',
      ]) {
        expect(text, contains(teil));
      }
      expect(text, isNot(contains('mit den Beträgen von heute')));
      expect(text, isNot(contains('trägst du die Änderung ab einem Monat ein')));
    });

    test('die Kurzanleitung beschreibt Typen, Stichwörter, Budgetverlauf und Abgleiche', () {
      Hilfethema thema(String titel) => hilfethemen.singleWhere((t) => t.titel == titel);
      final planen = thema('Planen: Einnahmen, Ausgaben, Verträge und Kredite');
      final buchen = thema('Buchen: Haushaltsbuch und Kontoimport');
      final auswerten = thema('Auswerten: Dashboard, Jahresplan und Budget');

      for (final teil in ['Abbuchung', 'Kostenart „Fix“']) {
        expect(planen.text, contains(teil));
      }
      for (final teil in [
        'Erstattung',
        'Umbuchung',
        'vom Stichwort',
        'Stichwort zeigt ins Leere',
      ]) {
        expect(buchen.text, contains(teil));
      }
      for (final teil in ['Ganzes Jahr', 'Budget ändern ab …', 'Abweichung Einnahmen']) {
        expect(auswerten.text, contains(teil));
      }
      for (final text in hilfethemen.map((t) => t.text)) {
        for (final falsch in ['Ganz Jahr', 'Budgetstand', 'Geldeingang']) {
          expect(text, isNot(contains(falsch)));
        }
      }

      expect(
        hilfethemen.singleWhere((t) => t.titel.startsWith('Auswerten')).module,
        [Modul.dashboard, Modul.jahresplan, Modul.budget],
      );
    });
  });

  group('Über die App und Daten', () {
    testWidgets('die Verweise führen ins Projekt auf GitHub', (tester) async {
      final system = _System();
      await starteApp(tester, ueberschreiben: system.anbieter);
      await _oeffneHilfe(tester);
      expect(find.textContaining('GNU General Public License (GPL), Version 3'), findsOneWidget);
      await _tippe(tester, find.text('Quelltext auf GitHub'));
      await _tippe(tester, find.text('Fehler melden oder Idee vorschlagen'));
      expect(system.adressen, [
        'https://github.com/pabsmk/finanzplanung',
        'https://github.com/pabsmk/finanzplanung/issues',
      ]);
      await beendeApp(tester);
    });

    testWidgets('der Lizenztext liegt der App bei', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Lizenztext (GPL 3.0)'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text('GNU General Public License, Version 3'), findsOneWidget);
      final text = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(text, contains('GNU GENERAL PUBLIC LICENSE'));
      expect(text, contains('Version 3, 29 June 2007'));
      await _tippe(tester, find.text('Schließen'));
      expect(find.byType(SelectableText), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Lizenzen der Pakete öffnen sich', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      // Die Seite lädt die Lizenzen nach und dreht dabei einen Kreis – nicht abwarten.
      await tester.tap(find.text('Lizenzen der verwendeten Pakete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LicensePage), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der Ordner der Daten lässt sich öffnen und ändern', (tester) async {
      final system = _System();
      await starteApp(tester, ueberschreiben: system.anbieter);
      await _oeffneHilfe(tester);
      expect(find.text(testDatenordner), findsOneWidget);
      await _tippe(tester, find.text('Ordner öffnen'));
      expect(system.ordner, [testDatenordner]);

      await _tippe(tester, find.text('Speicherort ändern'));
      expect(find.text('Speicherort der Daten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(_modul(tester), Modul.hilfe);
      await beendeApp(tester);
    });
  });
}
