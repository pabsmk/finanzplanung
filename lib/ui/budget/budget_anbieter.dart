import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/buchungen_repository.dart';
import '../../data/budget_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/budget/budget.dart';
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

/// Die tatsächlichen Ausgaben fürs Budget und die Tage, an denen das
/// Haushaltsbuch Ausgaben enthält.
typedef Istdaten = ({List<Istausgabe> ausgaben, List<DateTime> buchungstage});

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
      if (b.typ != buchungstypEinnahme) b,
  ];
  final vertragskategorie = {
    for (final v in vertraege.requireValue) v.vertrag.name: v.vertrag.kategorie,
  };
  String? kategorieVon(ZahlungZeile z) {
    if (z.zahlungsart == zahlungsartVertrag) return vertragskategorie[z.zuordnung];
    return z.zahlungsart == zahlungsartSondertilgung ? null : kategorieKreditraten;
  }

  return AsyncData((
    ausgaben: [
      for (final b in ausgaben) (datum: b.datum, kategorie: b.kategorie, betrag: b.betrag),
      for (final z in zahlungen.requireValue)
        if (kategorieVon(z) case final kategorie?)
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
  final budgets = ref.watch(budgetsProvider);
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final ist = ref.watch(istdatenProvider);

  for (final quelle in <AsyncValue<Object?>>[kategorien, budgets, ausgaben, vertraege, kredite, ist]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  return AsyncData(berechneBudget(
    monat: monat,
    kategorien: kategorien.requireValue,
    budgets: budgets.requireValue,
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

/// Ist-Ausgaben je Kategorie und Monat im Planjahr.
final istJahresmatrixProvider = Provider<AsyncValue<IstJahresmatrix>>((ref) {
  final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final ist = ref.watch(istdatenProvider);
  final planjahr = ref.watch(planjahrProvider);

  for (final quelle in <AsyncValue<Object?>>[kategorien, ist]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (planjahr == null) return const AsyncLoading();

  return AsyncData(berechneIstJeMonat(
    jahr: planjahr,
    kategorien: kategorien.requireValue,
    istAusgaben: ist.requireValue.ausgaben,
    buchungstage: ist.requireValue.buchungstage,
  ));
});
