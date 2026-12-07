import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../data/versicherungen_repository.dart';
import '../../domain/versicherungen/versicherungscheck.dart';
import '../../domain/zuschuesse/wohngeld.dart';
import '../../domain/zuschuesse/zuschuesse.dart';
import '../baufinanzierung/baufinanzierung_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../zuschuesse/zuschuesse_anbieter.dart';

final versicherungenRepositoryProvider = Provider<VersicherungenRepository>(
  (ref) => VersicherungenRepository(ref.watch(datenbankProvider)),
);

final _versicherungszeilenProvider = StreamProvider<List<VersicherungZeile>>(
  (ref) => ref.watch(versicherungenRepositoryProvider).beobachte(),
);

/// Eine gespeicherte Versicherung mit ihrem Prüfergebnis.
typedef GepruefteVersicherung = ({VersicherungZeile zeile, Versicherungspruefung pruefung});

/// Der Versicherungscheck mit allem, was die Oberfläche dazu zeigt.
class Versicherungsuebersicht {
  const Versicherungsuebersicht({
    required this.zeilen,
    required this.check,
    required this.planjahr,
  });

  /// Die Bedarfsliste, nach Priorität geordnet.
  final List<GepruefteVersicherung> zeilen;
  final Versicherungscheck check;

  /// Jahr des Jahresplans, aus dem die Einnahmen stammen.
  final int planjahr;

  /// Bezeichnungen der Versicherungen mit dem Status [status].
  List<String> mit(bool Function(Versicherungsstatus status) status) => [
        for (final z in zeilen)
          if (status(z.pruefung.status)) z.zeile.bezeichnung,
      ];
}

Versicherung versicherungAus(VersicherungZeile z) => Versicherung(
      bezeichnung: z.bezeichnung,
      prioritaet: Versicherungsprioritaet.von(z.prioritaet),
      suchbegriff: z.suchbegriff,
      relevanz: Relevanzregel.von(z.relevanz),
      manuellVorhanden: z.manuellVorhanden,
      empfehlung: z.empfehlung,
    );

/// Die Bedarfsliste, geprüft gegen die Verträge. Ob eine Versicherung relevant
/// ist, ergibt sich bei den abgeleiteten Regeln aus Ausgaben, Personen,
/// Krediten, Baufinanzierung und der Wohnform des Moduls Zuschüsse.
final versicherungsuebersichtProvider = Provider<AsyncValue<Versicherungsuebersicht>>((ref) {
  final versicherungen = ref.watch(_versicherungszeilenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final personen = ref.watch(personenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final zuschuesse = ref.watch(zuschussangabenProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final baufinanzierung = ref.watch(baufinanzierungProvider);
  final plan = ref.watch(jahresplanProvider);

  for (final quelle in <AsyncValue<Object?>>[
    versicherungen,
    vertraege,
    ausgaben,
    personen,
    einstellungen,
    zuschuesse,
    kredite,
    baufinanzierung,
    plan,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  // Nach Priorität, innerhalb einer Priorität in der Reihenfolge des Anlegens.
  final zeilen = [...versicherungen.requireValue]..sort((a, b) {
      final prioritaet = Versicherungsprioritaet.von(a.prioritaet)
          .index
          .compareTo(Versicherungsprioritaet.von(b.prioritaet).index);
      return prioritaet != 0 ? prioritaet : a.id.compareTo(b.id);
    });
  final check = Versicherungscheck.berechne(
    versicherungen: [for (final z in zeilen) versicherungAus(z)],
    vertraege: [
      for (final v in vertraege.requireValue)
        (
          vertrag: v.vertrag.name,
          kategorie: v.vertrag.kategorie,
          aktiv: v.lauf.laeuftAmStichtag,
          monatlich: v.lauf.monatlichAmStichtag,
        ),
    ],
    lage: Haushaltslage(
      ausgaben: [for (final a in ausgaben.requireValue) a.posten.bezeichnung],
      eigenheim:
          (zuschuesse.requireValue?.wohnform ?? wohnformMiete) == wohnformEigenheim,
      arbeitnehmer:
          personen.requireValue.where((p) => p.status == statusArbeitnehmer).length,
      kinder:
          int.tryParse(einstellungen.requireValue[Einstellung.anzahlKinder.schluessel] ?? '') ?? 0,
      restschuldKredite:
          kredite.requireValue.fold(0, (summe, k) => summe + k.stand.restschuldIst),
      baufinanzierungAktiv: baufinanzierung.requireValue?.darlehen.aktiv ?? false,
    ),
    einnahmenJahr: plan.requireValue.summe((m) => m.einnahmen),
  );
  return AsyncData(
    Versicherungsuebersicht(
      zeilen: [
        for (final (i, z) in zeilen.indexed) (zeile: z, pruefung: check.zeilen[i]),
      ],
      check: check,
      planjahr: plan.requireValue.jahr,
    ),
  );
});
