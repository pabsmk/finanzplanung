import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/zaehler_repository.dart';
import '../../domain/zaehler/abschlagsanhalt.dart';
import '../../domain/zaehler/medien.dart';
import '../../domain/zaehler/preise.dart';
import '../../domain/zaehler/stromhinweis.dart';
import '../design/tokens.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/infozeichen.dart';
import '../widgets/rueckfrage.dart';
import '../widgets/status_chip.dart';
import 'dialogfehler.dart';
import 'wohnungen_anbieter.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_bereiche.dart' show stromhinweisFuer;
import 'zaehler_hilfen.dart';

/// Eine Zeile „Preisbestandteil“ im Dialog.
class _Teil {
  _Teil({
    String bezeichnung = '',
    required this.art,
    String betrag = '',
    this.vorlage,
  })  : bezeichnung = TextEditingController(text: bezeichnung),
        betrag = TextEditingController(text: betrag),
        _betragstext = betrag;

  final TextEditingController bezeichnung;
  final TextEditingController betrag;
  Preisart art;

  /// Der gespeicherte Bestandteil. Aus ihm kommt, was der Dialog nicht zeigt,
  /// und der genaue Betrag, solange im Feld noch der gerundete steht.
  final Preisbestandteil? vorlage;
  final String _betragstext;

  /// Der gespeicherte Betrag; `null`, sobald Betrag oder Berechnung geändert sind.
  double? get unveraendert => vorlage != null && vorlage!.art == art && betrag.text == _betragstext
      ? vorlage!.betrag
      : null;

  void dispose() {
    bezeichnung.dispose();
    betrag.dispose();
  }
}

/// Dialog für einen Preisstand: was ab einem Tag gilt – Anbieter, Tarif,
/// Preisbestandteile und Abschlag (Figma: „Dialog · Preisstand bearbeiten“).
class PreisstandDialog extends ConsumerStatefulWidget {
  const PreisstandDialog({
    super.key,
    required this.zaehler,
    this.bisher,
    this.vorgabeZaehlerId,
    this.vorgabeAb,
  });

  /// Die Zähler und Vorräte zur Auswahl; mindestens einer.
  final List<ZaehlerMitStand> zaehler;

  /// Der zu bearbeitende Preisstand; `null` legt einen neuen an.
  final PreisstandMitZeile? bisher;

  /// Zähler, der bei einem neuen Preisstand vorgewählt ist.
  final int? vorgabeZaehlerId;

  /// „Gültig ab“ eines neuen Preisstands; ohne Angabe heute.
  final DateTime? vorgabeAb;

  @override
  ConsumerState<PreisstandDialog> createState() => _PreisstandDialogState();
}

class _PreisstandDialogState extends ConsumerState<PreisstandDialog> with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zeile.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.zeile.id;
  final _ab = TextEditingController();
  final _garantie = TextEditingController();
  final _anbieter = TextEditingController();
  final _tarif = TextEditingController();
  final _abschlag = Wertcontroller();
  final _anzahl = TextEditingController();
  final _faktor = Wertcontroller();
  final _notiz = TextEditingController();
  final _teile = <_Teil>[];

  /// Steht in den gesperrten Feldern, solange „Ohne Abschlag“ gilt; was vorher
  /// dastand, kommt beim Ausschalten zurück.
  final _leer = TextEditingController();
  bool _ohneAbschlag = false;

  /// Die Zahlungen im Jahr, mit denen der Dialog begann, und ihr Text im Feld:
  /// Auch ein unbrauchbarer gespeicherter Wert bleibt, bis ihn jemand ändert.
  int? _anzahlBisher;
  String _anzahltext = '';

  /// Zähler und Tag, für die es schon einen Preisstand gibt.
  (int, DateTime)? _vorhanden;

  ZaehlerMitStand get _z => widget.zaehler.firstWhere((z) => z.zeile.id == _zaehlerId);

  /// Ob Preise je Einheit in Cent eingegeben werden.
  bool get _cent => _z.zeile.preisInCent && !_z.zeile.istVorrat;

  @override
  void initState() {
    super.initState();
    _vorbelegen();
  }

  @override
  void dispose() {
    for (final c in [
      _ab, _garantie, _anbieter, _tarif, _abschlag, _anzahl, _faktor, _notiz, _leer,
    ]) {
      c.dispose();
    }
    for (final t in _teile) {
      t.dispose();
    }
    super.dispose();
  }

  String _betragFuerFeld(Preisbestandteil teil) =>
      zahlGenau(teil.art == Preisart.jeEinheit && _cent ? teil.betrag * 100 : teil.betrag);

  /// Füllt die Felder: beim Bearbeiten mit dem Preisstand, sonst mit dem
  /// neuesten des Zählers – meist ändert sich nur ein Preis – und beim ersten
  /// Preisstand mit dem, was für das Medium üblich ist.
  void _vorbelegen() {
    final z = _z;
    final vorlage = widget.bisher?.stand ?? z.preisstaende.lastOrNull?.stand;
    for (final t in _teile) {
      t.dispose();
    }
    _teile.clear();
    // Beim Bearbeiten der Wert, wie er gespeichert ist – auch ein unbrauchbarer.
    _anzahlBisher = widget.bisher?.zeile.abschlaegeJahr ?? vorlage?.abschlaegeJahr;
    _ohneAbschlag = _anzahlBisher == 0;
    _anzahltext = _anzahlBisher == null || _ohneAbschlag ? '' : '$_anzahlBisher';
    _anzahl.text = _anzahltext;
    final DateTime ab;
    if (vorlage != null) {
      ab = widget.bisher?.stand.gueltigAb ?? widget.vorgabeAb ?? ref.read(stichtagProvider);
      _anbieter.text = vorlage.anbieter;
      _tarif.text = vorlage.tarif;
      _abschlag.wert = vorlage.abschlagMonat == 0 ? null : vorlage.abschlagMonat;
      _faktor.wert = vorlage.faktor;
      for (final teil in vorlage.bestandteile) {
        // Den Preis je Einheit bestimmen bei einem Vorrat die Lieferungen.
        if (z.zeile.istVorrat && teil.art == Preisart.jeEinheit) continue;
        _teile.add(_Teil(
          bezeichnung: teil.bezeichnung,
          art: teil.art,
          betrag: _betragFuerFeld(teil),
          vorlage: teil,
        ));
      }
    } else {
      // Der erste Preisstand gilt auch für alle Tage davor.
      ab = widget.vorgabeAb ?? z.zeile.abrechnungsbeginn ?? ref.read(stichtagProvider);
      final vorgabe = vorgabeFuer(z.zeile.medium);
      _anbieter.clear();
      _tarif.clear();
      _abschlag.wert = null;
      _faktor.wert = z.rechnetUm ? vorgabe.faktor : 1;
      if (!z.zeile.istVorrat) {
        for (final (bezeichnung, art) in vorgabe.bestandteile) {
          _teile.add(_Teil(bezeichnung: bezeichnung, art: art));
        }
      }
    }
    _ab.text = datumText(ab);
    final garantie = widget.bisher?.stand.preisgarantieBis;
    _garantie.text = garantie == null ? '' : datumText(garantie);
    _notiz.text = widget.bisher?.stand.notiz ?? '';
  }

  double get _abschlagWert {
    if (!_ohneAbschlag) return _abschlag.wert ?? 0;
    // Wer an „Ohne Abschlag“ nichts ändert, ändert auch einen Rest darunter nicht.
    return widget.bisher?.zeile.abschlaegeJahr == 0 ? widget.bisher!.zeile.abschlagMonat : 0;
  }

  /// Die Zahlungen im Jahr, wie sie gespeichert werden: 0 ohne Abschlag, `null`
  /// für die üblichen zwölf.
  int? get _abschlaegeJahr {
    if (_z.zeile.istVorrat) return _anzahlBisher;
    if (_ohneAbschlag) return 0;
    final text = _anzahl.text.trim();
    if (text == _anzahltext && _anzahlBisher != 0) return _anzahlBisher;
    return switch (_zahlungen(text)) { 12 => null, final n => n };
  }

  static int? _zahlungen(String text) {
    final n = RegExp(r'^\d{1,2}$').hasMatch(text) ? int.parse(text) : 0;
    return n >= 1 && n <= 12 ? n : null;
  }

  String? _anzahlPruefen(String text) =>
      _ohneAbschlag || text.isEmpty || text == _anzahltext || _zahlungen(text) != null
          ? null
          : '1 bis 12, ganze Zahl';

  /// Der Preisstand aus den Feldern; `null`, solange etwas fehlt.
  Preisstand? _lesen() {
    final ab = datumAusFeld(ref, _ab.text);
    if (ab == null) return null;
    final bestandteile = <Preisbestandteil>[];
    for (final t in _teile) {
      final eingabe = zahlAusText(t.betrag.text);
      if (eingabe == null) return null;
      bestandteile.add(Preisbestandteil(
        bezeichnung: t.bezeichnung.text.trim(),
        art: t.art,
        betrag: t.unveraendert ??
            (t.art == Preisart.jeEinheit && _cent ? eingabe / 100 : eingabe),
        zaehlwerk: t.vorlage?.zaehlwerk,
        ohneAbzugszaehler: t.vorlage?.ohneAbzugszaehler,
      ));
    }
    final z = _z;
    return Preisstand(
      gueltigAb: ab,
      bestandteile: bestandteile,
      abschlagMonat: z.zeile.istVorrat ? 0 : _abschlagWert,
      abschlaegeJahr: _abschlaegeJahr,
      // Der Tag gehört zu genau diesem Preisstand, nicht zu einem nach ihm.
      mitgeteiltAm: widget.bisher?.stand.mitgeteiltAm,
      faktor: z.rechnetUm ? _faktor.wert ?? 1 : 1,
      anbieter: _anbieter.text.trim(),
      tarif: _tarif.text.trim(),
      preisgarantieBis: datumAusFeld(ref, _garantie.text),
      notiz: _notiz.text.trim(),
    );
  }

  Future<void> _speichern() async {
    _vorhanden = null;
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    final stand = _lesen();
    if (stand == null) return;
    final gelungen = await schreibeAm(
      _zaehlerId,
      () => ref.read(zaehlerRepositoryProvider).speicherePreisstand(
            zaehlerId: _zaehlerId,
            stand: stand,
            id: widget.bisher?.zeile.id,
          ),
      eintrag: Zaehlereintrag.preisstand,
      id: widget.bisher?.zeile.id,
      abgefangen: (fehler) {
        if (fehler is! PreisstandVorhanden) return false;
        _vorhanden = (_zaehlerId, stand.gueltigAb);
        formularGueltig(_formular);
        return true;
      },
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  Future<void> _loeschen() async {
    final p = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Preisstand löschen?',
      'Der Preisstand ab ${datumText(p.stand.gueltigAb)} wird gelöscht. Für seine Zeit gilt '
          'dann der Preisstand davor – oder, wenn es keinen gibt, der nächste.',
    );
    if (!ja || !mounted) return;
    final gelungen = await schreibe(
      () => ref.read(zaehlerRepositoryProvider).loeschePreisstand(p.zeile.id),
      text: nichtGeloescht,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  /// „11 × 80,00 € = 880,00 € im Jahr“ bei weniger als zwölf Zahlungen; sonst leer.
  String _rechenzeile() {
    final betrag = _abschlag.wert;
    final anzahl = _zahlungen(_anzahl.text.trim());
    if (_ohneAbschlag || betrag == null || anzahl == null || anzahl == 12) return '';
    return '$anzahl × ${euro(betrag)} = ${euro(betrag * anzahl)} im Jahr';
  }

  /// Der Anhalt aus dem letzten Jahresverbrauch und den Preisen im Dialog; `null`,
  /// solange eines der Felder nicht lesbar ist.
  Abschlagsanhalt? _anhalt() {
    final z = _z;
    if (z.zeile.istVorrat || _ohneAbschlag) return null;
    if (zahlPruefen(_abschlag.text, pflicht: false) != null) return null;
    if (_anzahlPruefen(_anzahl.text.trim()) != null) return null;
    if (_teile.any((t) => zahlPruefen(t.betrag.text) != null)) return null;
    if (z.rechnetUm && zahlPruefen(_faktor.text) != null) return null;
    final stand = _lesen();
    if (stand == null) return null;
    final letzte = z.abrechnungen.firstOrNull?.vergleich;
    return abschlagsanhalt(
      stand: stand,
      letzteAbrechnung: letzte == null ? null : (verbrauch: letzte.verbrauch, tage: letzte.tage),
      hochrechnung: z.stand.prognoseJahresverbrauch,
    );
  }

  /// Was die Eingaben bedeuten – und was sich gegenüber bisher ändert.
  String _zusammenfassung() {
    final neu = _lesen();
    if (neu == null) return '';
    final z = _z;
    final saetze = <String>[];
    if (z.zeile.istVorrat) {
      saetze.add('Feste Kosten: ${euro(neu.grundpreisJahr)} im Jahr.');
    } else {
      final jeEinheit = preisJeEinheit(neu.arbeitspreis, inCent: _cent, einheit: z.zeile.einheit);
      saetze.add('Entspricht $jeEinheit und ${euro(neu.grundpreisJahr)} Grundpreis im Jahr.');
    }
    // Verglichen wird mit dem, was bis zu diesem Tag gilt.
    final davor = z.preise.staende
        .where((s) => s.gueltigAb.isBefore(neu.gueltigAb) && s != widget.bisher?.stand)
        .lastOrNull;
    if (davor != null) {
      final mehr = vergleichePreise(
        davor,
        neu,
        jahresverbrauch: z.stand.prognoseJahresverbrauch,
      ).mehrkostenJahr;
      if (mehr != null && mehr.abs() >= 0.5) {
        saetze.add(
          'Beim hochgerechneten Verbrauch rund ${euroGanz(mehr.abs())} '
          '${mehr > 0 ? 'mehr' : 'weniger'} im Jahr als bisher.',
        );
      }
    }
    return saetze.join(' ');
  }

  /// Betrag und Zahl der Zahlungen, der Haken „Ohne Abschlag“ und darunter, was
  /// das im Jahr ergibt.
  List<Widget> _abschlagsfelder() => [
        Formularzeile(unten: Mass.abstand12, felder: [
          Zahlenfeld(
            controller: _ohneAbschlag ? _leer : _abschlag,
            bezeichnung: 'Abschlag',
            einheit: '€',
            hilfe: 'Betrag je Zahlung',
            gesperrt: _ohneAbschlag,
            pruefen: (text) =>
                _ohneAbschlag ? null : zahlPruefen(text, pflicht: false),
          ),
          Zahlenfeld(
            controller: _ohneAbschlag ? _leer : _anzahl,
            bezeichnung: 'Zahlungen im Jahr',
            platzhalter: '12',
            gesperrt: _ohneAbschlag,
            pruefen: _anzahlPruefen,
          ),
        ]),
        CheckboxListTile(
          value: _ohneAbschlag,
          onChanged: (v) => setState(() => _ohneAbschlag = v ?? false),
          title: const Text('Ohne Abschlag'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
        ),
        ListenableBuilder(
          listenable: Listenable.merge([
            _ab, _abschlag, _anzahl, _faktor,
            for (final t in _teile) t.betrag,
          ]),
          builder: (context, _) => _abschlagstexte(context, _rechenzeile(), _anhalt()),
        ),
      ];

  static Widget _abschlagstexte(
    BuildContext context,
    String rechenzeile,
    Abschlagsanhalt? anhalt,
  ) {
    final stil = Theme.of(context).textTheme.bodyMedium;
    if (rechenzeile.isEmpty && anhalt == null) return const SizedBox(height: Mass.abstand12);
    return Padding(
      padding: const EdgeInsets.only(top: Mass.abstand12, bottom: Mass.abstand20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rechenzeile.isNotEmpty)
            Text(rechenzeile, style: stil?.copyWith(color: AppFarben.textPrimaer)),
          if (rechenzeile.isNotEmpty && anhalt != null) const SizedBox(height: Mass.abstand4),
          if (anhalt != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Anhalt für den Abschlag: ${euro(anhalt.betrag)}'
                    '${anhalt.nachHochrechnung ? ' – nach der Hochrechnung' : ''}',
                    style: stil?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ),
                const SizedBox(width: Mass.abstand4),
                const Infozeichen(
                  'Das ist ein Anhalt aus deinem letzten Verbrauch und deinen Preisen. Den '
                  'Abschlag legt der Versorger fest.',
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final z = _z;
    final istVorrat = z.zeile.istVorrat;
    final stichtag = ref.watch(stichtagProvider);
    final einheit = z.abrechnungseinheit;
    final arten = [if (!istVorrat) Preisart.jeEinheit, Preisart.jeMonat, Preisart.jeJahr];
    String artText(Preisart art) => switch (art) {
          Preisart.jeEinheit => einheit.isEmpty ? 'je Einheit' : 'je $einheit',
          Preisart.jeMonat => 'pro Monat',
          Preisart.jeJahr => 'pro Jahr',
        };

    return Dialograhmen(
      titel: widget.bisher == null ? 'Neuer Preisstand' : 'Preisstand bearbeiten',
      formular: _formular,
      breite: 608,
      onSpeichern: schreibt ? null : _speichern,
      onLoeschen: widget.bisher == null || schreibt ? null : _loeschen,
      kinder: [
        Dialoghinweis(
          istVorrat
              ? 'Der Preis je Einheit ergibt sich bei einem Vorrat aus den Lieferungen. Hier '
                  'stehen feste Kosten, z. B. Tankmiete oder Wartung – ab dem Datum, bis der '
                  'nächste Preisstand beginnt.'
              : 'Ein Preisstand gilt ab seinem Datum, bis der nächste beginnt. Die früheren '
                  'bleiben stehen – so lässt sich nachlesen, wann welcher Preis galt.',
        ),
        Formularzeile(felder: [
          Zaehlerauswahl(
            // Der Schlüssel hält die Auswahl fest, wenn sich die Liste ändert.
            key: ValueKey(_zaehlerId),
            zaehler: [for (final z in widget.zaehler) z.zeile],
            gewaehlt: _zaehlerId,
            bezeichnung: 'Zähler oder Vorrat',
            wohnungsnamen: wohnungsnamenVon(
              ref.watch(wohnungswahlProvider).value,
              [for (final z in widget.zaehler) z.zeile],
            ),
            onChanged: widget.bisher != null
                ? null
                : (id) => setState(() {
                      _zaehlerId = id;
                      _vorbelegen();
                    }),
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _ab,
            bezeichnung: 'Gültig ab',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: (tag) => _vorhanden == (_zaehlerId, tag)
                ? 'Für diesen Tag gibt es schon einen Preisstand'
                : null,
          ),
          DatumFeld(
            controller: _garantie,
            bezeichnung: 'Preisgarantie bis',
            kalenderStart: stichtag,
          ),
        ]),
        if (stromhinweisFuer(z, stichtag))
          const Dialogband(typ: StatusTyp.info, text: stromhinweisText),
        Formularzeile(felder: [
          TextFormField(
            controller: _anbieter,
            decoration: const InputDecoration(labelText: 'Anbieter'),
          ),
          TextFormField(
            controller: _tarif,
            decoration: const InputDecoration(labelText: 'Tarif'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: Mass.abstand12),
          child: Text(
            istVorrat ? 'Feste Kosten' : 'Preisbestandteile',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppFarben.textPrimaer),
          ),
        ),
        for (final teil in _teile)
          Padding(
            key: ObjectKey(teil),
            padding: const EdgeInsets.only(bottom: Mass.abstand12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: TextFormField(
                    controller: teil.bezeichnung,
                    decoration: const InputDecoration(labelText: 'Bezeichnung'),
                    validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
                  ),
                ),
                const SizedBox(width: Mass.abstand12),
                Expanded(
                  flex: 4,
                  child: DropdownButtonFormField<Preisart>(
                    isExpanded: true,
                    icon: auswahlpfeil,
                    initialValue: teil.art,
                    decoration: const InputDecoration(labelText: 'Berechnung'),
                    items: [
                      for (final art in arten)
                        DropdownMenuItem(value: art, child: Text(artText(art))),
                    ],
                    onChanged: (art) => setState(() => teil.art = art ?? teil.art),
                  ),
                ),
                const SizedBox(width: Mass.abstand12),
                Expanded(
                  flex: 4,
                  child: Zahlenfeld(
                    controller: teil.betrag,
                    bezeichnung: 'Betrag',
                    einheit: teil.art == Preisart.jeEinheit && _cent ? 'ct' : '€',
                    pflicht: true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: Mass.abstand4),
                  child: IconButton(
                    tooltip: 'Bestandteil entfernen',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(() {
                      _teile.remove(teil);
                      teil.dispose();
                    }),
                  ),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _teile.add(_Teil(art: arten.first))),
            icon: const Icon(Icons.add, size: 18),
            label: Text(istVorrat ? 'Kosten hinzufügen' : 'Bestandteil hinzufügen'),
          ),
        ),
        const SizedBox(height: Mass.abstand16),
        if (!istVorrat) ...[
          ..._abschlagsfelder(),
          if (z.rechnetUm)
            Formularzeile(felder: [
              Zahlenfeld(
                controller: _faktor,
                bezeichnung: 'Umrechnung: $einheit je ${z.zeile.einheit}',
                pflicht: true,
                hilfe: 'steht auf der Abrechnung (Gas: Zustandszahl × Brennwert)',
              ),
            ]),
        ],
        Formularzeile(felder: [
          TextFormField(
            controller: _notiz,
            decoration: const InputDecoration(labelText: 'Notiz'),
          ),
        ]),
        ListenableBuilder(
          listenable: Listenable.merge([
            _ab, _abschlag, _faktor,
            for (final t in _teile) t.betrag,
          ]),
          builder: (context, _) {
            final text = _zusammenfassung();
            return text.isEmpty ? const SizedBox.shrink() : Dialogfusstext(text);
          },
        ),
        ...fehlerband,
      ],
    );
  }
}

/// Dialog für einen Bonus oder eine Gutschrift (Figma: „Dialog · Gutschrift
/// erfassen“).
class GutschriftDialog extends ConsumerStatefulWidget {
  const GutschriftDialog({super.key, required this.zaehler, this.bisher, this.vorgabeZaehlerId});

  /// Die Zähler und Vorräte zur Auswahl; mindestens einer.
  final List<ZaehlerZeile> zaehler;

  /// Die zu bearbeitende Gutschrift; `null` erfasst eine neue.
  final GutschriftZeile? bisher;
  final int? vorgabeZaehlerId;

  @override
  ConsumerState<GutschriftDialog> createState() => _GutschriftDialogState();
}

class _GutschriftDialogState extends ConsumerState<GutschriftDialog> with Dialogfehler {
  final _formular = GlobalKey<FormState>();
  late int _zaehlerId =
      widget.bisher?.zaehlerId ?? widget.vorgabeZaehlerId ?? widget.zaehler.first.id;
  late final _datum = DatumController(
    art: Datumsart.vergangen,
    text: datumText(widget.bisher?.datum ?? ref.read(stichtagProvider)),
  );
  late final _betrag = Wertcontroller(widget.bisher?.betrag);
  late final _bezeichnung = TextEditingController(text: widget.bisher?.bezeichnung);

  @override
  void dispose() {
    for (final c in [_datum, _betrag, _bezeichnung]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _speichern() async {
    vergissFehler();
    if (!formularGueltig(_formular)) return;
    final gelungen = await schreibeAm(
      _zaehlerId,
      () => ref.read(zaehlerRepositoryProvider).speichereGutschrift(
            zaehlerId: _zaehlerId,
            datum: _datum.datum(ref)!,
            bezeichnung: _bezeichnung.text.trim(),
            betrag: _betrag.wert!,
            id: widget.bisher?.id,
          ),
      eintrag: Zaehlereintrag.gutschrift,
      id: widget.bisher?.id,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  Future<void> _loeschen() async {
    final bisher = widget.bisher!;
    final ja = await loeschenBestaetigen(
      context,
      'Gutschrift löschen?',
      '„${bisher.bezeichnung}“ vom ${datumText(bisher.datum)} über ${euro(bisher.betrag)} wird '
          'gelöscht.',
    );
    if (!ja || !mounted) return;
    final gelungen = await schreibe(
      () => ref.read(zaehlerRepositoryProvider).loescheGutschrift(bisher.id),
      text: nichtGeloescht,
    );
    if (gelungen && mounted) schliesseDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Gutschrift erfassen' : 'Gutschrift bearbeiten',
      formular: _formular,
      onSpeichern: schreibt ? null : _speichern,
      onLoeschen: widget.bisher == null || schreibt ? null : _loeschen,
      kinder: [
        const Dialoghinweis(
          'Ein Neukundenbonus, Sofortbonus oder eine Gutschrift mindert die Kosten des '
          'Abrechnungsjahres, in das das Datum fällt.',
        ),
        Formularzeile(felder: [
          Zaehlerauswahl(
            zaehler: widget.zaehler,
            gewaehlt: _zaehlerId,
            bezeichnung: 'Zähler oder Vorrat',
            wohnungsnamen: wohnungsnamenVon(
              ref.watch(wohnungswahlProvider).value,
              widget.zaehler,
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
          ),
          Zahlenfeld(
            controller: _betrag,
            bezeichnung: 'Betrag',
            einheit: '€',
            pflicht: true,
            autofocus: widget.bisher == null,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _bezeichnung,
            decoration: const InputDecoration(labelText: 'Bezeichnung'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        ...fehlerband,
      ],
    );
  }
}
