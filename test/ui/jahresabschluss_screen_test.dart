import 'package:drift/drift.dart' hide isNull;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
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
import 'stand_daten.dart';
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
      ('Monate mit Ist-Daten', '5 von 12', 'Vorgeschlagen: Plan'),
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
      'Erst 5 von 12 Monaten haben Ist-Daten – vorgeschlagen ist deshalb der Plan.',
    );
    expect(hinweis.zusatz, 'Ab zwölf Monaten ist das Ist vorgeschlagen');
    expect(find.text('Vermögen und Schulden heute'), findsOneWidget);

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
      'Nebenkosten: Guthaben (+) / Nachzahlung (–)':
          euroMitVorzeichen(zahl(weitere['nebenkosten'])),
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

    // Ändern: Ein Klick öffnet das Jahresblatt, „Bearbeiten …“ den Dialog mit den
    // gespeicherten Werten.
    await _tippe(tester, _inTabelle('2025'));
    expect(find.text('Jahresblatt 2025'), findsOneWidget);
    await _tippe(tester, find.text('Bearbeiten …'));
    expect(find.text('Jahresblatt 2025'), findsNothing);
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
    expect(find.text('Jahresblatt 2024'), findsOneWidget);
    await _tippe(tester, find.text('Bearbeiten …'));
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
    // Ohne Zähler, Kredite und Vermögen blendet die Liste vier Aufgaben aus.
    expect(find.text('0 von 12 erledigt'), findsOneWidget);
    expect(find.text('Vor dem Abschluss'), findsOneWidget);
    expect(find.text('Nach dem Abschluss'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(12));
    expect(
      find.text('4 Aufgaben ausgeblendet: keine Zähler, keine Kredite, nichts im Vermögen'),
      findsOneWidget,
    );
    // Erledigte Abrechnungen gehören zum alten Jahr – die Checkliste rät
    // nicht, sie zu löschen.
    expect(find.text('Abrechnungen: erwartete fürs neue Jahr eintragen'), findsOneWidget);
    expect(
      find.text('z. B. Nebenkosten, Strom, Steuererstattung – erledigte stehen lassen, sie '
          'gehören zum alten Jahr'),
      findsOneWidget,
    );
    final zuruecksetzen = find.widgetWithText(TextButton, 'Zurücksetzen');
    expect(tester.widget<TextButton>(zuruecksetzen).onPressed, isNull);

    await _tippe(tester, find.text('Freistellungsauftrag prüfen'));
    await _tippe(tester, find.text('Budgets für das neue Jahr festlegen'));
    expect(find.text('2 von 12 erledigt'), findsOneWidget);
    expect(_kennzahlen(tester).last, ('Checkliste', prozent(2 / 12), '2 von 12 Aufgaben erledigt'));
    expect(
      tester.widgetList<Checkbox>(find.byType(Checkbox)).where((c) => c.value == true),
      hasLength(2),
    );

    // Ein zweiter Klick nimmt den Haken wieder weg.
    await _tippe(tester, find.text('Budgets für das neue Jahr festlegen'));
    expect(find.text('1 von 12 erledigt'), findsOneWidget);

    // Der Name des Moduls führt dorthin; die Haken bleiben.
    await _tippe(tester, find.widgetWithText(TextButton, 'Haushaltsbuch'));
    expect(find.byType(HaushaltsbuchScreen), findsOneWidget);
    expect(find.byType(JahresabschlussScreen), findsNothing);
    await _oeffne(tester, 'Checkliste');
    expect(find.text('1 von 12 erledigt'), findsOneWidget);

    await _tippe(tester, zuruecksetzen);
    expect(find.text('Checkliste zurücksetzen?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('1 von 12 erledigt'), findsOneWidget);
    await _tippe(tester, zuruecksetzen);
    await _tippe(tester, find.text('Zurücksetzen').last);
    expect(find.text('0 von 12 erledigt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Abrechnung zum Übernehmen kommt die Meldung gleich nach dem Abschluss',
      (tester) async {
    await starteApp(tester);
    await _oeffne(tester);
    await _tippe(tester, find.text('Jahr abschließen'));
    await _tippe(tester, find.text('Jahr abschließen').last);

    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027. Zurücknehmen kannst du '
          'den Abschluss im Jahresblatt 2026.'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('Jahr abschließen archiviert die Werte und wechselt das Planjahr', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    await _oeffne(tester);

    await _tippe(tester, find.text('Jahr abschließen'));
    expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
    expect(find.textContaining('Es werden keine Daten gelöscht.'), findsOneWidget);
    // Am 03.12.2026 gibt es noch keinen Stand zum 31.12.
    expect(
      find.text(
        'Das Jahr 2026 ist noch nicht zu Ende. Schließt du jetzt ab, gehen Vermögen und '
        'Schulden von heute ins Archiv, und die App hält den Stand zum 31.12. nicht mehr von '
        'selbst fest.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Einnahmen und Ausgaben laut Plan, Abrechnungen eingerechnet. Vorgeschlagen: Plan – '
        'erst 5 von 12 Monaten haben Ist-Daten.',
      ),
      findsOneWidget,
    );
    // Die Zeile „laufend“ der Mehrjahresübersicht geht ins Archiv.
    final laufend = mappe.zeilen('tblJahre').last;
    final dialog = find.byType(Dialog);
    Finder imDialog(String text) => find.descendant(of: dialog, matching: find.text(text));
    String feldText(String bezeichnung) =>
        tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;
    expect(feldText('Einnahmen'), zahlText(zahl(laufend['Einnahmen'])));
    expect(feldText('Ausgaben'), zahlText(zahl(laufend['Ausgaben'])));
    expect(imDialog(euro(zahl(laufend['Schulden']))), findsOneWidget);
    // Die Abrechnung der Mappe gilt für 2025 und ist nicht das Ergebnis 2026 – anders als in
    // der Mappe bleibt das Feld leer.
    expect(feldText('Nebenkosten: Guthaben (+)'), isEmpty);
    expect(
      imDialog('Die erfasste Abrechnung gilt für 01.01.2025–31.12.2025 – das Ergebnis für '
          '2026 trägst du später im Jahresblatt ein.'),
      findsOneWidget,
    );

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

    // Danach schlägt die App die Abrechnungen 2026 für 2027 vor: die Nebenkostenabrechnung
    // angekreuzt, die Kfz-Steuer-Nachforderung nicht – sie zählt nicht im Plan.
    expect(find.text('Jahr 2026 abschließen'), findsNothing);
    expect(find.text('Abrechnungen ins Jahr 2027 übernehmen'), findsOneWidget);
    Checkbox kaestchen(String name) => tester.widget<Checkbox>(find.descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first,
          matching: find.byType(Checkbox),
        ));
    expect(kaestchen('Nebenkostenabrechnung').value, isTrue);
    expect(kaestchen('Kfz-Steuer-Nachforderung (Beispiel)').value, isFalse);
    expect(find.textContaining('14.11.2026 → 14.11.2027'), findsOneWidget);
    // Die Meldung zum Abschluss wartet, bis dieser Dialog geschlossen ist – sonst liefe sie
    // ungelesen hinter ihm ab.
    expect(find.textContaining('Jahr 2026 abgeschlossen'), findsNothing);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027. Zurücknehmen kannst du '
          'den Abschluss im Jahresblatt 2026.'),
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
    // Bewusst anders als die Mappe: Die Abrechnung 2025 ist nicht das Ergebnis 2026, es steht
    // noch aus.
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (null, true));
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

    // 2026 wartet auf Bescheid und Nebenkostenabrechnung: Marke mit Hinweis, beide Ergebnisse
    // in Warnfarbe, das fehlende als „offen“.
    final marke = find.widgetWithText(StatusChip, 'vorläufig');
    expect(marke, findsOneWidget);
    expect(
      tester.widget<Tooltip>(find.ancestor(of: marke, matching: find.byType(Tooltip))).message,
      'Steuer: Bescheid fehlt noch · Nebenkosten: Abrechnung fehlt noch',
    );
    Color? farbe(String text) => tester.widget<Text>(_inTabelle(text)).style?.color;
    expect(farbe('offen'), AppFarben.statusWarnung);
    expect(farbe(euroGanz(4621.25)), AppFarben.statusWarnung);

    // Jahresplan und Dashboard rechnen für das neue Jahr.
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Stichtag 03.12.2026 · Planjahr 2027'), findsOneWidget);
    expect(find.text('Jahreswechsel 2026/2027: Checkliste erledigt'), findsOneWidget);

    // Ein Klick auf die Zeile öffnet das Jahresblatt; von dort geht es weiter.
    await _oeffne(tester, 'Mehrjahresübersicht');
    await _tippe(tester, _inTabelle('2026'));
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    await _tippe(tester, find.text('Aus dem Ist neu berechnen'));
    expect(find.text('Jahresblatt 2026'), findsNothing);
    expect(find.text('2026 aus dem Ist neu berechnen'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);

    await _tippe(tester, _inTabelle('2026'));
    await _tippe(tester, find.text('Abschluss zurücknehmen'));
    expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
    await _tippe(tester, find.text('Zurücknehmen'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Jahresabschluss 2026'), findsOneWidget);
    expect(await tester.runAsync(() => db.einstellung(Einstellung.planjahr)), '2026');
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
    final (jahre, planjahr, vorher) = (await tester.runAsync(() async => (
          await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).get(),
          await db.einstellung(Einstellung.planjahr),
          await db.einstellung(Einstellung.abschlussVorher),
        )))!;
    expect(jahre, isEmpty);
    expect(planjahr, '2026');
    // Nichts zum Zurücknehmen gemerkt.
    expect(vorher, '');
    await beendeApp(tester);
  });

  for (final (monate, vorschlag, typ, band) in [
    (
      0,
      'Plan',
      StatusTyp.info,
      'Noch kein Monat hat Ist-Daten – vorgeschlagen ist deshalb der Plan.',
    ),
    (
      1,
      'Plan',
      StatusTyp.info,
      'Erst 1 von 12 Monaten hat Ist-Daten – vorgeschlagen ist deshalb der Plan.',
    ),
    (
      12,
      'Ist',
      StatusTyp.positiv,
      'Alle zwölf Monate haben Ist-Daten – vorgeschlagen ist das Ist.',
    ),
  ]) {
    testWidgets('mit $monate Monaten Ist-Daten sagt das Band, was vorgeschlagen ist',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                bezeichnung: 'Gehalt',
                kategorie: 'Gehalt',
                betrag: 3000,
                intervall: 'monatlich',
              ));
          for (var m = 1; m <= monate; m++) {
            await db.into(db.buchungen).insert(BuchungenCompanion.insert(
                  datum: DateTime.utc(2026, m, 5),
                  beschreibung: 'Gehalt',
                  kategorie: 'Gehalt',
                  typ: 'Einnahme',
                  betrag: 3000,
                ));
          }
        },
      );
      await _oeffne(tester);

      expect(
        _kennzahlen(tester).first,
        ('Monate mit Ist-Daten', '$monate von 12', 'Vorgeschlagen: $vorschlag'),
      );
      final hinweis = _hinweis(tester);
      expect((hinweis.typ, hinweis.text), (typ, band));
      await beendeApp(tester);
    });
  }

  testWidgets('ohne Steuerangaben passen die Karten des Abschlusses in ein schmales Fenster',
      (tester) async {
    await starteApp(tester, vorbereiten: legeStandDatenAn);
    await _oeffne(tester);
    expect(find.text('offen – noch keine Angaben im Modul Steuer'), findsOneWidget);

    // Ein Überlauf einer Kennzahlzeile ließe den Test scheitern.
    for (final breite in [1424.0, 1200.0, 1024.0, 1000.0]) {
      tester.view.physicalSize = Size(breite, 921);
      await tester.pumpAndSettle();
      final vermoegen = tester.getTopLeft(find.text('Vermögen und Schulden heute'));
      final weitere = tester.getTopLeft(find.text('Weitere Jahreswerte'));
      // Schmal stehen die Karten untereinander, sonst nebeneinander.
      expect(weitere.dy > vermoegen.dy, breite < 1100, reason: '$breite');
    }
    await beendeApp(tester);
  });
}
