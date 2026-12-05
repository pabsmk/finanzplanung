import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/rente/rentenverlauf.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import 'steuer_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Höchste Zahl an Tagen und Kindern, die ein Feld annimmt.
const _maxTage = 366;
const _maxKinder = 20;

/// Prüft eine Zahl, die nicht negativ sein darf; leer ist erlaubt, außer bei
/// [pflicht].
String? _zahlPruefen(String? text, {bool pflicht = false, double? hoechstens}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  if (zahl < 0) return 'Der Wert darf nicht negativ sein';
  return hoechstens != null && zahl > hoechstens ? 'Höchstens ${zahlKurz(hoechstens)}' : null;
}

/// Prüft eine ganze Zahl von 0 bis [hoechstens]; leer zählt als 0.
String? _ganzzahlPruefen(String? text, int hoechstens) {
  final t = (text ?? '').trim();
  if (t.isEmpty) return null;
  final zahl = int.tryParse(t);
  return zahl == null || zahl < 0 || zahl > hoechstens ? 'Ganze Zahl von 0 bis $hoechstens' : null;
}

Widget _betragsfeld(
  TextEditingController controller,
  String bezeichnung, {
  String? hilfe,
  String einheit = '€',
  double? hoechstens,
  bool autofocus = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: bezeichnung, suffixText: einheit, helperText: hilfe),
      validator: (t) => _zahlPruefen(t, hoechstens: hoechstens),
    );

Widget _ganzzahlfeld(
  TextEditingController controller,
  String bezeichnung, {
  required int hoechstens,
  String? hilfe,
}) =>
    TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: bezeichnung, helperText: hilfe),
      validator: (t) => _ganzzahlPruefen(t, hoechstens),
    );

Widget _jaNein(
  String bezeichnung,
  bool wert,
  ValueChanged<bool> onChanged, {
  String? hilfe,
}) =>
    DropdownButtonFormField<bool>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: wert,
      decoration: InputDecoration(labelText: bezeichnung, helperText: hilfe),
      items: const [
        DropdownMenuItem(value: true, child: Text('Ja')),
        DropdownMenuItem(value: false, child: Text('Nein')),
      ],
      onChanged: (w) => onChanged(w ?? wert),
    );

/// Ein Betrag als Feldinhalt; 0 und `null` bleiben leer.
TextEditingController _betrag(double? wert) =>
    TextEditingController(text: wert == null || wert == 0 ? '' : zahlText(wert));

TextEditingController _ganzzahl(int? wert) =>
    TextEditingController(text: wert == null || wert == 0 ? '' : '$wert');

double _zahl(TextEditingController c) => zahlAusText(c.text) ?? 0;

/// Dialog zum Erfassen und Bearbeiten eines Steuerbelegs
/// (Figma: „Dialog · Beleg bearbeiten“). Schließt mit dem Jahr, für das der
/// gespeicherte Beleg zählt.
class BelegDialog extends ConsumerStatefulWidget {
  const BelegDialog({super.key, this.bisher, required this.vorgabeDatum, required this.namen});

  /// Der gespeicherte Beleg; `null` legt einen neuen an.
  final Steuerbeleg? bisher;

  /// Datum, mit dem ein neuer Beleg vorbelegt ist.
  final DateTime vorgabeDatum;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  @override
  ConsumerState<BelegDialog> createState() => _BelegDialogState();
}

class _BelegDialogState extends ConsumerState<BelegDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = TextEditingController(
    text: datumText(widget.bisher?.datum ?? widget.vorgabeDatum),
  );
  late final _beschreibung = TextEditingController(text: widget.bisher?.beschreibung);
  late final _betragFeld = _betrag(widget.bisher?.betrag);
  late final _erstattung = _betrag(widget.bisher?.erstattung);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late Belegperson _person = widget.bisher?.person ?? Belegperson.gemeinsam;
  late String? _kategorie = widget.bisher?.kategorie;
  late bool _belegVorhanden = widget.bisher?.belegVorhanden ?? true;
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_datum, _beschreibung, _betragFeld, _erstattung, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final datum = datumAusText(_datum.text)!;
    await ref.read(steuerRepositoryProvider).speichereBeleg(
          SteuerbelegeCompanion(
            datum: Value(datum),
            beschreibung: Value(_beschreibung.text.trim()),
            steuerkategorie: Value(_kategorie!),
            person: Value(_person.bezeichnung),
            betrag: Value(zahlAusText(_betragFeld.text)!),
            erstattung: Value(_zahl(_erstattung)),
            belegVorhanden: Value(_belegVorhanden),
            notiz: Value(_notiz.text.trim()),
          ),
          id: widget.bisher?.id,
        );
    if (mounted) Navigator.of(context).pop(datum.year);
  }

  Future<void> _loeschen() async {
    final beleg = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Beleg löschen?'),
        content: Text(
          '„${beleg.beschreibung}“ vom ${datumText(beleg.datum)} über ${euro(beleg.betrag)} '
          'wird gelöscht.',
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
    await ref.read(steuerRepositoryProvider).loescheBeleg(beleg.id!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    final kategorie = _kategorie == null ? null : steuerkategorie(_kategorie!);
    final personen = {
      Belegperson.person1: widget.namen.$1,
      Belegperson.person2: widget.namen.$2,
      Belegperson.gemeinsam: Belegperson.gemeinsam.bezeichnung,
    };

    return Dialograhmen(
      titel: neu ? 'Beleg erfassen' : 'Beleg bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: widget.vorgabeDatum,
            pflicht: true,
          ),
          DropdownButtonFormField<Belegperson>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _person,
            decoration: const InputDecoration(labelText: 'Person'),
            items: [
              for (final MapEntry(key: person, value: name) in personen.entries)
                DropdownMenuItem(
                  value: person,
                  child: Text(name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (p) => _person = p ?? _person,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _beschreibung,
            autofocus: neu,
            decoration: const InputDecoration(labelText: 'Beschreibung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _kategorie,
            decoration: InputDecoration(
              labelText: 'Steuerkategorie',
              helperText: _kategorie == null
                  ? 'bestimmt Anlage und Bereich der Schätzung'
                  : kategorie == null
                      ? 'unbekannte Kategorie – bitte neu wählen'
                      : '${kategorie.anlage} · Bereich ${bereichText(kategorie.bereich)}',
            ),
            items: [
              // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
              for (final k in {for (final k in steuerkategorienliste) k.name, ?_kategorie})
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) => setState(() => _kategorie = k),
            validator: (k) => k == null ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _betragFeld,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Betrag', suffixText: '€'),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 42,90';
              return betrag <= 0 ? 'Betrag muss größer als 0 sein' : null;
            },
          ),
          _betragsfeld(_erstattung, 'Erstattung', hilfe: 'von Kasse oder Versicherung'),
        ]),
        Formularzeile(felder: [
          _jaNein('Beleg vorhanden', _belegVorhanden, (w) => _belegVorhanden = w),
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
      ],
    );
  }
}

/// Dialog für die Werte der Lohnsteuerbescheinigung und die Wege zur Arbeit
/// einer Person (Figma: „Dialog · Arbeitslohn bearbeiten“).
class LohnDialog extends ConsumerStatefulWidget {
  const LohnDialog({
    super.key,
    required this.steuerjahr,
    required this.person,
    required this.name,
    this.bisher,
  });

  final int steuerjahr;

  /// Rolle der Person: `Person 1` oder `Person 2`.
  final String person;

  /// Anzeigename der Person.
  final String name;

  /// Die gespeicherten Angaben; `null`, solange nichts erfasst ist.
  final SteuerangabenZeile? bisher;

  @override
  ConsumerState<LohnDialog> createState() => _LohnDialogState();
}

class _LohnDialogState extends ConsumerState<LohnDialog> {
  final _formular = GlobalKey<FormState>();
  late final _brutto = _betrag(widget.bisher?.bruttolohn);
  late final _lohnsteuer = _betrag(widget.bisher?.lohnsteuer);
  late final _soli = _betrag(widget.bisher?.solidaritaetszuschlag);
  late final _kirchensteuer = _betrag(widget.bisher?.kirchensteuer);
  late final _rvArbeitnehmer = _betrag(widget.bisher?.rvArbeitnehmer);
  late final _rvArbeitgeber = _betrag(widget.bisher?.rvArbeitgeber);
  late final _kranken = _betrag(widget.bisher?.krankenversicherung);
  late final _pflege = _betrag(widget.bisher?.pflegeversicherung);
  late final _arbeitslosen = _betrag(widget.bisher?.arbeitslosenversicherung);
  late final _entfernung = TextEditingController(
    text: (widget.bisher?.entfernungKm ?? 0) == 0 ? '' : zahlKurz(widget.bisher!.entfernungKm),
  );
  late final _arbeitstage = _ganzzahl(widget.bisher?.arbeitstage);
  late final _homeoffice = _ganzzahl(widget.bisher?.homeofficeTage);
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [
      _brutto, _lohnsteuer, _soli, _kirchensteuer, _rvArbeitnehmer, _rvArbeitgeber, _kranken,
      _pflege, _arbeitslosen, _entfernung, _arbeitstage, _homeoffice,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(steuerRepositoryProvider).speichereAngaben(SteuerangabenCompanion(
          steuerjahr: Value(widget.steuerjahr),
          person: Value(widget.person),
          bruttolohn: Value(_zahl(_brutto)),
          lohnsteuer: Value(_zahl(_lohnsteuer)),
          solidaritaetszuschlag: Value(_zahl(_soli)),
          kirchensteuer: Value(_zahl(_kirchensteuer)),
          rvArbeitnehmer: Value(_zahl(_rvArbeitnehmer)),
          rvArbeitgeber: Value(_zahl(_rvArbeitgeber)),
          krankenversicherung: Value(_zahl(_kranken)),
          pflegeversicherung: Value(_zahl(_pflege)),
          arbeitslosenversicherung: Value(_zahl(_arbeitslosen)),
          entfernungKm: Value(_zahl(_entfernung)),
          arbeitstage: Value(int.tryParse(_arbeitstage.text.trim()) ?? 0),
          homeofficeTage: Value(int.tryParse(_homeoffice.text.trim()) ?? 0),
        ));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Arbeitslohn ${widget.name} ${widget.steuerjahr}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        const Dialoghinweis(
          'Werte der Lohnsteuerbescheinigung – die Zeilennummern stehen auf dem Ausdruck. '
          'Leere Felder zählen als 0.',
        ),
        Formularzeile(felder: [
          _betragsfeld(_brutto, 'Bruttoarbeitslohn (Zeile 3)', autofocus: true),
          _betragsfeld(_lohnsteuer, 'Lohnsteuer (Zeile 4)'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_soli, 'Solidaritätszuschlag (Zeile 5)'),
          _betragsfeld(_kirchensteuer, 'Kirchensteuer (Zeile 6/7)'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_rvArbeitnehmer, 'Rentenversicherung AN (Zeile 23)'),
          _betragsfeld(_rvArbeitgeber, 'Rentenversicherung AG (Zeile 22)'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_kranken, 'Krankenversicherung AN (Zeile 25)'),
          _betragsfeld(_pflege, 'Pflegeversicherung AN (Zeile 26)'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_arbeitslosen, 'Arbeitslosenversicherung AN (Zeile 27)'),
          _betragsfeld(
            _entfernung,
            'Entfernung zur Arbeit',
            einheit: 'km',
            hilfe: 'einfache Strecke',
          ),
        ]),
        Formularzeile(felder: [
          _ganzzahlfeld(_arbeitstage, 'Arbeitstage vor Ort', hoechstens: _maxTage),
          _ganzzahlfeld(
            _homeoffice,
            'Homeoffice-Tage',
            hoechstens: _maxTage,
            hilfe: 'nicht an denselben Tagen wie Fahrten',
          ),
        ]),
      ],
    );
  }
}

/// Dialog für die Renten einer Person (Figma: „Dialog · Renten bearbeiten“).
/// Die Angaben gelten für alle Steuerjahre und für das Modul Rente.
class RentenDialog extends ConsumerStatefulWidget {
  const RentenDialog({
    super.key,
    required this.person,
    required this.name,
    required this.regelaltersrente,
    required this.kalenderStart,
    this.bisher,
    this.hinweis = 'Monatsrenten laut Bescheid. Die Angaben gelten für alle Steuerjahre; '
        'gezählt werden die Monate ab dem Rentenbeginn.',
  });

  /// Rolle der Person: `Person 1` oder `Person 2`.
  final String person;

  /// Anzeigename der Person.
  final String name;

  /// Beginn der Regelaltersrente; `null` ohne Geburtsdatum.
  final DateTime? regelaltersrente;

  /// Tag, den der Kalender zeigt, solange kein Rentenbeginn eingetragen ist.
  final DateTime kalenderStart;

  /// Die gespeicherten Angaben; `null`, solange nichts erfasst ist.
  final RentenangabenZeile? bisher;

  /// Erklärung über den Feldern.
  final String hinweis;

  @override
  ConsumerState<RentenDialog> createState() => _RentenDialogState();
}

class _RentenDialogState extends ConsumerState<RentenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _beginn = TextEditingController(
    text: widget.bisher?.rentenbeginn == null ? '' : datumText(widget.bisher!.rentenbeginn!),
  );
  late final _gesetzlich = _betrag(widget.bisher?.gesetzlicheRente);
  late final _betriebsrente = _betrag(widget.bisher?.betriebsrente);
  late final _privat = _betrag(widget.bisher?.privateRente);
  late final _freibetrag = _betrag(widget.bisher?.rentenfreibetrag);
  late final _ertragsanteil = TextEditingController(
    text: (widget.bisher?.ertragsanteil ?? 0) == 0
        ? ''
        : zahlKurz(widget.bisher!.ertragsanteil * 100),
  );
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_beginn, _gesetzlich, _betriebsrente, _privat, _freibetrag, _ertragsanteil]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final freibetrag = zahlAusText(_freibetrag.text);
    await ref.read(steuerRepositoryProvider).speichereRentenangaben(RentenangabenCompanion(
          person: Value(widget.person),
          rentenbeginn: Value(datumAusText(_beginn.text)),
          gesetzlicheRente: Value(_zahl(_gesetzlich)),
          betriebsrente: Value(_zahl(_betriebsrente)),
          privateRente: Value(_zahl(_privat)),
          // Ohne Bescheid schätzt die App den Freibetrag aus dem Besteuerungsanteil.
          rentenfreibetrag: Value(freibetrag == null || freibetrag == 0 ? null : freibetrag),
          ertragsanteil: Value(_zahl(_ertragsanteil) / 100),
        ));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final regel = widget.regelaltersrente;
    final angepasst = ref.watch(rentenanpassungenProvider).value?.any(
              (a) => a.person == widget.person,
            ) ??
        false;
    return Dialograhmen(
      titel: 'Renten ${widget.name}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        Dialoghinweis(widget.hinweis),
        if (angepasst)
          const Dialoghinweis(
            'Es sind Rentenanpassungen erfasst: Die Monatsrenten hier gelten vom Rentenbeginn '
            'bis zur ersten Anpassung. Neue Beträge kommen als Anpassung dazu '
            '(Steuer › Renten & Kapital).',
          ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _beginn,
            bezeichnung: 'Rentenbeginn',
            kalenderStart: regel ?? widget.kalenderStart,
            hilfe: regel == null
                ? 'leer = Regelaltersrente (Geburtsdatum fehlt)'
                : 'leer = Regelaltersrente ab ${datumText(regel)}',
          ),
          _betragsfeld(
            _gesetzlich,
            'Gesetzliche Rente im Monat',
            hilfe: 'brutto laut Rentenbescheid',
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_betriebsrente, 'Betriebsrente im Monat'),
          _betragsfeld(_privat, 'Private Rente im Monat'),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _freibetrag,
            'Rentenfreibetrag laut Bescheid',
            hilfe: 'leer = aus dem Besteuerungsanteil',
          ),
          _betragsfeld(
            _ertragsanteil,
            'Ertragsanteil private Rente',
            einheit: '%',
            hoechstens: 100,
            hilfe: 'z. B. 18 % bei Beginn mit 65',
          ),
        ]),
      ],
    );
  }
}

/// Dialog für eine Rentenanpassung (Figma: „Dialog · Rentenanpassung“): die
/// Monatsrenten einer Person ab einem Monat. Bis zum Vormonat gelten die
/// Beträge davor weiter.
class RentenanpassungDialog extends ConsumerStatefulWidget {
  const RentenanpassungDialog({
    super.key,
    required this.person,
    required this.name,
    required this.verlauf,
    required this.kalenderStart,
    this.rentenbeginn,
    this.vorgabeAb,
    this.bisher,
  });

  /// Rolle der Person: `Person 1` oder `Person 2`.
  final String person;

  /// Anzeigename der Person.
  final String name;

  /// Die Monatsrenten der Person mit allen gespeicherten Anpassungen.
  final Rentenverlauf verlauf;

  /// Tag, den der Kalender zeigt, solange kein Datum eingetragen ist.
  final DateTime kalenderStart;

  /// Beginn der Rente; eine Anpassung gilt frühestens im Monat danach.
  final DateTime? rentenbeginn;

  /// Monat, mit dem eine neue Anpassung vorbelegt ist.
  final DateTime? vorgabeAb;

  /// Die gespeicherte Anpassung; `null` legt eine neue an.
  final RentenanpassungZeile? bisher;

  @override
  ConsumerState<RentenanpassungDialog> createState() => _RentenanpassungDialogState();
}

class _RentenanpassungDialogState extends ConsumerState<RentenanpassungDialog> {
  final _formular = GlobalKey<FormState>();

  /// Der Verlauf ohne die Anpassung, die der Dialog bearbeitet: Er sagt, was
  /// ohne sie in einem Monat gilt.
  late final _uebrige = Rentenverlauf(
    ausgangswerte: widget.verlauf.ausgangswerte,
    anpassungen: [
      for (final a in widget.verlauf.anpassungen)
        if (widget.bisher == null ||
            monatsnummer(a.gueltigAb) != monatsnummer(widget.bisher!.gueltigAb))
          a,
    ],
  );
  late final _ab = TextEditingController(
    text: switch (widget.bisher?.gueltigAb ?? widget.vorgabeAb) {
      final tag? => datumText(tag),
      null => '',
    },
  );

  /// Eine neue Anpassung beginnt mit den Beträgen, die bisher gelten.
  late final Rentenbetraege _vorbelegung = switch (widget.bisher) {
    final b? => Rentenbetraege(
        gesetzlich: b.gesetzlicheRente,
        betrieb: b.betriebsrente,
        privat: b.privateRente,
      ),
    null => _uebrige.imMonat(widget.vorgabeAb ?? widget.kalenderStart),
  };
  late final _gesetzlich = _betrag(_vorbelegung.gesetzlich);
  late final _betriebsrente = _betrag(_vorbelegung.betrieb);
  late final _privat = _betrag(_vorbelegung.privat);
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_ab, _gesetzlich, _betriebsrente, _privat]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Die Monatsrenten, die ohne diese Anpassung im gewählten Monat gelten.
  Rentenbetraege? get _bisher {
    final tag = datumAusText(_ab.text);
    return tag == null ? null : _uebrige.imMonat(tag);
  }

  String? _datumPruefen(DateTime tag) {
    final beginn = widget.rentenbeginn;
    if (beginn != null && monatsnummer(tag) <= monatsnummer(beginn)) {
      return 'Erst nach dem Rentenbeginn am ${datumText(beginn)}';
    }
    final belegt = _uebrige.anpassungen.any(
      (a) => monatsnummer(a.gueltigAb) == monatsnummer(tag),
    );
    return belegt ? 'Für ${monatText(tag)} gibt es schon eine Anpassung' : null;
  }

  String? _betraegePruefen(String? text) {
    final fehler = _zahlPruefen(text);
    if (fehler != null) return fehler;
    final neu = Rentenbetraege(
      gesetzlich: _zahl(_gesetzlich),
      betrieb: _zahl(_betriebsrente),
      privat: _zahl(_privat),
    );
    return neu == _bisher ? 'Keine Änderung gegenüber bisher' : null;
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(steuerRepositoryProvider).speichereRentenanpassung(
          person: widget.person,
          gueltigAb: datumAusText(_ab.text)!,
          gesetzlicheRente: _zahl(_gesetzlich),
          betriebsrente: _zahl(_betriebsrente),
          privateRente: _zahl(_privat),
          bisherAb: widget.bisher?.gueltigAb,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rentenanpassung löschen?'),
        content: Text(
          'Die Anpassung für ${widget.name} ab ${datumText(bisher.gueltigAb)} wird gelöscht. '
          'Ab diesem Monat gelten dann wieder die Beträge davor.',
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
    await ref
        .read(steuerRepositoryProvider)
        .loescheRentenanpassung(widget.person, bisher.gueltigAb);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    return Dialograhmen(
      titel: 'Rentenanpassung ${widget.name}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: neu || _speichert ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Neue Monatsrenten ab der Anpassung, brutto laut Bescheid. Bis zum Vormonat zählen '
          'die bisherigen Beträge – die Steuerschätzung rechnet jeden Monat mit dem Betrag, '
          'der dann gilt.',
        ),
        Formularzeile(felder: [
          DatumFeld(
            controller: _ab,
            bezeichnung: 'Gültig ab',
            kalenderStart: widget.kalenderStart,
            pflicht: true,
            hilfe: 'gilt ab dem Monatsersten',
            pruefen: _datumPruefen,
          ),
          // Was „bisher“ gilt, hängt vom Monat der Anpassung ab.
          ListenableBuilder(
            listenable: _ab,
            builder: (context, _) => TextFormField(
              controller: _gesetzlich,
              autofocus: neu,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Gesetzliche Rente im Monat',
                suffixText: '€',
                helperText: switch (_bisher) {
                  final bisher? => 'bisher ${euro(bisher.gesetzlich)}',
                  null => 'brutto laut Rentenbescheid',
                },
              ),
              validator: _betraegePruefen,
            ),
          ),
        ]),
        Formularzeile(felder: [
          _betragsfeld(_betriebsrente, 'Betriebsrente im Monat'),
          _betragsfeld(_privat, 'Private Rente im Monat'),
        ]),
      ],
    );
  }
}

/// Dialog für die Angaben des Haushalts (Figma: „Dialog · Haushalt
/// bearbeiten“): Veranlagung, Kinder und Kapitalerträge.
class HaushaltDialog extends ConsumerStatefulWidget {
  const HaushaltDialog({
    super.key,
    required this.steuerjahr,
    required this.zusammenveranlagung,
    required this.kinder,
    required this.kapitalertraegeEigene,
    required this.kapitalertraegeAusEinnahmen,
    required this.kapitalertragsteuer,
  });

  final int steuerjahr;
  final bool zusammenveranlagung;
  final int kinder;

  /// Von Hand eingetragene Kapitalerträge; `null`: es zählen die Einnahmen.
  final double? kapitalertraegeEigene;
  final double kapitalertraegeAusEinnahmen;
  final double kapitalertragsteuer;

  @override
  ConsumerState<HaushaltDialog> createState() => _HaushaltDialogState();
}

class _HaushaltDialogState extends ConsumerState<HaushaltDialog> {
  final _formular = GlobalKey<FormState>();
  late bool _zusammen = widget.zusammenveranlagung;
  late final _kinder = TextEditingController(text: '${widget.kinder}');
  late final _kapitalertraege = TextEditingController(
    text: widget.kapitalertraegeEigene == null ? '' : zahlText(widget.kapitalertraegeEigene!),
  );
  late final _kapitalertragsteuer = _betrag(widget.kapitalertragsteuer);
  bool _speichert = false;

  @override
  void dispose() {
    for (final c in [_kinder, _kapitalertraege, _kapitalertragsteuer]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(steuerRepositoryProvider).speichereHaushalt(
          steuerjahr: widget.steuerjahr,
          zusammenveranlagung: _zusammen,
          kinder: int.tryParse(_kinder.text.trim()) ?? 0,
          kapitalertraege: zahlAusText(_kapitalertraege.text),
          kapitalertragsteuer: _zahl(_kapitalertragsteuer),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Haushalt ${widget.steuerjahr}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        Dialoghinweis(
          'Veranlagung und Kinderzahl gelten für alle Jahre, die Kapitalerträge nur für '
          '${widget.steuerjahr}.',
        ),
        Formularzeile(felder: [
          _jaNein(
            'Zusammenveranlagung',
            _zusammen,
            (w) => _zusammen = w,
            hilfe: 'Ehe oder Lebenspartnerschaft',
          ),
          _ganzzahlfeld(_kinder, 'Kinder mit Kindergeld', hoechstens: _maxKinder),
        ]),
        Formularzeile(felder: [
          _betragsfeld(
            _kapitalertraege,
            'Kapitalerträge im Jahr',
            hilfe: 'leer = ${euro(widget.kapitalertraegeAusEinnahmen)} aus den Einnahmen',
          ),
          _betragsfeld(
            _kapitalertragsteuer,
            'Kapitalertragsteuer',
            hilfe: 'bereits einbehalten, laut Bank',
          ),
        ]),
      ],
    );
  }
}
