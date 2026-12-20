import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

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
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Steuer')),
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
      _ => throw StateError('Unerwartete Zelle: $zelle'),
    };

/// Die Zeilen der Steuertabelle mit diesem Titel: Position → Person 1,
/// Person 2, Haushalt und Hinweis.
Map<String, (String, String, String, String)> _steuerzeilen(WidgetTester tester, String titel) {
  final finder = find.widgetWithText(Datentabelle, titel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  return {
    for (var i = 0; i < tabelle.zeilen; i++)
      if (tabelle.zellen(context, i) case [final position, final p1, final p2, final h, final t])
        _text(position): (_text(p1), _text(p2), _text(h), _text(t)),
  };
}

/// Zusammenfassung rechts im Kopf der Tabelle mit diesem Titel.
String _zusammenfassung(WidgetTester tester, String titel) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

/// Die Zeilen der Kennzahlkarten: Bezeichnung → Wert.
Map<String, String> _kennzahlzeilen(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('steuer') as Map<String, dynamic>;
  final zeilen = soll['zeilen'] as Map<String, dynamic>;
  double haushalt(String zeile) => ((zeilen[zeile] as Map)['haushalt'] as num).toDouble();

  /// Die Beträge einer Zeile des Blatts Steuer, wie die Tabelle sie zeigt.
  (String, String, String) betraege(String zeile) {
    String betrag(Object? wert) => wert == null ? '' : euro((wert as num).toDouble());
    final z = zeilen[zeile] as Map<String, dynamic>;
    return (betrag(z['person1']), betrag(z['person2']), betrag(z['haushalt']));
  }

  /// Vergleicht die Beträge einer Tabelle mit den Zeilen des Blatts Steuer.
  void pruefe(WidgetTester tester, String titel, Map<String, String> positionen) {
    final tabelle = _steuerzeilen(tester, titel);
    for (final MapEntry(key: position, value: zeile) in positionen.entries) {
      final ist = tabelle[position];
      expect(ist, isNotNull, reason: '$titel: $position');
      expect((ist!.$1, ist.$2, ist.$3), betraege(zeile), reason: '$titel: $position');
    }
  }

  testWidgets('zeigt die Schätzung der Mappe: Kennzahlen, Abgabepflicht und Steuerberechnung',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(find.text('Steuer 2026'), findsOneWidget);
    expect(_kennzahlen(tester), [
      (
        'Voraussichtliche Erstattung',
        euroMitVorzeichen(haushalt('erstattung')),
        'grobe Schätzung',
      ),
      (
        'Zu versteuerndes Einkommen',
        euro(haushalt('zuVersteuerndesEinkommen')),
        'Durchschnittssteuersatz '
            '${prozent(haushalt('durchschnittssteuersatz'), nachkommastellen: 1)}',
      ),
      (
        'Steuer gesamt',
        euro(haushalt('steuerGesamt')),
        'bereits gezahlt ${euro(haushalt('bereitsGezahlt'))}',
      ),
      ('Belege 2026', '19', '1 Beleg ohne Nachweis'),
    ]);
    // Testfälle 6 und 7 der Spezifikation.
    expect(euroMitVorzeichen(haushalt('erstattung')), startsWith('+4.621,25'));
    expect(euro(haushalt('zuVersteuerndesEinkommen')), startsWith('48.609,20'));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(
      hinweis.text,
      'Pflichtveranlagung: Die Steuererklärung 2026 ist bis zum 31.07.2027 abzugeben.',
    );
    expect(hinweis.zusatz, 'Parameter Stand 2026');

    expect(
      _zusammenfassung(tester, 'Steuerberechnung'),
      'Zusammenveranlagung · 1 Kind mit Kindergeld',
    );
    pruefe(tester, 'Steuerberechnung', {
      'Summe der Einkünfte': 'summeEinkuenfte',
      'Sonderausgaben gesamt': 'sonderausgaben',
      'Abziehbare außergewöhnliche Belastungen': 'abziehbareBelastungen',
      'Zu versteuerndes Einkommen': 'zuVersteuerndesEinkommen',
      'Einkommensteuer lt. Tarif': 'einkommensteuer',
      'Steuerermäßigung § 35a': 'ermaessigung35a',
      'Festzusetzende Einkommensteuer': 'festzusetzendeSteuer',
      'Solidaritätszuschlag': 'solidaritaetszuschlag',
      'Kirchensteuer': 'kirchensteuerFestgesetzt',
      'Steuer gesamt': 'steuerGesamt',
      'Bereits gezahlt (Lohnsteuer, Soli, Kirchensteuer)': 'bereitsGezahlt',
      'Ergebnis Kapitalerträge': 'ergebnisKapital',
    });
    final berechnung = _steuerzeilen(tester, 'Steuerberechnung');
    expect(berechnung, hasLength(15));
    expect(berechnung['Ergebnis Einkommensteuer']!.$3, euroMitVorzeichen(4621.25));
    expect(
      berechnung['Voraussichtliche Erstattung (+) / Nachzahlung (–)'],
      ('', '', euroMitVorzeichen(4621.25), 'grobe Schätzung'),
    );
    expect(
      berechnung['Durchschnittssteuersatz']!.$3,
      prozent(haushalt('durchschnittssteuersatz'), nachkommastellen: 1),
    );
    expect(
      berechnung['Steuerermäßigung § 35a']!.$4,
      '${prozent(0.2)}, max. ${euroGanz(4000)} Haushalt + ${euroGanz(1200)} Handwerker',
    );
    expect(berechnung['Einkommensteuer lt. Tarif']!.$4, 'Splittingtarif bei Zusammenveranlagung');

    expect(_steuerzeilen(tester, 'Persönliche Angaben'), {
      'Status': ('Arbeitnehmer', 'Rentner mit Job', '', 'Einstellungen › Personen'),
      'Regelaltersgrenze im Steuerjahr erreicht': (
        'Nein',
        'Ja',
        '',
        'Voraussetzung für die Aktivrente',
      ),
      'Kirchenmitglied': ('Ja', 'Nein', '', 'Einstellungen › Personen'),
      'Zusammenveranlagung (Ehe/Lebenspartner)': (
        '',
        '',
        'Ja',
        'Splittingtarif, doppelte Pausch- und Freibeträge',
      ),
      'Kinder mit Kindergeld': ('', '', '1', 'Kinderbetreuung, Schulgeld, zumutbare Belastung'),
    });
    // Die Spalten tragen die Namen der Personen.
    final spalten = tester
        .widget<Datentabelle>(find.widgetWithText(Datentabelle, 'Steuerberechnung'))
        .spalten;
    expect([for (final s in spalten) s.titel], ['Position', 'Markus', 'Petra', 'Haushalt', 'Hinweis']);
    expect(find.text('Nicht berücksichtigt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Arbeitslohn, Renten, Kapitalerträge und Abzüge stimmen mit dem Blatt Steuer überein',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Arbeitslohn');

    pruefe(tester, 'Arbeitslohn – Anlage N', {
      'Bruttoarbeitslohn (Zeile 3)': 'bruttolohn',
      'davon steuerfrei: Aktivrente': 'aktivrente',
      'Steuerpflichtiger Arbeitslohn': 'steuerpflichtigerLohn',
      'Einbehaltene Lohnsteuer (Zeile 4)': 'lohnsteuer',
      'Einbehaltener Solidaritätszuschlag (Zeile 5)': 'soli',
      'Einbehaltene Kirchensteuer (Zeile 6/7)': 'kirchensteuer',
      'AN-Anteil Rentenversicherung (Zeile 23)': 'rvArbeitnehmer',
      'AG-Anteil Rentenversicherung (Zeile 22)': 'rvArbeitgeber',
      'AN-Anteil Krankenversicherung (Zeile 25)': 'kv',
      'AN-Anteil Pflegeversicherung (Zeile 26)': 'pv',
      'AN-Anteil Arbeitslosenversicherung (Zeile 27)': 'av',
    });
    expect(
      _steuerzeilen(tester, 'Arbeitslohn – Anlage N')['davon steuerfrei: Aktivrente']!.$4,
      'max. ${euroGanz(24000)} im Jahr ab Regelaltersgrenze',
    );
    pruefe(tester, 'Werbungskosten', {
      'Entfernungspauschale': 'entfernungspauschale',
      'Homeoffice-Pauschale': 'homeofficePauschale',
      'Weitere Werbungskosten (Belege)': 'weitereWerbungskosten',
      'Werbungskosten tatsächlich': 'werbungskostenTatsaechlich',
      'Werbungskosten angesetzt': 'werbungskostenAngesetzt',
      'Gewerkschaftsbeiträge': 'gewerkschaft',
      'Einkünfte aus nichtselbständiger Arbeit': 'einkuenfteLohn',
    });
    final werbungskosten = _steuerzeilen(tester, 'Werbungskosten');
    expect(
      werbungskosten['Entfernung Wohnung – erste Tätigkeitsstätte'],
      ('24 km', '8 km', '', 'einfache Strecke'),
    );
    expect(werbungskosten['Arbeitstage vor Ort'], ('140', '110', '', ''));
    expect(
      werbungskosten['Homeoffice-Tage'],
      ('80', '0', '', 'nicht an denselben Tagen wie Fahrten'),
    );
    expect(
      werbungskosten['Entfernungspauschale']!.$4,
      '${euro(0.38)} je km ab dem ersten Kilometer',
    );
    expect(
      werbungskosten['Homeoffice-Pauschale']!.$4,
      '${euroGanz(6)} je Tag, höchstens ${euroGanz(1260)}',
    );
    expect(
      werbungskosten['Werbungskosten angesetzt']!.$4,
      'mindestens der Pauschbetrag von ${euroGanz(1230)}',
    );

    await _tippe(tester, _chip('Renten & Kapital'));
    pruefe(tester, 'Renten – Anlage R', {
      'Gesetzliche Rente brutto': 'gesetzlicheRente',
      'Rentenfreibetrag angesetzt': 'rentenfreibetrag',
      'Steuerpflichtiger Teil der gesetzlichen Rente': 'steuerpflichtigeRente',
      'Betriebsrente / Riester-Leistungen': 'betriebsrente',
      'Private Rente (Leibrente)': 'privateRente',
      'Steuerpflichtiger Teil der privaten Rente': 'steuerpflichtigePrivateRente',
      'Werbungskosten Renten': 'werbungskostenRente',
      'Einkünfte aus Renten': 'einkuenfteRente',
    });
    final renten = _steuerzeilen(tester, 'Renten – Anlage R');
    // Beide beginnen mit der Regelaltersrente aus ihrem Geburtsdatum.
    expect(
      renten['Rentenbeginn'],
      ('01.09.2039', '01.06.2025', '', 'Regelaltersrente oder abweichender Beginn'),
    );
    expect(renten['Rentenmonate im Steuerjahr'], ('0', '12', '', ''));
    expect(renten['Besteuerungsanteil']!.$1, '');
    expect(renten['Besteuerungsanteil']!.$2, prozent(0.835, nachkommastellen: 1));
    expect(renten['Rentenfreibetrag laut Steuerbescheid']!.$2, '');
    expect(renten['Ertragsanteil private Rente']!.$1, prozent(0.17));
    expect(renten['Ertragsanteil private Rente']!.$2, prozent(0.18));

    pruefe(tester, 'Kapitalerträge – Anlage KAP', {
      'Kapitalerträge im Jahr': 'kapitalertraege',
      'Sparer-Pauschbetrag': 'sparerPauschbetrag',
      'Steuerpflichtige Kapitalerträge': 'steuerpflichtigeKapitalertraege',
      'Abgeltungsteuer fällig (${prozent(0.25)})': 'abgeltungsteuer',
      'Bereits einbehaltene Kapitalertragsteuer': 'einbehalteneKapitalertragsteuer',
      'Ergebnis Kapitalerträge': 'ergebnisKapital',
    });
    final kapital = _steuerzeilen(tester, 'Kapitalerträge – Anlage KAP');
    expect(kapital['Kapitalerträge im Jahr']!.$4, 'aus den Einnahmen „Kapitalerträge“');
    expect(kapital['Sparer-Pauschbetrag']!.$4, '${euroGanz(1000)} je Person');

    await _tippe(tester, _chip('Abzüge'));
    pruefe(tester, 'Sonderausgaben – Anlage Vorsorgeaufwand', {
      'Altersvorsorgebeiträge (RV AN + AG, Rürup)': 'altersvorsorge',
      'davon abziehbar (abzüglich AG-Anteil)': 'altersvorsorgeAbziehbar',
      'Basis-Kranken- und Pflegeversicherung': 'basisKvPv',
      'Sonstige Vorsorge (AV, Haftpflicht, BU, Unfall)': 'sonstigeVorsorge',
      'Kranken-, Pflege- und sonstige Vorsorge abziehbar': 'vorsorgeAbziehbar',
    });
    pruefe(tester, 'Weitere Sonderausgaben', {
      'Gezahlte Kirchensteuer': 'kirchensteuerGezahlt',
      'Spenden und Mitgliedsbeiträge': 'spenden',
      'Kinderbetreuung': 'kinderbetreuung',
      'Schulgeld': 'schulgeld',
      'Übrige Sonderausgaben': 'uebrigeSonderausgaben',
      'Sonderausgaben gesamt': 'sonderausgaben',
    });
    final sonderausgaben = _steuerzeilen(tester, 'Weitere Sonderausgaben');
    expect(
      sonderausgaben['Kinderbetreuung']!.$4,
      '${prozent(0.8)}, höchstens ${euroGanz(4800)} je Kind',
    );
    expect(
      sonderausgaben['Übrige Sonderausgaben']!.$4,
      'mindestens der Pauschbetrag von ${euroGanz(36)}',
    );
    pruefe(tester, 'Außergewöhnliche Belastungen', {
      'Aufwendungen (nach Erstattung)': 'aussergewoehnlicheBelastungen',
      'Zumutbare Belastung': 'zumutbareBelastung',
      'Abziehbare außergewöhnliche Belastungen': 'abziehbareBelastungen',
    });
    await beendeApp(tester);
  });

  testWidgets('Belege: Liste mit den Zeilen der Nebenkostenabrechnung, Summen, Filter und Suche',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Belege');

    expect(
      _zusammenfassung(tester, 'Belege 2026'),
      '19 Belege · absetzbar ${euro(11585)}',
    );
    final tabelle = tester.widget<Datentabelle>(find.widgetWithText(Datentabelle, 'Belege 2026'));
    expect(tabelle.zeilen, 19);
    // Neueste zuerst; am selben Tag der zuletzt erfasste.
    expect(
      tester.getTopLeft(find.text('Kita-Beiträge 2026')).dy,
      lessThan(tester.getTopLeft(find.text('Spende Tierheim')).dy),
    );
    expect(find.text('31.12.2026'), findsNWidgets(3));
    // Die beiden Zeilen aus der Nebenkostenabrechnung, datiert auf ihren Zugang.
    expect(find.text('15.10.2026'), findsNWidgets(2));
    expect(find.text('Nebenkostenabrechnung – haushaltsnahe Dienstleistungen'), findsOneWidget);
    expect(find.text('Nebenkostenabrechnung – Handwerkerleistungen'), findsOneWidget);
    expect(find.text('automatisch aus der Nebenkostenabrechnung'), findsNWidgets(2));
    expect(find.text(euro(765)), findsNWidgets(2));
    // Betrag, Erstattung und der absetzbare Rest.
    expect(find.text(euro(1850)), findsOneWidget);
    expect(find.text('${euro(650)} erstattet'), findsOneWidget);
    expect(find.text(euro(1200)), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Vorhanden'), findsNWidgets(18));
    expect(find.widgetWithText(StatusChip, 'Fehlt'), findsOneWidget);

    // Die Summen neben der Belegtabelle der Mappe (Steuerbelege!O5:Q17).
    final summen = _kennzahlzeilen(tester);
    final belegsummen = (soll['belegsummen'] as List).cast<Map<String, dynamic>>();
    expect(summen, hasLength(belegsummen.length));
    for (final s in belegsummen) {
      final anzahl = s['belege'] as int;
      final bereich = (s['bereich'] as String).replaceFirst('§35a', '§ 35a');
      expect(
        summen['$bereich · ${anzahl == 1 ? '1 Beleg' : '$anzahl Belege'}'],
        euro((s['absetzbar'] as num).toDouble()),
        reason: bereich,
      );
    }
    expect(summen['§ 35a Handwerker · 3 Belege'], euro(2700));
    expect(find.text('Tipps'), findsOneWidget);

    // Ein Beleg aus der Nebenkostenabrechnung wird dort geändert.
    await _tippe(tester, find.text('Nebenkostenabrechnung – Handwerkerleistungen'));
    expect(find.text('Beleg bearbeiten'), findsNothing);
    expect(
      find.text('Dieser Beleg stammt aus der Nebenkostenabrechnung und wird dort geändert.'),
      findsOneWidget,
    );

    await _tippe(tester, _chip('Petra'));
    expect(
      _zusammenfassung(tester, 'Belege 2026'),
      '4 von 19 Belegen · absetzbar ${euro(1386)}',
    );
    expect(find.text('Rentenberatung'), findsOneWidget);
    expect(find.text('Brille'), findsNothing);

    await _tippe(tester, _chip('Ohne Nachweis'));
    expect(_zusammenfassung(tester, 'Belege 2026'), '1 von 19 Belegen · absetzbar ${euro(120)}');
    await _tippe(tester, _chip('Alle'));
    expect(find.text('Rentenberatung'), findsOneWidget);
    expect(find.text('Spende Tierheim'), findsNothing);
    await _tippe(tester, _chip('Ohne Nachweis'));

    await tester.enterText(find.byType(TextField), 'spende');
    await tester.pumpAndSettle();
    expect(_zusammenfassung(tester, 'Belege 2026'), '2 von 19 Belegen · absetzbar ${euro(200)}');
    await tester.enterText(find.byType(TextField), 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Kein Beleg passt zu Filter und Suche.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Beleg lässt sich erfassen, ändern und löschen', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Belege');

    expect(_kennzahlen(tester).last, ('Belege 2026', '0', 'noch keine Belege'));
    expect(find.text('Noch keine Belege für 2026 – mit „Beleg erfassen“ beginnen.'), findsOneWidget);

    await _tippe(tester, find.text('Beleg erfassen'));
    expect(find.text('Beleg erfassen'), findsNWidgets(2));
    // Das Datum ist mit dem Stichtag vorbelegt.
    expect(find.widgetWithText(TextFormField, '03.12.2026'), findsOneWidget);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsNWidgets(2));
    expect(find.text('Betrag angeben, z. B. 42,90'), findsOneWidget);

    await tester.enterText(_feld('Beschreibung'), 'Zahnersatz');
    await _tippe(tester, _auswahl<String>('Steuerkategorie'));
    await _tippe(tester, find.text('Krankheitskosten').last);
    await _tippe(tester, _auswahl<Belegperson>('Person'));
    await _tippe(tester, find.text('Person 2').last);
    await tester.enterText(_feld('Betrag'), '1.850');
    await tester.enterText(_feld('Erstattung'), '-5');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(_feld('Erstattung'), '');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Zahnersatz'), findsOneWidget);
    expect(_zusammenfassung(tester, 'Belege 2026'), '1 Beleg · absetzbar ${euro(1850)}');
    expect(_kennzahlen(tester).last, ('Belege 2026', '1', 'alle mit Nachweis'));
    var beleg = await db.select(db.steuerbelege).getSingle();
    expect(
      (beleg.datum, beleg.steuerkategorie, beleg.person, beleg.betrag, beleg.erstattung),
      (DateTime.utc(2026, 12, 3), 'Krankheitskosten', 'Person 2', 1850, 0),
    );
    expect(_kennzahlzeilen(tester)['Außergew. Belastung · 1 Beleg'], euro(1850));

    await _tippe(tester, find.text('Zahnersatz'));
    expect(find.text('Beleg bearbeiten'), findsOneWidget);
    // Unter der Kategorie stehen Anlage und Bereich der Schätzung.
    expect(find.text('Anlage Außergew. Belastungen · Bereich Außergew. Belastung'), findsOneWidget);
    await tester.enterText(_feld('Erstattung'), '650');
    await tester.enterText(_feld('Notiz'), 'Zusatzversicherung');
    await _tippe(tester, _auswahl<bool>('Beleg vorhanden'));
    await _tippe(tester, find.text('Nein').last);
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('${euro(650)} erstattet'), findsOneWidget);
    expect(find.text('Zusatzversicherung'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Fehlt'), findsOneWidget);
    expect(_zusammenfassung(tester, 'Belege 2026'), '1 Beleg · absetzbar ${euro(1200)}');
    expect(_kennzahlen(tester).last, ('Belege 2026', '1', '1 Beleg ohne Nachweis'));
    beleg = await db.select(db.steuerbelege).getSingle();
    expect((beleg.erstattung, beleg.belegVorhanden, beleg.notiz), (650, false, 'Zusatzversicherung'));

    // Ein Beleg mit Datum im Vorjahr zählt dort und verschwindet aus dieser Liste.
    await _tippe(tester, find.text('Zahnersatz'));
    await tester.enterText(_feld('Datum'), '14.12.2025');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Der Beleg zählt für das Steuerjahr 2025.'), findsOneWidget);
    expect(find.text('Zahnersatz'), findsNothing);
    expect(_kennzahlen(tester).last.$2, '0');

    await _tippe(tester, find.byTooltip('Zurück'));
    expect(find.text('Steuer 2025'), findsOneWidget);
    await _tippe(tester, find.text('Zahnersatz'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Beleg löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Zahnersatz'), findsNothing);
    expect(await db.select(db.steuerbelege).get(), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('Arbeitslohn, Renten und Haushalt lassen sich eintragen', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester);

    // Ohne Lohn und Renten sagt die Schätzung noch nichts aus.
    var hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(
      hinweis.text,
      'Noch keine Angaben für 2026 – Arbeitslohn und Renten in ihren Bereichen eintragen.',
    );
    expect(_kennzahlen(tester).first, (
      'Voraussichtliche Erstattung',
      euro(0),
      'noch ohne Lohn und Renten',
    ));

    await _tippe(tester, _chip('Arbeitslohn'));
    await _tippe(tester, find.text('Person 1 ändern'));
    expect(find.text('Arbeitslohn Person 1 2026'), findsOneWidget);
    await tester.enterText(_feld('Bruttoarbeitslohn (Zeile 3)'), 'viel');
    await tester.enterText(_feld('Arbeitstage vor Ort'), '400');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    expect(find.text('Ganze Zahl von 0 bis 366'), findsOneWidget);

    await tester.enterText(_feld('Bruttoarbeitslohn (Zeile 3)'), '40.000');
    await tester.enterText(_feld('Lohnsteuer (Zeile 4)'), '6.000');
    await tester.enterText(_feld('Entfernung zur Arbeit'), '12,5');
    await tester.enterText(_feld('Arbeitstage vor Ort'), '200');
    await _tippe(tester, find.text('Speichern'));

    final lohn = _steuerzeilen(tester, 'Arbeitslohn – Anlage N');
    expect(
      (lohn['Bruttoarbeitslohn (Zeile 3)']!.$1, lohn['Bruttoarbeitslohn (Zeile 3)']!.$2),
      (euro(40000), euro(0)),
    );
    final wege = _steuerzeilen(tester, 'Werbungskosten');
    expect(wege['Entfernung Wohnung – erste Tätigkeitsstätte']!.$1, '12,5 km');
    // 12,5 km × 200 Tage × 0,38 €; der Pauschbetrag von 1.230 € ist höher.
    expect(wege['Entfernungspauschale']!.$1, euro(950));
    expect(wege['Werbungskosten angesetzt']!.$1, euro(1230));
    final angaben = await db.select(db.steuerangaben).getSingle();
    expect(
      (angaben.steuerjahr, angaben.person, angaben.bruttolohn, angaben.lohnsteuer),
      (2026, steuerPerson1, 40000, 6000),
    );
    expect((angaben.entfernungKm, angaben.arbeitstage, angaben.homeofficeTage), (12.5, 200, 0));
    // Mit Lohn gibt es eine Schätzung – freiwillig, solange nur Lohn fließt.
    hinweis = _hinweis(tester);
    expect(
      hinweis.text,
      'Freiwillige Abgabe: Für die Steuererklärung 2026 ist bis zum 31.12.2030 Zeit.',
    );
    expect(_kennzahlen(tester).first.$3, 'grobe Schätzung');

    // Der Dialog zeigt die gespeicherten Werte wieder an.
    await _tippe(tester, find.text('Person 1 ändern'));
    expect(find.widgetWithText(TextFormField, '40.000,00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '12,5'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    await _tippe(tester, _chip('Renten & Kapital'));
    await _tippe(tester, find.text('Person 2 ändern'));
    expect(find.text('Renten Person 2'), findsOneWidget);
    // Ohne Geburtsdatum gibt es keine Regelaltersrente als Vorgabe.
    expect(find.text('leer = Regelaltersrente (Geburtsdatum fehlt)'), findsOneWidget);
    await tester.enterText(_feld('Rentenbeginn'), '01.07.2026');
    await tester.enterText(_feld('Gesetzliche Rente im Monat'), '1.000');
    await tester.enterText(_feld('Ertragsanteil private Rente'), '120');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Höchstens 100'), findsOneWidget);
    await tester.enterText(_feld('Ertragsanteil private Rente'), '18');
    await _tippe(tester, find.text('Speichern'));

    final renten = _steuerzeilen(tester, 'Renten – Anlage R');
    expect((renten['Rentenbeginn']!.$1, renten['Rentenbeginn']!.$2), ('–', '01.07.2026'));
    expect(renten['Rentenmonate im Steuerjahr']!.$2, '6');
    expect(renten['Gesetzliche Rente brutto']!.$2, euro(6000));
    expect(renten['Ertragsanteil private Rente']!.$2, prozent(0.18));
    final rente = await db.select(db.rentenangaben).getSingle();
    expect(
      (rente.person, rente.rentenbeginn, rente.gesetzlicheRente, rente.rentenfreibetrag),
      (steuerPerson2, DateTime.utc(2026, 7, 1), 1000, null),
    );
    expect(rente.ertragsanteil, closeTo(0.18, 1e-9));
    // Lohn und Renteneinkünfte über 410 € verpflichten zur Abgabe.
    hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(hinweis.text, contains('bis zum 31.07.2027 abzugeben'));

    await _tippe(tester, find.text('Haushalt ändern'));
    expect(find.text('Haushalt 2026'), findsOneWidget);
    expect(find.text('leer = ${euro(0)} aus den Einnahmen'), findsOneWidget);
    await _tippe(tester, _auswahl<bool>('Zusammenveranlagung'));
    await _tippe(tester, find.text('Nein').last);
    await tester.enterText(_feld('Kinder mit Kindergeld'), '2');
    await tester.enterText(_feld('Kapitalerträge im Jahr'), '3.000');
    await tester.enterText(_feld('Kapitalertragsteuer'), '100');
    await _tippe(tester, find.text('Speichern'));

    final kapital = _steuerzeilen(tester, 'Kapitalerträge – Anlage KAP');
    expect(
      kapital['Kapitalerträge im Jahr'],
      ('', '', euro(3000), 'von Hand eingetragen – Einnahmen: ${euro(0)}'),
    );
    // Einzelveranlagung: ein Sparer-Pauschbetrag, 25 % auf den Rest.
    expect(kapital['Sparer-Pauschbetrag']!.$3, euro(1000));
    expect(kapital['Abgeltungsteuer fällig (${prozent(0.25)})']!.$3, euro(500));
    expect(kapital['Ergebnis Kapitalerträge']!.$3, euro(-400));
    expect(await db.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungNein);
    expect(await db.einstellung(Einstellung.anzahlKinder), '2');
    final jahr = await db.select(db.steuerjahre).getSingle();
    expect((jahr.steuerjahr, jahr.kapitalertraege, jahr.kapitalertragsteuer), (2026, 3000, 100));

    await _tippe(tester, _chip('Übersicht'));
    expect(
      _zusammenfassung(tester, 'Steuerberechnung'),
      'Einzelveranlagung · 2 Kinder mit Kindergeld',
    );
    expect(
      _steuerzeilen(tester, 'Steuerberechnung')['Einkommensteuer lt. Tarif']!.$4,
      'Grundtarif je Person',
    );
    await beendeApp(tester);
  });

  testWidgets('die Jahreswahl blättert das Steuerjahr und merkt es sich', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);
    expect(tester.widget<SteuerScreen>(find.byType(SteuerScreen)), isNotNull);

    await _tippe(tester, find.byTooltip('Zurück'));
    expect(find.text('Steuer 2025'), findsOneWidget);
    expect(await db.einstellung(Einstellung.steuerjahr), '2025');
    // Für 2025 gibt es nur die Rente ab Juni; die Parameter gelten erst ab 2026.
    expect(_kennzahlen(tester).last, ('Belege 2025', '0', 'noch keine Belege'));
    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(
      hinweis.text,
      'Freiwillige Abgabe: Für die Steuererklärung 2025 ist bis zum 31.12.2029 Zeit.',
    );
    expect(hinweis.zusatz, 'Parameter Stand 2026 – für 2025 prüfen');
    await _tippe(tester, _chip('Renten & Kapital'));
    expect(_steuerzeilen(tester, 'Renten – Anlage R')['Rentenmonate im Steuerjahr']!.$2, '7');

    await _tippe(tester, find.byTooltip('Weiter'));
    await _tippe(tester, find.byTooltip('Weiter'));
    expect(find.text('Steuer 2027'), findsOneWidget);
    expect(await db.einstellung(Einstellung.steuerjahr), '2027');
    expect(_steuerzeilen(tester, 'Renten – Anlage R')['Rentenmonate im Steuerjahr']!.$2, '12');
    await beendeApp(tester);
  });

  testWidgets('Kapitalerträge zählen mit dem Teil, der im Steuerjahr anfällt', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      // 320 € jährlich ohne Beginn: Der Zahltermin ist unbekannt, es zählen die Monate.
      await (db.update(db.einnahmen)..where((e) => e.bezeichnung.equals('Zinsen & Dividenden')))
          .write(EinnahmenCompanion(ende: Value(DateTime.utc(2026, 9, 30))));
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Festgeld-Zinsen',
            kategorie: 'Kapitalerträge',
            betrag: 600,
            intervall: 'jährlich',
            beginn: Value(DateTime.utc(2026, 12)),
          ));
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Anleihe-Kupon',
            kategorie: 'Kapitalerträge',
            betrag: 150,
            intervall: 'vierteljährlich',
            beginn: Value(DateTime.utc(2026, 11)),
          ));
    });
    await _oeffne(tester, 'Renten & Kapital');

    (String, String, String, String) kapital() =>
        _steuerzeilen(tester, 'Kapitalerträge – Anlage KAP')['Kapitalerträge im Jahr']!;
    const ganzjaehrig = 'aus den Einnahmen „Kapitalerträge“';

    // Die Zinsen ohne Beginn zählen nach Monaten (9 × 26,67 € = 240 €), die
    // Festgeld-Zinsen vom Dezember ganz (600 €), vom Kupon fällt 2026 nur der
    // vom November an (150 €). Ganz nach Monaten wären es 240 + 50 + 100 = 390 €.
    expect(
      kapital(),
      ('', '', euro(990), 'aus den Einnahmen „Kapitalerträge“ – nur der Teil, der 2026 anfällt'),
    );
    await _tippe(tester, find.text('Haushalt ändern'));
    expect(find.text('leer = ${euro(990)} aus den Einnahmen'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // 2027 laufen die Zinsen nicht mehr; Festgeld und Kupon zahlen ein ganzes Jahr.
    await _tippe(tester, find.byTooltip('Weiter'));
    expect(find.text('Steuer 2027'), findsOneWidget);
    expect(kapital(), ('', '', euro(1200), ganzjaehrig));

    await _tippe(tester, find.byTooltip('Zurück'));
    await _tippe(tester, find.byTooltip('Zurück'));
    expect(find.text('Steuer 2025'), findsOneWidget);
    expect(kapital(), ('', '', euro(320), ganzjaehrig));

    // Ein eigener Wert geht vor; der Hinweis nennt weiter den Betrag aus den Einnahmen.
    await _tippe(tester, find.byTooltip('Weiter'));
    await _tippe(tester, find.text('Haushalt ändern'));
    expect(find.text('Haushalt 2026'), findsOneWidget);
    await tester.enterText(_feld('Kapitalerträge im Jahr'), '500');
    await _tippe(tester, find.text('Speichern'));
    expect(kapital(), ('', '', euro(500), 'von Hand eingetragen – Einnahmen: ${euro(990)}'));
    await beendeApp(tester);
  });

  testWidgets('eine Rentenanpassung zählt ab ihrem Monat und lässt sich ändern und löschen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Renten & Kapital');
    String? rechenweg() =>
        _steuerzeilen(tester, 'Renten – Anlage R')['Gesetzliche Rente brutto']?.$4;

    const leer = 'Noch keine Rentenanpassung – es gelten die Monatsrenten ab Rentenbeginn.';
    expect(find.text(leer), findsOneWidget);
    expect(_zusammenfassung(tester, 'Rentenanpassungen'), 'neue Monatsrenten ab einem Monat');
    expect(rechenweg(), 'Monatsrente × Rentenmonate');

    // Petra bekommt seit Juni 2025 Rente; der Dialog schlägt den 1. Juli des Steuerjahres vor.
    await _tippe(tester, find.text('Anpassung Petra'));
    expect(find.text('Rentenanpassung Petra'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '01.07.2026'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '1.240,00'), findsOneWidget);
    expect(find.text('bisher ${euro(1240)}'), findsOneWidget);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Keine Änderung gegenüber bisher'), findsOneWidget);

    await tester.enterText(_feld('Gesetzliche Rente im Monat'), '1286,38');
    await tester.enterText(_feld('Gültig ab'), '01.06.2025');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Erst nach dem Rentenbeginn am 01.06.2025'), findsOneWidget);
    // Ein Tag mitten im Monat zählt als sein Monatserster.
    await tester.enterText(_feld('Gültig ab'), '15.07.2026');
    await _tippe(tester, find.text('Speichern'));

    expect(_steuerzeilen(tester, 'Rentenanpassungen'), {
      'ab 01.07.2026 · Petra': (
        euro(1286.38),
        euro(0),
        euro(0),
        'gesetzliche Rente ${euroMitVorzeichen(46.38)} '
            '(+${prozent(46.38 / 1240, nachkommastellen: 1)})',
      ),
    });
    final gespeichert = await db.select(db.rentenanpassungen).getSingle();
    expect(
      (gespeichert.person, gespeichert.gueltigAb, gespeichert.gesetzlicheRente),
      (steuerPerson2, DateTime.utc(2026, 7, 1), 1286.38),
    );
    // Sechs Monate zu 1.240 € und sechs zu 1.286,38 €; der Freibetrag sind
    // 16,5 % dieser Jahresrente, weil er im Jahr nach Rentenbeginn feststeht.
    var renten = _steuerzeilen(tester, 'Renten – Anlage R');
    expect(renten['Gesetzliche Rente brutto']!.$2, euro(15158.28));
    expect(rechenweg(), '6 × ${euro(1240)} + 6 × ${euro(1286.38)}');
    expect(renten['Rentenfreibetrag angesetzt']!.$2, euro(2501));
    expect(
      renten['Rentenfreibetrag laut Steuerbescheid']!.$4,
      'steht im Jahr nach Rentenbeginn fest, Anpassungen ändern ihn nicht',
    );

    // Verschieben: „bisher“ bleibt der Stand vor der Anpassung.
    await _tippe(tester, find.text('ab 01.07.2026 · Petra'));
    expect(find.widgetWithText(TextFormField, '1.286,38'), findsOneWidget);
    expect(find.text('bisher ${euro(1240)}'), findsOneWidget);
    await tester.enterText(_feld('Gültig ab'), '01.08.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(_steuerzeilen(tester, 'Rentenanpassungen').keys, ['ab 01.08.2026 · Petra']);
    expect(rechenweg(), '7 × ${euro(1240)} + 5 × ${euro(1286.38)}');

    // Je Monat gibt es nur eine Anpassung; der Juli ist wieder frei.
    await _tippe(tester, find.text('Anpassung Petra'));
    expect(find.widgetWithText(TextFormField, '01.07.2026'), findsOneWidget);
    await tester.enterText(_feld('Gesetzliche Rente im Monat'), '1300');
    await tester.enterText(_feld('Gültig ab'), '20.08.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Für 08/2026 gibt es schon eine Anpassung'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Der Renten-Dialog sagt, dass seine Beträge nur bis zur Anpassung gelten.
    await _tippe(tester, find.text('Petra ändern'));
    expect(find.textContaining('Es sind Rentenanpassungen erfasst'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await _tippe(tester, find.text('Markus ändern'));
    expect(find.textContaining('Es sind Rentenanpassungen erfasst'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    // Die Rentenplanung rechnet mit dem Stand am Stichtag.
    await _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Rente')),
    );
    await _tippe(tester, _chip('Rentenhöhe'));
    expect(find.text(euro(1286.38)), findsWidgets);
    expect(find.text(euro(1240)), findsNothing);

    await _oeffne(tester, 'Renten & Kapital');
    await _tippe(tester, find.text('ab 01.08.2026 · Petra'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Rentenanpassung löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text(leer), findsOneWidget);
    expect(await db.select(db.rentenanpassungen).get(), isEmpty);
    renten = _steuerzeilen(tester, 'Renten – Anlage R');
    expect(renten['Gesetzliche Rente brutto']!.$2, euro(14880));
    expect(rechenweg(), 'Monatsrente × Rentenmonate');
    await beendeApp(tester);
  });

  testWidgets('ohne erfasste Renten gibt es nichts anzupassen', (tester) async {
    await starteApp(tester);
    await _oeffne(tester, 'Renten & Kapital');

    await _tippe(tester, find.text('Anpassung Person 1'));
    expect(find.text('Rentenanpassung Person 1'), findsNothing);
    expect(
      find.text('Für Person 1 sind noch keine Renten erfasst – zuerst „Person 1 ändern“ wählen.'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('nach „Betrag ändern ab …“ zählen Kapitalerträge ohne Beginn nicht doppelt',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Tagesgeld-Zinsen',
            kategorie: 'Kapitalerträge',
            betrag: 320,
            intervall: 'jährlich',
          ));
    });
    await _oeffne(tester, 'Renten & Kapital');
    (String, String, String, String) kapital() =>
        _steuerzeilen(tester, 'Kapitalerträge – Anlage KAP')['Kapitalerträge im Jahr']!;

    expect(kapital(), ('', '', euro(320), 'aus den Einnahmen „Kapitalerträge“'));

    await tester.runAsync(() async {
      final repo = PostenRepository(db);
      final zinsen = (await repo.beobachte(Postenart.einnahme).first).single;
      await repo.betragAendern(zinsen, betrag: 400, ab: DateTime.utc(2026, 3));
    });
    await tester.pumpAndSettle();
    // 2/12 × 320 € + 10/12 × 400 € – nicht 320 € + 400 €.
    expect(
      kapital(),
      ('', '', euro(386.67), 'aus den Einnahmen „Kapitalerträge“ – nur der Teil, der 2026 anfällt'),
    );

    await _tippe(tester, find.byTooltip('Weiter'));
    expect(find.text('Steuer 2027'), findsOneWidget);
    expect(kapital(), ('', '', euro(400), 'aus den Einnahmen „Kapitalerträge“'));
    await beendeApp(tester);
  });

  testWidgets('zwei gleichnamige Einnahmen ohne Beginn: Jede zählt für sich, die Summe stimmt',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      final zinsen = await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Zinsen',
            kategorie: 'Kapitalerträge',
            betrag: 320,
            intervall: 'jährlich',
          ));
      await db.into(db.einnahmenstaende).insert(EinnahmenstaendeCompanion.insert(
          einnahmeId: zinsen, gueltigAb: DateTime.utc(2026, 3), betrag: 400));
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Zinsen',
            kategorie: 'Kapitalerträge',
            betrag: 120,
            intervall: 'jährlich',
            ende: Value(DateTime.utc(2026, 2, 28)),
          ));
    });
    await _oeffne(tester, 'Renten & Kapital');

    // Die erste zählt 2/12 × 320 € und am 01.03.2026 400 € (453,33 €), die
    // zweite 2/12 × 120 € – zusammen 473,33 €. Mit einer durchgehenden Kette
    // wären es 386,67 € + 20,00 €.
    expect(
      _steuerzeilen(tester, 'Kapitalerträge – Anlage KAP')['Kapitalerträge im Jahr'],
      ('', '', euro(473.33), 'aus den Einnahmen „Kapitalerträge“ – nur der Teil, der 2026 anfällt'),
    );
    await beendeApp(tester);
  });

  testWidgets('Enter im Datumsfeld speichert den Beleg', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Belege');

    await _tippe(tester, find.text('Beleg erfassen'));
    await tester.enterText(_feld('Beschreibung'), 'Brille');
    await _tippe(tester, _auswahl<String>('Steuerkategorie'));
    await _tippe(tester, find.text('Krankheitskosten').last);
    await tester.enterText(_feld('Betrag'), '320');
    // Zuletzt das Datum, in Kurzform – Enter speichert direkt aus dem Feld.
    await tester.enterText(_feld('Datum'), '5.12.');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Brille'), findsOneWidget);
    final beleg = await db.select(db.steuerbelege).getSingle();
    expect(
      (beleg.beschreibung, beleg.datum, beleg.betrag),
      ('Brille', DateTime.utc(2026, 12, 5), 320),
    );
    await beendeApp(tester);
  });

  testWidgets('Enter mit Strg oder auf „Abbrechen“ speichert nicht', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Belege');

    await _tippe(tester, find.text('Beleg erfassen'));
    await tester.enterText(_feld('Beschreibung'), 'Brille');
    await _tippe(tester, _auswahl<String>('Steuerkategorie'));
    await _tippe(tester, find.text('Krankheitskosten').last);
    await tester.enterText(_feld('Betrag'), '320');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);

    // Auf „Abbrechen“ löst Enter diesen Knopf aus.
    Focus.of(tester.element(find.text('Abbrechen'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(await db.select(db.steuerbelege).get(), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('vorläufige Werte des Steuerjahres stehen in der Zusatzzeile', (tester) async {
    final jahr = neuestesParameterjahr;
    // Eine Lieferung, in der genau zwei Werte vorläufig sind – statt aller
    // Lieferungen für das Jahr, denn eine spätere darf nur einzelne Werte
    // bestätigen. Je Schlüssel gilt der jüngste gelieferte Wert.
    final werte = {
      for (final l in parameterlieferungen)
        for (final w in l.jahre[jahr] ?? const <GelieferterWert>[]) w.schluessel: w,
    }.values;
    final eigene = [
      ...parameterlieferungen.where((l) => !l.jahre.containsKey(jahr)),
      Parameterlieferung(nummer: parameterlieferungen.last.nummer, jahre: {
        jahr: [
          for (final (i, w) in werte.indexed)
            GelieferterWert(w.schluessel, w.wert, w.hinweis, vorlaeufig: i < 2),
        ],
      }),
    ];
    await starteApp(
      tester,
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.steuerjahr, '$jahr'),
      ueberschreiben: [parameterlieferungenProvider.overrideWithValue(eigene)],
    );
    await _oeffne(tester);
    expect(_hinweis(tester).zusatz, 'Parameter Stand $jahr, 2 vorläufig');
    await beendeApp(tester);
  });
}
