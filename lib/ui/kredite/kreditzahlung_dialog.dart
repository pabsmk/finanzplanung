import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/kredite_repository.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'kredite_anbieter.dart';

/// Dialog zum Erfassen einer Rate oder Sondertilgung
/// (Figma: „Dialog · Zahlung auf Kredit“).
class KreditzahlungDialog extends ConsumerStatefulWidget {
  const KreditzahlungDialog({super.key, required this.kredite, this.vorauswahl});

  /// Kredite, auf die gezahlt werden kann; darf nicht leer sein.
  final List<KreditMitStand> kredite;

  /// Vorbelegter Kredit, sonst der erste der Liste.
  final KreditMitStand? vorauswahl;

  @override
  ConsumerState<KreditzahlungDialog> createState() => _KreditzahlungDialogState();
}

class _KreditzahlungDialogState extends ConsumerState<KreditzahlungDialog> {
  final _formular = GlobalKey<FormState>();
  late KreditMitStand _kredit = widget.vorauswahl ?? widget.kredite.first;
  bool _sondertilgung = false;
  String _gezahltVon = gezahltVonGemeinsam;
  late final _datum = TextEditingController(text: datumText(ref.read(stichtagProvider)));
  late final _betrag = TextEditingController(text: _ratenvorschlag);
  final _notiz = TextEditingController();
  bool _speichert = false;

  /// Die vereinbarte Rate auf Cent – der übliche Betrag einer Kreditrate.
  String get _ratenvorschlag => zahlText(round(_kredit.stand.monatsrate, 2));

  @override
  void dispose() {
    _datum.dispose();
    _betrag.dispose();
    _notiz.dispose();
    super.dispose();
  }

  /// Bei einer Rate ist der Betrag die vereinbarte Rate, eine Sondertilgung
  /// hat keinen üblichen Betrag.
  void _betragVorschlagen() => _betrag.text = _sondertilgung ? '' : _ratenvorschlag;

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(krediteRepositoryProvider).zahlungErfassen(
          kredit: _kredit.zeile.name,
          datum: datumAusText(_datum.text)!,
          betrag: zahlAusText(_betrag.text)!,
          sondertilgung: _sondertilgung,
          gezahltVon: _gezahltVon,
          notiz: _notiz.text.trim(),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (name1, name2) = ref.watch(personennamenProvider);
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
                  'Zahlung erfassen',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  DropdownButtonFormField<KreditMitStand>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _kredit,
                    decoration: const InputDecoration(labelText: 'Kredit'),
                    items: [
                      for (final k in widget.kredite)
                        DropdownMenuItem(value: k, child: Text(k.zeile.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (k) {
                      if (k == null) return;
                      setState(() => _kredit = k);
                      _betragVorschlagen();
                    },
                  ),
                ]),
                Formularzeile(felder: [
                  DropdownButtonFormField<bool>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _sondertilgung,
                    decoration: const InputDecoration(labelText: 'Art'),
                    items: const [
                      DropdownMenuItem(value: false, child: Text(zahlungsartKreditrate, overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: true, child: Text(zahlungsartSondertilgung, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (s) {
                      if (s == null) return;
                      setState(() => _sondertilgung = s);
                      _betragVorschlagen();
                    },
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _gezahltVon,
                    decoration: const InputDecoration(labelText: 'Gezahlt von'),
                    items: [
                      const DropdownMenuItem(value: gezahltVonGemeinsam, child: Text('Gemeinsam', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: gezahltVonPerson1, child: Text(name1, overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: gezahltVonPerson2, child: Text(name2, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => _gezahltVon = v ?? gezahltVonGemeinsam,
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
                      if (betrag == null) return 'Betrag angeben, z. B. 250,00';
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
                  'Vereinbarte Rate: ${euro(_kredit.stand.monatsrate)}',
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
