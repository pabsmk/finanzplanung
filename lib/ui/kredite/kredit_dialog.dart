import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/excel/finanzmathe.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/formularzeile.dart';
import 'kredite_anbieter.dart';

/// Dialog zum Anlegen und Bearbeiten eines Kredits
/// (Figma: „Dialog · Kredit bearbeiten“).
class KreditDialog extends ConsumerStatefulWidget {
  const KreditDialog({super.key, this.bisher, required this.vergebeneNamen});

  /// Der zu bearbeitende Kredit; `null` legt einen neuen an.
  final KreditZeile? bisher;

  /// Namen aller anderen Kredite – der Name muss eindeutig sein.
  final Set<String> vergebeneNamen;

  @override
  ConsumerState<KreditDialog> createState() => _KreditDialogState();
}

class _KreditDialogState extends ConsumerState<KreditDialog> {
  /// Längste Laufzeit, die der Tilgungsplan darstellt (50 Jahre).
  static const _maxLaufzeit = 600;

  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _bank = TextEditingController(text: widget.bisher?.bank);
  late final _summe = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.kreditsumme),
  );
  late final _zins = TextEditingController(
    text: widget.bisher == null ? '' : zahlKurz(widget.bisher!.zinssatz * 100),
  );
  late final _laufzeit = TextEditingController(text: widget.bisher?.laufzeitMonate.toString());
  late final _ersteRate = TextEditingController(
    text: widget.bisher == null ? '' : datumText(widget.bisher!.ersteRate),
  );
  late final _erfasstAb = TextEditingController(
    text: widget.bisher?.erfasstAb == null ? '' : datumText(widget.bisher!.erfasstAb!),
  );
  late final _anteil1 = TextEditingController(
    text: zahlKurz((widget.bisher?.anteilPerson1 ?? 1) * 100),
  );
  late String? _verwendung = widget.bisher?.verwendung;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_name, _bank, _summe, _zins, _laufzeit, _ersteRate, _erfasstAb, _anteil1]) {
      c.dispose();
    }
    super.dispose();
  }

  static String? _pflicht(String? text) => (text ?? '').trim().isEmpty ? 'Pflichtfeld' : null;

  int? get _laufzeitMonate {
    final n = int.tryParse(_laufzeit.text.trim());
    return (n == null || n < 1 || n > _maxLaufzeit) ? null : n;
  }

  /// Prozenteingabe als Anteil (0..1); `null` außerhalb von 0 bis [max] %.
  static double? _anteil(String text, {double max = 100}) {
    final p = zahlAusText(text);
    return (p == null || p < 0 || p > max) ? null : p / 100;
  }

  /// Zeigt schon beim Ausfüllen, welche Rate sich aus den Angaben ergibt.
  String get _vorschau {
    final summe = zahlAusText(_summe.text);
    final zins = _anteil(_zins.text);
    final laufzeit = _laufzeitMonate;
    final ersteRate = datumAusText(_ersteRate.text);
    if (summe == null || summe <= 0 || zins == null || laufzeit == null || ersteRate == null) {
      return 'Kreditsumme, Zinssatz, Laufzeit und erste Rate ergeben die Monatsrate.';
    }
    final rate = pmt(zins / 12, laufzeit, -summe);
    return 'Monatsrate ${euro(rate)} · letzte Rate ${datumText(edate(ersteRate, laufzeit - 1))} · '
        'Zinsen gesamt ${euro(rate * laufzeit - summe)}';
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final daten = KrediteCompanion(
      name: Value(_name.text.trim()),
      bank: Value(_bank.text.trim()),
      kreditsumme: Value(zahlAusText(_summe.text)!),
      zinssatz: Value(_anteil(_zins.text)!),
      laufzeitMonate: Value(_laufzeitMonate!),
      ersteRate: Value(datumAusText(_ersteRate.text)!),
      erfasstAb: Value(datumAusText(_erfasstAb.text)),
      anteilPerson1: Value(_anteil(_anteil1.text)!),
      verwendung: Value(_verwendung!),
    );
    try {
      await ref.read(krediteRepositoryProvider).speichern(daten, bisher: widget.bisher);
      if (mounted) Navigator.of(context).pop();
    } on KreditnameVergeben catch (e) {
      if (!mounted) return;
      setState(() => _speichert = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _loeschen() async {
    final kredit = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kredit löschen?'),
        content: Text(
          '„${kredit.name}“ und alle dazu erfassten Raten und Sondertilgungen werden gelöscht. '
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
    await ref.read(krediteRepositoryProvider).loeschen(kredit);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final verwendungen = ref.watch(listenwerteProvider(Listen.kreditverwendungen)).value;
    final (name1, name2) = ref.watch(personennamenProvider);
    final stichtag = ref.watch(stichtagProvider);

    if (verwendungen == null) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    _verwendung ??= verwendungen.firstOrNull;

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
                  widget.bisher == null ? 'Neuer Kredit' : 'Kredit bearbeiten',
                  style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _name,
                    autofocus: widget.bisher == null,
                    decoration: const InputDecoration(labelText: 'Kredit'),
                    validator: (t) =>
                        _pflicht(t) ??
                        (widget.vergebeneNamen.contains(t!.trim())
                            ? 'Diesen Namen gibt es schon'
                            : null),
                  ),
                  TextFormField(
                    controller: _bank,
                    decoration: const InputDecoration(labelText: 'Bank'),
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _summe,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Kreditsumme', suffixText: '€'),
                    validator: (t) {
                      final summe = zahlAusText(t ?? '');
                      return (summe == null || summe <= 0) ? 'Betrag über 0 angeben' : null;
                    },
                  ),
                  TextFormField(
                    controller: _zins,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Zinssatz pro Jahr', suffixText: '%'),
                    validator: (t) =>
                        _anteil(t ?? '') == null ? 'Zinssatz von 0 bis 100 angeben' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _laufzeit,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Laufzeit', suffixText: 'Monate'),
                    validator: (_) =>
                        _laufzeitMonate == null ? 'Ganze Zahl von 1 bis $_maxLaufzeit' : null,
                  ),
                  DatumFeld(
                    controller: _ersteRate,
                    bezeichnung: 'Erste Rate',
                    kalenderStart: stichtag,
                    pflicht: true,
                  ),
                ]),
                Formularzeile(felder: [
                  DatumFeld(
                    controller: _erfasstAb,
                    bezeichnung: 'Zahlungen erfasst ab',
                    kalenderStart: stichtag,
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                    initialValue: _verwendung,
                    decoration: const InputDecoration(labelText: 'Verwendung'),
                    items: [
                      for (final w in {...verwendungen, ?_verwendung})
                        DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (w) => _verwendung = w,
                    validator: (w) => w == null ? 'Pflichtfeld' : null,
                  ),
                ]),
                Formularzeile(felder: [
                  TextFormField(
                    controller: _anteil1,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Anteil $name1', suffixText: '%'),
                    validator: (t) =>
                        _anteil(t ?? '') == null ? 'Anteil von 0 bis 100 angeben' : null,
                  ),
                  // Der zweite Anteil ergibt sich; er ist nur zur Kontrolle sichtbar.
                  ListenableBuilder(
                    listenable: _anteil1,
                    builder: (context, _) {
                      final anteil = _anteil(_anteil1.text);
                      return InputDecorator(
                        decoration: InputDecoration(labelText: 'Anteil $name2', enabled: false),
                        child: Text(
                          anteil == null ? '–' : prozent(1 - anteil, nachkommastellen: 0),
                          style: text.bodyLarge?.copyWith(color: AppFarben.textTertiaer),
                        ),
                      );
                    },
                  ),
                ]),
                ListenableBuilder(
                  listenable: Listenable.merge([_summe, _zins, _laufzeit, _ersteRate]),
                  builder: (context, _) => Text(
                    _vorschau,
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
