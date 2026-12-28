import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import '../../data/steuer_repository.dart';
import '../../domain/konten/kontostand.dart' show centVon, istGueltigerBetrag;
import '../../domain/rente/rentenverlauf.dart';
import '../../domain/steuer/aufteilung.dart';
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/erklaerungsschaetzung.dart';
import '../../domain/steuer/jahresangaben.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../../domain/steuer/steuerschaetzung.dart' show Personenangaben;
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../termine/titelhinweis.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'beleg_aus_zahlung.dart';
import 'erklaerungen_anbieter.dart';
import 'jahresangaben_rueckfrage.dart';
import 'steuer_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Abstand des gezeichneten Kästchens vom Rand seiner Tippfläche. Um ihn rückt
/// die Zeile nach links, damit das Kästchen an der Kante der Felder steht.
const _kaestchenrand = 11.0;

/// Einzug der Hilfe unter einem Kästchen, damit sie mit seinem Text beginnt.
const _kaestcheneinzug = 30.0;

/// Höchste Zahl an Tagen und Kindern, die ein Feld annimmt.
const _maxTage = 366;
const _maxKinder = 20;

/// Prüft eine Zahl, die nicht negativ sein darf; leer ist erlaubt. Ohne eigene
/// Grenze [hoechstens] gilt die der Betragsfelder.
String? _zahlPruefen(String? text, {double? hoechstens}) {
  if ((text ?? '').trim().isEmpty) return null;
  if (hoechstens == null && zahlZuGross(text)) return zahlZuGrossText;
  final zahl = zahlAusText(text!);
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

/// Mit [oben] steht die Bezeichnung auch über dem leeren Feld: Im Feld selbst
/// ist eine lange wie „Rentenversicherung AN (Zeile 23)“ gekürzt.
Widget _betragsfeld(
  TextEditingController controller,
  String bezeichnung, {
  String? hilfe,
  String einheit = '€',
  double? hoechstens,
  bool autofocus = false,
  FocusNode? fokus,
  bool oben = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      focusNode: fokus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: bezeichnung,
        suffixText: einheit,
        helperText: hilfe,
        helperMaxLines: 2,
        // „Der Wert darf nicht negativ sein“ passt in ein halb so breites Feld
        // nicht auf eine Zeile.
        errorMaxLines: 2,
        floatingLabelBehavior: oben ? FloatingLabelBehavior.always : null,
      ),
      validator: (t) => _zahlPruefen(t, hoechstens: hoechstens),
    );

/// Ein Feld, dessen [bezeichnung] einen Namen enthält: Endet sie mit „…“, steht sie
/// ganz im Tooltip.
class _Namensfeld extends StatelessWidget {
  const _Namensfeld(this.bezeichnung, this.child);

  final String bezeichnung;
  final Widget child;

  @override
  Widget build(BuildContext context) => Titelhinweis(
        titel: bezeichnung,
        stil: Theme.of(context).textTheme.bodyLarge,
        platz: platzUeberDemFeld,
        child: child,
      );
}

Widget _ganzzahlfeld(
  TextEditingController controller,
  String bezeichnung, {
  required int hoechstens,
  String? hilfe,
  bool autofocus = false,
  bool oben = false,
}) =>
    TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: bezeichnung,
        helperText: hilfe,
        floatingLabelBehavior: oben ? FloatingLabelBehavior.always : null,
      ),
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

/// Ja, nein oder – solange niemand geantwortet hat – „Nicht angegeben“.
Widget _jaNeinOffen(String bezeichnung, bool? wert, ValueChanged<bool?> onChanged) =>
    DropdownButtonFormField<bool?>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: wert,
      decoration: InputDecoration(labelText: bezeichnung),
      items: const [
        DropdownMenuItem(value: null, child: Text('Nicht angegeben')),
        DropdownMenuItem(value: true, child: Text('Ja')),
        DropdownMenuItem(value: false, child: Text('Nein')),
      ],
      onChanged: onChanged,
    );

/// Kleiner erklärender Absatz über die ganze Breite des Dialogs.
class _Absatz extends StatelessWidget {
  const _Absatz(this.text, {this.abstand = Mass.abstand8});

  final String text;
  final double abstand;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: abstand),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );
}

/// Zwischenüberschrift oder Satz in der Hauptfarbe des Textes.
class _Satz extends StatelessWidget {
  const _Satz(this.text, {this.betont = false, this.abstand = Mass.abstand12});

  final String text;
  final bool betont;
  final double abstand;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: abstand),
      child: Text(
        text,
        style: (betont ? stil.labelLarge : stil.bodyMedium)
            ?.copyWith(color: AppFarben.textPrimaer),
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band(this.typ, this.text, {super.key, this.aktion, this.onAktion});

  final StatusTyp typ;
  final String text;
  final String? aktion;
  final VoidCallback? onAktion;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Hinweisband(typ: typ, text: text, aktion: aktion, onAktion: onAktion),
      );
}

/// Rote Zeile über den Knöpfen: Warum der letzte Versuch gescheitert ist.
class _Fehlerzeile extends StatelessWidget {
  const _Fehlerzeile(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand12),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.statusKritisch),
        ),
      );
}

/// Ein Betrag als Feldinhalt; 0 und `null` bleiben leer.
TextEditingController _betrag(double? wert) =>
    TextEditingController(text: wert == null || wert == 0 ? '' : zahlText(wert));

/// Ein Betrag, bei dem „nichts angegeben“ und 0 Verschiedenes heißen: Nur
/// `null` bleibt leer.
TextEditingController _betragOderLeer(double? wert) =>
    TextEditingController(text: wert == null ? '' : zahlText(wert));

TextEditingController _ganzzahl(int? wert) =>
    TextEditingController(text: wert == null || wert == 0 ? '' : '$wert');

double _zahl(TextEditingController c) => zahlAusText(c.text) ?? 0;

/// Der Wert auf zwei Nachkommastellen – so, wie ihn das Feld wieder anzeigt.
double _gerundet(TextEditingController c) => round(_zahl(c), 2);

/// Was zur gewählten [kategorie] eines Belegs zu beachten ist; leer, wenn es
/// nichts zu sagen gibt. [datum] ist das im Feld – der Satz zum Jahreswechsel
/// steht nur in den Tagen darum. [festgehalten] heißt: aus der
/// Nebenkostenabrechnung, dann entfällt der Hinweis zu § 35a.
List<String> belegkategorieHinweise(
  String? kategorie,
  DateTime? datum, {
  required bool festgehalten,
}) {
  if (kategorie == _kategorieKirchensteuer) {
    return const [
      'Vorauszahlungen gehören in die Karte „Vorauszahlungen ans Finanzamt“. Stehen sie dort, '
          'erfasse sie hier nicht noch einmal – sonst zählen sie doppelt.',
    ];
  }
  final amJahreswechsel = datum != null &&
      (datum.month == 12 && datum.day >= 22 || datum.month == 1 && datum.day <= 10);
  return switch (kategorie == null ? null : steuerkategorie(kategorie)?.bereich) {
    Steuerbereich.haushaltsnah || Steuerbereich.handwerker when !festgehalten => [
        [
          'Trage nur Arbeits-, Maschinen- und Fahrtkosten ein, nicht das Material. Bar bezahlte '
              'Rechnungen zählen nicht. Hebe Rechnung und Kontoauszug auf.',
          if (amJahreswechsel)
            'Es zählt der Tag der Zahlung. Regelmäßige Zahlungen, die kurz vor oder nach dem '
                'Jahreswechsel fällig und bezahlt sind, können zum anderen Jahr gehören.',
        ].join(' '),
      ],
    Steuerbereich.basisKvPv => const [
        'Steht der Beitrag schon auf der Lohnsteuerbescheinigung, erfasse ihn hier nicht noch '
            'einmal – sonst zählt er doppelt.',
      ],
    _ => const [],
  };
}

const _kategorieKirchensteuer = 'Kirchensteuer (zusätzlich gezahlt)';

/// Dialog zum Erfassen und Bearbeiten eines Steuerbelegs
/// (Figma: „Dialog · Beleg bearbeiten“). Schließt mit dem Jahr, für das der
/// gespeicherte Beleg zählt – mit einer [vorlage] stattdessen mit einem
/// [Belegergebnis].
class BelegDialog extends ConsumerStatefulWidget {
  const BelegDialog({
    super.key,
    this.bisher,
    this.vorlage,
    this.quelle,
    required this.vorgabeDatum,
    required this.namen,
    this.zweiErklaerungen = false,
    this.mitPerson2 = true,
    this.abrechnungVorhanden = false,
  }) : assert(bisher == null || vorlage == null);

  /// Der gespeicherte Beleg; `null` legt einen neuen an.
  final Steuerbeleg? bisher;

  /// Womit ein neuer Beleg aus einer Buchung oder Zahlung vorbelegt ist; er
  /// gehört danach zu ihr. Nur ohne [bisher].
  final Belegvorlage? vorlage;

  /// Die Buchung oder Zahlung, zu der [bisher] heute gehört; `null`, wenn es
  /// keine gibt.
  final Belegquelle? quelle;

  /// Datum, mit dem ein neuer Beleg vorbelegt ist.
  final DateTime vorgabeDatum;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Beide Personen geben eine eigene Erklärung ab; ein gemeinsamer Beleg
  /// zählt dann bei beiden zur Hälfte.
  final bool zweiErklaerungen;

  /// Ob Person 2 zur Wahl steht. Der gespeicherte Wert von [bisher] bleibt es
  /// immer.
  final bool mitPerson2;

  /// [bisher] ist aus einer Nebenkostenabrechnung festgehalten, die es noch gibt,
  /// und ließe sich dort nach dem Löschen zurückholen.
  final bool abrechnungVorhanden;

  @override
  ConsumerState<BelegDialog> createState() => _BelegDialogState();
}

class _BelegDialogState extends ConsumerState<BelegDialog> {
  final _formular = GlobalKey<FormState>();
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? _vorlage?.datum ?? widget.vorgabeDatum),
  );
  late final _beschreibung = TextEditingController(
    text: widget.bisher?.beschreibung ?? _vorlage?.beschreibung,
  );
  late final _betragFeld = _betrag(widget.bisher?.betrag ?? _vorlage?.betrag);
  late final _erstattung = _betrag(widget.bisher?.erstattung);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late Belegperson _person =
      widget.bisher?.person ?? _vorlage?.person ?? Belegperson.gemeinsam;
  late String? _kategorie = widget.bisher?.kategorie;
  late bool _belegVorhanden = widget.bisher?.belegVorhanden ?? _vorlage == null;

  /// Das Speichern oder Verbinden läuft. Der Knopf im Band hängt nicht an der
  /// Sperre des Rahmens.
  bool _schreibt = false;

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;
  final _fehlerstelle = GlobalKey();

  Belegvorlage? get _vorlage => widget.vorlage;
  bool get _festgehalten => widget.bisher?.herkunft == belegherkunftNebenkosten;

  @override
  void dispose() {
    for (final c in [_datum, _beschreibung, _betragFeld, _erstattung, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  void _melde(String fehler) {
    if (!mounted) return;
    setState(() {
      _schreibt = false;
      _fehler = fehler;
    });
    postenfehlerInsBild(_fehlerstelle);
  }

  /// Schließt genau diesen Dialog: Ist er inzwischen zu, träfe ein zweites
  /// Schließen den Dialog dahinter; eine offene Auswahl geht mit zu.
  void _schliessen(Object? ergebnis) {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    Navigator.of(context)
      ..popUntil((r) => r == route)
      ..pop(ergebnis);
  }

  Future<void> _speichern() async {
    if (_schreibt) return;
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    final datum = _datum.datum(ref)!;
    final repository = ref.read(steuerRepositoryProvider);
    final beleg = SteuerbelegeCompanion(
      datum: Value(datum),
      beschreibung: Value(_beschreibung.text.trim()),
      steuerkategorie: Value(_kategorie!),
      person: Value(_person.bezeichnung),
      betrag: Value(_gerundet(_betragFeld)),
      erstattung: Value(_gerundet(_erstattung)),
      belegVorhanden: Value(_belegVorhanden),
      notiz: Value(_notiz.text.trim()),
    );
    setState(() => _schreibt = true);
    final Object ergebnis;
    try {
      if (_vorlage case final vorlage?) {
        final (:buchungId, :zahlungId) = _nummern(vorlage.quelle);
        final id = await repository.belegAusQuelleAnlegen(
          beleg,
          buchungId: buchungId,
          zahlungId: zahlungId,
        );
        ergebnis = (belegId: id, verbunden: false, steuerjahr: datum.year);
      } else {
        await repository.speichereBeleg(beleg, id: widget.bisher?.id);
        ergebnis = widget.bisher?.gewaehltesSteuerjahr ?? datum.year;
      }
    } catch (fehler) {
      return _melde(_schreibfehler(fehler, 'Der Beleg wurde nicht angelegt.'));
    }
    _schliessen(ergebnis);
  }

  /// Verbindet den vorhandenen [beleg] mit der Quelle der Vorlage, statt einen
  /// neuen anzulegen. Schließt der Nutzer den Dialog währenddessen, gilt die
  /// Verbindung trotzdem.
  Future<void> _verbinden(Steuerbeleg beleg) async {
    if (_schreibt) return;
    setState(() {
      _schreibt = true;
      _fehler = null;
    });
    final (:buchungId, :zahlungId) = _nummern(_vorlage!.quelle);
    try {
      await ref
          .read(steuerRepositoryProvider)
          .belegVerbinden(beleg.id!, buchungId: buchungId, zahlungId: zahlungId);
    } catch (fehler) {
      return _melde(_schreibfehler(fehler, 'Der Beleg wurde nicht verbunden.'));
    }
    _schliessen((belegId: beleg.id!, verbunden: true, steuerjahr: beleg.steuerjahr));
  }

  static ({int? buchungId, int? zahlungId}) _nummern(Belegquelle quelle) => switch (quelle) {
        Buchungsquelle(:final id) => (buchungId: id, zahlungId: null),
        Zahlungsquelle(:final id) => (buchungId: null, zahlungId: id),
      };

  /// Der Text der Fehlerzeile; [folge] sagt, was deshalb nicht geschehen ist.
  static String _schreibfehler(Object fehler, String folge) => switch (fehler) {
        BelegquelleFehlt() || BelegquelleUngeeignet() => '$fehler $folge',
        BelegFehlt() || BelegSchonVorhanden() || BelegAnderweitigVerbunden() => '$fehler',
        _ => 'Das ließ sich nicht speichern. (${fehlerKurz(fehler)})',
      };

  Future<void> _loeschen() async {
    if (_fehler != null) setState(() => _fehler = null);
    final beleg = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Beleg löschen?',
      [
        '„${beleg.beschreibung}“ vom ${datumText(beleg.datum)} über ${euro(beleg.betrag)} '
            'wird gelöscht.',
        if (_festgehalten)
          'Der Betrag der Nebenkostenabrechnung zählt danach in keinem Steuerjahr.',
        if (_festgehalten && widget.abrechnungVorhanden)
          'Zurückholen kannst du ihn in „Zähler & Nebenkosten“ mit „Festhalten lösen“.',
        ...switch (widget.quelle) {
          Buchungsquelle() => const ['Die Buchung bleibt.'],
          Zahlungsquelle() => const ['Die Zahlung bleibt.'],
          null => const <String>[],
        },
      ].join(' '),
      gefuellt: _festgehalten,
    );
    if (!bestaetigt) return;
    try {
      await ref.read(steuerRepositoryProvider).loescheBeleg(beleg.id!);
    } catch (fehler) {
      return _melde('Das ließ sich nicht löschen. (${fehlerKurz(fehler)})');
    }
    _schliessen(null);
  }

  /// „zählt für 2025“, solange das festgelegte Steuerjahr nicht das Jahr des
  /// Datums im Feld ist.
  String? get _steuerjahrhilfe {
    final jahr = widget.bisher?.gewaehltesSteuerjahr;
    return jahr == null || _datum.datum(ref)?.year == jahr ? null : 'zählt für $jahr';
  }

  /// Der Satz über den Feldern, woher der Beleg stammt.
  String? get _herkunftssatz {
    if (_festgehalten) {
      return 'Aus der Nebenkostenabrechnung festgehalten. Was du hier änderst, ändert die '
          'Abrechnung nicht.';
    }
    if (_vorlage case final vorlage?) return vorlage.quellsatz;
    final quelle = widget.quelle;
    if (quelle == null) return null;
    final wann = 'vom ${datumText(quelle.datum)} über ${euro(quelle.betrag)}';
    return switch (quelle) {
      Buchungsquelle() =>
        'Aus der Buchung $wann übernommen. Änderungen hier ändern die Buchung nicht.',
      Zahlungsquelle(:final zahlung) => 'Aus der Zahlung für „${zahlung.zuordnung.trim()}“ '
          '$wann übernommen. Änderungen hier ändern die Zahlung nicht.',
    };
  }

  /// Der Betrag im Feld auf den Cent; `null`, wenn dort keiner steht.
  double? get _feldbetrag {
    if (zahlZuGross(_betragFeld.text)) return null;
    final zahl = zahlAusText(_betragFeld.text);
    return zahl == null || !istGueltigerBetrag(zahl) ? null : round(zahl, 2);
  }

  /// Das Band zu einem schon vorhandenen Beleg, der dieselbe Zahlung sein
  /// könnte, oder dass sich das nicht prüfen ließ.
  Widget? _aehnlichesBand(
    Belegvorlage vorlage,
    AsyncValue<Belegquellen> quellen,
    AsyncValue<List<Steuerbeleg>> automatische,
  ) {
    if (quellen.hasError || automatische.hasError) {
      return const Hinweisband(
        typ: StatusTyp.info,
        text: 'Ob es schon einen ähnlichen Beleg gibt, ließ sich nicht prüfen.',
      );
    }
    final q = quellen.value;
    if (q == null) return null;
    final aehnliche = aehnlicheBelege(
      [...q.alle, ...?automatische.value],
      datum: vorlage.datum,
      centbetraege: {
        for (final betrag in [vorlage.betrag, _feldbetrag])
          if (betrag != null) centVon(betrag),
      },
      hatQuelle: (b) => q.quelleZuBeleg.containsKey(b.id),
    );
    if (aehnliche.isEmpty) return null;
    final beleg = aehnliche.first;
    final ausAbrechnung = beleg.automatisch || beleg.herkunft == belegherkunftNebenkosten;
    final weitere = aehnliche.length - 1;
    return Hinweisband(
      typ: StatusTyp.warnung,
      text: [
        if (ausAbrechnung)
          'Aus der Nebenkostenabrechnung gibt es schon einen Beleg ${belegSatz(beleg)}. Prüfe, '
              'ob es dieselben Kosten sind.'
        else ...[
          'Es gibt schon einen Beleg ${belegSatz(beleg)}: „${beleg.beschreibung}“. Prüfe, ob es '
              'derselbe ist.',
          ?belegjahrSatz(beleg, vorlage.datum),
        ],
        if (weitere == 1) 'Es gibt noch 1 ähnlichen Beleg.',
        if (weitere > 1) 'Es gibt noch ${ganzzahlText(weitere)} ähnliche Belege.',
      ].join(' '),
      aktion: ausAbrechnung ? null : 'Diesen Beleg verbinden',
      onAktion: ausAbrechnung || _schreibt ? null : () => _verbinden(beleg),
    );
  }

  /// Alle Hinweise unter den Feldern.
  List<Widget> _hinweise(
    AsyncValue<Belegquellen>? quellen,
    AsyncValue<List<Steuerbeleg>>? automatische,
  ) {
    final vorlage = _vorlage;
    // Der Betrag der Quelle, nicht der vorbelegte: Der fehlt bei 0 € und weniger.
    final gezahlt = vorlage?.quelle.betrag;
    final betrag = gezahlt == null || !istGueltigerBetrag(gezahlt) ? null : round(gezahlt, 2);
    final feld = _feldbetrag;
    return [
      for (final hinweis in belegkategorieHinweise(
        _kategorie,
        _datum.datum(ref),
        festgehalten: _festgehalten,
      ))
        Hinweisband(typ: StatusTyp.info, text: hinweis),
      if (vorlage != null && quellen != null && automatische != null)
        ?_aehnlichesBand(vorlage, quellen, automatische),
      if (betrag != null && feld != null && centVon(feld) > centVon(betrag))
        Hinweisband(
          typ: StatusTyp.info,
          text: 'Der Betrag ist höher als die Zahlung (${euro(betrag)}).',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    final mitVorlage = _vorlage != null;
    // Beobachtet und nicht einmal gelesen: Nach einer Pause kommt zuerst der
    // alte Stand der Belege.
    final quellen = mitVorlage ? ref.watch(belegquellenProvider) : null;
    final automatische = mitVorlage ? ref.watch(automatischeBelegeProvider) : null;
    final kategorie = _kategorie == null ? null : steuerkategorie(_kategorie!);
    final personen = {
      Belegperson.person1: widget.namen.$1,
      if (widget.mitPerson2 || widget.bisher?.person == Belegperson.person2)
        Belegperson.person2: widget.namen.$2,
      Belegperson.gemeinsam: Belegperson.gemeinsam.bezeichnung,
    };

    return Dialograhmen(
      titel: neu ? 'Beleg erfassen' : 'Beleg bearbeiten',
      formular: _formular,
      onSpeichern: _schreibt ? null : _speichern,
      onLoeschen: neu ? null : _loeschen,
      kinder: [
        if (_herkunftssatz case final satz?) _Satz(satz, abstand: Mass.abstand20),
        Formularzeile(felder: [
          ListenableBuilder(
            listenable: _datum,
            builder: (context, _) => DatumFeld(
              controller: _datum,
              bezeichnung: 'Datum',
              kalenderStart: widget.vorgabeDatum,
              pflicht: true,
              hilfe: _steuerjahrhilfe,
            ),
          ),
          DropdownButtonFormField<Belegperson>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _person,
            decoration: InputDecoration(
              labelText: 'Person',
              helperText:
                  widget.zweiErklaerungen ? 'Gemeinsam: bei beiden je zur Hälfte' : null,
              helperMaxLines: 2,
            ),
            items: [
              for (final MapEntry(key: person, value: name) in personen.entries)
                DropdownMenuItem(
                  value: person,
                  // Das Feld ist schmal: Ein langer Name steht ganz im Tooltip.
                  child: Tooltip(
                    message: name,
                    excludeFromSemantics: true,
                    child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
            ],
            onChanged: (p) => _person = p ?? _person,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _beschreibung,
            autofocus: neu && !mitVorlage,
            decoration: const InputDecoration(labelText: 'Beschreibung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: _pfeil,
            // Aus einer Vorlage fehlt nur noch die Kategorie.
            autofocus: mitVorlage,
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
            decoration: InputDecoration(
              labelText: 'Betrag',
              suffixText: '€',
              helperText: mitVorlage ? 'Zählt nur ein Teil, trag nur den Teil ein.' : null,
              helperMaxLines: 2,
              errorMaxLines: 2,
            ),
            validator: (t) {
              if (zahlZuGross(t)) return zahlZuGrossText;
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 42,90';
              return round(betrag, 2) <= 0 ? 'Betrag muss größer als 0 sein' : null;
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
        ListenableBuilder(
          listenable: Listenable.merge([_datum, _betragFeld]),
          builder: (context, _) {
            final hinweise = _hinweise(quellen, automatische);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, hinweis) in hinweise.indexed)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i < hinweise.length - 1 ? Mass.abstand8 : Mass.abstand20,
                    ),
                    child: hinweis,
                  ),
              ],
            );
          },
        ),
        if (_fehler case final fehler?) _Fehlerzeile(fehler, key: _fehlerstelle),
      ],
    );
  }
}

/// Die Steuerklassen, wie sie gespeichert werden.
const _steuerklassen = ['I', 'II', 'III', 'IV', 'IV mit Faktor', 'V', 'VI'];

/// Dialog für die Werte der Lohnsteuerbescheinigung, die Wege zur Arbeit und
/// was Abgabepflicht und Frist einer Person bestimmt (Figma: „Dialog ·
/// Arbeitslohn“). Fehlt der Lohn noch, lässt sich der des Vorjahres als
/// vorläufiger Lohn übernehmen.
class LohnDialog extends ConsumerStatefulWidget {
  const LohnDialog({
    super.key,
    required this.steuerjahr,
    required this.person,
    required this.name,
    this.bisher,
    this.steuerperson,
    this.vorjahr,
    this.steuerklasseVorjahr,
    this.aufSteuerklasse = false,
  });

  final int steuerjahr;

  /// Rolle der Person: `Person 1` oder `Person 2`.
  final String person;

  /// Anzeigename der Person.
  final String name;

  /// Die gespeicherten Angaben; `null`, solange nichts erfasst ist.
  final SteuerangabenZeile? bisher;

  /// Steuerklasse, Lohnersatz und die beiden Fragen; `null`, solange nichts
  /// erfasst ist.
  final SteuerpersonZeile? steuerperson;

  /// Die Lohnangaben des Jahres davor.
  final SteuerangabenZeile? vorjahr;

  /// Die Steuerklasse des Jahres davor.
  final String? steuerklasseVorjahr;

  /// Öffnet mit dem Fokus auf „Steuerklasse“ statt auf dem Bruttolohn und
  /// holt das Feld ins Bild.
  final bool aufSteuerklasse;

  @override
  ConsumerState<LohnDialog> createState() => _LohnDialogState();
}

/// Lohn und Wege einer gespeicherten Zeile für die Regeln der Übernahme.
Personenangaben _lohnAus(SteuerangabenZeile? z) => Personenangaben(
      bruttolohn: z?.bruttolohn ?? 0,
      lohnsteuer: z?.lohnsteuer ?? 0,
      solidaritaetszuschlag: z?.solidaritaetszuschlag ?? 0,
      kirchensteuer: z?.kirchensteuer ?? 0,
      rvArbeitnehmer: z?.rvArbeitnehmer ?? 0,
      rvArbeitgeber: z?.rvArbeitgeber ?? 0,
      krankenversicherung: z?.krankenversicherung ?? 0,
      pflegeversicherung: z?.pflegeversicherung ?? 0,
      arbeitslosenversicherung: z?.arbeitslosenversicherung ?? 0,
      entfernungKm: z?.entfernungKm ?? 0,
      arbeitstage: z?.arbeitstage ?? 0,
      homeofficeTage: z?.homeofficeTage ?? 0,
      lohnVorlaeufig: z?.vorlaeufig ?? false,
    );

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
  late final _lohnersatz = _betragOderLeer(widget.steuerperson?.lohnersatz);
  late bool _vorlaeufig = widget.bisher?.vorlaeufig ?? false;
  late String? _steuerklasse = widget.steuerperson?.steuerklasse;
  late bool? _mehrereArbeitgeber = widget.steuerperson?.mehrereArbeitgeber;
  late bool? _freibetrag = widget.steuerperson?.freibetrag;

  /// Die neun Beträge der Lohnsteuerbescheinigung.
  late final _lohnfelder = [
    _brutto, _lohnsteuer, _soli, _kirchensteuer, _rvArbeitnehmer, _rvArbeitgeber, _kranken,
    _pflege, _arbeitslosen,
  ];

  late bool _lohnLeer = _ohneEingabe(_lohnfelder);

  /// Die Beträge in den Feldern stammen aus dem Vorjahr.
  bool _uebernommen = false;

  /// Das Kästchen vor der Übernahme.
  bool _vorlaeufigVorher = false;

  /// Was die Übernahme in die Felder der Wege und in die Steuerklasse
  /// geschrieben hat.
  Map<TextEditingController, String> _uebernommeneWege = const {};
  String? _uebernommeneSteuerklasse;

  final _bruttofokus = FocusNode();
  final _steuerklassenfeld = GlobalKey();

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;
  final _fehlerstelle = GlobalKey();

  /// Gespeichert wird auf zwei Stellen gerundet; was dabei 0 wird, zählt nicht.
  static bool _ohneEingabe(List<TextEditingController> felder) =>
      felder.every((c) => switch (zahlAusText(c.text)) {
            final zahl? => round(zahl, 2) == 0,
            null => c.text.trim().isEmpty,
          });

  @override
  void initState() {
    super.initState();
    for (final c in _lohnfelder) {
      c.addListener(_lohnGeaendert);
    }
    if (!widget.aufSteuerklasse) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final feld = _steuerklassenfeld.currentContext;
      if (feld != null) Scrollable.ensureVisible(feld, alignment: 0.5);
    });
  }

  @override
  void dispose() {
    for (final c in [..._lohnfelder, _entfernung, _arbeitstage, _homeoffice, _lohnersatz]) {
      c.dispose();
    }
    _bruttofokus.dispose();
    super.dispose();
  }

  /// Das Angebot aus dem Vorjahr verschwindet mit dem ersten Lohnbetrag und
  /// kommt wieder, sobald alle Felder leer sind. Damit ist auch die Übernahme
  /// zurückgenommen; Wege und Steuerklasse des Vorjahres blieben sonst ohne
  /// Kennzeichen stehen. Was inzwischen geändert ist, bleibt.
  void _lohnGeaendert() {
    final leer = _ohneEingabe(_lohnfelder);
    if (leer == _lohnLeer) return;
    setState(() {
      _lohnLeer = leer;
      if (leer && _uebernommen) {
        _uebernommen = false;
        _vorlaeufig = _vorlaeufigVorher;
        for (final MapEntry(key: feld, value: text) in _uebernommeneWege.entries) {
          if (feld.text == text) feld.clear();
        }
        if (_steuerklasse == _uebernommeneSteuerklasse) _steuerklasse = null;
      }
    });
  }

  void _uebernehmen() {
    final v = widget.vorjahr!;
    final wege = [_entfernung, _arbeitstage, _homeoffice];
    // Ein getippter Weg zählt wie ein gespeicherter: Beides bleibt stehen.
    final mitWegen = wegeUebernehmbar(_lohnAus(widget.bisher)) && _ohneEingabe(wege);
    String text(double betrag) => betrag == 0 ? '' : zahlText(betrag);
    setState(() {
      _vorlaeufigVorher = _vorlaeufig;
      for (final (feld, betrag) in [
        (_brutto, v.bruttolohn),
        (_lohnsteuer, v.lohnsteuer),
        (_soli, v.solidaritaetszuschlag),
        (_kirchensteuer, v.kirchensteuer),
        (_rvArbeitnehmer, v.rvArbeitnehmer),
        (_rvArbeitgeber, v.rvArbeitgeber),
        (_kranken, v.krankenversicherung),
        (_pflege, v.pflegeversicherung),
        (_arbeitslosen, v.arbeitslosenversicherung),
      ]) {
        feld.text = text(betrag);
      }
      if (mitWegen) {
        _entfernung.text = v.entfernungKm == 0 ? '' : zahlKurz(v.entfernungKm);
        _arbeitstage.text = v.arbeitstage == 0 ? '' : '${v.arbeitstage}';
        _homeoffice.text = v.homeofficeTage == 0 ? '' : '${v.homeofficeTage}';
      }
      _uebernommeneWege = {
        if (mitWegen)
          for (final feld in wege) feld: feld.text,
      };
      _uebernommeneSteuerklasse = _steuerklasse == null ? widget.steuerklasseVorjahr : null;
      _steuerklasse ??= _uebernommeneSteuerklasse;
      _vorlaeufig = true;
      _uebernommen = true;
    });
    // Der Knopf, der den Fokus hatte, ist weg.
    _bruttofokus.requestFocus();
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    try {
      await ref.read(steuerRepositoryProvider).speichereLohn(
            angaben: SteuerangabenCompanion(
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
              entfernungKm: Value(_gerundet(_entfernung)),
              arbeitstage: Value(int.tryParse(_arbeitstage.text.trim()) ?? 0),
              homeofficeTage: Value(int.tryParse(_homeoffice.text.trim()) ?? 0),
              // Ohne einen Lohnbetrag gibt es nichts Vorläufiges.
              vorlaeufig: Value(_vorlaeufig && !_ohneEingabe(_lohnfelder)),
            ),
            steuerklasse: _steuerklasse,
            lohnersatz: zahlAusText(_lohnersatz.text),
            mehrereArbeitgeber: _mehrereArbeitgeber,
            freibetrag: _freibetrag,
          );
    } catch (fehler) {
      if (!mounted) return;
      setState(
        () => _fehler = 'Die Angaben ließen sich nicht speichern. (${fehlerKurz(fehler)})',
      );
      postenfehlerInsBild(_fehlerstelle);
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Das Band zum Lohn des Vorjahres; `null`, wenn es dazu nichts zu sagen gibt.
  Widget? _vorjahresband() {
    final (jahr, davor) = (widget.steuerjahr, widget.steuerjahr - 1);
    if (_uebernommen) {
      if (!_vorlaeufig) return null;
      return _Band(
        StatusTyp.neutral,
        'Werte aus $davor übernommen. Mit „Speichern“ rechnet die App vorläufig damit.',
      );
    }
    final vorjahr = _lohnAus(widget.vorjahr);
    if (vorjahr.bruttolohn <= 0 || !_lohnLeer || !ohneLohnbetraege(_lohnAus(widget.bisher))) {
      return null;
    }
    final leer = 'Für $jahr ist noch kein Lohn eingetragen.';
    return lohnUebernehmbar(jahr: _lohnAus(widget.bisher), vorjahr: vorjahr)
        ? _Band(
            StatusTyp.neutral,
            leer,
            aktion: 'Werte aus $davor übernehmen',
            onAktion: _uebernehmen,
          )
        : _Band(
            StatusTyp.neutral,
            '$leer Die Werte aus $davor sind selbst noch vorläufig und lassen sich nicht '
            'übernehmen.',
          );
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: 'Arbeitslohn ${widget.name} ${widget.steuerjahr}',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichern,
      kinder: [
        const Dialoghinweis(
          'Werte der Lohnsteuerbescheinigung – die Zeilennummern stehen auf dem Ausdruck. '
          'Leere Felder zählen als 0.',
        ),
        ?_vorjahresband(),
        Formularzeile(
          // Verschwindet das Band darüber, behalten die Felder ihren Zustand.
          key: const ValueKey('lohn'),
          felder: [
            _betragsfeld(
              _brutto,
              'Bruttoarbeitslohn (Zeile 3)',
              autofocus: !widget.aufSteuerklasse,
              fokus: _bruttofokus,
              oben: true,
            ),
            _betragsfeld(_lohnsteuer, 'Lohnsteuer (Zeile 4)', oben: true),
          ],
        ),
        Formularzeile(key: const ValueKey('soli'), felder: [
          _betragsfeld(_soli, 'Solidaritätszuschlag (Zeile 5)', oben: true),
          _betragsfeld(_kirchensteuer, 'Kirchensteuer (Zeile 6/7)', oben: true),
        ]),
        Formularzeile(key: const ValueKey('rente'), felder: [
          _betragsfeld(_rvArbeitnehmer, 'Rentenversicherung AN (Zeile 23)', oben: true),
          _betragsfeld(_rvArbeitgeber, 'Rentenversicherung AG (Zeile 22)', oben: true),
        ]),
        Formularzeile(key: const ValueKey('kranken'), felder: [
          _betragsfeld(_kranken, 'Krankenversicherung AN (Zeile 25)', oben: true),
          _betragsfeld(_pflege, 'Pflegeversicherung AN (Zeile 26)', oben: true),
        ]),
        Formularzeile(key: const ValueKey('arbeitslosen'), felder: [
          _betragsfeld(_arbeitslosen, 'Arbeitslosenversicherung AN (Zeile 27)', oben: true),
          _betragsfeld(
            _entfernung,
            'Entfernung zur Arbeit',
            einheit: 'km',
            hilfe: 'einfache Strecke',
            oben: true,
          ),
        ]),
        Formularzeile(key: const ValueKey('tage'), felder: [
          _ganzzahlfeld(_arbeitstage, 'Arbeitstage vor Ort', hoechstens: _maxTage, oben: true),
          _ganzzahlfeld(
            _homeoffice,
            'Homeoffice-Tage',
            hoechstens: _maxTage,
            hilfe: 'nicht an denselben Tagen wie Fahrten',
            oben: true,
          ),
        ]),
        Transform.translate(
          offset: const Offset(-_kaestchenrand, 0),
          child: CheckboxListTile(
            value: _vorlaeufig,
            onChanged: (w) => setState(() => _vorlaeufig = w ?? false),
            title: Text(
              'Vorläufig, bis die Lohnsteuerbescheinigung da ist',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppFarben.textPrimaer),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: 5,
            minLeadingWidth: 0,
            minTileHeight: 32,
            minVerticalPadding: 0,
            visualDensity: VisualDensity.compact,
            dense: true,
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(left: _kaestcheneinzug),
          child: _Absatz(
            'Nimm es weg, sobald die Werte der Bescheinigung eingetragen sind.',
            abstand: Mass.abstand20,
          ),
        ),
        const _Satz('Für Abgabepflicht und Frist', betont: true, abstand: Mass.abstand16),
        Formularzeile(key: const ValueKey('steuerklasse'), felder: [
          DropdownButtonFormField<String?>(
            key: _steuerklassenfeld,
            isExpanded: true,
            icon: _pfeil,
            autofocus: widget.aufSteuerklasse,
            initialValue: _steuerklasse,
            decoration: const InputDecoration(labelText: 'Steuerklasse'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Nicht angegeben')),
              for (final k in {..._steuerklassen, ?_steuerklasse})
                DropdownMenuItem(value: k, child: Text(k, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (k) => setState(() => _steuerklasse = k),
          ),
          _betragsfeld(
            _lohnersatz,
            'Lohnersatzleistungen im Jahr',
            hilfe: '0 heißt keine',
            oben: true,
          ),
        ]),
        const _Absatz(
          'Hat die Steuerklasse gewechselt, wähle V, VI oder IV mit Faktor, wenn sie auch nur '
          'einen Monat galt.',
        ),
        const _Absatz(
          'Lohnersatzleistungen sind zum Beispiel Eltern-, Kranken-, Kurzarbeiter- oder '
          'Arbeitslosengeld. Sie sind steuerfrei, erhöhen aber den Steuersatz auf dein übriges '
          'Einkommen. Die App nutzt den Betrag nur für Abgabepflicht und Frist; deine '
          'tatsächliche Steuer fällt meist höher aus als geschätzt. Den Betrag nennt das '
          'Schreiben der Stelle, die gezahlt hat; Kurzarbeitergeld steht in der '
          'Lohnsteuerbescheinigung.',
          abstand: Mass.abstand20,
        ),
        _jaNeinOffen(
          'Mehrere Arbeitgeber gleichzeitig?',
          _mehrereArbeitgeber,
          (w) => _mehrereArbeitgeber = w,
        ),
        const SizedBox(height: Mass.abstand12),
        const _Absatz(
          'Mehrere Arbeitgeber: nur zur selben Zeit, meist mit Steuerklasse VI. Ein Wechsel '
          'nacheinander zählt nicht.',
          abstand: Mass.abstand20,
        ),
        _jaNeinOffen(
          'Freibetrag beim Lohnsteuerabzug eingetragen?',
          _freibetrag,
          (w) => _freibetrag = w,
        ),
        const SizedBox(height: Mass.abstand12),
        const _Absatz(
          'Freibetrag: vom Finanzamt auf deinen Antrag eingetragen, zum Beispiel für '
          'Fahrtkosten. Die Zahl der Kinderfreibeträge und der Pauschbetrag wegen Behinderung '
          'zählen nicht.',
          abstand: Mass.abstand20,
        ),
        if (_fehler case final fehler?) _Fehlerzeile(fehler, key: _fehlerstelle),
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

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;
  final _fehlerstelle = GlobalKey();

  @override
  void dispose() {
    for (final c in [_beginn, _gesetzlich, _betriebsrente, _privat, _freibetrag, _ertragsanteil]) {
      c.dispose();
    }
    super.dispose();
  }

  void _melde(String fehler) {
    if (!mounted) return;
    setState(() {
      _speichert = false;
      _fehler = fehler;
    });
    postenfehlerInsBild(_fehlerstelle);
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    setState(() => _speichert = true);
    final freibetrag = zahlAusText(_freibetrag.text);
    try {
      await ref.read(steuerRepositoryProvider).speichereRentenangaben(RentenangabenCompanion(
            person: Value(widget.person),
            rentenbeginn: Value(datumAusFeld(ref, _beginn.text)),
            gesetzlicheRente: Value(_zahl(_gesetzlich)),
            betriebsrente: Value(_zahl(_betriebsrente)),
            privateRente: Value(_zahl(_privat)),
            // Ohne Bescheid schätzt die App den Freibetrag aus dem Besteuerungsanteil.
            rentenfreibetrag: Value(freibetrag == null || freibetrag == 0 ? null : freibetrag),
            ertragsanteil: Value(_zahl(_ertragsanteil) / 100),
          ));
    } catch (fehler) {
      return _melde('Das ließ sich nicht speichern. (${fehlerKurz(fehler)})');
    }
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
        if (_fehler case final fehler?) _Fehlerzeile(fehler, key: _fehlerstelle),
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

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;
  final _fehlerstelle = GlobalKey();

  @override
  void dispose() {
    for (final c in [_ab, _gesetzlich, _betriebsrente, _privat]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Die Monatsrenten, die ohne diese Anpassung im gewählten Monat gelten.
  Rentenbetraege? get _bisher {
    final tag = datumAusFeld(ref, _ab.text);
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

  void _melde(String fehler) {
    if (!mounted) return;
    setState(() {
      _speichert = false;
      _fehler = fehler;
    });
    postenfehlerInsBild(_fehlerstelle);
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    setState(() => _speichert = true);
    try {
      await ref.read(steuerRepositoryProvider).speichereRentenanpassung(
            person: widget.person,
            gueltigAb: datumAusFeld(ref, _ab.text)!,
            gesetzlicheRente: _zahl(_gesetzlich),
            betriebsrente: _zahl(_betriebsrente),
            privateRente: _zahl(_privat),
            bisherAb: widget.bisher?.gueltigAb,
          );
    } catch (fehler) {
      return _melde('Das ließ sich nicht speichern. (${fehlerKurz(fehler)})');
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    if (_fehler != null) setState(() => _fehler = null);
    final bisher = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Rentenanpassung löschen?',
      'Die Anpassung für ${widget.name} ab ${datumText(bisher.gueltigAb)} wird gelöscht. '
          'Ab diesem Monat gelten dann wieder die Beträge davor.',
    );
    if (!bestaetigt || !mounted) return;
    setState(() => _speichert = true);
    try {
      await ref
          .read(steuerRepositoryProvider)
          .loescheRentenanpassung(widget.person, bisher.gueltigAb);
    } catch (fehler) {
      return _melde('Das ließ sich nicht löschen. (${fehlerKurz(fehler)})');
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    // „bisher“ liest ein Datum ohne Jahr im Jahr des Stichtags.
    ref.watch(stichtagProvider);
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
        if (_fehler case final fehler?) _Fehlerzeile(fehler, key: _fehlerstelle),
      ],
    );
  }
}

/// Warum sich die Art der Erklärung eines Jahres nicht ändern lässt.
enum Formsperre {
  keine,

  /// Eine Erklärung ist abgegeben.
  abgabe,

  /// Der Termin ist in der Terminliste abgehakt.
  alterHaken,
  bescheidMitAbgabe,
  bescheidOhneAbgabe,
  keineErklaerung,
}

/// Der Grund, den der Nutzer als ersten aus dem Weg räumt: ein Bescheid vor
/// der Abgabe, die er voraussetzt. Ist er weg, nennt derselbe Aufruf den
/// nächsten. Ein Stand allein aus dem Jahresabschluss sperrt nicht.
Formsperre formsperre(Iterable<Erklaerungslage> lagen) {
  final zeilen = [for (final l in lagen) ?l.zeile];
  final bescheide = zeilen.where((z) => z.bescheidVom != null);
  if (bescheide.any((z) => z.abgegebenAm != null)) return Formsperre.bescheidMitAbgabe;
  if (bescheide.isNotEmpty) return Formsperre.bescheidOhneAbgabe;
  if (lagen.any((l) => l.alterHaken != null)) return Formsperre.alterHaken;
  if (zeilen.any((z) => z.abgegebenAm != null)) return Formsperre.abgabe;
  if (zeilen.any((z) => z.keineErklaerungAm != null)) return Formsperre.keineErklaerung;
  return Formsperre.keine;
}

/// Der Grund und was zu tun ist, um die Art der Erklärung doch zu ändern.
String? _sperrtext(Formsperre sperre, int jahr) {
  final karte = 'in der Karte „Steuererklärung $jahr“';
  const aendern = 'Um die Art der Erklärung zu ändern,';
  // Für frühere Jahre nimmt die Karte keine Abgabe zurück. Eine Zeile dafür
  // entsteht dort nur aus dem Haken und steht weiter unter „Erledigt“.
  final frueher = jahr < ersterSteuerjahrMitTerminen;
  const haken = 'den Haken unter Termine › Erledigt';
  final abgabe = frueher ? haken : 'die Abgabe $karte';
  return switch (sperre) {
    Formsperre.keine => null,
    Formsperre.abgabe =>
      'Für $jahr ist eine Erklärung abgegeben. $aendern nimm zuerst $abgabe zurück.',
    Formsperre.alterHaken => 'Die Steuererklärung $jahr ist in der Terminliste abgehakt. $aendern '
        'nimm zuerst $abgabe zurück.',
    Formsperre.bescheidMitAbgabe when frueher => 'Für $jahr ist ein Bescheid eingetragen. '
        '$aendern entferne zuerst den Bescheid $karte und nimm dann $haken zurück.',
    Formsperre.bescheidMitAbgabe => 'Für $jahr ist ein Bescheid eingetragen. $aendern entferne '
        'zuerst den Bescheid und nimm dann die Abgabe zurück – beides $karte.',
    Formsperre.bescheidOhneAbgabe =>
      'Für $jahr ist ein Bescheid eingetragen. $aendern entferne ihn zuerst $karte.',
    Formsperre.keineErklaerung => 'Für $jahr ist „Keine Erklärung“ festgelegt. $aendern nimm das '
        'zuerst $karte zurück.',
  };
}

String _formtext(Steuerform form) => switch (form) {
      Steuerform.zusammen => 'Verheiratet oder verpartnert – eine gemeinsame Erklärung',
      Steuerform.einzeln => 'Verheiratet oder verpartnert – jede Person eine eigene',
      Steuerform.unverheiratet => 'Nicht verheiratet – jede Person eine eigene Erklärung',
      Steuerform.allein => 'Eine Person – eine Erklärung',
    };

String _formhilfe(Steuerform form) => switch (form) {
      Steuerform.zusammen ||
      Steuerform.einzeln =>
        'Entschieden wird das erst in der Steuererklärung selbst; hier legst du fest, womit die '
            'App rechnet.',
      Steuerform.unverheiratet => 'Gemeinsame Belege teilt die App je zur Hälfte – eine Annahme.',
      Steuerform.allein => 'Angaben der zweiten Person zählen in der Steuerschätzung nicht.',
    };

/// Dialog für die Angaben des Haushalts (Figma: „Dialog · Haushalt“): Art der
/// Erklärung, Kinder und Kapitalerträge. Was gilt, gilt ab jetzt für alle
/// Jahre ohne festgehaltene Angaben oder nur für dieses Steuerjahr.
class HaushaltDialog extends ConsumerStatefulWidget {
  const HaushaltDialog({
    super.key,
    required this.steuerjahr,
    required this.stand,
    required this.namen,
    required this.person2Benutzt,
    required this.sperre,
    required this.steuerpersonen,
    required this.kapitalertraegeEigene,
    required this.kapitalertraegeAusEinnahmen,
    required this.kapitalertragsteuer,
  });

  final int steuerjahr;

  /// Was für das Jahr gilt und ob es festgehalten oder angenommen ist.
  final Jahresstand stand;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;

  /// Ob über Person 2 etwas bekannt ist.
  final bool person2Benutzt;

  /// Warum die Art der Erklärung feststeht.
  final Formsperre sperre;

  /// Die Zeilen mit den eigenen Kapitalbeträgen; `null`, solange für die Person
  /// nichts erfasst ist.
  final (SteuerpersonZeile?, SteuerpersonZeile?) steuerpersonen;

  /// Von Hand eingetragene Kapitalerträge; `null`: es zählen die Einnahmen.
  final double? kapitalertraegeEigene;
  final double kapitalertraegeAusEinnahmen;
  final double kapitalertragsteuer;

  @override
  ConsumerState<HaushaltDialog> createState() => _HaushaltDialogState();
}

class _HaushaltDialogState extends ConsumerState<HaushaltDialog> {
  final _formular = GlobalKey<FormState>();
  late final Jahresangaben _bisher = widget.stand.angaben;
  late Steuerform _form = _bisher.form;
  late String _status1 = _bisher.status1;
  late String _status2 = _bisher.status2;
  late bool _kirche1 = _bisher.kirche1;
  late bool _kirche2 = _bisher.kirche2;
  late final _kinder = TextEditingController(text: '${_bisher.kinder}');
  late final _ertraege = _betragOderLeer(widget.kapitalertraegeEigene);
  late final _steuer = _betragOderLeer(widget.kapitalertragsteuer);
  late final _ertraege1 = _betragOderLeer(widget.steuerpersonen.$1?.kapitalertraege);
  late final _steuer1 = _betragOderLeer(widget.steuerpersonen.$1?.kapitalertragsteuer);
  late final _ertraege2 = _betragOderLeer(widget.steuerpersonen.$2?.kapitalertraege);
  late final _steuer2 = _betragOderLeer(widget.steuerpersonen.$2?.kapitalertragsteuer);

  /// „Gilt“ steht auf „Nur für …“. Eine angenommene Form wird für alle Jahre
  /// bestätigt, ein vergangenes Jahr mit bekannter Form nur für sich geändert.
  late bool _nurDiesesJahr = !widget.stand.formAngenommen &&
      widget.steuerjahr < ref.read(stichtagProvider).year;

  /// „Gilt“ hat der Nutzer selbst gestellt.
  bool _giltGewaehlt = false;

  /// Jeder Eintrag zur Erklärung beim Öffnen war eine Abgabe. Auch ein Bescheid und
  /// „keine Erklärung“ halten die Angaben fest; was davon es war, steht dort nicht.
  late final bool _nurAbgaben = () {
    final eintraege = [
      for (final z in ref.read(steuererklaerungenProvider).value ?? const <SteuererklaerungZeile>[])
        if (z.steuerjahr == widget.steuerjahr &&
            (z.abgegebenAm ?? z.keineErklaerungAm ?? z.bescheidVom) != null)
          z,
    ];
    return eintraege.isNotEmpty && eintraege.every((z) => z.abgegebenAm != null);
  }();

  /// Der Knopf zum Lösen hat die Hauptaktion des Rahmens ausgelöst.
  bool _loesenGewaehlt = false;

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;
  final _fehlerstelle = GlobalKey();

  late final _kapitalfelder = [_ertraege, _steuer, _ertraege1, _steuer1, _ertraege2, _steuer2];

  bool get _festgehalten => widget.stand.herkunft != null;
  bool get _gesperrt => widget.sperre != Formsperre.keine;

  /// „Gilt“ steht nur zur Wahl, solange beides möglich ist.
  bool get _mitGilt => !_festgehalten && !_gesperrt;
  bool get _nurFuerJahr => !_mitGilt || _nurDiesesJahr;

  @override
  void dispose() {
    for (final c in [_kinder, ..._kapitalfelder]) {
      c.dispose();
    }
    super.dispose();
  }

  void _melde(String fehler) {
    if (!mounted) return;
    setState(() => _fehler = fehler);
    postenfehlerInsBild(_fehlerstelle);
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    final jahr = widget.steuerjahr;
    final ({String? meldung})? geschrieben;
    try {
      geschrieben = await _pruefenUndSchreiben();
    } on FormGesperrt {
      return _meldeEintrag();
    } on JahrSchonFestgehalten {
      return _melde(
        'Für $jahr sind die Angaben inzwischen festgehalten. Gespeichert wurde nichts. Öffne den '
        'Dialog bitte noch einmal.',
      );
    } catch (fehler) {
      return _melde('Die Angaben ließen sich nicht speichern. (${fehlerKurz(fehler)})');
    }
    if (geschrieben != null) _schliessen(geschrieben.meldung);
  }

  void _meldeEintrag() => _melde(
        'Für ${widget.steuerjahr} gibt es inzwischen einen Eintrag zur Erklärung. Die Art der '
        'Erklärung ist deshalb gesperrt. Gespeichert wurde nichts. Öffne den Dialog bitte noch '
        'einmal.',
      );

  /// Der Stand von jetzt; `null`, wenn er sich nicht lesen lässt – das steht
  /// dann schon im Dialog.
  Future<Jahresangabenquellen?> _frischeQuellen() async {
    try {
      return await jahresangabenquellenLesen(ref);
    } catch (_) {
      _melde(
        'Die Steuerjahre ließen sich nicht lesen. Gespeichert wurde nichts. Bitte noch einmal '
        'speichern.',
      );
      return null;
    }
  }

  /// Schreibt die Angaben und gibt zurück, was danach zu melden ist; `null`,
  /// wenn nichts geschrieben wurde und der Dialog offen bleibt.
  Future<({String? meldung})?> _pruefenUndSchreiben() async {
    final jahr = widget.steuerjahr;
    final stichtag = ref.read(stichtagProvider);
    final quellen = await _frischeQuellen();
    if (quellen == null || !mounted) return null;

    // Der Dialog zeigt den Stand vom Öffnen; geschrieben wird nach dem von jetzt.
    final gesperrt = quellen.jahreMitStand.contains(jahr);
    if (_mitGilt) {
      if (gesperrt) throw FormGesperrt(jahr);
      if (quellen.stand(jahr).herkunft != null) throw JahrSchonFestgehalten(jahr);
    }

    final repo = ref.read(steuerRepositoryProvider);
    final kinder = int.tryParse(_kinder.text.trim()) ?? 0;
    final ertraege = zahlAusText(_ertraege.text);
    final steuer = _zahl(_steuer);
    final jePerson = _form.zweiErklaerungen
        ? {
            steuerPerson1: (
              ertraege: zahlAusText(_ertraege1.text),
              steuer: zahlAusText(_steuer1.text),
            ),
            steuerPerson2: (
              ertraege: zahlAusText(_ertraege2.text),
              steuer: zahlAusText(_steuer2.text),
            ),
          }
        : null;
    // Eine Annahme bestätigt „Speichern“ nur, wenn das Band dazu im Dialog
    // stand; bei gesperrter Form steht dort der Grund der Sperre.
    final angenommen = widget.stand.formAngenommen && !_gesperrt;
    // Die Felder der zweiten Person sind dann ausgeblendet.
    final ohneZweite = _form == Steuerform.allein;

    if (_nurFuerJahr) {
      final angaben = Jahresangaben(
        form: _form,
        kinder: kinder,
        status1: _status1,
        status2: ohneZweite ? _bisher.status2 : _status2,
        kirche1: _kirche1,
        kirche2: ohneZweite ? _bisher.kirche2 : _kirche2,
      );
      if (_festgehalten || angenommen || _giltGewaehlt || !angaben.gleicheWerte(_bisher)) {
        await repo.speichereHaushaltNurFuer(
          steuerjahr: jahr,
          angaben: angaben,
          kapitalertraege: ertraege,
          kapitalertragsteuer: steuer,
          kapitalJePerson: jePerson,
          formGesperrt: _gesperrt || gesperrt,
          bisherigeForm: _bisher.form,
          am: stichtag,
        );
      } else {
        // Nur die Kapitalbeträge: Dafür wird das Jahr nicht festgehalten. Die
        // Kinderzahl der Einstellungen bleibt, wie sie jetzt ist.
        await repo.speichereHaushaltAbJetzt(
          steuerjahr: jahr,
          form: null,
          kinder: quellen.stand(jahr).angaben.kinder,
          kapitalertraege: ertraege,
          kapitalertragsteuer: steuer,
          kapitalJePerson: jePerson,
          am: stichtag,
        );
      }
      return (meldung: null);
    }

    final form = angenommen || _form != _bisher.form ? _form : null;
    final keineErklaerung =
        jahreOhneErklaerung(ref.read(steuererklaerungenProvider).requireValue);
    final auftraege = await jahresangabenRueckfrage(
      context,
      jahre: quellen.betroffen(
        laufendesJahr: stichtag.year,
        form: form,
        kinder: kinder,
        ohneJahr: jahr,
      ),
      laufendesJahr: stichtag.year,
      namen: widget.namen,
      keineErklaerung: keineErklaerung,
    );
    if (auftraege == null) return null;
    await repo.speichereHaushaltAbJetzt(
      steuerjahr: jahr,
      form: form,
      kinder: kinder,
      kapitalertraege: ertraege,
      kapitalertragsteuer: steuer,
      kapitalJePerson: jePerson,
      festhalten: auftraege,
      am: stichtag,
    );
    return (meldung: festgehaltenMeldung(auftraege, keineErklaerung: keineErklaerung));
  }

  void _schliessen(String? meldung) {
    if (!mounted) return;
    final melder = ScaffoldMessenger.of(context);
    schliesseDialog(context);
    if (meldung == null) return;
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(meldung)));
  }

  Future<void> _hauptaktion() => _loesenGewaehlt ? _loesen() : _speichern();

  /// Löst über die Sperre des Rahmens: Solange das Lösen oder „Speichern“
  /// läuft, wirkt keins von beiden ein zweites Mal, und der Dialog schließt
  /// nicht – sonst träfe das Schließen danach die Seite dahinter.
  void _loesenAusloesen(BuildContext context) {
    _loesenGewaehlt = true;
    Dialograhmen.speichernAusloesen(context);
    _loesenGewaehlt = false;
  }

  /// Das Jahr folgt wieder den Einstellungen; was im Dialog geändert ist, wird
  /// verworfen.
  Future<void> _loesen() async {
    final jahr = widget.steuerjahr;
    final bestaetigt = await rueckfrage(
      context,
      titel: 'Angaben für $jahr lösen?',
      text: '$jahr rechnet danach wieder mit den Angaben aus Einstellungen und Personen. Ändern '
          'sie sich, ändert sich auch $jahr.',
      bestaetigen: 'Lösen',
      gefuellt: true,
    );
    if (!bestaetigt || !mounted) return;
    if (_fehler != null) setState(() => _fehler = null);
    // Mit dem Stand einer Erklärung gehören die Angaben zu ihr.
    final quellen = await _frischeQuellen();
    if (quellen == null || !mounted) return;
    if (quellen.jahreMitStand.contains(jahr)) return _meldeEintrag();
    try {
      await ref.read(steuerRepositoryProvider).loeseAngaben(jahr);
    } on AngabenGebunden {
      return _meldeEintrag();
    } catch (fehler) {
      return _melde('Die Angaben ließen sich nicht speichern. (${fehlerKurz(fehler)})');
    }
    _schliessen('$jahr rechnet wieder wie in den Einstellungen.');
  }

  /// Was für das Jahr gilt, bei von Hand festgehaltenen Angaben mit dem Knopf
  /// zum Lösen.
  Widget _statuszeile() {
    final (:angaben, :formAngenommen, :herkunft, :festgehaltenAm) = widget.stand;
    final jahr = widget.steuerjahr;
    if (herkunft == null || festgehaltenAm == null) {
      return const Dialoghinweis('Es gelten die Angaben aus Einstellungen und Personen.');
    }
    final am = 'festgehalten am ${datumText(festgehaltenAm)}. Änderungen gelten nur für dieses '
        'Jahr.';
    final text = herkunft == herkunftAbgabe && _nurAbgaben
        ? 'Mit der Abgabe für $jahr $am'
        : 'Für $jahr $am';
    if (herkunft == herkunftAbgabe || _gesperrt) return Dialoghinweis(text);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Dialoghinweis(text)),
        const SizedBox(width: Mass.abstand16),
        Builder(
          builder: (context) => TextButton(
            onPressed: () => _loesenAusloesen(context),
            child: const Text('Wieder wie in den Einstellungen'),
          ),
        ),
      ],
    );
  }

  Widget? _band() {
    if (_sperrtext(widget.sperre, widget.steuerjahr) case final grund?) {
      return _Band(StatusTyp.neutral, grund);
    }
    if (widget.stand.formAngenommen && _form == _bisher.form) {
      return const _Band(
        StatusTyp.info,
        'Die App nimmt das an, weil hier noch nichts gewählt ist. Stimmt es, genügt „Speichern“.',
      );
    }
    if (_form == Steuerform.zusammen && !widget.person2Benutzt) {
      return _Band(
        StatusTyp.info,
        'Gerechnet wird wie bei Verheirateten. Lebst du allein, wähle '
        '„${_formtext(Steuerform.allein)}“.',
      );
    }
    return null;
  }

  Widget _statusfeld(String name, String wert, ValueChanged<String> onChanged) {
    final liste =
        ref.watch(listenwerteProvider(Listen.personenstatus)).value ?? const <String>[];
    final bezeichnung = 'Status $name';
    return _Namensfeld(
      bezeichnung,
      DropdownButtonFormField<String>(
        isExpanded: true,
        icon: _pfeil,
        initialValue: wert,
        decoration: InputDecoration(labelText: bezeichnung),
        items: [
          for (final s in {...liste, wert})
            DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (s) => onChanged(s ?? wert),
      ),
    );
  }

  Widget _kirchenfeld(String name, bool wert, ValueChanged<bool> onChanged) =>
      _Namensfeld('Kirchensteuer $name', _jaNein('Kirchensteuer $name', wert, onChanged));

  Widget _kapitalfeld(TextEditingController feld, String bezeichnung, String hilfe) =>
      _Namensfeld(bezeichnung, _betragsfeld(feld, bezeichnung, hilfe: hilfe, oben: true));

  /// Der Betrag im Feld; `null`, solange dort nichts steht, was das Feld annimmt.
  static double? _lesbar(TextEditingController c) =>
      _zahlPruefen(c.text) == null ? zahlAusText(c.text) : null;

  /// Kapitalerträge und einbehaltene Steuer je Person, so aufgeteilt wie in der
  /// Schätzung; die Hilfen rechnen mit jeder Eingabe neu.
  List<Widget> _kapitalJePerson() {
    final (name1, name2) = widget.namen;
    final ertraege = _lesbar(_ertraege) ?? widget.kapitalertraegeAusEinnahmen;
    final steuer = _lesbar(_steuer) ?? 0;

    /// Was für die Person zählte, bliebe ihr Feld leer.
    String hilfe(double haushalt, TextEditingController andere, {required bool erste}) {
      final eigen = _lesbar(andere);
      final (teil1, teil2) = kapitalAufteilen(
        haushalt: haushalt,
        person1: erste ? null : eigen,
        person2: erste ? eigen : null,
      );
      return 'leer = ${euro(erste ? teil1 : teil2)} (${eigen == null ? 'Hälfte' : 'Rest'})';
    }

    String? abweichung(
      String was,
      double haushalt,
      TextEditingController feld1,
      TextEditingController feld2,
    ) {
      final (eigen1, eigen2) = (_lesbar(feld1), _lesbar(feld2));
      if (eigen1 == null && eigen2 == null) return null;
      final (teil1, teil2) =
          kapitalAufteilen(haushalt: haushalt, person1: eigen1, person2: eigen2);
      final summe = round(teil1 + teil2, 2);
      return summe == round(haushalt, 2)
          ? null
          : 'Zusammen zählen so ${euro(summe)} $was, im Haushalt sind es ${euro(haushalt)}.';
    }

    return [
      const _Satz('Kapitalerträge je Person', betont: true, abstand: Mass.abstand16),
      for (final (name, ertraegeFeld, steuerFeld, ertraegeAndere, steuerAndere, erste) in [
        (name1, _ertraege1, _steuer1, _ertraege2, _steuer2, true),
        (name2, _ertraege2, _steuer2, _ertraege1, _steuer1, false),
      ])
        Formularzeile(felder: [
          _kapitalfeld(
            ertraegeFeld,
            'Kapitalerträge $name',
            hilfe(ertraege, ertraegeAndere, erste: erste),
          ),
          _kapitalfeld(
            steuerFeld,
            'Kapitalertragsteuer $name',
            hilfe(steuer, steuerAndere, erste: erste),
          ),
        ]),
      const _Absatz(
        'Erträge aus gemeinsamen Konten teilt die App hälftig. Gehört euch das Geld in einem '
        'anderen Verhältnis, trag die Beträge je Person ein.',
        abstand: Mass.abstand20,
      ),
      for (final satz in [
        abweichung('Kapitalerträge', ertraege, _ertraege1, _ertraege2),
        abweichung('Kapitalertragsteuer', steuer, _steuer1, _steuer2),
      ])
        if (satz != null) _Satz(satz),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final jahr = widget.steuerjahr;
    final (name1, name2) = widget.namen;
    return Dialograhmen(
      titel: 'Haushalt $jahr',
      formular: _formular,
      breite: 608,
      onSpeichern: _hauptaktion,
      kinder: [
        _statuszeile(),
        ?_band(),
        Formularzeile(
          // Das Band darüber kommt und geht; die Auswahl behält ihren Fokus.
          key: const ValueKey('form'),
          felder: [
            DropdownButtonFormField<Steuerform>(
              isExpanded: true,
              icon: _pfeil,
              autofocus: !_gesperrt,
              initialValue: _form,
              decoration: InputDecoration(
                labelText: 'Art der Erklärung',
                helperText: _formhilfe(_form),
                helperMaxLines: 2,
                enabled: !_gesperrt,
              ),
              items: [
                for (final f in Steuerform.values)
                  DropdownMenuItem(
                    value: f,
                    child: Text(_formtext(f), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _gesperrt ? null : (f) => setState(() => _form = f ?? _form),
            ),
          ],
        ),
        Formularzeile(key: const ValueKey('kinder'), felder: [
          _ganzzahlfeld(
            _kinder,
            'Kinder mit Kindergeld',
            hoechstens: _maxKinder,
            autofocus: _gesperrt,
            oben: true,
          ),
          if (_mitGilt)
            DropdownButtonFormField<bool>(
              isExpanded: true,
              icon: _pfeil,
              initialValue: _nurDiesesJahr,
              decoration: InputDecoration(
                labelText: 'Gilt',
                helperText: _nurDiesesJahr
                    ? 'hält die Angaben für $jahr fest'
                    : 'für alle nicht festgehaltenen Jahre',
                helperMaxLines: 2,
              ),
              items: [
                const DropdownMenuItem(value: false, child: Text('Ab jetzt')),
                DropdownMenuItem(value: true, child: Text('Nur für $jahr')),
              ],
              onChanged: (nur) => setState(() {
                _nurDiesesJahr = nur ?? _nurDiesesJahr;
                _giltGewaehlt = true;
              }),
            )
          else
            const SizedBox.shrink(),
        ]),
        if (_nurFuerJahr) ...[
          Formularzeile(key: const ValueKey('person1'), felder: [
            _statusfeld(name1, _status1, (s) => _status1 = s),
            _kirchenfeld(name1, _kirche1, (w) => _kirche1 = w),
          ]),
          if (_form != Steuerform.allein)
            Formularzeile(key: const ValueKey('person2'), felder: [
              _statusfeld(name2, _status2, (s) => _status2 = s),
              _kirchenfeld(name2, _kirche2, (w) => _kirche2 = w),
            ]),
        ],
        Formularzeile(key: const ValueKey('kapital'), felder: [
          _betragsfeld(
            _ertraege,
            'Kapitalerträge im Jahr',
            hilfe: 'leer = ${euro(widget.kapitalertraegeAusEinnahmen)} aus den Einnahmen',
            oben: true,
          ),
          _betragsfeld(
            _steuer,
            'Kapitalertragsteuer',
            hilfe: 'bereits einbehalten, laut Bank',
            oben: true,
          ),
        ]),
        if (_form.zweiErklaerungen)
          ListenableBuilder(
            listenable: Listenable.merge(_kapitalfelder),
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _kapitalJePerson(),
            ),
          ),
        if (_fehler case final fehler?)
          _Band(StatusTyp.kritisch, fehler, key: _fehlerstelle),
      ],
    );
  }
}
