import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/runden.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart' show abrechnungstitel;
import '../../domain/nebenkosten/wohnung.dart';
import '../../domain/parameter/parameterlieferung.dart' show Parameterherkunft;
import '../../domain/termine/termine.dart' show Terminart, terminschluessel;
import '../einstellungen/einstellungen_anbieter.dart';
import '../termine/termine_anbieter.dart' show erledigteTermineProvider;
import 'wohnungen_anbieter.dart';

final nebenkostenRepositoryProvider = Provider<NebenkostenRepository>(
  (ref) => NebenkostenRepository(ref.watch(datenbankProvider)),
);

/// Alle Abrechnungen, wie sie gespeichert sind, auch nicht lesbare.
final abrechnungszeilenProvider = StreamProvider<List<Eckdatenzeile>>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachteAbrechnungen(),
);

/// Die Kostenarten aller Abrechnungen.
final abrechnungspositionenProvider = StreamProvider<List<NebenkostenpositionZeile>>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachtePositionen(),
);

/// Die festgehaltenen Belege aller Abrechnungen.
final _festgehaltene35aProvider = StreamProvider<List<SteuerbelegZeile>>(
  (ref) => ref.watch(nebenkostenRepositoryProvider).beobachteFestgehaltene35a(),
);

/// Die Ströme, aus denen die Abrechnungen und ihre festgehaltenen Belege kommen –
/// zum Verwerfen, wenn sie frisch gelesen werden müssen. Einstellungen, Parameter
/// und erledigte Termine fehlen hier: Sie gehören nicht nur zu den Nebenkosten,
/// und wer sie braucht, nennt sie selbst daneben.
final nebenkostenstroeme = <StreamProvider<Object?>>[
  abrechnungszeilenProvider,
  abrechnungspositionenProvider,
  _festgehaltene35aProvider,
  wohnungenProvider,
];

/// Das Steuerjahr, in dem ein gespeicherter Beleg zählt.
int steuerjahrVon(SteuerbelegZeile beleg) => beleg.steuerjahr ?? beleg.datum.year;

/// Die Angaben, die die Fristen brauchen; in der Reihenfolge der [wohnungen].
List<Wohnungsangaben> wohnungsangabenAus(Iterable<Wohnung> wohnungen) => [
      for (final w in wohnungen)
        (
          id: w.id,
          name: w.name,
          nutzung: w.nutzung,
          pauschale: w.pauschale,
          eingezogenAm: w.eingezogenAm,
          beendetAm: w.beendetAm,
        ),
    ];

/// Die Ermäßigungssätze nach § 35a für [jahr]; ein fehlender Schlüssel ergibt
/// `null`.
Paragraf35aSaetze paragraf35aSaetze(int jahr, List<ParameterStand> staende) {
  ParameterStand? stand(String schluessel) =>
      staende.where((p) => p.gueltig.schluessel == schluessel).firstOrNull;
  final haushaltsnah = stand('P_HHQuote');
  final handwerker = stand('P_HWQuote');
  return (
    jahr: jahr,
    haushaltsnah: haushaltsnah?.gueltig.wert,
    handwerker: handwerker?.gueltig.wert,
    vorlaeufig: {
      if (haushaltsnah?.herkunft == Parameterherkunft.vorlaeufig) Paragraf35a.haushaltsnah,
      if (handwerker?.herkunft == Parameterherkunft.vorlaeufig) Paragraf35a.handwerker,
    },
  );
}

/// Eine Abrechnung mit allem, was Karten, Liste und Termine von ihr zeigen.
class Nebenkostenuebersicht {
  const Nebenkostenuebersicht({
    required this.id,
    required this.zeile,
    required this.wohnung,
    required this.positionen,
    required this.ergebnis,
    required this.paragraf35a,
    required this.prueftermin,
    required this.prueftitel,
    required this.haken,
    required this.urspruenglichId,
    required this.ersetztDurchId,
  });

  /// Nummer der Eckdaten; 1 auch dann, wenn es dazu nur Kostenarten gibt.
  final int id;

  /// Die gespeicherten Eckdaten; `null`, solange es nur Kostenarten gibt.
  final NebenkosteneckdatenZeile? zeile;

  /// `null` auch, wenn sich die Wohnungen nicht lesen ließen.
  final Wohnung? wohnung;

  /// Die gespeicherten Positionen – in derselben Reihenfolge wie
  /// `ergebnis.positionen`.
  final List<NebenkostenpositionZeile> positionen;
  final Nebenkostenergebnis ergebnis;
  final AsyncValue<Paragraf35aStand> paragraf35a;

  /// Bis wann zu prüfen ist, und wie der Termin heißt; beides fehlt ohne Frist.
  final Prueftermin? prueftermin;
  final String? prueftitel;

  /// Der Haken an [prueftermin].
  final ErledigterTerminZeile? haken;

  /// Die Abrechnung, die diese berichtigt, und die, die sie ersetzt.
  final int? urspruenglichId;
  final int? ersetztDurchId;

  bool get zaehlt => ersetztDurchId == null;

  /// Das Jahr, in dem der Zeitraum endet; `null` ohne Ende.
  int? get jahr => ergebnis.eckdaten.jahr;

  /// Der Name ohne die Wohnung.
  String get name => _name(ergebnis.eckdaten, berichtigt: urspruenglichId != null);
}

String _name(Eckdaten eckdaten, {required bool berichtigt}) =>
    '${abrechnungstitel(eckdaten)}${berichtigt ? ' (berichtigt)' : ''}';

/// Eine Abrechnung, die sich nicht lesen oder rechnen lässt, mit dem Grund.
class NichtLesbareAbrechnung {
  const NichtLesbareAbrechnung({
    required this.id,
    required this.fehler,
    this.wohnungId,
    this.ersetztDurchId,
  });

  final int id;
  final Object fehler;
  final int? wohnungId;
  final int? ersetztDurchId;
}

class Abrechnungsliste {
  const Abrechnungsliste({
    this.lesbare = const [],
    this.nichtLesbare = const [],
    this.staende = const [],
  });

  /// Beide nach der Nummer.
  final List<Nebenkostenuebersicht> lesbare;
  final List<NichtLesbareAbrechnung> nichtLesbare;

  /// Dieselben Abrechnungen für Summen und Termine.
  final List<Nebenkostenstand> staende;

  /// Weder eine Abrechnung noch eine Kostenart.
  bool get leer => lesbare.isEmpty && nichtLesbare.isEmpty;

  Nebenkostenuebersicht? mit(int id) => lesbare.where((a) => a.id == id).firstOrNull;

  Iterable<Nebenkostenuebersicht> get zaehlende => lesbare.where((a) => a.zaehlt);

  /// Alle Fassungen, zu denen [id] gehört, die älteste zuerst; sonst nur [id].
  List<int> kette(int id) {
    final verweise = [...verweiseVon(staende)];
    for (final letzte in zaehlendeAbrechnungen(verweise)) {
      final fassungen = [letzte, ...berichtigteKette(letzte, verweise)];
      if (fassungen.contains(id)) return [...fassungen.reversed];
    }
    return [id];
  }

  /// Nur die Abrechnungen, deren Wohnung [zeigt].
  Abrechnungsliste _nur(bool Function(int? wohnungId) zeigt) {
    final staende = [for (final s in this.staende) if (zeigt(s.wohnungId)) s];
    final nummern = {for (final s in staende) s.id};
    return Abrechnungsliste(
      lesbare: [for (final a in lesbare) if (nummern.contains(a.id)) a],
      nichtLesbare: [for (final a in nichtLesbare) if (nummern.contains(a.id)) a],
      staende: staende,
    );
  }
}

/// Zeilen, die derselbe Wert sind, solange dieselben dastehen: Sonst rechnete jeder
/// fremde Steuerbeleg und jeder Haken an einem anderen Termin alles neu, was an den
/// Abrechnungen hängt, bis zur Steuer.
@immutable
class _Zeilen<T> {
  const _Zeilen(this.alle);

  final List<T> alle;

  @override
  bool operator ==(Object other) => other is _Zeilen<T> && listEquals(other.alle, alle);

  @override
  int get hashCode => Object.hashAll(alle);
}

/// Lädt [quelle] neu, bleibt der alte Wert.
AsyncValue<_Zeilen<T>> _zeilen<T>(AsyncValue<List<T>> quelle, {bool Function(T)? nur}) =>
    nochNicht<_Zeilen<T>>([quelle]) ??
    AsyncData(_Zeilen([
      for (final zeile in quelle.requireValue)
        if (nur == null || nur(zeile)) zeile,
    ]));

final _belegzeilenProvider = Provider<AsyncValue<_Zeilen<SteuerbelegZeile>>>(
  (ref) => _zeilen(ref.watch(_festgehaltene35aProvider)),
);

/// Die Haken, die zu einer Abrechnung gehören können.
final _pruefhakenProvider = Provider<AsyncValue<_Zeilen<ErledigterTerminZeile>>>((ref) {
  final arten = {Terminart.einwendungsfrist.name, Terminart.beschlussPruefen.name};
  return _zeilen(
    ref.watch(erledigteTermineProvider),
    nur: (haken) => arten.contains(haken.art),
  );
});

/// Alle Abrechnungen, auch wenn keine einzige lesbar ist. Gerechnet werden immer
/// alle auf einmal: Der Vergleich mit dem Vorjahr braucht die Abrechnung davor.
///
/// Die Steuerermäßigung rechnet je Abrechnung mit den Sätzen des Jahres, in dem
/// ihre Beträge zählen: dem der festgehaltenen Belege, sonst dem des Stichtags,
/// sonst dem Planjahr.
final _alleAbrechnungenProvider = Provider<AsyncValue<Abrechnungsliste>>((ref) {
  final zeilen = ref.watch(abrechnungszeilenProvider);
  final positionen = ref.watch(abrechnungspositionenProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final belege = ref.watch(_belegzeilenProvider);
  final wohnungen = ref.watch(wohnungenProvider);
  final pruefhaken = ref.watch(_pruefhakenProvider);
  final offen = nochNicht<Abrechnungsliste>([zeilen, positionen, einstellungen]);
  if (offen != null) return offen;
  // Sind Belege, Wohnungen oder Haken nicht lesbar, fehlt nur, was an ihnen hängt.
  for (final quelle in [belege, wohnungen, pruefhaken]) {
    if (!quelle.hasValue && !quelle.hasError) return const AsyncLoading();
  }
  final planjahr = ref.watch(planjahrProvider);
  if (planjahr == null) {
    final wert = einstellungen.requireValue[Einstellung.planjahr.schluessel];
    return AsyncError(PlanjahrUnlesbar(wert), StackTrace.current);
  }

  final alleBelege = belege.hasError ? const <SteuerbelegZeile>[] : belege.requireValue.alle;
  final alleWohnungen = wohnungen.hasError ? const <Wohnung>[] : wohnungen.requireValue;
  final gespeichert = {for (final z in zeilen.requireValue) z.id: z};
  // Eine Kostenart ohne Zuordnung gehört zur ersten Abrechnung.
  final jePositionen = <int, List<NebenkostenpositionZeile>>{};
  for (final p in positionen.requireValue) {
    (jePositionen[p.eckdatenId ?? 1] ??= []).add(p);
  }

  List<SteuerbelegZeile> belegeVon(int? nummer) =>
      [for (final b in alleBelege) if (belegGehoertZu(b, nummer)) b];

  final lesbareZeilen = <int, NebenkosteneckdatenZeile?>{
    // Bevor es Eckdaten gibt, rechnet die App die ersten Kostenarten mit den
    // Vorgaben.
    if (!gespeichert.containsKey(1) && jePositionen.containsKey(1)) 1: null,
    for (final z in gespeichert.values)
      if (z is LesbareEckdaten) z.id: z.zeile,
  };
  final eingaben = <Nebenkosteneingabe>[];
  for (final MapEntry(key: id, value: zeile) in lesbareZeilen.entries) {
    final eckdaten = zeile == null ? const Eckdaten() : eckdatenAus(zeile);
    final eigene = belegeVon(zeile?.abrechnungNr);
    final jahr = eigene.isEmpty
        ? eckdaten.stichtag35a?.year ?? planjahr
        : steuerjahrVon(eigene.first);
    final parameter = ref.watch(parameteruebersichtFuerProvider(jahr));
    final ohneParameter = nochNicht<Abrechnungsliste>([parameter]);
    if (ohneParameter != null) return ohneParameter;
    eingaben.add((
      id: id,
      wohnungId: zeile?.objektId,
      berichtigtId: zeile?.berichtigtId,
      eckdaten: eckdaten,
      positionen: [for (final p in jePositionen[id] ?? const []) kostenpositionAus(p)],
      saetze: paragraf35aSaetze(jahr, parameter.requireValue),
    ));
  }

  final staende = berechneAbrechnungen(eingaben, unlesbar: [
    for (final z in gespeichert.values)
      if (z is UnlesbareEckdaten)
        UnlesbareNebenkosten(
          id: z.id,
          wohnungId: z.wohnungId,
          berichtigtId: z.berichtigtId,
          fehler: z.fehler,
        ),
  ]);
  final verweise = [...verweiseVon(staende)];
  final ketten = {for (final s in staende) s.id: berichtigteKette(s.id, verweise)};
  final ersetztDurch = {
    for (final MapEntry(key: id, value: kette) in ketten.entries)
      if (kette.isNotEmpty) kette.first: id,
  };
  final angaben = wohnungsangabenAus(alleWohnungen);

  /// Belege und Tag des Festhaltens der nächsten Fassung davor, die es gibt.
  ({int? steuerjahr, int belege})? fruehereFestgehalten(int id) {
    for (final frueher in ketten[id]!) {
      final (nummer, festgehalten) = switch (gespeichert[frueher]) {
        LesbareEckdaten(:final zeile) => (
            zeile.abrechnungNr,
            zeile.paragraf35aFestgehaltenAm != null,
          ),
        // Ob sie festgehalten ist, verraten hier nur noch ihre Belege.
        UnlesbareEckdaten(nummerLesbar: true, :final abrechnungNr) => (
            abrechnungNr,
            belegeVon(abrechnungNr).isNotEmpty,
          ),
        _ => (null, false),
      };
      if (!festgehalten) continue;
      final eigene = belegeVon(nummer);
      return (
        steuerjahr: eigene.isEmpty ? null : steuerjahrVon(eigene.first),
        belege: eigene.length,
      );
    }
    return null;
  }

  AsyncValue<Paragraf35aStand> paragraf35a(Nebenkostenabrechnung a, Wohnung? wohnung) {
    // Ohne die Wohnungen ist nicht bekannt, ob ihr dort selbst wohnt.
    for (final quelle in <AsyncValue<Object?>>[wohnungen, belege]) {
      if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    }
    final zeile = lesbareZeilen[a.id];
    final frueher = fruehereFestgehalten(a.id);
    return AsyncData(Paragraf35aStand(
      abrechnungId: a.id,
      abrechnungNr: zeile?.abrechnungNr ?? 1,
      name: _name(a.eckdaten, berichtigt: ketten[a.id]!.isNotEmpty),
      wohnung: alleWohnungen.length > 1 ? wohnung?.name : null,
      art: a.eckdaten.wirksameArt,
      lage: paragraf35aLage(
        festgehalten: zeile?.paragraf35aFestgehaltenAm != null,
        zaehlt: !ersetztDurch.containsKey(a.id),
        // Gibt es die genannte Wohnung nicht, gilt „selbst bewohnt“.
        selbstBewohnt: wohnung?.selbstBewohnt ?? true,
        urspruenglicheFestgehalten: frueher != null,
        stichtag: a.eckdaten.stichtag35a,
      ),
      betraege: _betraege35a(a.ergebnis),
      stichtag: a.eckdaten.stichtag35a,
      festgehaltenAm: zeile?.paragraf35aFestgehaltenAm,
      belege: belegeVon(zeile?.abrechnungNr),
      vorbelegtMitQuote: a.ergebnis.vorbelegtMitQuote,
      fruehereFestgehalten: frueher,
    ));
  }

  Nebenkostenuebersicht uebersicht(Nebenkostenabrechnung a) {
    final wohnung = alleWohnungen.where((w) => w.id == a.wohnungId).firstOrNull;
    final termin = prueftermin(id: a.id, eckdaten: a.eckdaten);
    final schluessel = termin == null ? null : terminschluessel(termin);
    return Nebenkostenuebersicht(
      id: a.id,
      zeile: lesbareZeilen[a.id],
      wohnung: wohnung,
      positionen: jePositionen[a.id] ?? const [],
      ergebnis: a.ergebnis,
      paragraf35a: paragraf35a(a, wohnung),
      prueftermin: termin,
      prueftitel: prueftitel(a.id, alle: staende, wohnungen: angaben),
      haken: schluessel == null || pruefhaken.hasError
          ? null
          : pruefhaken.requireValue.alle
              .where((h) =>
                  h.art == schluessel.art.name &&
                  h.kennung == schluessel.kennung &&
                  h.anlass == schluessel.anlass)
              .firstOrNull,
      urspruenglichId: ketten[a.id]!.firstOrNull,
      ersetztDurchId: ersetztDurch[a.id],
    );
  }

  return AsyncData(Abrechnungsliste(
    lesbare: [for (final s in staende) if (s is Nebenkostenabrechnung) uebersicht(s)],
    nichtLesbare: [
      for (final s in staende)
        if (s is UnlesbareNebenkosten)
          NichtLesbareAbrechnung(
            id: s.id,
            fehler: s.fehler,
            wohnungId: s.wohnungId,
            ersetztDurchId: ersetztDurch[s.id],
          ),
    ],
    staende: staende,
  ));
});

/// Nur Beträge, von denen auf den Cent etwas bleibt: Andere lassen sich nicht
/// festhalten.
List<Paragraf35aBetrag> _betraege35a(Nebenkostenergebnis e) => [
      for (final b in paragraf35aBetraege(e))
        if (round(b.betrag, 2) > 0) b,
    ];

/// Eine Liste, in der nichts lesbar ist, wird zum Fehler der ersten Abrechnung.
AsyncValue<Abrechnungsliste> _mitLesbaren(AsyncValue<Abrechnungsliste> alle) => switch (alle) {
      AsyncData(value: Abrechnungsliste(lesbare: [], nichtLesbare: [final erste, ...])) =>
        AsyncError(erste.fehler, StackTrace.current),
      _ => alle,
    };

/// Alle Abrechnungen des Haushalts. Ist keine lesbar, aber mindestens eine nicht
/// lesbar, ist dies der Fehler der ersten: Sonst sähe es überall aus, als gäbe es
/// keine. Auch ohne lesbares Planjahr ist es ein Fehler.
final nebenkostenuebersichtProvider = Provider<AsyncValue<Abrechnungsliste>>(
  (ref) => _mitLesbaren(ref.watch(_alleAbrechnungenProvider)),
);

/// Was sich nicht lesen oder rechnen lässt. Anders als die Übersicht liefert dies
/// die Einträge auch dann, wenn keine einzige Abrechnung lesbar ist.
final nichtLesbareAbrechnungenProvider = Provider<AsyncValue<List<NichtLesbareAbrechnung>>>(
  (ref) => ref.watch(_alleAbrechnungenProvider).whenData((liste) => liste.nichtLesbare),
);

/// Nur die der gewählten Wohnung; bei „Alle“ und bei nur einer Wohnung alle.
/// Lädt, solange die Wohnungen neu laden.
final gezeigteAbrechnungenProvider = Provider<AsyncValue<Abrechnungsliste>>((ref) {
  final alle = ref.watch(_alleAbrechnungenProvider);
  final wahl = ref.watch(wohnungswahlProvider);
  final offen = nochNicht<Abrechnungsliste>([alle, wahl]);
  if (offen != null) return offen;
  return _mitLesbaren(AsyncData(alle.requireValue._nur(wahl.requireValue.zeigt)));
});

/// Eine Abrechnung; `null`, wenn es sie nicht gibt oder sie sich nicht lesen lässt.
final nebenkostenabrechnungProvider =
    Provider.family<AsyncValue<Nebenkostenuebersicht?>, int>(
  (ref, id) => ref.watch(nebenkostenuebersichtProvider).whenData((liste) => liste.mit(id)),
);

/// Was der Bereich zeigt: die Liste, eine Abrechnung oder, ohne Wahl, was passt.
sealed class Nebenkostenwahl {
  const Nebenkostenwahl();
}

final class OhneWahl extends Nebenkostenwahl {
  const OhneWahl();
}

final class ListeGewaehlt extends Nebenkostenwahl {
  const ListeGewaehlt();
}

final class EineGewaehlt extends Nebenkostenwahl {
  const EineGewaehlt(this.id);

  final int id;
}

/// Die Wahl gilt, bis die App schließt; gespeichert wird sie nicht.
class NebenkostenwahlNotifier extends Notifier<Nebenkostenwahl> {
  @override
  Nebenkostenwahl build() {
    ref.watch(datenbankProvider); // Eine andere Datenbank vergisst sie.
    return const OhneWahl();
  }

  void waehle(int id) => state = EineGewaehlt(id);

  void zeigeListe() => state = const ListeGewaehlt();
}

final nebenkostenwahlProvider =
    NotifierProvider<NebenkostenwahlNotifier, Nebenkostenwahl>(NebenkostenwahlNotifier.new);

/// Welche Abrechnung aus [liste] zu sehen ist; `null`: die Liste. [alleWohnungen]
/// sagt, dass es mehrere Wohnungen gibt und keine davon ausgewählt ist.
///
/// Eine einzige Abrechnung ist immer zu sehen, auch statt der Liste. Eine
/// gewählte gilt, solange sie in [liste] steht; sonst die zuletzt beendete, und
/// bei mehreren Wohnungen die Liste.
int? gezeigteAbrechnung(
  Abrechnungsliste liste,
  Nebenkostenwahl wahl, {
  required bool alleWohnungen,
}) {
  final nummern = [for (final s in liste.staende) s.id];
  if (nummern.length < 2) return nummern.firstOrNull;
  switch (wahl) {
    case ListeGewaehlt():
      return null;
    case EineGewaehlt(:final id) when nummern.contains(id):
      return id;
    case OhneWahl() || EineGewaehlt():
      if (alleWohnungen && {for (final s in liste.staende) s.wohnungId}.length > 1) return null;
  }
  final lesbar = liste.zaehlende.toList()..sort(_naechsteZuerst);
  if (lesbar.isNotEmpty) return lesbar.first.id;
  // Zählt nur noch eine nicht lesbare, soll sie zu sehen sein.
  return (liste.nichtLesbare.where((a) => a.ersetztDurchId == null).lastOrNull ??
          liste.nichtLesbare.lastOrNull)
      ?.id;
}

const _artfolge = [
  Abrechnungsart.beides,
  Abrechnungsart.betriebskosten,
  Abrechnungsart.heizkosten,
  Abrechnungsart.hausgeld,
  Abrechnungsart.hauskosten,
];

/// Bei gleichem Ende geht die umfassendere Abrechnung vor, in der Liste wie bei der
/// Abrechnung, die ohne Wahl zu sehen ist: Die kleinere Zahl steht zuerst.
int artrang(Nebenkostenuebersicht a) => _artfolge.indexOf(a.ergebnis.eckdaten.wirksameArt);

int _naechsteZuerst(Nebenkostenuebersicht a, Nebenkostenuebersicht b) {
  final vergleich = switch ((a.ergebnis.eckdaten.bis, b.ergebnis.eckdaten.bis)) {
    (null, null) => 0,
    (null, _) => 1,
    (_, null) => -1,
    (final endeA?, final endeB?) => endeB.compareTo(endeA),
  };
  if (vergleich != 0) return vergleich;
  final art = artrang(a).compareTo(artrang(b));
  return art != 0 ? art : b.id.compareTo(a.id);
}

/// Die Summe, die vor dem Abschluss zu zeigen ist, über den ganzen Haushalt;
/// `null` ohne jede Abrechnung.
final laufendeNebenkostenProvider = Provider<AsyncValue<Nebenkostensumme?>>((ref) {
  final alle = ref.watch(nebenkostenuebersichtProvider);
  final offen = nochNicht<Nebenkostensumme?>([alle]);
  if (offen != null) return offen;
  final planjahr = ref.watch(planjahrProvider);
  if (planjahr == null) return const AsyncLoading();
  return AsyncData(laufendeSumme(alle.requireValue.staende, planjahr: planjahr));
});

/// Die Summe eines Jahres über den ganzen Haushalt; `null` steht für die
/// Abrechnungen ohne Ende des Zeitraums.
final nebenkostensummeProvider = Provider.family<AsyncValue<Nebenkostensumme>, int?>(
  (ref, jahr) => ref
      .watch(nebenkostenuebersichtProvider)
      .whenData((liste) => nebenkostensumme(liste.staende, jahr)),
);

/// Zeiträume, für die noch keine Abrechnung angelegt ist, je Wohnung und Art.
final erwarteteAbrechnungenProvider = Provider<AsyncValue<List<ErwarteteAbrechnung>>>((ref) {
  final alle = ref.watch(nebenkostenuebersichtProvider);
  final wohnungen = ref.watch(wohnungenProvider);
  final offen = nochNicht<List<ErwarteteAbrechnung>>([alle, wohnungen]);
  if (offen != null) return offen;
  return AsyncData(erwarteteAbrechnungen(
    alle: alle.requireValue.staende,
    wohnungen: wohnungsangabenAus(wohnungen.requireValue),
    stichtag: ref.watch(stichtagProvider),
  ));
});

/// Die zählenden Abrechnungen einer Wohnung, so wie die Rückfrage beim Ändern
/// ihrer Angaben sie braucht. Kostenarten ohne Eckdaten fehlen: An ihnen gibt es
/// nichts, was sich mit der Wohnung ändern könnte.
final abrechnungsangabenProvider =
    Provider.family<AsyncValue<List<Abrechnungsangaben>>, int>(
  (ref, wohnungId) => ref.watch(nebenkostenuebersichtProvider).whenData((liste) => [
        for (final a in liste.zaehlende)
          if (a.zeile case final zeile? when zeile.objektId == wohnungId)
            abrechnungsangabenAus(
              zeile,
              offene35a: zeile.paragraf35aFestgehaltenAm == null &&
                  _betraege35a(a.ergebnis).isNotEmpty,
            ),
      ]),
);

/// Weicht der festgehaltene Betrag einer Art von der Abrechnung ab: die Summe
/// ihrer Belege und der Betrag, der sich heute aus der Abrechnung ergibt.
typedef Paragraf35aAbweichung = ({Paragraf35a art, double beleg, double abrechnung});

/// Die Beträge nach § 35a einer Abrechnung und was davon als Steuerbelege
/// festgehalten ist.
class Paragraf35aStand {
  const Paragraf35aStand({
    required this.abrechnungId,
    required this.abrechnungNr,
    required this.name,
    required this.wohnung,
    required this.art,
    required this.lage,
    required this.betraege,
    required this.stichtag,
    required this.festgehaltenAm,
    required this.belege,
    required this.vorbelegtMitQuote,
    required this.fruehereFestgehalten,
  });

  /// Nummer der Eckdaten, zum Schreiben und Springen.
  final int abrechnungId;

  /// Nummer, unter der die Belege stehen.
  final int abrechnungNr;
  final String name;

  /// Name der Wohnung; nur ab zwei Wohnungen.
  final String? wohnung;
  final Abrechnungsart art;
  final Paragraf35aLage lage;

  /// Was sich heute aus der Abrechnung ergibt, nur Arten mit einem Betrag.
  final List<Paragraf35aBetrag> betraege;

  /// Der Tag, dessen Jahr das Steuerjahr der Beträge ist, solange nichts
  /// festgehalten ist: beim Hausgeld der Beschluss, sonst der Zugang.
  final DateTime? stichtag;
  final DateTime? festgehaltenAm;

  /// Die festgehaltenen Belege der Abrechnung; auch nach dem Festhalten leer,
  /// wenn sie gelöscht wurden.
  final List<SteuerbelegZeile> belege;

  /// Ob ein Betrag nur mit dem Anteil am Eigentum vorbelegt ist.
  final bool vorbelegtMitQuote;

  /// Steuerjahr und Zahl der Belege einer früheren Fassung, die festgehalten
  /// ist; ohne Jahr, wenn es ihre Belege nicht mehr gibt.
  final ({int? steuerjahr, int belege})? fruehereFestgehalten;

  bool get festgehalten => festgehaltenAm != null;

  /// Die Beträge zählen von selbst in der Steuer.
  bool get automatisch => lage == Paragraf35aLage.offen && betraege.isNotEmpty;

  /// Es gibt Beträge, aber sie zählen in keinem Steuerjahr: Der Tag fehlt, und
  /// festgehalten ist nichts.
  bool get ohneJahr => lage == Paragraf35aLage.ohneStichtag && betraege.isNotEmpty;

  List<SteuerbelegZeile> _belegeVon(Paragraf35a art) {
    final kategorie = belegtexte35a(art).kategorie;
    return [
      for (final b in belege)
        if (b.steuerkategorie == kategorie) b,
    ];
  }

  /// Arten, zu denen es noch festgehaltene Belege gibt, deren Summe aber nicht
  /// auf den Cent der Abrechnung entspricht – auch wenn dort nichts mehr steht.
  List<Paragraf35aAbweichung> get abweichungen => [
        if (festgehalten)
          for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
            if (_belegeVon(art) case final vorhanden when vorhanden.isNotEmpty)
              if ((
                art: art,
                beleg: vorhanden.fold<double>(0, (summe, b) => summe + b.betrag),
                abrechnung: betraege
                    .where((b) => b.art == art)
                    .fold<double>(0, (summe, b) => summe + b.betrag),
              )
                  case final a when !gleicherCent(a.beleg, a.abrechnung))
                a,
      ];

  /// Nach dem Festhalten: Beträge der Abrechnung, zu denen es keinen Beleg
  /// (mehr) gibt. Sie zählen in keinem Steuerjahr.
  List<Paragraf35aBetrag> get ohneBeleg => [
        if (festgehalten)
          for (final b in betraege)
            if (_belegeVon(b.art).isEmpty) b,
      ];
}

/// Alle Abrechnungen, sobald jede Quelle frisch gelesen ist: Nach den Beträgen
/// nach § 35a wird geschrieben.
AsyncValue<Abrechnungsliste> _frischeAbrechnungen(Ref ref) {
  final alle = ref.watch(_alleAbrechnungenProvider);
  return nochNichtFrisch<Abrechnungsliste>([
        ref.watch(einstellungenProvider),
        for (final strom in nebenkostenstroeme) ref.watch(strom),
        ref.watch(parameterzeilenProvider),
        alle,
      ]) ??
      alle;
}

/// Der Stand einer Abrechnung nach § 35a. Lädt auch, solange etwas neu geladen
/// wird. Gibt es sie nicht oder lässt sie sich nicht lesen, ist es ein Fehler.
final paragraf35aStandProvider =
    Provider.family<AsyncValue<Paragraf35aStand>, int>((ref, id) {
  final alle = _frischeAbrechnungen(ref);
  final offen = nochNicht<Paragraf35aStand>([alle]);
  if (offen != null) return offen;
  final liste = alle.requireValue;
  final fehler = liste.nichtLesbare.where((a) => a.id == id).firstOrNull?.fehler;
  return liste.mit(id)?.paragraf35a ??
      AsyncError(fehler ?? const AbrechnungFehlt(), StackTrace.current);
});

/// Der Stand jeder Abrechnung nach § 35a; ein Fehler, sobald eine nicht lesbar
/// ist. Lädt auch, solange etwas neu geladen wird.
final paragraf35aStaendeProvider = Provider<AsyncValue<List<Paragraf35aStand>>>((ref) {
  final alle = _frischeAbrechnungen(ref);
  final offen = nochNicht<List<Paragraf35aStand>>([alle]);
  if (offen != null) return offen;
  final liste = alle.requireValue;
  if (liste.nichtLesbare.firstOrNull case final erste?) {
    return AsyncError(erste.fehler, StackTrace.current);
  }
  final staende = [for (final a in liste.lesbare) a.paragraf35a];
  return nochNicht<List<Paragraf35aStand>>(staende) ??
      AsyncData([for (final s in staende) s.requireValue]);
});
