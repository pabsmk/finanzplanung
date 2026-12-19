/// Was beim Einlesen einer Datei in ein Konto geschieht: welche Umsätze die
/// Grenzen des Kontos zurückhalten, welche Zeilen in die Importliste gehen
/// und welche Sätze der Dialog dazu zeigt.
library;

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import 'kontoimport.dart';
import 'wiedererkennung.dart';

/// Die lesbaren Umsätze einer Datei, geteilt nach den Grenzen des Kontos.
typedef Umsatzfenster = ({
  // vom Anfangsdatum bis zum Schließtag, beide eingeschlossen; Dateireihenfolge
  List<Umsatz> imFenster,
  List<Umsatz> vorAnfang,
  List<Umsatz> nachSchluss,
});

/// Teilt [lesbar] nach den Grenzen des Kontos. Ohne [anfangAm] gibt es keine
/// untere, ohne [geschlossenAm] keine obere Grenze. Ein Umsatz vor dem
/// Anfangsstand steckt schon in ihm, einer nach dem Schließen gehört nicht
/// mehr zum Konto.
Umsatzfenster umsatzfenster(
  List<Umsatz> lesbar, {
  DateTime? anfangAm,
  DateTime? geschlossenAm,
}) {
  final anfang = anfangAm == null ? null : nurDatum(anfangAm);
  final schluss = geschlossenAm == null ? null : nurDatum(geschlossenAm);
  final imFenster = <Umsatz>[], vorAnfang = <Umsatz>[], nachSchluss = <Umsatz>[];
  for (final u in lesbar) {
    final tag = nurDatum(u.buchungstag);
    if (anfang != null && tag.isBefore(anfang)) {
      vorAnfang.add(u);
    } else if (schluss != null && tag.isAfter(schluss)) {
      nachSchluss.add(u);
    } else {
      imFenster.add(u);
    }
  }
  return (imFenster: imFenster, vorAnfang: vorAnfang, nachSchluss: nachSchluss);
}

/// Zählung für die Zeile unter „Vorzeichen umkehren“; Abbuchung heißt
/// Betrag < 0.
({int abbuchungen, int eingaenge}) vorzeichenZahl(List<Umsatz> umsaetze) {
  final abbuchungen = umsaetze.where((u) => u.betrag < 0).length;
  return (abbuchungen: abbuchungen, eingaenge: umsaetze.length - abbuchungen);
}

/// „x Abbuchungen, y Eingänge“.
String vorzeichenzeile(int abbuchungen, int eingaenge) {
  final vorn = abbuchungen == 1 ? 'Eine Abbuchung' : '${ganzzahlText(abbuchungen)} Abbuchungen';
  final hinten = eingaenge == 1 ? 'ein Eingang' : '${ganzzahlText(eingaenge)} Eingänge';
  return '$vorn, $hinten';
}

/// Satz unter dem Kästchen bei der Kreditkarte; null, wenn keiner nötig ist.
/// Bei einer Kreditkarte überwiegen fast immer die Abbuchungen – mehr
/// Eingänge deuten auf eine Bank, die Umsätze ohne Minus liefert, oder mit
/// [umkehren] auf eine, die das Minus inzwischen selbst setzt.
String? vorzeichenwarnung({
  required bool kreditkarte,
  required int abbuchungen,
  required int eingaenge,
  required bool umkehren,
}) {
  if (!kreditkarte || eingaenge <= abbuchungen) return null;
  return umkehren
      ? 'Mit umgekehrten Vorzeichen sind die Eingänge in der Überzahl. Liefert die Bank die '
          'Umsätze schon mit Minus, schalte „Vorzeichen umkehren“ aus.'
      : 'Bei einer Kreditkarte sind Abbuchungen fast immer in der Überzahl. Liefert die Bank '
          'Umsätze ohne Minus, schalte „Vorzeichen umkehren“ ein.';
}

/// Das andere Konto, bei dem schon die meisten [umsaetze] der Datei stehen,
/// und wie viele; null, wenn keines.
///
/// [bekanntJeKonto] sind je Konto seine offenen Importzeilen und seine
/// gültigen Verlaufseinträge, auch entfernte. Gleich heißt wie im ersten
/// Schritt der Wiedererkennung gleicher Tag, Betrag und Text. Mit gleichem
/// Vorzeichen zählt schon ein Treffer – dieselbe Bankzeile auf zwei Konten
/// ist fast immer eine Datei im falschen Konto. Mit umgekehrtem Vorzeichen
/// erst ab der Hälfte der Datei: So liest sich eine Datei, die für ein Konto
/// mit anderen Vorzeichen gelesen wird, während einzelne Treffer dort die
/// beiden Seiten eines Übertrags sein können.
({int konto, int anzahl})? schonAufAnderemKonto(
  List<Umsatz> umsaetze,
  Map<int, List<Umsatz>> bekanntJeKonto, {
  required int gewaehlt,
}) {
  if (umsaetze.isEmpty) return null;
  final gedreht = [
    for (final u in umsaetze) Umsatz(buchungstag: u.buchungstag, text: u.text, betrag: -u.betrag),
  ];
  ({int konto, int anzahl})? bestes;
  for (final konto in bekanntJeKonto.keys.toList()..sort()) {
    if (konto == gewaehlt) continue;
    final bekannt = bekanntJeKonto[konto]!;
    final gleich = umsaetze.length - neueUmsaetze(umsaetze, bekannt).length;
    final umgekehrt = gedreht.length - neueUmsaetze(gedreht, bekannt).length;
    final anzahl = umgekehrt * 2 >= umsaetze.length && umgekehrt > gleich ? umgekehrt : gleich;
    if (anzahl > 0 && (bestes == null || anzahl > bestes.anzahl)) {
      bestes = (konto: konto, anzahl: anzahl);
    }
  }
  return bestes;
}

/// Das Band zu [schonAufAnderemKonto].
String schonAufAnderemKontoSatz(int anzahl, String konto) => anzahl == 1
    ? '1 Umsatz dieser Datei steht schon bei „$konto“. Stimmt das Konto der Datei?'
    : '${ganzzahlText(anzahl)} Umsätze dieser Datei stehen schon bei „$konto“. Stimmt das '
        'Konto der Datei?';

/// Hilfetext am Feld „Konto der Datei“, wenn die Wahl nicht das an der IBAN
/// erkannte Konto [konto] ist.
String ibanGehoertZu(String konto) => 'Die IBAN in der Datei gehört zu „$konto“.';

/// Die Zeilen, die in die Importliste gehen: die Umsätze aus [d], die [w] als
/// neu liefert, mit [wiederAufnehmen] dazu die früher entfernten, alle in der
/// Reihenfolge von [d]. Gleich heißt dasselbe Objekt – zwei gleiche Käufe
/// einer Datei sind zwei Umsätze.
List<Umsatz> einzulesendeZeilen(
  List<Umsatz> d,
  Wiedererkennung w, {
  required bool wiederAufnehmen,
}) {
  final einlesen = Set<Umsatz>.identity()
    ..addAll(w.neu)
    ..addAll([
      if (wiederAufnehmen)
        for (final f in w.frueherEntfernt) f.umsatz,
    ]);
  return [
    for (final u in d)
      if (einlesen.contains(u)) u,
  ];
}

/// Die Zahlen, die die Hinweissätze brauchen.
typedef Einlesezahlen = ({
  int uebersprungen,
  int vorgemerkt,
  int vorAnfang,
  // Vorzeichen der App
  double summeVorAnfang,
  int nachSchluss,
  // von offenen Zeilen verbraucht; null, solange Liste oder Verlauf fehlen
  int? inListe,
  // von übernommenen, erledigten und entfernten verbraucht; null wie inListe
  int? frueher,
  // davon von entfernten
  int frueherEntfernt,
  // einzulesende Zeilen bis zum abgestimmten Tag; null ohne lesbaren Stand
  int? vorAbgleich,
  // Jahr → einzulesende Zeilen darin, nur abgeschlossene Jahre
  Map<int, int> inArchivjahr,
});

/// Die Hinweissätze in fester Reihenfolge, je einer pro Grund; leer, wenn
/// keiner nötig ist.
///
/// Ohne gewähltes Konto stehen nur die Sätze, die allein an der Datei hängen;
/// ohne jedes Konto dazu zuletzt, wie es weitergeht.
List<String> einlesehinweise(
  Einlesezahlen z, {
  required bool kontoGewaehlt,
  required bool keinKonto,
  required DateTime? anfangAm,
  required DateTime? geschlossenAm,
  required DateTime? abgestimmtBis,
  required bool kreditkarte,
  required bool wiederAufnehmen,
  List<String> fehlendeWahl = const [],
}) {
  final mitKonto = kontoGewaehlt && !keinKonto;
  final g = ganzzahlText;
  final inListe = z.inListe, frueher = z.frueher, vorAbgleich = z.vorAbgleich;
  final saetze = <String>[
    if (z.uebersprungen == 1)
      'Eine Zeile ohne Datum oder Betrag wird übersprungen.'
    else if (z.uebersprungen > 1)
      '${z.uebersprungen} Zeilen ohne Datum oder Betrag werden übersprungen.',
    if (mitKonto && inListe != null)
      if (inListe == 1)
        'Ein Umsatz steht schon in der Importliste und kommt nicht doppelt hinein.'
      else if (inListe > 1)
        '$inListe Umsätze stehen schon in der Importliste und kommen nicht doppelt hinein.',
    if (z.vorgemerkt == 1)
      'Ein vorgemerkter Umsatz wird übersprungen.'
    else if (z.vorgemerkt > 1)
      '${g(z.vorgemerkt)} vorgemerkte Umsätze werden übersprungen.',
    if (mitKonto && anfangAm != null && z.vorAnfang > 0)
      _vorAnfangSatz(z.vorAnfang, z.summeVorAnfang, anfangAm, kreditkarte: kreditkarte),
    if (mitKonto && geschlossenAm != null)
      if (z.nachSchluss == 1)
        'Ein Umsatz nach dem Schließen am ${datumText(geschlossenAm)} wird nicht eingelesen.'
      else if (z.nachSchluss > 1)
        '${g(z.nachSchluss)} Umsätze nach dem Schließen am ${datumText(geschlossenAm)} '
            'werden nicht eingelesen.',
    if (mitKonto && frueher != null)
      ?_frueherSatz(frueher, z.frueherEntfernt, wiederAufnehmen: wiederAufnehmen),
    if (mitKonto && abgestimmtBis != null && vorAbgleich != null)
      if (vorAbgleich == 1)
        'Ein neuer Umsatz liegt vor „abgestimmt bis ${datumText(abgestimmtBis)}“ – der '
            'Abgleich stimmt danach nicht mehr.'
      else if (vorAbgleich > 1)
        '${g(vorAbgleich)} neue Umsätze liegen vor „abgestimmt bis '
            '${datumText(abgestimmtBis)}“ – der Abgleich stimmt danach nicht mehr.',
    if (mitKonto)
      for (final jahr in z.inArchivjahr.keys.toList()..sort())
        if (z.inArchivjahr[jahr]! == 1)
          'Ein neuer Umsatz fällt in das abgeschlossene Jahr $jahr – das Archiv behält '
              'seine Zahlen.'
        else if (z.inArchivjahr[jahr]! > 1)
          '${g(z.inArchivjahr[jahr]!)} neue Umsätze fallen in das abgeschlossene Jahr $jahr – '
              'das Archiv behält seine Zahlen.',
    if (mitKonto && fehlendeWahl.isNotEmpty)
      fehlendeWahl.length == 1
          ? 'Die gemerkte Spalte „${fehlendeWahl.single}“ fehlt in dieser Datei – dafür gilt '
              'der Vorschlag.'
          : 'Die gemerkten Spalten ${_aufzaehlung(fehlendeWahl)} fehlen in dieser Datei – '
              'dafür gilt der Vorschlag.',
    if (keinKonto) 'Es gibt kein Konto, dem die Datei gehören kann – „Daten prüfen“ legt es '
        'wieder an.',
  ];
  return saetze;
}

String _vorAnfangSatz(int k, double summe, DateTime anfangAm, {required bool kreditkarte}) {
  final am = datumText(anfangAm);
  if (k == 1) {
    return 'Ein Umsatz über ${euro(summe)} vor dem Anfangsstand am $am wird nicht eingelesen.'
        '${kreditkarte ? ' Er gehört in den Anfangsstand.' : ''}';
  }
  return '${ganzzahlText(k)} Umsätze vor dem Anfangsstand am $am werden nicht eingelesen – '
      'zusammen ${euro(summe)}.${kreditkarte ? ' Sie gehören in den Anfangsstand.' : ''}';
}

/// Der Satz zu früher verarbeiteten Umsätzen. Sollen die früher entfernten
/// wieder aufgenommen werden, zählen sie hier nicht mehr.
String? _frueherSatz(int k, int e, {required bool wiederAufnehmen}) {
  if (wiederAufnehmen) {
    final n = k - e;
    if (n <= 0) return null;
    return n == 1
        ? 'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder.'
        : '${ganzzahlText(n)} Umsätze wurden schon früher verarbeitet und kommen nicht wieder.';
  }
  if (k <= 0) return null;
  if (k == 1) {
    return e > 0
        ? 'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder (er war entfernt).'
        : 'Ein Umsatz wurde schon früher verarbeitet und kommt nicht wieder.';
  }
  final davon = e > 0 ? ' (davon ${ganzzahlText(e)} entfernt)' : '';
  return '${ganzzahlText(k)} Umsätze wurden schon früher verarbeitet und kommen nicht '
      'wieder$davon.';
}

/// „A“ und „B“ bzw. „A“, „B“ und „C“.
String _aufzaehlung(List<String> namen) {
  final zitiert = [for (final n in namen) '„$n“'];
  if (zitiert.length == 1) return zitiert.single;
  return '${zitiert.sublist(0, zitiert.length - 1).join(', ')} und ${zitiert.last}';
}
