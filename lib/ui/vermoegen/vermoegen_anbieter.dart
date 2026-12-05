import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/listen.dart' as listen;
import '../../data/vermoegen_repository.dart';
import '../../domain/vermoegen/sparziele.dart';
import '../../domain/vermoegen/vermoegen.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';

final vermoegenRepositoryProvider =
    Provider<VermoegenRepository>((ref) => VermoegenRepository(ref.watch(datenbankProvider)));

/// Alle Vermögenspositionen.
final vermoegenspositionenProvider = StreamProvider<List<VermoegenZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachtePositionen(),
);

/// Die festgehaltenen Monatsstände, neueste zuerst.
final vermoegensstaendeProvider = StreamProvider<List<VermoegensstandZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachteStaende(),
);

final _sparzielzeilenProvider = StreamProvider<List<SparzielZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachteSparziele(),
);

/// Gesamt- und Nettovermögen, Notgroschen und Vermögen nach Art.
final vermoegensuebersichtProvider = Provider<AsyncValue<Vermoegensuebersicht>>((ref) {
  final positionen = ref.watch(vermoegenspositionenProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final plan = ref.watch(jahresplanProvider);
  final einstellungen = ref.watch(einstellungenProvider);

  for (final quelle in <AsyncValue<Object?>>[positionen, kredite, plan, einstellungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  const monate = Einstellung.notgroschenMonate;
  return AsyncData(berechneVermoegen(
    positionen: [
      for (final p in positionen.requireValue) (art: p.art, stand: p.stand, liquide: p.liquide),
    ],
    arten: listen.vermoegensarten,
    verbindlichkeiten:
        kredite.requireValue.fold(0, (summe, k) => summe + k.stand.restschuldIst),
    ausgabenMonat: plan.requireValue.summe((m) => m.ausgabenGesamt) / 12,
    notgroschenMonate: double.tryParse(einstellungen.requireValue[monate.schluessel] ?? '') ??
        double.parse(monate.vorgabe!),
  ));
});

/// Ein Sparziel mit seinen berechneten Werten.
typedef SparzielMitStand = ({SparzielZeile ziel, SparzielStand stand});

/// Alle Sparziele mit Stand zum Stichtag und der Sparplan-Check.
typedef Sparzieluebersicht = ({List<SparzielMitStand> ziele, Sparplan plan});

final sparzieluebersichtProvider = Provider<AsyncValue<Sparzieluebersicht>>((ref) {
  final zeilen = ref.watch(_sparzielzeilenProvider);
  final plan = ref.watch(jahresplanProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[zeilen, plan]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final ziele = [
    for (final z in zeilen.requireValue)
      (
        ziel: z,
        stand: berechneSparziel(
          zielbetrag: z.zielbetrag,
          zieldatum: z.zieldatum,
          bereitsGespart: z.bereitsGespart,
          geplanteRate: z.geplanteRate,
          stichtag: stichtag,
        ),
      ),
  ];
  return AsyncData((
    ziele: ziele,
    plan: berechneSparplan(
      freiMonat: plan.requireValue.summe((m) => m.saldo) / 12,
      ziele: [
        for (final z in zeilen.requireValue)
          (
            zielbetrag: z.zielbetrag,
            bereitsGespart: z.bereitsGespart,
            geplanteRate: z.geplanteRate,
          ),
      ],
      staende: [for (final z in ziele) z.stand],
    ),
  ));
});
