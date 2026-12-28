import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/runden.dart' show round;
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart' show AndereFassungFestgehalten;
import '../../domain/nebenkosten/kostenkatalog.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../steuer/erklaerungen_anbieter.dart' show abgegebeneErklaerungenProvider;
import '../widgets/datum_feld.dart' show DatumFeld;
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/hinweisband.dart';
import '../widgets/infozeichen.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'nebenkosten_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Prüft eine Zahl, die nicht negativ sein darf. Ohne eigene Grenze [max] gilt die
/// der Betragsfelder.
String? _zahlPruefen(String? text, {bool pflicht = true, double? max}) {
  if (!pflicht && (text ?? '').trim().isEmpty) return null;
  if (max == null && zahlZuGross(text)) return zahlZuGrossText;
  final zahl = zahlAusText(text ?? '');
  if (zahl == null) return 'Bitte eine Zahl angeben';
  if (zahl < 0) return 'Der Wert darf nicht negativ sein';
  return max != null && zahl > max ? 'Höchstens ${zahlKurz(max)}' : null;
}

/// Kurzer Name einer Art nach § 35a in Zeilen und Hinweisen.
String kurzname35a(Paragraf35a art) => switch (art) {
      Paragraf35a.haushaltsnah => 'Dienstleistungen',
      Paragraf35a.handwerker => 'Handwerkerleistungen',
      Paragraf35a.keine => art.bezeichnung,
    };

void _melde(ScaffoldMessengerState melder, String text) => melder
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Was der Nutzer erfährt, wenn das Schreiben mit [fehler] scheitert. Bei einem
/// [StateError] steht nur sein Satz da, ohne das englische „Bad state“ davor.
String nichtGespeichert(Object fehler) => 'Das ließ sich nicht speichern. '
    '(${fehlerKurz(fehler is StateError ? fehler.message : fehler)})';

/// Gibt der Abrechnung [eckdatenId] die üblichen Kostenarten.
Future<void> ueblicheKostenartenAnlegen(
  BuildContext context,
  WidgetRef ref,
  int eckdatenId,
) async {
  final melder = ScaffoldMessenger.of(context);
  try {
    await ref.read(nebenkostenRepositoryProvider).ergaenzeUeblicheKostenarten(eckdatenId);
  } catch (fehler) {
    _melde(melder, nichtGespeichert(fehler));
  }
}

/// Der Fehler des letzten Versuchs als Band über den Knöpfen eines Dialogs.
class _Fehlerband extends StatelessWidget {
  const _Fehlerband(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Mass.abstand20),
        child: Hinweisband(typ: StatusTyp.kritisch, text: text),
      );
}

// ---- § 35a ----

const textKeineBetraege35a = 'In dieser Abrechnung stehen keine Beträge nach §\u00A035a.';

/// Der selbst getragene Betrag einer Art, sofern eingetragen.
double? getragen35a(Eckdaten e, Paragraf35a art) => switch (art) {
      Paragraf35a.haushaltsnah => e.getragenHaushaltsnah,
      Paragraf35a.handwerker => e.getragenHandwerker,
      Paragraf35a.keine => null,
    };

/// Wie ein Betrag nach § 35a auf der Karte und in den Dialogen heißt. Mit einem Anteil
/// am Eigentum oder einer eigenen Eingabe ist es das selbst Getragene.
String bezeichnung35a(Eckdaten e, Paragraf35a art) => [
      if (e.wirksameQuote != null ||
          e.getragenHaushaltsnah != null ||
          e.getragenHandwerker != null)
        'Selbst getragen: ',
      art == Paragraf35a.haushaltsnah
          ? 'Haushaltsnahe Dienstleistungen'
          : 'Handwerkerleistungen',
    ].join();

/// Der erste Satz von [text]; auf der Karte reicht er, der Rest steht im Tooltip.
String ersterSatz(String text) {
  final ende = text.indexOf('. ');
  return ende < 0 ? text : text.substring(0, ende + 1);
}

/// Das Feld der Eckdaten, an dem das Steuerjahr hängt.
String stichtagfeld35a(Wohnform nutzung) =>
    nutzung == Wohnform.eigentumswohnung ? 'Beschluss am' : 'Abrechnung erhalten am';

/// „Zugang am 15.10.2026“; beim eigenen Haus gibt es keinen Zugang.
String stichtagtext35a(Wohnform nutzung, DateTime stichtag) => switch (nutzung) {
      Wohnform.miete => 'Zugang am ${datumText(stichtag)}',
      Wohnform.eigentumswohnung => 'Beschluss am ${datumText(stichtag)}',
      Wohnform.eigenheim => 'eingetragen: ${datumText(stichtag)}',
    };

/// Die Abrechnungen aus [liste], zu denen das Steuerjahr verschieden gewählt ist, je
/// mit dem Jahr ihres Stichtags. [wahl] ist ein Jahr, das noch nicht gespeichert ist.
Map<int, int> verschiedeneWahl35a(
  Abrechnungsliste liste, {
  ({int id, int steuerjahr})? wahl,
}) =>
    verschiedeneSteuerjahre([
      for (final a in liste.zaehlende)
        if (a.paragraf35a.value case final stand?)
          if ((stand.stichtag, _steuerjahr(a, stand, wahl))
              case (final stichtag?, final steuerjahr?))
            (id: a.id, stichtag: stichtag, steuerjahr: steuerjahr),
    ]);

/// Das Steuerjahr, in dem die Beträge von [a] zählen; `null`, wenn keine zählen.
int? _steuerjahr(
  Nebenkostenuebersicht a,
  Paragraf35aStand stand,
  ({int id, int steuerjahr})? wahl,
) {
  if (!(a.wohnung?.selbstBewohnt ?? true)) return null;
  if (wahl != null && wahl.id == a.id) return wahl.steuerjahr;
  return switch (stand.lage) {
    Paragraf35aLage.festgehalten =>
      stand.belege.isEmpty ? null : steuerjahrVon(stand.belege.first),
    Paragraf35aLage.urspruenglicheFestgehalten => stand.fruehereFestgehalten?.steuerjahr,
    Paragraf35aLage.offen when stand.betraege.isNotEmpty => stand.stichtag?.year,
    _ => null,
  };
}

/// Auswahlfeld „Steuerjahr“ aus Jahr und Text. Der längste Text ist breiter als das
/// Feld: In der Liste bricht er um, im Feld wird er kleiner – gekürzt fehlte der
/// Grund, aus dem das Jahr dort steht.
class _Steuerjahrfeld extends StatelessWidget {
  const _Steuerjahrfeld({required this.wert, required this.auswahl, required this.onChanged});

  final int? wert;
  final List<(int, String)> auswahl;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        isExpanded: true,
        itemHeight: null,
        icon: _pfeil,
        initialValue: wert,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: const InputDecoration(
          labelText: 'Steuerjahr',
          helperText: 'Die Wahl gilt für alle Beträge dieser Abrechnung.',
        ),
        selectedItemBuilder: (_) => [for (final (_, text) in auswahl) _Feldtext(text)],
        items: [
          for (final (wert, text) in auswahl)
            DropdownMenuItem(
              value: wert,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Mass.abstand4),
                child: Text(text),
              ),
            ),
        ],
        validator: (wert) => wert == null ? 'Bitte ein Steuerjahr wählen' : null,
        onChanged: onChanged,
      );
}

/// Der gewählte Eintrag in einem Auswahlfeld: ganz zu lesen, notfalls kleiner.
class _Feldtext extends StatelessWidget {
  const _Feldtext(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(text),
      );
}

class _Kleintext extends StatelessWidget {
  const _Kleintext(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: AppFarben.textSekundaer),
      );
}

/// Hält die Beträge nach § 35a einer Abrechnung für ein Steuerjahr als Belege fest
/// (Figma: „Dialog · § 35a-Beträge festhalten“ und „… ersetzen“). Mit [ersetzen]
/// treten sie an die Stelle der Belege, die zur ursprünglichen Abrechnung gehören.
class Paragraf35aDialog extends ConsumerStatefulWidget {
  const Paragraf35aDialog({super.key, required this.eckdatenId, this.ersetzen = false});

  final int eckdatenId;
  final bool ersetzen;

  @override
  ConsumerState<Paragraf35aDialog> createState() => _Paragraf35aDialogState();
}

class _Paragraf35aDialogState extends ConsumerState<Paragraf35aDialog> {
  final _formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();

  /// Was der Dialog zeigt: der letzte gelesene Stand. Nach dem Schreiben ist schon
  /// festgehalten; bis der Dialog zu ist, bleibt das Bild davor stehen.
  Nebenkostenuebersicht? _sicht;
  Paragraf35aStand? _stand;
  bool _schreibt = false;

  int? _steuerjahr;

  /// Die Jahre vom Öffnen: Wechselt das Jahr bei offenem Dialog, fiele ein schon
  /// gewähltes sonst aus der Auswahl.
  List<int> _jahre = const [];

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;

  /// Das Jahr der Belege, die ersetzt werden.
  int? get _bisher => widget.ersetzen ? _stand?.fruehereFestgehalten?.steuerjahr : null;

  @override
  void initState() {
    super.initState();
    _uebernimm(
      ref.read(nebenkostenabrechnungProvider(widget.eckdatenId)).value,
      ref.read(paragraf35aStandProvider(widget.eckdatenId)).value,
    );
    final eck = _sicht?.ergebnis.eckdaten;
    final jahre = steuerjahreZurWahl(
      zugang: _stand?.stichtag,
      von: eck?.von,
      bis: eck?.bis,
      stichtagjahr: ref.read(stichtagProvider).year,
    );
    final bisher = _bisher;
    // Das bisherige Jahr steht hinter dem des Stichtags.
    _jahre = [
      if (_stand?.stichtag != null) jahre.first,
      if (bisher != null && !jahre.contains(bisher)) bisher,
      ...jahre.skip(_stand?.stichtag != null ? 1 : 0),
    ];
    _steuerjahr = bisher ?? _stand?.stichtag?.year;
  }

  void _uebernimm(Nebenkostenuebersicht? sicht, Paragraf35aStand? stand) {
    if (_schreibt) return;
    _sicht = sicht ?? _sicht;
    _stand = stand ?? _stand;
  }

  /// „2026 – Zugang am 15.10.2026, auch Zeitraum der Abrechnung“: das Jahr mit dem
  /// Grund, aus dem es zur Wahl steht. Jedes andere steht ohne Zusatz da.
  String _jahrtext(int jahr, Eckdaten eck) {
    final stichtag = _stand?.stichtag;
    final grund = stichtag?.year == jahr ? stichtagtext35a(eck.wohnform, stichtag!) : null;
    final imZeitraum = zeitraumjahre(von: eck.von, bis: eck.bis).contains(jahr);
    return switch ((grund, imZeitraum)) {
      (final grund?, true) => '$jahr – $grund, auch Zeitraum der Abrechnung',
      (final grund?, false) => '$jahr – $grund',
      (null, true) => '$jahr – Zeitraum der Abrechnung',
      (null, false) => jahr == _bisher ? '$jahr – bisher festgehalten' : '$jahr',
    };
  }

  /// Schreibt die Beträge, wie sie jetzt in der Abrechnung stehen.
  Future<void> _festhalten() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!_formular.currentState!.validate()) return;
    final steuerjahr = _steuerjahr!;
    final melder = ScaffoldMessenger.of(context);
    final int belege;
    final bool ersetzt;
    try {
      final gelesen = ref.read(paragraf35aStandProvider(widget.eckdatenId));
      if (gelesen.hasError) throw gelesen.error!;
      final stand = gelesen.value ?? _stand!;
      ersetzt = widget.ersetzen && (stand.fruehereFestgehalten?.belege ?? 0) > 0;
      _schreibt = true;
      belege = await ref.read(nebenkostenRepositoryProvider).halteParagraf35aFest(
            eckdatenId: widget.eckdatenId,
            steuerjahr: steuerjahr,
            betraege: stand.betraege,
            am: ref.read(stichtagProvider),
            ersetzen: widget.ersetzen,
          );
    } catch (fehler) {
      _schreibt = false;
      if (!mounted) return;
      setState(() => _fehler = fehler is AndereFassungFestgehalten
          ? '$fehler Schließ den Dialog und öffne ihn neu.'
          : nichtGespeichert(fehler));
      postenfehlerInsBild(_fehlerstelle);
      return;
    }
    if (!mounted) return;
    schliesseDialog(context);
    // Ohne neuen Beleg war schon festgehalten; dann gibt es nichts zu melden.
    if (belege == 0) return;
    _melde(
      melder,
      '${belege == 1 ? '1 Beleg' : '$belege Belege'} für $steuerjahr '
      '${ersetzt ? 'ersetzt' : 'angelegt'}.',
    );
  }

  List<Widget> _hinweise(Eckdaten eck, List<Paragraf35aBetrag> betraege) {
    final stichtag = _stand?.stichtag;
    final jahr = _steuerjahr;
    final handwerker = betraege.any((b) => b.art == Paragraf35a.handwerker);
    return [
      for (final hinweis in [
        if (stichtag == null)
          eck.istHausgeld
              ? 'Das Datum des Beschlusses fehlt. Wähle das Steuerjahr selbst.'
              : 'Das Datum, an dem du die Abrechnung bekommen hast, fehlt. Wähle das '
                  'Steuerjahr selbst.',
        steuerjahrText(eck.wohnform),
        if (stichtag != null && jahr != null && jahr != stichtag.year && handwerker)
          zeitraumjahrText(eck.wohnform),
      ]) ...[
        _Kleintext(hinweis),
        const SizedBox(height: Mass.abstand8),
      ],
    ];
  }

  List<Hinweisband> _baender() {
    final jahr = _steuerjahr;
    final bisher = _bisher;
    final liste = ref.watch(nebenkostenuebersichtProvider).value;
    final abgegeben = ref.watch(abgegebeneErklaerungenProvider).value ?? const [];
    final verschieden = _schreibt || liste == null || jahr == null
        ? null
        : verschiedeneWahl35a(
            liste,
            wahl: (id: widget.eckdatenId, steuerjahr: jahr),
          )[widget.eckdatenId];
    final alte = widget.ersetzen ? _stand?.fruehereFestgehalten?.belege ?? 0 : 0;
    return [
      if (verschieden != null)
        Hinweisband(typ: StatusTyp.neutral, text: verschiedeneJahreText(verschieden)),
      if (alte > 0)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: '${alte == 1 ? '1 Beleg der ursprünglichen Abrechnung wird' : '$alte Belege der '
              'ursprünglichen Abrechnung werden'} gelöscht. Änderungen daran gehen verloren.',
        ),
      for (final jahr in {?bisher, ?jahr})
        if (abgegeben.any((a) => a.schluessel.steuerjahr == jahr))
          Hinweisband(typ: StatusTyp.neutral, text: _schonAbgegeben(jahr)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _uebernimm(
      ref.watch(nebenkostenabrechnungProvider(widget.eckdatenId)).value,
      ref.watch(paragraf35aStandProvider(widget.eckdatenId)).value,
    );
    final eck = _sicht?.ergebnis.eckdaten ?? const Eckdaten();
    final betraege = _stand?.betraege ?? const <Paragraf35aBetrag>[];
    return Dialograhmen(
      titel: widget.ersetzen ? '§ 35a-Beträge ersetzen' : '§ 35a-Beträge festhalten',
      formular: _formular,
      speichernText: widget.ersetzen ? 'Ersetzen' : 'Festhalten',
      onSpeichern: betraege.isEmpty ? null : _festhalten,
      kinder: [
        if (_stand != null && betraege.isEmpty) const _Kleintext(textKeineBetraege35a),
        for (final (:art, :betrag) in betraege)
          Kennzahlzeile(bezeichnung: bezeichnung35a(eck, art), wert: euro(betrag)),
        if (_stand?.vorbelegtMitQuote ?? false) ...[
          const SizedBox(height: Mass.abstand8),
          const _Kleintext(text35aVorbelegt),
        ],
        const SizedBox(height: Mass.abstand20),
        _Steuerjahrfeld(
          wert: _steuerjahr,
          auswahl: [for (final jahr in _jahre) (jahr, _jahrtext(jahr, eck))],
          onChanged: (jahr) => setState(() => _steuerjahr = jahr),
        ),
        const SizedBox(height: Mass.abstand16),
        ..._hinweise(eck, betraege),
        for (final band in _baender()) ...[
          const SizedBox(height: Mass.abstand8),
          band,
        ],
        const SizedBox(height: Mass.abstand16),
        if (_fehler case final fehler?) _Fehlerband(fehler, key: _fehlerstelle),
      ],
    );
  }
}

String _schonAbgegeben(int jahr) => 'Für $jahr ist schon eine Erklärung abgegeben. Die Schätzung '
    'vom Tag der Abgabe ändert sich nicht.';

/// Ob ein festgehaltener [beleg] anders aussieht, als das Festhalten ihn heute
/// anlegte – weil er bearbeitet wurde oder die Abrechnung sich geändert hat.
bool _geaendert(SteuerbelegZeile beleg, Paragraf35aStand stand) {
  final art = const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker]
      .where((a) => belegtexte35a(a).kategorie == beleg.steuerkategorie)
      .firstOrNull;
  if (art == null) return true;
  final betrag =
      stand.betraege.where((b) => b.art == art).fold<double>(0, (s, b) => s + b.betrag);
  return beleg.beschreibung != belegtexte35a(art).beschreibung ||
      beleg.person != Belegperson.gemeinsam.bezeichnung ||
      // Ohne Zugang trägt der Beleg den Tag des Festhaltens – auch wenn das Datum
      // später nachgetragen wird.
      (beleg.datum != stand.stichtag && beleg.datum != stand.festgehaltenAm) ||
      beleg.erstattung != 0 ||
      !beleg.belegVorhanden ||
      beleg.notiz != belegnotiz35a(von: beleg.zeitraumVon, bis: beleg.zeitraumBis) ||
      !gleicherCent(beleg.betrag, betrag);
}

/// Fragt nach, bevor das Festhalten der Beträge nach § 35a gelöst wird
/// (Figma: „Rückfrage · Festhalten lösen“): wie viele Belege verschwinden, in
/// welchem Jahr die Beträge danach zählen und was dabei verloren geht.
///
/// [zaehltDanach] ist falsch, wenn die Beträge ohne die Belege in keinem Jahr zählen,
/// weil die Abrechnung ersetzt ist oder ihr dort nicht selbst wohnt.
Future<bool> paragraf35aLoesenBestaetigen(
  BuildContext context, {
  required Paragraf35aStand stand,
  required bool zaehltDanach,
  required Wohnform nutzung,
  required Set<int> abgegebeneJahre,
}) {
  final belege = stand.belege;
  final stichjahr = zaehltDanach ? stand.stichtag?.year : null;
  // Ohne Beträge zählt danach nichts, auch wenn das Jahr feststeht.
  final danach = stand.betraege.isEmpty ? null : stichjahr;
  final bisher = belege.isEmpty ? null : steuerjahrVon(belege.first);
  final geaendert = belege.any((b) => _geaendert(b, stand));
  return rueckfrage(
    context,
    titel: 'Festhalten lösen?',
    text: [
      if (belege.isNotEmpty)
        'Die App löscht ${belege.length == 1 ? '1 Beleg' : '${belege.length} Belege'} dieser '
            'Abrechnung aus dem Modul Steuer.',
      if (!zaehltDanach)
        'Danach zählen sie in keinem Steuerjahr.'
      else if (stichjahr == null)
        'Ohne „${stichtagfeld35a(nutzung)}“ zählen die Beträge danach in keinem Steuerjahr.'
      else if (danach == null)
        textKeineBetraege35a
      else
        'Danach zählen wieder die Beträge, die hier stehen, im Steuerjahr $danach.',
    ].join(' '),
    bestaetigen: 'Lösen',
    kritisch: geaendert,
    gefuellt: true,
    hinweise: [
      if (geaendert)
        const Rueckfragehinweis(
          StatusTyp.warnung,
          'Diese Belege weichen von der Abrechnung ab, weil du sie oder die Abrechnung geändert '
              'hast. Änderungen an den Belegen gehen verloren.',
        ),
      if (bisher != null && danach != null && bisher != danach)
        Rueckfragehinweis(
          StatusTyp.info,
          'Bisher zählen die Belege für $bisher, danach für $danach.',
        ),
      for (final jahr in {?bisher, ?danach})
        if (abgegebeneJahre.contains(jahr))
          Rueckfragehinweis(StatusTyp.neutral, _schonAbgegeben(jahr)),
    ],
  );
}

// ---- Kostenart ----

/// Zahlenfeld, das einen gespeicherten Wert genau zurückgibt, solange niemand daran
/// etwas ändert: Angezeigt ist er gerundet.
class _Zahl {
  _Zahl(this._gespeichert, String Function(double wert) text)
      : _anfang = _gespeichert == null ? '' : text(_gespeichert) {
    controller = TextEditingController(text: _anfang);
  }

  final double? _gespeichert;
  final String _anfang;
  late final TextEditingController controller;

  bool get leer => controller.text.trim().isEmpty;

  double? get wert =>
      controller.text == _anfang ? _gespeichert : zahlAusText(controller.text);
}

const _anteilIstNull = 'Bis dahin ist der Anteil 0\u00A0€.';

/// Wie der eigene Anteil an [p] entsteht, oder was dafür fehlt; `null`, wenn es dazu
/// nichts zu sagen gibt.
String? _rechentext(Positionsergebnis p, Eckdaten e) {
  final position = p.position;
  if (e.wohnform == Wohnform.eigenheim || position.schluessel == null) return null;
  if (schluesselFehlt(position, e)) {
    return position.schluessel == Umlageschluessel.miteigentumsanteile
        ? 'Trag in den Eckdaten die Miteigentumsanteile ein. $_anteilIstNull'
        : 'Trag deinen Wert und den Gesamtwert ein. $_anteilIstNull';
  }
  if (schluesselwert(position, e) == null) {
    switch (position.schluessel) {
      case Umlageschluessel.wohnflaeche:
        return round(e.wohnflaeche, 2) == 0
            ? 'Die Wohnfläche fehlt in den Eckdaten. $_anteilIstNull'
            : 'Die Angabe zum Haus fehlt in den Eckdaten. $_anteilIstNull';
      case Umlageschluessel.personen when e.personenHaus == 0:
        return 'Die Angabe zum Haus fehlt in den Eckdaten. $_anteilIstNull';
      default:
    }
  }
  return rechenzeile(p, e);
}

/// Dialog zum Anlegen und Bearbeiten einer Kostenart (Figma: „Dialog · Kostenart“).
/// Welche Felder es gibt, hängt an der Nutzung der Wohnung; was nicht zu sehen ist,
/// bleibt an einer vorhandenen Kostenart, wie es ist.
class KostenpositionDialog extends ConsumerStatefulWidget {
  const KostenpositionDialog({super.key, required this.eckdatenId, this.bisher});

  final int eckdatenId;

  /// Die zu bearbeitende Kostenart; `null` legt eine neue an.
  final NebenkostenpositionZeile? bisher;

  @override
  ConsumerState<KostenpositionDialog> createState() => _KostenpositionDialogState();
}

class _KostenpositionDialogState extends ConsumerState<KostenpositionDialog> {
  final _formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  NebenkostenpositionZeile? get _bisher => widget.bisher;

  /// Die Eckdaten der Abrechnung; ändern sie sich, folgt der Dialog. Nur solange sie
  /// neu gelesen werden, gelten die letzten.
  Eckdaten _eck = const Eckdaten();

  /// Der Wert aus der Abrechnung davor; er gilt, sobald kein eigener eingetragen ist.
  /// Eine neue Kostenart hat noch keinen.
  Vorjahreswert? _automatisch;

  late Katalogwert? _katalog = Katalogwert.von(_bisher?.katalog);

  /// Der Name, den die letzte Wahl der Art eingesetzt hat; die nächste ersetzt ihn.
  late String? _gesetzterName = _katalog?.bezeichnung;
  late final _kostenart = TextEditingController(text: _bisher?.kostenart);

  /// Wie er gespeichert ist; unbekannte bleiben, bis ein anderer gewählt wird.
  late String _schluessel = _bisher?.schluessel ??
      (_eck.wohnform == Wohnform.eigenheim
              ? Umlageschluessel.direkt
              : vorgabeschluessel(_eck.wohnform))
          .bezeichnung;
  late final _kosten = _Zahl(_bisher?.kostenHaus, zahlText);
  late final _eigenerWert = _Zahl(_bisher?.eigenerWert, zahlGenau);
  late final _gesamtwert = _Zahl(_bisher?.gesamtwert, zahlGenau);
  late final _einheit = TextEditingController(text: _bisher?.massEinheit);
  late final _lautAbrechnung = _Zahl(_bisher?.anteilLautAbrechnung, zahlText);
  late final _vorjahr = _Zahl(_bisher?.vorjahrAnteil, zahlText);

  late bool _mitzaehlen = _bisher?.umlagefaehig ?? true;
  bool _mitzaehlenGewaehlt = false;
  late bool _ausRuecklage = _bisher?.teil == _teilRuecklage;
  late bool _heizkosten = _bisher?.heizkosten ?? false;
  late Zeitanteil? _zeitanteil = Zeitanteil.von(_bisher?.zeitanteil);
  bool _zeitanteilGewaehlt = false;

  late Paragraf35a _art35a = Paragraf35a.von(_bisher?.art35a ?? '');
  bool _art35aGewaehlt = false;

  /// In Prozent. Leer heißt 0: Den Anteil nennt nur die Abrechnung.
  late final _arbeitskosten = _Zahl(
    switch (_bisher) {
      final p? when Paragraf35a.von(p.art35a) != Paragraf35a.keine && p.anteil35a != 0 =>
        p.anteil35a * 100,
      _ => null,
    },
    zahlGenau,
  );

  static const _teilRuecklage = 'aus_ruecklage';

  List<TextEditingController> get _felder => [
        _kostenart,
        _einheit,
        for (final zahl in [
          _kosten,
          _eigenerWert,
          _gesamtwert,
          _lautAbrechnung,
          _vorjahr,
          _arbeitskosten,
        ])
          zahl.controller,
      ];

  @override
  void initState() {
    super.initState();
    _lies(ref.read(nebenkostenabrechnungProvider(widget.eckdatenId)).value);
    for (final feld in _felder) {
      feld.addListener(_getippt);
    }
  }

  @override
  void dispose() {
    for (final feld in _felder) {
      feld.dispose();
    }
    super.dispose();
  }

  /// Rechenzeile und Hilfetexte folgen der Eingabe.
  void _getippt() => setState(() {});

  void _lies(Nebenkostenuebersicht? sicht) {
    if (sicht == null) return;
    _eck = sicht.ergebnis.eckdaten;
    final i = sicht.positionen.indexWhere((p) => p.id == _bisher?.id);
    _automatisch = i < 0 ? null : sicht.ergebnis.positionen[i].vorjahrAutomatisch;
  }

  // ---- Wahl ----

  void _waehleKatalog(Katalogwert? wert) => setState(() {
        _katalog = wert;
        final name = wert == null || wert.brauchtBezeichnung ? '' : wert.bezeichnung;
        final jetzt = _kostenart.text.trim();
        if (jetzt.isEmpty || jetzt == _gesetzterName) {
          _kostenart.text = name;
          _gesetzterName = name;
        }
        final vorgabe = wert == null
            ? null
            : kostenvorgabe(wert, nutzung: _eck.wohnform, zeitraumVon: _eck.von);
        _heizkosten = vorgabe?.heizkosten ?? false;
        // Was an einer vorhandenen Kostenart eingetragen ist, ändert die Zuordnung nicht.
        if (_bisher != null) return;
        if (!_art35aGewaehlt) _art35a = vorgabe?.art35a ?? Paragraf35a.keine;
        if (!_mitzaehlenGewaehlt) _mitzaehlen = vorgabe?.mitzaehlen ?? true;
      });

  // ---- Rechnen ----

  bool get _miete => _eck.gemietet;
  bool get _eigenesHaus => _eck.wohnform == Wohnform.eigenheim;
  bool get _eigenerSchluessel => _schluessel == Umlageschluessel.eigener.bezeichnung;
  bool get _mitNutzungszeit => _eck.nutzungVon != null || _eck.nutzungBis != null;

  /// Bei „Eigenes Haus“ steht das Feld nur, wenn schon etwas darin steht.
  bool get _mitLautAbrechnung => !_eigenesHaus || _bisher?.anteilLautAbrechnung != null;

  Kostenposition _position({Zeitanteil? zeitanteil}) => Kostenposition(
        kostenart: _kostenart.text,
        umlagefaehig: _mitzaehlen,
        schluessel: Umlageschluessel.von(_schluessel),
        kostenHaus: _kosten.wert ?? 0,
        eigenerWert: _eigenerWert.wert,
        gesamtwert: _gesamtwert.wert,
        anteilLautAbrechnung: _lautAbrechnung.wert,
        zeitanteil: zeitanteil,
        art35a: _art35a,
        anteil35a: (_arbeitskosten.wert ?? 0) / 100,
        katalog: _katalog,
      );

  /// Die Kostenart aus den Feldern, gerechnet wie in der Abrechnung.
  Positionsergebnis _gerechnet() => berechneNebenkosten(
        eckdaten: _eck,
        positionen: [_position(zeitanteil: _zeitanteil)],
        saetze: (jahr: 0, haushaltsnah: null, handwerker: null, vorlaeufig: const {}),
      ).positionen.single;

  // ---- Speichern ----

  /// Der Dialog bleibt mit allen Eingaben offen, nennt den Fehler und gibt die
  /// Knöpfe frei.
  void _gescheitert(String fehler) {
    if (!mounted) return;
    setState(() => _fehler = fehler);
    postenfehlerInsBild(_fehlerstelle);
  }

  /// Alles, was zu sehen ist. An einer vorhandenen Kostenart steht nur darin, was sich
  /// geändert hat: So bleiben auch Werte, die diese Fassung der App nicht kennt.
  /// Beim Anlegen steht für ein Feld, das nicht zu sehen ist, die Vorgabe darin: Was
  /// vor einem Wechsel des Schlüssels eingetippt war, hat niemand geprüft.
  NebenkostenpositionenCompanion _daten() {
    final p = _bisher;
    Value<T> wert<T>(T neu, T? alt, {bool zeigen = true, Value<T> sonst = const Value.absent()}) =>
        !zeigen
            ? (p == null ? sonst : const Value.absent())
            : p != null && neu == alt
                ? const Value.absent()
                : Value(neu);

    final name = _kostenart.text.trim();
    final einheit = _einheit.text.trim();
    final katalogNeu = p == null || _katalog != Katalogwert.von(p.katalog);
    final artNeu = p == null || _art35a != Paragraf35a.von(p.art35a);
    final ohneArt = _art35a == Paragraf35a.keine;
    return NebenkostenpositionenCompanion(
      kostenart: wert(name, p?.kostenart.trim()),
      katalog: katalogNeu ? Value(_katalog?.wert) : const Value.absent(),
      // Eine nie zugeordnete Kostenart behält ihre eigene Fundstelle.
      betrkv: katalogNeu ? Value(_katalog?.fundstelle ?? '') : const Value.absent(),
      schluessel: wert(
        _schluessel,
        p?.schluessel,
        zeigen: !_eigenesHaus,
        sonst: Value(Umlageschluessel.direkt.bezeichnung),
      ),
      kostenHaus: wert(_kosten.wert!, p?.kostenHaus),
      eigenerWert: wert<double?>(
        _eigenerWert.wert,
        p?.eigenerWert,
        zeigen: _eigenerSchluessel && !_eigenesHaus,
      ),
      gesamtwert: wert<double?>(
        _gesamtwert.wert,
        p?.gesamtwert,
        zeigen: _eigenerSchluessel && !_eigenesHaus,
      ),
      massEinheit: wert<String?>(
        einheit.isEmpty ? null : einheit,
        (p?.massEinheit ?? '').trim().isEmpty ? null : p!.massEinheit!.trim(),
        zeigen: _eigenerSchluessel && !_eigenesHaus,
      ),
      anteilLautAbrechnung: wert<double?>(
        _lautAbrechnung.wert,
        p?.anteilLautAbrechnung,
        zeigen: _mitLautAbrechnung,
      ),
      vorjahrAnteil: wert<double?>(_vorjahr.wert, p?.vorjahrAnteil),
      umlagefaehig: wert(_mitzaehlen, p?.umlagefaehig, zeigen: _miete, sonst: const Value(true)),
      teil: _eck.istHausgeld && _ausRuecklage != (p?.teil == _teilRuecklage)
          ? Value(_ausRuecklage ? _teilRuecklage : null)
          : const Value.absent(),
      heizkosten: wert<bool?>(_heizkosten, p?.heizkosten ?? false),
      zeitanteil: _mitNutzungszeit && _zeitanteilGewaehlt
          ? Value(_zeitanteil?.wert)
          : const Value.absent(),
      art35a: artNeu ? Value(_art35a.bezeichnung) : const Value.absent(),
      anteil35a: ohneArt
          ? (artNeu ? const Value(0) : const Value.absent())
          : wert(_anteil35a(p), p?.anteil35a),
    );
  }

  /// Der Anteil der Arbeitskosten von 0 bis 1; unverändert genau der gespeicherte.
  double _anteil35a(NebenkostenpositionZeile? p) {
    final prozent = _arbeitskosten.wert ?? 0;
    return p != null && prozent == p.anteil35a * 100 ? p.anteil35a : prozent / 100;
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    try {
      await ref.read(nebenkostenRepositoryProvider).speicherePosition(
            _daten(),
            eckdatenId: widget.eckdatenId,
            id: _bisher?.id,
          );
    } catch (fehler) {
      _gescheitert(nichtGespeichert(fehler));
      return;
    }
    if (mounted) schliesseDialog(context);
  }

  Future<void> _loeschen() async {
    final p = _bisher!;
    final kosten = p.kostenHaus == 0 ? '' : ' über ${euro(p.kostenHaus)}';
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Kostenart löschen?',
      '„${p.kostenart}“$kosten wird gelöscht.',
    );
    if (!bestaetigt || !mounted) return;
    if (_fehler != null) setState(() => _fehler = null);
    try {
      await ref.read(nebenkostenRepositoryProvider).loeschePosition(p.id);
    } catch (fehler) {
      _gescheitert('Das ließ sich nicht löschen. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) schliesseDialog(context);
  }

  // ---- Bild ----

  Widget _zahlenfeld(
    _Zahl zahl,
    String bezeichnung, {
    String? einheit = '€',
    String? platzhalter,
    String? hilfe,
    bool pflicht = false,
    double? max,
    String? Function()? pruefen,
  }) =>
      TextFormField(
        controller: zahl.controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: bezeichnung,
          suffixText: einheit,
          hintText: platzhalter,
          helperText: hilfe,
          helperMaxLines: 3,
          // „Der Wert darf nicht negativ sein“ braucht im schmalen Feld zwei Zeilen.
          errorMaxLines: 2,
        ),
        validator: (t) => _zahlPruefen(t, pflicht: pflicht, max: max) ?? pruefen?.call(),
      );

  Widget _auswahl<T>({
    required T wert,
    required List<(T, String)> eintraege,
    required ValueChanged<T> onChanged,
    String? bezeichnung,
    Widget? label,
    String? hilfe,
    bool autofocus = false,
  }) =>
      DropdownButtonFormField<T>(
        isExpanded: true,
        icon: _pfeil,
        autofocus: autofocus,
        initialValue: wert,
        decoration: InputDecoration(labelText: bezeichnung, label: label, helperText: hilfe),
        selectedItemBuilder: (_) => [for (final (_, text) in eintraege) _Feldtext(text)],
        items: [
          for (final (wert, text) in eintraege)
            DropdownMenuItem(
              value: wert,
              child: Text(text, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (neu) => onChanged(neu as T),
      );

  Widget _artDerKosten() {
    final saetze = [
      katalogText(_eck.wohnform),
      if (_miete)
        ?switch (_katalog) {
          Katalogwert.verwaltung || Katalogwert.instandhaltung => 'Steht nicht im Katalog.',
          Katalogwert.kabelGrundgebuehr => textKabel,
          Katalogwert.glasfaser => textGlasfaser,
          _ => null,
        },
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Die Taste, die den Dialog geöffnet hat, klappte gehalten die Liste auf und zu.
        OhneTastenwiederholung(
          child: _auswahl<Katalogwert?>(
            bezeichnung: 'Art der Kosten',
            autofocus: _bisher == null,
            wert: _katalog,
            eintraege: [
              (null, 'Nicht zugeordnet'),
              for (final k in Katalogwert.values) (k, k.bezeichnung),
            ],
            onChanged: _waehleKatalog,
          ),
        ),
        for (final satz in saetze) ...[
          const SizedBox(height: Mass.abstand4),
          _Kleintext(satz),
        ],
      ],
    );
  }

  Widget _schluesselfeld() => _MitInfo(
        bezeichnung: 'Schlüssel',
        info: _miete ? textSchluesselMiete : textVerteilung,
        feld: (label) => _auswahl<String>(
          label: label,
          wert: _schluessel,
          eintraege: [
            if (Umlageschluessel.von(_schluessel) == null) (_schluessel, _schluessel),
            for (final s in const [
              Umlageschluessel.wohnflaeche,
              Umlageschluessel.personen,
              Umlageschluessel.einheiten,
              Umlageschluessel.miteigentumsanteile,
              Umlageschluessel.eigener,
              Umlageschluessel.direkt,
            ])
              (s.bezeichnung, s.anzeige),
          ],
          onChanged: (s) => setState(() => _schluessel = s),
        ),
      );

  Widget _vorjahresfeld() {
    final automatisch = _automatisch;
    final platzhalter = automatisch == null || !_vorjahr.leer
        ? null
        : '${euro(automatisch.betrag)} aus ${automatisch.jahr}';
    return _zahlenfeld(
      _vorjahr,
      'Mein Anteil im Vorjahr',
      // Neben dem Platzhalter stünde das Zeichen ein zweites Mal da.
      einheit: platzhalter == null ? '€' : null,
      platzhalter: platzhalter,
    );
  }

  Widget _heizkostenfeld() => _Schaltzeile(
        wert: _heizkosten,
        text: 'Gehört zu den Heizkosten',
        onChanged: (wert) => setState(() => _heizkosten = wert),
      );

  Widget _mitzaehlfeld() => _auswahl<bool>(
        bezeichnung: 'Beim Nachrechnen mitzählen',
        wert: _mitzaehlen,
        hilfe: _mitzaehlen ? null : 'Zählt nicht zum nachgerechneten Ergebnis.',
        eintraege: const [(true, 'Ja'), (false, 'Nein')],
        onChanged: (wert) => setState(() {
          _mitzaehlen = wert;
          _mitzaehlenGewaehlt = true;
        }),
      );

  Widget _ruecklagenfeld() => _Schaltzeile(
        schalter: true,
        wert: _ausRuecklage,
        text: 'Aus der Rücklage bezahlt',
        hilfe: 'Zählt dann nicht zum Kostenanteil.',
        onChanged: (wert) => setState(() => _ausRuecklage = wert),
      );

  Widget _zeitanteilfeld() => _auswahl<Zeitanteil?>(
        bezeichnung: 'Anteil für die Zeit der Nutzung',
        wert: _zeitanteil,
        hilfe: _zeitanteil != null
            ? null
            : positionsanteil(_position(), _eck) == null
                ? 'hier voll'
                : 'hier anteilig',
        eintraege: const [
          (null, 'Wie üblich'),
          (Zeitanteil.anteilig, 'Anteilig'),
          (Zeitanteil.voll, 'Voll'),
        ],
        onChanged: (wert) => setState(() {
          _zeitanteil = wert;
          _zeitanteilGewaehlt = true;
        }),
      );

  Widget _art35afeld() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _MitInfo(
            bezeichnung: '§ 35a',
            info: text35aZuordnung,
            feld: (label) => _auswahl<Paragraf35a>(
              label: label,
              wert: _art35a,
              eintraege: [for (final a in Paragraf35a.values) (a, a.bezeichnung)],
              onChanged: (art) => setState(() {
                _art35a = art;
                _art35aGewaehlt = true;
              }),
            ),
          ),
          if (_katalog?.zusatz case final zusatz?) ...[
            const SizedBox(height: Mass.abstand4),
            _Kleintext('$zusatz.'),
          ],
        ],
      );

  Widget _arbeitskostenfeld(Positionsergebnis gerechnet) {
    final leer = _arbeitskosten.leer;
    final lesbar = !leer && _zahlPruefen(_arbeitskosten.controller.text, max: 100) == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _zahlenfeld(
          _arbeitskosten,
          'Arbeitskostenanteil',
          einheit: '%',
          max: 100,
          hilfe: leer
              ? 'Arbeitskosten laut Abrechnung eintragen'
              : lesbar
                  ? '= ${euro(gerechnet.betrag35a)} Arbeitskosten'
                      '${_lautAbrechnung.wert == null ? '' : ' aus dem Anteil laut Abrechnung'}'
                  : null,
        ),
        if (leer) ...[
          const SizedBox(height: Mass.abstand4),
          // So weit eingerückt wie der Hilfetext des Felds darüber.
          const Padding(
            padding: EdgeInsets.only(left: Mass.abstand16),
            child: _Kleintext(text35aArbeitskosten),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _lies(ref.watch(nebenkostenabrechnungProvider(widget.eckdatenId)).value);
    final gerechnet = _gerechnet();
    // Zu Kosten, die sich nicht speichern lassen, gibt es nichts vorzurechnen.
    final rechentext = _zahlPruefen(_kosten.controller.text) == null
        ? _rechentext(gerechnet, _eck)
        : null;
    final reihen = [
      _Reihe('Art', [_artDerKosten()]),
      _Reihe('Name', [
        TextFormField(
          controller: _kostenart,
          decoration: InputDecoration(
            labelText:
                _katalog?.brauchtBezeichnung ?? false ? 'Genaue Bezeichnung' : 'Kostenart',
          ),
          validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
        ),
      ]),
      if (_eigenesHaus)
        _Reihe('Kosten', [
          _zahlenfeld(_kosten, 'Kosten', pflicht: true),
          const SizedBox.shrink(),
        ])
      else
        _Reihe('Kosten', [
          _schluesselfeld(),
          _zahlenfeld(
            _kosten,
            'Kosten Haus',
            pflicht: true,
            hilfe: 'Kennst du nur deinen Anteil, wähle „Verbrauch oder fester Betrag“ und '
                'trag ihn hier ein.',
          ),
        ], info: true),
      if (_eigenerSchluessel && !_eigenesHaus)
        _Reihe('Werte', [
          _zahlenfeld(
            _eigenerWert,
            'Dein Wert',
            einheit: null,
            pruefen: () => switch ((_eigenerWert.wert, _gesamtwert.wert)) {
              (final eigen?, final gesamt?) when gesamt != 0 && eigen > gesamt =>
                'Größer als der Gesamtwert',
              _ => null,
            },
          ),
          _zahlenfeld(_gesamtwert, 'Gesamt', einheit: null),
          TextFormField(
            controller: _einheit,
            decoration: const InputDecoration(
              labelText: 'Einheit',
              hintText: 'z. B. Stellplätze',
            ),
          ),
        ]),
      if (rechentext != null)
        _Reihe('Rechnung', [
          Text(
            rechentext,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppFarben.textSekundaer),
          ),
        ]),
      _Reihe('Anteile', [
        if (_mitLautAbrechnung) _zahlenfeld(_lautAbrechnung, 'Mein Anteil laut Abrechnung'),
        _vorjahresfeld(),
        if (!_mitLautAbrechnung) const SizedBox.shrink(),
      ]),
      _Reihe('Zuordnung', [
        if (_miete) _mitzaehlfeld(),
        if (_eck.istHausgeld) _ruecklagenfeld(),
        _heizkostenfeld(),
        if (_eigenesHaus) const SizedBox.shrink(),
      ]),
      if (_mitNutzungszeit) _Reihe('Zeit', [_zeitanteilfeld(), const SizedBox.shrink()]),
      _Reihe('§ 35a', [
        _art35afeld(),
        // Der Anteil zählt nur, wenn die Kostenart unter § 35a fällt.
        _art35a == Paragraf35a.keine
            ? const SizedBox.shrink()
            : _arbeitskostenfeld(gerechnet),
      ], info: true),
    ];
    final thema = Theme.of(context);
    return Dialograhmen(
      titel: _bisher == null ? 'Neue Kostenart' : 'Kostenart bearbeiten',
      breite: 608,
      formular: _formular,
      onSpeichern: _speichern,
      onLoeschen: _bisher == null ? null : _loeschen,
      kinder: [
        // Alle Bezeichnungen stehen über ihrem Feld, auch über einem leeren.
        Theme(
          data: thema.copyWith(
            inputDecorationTheme: thema.inputDecorationTheme
                .copyWith(floatingLabelBehavior: FloatingLabelBehavior.always),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Kommt eine Reihe dazu, behalten die anderen Eingabe, Fokus und Meldung.
              for (final (i, reihe) in reihen.indexed)
                Padding(
                  key: ValueKey(reihe.name),
                  padding: EdgeInsets.only(
                    top: i == 0
                        ? 0
                        : Mass.abstand20 - (reihe.info ? DatumFeld.infoUeberstand : 0),
                  ),
                  child: reihe,
                ),
            ],
          ),
        ),
        const SizedBox(height: Mass.abstand20),
        if (_fehler case final fehler?) _Fehlerband(fehler, key: _fehlerstelle),
      ],
    );
  }
}

/// Ein Kästchen oder, mit [schalter], ein Schalter und dahinter sein Text. Die Zeile ist
/// so hoch wie ein Feld, beginnt an dessen Kante und nimmt den Klick überall an.
class _Schaltzeile extends StatelessWidget {
  const _Schaltzeile({
    required this.wert,
    required this.text,
    required this.onChanged,
    this.hilfe,
    this.schalter = false,
  });

  final bool wert;
  final String text;
  final String? hilfe;
  final bool schalter;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          // Fokus und Ansage gehören dem Kästchen oder Schalter.
          canRequestFocus: false,
          excludeFromSemantics: true,
          onTap: () => onChanged(!wert),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              children: [
                // Nur so groß wie gezeichnet: Der übliche Rand für den Klick rückte
                // beides von der Kante weg.
                if (schalter)
                  SizedBox(
                    width: 52,
                    height: 32,
                    child: Switch(value: wert, padding: EdgeInsets.zero, onChanged: onChanged),
                  )
                else
                  SizedBox.square(
                    dimension: Checkbox.width,
                    child: Checkbox(value: wert, onChanged: (neu) => onChanged(neu ?? false)),
                  ),
                const SizedBox(width: Mass.abstand12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: AppFarben.textPrimaer),
                      ),
                      if (hilfe case final hilfe?) _Kleintext(hilfe),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Felder nebeneinander, gleich breit. Mit [info] trägt das erste ein Infozeichen: Es
/// steht dann um dessen Überstand höher, und die anderen rücken gleich weit ein.
class _Reihe extends StatelessWidget {
  const _Reihe(this.name, this.felder, {this.info = false});

  /// Woran der Dialog die Reihe wiedererkennt; zu sehen ist er nicht.
  final String name;
  final List<Widget> felder;
  final bool info;

  @override
  Widget build(BuildContext context) => Row(
        // Fehlertexte unter einem Feld sollen die Nachbarfelder nicht verschieben.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, feld) in felder.indexed) ...[
            if (i > 0) const SizedBox(width: Mass.abstand16),
            Expanded(
              child: FocusTraversalGroup(
                child: Padding(
                  padding: EdgeInsets.only(top: info && i > 0 ? DatumFeld.infoUeberstand : 0),
                  child: feld,
                ),
              ),
            ),
          ],
        ],
      );
}

/// Ein Auswahlfeld mit einem Infozeichen hinter der [bezeichnung]. Es beginnt
/// [DatumFeld.infoUeberstand] über dem Rahmen des Felds, wie ein Datumsfeld auch.
class _MitInfo extends StatefulWidget {
  const _MitInfo({required this.bezeichnung, required this.info, required this.feld});

  final String bezeichnung;
  final String info;

  /// Baut das Feld mit dieser Bezeichnung.
  final Widget Function(Widget label) feld;

  @override
  State<_MitInfo> createState() => _MitInfoState();
}

class _MitInfoState extends State<_MitInfo> {
  final _stelle = LayerLink();

  /// Die Bezeichnung steht auf drei Viertel verkleinert über dem Feld; so groß muss
  /// dort sein, was am Ende seine eigene Größe hat.
  static const double _angelegt = Infozeichen.flaeche / 0.75;

  // Das Zeichen liegt über dem Feld und nicht in der Bezeichnung: Außerhalb seines
  // Rahmens nimmt das Feld keine Klicks an. Die Tabulatortaste geht erst ins Feld.
  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: DatumFeld.infoUeberstand),
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: widget.feld(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        widget.bezeichnung,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    CompositedTransformTarget(
                      link: _stelle,
                      child: const SizedBox.square(dimension: _angelegt),
                    ),
                  ],
                )),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: CompositedTransformFollower(
                link: _stelle,
                showWhenUnlinked: false,
                child: SizedBox.square(
                  dimension: _angelegt,
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(2),
                    child: FittedBox(child: Infozeichen(widget.info)),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}
