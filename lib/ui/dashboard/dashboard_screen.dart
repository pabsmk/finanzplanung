import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/sicherungslauf.dart';
import '../../core/excel/runden.dart' as excel;
import '../../core/format.dart';
import '../../domain/dashboard/dashboard.dart';
import '../../domain/jahresabschluss/jahresblatt.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../../domain/sicherung/sicherungshinweis.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../../domain/szenarien/szenarien.dart' show saldoKnapp;
import '../baufinanzierung/baufinanzierung_texte.dart';
import '../design/tokens.dart';
import '../einstellungen/sicherungen_dialog.dart';
import '../haushaltsbuch/buchung_dialog.dart';
import '../haushaltsbuch/gegenbuchung_anbieter.dart';
import '../haushaltsbuch/gegenbuchungstexte.dart';
import '../kredite/kredite_anbieter.dart';
import '../shell/modul.dart';
import '../shell/modulkuerzel.dart';
import '../vermoegen/vermoegen_anbieter.dart';
import '../widgets/anteilskarte.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import 'dashboard_anbieter.dart';

const _monate = [
  'Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
];

/// Höhe der Säulen im Cashflow-Diagramm; mit ihr sind beide Karten der
/// mittleren Reihe gleich hoch.
const double _saeulenhoehe = 180;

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
    this.kontoimport = false,
    this.sicherungen = false,
    this.ausgaben = false,
  });

  final String text;
  final StatusTyp typ;
  final String status;
  final Modul modul;

  /// Führt im Haushaltsbuch direkt in die Ansicht „Kontoimport“.
  final bool kontoimport;

  /// Öffnet über dem Dashboard den Dialog „Sicherungen“.
  final bool sicherungen;

  /// Führt in „Einnahmen & Ausgaben“ direkt in den Reiter „Ausgaben“.
  final bool ausgaben;
}

String _anzahl(int n, String einzahl, String mehrzahl) => n == 1 ? '1 $einzahl' : '$n $mehrzahl';

/// Startseite nach dem Figma-Screen „Dashboard“: Kennzahlen des Planjahres,
/// Cashflow, Schulden, Ausgaben nach Kategorie und Hinweise aus den Modulen.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({
    super.key,
    required this.onModulOeffnen,
    required this.onKontoimportOeffnen,
    required this.onAusgabenOeffnen,
  });

  /// Wechselt in das Modul, auf das ein Hinweis verweist.
  final ValueChanged<Modul> onModulOeffnen;

  /// Öffnet das Haushaltsbuch in der Ansicht „Kontoimport“.
  final VoidCallback onKontoimportOeffnen;

  /// Öffnet „Einnahmen & Ausgaben“ mit dem Reiter „Ausgaben“.
  final VoidCallback onAusgabenOeffnen;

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

    // Die Hinweise beobachten ihre Anbieter hier im Aufbau, nicht erst im Layout ihrer Reihe.
    final hinweise = daten.leer
        ? null
        : _Hinweiskarte(
            hinweise: _hinweise(
              daten,
              ref.watch(personennamenProvider),
              stichtag,
              zweitordner: ref.watch(zweitordnerstandProvider),
              beschaedigt: ref.watch(sicherungslaufProvider.select((s) => s.beschaedigt)),
              jahresendstand: ref.watch(jahresendstandProvider),
              // Beim Laden und bei einem Fehler fehlt die Zeile.
              uebertraegeOffen: ref.watch(offeneUebertraegeProvider).value?.eintraege,
            ),
            onTap: (h) {
              if (h.sicherungen) {
                zeigeSicherungenDialog(context);
              } else if (h.kontoimport) {
                onKontoimportOeffnen();
              } else if (h.ausgaben) {
                onAusgabenOeffnen();
              } else {
                onModulOeffnen(h.modul);
              }
            },
          );

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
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
          ),
          const SizedBox(height: Mass.abstand24),
          if (daten.leer)
            Align(
              alignment: Alignment.topCenter,
              child: Leerzustand(
                icon: Icons.dashboard_outlined,
                titel: 'Noch keine Daten',
                erklaerung: 'Trage zuerst deine Einnahmen und Ausgaben ein. Daraus entstehen '
                    'Jahresplan, Kennzahlen und Hinweise.',
                aktion: 'Einnahmen & Ausgaben erfassen',
                onAktion: () => onModulOeffnen(Modul.posten),
              ),
            )
          else ...[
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
            LayoutBuilder(
              builder: (context, platz) {
                final cashflow = _Cashflowkarte(plan: daten.plan);
                final bestand = _Bestandkarte(kennzahlen: k);
                if (platz.maxWidth < _kartenNebeneinander) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [cashflow, const SizedBox(height: Mass.abstand24), bestand],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cashflow),
                    const SizedBox(width: Mass.abstand16),
                    SizedBox(width: 360, child: bestand),
                  ],
                );
              },
            ),
            const SizedBox(height: Mass.abstand24),
            LayoutBuilder(
              builder: (context, platz) {
                final anteile = Anteilskarte(
                  titel: 'Monatliche Ausgaben nach Kategorie',
                  leerText: 'Noch keine laufenden Ausgaben.',
                  zeilen: [
                    for (final k in daten.ausgaben.kategorien)
                      (name: k.kategorie, betrag: k.gesamt),
                    (name: 'Kreditraten', betrag: daten.ausgaben.kreditraten),
                  ],
                );
                if (platz.maxWidth < _kartenNebeneinander) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [anteile, const SizedBox(height: Mass.abstand24), hinweise!],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: anteile),
                    const SizedBox(width: Mass.abstand16),
                    Expanded(child: hinweise!),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  /// Die Hinweiszähler der Mappe, jeder mit dem Modul, das ihn auflöst.
  ///
  /// Dazu die Sicherung im zweiten Ordner – nur, wenn einer gewählt ist – und
  /// Schäden, die die Prüfung vor dem Sichern gefunden hat. Ganz oben steht,
  /// solange er fehlt oder ungeprüft ist, der Stand zum 31.12. – er hat eine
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
    final checkliste = daten.checkliste;
    final mehrjahre = daten.mehrjahre;
    final vorlaeufig = vorlaeufigHinweis(daten.vorlaeufig);
    final (person1, person2) = personen;
    final planjahr = jahresendstand.planjahr;
    return [
      if (jahresendstand.lage == Jahresendlage.festhalten && planjahr != null)
        _Hinweis(
          text: 'Jahresende: Stand zum ${datumText(jahresende(planjahr))} festhalten',
          typ: StatusTyp.warnung,
          status: 'offen',
          modul: Modul.vermoegen,
        ),
      if (jahresendstand.lage == Jahresendlage.pruefen)
        const _Hinweis(
          text: 'Jahresende: automatisch festgehaltenen Stand prüfen',
          typ: StatusTyp.warnung,
          status: 'prüfen',
          modul: Modul.vermoegen,
        ),
      _Hinweis(
        text: 'Kündigungsfristen in den nächsten ${daten.warnfristTage} Tagen',
        typ: h.kuendigungsfristen == 0 ? StatusTyp.positiv : StatusTyp.warnung,
        status: h.kuendigungsfristen == 0
            ? 'keine'
            : _anzahl(h.kuendigungsfristen, 'Vertrag', 'Verträge'),
        modul: Modul.vertraege,
      ),
      _Hinweis(
        text: 'Verträge: Zahlung überfällig oder abweichend',
        typ: h.zahlungenVertraege == 0 ? StatusTyp.positiv : StatusTyp.kritisch,
        status: h.zahlungenVertraege == 0
            ? 'in Ordnung'
            : _anzahl(h.zahlungenVertraege, 'Vertrag', 'Verträge'),
        modul: Modul.vertraege,
      ),
      _Hinweis(
        text: 'Kredite: fehlende Raten',
        typ: h.zahlungenKredite == 0 ? StatusTyp.positiv : StatusTyp.kritisch,
        status:
            h.zahlungenKredite == 0
                ? 'plangemäß'
                : _anzahl(h.zahlungenKredite, 'Kredit', 'Kredite'),
        modul: Modul.kredite,
      ),
      _Hinweis(
        text: 'Termine: überfällig oder in den nächsten 30 Tagen',
        typ: h.termineDringend == 0 ? StatusTyp.positiv : StatusTyp.warnung,
        status: h.termineDringend == 0 ? 'keine' : _anzahl(h.termineDringend, 'Termin', 'Termine'),
        modul: Modul.termine,
      ),
      if (einnahmen != null)
        _Hinweis(
          text: 'Einnahmen: Eingang weicht vom Plan ab',
          typ: einnahmen == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: einnahmen == 0 ? 'keine' : _anzahl(einnahmen, 'Einnahme', 'Einnahmen'),
          modul: Modul.posten,
        ),
      if (ausgaben != null)
        _Hinweis(
          text: 'Ausgaben: Abbuchung weicht vom Plan ab',
          typ: ausgaben == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: ausgaben == 0 ? 'keine' : _anzahl(ausgaben, 'Ausgabe', 'Ausgaben'),
          modul: Modul.posten,
          ausgaben: true,
        ),
      if (budgetUeber != null)
        _Hinweis(
          text: 'Budget ${monatLang(stichtag)}: Kategorien über Budget',
          typ: budgetUeber == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: budgetUeber == 0 ? 'keine' : _anzahl(budgetUeber, 'Kategorie', 'Kategorien'),
          modul: Modul.budget,
        ),
      if (vermoegen != null)
        _Hinweis(
          text: 'Notgroschen: Ziel ${zahlKurz(vermoegen.notgroschenMonate)} Monatsausgaben',
          typ: vermoegen.notgroschenErreicht ? StatusTyp.positiv : StatusTyp.warnung,
          status: 'reicht ${zahlKurz(excel.round(vermoegen.reichweiteMonate, 1))} Monate',
          modul: Modul.vermoegen,
        ),
      if (sparziele != null)
        _Hinweis(
          text: 'Sparziele: Rate zu niedrig',
          typ: sparziele == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: sparziele == 0 ? 'keine' : _anzahl(sparziele, 'Sparziel', 'Sparziele'),
          modul: Modul.vermoegen,
        ),
      if (zaehler != null)
        _Hinweis(
          text: 'Zähler: Nachzahlung erwartet',
          typ: zaehler == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: zaehler == 0 ? 'keine' : '$zaehler Zähler',
          modul: Modul.zaehler,
        ),
      if (nebenkosten != null)
        _Hinweis(
          text: 'Nebenkosten'
              '${nebenkosten.eckdaten.bis == null ? '' : ' ${nebenkosten.eckdaten.bis!.year}'}: '
              'Ergebnis der Abrechnung',
          typ: nebenkosten.ergebnis < 0 ? StatusTyp.warnung : StatusTyp.positiv,
          status: '${nebenkosten.ergebnis < 0 ? 'Nachzahlung' : 'Guthaben'} '
              '${euro(nebenkosten.ergebnis.abs())}',
          modul: Modul.zaehler,
        ),
      if (bau != null)
        _Hinweis(
          text: 'Baufinanzierung: Ende der Zinsbindung',
          typ: zinsbindungTyp(bau),
          status: zinsbindungEndetText(bau),
          modul: Modul.baufinanzierung,
        ),
      if (steuer != null)
        _Hinweis(
          text: 'Steuer ${steuer.steuerjahr}: Ergebnis der Schätzung',
          typ: steuer.erstattung < 0 ? StatusTyp.warnung : StatusTyp.positiv,
          status: '${steuer.erstattung < 0 ? 'Nachzahlung' : 'Erstattung'} '
              '${euro(steuer.erstattung.abs())}',
          modul: Modul.steuer,
        ),
      // Rentenlücke des Haushalts (Dashboard!G80).
      if (rente != null)
        _Hinweis(
          text: 'Rente: Versorgungslücke pro Monat',
          typ: rente.luecke > 0 ? StatusTyp.warnung : StatusTyp.positiv,
          status: rente.luecke > 0 ? euro(rente.luecke) : 'keine',
          modul: Modul.rente,
        ),
      // Was an Zuschüssen zusätzlich möglich ist (Dashboard!G81).
      if (zuschuesse != null)
        _Hinweis(
          text: 'Zuschüsse: zusätzlich möglich pro Monat',
          typ: zuschuesse > 0 ? StatusTyp.info : StatusTyp.neutral,
          status: zuschuesse > 0 ? euro(zuschuesse) : 'nichts',
          modul: Modul.zuschuesse,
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
        ),
      // Offene Überträge zwischen den eigenen Konten; ohne zwei Konten mit
      // Anfangsstand ist keiner offen.
      if (uebertraegeOffen != null && uebertraegeOffen >= 1)
        _Hinweis(
          text: 'Kontoimport: Überträge zwischen Konten offen',
          typ: StatusTyp.warnung,
          status: uebertraegeChip(uebertraegeOffen),
          modul: Modul.haushaltsbuch,
          kontoimport: true,
        ),
      // Eingelesene Buchungen ohne Kategorie (Dashboard!G87).
      if (importOffen != null)
        _Hinweis(
          text: 'Kontoimport: Buchungen ohne Kategorie',
          typ: importOffen == 0 ? StatusTyp.positiv : StatusTyp.warnung,
          status: importOffen == 0 ? 'keine' : _anzahl(importOffen, 'Buchung', 'Buchungen'),
          modul: Modul.haushaltsbuch,
          kontoimport: true,
        ),
      if (zweitordner != null)
        _Hinweis(
          text: 'Sicherung im zweiten Ordner',
          typ: zweitordner.ueberfaellig ? StatusTyp.warnung : StatusTyp.positiv,
          status: alterText(zweitordner.tage),
          modul: Modul.einstellungen,
          sicherungen: true,
        ),
      if (beschaedigt)
        const _Hinweis(
          text: 'Datenbank: Prüfung meldet Schäden',
          typ: StatusTyp.kritisch,
          status: 'wiederherstellen',
          modul: Modul.einstellungen,
          sicherungen: true,
        ),
      if (checkliste != null)
        _Hinweis(
          text: 'Jahreswechsel ${checkliste.jahr}/${checkliste.jahr + 1}: Checkliste erledigt',
          typ: checkliste.fortschritt == 1 ? StatusTyp.positiv : StatusTyp.info,
          status: prozent(checkliste.fortschritt),
          modul: Modul.jahresabschluss,
        ),
      // Steuer oder Nebenkosten eines abgeschlossenen Jahres warten auf Bescheid bzw. Abrechnung.
      if (vorlaeufig != null)
        _Hinweis(
          text: vorlaeufig.text,
          typ: StatusTyp.info,
          status: vorlaeufig.status,
          modul: Modul.jahresabschluss,
        ),
      if (mehrjahre != null)
        _Hinweis(
          text: 'Nettovermögen: Wachstum pro Jahr ${mehrjahre.zeitraum}',
          typ: mehrjahre.nettoZuwachs < 0 ? StatusTyp.warnung : StatusTyp.positiv,
          status: prozent(mehrjahre.nettoWachstum, nachkommastellen: 1),
          modul: Modul.jahresabschluss,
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
  const _Cashflowkarte({required this.plan});

  final Jahresplan plan;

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
          height: hoechster <= 0 ? 0 : _saeulenhoehe * (wert / hoechster).clamp(0, 1),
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
                      height: _saeulenhoehe,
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
                      height: 16,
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

/// Figma: „Karte · Bestand“ – Kontostand und Kredite auf einen Blick.
class _Bestandkarte extends StatelessWidget {
  const _Bestandkarte({required this.kennzahlen});

  final DashboardKennzahlen kennzahlen;

  @override
  Widget build(BuildContext context) {
    final k = kennzahlen;
    return _Karte(
      titel: 'Bestand und Schulden',
      abstand: Mass.abstand4,
      kinder: [
        for (final (i, (bezeichnung, wert)) in [
          ('Kontostand 31.12. (Plan)', euro(k.kontostandJahresende)),
          ('Restschuld Kredite', euro(k.restschuld)),
          ('Davon getilgt', prozent(k.getilgt)),
          ('Kreditraten pro Monat', euro(k.kreditratenMonat)),
          ('Zinsen im Planjahr', euro(k.zinsenImPlanjahr)),
        ].indexed) ...[
          if (i > 0) const SizedBox(height: Mass.abstand4),
          Kennzahlzeile(bezeichnung: bezeichnung, wert: wert),
        ],
      ],
    );
  }
}

/// Figma: „Karte · Hinweise“ aus Zeilen des Bausteins „Dashboard/Hinweiszeile“.
class _Hinweiskarte extends StatelessWidget {
  const _Hinweiskarte({required this.hinweise, required this.onTap});

  final List<_Hinweis> hinweise;
  final ValueChanged<_Hinweis> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Karte(
      titel: 'Hinweise',
      kinder: [
        for (final h in hinweise)
          InkWell(
            onTap: () => onTap(h),
            child: Container(
              height: 48,
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      h.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                    ),
                  ),
                  const SizedBox(width: Mass.abstand12),
                  StatusChip(typ: h.typ, text: h.status),
                  const SizedBox(width: Mass.abstand12),
                  const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
