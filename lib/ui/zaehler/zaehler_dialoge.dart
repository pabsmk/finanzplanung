import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/wohnungen_repository.dart' show WohnungFehlt;
import '../../data/zaehler_repository.dart';
import '../../domain/nebenkosten/wohnung.dart';
import '../../domain/zaehler/ablesart.dart';
import '../../domain/zaehler/medien.dart';
import '../../domain/zaehler/tausch.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../termine/titelhinweis.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'dialogfehler.dart';
import 'wohnung_dialoge.dart' show wohnungenNichtLesbar;
import 'wohnungen_anbieter.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_hilfen.dart';

export 'abschluss_dialog.dart';

/// Dialog zum Anlegen und Bearbeiten eines Zählers oder Vorrats
/// (Figma: „Dialog · Zähler bearbeiten“ und „Dialog · Vorrat bearbeiten“).
/// Ein neu angelegter Zähler schließt den Dialog mit seiner id – der Aufrufer
/// fragt danach gleich nach den Preisen.
class ZaehlerDialog extends ConsumerStatefulWidget {
  const ZaehlerDialog({
    super.key,
    this.bisher,
    this.anhang = const [],
    this.vorgabeWohnungId,
    this.onAbschliessen,
    this.onLetzterStand,
    this.onSchlussabrechnung,
  });

  /// Der zu bearbeitende Zähler; `null` legt einen neuen an.
  final ZaehlerZeile? bisher;

  /// Was beim Löschen mitgeht, z. B. „13 Ablesungen“, „2 Preisstände“.
  final List<String> anhang;

  /// Wohnung eines neuen Zählers; ohne Angabe die der Auswahl.
  final int? vorgabeWohnungId;

  /// Öffnen den nächsten Dialog, nachdem dieser zu ist; ohne sie fehlt der
  /// jeweilige Knopf.
  final VoidCallback? onAbschliessen;
  final VoidCallback? onLetzterStand;
  final VoidCallback? onSchlussabrechnung;

  @override
  ConsumerState<ZaehlerDialog> createState() => _ZaehlerDialogState();
}

class _ZaehlerDialogState extends ConsumerState<ZaehlerDialog> with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  late String _medium = widget.bisher?.medium ?? medienvorgaben.keys.first;
  late bool _istVorrat = widget.bisher?.istVorrat ?? vorgabeFuer(_medium).istVorrat;
  late bool _preisInCent = widget.bisher?.preisInCent ?? vorgabeFuer(_medium).preisInCent;
  late final _name = TextEditingController(text: widget.bisher?.name);
  late final _nummer = TextEditingController(text: widget.bisher?.zaehlernummer);
  late final _einheit = TextEditingController(
    text: widget.bisher?.einheit ?? vorgabeFuer(_medium).einheit,
  );
  late final _abrechnungseinheit = TextEditingController(
    text: widget.bisher?.abrechnungseinheit ?? vorgabeFuer(_medium).abrechnungseinheit,
  );
  late final _beginn = TextEditingController(
    text: widget.bisher?.abrechnungsbeginn == null
        ? ''
        : datumText(widget.bisher!.abrechnungsbeginn!),
  );
  late final _anfangsstand = Wertcontroller(widget.bisher?.standBeiBeginn);
  late final _meldebestand = Wertcontroller(widget.bisher?.meldebestand);

  /// 0 heißt „nie erinnern“ und steht als Haken da, nicht im Feld.
  late final String _intervallBisher = switch (widget.bisher?.ableseintervallTage) {
    null || 0 => '',
    final tage => '$tage',
  };
  late final _intervall = TextEditingController(text: _intervallBisher);
  late bool _nieErinnern = widget.bisher?.ableseintervallTage == 0;
  late bool _mitQuote = widget.bisher?.mitQuote ?? false;

  /// Die im Dialog gewählte Wohnung; `null`: noch keine andere als die Vorgabe.
  int? _gewaehlt;

  /// Der schon vergebene Name mit der Wohnung, für die er geprüft ist.
  ({String name, int? wohnungId, String text})? _vergeben;

  /// Diese Wohnung gibt es nicht mehr.
  int? _wohnungFehlt;

  late final List<Object?> _anfang = _felder;

  @override
  void initState() {
    super.initState();
    _anfang; // Jetzt festhalten, nicht erst beim ersten Vergleich.
  }

  @override
  void dispose() {
    for (final c in [
      _name, _nummer, _einheit, _abrechnungseinheit, _beginn, _anfangsstand, _meldebestand,
      _intervall,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Alles, was sich im Dialog ändern lässt.
  List<Object?> get _felder => [
        _name.text, _gewaehlt ?? widget.bisher?.objektId, _medium, _istVorrat, _nummer.text,
        _preisInCent, _einheit.text, _abrechnungseinheit.text, _beginn.text,
        _anfangsstand.text, _meldebestand.text, _intervall.text, _nieErinnern, _mitQuote,
      ];

  bool get _geaendert {
    final jetzt = _felder;
    return [for (final (i, wert) in _anfang.indexed) wert != jetzt[i]].contains(true);
  }

  int? _wohnungId(Wohnungswahl? wahl) =>
      _gewaehlt ??
      (widget.bisher == null
          ? widget.vorgabeWohnungId ?? wahl?.vorgabeId
          : widget.bisher!.objektId);

  static Wohnung? _wohnungMit(Wohnungswahl? wahl, int? id) =>
      wahl?.alle.where((w) => w.id == id).firstOrNull;

  /// Der Anteil, den der Schalter nennt; `null`: Er hätte nichts zu schalten.
  double? _moeglicheQuote(Wohnungswahl? wahl) =>
      _wohnungMit(wahl, _wohnungId(wahl))?.wirksameQuote;

  /// Einheiten, Art und Preiseingabe folgen dem Medium, solange sie noch die
  /// vorgeschlagenen sind.
  void _mediumGewaehlt(String medium) {
    final alt = vorgabeFuer(_medium);
    final neu = vorgabeFuer(medium);
    setState(() {
      if (_einheit.text.trim() == alt.einheit) _einheit.text = neu.einheit;
      if (_abrechnungseinheit.text.trim() == alt.abrechnungseinheit) {
        _abrechnungseinheit.text = neu.abrechnungseinheit;
      }
      if (widget.bisher == null) {
        _istVorrat = neu.istVorrat;
        _preisInCent = neu.preisInCent;
      }
      _medium = medium;
    });
  }

  String? _intervallPruefen(String text) {
    // Ein unbrauchbarer gespeicherter Wert hält das Speichern nicht auf.
    if (_nieErinnern || text.isEmpty || text == _intervallBisher) return null;
    final tage = RegExp(r'^\d{1,3}$').hasMatch(text) ? int.parse(text) : 0;
    return tage >= 1 && tage <= 366 ? null : '1 bis 366 Tage';
  }

  Value<int?> get _intervallWert {
    if (_nieErinnern) return const Value(0);
    final text = _intervall.text.trim();
    return text == _intervallBisher && widget.bisher?.ableseintervallTage != 0
        ? const Value.absent()
        : Value(int.tryParse(text));
  }

  /// Der Anteilsschalter, wenn er zu sehen war. An einem vorhandenen Zähler
  /// bleibt ein leerer Wert leer, bis jemand den Schalter bewegt.
  Value<bool?> _quoteWert(Wohnungswahl wahl) {
    final bisher = widget.bisher;
    final unveraendert = bisher != null && _mitQuote == (bisher.mitQuote ?? false);
    return unveraendert || _moeglicheQuote(wahl) == null
        ? const Value.absent()
        : Value(_mitQuote);
  }

  Future<void> _speichern() async {
    _vergeben = null;
    _wohnungFehlt = null;
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    // Die Wahl kann sich neu geladen haben; ohne sie ist nichts zuzuordnen.
    final wahl = ref.read(wohnungswahlProvider).value;
    if (wahl == null || !wahl.kannZuordnen) return;
    final bisher = widget.bisher;
    final wohnungId = _wohnungId(wahl);
    final name = _name.text.trim();
    final einheit = _einheit.text.trim();
    final abgerechnetIn = _abrechnungseinheit.text.trim();
    int? id;
    Future<void> schreiben() async =>
        id = await ref.read(zaehlerRepositoryProvider).speichereZaehler(
            ZaehlerCompanion(
              name: Value(name),
              // Beim Ändern nur nach einem Wechsel: So bleibt auch ein Zähler
              // speicherbar, dessen Wohnung es nicht mehr gibt.
              objektId: bisher == null || wohnungId != bisher.objektId
                  ? Value(wohnungId)
                  : const Value.absent(),
              medium: Value(_medium),
              zaehlernummer: Value(_istVorrat ? '' : _nummer.text.trim()),
              istVorrat: Value(_istVorrat),
              einheit: Value(einheit),
              abrechnungseinheit:
                  Value(_istVorrat || abgerechnetIn == einheit ? '' : abgerechnetIn),
              preisInCent: Value(!_istVorrat && _preisInCent),
              abrechnungsbeginn: Value(datumAusFeld(ref, _beginn.text)),
              standBeiBeginn: Value(_anfangsstand.wert),
              meldebestand: Value(_istVorrat ? _meldebestand.wert : null),
              ableseintervallTage: _intervallWert,
              mitQuote: _quoteWert(wahl),
            ),
            id: bisher?.id,
          );
    bool abgefangen(Object fehler) => _amFeld(fehler, wahl, name, wohnungId);
    final gelungen = await (bisher == null
        ? schreibe(schreiben, abgefangen: abgefangen)
        : schreibeAm(bisher.id, schreiben, abgefangen: abgefangen));
    if (gelungen && mounted) {
      schliesseDialog(context, bisher == null && !_istVorrat ? id : null);
    }
  }

  /// Zeigt den Fehler unter dem Feld, zu dem er gehört.
  bool _amFeld(Object fehler, Wohnungswahl wahl, String name, int? wohnungId) {
    switch (fehler) {
      case ZaehlernameVergeben(:final zaehlerId):
        final alle = [
          for (final z in ref.read(zaehleruebersichtProvider).value ?? const <ZaehlerMitStand>[])
            z.zeile,
        ];
        _vergeben = (
          name: name,
          wohnungId: wohnungId,
          text: nameVergebenText(
            name,
            traeger: alle.where((z) => z.id == zaehlerId).firstOrNull,
            vergebene: [for (final z in alle) z.name],
            wahl: wahl,
            wohnungId: wohnungId,
          ),
        );
      case WohnungFehlt() when wahl.mehrere:
        _wohnungFehlt = wohnungId;
      case WohnungFehlt() when widget.bisher == null && wahl.alle.length == 1:
        // Ohne Feld zur Wahl bliebe sonst die gelöschte das Ziel. Das Band nennt
        // den Grund, der nächste Versuch gilt der einen, die es noch gibt.
        _gewaehlt = wahl.alle.single.id;
        return false;
      default:
        return false;
    }
    formularGueltig(_formular);
    return true;
  }

  Future<void> _loeschen() async {
    final z = widget.bisher!;
    final teile = widget.anhang;
    final mit = switch (teile.length) {
      0 => '.',
      1 => ' – mit ${teile.single}.',
      _ => ' – mit ${teile.take(teile.length - 1).join(', ')} und ${teile.last}.',
    };
    final ja = await loeschenBestaetigen(
      context,
      z.istVorrat ? 'Vorrat löschen?' : 'Zähler löschen?',
      '„${z.name}“ wird gelöscht$mit',
    );
    if (!ja || !mounted) return;
    final gelungen = await schreibe(
      () => ref.read(zaehlerRepositoryProvider).loescheZaehler(z.id),
      text: nichtGeloescht,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  /// Fragt, wenn etwas geändert ist; `false`: Der Dialog bleibt offen.
  Future<bool> _verwerfen() async =>
      !_geaendert ||
      await rueckfrage(
        context,
        titel: 'Änderungen verwerfen?',
        text: 'Was du hier geändert hast, ist noch nicht gespeichert.',
        bestaetigen: 'Verwerfen',
      );

  /// Schließt diesen Dialog und öffnet den nächsten.
  Future<void> _weiterMit(VoidCallback naechster) async {
    if (!await _verwerfen() || !mounted) return;
    schliesseDialog(context);
    naechster();
  }

  Future<void> _wiederOeffnen() async {
    if (!await _verwerfen() || !mounted) return;
    final melder = ScaffoldMessenger.of(context);
    final id = widget.bisher!.id;
    var name = widget.bisher!.name;
    final gelungen = await schreibe(() async {
      await ref.read(zaehlerRepositoryProvider).oeffneZaehlerWieder(id);
      // Der Zusatz „(bis …)“ kann weggefallen sein.
      final db = ref.read(datenbankProvider);
      name = (await (db.select(db.zaehler)..where((z) => z.id.equals(id))).getSingle()).name;
    });
    if (!gelungen || !mounted) return;
    schliesseDialog(context);
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('„$name“ läuft wieder.')));
  }

  // ---- Aufbau ----

  /// Unter dem Band eines abgeschlossenen Zählers: was sich noch nachtragen lässt.
  List<Widget> _abgeschlossenband(DateTime letzterTag, {required bool kannZuordnen}) {
    final onLetzterStand = widget.onLetzterStand;
    final onSchluss = widget.onSchlussabrechnung;
    final band = Dialogband(
      typ: StatusTyp.neutral,
      text: 'Abgeschlossen am ${datumText(letzterTag)}.',
      unten: onLetzterStand == null && onSchluss == null ? Mass.abstand20 : Mass.abstand4,
    );
    return [
      band,
      if (onLetzterStand != null || onSchluss != null)
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand20),
          child: Wrap(
            spacing: Mass.abstand8,
            children: [
              if (onLetzterStand != null)
                TextButton(
                  onPressed: schreibt ? null : () => _weiterMit(onLetzterStand),
                  child: const Text('Letzten Stand eintragen …'),
                ),
              if (onSchluss != null)
                TextButton(
                  onPressed: schreibt || !kannZuordnen ? null : () => _weiterMit(onSchluss),
                  child: const Text('Schlussabrechnung festhalten …'),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _wohnungsfeld(Wohnungswahl wahl) {
    final id = _wohnungId(wahl);
    final stil = Theme.of(context).textTheme.titleMedium;
    String name(Wohnung w) => w.istBeendet ? '${w.name} (beendet)' : w.name;
    final auswahl = [
      for (final w in wahl.alle)
        if (!w.istBeendet || w.id == widget.bisher?.objektId || w.id == id) w,
    ];
    return Formularzeile(felder: [
      DropdownButtonFormField<int>(
        // Gibt es die gewählte nicht mehr, steht das Feld danach leer da.
        key: ValueKey([for (final w in auswahl) w.id].join(',')),
        isExpanded: true,
        icon: auswahlpfeil,
        initialValue: auswahl.any((w) => w.id == id) ? id : null,
        decoration: const InputDecoration(labelText: 'Wohnung', errorMaxLines: 3),
        items: [
          for (final w in auswahl)
            DropdownMenuItem(
              value: w.id,
              child: Titelhinweis(
                titel: name(w),
                stil: stil,
                child: Text(name(w), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
        validator: (_) {
          final gewaehlt = _wohnungId(ref.read(wohnungswahlProvider).value);
          return _wohnungFehlt != null && _wohnungFehlt == gewaehlt
              ? '${const WohnungFehlt()}'
              : null;
        },
        onChanged: (neu) => setState(() => _gewaehlt = neu),
      ),
    ]);
  }

  /// Wie oft an die Ablesung erinnert wird: eigene Tage, die Einstellung oder nie.
  Widget _ablesezeile() {
    const e = Einstellung.ableseintervallTage;
    final eingestellt = ref.watch(einstellungenProvider).value?[e.schluessel];
    final tage = int.tryParse(eingestellt ?? '') ?? int.parse(e.vorgabe!);
    return Formularzeile(felder: [
      Zahlenfeld(
        controller: _intervall,
        bezeichnung: 'Ablesen alle',
        einheit: 'Tage',
        platzhalter: '$tage, wie eingestellt',
        hilfe: 'leer: wie eingestellt',
        gesperrt: _nieErinnern,
        pruefen: _intervallPruefen,
      ),
      Container(
        constraints: const BoxConstraints(minHeight: 56),
        alignment: Alignment.centerLeft,
        child: CheckboxListTile(
          value: _nieErinnern,
          onChanged: (v) => setState(() => _nieErinnern = v ?? false),
          title: const Text('nicht erinnern'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final neu = widget.bisher == null;
    final einheit = _einheit.text.trim();
    final stichtag = ref.watch(stichtagProvider);
    final wahl = ref.watch(wohnungswahlProvider).value;
    final kannZuordnen = wahl != null && wahl.kannZuordnen;
    final quote = _moeglicheQuote(wahl);
    final letzterTag = widget.bisher?.abgeschlossenAm;
    final onAbschliessen = widget.onAbschliessen;
    final (String?, Dialogaktion?) nebenaktion = letzterTag != null
        ? ('Wieder öffnen', _wiederOeffnen)
        : onAbschliessen != null
            ? ('Abschließen …', () => _weiterMit(onAbschliessen))
            : (null, null);

    return Dialograhmen(
      titel: neu
          ? 'Neuer Zähler oder Vorrat'
          : _istVorrat
              ? 'Vorrat bearbeiten'
              : 'Zähler bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: schreibt || !kannZuordnen ? null : _speichern,
      onLoeschen: neu || schreibt ? null : _loeschen,
      nebenaktionText: nebenaktion.$1,
      onNebenaktion: schreibt ? null : nebenaktion.$2,
      kinder: [
        if (letzterTag != null) ..._abgeschlossenband(letzterTag, kannZuordnen: kannZuordnen),
        Formularzeile(felder: [
          TextFormField(
            controller: _name,
            autofocus: neu,
            decoration: const InputDecoration(
              labelText: 'Zähler oder Vorrat',
              errorMaxLines: 3,
            ),
            validator: (t) {
              final name = (t ?? '').trim();
              if (name.isEmpty) return 'Pflichtfeld';
              final v = _vergeben;
              final wohnung = _wohnungId(ref.read(wohnungswahlProvider).value);
              return v != null && v.name == name && v.wohnungId == wohnung ? v.text : null;
            },
          ),
        ]),
        if (wahl != null && wahl.mehrere) _wohnungsfeld(wahl),
        Formularzeile(felder: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _medium,
            decoration: const InputDecoration(labelText: 'Medium'),
            items: [
              for (final m in {...medienvorgaben.keys, _medium})
                DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (m) => m == null ? null : _mediumGewaehlt(m),
          ),
          DropdownButtonFormField<bool>(
            // Die Art folgt dem Medium; der Schlüssel baut das Feld dann neu.
            key: ValueKey(_istVorrat),
            isExpanded: true,
            icon: auswahlpfeil,
            initialValue: _istVorrat,
            decoration: InputDecoration(
              labelText: 'Art',
              helperText: neu ? null : 'steht nach dem Anlegen fest',
            ),
            items: const [
              DropdownMenuItem(value: false, child: Text('Zähler')),
              DropdownMenuItem(value: true, child: Text('Vorrat')),
            ],
            // Die Ablesungen eines Zählers sind keine Bestände – und umgekehrt.
            onChanged: neu ? (v) => setState(() => _istVorrat = v ?? _istVorrat) : null,
          ),
        ]),
        if (_istVorrat) ...[
          Formularzeile(felder: [
            TextFormField(
              controller: _einheit,
              decoration: const InputDecoration(labelText: 'Einheit'),
              onChanged: (_) => setState(() {}),
            ),
            Zahlenfeld(
              controller: _meldebestand,
              bezeichnung: 'Nachbestellen unter',
              einheit: einheit,
            ),
          ]),
          Formularzeile(felder: [
            DatumFeld(
              controller: _beginn,
              bezeichnung: 'Auswertung ab',
              kalenderStart: stichtag,
            ),
            Zahlenfeld(
              controller: _anfangsstand,
              bezeichnung: 'Bestand zu Beginn',
              einheit: einheit,
            ),
          ]),
        ] else ...[
          Formularzeile(felder: [
            TextFormField(
              controller: _nummer,
              decoration: const InputDecoration(labelText: 'Zählernummer'),
            ),
            DropdownButtonFormField<bool>(
              key: ValueKey(_preisInCent),
              isExpanded: true,
              icon: auswahlpfeil,
              initialValue: _preisInCent,
              decoration: const InputDecoration(labelText: 'Arbeitspreis eingeben in'),
              items: const [
                DropdownMenuItem(value: true, child: Text('Cent je Einheit')),
                DropdownMenuItem(value: false, child: Text('Euro je Einheit')),
              ],
              onChanged: (v) => setState(() => _preisInCent = v ?? _preisInCent),
            ),
          ]),
          Formularzeile(felder: [
            TextFormField(
              controller: _einheit,
              decoration: const InputDecoration(labelText: 'Einheit des Zählers'),
              onChanged: (_) => setState(() {}),
            ),
            TextFormField(
              controller: _abrechnungseinheit,
              decoration: InputDecoration(
                labelText: 'Abgerechnet in',
                hintText: einheit.isEmpty ? null : einheit,
                helperText: 'bei Gas: kWh, sonst leer',
              ),
            ),
          ]),
          Formularzeile(felder: [
            DatumFeld(
              controller: _beginn,
              bezeichnung: 'Abrechnungsbeginn',
              kalenderStart: stichtag,
            ),
            Zahlenfeld(
              controller: _anfangsstand,
              bezeichnung: 'Stand bei Beginn',
              einheit: einheit,
            ),
          ]),
        ],
        _ablesezeile(),
        if (quote != null)
          Anteilsschalter(
            quote: quote,
            wert: _mitQuote,
            onChanged: (v) => setState(() => _mitQuote = v),
            hilfe: 'Kosten, Abschläge und Ergebnis zählen dann mit unserem Anteil, Mengen immer '
                'ganz.',
          ),
        Dialogfusstext(
          _istVorrat
              ? 'Lieferungen stehen im Bereich „Lieferungen“, der Bestand wird wie ein '
                  'Zählerstand abgelesen. Ohne „Auswertung ab“ zählt ab der ersten Ablesung. '
                  'Feste Kosten wie Tankmiete oder Wartung gehören in den Bereich „Preise“.'
              : 'Preise, Grundpreis, Abschlag und Anbieter stehen mit ihrem Verlauf im Bereich '
                  '„Preise“.',
        ),
        if (wahl?.fehler case final fehler?) Dialogband(text: wohnungenNichtLesbar(fehler)),
        ...fehlerband,
      ],
    );
  }
}

/// Dialog zum Erfassen und Bearbeiten einer Ablesung
/// (Figma: „Dialog · Ablesung erfassen“, auch „· Zählerwechsel“).
class AblesungDialog extends ConsumerStatefulWidget {
  const AblesungDialog({
    super.key,
    required this.zaehler,
    this.bisher,
    this.vorgabeZaehlerId,
    this.letzterStand = false,
  });

  /// Die Zähler und Vorräte zur Auswahl, mit ihren Ablesungen zum Vergleich;
  /// mindestens einer.
  final List<ZaehlerMitStand> zaehler;

  /// Die zu bearbeitende Ablesung; `null` erfasst eine neue.
  final ZaehlerstandZeile? bisher;

  /// Zähler, der bei einer neuen Ablesung vorgewählt ist.
  final int? vorgabeZaehlerId;

  /// Der fehlende Stand am letzten Tag eines abgeschlossenen Zählers, der dann
  /// feststeht.
  final bool letzterStand;

  @override
  ConsumerState<AblesungDialog> createState() => _AblesungDialogState();
}

class _AblesungDialogState extends ConsumerState<AblesungDialog> with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.zeile.id;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(
      widget.bisher?.datum ??
          (widget.letzterStand ? _zaehler?.zeile.abgeschlossenAm : null) ??
          ref.read(stichtagProvider),
    ),
  );
  late final _stand = Wertcontroller(widget.bisher?.stand);
  late final _neuerStand = Wertcontroller(widget.bisher?.neuerStand);
  late final _notiz = TextEditingController(
    text: widget.letzterStand ? ZaehlerRepository.notizLetzterStand : widget.bisher?.notiz,
  );
  late Ablesart? _ablesart = Ablesart.aus(widget.bisher?.ablesart);

  /// Erst dann wird die Ablesart geschrieben: Eine unbekannte gespeicherte
  /// erscheint als „Nicht angegeben“ und soll dabei nicht verloren gehen.
  bool _ablesartGeaendert = false;
  late bool _wechsel = widget.bisher?.neuerStand != null;

  /// Zähler und Tag, für die es schon eine Ablesung gibt.
  (int, DateTime)? _vorhanden;

  @override
  void dispose() {
    for (final c in [_datum, _stand, _neuerStand, _notiz]) {
      c.dispose();
    }
    super.dispose();
  }

  ZaehlerMitStand? get _zaehler =>
      widget.zaehler.where((z) => z.zeile.id == _zaehlerId).firstOrNull;

  /// Die Eingabe als Ablesung; `null`, solange Datum oder Stand nicht lesbar
  /// sind.
  Rohablesung? get _eingabe {
    final datum = _datum.datum(ref);
    final stand = _stand.wert;
    if (datum == null || stand == null) return null;
    final wechsel = _wechsel && !(_zaehler?.zeile.istVorrat ?? false);
    return (datum: datum, stand: stand, neuerStand: wechsel ? _neuerStand.wert : null);
  }

  /// Ein geänderter Tag liegt höchstens am letzten Tag des Zählers.
  String? _datumPruefen(DateTime tag) {
    if (_vorhanden == (_zaehlerId, tag)) return 'Für diesen Tag gibt es schon eine Ablesung';
    final bisher = widget.bisher;
    final zeile = _zaehler?.zeile;
    if (zeile == null || (bisher?.zaehlerId == _zaehlerId && bisher?.datum == tag)) return null;
    return tagesgrenzeText(frischeZeile(zeile), tag);
  }

  Future<void> _speichern() async {
    _vorhanden = null;
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    final eingabe = _eingabe!;
    final z = _zaehler;
    final bisher = widget.bisher;
    // Wer nur die Notiz oder die Ablesart einer schon gespeicherten Ablesung
    // ändert, wird nicht noch einmal gefragt.
    final geaendert = bisher == null ||
        bisher.zaehlerId != _zaehlerId ||
        bisher.datum != eingabe.datum ||
        bisher.stand != eingabe.stand ||
        bisher.neuerStand != eingabe.neuerStand;
    if (geaendert && z != null) {
      final pruefung = frisch(z)
          .vergleichOhne(bisher?.id)
          .pruefe(eingabe, stichtag: ref.read(stichtagProvider));
      if (pruefung.hinweise.isNotEmpty) {
        final ja = await trotzdemSpeichern(
          context,
          'Ablesung trotzdem speichern?',
          ablesehinweisTexte(pruefung, z.zeile),
        );
        if (!ja || !mounted) return;
      }
    }
    final istVorrat = z?.zeile.istVorrat ?? false;
    final gelungen = await schreibeAm(
      _zaehlerId,
      () => ref.read(zaehlerRepositoryProvider).speichereStand(
            zaehlerId: _zaehlerId,
            datum: eingabe.datum,
            stand: eingabe.stand,
            neuerStand: eingabe.neuerStand,
            notiz: _notiz.text.trim(),
            ablesart: istVorrat || !_ablesartGeaendert
                ? const Value.absent()
                : Value(_ablesart?.schluessel),
            id: bisher?.id,
          ),
      eintrag: Zaehlereintrag.ablesung,
      id: bisher?.id,
      abgefangen: (fehler) {
        if (fehler is! AblesungVorhanden) return false;
        _vorhanden = (_zaehlerId, eingabe.datum);
        formularGueltig(_formular);
        return true;
      },
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    // Der Zähler der gespeicherten Ablesung – nicht die vielleicht umgestellte Auswahl.
    final zaehler = widget.zaehler.where((z) => z.zeile.id == bisher.zaehlerId).firstOrNull;
    final name = zaehler == null ? '' : ' für „${zaehler.zeile.name}“';
    final beginn = zaehler == null ? '' : _beginnText(zaehler, null);
    final ja = await loeschenBestaetigen(
      context,
      'Ablesung löschen?',
      'Die Ablesung vom ${datumText(bisher.datum)}$name '
          '(${mengeText(bisher.stand, zaehler?.zeile.einheit ?? '')}) wird gelöscht.'
          '${bisher.neuerStand == null ? '' : ' Damit entfällt auch der Zählerwechsel an '
              'diesem Tag.'}'
          '${beginn.isEmpty ? '' : ' $beginn'}',
    );
    if (!ja || !mounted) return;
    final gelungen = await schreibe(
      () => ref.read(zaehlerRepositoryProvider).loescheStand(bisher.id),
      text: nichtGeloescht,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  /// Der Satz, wenn mit der [eingabe] (`null`: nach dem Löschen) auch der Stand
  /// bei Beginn von [z] ein anderer wird; sonst leer.
  String _beginnText(ZaehlerMitStand z, Rohablesung? eingabe) {
    final beginn = z.zeile.abrechnungsbeginn;
    final bisherig = z.zeile.standBeiBeginn;
    if (z.zeile.istVorrat || beginn == null || bisherig == null) return '';
    final vortag = plusTage(beginn, -1);
    final dort = z.ablesungen.where((a) => a.zeile.datum == vortag).firstOrNull?.zeile;
    final Vortagsablesung? vorher =
        dort == null ? null : (stand: dort.stand, neuerStand: dort.neuerStand);
    final Vortagsablesung? nachher = eingabe != null && eingabe.datum == vortag
        ? (stand: eingabe.stand, neuerStand: eingabe.neuerStand)
        : dort != null && dort.id == widget.bisher?.id
            ? null
            : vorher;
    final abrechnungen = [
      for (final a in z.abrechnungen)
        if (a.zeile.bis == vortag) a.zeile,
    ]..sort((a, b) => b.id.compareTo(a.id));
    final neu = mitgezogenerBeginn(
      standBeiBeginn: bisherig,
      vorher: vorher,
      nachher: nachher,
      endstand: abrechnungen.firstOrNull?.endstand,
    );
    return neu == null
        ? ''
        : 'Das Abrechnungsjahr beginnt dann mit ${zahlKurz(neu)} statt '
            '${mengeText(bisherig, z.zeile.einheit)}.';
  }

  @override
  Widget build(BuildContext context) {
    final zaehler = _zaehler;
    final einheit = zaehler?.zeile.einheit;
    final istVorrat = zaehler?.zeile.istVorrat ?? false;
    final vergleich = zaehler?.vergleichOhne(widget.bisher?.id);
    final stichtag = ref.watch(stichtagProvider);
    return Dialograhmen(
      titel: widget.letzterStand
          ? 'Letzten Stand eintragen'
          : widget.bisher == null
              ? 'Ablesung erfassen'
              : 'Ablesung bearbeiten',
      formular: _formular,
      onSpeichern: schreibt ? null : _speichern,
      onLoeschen: widget.bisher == null || schreibt ? null : _loeschen,
      kinder: [
        Formularzeile(
          unten: istVorrat ? Mass.abstand20 : Mass.abstand20 - DatumFeld.infoUeberstand,
          felder: [
            Zaehlerauswahl(
              zaehler: [for (final z in widget.zaehler) z.zeile],
              gewaehlt: _zaehlerId,
              wohnungsnamen: wohnungsnamenVon(
                ref.watch(wohnungswahlProvider).value,
                [for (final z in widget.zaehler) z.zeile],
              ),
              onChanged: widget.letzterStand ? null : (id) => setState(() => _zaehlerId = id),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: _datum,
          builder: (context, _) {
            final datum = _datum.datum(ref);
            final tag = DatumFeld(
              controller: _datum,
              bezeichnung: 'Datum',
              kalenderStart: stichtag,
              pflicht: true,
              pruefen: _datumPruefen,
            );
            final stand = Zahlenfeld(
              controller: _stand,
              bezeichnung: istVorrat ? 'Bestand' : 'Zählerstand',
              einheit: einheit,
              pflicht: true,
              autofocus: widget.bisher == null,
              info: istVorrat ? null : standhinweisText,
              hilfe: zaehler == null || vergleich == null || datum == null
                  ? null
                  : davorText(vergleich.vor(datum), zaehler.zeile),
            );
            return Formularzeile(felder: istVorrat ? [tag, stand] : mitInfoRechts(tag, stand));
          },
        ),
        if (!istVorrat) ...[
          Formularzeile(unten: Mass.abstand12, felder: [
            DropdownButtonFormField<Ablesart?>(
              isExpanded: true,
              icon: auswahlpfeil,
              initialValue: _ablesart,
              decoration: const InputDecoration(labelText: 'Wer hat abgelesen?'),
              items: [
                const DropdownMenuItem(child: Text('Nicht angegeben')),
                for (final art in Ablesart.values)
                  DropdownMenuItem(value: art, child: Text(art.bezeichnung)),
              ],
              onChanged: (art) => setState(() {
                _ablesart = art;
                _ablesartGeaendert = true;
              }),
            ),
          ]),
          CheckboxListTile(
            value: _wechsel,
            onChanged: (v) => setState(() => _wechsel = v ?? false),
            title: const Text('Zähler wurde an diesem Tag getauscht'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          const SizedBox(height: Mass.abstand12),
        ],
        if (!istVorrat && _wechsel) ...[
          const Dialogfusstext(
            'Trag den letzten Stand des alten und den ersten Stand des neuen Zählers ein. Der '
            'Verbrauch läuft über den Wechsel hinweg weiter; die Zählernummer änderst du beim '
            'Zähler.',
          ),
          Formularzeile(felder: [
            Zahlenfeld(
              controller: _neuerStand,
              bezeichnung: 'Anfangsstand des neuen Zählers',
              einheit: einheit,
              pflicht: true,
            ),
          ]),
        ],
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        // Ruhig während der Eingabe: Beim Tippen liegt der Stand zwischendurch
        // unter dem vorigen – gewarnt wird erst beim Speichern.
        ListenableBuilder(
          listenable: Listenable.merge([_datum, _stand, _neuerStand]),
          builder: (context, _) {
            final eingabe = _eingabe;
            // Ohne den Stand des neuen Zählers ist der Tausch noch unvollständig.
            final vollstaendig = eingabe != null && (!_wechsel || eingabe.neuerStand != null);
            return Dialogfusstexte([
              if (zaehler != null && vergleich != null && eingabe != null) ...[
                verbrauchText(vergleich.pruefe(eingabe, stichtag: stichtag), zaehler.zeile),
                if (vollstaendig) _beginnText(zaehler, eingabe),
              ],
              if (!istVorrat)
                'Ein hier eingetragener Stand ersetzt nicht die Meldung an den Versorger.',
            ]);
          },
        ),
        ...fehlerband,
      ],
    );
  }
}
