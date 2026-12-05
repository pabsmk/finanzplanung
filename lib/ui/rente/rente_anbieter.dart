import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/steuer_repository.dart';
import '../../domain/rente/rentenplanung.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../steuer/steuer_anbieter.dart';

/// Parameter, mit denen die Rentenplanung rechnet und die die Oberfläche
/// erklärt. Fehlt einer, meldet das schon der Anbieter und nicht erst das
/// Zeichnen.
const _parameter = ['P_KV', 'P_KVZusatz', 'P_PV', 'P_PVKinderlos', 'P_Aktivrente'];

/// Die Rentenplanung mit allem, was die Oberfläche dazu zeigt.
class Rentenuebersicht {
  const Rentenuebersicht({
    required this.planung,
    required this.namen,
    required this.gespeichert,
    required this.parameterStand,
  });

  final Rentenplanung planung;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Die gespeicherten Angaben; `null`, solange für die Person nichts erfasst ist.
  final (RentenangabenZeile?, RentenangabenZeile?) gespeichert;

  /// Jüngstes Jahr, ab dem einer der Parameter gilt.
  final int parameterStand;

  /// Jahr, dessen Beitragssätze die Planung ansetzt: das Planjahr.
  int get parameterjahr => planung.parameter.jahr;
}

/// Die Rentenplanung zum Stichtag: Geburtsdatum und Status aus den Personen,
/// Renten und Annahmen aus den Rentenangaben – nach einer Rentenanpassung der
/// Stand am Stichtag –, Beitragssätze des Planjahres.
final rentenuebersichtProvider = Provider<AsyncValue<Rentenuebersicht>>((ref) {
  final stichtag = ref.watch(stichtagProvider);
  final personen = ref.watch(personenProvider);
  final renten = ref.watch(rentenangabenProvider);
  final anpassungen = ref.watch(rentenanpassungenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final parameter = ref.watch(parameterjahrProvider(ref.watch(planjahrProvider) ?? stichtag.year));

  for (final quelle in <AsyncValue<Object?>>[
    personen,
    renten,
    anpassungen,
    einstellungen,
    parameter,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  RentenangabenZeile? zeile(String rolle) =>
      renten.requireValue.where((r) => r.person == rolle).firstOrNull;
  Renteneingaben eingaben(String rolle) {
    final person = personen.requireValue.where((p) => p.person == rolle).firstOrNull;
    final rente = zeile(rolle);
    // Nach einer Rentenanpassung zählen die Monatsrenten, die am Stichtag gelten.
    final stand = rentenverlaufVon(rente, anpassungen.requireValue, rolle).imMonat(stichtag);
    return Renteneingaben(
      geburtsdatum: person?.geburtsdatum,
      status: person?.status ?? 'Arbeitnehmer',
      abweichenderRentenbeginn: rente?.rentenbeginn,
      gesetzlicheRente: stand.gesetzlich,
      betriebsrente: stand.betrieb,
      privateRente: stand.privat,
      wunscheinkommen: rente?.wunscheinkommen ?? 0,
      rentendauerJahre: rente?.rentendauerJahre ?? vorgabeRentendauerJahre,
      rendite: rente?.rendite ?? vorgabeRendite,
      angespart: rente?.angespart ?? 0,
    );
  }

  final kinder = einstellungen.requireValue[Einstellung.anzahlKinder.schluessel] ??
      Einstellung.anzahlKinder.vorgabe!;

  try {
    final satz = parameter.requireValue.satz;
    for (final schluessel in _parameter) {
      satz.wert(schluessel);
    }
    return AsyncData(Rentenuebersicht(
      planung: Rentenplanung.berechne(
        person1: eingaben(steuerPerson1),
        person2: eingaben(steuerPerson2),
        stichtag: stichtag,
        kinder: int.tryParse(kinder) ?? 0,
        parameter: satz,
      ),
      namen: ref.watch(personennamenProvider),
      gespeichert: (zeile(steuerPerson1), zeile(steuerPerson2)),
      parameterStand: parameter.requireValue.stand,
    ));
  } on StateError catch (fehler, spur) {
    // Ein Beitragssatz fehlt in den Einstellungen.
    return AsyncError(fehler, spur);
  }
});
