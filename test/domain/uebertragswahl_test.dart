import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

const giro = 1, tagesgeld = 2, visa = 3, haushalt = 4, giroZwei = 5;

final _mappe = Finanzmappe.laden();

Kontoangabe _konto(int id, String name, String art,
        {bool bestand = false,
        bool hauptkonto = false,
        bool mitAnfang = true,
        DateTime? geschlossen}) =>
    (
      id: id,
      bestand: bestand,
      name: name,
      art: art,
      hatAnfangsstand: mitAnfang,
      anfangsstandAm: mitAnfang ? tag(2026, 1, 1) : null,
      geschlossenAm: geschlossen,
      hauptkonto: hauptkonto,
      position: id,
    );

final _giro = _konto(giro, 'Giro', kontoartGirokonto, bestand: true, hauptkonto: true);
final _tagesgeld = _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld);
final _visa = _konto(visa, 'Visa', kontoartKreditkarte);
final _haushalt = _konto(haushalt, 'Haushaltskonto', kontoartGemeinschaftskonto);
final _giroZwei = _konto(giroZwei, 'Giro Partner', kontoartGirokonto);

/// Die Lage mit Giro als Hauptkonto, Tagesgeld, Visa, Haushaltskonto und
/// einem zweiten Girokonto, alle mit Anfangsstand; Kategorien der Finanzmappe.
Uebertragslage _lage({
  List<Kontoangabe>? konten,
  List<Stichwortkern> stichworte = const [],
  Map<String, Vertragskern> vertraege = const {},
  List<Buchungskern> buchungen = const [],
  List<Zahlungskern> zahlungen = const [],
  List<Zeilenkern> zeilen = const [],
  Set<int> abgeschlosseneJahre = const {},
}) =>
    Uebertragslage(
      konten: konten ?? [_giro, _tagesgeld, _visa, _haushalt, _giroZwei],
      stichworte: stichworte,
      vertraege: vertraege,
      buchungen: buchungen,
      zahlungen: zahlungen,
      zeilen: zeilen,
      belegt: const {},
      einlesezeitraeume: const [],
      einnahmen: [
        for (final z in _mappe.zeilen('tblKatEinnahmen')) z['Kategorie Einnahmen'] as String,
      ],
      ausgaben: [
        for (final z in _mappe.zeilen('tblKatAusgaben')) z['Kategorie Ausgaben'] as String,
      ],
      stichtag: tag(2026, 6, 30),
      abgeschlosseneJahre: abgeschlosseneJahre,
    );

Stichwortkern _stichwort(int id, String stichwort, String kategorie,
        {Importziel ziel = Importziel.haushaltsbuch, String? vertrag, int? gegenkonto}) =>
    (
      id: id,
      position: id,
      stichwort: stichwort,
      kategorie: kategorie,
      ziel: ziel,
      vertrag: vertrag,
      kredit: false,
      gegenkontoId: gegenkonto,
      nurText: false,
      keinUebertrag: false,
    );

Zahlungskern _zahlung(int id, int konto, DateTime datum, double betrag, String vertrag,
        {String text = ''}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: (betrag.abs() * 100).round(),
      zufluss: null,
      vertrag: vertrag,
      kreditrate: false,
      text: text,
    );

Knoten zeileN(int id) => (art: Knotenart.zeile, id: id);
Knoten buchungN(int id) => (art: Knotenart.buchung, id: id);
Knoten zahlungN(int id) => (art: Knotenart.zahlung, id: id);

Map<int, Zuordnung> _einordnen(Uebertragslage lage) =>
    einordnen(lage, genauErfasst: const {}, grundregel: _regel(lage));

Wahl _wahl(Uebertragsziel ziel,
        {Knoten? kandidat, int? gegenkonto, String? kategorie, int? keinUebertragAn}) =>
    (
      ziel: ziel,
      kandidat: kandidat,
      gegenkonto: gegenkonto,
      kategorie: kategorie,
      keinUebertragAn: keinUebertragAn,
    );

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

const _ausgabe = 'Ausgabe';
const _abgang = 'Umbuchung (Abgang)';
const _zugang = 'Umbuchung (Zugang)';
const _umbuchung = 'Umbuchung';
const _sparen = 'Sparen & Vorsorge';

const umschichten = Uebertragsziel.umschichten;
const sparrate = Uebertragsziel.sparrate;
const keinUebertrag = Uebertragsziel.keinUebertrag;
const geldVon = Uebertragsziel.geldVon;
const geldAuf = Uebertragsziel.geldAuf;

/// Giro-Abbuchung „Dauerauftrag Sparplan“ und Gutschrift aufs Tagesgeld, je
/// als offene Zeile, in den Monaten [monate] (je am 3. und 4.); das Stichwort
/// „Sparplan“ nennt kein Konto. Zeile 2m−1 ist die Abbuchung, 2m die Gutschrift.
Uebertragslage _sparplan(List<int> monate, {List<Zeilenkern> weitere = const []}) => _lage(
      stichworte: [_stichwort(1, 'Sparplan', _sparen)],
      zeilen: [
        for (final (i, m) in monate.indexed) ...[
          _zeile(2 * i + 1, giro, tag(2026, m, 3), -300, 'Dauerauftrag Sparplan'),
          _zeile(2 * i + 2, tagesgeld, tag(2026, m, 4), 300, 'Gutschrift'),
        ],
        ...weitere,
      ],
    );

/// Gebuchte Giro-Ausgabe „Sparplan“ und offene Gutschrift auf dem Tagesgeld;
/// das Stichwort „Sparplan“ nennt kein Konto.
Uebertragslage _gebuchteSparrate({String kategorie = _sparen}) => _lage(
      stichworte: [_stichwort(1, 'Sparplan', _sparen)],
      buchungen: [
        _buchung(10, giro, tag(2026, 4, 3), -300, _ausgabe, kategorie: kategorie, text: 'Sparplan'),
      ],
      zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan von Giro')],
    );

/// Drei Giro-Ausgaben „VISA Abrechnung“ Anfang Januar bis März und die
/// offenen Gutschriften auf der Visa einen Tag später (Zeilen 20 bis 22).
Uebertragslage _kartenausgleich() => _lage(
      stichworte: [_stichwort(1, 'VISA Abrechnung', 'Freizeit & Urlaub')],
      buchungen: [
        for (final m in [1, 2, 3])
          _buchung(9 + m, giro, tag(2026, m, 2), -540, _ausgabe,
              kategorie: 'Freizeit & Urlaub', text: 'VISA Abrechnung 0$m'),
      ],
      zeilen: [
        for (final m in [1, 2, 3])
          _zeile(19 + m, visa, tag(2026, m, 3), 540, 'Ausgleich Kartenkonto Danke'),
      ],
    );

/// [betrag] mit Vorzeichen auf dem Konto der Buchung.
Buchungskern _buchung(int id, int konto, DateTime datum, double betrag, String typ,
        {required String kategorie, int? gegenkonto, required String text}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: (betrag.abs() * 100).round(),
      typ: typ,
      vorzeichen: betrag > 0 ? 1 : -1,
      kategorie: kategorie,
      gegenkontoId: gegenkonto,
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

/// Die Regel für Importzeilen wie im Kontoimport, ohne Verträge.
Grundregel Function(Zeilenkern, Stichwortkern?, bool) _regel(Uebertragslage lage) {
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
  return (zeile, s, bereitsErfasst) {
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
  };
}

void main() {
  group('Zurückhalten und Übernehmen', () {
    test('zurückgehalten als Übertrag bei vier Halten, übernehmbar bei keinem der fünf', () {
      final lage = _lage(
        stichworte: [
          _stichwort(1, 'PayPal', 'Freizeit & Urlaub'),
          _stichwort(2, 'Miete', 'Wohnen'),
          _stichwort(3, 'Kiosk', 'Lebensmittel'),
        ],
        buchungen: [
          _buchung(30, giro, tag(2026, 3, 5), -600, 'Umbuchung (Abgang)',
              kategorie: 'Umbuchung', gegenkonto: haushalt, text: 'Miete März'),
          _buchung(40, visa, tag(2026, 5, 20), -77, 'Ausgabe',
              kategorie: 'Lebensmittel', text: 'Supermarkt'),
        ],
        zeilen: [
          // Möglicher Übertrag zwischen Giro und Haushaltskonto.
          _zeile(1, giro, tag(2026, 4, 3), -25, 'PayPal Europe 1'),
          _zeile(2, haushalt, tag(2026, 4, 4), 25, 'Eingang'),
          // Dasselbe Stichwort auf dem Girokonto.
          _zeile(3, giro, tag(2026, 4, 10), -12, 'PayPal Europe 2'),
          // Zwei Zahler gleich hoch am selben Tag.
          _zeile(4, giro, tag(2026, 4, 15), -400, 'Überweisung'),
          _zeile(5, giroZwei, tag(2026, 4, 15), -400, 'Überweisung'),
          _zeile(6, haushalt, tag(2026, 4, 15), 400, 'Eingang'),
          // Wie die frühere Umbuchung mit dem Stichwort Miete.
          _zeile(7, giro, tag(2026, 5, 5), -80, 'Miete Garage'),
          // Derselbe Umsatz ist auf der Visa schon gebucht.
          _zeile(8, giro, tag(2026, 5, 20), -77, 'Kiosk am Markt'),
          // Ohne Halt: gebucht, unklar, bereits erfasst.
          _zeile(9, giro, tag(2026, 6, 1), -9, 'Kiosk Bahnhof'),
          _zeile(10, giro, tag(2026, 6, 2), -3, 'Automat'),
          _zeile(11, giro, tag(2026, 6, 3), -4, 'Kiosk Ecke'),
        ],
      );
      final alle = einordnen(lage, genauErfasst: {11}, grundregel: _regel(lage));
      expect({for (final z in alle.values) z.zeileId: z.halt}, {
        1: Halt.moeglich,
        2: Halt.moeglich,
        3: Halt.gleichesStichwort,
        4: Halt.mehrdeutig,
        5: Halt.mehrdeutig,
        6: Halt.mehrdeutig,
        7: Halt.wieFrueher,
        8: Halt.gleicherUmsatz,
        9: Halt.keiner,
        10: Halt.keiner,
        11: Halt.keiner,
      });
      expect([alle[9]!.status, alle[10]!.status, alle[11]!.status], [
        Importstatus.neuHaushaltsbuch,
        Importstatus.kategorieFehlt,
        Importstatus.bereitsErfasst,
      ]);
      // Zeilen mit Kategorie sind ohne den Halt übernehmbar.
      expect([for (final id in [3, 7, 8]) alle[id]!.status],
          everyElement(Importstatus.neuHaushaltsbuch));

      expect({for (final z in alle.values) z.zeileId: alsUebertragZurueckgehalten(z)}, {
        1: true,
        2: true,
        3: true,
        4: true,
        5: true,
        6: true,
        7: true,
        8: false,
        9: false,
        10: false,
        11: false,
      });
      expect({for (final z in alle.values) z.zeileId: zuordnungUebernehmbar(z)}, {
        1: false,
        2: false,
        3: false,
        4: false,
        5: false,
        6: false,
        7: false,
        8: false,
        9: true,
        10: false,
        11: false,
      });
    });
  });

  group('Ziele', () {
    test('Paar aufs Sparkonto: Umschichten, Sparrate, kein Übertrag; aufs Girokonto ohne Sparrate',
        () {
      final spar = _sparplan([4]);
      final alleSpar = _einordnen(spar);
      expect(alleSpar[1]!.halt, Halt.moeglich);
      expect(zieleFuer(spar, alleSpar, 1), [umschichten, sparrate, keinUebertrag]);
      expect(zieleFuer(spar, alleSpar, 2), [umschichten, sparrate, keinUebertrag]);

      final gemeinsam = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Haushalt'),
        _zeile(2, haushalt, tag(2026, 4, 4), 300, 'Gutschrift'),
      ]);
      final alleGemeinsam = _einordnen(gemeinsam);
      expect(alleGemeinsam[1]!.halt, Halt.moeglich);
      expect(zieleFuer(gemeinsam, alleGemeinsam, 1), [umschichten, keinUebertrag]);
    });

    test('eine gebuchte Umbuchung (Abgang) als Abgangsseite: keine Sparrate', () {
      final lage = _lage(
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 3), -300, _abgang, kategorie: _umbuchung, text: 'Parken'),
        ],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift')],
      );
      final alle = _einordnen(lage);
      expect(alle[20]!.halt, Halt.moeglich);
      expect(zieleFuer(lage, alle, 20), [umschichten, keinUebertrag]);
    });

    test('mit dem Kandidaten wechseln die Ziele; ohne Kandidat nur die, die bei jedem gelten', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Überweisung'),
        _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
        _zeile(3, haushalt, tag(2026, 4, 4), 300, 'Gutschrift'),
      ]);
      final alle = _einordnen(lage);
      expect(alle[1]!.halt, isIn([Halt.moeglich, Halt.mehrdeutig]));
      expect(alle[1]!.zuteilung!.kandidaten, [zeileN(2), zeileN(3)]);
      expect(zieleFuer(lage, alle, 1, kandidat: zeileN(2)), [umschichten, sparrate, keinUebertrag]);
      expect(zieleFuer(lage, alle, 1, kandidat: zeileN(3)), [umschichten, keinUebertrag]);
      expect(zieleFuer(lage, alle, 1), [umschichten, keinUebertrag]);
      expect(() => zieleFuer(lage, alle, 1, kandidat: zeileN(1)), throwsArgumentError);
    });

    test('Zeilen ohne andere Seite: Geld von, Geld auf, Sparrate nur mit offenem Sparkonto', () {
      List<Kontoangabe> konten({bool tagesgeldOffen = true}) => [
            _giro,
            tagesgeldOffen
                ? _tagesgeld
                : _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld,
                    geschlossen: tag(2026, 3, 31)),
            _visa,
            _haushalt,
            _giroZwei,
          ];
      Uebertragslage lage({bool tagesgeldOffen = true}) => _lage(
            konten: konten(tagesgeldOffen: tagesgeldOffen),
            stichworte: [
              _stichwort(1, 'Taschengeld', 'Sonstiges'),
              _stichwort(2, 'Miete', 'Wohnen'),
            ],
            buchungen: [
              _buchung(30, giro, tag(2026, 3, 5), -600, _abgang,
                  kategorie: _umbuchung, gegenkonto: haushalt, text: 'Miete März'),
            ],
            zeilen: [
              // Möglicher Übertrag und dasselbe Stichwort auf dem Girokonto.
              _zeile(1, giro, tag(2026, 5, 4), -50, 'Taschengeld Mai'),
              _zeile(2, haushalt, tag(2026, 5, 4), 50, 'Gutschrift'),
              _zeile(3, giro, tag(2026, 6, 4), -70, 'Taschengeld Juni'),
              // Ein Eingang mit demselben Stichwort.
              _zeile(6, giro, tag(2026, 6, 20), 35, 'Taschengeld zurück'),
              // Wie die frühere Umbuchung mit dem Stichwort Miete.
              _zeile(7, giro, tag(2026, 5, 5), -80, 'Miete Garage'),
            ],
          );
      final offen = lage();
      final alle = _einordnen(offen);
      expect([for (final id in [3, 6, 7]) alle[id]!.halt],
          [Halt.gleichesStichwort, Halt.gleichesStichwort, Halt.wieFrueher]);
      expect(alle[7]!.gegenkontoWieFrueher, haushalt);

      expect(zieleFuer(offen, alle, 6), [geldVon, keinUebertrag]);
      expect(zieleFuer(offen, alle, 3), [geldAuf, sparrate, keinUebertrag]);
      expect(zieleFuer(offen, alle, 7), [geldAuf, sparrate, keinUebertrag]);

      final auf = pflichtfelder(offen, alle[7]!, geldAuf);
      expect(auf.gegenkonten, [tagesgeld, visa, haushalt, giroZwei]);
      expect(auf.gegenkontoVorbelegt, haushalt);
      expect(pflichtfelder(offen, alle[3]!, geldAuf).gegenkontoVorbelegt, isNull);
      final spar = pflichtfelder(offen, alle[7]!, sparrate);
      expect(spar.gegenkonten, [tagesgeld]);
      expect(spar.gegenkontoVorbelegt, isNull, reason: 'Das Haushaltskonto ist kein Sparkonto.');
      expect(pflichtfelder(offen, alle[7]!, keinUebertrag).gegenkonten, isEmpty);

      final zu = lage(tagesgeldOffen: false);
      final alleZu = _einordnen(zu);
      expect(alleZu[3]!.halt, Halt.gleichesStichwort);
      expect(zieleFuer(zu, alleZu, 3), [geldAuf, keinUebertrag]);
      expect(pflichtfelder(zu, alleZu[3]!, geldAuf).gegenkonten, [visa, haushalt, giroZwei]);
    });

    test('eine Zeile ohne Halt hat keine Ziele', () {
      final lage = _lage(zeilen: [_zeile(1, giro, tag(2026, 4, 3), -12, 'Bäcker')]);
      final alle = _einordnen(lage);
      expect(zieleFuer(lage, alle, 1), isEmpty);
      expect(zieleFuer(lage, alle, 99), isEmpty);
    });
  });

  group('Kategorie der Sparrate und vollständige Wahl', () {
    test('Stichwort der offenen Abgangszeile gibt die Kategorie, keine Pflicht', () {
      final lage = _sparplan([4]);
      final alle = _einordnen(lage);
      for (final id in [1, 2]) {
        final p = pflichtfelder(lage, alle[id]!, sparrate);
        expect((p.kategorieAusRegel, p.kategoriePflicht), (_sparen, false));
        expect(p.kategorien, isNot(contains(_umbuchung)));
        expect(p.kategorien, contains(_sparen));
      }
    });

    test('die gebuchte Ausgabe geht dem Stichwort vor, die gewählte Kategorie allem', () {
      final lage = _gebuchteSparrate(kategorie: 'Freizeit & Urlaub');
      final alle = _einordnen(lage);
      final p = pflichtfelder(lage, alle[20]!, sparrate);
      expect((p.kategorieAusRegel, p.kategoriePflicht), ('Freizeit & Urlaub', false));
      expect(wirkungszeile(lage, alle[20]!, _wahl(sparrate))!.kategorie, 'Freizeit & Urlaub');
      expect(wirkungszeile(lage, alle[20]!, _wahl(sparrate, kategorie: 'Lebensmittel'))!.kategorie,
          'Lebensmittel');
    });

    test('ohne Stichwort und ohne gebuchte Ausgabe ist die Kategorie Pflicht', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Überweisung'),
        _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
      ]);
      final alle = _einordnen(lage);
      final z = alle[2]!;
      final p = pflichtfelder(lage, z, sparrate);
      expect((p.kategorieAusRegel, p.kategoriePflicht), (null, true));
      expect(wahlVollstaendig(lage, z, _wahl(sparrate)), isFalse);
      expect(wahlVollstaendig(lage, z, _wahl(sparrate, kategorie: _umbuchung)), isFalse);
      expect(wahlVollstaendig(lage, z, _wahl(sparrate, kategorie: _sparen)), isTrue);
      expect(wahlVollstaendig(lage, z, _wahl(umschichten)), isTrue);
      expect(wahlVollstaendig(lage, z, _wahl(geldAuf)), isFalse);
      expect(wirkungszeile(lage, z, _wahl(sparrate)), isNull);
    });

    test('mehrdeutig braucht einen Kandidaten, Geld auf braucht ein Konto aus der Liste', () {
      final mehrdeutig = _lage(zeilen: [
        _zeile(4, giro, tag(2026, 4, 15), -400, 'Überweisung'),
        _zeile(5, giroZwei, tag(2026, 4, 15), -400, 'Überweisung'),
        _zeile(6, haushalt, tag(2026, 4, 15), 400, 'Eingang'),
      ]);
      final alle = _einordnen(mehrdeutig);
      expect(alle[6]!.halt, Halt.mehrdeutig);
      expect(wahlVollstaendig(mehrdeutig, alle[6]!, _wahl(umschichten)), isFalse);
      expect(wahlVollstaendig(mehrdeutig, alle[6]!, _wahl(umschichten, kandidat: zeileN(5))),
          isTrue);
      expect(wahlVollstaendig(mehrdeutig, alle[6]!, _wahl(umschichten, kandidat: zeileN(6))),
          isFalse);

      final frueher = _lage(
        stichworte: [_stichwort(2, 'Miete', 'Wohnen')],
        buchungen: [
          _buchung(30, giro, tag(2026, 3, 5), -600, _abgang,
              kategorie: _umbuchung, gegenkonto: haushalt, text: 'Miete März'),
        ],
        zeilen: [_zeile(7, giro, tag(2026, 5, 5), -80, 'Miete Garage')],
      );
      final z = _einordnen(frueher)[7]!;
      expect(z.halt, Halt.wieFrueher);
      expect(wahlVollstaendig(frueher, z, _wahl(geldAuf)), isFalse);
      expect(wahlVollstaendig(frueher, z, _wahl(geldAuf, gegenkonto: giro)), isFalse);
      expect(wahlVollstaendig(frueher, z, _wahl(geldAuf, gegenkonto: haushalt)), isTrue);
      expect(wahlVollstaendig(frueher, z, _wahl(keinUebertrag)), isTrue);
    });
  });

  group('Wirkung', () {
    test('drei Gutschriften auf der Karte umgeschichtet: Zeile Umbuchung, alte Ausgabe umgestellt',
        () {
      final lage = _kartenausgleich();
      final alle = _einordnen(lage);
      for (final m in [1, 2, 3]) {
        final z = alle[19 + m]!;
        expect(z.halt, Halt.moeglich);
        expect(wirkung(lage, z, _wahl(umschichten)), [
          _aenderung(buchungN(9 + m), Aenderungsart.umstellen,
              typ: _abgang, kategorie: _umbuchung, gegenkonto: visa, vorherSchreiben: true),
          _aenderung(zeileN(19 + m), Aenderungsart.zeileBuchen,
              typ: _zugang, kategorie: _umbuchung, gegenkonto: giro),
        ]);
      }
    });

    test('Gutschrift aufs Tagesgeld zur gebuchten Ausgabe als Sparrate', () {
      final lage = _gebuchteSparrate();
      final alle = _einordnen(lage);
      expect(wirkung(lage, alle[20]!, _wahl(sparrate)), [
        _aenderung(buchungN(10), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld),
        _aenderung(zeileN(20), Aenderungsart.zeileBuchen,
            typ: _zugang, kategorie: _umbuchung, gegenkonto: giro),
      ]);
      // Eine andere gewählte Kategorie ändert an der gebuchten Ausgabe nur das Gegenkonto.
      expect(wirkung(lage, alle[20]!, _wahl(sparrate, kategorie: 'Lebensmittel')).first,
          _aenderung(buchungN(10), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld));
      expect(wirkung(lage, alle[20]!, _wahl(umschichten)).first,
          _aenderung(buchungN(10), Aenderungsart.umstellen,
              typ: _abgang, kategorie: _umbuchung, gegenkonto: tagesgeld, vorherSchreiben: true));
      expect(wirkung(lage, alle[20]!, _wahl(keinUebertrag)), [
        _aenderung(zeileN(20), Aenderungsart.zeileKeinUebertrag, gegenkonto: gegenkontoKeines),
      ]);
      expect(wirkung(lage, alle[20]!, _wahl(geldVon)), isEmpty);
    });

    test('zwei offene Zeilen: Sparrate bucht Ausgabe und Zugang, kein Übertrag nur die gewählte',
        () {
      final lage = _sparplan([4]);
      final alle = _einordnen(lage);
      expect(wirkung(lage, alle[2]!, _wahl(sparrate)), [
        _aenderung(zeileN(1), Aenderungsart.zeileBuchen,
            typ: _ausgabe, kategorie: _sparen, gegenkonto: tagesgeld),
        _aenderung(zeileN(2), Aenderungsart.zeileBuchen,
            typ: _zugang, kategorie: _umbuchung, gegenkonto: giro),
      ]);
      expect(wirkung(lage, alle[2]!, _wahl(keinUebertrag, keinUebertragAn: 1)), [
        _aenderung(zeileN(1), Aenderungsart.zeileKeinUebertrag, gegenkonto: gegenkontoKeines),
      ]);
    });

    test('eine Zahlung als Abgangsseite: Umschichten macht sie zur Umbuchung, Sparrate nicht', () {
      final lage = _lage(
        vertraege: {
          'Bausparvertrag': (name: 'Bausparvertrag', kategorie: _sparen, zielkontoId: null),
        },
        zahlungen: [
          _zahlung(30, giro, tag(2026, 4, 3), -100, 'Bausparvertrag', text: 'Bausparen April'),
        ],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 100, 'Eingang')],
      );
      final alle = _einordnen(lage);
      expect(alle[20]!.halt, Halt.moeglich);
      expect(wirkung(lage, alle[20]!, _wahl(umschichten)), [
        _aenderung(zahlungN(30), Aenderungsart.zahlungZuUmbuchung,
            typ: _abgang, kategorie: _umbuchung, gegenkonto: tagesgeld),
        _aenderung(zeileN(20), Aenderungsart.zeileBuchen,
            typ: _zugang, kategorie: _umbuchung, gegenkonto: giro),
      ]);
      expect(wirkung(lage, alle[20]!, _wahl(sparrate)), [
        _aenderung(zeileN(20), Aenderungsart.zeileBuchen,
            typ: _zugang, kategorie: _umbuchung, gegenkonto: giro),
      ]);
      final zeile = wirkungszeile(lage, alle[20]!, _wahl(umschichten))!;
      expect((zeile.text, zeile.vertrag, zeile.zahlungWirdUmbuchung, zeile.kategorie),
          ('Bausparen April', 'Bausparvertrag', true, null));
      // Die Zahlung wird zur Umbuchung auf das Konto des Eingangs.
      expect((zeile.gegenkonto, zeile.kontoAndereSeite), (tagesgeld, giro));
    });

    test('Zeilen ohne andere Seite: Geld von, Geld auf und Sparrate', () {
      final lage = _lage(
        stichworte: [_stichwort(2, 'Miete', 'Wohnen')],
        buchungen: [
          _buchung(30, giro, tag(2026, 3, 5), -600, _abgang,
              kategorie: _umbuchung, gegenkonto: haushalt, text: 'Miete März'),
        ],
        zeilen: [_zeile(7, giro, tag(2026, 5, 5), -80, 'Miete Garage')],
      );
      final z = _einordnen(lage)[7]!;
      expect(wirkung(lage, z, _wahl(geldAuf, gegenkonto: haushalt)), [
        _aenderung(zeileN(7), Aenderungsart.zeileBuchen,
            typ: _abgang, kategorie: _umbuchung, gegenkonto: haushalt),
      ]);
      expect(wirkung(lage, z, _wahl(sparrate, gegenkonto: tagesgeld)), [
        _aenderung(zeileN(7), Aenderungsart.zeileBuchen,
            typ: _ausgabe, kategorie: 'Wohnen', gegenkonto: tagesgeld),
      ]);
      final satz = wirkungszeile(lage, z, _wahl(sparrate, gegenkonto: tagesgeld))!;
      expect((satz.ohneAndereSeite, satz.gegenkonto, satz.kontoAndereSeite, satz.monat),
          (true, tagesgeld, null, null));

      final eingang = _lage(
        stichworte: [_stichwort(1, 'Taschengeld', 'Sonstiges')],
        zeilen: [
          _zeile(1, giro, tag(2026, 5, 4), -50, 'Taschengeld Mai'),
          _zeile(2, haushalt, tag(2026, 5, 4), 50, 'Gutschrift'),
          _zeile(6, giro, tag(2026, 6, 20), 35, 'Taschengeld zurück'),
        ],
      );
      final e = _einordnen(eingang)[6]!;
      expect(e.halt, Halt.gleichesStichwort);
      expect(wirkung(eingang, e, _wahl(geldVon)), [
        _aenderung(zeileN(6), Aenderungsart.zeileBuchen, typ: _zugang, kategorie: _umbuchung),
      ]);
    });
  });

  group('Wirkungszeile', () {
    test('Sparrate zur gebuchten Ausgabe: Text, Kategorie, Monat, Betrag und andere Seite', () {
      final lage = _gebuchteSparrate();
      final alle = _einordnen(lage);
      expect(wirkungszeile(lage, alle[20]!, _wahl(sparrate)), (
        ziel: sparrate,
        ohneAndereSeite: false,
        text: 'Sparplan',
        kategorie: _sparen,
        monat: 'April 2026',
        cent: 30000,
        vertrag: null,
        gegenkonto: tagesgeld,
        kontoAndereSeite: giro,
        textAndereSeite: 'Sparplan',
        zugangGebucht: null,
        zahlungWirdUmbuchung: false,
        stichwortumbuchung: null,
      ));
    });

    test('gebuchte Erstattung als Zugangsseite im März 2026', () {
      final lage = _lage(
        buchungen: [
          _buchung(10, visa, tag(2026, 3, 10), 45, 'Erstattung',
              kategorie: 'Freizeit & Urlaub', text: 'Gutschrift Shop'),
        ],
        zeilen: [_zeile(20, giro, tag(2026, 3, 12), -45, 'Kartenausgleich')],
      );
      final alle = _einordnen(lage);
      expect(alle[20]!.halt, Halt.moeglich);
      final w = wirkungszeile(lage, alle[20]!, _wahl(umschichten))!;
      expect(w.monat, 'März 2026');
      expect(w.zugangGebucht,
          (typ: 'Erstattung', kategorie: 'Freizeit & Urlaub', text: 'Gutschrift Shop'));
      expect((w.text, w.gegenkonto, w.kontoAndereSeite, w.textAndereSeite),
          ('Kartenausgleich', visa, visa, 'Gutschrift Shop'));
      expect(w.kategorie, isNull, reason: 'Die Abgangsseite ist offen.');
      expect(wirkungszeile(lage, alle[20]!, _wahl(keinUebertrag))!.kategorie, isNull);
    });

    test('Kategorie bei Umschichten: die der gebuchten Ausgabe, „Umbuchung“ bei einer Umbuchung',
        () {
      for (final (typ, kategorie, erwartet) in [
        (_ausgabe, 'Lebensmittel', 'Lebensmittel'),
        (_abgang, _umbuchung, _umbuchung),
      ]) {
        final lage = _lage(
          buchungen: [
            _buchung(10, giro, tag(2026, 3, 10), -45, typ, kategorie: kategorie, text: 'Karte'),
          ],
          zeilen: [_zeile(20, visa, tag(2026, 3, 12), 45, 'Ausgleich')],
        );
        final alle = _einordnen(lage);
        expect(alle[20]!.halt, Halt.moeglich, reason: typ);
        final w = wirkungszeile(lage, alle[20]!, _wahl(umschichten))!;
        expect((w.kategorie, w.monat, w.zugangGebucht), (erwartet, 'März 2026', null),
            reason: typ);
      }
    });

    // Das Konto im Satz ist an einem Paar immer das, auf dem der Eingang steht –
    // gleich, ob die Abbuchung oder der Eingang geöffnet ist.
    for (final (name, ziel) in [('Umschichten', umschichten), ('Sparrate', sparrate)]) {
      test('$name, die Zeile ist der Abgang: Gegenkonto ist das Konto des Eingangs', () {
        final lage = _sparplan([4]);
        final z = _einordnen(lage)[1]!;
        expect(z.halt, Halt.moeglich);
        final w = wirkungszeile(lage, z, _wahl(ziel))!;
        expect((w.gegenkonto, w.kontoAndereSeite, w.textAndereSeite),
            (tagesgeld, tagesgeld, 'Gutschrift'));
      });

      test('$name, die Zeile ist der Eingang: Gegenkonto ist ihr eigenes Konto', () {
        final lage = _sparplan([4]);
        final z = _einordnen(lage)[2]!;
        expect(z.halt, Halt.moeglich);
        final w = wirkungszeile(lage, z, _wahl(ziel))!;
        expect((w.gegenkonto, w.kontoAndereSeite, w.textAndereSeite),
            (tagesgeld, giro, 'Dauerauftrag Sparplan'));
      });
    }
  });

  group('Kein Übertrag an einer Zeile, die ihr Stichwort als Umbuchung bucht', () {
    final ruecklage = _stichwort(1, 'Übertrag Rücklage', _umbuchung, gegenkonto: tagesgeld);
    final haushaltsgeld = _stichwort(1, 'Haushaltsgeld', _umbuchung, gegenkonto: haushalt);

    /// Die Einordnung von Zeile [id], an der „ausdrücklich kein Gegenkonto“
    /// gespeichert ist – wie nach „Kein Übertrag“.
    Zuordnung nachKeinem(Uebertragslage lage, int id) => _einordnen(Uebertragslage(
          konten: lage.konten,
          stichworte: lage.stichworte,
          vertraege: lage.vertraege,
          buchungen: lage.buchungen,
          zahlungen: lage.zahlungen,
          zeilen: [
            for (final z in lage.zeilen)
              z.id == id
                  ? _zeile(z.id, z.kontoId, z.datum, z.betrag, z.text,
                      kategorieManuell: z.kategorieManuell, gegenkontoManuell: gegenkontoKeines)
                  : z,
          ],
          belegt: lage.belegt,
          einlesezeitraeume: lage.einlesezeitraeume,
          einnahmen: lage.einnahmen,
          ausgaben: lage.ausgaben,
          stichtag: lage.stichtag,
          abgeschlosseneJahre: lage.abgeschlosseneJahre,
        ))[id]!;

    /// Feld der Wirkungszeile und Funktion an Zeile [id], dazu die
    /// Einordnung danach: Stufe, Typ, Kategorie, Gegenkonto, Halt.
    ({
      Stichwortumbuchung? feld,
      Stichwortumbuchung? funktion,
      (int, String?, String?, int?, Halt) danach,
    }) pruefe(Uebertragslage lage, int id, {String fall = ''}) {
      final z = _einordnen(lage)[id]!;
      expect((fall, z.halt), (fall, Halt.moeglich));
      expect(zieleFuer(lage, _einordnen(lage), id), contains(keinUebertrag));
      final n = nachKeinem(lage, id);
      return (
        feld: wirkungszeile(lage, z, _wahl(keinUebertrag, keinUebertragAn: id))!
            .stichwortumbuchung,
        funktion: stichwortumbuchungNachKeinemGegenkonto(lage, z),
        danach: (n.stufe, n.typ, n.kategorie, n.gegenkontoId, n.halt),
      );
    }

    test('Abbuchung, das Stichwort unter „Umbuchung“ nennt ihr eigenes Konto: Umbuchung ohne '
        'Gegenkonto, wie die Einordnung danach', () {
      final lage = _lage(stichworte: [
        ruecklage
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
        _zeile(2, giro, tag(2026, 3, 11), 100, 'Eingang vom Tagesgeld'),
      ]);
      expect(_einordnen(lage)[1]!.typ, _abgang);
      final p = pruefe(lage, 1);
      expect(p.feld, (stichwort: ruecklage, zugang: false, gegenkonto: null));
      expect(p.funktion, p.feld);
      expect(p.danach, (5, _abgang, _umbuchung, null, Halt.keiner));
    });

    test('Eingang, das Stichwort unter „Umbuchung“ nennt sein eigenes Konto: Umbuchung ohne '
        'Gegenkonto, wie die Einordnung danach', () {
      final lage = _lage(stichworte: [
        ruecklage
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 10), 100, 'Übertrag Rücklage März'),
        _zeile(2, giro, tag(2026, 3, 9), -100, 'Ueberweisung an Tagesgeld'),
      ]);
      expect(_einordnen(lage)[1]!.typ, _zugang);
      final p = pruefe(lage, 1);
      expect(p.feld, (stichwort: ruecklage, zugang: true, gegenkonto: null));
      expect(p.funktion, p.feld);
      expect(p.danach, (5, _zugang, _umbuchung, null, Halt.keiner));
    });

    test('Abbuchung, das Stichwort unter „Umbuchung“ nennt ein anderes eigenes Konto als die '
        'andere Seite: Umbuchung auf dieses Konto', () {
      final lage = _lage(stichworte: [
        haushaltsgeld
      ], zeilen: [
        _zeile(1, giro, tag(2026, 5, 3), -200, 'Haushaltsgeld Mai'),
        _zeile(2, tagesgeld, tag(2026, 5, 4), 200, 'Gutschrift'),
      ]);
      final vorher = _einordnen(lage)[1]!;
      expect((vorher.stufe, vorher.typ, vorher.gegenkontoId), (6, _abgang, haushalt));
      final p = pruefe(lage, 1);
      expect(p.feld, (stichwort: haushaltsgeld, zugang: false, gegenkonto: haushalt));
      expect(p.funktion, p.feld);
      expect(p.danach, (6, _abgang, _umbuchung, haushalt, Halt.keiner));
    });

    test('Eingang, das Stichwort unter „Umbuchung“ nennt ein anderes eigenes Konto als die '
        'andere Seite: Umbuchung von diesem Konto', () {
      final lage = _lage(stichworte: [
        haushaltsgeld
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 5, 5), 80, 'Rückgabe Haushaltsgeld'),
        _zeile(2, giro, tag(2026, 5, 4), -80, 'Ueberweisung'),
      ]);
      final p = pruefe(lage, 1);
      expect(p.feld, (stichwort: haushaltsgeld, zugang: true, gegenkonto: haushalt));
      expect(p.funktion, p.feld);
      expect(p.danach, (6, _zugang, _umbuchung, haushalt, Halt.keiner));
    });

    test('das Stichwort steht unter „Umbuchung“ ohne Konto oder mit einem, das es nicht gibt: '
        'Umbuchung ohne Gegenkonto, wie die Regel für Importzeilen danach bucht', () {
      for (final konto in [null, 99]) {
        final intern = _stichwort(1, 'Umbuchung intern', _umbuchung, gegenkonto: konto);
        final ab = _lage(stichworte: [
          intern
        ], zeilen: [
          _zeile(1, giro, tag(2026, 5, 3), -70, 'Umbuchung intern'),
          _zeile(2, tagesgeld, tag(2026, 5, 4), 70, 'Gutschrift'),
        ]);
        final p = pruefe(ab, 1, fall: 'Abbuchung, Konto $konto');
        expect(p.feld, (stichwort: intern, zugang: false, gegenkonto: null));
        expect(p.funktion, p.feld);
        expect(p.danach, (7, _abgang, _umbuchung, null, Halt.keiner));

        final zu = _lage(stichworte: [
          intern
        ], zeilen: [
          _zeile(1, giro, tag(2026, 5, 4), 70, 'Umbuchung intern'),
          _zeile(2, tagesgeld, tag(2026, 5, 3), -70, 'Ueberweisung'),
        ]);
        final q = pruefe(zu, 1, fall: 'Eingang, Konto $konto');
        expect(q.feld, (stichwort: intern, zugang: true, gegenkonto: null));
        expect(q.funktion, q.feld);
        expect(q.danach, (7, _zugang, _umbuchung, null, Halt.keiner));
      }
    });

    test('nicht gesetzt: ohne Stichwort, Ausgaben-Kategorie mit dem eigenen Konto, Kategorie von '
        'Hand', () {
      final faelle = {
        'ohne Stichwort': _lage(zeilen: [
          _zeile(1, giro, tag(2026, 5, 3), -100, 'Ueberweisung'),
          _zeile(2, tagesgeld, tag(2026, 5, 4), 100, 'Gutschrift'),
        ]),
        'Ausgaben-Kategorie': _lage(stichworte: [
          _stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld)
        ], zeilen: [
          _zeile(1, tagesgeld, tag(2026, 5, 3), -50, 'Sparplan Rückbuchung'),
          _zeile(2, giro, tag(2026, 5, 4), 50, 'Gutschrift'),
        ]),
      };
      for (final MapEntry(key: name, value: lage) in faelle.entries) {
        final p = pruefe(lage, 1, fall: name);
        expect((name, p.feld, p.funktion), (name, null, null));
      }

      // Eine Kategorie von Hand hält die Zeile nicht zurück; die Wahl steht
      // dort nicht, und die Funktion meldet keine Umbuchung des Stichworts.
      final vonHand = _lage(stichworte: [
        ruecklage
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück',
            kategorieManuell: _umbuchung),
        _zeile(2, giro, tag(2026, 3, 11), 100, 'Eingang vom Tagesgeld'),
      ]);
      final z = _einordnen(vonHand)[1]!;
      expect((z.stufe, z.typ, z.halt), (1, _abgang, Halt.keiner));
      expect(stichwortumbuchungNachKeinemGegenkonto(vonHand, z), isNull);
      expect(nachKeinem(vonHand, 1).stufe, 1);
    });

    test('nicht gesetzt: andere Ziele, „Kein Übertrag“ an der anderen Zeile, nur ein Konto', () {
      final lage = _lage(stichworte: [
        ruecklage
      ], zeilen: [
        _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
        _zeile(2, giro, tag(2026, 3, 11), 100, 'Eingang vom Tagesgeld'),
      ]);
      final alle = _einordnen(lage);
      for (final ziel in [umschichten, sparrate]) {
        final w = wirkungszeile(lage, alle[1]!, _wahl(ziel, gegenkonto: tagesgeld));
        expect(w?.stichwortumbuchung, isNull);
      }
      // Merkt sich „Kein Übertrag“ die andere Zeile, bleibt diese Zeile, wie sie ist.
      expect(
          wirkungszeile(lage, alle[1]!, _wahl(keinUebertrag, keinUebertragAn: 2))!
              .stichwortumbuchung,
          isNull);
      // Von der anderen Seite aus: Sie trifft kein Stichwort.
      expect(
          wirkungszeile(lage, alle[2]!, _wahl(keinUebertrag, keinUebertragAn: 2))!
              .stichwortumbuchung,
          isNull);

      final einKonto = _lage(
        konten: [_tagesgeld],
        stichworte: [ruecklage],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück')],
      );
      expect(stichwortumbuchungNachKeinemGegenkonto(einKonto, _einordnen(einKonto)[1]!), isNull);
    });

    test('Eingang mit einem Stichwort aufs eigene Konto, den eine frühere Umbuchung belegt: '
        'gesetzt, wie die Einordnung danach', () {
      final sparplan = _stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld);
      final lage = _lage(
        stichworte: [sparplan],
        buchungen: [
          _buchung(10, tagesgeld, tag(2026, 1, 5), 300, _zugang,
              kategorie: _umbuchung, text: 'Sparplan Januar'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 3, 5), 300, 'Sparplan März')],
      );
      final z = _einordnen(lage)[1]!;
      expect(stichwortumbuchungNachKeinemGegenkonto(lage, z),
          (stichwort: sparplan, zugang: true, gegenkonto: null));
      final n = nachKeinem(lage, 1);
      expect((n.stufe, n.typ, n.gegenkontoId), (5, _zugang, null));
    });

    test('Eingang mit Beleg und einer gleich hohen Ausgabe auf dem Giro: die Wahl steht da, das '
        'Feld ist gesetzt', () {
      final sparplan = _stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld);
      final lage = _lage(
        stichworte: [sparplan],
        buchungen: [
          _buchung(10, tagesgeld, tag(2026, 1, 5), 300, _zugang,
              kategorie: _umbuchung, text: 'Sparplan Januar'),
          _buchung(11, giro, tag(2026, 3, 4), -300, _ausgabe,
              kategorie: 'Lebensmittel', text: 'Dauerauftrag'),
        ],
        zeilen: [_zeile(1, tagesgeld, tag(2026, 3, 5), 300, 'Sparplan März')],
      );
      final p = pruefe(lage, 1);
      expect(p.feld, (stichwort: sparplan, zugang: true, gegenkonto: null));
      expect(p.funktion, p.feld);
      expect(p.danach.$1, 5);
      expect(p.danach.$2, _zugang);
      expect(p.danach.$4, isNull);
    });

    test('zwei passende Stichwörter: das Feld nennt das erste', () {
      final uebertrag = _stichwort(1, 'Übertrag', _umbuchung, gegenkonto: tagesgeld);
      final ruecklageHaushalt = _stichwort(2, 'Rücklage', _umbuchung, gegenkonto: haushalt);
      final zeilen = [
        _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Übertrag Rücklage zurück'),
        _zeile(2, giro, tag(2026, 3, 11), 100, 'Gutschrift'),
      ];
      final eigenes = pruefe(_lage(stichworte: [uebertrag, ruecklageHaushalt], zeilen: zeilen), 1);
      expect(eigenes.feld, (stichwort: uebertrag, zugang: false, gegenkonto: null));
      expect(eigenes.danach, (5, _abgang, _umbuchung, null, Halt.keiner));

      // Steht „Rücklage“ vorn, zählt es: Umbuchung auf das Haushaltskonto.
      final vorn = _stichwort(1, 'Rücklage', _umbuchung, gegenkonto: haushalt);
      final hinten = _stichwort(2, 'Übertrag', _umbuchung, gegenkonto: tagesgeld);
      final anderes = pruefe(_lage(stichworte: [vorn, hinten], zeilen: zeilen), 1);
      expect(anderes.feld, (stichwort: vorn, zugang: false, gegenkonto: haushalt));
      expect(anderes.danach, (6, _abgang, _umbuchung, haushalt, Halt.keiner));

      // Steht ein Stichwort der Ausgaben vorn, gibt es keine Umbuchung des Stichworts.
      final ausgabe = pruefe(
          _lage(stichworte: [
            _stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld),
            hinten,
          ], zeilen: [
            _zeile(1, tagesgeld, tag(2026, 3, 10), -100, 'Sparplan Übertrag'),
            _zeile(2, giro, tag(2026, 3, 11), 100, 'Gutschrift'),
          ]),
          1);
      expect((ausgabe.feld, ausgabe.funktion), (null, null));
      expect(ausgabe.danach.$1, 5);
      expect(ausgabe.danach.$2, isNull);
    });
  });

  group('Gegenkonto beim Übernehmen', () {
    final bausparvertrag = {
      'Bausparvertrag': (name: 'Bausparvertrag', kategorie: _sparen, zielkontoId: tagesgeld),
    };
    final bausparen = _stichwort(1, 'Bausparen', _sparen,
        ziel: Importziel.zahlungen, vertrag: 'Bausparvertrag');

    Uebertragslage eingangGebucht({int? gegenkonto}) => _lage(
          stichworte: [bausparen],
          vertraege: bausparvertrag,
          buchungen: [
            _buchung(10, tagesgeld, tag(2026, 2, 4), 100, _zugang,
                kategorie: _umbuchung, gegenkonto: gegenkonto, text: 'Eingang'),
          ],
          zeilen: [_zeile(20, giro, tag(2026, 2, 3), -100, 'Bausparen Februar')],
        );

    test('stimmiges Paar mit gebuchtem Eingang ohne Gegenkonto: das Konto der Zeile', () {
      final lage = eingangGebucht();
      final z = _einordnen(lage)[20]!;
      expect((z.paarart, z.ziel), (Paarart.stimmig, Importziel.zahlungen));
      expect(gegenkontoBeimUebernehmen(lage, z),
          _aenderung(buchungN(10), Aenderungsart.nurGegenkonto, gegenkonto: giro));
    });

    test('der Eingang hat schon ein Gegenkonto: nichts', () {
      final lage = eingangGebucht(gegenkonto: giro);
      final z = _einordnen(lage)[20]!;
      expect(z.paarart, Paarart.stimmig);
      expect(gegenkontoBeimUebernehmen(lage, z), isNull);
    });

    test('die andere Seite ist eine Zahlung: nichts', () {
      final lage = _lage(
        vertraege: bausparvertrag,
        zahlungen: [_zahlung(30, giro, tag(2026, 2, 3), -100, 'Bausparvertrag')],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 2, 4), 100, 'Eingang')],
      );
      final z = _einordnen(lage)[20]!;
      expect((z.paarart, z.zuteilung!.kandidat), (Paarart.stimmig, zahlungN(30)));
      expect(gegenkontoBeimUebernehmen(lage, z), isNull);
    });

    test('ein nur mögliches Paar: nichts', () {
      final lage = _gebuchteSparrate();
      final z = _einordnen(lage)[20]!;
      expect(z.paarart, Paarart.moeglich);
      expect(gegenkontoBeimUebernehmen(lage, z), isNull);
    });

    test('Handwahl Lebensmittel zu einem Girokonto: Ausgabe ohne Gegenkonto, nichts', () {
      final lage = _lage(
        buchungen: [
          _buchung(10, giroZwei, tag(2026, 2, 4), 50, _zugang,
              kategorie: _umbuchung, text: 'Eingang'),
        ],
        zeilen: [
          _zeile(20, giro, tag(2026, 2, 3), -50, 'Überweisung',
              kategorieManuell: 'Lebensmittel', gegenkontoManuell: giroZwei),
        ],
      );
      final z = _einordnen(lage)[20]!;
      expect((z.paarart, z.typ, z.gegenkontoId), (Paarart.stimmig, _ausgabe, null));
      expect(gegenkontoBeimUebernehmen(lage, z), isNull);
    });
  });

  group('Vorschlag', () {
    test('Zahlung: Sparrate, außer der Vertrag könnte sich das Sparkonto noch merken', () {
      Uebertragslage lage(String vertrag) => _lage(
            vertraege: {
              'Bausparvertrag': (name: 'Bausparvertrag', kategorie: _sparen, zielkontoId: null),
            },
            zahlungen: [_zahlung(30, giro, tag(2026, 4, 3), -100, vertrag)],
            zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 100, 'Eingang')],
          );
      expect(vorschlag(lage('Lebensversicherung'), 20, zahlungN(30)), sparrate);
      expect(vorschlag(lage('Bausparvertrag'), 20, zahlungN(30)), isNull);
    });

    test('gebuchte Umbuchung (Abgang): Umschichten, auch zum Sparkonto', () {
      final lage = _lage(
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 3), -300, _abgang, kategorie: _umbuchung, text: 'Parken'),
        ],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift')],
      );
      expect(vorschlag(lage, 20, buchungN(10)), umschichten);
    });

    test('Zugang nicht auf einem Sparkonto: Umschichten', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -300, 'Überweisung'),
        _zeile(2, haushalt, tag(2026, 4, 4), 300, 'Gutschrift'),
      ]);
      expect(vorschlag(lage, 1, zeileN(2)), umschichten);
      expect(vorschlag(lage, 2, zeileN(1)), umschichten);
    });

    test('gebuchte Ausgabe zum Sparkonto: Sparrate', () {
      expect(vorschlag(_gebuchteSparrate(), 20, buchungN(10)), sparrate);
    });

    test('offene Abgangszeile zum Sparkonto: nach ihrem Stichwort', () {
      Uebertragslage lage(List<Stichwortkern> stichworte) => _lage(
            stichworte: stichworte,
            zeilen: [
              _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
              _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
            ],
          );
      expect(vorschlag(lage(const []), 2, zeileN(1)), isNull);
      expect(vorschlag(lage([_stichwort(1, 'Sparplan', _umbuchung)]), 2, zeileN(1)), umschichten);
      expect(vorschlag(lage([_stichwort(1, 'Sparplan', _sparen)]), 2, zeileN(1)), sparrate);
    });

    test('umzustellende Buchung im abgeschlossenen Jahr oder vor dem Anfang: kein Vorschlag', () {
      Uebertragslage karte({Set<int> abgeschlossen = const {}}) => _lage(
            abgeschlosseneJahre: abgeschlossen,
            buchungen: [
              _buchung(10, giro, tag(2025, 12, 30), -540, _ausgabe,
                  kategorie: 'Freizeit & Urlaub', text: 'VISA Abrechnung 12'),
            ],
            zeilen: [_zeile(20, visa, tag(2026, 1, 2), 540, 'Ausgleich Kartenkonto Danke')],
          );
      expect(vorschlag(karte(abgeschlossen: {2025}), 20, buchungN(10)), isNull);
      expect(kreditkarteVorAnfang(karte(abgeschlossen: {2025}), 20, buchungN(10)), isNull);
      // Das Konto der Zeile ist die Karte: Vorschlag, mit Hinweis auf die Karte.
      expect(vorschlag(karte(), 20, buchungN(10)), umschichten);
      expect(kreditkarteVorAnfang(karte(), 20, buchungN(10)), visa);

      final gemeinsam = _lage(
        buchungen: [
          _buchung(10, giro, tag(2025, 12, 28), -250, _ausgabe,
              kategorie: 'Lebensmittel', text: 'Haushalt'),
        ],
        zeilen: [_zeile(20, haushalt, tag(2026, 1, 2), 250, 'Haushaltsgeld')],
      );
      expect(vorschlag(gemeinsam, 20, buchungN(10)), isNull);
      expect(kreditkarteVorAnfang(gemeinsam, 20, buchungN(10)), isNull);
    });

    test('Kartenausgleich ab dem Anfang der Karte: Umschichten ohne Hinweis auf die Karte', () {
      final lage = _kartenausgleich();
      for (final m in [1, 2, 3]) {
        expect(vorschlag(lage, 19 + m, buchungN(9 + m)), umschichten);
        expect(kreditkarteVorAnfang(lage, 19 + m, buchungN(9 + m)), isNull);
      }
    });
  });

  group('Vorwahl im Zeilendialog', () {
    test('nur der Betrag passt: keine Vorwahl, Satz dazu', () {
      final gebucht = _gebuchteSparrate();
      final alle = _einordnen(gebucht);
      expect(vorwahlZeilendialog(gebucht, alle, 20), (
        ziel: null,
        satz: Hinweissatz.nurBetragPasst,
        sammeldialogWaehltVor: false,
        anzahlInGruppe: 1,
      ));

      final paypal = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 3), -25, 'PayPal Shop'),
        _zeile(2, visa, tag(2026, 4, 5), 25, 'PayPal Gutschrift'),
      ]);
      final allePaypal = _einordnen(paypal);
      expect(allePaypal[1]!.halt, Halt.moeglich);
      expect(vorwahlZeilendialog(paypal, allePaypal, 1).satz, Hinweissatz.nurBetragPasst);
      expect(vorwahlZeilendialog(paypal, allePaypal, 2).ziel, isNull);
    });

    test('drei gleiche Sparraten: der Sammeldialog wählt vor und nennt drei Einträge', () {
      final lage = _sparplan([4, 5, 6]);
      final alle = _einordnen(lage);
      for (final id in [1, 2, 5, 6]) {
        expect(vorwahlZeilendialog(lage, alle, id), (
          ziel: null,
          satz: Hinweissatz.nurBetragPasst,
          sammeldialogWaehltVor: true,
          anzahlInGruppe: 3,
        ));
      }
    });

    test('mit erklärter Seite wählt der Zeilendialog vor', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparplan', _sparen)],
        buchungen: [
          for (final m in [4, 5])
            _buchung(m, giro, tag(2026, m, 3), -300, _ausgabe,
                kategorie: _sparen, text: 'Sparplan'),
        ],
        zeilen: [
          for (final m in [4, 5])
            _zeile(10 + m, tagesgeld, tag(2026, m, 4), 300, 'Gutschrift', gegenkontoManuell: giro),
        ],
      );
      final alle = _einordnen(lage);
      expect(alle[14]!.halt, Halt.moeglich);
      expect(vorwahlZeilendialog(lage, alle, 14).ziel, sparrate);
      expect(vorwahlZeilendialog(lage, alle, 14).satz, isNull);
    });

    test('Umbuchungs-Stichwort des eigenen Kontos an der Abbuchung: Umschichten vorgewählt', () {
      // So gemerkt an einem Eingang auf dem Giro ohne gewähltes Gegenkonto.
      final ruecklage = _stichwort(3, 'Rücklage', _umbuchung, gegenkonto: giro);
      Uebertragslage lage(List<int> monate) => _lage(
            konten: [_giro, _tagesgeld],
            stichworte: [ruecklage],
            zeilen: [
              for (final m in monate) ...[
                _zeile(m, giro, tag(2026, m, 3), -200, 'Rücklage Monat'),
                _zeile(10 + m, tagesgeld, tag(2026, m, 4), 200, 'Gutschrift'),
              ],
            ],
          );
      final einzeln = lage([9]);
      final alle = _einordnen(einzeln);
      expect((alle[9]!.stufenname, alle[9]!.status, alle[9]!.typ, alle[9]!.gegenkontoId),
          ('4→5', Importstatus.neuHaushaltsbuch, _abgang, null));
      expect((alle[19]!.stufenname, alle[19]!.status), ('4→8', Importstatus.kategorieFehlt));
      for (final id in [9, 19]) {
        expect(alle[id]!.halt, Halt.moeglich);
        expect(vorwahlZeilendialog(einzeln, alle, id), (
          ziel: umschichten,
          satz: null,
          sammeldialogWaehltVor: false,
          anzahlInGruppe: 1,
        ));
      }
      // Als einziger Eintrag seiner Gruppe wählt der Sammeldialog nichts vor.
      final e = sammeldialog(einzeln, alle).single.eintraege.single;
      expect((e.vorwahl, e.vorwahlNurNachBetrag, e.satz),
          (null, false, Hinweissatz.einzelnerGleicherBetrag));

      // Zwei Monate: vorgewählt, und nicht nur nach dem Betrag.
      final zwei = lage([9, 10]);
      final gruppe = sammeldialog(zwei, _einordnen(zwei)).single.eintraege;
      expect([for (final e in gruppe) (e.zeileId, e.vorwahl, e.vorwahlNurNachBetrag, e.grad)],
          [(9, umschichten, false, 1), (10, umschichten, false, 1)]);
    });

    test('mehrdeutig: nicht eindeutig; ohne Halt kein Satz', () {
      final lage = _lage(zeilen: [
        _zeile(4, giro, tag(2026, 4, 15), -400, 'Überweisung'),
        _zeile(5, giroZwei, tag(2026, 4, 15), -400, 'Überweisung'),
        _zeile(6, haushalt, tag(2026, 4, 15), 400, 'Eingang'),
        _zeile(7, giro, tag(2026, 4, 20), -3, 'Automat'),
      ]);
      final alle = _einordnen(lage);
      expect(vorwahlZeilendialog(lage, alle, 6).satz, Hinweissatz.nichtEindeutig);
      expect(vorwahlZeilendialog(lage, alle, 7),
          (ziel: null, satz: null, sammeldialogWaehltVor: false, anzahlInGruppe: 0));
    });
  });

  group('Sammeldialog', () {
    test('Gruppen nach Art und Ordnung, Kopf, Einträge, Vorwahl und Sätze', () {
      final lage = _sparplan([4, 5, 6], weitere: [
        _zeile(14, giro, tag(2026, 4, 15), -400, 'Überweisung'),
        _zeile(15, giroZwei, tag(2026, 4, 15), -400, 'Überweisung'),
        _zeile(16, haushalt, tag(2026, 4, 15), 400, 'Eingang'),
        _zeile(17, giro, tag(2026, 6, 20), -70, 'Dauerauftrag Sparplan extra'),
      ]);
      final alle = _einordnen(lage);
      expect(alle[17]!.halt, Halt.gleichesStichwort);
      final gruppen = sammeldialog(lage, alle);
      expect([for (final g in gruppen) (g.schluessel.art, g.schluessel.zeileId)], [
        (Eintragsart.paar, null),
        (Eintragsart.mehrdeutig, 14),
        (Eintragsart.mehrdeutig, 15),
        (Eintragsart.mehrdeutig, 16),
        (Eintragsart.andererAuszug, null),
      ]);

      final paar = gruppen.first;
      expect(paar.kopf, (kontoAb: giro, kontoZu: tagesgeld, stichwortAb: 1, stichwortZu: null));
      expect([for (final e in paar.eintraege) (e.zeileId, e.kandidat, e.ordnung)], [
        (1, zeileN(2), (datum: tag(2026, 4, 3), id: 1)),
        (3, zeileN(4), (datum: tag(2026, 5, 3), id: 3)),
        (5, zeileN(6), (datum: tag(2026, 6, 3), id: 5)),
      ]);
      for (final e in paar.eintraege) {
        expect((e.vorwahl, e.vorwahlNurNachBetrag, e.satz, e.cent, e.eindeutig),
            (sparrate, true, null, 30000, true));
        expect(e.grad, alle[e.zeileId]!.zuteilung!.grad);
        expect(e.grad, 0);
      }

      final mehrdeutig = gruppen[1];
      expect(mehrdeutig.kopf, isNull);
      expect([for (final e in mehrdeutig.eintraege) (e.kandidat, e.vorwahl, e.satz, e.grad)],
          [(null, null, Hinweissatz.nichtEindeutig, 0)]);

      final anderer = gruppen.last;
      expect((anderer.schluessel.konto, anderer.schluessel.stichwort, anderer.kopf),
          (giro, 1, null));
      expect([for (final e in anderer.eintraege) (e.zeileId, e.satz, e.grad)],
          [(17, Hinweissatz.andererAuszugFehlt, 0)]);
    });

    test('Kartenausgleich: alle drei umgeschichtet vorgewählt, Kopf ohne Zugangsstichwort', () {
      final lage = _kartenausgleich();
      final alle = _einordnen(lage);
      final gruppen = sammeldialog(lage, alle);
      expect(gruppen, hasLength(1));
      expect(gruppen.single.kopf,
          (kontoAb: giro, kontoZu: visa, stichwortAb: 1, stichwortZu: null));
      expect([for (final e in gruppen.single.eintraege) (e.zeileId, e.vorwahl)],
          [(20, umschichten), (21, umschichten), (22, umschichten)]);
    });

    test('ein einzelner Eintrag und ein Betrag nur einmal: keine Vorwahl, mit Satz', () {
      final einzeln = _gebuchteSparrate();
      final e = sammeldialog(einzeln, _einordnen(einzeln)).single.eintraege.single;
      expect((e.vorwahl, e.satz), (null, Hinweissatz.einzelnerGleicherBetrag));

      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparplan', _sparen)],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
          _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
          _zeile(3, giro, tag(2026, 5, 3), -5000, 'Dauerauftrag Sparplan'),
          _zeile(4, tagesgeld, tag(2026, 5, 4), 5000, 'Gutschrift'),
        ],
      );
      final eintraege = sammeldialog(lage, _einordnen(lage)).single.eintraege;
      expect([for (final e in eintraege) (e.vorwahl, e.satz)], [
        (null, Hinweissatz.betragEinmalInGruppe),
        (null, Hinweissatz.betragEinmalInGruppe),
      ]);

      final ohneStichwort = _lage(zeilen: [
        for (final m in [4, 5]) ...[
          _zeile(2 * m, giro, tag(2026, m, 3), -25, 'Überweisung'),
          _zeile(2 * m + 1, haushalt, tag(2026, m, 4), 25, 'Gutschrift'),
        ],
      ]);
      expect(
          [
            for (final e in sammeldialog(ohneStichwort, _einordnen(ohneStichwort)).single.eintraege)
              e.satz,
          ],
          [Hinweissatz.unsicher, Hinweissatz.unsicher]);
    });

    test('zwei offene Zeilen: die frühere trägt nur mit eigenem Halt, sonst die Zeile mit Halt',
        () {
      // Die frühere Zeile hat eine Kategorie von Hand und damit keinen Halt.
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 3, 1), -500, 'Ueberweisung', kategorieManuell: 'Lebensmittel'),
        _zeile(2, tagesgeld, tag(2026, 3, 2), 500, 'Gutschrift'),
      ]);
      final alle = _einordnen(lage);
      expect((alle[1]!.halt, alle[2]!.halt), (Halt.keiner, Halt.moeglich));
      final e = sammeldialog(lage, alle).single.eintraege.single;
      expect((e.zeileId, e.kandidat, e.ordnung), (2, zeileN(1), (datum: tag(2026, 3, 1), id: 1)));
      expect(zieleFuer(lage, alle, e.zeileId, kandidat: e.kandidat), isNotEmpty);
      expect(eintragNochGueltig(e, alle), isTrue);
    });

    test('zwei mögliche offene Zeilen: es trägt die frühere nach Tag, dann nach id', () {
      final lage = _lage(zeilen: [
        // Nach dem Tag ist die Zeile mit der höheren id die frühere.
        _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift'),
        _zeile(5, giro, tag(2026, 4, 3), -300, 'Ueberweisung'),
        // Am selben Tag entscheidet die id.
        _zeile(4, haushalt, tag(2026, 5, 7), 450, 'Eingang'),
        _zeile(7, giro, tag(2026, 5, 7), -450, 'Ueberweisung'),
      ]);
      final alle = _einordnen(lage);
      expect([for (final id in [2, 4, 5, 7]) alle[id]!.halt], everyElement(Halt.moeglich));
      final eintraege = [
        for (final g in sammeldialog(lage, alle)) ...g.eintraege,
      ];
      expect([for (final e in eintraege) (e.zeileId, e.kandidat, e.ordnung)], [
        (5, zeileN(2), (datum: tag(2026, 4, 3), id: 5)),
        (4, zeileN(7), (datum: tag(2026, 5, 7), id: 4)),
      ]);
    });

    test('Anwendung nach der Ordnung über alle Gruppen; gültig nur ein unveränderter Eintrag',
        () {
      final lage = _sparplan([4, 5]);
      final alle = _einordnen(lage);
      final reihe = anwendungsreihenfolge(sammeldialog(lage, alle));
      expect([for (final e in reihe) e.zeileId], [1, 3]);
      expect(eintragNochGueltig(reihe.first, alle), isTrue);
      final ohneErste = {...alle}..remove(1);
      expect(eintragNochGueltig(reihe.first, ohneErste), isFalse);
      final anders = {...alle, 1: alle[1]!.copyWith(halt: Halt.keiner)};
      expect(eintragNochGueltig(reihe.first, anders), isFalse);
    });

    test('Knopf frei, sobald eine Wahl vollständig ist; Einträge ohne Wahl werden gemeldet', () {
      final lage = _sparplan([4, 5]);
      final alle = _einordnen(lage);
      expect(sammelknopf(lage, alle, const {}),
          (uebernehmenAktiv: false, hatEintraegeOhneWahl: true));
      expect(sammelknopf(lage, alle, {1: _wahl(sparrate)}),
          (uebernehmenAktiv: true, hatEintraegeOhneWahl: true));
      expect(sammelknopf(lage, alle, {1: _wahl(sparrate), 3: _wahl(umschichten)}),
          (uebernehmenAktiv: true, hatEintraegeOhneWahl: false));
      expect(sammelknopf(lage, alle, {1: null, 3: _wahl(geldAuf)}),
          (uebernehmenAktiv: false, hatEintraegeOhneWahl: true));
    });

    test('Kästchen am Ende: je Ziel und Seite eines, ein neues Stichwort für gleiche Texte', () {
      final lage = _sparplan([4, 5, 6]);
      final alle = _einordnen(lage);
      final g = sammeldialog(lage, alle).single;
      final alleSparrate = {1: _wahl(sparrate), 3: _wahl(sparrate), 5: _wahl(sparrate)};
      final k = kaestchenAmGruppenende(lage, alle, g, alleSparrate);
      expect([for (final x in k) (x.erstes.art, x.ziel, x.vorgewaehlt, x.grund)], [
        (Kaestchenart.neuesStichwortAbgang, sparrate, true, null),
        (Kaestchenart.neuesStichwortZugang, sparrate, true, null),
      ]);
      expect([for (final x in k) x.eintraege], [
        [1, 3, 5],
        [1, 3, 5],
      ]);
      final abgang = k.first.erstes.stichwort!;
      expect((abgang.stichwort, abgang.kategorie, abgang.gegenkontoId, abgang.vorId),
          ('Dauerauftrag Sparplan', _sparen, tagesgeld, 1));
      final zugang = k.last.erstes.stichwort!;
      expect((zugang.stichwort, zugang.kategorie, zugang.gegenkontoId, zugang.vorId),
          ('Gutschrift', 'Umbuchung', giro, null));

      // Verschiedene Ziele ergeben eigene Kästchen; „Geld auf“ und Einträge
      // ohne Wahl keines.
      final gemischt = kaestchenAmGruppenende(
          lage, alle, g, {1: _wahl(sparrate), 3: _wahl(umschichten), 5: _wahl(geldAuf)});
      expect([for (final x in gemischt) (x.erstes.art, x.ziel)], [
        (Kaestchenart.neuesStichwortAbgang, sparrate),
        (Kaestchenart.neuesStichwortAbgang, umschichten),
        (Kaestchenart.neuesStichwortZugang, sparrate),
        (Kaestchenart.neuesStichwortZugang, umschichten),
      ]);
      expect([for (final x in gemischt) x.eintraege], [
        [1],
        [3],
        [1],
        [3],
      ]);
      expect(gemischt[1].erstes.stichwort!.kategorie, 'Umbuchung');
      expect(kaestchenAmGruppenende(lage, alle, g, const {}), isEmpty);
    });

    test('Kartenausgleich: Texte mit wechselnder Nummer teilen sich ein Kästchen', () {
      final lage = _kartenausgleich();
      final alle = _einordnen(lage);
      final g = sammeldialog(lage, alle).single;
      final wahlen = {for (final id in [20, 21, 22]) id: _wahl(umschichten)};
      final k = kaestchenAmGruppenende(lage, alle, g, wahlen);
      expect([for (final x in k) (x.erstes.art, x.vorgewaehlt)], [
        (Kaestchenart.neuesStichwortAbgang, true),
        (Kaestchenart.neuesStichwortZugang, true),
      ]);
      expect([for (final x in k) x.eintraege], [
        [20, 21, 22],
        [20, 21, 22],
      ]);
      expect(k.first.erstes.stichwort!.stichwort, 'VISA Abrechnung 01');
      expect(mitGruppe(k.first).genanntesKonto, visa);
    });

    test('Kartenausgleich mit späterer gebuchter Ausgabe: leer mit dem Grund', () {
      final basis = _kartenausgleich();
      final lage = _lage(
        stichworte: basis.stichworte,
        buchungen: [
          ...basis.buchungen,
          _buchung(13, giro, tag(2026, 4, 2), -540, _ausgabe,
              kategorie: 'Freizeit & Urlaub', text: 'VISA Abrechnung 04'),
        ],
        zeilen: basis.zeilen,
      );
      final alle = _einordnen(lage);
      final g = sammeldialog(lage, alle).single;
      final wahlen = {for (final id in [20, 21, 22]) id: _wahl(umschichten)};
      final abgang = kaestchenAmGruppenende(lage, alle, g, wahlen).first;
      expect((abgang.erstes.art, abgang.vorgewaehlt), (Kaestchenart.neuesStichwortAbgang, false));
      expect(abgang.eintraege, [20, 21, 22]);
      final grund = abgang.grund! as GrundAndersGebucht;
      expect((grund.treffer, grund.weitere), (buchungN(13), 0));
      final angebot = mitGruppe(abgang);
      expect((angebot.vorgewaehlt, angebot.grund), (false, grund));
    });
  });

  group('Zähler', () {
    test('ein Paar mit zwei offenen Seiten; gleicher Umsatz zählt nicht', () {
      final lage = _sparplan([4], weitere: [
        _zeile(8, giro, tag(2026, 5, 20), -77, 'Kiosk am Markt'),
      ]);
      final mitUmsatz = _lage(
        stichworte: [..._sparplan([4]).stichworte, _stichwort(3, 'Kiosk', 'Lebensmittel')],
        buchungen: [
          _buchung(40, visa, tag(2026, 5, 20), -77, _ausgabe,
              kategorie: 'Lebensmittel', text: 'Supermarkt'),
        ],
        zeilen: lage.zeilen,
      );
      final alle = _einordnen(mitUmsatz);
      expect(alle[8]!.halt, Halt.gleicherUmsatz);
      final o = offeneUebertraege(mitUmsatz, alle);
      expect((o.eintraege, o.zeilen), (1, 2));
      expect(o.zeilenJeKonto, {giro: 1, tagesgeld: 1});
    });

    test('nur ein Konto mit Anfangsstand: keine Einträge, die Zeilen zählen weiter', () {
      final ohneAnfang = _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, mitAnfang: false);
      final lage = _lage(
        konten: [_giro, ohneAnfang],
        zeilen: _sparplan([4]).zeilen,
      );
      final alle = _einordnen(lage);
      expect(alle[1]!.halt, Halt.moeglich);
      final o = offeneUebertraege(lage, alle);
      expect((o.eintraege, o.zeilen), (0, 2));
      expect(o.zeilenJeKonto, {giro: 1, tagesgeld: 1});
    });
  });

  group('Verbinden mit einer Bewegung', () {
    const text = 'DAUERAUFTRAG BONUSSPAREN VERTRAG 1234-5678';

    /// Gutschrift auf dem Tagesgeld am 09.05. ohne Gegenbuchung, die Giro-
    /// Ausgabe „Bonussparen“ eine Woche davor; [stichworte] wie angegeben,
    /// [konten] und der Text der Ausgabe [ausgabetext] auf Wunsch anders.
    Uebertragslage bonussparen(List<Stichwortkern> stichworte,
            {List<Kontoangabe>? konten, String ausgabetext = text}) =>
        _lage(
          konten: konten,
          stichworte: stichworte,
          buchungen: [
            _buchung(30, tagesgeld, tag(2026, 5, 9), 150, _zugang,
                kategorie: _umbuchung, gegenkonto: giro, text: 'Gutschrift'),
            _buchung(31, giro, tag(2026, 5, 2), -150, _ausgabe,
                kategorie: _sparen, text: ausgabetext),
          ],
          zahlungen: [_zahlung(50, giro, tag(2026, 5, 2), 150, 'Bausparvertrag')],
          vertraege: {
            'Bausparvertrag': (name: 'Bausparvertrag', kategorie: _sparen, zielkontoId: null),
          },
        );

    test('Sparrate an einer Ausgabe: nur das Gegenkonto, neues Stichwort vorgewählt', () {
      final lage = bonussparen([_stichwort(1, 'BONUSSPAREN', _sparen)]);
      final alle = _einordnen(lage);
      expect(verbindenWirkung(lage, 30, buchungN(31), sparrate: true),
          [_aenderung(buchungN(31), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)]);
      final k = verbindenKaestchen(lage, alle, 30, buchungN(31), sparrate: true)!;
      expect((k.art, k.vorgewaehlt, k.grund), (Kaestchenart.neuesStichwortAbgang, true, null));
      expect((k.genanntesKonto, k.kategorie, k.anzeigetext), (tagesgeld, _sparen, text));
      final st = k.stichwort!;
      expect((st.ersetztId, st.vorId, st.stichwort), (null, 1, maskiert(text)));
      expect((st.kategorie, st.ziel, st.gegenkontoId, st.nurText, st.keinUebertrag),
          (_sparen, Importziel.haushaltsbuch, tagesgeld, true, false));
    });

    test('Sparrate auf ein später geschlossenes Konto: kein Kästchen', () {
      final lage = bonussparen([_stichwort(1, 'BONUSSPAREN', _sparen)], konten: [
        _giro,
        _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, geschlossen: tag(2026, 5, 31)),
        _visa,
        _haushalt,
        _giroZwei,
      ]);
      expect(verbindenWirkung(lage, 30, buchungN(31), sparrate: true),
          [_aenderung(buchungN(31), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)]);
      expect(verbindenKaestchen(lage, _einordnen(lage), 30, buchungN(31), sparrate: true), isNull);
    });

    test('Sparrate an einer Ausgabe ohne eigenen Text: kein Kästchen', () {
      final lage = bonussparen(const [], ausgabetext: _sparen);
      expect(verbindenWirkung(lage, 30, buchungN(31), sparrate: true),
          [_aenderung(buchungN(31), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)]);
      expect(verbindenKaestchen(lage, _einordnen(lage), 30, buchungN(31), sparrate: true), isNull);
    });

    test('im Folgemonat sagt das Stichwort es schon: kein Kästchen', () {
      final lage = bonussparen([_stichwort(1, 'BONUSSPAREN', _sparen, gegenkonto: tagesgeld)]);
      expect(verbindenKaestchen(lage, _einordnen(lage), 30, buchungN(31), sparrate: true), isNull);
    });

    test('Umschichten an einer Ausgabe stellt sie um; das Kästchen kommt vom Umstellen', () {
      final lage = bonussparen([_stichwort(1, 'BONUSSPAREN', _sparen)]);
      expect(verbindenWirkung(lage, 30, buchungN(31), sparrate: false), [
        _aenderung(buchungN(31), Aenderungsart.umstellen,
            typ: _abgang, kategorie: _umbuchung, gegenkonto: tagesgeld, vorherSchreiben: true),
      ]);
      expect(verbindenKaestchen(lage, _einordnen(lage), 30, buchungN(31), sparrate: false),
          isNull);
    });

    test('eine Zahlung: umschichten wird Umbuchung, Sparrate merkt das Zielkonto', () {
      final lage = bonussparen(const []);
      final alle = _einordnen(lage);
      expect(verbindenWirkung(lage, 30, zahlungN(50), sparrate: false), [
        _aenderung(zahlungN(50), Aenderungsart.zahlungZuUmbuchung,
            typ: _abgang, kategorie: _umbuchung, gegenkonto: tagesgeld),
      ]);
      expect(verbindenKaestchen(lage, alle, 30, zahlungN(50), sparrate: false), isNull);
      expect(verbindenWirkung(lage, 30, zahlungN(50), sparrate: true), isEmpty);
      final k = verbindenKaestchen(lage, alle, 30, zahlungN(50), sparrate: true)!;
      expect((k.art, k.vorgewaehlt, k.genanntesKonto, k.anzeigetext),
          (Kaestchenart.vertragMerktZielkonto, true, tagesgeld, 'Bausparvertrag'));
      expect(k.vertrag, (vertrag: 'Bausparvertrag', zielkontoId: tagesgeld));
    });

    test('Kartenausgleich nach elf Tagen mit einer Ausgabe und mit einer Gutschrift', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'VISA Abrechnung', 'Freizeit & Urlaub')],
        buchungen: [
          _buchung(40, visa, tag(2026, 3, 13), 540, _zugang,
              kategorie: _umbuchung, gegenkonto: giro, text: 'Ausgleich Kartenkonto'),
          _buchung(41, giro, tag(2026, 3, 2), -540, _ausgabe,
              kategorie: 'Freizeit & Urlaub', text: 'VISA Abrechnung 03'),
          _buchung(42, giro, tag(2026, 4, 2), -610, _abgang,
              kategorie: _umbuchung, gegenkonto: visa, text: 'VISA Abrechnung 04'),
          _buchung(43, visa, tag(2026, 4, 13), 610, 'Einnahme',
              kategorie: 'Sonstige Einnahmen', text: 'Ausgleich Kartenkonto Danke'),
        ],
      );
      final alle = _einordnen(lage);
      expect(verbindenWirkung(lage, 40, buchungN(41), sparrate: false), [
        _aenderung(buchungN(41), Aenderungsart.umstellen,
            typ: _abgang, kategorie: _umbuchung, gegenkonto: visa, vorherSchreiben: true),
      ]);
      expect(verbindenKaestchen(lage, alle, 40, buchungN(41), sparrate: false), isNull);
      expect(verbindenWirkung(lage, 42, buchungN(43), sparrate: false), [
        _aenderung(buchungN(43), Aenderungsart.umstellen,
            typ: _zugang, kategorie: _umbuchung, gegenkonto: giro, vorherSchreiben: true),
      ]);
      final k = verbindenKaestchen(lage, alle, 42, buchungN(43), sparrate: false)!;
      expect((k.art, k.genanntesKonto, k.kategorie),
          (Kaestchenart.neuesStichwortZugang, giro, _umbuchung));
      expect(k.stichwort!.stichwort, 'Ausgleich Kartenkonto Danke');
    });

    test('schon eine Umbuchung: nur das Gegenkonto', () {
      final lage = _lage(buchungen: [
        _buchung(60, tagesgeld, tag(2026, 2, 10), -80, _abgang,
            kategorie: _umbuchung, gegenkonto: giro, text: 'Entnahme'),
        _buchung(61, giro, tag(2026, 2, 12), 80, _zugang,
            kategorie: _umbuchung, text: 'Uebertrag vom Tagesgeld'),
        _buchung(62, giro, tag(2026, 2, 3), -80, _abgang,
            kategorie: _umbuchung, text: 'Uebertrag zum Tagesgeld'),
      ]);
      expect(verbindenWirkung(lage, 60, buchungN(61), sparrate: false),
          [_aenderung(buchungN(61), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)]);
      expect(verbindenWirkung(lage, 60, buchungN(62), sparrate: false),
          [_aenderung(buchungN(62), Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)]);
      final k = verbindenKaestchen(lage, _einordnen(lage), 60, buchungN(62), sparrate: false)!;
      expect((k.art, k.kategorie, k.genanntesKonto, k.stichwort!.vorId),
          (Kaestchenart.neuesStichwortAbgang, _umbuchung, tagesgeld, null));
    });
  });
}
