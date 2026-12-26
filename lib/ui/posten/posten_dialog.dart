import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/posten_repository.dart';
import '../../domain/posten/abbuchungscheck.dart';
import '../../domain/posten/einnahmencheck.dart';
import '../../domain/posten/monatswert.dart';
import '../../domain/verlauf/verlauf.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/konten_anbieter.dart';
import '../jahresabschluss/jahresabschluss_anbieter.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import '../widgets/verlaufskarte.dart';
import '../widgets/verlaufsstand_dialog.dart';
import '../widgets/verlaufstexte.dart';
import '../widgets/zielkontofeld.dart';
import 'posten_anbieter.dart';

/// Der Satz der Rückfrage beim Löschen zu den [anzahl] Vorauszahlungen, denen
/// die Ausgabe zugeordnet ist, bzw. den Bewilligungen, die mit der Einnahme
/// verknüpft sind – mit Leerzeichen am Ende, ohne Verweis leer.
@visibleForTesting
String verweissatz({required bool ausgabe, required int anzahl}) => switch ((anzahl, ausgabe)) {
      (< 1, _) => '',
      (1, true) =>
        'Eine zugeordnete Vorauszahlung ans Finanzamt bleibt, danach ohne Ausgabe. ',
      (_, true) => '$anzahl zugeordnete Vorauszahlungen ans Finanzamt bleiben, danach ohne '
          'Ausgabe. ',
      (1, false) => 'Eine verknüpfte Bewilligung bleibt, danach ohne Einnahme. ',
      (_, false) => '$anzahl verknüpfte Bewilligungen bleiben, danach ohne Einnahme. ',
    };

/// Dialog zum Anlegen und Bearbeiten einer wiederkehrenden Einnahme oder
/// Ausgabe (Figma: „Dialog · Ausgabe bearbeiten“). Hat ein gespeicherter
/// Posten Betragsänderungen, zeigt er sie als Betragsverlauf; neue, geänderte
/// und gelöschte Änderungen speichert er sofort.
class PostenDialog extends ConsumerStatefulWidget {
  const PostenDialog({super.key, required this.art, this.bisher, this.eingang});

  final Postenart art;

  /// Der zu bearbeitende Posten; `null` legt einen neuen an.
  final Posten? bisher;

  /// Der jüngste Eingang zu dieser Einnahme im Haushaltsbuch, bei einer
  /// festen Ausgabe ihre jüngste Abbuchung ([Abbuchung]); weicht er vom Plan
  /// ab, weist der Dialog darauf hin (Figma: „Dialog · Einnahme bearbeiten
  /// (Abgleich)“).
  final Eingang? eingang;

  @override
  ConsumerState<PostenDialog> createState() => _PostenDialogState();
}

class _PostenDialogState extends ConsumerState<PostenDialog> {
  final _formular = GlobalKey<FormState>();
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung);
  late final _betrag = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.betrag),
  );
  late final _beginn = _datumsfeld(widget.bisher?.beginn);
  late final _ende = _datumsfeld(widget.bisher?.ende);
  late final _notiz = TextEditingController(text: widget.bisher?.notiz);
  late String? _kategorie = widget.bisher?.kategorie;
  late String? _intervall = widget.bisher?.intervall;
  late String? _kostenart = widget.bisher?.kostenart;
  final _betragFokus = FocusNode();
  bool _speichert = false;

  /// „Löschen“ läuft schon, vom Zählen der Verweise bis nach der Rückfrage.
  bool _loescht = false;

  /// Das eigene Konto, auf dem das Geld einer Ausgabe liegen bleibt;
  /// geschrieben wird es nur, wenn der letzte Aufbau das Feld „Zielkonto
  /// (optional)“ gezeigt hat.
  late int? _zielkonto = widget.bisher?.zielkontoId;
  bool _zielkontofeld = false;
  String? _fehler;

  /// Betrag, Intervall, Beginn oder Ende weichen vom gespeicherten Posten ab.
  /// Betragsänderungen rechnen mit den gespeicherten Werten – solange das
  /// Formular anderes zeigt, lassen sie sich nicht anlegen oder ändern.
  bool _ungespeichert = false;

  bool get _istAusgabe => widget.art == Postenart.ausgabe;

  static TextEditingController _datumsfeld(DateTime? d) =>
      TextEditingController(text: d == null ? '' : datumText(d));

  @override
  void initState() {
    super.initState();
    for (final c in [_betrag, _beginn, _ende]) {
      c.addListener(_pruefeAenderungen);
    }
  }

  @override
  void dispose() {
    for (final c in [_bezeichnung, _betrag, _beginn, _ende, _notiz]) {
      c.dispose();
    }
    _betragFokus.dispose();
    super.dispose();
  }

  void _pruefeAenderungen() {
    final posten = widget.bisher;
    if (posten == null || !mounted) return;
    // Ein Datum, das sich nicht lesen lässt, gilt als geändert – auch wenn
    // gespeichert keines war.
    bool anders(TextEditingController feld, DateTime? gespeichert) {
      final tag = datumAusFeld(ref, feld.text);
      return (feld.text.trim().isNotEmpty && tag == null) || tag != gespeichert;
    }

    final ungespeichert = zahlAusText(_betrag.text) != zahlAusText(zahlText(posten.betrag)) ||
        _intervall != posten.intervall ||
        anders(_beginn, posten.beginn) ||
        anders(_ende, posten.ende);
    if (ungespeichert != _ungespeichert) setState(() => _ungespeichert = ungespeichert);
  }

  /// Der jüngste Eingang zu einer gespeicherten Einnahme bzw. die jüngste
  /// Abbuchung einer gespeicherten Ausgabe. Er folgt dem Abgleich der Art,
  /// damit Hinweis und Vorbelegung nach einer Betragsänderung im offenen
  /// Dialog stimmen; solange der Abgleich lädt oder fehlschlägt, gilt der
  /// übergebene. Fehlt der Posten im geladenen Abgleich, gibt es keinen.
  Eingang? _eingang({required bool beobachten}) {
    final id = widget.bisher?.id;
    if (id == null) return widget.eingang;
    final AsyncValue<Map<int, Eingang>> abgleich = switch (widget.art) {
      Postenart.einnahme => beobachten
          ? ref.watch(einnahmenabgleichProvider)
          : ref.read(einnahmenabgleichProvider),
      Postenart.ausgabe => beobachten
          ? ref.watch(ausgabenabgleichProvider)
          : ref.read(ausgabenabgleichProvider),
    };
    return switch (abgleich.value) {
      final eingaenge? => eingaenge[id],
      null => widget.eingang,
    };
  }

  /// Der gespeicherte Posten mit seinen Betragsänderungen; `null` bei einem
  /// neuen Posten, solange er lädt und wenn es ihn nicht mehr gibt.
  PostenMitStand? _gespeichert(AsyncValue<List<PostenMitStand>> uebersicht) {
    final id = widget.bisher?.id;
    if (id == null) return null;
    return uebersicht.value?.where((p) => p.posten.id == id).firstOrNull;
  }

  /// Zeigt beim Ausfüllen den Monatswert und ab wann bzw. bis wann er zählt,
  /// mit gewähltem Zielkonto am Ende, auf welchem Konto das Geld bleibt.
  String _vorschau(
    Map<String, int> intervalle, {
    required bool mitAenderungen,
    required String? zielkonto,
  }) {
    final betrag = zahlAusText(_betrag.text);
    if (betrag == null) return 'Betrag und Intervall ergeben den Monatswert.';
    final beginn = datumAusFeld(ref, _beginn.text);
    final ende = datumAusFeld(ref, _ende.text);
    final zeitraum = switch ((beginn, ende)) {
      (null, null) => 'zählt unbefristet',
      (final b?, null) => 'zählt ab ${datumText(b)}',
      (null, final e?) => 'zählt bis ${datumText(e)}',
      (final b?, final e?) => 'zählt vom ${datumText(b)} bis ${datumText(e)}',
    };
    final wert = euro(monatswert(betrag, intervalle[_intervall]));
    final bleibt = zielkonto == null ? '' : ' · bleibt auf $zielkonto';
    return '${mitAenderungen ? 'Monatswert ab Beginn' : 'Monatswert'} $wert · $zeitraum$bleibt';
  }

  /// Fragt nach, wenn der neue Beginn oder das neue Ende Betragsänderungen aus
  /// der Laufzeit schiebt oder wieder hineinholt; `true`, wenn gespeichert
  /// werden soll.
  Future<bool> _laufzeitBestaetigen() async {
    final gespeichert = _gespeichert(ref.read(postenuebersichtProvider(widget.art)));
    if (gespeichert == null || gespeichert.staende.isEmpty) return true;
    final alt = gespeichert.zerlegung;
    final neu = alt.verlauf.zerlege(
      beginn: datumAusFeld(ref, _beginn.text),
      ende: datumAusFeld(ref, _ende.text),
    );
    final neuRuhend = alt.wirksam.where(neu.ruhend.contains).length;
    final wiederWirksam = alt.ruhend.where(neu.wirksam.contains).length;
    if (neuRuhend == 0 && wiederWirksam == 0) return true;
    return trotzdemSpeichern(
      context,
      _istAusgabe ? 'Ausgabe trotzdem speichern?' : 'Einnahme trotzdem speichern?',
      ruhendGruende('Betrag', neuRuhend: neuRuhend, wiederWirksam: wiederWirksam),
    );
  }

  Future<void> _speichern() async {
    if (!_formular.currentState!.validate()) return;
    if (!await _laufzeitBestaetigen() || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(postenRepositoryProvider).speichern(Posten(
            id: widget.bisher?.id,
            art: widget.art,
            bezeichnung: _bezeichnung.text.trim(),
            kategorie: _kategorie!,
            kostenart: _istAusgabe ? _kostenart : null,
            betrag: zahlAusText(_betrag.text)!,
            intervall: _intervall!,
            beginn: datumAusFeld(ref, _beginn.text),
            ende: datumAusFeld(ref, _ende.text),
            notiz: _notiz.text.trim(),
            // Ohne Feld bleibt das gespeicherte Zielkonto, wie es ist.
            zielkontoId: _zielkontofeld ? _zielkonto : widget.bisher?.zielkontoId,
          ),
          mitZielkonto: _zielkontofeld);
    } catch (fehler) {
      // Der Dialog bleibt offen, nennt den Fehler und gibt die Knöpfe frei.
      if (!mounted) return;
      setState(() {
        _speichert = false;
        _fehler = 'Die ${_istAusgabe ? 'Ausgabe' : 'Einnahme'} konnte nicht gespeichert '
            'werden. (${fehlerKurz(fehler)})';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Öffnet den Dialog für eine Betragsänderung des gespeicherten Postens:
  /// ohne [stand] zum Anlegen – vorbelegt mit dem abweichenden Eingang, wenn
  /// es einen gibt –, sonst zum Ändern oder Löschen dieses Stands. Kam der
  /// Nutzer über die Nebenaktion, schließt danach auch dieser Dialog.
  Future<void> _standOeffnen(
    PostenMitStand gespeichert, {
    Stand<double>? stand,
    bool nebenaktion = false,
  }) async {
    final repo = ref.read(postenRepositoryProvider);
    final art = widget.art;
    final id = gespeichert.posten.id!;
    final bezeichnung = gespeichert.posten.bezeichnung;
    final eingang = _eingang(beobachten: false);
    final vorbelegt = stand == null && eingang != null && eingang.abweichend;
    var fehlt = false;
    final fertig = await showDialog<bool>(
      context: context,
      builder: (_) => VerlaufsstandDialog(
        zerlegung: gespeichert.zerlegung,
        bisher: stand,
        vorgabeBetrag: vorbelegt ? eingang.betrag : null,
        vorgabeAb: vorbelegt ? eingang.monat : null,
        wort: 'Betrag',
        hinweis: '„$bezeichnung“ bekommt ab dem Monat des Datums einen neuen Betrag. Die '
            'Monate davor zählen weiter mit dem bisherigen Betrag.',
        bisherZusatz: gespeichert.posten.intervall,
        archivjahre: [
          for (final j in ref.read(archivjahreProvider).value ?? const <JahrZeile>[]) j.jahr,
        ],
        onSpeichern: (e) async {
          try {
            await repo.standSpeichern(
              art,
              id,
              gueltigAb: e.gueltigAb,
              betrag: e.betrag,
              bisherAb: e.bisherAb,
            );
          } on StateError {
            // Der Posten wurde unterdessen gelöscht; der Standdialog schließt,
            // dieser Dialog bleibt offen und sagt es.
            fehlt = true;
          }
        },
        onLoeschen: stand == null ? null : () => repo.standLoeschen(art, id, stand.gueltigAb),
      ),
    );
    if (!mounted) return;
    if (fehlt) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Den Eintrag „$bezeichnung“ gibt es nicht mehr.')),
      );
      return;
    }
    if (fertig == true && nebenaktion) Navigator.of(context).pop();
  }

  /// Der Ausgangswert ändert sich im Betragsfeld dieses Dialogs.
  void _betragMarkieren() {
    _betragFokus.requestFocus();
    _betrag.selection = TextSelection(baseOffset: 0, extentOffset: _betrag.text.length);
  }

  Future<void> _loeschen() async {
    if (_loescht) return;
    _loescht = true;
    try {
      final posten = widget.bisher!;
      final verweise = await _verweise(posten.id!);
      if (!mounted) return;
      // Gezählt wird jede gespeicherte Betragsänderung, auch eine, die nicht zählt.
      final anzahl =
          _gespeichert(ref.read(postenuebersichtProvider(widget.art)))?.staende.length ?? 0;
      final mitgeloescht = switch (anzahl) {
        0 => '',
        1 => 'Die Betragsänderung wird mitgelöscht. ',
        _ => 'Die $anzahl Betragsänderungen werden mitgelöscht. ',
      };
      final bestaetigt = await loeschenBestaetigen(
        context,
        _istAusgabe ? 'Ausgabe löschen?' : 'Einnahme löschen?',
        '„${posten.bezeichnung}“ wird gelöscht und zählt dann in keinem Monat mehr. '
            '$mitgeloescht${verweissatz(ausgabe: _istAusgabe, anzahl: verweise)}'
            'Soll der Posten nur enden, trage stattdessen ein Ende ein.',
      );
      if (!bestaetigt) return;
      await ref.read(postenRepositoryProvider).loeschen(posten);
      if (mounted) Navigator.of(context).pop();
    } finally {
      _loescht = false;
    }
  }

  /// Wie viele Vorauszahlungen bzw. Bewilligungen auf den Posten [id] zeigen.
  /// Lassen sie sich nicht zählen, fehlt nur der Satz dazu; gelöscht werden
  /// kann trotzdem.
  Future<int> _verweise(int id) async {
    try {
      return await ref.read(postenRepositoryProvider).anzahlVerweise(widget.art, id);
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kategorien = ref
        .watch(listenwerteProvider(
            _istAusgabe ? Listen.kategorienAusgaben : Listen.kategorienEinnahmen))
        .value;
    final kostenarten = ref.watch(listenwerteProvider(Listen.kostenarten)).value;
    final intervalle = ref.watch(intervalleProvider).value;
    final stichtag = ref.watch(stichtagProvider);
    final eingang = _eingang(beobachten: true);
    final bisher = widget.bisher;
    // Ein neuer Posten wartet nicht auf die Betragsänderungen.
    final uebersicht = bisher == null ? null : ref.watch(postenuebersichtProvider(widget.art));
    if (bisher != null) ref.watch(archivjahreProvider);
    // Das Feld „Zielkonto“ wartet nicht auf die Konten; bis sie da sind, fehlt es.
    final kontenWert = _istAusgabe ? ref.watch(kontenProvider) : null;
    final mehrere = _istAusgabe && ref.watch(mehrereKontenProvider);

    if (kategorien == null ||
        kostenarten == null ||
        intervalle == null ||
        (uebersicht != null && !uebersicht.hasValue)) {
      return const Dialog(
        child: Padding(
          padding: EdgeInsets.all(Mass.abstand32),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        ),
      );
    }
    _intervall ??= intervalle.containsKey('monatlich') ? 'monatlich' : intervalle.keys.firstOrNull;
    if (_istAusgabe) _kostenart ??= kostenarten.firstOrNull;

    const pfeil = Icon(Icons.keyboard_arrow_down, size: 20);
    // Ein gespeicherter Wert bleibt wählbar, auch wenn er nicht mehr in der Liste steht.
    List<DropdownMenuItem<String>> auswahl(Iterable<String> werte, String? aktuell) => [
          for (final w in {...werte, ?aktuell})
            DropdownMenuItem(value: w, child: Text(w, overflow: TextOverflow.ellipsis)),
        ];
    final gespeichert = uebersicht == null ? null : _gespeichert(uebersicht);
    final mitAenderungen = gespeichert != null && gespeichert.staende.isNotEmpty;
    final gesperrt = _ungespeichert || _speichert;
    final was = _istAusgabe ? 'Ausgabe' : 'Einnahme';
    final notiz = TextFormField(
      controller: _notiz,
      decoration: const InputDecoration(labelText: 'Notiz'),
    );
    // Riverpod behält beim Neuladen und bei einem Fehler den alten Wert; der
    // zählt hier nicht.
    final konten = kontenWert == null || kontenWert.isLoading || kontenWert.hasError
        ? null
        : kontenWert.value;
    _zielkontofeld = zielkontofeldSichtbar(
      mehrere: mehrere,
      konten: konten,
      gespeichert: bisher?.zielkontoId,
    );
    final zielkonto = _zielkontofeld
        ? konten!.where((k) => k.id == _zielkonto).firstOrNull
        : null;

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue $was' : '$was bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: bisher == null || _speichert ? null : _loeschen,
      // Mit Betragsänderungen trägt allein die Karte die Aktion.
      nebenaktionText: bisher == null || mitAenderungen ? null : aenderungAktion('Betrag'),
      onNebenaktion: gespeichert == null || gesperrt
          ? null
          : () => _standOeffnen(gespeichert, nebenaktion: true),
      kinder: [
        if (eingang case final Abbuchung a when a.abweichend) ...[
          Hinweisband(typ: StatusTyp.warnung, text: abbuchungBandText(a)),
          const SizedBox(height: Mass.abstand20),
        ] else if (eingang != null && eingang.abweichend) ...[
          Hinweisband(
            typ: StatusTyp.warnung,
            text: 'Eingang ${monatLang(eingang.monat)}: ${euro(eingang.betrag)} – '
                '${euro(eingang.abweichung.abs())} '
                '${eingang.abweichung > 0 ? 'mehr' : 'weniger'} als geplant.',
          ),
          const SizedBox(height: Mass.abstand20),
        ],
        Formularzeile(felder: [
          TextFormField(
            controller: _bezeichnung,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Bezeichnung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _kategorie,
            decoration: const InputDecoration(labelText: 'Kategorie'),
            items: auswahl(kategorien, _kategorie),
            onChanged: (w) => _kategorie = w,
            validator: (w) => w == null ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _betrag,
            focusNode: _betragFokus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: mitAenderungen ? 'Betrag ab Beginn' : 'Betrag',
              suffixText: '€',
            ),
            validator: (t) {
              final betrag = zahlAusText(t ?? '');
              if (betrag == null) return 'Betrag angeben, z. B. 120,00';
              return betrag < 0 ? 'Betrag darf nicht negativ sein' : null;
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: pfeil,
            initialValue: _intervall,
            decoration: InputDecoration(
              labelText: 'Intervall',
              helperText: mitAenderungen ? intervallSperre('Betrag') : null,
              // Im halbbreiten Feld braucht der Satz zwei Zeilen.
              helperMaxLines: 2,
            ),
            items: auswahl(intervalle.keys, _intervall),
            // Die Betragsänderungen gelten je Zahlung in diesem Intervall.
            onChanged: mitAenderungen
                ? null
                : (w) {
                    // Der Monatswert in der Vorschau hängt vom Intervall ab.
                    setState(() => _intervall = w);
                    _pruefeAenderungen();
                  },
            validator: (w) => w == null ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _beginn,
            bezeichnung: 'Beginn (optional)',
            kalenderStart: stichtag,
            // Bei einem Intervall mit Rhythmus ist der Beginn auch der Zahltag;
            // die Hilfe folgt der Wahl des Intervalls sofort.
            hilfe: rhythmusMonate(intervalle[_intervall]) != null
                ? 'Ein Tag, an dem schon gezahlt wurde, am besten die erste Zahlung – kein '
                    'künftiger. Leer: übers Jahr verteilt.'
                : null,
            hilfeZeilen: 3,
          ),
          DatumFeld(
            controller: _ende,
            bezeichnung: 'Ende (optional)',
            kalenderStart: stichtag,
            pruefen: (ende) {
              final beginn = datumAusFeld(ref, _beginn.text);
              return (beginn != null && ende.isBefore(beginn))
                  ? 'Ende liegt vor dem Beginn'
                  : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          if (_istAusgabe)
            DropdownButtonFormField<String>(
              isExpanded: true,
              icon: pfeil,
              initialValue: _kostenart,
              decoration: const InputDecoration(labelText: 'Art'),
              items: auswahl(kostenarten, _kostenart),
              onChanged: (w) => _kostenart = w,
            ),
          notiz,
        ]),
        if (_zielkontofeld)
          Formularzeile(felder: [
            Zielkontofeld(
              konten: konten!,
              gespeichert: bisher?.zielkontoId,
              wert: _zielkonto,
              hilfetext: zielkonto?.geschlossenAm != null
                  ? 'Auf ein geschlossenes Konto geht nichts mehr – wähle ein anderes oder keines.'
                  : 'Nur für Sparraten auf eines deiner Konten: zählt als Ausgabe in Budget und '
                      'Sparquote, senkt den geplanten Kontostand aber nicht.',
              // Vorschau und Satz unter dem Feld folgen der Wahl.
              onChanged: (id) => setState(() => _zielkonto = id),
            ),
          ]),
        ListenableBuilder(
          listenable: Listenable.merge([_betrag, _beginn, _ende]),
          builder: (context, _) => Text(
            _vorschau(intervalle, mitAenderungen: mitAenderungen, zielkonto: zielkonto?.name),
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
        ),
        if (bisher != null && !mitAenderungen && gesperrt)
          Text(
            erstSpeichernText,
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
        const SizedBox(height: Mass.abstand20),
        if (gespeichert != null && mitAenderungen) ...[
          Verlaufskarte(
            titel: 'Betragsverlauf',
            zerlegung: gespeichert.zerlegung,
            aktionText: aenderungAktion('Betrag'),
            onNeu: () => _standOeffnen(gespeichert),
            onStand: (stand) => _standOeffnen(gespeichert, stand: stand),
            onAusgangswert: _betragMarkieren,
            gesperrt: gesperrt,
          ),
          const SizedBox(height: Mass.abstand20),
        ],
        if (_fehler case final fehler?)
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(fehler, style: text.bodySmall?.copyWith(color: AppFarben.statusKritisch)),
          ),
      ],
    );
  }
}
