import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/modulkopf.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/verlaufstexte.dart';
import '../widgets/zweizeilig.dart';
import 'vertrag_detail.dart';
import 'vertrag_dialog.dart';
import 'vertrag_status.dart';
import 'vertraege_anbieter.dart';
import 'zahlung_dialog.dart';

enum _Filter {
  alle('Alle'),
  aktiv('Aktiv'),
  gekuendigt('Gekündigt'),
  fristBald('Frist läuft bald ab');

  const _Filter(this.bezeichnung);
  final String bezeichnung;

  // Ein befristeter Vertrag nach seinem Ende läuft nicht mehr; er steht
  // deshalb unter „Gekündigt“, auch wenn sein Status noch „Aktiv“ ist. So
  // steht jeder Vertrag in genau einem der beiden Filter.
  bool passt(VertragMitStand v) => switch (this) {
        _Filter.alle => true,
        _Filter.aktiv => _laeuft(v),
        _Filter.gekuendigt => !_laeuft(v),
        _Filter.fristBald => v.fristen.hinweis == VertragsHinweis.fristLaeuftBaldAb,
      };

  static bool _laeuft(VertragMitStand v) => v.statusAktiv && v.lauf.laeuftAmStichtag;
}

/// Modul Verträge nach dem Figma-Screen „Verträge“: alle Verträge mit
/// Kündigungsfrist und Zahlungscheck, Suche, Filter und Anlegen; nach Klick
/// auf eine Zeile die Ansicht des Vertrags (Figma-Screen „Vertrag · Detail“).
class VertraegeScreen extends ConsumerStatefulWidget {
  const VertraegeScreen({super.key});

  @override
  ConsumerState<VertraegeScreen> createState() => _VertraegeScreenState();
}

class _VertraegeScreenState extends ConsumerState<VertraegeScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  _Filter _filter = _Filter.alle;

  /// id des Vertrags, dessen Ansicht offen ist. Suche und Filter bleiben
  /// dabei stehen, damit „Alle Verträge“ die Liste wie vorher zeigt.
  int? _geoeffnet;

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
    zeigeVertragDialog(context, alle, vertrag);
  }

  void _zahlungErfassen(List<VertragMitStand> alle, [VertragMitStand? vertrag]) {
    showDialog<void>(
      context: context,
      builder: (_) => ZahlungDialog(vertraege: alle, vorauswahl: vertrag),
    );
  }

  void _zahlungBearbeiten(List<VertragMitStand> alle, ZahlungZeile zeile) {
    showDialog<void>(
      context: context,
      builder: (_) => ZahlungDialog(vertraege: alle, bisher: zeile),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(vertragsuebersichtProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) => fehler is PlanjahrUnlesbar
              ? _planjahrseite(fehler)
              : Center(child: Text('Verträge konnten nicht geladen werden: $fehler')),
          data: (alle) {
            // Wird der geöffnete Vertrag gelöscht, erscheint wieder die Liste.
            final offen = alle.where((v) => v.vertrag.id == _geoeffnet).firstOrNull;
            if (offen != null) {
              return VertragDetail(
                vertrag: offen,
                onZurueck: () => setState(() => _geoeffnet = null),
                onBearbeiten: () => _vertragOeffnen(alle, offen),
                onZahlung: () => _zahlungErfassen(alle, offen),
                onZahlungBearbeiten: (zeile) => _zahlungBearbeiten(alle, zeile),
              );
            }
            return _inhalt(context, alle);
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
          Modulkuerzel(
            child: Modulkopf(
              titel: 'Verträge',
              untertitel: '',
              aktionen: [
                const OutlinedButton(onPressed: null, child: Text('Zahlung erfassen')),
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neuer Vertrag'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          Planjahrfehler(fehler: fehler),
        ],
      ),
    );
  }

  Widget _inhalt(BuildContext context, List<VertragMitStand> alle) {
    final suchtext = _suche.text.trim().toLowerCase();
    final sichtbar = [
      for (final v in alle)
        if (_filter.passt(v) &&
            (suchtext.isEmpty ||
                v.vertrag.name.toLowerCase().contains(suchtext) ||
                v.vertrag.anbieter.toLowerCase().contains(suchtext) ||
                v.vertrag.vertragsnummer.toLowerCase().contains(suchtext) ||
                v.vertrag.notizText.toLowerCase().contains(suchtext)))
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
                  hinweis: 'Vertrag, Nummer oder Notiz suchen',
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
                onTap: (v) => setState(() => _geoeffnet = v.vertrag.id),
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
  final summe = alle.fold<double>(0, (s, v) => s + v.lauf.monatlichAmStichtag);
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
      mindestbreite: 1120,
      spalten: const [
        Tabellenspalte('Vertrag'),
        Tabellenspalte('Kategorie', breite: 168),
        Tabellenspalte('Betrag', breite: 132, rechts: true),
        Tabellenspalte('Intervall', breite: 88),
        Tabellenspalte('Kündigen bis', breite: 88),
        Tabellenspalte('Kündigungsfrist', breite: 184),
        Tabellenspalte('Zahlungscheck', breite: 172),
      ],
      zeilen: vertraege.length,
      onTap: (i) => onTap(vertraege[i]),
      zellen: (context, i) {
        final vertrag = vertraege[i];
        final v = vertrag.vertrag;
        final (fristTyp, fristText) = fristChip(vertrag);
        final (zahlungTyp, zahlungText) = zahlungChip(vertrag.zahlungen.check);
        final betrag = euro(vertrag.lauf.betragAmStichtag);
        final naechste = vertrag.lauf.naechsteAenderung;
        // Ein Datum steht nur da, solange noch eine Kündigungsfrist offen ist –
        // dieselbe Frage, nach der sich auch die Termine richten.
        final kuendigenBis = vertrag.fristen.fristOffen ? vertrag.fristen.kuendigenBis : null;
        final beitragstag = vertrag.naechsterBeitragstag;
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
          if (naechste == null)
            Text(betrag, style: betont)
          else
            // Auch ein großer nächster Beitrag bleibt ganz zu lesen.
            Zweizeilig(betrag, naechsteAenderungText(naechste), rechts: true, ganz: true),
          if (beitragstag == null)
            Text(v.intervall, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer)
          else
            // Wer nicht monatlich zahlt, sieht hier, wann der nächste Beitrag
            // fällig ist; der Betrag steht im Tooltip.
            Tooltip(
              message: 'Nächste Fälligkeit: ${datumText(beitragstag)} · '
                  '${euro(vertrag.lauf.betragAm(beitragstag))}',
              child: Zweizeilig(
                v.intervall,
                datumText(beitragstag),
                obenNormal: true,
                obenFarbe: AppFarben.textSekundaer,
              ),
            ),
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
