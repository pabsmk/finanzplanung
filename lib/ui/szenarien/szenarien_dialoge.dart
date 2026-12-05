import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/szenarien/szenarien.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'szenarien_anbieter.dart';

/// Frühester und spätester Rentenbeginn, den das Feld annimmt.
const _alterVon = 50;
const _alterBis = 75;

/// Liest einen Betrag; auch ein typografisches Minus gilt als Vorzeichen.
double? _lesen(String? text) => zahlAusText((text ?? '').replaceAll('−', '-'));

/// Prüft einen Betrag; leer zählt als 0. Mit [vorzeichen] darf er negativ sein.
String? _betragPruefen(String? text, {bool vorzeichen = false}) {
  if ((text ?? '').trim().isEmpty) return null;
  final zahl = _lesen(text);
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return !vorzeichen && zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Prüft einen Prozentsatz von 0 bis 100.
String? _prozentPruefen(String? text) {
  final zahl = _lesen(text);
  return zahl == null || zahl < 0 || zahl > 100 ? 'Prozentsatz von 0 bis 100' : null;
}

String? _alterPruefen(String? text) {
  final zahl = int.tryParse((text ?? '').trim());
  return zahl == null || zahl < _alterVon || zahl > _alterBis
      ? 'Ganze Zahl von $_alterVon bis $_alterBis'
      : null;
}

Widget _feld(
  TextEditingController controller,
  String bezeichnung, {
  required FormFieldValidator<String> validator,
  String einheit = '€',
  String? hilfe,
  bool autofocus = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      // Die Bezeichnungen stehen immer über dem Feld (wie in Figma).
      decoration: InputDecoration(
        labelText: bezeichnung,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        suffixText: einheit,
        helperText: hilfe,
        helperMaxLines: 2,
      ),
      validator: validator,
    );

/// Ein Betrag als Feldinhalt; 0 bleibt leer.
TextEditingController _betrag(double wert) =>
    TextEditingController(text: wert == 0 ? '' : zahlText(wert));

/// Ein Anteil als Prozentzahl, z. B. `0.67` → `67`.
TextEditingController _prozent(double anteil) =>
    TextEditingController(text: zahlKurz(round(anteil * 100, 4)));

double _zahl(TextEditingController c) => _lesen(c.text) ?? 0;

double _anteil(TextEditingController c) => round(_zahl(c) / 100, 6);

/// Dialog für die Annahmen zu Arbeitslosengeld und Rentenabschlag
/// (Figma: „Dialog · Szenarien: Annahmen“).
class SzenarioAnnahmenDialog extends ConsumerStatefulWidget {
  const SzenarioAnnahmenDialog({super.key, required this.annahmen});

  /// Die bisherigen Annahmen; ohne gespeicherte Angaben die Vorgaben.
  final Szenarioannahmen annahmen;

  @override
  ConsumerState<SzenarioAnnahmenDialog> createState() => _SzenarioAnnahmenDialogState();
}

class _SzenarioAnnahmenDialogState extends ConsumerState<SzenarioAnnahmenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _algOhneKind = _prozent(widget.annahmen.algOhneKind);
  late final _algMitKind = _prozent(widget.annahmen.algMitKind);
  late final _abschlag = _prozent(widget.annahmen.abschlagJeMonat);
  late final _alter = TextEditingController(text: '${widget.annahmen.fruehesterRentenbeginn}');
  bool _speichert = false;

  @override
  void dispose() {
    _algOhneKind.dispose();
    _algMitKind.dispose();
    _abschlag.dispose();
    _alter.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(szenarienRepositoryProvider).speichereAngaben(
          SzenarioangabenCompanion(
            algOhneKind: Value(_anteil(_algOhneKind)),
            algMitKind: Value(_anteil(_algMitKind)),
            abschlagJeMonat: Value(_anteil(_abschlag)),
            fruehesterRentenbeginn: Value(int.parse(_alter.text.trim())),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Annahmen',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis('Sätze und Grenzen, mit denen die vorgegebenen Szenarien rechnen.'),
        Formularzeile(felder: [
          _feld(
            _algOhneKind,
            'Arbeitslosengeld I ohne Kind',
            einheit: '%',
            hilfe: 'Anteil am bisherigen Netto – vereinfacht',
            validator: _prozentPruefen,
            autofocus: true,
          ),
          _feld(
            _algMitKind,
            'Arbeitslosengeld I mit Kind',
            einheit: '%',
            validator: _prozentPruefen,
          ),
        ]),
        Formularzeile(felder: [
          _feld(
            _abschlag,
            'Rentenabschlag je Monat',
            einheit: '%',
            hilfe: 'je Monat vor der Regelaltersgrenze, höchstens '
                '${zahlKurz(hoechsterRentenabschlag * 100)} %',
            validator: _prozentPruefen,
          ),
          _feld(_alter, 'Frühester Rentenbeginn', einheit: 'Jahre', validator: _alterPruefen),
        ]),
      ],
    );
  }
}

/// Dialog für die Mehr- und Minderausgaben der vorgegebenen Szenarien
/// (Figma: „Dialog · Szenarien: Ausgaben“).
class SzenarioAusgabenDialog extends ConsumerStatefulWidget {
  const SzenarioAusgabenDialog({super.key, required this.eingaben, required this.namen});

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Szenarioeingaben eingaben;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  @override
  ConsumerState<SzenarioAusgabenDialog> createState() => _SzenarioAusgabenDialogState();
}

class _SzenarioAusgabenDialogState extends ConsumerState<SzenarioAusgabenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _jobverlust1 = _betrag(widget.eingaben.mehrausgabenJobverlust1);
  late final _jobverlust2 = _betrag(widget.eingaben.mehrausgabenJobverlust2);
  late final _rente = _betrag(widget.eingaben.mehrausgabenRente63);
  bool _speichert = false;

  @override
  void dispose() {
    _jobverlust1.dispose();
    _jobverlust2.dispose();
    _rente.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(szenarienRepositoryProvider).speichereAngaben(
          SzenarioangabenCompanion(
            mehrausgabenJobverlust1: Value(_zahl(_jobverlust1)),
            mehrausgabenJobverlust2: Value(_zahl(_jobverlust2)),
            mehrausgabenRente63: Value(_zahl(_rente)),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final (name1, name2) = widget.namen;
    final alter = widget.eingaben.annahmen.fruehesterRentenbeginn;
    String? pruefen(String? text) => _betragPruefen(text, vorzeichen: true);
    return Dialograhmen(
      titel: 'Mehr- und Minderausgaben',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Was sich im Szenario an den monatlichen Ausgaben ändert – weniger mit Minus, '
          'zum Beispiel -80 für entfallende Fahrtkosten.',
        ),
        Formularzeile(felder: [
          _feld(_jobverlust1, 'Jobverlust $name1', validator: pruefen, autofocus: true),
          _feld(_jobverlust2, 'Jobverlust $name2', validator: pruefen),
        ]),
        Formularzeile(felder: [
          _feld(
            _rente,
            'Rente mit $alter ($name1)',
            hilfe: 'Leer bedeutet: keine Änderung',
            validator: pruefen,
          ),
        ]),
      ],
    );
  }
}

/// Dialog für das frei wählbare Szenario
/// (Figma: „Dialog · Szenarien: Eigenes Szenario“).
class EigenesSzenarioDialog extends ConsumerStatefulWidget {
  const EigenesSzenarioDialog({super.key, required this.eingaben});

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Szenarioeingaben eingaben;

  @override
  ConsumerState<EigenesSzenarioDialog> createState() => _EigenesSzenarioDialogState();
}

class _EigenesSzenarioDialogState extends ConsumerState<EigenesSzenarioDialog> {
  final _formular = GlobalKey<FormState>();
  late final _wegfall = _betrag(widget.eingaben.eigenesWegfall);
  late final _ersatz = _betrag(widget.eingaben.eigenesErsatz);
  late final _mehrausgaben = _betrag(widget.eingaben.eigenesMehrausgaben);
  bool _speichert = false;

  @override
  void dispose() {
    _wegfall.dispose();
    _ersatz.dispose();
    _mehrausgaben.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(szenarienRepositoryProvider).speichereAngaben(
          SzenarioangabenCompanion(
            eigenesWegfall: Value(_zahl(_wegfall)),
            eigenesErsatz: Value(_zahl(_ersatz)),
            eigenesMehrausgaben: Value(_zahl(_mehrausgaben)),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Eigenes Szenario',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Frei wählbar, zum Beispiel Elternzeit, Teilzeit oder eine Mieterhöhung – '
          'alle Beträge pro Monat.',
        ),
        Formularzeile(felder: [
          _feld(_wegfall, 'Wegfallendes Einkommen', validator: _betragPruefen, autofocus: true),
          _feld(_ersatz, 'Ersatzeinkommen', validator: _betragPruefen),
        ]),
        Formularzeile(felder: [
          _feld(
            _mehrausgaben,
            'Mehr- / Minderausgaben',
            hilfe: 'Mehrausgaben positiv, Minderausgaben mit Minus',
            validator: (text) => _betragPruefen(text, vorzeichen: true),
          ),
        ]),
      ],
    );
  }
}
