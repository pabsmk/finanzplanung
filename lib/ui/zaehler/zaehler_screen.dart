import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../../domain/zaehler/jahresrechnung.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../termine/terminziel.dart' show Nebenkostenziel;
import '../termine/titelhinweis.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'abrechnung_dialoge.dart';
import 'namenszelle.dart';
import 'nebenkosten_bereich.dart';
import 'nebenkostenabrechnung_dialoge.dart' show zeigeNeueAbrechnung;
import 'preis_dialoge.dart';
import 'wohnungen_anbieter.dart';
import 'wohnungsleiste.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_bereiche.dart';
import 'zaehler_dialoge.dart';
import 'zaehler_hilfen.dart';

const _monate = [
  'Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
];

enum _Bereich {
  zaehler('Zähler', 'Neuer Zähler'),
  preise('Preise', 'Neuer Preisstand'),
  ablesungen('Ablesungen', 'Neue Ablesung'),
  lieferungen('Lieferungen', 'Neue Lieferung'),
  abrechnungen('Abrechnungen', 'Abrechnung festhalten'),
  nebenkosten('Nebenkosten', 'Neue Abrechnung');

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
      Zaehlerstatus.ohneAbschlag => (StatusTyp.neutral, 'Ohne Abschlag'),
    };

/// „1 Ablesung“, „13 Ablesungen“.
String _anzahl(int n, String eins, String viele) => '$n ${n == 1 ? eins : viele}';

/// Ein Sprung aus einem anderen Modul nach „Zähler & Nebenkosten“. Er wirkt genau
/// einmal, auch wenn die App danach neu gezeichnet wird; springt jemand noch einmal
/// zum selben [ziel], ist das ein neuer.
class Nebenkostensprung {
  Nebenkostensprung(this.ziel);

  final Nebenkostenziel ziel;

  /// Noch hat ihn kein Bildschirm angenommen.
  bool get offen => _offen;
  bool _offen = true;

  /// Das Ziel beim ersten Aufruf, danach `null`.
  Nebenkostenziel? nimm() {
    if (!_offen) return null;
    _offen = false;
    return ziel;
  }
}

/// Modul Zähler & Nebenkosten nach den Figma-Screens „Zähler & Nebenkosten · …“:
/// Zähler und Vorräte mit Prognose, Preisverlauf, Ablesungen, Lieferungen,
/// Jahresabrechnungen und die Nebenkostenabrechnung.
class ZaehlerScreen extends ConsumerStatefulWidget {
  const ZaehlerScreen({super.key, this.sprung});

  /// Wohin ein anderes Modul gesprungen ist: welcher Bereich offen steht und welcher
  /// Zähler gezeigt wird. Wohnung und Abrechnung sind schon gewählt. Gibt es den
  /// Zähler nicht mehr, stehen alle da.
  final Nebenkostensprung? sprung;

  @override
  ConsumerState<ZaehlerScreen> createState() => _ZaehlerScreenState();
}

class _ZaehlerScreenState extends ConsumerState<ZaehlerScreen> {
  _Bereich _bereich = _Bereich.zaehler;

  /// Zähler, dessen Preise, Ablesungen oder Lieferungen gezeigt werden;
  /// `null`: alle.
  int? _filter;

  /// Die abgeschlossenen Zähler sind aufgeklappt; gilt, bis man das Modul verlässt.
  bool _abgeschlosseneZeigen = false;

  /// Eben angelegter Zähler, für den gleich nach den Preisen gefragt wird.
  int? _preiseFuer;

  /// Alle Bereiche teilen sich eine Rollfläche.
  final _rollen = ScrollController();

  @override
  void initState() {
    super.initState();
    _springe();
  }

  @override
  void dispose() {
    _rollen.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ZaehlerScreen alt) {
    super.didUpdateWidget(alt);
    _springe();
  }

  /// Folgt einem Sprung, der noch nicht gewirkt hat.
  void _springe() {
    final ziel = widget.sprung?.nimm();
    if (ziel == null) return;
    if (ziel.nebenkosten) {
      // Welcher Zähler in den anderen Bereichen gewählt ist, bleibt.
      _bereich = _Bereich.nebenkosten;
    } else {
      _bereich = _Bereich.zaehler;
      _filter = ziel.zaehlerId;
    }
    // Wer im offenen Modul nach unten gerollt war, landete sonst mitten im neuen
    // Bereich und sähe weder dessen Namen noch die Wohnung. Rollen geht erst nach
    // dem Zeichnen.
    if (!_rollen.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rollen.hasClients) _rollen.jumpTo(0);
    });
  }

  void _zeige(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  /// Ein neuer Zähler hat noch keinen Preis: Der Dialog dafür folgt gleich.
  Future<void> _neuerZaehler(Wohnungswahl wahl) async {
    final id = await showDialog<int>(
      context: context,
      builder: (_) => ZaehlerDialog(vorgabeWohnungId: wahl.vorgabeId),
    );
    if (id != null && mounted) setState(() => _preiseFuer = id);
  }

  /// Öffnet den Zähler mit den Wegen, die für ihn noch etwas zu tun haben.
  void _bearbeite(ZaehlerMitStand z) {
    final letzter = z.zeile.abgeschlossenAm;
    final standFehlt =
        letzter != null && z.ablesungen.every((a) => a.zeile.datum != letzter);
    final schlussFehlt = letzter != null &&
        !z.zeile.istVorrat &&
        z.zeile.abrechnungsbeginn != null &&
        z.zeile.standBeiBeginn != null &&
        z.abrechnungen.every((a) => a.zeile.bis.isBefore(letzter));
    _zeige(ZaehlerDialog(
      bisher: z.zeile,
      anhang: _anhang(z),
      onAbschliessen: letzter == null ? () => _zeige(ZaehlerAbschlussDialog(zaehler: z)) : null,
      onLetzterStand: standFehlt
          ? () => _zeige(AblesungDialog(zaehler: [z], letzterStand: true))
          : null,
      onSchlussabrechnung: schlussFehlt
          ? () => _zeige(ZaehlerabrechnungDialog(zaehler: [z], vorgabeBis: letzter))
          : null,
    ));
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
          data: (zaehler) => switch (ref.watch(wohnungswahlProvider).value) {
            // Ohne die Wahl stünden für einen Augenblick die Zähler aller Wohnungen da.
            null => const Center(child: CircularProgressIndicator()),
            final wahl => _inhalt(zaehler, wahl),
          },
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

  /// Mit [sperrgrund] steht an dem Knopf, warum er grau ist.
  Widget _kopf(VoidCallback? neu, {String? sperrgrund}) {
    // Schließt die Eingabetaste den Dialog, liegt der Fokus wieder hier; die noch
    // gehaltene Taste öffnete ihn gleich noch einmal.
    final knopf = OhneTastenwiederholung(
      child: FilledButton.icon(
        onPressed: neu,
        icon: const Icon(Icons.add, size: 20),
        label: Text(_bereich.neu),
      ),
    );
    return Modulkopf(
      titel: 'Zähler & Nebenkosten',
      untertitel: 'Zähler und Vorräte mit Preisverlauf, Ablesungen, Abrechnungen und '
          'Nebenkostenabrechnung',
      aktionen: [
        if (sperrgrund == null)
          knopf
        else
          Tooltip(
            message: sperrgrund,
            // Rechtsbündig unter dem Knopf, der am Rand des Inhalts steht.
            positionDelegate: (lage) => Offset(
              lage.target.dx + lage.targetSize.width / 2 - lage.tooltipSize.width,
              lage.target.dy + lage.targetSize.height / 2 + Mass.abstand4,
            ),
            child: knopf,
          ),
      ],
    );
  }

  Widget _inhalt(List<ZaehlerMitStand> alle, Wohnungswahl wahl) {
    final sichtbar = [for (final z in alle) if (wahl.zeigt(z.zeile.objektId)) z];
    final laufende = [for (final z in sichtbar) if (!z.istAbgeschlossen) z];
    final abgeschlossene = [for (final z in sichtbar) if (z.istAbgeschlossen) z];
    // Zum Ansehen stehen auch abgeschlossene da, hinter den laufenden.
    final gezeigte = [...laufende, ...abgeschlossene];
    final vorraete = [for (final z in gezeigte) if (z.zeile.istVorrat) z];
    final laufendeVorraete = [for (final z in laufende) if (z.zeile.istVorrat) z];
    final laufendeZaehler = [for (final z in laufende) if (!z.zeile.istVorrat) z];
    // Der Filter verweist auf einen Zähler, den es noch gibt – bei den
    // Lieferungen auf einen Vorrat.
    final zurAuswahl = _bereich == _Bereich.lieferungen ? vorraete : gezeigte;
    final filter = zurAuswahl.any((z) => z.zeile.id == _filter) ? _filter : null;
    final gefiltert = [
      for (final z in zurAuswahl)
        if (filter == null || z.zeile.id == filter) z,
    ];
    // Für einen abgeschlossenen Zähler lässt sich nichts Neues eintragen.
    final vorgabe = laufende.any((z) => z.zeile.id == filter) ? filter : null;
    final stichtag = ref.watch(stichtagProvider);
    // Nur bei „Alle“ sagt eine Zeile, zu welcher Wohnung sie gehört.
    final wohnungen = wahl.gewaehlt == null
        ? wohnungsnamenVon(wahl, [for (final z in gezeigte) z.zeile])
        : const <int, String>{};
    String leer(String ohneWahl, String Function(String wohnung) mitWahl) =>
        switch (wahl.gewaehlt) {
          null => ohneWahl,
          final w => mitWahl('Zu „${w.name}“'),
        };

    final wartet = _preiseFuer;
    // Der neue Zähler kann zu einer Wohnung gehören, die gerade nicht zu sehen ist.
    if (wartet != null && alle.any((z) => z.zeile.id == wartet)) {
      _preiseFuer = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _zeige(PreisstandDialog(
          zaehler: waehlbar(alle, (z) => z.zeile, eigener: wartet),
          vorgabeZaehlerId: wartet,
        ));
      });
    }

    // Preise und Ablesungen brauchen einen Zähler, Lieferungen einen Vorrat,
    // eine Abrechnung einen Zähler mit Abschlägen.
    // Zähler und Abrechnungen brauchen außerdem ihre Wohnung.
    final sperrgrund = switch (_bereich) {
      _Bereich.zaehler ||
      _Bereich.abrechnungen ||
      _Bereich.nebenkosten =>
        wahl.kannZuordnen ? null : wohnungenUnlesbarText,
      _ => null,
    };
    final VoidCallback? neu = switch (_bereich) {
      _ when sperrgrund != null => null,
      _Bereich.zaehler => () => _neuerZaehler(wahl),
      _Bereich.preise => laufende.isEmpty
          ? null
          : () => _zeige(PreisstandDialog(zaehler: laufende, vorgabeZaehlerId: vorgabe)),
      _Bereich.ablesungen => laufende.isEmpty
          ? null
          : () => _zeige(AblesungDialog(zaehler: laufende, vorgabeZaehlerId: vorgabe)),
      _Bereich.lieferungen => laufendeVorraete.isEmpty
          ? null
          : () => _zeige(LieferungDialog(
                vorraete: [for (final z in laufendeVorraete) z.zeile],
                vorgabeZaehlerId: vorgabe,
              )),
      _Bereich.abrechnungen => laufendeZaehler.isEmpty
          ? null
          : () => _zeige(ZaehlerabrechnungDialog(zaehler: laufendeZaehler)),
      // Bei „Alle“ schlägt der Dialog die Wohnung selbst vor.
      _Bereich.nebenkosten => () =>
          zeigeNeueAbrechnung(context, ref, wohnungId: wahl.gewaehlt?.id),
    };

    final fehlende = ohneJahresabrechnung(laufende);
    final fehltBand = [
      if (fehlende.isNotEmpty)
        FehlendeAbrechnungenBand(
          fehlende: fehlende,
          onAbrechnen: !wahl.kannZuordnen
              ? null
              : () => _zeige(ZaehlerabrechnungDialog(
                    zaehler: laufendeZaehler,
                    vorgabeZaehlerId: fehlende.first.zeile.id,
                    danach: [for (final z in fehlende) z.zeile.id],
                  )),
        ),
    ];

    final bereich = switch (_bereich) {
      _Bereich.zaehler => [
        ...fehltBand,
        _Zaehlertabelle(
          zeilen: _zaehlerzeilen(laufende, wahl),
          leerText: laufende.isEmpty && abgeschlossene.isNotEmpty
              ? 'Kein laufender Zähler.'
              : leer(
                  'Noch keine Zähler erfasst.',
                  (zu) => '$zu gibt es noch keine Zähler.',
                ),
          onTap: _bearbeite,
          onWohnung: _waehleWohnung,
        ),
        if (abgeschlossene.isNotEmpty) ..._abgeschlossene(abgeschlossene),
        ..._monatstabelle([
          for (final z in sichtbar)
            if (!z.istAbgeschlossen || z.jahr.verbrauch.any((v) => v != 0)) z,
        ]),
      ],
      _Bereich.preise => [
        ..._filterzeile([for (final z in gezeigte) z.zeile], filter, 'Alle Zähler'),
        if (gefiltert.where((z) => stromhinweisFuer(z, stichtag)).firstOrNull
            case final betroffen?)
          Stromhinweisband(
            onNeu: () => _zeige(PreisstandDialog(
              zaehler: laufende,
              vorgabeZaehlerId: betroffen.zeile.id,
              vorgabeAb: DateTime.utc(2027),
            )),
          ),
        Preistabelle(
          zaehler: gefiltert,
          stichtag: stichtag,
          wohnungen: wohnungen,
          leerText: leer(
            'Noch keine Preise erfasst.',
            (zu) => '$zu sind noch keine Preise erfasst.',
          ),
          onTap: (p) => _zeige(PreisstandDialog(
            zaehler: waehlbar(alle, (z) => z.zeile, eigener: p.zeile.zaehlerId),
            bisher: p,
          )),
        ),
        const SizedBox(height: Mass.abstand24),
        Gutschrifttabelle(
          zaehler: gefiltert,
          wohnungen: wohnungen,
          leerText: leer(
            'Noch keine Boni oder Gutschriften erfasst.',
            (zu) => '$zu sind noch keine Boni oder Gutschriften erfasst.',
          ),
          onNeu: laufende.isEmpty
              ? null
              : () => _zeige(GutschriftDialog(
                    zaehler: [for (final z in laufende) z.zeile],
                    vorgabeZaehlerId: vorgabe,
                  )),
          onTap: (g) => _zeige(GutschriftDialog(
            zaehler: waehlbar(
              [for (final z in alle) z.zeile],
              (z) => z,
              eigener: g.zaehlerId,
            ),
            bisher: g,
          )),
        ),
      ],
      _Bereich.ablesungen => [
        ..._filterzeile([for (final z in gezeigte) z.zeile], filter, 'Alle Zähler'),
        _Ablesungstabelle(
          zaehler: gefiltert,
          wohnungen: wohnungen,
          leerText: leer(
            'Noch keine Ablesungen erfasst.',
            (zu) => '$zu sind noch keine Ablesungen erfasst.',
          ),
          onTap: (a) => _zeige(AblesungDialog(
            zaehler: waehlbar(alle, (z) => z.zeile, eigener: a.zeile.zaehlerId),
            bisher: a.zeile,
          )),
        ),
        const SizedBox(height: Mass.abstand12),
        Text(
          'Kosten: Verbrauch zum jeweils gültigen Preis – bei einem Preiswechsel zwischen '
          'zwei Ablesungen nach Tagen aufgeteilt – samt anteiligem Grundpreis.'
          '${gefiltert.any((z) => z.quote != null) ? ' Die Kosten stehen hier voll, '
              'nicht nur mit unserem Anteil.' : ''}',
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
          wohnungen: wohnungen,
          leerText: alle.any((z) => z.zeile.istVorrat)
              ? leer(
                  'Noch keine Lieferungen erfasst.',
                  (zu) => '$zu sind noch keine Lieferungen erfasst.',
                )
              : 'Lieferungen gehören zu einem Vorrat wie Heizöl oder Pellets – lege ihn '
                  'im Bereich „Zähler“ an.',
          onTap: (l) => _zeige(LieferungDialog(
            vorraete: waehlbar(
              [for (final z in alle) if (z.zeile.istVorrat) z.zeile],
              (z) => z,
              eigener: l.zaehlerId,
            ),
            bisher: l,
          )),
        ),
      ],
      _Bereich.abrechnungen => [
        ...fehltBand,
        Abrechnungstabelle(
          zaehler: [for (final z in gezeigte) if (!z.zeile.istVorrat) z],
          wohnungen: wohnungen,
          leerText: leer(
            'Noch keine Abrechnung festgehalten.',
            (zu) => '$zu ist noch keine Abrechnung festgehalten.',
          ),
          onTap: (a) => _zeige(ZaehlerabrechnungDialog(
            zaehler: [for (final z in alle) if (z.zeile.id == a.zaehlerId) z],
            bisher: a,
          )),
        ),
      ],
      _Bereich.nebenkosten => [const NebenkostenBereich()],
    };

    return SingleChildScrollView(
      controller: _rollen,
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: neu,
            child: _kopf(neu, sperrgrund: sperrgrund),
          ),
          const SizedBox(height: Mass.abstand24),
          if (wahl.mehrere || wahl.fehler != null) ...[
            const Wohnungsleiste(),
            const SizedBox(height: Mass.abstand24),
          ],
          if (_bereich == _Bereich.nebenkosten)
            const NebenkostenKennzahlen()
          else ...[
            _Kennzahlen(zaehler: laufende, stichtag: stichtag),
            const SizedBox(height: Mass.abstand24),
          ],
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
          // Schließt die Eingabetaste einen Dialog, liegt der Fokus wieder auf der Zeile
          // oder dem Knopf, der ihn geöffnet hat; die noch gehaltene Taste öffnete ihn
          // gleich noch einmal.
          OhneTastenwiederholung(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: bereich,
            ),
          ),
        ],
      ),
    );
  }

  /// Der Klick auf eine Zwischenzeile zeigt nur noch diese Wohnung.
  Future<void> _waehleWohnung(Wohnung wohnung) async {
    final melder = ScaffoldMessenger.of(context);
    try {
      await ref.read(wohnungsspeicherProvider.notifier).waehle(wohnung.id);
    } catch (fehler) {
      melder
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Die Auswahl ließ sich nicht merken. (${fehlerKurz(fehler)})'),
        ));
    }
  }

  /// Der Knopf für die abgeschlossenen und, aufgeklappt, ihre eigene Tabelle.
  List<Widget> _abgeschlossene(List<ZaehlerMitStand> zaehler) => [
        const SizedBox(height: Mass.abstand8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _abgeschlosseneZeigen = !_abgeschlosseneZeigen),
            child: Text(
              _abgeschlosseneZeigen
                  ? 'Abgeschlossene ausblenden'
                  : 'Abgeschlossene anzeigen (${zaehler.length})',
            ),
          ),
        ),
        if (_abgeschlosseneZeigen) ...[
          const SizedBox(height: Mass.abstand8),
          _Abgeschlossenentabelle(zaehler: zaehler, onTap: _bearbeite),
        ],
      ];

  List<Widget> _monatstabelle(List<ZaehlerMitStand> zaehler) => [
        if (zaehler.isNotEmpty) ...[
          const SizedBox(height: Mass.abstand24),
          _Verbrauchstabelle(zaehler: zaehler, jahr: ref.watch(planjahrProvider)),
        ],
      ];
}

/// „3 Zähler · 1 Vorrat“; ohne beides „0 Zähler“.
String _bestand(Iterable<ZaehlerMitStand> zaehler) {
  final vorraete = zaehler.where((z) => z.zeile.istVorrat).length;
  final uebrige = zaehler.length - vorraete;
  return [
    if (uebrige > 0 || vorraete == 0) '$uebrige Zähler',
    if (vorraete > 0) _anzahl(vorraete, 'Vorrat', 'Vorräte'),
  ].join(' · ');
}

/// Summen über alle laufenden Zähler – mit dem Anteil, der auf den Haushalt
/// entfällt – und die nächste anstehende Ablesung.
class _Kennzahlen extends StatelessWidget {
  const _Kennzahlen({required this.zaehler, required this.stichtag});

  final List<ZaehlerMitStand> zaehler;
  final DateTime stichtag;

  double _summe(double? Function(ZaehlerStand stand) wert) => zaehler.fold(
        0,
        (s, z) => switch (wert(z.stand)) { null => s, final v => s + z.haushalt(v) },
      );

  (String, String) _ergebnis() {
    final nurZaehler = zaehler.where((z) => !z.zeile.istVorrat);
    if (nurZaehler.isNotEmpty &&
        nurZaehler.every((z) => z.stand.status == Zaehlerstatus.ohneAbschlag)) {
      return ('–', 'ohne Abschlag');
    }
    // Ein Vorrat hat keine Abschläge und damit kein Ergebnis.
    final ergebnis = _summe((s) => s.prognoseErgebnis);
    return (
      betragText(ergebnis, vorzeichen: true),
      zaehler.every((z) => z.stand.prognoseErgebnis == null)
          ? 'noch keine Prognose'
          : ergebnis < 0
              ? 'Nachzahlung'
              : 'Guthaben',
    );
  }

  (String, String) _naechsteAblesung() {
    final mitTermin = zaehler.where((z) => z.stand.naechsteAblesung != null).toList()
      ..sort((a, b) => a.stand.naechsteAblesung!.compareTo(b.stand.naechsteAblesung!));
    final naechste = mitTermin.firstOrNull;
    if (naechste == null) {
      return (
        '–',
        zaehler.any((z) => z.ablesungen.isNotEmpty)
            ? 'keine Erinnerung eingestellt'
            : 'noch keine Ablesung erfasst',
      );
    }
    final tag = naechste.stand.naechsteAblesung!;
    return (
      datumText(tag),
      '${naechste.zeile.name}${tag.isBefore(stichtag) ? ' · überfällig' : ''}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final (ergebnis, ergebnisZusatz) = _ergebnis();
    final (tag, tagZusatz) = _naechsteAblesung();
    final unserAnteil = zaehler.any((z) => z.quote != null);
    return LayoutBuilder(
      builder: (context, grenzen) {
        final breite = (grenzen.maxWidth - 3 * Mass.abstand16) / 4;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                (
                  'Abschläge im Jahr',
                  betragText(_summe((s) => s.abschlaegeJahr)),
                  '${_bestand(zaehler)}${unserAnteil ? ' · unser Anteil' : ''}',
                ),
                (
                  'Kosten laut Prognose',
                  betragText(_summe((s) => s.prognoseJahreskosten)),
                  'Verbrauch hochgerechnet',
                ),
                ('Erwartetes Ergebnis', ergebnis, ergebnisZusatz),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: KpiKarte(
                    bezeichnung: bezeichnung,
                    wert: wert,
                    zusatz: zusatz,
                    umbrechen: true,
                  ),
                ),
              ],
              const SizedBox(width: Mass.abstand16),
              Expanded(child: _namenskarte(context, tag, tagZusatz, breite)),
            ],
          ),
        );
      },
    );
  }

  /// Unter dem Tag steht ein Name in einer Zeile; ist sie zu kurz, nennt ihn der
  /// Tooltip. Gemessen wird hier, weil die gleich hohen Karten in ihrem Inneren
  /// keinen LayoutBuilder vertragen.
  Widget _namenskarte(BuildContext context, String tag, String name, double breite) {
    final karte = KpiKarte(
      bezeichnung: 'Nächste Ablesung',
      wert: tag,
      zusatz: name,
      umbrechen: true,
      zusatzEinzeilig: true,
    );
    final maler = TextPainter(
      text: TextSpan(
        text: name,
        style: DefaultTextStyle.of(context).style.merge(Theme.of(context).textTheme.bodySmall),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    // Innenrand und Rahmen der Karte.
    final passt = maler.width <= breite - 2 * Mass.abstand20 - 2;
    maler.dispose();
    return passt
        ? karte
        : Tooltip(message: name, excludeFromSemantics: true, child: karte);
  }
}

/// Eine Zeile der Zählertabelle: ein Zähler oder, vor den Zählern einer
/// Wohnung, deren Zwischenzeile.
sealed class _Zeile {
  const _Zeile();
}

class _Zaehlerzeile extends _Zeile {
  const _Zaehlerzeile(this.zaehler);
  final ZaehlerMitStand zaehler;

  /// Die Lage der Jahresrechnung, wenn sie einen zweiten Chip wert ist.
  Jahresrechnungslage? get offeneRechnung => switch (zaehler.jahresrechnung) {
        final lage? when lage.stufe != Jahresrechnungsstufe.laeuft => lage,
        _ => null,
      };
}

class _Wohnungszeile extends _Zeile {
  const _Wohnungszeile(this.wohnung, this.bestand);

  /// `null`: „Ohne Wohnung“.
  final Wohnung? wohnung;
  final String bestand;
}

/// Die Zeilen der Tabelle: bei „Alle“ und mehreren Wohnungen nach Wohnung
/// gruppiert, Zähler ohne lesbare Wohnung zuletzt.
List<_Zeile> _zaehlerzeilen(List<ZaehlerMitStand> zaehler, Wohnungswahl wahl) {
  if (!wahl.mehrere || wahl.gewaehlt != null) {
    return [for (final z in zaehler) _Zaehlerzeile(z)];
  }
  final ids = {for (final w in wahl.alle) w.id};
  return [
    for (final w in <Wohnung?>[...wahl.alle, null])
      if ([
        for (final z in zaehler)
          if (w == null ? !ids.contains(z.zeile.objektId) : z.zeile.objektId == w.id) z,
      ]
          case final gruppe when gruppe.isNotEmpty) ...[
        _Wohnungszeile(w, _bestand(gruppe)),
        for (final z in gruppe) _Zaehlerzeile(z),
      ],
  ];
}

const _zaehlerspalten = [
  Tabellenspalte('Zähler oder Vorrat'),
  Tabellenspalte('Letzte Ablesung', breite: 130, rechts: true),
  Tabellenspalte('Verbrauch', breite: 130, rechts: true),
  Tabellenspalte('Kosten', breite: 160, rechts: true),
  Tabellenspalte('Ergebnis', breite: 110, rechts: true),
  Tabellenspalte('Status', breite: 170),
  Tabellenspalte('', breite: 20),
];

const _weiter = Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer);

Namenszelle _namenszelle(ZaehlerMitStand z, {Color farbe = AppFarben.textPrimaer}) => Namenszelle(
      z.zeile.name,
      farbe: farbe,
      unten: [
        z.zeile.medium,
        if (z.zeile.istVorrat) 'Vorrat',
        if (z.zeile.zaehlernummer.isNotEmpty) z.zeile.zaehlernummer,
      ].join(' · '),
      fest: switch (z.quote) { null => '', final q => ' · Anteil ${quotentext(q)}' },
    );

/// Der Stand, wie er am Zähler steht – nach einem Wechsel der des neuen.
Zweizeilig _letzteAblesung(ZaehlerMitStand z, {Color farbe = AppFarben.textPrimaer}) {
  final letzte = z.ablesungen.lastOrNull?.zeile;
  return Zweizeilig(
    letzte == null ? '–' : mengeText(letzte.neuerStand ?? letzte.stand, z.zeile.einheit),
    letzte == null ? 'noch keine' : 'am ${datumText(letzte.datum)}',
    rechts: true,
    obenFarbe: farbe,
  );
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Zählerzeile“.
class _Zaehlertabelle extends StatelessWidget {
  const _Zaehlertabelle({
    required this.zeilen,
    required this.leerText,
    required this.onTap,
    required this.onWohnung,
  });

  final List<_Zeile> zeilen;
  final String leerText;
  final ValueChanged<ZaehlerMitStand> onTap;
  final ValueChanged<Wohnung> onWohnung;

  @override
  Widget build(BuildContext context) => Datentabelle(
        rollend: false,
        zeilenhoehe: 56,
        // Zwei Chips übereinander brauchen etwas mehr Luft.
        hoeheVon: (i) => switch (zeilen[i]) {
          _Zaehlerzeile(offeneRechnung: _?) => 64,
          _ => 56,
        },
        mindestbreite: 1000,
        leerText: leerText,
        hervorgehoben: (i) => zeilen[i] is _Wohnungszeile,
        kopflinie: zeilen.firstOrNull is _Wohnungszeile,
        spalten: _zaehlerspalten,
        zeilen: zeilen.length,
        onTap: (i) => switch (zeilen[i]) {
          _Zaehlerzeile(:final zaehler) => onTap(zaehler),
          _Wohnungszeile(:final wohnung?) => onWohnung(wohnung),
          _Wohnungszeile() => null,
        },
        zellen: (context, i) => switch (zeilen[i]) {
          _Wohnungszeile(:final wohnung, :final bestand) => [
              Namenszelle(
                wohnung?.name ?? 'Ohne Wohnung',
                unten: bestand,
                hinweis: wohnung?.name,
              ),
              for (var s = 1; s < _zaehlerspalten.length; s++) const SizedBox.shrink(),
            ],
          final _Zaehlerzeile zeile => _zellen(context, zeile),
        },
      );

  List<Widget> _zellen(BuildContext context, _Zaehlerzeile zeile) {
    final zaehler = zeile.zaehler;
    final z = zaehler.zeile;
    final s = zaehler.stand;
    final (typ, statustext) = _status(s);
    final ergebnis = switch (s.prognoseErgebnis) { null => null, final e => zaehler.haushalt(e) };
    final preis = zaehler.einheitspreis;
    return [
      _namenszelle(zaehler),
      _letzteAblesung(zaehler),
      Zweizeilig(
        s.prognoseJahresverbrauch == null
            ? '–'
            : mengeText(s.prognoseJahresverbrauch!, z.einheit, ganz: true),
        'pro Jahr',
        rechts: true,
      ),
      Zweizeilig(
        s.prognoseJahreskosten == null
            ? '–'
            : betragText(zaehler.haushalt(s.prognoseJahreskosten!)),
        !z.istVorrat
            ? 'Abschläge ${betragText(zaehler.haushalt(s.abschlaegeJahr))}'
            : preis == null
                ? 'noch keine Lieferung'
                : 'Ø ${preis.isFinite
                    ? preisJeEinheit(preis, inCent: false, einheit: z.einheit)
                    : '–'}',
        rechts: true,
        ganz: true,
      ),
      Text(
        ergebnis == null ? '–' : betragText(ergebnis, vorzeichen: true),
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: (ergebnis ?? 0) < 0 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
            ),
      ),
      switch (zeile.offeneRechnung) {
        null => StatusChip(typ: typ, text: statustext),
        final lage => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StatusChip(typ: typ, text: statustext),
              const SizedBox(height: 2),
              _Rechnungschip(lage: lage),
            ],
          ),
      },
      _weiter,
    ];
  }
}

/// „Rechnung erwartet“ oder „Abrechnung fehlt“ unter dem Status, mit dem Tag und
/// seiner Bedeutung im Tooltip. Er geht auch auf, wenn man mit der
/// Tabulatortaste hierher kommt; die Eingabetaste öffnet wie auf der Zeile den
/// Zähler.
class _Rechnungschip extends StatefulWidget {
  const _Rechnungschip({required this.lage});

  final Jahresrechnungslage lage;

  @override
  State<_Rechnungschip> createState() => _RechnungschipState();
}

class _RechnungschipState extends State<_Rechnungschip> {
  final _tooltip = GlobalKey<TooltipState>();
  var _fokus = false;

  void _fokusGewechselt(bool fokus) {
    if (!mounted) return;
    setState(() => _fokus = fokus);
    if (!fokus) {
      Tooltip.dismissAllToolTips();
      return;
    }
    // Erst nach dem Bild: Der Fokus kann den Chip gerade ins Bild gerollt haben.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _fokus) _tooltip.currentState?.ensureTooltipVisible();
    });
  }

  @override
  Widget build(BuildContext context) {
    final fehlt = widget.lage.stufe == Jahresrechnungsstufe.fehlt;
    return Focus(
      onFocusChange: _fokusGewechselt,
      child: Tooltip(
        key: _tooltip,
        message: jahresrechnungHinweis(widget.lage),
        constraints: const BoxConstraints(maxWidth: 360),
        child: Container(
          foregroundDecoration: _fokus
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(Mass.radiusKlein),
                  border: Border.all(color: AppFarben.primaer, width: 2),
                )
              : null,
          child: StatusChip(
            typ: fehlt ? StatusTyp.warnung : StatusTyp.neutral,
            text: fehlt ? 'Abrechnung fehlt' : 'Rechnung erwartet',
          ),
        ),
      ),
    );
  }
}

/// Die abgeschlossenen Zähler in der Nebenfarbe: Sie zählen nirgends mehr mit.
class _Abgeschlossenentabelle extends StatelessWidget {
  const _Abgeschlossenentabelle({required this.zaehler, required this.onTap});

  final List<ZaehlerMitStand> zaehler;
  final ValueChanged<ZaehlerMitStand> onTap;

  @override
  Widget build(BuildContext context) {
    const farbe = AppFarben.textSekundaer;
    final strich = Text(
      '–',
      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: farbe),
    );
    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1000,
      spalten: _zaehlerspalten,
      zeilen: zaehler.length,
      onTap: (i) => onTap(zaehler[i]),
      zellen: (context, i) => [
        _namenszelle(zaehler[i], farbe: farbe),
        _letzteAblesung(zaehler[i], farbe: farbe),
        strich,
        strich,
        strich,
        Zweizeilig(
          'Abgeschlossen',
          'am ${datumText(zaehler[i].zeile.abgeschlossenAm!)}',
          obenFarbe: farbe,
        ),
        _weiter,
      ],
    );
  }
}

/// Verbrauch je Zähler und Monat des Planjahres (Blatt Verbrauchsanalyse), mit
/// vollen Kosten auch bei einem Anteil: Sie reichen in vergangene Jahre.
class _Verbrauchstabelle extends StatelessWidget {
  const _Verbrauchstabelle({required this.zaehler, required this.jahr});

  final List<ZaehlerMitStand> zaehler;
  final int? jahr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    String wert(double v) => v == 0 || !v.isFinite ? '–' : zahlKurz(v.roundToDouble());
    final mitAnteil = zaehler.any((z) => z.quote != null);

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
              'aus den Ablesungen · Kosten samt anteiligem Grundpreis'
              '${mitAnteil ? ' · voller Betrag' : ''}',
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
        final name = einheit.isEmpty ? z.zeile.name : '${z.zeile.name} ($einheit)';
        final kosten = z.jahr.summeGesamtkosten;
        return [
          Titelhinweis(
            titel: name,
            stil: normal,
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
          ),
          for (final v in z.jahr.verbrauch) Text(wert(v), style: normal),
          Text(wert(z.jahr.summeVerbrauch), style: betont),
          Text(kosten.isFinite ? euroGanz(kosten) : '–', style: betont),
        ];
      },
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Ablesungszeile“, neueste zuerst.
class _Ablesungstabelle extends StatelessWidget {
  const _Ablesungstabelle({
    required this.zaehler,
    required this.wohnungen,
    required this.leerText,
    required this.onTap,
  });

  final List<ZaehlerMitStand> zaehler;

  /// Je Zähler die Wohnung unter seinem Namen; leer, wenn nur eine zu sehen ist.
  final Map<int, String> wohnungen;
  final String leerText;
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
      zeilenhoehe: wohnungen.isEmpty ? 48 : 56,
      // Schmaler bliebe für den Namen des Zählers nichts übrig.
      mindestbreite: 1112,
      leerText: leerText,
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Zähler'),
        Tabellenspalte('Zählerstand', breite: 130, rechts: true),
        Tabellenspalte('Verbrauch', breite: 120, rechts: true),
        Tabellenspalte('Tage', breite: 60, rechts: true),
        Tabellenspalte('Ø pro Tag', breite: 100, rechts: true),
        Tabellenspalte('Kosten', breite: 100, rechts: true),
        Tabellenspalte('Notiz', breite: 160),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].ablesung),
      zellen: (context, i) {
        final (:zaehler, :ablesung) = zeilen[i];
        final v = ablesung.verbrauch;
        final einheit = zaehler.einheit;
        final notiz = ablesungsnotiz(ablesung.zeile, einheit);
        return [
          Text(datumText(v.datum), style: sekundaer),
          Namenszelle(zaehler.name, unten: wohnungen[zaehler.id] ?? ''),
          // Der Stand, wie er abgelesen wurde; der Verbrauch läuft über einen
          // Zählerwechsel und über Lieferungen hinweg.
          Text(mengeText(ablesung.zeile.stand, einheit), style: primaer),
          Text(v.verbrauch == null ? '–' : mengeText(v.verbrauch!, einheit), style: primaer),
          Text(v.tage == null ? '–' : '${v.tage}', style: sekundaer),
          Text(v.proTag == null ? '–' : mengeProTagText(v.proTag!, einheit), style: sekundaer),
          Text(v.gesamtkosten == null ? '–' : betragText(v.gesamtkosten!), style: primaer),
          Titelhinweis(
            titel: notiz.isEmpty ? '–' : notiz,
            stil: sekundaer,
            child: Text(
              notiz.isEmpty ? '–' : notiz,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sekundaer,
            ),
          ),
          _weiter,
        ];
      },
    );
  }
}
