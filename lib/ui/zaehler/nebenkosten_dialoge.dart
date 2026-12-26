import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../design/tokens.dart';
import '../einstellungen/einstellungen_anbieter.dart' show parameterzeilenProvider;
import '../jahresplan/posten_bezahlt_dialog.dart' show postenfehlerInsBild;
import '../steuer/erklaerungen_anbieter.dart' show abgegebeneErklaerungenProvider;
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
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

String? _anzahlPruefen(String? text) {
  if (zahlZuGross(text)) return zahlZuGrossText;
  final zahl = int.tryParse((text ?? '').trim());
  return zahl == null || zahl < 1 ? 'Ganze Zahl ab 1' : null;
}

/// Kurzer Name einer Art nach § 35a in Zeilen und Hinweisen.
String kurzname35a(Paragraf35a art) => switch (art) {
      Paragraf35a.haushaltsnah => 'Dienstleistungen',
      Paragraf35a.handwerker => 'Handwerkerleistungen',
      Paragraf35a.keine => art.bezeichnung,
    };

/// „2 Belege für 2026 angelegt.“
String _angelegt(int belege, int steuerjahr) =>
    '${belege == 1 ? '1 Beleg' : '$belege Belege'} für $steuerjahr angelegt.';

void _melde(ScaffoldMessengerState melder, String text) => melder
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Was der Nutzer erfährt, wenn das Schreiben mit [fehler] scheitert.
String nichtGespeichert(Object fehler) =>
    'Das ließ sich nicht speichern. (${fehlerKurz(fehler)})';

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

/// Ein Steuerjahr zur Wahl mit dem Grund, aus dem es dort steht: Zugang oder
/// Zeitraum. Jedes andere steht ohne Zusatz da.
String _jahrtext(int jahr, {DateTime? zugang, DateTime? von, DateTime? bis}) {
  final erhalten = zugang?.year == jahr ? datumText(zugang!) : null;
  final imZeitraum = zeitraumjahre(von: von, bis: bis).contains(jahr);
  return switch ((erhalten, imZeitraum)) {
    (final tag?, true) => '$jahr – erhalten am $tag, auch Zeitraum der Abrechnung',
    (final tag?, false) => '$jahr – Abrechnung erhalten am $tag',
    (null, true) => '$jahr – Zeitraum der Abrechnung',
    (null, false) => '$jahr',
  };
}

/// Auswahlfeld „Steuerjahr“ aus Wert und Text. Der längste Text ist breiter als
/// das Feld: In der Liste bricht er um, im Feld wird er kleiner – gekürzt fehlte
/// der Grund, aus dem das Jahr dort steht.
class _Steuerjahrfeld<T extends Object> extends StatelessWidget {
  const _Steuerjahrfeld({
    required this.wert,
    required this.auswahl,
    required this.onChanged,
    this.hilfe,
  });

  final T? wert;
  final List<(T, String)> auswahl;
  final ValueChanged<T?> onChanged;
  final String? hilfe;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
        isExpanded: true,
        itemHeight: null,
        icon: _pfeil,
        initialValue: wert,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: InputDecoration(labelText: 'Steuerjahr', helperText: hilfe),
        selectedItemBuilder: (_) => [
          for (final (_, text) in auswahl)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(text),
            ),
        ],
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

/// Hält die Beträge nach § 35a der laufenden Abrechnung für ein Steuerjahr als
/// Belege fest (Figma: „Dialog · § 35a-Beträge festhalten“).
class Paragraf35aDialog extends ConsumerStatefulWidget {
  const Paragraf35aDialog({super.key, required this.eckdaten, required this.betraege});

  final Eckdaten eckdaten;
  final List<Paragraf35aBetrag> betraege;

  @override
  ConsumerState<Paragraf35aDialog> createState() => _Paragraf35aDialogState();
}

class _Paragraf35aDialogState extends ConsumerState<Paragraf35aDialog> {
  final _formular = GlobalKey<FormState>();
  late int? _steuerjahr = widget.eckdaten.erhaltenAm?.year;

  /// Die Jahre vom Öffnen: Wechselt das Jahr bei offenem Dialog, fiele ein
  /// schon gewähltes sonst aus der Auswahl.
  late final List<int> _jahre;

  /// Warum der letzte Versuch gescheitert ist.
  String? _fehler;

  @override
  void initState() {
    super.initState();
    final Eckdaten(:von, :bis, :erhaltenAm) = widget.eckdaten;
    _jahre = steuerjahreZurWahl(
      zugang: erhaltenAm,
      von: von,
      bis: bis,
      stichtagjahr: ref.read(stichtagProvider).year,
    );
  }

  Future<void> _festhalten() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!_formular.currentState!.validate()) return;
    final steuerjahr = _steuerjahr!;
    final int belege;
    try {
      belege = await ref.read(nebenkostenRepositoryProvider).halteParagraf35aFest(
            steuerjahr: steuerjahr,
            betraege: widget.betraege,
            am: ref.read(stichtagProvider),
          );
    } catch (fehler) {
      if (mounted) setState(() => _fehler = nichtGespeichert(fehler));
      return;
    }
    if (!mounted) return;
    final melder = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    // Ohne neuen Beleg war schon festgehalten; dann gibt es nichts zu melden.
    if (belege > 0) _melde(melder, _angelegt(belege, steuerjahr));
  }

  @override
  Widget build(BuildContext context) {
    final Eckdaten(:wohnform, :von, :bis, erhaltenAm: zugang) = widget.eckdaten;
    final miete = wohnform == Wohnform.miete;
    final abgegeben = ref.watch(abgegebeneErklaerungenProvider).value ?? const [];
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    return Dialograhmen(
      titel: '§ 35a-Beträge festhalten',
      formular: _formular,
      speichernText: 'Festhalten',
      onSpeichern: _festhalten,
      kinder: [
        for (final (:art, :betrag) in widget.betraege)
          Kennzahlzeile(
            bezeichnung: art == Paragraf35a.haushaltsnah
                ? 'Haushaltsnahe Dienstleistungen'
                : 'Handwerkerleistungen',
            wert: euro(betrag),
          ),
        const SizedBox(height: Mass.abstand20),
        _Steuerjahrfeld<int>(
          wert: _steuerjahr,
          auswahl: [
            for (final jahr in _jahre)
              (jahr, _jahrtext(jahr, zugang: zugang, von: von, bis: bis)),
          ],
          hilfe: 'Die Wahl gilt für alle Beträge dieser Abrechnung.',
          onChanged: (jahr) => setState(() => _steuerjahr = jahr),
        ),
        const SizedBox(height: Mass.abstand16),
        for (final hinweis in [
          if (zugang == null)
            'Das Datum, an dem du die Abrechnung bekommen hast, fehlt. Wähle das Steuerjahr '
                'selbst.',
          if (miete) ...[
            'Vorgabe ist das Jahr, in dem du die Abrechnung bekommen hast. Laufende Leistungen '
                'wie Reinigung darfst du auch im Jahr der Vorauszahlungen ansetzen, aber nie '
                'doppelt.',
            'Weist die Abrechnung die Beträge nicht getrennt aus, bitte den Vermieter um eine '
                'Bescheinigung nach § 35a EStG.',
          ] else ...[
            'Bei eigenen Rechnungen zählt das Jahr, in dem du bezahlt hast, in einer '
                'Eigentümergemeinschaft in der Regel das Jahr des Beschlusses über die '
                'Abrechnung. Setz keinen Betrag doppelt an.',
            'Weist eine Abrechnung der Eigentümergemeinschaft die Beträge nicht getrennt aus, '
                'bitte den Verwalter um eine Bescheinigung nach § 35a EStG.',
          ],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: Mass.abstand8),
            child: Text(hinweis, style: klein),
          ),
        if (_steuerjahr case final jahr?
            when abgegeben.any((a) => a.schluessel.steuerjahr == jahr))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Mass.abstand8),
            child: Hinweisband(typ: StatusTyp.neutral, text: _schonAbgegeben(jahr)),
          ),
        const SizedBox(height: Mass.abstand8),
        if (_fehler case final fehler?) _Fehlerband(fehler),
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
      (beleg.datum != stand.zugang && beleg.datum != stand.festgehaltenAm) ||
      beleg.erstattung != 0 ||
      !beleg.belegVorhanden ||
      beleg.notiz != belegnotiz35a(von: beleg.zeitraumVon, bis: beleg.zeitraumBis) ||
      !gleicherCent(beleg.betrag, betrag);
}

/// Fragt nach, bevor das Festhalten der Beträge nach § 35a gelöst wird
/// (Figma: „Rückfrage · Festhalten lösen“): wie viele Belege verschwinden, in
/// welchem Jahr die Beträge danach zählen und was dabei verloren geht.
Future<bool> paragraf35aLoesenBestaetigen(
  BuildContext context, {
  required Paragraf35aStand stand,
  required Eckdaten eckdaten,
  required Set<int> abgegebeneJahre,
}) {
  final belege = stand.belege;
  final danach = eckdaten.erhaltenAm?.year;
  final bisher = belege.isEmpty ? null : steuerjahrVon(belege.first);
  final geaendert = belege.any((b) => _geaendert(b, stand));
  return rueckfrage(
    context,
    titel: 'Festhalten lösen?',
    text: [
      if (belege.isNotEmpty)
        'Die App löscht ${belege.length == 1 ? '1 Beleg' : '${belege.length} Belege'} dieser '
            'Abrechnung aus dem Modul Steuer.',
      danach == null
          ? 'Ohne „Abrechnung erhalten am“ zählen die Beträge danach in keinem Steuerjahr.'
          : 'Danach zählen wieder die Beträge, die hier stehen, im Steuerjahr $danach.',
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

/// Die Antwort auf [neueAbrechnungFragen]: ob eine [neu]e Abrechnung beginnt,
/// ob ihre Kosten schon eingetragen sind und für welches [steuerjahr] die
/// Beträge der bisherigen vorher festzuhalten sind – `null` heißt gar nicht.
typedef Abrechnungswahl = ({bool neu, bool kostenSchonNeu, int? steuerjahr});

/// Fragt nach geänderten Tagen der Eckdaten, ob eine neue Abrechnung beginnt
/// (Figma: „Rückfrage · Neue Abrechnung“). [bisher] sind die gespeicherten
/// Eckdaten. `null`, wenn abgebrochen wurde – auch mit Escape oder einem Klick
/// daneben.
Future<Abrechnungswahl?> neueAbrechnungFragen(
  BuildContext context, {
  required Paragraf35aStand stand,
  required Eckdaten bisher,
  required int stichtagjahr,
}) =>
    showDialog<Abrechnungswahl>(
      context: context,
      builder: (_) =>
          _NeueAbrechnungFrage(stand: stand, bisher: bisher, stichtagjahr: stichtagjahr),
    );

class _NeueAbrechnungFrage extends StatefulWidget {
  const _NeueAbrechnungFrage({
    required this.stand,
    required this.bisher,
    required this.stichtagjahr,
  });

  final Paragraf35aStand stand;
  final Eckdaten bisher;
  final int stichtagjahr;

  @override
  State<_NeueAbrechnungFrage> createState() => _NeueAbrechnungFrageState();
}

class _NeueAbrechnungFrageState extends State<_NeueAbrechnungFrage> {
  final _formular = GlobalKey<FormState>();
  bool _kostenSchonNeu = false;

  /// Die Wahl ohne Zugangsdatum: ein Steuerjahr oder – ohne [jahr] – „nicht
  /// festhalten“; `null`, solange nichts gewählt ist.
  ({int? jahr})? _wahl;

  bool get _festgehalten => widget.stand.festgehalten;
  int? get _zugangsjahr => widget.bisher.erhaltenAm?.year;

  void _neu() {
    if (!_formular.currentState!.validate()) return;
    Navigator.of(context).pop((
      neu: true,
      kostenSchonNeu: _kostenSchonNeu,
      steuerjahr: _festgehalten || _kostenSchonNeu ? null : _zugangsjahr ?? _wahl?.jahr,
    ));
  }

  String get _text {
    const anlass = 'Du hast Zeitraum oder Zugang geändert.';
    if (_festgehalten) {
      return '$anlass Bei einer neuen Abrechnung bleiben die festgehaltenen § 35a-Belege der '
          'bisherigen stehen. Hast du nur berichtigt, ändert sich an den Belegen nichts.';
    }
    final summe = euro(widget.stand.betraege.fold<double>(0, (s, b) => s + b.betrag));
    return switch (_zugangsjahr) {
      null => '$anlass Die bisherige Abrechnung hat § 35a-Beträge von zusammen $summe, aber '
          'kein Datum unter „Abrechnung erhalten am“. Wähle, für welches Steuerjahr die App sie '
          'bei einer neuen Abrechnung festhält.',
      final jahr => '$anlass Bei einer neuen Abrechnung hält die App vorher die § 35a-Beträge '
          'der bisherigen fest: zusammen $summe für $jahr.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final Eckdaten(:von, :bis) = widget.bisher;
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    return AlertDialog(
      scrollable: true,
      title: const Text('Ist das eine neue Abrechnung?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: Form(
          key: _formular,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_text),
              if (!_kostenSchonNeu) ...[
                const SizedBox(height: Mass.abstand16),
                const Text(
                  'Die Kosten setzt die App dann auf 0 €, dein bisheriger Anteil wird zum '
                  'Vorjahr.',
                ),
                if (!_festgehalten && _zugangsjahr == null) ...[
                  const SizedBox(height: Mass.abstand20),
                  _Steuerjahrfeld<({int? jahr})>(
                    wert: _wahl,
                    auswahl: [
                      for (final jahr in steuerjahreZurWahl(
                        von: von,
                        bis: bis,
                        stichtagjahr: widget.stichtagjahr,
                      ))
                        ((jahr: jahr), _jahrtext(jahr, von: von, bis: bis)),
                      ((jahr: null), 'nicht festhalten'),
                    ],
                    onChanged: (wahl) => setState(() => _wahl = wahl),
                  ),
                ],
              ],
              const SizedBox(height: Mass.abstand16),
              CheckboxListTile(
                value: _kostenSchonNeu,
                onChanged: (wert) => setState(() => _kostenSchonNeu = wert ?? false),
                title: const Text('Die Kosten der neuen Abrechnung stehen schon da'),
                subtitle: Text(
                  _festgehalten
                      ? 'Dann bleiben die Kosten, wie sie sind.'
                      : 'Dann bleiben die Kosten, wie sie sind, und für die bisherige Abrechnung '
                          'hält die App nichts fest. Fehlen ihre § 35a-Beträge, trag sie im '
                          'Modul „Steuer“ als Beleg ein.',
                  style: klein,
                ),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ],
          ),
        ),
      ),
      // Passen die drei Knöpfe nicht nebeneinander, stehen sie untereinander.
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context)
              .pop((neu: false, kostenSchonNeu: false, steuerjahr: null)),
          child: const Text('Nein, nur berichtigt'),
        ),
        FilledButton(onPressed: _neu, child: const Text('Ja, neue Abrechnung')),
      ],
    );
  }
}

/// Dialog für Zeitraum, Flächen, Personen und Vorauszahlung der Abrechnung
/// (Figma: „Dialog · Eckdaten ändern“).
class EckdatenDialog extends ConsumerStatefulWidget {
  const EckdatenDialog({super.key, this.bisher});

  /// Die gespeicherten Eckdaten; `null` beim ersten Ausfüllen.
  final NebenkosteneckdatenZeile? bisher;

  @override
  ConsumerState<EckdatenDialog> createState() => _EckdatenDialogState();
}

class _EckdatenDialogState extends ConsumerState<EckdatenDialog> {
  final _formular = GlobalKey<FormState>();
  late Wohnform _wohnform = Wohnform.von(widget.bisher?.wohnform ?? Wohnform.miete.bezeichnung);
  late final _von = _datum(widget.bisher?.von);
  late final _bis = _datum(widget.bisher?.bis);
  late final _erhalten = DatumController(
    art: Datumsart.vergangen,
    text: widget.bisher?.erhaltenAm == null ? '' : datumText(widget.bisher!.erhaltenAm!),
  );
  late final _vorauszahlung = BetragController(
    wert: widget.bisher?.vorauszahlungMonat,
    gespeichert: Betragseinheit.monat,
    leerBeiNull: true,
    format: zahlGenau,
  );
  late final _wohnflaeche = _zahl(widget.bisher?.wohnflaeche);
  late final _wohnflaecheHaus = _zahl(widget.bisher?.wohnflaecheHaus);
  late final _personen = TextEditingController(text: '${widget.bisher?.personen ?? 1}');
  late final _personenHaus = TextEditingController(text: '${widget.bisher?.personenHaus ?? 1}');
  late final _einheiten = TextEditingController(text: '${widget.bisher?.einheiten ?? 1}');
  late final _vergleichswert = _zahl(widget.bisher?.vergleichswert);

  /// Warum der letzte Versuch zu speichern gescheitert ist.
  String? _fehler;

  static TextEditingController _datum(DateTime? d) =>
      TextEditingController(text: d == null ? '' : datumText(d));
  static TextEditingController _zahl(double? wert) =>
      TextEditingController(text: wert == null || wert == 0 ? '' : zahlGenau(wert));

  @override
  void dispose() {
    for (final c in [
      _von, _bis, _erhalten, _vorauszahlung, _wohnflaeche, _wohnflaecheHaus, _personen,
      _personenHaus, _einheiten, _vergleichswert,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  NebenkosteneckdatenCompanion _eckdaten() => NebenkosteneckdatenCompanion(
        wohnform: Value(_wohnform.bezeichnung),
        von: Value(datumAusFeld(ref, _von.text)),
        bis: Value(datumAusFeld(ref, _bis.text)),
        erhaltenAm: Value(_erhalten.datum(ref)),
        vorauszahlungMonat: Value(Betragsfeld.wert(_vorauszahlung) ?? 0),
        wohnflaeche: Value(zahlAusText(_wohnflaeche.text) ?? 0),
        wohnflaecheHaus: Value(zahlAusText(_wohnflaecheHaus.text) ?? 0),
        personen: Value(int.parse(_personen.text.trim())),
        personenHaus: Value(int.parse(_personenHaus.text.trim())),
        einheiten: Value(int.parse(_einheiten.text.trim())),
        vergleichswert: Value(zahlAusText(_vergleichswert.text) ?? 0),
      );

  /// Ob [neu] nach einer neuen Abrechnung aussieht, siehe
  /// [neueAbrechnungFraglich].
  bool _fraglich(
    NebenkosteneckdatenCompanion neu, {
    required bool festgehalten,
    required bool hatBetraege,
  }) =>
      neueAbrechnungFraglich(
        alt: (von: widget.bisher?.von, bis: widget.bisher?.bis, zugang: widget.bisher?.erhaltenAm),
        neu: (von: neu.von.value, bis: neu.bis.value, zugang: neu.erhaltenAm.value),
        festgehalten: festgehalten,
        hatBetraege: hatBetraege,
      );

  /// Wartet auf den Stand der bisherigen Abrechnung; endet mit dem Fehler
  /// einer Quelle, die sich nicht lesen lässt. Eine zuvor gescheiterte Quelle
  /// liest es neu: Ihr alter Fehler sagt nichts darüber, ob es jetzt geht.
  Future<Paragraf35aStand> _standLesen() async {
    // Am Container: Hinter einem anderen Fenster hörte der Dialog nicht zu.
    final container = ProviderScope.containerOf(context, listen: false);
    final abos = <ProviderSubscription<Object?>>[];

    Future<T> warte<T>(
      ProviderListenable<AsyncValue<T>> quelle,
      bool Function(AsyncValue<T> wert) bereit,
    ) {
      final ergebnis = Completer<T>();
      abos.add(container.listen<AsyncValue<T>>(quelle, (_, wert) {
        if (ergebnis.isCompleted || !bereit(wert)) return;
        if (wert.hasError) {
          ergebnis.completeError(wert.error!, wert.stackTrace);
        } else {
          ergebnis.complete(wert.requireValue);
        }
      }, fireImmediately: true));
      return ergebnis.future;
    }

    final gescheitert = <StreamProvider<Object?>, Object>{
      for (final strom in <StreamProvider<Object?>>[
        einstellungenProvider,
        parameterzeilenProvider,
        ...nebenkostenstroeme,
      ])
        strom: ?container.read(strom).error,
    };
    gescheitert.keys.forEach(container.invalidate);
    try {
      // Beim Neuladen behält ein Strom seinen alten Fehler. Erst mit einem Wert
      // oder einem neuen Fehler sagt der Stand dahinter etwas.
      await Future.wait([
        for (final MapEntry(key: strom, value: alt) in gescheitert.entries)
          warte(strom, (wert) => !wert.isLoading || wert.hasError && !identical(wert.error, alt)),
      ]);
      return await warte(paragraf35aStandProvider, (wert) => wert.hasError || !wert.isLoading);
    } finally {
      for (final abo in abos) {
        abo.close();
      }
    }
  }

  Future<void> _speichern() async {
    if (_fehler != null) setState(() => _fehler = null);
    if (!_formular.currentState!.validate()) return;
    final ({String? meldung})? geschrieben;
    try {
      geschrieben = await _pruefenUndSchreiben();
    } catch (fehler) {
      if (mounted) setState(() => _fehler = nichtGespeichert(fehler));
      return;
    }
    if (geschrieben == null || !mounted) return;
    final melder = ScaffoldMessenger.of(context);
    schliesseDialog(context);
    if (geschrieben.meldung case final meldung?) _melde(melder, meldung);
  }

  /// Schreibt die Eckdaten und gibt zurück, was danach zu melden ist; `null`,
  /// wenn nichts geschrieben wurde und der Dialog offen bleibt.
  Future<({String? meldung})?> _pruefenUndSchreiben() async {
    final neu = _eckdaten();
    final repo = ref.read(nebenkostenRepositoryProvider);
    // Ohne geänderten Tag ist es dieselbe Abrechnung, gleich was sie enthält.
    if (!_fraglich(neu, festgehalten: true, hatBetraege: true)) {
      await repo.speichereEckdaten(neu);
      return (meldung: null);
    }

    final Paragraf35aStand stand;
    try {
      stand = await _standLesen();
    } catch (_) {
      if (!mounted) return null;
      setState(
        () => _fehler = 'Die bisherige Abrechnung ließ sich nicht lesen. Gespeichert wurde '
            'nichts. Bitte noch einmal speichern.',
      );
      return null;
    }
    if (!mounted) return null;
    final bisher = ref.read(nebenkostenProvider).requireValue;
    String? meldung;
    if (_fraglich(
      neu,
      festgehalten: stand.festgehalten,
      hatBetraege: stand.betraege.isNotEmpty,
    )) {
      final wahl = await neueAbrechnungFragen(
        context,
        stand: stand,
        bisher: bisher.ergebnis.eckdaten,
        stichtagjahr: ref.read(stichtagProvider).year,
      );
      if (wahl == null || !mounted) return null;
      if (wahl.neu) {
        final steuerjahr = wahl.steuerjahr;
        final belege = await repo.beginneAbrechnung(
          neu,
          vorherFesthalten: steuerjahr == null
              ? null
              : (steuerjahr: steuerjahr, betraege: stand.betraege),
          // Alle Positionen, auch die mit Anteil 0: Nur die genannten verlieren
          // ihre Kosten.
          anteileAlsVorjahr: wahl.kostenSchonNeu
              ? null
              : {
                  for (final (i, p) in bisher.positionen.indexed)
                    p.id: bisher.ergebnis.positionen[i].meinAnteil,
                },
          am: ref.read(stichtagProvider),
        );
        meldung = wahl.kostenSchonNeu
            ? 'Neue Abrechnung begonnen.'
            : [
                if (belege > 0) _angelegt(belege, steuerjahr!),
                'Trag jetzt die Kosten der neuen Abrechnung ein.',
              ].join(' ');
      }
    }
    if (meldung == null) await repo.speichereEckdaten(neu);
    return (meldung: meldung);
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    Widget zahl(TextEditingController c, String bezeichnung, {String? einheit}) => TextFormField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: bezeichnung, suffixText: einheit),
          validator: (t) => _zahlPruefen(t, pflicht: false),
        );
    Widget anzahl(TextEditingController c, String bezeichnung) => TextFormField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: bezeichnung),
          validator: _anzahlPruefen,
        );

    return Dialograhmen(
      titel: 'Eckdaten ändern',
      formular: _formular,
      // Breit genug, dass neben dem Umschalter der Vorauszahlung auch ein langer Betrag Platz hat.
      breite: 608,
      onSpeichern: _speichern,
      kinder: [
        Formularzeile(felder: [
          DropdownButtonFormField<Wohnform>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _wohnform,
            decoration: const InputDecoration(labelText: 'Wohnsituation'),
            items: [
              for (final w in Wohnform.values)
                DropdownMenuItem(value: w, child: Text(w.bezeichnung)),
            ],
            onChanged: (w) => _wohnform = w ?? _wohnform,
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(controller: _von, bezeichnung: 'Zeitraum von', kalenderStart: stichtag),
          DatumFeld(
            controller: _bis,
            bezeichnung: 'Zeitraum bis',
            kalenderStart: stichtag,
            pruefen: (bis) {
              final von = datumAusFeld(ref, _von.text);
              return von != null && bis.isBefore(von) ? 'Liegt vor dem Beginn' : null;
            },
          ),
        ]),
        Formularzeile(felder: [
          DatumFeld(
            controller: _erhalten,
            bezeichnung: 'Abrechnung erhalten am',
            kalenderStart: stichtag,
          ),
          Betragsfeld(
            controller: _vorauszahlung,
            bezeichnung: 'Vorauszahlung pro Monat',
            leerErlaubt: true,
            begrenzt: true,
          ),
        ]),
        Formularzeile(felder: [
          zahl(_wohnflaeche, 'Meine Wohnfläche', einheit: 'm²'),
          zahl(_wohnflaecheHaus, 'Gesamtwohnfläche Haus', einheit: 'm²'),
        ]),
        Formularzeile(felder: [
          anzahl(_personen, 'Personen im Haushalt'),
          anzahl(_personenHaus, 'Personen im Haus'),
        ]),
        Formularzeile(felder: [
          anzahl(_einheiten, 'Wohneinheiten im Haus'),
          zahl(_vergleichswert, 'Vergleichswert pro m²', einheit: '€'),
        ]),
        if (_fehler case final fehler?) _Fehlerband(fehler),
      ],
    );
  }
}

/// Dialog zum Anlegen und Bearbeiten einer Kostenposition
/// (Figma: „Dialog · Kostenposition bearbeiten“).
class KostenpositionDialog extends ConsumerStatefulWidget {
  const KostenpositionDialog({super.key, this.bisher});

  /// Die zu bearbeitende Position; `null` legt eine neue an.
  final NebenkostenpositionZeile? bisher;

  @override
  ConsumerState<KostenpositionDialog> createState() => _KostenpositionDialogState();
}

class _KostenpositionDialogState extends ConsumerState<KostenpositionDialog> {
  final _formular = GlobalKey<FormState>();
  late final _kostenart = TextEditingController(text: widget.bisher?.kostenart);
  late final _betrkv = TextEditingController(text: widget.bisher?.betrkv);
  late final _kosten = TextEditingController(
    text: widget.bisher == null ? '' : zahlText(widget.bisher!.kostenHaus),
  );
  late final _vorjahr = TextEditingController(
    text: widget.bisher?.vorjahrAnteil == null ? '' : zahlText(widget.bisher!.vorjahrAnteil!),
  );
  late final _anteil35a = TextEditingController(
    text: zahlGenau((widget.bisher?.anteil35a ?? 1) * 100),
  );
  late bool _umlagefaehig = widget.bisher?.umlagefaehig ?? true;
  late Umlageschluessel _schluessel =
      Umlageschluessel.von(widget.bisher?.schluessel ?? '') ?? Umlageschluessel.wohnflaeche;
  late Paragraf35a _art35a = Paragraf35a.von(widget.bisher?.art35a ?? '');
  bool _speichert = false;
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  @override
  void dispose() {
    for (final c in [_kostenart, _betrkv, _kosten, _vorjahr, _anteil35a]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Der Dialog bleibt mit allen Eingaben offen, nennt den Fehler und gibt die
  /// Knöpfe frei.
  void _gescheitert(String fehler) {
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
      await ref.read(nebenkostenRepositoryProvider).speicherePosition(
            NebenkostenpositionenCompanion(
              kostenart: Value(_kostenart.text.trim()),
              betrkv: Value(_betrkv.text.trim()),
              umlagefaehig: Value(_umlagefaehig),
              schluessel: Value(_schluessel.bezeichnung),
              kostenHaus: Value(zahlAusText(_kosten.text)!),
              vorjahrAnteil: Value(zahlAusText(_vorjahr.text)),
              art35a: Value(_art35a.bezeichnung),
              anteil35a: Value(
                _art35a == Paragraf35a.keine ? 0 : (zahlAusText(_anteil35a.text) ?? 100) / 100,
              ),
            ),
            id: widget.bisher?.id,
          );
    } catch (fehler) {
      _gescheitert(nichtGespeichert(fehler));
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loeschen() async {
    final p = widget.bisher!;
    final bestaetigt = await loeschenBestaetigen(
      context,
      'Kostenposition löschen?',
      '„${p.kostenart}“ über ${euro(p.kostenHaus)} wird gelöscht.',
    );
    if (!bestaetigt || !mounted) return;
    setState(() {
      _speichert = true;
      _fehler = null;
    });
    try {
      await ref.read(nebenkostenRepositoryProvider).loeschePosition(p.id);
    } catch (fehler) {
      _gescheitert('Das ließ sich nicht löschen. (${fehlerKurz(fehler)})');
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialograhmen(
      titel: widget.bisher == null ? 'Neue Kostenposition' : 'Kostenposition bearbeiten',
      formular: _formular,
      onSpeichern: _speichert ? null : _speichern,
      onLoeschen: widget.bisher == null || _speichert ? null : _loeschen,
      kinder: [
        Formularzeile(felder: [
          TextFormField(
            controller: _kostenart,
            autofocus: widget.bisher == null,
            decoration: const InputDecoration(labelText: 'Kostenart'),
            validator: (t) => (t ?? '').trim().isEmpty ? 'Pflichtfeld' : null,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _betrkv,
            decoration: const InputDecoration(labelText: 'BetrKV', hintText: '§ 2 Nr. …'),
          ),
          DropdownButtonFormField<bool>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _umlagefaehig,
            decoration: const InputDecoration(labelText: 'Umlagefähig'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Ja')),
              DropdownMenuItem(value: false, child: Text('Nein')),
            ],
            onChanged: (u) => _umlagefaehig = u ?? _umlagefaehig,
          ),
        ]),
        Formularzeile(felder: [
          DropdownButtonFormField<Umlageschluessel>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _schluessel,
            decoration: const InputDecoration(labelText: 'Umlageschlüssel'),
            items: [
              for (final s in Umlageschluessel.values)
                DropdownMenuItem(
                  value: s,
                  child: Text(s.bezeichnung, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (s) => _schluessel = s ?? _schluessel,
          ),
          TextFormField(
            controller: _kosten,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Kosten Haus',
              suffixText: '€',
              // „Der Wert darf nicht negativ sein“ braucht im schmalen Feld zwei Zeilen.
              errorMaxLines: 2,
            ),
            validator: _zahlPruefen,
          ),
        ]),
        Formularzeile(felder: [
          TextFormField(
            controller: _vorjahr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Mein Anteil im Vorjahr',
              suffixText: '€',
              errorMaxLines: 2,
            ),
            validator: (t) => _zahlPruefen(t, pflicht: false),
          ),
          DropdownButtonFormField<Paragraf35a>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: _art35a,
            decoration: const InputDecoration(labelText: '§ 35a'),
            items: [
              for (final a in Paragraf35a.values)
                DropdownMenuItem(value: a, child: Text(a.bezeichnung)),
            ],
            onChanged: (a) => setState(() => _art35a = a ?? _art35a),
          ),
        ]),
        // Der Anteil zählt nur, wenn die Position unter § 35a fällt.
        if (_art35a != Paragraf35a.keine)
          Formularzeile(felder: [
            TextFormField(
              controller: _anteil35a,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '§ 35a-Anteil',
                suffixText: '%',
                errorMaxLines: 2,
              ),
              validator: (t) => _zahlPruefen(t, max: 100),
            ),
            const SizedBox.shrink(),
          ]),
        if (_fehler case final fehler?) _Fehlerband(fehler, key: _fehlerstelle),
      ],
    );
  }
}
