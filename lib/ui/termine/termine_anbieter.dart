import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../data/db/datenbank.dart';
import '../../data/termine_repository.dart';
import '../../domain/kredite/kreditrechner.dart';
import '../../domain/termine/termine.dart';
import '../../domain/verlauf/verlauf.dart';
import '../../domain/zaehler/preise.dart';
import '../baufinanzierung/baufinanzierung_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../steuer/steuer_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';
import '../zaehler/zaehler_anbieter.dart';

final termineRepositoryProvider =
    Provider<TermineRepository>((ref) => TermineRepository(ref.watch(datenbankProvider)));

/// Die selbst eingetragenen Termine nach Datum.
final eigeneTermineProvider = StreamProvider<List<TerminZeile>>(
  (ref) => ref.watch(termineRepositoryProvider).beobachteTermine(),
);

/// Wie viele Monate die Terminliste vorausschaut; `null`, solange die
/// Einstellungen laden.
final terminVorschauProvider = Provider<int?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider).value;
  if (einstellungen == null) return null;
  const e = Einstellung.terminVorschauMonate;
  return int.tryParse(einstellungen[e.schluessel] ?? '') ?? int.parse(e.vorgabe!);
});

/// Alle Termine und Fristen der Vorschau: offene Kündigungsfristen,
/// Vertragsenden und Sonderkündigungen nach einer Erhöhung durch den
/// Anbieter, Zählerablesungen samt Preiswechseln, Preisgarantien und Vorräten,
/// letzte Kreditraten, Sparziele, Abrechnungen, Zinsbindung, Steuererklärung
/// und eigene Termine.
final terminlisteProvider = Provider<AsyncValue<Terminliste>>((ref) {
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final abrechnungen = ref.watch(abrechnungenProvider);
  final eigene = ref.watch(eigeneTermineProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final zaehler = ref.watch(zaehleruebersichtProvider);
  final nebenkosten = ref.watch(nebenkostenProvider);
  final baufinanzierung = ref.watch(baufinanzierungProvider);
  final vorschau = ref.watch(terminVorschauProvider);
  // Die Steuerschätzung hält die Liste nicht auf; ohne Lohn und Renten gibt es keine Frist.
  final steuer = ref.watch(steueruebersichtProvider).value;

  for (final quelle in <AsyncValue<Object?>>[
    vertraege, kredite, abrechnungen, eigene, sparziele, zaehler, nebenkosten, baufinanzierung,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (vorschau == null) return const AsyncLoading();
  final bau = baufinanzierung.requireValue;
  final stichtag = ref.watch(stichtagProvider);

  return AsyncData(berechneTermine(
    stichtag: stichtag,
    horizontMonate: vorschau,
    eintraege: [
      // Erst alle Kündigungsfristen, dann alle Vertragsenden, dann die
      // Sonderkündigungen: Am selben Tag bleibt diese Reihenfolge stehen.
      for (final v in vertraege.requireValue)
        Termineintrag.kuendigungsfrist(
          vertrag: v.vertrag.name,
          aktiv: v.fristen.fristOffen,
          kuendigenBis: v.fristen.kuendigenBis,
        ),
      for (final v in vertraege.requireValue)
        if (v.vertrag.endetAm != null)
          Termineintrag.vertragsende(
            vertrag: v.vertrag.name,
            datum: vertragsendetag(endetAm: v.vertrag.endetAm, stichtag: stichtag),
          ),
      for (final v in vertraege.requireValue)
        if (v.lauf.zaehlt)
          for (final b in v.beitraege)
            // Nur eine Erhöhung, die auch zählt, gibt ein Sonderkündigungsrecht.
            if (b.erhoehungDurchAnbieter &&
                !v.lauf.zerlegung.istRuhend(Stand(gueltigAb: b.gueltigAb, wert: b.betrag)))
              Termineintrag.sonderkuendigungVertrag(
                vertrag: v.vertrag.name,
                datum: sonderkuendigungstag(gueltigAb: b.gueltigAb, stichtag: stichtag),
              ),
      for (final z in zaehler.requireValue) ...[
        if (z.zeile.istVorrat)
          Termineintrag.bestandsablesung(
            vorrat: z.zeile.name,
            naechste: z.stand.naechsteAblesung,
          )
        else
          Termineintrag.zaehlerablesung(
            zaehler: z.zeile.name,
            naechste: z.stand.naechsteAblesung,
          ),
        for (final t in z.preistermine)
          switch (t.art) {
            Preisterminart.ablesungZumPreiswechsel =>
              Termineintrag.ablesungZumPreiswechsel(zaehler: z.zeile.name, datum: t.datum),
            Preisterminart.sonderkuendigung =>
              Termineintrag.sonderkuendigung(zaehler: z.zeile.name, datum: t.datum),
            Preisterminart.preisgarantie =>
              Termineintrag.preisgarantie(zaehler: z.zeile.name, datum: t.datum),
          },
        if (z.stand.vorrat case final lage?)
          z.zeile.meldebestand == null
              ? Termineintrag.vorratAufgebraucht(vorrat: z.zeile.name, datum: lage.reichtBis)
              : Termineintrag.nachbestellen(vorrat: z.zeile.name, datum: lage.nachbestellenAm),
      ],
      for (final k in kredite.requireValue)
        Termineintrag.letzteRate(
          kredit: k.zeile.name,
          laeuft: k.stand.status == KreditStatus.laeuft,
          voraussichtlichesEnde: k.stand.voraussichtlichesEnde,
        ),
      for (final z in sparziele.requireValue.ziele)
        Termineintrag.sparziel(name: z.ziel.name, zieldatum: z.ziel.zieldatum),
      for (final a in abrechnungen.requireValue)
        Termineintrag.abrechnung(
          name: a.name,
          beruecksichtigen: a.beruecksichtigen,
          faelligAm: a.faelligAm,
        ),
      Termineintrag.einwendungsfrist(nebenkosten.requireValue.ergebnis.einwendungenBis),
      if (steuer != null && steuer.hatEinkuenfte)
        Termineintrag.steuererklaerung(
          steuerjahr: steuer.steuerjahr,
          pflicht: steuer.schaetzung.pflichtveranlagung,
          frist: steuer.schaetzung.abgabefrist,
        ),
      if (bau != null) ...[
        Termineintrag.endeZinsbindung(aktiv: bau.darlehen.aktiv, ende: bau.endeZinsbindung),
        Termineintrag.forwardDarlehen(
          aktiv: bau.darlehen.aktiv,
          vergleichAb: bau.forwardVergleichAb,
        ),
      ],
      for (final t in eigene.requireValue)
        Termineintrag.eigener(id: t.id, datum: t.datum, termin: t.termin, bereich: t.bereich),
    ],
  ));
});

/// Vorschläge für den Bereich eines eigenen Termins: die Bereiche der Module,
/// einige übliche und alle, die schon verwendet werden.
final terminbereicheProvider = Provider<List<String>>((ref) {
  final eigene = ref.watch(eigeneTermineProvider).value ?? const <TerminZeile>[];
  final bereiche = {
    for (final quelle in Terminquelle.values) quelle.bereich,
    'Finanzplanung',
    'Gesundheit',
    'Mobilität',
    'Versicherungen',
    'Wohnen',
    for (final t in eigene) t.bereich,
  };
  return bereiche.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
});
