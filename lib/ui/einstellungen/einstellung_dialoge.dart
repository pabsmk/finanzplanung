import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart' show buchungskategorieUmbuchung;
import '../../data/db/datenbank.dart';
import '../../data/einstellungen_repository.dart';
import '../../data/seed/parameter_seed.dart';
import '../../data/seed/parameterlieferungen.dart';
import '../../data/steuer_repository.dart' show steuerPerson1;
import '../../domain/parameter/parameterlieferung.dart';
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../kredite/kredite_anbieter.dart' show personennamenProvider;
import '../steuer/erklaerungen_anbieter.dart' show steuererklaerungenProvider;
import '../steuer/jahresangaben_rueckfrage.dart';
import '../steuer/steuer_anbieter.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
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

/// Dialog für Name, Geburtsdatum, Status, Kirchensteuer und die Angabe zu
/// Kindern einer Person (Figma: „Dialog · Person bearbeiten“).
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

  /// Ob die Person Kinder hat oder hatte; `null`: nicht angegeben.
  late bool? _eltern = widget.person.elterneigenschaft;
  final _fehlerstelle = GlobalKey();

  /// Jahre mit festgehaltenen Angaben, wie zuletzt gelesen: Beim Speichern
  /// laden sie neu, und der Hinweis soll dabei stehen bleiben.
  List<int> _festgehalten = const [];

  /// Warum der letzte Versuch zu speichern gescheitert ist.
  String? _fehler;

  @override
  void dispose() {
    _name.dispose();
    _geburtsdatum.dispose();
    super.dispose();
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    try {
      await _pruefenUndSchreiben();
    } catch (fehler) {
      _zeigeFehler('Das ließ sich nicht speichern. (${fehlerKurz(fehler)})');
    }
  }

  /// Zeigt [text] über den Knöpfen und rollt ihn ins Bild: Mit den Hinweisen
  /// darüber läge er im niedrigen Fenster sonst unter dem Rand.
  void _zeigeFehler(String text) {
    if (!mounted) return;
    setState(() => _fehler = text);
    postenfehlerInsBild(_fehlerstelle);
  }

  Future<void> _pruefenUndSchreiben() async {
    final person = widget.person;
    final daten = PersonenCompanion(
      name: Value(_name.text.trim()),
      geburtsdatum: Value(datumAusFeld(ref, _geburtsdatum.text)),
      status: Value(_status),
      kirchensteuer: Value(_kirchensteuer),
      // Auch „Nicht angegeben“ wird geschrieben und leert eine frühere Angabe.
      elterneigenschaft: Value(_eltern),
    );
    final repo = ref.read(einstellungenRepositoryProvider);
    // Name und Geburtsdatum von Person 1 wirken auf keine Angabe eines
    // Steuerjahres, bei Person 2 können sie die Art der Erklärung ändern. Die
    // Angabe zu Kindern wirkt bei keiner Person auf ein Steuerjahr.
    if (_status == person.status &&
        _kirchensteuer == person.kirchensteuer &&
        (person.person == steuerPerson1 ||
            (daten.name.value == person.name &&
                daten.geburtsdatum.value == person.geburtsdatum))) {
      await repo.speicherePerson(person.id, daten);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final stichtag = ref.read(stichtagProvider);
    final Jahresangabenquellen quellen;
    try {
      quellen = await jahresangabenquellenLesen(ref);
    } catch (_) {
      _zeigeFehler('Die Steuerjahre ließen sich nicht lesen. Gespeichert wurde nichts. Bitte '
          'noch einmal speichern.');
      return;
    }
    if (!mounted) return;
    final keineErklaerung =
        jahreOhneErklaerung(ref.read(steuererklaerungenProvider).requireValue);
    final auftraege = await jahresangabenRueckfrage(
      context,
      jahre: quellen.betroffen(
        laufendesJahr: stichtag.year,
        person: (id: person.id, daten: daten),
      ),
      laufendesJahr: stichtag.year,
      namen: ref.read(personennamenProvider),
      keineErklaerung: keineErklaerung,
    );
    if (auftraege == null) return;
    await repo.speicherePerson(person.id, daten, festhalten: auftraege, am: stichtag);
    if (!mounted) return;
    final melder = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    if (festgehaltenMeldung(auftraege, keineErklaerung: keineErklaerung) case final meldung?) {
      melder
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(meldung)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusliste = ref.watch(listenwerteProvider(Listen.personenstatus)).value ?? const [];
    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    if (ref.watch(jahresangabenquellenProvider).value case final quellen?) {
      _festgehalten = quellen.festgehalteneJahre;
    }

    return Dialograhmen(
      titel: '${widget.person.person} bearbeiten',
      formular: _formular,
      onSpeichern: _speichern,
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
          DropdownButtonFormField<bool?>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _eltern,
            decoration: const InputDecoration(
              labelText: 'Hat oder hatte Kinder',
              // Auch „Nicht angegeben“ ist ein Wert; die Bezeichnung läge sonst darüber.
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
            items: const [
              DropdownMenuItem(value: null, child: Text('Nicht angegeben')),
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (e) => _eltern = e,
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Text(
            '„Hat oder hatte Kinder“ zählt nur für den Pflegebeitrag auf die gesetzliche Rente '
            'und gilt für alle Jahre. Auch erwachsene oder verstorbene Kinder zählen. Bei '
            'Adoptiv- und Stiefkindern gibt es Ausnahmen, wenn das Kind bei Adoption oder Heirat '
            'schon erwachsen war. Mit zwei oder mehr Kindern unter 25 Jahren ist der Beitrag '
            'etwas niedriger; diesen Abschlag rechnet die App nicht.',
            style: klein,
          ),
        ),
        if (_festgehalten.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              'Für ${aufzaehlung([for (final j in _festgehalten) '$j'])} sind Status und '
              'Kirchensteuer festgehalten. Eine Änderung an diesen beiden gilt dort nicht. Ändern '
              'kannst du sie im Modul „Steuer“ unter „Haushalt“.',
              style: klein,
            ),
          ),
        if (_fehler case final fehler?)
          Padding(
            key: _fehlerstelle,
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(typ: StatusTyp.kritisch, text: fehler),
          ),
      ],
    );
  }
}

/// „1 Eintrag“, „3 Einträge“.
String anzahlText(int n, String einzahl, String mehrzahl) =>
    n == 1 ? '1 $einzahl' : '$n $mehrzahl';

/// Der Satz der Rückfrage „Kategorie löschen?“ zu Budget und
/// Budgetänderungen, mit führendem Leerzeichen; leer, wenn nichts davon
/// wegfällt.
String budgetsatz({required bool budget, required int budgetaenderungen}) {
  const folge = 'auch vergangene Monate zeigen dann kein Budget mehr.';
  return switch ((budget, budgetaenderungen)) {
    (false, 0) => '',
    (true, 0) => ' Das Budget der Kategorie wird mitgelöscht; $folge',
    (true, 1) => ' Das Budget der Kategorie und seine Budgetänderung werden mitgelöscht; $folge',
    (true, final n) =>
      ' Das Budget der Kategorie und seine $n Budgetänderungen werden mitgelöscht; $folge',
    (false, 1) => ' Die Budgetänderung der Kategorie wird mitgelöscht; $folge',
    (false, final n) => ' Die $n Budgetänderungen der Kategorie werden mitgelöscht; $folge',
  };
}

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

  /// Ein Name, den das Repository als fest vergeben abgelehnt hat.
  String? _reserviert;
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
    _reserviert = null;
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
    } on ListenwertReserviert {
      if (!mounted) return;
      setState(() {
        _reserviert = name;
        _speichert = false;
      });
      _formular.currentState!.validate();
    }
  }

  /// Die übrigen Kategorien derselben Liste in ihrer Reihenfolge – eine davon
  /// tritt im Kontoimport an die Stelle der gelöschten. „Umbuchung“ meint dort
  /// immer die Umbuchung und steht deshalb nie zur Wahl.
  List<String> _uebrige(List<String>? alle) => [
        for (final k in alle ?? const <String>[])
          if (k != widget.bisher && k != buchungskategorieUmbuchung) k,
      ];

  /// Der Satz der Rückfrage zu Budget und Budgetänderungen; `null`, wenn er
  /// sich nicht lesen ließ – dann fragt der Dialog nicht und löscht nichts.
  Future<String?> _budgetsatz() async {
    try {
      final b = await ref
          .read(einstellungenRepositoryProvider)
          .budgetBeimLoeschen(widget.liste, widget.bisher!);
      return budgetsatz(budget: b.budget, budgetaenderungen: b.budgetaenderungen);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loeschen() async {
    if (widget.verwendung.kontoimport > 0) return _loeschenMitErsatz();
    final satz = await _budgetsatz();
    if (satz == null || !mounted) return;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Kategorie löschen?',
      '„${widget.bisher}“ wird aus der Liste entfernt.$satz',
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
    final satz = await _budgetsatz();
    if (satz == null || !mounted) return;
    final ersatz = await showDialog<String>(
      context: context,
      builder: (_) => ErsatzkategorieDialog(
        kategorie: widget.bisher!,
        verwendung: widget.verwendung,
        kandidaten: kandidaten,
        budgetsatz: satz,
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
              // Eine Kategorie, die schon so heißt, behält ihren Namen.
              if ((name == buchungskategorieUmbuchung && name != widget.bisher) ||
                  name == _reserviert) {
                return '„$name“ ist fest vergeben – wähle einen anderen Namen.';
              }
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
    this.budgetsatz = '',
  });

  /// Die Kategorie, die gelöscht wird.
  final String kategorie;
  final Kategorieverwendung verwendung;

  /// Die übrigen Kategorien derselben Liste.
  final List<String> kandidaten;

  /// Was mit Budget und Budgetänderungen wegfällt, siehe [budgetsatz].
  final String budgetsatz;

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
              '„${widget.kategorie}“ wird aus der Liste entfernt.${widget.budgetsatz} Der '
              'Kontoimport verwendet die Kategorie noch ($wer). Wähle die Kategorie, die dort '
              'stattdessen gelten soll.',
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

/// Chip für die Herkunft eines Parameterstands: „mitgeliefert“, „vorläufig“
/// oder „eigener Wert“.
(String, StatusTyp) parameterherkunftChip(Parameterherkunft herkunft) => switch (herkunft) {
      Parameterherkunft.geliefert => ('mitgeliefert', StatusTyp.neutral),
      Parameterherkunft.vorlaeufig => ('vorläufig', StatusTyp.warnung),
      Parameterherkunft.eigen ||
      Parameterherkunft.ohneLieferung =>
        ('eigener Wert', StatusTyp.info),
    };

/// Dialog für einen neuen oder geänderten Stand eines Steuerparameters
/// (Figma: „Dialog · Parameter ändern“). Gewählt ist anfangs der Stand, der
/// für [jahr] gilt; der Verlauf wählt einen anderen.
class ParameterDialog extends ConsumerStatefulWidget {
  const ParameterDialog({super.key, required this.parameter, required this.jahr});

  final ParameterStand parameter;
  final int jahr;

  @override
  ConsumerState<ParameterDialog> createState() => _ParameterDialogState();
}

class _ParameterDialogState extends ConsumerState<ParameterDialog> {
  final _formular = GlobalKey<FormState>();
  late ParameterwertZeile _gewaehlt = widget.parameter.gueltig;
  late final _wert = TextEditingController(text: _zahl(_gewaehlt.wert))..addListener(_neu);
  // Ein Wert für das Jahr: den Stand dieses Jahres ändern oder ihn anlegen.
  late final _jahr = TextEditingController(
    text: '${_gewaehlt.gueltigAbJahr > widget.jahr ? _gewaehlt.gueltigAbJahr : widget.jahr}',
  )..addListener(_neu);
  bool _auchFuer = true;
  bool _speichert = false;

  Parametereinheit get _einheit => widget.parameter.einheit;
  String get _schluessel => widget.parameter.gueltig.schluessel;
  List<ParameterwertZeile> get _staende => widget.parameter.staende;

  void _neu() => setState(() {});

  String _zahl(double wert) => parameterZahl(wert, _einheit);

  /// Der Wert im Feld, wie er gespeichert würde; `null` ohne Zahl.
  double? get _feldwert {
    final eingabe = zahlAusText(_wert.text);
    if (eingabe == null) return null;
    return _einheit == Parametereinheit.prozent ? eingabe / 100 : eingabe;
  }

  int? get _feldjahr => int.tryParse(_jahr.text.trim());

  Parameterherkunft _herkunft(ParameterwertZeile s) => herkunft(
        schluessel: s.schluessel,
        jahr: s.gueltigAbJahr,
        wert: s.wert,
        lieferungen: ref.read(parameterlieferungenProvider),
      );

  /// Andere Stände, in denen noch der mitgelieferte Wert steht – für einen
  /// persönlichen Wert, den der Nutzer auch dort haben will.
  List<int> get _mitgelieferteJahre {
    if (!persoenlicheParameter.contains(_schluessel)) return const [];
    return [
      for (final s in _staende)
        if (s.gueltigAbJahr != _feldjahr &&
            switch (_herkunft(s)) {
              Parameterherkunft.geliefert || Parameterherkunft.vorlaeufig => true,
              _ => false,
            })
          s.gueltigAbJahr,
    ];
  }

  @override
  void dispose() {
    _wert.dispose();
    _jahr.dispose();
    super.dispose();
  }

  void _waehle(ParameterwertZeile stand) {
    _wert.text = _zahl(stand.wert);
    _jahr.text = '${stand.gueltigAbJahr}';
    setState(() => _gewaehlt = stand);
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    setState(() => _speichert = true);
    final auchFuer = _auchFuer ? _mitgelieferteJahre.toSet() : const <int>{};
    await ref.read(einstellungenRepositoryProvider).speichereParameter(
          schluessel: _schluessel,
          gueltigAbJahr: _feldjahr!,
          wert: _feldwert!,
          auchFuer: auchFuer,
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    await ref
        .read(einstellungenRepositoryProvider)
        .loescheParameter(_gewaehlt.schluessel, _gewaehlt.gueltigAbJahr);
    if (mounted) Navigator.of(context).pop();
  }

  String _herkunftText(Parameterherkunft h) => switch (h) {
        Parameterherkunft.geliefert => 'mitgeliefert',
        Parameterherkunft.vorlaeufig => 'vorläufig',
        Parameterherkunft.eigen => switch (gelieferterWert(
            _schluessel,
            _gewaehlt.gueltigAbJahr,
            ref.read(parameterlieferungenProvider),
          )) {
            final g? => 'eigener Wert, mitgeliefert ${parameterText(g.wert, _einheit)}',
            null => 'eigener Wert',
          },
        Parameterherkunft.ohneLieferung => 'eigener Wert',
      };

  @override
  Widget build(BuildContext context) {
    final lieferungen = ref.watch(parameterlieferungenProvider);
    // Der früheste Stand – auch der einzige – bleibt erhalten: Ohne ihn hätten
    // die Jahre davor keinen eigenen Wert mehr.
    final fruehester = _gewaehlt.gueltigAbJahr <= _staende.first.gueltigAbJahr;
    final feldjahr = _feldjahr;
    final geliefert =
        feldjahr == null ? null : gelieferterWert(_schluessel, feldjahr, lieferungen);
    final feldwert = _feldwert;
    final einsetzen = geliefert != null &&
        (feldwert == null || !gleicherParameterwert(feldwert, geliefert.wert));
    final auchJahre = _mitgelieferteJahre;
    final verlauf = _staende.length > 1 || geliefert != null;
    final stil = Theme.of(context).textTheme;

    return Dialograhmen(
      titel: _gewaehlt.bezeichnung,
      formular: _formular,
      // Mit Löschen und der Nebenaktion bräche die Knopfzeile bei 480 um.
      breite: 520,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: fruehester || _speichert ? null : _loeschen,
      loeschenText: 'Stand ${_gewaehlt.gueltigAbJahr} löschen',
      nebenaktionText: einsetzen ? 'Mitgelieferten Wert einsetzen' : null,
      onNebenaktion: einsetzen ? () => _wert.text = _zahl(geliefert.wert) : null,
      kinder: [
        Dialoghinweis([
          if (_gewaehlt.hinweis.isNotEmpty) _gewaehlt.hinweis,
          'bisher ${parameterText(_gewaehlt.wert, _einheit)} seit ${_gewaehlt.gueltigAbJahr}',
          _herkunftText(_herkunft(_gewaehlt)),
          if (fruehester && _staende.length > 1) 'frühester Stand – bleibt erhalten',
        ].join(' · ')),
        Formularzeile(felder: [
          TextFormField(
            controller: _wert,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Wert',
              suffixText: switch (_einheit) {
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
        if (auchJahre.isNotEmpty) ...[
          const SizedBox(height: Mass.abstand12),
          CheckboxListTile(
            value: _auchFuer,
            onChanged: (v) => setState(() => _auchFuer = v ?? false),
            title: Text('Auch für ${aufzaehlung([for (final j in auchJahre) '$j'])} verwenden'),
            subtitle: Text(
              'Dort steht noch der mitgelieferte Wert.',
              style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ],
        if (verlauf) ...[
          const SizedBox(height: Mass.abstand16),
          Text('Verlauf', style: stil.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
          const SizedBox(height: Mass.abstand8),
          _Verlauf(
            staende: _staende,
            gewaehlt: _gewaehlt,
            einheit: _einheit,
            herkunft: _herkunft,
            onWaehlen: _speichert ? null : _waehle,
          ),
        ],
      ],
    );
  }
}

/// Die Stände eines Parameters, der gewählte hervorgehoben; mehr als fünf
/// rollen, und der gewählte steht anfangs im Bild.
class _Verlauf extends StatefulWidget {
  const _Verlauf({
    required this.staende,
    required this.gewaehlt,
    required this.einheit,
    required this.herkunft,
    required this.onWaehlen,
  });

  final List<ParameterwertZeile> staende;
  final ParameterwertZeile gewaehlt;
  final Parametereinheit einheit;
  final Parameterherkunft Function(ParameterwertZeile) herkunft;
  final void Function(ParameterwertZeile)? onWaehlen;

  static const _zeilenhoehe = 36.0;
  static const _hoechstens = 5;

  @override
  State<_Verlauf> createState() => _VerlaufState();
}

class _VerlaufState extends State<_Verlauf> {
  late final _rollen = ScrollController(
    initialScrollOffset: math.max(
      0,
      (widget.staende.indexWhere((s) => s.gueltigAbJahr == widget.gewaehlt.gueltigAbJahr) -
              _Verlauf._hoechstens +
              1) *
          _Verlauf._zeilenhoehe,
    ),
  );

  @override
  void dispose() {
    _rollen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final onWaehlen = widget.onWaehlen;
    Widget zeile(ParameterwertZeile s) {
      final (chip, typ) = parameterherkunftChip(widget.herkunft(s));
      final ist = s.gueltigAbJahr == widget.gewaehlt.gueltigAbJahr;
      return Material(
        color: ist ? AppFarben.sekundaerContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(Mass.radiusKlein),
        child: InkWell(
          borderRadius: BorderRadius.circular(Mass.radiusKlein),
          onTap: onWaehlen == null ? null : () => onWaehlen(s),
          child: SizedBox(
            height: _Verlauf._zeilenhoehe,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Mass.abstand8),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      'ab ${s.gueltigAbJahr}',
                      style: stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                    ),
                  ),
                  const SizedBox(width: Mass.abstand12),
                  Expanded(
                    child: Text(
                      parameterText(s.wert, widget.einheit),
                      style: stil.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                    ),
                  ),
                  StatusChip(typ: typ, text: chip),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final liste = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final s in widget.staende) zeile(s)],
    );
    if (widget.staende.length <= _Verlauf._hoechstens) return liste;
    return SizedBox(
      height: 180,
      child: SingleChildScrollView(controller: _rollen, child: liste),
    );
  }
}
