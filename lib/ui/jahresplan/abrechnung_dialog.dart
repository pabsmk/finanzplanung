import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'jahresplan_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten einer einmaligen Abrechnung
/// (Figma: „Dialog · Abrechnung bearbeiten“).
class AbrechnungDialog extends ConsumerStatefulWidget {
  const AbrechnungDialog({super.key, this.bisher});

  /// Die zu bearbeitende Abrechnung; `null` legt eine neue an.
  final AbrechnungZeile? bisher;

  @override
  ConsumerState<AbrechnungDialog> createState() => _AbrechnungDialogState();
}

class _AbrechnungDialogState extends ConsumerState<AbrechnungDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag.abs()),
  );
  late final _faelligAm = TextEditingController(
    text: widget.bisher?.faelligAm == null ? '' : datumText(widget.bisher!.faelligAm!),
  );
  late final _quelle = TextEditingController(text: widget.bisher?.quelle);

  /// Gespeichert wird ein Betrag mit Vorzeichen; im Dialog wählt man die Art.
  late bool _guthaben = (widget.bisher?.betrag ?? -1) > 0;
  late bool _beruecksichtigen = widget.bisher?.beruecksichtigen ?? true;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_name, _betrag, _faelligAm, _quelle]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final betrag = zahlAusText(_betrag.text)!;
    await ref.read(abrechnungenRepositoryProvider).speichern(
          AbrechnungenCompanion(
            name: Value(_name.text.trim()),
            faelligAm: Value(datumAusText(_faelligAm.text)),
            betrag: Value(_guthaben ? betrag : -betrag),
            quelle: Value(_quelle.text.trim()),
            beruecksichtigen: Value(_beruecksichtigen),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final abrechnung = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Abrechnung löschen?'),
        content: Text('„${abrechnung.name}“ wird gelöscht und zählt dann nicht mehr im Plan. '
            'Soll sie nur vorübergehend nicht zählen, stelle „Im Plan berücksichtigen“ auf Nein.'),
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
    await ref.read(abrechnungenRepositoryProvider).loeschen(abrechnung.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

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
                  widget.bisher == null ? 'Neue Abrechnung' : 'Abrechnung bearbeiten',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _name,
                    autofocus: widget.bisher == null,
                    decoration: const InputDecoration(labelText: 'Abrechnung'),
                    validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  DropdownButtonFormField<bool>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _guthaben,
                    decoration: const InputDecoration(labelText: 'Art'),
                    items: const [
                      DropdownMenuItem(value: false, child: Text('Nachzahlung', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: true, child: Text('Guthaben', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (g) => _guthaben = g ?? false,
                  ),
                  TextFormField(
                    controller: _betrag,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
                    validator: (t) {
                      final betrag = zahlAusText(t ?? '');
                      if (betrag == null) return 'Betrag angeben, z. B. 180,00';
                      return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
                    },
                  ),
                ]),
                Formularzeile(felder: [
                  DatumFeld(
                    controller: _faelligAm,
                    bezeichnung: 'Fällig am',
                    kalenderStart: ref.watch(stichtagProvider),
                    pflicht: true,
                  ),
                  DropdownButtonFormField<bool>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _beruecksichtigen,
                    decoration: const InputDecoration(labelText: 'Im Plan berücksichtigen'),
                    items: const [
                      DropdownMenuItem(value: true, child: Text('Ja', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: false, child: Text('Nein', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (b) => _beruecksichtigen = b ?? true,
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _quelle,
                    decoration: const InputDecoration(labelText: 'Quelle'),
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

/// Dialog zum Ändern des Anfangssaldos (Figma: „Dialog · Anfangssaldo“).
class AnfangssaldoDialog extends ConsumerStatefulWidget {
  const AnfangssaldoDialog({super.key, required this.planjahr, required this.bisher});

  final int planjahr;
  final double bisher;

  @override
  ConsumerState<AnfangssaldoDialog> createState() => _AnfangssaldoDialogState();
}

class _AnfangssaldoDialogState extends ConsumerState<AnfangssaldoDialog> {
  final _formular = GlobalKey<FormState>();
  late final _saldo = TextEditingController(text: zahlText(widget.bisher));

  @override
  void dispose() {
    _saldo.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    await ref
        .read(datenbankProvider)
        .setzeEinstellung(Einstellung.anfangssaldo, zahlAusText(_saldo.text)!.toString());
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Form(
            key: _formular,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Anfangssaldo',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Text(
                  'Kontostand des Girokontos am 01.01.${widget.planjahr}. Von ihm aus rechnet der '
                  'Jahresplan den Kontostand jedes Monats.',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                const SizedBox(height: Mass.abstand20),
                TextFormField(
                  controller: _saldo,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Anfangssaldo', suffixText: '€'),
                  // Ein überzogenes Konto ist möglich, deshalb sind negative Werte erlaubt.
                  validator: (t) =>
                      zahlAusText(t ?? '') == null ? 'Betrag angeben, z. B. 2.500,00' : null,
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
                    FilledButton(onPressed: _speichern, child: const Text('Speichern')),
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
