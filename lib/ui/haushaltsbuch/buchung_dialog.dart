import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'haushaltsbuch_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten einer Ist-Buchung
/// (Figma: „Dialog · Buchung bearbeiten“).
class BuchungDialog extends ConsumerStatefulWidget {
  const BuchungDialog({super.key, this.bisher, required this.vorgabeDatum});

  /// Die zu bearbeitende Buchung; `null` legt eine neue an.
  final BuchungZeile? bisher;

  /// Datum, mit dem eine neue Buchung vorbelegt ist.
  final DateTime vorgabeDatum;

  @override
  ConsumerState<BuchungDialog> createState() => _BuchungDialogState();
}

class _BuchungDialogState extends ConsumerState<BuchungDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = TextEditingController(
    text: datumText(widget.bisher?.datum ?? widget.vorgabeDatum),
  );
  late final _beschreibung = TextEditingController(text: widget.bisher?.beschreibung);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late String _typ = widget.bisher?.typ ?? buchungstypAusgabe;
  late String? _kategorie = widget.bisher?.kategorie;
  bool _speichert = false;

  @override
  void dispose() {
    _datum.dispose();
    _beschreibung.dispose();
    _betrag.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(buchungenRepositoryProvider).speichern(
          BuchungenCompanion(
            datum: Value(datumAusText(_datum.text)!),
            beschreibung: Value(_beschreibung.text.trim()),
            kategorie: Value(_kategorie!),
            typ: Value(_typ),
            betrag: Value(zahlAusText(_betrag.text)!),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final buchung = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Buchung löschen?'),
        content: Text(
          '„${buchung.beschreibung}“ vom ${datumText(buchung.datum)} über '
          '${euro(buchung.betrag)} wird gelöscht.',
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
    await ref.read(buchungenRepositoryProvider).loeschen(buchung.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final einnahmen = ref.watch(listenwerteProvider(Listen.kategorienEinnahmen)).value;
    final ausgaben = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;

    if (einnahmen == null || ausgaben == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    // Die Kategorien richten sich nach dem Typ der Buchung.
    final kategorien = _typ == buchungstypEinnahme
        ? einnahmen
        : [...ausgaben, buchungskategorieKreditraten];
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
                  widget.bisher == null ? 'Neue Buchung' : 'Buchung bearbeiten',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  DatumFeld(
                    controller: _datum,
                    bezeichnung: 'Datum',
                    kalenderStart: widget.vorgabeDatum,
                    pflicht: true,
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: pfeil,
                    initialValue: _typ,
                    decoration: const InputDecoration(labelText: 'Typ'),
                    items: const [
                      DropdownMenuItem(value: buchungstypAusgabe, child: Text(buchungstypAusgabe, overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: buchungstypEinnahme, child: Text(buchungstypEinnahme, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (typ) {
                      if (typ == null || typ == _typ) return;
                      // Die bisherige Kategorie gehört zum anderen Typ.
                      setState(() {
                        _typ = typ;
                        _kategorie = null;
                      });
                    },
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _beschreibung,
                    autofocus: widget.bisher == null,
                    decoration: const InputDecoration(labelText: 'Beschreibung'),
                    validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    // Mit dem Typ wechselt die Liste; das Feld beginnt dann neu.
                    key: ValueKey(_typ),
                    icon: pfeil,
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
                  TextFormField(
                    controller: _betrag,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
                    validator: (t) {
                      final betrag = zahlAusText(t ?? '');
                      if (betrag == null) return 'Betrag angeben, z. B. 42,90';
                      return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
                    },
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
