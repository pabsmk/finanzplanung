import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../parameter/parametersatz.dart';
import 'erklaerung.dart';
import 'erklaerungsschaetzung.dart';

// ---- Abgabepflicht ----

/// Bis zu diesem Betrag lösen Renteneinkünfte oder Lohnersatz neben dem Lohn
/// keine Abgabepflicht aus (§ 46 Abs. 2 Nr. 1 EStG). Beide Summen werden
/// getrennt geprüft.
const grenzeNebeneinkuenfte = 410.0;

/// Dieselbe Grenze für Texte, ohne Nachkommastellen und wie jeder Betrag mit
/// geschütztem Leerzeichen vor „€“. Als Konstante, weil [Pflichtgrund] sie braucht.
const _grenzeText = '${grenzeNebeneinkuenfte ~/ 1}\u00A0€';

/// Das erste Steuerjahr ohne Sonderfristen.
const ersteRegelfrist = 2025;

/// Was die App über die Abgabepflicht einer Erklärung weiß. Einen Beleg gegen
/// eine Pflicht gibt es nie – nur, dass sie keinen Grund erkennt.
enum Pflichtlage { pflicht, moeglich, keinGrund }

/// Gründe für eine Abgabepflicht in der Reihenfolge, in der sie dastehen.
enum Pflichtgrund {
  vonHand('von dir festgelegt', 'von dir festgelegt'),
  einzelveranlagung('vorsorglich, weil ihr getrennt abgebt', 'getrennte Abgabe'),
  nebeneinkuenfte('Renteneinkünfte über $_grenzeText neben dem Lohn', 'Renten neben dem Lohn'),
  lohnersatz('Lohnersatz über $_grenzeText neben dem Lohn', 'Lohnersatz'),
  steuerklassen('Steuerklasse V, VI oder IV mit Faktor', 'Steuerklassen'),
  mehrereArbeitgeber('mehrere Arbeitgeber gleichzeitig', 'mehrere Arbeitgeber'),
  freibetrag('Freibetrag beim Lohnsteuerabzug', 'Freibetrag'),
  ohneLohn('Einkünfte über dem Grundfreibetrag', 'Einkünfte ohne Lohn');

  const Pflichtgrund(this.text, this.kurz);

  /// Für Karte und Dialog.
  final String text;

  /// Für die Zeile eines Termins.
  final String kurz;
}

/// Warum die App eine Abgabepflicht nicht ausschließen kann.
enum Pruefgrund {
  steuerklasseFehlt,
  aktivrente,
  grundfreibetragVorlaeufig;

  /// Für Karte und Dialog. Kein Text nennt bisher das [steuerjahr]; mit Jahr
  /// und Beträgen steht der letzte Fall in [hinweisGrundfreibetrag].
  String text(int steuerjahr) => switch (this) {
        steuerklasseFehlt => 'Steuerklasse fehlt',
        aktivrente => 'nur steuerfreier Lohn aus der Aktivrente',
        grundfreibetragVorlaeufig => 'Einkünfte nahe am noch vorläufigen Grundfreibetrag',
      };
}

/// Ob die Abgabepflicht gerechnet oder von Hand festgelegt ist.
enum Pflichtwahl {
  berechnet(''),
  pflicht('pflicht'),
  freiwillig('freiwillig');

  const Pflichtwahl(this.text);

  /// So steht die Wahl in der Datenbank.
  final String text;

  /// Leeres und Unbekanntes heißt „wie berechnet“.
  static Pflichtwahl vonText(String? text) {
    for (final wahl in values) {
      if (wahl.text == text) return wahl;
    }
    return berechnet;
  }
}

/// Das Ergebnis der Prüfung einer Erklärung auf Abgabepflicht.
class Pflichtergebnis {
  const Pflichtergebnis({
    required this.lage,
    required this.gruende,
    required this.pruefgruende,
    required this.wahl,
    required this.steuerjahr,
  });

  final Pflichtlage lage;

  /// Alle zutreffenden Gründe in der Reihenfolge der Anzeige – auch dann, wenn
  /// die Abgabe von Hand auf „freiwillig“ steht.
  final List<Pflichtgrund> gruende;

  /// Was die App nicht entscheiden kann, unabhängig von der [lage].
  final List<Pruefgrund> pruefgruende;
  final Pflichtwahl wahl;
  final int steuerjahr;

  /// Die Lage in Worten.
  String get kurztext => switch (lage) {
        Pflichtlage.pflicht => 'Pflichtabgabe',
        Pflichtlage.moeglich => 'Abgabepflicht möglich – bitte prüfen',
        Pflichtlage.keinGrund when wahl == Pflichtwahl.freiwillig =>
          'freiwillig (von dir festgelegt)',
        Pflichtlage.keinGrund => 'Kein Pflichtgrund erkannt – Abgabe freiwillig',
      };

  /// Der erste Grund zur [lage]; `null`, wenn keiner sie trägt.
  String? get grundtext => switch (lage) {
        Pflichtlage.pflicht => gruende.first.text,
        Pflichtlage.moeglich => pruefgruende.first.text(steuerjahr),
        Pflichtlage.keinGrund => null,
      };

  /// Ob die Pflicht einen Termin auslöst. Die nur vorsorglich angenommene
  /// Pflicht bei getrennter Abgabe tut das erst, wenn im Jahr überhaupt Lohn,
  /// Rente oder Lohnersatz fließt.
  bool wirkt({required bool jahrHatEinkuenfte}) =>
      lage == Pflichtlage.pflicht &&
      (jahrHatEinkuenfte || gruende.any((g) => g != Pflichtgrund.einzelveranlagung));
}

/// Steuerklassen, die bei zwei Löhnen und gemeinsamer Erklärung zur Abgabe
/// verpflichten (§ 46 Abs. 2 Nr. 3a EStG).
const _klassenMitPflicht = {'V', 'VI', 'IV mit Faktor'};
const _steuerklassen = {'I', 'II', 'III', 'IV', ..._klassenMitPflicht};

/// Verglichen werden ganze Cent, sonst entschiede bei Gleichstand das Rauschen
/// der Summe: Monatsrenten von 50,02 € und 2.024,98 € ergeben im Jahr genau den
/// doppelten Grundfreibetrag, gerechnet aber einen Hauch mehr.
bool _ueber(double betrag, double grenze) => round(betrag, 2) > round(grenze, 2);

/// Prüft eine Erklärung auf Abgabepflicht mit den Angaben, die die App kennt.
///
/// Als Lohn zählt nur der steuerpflichtige Arbeitslohn, nicht der steuerfreie
/// Teil aus der Aktivrente. Kapitalerträge bleiben überall außen vor.
/// [grundfreibetragBeschlossen] ist nur gesetzt, wenn die Erklärung mit einem
/// vorläufigen Grundfreibetrag rechnet: der letzte beschlossene Wert.
Pflichtergebnis pruefePflicht(
  Erklaerungsschaetzung e, {
  Pflichtwahl wahl = Pflichtwahl.berechnet,
  double? grundfreibetragBeschlossen,
}) {
  final lohn = e.summe((p) => p.steuerpflichtigerLohn);
  final mitLohn = lohn > 0;
  final zweiLoehne =
      e.form == Steuerform.zusammen && e.personen.every((p) => p.steuerpflichtigerLohn > 0);
  final klassen = [for (final p in e.personen) p.angaben.steuerklasse];
  final klassenpflicht = zweiLoehne && klassen.any(_klassenMitPflicht.contains);

  // Bei getrennter Abgabe Verheirateter nennen die Regeln keine Freigrenze.
  final grundfreibetragZaehlt = !mitLohn && e.form != Steuerform.einzeln;
  final einkuenfte = e.summeEinkuenfte;
  final grundfreibetrag = e.parameter.wert('P_GFB');
  final ueberGrundfreibetrag =
      grundfreibetragZaehlt && _ueber(einkuenfte, grundfreibetrag * e.koepfe);

  final gruende = [
    if (wahl == Pflichtwahl.pflicht) Pflichtgrund.vonHand,
    if (e.form == Steuerform.einzeln) Pflichtgrund.einzelveranlagung,
    if (mitLohn && _ueber(e.summe((p) => p.einkuenfteRente), grenzeNebeneinkuenfte))
      Pflichtgrund.nebeneinkuenfte,
    if (mitLohn && _ueber(e.summe((p) => p.angaben.lohnersatz ?? 0), grenzeNebeneinkuenfte))
      Pflichtgrund.lohnersatz,
    if (klassenpflicht) Pflichtgrund.steuerklassen,
    if (e.personen.any((p) => p.angaben.mehrereArbeitgeber)) Pflichtgrund.mehrereArbeitgeber,
    if (e.personen.any((p) => p.angaben.freibetrag) &&
        _ueber(lohn, lohngrenzeFreibetrag(e.form, e.parameter)))
      Pflichtgrund.freibetrag,
    if (ueberGrundfreibetrag) Pflichtgrund.ohneLohn,
  ];
  final pruefgruende = [
    if (zweiLoehne && !klassenpflicht && !klassen.every(_steuerklassen.contains))
      Pruefgrund.steuerklasseFehlt,
    if (!mitLohn && e.personen.any((p) => p.aktivrente > 0)) Pruefgrund.aktivrente,
    if (grundfreibetragBeschlossen != null &&
        grundfreibetragZaehlt &&
        !ueberGrundfreibetrag &&
        _ueber(einkuenfte, grundfreibetragBeschlossen * e.koepfe))
      Pruefgrund.grundfreibetragVorlaeufig,
  ];
  return Pflichtergebnis(
    lage: wahl == Pflichtwahl.freiwillig
        ? Pflichtlage.keinGrund
        : gruende.isNotEmpty
            ? Pflichtlage.pflicht
            : pruefgruende.isNotEmpty
                ? Pflichtlage.moeglich
                : Pflichtlage.keinGrund,
    gruende: List.unmodifiable(gruende),
    pruefgruende: List.unmodifiable(pruefgruende),
    wahl: wahl,
    steuerjahr: e.schluessel.steuerjahr,
  );
}

/// Der Zusatz in Klammern hinter einem Termin der Steuererklärung.
String abgabezusatz(Pflichtergebnis p) => switch (p.lage) {
      Pflichtlage.pflicht => 'Pflichtabgabe – ${p.gruende.first.kurz}',
      Pflichtlage.moeglich => 'Abgabepflicht möglich',
      Pflichtlage.keinGrund => 'freiwillig',
    };

/// Arbeitslohn im Jahr, über dem ein Freibetrag beim Lohnsteuerabzug zur Abgabe
/// verpflichtet (§ 46 Abs. 2 Nr. 4 EStG). Für Ehegatten gilt der doppelte
/// Grundfreibetrag auch bei getrennter Abgabe.
double lohngrenzeFreibetrag(Steuerform form, Parametersatz p) {
  final koepfe = form == Steuerform.zusammen || form == Steuerform.einzeln ? 2 : 1;
  return p.wert('P_GFB') * koepfe + p.wert('P_ANPausch') + p.wert('P_SAPausch') * koepfe;
}

// ---- Fristen ----

/// Ostersonntag nach der gregorianischen Osterformel.
DateTime ostersonntag(int jahr) {
  final a = jahr % 19;
  final b = jahr ~/ 100;
  final c = jahr % 100;
  final d = b ~/ 4;
  final e = b % 4;
  final f = (b + 8) ~/ 25;
  final g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4;
  final k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;
  return datum(jahr, n ~/ 31, n % 31 + 1);
}

/// Die neun Feiertage, die in ganz Deutschland gelten. Regionale kennt die App
/// nicht; 24.12. und 31.12. sind keine Feiertage.
Set<DateTime> bundesweiteFeiertage(int jahr) {
  final ostern = ostersonntag(jahr);
  return {
    datum(jahr, 1, 1), // Neujahr
    plusTage(ostern, -2), // Karfreitag
    plusTage(ostern, 1), // Ostermontag
    datum(jahr, 5, 1), // 1. Mai
    plusTage(ostern, 39), // Christi Himmelfahrt
    plusTage(ostern, 50), // Pfingstmontag
    datum(jahr, 10, 3), // 3. Oktober
    datum(jahr, 12, 25), // 1. Weihnachtstag
    datum(jahr, 12, 26), // 2. Weihnachtstag
  };
}

/// Der [tag] selbst oder, wenn er auf ein Wochenende oder einen Feiertag fällt,
/// der nächste Werktag (§ 108 Abs. 3 AO).
DateTime naechsterWerktag(DateTime tag) {
  var t = nurDatum(tag);
  while (t.weekday >= DateTime.saturday || bundesweiteFeiertage(t.year).contains(t)) {
    t = plusTage(t, 1);
  }
  return t;
}

/// Letzter Tag für die Abgabe der Erklärung.
///
/// Eine [abweichend]e Frist – verlängert oder vom Finanzamt gesetzt – ersetzt
/// jede berechnete unverändert. Ist eine Pflicht nur möglich, gilt vorsichtig
/// die Frist der Pflichtabgabe. Die [beratung] wirkt nur bei (möglicher) Pflicht.
///
/// `null` bei (möglicher) Pflicht vor [ersteRegelfrist]: Damals galten
/// Sonderfristen, die die App nicht kennt.
DateTime? abgabefrist({
  required int steuerjahr,
  required Pflichtlage lage,
  bool beratung = false,
  DateTime? abweichend,
}) {
  if (abweichend != null) return nurDatum(abweichend);
  if (lage == Pflichtlage.keinGrund) return naechsterWerktag(datum(steuerjahr + 4, 12, 31));
  if (steuerjahr < ersteRegelfrist) return null;
  return naechsterWerktag(
    // Mit Beratung der letzte Tag im Februar des übernächsten Jahres.
    beratung ? plusTage(datum(steuerjahr + 2, 3, 1), -1) : datum(steuerjahr + 1, 7, 31),
  );
}

/// Ob eine Erklärung mit steuerlicher Beratung erstellt wird; [frueher], wenn das
/// aus einem früheren Steuerjahr übernommen ist.
typedef Beratungsergebnis = ({bool beratung, bool frueher});

/// Die geltende Beratung der Erklärung [schluessel]: ihre eigene Angabe, sonst
/// die letzte derselben Person aus einem früheren Steuerjahr, wie weit sie auch
/// zurückliegt, sonst „selbst“. Wer mit Beratung abgibt, reicht ein Jahr oft erst
/// ein, wenn das nächste schon offen ist – dessen Frist soll nicht so lange auf
/// den früheren Tag springen.
Beratungsergebnis geltendeBeratung(
  Erklaerungsschluessel schluessel,
  Iterable<({Erklaerungsschluessel schluessel, bool? beratung})> angaben,
) {
  int? jahr;
  var beratung = false;
  for (final (schluessel: s, beratung: angabe) in angaben) {
    if (angabe == null || s.person != schluessel.person) continue;
    if (s.steuerjahr > schluessel.steuerjahr) continue;
    if (jahr != null && s.steuerjahr < jahr) continue;
    jahr = s.steuerjahr;
    beratung = angabe;
  }
  return (beratung: beratung, frueher: jahr != null && jahr < schluessel.steuerjahr);
}

/// Um so viele Tage darf das Datum eines Bescheids höchstens in der Zukunft
/// liegen: Bescheide tragen oft ein späteres Datum als den Tag, an dem man sie
/// sieht.
const bescheidHoechstensTageVoraus = 7;

/// Der Tag, an dem der Bescheid als bekannt gegeben gilt: vier Tage nach seinem
/// Datum, am Wochenende oder Feiertag der nächste Werktag (§ 122 Abs. 2 AO).
/// [zugangAm] zählt nur, wenn der Bescheid später ankam.
DateTime bekanntgabe(DateTime bescheidVom, {DateTime? zugangAm}) {
  final berechnet = naechsterWerktag(plusTage(bescheidVom, 4));
  if (zugangAm == null) return berechnet;
  final zugang = nurDatum(zugangAm);
  return zugang.isAfter(berechnet) ? zugang : berechnet;
}

/// Letzter Tag für den Eingang eines Einspruchs: einen Monat nach der
/// [bekanntgabe] (§ 355 AO), am Wochenende oder Feiertag der nächste Werktag.
DateTime einspruchsende(DateTime bekanntgabe) => naechsterWerktag(edate(bekanntgabe, 1));

/// Bis wann eine Nachzahlung zu zahlen ist: der Tag aus dem Bescheid, sonst das
/// Ende der Einspruchsfrist. `null` bei einer Erstattung und bei 0 €.
DateTime? zahlungsfrist({
  required double ergebnis,
  required DateTime einspruchsende,
  DateTime? zahlbarBis,
}) =>
    ergebnis < 0 ? nurDatum(zahlbarBis ?? einspruchsende) : null;

/// Am Tag der Frist selbst ist sie noch nicht überschritten.
bool ueberschritten(DateTime frist, DateTime stichtag) =>
    nurDatum(stichtag).isAfter(nurDatum(frist));

// ---- Hinweise zu Pflicht und Frist ----

/// Klein unter der Karte der Erklärungen.
const hinweisKeinGrund = 'Die App prüft nur die Angaben, die sie kennt. Auch ohne erkannten '
    'Grund kann eine Abgabepflicht bestehen – im Zweifel gilt, was das Finanzamt sagt.';

/// Derselbe Vorbehalt in der Rückfrage zu „Keine Erklärung“.
const hinweisKeinGrundRueckfrage = 'Die App prüft nur die Angaben, die sie kennt. Auch ohne '
    'erkannten Grund kann eine Abgabepflicht bestehen, zum Beispiel weil das Finanzamt dich zur '
    'Abgabe auffordert.';

/// Zu [Pflichtgrund.einzelveranlagung].
const hinweisEinzelveranlagung = 'Gebt ihr als Ehegatten oder Lebenspartner getrennt ab, nennen '
    'die Regeln keine Freigrenze. Die App nimmt deshalb vorsichtshalber für beide eine Pflicht '
    'an.';

/// Zu [Pflichtgrund.nebeneinkuenfte].
const hinweisNebeneinkuenfte = 'Der Altersentlastungsbetrag (ab 64 Jahren) ist nicht '
    'eingerechnet. Knapp über $_grenzeText kann die Pflicht deshalb im Einzelfall entfallen.';

/// Ebenfalls zu [Pflichtgrund.nebeneinkuenfte]: Betriebsrenten mit
/// Lohnsteuerabzug unterscheidet die App nicht.
const hinweisBetriebsrente =
    'Geht von einer Betriebsrente Lohnsteuer ab, prüf die Pflicht selbst.';

/// Zu [Pflichtgrund.steuerklassen] und [Pruefgrund.steuerklasseFehlt].
const hinweisSteuerklassen =
    'Es genügt, wenn die Steuerklassen in einem einzigen Monat des Jahres so waren.';

/// Zu [Pflichtgrund.mehrereArbeitgeber].
const hinweisMehrereArbeitgeber =
    'Ob ein pauschal versteuerter Minijob mitzählt, prüft die App nicht.';

/// Zu [Pruefgrund.aktivrente].
const hinweisAktivrente = 'Ob ganz steuerfreier Lohn aus der Aktivrente hier mitzählt, kann die '
    'App nicht entscheiden.';

/// Zu [Pflichtgrund.ohneLohn], mit der Grenze, die für diese [form] gilt.
String hinweisOhneLohn(Steuerform form, Parametersatz p) =>
    'Verglichen wird die Summe der Einkünfte ohne Altersentlastungsbetrag. Knapp über der Grenze '
    'von ${euroGanz(p.wert('P_GFB') * form.koepfe)} kann die Pflicht deshalb im Einzelfall '
    'entfallen.';

/// Zu [Pruefgrund.grundfreibetragVorlaeufig], mit den Werten für eine Person.
String hinweisGrundfreibetrag({
  required int steuerjahr,
  required double vorlaeufig,
  required double beschlossen,
}) =>
    'Der Grundfreibetrag $steuerjahr ist noch nicht beschlossen. Die App rechnet mit '
    '${euroGanz(vorlaeufig)}; bis zu einem Beschluss gelten ${euroGanz(beschlossen)}.';

/// Die geltende Frist mit dem Vorbehalt regionaler Feiertage.
String fristhinweis(DateTime frist) =>
    'Frist: ${datumText(frist)}. Ist an diesem Tag bei dir ein regionaler Feiertag, kann sie '
    'einen Werktag später enden.';

/// Dasselbe für eine abweichende [frist], neben der [berechnet]en.
String abweichenderFristhinweis(DateTime frist, {required DateTime berechnet}) =>
    'Frist: ${datumText(frist)} (berechnet wäre ${datumText(berechnet)})';

/// Bei freiwilliger Abgabe.
const hinweisEingang = 'Bis dahin muss die Erklärung beim Finanzamt eingegangen sein.';

/// Auf der Karte eines Steuerjahres, für das die App noch keine Termine führt.
const hinweisOhneFrist = 'Für Steuerjahre vor $ersterSteuerjahrMitTerminen führt die App keine '
    'Frist. Den Bescheid kannst du nachtragen.';

/// Zur Wahl „Mit Beratung“.
const hinweisBeratung = 'Mit Beratung gilt bei Pflicht eine längere Frist – aber nur, wenn du die '
    'Beratung wirklich beauftragt hast. Das Finanzamt kann die Erklärung früher anfordern.';

/// Zum Feld „Abweichende Frist“.
const hinweisAbweichendeFrist = 'Eine abweichende Frist steht in einem Schreiben des Finanzamts. '
    'Eine Verlängerung gilt erst, wenn sie bewilligt ist.';

/// Überschrift, Liste und Schlusssatz neben der Wahl von Hand.
const ungepruefteGruendeTitel = 'Das prüft die App nicht';
const ungepruefteGruende = [
  'Das Finanzamt fordert dich zur Abgabe auf.',
  'Erstattete Kranken- oder Pflegebeiträge über $_grenzeText',
  'Festgestellter Verlustvortrag aus einem früheren Jahr',
  'Kapitalerträge ohne Steuerabzug, zum Beispiel von einer Bank im Ausland',
  'Du hast der Bank die Auskunft über deine Kirchenzugehörigkeit gesperrt, und sie hat '
      'Kapitalertragsteuer einbehalten.',
  'Auf der Lohnsteuerbescheinigung steht der Großbuchstabe S (Einmalzahlung nach einem '
      'Arbeitgeberwechsel).',
  'Eine Einmalzahlung wurde pauschal mit 20 % versteuert, weil sie nicht vom Arbeitgeber selbst '
      'kam.',
  'Ehe im selben Jahr beendet, und eine der beiden Personen hat wieder geheiratet',
  'Wohnsitz im Ausland mit Arbeitslohn aus Deutschland, oder ein Ehegatte im EU-Ausland zählt '
      'beim Lohnsteuerabzug mit',
  'Nicht gemeinsam veranlagte Eltern teilen Freibeträge für ein Kind anders als zur Hälfte auf.',
];
const ungepruefteGruendeSchluss =
    'Trifft etwas davon zu oder bist du unsicher, frag beim Finanzamt nach.';

// ---- Hinweise zu Bescheid und Zahlung ----

/// Das geschätzte Ende der Einspruchsfrist, vor und nach seinem Ablauf.
String einspruchshinweis(DateTime einspruchsende, {required DateTime stichtag}) =>
    ueberschritten(einspruchsende, stichtag)
        ? 'Die Einspruchsfrist ist voraussichtlich seit dem ${datumText(einspruchsende)} vorbei – '
            'maßgeblich ist die Rechtsbehelfsbelehrung deines Bescheids.'
        : 'Einspruch voraussichtlich bis ${datumText(einspruchsende)} – maßgeblich ist die '
            'Rechtsbehelfsbelehrung deines Bescheids. Der Einspruch muss an diesem Tag beim '
            'Finanzamt sein.';

/// Zu einer Abgabe ohne festgehaltene Schätzung, solange nur der Termin in der
/// Terminliste abgehakt ist.
const hinweisAbgehaktOhneSchaetzung = 'Beim Abhaken wurde keine Schätzung festgehalten.';

/// Ebenso zu einer eingetragenen Abgabe, etwa für eine Erklärung, die nicht zählt.
const hinweisAbgabeOhneSchaetzung = 'Zu dieser Erklärung ist keine Schätzung festgehalten.';

/// Am Termin zum Prüfen des Bescheids, der das Datum schon trägt.
const hinweisEinspruchsfrist = 'Geschätzt aus dem Bescheiddatum. Maßgeblich ist die '
    'Rechtsbehelfsbelehrung im Bescheid. Ein Einspruch muss an diesem Tag beim Finanzamt sein.';

/// Klein unter der Karte, sobald ein Bescheid eingetragen ist.
const hinweisEinspruchGeschaetzt =
    'Einspruchsfrist geschätzt – maßgeblich sind die Angaben in deinem Bescheid.';

/// Unter dem Feld „Angekommen am“, mit dem berechneten Tag der Bekanntgabe.
String zugangshinweis(DateTime bescheidVom) =>
    'leer = ${datumText(bekanntgabe(bescheidVom))}; nur ausfüllen, wenn er später ankam';

/// Ebenda, wenn der eingetragene Tag vor dem berechneten liegt.
const hinweisZugangFrueher = 'Früher als berechnet – die Frist bleibt gleich.';

/// Zu einem Bescheiddatum nach heute, aber höchstens
/// [bescheidHoechstensTageVoraus] Tage danach.
const hinweisBescheidZukunft = 'Das Datum liegt in der Zukunft. Bitte prüfe es am Bescheid.';

/// Zu einem noch späteren Bescheiddatum; damit lässt sich nicht speichern.
const fehlerBescheidZukunft =
    'Das Datum liegt mehr als $bescheidHoechstensTageVoraus Tage in der Zukunft';

/// Bei elektronischer Bekanntgabe zählt die Bereitstellung, nicht der Abruf.
const hinweisElektronischerBescheid = 'Kam der Bescheid elektronisch, trag bei „Bescheid vom“ den '
    'Tag ein, an dem er bereitgestellt wurde – nicht den Tag, an dem du ihn geöffnet hast – und '
    'lass „Angekommen am“ leer.';

/// Zur Nachzahlung.
const hinweisZahlungstag = 'Im Bescheid steht der genaue Zahlungstag; er geht vor.';
const hinweisZahlungTrotzEinspruch = 'Auch wenn du Einspruch einlegst, musst du zunächst zahlen, '
    'außer das Finanzamt setzt die Zahlung auf Antrag aus.';
