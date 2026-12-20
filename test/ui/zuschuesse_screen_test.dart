import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeld.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/kennzahlkarte.dart';
import 'package:finanzplanung/ui/widgets/personentabelle.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:finanzplanung/ui/widgets/wertetabelle.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_screen.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/wohngeldtabellen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

const _checkTitel = 'Zuschüsse & Leistungen – Check';
const _wohngeldTitel = 'Wohngeld nach § 19 WoGG';
const _einkommenTitel = 'Einkommen nach Wohngeldgesetz';
const _hilfsrechnungTitel = 'Kinderzuschlag & Grundsicherung';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);
Finder _auswahl<T>(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<T>, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Zuschüsse')),
  );
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

Hinweisband _hinweis(WidgetTester tester) => tester.widget<Hinweisband>(find.byType(Hinweisband));

/// Eine Zeile der Check-Liste, wie die Tabelle sie zeigt.
typedef _Checkzeile = ({
  String voraussetzung,
  StatusTyp? typ,
  String status,
  String monat,
  String jahr,
  String zusaetzlich,
});

String _text(Widget zelle) => (zelle as Text).data!;

/// Die Check-Liste: Leistung → Zeile. Die Summe steht unter ihrem Titel.
Map<String, _Checkzeile> _check(WidgetTester tester) {
  final finder = find.widgetWithText(Datentabelle, _checkTitel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  final zeilen = <String, _Checkzeile>{};
  for (var i = 0; i < tabelle.zeilen; i++) {
    final [leistung, status, monat, jahr, zusaetzlich] = tabelle.zellen(context, i);
    final (name, voraussetzung) = switch (leistung) {
      Column(children: [final oben, final unten]) => (_text(oben), _text(unten)),
      _ => (_text(leistung), ''),
    };
    zeilen[name] = (
      voraussetzung: voraussetzung,
      typ: status is StatusChip ? status.typ : null,
      status: switch (status) {
        StatusChip(:final text) => text,
        Text(:final data?) => data,
        _ => '',
      },
      monat: monat is Text ? _text(monat) : '',
      jahr: jahr is Text ? _text(jahr) : '',
      zusaetzlich: _text(zusaetzlich),
    );
  }
  return zeilen;
}

/// Die Zeilen der Wertetabelle mit diesem Titel: Position → Werte und Hinweis.
Map<String, (List<String>, String)> _werte(WidgetTester tester, String titel) => {
      for (final z
          in tester.widget<Wertetabelle>(find.widgetWithText(Wertetabelle, titel)).zeilen)
        z.position: (z.werte, z.hinweis),
    };

/// Die Zeilen der Einkommenstabelle: Position → Person 1, Person 2 und Haushalt.
Map<String, (String, String, String)> _einkommen(WidgetTester tester) => {
      for (final z in tester
          .widget<Personentabelle>(find.widgetWithText(Personentabelle, _einkommenTitel))
          .zeilen)
        z.position: (z.person1, z.person2, z.haushalt),
    };

List<(String, String)> _karte(WidgetTester tester, String titel) =>
    tester.widget<Kennzahlkarte>(find.widgetWithText(Kennzahlkarte, titel)).zeilen;

/// Zusammenfassung rechts im Kopf der Tabelle mit diesem Titel.
String _zusammenfassung(WidgetTester tester, String titel) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('zuschuesse') as Map<String, dynamic>;
  final eingaben = soll['eingaben'] as Map<String, dynamic>;
  final einkommen = soll['einkommen'] as Map<String, dynamic>;
  final wohngeld = soll['wohngeld'] as Map<String, dynamic>;
  final hilfsrechnung = soll['hilfsrechnung'] as Map<String, dynamic>;
  final check = (soll['check'] as List).cast<Map<String, dynamic>>();
  final zusaetzlich = (soll['zusaetzlichMoeglich'] as num).toDouble();
  final parameter = Parametersatz.ausSeed(2026, steuerparameter2026);

  double zahl(Object? wert) => (wert as num).toDouble();
  Object? spalte(Map<String, dynamic> bereich, String zeile, String name) =>
      (bereich[zeile] as Map<String, dynamic>)[name];

  /// Die Beträge einer Zeile aus Abschnitt 3 des Blatts: Aktuell und Szenario.
  List<String> beide(String zeile) => [
        euro(zahl(spalte(wohngeld, zeile, 'aktuell'))),
        euro(zahl(spalte(wohngeld, zeile, 'szenario'))),
      ];

  testWidgets('zeigt die Prüfung der Mappe: Kennzahlen, Hinweis und Check-Liste', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(
      find.text(
        'Wohngeld, Kinderzuschlag und weitere Leistungen – was für den Haushalt möglich ist. '
        'Stand 03.12.2026.',
      ),
      findsOneWidget,
    );
    final grenze = zahl(spalte(wohngeld, 'einkommensgrenze', 'aktuell'));
    expect(_kennzahlen(tester), [
      (
        'Zusätzlich möglich im Monat',
        euro(zusaetzlich),
        '${euro(zusaetzlich * 12)} im Jahr · 3 Leistungen',
      ),
      ('Wohngeld im Monat', euro(0), 'Einkommen zu hoch'),
      (
        'Gesamteinkommen nach WoGG',
        euro(zahl(spalte(einkommen, 'gesamteinkommen', 'haushalt'))),
        'Wohngeld bis ${euro(grenze)} im Monat',
      ),
      (
        'Kinderzuschlag im Monat',
        euro(zahl(hilfsrechnung['kinderzuschlag'])),
        'Einkommen zu hoch',
      ),
    ]);
    // Testfall 10 der Spezifikation: rund 63 € im Monat.
    expect(zusaetzlich.round(), 63);
    expect(_kennzahlen(tester)[0].$2, euro(62.61));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(
      hinweis.text,
      'Zusätzlich möglich: Riester-Zulagen, Arbeitnehmersparzulage (VL) und Wohnungsbauprämie '
      '– zusammen ${euro(zusaetzlich)} im Monat.',
    );
    expect(hinweis.zusatz, 'Parameter Stand 2026 · Wohngeld 2025/2026');

    expect(_zusammenfassung(tester, _checkTitel), '14 Leistungen · 3 zusätzlich möglich');
    final liste = _check(tester);
    expect(liste, hasLength(check.length + 1));
    for (final (i, zeile) in check.indexed) {
      final leistung = Leistung.values[i];
      expect(leistung.bezeichnung, zeile['leistung']);
      final ist = liste[leistungText(leistung)];
      expect(ist, isNotNull, reason: leistung.bezeichnung);

      // Die Mappe beginnt den Status mit einem Zeichen, die Oberfläche zeigt eine Farbe.
      final status = zeile['status'] as String;
      final entfaellt = status == '–';
      expect(
        (ist!.typ, ist.status),
        switch (status[0]) {
          '✔' => (StatusTyp.positiv, status.substring(2)),
          '●' => (StatusTyp.info, status.substring(2)),
          '✖' => (StatusTyp.neutral, status.substring(2)),
          '–' => (null, 'entfällt'),
          _ => (StatusTyp.neutral, status),
        },
        reason: leistung.bezeichnung,
      );
      String betrag(Object? wert) => wert == null || entfaellt ? '–' : euro(zahl(wert));
      expect(
        (ist.monat, ist.jahr, ist.zusaetzlich),
        (
          betrag(zeile['monat']),
          betrag(zeile['jahr']),
          zahl(zeile['zusaetzlich']) > 0 ? euro(zahl(zeile['zusaetzlich'])) : '–',
        ),
        reason: leistung.bezeichnung,
      );
      expect(ist.voraussetzung, isNotEmpty, reason: leistung.bezeichnung);
    }
    expect(liste['Zusätzlich möglich pro Monat']!.zusaetzlich, euro(zusaetzlich));

    // Die Hinweise nennen die Sätze der Parameter.
    expect(
      liste['Riester-Zulagen']!.voraussetzung,
      '${euroGanz(175)} je Förderberechtigtem und ${euroGanz(300)} je Kind; '
      'Eigenbeitrag 4 % vom Vorjahresbrutto',
    );
    expect(
      liste['Arbeitnehmersparzulage (VL)']!.voraussetzung,
      'vermögenswirksame Leistungen über den Arbeitgeber; '
      'Fonds ${prozent(0.2)}, Bausparen ${prozent(0.09)}',
    );
    expect(
      liste['Wohnungsbauprämie']!.voraussetzung,
      '${prozent(0.1)} auf bis zu ${euroGanz(700)} Bauspareinzahlung je Person; '
      'Antrag über die Bausparkasse',
    );
    expect(
      liste['Wohngeld / Lastenzuschuss']!.voraussetzung,
      'Wohngeldstelle der Gemeinde; nicht zusammen mit Grundsicherung oder Bürgergeld',
    );
    expect(find.textContaining('verbindlich entscheidet die zuständige Stelle'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Wohngeld, Einkommen und Hilfsrechnung stimmen mit dem Blatt Zuschüsse überein',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Wohngeld');

    expect(_zusammenfassung(tester, _wohngeldTitel), 'heute und nach eigenen Annahmen');
    final tabelle = _werte(tester, _wohngeldTitel);
    expect(tabelle.keys, [
      'Haushaltsmitglieder',
      'Mietenstufe',
      'Wohnsituation',
      'Miete bzw. Belastung',
      'Monatliches Gesamteinkommen (Y)',
      'Höchstbetrag (Anlage 1 WoGG)',
      '+ Klimakomponente',
      '+ Entlastung Heizkosten',
      'Zu berücksichtigende Miete (M)',
      'Angesetztes Einkommen (Y)',
      'Wohngeld pro Monat',
      'Einkommensgrenze',
      'Status',
    ]);
    expect(tabelle['Haushaltsmitglieder']!.$1, ['3', '2']);
    expect(tabelle['Haushaltsmitglieder']!.$2, 'heute: 2 Erwachsene und 1 Kind');
    expect(tabelle['Mietenstufe']!.$1, ['III', 'III']);
    expect(tabelle['Wohnsituation']!.$1, ['Miete', 'Eigenheim']);
    for (final MapEntry(key: position, value: zeile) in {
      'Miete bzw. Belastung': 'miete',
      'Monatliches Gesamteinkommen (Y)': 'einkommen',
      'Höchstbetrag (Anlage 1 WoGG)': 'hoechstbetrag',
      '+ Klimakomponente': 'klima',
      '+ Entlastung Heizkosten': 'heizkosten',
      'Zu berücksichtigende Miete (M)': 'm',
      'Angesetztes Einkommen (Y)': 'yAngesetzt',
      'Wohngeld pro Monat': 'wohngeld',
      'Einkommensgrenze': 'einkommensgrenze',
    }.entries) {
      expect(tabelle[position]!.$1, beide(zeile), reason: position);
    }
    // Die Mappe schreibt „✖ Einkommen zu hoch“.
    expect(tabelle['Status']!.$1, ['Einkommen zu hoch', 'Einkommen zu hoch']);
    expect(spalte(wohngeld, 'status', 'szenario'), '✖ Einkommen zu hoch');
    expect(
      tabelle['Monatliches Gesamteinkommen (Y)']!.$2,
      'Szenario: nur die Renten, ${prozent(0.1)} Abzug',
    );
    expect(
      tabelle['Wohngeld pro Monat']!.$2,
      '1,15 × (M − (a + b·M + c·Y) · Y), ab ${euroGanz(10)}',
    );

    expect(_karte(tester, 'Haushalt'), [
      ('Erwachsene im Haushalt', '${eingaben['erwachsene']}'),
      ('Kinder mit Kindergeld', '${eingaben['kinder']} · aus der Steuer'),
      ('Haushaltsmitglieder', '${eingaben['haushaltsmitglieder']}'),
      ('Alleinerziehend', 'Nein'),
      ('Schwerbehinderte Haushaltsmitglieder', '0'),
      ('Gezahlter Unterhalt im Jahr', euro(0)),
      ('Freibetrag Grundrentenzeiten im Jahr', euro(0)),
      ('Sonstige Einkünfte Markus im Jahr', euro(0)),
      ('Sonstige Einkünfte Petra im Jahr', euro(0)),
    ]);
    expect(_karte(tester, 'Wohnung'), [
      ('Mietenstufe des Wohnorts', eingaben['mietenstufe']),
      ('Wohnsituation', eingaben['wohnform']),
      ('Bruttokaltmiete im Monat', euro(zahl(eingaben['bruttokaltmiete']))),
      ('Heiz- und Warmwasserkosten im Monat', euro(zahl(eingaben['heizkosten']))),
      ('Wohnfläche Eigenheim', '120 m²'),
      // Die Kredite der Mappe sind Konsumkredite: Es gelten die Werte von Hand.
      ('Zinsen Baufinanzierung im Monat', '${euro(zahl(eingaben['zinsen']))} · von Hand'),
      ('Tilgung Baufinanzierung im Monat', '${euro(zahl(eingaben['tilgung']))} · von Hand'),
      ('Grundsteuer im Jahr', euro(zahl(eingaben['grundsteuer']))),
      ('Verwaltungskosten im Monat', euro(zahl(eingaben['verwaltungskosten']))),
      ('Kalte Nebenkosten im Monat', euro(zahl(eingaben['kalteNebenkosten']))),
      ('Pauschale Instandhaltung im Monat', euro(zahl(eingaben['pauschale']))),
      ('Belastung im Monat (Lastenzuschuss)', euro(zahl(eingaben['belastung']))),
    ]);

    await _tippe(tester, _chip('Einkommen'));
    expect(_zusammenfassung(tester, _einkommenTitel), 'pro Jahr · aus der Steuerschätzung 2026');
    final ist = _einkommen(tester);
    for (final MapEntry(key: position, value: zeile) in {
      'Bruttoarbeitslohn': 'bruttolohn',
      // Die Mappe führt die Abzüge als negative Zahlen.
      '– Werbungskosten': 'werbungskosten',
      'Renten brutto': 'renten',
      '– Werbungskosten Rente': 'werbungskostenRente',
      'Sonstige Einkünfte': 'sonstige',
      'Summe': 'summe',
      'Jahreseinkommen': 'jahreseinkommen',
    }.entries) {
      expect(
        ist[position],
        (
          euro(zahl(spalte(einkommen, zeile, 'person1'))),
          euro(zahl(spalte(einkommen, zeile, 'person2'))),
          euro(zahl(spalte(einkommen, zeile, 'haushalt'))),
        ),
        reason: position,
      );
    }
    for (final MapEntry(key: position, value: zeile) in {
      'Steuern vom Einkommen': 'steuern',
      'Kranken- und Pflegeversicherung': 'kvPv',
      'Rentenversicherung': 'rv',
    }.entries) {
      expect(
        ist[position],
        (spalte(einkommen, zeile, 'person1'), spalte(einkommen, zeile, 'person2'), ''),
        reason: position,
      );
    }
    expect(ist['Pauschalabzug'], (prozent(0.3), prozent(0.2), ''));
    expect(
      ist['– Freibeträge und gezahlter Unterhalt'],
      ('', '', euro(zahl(spalte(einkommen, 'freibetraege', 'haushalt')))),
    );
    expect(
      ist['Monatliches Gesamteinkommen (Y)'],
      ('', '', euro(zahl(spalte(einkommen, 'gesamteinkommen', 'haushalt')))),
    );

    expect(_zusammenfassung(tester, _hilfsrechnungTitel), 'grobe Hilfsrechnung · pro Monat');
    final hilfe = _werte(tester, _hilfsrechnungTitel);
    expect(
      {for (final e in hilfe.entries) e.key: e.value.$1.single},
      {
        'Unterkunftskosten kalt': euro(zahl(hilfsrechnung['unterkunftskosten'])),
        'Erwerbseinkommen der Eltern, brutto': euro(zahl(hilfsrechnung['erwerbseinkommen'])),
        // Der Nebenjob der Mappe endete am 30.06.2026 – die App zählt ihn am
        // Stichtag nicht mehr, bewusst anders als Zuschüsse!C82.
        'Nettoeinkommen der Eltern': euro(zahl(hilfsrechnung['nettoeinkommen']) - 450),
        'Elternbedarf': euro(zahl(hilfsrechnung['elternbedarf'])),
        'Kinderzuschlag geschätzt': euro(zahl(hilfsrechnung['kinderzuschlag'])),
        'Mindesteinkommen erreicht': hilfsrechnung['mindesteinkommen'] == true ? 'Ja' : 'Nein',
        'Bedarf Grundsicherung im Alter': euro(zahl(hilfsrechnung['bedarfGrundsicherung'])),
        'Renten netto Haushalt': euro(zahl(hilfsrechnung['rentenNetto'])),
      },
    );
    expect(hilfe['Nettoeinkommen der Eltern']!.$1.single, euro(6330.19));
    expect(
      hilfe['Nettoeinkommen der Eltern']!.$2,
      'aktive Einnahmen zum Stichtag: Gehalt, Nebeneinkommen, Rente und Kapitalerträge',
    );
    expect(
      hilfe['Kinderzuschlag geschätzt']!.$2,
      'höchstens ${euroGanz(297)} je Kind; '
      '${prozent(0.45)} des Einkommens über dem Bedarf zählen',
    );
    expect(
      hilfe['Mindesteinkommen erreicht']!.$2,
      'Paare ${euroGanz(900)}, Alleinerziehende ${euroGanz(600)} brutto im Monat',
    );
    await beendeApp(tester);
  });

  testWidgets(
      'beendete und künftige Einnahmen zählen weder zum Nettoeinkommen '
      'noch als bezogenes Kindergeld', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await (db.update(db.einnahmen)..where((e) => e.bezeichnung.equals('Kindergeld')))
          .write(EinnahmenCompanion(ende: Value(DateTime.utc(2026, 11, 30))));
      final repo = PostenRepository(db);
      final einnahmen = await repo.beobachte(Postenart.einnahme).first;
      await repo.betragAendern(
        einnahmen.firstWhere((p) => p.bezeichnung == 'Nettogehalt Person 1'),
        betrag: 3400,
        ab: DateTime.utc(2027),
      );
    });
    await _oeffne(tester);

    final kindergeld = _check(tester)['Kindergeld']!;
    expect(
      (kindergeld.typ, kindergeld.status, kindergeld.monat, kindergeld.zusaetzlich),
      (StatusTyp.info, 'beantragen', euro(259), euro(259)),
    );

    // Zählte jede Zeile, stünden hier 10.180,19 € – mit dem Nebenjob und beiden Gehältern.
    await _tippe(tester, _chip('Einkommen'));
    expect(
      _werte(tester, _hilfsrechnungTitel)['Nettoeinkommen der Eltern']!.$1.single,
      euro(6330.19),
    );
    await beendeApp(tester);
  });

  testWidgets('Szenario, Wohnung und Haushalt lassen sich ändern', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Wohngeld');

    // Szenario: allein im Eigenheim mit eigenem Einkommen.
    await _tippe(tester, find.text('Szenario ändern'));
    expect(find.text('Wohngeld-Szenario'), findsOneWidget);
    final ausRenten = zahl(spalte(wohngeld, 'einkommen', 'szenario'));
    expect(find.text('leer: aus den Renten gerechnet (${euro(ausRenten)})'), findsOneWidget);
    expect(tester.widget<TextFormField>(_feld('Haushaltsmitglieder')).controller!.text, '2');
    await tester.enterText(_feld('Haushaltsmitglieder'), '0');
    await tester.enterText(_feld('Monatliches Gesamteinkommen'), '-5');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Ganze Zahl von 1 bis 20'), findsOneWidget);
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(_feld('Haushaltsmitglieder'), '1');
    await tester.enterText(_feld('Monatliches Gesamteinkommen'), '1.200');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Wohngeld-Szenario'), findsNothing);

    final erwartet = Wohngeld.berechne(
      haushaltsmitglieder: 1,
      mietenstufe: 'III',
      wohnform: wohnformEigenheim,
      miete: zahl(eingaben['belastung']),
      einkommen: 1200,
      parameter: parameter,
    );
    expect(erwartet.betrag, greaterThan(0));
    var tabelle = _werte(tester, _wohngeldTitel);
    expect(tabelle['Haushaltsmitglieder']!.$1, ['3', '1']);
    expect(
      tabelle['Monatliches Gesamteinkommen (Y)']!.$1,
      [euro(zahl(spalte(wohngeld, 'einkommen', 'aktuell'))), euro(1200)],
    );
    expect(tabelle['Monatliches Gesamteinkommen (Y)']!.$2, 'Szenario: eigene Annahme');
    expect(tabelle['Wohngeld pro Monat']!.$1, [euro(0), euro(erwartet.betrag)]);
    expect(tabelle['Status']!.$1, ['Einkommen zu hoch', 'Anspruch wahrscheinlich']);
    // Das Szenario ändert nichts an der Prüfung für heute.
    expect(_kennzahlen(tester)[0].$2, euro(zusaetzlich));

    // Ein leeres Feld rechnet wieder aus den Renten.
    await _tippe(tester, find.text('Szenario ändern'));
    expect(
      tester.widget<TextFormField>(_feld('Monatliches Gesamteinkommen')).controller!.text,
      '1.200,00',
    );
    await tester.enterText(_feld('Monatliches Gesamteinkommen'), '');
    await _tippe(tester, find.text('Speichern'));
    expect(
      _werte(tester, _wohngeldTitel)['Monatliches Gesamteinkommen (Y)']!.$1[1],
      euro(ausRenten),
    );

    // Wohnung: Im Eigenheim zählt die Belastung statt der Miete.
    await _tippe(tester, find.text('Wohnung ändern'));
    expect(find.text('Wohnung'), findsNWidgets(2));
    expect(tester.widget<TextFormField>(_feld('Wohnfläche')).controller!.text, '120,00');
    await _tippe(tester, _auswahl<String>('Wohnsituation'));
    await _tippe(tester, find.text('Eigenheim').last);
    await _tippe(tester, _auswahl<String>('Mietenstufe des Wohnorts'));
    await _tippe(tester, find.text('IV').last);
    await _tippe(tester, find.text('Speichern'));

    tabelle = _werte(tester, _wohngeldTitel);
    expect(tabelle['Mietenstufe']!.$1, ['IV', 'IV']);
    expect(tabelle['Wohnsituation']!.$1[0], 'Eigenheim');
    expect(tabelle['Miete bzw. Belastung']!.$1[0], euro(zahl(eingaben['belastung'])));
    expect(_karte(tester, 'Wohnung')[1], ('Wohnsituation', 'Eigenheim'));
    expect(_kennzahlen(tester)[1].$1, 'Lastenzuschuss im Monat');

    // Haushalt: Alleinerziehende bekommen Freibetrag und Entlastungsbetrag.
    await _tippe(tester, find.text('Haushalt ändern'));
    expect(
      find.text(
        'Wer im Haushalt lebt und was beim Wohngeld vom Einkommen abgeht. Die Zahl der Kinder '
        'kommt aus der Steuer.',
      ),
      findsOneWidget,
    );
    expect(_feld('Sonstige Einkünfte Markus im Jahr'), findsOneWidget);
    expect(_feld('Sonstige Einkünfte Petra im Jahr'), findsOneWidget);
    await tester.enterText(_feld('Erwachsene im Haushalt'), '1');
    await _tippe(tester, _auswahl<bool>('Alleinerziehend'));
    await _tippe(tester, find.text('Ja').last);
    await tester.enterText(_feld('Gezahlter Unterhalt im Jahr'), '1.200');
    await _tippe(tester, find.text('Speichern'));
    expect(_karte(tester, 'Haushalt').sublist(0, 6), [
      ('Erwachsene im Haushalt', '1'),
      ('Kinder mit Kindergeld', '1 · aus der Steuer'),
      ('Haushaltsmitglieder', '2'),
      ('Alleinerziehend', 'Ja'),
      ('Schwerbehinderte Haushaltsmitglieder', '0'),
      ('Gezahlter Unterhalt im Jahr', euro(1200)),
    ]);

    await _tippe(tester, _chip('Einkommen'));
    // Freibetrag für Alleinerziehende (1.320 €) und der Unterhalt.
    expect(_einkommen(tester)['– Freibeträge und gezahlter Unterhalt']!.$3, euro(-2520));

    await _tippe(tester, _chip('Check'));
    final liste = _check(tester);
    expect(
      liste['Entlastungsbetrag Alleinerziehende'],
      (
        voraussetzung: 'Freibetrag, kein Zuschuss – mindert das zu versteuernde Einkommen',
        typ: StatusTyp.positiv,
        status: 'in Steuerklasse II / Erklärung',
        monat: '–',
        jahr: euro(4260),
        zusaetzlich: '–',
      ),
    );
    final heizung = liste['Heizungstausch (KfW, BAFA)']!;
    expect(
      (heizung.typ, heizung.status),
      (StatusTyp.info, 'prüfen – vor Auftragsvergabe beantragen'),
    );
    expect(
      liste['Wohngeld / Lastenzuschuss']!.voraussetzung,
      'Lastenzuschuss für selbst genutztes Eigentum – Wohngeldstelle der Gemeinde',
    );

    // Jeder Dialog hat nur seine Spalten überschrieben.
    final z = (await tester.runAsync(() => db.select(db.zuschussangaben).getSingle()))!;
    expect(
      (z.mietenstufe, z.wohnform, z.bruttokaltmiete, z.wohnflaeche),
      ('IV', 'Eigenheim', 950, 120),
    );
    expect((z.erwachsene, z.alleinerziehend, z.unterhalt), (1, true, 1200));
    expect(
      (z.szenarioMitglieder, z.szenarioWohnform, z.szenarioEinkommen),
      (1, 'Eigenheim', null),
    );
    await beendeApp(tester);
  });

  testWidgets('ohne Angaben sagt die Prüfung nichts aus; mit Lohn und Miete ergibt sich Wohngeld',
      (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester);

    expect(_hinweis(tester).typ, StatusTyp.warnung);
    expect(
      _hinweis(tester).text,
      'Noch kein Einkommen erfasst – Lohn und Renten im Modul Steuer eintragen.',
    );
    expect(_kennzahlen(tester).sublist(1), [
      ('Wohngeld im Monat', euro(0), 'Wohnkosten fehlen'),
      ('Gesamteinkommen nach WoGG', euro(0), 'pro Monat, Haushalt'),
      ('Kinderzuschlag im Monat', euro(0), 'kein Kind mit Kindergeld'),
    ]);
    var liste = _check(tester);
    final ohneWohnkosten = liste['Wohngeld / Lastenzuschuss']!;
    expect((ohneWohnkosten.typ, ohneWohnkosten.status), (null, 'Wohnkosten fehlen'));
    expect((liste['Kindergeld']!.status, liste['Kindergeld']!.monat), ('entfällt', '–'));

    // Lohn einer Person wie aus der Lohnsteuerbescheinigung.
    await tester.runAsync(
      () => db.into(db.steuerangaben).insert(
            SteuerangabenCompanion.insert(
              steuerjahr: 2026,
              person: 'Person 1',
              bruttolohn: const Value(24000),
              lohnsteuer: const Value(1000),
              rvArbeitnehmer: const Value(2232),
            ),
          ),
    );
    await tester.pumpAndSettle();
    expect(_hinweis(tester).typ, StatusTyp.info);
    expect(
      _hinweis(tester).text,
      'Für das Wohngeld fehlen die Wohnkosten – im Bereich Wohngeld unter „Wohnung ändern“ '
      'eintragen.',
    );

    await _tippe(tester, _chip('Wohngeld'));
    await _tippe(tester, find.text('Wohnung ändern'));
    await tester.enterText(_feld('Bruttokaltmiete im Monat'), '600');
    await _tippe(tester, find.text('Speichern'));

    // Lohn abzüglich Pauschbetrag, 30 % Pauschalabzug, ein Zwölftel.
    final y = (24000 - 1230) * 0.7 / 12;
    final erwartet = Wohngeld.berechne(
      haushaltsmitglieder: 2,
      mietenstufe: 'I',
      wohnform: wohnformMiete,
      miete: 600,
      einkommen: y,
      parameter: parameter,
    );
    expect(erwartet.status, Wohngeldstatus.anspruch);
    expect(
      _kennzahlen(tester)[1],
      ('Wohngeld im Monat', euro(erwartet.betrag), 'Anspruch wahrscheinlich'),
    );
    expect(_kennzahlen(tester)[2].$2, euro(y));
    expect(_hinweis(tester).typ, StatusTyp.positiv);
    expect(_hinweis(tester).text, startsWith('Zusätzlich möglich: Wohngeld / Lastenzuschuss, '));

    await _tippe(tester, _chip('Check'));
    liste = _check(tester);
    final zeile = liste['Wohngeld / Lastenzuschuss']!;
    expect(
      (zeile.typ, zeile.status, zeile.monat, zeile.jahr, zeile.zusaetzlich),
      (
        StatusTyp.positiv,
        'Anspruch wahrscheinlich',
        euro(erwartet.betrag),
        euro(erwartet.betrag * 12),
        euro(erwartet.betrag),
      ),
    );
    final sozialtarife = liste['Sozialtarife']!;
    expect((sozialtarife.typ, sozialtarife.status), (StatusTyp.info, 'vor Ort prüfen'));

    final z = (await tester.runAsync(() => db.select(db.zuschussangaben).getSingle()))!;
    expect((z.bruttokaltmiete, z.mietenstufe, z.erwachsene, z.wohnform), (600, 'I', 2, 'Miete'));
    await beendeApp(tester);
  });

  testWidgets('ein fehlender Parameter wird gemeldet statt falsch gerechnet', (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) => (db.delete(db.parameterwerte)
            ..where((p) => p.schluessel.equals('P_WoGBewirt')))
          .go(),
    );
    await _oeffne(tester);

    expect(find.textContaining('Die Zuschüsse konnten nicht geprüft werden'), findsOneWidget);
    expect(find.textContaining('P_WoGBewirt'), findsOneWidget);
    expect(find.byType(KpiKarte), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('für ein Jahr außerhalb der Wohngeldtabellen erscheint der Hinweis zum Wohngeld',
      (tester) async {
    final jahr = neuestesParameterjahr;
    // Über alle Lieferungen: Eine spätere darf vorläufige Werte bestätigen.
    final vorlaeufig = [
      for (final k in parameterkatalog.keys)
        if (gelieferterWert(k, jahr, parameterlieferungen)?.vorlaeufig ?? false) k,
    ].length;
    await starteApp(
      tester,
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.planjahr, '$jahr'),
    );
    await _oeffne(tester);

    final band = 'Die Wohngeldtabellen der App haben den Stand $wohngeldtabellenStand. Für $jahr '
        'rechnet sie damit weiter – das Wohngeld ist hier nur eine grobe Orientierung. Genau '
        'rechnet der Wohngeldrechner des Bundesbauministeriums.';
    final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
    expect(baender, hasLength(2));
    expect(
      baender.first.zusatz,
      vorlaeufig == 0
          ? 'Parameter Stand $jahr · Wohngeld $wohngeldtabellenStand'
          : 'Parameter Stand $jahr, $vorlaeufig vorläufig · Wohngeld $wohngeldtabellenStand',
    );
    expect((baender.last.typ, baender.last.text, baender.last.zusatz, baender.last.aktion),
        (StatusTyp.info, band, null, null));

    await _tippe(tester, _chip('Wohngeld'));
    expect(find.text(band), findsOneWidget);
    await _tippe(tester, _chip('Einkommen'));
    expect(find.text(band), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ohne Stand für das Jahr warnt die Zusatzzeile, ohne Stand der Wohngeldtabellen',
      (tester) async {
    final jahr = neuestesParameterjahr;
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '$jahr');
        await db.customStatement('DELETE FROM parameterwerte WHERE gueltig_ab_jahr = $jahr '
            "AND schluessel IN ('P_KiG', 'P_RBSingle')");
      },
    );
    await _oeffne(tester);

    expect(tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first.zusatz,
        '2 Parameter ohne Stand $jahr – prüfen');
    await beendeApp(tester);
  });

  testWidgets('im Planjahr 2026 gibt es keinen Hinweis zum Wohngeld', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);
    expect(find.byType(Hinweisband), findsOneWidget);
    await _tippe(tester, _chip('Wohngeld'));
    expect(find.byType(Hinweisband), findsOneWidget);
    await beendeApp(tester);
  });
}
