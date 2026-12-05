import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../design/tokens.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/kennzahlen.dart';
import 'jahresabschluss_anbieter.dart';

/// Frühestes und spätestes Jahr der Mehrjahresübersicht.
const _minJahr = 1990;
const _maxJahr = 2100;

/// Prüft einen Betrag; [pflicht]: darf nicht leer sein, [negativ]: darf unter
/// null liegen (Nachzahlung, überzogenes Konto).
String? _betragPruefen(String? text, {bool pflicht = true, bool negativ = false}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return !negativ && zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

Widget _betragsfeld(
  TextEditingController controller,
  String bezeichnung, {
  bool pflicht = true,
  bool negativ = false,
  String? hilfe,
}) =>
    TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(labelText: bezeichnung, suffixText: '€', helperText: hilfe),
      validator: (t) => _betragPruefen(t, pflicht: pflicht, negativ: negativ),
    );

TextEditingController _betrag(double? wert) =>
    TextEditingController(text: wert == null ? '' : zahlText(wert));

/// Dialog zum Jahreswechsel (Figma: „Dialog · Jahr abschließen“): zeigt die
/// Werte, die ins Archiv gehen, und fragt Steuer-Ergebnis, Notiz und den
/// Anfangssaldo des neuen Jahres ab. Schließt mit dem [Abschlussergebnis].
class JahrAbschliessenDialog extends ConsumerStatefulWidget {
  const JahrAbschliessenDialog({super.key, required this.abschluss});

  final Jahresabschluss abschluss;

  @override
  ConsumerState<JahrAbschliessenDialog> createState() => _JahrAbschliessenDialogState();
}

class _JahrAbschliessenDialogState extends ConsumerState<JahrAbschliessenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _steuer = _betrag(widget.abschluss.steuerErgebnis);
  late final _anfangssaldo = _betrag(widget.abschluss.zeile(PlanIstArt.kontostand).plan);
  final _notiz = TextEditingController();
  bool _speichert = false;
  String? _fehler;

  @override
  void dispose() {
    for (final c in [_steuer, _anfangssaldo, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _abschliessen() async {
    if (!_formular.currentState!.validate()) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    final j = widget.abschluss.jahreswerte;
    try {
      final ergebnis = await ref.read(jahresabschlussRepositoryProvider).jahrAbschliessen(
            werte: JahreCompanion.insert(
              jahr: Value(j.jahr),
              einnahmen: j.einnahmen,
              ausgaben: j.ausgaben,
              gesamtvermoegen: j.gesamtvermoegen,
              schulden: j.schulden,
              steuerErgebnis: Value(zahlAusText(_steuer.text)),
              nebenkostenErgebnis: Value(j.nebenkostenErgebnis),
              zinskosten: Value(j.zinskosten),
              notiz: Value(_notiz.text.trim()),
            ),
            anfangssaldo: zahlAusText(_anfangssaldo.text)!,
          );
      if (mounted) Navigator.of(context).pop(ergebnis);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die Archivkopie konnte nicht angelegt werden – es wurde nichts geändert. '
            '($fehler)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.abschluss;
    final j = a.jahreswerte;
    final text = Theme.of(context).textTheme;
    final quelle = a.istVollstaendig ? 'Ist' : 'Plan';
    final laeuftNoch = ref.watch(stichtagProvider).year <= a.jahr;

    return Dialograhmen(
      titel: 'Jahr ${a.jahr} abschließen',
      formular: _formular,
      speichernText: 'Jahr abschließen',
      onSpeichern: _speichert ? null : _abschliessen,
      kinder: [
        Dialoghinweis(
          'Die Jahreswerte gehen in die Mehrjahresübersicht, eine Archivkopie der Datenbank '
          'wird abgelegt und das Planjahr wechselt auf ${a.jahr + 1}. Es werden keine Daten '
          'gelöscht.',
        ),
        for (final (bezeichnung, wert) in [
          ('Einnahmen ($quelle)', euro(j.einnahmen)),
          ('Ausgaben ($quelle)', euro(j.ausgaben)),
          ('Gesamtvermögen', euro(j.gesamtvermoegen)),
          ('Schulden', euro(j.schulden)),
          ('Zinskosten Kredite', euro(j.zinskosten)),
          (
            'Nebenkosten: Guthaben (+) / Nachzahlung (–)',
            j.nebenkostenErgebnis == null ? '–' : euroMitVorzeichen(j.nebenkostenErgebnis!),
          ),
        ])
          Kennzahlzeile(bezeichnung: bezeichnung, wert: wert),
        const SizedBox(height: Mass.abstand20),
        Formularzeile(felder: [
          _betragsfeld(
            _steuer,
            'Steuer: Erstattung (+)',
            pflicht: false,
            negativ: true,
            hilfe: 'Nachzahlung mit Minus',
          ),
          _betragsfeld(_anfangssaldo, 'Anfangssaldo Girokonto ${a.jahr + 1}', negativ: true),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            _fehler ??
                [
                  if (laeuftNoch) 'Das Jahr ${a.jahr} ist noch nicht zu Ende.',
                  a.istVollstaendig
                      ? 'Alle zwölf Monate haben Ist-Daten – ins Archiv geht das Ist.'
                      : 'Erst ${a.istMonate} von $istMonateVollstaendig Monaten haben Ist-Daten – '
                          'ins Archiv geht deshalb der Plan.',
                ].join(' '),
            style: text.bodySmall?.copyWith(
              color: _fehler == null ? AppFarben.textSekundaer : AppFarben.statusKritisch,
            ),
          ),
        ),
      ],
    );
  }
}

/// Dialog für ein archiviertes Jahr der Mehrjahresübersicht (Figma: „Dialog ·
/// Jahr bearbeiten“) – zum Nachtragen früherer Jahre und zum Korrigieren.
class JahrDialog extends ConsumerStatefulWidget {
  const JahrDialog({super.key, this.bisher});

  /// Die gespeicherte Zeile; `null` beim Nachtragen.
  final JahrZeile? bisher;

  @override
  ConsumerState<JahrDialog> createState() => _JahrDialogState();
}

class _JahrDialogState extends ConsumerState<JahrDialog> {
  final _formular = GlobalKey<FormState>();
  late final _jahr = TextEditingController(text: '${widget.bisher?.jahr ?? ''}');
  late final _einnahmen = _betrag(widget.bisher?.einnahmen);
  late final _ausgaben = _betrag(widget.bisher?.ausgaben);
  late final _vermoegen = _betrag(widget.bisher?.gesamtvermoegen);
  late final _schulden = _betrag(widget.bisher?.schulden);
  late final _steuer = _betrag(widget.bisher?.steuerErgebnis);
  late final _nebenkosten = _betrag(widget.bisher?.nebenkostenErgebnis);
  late final _zinsen = _betrag(widget.bisher?.zinskosten);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz ?? '');
  bool _speichert = false;

  /// Das Jahr, das beim letzten Speichern schon vergeben war.
  int? _vergeben;

  @override
  void dispose() {
    for (final c in [
      _jahr, _einnahmen, _ausgaben, _vermoegen, _schulden, _steuer, _nebenkosten, _zinsen, _notiz,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _jahrPruefen(String? text) {
    final jahr = int.tryParse((text ?? '').trim());
    if (jahr == null || jahr < _minJahr || jahr > _maxJahr) {
      return 'Jahr von $_minJahr bis $_maxJahr';
    }
    return jahr == _vergeben ? 'Für $jahr gibt es schon eine Zeile' : null;
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final jahr = int.parse(_jahr.text.trim());
    try {
      await ref.read(jahresabschlussRepositoryProvider).speichereJahr(
            JahreCompanion.insert(
              jahr: Value(jahr),
              einnahmen: zahlAusText(_einnahmen.text)!,
              ausgaben: zahlAusText(_ausgaben.text)!,
              gesamtvermoegen: zahlAusText(_vermoegen.text)!,
              schulden: zahlAusText(_schulden.text)!,
              steuerErgebnis: Value(zahlAusText(_steuer.text)),
              nebenkostenErgebnis: Value(zahlAusText(_nebenkosten.text)),
              zinskosten: Value(zahlAusText(_zinsen.text) ?? 0),
              notiz: Value(_notiz.text.trim()),
            ),
            bisherigesJahr: widget.bisher?.jahr,
          );
      if (mounted) Navigator.of(context).pop();
    } on JahrVergeben {
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _vergeben = jahr;
      });
      _formular.currentState!.validate();
    }
  }

  Future<void> _loeschen() async {
    final jahr = widget.bisher!.jahr;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Jahr $jahr löschen?'),
        content: const Text('Die Jahreswerte verschwinden aus der Mehrjahresübersicht.'),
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
    await ref.read(jahresabschlussRepositoryProvider).loescheJahr(jahr);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    return Dialograhmen(
      titel: neu ? 'Jahr nachtragen' : 'Jahr bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _jahr,
            autofocus: neu,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Jahr'),
            validator: _jahrPruefen,
          ),
          _betragsfeld(_zinsen, 'Zinskosten Kredite', pflicht: false),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_einnahmen, 'Einnahmen'),
          _betragsfeld(_ausgaben, 'Ausgaben'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_vermoegen, 'Gesamtvermögen'),
          _betragsfeld(_schulden, 'Schulden'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _steuer,
            'Steuer: Erstattung (+)',
            pflicht: false,
            negativ: true,
            hilfe: 'Nachzahlung mit Minus',
          ),
          _betragsfeld(
            _nebenkosten,
            'Nebenkosten: Guthaben (+)',
            pflicht: false,
            negativ: true,
            hilfe: 'Nachzahlung mit Minus',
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
