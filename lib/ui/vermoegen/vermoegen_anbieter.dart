import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../data/seed/listen.dart' as listen;
import '../../data/vermoegen_repository.dart';
import '../../domain/konten/kontostand.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../../domain/vermoegen/kontoverknuepfung.dart';
import '../../domain/vermoegen/sparziele.dart';
import '../../domain/vermoegen/vermoegen.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';

final vermoegenRepositoryProvider =
    Provider<VermoegenRepository>((ref) => VermoegenRepository(ref.watch(datenbankProvider)));

/// Alle Vermögenspositionen.
final vermoegenspositionenProvider = StreamProvider<List<VermoegenZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachtePositionen(),
);

/// Die festgehaltenen Monatsstände, neueste zuerst.
final vermoegensstaendeProvider = StreamProvider<List<VermoegensstandZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachteStaende(),
);

final _sparzielzeilenProvider = StreamProvider<List<SparzielZeile>>(
  (ref) => ref.watch(vermoegenRepositoryProvider).beobachteSparziele(),
);

/// Ein Konto, wie es die Verknüpfung mit einer Position braucht; einen Anfang
/// hat es nur, wenn Anfangsstand und Anfangsdatum gesetzt sind.
Positionskonto positionskontoAus(KontoZeile k) => (
      id: k.id,
      art: k.art,
      position: k.position,
      geschlossenAm: k.geschlossenAm,
      anfang: _anfang(k),
    );

Kontoanfang? _anfang(KontoZeile k) => k.anfangsstand == null || k.anfangsstandAm == null
    ? null
    : (stand: k.anfangsstand!, am: nurDatum(k.anfangsstandAm!));

/// Ein Stand laut Bank mit seinem Tag.
typedef StandLautBank = ({DateTime tag, double stand});

/// Je Konto-id der jüngste Stand laut Bank bis einschließlich zum Stichtag
/// (siehe [letzterStandLautBank]); Konten ohne einen solchen Stand fehlen.
///
/// Ein Stand nach dem Stichtag – ein im Voraus eingetragener Abgleich oder
/// ein künftiger Anfangsstand – zählt nicht: Es gibt ihn noch nicht.
///
/// Lädt eine Quelle oder hat sie einen Fehler, lädt er bzw. reicht den Fehler
/// weiter – auch wenn die Quelle einen alten Wert behält. Der Positionsdialog
/// bietet sonst einen Stand an, der nicht mehr gilt.
final standLautBankJeKontoProvider = Provider<AsyncValue<Map<int, StandLautBank>>>((ref) {
  final konten = ref.watch(kontenProvider);
  final abgleiche = ref.watch(kontoabgleicheProvider);
  final stichtag = ref.watch(stichtagProvider);
  for (final quelle in <AsyncValue<Object?>>[konten, abgleiche]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (quelle.isLoading || !quelle.hasValue) return const AsyncLoading();
  }

  final jeKonto = <int, List<Kontoabgleich>>{};
  for (final a in abgleiche.requireValue) {
    jeKonto
        .putIfAbsent(a.kontoId, () => [])
        .add((id: a.id, datum: nurDatum(a.datum), kontostand: a.kontostand));
  }
  return AsyncData({
    for (final k in konten.requireValue)
      k.id: ?letzterStandLautBank(_anfang(k), jeKonto[k.id] ?? const [], bis: stichtag),
  });
});

/// Je Positions-id der Stand laut Bank des verknüpften Kontos, wenn er neuer
/// ist als „Stand per“ der Position (siehe [kontostandNeuer]); Positionen ohne
/// Konto oder ohne neueren Stand fehlen. Die Tabelle markiert sie; fortgeschrieben
/// wird nichts.
///
/// Laden und Fehler wie bei [standLautBankJeKontoProvider].
final kontostandNeuerProvider = Provider<AsyncValue<Map<int, StandLautBank>>>((ref) {
  final positionen = ref.watch(vermoegenspositionenProvider);
  final staende = ref.watch(standLautBankJeKontoProvider);
  for (final quelle in <AsyncValue<Object?>>[positionen, staende]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (quelle.isLoading || !quelle.hasValue) return const AsyncLoading();
  }

  final jeKonto = staende.requireValue;
  return AsyncData({
    for (final p in positionen.requireValue)
      if (p.kontoId case final konto?)
        if (jeKonto[konto] case final stand? when kontostandNeuer(p.standPer, stand)) p.id: stand,
  });
});

/// Gesamt- und Nettovermögen, Notgroschen und Vermögen nach Art.
final vermoegensuebersichtProvider = Provider<AsyncValue<Vermoegensuebersicht>>((ref) {
  final positionen = ref.watch(vermoegenspositionenProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final plan = ref.watch(jahresplanProvider);
  final einstellungen = ref.watch(einstellungenProvider);

  for (final quelle in <AsyncValue<Object?>>[positionen, kredite, plan, einstellungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  const monate = Einstellung.notgroschenMonate;
  return AsyncData(berechneVermoegen(
    positionen: [
      for (final p in positionen.requireValue) (art: p.art, stand: p.stand, liquide: p.liquide),
    ],
    arten: listen.vermoegensarten,
    verbindlichkeiten:
        kredite.requireValue.fold(0, (summe, k) => summe + k.stand.restschuldIst),
    ausgabenMonat: plan.requireValue.summe((m) => m.ausgabenGesamt) / 12,
    notgroschenMonate: double.tryParse(einstellungen.requireValue[monate.schluessel] ?? '') ??
        double.parse(monate.vorgabe!),
  ));
});

/// Ein Sparziel mit seinen berechneten Werten.
typedef SparzielMitStand = ({SparzielZeile ziel, SparzielStand stand});

/// Alle Sparziele mit Stand zum Stichtag und der Sparplan-Check.
typedef Sparzieluebersicht = ({List<SparzielMitStand> ziele, Sparplan plan});

final sparzieluebersichtProvider = Provider<AsyncValue<Sparzieluebersicht>>((ref) {
  final zeilen = ref.watch(_sparzielzeilenProvider);
  final plan = ref.watch(jahresplanProvider);
  final stichtag = ref.watch(stichtagProvider);

  for (final quelle in <AsyncValue<Object?>>[zeilen, plan]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final ziele = [
    for (final z in zeilen.requireValue)
      (
        ziel: z,
        stand: berechneSparziel(
          zielbetrag: z.zielbetrag,
          zieldatum: z.zieldatum,
          bereitsGespart: z.bereitsGespart,
          geplanteRate: z.geplanteRate,
          stichtag: stichtag,
        ),
      ),
  ];
  return AsyncData((
    ziele: ziele,
    plan: berechneSparplan(
      freiMonat: plan.requireValue.summe((m) => m.saldo) / 12,
      ziele: [
        for (final z in zeilen.requireValue)
          (
            zielbetrag: z.zielbetrag,
            bereitsGespart: z.bereitsGespart,
            geplanteRate: z.geplanteRate,
          ),
      ],
      staende: [for (final z in ziele) z.stand],
    ),
  ));
});

/// Die Vermögensart der Girokonten – die erste der Liste. Aus der Liste
/// genommen, damit eine Umbenennung dort nicht an zwei Stellen nötig wird.
final artGirokonto = listen.vermoegensarten.first;

/// Die Werte von jetzt für einen Stand: Vermögen, davon liquide, Kontostand
/// der Girokonten und Sparziele angespart (siehe [standwerte]).
final aktuelleStandwerteProvider = Provider<AsyncValue<Standwerte>>((ref) {
  final positionen = ref.watch(vermoegenspositionenProvider);
  final ziele = ref.watch(_sparzielzeilenProvider);

  for (final quelle in <AsyncValue<Object?>>[positionen, ziele]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  return AsyncData(standwerte(
    positionen: [
      for (final p in positionen.requireValue) (art: p.art, stand: p.stand, liquide: p.liquide),
    ],
    bereitsGespart: [for (final z in ziele.requireValue) z.bereitsGespart],
    artGirokonto: artGirokonto,
  ));
});

/// Ob es etwas festzuhalten gibt – mindestens eine Position, einen Kredit
/// oder ein Sparziel; `null`, solange etwas davon lädt oder nicht zu lesen ist.
final _etwasFestzuhaltenProvider = Provider<bool?>((ref) {
  final positionen = ref.watch(vermoegenspositionenProvider).value;
  final ziele = ref.watch(_sparzielzeilenProvider).value;
  final kredite = ref.watch(kredituebersichtProvider).value;
  if (positionen == null || ziele == null || kredite == null) return null;
  return positionen.isNotEmpty || ziele.isNotEmpty || kredite.isNotEmpty;
});

/// Die abgeschlossenen Jahre – die Zeilen der Tabelle `Jahre`. Eigens hier
/// gelesen: Die Anbieter des Jahresabschlusses bauen auf diese Datei auf.
final _abgeschlosseneJahreProvider = StreamProvider<Set<int>>(
  (ref) => JahresabschlussRepository(ref.watch(datenbankProvider))
      .beobachteJahre()
      .map((jahre) => {for (final j in jahre) j.jahr}),
);

/// Wie es um den Stand zum 31.12. des Planjahrs steht.
class Jahresendstand {
  const Jahresendstand({required this.lage, this.planjahr, this.dezemberstand});

  /// Solange etwas lädt: keine Lage, nichts bekannt.
  static const unbekannt = Jahresendstand(lage: Jahresendlage.keine);

  final Jahresendlage lage;

  /// Das Planjahr; `null`, solange die Einstellungen laden.
  final int? planjahr;

  /// Der festgehaltene Stand zum 31.12. des Planjahrs; `null`, wenn es keinen
  /// gibt oder die Stände noch laden.
  final VermoegensstandZeile? dezemberstand;
}

/// Die Lage zum Jahresende samt Planjahr und Dezember-Stand (siehe
/// [jahresendlage]); [Jahresendstand.unbekannt], solange etwas lädt oder nicht
/// zu lesen ist – auch die abgeschlossenen Jahre.
final jahresendstandProvider = Provider<Jahresendstand>((ref) {
  final stichtag = ref.watch(stichtagProvider);
  final planjahr = ref.watch(planjahrProvider);
  final staende = ref.watch(vermoegensstaendeProvider).value;
  final etwas = ref.watch(_etwasFestzuhaltenProvider);
  final abgeschlossen = ref.watch(_abgeschlosseneJahreProvider).value;
  if (planjahr == null || staende == null || etwas == null || abgeschlossen == null) {
    return Jahresendstand.unbekannt;
  }

  final ende = jahresende(planjahr);
  final dezember = staende.where((s) => s.monat == ende).firstOrNull;
  return Jahresendstand(
    lage: jahresendlage(
      stichtag: stichtag,
      planjahr: planjahr,
      dezemberstand: dezember == null ? null : (automatischAm: dezember.automatischAm),
      etwasFestzuhalten: etwas,
      planjahrAbgeschlossen: abgeschlossen.contains(planjahr),
    ),
    planjahr: planjahr,
    dezemberstand: dezember,
  );
});

/// Was die App zum 31.12. von selbst festhält: das Jahr, die Werte von jetzt
/// und die Schulden zum Jahresende.
typedef Jahresendvorhaben = ({int jahr, Standwerte werte, double schulden});

/// Das Festhalten des Stands zum 31.12., wenn es jetzt fällig ist (siehe
/// [jahresendstandFaellig]); sonst `null` – auch, solange irgendetwas dafür
/// noch lädt, neu lädt oder nicht zu lesen ist: Halb geladen wären die Werte
/// falsch. Festhalten mit [VermoegenRepository.halteJahresendstandFest].
///
/// Gefragt wird `isLoading`, nicht nur, ob ein Wert da ist: Öffnet die App
/// die Datenbank neu (Wiederherstellen, Wechsel des Datenordners), behalten
/// die Ströme ihren alten Wert, bis die neue Datenbank liefert. Das Vorhaben
/// bestünde sonst einen Augenblick lang aus Werten der vorigen Datenbank oder
/// einem Gemisch, und der Wächter schriebe sie in die neue. Ebenso `hasError`:
/// Scheitert ein Strom der neuen Datenbank, bleibt der alte Wert dennoch da.
final faelligerJahresendstandProvider = Provider<Jahresendvorhaben?>((ref) {
  final quellen = <AsyncValue<Object?>>[
    ref.watch(einstellungenProvider),
    ref.watch(vermoegenspositionenProvider),
    ref.watch(_sparzielzeilenProvider),
    ref.watch(_abgeschlosseneJahreProvider),
  ];
  final kreditdatenLaden = ref.watch(kreditdatenLadenProvider);
  if (kreditdatenLaden || quellen.any((q) => q.isLoading || q.hasError)) return null;

  final stichtag = ref.watch(stichtagProvider);
  final einstellungen = ref.watch(einstellungenProvider).value;
  final planjahr = ref.watch(planjahrProvider);
  final etwas = ref.watch(_etwasFestzuhaltenProvider);
  final abgeschlossen = ref.watch(_abgeschlosseneJahreProvider).value;
  if (einstellungen == null || planjahr == null || etwas == null || abgeschlossen == null) {
    return null;
  }
  final faellig = jahresendstandFaellig(
    stichtag: stichtag,
    planjahr: planjahr,
    gemerktesJahr: gemerktesJahrAus(einstellungen[Einstellung.jahresendstandJahr.schluessel]),
    etwasFestzuhalten: etwas,
    planjahrAbgeschlossen: abgeschlossen.contains(planjahr),
  );
  if (!faellig) return null;

  final werte = ref.watch(aktuelleStandwerteProvider).value;
  final schulden =
      ref.watch(restschuldZumTagProvider(schuldentag(jahresende(planjahr), stichtag))).value;
  if (werte == null || schulden == null) return null;
  return (jahr: planjahr, werte: werte, schulden: schulden);
});
