// Ohne neue Angaben rechnet die Abrechnung wie vor den neuen Feldern: Eine
// Abschrift der früheren Rechnung und die heutige liefern über ein Raster
// krummer Eingaben denselben vollen Zahlentext.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/excel/runden.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:flutter_test/flutter_test.dart';

const Paragraf35aSaetze _saetze =
    (jahr: 2027, haushaltsnah: 0.2, handwerker: 0.15, vorlaeufig: {});

bool _istLeer(double wert) => round(wert, 2) == 0;

double? _veraenderung(double neu, double vorjahr) {
  if (_istLeer(vorjahr)) return null;
  final anteil = neu / vorjahr - 1;
  return anteil.isFinite ? anteil : null;
}

const _herausgerechnet = 'herausgerechnet';
const _gestiegen = 'gestiegen';
const _ohneHinweis = 'ohne Hinweis';

/// Ein Zeitraum, der am 28.02. vor einem Schaltjahr endet, reicht für den Zugang
/// jetzt bis zum 29.02.; früher stand dort der 28.02.
final _endeVorSchaltjahr = datum(2027, 2, 28);

/// Die frühere Rechnung, Zeile für Zeile als Text.
List<String> _frueher(Eckdaten e, List<Kostenposition> positionen, double hh, double hw) {
  final mieter = e.wohnform == Wohnform.miete;

  double anteil(Kostenposition p) {
    if (!mieter) return p.kostenHaus;
    return switch (p.schluessel) {
      Umlageschluessel.wohnflaeche =>
        _istLeer(e.wohnflaecheHaus) ? 0 : p.kostenHaus * e.wohnflaeche / e.wohnflaecheHaus,
      Umlageschluessel.personen =>
        e.personenHaus == 0 ? 0 : p.kostenHaus * e.personen / e.personenHaus,
      Umlageschluessel.einheiten => e.einheiten == 0 ? 0 : p.kostenHaus / e.einheiten,
      Umlageschluessel.direkt => p.kostenHaus,
      _ => 0,
    };
  }

  final zeilen = [
    for (final p in positionen)
      () {
        final mein = anteil(p);
        final veraenderung = _veraenderung(mein, p.vorjahrAnteil ?? 0);
        return (
          position: p,
          mein: mein,
          betrag35a: p.art35a == Paragraf35a.keine ? 0.0 : round(mein * p.anteil35a, 2),
          veraenderung: veraenderung,
          // Zu einem Anteil, der sich nicht in Cent ausdrücken lässt, sagt die
          // heutige Rechnung nicht mehr „gestiegen“.
          hinweis: mieter && !p.umlagefaehig
              ? _herausgerechnet
              : veraenderung != null && veraenderung > 0.1 && (mein * 100).isFinite
                  ? _gestiegen
                  : _ohneHinweis,
        );
      }(),
  ];
  double summe35a(Paragraf35a art) =>
      zeilen.where((z) => z.position.art35a == art).fold(0, (s, z) => s + z.betrag35a);
  final monate = e.von == null || e.bis == null || e.bis!.isBefore(e.von!)
      ? 0
      : datedifMonate(e.von!, plusTage(e.bis!, 1));
  final vorauszahlungen = e.vorauszahlungMonat * monate;
  final double kostenHaus = zeilen.fold(0, (s, z) => s + z.position.kostenHaus);
  final double kostenGesamt = zeilen.fold(0, (s, z) => s + z.mein);
  final double vorjahrGesamt = zeilen.fold(0, (s, z) => s + (z.position.vorjahrAnteil ?? 0));
  final double nichtUmlagefaehig = !mieter
      ? 0
      : zeilen.where((z) => !z.position.umlagefaehig).fold(0, (s, z) => s + z.mein);
  final abrechenbar = kostenGesamt - nichtUmlagefaehig;
  final double jeQm = _istLeer(e.wohnflaeche) || monate == 0
      ? 0
      : abrechenbar / e.wohnflaeche / monate;
  String empfohlen() => _text(() => monate == 0 ? 0.0 : roundUp(abrechenbar / monate / 5) * 5);
  final zugangBis = switch (e.bis) {
    final bis? when mieter =>
      bis == _endeVorSchaltjahr ? datum(2028, 2, 29) : edate(bis, 12),
    _ => null,
  };
  return [
    for (final z in zeilen) '${z.mein} ${z.betrag35a} ${z.veraenderung} ${z.hinweis}',
    '${monate.toDouble()} $vorauszahlungen $kostenHaus $kostenGesamt $vorjahrGesamt',
    '${zeilen.isNotEmpty && kostenHaus == 0}',
    '${_veraenderung(kostenGesamt, vorjahrGesamt)}',
    '$nichtUmlagefaehig $abrechenbar ${vorauszahlungen - abrechenbar}',
    '${mieter ? vorauszahlungen - kostenGesamt : null}',
    '$jeQm ${jeQm > e.vergleichswert * 1.1}',
    empfohlen(),
    _text(() =>
        (monate == 0 ? 0.0 : roundUp(abrechenbar / monate / 5) * 5) - e.vorauszahlungMonat),
    '${summe35a(Paragraf35a.haushaltsnah)} ${summe35a(Paragraf35a.handwerker)}',
    '${round(summe35a(Paragraf35a.haushaltsnah) * hh + summe35a(Paragraf35a.handwerker) * hw, 2)}',
    '$zugangBis ${!mieter || e.erhaltenAm == null ? null : edate(e.erhaltenAm!, 12)}',
    '${zugangBis == null || e.erhaltenAm == null ? null : !e.erhaltenAm!.isAfter(zugangBis)}',
  ];
}

/// Dieselben Zeilen aus der heutigen Rechnung.
List<String> _heute(Nebenkostenergebnis e) => [
      for (final p in e.positionen)
        '${p.meinAnteil} ${p.betrag35a} ${p.veraenderung} ${_hinweis(p)}',
      '${e.monate} ${e.vorauszahlungen} ${e.kostenHaus} ${e.kostenGesamt} ${e.vorjahrGesamt}',
      '${e.kostenFehlen}',
      '${e.veraenderungGesamt}',
      '${e.herausgerechnet} ${e.abrechenbar} ${e.nachgerechnet}',
      '${e.ohneHerausrechnen}',
      '${e.kostenProQmMonat} ${e.ueberVergleichswert}',
      _text(() => e.rechnerischeVorauszahlung!),
      _text(() => e.anpassung!),
      '${e.summe35a(Paragraf35a.haushaltsnah)} ${e.summe35a(Paragraf35a.handwerker)}',
      '${e.steuerermaessigung}',
      '${e.zugangBis} ${e.einwendungenBis}',
      '${switch (zugangspruefung(e)) { null => null, final z => z.lage == Zugangslage.innerhalb }}',
    ];

String _hinweis(Positionsergebnis p) {
  if (p.hinweise.any((h) => h is NichtMitgezaehlt && h.herausgerechnet)) return _herausgerechnet;
  return p.hinweise.any((h) => h is Gestiegen) ? _gestiegen : _ohneHinweis;
}

/// Der volle Zahlentext oder die Art des Fehlers.
String _text(double Function() rechne) {
  try {
    return '${rechne()}';
  } on Object catch (fehler) {
    return '${fehler.runtimeType}';
  }
}

/// Alle Positionen, die sich aus krummen und unbrauchbaren Werten ergeben.
List<Kostenposition> _positionen() {
  const kosten = [0.0, 0.004, 100 / 3, 512.35, -87.654321, 1e15];
  const vorjahre = [null, 0.0, 0.003, 11.1, 463.7];
  const schluessel = [
    Umlageschluessel.wohnflaeche,
    Umlageschluessel.personen,
    Umlageschluessel.einheiten,
    Umlageschluessel.direkt,
    null,
  ];
  var i = 0;
  return [
    for (final k in kosten)
      for (final v in vorjahre)
        for (final s in schluessel)
          Kostenposition(
            kostenart: 'Kosten ${++i}',
            umlagefaehig: i % 7 != 0,
            schluessel: s,
            kostenHaus: k,
            vorjahrAnteil: v,
            art35a: Paragraf35a.values[i % 3],
            anteil35a: const [0.0, 1 / 3, 0.875, 1.0][i % 4],
          ),
  ];
}

void main() {
  test('Raster krummer Eingaben: voller Zahlentext gleich', () {
    final alle = _positionen();
    final listen = [
      const <Kostenposition>[],
      [alle.first],
      for (var i = 0; i < alle.length; i += 6) alle.skip(i).take(6).toList(),
      [for (final p in alle) if (p.kostenHaus.abs() < 1000) p],
    ];
    final zeiten = <(DateTime?, DateTime?, DateTime?)>[
      (null, null, null),
      (datum(2025, 1, 1), datum(2025, 12, 31), datum(2026, 10, 15)),
      (datum(2025, 3, 15), datum(2026, 2, 28), datum(2027, 3, 1)),
      (datum(2027, 3, 1), datum(2028, 2, 29), null),
      (datum(2026, 12, 31), datum(2026, 1, 1), datum(2027, 1, 1)),
      (null, datum(2027, 2, 28), datum(2028, 2, 29)),
    ];
    var faelle = 0;
    for (final wohnform in [Wohnform.miete, Wohnform.eigenheim]) {
      for (final (von, bis, zugang) in zeiten) {
        for (final (flaeche, haus) in [(0.0, 0.0), (78.5, 640.0), (61.37, 0.004), (0.004, 333.3)]) {
          for (final (personen, personenHaus, einheiten) in [(2, 19, 8), (1, 0, 0), (3, 7, 3)]) {
            for (final monatlich in [0.0, 160.0, 133.33]) {
              final e = Eckdaten(
                wohnform: wohnform,
                von: von,
                bis: bis,
                erhaltenAm: zugang,
                wohnflaeche: flaeche,
                wohnflaecheHaus: haus,
                personen: personen,
                personenHaus: personenHaus,
                einheiten: einheiten,
                vorauszahlungMonat: monatlich,
                vergleichswert: 2.51,
              );
              for (final positionen in listen) {
                final heute = berechneNebenkosten(
                  eckdaten: e,
                  positionen: positionen,
                  saetze: _saetze,
                );
                expect(_heute(heute), _frueher(e, positionen, 0.2, 0.15));
                faelle++;
              }
            }
          }
        }
      }
    }
    expect(faelle, 2 * 6 * 4 * 3 * 3 * listen.length);
  });

  test('unbrauchbare Beträge verhalten sich gleich', () {
    for (final kosten in [double.infinity, double.negativeInfinity, double.nan, 1e308]) {
      for (final wohnform in [Wohnform.miete, Wohnform.eigenheim]) {
        final e = Eckdaten(
          wohnform: wohnform,
          von: datum(2025, 1, 1),
          bis: datum(2025, 12, 31),
          wohnflaeche: 78.5,
          wohnflaecheHaus: 640,
          vorauszahlungMonat: 160,
        );
        final positionen = [
          for (final s in [Umlageschluessel.wohnflaeche, Umlageschluessel.direkt])
            Kostenposition(
              kostenart: 'Grundsteuer',
              umlagefaehig: true,
              schluessel: s,
              kostenHaus: kosten,
              vorjahrAnteil: 100,
            ),
        ];
        final heute = berechneNebenkosten(
          eckdaten: e,
          positionen: positionen,
          saetze: const (jahr: 2026, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: {}),
        );
        expect(_heute(heute), _frueher(e, positionen, 0.2, 0.2));
      }
    }
  });
}
