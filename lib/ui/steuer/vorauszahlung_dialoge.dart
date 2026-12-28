import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/feiertage.dart' show naechsterWerktag;
import '../../core/format.dart';
import '../../data/posten_repository.dart';
import '../../data/vorauszahlungen_repository.dart';
import '../../domain/konten/kontostand.dart' show istGueltigerBetrag, unterschiedAufCent;
import '../../domain/steuer/abgabe.dart' show ueberschritten;
import '../../domain/steuer/erklaerung.dart' show Steuerform, summeAufCent;
import '../../domain/steuer/steuerbelege.dart' show Belegperson;
import '../../domain/steuer/vorauszahlungen.dart';
import '../../domain/termine/zahltermine.dart';
import '../design/tokens.dart';
import '../jahresplan/posten_bezahlt_dialog.dart' show bezahltAmPruefen, postenfehlerInsBild;
import '../posten/posten_anbieter.dart';
import '../widgets/betragsfeld.dart';
import '../widgets/datum_feld.dart';
import '../widgets/dialograhmen.dart';
import '../widgets/formularpruefung.dart';
import '../widgets/formularzeile.dart';
import '../widgets/rueckfrage.dart';
import 'steuer_anbieter.dart' show jahresangabenProvider;
import 'vorauszahlungen_anbieter.dart';

// ---- Reine Helfer ----

/// Das Steuerjahr, dessen Vorauszahlungen ein Bescheid für [bescheidjahr]
/// gewöhnlich festsetzt: das nächste, in dem am [stichtag] noch ein üblicher
/// Termin aussteht.
int vorauszahlungsjahrNachBescheid({required int bescheidjahr, required DateTime stichtag}) {
  if (bescheidjahr >= stichtag.year) return bescheidjahr + 1;
  final letzter = naechsterWerktag(regeltermine(stichtag.year).last);
  return ueberschritten(letzter, stichtag) ? stichtag.year + 1 : stichtag.year;
}

String _dieVom(Vorauszahlung rate) => _dieVomTag(rate.faelligAm);

String _dieVomTag(DateTime faelligAm) => 'Die Vorauszahlung vom ${datumText(faelligAm)}';

/// Die Zeile zur Rate über den Feldern. Ein beschädigter Betrag fehlt darin.
String _ratenzeile(Vorauszahlung r, {String? name}) =>
    'Vorauszahlung ${r.steuerjahr} vom ${datumText(r.faelligAm)}'
    '${name == null ? '' : ' für $name'}'
    '${gueltigeBetraege(r.betraege) ? ' – ${euro(r.summe)}' : ''}';

/// „ (275,00 €)“ für die Summe der [raten]; leer, wenn ein Betrag beschädigt ist.
String _summenklammer(Iterable<Vorauszahlung> raten) =>
    raten.every((r) => gueltigeBetraege(r.betraege))
        ? ' (${euro(summeAufCent([for (final r in raten) r.summe]))})'
        : '';

/// Die Rückfrage, wenn es zu den gewählten Terminen schon [raten] gibt.
String _doppeltfrage(List<Vorauszahlung> raten, {required bool bearbeiten}) {
  final betrag = _summenklammer(raten);
  final tage = {for (final r in raten) nurDatum(r.faelligAm)};
  if (tage.length > 1) {
    return 'Für ${tage.length} der gewählten Termine gibt es schon Raten$betrag. '
        'Trotzdem eintragen?';
  }
  final welche = switch ((raten.length, bearbeiten)) {
    (1, false) => 'eine Rate',
    (1, true) => 'eine andere Rate',
    (final n, false) => '$n Raten',
    (final n, true) => '$n andere Raten',
  };
  return 'Für den ${datumText(tage.single)} gibt es schon $welche$betrag. '
      'Trotzdem ${bearbeiten ? 'speichern' : 'eintragen'}?';
}

/// Was nach dem Eintragen von [tage] gemeldet wird; [bezahlt] davon sind schon
/// gezahlt.
String _eingetragen(int steuerjahr, List<DateTime> tage, {required int bezahlt}) {
  if (tage.length == 1) {
    return '${_dieVomTag(tage.single)} ist ${bezahlt == 0 ? '' : 'als bezahlt '}eingetragen.';
  }
  final anfang = '${tage.length} Vorauszahlungen für $steuerjahr sind';
  if (bezahlt == tage.length) return '$anfang als bezahlt eingetragen.';
  return '$anfang eingetragen${bezahlt == 0 ? '' : ', $bezahlt davon als bezahlt'}.';
}

/// Die Ausgabe, die für neue Raten vorgewählt ist: die eine, der alle Raten des
/// Vorjahres zugeordnet sind, sonst die einzige, die nach einer
/// Steuervorauszahlung klingt.
int? _ausgabevorschlag(Ratengrundlage g) {
  final vorher = {for (final r in g.ratenVorjahr) r.ausgabeId};
  if (vorher.length == 1 && g.ausgaben.any((a) => a.id == vorher.single)) return vorher.single;
  final passende = [
    for (final a in g.ausgaben)
      if (a.bezeichnung.toLowerCase().contains('vorauszahlung') &&
          '${a.kategorie} ${a.bezeichnung}'.toLowerCase().contains('steuer'))
        a.id,
  ];
  return passende.length == 1 ? passende.single : null;
}

/// Wem eine neue Rate vorbelegt gehört; `null`, wenn der Nutzer wählen muss.
Belegperson? _vorgabeperson(Steuerform form) => switch (form) {
      Steuerform.zusammen => Belegperson.gemeinsam,
      Steuerform.einzeln || Steuerform.unverheiratet => null,
      Steuerform.allein => Belegperson.person1,
    };

// ---- Laden ----

/// Lädt, solange eine der Quellen neu lädt: [ratengrundlageProvider] behält dabei
/// seinen alten Stand, und nach dem darf niemand schreiben.
final _grundlageProvider = Provider.family<AsyncValue<Ratengrundlage>, int>(
  (ref, jahr) =>
      nochNichtFrisch<Ratengrundlage>([
        ref.watch(vorauszahlungenProvider),
        ref.watch(postenzeilenProvider(Postenart.ausgabe)),
        ref.watch(personenProvider),
        ref.watch(jahresangabenProvider(jahr)),
      ]) ??
      ref.watch(ratengrundlageProvider(jahr)),
);

/// Eine gespeicherte Rate, der Name ihrer Person, wo er genannt wird, und ob es
/// ihre Ausgabe noch gibt.
typedef _Rateneintrag = ({Vorauszahlung rate, String? name, bool mitAusgabe});

/// Die Rate mit dieser Nummer; `null`, wenn es sie nicht gibt. Lassen sich nur
/// Namen oder Ausgaben nicht lesen, fehlen allein diese. Bei einem beschädigten Betrag
/// fehlt neben ihm auch der Name; die Karte des Jahres meldet so eine Rate.
final _eintragProvider = Provider.family<AsyncValue<_Rateneintrag?>, int>((ref, id) {
  final zeilen = ref.watch(vorauszahlungenProvider);
  final lagen = ref.watch(vorauszahlungslagenProvider);
  final ausgaben = ref.watch(postenzeilenProvider(Postenart.ausgabe));
  final offen = nochNichtFrisch<_Rateneintrag?>([
    zeilen,
    if (!lagen.hasError) lagen,
    if (!ausgaben.hasError) ausgaben,
  ]);
  if (offen != null) return offen;
  final zeile = zeilen.requireValue.where((z) => z.id == id).firstOrNull;
  final rate = zeile == null ? null : vorauszahlungAus(zeile);
  if (rate == null) return const AsyncData(null);
  return AsyncData((
    rate: rate,
    name: lagen.value?.where((l) => l.rate.id == id).firstOrNull?.name,
    mitAusgabe: rate.ausgabeId != null &&
        (ausgaben.value?.any((a) => a.id == rate.ausgabeId) ?? false),
  ));
});

/// Ob die Anbieter zeigen, was gerade in der Datenbank steht. Was sich nicht lesen
/// lässt, meldet der Anbieter selbst.
Future<bool> _wieDatenbank(ProviderContainer container) async {
  final db = container.read(datenbankProvider);
  bool gleich<T>(AsyncValue<T> stand, bool Function(T wert) stimmt) =>
      stand.hasError || stand.hasValue && stimmt(stand.requireValue);

  try {
    final raten = await db.select(db.steuervorauszahlungen).get();
    final personen = await db.select(db.personen).get();
    final einstellungen = await db.select(db.einstellungen).get();
    final ausgaben = await db.select(db.ausgaben).get();
    return gleich(
          container.read(vorauszahlungenProvider),
          (w) => setEquals(w.toSet(), raten.toSet()),
        ) &&
        gleich(
          container.read(personenProvider),
          (w) => setEquals(w.toSet(), personen.toSet()),
        ) &&
        gleich(
          container.read(einstellungenProvider),
          (w) => mapEquals(w, {for (final e in einstellungen) e.schluessel: e.wert}),
        ) &&
        gleich(
          container.read(postenzeilenProvider(Postenart.ausgabe)),
          (w) => setEquals(
            {
              for (final a in w)
                (a.id, a.bezeichnung, a.kategorie, a.betrag, a.intervall, a.beginn, a.ende),
            },
            {
              for (final a in ausgaben)
                (a.id, a.bezeichnung, a.kategorie, a.betrag, a.intervall, a.beginn, a.ende),
            },
          ),
        );
  } catch (_) {
    return true;
  }
}

/// Wartet, bis die Anbieter den Stand der Datenbank von jetzt haben: Hat eine Zeit
/// lang niemand zugehört, nennen sie zuerst einen früheren und holen die Änderungen
/// seitdem nacheinander nach. Begrenzt, falls eine Quelle hängt.
Future<void> _abgleichen(ProviderContainer container) async {
  // Wer nicht beobachtet wird, holt nichts nach.
  final quellen = [
    for (final quelle in <ProviderListenable<Object?>>[
      vorauszahlungenProvider,
      personenProvider,
      einstellungenProvider,
      postenzeilenProvider(Postenart.ausgabe),
    ])
      container.listen<Object?>(quelle, (_, _) {}),
  ];
  try {
    var runde = 0;
    do {
      await Future<void>.delayed(Duration.zero);
    } while (!await _wieDatenbank(container) && ++runde < 100);
    await Future<void>.delayed(Duration.zero);
  } finally {
    for (final quelle in quellen) {
      quelle.close();
    }
  }
}

/// Der frische Stand von [anbieter], mit Wert oder Fehler. Hört dabei zu: Ein
/// Anbieter, den gerade niemand beobachtet, lädt sonst nicht zu Ende.
Future<AsyncValue<T>> _geladen<T>(
  ProviderContainer container,
  ProviderListenable<AsyncValue<T>> anbieter,
) async {
  final fertig = Completer<AsyncValue<T>>();
  var abgeglichen = false;
  final abo = container.listen<AsyncValue<T>>(anbieter, (_, neu) {
    if (abgeglichen && !fertig.isCompleted && !neu.isLoading) fertig.complete(neu);
  });
  try {
    await _abgleichen(container);
    abgeglichen = true;
    final stand = abo.read();
    return stand.isLoading ? await fertig.future : stand;
  } finally {
    abo.close();
  }
}

// ---- Fehler und Meldungen ----

/// Die Angaben zu einem Jahr lassen sich gerade nicht lesen; der Grund ist
/// [ursache].
class _NichtLesbar implements Exception {
  const _NichtLesbar(this.jahr, this.ursache);

  final int jahr;
  final Object ursache;

  @override
  String toString() =>
      'Die Angaben zu $jahr lassen sich gerade nicht lesen. (${fehlerKurz(ursache)})';
}

/// Die Vorauszahlungen lassen sich nicht lesen, und das Jahr der Rate ist deshalb
/// nicht bekannt.
class _RatenNichtLesbar implements Exception {
  const _RatenNichtLesbar(this.ursache);

  final Object ursache;

  @override
  String toString() =>
      'Die Vorauszahlungen ließen sich nicht lesen. (${fehlerKurz(ursache)})';
}

const _nichtAlleGespeichert = 'Die Vorauszahlungen ließen sich nicht speichern.';
const _nichtGespeichert = 'Die Vorauszahlung ließ sich nicht speichern.';
const _nichtGeloescht = 'Die Vorauszahlung ließ sich nicht löschen.';
const _nichtAbgehakt = 'Der Haken ließ sich nicht speichern.';
const _nichtZurueckgenommen = 'Der Haken ließ sich nicht zurücknehmen.';
const _nichtZugeordnet = 'Die Zuordnung ließ sich nicht speichern.';

/// Der Text zu einem Fehler: Was für sich steht, bleibt; alles andere bekommt
/// [anfang] davor.
String _fehlertext(Object fehler, String anfang) => switch (fehler) {
      VorauszahlungFehlt() || AusgabeFehlt() || _NichtLesbar() || _RatenNichtLesbar() =>
        '$fehler',
      _ => '$anfang (${fehlerKurz(fehler)})',
    };

void _melden(ScaffoldMessengerState melder, String text, {SnackBarAction? aktion}) {
  melder
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      // Auch mit „Rückgängig“ verschwindet sie von selbst.
      persist: false,
      content: Text(text),
      action: aktion,
    ));
}

/// Der frische Eintrag zur Rate [id]. Wirft [VorauszahlungFehlt] und
/// [_RatenNichtLesbar].
Future<_Rateneintrag> _eintrag(ProviderContainer container, int id) async {
  final stand = await _geladen(container, _eintragProvider(id));
  if (stand.hasError) throw _RatenNichtLesbar(stand.error!);
  return stand.requireValue ?? (throw const VorauszahlungFehlt());
}

// ---- Öffnen ----

class _Sperre {
  bool belegt = false;
}

/// Ob gerade etwas zu den Vorauszahlungen aufgeht oder offen ist.
final _sperreProvider = Provider<_Sperre>((ref) => _Sperre());

/// Führt [vorgang] aus, außer es läuft schon einer: Bis alles gelesen ist, steht
/// womöglich noch kein Dialog da, und ein Doppelklick öffnete zwei übereinander.
/// Ein Fehler steht danach als Meldung da, mit [anfang].
Future<void> _einzeln(
  BuildContext context,
  String anfang,
  Future<void> Function(ProviderContainer container, ScaffoldMessengerState melder) vorgang,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final melder = ScaffoldMessenger.of(context);
  final sperre = container.read(_sperreProvider);
  if (sperre.belegt) return;
  sperre.belegt = true;
  try {
    await vorgang(container, melder);
  } catch (fehler) {
    _melden(melder, _fehlertext(fehler, anfang));
  } finally {
    sperre.belegt = false;
  }
}

/// Womit ein Dialog schließt, wenn etwas geschehen ist: was danach gemeldet wird,
/// und ob sich das mit „Rückgängig“ zurücknehmen lässt.
class _Ende {
  const _Ende(this.meldung, {this.zuruecknehmbar = false});

  final String? meldung;
  final bool zuruecknehmbar;
}

/// Zeigt [dialog] und meldet, womit er schließt.
Future<void> _zeige(BuildContext context, String anfang, Widget dialog) =>
    _einzeln(context, anfang, (_, melder) async {
      final ende = await showDialog<_Ende>(context: context, builder: (_) => dialog);
      if (ende?.meldung case final meldung?) _melden(melder, meldung);
    });

/// Öffnet „Vorauszahlungen JJJJ“ mit den vier üblichen Terminen. Mit [nachBescheid]
/// sind nur die Termine nach diesem Tag angehakt.
///
/// Der Aufrufer braucht nach dem Öffnen nicht mehr da zu sein: Auch aus einer
/// Meldung heraus, deren Dialog längst zu ist, wirkt alles bis zum Schluss.
Future<void> zeigeVorauszahlungen(
  BuildContext context, {
  required int steuerjahr,
  DateTime? nachBescheid,
}) =>
    _zeige(
      context,
      _nichtAlleGespeichert,
      _PlanDialog(steuerjahr: steuerjahr, nachBescheid: nachBescheid),
    );

/// Öffnet „Einzelne Vorauszahlung JJJJ“, mit [bisher] „Vorauszahlung bearbeiten“.
/// Das Steuerjahr einer vorhandenen Rate bleibt.
Future<void> zeigeEinzelneRate(
  BuildContext context, {
  required int steuerjahr,
  Vorauszahlung? bisher,
}) =>
    _zeige(
      context,
      _nichtGespeichert,
      _RatenDialog(steuerjahr: bisher?.steuerjahr ?? steuerjahr, id: bisher?.id),
    );

/// Öffnet „Ausgabe zuordnen“ zu [rate].
Future<void> zeigeAusgabeZuordnen(BuildContext context, Vorauszahlung rate) => _zeige(
      context,
      _nichtZugeordnet,
      _ZuordnenDialog(steuerjahr: rate.steuerjahr, id: rate.id),
    );

/// Öffnet „Vorauszahlung bezahlt“ zur Rate [id], sobald sie gelesen ist; bei einer
/// bezahlten lässt sich der Tag ändern oder zurücknehmen. Fehlt die Rate, steht
/// eine Meldung da.
Future<void> zeigeRateBezahlt(BuildContext context, int id) =>
    _einzeln(context, _nichtAbgehakt, (container, melder) async {
      final repo = container.read(vorauszahlungenRepositoryProvider);
      final eintrag = await _eintrag(container, id);
      if (!context.mounted) return;
      final ende = await showDialog<_Ende>(
        context: context,
        builder: (_) => _BezahltDialog(rate: eintrag.rate, name: eintrag.name),
      );
      final meldung = ende?.meldung;
      if (meldung == null) return;
      _melden(
        melder,
        meldung,
        aktion: ende!.zuruecknehmbar
            ? SnackBarAction(
                label: 'Rückgängig',
                onPressed: () async {
                  try {
                    _melden(melder, await _oeffneWieder(repo, eintrag.rate));
                  } catch (fehler) {
                    _melden(melder, _fehlertext(fehler, _nichtZurueckgenommen));
                  }
                },
              )
            : null,
      );
    });

/// Nimmt den Tag der Zahlung der Rate [id] zurück und meldet es.
Future<void> rateWiederOffen(BuildContext context, int id) =>
    _einzeln(context, _nichtZurueckgenommen, (container, melder) async {
      final eintrag = await _eintrag(container, id);
      final repo = container.read(vorauszahlungenRepositoryProvider);
      _melden(melder, await _oeffneWieder(repo, eintrag.rate));
    });

/// Macht [rate] wieder offen und gibt die Meldung dazu zurück.
Future<String> _oeffneWieder(VorauszahlungenRepository repo, Vorauszahlung rate) async {
  await repo.bezahltZuruecknehmen(rate.id);
  return '${_dieVom(rate)} ist wieder offen.';
}

/// Löscht [rate] nach einer Rückfrage und meldet es. Ein Fehler steht als Meldung
/// da.
Future<void> loescheRate(BuildContext context, Vorauszahlung rate) =>
    _einzeln(context, _nichtGeloescht, (container, melder) async {
      final meldung = await _loesche(context, container, rate.id);
      if (meldung != null) _melden(melder, meldung);
    });

/// Fragt nach, löscht die Rate [id] und gibt die Meldung dazu zurück; `null` heißt
/// abgebrochen. Was scheitert, wirft.
Future<String?> _loesche(BuildContext context, ProviderContainer container, int id) async {
  final (:rate, name: _, :mitAusgabe) = await _eintrag(container, id);
  if (!context.mounted) return null;
  final ja = await loeschenBestaetigen(
    context,
    'Vorauszahlung löschen?',
    [
      '${_dieVom(rate)}${_summenklammer([rate])} wird gelöscht und zählt nicht mehr in der '
          'Schätzung.',
      if (mitAusgabe) 'Die Ausgabe bleibt.',
      if (rate.bezahltAm != null) 'Sie ist als bezahlt eingetragen.',
    ].join(' '),
    gefuellt: true,
  );
  if (!ja) return null;
  await container.read(vorauszahlungenRepositoryProvider).loeschen(id);
  return '${_dieVom(rate)} ist gelöscht.';
}

// ---- Bausteine der Dialoge ----

const _pfeil = Icon(Icons.keyboard_arrow_down, size: 20);

/// Abstand des gezeichneten Kästchens vom Rand seiner Tippfläche. Um ihn rückt die
/// Zeile nach links, damit das Kästchen an der Kante der Felder steht.
const _kaestchenrand = 11.0;

/// Einzug unter einem Kästchen: so weit, wie sein Text vom Rand beginnt.
const _einzug = 36.0;

/// Ein Text; [klein] in 12 und der Nebenfarbe.
class _Text extends StatelessWidget {
  const _Text(this.text, {this.klein = false, this.betont = false});

  final String text;
  final bool klein;
  final bool betont;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    return Text(
      text,
      style: klein
          ? stil.bodySmall?.copyWith(color: AppFarben.textSekundaer)
          : (betont ? stil.labelLarge : stil.bodyMedium)?.copyWith(color: AppFarben.textPrimaer),
    );
  }
}

/// Kästchen mit Text, rechts klein ein [zusatz], darunter ein kleiner [hinweis].
class _Kaestchen extends StatelessWidget {
  const _Kaestchen({
    super.key,
    required this.wert,
    required this.text,
    required this.onChanged,
    this.zusatz,
    this.hinweis,
  });

  final bool wert;
  final String text;
  final ValueChanged<bool> onChanged;
  final String? zusatz;
  final String? hinweis;

  @override
  Widget build(BuildContext context) {
    final zusatz = this.zusatz;
    final hinweis = this.hinweis;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Transform.translate(
          offset: const Offset(-_kaestchenrand, 0),
          child: CheckboxListTile(
            value: wert,
            onChanged: (w) => onChanged(w ?? false),
            title: _Text(text),
            // Zurückgeschoben, damit der Zusatz an der rechten Kante der Felder endet.
            secondary: zusatz == null
                ? null
                : Transform.translate(
                    offset: const Offset(_kaestchenrand, 0),
                    child: _Text(zusatz, klein: true),
                  ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: _kaestchenrand,
            minLeadingWidth: 0,
            minTileHeight: 32,
            minVerticalPadding: 0,
            visualDensity: VisualDensity.compact,
            dense: true,
          ),
        ),
        if (hinweis != null)
          Padding(
            padding: const EdgeInsets.only(left: _einzug),
            child: _Text(hinweis, klein: true),
          ),
      ],
    );
  }
}

/// Eine Prüfung, die zu keinem einzelnen Feld gehört. Ihr Fehler steht dort, wo
/// dieser Baustein steht; ohne Fehler nimmt er keinen Platz ein. Er verschwindet,
/// sobald er nicht mehr stimmt: Daneben stünde sonst schon das Gegenteil.
class _Pruefzeile extends StatelessWidget {
  const _Pruefzeile(this.pruefen, {super.key});

  final String? Function() pruefen;

  @override
  Widget build(BuildContext context) => FormField<void>(
        validator: (_) => pruefen(),
        builder: (feld) => switch (feld.hasError ? pruefen() : null) {
          final fehler? => Padding(
              padding: const EdgeInsets.only(top: Mass.abstand4),
              child: Text(
                fehler,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          null => const SizedBox.shrink(),
        },
      );
}

/// Die drei Betragsfelder einer oder aller Raten.
class _Betraege {
  _Betraege();

  final einkommensteuer = TextEditingController();
  final soli = TextEditingController();
  final kirchensteuer = TextEditingController();

  List<TextEditingController> get felder => [einkommensteuer, soli, kirchensteuer];

  void uebernimm(_Betraege andere) {
    for (final (i, feld) in felder.indexed) {
      feld.text = andere.felder[i].text;
    }
  }

  /// Zeigt gespeicherte Beträge. 0 bleibt leer; ein beschädigter steht so da, dass
  /// ihn die Prüfung am Feld zurückweist, statt still zu verschwinden.
  void zeige(Steuerbetraege b) {
    einkommensteuer.text = _feldtext(b.einkommensteuer);
    soli.text = _feldtext(b.soli);
    kirchensteuer.text = _feldtext(b.kirchensteuer);
  }

  static String _feldtext(double betrag) => betrag == 0 ? '' : zahlText(betrag);

  /// Was dasteht; leer zählt als 0, ebenso, was sich nicht verwenden lässt.
  Steuerbetraege get werte => (
        einkommensteuer: _wert(einkommensteuer),
        soli: _wert(soli),
        kirchensteuer: _wert(kirchensteuer),
      );

  static double _wert(TextEditingController feld) {
    if (zahlZuGross(feld.text)) return 0;
    final wert = zahlAusText(feld.text) ?? 0;
    return wert < 0 ? 0 : wert;
  }

  /// Der Fehler unter den Feldern. Eine zu große Zahl meldet nur ihr eigenes Feld:
  /// Ein Betrag ist sie ja.
  String? pruefe() => felder.any((f) => zahlZuGross(f.text)) ? null : betraegePruefen(werte);

  void dispose() {
    for (final feld in felder) {
      feld.dispose();
    }
  }
}

Widget _betragsfeld(TextEditingController controller, String bezeichnung) => Betragsfeld(
      controller: controller,
      bezeichnung: bezeichnung,
      bezeichnungOben: true,
      leerErlaubt: true,
      begrenzt: true,
    );

/// Einkommensteuer über die volle Breite, darunter die beiden anderen; [zusatz]
/// steht hinter jeder Bezeichnung.
Widget _betragsblock(_Betraege betraege, {String zusatz = ''}) => Column(
      key: const ValueKey('Beträge'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Formularzeile(felder: [
          _betragsfeld(betraege.einkommensteuer, 'Einkommensteuer$zusatz'),
        ]),
        _nebeneinander([
          _betragsfeld(betraege.soli, 'Solidaritätszuschlag$zusatz'),
          _betragsfeld(betraege.kirchensteuer, 'Kirchensteuer$zusatz'),
        ]),
        _Pruefzeile(betraege.pruefe),
      ],
    );

/// Wie eine [Formularzeile], aber ohne Abstand darunter.
Widget _nebeneinander(List<Widget> felder) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, feld) in felder.indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: feld),
        ],
      ],
    );

/// Ein Eintrag eines Auswahlfelds, einzeilig; den ganzen Text zeigt der Tooltip.
DropdownMenuItem<T> _eintragMit<T>(T wert, String text) => DropdownMenuItem(
      value: wert,
      child: Tooltip(
        message: text,
        excludeFromSemantics: true,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );

/// Auswahl „Für wen“ unter [personen].
Widget _personenfeld(
  Ratengrundlage g,
  List<Belegperson> personen,
  Belegperson? gewaehlt,
  ValueChanged<Belegperson> onChanged,
) =>
    Padding(
      key: const ValueKey('Für wen'),
      padding: const EdgeInsets.only(bottom: Mass.abstand20),
      child: DropdownButtonFormField<Belegperson>(
        isExpanded: true,
        icon: _pfeil,
        initialValue: gewaehlt,
        decoration: const InputDecoration(
          labelText: 'Für wen',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          helperText: 'An wen sich der Bescheid richtet, steht in der Anschrift.',
          helperMaxLines: 2,
        ),
        items: [
          for (final p in personen)
            _eintragMit(
              p,
              switch (p) {
                Belegperson.gemeinsam => 'Gemeinsam',
                Belegperson.person1 => g.namen.$1,
                Belegperson.person2 => g.namen.$2,
              },
            ),
        ],
        onChanged: (p) {
          if (p != null) onChanged(p);
        },
        validator: (p) => p == null ? 'Bitte wählen' : null,
      ),
    );

/// Die Personen zur Wahl. Die gewählte und die [gespeichert]e stehen auch dann
/// dabei, wenn sie nicht (mehr) zum Haushalt passen; zur gespeicherten kann man so
/// nach einem Fehlgriff zurück.
List<Belegperson> _personenwahl(
  Ratengrundlage g,
  Belegperson? gewaehlt, {
  Belegperson? gespeichert,
}) =>
    [
      for (final p in const [Belegperson.gemeinsam, Belegperson.person1, Belegperson.person2])
        if (g.personen.contains(p) || p == gewaehlt || p == gespeichert) p,
    ];

Widget _notizfeld(TextEditingController notiz) => Formularzeile(felder: [
      TextFormField(
        controller: notiz,
        decoration: const InputDecoration(
          labelText: 'Notiz',
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      ),
    ]);

/// [rate], als wäre ihr die Ausgabe [ausgabe] zugeordnet.
Vorauszahlung _mitAusgabe(Vorauszahlung rate, int? ausgabe) => Vorauszahlung(
      id: rate.id,
      steuerjahr: rate.steuerjahr,
      person: rate.person,
      faelligAm: rate.faelligAm,
      betraege: rate.betraege,
      bezahltAm: rate.bezahltAm,
      ausgabeId: ausgabe,
    );

/// Was sich über die Zahltage der gewählten Ausgabe sagen lässt: der erste Tag, an
/// dem ihr Betrag nicht zu den Raten passt, und wie viele der [neuen] Raten keinen
/// Zahltag in der Nähe haben. [uebrige] sind die anderen gespeicherten Raten: Zwei
/// können zusammen einen Zahltag decken.
///
/// Leer bei einer Ausgabe ohne einzelne Zahltage: Für sie gibt es keine Termine.
List<String> _zahltaghinweise(
  List<Vorauszahlung> neue,
  List<Vorauszahlung> uebrige,
  List<Ausgabenkette> ketten,
) {
  if (!ketten.any((k) => k.ausgaben.contains(neue.firstOrNull?.ausgabeId))) return const [];
  String? abweichung;
  var ohne = 0;
  for (final rate in neue) {
    final deckung = gedeckterZahltag(rate, ketten);
    if (deckung == null) {
      // Nachträglich festgesetzt: Dass sie nichts ersetzt, ist hier kein Mangel.
      if (!rate.nachSteuerjahr) ohne++;
      continue;
    }
    if (abweichung != null) continue;
    bool selberZahltag(Vorauszahlung r) => switch (gedeckterZahltag(r, ketten)) {
          final d? => d.kette == deckung.kette && d.zahltag.tag == deckung.zahltag.tag,
          null => false,
        };
    final amZahltag = [...neue, ...uebrige].where(selberZahltag).toList();
    if (!amZahltag.every((r) => gueltigeBetraege(r.betraege)) || rate.summe == 0) continue;
    final summe = summeAufCent([for (final r in amZahltag) r.summe]);
    final (:tag, :betrag, glied: _) = deckung.zahltag;
    if (unterschiedAufCent(summe, betrag) == 0) continue;
    abweichung = 'Die Ausgabe steht mit ${euro(betrag)} am ${datumText(tag)} da, die Rate mit '
        '${euro(summe)} am ${datumText(rate.faelligAm)}. Bitte prüfen.';
  }
  return [
    ?abweichung,
    if (ohne == 1)
      'Für 1 Termin hat die Ausgabe keinen Zahltag in der Nähe. Für ihn zeigt die App Rate und '
          'Ausgabe getrennt.'
    else if (ohne > 1)
      'Für $ohne Termine hat die Ausgabe keinen Zahltag in der Nähe. Für sie zeigt die App Rate '
          'und Ausgabe getrennt.',
  ];
}

/// Auswahl „Ausgabe im Jahresplan“ mit den kleinen Hinweisen darunter.
class _Ausgabefeld extends ConsumerWidget {
  const _Ausgabefeld({
    required this.g,
    required this.gewaehlt,
    required this.gespeichert,
    required this.neue,
    required this.onChanged,
    this.hinweis,
  });

  final Ratengrundlage g;
  final int? gewaehlt;

  /// Die Ausgabe, die vor dem Öffnen zugeordnet war; sie bleibt wählbar, auch wenn
  /// sie vor dem Steuerjahr endet.
  final int? gespeichert;

  /// Die Raten, für die die Wahl gelten soll.
  final List<Vorauszahlung> neue;
  final ValueChanged<int?> onChanged;

  /// Ein weiterer Satz am Ende.
  final String? hinweis;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alle = ref.watch(postenzeilenProvider(Postenart.ausgabe)).value ?? g.ausgaben;
    final angeboten = {for (final a in g.ausgaben) a.id};
    final ausgaben = [
      ...g.ausgaben,
      for (final a in alle)
        if (!angeboten.contains(a.id) && (a.id == gespeichert || a.id == gewaehlt)) a,
    ];
    final ausgabe = ausgaben.where((a) => a.id == gewaehlt).firstOrNull;
    final fehlt = gewaehlt != null && ausgabe == null;

    // Der Betrag, der heute gilt; ohne die Betragsänderungen der eingetragene.
    final betraege = {
      for (final p
          in ref.watch(postenuebersichtProvider(Postenart.ausgabe)).value ?? <PostenMitStand>[])
        p.posten.id: p.betragAmStichtag,
    };
    String text(Posten a) =>
        '${a.bezeichnung} – ${euro(betraege[a.id] ?? a.betrag)}, ${a.intervall}';

    final jahr = g.steuerjahr;
    // Lädt oder scheitert das, fehlen nur die beiden Hinweise dazu.
    final ketten = ref.watch(
      ausgabenkettenProvider((von: datum(jahr - 1, 11, 1), bis: datum(jahr + 3, 3, 1))),
    );
    final monatlich = ausgabe != null &&
        ref.watch(intervalleProvider).value?[ausgabe.intervall] == 12;
    final eigene = {for (final r in neue) r.id};
    // Einen Zahltag um den Jahreswechsel kann auch eine Rate des Folgejahres decken.
    final folgejahr = ref.watch(ratenDesJahresProvider(jahr + 1)).value ?? const [];
    final hinweise = [
      'Im Jahresplan zählt weiter nur die Ausgabe. Ordnest du sie zu, erinnert die App an jede '
          'Rate nur einmal.',
      'Ein einmaliger Posten lässt sich nicht zuordnen.',
      if (ausgaben.isEmpty && !fehlt)
        'Es gibt noch keine Ausgabe dafür. Du kannst sie unter „Einnahmen & Ausgaben“ anlegen '
            'und später zuordnen.'
      else if (gewaehlt == null)
        'Ohne zugeordnete Ausgabe steht die Zahlung nur im Jahresplan, wenn du sie dort '
            'eingetragen hast.',
      if (monatlich)
        'Diese Ausgabe wird monatlich gezahlt. Für sie gibt es ohnehin keine Termine.'
      else if (ausgabe != null && ketten.hasValue && !ketten.isLoading)
        ..._zahltaghinweise(
          [for (final r in neue) _mitAusgabe(r, gewaehlt)],
          [
            for (final r in [...g.raten, ...g.ratenVorjahr, ...folgejahr])
              if (!eigene.contains(r.id)) r,
          ],
          ketten.requireValue,
        ),
      ?hinweis,
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: Mass.abstand20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int?>(
            isExpanded: true,
            icon: _pfeil,
            initialValue: gewaehlt,
            decoration: const InputDecoration(
              labelText: 'Ausgabe im Jahresplan',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
            items: [
              _eintragMit<int?>(null, 'Keine'),
              if (fehlt) _eintragMit<int?>(gewaehlt, 'Gibt es nicht mehr – neu wählen'),
              for (final a in ausgaben) _eintragMit<int?>(a.id, text(a)),
            ],
            onChanged: onChanged,
          ),
          for (final h in hinweise)
            Padding(
              padding: const EdgeInsets.only(top: Mass.abstand4),
              child: _Text(h, klein: true),
            ),
        ],
      ),
    );
  }
}

/// Fehlerzeile und Schließen, wie sie alle Dialoge hier brauchen.
mixin _Schreibend<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  final formular = GlobalKey<FormState>();
  final _fehlerstelle = GlobalKey();
  String? _fehler;

  /// Es wird geschrieben. Bis dahin bleibt stehen, was zu sehen ist: Die neuen Raten
  /// kommen sonst noch in den Dialog zurück, bevor er schließt.
  bool _schreibt = false;

  VorauszahlungenRepository get repo => ref.read(vorauszahlungenRepositoryProvider);

  /// Setzt den Fokus nach dem nächsten Bild auf das erste Feld.
  void fokusAufErstesFeld() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) FocusScope.of(context).nextFocus();
      });

  /// Führt [vorgang] aus und schließt den Dialog mit seiner Antwort; `null` lässt
  /// ihn offen. Ein Fehler steht danach in der Fehlerzeile, mit [anfang].
  Future<void> ausfuehren(
    String anfang,
    Future<_Ende?> Function() vorgang, {
    bool pruefen = true,
  }) async {
    setState(() => _fehler = null);
    if (pruefen && !formularGueltig(formular)) return;
    _schreibt = true;
    try {
      final ende = await vorgang();
      if (!mounted) return;
      if (ende == null) {
        setState(() => _schreibt = false);
        return;
      }
      // Ausgeblendet ist der Dialog noch da, und pop träfe die Seite darunter.
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      // Eine Auswahl, die während des Schreibens aufging, liegt noch darüber.
      Navigator.of(context)
        ..popUntil((r) => identical(r, route))
        ..pop(ende);
    } catch (fehler) {
      if (!mounted) return;
      setState(() {
        _schreibt = false;
        _fehler = _fehlertext(fehler, anfang);
      });
      postenfehlerInsBild(_fehlerstelle);
    }
  }

  /// Führt [vorgang] aus. Gibt es schon eine gleiche Rate, hat er nichts
  /// geschrieben; dann wird gefragt und er nach dem Ja wiederholt. `false` heißt
  /// abgebrochen.
  Future<bool> mitDoppeltfrage(
    Future<void> Function({required bool auchDoppelte}) vorgang, {
    bool bearbeiten = false,
  }) async {
    try {
      await vorgang(auchDoppelte: false);
    } on RateVorhanden catch (vorhanden) {
      if (!mounted) return false;
      final ja = await rueckfrage(
        context,
        titel: 'Rate schon eingetragen',
        text: _doppeltfrage(vorhanden.raten, bearbeiten: bearbeiten),
        bestaetigen: bearbeiten ? 'Trotzdem speichern' : 'Zusätzlich eintragen',
        gefuellt: true,
      );
      if (!ja || !mounted) return false;
      await vorgang(auchDoppelte: true);
    }
    return true;
  }

  List<Widget> fehlerzeile([String? vorrang]) => [
        if (vorrang ?? _fehler case final text?)
          Padding(
            key: _fehlerstelle,
            padding: const EdgeInsets.only(bottom: Mass.abstand20),
            child: Text(
              text,
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.statusKritisch),
            ),
          ),
      ];
}

/// Ein Dialog, der die Angaben eines Steuerjahres braucht.
abstract class _Jahresdialog extends ConsumerStatefulWidget {
  const _Jahresdialog({required this.steuerjahr});

  final int steuerjahr;
}

/// Lädt die Angaben des Jahres. Bis sie da sind, steht ein Ladekreis im Dialog;
/// danach bleiben seine Eingaben stehen, was immer sich ändert.
abstract class _Jahreszustand<W extends _Jahresdialog> extends ConsumerState<W>
    with _Schreibend<W> {
  late final container = ProviderScope.containerOf(context, listen: false);

  /// Der zuletzt gelesene Stand; `null`, solange noch keiner da ist. Während neu
  /// geladen wird, bleibt er sichtbar, gespeichert wird damit nicht.
  Ratengrundlage? _grundlage;

  bool _abgeglichen = false;
  bool _bereit = false;

  /// Warum es nichts zu bearbeiten gibt.
  Object? _hindernis;

  int get jahr => widget.steuerjahr;

  /// Belegt die Felder vor. Wirft [VorauszahlungFehlt], wenn es die Rate nicht
  /// (mehr) gibt.
  void vorbelegen(Ratengrundlage g);

  @override
  void initState() {
    super.initState();
    unawaited(_lade());
  }

  Future<void> _lade() async {
    await _abgleichen(container);
    if (mounted) setState(() => _abgeglichen = true);
  }

  void _beobachten() {
    final stand = ref.watch(_grundlageProvider(jahr));
    if (!_abgeglichen || _schreibt) return;
    _bereit = false;
    if (stand.hasError) {
      _hindernis = _NichtLesbar(jahr, stand.error!);
      return;
    }
    _hindernis = null;
    if (stand.isLoading) return;
    final g = stand.requireValue;
    if (_grundlage == null) {
      try {
        vorbelegen(g);
      } on VorauszahlungFehlt catch (fehlt) {
        _hindernis = fehlt;
        return;
      }
      fokusAufErstesFeld();
    }
    _grundlage = g;
    _bereit = true;
  }

  /// Der Rahmen mit den Feldern oder mit dem, was statt ihrer dasteht.
  Widget rahmen({
    required String titel,
    required List<Widget> hinweis,
    required String speichernText,
    required Dialogaktion onSpeichern,
    required List<Widget> Function(Ratengrundlage g) felder,
    Dialogaktion? onLoeschen,
    double breite = 480,
  }) {
    _beobachten();
    final g = _grundlage;
    final hindernis = _hindernis;
    return Dialograhmen(
      titel: titel,
      formular: formular,
      breite: breite,
      speichernText: speichernText,
      onSpeichern: _bereit ? onSpeichern : null,
      onLoeschen: g == null ? null : onLoeschen,
      kinder: [
        ...hinweis,
        if (g != null)
          ...felder(g)
        else if (hindernis == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Mass.abstand32),
            child: Center(child: CircularProgressIndicator()),
          ),
        ...fehlerzeile(hindernis == null ? null : '$hindernis'),
      ],
    );
  }
}

// ---- Vorauszahlungen eines Jahres ----

/// Dialog mit den vier üblichen Terminen eines Steuerjahres (Figma: „Dialog ·
/// Vorauszahlungen“).
class _PlanDialog extends _Jahresdialog {
  const _PlanDialog({required super.steuerjahr, this.nachBescheid});

  final DateTime? nachBescheid;

  @override
  ConsumerState<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends _Jahreszustand<_PlanDialog> {
  late final _termine = regeltermine(jahr);
  final _gemeinsam = _Betraege();
  late final _einzeln = {for (final t in _termine) t: _Betraege()};
  final _notiz = TextEditingController();

  Belegperson? _person;
  bool _verschieden = false;
  bool _schonBezahlt = false;
  int? _ausgabe;
  final _gewaehlt = <DateTime>{};

  /// Termine, deren Kästchen der Nutzer selbst umgeschaltet hat; ein Wechsel der
  /// Person lässt sie, wie sie sind.
  final _vonHand = <DateTime>{};

  late final _betragsfelder = Listenable.merge([
    ..._gemeinsam.felder,
    for (final b in _einzeln.values) ...b.felder,
  ]);

  @override
  void dispose() {
    _gemeinsam.dispose();
    for (final b in _einzeln.values) {
      b.dispose();
    }
    _notiz.dispose();
    super.dispose();
  }

  @override
  void vorbelegen(Ratengrundlage g) {
    _person = _vorgabeperson(g.form);
    _ausgabe = _ausgabevorschlag(g);
    _hakeAn(g);
  }

  List<DateTime> get _angehakt => [
        for (final t in _termine)
          if (_gewaehlt.contains(t)) t,
      ];

  _Betraege _betraegeAm(DateTime termin) => _verschieden ? _einzeln[termin]! : _gemeinsam;

  /// Die Raten, die es für die gewählte Person an [termin] schon gibt.
  List<Vorauszahlung> _vorhandene(Ratengrundlage g, DateTime termin) => switch (_person) {
        null => const [],
        final person =>
          gleicheRaten(g.raten, steuerjahr: jahr, person: person, faelligAm: termin),
      };

  bool _vorDemBescheid(DateTime termin) => switch (widget.nachBescheid) {
        null => false,
        final bescheid => !naechsterWerktag(termin).isAfter(nurDatum(bescheid)),
      };

  void _hakeAn(Ratengrundlage g) {
    for (final t in _termine) {
      if (_vonHand.contains(t)) continue;
      if (_vorhandene(g, t).isEmpty && !_vorDemBescheid(t)) {
        _gewaehlt.add(t);
      } else {
        _gewaehlt.remove(t);
      }
    }
  }

  String? _zusatz(Ratengrundlage g, DateTime termin) {
    final vorhandene = _vorhandene(g, termin);
    if (vorhandene.isNotEmpty) return 'schon eingetragen${_summenklammer(vorhandene)}';
    return _vorDemBescheid(termin) ? 'liegt vor dem Bescheid' : null;
  }

  void _trenneBetraege(bool verschieden) => setState(() {
        if (verschieden) {
          for (final b in _einzeln.values) {
            b.uebernimm(_gemeinsam);
          }
        } else if (_angehakt.firstOrNull case final erster?) {
          _gemeinsam.uebernimm(_einzeln[erster]!);
        }
        _verschieden = verschieden;
      });

  static bool _vergangen(DateTime termin, DateTime stichtag) =>
      !naechsterWerktag(termin).isAfter(nurDatum(stichtag));

  Future<void> _speichern() => ausfuehren(_nichtAlleGespeichert, () async {
        final stichtag = ref.read(stichtagProvider);
        final termine = _angehakt;
        final raten = <NeueRate>[
          for (final t in termine)
            (
              angaben: Ratenangaben(
                steuerjahr: jahr,
                person: _person!,
                faelligAm: t,
                betraege: _betraegeAm(t).werte,
                ausgabeId: _ausgabe,
                notiz: _notiz.text,
              ),
              bezahltAm:
                  _schonBezahlt && _vergangen(t, stichtag) ? naechsterWerktag(t) : null,
            ),
        ];
        final repo = this.repo;
        final gespeichert = await mitDoppeltfrage(
          ({required auchDoppelte}) => repo.anlegen(raten, auchDoppelte: auchDoppelte),
        );
        if (!gespeichert) return null;
        final bezahlt = raten.where((r) => r.bezahltAm != null).length;
        return _Ende(_eingetragen(jahr, termine, bezahlt: bezahlt));
      });

  String _summenzeile() {
    final termine = _angehakt;
    if (termine.isEmpty) return 'Noch kein Termin gewählt';
    final summe = euro(summeAufCent([for (final t in termine) summeVon(_betraegeAm(t).werte)]));
    return '${termine.length == 1 ? '1 Termin' : '${termine.length} Termine'} · zusammen $summe';
  }

  /// Ein Termin mit Kästchen und Zusatz, bei verschiedenen Beträgen mit seinen
  /// eigenen Feldern.
  Widget _termin(Ratengrundlage g, DateTime t) {
    final zahltag = naechsterWerktag(t);
    final betraege = _einzeln[t]!;
    return Column(
      key: ValueKey(t),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Kaestchen(
          wert: _gewaehlt.contains(t),
          text: zahltag == t
              ? datumText(t)
              : '${datumText(zahltag)} (statt ${datumText(t)})',
          zusatz: _zusatz(g, t),
          onChanged: (w) => setState(() {
            _vonHand.add(t);
            w ? _gewaehlt.add(t) : _gewaehlt.remove(t);
          }),
        ),
        if (_verschieden && _gewaehlt.contains(t))
          Padding(
            padding: const EdgeInsets.only(
              left: _einzug,
              top: Mass.abstand8,
              bottom: Mass.abstand12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _nebeneinander([
                  _betragsfeld(betraege.einkommensteuer, 'Einkommensteuer'),
                  _betragsfeld(betraege.soli, 'Soli'),
                  _betragsfeld(betraege.kirchensteuer, 'Kirchensteuer'),
                ]),
                _Pruefzeile(betraege.pruefe),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    return rahmen(
      titel: 'Vorauszahlungen $jahr',
      hinweis: const [
        Dialoghinweis(
          'Übernimm Beträge und Termine aus deinem Bescheid. Für die Kirchensteuer gelten '
          'Landesregeln.',
        ),
      ],
      breite: 608,
      speichernText: 'Eintragen',
      onSpeichern: _speichern,
      felder: (g) {
        final personen = _personenwahl(g, _person);
        return [
          if (personen.length > 1)
            _personenfeld(
              g,
              personen,
              _person,
              (p) => setState(() {
                _person = p;
                _hakeAn(g);
              }),
            ),
          if (!_verschieden) ...[
            _betragsblock(_gemeinsam, zusatz: ' je Termin'),
            const SizedBox(height: Mass.abstand12),
          ],
          _Kaestchen(
            key: const ValueKey('verschieden'),
            wert: _verschieden,
            text: 'Beträge je Termin verschieden',
            onChanged: _trenneBetraege,
          ),
          const SizedBox(height: Mass.abstand12),
          const _Text('Termine', betont: true),
          const SizedBox(height: Mass.abstand4),
          for (final t in _termine) _termin(g, t),
          _Pruefzeile(
            () => _gewaehlt.isEmpty ? 'Wähl mindestens einen Termin.' : null,
            key: const ValueKey('kein Termin'),
          ),
          if (_angehakt.any((t) => _vergangen(t, stichtag))) ...[
            const SizedBox(height: Mass.abstand8),
            _Kaestchen(
              key: const ValueKey('schon bezahlt'),
              wert: _schonBezahlt,
              text: 'Vergangene Termine sind schon bezahlt',
              hinweis: 'Eingetragen wird jeweils der Tag des Termins. Hast du an einem anderen '
                  'Tag gezahlt, ändere ihn danach in der Karte.',
              onChanged: (w) => setState(() => _schonBezahlt = w),
            ),
          ],
          const SizedBox(height: Mass.abstand12),
          // Summe und Hinweise folgen jeder Eingabe.
          ListenableBuilder(
            key: const ValueKey('Summe'),
            listenable: _betragsfelder,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Text(_summenzeile(), betont: true),
                const SizedBox(height: Mass.abstand20),
                _Ausgabefeld(
                  g: g,
                  gewaehlt: _ausgabe,
                  gespeichert: null,
                  neue: [
                    for (final t in _angehakt)
                      Vorauszahlung(
                        id: 0,
                        steuerjahr: jahr,
                        person: _person ?? Belegperson.gemeinsam,
                        faelligAm: t,
                        betraege: _betraegeAm(t).werte,
                      ),
                  ],
                  onChanged: (id) => setState(() => _ausgabe = id),
                ),
              ],
            ),
          ),
          _notizfeld(_notiz),
        ];
      },
    );
  }
}

// ---- Einzelne Rate ----

/// Dialog zu einer einzelnen Rate (Figma: „Dialog · Einzelne Vorauszahlung“); mit
/// [id] ändert er diese.
class _RatenDialog extends _Jahresdialog {
  const _RatenDialog({required super.steuerjahr, this.id});

  final int? id;

  @override
  ConsumerState<_RatenDialog> createState() => _RatenDialogState();
}

class _RatenDialogState extends _Jahreszustand<_RatenDialog> {
  final _faelligAm = DatumController(art: Datumsart.frei);
  final _betraege = _Betraege();
  final _notiz = TextEditingController();

  /// Die Rate beim Öffnen; `null`, wenn eine neue entsteht.
  Vorauszahlung? _bisher;
  Belegperson? _person;
  int? _ausgabe;

  late final _eingaben = Listenable.merge([_faelligAm, ..._betraege.felder]);

  bool get _neu => widget.id == null;

  @override
  void dispose() {
    _faelligAm.dispose();
    _betraege.dispose();
    _notiz.dispose();
    super.dispose();
  }

  @override
  void vorbelegen(Ratengrundlage g) {
    if (_neu) {
      _person = _vorgabeperson(g.form);
      if (_naechsterFreier(g) case final tag?) _faelligAm.text = datumText(tag);
      return;
    }
    final bisher = g.raten.where((r) => r.id == widget.id).firstOrNull;
    if (bisher == null) throw const VorauszahlungFehlt();
    _bisher = bisher;
    _person = bisher.person;
    _faelligAm.text = datumText(bisher.faelligAm);
    _betraege.zeige(bisher.betraege);
    _ausgabe = bisher.ausgabeId;
    _notiz.text = bisher.notiz;
  }

  /// Der erste übliche Termin, der noch aussteht und für den es zur vorgewählten
  /// Person keine Rate gibt; `null` auch, wenn niemand vorgewählt ist.
  DateTime? _naechsterFreier(Ratengrundlage g) {
    final person = _person;
    if (person == null) return null;
    final stichtag = ref.read(stichtagProvider);
    return regeltermine(jahr)
        .where((t) =>
            !ueberschritten(naechsterWerktag(t), stichtag) &&
            gleicheRaten(g.raten, steuerjahr: jahr, person: person, faelligAm: t).isEmpty)
        .firstOrNull;
  }

  Future<void> _speichern() => ausfuehren(_nichtGespeichert, () async {
        final faelligAm = _faelligAm.datum(ref)!;
        final angaben = Ratenangaben(
          steuerjahr: jahr,
          person: _person!,
          faelligAm: faelligAm,
          betraege: _betraege.werte,
          ausgabeId: _ausgabe,
          notiz: _notiz.text,
        );
        final repo = this.repo;
        final id = widget.id;
        final gespeichert = await mitDoppeltfrage(
          ({required auchDoppelte}) => id == null
              ? repo.anlegen([(angaben: angaben, bezahltAm: null)], auchDoppelte: auchDoppelte)
              : repo.aendern(id, angaben, auchDoppelte: auchDoppelte),
          bearbeiten: id != null,
        );
        if (!gespeichert) return null;
        // Nach dem Bearbeiten zeigt die Karte den neuen Stand; das genügt.
        return _Ende(id == null ? _eingetragen(jahr, [faelligAm], bezahlt: 0) : null);
      });

  Future<void> _loeschen() => ausfuehren(
        _nichtGeloescht,
        () async {
          final meldung = await _loesche(context, container, widget.id!);
          return meldung == null ? null : _Ende(meldung);
        },
        pruefen: false,
      );

  /// Der Tag im Feld, wenn er für das Steuerjahr geht.
  DateTime? get _tag {
    final tag = _faelligAm.datum(ref);
    return tag == null || faelligAmPruefen(tag, jahr) != null ? null : tag;
  }

  /// Der Satz zur Zahlung unter der Notiz.
  String? _zahlungssatz(DateTime stichtag) {
    // Vor „…“ steht ein geschütztes Leerzeichen, damit es nicht allein umbricht.
    if (_bisher?.bezahltAm case final am?) {
      return 'Bezahlt am ${datumText(am)}. Den Tag änderst du unter „Zahlung ändern\u00A0…“.';
    }
    final tag = _tag;
    return _neu && tag != null && !tag.isAfter(nurDatum(stichtag))
        ? 'Hast du sie schon gezahlt, trag den Tag danach in der Karte mit „Bezahlt\u00A0…“ ein.'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    return rahmen(
      titel: _neu ? 'Einzelne Vorauszahlung $jahr' : 'Vorauszahlung bearbeiten',
      hinweis: [
        Dialoghinweis(
          _neu
              ? 'Für eine nachträglich festgesetzte Rate oder einen Termin, der von den üblichen '
                  'abweicht.'
              : 'Zählt für das Steuerjahr $jahr.',
        ),
      ],
      speichernText: _neu ? 'Eintragen' : 'Speichern',
      onSpeichern: _speichern,
      onLoeschen: _neu ? null : _loeschen,
      felder: (g) {
        final personen = _personenwahl(g, _person, gespeichert: _bisher?.person);
        return [
          if (personen.length > 1)
            _personenfeld(g, personen, _person, (p) => setState(() => _person = p)),
          Formularzeile(felder: [
            DatumFeld(
              controller: _faelligAm,
              bezeichnung: 'Fällig am',
              kalenderStart: stichtag.year == jahr ? stichtag : datum(jahr, 1, 1),
              pflicht: true,
              pruefen: (tag) => faelligAmPruefen(tag, jahr),
              hilfe: 'Der Tag laut Bescheid. Fällt er auf ein Wochenende oder einen bundesweiten '
                  'Feiertag, nennt die App den nächsten Werktag.',
              hilfeZeilen: 4,
            ),
          ]),
          _betragsblock(_betraege),
          const SizedBox(height: Mass.abstand20),
          ListenableBuilder(
            listenable: _eingaben,
            builder: (context, _) {
              final tag = _tag;
              return _Ausgabefeld(
                g: g,
                gewaehlt: _ausgabe,
                gespeichert: _bisher?.ausgabeId,
                neue: [
                  if (tag != null)
                    Vorauszahlung(
                      id: widget.id ?? 0,
                      steuerjahr: jahr,
                      person: _person ?? Belegperson.gemeinsam,
                      faelligAm: tag,
                      betraege: _betraege.werte,
                    ),
                ],
                hinweis: tag != null && tag.year > jahr
                    ? 'Die Rate zählt für $jahr, wird aber erst ${tag.year} fällig. Sie ersetzt '
                        'keinen Termin der Ausgabe. Prüf, ob die Zahlung im Jahresplan steht.'
                    : null,
                onChanged: (id) => setState(() => _ausgabe = id),
              );
            },
          ),
          _notizfeld(_notiz),
          ListenableBuilder(
            listenable: _eingaben,
            builder: (context, _) => switch (_zahlungssatz(stichtag)) {
              final satz? => Padding(
                  padding: const EdgeInsets.only(bottom: Mass.abstand20),
                  child: _Text(satz),
                ),
              null => const SizedBox.shrink(),
            },
          ),
        ];
      },
    );
  }
}

// ---- Bezahlt ----

/// Dialog zum Abhaken einer Rate (Figma: „Dialog · Vorauszahlung bezahlt“); bei
/// einer bezahlten [rate] ändert er den Tag oder nimmt ihn zurück. Geschrieben wird
/// nur der Tag der Zahlung.
class _BezahltDialog extends ConsumerStatefulWidget {
  const _BezahltDialog({required this.rate, required this.name});

  final Vorauszahlung rate;
  final String? name;

  @override
  ConsumerState<_BezahltDialog> createState() => _BezahltDialogState();
}

class _BezahltDialogState extends ConsumerState<_BezahltDialog>
    with _Schreibend<_BezahltDialog> {
  Vorauszahlung get _rate => widget.rate;
  bool get _neu => _rate.bezahltAm == null;

  /// Vorbelegt beim Öffnen. Wechselt der Stichtag, während der Dialog offen ist,
  /// bleibt der Tag stehen – geprüft wird beim Speichern gegen den neuen.
  late final _bezahltAm = DatumController(
    art: Datumsart.vergangen,
    text: datumText(_rate.bezahltAm ?? ref.read(stichtagProvider)),
  );

  @override
  void initState() {
    super.initState();
    // Der Text ist markiert und lässt sich gleich überschreiben.
    _bezahltAm.selection = TextSelection(baseOffset: 0, extentOffset: _bezahltAm.text.length);
    fokusAufErstesFeld();
  }

  @override
  void dispose() {
    _bezahltAm.dispose();
    super.dispose();
  }

  Future<void> _abhaken() => ausfuehren(_nichtAbgehakt, () async {
        await repo.bezahltSetzen(_rate.id, _bezahltAm.datum(ref)!);
        return _neu
            ? _Ende('${_dieVom(_rate)} ist als bezahlt eingetragen.', zuruecknehmbar: true)
            : const _Ende(null);
      });

  Future<void> _zuruecknehmen() => ausfuehren(
        _nichtZurueckgenommen,
        () async => _Ende(await _oeffneWieder(repo, _rate)),
        pruefen: false,
      );

  /// Der Satz zur Kirchensteuer, wenn sie in einem anderen Jahr als dem Steuerjahr
  /// gezahlt wird.
  String? _kirchensteuersatz() {
    final kirchensteuer = _rate.betraege.kirchensteuer;
    final jahr = _bezahltAm.datum(ref)?.year;
    if (jahr == null ||
        jahr == _rate.steuerjahr ||
        !istGueltigerBetrag(kirchensteuer) ||
        kirchensteuer <= 0) {
      return null;
    }
    return 'Die Kirchensteuer darin (${euro(kirchensteuer)}) zählt als Sonderausgabe im Jahr der '
        'Zahlung, also $jahr.';
  }

  @override
  Widget build(BuildContext context) {
    final stichtag = ref.watch(stichtagProvider);
    return Dialograhmen(
      titel: 'Vorauszahlung bezahlt',
      formular: formular,
      speichernText: _neu ? 'Abhaken' : 'Speichern',
      onSpeichern: _abhaken,
      nebenaktionText: _neu ? null : 'Zurücknehmen',
      onNebenaktion: _neu ? null : _zuruecknehmen,
      kinder: [
        Dialoghinweis(_ratenzeile(_rate, name: widget.name)),
        Formularzeile(felder: [
          DatumFeld(
            controller: _bezahltAm,
            bezeichnung: 'Bezahlt am',
            kalenderStart: stichtag,
            pflicht: true,
            pruefen: bezahltAmPruefen(stichtag),
            hilfe: 'Bei einer Überweisung zählt der Tag, an dem das Geld beim Finanzamt '
                'gutgeschrieben wird.',
            hilfeZeilen: 3,
          ),
        ]),
        const _Text('Hast du einen anderen Betrag gezahlt, ändere zuerst die Rate.', klein: true),
        const SizedBox(height: Mass.abstand20),
        ListenableBuilder(
          listenable: _bezahltAm,
          builder: (context, _) => switch (_kirchensteuersatz()) {
            final satz? => Padding(
                padding: const EdgeInsets.only(bottom: Mass.abstand20),
                child: _Text(satz),
              ),
            null => const SizedBox.shrink(),
          },
        ),
        ...fehlerzeile(),
      ],
    );
  }
}

// ---- Ausgabe zuordnen ----

/// Dialog, der einer Rate und auf Wunsch den anderen des Jahres eine Ausgabe
/// zuordnet (Figma: „Dialog · Ausgabe zuordnen“).
class _ZuordnenDialog extends _Jahresdialog {
  const _ZuordnenDialog({required super.steuerjahr, required this.id});

  final int id;

  @override
  ConsumerState<_ZuordnenDialog> createState() => _ZuordnenDialogState();
}

class _ZuordnenDialogState extends _Jahreszustand<_ZuordnenDialog> {
  /// Die Rate beim Öffnen; `null`, bis alles gelesen ist.
  Vorauszahlung? _rate;

  /// Die bisherige Ausgabe gibt es nicht mehr.
  bool _fehlt = false;
  int? _ausgabe;

  /// Das Kästchen steht nur für die Raten, deren Ausgabe ebenso fehlt. Entschieden
  /// beim Öffnen: Ein gesetzter Haken bekäme sonst eine andere Bedeutung.
  bool _nurGleiche = false;
  bool _auchAndere = false;

  @override
  void vorbelegen(Ratengrundlage g) {
    final rate = g.raten.where((r) => r.id == widget.id).firstOrNull;
    if (rate == null) throw const VorauszahlungFehlt();
    _rate = rate;
    final alle = ref.read(postenzeilenProvider(Postenart.ausgabe)).requireValue;
    _fehlt = rate.ausgabeId != null && !alle.any((a) => a.id == rate.ausgabeId);
    _ausgabe = _fehlt ? _ausgabevorschlag(g) : rate.ausgabeId;
    _nurGleiche = _fehlt &&
        g.raten.any((r) => r.id != rate.id && r.ausgabeId == rate.ausgabeId);
    _auchAndere = _nurGleiche;
  }

  /// Die anderen Raten, für die das Kästchen steht.
  List<Vorauszahlung> _andere(Ratengrundlage g) => [
        for (final r in g.raten)
          if (r.id != widget.id && (!_nurGleiche || r.ausgabeId == _rate!.ausgabeId)) r,
      ];

  Future<void> _zuordnen() => ausfuehren(_nichtZugeordnet, () async {
        // Welche Raten gemeint sind, sagt der Stand von jetzt.
        final stand = await _geladen(container, _grundlageProvider(jahr));
        if (stand.hasError) throw _NichtLesbar(jahr, stand.error!);
        if (!mounted) return null;
        await repo.ausgabeZuordnen([
          widget.id,
          if (_auchAndere)
            for (final r in _andere(stand.requireValue)) r.id,
        ], _ausgabe);
        return _Ende(
          _ausgabe == null ? 'Die Zuordnung ist entfernt.' : 'Die Ausgabe ist zugeordnet.',
        );
      });

  String _kaestchentext(int andere) => switch (andere) {
        _ when !_nurGleiche => 'Für alle Raten für $jahr',
        1 => 'Auch für die andere Rate für $jahr mit derselben Ausgabe',
        final n => 'Auch für die $n anderen Raten für $jahr mit derselben Ausgabe',
      };

  Widget _hinweis(String text, {double abstand = Mass.abstand20}) => Padding(
        padding: EdgeInsets.only(bottom: abstand),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
        ),
      );

  @override
  Widget build(BuildContext context) => rahmen(
        titel: 'Ausgabe zuordnen',
        hinweis: const [],
        speichernText: 'Zuordnen',
        onSpeichern: _zuordnen,
        felder: (g) {
          final rate = _rate!;
          final andere = _andere(g);
          return [
            _hinweis(
              _ratenzeile(rate),
              abstand: _fehlt ? Mass.abstand8 : Mass.abstand20,
            ),
            if (_fehlt) _hinweis('Die bisher zugeordnete Ausgabe gibt es nicht mehr.'),
            _Ausgabefeld(
              g: g,
              gewaehlt: _ausgabe,
              gespeichert: rate.ausgabeId,
              neue: [rate, if (_auchAndere) ...andere],
              onChanged: (id) => setState(() => _ausgabe = id),
            ),
            if (andere.isNotEmpty) ...[
              _Kaestchen(
                wert: _auchAndere,
                text: _kaestchentext(andere.length),
                onChanged: (w) => setState(() => _auchAndere = w),
              ),
              const SizedBox(height: Mass.abstand12),
            ],
          ];
        },
      );
}
