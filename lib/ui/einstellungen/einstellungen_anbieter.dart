import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/einstellungen_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/seed/parameter_seed.dart';
import '../../data/seed/parameterlieferungen.dart';
import '../../domain/parameter/parameterlieferung.dart';
import '../../domain/parameter/parametersatz.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/kontoimport_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';

final einstellungenRepositoryProvider = Provider<EinstellungenRepository>(
  (ref) => EinstellungenRepository(
    ref.watch(datenbankProvider),
    lieferungen: ref.watch(parameterlieferungenProvider),
  ),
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
    // Die Kategorie vor dem Umstellen zur Umbuchung zählt mit: Die Rücknahme
    // braucht sie noch. Das gilt auch für die Umbuchung, die sie trägt.
    final vorherTyp = b.vorherTyp;
    final vorherKategorie = b.vorherKategorie;
    if (vorherTyp != null && vorherKategorie != null && vorherKategorie.isNotEmpty) {
      final vorherWirkung = buchungswirkung(vorherTyp);
      if (vorherWirkung != Buchungswirkung.neutral &&
          EinstellungenRepository.buchungZaehltZu(
            liste,
            einnahme: vorherWirkung == Buchungswirkung.einnahme,
            kategorie: vorherKategorie,
            einnahmen: listeEinnahmen,
            ausgaben: listeAusgaben,
          )) {
        zaehle(eintraege, vorherKategorie);
      }
    }
    // Wie beim Umhängen: Eine Umbuchung trägt ihre Kategorie für keine Liste.
    final wirkung = buchungswirkung(b.typ);
    if (wirkung == Buchungswirkung.neutral) continue;
    // Auch Einnahmen unter einer Kategorie, die nur die Ausgaben führen.
    final zaehltZu = EinstellungenRepository.buchungZaehltZu(
      liste,
      einnahme: wirkung == Buchungswirkung.einnahme,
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
    // Wie beim Umbenennen: Ein Eingang unter einer Kategorie, die nur die
    // Ausgaben führen, zählt zu den Ausgaben.
    final zaehltZu = EinstellungenRepository.importzeileZaehltZu(
      liste,
      betrag: z.betrag,
      kategorie: z.kategorieManuell,
      einnahmen: listeEinnahmen,
      ausgaben: listeAusgaben,
    );
    if (zaehltZu) zaehle(importzeilen, z.kategorieManuell);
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

/// Die Parameterlieferungen, die die App kennt – Tests geben eigene vor.
final parameterlieferungenProvider = Provider<List<Parameterlieferung>>(
  (_) => parameterlieferungen,
);

/// Ob nach dem Start die Übersicht einer neuen Lieferung erscheinen darf –
/// Tests schalten sie ab.
final parameterlieferungBeimStartProvider = Provider<bool>((_) => true);

/// Ein Steuer- oder Sozialparameter mit dem Stand, der in einem Jahr gilt.
class ParameterStand {
  const ParameterStand({
    required this.gueltig,
    required this.staende,
    required this.einheit,
    required this.jahr,
    required this.herkunft,
    this.geliefert,
  });

  /// Der Stand für [jahr]. Gibt es noch keinen, der früheste spätere.
  final ParameterwertZeile gueltig;

  /// Alle Stände des Parameters, älteste zuerst.
  final List<ParameterwertZeile> staende;
  final Parametereinheit einheit;

  /// Das Jahr, für das [gueltig] gewählt ist.
  final int jahr;

  /// Woher der Wert von [gueltig] kommt.
  final Parameterherkunft herkunft;

  /// Der jüngste gelieferte Wert für [jahr], falls es einen gibt.
  final GelieferterWert? geliefert;

  String get wertText => parameterText(gueltig.wert, einheit);
}

/// Wert eines Parameters mit seiner Einheit: `12.348 €`, `0,38 €`, `14,6 %`.
String parameterText(double wert, Parametereinheit einheit) => switch (einheit) {
      Parametereinheit.euro => wert == wert.roundToDouble() ? euroGanz(wert) : euro(wert),
      Parametereinheit.prozent => '${parameterZahl(wert, einheit)}\u00A0%',
      Parametereinheit.zahl => zahlGenau(wert),
    };

/// Wert eines Parameters, wie er im Eingabefeld steht – Prozente als `14,6`.
String parameterZahl(double wert, Parametereinheit einheit) =>
    zahlGenau(einheit == Parametereinheit.prozent ? wert * 100 : wert);

/// Alle Parameter nach Bezeichnung mit ihrem Stand für [jahr].
final parameteruebersichtFuerProvider =
    Provider.family<AsyncValue<List<ParameterStand>>, int>((ref, jahr) {
  final zeilen = ref.watch(parameterzeilenProvider);
  final lieferungen = ref.watch(parameterlieferungenProvider);
  if (zeilen.hasError) return AsyncError(zeilen.error!, zeilen.stackTrace!);
  if (!zeilen.hasValue) return const AsyncLoading();

  final jeSchluessel = <String, List<ParameterwertZeile>>{};
  for (final z in zeilen.requireValue) {
    jeSchluessel.putIfAbsent(z.schluessel, () => []).add(z);
  }
  final gueltig = staendeFuerJahr(
    jahr,
    zeilen.requireValue,
    schluessel: (z) => z.schluessel,
    ab: (z) => z.gueltigAbJahr,
  );
  return AsyncData([
    for (final MapEntry(key: schluessel, value: staende) in jeSchluessel.entries)
      ParameterStand(
        gueltig: gueltig[schluessel]!,
        staende: staende..sort((a, b) => a.gueltigAbJahr.compareTo(b.gueltigAbJahr)),
        einheit: parameterkatalog[schluessel]?.einheit ?? Parametereinheit.zahl,
        jahr: jahr,
        herkunft: herkunft(
          schluessel: schluessel,
          jahr: gueltig[schluessel]!.gueltigAbJahr,
          wert: gueltig[schluessel]!.wert,
          lieferungen: lieferungen,
        ),
        geliefert: gelieferterWert(schluessel, jahr, lieferungen),
      ),
  ]);
});

/// Alle Parameter nach Bezeichnung mit ihrem Stand für das Planjahr. Ohne
/// lesbares Planjahr ein Fehler – sonst lüden sie ohne Ende.
final parameteruebersichtProvider = Provider<AsyncValue<List<ParameterStand>>>((ref) {
  final einstellungen = ref.watch(einstellungenProvider);
  final planjahr = ref.watch(planjahrProvider);
  final offen = nochNicht<List<ParameterStand>>([einstellungen]);
  if (offen != null) return offen;
  if (planjahr == null) {
    final wert = einstellungen.requireValue[Einstellung.planjahr.schluessel];
    return AsyncError(PlanjahrUnlesbar(wert), StackTrace.current);
  }
  return ref.watch(parameteruebersichtFuerProvider(planjahr));
});

/// Die Parameter, mit denen ein Jahr gerechnet wird.
class Parameterjahr {
  const Parameterjahr({
    required this.satz,
    required this.stand,
    required this.anzahl,
    required this.ohneStand,
    required this.vorlaeufig,
    this.zuletztBeschlossen = const {},
  });

  final Parametersatz satz;

  /// Das jüngste Jahr, ab dem einer der verwendeten Werte gilt.
  final int stand;

  /// Zahl der Parameter, die nicht vom Haushalt abhängen. Ein persönlicher
  /// Wert, der weiter gilt, hat absichtlich keinen Stand im neuen Jahr – er
  /// zählt deshalb hier und bei [ohneStand] nicht mit.
  final int anzahl;

  /// Wie viele davon keinen eigenen Stand für das gerechnete Jahr haben.
  final int ohneStand;

  /// Wie viele Stände des gerechneten Jahres noch vorläufig sind.
  final int vorlaeufig;

  /// Zu jedem Schlüssel, der mit einem vorläufigen Wert rechnet, der jüngste
  /// frühere Wert, der nicht vorläufig ist; ohne einen solchen fehlt der
  /// Schlüssel. Anders als [vorlaeufig] zählt hier auch ein vorläufiger Wert
  /// eines früheren Jahres, der weiter gilt.
  final Map<String, double> zuletztBeschlossen;
}

/// Die Parameter für ein beliebiges Jahr. Je Parameter gilt der jüngste
/// Stand, der nicht nach dem Jahr liegt; gibt es noch keinen, der früheste
/// spätere – so lässt sich auch ein Jahr vor dem ersten Stand rechnen.
final parameterjahrProvider = Provider.family<AsyncValue<Parameterjahr>, int>((ref, jahr) {
  final zeilen = ref.watch(parameterzeilenProvider);
  final lieferungen = ref.watch(parameterlieferungenProvider);
  if (zeilen.hasError) return AsyncError(zeilen.error!, zeilen.stackTrace!);
  if (!zeilen.hasValue) return const AsyncLoading();

  final gewaehlt = staendeFuerJahr(
    jahr,
    zeilen.requireValue,
    schluessel: (z) => z.schluessel,
    ab: (z) => z.gueltigAbJahr,
  );
  final sachlich = {
    for (final k in gewaehlt.keys)
      if (!persoenlicheParameter.contains(k)) k,
  };
  final imJahr = [
    for (final z in zeilen.requireValue)
      if (z.gueltigAbJahr == jahr) z,
  ];
  return AsyncData(Parameterjahr(
    satz: Parametersatz(jahr, {for (final e in gewaehlt.entries) e.key: e.value.wert}),
    stand: gewaehlt.values.fold(0, (stand, z) => z.gueltigAbJahr > stand ? z.gueltigAbJahr : stand),
    anzahl: sachlich.length,
    ohneStand: sachlich.difference({for (final z in imJahr) z.schluessel}).length,
    vorlaeufig: _vorlaeufig(imJahr, lieferungen),
    zuletztBeschlossen: _zuletztBeschlossen(gewaehlt.values, zeilen.requireValue, lieferungen),
  ));
});

bool _istVorlaeufig(ParameterwertZeile z, List<Parameterlieferung> lieferungen) =>
    herkunft(
      schluessel: z.schluessel,
      jahr: z.gueltigAbJahr,
      wert: z.wert,
      lieferungen: lieferungen,
    ) ==
    Parameterherkunft.vorlaeufig;

int _vorlaeufig(List<ParameterwertZeile> zeilen, List<Parameterlieferung> lieferungen) =>
    zeilen.where((z) => _istVorlaeufig(z, lieferungen)).length;

/// Je vorläufigem Stand aus [gewaehlt] der jüngste frühere aus [alle], der
/// nicht vorläufig ist.
Map<String, double> _zuletztBeschlossen(
  Iterable<ParameterwertZeile> gewaehlt,
  List<ParameterwertZeile> alle,
  List<Parameterlieferung> lieferungen,
) {
  final beschlossen = <String, double>{};
  for (final g in gewaehlt) {
    if (!_istVorlaeufig(g, lieferungen)) continue;
    ParameterwertZeile? juengster;
    for (final z in alle) {
      if (z.schluessel != g.schluessel || z.gueltigAbJahr >= g.gueltigAbJahr) continue;
      if (juengster != null && z.gueltigAbJahr < juengster.gueltigAbJahr) continue;
      if (!_istVorlaeufig(z, lieferungen)) juengster = z;
    }
    if (juengster != null) beschlossen[g.schluessel] = juengster.wert;
  }
  return beschlossen;
}

/// Die Zusatzzeile „Parameter Stand …“ in Steuer, Rente und Zuschüsse für
/// das gerechnete [jahr].
String parameterZusatz(int jahr, Parameterjahr p) => switch (p) {
      _ when p.ohneStand == 0 && p.vorlaeufig == 0 => 'Parameter Stand $jahr',
      _ when p.ohneStand == 0 => 'Parameter Stand $jahr, ${p.vorlaeufig} vorläufig',
      _ when p.ohneStand >= p.anzahl => 'Parameter Stand ${p.stand} – für $jahr prüfen',
      _ => '${p.ohneStand} Parameter ohne Stand $jahr – prüfen',
    };

/// Wie viele Parameterwerte ab [jahr] gelten (`anzahl`) und wie viele davon
/// vorläufig sind; `null`, solange die Werte laden, neu laden oder nicht zu
/// lesen sind – für Leser außerhalb der Einstellungen „kein Befund“.
final parameterjahresstandProvider =
    Provider.family<({int anzahl, int vorlaeufig})?, int>((ref, jahr) {
  final zeilen = ref.watch(parameterzeilenProvider);
  final lieferungen = ref.watch(parameterlieferungenProvider);
  // Ein Strom behält beim Neuladen den alten Wert – der gehörte womöglich zu
  // einer anderen Datenbank.
  if (zeilen.isLoading || zeilen.hasError || !zeilen.hasValue) return null;
  final imJahr = [
    for (final z in zeilen.requireValue)
      if (z.gueltigAbJahr == jahr) z,
  ];
  return (anzahl: imJahr.length, vorlaeufig: _vorlaeufig(imJahr, lieferungen));
});

/// Die Parameter von [jahr] im Vergleich mit dem Vorjahr. Lädt auch, solange
/// die Werte neu geladen werden.
final parameterjahresuebersichtProvider =
    Provider.family<AsyncValue<Parameterjahresuebersicht>, int>((ref, jahr) {
  final zeilen = ref.watch(parameterzeilenProvider);
  final lieferungen = ref.watch(parameterlieferungenProvider);
  if (zeilen.hasError) return AsyncError(zeilen.error!, zeilen.stackTrace!);
  if (zeilen.isLoading || !zeilen.hasValue) return const AsyncLoading();
  return AsyncData(berechneJahresuebersicht(
    jahr: jahr,
    bestand: [
      for (final z in zeilen.requireValue)
        (schluessel: z.schluessel, jahr: z.gueltigAbJahr, wert: z.wert, hinweis: z.hinweis),
    ],
    lieferungen: lieferungen,
  ));
});

/// Alle gespeicherten Stände aller Parameter.
final parameterzeilenProvider = StreamProvider<List<ParameterwertZeile>>(
  (ref) => ref.watch(einstellungenRepositoryProvider).beobachteParameter(),
);
