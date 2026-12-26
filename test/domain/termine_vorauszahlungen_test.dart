import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Steuerform;
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart' show Vorauszahlungslage;
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';
import '../ui/steuerumgebung.dart';
import 'terminlauf.dart';

/// Bis wohin ein Termin kommt: nur bis zu den rohen Terminen (er ist abgehakt),
/// bis zu den Erinnerungen (die Liste zeigt je Reihe nur das nächste Vorkommen)
/// oder bis in die Liste.
enum _Stufe { roh, erinnerung, liste }

/// Ein erwarteter Termin: Tag, Bezeichnung, Art, Kennung, Anlass, Bereich,
/// Dringlichkeit, die kleinste Vorschau in Monaten, in der er vorkommt, und
/// seine Stufe.
typedef _Zeile = (
  DateTime,
  String,
  Terminart,
  String?,
  String?,
  String,
  Dringlichkeit,
  int,
  _Stufe,
);

/// Ein Termin, wie ihn eine der drei Listen zeigt.
typedef _Gezeigt = (DateTime, String, Terminart?, String?, String?, String, Dringlichkeit);

typedef _Listen = ({Terminliste roh, Terminliste erinnerung, Terminliste liste});

const _vorschauen = [3, 12];

const _roh = _Stufe.roh;
const _erinnerung = _Stufe.erinnerung;
const _liste = _Stufe.liste;
const _ueberfaellig = Dringlichkeit.ueberfaellig;
const _dringend = Dringlichkeit.dringend;
const _bald = Dringlichkeit.bald;
const _geplant = Dringlichkeit.geplant;

/// Der reiche Datenstand. Alle Nummern stehen fest, weil sie in den Kennungen
/// der Termine wiederkehren.
Future<void> _fuelle(Steuerumgebung u) async {
  final db = u.db;
  await u.namen();
  await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');

  Future<void> ausgabe(
    int id,
    String bezeichnung,
    double betrag,
    String intervall,
    DateTime beginn, {
    DateTime? ende,
    String kategorie = 'Versicherungen',
  }) =>
      db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            id: Value(id),
            bezeichnung: bezeichnung,
            kategorie: kategorie,
            art: 'Fix',
            betrag: betrag,
            intervall: intervall,
            beginn: Value(beginn),
            ende: Value(ende),
          ));
  Future<void> einnahme(
    int id,
    String bezeichnung,
    double betrag,
    String intervall,
    DateTime beginn, {
    DateTime? ende,
    String kategorie = 'Kindergeld & Zuschüsse',
  }) =>
      db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            id: Value(id),
            bezeichnung: bezeichnung,
            kategorie: kategorie,
            betrag: betrag,
            intervall: intervall,
            beginn: Value(beginn),
            ende: Value(ende),
          ));

  const steuern = 'Steuern & Abgaben';
  await ausgabe(1, 'Vorauszahlung Finanzamt', 275, 'vierteljährlich', tag(2027, 2, 15),
      kategorie: steuern);
  await ausgabe(2, 'Grundsteuer', 212.4, 'halbjährlich', tag(2026, 1, 15), kategorie: steuern);
  await ausgabe(3, 'Kfz-Steuer', 148, 'jährlich', tag(2025, 7, 20), kategorie: steuern);
  await ausgabe(4, 'Miete', 890, 'monatlich', tag(2025, 1, 1), kategorie: 'Wohnen');
  await ausgabe(5, 'Musikschule', 135.5, 'vierteljährlich', tag(2026, 3, 31),
      ende: tag(2027, 9, 30), kategorie: 'Freizeit');
  // Eine geteilte Ausgabe: zwei Glieder, die aneinander anschließen.
  await ausgabe(6, 'Garagenmiete', 180, 'vierteljährlich', tag(2026, 1, 1),
      ende: tag(2027, 6, 30), kategorie: 'Wohnen');
  await ausgabe(7, 'Garagenmiete', 195, 'vierteljährlich', tag(2027, 7, 1), kategorie: 'Wohnen');
  // Zwei Ausgaben, die zufällig gleich heißen, beide mit neuem Betrag ab Juli.
  await ausgabe(8, 'Unfallversicherung', 64.2, 'halbjährlich', tag(2026, 2, 1));
  await ausgabe(9, 'Unfallversicherung', 71.9, 'halbjährlich', tag(2026, 2, 1));
  for (final (id, betrag) in [(8, 66.8), (9, 74.1)]) {
    await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
          ausgabeId: id,
          gueltigAb: tag(2027, 7, 1),
          betrag: betrag,
        ));
  }

  await einnahme(1, 'Gehalt', 3100, 'monatlich', tag(2024, 1, 1), kategorie: 'Gehalt');
  await einnahme(2, 'Wohngeld', 240, 'monatlich', tag(2026, 7, 1), ende: tag(2027, 6, 30));
  // Dasselbe als geteilte Einnahme: neuer Betrag ab Januar, gleiches Ende.
  await einnahme(3, 'Wohngeld Einliegerwohnung', 180, 'monatlich', tag(2026, 7, 1),
      ende: tag(2026, 12, 31));
  await einnahme(4, 'Wohngeld Einliegerwohnung', 195, 'monatlich', tag(2027, 1, 1),
      ende: tag(2027, 6, 30));
  await einnahme(5, 'Bonus', 900, 'jährlich', tag(2025, 12, 15), kategorie: 'Gehalt');

  Future<void> einmalig(int id, String name, DateTime am, double betrag, {DateTime? bezahlt}) =>
      db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            id: Value(id),
            name: name,
            faelligAm: Value(am),
            betrag: betrag,
            bezahltAm: Value(bezahlt),
          ));
  await einmalig(1, 'Heizkostennachzahlung', tag(2026, 12, 15), -184.37);
  await einmalig(2, 'Stromguthaben', tag(2027, 2, 15), 62.5);
  await einmalig(3, 'Zahnarztrechnung', tag(2026, 12, 8), -310, bezahlt: tag(2026, 12, 4));

  // Verlängert sich jeweils um ein Jahr, mit drei Monaten Frist.
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
        id: const Value(1),
        name: 'Internet',
        kategorie: 'Kommunikation',
        betrag: 44.99,
        intervall: 'monatlich',
        beginn: Value(tag(2025, 4, 1)),
        mindestlaufzeitMonate: const Value(24),
        verlaengerungMonate: const Value(12),
        kuendigungsfristMonate: const Value(3),
      ));
  // Der Beitrag ist am selben Tag fällig wie die Vorauszahlung.
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
        id: const Value(2),
        name: 'Hausrat',
        kategorie: 'Versicherungen',
        betrag: 96,
        intervall: 'jährlich',
        beginn: Value(tag(2024, 2, 15)),
        endetAm: Value(tag(2028, 2, 14)),
      ));

  await db.into(db.kredite).insert(KrediteCompanion.insert(
        id: const Value(1),
        name: 'Autokredit',
        kreditsumme: 9600,
        zinssatz: 0.049,
        laufzeitMonate: 24,
        ersteRate: tag(2025, 9, 1),
      ));
  await db.into(db.baufinanzierungen).insert(BaufinanzierungenCompanion.insert(
        id: const Value(1),
        aktiv: const Value(true),
        darlehen: 210000,
        sollzins: 0.021,
        tilgung: 0.025,
        ersteRate: tag(2017, 11, 1),
        bindungJahre: 10,
      ));

  // Bei Markus sind 2026 und 2027 offen. Petra hat für 2026 einen Bescheid mit
  // Nachzahlung und 2027 abgegeben. 2025 löst noch keine Termine aus.
  for (final jahr in [2025, 2026, 2027]) {
    await u.lohn(jahr, p1);
    await u.lohn(jahr, p2, brutto: 24000, steuer: 1900);
  }
  await u.bescheid(2025, p1, -75.2, vom: tag(2026, 11, 20));
  await u.bescheid(2026, p2, -318.4, vom: tag(2027, 1, 20));
  await u.erklaerung(2027, p2, SteuererklaerungenCompanion(abgegebenAm: Value(tag(2027, 7, 1))));
  for (final jahr in [2026, 2027]) {
    await u.erklaerung(
      jahr,
      p1,
      const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')),
    );
  }

  await db.into(db.termine).insert(TermineCompanion.insert(
        id: const Value(1),
        datum: tag(2026, 11, 28),
        termin: 'Haushaltskasse prüfen',
        bereich: const Value('Finanzplanung'),
        wiederholenMonate: const Value(2),
      ));
  await db.into(db.termine).insert(TermineCompanion.insert(
        id: const Value(2),
        datum: tag(2027, 2, 15),
        termin: 'Zahnarzt',
        bereich: const Value('Gesundheit'),
      ));
  await ErledigteTermineRepository(db).abhaken(
    schluessel: (art: Terminart.eigener, kennung: '1', anlass: '2027-01-28'),
    erledigtAm: tag(2026, 12, 4),
    bezeichnung: 'Haushaltskasse prüfen',
    bereich: 'Finanzplanung',
  );
}

/// Je Stichtag alle Termine beider Vorschauen in ihrer Reihenfolge.
final _erwartet = <DateTime, List<_Zeile>>{
  tag(2026, 12, 5): [
    (tag(2026, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2026-11-28',
      'Finanzplanung', _ueberfaellig, 3, _liste),
    (tag(2026, 12, 15), 'Abrechnung: Heizkostennachzahlung', Terminart.abrechnung, '1',
      '2026-12-15', 'Abrechnungen', _dringend, 3, _liste),
    (tag(2026, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2026-12-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2027-03-31',
      'Verträge', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Ausgabe fällig: Musikschule (135,50\u00a0€)', Terminart.ausgabeFaellig,
      '5', '2026-12-31', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 1), 'Ausgabe fällig: Garagenmiete (180,00\u00a0€)', Terminart.ausgabeFaellig,
      '6', '2027-01-01', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2027-01-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-01-28',
      'Finanzplanung', _bald, 3, _roh),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (64,20\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (71,90\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Beitrag fällig: Hausrat (96,00\u00a0€)', Terminart.beitragFaellig, '2',
      '2027-02-15', 'Verträge', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Stromguthaben', Terminart.abrechnung, '2', '2027-02-15',
      'Abrechnungen', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Zahnarzt', Terminart.eigener, '2', '2027-02-15', 'Gesundheit', _bald, 3,
      _liste),
    (tag(2027, 2, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2027-02-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuerbescheid 2026 prüfen – Petra', Terminart.bescheidPruefen, '2026/2',
      '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuernachzahlung 2026 – Petra (318,40\u00a0€)',
      Terminart.steuernachzahlung, '2026/2', '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-03-28',
      'Finanzplanung', _geplant, 12, _liste),
    (tag(2027, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld', Terminart.einnahmeEndet, '2', '2027-06-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld Einliegerwohnung', Terminart.einnahmeEndet, '4',
      '2027-06-30', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2027-07-20', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-07-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2026/1', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 9, 1), 'Letzte Rate: Autokredit', Terminart.letzteRate, '1', null, 'Kredite',
      _geplant, 12, _liste),
    (tag(2027, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-09-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 9, 30), 'Ausgabe endet: Musikschule', Terminart.ausgabeEndet, '5', '2027-09-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 10, 31), 'Ende Zinsbindung Baufinanzierung', Terminart.endeZinsbindung, null,
      '2027-10-31', 'Baufinanzierung', _geplant, 12, _liste),
    (tag(2027, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
  ],
  tag(2026, 12, 10): [
    (tag(2026, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2026-11-28',
      'Finanzplanung', _ueberfaellig, 3, _liste),
    (tag(2026, 12, 15), 'Abrechnung: Heizkostennachzahlung', Terminart.abrechnung, '1',
      '2026-12-15', 'Abrechnungen', _dringend, 3, _liste),
    (tag(2026, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2026-12-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2027-03-31',
      'Verträge', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Ausgabe fällig: Musikschule (135,50\u00a0€)', Terminart.ausgabeFaellig,
      '5', '2026-12-31', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 1), 'Ausgabe fällig: Garagenmiete (180,00\u00a0€)', Terminart.ausgabeFaellig,
      '6', '2027-01-01', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2027-01-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-01-28',
      'Finanzplanung', _bald, 3, _roh),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (64,20\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (71,90\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Beitrag fällig: Hausrat (96,00\u00a0€)', Terminart.beitragFaellig, '2',
      '2027-02-15', 'Verträge', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Stromguthaben', Terminart.abrechnung, '2', '2027-02-15',
      'Abrechnungen', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Zahnarzt', Terminart.eigener, '2', '2027-02-15', 'Gesundheit', _bald, 3,
      _liste),
    (tag(2027, 2, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2027-02-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuerbescheid 2026 prüfen – Petra', Terminart.bescheidPruefen, '2026/2',
      '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuernachzahlung 2026 – Petra (318,40\u00a0€)',
      Terminart.steuernachzahlung, '2026/2', '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-03-28',
      'Finanzplanung', _geplant, 12, _liste),
    (tag(2027, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld', Terminart.einnahmeEndet, '2', '2027-06-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld Einliegerwohnung', Terminart.einnahmeEndet, '4',
      '2027-06-30', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2027-07-20', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-07-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2026/1', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 9, 1), 'Letzte Rate: Autokredit', Terminart.letzteRate, '1', null, 'Kredite',
      _geplant, 12, _liste),
    (tag(2027, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-09-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 9, 30), 'Ausgabe endet: Musikschule', Terminart.ausgabeEndet, '5', '2027-09-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 10, 31), 'Ende Zinsbindung Baufinanzierung', Terminart.endeZinsbindung, null,
      '2027-10-31', 'Baufinanzierung', _geplant, 12, _liste),
    (tag(2027, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
  ],
  tag(2026, 12, 31): [
    (tag(2026, 12, 15), 'Abrechnung: Heizkostennachzahlung', Terminart.abrechnung, '1',
      '2026-12-15', 'Abrechnungen', _ueberfaellig, 3, _liste),
    (tag(2026, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2027-03-31',
      'Verträge', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Ausgabe fällig: Musikschule (135,50\u00a0€)', Terminart.ausgabeFaellig,
      '5', '2026-12-31', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 1), 'Ausgabe fällig: Garagenmiete (180,00\u00a0€)', Terminart.ausgabeFaellig,
      '6', '2027-01-01', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2027-01-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-01-28',
      'Finanzplanung', _dringend, 3, _roh),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (64,20\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (71,90\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Beitrag fällig: Hausrat (96,00\u00a0€)', Terminart.beitragFaellig, '2',
      '2027-02-15', 'Verträge', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Stromguthaben', Terminart.abrechnung, '2', '2027-02-15',
      'Abrechnungen', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Zahnarzt', Terminart.eigener, '2', '2027-02-15', 'Gesundheit', _bald, 3,
      _liste),
    (tag(2027, 2, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2027-02-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuerbescheid 2026 prüfen – Petra', Terminart.bescheidPruefen, '2026/2',
      '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuernachzahlung 2026 – Petra (318,40\u00a0€)',
      Terminart.steuernachzahlung, '2026/2', '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-03-28',
      'Finanzplanung', _bald, 3, _liste),
    (tag(2027, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld', Terminart.einnahmeEndet, '2', '2027-06-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld Einliegerwohnung', Terminart.einnahmeEndet, '4',
      '2027-06-30', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2027-07-20', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-07-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2026/1', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 9, 1), 'Letzte Rate: Autokredit', Terminart.letzteRate, '1', null, 'Kredite',
      _geplant, 12, _liste),
    (tag(2027, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-09-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 9, 30), 'Ausgabe endet: Musikschule', Terminart.ausgabeEndet, '5', '2027-09-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 10, 31), 'Ende Zinsbindung Baufinanzierung', Terminart.endeZinsbindung, null,
      '2027-10-31', 'Baufinanzierung', _geplant, 12, _liste),
    (tag(2027, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2027-12-15', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
  ],
  tag(2027, 1, 1): [
    (tag(2026, 12, 15), 'Abrechnung: Heizkostennachzahlung', Terminart.abrechnung, '1',
      '2026-12-15', 'Abrechnungen', _ueberfaellig, 3, _liste),
    (tag(2027, 1, 1), 'Ausgabe fällig: Garagenmiete (180,00\u00a0€)', Terminart.ausgabeFaellig,
      '6', '2027-01-01', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2027-01-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-01-28',
      'Finanzplanung', _dringend, 3, _roh),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (64,20\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 1), 'Ausgabe fällig: Unfallversicherung (71,90\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-02-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Beitrag fällig: Hausrat (96,00\u00a0€)', Terminart.beitragFaellig, '2',
      '2027-02-15', 'Verträge', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Stromguthaben', Terminart.abrechnung, '2', '2027-02-15',
      'Abrechnungen', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Zahnarzt', Terminart.eigener, '2', '2027-02-15', 'Gesundheit', _bald, 3,
      _liste),
    (tag(2027, 2, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2027-02-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuerbescheid 2026 prüfen – Petra', Terminart.bescheidPruefen, '2026/2',
      '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 2, 25), 'Steuernachzahlung 2026 – Petra (318,40\u00a0€)',
      Terminart.steuernachzahlung, '2026/2', '2027-01-20', 'Steuer', _bald, 3, _liste),
    (tag(2027, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-03-28',
      'Finanzplanung', _bald, 3, _liste),
    (tag(2027, 3, 31), 'Ausgabe fällig: Musikschule (135,50\u00a0€)', Terminart.ausgabeFaellig,
      '5', '2027-03-31', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld', Terminart.einnahmeEndet, '2', '2027-06-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld Einliegerwohnung', Terminart.einnahmeEndet, '4',
      '2027-06-30', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2027-07-20', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-07-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2026/1', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 9, 1), 'Letzte Rate: Autokredit', Terminart.letzteRate, '1', null, 'Kredite',
      _geplant, 12, _liste),
    (tag(2027, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-09-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 9, 30), 'Ausgabe endet: Musikschule', Terminart.ausgabeEndet, '5', '2027-09-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 10, 31), 'Ende Zinsbindung Baufinanzierung', Terminart.endeZinsbindung, null,
      '2027-10-31', 'Baufinanzierung', _geplant, 12, _liste),
    (tag(2027, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2027-12-15', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2028-03-31',
      'Verträge', _geplant, 12, _liste),
  ],
  tag(2027, 2, 10): [
    (tag(2027, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-01-28',
      'Finanzplanung', _ueberfaellig, 3, _roh),
    (tag(2027, 2, 15), 'Beitrag fällig: Hausrat (96,00\u00a0€)', Terminart.beitragFaellig, '2',
      '2027-02-15', 'Verträge', _dringend, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Stromguthaben', Terminart.abrechnung, '2', '2027-02-15',
      'Abrechnungen', _dringend, 3, _liste),
    (tag(2027, 2, 15), 'Zahnarzt', Terminart.eigener, '2', '2027-02-15', 'Gesundheit', _dringend,
      3, _liste),
    (tag(2027, 2, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2027-02-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 2, 25), 'Steuerbescheid 2026 prüfen – Petra', Terminart.bescheidPruefen, '2026/2',
      '2027-01-20', 'Steuer', _dringend, 3, _liste),
    (tag(2027, 2, 25), 'Steuernachzahlung 2026 – Petra (318,40\u00a0€)',
      Terminart.steuernachzahlung, '2026/2', '2027-01-20', 'Steuer', _dringend, 3, _liste),
    (tag(2027, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-03-28',
      'Finanzplanung', _bald, 3, _liste),
    (tag(2027, 3, 31), 'Ausgabe fällig: Musikschule (135,50\u00a0€)', Terminart.ausgabeFaellig,
      '5', '2027-03-31', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 4, 1), 'Ausgabe fällig: Garagenmiete (180,00\u00a0€)', Terminart.ausgabeFaellig,
      '6', '2027-04-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld', Terminart.einnahmeEndet, '2', '2027-06-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Einnahme endet: Wohngeld Einliegerwohnung', Terminart.einnahmeEndet, '4',
      '2027-06-30', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2027-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2027-07-15', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2027-07-20', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-07-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2026/1', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 9, 1), 'Letzte Rate: Autokredit', Terminart.letzteRate, '1', null, 'Kredite',
      _geplant, 12, _liste),
    (tag(2027, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-09-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 9, 30), 'Ausgabe endet: Musikschule', Terminart.ausgabeEndet, '5', '2027-09-30',
      'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 10, 31), 'Ende Zinsbindung Baufinanzierung', Terminart.endeZinsbindung, null,
      '2027-10-31', 'Baufinanzierung', _geplant, 12, _liste),
    (tag(2027, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2027-12-15', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2028-03-31',
      'Verträge', _geplant, 12, _liste),
    (tag(2028, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-01-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
  ],
  tag(2027, 7, 14): [
    (tag(2027, 7, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2027-07-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2027-07-20', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2027, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-07-28',
      'Finanzplanung', _dringend, 3, _liste),
    (tag(2027, 8, 1), 'Letzte Rate: Autokredit', Terminart.letzteRate, '1', null, 'Kredite',
      _dringend, 3, _liste),
    (tag(2027, 8, 2), 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2026/1', null, 'Steuer', _dringend, 3, _liste),
    (tag(2027, 8, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2027-08-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-09-28',
      'Finanzplanung', _bald, 3, _erinnerung),
    (tag(2027, 9, 30), 'Ausgabe fällig: Musikschule (135,50\u00a0€)', Terminart.ausgabeFaellig,
      '5', '2027-09-30', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 9, 30), 'Ausgabe endet: Musikschule', Terminart.ausgabeEndet, '5', '2027-09-30',
      'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 10, 1), 'Ausgabe fällig: Garagenmiete (195,00\u00a0€)', Terminart.ausgabeFaellig,
      '7', '2027-10-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2027, 10, 31), 'Ende Zinsbindung Baufinanzierung', Terminart.endeZinsbindung, null,
      '2027-10-31', 'Baufinanzierung', _geplant, 12, _liste),
    (tag(2027, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2027-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2027, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2027-12-15', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2027, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2028-03-31',
      'Verträge', _geplant, 12, _liste),
    (tag(2028, 1, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2028-01-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2028, 1, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2028-01-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2028, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-01-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2028, 2, 14), 'Vertrag endet: Hausrat', Terminart.vertragsende, '2', '2028-02-14',
      'Verträge', _geplant, 12, _liste),
    (tag(2028, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-03-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2028, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
  ],
  tag(2028, 1, 3): [
    (tag(2028, 1, 15), 'Ausgabe fällig: Grundsteuer (212,40\u00a0€)', Terminart.ausgabeFaellig,
      '2', '2028-01-15', 'Einnahmen & Ausgaben', _dringend, 3, _liste),
    (tag(2028, 1, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-01-28',
      'Finanzplanung', _dringend, 3, _liste),
    (tag(2028, 2, 14), 'Vertrag endet: Hausrat', Terminart.vertragsende, '2', '2028-02-14',
      'Verträge', _bald, 3, _liste),
    (tag(2028, 2, 15), 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)',
      Terminart.ausgabeFaellig, '1', '2028-02-15', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2028, 3, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-03-28',
      'Finanzplanung', _bald, 3, _erinnerung),
    (tag(2028, 4, 1), 'Ausgabe fällig: Garagenmiete (195,00\u00a0€)', Terminart.ausgabeFaellig,
      '7', '2028-04-01', 'Einnahmen & Ausgaben', _bald, 3, _liste),
    (tag(2028, 5, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-05-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2028, 7, 1), 'Ausgabe fällig: Unfallversicherung (66,80\u00a0€)',
      Terminart.ausgabeFaellig, '8', '2028-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2028, 7, 1), 'Ausgabe fällig: Unfallversicherung (74,10\u00a0€)',
      Terminart.ausgabeFaellig, '9', '2028-07-01', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2028, 7, 20), 'Ausgabe fällig: Kfz-Steuer (148,00\u00a0€)', Terminart.ausgabeFaellig, '3',
      '2028-07-20', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2028, 7, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-07-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2028, 7, 31), 'Steuererklärung 2027 – Markus (Pflichtabgabe – von dir festgelegt)',
      Terminart.steuererklaerung, '2027/1', null, 'Steuer', _geplant, 12, _liste),
    (tag(2028, 9, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-09-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2028, 11, 28), 'Haushaltskasse prüfen', Terminart.eigener, '1', '2028-11-28',
      'Finanzplanung', _geplant, 12, _erinnerung),
    (tag(2028, 12, 15), 'Einnahme fällig: Bonus (900,00\u00a0€)', Terminart.einnahmeFaellig, '5',
      '2028-12-15', 'Einnahmen & Ausgaben', _geplant, 12, _liste),
    (tag(2028, 12, 31), 'Kündigungsfrist: Internet', Terminart.kuendigungsfrist, '1', '2029-03-31',
      'Verträge', _geplant, 12, _liste),
  ],
};

/// Ebenso für die Beispieldaten der Finanzmappe.
final _erwarteteMappe = <DateTime, List<_Zeile>>{
  tag(2026, 12, 3): [
    (tag(2026, 11, 14), 'Abrechnung: Nebenkostenabrechnung', Terminart.abrechnung, '1',
      '2026-11-14', 'Abrechnungen', _ueberfaellig, 3, _liste),
    (tag(2026, 12, 31), 'Kündigungsfrist: Internet & Festnetz', Terminart.kuendigungsfrist, '2',
      '2027-01-31', 'Verträge', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Kündigungsfrist: Streaming-Abo', Terminart.kuendigungsfrist, '4',
      '2026-12-31', 'Verträge', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Freistellungsauftrag & Sparer-Pauschbetrag prüfen', Terminart.eigener,
      '1', '2026-12-31', 'Steuer', _dringend, 3, _liste),
    (tag(2026, 12, 31), 'Zählerstände zum Jahresende ablesen', Terminart.eigener, '2',
      '2026-12-31', 'Zähler', _dringend, 3, _liste),
    (tag(2027, 1, 2), 'Beitrag fällig: Kfz-Versicherung (540,00\u00a0€)', Terminart.beitragFaellig,
      '8', '2027-01-02', 'Verträge', _dringend, 3, _liste),
    (tag(2027, 1, 5), 'Zählerablesung: Strom Haushalt', Terminart.zaehlerablesung, '1', null,
      'Zähler', _bald, 3, _liste),
    (tag(2027, 1, 5), 'Zählerablesung: Kaltwasser', Terminart.zaehlerablesung, '2', null, 'Zähler',
      _bald, 3, _liste),
    (tag(2027, 1, 5), 'Zählerablesung: Gas Heizung', Terminart.zaehlerablesung, '3', null,
      'Zähler', _bald, 3, _liste),
    (tag(2027, 1, 31), 'Planjahr in den Einstellungen umstellen / Jahresabschluss',
      Terminart.eigener, '5', '2027-01-31', 'Finanzplanung', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Jahresabrechnung Kaltwasser', Terminart.abrechnung, '3',
      '2027-02-15', 'Abrechnungen', _bald, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Jahresabrechnung Gas Heizung', Terminart.abrechnung, '4',
      '2027-02-15', 'Abrechnungen', _bald, 3, _liste),
    (tag(2027, 2, 28), 'Kündigungsfrist: Fitnessstudio', Terminart.kuendigungsfrist, '5',
      '2027-03-31', 'Verträge', _bald, 3, _liste),
    (tag(2027, 3, 15), 'Hauptuntersuchung (TÜV) Auto', Terminart.eigener, '3', '2027-03-15',
      'Mobilität', _geplant, 12, _liste),
    (tag(2027, 3, 31), 'Kündigungsfrist: Hausratversicherung', Terminart.kuendigungsfrist, '7',
      '2027-06-30', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 3, 31), 'Kündigungsfrist: Privathaftpflicht', Terminart.kuendigungsfrist, '6',
      '2027-06-30', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 4, 30), 'Kündigungsfrist: Mobilfunk Person 1', Terminart.kuendigungsfrist, '3',
      '2027-05-31', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 4, 30), 'Kündigungsfrist: Strom', Terminart.kuendigungsfrist, '1', '2027-05-31',
      'Verträge', _geplant, 12, _liste),
    (tag(2027, 4, 30), 'Sparziel: Renovierung Kinderzimmer', Terminart.sparziel, '3', null,
      'Sparziele', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Abrechnung: Einkommensteuer 2026', Terminart.abrechnung, '5', '2027-06-30',
      'Abrechnungen', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Personalausweis Person 2 läuft ab', Terminart.eigener, '4', '2027-06-30',
      'Sonstiges', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Beitrag fällig: Hausratversicherung (98,00\u00a0€)',
      Terminart.beitragFaellig, '7', '2027-07-01', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Beitrag fällig: Privathaftpflicht (65,00\u00a0€)', Terminart.beitragFaellig,
      '6', '2027-07-01', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Sparziel: Urlaub Sommer 2027', Terminart.sparziel, '2', null, 'Sparziele',
      _geplant, 12, _liste),
    (tag(2027, 7, 16), 'Abrechnung: Jahresabrechnung Strom Haushalt', Terminart.abrechnung, '2',
      '2027-07-16', 'Abrechnungen', _geplant, 12, _liste),
    (tag(2027, 8, 2), 'Steuererklärung 2026 (Pflichtabgabe – Renten neben dem Lohn)',
      Terminart.steuererklaerung, '2026', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 9, 1), 'Letzte Rate: 0%-Finanzierung Fernseher', Terminart.letzteRate, '3', null,
      'Kredite', _geplant, 12, _liste),
    (tag(2027, 10, 15), 'Einwendungsfrist Nebenkostenabrechnung', Terminart.einwendungsfrist, null,
      '2027-10-15', 'Nebenkosten', _geplant, 12, _liste),
    (tag(2027, 11, 30), 'Kündigungsfrist: Kfz-Versicherung', Terminart.kuendigungsfrist, '8',
      '2027-12-31', 'Verträge', _geplant, 12, _liste),
  ],
  tag(2027, 2, 10): [
    (tag(2027, 1, 31), 'Planjahr in den Einstellungen umstellen / Jahresabschluss',
      Terminart.eigener, '5', '2027-01-31', 'Finanzplanung', _ueberfaellig, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Jahresabrechnung Kaltwasser', Terminart.abrechnung, '3',
      '2027-02-15', 'Abrechnungen', _dringend, 3, _liste),
    (tag(2027, 2, 15), 'Abrechnung: Jahresabrechnung Gas Heizung', Terminart.abrechnung, '4',
      '2027-02-15', 'Abrechnungen', _dringend, 3, _liste),
    (tag(2027, 2, 28), 'Kündigungsfrist: Fitnessstudio', Terminart.kuendigungsfrist, '5',
      '2027-03-31', 'Verträge', _dringend, 3, _liste),
    (tag(2027, 2, 28), 'Kündigungsfrist: Internet & Festnetz', Terminart.kuendigungsfrist, '2',
      '2027-03-31', 'Verträge', _dringend, 3, _liste),
    (tag(2027, 2, 28), 'Kündigungsfrist: Streaming-Abo', Terminart.kuendigungsfrist, '4',
      '2027-02-28', 'Verträge', _dringend, 3, _liste),
    (tag(2027, 3, 15), 'Hauptuntersuchung (TÜV) Auto', Terminart.eigener, '3', '2027-03-15',
      'Mobilität', _bald, 3, _liste),
    (tag(2027, 3, 31), 'Kündigungsfrist: Hausratversicherung', Terminart.kuendigungsfrist, '7',
      '2027-06-30', 'Verträge', _bald, 3, _liste),
    (tag(2027, 3, 31), 'Kündigungsfrist: Privathaftpflicht', Terminart.kuendigungsfrist, '6',
      '2027-06-30', 'Verträge', _bald, 3, _liste),
    (tag(2027, 4, 30), 'Kündigungsfrist: Mobilfunk Person 1', Terminart.kuendigungsfrist, '3',
      '2027-05-31', 'Verträge', _bald, 3, _liste),
    (tag(2027, 4, 30), 'Kündigungsfrist: Strom', Terminart.kuendigungsfrist, '1', '2027-05-31',
      'Verträge', _bald, 3, _liste),
    (tag(2027, 4, 30), 'Sparziel: Renovierung Kinderzimmer', Terminart.sparziel, '3', null,
      'Sparziele', _bald, 3, _liste),
    (tag(2027, 6, 30), 'Abrechnung: Einkommensteuer 2026', Terminart.abrechnung, '5', '2027-06-30',
      'Abrechnungen', _geplant, 12, _liste),
    (tag(2027, 6, 30), 'Personalausweis Person 2 läuft ab', Terminart.eigener, '4', '2027-06-30',
      'Sonstiges', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Beitrag fällig: Hausratversicherung (98,00\u00a0€)',
      Terminart.beitragFaellig, '7', '2027-07-01', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Beitrag fällig: Privathaftpflicht (65,00\u00a0€)', Terminart.beitragFaellig,
      '6', '2027-07-01', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 7, 1), 'Sparziel: Urlaub Sommer 2027', Terminart.sparziel, '2', null, 'Sparziele',
      _geplant, 12, _liste),
    (tag(2027, 7, 16), 'Abrechnung: Jahresabrechnung Strom Haushalt', Terminart.abrechnung, '2',
      '2027-07-16', 'Abrechnungen', _geplant, 12, _liste),
    (tag(2027, 8, 2), 'Steuererklärung 2026 (Pflichtabgabe – Renten neben dem Lohn)',
      Terminart.steuererklaerung, '2026', null, 'Steuer', _geplant, 12, _liste),
    (tag(2027, 10, 15), 'Einwendungsfrist Nebenkostenabrechnung', Terminart.einwendungsfrist, null,
      '2027-10-15', 'Nebenkosten', _geplant, 12, _liste),
    (tag(2027, 11, 1), 'Letzte Rate: 0%-Finanzierung Fernseher', Terminart.letzteRate, '3', null,
      'Kredite', _geplant, 12, _liste),
    (tag(2027, 11, 30), 'Kündigungsfrist: Kfz-Versicherung', Terminart.kuendigungsfrist, '8',
      '2027-12-31', 'Verträge', _geplant, 12, _liste),
    (tag(2027, 12, 31), 'Sparziel: Notgroschen auffüllen', Terminart.sparziel, '1', null,
      'Sparziele', _geplant, 12, _liste),
    (tag(2028, 1, 2), 'Beitrag fällig: Kfz-Versicherung (540,00\u00a0€)', Terminart.beitragFaellig,
      '8', '2028-01-02', 'Verträge', _geplant, 12, _liste),
  ],
};

void main() {
  late Steuerumgebung u;
  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
  });
  tearDown(() => u.schliesse());

  /// Die drei Listen, sobald alle Steuerjahre gerechnet sind.
  Future<_Listen> lies(DateTime stichtag, int vorschau) async {
    await u.db.setzeEinstellung(Einstellung.terminVorschauMonate, '$vorschau');
    u.starte(stichtag: stichtag);
    final abo = u.container.listen(terminlisteProvider, (_, _) {});
    await u.wert(vormerktermineProvider);
    final listen = (
      roh: u.container.read(rohtermineProvider).requireValue,
      erinnerung: u.container.read(erinnerungstermineProvider).requireValue,
      liste: abo.read().requireValue,
    );
    abo.close();
    return listen;
  }

  List<_Gezeigt> gezeigt(Terminliste liste) => [
        for (final t in liste.termine)
          (
            t.datum,
            t.eintrag.bezeichnung,
            t.eintrag.art,
            t.eintrag.kennung,
            t.eintrag.anlass,
            t.eintrag.bereich,
            t.dringlichkeit,
          ),
      ];

  Future<void> pruefe(DateTime stichtag, List<_Zeile> zeilen) async {
    for (final vorschau in _vorschauen) {
      final listen = await lies(stichtag, vorschau);
      for (final (stufe, liste) in [
        (_roh, listen.roh),
        (_erinnerung, listen.erinnerung),
        (_liste, listen.liste),
      ]) {
        expect(
          gezeigt(liste),
          [
            for (final z in zeilen)
              if (z.$8 <= vorschau && z.$9.index >= stufe.index)
                (z.$1, z.$2, z.$3, z.$4, z.$5, z.$6, z.$7),
          ],
          reason: '$stichtag, $vorschau Monate, ${stufe.name}',
        );
      }
    }
  }

  group('ohne Vorauszahlungen und ohne Bewilligungen', () {
    test('ein reicher Datenstand an sieben Tagen', () async {
      await _fuelle(u);
      expect(_erwartet, hasLength(7));
      for (final MapEntry(key: stichtag, value: zeilen) in _erwartet.entries) {
        await pruefe(stichtag, zeilen);
      }
    });

    test('die Beispieldaten der Finanzmappe an zwei Tagen', () async {
      await ladeMappe(u.db);
      expect(_erwarteteMappe, hasLength(2));
      for (final MapEntry(key: stichtag, value: zeilen) in _erwarteteMappe.entries) {
        await pruefe(stichtag, zeilen);
      }
    });
  });

  late Terminlauf lauf;
  setUp(() => lauf = Terminlauf(u));

  const rate = Terminart.steuervorauszahlung;
  const faellig = Terminart.ausgabeFaellig;

  /// Der Text der Rate mit den Beträgen aus der Umgebung.
  String ratentext(int jahr, [String wer = '']) =>
      'Steuervorauszahlung $jahr$wer (275,00\u00a0€)';
  const zahltext = 'Ausgabe fällig: Vorauszahlung Finanzamt (275,00\u00a0€)';

  /// Die Raten und fälligen Ausgaben am [stichtag].
  Future<List<Zeile>> beide(DateTime stichtag) => lauf.zeilen(stichtag, {rate, faellig});

  Future<int> finanzamt([DateTime? beginn]) =>
      lauf.ausgabe('Vorauszahlung Finanzamt', beginn ?? tag(2027, 2, 15));

  group('offene Raten', () {
    test('stehen mit Kennung, Steuerjahr und Bereich da, auch die eines früheren Jahres',
        () async {
      await u.einstellungForm(Steuerform.allein);
      final alt = await u.rate(tag(2027, 2, 10), steuerjahr: 2025);
      final neu = await u.rate(tag(2027, 3, 10));
      await u.rate(tag(2027, 4, 12), bezahltAm: tag(2027, 1, 5));
      await lauf.oeffne(tag(2027, 2, 1));
      final termine = [
        for (final t in (await lauf.am(tag(2027, 2, 1))).termine)
          if (t.eintrag.art == rate) t,
      ];
      expect([
        for (final t in termine)
          (t.datum, t.tage, t.eintrag.bezeichnung, t.eintrag.kennung, t.eintrag.steuerjahr),
      ], [
        (tag(2027, 2, 10), 9, ratentext(2025), '$alt', 2025),
        (tag(2027, 3, 10), 37, ratentext(2027), '$neu', 2027),
      ]);
      expect({for (final t in termine) t.eintrag.bereich}, {'Steuer'});
      expect(termine.first.eintrag.schluessel, (art: rate, kennung: '$alt', anlass: ''));
    });

    test('nennen bei zwei Erklärungen die Person und stehen am nächsten Werktag', () async {
      await u.namen();
      await u.einstellungForm(Steuerform.unverheiratet);
      // Der 10.06.2028 ist ein Samstag.
      await u.rate(tag(2028, 6, 10), wer: p2);
      await lauf.oeffne(tag(2028, 6, 1));
      expect(await beide(tag(2028, 6, 1)), [(ratentext(2028, ' – Petra'), tag(2028, 6, 12))]);
    });

    test('bleiben 30 Tage nach dem Zahltag stehen, länger nicht', () async {
      await u.rate(tag(2027, 6, 10), wer: gemeinsam);
      await lauf.oeffne(tag(2027, 6, 10));
      final zeile = (ratentext(2027), tag(2027, 6, 10));
      expect(await beide(tag(2027, 6, 10)), [zeile]);
      expect(
        (await lauf.am(tag(2027, 6, 11))).termine.single.dringlichkeit,
        Dringlichkeit.ueberfaellig,
      );
      expect(await beide(tag(2027, 7, 10)), [zeile]);
      expect(await beide(tag(2027, 7, 11)), isEmpty);
    });

    test('zwei gleiche Raten sind zwei Termine, nach Nummer', () async {
      final ids = [
        for (var i = 0; i < 2; i++) await u.rate(tag(2027, 3, 10), wer: gemeinsam),
      ];
      await lauf.oeffne(tag(2027, 2, 1));
      expect(
        [for (final t in (await lauf.am(tag(2027, 2, 1))).termine) t.eintrag.kennung],
        [for (final id in ids) '$id'],
      );
    });

    test('am selben Tag stehen sie nach der Nachzahlung, vor Zinsbindung und Ausgabe', () async {
      await u.namen();
      await u.einstellungForm(Steuerform.unverheiratet);
      await u.lohn(2026, p2);
      await u.bescheid(2026, p2, -318.4, vom: tag(2027, 1, 20));
      await u.db.into(u.db.baufinanzierungen).insert(BaufinanzierungenCompanion.insert(
            id: const Value(1),
            aktiv: const Value(true),
            darlehen: 210000,
            sollzins: 0.021,
            tilgung: 0.025,
            ersteRate: tag(2017, 2, 26),
            bindungJahre: 10,
          ));
      await lauf.ausgabe('Grundsteuer', tag(2027, 2, 25));
      await u.rate(tag(2027, 2, 25), wer: p2);
      await lauf.oeffne(tag(2027, 2, 24));
      expect([
        for (final t in (await lauf.am(tag(2027, 2, 24))).termine)
          if (t.datum == tag(2027, 2, 25)) t.eintrag.art,
      ], [
        Terminart.bescheidPruefen,
        Terminart.steuernachzahlung,
        rate,
        Terminart.endeZinsbindung,
        faellig,
      ]);
    });

    test('ein fremder Haken dieser Art verbirgt die Rate nicht', () async {
      final id = await u.rate(tag(2027, 3, 10), wer: gemeinsam);
      await u.db.into(u.db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: rate.name,
            kennung: Value('$id'),
            erledigtAm: tag(2027, 2, 1),
            bezeichnung: 'Steuervorauszahlung 2027',
            bereich: 'Steuer',
          ));
      await lauf.oeffne(tag(2027, 2, 2));
      expect(u.container.read(erledigteTermineProvider).requireValue, hasLength(1));
      expect(await beide(tag(2027, 2, 2)), [(ratentext(2027), tag(2027, 3, 10))]);
      expect(u.container.read(vormerktermineProvider).requireValue.termine, hasLength(1));
    });
  });

  group('„Ausgabe fällig“ neben zugeordneten Raten', () {
    test('ein gedeckter Zahltag entfällt, einer ohne Rate bleibt', () async {
      final a = await finanzamt();
      for (final m in [3, 9, 12]) {
        await u.rate(tag(2027, m, 10), wer: gemeinsam, ausgabeId: a);
      }
      await lauf.oeffne(tag(2027, 2, 10));
      expect(await beide(tag(2027, 2, 10)), [
        for (final m in [3, 9, 12]) (ratentext(2027), tag(2027, m, 10)),
      ]);
      // Noch am Zahltag selbst rückt keiner nach, am Tag danach kommt der nächste.
      expect(await beide(tag(2027, 2, 15)), hasLength(3));
      for (final t in [tag(2027, 2, 16), tag(2027, 5, 15)]) {
        expect(await beide(t), contains((zahltext, tag(2027, 5, 15))), reason: '$t');
      }
      expect(await beide(tag(2027, 5, 16)), [
        (ratentext(2027), tag(2027, 9, 10)),
        (ratentext(2027), tag(2027, 12, 10)),
      ]);
    });

    test('eine bezahlte Rate deckt ihren Zahltag weiter', () async {
      final a = await finanzamt();
      await u.rate(tag(2027, 3, 10), ausgabeId: a, bezahltAm: tag(2027, 2, 1));
      await lauf.oeffne(tag(2027, 2, 10));
      expect(await beide(tag(2027, 2, 15)), isEmpty);
      expect(await beide(tag(2027, 2, 16)), [(zahltext, tag(2027, 5, 15))]);
    });

    test('eine Rate am zweiten Eintrag einer geteilten Ausgabe deckt die ganze Kette', () async {
      await lauf.ausgabe('Vorauszahlung Finanzamt', tag(2027, 2, 15), ende: tag(2027, 6, 30));
      final zweite = await finanzamt(tag(2027, 7, 1));
      await u.rate(tag(2027, 3, 10), wer: gemeinsam, ausgabeId: zweite);
      await lauf.oeffne(tag(2027, 2, 10));
      expect(await beide(tag(2027, 2, 10)), [(ratentext(2027), tag(2027, 3, 10))]);
    });

    test('ohne Ausgabe, mit gelöschter oder mit monatlicher bleibt der Zahltag stehen', () async {
      final a = await finanzamt();
      final monatlich = await lauf.ausgabe('Rücklage', tag(2027, 1, 1), intervall: 'monatlich');
      final id = await u.rate(tag(2027, 3, 10), wer: gemeinsam);
      await lauf.oeffne(tag(2027, 2, 10));
      final beideDa = [
        (zahltext, tag(2027, 2, 15)),
        (ratentext(2027), tag(2027, 3, 10)),
      ];
      Future<void> ordneZu(int? ausgabe) async {
        await (u.db.update(u.db.steuervorauszahlungen)..where((r) => r.id.equals(id)))
            .write(SteuervorauszahlungenCompanion(ausgabeId: Value(ausgabe)));
        await u.sobald(
          vorauszahlungslagenProvider,
          (l) => l.requireValue.single.rate.ausgabeId == ausgabe,
        );
      }

      expect(await beide(tag(2027, 2, 10)), beideDa);
      for (final ausgabe in [a + 100, monatlich]) {
        await ordneZu(ausgabe);
        expect(await beide(tag(2027, 2, 10)), beideDa, reason: '$ausgabe');
      }
      await ordneZu(a);
      expect(await beide(tag(2027, 2, 10)), [beideDa.last]);
      // Ohne die Zuordnung kommt der Termin zurück.
      await ordneZu(null);
      expect(await beide(tag(2027, 2, 10)), beideDa);
    });

    test('„Ausgabe endet“ bleibt immer', () async {
      final a =
          await lauf.ausgabe('Vorauszahlung Finanzamt', tag(2027, 2, 15), ende: tag(2027, 2, 15));
      await u.rate(tag(2027, 2, 15), wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2027, 2, 10));
      expect(await lauf.zeilen(tag(2027, 2, 10), {rate, faellig, Terminart.ausgabeEndet}), [
        (ratentext(2027), tag(2027, 2, 15)),
        ('Ausgabe endet: Vorauszahlung Finanzamt', tag(2027, 2, 15)),
      ]);
    });

    test('fällt eine offene Rate aus der Liste, steht der Zahltag wieder da', () async {
      final a = await finanzamt(tag(2027, 1, 15));
      final id = await u.rate(tag(2027, 6, 10), wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2027, 7, 10));
      expect(await beide(tag(2027, 7, 10)), [(ratentext(2027), tag(2027, 6, 10))]);
      for (var t = 11; t <= 15; t++) {
        expect(await beide(tag(2027, 7, t)), [(zahltext, tag(2027, 7, 15))], reason: '$t.');
      }

      await (u.db.update(u.db.steuervorauszahlungen)..where((r) => r.id.equals(id)))
          .write(SteuervorauszahlungenCompanion(bezahltAm: Value(tag(2027, 6, 9))));
      await u.sobald(
        vorauszahlungslagenProvider,
        (l) => l.requireValue.single.rate.bezahltAm != null,
      );
      for (var t = 10; t <= 15; t++) {
        expect(await beide(tag(2027, 7, t)), isEmpty, reason: '$t.');
      }
      expect(await beide(tag(2027, 7, 16)), [(zahltext, tag(2027, 10, 15))]);
    });

    test('eine Rate hinter der Vorschau verbirgt noch keinen Zahltag', () async {
      final a = await finanzamt();
      await u.rate(tag(2027, 3, 10), wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2026, 12, 5), vorschau: 3);
      for (final t in [tag(2026, 12, 5), tag(2026, 12, 9)]) {
        expect(await beide(t), [(zahltext, tag(2027, 2, 15))], reason: '$t');
      }
      expect(await beide(tag(2026, 12, 10)), [(ratentext(2027), tag(2027, 3, 10))]);
    });

    test('ob eine Rate schon dasteht, sagt ihr Zahltag, nicht der Tag im Bescheid', () async {
      final a = await finanzamt();
      // Der 13.03.2027 ist ein Samstag, gezahlt wird am Montag.
      await u.rate(tag(2027, 3, 13), wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2026, 12, 12), vorschau: 3);
      for (final t in [tag(2026, 12, 12), tag(2026, 12, 13), tag(2026, 12, 14)]) {
        expect(await beide(t), [(zahltext, tag(2027, 2, 15))], reason: '$t');
      }
      expect(await beide(tag(2026, 12, 15)), [(ratentext(2027), tag(2027, 3, 15))]);
    });

    test('eine Rate deckt einen Zahltag bis 45 Tage davor, nicht weiter', () async {
      final a = await lauf.ausgabe(
        'Vorauszahlung Finanzamt',
        tag(2027, 2, 15),
        intervall: 'halbjährlich',
      );
      final id = await u.rate(tag(2027, 4, 1), wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2027, 1, 10));
      expect(await beide(tag(2027, 1, 10)), [(ratentext(2027), tag(2027, 4, 1))]);

      final spaeter = tag(2027, 4, 2);
      await (u.db.update(u.db.steuervorauszahlungen)..where((r) => r.id.equals(id)))
          .write(SteuervorauszahlungenCompanion(faelligAm: Value(spaeter)));
      await u.sobald(
        vorauszahlungslagenProvider,
        (l) => l.requireValue.single.rate.faelligAm == spaeter,
      );
      expect(await beide(tag(2027, 1, 10)), [
        (zahltext, tag(2027, 2, 15)),
        (ratentext(2027), spaeter),
      ]);
    });

    test('eine Rate über 0 € bekommt keinen Termin und deckt nichts', () async {
      final a = await finanzamt();
      await u.rate(tag(2027, 3, 10),
          wer: gemeinsam, ausgabeId: a, einkommensteuer: 0, soli: 0, kirchensteuer: 0);
      await lauf.oeffne(tag(2027, 2, 10));
      expect(await beide(tag(2027, 2, 10)), [(zahltext, tag(2027, 2, 15))]);

      // Eine zweite mit Betrag am selben Zahltag deckt ihn trotzdem.
      await u.rate(tag(2027, 3, 10), wer: gemeinsam, ausgabeId: a);
      await u.sobald(vorauszahlungslagenProvider, (l) => l.requireValue.length == 2);
      expect(await beide(tag(2027, 2, 10)), [(ratentext(2027), tag(2027, 3, 10))]);
    });

    test('an 400 Tagen fehlt ein Zahltag nur, wenn eine Rate bezahlt ist oder dasteht', () async {
      final a = await finanzamt();
      final tage = [for (var i = 0; i < 400; i++) tag(2026, 11, 20 + i)];
      Future<Map<DateTime, List<Zeile>>> alle() async =>
          {for (final t in tage) t: await beide(t)};

      await lauf.oeffne(tage.first, vorschau: 3);
      final ohne = await alle();
      final bezahlt = tag(2027, 9, 10);
      final offen = [tag(2027, 3, 10), tag(2027, 6, 10), tag(2027, 12, 10)];
      for (final t in offen) {
        await u.rate(t, wer: gemeinsam, ausgabeId: a);
      }
      await u.rate(bezahlt, wer: gemeinsam, ausgabeId: a, bezahltAm: bezahlt);
      await lauf.oeffne(tage.first, vorschau: 3);
      final mit = await alle();

      var gedeckt = 0, sichtbar = 0;
      for (final t in tage) {
        for (final zeile in ohne[t]!) {
          if (mit[t]!.contains(zeile)) {
            sichtbar++;
            continue;
          }
          gedeckt++;
          final nah = [bezahlt, ...offen]
              .singleWhere((r) => r.difference(zeile.$2).inDays.abs() <= 45);
          expect(nah == bezahlt || mit[t]!.contains((ratentext(2027), nah)), isTrue,
              reason: '$t');
        }
        // Dazu kommen nur Raten, kein anderer Zahltag.
        expect(ohne[t], containsAll([for (final z in mit[t]!) if (z.$1 == zahltext) z]));
      }
      expect(gedeckt, greaterThan(100));
      expect(sichtbar, greaterThan(0));
    });

    test('nach dem Steuerjahr fällig steht die Rate neben dem Zahltag', () async {
      final a = await finanzamt();
      // Der 15.04.2028 ist der Samstag vor Ostern.
      await u.rate(tag(2028, 4, 15), steuerjahr: 2027, wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2028, 4, 1));
      expect(await beide(tag(2028, 4, 1)), [
        (ratentext(2027), tag(2028, 4, 18)),
        (zahltext, tag(2028, 5, 15)),
      ]);
    });

    test('von zwei gleichnamigen Ausgaben deckt die Rate einen Zahltag der eigenen', () async {
      final markus = await finanzamt();
      final petra = await finanzamt();
      for (final id in [markus, petra]) {
        await u.db.into(u.db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
              ausgabeId: id,
              gueltigAb: tag(2027, 7, 1),
              betrag: 300,
            ));
      }
      await u.rate(tag(2027, 6, 10), wer: gemeinsam, ausgabeId: markus);
      await lauf.oeffne(tag(2027, 5, 10));
      expect([
        for (final t in (await lauf.am(tag(2027, 5, 10))).termine)
          if (t.eintrag.art == faellig) (t.eintrag.kennung, t.datum),
      ], [
        ('$markus', tag(2027, 5, 15)),
        ('$petra', tag(2027, 5, 15)),
        ('$petra', tag(2027, 7, 1)),
      ]);
    });
  });

  group('Vorauszahlungen nicht lesbar oder noch nicht da', () {
    /// Die Abgabefrist 2026 und die Raten, dazu die Jahre mit Fehler.
    Future<(List<Terminart?>, Set<int>)> fristUndRaten() async {
      await lauf.oeffne(tag(2027, 2, 10));
      // Diese Liste wartet auf alle Steuerjahre.
      final liste = await u.wert(vormerktermineProvider);
      return (
        [
          for (final t in liste.termine)
            if ({rate, Terminart.steuererklaerung}.contains(t.eintrag.art)) t.eintrag.art,
        ],
        {...u.container.read(offeneErklaerungenProvider).requireValue.fehler.keys},
      );
    }

    Future<void> pflichtjahr() async {
      await u.einstellungForm(Steuerform.unverheiratet);
      await u.lohn(2026, p1);
      await u.erklaerung(
        2026,
        p1,
        const SteuererklaerungenCompanion(abgabepflicht: Value('pflicht')),
      );
      await u.rate(tag(2027, 3, 10));
    }

    test('mit lesbaren Raten stehen Rate und Abgabefrist da', () async {
      await pflichtjahr();
      final (arten, jahre) = await fristUndRaten();
      expect(arten, [rate, Terminart.steuererklaerung]);
      expect(jahre, isEmpty);
    });

    test('ohne lesbare Raten rechnet kein Steuerjahr: Auch die Abgabefrist fehlt', () async {
      await pflichtjahr();
      await u.db.customStatement(
        'ALTER TABLE steuervorauszahlungen RENAME COLUMN faellig_am TO weg',
      );
      final (arten, jahre) = await fristUndRaten();
      expect(arten, isEmpty);
      expect(jahre, contains(2026));
      // Vorgemerkt wird trotzdem, und die Frist nennt nur der Fehler ihres Jahres.
      expect(u.container.read(vormerktermineProvider).hasValue, isTrue);
      expect(u.container.read(fehlendeTerminartenProvider), {rate});
    });

    test('ein nicht lesbarer Steuerbeleg nimmt keine Rate mit, und keine gilt als nicht lesbar',
        () async {
      await pflichtjahr();
      await u.beleg(tag(2026, 11, 18), 100);
      await u.db.customStatement("UPDATE steuerbelege SET datum = '2026-11-18 00:00:00'");
      final (arten, jahre) = await fristUndRaten();
      expect(arten, [rate]);
      expect(jahre, contains(2026));
      expect(u.container.read(fehlendeTerminartenProvider), isEmpty);
    });

    test('eine Rate mit beschädigtem Betrag nimmt nur die Frist ihres Steuerjahres mit',
        () async {
      await pflichtjahr();
      final am = tag(2026, 12, 10);
      await u.rate(am, einkommensteuer: double.infinity, bezahltAm: am);
      final (arten, jahre) = await fristUndRaten();
      expect(arten, [rate]);
      expect(jahre, {2026});
      expect(u.container.read(fehlendeTerminartenProvider), isEmpty);
    });

    test('ein Lesefehler nimmt nur die Raten mit', () async {
      final a = await finanzamt();
      await u.rate(tag(2027, 3, 10), wer: gemeinsam, ausgabeId: a);
      await u.db.customStatement(
        'ALTER TABLE steuervorauszahlungen RENAME COLUMN faellig_am TO weg',
      );
      await lauf.oeffne(tag(2027, 2, 10));
      expect(u.container.read(vorauszahlungslagenProvider).hasError, isTrue);
      expect(await beide(tag(2027, 2, 10)), [(zahltext, tag(2027, 2, 15))]);
      expect(u.container.read(vormerktermineProvider).requireValue.termine, hasLength(1));
      expect(u.container.read(fehlendeTerminartenProvider), {rate});
    });

    test('ohne Wert lädt die Liste; beim Nachladen bleibt sie, ein Fehler schlägt den alten Wert',
        () async {
      final a = await finanzamt();
      await u.rate(tag(2027, 3, 10), wer: gemeinsam, ausgabeId: a);
      await lauf.oeffne(tag(2027, 2, 10));
      final lagen = u.container.read(vorauszahlungslagenProvider);

      AsyncValue<List<Vorauszahlungslage>> stand = lagen;
      await lauf.oeffne(
        tag(2027, 2, 10),
        dazu: [vorauszahlungslagenProvider.overrideWith((ref) => stand)],
      );
      AsyncValue<Terminliste> setze(AsyncValue<List<Vorauszahlungslage>> neu) {
        stand = neu;
        u.container.invalidate(vorauszahlungslagenProvider);
        return u.container.read(terminlisteProvider);
      }

      List<Terminart?> arten(AsyncValue<Terminliste> liste) =>
          [for (final t in liste.requireValue.termine) t.eintrag.art];

      expect(u.container.read(fehlendeTerminartenProvider), isEmpty);
      final laedt = setze(const AsyncLoading());
      expect((laedt.isLoading, laedt.hasValue), (true, false));
      expect(u.container.read(fehlendeTerminartenProvider), isEmpty);

      // ignore: invalid_use_of_internal_member
      expect(arten(setze(const AsyncLoading<List<Vorauszahlungslage>>().copyWithPrevious(lagen))),
          [rate]);

      final fehler = AsyncError<List<Vorauszahlungslage>>(StateError('weg'), StackTrace.empty)
          // ignore: invalid_use_of_internal_member
          .copyWithPrevious(lagen);
      expect((fehler.hasError, fehler.hasValue), (true, true));
      expect(arten(setze(fehler)), [faellig]);
      expect(u.container.read(fehlendeTerminartenProvider), {rate});
    });
  });
}
