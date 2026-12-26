import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchungshinweise.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart';
import 'package:flutter_test/flutter_test.dart';

const _abhilfe =
    'Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu berechnen“.';
const _satz2025 = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die '
    'App nicht neu. $_abhilfe';

const Festgehalten _nur2025 = (jahre: [2025], staende: <DateTime>[]);

final _gespeichert = BuchungZeile(
  id: 1,
  datum: DateTime.utc(2025, 3, 14),
  beschreibung: 'Supermarkt Musterstadt',
  kategorie: 'Lebensmittel',
  typ: buchungstypAusgabe,
  betrag: 86.40,
);

String? _bearbeitet({
  DateTime? datum,
  double? betrag,
  String typ = buchungstypAusgabe,
  BuchungZeile? bisher,
  Festgehalten festgehalten = _nur2025,
}) =>
    buchungsarchivtext(
      bisher: bisher ?? _gespeichert,
      datum: datum,
      betrag: betrag,
      typ: typ,
      festgehalten: festgehalten,
    );

void main() {
  group('neue Buchung', () {
    test('ohne lesbares Datum gibt es keinen Satz', () {
      expect(
        buchungsarchivtext(
            bisher: null, datum: null, betrag: 10, typ: buchungstypAusgabe, festgehalten: _nur2025),
        isNull,
      );
    });

    test('ein Datum im abgeschlossenen Jahr nennt das Jahr samt Abhilfe', () {
      expect(
        buchungsarchivtext(
          bisher: null,
          datum: DateTime.utc(2025, 3, 14),
          betrag: null,
          typ: buchungstypAusgabe,
          festgehalten: _nur2025,
        ),
        _satz2025,
      );
    });

    test('ein Datum in einem offenen Jahr gibt keinen Satz', () {
      expect(
        buchungsarchivtext(
          bisher: null,
          datum: DateTime.utc(2026, 3, 14),
          betrag: 10,
          typ: buchungstypAusgabe,
          festgehalten: _nur2025,
        ),
        isNull,
      );
    });
  });

  group('Buchung bearbeiten', () {
    test('unverändert gibt es keinen Satz', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14), betrag: 86.40), isNull);
    });

    test('ein anderer Betrag nennt das Jahr', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14), betrag: 76.40), _satz2025);
    });

    test('derselbe Cent-Betrag zählt als unverändert', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14), betrag: 86.404), isNull);
    });

    test('halbe Cent: was das Feld beim Öffnen zeigt, zählt als unverändert', () {
      final halb = _gespeichert.copyWith(betrag: 1.045);
      expect(_bearbeitet(bisher: halb, betrag: 1.04), isNull);
      expect(_bearbeitet(bisher: halb, betrag: 1.03), _satz2025);
    });

    test('ein beschädigter Betrag zählt als geändert und bricht nicht ab', () {
      final kaputt = _gespeichert.copyWith(betrag: double.infinity);
      expect(_bearbeitet(bisher: kaputt), _satz2025);
      expect(_bearbeitet(bisher: kaputt, betrag: 86.40), _satz2025);
    });

    test('ein anderer Typ nennt das Jahr', () {
      expect(
        _bearbeitet(
            datum: DateTime.utc(2025, 3, 14), betrag: 86.40, typ: buchungstypErstattung),
        _satz2025,
      );
    });

    test('auch der Wechsel zwischen den Richtungen einer Umbuchung zählt', () {
      final abgang = BuchungZeile(
        id: 2,
        datum: DateTime.utc(2025, 3, 14),
        beschreibung: 'Übertrag auf Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungAbgang,
        betrag: 500,
      );
      expect(
        _bearbeitet(
          bisher: abgang,
          datum: DateTime.utc(2025, 3, 14),
          betrag: 500,
          typ: buchungstypUmbuchungZugang,
        ),
        _satz2025,
      );
      final zugang = BuchungZeile(
        id: 3,
        datum: DateTime.utc(2025, 3, 14),
        beschreibung: 'Übertrag vom Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungZugang,
        betrag: 500,
      );
      expect(
        _bearbeitet(
          bisher: zugang,
          datum: DateTime.utc(2025, 3, 14),
          betrag: 500,
          typ: buchungstypUmbuchungAbgang,
        ),
        _satz2025,
      );
    });

    test('eine andere Uhrzeit am selben Tag zählt als unverändert', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14, 23), betrag: 86.40), isNull);
    });

    test('unlesbares Datum und unlesbarer Betrag zählen mit dem gespeicherten Wert', () {
      expect(_bearbeitet(), isNull);
    });

    test('von einem offenen in ein abgeschlossenes Jahr verlegt nennt nur dieses', () {
      final offen = BuchungZeile(
        id: 4,
        datum: DateTime.utc(2026, 2, 10),
        beschreibung: 'Wochenmarkt',
        kategorie: 'Lebensmittel',
        typ: buchungstypAusgabe,
        betrag: 23.50,
      );
      expect(
        _bearbeitet(bisher: offen, datum: DateTime.utc(2025, 12, 30), betrag: 23.50),
        _satz2025,
      );
    });

    test('von 2025 nach 2024 verlegt, beide abgeschlossen, nennt beide Jahre', () {
      expect(
        _bearbeitet(
          datum: DateTime.utc(2024, 3, 14),
          betrag: 86.40,
          festgehalten: (jahre: const [2024, 2025], staende: const <DateTime>[]),
        ),
        'Die Jahre 2024 und 2025 sind schon abgeschlossen; ihre archivierten Werte rechnet die '
        'App nicht neu. $_abhilfe',
      );
    });

    test('festgehaltene Monatsstände spielen keine Rolle', () {
      final mitStaenden = (
        jahre: const [2025],
        staende: [DateTime.utc(2025, 1, 31), DateTime.utc(2026, 11, 30)],
      );
      final satz = _bearbeitet(
        datum: DateTime.utc(2025, 3, 14),
        betrag: 76.40,
        festgehalten: mitStaenden,
      );
      expect(satz, _satz2025);
      expect(satz, isNot(contains('Monatsstände')));
      // Ein Stand nach der Buchung in einem offenen Jahr: Auch er ergibt keinen Satz.
      expect(
        _bearbeitet(
          bisher: BuchungZeile(
            id: 5,
            datum: DateTime.utc(2026, 11, 2),
            beschreibung: 'Tankstelle Musterweg',
            kategorie: 'Mobilität',
            typ: buchungstypAusgabe,
            betrag: 62,
          ),
          datum: DateTime.utc(2026, 11, 2),
          betrag: 65,
          festgehalten: mitStaenden,
        ),
        isNull,
      );
    });
  });

  group('abgleichtext', () {
    DateTime tag(int monat, int t) => DateTime.utc(2026, monat, t);

    /// Ein Konto mit seinem Stand, wie kontostaendeProvider ihn liefert.
    Kontostandinfo info(
      int id,
      String name, {
      required Kontoanfang? anfang,
      List<Kontobewegung> bewegungen = const [],
      List<Kontoabgleich> abgleiche = const [],
      int position = 0,
    }) =>
        Kontostandinfo(
          konto: KontoZeile(
            id: id,
            name: name,
            art: kontoartGirokonto,
            inhaber: 'Gemeinsam',
            anfangsstand: anfang?.stand,
            anfangsstandAm: anfang?.am,
            hauptkonto: false,
            bestand: false,
            position: position,
            kennung: '',
            notiz: '',
          ),
          anfang: anfang,
          bewegungen: bewegungen,
          abgleiche: abgleiche,
          standHeute: null,
          abgestimmtBis: abgestimmtBis(anfang, bewegungen, abgleiche),
          abweichungen: const [],
          gleicheAbweichungCent: null,
          davor: 0,
          nachSchliessung: 0,
          eingelesenBis: null,
        );

    Kontobewegung bewegung(int id, DateTime datum, double betrag) =>
        (id: id, zahlung: false, datum: datum, betrag: betrag);
    Kontoabgleich abgleich(int id, DateTime datum, double stand) =>
        (id: id, datum: datum, kontostand: stand);

    // Bank 2.400 / 2.150 / 2.870, rechnerisch 2.400 / 2.150 / 2.900:
    // abgestimmt bis 28.02.2026.
    final giro = info(
      1,
      'Giro Alltag',
      anfang: (stand: 2000, am: DateTime.utc(2026)),
      bewegungen: [
        bewegung(1, tag(1, 15), 400),
        bewegung(2, tag(2, 15), -250),
        bewegung(3, tag(3, 15), 750),
      ],
      abgleiche: [
        abgleich(1, tag(1, 31), 2400),
        abgleich(2, tag(2, 28), 2150),
        abgleich(3, tag(3, 31), 2870),
      ],
    );
    final haushalt = info(
      2,
      'Haushaltskonto',
      position: 1,
      anfang: (stand: 1000, am: tag(7, 1)),
      bewegungen: [bewegung(4, tag(9, 30), -420)],
      abgleiche: [abgleich(4, tag(9, 30), 580)],
    );
    final visa = info(3, 'Visa Beispielbank',
        position: 2, anfang: (stand: -212.40, am: DateTime.utc(2026)));
    final staende = {1: giro, 2: haushalt, 3: visa};

    Kontoseite seite(int konto, DateTime datum, double betrag) =>
        (kontoId: konto, datum: datum, betrag: betrag);

    const giroSatz = 'Das Konto „Giro Alltag“ ist bis 28.02.2026 abgestimmt. Diese Änderung '
        'verschiebt seinen Stand ab dem 20.02.2026 um -30,00 €; die Abgleiche danach weichen '
        'dann ab.';

    test('eine neue Buchung im abgestimmten Zeitraum', () {
      expect(giro.abgestimmtBis, tag(2, 28));
      expect(
        abgleichtext(vorher: const [], nachher: [seite(1, tag(2, 20), -30)], staende: staende),
        giroSatz,
      );
    });

    test('mit einem beschädigten Betrag gibt es keinen Satz und keinen Abbruch', () {
      final kaputt = (kontoId: 1, datum: tag(2, 10), betrag: double.negativeInfinity);
      final heil = (kontoId: 1, datum: tag(2, 10), betrag: -50.0);
      for (final (vorher, nachher) in [(kaputt, heil), (heil, kaputt)]) {
        expect(
          abgleichtext(vorher: [vorher], nachher: [nachher], staende: {1: giro}),
          isNull,
        );
      }
    });

    test('kein Satz ohne stimmenden Abgleich, nach dem abgestimmten Tag und ohne Änderung', () {
      expect(visa.abgestimmtBisAnfang, isTrue);
      expect(
        abgleichtext(vorher: const [], nachher: [seite(3, tag(2, 20), -30)], staende: staende),
        isNull,
      );
      expect(
        abgleichtext(vorher: const [], nachher: [seite(1, tag(3, 5), -30)], staende: staende),
        isNull,
      );
      expect(
        abgleichtext(
          vorher: [seite(1, tag(2, 20), -30)],
          nachher: [seite(1, DateTime(2026, 2, 20, 18), -30.001)],
          staende: staende,
        ),
        isNull,
      );
      expect(
        abgleichtext(vorher: const [], nachher: [seite(9, tag(2, 20), -30)], staende: staende),
        isNull,
      );
      expect(
        abgleichtext(
          vorher: const [],
          nachher: [seite(1, tag(2, 20), -30)],
          staende: {1: info(1, 'Ohne Anfang', anfang: null)},
        ),
        isNull,
      );
    });

    test('beim Kontowechsel ein Satz je abgestimmtem Konto, nach der Reihenfolge der Konten', () {
      // Giro (abgestimmt) → Visa (kein stimmender Abgleich): nur Giro.
      expect(
        abgleichtext(
          vorher: [seite(1, tag(2, 20), 30)],
          nachher: [seite(3, tag(2, 20), 30)],
          staende: staende,
        ),
        'Das Konto „Giro Alltag“ ist bis 28.02.2026 abgestimmt. Diese Änderung verschiebt '
        'seinen Stand ab dem 20.02.2026 um -30,00 €; die Abgleiche danach weichen dann ab.',
      );

      // Haushaltskonto → Giro, beide abgestimmt: Giro zuerst.
      const haushaltSatz = 'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt. Diese '
          'Änderung verschiebt seinen Stand ab dem 15.09.2026 um +30,00 €; die Abgleiche danach '
          'weichen dann ab.';
      expect(
        abgleichtext(
          vorher: [seite(2, tag(9, 15), -30)],
          nachher: [seite(1, tag(2, 20), -30)],
          staende: staende,
        ),
        '$giroSatz $haushaltSatz',
      );

      // Je Konto einzeln gerufen: genau der Satz dieses Kontos.
      expect(
        abgleichtext(vorher: const [], nachher: [seite(1, tag(2, 20), -30)], staende: staende),
        giroSatz,
      );
      expect(
        abgleichtext(vorher: [seite(2, tag(9, 15), -30)], nachher: const [], staende: staende),
        haushaltSatz,
      );
    });

    test('beim Löschen mit umgekehrtem Vorzeichen', () {
      expect(
        abgleichtext(vorher: [seite(1, tag(2, 20), -30)], nachher: const [], staende: staende),
        'Das Konto „Giro Alltag“ ist bis 28.02.2026 abgestimmt. Diese Änderung verschiebt '
        'seinen Stand ab dem 20.02.2026 um +30,00 €; die Abgleiche danach weichen dann ab.',
      );
    });

    test('übernommene Umsätze im abgestimmten Zeitraum', () {
      expect(
        abgleichtextUebernahme(uebernommen: [seite(1, tag(2, 3), -5)], staende: staende),
        '1 übernommener Umsatz liegt im abgestimmten Zeitraum von „Giro Alltag“ '
        '(bis 28.02.2026).',
      );
      expect(
        abgleichtextUebernahme(
          uebernommen: [
            seite(2, tag(9, 1), -5),
            seite(1, tag(1, 3), -5),
            seite(1, tag(2, 3), -6),
            seite(1, tag(3, 3), -7),
            seite(3, tag(2, 3), -8),
          ],
          staende: staende,
        ),
        '2 übernommene Umsätze liegen im abgestimmten Zeitraum von „Giro Alltag“ '
        '(bis 28.02.2026). 1 übernommener Umsatz liegt im abgestimmten Zeitraum von '
        '„Haushaltskonto“ (bis 30.09.2026).',
      );
      expect(
        abgleichtextUebernahme(uebernommen: [seite(1, tag(3, 3), -5)], staende: staende),
        isNull,
      );
      expect(abgleichtextUebernahme(uebernommen: const [], staende: staende), isNull);
    });

    test('nur der Tag ändert sich', () {
      Map<int, Kontostandinfo> test({bool juni = false}) => {
            7: info(
              7,
              'Test',
              anfang: (stand: 1000, am: DateTime.utc(2026)),
              bewegungen: [bewegung(1, tag(5, 20), -95)],
              abgleiche: [
                abgleich(1, tag(5, 31), 905),
                if (juni) abgleich(3, tag(6, 5), 905),
                abgleich(2, tag(8, 31), 905),
              ],
            ),
          };
      expect(test()[7]!.abgestimmtBis, tag(8, 31));
      String? verschoben(DateTime nach, {bool juni = false}) => abgleichtext(
            vorher: [seite(7, tag(5, 20), -95)],
            nachher: [seite(7, nach, -95)],
            staende: test(juni: juni),
          );

      expect(
        verschoben(tag(6, 10)),
        'Das Konto „Test“ ist bis 31.08.2026 abgestimmt. Mit dem neuen Datum weicht der '
        'Abgleich vom 31.05.2026 um 95,00 € ab.',
      );
      expect(verschoben(tag(5, 10)), isNull);
      expect(
        verschoben(tag(6, 10), juni: true),
        'Das Konto „Test“ ist bis 31.08.2026 abgestimmt. Mit dem neuen Datum weichen 2 '
        'Abgleiche um 95,00 € ab, der erste am 31.05.2026.',
      );
      expect(
        verschoben(tag(9, 2)),
        'Das Konto „Test“ ist bis 31.08.2026 abgestimmt. Diese Änderung verschiebt seinen '
        'Stand ab dem 20.05.2026 um +95,00 €; die Abgleiche danach weichen dann ab.',
      );
    });

    test('ein Abgleich genau am alten Tag weicht ab, einer genau am neuen Tag nicht', () {
      // Ein Abgleich gilt am Ende seines Tags: Er enthält die Bewegungen dieses Tags.
      Map<int, Kontostandinfo> staendeMit(DateTime am, {required double standEndeMai}) => {
            7: info(
              7,
              'Test',
              anfang: (stand: 1000, am: DateTime.utc(2026)),
              bewegungen: [bewegung(1, am, -95)],
              abgleiche: [
                abgleich(1, tag(5, 31), standEndeMai),
                abgleich(2, tag(8, 31), 905),
              ],
            ),
          };
      String? verschoben(DateTime von, DateTime nach, {required double standEndeMai}) {
        final staende = staendeMit(von, standEndeMai: standEndeMai);
        expect(staende[7]!.abgestimmtBis, tag(8, 31));
        return abgleichtext(
          vorher: [seite(7, von, -95)],
          nachher: [seite(7, nach, -95)],
          staende: staende,
        );
      }

      const satz = 'Das Konto „Test“ ist bis 31.08.2026 abgestimmt. Mit dem neuen Datum weicht '
          'der Abgleich vom 31.05.2026 um 95,00 € ab.';
      // Vom Tag des Abgleichs auf den Tag danach: Die Bewegung fehlt nun im Abgleich.
      expect(verschoben(tag(5, 31), tag(6, 1), standEndeMai: 905), satz);
      // Auf den Tag des Abgleichs: Die Bewegung zählt dort weiter mit.
      expect(verschoben(tag(5, 20), tag(5, 31), standEndeMai: 905), isNull);
      // Der Rückweg vom Tag danach auf den Tag des Abgleichs.
      expect(verschoben(tag(6, 1), tag(5, 31), standEndeMai: 1000), satz);
    });
  });

  group('kontowechseltext', () {
    final giroAnfang = DateTime.utc(2026);
    final haushaltAnfang = DateTime.utc(2026, 7);

    String wechsel({
      DateTime? datum,
      double betrag = 300,
      int vorzeichen = -1,
      DateTime? altAnfang,
      DateTime? neuAnfang,
      bool ohneAltAnfang = false,
      bool ohneNeuAnfang = false,
      bool zahlung = false,
      bool ausAuszug = false,
      DateTime? eingelesenAm,
      String? gezahltVonBleibt,
      bool gegenkontoEntfernt = false,
      ({String konto, DateTime datum})? gegenbuchungBleibt,
    }) =>
        kontowechseltext(
          alt: 'Giro Alltag',
          altAnfang: ohneAltAnfang ? null : altAnfang ?? giroAnfang,
          neu: 'Haushaltskonto',
          neuAnfang: ohneNeuAnfang ? null : neuAnfang ?? haushaltAnfang,
          datum: datum ?? DateTime.utc(2026, 11, 3),
          betrag: betrag,
          vorzeichen: vorzeichen,
          zahlung: zahlung,
          ausAuszug: ausAuszug,
          eingelesenAm: eingelesenAm,
          gezahltVonBleibt: gezahltVonBleibt,
          gegenkontoEntfernt: gegenkontoEntfernt,
          gegenbuchungBleibt: gegenbuchungBleibt,
        );

    test('beide Konten zählen: der alte Stand steigt, der neue sinkt', () {
      expect(
        wechsel(),
        'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 03.11.2026 um '
        '300,00 €, der von „Haushaltskonto“ sinkt um 300,00 €.',
      );
      // Eine Einnahme umgekehrt; der Betrag wird gerundet und ohne Vorzeichen genannt.
      expect(
        wechsel(vorzeichen: 1, betrag: -54.195),
        'Wechselt das Konto: Der Kontostand von „Giro Alltag“ sinkt ab dem 03.11.2026 um '
        '54,20 €, der von „Haushaltskonto“ steigt um 54,20 €.',
      );
    });

    test('vor dem Anfangsstand des neuen Kontos zählt nur die alte Seite', () {
      expect(
        wechsel(datum: DateTime.utc(2026, 5, 12)),
        'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 12.05.2026 um '
        '300,00 €. Die Buchung liegt vor dem Anfangsstand von „Haushaltskonto“ '
        '(01.07.2026) und zählt dort nicht zum Kontostand.',
      );
      expect(
        wechsel(datum: DateTime.utc(2026, 5, 12), zahlung: true),
        endsWith('Die Zahlung liegt vor dem Anfangsstand von „Haushaltskonto“ '
            '(01.07.2026) und zählt dort nicht zum Kontostand.'),
      );
      // Am Anfangstag selbst zählt sie schon, auch mit Uhrzeit.
      expect(
        wechsel(datum: DateTime(2026, 7, 1, 15)),
        'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 01.07.2026 um '
        '300,00 €, der von „Haushaltskonto“ sinkt um 300,00 €.',
      );
    });

    test('ohne Anfangsstand zählt eine Seite nicht und bekommt keinen Satz', () {
      expect(
        wechsel(ohneAltAnfang: true),
        'Wechselt das Konto: Der Kontostand von „Haushaltskonto“ sinkt ab dem 03.11.2026 um '
        '300,00 €.',
      );
      expect(
        wechsel(ohneAltAnfang: true, vorzeichen: 1),
        'Wechselt das Konto: Der Kontostand von „Haushaltskonto“ steigt ab dem 03.11.2026 um '
        '300,00 €.',
      );
      expect(
        wechsel(ohneNeuAnfang: true),
        'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 03.11.2026 um '
        '300,00 €.',
      );
      expect(
        wechsel(ohneAltAnfang: true, ohneNeuAnfang: true),
        'Wechselt das Konto von „Giro Alltag“ zu „Haushaltskonto“.',
      );
      // Vor dem Anfang des alten Kontos zählt es nicht.
      expect(
        wechsel(ohneNeuAnfang: true, altAnfang: DateTime.utc(2026, 12)),
        'Wechselt das Konto von „Giro Alltag“ zu „Haushaltskonto“.',
      );
    });

    test('aus einem eingelesenen Auszug, mit und ohne Tag des Einlesens', () {
      expect(
        wechsel(ohneAltAnfang: true, ohneNeuAnfang: true, ausAuszug: true),
        'Wechselt das Konto von „Giro Alltag“ zu „Haushaltskonto“. Sie steht im Auszug von '
        '„Giro Alltag“. Gehört sie wirklich zu einem anderen Konto?',
      );
      expect(
        wechsel(
          ohneAltAnfang: true,
          ohneNeuAnfang: true,
          ausAuszug: true,
          eingelesenAm: DateTime.utc(2026, 11, 16),
        ),
        'Wechselt das Konto von „Giro Alltag“ zu „Haushaltskonto“. Sie steht im Auszug von '
        '„Giro Alltag“ (eingelesen am 16.11.2026). Gehört sie wirklich zu einem anderen Konto?',
      );
      // Ohne ausAuszug zählt der Tag des Einlesens nicht.
      expect(
        wechsel(ohneAltAnfang: true, ohneNeuAnfang: true, eingelesenAm: DateTime.utc(2026)),
        'Wechselt das Konto von „Giro Alltag“ zu „Haushaltskonto“.',
      );
    });

    test('alle Zusätze stehen in fester Reihenfolge', () {
      expect(
        wechsel(
          datum: DateTime.utc(2026, 5, 12),
          zahlung: true,
          ausAuszug: true,
          eingelesenAm: DateTime.utc(2026, 5, 20),
          gezahltVonBleibt: 'Gemeinsam',
          gegenkontoEntfernt: true,
          gegenbuchungBleibt: (konto: 'Haushaltskonto', datum: DateTime.utc(2026, 5, 13)),
        ),
        'Wechselt das Konto: Der Kontostand von „Giro Alltag“ steigt ab dem 12.05.2026 um '
        '300,00 €. Die Zahlung liegt vor dem Anfangsstand von „Haushaltskonto“ '
        '(01.07.2026) und zählt dort nicht zum Kontostand. Sie steht im Auszug von „Giro '
        'Alltag“ (eingelesen am 20.05.2026). Gehört sie wirklich zu einem anderen Konto? '
        '„Gezahlt von“ bleibt „Gemeinsam“ – ändere es bei Bedarf selbst. Das Gegenkonto '
        '„Haushaltskonto“ wird entfernt, weil es jetzt das Konto selbst ist. Die '
        'Gegenbuchung auf „Haushaltskonto“ vom 13.05.2026 bleibt, wie sie ist.',
      );
    });
  });

  group('Umstellung und Gegenkonto', () {
    test('umgestellttext mit und ohne Gegenkonto und Kategorie', () {
      expect(
        umgestellttext(
          vorherTyp: 'Ausgabe',
          vorherKategorie: 'Sparen & Vorsorge',
          gegenkonto: 'Tagesgeld Beispielbank',
        ),
        'Umgestellt aus „Ausgabe“ unter „Sparen & Vorsorge“ – jetzt Umbuchung auf '
        '„Tagesgeld Beispielbank“.',
      );
      expect(
        umgestellttext(vorherTyp: 'Ausgabe', vorherKategorie: 'Sparen & Vorsorge'),
        'Umgestellt aus „Ausgabe“ unter „Sparen & Vorsorge“ – jetzt Umbuchung.',
      );
      expect(
        umgestellttext(vorherTyp: 'Einnahme', gegenkonto: 'Tagesgeld Beispielbank'),
        'Umgestellt aus „Einnahme“ – jetzt Umbuchung auf „Tagesgeld Beispielbank“.',
      );
      expect(
        umgestellttext(vorherTyp: 'Einnahme', vorherKategorie: ''),
        'Umgestellt aus „Einnahme“ – jetzt Umbuchung.',
      );
      expect(
        umgestellttext(
          vorherTyp: 'Erstattung',
          vorherKategorie: 'Lebensmittel',
          gegenkonto: 'Visa Beispielbank',
          zugang: true,
        ),
        'Umgestellt aus „Erstattung“ unter „Lebensmittel“ – jetzt Umbuchung von '
        '„Visa Beispielbank“.',
      );
    });

    test('umgestelltZusatz in allen vier Fällen', () {
      expect(
        umgestelltZusatz(gegenbuchungKonto: 'Tagesgeld Beispielbank', stichwort: 'SPARPLAN'),
        'Die Gegenbuchung auf „Tagesgeld Beispielbank“ und das Stichwort „SPARPLAN“ bleiben, '
        'wie sie sind.',
      );
      expect(
        umgestelltZusatz(gegenbuchungKonto: 'Tagesgeld Beispielbank'),
        'Die Gegenbuchung auf „Tagesgeld Beispielbank“ bleibt, wie sie ist.',
      );
      expect(
        umgestelltZusatz(stichwort: 'SPARPLAN'),
        'Das Stichwort „SPARPLAN“ bleibt, wie es ist.',
      );
      expect(umgestelltZusatz(), isNull);
    });

    test('umgestelltTooltip mit und ohne Kategorie', () {
      expect(
        umgestelltTooltip(vorherTyp: 'Ausgabe', vorherKategorie: 'Sparen & Vorsorge'),
        'Umgestellt aus „Ausgabe“ unter „Sparen & Vorsorge“. Öffne die Buchung, um das '
        'rückgängig zu machen.',
      );
      expect(
        umgestelltTooltip(vorherTyp: 'Ausgabe'),
        'Umgestellt aus „Ausgabe“. Öffne die Buchung, um das rückgängig zu machen.',
      );
    });

    test('gegenkontozeile: an, von, leer, 0 und unbekannt', () {
      KontoZeile konto(int id, String name) => KontoZeile(
            id: id,
            name: name,
            art: kontoartTagesgeld,
            inhaber: 'Gemeinsam',
            hauptkonto: false,
            bestand: false,
            position: id,
            kennung: '',
            notiz: '',
            geschlossenAm: DateTime.utc(2026, 3, 31),
          );
      final konten = [konto(1, 'Giro Alltag'), konto(4, 'Tagesgeld Beispielbank')];
      expect(
        gegenkontozeile(typ: buchungstypUmbuchungAbgang, gegenkontoId: 4, konten: konten),
        'an Tagesgeld Beispielbank',
      );
      expect(
        gegenkontozeile(typ: buchungstypAusgabe, gegenkontoId: 4, konten: konten),
        'an Tagesgeld Beispielbank',
      );
      expect(
        gegenkontozeile(typ: buchungstypUmbuchungZugang, gegenkontoId: 1, konten: konten),
        'von Giro Alltag',
      );
      expect(gegenkontozeile(typ: buchungstypUmbuchungAbgang, gegenkontoId: null, konten: konten),
          isNull);
      expect(gegenkontozeile(typ: buchungstypUmbuchungAbgang, gegenkontoId: 0, konten: konten),
          isNull);
      expect(
        gegenkontozeile(typ: buchungstypUmbuchungAbgang, gegenkontoId: 99, konten: konten),
        'an unbekanntes Konto',
      );
      expect(
        gegenkontozeile(typ: buchungstypEinnahme, gegenkontoId: 99, konten: konten),
        'von unbekanntem Konto',
      );
    });

    test('gegenbuchungBleibtText', () {
      expect(
        gegenbuchungBleibtText(
          konto: 'Tagesgeld Beispielbank',
          datum: DateTime.utc(2026, 11, 3),
          betrag: -300,
        ),
        'Die Gegenbuchung auf „Tagesgeld Beispielbank“ vom 03.11.2026 über 300,00 € '
        'bleibt, wie sie ist – ändere sie bei Bedarf selbst.',
      );
    });
  });
}
