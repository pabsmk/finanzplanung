import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/steuer_repository.dart';
import '../../domain/rente/rente.dart';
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
    required this.personen,
    required this.gespeichert,
    required this.parameter,
  });

  final Rentenplanung planung;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Die gespeicherten Personen, für den Dialog dazu; `null`, wenn es die Zeile
  /// nicht gibt.
  final (PersonZeile?, PersonZeile?) personen;

  /// Die gespeicherten Angaben; `null`, solange für die Person nichts erfasst ist.
  final (RentenangabenZeile?, RentenangabenZeile?) gespeichert;

  /// Die Parameter des gerechneten Jahres samt ihrem Stand.
  final Parameterjahr parameter;

  /// Jahr, dessen Beitragssätze die Planung ansetzt: das Planjahr.
  int get parameterjahr => planung.parameter.jahr;

  /// Wer eine gesetzliche Rente hat und den höheren Pflegebeitrag nur zahlt,
  /// weil weder eine Angabe zu Kindern noch ein Kind im Haushalt da ist.
  List<String> get kinderangabeFehlt =>
      _rollen((p) => p.pflegebeitragsgrund == Pflegebeitragsgrund.kinderlosAngenommen);

  /// Wer eine gesetzliche Rente hat und „Nein“ angegeben hat, obwohl Kinder im
  /// Haushalt eingetragen sind. Gerechnet wird mit „Nein“.
  List<String> get kinderangabePruefen => _rollen(
        (p) => p.pflegebeitragsgrund == Pflegebeitragsgrund.kinderlosAngegeben && p.kinder > 0,
      );

  /// Die Rollen der Personen mit gesetzlicher Rente, auf die [trifftZu] passt.
  List<String> _rollen(bool Function(Rentenperson person) trifftZu) => [
        for (final (rolle, person) in [
          (steuerPerson1, planung.person1),
          (steuerPerson2, planung.person2),
        ])
          if (person.angaben.gesetzlicheRente > 0 && trifftZu(person)) rolle,
      ];

  /// Die erste vorhandene Personenzeile zu den [rollen]; `null`, wenn es zu
  /// keiner eine gibt.
  PersonZeile? personFuer(List<String> rollen) {
    for (final rolle in rollen) {
      final person = rolle == steuerPerson1 ? personen.$1 : personen.$2;
      if (person != null) return person;
    }
    return null;
  }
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

  PersonZeile? personVon(String rolle) =>
      personen.requireValue.where((p) => p.person == rolle).firstOrNull;
  RentenangabenZeile? zeile(String rolle) =>
      renten.requireValue.where((r) => r.person == rolle).firstOrNull;
  Renteneingaben eingaben(String rolle) {
    final person = personVon(rolle);
    final rente = zeile(rolle);
    // Nach einer Rentenanpassung zählen die Monatsrenten, die am Stichtag gelten.
    final stand = rentenverlaufVon(rente, anpassungen.requireValue, rolle).imMonat(stichtag);
    return Renteneingaben(
      geburtsdatum: person?.geburtsdatum,
      elterneigenschaft: person?.elterneigenschaft,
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
      personen: (personVon(steuerPerson1), personVon(steuerPerson2)),
      gespeichert: (zeile(steuerPerson1), zeile(steuerPerson2)),
      parameter: parameter.requireValue,
    ));
  } on StateError catch (fehler, spur) {
    // Ein Beitragssatz fehlt in den Einstellungen.
    return AsyncError(fehler, spur);
  }
});
