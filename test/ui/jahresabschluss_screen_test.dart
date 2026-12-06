import 'package:drift/drift.dart' hide isNull;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_screen.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahre_diagramme.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_screen.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(tester, find.text('Jahresabschluss'));
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen der Kennzahlkarten: Bezeichnung → Wert.
Map<String, String> _zeilen(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

/// Das Band unter den Kennzahlen; in der Mehrjahresübersicht kann ein zweites folgen.
Hinweisband _hinweis(WidgetTester tester) =>
    tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first;

/// Ein Text in der Tabelle – die Achsen der Diagramme tragen ähnliche Beträge.
Finder _inTabelle(String text) =>
    find.descendant(of: find.byType(Datentabelle), matching: find.text(text));

JahreCompanion _jahr(int jahr) => JahreCompanion.insert(
      jahr: Value(jahr),
      einnahmen: 60000,
      ausgaben: 45000,
      gesamtvermoegen: 30000,
      schulden: 10000,
    );

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('jahresabschluss') as Map<String, dynamic>;
  final planIst = soll['planIst'] as Map<String, dynamic>;
  final vermoegen = soll['vermoegen'] as Map<String, dynamic>;
  final weitere = soll['weitere'] as Map<String, dynamic>;
  final mehrjahre = soll['mehrjahre'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();
  double wert(String zeile, String spalte) => zahl((planIst[zeile] as Map)[spalte]);

  testWidgets('zeigt Plan und Ist, Vermögen und Jahreswerte der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(find.text('Jahresabschluss 2026'), findsOneWidget);
    final vorjahr = mappe.zeilen('tblJahre')[3];
    expect(vorjahr['Jahr'], 2025);
    expect(_kennzahlen(tester), [
      ('Monate mit Ist-Daten', '5 von 12', 'Ins Archiv geht der Plan'),
      (
        'Saldo laut Plan',
        euro(wert('saldo', 'plan')),
        'Ist bisher ${euro(wert('saldo', 'ist'))}',
      ),
      (
        'Nettovermögen',
        euro(zahl(vermoegen['netto'])),
        '${euroMitVorzeichen(zahl(vermoegen['netto']) - zahl(vorjahr['Nettovermögen']))} '
            'gegenüber 2025',
      ),
      // Eine von 16 Aufgaben der App; die Mappe zählt eine von elf.
      ('Checkliste', prozent(1 / 16), '1 von 16 Aufgaben erledigt'),
    ]);
    expect(euro(zahl(vermoegen['netto'])), startsWith('59.509,61'));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(
      hinweis.text,
      'Erst 5 von 12 Monaten haben Ist-Daten – ins Archiv geht deshalb der Plan.',
    );

    // Plan, Ist, Abweichung und Archivwert wie in den Zeilen 6–11 des Blatts.
    expect(find.text('Plan und Ist 2026'), findsOneWidget);
    for (final zeile in ['einnahmen', 'ausgaben', 'saldo']) {
      expect(find.text(euro(wert(zeile, 'plan'))), findsAtLeastNWidgets(1), reason: zeile);
      expect(find.text(euro(wert(zeile, 'ist'))), findsOneWidget, reason: zeile);
      expect(
        find.text(euroMitVorzeichen(wert(zeile, 'abweichung'))),
        findsOneWidget,
        reason: zeile,
      );
    }
    expect(find.text('Abrechnungen (Guthaben / Nachzahlungen)'), findsOneWidget);
    // Die einzige Abrechnung der Mappe ist die Nebenkosten-Nachzahlung: Plan, Archivwert und
    // die Zeile „Nebenkosten“ zeigen denselben Betrag.
    expect(find.text(euro(wert('abrechnungen', 'plan'))), findsNWidgets(3));
    expect(wert('abrechnungen', 'plan'), zahl(weitere['nebenkosten']));
    expect(find.text(prozent(wert('sparquote', 'plan'), nachkommastellen: 1)), findsNWidgets(2));
    expect(find.text(prozent(wert('sparquote', 'ist'), nachkommastellen: 1)), findsOneWidget);
    final quote = wert('sparquote', 'abweichung');
    expect(
      find.text('${quote > 0 ? '+' : ''}${prozent(quote, nachkommastellen: 1)}-Pkt.'),
      findsOneWidget,
    );
    // Der Kontostand hat weder Ist noch Abweichung.
    expect(find.text(euro(wert('kontostand', 'plan'))), findsNWidgets(2));
    expect(euro(wert('kontostand', 'plan')), startsWith('34.205,15'));

    expect(_zeilen(tester), {
      'Gesamtvermögen': euro(zahl(vermoegen['gesamt'])),
      'davon liquide': euro(zahl(vermoegen['liquide'])),
      'Schulden (Restschuld Kredite)': euro(zahl(vermoegen['schulden'])),
      'Nettovermögen': euro(zahl(vermoegen['netto'])),
      'Zinskosten Kredite im Planjahr': euro(zahl(weitere['zinskosten'])),
      'Tilgung Kredite im Planjahr': euro(zahl(weitere['tilgung'])),
      // Die Erstattung aus dem Modul Steuer (Testfall 6), die Beiträge aus dem Versicherungscheck.
      'Steuer: Erstattung (+) / Nachzahlung (–)': euroMitVorzeichen(zahl(weitere['steuer'])),
      'Nebenkosten: Guthaben (+) / Nachzahlung (–)': euroMitVorzeichen(zahl(weitere['nebenkosten'])),
      'Versicherungsbeiträge': euro(zahl(weitere['versicherungen'])),
      'Auf Sparziele angespart': euro(zahl(weitere['sparziele'])),
    });
    await beendeApp(tester);
  });

  testWidgets('die Mehrjahresübersicht rechnet wie das Blatt der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Mehrjahresübersicht');

    expect(find.text('Plan und Ist 2026'), findsNothing);
    expect(find.byType(EinnahmenAusgabenDiagramm), findsOneWidget);
    expect(find.byType(VermoegenDiagramm), findsOneWidget);
    expect(find.text('4 archivierte Jahre und das laufende Planjahr'), findsOneWidget);
    expect(tester.widgetList<StatusChip>(find.byType(StatusChip)).map((c) => c.text), ['laufend']);

    final jahre = mappe.zeilen('tblJahre');
    expect(jahre, hasLength(5));
    for (final z in jahre) {
      final grund = 'Jahr ${z['Jahr']}';
      expect(find.text('${z['Jahr']}'), findsAtLeastNWidgets(1), reason: grund);
      for (final spalte in ['Einnahmen', 'Ausgaben', 'Saldo', 'Gesamtvermögen', 'Nettovermögen']) {
        expect(find.text(euroGanz(zahl(z[spalte]))), findsAtLeastNWidgets(1),
            reason: '$grund $spalte');
      }
      expect(
        find.text(prozent(zahl(z['Sparquote']), nachkommastellen: 1)),
        findsAtLeastNWidgets(1),
        reason: grund,
      );
      final delta = z['Δ Nettovermögen'];
      if (delta != null) {
        expect(
          find.text('${zahl(delta) > 0 ? '+' : ''}${euroGanz(zahl(delta))}'),
          findsOneWidget,
          reason: grund,
        );
      }
    }

    // Die Kennzahlen R5–R16; die Steuer des laufenden Jahres kommt aus dem Modul Steuer.
    String anteil(String name) => prozent(zahl(mehrjahre[name]), nachkommastellen: 2);
    expect(_zeilen(tester), {
      'Durchschnittliche Sparquote': prozent(zahl(mehrjahre['sparquote']), nachkommastellen: 1),
      'Einkommenswachstum pro Jahr': anteil('einkommenswachstum'),
      'Ausgabenwachstum pro Jahr': anteil('ausgabenwachstum'),
      'Inflation (Annahme)': anteil('inflation'),
      'Reales Einkommenswachstum pro Jahr': anteil('realesEinkommenswachstum'),
      'Wachsen die Ausgaben schneller als die Einnahmen?': 'Nein',
      'Zuwachs des Nettovermögens': euroMitVorzeichen(zahl(mehrjahre['nettoZuwachs'])),
      'Wachstum des Nettovermögens pro Jahr': anteil('nettoWachstum'),
      'Bestes Jahr (höchster Saldo)': '${mehrjahre['bestesJahr']}',
      'Summe Steuer: Erstattung (+) / Nachzahlung (–)': euro(zahl(mehrjahre['summeSteuer'])),
      'Summe Zinskosten Kredite': euro(zahl(mehrjahre['summeZinskosten'])),
    });
    expect(find.text('Entwicklung ${mehrjahre['zeitraum']}'), findsOneWidget);
    expect(mehrjahre['ausgabenSchneller'], contains('Nein'));
    expect(euro(zahl(mehrjahre['summeSteuer'])), startsWith('14.631,25'));

    // Das laufende Jahr führt zurück zum Abschluss.
    await _tippe(tester, find.text('laufend'));
    expect(find.text('Plan und Ist 2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Jahre nachtragen, ändern und löschen', (tester) async {
    await starteApp(tester);
    await _oeffne(tester, 'Mehrjahresübersicht');

    // Ohne Daten gibt es nur das laufende Jahr und noch keine Diagramme.
    expect(find.text('Nur das laufende Planjahr'), findsOneWidget);
    expect(find.byType(EinnahmenAusgabenDiagramm), findsNothing);
    expect(_hinweis(tester).text, startsWith('Noch kein Monat hat Ist-Daten'));
    expect(find.textContaining('Bisher gibt es nur ein Jahr.'), findsOneWidget);
    expect(_zeilen(tester)['Einkommenswachstum pro Jahr'], '–');

    await _tippe(tester, find.text('Jahr nachtragen'));
    expect(find.text('Löschen'), findsNothing);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Jahr von 1990 bis 2100'), findsOneWidget);
    expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(4));

    await tester.enterText(_feld('Jahr'), '2025');
    await tester.enterText(_feld('Einnahmen'), '60000');
    await tester.enterText(_feld('Ausgaben'), '45000');
    await tester.enterText(_feld('Gesamtvermögen'), '30000');
    await tester.enterText(_feld('Schulden'), '-1');
    await tester.enterText(_feld('Nebenkosten: Guthaben (+)'), '-180,50');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(_feld('Schulden'), '10000');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('1 archiviertes Jahr und das laufende Planjahr'), findsOneWidget);
    expect(find.byType(VermoegenDiagramm), findsOneWidget);
    expect(find.textContaining('Bisher gibt es nur ein Jahr.'), findsNothing);
    expect(_inTabelle(euroGanz(60000)), findsOneWidget);
    expect(_inTabelle(euroGanz(15000)), findsOneWidget);
    expect(_inTabelle(prozent(0.25, nachkommastellen: 1)), findsOneWidget);
    expect(_inTabelle(euroGanz(-180.5)), findsOneWidget);
    expect(_zeilen(tester)['Bestes Jahr (höchster Saldo)'], '2025');
    // Vom Vorjahr mit 20.000 € netto auf 0 € im leeren Planjahr.
    expect(_zeilen(tester)['Zuwachs des Nettovermögens'], euro(-20000));

    // Ein zweites Jahr; dasselbe Jahr noch einmal geht nicht.
    await _tippe(tester, find.text('Jahr nachtragen'));
    for (final (feld, eingabe) in const [
      ('Jahr', '2025'),
      ('Einnahmen', '50000'),
      ('Ausgaben', '40000'),
      ('Gesamtvermögen', '20000'),
      ('Schulden', '0'),
    ]) {
      await tester.enterText(_feld(feld), eingabe);
    }
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Für 2025 gibt es schon eine Zeile'), findsOneWidget);
    await tester.enterText(_feld('Jahr'), '2024');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('2 archivierte Jahre und das laufende Planjahr'), findsOneWidget);

    // Ändern: Der Dialog kennt die gespeicherten Werte.
    await _tippe(tester, _inTabelle('2025'));
    expect(find.text('Jahr bearbeiten'), findsOneWidget);
    expect(tester.widget<TextFormField>(_feld('Nebenkosten: Guthaben (+)')).controller!.text,
        '-180,50');
    await tester.enterText(_feld('Einnahmen'), '64000');
    await tester.enterText(_feld('Notiz'), 'Bonus');
    await _tippe(tester, find.text('Speichern'));
    expect(_inTabelle(euroGanz(64000)), findsOneWidget);
    expect(_inTabelle(euroGanz(60000)), findsNothing);

    // Löschen fragt nach.
    await _tippe(tester, _inTabelle('2024'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Jahr 2024 löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('1 archiviertes Jahr und das laufende Planjahr'), findsOneWidget);
    expect(_inTabelle(euroGanz(50000)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('die Checkliste lässt sich abhaken, zurücksetzen und führt in die Module',
      (tester) async {
    await starteApp(tester);
    await _oeffne(tester, 'Checkliste');

    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    expect(find.text('0 von 16 erledigt'), findsOneWidget);
    expect(find.text('Vor dem Abschluss'), findsOneWidget);
    expect(find.text('Nach dem Abschluss'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(16));
    // Erledigte Abrechnungen gehören zum alten Jahr – die Checkliste rät
    // nicht, sie zu löschen.
    expect(find.text('Abrechnungen: erwartete fürs neue Jahr eintragen'), findsOneWidget);
    expect(
      find.text('z. B. Nebenkosten, Strom, Steuererstattung – erledigte stehen lassen, sie '
          'gehören zum alten Jahr'),
      findsOneWidget,
    );
    expect(find.text('Vermögensstände zum 31.12. eintragen'), findsOneWidget);
    expect(
      find.text('Kontoauszüge und Depotauszug zum Jahresende – danach unter „Vermögen & '
          'Sparziele“ den Stand zum 31.12. festhalten'),
      findsOneWidget,
    );
    final zuruecksetzen = find.widgetWithText(TextButton, 'Zurücksetzen');
    expect(tester.widget<TextButton>(zuruecksetzen).onPressed, isNull);

    await _tippe(tester, find.text('Freistellungsauftrag prüfen'));
    await _tippe(tester, find.text('Budgets für das neue Jahr festlegen'));
    expect(find.text('2 von 16 erledigt'), findsOneWidget);
    expect(_kennzahlen(tester).last, ('Checkliste', prozent(2 / 16), '2 von 16 Aufgaben erledigt'));
    expect(
      tester.widgetList<Checkbox>(find.byType(Checkbox)).where((c) => c.value == true),
      hasLength(2),
    );

    // Ein zweiter Klick nimmt den Haken wieder weg.
    await _tippe(tester, find.text('Budgets für das neue Jahr festlegen'));
    expect(find.text('1 von 16 erledigt'), findsOneWidget);

    // Der Name des Moduls führt dorthin; die Haken bleiben.
    await _tippe(tester, find.widgetWithText(TextButton, 'Haushaltsbuch'));
    expect(find.byType(HaushaltsbuchScreen), findsOneWidget);
    expect(find.byType(JahresabschlussScreen), findsNothing);
    await _oeffne(tester, 'Checkliste');
    expect(find.text('1 von 16 erledigt'), findsOneWidget);

    await _tippe(tester, zuruecksetzen);
    expect(find.text('Checkliste zurücksetzen?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('1 von 16 erledigt'), findsOneWidget);
    await _tippe(tester, zuruecksetzen);
    await _tippe(tester, find.text('Zurücksetzen').last);
    expect(find.text('0 von 16 erledigt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Jahr abschließen archiviert die Werte und wechselt das Planjahr', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    await _oeffne(tester);

    await _tippe(tester, find.text('Jahr abschließen'));
    expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
    expect(find.textContaining('Es werden keine Daten gelöscht.'), findsOneWidget);
    expect(
      find.text(
        'Das Jahr 2026 ist noch nicht zu Ende. Erst 5 von 12 Monaten haben Ist-Daten – ins '
        'Archiv geht deshalb der Plan.',
      ),
      findsOneWidget,
    );
    // Die Zeile „laufend“ der Mehrjahresübersicht geht ins Archiv.
    final laufend = mappe.zeilen('tblJahre').last;
    final dialog = find.byType(Dialog);
    Finder imDialog(String text) => find.descendant(of: dialog, matching: find.text(text));
    expect(imDialog('Einnahmen (Plan)'), findsOneWidget);
    expect(imDialog(euro(zahl(laufend['Einnahmen']))), findsOneWidget);
    expect(imDialog(euro(zahl(laufend['Ausgaben']))), findsOneWidget);
    expect(imDialog(euro(zahl(laufend['Schulden']))), findsOneWidget);
    expect(imDialog(euroMitVorzeichen(zahl(weitere['nebenkosten']))), findsOneWidget);

    // Vorbelegt ist der Kontostand zum Jahresende laut Plan.
    final anfangssaldo = _feld('Anfangssaldo Girokonto 2027');
    expect(
      tester.widget<TextFormField>(anfangssaldo).controller!.text,
      zahlText(wert('kontostand', 'plan')),
    );
    await tester.enterText(anfangssaldo, '');
    await tester.enterText(_feld('Steuer: Erstattung (+)'), 'viel');
    await _tippe(tester, find.text('Jahr abschließen').last);
    expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(2));

    await tester.enterText(anfangssaldo, '30.000');
    await tester.enterText(_feld('Steuer: Erstattung (+)'), '4.621,25');
    await tester.enterText(_feld('Notiz'), 'Erster Abschluss');
    await _tippe(tester, find.text('Jahr abschließen').last);

    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027.'),
      findsOneWidget,
    );
    expect(find.text('Jahresabschluss 2027'), findsOneWidget);
    // Die Checkliste bleibt beim abgeschlossenen Jahr: Jetzt stehen die Aufgaben danach an.
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    expect(find.text('1 von 16 erledigt'), findsOneWidget);

    final (zeile, planjahr, saldo, anzahl) = (await tester.runAsync(() async => (
          await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle(),
          await db.einstellung(Einstellung.planjahr),
          await db.einstellung(Einstellung.anfangssaldo),
          (await db.select(db.buchungen).get()).length,
        )))!;
    expect(zeile.einnahmen, closeTo(zahl(laufend['Einnahmen']), 1e-6));
    expect(zeile.ausgaben, closeTo(zahl(laufend['Ausgaben']), 1e-6));
    expect(zeile.gesamtvermoegen, zahl(laufend['Gesamtvermögen']));
    expect(zeile.schulden, zahl(laufend['Schulden']));
    expect(zeile.zinskosten, closeTo(zahl(laufend['Zinskosten']), 1e-6));
    expect(zeile.nebenkostenErgebnis, closeTo(zahl(laufend['Nebenkosten-Ergebnis']), 1e-6));
    expect((zeile.steuerErgebnis, zeile.notiz), (4621.25, 'Erster Abschluss'));
    expect((planjahr, double.parse(saldo)), ('2027', 30000));
    // Nichts wurde gelöscht.
    expect(anzahl, buchungen);

    // Mit der Steuer des Jahres 2026 stimmt jetzt auch die Summe der Mappe.
    await _tippe(tester, _chip('Mehrjahresübersicht'));
    expect(find.text('5 archivierte Jahre und das laufende Planjahr'), findsOneWidget);
    expect(find.text('Entwicklung 2022–2027'), findsOneWidget);
    final summeSteuer = _zeilen(tester)['Summe Steuer: Erstattung (+) / Nachzahlung (–)'];
    expect(summeSteuer, euro(zahl(mehrjahre['summeSteuer'])));

    // Jahresplan und Dashboard rechnen für das neue Jahr.
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Stichtag 03.12.2026 · Planjahr 2027'), findsOneWidget);
    expect(find.text('Jahreswechsel 2026/2027: Checkliste erledigt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein schon archiviertes Planjahr gilt in der Übersicht und warnt', (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await db.into(db.jahre).insert(_jahr(2025));
        await db.into(db.jahre).insert(_jahr(2026));
        await db.setzeEinstellung(Einstellung.checklisteJahr, '2025');
      },
    );
    await _oeffne(tester);

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(hinweis.text, startsWith('Für 2026 gibt es schon archivierte Werte'));
    expect(_kennzahlen(tester)[2].$3, '${euro(-20000)} gegenüber 2025');

    await _tippe(tester, _chip('Mehrjahresübersicht'));
    expect(find.text('2 archivierte Jahre'), findsOneWidget);
    expect(find.byType(StatusChip), findsNothing);
    expect(_inTabelle(euroGanz(60000)), findsNWidgets(2));

    // Die Liste eines früheren Jahres lässt sich auch ohne Haken neu beginnen.
    await _tippe(tester, _chip('Checkliste'));
    expect(find.text('Checkliste Jahreswechsel 2025/2026'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(TextButton, 'Zurücksetzen'));
    expect(find.textContaining('Jahreswechsel 2026/2027.'), findsOneWidget);
    await _tippe(tester, find.text('Zurücksetzen').last);
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('alle Bereiche passen auch in ein schmaleres Fenster', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Mehrjahresübersicht');

    // Ein Überlauf einer Zelle ließe den Test scheitern.
    for (final breite in [1424.0, 1200.0, 1000.0]) {
      // 1424 × 921 ist der Inhalt des App-Fensters in Standardgröße.
      tester.view.physicalSize = Size(breite, 921);
      await tester.pumpAndSettle();
      expect(_inTabelle('2026'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Datentabelle), matching: find.text('laufend')),
        findsOneWidget,
      );
    }
    // Auch die beiden anderen Bereiche kommen mit der schmalen Breite zurecht.
    await _tippe(tester, _chip('Checkliste'));
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    await _tippe(tester, _chip('Abschluss'));
    expect(find.text('Plan und Ist 2026'), findsOneWidget);

    await beendeApp(tester);
  });

  testWidgets('Enter schließt das Jahr nicht ab', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Jahr abschließen'));
    await tester.enterText(_feld('Notiz'), 'Erster Abschluss');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
    final (jahre, planjahr) = (await tester.runAsync(() async => (
          await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).get(),
          await db.einstellung(Einstellung.planjahr),
        )))!;
    expect(jahre, isEmpty);
    expect(planjahr, '2026');
    await beendeApp(tester);
  });
}
