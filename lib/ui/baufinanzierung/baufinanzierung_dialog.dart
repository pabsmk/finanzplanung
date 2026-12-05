import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/baufinanzierung/baufinanzierung.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'baufinanzierung_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Höchste Zinsbindung und Restlaufzeit in Jahren.
const _maxJahre = maxVerlaufsjahre;

String? _betragPruefen(String? text, {bool pflicht = true}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  if (pflicht && zahl <= 0) return 'Der Wert muss größer als 0 sein';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

String? _prozentPruefen(String? text, {double max = 25}) {
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  if (zahl < 0) return 'Der Wert darf nicht negativ sein';
  return zahl > max ? 'Höchstens ${zahlKurz(max)} %' : null;
}

String? _jahrePruefen(String? text) {
  final zahl = int.tryParse((text ?? '').trim());
  return zahl == null || zahl < 1 || zahl > _maxJahre ? 'Ganze Zahl von 1 bis $_maxJahre' : null;
}

/// Dialog für das Darlehen und die Annahmen zur Anschlussfinanzierung
/// (Figma: „Dialog · Baufinanzierung bearbeiten“).
class BaufinanzierungDialog extends ConsumerStatefulWidget {
  const BaufinanzierungDialog({super.key, this.bisher});

  /// Das gespeicherte Darlehen; `null` beim ersten Erfassen.
  final Baudarlehen? bisher;

  @override
  ConsumerState<BaufinanzierungDialog> createState() => _BaufinanzierungDialogState();
}

class _BaufinanzierungDialogState extends ConsumerState<BaufinanzierungDialog> {
  final _formular = GlobalKey<FormState>();
  late bool _aktiv = widget.bisher?.aktiv ?? true;
  late final _darlehen = _betrag(widget.bisher?.darlehen);
  late final _ersteRate = TextEditingController(
    text: widget.bisher == null ? '' : datumText(widget.bisher!.ersteRate),
  );
  late final _sollzins = _prozent(widget.bisher?.sollzins);
  late final _tilgung = _prozent(widget.bisher?.tilgung);
  late final _bindung = TextEditingController(text: '${widget.bisher?.bindungJahre ?? 10}');
  late final _sonder = _betrag(widget.bisher?.sondertilgung);
  late final _restlaufzeit =
      TextEditingController(text: '${widget.bisher?.restlaufzeitJahre ?? 15}');
  late final _anschlussZins = _prozent(widget.bisher?.anschlussZins ?? 0.04);
  late final _stressZins = _prozent(widget.bisher?.stressZins ?? 0.05);
  bool _speichert = false;

  static TextEditingController _betrag(double? wert) =>
      TextEditingController(text: wert == null || wert == 0 ? '' : zahlText(wert));
  static TextEditingController _prozent(double? anteil) =>
      TextEditingController(text: anteil == null ? '' : zahlGenau(anteil * 100));

  @override
  void dispose() {
    for (final c in [
      _darlehen, _ersteRate, _sollzins, _tilgung, _bindung, _sonder, _restlaufzeit,
      _anschlussZins, _stressZins,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    double anteil(TextEditingController c) => zahlAusText(c.text)! / 100;
    await ref.read(baufinanzierungRepositoryProvider).speichere(
          BaufinanzierungenCompanion.insert(
            aktiv: Value(_aktiv),
            darlehen: zahlAusText(_darlehen.text)!,
            sollzins: anteil(_sollzins),
            tilgung: anteil(_tilgung),
            ersteRate: datumAusText(_ersteRate.text)!,
            bindungJahre: int.parse(_bindung.text.trim()),
            sondertilgung: Value(zahlAusText(_sonder.text) ?? 0),
            restlaufzeitJahre: Value(int.parse(_restlaufzeit.text.trim())),
            anschlussZins: Value(anteil(_anschlussZins)),
            stressZins: Value(anteil(_stressZins)),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Baufinanzierung löschen?'),
        content: Text(
          'Das Darlehen über ${euro(widget.bisher!.darlehen)} wird gelöscht. '
          'Die Termine zur Zinsbindung entfallen.',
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
    await ref.read(baufinanzierungRepositoryProvider).loesche();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    Widget betrag(TextEditingController c, String bezeichnung, {bool pflicht = true}) =>
        TextFormField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: '€'),
          validator: (t) => _betragPruefen(t, pflicht: pflicht),
        );
    Widget prozent(TextEditingController c, String bezeichnung, {double max = 25}) =>
        TextFormField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: '%'),
          validator: (t) => _prozentPruefen(t, max: max),
        );
    Widget jahre(TextEditingController c, String bezeichnung) => TextFormField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: bezeichnung, suffixText: 'Jahre'),
          validator: _jahrePruefen,
        );

    return Dialograhmen(
      titel: neu ? 'Baufinanzierung erfassen' : 'Baufinanzierung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _aktiv,
            decoration: const InputDecoration(
              labelText: 'In der Planung berücksichtigen',
              helperText: 'Ja: Die Zinsbindung erscheint bei Terminen und im Dashboard',
            ),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (a) => _aktiv = a ?? _aktiv,
          ),
        ]),
        Formularzeile(felder: [
          betrag(_darlehen, 'Darlehensbetrag'),
          DatumFeld(
            controller: _ersteRate,
            bezeichnung: 'Erste Rate',
            kalenderStart: ref.watch(stichtagProvider),
            pflicht: true,
          ),
        ]),
        Formularzeile(felder: [
          prozent(_sollzins, 'Sollzins pro Jahr'),
          prozent(_tilgung, 'Anfängliche Tilgung', max: 100),
        ]),
        Formularzeile(felder: [
          jahre(_bindung, 'Zinsbindung'),
          betrag(_sonder, 'Sondertilgung pro Jahr', pflicht: false),
        ]),
        Formularzeile(felder: [
          jahre(_restlaufzeit, 'Restlaufzeit nach Zinsbindung'),
          prozent(_anschlussZins, 'Anschlusszins'),
        ]),
        Formularzeile(felder: [
          prozent(_stressZins, 'Stress-Zins'),
          const SizedBox.shrink(),
        ]),
      ],
    );
  }
}
