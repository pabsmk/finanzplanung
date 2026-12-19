/// Die Stichwortkästchen an einer Wahl: Welches Stichwort ein angehaktes
/// Kästchen anlegt oder umschreibt (oder welches Zielkonto sich ein Vertrag
/// merkt), ob es vorgewählt ist und warum nicht.
///
/// Alles hier ist reine Rechnung auf einer [Uebertragslage] und der Einordnung
/// aus `einordnen`. Kein Kästchen schreibt selbst: Die Änderung steht als Wert
/// ([Stichwortaenderung], [VertragZielkonto]) im Angebot.
///
/// In den Kommentaren ist S das erste vorhandene Stichwort, das auf den
/// Banktext der Seite passt, und Y das Konto der Zugangsseite.
library;

import '../../core/excel/datum.dart';
import '../konten/konten.dart';
import 'kontoimport.dart';
import 'uebertragswahl.dart';
import 'zuordnung_konten.dart';

const _ausgabe = 'Ausgabe';
const _einnahme = 'Einnahme';
const _erstattung = 'Erstattung';
const _umbuchungAbgang = 'Umbuchung (Abgang)';
const _umbuchungZugang = 'Umbuchung (Zugang)';
const _kategorieUmbuchung = 'Umbuchung';

// ---------------------------------------------------------------------------
// Typen
// ---------------------------------------------------------------------------

enum Kaestchenart {
  stichwortWirdUmbuchung,
  stichwortMerktKontoAbgang,
  neuesStichwortAbgang,
  vertragMerktZielkonto,
  neuesStichwortZugang,
  stichwortMerktKontoZugang,
  neuesStichwortNieUebertrag,
  stichwortWechseltKonto,
  vertragWechseltZielkonto,
}

/// Was das Kästchen an einem Stichwort schreibt. [ersetztId] ist das
/// Stichwort, das umgeschrieben oder durch das neue ersetzt wird (null: ein
/// neues Stichwort kommt dazu); ein neues Stichwort steht direkt vor [vorId]
/// (null: an Position 1). [stichwort] ist der gespeicherte Text, bei einem
/// Stichwort aus dem Banktext maskiert. Nennt [zuordnungVonId] ein Stichwort,
/// übernimmt das geschriebene dessen Zuordnung ganz – Vertrag oder Zahlungsart
/// und Kredit –, sonst gilt [vertrag].
typedef Stichwortaenderung = ({
  int? ersetztId,
  int? vorId,
  String stichwort,
  String kategorie,
  Importziel ziel,
  String? vertrag,
  int? gegenkontoId,
  bool nurText,
  bool keinUebertrag,
  int? zuordnungVonId,
});

/// Der Vertrag, der sich das Konto als Zielkonto merkt.
typedef VertragZielkonto = ({String vertrag, int zielkontoId});

/// Warum ein Kästchen nicht vorgewählt ist.
sealed class Kaestchengrund {
  const Kaestchengrund();
}

/// Das Stichwort träfe einen Umsatz, der heute anders eingeordnet ist:
/// [treffer] ist der erste, [weitere] die Zahl der übrigen.
final class GrundAndersGebucht extends Kaestchengrund {
  const GrundAndersGebucht({required this.treffer, required this.weitere});

  final Knoten treffer;
  final int weitere;
}

/// Das Stichwort ist auch das erste offener Abbuchungen vom Konto [konto]
/// selbst; [anzahl] zählt sie.
final class GrundAbbuchungenVomKontoSelbst extends Kaestchengrund {
  const GrundAbbuchungenVomKontoSelbst({required this.anzahl, required this.konto});

  final int anzahl;
  final int konto;
}

/// Das bisherige Konto bekam am [tag] noch einen Eingang zu diesem Stichwort;
/// [fuerVertrag], wenn das Konto das Zielkonto eines Vertrags ist.
final class GrundEingangAufBisherigemKonto extends Kaestchengrund {
  const GrundEingangAufBisherigemKonto({required this.tag, required this.fuerVertrag});

  final DateTime tag;
  final bool fuerVertrag;
}

/// Ein Kästchen, wie der Dialog es zeigt. Genau eines von [stichwort] und
/// [vertrag] ist gesetzt; [grund] nur, wenn es nicht [vorgewaehlt] ist.
/// [anzeigetext] ist der Text des neuen Stichworts bzw. von S ohne Masken,
/// [genanntesKonto] das Konto, das der Kästchentext nennt, [kategorie] die
/// Kategorie, die er nennt.
class Kaestchenangebot {
  const Kaestchenangebot({
    required this.art,
    required this.vorgewaehlt,
    this.grund,
    this.stichwort,
    this.vertrag,
    required this.anzeigetext,
    this.genanntesKonto,
    this.kategorie,
  });

  final Kaestchenart art;
  final bool vorgewaehlt;
  final Kaestchengrund? grund;
  final Stichwortaenderung? stichwort;
  final VertragZielkonto? vertrag;
  final String anzeigetext;
  final int? genanntesKonto;
  final String? kategorie;
}

/// Wobei ein Zugang ausdrücklich ein Gegenkonto bekommt: bei der Handwahl
/// „Umbuchung“, bei der Wahl an einem Paar oder beim Verbinden mit einer
/// Buchung ohne Gegenbuchung.
enum Kaestchenanlass { handwahl, paarwahl, verbinden }

/// Was als gleich eingeordnet gilt, wenn ein neues Stichwort probeweise
/// eingefügt wird: [abgang] wie eine Abbuchung mit Kategorie und Gegenkonto,
/// [zugang] wie eine Umbuchung mit Gegenkonto, [nieUebertrag] wie ein
/// Haushaltsposten ohne Gegenkonto, [nieUebertragZahlung] nur eine Zahlung.
enum Pruefart { abgang, zugang, nieUebertrag, nieUebertragZahlung }

/// Der Satz unter einem Kästchen.
enum Kaestchensatz {
  wirkungNeuesStichwort,
  wirkungAenderung,
  andersGebucht,
  abbuchungenVomKontoSelbst,
  eingangAufBisherigemKonto,
}

/// Ein Kästchen am Ende einer Gruppe des Sammeldialogs: das Angebot des ersten
/// Eintrags, das Ziel, die Zeilen der Einträge, für die es gilt, und
/// Vorwahl und Grund über alle diese Einträge.
typedef Gruppenkaestchen = ({
  Kaestchenangebot erstes,
  Uebertragsziel ziel,
  List<int> eintraege,
  bool vorgewaehlt,
  Kaestchengrund? grund,
});

/// Das erste Angebot der Gruppe mit Vorwahl und Grund der Gruppe; alle übrigen
/// Felder bleiben, wie sie sind.
Kaestchenangebot mitGruppe(Gruppenkaestchen g) => Kaestchenangebot(
      art: g.erstes.art,
      vorgewaehlt: g.vorgewaehlt,
      grund: g.vorgewaehlt ? null : g.grund,
      stichwort: g.erstes.stichwort,
      vertrag: g.erstes.vertrag,
      anzeigetext: g.erstes.anzeigetext,
      genanntesKonto: g.erstes.genanntesKonto,
      kategorie: g.erstes.kategorie,
    );

// ---------------------------------------------------------------------------
// Nachschlagewerte je Lage
// ---------------------------------------------------------------------------

class _Index {
  _Index(Uebertragslage lage)
      : buchungen = {for (final b in lage.buchungen) b.id: b},
        zahlungen = {for (final z in lage.zahlungen) z.id: z},
        zeilen = {for (final z in lage.zeilen) z.id: z},
        rang = _rangliste(lage.stichworte);

  final Map<int, Buchungskern> buchungen;
  final Map<int, Zahlungskern> zahlungen;
  final Map<int, Zeilenkern> zeilen;

  /// Rang jedes Stichworts in der Reihenfolge, in der `erstesStichwort` sucht.
  final Map<int, int> rang;
  final erste = <String, Stichwortkern?>{};
}

Map<int, int> _rangliste(List<Stichwortkern> stichworte) {
  final reihe = [for (var i = 0; i < stichworte.length; i++) (i, stichworte[i])]..sort((a, b) {
      final p = a.$2.position.compareTo(b.$2.position);
      if (p != 0) return p;
      final i = a.$2.id.compareTo(b.$2.id);
      return i != 0 ? i : a.$1 - b.$1;
    });
  final rang = <int, int>{};
  for (final (r, (_, s)) in reihe.indexed) {
    rang.putIfAbsent(s.id, () => r);
  }
  return rang;
}

final _indizes = Expando<_Index>('Index der Kästchen');

_Index _index(Uebertragslage lage) => _indizes[lage] ??= _Index(lage);

Stichwortkern? _erstes(Uebertragslage lage, String text) {
  final i = _index(lage);
  if (i.erste.containsKey(text)) return i.erste[text];
  return i.erste[text] = erstesStichwort(text, lage.stichworte);
}

Zeilenkern _zeile(Uebertragslage lage, int id) => _index(lage).zeilen[id]!;

Knoten _alsKnoten(int zeileId) => (art: Knotenart.zeile, id: zeileId);

/// Konto, Tag, Vorzeichen und Text einer Seite; bei einer Buchung auch Typ,
/// Kategorie und Gegenkonto.
typedef _Seite = ({
  int konto,
  DateTime datum,
  int vorzeichen,
  String text,
  Buchungskern? buchung,
  bool ohneText,
});

_Seite _seite(Uebertragslage lage, Knoten n) {
  final i = _index(lage);
  switch (n.art) {
    case Knotenart.zeile:
      final z = i.zeilen[n.id]!;
      return (
        konto: z.kontoId,
        datum: z.datum,
        vorzeichen: z.betrag > 0 ? 1 : -1,
        text: z.text,
        buchung: null,
        ohneText: z.text.trim().isEmpty,
      );
    case Knotenart.buchung:
      final b = i.buchungen[n.id]!;
      return (
        konto: b.kontoId,
        datum: b.datum,
        vorzeichen: b.vorzeichen,
        text: b.text,
        buchung: b,
        ohneText: ohneText((text: b.text, kategorie: b.kategorie)),
      );
    case Knotenart.zahlung:
      final z = i.zahlungen[n.id]!;
      return (
        konto: z.kontoId,
        datum: z.datum,
        vorzeichen: zahlungsvorzeichen(z.zufluss),
        text: z.text,
        buchung: null,
        ohneText: z.text.trim().isEmpty,
      );
  }
}

bool _sparkonto(Uebertragslage lage, int? konto) =>
    konto != null && istSparkonto(lage.konto(konto)?.art ?? '');

/// Ein Kästchen schreibt kein geschlossenes Konto in ein Stichwort; ein Konto,
/// das die Lage nicht kennt, gilt als offen.
bool _geschlossen(Uebertragslage lage, int konto) => lage.konto(konto)?.geschlossenAm != null;

bool _zielkontoWaehlbar(Uebertragslage lage, int konto) {
  final k = lage.konto(konto);
  return k != null && istSparkonto(k.art) && k.hatAnfangsstand && k.geschlossenAm == null;
}

bool _gleicherText(String stichwort, String text) =>
    anzeigetext(stichwort).trim().toLowerCase() == text.trim().toLowerCase();

/// Der gespeicherte Text eines Stichworts aus dem Banktext: der ganze Text,
/// getrimmt und maskiert; null, wenn ihm keine festen Wörter bleiben.
String? _stichwortAusBanktext(String text) {
  final t = text.trim();
  if (festeWoerter(t).isEmpty) return null;
  return maskiert(t);
}

/// Ein neues Stichwort aus dem Banktext [text] vor [s] (ohne [s] an
/// Position 1) mit den übrigen Feldern.
Stichwortaenderung _neuesStichwort(Uebertragslage lage, String text, Stichwortkern? s,
    {required String kategorie,
    Importziel ziel = Importziel.haushaltsbuch,
    String? vertrag,
    int? gegenkonto,
    bool keinUebertrag = false,
    int? zuordnungVon}) {
  final ohneStelle = (
    ersetztId: null,
    vorId: s?.id,
    stichwort: text,
    kategorie: kategorie,
    ziel: ziel,
    vertrag: vertrag,
    gegenkontoId: gegenkonto,
    nurText: true,
    keinUebertrag: keinUebertrag,
    zuordnungVonId: zuordnungVon,
  );
  return (
    ersetztId: einfuegestelle(lage.stichworte, ohneStelle, s),
    vorId: ohneStelle.vorId,
    stichwort: ohneStelle.stichwort,
    kategorie: ohneStelle.kategorie,
    ziel: ohneStelle.ziel,
    vertrag: ohneStelle.vertrag,
    gegenkontoId: ohneStelle.gegenkontoId,
    nurText: ohneStelle.nurText,
    keinUebertrag: ohneStelle.keinUebertrag,
    zuordnungVonId: ohneStelle.zuordnungVonId,
  );
}

/// [s] mit einem anderen Gegenkonto und, wo angegeben, anderer Kategorie,
/// anderem Ziel und ohne Vertrag; ersetzt [s] an seiner Stelle.
Stichwortaenderung _umgeschrieben(Stichwortkern s,
        {required int gegenkonto, String? kategorie, bool ohneVertrag = false}) =>
    (
      ersetztId: s.id,
      vorId: null,
      stichwort: s.stichwort,
      kategorie: kategorie ?? s.kategorie,
      ziel: ohneVertrag ? Importziel.haushaltsbuch : s.ziel,
      vertrag: ohneVertrag ? null : s.vertrag,
      gegenkontoId: gegenkonto,
      nurText: s.nurText,
      keinUebertrag: s.keinUebertrag,
      zuordnungVonId: null,
    );

// ---------------------------------------------------------------------------
// Einfügestelle und Probe
// ---------------------------------------------------------------------------

/// Die id des vorhandenen Stichworts T, das das neue Stichwort [neu] ersetzt:
/// das erste mit demselben Text (ohne Masken, ohne Groß- und Kleinschreibung,
/// getrimmt) oder, wenn beide nur ihren Text treffen, mit demselben Banktext
/// bis auf wechselnde Angaben. null, wenn das neue Stichwort dazukommt; es
/// steht dann direkt vor [s], ohne [s] an Position 1. Steht T hinter [s],
/// rückt das neue an die Stelle vor [s]; deshalb nennt die Änderung immer [s]
/// als `vorId`.
int? einfuegestelle(List<Stichwortkern> stichworte, Stichwortaenderung neu, Stichwortkern? s) {
  final text = anzeigetext(neu.stichwort);
  final klein = text.trim().toLowerCase();
  for (final t in stichworte) {
    final tText = anzeigetext(t.stichwort);
    if (tText.trim().toLowerCase() == klein) return t.id;
    if (t.nurText && neu.nurText && gleichBisAufWechselndes(tText, text)) return t.id;
  }
  return null;
}

/// Was „gleich eingeordnet“ heißt: Vorzeichen, Typ, Kategorie und Gegenkonto
/// eines Umsatzes und ob er eine Zahlung ist (oder als Zahlung eingeordnet).
typedef _Gleich = bool Function(int vorzeichen, String? typ, String? kategorie, int? gegenkonto,
    bool istZahlung);

/// Abgang wie die Wahl: Ausgabe oder Umbuchung (Abgang) mit [kategorie] und
/// Gegenkonto [y] oder leer; ein Zugang ist gleich als Umbuchung (Zugang) mit
/// Gegenkonto [kontoAb] oder leer; eine Zahlung ist immer anders.
_Gleich _gleichAbgang(String kategorie, int? y, int? kontoAb) {
  final typ = kategorie == _kategorieUmbuchung ? _umbuchungAbgang : _ausgabe;
  return (vorzeichen, t, k, gk, istZahlung) {
    if (istZahlung) return false;
    if (vorzeichen < 0) return t == typ && k == kategorie && (gk == null || gk == y);
    return t == _umbuchungZugang && (gk == null || gk == kontoAb);
  };
}

_Gleich _gleichNach(Pruefart art, Stichwortaenderung probe,
    {int? gegenkonto, int? kontoAb, String? kategorie}) {
  final kat = kategorie ?? probe.kategorie;
  switch (art) {
    case Pruefart.abgang:
      return _gleichAbgang(kat, gegenkonto, kontoAb);
    case Pruefart.zugang:
      return (vorzeichen, t, k, gk, istZahlung) =>
          !istZahlung &&
          t == (vorzeichen > 0 ? _umbuchungZugang : _umbuchungAbgang) &&
          (gk == null || gk == gegenkonto);
    case Pruefart.nieUebertrag:
      return (vorzeichen, t, k, gk, istZahlung) =>
          !istZahlung &&
          (t == _ausgabe || t == _einnahme || t == _erstattung) &&
          k == kat &&
          gk == null;
    case Pruefart.nieUebertragZahlung:
      return (vorzeichen, t, k, gk, istZahlung) => istZahlung;
  }
}

/// Wie eine Zeile heute eingeordnet ist; Zeilen aus Stufe 8 ohne Stichwort
/// gleichen sich nur mit gleichem Banktext (sonst wären Haushaltsgeld und
/// Sparrate gleich, weil beide fragen).
String _geschwisterschluessel(Uebertragslage lage, Zuordnung z) {
  final halt = z.halt == Halt.wieFrueher ? Halt.gleichesStichwort : z.halt;
  final teile = [
    z.status.name,
    z.stufenname,
    z.typ ?? '',
    z.kategorie ?? '',
    z.ziel.name,
    '${z.gegenkontoId}',
    z.grund.name,
    halt.name,
    '${z.stichwort?.id}',
  ];
  if (z.stichwort == null && z.stufenname == '8') {
    final text = _zeile(lage, z.zeileId).text;
    final woerter = festeWoerter(text);
    teile.add(woerter.isEmpty ? text.trim().toLowerCase() : woerter.join(' '));
  }
  return teile.join('\u0000');
}

const _artfolge = {Knotenart.buchung: 0, Knotenart.zahlung: 1, Knotenart.zeile: 2};

/// Die Umsätze, deren erstes Stichwort die eingefügte [probe] wäre und die
/// nach [gleich] anders eingeordnet sind. Ohne [ausgenommen]; mit
/// [geschwister] auch ohne offene Zeilen, die genau so eingeordnet sind wie
/// eine ausgenommene Zeile. Gebuchte Umsätze und Zahlungen vor [grenzeVor]
/// zählen nicht.
List<Knoten> _treffer(Uebertragslage lage, Map<int, Zuordnung> alle, Stichwortaenderung probe,
    _Gleich gleich,
    {required Set<Knoten> ausgenommen, required bool geschwister, DateTime? grenzeVor}) {
  final i = _index(lage);
  final kern = (
    id: -1,
    position: 0,
    stichwort: probe.stichwort,
    kategorie: probe.kategorie,
    ziel: probe.ziel,
    vertrag: probe.vertrag,
    kredit: false,
    gegenkontoId: probe.gegenkontoId,
    nurText: probe.nurText,
    keinUebertrag: probe.keinUebertrag,
  );
  // Das neue Stichwort steht vor S (ohne S ganz vorn); ein Text trifft es, wenn
  // es passt und kein Stichwort vor S passt.
  final stelle = probe.vorId == null ? null : i.rang[probe.vorId];
  bool trifft(String text) {
    if (!stichwortPasst(kern, text)) return false;
    if (stelle == null) return true;
    final e = _erstes(lage, text);
    return e == null || i.rang[e.id]! >= stelle;
  }

  bool zaehlt(DateTime datum) =>
      grenzeVor == null || !nurDatum(datum).isBefore(nurDatum(grenzeVor));

  final treffer = <(DateTime, Knoten)>[];
  for (final b in lage.buchungen) {
    final n = (art: Knotenart.buchung, id: b.id);
    if (ausgenommen.contains(n) || !trifft(b.text) || !zaehlt(b.datum)) continue;
    if (!gleich(b.vorzeichen, b.typ, b.kategorie, b.gegenkontoId, false)) treffer.add((b.datum, n));
  }
  for (final p in lage.zahlungen) {
    final n = (art: Knotenart.zahlung, id: p.id);
    if (ausgenommen.contains(n) || !trifft(p.text) || !zaehlt(p.datum)) continue;
    if (!gleich(zahlungsvorzeichen(p.zufluss), null, null, null, true)) treffer.add((p.datum, n));
  }
  Set<String>? gleichEingeordnet;
  for (final z in lage.zeilen) {
    final n = _alsKnoten(z.id);
    if (ausgenommen.contains(n) || !trifft(z.text)) continue;
    final e = alle[z.id];
    if (geschwister && e != null) {
      gleichEingeordnet ??= {
        for (final a in ausgenommen)
          if (a.art == Knotenart.zeile && alle[a.id] != null)
            _geschwisterschluessel(lage, alle[a.id]!),
      };
      if (gleichEingeordnet.contains(_geschwisterschluessel(lage, e))) continue;
    }
    final zahlung = e != null && e.ziel == Importziel.zahlungen;
    if (e == null ||
        !gleich(z.betrag > 0 ? 1 : -1, zahlung ? null : e.typ, e.kategorie, e.gegenkontoId,
            zahlung)) {
      treffer.add((z.datum, n));
    }
  }
  treffer.sort((a, b) {
    final d = nurDatum(a.$1).compareTo(nurDatum(b.$1));
    if (d != 0) return d;
    final art = _artfolge[a.$2.art]! - _artfolge[b.$2.art]!;
    return art != 0 ? art : a.$2.id - b.$2.id;
  });
  return [for (final (_, n) in treffer) n];
}

/// Die gebuchten Umsätze, Zahlungen und offenen Zeilen, die das Stichwort
/// [probe] träfe (eingefügt vor `probe.vorId`, ohne sie an Position 1) und die
/// heute nach [art] anders eingeordnet sind; nach Tag, Art und id. Nicht dabei
/// sind [ausgenommen] und offene Zeilen, die genau so eingeordnet sind wie eine
/// ausgenommene Zeile. [gegenkonto] ist das Konto, das das Stichwort nennt,
/// [kontoAb] das Konto der Abbuchung, [kategorie] die Kategorie der Wahl
/// (ohne Angabe die der Probe); Umsätze vor [grenzeVor] zählen nicht.
List<Knoten> traefeAnders(Uebertragslage lage, Map<int, Zuordnung> alle,
        Stichwortaenderung probe, Pruefart art,
        {required Set<Knoten> ausgenommen,
        int? gegenkonto,
        int? kontoAb,
        String? kategorie,
        DateTime? grenzeVor}) =>
    _treffer(
      lage,
      alle,
      probe,
      _gleichNach(art, probe, gegenkonto: gegenkonto, kontoAb: kontoAb, kategorie: kategorie),
      ausgenommen: ausgenommen,
      geschwister: true,
      grenzeVor: grenzeVor,
    );

GrundAndersGebucht? _grundAus(List<Knoten> treffer) => treffer.isEmpty
    ? null
    : GrundAndersGebucht(treffer: treffer.first, weitere: treffer.length - 1);

/// Die offenen Abbuchungen auf [konto], deren erstes Stichwort [s] ist.
GrundAbbuchungenVomKontoSelbst? _abbuchungenVomKonto(
    Uebertragslage lage, Stichwortkern s, int konto) {
  final anzahl = lage.zeilen
      .where((z) => z.kontoId == konto && z.betrag < 0 && _erstes(lage, z.text)?.id == s.id)
      .length;
  return anzahl == 0 ? null : GrundAbbuchungenVomKontoSelbst(anzahl: anzahl, konto: konto);
}

// ---------------------------------------------------------------------------
// Kästchen am Paar
// ---------------------------------------------------------------------------

/// Die Seiten der möglichen Paare, die im Sammeldialog in derselben Gruppe
/// stünden wie das Paar aus [ab] und [zu]: Mit demselben Kästchen werden sie
/// zu Überträgen und zählen nicht als anders gebucht.
Set<Knoten> _gleicheGruppe(Uebertragslage lage, Map<int, Zuordnung> alle, Knoten ab, Knoten zu) {
  (int, int, int?, int?) gruppe(Knoten a, Knoten z) {
    final sa = _seite(lage, a), sz = _seite(lage, z);
    return (sa.konto, sz.konto, _erstes(lage, sa.text)?.id, _erstes(lage, sz.text)?.id);
  }

  final eigene = gruppe(ab, zu);
  final seiten = <Knoten>{};
  for (final z in alle.values) {
    final c = z.zuteilung?.kandidat;
    if (z.halt != Halt.moeglich || c == null) continue;
    final s = seitenVon(lage, _alsKnoten(z.zeileId), c);
    if (gruppe(s.ab, s.zu) == eigene) seiten.addAll([s.ab, s.zu]);
  }
  return seiten;
}

/// Die Kategorie einer Sparrate: die gewählte, sonst die der gebuchten
/// Ausgabe, sonst die von S (Ziel Haushaltsbuch, Ausgabenkategorie außer
/// „Umbuchung“).
String? _kategorieDerSparrate(Uebertragslage lage, Knoten ab, Stichwortkern? s, String? gewaehlt) {
  if (gewaehlt != null && gewaehlt.isNotEmpty) return gewaehlt;
  final b = _seite(lage, ab).buchung;
  if (b != null && b.typ == _ausgabe) return b.kategorie;
  if (s != null &&
      s.ziel == Importziel.haushaltsbuch &&
      s.kategorie != _kategorieUmbuchung &&
      lage.ausgaben.contains(s.kategorie)) {
    return s.kategorie;
  }
  return null;
}

/// Das Kästchen der Abgangsseite bei „Umschichten“ oder „Sparrate“ am Paar aus
/// [ab] und [zu]; [kategorie] ist die gewählte Kategorie der Sparrate. Null,
/// wenn S die Wahl schon ausdrückt, die Abgangsseite keinen Text hat oder das
/// Zugangskonto geschlossen ist. Die Seiten der möglichen Paare derselben
/// Gruppe des Sammeldialogs und [ausgenommen] zählen nie als anders gebucht.
/// [ohneAndereSeite]: die Zeile ist ohne andere Seite zurückgehalten; eine
/// Sparrate dort bekommt hier kein Kästchen.
Kaestchenangebot? kaestchenAbgang(Uebertragslage lage, Map<int, Zuordnung> alle, Knoten ab,
    Knoten zu, Uebertragsziel ziel,
    {String? kategorie, Set<Knoten> ausgenommen = const {}, bool ohneAndereSeite = false}) {
  final umschichten = ziel == Uebertragsziel.umschichten;
  if (!umschichten && ziel != Uebertragsziel.sparrate) return null;
  if (ohneAndereSeite && !umschichten) return null;
  final y = _seite(lage, zu).konto;
  if (_geschlossen(lage, y)) return null;
  final seiteAb = _seite(lage, ab);
  final text = seiteAb.text;
  final s = _erstes(lage, text);
  final hb = Importziel.haushaltsbuch;

  if (s != null) {
    if (umschichten &&
        s.ziel == hb &&
        s.kategorie == _kategorieUmbuchung &&
        s.gegenkontoId == y) {
      return null;
    }
    if (!umschichten &&
        s.ziel == hb &&
        lage.ausgaben.contains(s.kategorie) &&
        s.kategorie != _kategorieUmbuchung &&
        s.gegenkontoId == y) {
      return null;
    }
    if (!umschichten && s.ziel == Importziel.zahlungen) {
      final v = lage.vertraege[s.vertrag];
      if (v == null || v.zielkontoId == y || !_zielkontoWaehlbar(lage, y)) return null;
      return Kaestchenangebot(
        art: Kaestchenart.vertragMerktZielkonto,
        vorgewaehlt: true,
        vertrag: (vertrag: v.name, zielkontoId: y),
        anzeigetext: anzeigetext(s.stichwort),
        genanntesKonto: y,
      );
    }
    if (!seiteAb.ohneText && textIstGenau(s, text)) {
      return _ersetzen(lage, alle, ab, zu, ziel, s, kategorie, ausgenommen);
    }
  }

  if (seiteAb.ohneText) return null;
  final katProbe =
      umschichten ? _kategorieUmbuchung : _kategorieDerSparrate(lage, ab, s, kategorie);
  if (katProbe == null) return null;
  final t = _stichwortAusBanktext(text);
  if (t == null) return null;
  // Eine gebuchte Ausgabe behält bei der Sparrate ihre Kategorie; das neue
  // Stichwort schreibt sie fort.
  final b = seiteAb.buchung;
  final geschrieben = b != null && b.typ == _ausgabe && !umschichten ? b.kategorie : katProbe;
  final probe = _neuesStichwort(lage, t, s, kategorie: katProbe, gegenkonto: y);
  final treffer = _treffer(lage, alle, probe, _gleichAbgang(katProbe, y, seiteAb.konto),
      ausgenommen: {ab, zu, ..._gleicheGruppe(lage, alle, ab, zu), ...ausgenommen},
      geschwister: false,
      grenzeVor: lage.konto(y)?.anfangsstandAm);
  return Kaestchenangebot(
    art: Kaestchenart.neuesStichwortAbgang,
    vorgewaehlt: treffer.isEmpty,
    grund: _grundAus(treffer),
    stichwort: _neuesStichwort(lage, t, s, kategorie: geschrieben, gegenkonto: y),
    anzeigetext: anzeigetext(t),
    genanntesKonto: y,
    kategorie: geschrieben,
  );
}

/// Der Text der Abgangsseite ist genau S: S wird umgeschrieben (Umschichten:
/// „Umbuchung“ mit Gegenkonto Y; Sparrate: nur Gegenkonto Y).
Kaestchenangebot _ersetzen(Uebertragslage lage, Map<int, Zuordnung> alle, Knoten ab, Knoten zu,
    Uebertragsziel ziel, Stichwortkern s, String? kategorie, Set<Knoten> ausgenommen) {
  final umschichten = ziel == Uebertragsziel.umschichten;
  final seiteAb = _seite(lage, ab);
  final y = _seite(lage, zu).konto;
  Kaestchengrund? grund;
  final kat = umschichten ? _kategorieUmbuchung : _kategorieDerSparrate(lage, ab, s, kategorie);
  // Passt S nur bis auf wechselnde Angaben, prüft das Kästchen wie ein neues
  // Stichwort, ob S mit der Wahl einen anders eingeordneten Umsatz träfe.
  if (s.nurText && !_gleicherText(s.stichwort, seiteAb.text) && kat != null) {
    final probe = (
      ersetztId: null,
      vorId: s.id,
      stichwort: s.stichwort,
      kategorie: kat,
      ziel: Importziel.haushaltsbuch,
      vertrag: null,
      gegenkontoId: y,
      nurText: true,
      keinUebertrag: false,
      zuordnungVonId: null,
    );
    grund = _grundAus(_treffer(lage, alle, probe, _gleichAbgang(kat, y, seiteAb.konto),
        ausgenommen: {ab, zu, ..._gleicheGruppe(lage, alle, ab, zu), ...ausgenommen},
        geschwister: false,
        grenzeVor: lage.konto(y)?.anfangsstandAm));
  }
  grund ??= _abbuchungenVomKonto(lage, s, y);
  return Kaestchenangebot(
    art: umschichten ? Kaestchenart.stichwortWirdUmbuchung : Kaestchenart.stichwortMerktKontoAbgang,
    vorgewaehlt: grund == null,
    grund: grund,
    stichwort: umschichten
        ? _umgeschrieben(s, gegenkonto: y, kategorie: _kategorieUmbuchung, ohneVertrag: true)
        : _umgeschrieben(s, gegenkonto: y),
    anzeigetext: anzeigetext(s.stichwort),
    genanntesKonto: y,
  );
}

/// Ob die Wahl am Paar aus [ab] und [zu] das Zugangs-Kästchen anbietet: eine
/// der offenen Zeilen ist mehrdeutig oder nicht eindeutig zugeteilt oder mit
/// einem anderen als dem zugeteilten Kandidaten gewählt; die Zugangsseite ist
/// eine offene Zeile ohne S; die Abgangsseite ist (oder wird) eine Zahlung,
/// deren Vertrag sich das Zugangskonto nicht merken kann; oder die
/// Zugangsseite ist eine gebuchte Erstattung oder Einnahme, deren S kein
/// Konto nennt.
bool _zugangBeiPaarwahl(Uebertragslage lage, Map<int, Zuordnung> alle, Knoten ab, Knoten zu) {
  for (final (seite, andere) in [(ab, zu), (zu, ab)]) {
    if (seite.art != Knotenart.zeile) continue;
    final e = alle[seite.id];
    if (e == null) continue;
    if (e.halt == Halt.mehrdeutig) return true;
    if (e.halt == Halt.moeglich &&
        (!(e.zuteilung?.eindeutig ?? false) || e.zuteilung?.kandidat != andere)) {
      return true;
    }
  }
  final seiteZu = _seite(lage, zu);
  if (zu.art == Knotenart.zeile && _erstes(lage, seiteZu.text) == null) return true;
  final ky = seiteZu.konto;
  final zahlung =
      ab.art == Knotenart.zahlung ||
      _erstes(lage, _seite(lage, ab).text)?.ziel == Importziel.zahlungen;
  if (zahlung && !_zielkontoWaehlbar(lage, ky)) return true;
  final b = seiteZu.buchung;
  if (b != null && (b.typ == _erstattung || b.typ == _einnahme)) {
    final s = _erstes(lage, seiteZu.text);
    return s != null && s.ziel == Importziel.haushaltsbuch && stichwortKonto(lage, s) == null;
  }
  return false;
}

/// Die Abgangsseite des zugeteilten Paars, zu dem der Zugang [zu] mit einer
/// Seite auf dem Konto [konto] gehört; null, wenn keine Zeile ein solches Paar
/// zugeteilt hat.
Knoten? _zugeteilteAbgangsseite(
    Uebertragslage lage, Map<int, Zuordnung> alle, Knoten zu, int konto) {
  if (zu.art == Knotenart.zeile) {
    final c = alle[zu.id]?.zuteilung?.kandidat;
    if (c != null && _seite(lage, c).konto == konto) return c;
  }
  for (final z in alle.values) {
    if (z.zuteilung?.kandidat != zu) continue;
    final zeile = _alsKnoten(z.zeileId);
    if (_seite(lage, zeile).konto == konto) return zeile;
  }
  return null;
}

/// Das Zugangs-Kästchen: Der Zugang [zu] auf K bekommt ausdrücklich das
/// Gegenkonto [gegenkonto] (X); ein neues Stichwort aus seinem Banktext →
/// „Umbuchung“, Gegenkonto X, vor S. Bei [Kaestchenanlass.handwahl] nur an
/// einer Zugangszeile ohne vorherige Handwahl; bei [Kaestchenanlass.paarwahl]
/// nur unter den Bedingungen von [_zugangBeiPaarwahl]; bei
/// [Kaestchenanlass.verbinden] immer. [ab] ist die gewählte Abgangsseite des
/// Paars. Fehlt sie, gilt die zugeteilte Seite auf X; gehört der Zugang zu
/// keinem zugeteilten Paar mit einer Seite auf X, ist ein anderer als der
/// zugeteilte Kandidat gewählt, und das Kästchen wird angeboten. Nennt [ab] den
/// gewählten Kandidaten, zählt auch ein anderer Kandidat auf demselben Konto.
/// [ausgenommen] (und die Seiten der Wahl) zählen nie als anders gebucht.
Kaestchenangebot? kaestchenZugang(Uebertragslage lage, Map<int, Zuordnung> alle,
    {required Knoten zu,
    required int gegenkonto,
    required Kaestchenanlass anlass,
    Set<Knoten> ausgenommen = const {},
    Knoten? ab}) {
  switch (anlass) {
    case Kaestchenanlass.handwahl:
      if (zu.art != Knotenart.zeile) return null;
      final z = _zeile(lage, zu.id);
      if (z.betrag <= 0 || z.kategorieManuell.isNotEmpty) return null;
    case Kaestchenanlass.paarwahl:
      ab ??= _zugeteilteAbgangsseite(lage, alle, zu, gegenkonto);
      if (ab != null && !_zugangBeiPaarwahl(lage, alle, ab, zu)) return null;
    case Kaestchenanlass.verbinden:
      break;
  }
  final seiteZu = _seite(lage, zu);
  final k = seiteZu.konto, x = gegenkonto, text = seiteZu.text;
  if (x == gegenkontoKeines || x == k || _geschlossen(lage, x) || seiteZu.ohneText) return null;
  // Steht derselbe Text auf K schon als Eingang von einem anderen Konto, verrät
  // er den Absender nicht.
  if (lage.buchungen.any((b) =>
      b.kontoId == k &&
      b.typ == _umbuchungZugang &&
      b.gegenkontoId != null &&
      b.gegenkontoId != x &&
      gleichBisAufWechselndes(b.text, text))) {
    return null;
  }
  final s = _erstes(lage, text);
  if (s != null) {
    final h = stichwortKonto(lage, s);
    if (h != null &&
        h != k &&
        (h == x ||
            s.ziel != Importziel.haushaltsbuch ||
            (_sparkonto(lage, k) && _sparkonto(lage, h)))) {
      return null;
    }
    if (s.ziel != Importziel.haushaltsbuch &&
        !(s.ziel == Importziel.zahlungen && !_zielkontoWaehlbar(lage, k))) {
      return null;
    }
    if (textIstGenau(s, text)) return null;
  }
  final t = _stichwortAusBanktext(text);
  if (t == null) return null;
  final neu = _neuesStichwort(lage, t, s, kategorie: _kategorieUmbuchung, gegenkonto: x);
  final treffer = traefeAnders(lage, alle, neu, Pruefart.zugang,
      ausgenommen: {zu, ?ab, ...ausgenommen}, gegenkonto: x);
  return Kaestchenangebot(
    art: Kaestchenart.neuesStichwortZugang,
    vorgewaehlt: treffer.isEmpty,
    grund: _grundAus(treffer),
    stichwort: neu,
    anzeigetext: anzeigetext(t),
    genanntesKonto: x,
    kategorie: _kategorieUmbuchung,
  );
}

// ---------------------------------------------------------------------------
// Kästchen nach Handwahl und Umstellen
// ---------------------------------------------------------------------------

bool _ausStufe(Zuordnung? e, Set<String> stufen) =>
    e != null && stufen.contains(e.stufenname) && e.grund == Kategoriegrund.gegenseiteUnklar;

/// Der letzte Tag eines Eingangs auf [h] im Monat vor dem Tag der Zeile oder
/// danach bis zu diesem Tag, dessen erstes Stichwort [s] ist; null ohne einen.
DateTime? _eingangAufBisherigem(Uebertragslage lage, Zeilenkern zeile, Stichwortkern s, int h) {
  final tag = nurDatum(zeile.datum);
  final vormonat = DateTime.utc(tag.year, tag.month - 1, 1);
  DateTime? letzter;
  for (final b in lage.buchungen) {
    final d = nurDatum(b.datum);
    if (b.kontoId != h ||
        b.typ != _umbuchungZugang ||
        d.isBefore(vormonat) ||
        d.isAfter(tag) ||
        _erstes(lage, b.text)?.id != s.id) {
      continue;
    }
    if (letzter == null || d.isAfter(letzter)) letzter = d;
  }
  return letzter;
}

/// Das Kästchen bei der Handwahl „Umbuchung“ an der Zugangszeile [zeileId]
/// ohne vorherige Handwahl auf dem offenen Konto K: S (oder der Vertrag von S)
/// merkt sich K, statt eines anderen Sparkontos oder als erstes Konto.
Kaestchenangebot? kaestchenHandwahlUmbuchung(
    Uebertragslage lage, Map<int, Zuordnung> alle, int zeileId) {
  final zeile = _zeile(lage, zeileId);
  final k = zeile.kontoId;
  if (zeile.betrag <= 0 || zeile.kategorieManuell.isNotEmpty || _geschlossen(lage, k)) {
    return null;
  }
  final s = _erstes(lage, zeile.text);
  if (s == null) return null;
  final e = alle[zeileId];
  const stufe6 = {'6', '4→6'};
  final sparK = _sparkonto(lage, k);
  final h = stichwortKonto(lage, s);

  if (s.ziel == Importziel.haushaltsbuch && h != null && h != k && sparK && _sparkonto(lage, h)) {
    if (!_ausStufe(e, stufe6)) return null;
    final tag = _eingangAufBisherigem(lage, zeile, s, h);
    return Kaestchenangebot(
      art: Kaestchenart.stichwortWechseltKonto,
      vorgewaehlt: tag == null,
      grund: tag == null ? null : GrundEingangAufBisherigemKonto(tag: tag, fuerVertrag: false),
      stichwort: _umgeschrieben(s, gegenkonto: k),
      anzeigetext: anzeigetext(s.stichwort),
      genanntesKonto: k,
    );
  }
  final v = s.ziel == Importziel.zahlungen ? lage.vertraege[s.vertrag] : null;
  final hv = v?.zielkontoId;
  if (v != null &&
      hv != null &&
      hv != k &&
      sparK &&
      _sparkonto(lage, hv) &&
      _zielkontoWaehlbar(lage, k)) {
    if (!_ausStufe(e, stufe6)) return null;
    // Ein geschlossenes bisheriges Zielkonto bekommt nichts mehr.
    final tag = _geschlossen(lage, hv) ? null : _eingangAufBisherigem(lage, zeile, s, hv);
    return Kaestchenangebot(
      art: Kaestchenart.vertragWechseltZielkonto,
      vorgewaehlt: tag == null,
      grund: tag == null ? null : GrundEingangAufBisherigemKonto(tag: tag, fuerVertrag: true),
      vertrag: (vertrag: v.name, zielkontoId: k),
      anzeigetext: anzeigetext(s.stichwort),
      genanntesKonto: k,
    );
  }

  if (h != null || s.kategorie == _kategorieUmbuchung) return null;
  if (s.ziel == Importziel.zahlungen && (v == null || !_zielkontoWaehlbar(lage, k))) return null;
  // Ein Stichwort, dessen Text nicht genau der Banktext ist, wird nicht
  // umgeschrieben; es träfe sonst still auch andere Umsätze.
  if (s.ziel == Importziel.haushaltsbuch && !textIstGenau(s, zeile.text)) return null;
  if (!_ausStufe(e, {'7', '4→7'})) return null;
  final grund = _abbuchungenVomKonto(lage, s, k);
  if (v != null) {
    return Kaestchenangebot(
      art: Kaestchenart.vertragMerktZielkonto,
      vorgewaehlt: grund == null,
      grund: grund,
      vertrag: (vertrag: v.name, zielkontoId: k),
      anzeigetext: anzeigetext(s.stichwort),
      genanntesKonto: k,
    );
  }
  return Kaestchenangebot(
    art: Kaestchenart.stichwortMerktKontoZugang,
    vorgewaehlt: grund == null,
    grund: grund,
    stichwort: _umgeschrieben(s, gegenkonto: k, kategorie: sparK ? null : _kategorieUmbuchung),
    anzeigetext: anzeigetext(s.stichwort),
    genanntesKonto: k,
  );
}

/// Das Kästchen „nie als Übertrag“ an der Zugangszeile [zeileId]: ein neues
/// Stichwort aus dem Banktext vor S mit `keinUebertrag`. Ohne
/// [nachKeinUebertrag] nach der Handwahl der Kategorie [kategorie] (nicht
/// „Umbuchung“) an einer Zeile ohne vorherige Handwahl, die Stufe 6 oder 7
/// mit `gegenseiteUnklar` zurückgibt und deren Text nicht genau S ist. Mit
/// [nachKeinUebertrag] nach „Kein Übertrag“ an einer Zeile, die wie früher
/// zurückgehalten ist; die Kategorie ist dann die der Einordnung, sonst die
/// von S, und hat S das Ziel Zahlungen, legt das Kästchen ein Stichwort mit
/// Ziel Zahlungen und der ganzen Zuordnung von S an (Vertrag oder Zahlungsart
/// und Kredit).
Kaestchenangebot? kaestchenNieUebertrag(Uebertragslage lage, Map<int, Zuordnung> alle,
    int zeileId,
    {required String kategorie, required bool nachKeinUebertrag}) {
  final zeile = _zeile(lage, zeileId);
  final e = alle[zeileId];
  final s = _erstes(lage, zeile.text);
  if (s == null) return null;
  Stichwortaenderung neu;
  Pruefart art;
  final t = _stichwortAusBanktext(zeile.text);
  if (nachKeinUebertrag) {
    if (e == null || e.halt != Halt.wieFrueher || t == null) return null;
    if (e.ziel == Importziel.zahlungen && s.ziel == Importziel.zahlungen) {
      neu = _neuesStichwort(lage, t, s,
          kategorie: s.kategorie,
          ziel: Importziel.zahlungen,
          vertrag: s.vertrag,
          keinUebertrag: true,
          zuordnungVon: s.id);
      art = Pruefart.nieUebertragZahlung;
    } else {
      neu = _neuesStichwort(lage, t, s, kategorie: e.kategorie ?? s.kategorie, keinUebertrag: true);
      art = Pruefart.nieUebertrag;
    }
  } else {
    if (zeile.betrag <= 0 ||
        zeile.kategorieManuell.isNotEmpty ||
        kategorie == _kategorieUmbuchung ||
        textIstGenau(s, zeile.text) ||
        !_ausStufe(e, {'7', '4→7', '6', '4→6'}) ||
        t == null) {
      return null;
    }
    neu = _neuesStichwort(lage, t, s, kategorie: kategorie, keinUebertrag: true);
    art = Pruefart.nieUebertrag;
  }
  final treffer = traefeAnders(lage, alle, neu, art, ausgenommen: {_alsKnoten(zeileId)});
  return Kaestchenangebot(
    art: Kaestchenart.neuesStichwortNieUebertrag,
    vorgewaehlt: treffer.isEmpty,
    grund: _grundAus(treffer),
    stichwort: neu,
    anzeigetext: anzeigetext(t),
    kategorie: neu.kategorie,
  );
}

/// Das Kästchen nach der Handwahl einer Ausgabenkategorie [kategorie] (nicht
/// „Umbuchung“) mit Gegenkonto Sparkonto C ([gegenkonto]) an der Abbuchung
/// [zeileId] ohne vorherige Handwahl: ein neues Stichwort aus dem Banktext →
/// Kategorie, Gegenkonto C, vor S (ohne S an Position 1); nur, wenn S das Ziel
/// Haushaltsbuch hat und ein anderes Konto nennt, oder kein S passt.
Kaestchenangebot? kaestchenSparrateHandwahl(Uebertragslage lage, Map<int, Zuordnung> alle,
    int zeileId,
    {required String kategorie, required int gegenkonto}) {
  final zeile = _zeile(lage, zeileId);
  final c = gegenkonto;
  if (zeile.betrag >= 0 ||
      zeile.kategorieManuell.isNotEmpty ||
      !_sparkonto(lage, c) ||
      _geschlossen(lage, c) ||
      kategorie == _kategorieUmbuchung ||
      !lage.ausgaben.contains(kategorie)) {
    return null;
  }
  final s = _erstes(lage, zeile.text);
  if (s != null && (s.ziel != Importziel.haushaltsbuch || s.gegenkontoId == c)) return null;
  final t = _stichwortAusBanktext(zeile.text);
  if (t == null) return null;
  final neu = _neuesStichwort(lage, t, s, kategorie: kategorie, gegenkonto: c);
  final treffer = traefeAnders(lage, alle, neu, Pruefart.abgang,
      ausgenommen: {_alsKnoten(zeileId)},
      gegenkonto: c,
      kontoAb: zeile.kontoId,
      kategorie: kategorie,
      grenzeVor: lage.konto(c)?.anfangsstandAm);
  return Kaestchenangebot(
    art: Kaestchenart.neuesStichwortAbgang,
    vorgewaehlt: treffer.isEmpty,
    grund: _grundAus(treffer),
    stichwort: neu,
    anzeigetext: anzeigetext(t),
    genanntesKonto: c,
    kategorie: kategorie,
  );
}

/// Das Kästchen, wenn die Abbuchung [seite] (offene Zeile ohne vorherige
/// Handwahl oder Buchung, die noch keine „Umbuchung (Abgang)“ ist) zur
/// „Umbuchung (Abgang)“ mit Gegenkonto X ([gegenkonto]) wird: ein neues
/// Stichwort aus dem Banktext → „Umbuchung“, Gegenkonto X, vor S (ohne S an
/// Position 1). Null, wenn S das schon sagt. Offene Abbuchungen desselben
/// Kontos mit gleichem Banktext zählen nicht als anders gebucht.
Kaestchenangebot? kaestchenUmstellenAbgang(Uebertragslage lage, Map<int, Zuordnung> alle,
    {required Knoten seite, required int gegenkonto}) {
  final x = gegenkonto;
  final s0 = _seite(lage, seite);
  if (seite.art == Knotenart.zahlung || s0.vorzeichen > 0) return null;
  if (seite.art == Knotenart.zeile && _zeile(lage, seite.id).kategorieManuell.isNotEmpty) {
    return null;
  }
  if (s0.buchung?.typ == _umbuchungAbgang) return null;
  if (x == gegenkontoKeines || x == s0.konto || _geschlossen(lage, x) || s0.ohneText) return null;
  final s = _erstes(lage, s0.text);
  if (s != null &&
      s.ziel == Importziel.haushaltsbuch &&
      s.kategorie == _kategorieUmbuchung &&
      s.gegenkontoId == x) {
    return null;
  }
  final t = _stichwortAusBanktext(s0.text);
  if (t == null) return null;
  final neu = _neuesStichwort(lage, t, s, kategorie: _kategorieUmbuchung, gegenkonto: x);
  final gleicherText = {
    for (final z in lage.zeilen)
      if (z.kontoId == s0.konto && z.betrag < 0 && gleichBisAufWechselndes(z.text, s0.text))
        _alsKnoten(z.id),
  };
  final treffer = traefeAnders(lage, alle, neu, Pruefart.abgang,
      ausgenommen: {seite, ...gleicherText},
      gegenkonto: x,
      kontoAb: s0.konto,
      kategorie: _kategorieUmbuchung,
      grenzeVor: lage.konto(x)?.anfangsstandAm);
  return Kaestchenangebot(
    art: Kaestchenart.neuesStichwortAbgang,
    vorgewaehlt: treffer.isEmpty,
    grund: _grundAus(treffer),
    stichwort: neu,
    anzeigetext: anzeigetext(t),
    genanntesKonto: x,
    kategorie: _kategorieUmbuchung,
  );
}

// ---------------------------------------------------------------------------
// Satz unter dem Kästchen
// ---------------------------------------------------------------------------

const _neueStichworte = {
  Kaestchenart.neuesStichwortAbgang,
  Kaestchenart.neuesStichwortZugang,
  Kaestchenart.neuesStichwortNieUebertrag,
};

/// Der Satz unter dem Kästchen [k]: die Wirkung, wenn es vorgewählt oder
/// [angehakt] ist (ein vorgewähltes, dessen Haken der Nutzer herausnimmt,
/// behält ihn); sonst der Satz zu seinem Grund.
Kaestchensatz kaestchensatz(Kaestchenangebot k, {required bool angehakt}) {
  final neu = _neueStichworte.contains(k.art);
  if (k.vorgewaehlt || angehakt) {
    return neu ? Kaestchensatz.wirkungNeuesStichwort : Kaestchensatz.wirkungAenderung;
  }
  if (neu) return Kaestchensatz.andersGebucht;
  return switch (k.grund) {
    GrundAbbuchungenVomKontoSelbst() => Kaestchensatz.abbuchungenVomKontoSelbst,
    GrundEingangAufBisherigemKonto() => Kaestchensatz.eingangAufBisherigemKonto,
    GrundAndersGebucht() || null => Kaestchensatz.andersGebucht,
  };
}
