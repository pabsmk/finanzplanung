// Der Beispielhaushalt der Nebenkostentests: eine gemietete Wohnung mit sechs
// Kostenarten, dazu kurze Wege zu einzelnen Abrechnungen.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';

const Paragraf35aSaetze saetze2026 =
    (jahr: 2026, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: {});

const Paragraf35aSaetze saetze2027 =
    (jahr: 2027, haushaltsnah: 0.2, handwerker: 0.15, vorlaeufig: {Paragraf35a.handwerker});

/// 78,5 von 640 m², 2 von 19 Personen, 8 Einheiten, 160 € im Monat.
Eckdaten beispieleckdaten({
  Wohnform wohnform = Wohnform.miete,
  DateTime? von,
  DateTime? bis,
  DateTime? nutzungVon,
  DateTime? nutzungBis,
  bool nachMonaten = false,
  double? summe,
  double? laut,
}) =>
    Eckdaten(
      wohnform: wohnform,
      von: von ?? datum(2025, 1, 1),
      bis: bis ?? datum(2025, 12, 31),
      wohnflaeche: 78.5,
      wohnflaecheHaus: 640,
      personen: 2,
      personenHaus: 19,
      einheiten: 8,
      vorauszahlungMonat: 160,
      vorauszahlungSumme: summe,
      ergebnisLautAbrechnung: laut,
      nutzungVon: nutzungVon,
      nutzungBis: nutzungBis,
      nachMonaten: nachMonaten,
    );

const beispielpositionen = [
  Kostenposition(
    kostenart: 'Grundsteuer',
    umlagefaehig: true,
    schluessel: Umlageschluessel.wohnflaeche,
    kostenHaus: 3200,
  ),
  Kostenposition(
    kostenart: 'Wasser & Abwasser',
    umlagefaehig: true,
    schluessel: Umlageschluessel.personen,
    kostenHaus: 4940,
  ),
  Kostenposition(
    kostenart: 'Hausreinigung',
    umlagefaehig: true,
    schluessel: Umlageschluessel.wohnflaeche,
    kostenHaus: 2560,
    art35a: Paragraf35a.haushaltsnah,
    anteil35a: 1,
  ),
  Kostenposition(
    kostenart: 'Schornsteinfeger',
    umlagefaehig: true,
    schluessel: Umlageschluessel.einheiten,
    kostenHaus: 512.35,
    art35a: Paragraf35a.handwerker,
    anteil35a: 1,
  ),
  Kostenposition(
    kostenart: 'Verwaltungskosten',
    umlagefaehig: false,
    schluessel: Umlageschluessel.einheiten,
    kostenHaus: 2100,
  ),
  Kostenposition(
    kostenart: 'Heizkosten',
    umlagefaehig: true,
    schluessel: Umlageschluessel.direkt,
    kostenHaus: 911.27,
  ),
];

/// Eine Position, die ohne Weiteres den vollen Betrag trägt.
Kostenposition position(
  double kosten, {
  String kostenart = 'Heizkosten',
  Umlageschluessel? schluessel = Umlageschluessel.direkt,
  bool umlagefaehig = true,
  bool ausRuecklage = false,
  double? laut,
  Zeitanteil? zeitanteil,
}) =>
    Kostenposition(
      kostenart: kostenart,
      umlagefaehig: umlagefaehig,
      schluessel: schluessel,
      kostenHaus: kosten,
      ausRuecklage: ausRuecklage,
      anteilLautAbrechnung: laut,
      zeitanteil: zeitanteil,
    );

Nebenkostenergebnis rechne(
  Eckdaten eckdaten,
  List<Kostenposition> positionen, {
  Paragraf35aSaetze saetze = saetze2026,
}) =>
    berechneNebenkosten(eckdaten: eckdaten, positionen: positionen, saetze: saetze);

/// Eine gerechnete Abrechnung mit Nummer und Wohnung.
Nebenkostenabrechnung abrechnung(
  int id,
  Eckdaten eckdaten, {
  List<Kostenposition> positionen = const [],
  int? wohnung = 1,
  int? berichtigt,
}) =>
    Nebenkostenabrechnung(
      id: id,
      wohnungId: wohnung,
      berichtigtId: berichtigt,
      ergebnis: rechne(eckdaten, positionen),
    );

UnlesbareNebenkosten unlesbar(int id, {int? wohnung = 1, int? berichtigt}) => UnlesbareNebenkosten(
      id: id,
      wohnungId: wohnung,
      berichtigtId: berichtigt,
      fehler: const FormatException('kein Datum'),
    );

/// Das ganze Jahr [jahr].
({DateTime von, DateTime bis}) kalenderjahr(int jahr) =>
    (von: datum(jahr, 1, 1), bis: datum(jahr, 12, 31));

Wohnungsangaben wohnung(
  int id,
  String name, {
  Wohnform nutzung = Wohnform.miete,
  bool pauschale = false,
  DateTime? einzug,
  DateTime? auszug,
}) =>
    (
      id: id,
      name: name,
      nutzung: nutzung,
      pauschale: pauschale,
      eingezogenAm: einzug,
      beendetAm: auszug,
    );
