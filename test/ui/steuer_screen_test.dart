import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:finanzplanung/app/anbieter.dart' show einstellungenProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart' show buchungstypAusgabe;
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/ausgabe/tabellenausgabe.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Steuerform, summeAufCent;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/erklaerungsschaetzung.dart';
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/belegausgabe.dart';
import 'package:finanzplanung/ui/steuer/erklaerungskarte.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart';
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungskarte.dart';
import 'package:finanzplanung/ui/termine/titelhinweis.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/listenausgabe.dart';
import 'package:finanzplanung/ui/widgets/personentabelle.dart';
import 'package:finanzplanung/ui/widgets/planjahrfehler.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:finanzplanung/ui/widgets/wertetabelle.dart';
import 'package:finanzplanung/ui/widgets/zeitraumwahl.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, Uint8List;
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'steuermodul.dart';
import 'steuerumgebung.dart';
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

/// Das Hauptband; weitere stehen darunter.
Hinweisband _hinweis(WidgetTester tester) =>
    tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first;

Finder _inKarte(String text) =>
    find.descendant(of: find.byType(Erklaerungskarte), matching: find.text(text));

/// Die Kategorie, an der ein Beleg über gezahlte Kirchensteuer zu erkennen ist.
const _kirchensteuerbeleg = 'Kirchensteuer (zusätzlich gezahlt)';

const _hauptband = 'Maßgeblich ist dein Steuerbescheid.';
final _nebeneinkuenfte = 'Abgabe bis 02.08.2027 · Pflichtabgabe: '
    '${Pflichtgrund.nebeneinkuenfte.text}';

String _text(Widget zelle) => switch (zelle) {
      Text(:final data?) => data,
      FittedBox(child: Text(:final data?)) => data,
      Titelhinweis(:final child) => _text(child),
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
  // Manche Tests vergleichen Angaben aus mehreren Datenbanken im Speicher.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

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

  testWidgets('zeigt die Schätzung der Mappe: Kennzahlen, Karte, Hauptband und Steuerberechnung',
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

    // Frist und Grund stehen in der Karte, nicht mehr im Band.
    expect(_inKarte(_nebeneinkuenfte), findsOneWidget);
    expect(_inKarte('Geschätzt: Erstattung ${euro(haushalt('erstattung'))}'), findsOneWidget);
    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(hinweis.text, _hauptband);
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
    expect(
      [for (final s in spalten) s.titel],
      ['Position', 'Markus', 'Petra', 'Haushalt', 'Hinweis'],
    );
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
    expect(
      find.text('Noch keine Belege für 2026 – mit „Beleg erfassen“ beginnen.'),
      findsOneWidget,
    );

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
    expect(
      (beleg.erstattung, beleg.belegVorhanden, beleg.notiz),
      (650, false, 'Zusatzversicherung'),
    );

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
    expect(_inKarte('Noch ohne Angaben'), findsOneWidget);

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
    expect(hinweis.text, _hauptband);
    expect(
      _inKarte('Abgabe bis 31.12.2030 · Kein Pflichtgrund erkannt – Abgabe freiwillig'),
      findsOneWidget,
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
    expect(hinweis.typ, StatusTyp.info);
    expect(hinweis.text, _hauptband);
    expect(_inKarte(_nebeneinkuenfte), findsOneWidget);

    await _tippe(tester, find.text('Haushalt ändern'));
    expect(find.text('Haushalt 2026'), findsOneWidget);
    expect(find.text('leer = ${euro(0)} aus den Einnahmen'), findsOneWidget);
    await _tippe(tester, _auswahl<Steuerform>('Art der Erklärung'));
    await _tippe(
      tester,
      find.text('Verheiratet oder verpartnert – jede Person eine eigene').last,
    );
    await tester.enterText(_feld('Kinder mit Kindergeld'), '2');
    await tester.enterText(_feld('Kapitalerträge im Jahr'), '3.000');
    await tester.enterText(_feld('Kapitalertragsteuer'), '100');
    await _tippe(tester, find.text('Speichern'));

    final kapital = _steuerzeilen(tester, 'Kapitalerträge – Anlage KAP');
    expect(
      kapital['Kapitalerträge im Jahr'],
      (euro(1500), euro(1500), euro(3000), 'je zur Hälfte aus ${euro(3000)}'),
    );
    expect(
      _zusammenfassung(tester, 'Kapitalerträge – Anlage KAP'),
      'je Person · ${euro(3000)} von Hand eingetragen',
    );
    // Zwei Erklärungen: je 1.500 € abzüglich eines eigenen Sparer-Pauschbetrags, 25 % auf den Rest.
    expect(
      kapital['Sparer-Pauschbetrag'],
      (euro(1000), euro(1000), euro(2000), '${euroGanz(1000)} je Person, nicht übertragbar'),
    );
    expect(
      kapital['Abgeltungsteuer fällig (${prozent(0.25)})'],
      (euro(125), euro(125), euro(250), 'ohne Soli und Kirchensteuer'),
    );
    expect(
      kapital['Ergebnis Kapitalerträge'],
      (euro(-75), euro(-75), euro(-150), 'einbehalten abzüglich Abgeltungsteuer'),
    );
    expect(await db.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungNein);
    expect(await db.einstellung(Einstellung.haushaltsform), Steuerform.einzeln.text);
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
    expect(hinweis.text, _hauptband);
    // Vor dem ersten Jahr mit Terminen gibt es keine Frist; die Mappe kennt das Ergebnis schon.
    expect(_inKarte('Kein Bescheid eingetragen'), findsOneWidget);
    expect(
      _inKarte('Im Jahresabschluss 2025 steht schon das endgültige Ergebnis. Den Bescheid kannst '
          'du nachtragen.'),
      findsOneWidget,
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

  // ---- Zwei Erklärungen und eine Person ----

  /// Lohn, Abzüge, eine teure Krankheit und Kapitalerträge für zwei.
  Future<void> beide(Steuerumgebung u, {Steuerform form = Steuerform.unverheiratet}) async {
    await u.einstellungForm(form);
    await u.lohn(2026, p1, brutto: 58432.37, steuer: 9876.54);
    await u.lohn(2026, p2, brutto: 31211.13, steuer: 2345.67);
    await u.beleg(tag(2026, 4, 1), 1200.55);
    await u.beleg(tag(2026, 5, 1), 9000, kategorie: 'Krankheitskosten');
    await u.beleg(
      tag(2026, 6, 1),
      333.33,
      wer: p1,
      kategorie: 'Handwerkerleistungen (Arbeitskosten)',
    );
    await u.steuerperson(
      2026,
      p1,
      const SteuerpersonenCompanion(
        kapitalertraege: Value(2500.55),
        kapitalertragsteuer: Value(100.11),
      ),
    );
    await u.steuerperson(
      2026,
      p2,
      const SteuerpersonenCompanion(kapitalertraege: Value(1500), kapitalertragsteuer: Value(0)),
    );
  }

  Steueruebersicht uebersicht(Steuermodul m) =>
      m.u.container.read(steueruebersichtProvider).requireValue;

  /// Was in jeder Zeile der Steuerberechnung aus der Rechnung stehen muss – je
  /// Erklärung, unabhängig vom Aufbau der Tabelle.
  final rechnung = <String, (double Function(Erklaerungsschaetzung), String Function(double))>{
    'Summe der Einkünfte': ((e) => e.summe((p) => p.summeEinkuenfte), euro),
    'Sonderausgaben gesamt': ((e) => e.summe((p) => p.sonderausgaben), euro),
    'Abziehbare außergewöhnliche Belastungen': ((e) => e.abziehbareBelastungen, euro),
    'Zu versteuerndes Einkommen': ((e) => e.zuVersteuerndesEinkommen, euro),
    'Einkommensteuer lt. Tarif': ((e) => e.einkommensteuerTarif.toDouble(), euro),
    'Steuerermäßigung § 35a': ((e) => e.ermaessigung35a, euro),
    'Festzusetzende Einkommensteuer': ((e) => e.festzusetzendeSteuer, euro),
    'Solidaritätszuschlag': ((e) => e.solidaritaetszuschlag, euro),
    'Kirchensteuer': ((e) => e.kirchensteuer, euro),
    'Steuer gesamt': ((e) => e.steuerGesamt, euro),
    'Bereits gezahlt (Lohnsteuer, Soli, Kirchensteuer)': ((e) => e.bereitsGezahlt, euro),
    'Ergebnis Einkommensteuer': ((e) => e.ergebnisEinkommensteuer, euroMitVorzeichen),
    'Ergebnis Kapitalerträge': ((e) => e.ergebnisKapital, euroMitVorzeichen),
    'Voraussichtliche Erstattung (+) / Nachzahlung (–)': ((e) => e.erstattung, euroMitVorzeichen),
  };

  testWidgets('zwei Erklärungen: jede Zelle der Steuerberechnung stimmt mit der Rechnung',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await beide(u);
        // Kirchensteuer bei beiden, Solidaritätszuschlag nur bei Petra.
        await u.person(p1, const PersonenCompanion(kirchensteuer: Value(true)));
        await u.person(p2, const PersonenCompanion(kirchensteuer: Value(true)));
        await u.lohn(2026, p2, brutto: 131211.13, steuer: 32345.67);
      },
    );
    final s = uebersicht(m).schaetzung;
    final e1 = s.erklaerungVon(p1)!;
    final e2 = s.erklaerungVon(p2)!;
    final (kopf, zeilen) = m.tabelle('Steuerberechnung');
    expect(kopf, ['Position', 'Markus', 'Petra', 'Summe', 'Hinweis']);
    expect(zeilen.keys, [...rechnung.keys, 'Durchschnittssteuersatz']);
    for (final MapEntry(key: position, value: (wert, text)) in rechnung.entries) {
      expect(
        zeilen[position]!.take(3),
        [text(wert(e1)), text(wert(e2)), text(summeAufCent([wert(e1), wert(e2)]))],
        reason: position,
      );
    }
    expect({
      for (final position in [
        'Einkommensteuer lt. Tarif',
        'Steuerermäßigung § 35a',
        'Solidaritätszuschlag',
        'Kirchensteuer',
      ])
        position: zeilen[position]!.last,
    }, {
      'Einkommensteuer lt. Tarif': 'Grundtarif je Person',
      'Steuerermäßigung § 35a': '${prozent(0.2)}, je Person max. ${euroGanz(2000)} Haushalt '
          '+ ${euroGanz(600)} Handwerker',
      'Solidaritätszuschlag': 'Freigrenze je Person, darüber Milderungszone',
      'Kirchensteuer': 'je Person, nur für Mitglieder',
    });
    // Die Fälle greifen wirklich: Nichts davon ist zufällig überall 0.
    expect(e1.solidaritaetszuschlag, 0);
    expect(e2.solidaritaetszuschlag, greaterThan(0));
    for (final position in [
      'Abziehbare außergewöhnliche Belastungen',
      'Steuerermäßigung § 35a',
      'Kirchensteuer',
      'Ergebnis Kapitalerträge',
    ]) {
      expect(rechnung[position]!.$1(e1), isNot(0), reason: position);
    }
    String satz(double wert) => prozent(wert, nachkommastellen: 1);
    // Ohne Soli und Kirchensteuer; der Satz über beide ist das Verhältnis der
    // Summen.
    expect(zeilen['Durchschnittssteuersatz'], [
      satz(e1.festzusetzendeSteuer / e1.zuVersteuerndesEinkommen),
      satz(e2.festzusetzendeSteuer / e2.zuVersteuerndesEinkommen),
      satz((e1.festzusetzendeSteuer + e2.festzusetzendeSteuer) /
          (e1.zuVersteuerndesEinkommen + e2.zuVersteuerndesEinkommen)),
      'Steuer / zu versteuerndes Einkommen, je Person und zusammen',
    ]);
    // Kennzahlen, Tabelle und Karte nennen dieselbe Summe.
    expect(m.kennzahl(0).wert, zeilen.values.elementAt(13)[2]);
    expect(m.kennzahl(0).zusatz, 'Summe beider Erklärungen');
    expect(m.kennzahl(1).wert, zeilen['Zu versteuerndes Einkommen']![2]);
    expect(m.kennzahl(2).wert, zeilen['Steuer gesamt']![2]);
    expect(m.zusammenfassung('Steuerberechnung'),
        'Zwei Erklärungen, nicht verheiratet · kein Kind mit Kindergeld');
  });

  for (final (form, hinweis) in [
    (
      Steuerform.unverheiratet,
      '${prozent(0.2)}, je Person max. ${euroGanz(2000)} Haushalt + ${prozent(0.15)}, max. '
          '${euroGanz(450)} Handwerker',
    ),
    (
      Steuerform.zusammen,
      '${prozent(0.2)}, max. ${euroGanz(4000)} Haushalt + ${prozent(0.15)}, max. '
          '${euroGanz(900)} Handwerker',
    ),
  ]) {
    testWidgets('gelten bei § 35a zwei Sätze, nennt der Hinweis beide: ${form.text}',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 12, 3),
        jahr: 2027,
        fenster: kleinesFenster,
        dazu: [
          // Nur der Satz und der Höchstbetrag für Handwerker weichen ab, was
          // auch immer für das Jahr geliefert ist.
          parameterlieferungenProvider.overrideWithValue([
            ...parameterlieferungen,
            Parameterlieferung(nummer: parameterlieferungen.last.nummer + 1, jahre: const {
              2027: [
                GelieferterWert('P_HHQuote', 0.2, ''),
                GelieferterWert('P_HHMax', 4000, ''),
                GelieferterWert('P_HWQuote', 0.15, ''),
                GelieferterWert('P_HWMax', 900, ''),
              ],
            }),
          ]),
        ],
        daten: (u) async {
          await u.einstellungForm(form);
          await u.lohn(2027, p1);
          await u.lohn(2027, p2, brutto: 30000, steuer: 3000);
          await u.beleg(tag(2027, 4, 1), 1000, wer: p1);
        },
      );
      final zeile = m.tabelle('Steuerberechnung').$2['Steuerermäßigung § 35a']!;
      expect(zeile.last, hinweis);
      expect(zeile[2], euro(150));
      expect(m.gekuerzt(find.byType(SteuerScreen)), isNot(contains(hinweis)));
    });
  }

  testWidgets('zwei Erklärungen: die übrigen Tabellen je Person mit Summe', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) => beide(u, form: Steuerform.einzeln),
    );
    final s = uebersicht(m).schaetzung;
    final e1 = s.erklaerungVon(p1)!;
    final e2 = s.erklaerungVon(p2)!;
    List<String> drei(double Function(Erklaerungsschaetzung) wert) =>
        [euro(wert(e1)), euro(wert(e2)), euro(summeAufCent([wert(e1), wert(e2)]))];

    final angaben = m.tabelle('Persönliche Angaben').$2;
    expect(angaben['Erklärungen'], [
      '',
      '',
      'Zwei',
      'verheiratet oder verpartnert, jede Person für sich',
    ]);
    expect(angaben.keys, isNot(contains('Zusammenveranlagung (Ehe/Lebenspartner)')));

    await m.bereich('Abzüge');
    final (kopf, belastungen) = m.tabelle('Außergewöhnliche Belastungen');
    expect(kopf[3], 'Summe');
    expect(
      belastungen['Aufwendungen (nach Erstattung)']!.take(3),
      drei((e) => e.summe((p) => p.aussergewoehnlicheBelastungen)),
    );
    expect(belastungen['Zumutbare Belastung'], [
      ...drei((e) => e.zumutbareBelastung),
      'je Person, nach eigenen Einkünften und Kindern',
    ]);
    expect(
      belastungen['Abziehbare außergewöhnliche Belastungen']!.take(3),
      drei((e) => e.abziehbareBelastungen),
    );

    await m.bereich('Renten & Kapital');
    final kapital = m.tabelle('Kapitalerträge – Anlage KAP').$2;
    expect(kapital['Kapitalerträge im Jahr'], [
      ...drei((e) => e.kapitalertraege),
      'eigene Beträge je Person',
    ]);
    expect(m.zusammenfassung('Kapitalerträge – Anlage KAP'), 'je Person');
  });

  testWidgets('zwei Erklärungen: auch bei halben Cent ergeben die Spalten die Summe',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.db.setzeEinstellung(Einstellung.anzahlKinder, '1');
        await u.lohn(2026, p1);
        await u.lohn(2026, p2);
        // 30 % davon sind 30,015 €.
        await u.beleg(tag(2026, 4, 1), 100.05, wer: p1, kategorie: 'Schulgeld');
      },
    );
    await m.bereich('Abzüge');
    expect(
      m.tabelle('Weitere Sonderausgaben').$2['Schulgeld']!.take(3),
      [euro(30.02), euro(0), euro(30.02)],
    );
  });

  testWidgets('Kapitalerträge je Person nennen, woher sie stammen', (tester) async {
    const titel = 'Kapitalerträge – Anlage KAP';
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
        await u.lohn(2026, p2);
        await u.db.into(u.db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Zinsen',
              kategorie: kategorieKapitalertraege,
              betrag: 100,
              intervall: 'monatlich',
            ));
      },
    );
    await m.bereich('Renten & Kapital');
    List<String> ertraege() => m.tabelle(titel).$2['Kapitalerträge im Jahr']!;
    Future<void> schreibe(Future<void> Function() schritt) async {
      await m.lies(schritt);
      await tester.pumpAndSettle();
    }

    expect(ertraege(), [
      euro(600),
      euro(600),
      euro(1200),
      'je zur Hälfte aus ${euro(1200)}',
    ]);
    expect(m.zusammenfassung(titel), 'je Person · ${euro(1200)} aus den Einnahmen');
    expect(
      m.tabelle(titel).$2['Sparer-Pauschbetrag']!.last,
      '${euroGanz(1000)} je Person, nicht übertragbar',
    );

    await schreibe(() => m.db
        .update(m.db.einnahmen)
        .write(EinnahmenCompanion(beginn: Value(tag(2026, 7, 1)))));
    expect(
      m.zusammenfassung(titel),
      'je Person · ${euro(600)} aus den Einnahmen, nur der Teil für 2026',
    );

    await schreibe(() => m.db.into(m.db.steuerjahre).insert(SteuerjahreCompanion.insert(
          steuerjahr: const Value(2026),
          kapitalertraege: const Value(3000),
        )));
    expect(m.zusammenfassung(titel), 'je Person · ${euro(3000)} von Hand eingetragen');

    // Der Rest gehört der anderen Person.
    await schreibe(() => m.u.steuerperson(
          2026,
          p2,
          const SteuerpersonenCompanion(kapitalertraege: Value(2500)),
        ));
    expect(ertraege(), [
      euro(500),
      euro(2500),
      euro(3000),
      'Markus: Rest, Petra: eigener Betrag',
    ]);
    await schreibe(() => m.db.delete(m.db.steuerpersonen).go());
    await schreibe(() => m.u.steuerperson(
          2026,
          p1,
          const SteuerpersonenCompanion(kapitalertraege: Value(2500)),
        ));
    expect(ertraege(), [
      euro(2500),
      euro(500),
      euro(3000),
      'Markus: eigener Betrag, Petra: Rest',
    ]);
  });

  testWidgets('eine Person: der Rechenweg der Rente gilt nur ihr', (tester) async {
    final m = Steuermodul(tester);
    Future<void> rente(Belegperson wer, double vorher) =>
        m.db.into(m.db.rentenangaben).insert(RentenangabenCompanion.insert(
              person: wer.bezeichnung,
              rentenbeginn: Value(tag(2020, 1, 1)),
              gesetzlicheRente: Value(vorher),
            ));
    Future<void> anpassung(Belegperson wer, double nachher) =>
        m.db.into(m.db.rentenanpassungen).insert(RentenanpassungenCompanion.insert(
              person: wer.bezeichnung,
              gueltigAb: tag(2026, 7, 1),
              gesetzlicheRente: Value(nachher),
            ));

    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1);
        await rente(p2, 777);
        await anpassung(p2, 888);
      },
    );
    await m.bereich('Renten & Kapital');
    String hinweis() => m.tabelle('Renten – Anlage R').$2['Gesetzliche Rente brutto']!.last;
    expect(hinweis(), 'Monatsrente × Rentenmonate');
    // Einzeln, damit die offenen Abfragen dazwischen an die Reihe kommen.
    for (final schritt in [() => rente(p1, 1000), () => anpassung(p1, 1100)]) {
      await m.lies(schritt);
      await tester.pumpAndSettle();
    }
    const weg = '6 × 1.000,00\u00a0€ + 6 × 1.100,00\u00a0€';
    expect(hinweis(), weg);
    await m.lies(() => m.u.einstellungForm(Steuerform.unverheiratet));
    await tester.pumpAndSettle();
    expect(hinweis(), 'Markus: $weg · Petra: 6 × 777,00\u00a0€ + 6 × 888,00\u00a0€');
  });

  testWidgets('eine nicht zählende Erklärung steht überall mit 0 da', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
        await u.beleg(tag(2026, 5, 1), 9000, kategorie: 'Krankheitskosten');
      },
    );
    final e1 = uebersicht(m).schaetzung.erklaerungVon(p1)!;
    final zeilen = m.tabelle('Steuerberechnung').$2;
    for (final MapEntry(key: position, value: (wert, text)) in rechnung.entries) {
      expect(
        zeilen[position]!.take(3),
        [text(wert(e1)), text(0), text(wert(e1))],
        reason: position,
      );
    }
    expect(m.zusammenfassung('Steuerberechnung'), endsWith(' · Petra zählt nicht mit'));
    // Sie nennt keine Beträge, also auch nicht, wer mitzählt.
    expect(m.zusammenfassung('Persönliche Angaben'), isNot(contains('zählt nicht mit')));

    await m.bereich('Abzüge');
    for (final (tabelle, position) in [
      ('Weitere Sonderausgaben', 'Sonderausgaben gesamt'),
      ('Außergewöhnliche Belastungen', 'Abziehbare außergewöhnliche Belastungen'),
    ]) {
      final zeile = m.tabelle(tabelle).$2[position]!;
      expect(zeile.take(3), zeilen[position]!.take(3), reason: position);
      expect(zeile[1], euro(0));
      expect(m.zusammenfassung(tabelle), endsWith(' · Petra zählt nicht mit'));
    }
  });

  testWidgets('bei gemeinsamer Erklärung bleiben Spalten, Zeilen und Hinweise', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) => beide(u, form: Steuerform.zusammen),
    );
    final s = uebersicht(m).schaetzung;
    final (kopf, zeilen) = m.tabelle('Steuerberechnung');
    expect(kopf, ['Position', 'Markus', 'Petra', 'Haushalt', 'Hinweis']);
    expect(zeilen['Zu versteuerndes Einkommen'], [
      euro(s.zuVersteuerndesEinkommenVon(s.person1)),
      euro(s.zuVersteuerndesEinkommenVon(s.person2)),
      euro(s.zuVersteuerndesEinkommen),
      'Personenspalten nur bei Einzelveranlagung',
    ]);
    expect(zeilen['Steuer gesamt'], ['', '', euro(s.steuerGesamt), '']);
    expect(m.kennzahl(0).zusatz, 'grobe Schätzung');
  });

  testWidgets('eine Person: Person 2 fehlt in Tabellen, Knöpfen, Anpassung und Filter',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1);
      },
    );
    final (kopf, zeilen) = m.tabelle('Steuerberechnung');
    expect(kopf, ['Position', 'Markus', 'Haushalt', 'Hinweis']);
    expect(zeilen['Steuer gesamt']!.first, zeilen['Steuer gesamt']![1]);
    expect(
      m.zusammenfassung('Steuerberechnung'),
      'Eine Person · kein Kind mit Kindergeld',
    );
    expect(zeilen['Einkommensteuer lt. Tarif']!.last, 'Grundtarif');
    expect(zeilen['Kirchensteuer']!.last, 'nur für Mitglieder');
    expect(
      m.tabelle('Persönliche Angaben').$2['Erklärungen'],
      ['', 'Eine', 'nur eine Person'],
    );
    expect(find.text('Petra'), findsNothing);
    await m.bereich('Arbeitslohn');
    expect(find.text('Markus ändern'), findsOneWidget);
    expect(find.text('Petra ändern'), findsNothing);
    await m.bereich('Renten & Kapital');
    expect(find.textContaining('Petra'), findsNothing);
    expect(
      m.tabelle('Kapitalerträge – Anlage KAP').$2['Sparer-Pauschbetrag']!.last,
      euroGanz(1000),
    );
    await m.bereich('Belege');
    expect(m.chip('Markus'), findsOneWidget);
    expect(m.chip('Petra'), findsNothing);
    expect(find.textContaining('je zur Hälfte'), findsNothing);
  });

  testWidgets('eine Person: Belege von Person 2 bleiben zu finden', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1);
        await u.beleg(tag(2026, 4, 1), 100, wer: p2);
        await u.beleg(tag(2026, 4, 2), 200, wer: p1);
      },
    );
    expect(
      m.baender(),
      contains((
        StatusTyp.info,
        'Für Petra gibt es Angaben, die bei einer Person nicht zählen.',
        'Haushalt ändern',
      )),
    );
    await m.bereich('Belege');
    await m.tippe(m.chip('Petra'));
    expect(find.textContaining('1 von 2 Belegen'), findsOneWidget);

    // Verschwindet ihr letzter Beleg, zeigt die Liste wieder alle.
    await m.lies(() => (m.db.delete(m.db.steuerbelege)..where((b) => b.betrag.equals(100))).go());
    await tester.pumpAndSettle();
    expect(m.chip('Petra'), findsNothing);
    expect(tester.widget<AuswahlChip>(m.chip('Alle')).ausgewaehlt, isTrue);
    expect(find.textContaining('1 Beleg · absetzbar'), findsOneWidget);
  });

  testWidgets('angenommen: eine Person mit allen Spalten und Knöpfen', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(stichtag: tag(2026, 12, 3), daten: (u) async {
      await u.lohn(2026, p1);
      // Ohne Namen gibt es noch keine zweite Person.
      await u.person(p2, const PersonenCompanion(name: Value('Person 2')));
    });
    final (kopf, zeilen) = m.tabelle('Steuerberechnung');
    expect(kopf, ['Position', 'Markus', 'Person 2', 'Haushalt', 'Hinweis']);
    // Von ihr gibt es keine Erklärung, also auch keine Beträge.
    for (final MapEntry(key: position, value: zellen) in zeilen.entries) {
      expect(zellen[0], isNotEmpty, reason: position);
      expect(zellen[1], '', reason: position);
      expect(zellen[2], zellen[0], reason: position);
    }
    expect(m.baender()[1], (
      StatusTyp.info,
      'Die App nimmt an: eine Person, eine Erklärung.',
      'Haushalt ändern',
    ));
    await m.bereich('Arbeitslohn');
    expect(find.text('Person 2 ändern'), findsOneWidget);
    await m.bereich('Belege');
    expect(m.chip('Person 2'), findsOneWidget);
  });

  testWidgets('Arbeitslohn zeigt „vorläufig“, Steuerklasse und Lohnersatz', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.zusammen);
        await u.lohn(2026, p1, vorlaeufig: true);
        await u.lohn(2026, p2);
        await u.steuerperson(
          2026,
          p1,
          const SteuerpersonenCompanion(steuerklasse: Value('IV'), lohnersatz: Value(0)),
        );
        await u.steuerperson(
          2026,
          p2,
          const SteuerpersonenCompanion(lohnersatz: Value(512.5)),
        );
      },
    );
    const nur = 'nur für Abgabepflicht und Frist, nicht in der Schätzung';
    expect(
      m.tabelle('Steuerberechnung').$2['Bereits gezahlt (Lohnsteuer, Soli, Kirchensteuer)']!.last,
      'vorläufig – Lohnsteuerbescheinigung 2026 fehlt noch',
    );
    await m.bereich('Arbeitslohn');
    expect(m.zusammenfassung('Arbeitslohn – Anlage N'), 'vorläufig: Markus');
    final zeilen = m.tabelle('Arbeitslohn – Anlage N').$2;
    expect(zeilen['Steuerklasse'], ['IV', '–', '', nur]);
    expect(zeilen['Lohnersatzleistungen'], ['keine', euro(512.5), '', nur]);
  });

  testWidgets('ein festgehaltenes Jahr nennt den Tag', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2027, 5, 20),
      daten: (u) async {
        await u.lohn(2026, p1);
        await u.haushalt(2026, 'unverheiratet', kinder: 1);
      },
    );
    expect(m.zusammenfassung('Persönliche Angaben'), 'für 2026 festgehalten am 01.03.2027');
    expect(m.tabelle('Persönliche Angaben').$2['Erklärungen'], [
      '',
      '',
      'Zwei',
      'nicht verheiratet, jede Person für sich',
    ]);
  });

  testWidgets('in einem festgehaltenen Jahr ändert man Status und Kirche unter „Haushalt ändern“',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2027, 5, 20),
      daten: (u) async {
        await u.lohn(2026, p1);
        await u.haushalt(2026, 'unverheiratet', kirche2: true);
      },
    );
    final angaben = m.tabelle('Persönliche Angaben').$2;
    expect(angaben['Status'], ['Arbeitnehmer', 'Arbeitnehmer', '', 'Haushalt ändern']);
    expect(angaben['Kirchenmitglied'], ['Nein', 'Ja', '', 'Haushalt ändern']);
    expect(find.text('Einstellungen › Personen'), findsNothing);
    // So heißt auch der Knopf im Kopf der Tabelle.
    expect(find.widgetWithText(TextButton, 'Haushalt ändern'), findsWidgets);
  });

  testWidgets('die erste Kennzahl nennt vorläufigen Lohn, auch neben einem Bescheid',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2027, 5, 20),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1, vorlaeufig: true);
      },
    );
    expect(m.kennzahl(0).zusatz, 'mit vorläufigem Lohn');
    await tester.runAsync(() => m.u.bescheid(2026, gemeinsam, 300));
    await tester.pumpAndSettle();
    expect(m.chips().first, (StatusTyp.positiv, 'Bescheid da'));
    expect(m.kennzahl(0).zusatz, 'mit vorläufigem Lohn');
    // Erst mit dem echten Lohn verweist sie auf den Bescheid.
    await tester.runAsync(() => m.u.lohn(2026, p1, vorlaeufig: false));
    await tester.pumpAndSettle();
    expect(m.kennzahl(0).zusatz, 'Schätzung – Bescheid siehe unten');
  });

  testWidgets('ein Ergebnis nur aus dem Jahresabschluss ist kein „Bescheid siehe unten“',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2027, 5, 20),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1);
        await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
      },
    );
    expect(m.chips().single, (StatusTyp.neutral, 'Im Jahresabschluss erledigt'));
    expect(m.kennzahl(0).zusatz, 'grobe Schätzung');
  });

  testWidgets('die erste Kennzahl heißt bei negativem Ergebnis „Voraussichtliche Nachzahlung“',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1, steuer: 100);
      },
    );
    final betrag = (await m.u.wert(steueruebersichtFuerProvider(2026))).schaetzung.erstattung;
    expect(betrag, lessThan(0));
    expect(m.kennzahl(0).bezeichnung, 'Voraussichtliche Nachzahlung');
    expect(m.kennzahl(0).wert, euroMitVorzeichen(betrag));
    await tester.runAsync(() => m.u.lohn(2026, p1, steuer: 20000));
    await tester.pumpAndSettle();
    expect(m.kennzahl(0).bezeichnung, 'Voraussichtliche Erstattung');
  });

  testWidgets('„Nicht berücksichtigt“ und „Tipps“ passen zur Form', (tester) async {
    const aufteilung = 'Eine andere als die hälftige Aufteilung gemeinsamer Belege';
    const hoechstbetrag =
        '§ 35a: Die App rechnet vorsichtig mit dem halben Höchstbetrag je Person.';
    const haelfte = 'Gemeinsame Belege zählen bei beiden Personen je zur Hälfte';
    final m = Steuermodul(tester);
    await m.starte(stichtag: tag(2026, 12, 3), daten: beide);
    for (final (form, texte) in [
      (Steuerform.zusammen, [haelfte]),
      (Steuerform.einzeln, [aufteilung, hoechstbetrag, haelfte]),
      (Steuerform.unverheiratet, [aufteilung, haelfte]),
      (Steuerform.allein, <String>[]),
    ]) {
      await m.lies(() => m.u.einstellungForm(form));
      await tester.pumpAndSettle();
      final gefunden = <String>[];
      for (final bereich in ['Übersicht', 'Belege']) {
        await m.bereich(bereich);
        gefunden.addAll([
          for (final text in [aufteilung, hoechstbetrag, haelfte])
            if (find.text(text).evaluate().isNotEmpty) text,
        ]);
      }
      expect(gefunden, texte, reason: form.name);
    }
  });

  // ---- Hinweisbänder ----

  group('Hinweisbänder', () {
    /// Die Bänder zu diesem Datenstand, ohne die Oberfläche.
    Future<List<Steuerhinweis>> baender(Future<void> Function(Steuerumgebung u) daten) async {
      final u = Steuerumgebung();
      addTearDown(u.schliesse);
      await u.vorbereiten();
      await u.namen();
      await daten(u);
      u.starte(stichtag: tag(2026, 12, 3));
      return steuerhinweise(await u.wert(steueruebersichtFuerProvider(2026)));
    }

    test('das Hauptband je Form', () async {
      Future<Steuerhinweis> haupt(Steuerform form) async => (await baender((u) async {
            await u.einstellungForm(form);
            await u.lohn(2026, p1);
          }))
              .first;
      const teilt = 'Bei getrennten Erklärungen rechnet die App jede Person für sich. '
          'Gemeinsame Belege teilt sie je zur Hälfte';
      for (final (form, text) in [
        (Steuerform.zusammen, _hauptband),
        (Steuerform.allein, _hauptband),
        (
          Steuerform.unverheiratet,
          '$teilt – das ist eine Annahme; beim Finanzamt zählt, wer die Kosten schuldet und '
              'getragen hat.',
        ),
        (
          Steuerform.einzeln,
          '$teilt; ohne gemeinsamen Antrag beim Finanzamt zählt, wer die Kosten getragen hat.',
        ),
      ]) {
        expect(await haupt(form), (typ: StatusTyp.info, text: text, ziel: null));
      }
      expect((await baender((_) async {})).first, (
        typ: StatusTyp.info,
        text: 'Noch keine Angaben für 2026 – Arbeitslohn und Renten in ihren Bereichen eintragen.',
        ziel: null,
      ));
    });

    test('was die App annimmt', () async {
      expect(
        await baender((u) async {
          await u.lohn(2026, p1);
          await u.lohn(2026, p2);
        }),
        contains((
          typ: StatusTyp.info,
          text: 'Die App nimmt an: nicht verheiratet, jede Person eine eigene Erklärung.',
          ziel: Hinweisziel.haushalt,
        )),
      );
    });

    test('gemeinsam ohne Angaben zu Person 2: nur der Hinweis auf den Haushalt', () async {
      final alle = await baender((u) async {
        await u.einstellungForm(Steuerform.zusammen);
        await u.person(p2, const PersonenCompanion(name: Value('Person 2')));
        await u.lohn(2026, p1);
      });
      expect(alle.skip(1), [
        (
          typ: StatusTyp.info,
          text: 'Gerechnet wird wie bei Verheirateten. Lebst du allein, ändere das unter '
              'Haushalt.',
          ziel: Hinweisziel.haushalt,
        ),
      ]);
    });

    test('fehlender Lohn von einer und von beiden', () async {
      Future<Steuerhinweis> band({required bool beide}) async => (await baender((u) async {
            await u.einstellungForm(Steuerform.zusammen);
            await u.lohn(2025, p2);
            await (beide ? u.lohn(2025, p1) : u.lohn(2026, p1));
          }))
              .last;
      expect(await band(beide: false), (
        typ: StatusTyp.info,
        text: 'Für Petra fehlt der Arbeitslohn 2026.',
        ziel: Hinweisziel.lohnPerson2,
      ));
      expect(await band(beide: true), (
        typ: StatusTyp.info,
        text: 'Für Markus und Petra fehlt der Arbeitslohn 2026.',
        ziel: Hinweisziel.lohnBeide,
      ));
    });

    test('vorläufiger Lohn von einer und von beiden', () async {
      Future<Steuerhinweis> band(bool? erste, bool? zweite) async => (await baender((u) async {
            await u.einstellungForm(Steuerform.zusammen);
            await u.lohn(2026, p1, vorlaeufig: erste);
            await u.lohn(2026, p2, vorlaeufig: zweite);
          }))
              .singleWhere((h) => h.text.contains('vorläufig'));
      String text(String namen) => 'Der Arbeitslohn von $namen ist noch vorläufig. Trag die '
          'Werte der Lohnsteuerbescheinigung 2026 ein, sobald sie da ist.';
      expect(await band(true, null), (
        typ: StatusTyp.neutral,
        text: text('Markus'),
        ziel: Hinweisziel.lohnPerson1,
      ));
      expect((await band(null, true)).ziel, Hinweisziel.lohnPerson2);
      expect(await band(true, true), (
        typ: StatusTyp.neutral,
        text: text('Markus und Petra'),
        ziel: Hinweisziel.lohnBeide,
      ));
    });

    /// Markus mit Lohn, gemeinsamer Beleg, und was sonst noch dazukommt.
    Future<List<Steuerhinweis>> haelfte({
      double beleg = 1200,
      double erstattet = 0,
      double kapital = 0,
      double einbehalten = 0,
      String kategorie = 'Handwerkerleistungen (Arbeitskosten)',
      bool lohnErwartet = false,
    }) =>
        baender((u) async {
          await u.einstellungForm(Steuerform.unverheiratet);
          await u.lohn(2026, p1);
          if (lohnErwartet) {
            await u.lohn(2025, p2);
          } else {
            // Wer nicht arbeitet, dem fehlt auch kein Lohn.
            await u.person(p2, const PersonenCompanion(status: Value('Rentner')));
          }
          if (beleg > 0) {
            final id = await u.beleg(tag(2026, 4, 1), beleg, kategorie: kategorie);
            await (u.db.update(u.db.steuerbelege)..where((b) => b.id.equals(id)))
                .write(SteuerbelegeCompanion(erstattung: Value(erstattet)));
          }
          if (kapital > 0) {
            await u.db.into(u.db.steuerjahre).insert(SteuerjahreCompanion.insert(
                  steuerjahr: const Value(2026),
                  kapitalertraege: Value(kapital),
                  kapitalertragsteuer: Value(einbehalten),
                ));
          }
        });

    test('die verfallende Hälfte der Belege, nach Erstattung und mit Kapital', () async {
      const anfang = 'Für Petra ist nichts Eigenes eingetragen.';
      expect((await haelfte()).last, (
        typ: StatusTyp.warnung,
        text: '$anfang Darum zählt die Hälfte der gemeinsamen Belege (${euro(600)}) nicht mit. '
            'Hat Markus sie allein bezahlt, ordne die Belege Markus zu.',
        ziel: Hinweisziel.belege,
      ));
      expect((await haelfte(erstattet: 200)).last.text, contains('(${euro(500)})'));
      expect(
        (await haelfte(kapital: 1500, einbehalten: 50)).last.text,
        endsWith('ordne die Belege Markus zu. Auch die Hälfte der Kapitalerträge (${euro(750)}, '
            'einbehalten ${euro(25)}) fehlt; eigene Beträge trägst du unter „Haushalt ändern“ '
            'ein.'),
      );
      // Ohne Belege entfällt der Satz zu ihnen, und der Knopf führt zum Haushalt.
      expect((await haelfte(beleg: 0, kapital: 1500, einbehalten: 50)).last, (
        typ: StatusTyp.warnung,
        text: '$anfang Darum zählt die Hälfte der Kapitalerträge (${euro(750)}, einbehalten '
            '${euro(25)}) nicht mit.',
        ziel: Hinweisziel.haushalt,
      ));
      expect(await haelfte(beleg: 0), hasLength(1));
    });

    test('fehlt der Lohn, verdrängt das die verfallende Hälfte', () async {
      final baender = await haelfte(lohnErwartet: true);
      expect(baender.last, (
        typ: StatusTyp.info,
        text: 'Für Petra fehlt der Arbeitslohn 2026. Bis dahin zählt die Hälfte von Petra an den '
            'gemeinsamen Beträgen nicht mit.',
        ziel: Hinweisziel.lohnPerson2,
      ));
      expect(baender, hasLength(2));
    });

    testWidgets('jeder Knopf führt an sein Ziel', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2026, 12, 3),
        daten: (u) async {
          await u.lohn(2026, p1, vorlaeufig: true);
          await u.lohn(2026, p2, vorlaeufig: true);
        },
      );
      expect([for (final (_, _, knopf) in m.baender()) knopf], [
        null,
        'Haushalt ändern',
        'Lohn eintragen …',
      ]);
      Finder knopf(String text) =>
          find.descendant(of: find.byType(Hinweisband), matching: find.text(text));
      await m.tippe(knopf('Haushalt ändern'));
      expect(find.byType(HaushaltDialog), findsOneWidget);
      await m.tippe(find.text('Abbrechen'));
      // Bei zweien lässt der Knopf die Wahl, wessen Lohn zuerst drankommt.
      await m.tippe(knopf('Lohn eintragen …'));
      expect(tester.widget<AuswahlChip>(m.chip('Arbeitslohn')).ausgewaehlt, isTrue);

      await m.lies(() => m.u.lohn(2026, p1));
      await tester.pumpAndSettle();
      await m.tippe(knopf('Lohn eintragen …'));
      expect(tester.widget<LohnDialog>(find.byType(LohnDialog)).name, 'Petra');
      await m.tippe(find.text('Abbrechen'));

      // Einzeln, damit die offenen Abfragen dazwischen an die Reihe kommen.
      for (final schritt in <Future<void> Function()>[
        () => m.u.person(p2, const PersonenCompanion(status: Value('Rentner'))),
        () => m.db.delete(m.db.steuerangaben).go(),
        () => m.u.lohn(2026, p1),
        () => m.u.beleg(tag(2026, 4, 1), 1200),
      ]) {
        await m.lies(schritt);
        await tester.pumpAndSettle();
      }
      await m.tippe(knopf('Zu den Belegen'));
      expect(tester.widget<AuswahlChip>(m.chip('Belege')).ausgewaehlt, isTrue);
    });
  });

  // ---- Belegliste ----

  testWidgets('Belegliste bei zwei Erklärungen: Hälfte, Herkunft und Steuerjahr',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2027, 1, 15),
      daten: (u) async {
        await beide(u);
        await u.beleg(tag(2027, 1, 5), 70, wer: p2, steuerjahr: 2026);
        final id = await u.beleg(tag(2026, 7, 1), 80);
        await (u.db.update(u.db.steuerbelege)..where((b) => b.id.equals(id))).write(
          const SteuerbelegeCompanion(
            herkunft: Value('nebenkosten'),
            notiz: Value('Hausmeister'),
          ),
        );
      },
    );
    await m.bereich('Belege');
    expect(find.text('je zur Hälfte'), findsNWidgets(3));
    expect(find.text('zählt für 2026'), findsOneWidget);
    const herkunft = 'aus der Nebenkostenabrechnung festgehalten · Hausmeister';
    expect(find.text(herkunft), findsOneWidget);
    // In der Spalte endet sie mit „…“; ganz steht sie unter dem Mauszeiger.
    expect(tooltipMit(herkunft), findsOneWidget);
    // Vorgelesen wird sie schon ganz, nicht noch einmal als Tooltip.
    expect(vorgeleseneTooltips(tester), isNot(contains(contains(herkunft))));

    await tester.enterText(find.byType(TextField), 'nebenkostenabrechnung');
    await tester.pumpAndSettle();
    expect(find.textContaining('1 von 5 Belegen'), findsOneWidget);
    expect(find.text(herkunft), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await m.tippe(m.chip('Petra'));
    expect(find.textContaining('1 von 5 Belegen'), findsOneWidget);
    expect(find.text('je zur Hälfte'), findsNothing);
  });

  test('die zweite Zeile nennt die Herkunft, ohne die Notiz der App zu wiederholen', () async {
    final u = Steuerumgebung();
    addTearDown(u.schliesse);
    await u.vorbereiten();
    await u.lohn(2026, p1);
    Future<void> beleg(String? herkunft, String notiz) async {
      final id = await u.beleg(tag(2026, 4, 1), 10, wer: p1);
      await (u.db.update(u.db.steuerbelege)..where((b) => b.id.equals(id)))
          .write(SteuerbelegeCompanion(herkunft: Value(herkunft), notiz: Value(notiz)));
    }

    await beleg(null, 'selbst erfasst');
    await beleg('nebenkosten', '');
    await beleg('nebenkosten', 'aus der Nebenkostenabrechnung 01.01.2026 – 31.12.2026');
    await beleg('nebenkosten', 'Hausmeister');
    u.starte(stichtag: tag(2026, 12, 3));
    final uebersicht = await u.wert(steueruebersichtFuerProvider(2026));
    expect([for (final b in uebersicht.belege) belegzeile(b)], unorderedEquals([
      'selbst erfasst',
      'aus der Nebenkostenabrechnung festgehalten',
      'aus der Nebenkostenabrechnung festgehalten',
      'aus der Nebenkostenabrechnung festgehalten · Hausmeister',
    ]));

    // Neben einer anderen Herkunft sagt dieselbe Notiz etwas Eigenes.
    await u.db.into(u.db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(2026, 4, 1),
          beschreibung: 'Hausverwaltung',
          kategorie: 'Wohnen',
          typ: buchungstypAusgabe,
          betrag: 10,
        ));
    final quelle = Buchungsquelle(await u.db.select(u.db.buchungen).getSingle());
    final vonHand = Steuerbeleg(
      datum: tag(2026, 4, 1),
      beschreibung: 'Beleg',
      kategorie: 'Handwerkerleistungen (Arbeitskosten)',
      person: p1,
      betrag: 10,
      notiz: 'aus der Nebenkostenabrechnung',
    );
    expect(
      belegzeile(vonHand, quelle: quelle),
      'aus dem Haushaltsbuch · aus der Nebenkostenabrechnung',
    );
  });

  // ---- Vorauszahlungen ----

  group('Vorauszahlungen', () {
    /// Die Übersicht 2027 zu diesem Datenstand, ohne die Oberfläche.
    Future<Steueruebersicht> lage(
      Future<void> Function(Steuerumgebung u) daten, {
      DateTime? stichtag,
    }) async {
      final u = Steuerumgebung();
      addTearDown(u.schliesse);
      await u.vorbereiten();
      await u.namen();
      await daten(u);
      u.starte(stichtag: stichtag ?? tag(2027, 7, 1));
      return u.wert(steueruebersichtFuerProvider(2027));
    }

    Future<List<Steuerhinweis>> baender(
      Future<void> Function(Steuerumgebung u) daten, {
      DateTime? stichtag,
    }) async =>
        steuerhinweise(await lage(daten, stichtag: stichtag));

    /// Zwei bezahlte und zwei offene Raten zu je 275,00 €.
    Future<void> vierRaten(Steuerumgebung u, {Belegperson wer = p1}) async {
      for (final monat in [3, 6, 9, 12]) {
        final faellig = tag(2027, monat, 10);
        await u.rate(faellig, wer: wer, bezahltAm: monat < 7 ? faellig : null);
      }
    }

    Future<void> allein(Steuerumgebung u) async {
      await u.einstellungForm(Steuerform.allein);
      await u.lohn(2027, p1);
    }

    const lohnabzug = 'Bereits gezahlt (Lohnsteuer, Soli, Kirchensteuer)';

    testWidgets('Tabelle und Kennzahl nennen Gezahltes und Geplantes', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 7, 1),
        jahr: 2027,
        daten: (u) async {
          await allein(u);
          await vierRaten(u);
        },
      );
      final zeilen = m.tabelle('Steuerberechnung').$2;
      expect(zeilen[lohnabzug]!.take(2), [euro(6000), euro(6000)]);
      expect(
        zeilen['Vorauszahlungen'],
        [euro(1100), euro(1100), 'davon ${euro(550)} geplant'],
      );
      expect(zeilen['Gezahlt und geplant gesamt'], [euro(7100), euro(7100), '']);
      expect(zeilen, isNot(contains('Bereits gezahlt gesamt')));
      expect(m.kennzahl(2).zusatz, 'gezahlt ${euro(6550)}, geplant ${euro(550)}');
      // Beide Zeilen stehen gleich unter dem Lohnabzug, die Summe hervorgehoben.
      final positionen = zeilen.keys.toList();
      expect(positionen.sublist(positionen.indexOf(lohnabzug)).take(4), [
        lohnabzug,
        'Vorauszahlungen',
        'Gezahlt und geplant gesamt',
        'Ergebnis Einkommensteuer',
      ]);
      final tabelle = tester
          .widgetList<Personentabelle>(find.byType(Personentabelle))
          .firstWhere((t) => t.zeilen.any((z) => z.position == 'Vorauszahlungen'));
      expect(
        [
          for (final z in tabelle.zeilen)
            if (z.summe) z.position,
        ],
        contains('Gezahlt und geplant gesamt'),
      );

      // Ist alles bezahlt, fällt „geplant“ überall weg.
      await m.lies(() => m.db
          .update(m.db.steuervorauszahlungen)
          .write(SteuervorauszahlungenCompanion(bezahltAm: Value(tag(2027, 6, 30)))));
      await tester.pumpAndSettle();
      final danach = m.tabelle('Steuerberechnung').$2;
      expect(danach['Vorauszahlungen']!.last, 'als bezahlt eingetragen');
      expect(danach['Bereits gezahlt gesamt'], [euro(7100), euro(7100), '']);
      expect(danach, isNot(contains('Gezahlt und geplant gesamt')));
      expect(m.kennzahl(2).zusatz, 'bereits gezahlt ${euro(7100)}');
    });

    testWidgets('ohne Raten kommt keine Zeile und kein Band dazu', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2027, 7, 1), jahr: 2027, daten: allein);
      final zeilen = m.tabelle('Steuerberechnung').$2;
      expect(zeilen, isNot(contains('Vorauszahlungen')));
      expect(zeilen, isNot(contains('Bereits gezahlt gesamt')));
      expect(m.kennzahl(2).zusatz, 'bereits gezahlt ${euro(6000)}');
      expect(m.baender(), hasLength(1));
      await m.bereich('Abzüge');
      expect(m.tabelle('Weitere Sonderausgaben').$2['Gezahlte Kirchensteuer']!.last, '');
    });

    testWidgets('zwei Erklärungen: jede Spalte trägt ihren Anteil', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 7, 1),
        jahr: 2027,
        daten: (u) async {
          await u.einstellungForm(Steuerform.einzeln);
          await u.lohn(2027, p1);
          await u.lohn(2027, p2, brutto: 30000, steuer: 2000);
          await vierRaten(u, wer: gemeinsam);
          await u.rate(tag(2027, 6, 10), wer: p2, bezahltAm: tag(2027, 6, 8));
        },
      );
      final s = uebersicht(m).schaetzung;
      final [e1, e2] = s.erklaerungen;
      final zeilen = m.tabelle('Steuerberechnung').$2;
      expect(e2.vorauszahlungen.summe, greaterThanOrEqualTo(275));
      expect(zeilen['Vorauszahlungen'], [
        euro(e1.vorauszahlungen.summe),
        euro(e2.vorauszahlungen.summe),
        euro(1375),
        'davon ${euro(550)} geplant',
      ]);
      expect(zeilen['Gezahlt und geplant gesamt'], [
        euro(e1.bereitsGezahlt),
        euro(e2.bereitsGezahlt),
        euro(9375),
        '',
      ]);
    });

    testWidgets('eine nicht zählende Erklärung bekommt keine Vorauszahlungen', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 7, 1),
        jahr: 2027,
        daten: (u) async {
          await u.einstellungForm(Steuerform.einzeln);
          await u.lohn(2027, p1);
          await u.person(p2, const PersonenCompanion(status: Value('Rentner')));
          await u.rate(tag(2027, 3, 10), wer: gemeinsam, bezahltAm: tag(2027, 3, 9));
        },
      );
      final s = uebersicht(m).schaetzung;
      final eigene = euro(s.zaehlende.single.vorauszahlungen.summe);
      expect(
        m.tabelle('Steuerberechnung').$2['Vorauszahlungen'],
        [eigene, euro(0), eigene, 'als bezahlt eingetragen'],
      );
    });

    testWidgets('Kirchensteuer aus Raten steht im Hinweis', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 7, 1),
        jahr: 2027,
        daten: (u) async {
          await allein(u);
          await vierRaten(u);
        },
      );
      String hinweis() =>
          m.tabelle('Weitere Sonderausgaben').$2['Gezahlte Kirchensteuer']!.last;
      await m.bereich('Abzüge');
      expect(
        hinweis(),
        'davon ${euro(80)} aus Vorauszahlungen, ${euro(40)} noch nicht gezahlt – eine Annahme '
        'der App',
      );
      await m.lies(() => (m.db.delete(m.db.steuervorauszahlungen)
            ..where((r) => r.bezahltAm.isNull()))
          .go());
      await tester.pumpAndSettle();
      expect(hinweis(), 'davon ${euro(40)} aus Vorauszahlungen');
    });

    test('offene Raten nach dem Jahresende', () async {
      Future<Steuerhinweis> band(List<int> monate) async => (await baender(
            (u) async {
              await allein(u);
              for (final monat in monate) {
                await u.rate(tag(2027, monat, 10));
              }
            },
            stichtag: tag(2028, 2, 15),
          ))
              .last;
      expect(await band([9, 12]), (
        typ: StatusTyp.warnung,
        text: '2 Raten für 2027 (${euro(550)}) sind nicht als bezahlt eingetragen und zählen '
            'nicht mit. Hast du sie gezahlt, trag den Tag ein.',
        ziel: null,
      ));
      expect(await band([12]), (
        typ: StatusTyp.warnung,
        text: '1 Rate für 2027 (${euro(275)}) ist nicht als bezahlt eingetragen und zählt '
            'nicht mit. Hast du sie gezahlt, trag den Tag ein.',
        ziel: null,
      ));
    });

    test('mit einem beschädigten Betrag nennt das Band keine Summe', () async {
      final alle = await baender(
        (u) async {
          await allein(u);
          await u.rate(tag(2027, 9, 10));
          await u.rate(tag(2027, 12, 10), einkommensteuer: double.infinity);
        },
        stichtag: tag(2028, 2, 15),
      );
      expect(
        alle.last.text,
        '2 Raten für 2027 sind nicht als bezahlt eingetragen und zählen nicht mit. Hast du '
        'sie gezahlt, trag den Tag ein.',
      );
    });

    test('Raten, die nicht zum Haushalt passen', () async {
      Future<List<Steuerhinweis>> alle(Steuerform form, Belegperson wer, int anzahl) =>
          baender((u) async {
            await u.einstellungForm(form);
            await u.lohn(2027, p1);
            if (form == Steuerform.unverheiratet) await u.lohn(2027, p2);
            for (final monat in [3, 6, 9, 12].take(anzahl)) {
              await u.rate(tag(2027, monat, 10), wer: wer);
            }
          });
      for (final (form, wer, anzahl, text) in [
        (
          Steuerform.unverheiratet,
          gemeinsam,
          1,
          'Für 2027 ist eine gemeinsame Vorauszahlung eingetragen, zu der die Angaben unter '
              'Haushalt nicht passen. Sie zählt nicht mit.',
        ),
        (
          Steuerform.unverheiratet,
          gemeinsam,
          4,
          'Für 2027 sind 4 gemeinsame Vorauszahlungen eingetragen, zu denen die Angaben unter '
              'Haushalt nicht passen. Sie zählen nicht mit.',
        ),
        (
          Steuerform.allein,
          p2,
          1,
          'Für 2027 ist eine Vorauszahlung von Petra eingetragen, zu der die Angaben unter '
              'Haushalt nicht passen. Sie zählt nicht mit.',
        ),
        (
          Steuerform.allein,
          p2,
          4,
          'Für 2027 sind 4 Vorauszahlungen von Petra eingetragen, zu denen die Angaben unter '
              'Haushalt nicht passen. Sie zählen nicht mit.',
        ),
      ]) {
        // Nur dieses eine Band – nichts zusätzlich über Angaben von Petra, die
        // nicht zählen, und nichts über geplante Raten.
        expect(
          (await alle(form, wer, anzahl)).skip(1),
          [(typ: StatusTyp.warnung, text: text, ziel: Hinweisziel.haushalt)],
          reason: '$form, $anzahl',
        );
      }
    });

    test('passt nicht, geplant und vielleicht doppelt, in dieser Reihenfolge', () async {
      final alle = await baender((u) async {
        await allein(u);
        await vierRaten(u);
        await u.rate(tag(2027, 3, 10), wer: p2);
        await u.beleg(tag(2027, 4, 1), 60, wer: p1, kategorie: _kirchensteuerbeleg);
      });
      expect(alle.skip(1), [
        (
          typ: StatusTyp.warnung,
          text: 'Für 2027 ist eine Vorauszahlung von Petra eingetragen, zu der die Angaben '
              'unter Haushalt nicht passen. Sie zählt nicht mit.',
          ziel: Hinweisziel.haushalt,
        ),
        (
          typ: StatusTyp.neutral,
          text: 'Noch nicht gezahlte Raten sind in der Schätzung als geplant enthalten '
              '(${euro(550)}). Angerechnet wird am Ende nur, was du wirklich gezahlt hast.',
          ziel: null,
        ),
        (
          typ: StatusTyp.info,
          text: 'Es gibt auch einen Beleg „Kirchensteuer (zusätzlich gezahlt)“. Prüf, ob er '
              'dieselbe Zahlung meint.',
          ziel: Hinweisziel.kirchensteuerbelege,
        ),
      ]);
    });

    test('nach dem Jahresende stehen offene Raten vor denen, die nicht passen', () async {
      final alle = await baender(
        (u) async {
          await allein(u);
          await u.rate(tag(2027, 6, 10), bezahltAm: tag(2027, 6, 9));
          await u.rate(tag(2027, 9, 10));
          await u.rate(tag(2027, 9, 10), wer: p2);
          await u.beleg(tag(2027, 4, 1), 60, wer: p1, kategorie: _kirchensteuerbeleg);
        },
        stichtag: tag(2028, 2, 15),
      );
      expect(alle.skip(1), [
        (
          typ: StatusTyp.warnung,
          text: '1 Rate für 2027 (${euro(275)}) ist nicht als bezahlt eingetragen und zählt '
              'nicht mit. Hast du sie gezahlt, trag den Tag ein.',
          ziel: null,
        ),
        (
          typ: StatusTyp.warnung,
          text: 'Für 2027 ist eine Vorauszahlung von Petra eingetragen, zu der die Angaben '
              'unter Haushalt nicht passen. Sie zählt nicht mit.',
          ziel: Hinweisziel.haushalt,
        ),
        (
          typ: StatusTyp.info,
          text: 'Es gibt auch einen Beleg „Kirchensteuer (zusätzlich gezahlt)“. Prüf, ob er '
              'dieselbe Zahlung meint.',
          ziel: Hinweisziel.kirchensteuerbelege,
        ),
      ]);
    });

    test('vielleicht doppelt ist es nur mit Kirchensteuer aus Beleg und Rate', () async {
      Future<bool> doppelt({
        double kirchensteuer = 20,
        String kategorie = _kirchensteuerbeleg,
        double erstattet = 0,
      }) async =>
          (await baender((u) async {
            await allein(u);
            await u.rate(
              tag(2027, 3, 10),
              kirchensteuer: kirchensteuer,
              bezahltAm: tag(2027, 3, 9),
            );
            final id = await u.beleg(tag(2027, 4, 1), 60, wer: p1, kategorie: kategorie);
            await (u.db.update(u.db.steuerbelege)..where((b) => b.id.equals(id)))
                .write(SteuerbelegeCompanion(erstattung: Value(erstattet)));
          }))
              .any((h) => h.ziel == Hinweisziel.kirchensteuerbelege);
      expect(await doppelt(), isTrue);
      expect(await doppelt(kirchensteuer: 0), isFalse);
      expect(await doppelt(kategorie: 'Krankheitskosten'), isFalse);
      // Ganz erstattet, zählt der Beleg nicht mit.
      expect(await doppelt(erstattet: 60), isFalse);
    });

    /// Markus mit Lohn, Petra ohne eigene Angaben, und was gemeinsam ist.
    Future<Steueruebersicht> verfallend({
      bool belege = false,
      bool kapital = false,
      bool raten = false,
      int offeneEigene = 0,
      bool lohnErwartet = false,
    }) =>
        lage(
          (u) async {
            await u.einstellungForm(Steuerform.einzeln);
            await u.lohn(2027, p1);
            if (lohnErwartet) {
              await u.lohn(2026, p2);
            } else {
              await u.person(p2, const PersonenCompanion(status: Value('Rentner')));
            }
            if (belege) await u.beleg(tag(2027, 4, 1), 1200);
            if (kapital) {
              await u.db.into(u.db.steuerjahre).insert(SteuerjahreCompanion.insert(
                    steuerjahr: const Value(2027),
                    kapitalertraege: const Value(1500),
                    kapitalertragsteuer: const Value(50),
                  ));
            }
            if (raten) {
              await u.rate(
                tag(2027, 3, 10),
                wer: gemeinsam,
                einkommensteuer: 6000,
                soli: 0,
                kirchensteuer: 0,
                bezahltAm: tag(2027, 3, 9),
              );
            }
            for (final monat in [6, 9].take(offeneEigene)) {
              await u.rate(tag(2027, monat, 10), wer: p2);
            }
          },
          // Eigene offene Raten zählen erst ab dem 1. Januar nicht mehr mit.
          stichtag: tag(2028, 1, 1),
        );

    Steuerhinweis verfallsband(Steueruebersicht u) =>
        steuerhinweise(u).singleWhere((h) => h.text.startsWith('Für Petra'));

    const nichts = 'Für Petra ist nichts Eigenes eingetragen.';
    final belegsatz = 'Darum zählt die Hälfte der gemeinsamen Belege (${euro(600)}) nicht mit. '
        'Hat Markus sie allein bezahlt, ordne die Belege Markus zu.';
    final kapital = 'die Hälfte der Kapitalerträge (${euro(750)}, einbehalten ${euro(25)})';

    /// Der Anteil an den Raten; er richtet sich nach dem, was jede Person schuldet.
    String anteil(Steueruebersicht u) {
      final betrag = u.schaetzung.verfallend!.vorauszahlungen;
      expect(betrag, greaterThan(0));
      return 'der Anteil an den gemeinsamen Vorauszahlungen (${euro(betrag)})';
    }

    test('es verfallen nur Belege', () async {
      expect(verfallsband(await verfallend(belege: true)), (
        typ: StatusTyp.warnung,
        text: '$nichts $belegsatz',
        ziel: Hinweisziel.belege,
      ));
    });

    test('es verfallen nur Kapitalerträge', () async {
      expect(verfallsband(await verfallend(kapital: true)), (
        typ: StatusTyp.warnung,
        text: '$nichts Darum zählt $kapital nicht mit.',
        ziel: Hinweisziel.haushalt,
      ));
    });

    test('es verfallen nur Vorauszahlungen', () async {
      final u = await verfallend(raten: true);
      expect(verfallsband(u), (
        typ: StatusTyp.warnung,
        text: '$nichts Darum zählt ${anteil(u)} nicht mit.',
        ziel: Hinweisziel.haushalt,
      ));
    });

    test('es verfallen Belege und Vorauszahlungen', () async {
      final u = await verfallend(belege: true, raten: true);
      expect(verfallsband(u), (
        typ: StatusTyp.warnung,
        text: '$nichts $belegsatz Auch ${anteil(u)} zählt nicht mit.',
        ziel: Hinweisziel.belege,
      ));
    });

    test('es verfallen Kapitalerträge und Vorauszahlungen', () async {
      final u = await verfallend(kapital: true, raten: true);
      expect(verfallsband(u), (
        typ: StatusTyp.warnung,
        text: '$nichts Darum zählt $kapital nicht mit. Auch ${anteil(u)} zählt nicht mit.',
        ziel: Hinweisziel.haushalt,
      ));
    });

    test('es verfallen Belege, Kapitalerträge und Vorauszahlungen', () async {
      final u = await verfallend(belege: true, kapital: true, raten: true);
      expect(verfallsband(u), (
        typ: StatusTyp.warnung,
        text: '$nichts $belegsatz Auch $kapital fehlt; eigene Beträge trägst du unter '
            '„Haushalt ändern“ ein. Auch ${anteil(u)} zählt nicht mit.',
        ziel: Hinweisziel.belege,
      ));
    });

    test('eigene offene Raten sind der Grund, dass nichts Eigenes zählt', () async {
      for (final (anzahl, grund) in [
        (1, 'Eine eigene Rate ist nicht als bezahlt eingetragen.'),
        (2, '2 eigene Raten sind nicht als bezahlt eingetragen.'),
      ]) {
        final u = await verfallend(raten: true, offeneEigene: anzahl);
        expect(verfallsband(u), (
          typ: StatusTyp.warnung,
          text: 'Für Petra zählt noch nichts Eigenes: $grund Darum zählt ${anteil(u)} nicht '
              'mit.',
          ziel: null,
        ));
      }
      // Eigene Kapitalerträge trägt man im Haushalt ein; der Knopf bleibt.
      expect(verfallsband(await verfallend(kapital: true, offeneEigene: 1)), (
        typ: StatusTyp.warnung,
        text: 'Für Petra zählt noch nichts Eigenes: Eine eigene Rate ist nicht als bezahlt '
            'eingetragen. Darum zählt $kapital nicht mit.',
        ziel: Hinweisziel.haushalt,
      ));
      // Neben Belegen bleibt deren Knopf.
      expect(
        verfallsband(await verfallend(belege: true, raten: true, offeneEigene: 1)).ziel,
        Hinweisziel.belege,
      );
    });

    test('fehlt der Lohn, heißt es mit Raten „der Anteil“ statt „die Hälfte“', () async {
      String text(String teil) => 'Für Petra fehlt der Arbeitslohn 2027. Bis dahin zählt $teil '
          'von Petra an den gemeinsamen Beträgen nicht mit.';
      expect(
        verfallsband(await verfallend(belege: true, lohnErwartet: true)).text,
        text('die Hälfte'),
      );
      expect(
        verfallsband(await verfallend(belege: true, raten: true, lohnErwartet: true)),
        (typ: StatusTyp.info, text: text('der Anteil'), ziel: Hinweisziel.lohnPerson2),
      );
    });

    test('offene Raten anderer Jahre: Zahl, Betrag und das älteste Jahr', () {
      var id = 0;
      Vorauszahlungslage rate(
        int jahr, {
        double einkommensteuer = 275,
        DateTime? bezahltAm,
        Belegperson wer = p1,
      }) =>
          Vorauszahlungslage(
            rate: Vorauszahlung(
              id: ++id,
              steuerjahr: jahr,
              person: wer,
              faelligAm: tag(jahr, 12, 10),
              betraege: (einkommensteuer: einkommensteuer, soli: 0, kirchensteuer: 0),
              bezahltAm: bezahltAm,
            ),
          );
      ({int jahr, String text})? band(List<Vorauszahlungslage> lagen, {int angezeigt = 2028}) =>
          offeneRatenAndererJahre(lagen, angezeigt: angezeigt, stichtag: tag(2028, 2, 15));

      expect(band([]), isNull);
      expect(band([rate(2027)]), (
        jahr: 2027,
        text: 'Für 2027 ist noch 1 Rate (${euro(275)}) nicht als bezahlt eingetragen. Sie zählt '
            'dort nicht mit.',
      ));
      expect(band([rate(2027), rate(2027, wer: p2)]), (
        jahr: 2027,
        text: 'Für 2027 sind noch 2 Raten (${euro(550)}) nicht als bezahlt eingetragen. Sie '
            'zählen dort nicht mit.',
      ));
      expect(band([rate(2027), rate(2027), rate(2026)]), (
        jahr: 2026,
        text: 'Für 2026 und 2027 sind noch 3 Raten (${euro(825)}) nicht als bezahlt '
            'eingetragen. Sie zählen dort nicht mit.',
      ));
      // Bezahltes, Leeres, das laufende und das gewählte Jahr zählen nicht dazu.
      expect(
        band([
          rate(2027, bezahltAm: tag(2027, 12, 9)),
          rate(2027, einkommensteuer: 0),
          rate(2028),
          rate(2029),
        ], angezeigt: 2025),
        isNull,
      );
      expect(band([rate(2027)], angezeigt: 2027), isNull);
      // Am 31.12. läuft das Steuerjahr noch.
      expect(
        offeneRatenAndererJahre([rate(2027)], angezeigt: 2028, stichtag: tag(2027, 12, 31)),
        isNull,
      );
      expect(
        band([rate(2027), rate(2027, einkommensteuer: double.nan)])!.text,
        'Für 2027 sind noch 2 Raten nicht als bezahlt eingetragen. Sie zählen dort nicht mit.',
      );
    });

    testWidgets('der Knopf am letzten Band wechselt ins älteste Jahr', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2028, 2, 15),
        jahr: 2028,
        daten: (u) async {
          await u.einstellungForm(Steuerform.allein);
          await u.lohn(2028, p1);
          await u.rate(tag(2026, 12, 10));
          await u.rate(tag(2027, 12, 10));
          await u.rate(tag(2028, 3, 10));
        },
      );
      expect(m.baender().last, (
        StatusTyp.warnung,
        'Für 2026 und 2027 sind noch 2 Raten (${euro(550)}) nicht als bezahlt eingetragen. Sie '
            'zählen dort nicht mit.',
        'Zu 2026',
      ));
      await m.tippe(find.text('Zu 2026'));
      expect(find.text('Steuer 2026'), findsOneWidget);
      // Dort meldet das eigene Band die Rate 2026, das letzte nur noch 2027.
      expect(
        [for (final (_, text, _) in m.baender()) text],
        contains(startsWith('1 Rate für 2026 (${euro(275)}) ist nicht als bezahlt')),
      );
      expect(m.baender().last.$3, 'Zu 2027');
      await m.tippe(find.text('Zu 2027'));
      expect(find.text('Steuer 2027'), findsOneWidget);
      expect(m.baender().last.$3, 'Zu 2026');
    });

    testWidgets('„Zu den Belegen“ zeigt den Kirchensteuerbeleg, wem er auch gehört',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2027, 7, 1),
        jahr: 2027,
        daten: (u) async {
          await allein(u);
          await u.rate(tag(2027, 3, 10), bezahltAm: tag(2027, 3, 9));
          await u.beleg(tag(2027, 4, 1), 60, wer: p1, kategorie: _kirchensteuerbeleg);
          await u.beleg(tag(2027, 4, 2), 70);
        },
      );
      // Ein alter Filter verdeckte ihn sonst.
      await m.bereich('Belege');
      await m.tippe(m.chip('Gemeinsam'));
      await m.tippe(m.chip('Ohne Nachweis'));
      await m.bereich('Übersicht');
      await m.tippe(find.descendant(
        of: find.byType(Hinweisband),
        matching: find.text('Zu den Belegen'),
      ));
      expect(tester.widget<AuswahlChip>(m.chip('Belege')).ausgewaehlt, isTrue);
      expect(tester.widget<AuswahlChip>(m.chip('Alle')).ausgewaehlt, isTrue);
      expect(tester.widget<AuswahlChip>(m.chip('Ohne Nachweis')).ausgewaehlt, isFalse);
      expect(find.textContaining('1 von 2 Belegen'), findsOneWidget);
      expect(find.text(_kirchensteuerbeleg), findsOneWidget);
    });

    testWidgets('die Karte steht zwischen „Steuererklärung“ und den Bändern', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2027, 7, 1), jahr: 2027, daten: allein);
      final karte = tester.widget<Vorauszahlungskarte>(find.byType(Vorauszahlungskarte));
      expect((karte.steuerjahr, karte.namen), (2027, ('Markus', 'Petra')));
      final oben = tester.getTopLeft(find.byType(Vorauszahlungskarte)).dy;
      expect(oben, greaterThan(tester.getBottomLeft(find.byType(Erklaerungskarte)).dy));
      expect(oben, lessThan(tester.getTopLeft(find.byType(Hinweisband).first).dy));
    });
  });

  // ---- Herkunft und Ausgabe der Belege ----

  group('Herkunft und Ausgabe', () {
    /// Einer aus dem Haushaltsbuch, einer aus einer Vertragszahlung und einer
    /// von Hand.
    Future<void> dreiBelege(Steuerumgebung u) async {
      await u.einstellungForm(Steuerform.zusammen);
      await u.lohn(2026, p1);
      final db = u.db;
      final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: tag(2026, 3, 12),
            beschreibung: 'Malerarbeiten Flur',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 480,
          ));
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: tag(2026, 4, 1),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Hausreinigung',
            betrag: 85,
          ));
      Future<void> setze(int id, SteuerbelegeCompanion daten) =>
          (db.update(db.steuerbelege)..where((b) => b.id.equals(id))).write(daten);
      await setze(
        await u.beleg(tag(2026, 3, 12), 480),
        SteuerbelegeCompanion(
          beschreibung: const Value('Malerarbeiten Flur'),
          herkunft: const Value(belegherkunftBuchung),
          buchungId: Value(buchung),
          notiz: const Value('Rechnung im Ordner'),
        ),
      );
      await setze(
        await u.beleg(tag(2026, 4, 1), 85),
        SteuerbelegeCompanion(
          beschreibung: const Value('Hausreinigung'),
          herkunft: const Value(belegherkunftZahlung),
          zahlungId: Value(zahlung),
        ),
      );
      await u.beleg(tag(2026, 5, 1), 60, wer: p1);
    }

    const ausBuchung = 'aus dem Haushaltsbuch · Rechnung im Ordner';
    const ausZahlung = 'aus einer Vertragszahlung';

    Listenausgabe ausgabe(WidgetTester tester) =>
        tester.widget<Listenausgabe>(find.byType(Listenausgabe));

    testWidgets('die Herkunft steht in der Liste und lässt sich suchen', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2026, 12, 3), daten: dreiBelege);
      await m.bereich('Belege');
      expect(find.text(ausBuchung), findsOneWidget);
      expect(find.text(ausZahlung), findsOneWidget);
      expect(tooltipMit(ausBuchung), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'vertragszahlung');
      await tester.pumpAndSettle();
      expect(find.textContaining('1 von 3 Belegen'), findsOneWidget);
      expect(find.text(ausZahlung), findsOneWidget);

      // Ohne die Buchung bleibt nur die Notiz.
      await tester.enterText(find.byType(TextField), '');
      await m.lies(() => m.db.delete(m.db.buchungen).go());
      await tester.pumpAndSettle();
      expect(find.text(ausBuchung), findsNothing);
      expect(find.text('Rechnung im Ordner'), findsOneWidget);
    });

    testWidgets('der Dialog zum Bearbeiten kennt die Quelle', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2026, 12, 3), daten: dreiBelege);
      await m.bereich('Belege');
      Future<Belegquelle?> quelle(Finder zeile) async {
        await m.tippe(zeile);
        final dialog = tester.widget<BelegDialog>(find.byType(BelegDialog));
        await m.tippe(find.text('Abbrechen'));
        return dialog.quelle;
      }

      expect(await quelle(find.text('Malerarbeiten Flur')), isA<Buchungsquelle>());
      expect(await quelle(find.text('Hausreinigung')), isA<Zahlungsquelle>());
      // Der erste „Beleg“ ist der Kopf der Spalte.
      expect(await quelle(find.text('Beleg').last), isNull);
    });

    testWidgets('Tooltips, Name und Satz gelten allen Belegen, auch bei einem Filter',
        (tester) async {
      Uint8List? gespeichert;
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2026, 12, 3),
        daten: dreiBelege,
        dazu: [
          ausgabeordnerProvider.overrideWithValue(() async => null),
          speicherdialogProvider.overrideWithValue(({
            required dateiname,
            required inhalt,
            required titel,
            startordner,
          }) async {
            gespeichert = inhalt;
            return Uri.parse('file:///$dateiname');
          }),
        ],
      );
      await m.bereich('Belege');
      final a = ausgabe(tester);
      expect((a.dateiname, a.dialogtitel, a.was), (
        'Steuerbelege 2026.csv',
        'Steuerbelege speichern',
        (eine: 'Beleg', mehrere: 'Belege'),
      ));
      expect(
        a.csvTooltip,
        'Alle 3 Belege für 2026, auch wenn ein Filter gesetzt ist. Die Datei ist nicht '
        'verschlüsselt.',
      );
      expect(
        a.kopierenTooltip,
        'Alle 3 Belege für 2026 in die Zwischenablage, auch wenn ein Filter gesetzt ist.',
      );
      const satz = '„Als CSV speichern“ und „Kopieren“ nehmen alle 3 Belege für 2026.';
      expect(find.text(satz), findsNothing);
      for (final name in ['Markus', 'Ohne Nachweis']) {
        await m.tippe(m.chip(name));
        expect(find.text(satz), findsOneWidget, reason: name);
        await m.tippe(m.chip(name == 'Markus' ? 'Alle' : name));
        expect(find.text(satz), findsNothing, reason: name);
      }
      // Auch ohne Treffer bleiben die Knöpfe frei.
      await tester.enterText(find.byType(TextField), 'Fahrrad');
      await tester.pumpAndSettle();
      expect(find.text('Kein Beleg passt zu Filter und Suche.'), findsOneWidget);
      expect(find.text(satz), findsOneWidget);
      await m.tippe(find.text('Als CSV speichern'));
      expect(find.text('3 Belege gespeichert: „Steuerbelege 2026.csv“.'), findsOneWidget);
      final erwartet = belegtabelle(
        uebersicht(m),
        m.u.container.read(belegquellenProvider).requireValue,
      );
      expect(gespeichert, csvBytes(erwartet));
    });

    testWidgets('ein einziger Beleg hat eigene Texte', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: tag(2026, 12, 3),
        daten: (u) => u.beleg(tag(2026, 4, 1), 10),
      );
      await m.bereich('Belege');
      final a = ausgabe(tester);
      expect(a.csvTooltip, 'Der eine Beleg für 2026. Die Datei ist nicht verschlüsselt.');
      expect(a.kopierenTooltip, 'Der eine Beleg für 2026 in die Zwischenablage.');
      await m.tippe(m.chip('Gemeinsam'));
      expect(
        find.text('„Als CSV speichern“ und „Kopieren“ nehmen den einen Beleg für 2026.'),
        findsOneWidget,
      );
    });

    testWidgets('ohne Belege sind die Knöpfe gesperrt, und es steht kein Satz da',
        (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2026, 12, 3), daten: (u) => u.lohn(2026, p1));
      await m.bereich('Belege');
      await tester.enterText(find.byType(TextField), 'x');
      await tester.pumpAndSettle();
      final a = ausgabe(tester);
      expect(a.tabelle, isNull);
      expect({a.csvTooltip, a.kopierenTooltip}, {'Für 2026 gibt es noch keine Belege.'});
      expect(find.textContaining('nehmen'), findsNothing);
    });

    testWidgets('lädt die Verbindung, sind die Knöpfe gesperrt; ist sie unlesbar, nicht',
        (tester) async {
      for (final laedt in [true, false]) {
        final m = Steuermodul(tester);
        await m.starte(
          stichtag: tag(2026, 12, 3),
          daten: dreiBelege,
          dazu: [
            belegquellenProvider.overrideWithValue(
              laedt ? const AsyncLoading() : AsyncError(StateError('kaputt'), StackTrace.empty),
            ),
          ],
        );
        await m.bereich('Belege');
        // Die Liste steht so oder so da, nur ohne diese Herkunft.
        expect(find.text('Malerarbeiten Flur'), findsOneWidget);
        expect(find.text('Rechnung im Ordner'), findsOneWidget);
        expect(find.text(ausZahlung), findsNothing);
        final a = ausgabe(tester);
        if (laedt) {
          expect(a.tabelle, isNull);
          expect({a.csvTooltip, a.kopierenTooltip}, {'Steuerbelege werden geladen …'});
        } else {
          expect(
            csvBytes(a.tabelle!()),
            csvBytes(belegtabelle(uebersicht(m), null)),
          );
          expect(a.csvTooltip, startsWith('Alle 3 Belege für 2026'));
        }
      }
    });

    testWidgets('die Ausgabe enthält alle Belege des Jahres trotz Filter', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Belege');
      await _tippe(tester, _chip('Gemeinsam'));
      expect(find.textContaining('von 19 Belegen'), findsOneWidget);
      expect(ausgabe(tester).tabelle!().zeilen, hasLength(19));
      expect(
        find.text('„Als CSV speichern“ und „Kopieren“ nehmen alle 19 Belege für 2026.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('das Suchfeld ist hier schmaler als sonst', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(stichtag: tag(2026, 12, 3), daten: dreiBelege);
      await m.bereich('Belege');
      expect(tester.getSize(find.byType(Suchfeld)).width, 280);
      // In voller Breite stehen Filter, Suche und Knöpfe in einer Zeile.
      expect(
        tester.getCenter(find.byType(Listenausgabe)).dy,
        moreOrLessEquals(tester.getCenter(find.byType(Suchfeld)).dy, epsilon: 1),
      );

      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: Suchfeld(controller: controller, hinweis: 'Suchen', onChanged: (_) {}),
          ),
        ),
      ));
      expect(tester.getSize(find.byType(Suchfeld)).width, 320);
    });
  });

  // ---- Angaben zu den Personen ----

  testWidgets('ein angenommener Pflegebeitrag steht an der Summe der Vorsorge', (tester) async {
    const position = 'Kranken-, Pflege- und sonstige Vorsorge abziehbar';
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
              person: p1.bezeichnung,
              rentenbeginn: Value(tag(2020, 1, 1)),
              gesetzlicheRente: const Value(1200),
            ));
      },
    );
    await m.bereich('Abzüge');
    String hinweis() =>
        m.tabelle('Sonderausgaben – Anlage Vorsorgeaufwand').$2[position]!.last;
    expect(
      hinweis(),
      'Pflegebeitrag für Kinderlose angenommen – Angabe unter „Einstellungen › Personen“',
    );
    for (final angabe in [true, false]) {
      await m.lies(() => m.u.person(p1, PersonenCompanion(elterneigenschaft: Value(angabe))));
      await tester.pumpAndSettle();
      expect(hinweis(), '', reason: '$angabe');
    }
    await m.lies(() => m.u.person(
          p1,
          const PersonenCompanion(elterneigenschaft: Value(null)),
        ));
    await tester.pumpAndSettle();
    expect(hinweis(), isNotEmpty);
    await m.lies(() => m.db
        .update(m.db.rentenangaben)
        .write(const RentenangabenCompanion(gesetzlicheRente: Value(0))));
    await tester.pumpAndSettle();
    expect(hinweis(), '');
  });

  testWidgets('die Steuerklasse des Vorjahres kommt auch, wenn es sich nicht rechnen lässt',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) async {
        await u.einstellungForm(Steuerform.zusammen);
        await u.lohn(2025, p1, brutto: double.infinity);
        await u.steuerperson(
          2025,
          p1,
          const SteuerpersonenCompanion(steuerklasse: Value('III')),
        );
        await u.steuerperson(2025, p2, const SteuerpersonenCompanion(steuerklasse: Value('V')));
      },
    );
    await m.bereich('Arbeitslohn');
    for (final (name, klasse) in [('Markus', 'III'), ('Petra', 'V')]) {
      await m.tippe(find.text('$name ändern'));
      expect(
        tester.widget<LohnDialog>(find.byType(LohnDialog)).steuerklasseVorjahr,
        klasse,
      );
      await m.tippe(find.text('Abbrechen'));
    }
  });

  // ---- Fehler und kleinstes Fenster ----

  testWidgets('ein unlesbares Planjahr zeigt den Satz dazu statt eines Ladekreises',
      (tester) async {
    await starteApp(
      tester,
      uhr: () => DateTime(2026, 12, 3, 8),
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.planjahr, '20x6'),
    );
    await _oeffne(tester);
    expect(find.byType(Planjahrfehler), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(Erklaerungskarte), findsNothing);
    await _tippe(tester, find.text('Zu den Einstellungen'));
    expect(find.byType(SteuerScreen), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('unlesbare Einstellungen zeigen den Fehler statt eines Ladekreises',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (_) async {},
      ruhe: false,
      dazu: [
        einstellungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ],
    );
    expect(
      find.text('Die Steuerschätzung konnte nicht berechnet werden: Bad state: kaputt'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('lässt sich ein Jahr nicht rechnen, führt die Jahreswahl hinaus',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      daten: (u) => u.lohn(2026, p1, brutto: double.infinity),
    );
    expect(
      find.textContaining('Die Steuerschätzung konnte nicht berechnet werden: '),
      findsOneWidget,
    );
    expect(find.text('Steuer 2026'), findsOneWidget);
    await m.tippe(find.descendant(
      of: find.byType(Zeitraumwahl),
      matching: find.byType(IconButton).first,
    ));
    expect(find.text('Steuer 2025'), findsOneWidget);
    expect(find.byType(Erklaerungskarte), findsOneWidget);
  });

  testWidgets('im kleinsten Fenster mit zwei Erklärungen und allen Bändern', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      fenster: kleinesFenster,
      daten: (u) async {
        // Angenommen „unverheiratet“, weil Petra Kapitalerträge hat.
        await u.lohn(2025, p2);
        await u.lohn(2026, p1, vorlaeufig: true);
        await u.steuerperson(
          2026,
          p2,
          const SteuerpersonenCompanion(kapitalertraege: Value(10)),
        );
        await u.beleg(tag(2026, 4, 1), 1200);
      },
    );
    expect(m.baender(), hasLength(4));
    for (final bereich in [
      'Übersicht',
      'Arbeitslohn',
      'Renten & Kapital',
      'Abzüge',
      'Belege',
    ]) {
      await m.bereich(bereich);
      expect(tester.takeException(), isNull, reason: bereich);
    }
    // Karte und Bänder brechen um, statt etwas abzuschneiden.
    expect(m.gekuerzt(find.byType(Erklaerungskarte)), isEmpty);
    expect(m.gekuerzt(find.byType(Hinweisband)), isEmpty);
    expect(m.gekuerzt(find.byType(KpiKarte)), isEmpty);
    // „je zur Hälfte“ steht ganz da, auch in der gerollten Tabelle.
    expect(m.gekuerzt(find.text('je zur Hälfte')), isEmpty);
    await tester.ensureVisible(find.text('je zur Hälfte'));
    await tester.pumpAndSettle();
    expect(find.text('je zur Hälfte').hitTestable(), findsOneWidget);
  });

  testWidgets('im kleinsten Fenster mit Vorauszahlungen, ihren Bändern und der Ausgabe',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2027, 7, 1),
      jahr: 2027,
      fenster: kleinesFenster,
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2027, p1, brutto: 95000, steuer: 24000);
        await u.rate(tag(2026, 12, 10));
        await u.rate(tag(2027, 3, 10), einkommensteuer: 4000, bezahltAm: tag(2027, 3, 9));
        await u.rate(tag(2027, 9, 10), einkommensteuer: 4000);
        await u.rate(tag(2027, 9, 10), wer: p2);
        await u.beleg(tag(2027, 4, 1), 60, wer: p1, kategorie: _kirchensteuerbeleg);
      },
    );
    expect(m.baender(), hasLength(5));
    expect(m.kennzahl(2).zusatz, startsWith('gezahlt '));
    for (final bereich in ['Übersicht', 'Abzüge', 'Belege']) {
      await m.bereich(bereich);
      expect(tester.takeException(), isNull, reason: bereich);
    }
    expect(m.gekuerzt(find.byType(Hinweisband)), isEmpty);
    expect(m.gekuerzt(find.byType(KpiKarte)), isEmpty);
    // Mit Petra passen Suche und Knöpfe nicht mehr neben die Filter. Die Zeile
    // bricht um, und die beiden Knöpfe bleiben nebeneinander.
    await m.lies(() => m.u.einstellungForm(Steuerform.zusammen));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final speichern = tester.getRect(find.widgetWithText(OutlinedButton, 'Als CSV speichern'));
    final kopieren = tester.getRect(find.widgetWithText(OutlinedButton, 'Kopieren'));
    expect(speichern.top, greaterThan(tester.getRect(m.chip('Alle')).bottom));
    expect(speichern.top, kopieren.top);
    expect(kopieren.left, moreOrLessEquals(speichern.right + 8, epsilon: 0.5));
  });

  testWidgets('im kleinsten Fenster sind siebenstellige Kennzahlen ganz zu lesen',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      fenster: kleinesFenster,
      daten: (u) async {
        await u.einstellungForm(Steuerform.allein);
        await u.lohn(2026, p1, brutto: 2600000);
      },
    );
    expect(m.kennzahl(0).wert, matches(RegExp(r'^-1\.\d{3}\.\d{3},\d\d')));
    expect(m.gekuerzt(find.byType(KpiKarte)), isEmpty);
    // Der kleiner gezeichnete Betrag bleibt in seiner Karte, und die Zeilen
    // darunter stehen in allen Karten auf einer Höhe.
    for (var i = 0; i < 3; i++) {
      final karte = find.byType(KpiKarte).at(i);
      final wert = find.descendant(of: karte, matching: find.text(m.kennzahl(i).wert));
      expect(tester.getRect(wert).right, lessThanOrEqualTo(tester.getRect(karte).right - 19));
    }
    double obenBei(int i) => tester
        .getTopLeft(find.descendant(
          of: find.byType(KpiKarte).at(i),
          matching: find.text(m.kennzahl(i).zusatz),
        ))
        .dy;
    // „Steuer gesamt“ und „Belege“ haben beide eine einzeilige Bezeichnung.
    expect(obenBei(2), moreOrLessEquals(obenBei(3), epsilon: 0.5));
  });

  testWidgets('im kleinsten Fenster steht eine gekürzte Position ganz im Tooltip',
      (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      fenster: kleinesFenster,
      daten: (u) async {
        await u.einstellungForm(Steuerform.unverheiratet);
        await u.lohn(2026, p1);
        await u.lohn(2026, p2, brutto: 30000, steuer: 3000);
      },
    );
    var gekuerzte = 0;
    for (final bereich in ['Übersicht', 'Arbeitslohn', 'Renten & Kapital', 'Abzüge']) {
      await m.bereich(bereich);
      final tabellen = find.byType(Personentabelle);
      for (final tabelle in tester.widgetList<Personentabelle>(tabellen)) {
        for (final zeile in tabelle.zeilen) {
          final position = find.descendant(
            of: find.byWidget(tabelle),
            matching: find.text(zeile.position),
          );
          final kurz = m.gekuerzt(position.first).isNotEmpty;
          if (kurz) gekuerzte++;
          expect(
            find.descendant(of: find.byWidget(tabelle), matching: tooltipMit(zeile.position)),
            kurz ? findsOneWidget : findsNothing,
            reason: '$bereich: ${zeile.position}',
          );
        }
      }
    }
    expect(gekuerzte, greaterThan(0));
    await m.bereich('Übersicht');
    expect(
      tooltipMit('Voraussichtliche Erstattung (+) / Nachzahlung (–)'),
      findsOneWidget,
    );
  });

  testWidgets('im kleinsten Fenster steht ein gekürzter Hinweis ganz im Tooltip', (tester) async {
    final m = Steuermodul(tester);
    await m.starte(
      stichtag: tag(2026, 12, 3),
      fenster: kleinesFenster,
      daten: (u) async {
        await u.einstellungForm(Steuerform.unverheiratet);
        for (final (wer, name, gesetzlich) in [
          (p1, 'Markus Mustermann', 1254.12),
          (p2, 'Petra Mustermann', 987.65),
        ]) {
          await u.person(wer, PersonenCompanion(name: Value(name)));
          await u.db.into(u.db.rentenangaben).insert(RentenangabenCompanion.insert(
                person: wer.bezeichnung,
                rentenbeginn: Value(tag(2020, 1, 1)),
                gesetzlicheRente: Value(gesetzlich),
                betriebsrente: const Value(412.5),
                privateRente: const Value(203.5),
              ));
          await u.db.into(u.db.rentenanpassungen).insert(RentenanpassungenCompanion.insert(
                person: wer.bezeichnung,
                gueltigAb: tag(2026, 7, 1),
                gesetzlicheRente: Value(gesetzlich + 50),
                betriebsrente: const Value(420.75),
                privateRente: const Value(207.57),
              ));
        }
      },
    );
    await m.bereich('Renten & Kapital');
    expect(tester.takeException(), isNull);
    final kurz = <String>[];
    final ganz = <String>[];
    for (final tabelle in tester.widgetList<Wertetabelle>(find.byType(Wertetabelle))) {
      for (final hinweis in {for (final z in tabelle.zeilen) z.hinweis}..remove('')) {
        Finder inTabelle(Finder ziel) =>
            find.descendant(of: find.byWidget(tabelle), matching: ziel);
        final gekuerzt = m.gekuerzt(inTabelle(find.text(hinweis)).first).isNotEmpty;
        (gekuerzt ? kurz : ganz).add(hinweis);
        expect(
          inTabelle(tooltipMit(hinweis)),
          gekuerzt ? findsWidgets : findsNothing,
          reason: hinweis,
        );
      }
    }
    // Der Rechenweg beider Personen und die Anpassung aller drei Renten.
    expect(kurz, contains(allOf(startsWith('Markus Mustermann: 6 × '), contains('Petra'))));
    expect(kurz, contains(allOf(startsWith('gesetzliche Rente +'), contains('private Rente +'))));
    expect(ganz, isNotEmpty);
  });
}
