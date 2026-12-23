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
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/posten/monatswert.dart';
import '../../domain/rente/rentenplanung.dart';
import '../../domain/steuer/steuerschaetzung.dart';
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
import '../steuer/steuer_anbieter.dart';
import '../termine/termine_anbieter.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../vertraege/vertraege_anbieter.dart';
import '../zaehler/nebenkosten_anbieter.dart';
import '../zaehler/zaehler_anbieter.dart';
import '../szenarien/szenarien_anbieter.dart';
import '../versicherungen/versicherungen_anbieter.dart';
import '../zuschuesse/zuschuesse_anbieter.dart';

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

  /// Zähler, bei denen die Prognose eine Nachzahlung erwartet; `null` ohne Zähler.
  final int? zaehlerNachzahlung;

  /// Die geprüfte Nebenkostenabrechnung; `null`, solange sie keine Positionen hat.
  final Nebenkostenergebnis? nebenkosten;

  /// Die Baufinanzierung; `null`, solange sie nicht in der Planung
  /// berücksichtigt wird.
  final Baufinanzierung? baufinanzierung;

  /// Die Steuerschätzung des gewählten Steuerjahres; `null`, solange weder
  /// Arbeitslohn noch Renten erfasst sind.
  final Steuerschaetzung? steuer;

  /// Die Rentenplanung; `null`, solange kein Wunscheinkommen eingetragen ist.
  final Rentenplanung? rente;

  /// Was an Zuschüssen pro Monat zusätzlich möglich ist; `null`, solange kein
  /// Einkommen erfasst ist.
  final double? zuschuesse;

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
  final nebenkosten = ref.watch(nebenkostenProvider);
  final baufinanzierung = ref.watch(baufinanzierungProvider);
  final mehrjahre = ref.watch(mehrjahresuebersichtProvider);
  final checkliste = ref.watch(checklistenstandProvider);
  final stichtag = ref.watch(stichtagProvider);
  // Steuerschätzung, Rentenplanung und Zuschüsse halten das Dashboard nicht auf.
  final steuer = ref.watch(steueruebersichtProvider).value;
  final rente = ref.watch(rentenuebersichtProvider).value?.planung;
  final zuschuesse = ref.watch(zuschussuebersichtProvider).value?.pruefung;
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

  String einstellung(Einstellung e) => einstellungen.requireValue[e.schluessel] ?? e.vorgabe!;
  final alleKredite = kredite.requireValue;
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
    zaehlerNachzahlung: zaehler.requireValue.isEmpty
        ? null
        : zaehler.requireValue
            .where((z) => z.stand.status == Zaehlerstatus.nachzahlung)
            .length,
    nebenkosten: nebenkosten.requireValue.positionen.isEmpty
        ? null
        : nebenkosten.requireValue.ergebnis,
    baufinanzierung:
        baufinanzierung.requireValue?.darlehen.aktiv ?? false ? baufinanzierung.requireValue : null,
    steuer: steuer != null && steuer.hatEinkuenfte ? steuer.schaetzung : null,
    rente: rente != null && rente.wunscheinkommen > 0 ? rente : null,
    zuschuesse:
        zuschuesse != null && zuschuesse.hatEinkommen ? zuschuesse.zusaetzlichMoeglich : null,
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
