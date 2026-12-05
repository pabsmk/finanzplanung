import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/listen.dart' as listen;
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'vermoegen_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Prüft einen Betrag, der nicht negativ sein darf; [groesserNull] verlangt
/// zusätzlich mehr als 0.
String? _betragPruefen(String? text, {bool groesserNull = false}) {
  final betrag = zahlAusText(text ?? '');
  if (betrag == null) return 'Betrag angeben, z. B. 1.250,00';
  if (groesserNull && betrag <= 0) return 'Betrag muss größer als 0 sein';
  return betrag < 0 ? 'Betrag darf nicht negativ sein' : null;
}

/// Fragt, ob [was] gelöscht werden soll.
Future<bool> _loeschenBestaetigen(BuildContext context, String titel, String was) async {
  final bestaetigt = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titel),
      content: Text(was),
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
  return bestaetigt ?? false;
}

List<DropdownMenuItem<String>> _auswahl(Iterable<String> werte, String aktuell) => [
      // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
      for (final w in {...werte, aktuell})
        DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
    ];

/// Dialog zum Anlegen und Bearbeiten einer Vermögensposition
/// (Figma: „Dialog · Position bearbeiten“).
class PositionDialog extends ConsumerStatefulWidget {
  const PositionDialog({super.key, this.bisher});

  /// Die zu bearbeitende Position; `null` legt eine neue an.
  final VermoegenZeile? bisher;

  @override
  ConsumerState<PositionDialog> createState() => _PositionDialogState();
}

class _PositionDialogState extends ConsumerState<PositionDialog> {
  final _formular = GlobalKey<FormState>();
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung);
  late final _institut = TextEditingController(text: widget.bisher?.institut);
  late final _stand = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.stand),
  );
  late final _standPer = TextEditingController(
    text: switch (widget.bisher) {
      null => datumText(ref.read(stichtagProvider)),
      final p => p.standPer == null ? '' : datumText(p.standPer!),
    },
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late String _art = widget.bisher?.art ?? listen.vermoegensarten.first;
  late bool _liquide = widget.bisher?.liquide ?? true;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_bezeichnung, _institut, _stand, _standPer, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(vermoegenRepositoryProvider).speicherePosition(
          VermoegenspositionenCompanion(
            bezeichnung: Value(_bezeichnung.text.trim()),
            art: Value(_art),
            institut: Value(_institut.text.trim()),
            stand: Value(zahlAusText(_stand.text)!),
            standPer: Value(datumAusText(_standPer.text)),
            liquide: Value(_liquide),
            notiz: Value(_notiz.text.trim()),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final p = widget.bisher!;
    final ja = await _loeschenBestaetigen(
      context,
      'Position löschen?',
      '„${p.bezeichnung}“ mit ${euro(p.stand)} wird gelöscht.',
    );
    if (!ja) return;
    await ref.read(vermoegenRepositoryProvider).loeschePosition(p.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Position' : 'Position bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _bezeichnung,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Position'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _art,
            decoration: const InputDecoration(labelText: 'Art'),
            items: _auswahl(listen.vermoegensarten, _art),
            onChanged: (art) => _art = art ?? _art,
          ),
          TextFormField(
            controller: _institut,
            decoration: const InputDecoration(labelText: 'Institut'),
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _stand,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Stand', suffixText: '€'),
            validator: _betragPruefen,
          ),
          DatumFeld(
            controller: _standPer,
            bezeichnung: 'Stand per',
            kalenderStart: ref.watch(stichtagProvider),
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _liquide,
            decoration: const InputDecoration(labelText: 'Liquide'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (l) => _liquide = l ?? _liquide,
          ),
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
      ],
    );
  }
}

/// Dialog zum Anlegen und Bearbeiten eines Sparziels
/// (Figma: „Dialog · Sparziel bearbeiten“).
class SparzielDialog extends ConsumerStatefulWidget {
  const SparzielDialog({super.key, this.bisher});

  /// Das zu bearbeitende Sparziel; `null` legt ein neues an.
  final SparzielZeile? bisher;

  @override
  ConsumerState<SparzielDialog> createState() => _SparzielDialogState();
}

class _SparzielDialogState extends ConsumerState<SparzielDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _zielbetrag = _betrag(widget.bisher?.zielbetrag);
  late final _zieldatum = TextEditingController(
    text: widget.bisher?.zieldatum == null ? '' : datumText(widget.bisher!.zieldatum!),
  );
  late final _gespart = _betrag(widget.bisher?.bereitsGespart ?? 0);
  late final _rate = _betrag(widget.bisher?.geplanteRate ?? 0);
  late String _prioritaet = widget.bisher?.prioritaet ?? listen.prioritaeten[1];
  bool _speichert = false;

  static TextEditingController _betrag(double? wert) =>
      TextEditingController(text: wert == null ? '' : zahlText(wert));

  @override
  void dispose() {
    for (final c in [_name, _zielbetrag, _zieldatum, _gespart, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(vermoegenRepositoryProvider).speichereSparziel(
          SparzieleCompanion(
            name: Value(_name.text.trim()),
            prioritaet: Value(_prioritaet),
            zielbetrag: Value(zahlAusText(_zielbetrag.text)!),
            zieldatum: Value(datumAusText(_zieldatum.text)),
            bereitsGespart: Value(zahlAusText(_gespart.text)!),
            geplanteRate: Value(zahlAusText(_rate.text)!),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final z = widget.bisher!;
    final ja = await _loeschenBestaetigen(
      context,
      'Sparziel löschen?',
      '„${z.name}“ über ${euro(z.zielbetrag)} wird gelöscht.',
    );
    if (!ja) return;
    await ref.read(vermoegenRepositoryProvider).loescheSparziel(z.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    Widget betrag(TextEditingController controller, String bezeichnung, {bool groesserNull = false}) =>
        TextFormField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: '€'),
          validator: (t) => _betragPruefen(t, groesserNull: groesserNull),
        );

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neues Sparziel' : 'Sparziel bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Sparziel'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          betrag(_zielbetrag, 'Zielbetrag', groesserNull: true),
          DatumFeld(
            controller: _zieldatum,
            bezeichnung: 'Zieldatum',
            kalenderStart: ref.watch(stichtagProvider),
          ),
        ]),
        Formularzeile(felder: [
          betrag(_gespart, 'Bereits gespart'),
          betrag(_rate, 'Geplante Rate'),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _prioritaet,
            decoration: const InputDecoration(labelText: 'Priorität'),
            items: _auswahl(listen.prioritaeten, _prioritaet),
            onChanged: (p) => _prioritaet = p ?? _prioritaet,
          ),
          const SizedBox.shrink(),
        ]),
      ],
    );
  }
}

/// Dialog, der Vermögen und Schulden zum Ende eines Monats festhält.
class StandDialog extends ConsumerStatefulWidget {
  const StandDialog({
    super.key,
    this.bisher,
    required this.monat,
    required this.vermoegen,
    required this.schulden,
  });

  /// Der zu ändernde Stand; `null` hält einen neuen fest.
  final VermoegensstandZeile? bisher;

  /// Vorbelegung: Monatsende und die aktuellen Werte.
  final DateTime monat;
  final double vermoegen;
  final double schulden;

  @override
  ConsumerState<StandDialog> createState() => _StandDialogState();
}

class _StandDialogState extends ConsumerState<StandDialog> {
  final _formular = GlobalKey<FormState>();
  late final _monat = TextEditingController(text: datumText(widget.monat));
  late final _vermoegen = TextEditingController(text: zahlText(widget.vermoegen));
  late final _schulden = TextEditingController(text: zahlText(widget.schulden));
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_monat, _vermoegen, _schulden]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final repo = ref.read(vermoegenRepositoryProvider);
    // Ein Stand gilt immer für das Ende seines Monats.
    final monat = eomonth(datumAusText(_monat.text)!);
    final bisher = widget.bisher;
    if (bisher != null && bisher.monat != monat) await repo.loescheStand(bisher.monat);
    await repo.speichereStand(
      monat: monat,
      vermoegen: zahlAusText(_vermoegen.text)!,
      schulden: zahlAusText(_schulden.text)!,
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    await ref.read(vermoegenRepositoryProvider).loescheStand(widget.bisher!.monat);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    Widget betrag(TextEditingController controller, String bezeichnung) => TextFormField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: '€'),
          validator: _betragPruefen,
        );

    return Dialograhmen(
      titel: widget.bisher == null ? 'Stand festhalten' : 'Stand bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Der Stand gilt für das Ende des Monats. Ein vorhandener Stand desselben Monats wird '
          'ersetzt.',
        ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _monat,
            bezeichnung: 'Monatsende',
            kalenderStart: widget.monat,
            pflicht: true,
          ),
          const SizedBox.shrink(),
        ]),
        Formularzeile(felder: [betrag(_vermoegen, 'Vermögen'), betrag(_schulden, 'Schulden')]),
      ],
    );
  }
}
