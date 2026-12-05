import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../app/benachrichtigungsdienst.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/erinnerungen.dart';
import 'termine_anbieter.dart';

/// Wie die App an Termine erinnert; `null`, solange die Einstellungen laden.
final erinnerungseinstellungenProvider = Provider<Erinnerungseinstellungen?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider).value;
  if (einstellungen == null) return null;
  int zahl(Einstellung e) =>
      int.tryParse(einstellungen[e.schluessel] ?? '') ?? int.parse(e.vorgabe!);
  const aktiv = Einstellung.benachrichtigungen;
  return Erinnerungseinstellungen(
    aktiv: (einstellungen[aktiv.schluessel] ?? aktiv.vorgabe) != 'nein',
    vorlaufTage: zahl(Einstellung.benachrichtigungVorlaufTage).clamp(0, 365),
    stunde: zahl(Einstellung.benachrichtigungStunde).clamp(0, 23),
  );
});

/// Die Erinnerungen, die bei Windows vorgemerkt sein sollen – leer, wenn die
/// Benachrichtigungen ausgeschaltet sind.
final erinnerungsplanProvider = Provider<AsyncValue<List<Erinnerung>>>((ref) {
  final liste = ref.watch(terminlisteProvider);
  final einstellungen = ref.watch(erinnerungseinstellungenProvider);
  if (liste.hasError) return AsyncError(liste.error!, liste.stackTrace!);
  if (!liste.hasValue || einstellungen == null) return const AsyncLoading();
  if (!einstellungen.aktiv) return const AsyncData([]);
  return AsyncData(planeErinnerungen(
    termine: liste.requireValue.termine,
    jetzt: ref.watch(uhrProvider)(),
    vorlaufTage: einstellungen.vorlaufTage,
    stunde: einstellungen.stunde,
  ));
});
