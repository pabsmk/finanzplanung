import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/vertraege_repository.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'vertraege_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten eines Vertrags
/// (Figma: „Dialog · Vertrag bearbeiten“).
class VertragDialog extends ConsumerStatefulWidget {
  const VertragDialog({super.key, this.bisher, required this.vergebeneNamen});

  /// Der zu bearbeitende Vertrag; `null` legt einen neuen an.
  final VertragZeile? bisher;

  /// Namen aller anderen Verträge – der Name muss eindeutig sein.
  final Set<String> vergebeneNamen;

  @override
  ConsumerState<VertragDialog> createState() => _VertragDialogState();
}

class _VertragDialogState extends ConsumerState<VertragDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _anbieter = TextEditingController(text: widget.bisher?.anbieter);
  late final _nummer = TextEditingController(text: widget.bisher?.vertragsnummer);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late final _beginn = TextEditingController(
    text: widget.bisher?.beginn == null ? '' : datumText(widget.bisher!.beginn!),
  );
  late final _mindestlaufzeit = _monatsfeld(widget.bisher?.mindestlaufzeitMonate);
  late final _verlaengerung = _monatsfeld(widget.bisher?.verlaengerungMonate);
  late final _kuendigungsfrist = _monatsfeld(widget.bisher?.kuendigungsfristMonate);

  late String? _kategorie = widget.bisher?.kategorie;
  late String? _intervall = widget.bisher?.intervall;
  late String _status = widget.bisher?.status ?? statusAktiv;
  bool _speichert = false;

  static TextEditingController _monatsfeld(int? monate) =>
      TextEditingController(text: monate?.toString() ?? '');

  @override
  void dispose() {
    for (final c in [
      _name, _anbieter, _nummer, _betrag, _beginn, _mindestlaufzeit, _verlaengerung, _kuendigungsfrist,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Leeres Feld zählt als 0 Monate; `null` bei ungültiger Eingabe.
  static int? _monate(String text) {
    final t = text.trim();
    if (t.isEmpty) return 0;
    final n = int.tryParse(t);
    return (n == null || n < 0) ? null : n;
  }

  static String? _pflicht(String? text) => (text ?? '').trim().isEmpty ? 'Pflichtfeld' : null;

  static String? _monatePruefen(String? text) =>
      _monate(text ?? '') == null ? 'Ganze Zahl ab 0' : null;

  /// Zeigt schon beim Ausfüllen, welche Termine sich aus den Angaben ergeben.
  String _fristenVorschau(DateTime stichtag) {
    final beginn = datumAusText(_beginn.text);
    final mlz = _monate(_mindestlaufzeit.text);
    final verlaengerung = _monate(_verlaengerung.text);
    final frist = _monate(_kuendigungsfrist.text);
    if (beginn == null) return 'Ohne Vertragsbeginn werden keine Fristen berechnet.';
    if (mlz == null || verlaengerung == null || frist == null) {
      return 'Laufzeiten bitte in ganzen Monaten angeben.';
    }
    final f = berechneVertragsfristen(
      beginn: beginn,
      mindestlaufzeitMonate: mlz,
      verlaengerungMonate: verlaengerung,
      kuendigungsfristMonate: frist,
      aktiv: true,
      stichtag: stichtag,
      warnfristTage: 0,
    );
    return 'Kündbar zum ${datumText(f.naechstesKuendbaresEnde!)} · '
        'Kündigung bis ${datumText(f.kuendigenBis!)}';
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final daten = VertraegeCompanion(
      name: Value(_name.text.trim()),
      anbieter: Value(_anbieter.text.trim()),
      kategorie: Value(_kategorie!),
      vertragsnummer: Value(_nummer.text.trim()),
      betrag: Value(zahlAusText(_betrag.text)!),
      intervall: Value(_intervall!),
      status: Value(_status),
      beginn: Value(datumAusText(_beginn.text)),
      mindestlaufzeitMonate: Value(_monate(_mindestlaufzeit.text)!),
      verlaengerungMonate: Value(_monate(_verlaengerung.text)!),
      kuendigungsfristMonate: Value(_monate(_kuendigungsfrist.text)!),
    );
    try {
      await ref.read(vertraegeRepositoryProvider).speichern(daten, bisher: widget.bisher);
      if (mounted) Navigator.of(context).pop();
    } on VertragsnameVergeben catch (e) {
      if (!mounted) return;
      setState(() => _speichert = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _loeschen() async {
    final vertrag = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Vertrag löschen?'),
        content: Text(
          '„${vertrag.name}“ und alle dazu erfassten Zahlungen werden gelöscht. '
          'Das lässt sich nicht rückgängig machen.',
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
    await ref.read(vertraegeRepositoryProvider).loeschen(vertrag);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kategorien = ref.watch(listenwerteProvider(Listen.kategorienAusgaben)).value;
    final statuswerte = ref.watch(listenwerteProvider(Listen.vertragsstatus)).value;
    final intervalle = ref.watch(intervalleProvider).value?.keys.toList();
    final stichtag = ref.watch(stichtagProvider);

    if (kategorien == null || statuswerte == null || intervalle == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    _intervall ??= intervalle.contains('monatlich') ? 'monatlich' : intervalle.firstOrNull;

    // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
    List<DropdownMenuItem<String>> auswahl(List<String> werte, String? aktuell) => [
          for (final w in {...werte, ?aktuell}) DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
        ];

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 608),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Mass.abstand24),
          child: Form(
            key: _formular,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.bisher == null ? 'Neuer Vertrag' : 'Vertrag bearbeiten',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _name,
                    autofocus: widget.bisher == null,
                    decoration: const InputDecoration(labelText: 'Vertrag'),
                    validator: (t) =>
                        _pflicht(t) ??
                        (widget.vergebeneNamen.contains(t!.trim())
                            ? 'Diesen Namen gibt es schon'
                            : null),
                  ),
                  TextFormField(
                    controller: _anbieter,
                    decoration: const InputDecoration(labelText: 'Anbieter'),
                  ),
                ]),
                Formularzeile(felder: [
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    initialValue: _kategorie,
                    decoration: const InputDecoration(labelText: 'Kategorie'),
                    items: auswahl(kategorien, _kategorie),
                    onChanged: (w) => _kategorie = w,
                    validator: (w) => w == null ? 'Pflichtfeld' : null,
                  ),
                  TextFormField(
                    controller: _nummer,
                    decoration: const InputDecoration(labelText: 'Vertragsnummer'),
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _betrag,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
                    validator: (t) {
                      final betrag = zahlAusText(t ?? '');
                      if (betrag == null) return 'Betrag angeben, z. B. 39,99';
                      return betrag < 0 ? 'Betrag darf nicht negativ sein' : null;
                    },
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    initialValue: _intervall,
                    decoration: const InputDecoration(labelText: 'Intervall'),
                    items: auswahl(intervalle, _intervall),
                    onChanged: (w) => _intervall = w,
                    validator: (w) => w == null ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  DatumFeld(controller: _beginn, bezeichnung: 'Beginn', kalenderStart: stichtag),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    initialValue: _status,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: auswahl(statuswerte, _status),
                    onChanged: (w) => _status = w ?? statusAktiv,
                  ),
                ]),
                Formularzeile(felder: [
                  for (final (bezeichnung, controller) in [
                    ('Mindestlaufzeit', _mindestlaufzeit),
                    ('Verlängerung', _verlaengerung),
                    ('Kündigungsfrist', _kuendigungsfrist),
                  ])
                    ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => TextFormField(
                        controller: controller,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: bezeichnung,
                          suffixText: controller.text.trim() == '1' ? 'Monat' : 'Monate',
                        ),
                        validator: _monatePruefen,
                      ),
                    ),
                ]),
                ListenableBuilder(
                  listenable:
                      Listenable.merge([_beginn, _mindestlaufzeit, _verlaengerung, _kuendigungsfrist]),
                  builder: (context, _) => Text(
                    _fristenVorschau(stichtag),
                    style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ),
                const SizedBox(height: Mass.abstand24),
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
