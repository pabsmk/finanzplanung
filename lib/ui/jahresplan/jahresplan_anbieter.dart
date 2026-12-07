import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/abrechnungen_repository.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../data/posten_repository.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';

final abrechnungenRepositoryProvider = Provider<AbrechnungenRepository>(
  (ref) => AbrechnungenRepository(ref.watch(datenbankProvider)),
);

/// Die einmaligen Abrechnungen nach Fälligkeit.
final abrechnungenProvider = StreamProvider<List<AbrechnungZeile>>(
  (ref) => ref.watch(abrechnungenRepositoryProvider).beobachteAbrechnungen(),
);

/// Anfangssaldo des Girokontos am 01.01. des Planjahres; `null`, solange die
/// Einstellungen laden.
final anfangssaldoProvider = Provider<double?>((ref) {
  final wert = ref.watch(einstellungenProvider).value?[Einstellung.anfangssaldo.schluessel];
  return wert == null ? null : double.tryParse(wert);
});

/// Eingaben des Plans, die nicht vom Jahr abhängen.
typedef _Planeingaben = ({
  List<PlanPosten> einnahmen,
  List<PlanPosten> ausgaben,
  List<PlanVertrag> vertraege,
  List<PlanKredit> kredite,
  List<Abrechnung> abrechnungen,
});

/// Der erste Fehler oder das erste Laden unter [quellen] in ihrer
/// Reihenfolge; `null`, wenn alle einen Wert haben.
AsyncValue<T>? _nochNicht<T>(List<AsyncValue<Object?>> quellen) {
  for (final quelle in quellen) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return AsyncLoading<T>();
  }
  return null;
}

final _planeingabenProvider = Provider<AsyncValue<_Planeingaben>>((ref) {
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final abrechnungen = ref.watch(abrechnungenProvider);

  final offen = _nochNicht<_Planeingaben>([einnahmen, ausgaben, vertraege, kredite, abrechnungen]);
  if (offen != null) return offen;

  return AsyncData((
    // Je Abschnitt eines Betragsverlaufs ein Eintrag: Jeder Monat rechnet mit
    // dem Betrag, der in ihm gilt, nie mit dem vom Stichtag.
    einnahmen: [
      for (final p in einnahmen.requireValue)
        for (final a in p.abschnitte) (monatlich: a.monatlich, beginn: a.beginn, ende: a.ende),
    ],
    ausgaben: [
      for (final p in ausgaben.requireValue)
        for (final a in p.abschnitte) (monatlich: a.monatlich, beginn: a.beginn, ende: a.ende),
    ],
    vertraege: [for (final v in vertraege.requireValue) ...v.lauf.abschnitte],
    kredite: [
      for (final k in kredite.requireValue)
        (
          monatsrate: k.stand.monatsrate,
          ersteRate: k.zeile.ersteRate,
          letzteRate: k.stand.letzteRate,
        ),
    ],
    abrechnungen: [
      for (final a in abrechnungen.requireValue)
        (faelligAm: a.faelligAm, betrag: a.betrag, beruecksichtigen: a.beruecksichtigen),
    ],
  ));
});

/// Der Jahresplan des Planjahres aus allen Eingabe-Modulen.
final jahresplanProvider = Provider<AsyncValue<Jahresplan>>((ref) {
  final eingaben = ref.watch(_planeingabenProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final anfangssaldo = ref.watch(anfangssaldoProvider);

  final offen = _nochNicht<Jahresplan>([eingaben, buchungen, zahlungen]);
  if (offen != null) return offen;
  if (planjahr == null || anfangssaldo == null) return const AsyncLoading();

  final e = eingaben.requireValue;
  return AsyncData(berechneJahresplan(
    planjahr: planjahr,
    anfangssaldo: anfangssaldo,
    einnahmen: e.einnahmen,
    ausgaben: e.ausgaben,
    vertraege: e.vertraege,
    kredite: e.kredite,
    abrechnungen: e.abrechnungen,
    buchungen: [
      for (final b in buchungen.requireValue)
        (datum: b.datum, einnahme: b.typ == buchungstypEinnahme, betrag: b.betrag),
    ],
    zahlungen: [for (final z in zahlungen.requireValue) (datum: z.datum, betrag: z.betrag)],
  ));
});

/// Vorschau auf das Jahr nach dem Planjahr – nur für den Jahresplan. Liest
/// keine Buchungen und Zahlungen.
final folgejahrplanProvider = Provider<AsyncValue<Jahresplan>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final eingaben = ref.watch(_planeingabenProvider);

  final offen = _nochNicht<Jahresplan>([plan, eingaben]);
  if (offen != null) return offen;

  final e = eingaben.requireValue;
  return AsyncData(berechneFolgejahr(
    plan: plan.requireValue,
    einnahmen: e.einnahmen,
    ausgaben: e.ausgaben,
    vertraege: e.vertraege,
    kredite: e.kredite,
    abrechnungen: e.abrechnungen,
  ));
});

/// Ob der Jahresplan die Vorschau anbietet: nicht für ein abgeschlossenes
/// Planjahr und nicht für ein Folgejahr, das schon vorbei ist – mit den
/// heute bekannten Beträgen wäre das irreführend.
///
/// `null`, solange Planjahr oder abgeschlossene Jahre laden, neu laden oder
/// einen Fehler haben: Ein Strom behält beim Neuaufbau seinen alten Wert, der
/// zu einer anderen Datenbank gehören kann.
final vorschauMoeglichProvider = Provider<bool?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider);
  final jahre = ref.watch(_abgeschlosseneJahreProvider);
  for (final quelle in <AsyncValue<Object?>>[einstellungen, jahre]) {
    if (quelle.isLoading || quelle.isReloading || quelle.hasError) return null;
  }
  final planjahr = ref.watch(planjahrProvider);
  final abgeschlossen = jahre.value;
  if (planjahr == null || abgeschlossen == null) return null;

  return !abgeschlossen.contains(planjahr) &&
      planjahr + 1 >= ref.watch(stichtagProvider).year;
});

/// Die abgeschlossenen Jahre – eigens gelesen wie in `vermoegen_anbieter.dart`,
/// das diese Datei importiert.
final _abgeschlosseneJahreProvider = StreamProvider<Set<int>>(
  (ref) => JahresabschlussRepository(ref.watch(datenbankProvider))
      .beobachteJahre()
      .map((jahre) => {for (final j in jahre) j.jahr}),
);
