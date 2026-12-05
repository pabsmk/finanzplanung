import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/listen.dart' as listen;
import '../../data/zaehler_repository.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'zaehler_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Übliche Einheit je Medium, als Vorschlag für neue Zähler.
const _einheiten = {'Strom': 'kWh', 'Wasser': 'm³', 'Gas': 'm³', 'Heizung / Wärme': 'kWh'};

String? _zahlPruefen(String? text, {bool pflicht = true}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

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

/// Dialog zum Anlegen und Bearbeiten eines Zählers mit Tarif
/// (Figma: „Dialog · Zähler bearbeiten“).
class ZaehlerDialog extends ConsumerStatefulWidget {
  const ZaehlerDialog({super.key, this.bisher, this.ablesungen = 0});

  /// Der zu bearbeitende Zähler; `null` legt einen neuen an.
  final ZaehlerZeile? bisher;

  /// Zahl seiner Ablesungen – sie gehen beim Löschen mit.
  final int ablesungen;

  @override
  ConsumerState<ZaehlerDialog> createState() => _ZaehlerDialogState();
}

class _ZaehlerDialogState extends ConsumerState<ZaehlerDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _einheit = TextEditingController(
    text: widget.bisher?.einheit ?? _einheiten[listen.medien.first],
  );
  late final _nummer = TextEditingController(text: widget.bisher?.zaehlernummer);
  late final _anbieter = TextEditingController(text: widget.bisher?.anbieter);
  late final _arbeitspreis = _zahl(widget.bisher?.arbeitspreis);
  late final _grundpreis = _zahl(widget.bisher?.grundpreisMonat);
  late final _abschlag = _zahl(widget.bisher?.abschlagMonat);
  late final _beginn = TextEditingController(
    text: widget.bisher?.abrechnungsbeginn == null
        ? ''
        : datumText(widget.bisher!.abrechnungsbeginn!),
  );
  late final _anfangsstand = TextEditingController(
    text: widget.bisher?.standBeiBeginn == null ? '' : zahlGenau(widget.bisher!.standBeiBeginn!),
  );
  late String _medium = widget.bisher?.medium ?? listen.medien.first;
  String? _vergeben;
  bool _speichert = false;

  static TextEditingController _zahl(double? wert) =>
      TextEditingController(text: wert == null ? '' : zahlGenau(wert));

  @override
  void dispose() {
    for (final c in [
      _name, _einheit, _nummer, _anbieter, _arbeitspreis, _grundpreis, _abschlag, _beginn,
      _anfangsstand,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    _vergeben = null;
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final name = _name.text.trim();
    try {
      await ref.read(zaehlerRepositoryProvider).speichereZaehler(
            ZaehlerCompanion(
              name: Value(name),
              medium: Value(_medium),
              zaehlernummer: Value(_nummer.text.trim()),
              anbieter: Value(_anbieter.text.trim()),
              einheit: Value(_einheit.text.trim()),
              arbeitspreis: Value(zahlAusText(_arbeitspreis.text) ?? 0),
              grundpreisMonat: Value(zahlAusText(_grundpreis.text) ?? 0),
              abschlagMonat: Value(zahlAusText(_abschlag.text) ?? 0),
              abrechnungsbeginn: Value(datumAusText(_beginn.text)),
              standBeiBeginn: Value(zahlAusText(_anfangsstand.text)),
            ),
            id: widget.bisher?.id,
          );
      if (mounted) Navigator.of(context).pop();
    } on ZaehlernameVergeben {
      if (!mounted) return;
      setState(() {
        _vergeben = name;
        _speichert = false;
      });
      _formular.currentState!.validate();
    }
  }

  Future<void> _loeschen() async {
    final z = widget.bisher!;
    final n = widget.ablesungen;
    final ja = await _loeschenBestaetigen(
      context,
      'Zähler löschen?',
      '„${z.name}“ wird gelöscht'
          '${n == 0 ? '.' : n == 1 ? ' – mit seiner Ablesung.' : ' – mit seinen $n Ablesungen.'}',
    );
    if (!ja) return;
    await ref.read(zaehlerRepositoryProvider).loescheZaehler(z.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    Widget zahl(TextEditingController controller, String bezeichnung, {String? einheit}) =>
        TextFormField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: einheit),
          validator: (t) => _zahlPruefen(t, pflicht: false),
        );

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer Zähler' : 'Zähler bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Zähler'),
            validator: (t) {
              final name = (t ?? '').trim();
              if (name.isEmpty) return 'Pflichtfeld';
              return name == _vergeben ? 'Diesen Zähler gibt es schon' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _medium,
            decoration: const InputDecoration(labelText: 'Medium'),
            items: [
              for (final m in {...listen.medien, _medium})
                DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (m) {
              if (m == null) return;
              // Die Einheit folgt dem Medium, solange sie noch die vorgeschlagene ist.
              if (_einheit.text.trim() == (_einheiten[_medium] ?? '')) {
                _einheit.text = _einheiten[m] ?? '';
              }
              _medium = m;
            },
          ),
          TextFormField(
            controller: _einheit,
            decoration: const InputDecoration(labelText: 'Einheit'),
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _nummer,
            decoration: const InputDecoration(labelText: 'Zählernummer'),
          ),
          TextFormField(
            controller: _anbieter,
            decoration: const InputDecoration(labelText: 'Anbieter'),
          ),
        ]),
        Formularzeile(felder: [
          zahl(_arbeitspreis, 'Arbeitspreis', einheit: '€'),
          zahl(_grundpreis, 'Grundpreis pro Monat', einheit: '€'),
        ]),
        Formularzeile(felder: [
          zahl(_abschlag, 'Abschlag pro Monat', einheit: '€'),
          DatumFeld(
            controller: _beginn,
            bezeichnung: 'Abrechnungsbeginn',
            kalenderStart: ref.watch(stichtagProvider),
          ),
        ]),
        Formularzeile(felder: [zahl(_anfangsstand, 'Stand bei Beginn'), const SizedBox.shrink()]),
      ],
    );
  }
}

/// Dialog zum Erfassen und Bearbeiten einer Ablesung
/// (Figma: „Dialog · Ablesung erfassen“).
class AblesungDialog extends ConsumerStatefulWidget {
  const AblesungDialog({super.key, required this.zaehler, this.bisher, this.vorgabeZaehlerId});

  /// Die Zähler zur Auswahl; mindestens einer.
  final List<ZaehlerZeile> zaehler;

  /// Die zu bearbeitende Ablesung; `null` erfasst eine neue.
  final ZaehlerstandZeile? bisher;

  /// Zähler, der bei einer neuen Ablesung vorgewählt ist.
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<AblesungDialog> createState() => _AblesungDialogState();
}

class _AblesungDialogState extends ConsumerState<AblesungDialog> {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.id;
  late final _datum = TextEditingController(
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _stand = TextEditingController(
    text: widget.bisher == null ? '' : zahlGenau(widget.bisher!.stand),
  );
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  bool _vorhanden = false;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_datum, _stand, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    _vorhanden = false;
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    try {
      await ref.read(zaehlerRepositoryProvider).speichereStand(
            zaehlerId: _zaehlerId,
            datum: datumAusText(_datum.text)!,
            stand: zahlAusText(_stand.text)!,
            notiz: _notiz.text.trim(),
            id: widget.bisher?.id,
          );
      if (mounted) Navigator.of(context).pop();
    } on AblesungVorhanden {
      if (!mounted) return;
      setState(() {
        _vorhanden = true;
        _speichert = false;
      });
      _formular.currentState!.validate();
    }
  }

  Future<void> _loeschen() async {
    await ref.read(zaehlerRepositoryProvider).loescheStand(widget.bisher!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final einheit = widget.zaehler.where((z) => z.id == _zaehlerId).firstOrNull?.einheit;
    return Dialograhmen(
      titel: widget.bisher == null ? 'Ablesung erfassen' : 'Ablesung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _zaehlerId,
            decoration: const InputDecoration(labelText: 'Zähler'),
            items: [
              for (final z in widget.zaehler)
                DropdownMenuItem(value: z.id, child: Text(z.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (id) => setState(() => _zaehlerId = id ?? _zaehlerId),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: ref.watch(stichtagProvider),
            pflicht: true,
            pruefen: (_) => _vorhanden ? 'Für diesen Tag gibt es schon eine Ablesung' : null,
          ),
          TextFormField(
            controller: _stand,
            autofocus: widget.bisher == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Zählerstand',
              suffixText: (einheit ?? '').isEmpty ? null : einheit,
            ),
            validator: _zahlPruefen,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
      ],
    );
  }
}
