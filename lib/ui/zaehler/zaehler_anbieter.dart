import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/zaehler/zaehler.dart';

final zaehlerRepositoryProvider =
    Provider<ZaehlerRepository>((ref) => ZaehlerRepository(ref.watch(datenbankProvider)));

final _zaehlerzeilenProvider = StreamProvider<List<ZaehlerZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteZaehler(),
);

final _standzeilenProvider = StreamProvider<List<ZaehlerstandZeile>>(
  (ref) => ref.watch(zaehlerRepositoryProvider).beobachteStaende(),
);

/// Eine gespeicherte Ablesung mit dem Verbrauch seit der vorherigen.
typedef AblesungMitVerbrauch = ({ZaehlerstandZeile zeile, Verbrauchsablesung verbrauch});

/// Ein Zähler mit Prognose, seinen Ablesungen und dem Verbrauch im Planjahr.
class ZaehlerMitStand {
  const ZaehlerMitStand({
    required this.zeile,
    required this.stand,
    required this.ablesungen,
    required this.jahr,
  });

  final ZaehlerZeile zeile;
  final ZaehlerStand stand;

  /// Älteste zuerst.
  final List<AblesungMitVerbrauch> ablesungen;
  final Jahresverbrauch jahr;
}

/// Alle Zähler mit Stand zum Stichtag.
final zaehleruebersichtProvider = Provider<AsyncValue<List<ZaehlerMitStand>>>((ref) {
  final zaehler = ref.watch(_zaehlerzeilenProvider);
  final staende = ref.watch(_standzeilenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[zaehler, staende, einstellungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (planjahr == null) return const AsyncLoading();

  const e = Einstellung.ableseintervallTage;
  final intervall =
      int.tryParse(einstellungen.requireValue[e.schluessel] ?? '') ?? int.parse(e.vorgabe!);

  return AsyncData([
    for (final z in zaehler.requireValue)
      () {
        final eigene = staende.requireValue.where((s) => s.zaehlerId == z.id).toList()
          ..sort((a, b) => a.datum.compareTo(b.datum));
        final verbrauch = berechneAblesungen(
          [for (final s in eigene) (datum: s.datum, stand: s.stand)],
          arbeitspreis: z.arbeitspreis,
        );
        return ZaehlerMitStand(
          zeile: z,
          stand: berechneZaehler(
            arbeitspreis: z.arbeitspreis,
            grundpreisMonat: z.grundpreisMonat,
            abschlagMonat: z.abschlagMonat,
            abrechnungsbeginn: z.abrechnungsbeginn,
            standBeiBeginn: z.standBeiBeginn,
            ablesungen: [for (final s in eigene) (datum: s.datum, stand: s.stand)],
            stichtag: stichtag,
            ableseintervallTage: intervall,
          ),
          // Beide Listen sind nach Datum sortiert; je Tag gibt es nur eine Ablesung.
          ablesungen: [
            for (final (i, s) in eigene.indexed) (zeile: s, verbrauch: verbrauch[i]),
          ],
          jahr: berechneJahresverbrauch(verbrauch, planjahr),
        );
      }(),
  ]);
});
