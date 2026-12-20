import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

const giro = 1, tagesgeld = 2, visa = 3, haushalt = 4, giroZwei = 5;

const _abgang = 'Umbuchung (Abgang)';
const _zugang = 'Umbuchung (Zugang)';

final _mappe = Finanzmappe.laden();

Kontoangabe _konto(int id, String name, String art,
        {bool bestand = false,
        bool hauptkonto = false,
        DateTime? anfang,
        bool mitAnfang = true,
        DateTime? geschlossen,
        int? position}) =>
    (
      id: id,
      bestand: bestand,
      name: name,
      art: art,
      hatAnfangsstand: mitAnfang,
      anfangsstandAm: mitAnfang ? anfang ?? tag(2026, 1, 1) : null,
      geschlossenAm: geschlossen,
      hauptkonto: hauptkonto,
      position: position ?? id,
    );

final _giro = _konto(giro, 'Giro', kontoartGirokonto, bestand: true, hauptkonto: true);
final _tagesgeld = _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld);
final _visa = _konto(visa, 'Visa', kontoartKreditkarte);
final _haushalt = _konto(haushalt, 'Haushaltskonto', kontoartGemeinschaftskonto);
final _giroZwei = _konto(giroZwei, 'Giro Partner', kontoartGirokonto);

/// Die Lage mit den üblichen Werten: Stichtag 30.06.2026, Kategorien der
/// Finanzmappe, Konten Giro, Tagesgeld und Visa.
Uebertragslage _lage({
  List<Kontoangabe>? konten,
  List<Stichwortkern> stichworte = const [],
  Map<String, Vertragskern> vertraege = const {},
  List<Buchungskern> buchungen = const [],
  List<Zahlungskern> zahlungen = const [],
  List<Zeilenkern> zeilen = const [],
  Set<Knoten> belegt = const {},
  List<Einlesezeitraum> einlesezeitraeume = const [],
  DateTime? stichtag,
  Set<int> abgeschlosseneJahre = const {},
}) =>
    Uebertragslage(
      konten: konten ?? [_giro, _tagesgeld, _visa],
      stichworte: stichworte,
      vertraege: vertraege,
      buchungen: buchungen,
      zahlungen: zahlungen,
      zeilen: zeilen,
      belegt: belegt,
      einlesezeitraeume: einlesezeitraeume,
      einnahmen: [
        for (final z in _mappe.zeilen('tblKatEinnahmen')) z['Kategorie Einnahmen'] as String,
      ],
      ausgaben: [
        for (final z in _mappe.zeilen('tblKatAusgaben')) z['Kategorie Ausgaben'] as String,
      ],
      stichtag: stichtag ?? tag(2026, 6, 30),
      abgeschlosseneJahre: abgeschlosseneJahre,
    );

Stichwortkern _stichwort(int id, String stichwort, String kategorie,
        {int? position,
        Importziel ziel = Importziel.haushaltsbuch,
        String? vertrag,
        int? gegenkonto,
        bool nurText = false,
        bool keinUebertrag = false}) =>
    (
      id: id,
      position: position ?? id,
      stichwort: stichwort,
      kategorie: kategorie,
      ziel: ziel,
      vertrag: vertrag,
      kredit: false,
      gegenkontoId: gegenkonto,
      nurText: nurText,
      keinUebertrag: keinUebertrag,
    );

/// [betrag] mit Vorzeichen auf dem Konto der Buchung.
Buchungskern _buchung(int id, int konto, DateTime datum, double betrag, String typ,
        {String kategorie = 'Umbuchung', int? gegenkonto, String text = 'Übertrag'}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: centVonBetrag(betrag),
      typ: typ,
      vorzeichen: betrag > 0 ? 1 : -1,
      kategorie: kategorie,
      gegenkontoId: gegenkonto,
      text: text,
    );

int centVonBetrag(double betrag) => (betrag.abs() * 100).round();

Zahlungskern _zahlung(int id, int konto, DateTime datum, double betrag, String vertrag,
        {bool? zufluss, bool kreditrate = false, String text = ''}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: centVonBetrag(betrag),
      zufluss: zufluss,
      vertrag: vertrag,
      kreditrate: kreditrate,
      text: text,
    );

Zeilenkern _zeile(int id, int konto, DateTime datum, double betrag, String text,
        {String kategorieManuell = '', int? gegenkontoManuell}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      betrag: betrag,
      text: text,
      kategorieManuell: kategorieManuell,
      gegenkontoManuell: gegenkontoManuell,
    );

Knoten zeileN(int id) => (art: Knotenart.zeile, id: id);
Knoten buchungN(int id) => (art: Knotenart.buchung, id: id);
Knoten zahlungN(int id) => (art: Knotenart.zahlung, id: id);

/// Die Zuteilung wie bei der Einordnung: Paare, Fenster-Zwillinge, dann über
/// alle Zeilen.
Map<int, Zuteilung> _zuteilung(Uebertragslage lage, {Set<int> genau = const {}}) {
  final (:eng, :alle) = _paarknoten(lage);
  final zwillinge = fensterZwillinge(lage, genauErfasst: genau, engGepaart: eng, inPaar: alle);
  return zuteilung(lage, bereitsErfasst: {...genau, ...zwillinge.keys}, engGepaart: eng);
}

({Set<Knoten> eng, Set<Knoten> alle}) _paarknoten(Uebertragslage lage) {
  final eng = <Knoten>{}, alle = <Knoten>{};
  for (final p in paareDerLage(lage)) {
    final seiten = [
      buchungN(p.buchungId),
      p.andereIstZahlung ? zahlungN(p.andereId) : buchungN(p.andereId),
    ];
    alle.addAll(seiten);
    if (!p.weit) eng.addAll(seiten);
  }
  return (eng: eng, alle: alle);
}

Map<int, Knoten> _zwillinge(Uebertragslage lage, {Set<int> genau = const {}}) {
  final (:eng, :alle) = _paarknoten(lage);
  return fensterZwillinge(lage, genauErfasst: genau, engGepaart: eng, inPaar: alle);
}

/// Ob das zugeteilte Paar der Zeile stimmig ist.
bool _stimmig(Uebertragslage lage, int zeile) {
  final z = _zuteilung(lage)[zeile]!;
  return paarStimmig(lage, zeileN(zeile), z.kandidat!,
      erklaert: z.erklaert, eindeutig: z.eindeutig);
}

const Grundregel _basis = (
  status: Importstatus.neuHaushaltsbuch,
  typ: 'Ausgabe',
  kategorie: 'Lebensmittel',
  ziel: Importziel.haushaltsbuch,
  grund: Kategoriegrund.keiner,
  vertragspartner: false,
  vertrag: null,
);

Zuordnung _zuordnung({required int stufe, bool ueberStufe4 = false}) => Zuordnung(
      zeileId: 7,
      stufe: stufe,
      ueberStufe4: ueberStufe4,
      status: Importstatus.neuHaushaltsbuch,
      typ: 'Ausgabe',
      kategorie: 'Lebensmittel',
      ziel: Importziel.haushaltsbuch,
      vertrag: null,
      grund: Kategoriegrund.keiner,
      uebertragsgrund: null,
      vertragspartner: false,
      gegenkontoId: tagesgeld,
      halt: Halt.moeglich,
      gegenkontoWieFrueher: null,
      zuteilung: (
        mehrdeutig: false,
        kandidat: buchungN(3),
        grad: 2,
        erklaert: true,
        eindeutig: true,
        kandidaten: [buchungN(3)],
      ),
      paarart: Paarart.moeglich,
      stichwort: null,
      basis: _basis,
      ausStufe7: false,
      fensterZwilling: null,
      gleicherUmsatz: const [],
    );

/// Das Stichwort, wie es in der Datenbank steht.
StichwortZeile _stichwortzeile(Stichwortkern s) => StichwortZeile(
      id: s.id,
      position: s.position,
      stichwort: s.stichwort,
      kategorie: s.kategorie,
      ziel: s.ziel.bezeichnung,
      zahlungsart: s.vertrag != null ? zahlungsartVertrag : '',
      zuordnung: s.vertrag,
      gegenkontoId: s.gegenkontoId,
      nurText: s.nurText,
      keinUebertrag: s.keinUebertrag,
    );

/// Die Regel für Importzeilen wie im Kontoimport, mit den Verträgen der Lage
/// und zusätzlich [ziele]; [zielVonHand] nennt das von Hand gewählte Ziel je
/// Zeile.
Grundregel Function(Zeilenkern, Stichwortkern?, bool) _regel(Uebertragslage lage,
    {List<Zahlungsziel> ziele = const [], Map<int, Importziel> zielVonHand = const {}}) {
  final zeilen = {for (final s in lage.stichworte) s.id: _stichwortzeile(s)};
  final alleZiele = [
    ...ziele,
    for (final v in lage.vertraege.values) Zahlungsziel(name: v.name, kredit: false),
  ];
  return (zeile, s, bereitsErfasst) {
    final umsatz = Umsatz(
      buchungstag: zeile.datum,
      text: zeile.text,
      betrag: zeile.betrag,
      kategorieManuell: zeile.kategorieManuell,
      zielManuell: zielVonHand[zeile.id],
    );
    final stichwort = s == null ? null : zeilen[s.id];
    final regel = importregel(
      umsatz: umsatz,
      stichwort: stichwort,
      bereitsErfasst: bereitsErfasst,
      einnahmen: lage.einnahmen,
      ausgaben: lage.ausgaben,
    );
    final zuordnung = zahlungszuordnung(
      umsatz: umsatz,
      stichwort: stichwort,
      ziel: regel.ziel,
      handwahlZahlungsart: '',
      handwahlName: '',
      ziele: alleZiele,
    );
    return (
      status: regel.status,
      typ: regel.typ,
      kategorie: regel.kategorie,
      ziel: regel.ziel,
      grund: regel.grund,
      vertragspartner: regel.vertragspartner,
      vertrag: zuordnung.zuordnung?.name,
    );
  };
}

Map<int, Zuordnung> _einordnen(Uebertragslage lage,
        {Set<int> genau = const {},
        Set<int> ausgenommen = const {},
        Map<int, Importziel> zielVonHand = const {}}) =>
    einordnen(lage,
        genauErfasst: genau,
        grundregel: _regel(lage, zielVonHand: zielVonHand),
        ausgenommen: ausgenommen);

/// Prüft Stufe, Status, Typ, Kategorie, Gegenkonto, Halt, Grund und Anlass
/// des Grunds einer Einordnung.
void _pruefe(
  Zuordnung z, {
  required String stufe,
  Importstatus status = Importstatus.neuHaushaltsbuch,
  String? typ,
  String? kategorie,
  int? gegenkonto,
  Halt halt = Halt.keiner,
  Kategoriegrund grund = Kategoriegrund.keiner,
  Uebertragsgrund? anlass,
}) {
  final ist = (
    stufe: z.stufenname,
    status: z.status,
    typ: z.typ,
    kategorie: z.kategorie,
    gegenkonto: z.gegenkontoId,
    halt: z.halt,
    grund: z.grund,
    anlass: z.uebertragsgrund,
  );
  expect(
      ist,
      (
        stufe: stufe,
        status: status,
        typ: typ,
        kategorie: kategorie,
        gegenkonto: gegenkonto,
        halt: halt,
        grund: grund,
        anlass: anlass,
      ),
      reason: 'Zeile ${z.zeileId}');
}

const _ausgabe = 'Ausgabe';
const _einnahme = 'Einnahme';
const _erstattung = 'Erstattung';

void main() {
  group('Lage', () {
    test('mehrere Konten erst ab zwei, ein geschlossenes zählt mit', () {
      expect(_lage(konten: [_giro]).mehrereKonten, isFalse);
      final alt = _konto(9, 'Alt', kontoartKreditkarte, geschlossen: tag(2026, 3, 31));
      expect(_lage(konten: [_giro, alt]).mehrereKonten, isTrue);
    });

    test('mehrere mit Anfangsstand zählt nur Konten mit Anfangsstand', () {
      expect(_lage().mehrereMitAnfangsstand, isTrue);
      final ohne = _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, mitAnfang: false);
      expect(_lage(konten: [_giro, ohne]).mehrereMitAnfangsstand, isFalse);
      expect(ohne.anfangsstandAm, isNull);
    });

    test('Hauptkonto: offenes Hauptkonto, sonst Konto aus der Umstellung, sonst erstes offenes',
        () {
      expect(_lage().hauptkonto, giro);
      final giroOhne = _konto(giro, 'Giro', kontoartGirokonto, bestand: true);
      expect(_lage(konten: [_tagesgeld, giroOhne]).hauptkonto, giro);
      final giroZu = _konto(giro, 'Giro', kontoartGirokonto,
          bestand: true, hauptkonto: true, geschlossen: tag(2026, 5, 31), position: 1);
      expect(_lage(konten: [giroZu, _visa, _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld,
              position: 2)]).hauptkonto,
          tagesgeld);
      expect(
          _lage(konten: [_konto(giro, 'Giro', kontoartGirokonto, geschlossen: tag(2026, 5, 31))])
              .hauptkonto,
          isNull);
    });

    test('konto nennt das Konto mit dieser id, sonst null', () {
      final lage = _lage();
      expect(lage.konto(visa)?.name, 'Visa');
      expect(lage.konto(99), isNull);
    });
  });

  group('Zuordnung', () {
    test('Stufenname mit und ohne mögliches Paar', () {
      expect(_zuordnung(stufe: 5).stufenname, '5');
      expect(_zuordnung(stufe: 7, ueberStufe4: true).stufenname, '4→7');
    });

    test('copyWith ändert nur Halt, Konto wie früher und gleichen Umsatz', () {
      final alt = _zuordnung(stufe: 7, ueberStufe4: true);
      final neu = alt.copyWith(
          halt: Halt.wieFrueher, gegenkontoWieFrueher: haushalt, gleicherUmsatz: [zahlungN(4)]);
      expect(neu.halt, Halt.wieFrueher);
      expect(neu.gegenkontoWieFrueher, haushalt);
      expect(neu.gleicherUmsatz, [zahlungN(4)]);
      expect(alt.halt, Halt.moeglich);
      expect(alt.gegenkontoWieFrueher, isNull);
      expect(alt.gleicherUmsatz, isEmpty);
      expect(
          [
            neu.zeileId, neu.stufe, neu.ueberStufe4, neu.status, neu.typ, neu.kategorie, //
            neu.ziel, neu.vertrag, neu.grund, neu.uebertragsgrund, neu.vertragspartner,
            neu.gegenkontoId, neu.zuteilung, neu.paarart, neu.stichwort, neu.basis,
            neu.ausStufe7, neu.fensterZwilling,
          ],
          [
            alt.zeileId, alt.stufe, alt.ueberStufe4, alt.status, alt.typ, alt.kategorie,
            alt.ziel, alt.vertrag, alt.grund, alt.uebertragsgrund, alt.vertragspartner,
            alt.gegenkontoId, alt.zuteilung, alt.paarart, alt.stichwort, alt.basis,
            alt.ausStufe7, alt.fensterZwilling,
          ]);
      expect(alt.copyWith().halt, Halt.moeglich);
    });

    test('Kategoriegrund behält die vier alten Werte vorn', () {
      expect(Kategoriegrund.values, [
        Kategoriegrund.keiner,
        Kategoriegrund.kreditratenStichwort,
        Kategoriegrund.kreditratenHandwahl,
        Kategoriegrund.sonstigesFehlt,
        Kategoriegrund.gegenseiteUnklar,
        Kategoriegrund.stichwortWiderspricht,
      ]);
    });
  });

  group('feste Wörter und gleicher Banktext', () {
    test('Paare von Banktexten bis auf wechselnde Angaben', () {
      const paare = <(String, String, bool)>[
        ('Dauerauftrag Sparplan 4', 'Dauerauftrag  Sparplan 11', true),
        ('Max Muster Sparrate April', 'MAX MUSTER SPARRATE Okt 2026', true),
        ('VISA Abrechnung 04', 'VISA Abrechnung Partnerkarte 04', false),
        ('04/2026', '04/2026', false),
        ('Übertrag Tagesgeld 1234567890', 'Übertrag Tagesgeld 9876543210', false),
        ('Sparplan Tagesgeld 02-04-2026', 'Sparplan Tagesgeld 02-05-2026', true),
        ('VISA 4532 XXXX XXXX 1234 Abrechnung', 'VISA 4532 XXXX XXXX 5678 Abrechnung', false),
        (
          'Kreditkartenabrechnung XXXXXXXXXXXX1234 05/06/2026',
          'Kreditkartenabrechnung XXXXXXXXXXXX5678 05/06/2026',
          false,
        ),
        (
          'Dauerauftrag Sparplan MAXXXXL-0426 Bonus XXXX04',
          'Dauerauftrag Sparplan MAXXXXL-0526 Bonus XXXX05',
          true,
        ),
        (
          'EREF+20260403SP SVWZ+Sparplan Tagesgeld',
          'EREF+20260503SP SVWZ+Sparplan Tagesgeld',
          true,
        ),
      ];
      for (final (a, b, gleich) in paare) {
        expect(gleichBisAufWechselndes(a, b), gleich, reason: '„$a“ / „$b“');
        expect(gleichBisAufWechselndes(b, a), gleich, reason: '„$b“ / „$a“');
      }
    });

    test('eine gruppierte Kartennummer ist ein Wort, Daten und kurze Zahlen davor entfallen', () {
      expect(festeWoerter('04 2026 4532 xxxx xxxx 1234 05062026'), ['4532 xxxx xxxx 1234']);
      expect(festeWoerter('Abrechnung 4532 **** **** 1234'), ['abrechnung', '4532 **** **** 1234']);
      expect(festeWoerter('Karte XXXX 1234'), ['karte', 'xxxx 1234']);
    });

    test('Wörter mit Ziffern entfallen, außer Kennnummern', () {
      expect(festeWoerter('Übertrag 1234567890'), ['übertrag', '1234567890']);
      expect(festeWoerter('EREF+20260403SP'), isEmpty);
      expect(festeWoerter('geboren 12011985'), ['geboren']);
      expect(festeWoerter('Bonus maxxxxl-0426'), ['bonus']);
      expect(festeWoerter('Karte xxxxxxxxxxxx1234'), ['karte', 'xxxxxxxxxxxx1234']);
      expect(festeWoerter('Rate ١٢'), ['rate']);
      expect(istKennnummer('1234567890'), isTrue);
      expect(istKennnummer('12011985'), isFalse);
      expect(istKennnummer('ref12011985x1234'), isFalse);
      expect(istKennnummer('ab4xxxx2cd'), isTrue);
    });

    test('Daten in sechs Schreibweisen mit gültigem Kalendertag', () {
      for (final d in [
        '05.06.2026', '2026-06-05', '05/06/2026', '05-06-2026', '20260605', '05062026',
      ]) {
        expect(istDatum(d), isTrue, reason: d);
      }
      for (final d in [
        '31.02.2026', '05.06.1899', '05.06.2100', '2026/06/05', '5.6.2026', '20261305x',
      ]) {
        expect(istDatum(d), isFalse, reason: d);
      }
      expect(istDatum('29.02.2028'), isTrue);
      expect(istDatum('29.02.2026'), isFalse);
    });

    test('Monatsnamen entfallen, „jan“ ohne Punkt und „mai,“ mit Komma bleiben', () {
      expect(festeWoerter('Sparrate Januar Mär. sept okt'), ['sparrate']);
      expect(festeWoerter('Jan Muster mai, Rate'), ['jan', 'muster', 'mai,', 'rate']);
    });

    test('Satzzeichen trennen nicht, Leerraum nach Unicode schon', () {
      expect(festeWoerter('Abrechnung: EREF+2026SP 04/2026'), ['abrechnung:']);
      expect(festeWoerter('  Sparplan Tagesgeld Bonus  '), ['sparplan', 'tagesgeld', 'bonus']);
      expect(festeWoerter('Spar﻿plan'), ['spar﻿plan']);
      expect(gleichBisAufWechselndes('', ''), isFalse);
    });
  });

  group('Stichwort', () {
    test('Maske und Anzeige heben sich auf', () {
      for (final t in ['Abo *Premium*', 'a~b', '?', '~*', '']) {
        expect(anzeigetext(maskiert(t)), t, reason: t);
      }
      expect(maskiert('Abo *Premium*'), 'Abo ~*Premium~*');
      expect(anzeigetext('a~b~~c~?'), 'a~b~c?');
    });

    test('ein Stichwort für genau einen Banktext kennt keine Platzhalter', () {
      final abo = _stichwort(1, maskiert('Abo *Premium*'), 'Freizeit & Urlaub', nurText: true);
      expect(stichwortPasst(abo, 'Abo *Premium*'), isTrue);
      expect(stichwortPasst(abo, 'Abo Gold Premium'), isFalse);
      final stern = _stichwort(2, 'Sparplan*', 'Sparen & Vorsorge', nurText: true);
      expect(stichwortPasst(stern, 'Sparplan Tagesgeld'), isFalse);
      expect(stichwortPasst(_stichwort(3, 'Gehalt', 'Gehalt', nurText: true), ''), isFalse);
      expect(stichwortPasst(_stichwort(4, 'Dauerauftrag Sparplan 4', 'Sparen & Vorsorge',
          nurText: true), 'DAUERAUFTRAG Sparplan 9'), isTrue);
    });

    test('ohne diese Einschränkung wie bisher als Teilwort mit Platzhaltern', () {
      expect(stichwortPasst(_stichwort(1, '*', 'Sonstiges'), ''), isTrue);
      expect(stichwortPasst(_stichwort(2, '', 'Sonstiges'), 'irgendwas'), isFalse);
      expect(stichwortPasst(_stichwort(3, 'Stadt*werke', 'Energie'), 'Stadt Musterwerke'), isTrue);
      expect(stichwortPasst(_stichwort(4, 'rewe', 'Lebensmittel'), 'REWE Markt'), isTrue);
    });

    test('das erste Stichwort nach Position, dann nach id', () {
      final kurz = _stichwort(6, 'Sparplan', 'Sparen & Vorsorge', position: 1);
      final ganz = _stichwort(2, 'Dauerauftrag Sparplan 4', 'Sparen & Vorsorge',
          position: 2, nurText: true);
      expect(erstesStichwort('Dauerauftrag Sparplan 5', [kurz, ganz]), kurz);
      final kurzHinten = _stichwort(6, 'Sparplan', 'Sparen & Vorsorge', position: 3);
      expect(erstesStichwort('Dauerauftrag Sparplan 5', [kurzHinten, ganz]), ganz);
      final gleichePosition = _stichwort(1, 'Sparplan', 'Sonstiges', position: 3);
      expect(erstesStichwort('Sparplan', [kurzHinten, gleichePosition]), gleichePosition);
      expect(erstesStichwort('Lebensmittel', [kurz, ganz]), isNull);
    });

    test('bei völlig gleichem Rang gilt das frühere in der Liste', () {
      final a = _stichwort(1, 'Markt', 'Lebensmittel');
      final b = _stichwort(1, 'Markt', 'Sonstiges');
      expect(erstesStichwort('Markt Nord', [a, b])?.kategorie, 'Lebensmittel');
      expect(erstesStichwort('Markt Nord', [b, a])?.kategorie, 'Sonstiges');
    });

    test('der Text ist genau das Stichwort', () {
      final ganz = _stichwort(1, 'Dauerauftrag Sparplan 4', 'Sparen & Vorsorge', nurText: true);
      expect(textIstGenau(ganz, 'Dauerauftrag Sparplan 5'), isTrue);
      final kurz = _stichwort(2, 'Sparplan', 'Sparen & Vorsorge');
      expect(textIstGenau(kurz, 'Dauerauftrag Sparplan 5'), isFalse);
      expect(textIstGenau(_stichwort(3, 'dauerauftrag sparplan 5', 'Sparen & Vorsorge'),
          ' Dauerauftrag Sparplan 5 '), isTrue);
      expect(textIstGenau(_stichwort(4, maskiert('Abo *Gold*'), 'Sonstiges'), 'abo *gold*'),
          isTrue);
    });

    test('gemeinsame Wörter zählen ab vier Zeichen', () {
      expect(woerterAb4('Überweisung an Café Müller 2026'),
          {'überweisung', 'café', 'müller', '2026'});
      expect(woerterAb4('EREF+2026SP/Abo'), {'eref', '2026sp'});
    });

    test('eine Buchung ohne eigenen Text', () {
      expect(ohneText((text: 'Lebensmittel', kategorie: 'Lebensmittel')), isTrue);
      expect(ohneText((text: '  ', kategorie: 'Lebensmittel')), isTrue);
      expect(ohneText((text: '', kategorie: 'Lebensmittel')), isTrue);
      expect(ohneText((text: 'REWE Markt', kategorie: 'Lebensmittel')), isFalse);
      expect(ohneText((text: 'lebensmittel', kategorie: 'Lebensmittel')), isFalse);
    });
  });

  group('Fenster und Kandidaten', () {
    test('Fenster der Gegenseiten und der Kreditkarte, einschließlich der Grenze', () {
      final lage = _lage();
      expect(gegenseitenfenster(lage, giro, tagesgeld), 5);
      expect(gegenseitenfenster(lage, visa, giro), 10);
      expect(gegenseitenfenster(lage, giro, visa), 10);
      expect(gegenseitenfenster(lage, giro, 99), 5);
      expect(abstandTage(tag(2026, 4, 8), tag(2026, 4, 3)), 5);
      expect(abstandTage(DateTime(2026, 3, 29), DateTime(2026, 3, 30)), 1);
      expect(abstandTage(DateTime(2026, 3, 28, 23, 30), DateTime(2026, 3, 30, 0, 30)), 2);
    });

    test('Giro am 3. und Tagesgeld bis zum 8. sind Kandidaten, am 9. nicht', () {
      for (final (t, kandidat) in [(8, true), (9, false), (1, true), (2, true)]) {
        final lage = _lage(
          buchungen: [_buchung(10, giro, tag(2026, 4, 3), -300, _abgang)],
          zeilen: [_zeile(20, tagesgeld, tag(2026, 4, t), 300, 'Gutschrift')],
        );
        expect(kandidaten(lage, lage.zeilen.single, offeneZeilen: {20}, engGepaart: {}),
            kandidat ? [buchungN(10)] : isEmpty,
            reason: 'Tag $t');
      }
    });

    test('Visa und Giro: zehn Tage sind Kandidat, elf nicht', () {
      for (final (t, kandidat) in [(14, true), (15, false)]) {
        final lage = _lage(
          zeilen: [
            _zeile(1, visa, tag(2026, 4, 4), 250, 'Ausgleich Kartenkonto'),
            _zeile(2, giro, tag(2026, 4, t), -250, 'Kreditkartenabrechnung'),
          ],
        );
        expect(kandidaten(lage, lage.zeilen.first, offeneZeilen: {1, 2}, engGepaart: {}),
            kandidat ? [zeileN(2)] : isEmpty,
            reason: 'Tag $t');
      }
    });

    test('Beträge zählen in ganzen Cent', () {
      final lage = _lage(
        buchungen: [_buchung(10, giro, tag(2026, 4, 3), -0.3, _abgang)],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 3), 0.1 + 0.2, 'Gutschrift')],
      );
      expect(kandidaten(lage, lage.zeilen.single, offeneZeilen: {20}, engGepaart: {}),
          [buchungN(10)]);
      final ungleich = _lage(
        buchungen: [_buchung(10, giro, tag(2026, 4, 3), -0.31, _abgang)],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 3), 0.3, 'Gutschrift')],
      );
      expect(kandidaten(ungleich, ungleich.zeilen.single, offeneZeilen: {20}, engGepaart: {}),
          isEmpty);
    });

    test('Reihenfolge: Buchungen, dann Zahlungen, dann Zeilen, je nach id', () {
      final lage = _lage(
        konten: [_giro, _tagesgeld, _visa, _haushalt],
        buchungen: [
          _buchung(12, haushalt, tag(2026, 4, 2), -80, _abgang),
          _buchung(3, giro, tag(2026, 4, 3), -80, 'Ausgabe', kategorie: 'Lebensmittel'),
          _buchung(5, tagesgeld, tag(2026, 4, 3), 80, 'Einnahme', kategorie: 'Sonstiges'),
          _buchung(6, tagesgeld, tag(2026, 4, 3), -80, _abgang),
          _buchung(7, visa, tag(2026, 4, 3), -80, 'Ausgabe', kategorie: 'Kreditraten'),
        ],
        zahlungen: [
          _zahlung(4, giro, tag(2026, 4, 4), 80, 'Bausparvertrag'),
          _zahlung(2, haushalt, tag(2026, 4, 4), 80, 'Wasser', zufluss: true),
          _zahlung(1, visa, tag(2026, 4, 4), 80, 'Autokredit', kreditrate: true),
        ],
        zeilen: [
          _zeile(30, tagesgeld, tag(2026, 4, 3), 80, 'Gutschrift'),
          _zeile(21, giro, tag(2026, 4, 3), -80, 'Überweisung'),
          _zeile(31, visa, tag(2026, 4, 3), -80, 'Abbuchung'),
          _zeile(32, haushalt, tag(2026, 4, 3), 80, 'Eingang'),
        ],
        belegt: {buchungN(3)},
      );
      final z = lage.zeilen.first;
      expect(kandidaten(lage, z, offeneZeilen: {30, 21, 31, 32}, engGepaart: {}),
          [buchungN(12), buchungN(3), zahlungN(4), zeileN(21), zeileN(31)]);
      expect(kandidaten(lage, z, offeneZeilen: {30, 21, 32}, engGepaart: {buchungN(12)}),
          [buchungN(3), zahlungN(4), zeileN(21)]);
      expect(kandidaten(lage, z, offeneZeilen: {21, 31}, engGepaart: {}), isEmpty);
      // Ein Abgang hat keine Zahlung als Kandidat.
      final ab = lage.zeilen[1];
      expect(kandidaten(lage, ab, offeneZeilen: {30, 21, 31, 32}, engGepaart: {}),
          [buchungN(5), zeileN(30), zeileN(32)]);
    });

    test('eine übernommene Buchung bleibt Kandidat', () {
      final lage = _lage(
        stichworte: [_stichwort(6, 'Sparplan', 'Sparen & Vorsorge')],
        buchungen: [
          _buchung(11, giro, tag(2026, 4, 3), -300, 'Ausgabe',
              kategorie: 'Sparen & Vorsorge', text: 'Dauerauftrag Sparplan'),
        ],
        zeilen: [_zeile(13, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan von Giro')],
        belegt: {buchungN(11)},
      );
      expect(kandidaten(lage, lage.zeilen.single, offeneZeilen: {13}, engGepaart: {}),
          [buchungN(11)]);
      final z = _zuteilung(lage)[13]!;
      expect(z.kandidat, buchungN(11));
      expect(z.erklaert, isFalse);
      expect(_stimmig(lage, 13), isFalse);
      expect(_zwillinge(lage), isEmpty);
    });

    test('eine Kreditrate hat keine Kandidaten und ist keiner', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Autokredit', 'Kreditraten')],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -250, 'Überweisung', kategorieManuell: 'Kreditraten'),
          _zeile(2, tagesgeld, tag(2026, 4, 3), 250, 'Gutschrift'),
          _zeile(3, giro, tag(2026, 4, 5), -250, 'Autokredit Rate'),
          _zeile(4, giro, tag(2026, 4, 5), 250, 'Autokredit Erstattung'),
        ],
      );
      expect(istKreditrateZeile(lage, lage.zeilen[0]), isTrue);
      expect(istKreditrateZeile(lage, lage.zeilen[1]), isFalse);
      expect(istKreditrateZeile(lage, lage.zeilen[2]), isTrue);
      expect(istKreditrateZeile(lage, lage.zeilen[3]), isFalse);
      // Die Zuteilung lässt Kreditraten weg; der Eingang findet keinen Abgang.
      expect(_zuteilung(lage), isEmpty);
      final handwahl = _lage(
        stichworte: [_stichwort(1, 'Autokredit', 'Kreditraten')],
        zeilen: [
          _zeile(3, giro, tag(2026, 4, 5), -250, 'Autokredit Rate', kategorieManuell: 'Wohnen'),
          _zeile(5, tagesgeld, tag(2026, 4, 5), 250, 'Gutschrift'),
        ],
      );
      expect(istKreditrateZeile(handwahl, handwahl.zeilen.first), isFalse);
      expect(_zuteilung(handwahl)[5]?.kandidat, zeileN(3));
    });

    test('ausdrücklich kein Gegenkonto: weder Kandidaten noch Kandidat', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -50, 'Überweisung', gegenkontoManuell: gegenkontoKeines),
        _zeile(2, tagesgeld, tag(2026, 4, 3), 50, 'Gutschrift'),
      ]);
      expect(_zuteilung(lage), isEmpty);
    });
  });

  group('Erklärt und Grad', () {
    test('Eingang mit Stichwort, das das Gegenkonto nennt: Grad 2, Abbuchung 0, Paar 2', () {
      final lage = _lage(
        konten: [_giro, _haushalt],
        stichworte: [_stichwort(1, 'Haushaltsgeld', 'Umbuchung', gegenkonto: giro)],
        zeilen: [
          _zeile(1, haushalt, tag(2026, 5, 2), 400, 'Haushaltsgeld von Giro'),
          _zeile(2, giro, tag(2026, 5, 1), -400, 'Dauerauftrag Haushalt'),
        ],
      );
      expect(erklaerungsgrad(lage, zeileN(1), giro), 2);
      expect(erklaerungsgrad(lage, zeileN(2), haushalt), 0);
      final z = _zuteilung(lage);
      expect(z[1]!.grad, 2);
      expect(z[2]!.grad, 2);
      expect(z[1]!.kandidat, zeileN(2));
      expect(z[2]!.kandidat, zeileN(1));
      expect(z[1]!.erklaert, isTrue);
    });

    test('Zugang mit Stichwort auf das eigene Konto ist nur allgemein erklärt', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Tagesgeld', 'Sparen & Vorsorge', gegenkonto: tagesgeld)],
        zeilen: [
          _zeile(1, tagesgeld, tag(2026, 5, 2), 300, 'Tagesgeld Einzahlung'),
          _zeile(2, giro, tag(2026, 5, 2), -300, 'Tagesgeld Einzahlung'),
        ],
      );
      expect(erklaerungsgrad(lage, zeileN(1), giro), 1);
      // Ein Abgang ist nur erklärt, wenn das Stichwort das andere Konto nennt,
      // außer bei einem Umbuchungs-Stichwort aufs eigene Konto.
      expect(erklaerungsgrad(lage, zeileN(2), tagesgeld), 2);
      expect(erklaerungsgrad(lage, zeileN(2), visa), 0);
    });

    test('Umbuchungs-Stichwort am Eingang erklärt nur das genannte Konto', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Übertrag', 'Umbuchung', gegenkonto: visa)],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 5, 2), 300, 'Übertrag')],
      );
      expect(erklaerungsgrad(lage, zeileN(1), visa), 2);
      expect(erklaerungsgrad(lage, zeileN(1), giro), 0);
      final sonst = _lage(
        stichworte: [_stichwort(1, 'Übertrag', 'Sonstiges', gegenkonto: visa)],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 5, 2), 300, 'Übertrag')],
      );
      expect(erklaert(sonst, zeileN(1), visa), isFalse);
    });

    test('Wahl von Hand, Gegenkonto der Buchung und Zielkonto des Vertrags', () {
      final lage = _lage(
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: tagesgeld),
        },
        stichworte: [_stichwort(1, 'Übertrag', 'Umbuchung', gegenkonto: visa)],
        buchungen: [_buchung(1, giro, tag(2026, 5, 2), -100, _abgang, gegenkonto: tagesgeld)],
        zahlungen: [_zahlung(1, giro, tag(2026, 5, 2), 100, 'Bausparvertrag')],
        zeilen: [
          _zeile(1, tagesgeld, tag(2026, 5, 2), 100, 'Übertrag', gegenkontoManuell: giro),
          _zeile(2, tagesgeld, tag(2026, 5, 2), 100, 'Übertrag',
              gegenkontoManuell: gegenkontoKeines),
        ],
      );
      expect(erklaerungsgrad(lage, zeileN(1), giro), 2);
      expect(erklaerungsgrad(lage, zeileN(1), visa), 0);
      // „Ausdrücklich keines“ zählt wie keine Wahl; dann gilt das Stichwort.
      expect(erklaerungsgrad(lage, zeileN(2), visa), 2);
      expect(erklaerungsgrad(lage, buchungN(1), tagesgeld), 2);
      expect(erklaerungsgrad(lage, buchungN(1), visa), 0);
      expect(erklaerungsgrad(lage, zahlungN(1), tagesgeld), 2);
      expect(erklaerungsgrad(lage, zahlungN(1), visa), 0);
    });

    test('Konto des Stichworts: Gegenkonto, Zielkonto des Vertrags, unbekanntes Konto gilt nicht',
        () {
      final lage = _lage(vertraege: {
        'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
            zielkontoId: tagesgeld),
        'Strom': (name: 'Strom', kategorie: 'Energie', zielkontoId: null),
      });
      expect(stichwortKonto(lage, null), isNull);
      expect(stichwortKonto(lage, _stichwort(1, 'a', 'Sonstiges', gegenkonto: visa)), visa);
      expect(stichwortKonto(lage, _stichwort(1, 'a', 'Sonstiges', gegenkonto: 99)), isNull);
      expect(
          stichwortKonto(lage, _stichwort(1, 'a', 'Sonstiges',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag', gegenkonto: visa)),
          tagesgeld);
      expect(
          stichwortKonto(
              lage, _stichwort(1, 'a', 'Energie', ziel: Importziel.zahlungen, vertrag: 'Strom')),
          isNull);
    });
  });

  group('Zuteilung', () {
    test('zwei Zahler mit gleichem Betrag am selben Tag: alle Zeilen mehrdeutig', () {
      final lage = _lage(
        konten: [_giro, _haushalt, _giroZwei],
        zeilen: [
          _zeile(1, haushalt, tag(2026, 5, 3), 400, 'Eingang'),
          _zeile(2, giro, tag(2026, 5, 2), -400, 'Dauerauftrag'),
          _zeile(3, giroZwei, tag(2026, 5, 2), -400, 'Dauerauftrag'),
        ],
      );
      final z = _zuteilung(lage);
      expect(z.keys, unorderedEquals([1, 2, 3]));
      for (final e in z.values) {
        expect(e.mehrdeutig, isTrue);
        expect(e.kandidat, isNull);
      }
      expect(z[1]!.kandidaten, [zeileN(2), zeileN(3)]);
      expect(z[2]!.kandidaten, [zeileN(1)]);
    });

    test('jede Woche derselbe Betrag auf eine Karte: gleichwertig, also eindeutig', () {
      final lage = _lage(zeilen: [
        for (var w = 0; w < 4; w++) ...[
          _zeile(10 + w, giro, tag(2026, 4, 1 + 7 * w), -50, 'Aufladung Karte'),
          _zeile(20 + w, visa, tag(2026, 4, 2 + 7 * w), 50, 'Aufladung Karte'),
        ],
      ]);
      final z = _zuteilung(lage);
      for (var w = 0; w < 4; w++) {
        expect(z[10 + w]!.kandidat, zeileN(20 + w));
        expect(z[10 + w]!.eindeutig, isTrue);
        expect(z[20 + w]!.kandidat, zeileN(10 + w));
      }
      expect(z[20]!.kandidaten, [zeileN(10), zeileN(11)]);
    });

    test('ein Storno gleicher Höhe näher am Abgang: zugeteilt, aber nicht eindeutig', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 10), -80, 'Überweisung Kartenkonto'),
        _zeile(2, visa, tag(2026, 4, 12), 80, 'Ausgleich'),
        _zeile(3, visa, tag(2026, 4, 11), 80, 'Storno Händler'),
      ]);
      final z = _zuteilung(lage);
      expect(z[1]!.kandidat, zeileN(3));
      expect(z[1]!.eindeutig, isFalse);
      expect(z[3]!.kandidat, zeileN(1));
      // Die Zeile, die leer ausgeht, bekommt keine Zuteilung.
      expect(z.containsKey(2), isFalse);
    });

    test('der höhere Grad geht vor dem kleineren Abstand, gemeinsame Wörter entscheiden zuletzt',
        () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 10), -80, 'Überweisung', gegenkontoManuell: tagesgeld),
        _zeile(2, tagesgeld, tag(2026, 4, 13), 80, 'Gutschrift'),
        _zeile(3, visa, tag(2026, 4, 10), 80, 'Erstattung'),
      ]);
      final z = _zuteilung(lage);
      expect(z[1]!.kandidat, zeileN(2));
      expect(z[1]!.grad, 2);
      expect(z.containsKey(3), isFalse);

      final woerter = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 10), -80, 'Sparplan Monatsrate'),
        _zeile(2, tagesgeld, tag(2026, 4, 11), 80, 'Gutschrift'),
        _zeile(3, visa, tag(2026, 4, 11), 80, 'Sparplan Eingang'),
      ]);
      final zw = _zuteilung(woerter);
      expect(zw[1]!.kandidat, zeileN(3));
      expect(zw[1]!.eindeutig, isFalse);
    });

    test('eine einzelne Kante ist eindeutig; bereits erfasste Zeilen nehmen nicht teil', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 10), -80, 'Überweisung'),
        _zeile(2, tagesgeld, tag(2026, 4, 11), 80, 'Gutschrift'),
      ]);
      final z = _zuteilung(lage)[1]!;
      expect(
          (z.mehrdeutig, z.kandidat, z.grad, z.erklaert, z.eindeutig),
          (false, zeileN(2), 0, false, true));
      expect(z.kandidaten, [zeileN(2)]);
      expect(_zuteilung(lage, genau: {2}), isEmpty);
    });
  });

  group('stimmiges oder mögliches Paar', () {
    // Ein stimmiges Paar: gebuchte Umbuchung vom Giro mit Gegenkonto Tagesgeld
    // und der Eingang auf dem Tagesgeld.
    Uebertragslage grundlage({List<Zeilenkern> mehr = const []}) => _lage(
          buchungen: [_buchung(1, giro, tag(2026, 4, 3), -200, _abgang, gegenkonto: tagesgeld)],
          zeilen: [_zeile(10, tagesgeld, tag(2026, 4, 4), 200, 'Übertrag'), ...mehr],
        );

    test('erklärt, eindeutig und passend gebucht ist stimmig', () {
      expect(_stimmig(grundlage(), 10), isTrue);
      expect(seitenVon(grundlage(), zeileN(10), buchungN(1)), (ab: buchungN(1), zu: zeileN(10)));
    });

    test('keine Seite erklärt: möglich', () {
      final lage = _lage(
        buchungen: [_buchung(1, giro, tag(2026, 4, 3), -200, _abgang)],
        zeilen: [_zeile(10, tagesgeld, tag(2026, 4, 4), 200, 'Übertrag')],
      );
      expect(_zuteilung(lage)[10]!.erklaert, isFalse);
      expect(_stimmig(lage, 10), isFalse);
    });

    test('nicht eindeutig: möglich', () {
      final lage = grundlage(mehr: [_zeile(11, tagesgeld, tag(2026, 4, 5), 200, 'Übertrag')]);
      expect(_zuteilung(lage)[10]!.eindeutig, isFalse);
      expect(_stimmig(lage, 10), isFalse);
    });

    test('eine gebuchte Seite nennt ein drittes Konto: möglich', () {
      final lage = _lage(
        buchungen: [_buchung(1, giro, tag(2026, 4, 3), -200, _abgang, gegenkonto: visa)],
        zeilen: [
          _zeile(10, tagesgeld, tag(2026, 4, 4), 200, 'Übertrag', gegenkontoManuell: giro),
        ],
      );
      expect(_stimmig(lage, 10), isFalse);
    });

    test('nur allgemein erklärter Zugang: stimmig nur, wenn der Abgang dasselbe Stichwort trifft',
        () {
      // Die gebuchte Umbuchung ohne Gegenkonto erklärt nichts.
      Uebertragslage lage(String textAbgang) => _lage(
            stichworte: [
              _stichwort(1, 'Prämie', 'Kapitalerträge'),
              _stichwort(2, 'Tagesgeld', 'Sparen & Vorsorge', gegenkonto: tagesgeld),
            ],
            buchungen: [_buchung(1, giro, tag(2026, 4, 3), -50, _abgang, text: textAbgang)],
            zeilen: [_zeile(2, tagesgeld, tag(2026, 4, 4), 50, 'Tagesgeld Einzahlung')],
          );
      expect(erklaerungsgrad(lage('Bargeld Automat'), zeileN(2), giro), 1);
      expect(_stimmig(lage('Bargeld Automat'), 2), isFalse);
      expect(_stimmig(lage('Prämie Tagesgeld'), 2), isFalse);
      expect(_stimmig(lage('Auf Tagesgeld'), 2), isTrue);
    });

    test('Zugang aufs Sparkonto, gebuchte Ausgabe ohne Gegenkonto: stimmig nur über ihr Stichwort',
        () {
      Uebertragslage lage(int? gegenkontoStichwort) => _lage(
            stichworte: [
              _stichwort(1, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: gegenkontoStichwort),
            ],
            buchungen: [
              _buchung(1, giro, tag(2026, 4, 3), -300, 'Ausgabe',
                  kategorie: 'Sparen & Vorsorge', text: 'Dauerauftrag Sparplan'),
            ],
            zeilen: [
              _zeile(10, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift', gegenkontoManuell: giro),
            ],
          );
      expect(_stimmig(lage(null), 10), isFalse);
      expect(_stimmig(lage(visa), 10), isFalse);
      expect(_stimmig(lage(tagesgeld), 10), isTrue);
    });

    test('Zahlung auf einen Vertrag ohne Zielkonto zum Sparkonto: möglich, solange es wählbar ist',
        () {
      Uebertragslage lage({int? zielkonto, bool mitAnfang = true}) => _lage(
            konten: [
              _giro,
              _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, mitAnfang: mitAnfang),
            ],
            vertraege: {
              'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
                  zielkontoId: zielkonto),
            },
            zahlungen: [_zahlung(1, giro, tag(2026, 4, 3), 100, 'Bausparvertrag')],
            zeilen: [
              _zeile(10, tagesgeld, tag(2026, 4, 4), 100, 'Gutschrift', gegenkontoManuell: giro),
            ],
          );
      expect(_stimmig(lage(), 10), isFalse);
      expect(_stimmig(lage(zielkonto: tagesgeld), 10), isTrue);
      expect(_stimmig(lage(mitAnfang: false), 10), isTrue);
    });

    test('ein offener Abgang mit Stichwort auf einen Vertrag ohne Zielkonto zählt wie die Zahlung',
        () {
      final lage = _lage(
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: null),
        },
        stichworte: [
          _stichwort(1, 'Bauspar', 'Sparen & Vorsorge',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag'),
        ],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -100, 'Bauspar Rate'),
          _zeile(2, tagesgeld, tag(2026, 4, 3), 100, 'Gutschrift', gegenkontoManuell: giro),
        ],
      );
      expect(_stimmig(lage, 2), isFalse);
    });

    test('nur Umbuchungen passen als gebuchte Seiten; eine Ausgabe nur zum Sparkonto', () {
      Uebertragslage lage(int zugangskonto, String typ) => _lage(
            buchungen: [
              _buchung(1, giro, tag(2026, 4, 3), -50, typ,
                  kategorie: typ == 'Ausgabe' ? 'Sparen & Vorsorge' : 'Umbuchung',
                  gegenkonto: zugangskonto),
            ],
            zeilen: [_zeile(10, zugangskonto, tag(2026, 4, 4), 50, 'Eingang')],
          );
      expect(_stimmig(lage(visa, _abgang), 10), isTrue);
      expect(_stimmig(lage(visa, 'Ausgabe'), 10), isFalse);
      expect(_stimmig(lage(tagesgeld, 'Ausgabe'), 10), isTrue);

      final erstattung = _lage(
        buchungen: [
          _buchung(1, visa, tag(2026, 4, 4), 50, 'Erstattung',
              kategorie: 'Lebensmittel', gegenkonto: giro),
        ],
        zeilen: [_zeile(10, giro, tag(2026, 4, 3), -50, 'Überweisung')],
      );
      expect(_stimmig(erstattung, 10), isFalse);
      final zugang = _lage(
        buchungen: [_buchung(1, visa, tag(2026, 4, 4), 50, _zugang, gegenkonto: giro)],
        zeilen: [_zeile(10, giro, tag(2026, 4, 3), -50, 'Überweisung')],
      );
      expect(_stimmig(zugang, 10), isTrue);
    });
  });

  group('Fenster-Zwillinge', () {
    // Die Gegenbuchung vom 2. Juli auf dem Giro, gepaart mit dem Eingang auf
    // dem Tagesgeld.
    List<Buchungskern> gepaart({int giroTag = 2}) => [
          _buchung(1, giro, tag(2026, 7, giroTag), -100, _abgang, gegenkonto: tagesgeld),
          _buchung(2, tagesgeld, tag(2026, 7, giroTag), 100, _zugang, gegenkonto: giro),
        ];

    test('eine gepaarte Gegenbuchung bildet eine Zeile bis 31 Tage davor ab', () {
      final lage = _lage(
        buchungen: gepaart(),
        zeilen: [_zeile(5, giro, tag(2026, 6, 18), -100, 'Stadtwerke Abschlag Juni')],
      );
      expect(_zwillinge(lage), {5: buchungN(1)});
    });

    test('ohne Kreditkarte nicht gegen die Richtung des Geldes', () {
      final lage = _lage(
        buchungen: gepaart(),
        zeilen: [_zeile(5, giro, tag(2026, 7, 20), -100, 'Stadtwerke Abschlag Juli')],
      );
      expect(_zwillinge(lage), isEmpty);
      final nah = _lage(
        buchungen: gepaart(),
        zeilen: [_zeile(5, giro, tag(2026, 7, 7), -100, 'Stadtwerke')],
      );
      expect(_zwillinge(nah), {5: buchungN(1)});
      final zugang = _lage(
        buchungen: gepaart(),
        zeilen: [
          _zeile(6, tagesgeld, tag(2026, 7, 30), 100, 'Eingang'),
          _zeile(7, tagesgeld, tag(2026, 6, 20), 100, 'Eingang'),
        ],
      );
      expect(_zwillinge(zugang), {6: buchungN(2)});
    });

    test('an einer Kreditkarte in beide Richtungen bis 31 Tage', () {
      for (final (zeilentag, zwilling) in [
        (tag(2026, 7, 1), true),
        (tag(2026, 8, 5), true),
        (tag(2026, 8, 11), false),
      ]) {
        final lage = _lage(
          buchungen: [
            _buchung(1, giro, tag(2026, 7, 10), -100, _abgang, gegenkonto: visa),
            _buchung(2, visa, tag(2026, 7, 10), 100, _zugang, gegenkonto: giro),
          ],
          zeilen: [_zeile(5, visa, zeilentag, 100, 'Ausgleich')],
        );
        expect(_zwillinge(lage), zwilling ? {5: buchungN(2)} : isEmpty, reason: '$zeilentag');
      }
    });

    test('mit einem Kandidaten gilt nur das Fenster', () {
      final lage = _lage(
        buchungen: gepaart(),
        zeilen: [
          _zeile(5, giro, tag(2026, 6, 18), -100, 'Stadtwerke Abschlag Juni'),
          _zeile(6, tagesgeld, tag(2026, 6, 19), 100, 'Gutschrift'),
        ],
      );
      expect(_zwillinge(lage), isEmpty);
      final keines = _lage(
        buchungen: gepaart(),
        zeilen: [
          _zeile(5, giro, tag(2026, 6, 18), -100, 'Stadtwerke',
              gegenkontoManuell: gegenkontoKeines),
        ],
      );
      expect(_zwillinge(keines), isEmpty);
    });

    test('eine Buchung vor dem Anfangsdatum bildet keine Zeile ab dem Anfangsdatum ab', () {
      Uebertragslage lage(DateTime anfangVisa) => _lage(
            konten: [
              _giro,
              _tagesgeld,
              _konto(visa, 'Visa', kontoartKreditkarte, anfang: anfangVisa),
            ],
            buchungen: [_buchung(1, visa, tag(2025, 12, 31), 100, _zugang, gegenkonto: giro)],
            zeilen: [_zeile(5, visa, tag(2026, 1, 2), 100, 'Ausgleich')],
          );
      expect(_zwillinge(lage(tag(2026, 1, 1))), isEmpty);
      expect(_zwillinge(lage(tag(2025, 12, 1))), {5: buchungN(1)});
    });

    test('konkurrierende Zeilen: die nähere bekommt die Buchung', () {
      final lage = _lage(
        buchungen: [_buchung(1, visa, tag(2026, 5, 4), 60, _zugang, gegenkonto: giro)],
        zeilen: [
          _zeile(5, visa, tag(2026, 4, 25), 60, 'Storno Händler'),
          _zeile(6, visa, tag(2026, 4, 30), 60, 'Ausgleich'),
        ],
      );
      expect(_zwillinge(lage), {6: buchungN(1)});
    });

    test('nur Umbuchungen und gepaarte Ausgaben mit Gegenkonto, unbelegt und gleich gerichtet', () {
      Map<int, Knoten> zwillinge(Buchungskern b, {Set<Knoten> belegt = const {}}) => _zwillinge(
          _lage(buchungen: [b], belegt: belegt,
              zeilen: [_zeile(5, giro, tag(2026, 5, 3), -40, 'Überweisung')]));
      final umbuchung = _buchung(1, giro, tag(2026, 5, 1), -40, _abgang, gegenkonto: tagesgeld);
      expect(zwillinge(umbuchung), {5: buchungN(1)});
      expect(zwillinge(umbuchung, belegt: {buchungN(1)}), isEmpty);
      expect(zwillinge(_buchung(1, giro, tag(2026, 5, 1), -40, _abgang)), isEmpty);
      expect(zwillinge(_buchung(1, giro, tag(2026, 5, 1), 40, _zugang, gegenkonto: tagesgeld)),
          isEmpty);
      expect(zwillinge(_buchung(1, giro, tag(2026, 5, 1), -40, 'Ausgabe',
          kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld)), isEmpty);
      final gepaarteAusgabe = _lage(
        buchungen: [
          _buchung(1, giro, tag(2026, 5, 1), -40, 'Ausgabe',
              kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld),
          _buchung(2, tagesgeld, tag(2026, 5, 1), 40, _zugang, gegenkonto: giro),
        ],
        zeilen: [_zeile(5, giro, tag(2026, 5, 3), -40, 'Überweisung')],
      );
      expect(_zwillinge(gepaarteAusgabe), {5: buchungN(1)});
    });

    test('der genaue Zwilling einer Zeile darf Fenster-Zwilling einer anderen sein', () {
      final lage = _lage(
        buchungen: [_buchung(1, giro, tag(2026, 5, 1), -40, _abgang, gegenkonto: tagesgeld)],
        zeilen: [
          _zeile(5, giro, tag(2026, 5, 1), -40, 'Überweisung'),
          _zeile(6, giro, tag(2026, 5, 3), -40, 'Überweisung'),
        ],
      );
      expect(_zwillinge(lage, genau: {5}), {6: buchungN(1)});
    });
  });

  group('Paare der Lage', () {
    test('enge und weite Paare aus Buchungen und Zahlungen', () {
      final lage = _lage(
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: tagesgeld),
        },
        buchungen: [
          _buchung(1, giro, tag(2026, 5, 1), -40, _abgang, gegenkonto: tagesgeld),
          _buchung(2, tagesgeld, tag(2026, 5, 2), 40, _zugang, gegenkonto: giro),
          _buchung(3, tagesgeld, tag(2026, 5, 20), 70, _zugang, gegenkonto: giro),
          _buchung(4, giro, tag(2026, 5, 1), -90, _abgang, gegenkonto: visa),
          _buchung(5, visa, tag(2026, 5, 25), 90, _zugang, gegenkonto: giro),
        ],
        zahlungen: [_zahlung(3, giro, tag(2026, 5, 2), 70, 'Bausparvertrag')],
      );
      expect(paareDerLage(lage), [
        (buchungId: 1, andereId: 2, andereIstZahlung: false, weit: false),
        (buchungId: 4, andereId: 5, andereIstZahlung: false, weit: true),
        (buchungId: 3, andereId: 3, andereIstZahlung: true, weit: true),
      ]);
    });
  });

  group('ein Konto wie bisher', () {
    test('jede Zeile der Finanzmappe ergibt Feld für Feld die bisherige Regel', () {
      final mappe = Finanzmappe.laden();
      final umsaetze = umsaetzeAus(mappe);
      final pruefung = kontoimportAus(mappe).zeilen;
      final stichworte = [
        for (final (i, z) in mappe.zeilen('tblStichworte').indexed)
          _stichwort(i + 1, z['Stichwort'] as String, z['Kategorie'] as String,
              ziel: Importziel.von(z['Ziel'] as String)!),
      ];
      final lage = _lage(
        konten: [_giro],
        stichworte: stichworte,
        zeilen: [
          for (final (i, u) in umsaetze.indexed)
            _zeile(i + 1, giro, u.buchungstag, u.betrag, u.text,
                kategorieManuell: u.kategorieManuell),
        ],
      );
      // Was die Mappe als erfasst kennt, und dazu die erste Zeile ohne Handwahl,
      // damit auch eine bereits erfasste Zeile vorkommt.
      final genau = {
        for (final (i, p) in pruefung.indexed)
          if (p.bereitsErfasst) i + 1,
        umsaetze.indexWhere((u) => u.kategorieManuell.isEmpty) + 1,
      };
      final ziele = zahlungszieleAus(mappe);
      final alle = einordnen(lage, genauErfasst: genau, grundregel: _regel(lage, ziele: ziele));
      final zeilen = [for (final s in stichworte) _stichwortzeile(s)];
      expect(alle.keys, [for (var i = 1; i <= umsaetze.length; i++) i]);
      final stufen = <int>{};
      for (final (i, u) in umsaetze.indexed) {
        final z = alle[i + 1]!;
        final s = passendesStichwort(u.text, zeilen);
        final regel = importregel(
          umsatz: u,
          stichwort: s,
          bereitsErfasst: genau.contains(i + 1),
          einnahmen: lage.einnahmen,
          ausgaben: lage.ausgaben,
        );
        final zuordnung = zahlungszuordnung(
          umsatz: u,
          stichwort: s,
          ziel: regel.ziel,
          handwahlZahlungsart: '',
          handwahlName: '',
          ziele: ziele,
        );
        final wo = 'Zeile ${i + 1}';
        expect(
            (z.status, z.typ, z.kategorie, z.ziel, z.grund, z.vertragspartner, z.vertrag),
            (
              regel.status,
              regel.typ,
              regel.kategorie,
              regel.ziel,
              regel.grund,
              regel.vertragspartner,
              zuordnung.zuordnung?.name,
            ),
            reason: wo);
        expect(z.stichwort?.id, s?.id, reason: wo);
        final stufe = u.kategorieManuell.isNotEmpty
            ? 1
            : genau.contains(i + 1)
                ? 2
                : s != null
                    ? 7
                    : 8;
        stufen.add(z.stufe);
        expect((z.stufe, z.ueberStufe4, z.ausStufe7), (stufe, false, stufe == 7), reason: wo);
        expect(
            (z.gegenkontoId, z.halt, z.zuteilung, z.paarart, z.uebertragsgrund, z.fensterZwilling),
            (null, Halt.keiner, null, null, null, null),
            reason: wo);
        expect(z.gleicherUmsatz, isEmpty, reason: wo);
      }
      expect(stufen, containsAll([2, 7, 8]));
    });

    test('ein Stichwort für genau einen Banktext ordnet auch mit einem Konto ein', () {
      final lage = _lage(
        konten: [_giro],
        stichworte: [
          _stichwort(1, 'Dauerauftrag Sparplan 4', 'Sparen & Vorsorge', nurText: true),
        ],
        zeilen: [_zeile(1, giro, tag(2026, 5, 4), -300, 'Dauerauftrag Sparplan 5')],
      );
      _pruefe(_einordnen(lage)[1]!, stufe: '7', typ: _ausgabe, kategorie: 'Sparen & Vorsorge');
    });

    test('ein Stichwort mit dem einzigen Konto als Gegenkonto wirkt wie bisher', () {
      final stichworte = [
        _stichwort(1, 'Übertrag', 'Sonstiges', gegenkonto: giro),
      ];
      final zeilen = [
        _zeile(1, giro, tag(2026, 5, 4), 500, 'Übertrag Tagesgeld'),
        _zeile(2, giro, tag(2026, 5, 6), -500, 'Übertrag Tagesgeld'),
      ];
      final lage = _lage(konten: [_giro], stichworte: stichworte, zeilen: zeilen);
      expect(lage.einnahmen, contains('Sonstiges'));
      final alle = _einordnen(lage);
      _pruefe(alle[1]!, stufe: '7', typ: _einnahme, kategorie: 'Sonstiges');
      _pruefe(alle[2]!, stufe: '7', typ: _ausgabe, kategorie: 'Sonstiges');
      for (final z in alle.values) {
        expect(z.basis.status, z.status);
        expect((z.zuteilung, z.paarart, z.ausStufe7), (null, null, true));
      }
      final offen = offeneUebertraege(lage, alle);
      expect((offen.eintraege, offen.zeilen), (0, 0));
      expect(offen.zeilenJeKonto, isEmpty);

      // Gegenprobe: Mit einem zweiten Konto nennt das Stichwort das Konto der Datei.
      final ohneAnfang = _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, mitAnfang: false);
      final zwei =
          _einordnen(_lage(konten: [_giro, ohneAnfang], stichworte: stichworte, zeilen: zeilen));
      _pruefe(zwei[1]!,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.zugangOhneBeleg);
      _pruefe(zwei[2]!,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.stichwortWiderspricht,
          anlass: Uebertragsgrund.abgangMitZugangsstichwort);
    });

    test('ohne Zeilen keine Einordnung', () {
      expect(_einordnen(_lage()), isEmpty);
      expect(_einordnen(_lage(konten: [_giro])), isEmpty);
    });
  });

  group('Stufen', () {
    test('Handwahl: Gegenkonto nur an Umbuchung oder Sparrate, bereits erfasst bleibt', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparen Extra', 'Sparen & Vorsorge', gegenkonto: tagesgeld)],
        buchungen: [
          _buchung(1, visa, tag(2026, 4, 23), 40, _zugang, gegenkonto: giro),
        ],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan',
              kategorieManuell: 'Sparen & Vorsorge', gegenkontoManuell: tagesgeld),
          _zeile(2, giro, tag(2026, 4, 10), -50, 'Einkauf',
              kategorieManuell: 'Lebensmittel', gegenkontoManuell: visa),
          _zeile(3, giro, tag(2026, 4, 15), -70, 'Übertrag',
              kategorieManuell: 'Umbuchung', gegenkontoManuell: gegenkontoKeines),
          _zeile(4, giro, tag(2026, 4, 20), -12, 'Bäcker', kategorieManuell: 'Lebensmittel'),
          _zeile(5, giro, tag(2026, 4, 22), -40, 'Kartenausgleich',
              kategorieManuell: 'Umbuchung'),
          _zeile(6, giro, tag(2026, 4, 25), -60, 'Sparen Extra Mai',
              kategorieManuell: 'Sparen & Vorsorge'),
          _zeile(7, giro, tag(2026, 4, 27), -65, 'Sparen Extra Juni',
              kategorieManuell: 'Sparen & Vorsorge', gegenkontoManuell: gegenkontoKeines),
          _zeile(8, giro, tag(2026, 4, 28), -75, 'Umbuchung',
              kategorieManuell: 'Umbuchung', gegenkontoManuell: 99),
        ],
      );
      final alle = _einordnen(lage, genau: {4});
      _pruefe(alle[1]!,
          stufe: '1', typ: _ausgabe, kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld);
      // Eine Ausgabe behält nur ein Sparkonto als Gegenkonto.
      _pruefe(alle[2]!, stufe: '1', typ: _ausgabe, kategorie: 'Lebensmittel');
      // „Ausdrücklich keines“ bleibt ohne Gegenkonto.
      _pruefe(alle[3]!, stufe: '1', typ: _abgang, kategorie: 'Umbuchung');
      _pruefe(alle[4]!,
          stufe: '1',
          status: Importstatus.bereitsErfasst,
          typ: _ausgabe,
          kategorie: 'Lebensmittel');
      // Das stimmige Paar mit der gebuchten Umbuchung nennt das Konto.
      _pruefe(alle[5]!, stufe: '1', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: visa);
      expect(alle[5]!.paarart, Paarart.stimmig);
      // Sonst das Konto aus dem Stichwort.
      _pruefe(alle[6]!,
          stufe: '1', typ: _ausgabe, kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld);
      // „Ausdrücklich keines“ gilt auch, wenn das Stichwort ein Sparkonto nennt.
      _pruefe(alle[7]!, stufe: '1', typ: _ausgabe, kategorie: 'Sparen & Vorsorge');
      // Ein Konto, das es nicht gibt, wird kein Gegenkonto.
      _pruefe(alle[8]!, stufe: '1', typ: _abgang, kategorie: 'Umbuchung');
    });

    test('bereits erfasst: genauer Zwilling oder Fenster-Zwilling, ohne Gegenkonto', () {
      final lage = _lage(
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 1), -100, _abgang, gegenkonto: tagesgeld),
        ],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -20, 'Bäcker'),
          _zeile(2, giro, tag(2026, 4, 3), -100, 'Übertrag Tagesgeld'),
        ],
      );
      final alle = _einordnen(lage, genau: {1});
      _pruefe(alle[1]!, stufe: '2', status: Importstatus.bereitsErfasst);
      expect(alle[1]!.fensterZwilling, isNull);
      _pruefe(alle[2]!, stufe: '2', status: Importstatus.bereitsErfasst);
      expect(alle[2]!.fensterZwilling, buchungN(10));
    });

    test('stimmiges Paar: Zugang Umbuchung, Abgang Sparrate über das Stichwort', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: tagesgeld)],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
          _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
        ],
      );
      final alle = _einordnen(lage);
      _pruefe(alle[1]!,
          stufe: '3', typ: _ausgabe, kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld);
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: giro);
      expect(alle[1]!.paarart, Paarart.stimmig);
      expect(alle[2]!.zuteilung!.kandidat, zeileN(1));
    });

    test('stimmiges Paar aufs Sparkonto ohne passendes Stichwort: Sparrate oder umgeschichtet?',
        () {
      for (final stichworte in [
        [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge')],
        <Stichwortkern>[],
        [_stichwort(1, 'Sparplan', 'Umbuchung', gegenkonto: giro)],
      ]) {
        final lage = _lage(
          stichworte: stichworte,
          zeilen: [
            _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
            _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift', gegenkontoManuell: giro),
          ],
        );
        final alle = _einordnen(lage);
        _pruefe(alle[1]!,
            stufe: '3',
            status: Importstatus.kategorieFehlt,
            gegenkonto: tagesgeld,
            grund: Kategoriegrund.gegenseiteUnklar,
            anlass: Uebertragsgrund.abgangAufSparkonto);
        _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: giro);
      }
    });

    test('stimmiges Paar: Zahlung auf den Vertrag bleibt Zahlung, sonst Umbuchung', () {
      final vertrag = _lage(
        stichworte: [
          _stichwort(1, 'Bausparen', 'Sparen & Vorsorge',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag'),
        ],
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: tagesgeld),
        },
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -100, 'Bausparen April'),
          _zeile(2, tagesgeld, tag(2026, 4, 4), 100, 'Eingang'),
        ],
      );
      final z = _einordnen(vertrag)[1]!;
      _pruefe(z, stufe: '3', status: Importstatus.neuZahlungen, kategorie: 'Sparen & Vorsorge');
      expect((z.ziel, z.vertrag, z.paarart), (Importziel.zahlungen, 'Bausparvertrag',
          Paarart.stimmig));

      final haushaltsgeld = _lage(
        konten: [_giro, _tagesgeld, _visa, _haushalt],
        stichworte: [_stichwort(1, 'Haushaltsgeld', 'Umbuchung', gegenkonto: giro)],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -250, 'Haushaltsgeld April'),
          _zeile(2, haushalt, tag(2026, 4, 3), 250, 'Haushaltsgeld April'),
        ],
      );
      final alle = _einordnen(haushaltsgeld);
      _pruefe(alle[1]!, stufe: '3', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: haushalt);
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: giro);
    });

    test('stimmiges Paar mit gebuchtem Eingang ohne Gegenkonto: die Wirkung setzt das Konto der '
        'Zeile, an einer Zahlung nichts', () {
      final vertraege = {
        'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
            zielkontoId: tagesgeld),
      };
      final eingang = _lage(
        stichworte: [
          _stichwort(1, 'Bausparen', 'Sparen & Vorsorge',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag'),
        ],
        vertraege: vertraege,
        buchungen: [_buchung(10, tagesgeld, tag(2026, 2, 4), 100, _zugang, text: 'Eingang')],
        zeilen: [_zeile(20, giro, tag(2026, 2, 3), -100, 'Bausparen Februar')],
      );
      final z = _einordnen(eingang)[20]!;
      expect(z.paarart, Paarart.stimmig);
      const ohneWahl = (
        ziel: Uebertragsziel.keinUebertrag,
        kandidat: null,
        gegenkonto: null,
        kategorie: null,
        keinUebertragAn: null,
      );
      expect(wirkung(eingang, z, ohneWahl), [
        (
          seite: buchungN(10),
          art: Aenderungsart.nurGegenkonto,
          typ: null,
          kategorie: null,
          gegenkontoId: giro,
          vorherSchreiben: false,
        ),
      ]);

      final zahlung = _lage(
        vertraege: vertraege,
        zahlungen: [_zahlung(30, giro, tag(2026, 2, 3), -100, 'Bausparvertrag')],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 2, 4), 100, 'Eingang')],
      );
      final zz = _einordnen(zahlung)[20]!;
      expect((zz.paarart, zz.zuteilung!.kandidat), (Paarart.stimmig, zahlungN(30)));
      expect(wirkung(zahlung, zz, ohneWahl), isEmpty);
    });

    test('mögliches Paar: wie die folgenden Stufen, aber zurückgehalten', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge')],
        buchungen: [
          _buchung(20, giro, tag(2026, 4, 3), -300, _ausgabe,
              kategorie: 'Sparen & Vorsorge', text: 'Dauerauftrag Sparplan'),
        ],
        belegt: {buchungN(20)},
        zeilen: [_zeile(1, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan von Giro')],
      );
      final z = _einordnen(lage)[1]!;
      _pruefe(z,
          stufe: '4→7',
          status: Importstatus.kategorieFehlt,
          halt: Halt.moeglich,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.zugangAufSammelkonto);
      // Die übernommene Buchung bleibt Kandidat, ist aber kein Fenster-Zwilling.
      expect(z.zuteilung!.kandidaten, [buchungN(20)]);
      expect((z.paarart, z.ausStufe7, z.fensterZwilling), (Paarart.moeglich, true, null));
    });

    test('mehrdeutig: zwei Zahler gleich hoch am selben Tag', () {
      final lage = _lage(
        konten: [_giro, _tagesgeld, _visa, _haushalt, _giroZwei],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 2), -400, 'Überweisung'),
          _zeile(2, giroZwei, tag(2026, 4, 2), -400, 'Überweisung'),
          _zeile(3, haushalt, tag(2026, 4, 2), 400, 'Eingang'),
        ],
      );
      final alle = _einordnen(lage);
      for (final id in [1, 2, 3]) {
        _pruefe(alle[id]!,
            stufe: '4→8', status: Importstatus.kategorieFehlt, halt: Halt.mehrdeutig);
        expect((alle[id]!.zuteilung!.mehrdeutig, alle[id]!.paarart), (true, null));
      }
    });

    test('das Stichwort nennt das Konto der Datei: mit Beleg Umbuchung, sonst unklar', () {
      Uebertragslage lage({List<Einlesezeitraum> eingelesen = const [], DateTime? visaZu}) =>
          _lage(
            konten: [
              _giro,
              _tagesgeld,
              _konto(visa, 'Visa', kontoartKreditkarte, geschlossen: visaZu),
            ],
            stichworte: [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: tagesgeld)],
            buchungen: [
              _buchung(1, tagesgeld, tag(2026, 1, 5), 300, _zugang, text: 'Sparplan Januar'),
            ],
            einlesezeitraeume: eingelesen,
            zeilen: [
              _zeile(1, tagesgeld, tag(2026, 2, 5), 300, 'Sparplan Eingang'),
              _zeile(2, tagesgeld, tag(2026, 2, 6), -50, 'Sparplan Rückbuchung'),
            ],
          );
      final giroFebruar = (kontoId: giro, von: tag(2026, 2, 1), bis: tag(2026, 2, 28));
      final visaFebruar = (kontoId: visa, von: tag(2026, 2, 1), bis: tag(2026, 2, 28));
      void istUnklar(Zuordnung z) => _pruefe(z,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.zugangOhneBeleg);

      var alle = _einordnen(lage(eingelesen: [giroFebruar]));
      _pruefe(alle[1]!, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
      _pruefe(alle[2]!,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.stichwortWiderspricht,
          anlass: Uebertragsgrund.abgangMitZugangsstichwort);

      // Alle anderen Konten sind für den Tag eingelesen: kein Beleg.
      istUnklar(_einordnen(lage(eingelesen: [giroFebruar, visaFebruar]))[1]!);
      // Ein Konto, das vor dem Tag geschlossen wurde, belegt nichts.
      istUnklar(_einordnen(lage(eingelesen: [giroFebruar], visaZu: tag(2026, 1, 31)))[1]!);
      alle = _einordnen(lage(eingelesen: [giroFebruar], visaZu: tag(2026, 2, 10)));
      _pruefe(alle[1]!, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
      // Ohne gebuchte Umbuchung mit diesem Stichwort kein Beleg.
      final ohneUmbuchung = _lage(
        stichworte: [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: tagesgeld)],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 2, 5), 300, 'Sparplan Eingang')],
      );
      istUnklar(_einordnen(ohneUmbuchung)[1]!);
    });

    test('das Stichwort nennt ein anderes Konto', () {
      final lage = _lage(
        stichworte: [
          _stichwort(1, 'Übertrag Tagesgeld', 'Umbuchung', gegenkonto: tagesgeld),
          _stichwort(2, 'Sparrate', 'Sparen & Vorsorge', gegenkonto: tagesgeld),
          _stichwort(3, 'Reisekasse', 'Freizeit & Urlaub', gegenkonto: visa),
          _stichwort(4, 'Zinsgutschrift', 'Kapitalerträge', gegenkonto: tagesgeld),
          _stichwort(5, 'Rücklastschrift', 'Lebensmittel', gegenkonto: visa),
          _stichwort(6, 'Bausparen', 'Sparen & Vorsorge',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag'),
        ],
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: tagesgeld),
        },
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 1), -100, 'Übertrag Tagesgeld'),
          _zeile(2, giro, tag(2026, 4, 2), -200, 'Sparrate April'),
          _zeile(3, giro, tag(2026, 4, 3), -300, 'Reisekasse'),
          _zeile(4, giro, tag(2026, 4, 4), -5, 'Zinsgutschrift Korrektur'),
          _zeile(5, giro, tag(2026, 4, 5), 100, 'Übertrag Tagesgeld'),
          _zeile(6, giro, tag(2026, 4, 6), 30, 'Rücklastschrift'),
          _zeile(7, giro, tag(2026, 4, 7), 1000, 'Bausparen Auszahlung'),
          _zeile(8, giro, tag(2026, 4, 8), -1000, 'Bausparen Auszahlung'),
        ],
      );
      final alle = _einordnen(lage);
      _pruefe(alle[1]!, stufe: '6', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);
      _pruefe(alle[2]!,
          stufe: '6', typ: _ausgabe, kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld);
      _pruefe(alle[3]!,
          stufe: '6',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.stichwortWiderspricht,
          anlass: Uebertragsgrund.ausgabeAufNichtSparkonto);
      // Eine Kategorie nur der Einnahmen: wie bisher, das Konto zählt nicht.
      _pruefe(alle[4]!, stufe: '6', typ: _ausgabe, kategorie: 'Kapitalerträge');
      _pruefe(alle[5]!, stufe: '6', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);
      _pruefe(alle[6]!,
          stufe: '6',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.zugangNenntAnderesKonto);
      _pruefe(alle[7]!,
          stufe: '6',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.vertragZahltAufAnderesKonto);
      // Ein Abgang auf den Vertrag geht weiter als Zahlung.
      _pruefe(alle[8]!,
          stufe: '7', status: Importstatus.neuZahlungen, kategorie: 'Sparen & Vorsorge');
      expect(alle[8]!.vertrag, 'Bausparvertrag');
    });

    test('Stichwort passt: Eingang auf Sparkonto oder fremdem Gemeinschaftskonto ist unklar', () {
      Map<int, Zuordnung> ordne(List<Kontoangabe> konten, int konto,
              {bool keinUebertrag = false}) =>
          _einordnen(_lage(
            konten: konten,
            stichworte: [
              _stichwort(1, 'Retoure', 'Lebensmittel', keinUebertrag: keinUebertrag),
              _stichwort(2, 'Gutschrift', 'Sonstiges'),
              _stichwort(3, 'Zinsen', 'Kapitalerträge'),
              _stichwort(4, 'Stadtwerke', 'Energie', ziel: Importziel.zahlungen),
            ],
            zeilen: [
              _zeile(1, konto, tag(2026, 4, 1), 20, 'Retoure Shop'),
              _zeile(2, konto, tag(2026, 4, 2), 15, 'Gutschrift'),
              _zeile(3, konto, tag(2026, 4, 3), 3, 'Zinsen'),
              _zeile(4, konto, tag(2026, 4, 4), 40, 'Stadtwerke Guthaben'),
            ],
          ));
      void istUnklar(Zuordnung z) {
        _pruefe(z,
            stufe: '7',
            status: Importstatus.kategorieFehlt,
            grund: Kategoriegrund.gegenseiteUnklar,
            anlass: Uebertragsgrund.zugangAufSammelkonto);
        expect(z.ausStufe7, isTrue);
      }

      final haushaltAlsHauptkonto = _konto(
          haushalt, 'Haushaltskonto', kontoartGemeinschaftskonto,
          hauptkonto: true);
      // Auf dem Gemeinschaftskonto, das Hauptkonto ist, wie bisher.
      var alle = ordne([haushaltAlsHauptkonto, _tagesgeld], haushalt);
      _pruefe(alle[1]!, stufe: '7', typ: _erstattung, kategorie: 'Lebensmittel');
      _pruefe(alle[2]!, stufe: '7', typ: _einnahme, kategorie: 'Sonstiges');
      // Auf einem anderen Gemeinschaftskonto und auf dem Sparkonto unklar.
      for (final (konten, konto) in [
        ([_giro, _tagesgeld, _haushalt], haushalt),
        ([_giro, _tagesgeld], tagesgeld),
      ]) {
        alle = ordne(konten, konto);
        istUnklar(alle[1]!);
        istUnklar(alle[2]!);
        // Eine Kategorie nur der Einnahmen bleibt Einnahme.
        _pruefe(alle[3]!, stufe: '7', typ: _einnahme, kategorie: 'Kapitalerträge');
        // Guthaben vom Vertragspartner.
        istUnklar(alle[4]!);
        expect(alle[4]!.basis.vertragspartner, isTrue);
      }
      // Auf dem Girokonto wie bisher; ebenso mit „kein Übertrag“ am Stichwort.
      alle = ordne([_giro, _tagesgeld], giro);
      _pruefe(alle[1]!, stufe: '7', typ: _erstattung, kategorie: 'Lebensmittel');
      alle = ordne([_giro, _tagesgeld], tagesgeld, keinUebertrag: true);
      _pruefe(alle[1]!, stufe: '7', typ: _erstattung, kategorie: 'Lebensmittel');
    });

    test('Stichwort passt auch auf eine gebuchte Sparrate: Erstattung wird unklar', () {
      Zuordnung ordne(
              {List<Buchungskern> buchungen = const [],
              List<Zahlungskern> zahlungen = const [],
              bool keinUebertrag = false}) =>
          _einordnen(_lage(
            stichworte: [
              _stichwort(1, 'Tagesgeld', 'Sparen & Vorsorge', keinUebertrag: keinUebertrag),
            ],
            vertraege: {
              'Sparvertrag': (name: 'Sparvertrag', kategorie: 'Sparen & Vorsorge',
                  zielkontoId: tagesgeld),
              'Altvertrag': (name: 'Altvertrag', kategorie: 'Sparen & Vorsorge',
                  zielkontoId: null),
            },
            buchungen: buchungen,
            zahlungen: zahlungen,
            zeilen: [_zeile(1, giro, tag(2026, 6, 10), 50, 'Entnahme Tagesgeld')],
          ))[1]!;
      final sparrate = _buchung(1, giro, tag(2026, 3, 1), -200, _ausgabe,
          kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld, text: 'Sparrate Tagesgeld');
      final zahlung =
          _zahlung(1, giro, tag(2026, 3, 1), 200, 'Sparvertrag', text: 'Tagesgeld Sparvertrag');
      void istUnklar(Zuordnung z) => _pruefe(z,
          stufe: '7',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.stichwortEinerSparrate);

      istUnklar(ordne(buchungen: [sparrate]));
      istUnklar(ordne(zahlungen: [zahlung]));
      // Ohne gebuchte Sparrate, mit einer Ausgabe ohne Sparkonto, einer Zahlung
      // ohne Zielkonto oder mit „kein Übertrag“: Erstattung wie bisher.
      for (final z in [
        ordne(),
        ordne(buchungen: [
          _buchung(1, giro, tag(2026, 3, 1), -200, _ausgabe,
              kategorie: 'Sparen & Vorsorge', gegenkonto: visa, text: 'Sparrate Tagesgeld'),
        ]),
        ordne(zahlungen: [
          _zahlung(1, giro, tag(2026, 3, 1), 200, 'Altvertrag', text: 'Tagesgeld Altvertrag'),
        ]),
        ordne(buchungen: [sparrate], keinUebertrag: true),
      ]) {
        _pruefe(z, stufe: '7', typ: _erstattung, kategorie: 'Sparen & Vorsorge');
      }
    });

    test('kein Stichwort: wie bisher, ohne Gegenkonto', () {
      final alle = _einordnen(_lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 1), -9, 'Kiosk'),
        _zeile(2, tagesgeld, tag(2026, 4, 20), 7, 'Bonus'),
      ]));
      _pruefe(alle[1]!, stufe: '8', status: Importstatus.kategorieFehlt);
      _pruefe(alle[2]!, stufe: '8', status: Importstatus.kategorieFehlt);
      expect(alle[1]!.ausStufe7, isFalse);
    });

    test('der Anlass steht genau bei den zwei Gründen der Überträge', () {
      final lage = _lage(
        konten: [_giro, _tagesgeld, _visa, _haushalt],
        stichworte: [
          _stichwort(1, 'Retoure', 'Lebensmittel'),
          _stichwort(2, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: tagesgeld),
          _stichwort(3, 'Reisekasse', 'Freizeit & Urlaub', gegenkonto: visa),
        ],
        zeilen: [
          _zeile(1, haushalt, tag(2026, 4, 1), 20, 'Retoure Shop'),
          _zeile(2, tagesgeld, tag(2026, 4, 2), 300, 'Sparplan'),
          _zeile(3, giro, tag(2026, 4, 3), -310, 'Reisekasse'),
          _zeile(4, haushalt, tag(2026, 4, 20), 20, 'Retoure Shop',
              kategorieManuell: 'Lebensmittel'),
          _zeile(5, giro, tag(2026, 4, 25), -10, 'Kiosk'),
        ],
      );
      final alle = _einordnen(lage);
      expect([for (final z in alle.values) z.uebertragsgrund], [
        Uebertragsgrund.zugangAufSammelkonto,
        Uebertragsgrund.zugangOhneBeleg,
        Uebertragsgrund.ausgabeAufNichtSparkonto,
        null,
        null,
      ]);
      for (final z in alle.values) {
        final grund = z.grund == Kategoriegrund.gegenseiteUnklar ||
            z.grund == Kategoriegrund.stichwortWiderspricht;
        expect(z.uebertragsgrund != null, grund, reason: 'Zeile ${z.zeileId}');
      }
      // Die Handwahl hebt den Grund auf.
      _pruefe(alle[4]!, stufe: '1', typ: _erstattung, kategorie: 'Lebensmittel');
    });

    test('eine Zeile auf einem unbekannten Konto bleibt wie bisher', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Retoure', 'Lebensmittel')],
        zeilen: [_zeile(1, 42, tag(2026, 4, 1), 20, 'Retoure Shop')],
      );
      final z = _einordnen(lage)[1]!;
      _pruefe(z, stufe: '7', typ: _erstattung, kategorie: 'Lebensmittel');
      expect(z.zuteilung, isNull);
    });
  });

  group('Zurückhalten', () {
    final paypal = [_stichwort(1, 'PayPal', 'Freizeit & Urlaub')];
    final konten = [_giro, _tagesgeld, _visa, _haushalt];
    List<Zeilenkern> paypalZeilen({int? anErster}) => [
          _zeile(1, giro, tag(2026, 4, 3), -25, 'PayPal Europe 1', gegenkontoManuell: anErster),
          _zeile(2, giro, tag(2026, 4, 10), -12, 'PayPal Europe 2'),
          _zeile(3, giro, tag(2026, 4, 20), -40, 'PayPal Europe 3'),
          _zeile(4, giro, tag(2026, 4, 25), 18, 'PayPal Erstattung'),
          _zeile(5, visa, tag(2026, 4, 26), -30, 'PayPal Visa'),
          _zeile(6, haushalt, tag(2026, 4, 4), 25, 'Eingang'),
          _zeile(7, giro, tag(2026, 4, 27), -16, 'PayPal Europe 4',
              kategorieManuell: 'Freizeit & Urlaub'),
          _zeile(8, giro, tag(2026, 4, 28), -17, 'PayPal Europe 5',
              gegenkontoManuell: gegenkontoKeines),
        ];

    test('gleiches Stichwort wie eine möglicherweise übertragene Zeile desselben Kontos', () {
      final alle = _einordnen(_lage(konten: konten, stichworte: paypal, zeilen: paypalZeilen()));
      expect((alle[1]!.halt, alle[1]!.stufenname), (Halt.moeglich, '4→7'));
      expect(alle[6]!.halt, Halt.moeglich);
      expect(alle[2]!.halt, Halt.gleichesStichwort);
      expect(alle[3]!.halt, Halt.gleichesStichwort);
      // Ein Eingang mit demselben Stichwort wird ebenfalls zurückgehalten.
      expect(alle[4]!.halt, Halt.gleichesStichwort);
      // Anderes Konto, Handwahl und ausdrücklich kein Gegenkonto nicht.
      expect(alle[5]!.halt, Halt.keiner);
      expect(alle[7]!.halt, Halt.keiner);
      expect(alle[8]!.halt, Halt.keiner);
      _pruefe(alle[2]!,
          stufe: '7', typ: _ausgabe, kategorie: 'Freizeit & Urlaub', halt: Halt.gleichesStichwort);
    });

    test('nach „Kein Übertrag“ an der möglichen Zeile kommen alle frei', () {
      final alle = _einordnen(_lage(
          konten: konten, stichworte: paypal, zeilen: paypalZeilen(anErster: gegenkontoKeines)));
      for (final z in alle.values) {
        expect(z.halt, Halt.keiner, reason: 'Zeile ${z.zeileId}');
      }
      _pruefe(alle[1]!, stufe: '7', typ: _ausgabe, kategorie: 'Freizeit & Urlaub');
    });

    test('ein zurückgehaltener Eingang hält keine Abbuchung mit demselben Stichwort zurück', () {
      final alle = _einordnen(_lage(
        konten: konten,
        stichworte: paypal,
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), 25, 'PayPal Rückzahlung'),
          _zeile(2, haushalt, tag(2026, 4, 4), -25, 'Abbuchung'),
          _zeile(3, giro, tag(2026, 4, 20), -40, 'PayPal Europe'),
        ],
      ));
      expect(alle[1]!.halt, Halt.moeglich);
      expect(alle[3]!.halt, Halt.keiner);
    });

    test('wie eine frühere Umbuchung desselben Kontos mit diesem Stichwort', () {
      Map<int, Zuordnung> ordne({bool keinUebertrag = false}) => _einordnen(_lage(
            konten: konten,
            stichworte: [
              _stichwort(1, 'Miete', 'Wohnen', keinUebertrag: keinUebertrag),
              _stichwort(2, 'Gutschrift', 'Sonstiges'),
              _stichwort(3, 'Rückzahlung', 'Lebensmittel'),
            ],
            buchungen: [
              _buchung(30, giro, tag(2026, 3, 5), -600, _abgang,
                  gegenkonto: haushalt, text: 'Miete März'),
              _buchung(31, giro, tag(2026, 3, 6), -600, _abgang,
                  gegenkonto: visa, text: 'Miete Garage'),
              _buchung(32, giro, tag(2026, 3, 7), 100, _zugang,
                  gegenkonto: tagesgeld, text: 'Gutschrift vom Tagesgeld'),
              _buchung(33, giro, tag(2026, 3, 8), 100, _zugang,
                  gegenkonto: tagesgeld, text: 'Rückzahlung Tagesgeld'),
              _buchung(34, tagesgeld, tag(2026, 3, 9), -100, _abgang,
                  gegenkonto: giro, text: 'Miete Tagesgeld'),
            ],
            zeilen: [
              _zeile(1, giro, tag(2026, 5, 5), -80, 'Autohaus Lenz Garagenmiete Stellplatz'),
              _zeile(2, giro, tag(2026, 5, 6), 40, 'Gutschrift Bonus'),
              _zeile(3, giro, tag(2026, 5, 7), 60, 'Rückzahlung Händler'),
              _zeile(4, giro, tag(2026, 5, 8), -90, 'Miete Mai', kategorieManuell: 'Wohnen'),
              _zeile(5, visa, tag(2026, 5, 9), -70, 'Miete Visa'),
            ],
          ));
      var alle = ordne();
      // Die nach id erste Umbuchung mit diesem Stichwort nennt das Konto.
      _pruefe(alle[1]!, stufe: '7', typ: _ausgabe, kategorie: 'Wohnen', halt: Halt.wieFrueher);
      expect(alle[1]!.gegenkontoWieFrueher, haushalt);
      // Eine Einnahme nicht, eine Erstattung schon.
      expect((alle[2]!.halt, alle[2]!.gegenkontoWieFrueher), (Halt.keiner, null));
      expect((alle[3]!.halt, alle[3]!.gegenkontoWieFrueher), (Halt.wieFrueher, tagesgeld));
      // Handwahl und andere Konten nicht.
      expect(alle[4]!.halt, Halt.keiner);
      expect(alle[5]!.halt, Halt.keiner);

      alle = ordne(keinUebertrag: true);
      expect(alle[1]!.halt, Halt.keiner);
    });

    test('gleicher Umsatz auf einem anderen Konto, der nächste zuerst', () {
      Uebertragslage lage({Set<Knoten> belegt = const {}}) => _lage(
            stichworte: [_stichwort(1, 'VISA', 'Sonstiges')],
            vertraege: {
              'Kartenvertrag': (name: 'Kartenvertrag', kategorie: 'Sonstiges', zielkontoId: null),
            },
            buchungen: [
              _buchung(40, visa, tag(2026, 4, 26), -300, _ausgabe, kategorie: 'Lebensmittel'),
              _buchung(42, visa, tag(2026, 4, 28), -300, _ausgabe, kategorie: 'Lebensmittel'),
              _buchung(43, visa, tag(2026, 4, 29), -300, _abgang),
              _buchung(44, visa, tag(2026, 4, 29), -300, _ausgabe,
                  kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld),
              _buchung(45, visa, tag(2026, 4, 30), -300, _ausgabe, kategorie: 'Lebensmittel'),
              _buchung(46, visa, tag(2026, 4, 15), -300, _ausgabe, kategorie: 'Lebensmittel'),
              _buchung(47, giro, tag(2026, 4, 30), -300, _ausgabe, kategorie: 'Lebensmittel'),
            ],
            zahlungen: [_zahlung(41, visa, tag(2026, 4, 28), 300, 'Kartenvertrag')],
            belegt: belegt,
            zeilen: [
              _zeile(1, giro, tag(2026, 4, 30), -300, 'VISA Abrechnung 04'),
              _zeile(2, giro, tag(2026, 4, 30), -77, 'Kiosk'),
            ],
          );
      var alle = _einordnen(lage(belegt: {buchungN(45)}));
      final z = alle[1]!;
      _pruefe(z, stufe: '7', typ: _ausgabe, kategorie: 'Sonstiges', halt: Halt.gleicherUmsatz);
      expect(z.gleicherUmsatz, [buchungN(42), zahlungN(41), buchungN(40)]);
      // Ohne Kategorie kein Halt.
      expect(alle[2]!.halt, Halt.keiner);
      // Unbelegt zählt die Buchung am selben Tag zuerst.
      alle = _einordnen(lage());
      expect(alle[1]!.gleicherUmsatz.first, buchungN(45));
      // „Nein, das ist ein anderer Umsatz“ nimmt die Zeile aus.
      alle = _einordnen(lage(), ausgenommen: {1});
      expect(alle[1]!.halt, Halt.keiner);
      expect(alle[1]!.gleicherUmsatz, isEmpty);
    });

    test('eine übernommene Buchung ist kein gleicher Umsatz', () {
      Zuordnung ordne(Set<Knoten> belegt) => _einordnen(_lage(
            konten: konten,
            stichworte: [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge')],
            buchungen: [
              _buchung(20, giro, tag(2026, 4, 3), -300, _ausgabe,
                  kategorie: 'Sparen & Vorsorge', text: 'Dauerauftrag Sparplan'),
            ],
            belegt: belegt,
            zeilen: [_zeile(1, haushalt, tag(2026, 4, 5), -300, 'Sparplan Haushalt')],
          ))[1]!;
      expect(ordne({}).gleicherUmsatz, [buchungN(20)]);
      expect(ordne({buchungN(20)}).halt, Halt.keiner);
    });

    test('ein zurückgehaltener Übertrag bekommt keinen gleichen Umsatz', () {
      final z = _einordnen(_lage(
        stichworte: [_stichwort(1, 'Sparplan', 'Sparen & Vorsorge')],
        buchungen: [
          _buchung(20, giro, tag(2026, 4, 3), -300, _ausgabe,
              kategorie: 'Sparen & Vorsorge', text: 'Dauerauftrag Sparplan'),
          _buchung(21, visa, tag(2026, 4, 4), 300, _erstattung, kategorie: 'Lebensmittel'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan von Giro')],
      ))[1]!;
      expect(z.halt, Halt.moeglich);
      expect(z.gleicherUmsatz, isEmpty);
    });
  });

  group('Satz und Statuszeile', () {
    test('der Satz zum eigenen Konto bei unklarer Gegenseite eines Zugangs', () {
      final lage = _lage();
      Zuordnung mit(Uebertragsgrund? anlass) => Zuordnung(
            zeileId: 1,
            stufe: 7,
            ueberStufe4: false,
            status: Importstatus.kategorieFehlt,
            typ: null,
            kategorie: null,
            ziel: Importziel.haushaltsbuch,
            vertrag: null,
            grund: anlass == null ? Kategoriegrund.keiner : Kategoriegrund.gegenseiteUnklar,
            uebertragsgrund: anlass,
            vertragspartner: false,
            gegenkontoId: null,
            halt: Halt.keiner,
            gegenkontoWieFrueher: null,
            zuteilung: null,
            paarart: null,
            stichwort: null,
            basis: _basis,
            ausStufe7: false,
            fensterZwilling: null,
            gleicherUmsatz: const [],
          );
      expect({for (final a in Uebertragsgrund.values) a: zusatzEigenesKonto(lage, mit(a))}, {
        Uebertragsgrund.abgangAufSparkonto: false,
        Uebertragsgrund.zugangOhneBeleg: true,
        Uebertragsgrund.zugangNenntAnderesKonto: true,
        Uebertragsgrund.vertragZahltAufAnderesKonto: true,
        Uebertragsgrund.abgangMitZugangsstichwort: false,
        Uebertragsgrund.ausgabeAufNichtSparkonto: false,
        Uebertragsgrund.zugangAufSammelkonto: true,
        Uebertragsgrund.stichwortEinerSparrate: true,
      });
      expect(zusatzEigenesKonto(lage, mit(null)), isFalse);
    });

    test('ohne Stichwort: Satz an Zugängen auf Spar-, Karten- und fremdem Gemeinschaftskonto',
        () {
      Map<int, bool> saetze(List<Kontoangabe> konten) {
        final lage = _lage(
          konten: konten,
          zeilen: [
            _zeile(1, tagesgeld, tag(2026, 4, 1), 10, 'Bonus'),
            _zeile(2, visa, tag(2026, 4, 12), 11, 'Bonus'),
            _zeile(3, haushalt, tag(2026, 4, 23), 12, 'Bonus'),
            _zeile(4, giro, tag(2026, 5, 4), 13, 'Bonus'),
            _zeile(5, tagesgeld, tag(2026, 5, 15), -14, 'Gebühr'),
          ],
        );
        return {for (final z in _einordnen(lage).values) z.zeileId: zusatzEigenesKonto(lage, z)};
      }

      expect(saetze([_giro, _tagesgeld, _visa, _haushalt]),
          {1: true, 2: true, 3: true, 4: false, 5: false});
      // Das Gemeinschaftskonto als Hauptkonto bekommt ihn nicht.
      final haushaltAlsHauptkonto = _konto(
          haushalt, 'Haushaltskonto', kontoartGemeinschaftskonto,
          hauptkonto: true);
      final giroNeben = _konto(giro, 'Giro', kontoartGirokonto, bestand: true);
      expect(saetze([giroNeben, _tagesgeld, _visa, haushaltAlsHauptkonto])[3], isFalse);
      // Mit höchstens einem Konto mit Anfangsstand nie.
      Kontoangabe ohne(Kontoangabe k) =>
          _konto(k.id, k.name, k.art, mitAnfang: false, hauptkonto: k.hauptkonto);
      expect(saetze([_giro, ohne(_tagesgeld), ohne(_visa), ohne(_haushalt)]).values,
          everyElement(isFalse));
    });

    test('Statuszeile je Halt', () {
      final z = _zuordnung(stufe: 7, ueberStufe4: true);
      expect({for (final h in Halt.values) h: statuszeile(z.copyWith(halt: h))}, {
        Halt.keiner: null,
        Halt.moeglich: Statuszeile.moeglicherUebertrag,
        Halt.mehrdeutig: Statuszeile.moeglicherUebertrag,
        Halt.gleichesStichwort: Statuszeile.gleichesStichwort,
        Halt.wieFrueher: Statuszeile.wieFrueher,
        Halt.gleicherUmsatz: Statuszeile.gleicherUmsatz,
      });
    });
  });

  group('eigenes Konto als Gegenkonto, Umbuchungs-Stichwort und Konto des Stichworts', () {
    final tagesgeldB = _konto(6, 'Tagesgeld B', kontoartTagesgeld);
    final zweiKonten = [_giro, _tagesgeld];

    // „Übertrag Rücklage“ unter „Umbuchung“ mit dem Tagesgeld: so gemerkt an
    // einem Eingang auf dem Tagesgeld ohne gewähltes Gegenkonto.
    final ruecklage = _stichwort(1, 'Übertrag Rücklage', 'Umbuchung', gegenkonto: tagesgeld);
    final verein = _stichwort(4, 'Vereinskasse', 'Hobby', gegenkonto: tagesgeld);

    /// Jedes Konto ist für den ganzen Monat eingelesen, damit es keinen Beleg
    /// für einen Übertrag gibt.
    List<Einlesezeitraum> monat(List<Kontoangabe> konten, int m) => [
          for (final k in konten)
            (kontoId: k.id, von: tag(2026, m, 1), bis: DateTime.utc(2026, m + 1, 0)),
        ];

    Uebertragslage lage({
      List<Kontoangabe>? konten,
      int m = 3,
      List<Einlesezeitraum>? eingelesen,
      List<Stichwortkern> stichworte = const [],
      Map<String, Vertragskern> vertraege = const {},
      List<Buchungskern> buchungen = const [],
      Set<Knoten> belegt = const {},
      List<Zeilenkern> zeilen = const [],
    }) {
      final k = konten ?? zweiKonten;
      return _lage(
        konten: k,
        stichworte: stichworte,
        vertraege: vertraege,
        buchungen: buchungen,
        belegt: belegt,
        zeilen: zeilen,
        einlesezeitraeume: eingelesen ?? monat(k, m),
        stichtag: tag(2026, 12, 31),
      );
    }

    void ohnePaar(Zuordnung z) =>
        expect((z.zuteilung, z.paarart), (null, null), reason: 'Zeile ${z.zeileId}');

    test('Umbuchung von Hand mit dem eigenen Konto als Gegenkonto: ohne Gegenkonto', () {
      final z = _einordnen(lage(zeilen: [
        _zeile(1, giro, tag(2026, 3, 5), -200, 'Übertrag Rücklage',
            kategorieManuell: 'Umbuchung', gegenkontoManuell: giro),
      ]))[1]!;
      _pruefe(z, stufe: '1', typ: _abgang, kategorie: 'Umbuchung');
      ohnePaar(z);
    });

    test('Ausgabe von Hand mit dem eigenen Sparkonto als Gegenkonto: ohne Gegenkonto', () {
      final z = _einordnen(lage(zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 12), -50, 'Sparen Kinder',
            kategorieManuell: 'Sparen & Vorsorge', gegenkontoManuell: tagesgeld),
      ]))[1]!;
      _pruefe(z, stufe: '1', typ: _ausgabe, kategorie: 'Sparen & Vorsorge');
    });

    test('mit dem eigenen Konto als Gegenkonto nimmt die Zeile nicht an der Paarsuche teil', () {
      final l = lage(m: 4, zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Überweisung Sparen', gegenkontoManuell: giro),
        _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
      ]);
      final alle = _einordnen(l);
      for (final id in [1, 2]) {
        _pruefe(alle[id]!, stufe: '8', status: Importstatus.kategorieFehlt);
        ohnePaar(alle[id]!);
      }
      expect(_zuteilung(l), isEmpty);
      expect(offeneUebertraege(l, alle).eintraege, 0);
      // Ohne Stichwort zählt die Zeile wie mit „ausdrücklich keinem“ Gegenkonto.
      expect(erklaerungsgrad(l, zeileN(1), tagesgeld), 0);

      // Gegenprobe: Ein anderes eigenes Konto als Gegenkonto wirkt wie bisher.
      final anders = lage(m: 4, zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Überweisung Sparen', gegenkontoManuell: tagesgeld),
        _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
      ]);
      expect(erklaerungsgrad(anders, zeileN(1), tagesgeld), 2);
      expect(_zuteilung(anders)[2]!.kandidat, zeileN(1));
    });

    test('mit dem eigenen Konto als Gegenkonto erklärt das Stichwort die Zeile', () {
      final l = lage(m: 6, stichworte: [ruecklage], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 6, 4), 100, 'Übertrag Rücklage Juni',
            gegenkontoManuell: tagesgeld),
      ]);
      expect(erklaert(l, zeileN(1), giro), isTrue);
      expect(erklaerungsgrad(l, zeileN(1), giro), 1);
    });

    test('mit dem eigenen Konto als Gegenkonto bleibt der Halt wegen gleichen Stichworts aus',
        () {
      List<Zeilenkern> zeilen(int? g0) => [
            _zeile(1, giro, tag(2026, 5, 2), -30, 'Bäckerei Müller', gegenkontoManuell: g0),
            _zeile(3, giro, tag(2026, 5, 10), -80, 'Bäckerei Müller Torte'),
            _zeile(4, tagesgeld, tag(2026, 5, 11), 80, 'Gutschrift'),
          ];
      final baecker = [_stichwort(1, 'Bäckerei', 'Lebensmittel')];
      final alle = _einordnen(lage(m: 5, stichworte: baecker, zeilen: zeilen(giro)));
      _pruefe(alle[3]!,
          stufe: '4→7', typ: _ausgabe, kategorie: 'Lebensmittel', halt: Halt.moeglich);
      _pruefe(alle[4]!, stufe: '4→8', status: Importstatus.kategorieFehlt, halt: Halt.moeglich);
      _pruefe(alle[1]!, stufe: '7', typ: _ausgabe, kategorie: 'Lebensmittel');
      // Gegenprobe: Ohne gespeichertes Gegenkonto wird die Zeile zurückgehalten.
      final ohne = _einordnen(lage(m: 5, stichworte: baecker, zeilen: zeilen(null)));
      _pruefe(ohne[1]!,
          stufe: '7', typ: _ausgabe, kategorie: 'Lebensmittel', halt: Halt.gleichesStichwort);
    });

    test('ohne Paar wird eine andere Zeile über das weite Fenster bereits erfasst', () {
      final l = lage(
        buchungen: [
          _buchung(5, giro, tag(2026, 3, 20), -200, _abgang,
              gegenkonto: tagesgeld, text: 'Umbuchung'),
          _buchung(6, tagesgeld, tag(2026, 3, 20), 200, _zugang,
              gegenkonto: giro, text: 'Umbuchung'),
        ],
        zeilen: [
          _zeile(5, giro, tag(2026, 3, 5), -200, 'Überweisung'),
          _zeile(6, tagesgeld, tag(2026, 3, 6), 200, 'Gutschrift', gegenkontoManuell: tagesgeld),
        ],
      );
      final alle = _einordnen(l);
      _pruefe(alle[5]!, stufe: '2', status: Importstatus.bereitsErfasst);
      expect(alle[5]!.fensterZwilling, buchungN(5));
      _pruefe(alle[6]!, stufe: '8', status: Importstatus.kategorieFehlt);
      expect(alle[6]!.fensterZwilling, isNull);
    });

    test('Umbuchungs-Stichwort des eigenen Kontos am Eingang ohne Beleg: still Umbuchung', () {
      final z = _einordnen(lage(stichworte: [ruecklage], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 5), 100, 'Übertrag Rücklage März'),
      ]))[1]!;
      _pruefe(z, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
      ohnePaar(z);
    });

    test('Umbuchungs-Stichwort des eigenen Kontos am Eingang mit Beleg: wie bisher Umbuchung', () {
      final z = _einordnen(lage(
        eingelesen: [
          (kontoId: giro, von: tag(2026, 2, 1), bis: tag(2026, 2, 28)),
          (kontoId: tagesgeld, von: tag(2026, 3, 1), bis: tag(2026, 3, 31)),
        ],
        stichworte: [ruecklage],
        buchungen: [
          _buchung(1, tagesgeld, tag(2026, 1, 5), 100, _zugang, text: 'Übertrag Rücklage Januar'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 3, 5), 100, 'Übertrag Rücklage März')],
      ))[1]!;
      _pruefe(z, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
      expect(z.fensterZwilling, isNull);
    });

    test('Umbuchungs-Stichwort des eigenen Kontos an einer Abbuchung: still Umbuchung', () {
      final l = lage(stichworte: [ruecklage], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
      ]);
      _pruefe(_einordnen(l)[1]!, stufe: '5', typ: _abgang, kategorie: 'Umbuchung');
      // Die Abbuchung ist gegenüber jedem anderen Konto allgemein erklärt.
      expect(erklaert(l, zeileN(1), giro), isTrue);
      expect(erklaerungsgrad(l, zeileN(1), giro), 1);
      expect(erklaerungsgrad(l, zeileN(1), visa), 1);
    });

    test('Abbuchung mit Umbuchungs-Stichwort des eigenen Kontos, Gegenseite ohne Stichwort', () {
      List<Zeilenkern> zeilen(int? g0) => [
            _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück',
                gegenkontoManuell: g0),
            _zeile(2, giro, tag(2026, 3, 11), 100, 'Eingang vom Tagesgeld'),
          ];
      final l = lage(stichworte: [ruecklage], zeilen: zeilen(null));
      final z = _zuteilung(l)[1]!;
      expect((z.kandidat, z.grad, z.erklaert, z.eindeutig), (zeileN(2), 1, true, true));
      // Die Gegenseite trifft das Stichwort nicht: nur möglich.
      expect(_stimmig(l, 1), isFalse);
      var alle = _einordnen(l);
      _pruefe(alle[1]!, stufe: '4→5', typ: _abgang, kategorie: 'Umbuchung', halt: Halt.moeglich);
      _pruefe(alle[2]!, stufe: '4→8', status: Importstatus.kategorieFehlt, halt: Halt.moeglich);

      // „Kein Übertrag“: Die Zeile verlässt die Paarsuche und bucht still.
      alle = _einordnen(lage(stichworte: [ruecklage], zeilen: zeilen(gegenkontoKeines)));
      _pruefe(alle[1]!, stufe: '5', typ: _abgang, kategorie: 'Umbuchung');
      ohnePaar(alle[1]!);
      _pruefe(alle[2]!, stufe: '8', status: Importstatus.kategorieFehlt);
    });

    test('Abbuchung mit Umbuchungs-Stichwort des eigenen Kontos, Gegenseite trifft es ebenso',
        () {
      final l = lage(stichworte: [ruecklage], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
        _zeile(2, giro, tag(2026, 3, 11), 100, 'Übertrag Rücklage zurück'),
      ]);
      expect(_zuteilung(l)[1]!.grad, 3);
      final alle = _einordnen(l);
      _pruefe(alle[1]!, stufe: '3', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: giro);
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);
    });

    test('erst das Tagesgeld, dann das Giro: die gebuchte Umbuchung bekommt ihr Gegenkonto', () {
      final februarGiro = (kontoId: giro, von: tag(2026, 2, 1), bis: tag(2026, 2, 28));
      final maerzTagesgeld = (kontoId: tagesgeld, von: tag(2026, 3, 1), bis: tag(2026, 3, 31));
      final schritt1 = _einordnen(lage(
        eingelesen: [februarGiro, maerzTagesgeld],
        stichworte: [ruecklage],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück')],
      ))[1]!;
      _pruefe(schritt1, stufe: '5', typ: _abgang, kategorie: 'Umbuchung');
      expect(zuordnungUebernehmbar(schritt1), isTrue);

      final schritt2 = lage(
        stichworte: [ruecklage],
        buchungen: [
          _buchung(1, tagesgeld, tag(2026, 3, 10), -100, _abgang,
              text: 'Übertrag Rücklage zurück'),
        ],
        zeilen: [_zeile(2, giro, tag(2026, 3, 11), 100, 'Übertrag Rücklage zurück')],
      );
      expect(erklaerungsgrad(schritt2, zeileN(2), tagesgeld), 2);
      expect(erklaerungsgrad(schritt2, buchungN(1), giro), 0);
      final z = _einordnen(schritt2)[2]!;
      _pruefe(z, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);
      expect(gegenkontoBeimUebernehmen(schritt2, z), (
        seite: buchungN(1),
        art: Aenderungsart.nurGegenkonto,
        typ: null,
        kategorie: null,
        gegenkontoId: giro,
        vorherSchreiben: false,
      ));
    });

    test('erst das Giro, dann das Tagesgeld: wie bisher, mit höherem Grad', () {
      final schritt1 = _einordnen(lage(
        eingelesen: [
          (kontoId: giro, von: tag(2026, 3, 1), bis: tag(2026, 3, 31)),
          (kontoId: tagesgeld, von: tag(2026, 2, 1), bis: tag(2026, 2, 28)),
        ],
        stichworte: [ruecklage],
        zeilen: [_zeile(2, giro, tag(2026, 3, 11), 100, 'Übertrag Rücklage zurück')],
      ))[2]!;
      _pruefe(schritt1, stufe: '6', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);

      final schritt2 = lage(
        stichworte: [ruecklage],
        buchungen: [
          _buchung(2, giro, tag(2026, 3, 11), 100, _zugang,
              gegenkonto: tagesgeld, text: 'Übertrag Rücklage zurück'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück')],
      );
      expect(_zuteilung(schritt2)[1]!.grad, 3);
      _pruefe(_einordnen(schritt2)[1]!,
          stufe: '3', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: giro);
    });

    test('Umbuchungs-Stichwort des eigenen Kontos an einer Abbuchung aufs Sparkonto: Frage bleibt',
        () {
      final sparplan = _stichwort(2, 'Sparplan', 'Umbuchung', gegenkonto: giro);
      final l = lage(m: 4, stichworte: [sparplan], zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
        _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift', gegenkontoManuell: giro),
      ]);
      expect(_zuteilung(l)[1]!.grad, 3);
      final alle = _einordnen(l);
      _pruefe(alle[1]!,
          stufe: '3',
          status: Importstatus.kategorieFehlt,
          gegenkonto: tagesgeld,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.abgangAufSparkonto);
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: giro);

      // Ohne den Auszug des Tagesgelds: still Umbuchung ohne Gegenkonto.
      final allein = _einordnen(lage(
        eingelesen: [(kontoId: giro, von: tag(2026, 4, 1), bis: tag(2026, 4, 30))],
        stichworte: [sparplan],
        zeilen: [_zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan')],
      ))[1]!;
      _pruefe(allein, stufe: '5', typ: _abgang, kategorie: 'Umbuchung');
    });

    test('nur die Abgangsseite allgemein erklärt: stimmig nur, wenn der Zugang dasselbe '
        'Stichwort trifft', () {
      Uebertragslage l(String textZugang) => lage(
            m: 4,
            stichworte: [ruecklage],
            buchungen: [_buchung(3, giro, tag(2026, 4, 15), 150, _zugang, text: textZugang)],
            zeilen: [_zeile(1, tagesgeld, tag(2026, 4, 14), -150, 'Übertrag Rücklage April')],
          );
      final trifft = l('Übertrag Rücklage April');
      final z = _einordnen(trifft)[1]!;
      _pruefe(z, stufe: '3', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: giro);
      expect(gegenkontoBeimUebernehmen(trifft, z), (
        seite: buchungN(3),
        art: Aenderungsart.nurGegenkonto,
        typ: null,
        kategorie: null,
        gegenkontoId: tagesgeld,
        vorherSchreiben: false,
      ));

      final verfehlt = _einordnen(l('Einzahlung'))[1]!;
      _pruefe(verfehlt,
          stufe: '4→5', typ: _abgang, kategorie: 'Umbuchung', halt: Halt.moeglich);
    });

    test('ein Sparraten-Stichwort des eigenen Kontos fragt weiter nach', () {
      final l = lage(m: 2, stichworte: [
        _stichwort(1, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: tagesgeld),
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 2, 5), 300, 'Sparplan Eingang'),
        _zeile(2, tagesgeld, tag(2026, 2, 6), -50, 'Sparplan Rückbuchung'),
      ]);
      final alle = _einordnen(l);
      _pruefe(alle[1]!,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.zugangOhneBeleg);
      _pruefe(alle[2]!,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.stichwortWiderspricht,
          anlass: Uebertragsgrund.abgangMitZugangsstichwort);
      expect(erklaerungsgrad(l, zeileN(2), giro), 0);
    });

    test('ein Stichwort auf Zahlungen, dessen Vertrag aufs eigene Konto zahlt, fragt weiter nach',
        () {
      final l = lage(
        m: 2,
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: tagesgeld),
        },
        stichworte: [
          _stichwort(1, 'Bausparen', 'Umbuchung',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 2, 6), -50, 'Bausparen Rückbuchung')],
      );
      _pruefe(_einordnen(l)[1]!,
          stufe: '5',
          status: Importstatus.kategorieFehlt,
          grund: Kategoriegrund.stichwortWiderspricht,
          anlass: Uebertragsgrund.abgangMitZugangsstichwort);
      expect(erklaerungsgrad(l, zeileN(1), giro), 0);
    });

    test('still als Umbuchung gebucht, mit gleichem Umsatz auf einem anderen Konto', () {
      final z = _einordnen(lage(
        m: 5,
        stichworte: [ruecklage],
        buchungen: [
          _buchung(7, giro, tag(2026, 5, 4), 120, _einnahme,
              kategorie: 'Sonstiges', text: 'Rückzahlung Verein'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 5, 5), 120, 'Übertrag Rücklage Mai')],
      ))[1]!;
      _pruefe(z, stufe: '5', typ: _zugang, kategorie: 'Umbuchung', halt: Halt.gleicherUmsatz);
      expect(z.gleicherUmsatz, [buchungN(7)]);
    });

    test('„Kreditraten“ von Hand im Haushaltsbuch behält kein Sparkonto', () {
      final ausWahl = _einordnen(
          lage(zeilen: [
            _zeile(1, giro, tag(2026, 3, 1), -97, 'Rate Maerz',
                kategorieManuell: 'Kreditraten', gegenkontoManuell: tagesgeld),
          ]),
          zielVonHand: {1: Importziel.haushaltsbuch})[1]!;
      _pruefe(ausWahl, stufe: '1', typ: _ausgabe, kategorie: 'Kreditraten');
      ohnePaar(ausWahl);

      final ausStichwort = _einordnen(
          lage(stichworte: [
            _stichwort(1, 'Sparrate', 'Sparen & Vorsorge', gegenkonto: tagesgeld),
          ], zeilen: [
            _zeile(1, giro, tag(2026, 3, 1), -97, 'Sparrate Maerz',
                kategorieManuell: 'Kreditraten'),
          ]),
          zielVonHand: {1: Importziel.haushaltsbuch})[1]!;
      _pruefe(ausStichwort, stufe: '1', typ: _ausgabe, kategorie: 'Kreditraten');
    });

    test('eine Kategorie von Hand in keiner Liste behält kein Sparkonto aus der Wahl', () {
      final z = _einordnen(lage(m: 6, zeilen: [
        _zeile(1, giro, tag(2026, 6, 7), -18, 'Einkauf Markt',
            kategorieManuell: 'Hobby', gegenkontoManuell: tagesgeld),
      ]))[1]!;
      _pruefe(z, stufe: '1', typ: _ausgabe, kategorie: 'Hobby');
    });

    test('eine Kategorie von Hand in keiner Liste behält kein Sparkonto aus der Gegenseite', () {
      final l = lage(m: 7, zeilen: [
        _zeile(1, giro, tag(2026, 7, 10), -300, 'Ueberweisung Juli', kategorieManuell: 'Hobby'),
        _zeile(2, tagesgeld, tag(2026, 7, 11), 300, 'Gutschrift Juli', gegenkontoManuell: giro),
      ]);
      final alle = _einordnen(l);
      _pruefe(alle[1]!, stufe: '1', typ: _ausgabe, kategorie: 'Hobby');
      expect(alle[1]!.paarart, Paarart.stimmig);
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: giro);

      // Übernommen: Die Ausgabe ohne Gegenkonto ist keine Gegenbuchung der
      // Umbuchung aufs Tagesgeld; nach dem Fenster fehlt sie dort.
      final gebucht = <Fehlbuchung>[
        (id: 1, kontoId: giro, gegenkontoId: null, typ: _ausgabe, vorzeichen: -1,
            datum: tag(2026, 7, 10), cent: 30000, kategorie: 'Hobby', text: 'Ueberweisung Juli'),
        (id: 2, kontoId: tagesgeld, gegenkontoId: giro, typ: _zugang, vorzeichen: 1,
            datum: tag(2026, 7, 11), cent: 30000, kategorie: 'Umbuchung', text: 'Gutschrift Juli'),
      ];
      final paare = paareDerLage(lage(m: 7, buchungen: [
        _buchung(1, giro, tag(2026, 7, 10), -300, _ausgabe, kategorie: 'Hobby'),
        _buchung(2, tagesgeld, tag(2026, 7, 11), 300, _zugang, gegenkonto: giro),
      ]));
      expect(paare, isEmpty);
      final konten = <int, Fehlkonto>{
        for (final k in zweiKonten)
          k.id: (
            id: k.id,
            art: k.art,
            anfangsstandAm: k.anfangsstandAm,
            geschlossenAm: k.geschlossenAm,
            zielkontoWaehlbar: istSparkonto(k.art),
          ),
      };
      List<int> fehlt(DateTime stichtag) =>
          gegenbuchungFehlt(buchungen: gebucht, paare: paare, konten: konten, stichtag: stichtag);
      expect(fehlt(tag(2026, 7, 16)), isEmpty);
      expect(fehlt(tag(2026, 7, 17)), [2]);
    });

    test('eine Kategorie von Hand in keiner Liste gibt der gebuchten Gegenseite kein Konto', () {
      final l = lage(
        m: 7,
        buchungen: [
          _buchung(7, tagesgeld, tag(2026, 7, 11), 300, _zugang, text: 'Gutschrift Juli'),
        ],
        zeilen: [
          _zeile(1, giro, tag(2026, 7, 10), -300, 'Ueberweisung Juli',
              kategorieManuell: 'Hobby', gegenkontoManuell: tagesgeld),
        ],
      );
      final z = _einordnen(l)[1]!;
      _pruefe(z, stufe: '1', typ: _ausgabe, kategorie: 'Hobby');
      expect(z.paarart, Paarart.stimmig);
      expect(gegenkontoBeimUebernehmen(l, z), isNull);
    });

    test('Ausgaben-Kategorien, „Sonstiges“ und Umbuchung von Hand behalten das Sparkonto', () {
      final alle = _einordnen(lage(m: 8, zeilen: [
        _zeile(1, giro, tag(2026, 8, 3), -60, 'Sparen Extra',
            kategorieManuell: 'Sparen & Vorsorge', gegenkontoManuell: tagesgeld),
        _zeile(2, giro, tag(2026, 8, 4), -20, 'Diverses',
            kategorieManuell: 'Sonstiges', gegenkontoManuell: tagesgeld),
        _zeile(3, giro, tag(2026, 8, 5), -40, 'Umbuchung Rest',
            kategorieManuell: 'Umbuchung', gegenkontoManuell: tagesgeld),
      ]));
      _pruefe(alle[1]!,
          stufe: '1', typ: _ausgabe, kategorie: 'Sparen & Vorsorge', gegenkonto: tagesgeld);
      _pruefe(alle[2]!, stufe: '1', typ: _ausgabe, kategorie: 'Sonstiges', gegenkonto: tagesgeld);
      _pruefe(alle[3]!, stufe: '1', typ: _abgang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);
    });

    test('Umbuchung von Hand: ein Stichwort außerhalb der Ausgaben gibt kein Gegenkonto', () {
      final l = lage(m: 8, stichworte: [verein], zeilen: [
        _zeile(1, giro, tag(2026, 8, 5), -40, 'Vereinskasse Umlage', kategorieManuell: 'Umbuchung'),
        _zeile(2, giro, tag(2026, 8, 6), -21, 'Vereinskasse Beitrag'),
      ]);
      final alle = _einordnen(l);
      _pruefe(alle[1]!, stufe: '1', typ: _abgang, kategorie: 'Umbuchung');
      // Die Stufe nach dem Stichwort liest sein Konto weiter.
      _pruefe(alle[2]!, stufe: '6', typ: _ausgabe, kategorie: 'Hobby');
      expect(stichwortKonto(l, verein), tagesgeld);
    });

    test('ein Stichwort unter einer Kategorie nur der Einnahmen erklärt kein Paar', () {
      final l = lage(stichworte: [
        _stichwort(5, 'Zinsen Tagesgeld', 'Kapitalerträge', gegenkonto: tagesgeld),
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 31), 5, 'Zinsen Tagesgeld Q1'),
        _zeile(2, giro, tag(2026, 3, 31), -5, 'Zinsen Tagesgeld Korrektur'),
      ]);
      expect(erklaerungsgrad(l, zeileN(1), giro), 0);
      expect(erklaerungsgrad(l, zeileN(2), tagesgeld), 0);
      final z = _zuteilung(l)[1]!;
      expect((z.kandidat, z.grad, z.erklaert), (zeileN(2), 0, false));
      final alle = _einordnen(l);
      _pruefe(alle[1]!,
          stufe: '4→5',
          status: Importstatus.kategorieFehlt,
          halt: Halt.moeglich,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.zugangOhneBeleg);
      _pruefe(alle[2]!,
          stufe: '4→6', typ: _ausgabe, kategorie: 'Kapitalerträge', halt: Halt.moeglich);
    });

    test('gebuchte Ausgabe aufs Sparkonto: ein Stichwort außerhalb der Ausgaben macht sie nicht '
        'stimmig', () {
      final l = lage(
        m: 8,
        stichworte: [verein],
        buchungen: [
          _buchung(4, giro, tag(2026, 8, 5), -40, _ausgabe,
              kategorie: 'Hobby', text: 'Vereinskasse August'),
        ],
        zeilen: [
          _zeile(1, tagesgeld, tag(2026, 8, 6), 40, 'Gutschrift', gegenkontoManuell: giro),
        ],
      );
      final z = _einordnen(l)[1]!;
      _pruefe(z, stufe: '4→8', status: Importstatus.kategorieFehlt, halt: Halt.moeglich);
      expect(z.zuteilung!.kandidat, buchungN(4));
      expect(z.paarart, Paarart.moeglich);
    });

    test('Stichwort auf Zahlungen mit Zielkonto des Vertrags erklärt weiter', () {
      final alle = _einordnen(lage(
        m: 2,
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge',
              zielkontoId: tagesgeld),
        },
        stichworte: [
          _stichwort(1, 'Bausparen', 'Sparen & Vorsorge',
              ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag'),
        ],
        zeilen: [
          _zeile(1, giro, tag(2026, 2, 3), -100, 'Bausparen Februar'),
          _zeile(2, tagesgeld, tag(2026, 2, 4), 100, 'Eingang'),
        ],
      ));
      _pruefe(alle[1]!,
          stufe: '3', status: Importstatus.neuZahlungen, kategorie: 'Sparen & Vorsorge');
      expect((alle[1]!.vertrag, alle[1]!.paarart), ('Bausparvertrag', Paarart.stimmig));
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: giro);
    });

    test('mit nur einem Konto wie bisher', () {
      final alle = _einordnen(_lage(
        konten: [_giro],
        stichworte: [_stichwort(6, 'Übertrag', 'Umbuchung', gegenkonto: giro)],
        zeilen: [
          _zeile(1, giro, tag(2026, 5, 4), 500, 'Übertrag Tagesgeld'),
          _zeile(2, giro, tag(2026, 5, 6), -500, 'Übertrag Tagesgeld'),
          _zeile(3, giro, tag(2026, 5, 7), -40, 'Vereinskasse',
              kategorieManuell: 'Hobby', gegenkontoManuell: giro),
        ],
      ));
      _pruefe(alle[1]!, stufe: '7', typ: _zugang, kategorie: 'Umbuchung');
      _pruefe(alle[2]!, stufe: '7', typ: _abgang, kategorie: 'Umbuchung');
      _pruefe(alle[3]!, stufe: '1', typ: _ausgabe, kategorie: 'Hobby');
      for (final z in alle.values) {
        ohnePaar(z);
      }
    });

    test('eigenes Konto als Gegenkonto und Umbuchungs-Stichwort zugleich', () {
      final alle = _einordnen(lage(m: 6, stichworte: [ruecklage], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 6, 4), 100, 'Übertrag Rücklage Juni',
            gegenkontoManuell: tagesgeld),
        _zeile(2, giro, tag(2026, 6, 3), -100, 'Dauerauftrag'),
      ]));
      _pruefe(alle[1]!, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
      ohnePaar(alle[1]!);
      _pruefe(alle[2]!, stufe: '8', status: Importstatus.kategorieFehlt);
      ohnePaar(alle[2]!);
    });

    test('Zinsen, die ein Umbuchungs-Stichwort des eigenen Kontos treffen: still Umbuchung', () {
      final z = _einordnen(lage(m: 12, stichworte: [
        _stichwort(8, 'Tagesgeld', 'Umbuchung', gegenkonto: tagesgeld),
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 12, 31), 18.40, 'Zinsen Tagesgeld 2026'),
      ]))[1]!;
      _pruefe(z, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
    });

    test('Eingang auf dem Gemeinschaftskonto mit Umbuchungs-Stichwort: still Umbuchung', () {
      final konten = [_giro, _haushalt];
      final z = _einordnen(lage(
        konten: konten,
        m: 5,
        stichworte: [_stichwort(10, 'Haushaltsgeld', 'Umbuchung', gegenkonto: haushalt)],
        buchungen: [
          _buchung(8, giro, tag(2026, 5, 1), -400, _abgang, gegenkonto: haushalt),
          _buchung(9, haushalt, tag(2026, 5, 1), 400, _zugang, gegenkonto: giro),
        ],
        belegt: {buchungN(8), buchungN(9)},
        zeilen: [_zeile(7, haushalt, tag(2026, 5, 3), 400, 'Dauerauftrag Haushaltsgeld')],
      ))[7]!;
      _pruefe(z, stufe: '5', typ: _zugang, kategorie: 'Umbuchung');
      ohnePaar(z);
      expect(z.fensterZwilling, isNull);
    });

    test('der höhere Grad der Abbuchung nimmt einer anderen Zeile das Paar', () {
      final alle = _einordnen(lage(
        konten: [_giro, _tagesgeld, _haushalt],
        stichworte: [ruecklage, _stichwort(2, 'Bäckerei', 'Lebensmittel')],
        zeilen: [
          _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
          _zeile(4, haushalt, tag(2026, 3, 10), -100, 'Bäckerei Müller'),
          _zeile(2, giro, tag(2026, 3, 11), 100, 'Eingang'),
        ],
      ));
      _pruefe(alle[1]!, stufe: '4→5', typ: _abgang, kategorie: 'Umbuchung', halt: Halt.moeglich);
      _pruefe(alle[2]!, stufe: '4→8', status: Importstatus.kategorieFehlt, halt: Halt.moeglich);
      expect(alle[2]!.zuteilung!.kandidat, zeileN(1));
      _pruefe(alle[4]!, stufe: '7', typ: _ausgabe, kategorie: 'Lebensmittel');
      ohnePaar(alle[4]!);
      expect(zuordnungUebernehmbar(alle[4]!), isTrue);
    });

    test('ein Stichwort außerhalb der Ausgaben ändert die Frage aufs Sparkonto nicht', () {
      final konten = [_giro, _tagesgeld, tagesgeldB];
      final l = lage(
        konten: konten,
        m: 10,
        stichworte: [_stichwort(9, 'Zinsgutschrift', 'Kapitalerträge', gegenkonto: tagesgeld)],
        zeilen: [
          _zeile(1, tagesgeld, tag(2026, 10, 10), -500, 'Zinsgutschrift Umbuchung'),
          _zeile(2, tagesgeldB.id, tag(2026, 10, 11), 500, 'Eingang', gegenkontoManuell: tagesgeld),
        ],
      );
      final alle = _einordnen(l);
      _pruefe(alle[1]!,
          stufe: '3',
          status: Importstatus.kategorieFehlt,
          gegenkonto: tagesgeldB.id,
          grund: Kategoriegrund.gegenseiteUnklar,
          anlass: Uebertragsgrund.abgangAufSparkonto);
      _pruefe(alle[2]!, stufe: '3', typ: _zugang, kategorie: 'Umbuchung', gegenkonto: tagesgeld);
    });

    test('eine Gebühr auf der Karte, deren Text das Stichwort der Abrechnung trifft, wird still '
        'Umbuchung', () {
      // Das Stichwort für die Abrechnung auf dem Giro nennt die Karte selbst.
      // Eine Gebühr auf der Karte mit demselben Wort gilt deshalb als Geld
      // zwischen den eigenen Konten und zählt nicht als Ausgabe.
      final karte = _stichwort(1, 'VISA', 'Umbuchung', gegenkonto: visa);
      final l = lage(konten: [_giro, _visa], m: 5, stichworte: [karte], zeilen: [
        _zeile(1, visa, tag(2026, 5, 20), -30, 'Visa Jahresgebuehr'),
      ]);
      final z = _einordnen(l)[1]!;
      _pruefe(z, stufe: '5', typ: _abgang, kategorie: 'Umbuchung');
      ohnePaar(z);
      expect(z.stichwort?.id, karte.id);
    });
  });
}
