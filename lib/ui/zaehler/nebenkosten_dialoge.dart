import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'nebenkosten_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

String? _zahlPruefen(String? text, {bool pflicht = true, double? max}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  if (zahl < 0) return 'Der Wert darf nicht negativ sein';
  return max != null && zahl > max ? 'Höchstens ${zahlKurz(max)}' : null;
}

String? _anzahlPruefen(String? text) {
  final zahl = int.tryParse((text ?? '').trim());
  return zahl == null || zahl < 1 ? 'Ganze Zahl ab 1' : null;
}

/// Dialog für Zeitraum, Flächen, Personen und Vorauszahlung der Abrechnung
/// (Figma: „Dialog · Eckdaten ändern“).
class EckdatenDialog extends ConsumerStatefulWidget {
  const EckdatenDialog({super.key, this.bisher});

  /// Die gespeicherten Eckdaten; `null` beim ersten Ausfüllen.
  final NebenkosteneckdatenZeile? bisher;

  @override
  ConsumerState<EckdatenDialog> createState() => _EckdatenDialogState();
}

class _EckdatenDialogState extends ConsumerState<EckdatenDialog> {
  final _formular = GlobalKey<FormState>();
  late Wohnform _wohnform = Wohnform.von(widget.bisher?.wohnform ?? Wohnform.miete.bezeichnung);
  late final _von = _datum(widget.bisher?.von);
  late final _bis = _datum(widget.bisher?.bis);
  late final _erhalten = _datum(widget.bisher?.erhaltenAm);
  late final _vorauszahlung = _zahl(widget.bisher?.vorauszahlungMonat);
  late final _wohnflaeche = _zahl(widget.bisher?.wohnflaeche);
  late final _wohnflaecheHaus = _zahl(widget.bisher?.wohnflaecheHaus);
  late final _personen = TextEditingController(text: '${widget.bisher?.personen ?? 1}');
  late final _personenHaus = TextEditingController(text: '${widget.bisher?.personenHaus ?? 1}');
  late final _einheiten = TextEditingController(text: '${widget.bisher?.einheiten ?? 1}');
  late final _vergleichswert = _zahl(widget.bisher?.vergleichswert);
  bool _speichert = false;

  static TextEditingController _datum(DateTime? d) =>
      TextEditingController(text: d == null ? '' : datumText(d));
  static TextEditingController _zahl(double? wert) =>
      TextEditingController(text: wert == null || wert == 0 ? '' : zahlGenau(wert));

  @override
  void dispose() {
    for (final c in [
      _von, _bis, _erhalten, _vorauszahlung, _wohnflaeche, _wohnflaecheHaus, _personen,
      _personenHaus, _einheiten, _vergleichswert,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(nebenkostenRepositoryProvider).speichereEckdaten(
          NebenkosteneckdatenCompanion(
            wohnform: Value(_wohnform.bezeichnung),
            von: Value(datumAusText(_von.text)),
            bis: Value(datumAusText(_bis.text)),
            erhaltenAm: Value(datumAusText(_erhalten.text)),
            vorauszahlungMonat: Value(zahlAusText(_vorauszahlung.text) ?? 0),
            wohnflaeche: Value(zahlAusText(_wohnflaeche.text) ?? 0),
            wohnflaecheHaus: Value(zahlAusText(_wohnflaecheHaus.text) ?? 0),
            personen: Value(int.parse(_personen.text.trim())),
            personenHaus: Value(int.parse(_personenHaus.text.trim())),
            einheiten: Value(int.parse(_einheiten.text.trim())),
            vergleichswert: Value(zahlAusText(_vergleichswert.text) ?? 0),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    Widget zahl(TextEditingController c, String bezeichnung, {String? einheit}) => TextFormField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: einheit),
          validator: (t) => _zahlPruefen(t, pflicht: false),
        );
    Widget anzahl(TextEditingController c, String bezeichnung) => TextFormField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: bezeichnung),
          validator: _anzahlPruefen,
        );

    return Dialograhmen(
      titel: 'Eckdaten ändern',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        Formularzeile(felder: [
          DropdownButtonFormField<Wohnform>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _wohnform,
            decoration: const InputDecoration(labelText: 'Wohnsituation'),
            items: [
              for (final w in Wohnform.values)
                DropdownMenuItem(value: w, child: Text(w.bezeichnung)),
            ],
            onChanged: (w) => _wohnform = w ?? _wohnform,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(controller: _von, bezeichnung: 'Zeitraum von', kalenderStart: stichtag),
          DatumFeld(
            controller: _bis,
            bezeichnung: 'Zeitraum bis',
            kalenderStart: stichtag,
            pruefen: (bis) {
              final von = datumAusText(_von.text);
              return von != null && bis.isBefore(von) ? 'Liegt vor dem Beginn' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _erhalten,
            bezeichnung: 'Abrechnung erhalten am',
            kalenderStart: stichtag,
          ),
          zahl(_vorauszahlung, 'Vorauszahlung pro Monat', einheit: '€'),
        ]),
        Formularzeile(felder: [
          zahl(_wohnflaeche, 'Meine Wohnfläche', einheit: 'm²'),
          zahl(_wohnflaecheHaus, 'Gesamtwohnfläche Haus', einheit: 'm²'),
        ]),
        Formularzeile(felder: [
          anzahl(_personen, 'Personen im Haushalt'),
          anzahl(_personenHaus, 'Personen im Haus'),
        ]),
        Formularzeile(felder: [
          anzahl(_einheiten, 'Wohneinheiten im Haus'),
          zahl(_vergleichswert, 'Vergleichswert pro m²', einheit: '€'),
        ]),
      ],
    );
  }
}

/// Dialog zum Anlegen und Bearbeiten einer Kostenposition
/// (Figma: „Dialog · Kostenposition bearbeiten“).
class KostenpositionDialog extends ConsumerStatefulWidget {
  const KostenpositionDialog({super.key, this.bisher});

  /// Die zu bearbeitende Position; `null` legt eine neue an.
  final NebenkostenpositionZeile? bisher;

  @override
  ConsumerState<KostenpositionDialog> createState() => _KostenpositionDialogState();
}

class _KostenpositionDialogState extends ConsumerState<KostenpositionDialog> {
  final _formular = GlobalKey<FormState>();
  late final _kostenart = TextEditingController(text: widget.bisher?.kostenart);
  late final _betrkv = TextEditingController(text: widget.bisher?.betrkv);
  late final _kosten = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.kostenHaus),
  );
  late final _vorjahr = TextEditingController(
    text: widget.bisher?.vorjahrAnteil == null ? '' : zahlText(widget.bisher!.vorjahrAnteil!),
  );
  late final _anteil35a = TextEditingController(
    text: zahlGenau((widget.bisher?.anteil35a ?? 1) * 100),
  );
  late bool _umlagefaehig = widget.bisher?.umlagefaehig ?? true;
  late Umlageschluessel _schluessel =
      Umlageschluessel.von(widget.bisher?.schluessel ?? '') ?? Umlageschluessel.wohnflaeche;
  late Paragraf35a _art35a = Paragraf35a.von(widget.bisher?.art35a ?? '');
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_kostenart, _betrkv, _kosten, _vorjahr, _anteil35a]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(nebenkostenRepositoryProvider).speicherePosition(
          NebenkostenpositionenCompanion(
            kostenart: Value(_kostenart.text.trim()),
            betrkv: Value(_betrkv.text.trim()),
            umlagefaehig: Value(_umlagefaehig),
            schluessel: Value(_schluessel.bezeichnung),
            kostenHaus: Value(zahlAusText(_kosten.text)!),
            vorjahrAnteil: Value(zahlAusText(_vorjahr.text)),
            art35a: Value(_art35a.bezeichnung),
            anteil35a: Value(
              _art35a == Paragraf35a.keine ? 0 : (zahlAusText(_anteil35a.text) ?? 100) / 100,
            ),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final p = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kostenposition löschen?'),
        content: Text('„${p.kostenart}“ über ${euro(p.kostenHaus)} wird gelöscht.'),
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
    await ref.read(nebenkostenRepositoryProvider).loeschePosition(p.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Kostenposition' : 'Kostenposition bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _kostenart,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Kostenart'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _betrkv,
            decoration: const InputDecoration(labelText: 'BetrKV', hintText: '§ 2 Nr. …'),
          ),
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _umlagefaehig,
            decoration: const InputDecoration(labelText: 'Umlagefähig'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (u) => _umlagefaehig = u ?? _umlagefaehig,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<Umlageschluessel>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _schluessel,
            decoration: const InputDecoration(labelText: 'Umlageschlüssel'),
            items: [
              for (final s in Umlageschluessel.values)
                DropdownMenuItem(
                  value: s,
                  child: Text(s.bezeichnung, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (s) => _schluessel = s ?? _schluessel,
          ),
          TextFormField(
            controller: _kosten,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Kosten Haus', suffixText: '€'),
            validator: _zahlPruefen,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _vorjahr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:
                const InputDecoration(labelText: 'Mein Anteil im Vorjahr', suffixText: '€'),
            validator: (t) => _zahlPruefen(t, pflicht: false),
          ),
          DropdownButtonFormField<Paragraf35a>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _art35a,
            decoration: const InputDecoration(labelText: '§ 35a'),
            items: [
              for (final a in Paragraf35a.values)
                DropdownMenuItem(value: a, child: Text(a.bezeichnung)),
            ],
            onChanged: (a) => setState(() => _art35a = a ?? _art35a),
          ),
        ]),
        // Der Anteil zählt nur, wenn die Position unter § 35a fällt.
        if (_art35a != Paragraf35a.keine)
          Formularzeile(felder: [
            TextFormField(
              controller: _anteil35a,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '§ 35a-Anteil', suffixText: '%'),
              validator: (t) => _zahlPruefen(t, max: 100),
            ),
            const SizedBox.shrink(),
          ]),
      ],
    );
  }
}
