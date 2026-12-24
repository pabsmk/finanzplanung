import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'abrechnung_dialoge.dart';
import 'nebenkosten_bereich.dart';
import 'nebenkosten_dialoge.dart';
import 'preis_dialoge.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_bereiche.dart';
import 'zaehler_dialoge.dart';
import 'zaehler_hilfen.dart';

const _monate = ['Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

enum _Bereich {
  zaehler('Zähler', 'Neuer Zähler'),
  preise('Preise', 'Neuer Preisstand'),
  ablesungen('Ablesungen', 'Neue Ablesung'),
  lieferungen('Lieferungen', 'Neue Lieferung'),
  abrechnungen('Abrechnungen', 'Abrechnung festhalten'),
  nebenkosten('Nebenkosten', 'Neue Kostenart');

  const _Bereich(this.bezeichnung, this.neu);
  final String bezeichnung;

  /// Beschriftung des Buttons im Kopf.
  final String neu;
}

/// Farbe und Text des Status-Chips eines Zählers oder Vorrats.
(StatusTyp, String) _status(ZaehlerStand stand) => switch (stand.status) {
      Zaehlerstatus.keineAblesung => (StatusTyp.neutral, 'Noch keine Ablesung'),
      Zaehlerstatus.ablesungFaellig => (StatusTyp.info, 'Ablesung fällig'),
      Zaehlerstatus.ohnePrognose => (StatusTyp.neutral, 'Noch keine Prognose'),
      Zaehlerstatus.nachzahlung => (StatusTyp.warnung, 'Nachzahlung erwartet'),
      Zaehlerstatus.guthaben => (StatusTyp.positiv, 'Guthaben erwartet'),
      Zaehlerstatus.nachbestellen => (StatusTyp.warnung, 'Nachbestellen'),
      Zaehlerstatus.vorratReicht => (
          StatusTyp.positiv,
          stand.vorrat?.reichtBis == null
              ? 'Vorrat reicht'
              : 'Reicht bis ${monatText(stand.vorrat!.reichtBis!)}',
        ),
    };

/// „1 Ablesung“, „13 Ablesungen“.
String _anzahl(int n, String eins, String viele) => '$n ${n == 1 ? eins : viele}';

/// Modul Zähler & Nebenkosten nach den Figma-Screens „Zähler & Nebenkosten · …“:
/// Zähler und Vorräte mit Prognose, Preisverlauf, Ablesungen, Lieferungen,
/// Jahresabrechnungen und die Nebenkostenabrechnung.
class ZaehlerScreen extends ConsumerStatefulWidget {
  const ZaehlerScreen({super.key});

  @override
  ConsumerState<ZaehlerScreen> createState() => _ZaehlerScreenState();
}

class _ZaehlerScreenState extends ConsumerState<ZaehlerScreen> {
  _Bereich _bereich = _Bereich.zaehler;

  /// Zähler, dessen Preise, Ablesungen oder Lieferungen gezeigt werden;
  /// `null`: alle.
  int? _filter;

  /// Eben angelegter Zähler, für den gleich nach den Preisen gefragt wird.
  int? _preiseFuer;

  void _zeige(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  /// Ein neuer Zähler hat noch keinen Preis: Der Dialog dafür folgt gleich.
  Future<void> _neuerZaehler() async {
    final id = await showDialog<int>(context: context, builder: (_) => const ZaehlerDialog());
    if (id != null && mounted) setState(() => _preiseFuer = id);
  }

  /// Was beim Löschen eines Zählers mitgeht.
  List<String> _anhang(ZaehlerMitStand z) => [
        if (z.ablesungen.isNotEmpty) _anzahl(z.ablesungen.length, 'Ablesung', 'Ablesungen'),
        if (z.preisstaende.isNotEmpty)
          _anzahl(z.preisstaende.length, 'Preisstand', 'Preisständen'),
        if (z.lieferungen.isNotEmpty) _anzahl(z.lieferungen.length, 'Lieferung', 'Lieferungen'),
        if (z.gutschriften.isNotEmpty)
          _anzahl(z.gutschriften.length, 'Gutschrift', 'Gutschriften'),
        if (z.abrechnungen.isNotEmpty)
          _anzahl(z.abrechnungen.length, 'Abrechnung', 'Abrechnungen'),
      ];

  /// Filter „Alle …“ und je Zähler einer; entfällt bei nur einem.
  List<Widget> _filterzeile(List<ZaehlerZeile> auswahl, int? filter, String alle) => [
        if (auswahl.length > 1) ...[
          Wrap(
            spacing: Mass.abstand8,
            runSpacing: Mass.abstand8,
            children: [
              AuswahlChip(
                text: alle,
                ausgewaehlt: filter == null,
                onTap: () => setState(() => _filter = null),
              ),
              for (final z in auswahl)
                AuswahlChip(
                  text: z.name,
                  ausgewaehlt: z.id == filter,
                  onTap: () => setState(() => _filter = z.id),
                ),
            ],
          ),
          const SizedBox(height: Mass.abstand24),
        ],
      ];

  @override
  Widget build(BuildContext context) {
    return ref.watch(zaehleruebersichtProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) => fehler is PlanjahrUnlesbar
              ? _planjahrseite(fehler)
              : Center(child: Text('Die Zähler konnten nicht geladen werden: $fehler')),
          data: _inhalt,
        );
  }

  /// Ohne lesbares Planjahr bleibt der Kopf stehen, aber nichts lässt sich
  /// anlegen; auch Strg+N tut dann nichts.
  Widget _planjahrseite(PlanjahrUnlesbar fehler) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(child: _kopf(null)),
          const SizedBox(height: Mass.abstand24),
          Planjahrfehler(fehler: fehler),
        ],
      ),
    );
  }

  Widget _kopf(VoidCallback? neu) => Modulkopf(
        titel: 'Zähler & Nebenkosten',
        untertitel: 'Zähler und Vorräte mit Preisverlauf, Ablesungen, Abrechnungen und '
            'Nebenkostenabrechnung',
        aktionen: [
          FilledButton.icon(
            onPressed: neu,
            icon: const Icon(Icons.add, size: 20),
            label: Text(_bereich.neu),
          ),
        ],
      );

  Widget _inhalt(List<ZaehlerMitStand> zaehler) {
    final zeilen = [for (final z in zaehler) z.zeile];
    final vorraete = [for (final z in zaehler) if (z.zeile.istVorrat) z];
    final nurZaehler = [for (final z in zaehler) if (!z.zeile.istVorrat) z];
    // Der Filter verweist auf einen Zähler, den es noch gibt – bei den
    // Lieferungen auf einen Vorrat.
    final zurAuswahl = _bereich == _Bereich.lieferungen ? vorraete : zaehler;
    final filter = zurAuswahl.any((z) => z.zeile.id == _filter) ? _filter : null;
    final gefiltert = [
      for (final z in zurAuswahl)
        if (filter == null || z.zeile.id == filter) z,
    ];
    final stichtag = ref.watch(stichtagProvider);

    final wartet = _preiseFuer;
    if (wartet != null && zaehler.any((z) => z.zeile.id == wartet)) {
      _preiseFuer = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _zeige(PreisstandDialog(zaehler: zaehler, vorgabeZaehlerId: wartet));
      });
    }

    // Preise und Ablesungen brauchen einen Zähler, Lieferungen einen Vorrat,
    // eine Abrechnung einen Zähler mit Abschlägen.
    final VoidCallback? neu = switch (_bereich) {
      _Bereich.zaehler => _neuerZaehler,
      _Bereich.preise => zaehler.isEmpty
          ? null
          : () => _zeige(PreisstandDialog(zaehler: zaehler, vorgabeZaehlerId: filter)),
      _Bereich.ablesungen => zaehler.isEmpty
          ? null
          : () => _zeige(AblesungDialog(zaehler: zaehler, vorgabeZaehlerId: filter)),
      _Bereich.lieferungen => vorraete.isEmpty
          ? null
          : () => _zeige(LieferungDialog(
                vorraete: [for (final z in vorraete) z.zeile],
                vorgabeZaehlerId: filter,
              )),
      _Bereich.abrechnungen => nurZaehler.isEmpty
          ? null
          : () => _zeige(ZaehlerabrechnungDialog(zaehler: nurZaehler)),
      _Bereich.nebenkosten => () => _zeige(const KostenpositionDialog()),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: neu,
            child: _kopf(neu),
          ),
          const SizedBox(height: Mass.abstand24),
          if (_bereich == _Bereich.nebenkosten)
            const NebenkostenKennzahlen()
          else
            _kennzahlen(zaehler),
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
          ...switch (_bereich) {
            _Bereich.zaehler => [
                _Zaehlertabelle(
                  zaehler: zaehler,
                  onTap: (z) => _zeige(ZaehlerDialog(bisher: z.zeile, anhang: _anhang(z))),
                ),
                if (zaehler.isNotEmpty) ...[
                  const SizedBox(height: Mass.abstand24),
                  _Verbrauchstabelle(zaehler: zaehler, jahr: ref.watch(planjahrProvider)),
                ],
              ],
            _Bereich.preise => [
                ..._filterzeile(zeilen, filter, 'Alle Zähler'),
                Preistabelle(
                  zaehler: gefiltert,
                  stichtag: stichtag,
                  onTap: (p) => _zeige(PreisstandDialog(zaehler: zaehler, bisher: p)),
                ),
                const SizedBox(height: Mass.abstand24),
                Gutschrifttabelle(
                  zaehler: gefiltert,
                  onNeu: zaehler.isEmpty
                      ? null
                      : () => _zeige(GutschriftDialog(zaehler: zeilen, vorgabeZaehlerId: filter)),
                  onTap: (g) => _zeige(GutschriftDialog(zaehler: zeilen, bisher: g)),
                ),
              ],
            _Bereich.ablesungen => [
                ..._filterzeile(zeilen, filter, 'Alle Zähler'),
                _Ablesungstabelle(
                  zaehler: gefiltert,
                  onTap: (a) => _zeige(AblesungDialog(zaehler: zaehler, bisher: a.zeile)),
                ),
                const SizedBox(height: Mass.abstand12),
                Text(
                  'Kosten: Verbrauch zum jeweils gültigen Preis – bei einem Preiswechsel zwischen '
                  'zwei Ablesungen nach Tagen aufgeteilt – samt anteiligem Grundpreis.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            _Bereich.lieferungen => [
                ..._filterzeile([for (final z in vorraete) z.zeile], filter, 'Alle Vorräte'),
                Lieferungstabelle(
                  vorraete: gefiltert,
                  onTap: (l) => _zeige(LieferungDialog(
                    vorraete: [for (final z in vorraete) z.zeile],
                    bisher: l,
                  )),
                ),
              ],
            _Bereich.abrechnungen => [
                Abrechnungstabelle(
                  zaehler: nurZaehler,
                  onTap: (a) => _zeige(ZaehlerabrechnungDialog(zaehler: nurZaehler, bisher: a)),
                ),
              ],
            _Bereich.nebenkosten => [const NebenkostenBereich()],
          },
        ],
      ),
    );
  }

  /// Summen über alle Zähler und die nächste anstehende Ablesung.
  Widget _kennzahlen(List<ZaehlerMitStand> zaehler) {
    final stichtag = ref.watch(stichtagProvider);
    final mitPrognose = zaehler.where((z) => z.stand.prognoseJahreskosten != null).toList();
    final kosten = mitPrognose.fold<double>(0, (s, z) => s + z.stand.prognoseJahreskosten!);
    // Ein Vorrat hat keine Abschläge und damit kein Ergebnis.
    final mitErgebnis = zaehler.where((z) => z.stand.prognoseErgebnis != null).toList();
    final ergebnis = mitErgebnis.fold<double>(0, (s, z) => s + z.stand.prognoseErgebnis!);
    final anzahlVorraete = zaehler.where((z) => z.zeile.istVorrat).length;
    final anzahlZaehler = zaehler.length - anzahlVorraete;
    final mitTermin = zaehler.where((z) => z.stand.naechsteAblesung != null).toList()
      ..sort((a, b) => a.stand.naechsteAblesung!.compareTo(b.stand.naechsteAblesung!));
    final naechste = mitTermin.firstOrNull;

    return Row(
      children: [
        for (final (i, (bezeichnung, wert, zusatz)) in [
          (
            'Abschläge im Jahr',
            euro(zaehler.fold(0, (s, z) => s + z.stand.abschlaegeJahr)),
            [
              if (anzahlZaehler > 0 || anzahlVorraete == 0) '$anzahlZaehler Zähler',
              if (anzahlVorraete > 0) _anzahl(anzahlVorraete, 'Vorrat', 'Vorräte'),
            ].join(' · '),
          ),
          ('Kosten laut Prognose', euro(kosten), 'Verbrauch hochgerechnet'),
          (
            'Erwartetes Ergebnis',
            euroMitVorzeichen(ergebnis),
            mitErgebnis.isEmpty
                ? 'noch keine Prognose'
                : ergebnis < 0
                    ? 'Nachzahlung'
                    : 'Guthaben',
          ),
          (
            'Nächste Ablesung',
            naechste == null ? '–' : datumText(naechste.stand.naechsteAblesung!),
            naechste == null
                ? 'noch keine Ablesung erfasst'
                : '${naechste.zeile.name}'
                    '${naechste.stand.naechsteAblesung!.isBefore(stichtag) ? ' · überfällig' : ''}',
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
        ],
      ],
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Zählerzeile“.
class _Zaehlertabelle extends StatelessWidget {
  const _Zaehlertabelle({required this.zaehler, required this.onTap});

  final List<ZaehlerMitStand> zaehler;
  final ValueChanged<ZaehlerMitStand> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1000,
      leerText: 'Noch keine Zähler erfasst.',
      spalten: const [
        Tabellenspalte('Zähler oder Vorrat'),
        Tabellenspalte('Letzte Ablesung', breite: 130, rechts: true),
        Tabellenspalte('Verbrauch', breite: 130, rechts: true),
        Tabellenspalte('Kosten', breite: 160, rechts: true),
        Tabellenspalte('Ergebnis', breite: 110, rechts: true),
        Tabellenspalte('Status', breite: 170),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zaehler.length,
      onTap: (i) => onTap(zaehler[i]),
      zellen: (context, i) {
        final z = zaehler[i].zeile;
        final s = zaehler[i].stand;
        final (typ, statustext) = _status(s);
        final ergebnis = s.prognoseErgebnis;
        // Der Stand, wie er am Zähler steht – nach einem Wechsel der des neuen.
        final letzte = zaehler[i].ablesungen.lastOrNull?.zeile;
        final preis = zaehler[i].einheitspreis;
        return [
          Zweizeilig(
            z.name,
            [
              z.medium,
              if (z.istVorrat) 'Vorrat',
              if (z.zaehlernummer.isNotEmpty) z.zaehlernummer,
            ].join(' · '),
          ),
          Zweizeilig(
            letzte == null ? '–' : mengeText(letzte.neuerStand ?? letzte.stand, z.einheit),
            letzte == null ? 'noch keine' : 'am ${datumText(letzte.datum)}',
            rechts: true,
          ),
          Zweizeilig(
            s.prognoseJahresverbrauch == null
                ? '–'
                : mengeText(s.prognoseJahresverbrauch!, z.einheit, ganz: true),
            'pro Jahr',
            rechts: true,
          ),
          Zweizeilig(
            s.prognoseJahreskosten == null ? '–' : euro(s.prognoseJahreskosten!),
            !z.istVorrat
                ? 'Abschläge ${euro(s.abschlaegeJahr)}'
                : preis == null
                    ? 'noch keine Lieferung'
                    : 'Ø ${preisJeEinheit(preis, inCent: false, einheit: z.einheit)}',
            rechts: true,
          ),
          Text(
            ergebnis == null ? '–' : euroMitVorzeichen(ergebnis),
            style: text.labelLarge?.copyWith(
              color: (ergebnis ?? 0) < 0 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
            ),
          ),
          StatusChip(typ: typ, text: statustext),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Verbrauch je Zähler und Monat des Planjahres (Blatt Verbrauchsanalyse).
class _Verbrauchstabelle extends StatelessWidget {
  const _Verbrauchstabelle({required this.zaehler, required this.jahr});

  final List<ZaehlerMitStand> zaehler;
  final int? jahr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    String wert(double v) => v == 0 ? '–' : zahlKurz(v.roundToDouble());

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 40,
      kopfhoehe: 40,
      spaltenabstand: Mass.abstand8,
      kopf: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Verbrauch je Monat ${jahr ?? ''}',
                style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
              ),
            ),
            Text(
              'aus den Ablesungen · Kosten samt anteiligem Grundpreis',
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        ),
      ),
      spalten: [
        const Tabellenspalte('Zähler'),
        for (final monat in _monate) Tabellenspalte(monat, breite: 54, rechts: true),
        const Tabellenspalte('Summe', breite: 80, rechts: true),
        const Tabellenspalte('Kosten', breite: 60, rechts: true),
      ],
      zeilen: zaehler.length,
      zellen: (context, i) {
        final z = zaehler[i];
        final einheit = z.zeile.einheit;
        return [
          Text(
            einheit.isEmpty ? z.zeile.name : '${z.zeile.name} ($einheit)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: normal,
          ),
          for (final v in z.jahr.verbrauch) Text(wert(v), style: normal),
          Text(wert(z.jahr.summeVerbrauch), style: betont),
          Text(euroGanz(z.jahr.summeGesamtkosten), style: betont),
        ];
      },
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Ablesungszeile“, neueste zuerst.
class _Ablesungstabelle extends StatelessWidget {
  const _Ablesungstabelle({required this.zaehler, required this.onTap});

  final List<ZaehlerMitStand> zaehler;
  final ValueChanged<AblesungMitVerbrauch> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = [
      for (final z in zaehler)
        for (final a in z.ablesungen) (zaehler: z.zeile, ablesung: a),
    ]..sort((a, b) {
        final nachDatum = b.ablesung.zeile.datum.compareTo(a.ablesung.zeile.datum);
        return nachDatum != 0 ? nachDatum : a.zaehler.id.compareTo(b.zaehler.id);
      });

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 48,
      mindestbreite: 1000,
      leerText: 'Noch keine Ablesungen erfasst.',
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Zähler'),
        Tabellenspalte('Zählerstand', breite: 130, rechts: true),
        Tabellenspalte('Verbrauch', breite: 120, rechts: true),
        Tabellenspalte('Tage', breite: 60, rechts: true),
        Tabellenspalte('Ø pro Tag', breite: 100, rechts: true),
        Tabellenspalte('Kosten', breite: 100, rechts: true),
        Tabellenspalte('Notiz', breite: 200),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].ablesung),
      zellen: (context, i) {
        final (:zaehler, :ablesung) = zeilen[i];
        final v = ablesung.verbrauch;
        final einheit = zaehler.einheit;
        return [
          Text(datumText(v.datum), style: sekundaer),
          Text(
            zaehler.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
          ),
          // Der Stand, wie er abgelesen wurde; der Verbrauch läuft über einen
          // Zählerwechsel und über Lieferungen hinweg.
          Text(mengeText(ablesung.zeile.stand, einheit), style: primaer),
          Text(v.verbrauch == null ? '–' : mengeText(v.verbrauch!, einheit), style: primaer),
          Text(v.tage == null ? '–' : '${v.tage}', style: sekundaer),
          Text(v.proTag == null ? '–' : mengeText(v.proTag!, einheit), style: sekundaer),
          Text(v.gesamtkosten == null ? '–' : euro(v.gesamtkosten!), style: primaer),
          Text(
            [
              if (ablesung.zeile.neuerStand != null)
                'Zählerwechsel · neu ab ${mengeText(ablesung.zeile.neuerStand!, einheit)}',
              if (ablesung.zeile.notiz.isNotEmpty) ablesung.zeile.notiz,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sekundaer,
          ),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}
