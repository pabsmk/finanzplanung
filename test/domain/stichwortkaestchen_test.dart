import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

const giro = 1, tagesgeld = 2, visa = 3, haushalt = 4, giroTom = 5, bauspar = 6;

final _mappe = Finanzmappe.laden();

Kontoangabe _konto(int id, String name, String art,
        {bool bestand = false,
        bool hauptkonto = false,
        bool mitAnfang = true,
        DateTime? anfang,
        DateTime? geschlossen}) =>
    (
      id: id,
      bestand: bestand,
      name: name,
      art: art,
      hatAnfangsstand: mitAnfang,
      anfangsstandAm: mitAnfang ? anfang ?? tag(2026, 1, 1) : null,
      geschlossenAm: geschlossen,
      hauptkonto: hauptkonto,
      position: id,
    );

final _giro = _konto(giro, 'Giro', kontoartGirokonto, bestand: true, hauptkonto: true);
final _tagesgeld = _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld);
final _visa = _konto(visa, 'Visa', kontoartKreditkarte);
final _haushalt = _konto(haushalt, 'Gemeinschaftskonto', kontoartGemeinschaftskonto);
final _giroTom = _konto(giroTom, 'Giro Tom', kontoartGirokonto);
final _bauspar = _konto(bauspar, 'Bauspar', kontoartTagesgeld);

/// Die Lage mit Giro als Hauptkonto, Tagesgeld und Visa (alle ab 01.01.2026),
/// ohne Angabe von [konten]; Stichtag 30.06.2026, Kategorien der Finanzmappe.
Uebertragslage _lage({
  List<Kontoangabe>? konten,
  List<Stichwortkern> stichworte = const [],
  Map<String, Vertragskern> vertraege = const {},
  List<Buchungskern> buchungen = const [],
  List<Zahlungskern> zahlungen = const [],
  List<Zeilenkern> zeilen = const [],
}) =>
    Uebertragslage(
      konten: konten ?? [_giro, _tagesgeld, _visa],
      stichworte: [...stichworte]..sort((a, b) =>
          a.position != b.position ? a.position - b.position : a.id - b.id),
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
      abgeschlosseneJahre: const {},
    );

Stichwortkern _stichwort(int id, String stichwort, String kategorie,
        {int? position,
        Importziel ziel = Importziel.haushaltsbuch,
        String? vertrag,
        int? gegenkonto,
        bool nurText = false,
        bool kredit = false}) =>
    (
      id: id,
      position: position ?? id,
      stichwort: stichwort,
      kategorie: kategorie,
      ziel: ziel,
      vertrag: vertrag,
      kredit: kredit,
      gegenkontoId: gegenkonto,
      nurText: nurText,
      keinUebertrag: false,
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
      vorzeichen: kontovorzeichen(typ),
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

Knoten zeileN(int id) => (art: Knotenart.zeile, id: id);
Knoten buchungN(int id) => (art: Knotenart.buchung, id: id);

/// Die Regel für Importzeilen wie im Kontoimport, mit den Verträgen der Lage.
Grundregel Function(Zeilenkern, Stichwortkern?, bool) _regel(Uebertragslage lage) {
  final stichworte = {
    for (final s in lage.stichworte)
      s.id: StichwortZeile(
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
      ),
  };
  final ziele = [
    for (final v in lage.vertraege.values) Zahlungsziel(name: v.name, kredit: false),
  ];
  return (zeile, s, bereitsErfasst) {
    final umsatz = Umsatz(
      buchungstag: zeile.datum,
      text: zeile.text,
      betrag: zeile.betrag,
      kategorieManuell: zeile.kategorieManuell,
    );
    final stichwort = s == null ? null : stichworte[s.id];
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
      ziele: ziele,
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

Map<int, Zuordnung> _einordnen(Uebertragslage lage) =>
    einordnen(lage, genauErfasst: const {}, grundregel: _regel(lage));

Stichwortaenderung _aenderung(String stichwort, String kategorie,
        {int? ersetztId,
        int? vorId,
        Importziel ziel = Importziel.haushaltsbuch,
        String? vertrag,
        int? gegenkonto,
        bool nurText = true,
        bool keinUebertrag = false,
        int? zuordnungVon}) =>
    (
      ersetztId: ersetztId,
      vorId: vorId,
      stichwort: stichwort,
      kategorie: kategorie,
      ziel: ziel,
      vertrag: vertrag,
      gegenkontoId: gegenkonto,
      nurText: nurText,
      keinUebertrag: keinUebertrag,
      zuordnungVonId: zuordnungVon,
    );

/// Grund eines Kästchens als vergleichbarer Wert.
Object? _grund(Kaestchengrund? g) => switch (g) {
      null => null,
      GrundAndersGebucht(:final treffer, :final weitere) => ('andersGebucht', treffer, weitere),
      GrundAbbuchungenVomKontoSelbst(:final anzahl, :final konto) => (
          'abbuchungenVomKontoSelbst',
          anzahl,
          konto
        ),
      GrundEingangAufBisherigemKonto(:final tag, :final fuerVertrag) => (
          'eingangAufBisherigemKonto',
          tag,
          fuerVertrag
        ),
    };

const _ausgabe = 'Ausgabe';
const _abgang = 'Umbuchung (Abgang)';
const _zugang = 'Umbuchung (Zugang)';
const _umbuchung = 'Umbuchung';
const _sparen = 'Sparen & Vorsorge';

const umschichten = Uebertragsziel.umschichten;
const sparrate = Uebertragsziel.sparrate;

/// Haushaltsgeld vom Giro aufs Gemeinschaftskonto: April schon umgebucht,
/// [ausgaben] sind die Tage, an denen eine Abbuchung noch Ausgabe Lebensmittel
/// ist (ids ab 11); die offene Gutschrift des Monats [monat] ist Zeile 30.
Uebertragslage _haushaltsgeld(int monat, List<DateTime> ausgaben,
        {List<Zeilenkern> weitere = const []}) =>
    _lage(
      konten: [_giro, _haushalt],
      stichworte: [
        _stichwort(1, 'Haushaltsgeld', 'Lebensmittel', position: 2),
        _stichwort(2, 'Jana Haushaltsgeld', _umbuchung,
            position: 1, gegenkonto: giro, nurText: true),
      ],
      buchungen: [
        _buchung(10, giro, tag(2026, 4, 1), -400, _abgang,
            kategorie: _umbuchung, gegenkonto: haushalt, text: 'Haushaltsgeld Gemeinschaftskonto'),
        for (final (i, d) in ausgaben.indexed)
          _buchung(11 + i, giro, d, -400, _ausgabe,
              kategorie: 'Lebensmittel', text: 'Haushaltsgeld Gemeinschaftskonto'),
      ],
      zeilen: [
        _zeile(30, haushalt, tag(2026, monat, 2), 400, 'Jana Haushaltsgeld'),
        ...weitere,
      ],
    );

void main() {
  group('Kästchen am Gruppenende', () {
    test('ein vorgewähltes erstes Angebot übernimmt Vorwahl und Grund der Gruppe', () {
      const treffer = (art: Knotenart.buchung, id: 12);
      const erstes = Kaestchenangebot(
        art: Kaestchenart.neuesStichwortAbgang,
        vorgewaehlt: true,
        stichwort: (
          ersetztId: null,
          vorId: 1,
          stichwort: 'Dauerauftrag Sparplan 4',
          kategorie: _sparen,
          ziel: Importziel.haushaltsbuch,
          vertrag: null,
          gegenkontoId: tagesgeld,
          nurText: true,
          keinUebertrag: false,
          zuordnungVonId: null,
        ),
        anzeigetext: 'Dauerauftrag Sparplan 4',
        genanntesKonto: tagesgeld,
        kategorie: _sparen,
      );
      final k = mitGruppe((
        erstes: erstes,
        ziel: sparrate,
        eintraege: const [1, 3],
        vorgewaehlt: false,
        grund: const GrundAndersGebucht(treffer: treffer, weitere: 0),
      ));
      expect(k.vorgewaehlt, isFalse);
      expect(_grund(k.grund), ('andersGebucht', treffer, 0));
      expect((k.art, k.stichwort, k.vertrag, k.anzeigetext, k.genanntesKonto, k.kategorie), (
        erstes.art,
        erstes.stichwort,
        erstes.vertrag,
        erstes.anzeigetext,
        erstes.genanntesKonto,
        erstes.kategorie,
      ));
    });

    test('ein leeres erstes Angebot mit Grund wird in einer vorgewählten Gruppe vorgewählt', () {
      const erstes = Kaestchenangebot(
        art: Kaestchenart.vertragMerktZielkonto,
        vorgewaehlt: false,
        grund: GrundAbbuchungenVomKontoSelbst(anzahl: 2, konto: tagesgeld),
        vertrag: (vertrag: 'Sparplan Tagesgeld', zielkontoId: tagesgeld),
        anzeigetext: 'Sparplan Tagesgeld',
        genanntesKonto: tagesgeld,
      );
      final k = mitGruppe(
          (erstes: erstes, ziel: sparrate, eintraege: const [1], vorgewaehlt: true, grund: null));
      expect((k.vorgewaehlt, k.grund), (true, null));
      expect((k.art, k.vertrag, k.stichwort), (erstes.art, erstes.vertrag, null));
    });
  });

  group('Stichwort aus dem Banktext', () {
    test('Referenz und Datum im Text: der ganze Text, feste Wörter ohne Datum', () {
      const text = 'EREF+20260403SP SVWZ+Sparplan Tagesgeld';
      final lage = _lage(zeilen: [_zeile(1, giro, tag(2026, 4, 3), -150, ' $text ')]);
      final k = kaestchenSparrateHandwahl(lage, _einordnen(lage), 1,
          kategorie: _sparen, gegenkonto: tagesgeld)!;
      expect(k.stichwort, _aenderung(text, _sparen, gegenkonto: tagesgeld));
      expect(festeWoerter(k.stichwort!.stichwort), ['svwz+sparplan', 'tagesgeld']);
      expect((k.anzeigetext, k.vorgewaehlt), (text, true));
    });

    test('Platzhalterzeichen im Text werden maskiert, der Anzeigetext bleibt', () {
      final lage = _lage(zeilen: [_zeile(1, giro, tag(2026, 4, 3), -20, 'Abo *Premium* ~?')]);
      final k = kaestchenSparrateHandwahl(lage, _einordnen(lage), 1,
          kategorie: _sparen, gegenkonto: tagesgeld)!;
      expect(k.stichwort!.stichwort, 'Abo ~*Premium~* ~~~?');
      expect(k.anzeigetext, 'Abo *Premium* ~?');
    });

    test('ohne feste Wörter, ohne Text oder mit geschlossenem Konto kein Kästchen', () {
      final lage = _lage(
        konten: [
          _giro,
          _tagesgeld,
          _konto(visa, 'Altes Tagesgeld', kontoartTagesgeld, geschlossen: tag(2026, 3, 31)),
        ],
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -150, '03.04.2026 4711'),
          _zeile(2, giro, tag(2026, 4, 3), -150, '   '),
          _zeile(3, giro, tag(2026, 4, 3), -150, 'Sparrate April'),
          _zeile(4, tagesgeld, tag(2026, 4, 4), 150, 'Gutschrift'),
        ],
      );
      final alle = _einordnen(lage);
      for (final id in [1, 2]) {
        expect(
            kaestchenSparrateHandwahl(lage, alle, id, kategorie: _sparen, gegenkonto: tagesgeld),
            isNull);
      }
      expect(kaestchenSparrateHandwahl(lage, alle, 3, kategorie: _sparen, gegenkonto: visa),
          isNull);
      expect(kaestchenSparrateHandwahl(lage, alle, 3, kategorie: _sparen, gegenkonto: tagesgeld),
          isNotNull);
      expect(kaestchenAbgang(lage, alle, zeileN(1), zeileN(4), umschichten), isNull);
      expect(kaestchenAbgang(lage, alle, zeileN(3), zeileN(4), umschichten), isNotNull);
    });
  });

  group('Einfügestelle', () {
    final sparplan = _stichwort(1, 'Sparplan', _sparen);

    test('neues Stichwort vor S; ohne S an Position 1', () {
      final lage = _lage(
        stichworte: [sparplan],
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 3), -300, _ausgabe,
              kategorie: _sparen, text: 'Dauerauftrag Sparplan 4'),
        ],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan')],
      );
      final k = kaestchenAbgang(lage, _einordnen(lage), buchungN(10), zeileN(20), sparrate)!;
      expect(k.stichwort,
          _aenderung('Dauerauftrag Sparplan 4', _sparen, vorId: 1, gegenkonto: tagesgeld));
      expect(einfuegestelle(lage.stichworte, k.stichwort!, sparplan), isNull);

      final ohne = _lage(zeilen: [_zeile(1, giro, tag(2026, 4, 3), -250, 'Dauerauftrag')]);
      final k2 = kaestchenSparrateHandwahl(ohne, _einordnen(ohne), 1,
          kategorie: _sparen, gegenkonto: tagesgeld)!;
      expect((k2.stichwort!.vorId, k2.stichwort!.ersetztId), (null, null));
    });

    test('ein Stichwort mit gleichem Text wird ersetzt, auch hinter S', () {
      final gleich = _stichwort(2, 'dauerauftrag sparplan 4 ', 'Sonstiges', position: 5);
      final neu = _aenderung('Dauerauftrag Sparplan 4', _sparen, vorId: 1);
      expect(einfuegestelle([sparplan, gleich], neu, sparplan), 2);

      final lage = _lage(
        stichworte: [sparplan, gleich],
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 3), -300, _ausgabe,
              kategorie: _sparen, text: 'Dauerauftrag Sparplan 4'),
        ],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan')],
      );
      final k = kaestchenAbgang(lage, _einordnen(lage), buchungN(10), zeileN(20), sparrate)!;
      expect((k.stichwort!.ersetztId, k.stichwort!.vorId), (2, 1));
    });

    test('zwei Stichwörter, die nur ihren Text treffen, gleichen sich bis auf Wechselndes', () {
      final alt = _stichwort(3, 'Dauerauftrag Sparplan 3', _sparen, nurText: true);
      final teilwort = _stichwort(4, 'Dauerauftrag Sparplan 3', _sparen, position: 3);
      final neu = _aenderung('Dauerauftrag Sparplan 4', _sparen, vorId: 1);
      expect(einfuegestelle([sparplan, alt], neu, sparplan), 3);
      expect(einfuegestelle([sparplan, teilwort], neu, sparplan), isNull);
      expect(
          einfuegestelle([sparplan, alt], _aenderung('Dauerauftrag Sparplan 4', _sparen,
              nurText: false), sparplan),
          isNull);
    });
  });

  group('Was das Stichwort anders träfe', () {
    test('Mai: es träfe die gebuchte Juni-Ausgabe; die Abgangsseite selbst zählt nicht', () {
      final lage = _haushaltsgeld(5, [tag(2026, 5, 1), tag(2026, 6, 1)]);
      final alle = _einordnen(lage);
      final k = kaestchenAbgang(lage, alle, buchungN(11), zeileN(30), umschichten)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.neuesStichwortAbgang, false));
      expect(_grund(k.grund), ('andersGebucht', buchungN(12), 0));
      expect(kaestchensatz(k, angehakt: false), Kaestchensatz.andersGebucht);
    });

    test('Juni: nichts anders Gebuchtes mehr, vorgewählt vor dem allgemeinen Stichwort', () {
      final lage = _haushaltsgeld(6, [tag(2026, 6, 1)]);
      final k = kaestchenAbgang(lage, _einordnen(lage), buchungN(11), zeileN(30), umschichten)!;
      expect((k.vorgewaehlt, k.grund), (true, null));
      expect(
          k.stichwort,
          _aenderung('Haushaltsgeld Gemeinschaftskonto', _umbuchung,
              vorId: 1, gegenkonto: haushalt));
      expect((k.genanntesKonto, k.kategorie), (haushalt, _umbuchung));
    });

    test('Zahl der weiteren Treffer, nach Tag geordnet', () {
      final probe = _aenderung('Haushaltsgeld Gemeinschaftskonto', _umbuchung,
          vorId: 1, gegenkonto: haushalt);
      List<Knoten> treffer(List<DateTime> ausgaben, {List<Zeilenkern> weitere = const []}) {
        final lage = _haushaltsgeld(5, ausgaben, weitere: weitere);
        return traefeAnders(lage, _einordnen(lage), probe, Pruefart.abgang,
            ausgenommen: {buchungN(11), zeileN(30)},
            gegenkonto: haushalt,
            kontoAb: giro,
            kategorie: _umbuchung);
      }

      expect(treffer([tag(2026, 5, 1), tag(2026, 6, 1)]), [buchungN(12)]);
      expect(treffer([tag(2026, 5, 1), tag(2026, 6, 20), tag(2026, 6, 1)]),
          [buchungN(13), buchungN(12)]);
      expect(
          treffer([tag(2026, 5, 1), tag(2026, 6, 20), tag(2026, 6, 1)], weitere: [
            _zeile(31, giro, tag(2026, 6, 10), -400, 'Haushaltsgeld Gemeinschaftskonto'),
          ]),
          [buchungN(13), zeileN(31), buchungN(12)]);
      // Vor dem Anfang des genannten Kontos zählt nichts.
      final lage = _haushaltsgeld(5, [tag(2026, 5, 1), tag(2026, 6, 1)]);
      expect(
          traefeAnders(lage, _einordnen(lage), probe, Pruefart.abgang,
              ausgenommen: {buchungN(11), zeileN(30)},
              gegenkonto: haushalt,
              kontoAb: giro,
              grenzeVor: tag(2026, 7, 1)),
          isEmpty);
    });

    test('Zugang, nie als Übertrag und Zahlung: was jeweils gleich eingeordnet ist', () {
      final lage = _lage(
        konten: [_giro, _haushalt],
        stichworte: [_stichwort(1, 'Bonus', 'Sonstiges')],
        buchungen: [
          _buchung(10, haushalt, tag(2026, 4, 2), 5, 'Einnahme',
              kategorie: 'Sonstiges', text: 'Bonus Stadtwerke'),
          _buchung(11, haushalt, tag(2026, 5, 2), 5, _zugang,
              kategorie: _umbuchung, gegenkonto: giro, text: 'Bonus Stadtwerke'),
          _buchung(12, haushalt, tag(2026, 6, 2), 5, _zugang,
              kategorie: _umbuchung, text: 'Bonus Stadtwerke'),
        ],
      );
      final alle = _einordnen(lage);
      final probe = _aenderung('Bonus Stadtwerke', _umbuchung, gegenkonto: giro);
      expect(
          traefeAnders(lage, alle, probe, Pruefart.zugang, ausgenommen: {}, gegenkonto: giro),
          [buchungN(10)]);
      final nie = _aenderung('Bonus Stadtwerke', 'Sonstiges', keinUebertrag: true);
      expect(traefeAnders(lage, alle, nie, Pruefart.nieUebertrag, ausgenommen: {}),
          [buchungN(11), buchungN(12)]);
      expect(traefeAnders(lage, alle, nie, Pruefart.nieUebertragZahlung, ausgenommen: {}),
          [buchungN(10), buchungN(11), buchungN(12)]);
    });
  });

  group('Kästchen der Abgangsseite', () {
    test('Sparrate an einem Vertragsstichwort: der Vertrag merkt sich das Sparkonto', () {
      Uebertragslage lage({int? zielkonto, bool mitAnfang = true}) => _lage(
            konten: [
              _giro,
              _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, mitAnfang: mitAnfang),
            ],
            stichworte: [
              _stichwort(1, 'Sparplan Tagesgeld', _sparen,
                  ziel: Importziel.zahlungen, vertrag: 'Sparplan Tagesgeld'),
            ],
            vertraege: {
              'Sparplan Tagesgeld':
                  (name: 'Sparplan Tagesgeld', kategorie: _sparen, zielkontoId: zielkonto),
            },
            zeilen: [
              _zeile(1, giro, tag(2026, 1, 3), -300, 'Sparplan Tagesgeld'),
              _zeile(2, tagesgeld, tag(2026, 1, 4), 300, 'Gutschrift'),
            ],
          );
      final l = lage();
      final k = kaestchenAbgang(l, _einordnen(l), zeileN(1), zeileN(2), sparrate)!;
      expect((k.art, k.vorgewaehlt, k.stichwort), (Kaestchenart.vertragMerktZielkonto, true, null));
      expect(k.vertrag, (vertrag: 'Sparplan Tagesgeld', zielkontoId: tagesgeld));
      expect(kaestchensatz(k, angehakt: true), Kaestchensatz.wirkungAenderung);
      final schon = lage(zielkonto: tagesgeld);
      expect(kaestchenAbgang(schon, _einordnen(schon), zeileN(1), zeileN(2), sparrate), isNull);
      final ohneAnfang = lage(mitAnfang: false);
      expect(
          kaestchenAbgang(ohneAnfang, _einordnen(ohneAnfang), zeileN(1), zeileN(2), sparrate),
          isNull);
    });

    test('Sparrate an gebuchter Ausgabe: neues Stichwort mit Kategorie und Sparkonto', () {
      Uebertragslage lage({int? gegenkonto}) => _lage(
            stichworte: [_stichwort(1, 'Sparplan', _sparen, gegenkonto: gegenkonto)],
            buchungen: [
              _buchung(10, giro, tag(2026, 4, 3), -300, _ausgabe,
                  kategorie: _sparen, text: 'Dauerauftrag Sparplan'),
            ],
            zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan von Giro')],
          );
      final l = lage();
      final alle = _einordnen(l);
      final k = kaestchenAbgang(l, alle, buchungN(10), zeileN(20), sparrate)!;
      expect((k.art, k.vorgewaehlt, k.kategorie, k.genanntesKonto),
          (Kaestchenart.neuesStichwortAbgang, true, _sparen, tagesgeld));
      expect(k.stichwort,
          _aenderung('Dauerauftrag Sparplan', _sparen, vorId: 1, gegenkonto: tagesgeld));
      expect(kaestchensatz(k, angehakt: false), Kaestchensatz.wirkungNeuesStichwort);
      final u = kaestchenAbgang(l, alle, buchungN(10), zeileN(20), umschichten)!;
      expect(u.stichwort!.kategorie, _umbuchung);
      // S sagt die Sparrate schon: kein Kästchen.
      final schon = lage(gegenkonto: tagesgeld);
      expect(kaestchenAbgang(schon, _einordnen(schon), buchungN(10), zeileN(20), sparrate),
          isNull);
    });

    test('Text genau S: S wird umgeschrieben, leer bei Abbuchungen vom Sparkonto selbst', () {
      Uebertragslage lage({bool abbuchungVomSparkonto = false}) => _lage(
            stichworte: [_stichwort(1, 'Tagesgeld', _sparen)],
            zeilen: [
              _zeile(1, giro, tag(2026, 6, 3), -500, 'Tagesgeld'),
              _zeile(2, tagesgeld, tag(2026, 6, 4), 500, 'Gutschrift'),
              if (abbuchungVomSparkonto) _zeile(3, tagesgeld, tag(2026, 6, 20), -100, 'Tagesgeld'),
            ],
          );
      final l = lage(abbuchungVomSparkonto: true);
      final alle = _einordnen(l);
      final k = kaestchenAbgang(l, alle, zeileN(1), zeileN(2), umschichten)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.stichwortWirdUmbuchung, false));
      expect(_grund(k.grund), ('abbuchungenVomKontoSelbst', 1, tagesgeld));
      expect(kaestchensatz(k, angehakt: false), Kaestchensatz.abbuchungenVomKontoSelbst);
      expect(
          k.stichwort,
          _aenderung('Tagesgeld', _umbuchung,
              ersetztId: 1, gegenkonto: tagesgeld, nurText: false));

      final frei = lage();
      final s = kaestchenAbgang(frei, _einordnen(frei), zeileN(1), zeileN(2), sparrate)!;
      expect((s.art, s.vorgewaehlt), (Kaestchenart.stichwortMerktKontoAbgang, true));
      expect(s.stichwort,
          _aenderung('Tagesgeld', _sparen, ersetztId: 1, gegenkonto: tagesgeld, nurText: false));
    });
  });

  group('Kästchen der Zugangsseite', () {
    test('Handwahl Umbuchung: neues Stichwort vor S, das das eigene Konto nennt', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld)],
        zeilen: [_zeile(20, tagesgeld, tag(2026, 4, 4), 300, 'Gutschrift Sparplan von Giro')],
      );
      final alle = _einordnen(lage);
      final k = kaestchenZugang(lage, alle,
          zu: zeileN(20), gegenkonto: giro, anlass: Kaestchenanlass.handwahl)!;
      expect((k.art, k.vorgewaehlt, k.genanntesKonto),
          (Kaestchenart.neuesStichwortZugang, true, giro));
      expect(k.stichwort,
          _aenderung('Gutschrift Sparplan von Giro', _umbuchung, vorId: 1, gegenkonto: giro));
      // Das eigene Konto als Gegenkonto, ein geschlossenes Konto: kein Kästchen.
      expect(
          kaestchenZugang(lage, alle,
              zu: zeileN(20), gegenkonto: tagesgeld, anlass: Kaestchenanlass.handwahl),
          isNull);
    });

    test('Vertragsstichwort auf einem Konto, das kein Sparkonto ist: neues Stichwort', () {
      final lage = _lage(
        konten: [_giro, _haushalt, _giroTom],
        stichworte: [
          _stichwort(1, 'Miete', 'Wohnen', ziel: Importziel.zahlungen, vertrag: 'Garage'),
        ],
        vertraege: {'Garage': (name: 'Garage', kategorie: 'Wohnen', zielkontoId: null)},
        zeilen: [_zeile(20, haushalt, tag(2026, 4, 2), 60, 'Miete Stellplatz Tom')],
      );
      final k = kaestchenZugang(lage, _einordnen(lage),
          zu: zeileN(20), gegenkonto: giroTom, anlass: Kaestchenanlass.handwahl)!;
      expect(k.stichwort,
          _aenderung('Miete Stellplatz Tom', _umbuchung, vorId: 1, gegenkonto: giroTom));
      expect(k.vorgewaehlt, isTrue);
    });

    test('Wahl am Paar: nur, wo der Zugang sich das Konto merken muss', () {
      Uebertragslage lage(String gutschrift) => _lage(
            stichworte: [_stichwort(1, 'Sparplan', _sparen)],
            zeilen: [
              _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
              _zeile(2, tagesgeld, tag(2026, 4, 4), 300, gutschrift),
            ],
          );
      // Die Gutschrift trifft „Sparplan“: kein Zugangs-Kästchen.
      final mitS = lage('Gutschrift Sparplan');
      final alleMitS = _einordnen(mitS);
      expect(alleMitS[1]!.zuteilung!.eindeutig, isTrue);
      expect(
          kaestchenZugang(mitS, alleMitS,
              zu: zeileN(2),
              gegenkonto: giro,
              anlass: Kaestchenanlass.paarwahl,
              ab: zeileN(1)),
          isNull);
      // Ohne Stichwort am Zugang: das Kästchen an Position 1.
      final ohneS = lage('Gutschrift Giro');
      final k = kaestchenZugang(ohneS, _einordnen(ohneS),
          zu: zeileN(2), gegenkonto: giro, anlass: Kaestchenanlass.paarwahl, ab: zeileN(1))!;
      expect(k.stichwort, _aenderung('Gutschrift Giro', _umbuchung, gegenkonto: giro));
      // Ohne die Abgangsseite gilt die zugeteilte: dasselbe Ergebnis.
      expect(
          kaestchenZugang(mitS, alleMitS,
              zu: zeileN(2), gegenkonto: giro, anlass: Kaestchenanlass.paarwahl),
          isNull);
      final ohneAb = kaestchenZugang(ohneS, _einordnen(ohneS),
          zu: zeileN(2), gegenkonto: giro, anlass: Kaestchenanlass.paarwahl)!;
      expect(ohneAb.stichwort, k.stichwort);
      expect(ohneAb.vorgewaehlt, k.vorgewaehlt);
    });

    test('Wahl am Paar mit einem anderen als dem zugeteilten Kandidaten: Kästchen', () {
      final lage = _lage(
        stichworte: [
          _stichwort(1, 'Umbuchung von Giro', _umbuchung, gegenkonto: giro),
          _stichwort(2, 'Dauerauftrag Sparplan', _sparen,
              ziel: Importziel.zahlungen, vertrag: 'Sparplan'),
        ],
        vertraege: {'Sparplan': (name: 'Sparplan', kategorie: _sparen, zielkontoId: null)},
        zeilen: [
          _zeile(1, giro, tag(2026, 4, 3), -300, 'Dauerauftrag Sparplan'),
          _zeile(2, tagesgeld, tag(2026, 4, 4), 300, 'Umbuchung von Giro Sparplan April'),
          _zeile(3, visa, tag(2026, 4, 8), -300, 'Kartenkonto'),
        ],
      );
      final alle = _einordnen(lage);
      final z = alle[2]!;
      expect(z.halt, Halt.moeglich);
      expect(z.zuteilung!.kandidat, zeileN(1));
      expect(z.zuteilung!.eindeutig, isTrue);
      expect(z.zuteilung!.kandidaten, [zeileN(1), zeileN(3)]);
      // Am zugeteilten Paar merkt sich der Zugang das Konto über S: kein Kästchen.
      for (final ab in [zeileN(1), null]) {
        expect(
            kaestchenZugang(lage, alle,
                zu: zeileN(2), gegenkonto: giro, anlass: Kaestchenanlass.paarwahl, ab: ab),
            isNull);
      }
      // Gewählt ist die Abbuchung auf der Visa: das Kästchen nennt die Visa,
      // mit und ohne Angabe der Abgangsseite.
      final mitAb = kaestchenZugang(lage, alle,
          zu: zeileN(2), gegenkonto: visa, anlass: Kaestchenanlass.paarwahl, ab: zeileN(3))!;
      final ohneAb = kaestchenZugang(lage, alle,
          zu: zeileN(2), gegenkonto: visa, anlass: Kaestchenanlass.paarwahl)!;
      expect(mitAb.genanntesKonto, visa);
      expect(mitAb.stichwort,
          _aenderung('Umbuchung von Giro Sparplan April', _umbuchung, vorId: 1, gegenkonto: visa));
      expect((ohneAb.stichwort, ohneAb.vorgewaehlt), (mitAb.stichwort, mitAb.vorgewaehlt));
    });

    test('derselbe Text schon als Eingang von einem anderen Konto: kein Kästchen', () {
      final lage = _lage(
        konten: [_giro, _haushalt, _giroTom],
        buchungen: [
          _buchung(10, haushalt, tag(2026, 3, 2), 400, _zugang,
              kategorie: _umbuchung, gegenkonto: giroTom, text: 'Haushaltsgeld'),
        ],
        zeilen: [_zeile(20, haushalt, tag(2026, 4, 2), 400, 'Haushaltsgeld')],
      );
      expect(
          kaestchenZugang(lage, _einordnen(lage),
              zu: zeileN(20), gegenkonto: giro, anlass: Kaestchenanlass.handwahl),
          isNull);
    });
  });

  group('Kästchen nach der Handwahl Umbuchung', () {
    test('Stichwort wechselt das Sparkonto, leer nach einem Eingang auf dem bisherigen', () {
      Uebertragslage lage({bool eingangAufBisherigem = false}) => _lage(
            konten: [_giro, _tagesgeld, _bauspar],
            stichworte: [_stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld)],
            buchungen: [
              if (eingangAufBisherigem)
                _buchung(10, tagesgeld, tag(2026, 4, 4), 300, _zugang,
                    kategorie: _umbuchung, gegenkonto: giro, text: 'Gutschrift Sparplan'),
            ],
            zeilen: [_zeile(20, bauspar, tag(2026, 5, 4), 300, 'Gutschrift Sparplan')],
          );
      final frei = lage();
      final alle = _einordnen(frei);
      expect((alle[20]!.stufenname, alle[20]!.grund), ('6', Kategoriegrund.gegenseiteUnklar));
      final k = kaestchenHandwahlUmbuchung(frei, alle, 20)!;
      expect((k.art, k.vorgewaehlt, k.genanntesKonto),
          (Kaestchenart.stichwortWechseltKonto, true, bauspar));
      expect(k.stichwort,
          _aenderung('Sparplan', _sparen, ersetztId: 1, gegenkonto: bauspar, nurText: false));

      final noch = lage(eingangAufBisherigem: true);
      final l = kaestchenHandwahlUmbuchung(noch, _einordnen(noch), 20)!;
      expect(l.vorgewaehlt, isFalse);
      expect(_grund(l.grund), ('eingangAufBisherigemKonto', tag(2026, 4, 4), false));
      expect(kaestchensatz(l, angehakt: false), Kaestchensatz.eingangAufBisherigemKonto);
    });

    test('Vertrag wechselt das Zielkonto; vorgewählt, wenn das bisherige geschlossen ist', () {
      Uebertragslage lage({DateTime? geschlossen}) => _lage(
            konten: [
              _giro,
              _konto(tagesgeld, 'Tagesgeld', kontoartTagesgeld, geschlossen: geschlossen),
              _bauspar,
            ],
            stichworte: [
              _stichwort(1, 'Sparplan', _sparen,
                  ziel: Importziel.zahlungen, vertrag: 'Sparplan'),
            ],
            vertraege: {
              'Sparplan': (name: 'Sparplan', kategorie: _sparen, zielkontoId: tagesgeld),
            },
            buchungen: [
              _buchung(10, tagesgeld, tag(2026, 4, 4), 300, _zugang,
                  kategorie: _umbuchung, gegenkonto: giro, text: 'Gutschrift Sparplan'),
            ],
            zeilen: [_zeile(20, bauspar, tag(2026, 5, 4), 300, 'Gutschrift Sparplan')],
          );
      final offen = lage();
      final alle = _einordnen(offen);
      expect((alle[20]!.stufenname, alle[20]!.grund), ('6', Kategoriegrund.gegenseiteUnklar));
      final k = kaestchenHandwahlUmbuchung(offen, alle, 20)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.vertragWechseltZielkonto, false));
      expect(k.vertrag, (vertrag: 'Sparplan', zielkontoId: bauspar));
      expect(_grund(k.grund), ('eingangAufBisherigemKonto', tag(2026, 4, 4), true));
      final zu = lage(geschlossen: tag(2026, 4, 30));
      final g = kaestchenHandwahlUmbuchung(zu, _einordnen(zu), 20)!;
      expect((g.art, g.vorgewaehlt, g.grund), (Kaestchenart.vertragWechseltZielkonto, true, null));
    });

    test('Stichwort ohne Konto merkt sich das Konto, auf einem Girokonto als Umbuchung', () {
      Uebertragslage lage(int konto) => _lage(
            konten: [_giro, _tagesgeld, _haushalt],
            stichworte: [_stichwort(1, 'Tagesgeld', _sparen)],
            zeilen: [_zeile(20, konto, tag(2026, 6, 4), 500, 'Tagesgeld')],
          );
      final aufSpar = lage(tagesgeld);
      final alle = _einordnen(aufSpar);
      expect((alle[20]!.stufenname, alle[20]!.grund), ('7', Kategoriegrund.gegenseiteUnklar));
      final k = kaestchenHandwahlUmbuchung(aufSpar, alle, 20)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.stichwortMerktKontoZugang, true));
      expect(k.stichwort,
          _aenderung('Tagesgeld', _sparen, ersetztId: 1, gegenkonto: tagesgeld, nurText: false));
      final aufHaushalt = lage(haushalt);
      final h = kaestchenHandwahlUmbuchung(aufHaushalt, _einordnen(aufHaushalt), 20);
      expect(h?.stichwort?.kategorie, _umbuchung);
    });

    test('Vertrag ohne Zielkonto merkt sich das Sparkonto', () {
      final lage = _lage(
        stichworte: [
          _stichwort(1, 'Sparplan Tagesgeld', _sparen,
              ziel: Importziel.zahlungen, vertrag: 'Sparplan Tagesgeld'),
        ],
        vertraege: {
          'Sparplan Tagesgeld': (name: 'Sparplan Tagesgeld', kategorie: _sparen, zielkontoId: null),
        },
        zeilen: [_zeile(20, tagesgeld, tag(2026, 1, 4), 300, 'Sparplan Tagesgeld')],
      );
      final alle = _einordnen(lage);
      expect((alle[20]!.stufenname, alle[20]!.grund), ('7', Kategoriegrund.gegenseiteUnklar));
      final k = kaestchenHandwahlUmbuchung(lage, alle, 20)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.vertragMerktZielkonto, true));
      expect(k.vertrag, (vertrag: 'Sparplan Tagesgeld', zielkontoId: tagesgeld));
    });
  });

  group('Kästchen „nie als Übertrag“', () {
    test('Rücklastschrift der Sparrate: neues Stichwort vor S mit gewählter Kategorie', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'Sparplan', _sparen, gegenkonto: tagesgeld)],
        zeilen: [_zeile(20, giro, tag(2026, 4, 8), 300, 'Rücklastschrift Sparplan')],
      );
      final alle = _einordnen(lage);
      expect((alle[20]!.stufenname, alle[20]!.grund), ('6', Kategoriegrund.gegenseiteUnklar));
      final k =
          kaestchenNieUebertrag(lage, alle, 20, kategorie: _sparen, nachKeinUebertrag: false)!;
      expect((k.art, k.vorgewaehlt, k.kategorie),
          (Kaestchenart.neuesStichwortNieUebertrag, true, _sparen));
      expect(k.stichwort,
          _aenderung('Rücklastschrift Sparplan', _sparen, vorId: 1, keinUebertrag: true));
      expect(
          kaestchenNieUebertrag(lage, alle, 20, kategorie: _umbuchung, nachKeinUebertrag: false),
          isNull);
    });

    test('Bonus des Versorgers mit Vertragsstichwort: Stichwort mit Ziel Haushaltsbuch', () {
      final lage = _lage(
        konten: [_giro, _haushalt],
        stichworte: [
          _stichwort(1, 'Stadtwerke', 'Wohnen', ziel: Importziel.zahlungen, vertrag: 'Stadtwerke'),
        ],
        vertraege: {'Stadtwerke': (name: 'Stadtwerke', kategorie: 'Wohnen', zielkontoId: null)},
        zeilen: [_zeile(20, haushalt, tag(2026, 4, 10), 5, 'Stadtwerke Treuebonus 4/2026')],
      );
      final alle = _einordnen(lage);
      expect(alle[20]!.grund, Kategoriegrund.gegenseiteUnklar);
      final k =
          kaestchenNieUebertrag(lage, alle, 20, kategorie: 'Sonstiges', nachKeinUebertrag: false)!;
      expect(k.stichwort,
          _aenderung('Stadtwerke Treuebonus 4/2026', 'Sonstiges', vorId: 1, keinUebertrag: true));
      expect(stichwortPasst((
        id: 9,
        position: 1,
        stichwort: k.stichwort!.stichwort,
        kategorie: 'Sonstiges',
        ziel: Importziel.haushaltsbuch,
        vertrag: null,
        kredit: false,
        gegenkontoId: null,
        nurText: true,
        keinUebertrag: true,
      ), 'Stadtwerke Treuebonus 5/2026'), isTrue);
    });

    test('nach „Kein Übertrag“ an einer Zeile wie früher: Kategorie der Einordnung', () {
      final lage = _lage(
        konten: [_giro, _haushalt],
        stichworte: [_stichwort(1, 'Miete', 'Wohnen')],
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 1), -900, _abgang,
              kategorie: _umbuchung, gegenkonto: haushalt, text: 'Jana Muster Anteil Miete'),
        ],
        zeilen: [_zeile(20, giro, tag(2026, 5, 3), -75, 'Autohaus Lenz Garagenmiete Stellplatz')],
      );
      final alle = _einordnen(lage);
      expect(alle[20]!.halt, Halt.wieFrueher);
      final k =
          kaestchenNieUebertrag(lage, alle, 20, kategorie: 'Wohnen', nachKeinUebertrag: true)!;
      expect(
          k.stichwort,
          _aenderung('Autohaus Lenz Garagenmiete Stellplatz', alle[20]!.kategorie ?? 'Wohnen',
              vorId: 1, keinUebertrag: true));
      expect(k.vorgewaehlt, isTrue);
    });

    test('nach „Kein Übertrag“ an einem Kreditstichwort: es übernimmt dessen Zuordnung', () {
      final lage = _lage(
        konten: [_giro, _haushalt],
        stichworte: [
          _stichwort(1, 'Darlehen', 'Kredite', ziel: Importziel.zahlungen, kredit: true),
        ],
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 1), -350, _abgang,
              kategorie: _umbuchung, gegenkonto: haushalt, text: 'Darlehen Anteil Jana'),
        ],
        zeilen: [_zeile(20, giro, tag(2026, 5, 3), -350, 'Darlehen Rate 05')],
      );
      final alle = _einordnen(lage);
      expect((alle[20]!.halt, alle[20]!.ziel), (Halt.wieFrueher, Importziel.zahlungen));
      final k =
          kaestchenNieUebertrag(lage, alle, 20, kategorie: 'Kredite', nachKeinUebertrag: true)!;
      expect(
          k.stichwort,
          _aenderung('Darlehen Rate 05', 'Kredite',
              vorId: 1, ziel: Importziel.zahlungen, keinUebertrag: true, zuordnungVon: 1));
    });
  });

  group('Kästchen nach Sparrate von Hand und Umstellen', () {
    test('Sparrate ohne Stichwort: neues Stichwort an Position 1', () {
      final lage = _lage(zeilen: [
        _zeile(1, giro, tag(2026, 4, 1), -250, 'Dauerauftrag Ruecklage Kinder'),
        _zeile(2, giro, tag(2026, 4, 2), -250, 'Max Muster Sparrate April'),
      ]);
      final alle = _einordnen(lage);
      final k =
          kaestchenSparrateHandwahl(lage, alle, 1, kategorie: _sparen, gegenkonto: tagesgeld)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.neuesStichwortAbgang, true));
      expect(k.stichwort,
          _aenderung('Dauerauftrag Ruecklage Kinder', _sparen, gegenkonto: tagesgeld));
      final m =
          kaestchenSparrateHandwahl(lage, alle, 2, kategorie: _sparen, gegenkonto: tagesgeld)!;
      final kern = (
        id: 9,
        position: 1,
        stichwort: m.stichwort!.stichwort,
        kategorie: _sparen,
        ziel: Importziel.haushaltsbuch,
        vertrag: null,
        kredit: false,
        gegenkontoId: tagesgeld,
        nurText: true,
        keinUebertrag: false,
      );
      expect(stichwortPasst(kern, 'Max Muster Sparrate Mai'), isTrue);
      // Ohne Sparkonto, mit „Umbuchung“ oder nach einer Handwahl: nichts.
      expect(kaestchenSparrateHandwahl(lage, alle, 1, kategorie: _sparen, gegenkonto: visa),
          isNull);
      expect(
          kaestchenSparrateHandwahl(lage, alle, 1, kategorie: _umbuchung, gegenkonto: tagesgeld),
          isNull);
    });

    test('Kartenabrechnung umgestellt: neues Stichwort vor dem allgemeinen', () {
      final lage = _lage(
        stichworte: [_stichwort(1, 'VISA', 'Sonstiges')],
        buchungen: [
          _buchung(10, giro, tag(2026, 4, 2), -300, _ausgabe,
              kategorie: 'Sonstiges', text: 'VISA Abrechnung 04'),
        ],
      );
      final k = kaestchenUmstellenAbgang(lage, _einordnen(lage),
          seite: buchungN(10), gegenkonto: visa)!;
      expect((k.art, k.vorgewaehlt), (Kaestchenart.neuesStichwortAbgang, true));
      expect(k.stichwort,
          _aenderung('VISA Abrechnung 04', _umbuchung, vorId: 1, gegenkonto: visa));
    });

    test('Ausgleich der Karte: leer, solange spätere Abbuchungen Ausgabe sind', () {
      Uebertragslage lage(int umgebucht) => _lage(
            konten: [_giro, _konto(visa, 'Visa', kontoartKreditkarte, anfang: tag(2026, 4, 1))],
            stichworte: [_stichwort(1, 'Kreditkarte', 'Sonstiges')],
            buchungen: [
              for (final m in [4, 5, 6])
                m < umgebucht
                    ? _buchung(10 + m, giro, tag(2026, m, 15), -200, _abgang,
                        kategorie: _umbuchung,
                        gegenkonto: visa,
                        text: 'Kreditkarte Visa Abrechnung')
                    : _buchung(10 + m, giro, tag(2026, m, 15), -200, _ausgabe,
                        kategorie: 'Sonstiges', text: 'Kreditkarte Visa Abrechnung'),
            ],
          );
      final april = lage(4);
      final k = kaestchenUmstellenAbgang(april, _einordnen(april),
          seite: buchungN(14), gegenkonto: visa)!;
      expect(k.vorgewaehlt, isFalse);
      expect(_grund(k.grund), ('andersGebucht', buchungN(15), 1));
      final juni = lage(6);
      final j = kaestchenUmstellenAbgang(juni, _einordnen(juni),
          seite: buchungN(16), gegenkonto: visa)!;
      expect((j.vorgewaehlt, j.grund), (true, null));
      expect(j.stichwort,
          _aenderung('Kreditkarte Visa Abrechnung', _umbuchung, vorId: 1, gegenkonto: visa));
    });

    test('schon Umbuchung: kein Kästchen', () {
      final lage = _lage(
        konten: [_giro, _tagesgeld, _bauspar],
        stichworte: [_stichwort(1, 'Dauerauftrag Sparplan', _umbuchung, gegenkonto: tagesgeld)],
        buchungen: [
          _buchung(10, giro, tag(2026, 5, 3), -150, _abgang,
              kategorie: _umbuchung, gegenkonto: tagesgeld, text: 'Dauerauftrag Sparplan'),
        ],
      );
      expect(
          kaestchenUmstellenAbgang(lage, _einordnen(lage),
              seite: buchungN(10), gegenkonto: bauspar),
          isNull);
    });
  });

  group('Satz unter dem Kästchen', () {
    const treffer = (art: Knotenart.buchung, id: 1);
    final gruende = <Kaestchenart, Kaestchengrund>{
      Kaestchenart.neuesStichwortAbgang: const GrundAndersGebucht(treffer: treffer, weitere: 0),
      Kaestchenart.neuesStichwortZugang: const GrundAndersGebucht(treffer: treffer, weitere: 1),
      Kaestchenart.neuesStichwortNieUebertrag:
          const GrundAndersGebucht(treffer: treffer, weitere: 2),
      Kaestchenart.stichwortWirdUmbuchung: const GrundAndersGebucht(treffer: treffer, weitere: 0),
      Kaestchenart.stichwortMerktKontoAbgang:
          const GrundAbbuchungenVomKontoSelbst(anzahl: 1, konto: tagesgeld),
      Kaestchenart.stichwortMerktKontoZugang:
          const GrundAbbuchungenVomKontoSelbst(anzahl: 2, konto: tagesgeld),
      Kaestchenart.vertragMerktZielkonto:
          const GrundAbbuchungenVomKontoSelbst(anzahl: 1, konto: tagesgeld),
      Kaestchenart.stichwortWechseltKonto:
          GrundEingangAufBisherigemKonto(tag: tag(2026, 4, 4), fuerVertrag: false),
      Kaestchenart.vertragWechseltZielkonto:
          GrundEingangAufBisherigemKonto(tag: tag(2026, 4, 4), fuerVertrag: true),
    };
    const leer = {
      Kaestchenart.neuesStichwortAbgang: Kaestchensatz.andersGebucht,
      Kaestchenart.neuesStichwortZugang: Kaestchensatz.andersGebucht,
      Kaestchenart.neuesStichwortNieUebertrag: Kaestchensatz.andersGebucht,
      Kaestchenart.stichwortWirdUmbuchung: Kaestchensatz.andersGebucht,
      Kaestchenart.stichwortMerktKontoAbgang: Kaestchensatz.abbuchungenVomKontoSelbst,
      Kaestchenart.stichwortMerktKontoZugang: Kaestchensatz.abbuchungenVomKontoSelbst,
      Kaestchenart.vertragMerktZielkonto: Kaestchensatz.abbuchungenVomKontoSelbst,
      Kaestchenart.stichwortWechseltKonto: Kaestchensatz.eingangAufBisherigemKonto,
      Kaestchenart.vertragWechseltZielkonto: Kaestchensatz.eingangAufBisherigemKonto,
    };

    for (final art in Kaestchenart.values) {
      test('${art.name}: vorgewählt oder angehakt die Wirkung, sonst der Satz zum Grund', () {
        final neu = art.name.startsWith('neuesStichwort');
        final wirkung =
            neu ? Kaestchensatz.wirkungNeuesStichwort : Kaestchensatz.wirkungAenderung;
        final vorgewaehlt = Kaestchenangebot(art: art, vorgewaehlt: true, anzeigetext: 'Text');
        final ohne =
            Kaestchenangebot(
                art: art, vorgewaehlt: false, grund: gruende[art], anzeigetext: 'Text');
        expect(kaestchensatz(vorgewaehlt, angehakt: true), wirkung);
        expect(kaestchensatz(vorgewaehlt, angehakt: false), wirkung);
        expect(kaestchensatz(ohne, angehakt: true), wirkung);
        expect(kaestchensatz(ohne, angehakt: false), leer[art]);
      });
    }
  });
}
