import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../data/posten_repository.dart';
import '../../domain/haushaltsbuch/datenjahre.dart';
import '../../domain/jahresabschluss/abschlusswerte.dart';
import '../../domain/jahresabschluss/archivquelle.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/jahresabschluss/kategorienjahre.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../../domain/konten/kontensumme.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../../domain/versicherungen/versicherungscheck.dart';
import '../budget/budget_anbieter.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../jahresplan/prognose_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../steuer/steuer_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';

// Die Checkliste steht in einer eigenen Datei; wer diese hier importiert,
// bekommt sie weiter mit.
export 'checkliste_anbieter.dart';

final jahresabschlussRepositoryProvider = Provider<JahresabschlussRepository>(
  (ref) => JahresabschlussRepository(ref.watch(datenbankProvider)),
);

/// Die archivierten Jahre der Mehrjahresübersicht, ältestes zuerst.
final archivjahreProvider = StreamProvider<List<JahrZeile>>(
  (ref) => ref.watch(jahresabschlussRepositoryProvider).beobachteJahre(),
);

/// Plan und Ist des Planjahres mit Vermögen und den weiteren Jahreswerten.
final jahresabschlussProvider = Provider<AsyncValue<Jahresabschluss>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final vermoegen = ref.watch(vermoegensuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final nebenkosten = ref.watch(nebenkostenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);

  for (final quelle in <AsyncValue<Object?>>[
    plan,
    vermoegen,
    kredite,
    sparziele,
    nebenkosten,
    vertraege,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  final v = vermoegen.requireValue;
  final nk = nebenkosten.requireValue;
  // Die Steuerschätzung des Planjahres – ohne Lohn und Renten sagt sie nichts aus.
  final planjahr = ref.watch(planjahrProvider);
  final steuer =
      planjahr == null ? null : ref.watch(steueruebersichtFuerProvider(planjahr)).value;
  return AsyncData(berechneJahresabschluss(
    plan: plan.requireValue,
    gesamtvermoegen: v.gesamt,
    liquide: v.liquide,
    schulden: v.verbindlichkeiten,
    zinskosten: kredite.requireValue.fold(0, (summe, k) => summe + k.stand.zinsenImPlanjahr),
    tilgung: kredite.requireValue.fold(0, (summe, k) => summe + k.stand.tilgungImPlanjahr),
    // Was die Versicherungen im Planjahr kosten, Monat für Monat: Eine, die
    // im Jahr beginnt oder endet, zählt nur mit ihren Monaten darin.
    versicherungsbeitraege: versicherungsbeitraegeImJahr([
      for (final v in vertraege.requireValue)
        (kategorie: v.vertrag.kategorie, imJahr: v.lauf.sollImPlanjahr),
    ]),
    steuerErgebnis: steuer != null && steuer.hatEinkuenfte ? steuer.schaetzung.erstattung : null,
    nebenkostenErgebnis: nk.positionen.isEmpty ? null : nk.ergebnis.ergebnis,
    sparzieleAngespart:
        sparziele.requireValue.ziele.fold(0, (summe, z) => summe + z.ziel.bereitsGespart),
  ));
});

Jahreswerte jahreswerteAus(JahrZeile z) => Jahreswerte(
      jahr: z.jahr,
      einnahmen: z.einnahmen,
      ausgaben: z.ausgaben,
      gesamtvermoegen: z.gesamtvermoegen,
      schulden: z.schulden,
      steuerErgebnis: z.steuerErgebnis,
      nebenkostenErgebnis: z.nebenkostenErgebnis,
      zinskosten: z.zinskosten,
      notiz: z.notiz,
      steuerVorlaeufig: z.steuerVorlaeufig ?? false,
      nebenkostenVorlaeufig: z.nebenkostenVorlaeufig ?? false,
    );

/// Alles, was der Dialog „Jahr abschließen“ zeigt und festhält.
class Abschlussvorlage {
  const Abschlussvorlage({
    required this.abschluss,
    required this.plan,
    required this.monate,
    required this.vorgabe,
    required this.jahresende,
    required this.dezemberstand,
    required this.vorhandeneZeile,
    required this.nebenkosten,
    required this.warnungen,
    required this.stichtag,
    required this.laedtNeu,
    required this.kontostandVorbelegung,
    required this.anfangssaldoAbweichung,
  });

  /// Plan und Ist des Planjahrs, live gerechnet.
  final Jahresabschluss abschluss;
  final Jahresplan plan;

  /// Je Monat, Januar zuerst, was er an Ist-Daten hat.
  final List<Monatsdaten> monate;

  /// Die Quelle, die der Dialog vorschlägt.
  final Archivquelle vorgabe;
  final Jahresendwerte jahresende;

  /// Der Stand zum 31.12. des Planjahrs; `null`, wenn es keinen gibt.
  final VermoegensstandZeile? dezemberstand;

  /// Die Zeile des Planjahrs in der Mehrjahresübersicht, falls es sie schon gibt.
  final JahrZeile? vorhandeneZeile;
  final NebenkostenVorbelegung nebenkosten;
  final List<Abschlusswarnung> warnungen;
  final DateTime stichtag;

  /// Eine Quelle lädt neu (Riverpod 3 lässt ihr dabei den alten Wert): Der
  /// Hauptknopf ist so lange gesperrt.
  final bool laedtNeu;

  /// Womit der Kontostand laut Auszug vorbelegt ist und woher der Wert kommt:
  /// die Summe der Konten zum 31.12. ganz laut Bank, sonst der Stand im
  /// Vermögen, dann mit einem Angebot aus den Konten oder den Konten, denen
  /// der Anfangsstand fehlt.
  final Kontostandvorbelegung kontostandVorbelegung;

  /// Weicht der Anfangssaldo des Plans von der Summe der Konten am 31.12. des
  /// Vorjahres ab, die Summe und die Abweichung; sonst `null` – auch, solange
  /// die Summe nicht feststeht oder kein Konto zählt.
  final AnfangssaldoWeichtAb? anfangssaldoAbweichung;
}

/// Was im Dialog „Jahr abschließen“ eingetragen oder gewählt ist.
class Abschlusseingabe {
  const Abschlusseingabe({
    required this.quelle,
    required this.einnahmen,
    required this.ausgaben,
    this.kontostandIst,
    this.steuer,
    required this.steuerStand,
    this.nebenkosten,
    required this.nebenkostenStand,
    this.notiz = '',
  });

  final Archivquelle quelle;
  final double einnahmen;
  final double ausgaben;

  /// Kontostand am 31.12. laut Auszug; `null`, wenn leer.
  final double? kontostandIst;
  final double? steuer;
  final Ergebnisstand steuerStand;
  final double? nebenkosten;
  final Ergebnisstand nebenkostenStand;
  final String notiz;
}

/// Die Vorlage des Abschlussdialogs für das Planjahr. Sie wartet, bis jede
/// Quelle einen Wert hat – auch die Steuer, die der Jahresabschluss sonst ohne
/// sie rechnet: Öffnet der Dialog vorher, fehlte sonst still ein Wert.
/// Scheitert die Steuer, bleibt ihr Wert leer; scheitert eine andere Quelle,
/// die ganze Vorlage. Das gilt auch für Konten, Abgleiche, Buchungen und
/// Zahlungen, aus denen die Summe der Konten kommt: Ein Fehler darin ist nie
/// „keine Konten“.
final abschlussvorlageProvider = Provider<AsyncValue<Abschlussvorlage>>((ref) {
  final stichtag = ref.watch(stichtagProvider);
  final planjahr = ref.watch(planjahrProvider);
  if (planjahr == null) return const AsyncLoading();
  final abschluss = ref.watch(jahresabschlussProvider);
  final plan = ref.watch(jahresplanProvider);
  final staende = ref.watch(vermoegensstaendeProvider);
  final heute = ref.watch(aktuelleStandwerteProvider);
  final schulden =
      ref.watch(restschuldZumTagProvider(schuldentag(jahresende(planjahr), stichtag)));
  final nebenkosten = ref.watch(nebenkostenProvider);
  final archiv = ref.watch(archivjahreProvider);
  final positionen = ref.watch(vermoegenspositionenProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final steuer = ref.watch(steueruebersichtFuerProvider(planjahr));
  final konten = ref.watch(kontenProvider);
  final abgleiche = ref.watch(kontoabgleicheProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final vorbelegung = ref.watch(kontostandVorbelegungFuerProvider(planjahr));
  final vorjahresende = ref.watch(kontensummeAmProvider(jahresende(planjahr - 1)));

  final pflicht = <AsyncValue<Object?>>[
    abschluss, plan, staende, heute, schulden, nebenkosten, archiv, positionen, sparziele,
    kredite, konten, abgleiche, buchungen, zahlungen, vorbelegung, vorjahresende,
  ];
  for (final quelle in pflicht) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (!steuer.hasValue && !steuer.hasError) return const AsyncLoading();

  final a = abschluss.requireValue;
  final p = plan.requireValue;
  final ende = jahresende(planjahr);
  final dezember = staende.requireValue.where((s) => s.monat == ende).firstOrNull;
  final jahresendwerteJetzt = jahresendwerte(
    jahr: planjahr,
    stichtag: stichtag,
    dezember: dezember == null
        ? null
        : (
            vermoegen: dezember.vermoegen,
            schulden: dezember.schulden,
            liquide: dezember.liquide,
            kontostand: dezember.kontostand,
            sparziele: dezember.sparziele,
            automatischAm: dezember.automatischAm,
          ),
    heute: heute.requireValue,
    schuldenZumJahresende: schulden.requireValue,
  );
  final zeile = archiv.requireValue.where((z) => z.jahr == planjahr).firstOrNull;
  final nk = nebenkosten.requireValue;
  final monate = monatsdatenAus(p);
  final etwasFestzuhalten = positionen.requireValue.isNotEmpty ||
      sparziele.requireValue.ziele.isNotEmpty ||
      kredite.requireValue.isNotEmpty;

  // Die Ströme selbst: Lädt einer neu, rechnen die Anbieter darüber noch mit
  // seinem alten Wert weiter.
  final neuLaden = <AsyncValue<Object?>>[
    ref.watch(einstellungenProvider),
    staende,
    archiv,
    positionen,
    buchungen,
    zahlungen,
    ref.watch(abrechnungenProvider),
    steuer,
    ref.watch(betragsstaendeProvider(Postenart.einnahme)),
    ref.watch(betragsstaendeProvider(Postenart.ausgabe)),
    ref.watch(beitragsaenderungenProvider),
    // Zielkonten wirken im Plan nur, solange ihr Konto zählt.
    konten,
    // Aus ihnen kommt mit den Konten der Stand laut Bank zum 31.12.
    abgleiche,
  ];
  final vergleich = anfangssaldoVergleich(
    anfangssaldo: p.anfangssaldo,
    summe: vorjahresende.requireValue,
    stichtag: stichtag,
  );

  return AsyncData(Abschlussvorlage(
    abschluss: a,
    plan: p,
    monate: monate,
    vorgabe: vorgabequelle(a.istMonate),
    jahresende: jahresendwerteJetzt,
    dezemberstand: dezember,
    vorhandeneZeile: zeile,
    nebenkosten: nebenkostenVorbelegung(
      jahr: planjahr,
      von: nk.eckdaten?.von,
      bis: nk.eckdaten?.bis,
      hatPositionen: nk.positionen.isNotEmpty,
      ergebnis: nk.positionen.isEmpty ? null : nk.ergebnis.ergebnis,
    ),
    warnungen: abschlusswarnungen(
      jahr: planjahr,
      stichtag: stichtag,
      herkunft: jahresendwerteJetzt.herkunft,
      etwasFestzuhalten: etwasFestzuhalten,
      zeileVorhanden: zeile != null,
      monate: monate,
    ),
    stichtag: stichtag,
    laedtNeu: ref.watch(kreditdatenLadenProvider) || neuLaden.any((q) => q.isLoading),
    kontostandVorbelegung: vorbelegung.requireValue,
    anfangssaldoAbweichung: vergleich is AnfangssaldoWeichtAb ? vergleich : null,
  ));
});

/// Die Vorbelegung des Kontostands laut Auszug zum 31.12. von [jahr]
/// (`kontostandVorbelegung`): aus der Summe der Konten an diesem Tag und dem
/// Kontostand des Stands zum 31.12. im Vermögen, wenn es ihn gibt. Für den
/// Abschluss des Planjahrs und für „Aus dem Ist neu berechnen“ eines
/// archivierten Jahres.
///
/// Lädt, solange eine Quelle noch keinen Wert hatte, und reicht den ersten
/// Fehler weiter. Lädt eine Quelle mit altem Wert neu, rechnet er mit dem
/// alten weiter – wer daraus schreibt, wartet selbst auf Konten, Abgleiche,
/// Buchungen, Zahlungen und Stände.
final kontostandVorbelegungFuerProvider =
    Provider.family<AsyncValue<Kontostandvorbelegung>, int>((ref, jahr) {
  final stichtag = ref.watch(stichtagProvider);
  final ende = jahresende(jahr);
  final summe = ref.watch(kontensummeAmProvider(ende));
  final staende = ref.watch(vermoegensstaendeProvider);
  final offen = nochNicht<Kontostandvorbelegung>([summe, staende]);
  if (offen != null) return offen;

  final dezember = staende.requireValue.where((s) => s.monat == ende).firstOrNull;
  return AsyncData(kontostandVorbelegung(
    jahr: jahr,
    stichtag: stichtag,
    k: summe.requireValue,
    dezemberKontostand: dezember?.kontostand,
  ));
});

/// Die Zeile, die der Abschluss in die Mehrjahresübersicht schreibt – jede
/// Spalte ausdrücklich, damit von einer früheren Zeile nichts übrig bleibt.
/// Den Anfangssaldo des Jahres setzt das Repository.
///
/// Der Kontostand laut Auszug gilt als Summe der Konten, wenn er auf den Cent
/// der Vorbelegung aus den Konten (ganz laut Bank) oder dem Angebot aus den
/// Konten entspricht (`kontensummenart`, dieselbe Regel wie der Hilfetext im
/// Dialog); sonst ist er ein Wert aus dem Vermögen oder von Hand, und die
/// Quelle bleibt leer.
JahreCompanion abschlusszeile(Abschlussvorlage v, Abschlusseingabe e) {
  final a = v.abschluss;
  final quelle = werteNachQuelle(e.quelle, v.plan);
  final steuer = ergebniswerte(e.steuerStand, e.steuer);
  final nebenkosten = ergebniswerte(e.nebenkostenStand, e.nebenkosten);
  bool weicht(double feld, double wert) => (feld - wert).abs() >= 0.005;
  final summeDerKonten =
      kontensummenart(e.kontostandIst, v.kontostandVorbelegung) != Kontensummenart.keine;
  return JahreCompanion(
    jahr: Value(a.jahr),
    einnahmen: Value(e.einnahmen),
    ausgaben: Value(e.ausgaben),
    gesamtvermoegen: Value(v.jahresende.vermoegen),
    schulden: Value(v.jahresende.schulden),
    steuerErgebnis: Value(steuer.ergebnis),
    nebenkostenErgebnis: Value(nebenkosten.ergebnis),
    zinskosten: Value(a.zinskosten),
    notiz: Value(e.notiz),
    planEinnahmen: Value(a.zeile(PlanIstArt.einnahmen).plan),
    planAusgaben: Value(a.zeile(PlanIstArt.ausgaben).plan),
    planAbrechnungen: Value(a.zeile(PlanIstArt.abrechnungen).plan),
    istEinnahmen: Value(a.zeile(PlanIstArt.einnahmen).ist),
    istAusgaben: Value(a.zeile(PlanIstArt.ausgaben).ist),
    istMonate: Value(a.istMonate),
    quelle: Value(e.quelle.schluessel),
    istMaske: Value(quelle.istMaske),
    werteVonHand:
        Value(weicht(e.einnahmen, quelle.einnahmen) || weicht(e.ausgaben, quelle.ausgaben)),
    tilgung: Value(a.tilgung),
    versicherungsbeitraege: Value(a.versicherungsbeitraege),
    liquide: Value(v.jahresende.liquide),
    sparzieleAngespart: Value(v.jahresende.sparziele),
    anfangssaldo: const Value(null),
    kontostandPlan: Value(v.plan.kontostandJahresende),
    kontostandIst: Value(e.kontostandIst),
    standZum: Value(v.jahresende.standZum),
    abgeschlossenAm: Value(nurDatum(v.stichtag)),
    steuerSchaetzung: Value(steuer.schaetzung),
    steuerVorlaeufig: Value(steuer.vorlaeufig),
    nebenkostenSchaetzung: Value(nebenkosten.schaetzung),
    nebenkostenVorlaeufig: Value(nebenkosten.vorlaeufig),
    // Ein wiederholter Abschluss ersetzt die ganze Zeile; so bleibt kein
    // alter Wert stehen – auch keine alte Quelle.
    kontostandQuelle: Value(summeDerKonten ? kontostandQuelleKonten : null),
  );
}

/// Das Ist des Jahres aus Buchungen und Zahlungen.
final istjahrProvider = Provider.family<AsyncValue<Istjahr>, int>((ref, jahr) {
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  for (final quelle in <AsyncValue<Object?>>[buchungen, zahlungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData(istjahr(
    jahr,
    buchungen: [for (final b in buchungen.requireValue) ?istbuchung(b)],
    zahlungen: [for (final z in zahlungen.requireValue) (datum: z.datum, betrag: z.betrag)],
  ));
});

/// Der letzte Abschluss, wie er sich zurücknehmen lässt.
typedef Ruecknahme = ({
  Abschlussvorher vorher,

  /// Der Anfangssaldo, der jetzt eingetragen ist – der des neuen Jahres.
  double? anfangssaldoJetzt,

  /// Nach der Rücknahme hält die App den Stand zum 31.12. von selbst fest.
  bool standFolgt,
});

/// Der letzte Abschluss, wenn er sich zurücknehmen lässt; `null`, wenn nicht
/// – und solange eine Quelle lädt, neu lädt oder nicht zu lesen ist: Nach dem
/// Neuöffnen der Datenbank trügen die Ströme sonst noch die alten Werte. Ob die
/// Rücknahme wirklich geht, prüft das Repository erst beim Schreiben.
final ruecknahmeProvider = Provider<Ruecknahme?>((ref) {
  final einstellungen = ref.watch(einstellungenProvider);
  final archiv = ref.watch(archivjahreProvider);
  final staende = ref.watch(vermoegensstaendeProvider);
  final positionen = ref.watch(vermoegenspositionenProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final stichtag = ref.watch(stichtagProvider);
  final planjahr = ref.watch(planjahrProvider);
  if (ref.watch(kreditdatenLadenProvider)) return null;
  for (final quelle in <AsyncValue<Object?>>[
    einstellungen, archiv, staende, positionen, sparziele, kredite,
  ]) {
    if (quelle.isLoading || quelle.hasError || !quelle.hasValue) return null;
  }

  final werte = einstellungen.requireValue;
  final vorher = Abschlussvorher.ausJson(werte[Einstellung.abschlussVorher.schluessel] ?? '');
  if (vorher == null) return null;
  final jahr = vorher.jahr;
  final moeglich = ruecknehmbar(
    jahr: jahr,
    abgeschlossenAm: vorher.abgeschlossenAm,
    planjahr: planjahr,
    archivjahre: {for (final z in archiv.requireValue) z.jahr: z.abgeschlossenAm},
  );
  if (!moeglich) return null;

  final ende = jahresende(jahr);
  final etwasFestzuhalten = positionen.requireValue.isNotEmpty ||
      sparziele.requireValue.ziele.isNotEmpty ||
      kredite.requireValue.isNotEmpty;
  return (
    vorher: vorher,
    anfangssaldoJetzt: double.tryParse(werte[Einstellung.anfangssaldo.schluessel] ?? ''),
    // Wie der Wächter zum Jahresende: Danach ist das Jahr wieder offen.
    standFolgt: vorher.zeileBisher == null &&
        stichtag.year == jahr + 1 &&
        gemerktesJahrAus(werte[Einstellung.jahresendstandJahr.schluessel]) != jahr &&
        staende.requireValue.every((s) => s.monat != ende) &&
        etwasFestzuhalten,
  );
});

/// Das Jahr, dessen Abschluss sich zurücknehmen lässt; `null`, wenn keines
/// es zulässt oder etwas noch lädt.
final zuruecknehmbaresJahrProvider =
    Provider<int?>((ref) => ref.watch(ruecknahmeProvider)?.vorher.jahr);

/// Archivierte Jahre und das laufende Planjahr mit ihren Kennzahlen.
final mehrjahresuebersichtProvider = Provider<AsyncValue<Mehrjahresuebersicht>>((ref) {
  final archiv = ref.watch(archivjahreProvider);
  final abschluss = ref.watch(jahresabschlussProvider);
  final einstellungen = ref.watch(einstellungenProvider);

  for (final quelle in <AsyncValue<Object?>>[archiv, abschluss, einstellungen]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

  const inflation = Einstellung.inflationProzent;
  final prozent = double.tryParse(einstellungen.requireValue[inflation.schluessel] ?? '') ??
      double.parse(inflation.vorgabe!);
  return AsyncData(berechneMehrjahresuebersicht(
    archiv: [for (final z in archiv.requireValue) jahreswerteAus(z)],
    laufend: abschluss.requireValue.jahreswerte,
    inflation: prozent / 100,
  ));
});

/// Ausgaben je Kategorie und Jahr; lädt unabhängig von der Mehrjahresübersicht.
///
/// Buchungen zählen nach ihrer Wirkung, Zahlungen unter der Kategorie, die
/// auch das Budget nimmt – ohne eine stehen sie in der Sammelzeile. Die Tage
/// der Buchungen bildet der Anbieter selbst, weil das Ist des Budgets
/// Zahlungen ohne Kategorie weglässt, die Tabelle sie aber braucht.
final kategorienjahreProvider = Provider<AsyncValue<Kategorienjahre>>((ref) {
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final liste = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final archiv = ref.watch(archivjahreProvider);
  final einstellungen = ref.watch(einstellungenProvider);
  final planjahr = ref.watch(planjahrProvider);

  final quellen = <AsyncValue<Object?>>[
    buchungen, zahlungen, vertraege, liste, archiv, einstellungen,
  ];
  for (final quelle in quellen) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
  }
  if (quellen.any((q) => !q.hasValue) || planjahr == null) return const AsyncLoading();

  final kategorien = vertragskategorien(vertraege.requireValue);
  final ausgaben = <Kategorieausgabe>[
    for (final b in buchungen.requireValue)
      if (buchungswirkung(b.typ).zaehltInAusgaben)
        (
          datum: b.datum,
          kategorie: b.kategorie,
          betrag: b.betrag * buchungswirkung(b.typ).ausgabenfaktor,
        ),
    for (final z in zahlungen.requireValue)
      (datum: z.datum, kategorie: zahlungskategorie(z, kategorien), betrag: z.betrag),
  ];
  final buchungstage = [
    for (final b in buchungen.requireValue)
      if (buchungswirkung(b.typ).zaehltInAusgaben) b.datum,
  ];
  final erstes = erstesDatenjahr(
    [for (final b in buchungen.requireValue) b.datum],
    [for (final z in zahlungen.requireValue) z.datum],
  );
  return AsyncData(berechneKategorienjahre(
    ausgaben: ausgaben,
    buchungstage: buchungstage,
    kategorienliste: liste.requireValue,
    erstesJahr: erstes,
    planjahr: planjahr,
    planjahrArchiviert: archiv.requireValue.any((z) => z.jahr == planjahr),
  ));
});
