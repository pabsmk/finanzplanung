import '../../core/excel/datum.dart';

/// Eine gespeicherte Abrechnung, so wie die Vorschläge sie brauchen.
typedef AbrechnungVorlage = ({
  int id,
  String name,
  DateTime? faelligAm,
  double betrag,
  String quelle,
  bool beruecksichtigen,
});

/// Eine Abrechnung des abgeschlossenen Jahres, vorgeschlagen für das Jahr danach.
class Abrechnungsvorschlag {
  const Abrechnungsvorschlag({
    required this.vorlage,
    required this.neuerName,
    required this.neuesDatum,
    required this.schonEingetragen,
  });

  final AbrechnungVorlage vorlage;

  /// Der Name mit vorgerückten Jahreszahlen, siehe [nameFuersFolgejahr].
  final String neuerName;

  /// Derselbe Tag ein Jahr später; aus dem 29.02. wird der 28.02.
  final DateTime neuesDatum;

  /// Im Folgejahr steht schon eine Abrechnung mit dem neuen Namen.
  final bool schonEingetragen;

  /// Angekreuzt ist zu Beginn, was noch fehlt und im Plan zählt. Eine Vorlage,
  /// die bewusst nicht im Plan steht, kreuzt der Nutzer selbst an.
  bool get vorausgewaehlt => !schonEingetragen && vorlage.beruecksichtigen;
}

/// Vorschläge aus den Abrechnungen mit Fälligkeit in [jahr] für [jahr] + 1, nach
/// neuem Datum, dann id.
///
/// Gleich ist eine Abrechnung des Folgejahres, deren Name ohne Leerzeichen am
/// Rand und ohne Groß- und Kleinschreibung dem neuen Namen gleicht. Gibt es n
/// Vorlagen und m solche Abrechnungen eines Namens, gelten die ersten
/// min(n, m) Vorlagen als schon eingetragen.
///
/// Die Nummern in [ohne] dienen nicht als Vorlage – etwa Posten zu einem
/// Steuerbescheid, die sich nicht jährlich wiederholen. Im Folgejahr zählen sie
/// trotzdem als schon eingetragen.
List<Abrechnungsvorschlag> abrechnungsvorschlaege(
  Iterable<AbrechnungVorlage> alle,
  int jahr, {
  Set<int> ohne = const {},
}) {
  String schluessel(String name) => name.trim().toLowerCase();

  // Ohne Fälligkeit zählt eine Abrechnung nie im Plan und hat keinen Tag, der
  // sich verschieben ließe.
  final vorlagen = [
    for (final a in alle)
      if (a.faelligAm case final faellig? when faellig.year == jahr && !ohne.contains(a.id))
        (vorlage: a, neuesDatum: edate(faellig, 12), neuerName: nameFuersFolgejahr(a.name, jahr)),
  ]..sort((a, b) {
      final nachDatum = a.neuesDatum.compareTo(b.neuesDatum);
      return nachDatum != 0 ? nachDatum : a.vorlage.id.compareTo(b.vorlage.id);
    });

  final eingetragen = <String, int>{};
  for (final a in alle) {
    if (a.faelligAm?.year == jahr + 1) {
      eingetragen.update(schluessel(a.name), (n) => n + 1, ifAbsent: () => 1);
    }
  }

  final vorschlaege = <Abrechnungsvorschlag>[];
  for (final v in vorlagen) {
    final name = schluessel(v.neuerName);
    final offen = eingetragen[name] ?? 0;
    if (offen > 0) eingetragen[name] = offen - 1;
    vorschlaege.add(Abrechnungsvorschlag(
      vorlage: v.vorlage,
      neuerName: v.neuerName,
      neuesDatum: v.neuesDatum,
      schonEingetragen: offen > 0,
    ));
  }
  return vorschlaege;
}

/// Name fürs Folgejahr: Jede alleinstehende vierstellige Zahl von [jahr] − 2
/// bis [jahr] rückt um eins vor – „Einkommensteuer 2025“ wird
/// „Einkommensteuer 2026“. Ältere Zahlen und Teile längerer Zahlen bleiben,
/// weil sie eher Vertragsnummern als Jahre sind.
String nameFuersFolgejahr(String name, int jahr) =>
    name.replaceAllMapped(RegExp(r'\b(\d{4})\b'), (treffer) {
      final zahl = int.parse(treffer[1]!);
      return zahl >= jahr - 2 && zahl <= jahr ? '${zahl + 1}' : treffer[0]!;
    });
