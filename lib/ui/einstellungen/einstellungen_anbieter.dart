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
import '../haushaltsbuch/kontoimport_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';

final einstellungenRepositoryProvider = Provider<EinstellungenRepository>(
  (ref) => EinstellungenRepository(ref.watch(datenbankProvider)),
);

/// Wer eine Kategorie verwendet.
class Kategorieverwendung {
  const Kategorieverwendung({this.eintraege = 0, this.stichworte = 0, this.importzeilen = 0});

  /// Einnahmen, Ausgaben, Verträge und Buchungen mit dieser Kategorie.
  final int eintraege;

  /// Stichwörter des Kontoimports, die auf die Kategorie zeigen.
  final int stichworte;

  /// Offene Importzeilen, bei denen die Kategorie von Hand gewählt ist.
  final int importzeilen;

  int get kontoimport => stichworte + importzeilen;

  int get gesamt => eintraege + kontoimport;

  /// Nur noch Stichwörter oder Importzeilen tragen die Kategorie – sie lässt
  /// sich löschen, wenn der Kontoimport eine andere dafür bekommt.
  bool get nurKontoimport => eintraege == 0 && kontoimport > 0;
}

/// Wie oft jeder Wert der Kategorienliste [liste] verwendet wird: von
/// Einnahmen, Ausgaben, Verträgen und Buchungen und vom Kontoimport.
final kategorieverwendungProvider =
    Provider.family<Map<String, Kategorieverwendung>, String>((ref, liste) {
  final eintraege = <String, int>{};
  final stichworte = <String, int>{};
  final importzeilen = <String, int>{};
  void zaehle(Map<String, int> zaehler, String kategorie) =>
      zaehler[kategorie] = (zaehler[kategorie] ?? 0) + 1;

  final einnahmen = liste == Listen.kategorienEinnahmen;
  final art = einnahmen ? Postenart.einnahme : Postenart.ausgabe;
  for (final p in ref.watch(postenuebersichtProvider(art)).value ?? const <PostenMitStand>[]) {
    zaehle(eintraege, p.posten.kategorie);
  }
  if (!einnahmen) {
    for (final v in ref.watch(vertragsuebersichtProvider).value ?? const <VertragMitStand>[]) {
      zaehle(eintraege, v.vertrag.kategorie);
    }
  }
  final listeEinnahmen =
      ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value ?? const <String>[];
  final listeAusgaben =
      ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value ?? const <String>[];
  for (final b in ref.watch(buchungenProvider).value ?? const <BuchungZeile>[]) {
    // Auch Erstattungen: Eingänge unter einer Kategorie, die nur die Ausgaben führen.
    final zaehltZu = EinstellungenRepository.buchungZaehltZu(
      liste,
      einnahme: b.typ == buchungstypEinnahme,
      kategorie: b.kategorie,
      einnahmen: listeEinnahmen,
      ausgaben: listeAusgaben,
    );
    if (zaehltZu) zaehle(eintraege, b.kategorie);
  }

  for (final s in ref.watch(stichwortzeilenProvider).value ?? const <StichwortZeile>[]) {
    final zaehltZu = EinstellungenRepository.stichworteZaehlenZu(
      liste,
      s.kategorie,
      einnahmen: listeEinnahmen,
      ausgaben: listeAusgaben,
    );
    if (zaehltZu) {
      zaehle(stichworte, s.kategorie);
    }
  }
  for (final z in ref.watch(importzeilenProvider).value ?? const <ImportZeile>[]) {
    // Wie beim Umbenennen: Ein Betrag über 0 ist eine Einnahme.
    if (z.kategorieManuell.isNotEmpty && (z.betrag > 0) == einnahmen) {
      zaehle(importzeilen, z.kategorieManuell);
    }
  }

  return {
    for (final kategorie in {...eintraege.keys, ...stichworte.keys, ...importzeilen.keys})
      kategorie: Kategorieverwendung(
        eintraege: eintraege[kategorie] ?? 0,
        stichworte: stichworte[kategorie] ?? 0,
        importzeilen: importzeilen[kategorie] ?? 0,
      ),
  };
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
