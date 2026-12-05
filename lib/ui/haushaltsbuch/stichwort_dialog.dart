import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../domain/kontoimport/kontoimport.dart';
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'kontoimport_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Die Kategorien, die eine Buchung haben kann – wie in der Finanzmappe erst
/// die der Ausgaben, dann „Kreditraten“, dann die der Einnahmen.
final buchungskategorienProvider = Provider<List<String>?>((ref) {
  final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value;
  final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
  if (einnahmen == null || ausgaben == null) return null;
  return [...ausgaben, buchungskategorieKreditraten, ...einnahmen];
});

/// Dialog zum Anlegen und Ändern eines Stichworts des Kontoimports
/// (Figma: „Dialog · Stichwort bearbeiten“).
class StichwortDialog extends ConsumerStatefulWidget {
  const StichwortDialog({super.key, this.bisher, required this.anzahl});

  /// Das gespeicherte Stichwort; `null` beim Anlegen.
  final StichwortZeile? bisher;

  /// So viele Stichwörter stehen in der Liste – ein neues kommt dahinter.
  final int anzahl;

  @override
  ConsumerState<StichwortDialog> createState() => _StichwortDialogState();
}

class _StichwortDialogState extends ConsumerState<StichwortDialog> {
  final _formular = GlobalKey<FormState>();
  late final _stichwort = TextEditingController(text: widget.bisher?.stichwort ?? '');
  late final _position = TextEditingController(
    text: '${widget.bisher?.position ?? widget.anzahl + 1}',
  );
  late String? _kategorie = widget.bisher?.kategorie;
  late Importziel _ziel =
      Importziel.von(widget.bisher?.ziel ?? '') ?? Importziel.haushaltsbuch;
  bool _speichert = false;

  @override
  void dispose() {
    _stichwort.dispose();
    _position.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(kontoimportRepositoryProvider).stichwortSpeichern(
          id: widget.bisher?.id,
          // Ein Leerzeichen am Ende gehört zum Stichwort: „Rate “ trifft „Ratenkauf“ nicht.
          stichwort: _stichwort.text.trimLeft(),
          kategorie: _kategorie!,
          ziel: _ziel.bezeichnung,
          position: int.parse(_position.text.trim()),
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final s = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stichwort löschen?'),
        content: Text(
          '„${s.stichwort.trim()}“ wird gelöscht. Buchungen mit diesem Text bekommen beim '
          'nächsten Import keine Kategorie mehr.',
        ),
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
    await ref.read(kontoimportRepositoryProvider).stichwortLoeschen(s.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final kategorien = ref.watch(buchungskategorienProvider) ?? const <String>[];

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neues Stichwort' : 'Stichwort bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Steht das Stichwort im Text einer Buchung, bekommt sie diese Kategorie. '
          'Das erste passende Stichwort zählt.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _stichwort,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(
              labelText: 'Stichwort',
              helperText: 'Groß/klein ist egal',
            ),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
          TextFormField(
            controller: _position,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Position',
              helperText: '1 wird zuerst geprüft',
            ),
            validator: (t) {
              final position = int.tryParse((t ?? '').trim());
              return position == null || position < 1 ? 'Ganze Zahl ab 1' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _kategorie,
            decoration: const InputDecoration(labelText: 'Kategorie'),
            items: [
              // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
              for (final k in {...kategorien, ?_kategorie})
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) => _kategorie = k,
            validator: (k) => k == null ? 'Pflichtfeld' : null,
          ),
          DropdownButtonFormField<Importziel>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _ziel,
            decoration: const InputDecoration(labelText: 'Ziel'),
            items: [
              for (final z in Importziel.values)
                DropdownMenuItem(value: z, child: Text(z.bezeichnung)),
            ],
            onChanged: (z) => _ziel = z ?? _ziel,
          ),
        ]),
      ],
    );
  }
}
