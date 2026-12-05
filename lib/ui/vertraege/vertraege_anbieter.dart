import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/posten/monatswert.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../../domain/vertraege/zahlungscheck.dart';

/// Ein Vertrag mit allen daraus berechneten Werten – eine Zeile von
/// tblVertraege einschließlich der berechneten Spalten.
class VertragMitStand {
  const VertragMitStand({
    required this.vertrag,
    required this.monatlich,
    required this.fristen,
    required this.zahlungen,
  });

  final VertragZeile vertrag;

  /// Monatswert; 0 bei gekündigten Verträgen.
  final double monatlich;
  final Vertragsfristen fristen;
  final Zahlungsstand zahlungen;

  bool get aktiv => vertrag.status == statusAktiv;
}

final vertraegeRepositoryProvider =
    Provider<VertraegeRepository>((ref) => VertraegeRepository(ref.watch(datenbankProvider)));

final _vertragszeilenProvider = StreamProvider<List<VertragZeile>>(
  (ref) => ref.watch(vertraegeRepositoryProvider).beobachteVertraege(),
);

final _vertragszahlungenProvider = StreamProvider<List<ZahlungZeile>>(
  (ref) => ref.watch(vertraegeRepositoryProvider).beobachteZahlungen(),
);

/// Alle Verträge mit Kündigungsfristen und Zahlungscheck zum Stichtag.
final vertragsuebersichtProvider = Provider<AsyncValue<List<VertragMitStand>>>((ref) {
  final vertraege = ref.watch(_vertragszeilenProvider);
  final zahlungen = ref.watch(_vertragszahlungenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final intervalle = ref.watch(intervalleProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[vertraege, zahlungen, einstellungen, intervalle]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  int einstellung(Einstellung e) => int.parse(einstellungen.requireValue[e.schluessel]!);
  final warnfrist = einstellung(Einstellung.warnfristTage);
  final toleranz = einstellung(Einstellung.toleranzZahlungTage);
  final planjahr = einstellung(Einstellung.planjahr);

  return AsyncData([
    for (final v in vertraege.requireValue)
      VertragMitStand(
        vertrag: v,
        monatlich: v.status == statusAktiv
            ? monatswert(v.betrag, intervalle.requireValue[v.intervall])
            : 0,
        fristen: berechneVertragsfristen(
          beginn: v.beginn,
          mindestlaufzeitMonate: v.mindestlaufzeitMonate,
          verlaengerungMonate: v.verlaengerungMonate,
          kuendigungsfristMonate: v.kuendigungsfristMonate,
          aktiv: v.status == statusAktiv,
          stichtag: stichtag,
          warnfristTage: warnfrist,
        ),
        zahlungen: berechneZahlungsstand(
          betrag: v.betrag,
          zahlungenProJahr: intervalle.requireValue[v.intervall],
          aktiv: v.status == statusAktiv,
          zahlungen: [
            for (final z in zahlungen.requireValue)
              if (z.zuordnung == v.name) (datum: z.datum, betrag: z.betrag),
          ],
          stichtag: stichtag,
          planjahr: planjahr,
          toleranzTage: toleranz,
        ),
      ),
  ]);
});
