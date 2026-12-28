// Eine Betriebskostenabrechnung, eine Hausgeldabrechnung und ein eigenes Haus mit
// Kostenarten – die Beispiele für alles, was eine einzelne Abrechnung zeigt.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';

import '../data/erste_wohnung.dart';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Trägt zur Abrechnung [eckdaten] eine Kostenart ein.
Future<int> trageKostenartEin(
  AppDatenbank db,
  String kostenart,
  double kosten, {
  int eckdaten = 1,
  String schluessel = 'Direkt / Verbrauch',
  NebenkostenpositionenCompanion mehr = const NebenkostenpositionenCompanion(),
}) =>
    db.into(db.nebenkostenpositionen).insert(mehr.copyWith(
          kostenart: Value(kostenart),
          schluessel: Value(schluessel),
          kostenHaus: Value(kosten),
          eckdatenId: Value(eckdaten),
        ));

/// Betriebskosten 2025 einer gemieteten Wohnung: 2.464,31 € Kosten, davon 262,50 €
/// herausgerechnet, bei 1.920 € Vorauszahlungen; laut Abrechnung 317,61 € Nachzahlung.
Future<void> ladeMietwohnung(
  AppDatenbank db, {
  NebenkosteneckdatenCompanion mehr = const NebenkosteneckdatenCompanion(),
}) async {
  await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
        id: const Value(1),
        abrechnungNr: const Value(1),
        objektId: Value(await ersteWohnung(db)),
        von: Value(_tag(2025, 1, 1)),
        bis: Value(_tag(2025, 12, 31)),
        abrechnungVom: Value(_tag(2026, 10, 8)),
        erhaltenAm: Value(_tag(2026, 10, 15)),
        wohnflaeche: const Value(78.5),
        wohnflaecheHaus: const Value(640),
        personen: const Value(2),
        personenHaus: const Value(19),
        einheiten: const Value(8),
        vorauszahlungMonat: const Value(160),
        ergebnisLautAbrechnung: const Value(-317.61),
        vergleichswert: const Value(2.5),
      ));
  await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(1))).write(mehr);
  await trageKostenartEin(db, 'Grundsteuer', 3200, schluessel: 'Wohnfläche');
  await trageKostenartEin(db, 'Wasser und Abwasser', 4940, schluessel: 'Personen');
  await trageKostenartEin(
    db, 'Hausreinigung', 2560,
    schluessel: 'Wohnfläche',
    mehr: const NebenkostenpositionenCompanion(
      art35a: Value('Haushaltsnah'),
      anteil35a: Value(1),
    ),
  );
  await trageKostenartEin(
    db, 'Schornsteinfeger', 512.35,
    schluessel: 'Einheiten',
    mehr: const NebenkostenpositionenCompanion(
      art35a: Value('Handwerker'),
      anteil35a: Value(1),
    ),
  );
  await trageKostenartEin(
    db, 'Verwaltungskosten', 2100,
    schluessel: 'Einheiten',
    mehr: const NebenkostenpositionenCompanion(
      katalog: Value('verwaltung'),
      umlagefaehig: Value(false),
    ),
  );
  await trageKostenartEin(db, 'Heizung', 911.27);
}

/// Hausgeld 2026 einer Eigentumswohnung mit 87 von 1.000 Miteigentumsanteilen, die zur
/// Hälfte dem Haushalt gehört: Kostenanteil 3.210 € und 600 € für die Rücklage bei
/// 3.600 € Vorschüssen, davon 3.300 € gezahlt. Eine Reparatur kam aus der Rücklage.
Future<void> ladeHausgeld(
  AppDatenbank db, {
  NebenkosteneckdatenCompanion mehr = const NebenkosteneckdatenCompanion(),
}) async {
  final wohnung = await ersteWohnung(db);
  await db
      .update(db.objekte)
      .write(const ObjekteCompanion(wohnform: Value('Eigentumswohnung'), quote: Value(0.5)));
  await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
        id: const Value(1),
        abrechnungNr: const Value(1),
        objektId: Value(wohnung),
        art: const Value('hausgeld'),
        wohnform: const Value('Eigentumswohnung'),
        von: Value(_tag(2026, 1, 1)),
        bis: Value(_tag(2026, 12, 31)),
        erhaltenAm: Value(_tag(2027, 4, 28)),
        beschlussAm: Value(_tag(2027, 5, 20)),
        wohnflaeche: const Value(78),
        wohnflaecheHaus: const Value(960),
        personen: const Value(2),
        personenHaus: const Value(24),
        einheiten: const Value(12),
        meaEigen: const Value(87),
        meaGesamt: const Value(1000),
        quote: const Value(0.5),
        mitQuote: const Value(true),
        vorauszahlungSumme: const Value(3600),
        vorauszahlungAngerechnet: const Value(3300),
        vorauszahlungRuecklage: const Value(600),
        ergebnisLautAbrechnung: const Value(-210),
        vergleichswert: const Value(3.5),
      ));
  await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(1))).write(mehr);
  const anteile = 'Miteigentumsanteile';
  await trageKostenartEin(db, 'Gebäudeversicherung', 8000, schluessel: anteile);
  await trageKostenartEin(
    db, 'Hausmeister', 6000,
    schluessel: anteile,
    mehr: const NebenkostenpositionenCompanion(
      art35a: Value('Haushaltsnah'),
      anteil35a: Value(1),
    ),
  );
  await trageKostenartEin(
    db, 'Dachreparatur', 12000,
    schluessel: anteile,
    mehr: const NebenkostenpositionenCompanion(
      teil: Value('aus_ruecklage'),
      katalog: Value('instandhaltung'),
      art35a: Value('Handwerker'),
      anteil35a: Value(0.5),
    ),
  );
  await trageKostenartEin(db, 'Verwaltung', 5000, schluessel: anteile);
  await trageKostenartEin(db, 'Allgemeinstrom', 5000, schluessel: anteile);
  await trageKostenartEin(db, 'Heizung und Warmwasser', 1122);
}

/// Die Hauskosten 2026 eines eigenen Hauses: 3.000 €, ohne Vorauszahlung.
Future<void> ladeHauskosten(
  AppDatenbank db, {
  NebenkosteneckdatenCompanion mehr = const NebenkosteneckdatenCompanion(),
}) async {
  final wohnung = await ersteWohnung(db);
  await db.update(db.objekte).write(const ObjekteCompanion(wohnform: Value('Eigenheim')));
  await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
        id: const Value(1),
        abrechnungNr: const Value(1),
        objektId: Value(wohnung),
        wohnform: const Value('Eigenheim'),
        von: Value(_tag(2026, 1, 1)),
        bis: Value(_tag(2026, 12, 31)),
        erhaltenAm: Value(_tag(2026, 11, 2)),
        wohnflaeche: const Value(140),
        wohnflaecheHaus: const Value(140),
        personen: const Value(3),
        personenHaus: const Value(3),
      ));
  await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(1))).write(mehr);
  await trageKostenartEin(db, 'Grundsteuer', 480);
  await trageKostenartEin(db, 'Heizöl', 2206);
  await trageKostenartEin(
    db, 'Schornsteinfeger', 314,
    mehr: const NebenkostenpositionenCompanion(
      art35a: Value('Handwerker'),
      anteil35a: Value(0.8),
    ),
  );
}
