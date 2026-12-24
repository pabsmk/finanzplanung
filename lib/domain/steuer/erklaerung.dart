import '../../core/excel/runden.dart';
import 'steuerbelege.dart';

/// Ab diesem Steuerjahr führt die App Abgabefristen, Termine und offene
/// Erklärungen.
const ersterSteuerjahrMitTerminen = 2026;

/// Wie ein Haushalt für ein Steuerjahr seine Steuererklärung abgibt.
enum Steuerform {
  /// Verheiratet oder verpartnert, eine gemeinsame Erklärung.
  zusammen('zusammen'),

  /// Verheiratet oder verpartnert, jede Person mit eigener Erklärung.
  einzeln('einzeln'),

  /// Nicht verheiratet, jede Person mit eigener Erklärung.
  unverheiratet('unverheiratet'),

  /// Eine Person, eine Erklärung.
  allein('allein');

  const Steuerform(this.text);

  /// So steht die Form in der Datenbank.
  final String text;

  /// `null` bei einem leeren oder unbekannten Text.
  static Steuerform? vonText(String? text) {
    for (final form in values) {
      if (form.text == text) return form;
    }
    return null;
  }

  bool get zweiErklaerungen => this == einzeln || this == unverheiratet;

  /// Personen je Erklärung: zwei nur bei der gemeinsamen.
  int get koepfe => this == zusammen ? 2 : 1;

  /// Zu wem die Erklärungen des Jahres gehören. Eine einzige Erklärung heißt
  /// immer „Gemeinsam“, auch bei einer Person im Haushalt.
  List<Belegperson> get erklaerungspersonen => zweiErklaerungen
      ? const [Belegperson.person1, Belegperson.person2]
      : const [Belegperson.gemeinsam];

  /// Wessen Angaben in die [erklaerung] eingehen; leer, wenn es sie bei dieser
  /// Form nicht gibt.
  List<Belegperson> rechnendeFuer(Belegperson erklaerung) {
    if (!erklaerungspersonen.contains(erklaerung)) return const [];
    return switch (this) {
      zusammen => const [Belegperson.person1, Belegperson.person2],
      allein => const [Belegperson.person1],
      einzeln || unverheiratet => [erklaerung],
    };
  }
}

/// Die Form eines Jahres; [angenommen], wenn sie niemand gewählt hat.
typedef Formergebnis = ({Steuerform form, bool angenommen});

/// Die Form eines Steuerjahres: zuerst die für das Jahr festgehaltene, dann
/// die Einstellungen, sonst eine Annahme danach, ob es eine zweite Person gibt.
Formergebnis steuerformFuer({
  required String? festgehalten,
  required bool zusammenveranlagung,
  required String haushaltsform,
  required bool person2Benutzt,
}) {
  final ausJahr = Steuerform.vonText(festgehalten);
  if (ausJahr != null) return (form: ausJahr, angenommen: false);
  if (zusammenveranlagung) return (form: Steuerform.zusammen, angenommen: false);
  final gewaehlt = Steuerform.vonText(haushaltsform);
  // „zusammen“ widerspricht hier der Einstellung darüber und zählt als leer.
  if (gewaehlt != null && gewaehlt != Steuerform.zusammen) {
    return (form: gewaehlt, angenommen: false);
  }
  return (
    form: person2Benutzt ? Steuerform.unverheiratet : Steuerform.allein,
    angenommen: true,
  );
}

/// Ob es im Haushalt eine zweite Person gibt: Sie hat einen eigenen Namen, ein
/// Geburtsdatum oder im betrachteten Jahr irgendeine Angabe.
bool person2Benutzt({
  required String name,
  required DateTime? geburtsdatum,
  required bool hatIrgendeineAngabe,
}) =>
    name.trim() != Belegperson.person2.bezeichnung || geburtsdatum != null || hatIrgendeineAngabe;

/// Die Person zu einem gespeicherten Text. Anders als bei [Belegperson.von]
/// ergibt Unbekanntes `null` und nicht „Gemeinsam“.
Belegperson? personAusText(String text) {
  for (final person in Belegperson.values) {
    if (person.bezeichnung == text) return person;
  }
  return null;
}

/// Eine Steuererklärung: ihr Jahr und zu wem sie gehört.
typedef Erklaerungsschluessel = ({int steuerjahr, Belegperson person});

/// Kennung für Termine: „2026“ für die einzige Erklärung des Jahres,
/// „2026/1“ und „2026/2“ für die beiden Personen.
String erklaerungskennung(Erklaerungsschluessel s) => switch (s.person) {
      Belegperson.gemeinsam => '${s.steuerjahr}',
      Belegperson.person1 => '${s.steuerjahr}/1',
      Belegperson.person2 => '${s.steuerjahr}/2',
    };

final _kennungsmuster = RegExp(r'^(\d{4})(?:/([12]))?$');

/// Umkehrung von [erklaerungskennung]; `null` bei allem anderen.
Erklaerungsschluessel? erklaerungAusKennung(String kennung) {
  final treffer = _kennungsmuster.firstMatch(kennung);
  if (treffer == null) return null;
  return (
    steuerjahr: int.parse(treffer[1]!),
    person: switch (treffer[2]) {
      '1' => Belegperson.person1,
      '2' => Belegperson.person2,
      _ => Belegperson.gemeinsam,
    },
  );
}

/// „Steuererklärung 2026“, bei zwei Erklärungen mit dem Anzeigenamen der
/// Person: „Steuererklärung 2026 – Petra“.
String erklaerungstitel(Erklaerungsschluessel s, {required String name}) {
  final titel = 'Steuererklärung ${s.steuerjahr}';
  return s.person == Belegperson.gemeinsam ? titel : '$titel – $name';
}

/// Wie weit eine Erklärung ist.
enum Erklaerungsstand { offen, abgegeben, keineErklaerung, bescheid }

/// Woher der Stand einer Erklärung stammt: aus ihrer eigenen Zeile, aus dem
/// Jahresabschluss oder aus dem früheren Häkchen am Termin.
enum Standquelle { keine, erklaerung, archiv, alterHaken }

/// Die Tage, aus denen sich der Stand einer gespeicherten Erklärung ergibt.
class Erklaerungsdaten {
  const Erklaerungsdaten({
    required this.person,
    this.abgegebenAm,
    this.keineErklaerungAm,
    this.bescheidVom,
  });

  final Belegperson person;
  final DateTime? abgegebenAm;

  /// Tag, an dem festgelegt wurde, dass es keine Erklärung gibt.
  final DateTime? keineErklaerungAm;
  final DateTime? bescheidVom;

  /// `null`, solange die Zeile nur Beiwerk wie Beratung, Notiz oder eine
  /// abweichende Frist enthält.
  Erklaerungsstand? get eigenerStand => bescheidVom != null
      ? Erklaerungsstand.bescheid
      : keineErklaerungAm != null
          ? Erklaerungsstand.keineErklaerung
          : abgegebenAm != null
              ? Erklaerungsstand.abgegeben
              : null;
}

/// Steuerergebnis und Kennzeichen „vorläufig“ eines abgeschlossenen Jahres,
/// unverändert wie gespeichert – leer heißt „unbekannt“.
typedef Archivsteuer = ({double? ergebnis, bool? vorlaeufig});

/// Stand einer Erklärung, seine Quelle und der Tag, soweit bekannt.
typedef Standergebnis = ({Erklaerungsstand stand, Standquelle quelle, DateTime? am});

/// Der Stand der Erklärung von [person]: zuerst aus ihrer eigenen Zeile, dann
/// aus dem Jahresabschluss, zuletzt aus dem früheren Häkchen.
///
/// Das Häkchen gilt für alle Erklärungen des Jahres, aber nur solange keine
/// Zeile des Jahres einen Stand hat.
Standergebnis standVon(
  Belegperson person, {
  required Iterable<Erklaerungsdaten> zeilenDesJahres,
  required Archivsteuer? archiv,
  required DateTime? alterHaken,
}) {
  for (final zeile in zeilenDesJahres) {
    final stand = zeile.eigenerStand;
    if (zeile.person != person || stand == null) continue;
    return (
      stand: stand,
      quelle: Standquelle.erklaerung,
      am: switch (stand) {
        Erklaerungsstand.bescheid => zeile.bescheidVom,
        Erklaerungsstand.keineErklaerung => zeile.keineErklaerungAm,
        Erklaerungsstand.abgegeben => zeile.abgegebenAm,
        Erklaerungsstand.offen => null,
      },
    );
  }
  if (archiv != null) {
    if (archiv.ergebnis != null && archiv.vorlaeufig != true) {
      return (stand: Erklaerungsstand.bescheid, quelle: Standquelle.archiv, am: null);
    }
    // Ohne Betrag sagt erst das ausdrückliche „nicht vorläufig“ etwas aus.
    if (archiv.ergebnis == null && archiv.vorlaeufig == false) {
      return (stand: Erklaerungsstand.keineErklaerung, quelle: Standquelle.archiv, am: null);
    }
  }
  if (alterHaken != null && zeilenDesJahres.every((z) => z.eigenerStand == null)) {
    return (stand: Erklaerungsstand.abgegeben, quelle: Standquelle.alterHaken, am: alterHaken);
  }
  return (stand: Erklaerungsstand.offen, quelle: Standquelle.keine, am: null);
}

/// Zeilen mit einem Stand, zu denen es bei dieser [form] keine Erklärung gibt.
List<Erklaerungsdaten> unpassendeStaende(
  Steuerform form,
  Iterable<Erklaerungsdaten> zeilenDesJahres,
) =>
    [
      for (final z in zeilenDesJahres)
        if (z.eigenerStand != null && !form.erklaerungspersonen.contains(z.person)) z,
    ];

/// Ob für das Jahr mit dieser Erklärung zu rechnen ist: Sie zählt in der
/// Schätzung, hat schon einen Stand, oder eine Abgabepflicht wirkt.
bool erscheint({
  required bool zaehlt,
  required Erklaerungsstand stand,
  required bool pflichtWirkt,
}) =>
    zaehlt || stand != Erklaerungsstand.offen || pflichtWirkt;

/// Ob die Erklärung noch zu erledigen ist und Termine bekommt.
bool istOffen({
  required int steuerjahr,
  required Erklaerungsstand stand,
  required bool hatLohnOderRente,
  required bool pflichtWirkt,
  required bool pflichtMoeglich,
}) =>
    steuerjahr >= ersterSteuerjahrMitTerminen &&
    stand == Erklaerungsstand.offen &&
    (hatLohnOderRente || pflichtWirkt || pflichtMoeglich);

/// Was von einer Erklärung zu erwarten ist – Erstattung (+), Nachzahlung (–):
/// der [bescheid], sonst die bei der Abgabe [festgehalten]e Schätzung, sonst
/// die [laufend]e. Eine Erklärung, die nicht zählt, trägt ohne Bescheid und
/// ohne festgehaltene Schätzung nichts bei.
///
/// `null` bei einem Bescheid aus dem Jahresabschluss: Er kennt nur den Betrag
/// des ganzen Jahres.
double? erwartetesErgebnis({
  required Standergebnis stand,
  required bool zaehlt,
  required double laufend,
  double? festgehalten,
  double? bescheid,
}) {
  final geschaetzt = zaehlt ? laufend : 0.0;
  switch (stand.stand) {
    case Erklaerungsstand.bescheid:
      if (stand.quelle == Standquelle.archiv) return null;
      if (bescheid == null) {
        throw ArgumentError.notNull('bescheid');
      }
      return bescheid;
    case Erklaerungsstand.keineErklaerung:
      return 0;
    case Erklaerungsstand.abgegeben:
      return festgehalten ?? geschaetzt;
    case Erklaerungsstand.offen:
      return geschaetzt;
  }
}

/// Das erwartete Ergebnis des Jahres aus den [teile]n seiner Erklärungen. Ein
/// einzelner Teil gilt unverändert, mehrere werden je auf den Cent gerundet
/// und addiert.
///
/// Der [archivbetrag] gilt allein; er gehört dazu, sobald eine Erklärung ihren
/// Bescheid aus dem Jahresabschluss hat.
double jahresergebnis(List<double?> teile, {double? archivbetrag}) {
  if (archivbetrag != null) return archivbetrag;
  if (teile.contains(null)) {
    throw ArgumentError.value(teile, 'teile', 'Ohne Archivbetrag fehlt ein Teil');
  }
  final betraege = teile.nonNulls;
  if (betraege.length == 1) return betraege.single;
  return summeAufCent(betraege);
}

/// Summe der je auf den Cent gerundeten [betraege], selbst wieder ein glatter
/// Centbetrag.
double summeAufCent(Iterable<double> betraege) =>
    round(betraege.fold(0, (summe, betrag) => summe + round(betrag, 2)), 2);
