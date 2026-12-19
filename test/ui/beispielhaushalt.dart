import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

/// Stichtag des Beispielhaushalts.
final beispielStichtag = DateTime.utc(2026, 11, 20);

/// Uhr der App im Beispielhaushalt.
final beispielUhrzeit = DateTime(2026, 11, 20, 8);

/// Die ids der fünf Konten des Beispielhaushalts.
typedef Beispielkonten = ({int giro, int haushalt, int visa, int tagesgeld, int karteAlt});

/// Schreibt den Beispielhaushalt in [db] (eine neue Datenbank mit dem
/// Bestandskonto id 1). Ohne Einlesevorgänge bleibt `importlaeufe` leer.
///
/// Fünf Konten mit Anfangsstand, Bewegungen bis zum 19.11.2026, Abgleiche und
/// fünf offene Importzeilen auf „Giro Alltag“. Am 20.11.2026 stehen die
/// Konten bei 3.484,40 €, 727,65 €, -318,75 €, 9.896,40 € und 0,00 €.
Future<Beispielkonten> legeBeispielhaushaltAn(
  AppDatenbank db, {
  bool mitEinlesevorgaengen = true,
}) async {
  DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

  for (final (rolle, name) in [(gezahltVonPerson1, 'Jana'), (gezahltVonPerson2, 'Tom')]) {
    await (db.update(db.personen)..where((p) => p.person.equals(rolle)))
        .write(PersonenCompanion(name: Value(name)));
  }
  for (final (name, kategorie, betrag) in [
    ('Strom Stadtwerke', 'Energie', 95.0),
    ('Miete', 'Wohnen', 1150.0),
    ('Hausrat', 'Versicherungen', 14.90),
  ]) {
    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: name,
          kategorie: kategorie,
          betrag: betrag,
          intervall: 'monatlich',
        ));
  }
  await KrediteRepository(db).speichern(KrediteCompanion(
    name: const Value('Autokredit'),
    bank: const Value('Beispielbank'),
    kreditsumme: const Value(15000),
    zinssatz: const Value(0.049),
    laufzeitMonate: const Value(48),
    ersteRate: Value(tag(2025, 6, 5)),
  ));

  // Konto 1 wird „Giro Alltag“, die übrigen kommen dazu. Die Positionen
  // stehen ausdrücklich da: Maßgeblich ist die Reihenfolge der Liste.
  await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
    name: const Value('Giro Alltag'),
    art: const Value(kontoartGirokonto),
    inhaber: const Value(gezahltVonGemeinsam),
    anfangsstand: const Value(2350),
    anfangsstandAm: Value(tag(2026, 1, 1)),
    kennung: const Value('4471'),
    position: const Value(0),
  ));
  Future<int> konto(
    String name,
    String art,
    String inhaber,
    double anfangsstand,
    DateTime am,
    int position, {
    DateTime? geschlossenAm,
  }) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: name,
            art: art,
            inhaber: Value(inhaber),
            anfangsstand: Value(anfangsstand),
            anfangsstandAm: Value(am),
            position: Value(position),
            geschlossenAm: Value(geschlossenAm),
          ));
  final konten = (
    giro: 1,
    haushalt: await konto(
        'Haushaltskonto', kontoartGemeinschaftskonto, gezahltVonGemeinsam, 1000,
        tag(2026, 7, 1), 1),
    visa: await konto(
        'Visa Beispielbank', kontoartKreditkarte, gezahltVonPerson1, -212.40, tag(2026, 1, 1), 2),
    tagesgeld: await konto('Tagesgeld Beispielbank', kontoartTagesgeld, gezahltVonGemeinsam,
        9000, tag(2026, 1, 1), 3),
    karteAlt: await konto(
        'Karte alt', kontoartKreditkarte, gezahltVonPerson2, -84.10, tag(2025, 12, 1), 4,
        geschlossenAm: tag(2026, 3, 31)),
  );

  Future<void> buchung(
    int? kontoId,
    DateTime datum,
    String typ,
    String kategorie,
    String beschreibung,
    double betrag, {
    int? gegenkonto,
  }) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum,
            beschreibung: beschreibung,
            kategorie: kategorie,
            typ: typ,
            betrag: betrag,
            kontoId: Value(kontoId),
            gegenkontoId: Value(gegenkonto),
          ));
  Future<void> zahlung(
    int? kontoId,
    DateTime datum,
    String zahlungsart,
    String zuordnung,
    String notiz,
    double betrag,
  ) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsart,
            zuordnung: zuordnung,
            betrag: betrag,
            notiz: Value(notiz),
            kontoId: Value(kontoId),
          ));

  const einnahme = buchungstypEinnahme;
  const ausgabe = buchungstypAusgabe;
  const erstattung = buchungstypErstattung;
  const abgang = buchungstypUmbuchungAbgang;
  const zugang = buchungstypUmbuchungZugang;
  const umbuchung = buchungskategorieUmbuchung;
  final (:giro, :haushalt, :visa, :tagesgeld, :karteAlt) = konten;

  // Giro Alltag; die drei Zeilen vom Dezember 2025 stammen aus der Zeit vor
  // den Konten und liegen vor dem Anfangsdatum.
  await zahlung(null, tag(2025, 12, 5), zahlungsartVertrag, 'Miete', 'Miete Dezember', 1150);
  await buchung(null, tag(2025, 12, 15), einnahme, 'Gehalt', 'Gehalt Dezember', 3250);
  await buchung(null, tag(2025, 12, 20), ausgabe, 'Lebensmittel', 'Frischmarkt', 80);
  await buchung(giro, tag(2026, 8, 31), einnahme, 'Gehalt',
      'Sammelbuchung Januar bis August', 568.30);
  await buchung(giro, tag(2026, 10, 31), ausgabe, 'Sonstiges',
      'Sammelbuchung September und Oktober', 116.85);
  await buchung(giro, tag(2026, 11, 2), einnahme, 'Gehalt', 'Gehalt Muster GmbH', 3250);
  await buchung(giro, tag(2026, 11, 2), abgang, umbuchung, 'Umbuchung Haushaltskonto', 400,
      gegenkonto: haushalt);
  await buchung(giro, tag(2026, 11, 3), ausgabe, 'Sparen & Vorsorge', 'Sparrate Tagesgeld', 300,
      gegenkonto: tagesgeld);
  await zahlung(
      giro, tag(2026, 11, 3), zahlungsartVertrag, 'Strom Stadtwerke', 'Abschlag Strom', 95);
  await zahlung(giro, tag(2026, 11, 5), zahlungsartVertrag, 'Miete', 'Miete November', 1150);
  await zahlung(
      giro, tag(2026, 11, 5), zahlungsartKreditrate, 'Autokredit', 'Rate Autokredit', 310);
  await buchung(giro, tag(2026, 11, 14), abgang, umbuchung, 'Visa-Abrechnung Oktober', 297.15,
      gegenkonto: visa);
  await zahlung(
      giro, tag(2026, 11, 18), zahlungsartVertrag, 'Hausrat', 'Hausrat Muster AG', 14.90);

  // Haushaltskonto
  await buchung(haushalt, tag(2026, 9, 30), ausgabe, 'Lebensmittel',
      'Sammelbuchung Juli bis September', 420);
  await buchung(haushalt, tag(2026, 10, 31), ausgabe, 'Lebensmittel',
      'Sammelbuchung Oktober', 127.69);
  await buchung(haushalt, tag(2026, 11, 2), zugang, umbuchung, 'Umbuchung von Giro Alltag', 400,
      gegenkonto: giro);
  await buchung(haushalt, tag(2026, 11, 5), ausgabe, 'Lebensmittel', 'Frischmarkt', 86.40);
  await buchung(
      haushalt, tag(2026, 11, 9), erstattung, 'Lebensmittel', 'Frischmarkt Retoure', 12.49);
  await buchung(haushalt, tag(2026, 11, 16), ausgabe, 'Freizeit & Urlaub', 'Kino Lichtspiele', 32);
  await buchung(haushalt, tag(2026, 11, 19), ausgabe, 'Sonstiges', 'Drogerie am Eck', 18.75);

  // Visa Beispielbank
  await buchung(visa, tag(2026, 10, 31), ausgabe, 'Sonstiges',
      'Sammelbuchung Januar bis Oktober', 84.75);
  await buchung(visa, tag(2026, 11, 7), ausgabe, 'Sonstiges', 'Online-Shop Bestellung', 189.99);
  await buchung(visa, tag(2026, 11, 10), ausgabe, 'Mobilität', 'Bahn Ticket', 49.90);
  await buchung(
      visa, tag(2026, 11, 12), ausgabe, 'Gesundheit & Pflege', 'Apotheke am Markt', 23.80);
  await buchung(visa, tag(2026, 11, 14), zugang, umbuchung, 'Visa-Abrechnung Oktober', 297.15,
      gegenkonto: giro);
  await buchung(visa, tag(2026, 11, 15), ausgabe, 'Mobilität', 'Tankstelle Süd', 55.06);

  // Tagesgeld Beispielbank
  await buchung(tagesgeld, tag(2026, 6, 30), einnahme, 'Kapitalerträge',
      'Sammelbuchung Januar bis Juni', 300);
  await buchung(tagesgeld, tag(2026, 10, 31), einnahme, 'Kapitalerträge',
      'Sammelbuchung Juli bis Oktober', 288.30);
  await buchung(tagesgeld, tag(2026, 11, 3), zugang, umbuchung, 'Sparrate von Giro Alltag', 300,
      gegenkonto: giro);
  await buchung(tagesgeld, tag(2026, 11, 18), einnahme, 'Kapitalerträge', 'Zinsen November', 8.10);

  // Karte alt: Die beiden Zugänge haben auf Giro Alltag keine eigene
  // Gegenbuchung; der Abgang steckt in der Sammelbuchung vom 31.08.2026.
  await buchung(karteAlt, tag(2025, 12, 15), ausgabe, 'Sonstiges', 'Jahresabo', 12.30);
  await buchung(karteAlt, tag(2026, 1, 12), zugang, umbuchung, 'Ausgleich von Giro Alltag',
      96.40, gegenkonto: giro);
  await buchung(karteAlt, tag(2026, 3, 20), ausgabe, 'Sonstiges', 'Jahresgebühr', 12.90);
  await buchung(karteAlt, tag(2026, 4, 3), zugang, umbuchung, 'Ausgleich von Giro Alltag', 12.90,
      gegenkonto: giro);

  // Abgleiche: Der vom 31.10.2026 auf Giro Alltag weicht um -18,50 € ab.
  for (final (kontoId, datum, stand) in [
    (giro, tag(2026, 8, 31), 2918.30),
    (giro, tag(2026, 10, 31), 2782.95),
    (haushalt, tag(2026, 9, 30), 580.0),
    (tagesgeld, tag(2026, 6, 30), 9300.0),
  ]) {
    await db.into(db.kontoabgleiche).insert(
        KontoabgleicheCompanion.insert(kontoId: kontoId, datum: datum, kontostand: stand));
  }

  int? giroNovember;
  if (mitEinlesevorgaengen) {
    Future<int> lauf(
      int kontoId,
      String datei,
      DateTime eingelesenAm,
      DateTime von,
      DateTime bis, {
      required int neu,
      int bekannt = 0,
      int vorgemerkt = 0,
      int vorAnfang = 0,
      required double bankstand,
      required DateTime bankstandAm,
    }) =>
        db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
              kontoId: kontoId,
              dateiname: Value(datei),
              eingelesenAm: eingelesenAm,
              von: von,
              bis: bis,
              gelesen: Value(neu + bekannt + vorAnfang),
              neu: Value(neu),
              bekannt: Value(bekannt),
              vorgemerkt: Value(vorgemerkt),
              vorAnfang: Value(vorAnfang),
              bankstand: Value(bankstand),
              bankstandAm: Value(bankstandAm),
            ));
    await lauf(giro, 'giro_2026-10-11.csv', tag(2026, 11, 16), tag(2026, 10, 1),
        tag(2026, 11, 15),
        neu: 41, bankstand: 3499.30, bankstandAm: tag(2026, 11, 15));
    giroNovember = await lauf(giro, 'giro_2026-11.csv', tag(2026, 11, 20), tag(2026, 11, 1),
        tag(2026, 11, 19),
        neu: 5, bekannt: 7, vorgemerkt: 1, bankstand: 3429.31, bankstandAm: tag(2026, 11, 19));
    await lauf(visa, 'visa_2026-10.csv', tag(2026, 11, 5), tag(2026, 10, 1), tag(2026, 10, 31),
        neu: 18, vorgemerkt: 2, bankstand: -297.15, bankstandAm: tag(2026, 10, 31));
    await lauf(haushalt, 'haushalt_2026-07.csv', tag(2026, 7, 3), tag(2026, 6, 15),
        tag(2026, 7, 2),
        neu: 3, vorAnfang: 6, bankstand: 1000, bankstandAm: tag(2026, 7, 2));
  }

  // Offene Importzeilen auf Giro Alltag. Die Hausrat-Zeile vom 18.11. gilt
  // als bereits erfasst; die übrigen vier ergeben zusammen -55,09 € – genau
  // die Abweichung des Bankstands vom 19.11.2026.
  for (final (datum, text, betrag) in [
    (tag(2026, 11, 16), 'Baeckerei Korn Filiale 3', -6.80),
    (tag(2026, 11, 17), 'Tankstelle Nord Kartenzahlung', -58.20),
    (tag(2026, 11, 17), 'Ruecklastschrift Fitnessstudio Aktiv', 29.90),
    (tag(2026, 11, 18), 'Muster AG Versicherung Hausrat 11/2026', -14.90),
    (tag(2026, 11, 18), 'Muster Telekom Mobilfunk 11/2026', -19.99),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(giro),
          importlaufId: Value(giroNovember),
        ));
  }
  return konten;
}

/// [starteApp] mit Uhr 20.11.2026 08:00, Stichtag 20.11.2026 und dem
/// Beispielhaushalt.
Future<(AppDatenbank, Beispielkonten)> starteBeispielhaushalt(
  WidgetTester tester, {
  bool mitEinlesevorgaengen = true,
  List<Override> ueberschreiben = const [],
}) async {
  late Beispielkonten konten;
  final db = await starteApp(
    tester,
    uhr: () => beispielUhrzeit,
    ueberschreiben: [stichtagProvider.overrideWithValue(beispielStichtag), ...ueberschreiben],
    vorbereiten: (db) async {
      konten = await legeBeispielhaushaltAn(db, mitEinlesevorgaengen: mitEinlesevorgaengen);
    },
  );
  return (db, konten);
}
