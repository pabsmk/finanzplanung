import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/runden.dart' as excel;
import '../../core/format.dart';
import '../../domain/baufinanzierung/baufinanzierung.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import 'baufinanzierung_anbieter.dart';
import 'baufinanzierung_dialog.dart';
import 'baufinanzierung_texte.dart';
import 'verlauf_diagramm.dart';

const _untertitel = 'Zinsbindung, Anschlussfinanzierung und Tilgungsverlauf des Annuitätendarlehens';

const _tipps = [
  'Die Tabelle rechnet mit der Restschuld am Ende der Zinsbindung und der gewünschten '
      'Restlaufzeit.',
  '„Rate bei gleicher Tilgung“ setzt die anfängliche Tilgung fort; „Laufzeit bei heutiger '
      'Rate“ zeigt, wie lange die heutige Rate dann noch läuft.',
  'Forward-Darlehen sichern den Zins schon vor dem Ende der Zinsbindung, meist gegen einen '
      'Aufschlag.',
  'Nach zehn Jahren ist jedes Darlehen mit sechs Monaten Frist kündbar (§ 489 BGB).',
];

enum _Bereich {
  anschluss('Anschluss'),
  verlauf('Tilgungsverlauf');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

String _zins(double anteil) => prozent(anteil, nachkommastellen: 2);

String _jahre(int jahre) => jahre == 1 ? '1 Jahr' : '$jahre Jahre';

/// Der Hinweis zur Zinsbindung (Blatt Baufinanzierung, C20).
String _hinweis(Baufinanzierung b) {
  if (b.restschuldEnde == 0) return 'Das Darlehen ist bis zum Ende der Zinsbindung getilgt.';
  return switch (b.status) {
    Bindungsstatus.abgelaufen => 'Die Zinsbindung ist abgelaufen – Konditionen prüfen.',
    Bindungsstatus.anschlussVergleichen =>
      'Die Zinsbindung endet ${zinsbindungEndetText(b)} – Forward-Darlehen und Anschlussangebote '
          'jetzt vergleichen.',
    Bindungsstatus.laeuft =>
      'Noch ${zahlKurz(b.jahreBisEnde)} Jahre Zinsbindung – ab fünf Jahren vor dem Ende lohnt '
          'der Vergleich von Anschlussangeboten.',
  };
}

/// Modul Baufinanzierung nach den Figma-Screens „Baufinanzierung · …“:
/// Darlehen, Anschlussrate je Zinssatz und jährlicher Tilgungsverlauf.
class BaufinanzierungScreen extends ConsumerStatefulWidget {
  const BaufinanzierungScreen({super.key});

  @override
  ConsumerState<BaufinanzierungScreen> createState() => _BaufinanzierungScreenState();
}

class _BaufinanzierungScreenState extends ConsumerState<BaufinanzierungScreen> {
  _Bereich _bereich = _Bereich.anschluss;

  void _bearbeiten([Baudarlehen? bisher]) => showDialog<void>(
        context: context,
        builder: (_) => BaufinanzierungDialog(bisher: bisher),
      );

  @override
  Widget build(BuildContext context) {
    return ref.watch(baufinanzierungProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Die Baufinanzierung konnte nicht berechnet werden: $fehler')),
          data: (b) => SingleChildScrollView(
            padding:
                const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: b == null ? _leer() : _inhalt(b),
            ),
          ),
        );
  }

  List<Widget> _leer() => [
        const Modulkopf(titel: 'Baufinanzierung', untertitel: _untertitel),
        const SizedBox(height: Mass.abstand24),
        Align(
          alignment: Alignment.topCenter,
          child: Leerzustand(
            icon: Icons.home_outlined,
            titel: 'Noch keine Baufinanzierung erfasst',
            erklaerung: 'Trage dein Annuitätendarlehen ein. Daraus entstehen Restschuld, Ende '
                'der Zinsbindung, Anschlussrate je Zinssatz und der Tilgungsverlauf.',
            aktion: 'Darlehen erfassen',
            onAktion: _bearbeiten,
          ),
        ),
      ];

  List<Widget> _inhalt(Baufinanzierung b) {
    final d = b.darlehen;
    final letzteRate = b.letzteRate;

    return [
      Modulkopf(
        titel: 'Baufinanzierung',
        untertitel: _untertitel,
        aktionen: [
          FilledButton(onPressed: () => _bearbeiten(d), child: const Text('Darlehen bearbeiten')),
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      Row(
        children: [
          for (final (i, (bezeichnung, wert, zusatz)) in [
            (
              'Restschuld heute',
              euro(b.restschuldHeute),
              '${b.gezahlteRaten} von ${b.ratenZinsbindung} Raten fällig',
            ),
            ('Ende der Zinsbindung', datumText(b.endeZinsbindung), zinsbindungEndetText(b)),
            (
              'Restschuld am Ende',
              euro(b.restschuldEnde),
              '${prozent(b.getilgt, nachkommastellen: 1)} des Darlehens getilgt',
            ),
            (
              'Rate im Stressfall',
              euro(b.stressRate),
              '${euroMitVorzeichen(b.stressMehrbelastung)} bei ${_zins(d.stressZins)} Zins',
            ),
          ].indexed) ...[
            if (i > 0) const SizedBox(width: Mass.abstand16),
            Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
          ],
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      Hinweisband(
        typ: zinsbindungTyp(b),
        text: _hinweis(b),
        zusatz: 'Nach 10 Jahren immer kündbar (§ 489 BGB)',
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
        _Bereich.anschluss => [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Darlehen',
                    zeilen: [
                      ('In der Planung berücksichtigen', d.aktiv ? 'Ja' : 'Nein'),
                      ('Darlehensbetrag', euro(d.darlehen)),
                      (
                        'Sollzins · anfängliche Tilgung',
                        '${_zins(d.sollzins)} · ${_zins(d.tilgung)}',
                      ),
                      ('Erste Rate', datumText(d.ersteRate)),
                      (
                        'Zinsbindung',
                        '${_jahre(d.bindungJahre)} bis ${datumText(b.endeZinsbindung)}',
                      ),
                      ('Sondertilgung pro Jahr', euro(d.sondertilgung)),
                      ('Monatsrate', euro(b.rate)),
                      ('Zinsen während der Zinsbindung', euro(b.zinsenBindung)),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Anschlussfinanzierung',
                    zeilen: [
                      ('Restschuld am Ende der Zinsbindung', euro(b.restschuldEnde)),
                      ('Gewünschte Restlaufzeit', _jahre(d.restlaufzeitJahre)),
                      ('Anschlusszins für den Tilgungsverlauf', _zins(d.anschlussZins)),
                      (
                        'Anschlussrate',
                        '${euro(b.anschlussrate)} · ${euroMitVorzeichen(b.anschlussrate - b.rate)}',
                      ),
                      ('Stress-Zins für Szenarien', _zins(d.stressZins)),
                      (
                        'Rate im Stressfall',
                        '${euro(b.stressRate)} · ${euroMitVorzeichen(b.stressMehrbelastung)}',
                      ),
                      (
                        'Voraussichtlich schuldenfrei',
                        letzteRate == null
                            ? 'nicht in $maxVerlaufsjahre Jahren'
                            : monatText(letzteRate),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            _Anschlusstabelle(b),
            const SizedBox(height: Mass.abstand24),
            const _Tippkarte(),
          ],
        _Bereich.verlauf => [
            _Diagrammkarte(b),
            const SizedBox(height: Mass.abstand24),
            _Verlaufstabelle(b),
          ],
      },
    ];
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Anschlusszeile“: die Anschlussrate
/// der Restschuld bei verschiedenen Zinssätzen.
class _Anschlusstabelle extends StatelessWidget {
  const _Anschlusstabelle(this.b);

  final Baufinanzierung b;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final restlaufzeit = _jahre(b.darlehen.restlaufzeitJahre);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      // Die festen Spalten brauchen samt Abständen fast 1000; darunter bliebe
      // für die freie Spalte kein Platz, und die Zeile liefe über.
      mindestbreite: 1100,
      kopf: Tabellenkopf(
        'Anschlussrate je Zinssatz',
        'Restschuld ${euro(b.restschuldEnde)} · $restlaufzeit Restlaufzeit',
      ),
      spalten: [
        const Tabellenspalte('Anschlusszins'),
        const Tabellenspalte('', breite: 150),
        Tabellenspalte('Rate für $restlaufzeit', breite: 130, rechts: true),
        const Tabellenspalte('Mehr / weniger als heute', breite: 150, rechts: true),
        const Tabellenspalte('Rate bei gleicher Tilgung', breite: 160, rechts: true),
        const Tabellenspalte('Laufzeit bei heutiger Rate', breite: 160, rechts: true),
        const Tabellenspalte('Zinskosten Anschluss', breite: 140, rechts: true),
      ],
      zeilen: b.anschluss.length,
      zellen: (context, i) {
        final v = b.anschluss[i];
        final laufzeit = v.laufzeitJahre;
        return [
          Text(_zins(v.zins), style: primaer),
          if (v.heutigerZins)
            const StatusChip(typ: StatusTyp.info, text: 'Heutiger Zins')
          else if (v.anschlussZins)
            const StatusChip(typ: StatusTyp.positiv, text: 'Anschlusszins')
          else if (v.stressZins)
            const StatusChip(typ: StatusTyp.warnung, text: 'Stress-Zins')
          else
            const SizedBox.shrink(),
          Text(euro(v.rate), style: betont),
          Text(euroMitVorzeichen(v.differenz), style: primaer),
          Text(euro(v.rateGleicheTilgung), style: sekundaer),
          Text(
            laufzeit == null ? 'nie' : '${zahlKurz(excel.round(laufzeit, 1))} Jahre',
            style: sekundaer,
          ),
          Text(euro(v.zinskosten), style: primaer),
        ];
      },
    );
  }
}

/// Figma: „Karte · Restschuld je Darlehensjahr“.
class _Diagrammkarte extends StatelessWidget {
  const _Diagrammkarte(this.b);

  final Baufinanzierung b;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final d = b.darlehen;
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
                    'Restschuld am Ende jedes Darlehensjahres',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                _Legende('Zinsbindung ${_zins(d.sollzins)}', VerlaufDiagramm.farbeZinsbindung),
                // Ohne Restschuld gibt es keinen Anschluss.
                if (b.verlauf.any((j) => !j.inZinsbindung)) ...[
                  const SizedBox(width: Mass.abstand16),
                  _Legende('Anschluss ${_zins(d.anschlussZins)}', VerlaufDiagramm.farbeAnschluss),
                ],
              ],
            ),
            const SizedBox(height: Mass.abstand16),
            SizedBox(height: 200, child: VerlaufDiagramm(darlehen: d.darlehen, verlauf: b.verlauf)),
          ],
        ),
      ),
    );
  }
}

class _Legende extends StatelessWidget {
  const _Legende(this.text, this.farbe);

  final String text;
  final Color farbe;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: farbe, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      ],
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Verlaufszeile“: Zinsen, Tilgung
/// und Restschuld je Darlehensjahr.
class _Verlaufstabelle extends StatelessWidget {
  const _Verlaufstabelle(this.b);

  final Baufinanzierung b;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final letzteRate = b.letzteRate;

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      // Die festen Spalten brauchen samt Abständen fast 1000; darunter bliebe
      // für die freie Spalte kein Platz, und die Zeile liefe über.
      mindestbreite: 1100,
      kopf: Tabellenkopf(
        'Tilgungsverlauf je Darlehensjahr',
        [
          _jahre(b.verlauf.length),
          'Zinsen gesamt ${euro(b.zinsenGesamt)}',
          letzteRate == null
              ? 'nach $maxVerlaufsjahre Jahren nicht getilgt'
              : 'letzte Rate ${monatText(letzteRate)}',
        ].join(' · '),
      ),
      spalten: const [
        Tabellenspalte('Nr.', breite: 32),
        Tabellenspalte('Jahr'),
        Tabellenspalte('Zinssatz', breite: 110, rechts: true),
        Tabellenspalte('Rate / Monat', breite: 120, rechts: true),
        Tabellenspalte('Zinsen', breite: 130, rechts: true),
        Tabellenspalte('Tilgung inkl. Sondertilgung', breite: 170, rechts: true),
        Tabellenspalte('Restschuld Jahresende', breite: 150, rechts: true),
        Tabellenspalte('Phase', breite: 144),
      ],
      zeilen: b.verlauf.length,
      zellen: (context, i) {
        final j = b.verlauf[i];
        return [
          Text('${j.nr}', style: sekundaer),
          Text('${j.jahr}', style: primaer),
          Text(_zins(j.zins), style: sekundaer),
          Text(euro(j.rate), style: primaer),
          Text(euro(j.zinsen), style: primaer),
          Text(euro(j.tilgung), style: primaer),
          Text(euro(j.restschuld), style: betont),
          if (j.inZinsbindung)
            const StatusChip(typ: StatusTyp.info, text: 'Zinsbindung')
          else
            const StatusChip(typ: StatusTyp.neutral, text: 'Anschluss'),
        ];
      },
    );
  }
}

/// Figma: „Karte · Gut zu wissen“.
class _Tippkarte extends StatelessWidget {
  const _Tippkarte();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gut zu wissen', style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
            const SizedBox(height: Mass.abstand8),
            for (final tipp in _tipps)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '• $tipp',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
