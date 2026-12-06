import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/datenpruefung_repository.dart';

/// „Daten prüfen“: sucht nach Einträgen, die ins Leere zeigen, und behebt sie.
final datenpruefungRepositoryProvider = Provider<DatenpruefungRepository>(
  (ref) => DatenpruefungRepository(ref.watch(datenbankProvider)),
);

/// Ob die App nach einem Update, das die Datenbank umgestellt hat, die Daten
/// einmal von selbst prüft. Die Oberflächentests schalten das ab: Sonst
/// schriebe jeder Start die Marke, und ein Test mit absichtlich schiefen
/// Daten bekäme einen Dialog, den er nicht erwartet.
final datenpruefungBeimStartProvider = Provider<bool>((_) => true);
