// Zähler und Vorräte in einer und in mehreren Wohnungen: Zuordnung, Auswahl,
// Zwischenzeilen und der Anteil am Eigentum.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_hilfen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'zaehler_daten.dart';

Finder _wahl(String text) => find.widgetWithText(AuswahlChip, text);

Finder _auswahlfeld(String bezeichnung) => find.byWidgetPredicate(
      (w) => w is DropdownButtonFormField && w.decoration.labelText == bezeichnung,
    );

List<(String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte))) (k.wert, k.zusatz),
    ];

void main() {
  testWidgets('eine Wohnung: weder Feld noch Zwischenzeile noch Name', (tester) async {
    await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    expect(find.text('Wohnung'), findsNothing);
    expect(find.text('2 Zähler · 1 Vorrat'), findsOneWidget, reason: 'nur die Kennzahl');
    for (final bereich in ['Preise', 'Ablesungen', 'Lieferungen', 'Abrechnungen']) {
      await zeigeBereich(tester, bereich);
      expect(find.textContaining('Wohnung'), findsNothing, reason: bereich);
    }
    await zeigeBereich(tester, 'Zähler');
    await tippe(tester, find.text('Strom').first);
    expect(_auswahlfeld('Wohnung'), findsNothing);
    expect(find.byType(Anteilsschalter), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('zwei Wohnungen: Zwischenzeilen, Klick darauf und Filter in jedem Bereich',
      (tester) async {
    await starteZaehler(tester, ladeZweiWohnungen);
    await oeffneModul(tester);
    await tippe(tester, _wahl('Alle'));
    // Je Wohnung eine Zeile mit ihrem Bestand, neben der Auswahl oben.
    expect(find.text('Wohnung'), findsNWidgets(2));
    expect(find.text('2 Zähler · 1 Vorrat'), findsOneWidget);
    expect(find.text('1 Zähler'), findsOneWidget);
    expect(find.text('3 Zähler · 1 Vorrat · unser Anteil'), findsOneWidget);

    const eigene = {
      'Preise': ['Stadtwerke · Basis · Wohnung', 'Stadtwerke · Basis · Ferienhaus'],
      'Ablesungen': ['Wohnung', 'Ferienhaus'],
      'Lieferungen': ['Wohnung'],
      'Abrechnungen': ['01.01.2025 – 31.12.2025 · Anteil ½ · Ferienhaus'],
    };
    for (final MapEntry(key: bereich, value: texte) in eigene.entries) {
      await zeigeBereich(tester, bereich);
      for (final text in texte) {
        expect(find.text(text), findsWidgets, reason: '$bereich: $text');
      }
    }

    await zeigeBereich(tester, 'Zähler');
    await tippe(tester, find.text('Ferienhaus').last);
    expect(behaelter(tester).read(wohnungswahlProvider).value?.gewaehlt?.name, 'Ferienhaus');
    expect(find.text('Strom Ferienhaus'), findsWidgets);
    expect(find.text('Gas'), findsNothing);
    expect(find.text(' · Anteil ½'), findsOneWidget);
    for (final bereich in ['Preise', 'Ablesungen', 'Abrechnungen']) {
      await zeigeBereich(tester, bereich);
      expect(find.text('Gas'), findsNothing, reason: bereich);
      expect(find.text('Strom Ferienhaus'), findsWidgets, reason: bereich);
      expect(find.textContaining('· Ferienhaus'), findsNothing, reason: bereich);
    }
    await zeigeBereich(tester, 'Lieferungen');
    expect(find.text('Zu „Ferienhaus“ sind noch keine Lieferungen erfasst.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Leertexte mit gewählter Wohnung', (tester) async {
    await starteZaehler(tester, (db) async {
      await ladeEineWohnung(db);
      await db.into(db.objekte).insert(ObjekteCompanion.insert(name: 'Ferienhaus'));
    });
    await oeffneModul(tester);
    await tippe(tester, _wahl('Ferienhaus'));
    for (final (bereich, texte) in [
      ('Zähler', ['gibt es noch keine Zähler.']),
      (
        'Preise',
        ['sind noch keine Preise erfasst.', 'sind noch keine Boni oder Gutschriften erfasst.'],
      ),
      ('Ablesungen', ['sind noch keine Ablesungen erfasst.']),
      ('Lieferungen', ['sind noch keine Lieferungen erfasst.']),
      ('Abrechnungen', ['ist noch keine Abrechnung festgehalten.']),
    ]) {
      await zeigeBereich(tester, bereich);
      for (final text in texte) {
        expect(find.text('Zu „Ferienhaus“ $text'), findsOneWidget, reason: bereich);
      }
    }
    await beendeApp(tester);
  });

  testWidgets('ein neuer Zähler: Vorwahl, andere Wohnung und die Fassungen des Namensfehlers',
      (tester) async {
    final db = await starteZaehler(tester, ladeZweiWohnungen);
    await oeffneModul(tester);
    await tippe(tester, _wahl('Ferienhaus'));
    await tippe(tester, find.widgetWithText(FilledButton, 'Neuer Zähler'));
    expect(
      find.descendant(of: _auswahlfeld('Wohnung'), matching: find.text('Ferienhaus')),
      findsOneWidget,
    );
    // Ein neuer Zähler zählt voll, bis jemand den Schalter umlegt.
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    Future<void> versuche(String name, String fehler) async {
      await tester.enterText(feld('Zähler oder Vorrat'), name);
      await tippe(tester, find.text('Speichern'));
      expect(find.text(fehler), findsOneWidget);
    }

    await versuche('', 'Pflichtfeld');
    await versuche('Strom',
        'Diesen Namen gibt es schon (Wohnung). Vorschlag: Strom – Ferienhaus');
    await versuche('Strom Ferienhaus', 'Diesen Namen gibt es schon (Ferienhaus)');
    await inDb(tester, () => (db.update(db.zaehler)..where((z) => z.name.equals('Gas'))).write(
          ZaehlerCompanion(name: const Value('Gas alt'), abgeschlossenAm: Value(tag(2026, 12, 1))),
        ));
    await versuche('Gas alt',
        'Diesen Namen gibt es schon (Wohnung, abgeschlossen). Vorschlag: Gas alt – Ferienhaus');

    // Mit einer anderen Wohnung ist es ein anderer Fehler: erst neu geprüft.
    await waehle(tester, 'Wohnung', 'Wohnung');
    expect(find.byType(Switch), findsNothing, reason: 'die Wohnung gehört niemandem anteilig');
    await versuche('Gas alt', 'Diesen Namen gibt es schon (Wohnung, abgeschlossen)');
    await waehle(tester, 'Wohnung', 'Ferienhaus');
    await tester.enterText(feld('Zähler oder Vorrat'), 'Strom – Ferienhaus');
    await tippe(tester, find.byType(Switch));
    await tippe(tester, find.text('Speichern'));
    final neu = await inDb(
      tester,
      () => (db.select(db.zaehler)..where((z) => z.name.equals('Strom – Ferienhaus'))).getSingle(),
    );
    final wohnungen = await inDb(tester, () => db.select(db.objekte).get());
    expect((neu.objektId, neu.mitQuote), (wohnungen.last.id, true));

    // Trägt der Name die Wohnung schon, kommt nur eine Zahl dazu.
    await tippe(tester, find.text('Abbrechen'));
    await tippe(tester, _wahl('Wohnung'));
    await tippe(tester, find.widgetWithText(FilledButton, 'Neuer Zähler'));
    await versuche('Strom – Ferienhaus',
        'Diesen Namen gibt es schon (Ferienhaus). Vorschlag: Strom – Ferienhaus – Wohnung');
    await beendeApp(tester);
  });

  test('der Vorschlag hängt die Wohnung nur einmal an', () {
    expect(freierName('Strom', 'Ferienhaus', {'Strom'}), 'Strom – Ferienhaus');
    expect(freierName('Strom', 'Ferienhaus', {'Strom – Ferienhaus'}), 'Strom – Ferienhaus 2');
    expect(freierName('Strom – Ferienhaus', 'Ferienhaus', {}), 'Strom – Ferienhaus 2');
    expect(
      freierName('Strom – Ferienhaus 2', 'Ferienhaus', {'Strom – Ferienhaus 3'}),
      'Strom – Ferienhaus 4',
    );
  });

  testWidgets('ein Zähler wechselt die Wohnung; eine gelöschte nennt der Dialog', (tester) async {
    final db = await starteZaehler(tester, (db) async {
      await ladeZweiWohnungen(db);
      await db.into(db.objekte).insert(ObjekteCompanion.insert(name: 'Garage'));
    });
    await oeffneModul(tester);
    await tippe(tester, _wahl('Alle'));
    await tippe(tester, find.text('Gas').first);
    await waehle(tester, 'Wohnung', 'Garage');
    // Hinter dem Rücken der Oberfläche gelöscht: Der Dialog kennt sie noch.
    await tester.runAsync(
        () => db.customStatement("DELETE FROM objekte WHERE name = 'Garage'"));
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Diese Wohnung gibt es nicht mehr.'), findsOneWidget);
    await waehle(tester, 'Wohnung', 'Ferienhaus');
    await tippe(tester, find.text('Speichern'));
    expect(zaehlerMit(tester, 'Gas').wohnung?.name, 'Ferienhaus');
    await beendeApp(tester);
  });

  testWidgets('hin und zurück gewählt ist nicht geändert', (tester) async {
    await starteZaehler(tester, ladeZweiWohnungen);
    await oeffneModul(tester);
    await tippe(tester, _wahl('Alle'));
    await tippe(tester, find.text('Gas').first);
    await waehle(tester, 'Wohnung', 'Ferienhaus');
    await tippe(tester, find.text('Abschließen …'));
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tippe(tester, find.text('Abbrechen').last);
    await waehle(tester, 'Wohnung', 'Wohnung');
    await tippe(tester, find.text('Abschließen …'));
    expect(find.text('Änderungen verwerfen?'), findsNothing);
    expect(find.text('Zähler abschließen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein nie bewegter Anteilsschalter bleibt beim Speichern leer', (tester) async {
    final db = await starteZaehler(tester, (db) async {
      await ladeZweiWohnungen(db);
      await db.update(db.zaehler).write(const ZaehlerCompanion(mitQuote: Value(null)));
    });
    Future<ZaehlerZeile> zeile() => inDb(
          tester,
          () => (db.select(db.zaehler)..where((z) => z.name.equals('Strom Ferienhaus')))
              .getSingle(),
        );
    // Der erste Treffer ist die Kennzahl zur nächsten Ablesung.
    final zeileImBereich = find.text('Strom Ferienhaus').at(1);
    await oeffneModul(tester);
    await tippe(tester, _wahl('Ferienhaus'));
    final vorher = await zeile();
    await tippe(tester, zeileImBereich);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tippe(tester, find.text('Speichern'));
    expect(await zeile(), vorher);
    for (final an in [true, false]) {
      await tippe(tester, zeileImBereich);
      await tippe(tester, find.byType(Switch));
      await tippe(tester, find.text('Speichern'));
      expect((await zeile()).mitQuote, an);
    }
    await beendeApp(tester);
  });

  testWidgets('ein Anteil von ½ gilt in Kennzahlen, Zählern und Abrechnungen', (tester) async {
    final db = await starteZaehler(tester, ladeZweiWohnungen);
    await oeffneModul(tester);
    await tippe(tester, _wahl('Ferienhaus'));
    final voll = zaehlerMit(tester, 'Strom Ferienhaus').stand;
    double halb(double wert) => wert * 0.5;
    expect(_kennzahlen(tester).take(3), [
      (euro(480), '1 Zähler · unser Anteil'),
      (euro(halb(voll.prognoseJahreskosten!)), 'Verbrauch hochgerechnet'),
      (euroMitVorzeichen(halb(voll.prognoseErgebnis!)), 'Guthaben'),
    ]);
    expect(find.text('Abschläge ${euro(480)}'), findsOneWidget);
    expect(find.textContaining(' · voller Betrag'), findsOneWidget);
    await zeigeBereich(tester, 'Ablesungen');
    expect(find.textContaining('Die Kosten stehen hier voll'), findsOneWidget);
    final kosten = [
      for (final a in zaehlerMit(tester, 'Strom Ferienhaus').ablesungen)
        a.verbrauch.gesamtkosten,
    ];
    await zeigeBereich(tester, 'Abrechnungen');
    // Von 400 € Kosten und 500 € Abschlägen die Hälfte.
    expect(find.text(euro(200)), findsOneWidget);
    expect(find.text(euro(250)), findsOneWidget);
    expect(find.text(euroMitVorzeichen(50)), findsOneWidget);

    // Ein anderer Anteil ändert das laufende Jahr, nicht das festgehaltene.
    await inDb(tester, () => (db.update(db.objekte)..where((o) => o.name.equals('Ferienhaus')))
        .write(const ObjekteCompanion(quote: Value(1 / 3))));
    expect(find.text(euro(200)), findsOneWidget);
    expect(find.text('01.01.2025 – 31.12.2025 · Anteil ½'), findsOneWidget);
    expect(_kennzahlen(tester).first.$1, euro(320));
    expect(
      [
        for (final a in zaehlerMit(tester, 'Strom Ferienhaus').ablesungen)
          a.verbrauch.gesamtkosten,
      ],
      kosten,
    );

    // Ohne wirkenden Anteil fehlen die Zusätze.
    await tippe(tester, _wahl('Wohnung'));
    await zeigeBereich(tester, 'Ablesungen');
    expect(find.textContaining('stehen hier voll'), findsNothing);
    await zeigeBereich(tester, 'Zähler');
    expect(find.textContaining('voller Betrag'), findsNothing);
    expect(find.textContaining('unser Anteil'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine festgehaltene Abrechnung bekommt und behält ihren Anteil', (tester) async {
    final db = await starteZaehler(tester, ladeZweiWohnungen);
    await oeffneModul(tester, 'Abrechnungen');
    await tippe(tester, _wahl('Ferienhaus'));
    await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
    expect(find.text('Mit unserem Anteil rechnen (½)'), findsOneWidget);
    expect(find.text('leer: laut Preisverlauf · voller\u00A0Betrag'), findsOneWidget);
    await tester.enterText(feld('Stand am Ende'), '3100');
    await tester.enterText(feld('Kosten laut Abrechnung'), '900');
    await tester.enterText(feld('Gezahlte Abschläge'), '960');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Mit den Beträgen der Abrechnung: Guthaben ${euro(60)}. '
          'Unser Anteil (½): Guthaben ${euro(30)}.'),
      findsOneWidget,
    );
    await tippe(tester, find.text('Speichern'));
    Future<List<double?>> quoten() => inDb(tester, () async => [
          for (final a in await db.select(db.zaehlerabrechnungen).get()) a.quote,
        ]);
    expect(await quoten(), [0.5, 0.5]);

    await inDb(tester, () => (db.update(db.objekte)..where((o) => o.name.equals('Ferienhaus')))
        .write(const ObjekteCompanion(quote: Value(0.25))));
    await tippe(tester, find.textContaining('01.01.2025 – 31.12.2025'));
    expect(find.text('Mit unserem Anteil rechnen (½)'), findsOneWidget);
    await tester.enterText(feld('Notiz'), 'geprüft');
    await tippe(tester, find.text('Speichern'));
    expect(await quoten(), [0.5, 0.5]);
    await tippe(tester, find.textContaining('01.01.2025 – 31.12.2025'));
    await tippe(tester, find.byType(Switch));
    await tippe(tester, find.text('Speichern'));
    expect(await quoten(), [null, 0.5]);
    await beendeApp(tester);
  });

  testWidgets('lassen sich die Wohnungen nicht lesen, zählt alles voll und nichts ist gruppiert',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeZweiWohnungen, ueberschreiben: [
      wohnungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
    ]);
    await oeffneModul(tester);
    expect(find.text('Strom Ferienhaus'), findsOneWidget);
    expect(find.text('Gas'), findsOneWidget);
    expect(find.text('Ohne Wohnung'), findsNothing);
    expect(find.textContaining('unser Anteil'), findsNothing);
    final neu = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Neuer Zähler'));
    expect(neu.onPressed, isNull);
    expect(tooltipMit(wohnungenUnlesbarText), findsOneWidget);
    // Bearbeiten lässt sich ein Zähler nicht: Seine Wohnung ist unbekannt.
    await tippe(tester, find.text('Gas'));
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.textContaining('Die Wohnungen ließen sich nicht lesen. ('),
      ),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('Ableseintervall: eigene Tage, leer wie eingestellt oder nie', (tester) async {
    final db = await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    Future<int?> intervall() async => (await inDb(
          tester,
          () => (db.select(db.zaehler)..where((z) => z.name.equals('Strom'))).getSingle(),
        ))
            .ableseintervallTage;
    Future<void> speichere() => tippe(tester, find.text('Speichern'));

    await tippe(tester, find.text('Strom').first);
    expect(find.text('35, wie eingestellt'), findsOneWidget);
    for (final falsch in ['0', '367', '1,5', 'x']) {
      await tester.enterText(feld('Ablesen alle'), falsch);
      await speichere();
      expect(find.text('1 bis 366 Tage'), findsOneWidget, reason: falsch);
    }
    await tester.enterText(feld('Ablesen alle'), '60');
    await speichere();
    expect(await intervall(), 60);

    await tippe(tester, find.text('Strom').first);
    expect(inhalt(tester, 'Ablesen alle'), '60');
    await tippe(tester, find.text('nicht erinnern'));
    expect(inhalt(tester, 'Ablesen alle'), '60', reason: 'bleibt sichtbar, bis der Dialog zu ist');
    await speichere();
    expect(await intervall(), 0);

    await tippe(tester, find.text('Strom').first);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
    await tippe(tester, find.text('nicht erinnern'));
    await speichere();
    expect(await intervall(), isNull);

    await inDb(tester, () => db.update(db.zaehler)
        .write(const ZaehlerCompanion(ableseintervallTage: Value(0))));
    expect(_kennzahlen(tester).last, ('–', 'keine Erinnerung eingestellt'));
    await beendeApp(tester);
  });
}
