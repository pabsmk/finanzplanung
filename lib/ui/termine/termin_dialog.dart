import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/termine.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'termine_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten eines eigenen Termins
/// (Figma: „Dialog · Termin bearbeiten“). Schließt nach dem Speichern mit dem
/// Datum des Termins.
class TerminDialog extends ConsumerStatefulWidget {
  const TerminDialog({super.key, this.bisher});

  /// Der zu bearbeitende Termin; `null` legt einen neuen an.
  final TerminZeile? bisher;

  @override
  ConsumerState<TerminDialog> createState() => _TerminDialogState();
}

class _TerminDialogState extends ConsumerState<TerminDialog> {
  final _formular = GlobalKey<FormState>();
  late final _termin = TextEditingController(text: widget.bisher?.termin);
  late final _datum = TextEditingController(
    text: widget.bisher == null ? '' : datumText(widget.bisher!.datum),
  );
  late final _bereich = TextEditingController(
    text: widget.bisher?.bereich ?? Terminquelle.eigene.bereich,
  );
  final _bereichFokus = FocusNode();
  bool _speichert = false;

  @override
  void dispose() {
    _termin.dispose();
    _datum.dispose();
    _bereich.dispose();
    _bereichFokus.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final datum = datumAusText(_datum.text)!;
    final bereich = _bereich.text.trim();
    await ref.read(termineRepositoryProvider).speichern(
          TermineCompanion(
            datum: Value(datum),
            termin: Value(_termin.text.trim()),
            bereich: Value(bereich.isEmpty ? Terminquelle.eigene.bereich : bereich),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop(datum);
  }

  Future<void> _loeschen() async {
    final termin = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Termin löschen?'),
        content: Text('„${termin.termin}“ am ${datumText(termin.datum)} wird gelöscht.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (bestaetigt != true) return;
    await ref.read(termineRepositoryProvider).loeschen(termin.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final bereiche = ref.watch(terminbereicheProvider);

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
                  widget.bisher == null ? 'Neuer Termin' : 'Termin bearbeiten',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _termin,
                    autofocus: widget.bisher == null,
                    decoration: const InputDecoration(labelText: 'Termin'),
                    validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  DatumFeld(
                    controller: _datum,
                    bezeichnung: 'Datum',
                    kalenderStart: ref.watch(stichtagProvider),
                    pflicht: true,
                  ),
                  // Freier Text mit Vorschlägen. Sie klappen nach oben auf,
                  // damit die Buttons darunter erreichbar bleiben.
                  Autocomplete<String>(
                    textEditingController: _bereich,
                    focusNode: _bereichFokus,
                    optionsViewOpenDirection: OptionsViewOpenDirection.up,
                    optionsBuilder: (eingabe) {
                      final gesucht = eingabe.text.trim().toLowerCase();
                      return bereiche.where((b) {
                        final bereich = b.toLowerCase();
                        return bereich.contains(gesucht) && bereich != gesucht;
                      });
                    },
                    fieldViewBuilder: (context, controller, fokus, onAbgeschickt) => TextFormField(
                      controller: controller,
                      focusNode: fokus,
                      decoration: const InputDecoration(labelText: 'Bereich'),
                      onFieldSubmitted: (_) => onAbgeschickt(),
                    ),
                  ),
                ]),
                const SizedBox(height: Mass.abstand4),
                Row(
                  children: [
                    if (widget.bisher != null)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppFarben.statusKritisch),
                        onPressed: _speichert ? null : _loeschen,
                        child: const Text('Löschen'),
                      ),
                    const Spacer(),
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
