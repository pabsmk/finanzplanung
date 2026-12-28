// Eine Datei, die eine ältere Version der App zwischendurch verändert hat,
// rechnet und zeichnet hier ohne Fehler: Was auf gelöschte Einträge verweist,
// sagt das an seiner Stelle. Und eine Datei, in der nie eine der neuen Eingaben
// stand, ergibt dieselben Zahlen wie zuvor.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/steuererklaerungen_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Erklaerungsstand;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/datenpruefung_anbieter.dart';
import 'package:finanzplanung/ui/rente/rente_anbieter.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/beleg_aus_zahlung.dart' show Belegkennzeichen;
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungskarte.dart' show ratenabweichungszeile;
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/rueckweg_stand.dart';
import 'test_app.dart';
import 'vergleichshaushalte.dart' show fehlerwert, leseWerte;

/// Ein Betrag auf den Cent.
Matcher _cent(double wert) => closeTo(wert, 0.005);

/// Status, Text, Betrag im Monat und im Jahr je Leistung.
typedef _Zeilen = Map<Leistung, (Zuschussstatus, String, double?, double?)>;

/// Die Terminliste am 15.03.2027 für die Datei ohne neue Eingaben – so hat sie
/// auch die Fassung vor Vorauszahlungen und Bewilligungen gerechnet. Nur die
/// Einwendungsfrist nennt jetzt Jahr und Wohnung, weil die Datei mehrere
/// Abrechnungen und Wohnungen hat.
const _termineOhneNeues = [
  '2027-02-15 Abrechnung: Jahresabrechnung Kaltwasser',
  '2027-02-15 Abrechnung: Jahresabrechnung Gas Heizung',
  '2027-03-01 Rauchmelder prüfen',
  '2027-03-15 Hauptuntersuchung (TÜV) Auto',
  '2027-03-31 Kündigungsfrist: Fitnessstudio',
  '2027-03-31 Kündigungsfrist: Hausratversicherung',
  '2027-03-31 Kündigungsfrist: Internet & Festnetz',
  '2027-04-30 Kündigungsfrist: Mobilfunk Person 1',
  '2027-04-30 Sparziel: Renovierung Kinderzimmer',
  '2027-05-17 Kündigungsfrist: Strom',
  '2027-06-10 Ausgabe fällig: Vorauszahlung Einkommensteuer (275,00 €)',
  '2027-06-30 Abrechnung: Einkommensteuer 2026',
  '2027-06-30 Personalausweis Person 2 läuft ab',
  '2027-07-01 Beitrag fällig: Hausratversicherung (98,00 €)',
  '2027-07-01 Beitrag fällig: Privathaftpflicht (65,00 €)',
  '2027-07-01 Sparziel: Urlaub Sommer 2027',
  '2027-07-16 Nachbestellen: Heizöl Tank',
  '2027-07-16 Abrechnung: Jahresabrechnung Strom Haushalt',
  '2027-09-24 Abrechnung: Steuernachzahlung 2026',
  '2027-09-24 Steuerbescheid 2026 prüfen',
  '2027-09-30 Kündigungsfrist: Privathaftpflicht',
  '2027-09-30 Preisgarantie endet: Gas Einliegerwohnung',
  '2027-10-15 Einwendungsfrist Nebenkostenabrechnung 2025 – Wohnung',
  '2027-11-30 Kündigungsfrist: Kfz-Versicherung',
  '2027-12-01 Letzte Rate: 0%-Finanzierung Fernseher',
  '2027-12-31 Sparziel: Notgroschen auffüllen',
  '2027-12-31 Einnahme endet: Wohngeld',
  '2028-01-02 Beitrag fällig: Kfz-Versicherung (540,00 €)',
  '2028-03-01 Rauchmelder prüfen',
  '2028-07-31 Steuererklärung 2027 – Petra (Pflichtabgabe – Einkünfte ohne Lohn)',
  '2028-09-01 Letzte Rate: Küchenfinanzierung',
];

/// Die Terminliste am selben Tag nach dem Weg hin und zurück.
const _termineZurueck = [
  '2027-02-15 Abrechnung: Jahresabrechnung Kaltwasser',
  '2027-02-15 Abrechnung: Jahresabrechnung Gas Heizung',
  '2027-03-01 Rauchmelder prüfen',
  '2027-03-10 Steuervorauszahlung 2027 – Markus (50,00 €)',
  '2027-03-15 Hauptuntersuchung (TÜV) Auto',
  '2027-03-31 Kündigungsfrist: Fitnessstudio',
  '2027-03-31 Kündigungsfrist: Internet & Festnetz',
  '2027-04-01 Ausgabe fällig: Vorauszahlung Kirchensteuer (36,00 €)',
  '2027-04-30 Kündigungsfrist: Mobilfunk Person 1',
  '2027-04-30 Sparziel: Renovierung Kinderzimmer',
  '2027-05-17 Kündigungsfrist: Strom',
  '2027-06-01 Weiterantrag Kinderzuschlag – bewilligt bis 30.06.2027',
  '2027-06-10 Steuervorauszahlung 2027 – Petra (36,00 €)',
  '2027-06-30 Abrechnung: Einkommensteuer 2026',
  '2027-06-30 Personalausweis Person 2 läuft ab',
  '2027-06-30 Einnahme endet: Kinderzuschlag',
  '2027-07-01 Sparziel: Urlaub Sommer 2027',
  '2027-07-16 Nachbestellen: Heizöl Tank',
  '2027-07-16 Abrechnung: Jahresabrechnung Strom Haushalt',
  '2027-09-24 Abrechnung: Steuernachzahlung 2026',
  '2027-09-24 Steuerbescheid 2026 prüfen',
  '2027-09-30 Kündigungsfrist: Privathaftpflicht',
  '2027-09-30 Preisgarantie endet: Gas Einliegerwohnung',
  '2027-10-15 Einwendungsfrist Nebenkostenabrechnung 2025 – Wohnung',
  '2027-11-30 Kündigungsfrist: Kfz-Versicherung',
  '2027-12-01 Letzte Rate: 0%-Finanzierung Fernseher',
  '2027-12-31 Sparziel: Notgroschen auffüllen',
  '2028-01-01 Beitrag fällig: Privathaftpflicht (65,00 €)',
  '2028-01-02 Beitrag fällig: Kfz-Versicherung (540,00 €)',
  '2028-03-01 Rauchmelder prüfen',
  '2028-07-31 Steuererklärung 2027 – Petra (Pflichtabgabe – Einkünfte ohne Lohn)',
  '2028-09-01 Letzte Rate: Küchenfinanzierung',
];

/// Was seither dazugekommen ist, je hinter dem Termin, auf den es am selben Tag
/// oder davor folgt: erwartete Jahresrechnungen, endende Abrechnungsjahre und der
/// Zugang der Nebenkostenabrechnung.
const _neueTermine = [
  (
    nach: '2027-03-31 Kündigungsfrist: Internet & Festnetz',
    termin: '2027-03-31 Jahresrechnung erwartet: Kaltwasser',
  ),
  (
    nach: '2027-03-31 Jahresrechnung erwartet: Kaltwasser',
    termin: '2027-03-31 Jahresrechnung erwartet: Warmwasser',
  ),
  (
    nach: '2027-05-17 Kündigungsfrist: Strom',
    termin: '2027-05-31 Abrechnungsjahr endet: Strom Haushalt',
  ),
  (
    nach: '2027-12-31 Sparziel: Notgroschen auffüllen',
    termin: '2027-12-31 Nebenkostenabrechnung 2026 (Wohnung) muss zugehen bis',
  ),
];

const _neueArten = {
  Terminart.abrechnungszugang,
  Terminart.beschlussPruefen,
  Terminart.abrechnungsjahrEndet,
  Terminart.jahresrechnungErwartet,
};

/// Prüft, dass [liste] genau aus den Terminen [bisher] und den [_neueTermine]
/// besteht und nur diese zu den neuen Arten gehören.
void _pruefeTermine(Terminliste liste, List<String> bisher) {
  final alle = [...bisher];
  for (final (:nach, :termin) in _neueTermine) {
    alle.insert(alle.indexOf(nach) + 1, termin);
  }
  expect(_termine(liste), alle);
  expect(
    [
      for (final (i, t) in liste.termine.indexed)
        if (_neueArten.contains(t.eintrag.art)) _termine(liste)[i],
    ],
    [for (final n in _neueTermine) n.termin],
  );
  // Unter diesem Schlüssel stehen vorhandene Haken an der Einwendungsfrist: ohne
  // Kennung, mit dem Tag als Anlass – auch mit neuem Titel.
  expect(
    [
      for (final t in liste.termine)
        if (t.eintrag.art == Terminart.einwendungsfrist) t.eintrag.schluessel,
    ],
    [(art: Terminart.einwendungsfrist, kennung: '', anlass: '2027-10-15')],
  );
}

/// Spalten, die diese Version aufhebt, aber weder zeigt noch zum Rechnen
/// benutzt. Benutzt eine Version eine davon, entfällt sie hier.
const _ungenutzteSpalten = {
  'objekte': ['zahlung_vertrag_id', 'zahlung_ausgabe_id'],
  'nebenkosteneckdaten': [
    'verbrauchsanteil_heizung',
    'verbrauchsanteil_warmwasser',
    'verbrauch_geschaetzt',
    'kuerzung_nicht_nach_verbrauch',
    'kuerzung_nicht_fernablesbar',
    'kuerzung_ohne_information',
    'co2_menge_kg',
    'co2_kosten',
    'co2_anteil_genannt',
    'co2_stufe_genannt',
    'co2_grundlagen_genannt',
  ],
  'zaehler': [
    'verbrauchsprofil',
    'anteil_gleichmaessig',
    'vertrag_id',
    'ausgabe_id',
    'vertragsart',
    'co2_weitere_geraete',
    'co2_gewerblich',
    'einnahme_id',
    'richtung',
    'anzahl_zaehlwerke',
    'zaehlwerk_name',
    'zaehlwerk2_name',
    'zaehlwerk3_name',
    'stand_bei_beginn2',
    'stand_bei_beginn3',
    'hauptzaehler_id',
    'unterzaehler_art',
    'eichjahr',
    'eichung_bis',
  ],
  'zaehlerstaende': ['stand2', 'neuer_stand2', 'stand3', 'neuer_stand3'],
  'preisstaende': ['mitgeteilt_am'],
  'preisbestandteile': ['zaehlwerk', 'ohne_abzugszaehler'],
  'lieferungen': ['rechnung_am', 'co2_menge_kg', 'co2_kosten'],
  'zaehlerabrechnungen': [
    'rechnung_am',
    'erhalten_am',
    'zahlungsziel',
    'guthaben_verwendung',
    'co2_menge_kg',
    'co2_kosten',
    'anfangsstand2',
    'endstand2',
    'anfangsstand3',
    'endstand3',
  ],
  'abrechnungen': ['herkunft', 'herkunft_kennung', 'herkunft_betrag', 'herkunft_faellig_am'],
  'rentenangaben': ['gesetzliche_einnahme_id', 'betriebs_einnahme_id', 'private_einnahme_id'],
  'ausgaben': ['objekt_id'],
  'vertraege': ['objekt_id'],
};

/// Die Tage unter den [_ungenutzteSpalten].
const _tagesspalten = {
  'eichung_bis',
  'mitgeteilt_am',
  'rechnung_am',
  'erhalten_am',
  'zahlungsziel',
  'herkunft_faellig_am',
};

/// Schreibt in der [datei] in jede Zeile der [_ungenutzteSpalten] nichts oder,
/// wenn [gefuellt], einen Wert; ebenso in die beiden ungenutzten Einstellungen.
Future<void> _setzeUngenutzte(File datei, {required bool gefuellt}) =>
    rohzugriff(datei, (db) async {
      for (final MapEntry(key: tabelle, value: spalten) in _ungenutzteSpalten.entries) {
        final typen = {
          for (final s in await db.runSelect('PRAGMA table_info("$tabelle")', const []))
            s['name']: s['type'],
        };
        String wert(String spalte) => switch (typen[spalte]) {
              _ when !gefuellt => 'NULL',
              'TEXT' when _tagesspalten.contains(spalte) => "'2027-03-20'",
              'TEXT' => "'Angabe'",
              'INTEGER' => '1',
              'REAL' => '7.25',
              final typ => fail('$tabelle.$spalte hat den Typ $typ'),
            };
        final zeilen = await db.runUpdate(
          'UPDATE $tabelle SET ${[for (final s in spalten) '$s = ${wert(s)}'].join(', ')}',
          const [],
        );
        expect(zeilen, greaterThan(0), reason: tabelle);
      }
      expect(
        await db.runUpdate(
          'UPDATE einstellungen SET wert = ? '
          "WHERE schluessel IN ('heizung_monatsanteile', 'vorschlaege_ausgeblendet')",
          [gefuellt ? 'Angabe' : ''],
        ),
        2,
      );
    });

const _Zeilen _zuschuesseOhneNeues = {
  Leistung.wohngeld: (Zuschussstatus.nein, 'Einkommen zu hoch', 0.00, 0.00),
  Leistung.kindergeld: (Zuschussstatus.bezogen, 'in den Einnahmen erfasst', 259.00, 3108.00),
  Leistung.kinderzuschlag: (Zuschussstatus.nein, 'Einkommen zu hoch', 0.00, 0.00),
  Leistung.bildungTeilhabe: (Zuschussstatus.nein, 'nur mit Wohngeld/KiZ', null, null),
  Leistung.riester: (Zuschussstatus.moeglich, 'möglich – Vertrag nötig', 39.58, 475.00),
  Leistung.sparzulage: (Zuschussstatus.moeglich, 'möglich', null, 123.00),
  Leistung.wohnungsbaupraemie: (Zuschussstatus.moeglich, 'möglich', 11.67, 140.00),
  Leistung.entlastungsbetrag: (Zuschussstatus.entfaellt, '–', null, 0.00),
  Leistung.grundsicherung: (Zuschussstatus.nein, 'Bedarf gedeckt', 0.00, 0.00),
  Leistung.grundrentenzuschlag: (Zuschussstatus.automatisch, 'automatisch', null, null),
  Leistung.rundfunkbeitrag: (Zuschussstatus.nein, 'nur bei Sozialleistungen', null, null),
  Leistung.heizungstausch: (Zuschussstatus.entfaellt, '–', null, null),
  Leistung.sanierung: (Zuschussstatus.entfaellt, '–', null, null),
  Leistung.sozialtarife: (Zuschussstatus.entfaellt, '–', null, null),
};

const _Zeilen _zuschuesseZurueck = {
  Leistung.wohngeld: (Zuschussstatus.bezogen, 'bewilligt bis 31.12.2027', 180.00, null),
  Leistung.kindergeld: (Zuschussstatus.bezogen, 'in den Einnahmen erfasst', 259.00, 3108.00),
  Leistung.kinderzuschlag: (Zuschussstatus.bezogen, 'bewilligt bis 30.06.2027', 210.00, null),
  Leistung.bildungTeilhabe: (Zuschussstatus.moeglich, 'möglich', null, null),
  Leistung.riester: (Zuschussstatus.moeglich, 'möglich – Vertrag nötig', 39.58, 475.00),
  Leistung.sparzulage: (Zuschussstatus.moeglich, 'möglich', null, 123.00),
  Leistung.wohnungsbaupraemie: (Zuschussstatus.moeglich, 'möglich', 11.67, 140.00),
  Leistung.entlastungsbetrag: (Zuschussstatus.entfaellt, '–', null, 0.00),
  Leistung.grundsicherung: (Zuschussstatus.nein, 'Bedarf gedeckt', 0.00, 0.00),
  Leistung.grundrentenzuschlag: (Zuschussstatus.automatisch, 'automatisch', null, null),
  Leistung.rundfunkbeitrag: (Zuschussstatus.nein, 'nur bei Sozialleistungen', null, null),
  Leistung.heizungstausch: (Zuschussstatus.entfaellt, '–', null, null),
  Leistung.sanierung: (Zuschussstatus.entfaellt, '–', null, null),
  Leistung.sozialtarife: (Zuschussstatus.moeglich, 'vor Ort prüfen', null, null),
};

/// Der Tag und die Bezeichnung jedes Termins.
List<String> _termine(Terminliste liste) => [
      for (final t in liste.termine)
        '${t.datum.toIso8601String().substring(0, 10)} ${t.eintrag.bezeichnung}',
    ];

void _pruefeZuschuesse(Zuschusspruefung pruefung, _Zeilen soll) {
  Matcher? betrag(double? wert) => wert == null ? isNull : _cent(wert);
  expect([for (final z in pruefung.zeilen) z.leistung], [...soll.keys]);
  for (final z in pruefung.zeilen) {
    final (status, text, monat, jahr) = soll[z.leistung]!;
    final wo = z.leistung.name;
    expect((z.status, z.text), (status, text), reason: wo);
    expect(z.monat, betrag(monat), reason: wo);
    expect(z.jahr, betrag(jahr), reason: wo);
  }
}

/// Der Tag, an dem Markus seine Erklärung für 2027 abgibt.
final _abgabetag = DateTime.utc(2028, 6, 1);

/// Der erste fertige Wert; ein Fehler des Anbieters lässt den Test scheitern.
Future<T> _wert<T>(
  ProviderContainer container,
  ProviderListenable<AsyncValue<T>> anbieter,
) async {
  final fertig = Completer<AsyncValue<T>>();
  final abo = container.listen<AsyncValue<T>>(anbieter, (_, w) {
    if (!fertig.isCompleted && (w.hasError || (w.hasValue && !w.isLoading))) {
      fertig.complete(w);
    }
  }, fireImmediately: true);
  addTearDown(abo.close);
  final w = await fertig.future.timeout(
    const Duration(seconds: 30),
    onTimeout: () => fail('$anbieter lädt noch'),
  );
  expect(w.error, isNull, reason: '$anbieter');
  return w.requireValue;
}

void main() {
  // Vorbereiten und Prüfen öffnen dieselbe Datei nacheinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Beide Stände entstehen einmal; jeder Test bekommt eine eigene Kopie.
  late Directory vorrat;
  late File hinUndZurueck;
  late File ohneNeues;
  late Rueckwegnummern nummern;
  setUpAll(() async {
    vorrat = Directory.systemTemp.createTempSync('rueckweg_vorrat');
    hinUndZurueck = vorlageIn(Directory('${vorrat.path}/zurueck')..createSync());
    nummern = await trageEin(hinUndZurueck);
    await vorversion(hinUndZurueck, nummern);
    ohneNeues = vorlageIn(Directory('${vorrat.path}/ohne')..createSync());
    await ohneNeueEingaben(ohneNeues);
  });
  tearDownAll(() => vorrat.deleteSync(recursive: true));

  late Directory ordner;
  setUp(() => ordner = Directory.systemTemp.createTempSync('rueckweg_anbieter_test'));
  tearDown(() => ordner.deleteSync(recursive: true));

  File kopie(File stand) => stand.copySync('${ordner.path}/finanzplanung.sqlite');

  /// Trägt in die [datei] ein, was die Vorversion bei einer Abgabe für Markus
  /// festhält: ihre Schätzung kennt keine Vorauszahlungen.
  Future<void> gibAb(File datei) async {
    final db = AppDatenbank(NativeDatabase(datei), uhr: () => _abgabetag);
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(_abgabetag),
      ],
    );
    try {
      final rahmen = await _wert(container, jahresrahmenProvider(2027));
      await SteuererklaerungenRepository(db).abgabeEintragen(
        rahmen,
        person: Belegperson.person1,
        am: _abgabetag,
        beratung: false,
        // So rechnet die Vorversion mit derselben Datei.
        schaetzung: Schaetzungskern(
          am: _abgabetag,
          ergebnis: -7967.90,
          zve: 40485,
          einkommensteuer: 7310,
          soli: 0,
          kirchensteuer: 657.90,
          abgeltungsteuer: 0,
          bereitsGezahlt: 0,
          vorlaeufig: true,
        ),
      );
    } finally {
      container.dispose();
      await db.close();
    }
  }

  /// Schließt in der [datei] das Jahr 2026 ab; danach ist 2027 das Planjahr.
  Future<void> schliesseJahrAb(File datei) => neueVersion(datei, (db) async {
        await JahresabschlussRepository(db, archivkopie: (_) async => null).jahrAbschliessen(
          werte: JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 60000,
            ausgaben: 55000,
            gesamtvermoegen: 80000,
            schulden: 20000,
            abgeschlossenAm: Value(rueckwegHeute),
          ),
          anfangssaldo: 5000,
          steuerErwartung: const Steuererwartung(
            personenDerForm: [Belegperson.gemeinsam],
            personen: [Belegperson.gemeinsam],
            sicher: true,
          ),
        );
      });

  group('Anbieter', () {
    late AppDatenbank db;
    late ProviderContainer container;

    void oeffne(File datei, {DateTime? stichtag}) {
      final heute = stichtag ?? rueckwegHeute;
      db = AppDatenbank(NativeDatabase(datei), uhr: () => heute);
      // Ohne Wiederholung: Ein Fehler soll gleich dastehen.
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(heute),
        ],
      );
    }

    Future<void> schliesse() async {
      container.dispose();
      await db.close();
    }

    Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) => _wert(container, anbieter);

    group('nach dem Weg hin und zurück', () {
      setUp(() => oeffne(kopie(hinUndZurueck)));
      tearDown(schliesse);

      test('die Steuer 2026 rechnet mit den Belegen, die geblieben sind', () async {
        final s = (await wert(steueruebersichtFuerProvider(2026))).schaetzung;
        expect(s.zuVersteuerndesEinkommen, _cent(49202.44));
        expect(s.steuerGesamt, _cent(5254.79));
        expect(s.bereitsGezahlt, _cent(9523));
        expect(s.erstattung, _cent(4330.72));
        expect(s.belege.belege, hasLength(22));
      });

      test('die Steuer 2027 rechnet die Vorauszahlungen beider Personen an', () async {
        final s = (await wert(steueruebersichtFuerProvider(2027))).schaetzung;
        expect(s.zuVersteuerndesEinkommen, _cent(52349.56));
        expect(s.steuerGesamt, _cent(7967.90));
        // Markus 275 und 50 Euro, Petra 36 Euro.
        expect(s.bereitsGezahlt, _cent(361));
        expect(s.erstattung, _cent(-7606.90));
        expect([for (final e in s.erklaerungen) e.bereitsGezahlt], [_cent(325), _cent(36)]);
        expect([for (final e in s.erklaerungen) e.erstattung], [_cent(-7642.90), _cent(36)]);
        expect(s.belege.belege, hasLength(2));
      });

      test('die Vorauszahlungen nennen die gelöschten Ausgaben', () async {
        final karte = await wert(ratenkarteProvider(2027));
        expect(
          [
            for (final z in karte.zeilen)
              (z.rate.person, z.rate.ausgabeId, z.ausgabe, z.ausgabeFehlt, z.stand),
          ],
          [
            (Belegperson.person1, nummern.ausgabe, null, true, Ratenstand.bezahlt),
            (Belegperson.person1, null, null, false, Ratenstand.ueberfaellig),
            (Belegperson.person2, nummern.ausgabekette.last, null, true, Ratenstand.offen),
          ],
        );
        expect(karte.summe, _cent(361));
        expect(karte.bezahlt, _cent(275));
        expect((await wert(ratenkarteProvider(2026))).zeilen, isEmpty);

        final grundlage = await wert(ratengrundlageProvider(2027));
        expect(grundlage.raten, hasLength(3));
        expect(
          [for (final l in await wert(vorauszahlungslagenProvider)) l.bezeichnung],
          [
            'Steuervorauszahlung 2027 – Markus (275,00\u00A0€)',
            'Steuervorauszahlung 2027 – Markus (50,00\u00A0€)',
            'Steuervorauszahlung 2027 – Petra (36,00\u00A0€)',
          ],
        );
      });

      test('die Belege ohne Quelle stehen wie von Hand erfasst da', () async {
        final quellen = await wert(belegquellenProvider);
        expect(
          {
            for (final b in quellen.alle)
              if (quellen.quelleZuBeleg[b.id] case final q?) b.beschreibung: q.id,
          },
          {'Rundfunk': nummern.erstattung, 'Kfz-Haftpflicht': nummern.eingang},
        );
        expect(quellen.belegZuBuchung.keys, [nummern.erstattung]);
        expect(quellen.belegZuZahlung.keys, [nummern.eingang]);
        // Die übrigen sind noch da.
        expect(
          [for (final b in quellen.alle) b.beschreibung],
          containsAll([
            'Apotheke',
            'Hausrat',
            'Fachbuch',
            'Hausrat Vorjahr',
            'Drogerie',
            'Privathaftpflicht',
          ]),
        );
      });

      test('die Bewilligungen nennen die gelöschten Einnahmen', () async {
        final u = await wert(bewilligungsuebersichtProvider);
        expect(u.einnahmefehler, isNull);
        final zeilen = {for (final z in u.zeilen) z.bewilligung.id: z};
        expect(zeilen.keys, unorderedEquals([1, 2, nummern.bewilligung]));
        expect(zeilen[1]!.einnahme, isA<EinnahmeWeg>());
        expect(zeilen[2]!.einnahme, isA<KeineEinnahme>());
        expect(zeilen[nummern.bewilligung]!.einnahme, isA<EinnahmeWeg>());
        expect([for (final z in zeilen.values) z.hinweise], everyElement(isEmpty));
        expect(zeilen[1]!.abgehakt, isTrue);
        expect(
          (zeilen[1]!.lage, zeilen[2]!.lage, zeilen[nummern.bewilligung]!.lage),
          (Bewilligungslage.laeuft, Bewilligungslage.beantragt, Bewilligungslage.laeuft),
        );
      });

      test('die Zuschüsse zeigen beide Leistungen weiter als bewilligt', () async {
        final p = (await wert(zuschussuebersichtProvider)).pruefung;
        _pruefeZuschuesse(p, _zuschuesseZurueck);
        expect(p.zusaetzlichMoeglich, _cent(51.25));
      });

      test('die Rente rechnet und fragt nach, wo eine Angabe zu prüfen ist', () async {
        final u = await wert(rentenuebersichtProvider);
        final (p1, p2) = (u.planung.person1, u.planung.person2);
        expect(p1.renteNetto, _cent(2079.17));
        expect(p1.luecke, _cent(320.83));
        // Petra hat „keine Kinder“ behalten und zahlt den Zuschlag in der Pflege.
        expect(p2.pflegeversicherung, _cent(-54.03));
        expect(p2.renteNetto, _cent(1245.29));
        expect(p2.luecke, _cent(54.71));
        expect(u.kinderangabePruefen, ['Person 2']);
        expect(u.kinderangabeFehlt, isEmpty);
      });

      test('die Termine sind vollständig', () async {
        final liste = await wert(terminlisteProvider);
        _pruefeTermine(liste, _termineZurueck);
        expect(container.read(fehlendeTerminartenProvider), isEmpty);
        await wert(vormerktermineProvider);
        await wert(erinnerungstermineProvider);

        final haken = (await wert(erledigteTermineProvider))
            .singleWhere((e) => e.art == 'weiterantrag');
        expect((haken.kennung, haken.notiz), ('1', 'Formular liegt bereit'));
      });

      test('die Startseite rechnet', () async {
        // Wie in der App hören Terminliste und Startseite zugleich zu.
        await wert(terminlisteProvider);
        final d = await wert(dashboardProvider);
        // Das Planjahr der Datei ist 2026, und dafür liegt der Bescheid vor.
        expect(d.steuer?.steuerjahr, 2026);
        expect(d.steuer?.ergebnis, _cent(-312.45));
        expect(d.zuschuesse, _cent(51.25));
        expect((d.hinweise.termineDringend, d.postenUeberfaellig), (10, 2));
      });
    });

    group('nach Eingaben der Vorversion, die mit den neuen Angaben zusammenhängen', () {
      tearDown(schliesse);

      test('eine Abgabe ohne Vorauszahlungen bleibt festgehalten, wie sie war', () async {
        final datei = kopie(hinUndZurueck);
        await gibAb(datei);
        oeffne(datei, stichtag: DateTime.utc(2028, 6, 2));

        final [markus, petra] = (await wert(erklaerungsjahrProvider(2027))).lagen;
        expect((markus.stand, petra.stand), (Erklaerungsstand.abgegeben, Erklaerungsstand.offen));
        expect(markus.festgehalten!.ergebnis, _cent(-7967.90));
        expect(markus.festgehalten!.bereitsGezahlt, 0);
        expect(markus.erwartetesErgebnis, _cent(-7967.90));
        // Die laufende Schätzung zählt die bezahlte Rate; die offene fällt nach
        // dem Jahresende weg.
        expect(markus.schaetzung.bereitsGezahlt, _cent(275));
        expect(markus.schaetzung.erstattung, _cent(-7692.90));
        expect(
          [for (final z in (await wert(ratenkarteProvider(2027))).zeilen) z.stand],
          [Ratenstand.bezahlt, Ratenstand.ueberfaellig, Ratenstand.ueberfaellig],
        );
        expect(ratenabweichungszeile(markus), isNull);

        await SteuererklaerungenRepository(db).bescheidEintragen(
          await wert(jahresrahmenProvider(2027)),
          person: Belegperson.person1,
          bescheid: Bescheidangaben(vom: DateTime.utc(2028, 6, 2), ergebnis: -7692.90),
          posten: const KeinPosten(),
        );
        await schliesse();
        oeffne(datei, stichtag: DateTime.utc(2028, 6, 2));
        final danach = (await wert(erklaerungsjahrProvider(2027))).lagen.first;
        expect(danach.festgehalten!.ergebnis, _cent(-7967.90));
        expect(
          ratenabweichungszeile(danach),
          'Die festgehaltene Schätzung enthält 0,00\u00A0€ bereits gezahlte Steuer, '
          'nach heutigem Stand sind es 275,00\u00A0€.',
        );
      });

      test('nach dem Jahresabschluss rechnen die Zuschüsse für 2027, und die geprüfte '
          'Mietenstufe bleibt geprüft', () async {
        final datei = kopie(hinUndZurueck);
        await schliesseJahrAb(datei);
        oeffne(datei);

        final u = await wert(zuschussuebersichtProvider);
        expect(u.pruefung.regeln.jahr, 2027);
        expect(u.pruefung.zusaetzlichMoeglich, _cent(5.83));
        final zeilen = {for (final z in u.pruefung.zeilen) z.leistung: z};
        final wohngeld = zeilen[Leistung.wohngeld]!;
        expect((wohngeld.text, wohngeld.monat), ('bewilligt bis 31.12.2027', 180.0));
        final kinderzuschlag = zeilen[Leistung.kinderzuschlag]!;
        expect((kinderzuschlag.text, kinderzuschlag.monat), ('bewilligt bis 30.06.2027', 210.0));
        final riester = zeilen[Leistung.riester]!;
        expect(riester.monat, isNull);
        expect(riester.jahr, _cent(840));
        _pruefeTermine(await wert(terminlisteProvider), _termineZurueck);

        expect(u.wohngeldpruefung, isNull);
        await db.setzeEinstellung(Einstellung.wohngeldGeprueftAb, '');
        // Ohne den Merker käme die Nachfrage – er hat den Weg also überstanden.
        final frisch = ProviderContainer(retry: (_, _) => null, overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(rueckwegHeute),
        ]);
        addTearDown(frisch.dispose);
        expect(
          (await _wert(frisch, zuschussuebersichtProvider)).wohngeldpruefung,
          (mietenstufe: 'III', freibetrag: false),
        );
      });
    });

    // Die Zahlen stammen aus der Fassung, die Vorauszahlungen, Bewilligungen und
    // Belege mit Quelle noch nicht kannte, gerechnet mit derselben Datei.
    group('ohne eine der neuen Eingaben', () {
      setUp(() => oeffne(kopie(ohneNeues)));
      tearDown(schliesse);

      test('rechnet die Steuer wie zuvor', () async {
        final s26 = (await wert(steueruebersichtFuerProvider(2026))).schaetzung;
        expect(s26.zuVersteuerndesEinkommen, _cent(49363.48));
        expect(s26.erklaerungen.single.festzusetzendeSteuer, _cent(4944));
        expect(s26.erklaerungen.single.kirchensteuer, _cent(355.90));
        expect(s26.steuerGesamt, _cent(5299.90));
        expect(s26.bereitsGezahlt, _cent(9523));
        expect(s26.erstattung, _cent(4285.61));

        final s27 = (await wert(steueruebersichtFuerProvider(2027))).schaetzung;
        final [p1, p2] = s27.erklaerungen;
        expect(p1.zuVersteuerndesEinkommen, _cent(40534));
        expect(p1.festzusetzendeSteuer, _cent(7325));
        expect(p1.kirchensteuer, _cent(659.25));
        expect(p2.zuVersteuerndesEinkommen, _cent(12003.56));
        expect(p2.festzusetzendeSteuer, 0);
        expect(s27.bereitsGezahlt, 0);
        expect(s27.erstattung, _cent(-7984.25));
      });

      test('rechnet die Rente wie zuvor', () async {
        final p = (await wert(rentenuebersichtProvider)).planung;
        expect(p.person1.krankenversicherung, _cent(-170.63));
        expect(p.person1.pflegeversicherung, _cent(-70.20));
        expect(p.person1.renteNetto, _cent(2079.17));
        expect(p.person1.luecke, _cent(320.83));
        expect(p.person1.kapitalbedarf, _cent(67655.49));
        expect(p.person1.sparrate, _cent(230.45));
        expect(p.person2.krankenversicherung, _cent(-112.56));
        expect(p.person2.pflegeversicherung, _cent(-46.31));
        expect(p.person2.renteNetto, _cent(1253.01));
        expect(p.person2.luecke, _cent(46.99));
        expect(p.person2.kapitalbedarf, _cent(9073.26));
        expect(p.person2.sparrate, isNull);
      });

      test('rechnet die Zuschüsse 2026 wie zuvor', () async {
        final p = (await wert(zuschussuebersichtProvider)).pruefung;
        // Beträge und Status sind gleich; beim Kindergeld hieß der Text zuvor
        // „wird bezogen“.
        _pruefeZuschuesse(p, _zuschuesseOhneNeues);
        expect(p.zusaetzlichMoeglich, _cent(51.25));
        expect(p.gesamteinkommen, _cent(5899.60));
      });

      test('zeigt dieselben Termine wie zuvor', () async {
        _pruefeTermine(await wert(terminlisteProvider), _termineOhneNeues);
        expect(container.read(fehlendeTerminartenProvider), isEmpty);
      });
    });
  });

  test('was in den ungenutzten Spalten und Einstellungen steht, ändert keinen Wert', () async {
    Future<Map<String, Object?>> werte(String name, {bool? gefuellt}) async {
      final datei = vorlageIn(Directory('${ordner.path}/$name')..createSync());
      if (gefuellt != null) await _setzeUngenutzte(datei, gefuellt: gefuellt);
      final db = AppDatenbank(NativeDatabase(datei), uhr: rueckwegUhr);
      try {
        return await leseWerte(db, rueckwegHeute, beiFehler: (b, f) => fail('$b: $f'));
      } finally {
        await db.close();
      }
    }

    final vorlage = await werte('vorlage');
    expect(vorlage, isNotEmpty);
    expect(vorlage.values, isNot(contains(fehlerwert)));
    expect(await werte('leer', gefuellt: false), vorlage);
    expect(await werte('gefuellt', gefuellt: true), vorlage);
  });

  group('Bildschirme nach dem Weg hin und zurück', () {
    /// Zeichnet die App mit dem Stand, den [vorher] noch ändern darf. Listen
    /// bauen nur, was ins Fenster passt; mit großer [hoehe] ist es jede Zeile.
    Future<void> starte(
      WidgetTester tester, {
      double hoehe = 960,
      DateTime? stichtag,
      Future<void> Function(File datei)? vorher,
    }) async {
      final heute = stichtag ?? rueckwegHeute;
      DateTime uhr() => DateTime(heute.year, heute.month, heute.day, 10);
      tester.view.physicalSize = Size(1440, hoehe);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = (await tester.runAsync(() async {
        final datei = kopie(hinUndZurueck);
        await vorher?.call(datei);
        final db = AppDatenbank(NativeDatabase(datei), uhr: uhr);
        await db.customSelect('SELECT 1').get();
        return db;
      }))!;
      addTearDown(() async {
        if (find.byType(FinanzplanungApp, skipOffstage: false).evaluate().isNotEmpty) {
          await beendeApp(tester);
        }
        await db.close();
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          datenbankProvider.overrideWithValue(db),
          speicherortdienstProvider.overrideWithValue(Speicherortdienst(
            standardordner: () async => testDatenordner,
            umgebung: const {},
            uhr: uhr,
          )),
          stichtagProvider.overrideWithValue(heute),
          uhrProvider.overrideWithValue(uhr),
          aktualisierungsdienstProvider.overrideWithValue(TestAktualisierung()),
          updateablageProvider.overrideWithValue(
            Speicherablage(const Updatemerker(automatisch: false)),
          ),
          sicherungsdienstProvider.overrideWithValue(TestSicherung(uhr: uhr)),
          datenpruefungBeimStartProvider.overrideWithValue(false),
        ],
        child: const FinanzplanungApp(),
      ));
      await tester.pumpAndSettle();
    }

    /// Kein Fehler beim Zeichnen, kein rotes Band, nichts Unlesbares und nichts,
    /// das noch lädt.
    void ohneFehler(WidgetTester tester, String wo) {
      expect(tester.takeException(), isNull, reason: wo);
      expect(find.byType(ErrorWidget), findsNothing, reason: wo);
      expect(
        [
          for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband)))
            if (b.typ == StatusTyp.kritisch) b.text,
        ],
        isEmpty,
        reason: wo,
      );
      expect(
        find.textContaining(RegExp(
          'nicht lesen|nicht geladen|nicht lesbar|nicht berechne|Exception|Bad state',
        )),
        findsNothing,
        reason: wo,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: wo);
    }

    Future<void> tippe(WidgetTester tester, Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await tester.pumpAndSettle();
    }

    Future<void> zeige(WidgetTester tester, Modul modul) => tippe(
          tester,
          find.descendant(of: find.byType(Seitenleiste), matching: find.text(modul.titel)),
        );

    testWidgets('Startseite', (tester) async {
      await starte(tester);
      expect(find.text('Nächste Termine'), findsOneWidget);
      expect(find.text('Steuervorauszahlung 2027 – Markus (50,00\u00A0€)'), findsOneWidget);
      ohneFehler(tester, 'Startseite');
      await beendeApp(tester);
    });

    testWidgets('Steuer mit Übersicht und Belegen in beiden Jahren', (tester) async {
      await starte(tester);
      await zeige(tester, Modul.steuer);
      ohneFehler(tester, 'Übersicht 2026');
      expect(find.text('Vorauszahlungen ans Finanzamt 2026'), findsOneWidget);

      await tippe(tester, find.widgetWithText(AuswahlChip, 'Belege'));
      ohneFehler(tester, 'Belege 2026');
      expect(find.text('aus dem Haushaltsbuch'), findsOneWidget);
      expect(find.text('aus einer Vertragszahlung'), findsOneWidget);
      // Die Buchung zu diesem Beleg ist gelöscht: Es bleibt nur seine Notiz.
      expect(find.text('Drogerie'), findsOneWidget);
      expect(find.text('Kassenbon'), findsOneWidget);

      await tippe(tester, find.byTooltip('Weiter'));
      ohneFehler(tester, 'Belege 2027');
      expect(find.text('Apotheke'), findsOneWidget);
      expect(find.text('Hausrat'), findsOneWidget);
      expect(find.textContaining('aus dem Haushaltsbuch'), findsNothing);
      expect(find.textContaining('aus einer Vertragszahlung'), findsNothing);

      await tippe(tester, find.widgetWithText(AuswahlChip, 'Übersicht'));
      ohneFehler(tester, 'Übersicht 2027');
      expect(find.text('Zugeordnete Ausgabe gibt es nicht mehr'), findsNWidgets(2));
      expect(find.text('Neu zuordnen …'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('Steuer 2027 nach einer Abgabe ohne Vorauszahlungen', (tester) async {
      await starte(tester, stichtag: DateTime.utc(2028, 6, 2), vorher: gibAb);
      await zeige(tester, Modul.steuer);
      await tippe(tester, find.byTooltip('Weiter'));
      ohneFehler(tester, 'Übersicht 2027');
      expect(
        find.textContaining('Schätzung bei Abgabe: Nachzahlung 7.967,90\u00A0€'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('Zuschüsse nach dem Jahresabschluss', (tester) async {
      await starte(tester, vorher: schliesseJahrAb);
      await zeige(tester, Modul.zuschuesse);
      ohneFehler(tester, 'Zuschüsse 2027');
      expect(find.text('Stimmt so'), findsNothing);
      expect(find.text('Die verknüpfte Einnahme gibt es nicht mehr.'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('Zuschüsse', (tester) async {
      await starte(tester);
      await zeige(tester, Modul.zuschuesse);
      ohneFehler(tester, 'Zuschüsse');
      expect(find.text('Die verknüpfte Einnahme gibt es nicht mehr.'), findsNWidgets(2));
      expect(find.text('Neuer Antrag: als erledigt abgehakt.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Termine mit Liste und Verlauf', (tester) async {
      await starte(tester, hoehe: 6000);
      await zeige(tester, Modul.termine);
      ohneFehler(tester, 'Liste');
      final tabelle = find.byWidgetPredicate((w) => w is Datentabelle);
      for (final zeile in _termineZurueck) {
        final titel = zeile.substring('2027-02-15 '.length);
        // Den Rauchmelder gibt es in zwei Jahren.
        final anzahl = _termineZurueck.where((z) => z.endsWith(' $titel')).length;
        expect(
          find.descendant(of: tabelle, matching: find.text(titel)),
          findsNWidgets(anzahl),
          reason: titel,
        );
      }

      await tippe(tester, find.widgetWithText(AuswahlChip, 'Erledigt'));
      ohneFehler(tester, 'Verlauf');
      expect(find.text('Weiterantrag Wohngeld'), findsOneWidget);
      expect(find.text('Bewilligung gelöscht'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Haushaltsbuch in beiden Jahren', (tester) async {
      await starte(tester, hoehe: 6000);
      await zeige(tester, Modul.haushaltsbuch);
      await tippe(tester, find.widgetWithText(AuswahlChip, 'Ganzes Jahr'));
      ohneFehler(tester, 'Haushaltsbuch 2027');
      expect(find.text('Praxisgebühr'), findsOneWidget);
      expect(find.byType(Belegkennzeichen), findsNothing);

      await tippe(tester, find.byTooltip('Zurück'));
      ohneFehler(tester, 'Haushaltsbuch 2026');
      // Nur die Buchung, die jetzt eine Erstattung ist, hat ihren Beleg noch.
      await tester.enterText(find.byType(TextField).first, 'Rundfunkbeitrag');
      await tester.pumpAndSettle();
      expect(find.byType(Belegkennzeichen), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Geburtstagsgeschenk');
      await tester.pumpAndSettle();
      expect(find.text('Geburtstagsgeschenk'), findsNWidgets(3));
      expect(find.byType(Belegkennzeichen), findsNothing);
      ohneFehler(tester, 'Haushaltsbuch 2026, gefiltert');
      await beendeApp(tester);
    });

    testWidgets('Zahlungsliste eines Vertrags', (tester) async {
      await starte(tester);
      await zeige(tester, Modul.vertraege);
      ohneFehler(tester, 'Verträge');
      expect(find.text('Hausratversicherung'), findsNothing);
      await tippe(tester, find.text('Kfz-Versicherung'));
      ohneFehler(tester, 'Kfz-Versicherung');
      // Die Zahlung ist jetzt ein Eingang und hat ihren Beleg behalten.
      final eingang = find.widgetWithText(StatusChip, 'Eingang');
      expect(eingang, findsOneWidget);
      expect(
        find.ancestor(
          of: eingang,
          matching: find.byWidgetPredicate(
            (w) => w is Tooltip && (w.message ?? '').contains('540,00\u00A0€'),
          ),
        ),
        findsOneWidget,
      );
      await beendeApp(tester);
    });
  });
}
