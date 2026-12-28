import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/sicherungslauf.dart';
import '../../core/excel/runden.dart' as excel;
import '../../core/format.dart';
import '../../domain/dashboard/dashboard.dart';
import '../../domain/dashboard/hinweisordnung.dart';
import '../../domain/jahresabschluss/jahresblatt.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../../domain/nebenkosten/nebenkostensummen.dart' show Nebenkostensumme;
import '../../domain/nebenkosten/summentexte.dart';
import '../../domain/sicherung/sicherungshinweis.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../../domain/szenarien/szenarien.dart' show saldoKnapp;
import '../baufinanzierung/baufinanzierung_texte.dart';
import '../design/tokens.dart';
import '../einstellungen/sicherungen_dialog.dart';
import '../haushaltsbuch/buchung_dialog.dart';
import '../haushaltsbuch/gegenbuchung_anbieter.dart';
import '../haushaltsbuch/gegenbuchungstexte.dart';
import '../jahresplan/prognose_anbieter.dart';
import '../kredite/kredite_anbieter.dart';
import '../shell/modul.dart';
import '../shell/modulkuerzel.dart';
import '../termine/termine_anbieter.dart';
import '../termine/terminziel.dart' show Nebenkostenziel;
import '../termine/titelhinweis.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../widgets/anteilskarte.dart';
import '../widgets/fokuszeile.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import 'dashboard_anbieter.dart';
import 'terminkarte.dart';

const _monate = [
  'Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
];

/// Höhe der Säulen im Cashflow-Diagramm, wenn die Karten untereinander stehen.
const double _saeulenStandard = 180;

/// Höhe der Zeile mit den Monatsnamen unter den Säulen.
const double _monatszeile = 16;

/// Höhe der Säulen neben „Bestand und Schulden“ mit [zeilen] Zeilen: Mit ihr
/// ist das Diagramm so hoch wie die Karte daneben; jede Zeile dort macht es
/// 44 Pixel höher (180, 224 oder 268).
double _saeulenhoeheNeben(int zeilen) =>
    zeilen * (Kennzahlzeile.hoehe + Mass.abstand4) -
    (Mass.abstand16 + Mass.abstand8 + _monatszeile);

/// So breit nimmt sich der Leerzustand von selbst: sein Text höchstens 400,
/// dazu der Rand von 2 × 32. Die Terminkarte darunter ist genauso breit.
const double _leerBreite = 464;

/// Ab dieser Breite stehen die Karten der mittleren und unteren Reihe
/// nebeneinander. Darunter fänden die zwölf Säulenpaare neben dem Bestand und
/// die Zeilen mit Kategorie, Balken, Betrag und Anteil in einer halben Breite
/// keinen Platz.
const double _kartenNebeneinander = 820;

/// Ein Eintrag der Karte „Hinweise“: führt in das Modul, das ihn auflöst.
class _Hinweis {
  const _Hinweis({
    required this.text,
    required this.typ,
    required this.status,
    required this.modul,
    required this.gruppe,
    this.oben = false,
    this.kontoimport = false,
    this.sicherungen = false,
    this.ausgaben = false,
    this.steuerjahr,
    this.nebenkostenziel,
    this.umbrechen = false,
  });

  final String text;
  final StatusTyp typ;
  final String status;
  final Modul modul;

  /// Ob der Hinweis etwas von dir braucht oder die Lage beschreibt.
  final Hinweisgruppe gruppe;

  /// Steht mit einem Befund vor allen anderen seiner Gruppe.
  final bool oben;

  /// Führt im Haushaltsbuch direkt in die Ansicht „Kontoimport“.
  final bool kontoimport;

  /// Öffnet über dem Dashboard den Dialog „Sicherungen“.
  final bool sicherungen;

  /// Führt in „Einnahmen & Ausgaben“ direkt in den Reiter „Ausgaben“.
  final bool ausgaben;

  /// Führt ins Modul „Steuer“ und stellt dort dieses Steuerjahr ein.
  final int? steuerjahr;

  /// Führt in „Zähler & Nebenkosten“ an diese Stelle.
  final Nebenkostenziel? nebenkostenziel;

  /// Der Text bricht neben einem langen Chip um, statt mit „…“ zu enden.
  final bool umbrechen;
}

/// Der eine Zähler [stelle], ohne ihn der Bereich „Zähler“ mit allen Wohnungen.
Nebenkostenziel _zuZaehler(Zaehlerstelle? stelle) => (
      nebenkosten: false,
      objektId: stelle?.wohnungId,
      abrechnungId: null,
      zaehlerId: stelle?.zaehlerId,
    );

/// Die eine Abrechnung hinter der Summe, sonst die Liste mit allen Wohnungen.
Nebenkostenziel _zuAbrechnung(Nebenkostensumme s) {
  final einzige = s.gesamt == 1 ? s.abrechnungen.firstOrNull : null;
  return (
    nebenkosten: true,
    objektId: einzige?.wohnungId,
    abrechnungId: einzige?.id,
    zaehlerId: null,
  );
}

String _anzahl(int n, String einzahl, String mehrzahl) => n == 1 ? '1 $einzahl' : '$n $mehrzahl';

/// Was vor dem Ergebnis der Steuer steht: woher der Betrag kommt.
String _steuertext(Steuerzeile s) => switch (s.quelle) {
      Steuerquelle.keineErklaerung => 'Steuer ${s.steuerjahr}',
      Steuerquelle.bescheid => 'Steuer ${s.steuerjahr}: Ergebnis laut Bescheid',
      Steuerquelle.teilweiseBescheid => 'Steuer ${s.steuerjahr}: Ergebnis mit ${s.bescheide} von '
          '${s.erklaerungen} Bescheiden',
      Steuerquelle.abgabe => 'Steuer ${s.steuerjahr}: Schätzung vom Tag der Abgabe',
      Steuerquelle.vorlaeufigerLohn =>
        'Steuer ${s.steuerjahr}: Schätzung mit vorläufigem Lohn',
      Steuerquelle.schaetzung => 'Steuer ${s.steuerjahr}: Ergebnis der Schätzung',
    };

/// Neutral, wo nichts mehr zu tun ist – um eine Nachzahlung laut Bescheid
/// kümmert sich der Termin – oder der Betrag noch auf vorläufigem Lohn beruht.
StatusTyp _steuertyp(Steuerzeile s) => switch (s.quelle) {
      Steuerquelle.keineErklaerung ||
      Steuerquelle.bescheid ||
      Steuerquelle.vorlaeufigerLohn =>
        StatusTyp.neutral,
      Steuerquelle.teilweiseBescheid ||
      Steuerquelle.abgabe ||
      Steuerquelle.schaetzung =>
        s.ergebnis < 0 ? StatusTyp.warnung : StatusTyp.positiv,
    };

/// Die Stufe der Ordnung zur Farbe eines Chips.
Hinweisstufe _stufe(StatusTyp typ) => switch (typ) {
      StatusTyp.kritisch => Hinweisstufe.kritisch,
      StatusTyp.warnung => Hinweisstufe.warnung,
      StatusTyp.info => Hinweisstufe.info,
      StatusTyp.positiv => Hinweisstufe.positiv,
      StatusTyp.neutral => Hinweisstufe.neutral,
    };

/// Startseite nach dem Figma-Screen „Dashboard“: Kennzahlen des Planjahres,
/// Cashflow, Bestand und Schulden, Ausgaben nach Kategorie, die nächsten
/// Termine und Hinweise aus den Modulen.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({
    super.key,
    required this.onModulOeffnen,
    required this.onKontoimportOeffnen,
    required this.onAusgabenOeffnen,
    required this.onSteuerOeffnen,
    this.onBewilligungenOeffnen,
    this.onNebenkostenOeffnen,
  });

  /// Wechselt in das Modul, auf das ein Hinweis verweist.
  final ValueChanged<Modul> onModulOeffnen;

  /// Öffnet das Haushaltsbuch in der Ansicht „Kontoimport“.
  final VoidCallback onKontoimportOeffnen;

  /// Öffnet „Einnahmen & Ausgaben“ mit dem Reiter „Ausgaben“.
  final VoidCallback onAusgabenOeffnen;

  /// Öffnet das Modul „Steuer“ mit diesem Steuerjahr.
  final ValueChanged<int> onSteuerOeffnen;

  /// Öffnet „Zuschüsse“ an der Karte „Bewilligte Leistungen“; ohne öffnet
  /// [onModulOeffnen] das Modul am Anfang.
  final VoidCallback? onBewilligungenOeffnen;

  /// Öffnet „Zähler & Nebenkosten“ an einer Abrechnung, einem Zähler oder im
  /// passenden Bereich; ohne öffnet [onModulOeffnen] das Modul am Anfang.
  final ValueChanged<Nebenkostenziel>? onNebenkostenOeffnen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(dashboardProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Das Dashboard konnte nicht berechnet werden: $fehler')),
          data: (daten) => _inhalt(context, ref, daten),
        );
  }

  Widget _inhalt(BuildContext context, WidgetRef ref, DashboardDaten daten) {
    final stichtag = ref.watch(stichtagProvider);
    final k = daten.kennzahlen;

    void buchungErfassen() => showDialog<void>(
          context: context,
          builder: (_) => BuchungDialog(vorgabeDatum: stichtag),
        );

    final termine = Terminkarte(
      onModulOeffnen: onModulOeffnen,
      onAusgabenOeffnen: onAusgabenOeffnen,
      onSteuerOeffnen: onSteuerOeffnen,
      onBewilligungenOeffnen: onBewilligungenOeffnen,
      onNebenkostenOeffnen: onNebenkostenOeffnen,
    );

    final kopf = Modulkuerzel(
      onNeu: buchungErfassen,
      child: Modulkopf(
        titel: 'Dashboard',
        untertitel: 'Stichtag ${datumText(stichtag)} · Planjahr ${daten.plan.jahr}',
        aktionen: [
          FilledButton.icon(
            onPressed: buchungErfassen,
            icon: const Icon(Icons.add, size: 20),
            label: const Text('Buchung erfassen'),
          ),
        ],
      ),
    );

    if (daten.leer) {
      final leer = Leerzustand(
        icon: Icons.dashboard_outlined,
        titel: 'Noch keine Daten',
        erklaerung: 'Trage zuerst deine Einnahmen und Ausgaben ein. Daraus entstehen '
            'Jahresplan, Kennzahlen und Hinweise.',
        aktion: 'Einnahmen & Ausgaben erfassen',
        onAktion: () => onModulOeffnen(Modul.posten),
      );
      // Die Karte steht hier nur, wenn es schon Termine gibt; lädt die Liste
      // oder hat sie einen Fehler, bleibt die Seite wie ohne Termine.
      final mitTerminen = switch (ref.watch(terminlisteProvider)) {
        AsyncData(:final value) => value.termine.isNotEmpty,
        _ => false,
      };
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            kopf,
            const SizedBox(height: Mass.abstand24),
            Align(
              alignment: Alignment.topCenter,
              child: mitTerminen
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: _leerBreite),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [leer, const SizedBox(height: Mass.abstand24), termine],
                      ),
                    )
                  : leer,
            ),
          ],
        ),
      );
    }

    // Hinweise und Prognose beobachten ihre Anbieter hier im Aufbau, nicht erst
    // im Layout ihrer Reihe.
    final hinweise = _Hinweiskarte(
      hinweise: ordneHinweise(
        _hinweise(
          daten,
          ref.watch(personennamenProvider),
          stichtag,
          zweitordner: ref.watch(zweitordnerstandProvider),
          beschaedigt: ref.watch(sicherungslaufProvider.select((s) => s.beschaedigt)),
          jahresendstand: ref.watch(jahresendstandProvider),
          // Beim Laden und bei einem Fehler fehlt die Zeile.
          uebertraegeOffen: ref.watch(offeneUebertraegeProvider).value?.eintraege,
        ),
        (h) => (gruppe: h.gruppe, stufe: _stufe(h.typ), oben: h.oben),
      ),
      onTap: (h) {
        final zuNebenkosten = onNebenkostenOeffnen;
        if (h.sicherungen) {
          zeigeSicherungenDialog(context);
        } else if (h.kontoimport) {
          onKontoimportOeffnen();
        } else if (h.ausgaben) {
          onAusgabenOeffnen();
        } else if (h.steuerjahr case final jahr?) {
          onSteuerOeffnen(jahr);
        } else if (h.nebenkostenziel case final ziel? when zuNebenkosten != null) {
          zuNebenkosten(ziel);
        } else {
          onModulOeffnen(h.modul);
        }
      },
    );
    // Dieselbe Zahl wie im Jahresplan; sie hält die Startseite nicht auf. Lädt
    // sie oder hat sie einen Fehler, fehlt die Zeile.
    final prognose = switch (ref.watch(kontostandprognoseProvider)) {
      final w when w.hasError => null,
      final w => w.value?.last,
    };
    final netto = daten.vermoegen?.netto;
    final bestand = _Bestandkarte(kennzahlen: k, nettovermoegen: netto, prognose: prognose);
    final zeilen = _Bestandkarte.zeilenzahl(netto: netto, prognose: prognose);
    final anteile = Anteilskarte(
      titel: 'Monatliche Ausgaben nach Kategorie',
      leerText: 'Noch keine laufenden Ausgaben.',
      zeilen: [
        for (final k in daten.ausgaben.kategorien) (name: k.kategorie, betrag: k.gesamt),
        (name: 'Kreditraten', betrag: daten.ausgaben.kreditraten),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          kopf,
          const SizedBox(height: Mass.abstand24),
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                (
                  'Ø Einnahmen pro Monat',
                  euro(k.einnahmenMonat),
                  'Planjahr, inkl. Sonderzahlungen',
                ),
                ('Ø Ausgaben pro Monat', euro(k.ausgabenMonat), 'Laufende Ausgaben und Verträge'),
                (
                  'Frei verfügbar pro Monat',
                  euro(k.freiMonat),
                  switch (k.sparzielErreicht) {
                    null => 'nach Ausgaben und Kreditraten',
                    true => 'Sparziel ${euroGanz(k.sparziel)} erreicht',
                    false => 'Sparziel ${euroGanz(k.sparziel)} verfehlt',
                  },
                ),
                (
                  'Sparquote',
                  prozent(k.sparquote, nachkommastellen: 1),
                  'Anteil frei verfügbar am Einkommen',
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          // Eine Grenze für beide unteren Reihen: Sie wechseln immer gemeinsam.
          LayoutBuilder(
            builder: (context, platz) {
              if (platz.maxWidth < _kartenNebeneinander) {
                // Schmal kommt zuerst, was ansteht: Termine und Hinweise.
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    termine,
                    const SizedBox(height: Mass.abstand24),
                    hinweise,
                    const SizedBox(height: Mass.abstand24),
                    _Cashflowkarte(plan: daten.plan, saeulenhoehe: _saeulenStandard),
                    const SizedBox(height: Mass.abstand24),
                    bestand,
                    const SizedBox(height: Mass.abstand24),
                    anteile,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Cashflowkarte(
                          plan: daten.plan,
                          saeulenhoehe: _saeulenhoeheNeben(zeilen),
                        ),
                      ),
                      const SizedBox(width: Mass.abstand16),
                      SizedBox(width: 360, child: bestand),
                    ],
                  ),
                  const SizedBox(height: Mass.abstand24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: anteile),
                      const SizedBox(width: Mass.abstand16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [termine, const SizedBox(height: Mass.abstand16), hinweise],
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Die Hinweiszähler der Mappe, jeder mit dem Modul, das ihn auflöst, und
  /// seiner Gruppe: „Zu erledigen“, was eine Frist hat oder etwas von dir
  /// braucht, „Lage“, wie es steht.
  ///
  /// Dazu die Sicherung im zweiten Ordner – nur, wenn einer gewählt ist – und
  /// Schäden, die die Prüfung vor dem Sichern gefunden hat. Die Hinweise
  /// entstehen in fester Reihenfolge und werden danach geordnet; der Stand zum
  /// 31.12. steht, solange er fehlt oder ungeprüft ist, ganz oben – er hat eine
  /// Frist, die anderen nicht.
  List<_Hinweis> _hinweise(
    DashboardDaten daten,
    (String, String) personen,
    DateTime stichtag, {
    required Zweitordnerstand? zweitordner,
    required bool beschaedigt,
    required Jahresendstand jahresendstand,
    int? uebertraegeOffen,
  }) {
    final h = daten.hinweise;
    final ausgleich = daten.kreditAusgleich;
    final einnahmen = daten.einnahmenAbweichend;
    final ausgaben = daten.ausgabenAbweichend;
    final budgetUeber = daten.budgetUeber;
    final vermoegen = daten.vermoegen;
    final sparziele = daten.sparzieleRateZuNiedrig;
    final zaehler = daten.zaehlerNachzahlung;
    final nebenkosten = daten.nebenkosten;
    final bau = daten.baufinanzierung;
    final steuer = daten.steuer;
    final rente = daten.rente;
    final zuschuesse = daten.zuschuesse;
    final szenario = daten.szenario;
    final versicherungen = daten.versicherungenFehlend;
    final importOffen = daten.importOhneKategorie;
    final postenUeberfaellig = daten.postenUeberfaellig;
    final checkliste = daten.checkliste;
    final mehrjahre = daten.mehrjahre;
    final (person1, person2) = personen;
    final planjahr = jahresendstand.planjahr;
    return [
      if (jahresendstand.lage == Jahresendlage.festhalten && planjahr != null)
        _Hinweis(
          text: 'Jahresende: Stand zum ${datumText(jahresende(planjahr))} festhalten',
          typ: StatusTyp.warnung,
          status: 'offen',
          modul: Modul.vermoegen,
          gruppe: Hinweisgruppe.zuErledigen,
          oben: true,
        ),
      if (jahresendstand.lage == Jahresendlage.pruefen)
        const _Hinweis(
          text: 'Jahresende: automatisch festgehaltenen Stand prüfen',
          typ: StatusTyp.warnung,
          status: 'prüfen',
          modul: Modul.vermoegen,
          gruppe: Hinweisgruppe.zuErledigen,
          oben: true,
        ),
      _Hinweis(
        text: 'Kündigungsfristen in den nächsten ${daten.warnfristTage} Tagen',
        typ: h.kuendigungsfristen == 0 ? StatusTyp.positiv : StatusTyp.warnung,
        status: h.kuendigungsfristen == 0
            ? 'keine'
            : _anzahl(h.kuendigungsfristen, 'Vertrag', 'Verträge'),
        modul: Modul.vertraege,
        gruppe: Hinweisgruppe.zuErledigen,
      ),
      _Hinweis(
        text: 'Verträge: Zahlung überfällig oder abweichend',
        typ: h.zahlungenVertraege == 0 ? StatusTyp.positiv : StatusTyp.kritisch,
        status: h.zahlungenVertraege == 0
            ? 'in Ordnung'
            : _anzahl(h.zahlungenVertraege, 'Vertrag', 'Verträge'),
        modul: Modul.vertraege,
        gruppe: Hinweisgruppe.zuErledigen,
      ),
      _Hinweis(
        text: 'Kredite: fehlende Raten',
        typ: h.zahlungenKredite == 0 ? StatusTyp.positiv : StatusTyp.kritisch,
        status:
            h.zahlungenKredite == 0
                ? 'plangemäß'
                : _anzahl(h.zahlungenKredite, 'Kredit', 'Kredite'),
        modul: Modul.kredite,
        gruppe: Hinweisgruppe.zuErledigen,
      ),
      // Ohne überfälligen Posten fehlt die Zeile; eine grüne Fassung gibt es nicht.
      if (postenUeberfaellig > 0)
        _Hinweis(
          text: 'Einmalige Posten: überfällig',
          typ: StatusTyp.warnung,
          status: _anzahl(postenUeberfaellig, 'Posten', 'Posten'),
          modul: Modul.jahresplan,
          gruppe: Hinweisgruppe.zuErledigen,
        ),
      if (daten.zaehlerOhneAbrechnung case final fehlend when fehlend.isNotEmpty)
        _Hinweis(
          text: 'Zähler: Jahresabrechnung fehlt',
          typ: StatusTyp.warnung,
          status: '${fehlend.length} Zähler',
          modul: Modul.zaehler,
          gruppe: Hinweisgruppe.zuErledigen,
          nebenkostenziel: _zuZaehler(fehlend.length == 1 ? fehlend.single : null),
        ),
      for (final f in daten.abgelaufeneFristen)
        _Hinweis(
          text: 'Steuererklärung ${f.steuerjahr}${f.name == null ? '' : ' von ${f.name}'}: '
              '${f.moeglich ? 'Abgabepflicht prüfen' : 'Frist abgelaufen'}',
          typ: f.moeglich ? StatusTyp.warnung : StatusTyp.kritisch,
          status: 'Frist war ${datumText(f.frist)}',
          modul: Modul.steuer,
          gruppe: Hinweisgruppe.zuErledigen,
          steuerjahr: f.steuerjahr,
        ),
      if (einnahmen != null)
        _Hinweis(
          text: 'Einnahmen: Eingang weicht vom Plan ab',
          typ: einnahmen == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: einnahmen == 0 ? 'keine' : _anzahl(einnahmen, 'Einnahme', 'Einnahmen'),
          modul: Modul.posten,
          gruppe: Hinweisgruppe.zuErledigen,
        ),
      if (ausgaben != null)
        _Hinweis(
          text: 'Ausgaben: Abbuchung weicht vom Plan ab',
          typ: ausgaben == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: ausgaben == 0 ? 'keine' : _anzahl(ausgaben, 'Ausgabe', 'Ausgaben'),
          modul: Modul.posten,
          gruppe: Hinweisgruppe.zuErledigen,
          ausgaben: true,
        ),
      if (budgetUeber != null)
        _Hinweis(
          text: 'Budget ${monatLang(stichtag)}: Kategorien über Budget',
          typ: budgetUeber == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: budgetUeber == 0 ? 'keine' : _anzahl(budgetUeber, 'Kategorie', 'Kategorien'),
          modul: Modul.budget,
          gruppe: Hinweisgruppe.zuErledigen,
        ),
      if (vermoegen != null)
        _Hinweis(
          text: 'Notgroschen: Ziel ${zahlKurz(vermoegen.notgroschenMonate)} Monatsausgaben',
          typ: vermoegen.notgroschenErreicht ? StatusTyp.positiv : StatusTyp.warnung,
          status: 'reicht ${zahlKurz(excel.round(vermoegen.reichweiteMonate, 1))} Monate',
          modul: Modul.vermoegen,
          gruppe: Hinweisgruppe.lage,
        ),
      if (sparziele != null)
        _Hinweis(
          text: 'Sparziele: Rate zu niedrig',
          typ: sparziele == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: sparziele == 0 ? 'keine' : _anzahl(sparziele, 'Sparziel', 'Sparziele'),
          modul: Modul.vermoegen,
          gruppe: Hinweisgruppe.lage,
        ),
      if (zaehler != null)
        _Hinweis(
          text: 'Zähler: Nachzahlung erwartet',
          typ: zaehler == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: zaehler == 0 ? 'keine' : '$zaehler Zähler',
          modul: Modul.zaehler,
          gruppe: Hinweisgruppe.lage,
          nebenkostenziel: _zuZaehler(daten.einzigerNachzahler),
        ),
      if (nebenkosten != null)
        if (summenstatus(nebenkosten) case final status?)
          _Hinweis(
            text: summentitel(nebenkosten),
            typ: summeWarnt(nebenkosten) ? StatusTyp.warnung : StatusTyp.positiv,
            status: status,
            modul: Modul.zaehler,
            gruppe: Hinweisgruppe.lage,
            nebenkostenziel: _zuAbrechnung(nebenkosten),
            umbrechen: true,
          ),
      if (bau != null)
        _Hinweis(
          text: 'Baufinanzierung: Ende der Zinsbindung',
          typ: zinsbindungTyp(bau),
          status: zinsbindungEndetText(bau),
          modul: Modul.baufinanzierung,
          gruppe: Hinweisgruppe.zuErledigen,
        ),
      if (steuer != null)
        _Hinweis(
          text: _steuertext(steuer),
          typ: _steuertyp(steuer),
          status: steuer.quelle == Steuerquelle.keineErklaerung
              ? 'keine Erklärung'
              : '${steuer.ergebnis < 0 ? 'Nachzahlung' : 'Erstattung'} '
                  '${euro(steuer.ergebnis.abs())}',
          modul: Modul.steuer,
          gruppe: Hinweisgruppe.lage,
        ),
      // Rentenlücke des Haushalts (Dashboard!G80).
      if (rente != null)
        _Hinweis(
          text: 'Rente: Versorgungslücke pro Monat',
          typ: rente.luecke > 0 ? StatusTyp.warnung : StatusTyp.positiv,
          status: rente.luecke > 0 ? euro(rente.luecke) : 'keine',
          modul: Modul.rente,
          gruppe: Hinweisgruppe.lage,
        ),
      // Was an Zuschüssen zusätzlich möglich ist (Dashboard!G81).
      if (zuschuesse != null)
        _Hinweis(
          text: 'Zuschüsse: zusätzlich möglich pro Monat',
          typ: zuschuesse > 0 || daten.zuschuesseNurJahr ? StatusTyp.info : StatusTyp.neutral,
          status: zuschuesse > 0
              ? euro(zuschuesse)
              : daten.zuschuesseNurJahr
                  ? 'nur als Jahresbetrag'
                  : 'nichts',
          modul: Modul.zuschuesse,
          gruppe: Hinweisgruppe.lage,
        ),
      // Saldo im schwächsten Szenario (Dashboard!G86).
      if (szenario != null)
        _Hinweis(
          text: 'Szenarien: Saldo pro Monat im schwächsten Fall',
          typ: szenario < 0
              ? StatusTyp.kritisch
              : szenario < saldoKnapp
                  ? StatusTyp.warnung
                  : StatusTyp.positiv,
          status: euro(szenario),
          modul: Modul.szenarien,
          gruppe: Hinweisgruppe.lage,
        ),
      // Fehlende wichtige Versicherungen (Dashboard!G85).
      if (versicherungen != null)
        _Hinweis(
          text: 'Versicherungscheck: wichtige fehlen',
          typ: versicherungen == 0 ? StatusTyp.positiv : StatusTyp.kritisch,
          status: versicherungen == 0
              ? 'keine'
              : _anzahl(versicherungen, 'Versicherung', 'Versicherungen'),
          modul: Modul.versicherungscheck,
          gruppe: Hinweisgruppe.lage,
        ),
      // Offene Überträge zwischen den eigenen Konten; ohne zwei Konten mit
      // Anfangsstand ist keiner offen.
      if (uebertraegeOffen != null && uebertraegeOffen >= 1)
        _Hinweis(
          text: 'Kontoimport: Überträge zwischen Konten offen',
          typ: StatusTyp.warnung,
          status: uebertraegeChip(uebertraegeOffen),
          modul: Modul.haushaltsbuch,
          gruppe: Hinweisgruppe.zuErledigen,
          kontoimport: true,
        ),
      // Eingelesene Buchungen ohne Kategorie (Dashboard!G87).
      if (importOffen != null)
        _Hinweis(
          text: 'Kontoimport: Buchungen ohne Kategorie',
          typ: importOffen == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: importOffen == 0 ? 'keine' : _anzahl(importOffen, 'Buchung', 'Buchungen'),
          modul: Modul.haushaltsbuch,
          gruppe: Hinweisgruppe.zuErledigen,
          kontoimport: true,
        ),
      if (zweitordner != null)
        _Hinweis(
          text: 'Sicherung im zweiten Ordner',
          typ: zweitordner.ueberfaellig ? StatusTyp.warnung : StatusTyp.positiv,
          status: alterText(zweitordner.tage),
          modul: Modul.einstellungen,
          gruppe: Hinweisgruppe.zuErledigen,
          sicherungen: true,
        ),
      if (beschaedigt)
        const _Hinweis(
          text: 'Datenbank: Prüfung meldet Schäden',
          typ: StatusTyp.kritisch,
          status: 'wiederherstellen',
          modul: Modul.einstellungen,
          gruppe: Hinweisgruppe.zuErledigen,
          sicherungen: true,
        ),
      if (checkliste != null)
        _Hinweis(
          text: 'Jahreswechsel ${checkliste.jahr}/${checkliste.jahr + 1}: Checkliste erledigt',
          typ: checkliste.fortschritt == 1 ? StatusTyp.positiv : StatusTyp.info,
          status: prozent(checkliste.fortschritt),
          modul: Modul.jahresabschluss,
          gruppe: Hinweisgruppe.zuErledigen,
        ),
      // Steuer oder Nebenkosten eines abgeschlossenen Jahres warten auf den Bescheid, die
      // Abrechnung oder darauf, dass ihr Ergebnis ins Jahresblatt kommt.
      for (final v in vorlaeufigHinweise(
        daten.vorlaeufig,
        bescheide: daten.bescheide,
        nebenkostenergebnisse: daten.nebenkostenergebnisse,
      ))
        _Hinweis(
          text: v.text,
          typ: StatusTyp.warnung,
          status: v.status,
          modul: v.steuerjahr == null ? Modul.jahresabschluss : Modul.steuer,
          gruppe: Hinweisgruppe.zuErledigen,
          steuerjahr: v.steuerjahr,
        ),
      if (mehrjahre != null)
        _Hinweis(
          text: 'Nettovermögen: Wachstum pro Jahr ${mehrjahre.zeitraum}',
          typ: mehrjahre.nettoZuwachs < 0 ? StatusTyp.warnung : StatusTyp.positiv,
          status: prozent(mehrjahre.nettoWachstum, nachkommastellen: 1),
          modul: Modul.jahresabschluss,
          gruppe: Hinweisgruppe.lage,
        ),
      // Wie in der Mappe gilt weniger als 1 € Unterschied als ausgeglichen.
      if (ausgleich != null)
        _Hinweis(
          text: 'Kredite: Ausgleich zwischen $person1 und $person2',
          typ: ausgleich.abs() < 1 ? StatusTyp.positiv : StatusTyp.info,
          status: ausgleich.abs() < 1
              ? 'ausgeglichen'
              : '${ausgleich > 0 ? person1 : person2} +${euro(ausgleich.abs())}',
          modul: Modul.kredite,
          gruppe: Hinweisgruppe.lage,
        ),
    ];
  }
}

/// Karte mit Titel; rechts neben dem Titel ist Platz für Legende oder Summe.
class _Karte extends StatelessWidget {
  const _Karte({
    required this.titel,
    this.neben = const [],
    required this.kinder,
    this.abstand = 0,
  });

  final String titel;
  final List<Widget> neben;
  final List<Widget> kinder;

  /// Abstand zwischen Titel und Inhalt.
  final double abstand;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    titel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                ...neben,
              ],
            ),
            SizedBox(height: abstand),
            ...kinder,
          ],
        ),
      ),
    );
  }
}

/// Figma: „Karte · Cashflow“ – Einnahmen und Ausgaben je Monat nach Plan.
class _Cashflowkarte extends StatelessWidget {
  const _Cashflowkarte({required this.plan, required this.saeulenhoehe});

  final Jahresplan plan;

  /// Höhe der Säulen: neben „Bestand und Schulden“ so, dass beide Karten
  /// gleich hoch sind, sonst [_saeulenStandard].
  final double saeulenhoehe;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final hoechster = plan.monate.fold<double>(
      0,
      (max, m) => [max, m.einnahmen, m.ausgabenGesamt].reduce((a, b) => a > b ? a : b),
    );

    Widget legende(Color farbe, String bezeichnung) => Padding(
          padding: const EdgeInsets.only(left: Mass.abstand16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: farbe, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 6),
              Text(bezeichnung, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
            ],
          ),
        );

    Widget saeule(Color farbe, double wert) => Container(
          width: 14,
          height: hoechster <= 0 ? 0 : saeulenhoehe * (wert / hoechster).clamp(0, 1),
          decoration: BoxDecoration(
            color: farbe,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
          ),
        );

    return _Karte(
      titel: 'Cashflow ${plan.jahr} – Plan',
      neben: [
        legende(AppFarben.diagrammEinnahmen, 'Einnahmen'),
        legende(AppFarben.diagrammAusgaben, 'Ausgaben'),
      ],
      abstand: Mass.abstand16,
      kinder: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final (i, m) in plan.monate.indexed)
              Tooltip(
                message: '${monatLang(m.monat)}\n'
                    'Einnahmen ${euro(m.einnahmen)}\n'
                    'Ausgaben ${euro(m.ausgabenGesamt)}',
                child: Column(
                  children: [
                    SizedBox(
                      height: saeulenhoehe,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          saeule(AppFarben.diagrammEinnahmen, m.einnahmen),
                          const SizedBox(width: Mass.abstand4),
                          saeule(AppFarben.diagrammAusgaben, m.ausgabenGesamt),
                        ],
                      ),
                    ),
                    const SizedBox(height: Mass.abstand8),
                    SizedBox(
                      height: _monatszeile,
                      child: Text(
                        _monate[i],
                        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Figma: „Karte · Bestand“ – Kontostand und Kredite auf einen Blick, mit
/// Prognose und Nettovermögen, sobald es sie gibt.
class _Bestandkarte extends StatelessWidget {
  const _Bestandkarte({
    required this.kennzahlen,
    required this.nettovermoegen,
    required this.prognose,
  });

  final DashboardKennzahlen kennzahlen;

  /// Vermögen minus Schulden; `null`, solange kein Vermögen erfasst ist.
  final double? nettovermoegen;

  /// Kontostand am 31.12. laut Prognose aus den Konten; `null` ohne Prognose.
  final double? prognose;

  /// Wie viele Zeilen die Karte hat: 5, 6 oder 7.
  static int zeilenzahl({double? netto, double? prognose}) =>
      5 + (netto == null ? 0 : 1) + (prognose == null ? 0 : 1);

  @override
  Widget build(BuildContext context) {
    final k = kennzahlen;
    final prognose = this.prognose;
    final netto = nettovermoegen;
    // Negative Werte stehen in der normalen Farbe wie die übrigen Zeilen.
    final zeilen = <Widget>[
      Kennzahlzeile(bezeichnung: 'Kontostand 31.12. (Plan)', wert: euro(k.kontostandJahresende)),
      if (prognose != null)
        Tooltip(
          message: 'Aus der Summe deiner Konten gerechnet, wie „Kontostand (Prognose)“ im '
              'Jahresplan',
          child: Kennzahlzeile(bezeichnung: 'Kontostand 31.12. (Prognose)', wert: euro(prognose)),
        ),
      if (netto != null)
        Tooltip(
          message: 'Vermögen minus Schulden, wie im Modul Vermögen',
          child: Kennzahlzeile(bezeichnung: 'Nettovermögen', wert: euro(netto)),
        ),
      Kennzahlzeile(bezeichnung: 'Restschuld Kredite', wert: euro(k.restschuld)),
      Kennzahlzeile(bezeichnung: 'Davon getilgt', wert: prozent(k.getilgt)),
      Kennzahlzeile(bezeichnung: 'Kreditraten pro Monat', wert: euro(k.kreditratenMonat)),
      Kennzahlzeile(bezeichnung: 'Zinsen im Planjahr', wert: euro(k.zinsenImPlanjahr)),
    ];
    return _Karte(
      titel: 'Bestand und Schulden',
      abstand: Mass.abstand4,
      kinder: [
        for (final (i, zeile) in zeilen.indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand4),
          zeile,
        ],
      ],
    );
  }
}

/// Figma: „Karte · Hinweise“ – unter „Zu erledigen“ und „Lage“ die Befunde,
/// das Dringendste zuerst, aus Zeilen des Bausteins „Dashboard/Hinweiszeile“;
/// zuletzt „Dashboard/Zeile in Ordnung“, die die übrigen zusammenfasst und
/// aufklappt.
class _Hinweiskarte extends ConsumerWidget {
  const _Hinweiskarte({required this.hinweise, required this.onTap});

  final GeordneteHinweise<_Hinweis> hinweise;
  final ValueChanged<_Hinweis> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aufgeklappt = ref.watch(hinweiseAufgeklapptProvider);
    final h = hinweise;
    Widget zeile(_Hinweis hinweis) => _Hinweiszeile(hinweis: hinweis, onTap: () => onTap(hinweis));
    return _Karte(
      titel: 'Hinweise',
      kinder: [
        if (h.zuErledigen.isNotEmpty) ...[
          const _Zwischenueberschrift('Zu erledigen'),
          for (final hinweis in h.zuErledigen) zeile(hinweis),
        ],
        if (h.lage.isNotEmpty) ...[
          const _Zwischenueberschrift('Lage'),
          for (final hinweis in h.lage) zeile(hinweis),
        ],
        if (h.inOrdnung.isNotEmpty) ...[
          _InOrdnungZeile(
            text: inOrdnungText(h.inOrdnung.length, mitBefund: h.mitBefund),
            aufgeklappt: aufgeklappt,
            onTap: ref.read(hinweiseAufgeklapptProvider.notifier).umschalten,
          ),
          if (aufgeklappt)
            for (final hinweis in h.inOrdnung) zeile(hinweis),
        ],
        if (!h.mitBefund && h.inOrdnung.isEmpty) const _KeineHinweise(),
      ],
    );
  }
}

/// Figma: „Dashboard/Hinweiszeile“ – Text, Chip und der Pfeil ins Modul.
class _Hinweiszeile extends StatelessWidget {
  const _Hinweiszeile({required this.hinweis, required this.onTap});

  final _Hinweis hinweis;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Fokuszeile(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, grenzen) => Row(
          children: [
            Expanded(
              child: hinweis.umbrechen
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: Mass.abstand8),
                      child: Text(
                        hinweis.text,
                        style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                    )
                  : _Hinweistext(
                      hinweis.text,
                      stil: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                    ),
            ),
            const SizedBox(width: Mass.abstand12),
            // Ein sehr langer Name im Chip lässt dem Text daneben ein Viertel der Zeile.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: grenzen.maxWidth * 0.75),
              child: Titelhinweis(
                titel: hinweis.status,
                stil: text.labelMedium,
                // Der Punkt und die Ränder des Chips.
                platz: (breite) => breite - 32,
                child: StatusChip(typ: hinweis.typ, text: hinweis.status),
              ),
            ),
            const SizedBox(width: Mass.abstand12),
            const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
          ],
        ),
      ),
    );
  }
}

/// Der Text eines Hinweises in einer Zeile. Nur wenn er nicht hineinpasst und
/// mit „…“ endet, steht er ganz im Tooltip – wie in der Karte „Nächste Termine“.
class _Hinweistext extends StatelessWidget {
  const _Hinweistext(this.text, {required this.stil});

  final String text;
  final TextStyle? stil;

  @override
  Widget build(BuildContext context) {
    final zeile = Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
    return LayoutBuilder(builder: (context, grenzen) {
      final maler = TextPainter(
        text: TextSpan(text: text, style: stil),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: grenzen.maxWidth);
      final gekuerzt = maler.didExceedMaxLines;
      maler.dispose();
      if (!gekuerzt) return zeile;
      return Tooltip(
        message: text,
        excludeFromSemantics: true,
        constraints: const BoxConstraints(maxWidth: 420),
        child: zeile,
      );
    });
  }
}

/// Figma: „Dashboard/Zwischenüberschrift“ – „Zu erledigen“ oder „Lage“.
class _Zwischenueberschrift extends StatelessWidget {
  const _Zwischenueberschrift(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final schrift = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.only(bottom: Mass.abstand4),
      child: Text(text, style: schrift.labelLarge?.copyWith(color: AppFarben.textSekundaer)),
    );
  }
}

/// Figma: „Dashboard/Zeile in Ordnung“ – fasst die Hinweise ohne Befund
/// zusammen; ein Klick klappt sie auf und zu. Der Text bleibt, nur das Symbol
/// rechts wechselt.
class _InOrdnungZeile extends StatelessWidget {
  const _InOrdnungZeile({required this.text, required this.aufgeklappt, required this.onTap});

  final String text;
  final bool aufgeklappt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final schrift = Theme.of(context).textTheme;
    // Für Vorlesehilfen eine Schaltfläche, die sagt, ob sie auf- oder
    // zugeklappt ist.
    return Semantics(
      key: const ValueKey('hinweise_in_ordnung'),
      button: true,
      expanded: aufgeklappt,
      child: Fokuszeile(
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: schrift.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
              ),
            ),
            const SizedBox(width: Mass.abstand12),
            Icon(
              aufgeklappt ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: AppFarben.textTertiaer,
            ),
          ],
        ),
      ),
    );
  }
}

/// Steht da, wenn die Karte keine einzige Zeile hätte.
class _KeineHinweise extends StatelessWidget {
  const _KeineHinweise();

  @override
  Widget build(BuildContext context) {
    final schrift = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(minHeight: Fokuszeile.hoehe),
      alignment: Alignment.centerLeft,
      child: Text(
        'Keine Hinweise.',
        style: schrift.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
      ),
    );
  }
}
