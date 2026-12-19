/// Das Gedächtnis des Kontoimports: Welche Umsätze einer Datei schon in der
/// Importliste stehen oder früher übernommen, als erledigt gemerkt oder
/// entfernt wurden – auch wenn die Bank den Text inzwischen anders schreibt.
///
/// Die Datei hängt weder von drift noch von Flutter ab.
library;

import '../konten/konten.dart';
import 'kontoimport.dart';

/// Die drei Werte von importverlauf.status. Jeder Leser und Schreiber nimmt
/// diese Konstanten.
const verlaufUebernommen = 'übernommen';
const verlaufErledigt = 'erledigt';
const verlaufEntfernt = 'entfernt';

/// Ein Eintrag aus importverlauf, ohne drift.
typedef Verlaufseintrag = ({
  int id,
  int kontoId,
  int? importlaufId,
  DateTime buchungstag,
  String text,
  double betrag, // Vorzeichen der App, positiv = Eingang
  String status,
  int? buchungId,
  int? zahlungId,
});

/// Eine Buchung oder Zahlung, auf die ein Eintrag zeigen kann: id und
/// gespeicherte konto_id.
typedef Bewegungskonto = ({int id, int? kontoId});

/// Die gültigen Einträge in der Reihenfolge der Eingabe.
///
/// Ein entfernter Umsatz bleibt immer im Gedächtnis. Ein übernommener oder
/// erledigter nur, solange seine Buchung bzw. Zahlung besteht und auf dem
/// Konto des Eintrags steht: Wird sie gelöscht oder auf ein anderes Konto
/// umgehängt, soll der Umsatz beim nächsten Einlesen wieder neu sein.
/// Ohne [bestandId] gehört eine Bewegung ohne konto_id zu keinem Konto.
List<Verlaufseintrag> gueltigeEintraege({
  required List<Verlaufseintrag> eintraege,
  required List<Bewegungskonto> buchungen,
  required List<Bewegungskonto> zahlungen,
  required int? bestandId,
}) {
  int? kontoDer(Bewegungskonto b) =>
      bestandId == null ? b.kontoId : kontoVon(b.kontoId, bestandId);
  final buchungskonten = {for (final b in buchungen) b.id: kontoDer(b)};
  final zahlungskonten = {for (final z in zahlungen) z.id: kontoDer(z)};

  bool gueltig(Verlaufseintrag e) {
    if (e.status == verlaufEntfernt) return true;
    if (e.status != verlaufUebernommen && e.status != verlaufErledigt) return false;
    final int? konto;
    if (e.buchungId != null) {
      if (!buchungskonten.containsKey(e.buchungId)) return false;
      konto = buchungskonten[e.buchungId];
    } else if (e.zahlungId != null) {
      if (!zahlungskonten.containsKey(e.zahlungId)) return false;
      konto = zahlungskonten[e.zahlungId];
    } else {
      return false;
    }
    return konto != null && konto == e.kontoId;
  }

  return [
    for (final e in eintraege)
      if (gueltig(e)) e,
  ];
}

/// Ein von einem entfernt-Eintrag verbrauchter Umsatz der Datei.
typedef FrueherEntfernt = ({Umsatz umsatz, int verlaufId});

/// Ergebnis von [einzulesendeUmsaetze].
typedef Wiedererkennung = ({
  // freie Umsätze in Dateireihenfolge, dieselben Objekte wie in umsaetze
  List<Umsatz> neu,
  // von den offenen Zeilen verbraucht
  int inListe,
  // von übernommenen, erledigten und entfernten Einträgen verbraucht
  int frueher,
  // von entfernten Einträgen verbraucht, in Dateireihenfolge
  List<FrueherEntfernt> frueherEntfernt,
});

/// Welche Umsätze einer Datei neu sind.
///
/// [umsaetze] sind die lesbaren Umsätze des Kontos zwischen Anfangsdatum und
/// Schließtag im Vorzeichen der App, in Dateireihenfolge. [offen] sind die
/// offenen Importzeilen des Kontos in Listenreihenfolge, [verlauf] seine
/// gültigen Einträge (siehe [gueltigeEintraege]).
///
/// Zuerst verbrauchen offene Zeilen, dann übernommene und erledigte, dann
/// entfernte Einträge die Umsätze mit gleichem Tag, Betrag und Text. Was
/// danach übrig ist, trifft innerhalb von Tag und Betrag den Umsatz mit den
/// meisten gemeinsamen Wörtern, sonst den ersten – so erkennt der Import einen
/// Umsatz wieder, dessen Banktext sich geändert hat, ohne dass von zwei
/// gleichen Käufen am selben Tag einer verloren geht.
Wiedererkennung einzulesendeUmsaetze({
  required List<Umsatz> umsaetze,
  required List<Umsatz> offen,
  required List<Verlaufseintrag> verlauf,
}) {
  int nachId(Verlaufseintrag a, Verlaufseintrag b) => a.id.compareTo(b.id);
  final bekannt = [
    for (final e in verlauf)
      if (e.status == verlaufUebernommen || e.status == verlaufErledigt) e,
  ]..sort(nachId);
  final entfernt = [
    for (final e in verlauf)
      if (e.status == verlaufEntfernt) e,
  ]..sort(nachId);

  // Je bekannter Menge die Einträge als Umsatz, dazu die id bei entfernten.
  final mengen = <({_Menge menge, List<(Umsatz, int?)> eintraege})>[
    (menge: _Menge.offen, eintraege: [for (final u in offen) (u, null)]),
    (menge: _Menge.bekannt, eintraege: [for (final e in bekannt) (alsUmsatz(e), null)]),
    (menge: _Menge.entfernt, eintraege: [for (final e in entfernt) (alsUmsatz(e), e.id)]),
  ];

  final verbrauchtVon = Map<Umsatz, _Menge>.identity();
  final verlaufIdVon = Map<Umsatz, int>.identity();
  final uebrig = <(_Menge, Umsatz, int?)>[];

  // Gleicher Tag, gleicher Betrag mit Vorzeichen, gleicher Text.
  var rest = umsaetze;
  for (final (:menge, :eintraege) in mengen) {
    final neuerRest = neueUmsaetze(rest, [for (final (u, _) in eintraege) u]);
    final frei = Set<Umsatz>.identity()..addAll(neuerRest);
    final jeSchluessel = <String, List<(Umsatz, int?)>>{};
    for (final eintrag in eintraege) {
      jeSchluessel.putIfAbsent(_textschluessel(eintrag.$1), () => []).add(eintrag);
    }
    // Der i-te verbrauchte Umsatz eines Schlüssels gehört zum i-ten Eintrag.
    final gezaehlt = <String, int>{};
    for (final u in rest) {
      if (frei.contains(u)) continue;
      final s = _textschluessel(u);
      final i = gezaehlt[s] ?? 0;
      gezaehlt[s] = i + 1;
      verbrauchtVon[u] = menge;
      final verlaufId = jeSchluessel[s]![i].$2;
      if (verlaufId != null) verlaufIdVon[u] = verlaufId;
    }
    for (final eintrag in eintraege) {
      final s = _textschluessel(eintrag.$1);
      final verbraucht = gezaehlt[s] ?? 0;
      if (verbraucht > 0) {
        gezaehlt[s] = verbraucht - 1;
      } else {
        uebrig.add((menge, eintrag.$1, eintrag.$2));
      }
    }
    rest = neuerRest;
  }

  // Gleicher Tag und Betrag mit Vorzeichen, Text nach gemeinsamen Wörtern.
  final freiJeGruppe = <String, List<Umsatz>>{};
  for (final u in rest) {
    freiJeGruppe.putIfAbsent(_gruppe(u), () => []).add(u);
  }
  final woerterVon = Map<Umsatz, Set<String>>.identity();
  for (final (menge, eintrag, verlaufId) in uebrig) {
    final frei = freiJeGruppe[_gruppe(eintrag)];
    if (frei == null || frei.isEmpty) continue;
    final gesucht = woerter(eintrag.text);
    var beste = 0;
    var besteUeberdeckung = 0;
    for (final (i, u) in frei.indexed) {
      final ueberdeckung =
          woerterVon.putIfAbsent(u, () => woerter(u.text)).intersection(gesucht).length;
      if (ueberdeckung > besteUeberdeckung) {
        beste = i;
        besteUeberdeckung = ueberdeckung;
      }
    }
    final u = frei.removeAt(beste);
    verbrauchtVon[u] = menge;
    if (verlaufId != null) verlaufIdVon[u] = verlaufId;
  }

  var inListe = 0;
  var frueher = 0;
  final neu = <Umsatz>[];
  final frueherEntfernt = <FrueherEntfernt>[];
  for (final u in umsaetze) {
    switch (verbrauchtVon[u]) {
      case null:
        neu.add(u);
      case _Menge.offen:
        inListe++;
      case _Menge.bekannt:
        frueher++;
      case _Menge.entfernt:
        frueher++;
        frueherEntfernt.add((umsatz: u, verlaufId: verlaufIdVon[u]!));
    }
  }
  return (neu: neu, inListe: inListe, frueher: frueher, frueherEntfernt: frueherEntfernt);
}

/// Wörter eines Texts für den Vergleich geänderter Banktexte: klein, getrennt
/// an jedem Zeichen, das weder Buchstabe noch Ziffer ist; leere Teile
/// entfallen.
Set<String> woerter(String text) => {
      for (final w in text.toLowerCase().split(_trenner))
        if (w.isNotEmpty) w,
    };

final _trenner = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Die bekannten Mengen in ihrer Rangfolge.
enum _Menge { offen, bekannt, entfernt }

/// Ein Verlaufseintrag als Umsatz, so wie er eingelesen wurde.
Umsatz alsUmsatz(Verlaufseintrag e) =>
    Umsatz(buchungstag: e.buchungstag, text: e.text, betrag: e.betrag);

/// Derselbe Schlüssel, mit dem [neueUmsaetze] vergleicht.
String _textschluessel(Umsatz u) => '${_gruppe(u)}|${u.text}';

/// Tag und Betrag in Cent mit Vorzeichen.
String _gruppe(Umsatz u) => dublettenschluessel(u.buchungstag, u.betrag);
