import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../einstellungen/einstellungen_anbieter.dart';

final nebenkostenRepositoryProvider = Provider<NebenkostenRepository>(
  (ref) => NebenkostenRepository(ref.watch(datenbankProvider)),
);

final _eckdatenProvider = StreamProvider<NebenkosteneckdatenZeile?>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachteEckdaten(),
);

final _positionenProvider = StreamProvider<List<NebenkostenpositionZeile>>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachtePositionen(),
);

/// Die Nebenkostenabrechnung mit ihrem Ergebnis.
class Nebenkostenuebersicht {
  const Nebenkostenuebersicht({
    required this.eckdaten,
    required this.positionen,
    required this.ergebnis,
  });

  /// Die gespeicherten Eckdaten; `null`, solange noch nichts eingetragen ist.
  final NebenkosteneckdatenZeile? eckdaten;

  /// Die gespeicherten Positionen – in derselben Reihenfolge wie
  /// `ergebnis.positionen`.
  final List<NebenkostenpositionZeile> positionen;
  final Nebenkostenergebnis ergebnis;
}

/// Ermäßigungssatz nach § 35a EStG, falls der Parameter fehlt.
const _quoteVorgabe = 0.2;

/// Die geprüfte Nebenkostenabrechnung.
final nebenkostenProvider = Provider<AsyncValue<Nebenkostenuebersicht>>((ref) {
  final eckdaten = ref.watch(_eckdatenProvider);
  final positionen = ref.watch(_positionenProvider);
  final parameter = ref.watch(parameteruebersichtProvider);

  for (final quelle in <AsyncValue<Object?>>[eckdaten, positionen, parameter]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  double quote(String schluessel) =>
      parameter.requireValue
          .where((p) => p.gueltig.schluessel == schluessel)
          .firstOrNull
          ?.gueltig
          .wert ??
      _quoteVorgabe;

  final e = eckdaten.requireValue;
  return AsyncData(Nebenkostenuebersicht(
    eckdaten: e,
    positionen: positionen.requireValue,
    ergebnis: berechneNebenkosten(
      eckdaten: e == null
          ? const Eckdaten()
          : Eckdaten(
              wohnform: Wohnform.von(e.wohnform),
              von: e.von,
              bis: e.bis,
              erhaltenAm: e.erhaltenAm,
              wohnflaeche: e.wohnflaeche,
              wohnflaecheHaus: e.wohnflaecheHaus,
              personen: e.personen,
              personenHaus: e.personenHaus,
              einheiten: e.einheiten,
              vorauszahlungMonat: e.vorauszahlungMonat,
              vergleichswert: e.vergleichswert,
            ),
      positionen: [
        for (final p in positionen.requireValue)
          Kostenposition(
            kostenart: p.kostenart,
            umlagefaehig: p.umlagefaehig,
            schluessel: Umlageschluessel.von(p.schluessel),
            kostenHaus: p.kostenHaus,
            vorjahrAnteil: p.vorjahrAnteil,
            art35a: Paragraf35a.von(p.art35a),
            anteil35a: p.anteil35a,
          ),
      ],
      quoteHaushaltsnah: quote('P_HHQuote'),
      quoteHandwerker: quote('P_HWQuote'),
    ),
  ));
});
