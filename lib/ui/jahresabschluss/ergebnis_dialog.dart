import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/jahresabschluss/jahresblatt.dart';
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag;
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import 'jahresabschluss_anbieter.dart';

/// Dialog „Nebenkosten J: Ergebnis laut Abrechnung“. Trägt das endgültige
/// Ergebnis ein; die Schätzung vom Abschluss bleibt zum Vergleich.
class ErgebnisDialog extends ConsumerStatefulWidget {
  const ErgebnisDialog({super.key, required this.blatt});

  /// Das Jahr, wie das Jahresblatt es beim Öffnen zeigt.
  final Jahresblatt blatt;

  @override
  ConsumerState<ErgebnisDialog> createState() => _ErgebnisDialogState();
}

class _ErgebnisDialogState extends ConsumerState<ErgebnisDialog> {
  final _formular = GlobalKey<FormState>();
  late final double? _ergebnis = widget.blatt.nebenkostenErgebnis;
  late final double? _schaetzung = widget.blatt.nebenkostenSchaetzung;
  late final _status = widget.blatt.nebenkostenStatus;
  late final _betrag = TextEditingController(text: _ergebnis == null ? '' : zahlText(_ergebnis))
    ..addListener(() => setState(() {}));

  /// „Keine Nebenkostenabrechnung“ – so steht es schon da, wenn das Jahr weder
  /// ein Ergebnis hat noch vorläufig ist.
  late bool _keines = _status == Ergebnisstatus.keines;
  String? _fehler;

  @override
  void dispose() {
    _betrag.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _fehler = null);
    try {
      await ref.read(jahresabschlussRepositoryProvider).nebenkostenErgebnisEintragen(
            jahr: widget.blatt.jahr,
            betrag: _keines ? null : zahlAusText(_betrag.text),
          );
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler =
          'Das Ergebnis konnte nicht gespeichert werden. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context);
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
      Ergebnisstatus.endgueltig =>
        'Eingetragen ist ${euroMitVorzeichen(ergebnis!)} laut Abrechnung.',
      Ergebnisstatus.keines => 'Bisher ist kein Ergebnis eingetragen.',
    };
    final betrag = _keines || zahlZuGross(_betrag.text) ? null : zahlAusText(_betrag.text);

    return Dialograhmen(
      titel: 'Nebenkosten $jahr: Ergebnis laut Abrechnung',
      formular: _formular,
      breite: 400,
      onSpeichern: _speichern,
      kinder: [
        Dialoghinweis([
          bisher,
          'Trag das Ergebnis laut Abrechnung ein.',
          if (schaetzung != null) 'Die Schätzung bleibt zum Vergleich stehen.',
        ].join(' ')),
        TextFormField(
          controller: _betrag,
          autofocus: true,
          enabled: !_keines,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: const InputDecoration(
            labelText: 'Guthaben (+)',
            suffixText: '€',
            helperText: 'Nachzahlung mit Minus',
          ),
          validator: (t) {
            if (_keines) return null;
            if (zahlZuGross(t)) return zahlZuGrossText;
            return zahlAusText(t ?? '') == null ? 'Bitte eine Zahl angeben' : null;
          },
        ),
        const SizedBox(height: Mass.abstand12),
        CheckboxListTile(
          value: _keines,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          title: Text(
            'Keine Nebenkostenabrechnung für $jahr',
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          onChanged: (wert) => setState(() {
            _keines = wert ?? false;
            // Ohne Abrechnung gibt es keinen Betrag; das Feld leert sich.
            if (_keines) _betrag.clear();
          }),
        ),
        if (schaetzung != null && betrag != null && istGueltigerBetrag(betrag - schaetzung))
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
