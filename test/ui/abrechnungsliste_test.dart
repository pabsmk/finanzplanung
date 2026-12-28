// Die Liste aller Abrechnungen, die Auswahl über einer einzelnen und der Rahmen
// des Bereichs „Nebenkosten“ darum herum.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/abrechnungsliste.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/nebenkosten_beispiel.dart' as beispiel;
import 'abrechnungen_daten.dart';
import 'test_app.dart';

const _langerName = 'Ferienwohnung Müritz mit Bootssteg, Gartenhaus und Stellplatz';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<AppDatenbank> _starte(
  WidgetTester tester, {
  required Future<void> Function(AppDatenbank db) vorbereiten,
  DateTime? heute,
  Size? fenster,
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(
    tester,
    vorbereiten: vorbereiten,
    uhr: () => heute ?? DateTime(2027, 12, 1, 8),
    ueberschreiben: ueberschreiben,
  );
  if (fenster != null) {
    tester.view.physicalSize = fenster;
    await tester.pumpAndSettle();
  }
  await _tippe(tester, find.text('Zähler & Nebenkosten'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
  await _waehleWohnung(tester, null);
  return db;
}

Future<void> _setze(AppDatenbank db, int id, NebenkosteneckdatenCompanion daten) =>
    (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).write(daten);

/// Ein Tag, den niemand lesen kann.
Future<void> _macheUnlesbar(AppDatenbank db, int id) => db.customUpdate(
      "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = $id",
      updates: {db.nebenkosteneckdaten},
    );

WidgetRef _ref(WidgetTester tester) =>
    tester.element(find.byType(NebenkostenBereich)) as WidgetRef;

Future<void> _waehle(WidgetTester tester, int? id) async {
  final wahl = _ref(tester).read(nebenkostenwahlProvider.notifier);
  id == null ? wahl.zeigeListe() : wahl.waehle(id);
  await tester.pumpAndSettle();
}

Future<void> _waehleWohnung(WidgetTester tester, int? id) async {
  _ref(tester).read(wohnungsspeicherProvider.notifier).zeige(id);
  await tester.pumpAndSettle();
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (
          k.bezeichnung,
          k.wert.replaceAll('\u00A0', ' '),
          k.zusatz.replaceAll('\u00A0', ' '),
        ),
    ];

/// Alle Texte der Liste in der Reihenfolge, in der sie dastehen.
List<String> _listentexte(WidgetTester tester) => [
      for (final t in tester.widgetList<Text>(find.descendant(
        of: find.byType(Abrechnungsuebersicht),
        matching: find.byType(Text),
      )))
        ?t.data?.replaceAll('\u00A0', ' '),
    ];

/// Die Texte der Tabelle [tabelle], ihre Kopfzeile zuerst.
List<String> _tabelle(WidgetTester tester, int tabelle) => [
      for (final t in tester.widgetList<Text>(find.descendant(
        of: find.byType(Datentabelle).at(tabelle),
        matching: find.byType(Text),
      )))
        ?t.data?.replaceAll('\u00A0', ' '),
    ];

List<String> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(find.descendant(
        of: find.byType(NebenkostenBereich),
        matching: find.byType(Hinweisband),
      )))
        b.text,
    ];

/// Auch ein Tooltip, den Vorlesehilfen nicht bekommen; [find.byTooltip] kennt ihn nicht.
Finder _tooltip(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

/// Das Menü einer Zeile der Liste; auch die Zeile einer einzigen Wohnung hat eines.
Future<void> _oeffneMenue(WidgetTester tester, int zeile) => _tippe(
      tester,
      find
          .descendant(
            of: find.byType(Abrechnungsuebersicht),
            matching: find.byTooltip('Weitere Aktionen'),
          )
          .at(zeile),
    );

List<String> _menue(WidgetTester tester) => [
      for (final e in tester.widgetList<Text>(find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.byType(Text),
      )))
        e.data!,
    ];

IconButton _pfeil(WidgetTester tester, String tooltip) => tester.widget<IconButton>(
      find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
    );

String _auswahl(WidgetTester tester) => tester
    .widget<Text>(find.descendant(
      of: find.descendant(
        of: find.byType(Abrechnungsauswahl),
        matching: find.bySubtype<OutlinedButton>(),
      ),
      matching: find.byType(Text),
    ))
    .data!;

Future<int> _ersteWohnung(AppDatenbank db) async => (await db.select(db.objekte).get()).first.id;

/// Eine Abrechnung über das Jahr 2026, von der nur die Art zählt.
({Nebenkostenuebersicht sicht, Nebenkostenstand stand}) _derArt(int id, Abrechnungsart art) {
  final abrechnung = beispiel.abrechnung(
    id,
    Eckdaten(
      wohnform: switch (art) {
        Abrechnungsart.hausgeld => Wohnform.eigentumswohnung,
        Abrechnungsart.hauskosten => Wohnform.eigenheim,
        _ => Wohnform.miete,
      },
      art: art.wert,
      von: DateTime.utc(2026),
      bis: DateTime.utc(2026, 12, 31),
    ),
  );
  return (
    sicht: Nebenkostenuebersicht(
      id: id,
      zeile: null,
      wohnung: null,
      positionen: const [],
      ergebnis: abrechnung.ergebnis,
      paragraf35a: const AsyncLoading(),
      prueftermin: null,
      prueftitel: null,
      haken: null,
      urspruenglichId: null,
      ersetztDurchId: null,
    ),
    stand: abrechnung,
  );
}

void main() {
  test('Liste und vorgewählte Abrechnung ordnen die Arten gleich', () {
    const folge = [
      Abrechnungsart.beides,
      Abrechnungsart.betriebskosten,
      Abrechnungsart.heizkosten,
      Abrechnungsart.hausgeld,
      Abrechnungsart.hauskosten,
    ];
    expect(folge.toSet(), Abrechnungsart.values.toSet());
    // Entschiede die Nummer, stünde die letzte zuerst.
    final alle = [for (final (i, art) in folge.indexed) _derArt(i + 1, art)];
    Abrechnungsliste ab(int stelle) => Abrechnungsliste(
          lesbare: [for (final a in alle.skip(stelle)) a.sicht],
          staende: [for (final a in alle.skip(stelle)) a.stand],
        );
    expect(
      [
        for (final z in abrechnungsgruppen(ab(0), wohnungen: const []).single.zeilen)
          z.abrechnung!.ergebnis.eckdaten.wirksameArt,
      ],
      folge,
    );
    // Fehlt die umfassendste, ist die nächste der Folge zu sehen.
    expect(
      [
        for (var i = 0; i < folge.length; i++)
          gezeigteAbrechnung(ab(i), const OhneWahl(), alleWohnungen: false),
      ],
      [1, 2, 3, 4, 5],
    );
  });

  group('Liste', () {
    testWidgets('ordnet nach Jahren, die ersetzte steht unter ihrer Berichtigung',
        (tester) async {
      await _starte(tester, vorbereiten: ladeVierAbrechnungen);
      final texte = _listentexte(tester);
      expect(texte.first, 'Alle Abrechnungen');
      expect(
        texte.where((t) => const {
              '2026', '2025', 'Hausgeldabrechnung', 'Betriebs- und Heizkosten',
              'Betriebs- und Heizkosten (berichtigt)',
            }.contains(t)),
        [
          '2026', 'Hausgeldabrechnung', 'Betriebs- und Heizkosten (berichtigt)',
          'Betriebs- und Heizkosten', '2025', 'Betriebs- und Heizkosten',
        ],
      );
      expect(_tabelle(tester, 0).take(6), [
        'Abrechnung', 'Wohnung', 'Vorauszahlungen', 'Kosten', 'Ergebnis', 'Prüfung',
      ]);
      // 120 € und die Hälfte von 200 €; die ersetzten 300 € zählen nicht.
      expect(texte, contains('Nachzahlung 220,00 €'));
      expect(texte, contains('mit eurem Anteil gerechnet'));
      expect(texte, contains('dein Teil (½): 100,00 €'));
      expect(texte.where((t) => t == 'ersetzt'), hasLength(1));
      expect(texte.where((t) => t == 'offen'), hasLength(3));
      expect(_kennzahlen(tester), [
        ('Ergebnis 2026', 'Nachzahlung 220,00 €', 'aus 2 Abrechnungen'),
        ('Vorauszahlungen 2026', '–', ''),
        ('Noch ohne Ergebnis', '0', 'alle haben ein Ergebnis'),
        ('Prüfung offen', '3', 'von 3 Abrechnungen'),
      ]);
      expect(find.byType(Abrechnungsauswahl), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Spalte „Wohnung“ steht nur da, wenn alle zu sehen sind', (tester) async {
      late Wohnungspaar w;
      await _starte(tester, vorbereiten: (db) async => w = await ladeVierAbrechnungen(db));
      await _waehleWohnung(tester, w.wohnung);
      expect(find.text('Alle Abrechnungen'), findsNothing);
      await _waehle(tester, null);
      expect(_tabelle(tester, 0), isNot(contains('Wohnung')));
      expect(_listentexte(tester), isNot(contains('Hausgeldabrechnung')));
      expect(_kennzahlen(tester).first,
          ('Ergebnis 2026', 'Nachzahlung 120,00 €', 'aus 1 Abrechnung'));
      await beendeApp(tester);
    });

    testWidgets('„ersetzt“ nennt beim Zeigen die zählende Fassung und die Prüfung',
        (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await ladeVierAbrechnungen(db);
        await trageAbrechnungEin(
          db, 5,
          wohnung: await _ersteWohnung(db), jahr: 2026, laut: -90, berichtigt: 3,
        );
      });
      expect(find.text('ersetzt'), findsNWidgets(2));
      expect(
        find.byTooltip('Zählt nicht mehr, ersetzt durch eine berichtigte Abrechnung\n'
            'Prüfung: offen'),
        findsNWidgets(2),
      );
      await tester.runAsync(() => _setze(
            db, 5,
            NebenkosteneckdatenCompanion(abrechnungVom: Value(DateTime.utc(2027, 5, 3))),
          ));
      await tester.pumpAndSettle();
      // Beide nennen die, die heute zählt, nicht die nächste der Kette.
      expect(
        find.byTooltip('Zählt nicht mehr, ersetzt durch die Abrechnung vom 03.05.2027\n'
            'Prüfung: offen'),
        findsNWidgets(2),
      );
      // Die jüngere Fassung steht über der älteren.
      final texte = _tabelle(tester, 0);
      expect(
        texte.where((t) => t.startsWith('Nachzahlung')),
        ['Nachzahlung 90,00 €', 'Nachzahlung 120,00 €', 'Nachzahlung 300,00 €'],
      );
      await beendeApp(tester);
    });

    testWidgets('ohne Ergebnis, ohne Zeitraum, vorläufig und die Stände der Prüfung',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        for (final (id, jahr) in [(1, 2026), (2, 2025), (3, 2024), (4, 2020)]) {
          await trageAbrechnungEin(db, id, wohnung: w.wohnung, jahr: jahr);
        }
        await _setze(db, 1, const NebenkosteneckdatenCompanion(
          vorauszahlungSumme: Value(1900), vorauszahlungAngerechnet: Value(1800),
        ));
        await _setze(
          db, 2,
          NebenkosteneckdatenCompanion(einwendungAm: Value(DateTime.utc(2027, 1, 5))),
        );
        await _setze(
          db, 3,
          NebenkosteneckdatenCompanion(erledigtAm: Value(DateTime.utc(2027, 1, 5))),
        );
        await _setze(
          db, 4,
          const NebenkosteneckdatenCompanion(von: Value(null), bis: Value(null)),
        );
        await trageAbrechnungEin(
          db, 5,
          wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', laut: -80,
        );
      });
      final texte = _listentexte(tester);
      expect(texte, contains('Nachschuss 80,00 € · 1 noch ohne Ergebnis'));
      expect(texte, contains('vorläufig'));
      expect(texte, contains('angerechnet'));
      expect(texte, contains('1.800,00 €'));
      expect(texte, contains('Ohne Zeitraum'));
      expect(texte, contains('kein Zeitraum eingetragen'));
      expect(texte, contains('Einwendung erhoben'));
      expect(texte, contains('abgeschlossen'));
      expect(_kennzahlen(tester).first,
          ('Ergebnis 2026', 'Nachschuss 80,00 €', 'aus 1 Abrechnung · vorläufig'));
      expect(_kennzahlen(tester)[2], ('Noch ohne Ergebnis', '4', 'von 5 Abrechnungen'));
      await beendeApp(tester);
    });

    testWidgets('Vorauszahlungen: 0,00 € nur, wenn 0 eingetragen ist, sonst ein Strich',
        (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await ladeVierAbrechnungen(db);
        // Ohne Ergebnis zählt sie nicht mit, auch nicht mit ihrer Vorauszahlung.
        await trageAbrechnungEin(db, 5, wohnung: await _ersteWohnung(db), jahr: 2026);
        await _setze(db, 5, const NebenkosteneckdatenCompanion(vorauszahlungSumme: Value(700)));
      });
      expect(_kennzahlen(tester).first,
          ('Ergebnis 2026', 'Nachzahlung 220,00 €', 'aus 2 Abrechnungen'));
      expect(_kennzahlen(tester)[1], ('Vorauszahlungen 2026', '–', ''));
      for (final (betrag, text) in [(0.0, '0,00 €'), (3600.0, '1.800,00 €')]) {
        await tester.runAsync(() => _setze(
              db, 4,
              NebenkosteneckdatenCompanion(vorauszahlungSumme: Value(betrag)),
            ));
        await tester.pumpAndSettle();
        expect(_kennzahlen(tester)[1],
            ('Vorauszahlungen 2026', text, 'mit eurem Anteil gerechnet'));
      }
      await beendeApp(tester);
    });

    testWidgets('ganz ohne Ergebnis steht ein Strich ohne Jahr', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.wohnung, jahr: 2026);
        await trageAbrechnungEin(db, 2, wohnung: w.ferienhaus, jahr: 2025);
      });
      expect(_kennzahlen(tester), [
        ('Ergebnis', '–', 'noch kein Ergebnis'),
        ('Vorauszahlungen', '–', ''),
        ('Noch ohne Ergebnis', '2', 'von 2 Abrechnungen'),
        ('Prüfung offen', '2', 'von 2 Abrechnungen'),
      ]);
      await beendeApp(tester);
    });

    testWidgets('ein Klick und die Eingabetaste öffnen, das Menü führt zu jedem Dialog',
        (tester) async {
      final db = await _starte(tester, vorbereiten: ladeVierAbrechnungen);
      await _tippe(tester, find.text('Hausgeldabrechnung'));
      expect(_auswahl(tester), 'Hausgeldabrechnung 2026 · Ferienhaus');
      await _tippe(tester, find.text('Alle anzeigen'));

      final zeile = find.ancestor(
        of: find.text('Betriebs- und Heizkosten (berichtigt)'),
        matching: find.byType(InkWell),
      );
      Focus.of(tester.element(find.descendant(
        of: zeile.first,
        matching: find.byType(Text),
      ).first))
          .requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2026 (berichtigt) · Wohnung');
      await _tippe(tester, find.text('Alle anzeigen'));

      await _oeffneMenue(tester, 0);
      expect(_menue(tester), ['Öffnen', 'Eckdaten ändern', 'Berichtigung anlegen', 'Löschen …']);
      await _tippe(tester, find.text('Eckdaten ändern'));
      expect(find.text('Hausgeldabrechnung 2026 · Ferienhaus'), findsWidgets);
      await _tippe(tester, find.text('Abbrechen'));
      // Eine ersetzte wird nicht noch einmal berichtigt.
      await _oeffneMenue(tester, 2);
      expect(_menue(tester), ['Öffnen', 'Eckdaten ändern', 'Löschen …']);
      await _tippe(tester, find.text('Löschen …'));
      expect(find.text('Abrechnung löschen?'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _oeffneMenue(tester, 3);
      await _tippe(tester, find.text('Öffnen'));
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2025 · Wohnung');
      await _tippe(tester, find.text('Alle anzeigen'));

      // Ohne Rückfrage; danach stehen die Eckdaten der neuen offen.
      await _oeffneMenue(tester, 3);
      await _tippe(tester, find.text('Berichtigung anlegen'));
      expect(find.text('Betriebs- und Heizkosten 2025 (berichtigt) angelegt.'), findsOneWidget);
      expect(find.text('Abrechnung erhalten am'), findsWidgets);
      final alle = (await tester.runAsync(() => db.select(db.nebenkosteneckdaten).get()))!;
      expect(alle.last.berichtigtId, 1);
      await beendeApp(tester);
    });

    testWidgets('scheitert die Berichtigung, steht der Grund als Meldung da', (tester) async {
      final db = await _starte(tester, vorbereiten: ladeVierAbrechnungen);
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER stoerung BEFORE INSERT ON nebenkosteneckdaten '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
          ));
      await _oeffneMenue(tester, 0);
      await _tippe(tester, find.text('Berichtigung anlegen'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
      expect(find.textContaining('gestört'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine nicht lesbare steht mit ihrem Grund am Ende', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await ladeVierAbrechnungen(db);
        await _macheUnlesbar(db, 1);
      });
      final texte = _listentexte(tester);
      expect(texte.indexOf('Nicht lesbar'), greaterThan(texte.indexOf('2026')));
      expect(texte, contains('Abrechnung nicht lesbar'));
      expect(_kennzahlen(tester).first.$3, 'aus 2 Abrechnungen · 1 Abrechnung nicht lesbar');
      expect(_kennzahlen(tester)[2], ('Noch ohne Ergebnis', '0', 'von 2 Abrechnungen'));
      await _oeffneMenue(tester, 3);
      expect(_menue(tester), ['Öffnen', 'Löschen …']);
      await _tippe(tester, find.text('Öffnen'));
      expect(_baender(tester).single, startsWith('Diese Abrechnung lässt sich nicht lesen. ('));
      expect(_auswahl(tester), 'Abrechnung nicht lesbar');
      expect(_kennzahlen(tester).map((k) => k.$2).toSet(), {'–'});
      await _tippe(tester, find.text('Abrechnung löschen …'));
      expect(find.textContaining('Die nicht lesbare Abrechnung'), findsOneWidget);
      await _tippe(tester, find.text('Löschen'));
      // Danach steht wieder die Liste da, ohne sie.
      expect(find.text('Alle Abrechnungen'), findsOneWidget);
      expect(find.text('Nicht lesbar'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('sind alle unlesbar, steht jede da; die einzige lässt sich löschen',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final wohnung = await _ersteWohnung(db);
        await trageAbrechnungEin(db, 1, wohnung: wohnung, jahr: 2025);
        await trageAbrechnungEin(db, 2, wohnung: wohnung, jahr: 2026);
        await _macheUnlesbar(db, 1);
        await _macheUnlesbar(db, 2);
      });
      expect(find.text('Abrechnung nicht lesbar'), findsNWidgets(2));
      expect(_kennzahlen(tester).map((k) => k.$2).toSet(), {'–'});
      await _oeffneMenue(tester, 0);
      await _tippe(tester, find.text('Löschen …'));
      await _tippe(tester, find.text('Löschen'));
      expect(
        find.textContaining('Die Nebenkostenabrechnung konnte nicht berechnet werden: '),
        findsOneWidget,
      );
      // Kein roter Knopf: Gelöscht wird erst nach der Rückfrage.
      final knopf = find.widgetWithText(TextButton, 'Abrechnung löschen …');
      expect(tester.widget<TextButton>(knopf).style?.foregroundColor, isNull);
      await _tippe(tester, find.text('Abrechnung löschen …'));
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Noch keine Abrechnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('von einem Fehler der Datenbank steht nur die erste Zeile da', (tester) async {
      await _starte(
        tester,
        vorbereiten: ladeVierAbrechnungen,
        ueberschreiben: [
          gezeigteAbrechnungenProvider.overrideWithValue(
            AsyncError(StateError('gesperrt\nSELECT * FROM objekte'), StackTrace.empty),
          ),
        ],
      );
      expect(
        find.text('Die Nebenkostenabrechnung konnte nicht berechnet werden: '
            'Bad state: gesperrt'),
        findsOneWidget,
      );
      expect(find.textContaining('SELECT'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('bleibt nur eine übrig, zeigt der Bereich diese', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final wohnung = await _ersteWohnung(db);
        await trageAbrechnungEin(db, 1, wohnung: wohnung, jahr: 2025);
        await trageAbrechnungEin(db, 2, wohnung: wohnung, jahr: 2026);
      });
      await _tippe(tester, find.text('Alle anzeigen'));
      await _oeffneMenue(tester, 0);
      await _tippe(tester, find.text('Löschen …'));
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Alle Abrechnungen'), findsNothing);
      expect(find.byType(Abrechnungsauswahl), findsNothing);
      expect(find.text('01.01.2025 – 31.12.2025'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine beendete Wohnung ist auch hinter einem langen Namen erkennbar',
        (tester) async {
      await _starte(tester, fenster: const Size(1100, 700), vorbereiten: (db) async {
        final w = await ladeVierAbrechnungen(db, name: _langerName);
        await (db.update(db.objekte)..where((o) => o.id.equals(w.ferienhaus)))
            .write(ObjekteCompanion(beendetAm: Value(DateTime.utc(2027, 3, 31))));
      });
      const ganz = '$_langerName (beendet)';
      final name = find.descendant(of: _tooltip(ganz), matching: find.byType(Text));
      final gezeigt = tester.widget<Text>(name);
      expect(gezeigt.data, allOf(startsWith('Ferienwohnung'), endsWith('… (beendet)')));
      expect(gezeigt.semanticsLabel, ganz);
      // Zwei Zeilen, nicht drei.
      expect(tester.getSize(name).height, lessThanOrEqualTo(40));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('passt der Name einer beendeten Wohnung, steht er ganz und ohne Tooltip da',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final w = await ladeVierAbrechnungen(db, name: 'Haus');
        await (db.update(db.objekte)..where((o) => o.id.equals(w.ferienhaus)))
            .write(ObjekteCompanion(beendetAm: Value(DateTime.utc(2027, 3, 31))));
      });
      expect(_listentexte(tester), contains('Haus (beendet)'));
      expect(_tooltip('Haus (beendet)'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('„ersetzt“ ist blasser beschriftet als ein gewöhnliches Kennzeichen',
        (tester) async {
      await _starte(tester, vorbereiten: ladeVierAbrechnungen);
      expect(tester.widget<Text>(find.text('ersetzt')).style?.color, AppFarben.textTertiaer);
      await beendeApp(tester);
    });
  });

  group('Auswahl', () {
    testWidgets('Pfeile und Menü wechseln, am Rand ist der Pfeil gesperrt', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final wohnung = await _ersteWohnung(db);
        for (final (id, jahr) in [(1, 2024), (2, 2025), (3, 2026)]) {
          await trageAbrechnungEin(db, id, wohnung: wohnung, jahr: jahr);
        }
      });
      // Eine Wohnung: Es steht gleich die zuletzt beendete da, ohne ihren Namen.
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2026');
      expect(_pfeil(tester, 'Spätere Abrechnung').onPressed, isNull);
      await _tippe(tester, find.byTooltip('Frühere Abrechnung'));
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2025');
      await _tippe(tester, find.byTooltip('Frühere Abrechnung'));
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2024');
      expect(_pfeil(tester, 'Frühere Abrechnung').onPressed, isNull);
      await _tippe(tester, find.byTooltip('Spätere Abrechnung'));
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2025');

      await _tippe(tester, find.text('Betriebs- und Heizkosten 2025'));
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      expect(
        find.text('01.01.2026 – 31.12.2026 · noch kein Ergebnis · Prüfung offen'),
        findsOneWidget,
      );
      // Die Pfeiltaste geht von der gewählten aus.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_auswahl(tester), 'Betriebs- und Heizkosten 2024');
      await beendeApp(tester);
    });

    testWidgets('eine ersetzte sagt es und führt zu der, die gilt', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await ladeVierAbrechnungen(db);
        await trageAbrechnungEin(
          db, 5,
          wohnung: await _ersteWohnung(db), jahr: 2026, laut: -90, berichtigt: 3,
        );
      });
      await _waehle(tester, 2);
      expect(
        _baender(tester),
        ['Diese Abrechnung zählt nicht mehr. Es gilt die berichtigte.'],
      );
      await _tippe(tester, find.text('Berichtigte öffnen'));
      expect(
        _ref(tester).read(nebenkostenwahlProvider),
        isA<EineGewaehlt>().having((w) => w.id, 'id', 5),
      );
      expect(_baender(tester), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('eine einzige braucht keine', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await trageAbrechnungEin(db, 1, wohnung: await _ersteWohnung(db), jahr: 2026);
      });
      expect(find.byType(Abrechnungsauswahl), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 passen Liste und Auswahl auch mit langem Namen', (tester) async {
      await _starte(
        tester,
        fenster: const Size(1100, 700),
        vorbereiten: (db) => ladeVierAbrechnungen(db, name: _langerName),
      );
      expect(tester.takeException(), isNull);
      await _waehle(tester, 4);
      expect(tester.takeException(), isNull);
      final feld = find.descendant(
        of: find.byType(Abrechnungsauswahl),
        matching: find.bySubtype<OutlinedButton>(),
      );
      expect(tester.getSize(feld).width, lessThanOrEqualTo(Abrechnungsauswahl.hoechstbreite));
      await _tippe(tester, feld);
      expect(find.byType(MenuItemButton), findsNWidgets(4));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });

  group('Kennzahlen einer Abrechnung', () {
    testWidgets('gemietet: vereinbart, angerechnet und eine Quote', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await trageAbrechnungEin(
          db, 1,
          wohnung: await _ersteWohnung(db), jahr: 2026, laut: -120, handwerker: 1200,
        );
        await _setze(db, 1, const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(90)));
      });
      expect(_kennzahlen(tester), [
        ('Abrechenbare Kosten', '1.200,00 €', 'dein Anteil ohne Herausgerechnetes'),
        ('Vorauszahlungen', '1.080,00 €', '12 Monate × 90,00 €'),
        ('Ergebnis', 'Nachzahlung 120,00 €', 'laut Abrechnung'),
        ('Rechnerische Vorauszahlung', '100,00 €', 'pro Monat, auf 5 € aufgerundet'),
      ]);
      Future<void> setze(NebenkosteneckdatenCompanion daten) async {
        await tester.runAsync(() => _setze(db, 1, daten));
        await tester.pumpAndSettle();
      }

      await setze(const NebenkosteneckdatenCompanion(vorauszahlungSumme: Value(1000)));
      expect(_kennzahlen(tester)[1],
          ('Vorauszahlungen', '1.000,00 €', 'für den Zeitraum vereinbart'));
      await setze(const NebenkosteneckdatenCompanion(
        vorauszahlungAngerechnet: Value(900), ergebnisLautAbrechnung: Value(null),
      ));
      expect(_kennzahlen(tester)[1],
          ('Vorauszahlungen', '900,00 €', 'laut Abrechnung angerechnet'));
      expect(_kennzahlen(tester)[2], ('Ergebnis', 'Nachzahlung 300,00 €', 'nachgerechnet'));
      await beendeApp(tester);
    });

    testWidgets('Hausgeld: Vorschüsse, Rücklage und Rückstand', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(
          db, 1,
          wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', laut: -210, quote: 0.5,
          handwerker: 3000,
        );
        await _setze(db, 1, const NebenkosteneckdatenCompanion(
          vorauszahlungSumme: Value(3600), vorauszahlungRuecklage: Value(600),
        ));
      });
      expect(_kennzahlen(tester), [
        ('Abrechenbare Kosten', '3.600,00 €', 'Kostenanteil und Rücklage'),
        ('Vorschüsse', '3.600,00 €', 'beschlossene Vorschüsse'),
        ('Ergebnis', 'Nachschuss 210,00 €', 'vorläufig · dein Teil (½): 105,00 €'),
        ('Rückstand', '–', 'gezahlte Vorschüsse nicht eingetragen'),
      ]);
      for (final (gezahlt, kennzahl) in [
        (3300.0, ('Rückstand', '300,00 €', 'beschlossen, noch nicht gezahlt')),
        (3600.0, ('Rückstand', 'keiner', '')),
      ]) {
        await tester.runAsync(() => _setze(
              db, 1,
              NebenkosteneckdatenCompanion(vorauszahlungAngerechnet: Value(gezahlt)),
            ));
        await tester.pumpAndSettle();
        expect(_kennzahlen(tester).last, kennzahl);
      }
      await beendeApp(tester);
    });

    testWidgets('eigenes Haus: Kosten statt einer Nachzahlung', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await trageAbrechnungEin(
          db, 1,
          wohnung: await _ersteWohnung(db), jahr: 2026, art: 'hauskosten', handwerker: 240,
        );
        await _setze(
          db, 1,
          const NebenkosteneckdatenCompanion(wohnform: Value('Eigenheim')),
        );
      });
      expect(_kennzahlen(tester).take(3), [
        ('Abrechenbare Kosten', '240,00 €', 'dein Anteil'),
        ('Vorauszahlungen', '–', 'keine eingetragen'),
        ('Ergebnis', 'Kosten 240,00 €', 'nachgerechnet'),
      ]);
      await beendeApp(tester);
    });

    for (final (fall, monat, vorauszahlungen, ergebnis) in [
      ('neben dem Vereinbarten', 100.0, '1.200,00 €', null),
      ('allein', 0.0, '–', 'Kosten 240,00 €'),
    ]) {
      testWidgets('eigenes Haus: ein angerechneter Betrag zählt nicht, $fall', (tester) async {
        await _starte(tester, vorbereiten: (db) async {
          final wohnung = await _ersteWohnung(db);
          for (final jahr in [2025, 2026]) {
            await trageAbrechnungEin(
              db, jahr,
              wohnung: wohnung, jahr: jahr, art: 'hauskosten', handwerker: 240,
            );
            await _setze(db, jahr, NebenkosteneckdatenCompanion(
              wohnform: const Value('Eigenheim'),
              vorauszahlungMonat: Value(monat),
              vorauszahlungAngerechnet: const Value(1000),
            ));
          }
        });
        final karten = _kennzahlen(tester);
        expect(karten[1].$2, vorauszahlungen);
        expect(karten[1].$3, monat == 0 ? 'keine eingetragen' : isNot(contains('angerechnet')));
        if (ergebnis != null) expect(karten[2].$2, ergebnis);
        await _waehle(tester, null);
        final texte = _listentexte(tester);
        expect(texte, contains(vorauszahlungen));
        expect(texte, isNot(contains('angerechnet')));
        expect(texte, isNot(contains('1.000,00 €')));
        await beendeApp(tester);
      });
    }

    testWidgets('ohne Kosten und Zeitraum steht nichts Erfundenes da', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await trageAbrechnungEin(db, 1, wohnung: await _ersteWohnung(db), jahr: 2026);
        await _setze(
          db, 1,
          const NebenkosteneckdatenCompanion(von: Value(null), bis: Value(null)),
        );
      });
      expect(_kennzahlen(tester), [
        ('Abrechenbare Kosten', '–', 'noch nicht eingetragen'),
        ('Vorauszahlungen', '–', 'keine eingetragen'),
        ('Ergebnis', '–', 'noch kein Ergebnis'),
        ('Rechnerische Vorauszahlung', '–', 'noch nicht zu rechnen'),
      ]);
      expect(_baender(tester), ['Zeitraum fehlt noch.']);
      await beendeApp(tester);
    });
  });

  group('Rahmen', () {
    testWidgets('leise Zeilen legen das fehlende Jahr an und merken den Termin vor',
        (tester) async {
      await _starte(tester, vorbereiten: ladeVierAbrechnungen, heute: DateTime(2028, 1, 5, 8));
      expect(
        find.text('Wohnung: Für 2027 ist noch keine Abrechnung angelegt.'),
        findsOneWidget,
      );
      expect(
        find.text('Ferienhaus: Termin für die nächste Hausgeldabrechnung:'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Merktermin anlegen …'));
      expect(find.byType(Dialog), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(tester, find.text('Anlegen'));
      expect(
        tester
            .widget<TextFormField>(find.ancestor(
              of: find.text('Zeitraum von'),
              matching: find.byType(TextFormField),
            ))
            .controller!
            .text,
        '01.01.2027',
      );
      await beendeApp(tester);
    });

    testWidgets('das Infozeichen bleibt am Satz, auch wenn der Knopf umbricht', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _starte(
        tester,
        fenster: const Size(1100, 700),
        vorbereiten: (db) => ladeVierAbrechnungen(db, name: _langerName),
        heute: DateTime(2028, 1, 5, 8),
      );
      final satz = tester.getRect(
        find.text('$_langerName: Termin für die nächste Hausgeldabrechnung:'),
      );
      final zeichen = tester.getRect(_tooltip(textMerktermin));
      expect(zeichen.left, closeTo(satz.right, 1));
      expect(zeichen.center.dy, closeTo(satz.center.dy, 1));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('unter den leisen Zeilen ist vor der Liste weniger Platz als vor Karten',
        (tester) async {
      await _starte(tester, vorbereiten: ladeVierAbrechnungen, heute: DateTime(2028, 1, 5, 8));
      double abstand() => tester
          .widgetList<Padding>(find.ancestor(
            of: find.text('Anlegen'),
            matching: find.byType(Padding),
          ))
          .map((p) => p.padding)
          .whereType<EdgeInsets>()
          .firstWhere((p) => p.top == 0 && p.left == 0 && p.bottom >= 16)
          .bottom;
      expect(abstand(), 16);
      await beendeApp(tester);

      await _starte(
        tester,
        vorbereiten: (db) async =>
            trageAbrechnungEin(db, 1, wohnung: await _ersteWohnung(db), jahr: 2026),
        heute: DateTime(2028, 1, 5, 8),
      );
      expect(abstand(), 24);
      await beendeApp(tester);
    });

    testWidgets('nach abgelaufener Frist steht der Satz darunter, ohne Gewähr', (tester) async {
      await _starte(
        tester,
        heute: DateTime(2028, 1, 5, 8),
        vorbereiten: (db) async => trageAbrechnungEin(
          db, 1,
          wohnung: await _ersteWohnung(db), jahr: 2025,
        ),
      );
      expect(find.text('Für 2026 ist noch keine Abrechnung angelegt.'), findsOneWidget);
      final satz = find.text(abrechnungFehltText(
        frist: DateTime.utc(2027, 12, 31),
        beendetAm: null,
        stichtag: DateTime.utc(2028, 1, 5),
      ));
      expect(satz, findsOneWidget);
      // Auch die Karte „Abrechnung & Eckdaten“ nennt ihn, an ihrer eigenen Frist.
      expect(
        find.descendant(
          of: find.ancestor(of: satz, matching: find.byType(Column)).first,
          matching: find.text(textOhneGewaehr),
        ),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('zu einer Wohnung ohne Abrechnung steht ihr Name da', (tester) async {
      late Wohnungspaar w;
      final db = await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.wohnung, jahr: 2026);
      });
      await _waehleWohnung(tester, w.ferienhaus);
      expect(find.text('Zu „Ferienhaus“ gibt es noch keine Abrechnung'), findsOneWidget);
      expect(find.byType(KpiKarte), findsNothing);
      await _tippe(tester, find.text('Übliche Kostenarten anlegen'));
      final neu = (await tester.runAsync(() => db.select(db.nebenkosteneckdaten).get()))!.last;
      expect((neu.id, neu.objektId, neu.art), (2, w.ferienhaus, 'hausgeld'));
      expect(find.byType(Leerzustand), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('bei einer Pauschale gibt es nichts abzurechnen', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await db
            .update(db.objekte)
            .write(const ObjekteCompanion(nebenkostenPauschale: Value(true)));
      });
      expect(find.text(textPauschale), findsOneWidget);
      // Nur der Knopf im Kopf bleibt.
      expect(find.text('Neue Abrechnung'), findsOneWidget);
      expect(find.byType(Leerzustand), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Übliche Kostenarten: ein Doppelklick legt eine Abrechnung an', (tester) async {
      final db = await _starte(tester, vorbereiten: (_) async {});
      final knopf = tester.widget<ButtonStyleButton>(find.ancestor(
        of: find.text('Übliche Kostenarten anlegen'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ));
      knopf.onPressed!();
      knopf.onPressed!();
      await tester.pumpAndSettle();
      final alle = (await tester.runAsync(() => db.select(db.nebenkosteneckdaten).get()))!;
      expect(alle, hasLength(1));
      expect(alle.single.objektId, isNotNull);
      final kosten = (await tester.runAsync(() => db.select(db.nebenkostenpositionen).get()))!;
      expect(kosten, hasLength(16));
      await beendeApp(tester);
    });
  });
}
