import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/nebenkosten/quote.dart';
import '../../domain/zaehler/tausch.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'abschluss_dialog.dart' show istLangerZeitraum, langerZeitraumText;
import 'dialogfehler.dart';
import 'wohnung_dialoge.dart' show wohnungenNichtLesbar;
import 'wohnungen_anbieter.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

/// Dialog für eine Lieferung in einen Vorrat (Figma: „Dialog · Lieferung
/// erfassen“).
class LieferungDialog extends ConsumerStatefulWidget {
  const LieferungDialog({super.key, required this.vorraete, this.bisher, this.vorgabeZaehlerId});

  /// Die Vorräte zur Auswahl; mindestens einer.
  final List<ZaehlerZeile> vorraete;

  /// Die zu bearbeitende Lieferung; `null` erfasst eine neue.
  final LieferungZeile? bisher;
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<LieferungDialog> createState() => _LieferungDialogState();
}

class _LieferungDialogState extends ConsumerState<LieferungDialog> with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.vorraete.first.id;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _menge = Wertcontroller(widget.bisher?.menge);
  late final _betrag = Wertcontroller(widget.bisher?.betrag);
  final _bestand = Wertcontroller();
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);

  @override
  void dispose() {
    for (final c in [_datum, _menge, _betrag, _bestand, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Ein geänderter Tag liegt höchstens am letzten Tag des Vorrats.
  String? _datumPruefen(DateTime tag) {
    final bisher = widget.bisher;
    final vorrat = widget.vorraete.where((z) => z.id == _zaehlerId).firstOrNull;
    if (vorrat == null || (bisher?.zaehlerId == _zaehlerId && bisher?.datum == tag)) return null;
    return tagesgrenzeText(frischeZeile(vorrat), tag);
  }

  Future<void> _speichern() async {
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    final gelungen = await schreibeAm(
      _zaehlerId,
      () => ref.read(zaehlerRepositoryProvider).speichereLieferung(
            zaehlerId: _zaehlerId,
            datum: _datum.datum(ref)!,
            menge: _menge.wert!,
            betrag: _betrag.wert!,
            notiz: _notiz.text.trim(),
            bestandDanach: _bestand.wert,
            id: widget.bisher?.id,
          ),
      eintrag: Zaehlereintrag.lieferung,
      id: widget.bisher?.id,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final vorrat = widget.vorraete.where((z) => z.id == bisher.zaehlerId).firstOrNull;
    final name = vorrat == null ? '' : ' für „${vorrat.name}“';
    final ja = await loeschenBestaetigen(
      context,
      'Lieferung löschen?',
      'Die Lieferung vom ${datumText(bisher.datum)}$name '
          '(${mengeText(bisher.menge, vorrat?.einheit ?? '')}, ${euro(bisher.betrag)}) wird '
          'gelöscht. Ein Bestand, der mit ihr als Ablesung gespeichert wurde, bleibt stehen.',
    );
    if (!ja || !mounted) return;
    final gelungen = await schreibe(
      () => ref.read(zaehlerRepositoryProvider).loescheLieferung(bisher.id),
      text: nichtGeloescht,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    final einheit =
        widget.vorraete.where((z) => z.id == _zaehlerId).firstOrNull?.einheit ?? '';
    return Dialograhmen(
      titel: widget.bisher == null ? 'Lieferung erfassen' : 'Lieferung bearbeiten',
      formular: _formular,
      onSpeichern: schreibt ? null : _speichern,
      onLoeschen: widget.bisher == null || schreibt ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          Zaehlerauswahl(
            zaehler: widget.vorraete,
            gewaehlt: _zaehlerId,
            bezeichnung: 'Vorrat',
            wohnungsnamen: wohnungsnamenVon(
              ref.watch(wohnungswahlProvider).value,
              widget.vorraete,
            ),
            onChanged: (id) => setState(() => _zaehlerId = id),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _datum,
            bezeichnung: 'Datum',
            kalenderStart: ref.watch(stichtagProvider),
            pflicht: true,
            pruefen: _datumPruefen,
          ),
          Zahlenfeld(
            controller: _menge,
            bezeichnung: 'Menge',
            einheit: einheit,
            pflicht: true,
            autofocus: widget.bisher == null,
          ),
        ]),
        Formularzeile(felder: [
          Zahlenfeld(controller: _betrag, bezeichnung: 'Betrag', einheit: '€', pflicht: true),
          Zahlenfeld(
            controller: _bestand,
            bezeichnung: 'Bestand danach',
            einheit: einheit,
            hilfe: 'freiwillig – wird als Ablesung gespeichert',
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_menge, _betrag]),
          builder: (context, _) {
            final menge = _menge.wert ?? 0;
            final betrag = _betrag.wert;
            if (menge <= 0 || betrag == null) return const SizedBox.shrink();
            final preis = preisJeEinheit(betrag / menge, inCent: false, einheit: einheit);
            return Dialogfusstext(
              'Entspricht $preis. Der Verbrauch wird zum Durchschnittspreis dessen bewertet, '
              'was im Lager ist.',
            );
          },
        ),
        ...fehlerband,
      ],
    );
  }
}

/// Dialog, der eine Jahresabrechnung festhält (Figma: „Dialog · Abrechnung
/// festhalten“).
class ZaehlerabrechnungDialog extends ConsumerStatefulWidget {
  const ZaehlerabrechnungDialog({
    super.key,
    required this.zaehler,
    this.bisher,
    this.vorgabeZaehlerId,
    this.danach = const [],
    this.vorgabeBis,
  });

  /// Die Zähler zur Auswahl; mindestens einer.
  final List<ZaehlerMitStand> zaehler;

  /// Die zu bearbeitende Abrechnung; `null` hält eine neue fest.
  final ZaehlerabrechnungZeile? bisher;
  final int? vorgabeZaehlerId;

  /// Zähler, die der Dialog nach dem Speichern der Reihe nach anbietet. Der
  /// gerade gewählte darf dabei sein: Er kommt nicht noch einmal, aber wieder an
  /// die Reihe, wenn jemand zuerst einen anderen wählt.
  final List<int> danach;

  /// Letzter Tag einer neuen Abrechnung; ohne Angabe das Ende des Jahres.
  final DateTime? vorgabeBis;

  @override
  ConsumerState<ZaehlerabrechnungDialog> createState() => _ZaehlerabrechnungDialogState();
}

class _ZaehlerabrechnungDialogState extends ConsumerState<ZaehlerabrechnungDialog>
    with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  final _anfangDesDialogs = GlobalKey();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.zeile.id;
  final _von = TextEditingController();
  final _bis = TextEditingController();
  final _anfang = Wertcontroller();
  final _ende = Wertcontroller();
  late final _kosten = Wertcontroller(widget.bisher?.kosten);
  late final _abschlaege = Wertcontroller(widget.bisher?.abschlaege);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);

  /// Die schon festgehaltenen Zähler aus [ZaehlerabrechnungDialog.danach].
  final _erledigt = <int>[];

  /// Die Stellung des Schalters, sobald ihn jemand bewegt hat.
  bool? _anteilGewaehlt;

  ZaehlerMitStand get _z => widget.zaehler.firstWhere((z) => z.zeile.id == _zaehlerId);

  /// Der Zähler von jetzt, mit dem die Zeilen unter den Feldern rechnen.
  late ZaehlerMitStand _aktuell = _z;

  /// Die Zähler, die nach dem jetzigen noch folgen.
  List<int> get _folgende => [
        for (final id in widget.danach)
          if (id != _zaehlerId &&
              !_erledigt.contains(id) &&
              widget.zaehler.any((z) => z.zeile.id == id))
            id,
      ];

  @override
  void initState() {
    super.initState();
    _vorbelegen();
  }

  @override
  void dispose() {
    for (final c in [_von, _bis, _anfang, _ende, _kosten, _abschlaege, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Zeitraum und Stände: beim Bearbeiten die der Abrechnung, sonst das
  /// laufende Abrechnungsjahr des Zählers mit der Ablesung zum Jahresende.
  void _vorbelegen() {
    final a = widget.bisher;
    if (a != null) {
      _von.text = datumText(a.von);
      _bis.text = datumText(a.bis);
      _anfang.wert = a.anfangsstand;
      _ende.wert = a.endstand;
      return;
    }
    final z = _z;
    final von = z.zeile.abrechnungsbeginn;
    final bis = widget.vorgabeBis ?? (von == null ? null : plusTage(edate(von, 12), -1));
    _von.text = von == null ? '' : datumText(von);
    _bis.text = bis == null ? '' : datumText(bis);
    _anfang.wert = z.zeile.standBeiBeginn;
    _ende.wert = _ablesungAm(z, bis)?.stand;
  }

  static ZaehlerstandZeile? _ablesungAm(ZaehlerMitStand z, DateTime? tag) =>
      z.ablesungen.where((a) => a.zeile.datum == tag).firstOrNull?.zeile;

  /// Die lesbaren Eingaben; `null`, solange etwas fehlt oder das Ende vor dem
  /// Beginn liegt.
  ({DateTime von, DateTime bis, double anfang, double ende})? get _eingabe {
    final von = datumAusFeld(ref, _von.text);
    final bis = datumAusFeld(ref, _bis.text);
    final anfang = _anfang.wert;
    final ende = _ende.wert;
    if (von == null || bis == null || anfang == null || ende == null || bis.isBefore(von)) {
      return null;
    }
    return (von: von, bis: bis, anfang: anfang, ende: ende);
  }

  /// Die Abrechnung, die der Dialog ändert oder löscht, wie sie an [z] steht.
  ZaehlerabrechnungZeile? _bisher(ZaehlerMitStand z) =>
      z.abrechnungszeilen.where((a) => a.id == widget.bisher?.id).firstOrNull ?? widget.bisher;

  /// Was das Speichern mit diesem Ende an den Ablesungen von [z] ändert.
  Ablesungsfolge _folge(ZaehlerMitStand z, DateTime bis, double ende) {
    final a = _bisher(z);
    return ablesungenNachAbrechnung(
      vorher: [for (final s in z.ablesungen) ZaehlerRepository.alsAblesung(s.zeile)],
      bis: bis,
      endstand: ende,
      bisher: a == null ? null : (bis: a.bis, endstand: a.endstand),
      abgeschlossenAm: z.zeile.abgeschlossenAm,
      istVorrat: z.zeile.istVorrat,
      andereEnden: [for (final andere in _andere(z)) andere.bis],
    );
  }

  /// Die übrigen Abrechnungen des Zählers.
  Iterable<ZaehlerabrechnungZeile> _andere(ZaehlerMitStand z) =>
      z.abrechnungszeilen.where((a) => a.id != widget.bisher?.id);

  static Iterable<Rohablesung> _rohablesungen(ZaehlerMitStand z) =>
      z.ablesungen.map((a) => ZaehlerRepository.alsRohablesung(a.zeile));

  /// Gerechnet wird mit den Ablesungen, die nach dem Speichern dastehen: Sonst
  /// nennte der Dialog andere Kosten als danach die Tabelle.
  Abrechnungsvergleich? _vergleich(ZaehlerMitStand z) => switch (_eingabe) {
        null => null,
        final e => z.rechneNach(
            von: e.von,
            bis: e.bis,
            anfangsstand: e.anfang,
            endstand: e.ende,
            kosten: _kosten.wert,
            abschlaege: _abschlaege.wert,
            mitAblesungen: _folge(z, e.bis, e.ende).danach,
          ),
      };

  // ---- Anteil ----

  /// Der Anteil, den die Abrechnung bekäme: der schon festgehaltene, sonst der
  /// der Wohnung; `null`: Es gibt nichts zu schalten.
  double? _quote(Wohnungswahl? wahl) =>
      geltendeQuote(widget.bisher?.quote) ??
      wahl?.alle.where((w) => w.id == _z.zeile.objektId).firstOrNull?.wirksameQuote;

  bool get _mitAnteil =>
      _anteilGewaehlt ??
      (widget.bisher == null
          ? _z.zeile.mitQuote == true
          : geltendeQuote(widget.bisher!.quote) != null);

  /// Ob die Wohnungen fehlen, aus denen der Anteil käme: bei einer neuen
  /// Abrechnung immer, bei einer festgehaltenen erst, wenn jemand den Schalter
  /// eingeschaltet hat. Gespeichert würde sonst ohne Anteil.
  bool _anteilUnbekannt(Wohnungswahl? wahl) =>
      (wahl == null || !wahl.kannZuordnen) &&
      (widget.bisher == null || (_anteilGewaehlt == true && _quote(wahl) == null));

  // ---- Speichern ----

  /// Was vor dem Speichern noch einmal gefragt wird. Wer an Zeitraum und Ständen
  /// nichts ändert, wird nicht gefragt.
  List<String> _gruende(ZaehlerMitStand z) {
    final (:von, :bis, :anfang, :ende) = _eingabe!;
    final a = widget.bisher;
    if (a != null &&
        a.von == von &&
        a.bis == bis &&
        a.anfangsstand == anfang &&
        a.endstand == ende) {
      return const [];
    }
    final einheit = z.zeile.einheit;
    final ablesung = _ablesungAm(z, bis);
    // Die Ablesung aus dieser Abrechnung folgt dem neuen Endstand.
    final eigene = _folge(z, bis, ende).folgt != null;
    return [
      if (_vergleich(z)!.verbrauch < 0)
        'Der Stand am Ende liegt unter dem Stand zu Beginn. Wurde der Zähler getauscht, trag '
            'zuerst die Ablesung vom Tag des Wechsels ein.',
      if (ablesung != null && !eigene && (ablesung.stand - ende).abs() > 1e-9)
        'Am ${datumText(bis)} sind ${mengeText(ablesung.stand, einheit)} abgelesen, hier stehen '
            '${mengeText(ende, einheit)}. Die Ablesung bleibt, wie sie ist.',
      for (final andere in _andere(z))
        if (!andere.von.isAfter(bis) && !andere.bis.isBefore(von))
          'Der Zeitraum überschneidet sich mit der Abrechnung '
              '${zeitraumText(andere.von, andere.bis)}.',
    ];
  }

  Future<void> _speichern() async {
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    final wahl = ref.read(wohnungswahlProvider).value;
    final bisher = widget.bisher;
    if (_anteilUnbekannt(wahl)) return;
    final gruende = _gruende(frisch(_z));
    if (gruende.isNotEmpty) {
      final ja = await trotzdemSpeichern(context, 'Abrechnung trotzdem speichern?', gruende);
      if (!ja || !mounted) return;
    }
    final (:von, :bis, :anfang, :ende) = _eingabe!;
    final gelungen = await schreibeAm(
      _zaehlerId,
      () => ref.read(zaehlerRepositoryProvider).speichereAbrechnung(
            zaehlerId: _zaehlerId,
            von: von,
            bis: bis,
            anfangsstand: anfang,
            endstand: ende,
            kosten: _kosten.wert,
            abschlaege: _abschlaege.wert,
            notiz: _notiz.text.trim(),
            // Eine festgehaltene behält ihren Anteil, bis ihn jemand umstellt.
            quote: bisher != null && _anteilGewaehlt == null
                ? const Value.absent()
                : Value(_mitAnteil ? _quote(wahl) : null),
            id: bisher?.id,
          ),
      eintrag: Zaehlereintrag.abrechnung,
      id: bisher?.id,
    );
    if (!gelungen || !mounted) return;
    final naechster = _folgende.firstOrNull;
    if (naechster == null) return schliesseDialog(context);
    setState(() {
      schreibt = false;
      _erledigt.add(_zaehlerId);
      _zaehlerId = naechster;
      _anteilGewaehlt = null;
      _kosten.wert = null;
      _abschlaege.wert = null;
      _notiz.clear();
      _vorbelegen();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_anfangDesDialogs.currentContext case final oben?) Scrollable.ensureVisible(oben);
    });
  }

  /// Der Tag, an dem das laufende Abrechnungsjahr nach dem Löschen beginnt;
  /// `null`, wenn es bei dem jetzigen bleibt.
  DateTime? _beginnNachLoeschen(ZaehlerMitStand z) {
    final a = _bisher(z)!;
    final danach = beginnNachLoeschen(
      von: a.von,
      bis: a.bis,
      anfangsstand: a.anfangsstand,
      abrechnungsbeginn: z.zeile.abrechnungsbeginn,
      istVorrat: z.zeile.istVorrat,
      andere: _andere(z).map(ZaehlerRepository.alsAbschnitt),
      ablesungen: _rohablesungen(z),
    )?.beginn;
    return danach == z.zeile.abrechnungsbeginn ? null : danach;
  }

  Future<void> _loeschen() async {
    final z = frisch(_z);
    final a = _bisher(z)!;
    final beginn = z.istAbgeschlossen ? null : _beginnNachLoeschen(z);
    final ja = await loeschenBestaetigen(
      context,
      'Abrechnung löschen?',
      'Die Abrechnung ${datumText(a.von)} – ${datumText(a.bis)} wird gelöscht.'
          '${beginn == null ? '' : ' Hat sie das laufende Abrechnungsjahr bestimmt, '
              'beginnt es wieder am ${datumText(beginn)}.'}',
    );
    if (!ja || !mounted) return;
    final gelungen = await schreibe(
      () => ref.read(zaehlerRepositoryProvider).loescheAbrechnung(a.id),
      text: nichtGeloescht,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  // ---- Texte ----

  /// Was die App für den eingetragenen Zeitraum rechnet.
  String _nachgerechnet(double? quote) {
    final z = _aktuell;
    final v = _vergleich(z);
    if (v == null) return '';
    final eigeneBetraege = _kosten.wert != null || _abschlaege.wert != null;
    return [
      'Nachgerechnet: ${mengeText(v.verbrauch, z.zeile.einheit)} in ${v.tage} '
          '${v.tage == 1 ? 'Tag' : 'Tagen'}, Kosten ${betragText(v.kostenLautApp)}, Abschläge '
          '${betragText(v.abschlaegeLautApp)}.',
      'Danach: ${ergebnisText(v.abschlaegeLautApp - v.kostenLautApp)}.',
      if (eigeneBetraege) 'Mit den Beträgen der Abrechnung: ${ergebnisText(v.ergebnis)}.',
      if (quote != null)
        'Unser Anteil (${quotentext(quote)}): ${ergebnisText(v.ergebnis * quote)}.',
    ].join(' ');
  }

  /// Womit das Abrechnungsjahr nach dem Speichern beginnt; leer, wenn sich daran
  /// nichts ändert.
  String _neuesJahr() {
    final eingabe = _eingabe;
    if (eingabe == null) return '';
    final z = _aktuell;
    final danach = beginnNachAbrechnung(
      bis: eingabe.bis,
      endstand: eingabe.ende,
      bisherBis: _bisher(z)?.bis,
      abrechnungsbeginn: z.zeile.abrechnungsbeginn,
      abgeschlossenAm: z.zeile.abgeschlossenAm,
      istVorrat: z.zeile.istVorrat,
      andere: _andere(z).map(ZaehlerRepository.alsAbschnitt),
      ablesungen: _rohablesungen(z),
    );
    if (danach == null) {
      return z.istAbgeschlossen
          ? '${z.zeile.name} ist abgeschlossen. Es beginnt kein neues Abrechnungsjahr.'
          : '';
    }
    final tag = datumText(danach.beginn);
    final stand = mengeText(danach.stand, z.zeile.einheit);
    if (z.istAbgeschlossen) {
      return 'Nach „Wieder öffnen“ beginnt das Abrechnungsjahr am $tag mit $stand.';
    }
    final vortag = plusTage(danach.beginn, -1);
    return _ablesungAm(z, vortag)?.neuerStand != null
        ? 'Tausch am ${datumText(vortag)}: Das neue Jahr beginnt mit $stand.'
        : 'Danach beginnt das Abrechnungsjahr am $tag mit $stand.';
  }

  String get _titel {
    if (widget.bisher != null) return 'Abrechnung bearbeiten';
    final gesamt = _erledigt.length + 1 + _folgende.length;
    return gesamt == 1
        ? 'Abrechnung festhalten'
        : 'Abrechnung festhalten (${_erledigt.length + 1} von $gesamt)';
  }

  static String _gekuerzt(String name) =>
      name.characters.length <= 24 ? name : '${name.characters.take(24)}…';

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    final wahl = ref.watch(wohnungswahlProvider).value;
    // Was bei offenem Dialog dazukommt, zählt mit. Sobald er schreibt, bleibt
    // stehen, was er gesagt hat: Sonst rechnete er beim Schließen noch einmal
    // mit der eben gespeicherten Abrechnung.
    ref.watch(zaehleruebersichtProvider);
    if (!schreibt) _aktuell = frisch(_z);
    final neu = widget.bisher == null;
    final z = _z;
    final einheit = z.zeile.einheit;
    final moeglich = _quote(wahl);
    final quote = _mitAnteil ? moeglich : null;
    final voll = quote == null ? '' : ' · voller\u00A0Betrag';
    final folgender = _folgende.firstOrNull;
    final anteilUnbekannt = _anteilUnbekannt(wahl);
    return Dialograhmen(
      titel: _titel,
      formular: _formular,
      breite: 608,
      speichernText: folgender == null
          ? 'Speichern'
          : 'Weiter mit ${_gekuerzt(
              widget.zaehler.firstWhere((z) => z.zeile.id == folgender).zeile.name,
            )}',
      onSpeichern: schreibt || anteilUnbekannt ? null : _speichern,
      onLoeschen: neu || schreibt ? null : _loeschen,
      kinder: [
        Dialoghinweis(
          'Trage ein, was auf der Jahresabrechnung steht. Die jüngste Abrechnung stellt den '
          'Zähler um: Das nächste Abrechnungsjahr beginnt am Tag nach dem Ende, mit dem '
          'Endstand als Stand bei Beginn.',
          key: _anfangDesDialogs,
        ),
        Formularzeile(felder: [
          Zaehlerauswahl(
            key: ValueKey(_zaehlerId),
            zaehler: [for (final z in widget.zaehler) z.zeile],
            gewaehlt: _zaehlerId,
            wohnungsnamen: wohnungsnamenVon(wahl, [for (final z in widget.zaehler) z.zeile]),
            onChanged: !neu || _erledigt.isNotEmpty
                ? null
                : (id) => setState(() {
                      _zaehlerId = id;
                      _anteilGewaehlt = null;
                      _vorbelegen();
                    }),
          ),
        ]),
        Formularzeile(unten: Mass.abstand20 - DatumFeld.infoUeberstand, felder: [
          DatumFeld(
            controller: _von,
            bezeichnung: 'Zeitraum von',
            kalenderStart: stichtag,
            pflicht: true,
          ),
          DatumFeld(
            controller: _bis,
            bezeichnung: 'bis',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (bis) {
              final von = datumAusFeld(ref, _von.text);
              return von != null && bis.isBefore(von) ? 'Das Ende liegt vor dem Beginn' : null;
            },
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_von, _bis]),
          builder: (context, _) {
            final von = datumAusFeld(ref, _von.text);
            final bis = datumAusFeld(ref, _bis.text);
            return von != null && bis != null && istLangerZeitraum(z.zeile.medium, von, bis)
                ? const Padding(
                    padding: EdgeInsets.only(top: DatumFeld.infoUeberstand),
                    child: Dialogband(
                      typ: StatusTyp.warnung,
                      text: langerZeitraumText,
                      unten: Mass.abstand20 - DatumFeld.infoUeberstand,
                    ),
                  )
                : const SizedBox.shrink();
          },
        ),
        Formularzeile(
          felder: mitInfoRechts(
            Zahlenfeld(
              controller: _anfang,
              bezeichnung: 'Stand zu Beginn',
              einheit: einheit,
              pflicht: true,
            ),
            Zahlenfeld(
              controller: _ende,
              bezeichnung: 'Stand am Ende',
              einheit: einheit,
              pflicht: true,
              info: standhinweisText,
            ),
          ),
        ),
        Formularzeile(felder: [
          Zahlenfeld(
            controller: _kosten,
            bezeichnung: 'Kosten laut Abrechnung',
            einheit: '€',
            hilfe: 'leer: Es zählt der nachgerechnete Betrag$voll',
          ),
          Zahlenfeld(
            controller: _abschlaege,
            bezeichnung: 'Gezahlte Abschläge',
            einheit: '€',
            hilfe: 'leer: laut Preisverlauf$voll',
          ),
        ]),
        if (moeglich != null)
          Anteilsschalter(
            quote: moeglich,
            wert: _mitAnteil,
            onChanged: (v) => setState(() => _anteilGewaehlt = v),
          ),
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([_von, _bis, _anfang, _ende, _kosten, _abschlaege]),
          builder: (context, _) => Dialogfusstexte([_nachgerechnet(quote), _neuesJahr()]),
        ),
        if (anteilUnbekannt)
          if (wahl?.fehler case final fehler?) Dialogband(text: wohnungenNichtLesbar(fehler)),
        ...fehlerband,
      ],
    );
  }
}
