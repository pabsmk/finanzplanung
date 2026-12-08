import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../domain/jahresabschluss/jahresblatt.dart';
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import 'jahresabschluss_anbieter.dart';

/// Dialog „Steuer J: Ergebnis laut Bescheid“ bzw. „Nebenkosten J: Ergebnis
/// laut Abrechnung“ (Figma: „Dialog · Steuer: Ergebnis laut Bescheid“). Trägt das
/// endgültige Ergebnis ein; die Schätzung vom Abschluss bleibt zum Vergleich.
class ErgebnisDialog extends ConsumerStatefulWidget {
  const ErgebnisDialog({super.key, required this.blatt, required this.art});

  /// Das Jahr, wie das Jahresblatt es beim Öffnen zeigt.
  final Jahresblatt blatt;
  final Ergebnisart art;

  @override
  ConsumerState<ErgebnisDialog> createState() => _ErgebnisDialogState();
}

class _ErgebnisDialogState extends ConsumerState<ErgebnisDialog> {
  final _formular = GlobalKey<FormState>();
  late final _steuer = widget.art == Ergebnisart.steuer;
  late final double? _ergebnis =
      _steuer ? widget.blatt.steuerErgebnis : widget.blatt.nebenkostenErgebnis;
  late final double? _schaetzung =
      _steuer ? widget.blatt.steuerSchaetzung : widget.blatt.nebenkostenSchaetzung;
  late final _status = _steuer ? widget.blatt.steuerStatus : widget.blatt.nebenkostenStatus;
  late final _betrag = TextEditingController(text: _ergebnis == null ? '' : zahlText(_ergebnis))
    ..addListener(() => setState(() {}));

  /// „Keine Steuererklärung“ bzw. „Keine Nebenkostenabrechnung“ – so steht es
  /// schon da, wenn das Jahr weder ein Ergebnis hat noch vorläufig ist.
  late bool _keines = _status == Ergebnisstatus.keines;
  String? _fehler;

  @override
  void dispose() {
    _betrag.dispose();
    super.dispose();
  }

  String get _laut => _steuer ? 'laut Bescheid' : 'laut Abrechnung';

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _fehler = null);
    try {
      await ref.read(jahresabschlussRepositoryProvider).ergebnisEintragen(
            jahr: widget.blatt.jahr,
            art: widget.art,
            betrag: _keines ? null : zahlAusText(_betrag.text),
          );
      if (mounted) Navigator.of(context).pop();
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler =
          'Das Ergebnis konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final jahr = widget.blatt.jahr;
    final ergebnis = _ergebnis;
    final schaetzung = _schaetzung;
    final bisher = switch (_status) {
      Ergebnisstatus.vorlaeufig => 'Bisher vorläufig: ${euroMitVorzeichen(ergebnis!)}.',
      Ergebnisstatus.fehlt => 'Bisher steht kein Ergebnis fest.',
      Ergebnisstatus.endgueltig => 'Eingetragen ist ${euroMitVorzeichen(ergebnis!)} $_laut.',
      Ergebnisstatus.keines => 'Bisher ist kein Ergebnis eingetragen.',
    };
    final betrag = _keines ? null : zahlAusText(_betrag.text);

    return Dialograhmen(
      titel: _steuer
          ? 'Steuer $jahr: Ergebnis laut Bescheid'
          : 'Nebenkosten $jahr: Ergebnis laut Abrechnung',
      formular: _formular,
      breite: 400,
      onSpeichern: _speichern,
      kinder: [
        Dialoghinweis([
          bisher,
          'Trag das Ergebnis $_laut ein.',
          if (schaetzung != null) 'Die Schätzung bleibt zum Vergleich stehen.',
        ].join(' ')),
        TextFormField(
          controller: _betrag,
          autofocus: true,
          enabled: !_keines,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(
            labelText: _steuer ? 'Erstattung (+)' : 'Guthaben (+)',
            suffixText: '€',
            helperText: 'Nachzahlung mit Minus',
          ),
          validator: (t) =>
              _keines || zahlAusText(t ?? '') != null ? null : 'Bitte eine Zahl angeben',
        ),
        const SizedBox(height: Mass.abstand12),
        CheckboxListTile(
          value: _keines,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          title: Text(
            _steuer ? 'Keine Steuererklärung für $jahr' : 'Keine Nebenkostenabrechnung für $jahr',
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          onChanged: (wert) => setState(() {
            _keines = wert ?? false;
            // Ohne Erklärung gibt es keinen Betrag; das Feld leert sich.
            if (_keines) _betrag.clear();
          }),
        ),
        if (schaetzung != null && betrag != null)
          Padding(
            padding: const EdgeInsets.only(top: Mass.abstand8),
            child: Text(
              'Abweichung zur Schätzung: ${euroMitVorzeichen(_aufCent(betrag - schaetzung))}',
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
        const SizedBox(height: Mass.abstand20),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}

/// Auf Cent gerundet, damit eine Differenz wie 820,00 − 820,00 nicht als
/// „-0,00 €“ erscheint.
double _aufCent(double wert) {
  final gerundet = (wert * 100).round() / 100;
  return gerundet == 0 ? 0 : gerundet;
}
