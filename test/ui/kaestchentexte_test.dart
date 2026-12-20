import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kaestchentexte.dart';
import 'package:flutter_test/flutter_test.dart';

// Die Formatierer setzen vor „€“ ein geschütztes Leerzeichen.
const _eur = ' €';

const _giro = 1, _tagesgeld = 2, _visa = 3, _bauspar = 4;

Kontoangabe _konto(int id, String name, String art) => (
      id: id,
      bestand: id == _giro,
      name: name,
      art: art,
      hatAnfangsstand: true,
      anfangsstandAm: DateTime.utc(2026, 1, 1),
      geschlossenAm: null,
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

final _lage = Uebertragslage(
  konten: [
    _konto(_giro, 'Giro Alltag', 'Girokonto'),
    _konto(_tagesgeld, 'Tagesgeld', 'Tagesgeld/Sparkonto'),
    _konto(_visa, 'Visa Beispielbank', 'Kreditkarte'),
    _konto(_bauspar, 'Bauspar', 'Tagesgeld/Sparkonto'),
  ],
  stichworte: [
    _stichwort(1, 'Sparplan', kategorie: 'Sparen & Vorsorge', gegenkonto: _tagesgeld),
    _stichwort(2, 'Umbuchung Tagesgeld', gegenkonto: _tagesgeld),
    _stichwort(3, 'Praemiensparen',
        kategorie: 'Sparen & Vorsorge', ziel: Importziel.zahlungen, vertrag: 'Praemiensparen'),
  ],
  vertraege: {
    'Praemiensparen':
        (name: 'Praemiensparen', kategorie: 'Sparen & Vorsorge', zielkontoId: _bauspar),
  },
  buchungen: [
    (
      id: 7,
      kontoId: _giro,
      datum: DateTime.utc(2026, 8, 28),
      cent: 31040,
      typ: 'Ausgabe',
      vorzeichen: -1,
      kategorie: 'Sonstiges',
      gegenkontoId: null,
      text: 'Kreditkarte Visa Abrechnung',
    ),
  ],
  zahlungen: [
    (
      id: 7,
      kontoId: _tagesgeld,
      datum: DateTime.utc(2026, 3, 5),
      cent: 123456,
      zufluss: null,
      vertrag: 'Praemiensparen',
      kreditrate: false,
      text: 'Praemie März',
    ),
  ],
  zeilen: [
    (
      id: 7,
      kontoId: _visa,
      datum: DateTime.utc(2026, 11, 2),
      betrag: -45.9,
      text: 'Ausgleich Karte',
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

Stichwortaenderung _aenderung(String text,
        {int? ersetztId, String kategorie = 'Umbuchung', int? gegenkonto}) =>
    (
      ersetztId: ersetztId,
      vorId: null,
      stichwort: text,
      kategorie: kategorie,
      ziel: Importziel.haushaltsbuch,
      vertrag: null,
      gegenkontoId: gegenkonto,
      nurText: ersetztId == null,
      keinUebertrag: false,
      zuordnungVonId: null,
    );

Kaestchenangebot _kaestchen(
  Kaestchenart art,
  String anzeigetext, {
  bool vorgewaehlt = true,
  Kaestchengrund? grund,
  Stichwortaenderung? stichwort,
  VertragZielkonto? vertrag,
  int? genannt,
  String? kategorie,
}) =>
    Kaestchenangebot(
      art: art,
      vorgewaehlt: vorgewaehlt,
      grund: grund,
      stichwort: stichwort,
      vertrag: vertrag,
      anzeigetext: anzeigetext,
      genanntesKonto: genannt,
      kategorie: kategorie,
    );

String _titel(Kaestchenangebot k) => kaestchenTitel(_lage, k);
String _satz(Kaestchenangebot k, {bool angehakt = false}) =>
    kaestchenUntertitel(_lage, k, angehakt: angehakt);

const _wirkungNeu = 'Es trifft künftig nur Umsätze mit diesem Text – Datum, Monat und kurze '
    'Nummern dürfen abweichen, lange Nummern wie Karten- und Kontonummern nicht.';

void main() {
  group('Titel aller neun Kästchenarten und Sätze für jeden Grund, wörtlich', () {
    final wirdUmbuchung = _kaestchen(Kaestchenart.stichwortWirdUmbuchung, 'Visa',
        stichwort: _aenderung('Visa', ersetztId: 2, gegenkonto: _visa), genannt: _visa);
    final merktAbgang = _kaestchen(Kaestchenart.stichwortMerktKontoAbgang, 'Sparplan',
        stichwort: _aenderung('Sparplan',
            ersetztId: 1, kategorie: 'Sparen & Vorsorge', gegenkonto: _bauspar),
        genannt: _bauspar);
    final neuUmbuchung = _kaestchen(Kaestchenart.neuesStichwortAbgang, 'VISA Abrechnung 04',
        stichwort: _aenderung('VISA Abrechnung *', gegenkonto: _visa),
        genannt: _visa,
        kategorie: 'Umbuchung');
    final neuSparrate = _kaestchen(
        Kaestchenart.neuesStichwortAbgang, 'DAUERAUFTRAG PRAEMIENSPAREN VERTRAG 4711-0815',
        stichwort: _aenderung('DAUERAUFTRAG PRAEMIENSPAREN VERTRAG *',
            kategorie: 'Sparen & Vorsorge', gegenkonto: _bauspar),
        genannt: _bauspar,
        kategorie: 'Sparen & Vorsorge');
    final vertragMerkt = _kaestchen(Kaestchenart.vertragMerktZielkonto, 'Praemiensparen',
        vertrag: (vertrag: 'Praemiensparen', zielkontoId: _tagesgeld), genannt: _tagesgeld);
    final neuZugang = _kaestchen(Kaestchenart.neuesStichwortZugang, 'Eingang Giro',
        stichwort: _aenderung('Eingang Giro', gegenkonto: _giro),
        genannt: _giro,
        kategorie: 'Umbuchung');
    final merktZugang = _kaestchen(Kaestchenart.stichwortMerktKontoZugang, 'Umbuchung Tagesgeld',
        stichwort: _aenderung('Umbuchung Tagesgeld', ersetztId: 2, gegenkonto: _giro),
        genannt: _giro);
    final nieUebertrag = _kaestchen(Kaestchenart.neuesStichwortNieUebertrag, 'Bäckerei Korn',
        stichwort: _aenderung('Bäckerei Korn', kategorie: 'Lebensmittel'),
        kategorie: 'Lebensmittel');
    final wechselt = _kaestchen(Kaestchenart.stichwortWechseltKonto, 'Sparplan',
        stichwort: _aenderung('Sparplan',
            ersetztId: 1, kategorie: 'Sparen & Vorsorge', gegenkonto: _bauspar),
        genannt: _bauspar);
    final vertragWechselt = _kaestchen(Kaestchenart.vertragWechseltZielkonto, 'Praemiensparen',
        vertrag: (vertrag: 'Praemiensparen', zielkontoId: _tagesgeld), genannt: _tagesgeld);

    test('Titel', () {
      expect(_titel(wirdUmbuchung),
          'Stichwort „Visa“ künftig als Umbuchung auf „Visa Beispielbank“ einordnen');
      expect(_titel(merktAbgang), 'Stichwort „Sparplan“ merkt sich das Konto „Bauspar“');
      expect(_titel(neuUmbuchung),
          'Neues Stichwort „VISA Abrechnung 04“: künftig Umbuchung auf „Visa Beispielbank“');
      expect(
          _titel(neuSparrate),
          'Neues Stichwort „DAUERAUFTRAG PRAEMIENSPAREN VERTRAG 4711-0815“: künftig Sparen & '
          'Vorsorge, Sparrate auf „Bauspar“');
      expect(_titel(vertragMerkt),
          'Vertrag „Praemiensparen“ merkt sich das Zielkonto „Tagesgeld“');
      expect(_titel(neuZugang), 'Neues Stichwort „Eingang Giro“: künftig Geld von „Giro Alltag“');
      expect(_titel(merktZugang),
          'Stichwort „Umbuchung Tagesgeld“ merkt sich das Konto „Giro Alltag“');
      expect(_titel(nieUebertrag),
          'Neues Stichwort „Bäckerei Korn“: künftig Lebensmittel, nie als Übertrag');
      expect(_titel(wechselt), 'Stichwort „Sparplan“ merkt sich „Bauspar“ statt „Tagesgeld“');
      expect(_titel(vertragWechselt),
          'Vertrag „Praemiensparen“ merkt sich das Zielkonto „Tagesgeld“ statt „Bauspar“');
    });

    test('Wirkung eines neuen Stichworts unter allen drei neuen Arten', () {
      for (final k in [neuUmbuchung, neuSparrate, neuZugang, nieUebertrag]) {
        expect(_satz(k), _wirkungNeu);
      }
    });

    test('Wirkung einer Änderung: Umbuchung, Sparrate und Vertrag', () {
      const umbuchungVisa = 'Künftig bucht die App Abbuchungen mit „Visa“ als Umbuchung auf '
          '„Visa Beispielbank“ (zählt nicht als Ausgabe) und Eingänge mit „Visa“ als Geld von '
          'einem deiner Konten.';
      expect(_satz(wirdUmbuchung), umbuchungVisa);
      expect(
          _satz(merktZugang),
          'Künftig bucht die App Abbuchungen mit „Umbuchung Tagesgeld“ als Umbuchung auf '
          '„Giro Alltag“ (zählt nicht als Ausgabe) und Eingänge mit „Umbuchung Tagesgeld“ als '
          'Geld von einem deiner Konten.');
      // Mit einer Kategorie der Ausgaben bleibt das Stichwort eine Sparrate.
      const sparrate = 'Künftig bucht die App Abbuchungen mit „Sparplan“ als Sparrate auf '
          '„Bauspar“ (bleibt Ausgabe).';
      expect(_satz(merktAbgang), sparrate);
      expect(_satz(wechselt), sparrate);
      // Ohne Kategorie der Ausgaben gilt auch dort der Satz zur Umbuchung.
      final merktUmbuchung = _kaestchen(
          Kaestchenart.stichwortMerktKontoAbgang, 'Umbuchung Tagesgeld',
          stichwort: _aenderung('Umbuchung Tagesgeld', ersetztId: 2, gegenkonto: _bauspar),
          genannt: _bauspar);
      final wechseltUmbuchung = _kaestchen(
          Kaestchenart.stichwortWechseltKonto, 'Umbuchung Tagesgeld',
          stichwort: _aenderung('Umbuchung Tagesgeld', ersetztId: 2, gegenkonto: _bauspar),
          genannt: _bauspar);
      const umbuchungBauspar = 'Künftig bucht die App Abbuchungen mit „Umbuchung Tagesgeld“ als '
          'Umbuchung auf „Bauspar“ (zählt nicht als Ausgabe) und Eingänge mit „Umbuchung '
          'Tagesgeld“ als Geld von einem deiner Konten.';
      expect(_satz(merktUmbuchung), umbuchungBauspar);
      expect(_satz(wechseltUmbuchung), umbuchungBauspar);
      // „Umbuchung“ macht kein Stichwort zur Sparrate, auch wenn die Liste der
      // Ausgaben sie führt.
      final umbuchungAlsAusgabe = Uebertragslage(
        konten: _lage.konten,
        stichworte: _lage.stichworte,
        vertraege: _lage.vertraege,
        buchungen: const [],
        zahlungen: const [],
        zeilen: const [],
        belegt: const {},
        einlesezeitraeume: const [],
        einnahmen: const [],
        ausgaben: const ['Umbuchung', 'Sparen & Vorsorge'],
        stichtag: DateTime.utc(2026, 11, 20),
        abgeschlosseneJahre: const {},
      );
      expect(kaestchenUntertitel(umbuchungAlsAusgabe, merktUmbuchung, angehakt: false),
          umbuchungBauspar);
      expect(kaestchenUntertitel(umbuchungAlsAusgabe, wechseltUmbuchung, angehakt: false),
          umbuchungBauspar);
      // Seit das Zielkonto im Plan wirkt, sagt der Satz das ohne Versionsnummer.
      const vertrag = 'Künftig erkennt die App Eingänge auf „Tagesgeld“ als Teil dieser '
          'Sparrate; sie senkt den geplanten Kontostand dann nicht mehr.';
      expect(_satz(vertragMerkt), vertrag);
      expect(_satz(vertragWechselt), vertrag);
    });

    test('Konto am Zugang gemerkt: der Satz folgt der Kategorie des Stichworts danach', () {
      // Auf einem Sparkonto behält das Stichwort seine Kategorie der Ausgaben.
      final sparkonto = _kaestchen(Kaestchenart.stichwortMerktKontoZugang, 'Sparplan',
          stichwort: _aenderung('Sparplan',
              ersetztId: 1, kategorie: 'Sparen & Vorsorge', gegenkonto: _tagesgeld),
          genannt: _tagesgeld);
      expect(_titel(sparkonto), 'Stichwort „Sparplan“ merkt sich das Konto „Tagesgeld“');
      expect(_satz(sparkonto),
          'Künftig bucht die App Abbuchungen mit „Sparplan“ als Sparrate auf „Tagesgeld“ '
          '(bleibt Ausgabe).');
      // Auf einem anderen Konto wird es eine Umbuchung.
      final giro = _kaestchen(Kaestchenart.stichwortMerktKontoZugang, 'Sparplan',
          stichwort: _aenderung('Sparplan', ersetztId: 1, gegenkonto: _giro), genannt: _giro);
      expect(
          _satz(giro),
          'Künftig bucht die App Abbuchungen mit „Sparplan“ als Umbuchung auf „Giro Alltag“ '
          '(zählt nicht als Ausgabe) und Eingänge mit „Sparplan“ als Geld von einem deiner '
          'Konten.');
    });

    test('anders gebucht: ohne weitere, mit 1 weiterer und mit 2 weiteren', () {
      Kaestchenangebot leer(int weitere) => _kaestchen(
            Kaestchenart.neuesStichwortAbgang,
            'VISA Abrechnung 04',
            vorgewaehlt: false,
            grund: GrundAndersGebucht(
                treffer: (art: Knotenart.buchung, id: 7), weitere: weitere),
            stichwort: _aenderung('VISA Abrechnung *', gegenkonto: _visa),
            genannt: _visa,
            kategorie: 'Umbuchung',
          );
      const anfang = 'Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders '
          'gebucht ist: Giro Alltag 28.08. 310,40$_eur „Kreditkarte Visa Abrechnung“';
      const ende = '. Ist dieser Umsatz auch ein Übertrag, setze den Haken trotzdem.';
      expect(_satz(leer(0)), '$anfang$ende');
      expect(_satz(leer(1)), '$anfang und 1 weiterer$ende');
      expect(_satz(leer(2)), '$anfang und 2 weitere$ende');
      // Angehakt zeigt das leere Kästchen die Wirkung, abgehakt wieder den Grund.
      expect(_satz(leer(2), angehakt: true), _wirkungNeu);
      expect(_satz(leer(2), angehakt: false), '$anfang und 2 weitere$ende');
    });

    test('ein vorgewähltes Kästchen behält seinen Satz auch ohne Haken', () {
      expect(_satz(neuUmbuchung, angehakt: false), _wirkungNeu);
      expect(_satz(neuUmbuchung, angehakt: true), _wirkungNeu);
    });

    test('Abbuchungen vom Konto selbst in Einzahl und Mehrzahl', () {
      Kaestchenangebot leer(int anzahl) => _kaestchen(
            Kaestchenart.stichwortWirdUmbuchung,
            'Umbuchung Tagesgeld',
            vorgewaehlt: false,
            grund: GrundAbbuchungenVomKontoSelbst(anzahl: anzahl, konto: _tagesgeld),
            stichwort: _aenderung('Umbuchung Tagesgeld', ersetztId: 2, gegenkonto: _visa),
            genannt: _visa,
          );
      expect(
          _satz(leer(1)),
          'Das Stichwort „Umbuchung Tagesgeld“ passt auch auf 1 Abbuchung von „Tagesgeld“ '
          'selbst, deshalb ist das Kästchen leer. Ein genaueres Stichwort legst du unter '
          'Einstellungen › Stichwörter an.');
      expect(
          _satz(leer(3)),
          'Das Stichwort „Umbuchung Tagesgeld“ passt auch auf 3 Abbuchungen von „Tagesgeld“ '
          'selbst, deshalb ist das Kästchen leer. Ein genaueres Stichwort legst du unter '
          'Einstellungen › Stichwörter an.');
      expect(
          _satz(leer(3), angehakt: true),
          'Künftig bucht die App Abbuchungen mit „Umbuchung Tagesgeld“ als Umbuchung auf '
          '„Visa Beispielbank“ (zählt nicht als Ausgabe) und Eingänge mit „Umbuchung '
          'Tagesgeld“ als Geld von einem deiner Konten.');
    });

    test('Eingang auf dem bisherigen Konto für Stichwort und Vertrag', () {
      final stichwortLeer = _kaestchen(Kaestchenart.stichwortWechseltKonto, 'Sparplan',
          vorgewaehlt: false,
          grund: GrundEingangAufBisherigemKonto(tag: DateTime.utc(2026, 10, 3), fuerVertrag: false),
          stichwort: _aenderung('Sparplan',
              ersetztId: 1, kategorie: 'Sparen & Vorsorge', gegenkonto: _bauspar),
          genannt: _bauspar);
      final vertragLeer = _kaestchen(Kaestchenart.vertragWechseltZielkonto, 'Praemiensparen',
          vorgewaehlt: false,
          grund: GrundEingangAufBisherigemKonto(tag: DateTime.utc(2026, 9, 1), fuerVertrag: true),
          vertrag: (vertrag: 'Praemiensparen', zielkontoId: _tagesgeld),
          genannt: _tagesgeld);
      expect(
          _satz(stichwortLeer),
          'Das Kästchen ist leer, weil auf „Tagesgeld“ erst am 03.10. ein Eingang mit '
          '„Sparplan“ gebucht wurde. Geht das Geld künftig auf „Bauspar“, setze den Haken '
          'trotzdem.');
      expect(
          _satz(vertragLeer),
          'Das Kästchen ist leer, weil auf „Bauspar“ erst am 01.09. ein Eingang mit '
          '„Praemiensparen“ gebucht wurde. Zahlt der Vertrag künftig auf „Tagesgeld“, setze den '
          'Haken trotzdem.');
    });
  });

  group('bisheriges Konto und Treffer werden aus der Lage gelesen', () {
    test('bisheriges Konto aus dem Gegenkonto des Stichworts und dem Zielkonto des Vertrags',
        () {
      // Dasselbe Kästchen nennt ein anderes bisheriges Konto, sobald die Lage
      // ein anderes kennt.
      final andereLage = Uebertragslage(
        konten: _lage.konten,
        stichworte: [
          _stichwort(1, 'Sparplan', kategorie: 'Sparen & Vorsorge', gegenkonto: _visa),
        ],
        vertraege: {
          'Praemiensparen':
              (name: 'Praemiensparen', kategorie: 'Sparen & Vorsorge', zielkontoId: _giro),
        },
        buchungen: const [],
        zahlungen: const [],
        zeilen: const [],
        belegt: const {},
        einlesezeitraeume: const [],
        einnahmen: const [],
        ausgaben: const [],
        stichtag: DateTime.utc(2026, 11, 20),
        abgeschlosseneJahre: const {},
      );
      final stichwort = _kaestchen(Kaestchenart.stichwortWechseltKonto, 'Sparplan',
          stichwort: _aenderung('Sparplan', ersetztId: 1, gegenkonto: _bauspar),
          genannt: _bauspar);
      final vertrag = _kaestchen(Kaestchenart.vertragWechseltZielkonto, 'Praemiensparen',
          vertrag: (vertrag: 'Praemiensparen', zielkontoId: _tagesgeld), genannt: _tagesgeld);
      expect(kaestchenTitel(_lage, stichwort),
          'Stichwort „Sparplan“ merkt sich „Bauspar“ statt „Tagesgeld“');
      expect(kaestchenTitel(andereLage, stichwort),
          'Stichwort „Sparplan“ merkt sich „Bauspar“ statt „Visa Beispielbank“');
      expect(kaestchenTitel(_lage, vertrag),
          'Vertrag „Praemiensparen“ merkt sich das Zielkonto „Tagesgeld“ statt „Bauspar“');
      expect(kaestchenTitel(andereLage, vertrag),
          'Vertrag „Praemiensparen“ merkt sich das Zielkonto „Tagesgeld“ statt „Giro Alltag“');
    });

    test('Treffer als Buchung, Zahlung und offene Zeile mit Konto, Tag, Betrag und Text', () {
      String satz(Knotenart art) => _satz(_kaestchen(
            Kaestchenart.neuesStichwortZugang,
            'Eingang Giro',
            vorgewaehlt: false,
            grund: GrundAndersGebucht(treffer: (art: art, id: 7), weitere: 0),
            stichwort: _aenderung('Eingang Giro', gegenkonto: _giro),
            genannt: _giro,
            kategorie: 'Umbuchung',
          ));
      String erwartet(String treffer) =>
          'Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders gebucht ist: '
          '$treffer. Ist dieser Umsatz auch ein Übertrag, setze den Haken trotzdem.';
      expect(satz(Knotenart.buchung),
          erwartet('Giro Alltag 28.08. 310,40$_eur „Kreditkarte Visa Abrechnung“'));
      // Betrag mit Tausenderpunkt; die Zeile ohne ihr Vorzeichen.
      expect(satz(Knotenart.zahlung), erwartet('Tagesgeld 05.03. 1.234,56$_eur „Praemie März“'));
      expect(satz(Knotenart.zeile),
          erwartet('Visa Beispielbank 02.11. 45,90$_eur „Ausgleich Karte“'));
    });
  });
}
