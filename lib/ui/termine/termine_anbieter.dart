import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../data/erledigte_termine_repository.dart';
import '../../data/posten_repository.dart';
import '../../data/termine_repository.dart';
import '../../domain/jahresplan/einmalige_posten.dart' show Postenzustand;
import '../../domain/kredite/kreditrechner.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart' show nebenkostentermine;
import '../../domain/nebenkosten/nebenkostentexte.dart' as nebenkostentexte;
import '../../domain/nebenkosten/wohnung.dart' show Wohnung;
import '../../domain/posten/monatswert.dart' show postenketten;
import '../../domain/steuer/abgabe.dart' show abgabezusatz;
import '../../domain/steuer/vorauszahlungen.dart' show Vorauszahlungslage, gedeckteZahltage;
import '../../domain/termine/abrechnungstermine.dart';
import '../../domain/termine/termine.dart';
import '../../domain/termine/wiederholung.dart';
import '../../domain/termine/zahltermine.dart';
import '../../domain/verlauf/verlauf.dart';
import '../../domain/zaehler/jahresrechnung.dart';
import '../../domain/zaehler/preise.dart';
import '../baufinanzierung/baufinanzierung_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../steuer/erklaerungen_anbieter.dart';
import '../steuer/vorauszahlungen_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';
import '../zaehler/wohnungen_anbieter.dart';
import '../zaehler/zaehler_anbieter.dart';
import '../zuschuesse/bewilligungen_anbieter.dart';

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

final erledigteTermineRepositoryProvider = Provider<ErledigteTermineRepository>(
  (ref) => ErledigteTermineRepository(ref.watch(datenbankProvider)),
);

/// Der Verlauf der abgehakten Termine, der zuletzt erledigte zuerst.
final erledigteTermineProvider = StreamProvider<List<ErledigterTerminZeile>>(
  (ref) => ref.watch(erledigteTermineRepositoryProvider).beobachte(),
);

/// Das Ende des laufenden Abrechnungsjahres oder, sobald es vorbei ist, die
/// Rechnung dazu; `null`, wo beides nicht erwartet wird. [wohnung] ist der Name
/// der Wohnung und steht nur da, wenn es mehrere gibt.
Termineintrag? _jahresrechnung(ZaehlerMitStand z, {required String? wohnung}) {
  final lage = z.jahresrechnung;
  if (lage == null) return null;
  if (lage.stufe == Jahresrechnungsstufe.laeuft) {
    return Termineintrag.abrechnungsjahrEndet(
      zaehler: z.zeile.name,
      ende: lage.letzterTag,
      zaehlerId: z.zeile.id,
      zusatz: nebenkostentexte.terminzusatz(
        wohnung: wohnung,
        texte: const ['Zählerstand an diesem Tag ablesen'],
      ),
      hinweis: 'Lies den Zählerstand an diesem Tag ab. Danach kannst du die '
          'Jahresabrechnung festhalten.',
    );
  }
  return Termineintrag.jahresrechnungErwartet(
    zaehler: z.zeile.name,
    erwartetBis: lage.erwartetBis,
    ende: lage.letzterTag,
    zaehlerId: z.zeile.id,
    zusatz: nebenkostentexte.terminzusatz(
      wohnung: wohnung,
      texte: lage.gesetzlich
          ? const ['erledigt sich, wenn du die Jahresabrechnung festhältst']
          : const ['Erinnerung der App', 'erledigt sich mit der Jahresabrechnung'],
    ),
    hinweis: lage.gesetzlich
        ? 'Bis zu diesem Tag soll dir der Versorger die Rechnung zur Verfügung stellen. '
            'Rechnerisch ermittelt, ohne Gewähr.'
        : 'Das ist eine Erinnerung der App, keine gesetzliche Frist. Sie kommt 90 Tage '
            'nach dem Ende des Abrechnungsjahres.',
  );
}

/// Alle Termine im Fenster der Liste, ohne Rücksicht auf Haken; bei Reihen
/// jedes Vorkommen. Darin stehen offene Kündigungsfristen, Vertragsenden und
/// Sonderkündigungen nach einer Erhöhung durch den Anbieter, fällige Beiträge,
/// Zählerablesungen samt Preiswechseln, Preisgarantien und Vorräten, das Ende
/// der Abrechnungsjahre und erwartete Jahresrechnungen, letzte Kreditraten,
/// Sparziele, einmalige Posten, zu jeder Abrechnung der Nebenkosten ihr Zugang
/// und ihre Prüfung, fällige und endende Einnahmen und Ausgaben, Zinsbindung,
/// die offenen Steuererklärungen aller Jahre, Steuerbescheide, offene
/// Vorauszahlungen ans Finanzamt, das Ende bewilligter Leistungen und eigene
/// Termine. Jeder Eintrag trägt Art, Nummer der Quelle und Anlass, damit ein
/// Haken ihn wiederfindet.
///
/// Trotzdem rechnet diese Liste nach jedem Haken neu, gleich an welchem Termin:
/// Welche Bewilligung ein Folgebescheid meint, hängt an den abgehakten
/// Weiteranträgen, und deren Anbieter meldet dann auch einen gleichen Inhalt
/// als neu. Das ist hingenommen – die Listen darüber rechnen nach einem Haken
/// ohnehin neu.
///
/// Gelesen wird diese Liste nur von [erinnerungstermineProvider]; alles
/// andere liest die Schichten darüber.
final rohtermineProvider = Provider<AsyncValue<Terminliste>>((ref) {
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final abrechnungen = ref.watch(abrechnungenProvider);
  // Der Zustand jedes einmaligen Postens – dieselbe Regel wie in der Liste des
  // Jahresplans. Er lädt, solange der Tag „offen ab“ lädt.
  final zustaende = ref.watch(postenzustaendeProvider);
  final eigene = ref.watch(eigeneTermineProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final zaehler = ref.watch(zaehleruebersichtProvider);
  final nebenkosten = ref.watch(nebenkostenuebersichtProvider);
  final baufinanzierung = ref.watch(baufinanzierungProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final vorschau = ref.watch(terminVorschauProvider);
  // Nur die gespeicherten Erklärungen und Bescheide gehören zu dem, worauf die
  // Liste wartet. Ein Steuerjahr, das noch rechnet oder sich nicht rechnen
  // lässt, hält sie nicht auf: Dann fehlen bloß seine Abgabefristen.
  final erklaerungen = ref.watch(offeneErklaerungenProvider);
  final bescheide = ref.watch(bescheidlagenProvider);
  // Auch Vorauszahlungen und Bewilligungen halten die Liste nicht auf, wenn sie
  // sich nicht lesen lassen: Dann fehlen hier nur ihre Termine, siehe
  // [fehlendeTerminartenProvider]. Ohne lesbare Raten rechnet allerdings auch
  // kein Steuerjahr, dessen Abgabefrist dann ebenso fehlt.
  final raten = ref.watch(vorauszahlungslagenProvider);
  final weiterantraege = ref.watch(weiterantraegeProvider);
  final verdeckteEnden = ref.watch(verdeckteEinnahmeEndenProvider);

  for (final quelle in <AsyncValue<Object?>>[
    vertraege, kredite, abrechnungen, zustaende, eigene, sparziele, zaehler, nebenkosten,
    baufinanzierung, einnahmen, ausgaben, erklaerungen, bescheide,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  // Lassen sich die Wohnungen nicht lesen, fehlen hier nur die erwarteten
  // Abrechnungen und die Namen.
  final wohnungen = ref.watch(wohnungenProvider);
  for (final quelle in <AsyncValue<Object?>>[
    raten, weiterantraege, verdeckteEnden, wohnungen,
  ]) {
    if (!quelle.hasError && !quelle.hasValue) return const AsyncLoading();
  }
  if (vorschau == null) return const AsyncLoading();
  final bau = baufinanzierung.requireValue;
  final zustand = zustaende.requireValue;
  final stichtag = ref.watch(stichtagProvider);
  final einnahmeglieder = postenglieder(einnahmen.requireValue);
  final ausgabeglieder = postenglieder(ausgaben.requireValue);
  final alleWohnungen = wohnungen.hasError ? const <Wohnung>[] : wohnungen.requireValue;
  final ratenlagen = raten.hasError ? const <Vorauszahlungslage>[] : raten.requireValue;

  return AsyncData(berechneTermine(
    stichtag: stichtag,
    horizontMonate: vorschau,
    eintraege: [
      // Erst alle Kündigungsfristen, dann alle Vertragsenden, dann die
      // Sonderkündigungen, dann die fälligen Beiträge: Am selben Tag bleibt
      // diese Reihenfolge stehen.
      for (final v in vertraege.requireValue)
        Termineintrag.kuendigungsfrist(
          vertrag: v.vertrag.name,
          aktiv: v.fristen.fristOffen,
          kuendigenBis: v.fristen.kuendigenBis,
          vertragId: v.vertrag.id,
          kuendbaresEnde: v.fristen.naechstesKuendbaresEnde,
        ),
      for (final v in vertraege.requireValue)
        if (v.vertrag.endetAm != null)
          Termineintrag.vertragsende(
            vertrag: v.vertrag.name,
            datum: vertragsendetag(endetAm: v.vertrag.endetAm, stichtag: stichtag),
            vertragId: v.vertrag.id,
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
                vertragId: v.vertrag.id,
                erhoehungAb: b.gueltigAb,
              ),
      // Je Vertrag nur der nächste Zahltag; gerechnet hat ihn die Übersicht.
      // Er bleibt so lange dringend, wie der Zahlungscheck Verzug duldet.
      for (final v in vertraege.requireValue)
        if (v.beitragstermin case final t?)
          Termineintrag.beitragFaellig(
            vertragId: v.vertrag.id,
            vertrag: v.vertrag.name,
            betrag: v.lauf.betragAm(t.datum),
            datum: t.datum,
            toleranzTage: v.lauf.toleranzTage,
          ),
      // Nach dem letzten Tag gibt es an einem Zähler nichts mehr zu tun.
      for (final z in zaehler.requireValue) if (!z.istAbgeschlossen) ...[
        if (z.zeile.istVorrat)
          Termineintrag.bestandsablesung(
            vorrat: z.zeile.name,
            naechste: z.stand.naechsteAblesung,
            zaehlerId: z.zeile.id,
          )
        else
          Termineintrag.zaehlerablesung(
            zaehler: z.zeile.name,
            naechste: z.stand.naechsteAblesung,
            zaehlerId: z.zeile.id,
          ),
        for (final t in z.preistermine)
          switch (t.art) {
            Preisterminart.ablesungZumPreiswechsel => Termineintrag.ablesungZumPreiswechsel(
                zaehler: z.zeile.name,
                datum: t.datum,
                zaehlerId: z.zeile.id,
              ),
            Preisterminart.sonderkuendigung => Termineintrag.sonderkuendigung(
                zaehler: z.zeile.name,
                datum: t.datum,
                zaehlerId: z.zeile.id,
              ),
            Preisterminart.preisgarantie => Termineintrag.preisgarantie(
                zaehler: z.zeile.name,
                datum: t.datum,
                zaehlerId: z.zeile.id,
              ),
          },
        if (z.stand.vorrat case final lage?)
          z.zeile.meldebestand == null
              ? Termineintrag.vorratAufgebraucht(
                  vorrat: z.zeile.name,
                  datum: lage.reichtBis,
                  zaehlerId: z.zeile.id,
                )
              : Termineintrag.nachbestellen(
                  vorrat: z.zeile.name,
                  datum: lage.nachbestellenAm,
                  zaehlerId: z.zeile.id,
                ),
        ?_jahresrechnung(z, wohnung: alleWohnungen.length > 1 ? z.wohnung?.name : null),
      ],
      for (final k in kredite.requireValue)
        Termineintrag.letzteRate(
          kredit: k.zeile.name,
          laeuft: k.stand.status == KreditStatus.laeuft,
          voraussichtlichesEnde: k.stand.voraussichtlichesEnde,
          kreditId: k.zeile.id,
        ),
      for (final z in sparziele.requireValue.ziele)
        Termineintrag.sparziel(
          name: z.ziel.name,
          zieldatum: z.ziel.zieldatum,
          sparzielId: z.ziel.id,
        ),
      // Ein abgehakter einmaliger Posten ist kein Termin mehr – sein Haken
      // steht am Posten –, ebenso einer, der schon vor dem Tag fällig war, an
      // dem die App das Abhaken zum ersten Mal kannte: Er gilt als erledigt.
      for (final a in abrechnungen.requireValue)
        if (a.bezahltAm == null && zustand[a.id] != Postenzustand.frueher)
          Termineintrag.abrechnung(
            name: a.name,
            beruecksichtigen: a.beruecksichtigen,
            faelligAm: a.faelligAm,
            abrechnungId: a.id,
          ),
      ...eintraegeAusNebenkosten(nebenkostentermine(
        alle: nebenkosten.requireValue.staende,
        wohnungen: wohnungsangabenAus(alleWohnungen),
        stichtag: stichtag,
      )),
      // Erst die fälligen, dann die endenden Posten, jeweils Einnahmen vor
      // Ausgaben: Am selben Tag bleibt diese Reihenfolge stehen.
      ..._faellig(einnahmeglieder, ausgabe: false, stichtag: stichtag),
      ..._faellig(
        ausgabeglieder,
        ausgabe: true,
        stichtag: stichtag,
        gedeckt: _gedeckt(
          ausgabeglieder,
          ratenlagen,
          stichtag: stichtag,
          horizontMonate: vorschau,
        ),
      ),
      ..._endet(
        einnahmeglieder,
        ausgabe: false,
        stichtag: stichtag,
        // Ohne den Weiterantrag muss das Ende der Einnahme selbst dastehen.
        ersetzt: weiterantraege.hasError || verdeckteEnden.hasError
            ? const {}
            : verdeckteEnden.requireValue,
      ),
      ..._endet(ausgabeglieder, ausgabe: true, stichtag: stichtag),
      for (final e in erklaerungen.requireValue.offen)
        Termineintrag.steuererklaerung(
          steuerjahr: e.schluessel.steuerjahr,
          kennung: e.kennung,
          name: e.name,
          frist: e.frist,
          zusatz: abgabezusatz(e.pflicht),
        ),
      // Erst das Prüfen, dann das Zahlen: Beides ist meist am selben Tag fällig.
      for (final b in bescheide.requireValue)
        Termineintrag.bescheidPruefen(
          steuerjahr: b.schluessel.steuerjahr,
          kennung: b.kennung,
          name: b.name,
          bescheidVom: b.vom,
          // Nach dem Ende der Einspruchsfrist gibt es nichts mehr zu prüfen.
          tag: vertragsendetag(endetAm: b.einspruchsende, stichtag: stichtag),
        ),
      for (final b in bescheide.requireValue)
        if (b.zahltag case final zahltag? when !b.postenDeckt)
          Termineintrag.steuernachzahlung(
            steuerjahr: b.schluessel.steuerjahr,
            kennung: b.kennung,
            name: b.name,
            bescheidVom: b.vom,
            zahltag: zahltag,
            betrag: b.ergebnis,
          ),
      for (final r in ratenlagen)
        if (r.hatTermin)
          Termineintrag.steuervorauszahlung(
            vorauszahlungId: r.rate.id,
            steuerjahr: r.rate.steuerjahr,
            bezeichnung: r.bezeichnung,
            tag: r.rate.zahltag,
          ),
      if (!weiterantraege.hasError)
        for (final w in weiterantraege.requireValue)
          Termineintrag.weiterantrag(
            bewilligungId: w.bewilligungId,
            bezeichnung: w.titel,
            tag: w.tag,
            bewilligtBis: w.bis,
            hinweis: w.hinweis,
          ),
      if (bau != null) ...[
        Termineintrag.endeZinsbindung(aktiv: bau.darlehen.aktiv, ende: bau.endeZinsbindung),
        Termineintrag.forwardDarlehen(
          aktiv: bau.darlehen.aktiv,
          vergleichAb: bau.forwardVergleichAb,
          endeZinsbindung: bau.endeZinsbindung,
        ),
      ],
      // Von einer Reihe jedes Vorkommen im Fenster der Liste, aufsteigend.
      for (final t in eigene.requireValue)
        for (final d in vorkommenImFenster(
          erstes: t.datum,
          monate: t.wiederholenMonate,
          wiederholenBis: t.wiederholenBis,
          fensterVon: plusTage(stichtag, -rueckschauTage),
          fensterBis: edate(stichtag, vorschau),
        ))
          Termineintrag.eigener(id: t.id, datum: d, termin: t.termin, bereich: t.bereich),
    ],
  ));
});

/// Welche Termine fehlen, weil sich ihre Quelle nicht lesen lässt.
///
/// Abgabefristen nennt dies nicht: Sind die Vorauszahlungen, die Wohnungen oder
/// eine Abrechnung der Nebenkosten nicht lesbar, lässt sich kein Steuerjahr rechnen,
/// und in [rohtermineProvider] fehlen auch dessen Fristen. Hat nur eine Rate einen
/// beschädigten Betrag, trifft das allein die Jahre, in deren Schätzung sie
/// eingeht; dann ist diese Menge leer. Welche Jahre sich nicht rechnen lassen,
/// steht in [offeneErklaerungenProvider].
final fehlendeTerminartenProvider = Provider<Set<Terminart>>((ref) => {
      if (ref.watch(vorauszahlungslagenProvider.select((q) => q.hasError)))
        Terminart.steuervorauszahlung,
      if (ref.watch(weiterantraegeProvider.select((q) => q.hasError))) Terminart.weiterantrag,
      if (ref.watch(wohnungenProvider.select((q) => q.hasError))) Terminart.abrechnungszugang,
      if (ref.watch(nichtLesbareAbrechnungenProvider
          .select((q) => q.value?.isNotEmpty ?? false))) ...const {
        Terminart.einwendungsfrist,
        Terminart.abrechnungszugang,
        Terminart.beschlussPruefen,
      },
    });

/// So weit vor der frühesten und nach der spätesten Rate werden Zahltage
/// gerechnet. Eine Rate deckt nur einen Zahltag, der höchstens 45 Tage entfernt
/// ist; mehr Tage ändern das Ergebnis nicht.
const _deckungszeitraumTage = 60;

/// Die Zahltage der Ausgaben, die eine zugeordnete Vorauszahlung deckt
/// ([gedeckteZahltage]), je mit dem Index des Glieds, das dann zahlt.
///
/// Es zählen nur Raten, die bezahlt sind oder selbst in der Liste stehen: Eine
/// offene Rate, die nirgends zu sehen ist, verbirgt keinen Zahltag – sonst
/// stünde für diese Zahlung gar nichts da.
Set<(int, DateTime)> _gedeckt(
  List<Postenglied> glieder,
  List<Vorauszahlungslage> raten, {
  required DateTime stichtag,
  required int horizontMonate,
}) {
  final zaehlende = [
    for (final r in raten)
      if (r.rate.ausgabeId != null &&
          (r.rate.bezahltAm != null ||
              r.hatTermin &&
                  inVorschau(r.rate.zahltag, stichtag: stichtag, horizontMonate: horizontMonate)))
        r.rate,
  ];
  if (zaehlende.isEmpty) return const {};
  final tage = [for (final r in zaehlende) nurDatum(r.faelligAm)]..sort();
  final ketten = ausgabenketten(
    glieder,
    von: plusTage(tage.first, -_deckungszeitraumTage),
    bis: plusTage(tage.last, _deckungszeitraumTage),
  );
  return {
    for (final d in gedeckteZahltage(zaehlende, ketten))
      for (final z in ketten[d.kette].zahltage)
        if (nurDatum(z.tag) == d.tag) (z.glied, d.tag),
  };
}

/// Der nächste Zahltag jeder Kette mit dem Betrag des Glieds, das dann zahlt –
/// ohne die Tage in [gedeckt]. Für einen gedeckten rückt kein späterer nach; der
/// nächste kommt wie sonst am Tag danach.
List<Termineintrag> _faellig(
  List<Postenglied> glieder, {
  required bool ausgabe,
  required DateTime stichtag,
  Set<(int, DateTime)> gedeckt = const {},
}) =>
    [
      for (final z in postenZahltermine([for (final g in glieder) g.glied], stichtag: stichtag))
        if (!gedeckt.contains((z.glied, nurDatum(z.datum))))
          Termineintrag.postenFaellig(
            ausgabe: ausgabe,
            postenId: glieder[z.glied].posten.id!,
            bezeichnung: glieder[z.glied].posten.bezeichnung,
            betrag: glieder[z.glied].glied.betrag,
            datum: z.datum,
          ),
    ];

/// Das Ende jedes Glieds, auf das nichts folgt, bis einschließlich des
/// Endtags.
///
/// Es entfällt, wenn zu irgendeinem Glied seiner Kette genau dieses Ende in
/// [ersetzt] steht: Eine Bewilligung kann auf den ersten Eintrag einer
/// geteilten Einnahme zeigen, das Ende trägt der letzte.
List<Termineintrag> _endet(
  List<Postenglied> glieder, {
  required bool ausgabe,
  required DateTime stichtag,
  Set<({int einnahmeId, DateTime ende})> ersetzt = const {},
}) {
  final posten = [for (final g in glieder) g.glied];
  final ketten = ersetzt.isEmpty ? const <List<int>>[] : postenketten(posten);
  bool entfaellt(int i, DateTime ende) => ketten.any((kette) =>
      kette.contains(i) &&
      kette.any((g) => ersetzt.contains((einnahmeId: glieder[g].posten.id!, ende: ende))));

  return [
    for (final i in postenOhneNachfolger(posten))
      if (vertragsendetag(endetAm: glieder[i].glied.ende, stichtag: stichtag) case final ende?
          when !entfaellt(i, nurDatum(ende)))
        Termineintrag.postenEndet(
          ausgabe: ausgabe,
          postenId: glieder[i].posten.id!,
          bezeichnung: glieder[i].posten.bezeichnung,
          datum: ende,
        ),
  ];
}

/// Die Termine ohne die abgehakten; Reihen behalten jedes offene Vorkommen im
/// Fenster.
///
/// Ob eine Steuererklärung noch offen ist, sagt allein ihr Stand; ein früherer
/// Haken am Termin wirkt nur, solange er dort mitzählt. Hier bleibt er außer
/// Acht, sonst verbärge er eine Erklärung, die wieder offen ist. Ebenso sagt
/// allein die Rate, ob eine Vorauszahlung bezahlt ist: Die App schreibt für sie
/// keinen Haken, und ein fremder verbirgt sie nicht.
///
/// Solange der Verlauf lädt oder nicht zu lesen ist, gibt es keine Liste –
/// sonst stünde Erledigtes für einen Augenblick wieder als offen da. Ein Haken
/// einer unbekannten Art, etwa aus einer neueren Version, passt auf nichts.
final erinnerungstermineProvider = Provider<AsyncValue<Terminliste>>((ref) {
  final roh = ref.watch(rohtermineProvider);
  final erledigt = ref.watch(erledigteTermineProvider);
  for (final quelle in <AsyncValue<Object?>>[roh, erledigt]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (quelle.isLoading || !quelle.hasValue) return const AsyncLoading();
  }
  return AsyncData(ohneErledigte(roh.requireValue, {
    for (final e in erledigt.requireValue)
      if (e.art != Terminart.steuererklaerung.name &&
          e.art != Terminart.steuervorauszahlung.name)
        ?schluesselAus(art: e.art, kennung: e.kennung, anlass: e.anlass),
  }));
});

/// Die [erinnerungstermineProvider], sobald alle Steuerjahre gerechnet sind;
/// bis dahin lädt dies. Daraus entstehen die Windows-Erinnerungen: Jedes
/// Vormerken ersetzt alle früheren – mit einer Liste, der noch ein Jahr fehlt,
/// verschwänden dessen Erinnerungen. Ein Jahr, das sich nicht rechnen lässt,
/// hält nichts auf.
final vormerktermineProvider = Provider<AsyncValue<Terminliste>>((ref) {
  final termine = ref.watch(erinnerungstermineProvider);
  final vollstaendig = ref.watch(
    offeneErklaerungenProvider.select((e) => e.value?.vollstaendig ?? false),
  );
  return termine.hasValue && !vollstaendig ? const AsyncLoading() : termine;
});

/// Was die Terminliste zeigt und zählt – Tabelle, Kacheln und Untertitel –
/// und woraus die Startseite die Karte „Nächste Termine“ wählt: die Termine
/// ohne die abgehakten. Von einem wiederkehrenden eigenen Termin stehen die offenen
/// Vorkommen der Rückschau und das nächste offene in der Liste.
final terminlisteProvider = Provider<AsyncValue<Terminliste>>(
  (ref) => ref.watch(erinnerungstermineProvider).whenData(naechsteJeReihe),
);

/// Je Nummer eines eigenen Termins die Tage der abgehakten Vorkommen – für
/// den Filter „Eigene Termine“ und den Termindialog. Solange der Verlauf
/// keinen Wert hat, rechnen beide wie ohne Haken.
final eigeneErledigtProvider = Provider<Map<int, Set<DateTime>>>((ref) {
  final erledigt = ref.watch(erledigteTermineProvider).value ?? const <ErledigterTerminZeile>[];
  final tage = <int, Set<DateTime>>{};
  for (final e in erledigt) {
    if (e.art != Terminart.eigener.name) continue;
    final id = int.tryParse(e.kennung);
    final tag = anlassTag(e.anlass);
    // Nur die Schreibweise, die auch der Schlüssel eines Termins trägt.
    if (id == null || '$id' != e.kennung || tag == null) continue;
    (tage[id] ??= {}).add(tag);
  }
  return tage;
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
