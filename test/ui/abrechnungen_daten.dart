// Vier Abrechnungen in zwei Wohnungen – ein Datenstand für die Tests aller
// Module, die Nebenkosten lesen.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';

/// Nummern der beiden Wohnungen.
typedef Wohnungspaar = ({int wohnung, int ferienhaus});

/// Trägt eine Abrechnung über das ganze [jahr] unter der Nummer [id] ein. Der
/// Betrag nach § 35a steht als eigene Kostenart da; [getragen] ist, was der
/// Haushalt davon selbst bezahlt hat.
Future<void> trageAbrechnungEin(
  AppDatenbank db,
  int id, {
  required int? wohnung,
  required int jahr,
  double? laut,
  DateTime? zugang,
  DateTime? beschluss,
  int? berichtigt,
  String art = 'beides',
  double? quote,
  double handwerker = 0,
  double? getragen,
}) async {
  await db.into(db.nebenkosteneckdaten).insertOnConflictUpdate(NebenkosteneckdatenCompanion(
        id: Value(id),
        abrechnungNr: Value(id),
        objektId: Value(wohnung),
        berichtigtId: Value(berichtigt),
        art: Value(art),
        wohnform: Value(art == 'hausgeld' ? 'Eigentumswohnung' : 'Miete'),
        von: Value(DateTime.utc(jahr)),
        bis: Value(DateTime.utc(jahr, 12, 31)),
        erhaltenAm: Value(zugang),
        beschlussAm: Value(beschluss),
        ergebnisLautAbrechnung: Value(laut),
        quote: Value(quote),
        mitQuote: Value(quote == null ? null : true),
        paragraf35aGetragenHandwerker: Value(getragen),
      ));
  if (handwerker == 0) return;
  await NebenkostenRepository(db).speicherePosition(
    NebenkostenpositionenCompanion.insert(
      kostenart: 'Schornsteinfeger',
      schluessel: 'Direkt / Verbrauch',
      kostenHaus: Value(handwerker),
      art35a: const Value('Handwerker'),
      anteil35a: const Value(1),
    ),
    eckdatenId: id,
  );
}

/// Zur vorhandenen Wohnung kommt [name] dazu, eine Eigentumswohnung.
Future<Wohnungspaar> legeZweiWohnungenAn(AppDatenbank db, {String name = 'Ferienhaus'}) async {
  final erste = (await db.select(db.objekte).get()).first.id;
  final zweite = await db.into(db.objekte).insert(ObjekteCompanion.insert(
        name: name,
        wohnform: const Value('Eigentumswohnung'),
        quote: const Value(0.5),
      ));
  return (wohnung: erste, ferienhaus: zweite);
}

/// Die Wohnung mit den Abrechnungen 2025 und 2026, die zweite berichtigt, dazu
/// das Hausgeld des Ferienhauses 2026, das zur Hälfte dem Haushalt gehört.
Future<Wohnungspaar> ladeVierAbrechnungen(AppDatenbank db, {String name = 'Ferienhaus'}) async {
  final w = await legeZweiWohnungenAn(db, name: name);
  await trageAbrechnungEin(
    db, 1,
    wohnung: w.wohnung, jahr: 2025, laut: 45,
    zugang: DateTime.utc(2026, 10, 15), handwerker: 90,
  );
  await trageAbrechnungEin(
    db, 2,
    wohnung: w.wohnung, jahr: 2026, laut: -300,
    zugang: DateTime.utc(2027, 6, 15), handwerker: 200,
  );
  await trageAbrechnungEin(
    db, 3,
    wohnung: w.wohnung, jahr: 2026, laut: -120, berichtigt: 2,
    zugang: DateTime.utc(2027, 11, 20), handwerker: 180,
  );
  await trageAbrechnungEin(
    db, 4,
    wohnung: w.ferienhaus, jahr: 2026, laut: -200, art: 'hausgeld', quote: 0.5,
    beschluss: DateTime.utc(2027, 5, 20), handwerker: 128.08, getragen: 64.04,
  );
  return w;
}
