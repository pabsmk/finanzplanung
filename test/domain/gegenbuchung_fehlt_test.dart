import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

const giro = 1, tagesgeld = 2, visa = 3, giroPartner = 4, depot = 5;

const _abgang = buchungstypUmbuchungAbgang;
const _zugang = buchungstypUmbuchungZugang;
const _ausgabe = buchungstypAusgabe;
const _einnahme = buchungstypEinnahme;
const _sparen = 'Sparen & Vorsorge';

Fehlkonto _konto(int id, String art,
        {DateTime? anfang, DateTime? geschlossen, bool zielkontoWaehlbar = false}) =>
    (
      id: id,
      art: art,
      anfangsstandAm: anfang,
      geschlossenAm: geschlossen,
      zielkontoWaehlbar: zielkontoWaehlbar,
    );

/// Giro, Tagesgeld, Visa und ein zweites Girokonto mit Anfangsstand am
/// 01.01.2026; das Tagesgeld darf Zielkonto sein. Das Depot hat keinen
/// Anfangsstand.
Map<int, Fehlkonto> _konten({DateTime? visaAnfang, DateTime? visaGeschlossen,
        bool tagesgeldWaehlbar = true}) =>
    {
      giro: _konto(giro, kontoartGirokonto, anfang: tag(2026, 1, 1)),
      tagesgeld: _konto(tagesgeld, kontoartTagesgeld,
          anfang: tag(2026, 1, 1), zielkontoWaehlbar: tagesgeldWaehlbar),
      visa: _konto(visa, kontoartKreditkarte,
          anfang: visaAnfang ?? tag(2026, 1, 1), geschlossen: visaGeschlossen),
      giroPartner: _konto(giroPartner, kontoartGirokonto, anfang: tag(2026, 1, 1)),
      depot: _konto(depot, kontoartGirokonto),
    };

Fehlbuchung _buchung(int id, int konto, DateTime datum, String typ, double betrag,
        {int? gegenkonto, String kategorie = 'Umbuchung', String text = ''}) =>
    (
      id: id,
      kontoId: konto,
      gegenkontoId: gegenkonto,
      typ: typ,
      vorzeichen: kontovorzeichen(typ),
      datum: datum,
      cent: (betrag * 100).round(),
      kategorie: kategorie,
      text: text,
    );

Fehlzahlung _zahlung(int id, int konto, DateTime datum, double betrag,
        {String vertrag = 'Bausparvertrag Muster',
        bool? zufluss,
        int? zielkonto,
        bool kreditrate = false}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: (betrag * 100).round(),
      zufluss: zufluss,
      vertrag: vertrag,
      zielkontoId: zielkonto,
      kreditrate: kreditrate,
      text: '',
    );

Umbuchungspaar _weit(int buchungId, int andereId) =>
    (buchungId: buchungId, andereId: andereId, andereIstZahlung: false, weit: true);

List<int> _fehlend(List<Fehlbuchung> buchungen, DateTime stichtag,
        {List<Umbuchungspaar> paare = const [], Map<int, Fehlkonto>? konten}) =>
    gegenbuchungFehlt(
        buchungen: buchungen, paare: paare, konten: konten ?? _konten(), stichtag: stichtag);

Wegangebot _wege(Fehlbuchung b, List<Fehlbuchung> buchungen,
        {List<Fehlzahlung> zahlungen = const [],
        Map<int, Fehlkonto>? konten,
        DateTime? stichtag,
        List<({int? gegenkontoId, String kategorie})> stichworte = const [],
        Set<int> abgeschlosseneJahre = const {}}) =>
    wege(
      b,
      buchungen: buchungen,
      zahlungen: zahlungen,
      paare: const [],
      konten: konten ?? _konten(),
      stichtag: stichtag ?? tag(2026, 6, 30),
      abgeschlosseneJahre: abgeschlosseneJahre,
      stichworte: stichworte,
      ausgaben: const [_sparen, 'Lebensmittel', 'Freizeit & Urlaub', 'Umbuchung'],
    );

List<VerbindbareBewegung> _bewegungen(Fehlbuchung b, List<Fehlbuchung> buchungen,
        {List<Fehlzahlung> zahlungen = const [],
        List<Umbuchungspaar> paare = const [],
        Set<int> abgeschlosseneJahre = const {}}) =>
    verbindbareBewegungen(b,
        buchungen: buchungen,
        zahlungen: zahlungen,
        paare: paare,
        abgeschlosseneJahre: abgeschlosseneJahre);

void main() {
  group('gegenbuchungFehlt', () {
    final umbuchung = _buchung(1, giro, tag(2026, 3, 10), _abgang, 200, gegenkonto: tagesgeld);

    test('erst wenn das Fenster der Paarregel vorbei ist', () {
      expect(_fehlend([umbuchung], tag(2026, 3, 15)), isEmpty);
      expect(_fehlend([umbuchung], tag(2026, 3, 16)), [1]);
    });

    test('mit einer Kreditkarte nach zehn Tagen', () {
      final ausgleich = _buchung(2, giro, tag(2026, 3, 10), _abgang, 540, gegenkonto: visa);
      expect(_fehlend([ausgleich], tag(2026, 3, 20)), isEmpty);
      expect(_fehlend([ausgleich], tag(2026, 3, 21)), [2]);
      final aufDerKarte = _buchung(3, visa, tag(2026, 3, 10), _zugang, 540, gegenkonto: giro);
      expect(_fehlend([aufDerKarte], tag(2026, 3, 20)), isEmpty);
      expect(_fehlend([aufDerKarte], tag(2026, 3, 21)), [3]);
    });

    test('nicht vor dem Anfangsstand des Gegenkontos', () {
      final frueh = _buchung(4, giro, tag(2026, 1, 20), _abgang, 540, gegenkonto: visa);
      expect(_fehlend([frueh], tag(2026, 6, 30), konten: _konten(visaAnfang: tag(2026, 2, 1))),
          isEmpty);
      expect(_fehlend([frueh], tag(2026, 6, 30), konten: _konten(visaAnfang: tag(2026, 1, 20))),
          [4]);
    });

    test('nicht in einem weiten Paar', () {
      final gegenseite =
          _buchung(5, tagesgeld, tag(2026, 3, 30), _zugang, 200, gegenkonto: giro);
      expect(_fehlend([umbuchung, gegenseite], tag(2026, 6, 30), paare: [_weit(1, 5)]), isEmpty);
      expect(_fehlend([umbuchung, gegenseite], tag(2026, 6, 30)), [1, 5]);
    });

    test('ohne Gegenkonto mit Anfangsstand nicht, aufsteigend nach id', () {
      final ohne = _buchung(9, giro, tag(2026, 3, 1), _ausgabe, 20, kategorie: 'Lebensmittel');
      final depotbuchung = _buchung(8, giro, tag(2026, 3, 1), _abgang, 50, gegenkonto: depot);
      final sparrate = _buchung(7, giro, tag(2026, 3, 2), _ausgabe, 100,
          gegenkonto: tagesgeld, kategorie: _sparen);
      expect(_fehlend([ohne, depotbuchung, umbuchung, sparrate], tag(2026, 6, 30)), [1, 7]);
    });
  });

  group('wege', () {
    test('vor dem Anfangsstand bis 31 Tage nach dem Tag davor', () {
      final ausgleich = _buchung(1, giro, tag(2026, 1, 31), _abgang, 540, gegenkonto: visa);
      final angebot = _wege(ausgleich, [ausgleich]);
      expect(angebot.vorAnfangsstandAngeboten, isTrue);
      expect(angebot.vorAnfangsstandDatum, tag(2025, 12, 31));
      expect(angebot.verbindenAngeboten, isFalse);
      expect(angebot.anlegenDatum, tag(2026, 1, 31));
      expect(angebot.anlegenAmSchliesstag, isFalse);
      expect(angebot.anlegenFragtSparrate, isFalse);
      expect(angebot.anlegenKategorieVorbelegt, isNull);
      expect(angebot.anzahlWeitere, 0);
    });

    test('einen Tag hinter der Grenze kein Weg vor den Anfangsstand; das Datumsfeld', () {
      final ausgleich = _buchung(1, giro, tag(2026, 2, 1), _abgang, 540, gegenkonto: visa);
      expect(_wege(ausgleich, [ausgleich]).vorAnfangsstandAngeboten, isFalse);
      final karte = _konten()[visa]!;
      expect(anlegenDatumsfehler(ausgleich, karte, tag(2026, 1, 31)), isNull);
      expect(
          anlegenDatumsfehler(ausgleich, karte, tag(2025, 12, 31)), Datumsfehler.vorAnfangsdatum);
      expect(anlegenDatumsfehler(ausgleich, karte, tag(2026, 3, 4)), isNull);
      expect(
          anlegenDatumsfehler(ausgleich, karte, tag(2026, 3, 12)), Datumsfehler.zuWeitVonBuchung);
      final geschlossen = _konten(visaGeschlossen: tag(2026, 2, 5))[visa]!;
      expect(anlegenDatumsfehler(ausgleich, geschlossen, tag(2026, 3, 12)),
          Datumsfehler.nachSchliesstag);
      expect(anlegenDatumsfehler(ausgleich, geschlossen, tag(2026, 2, 5)), isNull);
    });

    test('ein geschlossenes Gegenkonto belegt den Schließtag vor', () {
      final ausgleich = _buchung(1, giro, tag(2026, 2, 10), _abgang, 540, gegenkonto: visa);
      final angebot = _wege(ausgleich, [ausgleich],
          konten: _konten(visaGeschlossen: tag(2026, 2, 5)));
      expect(angebot.anlegenDatum, tag(2026, 2, 5));
      expect(angebot.anlegenAmSchliesstag, isTrue);
      expect(angebot.anlegenAngeboten, isTrue);
    });

    test('Schließtag mehr als 31 Tage vor der Buchung: kein Weg „anlegen“', () {
      final konten = _konten(visaGeschlossen: tag(2026, 2, 5));
      // 31 Tage nach dem Schließtag bildet die Gegenbuchung dort noch ein
      // weites Paar, 32 Tage danach nicht mehr.
      final grenze = _buchung(1, giro, tag(2026, 3, 8), _abgang, 540, gegenkonto: visa);
      expect(_wege(grenze, [grenze], konten: konten).anlegenAngeboten, isTrue);
      final dahinter = _buchung(2, giro, tag(2026, 3, 9), _abgang, 540, gegenkonto: visa);
      final angebot = _wege(dahinter, [dahinter], konten: konten);
      expect(angebot.anlegenAngeboten, isFalse);
      // Die übrigen Felder behalten ihren Sinn.
      expect(angebot.anlegenDatum, tag(2026, 2, 5));
      expect(angebot.anlegenAmSchliesstag, isTrue);
      expect(_wege(dahinter, [dahinter]).anlegenAngeboten, isTrue);
    });

    test('ein Zugang auf dem Sparkonto fragt nach der Sparrate und belegt die Kategorie vor', () {
      final gutschrift =
          _buchung(1, tagesgeld, tag(2026, 4, 4), _zugang, 300, gegenkonto: giro);
      final eine = _wege(gutschrift, [gutschrift],
          stichworte: [(gegenkontoId: tagesgeld, kategorie: _sparen)]);
      expect(eine.anlegenFragtSparrate, isTrue);
      expect(eine.anlegenKategorieVorbelegt, _sparen);
      final zwei = _wege(gutschrift, [gutschrift], stichworte: [
        (gegenkontoId: tagesgeld, kategorie: _sparen),
        (gegenkontoId: tagesgeld, kategorie: 'Freizeit & Urlaub'),
      ]);
      expect(zwei.anlegenKategorieVorbelegt, isNull);
      final andere = _wege(gutschrift, [gutschrift], stichworte: [
        (gegenkontoId: giro, kategorie: _sparen),
        (gegenkontoId: tagesgeld, kategorie: 'Umbuchung'),
        (gegenkontoId: tagesgeld, kategorie: 'Gehalt'),
      ]);
      expect(andere.anlegenKategorieVorbelegt, isNull);
      final entnahme =
          _buchung(2, tagesgeld, tag(2026, 4, 4), _abgang, 300, gegenkonto: giro);
      final ohneFrage = _wege(entnahme, [entnahme],
          stichworte: [(gegenkontoId: tagesgeld, kategorie: _sparen)]);
      expect(ohneFrage.anlegenFragtSparrate, isFalse);
      expect(ohneFrage.anlegenKategorieVorbelegt, isNull);
    });

    test('zählt die weiteren Buchungen ohne Gegenbuchung', () {
      final buchungen = [
        for (final m in [1, 2, 3])
          _buchung(m, giro, tag(2026, m, 15), _abgang, 400, gegenkonto: giroPartner),
      ];
      expect(_wege(buchungen.first, buchungen).anzahlWeitere, 2);
      expect(_wege(buchungen.first, buchungen, stichtag: tag(2026, 3, 18)).anzahlWeitere, 1);
    });
  });

  group('weitereOhneGegenbuchung', () {
    test('dasselbe Gegenkonto, in der Reihenfolge der Liste', () {
      final buchungen = [
        _buchung(1, giro, tag(2026, 1, 15), _abgang, 400, gegenkonto: giroPartner),
        _buchung(2, giro, tag(2026, 2, 15), _abgang, 400, gegenkonto: giroPartner),
        _buchung(3, giro, tag(2026, 3, 15), _abgang, 400, gegenkonto: giroPartner),
        _buchung(4, giro, tag(2026, 3, 15), _abgang, 200, gegenkonto: tagesgeld),
      ];
      List<int> weitere(Fehlbuchung b, List<int> fehlend) => weitereOhneGegenbuchung(b,
          fehlend: fehlend, buchungen: buchungen, konten: _konten());
      expect(weitere(buchungen[0], [3, 1, 2, 4]), [3, 2]);
      expect(weitere(buchungen[1], [1, 2]), [1]);
      expect(weitere(buchungen[3], [1, 2, 3, 4]), isEmpty);
    });

    test('ohne Sparrate ohne die Buchungen, an denen das Anlegen fragen würde', () {
      final buchungen = [
        _buchung(1, tagesgeld, tag(2026, 1, 3), _abgang, 300, gegenkonto: giro),
        _buchung(2, tagesgeld, tag(2026, 2, 4), _zugang, 300, gegenkonto: giro),
        _buchung(3, giroPartner, tag(2026, 3, 3), _abgang, 300, gegenkonto: giro),
      ];
      expect(
          weitereOhneGegenbuchung(buchungen[0],
              fehlend: [1, 2, 3], buchungen: buchungen, konten: _konten()),
          [3]);
    });

    test('mit Sparrate nur Zugänge auf dem Sparkonto, an denen es ebenso fragt', () {
      final buchungen = [
        _buchung(1, tagesgeld, tag(2026, 1, 4), _zugang, 300, gegenkonto: giro),
        _buchung(2, tagesgeld, tag(2026, 2, 4), _zugang, 300, gegenkonto: giro),
        _buchung(3, tagesgeld, tag(2026, 3, 4), _abgang, 300, gegenkonto: giro),
        _buchung(4, visa, tag(2026, 3, 4), _zugang, 300, gegenkonto: giro),
        _buchung(5, tagesgeld, tag(2026, 4, 4), _zugang, 300, gegenkonto: giro),
      ];
      expect(
          weitereOhneGegenbuchung(buchungen[0],
              fehlend: [1, 2, 3, 4, 5], buchungen: buchungen, konten: _konten(), sparrate: true),
          [2, 5]);
      expect(
          weitereOhneGegenbuchung(buchungen[0],
              fehlend: [1, 2, 3, 4, 5], buchungen: buchungen, konten: _konten()),
          [3, 4]);
    });
  });

  group('verbindbareBewegungen', () {
    final ausgleich = _buchung(1, giro, tag(2026, 3, 2), _abgang, 540, gegenkonto: visa);

    test('ein Kartenausgleich nach elf Tagen', () {
      final gutschrift = _buchung(2, visa, tag(2026, 3, 13), _einnahme, 540,
          kategorie: 'Sonstige Einnahmen');
      expect(_bewegungen(ausgleich, [ausgleich, gutschrift]),
          [(zahlung: false, id: 2, abstand: 11)]);
    });

    test('nicht mit Gegenkonto, gepaart, anderem Betrag, gleicher Richtung oder zu weit', () {
      final buchungen = [
        ausgleich,
        _buchung(2, visa, tag(2026, 3, 3), _zugang, 540, gegenkonto: tagesgeld),
        _buchung(3, visa, tag(2026, 3, 4), _einnahme, 540, kategorie: 'Gehalt'),
        _buchung(4, visa, tag(2026, 3, 5), _einnahme, 541, kategorie: 'Gehalt'),
        _buchung(5, visa, tag(2026, 3, 6), _ausgabe, 540, kategorie: 'Lebensmittel'),
        _buchung(6, visa, tag(2026, 4, 3), _einnahme, 540, kategorie: 'Gehalt'),
        _buchung(7, giroPartner, tag(2026, 3, 2), _einnahme, 540, kategorie: 'Gehalt'),
      ];
      expect(_bewegungen(ausgleich, buchungen, paare: [_weit(3, 1)]), isEmpty);
      expect(_bewegungen(ausgleich, buchungen), [(zahlung: false, id: 3, abstand: 2)]);
    });

    test('nicht in einem abgeschlossenen Jahr', () {
      final silvester = _buchung(1, giro, tag(2026, 1, 2), _abgang, 540, gegenkonto: visa);
      final gutschrift =
          _buchung(2, visa, tag(2025, 12, 30), _einnahme, 540, kategorie: 'Gehalt');
      expect(_bewegungen(silvester, [silvester, gutschrift]), hasLength(1));
      expect(_bewegungen(silvester, [silvester, gutschrift], abgeschlosseneJahre: {2025}),
          isEmpty);
    });

    test('keine Kreditrate; Zahlungen nur an einem Zugang, ohne Eingang und Kredit', () {
      final gutschrift =
          _buchung(1, tagesgeld, tag(2026, 5, 2), _zugang, 150, gegenkonto: giro);
      final buchungen = [
        gutschrift,
        _buchung(2, giro, tag(2026, 4, 25), _ausgabe, 150, kategorie: _sparen),
        _buchung(3, giro, tag(2026, 5, 9), _ausgabe, 150, kategorie: 'Kreditraten'),
      ];
      final zahlungen = [
        _zahlung(10, giro, tag(2026, 5, 9), 150),
        _zahlung(11, giro, tag(2026, 4, 25), 150),
        _zahlung(12, giro, tag(2026, 5, 3), 150, zufluss: true),
        _zahlung(13, giro, tag(2026, 5, 3), 150, kreditrate: true),
      ];
      expect(_bewegungen(gutschrift, buchungen, zahlungen: zahlungen), [
        (zahlung: false, id: 2, abstand: 7),
        (zahlung: true, id: 10, abstand: 7),
        (zahlung: true, id: 11, abstand: 7),
      ]);
      final entnahme = _buchung(4, tagesgeld, tag(2026, 5, 2), _abgang, 150, gegenkonto: giro);
      final zugaenge = [
        entnahme,
        _buchung(5, giro, tag(2026, 5, 9), _einnahme, 150, kategorie: 'Gehalt'),
      ];
      expect(_bewegungen(entnahme, zugaenge, zahlungen: zahlungen),
          [(zahlung: false, id: 5, abstand: 7)]);
    });

    test('ohne Gegenkonto keine', () {
      final ohne = _buchung(1, giro, tag(2026, 3, 2), _ausgabe, 540, kategorie: 'Lebensmittel');
      final gutschrift = _buchung(2, visa, tag(2026, 3, 3), _einnahme, 540, kategorie: 'Gehalt');
      expect(_bewegungen(ohne, [ohne, gutschrift]), isEmpty);
    });
  });

  group('verbindenVorwahl', () {
    VerbindbareBewegung? vorwahl(Fehlbuchung b, List<Fehlbuchung> buchungen,
        {List<Fehlzahlung> zahlungen = const []}) {
      final bewegungen = _bewegungen(b, buchungen, zahlungen: zahlungen);
      return verbindenVorwahl(bewegungen, buchungen: buchungen);
    }

    final uebertrag = _buchung(1, giro, tag(2026, 3, 1), _abgang, 200, gegenkonto: tagesgeld);

    test('genau eine Umbuchung ohne Gegenkonto: sie', () {
      final gutschrift = _buchung(2, tagesgeld, tag(2026, 3, 9), _zugang, 200);
      expect(vorwahl(uebertrag, [uebertrag, gutschrift]), (zahlung: false, id: 2, abstand: 8));
      // Auch als einziger Abgang, wenn die Buchung ein Zugang ist.
      final eingang = _buchung(3, tagesgeld, tag(2026, 5, 2), _zugang, 150, gegenkonto: giro);
      final entnahme = _buchung(4, giro, tag(2026, 5, 4), _abgang, 150);
      expect(vorwahl(eingang, [eingang, entnahme]), (zahlung: false, id: 4, abstand: 2));
    });

    test('keine Umbuchung: keine Vorwahl, auch nicht bei einer einzigen Bewegung', () {
      final zinsen =
          _buchung(2, tagesgeld, tag(2026, 3, 9), _einnahme, 200, kategorie: 'Sonstiges');
      expect(_bewegungen(uebertrag, [uebertrag, zinsen]), hasLength(1));
      expect(vorwahl(uebertrag, [uebertrag, zinsen]), isNull);
      expect(vorwahl(uebertrag, [uebertrag]), isNull);
    });

    test('zwei Umbuchungen: keine Vorwahl', () {
      final buchungen = [
        uebertrag,
        _buchung(2, tagesgeld, tag(2026, 3, 9), _zugang, 200),
        _buchung(3, tagesgeld, tag(2026, 3, 12), _zugang, 200),
      ];
      expect(_bewegungen(uebertrag, buchungen), hasLength(2));
      expect(vorwahl(uebertrag, buchungen), isNull);
    });

    test('eine Umbuchung neben einer Ausgabe und einer Zahlung: die Umbuchung', () {
      final eingang = _buchung(1, tagesgeld, tag(2026, 5, 2), _zugang, 150, gegenkonto: giro);
      final buchungen = [
        eingang,
        _buchung(2, giro, tag(2026, 5, 1), _ausgabe, 150, kategorie: _sparen),
        _buchung(3, giro, tag(2026, 5, 6), _abgang, 150),
      ];
      final zahlungen = [_zahlung(4, giro, tag(2026, 5, 3), 150)];
      expect(_bewegungen(eingang, buchungen, zahlungen: zahlungen), [
        (zahlung: false, id: 2, abstand: 1),
        (zahlung: true, id: 4, abstand: 1),
        (zahlung: false, id: 3, abstand: 4),
      ]);
      expect(vorwahl(eingang, buchungen, zahlungen: zahlungen),
          (zahlung: false, id: 3, abstand: 4));
    });

    test('nur Ausgabe und Zahlung: keine Vorwahl; eine Zahlung zählt nie als Umbuchung, auch '
        'wenn eine Umbuchung dieselbe id trägt', () {
      final eingang = _buchung(1, tagesgeld, tag(2026, 5, 2), _zugang, 150, gegenkonto: giro);
      final buchungen = [
        eingang,
        _buchung(2, giro, tag(2026, 5, 1), _ausgabe, 150, kategorie: _sparen),
        // Mit Gegenkonto nicht verbindbar; ihre id trägt auch die Zahlung.
        _buchung(5, giro, tag(2026, 5, 2), _abgang, 150, gegenkonto: visa),
      ];
      final zahlungen = [_zahlung(5, giro, tag(2026, 5, 3), 150)];
      expect(_bewegungen(eingang, buchungen, zahlungen: zahlungen), [
        (zahlung: false, id: 2, abstand: 1),
        (zahlung: true, id: 5, abstand: 1),
      ]);
      expect(vorwahl(eingang, buchungen, zahlungen: zahlungen), isNull);
    });
  });

  group('verbindungsangebot', () {
    final gutschrift = _buchung(1, tagesgeld, tag(2026, 5, 2), _zugang, 150, gegenkonto: giro);

    Verbindungsangebot angebot(Fehlbuchung b, VerbindbareBewegung n,
            {List<Fehlbuchung> buchungen = const [],
            List<Fehlzahlung> zahlungen = const [],
            Map<int, Fehlkonto>? konten}) =>
        verbindungsangebot(b, n,
            buchungen: [b, ...buchungen], zahlungen: zahlungen, konten: konten ?? _konten());

    test('an einer Ausgabe wird nach der Sparrate gefragt', () {
      final ausgabe = _buchung(2, giro, tag(2026, 4, 25), _ausgabe, 150, kategorie: _sparen);
      expect(angebot(gutschrift, (zahlung: false, id: 2, abstand: 7), buchungen: [ausgabe]),
          (fragtSparrate: true, sparrateWaehlbar: true, bietetZielkontoKaestchen: false));
      final abgang = _buchung(3, giro, tag(2026, 4, 25), _abgang, 150);
      expect(angebot(gutschrift, (zahlung: false, id: 3, abstand: 7), buchungen: [abgang]),
          (fragtSparrate: false, sparrateWaehlbar: false, bietetZielkontoKaestchen: false));
      final aufGiro = _buchung(4, giroPartner, tag(2026, 5, 2), _zugang, 150, gegenkonto: giro);
      expect(angebot(aufGiro, (zahlung: false, id: 2, abstand: 7), buchungen: [ausgabe]),
          (fragtSparrate: false, sparrateWaehlbar: false, bietetZielkontoKaestchen: false));
    });

    test('eine Zahlung ohne Zielkonto bietet das Kästchen, wenn das Konto wählbar ist', () {
      final weit = _zahlung(10, giro, tag(2026, 4, 12), 150);
      expect(angebot(gutschrift, (zahlung: true, id: 10, abstand: 20), zahlungen: [weit]),
          (fragtSparrate: true, sparrateWaehlbar: true, bietetZielkontoKaestchen: true));
      expect(
          angebot(gutschrift, (zahlung: true, id: 10, abstand: 20),
              zahlungen: [weit], konten: _konten(tagesgeldWaehlbar: false)),
          (fragtSparrate: true, sparrateWaehlbar: false, bietetZielkontoKaestchen: false));
      final nah = _zahlung(11, giro, tag(2026, 4, 28), 150);
      expect(
          angebot(gutschrift, (zahlung: true, id: 11, abstand: 4),
              zahlungen: [nah], konten: _konten(tagesgeldWaehlbar: false)),
          (fragtSparrate: true, sparrateWaehlbar: true, bietetZielkontoKaestchen: false));
      final mitZiel = _zahlung(12, giro, tag(2026, 4, 12), 150, zielkonto: tagesgeld);
      expect(angebot(gutschrift, (zahlung: true, id: 12, abstand: 20), zahlungen: [mitZiel]),
          (fragtSparrate: true, sparrateWaehlbar: true, bietetZielkontoKaestchen: false));
      final anderesZiel = _zahlung(13, giro, tag(2026, 4, 12), 150, zielkonto: visa);
      expect(
          angebot(gutschrift, (zahlung: true, id: 13, abstand: 20), zahlungen: [anderesZiel]),
          (fragtSparrate: true, sparrateWaehlbar: false, bietetZielkontoKaestchen: false));
    });

    test('Sparrate an einer Zahlung nur an einer Umbuchung (Zugang)', () {
      // Nur ein Zugang als Umbuchung bildet mit der Zahlung ein Paar.
      final einnahme = _buchung(1, tagesgeld, tag(2026, 5, 2), _einnahme, 150,
          gegenkonto: giro, kategorie: 'Sonstige Einnahmen');
      final erstattung = _buchung(1, tagesgeld, tag(2026, 5, 2), buchungstypErstattung, 150,
          gegenkonto: giro, kategorie: _sparen);
      final weit = _zahlung(10, giro, tag(2026, 4, 12), 150);
      final nah = _zahlung(11, giro, tag(2026, 4, 28), 150);
      final mitZiel = _zahlung(12, giro, tag(2026, 4, 12), 150, zielkonto: tagesgeld);
      for (final b in [einnahme, erstattung]) {
        expect(angebot(b, (zahlung: true, id: 10, abstand: 20), zahlungen: [weit]),
            (fragtSparrate: true, sparrateWaehlbar: false, bietetZielkontoKaestchen: true),
            reason: b.typ);
        expect(angebot(b, (zahlung: true, id: 11, abstand: 4), zahlungen: [nah]).sparrateWaehlbar,
            isFalse,
            reason: b.typ);
        expect(
            angebot(b, (zahlung: true, id: 12, abstand: 20), zahlungen: [mitZiel])
                .sparrateWaehlbar,
            isFalse,
            reason: b.typ);
      }
      expect(angebot(gutschrift, (zahlung: true, id: 11, abstand: 4), zahlungen: [nah]),
          (fragtSparrate: true, sparrateWaehlbar: true, bietetZielkontoKaestchen: true));
    });
  });
}
