import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/termine.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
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
  late final _datum = DatumController(
    art: Datumsart.kuenftig,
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
    final datum = _datum.datum(ref)!;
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
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Termin löschen?',
      '„${termin.termin}“ am ${datumText(termin.datum)} wird gelöscht.',
    );
    if (!bestaetigt) return;
    await ref.read(termineRepositoryProvider).loeschen(termin.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bereiche = ref.watch(terminbereicheProvider);

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer Termin' : 'Termin bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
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
              // Die Schreibmarke bleibt nach Enter im Feld.
              onEditingComplete: () {},
              onFieldSubmitted: (_) {
                // Enter übernimmt einen offenen Vorschlag; ohne Vorschlag
                // speichert es. Ein Vorschlag ändert immer den Text, denn die
                // Liste enthält nie, was schon dasteht.
                final vorher = controller.text;
                onAbgeschickt();
                if (controller.text == vorher) Dialograhmen.speichernAusloesen(context);
              },
            ),
          ),
        ]),
      ],
    );
  }
}
