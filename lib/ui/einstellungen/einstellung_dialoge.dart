import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/einstellungen_repository.dart';
import '../../data/seed/parameter_seed.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'einstellungen_anbieter.dart';

/// Ändert eine einzelne Zahl der Vorgaben, z. B. Planjahr oder Warnfrist.
/// Schließt mit dem neuen Wert.
class ZahlDialog extends StatefulWidget {
  const ZahlDialog({
    super.key,
    required this.titel,
    required this.erklaerung,
    required this.bezeichnung,
    required this.bisher,
    required this.min,
    required this.max,
    this.einheit,
    this.ganzzahl = true,
  });

  final String titel;
  final String erklaerung;

  /// Beschriftung des Eingabefelds.
  final String bezeichnung;
  final double bisher;
  final double min;
  final double max;

  /// Steht hinter der Eingabe, z. B. „Tage“ oder „€“.
  final String? einheit;
  final bool ganzzahl;

  @override
  State<ZahlDialog> createState() => _ZahlDialogState();
}

class _ZahlDialogState extends State<ZahlDialog> {
  final _formular = GlobalKey<FormState>();
  late final _wert = TextEditingController(
    text: widget.ganzzahl ? '${widget.bisher.round()}' : zahlText(widget.bisher),
  );

  @override
  void dispose() {
    _wert.dispose();
    super.dispose();
  }

  String? _pruefen(String? text) {
    final wert = zahlAusText(text ?? '');
    if (wert == null) return 'Bitte eine Zahl angeben';
    if (widget.ganzzahl && wert != wert.roundToDouble()) return 'Bitte eine ganze Zahl angeben';
    if (wert < widget.min || wert > widget.max) {
      return 'Wert zwischen ${zahlKurz(widget.min)} und ${zahlKurz(widget.max)}';
    }
    return null;
  }

  void _speichern() {
    if (!_formular.currentState!.validate()) return;
    Navigator.of(context).pop(zahlAusText(_wert.text)!);
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.titel,
      formular: _formular,
      breite: 400,
      onSpeichern: _speichern,
      kinder: [
        Dialoghinweis(widget.erklaerung),
        Formularzeile(felder: [
          TextFormField(
            controller: _wert,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: widget.bezeichnung, suffixText: widget.einheit),
            validator: _pruefen,
          ),
        ]),
      ],
    );
  }
}

/// Dialog für Name, Geburtsdatum, Status und Kirchensteuer einer Person
/// (Figma: „Dialog · Person bearbeiten“).
class PersonDialog extends ConsumerStatefulWidget {
  const PersonDialog({super.key, required this.person});

  final PersonZeile person;

  @override
  ConsumerState<PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends ConsumerState<PersonDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.person.name);
  late final _geburtsdatum = TextEditingController(
    text: widget.person.geburtsdatum == null ? '' : datumText(widget.person.geburtsdatum!),
  );
  late String _status = widget.person.status;
  late bool _kirchensteuer = widget.person.kirchensteuer;
  bool _speichert = false;

  @override
  void dispose() {
    _name.dispose();
    _geburtsdatum.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    await ref.read(einstellungenRepositoryProvider).speicherePerson(
          widget.person.id,
          PersonenCompanion(
            name: Value(_name.text.trim()),
            geburtsdatum: Value(datumAusFeld(ref, _geburtsdatum.text)),
            status: Value(_status),
            kirchensteuer: Value(_kirchensteuer),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final statusliste = ref.watch(listenwerteProvider(Listen.personenstatus)).value ?? const [];
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

    return Dialograhmen(
      titel: '${widget.person.person} bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _geburtsdatum,
            bezeichnung: 'Geburtsdatum',
            kalenderStart: DateTime.utc(1980),
            pruefen: (datum) => datum.isAfter(ref.read(stichtagProvider))
                ? 'Das Datum liegt in der Zukunft'
                : null,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              for (final s in {...statusliste, _status})
                DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (s) => _status = s ?? _status,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _kirchensteuer,
            decoration: const InputDecoration(labelText: 'Kirchensteuer'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (k) => _kirchensteuer = k ?? _kirchensteuer,
          ),
          const SizedBox.shrink(),
        ]),
      ],
    );
  }
}

/// „1 Eintrag“, „3 Einträge“.
String anzahlText(int n, String einzahl, String mehrzahl) =>
    n == 1 ? '1 $einzahl' : '$n $mehrzahl';

/// „a“, „a und b“, „a, b und c“.
String aufzaehlung(List<String> teile) => switch (teile) {
      [] => '',
      [final einziger] => einziger,
      [...final vordere, final letzter] => '${vordere.join(', ')} und $letzter',
    };

/// Der Hinweis im Dialog einer Kategorie: wer sie verwendet und was daraus
/// für Umbenennen und Löschen folgt.
String _verwendungstext(Kategorieverwendung v, {required bool ersatzMoeglich}) {
  if (v.gesamt == 0) return 'Wird noch nicht verwendet.';
  final wer = aufzaehlung([
    if (v.eintraege > 0) anzahlText(v.eintraege, 'Eintrag', 'Einträgen'),
    if (v.stichworte > 0) anzahlText(v.stichworte, 'Stichwort', 'Stichwörtern'),
    if (v.importzeilen > 0)
      anzahlText(v.importzeilen, 'Zeile der Importliste', 'Zeilen der Importliste'),
  ]);
  final ziehtMit = v.gesamt > 1
      ? 'Sie werden'
      : v.eintraege == 1
          ? 'Er wird'
          : v.stichworte == 1
              ? 'Es wird'
              : 'Sie wird';
  return 'Wird von $wer verwendet. $ziehtMit mit umbenannt.'
      '${v.nurKontoimport && ersatzMoeglich ? ' Zum Löschen wählst du eine Ersatzkategorie.' : ''}';
}

/// Dialog zum Anlegen, Umbenennen und Löschen einer Kategorie
/// (Figma: „Dialog · Kategorie bearbeiten“).
class KategorieDialog extends ConsumerStatefulWidget {
  const KategorieDialog({
    super.key,
    required this.liste,
    this.bisher,
    this.verwendung = const Kategorieverwendung(),
  });

  /// `Listen.kategorienEinnahmen` oder `Listen.kategorienAusgaben`.
  final String liste;

  /// Die zu ändernde Kategorie; `null` legt eine neue an.
  final String? bisher;

  /// Wer [bisher] verwendet.
  final Kategorieverwendung verwendung;

  @override
  ConsumerState<KategorieDialog> createState() => _KategorieDialogState();
}

class _KategorieDialogState extends ConsumerState<KategorieDialog> {
  final _formular = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.bisher);
  String? _vergeben;
  bool _speichert = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// An einer festen Kategorie hängt die Rechenlogik: Der Dialog zeigt sie
  /// nur, ändern oder löschen lässt sie sich nicht.
  bool get _fest =>
      widget.bisher != null &&
      EinstellungenRepository.istFesteKategorie(widget.liste, widget.bisher!);

  Future<void> _speichern() async {
    _vergeben = null;
    if (_fest || !_formular.currentState!.validate()) return;
    final name = _name.text.trim();
    final repo = ref.read(einstellungenRepositoryProvider);
    setState(() => _speichert = true);
    try {
      if (widget.bisher == null) {
        await repo.listenwertAnlegen(widget.liste, name);
      } else {
        await repo.listenwertUmbenennen(widget.liste, widget.bisher!, name);
      }
      if (mounted) Navigator.of(context).pop();
    } on ListenwertVergeben {
      // Das Feld zeigt den Fehler selbst an.
      if (!mounted) return;
      setState(() {
        _vergeben = name;
        _speichert = false;
      });
      _formular.currentState!.validate();
    }
  }

  /// Die übrigen Kategorien derselben Liste in ihrer Reihenfolge – eine davon
  /// tritt im Kontoimport an die Stelle der gelöschten.
  List<String> _uebrige(List<String>? alle) => [
        for (final k in alle ?? const <String>[])
          if (k != widget.bisher) k,
      ];

  Future<void> _loeschen() async {
    if (widget.verwendung.kontoimport > 0) return _loeschenMitErsatz();
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Kategorie löschen?',
      '„${widget.bisher}“ wird aus der Liste entfernt.',
    );
    if (!bestaetigt) return;
    await ref
        .read(einstellungenRepositoryProvider)
        .listenwertLoeschen(widget.liste, widget.bisher!);
    if (mounted) Navigator.of(context).pop();
  }

  /// Der Kontoimport verwendet die Kategorie noch: Die Rückfrage lässt wählen,
  /// welche Kategorie dort an ihre Stelle tritt.
  Future<void> _loeschenMitErsatz() async {
    final kandidaten = _uebrige(ref.read(listenwerteProvider(widget.liste)).value);
    final ersatz = await showDialog<String>(
      context: context,
      builder: (_) => ErsatzkategorieDialog(
        kategorie: widget.bisher!,
        verwendung: widget.verwendung,
        kandidaten: kandidaten,
      ),
    );
    if (ersatz == null) return;
    await ref
        .read(einstellungenRepositoryProvider)
        .listenwertLoeschen(widget.liste, widget.bisher!, ersatz: ersatz);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    final fest = _fest;
    final v = widget.verwendung;
    final ersatz = _uebrige(ref.watch(listenwerteProvider(widget.liste)).value);
    return Dialograhmen(
      titel: neu ? 'Neue Kategorie' : 'Kategorie bearbeiten',
      formular: _formular,
      onSpeichern: _speichert || fest ? null : _speichern,
      // Was Posten, Verträge oder Buchungen tragen, lässt sich nur umbenennen;
      // für den Kontoimport fragt das Löschen nach Ersatz.
      onLoeschen: neu ||
              fest ||
              v.eintraege > 0 ||
              _speichert ||
              (v.kontoimport > 0 && ersatz.isEmpty)
          ? null
          : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            enabled: !fest,
            autofocus: !fest,
            decoration: const InputDecoration(labelText: 'Bezeichnung'),
            validator: (t) {
              final name = (t ?? '').trim();
              if (name.isEmpty) return 'Pflichtfeld';
              return name == _vergeben ? 'Diese Kategorie gibt es schon' : null;
            },
          ),
        ]),
        if (fest)
          const Dialoghinweis('Diese Kategorie ist fest: Szenarien, Zuschüsse, Steuer und '
              'Versicherungscheck erkennen sie am Namen.')
        else if (!neu)
          Dialoghinweis(_verwendungstext(v, ersatzMoeglich: ersatz.isNotEmpty)),
      ],
    );
  }
}

/// Rückfrage vor dem Löschen einer Kategorie, die nur noch der Kontoimport
/// verwendet: wählt die Ersatzkategorie (Figma: „Dialog · Kategorie löschen
/// mit Ersatz“). Schließt mit der gewählten Kategorie, bei Abbruch mit `null`.
class ErsatzkategorieDialog extends StatefulWidget {
  const ErsatzkategorieDialog({
    super.key,
    required this.kategorie,
    required this.verwendung,
    required this.kandidaten,
  });

  /// Die Kategorie, die gelöscht wird.
  final String kategorie;
  final Kategorieverwendung verwendung;

  /// Die übrigen Kategorien derselben Liste.
  final List<String> kandidaten;

  @override
  State<ErsatzkategorieDialog> createState() => _ErsatzkategorieDialogState();
}

class _ErsatzkategorieDialogState extends State<ErsatzkategorieDialog> {
  String? _ersatz;

  @override
  Widget build(BuildContext context) {
    final v = widget.verwendung;
    final wer = [
      if (v.stichworte > 0) anzahlText(v.stichworte, 'Stichwort', 'Stichwörter'),
      if (v.importzeilen > 0)
        anzahlText(v.importzeilen, 'Zeile der Importliste', 'Zeilen der Importliste'),
    ].join(', ');
    return AlertDialog(
      title: const Text('Kategorie löschen?'),
      // So breit wie die Formulardialoge – das Auswahlfeld gäbe sonst keine Breite vor.
      content: SizedBox(
        width: 480 - 2 * Mass.abstand24,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '„${widget.kategorie}“ wird aus der Liste entfernt. Der Kontoimport verwendet '
              'die Kategorie noch ($wer). Wähle die Kategorie, die dort stattdessen gelten soll.',
            ),
            const SizedBox(height: Mass.abstand20),
            DropdownButtonFormField<String>(
              isExpanded: true,
              icon: const Icon(Icons.keyboard_arrow_down, size: 20),
              initialValue: _ersatz,
              decoration: const InputDecoration(labelText: 'Ersatzkategorie'),
              items: [
                for (final k in widget.kandidaten)
                  DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (k) => setState(() => _ersatz = k),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: AppFarben.statusKritisch,
            // Auch gesperrt bleibt erkennbar, dass der Button löscht.
            disabledForegroundColor: AppFarben.statusKritisch.withValues(alpha: 0.38),
          ),
          // Ohne Ersatz buchte der Kontoimport weiter unter dem gelöschten Namen.
          onPressed: _ersatz == null ? null : () => Navigator.of(context).pop(_ersatz),
          child: const Text('Löschen'),
        ),
      ],
    );
  }
}

/// Dialog für einen neuen oder geänderten Stand eines Steuerparameters
/// (Figma: „Dialog · Parameter ändern“).
class ParameterDialog extends ConsumerStatefulWidget {
  const ParameterDialog({super.key, required this.parameter, required this.planjahr});

  final ParameterStand parameter;
  final int planjahr;

  @override
  ConsumerState<ParameterDialog> createState() => _ParameterDialogState();
}

class _ParameterDialogState extends ConsumerState<ParameterDialog> {
  final _formular = GlobalKey<FormState>();
  late final _gueltig = widget.parameter.gueltig;
  late final _wert = TextEditingController(
    text: parameterZahl(_gueltig.wert, widget.parameter.einheit),
  );
  // Ein Wert für das Planjahr: den Stand dieses Jahres ändern oder ihn anlegen.
  late final _jahr = TextEditingController(
    text: '${_gueltig.gueltigAbJahr > widget.planjahr ? _gueltig.gueltigAbJahr : widget.planjahr}',
  );
  bool _speichert = false;

  @override
  void dispose() {
    _wert.dispose();
    _jahr.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final eingabe = zahlAusText(_wert.text)!;
    await ref.read(einstellungenRepositoryProvider).speichereParameter(
          schluessel: _gueltig.schluessel,
          gueltigAbJahr: int.parse(_jahr.text.trim()),
          wert: widget.parameter.einheit == Parametereinheit.prozent ? eingabe / 100 : eingabe,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    await ref
        .read(einstellungenRepositoryProvider)
        .loescheParameter(_gueltig.schluessel, _gueltig.gueltigAbJahr);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.parameter;
    // Der früheste Stand – auch der einzige – bleibt erhalten: Ohne ihn hätten
    // die Jahre davor keinen eigenen Wert mehr.
    final fruehester = _gueltig.gueltigAbJahr <= p.staende.first.gueltigAbJahr;
    return Dialograhmen(
      titel: _gueltig.bezeichnung,
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: fruehester || _speichert ? null : _loeschen,
      loeschenText: 'Stand ${_gueltig.gueltigAbJahr} löschen',
      kinder: [
        Dialoghinweis([
          if (_gueltig.hinweis.isNotEmpty) _gueltig.hinweis,
          'bisher ${p.wertText} seit ${_gueltig.gueltigAbJahr}',
          if (fruehester && p.staende.length > 1) 'frühester Stand – bleibt erhalten',
        ].join(' · ')),
        Formularzeile(felder: [
          TextFormField(
            controller: _wert,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Wert',
              suffixText: switch (p.einheit) {
                Parametereinheit.euro => '€',
                Parametereinheit.prozent => '%',
                Parametereinheit.zahl => null,
              },
            ),
            validator: (t) => zahlAusText(t ?? '') == null ? 'Bitte eine Zahl angeben' : null,
          ),
          TextFormField(
            controller: _jahr,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Gültig ab Jahr'),
            validator: (t) {
              final jahr = int.tryParse((t ?? '').trim());
              return jahr == null || jahr < 2000 || jahr > 2100 ? 'Jahr von 2000 bis 2100' : null;
            },
          ),
        ]),
      ],
    );
  }
}
