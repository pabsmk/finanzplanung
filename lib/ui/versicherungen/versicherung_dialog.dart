import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/versicherungen/versicherungscheck.dart';
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'versicherungen_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Wie der Dialog eine Regel für „Relevant“ nennt.
String relevanzregelText(Relevanzregel regel) => switch (regel) {
      Relevanzregel.ja => 'Ja',
      Relevanzregel.nein => 'Nein',
      Relevanzregel.kfz => 'Automatisch: bei Ausgaben für ein Auto (Kfz, Tanken)',
      Relevanzregel.eigenheim => 'Automatisch: bei Wohnform Eigenheim',
      Relevanzregel.arbeitnehmer => 'Automatisch: wenn jemand Arbeitnehmer ist',
      Relevanzregel.absicherung => 'Automatisch: bei Kindern, Krediten über '
          '${euroGanz(restschuldgrenze)} oder Baufinanzierung',
    };

/// Dialog zum Anlegen und Ändern einer Versicherung der Bedarfsliste
/// (Figma: „Dialog · Versicherung bearbeiten“).
class VersicherungDialog extends ConsumerStatefulWidget {
  const VersicherungDialog({super.key, this.bisher});

  /// Die gespeicherte Versicherung; `null` beim Anlegen.
  final VersicherungZeile? bisher;

  @override
  ConsumerState<VersicherungDialog> createState() => _VersicherungDialogState();
}

class _VersicherungDialogState extends ConsumerState<VersicherungDialog> {
  final _formular = GlobalKey<FormState>();
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung ?? '');
  late final _suchbegriff = TextEditingController(text: widget.bisher?.suchbegriff ?? '');
  late final _empfehlung = TextEditingController(text: widget.bisher?.empfehlung ?? '');
  late Versicherungsprioritaet _prioritaet = widget.bisher == null
      ? Versicherungsprioritaet.sinnvoll
      : Versicherungsprioritaet.von(widget.bisher!.prioritaet);
  late Relevanzregel _relevanz =
      widget.bisher == null ? Relevanzregel.ja : Relevanzregel.von(widget.bisher!.relevanz);
  late bool _manuell = widget.bisher?.manuellVorhanden ?? false;
  bool _speichert = false;

  @override
  void dispose() {
    _bezeichnung.dispose();
    _suchbegriff.dispose();
    _empfehlung.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(versicherungenRepositoryProvider).speichere(
          VersicherungenCompanion(
            bezeichnung: Value(_bezeichnung.text.trim()),
            prioritaet: Value(_prioritaet.bezeichnung),
            suchbegriff: Value(_suchbegriff.text.trim()),
            relevanz: Value(_relevanz.name),
            manuellVorhanden: Value(_manuell),
            empfehlung: Value(_empfehlung.text.trim()),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final v = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Versicherung löschen?'),
        content: Text(
          '„${v.bezeichnung}“ wird aus der Bedarfsliste gelöscht. Verträge bleiben unverändert.',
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
    await ref.read(versicherungenRepositoryProvider).loesche(v.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Versicherung' : 'Versicherung bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Der Check findet passende Verträge über den Suchbegriff im Vertragsnamen.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _bezeichnung,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Versicherung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
          DropdownButtonFormField<Versicherungsprioritaet>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _prioritaet,
            decoration: const InputDecoration(labelText: 'Priorität'),
            items: [
              for (final p in Versicherungsprioritaet.values)
                DropdownMenuItem(value: p, child: Text(p.bezeichnung)),
            ],
            onChanged: (p) => _prioritaet = p ?? _prioritaet,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _suchbegriff,
            decoration: const InputDecoration(
              labelText: 'Suchbegriff',
              helperText: 'muss im Namen des Vertrags vorkommen',
            ),
          ),
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _manuell,
            decoration: const InputDecoration(
              labelText: 'Ohne Vertrag vorhanden',
              helperText: 'zum Beispiel über den Arbeitgeber',
            ),
            items: const [
              DropdownMenuItem(value: false, child: Text('Nein')),
              DropdownMenuItem(value: true, child: Text('Ja')),
            ],
            onChanged: (w) => _manuell = w ?? _manuell,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<Relevanzregel>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _relevanz,
            decoration: const InputDecoration(labelText: 'Relevant'),
            items: [
              for (final r in Relevanzregel.values)
                DropdownMenuItem(
                  value: r,
                  child: Text(relevanzregelText(r), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (r) => _relevanz = r ?? _relevanz,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _empfehlung,
            decoration: const InputDecoration(labelText: 'Empfehlung / Richtwert'),
          ),
        ]),
      ],
    );
  }
}
