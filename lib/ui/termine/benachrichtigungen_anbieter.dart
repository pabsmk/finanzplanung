import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../app/benachrichtigungsdienst.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/erinnerungen.dart';
import '../../domain/termine/termingruppen.dart';
import 'termine_anbieter.dart';

/// Wie die App an Termine erinnert; `null`, solange die Einstellungen laden.
final erinnerungseinstellungenProvider = Provider<Erinnerungseinstellungen?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider).value;
  if (einstellungen == null) return null;
  int zahl(Einstellung e) =>
      int.tryParse(einstellungen[e.schluessel] ?? '') ?? int.parse(e.vorgabe!);
  const aktiv = Einstellung.benachrichtigungen;
  const jeGruppe = Einstellung.benachrichtigungJeGruppe;
  return Erinnerungseinstellungen(
    aktiv: (einstellungen[aktiv.schluessel] ?? aktiv.vorgabe) != 'nein',
    vorlaufTage: zahl(Einstellung.benachrichtigungVorlaufTage).clamp(0, hoechsterVorlauf),
    stunde: zahl(Einstellung.benachrichtigungStunde).clamp(0, 23),
    jeGruppe: lieseGruppenwahl(einstellungen[jeGruppe.schluessel] ?? ''),
  );
});

/// Die Erinnerungen, die bei Windows vorgemerkt sein sollen, aus den Terminen,
/// an die zu erinnern ist (ohne erledigte, bei Reihen jedes Vorkommen) – leer,
/// wenn die Benachrichtigungen ausgeschaltet sind.
final erinnerungsplanProvider = Provider<AsyncValue<List<Erinnerung>>>((ref) {
  final liste = ref.watch(erinnerungstermineProvider);
  final einstellungen = ref.watch(erinnerungseinstellungenProvider);
  if (liste.hasError) return AsyncError(liste.error!, liste.stackTrace!);
  if (!liste.hasValue || einstellungen == null) return const AsyncLoading();
  return AsyncData(erinnerungsplanFuer(
    termine: liste.requireValue.termine,
    einstellungen: einstellungen,
    jetzt: ref.watch(uhrProvider)(),
  ));
});
