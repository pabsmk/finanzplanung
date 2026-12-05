import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';

final buchungenRepositoryProvider =
    Provider<BuchungenRepository>((ref) => BuchungenRepository(ref.watch(datenbankProvider)));

/// Alle Ist-Buchungen, neueste zuerst.
final buchungenProvider = StreamProvider<List<BuchungZeile>>(
  (ref) => ref.watch(buchungenRepositoryProvider).beobachteBuchungen(),
);
