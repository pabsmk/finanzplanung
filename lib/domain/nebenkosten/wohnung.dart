import '../../core/excel/datum.dart';
import '../../core/format.dart';
import 'nebenkostenbegriffe.dart';
import 'quote.dart';

/// So nah müssen zwei Anteile beieinanderliegen, um als gleich zu gelten.
const _genauigkeit = 1e-9;

bool _gleicherAnteil(double? a, double? b) =>
    a == null || b == null ? a == b : (a - b).abs() < _genauigkeit;

/// Eine Wohnung oder ein Haus, wozu Zähler und Abrechnungen gehören.
class Wohnung {
  const Wohnung({
    required this.id,
    required this.name,
    this.nutzung = Wohnform.miete,
    this.wohnflaeche,
    this.personen,
    this.quote,
    this.meaEigen,
    this.meaGesamt,
    this.selbstBewohnt = true,
    this.hauptsaechlich = false,
    this.pauschale = false,
    this.eingezogenAm,
    this.beendetAm,
    this.position = 0,
  });

  final int id;
  final String name;
  final Wohnform nutzung;

  /// Quadratmeter; `null`: nicht angegeben.
  final double? wohnflaeche;

  /// Alle Personen in der Wohnung; `null`: nicht angegeben.
  final int? personen;

  /// Anteil des Haushalts am Eigentum, über 0 bis 1; `null`: gehört ganz dem
  /// Haushalt. Gerechnet wird mit [wirksameQuote].
  final double? quote;

  /// Eigene und alle Miteigentumsanteile, Vorschlag für neue Abrechnungen.
  final double? meaEigen;
  final double? meaGesamt;

  /// Ob der Haushalt selbst darin wohnt.
  final bool selbstBewohnt;

  /// Das gespeicherte Merkmal. Welche Wohnung wirklich als hauptsächlich
  /// bewohnt gilt, sagt [hauptsaechlicheWohnung].
  final bool hauptsaechlich;

  /// Miete mit Pauschale statt Vorauszahlung mit Abrechnung.
  final bool pauschale;

  final DateTime? eingezogenAm;

  /// Letzter Tag; `null`: läuft.
  final DateTime? beendetAm;
  final int position;

  /// „Haus“ oder „Wohnung“.
  String get gattung => nutzung == Wohnform.eigenheim ? 'Haus' : 'Wohnung';

  bool get istGemietet => nutzung == Wohnform.miete;

  /// Die Quote, mit der gerechnet wird; `null`: ganz. Ein Anteil gehört zum
  /// Eigentum, an einer gemieteten Wohnung zählt er nie.
  double? get wirksameQuote => istGemietet ? null : geltendeQuote(quote);

  /// Ob ein letzter Tag eingetragen ist. Danach richten sich Anzeige und
  /// Auswahl; nach Zeiträumen fragt [laeuftAm].
  bool get istBeendet => beendetAm != null;

  /// Am letzten Tag läuft sie noch.
  bool laeuftAm(DateTime tag) => beendetAm == null || !tag.isAfter(beendetAm!);
}

/// Was der Dialog speichert; ohne id, Position und letzten Tag.
class Wohnungseingabe {
  const Wohnungseingabe({
    required this.name,
    required this.nutzung,
    this.wohnflaeche,
    this.personen,
    this.quote,
    this.meaEigen,
    this.meaGesamt,
    this.selbstBewohnt = true,
    this.hauptsaechlich = false,
    this.pauschale = false,
    this.eingezogenAm,
  });

  final String name;
  final Wohnform nutzung;
  final double? wohnflaeche;
  final int? personen;
  final double? quote;
  final double? meaEigen;
  final double? meaGesamt;
  final bool selbstBewohnt;
  final bool hauptsaechlich;
  final bool pauschale;
  final DateTime? eingezogenAm;

  /// Name ohne Rand, Tage ohne Uhrzeit, und leer, was zur Nutzung nicht
  /// passt; q = 1 wird leer, ohne „selbst“ kein „hauptsächlich“.
  ///
  /// Ungültiges bleibt stehen, damit [wohnungsfehler] es nennen kann.
  Wohnungseingabe bereinigt() {
    final mitAnteilen = nutzung == Wohnform.eigentumswohnung;
    final einzug = eingezogenAm;
    return Wohnungseingabe(
      name: name.trim(),
      nutzung: nutzung,
      wohnflaeche: wohnflaeche,
      personen: personen,
      quote: !nutzung.istEigentum || _gleicherAnteil(quote, 1) ? null : quote,
      meaEigen: mitAnteilen ? meaEigen : null,
      meaGesamt: mitAnteilen ? meaGesamt : null,
      selbstBewohnt: selbstBewohnt,
      hauptsaechlich: selbstBewohnt && hauptsaechlich,
      pauschale: nutzung == Wohnform.miete && pauschale,
      eingezogenAm: einzug == null ? null : nurDatum(einzug),
    );
  }
}

bool _ueberNull(double wert) => wert > 0 && wert.isFinite;

/// Der Grund, aus dem [angaben] nicht gespeichert werden können; `null`:
/// gültig. Den doppelten Namen prüft [nameVergeben].
String? wohnungsfehler(Wohnungseingabe angaben, {DateTime? beendetAm}) {
  final Wohnungseingabe(:wohnflaeche, :personen, :quote, :meaEigen, :meaGesamt, :eingezogenAm) =
      angaben;
  if (angaben.name.trim().isEmpty) return 'Der Name fehlt.';
  if (wohnflaeche != null && !_ueberNull(wohnflaeche)) {
    return 'Die Wohnfläche muss größer als 0 sein.';
  }
  if (personen != null && personen < 1) return 'Personen im Haushalt: ganze Zahl ab 1.';
  if (quote != null && !(quote > 0 && quote <= 1)) {
    return 'Der Anteil muss größer als 0 und höchstens das Ganze sein.';
  }
  if ((meaEigen != null || meaGesamt != null) && !_gueltigeAnteile(meaEigen, meaGesamt)) {
    return 'Zu den Miteigentumsanteilen gehören zwei Werte über 0, der eigene höchstens so groß '
        'wie der gesamte.';
  }
  if (beendetAm != null &&
      eingezogenAm != null &&
      nurDatum(eingezogenAm).isAfter(nurDatum(beendetAm))) {
    return 'Der Einzug liegt nach dem letzten Tag.';
  }
  return null;
}

bool _gueltigeAnteile(double? eigen, double? gesamt) =>
    eigen != null &&
    gesamt != null &&
    _ueberNull(eigen) &&
    _ueberNull(gesamt) &&
    eigen <= gesamt;

String _verglichen(String name) => name.trim().toLowerCase();

/// Die andere Wohnung mit diesem Namen, auch eine beendete; verglichen wird
/// ohne Rand und ohne Groß- und Kleinschreibung. [ausser] ist die eigene id.
Wohnung? nameVergeben(String name, Iterable<Wohnung> alle, {int? ausser}) => alle
    .where((w) => w.id != ausser && _verglichen(w.name) == _verglichen(name))
    .firstOrNull;

/// „Haus“ oder „Wohnung“; ist der Name vergeben, mit der nächsten freien Zahl.
String namensvorschlag(Wohnform nutzung, Iterable<String> vergeben) {
  final belegt = {for (final n in vergeben) _verglichen(n)};
  final name = nutzung == Wohnform.eigenheim ? 'Haus' : 'Wohnung';
  if (!belegt.contains(_verglichen(name))) return name;
  var n = 2;
  while (belegt.contains(_verglichen('$name $n'))) {
    n++;
  }
  return '$name $n';
}

/// Nach Position, dann id.
List<Wohnung> wohnungenGeordnet(Iterable<Wohnung> wohnungen) => wohnungen.toList()
  ..sort((a, b) {
    final nachPosition = a.position.compareTo(b.position);
    return nachPosition != 0 ? nachPosition : a.id.compareTo(b.id);
  });

/// Die hauptsächlich bewohnte Wohnung. Nur eine laufende, selbst bewohnte kann
/// es sein; tragen in einer Datei mehrere das Merkmal, gilt die erste.
Wohnung? hauptsaechlicheWohnung(Iterable<Wohnung> wohnungen) => wohnungenGeordnet(wohnungen)
    .where((w) => w.hauptsaechlich && w.selbstBewohnt && !w.istBeendet)
    .firstOrNull;

/// „Gemietet · 78,5 m² · 2 Personen“; mit Quote „Eigentumswohnung · ½ · 64 m²“.
String wohnungszeile(Wohnung wohnung) => [
      wohnung.nutzung.nutzung,
      if (wohnung.wirksameQuote case final q?) quotentext(q),
      if (wohnung.wohnflaeche case final f?) '${zahlKurz(f)} m²',
      if (wohnung.personen case final p?) p == 1 ? '1 Person' : '$p Personen',
    ].join(' · ');

/// Was sich für Abrechnungen ändert; `null` heißt „nicht geändert“.
class Wohnungsaenderung {
  const Wohnungsaenderung({
    this.nutzung,
    this.wohnflaeche,
    this.personen,
    this.quote,
    this.anteile,
  });

  final Wohnform? nutzung;
  final double? wohnflaeche;
  final int? personen;

  /// Mit `wert: null` gehört die Wohnung jetzt ganz dem Haushalt.
  final ({double? wert})? quote;
  final ({double eigen, double gesamt})? anteile;

  bool get leer =>
      nutzung == null &&
      wohnflaeche == null &&
      personen == null &&
      quote == null &&
      anteile == null;

  /// Ob die Abrechnung danach andere Angaben hätte. Den Anteil übergeht sie, wenn
  /// die Abrechnung danach „Gemietet“ ist.
  bool aendert(Abrechnungsangaben abrechnung) {
    final danach = nutzung ?? abrechnung.nutzung;
    return danach != abrechnung.nutzung ||
        _andereFlaeche(abrechnung) ||
        _anderePersonen(abrechnung) ||
        (danach.istEigentum &&
            quote != null &&
            !_gleicherAnteil(quote!.wert, abrechnung.quote)) ||
        (anteile != null &&
            (anteile!.eigen != abrechnung.meaEigen || anteile!.gesamt != abrechnung.meaGesamt));
  }

  bool _andereFlaeche(Abrechnungsangaben a) => wohnflaeche != null && wohnflaeche != a.wohnflaeche;

  bool _anderePersonen(Abrechnungsangaben a) => personen != null && personen != a.personen;
}

/// Was sich von [alt] zu [neu] für Abrechnungen ändert. Geleerte Fläche,
/// Personen oder Miteigentumsanteile sind keine Änderung: Eine Abrechnung
/// behält, womit sie gerechnet hat.
Wohnungsaenderung wohnungsaenderung(Wohnung alt, Wohnungseingabe neu) {
  final n = neu.bereinigt();
  final Wohnungseingabe(:wohnflaeche, :personen, :meaEigen, :meaGesamt) = n;
  return Wohnungsaenderung(
    nutzung: n.nutzung == alt.nutzung ? null : n.nutzung,
    wohnflaeche: wohnflaeche == alt.wohnflaeche ? null : wohnflaeche,
    personen: personen == alt.personen ? null : personen,
    quote: _gleicherAnteil(n.quote, alt.quote) ? null : (wert: n.quote),
    anteile: meaEigen == null ||
            meaGesamt == null ||
            (meaEigen == alt.meaEigen && meaGesamt == alt.meaGesamt)
        ? null
        : (eigen: meaEigen, gesamt: meaGesamt),
  );
}

/// Der Grund, aus dem [abrechnung] die Änderung nicht übernehmen kann, weil ihre
/// Angaben zum ganzen Haus dazu nicht passen; `null`: Sie passt.
///
/// Sonst käme mehr als das Ganze heraus: 240,00 € nach Personen wären bei vier
/// von drei Personen 320,00 €. Ein eigenes Haus zählt jede Position voll und
/// kennt die Angaben zum ganzen Haus nicht.
String? uebernahmehindernis(
  Abrechnungsangaben abrechnung,
  Wohnungsaenderung aenderung, {
  bool mitName = false,
}) {
  final danach = aenderung.nutzung ?? abrechnung.nutzung;
  if (danach == Wohnform.eigenheim) return null;
  final wechselt = abrechnung.nutzung == Wohnform.eigenheim;
  final wo = mitName ? 'In „${abrechnung.bezeichnung}“' : 'In der Abrechnung';
  const rest = 'Ändere zuerst dort die Angaben.';

  final personenHaus = abrechnung.personenHaus;
  if ((wechselt || aenderung._anderePersonen(abrechnung)) &&
      (aenderung.personen ?? abrechnung.personen) > personenHaus) {
    return personenHaus == 1
        ? '$wo steht 1 Person im Haus. $rest'
        : '$wo stehen $personenHaus Personen im Haus. $rest';
  }
  final flaecheHaus = abrechnung.wohnflaecheHaus;
  if (flaecheHaus > 0 &&
      (wechselt || aenderung._andereFlaeche(abrechnung)) &&
      (aenderung.wohnflaeche ?? abrechnung.wohnflaeche) > flaecheHaus) {
    return '$wo stehen ${zahlKurz(flaecheHaus)} m² für das ganze Haus. $rest';
  }
  return null;
}

/// Was die Wohnung von einer ihrer zählenden Abrechnungen wissen muss.
typedef Abrechnungsangaben = ({
  int id,
  Wohnform nutzung,
  double wohnflaeche,
  double wohnflaecheHaus,
  int personen,
  int personenHaus,
  double? quote,
  double? meaEigen,
  double? meaGesamt,
  DateTime? bis,
  String bezeichnung,
  bool festgehalten35a,
  bool offene35a,
});

/// Die Abrechnungen mit dem spätesten Ende. Es können mehrere sein: getrennte
/// Betriebs- und Heizkosten desselben Jahres sollen nicht mit verschiedenen
/// Angaben rechnen. Hat keine ein Ende, ist es die zuletzt angelegte.
List<Abrechnungsangaben> juengsteAbrechnungen(Iterable<Abrechnungsangaben> zaehlende) {
  DateTime? spaetestes;
  Abrechnungsangaben? zuletzt;
  for (final a in zaehlende) {
    if (a.bis case final bis? when spaetestes == null || bis.isAfter(spaetestes)) {
      spaetestes = bis;
    }
    if (zuletzt == null || a.id > zuletzt.id) zuletzt = a;
  }
  if (spaetestes == null) return [?zuletzt];
  return [
    for (final a in zaehlende)
      if (a.bis == spaetestes) a,
  ];
}
