import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart' show personenProvider;
import 'package:finanzplanung/app/app.dart';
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
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  group('Angabe zu Kindern', () {
    const p1 = steuerPerson1;
    const p2 = steuerPerson2;
    const fehltPetra = 'Bitte angeben, ob Petra Kinder hat oder hatte. Bis dahin rechnet die App '
        'mit dem höheren Beitrag für Kinderlose.';

    Future<void> person(AppDatenbank db, String rolle, PersonenCompanion daten) =>
        (db.update(db.personen)..where((p) => p.person.equals(rolle))).write(daten);

    PersonenCompanion kinderangabe(bool? wert) =>
        PersonenCompanion(elterneigenschaft: Value(wert));

    /// Die Beispieldaten mit [kinder] im Haushalt; Markus hat 1.950 €, Petra
    /// 1.240 € gesetzliche Rente.
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      required int kinder,
      Future<void> Function(AppDatenbank db)? zusatz,
      Stream<List<PersonZeile>>? personen,
      String? bereich,
    }) async {
      final db = await starteApp(
        tester,
        ueberschreiben: [
          if (personen != null) personenProvider.overrideWith((ref) => personen),
        ],
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(Einstellung.anzahlKinder, '$kinder');
          await zusatz?.call(db);
        },
      );
      await _oeffne(tester, bereich);
      return db;
    }

    /// Das Band unter dem Hauptband; `null`, wenn es keines gibt.
    Hinweisband? zweites(WidgetTester tester) {
      final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
      expect(baender.length, inInclusiveRange(1, 2));
      expect(baender.first.zusatz, 'Parameter Stand 2026');
      return baender.length == 1 ? null : baender.last;
    }

    void erwarte(WidgetTester tester, StatusTyp typ, String text, String? knopf) {
      final band = zweites(tester)!;
      expect((band.typ, band.text, band.aktion, band.zusatz), (typ, text, knopf, null));
      expect(band.onAktion, knopf == null ? isNull : isNotNull);
    }

    String pflegesatz(WidgetTester tester) =>
        _tabelle(tester, 'Rentenhöhe')['Pflegeversicherung']!.$4;

    testWidgets('fehlt sie bei Petra, steht das Band in allen drei Bereichen', (tester) async {
      await starte(tester, kinder: 0, zusatz: (db) => person(db, p1, kinderangabe(true)));
      for (final bereich in ['Rentenbeginn', 'Rentenhöhe', 'Versorgungslücke']) {
        await _tippe(tester, _chip(bereich));
        erwarte(tester, StatusTyp.info, fehltPetra, 'Angabe ergänzen');
      }
      final baender = find.byType(Hinweisband);
      expect(tester.getTopLeft(baender.last).dy - tester.getBottomLeft(baender.first).dy, 8);
      await beendeApp(tester);
    });

    testWidgets('fehlt sie bei beiden, führt der Knopf erst zu Markus, dann zu Petra',
        (tester) async {
      final db = await starte(tester, kinder: 0, bereich: 'Rentenhöhe');
      erwarte(
        tester,
        StatusTyp.info,
        'Bitte angeben, ob Markus und Petra Kinder haben oder hatten. Bis dahin rechnet die App '
        'mit dem höheren Beitrag für Kinderlose.',
        'Angabe ergänzen',
      );
      expect(pflegesatz(tester), 'Rentner zahlen voll: 4,2\u00a0%');

      await _tippe(tester, find.text('Angabe ergänzen'));
      expect(find.text('Person 1 bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Nicht angegeben'));
      await _tippe(tester, find.text('Ja').last);
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      erwarte(tester, StatusTyp.info, fehltPetra, 'Angabe ergänzen');
      expect(pflegesatz(tester), 'Rentner zahlen voll: Markus 3,6\u00a0%, Petra 4,2\u00a0%');
      expect(
        _jePerson(_tabelle(tester, 'Rentenhöhe'), 'Pflegeversicherung'),
        (euro(-70.2), euro(-52.08)),
      );

      // Ohne Antwort bleibt das Band stehen.
      await _tippe(tester, find.text('Angabe ergänzen'));
      expect(find.text('Person 2 bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      erwarte(tester, StatusTyp.info, fehltPetra, 'Angabe ergänzen');

      await _tippe(tester, find.text('Angabe ergänzen'));
      await _tippe(tester, find.text('Nicht angegeben'));
      await _tippe(tester, find.text('Nein').last);
      await _tippe(tester, find.text('Speichern'));
      expect(zweites(tester), isNull);
      final zeilen = (await tester.runAsync(() => db.select(db.personen).get()))!;
      expect(
        {for (final p in zeilen) p.person: p.elterneigenschaft},
        {p1: true, p2: false},
      );
      await beendeApp(tester);
    });

    for (final (fall, kinder, zusatz) in <(String, int, Future<void> Function(AppDatenbank)?)>[
      ('mit einem Kind im Haushalt', 1, null),
      (
        'bei vor 1940 Geborenen',
        0,
        (db) async {
          for (final rolle in [p1, p2]) {
            await person(
                db, rolle, PersonenCompanion(geburtsdatum: Value(DateTime.utc(1939, 12, 31))));
          }
        },
      ),
      (
        'ohne gesetzliche Rente',
        0,
        (db) => db
            .update(db.rentenangaben)
            .write(const RentenangabenCompanion(gesetzlicheRente: Value(0))),
      ),
    ]) {
      testWidgets('$fall gibt es kein Band', (tester) async {
        await starte(tester, kinder: kinder, zusatz: zusatz);
        expect(zweites(tester), isNull);
        await beendeApp(tester);
      });
    }

    for (final (rollen, kinder, text) in const [
      (
        [p2],
        1,
        'Für Petra steht bei „Hat oder hatte Kinder“ „Nein“, im Haushalt ist aber 1 Kind '
            'eingetragen. Bitte prüfen – stimmt beides, ist nichts zu tun.',
      ),
      (
        [p2],
        2,
        'Für Petra steht bei „Hat oder hatte Kinder“ „Nein“, im Haushalt sind aber 2 Kinder '
            'eingetragen. Bitte prüfen – stimmt beides, ist nichts zu tun.',
      ),
      (
        [p1, p2],
        1,
        'Für Markus und Petra steht bei „Hat oder hatte Kinder“ „Nein“, im Haushalt ist aber '
            '1 Kind eingetragen. Bitte prüfen – stimmt beides, ist nichts zu tun.',
      ),
    ]) {
      testWidgets('„Nein“ bei ${rollen.length} und $kinder im Haushalt ist zu prüfen',
          (tester) async {
        await starte(tester, kinder: kinder, zusatz: (db) async {
          for (final rolle in rollen) {
            await person(db, rolle, kinderangabe(false));
          }
        });
        erwarte(tester, StatusTyp.neutral, text, 'Angabe prüfen');
        await _tippe(tester, find.text('Angabe prüfen'));
        expect(find.text('${rollen.first} bearbeiten'), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('fehlt die Zeile von Markus, führt der Knopf zu Petra', (tester) async {
      await starte(
        tester,
        kinder: 0,
        zusatz: (db) => (db.delete(db.personen)..where((p) => p.person.equals(p1))).go(),
      );
      expect(zweites(tester)!.text, startsWith('Bitte angeben, ob Person 1 und Petra Kinder '));
      await _tippe(tester, find.text('Angabe ergänzen'));
      expect(find.text('Person 2 bearbeiten'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Personenzeile steht das Band ohne Knopf', (tester) async {
      await starte(tester, kinder: 0, zusatz: (db) => db.delete(db.personen).go());
      erwarte(
        tester,
        StatusTyp.info,
        'Bitte angeben, ob Person 1 und Person 2 Kinder haben oder hatten. Bis dahin rechnet die '
        'App mit dem höheren Beitrag für Kinderlose.',
        null,
      );
      expect(
        find.descendant(of: find.byType(Hinweisband), matching: find.byType(TextButton)),
        findsNothing,
      );
      await beendeApp(tester);
    });

    group('der Knopf öffnet den jetzigen Stand:', () {
      late StreamController<List<PersonZeile>> strom;
      setUp(() => strom = StreamController());
      tearDown(() => unawaited(strom.close()));

      final markus = PersonZeile(
        id: 7,
        person: p1,
        name: 'Markus',
        geburtsdatum: DateTime.utc(1972, 8, 20),
        status: 'Arbeitnehmer',
        kirchensteuer: true,
      );

      /// Startet mit [markus] und liefert die Aktion des Bands, wie es dann dasteht.
      Future<VoidCallback> aktion(WidgetTester tester) async {
        strom.add([markus]);
        await starte(tester, kinder: 0, personen: strom.stream);
        return zweites(tester)!.onAktion!;
      }

      testWidgets('eine inzwischen geänderte Angabe', (tester) async {
        final oeffnen = await aktion(tester);
        strom.add([markus.copyWith(elterneigenschaft: const Value(true))]);
        // Die Zeile ist da, das Band aber noch das alte.
        await tester.idle();
        oeffnen();
        await tester.pumpAndSettle();
        final feld = find.widgetWithText(DropdownButtonFormField<bool?>, 'Hat oder hatte Kinder');
        expect(tester.widget<DropdownButtonFormField<bool?>>(feld).initialValue, isTrue);
        await beendeApp(tester);
      });

      testWidgets('nichts, wenn es die Zeile nicht mehr gibt', (tester) async {
        final oeffnen = await aktion(tester);
        // Dieselbe Rolle, aber eine andere Zeile.
        strom.add([markus.copyWith(id: 8)]);
        await tester.idle();
        oeffnen();
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        await beendeApp(tester);
      });
    });

    testWidgets('solange die Personen neu laden, öffnet der Knopf nichts', (tester) async {
      Completer<void>? frei;
      await starteApp(
        tester,
        ueberschreiben: [
          personenProvider.overrideWith((ref) async* {
            await frei?.future;
            yield [
              const PersonZeile(
                id: 7,
                person: p1,
                name: 'Markus',
                status: 'Arbeitnehmer',
                kirchensteuer: true,
              ),
            ];
          }),
        ],
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(Einstellung.anzahlKinder, '0');
        },
      );
      await _oeffne(tester);
      frei = Completer<void>();
      ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)))
          .invalidate(personenProvider);
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Angabe ergänzen'));
      expect(find.byType(Dialog), findsNothing);
      frei.complete();
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Angabe ergänzen'));
      expect(find.text('Person 1 bearbeiten'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der Satz der Pflegeversicherung folgt dem Planjahr', (tester) async {
      await starte(tester, kinder: 0, bereich: 'Rentenhöhe', zusatz: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2027');
        await person(db, p1, kinderangabe(true));
        await person(db, p2, kinderangabe(false));
      });
      expect(pflegesatz(tester), 'Rentner zahlen voll: Markus 3,6\u00a0%, Petra 4,5\u00a0%');
      await beendeApp(tester);
    });

    for (final (fall, ohneRente, satz) in const [
      ('zählt nur Petra, wenn nur sie eine gesetzliche Rente hat', [p1], '4,2'),
      ('zählt Markus, wenn keiner eine hat', [p1, p2], '3,6'),
    ]) {
      testWidgets('beim Satz $fall', (tester) async {
        await starte(tester, kinder: 0, bereich: 'Rentenhöhe', zusatz: (db) async {
          await person(db, p1, kinderangabe(true));
          await person(db, p2, kinderangabe(false));
          await (db.update(db.rentenangaben)..where((r) => r.person.isIn(ohneRente)))
              .write(const RentenangabenCompanion(gesetzlicheRente: Value(0)));
        });
        expect(pflegesatz(tester), 'Rentner zahlen voll: $satz\u00a0%');
        await beendeApp(tester);
      });
    }

    testWidgets('bei 1100 × 700 bleiben Band und Tabellenkopf auch mit langen Namen lesbar',
        (tester) async {
      const lang1 = 'Markus mit einem besonders langen Anzeigenamen';
      const lang2 = 'Petra mit einem ebenso langen Anzeigenamen';
      await starte(tester, kinder: 0, zusatz: (db) async {
        await person(db, p1, const PersonenCompanion(name: Value(lang1)));
        await person(db, p2, const PersonenCompanion(name: Value(lang2)));
      });
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      final knopf = find.text('Angabe ergänzen');
      expect(knopf.hitTestable(), findsOneWidget);
      final satz = find.textContaining('$lang1 und $lang2 Kinder haben');
      expect(tester.renderObject<RenderParagraph>(satz).didExceedMaxLines, isFalse);
      expect(tester.getRect(knopf).left, greaterThan(tester.getRect(satz).right));

      for (final titel in ['Rentenbeginn', 'Rentenhöhe', 'Versorgungslücke']) {
        await _tippe(tester, _chip(titel));
        final kopf = find.widgetWithText(Tabellenkopf, titel);
        final knoepfe = [
          for (final name in [lang1, lang2])
            tester.getRect(find.widgetWithText(TextButton, '$name ändern')),
        ];
        final zusammenfassung = tester.getRect(find.descendant(
          of: kopf,
          matching: find.text(_zusammenfassung(tester, titel)),
        ));
        if (titel == 'Rentenbeginn') {
          expect(knoepfe[0].top, greaterThanOrEqualTo(zusammenfassung.bottom));
        }
        for (final rect in knoepfe) {
          expect(rect.overlaps(zusammenfassung), isFalse, reason: titel);
          expect(rect.right, lessThanOrEqualTo(tester.getRect(kopf).right), reason: titel);
        }
        expect(knoepfe[1].top, greaterThanOrEqualTo(knoepfe[0].bottom), reason: titel);

        // Beim waagerechten Verschieben bleibt der Kopf stehen.
        final vorher = tester.getRect(kopf);
        final tabelle = find.widgetWithText(Datentabelle, titel);
        final spalte = find.descendant(of: tabelle, matching: find.text('Position')).first;
        await tester.ensureVisible(spalte);
        await tester.pumpAndSettle();
        final links = tester.getTopLeft(spalte).dx;
        await tester.drag(spalte, const Offset(-150, 0));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(spalte).dx, lessThan(links), reason: titel);
        expect(tester.getRect(kopf).left, vorher.left, reason: titel);
        expect(tester.getRect(kopf).right, lessThanOrEqualTo(1100), reason: titel);
      }
      await beendeApp(tester);
    });
  });

  group('Dialog der Versorgungslücke', () {
    Finder band() =>
        find.descendant(of: find.byType(Dialog), matching: find.byType(Hinweisband));

    Rect sichtbar(WidgetTester tester) => tester.getRect(find
        .descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView))
        .first);

    testWidgets('scheitert das Speichern, bleibt er mit den Eingaben offen; der zweite Versuch '
        'gelingt', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      Future<RentenangabenZeile> gespeichert() async => (await tester.runAsync(
            () => (db.select(db.rentenangaben)..where((r) => r.person.equals(steuerPerson1)))
                .getSingle(),
          ))!;
      final vorher = await gespeichert();
      await _oeffne(tester, 'Versorgungslücke');
      await _tippe(tester, find.text('Markus ändern'));
      const eingaben = {
        'Wunscheinkommen im Alter': '2.600',
        'Bereits angespart': '19.500',
        'Rentendauer': '27',
        'Rendite pro Jahr': '4',
      };
      for (final MapEntry(key: feld, value: text) in eingaben.entries) {
        await tester.enterText(_feld(feld), text);
      }
      for (final vorgang in ['INSERT', 'UPDATE']) {
        await tester.runAsync(
          () => db.customStatement('CREATE TRIGGER stoerung_$vorgang BEFORE $vorgang ON '
              "rentenangaben BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
        );
      }
      // Im niedrigen Fenster läge das Band sonst unter dem Rand.
      tester.view.physicalSize = const Size(1100, 380);
      await tester.pumpAndSettle();
      await tester.showKeyboard(_feld('Bereits angespart'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('Versorgungslücke Markus'), findsOneWidget);
      final gezeigt = tester.widget<Hinweisband>(band());
      expect(gezeigt.typ, StatusTyp.kritisch);
      expect(
        gezeigt.text,
        allOf(startsWith('Das ließ sich nicht speichern. ('), contains('gestört'), endsWith(')')),
      );
      final stelle = tester.getRect(band());
      expect(stelle.top, greaterThanOrEqualTo(sichtbar(tester).top));
      expect(stelle.bottom, lessThanOrEqualTo(sichtbar(tester).bottom));
      expect(
        {
          for (final feld in eingaben.keys)
            feld: tester.widget<TextFormField>(_feld(feld)).controller!.text,
        },
        eingaben,
      );
      for (final knopf in [
        find.widgetWithText(FilledButton, 'Speichern'),
        find.widgetWithText(TextButton, 'Abbrechen'),
      ]) {
        expect(tester.widget<ButtonStyleButton>(knopf).onPressed, isNotNull);
      }
      expect(await gespeichert(), vorher);

      // Schon ein Versuch, der an der Prüfung hängen bleibt, nimmt die Meldung weg.
      await tester.enterText(_feld('Bereits angespart'), '-1');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Speichern'));
      expect(band(), findsNothing);
      expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
      await tester.enterText(_feld('Bereits angespart'), '19.500');
      await tester.pumpAndSettle();

      for (final vorgang in ['INSERT', 'UPDATE']) {
        await tester.runAsync(() => db.customStatement('DROP TRIGGER stoerung_$vorgang'));
      }
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(
        await gespeichert(),
        vorher.copyWith(
          wunscheinkommen: 2600,
          angespart: 19500,
          rentendauerJahre: 27,
          rendite: 0.04,
        ),
      );
      await beendeApp(tester);
    });

    testWidgets('nach einer gescheiterten Prüfung rollt er zum obersten Feld mit einem Fehler',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Versorgungslücke');
      await _tippe(tester, find.text('Markus ändern'));
      await tester.enterText(_feld('Wunscheinkommen im Alter'), '-1');
      await tester.enterText(_feld('Rentendauer'), '');
      // So niedrig, dass neben „Speichern“ kein Feld mehr ins Bild passt.
      tester.view.physicalSize = const Size(1100, 230);
      await tester.pumpAndSettle();
      final speichern = find.text('Speichern');
      await tester.ensureVisible(speichern);
      await tester.pumpAndSettle();
      final oben = sichtbar(tester).top;
      expect(tester.getRect(_feld('Wunscheinkommen im Alter')).bottom, lessThan(oben));

      await tester.tap(speichern);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      final feld = tester.getRect(_feld('Wunscheinkommen im Alter'));
      expect(feld.top, greaterThanOrEqualTo(oben));
      expect(feld.bottom, lessThanOrEqualTo(sichtbar(tester).bottom));
      await beendeApp(tester);
    });
  });
}
