import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/bewilligungen_repository.dart';
import '../../data/posten_repository.dart' show Postenart;
import '../../domain/termine/termine.dart' show rueckschauTage;
import '../../domain/zuschuesse/bewilligung.dart';
import '../../domain/zuschuesse/zuschuesse.dart' show kategorieKindergeld;
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../posten/posten_anbieter.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'bewilligungen_anbieter.dart';

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Was Karte und Meldung sagen, wenn sich die Bewilligungen nicht lesen lassen.
String bewilligungenNichtLesbar(Object fehler) =>
    'Die Bewilligungen ließen sich nicht lesen. (${fehlerKurz(fehler)})';

/// Der Text zu einem Fehler beim Schreiben: Was das Repository selbst meldet und
/// dass sich nichts lesen lässt, steht für sich; alles andere bekommt [anfang]
/// davor.
String _schreibfehler(Object fehler, String anfang) => switch (fehler) {
      BewilligungFehlt() ||
      EinnahmeFehlt() ||
      UnbekannteLeistung() ||
      BewilligungUngueltig() ||
      _NichtLesbar() =>
        '$fehler',
      _ => '$anfang (${fehlerKurz(fehler)})',
    };

const _nichtGespeichert = 'Die Bewilligung ließ sich nicht speichern.';
const _nichtGeloescht = 'Die Bewilligung ließ sich nicht löschen.';

void _melden(ScaffoldMessengerState melder, String text) => melder
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

// ---- Öffnen ----

class _Sperre {
  bool belegt = false;
}

/// Ob gerade ein Dialog oder eine Rückfrage zu den Bewilligungen aufgeht oder
/// offen ist.
final _sperreProvider = Provider<_Sperre>((ref) => _Sperre());

/// Führt [vorgang] aus, außer es läuft schon einer: Bis alles gelesen ist, steht
/// noch kein Dialog da, und ein Doppelklick öffnete zwei übereinander.
Future<T?> _einzeln<T>(ProviderContainer container, Future<T> Function() vorgang) async {
  final sperre = container.read(_sperreProvider);
  if (sperre.belegt) return null;
  sperre.belegt = true;
  try {
    return await vorgang();
  } finally {
    sperre.belegt = false;
  }
}

/// Die Übersicht, sobald sie geladen ist – oder ihr Fehler.
Future<AsyncValue<Bewilligungsuebersicht>> _geladen(ProviderContainer container) {
  final fertig = Completer<AsyncValue<Bewilligungsuebersicht>>();
  final abo = container.listen(bewilligungsuebersichtProvider, (_, neu) {
    if (!neu.isLoading && !fertig.isCompleted) fertig.complete(neu);
  }, fireImmediately: true);
  return fertig.future.whenComplete(abo.close);
}

/// Öffnet „Bewilligung eintragen“, mit [vorhanden] „Bewilligung bearbeiten“ und
/// mit [folgeVon] „Folgebescheid eintragen“, sobald alles geladen ist.
///
/// Gibt es zu [folgeVon] genau einen passenden offenen Antrag, füllt der
/// Folgebescheid diesen Eintrag aus, statt einen weiteren anzulegen. Bei einer
/// Leistung, die die App nicht kennt, geschieht nichts. [vorhanden] und
/// [folgeVon] gehören nie zusammen in einen Aufruf.
Future<void> zeigeBewilligung(
  BuildContext context,
  WidgetRef ref, {
  Bewilligung? vorhanden,
  Bewilligung? folgeVon,
}) async {
  assert(vorhanden == null || folgeVon == null);
  final gemeint = vorhanden ?? folgeVon;
  if (gemeint != null && gemeint.art == null) return;
  final melder = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  await _einzeln(container, () async {
    final stand = await _geladen(container);
    if (stand.hasError) {
      _melden(melder, bewilligungenNichtLesbar(stand.error!));
      return;
    }
    final alle = [for (final z in stand.requireValue.zeilen) z.bewilligung];
    // Was der Aufrufer zeigt, kann einen Augenblick älter sein.
    final jetzt = alle.where((b) => b.id == gemeint?.id).firstOrNull;
    if (gemeint != null && jetzt == null) {
      _melden(melder, '${const BewilligungFehlt()}');
      return;
    }
    if (folgeVon != null && jetzt!.zeitraum == null || !context.mounted) return;
    final dialog = folgeVon == null
        ? BewilligungDialog(vorhanden: jetzt)
        : BewilligungDialog(
            vorhanden:
                offenerAntragZu(alle, jetzt!, stichtag: container.read(stichtagProvider)),
            folgeVon: jetzt,
          );
    await showDialog<bool>(context: context, builder: (_) => dialog);
  });
}

// ---- Löschen ----

/// Löscht [bewilligung] nach einer Rückfrage und meldet es; `true`, wenn sie
/// gelöscht ist. Ein Fehler steht als Meldung da.
Future<bool> bewilligungLoeschen(
  BuildContext context,
  WidgetRef ref,
  Bewilligung bewilligung,
) async {
  final melder = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final geloescht = await _einzeln(container, () async {
    try {
      return await _loesche(context, container, bewilligung);
    } catch (fehler) {
      _melden(melder, _schreibfehler(fehler, _nichtGeloescht));
      return false;
    }
  });
  return geloescht ?? false;
}

/// Die Bewilligungen lassen sich gerade nicht lesen; der Grund ist [ursache].
class _NichtLesbar implements Exception {
  const _NichtLesbar(this.ursache);

  final Object ursache;

  @override
  String toString() => bewilligungenNichtLesbar(ursache);
}

/// Fragt nach, löscht und meldet es. `false` heißt abgebrochen; was scheitert,
/// wirft.
Future<bool> _loesche(
  BuildContext context,
  ProviderContainer container,
  Bewilligung bewilligung,
) async {
  final melder = ScaffoldMessenger.of(context);
  final stand = await _geladen(container);
  if (stand.hasError) throw _NichtLesbar(stand.error!);
  final zeile =
      stand.requireValue.zeilen.where((z) => z.bewilligung.id == bewilligung.id).firstOrNull;
  if (zeile == null) throw const BewilligungFehlt();
  if (!context.mounted) return false;
  final frage = _loeschfrage(
    stand.requireValue.zeilen,
    zeile,
    stichtag: container.read(stichtagProvider),
  );
  if (!await loeschenBestaetigen(context, 'Bewilligung löschen?', frage)) return false;
  await container.read(bewilligungenRepositoryProvider).loeschen(bewilligung.id);
  _melden(melder, 'Bewilligung gelöscht.');
  return true;
}

/// Was mit [zeile] verschwindet, was bleibt und was wiederkommt.
String _loeschfrage(
  List<Bewilligungszeile> zeilen,
  Bewilligungszeile zeile, {
  required DateTime stichtag,
}) {
  final b = zeile.bewilligung;
  final art = b.art;
  final vorher = _erinnerungen(zeilen, stichtag);
  final danach = _erinnerungen([
    for (final z in zeilen)
      if (z.bewilligung.id != b.id) z,
  ], stichtag);
  return [
    if (art == null)
      'Der Eintrag zu einer Leistung, die diese Version nicht kennt, wird gelöscht.'
    else if (b.zeitraum case final z?)
      '${art.bezeichnung} vom ${datumText(z.von)} bis ${datumText(z.bis)} wird gelöscht.'
    else
      'Der Eintrag zu ${art.bezeichnung} wird gelöscht.',
    if (vorher.contains(b.id)) 'Die Erinnerung zu dieser Bewilligung entfällt.',
    if (zeile.einnahme is Einnahmename) 'Die Einnahme im Jahresplan bleibt.',
    if (danach.difference(vorher).isNotEmpty) 'Die Erinnerung zum Bescheid davor kommt wieder.',
  ].join(' ');
}

/// Die Nummern unter [zeilen], zu denen der Termin am Ende noch besteht: ohne
/// Folgebescheid, nicht abgehakt und nicht länger vorbei als die Rückschau.
Set<int> _erinnerungen(List<Bewilligungszeile> zeilen, DateTime stichtag) {
  final abgehakt = {
    for (final z in zeilen)
      if (z.abgehakt) z.bewilligung.id,
  };
  final termine = weiterantraege(
    [for (final z in zeilen) z.bewilligung],
    stichtag: stichtag,
    abgehakt: abgehakt,
  );
  return {
    for (final t in termine)
      if (!abgehakt.contains(t.bewilligungId) &&
          !nurDatum(stichtag).isAfter(plusTage(t.tag, rueckschauTage)))
        t.bewilligungId,
  };
}

// ---- Dialog ----

/// Dialog zu einem Antrag oder Bescheid (Figma: „Dialog · Bewilligung
/// eintragen“).
///
/// Mit [vorhanden] ändert er diesen Eintrag, mit [folgeVon] trägt er den
/// Bescheid danach ein – mit beiden füllt er den Antrag [vorhanden] als
/// Folgebescheid zu [folgeVon] aus.
///
/// Schließt mit `true` nach dem Speichern oder Löschen, sonst mit `null`.
/// Scheitert das Schreiben, bleibt er offen und nennt den Fehler.
class BewilligungDialog extends ConsumerStatefulWidget {
  const BewilligungDialog({super.key, this.vorhanden, this.folgeVon});

  final Bewilligung? vorhanden;
  final Bewilligung? folgeVon;

  @override
  ConsumerState<BewilligungDialog> createState() => _BewilligungDialogState();
}

class _BewilligungDialogState extends ConsumerState<BewilligungDialog> {
  final _formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  late Bewilligungsart? _art = (widget.folgeVon ?? widget.vorhanden)?.art;
  late final _beantragt = _datum(Datumsart.vergangen, widget.vorhanden?.beantragtAm);
  late final _bescheid = _datum(Datumsart.vergangen, widget.vorhanden?.bescheidVom);
  late final _von = _datum(
    Datumsart.frei,
    switch (widget.folgeVon?.zeitraum) {
      final z? => plusTage(z.bis, 1),
      null => widget.vorhanden?.von,
    },
  );
  late final _bis = _datum(Datumsart.frei, widget.vorhanden?.bis);
  late final _betrag = TextEditingController(
    text: switch (widget.vorhanden?.gueltigerBetrag) {
      final b? => zahlText(b),
      null => '',
    },
  );
  late final _notiz = TextEditingController(text: widget.vorhanden?.notiz);

  /// Der zuletzt geladene Stand. Während neu geladen wird, bleibt er sichtbar,
  /// gespeichert wird damit nicht.
  List<Bewilligung> _alle = const [];

  /// Die Einnahmen zur Auswahl; `null`, wenn sie sich nicht lesen lassen.
  List<PostenMitStand>? _einnahmen;

  /// Alles ist geladen; sonst sind die Knöpfe gesperrt.
  bool _bereit = false;

  /// Der Grund, wenn sich die Bewilligungen nicht lesen lassen.
  Object? _lesefehler;

  /// Die gewählte Einnahme. Es kann sie inzwischen nicht mehr geben, siehe
  /// [_auswahl].
  int? _einnahmeId;

  static DatumController _datum(Datumsart art, DateTime? tag) =>
      DatumController(art: art, text: tag == null ? '' : datumText(tag));

  bool get _bearbeiten => widget.vorhanden != null && widget.folgeVon == null;

  bool _gibtEs(int? einnahme) =>
      einnahme != null && (_einnahmen?.any((e) => e.posten.id == einnahme) ?? false);

  /// Die gewählte Einnahme, solange es sie gibt.
  int? get _auswahl => _gibtEs(_einnahmeId) ? _einnahmeId : null;

  @override
  void initState() {
    super.initState();
    _uebernimm(ref.read(bewilligungsuebersichtProvider), ref.read(_einnahmenquelle));
    final gespeichert = widget.vorhanden?.einnahmeId;
    final vorige = widget.folgeVon?.einnahmeId;
    _einnahmeId = !_gibtEs(gespeichert) && _gibtEs(vorige) ? vorige : gespeichert;
    // Die Schreibmarke steht nach dem ersten Bild im ersten Feld.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).nextFocus();
    });
  }

  @override
  void dispose() {
    for (final c in [_beantragt, _bescheid, _von, _bis, _betrag, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  static final _einnahmenquelle = postenuebersichtProvider(Postenart.einnahme);

  void _uebernimm(
    AsyncValue<Bewilligungsuebersicht> stand,
    AsyncValue<List<PostenMitStand>> einnahmen,
  ) {
    _bereit = !stand.isLoading && !stand.hasError;
    _lesefehler = stand.isLoading ? null : stand.error;
    if (!_bereit) return;
    final uebersicht = stand.requireValue;
    _alle = [for (final z in uebersicht.zeilen) z.bewilligung];
    _einnahmen =
        uebersicht.einnahmefehler == null ? _sortiert(einnahmen.requireValue) : null;
  }

  /// Zuerst die Einnahmen, unter denen die Leistungen gewöhnlich stehen.
  static List<PostenMitStand> _sortiert(List<PostenMitStand> einnahmen) {
    int rang(PostenMitStand e) => e.posten.kategorie == kategorieKindergeld ? 0 : 1;
    int nachBeginn(DateTime? a, DateTime? b) => a == null || b == null
        ? (a == null ? 0 : 1) - (b == null ? 0 : 1)
        : a.compareTo(b);
    return [
      for (final e in einnahmen)
        if (e.posten.id != null) e,
    ]..sort((a, b) {
        final schritte = [
          rang(a) - rang(b),
          a.posten.bezeichnung.toLowerCase().compareTo(b.posten.bezeichnung.toLowerCase()),
          nachBeginn(a.posten.beginn, b.posten.beginn),
          a.posten.id! - b.posten.id!,
        ];
        return schritte.firstWhere((s) => s != 0, orElse: () => 0);
      });
  }

  // ---- Speichern und Löschen ----

  /// Führt [vorgang] aus und schließt den Dialog, wenn er `true` ergibt. Ein
  /// Fehler steht danach in der Fehlerzeile, mit [anfang].
  Future<void> _ausfuehren(String anfang, Future<bool> Function() vorgang) async {
    try {
      final fertig = await vorgang();
      if (!fertig || !mounted) return;
      // Ausgeblendet ist der Dialog noch da, und pop träfe die Seite darunter.
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      // Eine Auswahl oder ein Kalender, während des Schreibens geöffnet, liegt
      // noch darüber.
      Navigator.of(context)
        ..popUntil((r) => identical(r, route))
        ..pop(true);
    } catch (fehler) {
      if (!mounted) return;
      setState(() => _fehler = _schreibfehler(fehler, anfang));
      postenfehlerInsBild(_fehlerstelle);
    }
  }

  Future<void> _speichern() async {
    setState(() => _fehler = null);
    if (!formularGueltig(_formular)) return;
    await _ausfuehren(_nichtGespeichert, () async {
      final art = _art!;
      final von = _von.datum(ref);
      final bis = _bis.datum(ref);
      final gruende = _rueckfragegruende(art, von, bis);
      if (gruende.isNotEmpty &&
          !await trotzdemSpeichern(context, 'Bewilligung trotzdem speichern?', gruende)) {
        return false;
      }
      if (!mounted) return false;
      await ref.read(bewilligungenRepositoryProvider).speichern(
            id: widget.vorhanden?.id,
            art: art,
            von: von,
            bis: bis,
            betragMonat: zahlAusText(_betrag.text),
            beantragtAm: _beantragt.datum(ref),
            bescheidVom: _bescheid.datum(ref),
            // Ohne Auswahl bleibt, was gespeichert ist – auch ein Verweis, zu dem
            // es die Einnahme vielleicht nicht mehr gibt.
            einnahmeId: _einnahmen == null ? widget.vorhanden?.einnahmeId : _auswahl,
            notiz: _notiz.text,
            stichtag: ref.read(stichtagProvider),
          );
      return true;
    });
  }

  /// Was am Zeitraum ungewöhnlich ist. Wer an einem Eintrag etwas anderes
  /// ändert, hat ihn schon bestätigt und wird nicht noch einmal gefragt.
  List<String> _rueckfragegruende(Bewilligungsart art, DateTime? von, DateTime? bis) {
    if (von == null || bis == null) return const [];
    final id = widget.vorhanden?.id;
    final bisher = _alle.where((b) => b.id == id).firstOrNull ?? widget.vorhanden;
    if (bisher != null && bisher.art == art && bisher.von == von && bisher.bis == bis) {
      return const [];
    }
    final andere = ueberschneidung(_alle, art: art, von: von, bis: bis, ausser: id)?.zeitraum;
    return [
      if (laengerAls24Monate(von, bis))
        'Der Zeitraum ist länger als 24 Monate. Prüfe die Tage im Bescheid.',
      if (andere != null)
        'Für „${art.bezeichnung}“ ist vom ${datumText(andere.von)} bis '
            '${datumText(andere.bis)} schon ein Bescheid eingetragen. Gelten beide zugleich, '
            'etwa für zwei Personen, zählt die App die Beträge zusammen. Ersetzt der neue '
            'Bescheid den alten, lass den alten am Tag davor enden.',
    ];
  }

  Future<void> _loeschen() async {
    setState(() => _fehler = null);
    await _ausfuehren(
      _nichtGeloescht,
      () => _loesche(
        context,
        ProviderScope.containerOf(context, listen: false),
        widget.vorhanden!,
      ),
    );
  }

  // ---- Prüfungen an den Feldern ----

  static bool _leer(TextEditingController c) => c.text.trim().isEmpty;

  String? _nichtInZukunft(DateTime tag) =>
      tag.isAfter(ref.read(stichtagProvider)) ? 'Das Datum liegt in der Zukunft' : null;

  /// Der Fehler am leeren Tag eines Zeitraums, dessen [anderer] Tag dasteht.
  static String? _beideTage(TextEditingController anderer) =>
      _leer(anderer) ? null : 'Trag beide Tage ein oder lass beide leer';

  // ---- Aufbau ----

  String get _titel => widget.folgeVon != null
      ? 'Folgebescheid eintragen'
      : _bearbeiten
          ? 'Bewilligung bearbeiten'
          : 'Bewilligung eintragen';

  String get _einleitung {
    if (widget.folgeVon == null) {
      return 'Übernimm die Angaben aus deinem Bescheid. Ist nur der Antrag gestellt, reichen '
          'Leistung und Antragsdatum; kommt der Bescheid, trag ihn mit „Bearbeiten …“ in '
          'denselben Eintrag ein.';
    }
    final antrag = widget.vorhanden?.beantragtAm;
    return antrag == null
        ? 'Übernimm die Angaben aus dem neuen Bescheid.'
        : 'Der Antrag vom ${datumText(antrag)} ist schon eingetragen. Ergänze hier die Angaben '
            'aus dem neuen Bescheid.';
  }

  /// Der erste Satz unter dem Zeitraum. Von zwölf Monaten ist nur beim Wohngeld
  /// die Rede; sonst zählt allein, was im Bescheid steht.
  String get _zeitraumhinweis => _art == Bewilligungsart.wohngeld
      ? 'Die Behörde kann kürzer oder länger als zwölf Monate bewilligen.'
      : 'Übernimm beide Tage aus deinem Bescheid.';

  Widget _satz(String text, {double abstand = Mass.abstand20}) => Padding(
        padding: EdgeInsets.only(bottom: abstand),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      );

  static String _einnahmetext(PostenMitStand e) => [
        e.posten.bezeichnung,
        '${euro(e.betragAmStichtag)} ${e.posten.intervall}',
        if (e.posten.ende case final ende?) 'bis ${datumText(ende)}',
      ].join(' · ');

  Widget _einnahmefeld() {
    final einnahmen = _einnahmen;
    final gespeichert = widget.vorhanden?.einnahmeId;
    final auswahl = _auswahl;
    final verweisTot = einnahmen != null &&
        auswahl == null &&
        [_einnahmeId, gespeichert].any((id) => id != null && !_gibtEs(id));
    final hilfe = einnahmen == null
        ? widget.vorhanden != null
            ? 'Die Einnahmen ließen sich nicht lesen. Die Verknüpfung bleibt, wie sie ist.'
            : 'Die Einnahmen ließen sich nicht lesen. Verknüpfen kannst du später.'
        : verweisTot
            ? 'Die bisher verknüpfte Einnahme gibt es nicht mehr. Mit „Speichern“ entfällt der '
                'Verweis.'
            : null;
    return DropdownButtonFormField<int?>(
      isExpanded: true,
      icon: _pfeil,
      initialValue: auswahl,
      decoration: InputDecoration(
        labelText: 'Einnahme im Jahresplan',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        helperText: hilfe,
        helperMaxLines: 3,
        // Auch am gesperrten Feld lesbar: Der Satz sagt, warum es gesperrt ist.
        helperStyle:
            Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      ),
      items: [
        DropdownMenuItem(
          // Ist eine verknüpft, aber keine lesbar, wäre „Keine Einnahme“ falsch.
          child: Text(einnahmen == null && gespeichert != null ? '' : 'Keine Einnahme'),
        ),
        for (final e in einnahmen ?? const <PostenMitStand>[])
          DropdownMenuItem(
            value: e.posten.id,
            child: Tooltip(
              message: _einnahmetext(e),
              excludeFromSemantics: true,
              child: Text(_einnahmetext(e), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
      ],
      onChanged: einnahmen == null ? null : (id) => setState(() => _einnahmeId = id),
    );
  }

  @override
  Widget build(BuildContext context) {
    _uebernimm(ref.watch(bewilligungsuebersichtProvider), ref.watch(_einnahmenquelle));
    final stichtag = ref.watch(stichtagProvider);
    final lesefehler = _lesefehler;
    final fehler = lesefehler == null ? _fehler : bewilligungenNichtLesbar(lesefehler);

    return Dialograhmen(
      titel: _titel,
      formular: _formular,
      breite: 608,
      onSpeichern: _bereit ? _speichern : null,
      onLoeschen: _bearbeiten ? _loeschen : null,
      kinder: [
        Dialoghinweis(_einleitung),
        Formularzeile(felder: [
          DropdownButtonFormField<Bewilligungsart>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _art,
            hint: const Text('Bitte wählen'),
            decoration: const InputDecoration(
              labelText: 'Leistung',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
            items: [
              for (final a in Bewilligungsart.values)
                DropdownMenuItem(
                  value: a,
                  child: Text(a.bezeichnung, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (a) => setState(() => _art = a),
            validator: (a) => a == null ? 'Wähle eine Leistung' : null,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _beantragt,
            bezeichnung: 'Beantragt am',
            kalenderStart: stichtag,
            hilfe: 'leer = nicht eingetragen',
            pruefen: _nichtInZukunft,
            leerPruefen: () => [_bescheid, _von, _bis].every(_leer)
                ? 'Trag Antrag, Bescheid oder Zeitraum ein'
                : null,
          ),
          DatumFeld(
            controller: _bescheid,
            bezeichnung: 'Bescheid vom',
            kalenderStart: stichtag,
            hilfe: 'leer = noch kein Bescheid',
            pruefen: _nichtInZukunft,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _von,
            bezeichnung: 'Bewilligt von',
            kalenderStart: stichtag,
            hilfe: 'erster Tag laut Bescheid',
            leerPruefen: () => _beideTage(_bis),
          ),
          // Der Kalender beginnt beim ersten Tag, sobald einer dasteht.
          ListenableBuilder(
            listenable: _von,
            builder: (context, _) => DatumFeld(
              controller: _bis,
              bezeichnung: 'Bewilligt bis',
              kalenderStart: _von.datum(ref) ?? stichtag,
              hilfe: 'letzter Tag laut Bescheid',
              leerPruefen: () => _beideTage(_von),
              pruefen: (bis) => switch (_von.datum(ref)) {
                final von? when bis.isBefore(von) => 'Das Ende liegt vor dem Beginn',
                _ => null,
              },
            ),
          ),
        ]),
        _satz(
          '$_zeitraumhinweis Wurde der Antrag abgelehnt, lass den Zeitraum leer und trag '
          '„Bescheid vom“ und eine Notiz ein.',
          abstand: Mass.abstand8,
        ),
        _satz(
          'Ändert ein neuer Bescheid den Betrag mitten im Zeitraum, lass den alten Eintrag am '
          'Tag davor enden und trag den neuen Bescheid als eigenen Eintrag ein.',
        ),
        Formularzeile(felder: [
          Betragsfeld(
            controller: _betrag,
            bezeichnung: 'Betrag im Monat',
            hilfe: 'leer = nicht eingetragen',
            leerErlaubt: true,
            begrenzt: true,
            negativText: 'Der Betrag darf nicht negativ sein',
          ),
          const SizedBox(),
        ]),
        _einnahmefeld(),
        const SizedBox(height: Mass.abstand8),
        _satz(
          'Die App verknüpft nur. Betrag und Zeitraum der Einnahme änderst du unter „Einnahmen '
          '& Ausgaben“ selbst.',
        ),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(
              labelText: 'Notiz',
              helperText: 'z. B. für wen der Bescheid gilt oder „abgelehnt“',
            ),
          ),
        ]),
        if (_bearbeiten && widget.vorhanden?.zeitraum != null)
          _satz(
            'Änderst du „Bewilligt bis“, steht der Termin dazu wieder offen, auch wenn du ihn '
            'schon abgehakt hast.',
          ),
        if (fehler != null)
          Padding(
            key: _fehlerstelle,
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              fehler,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppFarben.statusKritisch),
            ),
          ),
      ],
    );
  }
}
