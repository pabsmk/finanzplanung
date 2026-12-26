import 'package:finanzplanung/data/db/datenbank.dart'
    show BuchungZeile, StichwortZeile, ZahlungZeile;
import 'package:finanzplanung/domain/konten/konten.dart' show gegenkontoKeines;
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragstexte.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart'
    show Belegquelle, Belegquellen, Buchungsquelle, Zahlungsquelle;
import 'package:flutter_test/flutter_test.dart';

// Die Formatierer setzen vor „€“ ein geschütztes Leerzeichen.
const _eur = ' €';

// Das Minuszeichen in den Klammern der Wirkungszeile.
const _minus = '−';

const _giro = 1, _tagesgeld = 2, _visa = 3, _haushalt = 4, _sparbuch = 5;

Kontoangabe _konto(int id, String name, String art, {DateTime? geschlossenAm}) => (
      id: id,
      bestand: id == _giro,
      name: name,
      art: art,
      hatAnfangsstand: true,
      anfangsstandAm: DateTime.utc(2026, 1, 1),
      geschlossenAm: geschlossenAm,
      hauptkonto: id == _giro,
      position: id,
    );

Stichwortkern _stichwort(int id, String text,
        {String kategorie = 'Umbuchung',
        Importziel ziel = Importziel.haushaltsbuch,
        String? vertrag,
        int? gegenkonto}) =>
    (
      id: id,
      position: id,
      stichwort: text,
      kategorie: kategorie,
      ziel: ziel,
      vertrag: vertrag,
      kredit: false,
      gegenkontoId: gegenkonto,
      nurText: false,
      keinUebertrag: false,
    );

final _tagesgeldwort = _stichwort(1, 'Tagesgeld', gegenkonto: _tagesgeld);
final _bonuswort = _stichwort(2, 'Bonus ~*plus', kategorie: 'Lebensmittel', gegenkonto: _haushalt);
final _bausparwort = _stichwort(3, 'Bausparen',
    kategorie: 'Sparen & Vorsorge', ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag');

// Zeilen: eine Abbuchung auf dem Girokonto, ein Eingang auf dem Tagesgeld und
// einer auf dem Haushaltskonto.
const _abgang = 10, _eingang = 11, _haushaltseingang = 12;

final _lage = Uebertragslage(
  konten: [
    _konto(_giro, 'Giro Alltag', 'Girokonto'),
    _konto(_tagesgeld, 'Tagesgeld Beispielbank', 'Tagesgeld/Sparkonto'),
    _konto(_visa, 'Visa Musterkarte', 'Kreditkarte'),
    _konto(_haushalt, 'Haushaltskonto', 'Gemeinschaftskonto'),
    _konto(_sparbuch, 'Sparbuch alt', 'Tagesgeld/Sparkonto',
        geschlossenAm: DateTime.utc(2026, 6, 30)),
  ],
  stichworte: [_tagesgeldwort, _bonuswort, _bausparwort],
  vertraege: {
    'Bausparvertrag':
        (name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge', zielkontoId: _tagesgeld),
    'Handyvertrag': (name: 'Handyvertrag', kategorie: 'Telefon', zielkontoId: null),
  },
  buchungen: [
    (
      id: 20,
      kontoId: _giro,
      datum: DateTime.utc(2026, 11, 14),
      cent: 30000,
      typ: 'Umbuchung (Abgang)',
      vorzeichen: -1,
      kategorie: 'Umbuchung',
      gegenkontoId: _tagesgeld,
      text: 'Übertrag Tagesgeld',
    ),
    (
      id: 21,
      kontoId: _giro,
      datum: DateTime.utc(2026, 11, 12),
      cent: 5000,
      typ: 'Ausgabe',
      vorzeichen: -1,
      kategorie: 'Sparen & Vorsorge',
      gegenkontoId: _tagesgeld,
      text: 'Sparrate November',
    ),
    (
      id: 22,
      kontoId: _haushalt,
      datum: DateTime.utc(2026, 11, 3),
      cent: 2550,
      typ: 'Ausgabe',
      vorzeichen: -1,
      kategorie: 'Lebensmittel',
      gegenkontoId: null,
      text: 'Wochenmarkt Musterstadt',
    ),
  ],
  zahlungen: [
    (
      id: 30,
      kontoId: _giro,
      datum: DateTime.utc(2026, 11, 5),
      cent: 10000,
      zufluss: null,
      vertrag: 'Bausparvertrag',
      kreditrate: false,
      text: 'Bausparrate November',
    ),
  ],
  zeilen: [
    (
      id: _abgang,
      kontoId: _giro,
      datum: DateTime.utc(2026, 11, 16),
      betrag: -300,
      text: 'Dauerauftrag Sparen',
      kategorieManuell: '',
      gegenkontoManuell: null,
    ),
    (
      id: _eingang,
      kontoId: _tagesgeld,
      datum: DateTime.utc(2026, 11, 17),
      betrag: 300,
      text: 'Gutschrift Sparen',
      kategorieManuell: '',
      gegenkontoManuell: null,
    ),
    (
      id: _haushaltseingang,
      kontoId: _haushalt,
      datum: DateTime.utc(2026, 11, 4),
      betrag: 25.5,
      text: 'Rückzahlung Einkauf',
      kategorieManuell: '',
      gegenkontoManuell: null,
    ),
  ],
  belegt: const {},
  einlesezeitraeume: const [],
  einnahmen: const ['Gehalt', 'Sonstiges'],
  ausgaben: const ['Lebensmittel', 'Sparen & Vorsorge', 'Sonstiges'],
  stichtag: DateTime.utc(2026, 11, 20),
  abgeschlosseneJahre: const {},
);

Knoten _zeileK(int id) => (art: Knotenart.zeile, id: id);
Knoten _buchungK(int id) => (art: Knotenart.buchung, id: id);
Knoten _zahlungK(int id) => (art: Knotenart.zahlung, id: id);

Zuteilung _zuteilung(Knoten? kandidat, {List<Knoten>? kandidaten}) => (
      mehrdeutig: kandidat == null,
      kandidat: kandidat,
      grad: 1,
      erklaert: kandidat != null,
      eindeutig: kandidat != null,
      kandidaten: kandidaten ?? [?kandidat],
    );

Zuordnung _z(
  int zeileId, {
  int stufe = 7,
  Halt halt = Halt.keiner,
  Uebertragsgrund? grund,
  String? basistyp = 'Ausgabe',
  int? gegenkonto,
  Zuteilung? zuteilung,
  Stichwortkern? stichwort,
  int? wieFrueher,
  List<Knoten> gleicherUmsatz = const [],
  Knoten? zwilling,
}) =>
    Zuordnung(
      zeileId: zeileId,
      stufe: stufe,
      ueberStufe4: false,
      status: grund == null ? Importstatus.neuHaushaltsbuch : Importstatus.kategorieFehlt,
      typ: grund == null ? basistyp : null,
      kategorie: null,
      ziel: Importziel.haushaltsbuch,
      vertrag: null,
      grund: grund == null ? Kategoriegrund.keiner : Kategoriegrund.gegenseiteUnklar,
      uebertragsgrund: grund,
      vertragspartner: false,
      gegenkontoId: gegenkonto,
      halt: halt,
      gegenkontoWieFrueher: wieFrueher,
      zuteilung: zuteilung,
      paarart: null,
      stichwort: stichwort,
      basis: (
        status: Importstatus.neuHaushaltsbuch,
        typ: basistyp,
        kategorie: null,
        ziel: Importziel.haushaltsbuch,
        grund: Kategoriegrund.keiner,
        vertragspartner: false,
        vertrag: null,
      ),
      ausStufe7: false,
      fensterZwilling: zwilling,
      gleicherUmsatz: gleicherUmsatz,
    );

Wirkungszeile _wirkung(
  Uebertragsziel ziel, {
  bool ohneAndereSeite = false,
  String text = 'Dauerauftrag Sparen',
  String? kategorie,
  String? monat,
  int cent = 30000,
  String? vertrag,
  int? gegenkonto = _tagesgeld,
  int? kontoAndereSeite,
  String? textAndereSeite,
  ({String typ, String kategorie, String text})? zugangGebucht,
  bool zahlungWirdUmbuchung = false,
  Stichwortumbuchung? stichwortumbuchung,
}) =>
    (
      ziel: ziel,
      ohneAndereSeite: ohneAndereSeite,
      text: text,
      kategorie: kategorie,
      monat: monat,
      cent: cent,
      vertrag: vertrag,
      gegenkonto: gegenkonto,
      kontoAndereSeite: kontoAndereSeite,
      textAndereSeite: textAndereSeite,
      zugangGebucht: zugangGebucht,
      zahlungWirdUmbuchung: zahlungWirdUmbuchung,
      stichwortumbuchung: stichwortumbuchung,
    );

/// Die Konten von [_lage] mit [stichworte] und den offenen Zeilen [zeilen],
/// ohne Buchungen und Zahlungen.
Uebertragslage _eigeneLage(List<Stichwortkern> stichworte, List<Zeilenkern> zeilen) =>
    Uebertragslage(
      konten: _lage.konten,
      stichworte: stichworte,
      vertraege: const {},
      buchungen: const [],
      zahlungen: const [],
      zeilen: zeilen,
      belegt: const {},
      einlesezeitraeume: const [],
      einnahmen: _lage.einnahmen,
      ausgaben: _lage.ausgaben,
      stichtag: _lage.stichtag,
      abgeschlosseneJahre: const {},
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

/// Die Einordnung wie im Kontoimport, mit der Regel für Importzeilen ohne
/// Verträge.
Map<int, Zuordnung> _einordnen(Uebertragslage lage) {
  final zeilen = {
    for (final s in lage.stichworte)
      s.id: StichwortZeile(
        id: s.id,
        position: s.position,
        stichwort: s.stichwort,
        kategorie: s.kategorie,
        ziel: s.ziel.bezeichnung,
        zahlungsart: '',
        zuordnung: null,
        gegenkontoId: s.gegenkontoId,
        nurText: s.nurText,
        keinUebertrag: s.keinUebertrag,
      ),
  };
  return einordnen(lage, genauErfasst: const {}, grundregel: (zeile, s, bereitsErfasst) {
    final regel = importregel(
      umsatz: Umsatz(
        buchungstag: zeile.datum,
        text: zeile.text,
        betrag: zeile.betrag,
        kategorieManuell: zeile.kategorieManuell,
      ),
      stichwort: s == null ? null : zeilen[s.id],
      bereitsErfasst: bereitsErfasst,
      einnahmen: lage.einnahmen,
      ausgaben: lage.ausgaben,
    );
    return (
      status: regel.status,
      typ: regel.typ,
      kategorie: regel.kategorie,
      ziel: regel.ziel,
      grund: regel.grund,
      vertragspartner: regel.vertragspartner,
      vertrag: null,
    );
  });
}

/// Der Satz unter „Kein Übertrag“ an der zurückgehaltenen Zeile [id].
String _keinUebertragSatz(Uebertragslage lage, int id) {
  final z = _einordnen(lage)[id]!;
  expect(z.halt, Halt.moeglich);
  final w = wirkungszeile(lage, z, (
    ziel: Uebertragsziel.keinUebertrag,
    kandidat: null,
    gegenkonto: null,
    kategorie: null,
    keinUebertragAn: id,
  ))!;
  return wirkungssatz(lage, w);
}

/// Stufe, Typ und Gegenkonto der Zeile [id], wenn an ihr „ausdrücklich kein
/// Gegenkonto“ gespeichert ist – so steht es nach „Kein Übertrag“.
(int, String?, int?) _nachKeinem(Uebertragslage lage, int id) {
  final n = _einordnen(_eigeneLage(lage.stichworte, [
    for (final z in lage.zeilen)
      z.id == id
          ? _zeile(z.id, z.kontoId, z.datum, z.betrag, z.text,
              kategorieManuell: z.kategorieManuell, gegenkontoManuell: gegenkontoKeines)
          : z,
  ]))[id]!;
  return (n.stufe, n.typ, n.gegenkontoId);
}

const _alterSatz = 'Danach ordnet die App diese Zeile wie eine normale Einnahme oder Ausgabe ein';

Gruppenschluessel _schluessel(Eintragsart art, {int? konto, int? stichwort, int? zeileId}) => (
      art: art,
      kontoAb: null,
      kontoZu: null,
      stichwortAb: null,
      stichwortZu: null,
      zeileId: zeileId,
      konto: konto,
      stichwort: stichwort,
    );

Sammelgruppe _paargruppe({int? stichwortAb, int? stichwortZu}) => (
      schluessel: _schluessel(Eintragsart.paar),
      eintraege: const [],
      kopf: (
        kontoAb: _giro,
        kontoZu: _tagesgeld,
        stichwortAb: stichwortAb,
        stichwortZu: stichwortZu,
      ),
    );

StichwortZeile _stichwortZeile({
  String ziel = 'Haushaltsbuch',
  String? zahlungsart,
  String? zuordnung,
  int? gegenkonto,
  bool? nurText,
  bool? keinUebertrag,
}) =>
    StichwortZeile(
      id: 1,
      position: 1,
      stichwort: 'Tagesgeld',
      kategorie: 'Umbuchung',
      ziel: ziel,
      zahlungsart: zahlungsart,
      zuordnung: zuordnung,
      gegenkontoId: gegenkonto,
      nurText: nurText,
      keinUebertrag: keinUebertrag,
    );

void main() {
  group('Importliste', () {
    test('Kurzgrund je Anlass wörtlich und höchstens 28 Zeichen', () {
      final erwartet = {
        Uebertragsgrund.abgangAufSparkonto: 'Sparrate oder umgeschichtet?',
        Uebertragsgrund.zugangOhneBeleg: 'Eigenes Konto oder Einnahme?',
        Uebertragsgrund.zugangNenntAnderesKonto: 'Erstattung oder Umbuchung?',
        Uebertragsgrund.vertragZahltAufAnderesKonto: 'Einnahme oder Umbuchung?',
        Uebertragsgrund.abgangMitZugangsstichwort: 'Stichwort passt nicht',
        Uebertragsgrund.ausgabeAufNichtSparkonto: 'Stichwort passt nicht',
        Uebertragsgrund.zugangAufSammelkonto: 'Einnahme oder Umbuchung?',
        Uebertragsgrund.stichwortEinerSparrate: 'Erstattung oder Umbuchung?',
      };
      for (final MapEntry(key: grund, value: satz) in erwartet.entries) {
        final text = kurzgrund(_z(_eingang, grund: grund, basistyp: 'Einnahme'));
        expect(text, satz, reason: '$grund');
        expect(text.length, lessThanOrEqualTo(28), reason: text);
      }
      expect(Uebertragsgrund.values.toSet(), erwartet.keys.toSet());
    });

    test('Kurzgrund am Sammelkonto folgt dem Typ der Grundregel; ohne Anlass wie bisher', () {
      expect(
          kurzgrund(_z(_haushaltseingang,
              grund: Uebertragsgrund.zugangAufSammelkonto, basistyp: 'Erstattung')),
          'Erstattung oder Umbuchung?');
      expect(
          kurzgrund(_z(_haushaltseingang,
              grund: Uebertragsgrund.zugangAufSammelkonto, basistyp: 'Einnahme')),
          'Einnahme oder Umbuchung?');
      expect(kurzgrund(_z(_haushaltseingang)), 'kein Stichwort passt');
    });

    test('still eingeordnet ohne Stichwort: Übertrag mit dem anderen Konto', () {
      expect(kurzgrundUebertragMit(_lage, _z(_eingang, stufe: 3, gegenkonto: _giro)),
          'Übertrag mit „Giro Alltag“');
    });

    test('trotz „Kein Übertrag“ bucht das Stichwort: das Neue vorn, das Stichwort wie gegeben', () {
      expect(kurzgrundTrotzKeinUebertrag('Übertrag Rücklage'),
          'trotz „Kein Übertrag“: Stichwort „Übertrag Rücklage“');
      expect(kurzgrundTrotzKeinUebertrag('Abo * Premium'),
          'trotz „Kein Übertrag“: Stichwort „Abo * Premium“');
    });

    test('Statuszeilen wörtlich und höchstens 22 Zeichen', () {
      final erwartet = {
        Statuszeile.moeglicherUebertrag: 'Übertrag? – prüfen',
        Statuszeile.gleichesStichwort: 'Übertrag? – prüfen',
        Statuszeile.gleicherUmsatz: 'doppelt? – prüfen',
        Statuszeile.wieFrueher: 'wie früher? – prüfen',
      };
      for (final MapEntry(key: s, value: text) in erwartet.entries) {
        expect(statuszeilentext(s), text);
        expect(statuszeilentext(s).length, lessThanOrEqualTo(22));
      }
    });

    test('Tooltip je Lage: Zugang, Abgang, mehrdeutig, gleiches Stichwort, gleicher Umsatz, '
        'wie früher', () {
      expect(
          statuszeilentooltip(_lage,
              _z(_eingang, halt: Halt.moeglich, zuteilung: _zuteilung(_zeileK(_abgang)))),
          'Vermutlich ein Übertrag von „Giro Alltag“');
      expect(
          statuszeilentooltip(_lage,
              _z(_abgang, halt: Halt.moeglich, zuteilung: _zuteilung(_zeileK(_eingang)))),
          'Vermutlich ein Übertrag auf „Tagesgeld Beispielbank“');
      expect(
          statuszeilentooltip(
              _lage,
              _z(_eingang,
                  halt: Halt.mehrdeutig,
                  zuteilung: _zuteilung(null, kandidaten: [_zeileK(_abgang), _buchungK(20)]))),
          'Mehrere Umsätze auf deinen Konten passen');
      expect(statuszeilentooltip(_lage, _z(_abgang, halt: Halt.gleichesStichwort)),
          'Ein Umsatz mit demselben Stichwort ist vermutlich ein Übertrag.');
      expect(
          statuszeilentooltip(_lage,
              _z(_abgang,
                  halt: Halt.gleicherUmsatz, gleicherUmsatz: [_buchungK(22), _buchungK(21)])),
          'Gleicher Umsatz auf „Haushaltskonto“ – hast du ihn dort schon eingetragen?');
      expect(statuszeilentooltip(_lage, _z(_abgang, halt: Halt.wieFrueher, wieFrueher: _haushalt)),
          'Diesen Umsatz hast du früher als Umbuchung auf „Haushaltskonto“ gebucht.');
      expect(statuszeilentooltip(_lage, _z(_eingang, halt: Halt.wieFrueher, wieFrueher: _giro)),
          'Diesen Umsatz hast du früher als Umbuchung von „Giro Alltag“ gebucht.');
      expect(() => statuszeilentooltip(_lage, _z(_abgang)), throwsArgumentError);
    });

    test('Band zu zurückgehaltenen Umsätzen in Einzahl und Mehrzahl', () {
      expect(
          uebertraegeBand(1),
          '1 eingelesener Umsatz ist vermutlich ein Übertrag zwischen deinen Konten. Bis du ihn '
          'prüfst, fehlt er im Haushaltsbuch, Kontostände stimmen nicht, und sein Gegenstück auf '
          'dem anderen Konto zählt vielleicht als Ausgabe.');
      expect(
          uebertraegeBand(2),
          '2 eingelesene Umsätze sind vermutlich Überträge zwischen deinen Konten. Bis du sie '
          'prüfst, fehlen sie im Haushaltsbuch, Kontostände stimmen nicht, und ihr Gegenstück auf '
          'dem anderen Konto zählt vielleicht als Ausgabe.');
      expect(uebertraegeBand(1200), startsWith('1.200 eingelesene Umsätze sind'));
    });

    test('Band zum gleichen Umsatz in Einzahl und Mehrzahl', () {
      expect(gleicherUmsatzBand(1),
          '1 neue Buchung gleicht einem Eintrag auf einem anderen Konto. Öffne sie vor dem '
          'Übernehmen.');
      expect(gleicherUmsatzBand(3),
          '3 neue Buchungen gleichen einem Eintrag auf einem anderen Konto. Öffne sie vor dem '
          'Übernehmen.');
      expect(uebertraegePruefenTitel, 'Überträge prüfen');
    });
  });

  group('Zeilendialog', () {
    const zusatz =
        'Ist es Geld von einem deiner Konten, wähle „Umbuchung“ und darunter das Konto.';

    test('Band bei fehlender Kategorie je Anlass wörtlich, mit und ohne Zusatzsatz', () {
      expect(
          grundband(_lage,
              _z(_abgang,
                  stufe: 3, grund: Uebertragsgrund.abgangAufSparkonto, gegenkonto: _tagesgeld)),
          'Auf „Tagesgeld Beispielbank“ ist das Geld angekommen. War es eine Sparrate (zählt als '
          'Ausgabe) oder nur umgeschichtet?');
      expect(
          grundband(_lage,
              _z(_eingang,
                  stufe: 5, grund: Uebertragsgrund.zugangOhneBeleg, stichwort: _tagesgeldwort)),
          'Kam das Geld von einem deiner Konten oder ist es eine Einnahme wie Zinsen? $zusatz');
      expect(
          grundband(
              _lage,
              _z(_haushaltseingang,
                  stufe: 6,
                  grund: Uebertragsgrund.zugangNenntAnderesKonto,
                  stichwort: _tagesgeldwort)),
          'Rücklastschrift (Erstattung) oder Geld von „Tagesgeld Beispielbank“ (Umbuchung)? '
          '$zusatz');
      expect(
          grundband(
              _lage,
              _z(_haushaltseingang,
                  stufe: 6,
                  grund: Uebertragsgrund.vertragZahltAufAnderesKonto,
                  stichwort: _bausparwort)),
          'Der Vertrag „Bausparvertrag“ zahlt auf „Tagesgeld Beispielbank“. Ist dieser Eingang '
          'Geld von „Tagesgeld Beispielbank“ (Umbuchung) oder eine Einnahme? $zusatz');
      expect(
          grundband(
              _lage,
              _z(_abgang,
                  stufe: 5,
                  grund: Uebertragsgrund.abgangMitZugangsstichwort,
                  stichwort: _bonuswort)),
          'Das Stichwort „Bonus *plus“ ist für Geld, das auf „Giro Alltag“ eingeht – hier geht '
          'Geld ab. Bitte wähle eine Kategorie.');
      expect(
          grundband(
              _lage,
              _z(_abgang,
                  stufe: 6,
                  grund: Uebertragsgrund.ausgabeAufNichtSparkonto,
                  stichwort: _bonuswort)),
          'Das Stichwort „Bonus *plus“ nennt dein Konto „Haushaltskonto“. Geld auf eigene Konten '
          'ist eine Umbuchung; nur eine Sparrate auf ein Sparkonto bleibt Ausgabe. Bitte wähle '
          'eine Kategorie.');
      expect(
          grundband(
              _lage,
              _z(_haushaltseingang,
                  grund: Uebertragsgrund.zugangAufSammelkonto, stichwort: _bonuswort)),
          'Geld, das auf „Haushaltskonto“ eingeht, kommt oft von einem deiner Konten – dann ist '
          'es eine Umbuchung. Bitte wähle eine Kategorie. $zusatz');
      expect(
          grundband(
              _lage,
              _z(_haushaltseingang,
                  grund: Uebertragsgrund.stichwortEinerSparrate, stichwort: _bonuswort)),
          'Rücklastschrift (Erstattung) oder Geld von einem deiner Sparkonten (Umbuchung)? '
          '$zusatz');
    });

    test('Band ohne Anlass: nur der Zusatzsatz am Eingang auf dem Sparkonto, sonst keines', () {
      expect(grundband(_lage, _z(_eingang, stufe: 8, basistyp: 'Einnahme')), zusatz);
      expect(grundband(_lage, _z(_abgang, stufe: 8)), isNull);
      expect(grundband(_lage, _z(_eingang, stufe: 7, stichwort: _tagesgeldwort)), isNull);
    });

    test('Band bei gleichem Stichwort und bei früherer Umbuchung in beide Richtungen', () {
      expect(haltband(_lage, _z(_abgang, halt: Halt.gleichesStichwort)),
          'Ein Umsatz mit demselben Stichwort ist vermutlich ein Übertrag. Prüfe, ob dieser '
          'auch einer ist.');
      expect(haltband(_lage, _z(_abgang, halt: Halt.wieFrueher, wieFrueher: _haushalt)),
          'Umsätze mit diesem Stichwort hast du früher als Umbuchung auf „Haushaltskonto“ '
          'gebucht. Ist es diesmal auch Geld auf eines deiner Konten?');
      expect(haltband(_lage, _z(_eingang, halt: Halt.wieFrueher, wieFrueher: _giro)),
          'Umsätze mit diesem Stichwort hast du früher als Umbuchung von „Giro Alltag“ gebucht. '
          'Ist es diesmal auch Geld von einem deiner Konten?');
      expect(
          () => haltband(_lage,
              _z(_abgang, halt: Halt.moeglich, zuteilung: _zuteilung(_zeileK(_eingang)))),
          throwsArgumentError);
    });

    test('Statussatz ist der Satz des Tooltips', () {
      final z = _z(_eingang, halt: Halt.moeglich, zuteilung: _zuteilung(_zeileK(_abgang)));
      expect(statussatz(_lage, z), statuszeilentooltip(_lage, z));
      expect(statussatz(_lage, z), 'Vermutlich ein Übertrag von „Giro Alltag“');
    });

    test('Umsatz in Passt zu: Konto, Tag, Betrag ohne Vorzeichen und Text', () {
      expect(bewegungstext(_lage, _zeileK(_abgang)),
          'Giro Alltag · 16.11. · 300,00$_eur · „Dauerauftrag Sparen“');
      expect(bewegungstext(_lage, _buchungK(22)),
          'Haushaltskonto · 03.11. · 25,50$_eur · „Wochenmarkt Musterstadt“');
      expect(bewegungstext(_lage, _zahlungK(30)),
          'Giro Alltag · 05.11. · 100,00$_eur · „Bausparrate November“');
    });

    test('Sätze ohne Vorwahl wörtlich', () {
      final erwartet = {
        Hinweissatz.nichtEindeutig: 'Bitte wählen – ein anderer Umsatz passt genauso.',
        Hinweissatz.unsicher: 'Bitte wählen – hier ist sich die App nicht sicher.',
        Hinweissatz.nurBetragPasst:
            'Bitte wählen – nur der Betrag passt, kein Stichwort nennt das andere Konto.',
        Hinweissatz.einzelnerGleicherBetrag:
            'Bitte wählen – ein einzelner gleicher Betrag kann Zufall sein.',
        Hinweissatz.betragEinmalInGruppe:
            'Bitte wählen – dieser Betrag kommt in der Gruppe nur einmal vor.',
        Hinweissatz.andererAuszugFehlt:
            'Bitte wählen – der Auszug des anderen Kontos fehlt noch.',
      };
      for (final s in Hinweissatz.values) {
        expect(hinweissatztext(s), erwartet[s]);
      }
      expect(vorwahlPruefenText,
          'Nur der Betrag passt, kein Stichwort nennt das andere Konto – prüfe die Vorwahl.');
    });

    test('Verweis auf den Sammeldialog und Hinweis zur Kreditkarte', () {
      expect(sammelverweis(3),
          '3 gleiche Überträge stehen in „Überträge prüfen“ – dort entscheidest du sie auf '
          'einmal.');
      expect(
          kreditkartentext('Visa Musterkarte'),
          'Diese Abbuchung bezahlt Umsätze, die schon im Anfangsstand von „Visa Musterkarte“ '
          'stecken; als Umbuchung zählen sie in keinem Jahr als Ausgabe. Soll sie Ausgabe '
          'bleiben, wähle „Kein Übertrag – normal buchen“ und buche den Eingang auf der Karte als '
          'Umbuchung.');
    });

    test('Umschichten an einer gebuchten Ausgabe: Klammer mit Kategorie, Monat mit Jahr und '
        'Minuszeichen', () {
      final satz = wirkungssatz(
          _lage,
          _wirkung(Uebertragsziel.umschichten,
              text: 'Sparrate November',
              kategorie: 'Sparen & Vorsorge',
              monat: 'November 2026',
              cent: 5000));
      expect(satz,
          'Danach zählt „Sparrate November“ nicht mehr als Ausgabe (Sparen & Vorsorge im '
          'November 2026 ${_minus}50,00$_eur). Kontostände bleiben.');
      expect(satz, contains('−'));
    });

    test('Umschichten ohne Klammer an einer gebuchten Umbuchung und an einer offenen '
        'Abbuchung', () {
      const ohneKlammer =
          'Danach zählt „Dauerauftrag Sparen“ nicht mehr als Ausgabe. Kontostände bleiben.';
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.umschichten,
                  kategorie: 'Umbuchung', monat: 'November 2026')),
          ohneKlammer);
      expect(
          wirkungssatz(_lage, _wirkung(Uebertragsziel.umschichten, monat: 'November 2026')),
          ohneKlammer);
    });

    test('Umschichten mit gebuchter Einnahme oder Erstattung auf der Zugangsseite', () {
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.umschichten,
                  monat: 'Oktober 2026',
                  zugangGebucht:
                      (typ: 'Einnahme', kategorie: 'Sonstiges', text: 'Zinsgutschrift'))),
          'Danach zählt „Dauerauftrag Sparen“ nicht mehr als Ausgabe. Kontostände bleiben. '
          '„Zinsgutschrift“ auf „Tagesgeld Beispielbank“ zählt nicht mehr als Einnahme '
          '(Sonstiges im Oktober 2026 ${_minus}300,00$_eur).');
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.umschichten,
                  kategorie: 'Lebensmittel',
                  monat: 'Oktober 2026',
                  zugangGebucht:
                      (typ: 'Erstattung', kategorie: 'Lebensmittel', text: 'Rückgabe Einkauf'))),
          'Danach zählt „Dauerauftrag Sparen“ nicht mehr als Ausgabe (Lebensmittel im Oktober '
          '2026 ${_minus}300,00$_eur). Kontostände bleiben. „Rückgabe Einkauf“ auf „Tagesgeld '
          'Beispielbank“ mindert die Ausgaben nicht mehr (Lebensmittel im Oktober 2026 '
          '+300,00$_eur).');
    });

    test('Zahlung wird Umbuchung: Satz wörtlich und gleich dem Satz der Wirkungszeile', () {
      final satz = zahlungWirdUmbuchungSatz(vertrag: 'Bausparvertrag', konto: 'Tagesgeld');
      expect(satz,
          'Die Zahlung an „Bausparvertrag“ wird zur Umbuchung auf „Tagesgeld“ – sie zählt nicht '
          'mehr als Ausgabe.');
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.umschichten,
                  vertrag: 'Bausparvertrag',
                  monat: 'November 2026',
                  zahlungWirdUmbuchung: true)),
          zahlungWirdUmbuchungSatz(vertrag: 'Bausparvertrag', konto: 'Tagesgeld Beispielbank'));
    });

    test('Sparrate mit Kategorie, mit Vertrag und ohne andere Seite', () {
      expect(
          wirkungssatz(_lage, _wirkung(Uebertragsziel.sparrate, kategorie: 'Sparen & Vorsorge')),
          'Danach bleibt „Dauerauftrag Sparen“ Ausgabe Sparen & Vorsorge 300,00$_eur; auf '
          '„Tagesgeld Beispielbank“ steht der Eingang als Umbuchung.');
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.sparrate,
                  kategorie: 'Sparen & Vorsorge', vertrag: 'Bausparvertrag')),
          'Danach bleibt „Dauerauftrag Sparen“ Zahlung an „Bausparvertrag“ über 300,00$_eur; auf '
          '„Tagesgeld Beispielbank“ steht der Eingang als Umbuchung.');
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.sparrate,
                  kategorie: 'Sparen & Vorsorge', ohneAndereSeite: true)),
          'Danach bleibt „Dauerauftrag Sparen“ Ausgabe Sparen & Vorsorge 300,00$_eur. Kommt der '
          'Auszug von „Tagesgeld Beispielbank“, verbindet die App beides.');
    });

    test('Kein Übertrag mit und ohne andere Seite, Geld von, Geld auf', () {
      expect(
          wirkungssatz(
              _lage,
              _wirkung(Uebertragsziel.keinUebertrag,
                  kontoAndereSeite: _tagesgeld, textAndereSeite: 'Gutschrift Sparen')),
          'Danach ordnet die App diese Zeile wie eine normale Einnahme oder Ausgabe ein; '
          '„Gutschrift Sparen“ auf „Tagesgeld Beispielbank“ bleibt, wie es ist.');
      expect(
          wirkungssatz(_lage,
              _wirkung(Uebertragsziel.keinUebertrag, ohneAndereSeite: true, gegenkonto: null)),
          'Danach ordnet die App diese Zeile wie eine normale Einnahme oder Ausgabe ein.');
      expect(
          wirkungssatz(_lage,
              _wirkung(Uebertragsziel.geldVon, ohneAndereSeite: true, gegenkonto: null)),
          'Danach zählt der Eingang nicht als Einnahme. Kommt der Auszug des anderen Kontos, '
          'verbindet die App beides.');
      expect(wirkungssatz(_lage, _wirkung(Uebertragsziel.geldAuf, ohneAndereSeite: true)),
          'Danach zählt die Abbuchung nicht als Ausgabe.');
    });

    test('Kein Übertrag, das Stichwort bucht die Zeile trotzdem als Umbuchung: jede Fassung '
        'wörtlich, das Stichwort ohne Masken', () {
      final wort = _stichwort(7, 'Übertrag Rücklage ~*fix', gegenkonto: _tagesgeld);
      String satz({required bool zugang, int? konto, bool andere = false}) => wirkungssatz(
          _lage,
          _wirkung(Uebertragsziel.keinUebertrag,
              ohneAndereSeite: !andere,
              gegenkonto: null,
              kontoAndereSeite: andere ? _giro : null,
              textAndereSeite: andere ? 'Gutschrift Rücklage' : null,
              stichwortumbuchung: (stichwort: wort, zugang: zugang, gegenkonto: konto)));
      const anfang = 'Danach bucht die App diese Zeile wegen des Stichworts '
          '„Übertrag Rücklage *fix“ als Umbuchung';
      const andere = '; „Gutschrift Rücklage“ auf „Giro Alltag“ bleibt, wie es ist';
      const ausgabe = '. Soll sie Ausgabe sein, wähle in der Zeile selbst eine Kategorie.';
      const einnahme = '. Soll sie Einnahme sein, wähle in der Zeile selbst eine Kategorie.';
      expect(satz(zugang: false),
          '$anfang ohne Gegenkonto – sie zählt nicht als Ausgabe$ausgabe');
      expect(satz(zugang: false, andere: true),
          '$anfang ohne Gegenkonto – sie zählt nicht als Ausgabe$andere$ausgabe');
      expect(satz(zugang: true),
          '$anfang ohne Gegenkonto – sie zählt nicht als Einnahme$einnahme');
      expect(satz(zugang: true, andere: true),
          '$anfang ohne Gegenkonto – sie zählt nicht als Einnahme$andere$einnahme');
      expect(satz(zugang: false, konto: _haushalt),
          '$anfang auf „Haushaltskonto“ – sie zählt nicht als Ausgabe$ausgabe');
      expect(satz(zugang: false, konto: _haushalt, andere: true),
          '$anfang auf „Haushaltskonto“ – sie zählt nicht als Ausgabe$andere$ausgabe');
      expect(satz(zugang: true, konto: _haushalt),
          '$anfang von „Haushaltskonto“ – sie zählt nicht als Einnahme$einnahme');
      expect(satz(zugang: true, konto: _haushalt, andere: true),
          '$anfang von „Haushaltskonto“ – sie zählt nicht als Einnahme$andere$einnahme');
      // Ganz ausgeschrieben, wie der Nutzer ihn liest:
      expect(
          satz(zugang: false, andere: true),
          'Danach bucht die App diese Zeile wegen des Stichworts „Übertrag Rücklage *fix“ als '
          'Umbuchung ohne Gegenkonto – sie zählt nicht als Ausgabe; „Gutschrift Rücklage“ auf '
          '„Giro Alltag“ bleibt, wie es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst '
          'eine Kategorie.');
    });

    final ruecklage = _stichwort(1, 'Übertrag Rücklage', gegenkonto: _tagesgeld);

    test('Kein Übertrag an einer Abbuchung mit „Umbuchung“ aufs eigene Konto: der Satz sagt, '
        'was die Einordnung danach bucht', () {
      final lage = _eigeneLage([
        ruecklage
      ], [
        _zeile(1, _tagesgeld, DateTime.utc(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
        _zeile(2, _giro, DateTime.utc(2026, 3, 11), 100, 'Gutschrift Rücklage'),
      ]);
      expect(
          _keinUebertragSatz(lage, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Übertrag Rücklage“ als '
          'Umbuchung ohne Gegenkonto – sie zählt nicht als Ausgabe; „Gutschrift Rücklage“ auf '
          '„Giro Alltag“ bleibt, wie es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst '
          'eine Kategorie.');
      expect(_nachKeinem(lage, 1), (5, 'Umbuchung (Abgang)', null));
    });

    test('Kein Übertrag an einem Eingang mit „Umbuchung“ aufs eigene Konto: der Satz sagt, was '
        'die Einordnung danach bucht', () {
      final lage = _eigeneLage([
        ruecklage
      ], [
        _zeile(1, _tagesgeld, DateTime.utc(2026, 3, 10), 100, 'Übertrag Rücklage März'),
        _zeile(2, _giro, DateTime.utc(2026, 3, 9), -100, 'Ueberweisung an Tagesgeld'),
      ]);
      expect(
          _keinUebertragSatz(lage, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Übertrag Rücklage“ als '
          'Umbuchung ohne Gegenkonto – sie zählt nicht als Einnahme; „Ueberweisung an Tagesgeld“ '
          'auf „Giro Alltag“ bleibt, wie es ist. Soll sie Einnahme sein, wähle in der Zeile '
          'selbst eine Kategorie.');
      expect(_nachKeinem(lage, 1), (5, 'Umbuchung (Zugang)', null));
    });

    test('Kein Übertrag, das Stichwort nennt ein anderes eigenes Konto: Umbuchung auf und von '
        'diesem Konto, wie die Einordnung danach', () {
      final haushaltsgeld = _stichwort(1, 'Haushaltsgeld', gegenkonto: _haushalt);
      final ab = _eigeneLage([
        haushaltsgeld
      ], [
        _zeile(1, _giro, DateTime.utc(2026, 5, 3), -200, 'Haushaltsgeld Mai'),
        _zeile(2, _tagesgeld, DateTime.utc(2026, 5, 4), 200, 'Gutschrift'),
      ]);
      expect(
          _keinUebertragSatz(ab, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Haushaltsgeld“ als Umbuchung '
          'auf „Haushaltskonto“ – sie zählt nicht als Ausgabe; „Gutschrift“ auf „Tagesgeld '
          'Beispielbank“ bleibt, wie es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst '
          'eine Kategorie.');
      expect(_nachKeinem(ab, 1), (6, 'Umbuchung (Abgang)', _haushalt));

      final zu = _eigeneLage([
        haushaltsgeld
      ], [
        _zeile(1, _tagesgeld, DateTime.utc(2026, 5, 5), 80, 'Rückgabe Haushaltsgeld'),
        _zeile(2, _giro, DateTime.utc(2026, 5, 4), -80, 'Ueberweisung'),
      ]);
      expect(
          _keinUebertragSatz(zu, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Haushaltsgeld“ als Umbuchung '
          'von „Haushaltskonto“ – sie zählt nicht als Einnahme; „Ueberweisung“ auf „Giro '
          'Alltag“ bleibt, wie es ist. Soll sie Einnahme sein, wähle in der Zeile selbst eine '
          'Kategorie.');
      expect(_nachKeinem(zu, 1), (6, 'Umbuchung (Zugang)', _haushalt));
    });

    test('Kein Übertrag, das Stichwort steht unter „Umbuchung“ ohne Konto: der Satz sagt, was '
        'die Regel für Importzeilen danach bucht – Abbuchung und Eingang', () {
      final ab = _eigeneLage([
        _stichwort(1, 'Umbuchung intern')
      ], [
        _zeile(1, _giro, DateTime.utc(2026, 5, 3), -70, 'Umbuchung intern'),
        _zeile(2, _tagesgeld, DateTime.utc(2026, 5, 4), 70, 'Gutschrift'),
      ]);
      expect(
          _keinUebertragSatz(ab, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Umbuchung intern“ als '
          'Umbuchung ohne Gegenkonto – sie zählt nicht als Ausgabe; „Gutschrift“ auf „Tagesgeld '
          'Beispielbank“ bleibt, wie es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst '
          'eine Kategorie.');
      expect(_nachKeinem(ab, 1), (7, 'Umbuchung (Abgang)', null));

      final zu = _eigeneLage([
        _stichwort(1, 'Umbuchung intern')
      ], [
        _zeile(1, _giro, DateTime.utc(2026, 5, 4), 70, 'Umbuchung intern'),
        _zeile(2, _tagesgeld, DateTime.utc(2026, 5, 3), -70, 'Ueberweisung'),
      ]);
      expect(
          _keinUebertragSatz(zu, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Umbuchung intern“ als '
          'Umbuchung ohne Gegenkonto – sie zählt nicht als Einnahme; „Ueberweisung“ auf '
          '„Tagesgeld Beispielbank“ bleibt, wie es ist. Soll sie Einnahme sein, wähle in der '
          'Zeile selbst eine Kategorie.');
      expect(_nachKeinem(zu, 1), (7, 'Umbuchung (Zugang)', null));
    });

    test('Kein Übertrag ohne Umbuchung des Stichworts: der bisherige Satz ohne Stichwort, mit '
        'einer Ausgaben-Kategorie aufs eigene Konto, von Hand', () {
      const bisher = '$_alterSatz; „Gutschrift“ auf „Tagesgeld Beispielbank“ bleibt, wie es ist.';
      Uebertragslage paar(List<Stichwortkern> stichworte, String text, {int konto = _giro}) =>
          _eigeneLage(stichworte, [
            _zeile(1, konto, DateTime.utc(2026, 5, 3), -70, text),
            _zeile(2, konto == _giro ? _tagesgeld : _giro, DateTime.utc(2026, 5, 4), 70,
                'Gutschrift'),
          ]);
      expect(_keinUebertragSatz(paar(const [], 'Ueberweisung'), 1), bisher);
      expect(
          _keinUebertragSatz(
              paar([_stichwort(1, 'Sparplan', kategorie: 'Sparen & Vorsorge', gegenkonto: _giro)],
                  'Sparplan Rückbuchung'),
              1),
          bisher);

      // Von Hand gewählt: Die Zeile wird nicht zurückgehalten, die Einordnung
      // nennt keine Umbuchung des Stichworts, der Satz bleibt der bisherige.
      final vonHand = _eigeneLage([
        ruecklage
      ], [
        _zeile(1, _tagesgeld, DateTime.utc(2026, 3, 10), -100, 'Übertrag Rücklage zurück',
            kategorieManuell: 'Umbuchung'),
        _zeile(2, _giro, DateTime.utc(2026, 3, 11), 100, 'Gutschrift Rücklage'),
      ]);
      final z = _einordnen(vonHand)[1]!;
      expect((z.stufe, z.halt), (1, Halt.keiner));
      expect(
          wirkungssatz(
              vonHand,
              _wirkung(Uebertragsziel.keinUebertrag,
                  gegenkonto: null,
                  kontoAndereSeite: _giro,
                  textAndereSeite: 'Gutschrift Rücklage',
                  stichwortumbuchung: stichwortumbuchungNachKeinemGegenkonto(vonHand, z))),
          '$_alterSatz; „Gutschrift Rücklage“ auf „Giro Alltag“ bleibt, wie es ist.');
    });

    test('Kein Übertrag an einer Zeile, auf die zwei Stichwörter passen: es zählt das erste', () {
      // Zuerst „Übertrag“ unter „Umbuchung“ mit dem eigenen Konto, danach
      // „Rücklage“ unter „Umbuchung“ mit einem anderen Konto.
      final zuerstEigenes = _eigeneLage([
        _stichwort(1, 'Übertrag', gegenkonto: _tagesgeld),
        _stichwort(2, 'Rücklage', gegenkonto: _haushalt),
      ], [
        _zeile(1, _tagesgeld, DateTime.utc(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
        _zeile(2, _giro, DateTime.utc(2026, 3, 11), 100, 'Gutschrift'),
      ]);
      expect(
          _keinUebertragSatz(zuerstEigenes, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Übertrag“ als Umbuchung ohne '
          'Gegenkonto – sie zählt nicht als Ausgabe; „Gutschrift“ auf „Giro Alltag“ bleibt, wie '
          'es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst eine Kategorie.');
      expect(_nachKeinem(zuerstEigenes, 1), (5, 'Umbuchung (Abgang)', null));

      // Dieselben Stichwörter in umgekehrter Reihenfolge: jetzt nennt das erste
      // ein anderes Konto.
      final zuerstAnderes = _eigeneLage([
        _stichwort(1, 'Rücklage', gegenkonto: _haushalt),
        _stichwort(2, 'Übertrag', gegenkonto: _tagesgeld),
      ], zuerstEigenes.zeilen);
      expect(
          _keinUebertragSatz(zuerstAnderes, 1),
          'Danach bucht die App diese Zeile wegen des Stichworts „Rücklage“ als Umbuchung auf '
          '„Haushaltskonto“ – sie zählt nicht als Ausgabe; „Gutschrift“ auf „Giro Alltag“ '
          'bleibt, wie es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst eine Kategorie.');
      expect(_nachKeinem(zuerstAnderes, 1), (6, 'Umbuchung (Abgang)', _haushalt));

      // Zuerst ein Stichwort der Ausgaben mit dem eigenen Konto: Das spätere
      // unter „Umbuchung“ zählt nicht, der Satz bleibt der bisherige.
      final zuerstAusgabe = _eigeneLage([
        _stichwort(1, 'Sparplan', kategorie: 'Sparen & Vorsorge', gegenkonto: _tagesgeld),
        _stichwort(2, 'Übertrag', gegenkonto: _tagesgeld),
      ], [
        _zeile(1, _tagesgeld, DateTime.utc(2026, 3, 10), -100, 'Sparplan Übertrag'),
        _zeile(2, _giro, DateTime.utc(2026, 3, 11), 100, 'Gutschrift'),
      ]);
      expect(_keinUebertragSatz(zuerstAusgabe, 1),
          '$_alterSatz; „Gutschrift“ auf „Giro Alltag“ bleibt, wie es ist.');
      expect(_nachKeinem(zuerstAusgabe, 1), (5, null, null));
    });

    test('gleicher Umsatz: Frage, Antwort zum Umhängen mit Datumssatz und Nein', () {
      final z = _z(_abgang, halt: Halt.gleicherUmsatz, gleicherUmsatz: [_buchungK(22)]);
      expect(gleicherUmsatzFrage(_lage, z),
          'Hast du diesen Umsatz schon von Hand auf „Haushaltskonto“ eingetragen?');
      expect(umhaengenText(_lage, _buchungK(22), _giro),
          'Ja, das ist mein Eintrag „Wochenmarkt Musterstadt“ vom 03.11. – auf „Giro Alltag“ '
          'umhängen');
      expect(umhaengenText(_lage, _zahlungK(30), _haushalt),
          'Ja, das ist mein Eintrag „Bausparrate November“ vom 05.11. – auf „Haushaltskonto“ '
          'umhängen');
      expect(umhaengenDatum(_lage, _buchungK(22), DateTime.utc(2026, 11, 16)),
          'Das Datum wird 16.11.2026 wie im Auszug (vorher 03.11.2026).');
      expect(anderesUmsatzText, 'Nein, das ist ein anderer Umsatz – übernehmen');
    });

    test('Fenster-Zwilling als Umbuchung und als Sparrate', () {
      expect(
          fensterZwillingBand(_lage, _z(_abgang, zwilling: _buchungK(20))),
          'Gilt als bereits erfasst: Auf „Giro Alltag“ steht schon „Übertrag Tagesgeld“ vom '
          '14.11. über 300,00$_eur (Umbuchung mit „Tagesgeld Beispielbank“). Ist das ein anderer '
          'Umsatz, wähle „Trotzdem übernehmen“.');
      expect(
          fensterZwillingBand(_lage, _z(_abgang, zwilling: _buchungK(21))),
          'Gilt als bereits erfasst: Auf „Giro Alltag“ steht schon „Sparrate November“ vom '
          '12.11. über 50,00$_eur (Sparrate auf „Tagesgeld Beispielbank“). Ist das ein anderer '
          'Umsatz, wähle „Trotzdem übernehmen“.');
    });

    test('Hinweise unter leeren Pflichtfeldern und unter dem Feld Gegenkonto', () {
      expect(kategorieWaehlenText, 'Bitte wähle eine Kategorie.');
      expect(kontoWaehlenText, 'Bitte wähle das Konto.');
      expect(gegenkontoHandwahlText,
          'Wähle das Konto, von dem das Geld kam – dann ordnet die App diesen Eingang künftig '
          'selbst ein.');
    });
  });

  group('Sammeldialog', () {
    test('Kopf, Fußhinweis, Sicherung und Knopf wörtlich', () {
      expect(
          sammeldialogKopf,
          'Geld zwischen deinen eigenen Konten steht in zwei Auszügen. Wähle je Übertrag, was es '
          'war – „Umschichten“ zählt nicht als Ausgabe, „Sparrate“ auf ein Sparkonto bleibt '
          'Ausgabe.');
      expect(ohneWahlText, 'Einträge ohne Wahl bleiben offen.');
      expect(sicherungFehltText,
          'Die Sicherung ließ sich nicht anlegen – es wurde nichts umgestellt.');
      expect(schliessenText, 'Schließen');
    });

    test('Gruppenköpfe: mit Stichwort, ohne Stichwort, mit Eingang, anderer Auszug, '
        'mehrdeutig', () {
      expect(gruppenkopf(_lage, _paargruppe(stichwortAb: 1)),
          'Von „Giro Alltag“ auf „Tagesgeld Beispielbank“ · Stichwort „Tagesgeld“');
      expect(gruppenkopf(_lage, _paargruppe()),
          'Von „Giro Alltag“ auf „Tagesgeld Beispielbank“ · ohne Stichwort');
      expect(
          gruppenkopf(_lage, _paargruppe(stichwortAb: 1, stichwortZu: 2)),
          'Von „Giro Alltag“ auf „Tagesgeld Beispielbank“ · Stichwort „Tagesgeld“ · Eingang '
          '„Bonus *plus“');
      expect(
          gruppenkopf(_lage, (
            schluessel: _schluessel(Eintragsart.andererAuszug, konto: _giro, stichwort: 1),
            eintraege: const [],
            kopf: null,
          )),
          'Anderer Auszug fehlt noch · „Giro Alltag“ · Stichwort „Tagesgeld“');
      expect(
          gruppenkopf(_lage, (
            schluessel: _schluessel(Eintragsart.mehrdeutig, zeileId: _eingang),
            eintraege: const [],
            kopf: null,
          )),
          'Mehrere Umsätze passen – wähle den richtigen');
    });

    test('übersprungene Einträge in Einzahl und Mehrzahl', () {
      expect(
          uebersprungenText(1),
          '1 Eintrag wurde nicht übernommen, weil ein früherer Schritt ihn verändert hat – '
          'prüfe ihn und übernimm ihn dann.');
      expect(
          uebersprungenText(2),
          '2 Einträge wurden nicht übernommen, weil frühere Schritte sie verändert haben – '
          'prüfe sie und übernimm sie dann.');
      // Große Zahlen tragen den Tausenderpunkt wie überall in der App.
      expect(
          uebersprungenText(1204),
          '1.204 Einträge wurden nicht übernommen, weil frühere Schritte sie verändert haben – '
          'prüfe sie und übernimm sie dann.');
    });
  });

  group('Stichwortdialog und Liste', () {
    test('Hinweise, Hilfetext und die beiden Kästchen wörtlich', () {
      expect(
          stichwortGegenkontoHilfe,
          'Das eigene Konto, auf das das Geld geht. Mit „Umbuchung“ zählt der Umsatz nicht als '
          'Ausgabe; mit einer Ausgaben-Kategorie bleibt er Ausgabe (Sparrate auf ein '
          'Sparkonto). Auf diesem Konto selbst bucht die App mit „Umbuchung“ Eingänge und '
          'Abbuchungen mit dem Stichwort als Umbuchung, auch ohne Gegenbuchung.');
      expect(stichwortHinweisErsterSatz,
          'Steht das Stichwort im Text einer Buchung, bekommt sie diese Kategorie.');
      expect(
          stichwortHinweisMehrereKonten,
          'Das erste passende Stichwort zählt. Bei einem Eingang wird aus einer Kategorie, die '
          'nur in der Liste der Ausgaben steht, eine Erstattung – auf einem Sparkonto oder '
          'Gemeinschaftskonto fragt die App vorher nach.');
      expect(nurTextTitel, 'Trifft nur den ganzen Text');
      expect(
          nurTextSatz,
          'Mit Haken trifft es nur Umsätze, deren ganzer Banktext so lautet – Datum, Monat und '
          'kurze Nummern dürfen abweichen. Ohne Haken trifft das Stichwort jeden Umsatz, in '
          'dessen Text es steht.');
      expect(keinUebertragTitel, 'Nie als Übertrag behandeln');
      expect(keinUebertragSatz,
          'Ohne Haken fragt die App bei Geld auf einem Sparkonto oder Gemeinschaftskonto wieder '
          'nach.');
    });

    test('Zusätze der zweiten Zeile: einzeln, beide mit Punkt, ohne Merkmal keiner', () {
      expect(stichwortzusatz(_stichwortZeile(nurText: true)), '(ganzer Text)');
      expect(stichwortzusatz(_stichwortZeile(keinUebertrag: true)), '(nie Übertrag)');
      expect(stichwortzusatz(_stichwortZeile(nurText: true, keinUebertrag: true)),
          '(ganzer Text) · (nie Übertrag)');
      expect(stichwortzusatz(_stichwortZeile()), isNull);
      expect(stichwortzusatz(_stichwortZeile(nurText: false, keinUebertrag: false)), isNull);
    });

    test('Gegenkonto unter der Kategorie: Gegenkonto, geschlossenes, unbekanntes, Zielkonto '
        'des Vertrags; sonst keine Zeile', () {
      expect(stichwortGegenkontoZeile(_stichwortZeile(gegenkonto: _tagesgeld), _lage),
          'Gegenkonto „Tagesgeld Beispielbank“');
      expect(stichwortGegenkontoZeile(_stichwortZeile(gegenkonto: _sparbuch), _lage),
          'Gegenkonto „Sparbuch alt (geschlossen am 30.06.2026)“');
      expect(stichwortGegenkontoZeile(_stichwortZeile(gegenkonto: 99), _lage),
          'Gegenkonto „unbekanntes Konto“');
      expect(
          stichwortGegenkontoZeile(
              _stichwortZeile(
                  ziel: 'Zahlungen', zahlungsart: 'Vertragszahlung', zuordnung: 'Bausparvertrag'),
              _lage),
          'Gegenkonto „Tagesgeld Beispielbank“');
      expect(
          stichwortGegenkontoZeile(
              _stichwortZeile(
                  ziel: 'Zahlungen', zahlungsart: 'Vertragszahlung', zuordnung: 'Handyvertrag'),
              _lage),
          isNull);
      expect(
          stichwortGegenkontoZeile(
              _stichwortZeile(
                  ziel: 'Zahlungen',
                  zahlungsart: 'Kreditrate',
                  zuordnung: 'Bausparvertrag',
                  gegenkonto: _tagesgeld),
              _lage),
          isNull);
      expect(stichwortGegenkontoZeile(_stichwortZeile(), _lage), isNull);
    });
  });

  test('kein Satz nennt die Gegenseite', () {
    final saetze = [
      for (final g in Uebertragsgrund.values) kurzgrund(_z(_eingang, grund: g)),
      for (final s in Statuszeile.values) statuszeilentext(s),
      uebertraegeBand(1),
      uebertraegeBand(2),
      gleicherUmsatzBand(1),
      gleicherUmsatzBand(2),
      for (final s in Hinweissatz.values) hinweissatztext(s),
      sammelverweis(2),
      kreditkartentext('Visa Musterkarte'),
      for (final ziel in Uebertragsziel.values)
        wirkungssatz(
            _lage,
            _wirkung(ziel,
                kategorie: 'Lebensmittel',
                monat: 'Oktober 2026',
                kontoAndereSeite: _tagesgeld,
                textAndereSeite: 'Gutschrift Sparen')),
      vorwahlPruefenText,
      anderesUmsatzText,
      kategorieWaehlenText,
      kontoWaehlenText,
      gegenkontoHandwahlText,
      sammeldialogKopf,
      ohneWahlText,
      uebersprungenText(2),
      sicherungFehltText,
      stichwortGegenkontoHilfe,
      stichwortHinweisMehrereKonten,
      nurTextSatz,
      keinUebertragSatz,
      haltband(_lage, _z(_abgang, halt: Halt.wieFrueher, wieFrueher: _haushalt)),
      fensterZwillingBand(_lage, _z(_abgang, zwilling: _buchungK(20))),
    ];
    for (final s in saetze) {
      expect(s.toLowerCase(), isNot(contains('gegenseite')), reason: s);
    }
  });

  group('Satz zu gelösten Steuerbelegen', () {
    const zurBuchung = 'Der Steuerbeleg zu dieser Buchung bleibt und zählt weiter, ist aber '
        'nicht mehr mit ihr verbunden.';
    const zurZahlung = 'Der Steuerbeleg zu dieser Zahlung bleibt und zählt weiter, ist aber '
        'nicht mehr mit ihr verbunden.';
    Belegquelle buchung(int id) => Buchungsquelle(BuchungZeile(
          id: id,
          datum: DateTime.utc(2026, 11, 12),
          beschreibung: 'Malerarbeiten Flur',
          kategorie: 'Wohnen',
          typ: 'Ausgabe',
          betrag: 480,
        ));
    Belegquelle zahlung(int id) => Zahlungsquelle(ZahlungZeile(
          id: id,
          datum: DateTime.utc(2026, 11, 12),
          zahlungsart: 'Vertrag',
          zuordnung: 'Hausreinigung',
          betrag: 85,
          gezahltVon: 'Gemeinsam',
          notiz: '',
        ));
    // Buchung 21 hat einen Beleg, Buchung 22 zwei, Zahlung 30 einen, 31 zwei.
    // Auch Zahlung 21 gibt es: Gleiche Nummern dürfen sich nicht vermischen.
    final quellen = Belegquellen(
      quelleZuBeleg: {
        1: buchung(21),
        2: buchung(22),
        3: buchung(22),
        4: zahlung(30),
        5: zahlung(31),
        6: zahlung(31),
        7: zahlung(21),
      },
      belegZuBuchung: const {},
      belegZuZahlung: const {},
      alle: const [],
    );
    Bewegungsaenderung aenderung(Knoten seite, Aenderungsart art, {String? typ}) => (
          seite: seite,
          art: art,
          typ: typ,
          kategorie: null,
          gegenkontoId: null,
          vorherSchreiben: false,
        );
    Bewegungsaenderung umstellen(int id, [String typ = 'Umbuchung (Abgang)']) =>
        aenderung(_buchungK(id), Aenderungsart.umstellen, typ: typ);
    Bewegungsaenderung umbuchen(int id) =>
        aenderung(_zahlungK(id), Aenderungsart.zahlungZuUmbuchung, typ: 'Umbuchung (Abgang)');

    test('in Einzahl zu Buchung oder Zahlung, in Mehrzahl gemeinsam', () {
      expect(belegVerbindungText([umstellen(21)], quellen), zurBuchung);
      expect(belegVerbindungText([umstellen(21, 'Umbuchung (Zugang)')], quellen), zurBuchung);
      expect(belegVerbindungText([umbuchen(30)], quellen), zurZahlung);
      const zwei = 'Die 2 Steuerbelege dazu bleiben und zählen weiter, sind aber nicht mehr '
          'verbunden.';
      expect(belegVerbindungText([umstellen(22)], quellen), zwei);
      expect(belegVerbindungText([umbuchen(31)], quellen), zwei);
      expect(belegVerbindungText([umbuchen(30), umstellen(21, 'Umbuchung (Zugang)')], quellen),
          zwei);
    });

    test('keiner, wenn nichts gelöst wird oder die Belege nicht da sind', () {
      expect(belegVerbindungText(const [], quellen), isNull);
      expect(belegVerbindungText([umstellen(20)], quellen), isNull);
      expect(belegVerbindungText([umbuchen(22)], quellen), isNull);
      expect(belegVerbindungText([umstellen(21)], null), isNull);
      // Eine Sparrate bleibt Ausgabe, und nur ein Gegenkonto löst nichts.
      expect(belegVerbindungText([umstellen(21, 'Ausgabe')], quellen), isNull);
      expect(
          belegVerbindungText([aenderung(_buchungK(21), Aenderungsart.nurGegenkonto)], quellen),
          isNull);
    });
  });
}
