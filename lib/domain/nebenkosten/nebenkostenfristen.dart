import '../../core/excel/datum.dart';
import '../../core/feiertage.dart';
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;
import 'nebenkosten.dart';
import 'nebenkostensummen.dart';
import 'nebenkostentexte.dart';
import 'zeitanteil.dart';

// ---- Fristen ----

/// Frist und nächster Werktag; `werktag` ist `null`, wenn die Frist selbst einer ist.
typedef Frist = ({DateTime tag, DateTime? werktag});

Frist _frist(DateTime tag) {
  final werktag = naechsterWerktag(tag);
  return (tag: tag, werktag: werktag == tag ? null : werktag);
}

/// Bis wann die Abrechnung zugehen muss: zwölf Monate nach dem Ende [bis] des
/// Zeitraums; ein Monatsletzter bleibt Monatsletzter.
Frist zugangsfrist(DateTime bis) => _frist(zwoelfMonateWeiter(nurDatum(bis)));

/// Bis wann Einwendungen beim Vermieter sein müssen: zwölf Monate nach dem
/// [zugang], derselbe Kalendertag.
Frist einwendungsfrist(DateTime zugang) => _frist(edate(nurDatum(zugang), 12));

/// Klage- und Begründungsfrist, ein und zwei Monate nach dem [beschluss], jede
/// für sich auf den nächsten Werktag verschoben.
({DateTime klage, DateTime begruendung}) klagefristen(DateTime beschluss) => (
      klage: naechsterWerktag(edate(nurDatum(beschluss), 1)),
      begruendung: naechsterWerktag(edate(nurDatum(beschluss), 2)),
    );

/// Ob der [stichtag] nach dem [tag] liegt.
bool tagVorbei(DateTime tag, DateTime stichtag) => nurDatum(stichtag).isAfter(nurDatum(tag));

extension Fristablauf on Frist {
  /// Tage bis zum nächsten Werktag; 0, wenn die Frist selbst einer ist.
  int get toleranzTage => tageZwischen(tag, werktag ?? tag);

  /// Ob der [stichtag] nach dem nächsten Werktag liegt.
  bool abgelaufen(DateTime stichtag) => tagVorbei(werktag ?? tag, stichtag);
}

/// Ob ein gemieteter Zeitraum mehr als zwölf Monate umfasst.
bool zeitraumZuLang(Eckdaten e) {
  final von = e.von;
  final bis = e.bis;
  return e.gemietet &&
      von != null &&
      bis != null &&
      nurDatum(bis).isAfter(plusTage(edate(nurDatum(von), 12), -1));
}

// ---- Zugang ----

enum Zugangslage {
  /// Bis zum gerechneten Tag.
  innerhalb,

  /// Danach, aber höchstens am nächsten Werktag.
  ungewiss,
  nachAblauf,
}

class Zugangspruefung {
  const Zugangspruefung({
    required this.frist,
    required this.lage,
    this.betrag,
    this.berichtigung = false,
  });

  final Frist frist;
  final Zugangslage lage;

  /// Mehrbetrag oder, bei [berichtigung], Unterschied zur ursprünglichen.
  final double? betrag;
  final bool berichtigung;

  /// Was neben dem Datum steht; `null`: nur das Datum.
  Zugangslage? get anzeige => lage == Zugangslage.innerhalb || betrag != null ? lage : null;

  bool get mitBand => lage == Zugangslage.nachAblauf && betrag != null;
}

/// `null` ohne Zugang, ohne Ende und außer bei Gemietet. Mit der
/// [urspruengliche]n Abrechnung zählt der Unterschied zwischen den beiden
/// Beträgen laut Abrechnung, sofern es beide gibt.
Zugangspruefung? zugangspruefung(
  Nebenkostenergebnis e, {
  Nebenkostenergebnis? urspruengliche,
}) {
  final bis = e.eckdaten.bis;
  final zugang = e.eckdaten.erhaltenAm;
  if (!e.eckdaten.gemietet || bis == null || zugang == null) return null;
  final frist = zugangsfrist(bis);
  final vorher = urspruengliche?.eckdaten.ergebnisLautAbrechnung;
  final jetzt = e.eckdaten.ergebnisLautAbrechnung;
  final berichtigung = vorher != null && jetzt != null;
  return Zugangspruefung(
    frist: frist,
    lage: !tagVorbei(frist.tag, zugang)
        ? Zugangslage.innerhalb
        : frist.abgelaufen(zugang)
            ? Zugangslage.nachAblauf
            : Zugangslage.ungewiss,
    betrag: berichtigung ? mehrAufCent(vorher, jetzt) : _mehrbetrag(e),
    berichtigung: berichtigung,
  );
}

/// Um wie viel der Kostenanteil über den vereinbarten Vorauszahlungen liegt;
/// `null` bei einem Guthaben und wenn der Kostenanteil nicht bekannt ist.
double? _mehrbetrag(Nebenkostenergebnis e) {
  final ergebnis = e.ergebnisAbrechnung;
  if (ergebnis != null && mehrAufCent(ergebnis, 0) != null) return null;
  final laut = e.eckdaten.ergebnisLautAbrechnung;
  if (laut != null) return mehrAufCent(e.angerechnet - laut, e.vereinbart);
  final unvollstaendig =
      e.positionen.any((p) => p.hinweise.any((h) => h is SchluesselUnvollstaendig));
  return !e.hatKosten || unvollstaendig ? null : mehrAufCent(e.kostenGesamt, e.vereinbart);
}

// ---- Prüfstand ----

enum Pruefstand { offen, einwendungErhoben, erledigt }

/// Wie weit die Prüfung ist. Ob ihre Frist vorbei ist, sagt
/// [prueffristAbgelaufen].
Pruefstand pruefstand(Eckdaten e) => e.erledigtAm != null
    ? Pruefstand.erledigt
    : e.gemietet && e.einwendungAm != null
        ? Pruefstand.einwendungErhoben
        : Pruefstand.offen;

/// Ob die Einwendungs- oder Klagefrist am [stichtag] vorbei ist.
bool prueffristAbgelaufen(Eckdaten e, DateTime stichtag) {
  final zugang = e.erhaltenAm;
  final beschluss = e.beschlussAm;
  if (e.gemietet) return zugang != null && einwendungsfrist(zugang).abgelaufen(stichtag);
  return e.istHausgeld &&
      beschluss != null &&
      tagVorbei(klagefristen(beschluss).klage, stichtag);
}

enum Nebenkostenterminart { abrechnungszugang, einwendungsfrist, beschlussPruefen }

/// Der abhakbare Prüftermin einer Abrechnung, unabhängig vom Prüfstand.
/// [id] ist die Nummer der Eckdaten, nicht `abrechnung_nr`.
typedef Prueftermin = ({
  Nebenkostenterminart art,
  DateTime tag,
  String kennung,
  DateTime anlass,
});

/// Gemietet mit Zugang die Einwendungsfrist, beim Hausgeld mit Beschluss der
/// Klagetag, sonst `null`. Die Einwendungsfrist der ersten Abrechnung trägt
/// keine Kennung: So sind vorhandene Haken gespeichert.
Prueftermin? prueftermin({required int id, required Eckdaten eckdaten}) {
  final zugang = eckdaten.erhaltenAm;
  final beschluss = eckdaten.beschlussAm;
  if (eckdaten.gemietet && zugang != null) {
    final tag = einwendungsfrist(zugang).tag;
    return (
      art: Nebenkostenterminart.einwendungsfrist,
      tag: tag,
      kennung: id == 1 ? '' : '$id',
      anlass: tag,
    );
  }
  if (eckdaten.istHausgeld && beschluss != null) {
    return (
      art: Nebenkostenterminart.beschlussPruefen,
      tag: klagefristen(beschluss).klage,
      kennung: '$id',
      anlass: nurDatum(beschluss),
    );
  }
  return null;
}

// ---- Erwartete Abrechnungen ----

/// Was die Fristen von einer Wohnung wissen müssen.
typedef Wohnungsangaben = ({
  int id,
  String name,
  Wohnform nutzung,
  bool pauschale,
  DateTime? eingezogenAm,
  DateTime? beendetAm,
});

/// Ein Zeitraum, für den noch keine Abrechnung eingetragen ist. Er ist
/// [angenommen], wenn er nur dem Einzug folgt.
typedef ErwarteteAbrechnung = ({
  int wohnungId,
  Abrechnungsart art,
  DateTime von,
  DateTime bis,
  Frist frist,
  bool angenommen,
});

/// So viele Zeiträume werden je Reihe höchstens erwartet.
const _hoechstensErwartet = 2;

/// Die Zeiträume, zu denen am [stichtag] eine Abrechnung fehlt: vom Tag nach
/// ihrem Ende bis zwölf Monate nach der Frist. Nur für gemietete Wohnungen ohne
/// Pauschale. Eine unlesbare zählende Abrechnung könnte genau die fehlende sein;
/// für ihre Wohnung wird deshalb nichts erwartet, und für keine, wenn die Wohnung
/// nicht bekannt ist.
List<ErwarteteAbrechnung> erwarteteAbrechnungen({
  required Iterable<Nebenkostenstand> alle,
  required Iterable<Wohnungsangaben> wohnungen,
  required DateTime stichtag,
}) {
  final staende = [...alle];
  final zaehlend = zaehlendeAbrechnungen(verweiseVon(staende));
  final unlesbar = {
    for (final s in staende)
      if (s is UnlesbareNebenkosten && zaehlend.contains(s.id)) s.wohnungId,
  };
  if (unlesbar.contains(null)) return const [];
  return [
    for (final w in wohnungen)
      if (w.nutzung == Wohnform.miete && !w.pauschale && !unlesbar.contains(w.id))
        ..._erwartetFuer(
          w,
          [for (final s in staende) if (s.wohnungId == w.id) s],
          zaehlend,
          stichtag,
        ),
  ];
}

List<ErwarteteAbrechnung> _erwartetFuer(
  Wohnungsangaben wohnung,
  List<Nebenkostenstand> staende,
  Set<int> zaehlend,
  DateTime stichtag,
) {
  final vorhanden = [
    for (final s in staende)
      if (s is Nebenkostenabrechnung && s.eckdaten.gemietet) s,
  ];
  final einzug = wohnung.eingezogenAm;
  if (staende.isEmpty) {
    if (einzug == null) return const [];
    return _reihe(
      wohnung,
      Abrechnungsart.beides,
      ersterZeitraum(einzug),
      vorhanden,
      stichtag,
      angenommen: true,
    );
  }
  DateTime? letztes(Abrechnungsart art) => _spaetestes([
        for (final a in vorhanden)
          if (zaehlend.contains(a.id) && a.eckdaten.wirksameArt == art) a.eckdaten.bis,
      ]);
  final beides = letztes(Abrechnungsart.beides);
  const einzelarten = [Abrechnungsart.betriebskosten, Abrechnungsart.heizkosten];
  final getrennt = beides == null ||
      einzelarten.any((art) => letztes(art)?.isAfter(beides) ?? false);
  // Laufen die Arten getrennt weiter, beginnt jede nach dem Ende von „beides“,
  // auch wenn es von ihr noch keine eigene Abrechnung gibt.
  final reihen = {
    if (!getrennt)
      Abrechnungsart.beides: beides
    else
      for (final art in einzelarten) art: _spaetestes([letztes(art), beides]),
  };
  return [
    for (final MapEntry(key: art, value: ende) in reihen.entries)
      if (ende != null) ..._reihe(wohnung, art, folgezeitraum(ende), vorhanden, stichtag),
  ];
}

DateTime? _spaetestes(Iterable<DateTime?> tage) {
  DateTime? spaetestes;
  for (final tag in tage.nonNulls.map(nurDatum)) {
    if (spaetestes == null || tag.isAfter(spaetestes)) spaetestes = tag;
  }
  return spaetestes;
}

/// Die fehlenden Zeiträume einer Reihe ab [erster], der früheste zuerst.
List<ErwarteteAbrechnung> _reihe(
  Wohnungsangaben wohnung,
  Abrechnungsart art,
  Tagesspanne erster,
  List<Nebenkostenabrechnung> vorhanden,
  DateTime stichtag, {
  bool angenommen = false,
}) {
  bool gibtEs(DateTime bis) => vorhanden.any((a) {
        final ende = a.eckdaten.bis;
        return ende != null && nurDatum(ende) == bis && a.eckdaten.wirksameArt.erfuellt(art);
      });
  final beendet = wohnung.beendetAm;
  final erwartet = <ErwarteteAbrechnung>[];
  for (var zeit = erster; tagVorbei(zeit.bis, stichtag); zeit = folgezeitraum(zeit.bis)) {
    if (beendet != null && zeit.von.isAfter(nurDatum(beendet))) break;
    final frist = zugangsfrist(zeit.bis);
    if (tagVorbei(zwoelfMonateWeiter(frist.tag), stichtag) || gibtEs(zeit.bis)) continue;
    erwartet.add((
      wohnungId: wohnung.id,
      art: art,
      von: zeit.von,
      bis: zeit.bis,
      frist: frist,
      angenommen: angenommen,
    ));
  }
  final zuViel = erwartet.length - _hoechstensErwartet;
  return zuViel > 0 ? erwartet.sublist(zuViel) : erwartet;
}

/// Der Zeitraum nach [bis] – auch als Vorschlag für eine neue Abrechnung.
Tagesspanne folgezeitraum(DateTime bis) =>
    (von: plusTage(bis, 1), bis: zwoelfMonateWeiter(nurDatum(bis)));

/// Der erste Zeitraum ab einem Einzug, bis zum Ende des Jahres.
Tagesspanne ersterZeitraum(DateTime einzug) =>
    (von: nurDatum(einzug), bis: datum(einzug.year, 12, 31));

// ---- Termine ----

class Nebenkostentermin {
  const Nebenkostentermin({
    required this.art,
    required this.abrechnungId,
    required this.wohnungId,
    required this.tag,
    required this.bezeichnung,
    required this.kennung,
    required this.anlass,
    required this.toleranzTage,
    required this.bleibtUeberfaellig,
    required this.zusatz,
    required this.hinweise,
    required this.nachDemHaken,
  });

  final Nebenkostenterminart art;

  /// Leer bei einem nur erwarteten Zeitraum.
  final int? abrechnungId;
  final int? wohnungId;
  final DateTime tag;
  final String bezeichnung;

  /// Leer heißt „keine“.
  final String kennung;
  final DateTime anlass;

  /// So viele Tage nach [tag] ist der Termin noch nicht überfällig.
  final int toleranzTage;

  /// Ob der Termin überfällig stehen bleibt, bis er erledigt ist.
  final bool bleibtUeberfaellig;

  /// Kurze Zeile in der Liste.
  final String? zusatz;

  /// Absätze im Dialog „Termin erledigt“.
  final List<String> hinweise;

  /// Letzter Absatz im selben Dialog.
  final String nachDemHaken;
}

/// Die Termine aller Abrechnungen am [stichtag]: Einwendungsfristen, Beschlüsse,
/// Zugang; darin nach der Reihenfolge der [wohnungen], ohne Wohnung zuletzt, dann
/// nach der Nummer. Erwartete Zeiträume stehen hinter angelegten Abrechnungen.
List<Nebenkostentermin> nebenkostentermine({
  required Iterable<Nebenkostenstand> alle,
  required Iterable<Wohnungsangaben> wohnungen,
  required DateTime stichtag,
}) {
  final namen = _Terminnamen(alle, wohnungen);
  final abrechnungen = namen.nachWohnung;
  final zaehlend = zaehlendeAbrechnungen(verweiseVon(namen.staende));
  final pruefungen = [
    for (final a in abrechnungen)
      if (a.eckdaten.erledigtAm == null) ?_pruefung(a, namen, stichtag),
  ];

  // Je Kennung und Fristtag nur einmal; was angelegt ist, geht vor.
  final gesehen = <(String, DateTime)>{};
  final zugaenge = [
    for (final a in abrechnungen)
      if (zaehlend.contains(a.id) && !namen.istBerichtigung(a.id))
        ?_zugangAngelegt(a, namen, stichtag),
    for (final e in erwarteteAbrechnungen(
      alle: namen.staende,
      wohnungen: namen.wohnungen,
      stichtag: stichtag,
    ))
      _zugangErwartet(e, namen, stichtag),
  ].where((t) => gesehen.add((t.kennung, t.anlass))).toList();
  return [
    ...pruefungen.where((t) => t.art == Nebenkostenterminart.einwendungsfrist),
    ...pruefungen.where((t) => t.art == Nebenkostenterminart.beschlussPruefen),
    ...zugaenge,
  ];
}

/// Einwendungsfrist oder Beschluss einer Abrechnung; `null` ohne Prüftermin.
Nebenkostentermin? _pruefung(
  Nebenkostenabrechnung a,
  _Terminnamen namen,
  DateTime stichtag,
) {
  final e = a.eckdaten;
  final termin = prueftermin(id: a.id, eckdaten: e);
  if (termin == null) return null;
  final beschluss = termin.art == Nebenkostenterminart.beschlussPruefen ? e.beschlussAm : null;
  final frist = beschluss == null ? _frist(termin.tag) : (tag: termin.tag, werktag: null);
  return Nebenkostentermin(
    art: termin.art,
    abrechnungId: a.id,
    wohnungId: a.wohnungId,
    tag: termin.tag,
    bezeichnung: namen.prueftitel(a, termin.art),
    kennung: termin.kennung,
    anlass: termin.anlass,
    toleranzTage: frist.toleranzTage,
    bleibtUeberfaellig: false,
    zusatz: terminzusatz(
      wohnung: namen.wohnung(a.wohnungId),
      fassung: namen.fassung(a),
      texte: [
        if (beschluss != null) zusatzKlage(beschluss),
        if (pruefstand(e) == Pruefstand.einwendungErhoben) zusatzEinwendungErhoben,
        ?_verschiebung(frist, stichtag),
      ],
    ),
    hinweise: [
      if (beschluss == null)
        textEinwendungsfrist
      else
        klagefristText(beschluss, stichtag: stichtag),
      if (frist.werktag != null) textWochenende,
      textOhneGewaehr,
    ],
    nachDemHaken: textNachHakenPruefung,
  );
}

/// „Muss zugehen bis“ für eine angelegte Abrechnung, von der noch nichts
/// eingetragen ist: weder Zugang noch Betrag noch Kosten.
Nebenkostentermin? _zugangAngelegt(
  Nebenkostenabrechnung a,
  _Terminnamen namen,
  DateTime stichtag,
) {
  final e = a.eckdaten;
  final bis = e.bis;
  if (!e.gemietet || bis == null || e.erhaltenAm != null) return null;
  if (e.ergebnisLautAbrechnung != null || a.ergebnis.hatKosten) return null;
  return _zugang(
    abrechnungId: a.id,
    wohnungId: a.wohnungId,
    art: e.wirksameArt,
    zeitraum: namen.zeitraum(a),
    frist: zugangsfrist(bis),
    namen: namen,
    stichtag: stichtag,
  );
}

Nebenkostentermin _zugangErwartet(
  ErwarteteAbrechnung e,
  _Terminnamen namen,
  DateTime stichtag,
) =>
    _zugang(
      abrechnungId: null,
      wohnungId: e.wohnungId,
      art: e.art,
      zeitraum: namen.erwarteterZeitraum(e),
      frist: e.frist,
      angenommen: e.angenommen ? (von: e.von, bis: e.bis) : null,
      namen: namen,
      stichtag: stichtag,
    );

Nebenkostentermin _zugang({
  required int? abrechnungId,
  required int? wohnungId,
  required Abrechnungsart art,
  required String zeitraum,
  required Frist frist,
  Tagesspanne? angenommen,
  required _Terminnamen namen,
  required DateTime stichtag,
}) {
  final wohnung = namen.wohnung(wohnungId);
  final angelegt = abrechnungId != null;
  final abgelaufen = frist.abgelaufen(stichtag);
  return Nebenkostentermin(
    art: Nebenkostenterminart.abrechnungszugang,
    abrechnungId: abrechnungId,
    wohnungId: wohnungId,
    tag: frist.tag,
    bezeichnung: zugangstitel(art, zeitraum: zeitraum, wohnung: wohnung),
    // Ohne Wohnung – das gibt es nur in beschädigten Daten – steht dort 0.
    kennung: '${wohnungId ?? 0}/${art.wert}',
    anlass: frist.tag,
    toleranzTage: frist.toleranzTage,
    bleibtUeberfaellig: true,
    zusatz: terminzusatz(
      wohnung: wohnung,
      texte: [
        if (abgelaufen) angelegt ? zusatzOhneZugang : zusatzKeineAbrechnung,
        if (angenommen != null) zusatzAngenommen(angenommen.von, angenommen.bis),
        ?_verschiebung(frist, stichtag),
      ],
    ),
    hinweise: [
      if (abgelaufen)
        abrechnungFehltText(
          frist: frist.tag,
          beendetAm: namen.beendetAm(wohnungId),
          stichtag: stichtag,
          angelegt: angelegt,
        )
      else
        textZugangsfrist,
      if (angenommen != null) textZeitraumAngenommen,
      if (frist.werktag != null) textWochenende,
      textOhneGewaehr,
    ],
    nachDemHaken: textNachHakenZugang,
  );
}

/// Der Zusatz zur Verschiebung, solange die Frist nicht vorbei ist.
String? _verschiebung(Frist frist, DateTime stichtag) => switch (frist.werktag) {
      final werktag? when !frist.abgelaufen(stichtag) => werktagZusatz(werktag),
      _ => null,
    };

/// Wie der Prüftermin der Abrechnung [id] heißt – wortgleich mit der Terminliste
/// und unabhängig davon, ob er noch darin steht. `null` ohne Prüftermin, bei
/// einer unlesbaren und bei einer unbekannten Nummer.
String? prueftitel(
  int id, {
  required Iterable<Nebenkostenstand> alle,
  required Iterable<Wohnungsangaben> wohnungen,
}) {
  final namen = _Terminnamen(alle, wohnungen);
  for (final s in namen.staende) {
    if (s.id != id || s is! Nebenkostenabrechnung) continue;
    final termin = prueftermin(id: id, eckdaten: s.eckdaten);
    return termin == null ? null : namen.prueftitel(s, termin.art);
  }
  return null;
}

/// Was die Titel der Termine voneinander unterscheidet: Art, Jahr oder Zeitraum,
/// Fassung und Wohnung. Gezählt werden alle Abrechnungen, auch unlesbare, und alle
/// Wohnungen, auch beendete.
class _Terminnamen {
  _Terminnamen(Iterable<Nebenkostenstand> alle, Iterable<Wohnungsangaben> wohnungen)
      : staende = [...alle],
        wohnungen = [...wohnungen] {
    final verweise = [...verweiseVon(staende)];
    for (final s in staende) {
      final kette = berichtigteKette(s.id, verweise);
      if (kette.isNotEmpty) _berichtigungen.add(s.id);
      _erste[s.id] = kette.isEmpty ? s.id : kette.last;
    }
  }

  final List<Nebenkostenstand> staende;
  final List<Wohnungsangaben> wohnungen;

  /// Zu jeder Abrechnung die erste Fassung ihrer Kette.
  final Map<int, int> _erste = {};
  final Set<int> _berichtigungen = {};

  bool istBerichtigung(int id) => _berichtigungen.contains(id);

  /// Die lesbaren Abrechnungen nach der Reihenfolge ihrer Wohnungen, dann nach
  /// der Nummer.
  List<Nebenkostenabrechnung> get nachWohnung {
    int rang(int? wohnungId) {
      final stelle = wohnungen.indexWhere((w) => w.id == wohnungId);
      return stelle < 0 ? wohnungen.length : stelle;
    }

    return staende.whereType<Nebenkostenabrechnung>().toList()
      ..sort((a, b) {
        final nachRang = rang(a.wohnungId).compareTo(rang(b.wohnungId));
        return nachRang != 0 ? nachRang : a.id.compareTo(b.id);
      });
  }

  Wohnungsangaben? _angaben(int? id) => wohnungen.where((w) => w.id == id).firstOrNull;

  /// Der Name der Wohnung, wenn es mehr als eine gibt.
  String? wohnung(int? id) => wohnungen.length < 2 ? null : _angaben(id)?.name;

  DateTime? beendetAm(int? id) => _angaben(id)?.beendetAm;

  /// Welche Fassung [a] ist; `null` außerhalb einer Kette von Berichtigungen.
  String? fassung(Nebenkostenabrechnung a) {
    final fassungen = _erste.values.where((erste) => erste == _erste[a.id]).length;
    if (fassungen < 2) return null;
    final tag = a.eckdaten.istHausgeld ? a.eckdaten.beschlussAm : a.eckdaten.erhaltenAm;
    return fassungstext(
      berichtigt: istBerichtigung(a.id),
      tag: fassungen < 3 ? null : tag,
    );
  }

  /// Das Jahr von [a] oder, wenn das zwei Abrechnungen nicht unterscheidet, der
  /// Zeitraum.
  String zeitraum(Nebenkostenabrechnung a) => _zeitraumtext(
        wohnungId: a.wohnungId,
        art: a.eckdaten.wirksameArt,
        von: a.eckdaten.von,
        bis: a.eckdaten.bis,
        erste: _erste[a.id],
      );

  String erwarteterZeitraum(ErwarteteAbrechnung e) =>
      _zeitraumtext(wohnungId: e.wohnungId, art: e.art, von: e.von, bis: e.bis, erste: null);

  String _zeitraumtext({
    required int? wohnungId,
    required Abrechnungsart art,
    required DateTime? von,
    required DateTime? bis,
    required int? erste,
  }) {
    if (bis == null) return 'ohne Zeitraum';
    final mehrdeutig = staende.whereType<Nebenkostenabrechnung>().any(
          (s) =>
              s.wohnungId == wohnungId &&
              s.eckdaten.wirksameArt == art &&
              s.eckdaten.jahr == bis.year &&
              _erste[s.id] != erste,
        );
    return mehrdeutig && von != null ? zeitraumkurz(von, bis) : '${bis.year}';
  }

  /// Der Titel des Prüftermins [art] von [a]. Gibt es nur diese eine
  /// Abrechnung, bleibt er kurz.
  String prueftitel(Nebenkostenabrechnung a, Nebenkostenterminart art) {
    final beschluss = art == Nebenkostenterminart.beschlussPruefen;
    if (staende.length < 2) return beschluss ? titelBeschluss : titelEinwendungsfrist;
    return beschluss
        ? beschlusstitel(
            zeitraum: zeitraum(a),
            fassung: fassung(a),
            wohnung: wohnung(a.wohnungId),
          )
        : einwendungstitel(
            a.eckdaten.wirksameArt,
            zeitraum: zeitraum(a),
            fassung: fassung(a),
            wohnung: wohnung(a.wohnungId),
          );
  }
}

// ---- Fälligkeit ----

enum Faelligkeitsart {
  zuZahlenBis,

  /// Ohne Zahlungsziel ist der Zugang nur ein Anhalt.
  anhalt,
  guthabenSeit,
  lautBeschluss,
  lautVerwaltung,
  bezahlt,
  gutgeschrieben,
}

/// Der Tag zur Zahlung; der Aufrufer braucht keine Bedingung davor. Ohne Betrag
/// laut Abrechnung gibt es ihn nur, wenn die Zahlung eingetragen ist: Ob etwas
/// nur Nachgerechnetes noch offen ist, weiß die App nicht.
({Faelligkeitsart art, DateTime tag})? faelligkeit(Nebenkostenergebnis e) {
  final daten = e.eckdaten;
  final ergebnis = e.ergebnisAbrechnung;
  if (ergebnis == null || !istGueltigerBetrag(ergebnis) || centVon(ergebnis) == 0) return null;
  final guthaben = ergebnis > 0;
  ({Faelligkeitsart art, DateTime tag})? am(Faelligkeitsart art, DateTime? tag) =>
      tag == null ? null : (art: art, tag: nurDatum(tag));

  final beglichen =
      am(guthaben ? Faelligkeitsart.gutgeschrieben : Faelligkeitsart.bezahlt, daten.beglichenAm);
  if (beglichen != null || daten.ergebnisLautAbrechnung == null) return beglichen;
  return switch (daten.wohnform) {
    Wohnform.miete when guthaben => am(Faelligkeitsart.guthabenSeit, daten.erhaltenAm),
    Wohnform.miete => am(Faelligkeitsart.zuZahlenBis, daten.zahlungsziel) ??
        am(Faelligkeitsart.anhalt, daten.erhaltenAm),
    Wohnform.eigentumswohnung when daten.beschlussAm != null =>
      am(Faelligkeitsart.lautBeschluss, daten.faelligLautBeschluss) ??
          am(Faelligkeitsart.lautVerwaltung, daten.zahlungsziel),
    Wohnform.eigentumswohnung || Wohnform.eigenheim => null,
  };
}
