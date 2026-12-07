import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/seed/wohngeldtabellen.dart' show mietenstufen;
import '../../domain/zuschuesse/wohngeld.dart';
import '../../domain/zuschuesse/zuschuesse.dart';
import '../design/tokens.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'zuschuesse_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Größter Haushalt, den ein Feld annimmt.
const _maxPersonen = 20;

/// Prüft einen Betrag, der nicht negativ sein darf; leer zählt als 0.
String? _betragPruefen(String? text) {
  if ((text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  return zahl < 0 ? 'Der Wert darf nicht negativ sein' : null;
}

/// Prüft eine ganze Zahl von [mindestens] bis [_maxPersonen]; leer zählt als 0.
String? _anzahlPruefen(String? text, {int mindestens = 0}) {
  final t = (text ?? '').trim();
  final zahl = t.isEmpty ? 0 : int.tryParse(t);
  return zahl == null || zahl < mindestens || zahl > _maxPersonen
      ? 'Ganze Zahl von $mindestens bis $_maxPersonen'
      : null;
}

Widget _betragsfeld(
  TextEditingController controller,
  String bezeichnung, {
  String? hilfe,
  String einheit = '€',
  bool autofocus = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      // Die Bezeichnungen sind lang: Sie stehen immer über dem Feld (wie in Figma).
      decoration: InputDecoration(
        labelText: bezeichnung,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        suffixText: einheit,
        helperText: hilfe,
      ),
      validator: _betragPruefen,
    );

/// Ein Betragsfeld mit Umschalter „pro Monat“ / „pro Jahr“; leer zählt als 0.
Widget _umschaltfeld(BetragController controller, String bezeichnung, {String? hilfe}) =>
    Betragsfeld(
      controller: controller,
      bezeichnung: bezeichnung,
      hilfe: hilfe,
      leerErlaubt: true,
      // Die Bezeichnungen sind lang: Sie stehen immer über dem Feld (wie in Figma).
      bezeichnungOben: true,
    );

Widget _anzahlfeld(
  TextEditingController controller,
  String bezeichnung, {
  int mindestens = 0,
  String? hilfe,
  bool autofocus = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: bezeichnung,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        helperText: hilfe,
      ),
      validator: (t) => _anzahlPruefen(t, mindestens: mindestens),
    );

Widget _auswahl<T>(
  String bezeichnung,
  T wert,
  List<(T, String)> werte,
  ValueChanged<T> onChanged, {
  String? hilfe,
}) =>
    DropdownButtonFormField<T>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: wert,
      decoration: InputDecoration(labelText: bezeichnung, helperText: hilfe),
      items: [
        for (final (w, text) in werte) DropdownMenuItem(value: w, child: Text(text)),
      ],
      onChanged: (w) => onChanged(w ?? wert),
    );

/// Ein Betrag als Feldinhalt; 0 und `null` bleiben leer.
TextEditingController _betrag(double? wert) =>
    TextEditingController(text: wert == null || wert == 0 ? '' : zahlText(wert));

double _zahl(TextEditingController c) => zahlAusText(c.text) ?? 0;

/// Ein Betrag mit Umschalter als Feldinhalt; 0 und `null` bleiben leer.
BetragController _umschaltbar(double? wert, Betragseinheit gespeichert) =>
    BetragController(wert: wert, gespeichert: gespeichert, leerBeiNull: true);

int _anzahl(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

/// Dialog für den Haushalt und die Abzüge vom Einkommen
/// (Figma: „Dialog · Zuschüsse: Haushalt“).
class ZuschussHaushaltDialog extends ConsumerStatefulWidget {
  const ZuschussHaushaltDialog({super.key, required this.eingaben, required this.namen});

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Zuschusseingaben eingaben;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  @override
  ConsumerState<ZuschussHaushaltDialog> createState() => _ZuschussHaushaltDialogState();
}

class _ZuschussHaushaltDialogState extends ConsumerState<ZuschussHaushaltDialog> {
  final _formular = GlobalKey<FormState>();
  late final _erwachsene = TextEditingController(text: '${widget.eingaben.erwachsene}');
  late final _schwerbehinderte = TextEditingController(
    text: widget.eingaben.schwerbehinderte == 0 ? '' : '${widget.eingaben.schwerbehinderte}',
  );
  late final _unterhalt = _betrag(widget.eingaben.unterhalt);
  late final _grundrente = _betrag(widget.eingaben.freibetragGrundrente);
  late final _sonstige1 = _umschaltbar(widget.eingaben.sonstigeEinkuenfte1, Betragseinheit.jahr);
  late final _sonstige2 = _umschaltbar(widget.eingaben.sonstigeEinkuenfte2, Betragseinheit.jahr);
  late bool _alleinerziehend = widget.eingaben.alleinerziehend;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [
      _erwachsene,
      _schwerbehinderte,
      _unterhalt,
      _grundrente,
      _sonstige1,
      _sonstige2,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(zuschuesseRepositoryProvider).speichereAngaben(
          ZuschussangabenCompanion(
            erwachsene: Value(_anzahl(_erwachsene)),
            alleinerziehend: Value(_alleinerziehend),
            schwerbehinderte: Value(_anzahl(_schwerbehinderte)),
            unterhalt: Value(_zahl(_unterhalt)),
            freibetragGrundrente: Value(_zahl(_grundrente)),
            sonstigeEinkuenfte1: Value(Betragsfeld.wert(_sonstige1) ?? 0),
            sonstigeEinkuenfte2: Value(Betragsfeld.wert(_sonstige2) ?? 0),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Haushalt',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Wer im Haushalt lebt und was beim Wohngeld vom Einkommen abgeht. Die Zahl der '
          'Kinder kommt aus der Steuer.',
        ),
        Formularzeile(felder: [
          _anzahlfeld(_erwachsene, 'Erwachsene im Haushalt', mindestens: 1, autofocus: true),
          _auswahl(
            'Alleinerziehend',
            _alleinerziehend,
            const [(true, 'Ja'), (false, 'Nein')],
            (w) => _alleinerziehend = w,
          ),
        ]),
        Formularzeile(felder: [
          _anzahlfeld(
            _schwerbehinderte,
            'Schwerbehinderte Haushaltsmitglieder',
            hilfe: 'GdB 100 oder pflegebedürftig',
          ),
          _betragsfeld(
            _unterhalt,
            'Gezahlter Unterhalt im Jahr',
            hilfe: 'an Personen außerhalb des Haushalts',
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _grundrente,
            'Freibetrag Grundrentenzeiten im Jahr',
            hilfe: '§ 17a WoGG, ab 33 Jahren',
          ),
          const SizedBox(),
        ]),
        Formularzeile(felder: [
          _umschaltfeld(
            _sonstige1,
            'Sonstige Einkünfte ${widget.namen.$1} im Jahr',
            hilfe: 'z. B. erhaltener Unterhalt, Elterngeld',
          ),
          _umschaltfeld(
            _sonstige2,
            'Sonstige Einkünfte ${widget.namen.$2} im Jahr',
            hilfe: 'soweit nicht Lohn oder Rente',
          ),
        ]),
      ],
    );
  }
}

/// Dialog für Wohnort, Miete und Eigenheim
/// (Figma: „Dialog · Zuschüsse: Wohnung“).
class ZuschussWohnungDialog extends ConsumerStatefulWidget {
  const ZuschussWohnungDialog({super.key, required this.eingaben});

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Zuschusseingaben eingaben;

  @override
  ConsumerState<ZuschussWohnungDialog> createState() => _ZuschussWohnungDialogState();
}

class _ZuschussWohnungDialogState extends ConsumerState<ZuschussWohnungDialog> {
  final _formular = GlobalKey<FormState>();
  late String _mietenstufe =
      mietenstufen.contains(widget.eingaben.mietenstufe) ? widget.eingaben.mietenstufe : 'I';
  late String _wohnform =
      wohnformen.contains(widget.eingaben.wohnform) ? widget.eingaben.wohnform : wohnformMiete;
  late final _miete = _umschaltbar(widget.eingaben.bruttokaltmiete, Betragseinheit.monat);
  late final _heizkosten = _umschaltbar(widget.eingaben.heizkosten, Betragseinheit.monat);
  late final _wohnflaeche = _betrag(widget.eingaben.wohnflaeche);
  late final _grundsteuer = _umschaltbar(widget.eingaben.grundsteuer, Betragseinheit.jahr);
  late final _zinsen = _umschaltbar(widget.eingaben.zinsen, Betragseinheit.monat);
  late final _tilgung = _umschaltbar(widget.eingaben.tilgung, Betragseinheit.monat);
  late final _verwaltung = _betrag(widget.eingaben.verwaltungskosten);
  late final _nebenkosten = _betrag(widget.eingaben.kalteNebenkosten);
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [
      _miete,
      _heizkosten,
      _wohnflaeche,
      _grundsteuer,
      _zinsen,
      _tilgung,
      _verwaltung,
      _nebenkosten,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(zuschuesseRepositoryProvider).speichereAngaben(
          ZuschussangabenCompanion(
            mietenstufe: Value(_mietenstufe),
            wohnform: Value(_wohnform),
            bruttokaltmiete: Value(Betragsfeld.wert(_miete) ?? 0),
            heizkosten: Value(Betragsfeld.wert(_heizkosten) ?? 0),
            wohnflaeche: Value(_zahl(_wohnflaeche)),
            grundsteuer: Value(Betragsfeld.wert(_grundsteuer) ?? 0),
            zinsen: Value(Betragsfeld.wert(_zinsen) ?? 0),
            tilgung: Value(Betragsfeld.wert(_tilgung) ?? 0),
            verwaltungskosten: Value(_zahl(_verwaltung)),
            kalteNebenkosten: Value(_zahl(_nebenkosten)),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Wohnung',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Wohnkosten für Wohngeld und Lastenzuschuss. Läuft ein Kredit für das Eigenheim, '
          'kommen Zinsen und Tilgung von dort.',
        ),
        Formularzeile(felder: [
          _auswahl(
            'Mietenstufe des Wohnorts',
            _mietenstufe,
            [for (final stufe in mietenstufen) (stufe, stufe)],
            (w) => _mietenstufe = w,
            hilfe: 'I bis VII, je Gemeinde',
          ),
          _auswahl(
            'Wohnsituation',
            _wohnform,
            [for (final form in wohnformen) (form, form)],
            (w) => _wohnform = w,
            hilfe: 'Eigenheim: Lastenzuschuss',
          ),
        ]),
        Formularzeile(felder: [
          _umschaltfeld(
            _miete,
            'Bruttokaltmiete im Monat',
            hilfe: 'ohne Heizung und Warmwasser',
          ),
          _umschaltfeld(
            _heizkosten,
            'Heiz- und Warmwasserkosten im Monat',
            hilfe: 'nur für die Bedarfsprüfungen',
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand16),
          child: Text(
            'Eigenheim',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppFarben.textPrimaer),
          ),
        ),
        Formularzeile(felder: [
          _betragsfeld(
            _wohnflaeche,
            'Wohnfläche',
            einheit: 'm²',
            hilfe: 'des selbst genutzten Eigenheims',
          ),
          _umschaltfeld(_grundsteuer, 'Grundsteuer im Jahr', hilfe: 'laut Grundsteuerbescheid'),
        ]),
        Formularzeile(felder: [
          _umschaltfeld(
            _zinsen,
            'Zinsen Baufinanzierung im Monat',
            hilfe: 'gilt ohne laufenden Kredit',
          ),
          _umschaltfeld(
            _tilgung,
            'Tilgung Baufinanzierung im Monat',
            hilfe: 'gilt ohne laufenden Kredit',
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_verwaltung, 'Verwaltungskosten im Monat', hilfe: 'z. B. WEG-Verwalter'),
          _betragsfeld(
            _nebenkosten,
            'Kalte Nebenkosten im Monat',
            hilfe: 'Wasser, Müll, Versicherung',
          ),
        ]),
      ],
    );
  }
}

/// Dialog für das Wohngeld-Szenario (Figma: „Dialog · Zuschüsse: Szenario“).
class WohngeldSzenarioDialog extends ConsumerStatefulWidget {
  const WohngeldSzenarioDialog({
    super.key,
    required this.eingaben,
    required this.einkommenAusRenten,
  });

  /// Die bisherigen Eingaben; ohne gespeicherte Angaben die Vorgaben.
  final Zuschusseingaben eingaben;

  /// Monatliches Gesamteinkommen, das ohne eigene Angabe aus den Renten gilt.
  final double einkommenAusRenten;

  @override
  ConsumerState<WohngeldSzenarioDialog> createState() => _WohngeldSzenarioDialogState();
}

class _WohngeldSzenarioDialogState extends ConsumerState<WohngeldSzenarioDialog> {
  final _formular = GlobalKey<FormState>();
  late final _mitglieder = TextEditingController(text: '${widget.eingaben.szenarioMitglieder}');
  late final _einkommen = TextEditingController(
    text: widget.eingaben.szenarioEinkommen == null
        ? ''
        : zahlText(widget.eingaben.szenarioEinkommen!),
  );
  late String _wohnform = wohnformen.contains(widget.eingaben.szenarioWohnform)
      ? widget.eingaben.szenarioWohnform
      : wohnformMiete;
  bool _speichert = false;

  @override
  void dispose() {
    _mitglieder.dispose();
    _einkommen.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(zuschuesseRepositoryProvider).speichereAngaben(
          ZuschussangabenCompanion(
            szenarioMitglieder: Value(_anzahl(_mitglieder)),
            szenarioWohnform: Value(_wohnform),
            // Leer heißt: aus den Renten rechnen.
            szenarioEinkommen: Value(zahlAusText(_einkommen.text)),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Wohngeld-Szenario',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Eigene Annahmen, zum Beispiel für den Ruhestand: Kind ausgezogen, beide in Rente.',
        ),
        Formularzeile(felder: [
          _anzahlfeld(_mitglieder, 'Haushaltsmitglieder', mindestens: 1, autofocus: true),
          _auswahl(
            'Wohnsituation',
            _wohnform,
            [for (final form in wohnformen) (form, form)],
            (w) => _wohnform = w,
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _einkommen,
            'Monatliches Gesamteinkommen',
            hilfe: 'leer: aus den Renten gerechnet (${euro(widget.einkommenAusRenten)})',
          ),
        ]),
      ],
    );
  }
}
