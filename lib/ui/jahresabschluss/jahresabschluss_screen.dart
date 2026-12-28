import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../data/seed/parameterlieferungen.dart';
import '../../domain/jahresabschluss/abrechnungsvorschlaege.dart';
import '../../domain/jahresabschluss/checklistenpruefung.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/jahresabschluss/kategorienjahre.dart';
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag;
import '../../domain/nebenkosten/summentexte.dart' show jahreswertzeile;
import '../design/tokens.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../einstellungen/parameteruebersicht_dialog.dart';
import '../jahresplan/jahresplan_anbieter.dart';
import '../shell/modul.dart';
import '../steuer/erklaerungen_anbieter.dart'
    show erwartetesSteuerergebnisProvider, steuerpostenProvider;
import '../widgets/datentabelle.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/zweizeilig.dart';
import '../termine/terminziel.dart' show Nebenkostenziel;
import '../zaehler/nebenkosten_anbieter.dart'
    show laufendeNebenkostenProvider, nebenkostenuebersichtProvider;
import 'abrechnungen_uebernehmen_dialog.dart';
import 'checkliste.dart';
import 'jahre_diagramme.dart';
import 'jahresabschluss_anbieter.dart';
import 'jahresabschluss_dialoge.dart';
import 'jahresblatt_dialog.dart';

const _untertitel = 'Plan und Ist des Planjahres, Vermögen zum Jahresende, Checkliste und '
    'Entwicklung über die Jahre';

const _strich = '–';

enum _Bereich {
  abschluss('Abschluss'),
  checkliste('Checkliste'),
  mehrjahre('Mehrjahresübersicht');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

String _anteil(double anteil, {int stellen = 1}) => prozent(anteil, nachkommastellen: stellen);

/// Guthaben mit Plus, Nachzahlung mit Minus; ohne Wert der Ersatztext.
String _ergebnis(double? betrag, String ohne) => betrag == null ? ohne : euroMitVorzeichen(betrag);

AbrechnungVorlage _vorlage(AbrechnungZeile a) => (
      id: a.id,
      name: a.name,
      faelligAm: a.faelligAm,
      betrag: a.betrag,
      quelle: a.quelle,
      beruecksichtigen: a.beruecksichtigen,
    );

/// Unter dieser Breite stehen die beiden Karten des Bereichs „Abschluss“
/// untereinander – nebeneinander fände ein langer Wert wie „offen – noch keine
/// Angaben im Modul Steuer“ keinen Platz.
const _kartenNebeneinander = 760.0;

/// Modul Jahresabschluss nach den Figma-Screens „Jahresabschluss · …“: Plan und
/// Ist des Planjahres, Checkliste zum Jahreswechsel und Mehrjahresübersicht.
class JahresabschlussScreen extends ConsumerStatefulWidget {
  const JahresabschlussScreen({
    super.key,
    required this.onModulOeffnen,
    this.onNebenkostenOeffnen,
  });

  /// Wechselt in das Modul, in dem eine Aufgabe der Checkliste erledigt wird.
  final ValueChanged<Modul> onModulOeffnen;

  /// Öffnet „Zähler & Nebenkosten“ im Bereich „Zähler“ mit allen Wohnungen; ohne
  /// öffnet [onModulOeffnen] das Modul am Anfang.
  final ValueChanged<Nebenkostenziel>? onNebenkostenOeffnen;

  @override
  ConsumerState<JahresabschlussScreen> createState() => _JahresabschlussScreenState();
}

class _JahresabschlussScreenState extends ConsumerState<JahresabschlussScreen> {
  _Bereich _bereich = _Bereich.abschluss;

  Future<void> _abschliessen(Jahresabschluss abschluss) async {
    final ergebnis = await showDialog<Abschlussergebnis>(
      context: context,
      builder: (_) => JahrAbschliessenDialog(abschluss: abschluss),
    );
    if (ergebnis == null || !mounted) return;
    // Nach dem Wechsel stehen die Aufgaben „Nach dem Abschluss“ an.
    setState(() => _bereich = _Bereich.checkliste);
    final jahr = ergebnis.jahr;
    final archiv = ergebnis.archivdatei;
    final melder = ScaffoldMessenger.of(context);
    void melden() => melder.showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(
            'Jahr $jahr abgeschlossen – das Planjahr ist jetzt ${ergebnis.neuesPlanjahr}. '
            'Zurücknehmen kannst du den Abschluss im Jahresblatt $jahr.'
            '${archiv == null ? '' : ' Archivkopie: $archiv'}',
          ),
        ));
    // Nur, wenn es etwas anzukreuzen gibt. Lädt die Liste noch, bleibt der Weg
    // über die Checkliste.
    final abrechnungen = ref.read(abrechnungenProvider).value;
    final steuerposten = ref.read(steuerpostenProvider).value;
    final offen = abrechnungen != null &&
        steuerposten != null &&
        abrechnungsvorschlaege(
          [for (final a in abrechnungen) _vorlage(a)],
          jahr,
          ohne: steuerposten,
        ).any((v) => v.vorausgewaehlt);
    if (!offen) {
      melden();
      return;
    }
    // Die Meldung liefe sonst ungelesen hinter dem Dialog ab.
    await zeigeAbrechnungenUebernehmen(context, jahr);
    melden();
  }

  void _jahrBearbeiten([JahrZeile? bisher]) => showDialog<void>(
        context: context,
        builder: (_) => JahrDialog(bisher: bisher),
      );

  /// Öffnet das Jahresblatt und danach, was dort gewählt wurde – mit dem
  /// Kontext des Bildschirms, denn das Blatt ist dann schon zu.
  Future<void> _jahresblatt(int jahr) async {
    final aktion = await zeigeJahresblatt(context, jahr);
    if (aktion == null || !mounted) return;
    if (aktion == Jahresblattaktion.zuruecknehmen) {
      await abschlussZuruecknehmen(context, ref);
      return;
    }
    final zeile = ref.read(archivjahreProvider).value?.where((z) => z.jahr == jahr).firstOrNull;
    if (zeile == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => switch (aktion) {
        Jahresblattaktion.neuBerechnen => JahrNeuBerechnenDialog(zeile: zeile),
        _ => JahrDialog(bisher: zeile),
      },
    );
  }

  /// Der Knopf rechts in der Zeile einer Aufgabe; `null` ohne Knopf.
  (String, VoidCallback)? _aufgabenknopf(
    Checklistenaufgabe aufgabe,
    Checklistenstand liste,
    List<AbrechnungZeile>? abrechnungen,
    Set<int>? steuerposten,
  ) {
    final jahr = liste.jahr;
    // Ein Posten zu einem Steuerbescheid kommt nicht wieder. Solange nicht
    // feststeht, welche das sind, führt der Knopf in das Modul.
    if (aufgabe.schluessel == 'abrechnungen' &&
        steuerposten != null &&
        (abrechnungen?.any((a) => a.faelligAm?.year == jahr && !steuerposten.contains(a.id)) ??
            false)) {
      return ('Übernehmen …', () => zeigeAbrechnungenUebernehmen(context, jahr));
    }
    final modul = aufgabe.modul;
    if (modul == null) return null;
    // Bringt die App Werte für das neue Jahr mit, zeigt die Übersicht, was sie
    // eingetragen hat. Für ein Jahr ohne Lieferung bliebe sie zu – dann wie
    // bisher die Einstellungen.
    if (aufgabe.schluessel == 'parameter' && jahr + 1 <= neuestesParameterjahr) {
      return (
        modul.titel,
        () {
          final geliefert = ref
              .read(parameterlieferungenProvider)
              .any((l) => l.jahre.containsKey(jahr + 1));
          if (geliefert) {
            zeigeParameteruebersicht(context, jahr + 1);
          } else {
            widget.onModulOeffnen(modul);
          }
        },
      );
    }
    final zuNebenkosten = widget.onNebenkostenOeffnen;
    if (modul == Modul.zaehler && zuNebenkosten != null) {
      return (
        modul.titel,
        () => zuNebenkosten(
              (nebenkosten: false, objektId: null, abrechnungId: null, zaehlerId: null),
            ),
      );
    }
    return (modul.titel, () => widget.onModulOeffnen(modul));
  }

  Future<void> _zuruecksetzen(int planjahr) async {
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Checkliste zurücksetzen?',
      text: 'Alle Haken werden entfernt. Die Liste gilt dann für den Jahreswechsel '
          '$planjahr/${planjahr + 1}.',
      bestaetigen: 'Zurücksetzen',
    );
    if (!bestaetigt) return;
    await ref.read(jahresabschlussRepositoryProvider).checklisteZuruecksetzen();
  }

  @override
  Widget build(BuildContext context) {
    final abschluss = ref.watch(jahresabschlussProvider);
    final mehrjahre = ref.watch(mehrjahresuebersichtProvider);
    final archiv = ref.watch(archivjahreProvider);
    final liste = ref.watch(checklistenstandProvider);
    // Die Rücknahme aus dem Jahresblatt liest ihn erst nach dessen Schließen;
    // beobachtet bleibt er geladen.
    ref.watch(zuruecknehmbaresJahrProvider);

    for (final quelle in <AsyncValue<Object?>>[abschluss, mehrjahre, archiv]) {
      if (quelle.hasError) {
        return Center(
          child: Text('Der Jahresabschluss konnte nicht berechnet werden: ${quelle.error}'),
        );
      }
    }
    // Auf die Erkennung warten, damit die Zahlen der Checkliste nicht springen.
    if (!abschluss.hasValue ||
        !mehrjahre.hasValue ||
        !archiv.hasValue ||
        liste == null ||
        !liste.pruefungGeladen) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _inhalt(
          abschluss.requireValue,
          mehrjahre.requireValue,
          archiv.requireValue,
          liste,
        ),
      ),
    );
  }

  List<Widget> _inhalt(
    Jahresabschluss a,
    Mehrjahresuebersicht m,
    List<JahrZeile> archiv,
    Checklistenstand liste,
  ) {
    final saldo = a.zeile(PlanIstArt.saldo);
    final quelle = a.istVollstaendig ? 'Ist' : 'Plan';
    final vorjahr = archiv.where((z) => z.jahr < a.jahr).lastOrNull;
    final archiviert = archiv.any((z) => z.jahr == a.jahr);
    final abrechnungen = ref.watch(abrechnungenProvider).value;
    final steuerposten = ref.watch(steuerpostenProvider).value;
    // Warum ein Ergebnis fehlt, sagt der Jahresabschluss selbst nicht.
    final steuerfehler = ref.watch(erwartetesSteuerergebnisProvider(a.jahr)).hasError;
    final ohneErklaerung = ref.watch(ohneSteuererklaerungProvider(a.jahr));
    final nebenkosten = jahreswertzeile(
      ref.watch(laufendeNebenkostenProvider).value,
      alle: ref.watch(nebenkostenuebersichtProvider).value?.staende ?? const [],
    );

    return [
      Modulkopf(
        titel: 'Jahresabschluss ${a.jahr}',
        untertitel: _untertitel,
        aktionen: [
          FilledButton(onPressed: () => _abschliessen(a), child: const Text('Jahr abschließen')),
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      Row(
        children: [
          for (final (i, (bezeichnung, wert, zusatz)) in [
            (
              'Monate mit Ist-Daten',
              '${a.istMonate} von $istMonateVollstaendig',
              'Vorgeschlagen: $quelle',
            ),
            (
              'Saldo laut Plan',
              euro(saldo.plan),
              saldo.ist == null ? 'Noch keine Ist-Daten' : 'Ist bisher ${euro(saldo.ist!)}',
            ),
            (
              'Nettovermögen',
              euro(a.nettovermoegen),
              vorjahr == null
                  ? 'Vermögen abzüglich Schulden'
                  : '${euroMitVorzeichen(
                      a.nettovermoegen - jahreswerteAus(vorjahr).nettovermoegen,
                    )} gegenüber ${vorjahr.jahr}',
            ),
            (
              'Checkliste',
              prozent(liste.fortschritt),
              '${liste.anzahlErledigt} von ${liste.gesamt} Aufgaben erledigt',
            ),
          ].indexed) ...[
            if (i > 0) const SizedBox(width: Mass.abstand16),
            Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
          ],
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      if (archiviert)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Für ${a.jahr} gibt es schon archivierte Werte – sie gelten in der '
              'Mehrjahresübersicht. „Jahr abschließen“ ersetzt sie.',
        )
      else if (a.istVollstaendig)
        const Hinweisband(
          typ: StatusTyp.positiv,
          text: 'Alle zwölf Monate haben Ist-Daten – vorgeschlagen ist das Ist.',
        )
      else
        Hinweisband(
          typ: StatusTyp.info,
          text: a.istMonate == 0
              ? 'Noch kein Monat hat Ist-Daten – vorgeschlagen ist deshalb der Plan.'
              : 'Erst ${a.istMonate} von $istMonateVollstaendig Monaten '
                  '${a.istMonate == 1 ? 'hat' : 'haben'} Ist-Daten – vorgeschlagen ist deshalb '
                  'der Plan.',
          zusatz: 'Ab zwölf Monaten ist das Ist vorgeschlagen',
        ),
      const SizedBox(height: Mass.abstand24),
      Wrap(
        spacing: Mass.abstand8,
        children: [
          for (final bereich in _Bereich.values)
            AuswahlChip(
              text: bereich.bezeichnung,
              ausgewaehlt: bereich == _bereich,
              onTap: () => setState(() => _bereich = bereich),
            ),
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      ...switch (_bereich) {
        _Bereich.abschluss => [
            _PlanIstTabelle(a),
            const SizedBox(height: Mass.abstand24),
            LayoutBuilder(
              builder: (context, platz) {
                final vermoegen = Kennzahlkarte(
                  titel: 'Vermögen und Schulden heute',
                  zeilen: [
                    ('Gesamtvermögen', euro(a.gesamtvermoegen)),
                    ('davon liquide', euro(a.liquide)),
                    ('Schulden (Restschuld Kredite)', euro(a.schulden)),
                    ('Nettovermögen', euro(a.nettovermoegen)),
                  ],
                );
                final weitere = Kennzahlkarte(
                  titel: 'Weitere Jahreswerte',
                  // Neben „offen – …“ bliebe von der Bezeichnung sonst kaum etwas übrig.
                  umbrechen: true,
                  zeilen: [
                    ('Zinskosten Kredite im Planjahr', euro(a.zinskosten)),
                    ('Tilgung Kredite im Planjahr', euro(a.tilgung)),
                    (
                      'Steuer: Erstattung (+) / Nachzahlung (–)',
                      _ergebnis(
                        a.steuerErgebnis,
                        ohneErklaerung
                            ? 'keine Erklärung'
                            : steuerfehler
                                ? 'offen – lässt sich gerade nicht berechnen'
                                : 'offen – noch keine Angaben im Modul Steuer',
                      ),
                    ),
                    (nebenkosten.bezeichnung, nebenkosten.wert),
                    ('Versicherungsbeiträge im Jahr', euro(a.versicherungsbeitraege ?? 0)),
                    ('Auf Sparziele angespart', euro(a.sparzieleAngespart)),
                  ],
                );
                if (platz.maxWidth < _kartenNebeneinander) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [vermoegen, const SizedBox(height: Mass.abstand16), weitere],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: vermoegen),
                    const SizedBox(width: Mass.abstand16),
                    Expanded(child: weitere),
                  ],
                );
              },
            ),
          ],
        _Bereich.checkliste => [
            _Checklistenkarte(
              stand: liste,
              knopf: (aufgabe) => _aufgabenknopf(aufgabe, liste, abrechnungen, steuerposten),
              onUmschalten: (aufgabe, erledigt) => ref
                  .read(jahresabschlussRepositoryProvider)
                  .setzeErledigt(aufgabe.schluessel, erledigt),
              // Auch eine leere Liste eines früheren Jahres lässt sich neu beginnen. Erkannte
              // Aufgaben haben keinen Haken, den das Zurücksetzen entfernen könnte.
              onZuruecksetzen: liste.anzahlVonHand == 0 && liste.jahr == a.jahr
                  ? null
                  : () => _zuruecksetzen(a.jahr),
            ),
          ],
        _Bereich.mehrjahre => [
            if (m.vergleichbar) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Diagrammkarte(
                      titel: 'Einnahmen, Ausgaben und Sparquote',
                      legende: const [
                        ('Einnahmen', EinnahmenAusgabenDiagramm.farbeEinnahmen),
                        ('Ausgaben', EinnahmenAusgabenDiagramm.farbeAusgaben),
                      ],
                      diagramm: EinnahmenAusgabenDiagramm(jahre: m.jahre),
                    ),
                  ),
                  const SizedBox(width: Mass.abstand16),
                  Expanded(
                    child: _Diagrammkarte(
                      titel: 'Vermögensentwicklung',
                      legende: const [
                        ('Gesamtvermögen', VermoegenDiagramm.farbeGesamt),
                        ('Nettovermögen', VermoegenDiagramm.farbeNetto),
                        ('Schulden', VermoegenDiagramm.farbeSchulden),
                      ],
                      diagramm: VermoegenDiagramm(jahre: m.jahre),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Mass.abstand24),
            ] else ...[
              const Hinweisband(
                typ: StatusTyp.info,
                text: 'In der Tabelle „Jahre“ steht bisher nur ein Jahr. Mit dem ersten '
                    'abgeschlossenen oder nachgetragenen Jahr erscheinen hier Diagramme und '
                    'Wachstumsraten.',
              ),
              const SizedBox(height: Mass.abstand24),
            ],
            _Jahrestabelle(
              uebersicht: m,
              archiv: archiv,
              teilweise: {
                for (final z in archiv)
                  if (z.steuerVorlaeufig ?? false)
                    z.jahr: ?ref.watch(archivsteuerProvider(z.jahr)).value?.teilweise,
              },
              zuUebernehmen: ref.watch(nebenkostenZuUebernehmenProvider).value ?? const {},
              onNachtragen: _jahrBearbeiten,
              onJahresblatt: _jahresblatt,
              onLaufendesJahr: () => setState(() => _bereich = _Bereich.abschluss),
            ),
            const SizedBox(height: Mass.abstand24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Entwicklung ${m.zeitraum ?? ''}',
                    zeilen: [
                      ('Durchschnittliche Sparquote', _anteil(m.durchschnittSparquote)),
                      (
                        'Einkommenswachstum pro Jahr',
                        m.vergleichbar ? _anteil(m.einkommenswachstum, stellen: 2) : _strich,
                      ),
                      (
                        'Ausgabenwachstum pro Jahr',
                        m.vergleichbar ? _anteil(m.ausgabenwachstum, stellen: 2) : _strich,
                      ),
                      ('Inflation (Annahme)', _anteil(m.inflation, stellen: 2)),
                      (
                        'Reales Einkommenswachstum pro Jahr',
                        m.vergleichbar ? _anteil(m.realesEinkommenswachstum, stellen: 2) : _strich,
                      ),
                      (
                        'Wachsen die Ausgaben schneller als die Einnahmen?',
                        !m.vergleichbar
                            ? _strich
                            : m.ausgabenWachsenSchneller
                                ? 'Ja'
                                : 'Nein',
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Vermögen und Summen ${m.zeitraum ?? ''}',
                    zeilen: [
                      (
                        'Zuwachs des Nettovermögens',
                        m.vergleichbar ? euroMitVorzeichen(m.nettoZuwachs) : _strich,
                      ),
                      (
                        'Wachstum des Nettovermögens pro Jahr',
                        m.vergleichbar ? _anteil(m.nettoWachstum, stellen: 2) : _strich,
                      ),
                      ('Bestes Jahr (höchster Saldo)', '${m.bestesJahr ?? _strich}'),
                      (
                        'Summe Steuer: Erstattung (+) / Nachzahlung (–)',
                        istGueltigerBetrag(m.summeSteuer)
                            ? euro(m.summeSteuer)
                            : betragNichtLesbar,
                      ),
                      ('Summe Zinskosten Kredite', euro(m.summeZinskosten)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            ..._ausgabenJeKategorie(),
          ],
      },
    ];
  }

  /// Diagramm und Tabelle der Ausgaben je Kategorie. Sie laden für sich: Lädt
  /// ihre Rechnung noch oder schlägt sie fehl, steht das nur in ihrer Karte,
  /// der übrige Bereich bleibt.
  List<Widget> _ausgabenJeKategorie() {
    final kategorien = ref.watch(kategorienjahreProvider);
    if (kategorien.hasError) {
      return [_Kategorienzustand(fehler: kategorien.error)];
    }
    if (!kategorien.hasValue) return [const _Kategorienzustand()];

    final k = kategorien.requireValue;
    final linien = kategorielinien(k);
    return [
      if (k.jahre.length >= 2 && linien.isNotEmpty) ...[
        _Diagrammkarte(
          titel: 'Ausgaben je Kategorie',
          legende: [for (final l in linien) (l.name, KategorienDiagramm.farbe(l))],
          // Die Sammellinie erkennt man am fehlenden Farbindex; eine Kategorie
          // kann ebenso heißen.
          linien: {
            for (final (i, l) in linien.indexed)
              if (l.farbindex == null) i,
          },
          diagramm: KategorienDiagramm(jahre: [for (final j in k.jahre) j.jahr], linien: linien),
        ),
        const SizedBox(height: Mass.abstand24),
      ],
      _Kategorientabelle(k),
    ];
  }
}

const _kategorientitel = 'Ausgaben je Kategorie und Jahr';
const _kategoriensatz = 'Aus Haushaltsbuch und Zahlungen; Vertragszahlungen stehen unter der '
    'heutigen Kategorie des Vertrags. „Ausgaben“ in der Tabelle „Jahre“ ist der gespeicherte '
    'Jahreswert (Plan, Ist, Ist + Plan oder von Hand) und kann davon abweichen.';

/// Titel und erklärender Satz über der Tabelle der Kategorien.
class _Kategorienkopf extends StatelessWidget {
  const _Kategorienkopf();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_kategorientitel, style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
        const SizedBox(height: Mass.abstand4),
        Text(_kategoriensatz, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
      ],
    );
  }
}

/// Karte der Kategorien, solange ihre Rechnung lädt, wenn sie
/// fehlgeschlagen ist ([fehler]) oder wenn es noch keine Daten gibt ([leer]).
class _Kategorienzustand extends StatelessWidget {
  const _Kategorienzustand({this.fehler, this.leer = false});

  final Object? fehler;
  final bool leer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Kategorienkopf(),
            const SizedBox(height: Mass.abstand24),
            if (leer)
              Center(
                child: Text(
                  'Noch keine Buchungen oder Zahlungen.',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              )
            else if (fehler == null)
              const Center(child: CircularProgressIndicator())
            else
              Text(
                'Die Ausgaben je Kategorie konnten nicht berechnet werden: $fehler',
                style: text.bodyMedium?.copyWith(color: AppFarben.statusKritisch),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tabelle „Ausgaben je Kategorie und Jahr“: je Jahr der Betrag, ab dem
/// zweiten Jahr darunter die Veränderung zum Vorjahr.
class _Kategorientabelle extends StatelessWidget {
  const _Kategorientabelle(this.kategorien);

  final Kategorienjahre kategorien;

  static const _sammelzeilenTooltip = 'Sondertilgungen und Zahlungen, zu denen es keinen '
      'Vertrag gibt. Sie haben keine Kategorie und zählen im Budget nicht.';

  static String _betrag(double wert) => nullGerundet(wert) ? _strich : euroGanz(wert);

  static String _delta(double delta) =>
      nullGerundet(delta) ? _strich : '${delta > 0 ? '+' : ''}${euroGanz(delta)}';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final jahre = kategorien.jahre;
    final zeilen = kategorien.zeilen;
    // Ohne Jahresspalten gäbe es nur eine leere Kopfzeile.
    if (jahre.isEmpty) return const _Kategorienzustand(leer: true);

    Widget einzeilig(String inhalt) =>
        Text(inhalt, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont);

    Widget name(Kategoriezeile z) => switch (z.art) {
          Kategoriezeilenart.weitere => Zweizeilig(z.name, 'nicht mehr in der Liste'),
          Kategoriezeilenart.ohneZuordnung => Tooltip(
              message: _sammelzeilenTooltip,
              // Der Satz ist lang; schmal umbrochen bleibt er nah an der Zeile.
              constraints: const BoxConstraints(maxWidth: 320),
              child: Zweizeilig(
                z.name,
                'ohne Kategorie, zählt nicht im Budget',
                obenFarbe: AppFarben.textSekundaer,
              ),
            ),
          _ => einzeilig(z.name),
        };

    return Datentabelle(
      rollend: false,
      kopfhoehe: 56,
      zeilenhoehe: 56,
      spaltenabstand: Mass.abstand12,
      mindestbreite: 280 + jahre.length * 108,
      kopfFest: true,
      kopf: const Padding(
        padding: EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
        child: _Kategorienkopf(),
      ),
      spalten: [
        const Tabellenspalte('Kategorie', breite: 240),
        for (final j in jahre)
          Tabellenspalte('${j.jahr}', untertitel: j.untertitel, breite: 96, rechts: true),
      ],
      zeilen: zeilen.length,
      hervorgehoben: (i) => zeilen[i].art == Kategoriezeilenart.summe,
      zellen: (context, i) {
        final z = zeilen[i];
        // Eine Zeile, die in keinem Jahr etwas zeigt, braucht auch kein Δ.
        final leer = z.werte.every(nullGerundet);
        return [
          name(z),
          for (final (s, wert) in z.werte.indexed)
            if (leer || s == 0)
              einzeilig(leer ? _strich : _betrag(wert))
            else
              Zweizeilig(_betrag(wert), _delta(wert - z.werte[s - 1]), rechts: true, ganz: true),
        ];
      },
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Abschlusszeile“: Plan, Ist,
/// Abweichung und der Wert fürs Archiv.
class _PlanIstTabelle extends StatelessWidget {
  const _PlanIstTabelle(this.abschluss);

  final Jahresabschluss abschluss;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      mindestbreite: 1000,
      kopf: Tabellenkopf(
        'Plan und Ist ${abschluss.jahr}',
        'Abweichung = Ist minus Plan der Monate mit Ist-Daten',
      ),
      spalten: const [
        Tabellenspalte('Position'),
        Tabellenspalte('Plan', breite: 150, rechts: true),
        Tabellenspalte('Ist', breite: 150, rechts: true),
        Tabellenspalte('Abweichung', breite: 170, rechts: true),
        Tabellenspalte('Für Archiv', breite: 150, rechts: true),
      ],
      zeilen: abschluss.planIst.length,
      zellen: (context, i) {
        final z = abschluss.planIst[i];
        String wert(double? w) => w == null
            ? _strich
            : z.art.anteil
                ? _anteil(w)
                : euro(w);
        // Die Abweichung einer Quote sind Prozentpunkte.
        String abweichung(double? w) => w == null
            ? _strich
            : z.art.anteil
                ? '${w > 0 ? '+' : ''}${_anteil(w)}-Pkt.'
                : euroMitVorzeichen(w);
        return [
          Text(z.art.bezeichnung, style: primaer),
          Text(wert(z.plan), style: primaer),
          Text(wert(z.ist), style: primaer),
          Text(abweichung(z.abweichung), style: sekundaer),
          Text(wert(z.fuerArchiv), style: betont),
        ];
      },
    );
  }
}

/// Figma: „Karte · Checkliste“ – die Aufgaben vor und nach dem Abschluss.
class _Checklistenkarte extends StatelessWidget {
  const _Checklistenkarte({
    required this.stand,
    required this.knopf,
    required this.onUmschalten,
    required this.onZuruecksetzen,
  });

  final Checklistenstand stand;

  /// Text und Ziel des Knopfs rechts in der Zeile einer Aufgabe.
  final (String, VoidCallback)? Function(Checklistenaufgabe aufgabe) knopf;
  final void Function(Checklistenaufgabe aufgabe, bool erledigt) onUmschalten;
  final VoidCallback? onZuruecksetzen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ausgeblendet = stand.pruefung.ausgeblendet;
    final sichtbar = stand.sichtbar;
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
                    'Checkliste Jahreswechsel ${stand.jahr}/${stand.jahr + 1}',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                Text(
                  '${stand.anzahlErledigt} von ${stand.gesamt} erledigt',
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
                const SizedBox(width: Mass.abstand16),
                TextButton(onPressed: onZuruecksetzen, child: const Text('Zurücksetzen')),
              ],
            ),
            const SizedBox(height: Mass.abstand12),
            Fortschrittsbalken(anteil: stand.fortschritt, farbe: AppFarben.primaer),
            for (final (titel, nachAbschluss) in const [
              ('Vor dem Abschluss', false),
              ('Nach dem Abschluss', true),
            ]) ...[
              const SizedBox(height: Mass.abstand20),
              Text(titel, style: text.labelMedium?.copyWith(color: AppFarben.textSekundaer)),
              for (final aufgabe in sichtbar.where((a) => a.nachAbschluss == nachAbschluss))
                _Aufgabenzeile(
                  aufgabe: aufgabe,
                  vonHand: stand.vonHand(aufgabe),
                  befund: stand.pruefung.befunde[aufgabe.schluessel],
                  knopf: knopf(aufgabe),
                  onUmschalten: (erledigt) => onUmschalten(aufgabe, erledigt),
                ),
            ],
            if (ausgeblendet.isNotEmpty) ...[
              const SizedBox(height: Mass.abstand12),
              Text(
                // Gleiche Gründe nur einmal: „keine Zähler“ gilt für zwei Aufgaben.
                '${ausgeblendet.length == 1 ? '1 Aufgabe' : '${ausgeblendet.length} Aufgaben'} '
                'ausgeblendet: ${ausgeblendet.values.toSet().join(', ')}',
                style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Figma-Baustein „Checkliste/Aufgabe“: Kästchen, Aufgabe mit Hinweis oder
/// Befund und rechts das Modul, in dem sie erledigt wird.
///
/// Das Kästchen zeigt nur den Haken von Hand. Was die App selbst erkennt,
/// trägt die Marke „erkannt“; ein Klick ändert daran nichts.
class _Aufgabenzeile extends StatelessWidget {
  const _Aufgabenzeile({
    required this.aufgabe,
    required this.vonHand,
    required this.befund,
    required this.knopf,
    required this.onUmschalten,
  });

  final Checklistenaufgabe aufgabe;
  final bool vonHand;
  final Aufgabenbefund? befund;
  final (String, VoidCallback)? knopf;
  final ValueChanged<bool> onUmschalten;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final erkannt = befund?.erkannt ?? false;
    final hinweis = befund?.text ?? aufgabe.hinweis;
    final knopf = this.knopf;
    return InkWell(
      onTap: () => onUmschalten(!vonHand),
      child: Container(
        height: 56,
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: vonHand,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (wert) => onUmschalten(wert ?? false),
              ),
            ),
            const SizedBox(width: Mass.abstand12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    aufgabe.aufgabe,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(
                      color: vonHand || erkannt ? AppFarben.textSekundaer : AppFarben.textPrimaer,
                      decoration: vonHand ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  // In die Zeile passt nicht jeder Satz; ganz steht er im Tooltip.
                  Tooltip(
                    message: hinweis,
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Text(
                      hinweis,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                    ),
                  ),
                ],
              ),
            ),
            if (erkannt) ...[
              const SizedBox(width: Mass.abstand8),
              const StatusChip(typ: StatusTyp.positiv, text: 'erkannt'),
              const SizedBox(width: Mass.abstand8),
            ],
            if (knopf != null)
              TextButton(
                onPressed: knopf.$2,
                child: Text(knopf.$1),
              ),
          ],
        ),
      ),
    );
  }
}

/// Karte mit Titel, Legende und einem Diagramm.
class _Diagrammkarte extends StatelessWidget {
  const _Diagrammkarte({
    required this.titel,
    required this.legende,
    required this.diagramm,
    this.linien = const <int>{},
  });

  final String titel;
  final List<(String, Color)> legende;
  final Widget diagramm;

  /// Positionen der Einträge in [legende], die statt des Quadrats eine Linie
  /// zeigen – für gestrichelte Linien im Diagramm.
  final Set<int> linien;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // In einer schmalen Karte rückt die Legende unter den Titel.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Mass.abstand16,
              runSpacing: Mass.abstand8,
              children: [
                Text(
                  titel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
                Wrap(
                  spacing: Mass.abstand16,
                  runSpacing: Mass.abstand4,
                  children: [
                    for (final (i, (bezeichnung, farbe)) in legende.indexed)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (linien.contains(i))
                            Container(width: 16, height: 2, color: farbe)
                          else
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: farbe,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          const SizedBox(width: 6),
                          Text(
                            bezeichnung,
                            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand16),
            SizedBox(height: 200, child: diagramm),
          ],
        ),
      ),
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Jahreszeile“: die archivierten
/// Jahre und das laufende Planjahr.
class _Jahrestabelle extends StatelessWidget {
  const _Jahrestabelle({
    required this.uebersicht,
    required this.archiv,
    required this.teilweise,
    required this.zuUebernehmen,
    required this.onNachtragen,
    required this.onJahresblatt,
    required this.onLaufendesJahr,
  });

  final Mehrjahresuebersicht uebersicht;
  final List<JahrZeile> archiv;

  /// Je vorläufigem Jahr, dem noch ein Bescheid von mehreren fehlt, wie viele da
  /// sind.
  final Map<int, ({int da, int von})> teilweise;

  /// Die Jahre, deren Nebenkostenergebnis feststeht, aber noch nicht im
  /// Jahresblatt übernommen ist.
  final Set<int> zuUebernehmen;
  final VoidCallback onNachtragen;

  /// Öffnet das Jahresblatt eines archivierten Jahres.
  final ValueChanged<int> onJahresblatt;
  final VoidCallback onLaufendesJahr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final warnung = text.bodyMedium?.copyWith(color: AppFarben.statusWarnung);
    final jahre = uebersicht.jahre;
    final mitLaufendem = jahre.any((j) => j.werte.laufend);

    // Auch große Beträge bleiben in ihrer Spalte.
    Widget zahl(String wert, TextStyle? stil) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(wert, style: stil),
        );

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      mindestbreite: 1104,
      kopfFest: true,
      spaltenabstand: Mass.abstand12,
      kopf: Tabellenkopf(
        'Jahre',
        [
          if (archiv.isNotEmpty)
            archiv.length == 1 ? '1 archiviertes Jahr' : '${archiv.length} archivierte Jahre',
          if (mitLaufendem) archiv.isEmpty ? 'Nur das laufende Planjahr' : 'das laufende Planjahr',
        ].join(' und '),
        aktion: OutlinedButton(onPressed: onNachtragen, child: const Text('Jahr nachtragen')),
      ),
      spalten: const [
        Tabellenspalte('Jahr'),
        Tabellenspalte('Einnahmen', breite: 78, rechts: true),
        Tabellenspalte('Ausgaben', breite: 78, rechts: true),
        Tabellenspalte('Saldo', breite: 78, rechts: true),
        Tabellenspalte('Sparquote', breite: 64, rechts: true),
        Tabellenspalte('Vermögen', breite: 78, rechts: true),
        Tabellenspalte('Schulden', breite: 72, rechts: true),
        Tabellenspalte('Netto', breite: 78, rechts: true),
        Tabellenspalte('Δ Netto', breite: 78, rechts: true),
        Tabellenspalte('Steuer', breite: 68, rechts: true),
        Tabellenspalte('Nebenkosten', breite: 80, rechts: true),
        Tabellenspalte('Zinsen', breite: 60, rechts: true),
      ],
      zeilen: jahre.length,
      onTap: (i) {
        final j = jahre[i].werte;
        if (j.laufend) return onLaufendesJahr();
        onJahresblatt(j.jahr);
      },
      zellen: (context, i) {
        final j = jahre[i].werte;
        final delta = jahre[i].deltaNettovermoegen;
        String ganz(double? betrag) => betrag == null ? _strich : euroGanz(betrag);
        // Ein vorläufiges Ergebnis in Warnfarbe; fehlt es noch, steht dort „offen“.
        Widget ergebnis(double? betrag, bool vorlaeufig) =>
            betrag != null && !istGueltigerBetrag(betrag)
                ? zahl(betragNichtLesbar, warnung)
                : vorlaeufig
                    ? zahl(betrag == null ? 'offen' : euroGanz(betrag), warnung)
                    : zahl(ganz(betrag), primaer);
        final vorlaeufig = [
          if (j.steuerVorlaeufig)
            switch (teilweise[j.jahr]) {
              (:final da, :final von) => 'Steuer: $da von $von Bescheiden da',
              null => 'Steuer: Bescheid fehlt noch',
            },
          if (j.nebenkostenVorlaeufig)
            zuUebernehmen.contains(j.jahr)
                ? 'Nebenkosten: Ergebnis noch nicht übernommen'
                : 'Nebenkosten: Abrechnung fehlt noch',
        ];
        return [
          // Jahr und Marke bleiben auch in einem schmalen Fenster in ihrer Spalte.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${j.jahr}', style: primaer),
                if (j.laufend) ...[
                  const SizedBox(width: Mass.abstand8),
                  const StatusChip(typ: StatusTyp.info, text: 'laufend'),
                ] else if (vorlaeufig.isNotEmpty) ...[
                  const SizedBox(width: Mass.abstand8),
                  Tooltip(
                    message: vorlaeufig.join(' · '),
                    child: const StatusChip(typ: StatusTyp.warnung, text: 'vorläufig'),
                  ),
                ],
              ],
            ),
          ),
          zahl(euroGanz(j.einnahmen), primaer),
          zahl(euroGanz(j.ausgaben), primaer),
          zahl(euroGanz(j.saldo), betont),
          zahl(_anteil(j.sparquote), sekundaer),
          zahl(euroGanz(j.gesamtvermoegen), primaer),
          zahl(euroGanz(j.schulden), primaer),
          zahl(euroGanz(j.nettovermoegen), betont),
          zahl(
            delta == null ? _strich : '${delta > 0 ? '+' : ''}${euroGanz(delta)}',
            sekundaer,
          ),
          ergebnis(j.steuerErgebnis, j.steuerVorlaeufig),
          ergebnis(j.nebenkostenErgebnis, j.nebenkostenVorlaeufig),
          zahl(euroGanz(j.zinskosten), primaer),
        ];
      },
    );
  }
}
