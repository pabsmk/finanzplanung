// Abgleich der Überträge mit den Daten einer unabhängigen Vergleichsrechnung
// (test/fixtures/uebertraege_vergleich.jsonl.gz). Je Schritt baut der Test aus
// dem Zustand vor der Handlung die Lage und vergleicht die Rückgaben der
// reinen Funktionen mit den erwarteten Werten. Er spielt keine Handlung nach.
import 'dart:convert';
import 'dart:io';

import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:flutter_test/flutter_test.dart';

/// Die Felder von `erwartet`, die der Test vergleicht: alle Felder der Daten.
/// Dass keines fehlt, hält der Test „vergleicht alle Felder der Daten“ fest.
const _verglichen = [
  'paare',
  'einordnung',
  'erklaerungsgrad',
  'ziele',
  'vorwahl_zeilendialog',
  'sammeldialog.eintraege',
  'kaestchen',
  'vorwahl_zeilendialog.kaestchen_vorgewaehlt',
  'sammeldialog.kaestchen',
  'gegenbuchung_fehlt',
  'wege',
];

/// Schritte, die der Test bewusst überspringt: Nummer des Falls, Nummer des
/// Schritts (null: der ganze Fall) und Begründung. Kein Schritt ist
/// auszunehmen.
const _ausgenommen = <({int fall, int? schritt, String begruendung})>[];

typedef _Json = Map<String, dynamic>;

DateTime _datum(Object? wert) {
  final d = DateTime.parse(wert as String);
  return DateTime.utc(d.year, d.month, d.day);
}

DateTime? _datumOderNull(Object? wert) => wert == null ? null : _datum(wert);

Knoten _knoten(Object? wert) {
  final paar = wert as List;
  return (art: Knotenart.values.byName(paar[0] as String), id: paar[1] as int);
}

List<_Json> _liste(Object? wert) => (wert as List).cast<_Json>();

/// Die Lage aus dem Zustand vor der Handlung und den Kategorienlisten des Falls.
Uebertragslage _lage(_Json fall, _Json zustand) => Uebertragslage(
      konten: [
        for (final k in _liste(zustand['konten']))
          (
            id: k['id'] as int,
            bestand: k['bestand'] as bool,
            name: k['name'] as String,
            art: k['art'] as String,
            hatAnfangsstand: k['hat_anfangsstand'] as bool,
            anfangsstandAm: _datumOderNull(k['anfangsstand_am']),
            geschlossenAm: _datumOderNull(k['geschlossen_am']),
            hauptkonto: k['hauptkonto'] as bool,
            position: k['position'] as int,
          ),
      ],
      stichworte: [
        for (final s in _liste(zustand['stichworte']))
          (
            id: s['id'] as int,
            position: s['position'] as int,
            stichwort: s['stichwort'] as String,
            kategorie: s['kategorie'] as String,
            ziel: Importziel.values.byName(s['ziel'] as String),
            vertrag: s['vertrag'] as String?,
            kredit: s['kredit'] as bool,
            gegenkontoId: s['gegenkonto_id'] as int?,
            nurText: s['nur_text'] as bool,
            keinUebertrag: s['kein_uebertrag'] as bool,
          ),
      ],
      vertraege: {
        for (final v in _liste(zustand['vertraege']))
          v['name'] as String: (
            name: v['name'] as String,
            kategorie: v['kategorie'] as String,
            zielkontoId: v['zielkonto_id'] as int?,
          ),
      },
      buchungen: [
        for (final b in _liste(zustand['buchungen']))
          (
            id: b['id'] as int,
            kontoId: b['konto_id'] as int,
            datum: _datum(b['datum']),
            cent: b['cent'] as int,
            typ: b['typ'] as String,
            vorzeichen: kontovorzeichen(b['typ'] as String),
            kategorie: b['kategorie'] as String,
            gegenkontoId: b['gegenkonto_id'] as int?,
            text: b['text'] as String,
          ),
      ],
      zahlungen: [
        for (final z in _liste(zustand['zahlungen']))
          (
            id: z['id'] as int,
            kontoId: z['konto_id'] as int,
            datum: _datum(z['datum']),
            cent: z['cent'] as int,
            zufluss: z['zufluss'] as bool?,
            vertrag: z['vertrag'] as String,
            kreditrate: z['kreditrate'] as bool,
            text: z['text'] as String,
          ),
      ],
      zeilen: [
        for (final z in _liste(zustand['zeilen']))
          (
            id: z['id'] as int,
            kontoId: z['konto_id'] as int,
            datum: _datum(z['datum']),
            betrag: (z['cent'] as int) / 100,
            text: z['text'] as String,
            kategorieManuell: z['kategorie_manuell'] as String,
            gegenkontoManuell: z['gegenkonto_manuell'] as int?,
          ),
      ],
      belegt: {for (final n in zustand['belegt'] as List) _knoten(n)},
      einlesezeitraeume: [
        for (final e in _liste(zustand['einlesezeitraeume']))
          (kontoId: e['konto_id'] as int, von: _datum(e['von']), bis: _datum(e['bis'])),
      ],
      einnahmen: (fall['einnahmen'] as List).cast<String>(),
      ausgaben: (fall['ausgaben'] as List).cast<String>(),
      stichtag: _datum(zustand['stichtag']),
      abgeschlosseneJahre: {for (final j in zustand['abgeschlossene_jahre'] as List) j as int},
    );

/// Die Regel für Importzeilen wie im Kontoimport, auf den Stichwörtern und
/// Verträgen der Lage.
Grundregel Function(Zeilenkern, Stichwortkern?, bool) _grundregel(Uebertragslage lage) {
  final stichworte = {
    for (final s in lage.stichworte)
      s.id: StichwortZeile(
        id: s.id,
        position: s.position,
        stichwort: s.stichwort,
        kategorie: s.kategorie,
        ziel: s.ziel.bezeichnung,
        zahlungsart: s.kredit
            ? zahlungsartKreditrate
            : s.vertrag != null
                ? zahlungsartVertrag
                : '',
        zuordnung: s.vertrag,
        gegenkontoId: s.gegenkontoId,
        nurText: s.nurText,
        keinUebertrag: s.keinUebertrag,
      ),
  };
  final ziele = [
    for (final v in lage.vertraege.values)
      Zahlungsziel(name: v.name, kredit: v.kategorie == buchungskategorieKreditraten),
  ];
  return (zeile, s, bereitsErfasst) => grundregelFuer(
        umsatz: Umsatz(
          buchungstag: zeile.datum,
          text: zeile.text,
          betrag: zeile.betrag,
          kategorieManuell: zeile.kategorieManuell,
        ),
        stichwort: s == null ? null : stichworte[s.id],
        bereitsErfasst: bereitsErfasst,
        einnahmen: lage.einnahmen,
        ausgaben: lage.ausgaben,
        ziele: ziele,
      );
}

List<Object?>? _knotenwert(Knoten? n) => n == null ? null : [n.art.name, n.id];

/// Der Gruppenschlüssel in der Form der Daten, mit allen acht Schlüsseln.
_Json _gruppenwert(Gruppenschluessel g) => {
      'art': g.art.name,
      'konto_ab': g.kontoAb,
      'konto_zu': g.kontoZu,
      'stichwort_ab': g.stichwortAb,
      'stichwort_zu': g.stichwortZu,
      'zeile_id': g.zeileId,
      'konto': g.konto,
      'stichwort': g.stichwort,
    };

/// Das Konto der Seite [n] in der Lage.
int _kontoVon(Uebertragslage lage, Knoten n) => switch (n.art) {
      Knotenart.zeile => lage.zeilen.firstWhere((z) => z.id == n.id).kontoId,
      Knotenart.buchung => lage.buchungen.firstWhere((b) => b.id == n.id).kontoId,
      Knotenart.zahlung => lage.zahlungen.firstWhere((p) => p.id == n.id).kontoId,
    };

/// Ein Schritt: Lage, Zustand, Art und Eingabe der Handlung und die
/// Einordnung, die erst bei Bedarf und dann nur einmal gerechnet wird.
class _Schritt {
  _Schritt(this.lage, this.zustand, this.art, this.eingabe);

  final Uebertragslage lage;
  final _Json zustand;
  final String art;
  final _Json? eingabe;

  late final Map<int, Zuordnung> alle = einordnen(
    lage,
    genauErfasst: {for (final i in zustand['genau_erfasst'] as List) i as int},
    grundregel: _grundregel(lage),
    ausgenommen: {for (final i in zustand['ausgenommen'] as List) i as int},
  );

  /// Die Eingaben von „Gegenbuchung fehlt“ und der Wege aus dem Zustand.
  late final List<Fehlbuchung> fehlbuchungen = [
    for (final b in _liste(zustand['buchungen']))
      (
        id: b['id'] as int,
        kontoId: b['konto_id'] as int,
        gegenkontoId: b['gegenkonto_id'] as int?,
        typ: b['typ'] as String,
        vorzeichen: kontovorzeichen(b['typ'] as String),
        datum: _datum(b['datum']),
        cent: b['cent'] as int,
        kategorie: b['kategorie'] as String,
        text: b['text'] as String,
      ),
  ];
  late final List<Fehlzahlung> fehlzahlungen = [
    for (final z in _liste(zustand['zahlungen']))
      (
        id: z['id'] as int,
        kontoId: z['konto_id'] as int,
        datum: _datum(z['datum']),
        cent: z['cent'] as int,
        zufluss: z['zufluss'] as bool?,
        vertrag: z['vertrag'] as String,
        zielkontoId: lage.vertraege[z['vertrag'] as String]?.zielkontoId,
        kreditrate: z['kreditrate'] as bool,
        text: z['text'] as String,
      ),
  ];
  late final Map<int, Fehlkonto> fehlkonten = {
    for (final k in _liste(zustand['konten']))
      k['id'] as int: (
        id: k['id'] as int,
        art: k['art'] as String,
        anfangsstandAm: _datumOderNull(k['anfangsstand_am']),
        geschlossenAm: _datumOderNull(k['geschlossen_am']),
        zielkontoWaehlbar: k['art'] == kontoartTagesgeld &&
            k['hat_anfangsstand'] as bool &&
            k['geschlossen_am'] == null,
      ),
  };
  late final List<Umbuchungspaar> paare = paareDerLage(lage);
}

/// Die Einordnung einer Zeile in der Form der Daten; ohne den Grad der
/// Zuteilung und ohne `erklaert` und `eindeutig` an einer mehrdeutigen Zeile,
/// die die Vergleichsrechnung dort nicht rechnet.
_Json _einordnungswert(Zuordnung z) {
  final t = z.zuteilung;
  return {
    'zeile_id': z.zeileId,
    'stufenname': z.stufenname,
    'status': z.status.name,
    'typ': z.typ,
    'kategorie': z.kategorie,
    'ziel': z.ziel.name,
    'vertrag': z.vertrag,
    'grund': z.grund.name,
    'vertragspartner': z.vertragspartner,
    'gegenkonto_id': z.gegenkontoId,
    'halt': z.halt.name,
    'gegenkonto_wie_frueher': z.gegenkontoWieFrueher,
    'zuteilung': t == null
        ? null
        : {
            'mehrdeutig': t.mehrdeutig,
            'kandidat': _knotenwert(t.kandidat),
            if (!t.mehrdeutig) 'erklaert': t.erklaert,
            if (!t.mehrdeutig) 'eindeutig': t.eindeutig,
            'kandidaten': [for (final k in t.kandidaten) _knotenwert(k)],
          },
    'paarart': z.paarart?.name,
    'kandidat': _knotenwert(t == null || t.mehrdeutig ? null : t.kandidat),
    'stichwort': z.stichwort?.id,
    'aus_stufe7': z.ausStufe7,
    'fenster_zwilling': _knotenwert(z.fensterZwilling),
    'gleicher_umsatz': [for (final k in z.gleicherUmsatz) _knotenwert(k)],
    'zuordnung_uebernehmbar': zuordnungUebernehmbar(z),
  };
}

/// Die erwartete Einordnung einer Zeile mit denselben Schlüsseln wie
/// [_einordnungswert].
_Json _einordnungSoll(_Json e) {
  final t = e['zuteilung'] as _Json?;
  final mehrdeutig = t != null && t['mehrdeutig'] as bool;
  return {
    for (final MapEntry(:key, :value) in e.entries)
      if (key != 'erklaerungsgrad') key: value,
    'zuteilung': t == null
        ? null
        : {
            'mehrdeutig': t['mehrdeutig'],
            'kandidat': t['kandidat'],
            if (!mehrdeutig) 'erklaert': t['erklaert'],
            if (!mehrdeutig) 'eindeutig': t['eindeutig'],
            'kandidaten': t['kandidaten'],
          },
  };
}

/// Die grobe Art eines Kästchens in der Form der Daten.
String _artGrob(Kaestchenart art) => switch (art) {
      Kaestchenart.neuesStichwortAbgang ||
      Kaestchenart.neuesStichwortZugang ||
      Kaestchenart.neuesStichwortNieUebertrag =>
        'neu',
      Kaestchenart.stichwortWirdUmbuchung ||
      Kaestchenart.stichwortMerktKontoAbgang ||
      Kaestchenart.stichwortMerktKontoZugang ||
      Kaestchenart.stichwortWechseltKonto =>
        'ersetzen',
      Kaestchenart.vertragMerktZielkonto || Kaestchenart.vertragWechseltZielkonto => 'zielkonto',
    };

/// Der Grund eines Kästchens mit den fünf Schlüsseln der Daten.
_Json _grundwert(Kaestchengrund? g) => {
      'grund': switch (g) {
        null => null,
        GrundAndersGebucht() => 'andersGebucht',
        GrundAbbuchungenVomKontoSelbst() => 'abbuchungenVomKontoSelbst',
        GrundEingangAufBisherigemKonto() => 'eingangAufBisherigemKonto',
      },
      'treffer': g is GrundAndersGebucht ? _knotenwert(g.treffer) : null,
      'weitere': g is GrundAndersGebucht ? g.weitere : null,
      'anzahl': g is GrundAbbuchungenVomKontoSelbst ? g.anzahl : null,
      'konto': g is GrundAbbuchungenVomKontoSelbst ? g.konto : null,
    };

/// Die Stichwortänderung in der Form der Daten, ohne `position` (die
/// Änderung hat kein solches Feld); [mitStelle] mit `ersetzt_id` und `vor_id`.
_Json? _stichwortwert(Stichwortaenderung? s, {bool mitStelle = true}) => s == null
    ? null
    : {
        if (mitStelle) 'ersetzt_id': s.ersetztId,
        if (mitStelle) 'vor_id': s.vorId,
        'stichwort': s.stichwort,
        'kategorie': s.kategorie,
        'ziel': s.ziel.name,
        'vertrag': s.vertrag,
        'gegenkonto_id': s.gegenkontoId,
        'nur_text': s.nurText,
        'kein_uebertrag': s.keinUebertrag,
      };

/// Die erwartete Stichwortänderung mit denselben Schlüsseln wie [_stichwortwert].
_Json? _stichwortSoll(Object? wert, {bool mitStelle = true}) {
  if (wert == null) return null;
  final s = wert as _Json;
  return {
    for (final MapEntry(:key, :value) in s.entries)
      if (key != 'position' && (mitStelle || (key != 'ersetzt_id' && key != 'vor_id')))
        key: value,
  };
}

/// Ein Aufruf einer Kästchenfunktion im Schritt: woher die Wahl kommt, welche
/// Funktion mit welchem Anlass an welcher Zeile, das Ergebnis und, für ein
/// Kästchen am Vertrag, das erste Stichwort des Texts, den es betrifft.
typedef _Kaestchenaufruf = ({
  String wahl,
  String funktion,
  String? anlass,
  int zeileId,
  Kaestchenangebot? angebot,
  int? erstesDesTexts,
});

/// Die Kästchen am Paar aus Zeile [zeileId] und [kandidat] bei der Wahl [ziel].
List<_Kaestchenaufruf> _kaestchenAmPaar(_Schritt schritt, String wahl, int zeileId,
    Knoten kandidat, Uebertragsziel ziel, String? kategorie) {
  final lage = schritt.lage;
  if (ziel != Uebertragsziel.umschichten && ziel != Uebertragsziel.sparrate) return const [];
  final (:ab, :zu) = seitenVon(lage, (art: Knotenart.zeile, id: zeileId), kandidat);
  final textAb = switch (ab.art) {
    Knotenart.zeile => lage.zeilen.firstWhere((z) => z.id == ab.id).text,
    Knotenart.buchung => lage.buchungen.firstWhere((b) => b.id == ab.id).text,
    Knotenart.zahlung => lage.zahlungen.firstWhere((p) => p.id == ab.id).text,
  };
  return [
    (
      wahl: wahl,
      funktion: 'kaestchenAbgang',
      anlass: 'paarwahl',
      zeileId: zeileId,
      angebot: kaestchenAbgang(lage, schritt.alle, ab, zu, ziel, kategorie: kategorie),
      erstesDesTexts: erstesStichwort(textAb, lage.stichworte)?.id,
    ),
    (
      wahl: wahl,
      funktion: 'kaestchenZugang',
      anlass: 'paarwahl',
      zeileId: zeileId,
      angebot: kaestchenZugang(lage, schritt.alle,
          zu: zu, gegenkonto: _kontoVon(lage, ab), anlass: Kaestchenanlass.paarwahl),
      erstesDesTexts: null,
    ),
  ];
}

/// Alle Kästchen, die der Schritt anbietet: die der Wahl des Schritts (Ziel
/// mit Kandidat oder Handwahl) und die jeder Vorwahl im Zeilendialog.
List<_Kaestchenaufruf> _kaestchenDesSchritts(_Schritt schritt) {
  final lage = schritt.lage;
  final aufrufe = <_Kaestchenaufruf>[];
  final e = schritt.eingabe;
  if (schritt.art == 'ziel' && e != null && e['kandidat'] != null) {
    aufrufe.addAll(_kaestchenAmPaar(schritt, 'eingabe', e['zeile_id'] as int,
        _knoten(e['kandidat']), Uebertragsziel.values.byName(e['ziel'] as String),
        e['kategorie'] as String?));
  }
  if (schritt.art == 'handwahl' && e != null) {
    final id = e['zeile_id'] as int;
    final zeile = lage.zeilen.firstWhere((z) => z.id == id);
    final gegenkonto = e['gegenkonto'] as int?;
    final umbuchung = e['kategorie'] == 'Umbuchung';
    if (umbuchung && zeile.betrag > 0 && gegenkonto != null) {
      aufrufe.add((
        wahl: 'eingabe',
        funktion: 'kaestchenZugang',
        anlass: 'handwahl',
        zeileId: id,
        angebot: kaestchenZugang(lage, schritt.alle,
            zu: (art: Knotenart.zeile, id: id),
            gegenkonto: gegenkonto,
            anlass: Kaestchenanlass.handwahl),
        erstesDesTexts: null,
      ));
    }
    if (umbuchung && zeile.betrag < 0 && gegenkonto != null && gegenkonto != zeile.kontoId) {
      aufrufe.add((
        wahl: 'eingabe',
        funktion: 'kaestchenUmstellenAbgang',
        anlass: null,
        zeileId: id,
        angebot: kaestchenUmstellenAbgang(lage, schritt.alle,
            seite: (art: Knotenart.zeile, id: id), gegenkonto: gegenkonto),
        erstesDesTexts: null,
      ));
    }
    // Das Kästchen der Handwahl „Umbuchung“ gibt es nur bei dieser Kategorie;
    // bei jeder anderen steht keines in den Daten.
    aufrufe.add((
      wahl: 'eingabe',
      funktion: 'kaestchenHandwahlUmbuchung',
      anlass: 'handwahl',
      zeileId: id,
      angebot: umbuchung ? kaestchenHandwahlUmbuchung(lage, schritt.alle, id) : null,
      erstesDesTexts: erstesStichwort(zeile.text, lage.stichworte)?.id,
    ));
  }
  for (final id in schritt.alle.keys.toList()..sort()) {
    final z = schritt.alle[id]!;
    if (z.halt != Halt.moeglich) continue;
    final ziel = vorwahlZeilendialog(lage, schritt.alle, id).ziel;
    if (ziel == null) continue;
    aufrufe.addAll(_kaestchenAmPaar(schritt, 'vorwahl', id, z.zuteilung!.kandidat!, ziel, null));
  }
  return aufrufe;
}

/// Vergleicht ein Kästchen mit seinem Eintrag in `erwartet.kaestchen` nach der
/// Spalte „Verglichen“ seiner Funktion.
void _vergleicheKaestchen(_Kaestchenaufruf a, _Json soll, String stelle) {
  final k = a.angebot;
  if (k == null) {
    fail('$stelle: erwartet ein Kästchen, gerechnet keines');
  }
  expect(k.vorgewaehlt, soll['vorgewaehlt'], reason: '$stelle.vorgewaehlt');
  if (a.funktion == 'kaestchenHandwahlUmbuchung') {
    expect(k.stichwort?.ersetztId ?? (k.vertrag != null ? a.erstesDesTexts : null),
        soll['erstes_stichwort'],
        reason: '$stelle.erstes_stichwort');
    return;
  }
  final grund = _grundwert(k.grund);
  for (final schluessel in grund.keys) {
    expect(grund[schluessel], soll[schluessel], reason: '$stelle.$schluessel');
  }
  expect(_stichwortwert(k.stichwort), _stichwortSoll(soll['stichwort']),
      reason: '$stelle.stichwort');
  if (a.funktion != 'kaestchenAbgang') {
    expect(k.stichwort?.vorId, soll['erstes_stichwort'], reason: '$stelle.erstes_stichwort');
    return;
  }
  final grob = _artGrob(k.art);
  expect(grob, soll['art_grob'], reason: '$stelle.art_grob');
  final v = k.vertrag;
  expect(v == null ? null : {'vertrag': v.vertrag, 'zielkonto_id': v.zielkontoId}, soll['vertrag'],
      reason: '$stelle.vertrag');
  final erstes = switch (grob) {
    'neu' => k.stichwort?.vorId,
    'ersetzen' => k.stichwort?.ersetztId,
    _ => a.erstesDesTexts,
  };
  expect(erstes, soll['erstes_stichwort'], reason: '$stelle.erstes_stichwort');
}

/// Die Funktion, die ein Kästchen am Gruppenende anbietet, nach seiner Art.
String _funktionAmGruppenende(Kaestchenart art) =>
    art == Kaestchenart.neuesStichwortZugang ? 'kaestchenZugang' : 'kaestchenAbgang';

/// Vergleicht ein Feld von `erwartet` mit der Rechnung im Schritt [schritt].
void _vergleiche(String feld, _Schritt schritt, _Json erwartet, String wo) {
  final lage = schritt.lage;
  switch (feld) {
    case 'einordnung':
      final soll = _liste(erwartet['einordnung']);
      expect(schritt.alle.keys.toList()..sort(), [for (final e in soll) e['zeile_id']],
          reason: '$wo, Feld einordnung: eingeordnete Zeilen');
      for (final e in soll) {
        final id = e['zeile_id'] as int;
        final ist = _einordnungswert(schritt.alle[id]!);
        final erwartetWert = _einordnungSoll(e);
        for (final schluessel in erwartetWert.keys) {
          expect(ist[schluessel], erwartetWert[schluessel],
              reason: '$wo, Zeile $id, Feld einordnung.$schluessel');
        }
        expect(ist.keys.toSet(), erwartetWert.keys.toSet(),
            reason: '$wo, Zeile $id, Schlüssel von einordnung');
      }
    case 'erklaerungsgrad':
      for (final e in _liste(erwartet['einordnung'])) {
        final id = e['zeile_id'] as int;
        final kandidat = e['kandidat'] == null ? null : _knoten(e['kandidat']);
        final zeile = lage.zeilen.firstWhere((z) => z.id == id);
        final gerechnet = kandidat == null
            ? null
            : [
                erklaerungsgrad(
                    lage, (art: Knotenart.zeile, id: id), _kontoVon(lage, kandidat)),
                erklaerungsgrad(lage, kandidat, zeile.kontoId),
              ];
        expect(gerechnet, e['erklaerungsgrad'],
            reason: '$wo, Zeile $id, Feld einordnung.erklaerungsgrad');
      }
    case 'paare':
      final gerechnet = [
        for (final p in paareDerLage(lage))
          (p.buchungId, p.andereId, p.andereIstZahlung, p.weit),
      ];
      final soll = [
        for (final p in _liste(erwartet['paare']))
          (
            p['buchung_id'] as int,
            p['andere_id'] as int,
            p['andere_ist_zahlung'] as bool,
            p['weit'] as bool,
          ),
      ];
      expect(gerechnet, unorderedEquals(soll), reason: '$wo, Feld paare');
    case 'ziele':
      final soll = _liste(erwartet['ziele']);
      final mitPaar = [
        for (final z in schritt.alle.values)
          if (z.halt == Halt.moeglich || z.halt == Halt.mehrdeutig) z,
      ]..sort((a, b) => a.zeileId - b.zeileId);
      expect(
          [
            for (final e in soll)
              if (e['kandidat'] != null) [e['zeile_id'], e['kandidat']],
          ],
          [
            for (final z in mitPaar)
              for (final k in z.zuteilung!.kandidaten) [z.zeileId, _knotenwert(k)],
          ],
          reason: '$wo, Feld ziele: Zeilen und Kandidaten');
      for (final e in soll) {
        if (e['kandidat'] == null) continue;
        final id = e['zeile_id'] as int;
        final kandidat = _knoten(e['kandidat']);
        expect(
            [for (final z in zieleFuer(lage, schritt.alle, id, kandidat: kandidat)) z.name],
            unorderedEquals(e['ziele'] as List),
            reason: '$wo, Zeile $id, Kandidat ${e['kandidat']}, Feld ziele.ziele');
        if (schritt.alle[id]!.halt == Halt.moeglich) {
          expect(vorschlag(lage, id, kandidat)?.name, e['vorschlag'],
              reason: '$wo, Zeile $id, Kandidat ${e['kandidat']}, Feld ziele.vorschlag');
        }
      }
    case 'vorwahl_zeilendialog':
      final soll = _liste(erwartet['vorwahl_zeilendialog']);
      expect([for (final e in soll) e['zeile_id']], [
        for (final z in schritt.alle.values.toList()..sort((a, b) => a.zeileId - b.zeileId))
          if (z.halt == Halt.moeglich) z.zeileId,
      ], reason: '$wo, Feld vorwahl_zeilendialog: Zeilen');
      for (final e in soll) {
        final id = e['zeile_id'] as int;
        final vorwahl = vorwahlZeilendialog(lage, schritt.alle, id);
        expect(vorwahl.ziel?.name, e['ziel'],
            reason: '$wo, Zeile $id, Feld vorwahl_zeilendialog.ziel');
        if (vorwahl.ziel != null) {
          expect(_knotenwert(schritt.alle[id]!.zuteilung!.kandidat), e['kandidat'],
              reason: '$wo, Zeile $id, Feld vorwahl_zeilendialog.kandidat');
        }
      }
    case 'sammeldialog.eintraege':
      final soll = <String, List<_Json>>{};
      for (final e in _liste((erwartet['sammeldialog'] as _Json)['eintraege'])) {
        soll.putIfAbsent(jsonEncode(e['gruppe']), () => []).add(e);
      }
      final gerechnet = {
        for (final g in sammeldialog(lage, schritt.alle))
          jsonEncode(_gruppenwert(g.schluessel)): g.eintraege,
      };
      expect(gerechnet.keys.toSet(), soll.keys.toSet(),
          reason: '$wo, Feld sammeldialog.eintraege: Gruppen');
      for (final MapEntry(key: gruppe, value: eintraege) in soll.entries) {
        final ist = gerechnet[gruppe] ?? const <Sammeleintrag>[];
        expect([for (final e in ist) e.zeileId], [for (final e in eintraege) e['zeile_id']],
            reason: '$wo, Gruppe $gruppe, Feld sammeldialog.eintraege.zeile_id');
        for (var i = 0; i < eintraege.length; i++) {
          final e = eintraege[i];
          final x = ist[i];
          final stelle = '$wo, Gruppe $gruppe, Zeile ${e['zeile_id']}, Feld sammeldialog.eintraege';
          expect(_knotenwert(x.kandidat), e['kandidat'], reason: '$stelle.kandidat');
          final ordnung = e['ordnung'] as _Json;
          expect((x.ordnung.datum, x.ordnung.id), (_datum(ordnung['datum']), ordnung['id']),
              reason: '$stelle.ordnung');
          expect(x.vorwahl?.name, e['vorwahl'], reason: '$stelle.vorwahl');
          if (e['cent'] != null) expect(x.cent, e['cent'], reason: '$stelle.cent');
          if (e['eindeutig'] != null) {
            expect(x.eindeutig, e['eindeutig'], reason: '$stelle.eindeutig');
          }
          if (e['vorwahl_nur_nach_betrag'] != null) {
            expect(x.vorwahlNurNachBetrag, e['vorwahl_nur_nach_betrag'],
                reason: '$stelle.vorwahl_nur_nach_betrag');
          }
        }
      }
    case 'kaestchen':
      final soll = _liste(erwartet['kaestchen']);
      final aufrufe = _kaestchenDesSchritts(schritt);
      final verwendet = <_Json>{};
      for (final a in aufrufe) {
        final passend = [
          for (final e in soll)
            if (e['wahl'] == a.wahl &&
                e['funktion'] == a.funktion &&
                e['anlass'] == a.anlass &&
                e['zeile_id'] == a.zeileId)
              e,
        ];
        final stelle = '$wo, Zeile ${a.zeileId}, ${a.wahl}, ${a.funktion}, Feld kaestchen';
        expect(passend.length, lessThanOrEqualTo(1), reason: '$stelle: Einträge');
        if (passend.isEmpty) {
          expect(a.angebot, isNull, reason: '$stelle: kein Kästchen erwartet');
          continue;
        }
        verwendet.add(passend.single);
        _vergleicheKaestchen(a, passend.single, stelle);
      }
      expect([for (final e in soll) if (!verwendet.contains(e)) e], isEmpty,
          reason: '$wo, Feld kaestchen: Einträge ohne Aufruf');
    case 'vorwahl_zeilendialog.kaestchen_vorgewaehlt':
      for (final e in _liste(erwartet['vorwahl_zeilendialog'])) {
        final id = e['zeile_id'] as int;
        final ziel = vorwahlZeilendialog(lage, schritt.alle, id).ziel;
        bool? vorgewaehlt;
        if (ziel != null) {
          final kandidat = schritt.alle[id]!.zuteilung!.kandidat!;
          final (:ab, :zu) = seitenVon(lage, (art: Knotenart.zeile, id: id), kandidat);
          vorgewaehlt = kaestchenAbgang(lage, schritt.alle, ab, zu, ziel)?.vorgewaehlt ?? false;
        }
        expect(vorgewaehlt, e['kaestchen_vorgewaehlt'],
            reason: '$wo, Zeile $id, Feld vorwahl_zeilendialog.kaestchen_vorgewaehlt');
      }
    case 'sammeldialog.kaestchen':
      final gruppen = sammeldialog(lage, schritt.alle);
      final wahlen = <int, Wahl>{
        for (final g in gruppen)
          for (final e in g.eintraege)
            if (e.vorwahl != null)
              e.zeileId: (
                ziel: e.vorwahl!,
                kandidat: e.kandidat,
                gegenkonto: null,
                kategorie: null,
                keinUebertragAn: null,
              ),
      };
      final soll = <String, List<_Json>>{};
      for (final k in _liste((erwartet['sammeldialog'] as _Json)['kaestchen'])) {
        final schluessel = '${jsonEncode(k['gruppe'])} ${k['ziel']} ${k['funktion']}';
        soll.putIfAbsent(schluessel, () => []).add(k);
      }
      final gerechnet = <String, List<Gruppenkaestchen>>{};
      for (final g in gruppen) {
        for (final k in kaestchenAmGruppenende(lage, schritt.alle, g, wahlen)) {
          final schluessel = '${jsonEncode(_gruppenwert(g.schluessel))} ${k.ziel.name} '
              '${_funktionAmGruppenende(k.erstes.art)}';
          gerechnet.putIfAbsent(schluessel, () => []).add(k);
        }
      }
      expect(gerechnet.keys.toSet(), soll.keys.toSet(),
          reason: '$wo, Feld sammeldialog.kaestchen: Gruppen, Ziele und Seiten');
      for (final MapEntry(key: schluessel, value: liste) in soll.entries) {
        final ist = gerechnet[schluessel] ?? const <Gruppenkaestchen>[];
        expect(ist.length, liste.length,
            reason: '$wo, $schluessel, Feld sammeldialog.kaestchen: Zahl');
        for (var i = 0; i < liste.length && i < ist.length; i++) {
          final s = liste[i];
          final k = ist[i];
          final angebot = mitGruppe(k);
          final stelle = '$wo, $schluessel, Kästchen $i, Feld sammeldialog.kaestchen';
          if (s['art'] != null) expect(angebot.art.name, s['art'], reason: '$stelle.art');
          if (s['art_grob'] != null) {
            expect(_artGrob(angebot.art), s['art_grob'], reason: '$stelle.art_grob');
          }
          expect(k.eintraege, s['eintraege'], reason: '$stelle.eintraege');
          expect(angebot.vorgewaehlt, s['vorgewaehlt'], reason: '$stelle.vorgewaehlt');
          final grob = _artGrob(angebot.art);
          if (grob == 'neu') {
            expect(_stichwortwert(angebot.stichwort, mitStelle: false),
                _stichwortSoll(s['stichwort'], mitStelle: false),
                reason: '$stelle.stichwort');
          }
          if (grob == 'ersetzen') {
            expect(angebot.stichwort?.ersetztId, s['erstes_stichwort'],
                reason: '$stelle.erstes_stichwort');
          }
          final gruende = [
            for (final g in s['gruende_je_eintrag'] as List)
              if (g != null) g as _Json,
          ];
          final grundSoll = gruende.isEmpty ? _grundwert(null) : gruende.first;
          final grund = _grundwert(angebot.grund);
          for (final feld in grund.keys) {
            if (feld == 'weitere' && grundSoll['weitere'] == null && gruende.isNotEmpty) continue;
            expect(grund[feld], grundSoll[feld], reason: '$stelle.$feld');
          }
        }
      }
    case 'gegenbuchung_fehlt':
      expect(
          gegenbuchungFehlt(
            buchungen: schritt.fehlbuchungen,
            paare: schritt.paare,
            konten: schritt.fehlkonten,
            stichtag: lage.stichtag,
          ),
          erwartet['gegenbuchung_fehlt'],
          reason: '$wo, Feld gegenbuchung_fehlt');
    case 'wege':
      final fehlend = (erwartet['gegenbuchung_fehlt'] as List).cast<int>();
      final soll = _liste(erwartet['wege']);
      expect([for (final w in soll) w['buchung_id']], fehlend,
          reason: '$wo, Feld wege: Buchungen');
      for (final w in soll) {
        final id = w['buchung_id'] as int;
        final b = schritt.fehlbuchungen.firstWhere((x) => x.id == id);
        final stelle = '$wo, Buchung $id, Feld wege';
        final angebot = wege(
          b,
          buchungen: schritt.fehlbuchungen,
          zahlungen: schritt.fehlzahlungen,
          paare: schritt.paare,
          konten: schritt.fehlkonten,
          stichtag: lage.stichtag,
          abgeschlosseneJahre: lage.abgeschlosseneJahre,
          stichworte: [
            for (final s in lage.stichworte)
              if (s.ziel == Importziel.haushaltsbuch)
                (gegenkontoId: s.gegenkontoId, kategorie: s.kategorie),
          ],
          ausgaben: lage.ausgaben,
        );
        final bewegungen = verbindbareBewegungen(
          b,
          buchungen: schritt.fehlbuchungen,
          zahlungen: schritt.fehlzahlungen,
          paare: schritt.paare,
          abgeschlosseneJahre: lage.abgeschlosseneJahre,
        );
        final sollBewegungen = w['verbindbare_bewegungen'] as List;
        expect(angebot.verbindenAngeboten, sollBewegungen.isNotEmpty,
            reason: '$stelle.verbinden_angeboten');
        expect(
            [
              for (final n in bewegungen) [n.zahlung ? 'zahlung' : 'buchung', n.id],
            ],
            sollBewegungen,
            reason: '$stelle.verbindbare_bewegungen');
        final sollAngebote = _liste(w['verbindungsangebote']);
        expect([for (final a in sollAngebote) a['bewegung']], sollBewegungen,
            reason: '$stelle.verbindungsangebote: Bewegungen');
        for (final a in sollAngebote) {
          final gewaehlt = _knoten(a['bewegung']);
          final n = bewegungen.firstWhere(
              (x) => x.zahlung == (gewaehlt.art == Knotenart.zahlung) && x.id == gewaehlt.id);
          final ist = verbindungsangebot(b, n,
              buchungen: schritt.fehlbuchungen,
              zahlungen: schritt.fehlzahlungen,
              konten: schritt.fehlkonten);
          expect(ist.sparrateWaehlbar, a['sparrate_waehlbar'],
              reason: '$stelle, Bewegung ${a['bewegung']}, sparrate_waehlbar');
          expect(ist.bietetZielkontoKaestchen, a['bietet_zielkonto_kaestchen'],
              reason: '$stelle, Bewegung ${a['bewegung']}, bietet_zielkonto_kaestchen');
        }
        expect(angebot.vorAnfangsstandAngeboten, w['vor_anfangsstand_angeboten'],
            reason: '$stelle.vor_anfangsstand_angeboten');
        expect(angebot.anlegenFragtSparrate, w['anlegen_fragt_sparrate'],
            reason: '$stelle.anlegen_fragt_sparrate');
        if (angebot.anlegenFragtSparrate) {
          expect(angebot.anlegenKategorieVorbelegt, w['anlegen_kategorie_vorbelegt'],
              reason: '$stelle.anlegen_kategorie_vorbelegt');
        }
        expect(
            weitereOhneGegenbuchung(b,
                fehlend: fehlend,
                buchungen: schritt.fehlbuchungen,
                konten: schritt.fehlkonten,
                sparrate: w['anlegen_fragt_sparrate'] as bool ? true : null),
            w['weitere_ohne_gegenbuchung'],
            reason: '$stelle.weitere_ohne_gegenbuchung');
      }
    default:
      throw StateError('Für das Feld $feld gibt es keinen Vergleich.');
  }
}

void main() {
  final roh = File('test/fixtures/uebertraege_vergleich.jsonl.gz').readAsBytesSync();
  final zeilen = utf8.decode(GZipCodec().decode(roh)).split('\n');
  final kopf = jsonDecode(zeilen.first) as _Json;
  final faelle = [
    for (final z in zeilen.skip(1))
      if (z.isNotEmpty) jsonDecode(z) as _Json,
  ];
  final alleSchritte = faelle.fold<int>(0, (n, f) => n + (f['schritte'] as List).length);

  test('Kopf der Vergleichsdaten und Zahl der Fälle und Schritte', () {
    expect(kopf['format'], 1);
    expect(zeilen.last, isEmpty, reason: 'Die Datei endet mit einem Zeilenumbruch.');
    expect(faelle, hasLength(kopf['faelle'] as int));
    expect(alleSchritte, kopf['schritte'] as int);
    expect(faelle, hasLength(267));
    expect(alleSchritte, 3659);
    expect([for (final f in faelle) f['nr']], [for (var nr = 1; nr <= faelle.length; nr++) nr]);
  });

  test('vergleicht alle Felder der Daten', () {
    expect(
        _verglichen.toSet(),
        {
          'einordnung',
          'erklaerungsgrad',
          'ziele',
          'vorwahl_zeilendialog',
          'vorwahl_zeilendialog.kaestchen_vorgewaehlt',
          'sammeldialog.eintraege',
          'sammeldialog.kaestchen',
          'kaestchen',
          'paare',
          'gegenbuchung_fehlt',
          'wege',
        });
    expect(_verglichen, hasLength(_verglichen.toSet().length));
    // Jeder Schlüssel, den die Daten erwarten, hat einen Vergleich.
    final oben = {for (final f in _verglichen) f.split('.').first};
    final sammeldialog = {
      for (final f in _verglichen)
        if (f.startsWith('sammeldialog.')) f.substring('sammeldialog.'.length),
    };
    for (final fall in faelle) {
      for (final schritt in _liste(fall['schritte'])) {
        final erwartet = schritt['erwartet'] as _Json;
        final wo = 'Fall ${fall['nr']}, Schritt ${schritt['nr']}';
        expect(oben.containsAll(erwartet.keys), isTrue, reason: '$wo: ${erwartet.keys}');
        expect(sammeldialog.containsAll((erwartet['sammeldialog'] as _Json).keys), isTrue,
            reason: '$wo: sammeldialog');
      }
    }
  });

  var uebersprungen = 0;
  final mitTrotzdem = <(int, int)>[];
  for (final fall in faelle) {
    final nr = fall['nr'] as int;
    group('Fall $nr – ${fall['fall']}', () {
      for (final schritt in _liste(fall['schritte'])) {
        final snr = schritt['nr'] as int;
        final zustand = schritt['zustand_davor'] as _Json;
        if ((zustand['trotzdem'] as List).isNotEmpty) mitTrotzdem.add((nr, snr));
        final ausnahme = [
          for (final a in _ausgenommen)
            if (a.fall == nr && (a.schritt == null || a.schritt == snr)) a.begruendung,
        ];
        if (ausnahme.isNotEmpty) uebersprungen++;
        test('Schritt $snr', skip: ausnahme.isEmpty ? false : ausnahme.first, () {
          final wo = 'Fall $nr, Schritt $snr';
          final lage = _lage(fall, zustand);
          expect(lage.konten, hasLength((zustand['konten'] as List).length), reason: wo);
          final erwartet = schritt['erwartet'] as _Json;
          final rechnung =
              _Schritt(lage, zustand, schritt['art'] as String, schritt['eingabe'] as _Json?);
          for (final feld in _verglichen) {
            _vergleiche(feld, rechnung, erwartet, wo);
          }
        });
      }
    });
  }

  test('übersprungen sind genau die Schritte der Liste der Ausnahmen', () {
    var aufDerListe = 0;
    for (final a in _ausgenommen) {
      final fall = faelle.where((f) => f['nr'] == a.fall).toList();
      expect(fall, hasLength(1), reason: 'Fall ${a.fall} steht nicht in den Daten.');
      final schritte = _liste(fall.single['schritte']);
      if (a.schritt == null) {
        aufDerListe += schritte.length;
      } else {
        expect(schritte.where((s) => s['nr'] == a.schritt), hasLength(1),
            reason: 'Fall ${a.fall}, Schritt ${a.schritt} steht nicht in den Daten.');
        aufDerListe++;
      }
    }
    expect(uebersprungen, aufDerListe);
    for (final (fall, schritt) in mitTrotzdem) {
      expect(
          _ausgenommen.any((a) => a.fall == fall && (a.schritt == null || a.schritt == schritt)),
          isTrue,
          reason: 'Fall $fall, Schritt $schritt merkt „trotzdem übernehmen“ und steht nicht auf '
              'der Liste.');
    }
  });
}
