import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/baufinanzierung_repository.dart';
import '../../data/db/datenbank.dart';
import '../../domain/baufinanzierung/baufinanzierung.dart';

final baufinanzierungRepositoryProvider = Provider<BaufinanzierungRepository>(
  (ref) => BaufinanzierungRepository(ref.watch(datenbankProvider)),
);

final _darlehenProvider = StreamProvider<BaufinanzierungZeile?>(
  (ref) => ref.watch(baufinanzierungRepositoryProvider).beobachte(),
);

/// Die zum Stichtag gerechnete Baufinanzierung; `null`, solange kein Darlehen
/// erfasst ist.
final baufinanzierungProvider = Provider<AsyncValue<Baufinanzierung?>>((ref) {
  final stichtag = ref.watch(stichtagProvider);
  return ref.watch(_darlehenProvider).whenData(
        (z) => z == null
            ? null
            : berechneBaufinanzierung(
                stichtag: stichtag,
                darlehen: Baudarlehen(
                  aktiv: z.aktiv,
                  darlehen: z.darlehen,
                  sollzins: z.sollzins,
                  tilgung: z.tilgung,
                  ersteRate: z.ersteRate,
                  bindungJahre: z.bindungJahre,
                  sondertilgung: z.sondertilgung,
                  restlaufzeitJahre: z.restlaufzeitJahre,
                  stressZins: z.stressZins,
                  anschlussZins: z.anschlussZins,
                ),
              ),
      );
});
