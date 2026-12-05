import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/zaehler/medien.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

/// Dialog zum Anlegen und Bearbeiten eines Zählers oder Vorrats
/// (Figma: „Dialog · Zähler bearbeiten“ und „Dialog · Vorrat bearbeiten“).
/// Ein neu angelegter Zähler schließt den Dialog mit seiner id – der Aufrufer
/// fragt danach gleich nach den Preisen.
class ZaehlerDialog extends ConsumerStatefulWidget {
  const ZaehlerDialog({super.key, this.bisher, this.anhang = const []});

  /// Der zu bearbeitende Zähler; `null` legt einen neuen an.
  final ZaehlerZeile? bisher;

  /// Was beim Löschen mitgeht, z. B. „13 Ablesungen“, „2 Preisstände“.
  final List<String> anhang;

  @override
  ConsumerState<ZaehlerDialog> createState() => _ZaehlerDialogState();
}

class _ZaehlerDialogState extends ConsumerState<ZaehlerDialog> {
  final _formular = GlobalKey<FormState>();
  late String _medium = widget.bisher?.medium ?? medienvorgaben.keys.first;
  late bool _istVorrat = widget.bisher?.istVorrat ?? vorgabeFuer(_medium).istVorrat;
  late bool _preisInCent = widget.bisher?.preisInCent ?? vorgabeFuer(_medium).preisInCent;
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _nummer = TextEditingController(text: widget.bisher?.zaehlernummer);
  late final _einheit = TextEditingController(
    text: widget.bisher?.einheit ?? vorgabeFuer(_medium).einheit,
  );
  late final _abrechnungseinheit = TextEditingController(
    text: widget.bisher?.abrechnungseinheit ?? vorgabeFuer(_medium).abrechnungseinheit,
  );
  late final _beginn = TextEditingController(
    text: widget.bisher?.abrechnungsbeginn == null
        ? ''
        : datumText(widget.bisher!.abrechnungsbeginn!),
  );
  late final _anfangsstand = TextEditingController(
    text: zahlFuerFeld(widget.bisher?.standBeiBeginn),
  );
  late final _meldebestand = TextEditingController(
    text: zahlFuerFeld(widget.bisher?.meldebestand),
  );
  String? _vergeben;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [
      _name, _nummer, _einheit, _abrechnungseinheit, _beginn, _anfangsstand, _meldebestand,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Einheiten, Art und Preiseingabe folgen dem Medium, solange sie noch die
  /// vorgeschlagenen sind.
  void _mediumGewaehlt(String medium) {
    final alt = vorgabeFuer(_medium);
    final neu = vorgabeFuer(medium);
    setState(() {
      if (_einheit.text.trim() == alt.einheit) _einheit.text = neu.einheit;
      if (_abrechnungseinheit.text.trim() == alt.abrechnungseinheit) {
        _abrechnungseinheit.text = neu.abrechnungseinheit;
      }
      if (widget.bisher == null) {
        _istVorrat = neu.istVorrat;
        _preisInCent = neu.preisInCent;
      }
      _medium = medium;
    });
  }

  Future<void> _speichern() async {
    _vergeben = null;
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final name = _name.text.trim();
    final einheit = _einheit.text.trim();
    final abgerechnetIn = _abrechnungseinheit.text.trim();
    try {
      final id = await ref.read(zaehlerRepositoryProvider).speichereZaehler(
            ZaehlerCompanion(
              name: Value(name),
              medium: Value(_medium),
              zaehlernummer: Value(_istVorrat ? '' : _nummer.text.trim()),
              istVorrat: Value(_istVorrat),
              einheit: Value(einheit),
              abrechnungseinheit:
                  Value(_istVorrat || abgerechnetIn == einheit ? '' : abgerechnetIn),
              preisInCent: Value(!_istVorrat && _preisInCent),
              abrechnungsbeginn: Value(datumAusText(_beginn.text)),
              standBeiBeginn: Value(zahlAusText(_anfangsstand.text)),
              meldebestand: Value(_istVorrat ? zahlAusText(_meldebestand.text) : null),
            ),
            id: widget.bisher?.id,
          );
      if (mounted) Navigator.of(context).pop(widget.bisher == null && !_istVorrat ? id : null);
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
    final teile = widget.anhang;
    final mit = switch (teile.length) {
      0 => '.',
      1 => ' – mit ${teile.single}.',
      _ => ' – mit ${teile.take(teile.length - 1).join(', ')} und ${teile.last}.',
    };
    final ja = await loeschenBestaetigen(
      context,
      z.istVorrat ? 'Vorrat löschen?' : 'Zähler löschen?',
      '„${z.name}“ wird gelöscht$mit',
    );
    if (!ja) return;
    await ref.read(zaehlerRepositoryProvider).loescheZaehler(z.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    final einheit = _einheit.text.trim();
    final stichtag = ref.watch(stichtagProvider);

    return Dialograhmen(
      titel: neu
          ? 'Neuer Zähler oder Vorrat'
          : _istVorrat
              ? 'Vorrat bearbeiten'
              : 'Zähler bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: neu,
            decoration: const InputDecoration(labelText: 'Zähler oder Vorrat'),
            validator: (t) {
              final name = (t ?? '').trim();
              if (name.isEmpty) return 'Pflichtfeld';
              return name == _vergeben ? 'Diesen Namen gibt es schon' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _medium,
            decoration: const InputDecoration(labelText: 'Medium'),
            items: [
              for (final m in {...medienvorgaben.keys, _medium})
                DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (m) => m == null ? null : _mediumGewaehlt(m),
          ),
          DropdownButtonFormField<bool>(
            // Die Art folgt dem Medium; der Schlüssel baut das Feld dann neu.
            key: ValueKey(_istVorrat),
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _istVorrat,
            decoration: InputDecoration(
              labelText: 'Art',
              helperText: neu ? null : 'steht nach dem Anlegen fest',
            ),
            items: const [
              DropdownMenuItem(value: false, child: Text('Zähler')),
              DropdownMenuItem(value: true, child: Text('Vorrat')),
            ],
            // Die Ablesungen eines Zählers sind keine Bestände – und umgekehrt.
            onChanged: neu ? (v) => setState(() => _istVorrat = v ?? _istVorrat) : null,
          ),
        ]),
        if (_istVorrat) ...[
          Formularzeile(felder: [
            TextFormField(
              controller: _einheit,
              decoration: const InputDecoration(labelText: 'Einheit'),
              onChanged: (_) => setState(() {}),
            ),
            Zahlenfeld(
              controller: _meldebestand,
              bezeichnung: 'Nachbestellen unter',
              einheit: einheit,
            ),
          ]),
          Formularzeile(felder: [
            DatumFeld(
              controller: _beginn,
              bezeichnung: 'Auswertung ab',
              kalenderStart: stichtag,
            ),
            Zahlenfeld(
              controller: _anfangsstand,
              bezeichnung: 'Bestand zu Beginn',
              einheit: einheit,
            ),
          ]),
          const Dialogfusstext(
            'Lieferungen stehen im Bereich „Lieferungen“, der Bestand wird wie ein Zählerstand '
            'abgelesen. Ohne „Auswertung ab“ zählt ab der ersten Ablesung. Feste Kosten wie '
            'Tankmiete oder Wartung gehören in den Bereich „Preise“.',
          ),
        ] else ...[
          Formularzeile(felder: [
            TextFormField(
              controller: _nummer,
              decoration: const InputDecoration(labelText: 'Zählernummer'),
            ),
            DropdownButtonFormField<bool>(
              key: ValueKey(_preisInCent),
              isExpanded: true,
              icon: auswahlpfeil,
              initialValue: _preisInCent,
              decoration: const InputDecoration(labelText: 'Arbeitspreis eingeben in'),
              items: const [
                DropdownMenuItem(value: true, child: Text('Cent je Einheit')),
                DropdownMenuItem(value: false, child: Text('Euro je Einheit')),
              ],
              onChanged: (v) => setState(() => _preisInCent = v ?? _preisInCent),
            ),
          ]),
          Formularzeile(felder: [
            TextFormField(
              controller: _einheit,
              decoration: const InputDecoration(labelText: 'Einheit des Zählers'),
              onChanged: (_) => setState(() {}),
            ),
            TextFormField(
              controller: _abrechnungseinheit,
              decoration: InputDecoration(
                labelText: 'Abgerechnet in',
                hintText: einheit.isEmpty ? null : einheit,
                helperText: 'bei Gas: kWh, sonst leer',
              ),
            ),
          ]),
          Formularzeile(felder: [
            DatumFeld(
              controller: _beginn,
              bezeichnung: 'Abrechnungsbeginn',
              kalenderStart: stichtag,
            ),
            Zahlenfeld(
              controller: _anfangsstand,
              bezeichnung: 'Stand bei Beginn',
              einheit: einheit,
            ),
          ]),
          const Dialogfusstext(
            'Preise, Grundpreis, Abschlag und Anbieter stehen mit ihrem Verlauf im Bereich '
            '„Preise“.',
          ),
        ],
      ],
    );
  }
}

/// Dialog zum Erfassen und Bearbeiten einer Ablesung
/// (Figma: „Dialog · Ablesung erfassen“, auch „· Zählerwechsel“).
class AblesungDialog extends ConsumerStatefulWidget {
  const AblesungDialog({super.key, required this.zaehler, this.bisher, this.vorgabeZaehlerId});

  /// Die Zähler und Vorräte zur Auswahl; mindestens einer.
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
  late final _stand = TextEditingController(text: zahlFuerFeld(widget.bisher?.stand));
  late final _neuerStand = TextEditingController(text: zahlFuerFeld(widget.bisher?.neuerStand));
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late bool _wechsel = widget.bisher?.neuerStand != null;
  bool _vorhanden = false;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_datum, _stand, _neuerStand, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  ZaehlerZeile? get _zaehler => widget.zaehler.where((z) => z.id == _zaehlerId).firstOrNull;

  Future<void> _speichern() async {
    _vorhanden = false;
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final wechsel = _wechsel && !(_zaehler?.istVorrat ?? false);
    try {
      await ref.read(zaehlerRepositoryProvider).speichereStand(
            zaehlerId: _zaehlerId,
            datum: datumAusText(_datum.text)!,
            stand: zahlAusText(_stand.text)!,
            neuerStand: wechsel ? zahlAusText(_neuerStand.text) : null,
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
    final zaehler = _zaehler;
    final einheit = zaehler?.einheit;
    final istVorrat = zaehler?.istVorrat ?? false;
    return Dialograhmen(
      titel: widget.bisher == null ? 'Ablesung erfassen' : 'Ablesung bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          Zaehlerauswahl(
            zaehler: widget.zaehler,
            gewaehlt: _zaehlerId,
            onChanged: (id) => setState(() => _zaehlerId = id),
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
          Zahlenfeld(
            controller: _stand,
            bezeichnung: istVorrat ? 'Bestand' : 'Zählerstand',
            einheit: einheit,
            pflicht: true,
            autofocus: widget.bisher == null,
          ),
        ]),
        if (!istVorrat)
          CheckboxListTile(
            value: _wechsel,
            onChanged: (v) => setState(() => _wechsel = v ?? false),
            title: const Text('Zähler wurde an diesem Tag getauscht'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        if (!istVorrat && _wechsel) ...[
          const SizedBox(height: 12),
          Formularzeile(felder: [
            Zahlenfeld(
              controller: _neuerStand,
              bezeichnung: 'Anfangsstand des neuen Zählers',
              einheit: einheit,
              pflicht: true,
            ),
          ]),
          const Dialogfusstext(
            'Der Zählerstand oben ist der Endstand des alten Zählers. Der Verbrauch läuft über '
            'den Wechsel hinweg weiter; die Zählernummer änderst du beim Zähler.',
          ),
        ] else if (!istVorrat)
          const SizedBox(height: 12),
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
