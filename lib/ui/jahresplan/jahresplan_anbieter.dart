import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/abrechnungen_repository.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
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

/// Der Jahresplan des Planjahres aus allen Eingabe-Modulen.
final jahresplanProvider = Provider<AsyncValue<Jahresplan>>((ref) {
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final abrechnungen = ref.watch(abrechnungenProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final anfangssaldo = ref.watch(anfangssaldoProvider);

  for (final quelle in <AsyncValue<Object?>>[
    einnahmen, ausgaben, vertraege, kredite, abrechnungen, buchungen, zahlungen,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (planjahr == null || anfangssaldo == null) return const AsyncLoading();

  return AsyncData(berechneJahresplan(
    planjahr: planjahr,
    anfangssaldo: anfangssaldo,
    einnahmen: [
      for (final p in einnahmen.requireValue)
        (monatlich: p.monatlich, beginn: p.posten.beginn, ende: p.posten.ende),
    ],
    ausgaben: [
      for (final p in ausgaben.requireValue)
        (monatlich: p.monatlich, beginn: p.posten.beginn, ende: p.posten.ende),
    ],
    vertraege: [
      for (final v in vertraege.requireValue) (monatlich: v.monatlich, beginn: v.vertrag.beginn),
    ],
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
    buchungen: [
      for (final b in buchungen.requireValue)
        (datum: b.datum, einnahme: b.typ == buchungstypEinnahme, betrag: b.betrag),
    ],
    zahlungen: [for (final z in zahlungen.requireValue) (datum: z.datum, betrag: z.betrag)],
  ));
});
