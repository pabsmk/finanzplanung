import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../data/szenarien_repository.dart';
import '../../domain/szenarien/szenarien.dart';
import '../baufinanzierung/baufinanzierung_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../rente/rente_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';

final szenarienRepositoryProvider = Provider<SzenarienRepository>(
  (ref) => SzenarienRepository(ref.watch(datenbankProvider)),
);

/// Die gespeicherten Annahmen und Eingaben; `null`, solange noch nichts
/// gespeichert ist.
final szenarioangabenProvider = StreamProvider<SzenarioangabenZeile?>(
  (ref) => ref.watch(szenarienRepositoryProvider).beobachteAngaben(),
);

/// Die Szenarien mit allem, was die Oberfläche dazu zeigt.
class Szenarienuebersicht {
  const Szenarienuebersicht({
    required this.rechnung,
    required this.namen,
    required this.stichtag,
    required this.planjahr,
  });

  final Szenariorechnung rechnung;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;
  final DateTime stichtag;

  /// Jahr des Jahresplans, aus dem Einnahmen und Ausgaben stammen.
  final int planjahr;

  /// Der Jahresplan enthält weder Einnahmen noch Ausgaben.
  bool get ohnePlan =>
      rechnung.grundlagen.einnahmenMonat == 0 && rechnung.grundlagen.ausgabenMonat == 0;
}

Szenarioeingaben _eingaben(SzenarioangabenZeile? z) => z == null
    ? const Szenarioeingaben()
    : Szenarioeingaben(
        annahmen: Szenarioannahmen(
          algOhneKind: z.algOhneKind,
          algMitKind: z.algMitKind,
          abschlagJeMonat: z.abschlagJeMonat,
          fruehesterRentenbeginn: z.fruehesterRentenbeginn,
        ),
        mehrausgabenJobverlust1: z.mehrausgabenJobverlust1,
        mehrausgabenJobverlust2: z.mehrausgabenJobverlust2,
        mehrausgabenRente63: z.mehrausgabenRente63,
        eigenesWegfall: z.eigenesWegfall,
        eigenesErsatz: z.eigenesErsatz,
        eigenesMehrausgaben: z.eigenesMehrausgaben,
      );

/// Die Szenarien zum Stichtag: Einnahmen und Ausgaben aus dem Jahresplan,
/// Gehälter aus den Einnahmen, dazu Rente, Baufinanzierung und Vermögen.
final szenarienuebersichtProvider = Provider<AsyncValue<Szenarienuebersicht>>((ref) {
  final stichtag = ref.watch(stichtagProvider);
  final angaben = ref.watch(szenarioangabenProvider);
  final plan = ref.watch(jahresplanProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final rente = ref.watch(rentenuebersichtProvider);
  final baufinanzierung = ref.watch(baufinanzierungProvider);
  final vermoegen = ref.watch(vermoegensuebersichtProvider);

  for (final quelle in <AsyncValue<Object?>>[
    angaben,
    plan,
    einnahmen,
    rente,
    baufinanzierung,
    vermoegen,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final namen = ref.watch(personennamenProvider);
  final planung = rente.requireValue.planung;
  return AsyncData(
    Szenarienuebersicht(
      rechnung: Szenariorechnung.berechne(
        eingaben: _eingaben(angaben.requireValue),
        grundlagen: Szenariogrundlagen.aus(
          plan: plan.requireValue,
          einnahmen: [
            for (final p in einnahmen.requireValue)
              (
                bezeichnung: p.posten.bezeichnung,
                kategorie: p.posten.kategorie,
                monatlich: p.monatlich,
              ),
          ],
          namen: namen,
          kinder: planung.person1.kinder,
          rente: planung,
          baufinanzierung: baufinanzierung.requireValue,
          reserven: vermoegen.requireValue.liquide,
          stichtag: stichtag,
        ),
      ),
      namen: namen,
      stichtag: stichtag,
      planjahr: plan.requireValue.jahr,
    ),
  );
});
