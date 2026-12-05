import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/einstellungen_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/seed/parameter_seed.dart';
import '../../data/seed/steuerparameter_2026.dart';
import '../../domain/parameter/parametersatz.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';

final einstellungenRepositoryProvider = Provider<EinstellungenRepository>(
  (ref) => EinstellungenRepository(ref.watch(datenbankProvider)),
);

/// Wie viele Einnahmen, Ausgaben, Verträge und Buchungen jeden Wert der
/// Kategorienliste [liste] tragen.
final kategorieverwendungProvider = Provider.family<Map<String, int>, String>((ref, liste) {
  final zaehler = <String, int>{};
  void zaehle(String kategorie) => zaehler[kategorie] = (zaehler[kategorie] ?? 0) + 1;

  final einnahmen = liste == Listen.kategorienEinnahmen;
  final art = einnahmen ? Postenart.einnahme : Postenart.ausgabe;
  for (final p in ref.watch(postenuebersichtProvider(art)).value ?? const <PostenMitStand>[]) {
    zaehle(p.posten.kategorie);
  }
  if (!einnahmen) {
    for (final v in ref.watch(vertragsuebersichtProvider).value ?? const <VertragMitStand>[]) {
      zaehle(v.vertrag.kategorie);
    }
  }
  for (final b in ref.watch(buchungenProvider).value ?? const <BuchungZeile>[]) {
    if ((b.typ == buchungstypEinnahme) == einnahmen) zaehle(b.kategorie);
  }
  return zaehler;
});

/// Ein Steuer- oder Sozialparameter mit dem Stand, der im Planjahr gilt.
class ParameterStand {
  const ParameterStand({required this.gueltig, required this.staende, required this.einheit});

  /// Der Stand für das Planjahr. Gibt es noch keinen, der früheste spätere.
  final ParameterwertZeile gueltig;

  /// Alle Stände des Parameters, älteste zuerst.
  final List<ParameterwertZeile> staende;
  final Parametereinheit einheit;

  String get wertText => parameterText(gueltig.wert, einheit);
}

final _einheiten = {for (final p in steuerparameter2026) p.schluessel: p.einheit};

/// Wert eines Parameters mit seiner Einheit: `12.348 €`, `0,38 €`, `14,6 %`.
String parameterText(double wert, Parametereinheit einheit) => switch (einheit) {
      Parametereinheit.euro => wert == wert.roundToDouble() ? euroGanz(wert) : euro(wert),
      Parametereinheit.prozent => '${parameterZahl(wert, einheit)}\u00A0%',
      Parametereinheit.zahl => zahlGenau(wert),
    };

/// Wert eines Parameters, wie er im Eingabefeld steht – Prozente als `14,6`.
String parameterZahl(double wert, Parametereinheit einheit) =>
    zahlGenau(einheit == Parametereinheit.prozent ? wert * 100 : wert);

/// Alle Parameter nach Bezeichnung mit ihrem Stand für das Planjahr.
final parameteruebersichtProvider = Provider<AsyncValue<List<ParameterStand>>>((ref) {
  final zeilen = ref.watch(_parameterzeilenProvider);
  final planjahr = ref.watch(planjahrProvider);
  if (zeilen.hasError) return AsyncError(zeilen.error!, zeilen.stackTrace!);
  if (!zeilen.hasValue || planjahr == null) return const AsyncLoading();

  final jeSchluessel = <String, List<ParameterwertZeile>>{};
  for (final z in zeilen.requireValue) {
    jeSchluessel.putIfAbsent(z.schluessel, () => []).add(z);
  }
  return AsyncData([
    for (final staende in jeSchluessel.values)
      () {
        staende.sort((a, b) => a.gueltigAbJahr.compareTo(b.gueltigAbJahr));
        return ParameterStand(
          gueltig: staende.lastWhere(
            (s) => s.gueltigAbJahr <= planjahr,
            orElse: () => staende.first,
          ),
          staende: staende,
          einheit: _einheiten[staende.first.schluessel] ?? Parametereinheit.zahl,
        );
      }(),
  ]);
});

/// Die Parameter, mit denen ein Jahr gerechnet wird.
class Parameterjahr {
  const Parameterjahr({required this.satz, required this.stand});

  final Parametersatz satz;

  /// Das jüngste Jahr, ab dem einer der verwendeten Werte gilt – weicht es
  /// vom gerechneten Jahr ab, sind die Parameter für dieses Jahr zu prüfen.
  final int stand;
}

/// Die Parameter für ein beliebiges Jahr. Je Parameter gilt der jüngste
/// Stand, der nicht nach dem Jahr liegt; gibt es noch keinen, der früheste
/// spätere – so lässt sich auch ein Jahr vor dem ersten Stand rechnen.
final parameterjahrProvider = Provider.family<AsyncValue<Parameterjahr>, int>((ref, jahr) {
  final zeilen = ref.watch(_parameterzeilenProvider);
  if (zeilen.hasError) return AsyncError(zeilen.error!, zeilen.stackTrace!);
  if (!zeilen.hasValue) return const AsyncLoading();

  final gewaehlt = <String, ParameterwertZeile>{};
  for (final z in zeilen.requireValue) {
    final bisher = gewaehlt[z.schluessel];
    final gilt = z.gueltigAbJahr <= jahr;
    final besser = bisher == null ||
        (gilt
            ? bisher.gueltigAbJahr > jahr || z.gueltigAbJahr > bisher.gueltigAbJahr
            : bisher.gueltigAbJahr > jahr && z.gueltigAbJahr < bisher.gueltigAbJahr);
    if (besser) gewaehlt[z.schluessel] = z;
  }
  return AsyncData(Parameterjahr(
    satz: Parametersatz(jahr, {for (final e in gewaehlt.entries) e.key: e.value.wert}),
    stand: gewaehlt.values.fold(0, (stand, z) => z.gueltigAbJahr > stand ? z.gueltigAbJahr : stand),
  ));
});

final _parameterzeilenProvider = StreamProvider<List<ParameterwertZeile>>(
  (ref) => ref.watch(einstellungenRepositoryProvider).beobachteParameter(),
);
