import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'vertraege_anbieter.dart';

/// Dialog zum Erfassen einer Zahlung auf einen Vertrag
/// (Figma: „Dialog · Zahlung erfassen“).
class ZahlungDialog extends ConsumerStatefulWidget {
  const ZahlungDialog({super.key, required this.vertraege, this.vorauswahl});

  /// Verträge, auf die gezahlt werden kann; darf nicht leer sein.
  final List<VertragZeile> vertraege;

  /// Vorbelegter Vertrag, sonst der erste der Liste.
  final VertragZeile? vorauswahl;

  @override
  ConsumerState<ZahlungDialog> createState() => _ZahlungDialogState();
}

class _ZahlungDialogState extends ConsumerState<ZahlungDialog> {
  final _formular = GlobalKey<FormState>();
  late VertragZeile _vertrag = widget.vorauswahl ?? widget.vertraege.first;
  late final _datum = TextEditingController(text: datumText(ref.read(stichtagProvider)));
  late final _betrag = TextEditingController(text: zahlText(_vertrag.betrag));
  final _notiz = TextEditingController();
  bool _speichert = false;

  @override
  void dispose() {
    _datum.dispose();
    _betrag.dispose();
    _notiz.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(vertraegeRepositoryProvider).zahlungErfassen(
          vertrag: _vertrag.name,
          datum: datumAusText(_datum.text)!,
          betrag: zahlAusText(_betrag.text)!,
          notiz: _notiz.text.trim(),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Form(
            key: _formular,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Zahlung erfassen',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  DropdownButtonFormField<VertragZeile>(
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    initialValue: _vertrag,
                    decoration: const InputDecoration(labelText: 'Vertrag'),
                    items: [
                      for (final v in widget.vertraege)
                        DropdownMenuItem(value: v, child: Text(v.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      // Der vereinbarte Betrag des gewählten Vertrags ist der Vorschlag.
                      setState(() => _vertrag = v);
                      _betrag.text = zahlText(v.betrag);
                    },
                  ),
                ]),
                Formularzeile(felder: [
                  DatumFeld(
                    controller: _datum,
                    bezeichnung: 'Datum',
                    kalenderStart: ref.watch(stichtagProvider),
                    pflicht: true,
                  ),
                  TextFormField(
                    controller: _betrag,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
                    validator: (t) {
                      final betrag = zahlAusText(t ?? '');
                      if (betrag == null) return 'Betrag angeben, z. B. 39,99';
                      return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
                    },
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _notiz,
                    decoration: const InputDecoration(labelText: 'Notiz'),
                  ),
                ]),
                Text(
                  'Vereinbart: ${euro(_vertrag.betrag)} ${_vertrag.intervall}',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Abbrechen'),
                    ),
                    const SizedBox(width: Mass.abstand8),
                    FilledButton(
                      onPressed: _speichert ? null : _speichern,
                      child: const Text('Speichern'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
