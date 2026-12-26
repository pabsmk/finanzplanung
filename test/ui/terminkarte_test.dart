// Die Karte „Nächste Termine“ für sich: welche Zeilen sie zeigt, wie Chip,
// Fußzeile und die Zustände ohne Zeilen lauten und wohin ein Klick führt.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/core/format.dart' show euro;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/dashboard/terminkarte.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

/// Der Tag [n] Tage nach dem Stichtag der Tests (negativ: davor).
DateTime _am(int n) => DateTime.utc(2026, 12, 3 + n);

var _naechsteId = 1000;

Termineintrag _eigener(int tage, [String? termin]) {
  final id = ++_naechsteId;
  return Termineintrag.eigener(
    id: id,
    datum: _am(tage),
    termin: termin ?? 'Termin in $tage Tagen',
    bereich: 'Sonstiges',
  );
}

Terminliste _liste(Iterable<Termineintrag> eintraege) =>
    berechneTermine(stichtag: testStichtag, horizontMonate: 24, eintraege: eintraege);

/// Eine Liste mit je einem eigenen Termin an den Abständen [tage].
Terminliste _listeMit(Iterable<int> tage) => _liste([for (final t in tage) _eigener(t)]);

/// Ersetzt die Terminliste der Karte; [vorschau] ist die Vorschau in Monaten.
List<Override> _mit(AsyncValue<Terminliste> termine, {int? vorschau = 24}) => [
      terminlisteProvider.overrideWithValue(termine),
      terminVorschauProvider.overrideWithValue(vorschau),
    ];

/// Zeigt die Karte allein in der Breite [breite], oben links in einem Fenster
/// der Größe [fenster], mit einer Datenbank im Arbeitsspeicher und der Uhr der
/// Tests. Gibt die Ziele der Klicks zurück: den Namen des Moduls bzw.
/// „ausgaben“ für den Reiter „Ausgaben“ und „steuer“ mit dem Steuerjahr.
///
/// Mit [zurKarte] kennt die Karte auch den Weg zu den bewilligten Leistungen
/// („bewilligungen“); ohne öffnet sie dafür das Modul.
///
/// [stichtag] ersetzt den festen Stichtag durch einen, der sich ändern lässt;
/// [schrift] vergrößert die Schrift wie die Textgröße des Systems.
Future<List<String>> _zeige(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db)? vorbereiten,
  List<Override> ueberschreiben = const [],
  double breite = 556,
  Size fenster = const Size(1440, 960),
  DateTime Function()? stichtag,
  double schrift = 1,
  bool zurKarte = false,
}) async {
  tester.view.physicalSize = fenster;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final db = AppDatenbank(NativeDatabase.memory(), uhr: () => testUhrzeit);
  // Scheitert ein Test vorher, steht die Karte noch und hört auf die
  // Datenbank; dann erst die Karte abbauen, sonst wartete close() darauf.
  addTearDown(() async {
    if (find.byType(Terminkarte, skipOffstage: false).evaluate().isNotEmpty) {
      await beendeApp(tester);
    }
    await db.close();
  });
  await tester.runAsync(() async => vorbereiten?.call(db));

  final ziele = <String>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [
      datenbankProvider.overrideWithValue(db),
      uhrProvider.overrideWithValue(() => testUhrzeit),
      if (stichtag == null)
        stichtagProvider.overrideWithValue(testStichtag)
      else
        stichtagProvider.overrideWith((ref) => stichtag()),
      ...ueberschreiben,
    ],
    child: MaterialApp(
      theme: appThema(),
      builder: (context, kind) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
        child: kind!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(Mass.abstand24),
            child: SizedBox(
              width: breite,
              child: Terminkarte(
                onModulOeffnen: (m) => ziele.add(m.name),
                onAusgabenOeffnen: () => ziele.add('ausgaben'),
                onSteuerOeffnen: (jahr) => ziele.add('steuer $jahr'),
                onBewilligungenOeffnen: zurKarte ? () => ziele.add('bewilligungen') : null,
              ),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return ziele;
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Die Anbieter hinter der Karte, um einen davon neu rechnen zu lassen.
ProviderContainer _anbieter(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Terminkarte)));

/// Der Rahmen rundum, den der Fokus legt, oder `null`. Die Linie unter jeder
/// Zeile zählt nicht, sie hat keine Seiten.
Border? _rahmenVon(Widget w) => switch (w) {
      DecoratedBox(decoration: BoxDecoration(border: final Border rand))
          when rand.left.style != BorderStyle.none =>
        rand,
      _ => null,
    };

/// Wo der Rahmen des Fokus um die Zeile [bezeichnung] steht.
Finder _rahmenFinder(String bezeichnung) => find.descendant(
      of: find.ancestor(of: find.text(bezeichnung), matching: find.byType(InkWell)),
      matching: find.byWidgetPredicate((w) => _rahmenVon(w) != null),
    );

/// Der Rahmen des Fokus um die Zeile [bezeichnung] oder `null`.
Border? _rahmen(WidgetTester tester, String bezeichnung) {
  final treffer = _rahmenFinder(bezeichnung);
  return treffer.evaluate().isEmpty ? null : _rahmenVon(tester.widget(treffer));
}

/// Ein eigener Termin „TÜV Auto“ in 40 Tagen, wie ihn die Terminliste anlegt.
Future<void> _tuevAuto(AppDatenbank db) async {
  await db.into(db.termine).insert(TermineCompanion.insert(
        datum: _am(40),
        termin: 'TÜV Auto',
        bereich: const Value('Mobilität'),
      ));
}

/// Die Bezeichnungen der Zeilen von oben nach unten.
List<String> _zeilen(WidgetTester tester) => [
      for (final chip in tester.widgetList<StatusChip>(find.byType(StatusChip)))
        tester
            .widgetList<Text>(find.descendant(
              of: find.ancestor(of: find.byWidget(chip), matching: find.byType(InkWell)),
              matching: find.byType(Text),
            ))
            .first
            .data!,
    ];

/// Text, Farbe und Tooltip des Chips in der Zeile [bezeichnung].
(String, StatusTyp, String) _chip(WidgetTester tester, String bezeichnung) {
  final zeile = find.ancestor(of: find.text(bezeichnung), matching: find.byType(InkWell));
  final chip = tester.widget<StatusChip>(
    find.descendant(of: zeile, matching: find.byType(StatusChip)),
  );
  final tooltip = tester.widget<Tooltip>(
    find.ancestor(of: find.byWidget(chip), matching: find.byType(Tooltip)).first,
  );
  return (chip.text, chip.typ, tooltip.message!);
}

const _satz = 'In den nächsten 30 Tagen steht nichts an.';

/// Ein Widget-Test, der mit dem Abbau der Karte endet.
void _karteTest(String beschreibung, Future<void> Function(WidgetTester tester) test) {
  testWidgets(beschreibung, (tester) async {
    await test(tester);
    await beendeApp(tester);
  });
}

void main() {
  group('Zustände ohne Zeilen', () {
    _karteTest('lädt die Terminliste, steht ein ruhiger Text ohne Drehkreis', (tester) async {
      final ziele = await _zeige(tester, ueberschreiben: _mit(const AsyncLoading()));

      expect(find.text('Nächste Termine'), findsOneWidget);
      expect(find.text('Termine werden geladen …'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(StatusChip), findsNothing);
      expect(find.text(_satz), findsNothing);
      // Die Karte bleibt so hoch wie ihr Inhalt, auch wenn Platz darunter ist:
      // Rand 20, Kopf 36, eine Zeile 48, Rand 20 und der Außenrand der Karte.
      final karte = find.byType(Card);
      final innen = find.descendant(
        of: karte,
        matching: find.byWidgetPredicate(
            (w) => w is Padding && w.padding == const EdgeInsets.all(Mass.abstand20)),
      );
      expect(tester.getSize(innen).height, 20 + 36 + 48 + 20);
      expect(tester.getSize(karte).height, lessThan(200));

      // „Alle Termine“ bleibt bedienbar.
      await _tippe(tester, find.text('Alle Termine'));
      expect(ziele, ['termine']);
    });

    _karteTest('bei einem Fehler stehen der Satz und die Kurzform des Fehlers', (tester) async {
      final ziele = await _zeige(
        tester,
        ueberschreiben: _mit(AsyncError(StateError('kaputt\nzweite Zeile'), StackTrace.empty)),
      );

      expect(find.text('Termine konnten nicht geladen werden.'), findsOneWidget);
      final fehler = tester.widget<Text>(find.text('Bad state: kaputt'));
      expect(fehler.maxLines, 1);
      expect(fehler.overflow, TextOverflow.ellipsis);
      expect(fehler.style?.color, AppFarben.statusKritisch);
      expect(find.textContaining('zweite Zeile'), findsNothing);
      expect(find.text('Termine werden geladen …'), findsNothing);
      expect(find.byType(StatusChip), findsNothing);

      await _tippe(tester, find.text('Alle Termine'));
      expect(ziele, ['termine']);
    });

    for (final (monate, satz) in [
      (24, 'Keine Termine in den nächsten 24 Monaten.'),
      (2, 'Keine Termine in den nächsten 2 Monaten.'),
      (1, 'Keine Termine im nächsten Monat.'),
      (null, 'Keine Termine in der Vorschau.'),
    ]) {
      _karteTest('ohne Termine bei einer Vorschau von $monate Monaten: „$satz“', (tester) async {
        await _zeige(
          tester,
          ueberschreiben: _mit(AsyncData(_liste(const [])), vorschau: monate),
        );

        expect(find.text(satz), findsOneWidget);
        expect(find.textContaining('Keine Termine'), findsOneWidget);
        expect(find.byType(StatusChip), findsNothing);
        expect(find.text(_satz), findsNothing);
        expect(find.byType(TextButton), findsOneWidget, reason: 'nur „Alle Termine“');
      });
    }

    _karteTest('ohne Termine in der Datenbank nennt der Satz die Vorschau der Einstellungen',
        (tester) async {
      await _zeige(tester);
      expect(find.text('Keine Termine in den nächsten 24 Monaten.'), findsOneWidget);
    });
  });

  group('Zeilen und Fußzeile', () {
    for (var n = 1; n <= 6; n++) {
      _karteTest('$n dringende Termine: $n Zeilen, keine Fußzeile, kein Satz', (tester) async {
        final tage = [for (var i = 1; i <= n; i++) i];
        await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit(tage))));

        expect(_zeilen(tester), [for (final t in tage) 'Termin in $t Tagen']);
        expect(find.text(_satz), findsNothing);
        expect(find.textContaining('weitere'), findsNothing);
        expect(find.byType(TextButton), findsOneWidget, reason: 'nur „Alle Termine“');
      });
    }

    for (final (fall, tage, text) in [
      ('ein weiterer, nicht dringend', [1, 2, 3, 4, 5, 6, 40], '+ 1 weiterer Termin'),
      ('mehrere weitere, nicht dringend', [1, 2, 3, 4, 5, 6, 40, 50, 60], '+ 3 weitere Termine'),
      ('ein weiterer, dringend', [1, 2, 3, 4, 5, 6, 7], '+ 1 weiterer dringender Termin'),
      ('mehrere weitere, alle dringend', [1, 2, 3, 4, 5, 6, 7, 8], '+ 2 weitere dringende Termine'),
      (
        'mehrere weitere, davon einige dringend',
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 40, 50, 60, 70, 80, 90],
        '+ 9 weitere Termine, davon 3 dringend',
      ),
    ]) {
      _karteTest('mehr als 6 Termine, $fall: „$text“ führt zur Terminliste', (tester) async {
        final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit(tage))));

        expect(_zeilen(tester), [for (final t in tage.take(6)) 'Termin in $t Tagen']);
        expect(find.widgetWithText(TextButton, text), findsOneWidget);
        expect(find.byType(TextButton), findsNWidgets(2));
        expect(find.text(_satz), findsNothing);

        await _tippe(tester, find.text(text));
        expect(ziele, ['termine']);
      });
    }

    _karteTest('nichts Dringendes: der Satz steht über den Zeilen', (tester) async {
      await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit([31, 200]))));

      expect(find.text(_satz), findsOneWidget);
      final satz = tester.widget<Text>(find.text(_satz));
      expect(satz.style?.color, AppFarben.textSekundaer);
      expect(
        tester.getBottomLeft(find.text(_satz)).dy,
        lessThan(tester.getTopLeft(find.text('Termin in 31 Tagen')).dy),
      );
      expect(_zeilen(tester), ['Termin in 31 Tagen', 'Termin in 200 Tagen']);
      expect(_chip(tester, 'Termin in 200 Tagen'), ('in 200 Tagen', StatusTyp.neutral, 'Geplant'));
    });

    _karteTest('mit einem dringenden Termin fehlt der Satz', (tester) async {
      await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit([30, 31, 200]))));

      expect(find.text(_satz), findsNothing);
      expect(_zeilen(tester), ['Termin in 30 Tagen', 'Termin in 31 Tagen', 'Termin in 200 Tagen']);
    });

    _karteTest('die Zeile zeigt Datum und Bereich unter der Bezeichnung', (tester) async {
      await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit([28]))));

      expect(find.text('31.12.2026 · Sonstiges'), findsOneWidget);
      final zeile =
          find.ancestor(of: find.text('Termin in 28 Tagen'), matching: find.byType(InkWell));
      expect(tester.getSize(zeile).height, 48);
    });
  });

  group('Chip und Tooltip', () {
    _karteTest('Überfälliges heißt „Überfällig“, sonst steht der Abstand im Chip',
        (tester) async {
      await _zeige(
        tester,
        ueberschreiben: _mit(AsyncData(_liste([
          _eigener(-19, 'Seit 19 Tagen'),
          _eigener(-1, 'Seit gestern'),
          _eigener(0, 'Heute'),
          _eigener(1, 'Morgen'),
          _eigener(28, 'In 28 Tagen'),
          _eigener(31, 'In 31 Tagen'),
        ]))),
      );

      expect(_chip(tester, 'Seit 19 Tagen'), ('Überfällig', StatusTyp.kritisch, 'vor 19 Tagen'));
      expect(_chip(tester, 'Seit gestern'), ('Überfällig', StatusTyp.kritisch, 'gestern'));
      expect(_chip(tester, 'Heute'), ('heute', StatusTyp.warnung, 'Dringend'));
      expect(_chip(tester, 'Morgen'), ('morgen', StatusTyp.warnung, 'Dringend'));
      expect(_chip(tester, 'In 28 Tagen'), ('in 28 Tagen', StatusTyp.warnung, 'Dringend'));
      expect(_chip(tester, 'In 31 Tagen'), ('in 31 Tagen', StatusTyp.info, 'Bald'));
    });

    _karteTest('„Beitrag fällig“ bleibt in der Toleranz gelb, danach „Überfällig“',
        (tester) async {
      await _zeige(
        tester,
        ueberschreiben: _mit(AsyncData(_liste([
          Termineintrag.beitragFaellig(
              vertragId: 1, vertrag: 'Hausrat', betrag: 96, datum: _am(-8), toleranzTage: 7),
          Termineintrag.beitragFaellig(
              vertragId: 2, vertrag: 'Kfz', betrag: 540, datum: _am(-7), toleranzTage: 7),
          Termineintrag.beitragFaellig(
              vertragId: 3, vertrag: 'Haftpflicht', betrag: 60, datum: _am(-3), toleranzTage: 7),
        ]))),
      );

      expect(_chip(tester, 'Beitrag fällig: Hausrat (${euro(96)})'),
          ('Überfällig', StatusTyp.kritisch, 'vor 8 Tagen'));
      expect(_chip(tester, 'Beitrag fällig: Kfz (${euro(540)})'),
          ('vor 7 Tagen', StatusTyp.warnung, 'Dringend'));
      expect(_chip(tester, 'Beitrag fällig: Haftpflicht (${euro(60)})'),
          ('vor 3 Tagen', StatusTyp.warnung, 'Dringend'));
      expect(find.text(_satz), findsNothing);
    });

    _karteTest('kein Häkchen und kein Menü auf der Karte', (tester) async {
      await _zeige(tester, ueberschreiben: _mit(AsyncData(_liste([
        Termineintrag.kuendigungsfrist(
            vertrag: 'Internet', aktiv: true, kuendigenBis: _am(28), vertragId: 1),
        Termineintrag.abrechnung(
            name: 'Nebenkosten', beruecksichtigen: true, faelligAm: _am(-19), abrechnungId: 1),
        _eigener(5),
      ]))));

      expect(find.byType(StatusChip), findsNWidgets(3));
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(find.byIcon(Icons.undo), findsNothing);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(MenuAnchor), findsNothing);
    });
  });

  group('Klicks', () {
    _karteTest('jede Zeile führt in das Modul ihrer Quelle, eine Ausgabe in den Reiter',
        (tester) async {
      final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_liste([
        Termineintrag.kuendigungsfrist(
            vertrag: 'Internet', aktiv: true, kuendigenBis: _am(1), vertragId: 1),
        Termineintrag.postenFaellig(
            ausgabe: true, postenId: 1, bezeichnung: 'Hausgeld', betrag: 300, datum: _am(2)),
        Termineintrag.postenFaellig(
            ausgabe: false, postenId: 2, bezeichnung: 'Bonus', betrag: 800, datum: _am(3)),
        Termineintrag.abrechnung(
            name: 'Nebenkosten', beruecksichtigen: true, faelligAm: _am(4), abrechnungId: 1),
        Termineintrag.zaehlerablesung(zaehler: 'Strom', naechste: _am(5), zaehlerId: 1),
        Termineintrag.letzteRate(
            kredit: 'Auto', laeuft: true, voraussichtlichesEnde: _am(6), kreditId: 1),
      ]))));

      for (final (bezeichnung, ziel) in [
        ('Kündigungsfrist: Internet', 'vertraege'),
        ('Ausgabe fällig: Hausgeld (${euro(300)})', 'ausgaben'),
        ('Einnahme fällig: Bonus (${euro(800)})', 'posten'),
        ('Abrechnung: Nebenkosten', 'jahresplan'),
        ('Zählerablesung: Strom', 'zaehler'),
        ('Letzte Rate: Auto', 'kredite'),
      ]) {
        ziele.clear();
        await _tippe(tester, find.text(bezeichnung));
        expect(ziele, [ziel], reason: bezeichnung);
        final zeile = find.ancestor(of: find.text(bezeichnung), matching: find.byType(InkWell));
        expect(find.descendant(of: zeile, matching: find.byIcon(Icons.chevron_right)),
            findsOneWidget, reason: bezeichnung);
      }
      expect(find.byType(Dialog), findsNothing);
    });

    _karteTest('ein Termin der Steuer öffnet ihr Modul mit seinem Steuerjahr', (tester) async {
      final vom = DateTime.utc(2026, 11, 2);
      final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_liste([
        Termineintrag.steuererklaerung(
            steuerjahr: 2025, kennung: '2025', frist: _am(1), zusatz: 'freiwillig'),
        Termineintrag.bescheidPruefen(
            steuerjahr: 2024, kennung: '2024/2', name: 'Petra', bescheidVom: vom, tag: _am(2)),
        Termineintrag.steuernachzahlung(
            steuerjahr: 2024,
            kennung: '2024/2',
            name: 'Petra',
            bescheidVom: vom,
            zahltag: _am(3),
            betrag: -450),
      ]))));

      for (final (bezeichnung, ziel) in [
        ('Steuererklärung 2025 (freiwillig)', 'steuer 2025'),
        ('Steuerbescheid 2024 prüfen – Petra', 'steuer 2024'),
        ('Steuernachzahlung 2024 – Petra (${euro(450)})', 'steuer 2024'),
      ]) {
        ziele.clear();
        await _tippe(tester, find.text(bezeichnung));
        expect(ziele, [ziel], reason: bezeichnung);
      }
    });

    _karteTest('eine Vorauszahlung öffnet das Steuerjahr, für das sie gezahlt wird, ein '
        'Weiterantrag die Zuschüsse', (tester) async {
      final rate = 'Steuervorauszahlung 2026 – Petra (${euro(275)})';
      final spaeter = 'Steuervorauszahlung 2025 (${euro(90)})';
      const antrag = 'Weiterantrag Wohngeld – bewilligt bis 31.01.2027';
      final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_liste([
        // Die Nummer der Rate sieht aus wie ein Steuerjahr und ist keines.
        Termineintrag.steuervorauszahlung(
            vorauszahlungId: 2030, steuerjahr: 2026, bezeichnung: rate, tag: _am(-5)),
        Termineintrag.steuervorauszahlung(
            vorauszahlungId: 12, steuerjahr: 2025, bezeichnung: spaeter, tag: _am(5)),
        Termineintrag.weiterantrag(
            bewilligungId: 3,
            bezeichnung: antrag,
            tag: _am(40),
            bewilligtBis: DateTime.utc(2027, 1, 31),
            hinweis: 'Nur im Dialog'),
      ]))));

      expect(_chip(tester, rate), ('Überfällig', StatusTyp.kritisch, 'vor 5 Tagen'));
      expect(_chip(tester, spaeter), ('in 5 Tagen', StatusTyp.warnung, 'Dringend'));
      expect(_chip(tester, antrag), ('in 40 Tagen', StatusTyp.info, 'Bald'));
      expect(find.text('28.11.2026 · Steuer'), findsOneWidget);
      expect(find.text('12.01.2027 · Zuschüsse'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      for (final (bezeichnung, ziel) in [
        (rate, 'steuer 2026'),
        (spaeter, 'steuer 2025'),
        (antrag, 'zuschuesse'),
      ]) {
        ziele.clear();
        await _tippe(tester, find.text(bezeichnung));
        expect(ziele, [ziel], reason: bezeichnung);
      }
      expect(find.byType(Dialog), findsNothing);
    });

    _karteTest('mit dem Weg zu den bewilligten Leistungen nimmt ihn nur der Weiterantrag',
        (tester) async {
      const antrag = 'Weiterantrag Wohngeld – bewilligt bis 31.01.2027';
      final ziele = await _zeige(tester, zurKarte: true, ueberschreiben: _mit(AsyncData(_liste([
        Termineintrag.weiterantrag(
            bewilligungId: 3,
            bezeichnung: antrag,
            tag: _am(1),
            bewilligtBis: DateTime.utc(2027, 1, 31)),
        Termineintrag(
            quelle: Terminquelle.zuschuesse, datum: _am(2), bezeichnung: 'Angaben prüfen'),
        Termineintrag.postenFaellig(
            ausgabe: true, postenId: 1, bezeichnung: 'Hausgeld', betrag: 300, datum: _am(3)),
        Termineintrag.steuererklaerung(
            steuerjahr: 2025, kennung: '2025', frist: _am(4), zusatz: 'freiwillig'),
        Termineintrag.zaehlerablesung(zaehler: 'Strom', naechste: _am(5), zaehlerId: 1),
      ]))));

      for (final (bezeichnung, ziel) in [
        (antrag, 'bewilligungen'),
        ('Angaben prüfen', 'zuschuesse'),
        ('Ausgabe fällig: Hausgeld (${euro(300)})', 'ausgaben'),
        ('Steuererklärung 2025 (freiwillig)', 'steuer 2025'),
        ('Zählerablesung: Strom', 'zaehler'),
      ]) {
        ziele.clear();
        await _tippe(tester, find.text(bezeichnung));
        expect(ziele, [ziel], reason: bezeichnung);
      }
    });

    _karteTest('ein eigener Termin hat keinen Pfeil und öffnet „Termin bearbeiten“',
        (tester) async {
      final ziele = await _zeige(tester, vorbereiten: _tuevAuto);

      expect(_zeilen(tester), ['TÜV Auto']);
      expect(find.text('12.01.2027 · Mobilität'), findsOneWidget);
      expect(_chip(tester, 'TÜV Auto'), ('in 40 Tagen', StatusTyp.info, 'Bald'));
      expect(find.text(_satz), findsOneWidget);
      final zeile = find.ancestor(of: find.text('TÜV Auto'), matching: find.byType(InkWell));
      expect(find.descendant(of: zeile, matching: find.byIcon(Icons.chevron_right)), findsNothing);
      // Der Platz des Pfeils bleibt frei, damit die Chips untereinander stehen.
      final chipRechts = tester.getTopRight(find.byType(StatusChip)).dx;
      expect(tester.getTopRight(zeile).dx - chipRechts, 12 + 20);

      await _tippe(tester, zeile);
      expect(find.text('Termin bearbeiten'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(ziele, isEmpty);
    });

    _karteTest('nach dem Löschen im Dialog zeigt die Karte von selbst den Leertext',
        (tester) async {
      await _zeige(tester, vorbereiten: _tuevAuto);

      await _tippe(tester, find.text('TÜV Auto'));
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Termin löschen?'), findsOneWidget);
      await _tippe(tester, find.text('Löschen').last);

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('TÜV Auto'), findsNothing);
      expect(find.byType(StatusChip), findsNothing);
      expect(find.text('Keine Termine in den nächsten 24 Monaten.'), findsOneWidget);
    });

    _karteTest('nach dem Speichern im Dialog zeigt die Karte die neue Bezeichnung',
        (tester) async {
      await _zeige(tester, vorbereiten: _tuevAuto);

      await _tippe(tester, find.text('TÜV Auto'));
      await tester.enterText(find.widgetWithText(TextFormField, 'Termin'), 'TÜV Motorrad');
      await _tippe(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      expect(_zeilen(tester), ['TÜV Motorrad']);
      expect(find.text('12.01.2027 · Mobilität'), findsOneWidget);
    });

    _karteTest('speichert die gehaltene Eingabetaste den Termin, öffnet sie ihn nicht noch einmal',
        (tester) async {
      await _zeige(tester, vorbereiten: _tuevAuto);
      // „Alle Termine“, dann die Zeile.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Termin'), 'TÜV Motorrad');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(_rahmen(tester, 'TÜV Motorrad'), isNotNull, reason: 'der Fokus steht in der Zeile');
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
    });

    _karteTest('am nächsten Tag rechnet die Karte von selbst neu', (tester) async {
      var tag = testStichtag;
      await _zeige(tester, stichtag: () => tag, vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: _am(1),
              termin: 'Reifen wechseln',
              bereich: const Value('Mobilität'),
            ));
      });
      expect(_chip(tester, 'Reifen wechseln'), ('morgen', StatusTyp.warnung, 'Dringend'));

      tag = _am(2);
      _anbieter(tester).invalidate(stichtagProvider);
      await tester.pumpAndSettle();

      expect(_chip(tester, 'Reifen wechseln'), ('Überfällig', StatusTyp.kritisch, 'gestern'));
    });

    _karteTest('fehlt die Zeile des eigenen Termins, öffnet sich die Terminliste',
        (tester) async {
      final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit([3]))));

      await _tippe(tester, find.text('Termin in 3 Tagen'));
      expect(ziele, ['termine']);
      expect(find.byType(Dialog), findsNothing);
    });

    _karteTest('„Alle Termine“ führt zur Terminliste; der Pfeil steht hinter dem Text',
        (tester) async {
      final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit([3]))));

      final knopf = find.ancestor(of: find.text('Alle Termine'), matching: find.byType(TextButton));
      expect(
        tester.getCenter(find.descendant(of: knopf, matching: find.byIcon(Icons.chevron_right))).dx,
        greaterThan(tester.getCenter(find.text('Alle Termine')).dx),
      );
      await _tippe(tester, find.text('Alle Termine'));
      expect(ziele, ['termine']);
    });

    _karteTest('der Pfeil von „Alle Termine“ steht über den Pfeilen der Zeilen', (tester) async {
      await _zeige(tester, ueberschreiben: _mit(AsyncData(_liste([
        Termineintrag.kuendigungsfrist(
            vertrag: 'Internet', aktiv: true, kuendigenBis: _am(1), vertragId: 1),
      ]))));

      final pfeile = find.byIcon(Icons.chevron_right);
      expect(pfeile, findsNWidgets(2));
      final kopf = tester.getCenter(pfeile.first).dx;
      final zeile = tester.getCenter(pfeile.last).dx;
      // Der Knopf behält rechts einen kleinen Rand für seine Hervorhebung.
      expect(zeile - kopf, inInclusiveRange(0, 4));
    });

    _karteTest('Fokus umrandet die Zeile, Überfahren hinterlegt sie nur', (tester) async {
      await _zeige(tester, ueberschreiben: _mit(AsyncData(_listeMit([3, 4]))));
      final zeile =
          find.ancestor(of: find.text('Termin in 3 Tagen'), matching: find.byType(InkWell));
      expect(tester.widget<InkWell>(zeile).focusColor, Colors.transparent);
      expect(_rahmen(tester, 'Termin in 3 Tagen'), isNull);

      // „Alle Termine“, dann die erste Zeile.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final rand = _rahmen(tester, 'Termin in 3 Tagen');
      expect(rand?.top.color, AppFarben.primaer);
      expect(rand?.left.color, AppFarben.primaer);
      expect(_rahmen(tester, 'Termin in 4 Tagen'), isNull);
      // Der Rahmen steht neben der Zeile und berührt die Bezeichnung nicht.
      final rahmenLinks = tester.getTopLeft(_rahmenFinder('Termin in 3 Tagen')).dx;
      expect(tester.getTopLeft(find.text('Termin in 3 Tagen')).dx - rahmenLinks,
          greaterThanOrEqualTo(4));

      // Die Maus über der anderen Zeile umrandet diese nicht.
      final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(maus.removePointer);
      await maus.addPointer(location: tester.getCenter(find.text('Termin in 4 Tagen')));
      await tester.pumpAndSettle();
      expect(_rahmen(tester, 'Termin in 4 Tagen'), isNull);
      expect(_rahmen(tester, 'Termin in 3 Tagen'), isNotNull);

      // Wandert der Fokus weiter, verschwindet der Rahmen mit ihm.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_rahmen(tester, 'Termin in 3 Tagen'), isNull);
      expect(_rahmen(tester, 'Termin in 4 Tagen'), isNotNull);
    });

    _karteTest('mit der Tastatur: Tab erreicht „Alle Termine“, die Zeilen und die Fußzeile',
        (tester) async {
      final ziele = await _zeige(tester, ueberschreiben: _mit(AsyncData(_liste([
        Termineintrag.kuendigungsfrist(
            vertrag: 'Internet', aktiv: true, kuendigenBis: _am(1), vertragId: 1),
        Termineintrag.postenFaellig(
            ausgabe: true, postenId: 1, bezeichnung: 'Hausgeld', betrag: 300, datum: _am(2)),
        for (var t = 3; t <= 7; t++) _eigener(t),
      ]))));

      Future<void> taste(LogicalKeyboardKey k) async {
        await tester.sendKeyEvent(k);
        await tester.pumpAndSettle();
      }

      /// Ob der Fokus in dem Bereich steht, der [text] enthält.
      bool fokusBei(String text) {
        final kontext = FocusManager.instance.primaryFocus?.context;
        if (kontext == null) return false;
        return find
            .descendant(
              of: find.byElementPredicate((e) => identical(e, kontext)),
              matching: find.text(text),
            )
            .evaluate()
            .isNotEmpty;
      }

      await taste(LogicalKeyboardKey.tab);
      expect(fokusBei('Alle Termine'), isTrue);
      await taste(LogicalKeyboardKey.enter);
      expect(ziele, ['termine']);

      await taste(LogicalKeyboardKey.tab);
      expect(fokusBei('Kündigungsfrist: Internet'), isTrue);
      await taste(LogicalKeyboardKey.enter);
      expect(ziele, ['termine', 'vertraege']);

      await taste(LogicalKeyboardKey.tab);
      expect(fokusBei('Ausgabe fällig: Hausgeld (${euro(300)})'), isTrue);
      await taste(LogicalKeyboardKey.enter);
      expect(ziele, ['termine', 'vertraege', 'ausgaben']);

      for (var i = 0; i < 4; i++) {
        await taste(LogicalKeyboardKey.tab);
      }
      expect(fokusBei('Termin in 6 Tagen'), isTrue);
      await taste(LogicalKeyboardKey.tab);
      expect(fokusBei('+ 1 weiterer dringender Termin'), isTrue);
      await taste(LogicalKeyboardKey.enter);
      expect(ziele, ['termine', 'vertraege', 'ausgaben', 'termine']);
    });
  });

  group('Breiten', () {
    const lang = 'Sonderkündigung wegen Preiserhöhung prüfen: Strom Haushalt mit sehr langem '
        'Namen, der in keine Zeile der Karte passt, auch nicht im breiten Fenster';

    _karteTest('eine lange Bezeichnung endet mit „…“ und steht ganz im Tooltip', (tester) async {
      await _zeige(
        tester,
        breite: 402,
        ueberschreiben: _mit(AsyncData(_liste([_eigener(2, 'TÜV'), _eigener(12, lang)]))),
      );

      final text = tester.widget<Text>(find.text(lang));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      final tooltip = tester.widget<Tooltip>(
        find.ancestor(of: find.text(lang), matching: find.byType(Tooltip)).first,
      );
      expect(tooltip.message, lang);
      expect(tooltip.constraints?.maxWidth, 420);
      expect(tooltipMit('TÜV'), findsNothing);
    });

    _karteTest('die lange Bezeichnung zur Grundsicherung im Alter steht ganz im Tooltip',
        (tester) async {
      const name = 'Grundsicherung beim Sozialamt klären – bewilligt bis 31.12.2027';
      await _zeige(
        tester,
        breite: 402,
        ueberschreiben: _mit(AsyncData(_liste([
          Termineintrag.weiterantrag(
              bewilligungId: 1,
              bezeichnung: name,
              tag: DateTime.utc(2027, 11, 1),
              bewilligtBis: DateTime.utc(2027, 12, 31)),
        ]))),
      );
      expect(tester.takeException(), isNull);
      expect(tester.renderObject<RenderParagraph>(find.text(name)).didExceedMaxLines, isTrue);
      expect(tooltipMit(name), findsOneWidget);
      expect(find.text('01.11.2027 · Zuschüsse'), findsOneWidget);
    });

    _karteTest('über die Grenze hinweg: Tooltip genau dann, wenn die Bezeichnung gekürzt ist',
        (tester) async {
      const satz = 'Sonderkündigung wegen Preiserhöhung prüfen: Strom Haushalt';
      var liste = _liste(const []);
      await _zeige(tester, breite: 402, ueberschreiben: [
        terminlisteProvider.overrideWith((ref) => AsyncData(liste)),
        terminVorschauProvider.overrideWithValue(24),
      ]);

      // Je sechs Anfänge des Satzes, jeder ein Zeichen länger als der vorige.
      var gekuerzt = 0;
      var ganz = 0;
      for (var start = 16; start <= satz.length; start += 6) {
        final namen = [
          for (var n = start; n < start + 6 && n <= satz.length; n++) satz.substring(0, n),
        ];
        liste = _liste([for (final b in namen) _eigener(12, b)]);
        _anbieter(tester).invalidate(terminlisteProvider);
        await tester.pumpAndSettle();

        for (final b in namen) {
          final abgeschnitten =
              tester.renderObject<RenderParagraph>(find.text(b)).didExceedMaxLines;
          expect(tooltipMit(b).evaluate().isNotEmpty, abgeschnitten, reason: '„$b“');
          abgeschnitten ? gekuerzt++ : ganz++;
        }
      }
      expect(gekuerzt, greaterThan(0));
      expect(ganz, greaterThan(0));
    });

    _karteTest('mit anderthalbfacher Schrift wachsen die Zeilen, statt überzulaufen',
        (tester) async {
      await _zeige(tester, vorbereiten: ladeMappe, breite: 402, schrift: 1.5);

      expect(tester.takeException(), isNull);
      expect(find.byType(StatusChip), findsNWidgets(6));
      final zeile = find.ancestor(
        of: find.text('Abrechnung: Nebenkostenabrechnung'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(zeile).height, greaterThan(48));
    });

    for (final (breite, fenster) in [
      (402.0, const Size(1440, 960)),
      (556.0, const Size(1440, 960)),
      (788.0, const Size(1100, 700)),
    ]) {
      _karteTest('mit den Beispieldaten in $breite Breite (Fenster ${fenster.width.round()} × '
          '${fenster.height.round()}) läuft nichts über', (tester) async {
        await _zeige(tester, vorbereiten: ladeMappe, breite: breite, fenster: fenster);

        expect(tester.takeException(), isNull);
        final karte = find.byType(Terminkarte);
        expect(tester.getSize(karte).width, breite);
        expect(tester.getBottomLeft(karte).dy, lessThanOrEqualTo(fenster.height));
        expect(find.byType(StatusChip), findsNWidgets(6));
        expect(find.text('+ 25 weitere Termine'), findsOneWidget);
        // Die Zeilen sind gleich hoch wie im Entwurf, gleich wie schmal.
        for (final zeile in tester.widgetList<InkWell>(find.descendant(
          of: karte,
          matching: find.ancestor(of: find.byType(StatusChip), matching: find.byType(InkWell)),
        ))) {
          expect(tester.getSize(find.byWidget(zeile)).height, 48);
        }
      });
    }
  });

  group('mit den Beispieldaten der Mappe', () {
    _karteTest('zeigt die Karte die sechs dringenden Termine und „+ 25 weitere Termine“',
        (tester) async {
      await _zeige(tester, vorbereiten: ladeMappe);

      expect(_zeilen(tester), [
        'Abrechnung: Nebenkostenabrechnung',
        'Kündigungsfrist: Internet & Festnetz',
        'Kündigungsfrist: Streaming-Abo',
        'Freistellungsauftrag & Sparer-Pauschbetrag prüfen',
        'Zählerstände zum Jahresende ablesen',
        'Beitrag fällig: Kfz-Versicherung (${euro(540)})',
      ]);
      expect(_chip(tester, 'Abrechnung: Nebenkostenabrechnung'),
          ('Überfällig', StatusTyp.kritisch, 'vor 19 Tagen'));
      for (final b in [
        'Kündigungsfrist: Internet & Festnetz',
        'Kündigungsfrist: Streaming-Abo',
        'Freistellungsauftrag & Sparer-Pauschbetrag prüfen',
        'Zählerstände zum Jahresende ablesen',
      ]) {
        expect(_chip(tester, b), ('in 28 Tagen', StatusTyp.warnung, 'Dringend'), reason: b);
      }
      expect(_chip(tester, 'Beitrag fällig: Kfz-Versicherung (${euro(540)})'),
          ('in 30 Tagen', StatusTyp.warnung, 'Dringend'));
      expect(find.text('14.11.2026 · Abrechnungen'), findsOneWidget);
      expect(find.text('02.01.2027 · Verträge'), findsOneWidget);
      expect(find.text('+ 25 weitere Termine'), findsOneWidget);
      expect(find.text(_satz), findsNothing);
    });

    _karteTest('Klicks führen wie in der Terminliste', (tester) async {
      final ziele = await _zeige(tester, vorbereiten: ladeMappe);

      await _tippe(tester, find.text('Kündigungsfrist: Internet & Festnetz'));
      await _tippe(tester, find.text('Abrechnung: Nebenkostenabrechnung'));
      await _tippe(tester, find.text('+ 25 weitere Termine'));
      expect(ziele, ['vertraege', 'jahresplan', 'termine']);

      await _tippe(tester, find.text('Freistellungsauftrag & Sparer-Pauschbetrag prüfen'));
      expect(find.text('Termin bearbeiten'), findsOneWidget);
      expect(ziele, ['vertraege', 'jahresplan', 'termine']);
    });
  });
}
