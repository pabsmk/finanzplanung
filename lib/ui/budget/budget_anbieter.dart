import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/buchungen_repository.dart';
import '../../data/budget_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/budget/budget.dart';
import '../../domain/haushaltsbuch/datenjahre.dart';
import '../../domain/verlauf/verlauf.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';

final budgetRepositoryProvider =
    Provider<BudgetRepository>((ref) => BudgetRepository(ref.watch(datenbankProvider)));

/// Das Monatsbudget je Kategorie.
final budgetsProvider = StreamProvider<Map<String, double>>(
  (ref) => ref.watch(budgetRepositoryProvider).beobachteBudgets(),
);

/// Die Budgetänderungen je Kategorie.
final budgetstaendeProvider = StreamProvider<Map<String, List<Stand<double>>>>(
  (ref) => ref.watch(budgetRepositoryProvider).beobachteStaende(),
);

/// Der erste Fehler der [quellen]; sonst lädt es, solange eine Quelle lädt
/// oder noch keinen Wert hat. `null`: Alle Quellen sind da.
///
/// Anders als die Schleifen der übrigen Anbieter zählt auch eine Quelle als
/// ladend, die beim Neuladen noch ihren alten Wert trägt – sonst rechnete ein
/// Anbieter nach dem Neuöffnen der Datenbank kurz mit alten Daten weiter.
AsyncValue<T>? _wartend<T>(List<AsyncValue<Object?>> quellen) {
  for (final quelle in quellen) {
    if (quelle.hasError) return AsyncError<T>(quelle.error!, quelle.stackTrace!);
  }
  for (final quelle in quellen) {
    if (quelle.isLoading || !quelle.hasValue) return AsyncLoading<T>();
  }
  return null;
}

/// Budgetverlauf je Kategorie aus [budgetsProvider] und [budgetstaendeProvider].
final budgetverlaeufeProvider = Provider<AsyncValue<Map<String, Verlauf<double>>>>((ref) {
  final budgets = ref.watch(budgetsProvider);
  final staende = ref.watch(budgetstaendeProvider);
  if (_wartend<Map<String, Verlauf<double>>>([budgets, staende]) case final warten?) {
    return warten;
  }
  return AsyncData(budgetverlaeufe(
    ausgangswerte: budgets.requireValue,
    staende: staende.requireValue,
  ));
});

/// Die tatsächlichen Ausgaben fürs Budget und die Tage, an denen das
/// Haushaltsbuch Ausgaben enthält.
typedef Istdaten = ({List<Istausgabe> ausgaben, List<DateTime> buchungstage});

/// Name → Kategorie aller [vertraege]; bei gleichem Namen gilt der letzte.
Map<String, String> vertragskategorien(Iterable<VertragMitStand> vertraege) => {
      for (final v in vertraege) v.vertrag.name: v.vertrag.kategorie,
    };

/// Die Kategorie, unter der [zahlung] im Ist des Budgets zählt:
/// Vertragszahlung → Kategorie des Vertrags dieses Namens aus
/// [vertragskategorien] (fehlt er: `null`); Sondertilgung → `null`; jede
/// andere Zahlungsart (Kreditrate) → „Kreditraten“. `null` heißt: zählt im
/// Budget nicht („Sondertilgungen / ohne Zuordnung“).
String? zahlungskategorie(ZahlungZeile zahlung, Map<String, String> vertragskategorien) {
  if (zahlung.zahlungsart == zahlungsartVertrag) return vertragskategorien[zahlung.zuordnung];
  return zahlung.zahlungsart == zahlungsartSondertilgung ? null : kategorieKreditraten;
}

/// Ausgaben aus dem Haushaltsbuch und erfasste Zahlungen, jede in ihrer
/// Kategorie: Vertragszahlungen in der des Vertrags, Kreditraten unter
/// „Kreditraten“. Sondertilgungen zählen wie in der Mappe nicht zum Budget.
final istdatenProvider = Provider<AsyncValue<Istdaten>>((ref) {
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);

  for (final quelle in <AsyncValue<Object?>>[buchungen, zahlungen, vertraege]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final ausgaben = [
    for (final b in buchungen.requireValue)
      if (buchungswirkung(b.typ).zaehltInAusgaben) b,
  ];
  final kategorien = vertragskategorien(vertraege.requireValue);
  return AsyncData((
    ausgaben: [
      for (final b in ausgaben)
        (
          datum: b.datum,
          kategorie: b.kategorie,
          betrag: b.betrag * buchungswirkung(b.typ).ausgabenfaktor,
        ),
      for (final z in zahlungen.requireValue)
        if (zahlungskategorie(z, kategorien) case final kategorie?)
          (datum: z.datum, kategorie: kategorie, betrag: z.betrag),
    ],
    buchungstage: [for (final b in ausgaben) b.datum],
  ));
});

/// Soll/Ist-Vergleich des Budgets für den Monat, in dem der übergebene Tag
/// liegt.
final budgetvergleichProvider =
    Provider.family<AsyncValue<Budgetvergleich>, DateTime>((ref, monat) {
  final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final verlaeufe = ref.watch(budgetverlaeufeProvider);
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final ist = ref.watch(istdatenProvider);

  for (final quelle in <AsyncValue<Object?>>[
    kategorien,
    verlaeufe,
    ausgaben,
    vertraege,
    kredite,
    ist,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  return AsyncData(berechneBudget(
    monat: monat,
    kategorien: kategorien.requireValue,
    budgets: budgetsImMonat(verlaeufe.requireValue, monat),
    // Je Abschnitt ein Eintrag: Ein Monat vor einer Betragsänderung rechnet
    // mit dem alten Betrag, auch wenn der Stichtag schon danach liegt.
    ausgaben: [
      for (final p in ausgaben.requireValue)
        for (final a in p.abschnitte)
          (kategorie: p.posten.kategorie, monatlich: a.monatlich, beginn: a.beginn, ende: a.ende),
    ],
    // Ein Vertrag zählt erst ab dem Monat seines Beginns und bis zum Monat
    // seines Endes; einer, der nicht zählt, hat keinen Abschnitt.
    vertraege: [
      for (final v in vertraege.requireValue)
        for (final a in v.lauf.abschnitte)
          (kategorie: v.vertrag.kategorie, monatlich: a.monatlich, beginn: a.beginn, ende: a.ende),
    ],
    kredite: [
      for (final k in kredite.requireValue)
        (
          monatsrate: k.stand.monatsrate,
          ersteRate: k.zeile.ersteRate,
          letzteRate: k.stand.letzteRate,
        ),
    ],
    istAusgaben: ist.requireValue.ausgaben,
  ));
});

/// Ist-Ausgaben je Kategorie und Monat im übergebenen Jahr.
final istJahresmatrixProvider = Provider.family<AsyncValue<IstJahresmatrix>, int>((ref, jahr) {
  final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final ist = ref.watch(istdatenProvider);

  for (final quelle in <AsyncValue<Object?>>[kategorien, ist]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  return AsyncData(berechneIstJeMonat(
    jahr: jahr,
    kategorien: kategorien.requireValue,
    istAusgaben: ist.requireValue.ausgaben,
    buchungstage: ist.requireValue.buchungstage,
  ));
});

/// Erstes und letztes Jahr der Jahreswahl: vom ersten Jahr mit Buchungen
/// oder Zahlungen bis zum Planjahr, nie über das Planjahr hinaus.
final budgetjahreProvider = Provider<AsyncValue<({int von, int bis})>>((ref) {
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  if (_wartend<({int von, int bis})>([buchungen, zahlungen]) case final warten?) return warten;
  if (planjahr == null) return const AsyncLoading();

  final erstes = erstesDatenjahr(
    [for (final b in buchungen.requireValue) b.datum],
    [for (final z in zahlungen.requireValue) z.datum],
  );
  return AsyncData((
    von: erstes == null || erstes > planjahr ? planjahr : erstes,
    bis: planjahr,
  ));
});

/// Die Ansicht „Ganzes Jahr“ für [jahr].
///
/// Gerechnet wird ohne Planjahr; geladen ist der Anbieter aber erst mit ihm,
/// weil die Seite ihn nur mit einem Jahr aus [budgetjahreProvider] aufruft.
final budgetjahrProvider = Provider.family<AsyncValue<Budgetjahr>, int>((ref, jahr) {
  final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final verlaeufe = ref.watch(budgetverlaeufeProvider);
  final ist = ref.watch(istdatenProvider);
  final stichtag = ref.watch(stichtagProvider);
  final planjahr = ref.watch(planjahrProvider);
  if (_wartend<Budgetjahr>([kategorien, verlaeufe, ist]) case final warten?) return warten;
  if (planjahr == null) return const AsyncLoading();

  return AsyncData(berechneBudgetjahr(
    jahr: jahr,
    stichtag: stichtag,
    kategorien: kategorien.requireValue,
    verlaeufe: verlaeufe.requireValue,
    istAusgaben: ist.requireValue.ausgaben,
  ));
});
