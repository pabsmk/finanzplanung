import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../../domain/vertraege/zahlungscheck.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import 'vertrag_dialog.dart';
import 'vertraege_anbieter.dart';
import 'zahlung_dialog.dart';

enum _Filter {
  alle('Alle'),
  aktiv('Aktiv'),
  gekuendigt('Gekündigt'),
  fristBald('Frist läuft bald ab');

  const _Filter(this.bezeichnung);
  final String bezeichnung;

  bool passt(VertragMitStand v) => switch (this) {
        _Filter.alle => true,
        _Filter.aktiv => v.aktiv,
        _Filter.gekuendigt => !v.aktiv,
        _Filter.fristBald => v.fristen.hinweis == VertragsHinweis.fristLaeuftBaldAb,
      };
}

/// Chip der Spalte „Kündigungsfrist“.
(StatusTyp, String) _fristChip(VertragMitStand v) {
  final tage = v.fristen.tageBisFrist;
  return switch (v.fristen.hinweis) {
    VertragsHinweis.gekuendigt => (StatusTyp.neutral, 'Gekündigt'),
    VertragsHinweis.abgelaufen => (StatusTyp.kritisch, 'Abgelaufen – prüfen'),
    VertragsHinweis.fristLaeuftBaldAb => (
        StatusTyp.warnung,
        tage == 0 ? 'Frist endet heute' : 'Frist in $tage ${tage == 1 ? 'Tag' : 'Tagen'}',
      ),
    VertragsHinweis.ok => tage == null
        ? (StatusTyp.neutral, 'Kein Beginn erfasst')
        : (StatusTyp.positiv, 'OK · $tage Tage'),
  };
}

/// Chip der Spalte „Zahlungscheck“.
(StatusTyp, String) _zahlungChip(Zahlungscheck check) => switch (check) {
      Zahlungscheck.nichtAktiv => (StatusTyp.neutral, '–'),
      Zahlungscheck.keineZahlung => (StatusTyp.neutral, 'Keine Zahlung erfasst'),
      Zahlungscheck.ueberfaellig => (StatusTyp.kritisch, 'Zahlung überfällig'),
      Zahlungscheck.betragWeichtAb => (StatusTyp.warnung, 'Betrag weicht ab'),
      Zahlungscheck.ok => (StatusTyp.positiv, 'OK'),
    };

/// Modul Verträge nach dem Figma-Screen „Verträge“: alle Verträge mit
/// Kündigungsfrist und Zahlungscheck, Suche, Filter, Anlegen und Bearbeiten.
class VertraegeScreen extends ConsumerStatefulWidget {
  const VertraegeScreen({super.key});

  @override
  ConsumerState<VertraegeScreen> createState() => _VertraegeScreenState();
}

class _VertraegeScreenState extends ConsumerState<VertraegeScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  _Filter _filter = _Filter.alle;

  @override
  void dispose() {
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  void _zurSuche() {
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  void _vertragOeffnen(List<VertragMitStand> alle, [VertragMitStand? vertrag]) {
    showDialog<void>(
      context: context,
      builder: (_) => VertragDialog(
        bisher: vertrag?.vertrag,
        vergebeneNamen: {
          for (final v in alle)
            if (v.vertrag.id != vertrag?.vertrag.id) v.vertrag.name,
        },
        gekuendigteNamen: {
          for (final v in alle)
            if (v.vertrag.id != vertrag?.vertrag.id && !v.aktiv) v.vertrag.name,
        },
      ),
    );
  }

  void _zahlungErfassen(List<VertragMitStand> alle) {
    showDialog<void>(
      context: context,
      builder: (_) => ZahlungDialog(vertraege: [for (final v in alle) v.vertrag]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(vertragsuebersichtProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Verträge konnten nicht geladen werden: $fehler')),
          data: (alle) => _inhalt(context, alle),
        );
  }

  Widget _inhalt(BuildContext context, List<VertragMitStand> alle) {
    final suchtext = _suche.text.trim().toLowerCase();
    final sichtbar = [
      for (final v in alle)
        if (_filter.passt(v) &&
            (suchtext.isEmpty ||
                v.vertrag.name.toLowerCase().contains(suchtext) ||
                v.vertrag.anbieter.toLowerCase().contains(suchtext)))
          v,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: () => _vertragOeffnen(alle),
            // Ohne Verträge gibt es kein Suchfeld.
            onSuchen: alle.isEmpty ? null : _zurSuche,
            child: Modulkopf(
              titel: 'Verträge',
              untertitel: _zusammenfassung(alle),
              aktionen: [
                OutlinedButton(
                  onPressed: alle.isEmpty ? null : () => _zahlungErfassen(alle),
                  child: const Text('Zahlung erfassen'),
                ),
                FilledButton.icon(
                  onPressed: () => _vertragOeffnen(alle),
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neuer Vertrag'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          if (alle.isEmpty)
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: Leerzustand(
                  icon: Icons.description_outlined,
                  titel: 'Noch keine Verträge',
                  erklaerung: 'Lege deinen ersten Vertrag an, um Kündigungsfristen und Zahlungen '
                      'im Blick zu behalten.',
                  aktion: 'Neuer Vertrag',
                  onAktion: () => _vertragOeffnen(alle),
                ),
              ),
            )
          else ...[
            Row(
              children: [
                Suchfeld(
                  controller: _suche,
                  focusNode: _suchfokus,
                  hinweis: 'Vertrag oder Anbieter suchen',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(width: Mass.abstand16),
                for (final f in _Filter.values) ...[
                  AuswahlChip(
                    text: f.bezeichnung,
                    ausgewaehlt: f == _filter,
                    onTap: () => setState(() => _filter = f),
                  ),
                  const SizedBox(width: Mass.abstand8),
                ],
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            Expanded(
              child: _Vertragstabelle(
                vertraege: sichtbar,
                onTap: (v) => _vertragOeffnen(alle, v),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Zusammenfassung über allen Verträgen für die Kopfzeile.
String _zusammenfassung(List<VertragMitStand> alle) {
  if (alle.isEmpty) return 'Noch keine Verträge erfasst';
  final summe = alle.fold<double>(0, (s, v) => s + v.monatlich);
  final baldFaellig =
      alle.where((v) => v.fristen.hinweis == VertragsHinweis.fristLaeuftBaldAb).length;
  return [
    '${alle.length} ${alle.length == 1 ? 'Vertrag' : 'Verträge'}',
    '${euro(summe)} pro Monat',
    if (baldFaellig == 1) '1 Kündigungsfrist läuft bald ab',
    if (baldFaellig > 1) '$baldFaellig Kündigungsfristen laufen bald ab',
  ].join(' · ');
}

/// Vertragstabelle mit den Spalten des Figma-Bausteins „Tabelle/Vertragszeile“.
class _Vertragstabelle extends StatelessWidget {
  const _Vertragstabelle({required this.vertraege, required this.onTap});

  final List<VertragMitStand> vertraege;
  final ValueChanged<VertragMitStand> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      leerText: 'Kein Vertrag passt zu Suche und Filter.',
      spalten: const [
        Tabellenspalte('Vertrag'),
        Tabellenspalte('Kategorie', breite: 172),
        Tabellenspalte('Betrag', breite: 92, rechts: true),
        Tabellenspalte('Intervall', breite: 88),
        Tabellenspalte('Kündigen bis', breite: 96),
        Tabellenspalte('Kündigungsfrist', breite: 160),
        Tabellenspalte('Zahlungscheck', breite: 172),
      ],
      zeilen: vertraege.length,
      onTap: (i) => onTap(vertraege[i]),
      zellen: (context, i) {
        final vertrag = vertraege[i];
        final v = vertrag.vertrag;
        final (fristTyp, fristText) = _fristChip(vertrag);
        final (zahlungTyp, zahlungText) = _zahlungChip(vertrag.zahlungen.check);
        final kuendigenBis = vertrag.fristen.kuendigenBis;
        return [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
              if (v.anbieter.isNotEmpty)
                Text(
                  v.anbieter,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
            ],
          ),
          Text(v.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          Text(euro(v.betrag), style: betont),
          Text(v.intervall, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          Text(
            kuendigenBis == null ? '–' : datumText(kuendigenBis),
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          StatusChip(typ: fristTyp, text: fristText),
          StatusChip(typ: zahlungTyp, text: zahlungText),
        ];
      },
    );
  }
}
