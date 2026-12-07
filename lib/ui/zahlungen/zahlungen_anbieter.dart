import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/zahlungen_repository.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart' show archivjahreProvider;
import '../vermoegen/vermoegen_anbieter.dart' show vermoegensstaendeProvider;
import 'zahlungshinweise.dart';

final zahlungenRepositoryProvider =
    Provider<ZahlungenRepository>((ref) => ZahlungenRepository(ref.watch(datenbankProvider)));

/// Die archivierten Jahre und die festgehaltenen Monatsstände, beide
/// aufsteigend. Eine Quelle, die lädt – auch neu mit altem Wert – oder einen
/// Fehler hat, zählt als leer: Dann zeigt der Dialog dazu nichts, statt mit
/// einem veralteten Stand zu warnen.
final festgehaltenProvider = Provider<Festgehalten>((ref) {
  final jahre = ref.watch(archivjahreProvider);
  final staende = ref.watch(vermoegensstaendeProvider);
  bool bereit(AsyncValue<Object?> quelle) =>
      !quelle.isLoading && !quelle.hasError && quelle.hasValue;
  return (
    jahre: bereit(jahre) ? ([for (final z in jahre.requireValue) z.jahr]..sort()) : <int>[],
    staende: bereit(staende)
        ? ([for (final z in staende.requireValue) z.monat]..sort())
        : <DateTime>[],
  );
});
