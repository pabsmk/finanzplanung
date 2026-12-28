import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../domain/baufinanzierung/baufinanzierung.dart';
import '../../domain/dashboard/dashboard.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/jahresabschluss/jahresblatt.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../../domain/kredite/kreditrechner.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart' show Nebenkostensumme;
import '../../domain/nebenkosten/summentexte.dart' show summenstatus;
import '../../domain/posten/monatswert.dart';
import '../../domain/rente/rentenplanung.dart';
import '../../domain/steuer/abgabe.dart';
import '../../domain/steuer/erklaerung.dart';
import '../../domain/vermoegen/vermoegen.dart';
import '../../domain/zaehler/zaehler.dart';
import '../baufinanzierung/baufinanzierung_anbieter.dart';
import '../budget/budget_anbieter.dart';
import '../haushaltsbuch/haushaltsbuch_anbieter.dart';
import '../haushaltsbuch/kontoimport_anbieter.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../posten/posten_anbieter.dart';
import '../rente/rente_anbieter.dart';
import '../steuer/erklaerungen_anbieter.dart';
import '../steuer/steuer_anbieter.dart';
import '../termine/termine_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';
import '../zaehler/zaehler_anbieter.dart';
import '../szenarien/szenarien_anbieter.dart';
import '../versicherungen/versicherungen_anbieter.dart';
import '../zuschuesse/zuschuesse_anbieter.dart';

/// Woraus sich das erwartete Steuerergebnis eines Jahres ergibt.
enum Steuerquelle {
  /// Für das Jahr gibt es keine Erklärung.
  keineErklaerung,

  /// Jeder erwartete Bescheid ist da.
  bescheid,

  /// Ein Bescheid ist da, einer fehlt noch.
  teilweiseBescheid,

  /// Alles, was zum Ergebnis beiträgt, ist abgegeben; es gilt die dabei
  /// festgehaltene Schätzung.
  abgabe,

  /// Laufende Schätzung, und der Lohn einer noch nicht abgegebenen Erklärung ist
  /// vorläufig.
  vorlaeufigerLohn,

  /// Laufende Schätzung.
  schaetzung,
}

/// Das erwartete Steuerergebnis des gewählten Steuerjahres – Erstattung (+)
/// oder Nachzahlung (−) – mit seiner Quelle und der Zahl der Bescheide und
/// Erklärungen dahinter.
typedef Steuerzeile = ({
  int steuerjahr,
  double ergebnis,
  Steuerquelle quelle,
  int bescheide,
  int erklaerungen,
});

/// Eine offene Erklärung, deren [frist] vorbei ist. [name] steht nur bei zwei
/// Erklärungen im Jahr; [moeglich], wenn eine Abgabepflicht nur möglich ist.
typedef AbgelaufeneFrist = ({int steuerjahr, String? name, DateTime frist, bool moeglich});

/// `null` ohne Einkünfte und ohne einen einzigen Stand – dann sagt das Ergebnis
/// nichts aus.
Steuerzeile? _steuerzeile(Erklaerungsjahr jahr) {
  if (!jahr.hatErgebnis) return null;
  // Auch wer nur abgeben muss, zählt mit: Sein Bescheid kommt noch.
  final lagen = [
    for (final l in jahr.lagen)
      if (l.erwartet) l,
  ];
  int anzahl(Erklaerungsstand stand) => lagen.where((l) => l.stand == stand).length;
  final bescheide = anzahl(Erklaerungsstand.bescheid);
  final ohne = anzahl(Erklaerungsstand.keineErklaerung);
  // Der Betrag des Jahresabschlusses gilt allein, auch neben einer Erklärung,
  // für die noch kein Bescheid eingetragen ist.
  final ausArchiv = lagen.any(
    (l) => l.stand == Erklaerungsstand.bescheid && l.standquelle == Standquelle.archiv,
  );
  // Hinter dieser Erklärung steht die laufende Schätzung. Ein früherer Haken am
  // Termin hat keine festgehalten; auch dann gilt sie weiter.
  bool laufend(Erklaerungslage l) =>
      l.zaehlt &&
      (l.stand == Erklaerungsstand.offen ||
          l.stand == Erklaerungsstand.abgegeben && l.festgehalten == null);
  return (
    steuerjahr: jahr.jahr,
    ergebnis: jahr.erwartetesErgebnis,
    quelle: switch (lagen.length) {
      _ when jahr.ohneErklaerung => Steuerquelle.keineErklaerung,
      final alle when ausArchiv || bescheide + ohne == alle => Steuerquelle.bescheid,
      _ when bescheide > 0 => Steuerquelle.teilweiseBescheid,
      _ when anzahl(Erklaerungsstand.abgegeben) > 0 && !lagen.any(laufend) =>
        Steuerquelle.abgabe,
      // Vorläufiger Lohn in einer festgehaltenen Schätzung ist hier ohne Belang:
      // Mit dieser Erklärung ist nichts mehr zu tun.
      _ when lagen.any((l) => laufend(l) && l.schaetzung.vorlaeufig) =>
        Steuerquelle.vorlaeufigerLohn,
      _ => Steuerquelle.schaetzung,
    },
    bescheide: bescheide,
    erklaerungen: lagen.length,
  );
}

/// Ein Zähler und seine Wohnung, für den Sprung dorthin.
typedef Zaehlerstelle = ({int zaehlerId, int? wohnungId});

Zaehlerstelle _stelle(ZaehlerMitStand z) => (zaehlerId: z.zeile.id, wohnungId: z.wohnung?.id);

/// Alles, was das Dashboard zeigt.
class DashboardDaten {
  const DashboardDaten({
    required this.plan,
    required this.kennzahlen,
    required this.ausgaben,
    required this.hinweise,
    required this.warnfristTage,
    required this.kreditAusgleich,
    required this.einnahmenAbweichend,
    required this.ausgabenAbweichend,
    required this.budgetUeber,
    required this.vermoegen,
    required this.sparzieleRateZuNiedrig,
    required this.zaehlerNachzahlung,
    this.einzigerNachzahler,
    required this.zaehlerOhneAbrechnung,
    required this.nebenkosten,
    required this.baufinanzierung,
    required this.steuer,
    required this.rente,
    required this.zuschuesse,
    required this.szenario,
    required this.versicherungenFehlend,
    required this.importOhneKategorie,
    required this.postenUeberfaellig,
    required this.checkliste,
    required this.mehrjahre,
    required this.vorlaeufig,
    required this.leer,
    this.abgelaufeneFristen = const [],
    this.bescheide = const {},
    this.nebenkostenergebnisse = const {},
    this.zuschuesseNurJahr = false,
  });

  final Jahresplan plan;
  final DashboardKennzahlen kennzahlen;
  final AusgabenNachKategorie ausgaben;
  final Hinweiszaehler hinweise;
  final int warnfristTage;

  /// Was Person 1 über alle Kredite mehr getilgt hat als ihren Anteil;
  /// negativ, wenn Person 2 voraus ist. `null`, wenn kein Kredit geteilt wird.
  final double? kreditAusgleich;

  /// Einnahmen, deren jüngster Eingang im Haushaltsbuch vom Plan abweicht;
  /// `null`, solange sich keine vergleichen lässt.
  final int? einnahmenAbweichend;

  /// Feste Ausgaben, deren jüngste Abbuchung im Haushaltsbuch vom Plan
  /// abweicht; `null`, solange sich keine vergleichen lässt.
  final int? ausgabenAbweichend;

  /// Kategorien, die im laufenden Monat über ihrem Budget liegen; `null`,
  /// solange kein Budget festgelegt ist.
  final int? budgetUeber;

  /// Übersicht des Vermögens; `null`, solange keine Position erfasst ist.
  final Vermoegensuebersicht? vermoegen;

  /// Sparziele, deren geplante Rate nicht reicht; `null` ohne Sparziele.
  final int? sparzieleRateZuNiedrig;

  /// Zähler, bei denen die Prognose eine Nachzahlung erwartet; `null` ohne
  /// Zähler. Abgeschlossene zählen nicht mit.
  final int? zaehlerNachzahlung;

  /// Der eine Zähler hinter [zaehlerNachzahlung]; `null` bei keinem und mehreren.
  final Zaehlerstelle? einzigerNachzahler;

  /// Zähler, zu deren vergangenem Abrechnungsjahr die Rechnung fehlt.
  final List<Zaehlerstelle> zaehlerOhneAbrechnung;

  /// Die laufende Summe der Nebenkosten; `null`, solange keine Abrechnung ein
  /// Ergebnis hat und keine nicht lesbar ist.
  final Nebenkostensumme? nebenkosten;

  /// Die Baufinanzierung; `null`, solange sie nicht in der Planung
  /// berücksichtigt wird.
  final Baufinanzierung? baufinanzierung;

  /// Das erwartete Steuerergebnis des gewählten Steuerjahres; `null`, solange
  /// weder Arbeitslohn noch Renten erfasst sind und keine Erklärung einen Stand
  /// hat.
  final Steuerzeile? steuer;

  /// Die Rentenplanung; `null`, solange kein Wunscheinkommen eingetragen ist.
  final Rentenplanung? rente;

  /// Was an Zuschüssen pro Monat zusätzlich möglich ist; `null`, solange kein
  /// Einkommen erfasst ist oder sich die Bewilligungen nicht lesen lassen.
  final double? zuschuesse;

  /// Ob im Monat nichts, aber mindestens eine Leistung mit einem Betrag im Jahr
  /// möglich ist.
  final bool zuschuesseNurJahr;

  /// Monatlicher Saldo im schwächsten Szenario; `null`, solange der
  /// Jahresplan weder Einnahmen noch Ausgaben enthält.
  final double? szenario;

  /// Anzahl der fehlenden wichtigen Versicherungen; `null`, solange kein
  /// Vertrag erfasst oder die Bedarfsliste leer ist.
  final int? versicherungenFehlend;

  /// Eingelesene Buchungen des Kontoimports ohne Kategorie; `null`, solange
  /// die Importliste leer ist.
  final int? importOhneKategorie;

  /// Einmalige Posten, deren Fälligkeit vorbei ist, die noch nicht als bezahlt
  /// abgehakt sind und im Plan zählen – nur solche, die am oder nach dem Tag
  /// fällig waren, an dem die App das Abhaken zum ersten Mal kannte; 0 ohne
  /// solche.
  final int postenUeberfaellig;

  /// Die Checkliste zum Jahreswechsel; `null`, solange sie nicht ansteht: vor
  /// November ihres Jahres und ohne einen einzigen Haken von Hand.
  final Checklistenstand? checkliste;

  /// Die Mehrjahresübersicht; `null`, solange sie nur ein Jahr kennt.
  final Mehrjahresuebersicht? mehrjahre;

  /// Abgeschlossene Jahre, deren Steuer oder Nebenkosten noch vorläufig sind,
  /// nach Jahr aufsteigend.
  final List<VorlaeufigesJahr> vorlaeufig;

  /// Offene Erklärungen aller Steuerjahre, deren Frist vorbei ist und für die
  /// eine Abgabepflicht besteht oder möglich ist; das älteste Jahr zuerst, darin
  /// Person 1 vor Person 2. Leer, solange sie laden oder nicht lesbar sind.
  final List<AbgelaufeneFrist> abgelaufeneFristen;

  /// Je Jahr mit vorläufiger Steuer, wie viele Bescheide da sind und wie viele
  /// es werden sollen. Ein Jahr, das lädt oder sich nicht rechnen lässt, fehlt.
  final Map<int, ({int da, int von})> bescheide;

  /// Die Jahre mit vorläufigen Nebenkosten, deren Ergebnis aus den Abrechnungen
  /// feststeht und nur noch im Jahresblatt zu übernehmen ist. Leer, wenn sich die
  /// Abrechnungen nicht lesen lassen.
  final Set<int> nebenkostenergebnisse;

  /// Noch nichts erfasst: Das Dashboard hätte nur Nullen zu zeigen.
  final bool leer;
}

/// Kennzahlen, Ausgaben nach Kategorie und Hinweise aus allen Modulen.
final dashboardProvider = Provider<AsyncValue<DashboardDaten>>((ref) {
  final plan = ref.watch(jahresplanProvider);
  final einnahmen = ref.watch(postenuebersichtProvider(Postenart.einnahme));
  final ausgaben = ref.watch(postenuebersichtProvider(Postenart.ausgabe));
  final vertraege = ref.watch(vertragsuebersichtProvider);
  final kredite = ref.watch(kredituebersichtProvider);
  final termine = ref.watch(terminlisteProvider);
  final buchungen = ref.watch(buchungenProvider);
  final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben));
  final einstellungen = ref.watch(einstellungenProvider);
  final budget = ref.watch(budgetvergleichProvider(monatsanfang(ref.watch(stichtagProvider))));
  final vermoegen = ref.watch(vermoegensuebersichtProvider);
  final sparziele = ref.watch(sparzieluebersichtProvider);
  final zaehler = ref.watch(zaehleruebersichtProvider);
  final nebenkosten = ref.watch(laufendeNebenkostenProvider);
  final baufinanzierung = ref.watch(baufinanzierungProvider);
  final mehrjahre = ref.watch(mehrjahresuebersichtProvider);
  final zuUebernehmen = ref.watch(nebenkostenZuUebernehmenProvider);
  final checkliste = ref.watch(checklistenstandProvider);
  final stichtag = ref.watch(stichtagProvider);
  // Steuererklärungen, Rentenplanung und Zuschüsse halten das Dashboard nicht auf.
  final steuerjahr = ref.watch(steuerjahrProvider);
  final steuer =
      steuerjahr == null ? null : ref.watch(erklaerungsjahrProvider(steuerjahr)).value;
  final offeneErklaerungen = ref.watch(offeneErklaerungenProvider).value?.offen;
  final rente = ref.watch(rentenuebersichtProvider).value?.planung;
  final zuschussuebersicht = ref.watch(zuschussuebersichtProvider).value;
  // Ohne Einkommen oder ohne die Bewilligungen sagt die Prüfung hier nichts aus.
  final zuschuesse = zuschussuebersicht != null &&
          zuschussuebersicht.pruefung.hatEinkommen &&
          !zuschussuebersicht.bewilligungenUnlesbar
      ? zuschussuebersicht.pruefung
      : null;
  final szenarien = ref.watch(szenarienuebersichtProvider).value;
  final versicherungen = ref.watch(versicherungsuebersichtProvider).value;
  final importOhneKategorie = ref.watch(importOhneKategorieProvider);
  final einnahmenAbweichend = ref.watch(einnahmenAbweichendProvider);
  final ausgabenAbweichend = ref.watch(ausgabenAbweichendProvider);
  final postenUeberfaellig = ref.watch(ueberfaelligePostenZaehlungProvider);

  // Auf die Terminliste wartet die Startseite nicht – siehe termineDringend.
  for (final quelle in <AsyncValue<Object?>>[
    plan, einnahmen, ausgaben, vertraege, kredite, buchungen, kategorien, einstellungen,
    budget, vermoegen, sparziele, zaehler, nebenkosten, baufinanzierung, mehrjahre,
    postenUeberfaellig,
  ]) {
    if (quelle.hasError) return AsyncError(quelle.error!, quelle.stackTrace!);
    if (!quelle.hasValue) return const AsyncLoading();
  }
  if (checkliste == null) return const AsyncLoading();
  // Ein Fehler hier nimmt der Startseite nur den genaueren Text einer Zeile.
  if (zuUebernehmen.isLoading) return const AsyncLoading();

  String einstellung(Einstellung e) => einstellungen.requireValue[e.schluessel] ?? e.vorgabe!;
  final alleKredite = kredite.requireValue;
  final laufendeZaehler = [
    for (final z in zaehler.requireValue)
      if (!z.istAbgeschlossen) z,
  ];
  final nachzahler = [
    for (final z in laufendeZaehler)
      if (z.stand.status == Zaehlerstatus.nachzahlung) z,
  ];
  final nebenkostensumme = nebenkosten.requireValue;
  final geteilt = alleKredite.any((k) => k.zeile.anteilPerson1 > 0 && k.zeile.anteilPerson1 < 1);
  // Der Jahreswechsel steht ab November an – oder sobald jemand damit begonnen hat. Was
  // die App selbst erkennt, zählt dafür nicht: Sonst erschiene die Zeile mitten im Jahr.
  final jahreswechselSteht = checkliste.anzahlVonHand > 0 ||
      !stichtag.isBefore(DateTime.utc(checkliste.jahr, 11));
  // Die Jahre liest die Mehrjahresübersicht schon; sie ist oben abgewartet.
  final archiv = ref.watch(archivjahreProvider).value ?? const <JahrZeile>[];

  return AsyncData(DashboardDaten(
    plan: plan.requireValue,
    kennzahlen: berechneDashboardKennzahlen(
      plan: plan.requireValue,
      kredite: [
        for (final k in alleKredite)
          (
            kreditsumme: k.zeile.kreditsumme,
            restschuld: k.stand.restschuldIst,
            zinsenImPlanjahr: k.stand.zinsenImPlanjahr,
          ),
      ],
      sparziel: double.tryParse(einstellung(Einstellung.sparzielMonat)) ?? 0,
    ),
    ausgaben: berechneAusgabenNachKategorie(
      kategorien: kategorien.requireValue,
      ausgaben: [
        for (final p in ausgaben.requireValue)
          if (p.status == Postenstatus.aktiv)
            (kategorie: p.posten.kategorie, monatlich: p.monatlichAmStichtag),
      ],
      // Verträge nach Monaten: vom Monat ihres Beginns bis zum Monat ihres
      // Endes, wie im Budget.
      vertraege: [
        for (final v in vertraege.requireValue)
          (kategorie: v.vertrag.kategorie, monatlich: v.lauf.monatlichImMonat(stichtag)),
      ],
      kreditraten: alleKredite
          .where((k) => k.stand.status == KreditStatus.laeuft)
          .fold(0, (summe, k) => summe + k.stand.monatsrate),
    ),
    hinweise: zaehleHinweise(
      fristen: [for (final v in vertraege.requireValue) v.fristen.hinweis],
      zahlungschecks: [for (final v in vertraege.requireValue) v.zahlungen.check],
      zahlungsstatus: [for (final k in alleKredite) k.stand.zahlungsstatus],
      // Die Startseite zeigt die Zahl nicht mehr. Sie bleibt für den Abgleich;
      // die Karte „Nächste Termine“ liest die Liste selbst und wartet für sich.
      termineDringend: termine.value?.dringend ?? 0,
    ),
    warnfristTage: int.tryParse(einstellung(Einstellung.warnfristTage)) ?? 60,
    kreditAusgleich: geteilt
        ? alleKredite.fold<double>(0, (summe, k) => summe + k.aufteilung.ausgleich1)
        : null,
    einnahmenAbweichend: einnahmenAbweichend,
    ausgabenAbweichend: ausgabenAbweichend,
    budgetUeber: budget.requireValue.hatBudget ? budget.requireValue.ueberBudget : null,
    vermoegen: vermoegen.requireValue.gesamt == 0 ? null : vermoegen.requireValue,
    sparzieleRateZuNiedrig: sparziele.requireValue.ziele.isEmpty
        ? null
        : sparziele.requireValue.plan.rateZuNiedrig,
    zaehlerNachzahlung: laufendeZaehler.isEmpty ? null : nachzahler.length,
    einzigerNachzahler: nachzahler.length == 1 ? _stelle(nachzahler.single) : null,
    zaehlerOhneAbrechnung: [
      for (final z in ohneJahresabrechnung(laufendeZaehler)) _stelle(z),
    ],
    nebenkosten: nebenkostensumme == null || summenstatus(nebenkostensumme) == null
        ? null
        : nebenkostensumme,
    baufinanzierung:
        baufinanzierung.requireValue?.darlehen.aktiv ?? false ? baufinanzierung.requireValue : null,
    steuer: steuer == null ? null : _steuerzeile(steuer),
    rente: rente != null && rente.wunscheinkommen > 0 ? rente : null,
    zuschuesse: zuschuesse?.zusaetzlichMoeglich,
    zuschuesseNurJahr: zuschuesse != null &&
        zuschuesse.zusaetzlichMoeglich == 0 &&
        zuschuesse.jahresleistungen.isNotEmpty,
    szenario:
        szenarien == null || szenarien.ohnePlan ? null : szenarien.rechnung.schwaechstes.saldo,
    versicherungenFehlend: versicherungen == null ||
            versicherungen.zeilen.isEmpty ||
            vertraege.requireValue.isEmpty
        ? null
        : versicherungen.check.fehlend,
    importOhneKategorie: importOhneKategorie,
    postenUeberfaellig: postenUeberfaellig.requireValue.anzahl,
    checkliste: jahreswechselSteht ? checkliste : null,
    mehrjahre: mehrjahre.requireValue.vergleichbar ? mehrjahre.requireValue : null,
    vorlaeufig: [
      for (final z in [...archiv]..sort((a, b) => a.jahr.compareTo(b.jahr)))
        if ((z.steuerVorlaeufig ?? false) || (z.nebenkostenVorlaeufig ?? false))
          (
            jahr: z.jahr,
            steuer: z.steuerVorlaeufig ?? false,
            nebenkosten: z.nebenkostenVorlaeufig ?? false,
          ),
    ],
    abgelaufeneFristen: [
      for (final l in offeneErklaerungen ?? const <Erklaerungslage>[])
        if (l.frist case final frist?
            when l.pflicht.lage != Pflichtlage.keinGrund && ueberschritten(frist, stichtag))
          (
            steuerjahr: l.schluessel.steuerjahr,
            name: l.name,
            frist: frist,
            moeglich: l.pflicht.lage == Pflichtlage.moeglich,
          ),
    ],
    bescheide: {
      for (final z in archiv)
        if (z.steuerVorlaeufig ?? false)
          if (ref.watch(erklaerungsjahrProvider(z.jahr)).value?.bescheide case final b?)
            z.jahr: (da: b.eingetragen, von: b.erwartet - b.ohneErklaerung),
    },
    nebenkostenergebnisse: zuUebernehmen.value ?? const {},
    leer: einnahmen.requireValue.isEmpty &&
        ausgaben.requireValue.isEmpty &&
        vertraege.requireValue.isEmpty &&
        alleKredite.isEmpty &&
        buchungen.requireValue.isEmpty,
  ));
});

/// Ob die Hinweise ohne Befund auf der Startseite aufgeklappt sind. Gilt bis
/// zum Neustart der App; gespeichert wird es nicht.
class HinweiseAufgeklappt extends Notifier<bool> {
  @override
  bool build() => false;

  void umschalten() => state = !state;
}

final hinweiseAufgeklapptProvider =
    NotifierProvider<HinweiseAufgeklappt, bool>(HinweiseAufgeklappt.new);
