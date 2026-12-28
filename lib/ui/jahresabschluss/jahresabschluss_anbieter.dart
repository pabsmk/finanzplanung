import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/steuerarchiv.dart';
import '../../domain/haushaltsbuch/datenjahre.dart';
import '../../domain/jahresabschluss/abschlusswerte.dart';
import '../../domain/jahresabschluss/archivquelle.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/jahresabschluss/jahresblatt.dart' show jahreMitNebenkostenergebnis;
import '../../domain/jahresabschluss/kategorienjahre.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../../domain/konten/kontensumme.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart'
    show Nebenkostensumme, nebenkostensumme;
import '../../domain/steuer/erklaerung.dart'
    show Standquelle, jahresergebnis, personAusText, summeAufCent;
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/vermoegen/jahresendstand.dart';
import '../../domain/versicherungen/versicherungscheck.dart';
import '../budget/budget_anbieter.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../jahresplan/prognose_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../steuer/erklaerungen_anbieter.dart';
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
  final nebenkosten = ref.watch(laufendeNebenkostenProvider);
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
  final planjahr = ref.watch(planjahrProvider);
  final steuer = planjahr == null ? null : _steuerergebnis(ref, planjahr);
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
    steuerErgebnis: steuer,
    // Fehlen die Kosten der Abrechnung noch, sagt ihr Ergebnis nichts aus.
    nebenkostenErgebnis: nebenkosten.requireValue?.betrag,
    sparzieleAngespart:
        sparziele.requireValue.ziele.fold(0, (summe, z) => summe + z.ziel.bereitsGespart),
  ));
});

/// Das erwartete Ergebnis von [jahr]. Im Jahr, das sich nicht rechnen lässt, gibt
/// es keines – außer, alle Bescheide sind da.
double? _steuerergebnis(Ref ref, int jahr) {
  final erwartet = ref.watch(erwartetesSteuerergebnisProvider(jahr)).value;
  if (erwartet != null) return erwartet;
  final bescheide = ref.watch(archivsteuerProvider(jahr)).value?.bescheide;
  return bescheide != null && bescheide.vollstaendig ? bescheide.summe : null;
}

/// Ob für ein Jahr feststeht, dass es keine Steuererklärung gibt; dann fehlt sein
/// Steuerergebnis nicht. Auch in einem Jahr, das sich nicht rechnen lässt.
final ohneSteuererklaerungProvider = Provider.family<bool, int>(
  (ref, jahr) =>
      ref.watch(erklaerungsjahrProvider(jahr)).value?.ohneErklaerung ??
      ref.watch(archivsteuerProvider(jahr)).value?.bescheide.alleOhneErklaerung ??
      false,
);

/// Steht im Jahresabschluss dort, wo ein beschädigter Betrag stünde.
const betragNichtLesbar = 'nicht lesbar';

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

/// Eine Steuererklärung eines Archivjahres; [name] nur, wenn es zwei gibt.
typedef Archiverklaerung = ({Belegperson person, String? name, bool hatBescheid});

/// Was die gespeicherten Steuererklärungen für ein Archivjahr ergeben.
class Archivsteuer {
  const Archivsteuer({
    required this.erwartung,
    required this.bescheide,
    required this.festgehalten,
    required this.bescheidVom,
    required this.erklaerungen,
  });

  /// Auf wen das Jahr wartet; jedes Schreiben des Archivjahres nennt sie.
  final Steuererwartung erwartung;
  final Bescheidstand bescheide;

  /// Summe der bei der Abgabe festgehaltenen Schätzungen aller Erklärungen mit
  /// Bescheid; `null`, wenn einer eine fehlt oder es keinen Bescheid gibt.
  final double? festgehalten;

  /// Das Datum des Bescheids, wenn es genau einen gibt.
  final DateTime? bescheidVom;

  /// Zu wem sich ein Bescheid eintragen oder ansehen lässt, Person 1 vor
  /// Person 2. Wer nichts abzugeben und keinen Stand hat, fehlt – außer, es
  /// träfe auf alle zu.
  final List<Archiverklaerung> erklaerungen;

  /// Wie viele Bescheide da sind und auf wie viele das Jahr wartet; `null` ohne
  /// Bescheid und sobald keiner mehr fehlt.
  ({int da, int von})? get teilweise {
    final von = bescheide.erwartet - bescheide.ohneErklaerung;
    final da = bescheide.eingetragen;
    return da > 0 && da < von ? (da: da, von: von) : null;
  }
}

/// Die [Archivsteuer] eines Jahres. Ein Jahr, das sich nicht rechnen lässt, ist
/// kein Fehler: Seine Bescheide gelten trotzdem. Ein Fehler heißt „nicht
/// lesbar“ oder ein beschädigter Betrag; beim Neuladen gibt es keinen alten
/// Wert, denn danach wird geschrieben.
final archivsteuerProvider = Provider.family<AsyncValue<Archivsteuer>, int>((ref, jahr) {
  final alle = ref.watch(steuererklaerungenProvider);
  final gelesen = ref.watch(steuererwartungProvider(jahr));
  final offen = nochNichtFrisch<Archivsteuer>([
    alle,
    gelesen,
    // Ohne sie hießen die Personen vorübergehend „Person 1“ und „Person 2“.
    ref.watch(personenProvider),
  ]);
  if (offen != null) return offen;

  final erwartung = gelesen.requireValue;
  final zeilen = {
    for (final z in alle.requireValue)
      if (z.steuerjahr == jahr) ?personAusText(z.person): z,
  };
  try {
    // Ein unendlicher Betrag stünde sonst als Summe der Bescheide da.
    pruefeBetraege(zeilen.values.expand(betraegeVon));
  } on UnsupportedError catch (fehler, spur) {
    return AsyncError(fehler, spur);
  }
  final bescheide = bescheidstand(zeilen.values, erwartung: erwartung);
  final mitStand = {
    for (final MapEntry(key: person, value: z) in zeilen.entries)
      if (erklaerungsdatenAus(z)?.eigenerStand != null) person,
  };
  final form = erwartung.personenDerForm;
  final gemeint = [
    for (final person in form)
      if (!erwartung.sicher || erwartung.personen.contains(person) || mitStand.contains(person))
        person,
  ];
  final personen = gemeint.isEmpty ? form : gemeint;
  bool hatBescheid(Belegperson person) =>
      zeilen[person]?.bescheidVom != null && zeilen[person]?.bescheidErgebnis != null;
  final mitBescheid = [
    if (bescheide.eingetragen > 0)
      for (final person in personen)
        if (hatBescheid(person)) zeilen[person]!,
  ];
  final schaetzungen = [for (final z in mitBescheid) ?z.schaetzungErgebnis];
  final namen = ref.watch(personennamenProvider);
  return AsyncData(Archivsteuer(
    erwartung: erwartung,
    bescheide: bescheide,
    festgehalten: schaetzungen.isEmpty || schaetzungen.length < mitBescheid.length
        ? null
        : summeAufCent(schaetzungen),
    bescheidVom: mitBescheid.length == 1 ? mitBescheid.single.bescheidVom : null,
    erklaerungen: [
      for (final person in personen)
        (
          person: person,
          name: personen.length < 2
              ? null
              : person == Belegperson.person1
                  ? namen.$1
                  : namen.$2,
          hatBescheid: hatBescheid(person),
        ),
    ],
  ));
});

/// Was der Abschluss für die Steuer vorschlägt: Bescheide und Schätzungen, ohne
/// den Betrag, der im Jahresabschluss schon von Hand steht. Der Abschluss
/// ersetzt diese Zeile, und ihr Betrag ist keine Schätzung. `null`, wenn es ohne
/// ihn nichts zu erwarten gibt.
double? _steuerschaetzung(Erklaerungsjahr jahr) {
  if (!jahr.hatErgebnisOhneArchiv) return null;
  return jahresergebnis([
    for (final l in jahr.lagen)
      l.standquelle != Standquelle.archiv
          ? l.erwartetesErgebnis
          : l.zaehlt
              ? l.schaetzung.erstattung
              : 0,
  ]);
}

/// Was die Vorlage des Abschlusses von der Steuer weiß; [laedtNeu] heißt, dass
/// eine Quelle neu lädt und dies der letzte Stand davor ist.
typedef _Abschlusssteuer = ({
  Archivsteuer erklaerungen,

  /// Der Vorschlag aus [_steuerschaetzung], mit [rechenfehler] immer leer.
  double? erwartet,
  bool rechenfehler,
  bool laedtNeu,
});

/// Die Steuer eines Jahres für die Vorlage des Abschlusses. [archivsteuerProvider]
/// und [erklaerungsjahrProvider] haben beim Neuladen keinen Wert, weil nach ihnen
/// geschrieben wird; hier bleibt so lange der letzte Stand stehen. Je Jahr
/// gibt es einen eigenen – der eines anderen steht hier nie.
class _AbschlusssteuerStand extends Notifier<AsyncValue<_Abschlusssteuer>> {
  _AbschlusssteuerStand(this.jahr);

  final int jahr;

  @override
  AsyncValue<_Abschlusssteuer> build() {
    final erklaerungen = ref.watch(archivsteuerProvider(jahr));
    final erwartet = ref.watch(erklaerungsjahrProvider(jahr)).whenData(_steuerschaetzung);
    if (erklaerungen.hasError) {
      return AsyncError(erklaerungen.error!, erklaerungen.stackTrace!);
    }
    if (erklaerungen.isLoading || erwartet.isLoading) {
      final letzter = stateOrNull?.value;
      return letzter == null
          ? const AsyncLoading()
          : AsyncData((
              erklaerungen: letzter.erklaerungen,
              erwartet: letzter.erwartet,
              rechenfehler: letzter.rechenfehler,
              laedtNeu: true,
            ));
    }
    return AsyncData((
      erklaerungen: erklaerungen.requireValue,
      erwartet: erwartet.value,
      rechenfehler: erwartet.hasError,
      laedtNeu: false,
    ));
  }
}

final _abschlusssteuerProvider =
    NotifierProvider.family<_AbschlusssteuerStand, AsyncValue<_Abschlusssteuer>, int>(
  _AbschlusssteuerStand.new,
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
    required this.steuer,
    required this.steuerErwartung,
    required this.nebenkosten,
    this.nebenkostensumme,
    this.unlesbareAbrechnungen = const [],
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

  /// Betrag und Auswahl der Steuer: aus den Bescheiden, sonst die Schätzung –
  /// auch dann, wenn die [vorhandeneZeile] einen anderen Betrag hat.
  final Steuervorbelegung steuer;

  /// Auf wen das Jahr wartet; der Abschluss gibt sie unverändert weiter.
  final Steuererwartung steuerErwartung;
  final NebenkostenVorbelegung nebenkosten;

  /// Die Summe der Abrechnungen, die im Planjahr enden, und die nicht lesbaren,
  /// die zählen: Ihr Jahr ist nicht bekannt.
  final Nebenkostensumme? nebenkostensumme;
  final List<NichtLesbareAbrechnung> unlesbareAbrechnungen;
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
/// Lässt sich die Steuer nicht rechnen, bleibt nur ihr Wert leer, und Bescheide
/// gelten weiter; scheitert eine andere Quelle, die ganze Vorlage. Das gilt
/// auch für Konten, Abgleiche, Buchungen und Zahlungen, aus denen die Summe der
/// Konten kommt: Ein Fehler darin ist nie „keine Konten“.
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
  final nebenkosten = ref.watch(nebenkostenuebersichtProvider);
  final archiv = ref.watch(archivjahreProvider);
  final positionen = ref.watch(vermoegenspositionenProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final steuer = ref.watch(_abschlusssteuerProvider(planjahr));
  final konten = ref.watch(kontenProvider);
  final abgleiche = ref.watch(kontoabgleicheProvider);
  final buchungen = ref.watch(buchungenProvider);
  final zahlungen = ref.watch(alleZahlungenProvider);
  final vorbelegung = ref.watch(kontostandVorbelegungFuerProvider(planjahr));
  final vorjahresende = ref.watch(kontensummeAmProvider(jahresende(planjahr - 1)));

  final pflicht = <AsyncValue<Object?>>[
    abschluss, plan, staende, heute, schulden, nebenkosten, archiv, positionen, sparziele,
    kredite, konten, abgleiche, buchungen, zahlungen, vorbelegung, vorjahresende,
    steuer,
  ];
  for (final quelle in pflicht) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }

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
  final (:erklaerungen, :erwartet, :rechenfehler, laedtNeu: steuerLaedtNeu) =
      steuer.requireValue;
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
    ref.watch(betragsstaendeProvider(Postenart.einnahme)),
    ref.watch(betragsstaendeProvider(Postenart.ausgabe)),
    ref.watch(beitragsaenderungenProvider),
    // Zielkonten wirken im Plan nur, solange ihr Konto zählt.
    konten,
    // Aus ihnen kommt mit den Konten der Stand laut Bank zum 31.12.
    abgleiche,
    for (final strom in nebenkostenstroeme) ref.watch(strom),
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
    steuer: Steuervorbelegung.aus(
      bescheide: erklaerungen.bescheide,
      erwartet: erwartet,
      festgehalten: erklaerungen.festgehalten,
      bescheidVom: erklaerungen.bescheidVom,
      rechenfehler: rechenfehler,
    ),
    steuerErwartung: erklaerungen.erwartung,
    nebenkosten: nebenkostenVorbelegung(jahr: planjahr, alle: nk.staende),
    nebenkostensumme: nebenkostensumme(nk.staende, planjahr),
    unlesbareAbrechnungen: [
      for (final u in nk.nichtLesbare)
        if (u.ersetztDurchId == null) u,
    ],
    warnungen: abschlusswarnungen(
      jahr: planjahr,
      stichtag: stichtag,
      herkunft: jahresendwerteJetzt.herkunft,
      etwasFestzuhalten: etwasFestzuhalten,
      zeileVorhanden: zeile != null,
      monate: monate,
    ),
    stichtag: stichtag,
    laedtNeu: steuerLaedtNeu ||
        ref.watch(kreditdatenLadenProvider) ||
        neuLaden.any((q) => q.isLoading),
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
  final steuer = ergebniswerte(e.steuerStand, e.steuer, schaetzung: v.steuer.schaetzung);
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
/// Neuöffnen der Datenbank trügen die Ströme sonst noch die alten Werte. Dazu
/// gehört, auf wen das Jahr bei der Steuer wartet; die Rücknahme schreibt damit.
/// Ob die Rücknahme wirklich geht, prüft das Repository erst beim Schreiben.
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
  final erwartung = ref.watch(steuererwartungProvider(jahr));
  if (erwartung.isLoading || erwartung.hasError) return null;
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

/// Die archivierten Jahre mit vorläufigen Nebenkosten, deren Ergebnis nur noch
/// im Jahresblatt zu übernehmen ist, für die Startseite und die
/// Mehrjahresübersicht. Ohne vorläufiges Jahr braucht es die Abrechnungen nicht.
///
/// Lädt eine Quelle neu, gilt wie bei der Summe der Nebenkosten der alte Wert:
/// Danach wird nichts geschrieben, und die Texte sprängen sonst kurz um. Lassen
/// sich die Abrechnungen nicht lesen, ist das hier ein Fehler; wer nur anzeigt,
/// bleibt dann bei „Abrechnung fehlt“.
final nebenkostenZuUebernehmenProvider = Provider<AsyncValue<Set<int>>>((ref) {
  final archiv = ref.watch(archivjahreProvider);
  final ohneArchiv = nochNicht<Set<int>>([archiv]);
  if (ohneArchiv != null) return ohneArchiv;
  final vorlaeufig = [
    for (final z in archiv.requireValue)
      if (z.nebenkostenVorlaeufig ?? false) z.jahr,
  ];
  if (vorlaeufig.isEmpty) return const AsyncData({});
  final abrechnungen = ref.watch(nebenkostenuebersichtProvider);
  return nochNicht<Set<int>>([abrechnungen]) ??
      AsyncData(jahreMitNebenkostenergebnis(vorlaeufig, abrechnungen.requireValue.staende));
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
