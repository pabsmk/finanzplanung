import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/termine/titelhinweis.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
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
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Rente')),
  );
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

Hinweisband _hinweis(WidgetTester tester) => tester.widget<Hinweisband>(find.byType(Hinweisband));

String _text(Widget zelle) => switch (zelle) {
      Text(:final data?) => data,
      FittedBox(child: Text(:final data?)) => data,
      Titelhinweis(:final child) => _text(child),
      _ => throw StateError('Unerwartete Zelle: $zelle'),
    };

/// Die Zeilen der Tabelle mit diesem Titel: Position → Person 1, Person 2,
/// Haushalt und Hinweis.
Map<String, (String, String, String, String)> _tabelle(WidgetTester tester, String titel) {
  // Steht der Titel auch in einer Zeile, findet die Suche die Tabelle mehrfach.
  final finder = find.widgetWithText(Datentabelle, titel).first;
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  return {
    for (var i = 0; i < tabelle.zeilen; i++)
      if (tabelle.zellen(context, i) case [final position, final p1, final p2, final h, final t])
        _text(position): (_text(p1), _text(p2), _text(h), _text(t)),
  };
}

/// Die Werte beider Personen in einer Zeile.
(String, String) _jePerson(Map<String, (String, String, String, String)> tabelle, String position) {
  final zeile = tabelle[position];
  expect(zeile, isNotNull, reason: position);
  return (zeile!.$1, zeile.$2);
}

/// Zusammenfassung rechts im Kopf der Tabelle mit diesem Titel.
String _zusammenfassung(WidgetTester tester, String titel) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

void main() {
  final mappe = Finanzmappe.laden();
  final zeilen = (mappe.bereich('rente') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  Object? zelle(String zeile, String spalte) => (zeilen[zeile] as Map<String, dynamic>)[spalte];
  double zahl(String zeile, String spalte) => (zelle(zeile, spalte) as num).toDouble();
  double haushalt(String zeile) => zahl(zeile, 'haushalt');
  String tag(String zeile, String spalte) {
    final d = datumAus(zelle(zeile, spalte));
    return d == null ? '–' : datumText(d);
  }

  /// Die Beträge einer Zeile des Blatts Rente, wie die Tabelle sie zeigt.
  (String, String, String) betraege(String zeile) =>
      (euro(zahl(zeile, 'person1')), euro(zahl(zeile, 'person2')), euro(haushalt(zeile)));

  /// Vergleicht die Beträge einer Tabelle mit den Zeilen des Blatts Rente.
  void pruefe(WidgetTester tester, String titel, Map<String, String> positionen) {
    final tabelle = _tabelle(tester, titel);
    for (final MapEntry(key: position, value: zeile) in positionen.entries) {
      final ist = tabelle[position];
      expect(ist, isNotNull, reason: '$titel: $position');
      expect((ist!.$1, ist.$2, ist.$3), betraege(zeile), reason: '$titel: $position');
    }
  }

  testWidgets('zeigt die Planung der Mappe: Kennzahlen, Versorgungslücke und Rentenbeginn',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(
      find.text('Rentenbeginn, Rentenhöhe und Versorgungslücke je Person – Stand 03.12.2026.'),
      findsOneWidget,
    );
    expect(_kennzahlen(tester), [
      ('Rente netto im Monat', euro(haushalt('renteNetto')), 'Haushalt, vor Steuern'),
      (
        'Versorgungslücke im Monat',
        euro(haushalt('luecke')),
        'Wunscheinkommen ${euro(haushalt('wunscheinkommen'))}',
      ),
      (
        'Kapitalbedarf',
        euro(haushalt('kapitalbedarf')),
        'angespart ${euro(haushalt('angespart'))}',
      ),
      ('Nötige Sparrate', euro(haushalt('sparrate')), 'pro Monat bis zum Rentenbeginn'),
    ]);
    // Testfälle 8 und 9 der Spezifikation.
    expect(_kennzahlen(tester)[0].$2, euro(3166.03));
    expect(_kennzahlen(tester)[1].$2, euro(533.97));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(
      hinweis.text,
      'Versorgungslücke: Im Alter fehlen ${euro(haushalt('luecke'))} im Monat. '
      'Nötige Sparrate bis zum Rentenbeginn: ${euro(haushalt('sparrate'))} im Monat.',
    );
    expect(hinweis.zusatz, 'Parameter Stand 2026');

    expect(
      _zusammenfassung(tester, 'Rentenbeginn'),
      'Geburtsdatum und Status aus Einstellungen › Personen',
    );
    final beginn = _tabelle(tester, 'Rentenbeginn');
    expect(
      _jePerson(beginn, 'Geburtsdatum'),
      (tag('geburtsdatum', 'person1'), tag('geburtsdatum', 'person2')),
    );
    expect(_jePerson(beginn, 'Status'), (zelle('status', 'person1'), zelle('status', 'person2')));
    expect(
      _jePerson(beginn, 'Regelaltersgrenze'),
      (zelle('regelaltersgrenze', 'person1'), zelle('regelaltersgrenze', 'person2')),
    );
    expect(
      _jePerson(beginn, 'Regelaltersrente ab'),
      (tag('regelaltersrenteAb', 'person1'), tag('regelaltersrenteAb', 'person2')),
    );
    expect(_jePerson(beginn, 'Abweichender Rentenbeginn'), ('–', '–'));
    expect(
      _jePerson(beginn, 'Rentenbeginn (angesetzt)'),
      (tag('rentenbeginn', 'person1'), tag('rentenbeginn', 'person2')),
    );
    expect(_jePerson(beginn, 'Stand'), (zelle('stand', 'person1'), zelle('stand', 'person2')));
    expect(beginn['Stand']!.$4, 'zum 03.12.2026');
    expect(
      _jePerson(beginn, 'Monate bis Rentenbeginn'),
      (
        '${zelle('monateBisRentenbeginn', 'person1')}',
        '${zelle('monateBisRentenbeginn', 'person2')}',
      ),
    );

    // Markus erreicht die Grenze erst 2039, Petra arbeitet als Rentnerin weiter.
    final aktivrente = _tabelle(tester, 'Aktivrente');
    expect(
      _jePerson(aktivrente, 'Regelaltersgrenze erreicht'),
      (
        zelle('regelaltersgrenzeErreicht', 'person1'),
        zelle('regelaltersgrenzeErreicht', 'person2'),
      ),
    );
    expect(_jePerson(aktivrente, 'Aktivrente'), (zelle('aktivrente', 'person1'), 'genutzt'));
    expect(aktivrente['Aktivrente']!.$4, 'bis ${euroGanz(2000)} Lohn im Monat steuerfrei');
    await beendeApp(tester);
  });

  testWidgets('Rentenhöhe, Besteuerung und Versorgungslücke stimmen mit dem Blatt Rente überein',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Rentenhöhe');

    pruefe(tester, 'Rentenhöhe', {
      'Gesetzliche Rente': 'gesetzlicheRente',
      'Betriebsrente': 'betriebsrente',
      'Private Rente': 'privateRente',
      'Krankenversicherung (Rentneranteil)': 'krankenversicherung',
      'Pflegeversicherung': 'pflegeversicherung',
      'Rente netto vor Steuern': 'renteNetto',
    });
    final hoehe = _tabelle(tester, 'Rentenhöhe');
    // 14,6 % und 2,9 % Zusatzbeitrag je zur Hälfte; Pflege mit Kind 3,6 %.
    expect(
      hoehe['Krankenversicherung (Rentneranteil)']!.$4,
      'halber Satz und halber Zusatzbeitrag: 8,75 %',
    );
    expect(hoehe['Pflegeversicherung']!.$4, 'Rentner zahlen voll: 3,6 %');

    pruefe(tester, 'Besteuerung', {
      'Steuerpflichtiger Teil im Jahr': 'steuerpflichtigerTeil',
      'Rentenfreibetrag im Jahr': 'rentenfreibetrag',
    });
    final besteuerung = _tabelle(tester, 'Besteuerung');
    expect(
      _jePerson(besteuerung, 'Jahr des Rentenbeginns'),
      ('${zelle('jahrRentenbeginn', 'person1')}', '${zelle('jahrRentenbeginn', 'person2')}'),
    );
    expect(_jePerson(besteuerung, 'Besteuerungsanteil'), ('90,5 %', '83,5 %'));

    await _tippe(tester, _chip('Versorgungslücke'));
    pruefe(tester, 'Versorgungslücke', {
      'Gewünschtes Einkommen im Alter': 'wunscheinkommen',
      'Rente netto vor Steuern': 'renteNetto',
      'Lücke pro Monat': 'luecke',
      'Kapitalbedarf zum Rentenbeginn': 'kapitalbedarf',
      'Bereits angespart': 'angespart',
    });
    final luecke = _tabelle(tester, 'Versorgungslücke');
    expect(_jePerson(luecke, 'Rentendauer'), ('25 Jahre', '22 Jahre'));
    expect(_jePerson(luecke, 'Rendite pro Jahr'), ('3 %', '3 %'));
    // Wer in Rente ist, kann nichts mehr ansparen.
    expect(
      luecke['Nötige Sparrate pro Monat'],
      (
        euro(zahl('sparrate', 'person1')),
        zelle('sparrate', 'person2'),
        euro(haushalt('sparrate')),
        'bis zum Rentenbeginn; „–“: Rente läuft bereits',
      ),
    );

    // Deckung des Wunscheinkommens je Person und für den Haushalt.
    for (final (netto, wunsch, anteil) in [
      (zahl('renteNetto', 'person1'), zahl('wunscheinkommen', 'person1'), 0.87),
      (zahl('renteNetto', 'person2'), zahl('wunscheinkommen', 'person2'), 0.84),
      (haushalt('renteNetto'), haushalt('wunscheinkommen'), 0.86),
    ]) {
      expect(find.text('${euro(netto)} von ${euro(wunsch)}'), findsOneWidget);
      expect(find.text(prozent(anteil)), findsOneWidget);
    }

    // Rente mit 63: weniger Monate zum Ansparen, die Aktivrente bleibt bei der Regelaltersgrenze.
    await _tippe(tester, _chip('Rentenbeginn'));
    await _tippe(tester, find.text('Markus ändern'));
    expect(find.text('Renten Markus'), findsOneWidget);
    expect(_feld('Gesetzliche Rente im Monat'), findsOneWidget);
    await tester.enterText(_feld('Rentenbeginn'), '01.09.2035');
    await _tippe(tester, find.text('Speichern'));

    final beginn = _tabelle(tester, 'Rentenbeginn');
    expect(_jePerson(beginn, 'Abweichender Rentenbeginn').$1, '01.09.2035');
    expect(_jePerson(beginn, 'Regelaltersrente ab').$1, tag('regelaltersrenteAb', 'person1'));
    expect(_jePerson(beginn, 'Rentenbeginn (angesetzt)').$1, '01.09.2035');
    expect(_jePerson(beginn, 'Monate bis Rentenbeginn').$1, '104');
    expect(_jePerson(_tabelle(tester, 'Aktivrente'), 'Aktivrente').$1, 'ab 09/2039');
    // Die Sparrate steigt.
    expect(_kennzahlen(tester)[3].$2, isNot(euro(haushalt('sparrate'))));
    await beendeApp(tester);
  });

  testWidgets('Renten und Annahmen zur Versorgungslücke lassen sich eintragen', (tester) async {
    final db = await starteApp(
      tester,
      vorbereiten: (db) async {
        // Wie in der Mappe: Person 1 mit Geburtsdatum und ein Kind im Haushalt.
        final geburtsdatum = datumAus(zelle('geburtsdatum', 'person1'));
        await (db.update(db.personen)..where((p) => p.person.equals(steuerPerson1)))
            .write(PersonenCompanion(geburtsdatum: Value(geburtsdatum)));
        await db.setzeEinstellung(Einstellung.anzahlKinder, '1');
      },
    );
    await _oeffne(tester);

    // Ohne Eingaben sagt die Planung noch nichts aus.
    expect(_hinweis(tester).typ, StatusTyp.info);
    expect(
      _hinweis(tester).text,
      'Noch keine Angaben – Renten und Wunscheinkommen je Person eintragen.',
    );
    expect(
      _kennzahlen(tester)[1],
      ('Versorgungslücke im Monat', euro(0), 'noch ohne Wunscheinkommen'),
    );
    var beginn = _tabelle(tester, 'Rentenbeginn');
    expect(_jePerson(beginn, 'Geburtsdatum'), (tag('geburtsdatum', 'person1'), '–'));
    expect(_jePerson(beginn, 'Stand'), (zelle('stand', 'person1'), '–'));
    expect(_jePerson(beginn, 'Monate bis Rentenbeginn').$2, '–');
    expect(_jePerson(_tabelle(tester, 'Aktivrente'), 'Aktivrente').$2, '–');

    // Eine Rente ohne Geburtsdatum hat keinen Rentenbeginn.
    await _tippe(tester, find.text('Person 2 ändern'));
    expect(find.text('Renten Person 2'), findsOneWidget);
    expect(
      find.text(
        'Monatsrenten laut Renteninformation oder Bescheid. Die Angaben gelten auch für die '
        'Steuerschätzung.',
      ),
      findsOneWidget,
    );
    await tester.enterText(_feld('Gesetzliche Rente im Monat'), '1.240');
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweis(tester).typ, StatusTyp.warnung);
    expect(
      _hinweis(tester).text,
      'Geburtsdatum von Person 2 fehlt – ohne es gibt es weder Rentenbeginn noch Sparrate '
      '(Einstellungen › Personen).',
    );
    await _tippe(tester, find.text('Person 2 ändern'));
    await tester.enterText(_feld('Gesetzliche Rente im Monat'), '');
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweis(tester).typ, StatusTyp.info);

    // Die Renten von Person 1 wie in der Mappe.
    await _tippe(tester, _chip('Rentenhöhe'));
    await _tippe(tester, find.text('Person 1 ändern'));
    await tester.enterText(_feld('Gesetzliche Rente im Monat'), '1.950');
    await tester.enterText(_feld('Betriebsrente im Monat'), '220');
    await tester.enterText(_feld('Private Rente im Monat'), '150');
    await _tippe(tester, find.text('Speichern'));
    expect(
      _jePerson(_tabelle(tester, 'Rentenhöhe'), 'Rente netto vor Steuern').$1,
      euro(zahl('renteNetto', 'person1')),
    );
    expect(
      _hinweis(tester).text,
      'Noch kein Wunscheinkommen – im Bereich Versorgungslücke je Person eintragen.',
    );

    // Die Annahmen: erst mit Fehlern, dann wie in der Mappe.
    await _tippe(tester, _chip('Versorgungslücke'));
    expect(
      _jePerson(_tabelle(tester, 'Versorgungslücke'), 'Rentendauer'),
      ('25 Jahre', '25 Jahre'),
    );
    expect(find.text('kein Wunscheinkommen'), findsNWidgets(3));
    await _tippe(tester, find.text('Person 1 ändern'));
    expect(find.text('Versorgungslücke Person 1'), findsOneWidget);
    await tester.enterText(_feld('Wunscheinkommen im Alter'), '2.400');
    await tester.enterText(_feld('Bereits angespart'), '-1');
    await tester.enterText(_feld('Rentendauer'), '0');
    await tester.enterText(_feld('Rendite pro Jahr'), '25');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    expect(find.text('Ganze Zahl von 1 bis 60'), findsOneWidget);
    expect(find.text('Zahl von 0 bis 20'), findsOneWidget);
    await tester.enterText(_feld('Bereits angespart'), '18.000');
    await tester.enterText(_feld('Rentendauer'), '25');
    await tester.enterText(_feld('Rendite pro Jahr'), '3');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Versorgungslücke Person 1'), findsNothing);

    final luecke = _tabelle(tester, 'Versorgungslücke');
    expect(_jePerson(luecke, 'Lücke pro Monat').$1, euro(zahl('luecke', 'person1')));
    expect(
      _jePerson(luecke, 'Kapitalbedarf zum Rentenbeginn').$1,
      euro(zahl('kapitalbedarf', 'person1')),
    );
    expect(
      _jePerson(luecke, 'Nötige Sparrate pro Monat'),
      (euro(zahl('sparrate', 'person1')), '–'),
    );
    expect(_hinweis(tester).typ, StatusTyp.warnung);
    expect(
      _hinweis(tester).text,
      'Versorgungslücke: Im Alter fehlen ${euro(zahl('luecke', 'person1'))} im Monat. '
      'Nötige Sparrate bis zum Rentenbeginn: ${euro(zahl('sparrate', 'person1'))} im Monat.',
    );

    // Renten und Annahmen teilen sich eine Zeile, ohne einander zu überschreiben.
    final gespeichert = await tester.runAsync(() => db.select(db.rentenangaben).get());
    final p1 = gespeichert!.singleWhere((r) => r.person == steuerPerson1);
    expect((p1.gesetzlicheRente, p1.betriebsrente, p1.privateRente), (1950, 220, 150));
    expect(
      (p1.wunscheinkommen, p1.rentendauerJahre, p1.rendite, p1.angespart),
      (2400, 25, 0.03, 18000),
    );

    // Reicht die Rente für das Wunscheinkommen, bleibt keine Lücke.
    await _tippe(tester, find.text('Person 1 ändern'));
    expect(tester.widget<TextFormField>(_feld('Rendite pro Jahr')).controller!.text, '3');
    await tester.enterText(_feld('Wunscheinkommen im Alter'), '2.000');
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweis(tester).typ, StatusTyp.positiv);
    expect(
      _hinweis(tester).text,
      'Keine Versorgungslücke: Die Renten decken das gewünschte Einkommen.',
    );
    expect(_kennzahlen(tester)[3].$2, euro(0));
    expect(find.text('${euro(2000)} von ${euro(2000)}'), findsNWidgets(2));
    expect(find.text(prozent(1)), findsNWidgets(2));
    await beendeApp(tester);
  });

  testWidgets('ein Jahr nach der jüngsten Lieferung: Stand prüfen', (tester) async {
    final jahr = neuestesParameterjahr + 1;
    await starteApp(
      tester,
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.planjahr, '$jahr'),
    );
    await _oeffne(tester);
    expect(_hinweis(tester).zusatz, 'Parameter Stand ${jahr - 1} – für $jahr prüfen');
    await beendeApp(tester);
  });
}
