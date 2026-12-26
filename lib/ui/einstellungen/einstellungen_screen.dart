import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/benachrichtigungsdienst.dart';
import '../../app/datendateien.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/parameterlieferungen.dart';
import '../../domain/parameter/parameterlieferung.dart';
import '../../domain/sicherung/sicherungshinweis.dart';
import '../../domain/termine/erinnerungen.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../jahresplan/abrechnung_dialog.dart';
import '../shell/app_shell.dart';
import '../shell/modulkuerzel.dart';
import '../termine/benachrichtigungen_anbieter.dart';
import '../termine/benachrichtigungen_dialog.dart';
import '../widgets/datentabelle.dart';
import '../widgets/detailzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import 'datenpruefung_dialog.dart';
import 'einstellung_dialoge.dart';
import 'einstellungen_anbieter.dart';
import 'parameteruebersicht_dialog.dart';
import 'sicherungen_dialog.dart';
import 'speicherort_dialog.dart';

enum _Bereich {
  allgemein('Allgemein'),
  personen('Personen'),
  listen('Auswahllisten'),
  parameter('Steuerparameter');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

String _mitEinheit(int wert, String einzahl, String mehrzahl) =>
    wert == 1 ? '1 $einzahl' : '$wert $mehrzahl';

/// Eine Zahl der Vorgaben mit ihren Grenzen und den Texten für Zeile und Dialog.
enum _Vorgabe {
  planjahr(
    Einstellung.planjahr,
    titel: 'Planjahr',
    beschreibung: 'Jahr, für das Jahresplan und Dashboard rechnen',
    erklaerung: 'Jahresplan, Dashboard und Zahlungscheck rechnen für dieses Jahr. Trage danach '
        'den Anfangssaldo für das neue Jahr ein.',
    min: 2000,
    max: 2100,
  ),
  sparziel(
    Einstellung.sparzielMonat,
    titel: 'Sparziel pro Monat',
    beschreibung: 'Vergleichswert für „Frei verfügbar“ im Dashboard',
    erklaerung: 'So viel soll im Monat mindestens frei bleiben. 0 bedeutet: kein Sparziel.',
    einheit: '€',
    ganzzahl: false,
    min: 0,
    max: 1000000,
  ),
  warnfrist(
    Einstellung.warnfristTage,
    titel: 'Warnfrist Kündigung',
    beschreibung: 'So viele Tage vor „Kündigen bis“ warnt die App',
    erklaerung: 'Verträge, deren Kündigungsfrist in dieser Zeit abläuft, erscheinen als Hinweis.',
    einheit: 'Tage',
    min: 0,
    max: 365,
  ),
  toleranz(
    Einstellung.toleranzZahlungTage,
    titel: 'Toleranz Zahlungen',
    // Der Zahlungscheck warnt erst, wenn die Fälligkeit mehr als so viele Tage
    // zurückliegt – am letzten Tag der Toleranz noch nicht.
    beschreibung: 'Nach mehr als so vielen Tagen Verzug gilt eine Vertragszahlung als überfällig',
    erklaerung: 'Eine Zahlung darf so viele Tage nach ihrer Fälligkeit eingehen, bevor der '
        'Zahlungscheck warnt. So lange heißt „Beitrag fällig“ in den Terminen noch „Dringend“, '
        'danach „Überfällig“.',
    einheit: 'Tage',
    min: 0,
    max: 90,
  ),
  ableseintervall(
    Einstellung.ableseintervallTage,
    titel: 'Ableseintervall',
    beschreibung: 'Nach so vielen Tagen ist die nächste Zählerablesung fällig',
    erklaerung: 'Liegt die letzte Ablesung länger zurück, gilt sie als fällig und erscheint '
        'bei den Terminen.',
    einheit: 'Tage',
    min: 1,
    max: 366,
  ),
  notgroschen(
    Einstellung.notgroschenMonate,
    titel: 'Notgroschen',
    beschreibung: 'So viele Monatsausgaben soll das Tagesgeld decken',
    erklaerung: 'An diesem Ziel misst das Modul Vermögen & Sparziele den Notgroschen.',
    einheit: 'Monate',
    min: 0,
    max: 36,
  ),
  vorschau(
    Einstellung.terminVorschauMonate,
    titel: 'Vorschau Termine',
    beschreibung: 'So weit schaut die Liste „Termine & Fristen“ voraus',
    erklaerung: 'Termine, die später liegen, erscheinen noch nicht in der Liste.',
    einheit: 'Monate',
    min: 1,
    max: 120,
  ),
  inflation(
    Einstellung.inflationProzent,
    titel: 'Inflation (Annahme)',
    beschreibung: 'Für das reale Einkommenswachstum in der Mehrjahresübersicht',
    erklaerung: 'Mit dieser Teuerung pro Jahr rechnet die Mehrjahresübersicht das '
        'Einkommenswachstum in Kaufkraft um.',
    einheit: '%',
    ganzzahl: false,
    min: -5,
    max: 25,
  );

  const _Vorgabe(
    this.einstellung, {
    required this.titel,
    required this.beschreibung,
    required this.erklaerung,
    required this.min,
    required this.max,
    this.einheit,
    this.ganzzahl = true,
  });

  final Einstellung einstellung;
  final String titel;
  final String beschreibung;
  final String erklaerung;
  final double min;
  final double max;
  final String? einheit;
  final bool ganzzahl;

  String anzeige(double wert) => switch (this) {
        _Vorgabe.planjahr => '${wert.round()}',
        _Vorgabe.sparziel => euro(wert),
        _Vorgabe.warnfrist ||
        _Vorgabe.toleranz ||
        _Vorgabe.ableseintervall =>
          _mitEinheit(wert.round(), 'Tag', 'Tage'),
        _Vorgabe.notgroschen ||
        _Vorgabe.vorschau =>
          _mitEinheit(wert.round(), 'Monat', 'Monate'),
        _Vorgabe.inflation => prozent(wert / 100, nachkommastellen: 1),
      };
}

/// Modul Einstellungen nach den Figma-Screens „Einstellungen · …“: Vorgaben
/// samt Speicherort der Daten, Personen, Kategorienlisten und Steuerparameter
/// je Jahr.
class EinstellungenScreen extends ConsumerStatefulWidget {
  const EinstellungenScreen({super.key});

  @override
  ConsumerState<EinstellungenScreen> createState() => _EinstellungenScreenState();
}

class _EinstellungenScreenState extends ConsumerState<EinstellungenScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  _Bereich _bereich = _Bereich.allgemein;

  @override
  void dispose() {
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  /// Das Suchfeld steht bei den Steuerparametern; Flutter holt den Fokus nach,
  /// sobald das Feld dort aufgebaut ist.
  void _zurSuche() {
    setState(() => _bereich = _Bereich.parameter);
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Kein Strg+N: Ein eindeutiges „Neu“ gibt es hier nicht.
          Modulkuerzel(
            onSuchen: _zurSuche,
            child: const Modulkopf(
              titel: 'Einstellungen',
              untertitel: 'Planjahr, Vorgaben, Personen, Auswahllisten und Steuerparameter',
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          Wrap(
            spacing: Mass.abstand8,
            runSpacing: Mass.abstand8,
            children: [
              for (final b in _Bereich.values)
                AuswahlChip(
                  text: b.bezeichnung,
                  ausgewaehlt: b == _bereich,
                  onTap: () => setState(() => _bereich = b),
                ),
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          Expanded(
            child: switch (_bereich) {
              _Bereich.allgemein => _allgemein(),
              _Bereich.personen => _personen(),
              _Bereich.listen => _listen(),
              _Bereich.parameter => _parameter(),
            },
          ),
        ],
      ),
    );
  }

  /// Karte in der Breite der Figma-Karte „Vorgaben“, links oben im Inhalt.
  Widget _schmaleKarte(List<Widget> zeilen) => SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(mainAxisSize: MainAxisSize.min, children: zeilen),
            ),
          ),
        ),
      );

  /// Öffnet den Dialog zum Speicherort und meldet danach, wo die Daten liegen.
  Widget _allgemein() {
    final einstellungen = ref.watch(einstellungenProvider).value;
    if (einstellungen == null) return const Center(child: CircularProgressIndicator());
    double wert(Einstellung e) =>
        double.tryParse(einstellungen[e.schluessel] ?? '') ?? double.tryParse(e.vorgabe ?? '') ?? 0;

    Future<void> aendern(_Vorgabe v) async {
      final neu = await showDialog<double>(
        context: context,
        builder: (_) => ZahlDialog(
          titel: v.titel,
          erklaerung: v.erklaerung,
          bezeichnung: v.titel,
          bisher: wert(v.einstellung),
          min: v.min,
          max: v.max,
          einheit: v.einheit,
          ganzzahl: v.ganzzahl,
        ),
      );
      if (neu == null) return;
      await ref
          .read(einstellungenRepositoryProvider)
          .setze(v.einstellung, v.ganzzahl ? '${neu.round()}' : '$neu');
    }

    Widget zeile(_Vorgabe v, {bool letzte = false}) => Detailzeile(
          titel: v.titel,
          beschreibung: v.beschreibung,
          wert: v.anzeige(wert(v.einstellung)),
          letzte: letzte,
          onTap: () => aendern(v),
        );

    final planjahr = wert(Einstellung.planjahr).round();
    final anfangssaldo = wert(Einstellung.anfangssaldo);
    final erinnern = ref.watch(erinnerungseinstellungenProvider);
    final speicherort = ref.watch(speicherortProvider).value;
    final sicherungen = ref.watch(sicherungslisteProvider).value;
    final juengste = sicherungen?.where((s) => s.art == Dateiart.sicherung).firstOrNull;
    final jetzt = ref.watch(uhrProvider)();
    final zweitordner = ref.watch(zweitordnerstandProvider);
    // Mit einem Konto mit Anfangsstand ist der Anfangssaldo die Summe der
    // Konten; ohne bleibt er, was er immer war.
    final mitKonten = ref.watch(kontoMitAnfangsstandProvider);
    return _schmaleKarte([
      zeile(_Vorgabe.planjahr),
      Detailzeile(
        titel: mitKonten ? 'Anfangssaldo' : 'Anfangssaldo Girokonto',
        beschreibung: mitKonten
            ? 'Summe deiner geführten Konten am 01.01. des Planjahres'
            : 'Kontostand am 01.01. des Planjahres',
        wert: euro(anfangssaldo),
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => AnfangssaldoDialog(planjahr: planjahr, bisher: anfangssaldo),
        ),
      ),
      Detailzeile(
        titel: 'Konten',
        beschreibung:
            'Name, Anfangsstand und Abgleich deiner Konten verwaltest du im Haushaltsbuch.',
        wert: 'Konten verwalten …',
        onTap: () => ref.read(ausgewaehltesModulProvider.notifier).oeffneKonten(),
      ),
      zeile(_Vorgabe.sparziel),
      zeile(_Vorgabe.warnfrist),
      zeile(_Vorgabe.toleranz),
      zeile(_Vorgabe.ableseintervall),
      zeile(_Vorgabe.notgroschen),
      zeile(_Vorgabe.vorschau),
      zeile(_Vorgabe.inflation),
      Detailzeile(
        titel: 'Benachrichtigungen',
        // Abweichende Gruppen nennen; bei „Aus“ steht immer der allgemeine Satz.
        beschreibung: (erinnern == null ? null : gruppenzusammenfassung(erinnern)) ??
            'Windows erinnert an Termine und Fristen',
        wert: switch (erinnern) {
          null => '',
          Erinnerungseinstellungen(aktiv: false) => 'Aus',
          Erinnerungseinstellungen(vorlaufTage: 0, :final stunde) =>
            'am Tag selbst · ${uhrzeitText(stunde)}',
          Erinnerungseinstellungen(:final vorlaufTage, :final stunde) =>
            '${vorlaufText(vorlaufTage)} · ${uhrzeitText(stunde)}',
        },
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => const BenachrichtigungenDialog(),
        ),
      ),
      Detailzeile(
        titel: 'Speicherort der Daten',
        beschreibung: speicherort?.ordner ?? '',
        wert: speicherort == null ? '' : speicherortquelleText(speicherort.quelle),
        onTap: () => zeigeSpeicherortDialog(context),
      ),
      Detailzeile(
        titel: 'Sicherungen',
        beschreibung: switch ((sicherungen, juengste)) {
          (null, _) => '',
          (_, null) => 'Noch keine Sicherung',
          (_, final s?) => 'Letzte Sicherung: ${zeitpunktNah(s.zeitpunkt, jetzt)}',
        },
        wert: switch (zweitordner) {
          null => 'Nur Datenordner',
          Zweitordnerstand(ueberfaellig: true) => 'Zweiter Ordner veraltet',
          _ => 'Mit zweitem Ordner',
        },
        onTap: () => zeigeSicherungenDialog(context),
      ),
      Detailzeile(
        titel: 'Daten prüfen',
        beschreibung: 'Sucht nach Einträgen, die ins Leere zeigen',
        letzte: true,
        onTap: () => zeigeDatenpruefung(context),
      ),
    ]);
  }

  Widget _personen() {
    final personen = ref.watch(personenProvider).value;
    if (personen == null) return const Center(child: CircularProgressIndicator());
    return _schmaleKarte([
      for (final (i, p) in personen.indexed)
        Detailzeile(
          titel: p.name,
          beschreibung: [
            p.person,
            if (p.geburtsdatum != null) 'geboren ${datumText(p.geburtsdatum!)}',
            p.status,
            'Kirchensteuer: ${p.kirchensteuer ? 'Ja' : 'Nein'}',
            if (p.elterneigenschaft case final eltern?) 'Kinder: ${eltern ? 'Ja' : 'Nein'}',
          ].join(' · '),
          letzte: i == personen.length - 1,
          onTap: () =>
              showDialog<void>(context: context, builder: (_) => PersonDialog(person: p)),
        ),
    ]);
  }

  Widget _listen() => SingleChildScrollView(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, (titel, liste)) in const [
              ('Kategorien Einnahmen', Listen.kategorienEinnahmen),
              ('Kategorien Ausgaben', Listen.kategorienAusgaben),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: Mass.abstand16),
              Expanded(child: _Listenkarte(titel: titel, liste: liste)),
            ],
          ],
        ),
      );

  Widget _parameter() {
    final planjahr = ref.watch(planjahrProvider);
    final text = Theme.of(context).textTheme;
    final neuestes = neuestesParameterjahr;
    final band = switch (ref.watch(parameterjahrProvider(neuestes)).value) {
      final p? => _parameterband(neuestes, p),
      null => null,
    };
    return ref.watch(parameteruebersichtProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Parameter konnten nicht geladen werden: $fehler')),
          data: (alle) {
            final suchtext = _suche.text.trim().toLowerCase();
            final sichtbar = [
              for (final p in alle)
                if (suchtext.isEmpty ||
                    p.gueltig.bezeichnung.toLowerCase().contains(suchtext) ||
                    p.gueltig.hinweis.toLowerCase().contains(suchtext))
                  p,
            ];
            final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
            final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Suchfeld(
                      controller: _suche,
                      focusNode: _suchfokus,
                      hinweis: 'Parameter suchen',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(width: Mass.abstand16),
                    Expanded(
                      child: Text(
                        'Stand für das Planjahr $planjahr. Ein Wert gilt ab seinem Jahr, bis ein '
                        'neuerer folgt.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: sekundaer,
                      ),
                    ),
                    const SizedBox(width: Mass.abstand16),
                    TextButton(
                      onPressed: () => zeigeParameteruebersicht(context, neuestes),
                      child: Text('Werte $neuestes ansehen'),
                    ),
                  ],
                ),
                if (band != null) ...[
                  const SizedBox(height: Mass.abstand16),
                  Hinweisband(
                    typ: StatusTyp.warnung,
                    text: band,
                    aktion: 'Übersicht $neuestes',
                    onAktion: () => zeigeParameteruebersicht(context, neuestes),
                  ),
                ],
                const SizedBox(height: Mass.abstand24),
                Expanded(
                  child: Datentabelle(
                    zeilenhoehe: 48,
                    mindestbreite: 1020,
                    leerText: 'Kein Parameter passt zur Suche.',
                    spalten: const [
                      Tabellenspalte('Parameter'),
                      Tabellenspalte('Wert', breite: 140, rechts: true),
                      Tabellenspalte('Gültig ab', breite: 90),
                      Tabellenspalte('Status', breite: 140),
                      Tabellenspalte('Hinweis', breite: 300),
                      Tabellenspalte('', breite: 20),
                    ],
                    zeilen: sichtbar.length,
                    onTap: (i) => showDialog<void>(
                      context: context,
                      builder: (_) => ParameterDialog(parameter: sichtbar[i], jahr: planjahr!),
                    ),
                    zellen: (context, i) {
                      final p = sichtbar[i];
                      return [
                        Text(
                          p.gueltig.bezeichnung,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: betont,
                        ),
                        Text(p.wertText, style: betont),
                        Text('${p.gueltig.gueltigAbJahr}', style: sekundaer),
                        switch (p.herkunft) {
                          Parameterherkunft.geliefert => const SizedBox.shrink(),
                          final h => StatusChip(
                              typ: parameterherkunftChip(h).$2,
                              text: parameterherkunftChip(h).$1,
                            ),
                        },
                        Text(
                          p.gueltig.hinweis,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sekundaer,
                        ),
                        const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
                      ];
                    },
                  ),
                ),
              ],
            );
          },
        );
  }
}

/// Der Satz des Bands über den Steuerparametern, wenn für [jahr] Werte
/// vorläufig sind oder keinen Stand haben; sonst `null`.
String? _parameterband(int jahr, Parameterjahr p) {
  final vorlaeufig = p.vorlaeufig;
  final ohne = p.ohneStand;
  final sind = vorlaeufig == 1 ? 'ist 1 Wert' : 'sind $vorlaeufig Werte';
  final haben = ohne == 1 ? '1 Wert hat' : '$ohne Werte haben';
  return switch ((vorlaeufig > 0, ohne > 0)) {
    (true, true) => 'Für $jahr $sind vorläufig, $haben keinen Stand.',
    (true, false) => 'Für $jahr $sind vorläufig.',
    (false, true) => '$haben keinen Stand für $jahr.',
    (false, false) => null,
  };
}

/// Wer eine Kategorie verwendet – rechts in der Zeile der Auswahlliste.
String _verwendungKurz(Kategorieverwendung v) => v.gesamt == 0
    ? 'nicht verwendet'
    : [
        if (v.eintraege > 0) _mitEinheit(v.eintraege, 'Eintrag', 'Einträge'),
        if (v.stichworte > 0) _mitEinheit(v.stichworte, 'Stichwort', 'Stichwörter'),
        if (v.importzeilen > 0) _mitEinheit(v.importzeilen, 'Importzeile', 'Importzeilen'),
      ].join(' · ');

/// Karte einer Kategorienliste aus Zeilen des Figma-Bausteins
/// „Einstellungen/Listenzeile“.
class _Listenkarte extends ConsumerWidget {
  const _Listenkarte({required this.titel, required this.liste});

  final String titel;
  final String liste;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final werte = ref.watch(listenwerteProvider(liste)).value ?? const <String>[];
    final verwendung = ref.watch(kategorieverwendungProvider(liste));

    void oeffnen([String? wert]) => showDialog<void>(
          context: context,
          builder: (_) => KategorieDialog(
            liste: liste,
            bisher: wert,
            verwendung: verwendung[wert] ?? const Kategorieverwendung(),
          ),
        );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    titel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                OutlinedButton.icon(
                  onPressed: oeffnen,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neue Kategorie'),
                ),
              ],
            ),
          ),
          for (final wert in werte)
            InkWell(
              onTap: () => oeffnen(wert),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppFarben.rahmenStandard)),
                ),
                child: LayoutBuilder(
                  builder: (context, grenzen) => Row(
                    children: [
                      Expanded(
                        child: Text(
                          wert,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                        ),
                      ),
                      const SizedBox(width: Mass.abstand16),
                      // Im schmalen Fenster kürzt auch die Verwendung – sonst
                      // verdrängte sie den Namen ganz.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: grenzen.maxWidth * 0.6),
                        child: Text(
                          _verwendungKurz(verwendung[wert] ?? const Kategorieverwendung()),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                        ),
                      ),
                      const SizedBox(width: Mass.abstand16),
                      const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
