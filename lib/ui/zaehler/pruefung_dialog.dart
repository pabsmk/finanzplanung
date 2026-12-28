import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/nebenkosten_repository.dart'
    show AbrechnungFehlt, Einsicht, LesbareEckdaten, UnlesbareEckdaten;
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/nebenkosten/nebenkostenfristen.dart';
import '../../domain/nebenkosten/nebenkostentexte.dart';
import '../../domain/termine/termine.dart' show rueckschauTage, terminschluessel;
import '../design/tokens.dart';
import '../termine/termine_anbieter.dart'
    show erledigteTermineProvider, erledigteTermineRepositoryProvider;
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'nebenkosten_anbieter.dart';
import 'nebenkosten_dialoge.dart' show nichtGespeichert;
import 'wohnungen_anbieter.dart';

/// Was an der Prüfung einer Abrechnung eingetragen wird. Eine Einwendung gibt es
/// nur bei einer gemieteten Wohnung.
enum Pruefvorgang { einwendung, abschliessen }

enum _Ausgang { gespeichert, entfernt }

void _melden(ScaffoldMessengerState melder, String text, {SnackBarAction? aktion}) => melder
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(
    // Auch mit „Rückgängig“ verschwindet sie von selbst.
    persist: false,
    content: Text(text),
    action: aktion,
  ));

// ---- Öffnen ----

class _Sperre {
  bool belegt = false;
}

/// Ob gerade ein Dialog oder eine Rückfrage zu einer Prüfung aufgeht oder offen
/// ist.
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

/// Ob die Anbieter zur Abrechnung [id] zeigen, was gerade in der Datenbank steht.
/// Was sich nicht lesen lässt, meldet [nebenkostenuebersichtProvider] selbst.
Future<bool> _wieDatenbank(ProviderContainer container, int id) async {
  final db = container.read(datenbankProvider);
  try {
    final zeile = await (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id)))
        .getSingleOrNull();
    final termine = await db.select(db.erledigteTermine).get();
    final zeilen = container.read(abrechnungszeilenProvider);
    final haken = container.read(erledigteTermineProvider);
    if (zeilen.hasError || haken.hasError) return true;
    // Eine nicht lesbare gleicht ihrer Zeile nie; auf sie wartet niemand.
    if (zeilen.value?.any((a) => a is UnlesbareEckdaten && a.id == id) ?? false) return true;
    final gezeigt = zeilen.value
        ?.whereType<LesbareEckdaten>()
        .where((a) => a.id == id)
        .firstOrNull
        ?.zeile;
    return zeilen.hasValue &&
        haken.hasValue &&
        gezeigt == zeile &&
        setEquals(haken.requireValue.toSet(), termine.toSet());
  } catch (_) {
    return true;
  }
}

/// Die Abrechnung [id], sobald sie geladen ist; gibt es sie nicht oder lässt sie
/// sich nicht lesen, steht das als Meldung da und dies ergibt `null`.
Future<Nebenkostenuebersicht?> _geladen(
  ProviderContainer container,
  ScaffoldMessengerState melder,
  int id,
) async {
  final fertig = Completer<AsyncValue<Abrechnungsliste>>();
  var abgeglichen = false;
  final abo = container.listen(nebenkostenuebersichtProvider, (_, neu) {
    if (abgeglichen && !neu.isLoading && !fertig.isCompleted) fertig.complete(neu);
  });
  final AsyncValue<Abrechnungsliste> stand;
  try {
    // Hat eine Zeit lang niemand zugehört, nennen die Anbieter zuerst einen
    // früheren Stand; der Dialog zeigte dann alte Werte und schriebe sie zurück.
    // Begrenzt, falls eine Quelle hängt.
    var runde = 0;
    do {
      await Future<void>.delayed(Duration.zero);
    } while (!await _wieDatenbank(container, id) && ++runde < 100);
    await Future<void>.delayed(Duration.zero);
    abgeglichen = true;
    final jetzt = abo.read();
    stand = jetzt.isLoading ? await fertig.future : jetzt;
  } finally {
    abo.close();
  }
  final liste = stand.hasError ? null : stand.requireValue;
  if (liste?.mit(id) case final abrechnung?) return abrechnung;
  final fehler = liste == null
      ? stand.error
      : liste.nichtLesbare.where((a) => a.id == id).firstOrNull?.fehler;
  _melden(
    melder,
    fehler == null
        ? '${const AbrechnungFehlt()}'
        : 'Die Nebenkostenabrechnung ließ sich nicht lesen. (${fehlerKurz(fehler)})',
  );
  return null;
}

/// Öffnet „Einwendung festhalten“ oder „Prüfung abschließen“ zur Abrechnung
/// [eckdatenId] und meldet, was geschehen ist; `true`, wenn etwas geschrieben
/// wurde. Der abgehakte Termin und die Karte der Abrechnung führen beide hierher.
Future<bool> zeigePruefungDialog(
  BuildContext context,
  WidgetRef ref, {
  required int eckdatenId,
  required Pruefvorgang vorgang,
}) async {
  // Meldung und „Rückgängig“ wirken auch, wenn inzwischen ein anderes Modul offen
  // ist.
  final melder = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final container = ProviderScope.containerOf(context, listen: false);
  final ergebnis = await _einzeln(container, () async {
    final abrechnung = await _geladen(container, melder, eckdatenId);
    if (abrechnung == null || !context.mounted) return false;
    final mehrere = (container.read(wohnungenProvider).value?.length ?? 0) > 1;
    final ausgang = await showDialog<_Ausgang>(
      context: context,
      builder: (_) => PruefungDialog(
        abrechnung: abrechnung,
        name: [abrechnung.name, if (mehrere) ?abrechnung.wohnung?.name].join(' · '),
        vorgang: vorgang,
      ),
    );
    if (ausgang == _Ausgang.gespeichert && vorgang == Pruefvorgang.einwendung) {
      _melden(melder, 'Die Einwendung ist festgehalten.');
    } else if (ausgang == _Ausgang.gespeichert) {
      final hakenId = switch (abrechnung.prueftermin) {
        final termin? => (await container
                .read(erledigteTermineRepositoryProvider)
                .finde(terminschluessel(termin)))
            ?.id,
        null => null,
      };
      _melden(
        melder,
        'Die Prüfung ist abgeschlossen.',
        aktion: SnackBarAction(
          label: 'Rückgängig',
          onPressed: () => _rueckgaengig(
            container,
            navigator,
            melder,
            eckdatenId,
            hakenId: hakenId,
            // Einen Haken von vorher nähme das mit zurück.
            fragen: abrechnung.haken != null,
          ),
        ),
      );
    }
    return ausgang != null;
  });
  return ergebnis ?? false;
}

/// Öffnet die abgeschlossene Prüfung der Abrechnung [eckdatenId] wieder und nimmt
/// den Haken an ihrem Termin zurück. Ginge dabei eine Notiz verloren, fragt es
/// vorher.
Future<void> pruefungWiederOeffnen(
  BuildContext context,
  WidgetRef ref, {
  required int eckdatenId,
}) =>
    _wiederOeffnen(
      ProviderScope.containerOf(context, listen: false),
      Navigator.of(context, rootNavigator: true),
      ScaffoldMessenger.of(context),
      eckdatenId,
      fragen: true,
    );

/// Nimmt den Abschluss der Prüfung zurück. Ist die Abrechnung [id] inzwischen
/// gelöscht, geht nur noch der Haken [hakenId] weg, falls es ihn gibt. Seine Nummer
/// bleibt ihm, auch wenn ihm das Löschen einen anderen Schlüssel gibt.
Future<void> _rueckgaengig(
  ProviderContainer container,
  NavigatorState navigator,
  ScaffoldMessengerState melder,
  int id, {
  required int? hakenId,
  required bool fragen,
}) async {
  final repo = container.read(erledigteTermineRepositoryProvider);
  final db = container.read(datenbankProvider);
  try {
    // Nur die Nummer: Eine nicht lesbare Abrechnung gibt es noch.
    final nummer = db.nebenkosteneckdaten.id;
    final zeile = await (db.selectOnly(db.nebenkosteneckdaten)
          ..addColumns([nummer])
          ..where(nummer.equals(id)))
        .getSingleOrNull();
    if (zeile == null) {
      if (hakenId != null) await repo.zuruecknehmen(hakenId);
      return;
    }
  } catch (fehler) {
    _melden(melder, nichtGespeichert(fehler));
    return;
  }
  await _wiederOeffnen(container, navigator, melder, id, fragen: fragen);
}

Future<void> _wiederOeffnen(
  ProviderContainer container,
  NavigatorState navigator,
  ScaffoldMessengerState melder,
  int id, {
  required bool fragen,
}) async {
  final repo = container.read(erledigteTermineRepositoryProvider);
  await _einzeln(container, () async {
    if (fragen) {
      final abrechnung = await _geladen(container, melder, id);
      if (abrechnung == null || !navigator.mounted) return;
      final e = abrechnung.ergebnis.eckdaten;
      final mitEinsicht =
          e.gemietet && (e.einsichtVerlangtAm != null || e.einsichtGenommenAm != null);
      if ((e.erledigtNotiz ?? '').trim().isNotEmpty) {
        final ja = await rueckfrage(
          navigator.context,
          titel: 'Prüfung wieder öffnen?',
          text: [
            'Datum und Notiz des Abschlusses gehen verloren.',
            if (abrechnung.haken != null) 'Der Haken am Termin wird zurückgenommen.',
            if (mitEinsicht) 'Die Angaben zur Einsicht bleiben.',
          ].join(' '),
          bestaetigen: 'Wieder öffnen',
          gefuellt: true,
        );
        if (!ja) return;
      }
    }
    try {
      await repo.pruefungOeffnen(id);
      _melden(melder, 'Die Prüfung ist wieder offen.');
    } catch (fehler) {
      _melden(melder, nichtGespeichert(fehler));
    }
  });
}

// ---- Dialog ----

/// Dialog „Einwendung festhalten“, „Einwendung ändern“ oder „Prüfung
/// abschließen“ (Figma: „Dialog · Einwendung festhalten“ und „Dialog · Prüfung
/// abschließen“). Geöffnet wird er mit [zeigePruefungDialog].
class PruefungDialog extends ConsumerStatefulWidget {
  const PruefungDialog({
    super.key,
    required this.abrechnung,
    required this.name,
    required this.vorgang,
  });

  final Nebenkostenuebersicht abrechnung;

  /// Name der Abrechnung, ab zwei Wohnungen mit der ihren.
  final String name;
  final Pruefvorgang vorgang;

  @override
  ConsumerState<PruefungDialog> createState() => _PruefungDialogState();
}

class _PruefungDialogState extends ConsumerState<PruefungDialog> {
  final _formular = GlobalKey<FormState>();
  late final Eckdaten _eckdaten = widget.abrechnung.ergebnis.eckdaten;
  late final bool _einwendung = widget.vorgang == Pruefvorgang.einwendung;

  /// Beim Abschließen gilt, was am schon vorhandenen Haken steht.
  late final _am = _datumfeld(
    (_einwendung
            ? _eckdaten.einwendungAm
            : _eckdaten.erledigtAm ?? widget.abrechnung.haken?.erledigtAm) ??
        ref.read(stichtagProvider),
  )..addListener(_neuZeichnen);
  late final _notiz = TextEditingController(
    text: (_einwendung
            ? _eckdaten.einwendungNotiz
            : _eckdaten.erledigtAm != null
                ? _eckdaten.erledigtNotiz
                : widget.abrechnung.haken?.notiz) ??
        '',
  );
  late final _verlangt = _datumfeld(_eckdaten.einsichtVerlangtAm);
  late final _genommen = _datumfeld(_eckdaten.einsichtGenommenAm);
  String? _fehler;

  DatumController _datumfeld(DateTime? tag) {
    final text = tag == null ? '' : datumText(tag);
    // Eingetragen wird, was schon geschehen ist: „5.12.“ im Januar ist der
    // vergangene Dezember.
    return DatumController(art: Datumsart.vergangen, text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
  }

  void _neuZeichnen() => setState(() {});

  @override
  void initState() {
    super.initState();
    // Das erste Feld bekommt die Schreibmarke; sein Text ist dann markiert.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).nextFocus();
    });
  }

  @override
  void dispose() {
    for (final feld in [_am, _notiz, _verlangt, _genommen]) {
      feld.dispose();
    }
    super.dispose();
  }

  /// Was unter dem ersten Feld zum eingetippten Tag steht, je ein eigener Satz.
  List<String> get _hinweise {
    final tag = _am.datum(ref);
    final zugang = _eckdaten.gemietet ? _eckdaten.erhaltenAm : null;
    final beschluss = _eckdaten.istHausgeld ? _eckdaten.beschlussAm : null;
    bool davor(DateTime? grenze) => tag != null && grenze != null && tagVorbei(tag, grenze);
    return [
      if (davor(zugang)) 'Liegt vor dem Zugang am ${datumText(zugang!)}.',
      if (davor(beschluss)) 'Liegt vor dem Beschluss am ${datumText(beschluss!)}.',
      ?_einwendung ? _zurEinwendungsfrist(zugang, tag) : _zumTermin,
    ];
  }

  static String _zurEinwendungsfrist(DateTime? zugang, DateTime? tag) {
    if (zugang == null) return 'Ohne „Abrechnung erhalten am“ rechnet die App keine Frist.';
    final frist = einwendungsfrist(zugang);
    if (tag == null || !tagVorbei(frist.tag, tag)) {
      return 'Einwendungen beim Vermieter bis ${datumText(frist.tag)}. $textOhneGewaehr';
    }
    return frist.abgelaufen(tag) ? textEinwendungsfristAbgelaufen : textWochenende;
  }

  /// `null` auch dann, wenn der Termin nicht mehr in der Liste steht.
  String? get _zumTermin {
    if (widget.abrechnung.haken != null) {
      return 'Der Termin ist abgehakt. Datum und Notiz sind von dort übernommen.';
    }
    final termin = widget.abrechnung.prueftermin;
    if (termin == null) return null;
    final vorbeiSeit = tageZwischen(termin.tag, ref.read(stichtagProvider));
    return vorbeiSeit > rueckschauTage ? null : 'Der Termin gilt damit als erledigt.';
  }

  String? _nichtInZukunft(DateTime tag) =>
      tagVorbei(ref.read(stichtagProvider), tag) ? 'Das Datum liegt in der Zukunft' : null;

  String? _genommenPruefen(DateTime tag) {
    final verlangt = _verlangt.datum(ref);
    return _nichtInZukunft(tag) ??
        (verlangt != null && tagVorbei(tag, verlangt)
            ? 'Liegt vor dem Tag, an dem du sie verlangt hast'
            : null);
  }

  /// Führt [schreiben] aus und schließt den Dialog mit [ausgang]; scheitert es,
  /// bleibt er mit allen Eingaben offen.
  Future<void> _ausfuehren(Future<void> Function() schreiben, _Ausgang ausgang) async {
    try {
      await schreiben();
    } catch (fehler) {
      if (mounted) setState(() => _fehler = nichtGespeichert(fehler));
      return;
    }
    if (mounted) schliesseDialog(context, ausgang);
  }

  Future<void> _speichern() async {
    // Sonst stünde die alte Meldung neben einem Fehler am Feld.
    setState(() => _fehler = null);
    if (!_formular.currentState!.validate()) return;
    final id = widget.abrechnung.id;
    final am = _am.datum(ref)!;
    final notiz = _notiz.text;
    final Einsicht? einsicht = _eckdaten.gemietet
        ? (verlangtAm: _verlangt.datum(ref), genommenAm: _genommen.datum(ref))
        : null;
    final nebenkosten = ref.read(nebenkostenRepositoryProvider);
    final termine = ref.read(erledigteTermineRepositoryProvider);
    await _ausfuehren(
      () => _einwendung
          ? nebenkosten.halteEinwendungFest(
              eckdatenId: id,
              am: am,
              notiz: notiz,
              einsicht: einsicht,
            )
          : termine.pruefungAbschliessen(
              eckdatenId: id,
              am: am,
              bezeichnung: widget.abrechnung.prueftitel ?? '',
              notiz: notiz,
              einsicht: einsicht,
            ),
      _Ausgang.gespeichert,
    );
  }

  Future<void> _entfernen() async {
    final repo = ref.read(nebenkostenRepositoryProvider);
    final ja = await rueckfrage(
      context,
      titel: 'Einwendung entfernen?',
      text: 'Datum und Notiz der Einwendung gehen verloren.',
      bestaetigen: 'Entfernen',
      kritisch: true,
    );
    if (!ja || !mounted) return;
    setState(() => _fehler = null);
    await _ausfuehren(
      () => repo.entferneEinwendung(widget.abrechnung.id),
      _Ausgang.entfernt,
    );
  }

  /// Die beiden Tage der Einsicht: nebeneinander, bei größerer Schrift untereinander –
  /// in einem halben Feld wäre „Einsicht genommen am“ dann nicht mehr ganz zu lesen.
  List<Widget> _einsicht(BuildContext context, DateTime stichtag) {
    final verlangt = DatumFeld(
      controller: _verlangt,
      bezeichnung: 'Einsicht verlangt am',
      kalenderStart: stichtag,
      pruefen: _nichtInZukunft,
      info: textEinsicht,
    );
    final genommen = DatumFeld(
      controller: _genommen,
      bezeichnung: 'Einsicht genommen am',
      kalenderStart: stichtag,
      pruefen: _genommenPruefen,
      info: textEinsicht,
    );
    if (MediaQuery.textScalerOf(context).scale(1) <= 1) {
      return [
        Formularzeile(felder: [verlangt, genommen]),
      ];
    }
    return [
      Formularzeile(unten: Mass.abstand20 - DatumFeld.infoUeberstand, felder: [verlangt]),
      Formularzeile(felder: [genommen]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    final vorhanden = _einwendung && _eckdaten.einwendungAm != null;
    return Dialograhmen(
      titel: !_einwendung
          ? 'Prüfung abschließen'
          : vorhanden
              ? 'Einwendung ändern'
              : 'Einwendung festhalten',
      formular: _formular,
      speichernText: _einwendung ? 'Festhalten' : 'Abschließen',
      onSpeichern: _speichern,
      nebenaktionText: vorhanden ? 'Einwendung entfernen' : null,
      onNebenaktion: vorhanden ? _entfernen : null,
      kinder: [
        Dialoghinweis(widget.name),
        Formularzeile(felder: [
          DatumFeld(
            controller: _am,
            bezeichnung: _einwendung ? 'Einwendung erhoben am' : 'Abgeschlossen am',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: _nichtInZukunft,
            hilfen: _hinweise,
          ),
        ]),
        Padding(
          // Über den Feldern zur Einsicht ragt das Infozeichen in den Abstand.
          padding: EdgeInsets.only(
            bottom: Mass.abstand20 - (_eckdaten.gemietet ? DatumFeld.infoUeberstand : 0),
          ),
          child: TextFormField(
            controller: _notiz,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: 'Notiz',
              hintText: _einwendung ? 'z. B. was du beanstandest' : 'z. B. was geklärt wurde',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
        ),
        if (_eckdaten.gemietet) ..._einsicht(context, stichtag),
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Hinweisband(typ: StatusTyp.kritisch, text: fehler),
          ),
      ],
    );
  }
}
