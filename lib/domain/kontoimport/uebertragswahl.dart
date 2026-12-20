/// Die Wahl an einem möglichen Übertrag: welche Ziele angeboten werden, welche
/// Felder dazu gefüllt sein müssen, was eine vollständige Wahl an den Seiten
/// ändern würde, was die App vorschlägt und vorwählt, wie der Sammeldialog
/// „Überträge prüfen“ die offenen Überträge gruppiert und wie viele offen sind.
///
/// Alles hier ist reine Rechnung auf einer [Uebertragslage] und der Einordnung
/// aus `einordnen`. Keine Funktion schreibt: Änderungen stehen nur als Werte
/// ([Bewegungsaenderung]) da.
library;

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../konten/konten.dart';
import '../konten/kontostand.dart';
import 'kontoimport.dart';
import 'stichwortkaestchen.dart';
import 'zuordnung_konten.dart';

const _ausgabe = 'Ausgabe';
const _einnahme = 'Einnahme';
const _erstattung = 'Erstattung';
const _umbuchungAbgang = 'Umbuchung (Abgang)';
const _umbuchungZugang = 'Umbuchung (Zugang)';
const _kategorieUmbuchung = 'Umbuchung';

// ---------------------------------------------------------------------------
// Ziele, Pflichtfelder, Wahl
// ---------------------------------------------------------------------------

enum Uebertragsziel { umschichten, sparrate, keinUebertrag, geldVon, geldAuf }

/// Die Beschriftung der Ziele im Dialog.
const zieltext = <Uebertragsziel, String>{
  Uebertragsziel.umschichten: 'Umschichten – zählt nicht als Ausgabe',
  Uebertragsziel.sparrate: 'Sparrate – bleibt Ausgabe',
  Uebertragsziel.keinUebertrag: 'Kein Übertrag – normal buchen',
  Uebertragsziel.geldVon: 'Geld von einem deiner Konten – der andere Auszug folgt',
  Uebertragsziel.geldAuf: 'Geld auf eines deiner Konten – der andere Auszug folgt',
};

/// Die Felder, die zu einem Ziel gehören. [gegenkonten] leer heißt: kein Feld
/// „Gegenkonto“. [kategorieAusRegel] ist die Kategorie der Sparrate ohne Wahl,
/// [kategorien] die Ausgabenkategorien ohne „Umbuchung“.
typedef Pflichtfelder = ({
  List<int> gegenkonten,
  int? gegenkontoVorbelegt,
  bool kategoriePflicht,
  String? kategorieAusRegel,
  List<String> kategorien,
});

/// Was der Nutzer an einer Zeile gewählt hat. [keinUebertragAn] ist die Zeile,
/// die bei „Kein Übertrag“ ausdrücklich kein Gegenkonto bekommt (ohne Angabe
/// die Zeile der Wahl).
typedef Wahl = ({
  Uebertragsziel ziel,
  Knoten? kandidat,
  int? gegenkonto,
  String? kategorie,
  int? keinUebertragAn,
});

// ---------------------------------------------------------------------------
// Nachschlagewerte je Lage
// ---------------------------------------------------------------------------

class _Index {
  _Index(Uebertragslage lage)
      : buchungen = {for (final b in lage.buchungen) b.id: b},
        zahlungen = {for (final z in lage.zahlungen) z.id: z},
        zeilen = {for (final z in lage.zeilen) z.id: z};

  final Map<int, Buchungskern> buchungen;
  final Map<int, Zahlungskern> zahlungen;
  final Map<int, Zeilenkern> zeilen;
  final erste = <String, Stichwortkern?>{};
}

final _indizes = Expando<_Index>('Index der Wahl');

_Index _index(Uebertragslage lage) => _indizes[lage] ??= _Index(lage);

Stichwortkern? _erstes(Uebertragslage lage, String text) {
  final i = _index(lage);
  if (i.erste.containsKey(text)) return i.erste[text];
  return i.erste[text] = erstesStichwort(text, lage.stichworte);
}

Zeilenkern _zeile(Uebertragslage lage, int id) => _index(lage).zeilen[id]!;

Knoten _alsKnoten(int zeileId) => (art: Knotenart.zeile, id: zeileId);

/// Konto, Tag, Cent und Text einer Seite.
({int konto, DateTime datum, int cent, String text}) _seite(Uebertragslage lage, Knoten n) {
  final i = _index(lage);
  switch (n.art) {
    case Knotenart.zeile:
      final z = i.zeilen[n.id]!;
      return (konto: z.kontoId, datum: z.datum, cent: centVon(z.betrag.abs()), text: z.text);
    case Knotenart.buchung:
      final b = i.buchungen[n.id]!;
      return (konto: b.kontoId, datum: b.datum, cent: b.cent, text: b.text);
    case Knotenart.zahlung:
      final z = i.zahlungen[n.id]!;
      return (konto: z.kontoId, datum: z.datum, cent: z.cent, text: z.text);
  }
}

Buchungskern? _buchung(Uebertragslage lage, Knoten n) =>
    n.art == Knotenart.buchung ? _index(lage).buchungen[n.id] : null;

bool _sparkonto(Uebertragslage lage, int konto) => istSparkonto(lage.konto(konto)?.art ?? '');

bool _karteOderSpar(Uebertragslage lage, int konto) {
  final art = lage.konto(konto)?.art;
  return art == kontoartKreditkarte || art == kontoartTagesgeld;
}

bool _zielkontoWaehlbar(Uebertragslage lage, int konto) {
  final k = lage.konto(konto);
  return k != null && istSparkonto(k.art) && k.hatAnfangsstand && k.geschlossenAm == null;
}

bool _ohneAndereSeite(Zuordnung z) =>
    z.halt == Halt.gleichesStichwort || z.halt == Halt.wieFrueher;

bool _mitPaar(Zuordnung z) => z.halt == Halt.moeglich || z.halt == Halt.mehrdeutig;

/// Ob die Wahl [ziel] am Paar aus Abgangsseite [ab] und Zugangsseite [zu]
/// möglich ist.
bool _zielWaehlbar(Uebertragslage lage, Knoten ab, Knoten zu, Uebertragsziel ziel) =>
    switch (ziel) {
      Uebertragsziel.umschichten || Uebertragsziel.keinUebertrag => true,
      Uebertragsziel.sparrate => _sparkonto(lage, _seite(lage, zu).konto) &&
          _buchung(lage, ab)?.typ != _umbuchungAbgang,
      Uebertragsziel.geldVon || Uebertragsziel.geldAuf => false,
    };

/// Die Kandidaten, für die gerechnet wird: der gegebene (er muss in der Liste
/// stehen), sonst alle der Zuteilung.
List<Knoten> _kandidatenFuer(Zuordnung z, Knoten? kandidat) {
  final alle = z.zuteilung?.kandidaten ?? const <Knoten>[];
  if (kandidat == null) return alle;
  if (!alle.contains(kandidat)) {
    throw ArgumentError.value(kandidat, 'kandidat', 'ist kein Kandidat der Zeile ${z.zeileId}');
  }
  return [kandidat];
}

List<Uebertragsziel> _ziele(Uebertragslage lage, Zuordnung z, Knoten? kandidat) {
  if (_mitPaar(z)) {
    final zeile = _alsKnoten(z.zeileId);
    final kandidaten = _kandidatenFuer(z, kandidat);
    return [
      for (final ziel in const [
        Uebertragsziel.umschichten,
        Uebertragsziel.sparrate,
        Uebertragsziel.keinUebertrag,
      ])
        if (kandidaten.every((c) {
          final (:ab, :zu) = seitenVon(lage, zeile, c);
          return _zielWaehlbar(lage, ab, zu, ziel);
        }))
          ziel,
    ];
  }
  if (_ohneAndereSeite(z)) {
    if (_zeile(lage, z.zeileId).betrag > 0) {
      return const [Uebertragsziel.geldVon, Uebertragsziel.keinUebertrag];
    }
    return [
      Uebertragsziel.geldAuf,
      if (pflichtfelder(lage, z, Uebertragsziel.sparrate).gegenkonten.isNotEmpty)
        Uebertragsziel.sparrate,
      Uebertragsziel.keinUebertrag,
    ];
  }
  return const [];
}

/// Die Ziele, die an der Zeile [zeileId] angeboten werden, in der Reihenfolge
/// des Dialogs. Mit [kandidat] nur die Ziele dieses Kandidaten, ohne ihn die,
/// die bei jedem Kandidaten der Zeile gelten. Ein Kandidat, der nicht zur
/// Zeile gehört, ist ein [ArgumentError].
List<Uebertragsziel> zieleFuer(Uebertragslage lage, Map<int, Zuordnung> alle, int zeileId,
    {Knoten? kandidat}) {
  final z = alle[zeileId];
  if (z == null) return const [];
  return _ziele(lage, z, kandidat);
}

/// Abgangs- und Zugangsseite der Zeile mit dem Kandidaten; ohne Kandidaten ist
/// die Zeile selbst je nach Richtung die eine Seite und die andere fehlt.
({Knoten? ab, Knoten? zu}) _seiten(Uebertragslage lage, Zuordnung z, Knoten? kandidat) {
  final zeile = _alsKnoten(z.zeileId);
  final c = kandidat ?? (_mitPaar(z) ? z.zuteilung?.kandidat : null);
  if (c != null) {
    final (:ab, :zu) = seitenVon(lage, zeile, c);
    return (ab: ab, zu: zu);
  }
  return _zeile(lage, z.zeileId).betrag > 0 ? (ab: null, zu: zeile) : (ab: zeile, zu: null);
}

/// Die Kategorie der Sparrate ohne Wahl: die der gebuchten Ausgabe, sonst die
/// des Stichworts der offenen Abgangsseite (Ziel Haushaltsbuch, eine
/// Ausgabenkategorie außer „Umbuchung“), sonst null.
String? _kategorieDerSparrate(Uebertragslage lage, Knoten? ab) {
  if (ab == null || ab.art == Knotenart.zahlung) return null;
  final b = _buchung(lage, ab);
  if (b != null) return b.typ == _ausgabe ? b.kategorie : null;
  final s = _erstes(lage, _seite(lage, ab).text);
  if (s != null &&
      s.ziel == Importziel.haushaltsbuch &&
      s.kategorie != _kategorieUmbuchung &&
      lage.ausgaben.contains(s.kategorie)) {
    return s.kategorie;
  }
  return null;
}

/// Ob die offene Abgangsseite [ab] über ihr Stichwort eine Zahlung wird.
bool _zeileAlsZahlung(Uebertragslage lage, Knoten ab) =>
    ab.art == Knotenart.zeile && _erstes(lage, _seite(lage, ab).text)?.ziel == Importziel.zahlungen;

/// Die Felder zum Ziel [ziel] an der Zeile von [z], am Paar mit [kandidat]
/// (ohne ihn mit dem zugeteilten Kandidaten).
Pflichtfelder pflichtfelder(Uebertragslage lage, Zuordnung z, Uebertragsziel ziel,
    {Knoten? kandidat}) {
  final k = _zeile(lage, z.zeileId).kontoId;
  final offen = [
    for (final konto in lage.konten)
      if (konto.geschlossenAm == null && konto.id != k) konto,
  ]..sort((a, b) => a.position != b.position ? a.position - b.position : a.id - b.id);

  var gegenkonten = const <int>[];
  int? vorbelegt;
  if (_ohneAndereSeite(z) && ziel == Uebertragsziel.geldAuf) {
    gegenkonten = [for (final konto in offen) konto.id];
    if (z.halt == Halt.wieFrueher) vorbelegt = z.gegenkontoWieFrueher;
  } else if (_ohneAndereSeite(z) && ziel == Uebertragsziel.sparrate) {
    gegenkonten = [
      for (final konto in offen)
        if (istSparkonto(konto.art)) konto.id,
    ];
    vorbelegt = z.gegenkontoWieFrueher;
  }
  if (!gegenkonten.contains(vorbelegt)) vorbelegt = null;

  final kategorien = [
    for (final x in lage.ausgaben)
      if (x != _kategorieUmbuchung) x,
  ];
  if (ziel != Uebertragsziel.sparrate) {
    return (
      gegenkonten: gegenkonten,
      gegenkontoVorbelegt: vorbelegt,
      kategoriePflicht: false,
      kategorieAusRegel: null,
      kategorien: kategorien,
    );
  }
  final ab = _seiten(lage, z, kandidat).ab;
  final ausRegel = _kategorieDerSparrate(lage, ab);
  final pflicht = ab != null &&
      ab.art == Knotenart.zeile &&
      !_zeileAlsZahlung(lage, ab) &&
      ausRegel == null;
  return (
    gegenkonten: gegenkonten,
    gegenkontoVorbelegt: vorbelegt,
    kategoriePflicht: pflicht,
    kategorieAusRegel: ausRegel,
    kategorien: kategorien,
  );
}

/// Ob die Wahl [w] an der Zeile von [z] vollständig ist: das Ziel wird
/// angeboten, an einer mehrdeutigen Zeile ist ein Kandidat gewählt, das Feld
/// „Gegenkonto“ und die Pflicht-Kategorie tragen einen Wert aus ihrer Liste.
bool wahlVollstaendig(Uebertragslage lage, Zuordnung z, Wahl w) {
  if (z.halt == Halt.mehrdeutig && w.kandidat == null) return false;
  if (w.kandidat != null &&
      (!_mitPaar(z) || !(z.zuteilung?.kandidaten ?? const []).contains(w.kandidat))) {
    return false;
  }
  if (!_ziele(lage, z, w.kandidat).contains(w.ziel)) return false;
  final p = pflichtfelder(lage, z, w.ziel, kandidat: w.kandidat);
  if (p.gegenkonten.isNotEmpty && !p.gegenkonten.contains(w.gegenkonto)) return false;
  if (w.kategorie != null && !p.kategorien.contains(w.kategorie)) return false;
  if (p.kategoriePflicht && w.kategorie == null) return false;
  if (w.ziel == Uebertragsziel.keinUebertrag && w.keinUebertragAn != null) {
    final c = _seiten(lage, z, w.kandidat);
    final zeilen = {
      z.zeileId,
      for (final n in [c.ab, c.zu])
        if (n != null && n.art == Knotenart.zeile) n.id,
    };
    if (!zeilen.contains(w.keinUebertragAn)) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// Wirkung
// ---------------------------------------------------------------------------

enum Aenderungsart {
  zeileBuchen,
  zeileAlsZahlung,
  zeileKeinUebertrag,
  nurGegenkonto,
  umstellen,
  zahlungZuUmbuchung,
}

/// Eine Änderung an einer Seite. [vorherSchreiben]: beim Umstellen werden
/// der alte Typ und die alte Kategorie festgehalten.
typedef Bewegungsaenderung = ({
  Knoten seite,
  Aenderungsart art,
  String? typ,
  String? kategorie,
  int? gegenkontoId,
  bool vorherSchreiben,
});

Bewegungsaenderung _aenderung(Knoten seite, Aenderungsart art,
        {String? typ, String? kategorie, int? gegenkonto, bool vorherSchreiben = false}) =>
    (
      seite: seite,
      art: art,
      typ: typ,
      kategorie: kategorie,
      gegenkontoId: gegenkonto,
      vorherSchreiben: vorherSchreiben,
    );

bool _istUmbuchung(String typ) => typ == _umbuchungAbgang || typ == _umbuchungZugang;

/// Die offene Zeile [ab] als Sparrate: eine Zahlung, wenn ihr Stichwort Ziel
/// Zahlungen hat, sonst eine Ausgabe mit Gegenkonto.
Bewegungsaenderung _sparrateZeile(Uebertragslage lage, Knoten ab, String? kategorie,
    int? gegenkonto) {
  final s = _erstes(lage, _seite(lage, ab).text);
  if (s != null && s.ziel == Importziel.zahlungen) {
    return _aenderung(ab, Aenderungsart.zeileAlsZahlung,
        kategorie: lage.vertraege[s.vertrag]?.kategorie ?? s.kategorie);
  }
  return _aenderung(ab, Aenderungsart.zeileBuchen,
      typ: _ausgabe, kategorie: kategorie, gegenkonto: gegenkonto);
}

List<Bewegungsaenderung> _wahlwirkung(Uebertragslage lage, Zuordnung z, Wahl w) {
  final zeile = _alsKnoten(z.zeileId);
  if (w.ziel == Uebertragsziel.keinUebertrag) {
    return [
      _aenderung(_alsKnoten(w.keinUebertragAn ?? z.zeileId), Aenderungsart.zeileKeinUebertrag,
          gegenkonto: gegenkontoKeines),
    ];
  }
  final kategorie =
      w.kategorie ?? pflichtfelder(lage, z, w.ziel, kandidat: w.kandidat).kategorieAusRegel;
  if (_ohneAndereSeite(z)) {
    return switch (w.ziel) {
      Uebertragsziel.geldVon => [
          _aenderung(zeile, Aenderungsart.zeileBuchen,
              typ: _umbuchungZugang, kategorie: _kategorieUmbuchung),
        ],
      Uebertragsziel.geldAuf => [
          _aenderung(zeile, Aenderungsart.zeileBuchen,
              typ: _umbuchungAbgang, kategorie: _kategorieUmbuchung, gegenkonto: w.gegenkonto),
        ],
      Uebertragsziel.sparrate => [_sparrateZeile(lage, zeile, kategorie, w.gegenkonto)],
      _ => const [],
    };
  }

  final c = w.kandidat ?? z.zuteilung!.kandidat!;
  final (:ab, :zu) = seitenVon(lage, zeile, c);
  final ka = _seite(lage, ab).konto;
  final ky = _seite(lage, zu).konto;
  final umschichten = w.ziel == Uebertragsziel.umschichten;
  final ergebnis = <Bewegungsaenderung>[];

  switch (ab.art) {
    case Knotenart.zeile:
      ergebnis.add(umschichten
          ? _aenderung(ab, Aenderungsart.zeileBuchen,
              typ: _umbuchungAbgang, kategorie: _kategorieUmbuchung, gegenkonto: ky)
          : _sparrateZeile(lage, ab, kategorie, ky));
    case Knotenart.buchung:
      final b = _buchung(lage, ab)!;
      final soll = umschichten ? _umbuchungAbgang : _ausgabe;
      ergebnis.add(b.typ == soll
          ? _aenderung(ab, Aenderungsart.nurGegenkonto, gegenkonto: ky)
          : _aenderung(ab, Aenderungsart.umstellen,
              typ: soll,
              kategorie: umschichten ? _kategorieUmbuchung : (w.kategorie ?? b.kategorie),
              gegenkonto: ky,
              vorherSchreiben: !_istUmbuchung(b.typ)));
    case Knotenart.zahlung:
      if (umschichten) {
        ergebnis.add(_aenderung(ab, Aenderungsart.zahlungZuUmbuchung,
            typ: _umbuchungAbgang, kategorie: _kategorieUmbuchung, gegenkonto: ky));
      }
  }

  switch (zu.art) {
    case Knotenart.zeile:
      ergebnis.add(_aenderung(zu, Aenderungsart.zeileBuchen,
          typ: _umbuchungZugang, kategorie: _kategorieUmbuchung, gegenkonto: ka));
    case Knotenart.buchung:
      final b = _buchung(lage, zu)!;
      ergebnis.add(b.typ == _umbuchungZugang
          ? _aenderung(zu, Aenderungsart.nurGegenkonto, gegenkonto: ka)
          : _aenderung(zu, Aenderungsart.umstellen,
              typ: _umbuchungZugang,
              kategorie: _kategorieUmbuchung,
              gegenkonto: ka,
              vorherSchreiben: !_istUmbuchung(b.typ)));
    case Knotenart.zahlung:
      break;
  }
  return ergebnis;
}

/// Was die Wahl [w] an der Zeile von [z] an den Seiten ändert, je Seite eine
/// Änderung, Abgangsseite zuerst; leer, solange die Wahl nicht vollständig
/// ist. Dazu, an einer Zeile aus einem stimmigen Paar, das Gegenkonto der
/// gebuchten anderen Seite (siehe [gegenkontoBeimUebernehmen]), wenn diese
/// Seite noch keine Änderung hat.
List<Bewegungsaenderung> wirkung(Uebertragslage lage, Zuordnung z, Wahl w) {
  final ergebnis = wahlVollstaendig(lage, z, w) ? _wahlwirkung(lage, z, w) : <Bewegungsaenderung>[];
  final gegenkonto = gegenkontoBeimUebernehmen(lage, z);
  if (gegenkonto != null && !ergebnis.any((a) => a.seite == gegenkonto.seite)) {
    ergebnis.add(gegenkonto);
  }
  return ergebnis;
}

/// Für eine Zeile aus einem stimmigen Paar, die ohne Wahl übernommen wird:
/// das Konto der Zeile als Gegenkonto der gebuchten anderen Seite, wenn diese
/// noch keines hat und die Zeile eine Umbuchung, eine Zahlung oder eine
/// Ausgabe mit Gegenkonto wird; sonst null.
Bewegungsaenderung? gegenkontoBeimUebernehmen(Uebertragslage lage, Zuordnung z) {
  if (z.paarart != Paarart.stimmig) return null;
  final c = z.zuteilung?.kandidat;
  if (c == null || c.art != Knotenart.buchung) return null;
  final b = _index(lage).buchungen[c.id];
  if (b == null || b.gegenkontoId != null) return null;
  final ergebnisPasst = z.typ == _umbuchungAbgang ||
      z.typ == _umbuchungZugang ||
      z.ziel == Importziel.zahlungen ||
      (z.typ == _ausgabe && z.gegenkontoId != null);
  if (!ergebnisPasst) return null;
  final zeile = _index(lage).zeilen[z.zeileId];
  if (zeile == null) return null;
  return _aenderung(c, Aenderungsart.nurGegenkonto, gegenkonto: zeile.kontoId);
}

/// Die Bausteine des Satzes unter dem gewählten Ziel. [text] ist der Text der
/// Abgangsseite (ohne sie der der Zeile), [monat] der Monat der gebuchten
/// anderen Seite, [gegenkonto] an einem Paar das Konto, auf dem der Eingang
/// steht – gleich, von welcher Seite aus gewählt wird –, ohne andere Seite das
/// gewählte Gegenkonto, [kontoAndereSeite] und [textAndereSeite] die andere
/// Seite des Paars, [zugangGebucht] eine gebuchte Einnahme oder Erstattung als
/// Zugangsseite.
/// [kategorie]: bei Umschichten die der gebuchten Abgangsseite, bei Sparrate
/// die der Sparrate, sonst null.
/// [stichwortumbuchung]: bei „Kein Übertrag“ die Umbuchung, die die
/// Einordnung danach trotzdem bucht, weil das Stichwort der Zeile es so sagt;
/// sonst null.
typedef Wirkungszeile = ({
  Uebertragsziel ziel,
  bool ohneAndereSeite,
  String text,
  String? kategorie,
  String? monat,
  int cent,
  String? vertrag,
  int? gegenkonto,
  int? kontoAndereSeite,
  String? textAndereSeite,
  ({String typ, String kategorie, String text})? zugangGebucht,
  bool zahlungWirdUmbuchung,
  Stichwortumbuchung? stichwortumbuchung,
});

/// Die Bausteine des Satzes zur Wahl [w]; null, solange sie nicht vollständig
/// ist. Merkt sich „Kein Übertrag“ die Zeile von [z] selbst, sagt die
/// Einordnung dieser Zeile mit „ausdrücklich keinem“ Gegenkonto, ob sie
/// danach wegen ihres Stichworts doch als Umbuchung gebucht wird.
Wirkungszeile? wirkungszeile(Uebertragslage lage, Zuordnung z, Wahl w) {
  if (!wahlVollstaendig(lage, z, w)) return null;
  final zeile = _alsKnoten(z.zeileId);
  final ohne = _ohneAndereSeite(z);
  final c = ohne ? null : (w.kandidat ?? z.zuteilung!.kandidat!);
  final (:ab, :zu) = _seiten(lage, z, c);

  String? kategorie;
  if (w.ziel == Uebertragsziel.umschichten) {
    final b = ab == null ? null : _buchung(lage, ab);
    if (b != null) kategorie = b.typ == _umbuchungAbgang ? _kategorieUmbuchung : b.kategorie;
  } else if (w.ziel == Uebertragsziel.sparrate) {
    kategorie =
        w.kategorie ?? pflichtfelder(lage, z, w.ziel, kandidat: w.kandidat).kategorieAusRegel;
  }

  String? vertrag;
  if (ab != null && ab.art == Knotenart.zahlung) {
    vertrag = _index(lage).zahlungen[ab.id]!.vertrag;
  } else if (ab != null && w.ziel == Uebertragsziel.sparrate && _zeileAlsZahlung(lage, ab)) {
    vertrag = _erstes(lage, _seite(lage, ab).text)!.vertrag;
  }

  final zugang = zu == null ? null : _buchung(lage, zu);
  final andere = c == null ? null : _seite(lage, c);
  return (
    ziel: w.ziel,
    ohneAndereSeite: ohne,
    text: _seite(lage, ab ?? zeile).text,
    kategorie: kategorie,
    monat: c != null && c.art != Knotenart.zeile ? monatLang(andere!.datum) : null,
    cent: _seite(lage, zeile).cent,
    vertrag: vertrag,
    gegenkonto: ohne ? w.gegenkonto : _seite(lage, zu!).konto,
    kontoAndereSeite: andere?.konto,
    textAndereSeite: andere?.text,
    zugangGebucht: zugang != null && (zugang.typ == _einnahme || zugang.typ == _erstattung)
        ? (typ: zugang.typ, kategorie: zugang.kategorie, text: zugang.text)
        : null,
    zahlungWirdUmbuchung:
        w.ziel == Uebertragsziel.umschichten && ab != null && ab.art == Knotenart.zahlung,
    stichwortumbuchung:
        w.ziel == Uebertragsziel.keinUebertrag && (w.keinUebertragAn ?? z.zeileId) == z.zeileId
            ? stichwortumbuchungNachKeinemGegenkonto(lage, z)
            : null,
  );
}

// ---------------------------------------------------------------------------
// Vorschlag und Vorwahl
// ---------------------------------------------------------------------------

/// Der Vorschlag ohne die Prüfung der umzustellenden Buchungen.
Uebertragsziel? _vorschlagRoh(Uebertragslage lage, Knoten ab, Knoten zu) {
  final kontoZu = _seite(lage, zu).konto;
  if (ab.art == Knotenart.zahlung) {
    if (!_zielWaehlbar(lage, ab, zu, Uebertragsziel.sparrate)) return null;
    final vertrag = lage.vertraege[_index(lage).zahlungen[ab.id]!.vertrag];
    if (vertrag != null && vertrag.zielkontoId == null && _zielkontoWaehlbar(lage, kontoZu)) {
      return null;
    }
    return Uebertragsziel.sparrate;
  }
  final b = _buchung(lage, ab);
  if (b != null && b.typ == _umbuchungAbgang) return Uebertragsziel.umschichten;
  if (!_sparkonto(lage, kontoZu)) return Uebertragsziel.umschichten;
  if (b != null) return b.typ == _ausgabe ? Uebertragsziel.sparrate : null;
  final s = _erstes(lage, _seite(lage, ab).text);
  if (s == null) return null;
  if (s.kategorie == _kategorieUmbuchung) return Uebertragsziel.umschichten;
  if (s.ziel == Importziel.zahlungen) {
    final vertrag = lage.vertraege[s.vertrag];
    if (vertrag != null && vertrag.zielkontoId == null && _zielkontoWaehlbar(lage, kontoZu)) {
      return null;
    }
  }
  return Uebertragsziel.sparrate;
}

/// Die gebuchten Buchungen des Paars, deren Typ das Ziel ändern würde.
List<Buchungskern> _umzustellende(
    Uebertragslage lage, Knoten ab, Knoten zu, Uebertragsziel ziel) {
  final sollAb = ziel == Uebertragsziel.umschichten ? _umbuchungAbgang : _ausgabe;
  return [
    for (final (n, soll) in [(ab, sollAb), (zu, _umbuchungZugang)])
      if (_buchung(lage, n) case final b? when b.typ != soll) b,
  ];
}

/// Das Ziel, das die App für das Paar aus Zeile [zeileId] und [kandidat]
/// vorschlägt, oder null. Kein Vorschlag, wenn er eine Buchung in einem
/// abgeschlossenen Jahr umstellen würde oder eine vor dem Anfangsdatum des
/// Kontos der Zeile (außer dieses ist eine Kreditkarte).
Uebertragsziel? vorschlag(Uebertragslage lage, int zeileId, Knoten kandidat) {
  final (:ab, :zu) = seitenVon(lage, _alsKnoten(zeileId), kandidat);
  final v = _vorschlagRoh(lage, ab, zu);
  if (v == null) return null;
  final konto = lage.konto(_zeile(lage, zeileId).kontoId);
  for (final b in _umzustellende(lage, ab, zu, v)) {
    if (lage.abgeschlosseneJahre.contains(b.datum.year)) return null;
    final anfang = konto?.anfangsstandAm;
    if (anfang != null &&
        nurDatum(b.datum).isBefore(nurDatum(anfang)) &&
        konto!.art != kontoartKreditkarte) {
      return null;
    }
  }
  return v;
}

/// Die id der Kreditkarte, vor deren Anfangsdatum eine Buchung liegt, die der
/// Vorschlag umstellen würde; sonst null.
int? kreditkarteVorAnfang(Uebertragslage lage, int zeileId, Knoten kandidat) {
  final v = vorschlag(lage, zeileId, kandidat);
  if (v == null) return null;
  final (:ab, :zu) = seitenVon(lage, _alsKnoten(zeileId), kandidat);
  final karten = [
    for (final n in [ab, zu])
      if (lage.konto(_seite(lage, n).konto) case final k?
          when k.art == kontoartKreditkarte && k.anfangsstandAm != null)
        k,
  ];
  for (final b in _umzustellende(lage, ab, zu, v)) {
    for (final k in karten) {
      if (nurDatum(b.datum).isBefore(nurDatum(k.anfangsstandAm!))) return k.id;
    }
  }
  return null;
}

enum Hinweissatz {
  einzelnerGleicherBetrag,
  nichtEindeutig,
  betragEinmalInGruppe,
  nurBetragPasst,
  andererAuszugFehlt,
  unsicher,
}

/// Die Vorwahl im Dialog einer Zeile: das vorgewählte Ziel oder der Satz, der
/// sagt, warum keines vorgewählt ist; ob der Sammeldialog den Eintrag dieser
/// Zeile vorwählt und wie viele Einträge seine Gruppe hat.
typedef Zeilenvorwahl = ({
  Uebertragsziel? ziel,
  Hinweissatz? satz,
  bool sammeldialogWaehltVor,
  int anzahlInGruppe,
});

/// Summe der Erklärungsgrade beider Seiten, je für das Konto der anderen.
int _gradsumme(Uebertragslage lage, Knoten ab, Knoten zu) =>
    erklaerungsgrad(lage, ab, _seite(lage, zu).konto) +
    erklaerungsgrad(lage, zu, _seite(lage, ab).konto);

/// Ob das Stichwort der Zugangsseite zur Vorwahl passt: keines oder dasselbe
/// wie das der Abgangsseite, und ohne Stichwort liegt der Zugang auf einer
/// Kreditkarte oder einem Sparkonto.
bool _zugangPasst(Uebertragslage lage, Knoten ab, Knoten zu) {
  final sAb = _erstes(lage, _seite(lage, ab).text);
  final sZu = _erstes(lage, _seite(lage, zu).text);
  if (sZu != null) return sZu.id == sAb?.id;
  return _karteOderSpar(lage, _seite(lage, zu).konto);
}

/// Das Paar als ungeordnete Menge seiner zwei Seiten.
(Knoten, Knoten) _paarschluessel(Knoten a, Knoten b) {
  final aVorn = a.art.index != b.art.index ? a.art.index < b.art.index : a.id <= b.id;
  return aVorn ? (a, b) : (b, a);
}

/// Die Vorwahl im Dialog der Zeile [zeileId].
Zeilenvorwahl vorwahlZeilendialog(Uebertragslage lage, Map<int, Zuordnung> alle, int zeileId) {
  final z = alle[zeileId];
  final eintrag = _eintragDerZeile(lage, alle, zeileId);
  final anzahl = eintrag?.anzahl ?? 0;
  final waehltVor = eintrag != null && eintrag.e.vorwahl != null;
  if (z == null || !_mitPaar(z)) {
    return (ziel: null, satz: null, sammeldialogWaehltVor: waehltVor, anzahlInGruppe: anzahl);
  }
  final c = z.halt == Halt.moeglich ? z.zuteilung?.kandidat : null;
  if (c == null) {
    return (
      ziel: null,
      satz: Hinweissatz.nichtEindeutig,
      sammeldialogWaehltVor: waehltVor,
      anzahlInGruppe: anzahl,
    );
  }
  final (:ab, :zu) = seitenVon(lage, _alsKnoten(zeileId), c);
  final v = vorschlag(lage, zeileId, c);
  final eindeutig = z.zuteilung!.eindeutig;
  final passt = _zugangPasst(lage, ab, zu);
  final grad = _gradsumme(lage, ab, zu);
  var betragWiederholt = true;
  if (v == Uebertragsziel.sparrate) {
    final ka = _seite(lage, ab).konto, ky = _seite(lage, zu).konto, cent = _seite(lage, ab).cent;
    final paare = <(Knoten, Knoten)>{};
    for (final x in alle.values) {
      final k = x.zuteilung?.kandidat;
      if (x.halt != Halt.moeglich || k == null) continue;
      final s = seitenVon(lage, _alsKnoten(x.zeileId), k);
      if (_seite(lage, s.ab).konto == ka &&
          _seite(lage, s.zu).konto == ky &&
          _seite(lage, s.ab).cent == cent) {
        paare.add(_paarschluessel(_alsKnoten(x.zeileId), k));
      }
    }
    betragWiederholt = paare.length >= 2;
  }
  Hinweissatz? satz;
  if (!eindeutig) {
    satz = Hinweissatz.nichtEindeutig;
  } else if (!passt) {
    satz = Hinweissatz.unsicher;
  } else if (grad == 0) {
    satz = Hinweissatz.nurBetragPasst;
  } else if (!betragWiederholt) {
    satz = Hinweissatz.einzelnerGleicherBetrag;
  } else if (v == null) {
    satz = Hinweissatz.unsicher;
  }
  return (
    ziel: satz == null ? v : null,
    satz: satz,
    sammeldialogWaehltVor: waehltVor,
    anzahlInGruppe: anzahl,
  );
}

// ---------------------------------------------------------------------------
// Sammeldialog und Zähler
// ---------------------------------------------------------------------------

enum Eintragsart { paar, mehrdeutig, andererAuszug }

/// Der Schlüssel einer Gruppe des Sammeldialogs; nicht belegte Teile sind
/// null. Stichwörter stehen als id.
typedef Gruppenschluessel = ({
  Eintragsart art,
  int? kontoAb,
  int? kontoZu,
  int? stichwortAb,
  int? stichwortZu,
  int? zeileId,
  int? konto,
  int? stichwort,
});

/// Ein Eintrag des Sammeldialogs. [ordnung] ist Tag und id der offenen Zeile,
/// bei zwei offenen Zeilen der früheren; [grad] bei einem Paar der Grad seiner
/// Zuteilung, sonst 0.
typedef Sammeleintrag = ({
  int zeileId,
  Knoten? kandidat,
  Gruppenschluessel gruppe,
  ({DateTime datum, int id}) ordnung,
  int cent,
  bool eindeutig,
  int grad,
  Uebertragsziel? vorwahl,
  bool vorwahlNurNachBetrag,
  Hinweissatz? satz,
});

/// Eine Gruppe des Sammeldialogs. [kopf] nur bei Paaren: die Konten und
/// Stichwörter der Überschrift, [kopf.stichwortZu] nur, wenn die Zugangsseite
/// ein anderes Stichwort trifft als die Abgangsseite.
typedef Sammelgruppe = ({
  Gruppenschluessel schluessel,
  List<Sammeleintrag> eintraege,
  ({int kontoAb, int kontoZu, int? stichwortAb, int? stichwortZu})? kopf,
});

Gruppenschluessel _schluessel(Eintragsart art,
        {int? kontoAb,
        int? kontoZu,
        int? stichwortAb,
        int? stichwortZu,
        int? zeileId,
        int? konto,
        int? stichwort}) =>
    (
      art: art,
      kontoAb: kontoAb,
      kontoZu: kontoZu,
      stichwortAb: stichwortAb,
      stichwortZu: stichwortZu,
      zeileId: zeileId,
      konto: konto,
      stichwort: stichwort,
    );

int _vergleicheOrdnung(({DateTime datum, int id}) a, ({DateTime datum, int id}) b) {
  final d = nurDatum(a.datum).compareTo(nurDatum(b.datum));
  return d != 0 ? d : a.id.compareTo(b.id);
}

({DateTime datum, int id}) _ordnungVon(Uebertragslage lage, List<int> zeilen) {
  ({DateTime datum, int id})? beste;
  for (final id in zeilen) {
    final o = (datum: nurDatum(_zeile(lage, id).datum), id: id);
    if (beste == null || _vergleicheOrdnung(o, beste) < 0) beste = o;
  }
  return beste!;
}

/// Ein Eintrag, solange Vorwahl und Satz noch nicht gerechnet sind.
typedef _Roh = ({
  int zeileId,
  Knoten? kandidat,
  Gruppenschluessel gruppe,
  ({DateTime datum, int id}) ordnung,
  int cent,
  bool eindeutig,
  int grad,
});

final _gemerkt = Expando<({Uebertragslage lage, List<Sammelgruppe> gruppen})>('Sammeldialog');

/// Die Gruppen des Sammeldialogs „Überträge prüfen“: je mögliches Paar ein
/// Eintrag (zwei offene Zeilen einmal, getragen von der früheren, sofern sie
/// selbst den Halt „möglich“ hat), je
/// mehrdeutige Zeile eine eigene Gruppe, je Konto und Stichwort eine Gruppe
/// für Zeilen, deren anderer Auszug fehlt. Gruppen nach Art (Paar,
/// mehrdeutig, anderer Auszug), in der Art nach ihrem ersten Eintrag;
/// Einträge ältester zuerst.
List<Sammelgruppe> sammeldialog(Uebertragslage lage, Map<int, Zuordnung> alle) {
  final gemerkt = _gemerkt[alle];
  if (gemerkt != null && identical(gemerkt.lage, lage)) return gemerkt.gruppen;
  final gruppen = _sammeldialog(lage, alle);
  _gemerkt[alle] = (lage: lage, gruppen: gruppen);
  return gruppen;
}

List<Sammelgruppe> _sammeldialog(Uebertragslage lage, Map<int, Zuordnung> alle) {
  final roh = <_Roh>[];
  final gesehen = <(Knoten, Knoten)>{};
  for (final id in alle.keys.toList()..sort()) {
    final z = alle[id]!;
    final zeile = _alsKnoten(id);
    switch (z.halt) {
      case Halt.moeglich:
        final c = z.zuteilung!.kandidat!;
        if (!gesehen.add(_paarschluessel(zeile, c))) continue;
        final offen = [id, if (c.art == Knotenart.zeile) c.id];
        final ordnung = _ordnungVon(lage, offen);
        // Bei zwei offenen Zeilen trägt die frühere den Eintrag – aber nur, wenn
        // sie selbst als möglicher Übertrag gilt; eine Zeile ohne Halt (etwa mit
        // einer Kategorie von Hand) hat keine Ziele, dann trägt die andere.
        final traeger =
            c.art == Knotenart.zeile && alle[c.id]?.halt != Halt.moeglich ? id : ordnung.id;
        final kandidat = traeger == id ? c : zeile;
        final (:ab, :zu) = seitenVon(lage, zeile, c);
        roh.add((
          zeileId: traeger,
          kandidat: kandidat,
          gruppe: _schluessel(Eintragsart.paar,
              kontoAb: _seite(lage, ab).konto,
              kontoZu: _seite(lage, zu).konto,
              stichwortAb: _erstes(lage, _seite(lage, ab).text)?.id,
              stichwortZu: _erstes(lage, _seite(lage, zu).text)?.id),
          ordnung: ordnung,
          cent: _seite(lage, ab).cent,
          eindeutig: z.zuteilung!.eindeutig,
          grad: z.zuteilung!.grad,
        ));
      case Halt.mehrdeutig:
        roh.add((
          zeileId: id,
          kandidat: null,
          gruppe: _schluessel(Eintragsart.mehrdeutig, zeileId: id),
          ordnung: _ordnungVon(lage, [id]),
          cent: _seite(lage, zeile).cent,
          eindeutig: false,
          grad: 0,
        ));
      case Halt.gleichesStichwort || Halt.wieFrueher:
        roh.add((
          zeileId: id,
          kandidat: null,
          gruppe: _schluessel(Eintragsart.andererAuszug,
              konto: _zeile(lage, id).kontoId, stichwort: z.stichwort?.id),
          ordnung: _ordnungVon(lage, [id]),
          cent: _seite(lage, zeile).cent,
          eindeutig: false,
          grad: 0,
        ));
      case Halt.keiner || Halt.gleicherUmsatz:
        break;
    }
  }
  final reihe = [for (var i = 0; i < roh.length; i++) (i, roh[i])]..sort((a, b) {
      final o = _vergleicheOrdnung(a.$2.ordnung, b.$2.ordnung);
      return o != 0 ? o : a.$1 - b.$1;
    });

  final groesse = <Gruppenschluessel, int>{};
  final betraege = <(Gruppenschluessel, int), int>{};
  for (final (_, e) in reihe) {
    groesse[e.gruppe] = (groesse[e.gruppe] ?? 0) + 1;
    betraege[(e.gruppe, e.cent)] = (betraege[(e.gruppe, e.cent)] ?? 0) + 1;
  }

  final gruppen = <Gruppenschluessel, List<Sammeleintrag>>{};
  for (final (_, e) in reihe) {
    Uebertragsziel? vorwahl;
    var nurNachBetrag = false;
    Hinweissatz? satz;
    if (e.gruppe.art == Eintragsart.andererAuszug) {
      satz = Hinweissatz.andererAuszugFehlt;
    } else if (e.gruppe.art == Eintragsart.mehrdeutig || !e.eindeutig) {
      satz = Hinweissatz.nichtEindeutig;
    } else {
      final (:ab, :zu) = seitenVon(lage, _alsKnoten(e.zeileId), e.kandidat!);
      final v = vorschlag(lage, e.zeileId, e.kandidat!);
      if (e.gruppe.stichwortAb == null || !_zugangPasst(lage, ab, zu)) {
        satz = Hinweissatz.unsicher;
      } else if (groesse[e.gruppe]! < 2) {
        satz = Hinweissatz.einzelnerGleicherBetrag;
      } else if (v == Uebertragsziel.sparrate && betraege[(e.gruppe, e.cent)]! < 2) {
        satz = Hinweissatz.betragEinmalInGruppe;
      } else if (v == null) {
        satz = Hinweissatz.unsicher;
      } else {
        vorwahl = v;
        nurNachBetrag = _gradsumme(lage, ab, zu) == 0;
      }
    }
    gruppen.putIfAbsent(e.gruppe, () => []).add((
      zeileId: e.zeileId,
      kandidat: e.kandidat,
      gruppe: e.gruppe,
      ordnung: e.ordnung,
      cent: e.cent,
      eindeutig: e.eindeutig,
      grad: e.grad,
      vorwahl: vorwahl,
      vorwahlNurNachBetrag: nurNachBetrag,
      satz: satz,
    ));
  }

  final liste = [
    for (final MapEntry(key: s, value: eintraege) in gruppen.entries)
      (
        schluessel: s,
        eintraege: List<Sammeleintrag>.unmodifiable(eintraege),
        kopf: s.art == Eintragsart.paar
            ? (
                kontoAb: s.kontoAb!,
                kontoZu: s.kontoZu!,
                stichwortAb: s.stichwortAb,
                stichwortZu: s.stichwortZu != s.stichwortAb ? s.stichwortZu : null,
              )
            : null,
      ),
  ];
  // Die Gruppen stehen in der Reihenfolge ihres ersten Eintrags; sortiert wird
  // nur noch nach der Art, ohne diese Reihenfolge zu stören.
  final geordnet = [
    for (final art in Eintragsart.values) ...liste.where((g) => g.schluessel.art == art),
  ];
  return List.unmodifiable(geordnet);
}

/// Der Eintrag, zu dem die Zeile gehört (als Trägerin oder als Kandidat), und
/// die Zahl der Einträge seiner Gruppe; null, wenn sie in keinem steht.
({Sammeleintrag e, int anzahl})? _eintragDerZeile(
    Uebertragslage lage, Map<int, Zuordnung> alle, int zeileId) {
  final zeile = _alsKnoten(zeileId);
  for (final g in sammeldialog(lage, alle)) {
    for (final e in g.eintraege) {
      if (e.zeileId == zeileId || e.kandidat == zeile) return (e: e, anzahl: g.eintraege.length);
    }
  }
  return null;
}

/// Alle Einträge über alle Gruppen in der Reihenfolge, in der sie angewendet
/// werden (nach Tag und id ihrer offenen Zeile). Welche davon eine Wahl
/// tragen, entscheidet der Aufrufer.
List<Sammeleintrag> anwendungsreihenfolge(List<Sammelgruppe> gruppen) {
  final alle = [
    for (final g in gruppen)
      for (final e in g.eintraege) e,
  ];
  final reihe = [for (var i = 0; i < alle.length; i++) (i, alle[i])]..sort((a, b) {
      final o = _vergleicheOrdnung(a.$2.ordnung, b.$2.ordnung);
      return o != 0 ? o : a.$1 - b.$1;
    });
  return [for (final (_, e) in reihe) e];
}

/// Ob der Eintrag [e] nach der neuen Einordnung [neu] noch so gilt: seine Zeile
/// ist offen, hat noch denselben Halt und, bei einem Paar, denselben
/// zugeteilten Kandidaten.
bool eintragNochGueltig(Sammeleintrag e, Map<int, Zuordnung> neu) {
  final z = neu[e.zeileId];
  if (z == null) return false;
  return switch (e.gruppe.art) {
    Eintragsart.paar => z.halt == Halt.moeglich && z.zuteilung?.kandidat == e.kandidat,
    Eintragsart.mehrdeutig => z.halt == Halt.mehrdeutig,
    Eintragsart.andererAuszug => _ohneAndereSeite(z),
  };
}

/// Der Hauptknopf des Sammeldialogs: frei, sobald ein Eintrag eine vollständige
/// Wahl hat; [hatEintraegeOhneWahl], wenn mindestens einer keine hat.
({bool uebernehmenAktiv, bool hatEintraegeOhneWahl}) sammelknopf(
    Uebertragslage lage, Map<int, Zuordnung> alle, Map<int, Wahl?> wahlen) {
  var aktiv = false, ohne = false;
  for (final g in sammeldialog(lage, alle)) {
    for (final e in g.eintraege) {
      final w = wahlen[e.zeileId];
      final z = alle[e.zeileId];
      if (w != null && z != null && wahlVollstaendig(lage, z, w)) {
        aktiv = true;
      } else {
        ohne = true;
      }
    }
  }
  return (uebernehmenAktiv: aktiv, hatEintraegeOhneWahl: ohne);
}

/// Die Kästchen am Ende der Gruppe [g] für die Einträge mit vollständiger Wahl
/// „Umschichten“ oder „Sparrate“ aus [wahlen], je Ziel: ein Kästchen, das ein
/// vorhandenes Stichwort oder einen Vertrag ändert, einmal; eines mit neuem
/// Stichwort je Text – ein Eintrag gehört zu einem schon stehenden Kästchen,
/// wenn dessen Stichwort seinen Banktext träfe. Die Kästchen der Abgangsseite
/// stehen vor denen der Zugangsseite. Vorgewählt ist ein Kästchen nur, wenn es
/// für jeden seiner Einträge vorgewählt wäre; sonst trägt es den Grund des
/// ersten Eintrags, für den es das nicht ist.
List<Gruppenkaestchen> kaestchenAmGruppenende(Uebertragslage lage, Map<int, Zuordnung> alle,
    Sammelgruppe g, Map<int, Wahl> wahlen) {
  final gewaehlt = <({Sammeleintrag e, Wahl w, Knoten ab, Knoten zu})>[];
  for (final e in g.eintraege) {
    final w = wahlen[e.zeileId];
    final z = alle[e.zeileId];
    if (w == null || z == null || !wahlVollstaendig(lage, z, w)) continue;
    final c = w.kandidat ?? e.kandidat;
    if (c == null) continue;
    final (:ab, :zu) = seitenVon(lage, _alsKnoten(e.zeileId), c);
    gewaehlt.add((e: e, w: w, ab: ab, zu: zu));
  }
  // Die Seiten aller möglichen Paare der Gruppe werden mit dem Kästchen der
  // Abgangsseite zu Überträgen; beim Zugangs-Kästchen die Seiten der Einträge
  // mit demselben Ziel.
  final paarseiten = <Knoten>{};
  for (final e in g.eintraege) {
    final c = e.kandidat;
    if (c == null) continue;
    final s = seitenVon(lage, _alsKnoten(e.zeileId), c);
    paarseiten.addAll([s.ab, s.zu]);
  }
  final seitenJeZiel = <Uebertragsziel, Set<Knoten>>{};
  for (final x in gewaehlt) {
    seitenJeZiel.putIfAbsent(x.w.ziel, () => {}).addAll([x.ab, x.zu]);
  }

  final abgang = <_Kaestchenbau>[], zugang = <_Kaestchenbau>[];
  void einordnenIn(List<_Kaestchenbau> liste, Uebertragsziel ziel, Kaestchenangebot k,
      String text, int zeileId) {
    for (final b in liste) {
      if (b.ziel != ziel || b.erstes.art != k.art) continue;
      // Ein neues Stichwort gilt für den Eintrag, wenn es, so angelegt wie aus
      // dem ersten Eintrag, auch seinen Banktext träfe.
      final st = b.erstes.stichwort;
      if (_neuesStichwortArt(k.art) && st != null && !stichwortPasst(_alsKern(st), text)) {
        continue;
      }
      b.eintraege.add(zeileId);
      b.angebote.add(k);
      return;
    }
    liste.add(_Kaestchenbau(ziel, k)
      ..eintraege.add(zeileId)
      ..angebote.add(k));
  }

  for (final x in gewaehlt) {
    final ziel = x.w.ziel;
    if (ziel != Uebertragsziel.umschichten && ziel != Uebertragsziel.sparrate) continue;
    final ab = kaestchenAbgang(lage, alle, x.ab, x.zu, ziel,
        kategorie: x.w.kategorie, ausgenommen: paarseiten);
    if (ab != null) einordnenIn(abgang, ziel, ab, _seite(lage, x.ab).text, x.e.zeileId);
    final zu = kaestchenZugang(lage, alle,
        zu: x.zu,
        gegenkonto: _seite(lage, x.ab).konto,
        anlass: Kaestchenanlass.paarwahl,
        ab: x.ab,
        ausgenommen: seitenJeZiel[ziel]!);
    if (zu != null) einordnenIn(zugang, ziel, zu, _seite(lage, x.zu).text, x.e.zeileId);
  }
  return [
    for (final b in [...abgang, ...zugang])
      (
        erstes: b.erstes,
        ziel: b.ziel,
        eintraege: List<int>.unmodifiable(b.eintraege),
        vorgewaehlt: b.angebote.every((k) => k.vorgewaehlt),
        grund: b.angebote.where((k) => !k.vorgewaehlt).firstOrNull?.grund,
      ),
  ];
}

bool _neuesStichwortArt(Kaestchenart art) =>
    art == Kaestchenart.neuesStichwortAbgang ||
    art == Kaestchenart.neuesStichwortZugang ||
    art == Kaestchenart.neuesStichwortNieUebertrag;

/// Das neue Stichwort eines Kästchens als Stichwort, zum Prüfen, ob es einen
/// Banktext träfe.
Stichwortkern _alsKern(Stichwortaenderung s) => (
      id: -1,
      position: 0,
      stichwort: s.stichwort,
      kategorie: s.kategorie,
      ziel: s.ziel,
      vertrag: s.vertrag,
      kredit: false,
      gegenkontoId: s.gegenkontoId,
      nurText: s.nurText,
      keinUebertrag: s.keinUebertrag,
    );

/// Ein Kästchen am Gruppenende, solange die Einträge gesammelt werden.
class _Kaestchenbau {
  _Kaestchenbau(this.ziel, this.erstes);

  final Uebertragsziel ziel;
  final Kaestchenangebot erstes;
  final eintraege = <int>[];
  final angebote = <Kaestchenangebot>[];
}

/// Wie viele Überträge offen sind: [eintraege] im Sammeldialog (0, solange
/// höchstens ein Konto einen Anfangsstand hat), [zeilenJeKonto] die offenen
/// Zeilen je Konto, die als Übertrag zurückgehalten sind (ohne gleichen
/// Umsatz), [zeilen] deren Summe.
typedef OffeneUebertraege = ({int eintraege, Map<int, int> zeilenJeKonto, int zeilen});

OffeneUebertraege offeneUebertraege(Uebertragslage lage, Map<int, Zuordnung> alle) {
  if (!lage.mehrereKonten) return (eintraege: 0, zeilenJeKonto: const {}, zeilen: 0);
  final jeKonto = <int, int>{};
  var zeilen = 0;
  for (final zeile in lage.zeilen) {
    final z = alle[zeile.id];
    if (z == null || !(_mitPaar(z) || _ohneAndereSeite(z))) continue;
    jeKonto[zeile.kontoId] = (jeKonto[zeile.kontoId] ?? 0) + 1;
    zeilen++;
  }
  final eintraege = lage.mehrereMitAnfangsstand
      ? sammeldialog(lage, alle).fold<int>(0, (n, g) => n + g.eintraege.length)
      : 0;
  return (eintraege: eintraege, zeilenJeKonto: jeKonto, zeilen: zeilen);
}

// ---------------------------------------------------------------------------
// Verbinden mit einer vorhandenen Bewegung
// ---------------------------------------------------------------------------

/// Was sich ändert, wenn die Buchung [buchungId] ohne Gegenbuchung mit der
/// vorhandenen Bewegung [bewegung] auf ihrem Gegenkonto verbunden wird. Nur
/// die Bewegung ändert sich; sie bekommt das Konto der Buchung als
/// Gegenkonto. Mit [sparrate] bleibt eine Ausgabe eine Ausgabe und eine
/// Zahlung eine Zahlung; sonst wird umgeschichtet.
List<Bewegungsaenderung> verbindenWirkung(Uebertragslage lage, int buchungId, Knoten bewegung,
    {required bool sparrate}) {
  final i = _index(lage);
  final kb = i.buchungen[buchungId]!.kontoId;
  if (bewegung.art == Knotenart.zahlung) {
    if (sparrate) return const [];
    return [
      _aenderung(bewegung, Aenderungsart.zahlungZuUmbuchung,
          typ: _umbuchungAbgang, kategorie: _kategorieUmbuchung, gegenkonto: kb),
    ];
  }
  final n = i.buchungen[bewegung.id]!;
  if (n.vorzeichen > 0) {
    if (n.typ == _umbuchungZugang) {
      return [_aenderung(bewegung, Aenderungsart.nurGegenkonto, gegenkonto: kb)];
    }
    return [
      _aenderung(bewegung, Aenderungsart.umstellen,
          typ: _umbuchungZugang,
          kategorie: _kategorieUmbuchung,
          gegenkonto: kb,
          vorherSchreiben: true),
    ];
  }
  if (sparrate || n.typ == _umbuchungAbgang) {
    return [_aenderung(bewegung, Aenderungsart.nurGegenkonto, gegenkonto: kb)];
  }
  return [
    _aenderung(bewegung, Aenderungsart.umstellen,
        typ: _umbuchungAbgang,
        kategorie: _kategorieUmbuchung,
        gegenkonto: kb,
        vorherSchreiben: true),
  ];
}

/// Das Kästchen beim Verbinden der Buchung [buchungId] mit [bewegung]. An
/// einem Zugang das Zugangs-Kästchen (Anlass verbinden). An einer Abbuchung,
/// die eine Sparrate bleibt oder schon „Umbuchung (Abgang)“ ist, ein neues
/// Stichwort aus ihrem Banktext mit ihrer Kategorie bzw. „Umbuchung“ und dem
/// Konto der Buchung als Gegenkonto – null, wenn ihr erstes Stichwort das
/// schon sagt. Wird eine Ausgabe zur „Umbuchung (Abgang)“ umgestellt, gilt
/// [kaestchenUmstellenAbgang]; hier null. An einer Zahlung mit [sparrate]
/// merkt sich ihr Vertrag das Konto als Zielkonto, wenn er keines nennt und
/// das Konto wählbar ist.
Kaestchenangebot? verbindenKaestchen(Uebertragslage lage, Map<int, Zuordnung> alle,
    int buchungId, Knoten bewegung, {required bool sparrate}) {
  final i = _index(lage);
  final kb = i.buchungen[buchungId]!.kontoId;
  if (bewegung.art == Knotenart.zahlung) {
    if (!sparrate) return null;
    final p = i.zahlungen[bewegung.id]!;
    final v = p.kreditrate ? null : lage.vertraege[p.vertrag];
    if (v == null || v.zielkontoId != null || !_zielkontoWaehlbar(lage, kb)) return null;
    return Kaestchenangebot(
      art: Kaestchenart.vertragMerktZielkonto,
      vorgewaehlt: true,
      vertrag: (vertrag: v.name, zielkontoId: kb),
      anzeigetext: v.name,
      genanntesKonto: kb,
    );
  }
  final n = i.buchungen[bewegung.id]!;
  if (n.vorzeichen > 0) {
    return kaestchenZugang(lage, alle,
        zu: bewegung, gegenkonto: kb, anlass: Kaestchenanlass.verbinden);
  }
  if (!sparrate && n.typ != _umbuchungAbgang) return null;
  // Wie die anderen Kästchen mit neuem Stichwort: ohne eigenen Banktext
  // und auf ein geschlossenes Konto gibt es keines.
  if (lage.konto(kb)?.geschlossenAm != null ||
      ohneText((text: n.text, kategorie: n.kategorie))) {
    return null;
  }
  final kategorie = sparrate ? n.kategorie : _kategorieUmbuchung;
  final s = _erstes(lage, n.text);
  if (s != null &&
      s.ziel == Importziel.haushaltsbuch &&
      s.gegenkontoId == kb &&
      s.kategorie == kategorie) {
    return null;
  }
  final text = n.text.trim();
  if (festeWoerter(text).isEmpty) return null;
  final t = maskiert(text);
  final ohneStelle = (
    ersetztId: null,
    vorId: s?.id,
    stichwort: t,
    kategorie: kategorie,
    ziel: Importziel.haushaltsbuch,
    vertrag: null,
    gegenkontoId: kb,
    nurText: true,
    keinUebertrag: false,
    zuordnungVonId: null,
  );
  final Stichwortaenderung neu = (
    ersetztId: einfuegestelle(lage.stichworte, ohneStelle, s),
    vorId: ohneStelle.vorId,
    stichwort: t,
    kategorie: kategorie,
    ziel: Importziel.haushaltsbuch,
    vertrag: null,
    gegenkontoId: kb,
    nurText: true,
    keinUebertrag: false,
    zuordnungVonId: null,
  );
  final treffer = traefeAnders(lage, alle, neu, Pruefart.abgang,
      ausgenommen: {bewegung},
      gegenkonto: kb,
      kontoAb: n.kontoId,
      kategorie: kategorie,
      grenzeVor: lage.konto(kb)?.anfangsstandAm);
  return Kaestchenangebot(
    art: Kaestchenart.neuesStichwortAbgang,
    vorgewaehlt: treffer.isEmpty,
    grund: treffer.isEmpty
        ? null
        : GrundAndersGebucht(treffer: treffer.first, weitere: treffer.length - 1),
    stichwort: neu,
    anzeigetext: anzeigetext(t),
    genanntesKonto: kb,
    kategorie: kategorie,
  );
}
