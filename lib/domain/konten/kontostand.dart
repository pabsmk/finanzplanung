import '../../core/excel/datum.dart';

/// Stand laut Bank zu Beginn des Tags [am].
typedef Kontoanfang = ({double stand, DateTime am});

/// Eine Bewegung auf genau einem Konto; [betrag] mit Vorzeichen auf dem Konto.
typedef Kontobewegung = ({int id, bool zahlung, DateTime datum, double betrag});

/// Ein gespeicherter Abgleich: Stand laut Bank am Ende von [datum].
typedef Kontoabgleich = ({int id, DateTime datum, double kontostand});

/// Ein Betrag in ganzen Cent. Stände werden in Cent summiert und verglichen,
/// damit Rundungsreste von Kommazahlen nie eine Abweichung vortäuschen.
int centVon(double euro) => (euro * 100).round();

/// Ob sich ein Betrag in Cent ausdrücken lässt. Sonst ist er beschädigt:
/// [centVon] bräche mit ihm ab, und als Betrag darf er nirgends stehen.
bool istGueltigerBetrag(double euro) => (euro * 100).isFinite;

/// [a] minus [b] in Euro, beide vorher auf den Cent gerundet; nie -0. Anders als
/// ein Unterschied aus [centVon] stimmt er auch bei Beträgen, deren Cent nicht
/// mehr in eine ganze Zahl von 64 Bit passen.
double unterschiedAufCent(double a, double b) {
  final cent = (a * 100).roundToDouble() - (b * 100).roundToDouble();
  return cent == 0 ? 0 : cent / 100;
}

/// Der rechnerische Stand am Ende von [tag]: `null` ohne Anfang und für Tage
/// vor dem Vortag des Anfangsdatums; am Vortag der Anfangsstand, danach der
/// Anfangsstand plus alle Bewegungen vom Anfangsdatum bis [tag]. Die
/// Reihenfolge der Bewegungen spielt keine Rolle.
double? kontostandAm(Kontoanfang? anfang, Iterable<Kontobewegung> bewegungen, DateTime tag) {
  if (anfang == null) return null;
  final am = nurDatum(anfang.am);
  final bis = nurDatum(tag);
  if (bis.isBefore(plusTage(am, -1))) return null;
  var cent = centVon(anfang.stand);
  for (final b in bewegungen) {
    final d = nurDatum(b.datum);
    if (!d.isBefore(am) && !d.isAfter(bis)) cent += centVon(b.betrag);
  }
  return cent / 100;
}

/// Stand laut Bank minus rechnerischer Stand, in Cent; `null` ohne Anfang und
/// für einen Abgleich vor dem Anfangsdatum – auch am Vortag, denn dort steht
/// schon der Anfangsstand und es gibt nichts zu vergleichen.
int? abweichungCent(
  Kontoanfang? anfang,
  Iterable<Kontobewegung> bewegungen,
  Kontoabgleich abgleich,
) {
  if (anfang == null || nurDatum(abgleich.datum).isBefore(nurDatum(anfang.am))) return null;
  return centVon(abgleich.kontostand) -
      centVon(kontostandAm(anfang, bewegungen, abgleich.datum)!);
}

/// Wie ein Konto am Ende eines Tags zur Summe der Konten steht.
enum Kontozustand {
  /// Das Konto hat noch keinen Anfangsstand; über seinen Stand ist nichts bekannt.
  ohneStand,

  /// Der Anfangsstand gilt erst nach dem Folgetag des Tags.
  beginntSpaeter,

  /// Das Konto hat am Ende des Tags einen Stand und gehört zur Summe –
  /// auch wenn es geschlossen ist.
  zaehlt,
}

/// Der Zustand des Kontos am Ende von [tag]. Ohne Anfang steht es ohne
/// Stand. Der Anfangsstand ist zugleich der Stand am Ende des Vortags des
/// Anfangsdatums; das Konto zählt deshalb, sobald das Anfangsdatum höchstens
/// der Folgetag von [tag] ist, sonst beginnt es später. Das passt genau dazu,
/// wann [kontostandAm] einen Stand liefert. Ob das Konto geschlossen ist,
/// ändert nichts.
Kontozustand kontozustandAm(Kontoanfang? anfang, DateTime tag) {
  if (anfang == null) return Kontozustand.ohneStand;
  return nurDatum(anfang.am).isAfter(plusTage(nurDatum(tag), 1))
      ? Kontozustand.beginntSpaeter
      : Kontozustand.zaehlt;
}

/// Ob ein Konto am Ende von [tag] geschlossen ist: Es wurde an diesem Tag oder
/// früher geschlossen. Ohne [geschlossenAm] ist es offen.
bool geschlossenAmTag(DateTime? geschlossenAm, DateTime tag) =>
    geschlossenAm != null && !nurDatum(geschlossenAm).isAfter(nurDatum(tag));

/// Der Stand laut Bank am Ende von [tag], in Cent; `null`, wenn es keinen gibt.
///
/// Nur ein Konto, das an diesem Tag zählt, hat einen. Belegt wird er durch
/// einen Abgleich an genau diesem Tag (bei mehreren der mit der größeren id),
/// sonst durch den Anfangsstand, wenn [tag] der Vortag des Anfangsdatums ist.
/// Ein Abgleich am selben Tag geht dem Anfangsstand vor, weil er der spätere
/// Eintrag des Nutzers ist.
///
/// Ist das Konto am [tag] oder früher geschlossen ([geschlossenAm]), gilt
/// stattdessen: Bei einem rechnerischen Stand von 0 ([rechnerischCent]) ist
/// der Stand laut Bank 0 – ein aufgelöstes Konto hat bei der Bank nichts
/// mehr. Bei jedem anderen rechnerischen Stand, und wenn er nicht übergeben
/// ist, gibt es keinen Stand laut Bank; dann fehlt im Haushaltsbuch noch eine
/// Bewegung, und das Konto muss gemeldet werden.
int? standLautBankAm(
  Kontoanfang? anfang,
  Iterable<Kontoabgleich> abgleiche,
  DateTime tag, {
  DateTime? geschlossenAm,
  int? rechnerischCent,
}) {
  if (kontozustandAm(anfang, tag) != Kontozustand.zaehlt) return null;
  final t = nurDatum(tag);
  if (geschlossenAmTag(geschlossenAm, t)) return rechnerischCent == 0 ? 0 : null;
  Kontoabgleich? treffer;
  for (final a in abgleiche) {
    if (nurDatum(a.datum) == t && (treffer == null || a.id > treffer.id)) treffer = a;
  }
  if (treffer != null) return centVon(treffer.kontostand);
  return nurDatum(anfang!.am) == plusTage(t, 1) ? centVon(anfang.stand) : null;
}

/// Der jüngste Stand laut Bank eines Kontos mit seinem Tag; `null` ohne
/// Anfang und wenn bis [bis] (einschließlich) keiner vorliegt.
///
/// In Frage kommen der Anfangsstand mit dem Vortag des Anfangsdatums als Tag
/// und die Abgleiche ab diesem Vortag; ältere Abgleiche gehören zu einer Zeit,
/// in der das Konto noch nicht zählt, wie bei [standLautBankAm]. Es gilt der
/// mit dem spätesten Tag; am selben Tag geht ein Abgleich dem Anfangsstand vor
/// und unter Abgleichen der mit der größeren id – dieselbe Reihenfolge wie bei
/// [standLautBankAm]. Stände nach [bis] zählen nicht, damit ein künftiger
/// Anfangsstand oder ein im Voraus eingetragener Abgleich keinen Stand
/// vortäuscht, den es noch nicht gibt.
({DateTime tag, double stand})? letzterStandLautBank(
  Kontoanfang? anfang,
  Iterable<Kontoabgleich> abgleiche, {
  DateTime? bis,
}) {
  if (anfang == null) return null;
  final grenze = bis == null ? null : nurDatum(bis);
  bool erlaubt(DateTime d) => grenze == null || !d.isAfter(grenze);

  final vortag = plusTage(nurDatum(anfang.am), -1);
  if (!erlaubt(vortag)) return null;
  Kontoabgleich? bester;
  for (final a in abgleiche) {
    final d = nurDatum(a.datum);
    if (d.isBefore(vortag) || !erlaubt(d)) continue;
    if (bester == null || _vergleicheAbgleiche(a, bester) > 0) bester = a;
  }
  // Jeder verbliebene Abgleich liegt am Vortag oder später und geht damit dem
  // Anfangsstand vor.
  return bester == null
      ? (tag: vortag, stand: anfang.stand)
      : (tag: nurDatum(bester.datum), stand: bester.kontostand);
}

/// Eine Bewegung mit dem Stand nach ihr; [stand] ist `null` ohne Anfang.
typedef Verlaufszeile = ({Kontobewegung bewegung, double? stand});

/// Die Bewegungen eines Kontos in der Reihenfolge des Kontoauszugs: [davor]
/// zählt die Bewegungen vor dem Anfangsdatum (ohne Anfang 0), [ersteDavor] ist
/// der früheste Tag unter ihnen; [zeilen] sind alle übrigen.
typedef Kontoverlauf = ({int davor, DateTime? ersteDavor, List<Verlaufszeile> zeilen});

/// Ordnet Bewegungen nach Tag, am selben Tag Buchungen vor Zahlungen und
/// innerhalb davon nach id – so bleibt die Reihenfolge stabil, auch wenn die
/// Quelle sie anders liefert.
int _vergleiche(Kontobewegung a, Kontobewegung b) {
  final tag = nurDatum(a.datum).compareTo(nurDatum(b.datum));
  if (tag != 0) return tag;
  if (a.zahlung != b.zahlung) return a.zahlung ? 1 : -1;
  return a.id.compareTo(b.id);
}

/// Die Zeilen eines Kontos mit laufendem Stand ab dem Anfangsstand.
Kontoverlauf kontoverlauf(Kontoanfang? anfang, Iterable<Kontobewegung> bewegungen) {
  final am = anfang == null ? null : nurDatum(anfang.am);
  var davor = 0;
  DateTime? ersteDavor;
  final uebrige = <Kontobewegung>[];
  for (final b in bewegungen) {
    final d = nurDatum(b.datum);
    if (am != null && d.isBefore(am)) {
      davor++;
      if (ersteDavor == null || d.isBefore(ersteDavor)) ersteDavor = d;
    } else {
      uebrige.add(b);
    }
  }
  uebrige.sort(_vergleiche);
  var cent = anfang == null ? 0 : centVon(anfang.stand);
  final zeilen = <Verlaufszeile>[
    for (final b in uebrige)
      (bewegung: b, stand: anfang == null ? null : (cent += centVon(b.betrag)) / 100),
  ];
  return (davor: davor, ersteDavor: ersteDavor, zeilen: zeilen);
}

/// Die Abgleiche ab dem Anfangsdatum, nach Tag aufsteigend.
List<Kontoabgleich> _abAnfang(Kontoanfang anfang, Iterable<Kontoabgleich> abgleiche) {
  final am = nurDatum(anfang.am);
  return [
    for (final a in abgleiche)
      if (!nurDatum(a.datum).isBefore(am)) a,
  ]..sort(_vergleicheAbgleiche);
}

int _vergleicheAbgleiche(Kontoabgleich a, Kontoabgleich b) {
  final tag = nurDatum(a.datum).compareTo(nurDatum(b.datum));
  return tag != 0 ? tag : a.id.compareTo(b.id);
}

/// Bis wann das Konto abgestimmt ist: `null` ohne Anfang; sonst der Tag des
/// letzten Abgleichs der Folge stimmender Abgleiche ab dem Anfangsdatum, ohne
/// eine solche Folge der Vortag des Anfangsdatums. Ein abweichender Abgleich
/// beendet die Folge, auch wenn spätere wieder stimmen – ab ihm ist der Stand
/// nicht mehr belegt.
DateTime? abgestimmtBis(
  Kontoanfang? anfang,
  Iterable<Kontobewegung> bewegungen,
  Iterable<Kontoabgleich> abgleiche,
) {
  if (anfang == null) return null;
  var bis = plusTage(nurDatum(anfang.am), -1);
  for (final a in _abAnfang(anfang, abgleiche)) {
    if (abweichungCent(anfang, bewegungen, a) != 0) break;
    bis = nurDatum(a.datum);
  }
  return bis;
}

/// Die gemeinsame Abweichung in Cent, wenn mindestens zwei Abgleiche ab dem
/// Anfangsdatum vorliegen und alle um denselben Betrag ungleich 0 abweichen;
/// sonst `null`. Das deutet auf einen falschen Anfangsstand oder eine fehlende
/// Bewegung vor dem ersten Abgleich.
int? gleicheAbweichung(
  Kontoanfang? anfang,
  Iterable<Kontobewegung> bewegungen,
  Iterable<Kontoabgleich> abgleiche,
) {
  if (anfang == null) return null;
  final ab = _abAnfang(anfang, abgleiche);
  if (ab.length < 2) return null;
  final erste = abweichungCent(anfang, bewegungen, ab.first);
  if (erste == null || erste == 0) return null;
  for (final a in ab.skip(1)) {
    if (abweichungCent(anfang, bewegungen, a) != erste) return null;
  }
  return erste;
}

/// Was eine Änderung von Anfangsstand oder Anfangsdatum bewirkt: ab [ab]
/// ändert sich der rechnerische Stand um [aenderungCent]; von den
/// [vergleichbar] Abgleichen ab dem neuen Anfangsdatum stimmen [stimmen],
/// [vorAnfang] liegen davor und zählen nicht mehr.
typedef Anfangsstandfolge = ({
  DateTime ab,
  int aenderungCent,
  int stimmen,
  int vergleichbar,
  int vorAnfang,
});

/// Die Folge der Änderung von [alt] nach [neu]; `null`, wenn sich weder der
/// Stand in Cent noch der Tag ändert. Die Änderung des Stands gilt am
/// Stichtag – liegt er vor dem späteren der beiden Anfangsdaten, an diesem.
Anfangsstandfolge? anfangsstandFolge({
  required Kontoanfang alt,
  required Kontoanfang neu,
  required Iterable<Kontobewegung> bewegungen,
  required Iterable<Kontoabgleich> abgleiche,
  required DateTime stichtag,
}) {
  final altAm = nurDatum(alt.am);
  final neuAm = nurDatum(neu.am);
  if (centVon(alt.stand) == centVon(neu.stand) && altAm == neuAm) return null;
  final ab = altAm.isBefore(neuAm) ? altAm : neuAm;
  final spaeter = altAm.isBefore(neuAm) ? neuAm : altAm;
  final tag = nurDatum(stichtag).isBefore(spaeter) ? spaeter : nurDatum(stichtag);
  final aenderung = centVon(kontostandAm(neu, bewegungen, tag)!) -
      centVon(kontostandAm(alt, bewegungen, tag)!);
  var stimmen = 0;
  var vergleichbar = 0;
  var vorAnfang = 0;
  for (final a in abgleiche) {
    if (nurDatum(a.datum).isBefore(neuAm)) {
      vorAnfang++;
    } else {
      vergleichbar++;
      if (abweichungCent(neu, bewegungen, a) == 0) stimmen++;
    }
  }
  return (
    ab: ab,
    aenderungCent: aenderung,
    stimmen: stimmen,
    vergleichbar: vergleichbar,
    vorAnfang: vorAnfang,
  );
}

/// Eine Zeile der Kontoansicht für ein Kalenderjahr.
sealed class Kontozeile {}

/// Die abgesetzte erste Zeile: der Anfangsstand im Jahr des Anfangsdatums,
/// in späteren Jahren der Stand am Ende des Vorjahres.
final class Startzeile extends Kontozeile {
  Startzeile({required this.datum, required this.stand, required this.anfangsstand});

  /// Anfangsdatum bzw. der 1. Januar des Jahres.
  final DateTime datum;

  /// Anfangsstand bzw. Stand am 31.12. des Vorjahres.
  final double stand;

  /// `true`: die Zeile „Anfangsstand“; `false`: „Stand am 31.12.“ des Vorjahres.
  final bool anfangsstand;
}

/// Eine Buchung oder Zahlung mit dem Stand nach ihr.
final class Bewegungszeile extends Kontozeile {
  Bewegungszeile(this.bewegung, this.stand);

  final Kontobewegung bewegung;

  /// `null` ohne Anfang.
  final double? stand;
}

/// Ein Abgleich mit dem rechnerischen Stand am Ende seines Tags.
final class Abgleichzeile extends Kontozeile {
  Abgleichzeile(this.abgleich, {required this.rechnerisch, required this.abweichungCent});

  final Kontoabgleich abgleich;

  /// `null` vor dem Anfangsstand und ohne Anfang.
  final double? rechnerisch;

  /// `null`: vor dem Anfangsstand oder ohne Anfang – ohne Vergleich.
  final int? abweichungCent;
}

/// Die Zeilen der Kontoansicht für [jahr]. Bewegungen vor dem Anfangsdatum
/// erscheinen nie; Abgleiche vor dem Anfangsdatum stehen ohne Vergleich vor
/// der Startzeile. Ein Abgleich steht nach allen Bewegungen seines Tags, weil
/// er den Stand am Ende des Tags meint.
List<Kontozeile> kontojahr(
  Kontoanfang? anfang,
  Iterable<Kontobewegung> bewegungen,
  Iterable<Kontoabgleich> abgleiche,
  int jahr,
) {
  bool imJahr(DateTime d) => d.year == jahr;
  final am = anfang == null ? null : nurDatum(anfang.am);
  final jahresabgleiche = [
    for (final a in abgleiche)
      if (imJahr(nurDatum(a.datum))) a,
  ]..sort(_vergleicheAbgleiche);
  bool vorAnfang(Kontoabgleich a) => am != null && nurDatum(a.datum).isBefore(am);
  Abgleichzeile ohneVergleich(Kontoabgleich a) =>
      Abgleichzeile(a, rechnerisch: null, abweichungCent: null);

  // Das ganze Jahr liegt vor dem Anfangsdatum: nur die Abgleiche, ohne Vergleich.
  if (am != null && am.year > jahr) return [for (final a in jahresabgleiche) ohneVergleich(a)];

  final zeilen = <Kontozeile>[];
  if (am != null && am.year == jahr) {
    zeilen
      ..addAll([for (final a in jahresabgleiche.where(vorAnfang)) ohneVergleich(a)])
      ..add(Startzeile(datum: am, stand: anfang!.stand, anfangsstand: true));
  } else if (am != null) {
    zeilen.add(Startzeile(
      datum: DateTime.utc(jahr),
      stand: kontostandAm(anfang, bewegungen, DateTime.utc(jahr - 1, 12, 31))!,
      anfangsstand: false,
    ));
  }

  final verlauf = [
    for (final z in kontoverlauf(anfang, bewegungen).zeilen)
      if (imJahr(nurDatum(z.bewegung.datum))) z,
  ];
  final offen = [
    for (final a in jahresabgleiche)
      if (!vorAnfang(a)) a,
  ];
  Abgleichzeile mitVergleich(Kontoabgleich a) => anfang == null
      ? ohneVergleich(a)
      : Abgleichzeile(
          a,
          rechnerisch: kontostandAm(anfang, bewegungen, a.datum),
          abweichungCent: abweichungCent(anfang, bewegungen, a),
        );

  var naechster = 0;
  for (final z in verlauf) {
    final tag = nurDatum(z.bewegung.datum);
    while (naechster < offen.length && nurDatum(offen[naechster].datum).isBefore(tag)) {
      zeilen.add(mitVergleich(offen[naechster++]));
    }
    zeilen.add(Bewegungszeile(z.bewegung, z.stand));
  }
  while (naechster < offen.length) {
    zeilen.add(mitVergleich(offen[naechster++]));
  }
  return zeilen;
}
