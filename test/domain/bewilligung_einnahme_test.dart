// Bewilligte Leistungen und die verknüpfte Einnahme: verdeckte Enden und
// Hinweise. Dazu Überschneidung, Dauer, Reihenfolge und „Frühere“.
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

Bewilligung b(
  int id, {
  String art = 'wohngeld',
  DateTime? von,
  DateTime? bis,
  DateTime? antrag,
  DateTime? bescheid,
  int? einnahme,
}) =>
    Bewilligung(
      id: id,
      artText: art,
      von: von,
      bis: bis,
      beantragtAm: antrag,
      bescheidVom: bescheid,
      einnahmeId: einnahme,
    );

void main() {
  final anfang = tag(2027, 1, 1);
  final ende = tag(2027, 12, 31);

  group('Verdeckte Enden', () {
    test('Einnahme und Ende der Bewilligung, auf den Tag', () {
      final enden = verdeckteEinnahmeEnden([b(3, von: anfang, bis: ende, einnahme: 11)]);
      expect(enden, {(einnahmeId: 11, ende: ende)});
      expect(enden.contains((einnahmeId: 11, ende: tag(2027, 12, 30))), isFalse);
    });

    test('nichts ohne Einnahme, ohne Zeitraum und bei unbekannter Leistung', () {
      expect(
        verdeckteEinnahmeEnden([
          b(1, von: anfang, bis: ende),
          b(2, bis: ende, einnahme: 11),
          b(3, antrag: anfang, einnahme: 11),
          b(4, art: 'bafoeg', von: anfang, bis: ende, einnahme: 11),
        ]),
        isEmpty,
      );
    });

    test('ein Folgebescheid gibt nur das Ende seiner Einnahme frei', () {
      final folge = b(8, von: tag(2028, 1, 1), bis: tag(2028, 12, 31), einnahme: 12);
      expect(
        verdeckteEinnahmeEnden([
          b(3, von: anfang, bis: ende, einnahme: 11),
          b(5, von: anfang, bis: ende, einnahme: 12),
          folge,
        ]),
        {(einnahmeId: 11, ende: ende), (einnahmeId: 12, ende: tag(2028, 12, 31))},
      );
    });
  });

  group('Hinweise', () {
    List<String> hinweise({
      Bewilligung? bewilligung,
      double? bewilligt = 180,
      double? monatswert = 180,
      bool gilt = true,
      DateTime? beginn,
      DateTime? bis,
      bool mehrere = false,
      bool folgebescheid = false,
      DateTime? stichtag,
    }) =>
        [
          for (final satz in einnahmehinweise(
            bewilligung: bewilligung ?? b(3, von: anfang, bis: ende, einnahme: 11),
            einnahme: Einnahmestand(
              name: 'Wohngeld',
              monatswert: monatswert,
              gilt: gilt,
              beginn: beginn,
              ende: bis,
            ),
            bewilligteSumme: bewilligt,
            mehrere: mehrere,
            folgebescheid: folgebescheid,
            stichtag: stichtag ?? tag(2027, 6, 15),
          ))
            // Vor dem „€“ steht ein geschütztes Leerzeichen.
            satz.replaceAll('\u00A0', ' '),
        ];

    test('Betrag, läuft', () {
      expect(hinweise(bewilligt: 210), [
        'Bewilligt sind 210,00 € im Monat, in den Einnahmen stehen 180,00 €.',
      ]);
      expect(hinweise(monatswert: 2160 / 12), isEmpty);
      // Verglichen wird auf den Cent.
      expect(hinweise(monatswert: 180.004), isEmpty);
      expect(hinweise(monatswert: 180.01), hasLength(1));
      expect(hinweise(bewilligt: 0), [
        'Bewilligt sind 0,00 € im Monat, in den Einnahmen stehen 180,00 €.',
      ]);
    });

    test('Monatswert auf einem halben Cent: gezeigt wird, was verglichen ist', () {
      expect(hinweise(bewilligt: 50.01, monatswert: 600.06 / 12), isEmpty);
      expect(hinweise(bewilligt: 50, monatswert: 600.06 / 12), [
        'Bewilligt sind 50,00 € im Monat, in den Einnahmen stehen 50,01 €.',
      ]);
      // Nie zweimal derselbe Betrag, gleich wie gerundet wird.
      final betraege = RegExp(r'[\d.]+,\d\d');
      for (var cent = 60000; cent < 63000; cent++) {
        final monatswert = cent / 100 / 12;
        for (final bewilligt in [cent ~/ 12 / 100, (cent ~/ 12 + 1) / 100]) {
          for (final satz in hinweise(bewilligt: bewilligt, monatswert: monatswert)) {
            final genannt = [for (final t in betraege.allMatches(satz)) t[0]];
            expect(genannt, hasLength(2));
            expect(genannt.toSet(), hasLength(2), reason: '$cent: $satz');
          }
        }
      }
    });

    test('Betrag, künftig', () {
      expect(
        hinweise(
          bewilligung: b(3, von: tag(2027, 7, 1), bis: ende, einnahme: 11),
          bewilligt: 210,
        ),
        [
          'Bewilligt sind ab 01.07.2027 210,00 € im Monat, '
              'in den Einnahmen stehen dann 180,00 €.',
        ],
      );
    });

    test('mehrere Bewilligungen zusammen', () {
      expect(hinweise(bewilligt: 200, monatswert: 200, mehrere: true), isEmpty);
      expect(hinweise(bewilligt: 270, mehrere: true), [
        'Zusammen bewilligt sind 270,00 € im Monat, in den Einnahmen stehen 180,00 €.',
      ]);
      expect(
        hinweise(
          bewilligung: b(3, von: tag(2027, 7, 1), bis: ende, einnahme: 11),
          bewilligt: 270,
          mehrere: true,
        ),
        [
          'Zusammen bewilligt sind ab 01.07.2027 270,00 € im Monat, '
              'in den Einnahmen stehen dann 180,00 €.',
        ],
      );
    });

    test('kein Vergleich ohne Betrag, ohne Intervall und solange die Einnahme nicht gilt', () {
      expect(hinweise(bewilligt: null), isEmpty);
      expect(hinweise(bewilligt: 210, monatswert: null), isEmpty);
      expect(hinweise(bewilligt: 210, monatswert: double.infinity), isEmpty);
      expect(hinweise(bewilligt: 210, gilt: false), isEmpty);
    });

    test('Beginn nach Monaten', () {
      expect(hinweise(beginn: tag(2027, 1, 15)), isEmpty);
      expect(hinweise(beginn: tag(2026, 3, 1)), isEmpty);
      expect(hinweise(beginn: tag(2027, 3, 1)), [
        'Die Einnahme beginnt erst am 01.03.2027, bewilligt ist ab 01.01.2027.',
      ]);
    });

    test('Ende zu früh, nach Monaten', () {
      expect(hinweise(bis: tag(2027, 12, 30)), isEmpty);
      expect(hinweise(bis: tag(2027, 10, 31), stichtag: tag(2027, 10, 31)), [
        'Die Einnahme endet schon am 31.10.2027, bewilligt ist bis 31.12.2027.',
      ]);
      expect(hinweise(bis: tag(2027, 10, 31), stichtag: tag(2027, 11, 1), gilt: false), [
        'Die Einnahme endete am 31.10.2027, bewilligt ist bis 31.12.2027.',
      ]);
    });

    test('Ende zu spät, solange kein Folgebescheid da ist', () {
      expect(hinweise(bis: tag(2028, 6, 30)), [
        'Die Einnahme ist bis 30.06.2028 eingetragen, bewilligt ist bis 31.12.2027.',
      ]);
      expect(hinweise(bis: tag(2028, 6, 30), folgebescheid: true), isEmpty);
      expect(hinweise(bis: tag(2027, 10, 31), folgebescheid: true), hasLength(1));
      expect(hinweise(), isEmpty);
    });

    test('nur solange die Bewilligung läuft oder bevorsteht', () {
      List<String> alles(Bewilligung x, {DateTime? stichtag}) => hinweise(
            bewilligung: x,
            bewilligt: 210,
            beginn: tag(2029, 1, 1),
            bis: tag(2029, 6, 30),
            stichtag: stichtag,
          );
      expect(alles(b(3, von: anfang, bis: ende)), hasLength(3));
      expect(alles(b(3, von: anfang, bis: ende), stichtag: ende), hasLength(3));
      expect(alles(b(3, von: anfang, bis: ende), stichtag: tag(2028, 1, 1)), isEmpty);
      expect(alles(b(3, antrag: anfang)), isEmpty);
      expect(alles(b(3, bescheid: anfang)), isEmpty);
      expect(alles(b(3, art: 'bafoeg', von: anfang, bis: ende)), isEmpty);
    });
  });

  test('länger als 24 Monate', () {
    expect(laengerAls24Monate(anfang, tag(2028, 12, 31)), isFalse);
    expect(laengerAls24Monate(anfang, tag(2029, 1, 1)), isTrue);
  });

  test('länger als 24 Monate: Beginn am Schalttag und am Monatsende', () {
    // Den 29.02. gibt es zwei Jahre später nicht: Genau 24 Monate enden am 28.02.
    final schalttag = tag(2028, 2, 29);
    expect(laengerAls24Monate(schalttag, tag(2030, 2, 27)), isFalse);
    expect(laengerAls24Monate(schalttag, tag(2030, 2, 28)), isFalse);
    expect(laengerAls24Monate(schalttag, tag(2030, 3, 1)), isTrue);
    // Der Tag davor und der Tag danach rechnen wie jeder andere Beginn.
    expect(laengerAls24Monate(tag(2028, 2, 28), tag(2030, 2, 27)), isFalse);
    expect(laengerAls24Monate(tag(2028, 2, 28), tag(2030, 2, 28)), isTrue);
    expect(laengerAls24Monate(tag(2028, 3, 1), tag(2030, 2, 28)), isFalse);
    expect(laengerAls24Monate(tag(2028, 3, 1), tag(2030, 3, 1)), isTrue);
    // Ein Beginn am 28.02. vor einem Schaltjahr: Der 29.02. zwei Jahre später
    // liegt schon hinter den 24 Monaten.
    expect(laengerAls24Monate(tag(2026, 2, 28), tag(2028, 2, 27)), isFalse);
    expect(laengerAls24Monate(tag(2026, 2, 28), tag(2028, 2, 28)), isTrue);
    expect(laengerAls24Monate(tag(2026, 2, 28), tag(2028, 2, 29)), isTrue);
    // Monatsletzter mit 31 Tagen und eine Uhrzeit am Tag ändern nichts.
    expect(laengerAls24Monate(tag(2027, 8, 31), tag(2029, 8, 30)), isFalse);
    expect(laengerAls24Monate(tag(2027, 8, 31), tag(2029, 8, 31)), isTrue);
    expect(
      laengerAls24Monate(DateTime(2028, 2, 29, 13), DateTime(2030, 2, 28, 23, 59)),
      isFalse,
    );
  });

  test('Überschneidung ab einem gemeinsamen Tag', () {
    final vorhanden = b(3, von: anfang, bis: ende);
    int? mit(List<Bewilligung> alle, DateTime von, DateTime bis, {int? ausser}) => ueberschneidung(
          alle,
          art: Bewilligungsart.wohngeld,
          von: von,
          bis: bis,
          ausser: ausser,
        )?.id;
    expect(mit([vorhanden], ende, tag(2028, 12, 31)), 3);
    expect(mit([vorhanden], tag(2028, 1, 1), tag(2028, 12, 31)), isNull);
    expect(mit([vorhanden], tag(2026, 1, 1), anfang), 3);
    expect(mit([vorhanden], tag(2026, 1, 1), tag(2026, 12, 31)), isNull);
    expect(mit([vorhanden], anfang, ende, ausser: 3), isNull);
    expect(mit([b(4, art: 'kinderzuschlag', von: anfang, bis: ende)], anfang, ende), isNull);
    expect(mit([b(4, von: anfang)], anfang, ende), isNull);
    // Bei mehreren die mit dem frühesten Beginn.
    expect(mit([vorhanden, b(4, von: tag(2026, 7, 1), bis: tag(2027, 6, 30))], anfang, ende), 4);
  });

  test('Reihenfolge der Karte', () {
    final alle = [
      b(1, art: 'bafoeg', von: anfang, bis: ende),
      b(2, bescheid: tag(2027, 2, 1)),
      b(3, von: anfang),
      b(4, bescheid: tag(2027, 3, 1)),
      b(5, von: tag(2025, 1, 1), bis: tag(2025, 12, 31)),
      b(6, von: tag(2026, 1, 1), bis: tag(2026, 12, 31)),
      b(7, antrag: tag(2027, 5, 1)),
      b(8, antrag: tag(2027, 6, 1)),
      b(9, von: tag(2028, 7, 1), bis: tag(2028, 12, 31)),
      b(10, von: tag(2028, 1, 1), bis: tag(2028, 6, 30)),
      b(12, von: anfang, bis: ende),
      b(11, von: anfang, bis: ende),
      b(13, art: 'kinderzuschlag', von: anfang, bis: tag(2027, 8, 31)),
      b(14, art: 'anderes', antrag: anfang),
    ];
    expect(
      [for (final x in bewilligungenSortiert(alle, stichtag: tag(2027, 6, 15))) x.id],
      [13, 11, 12, 10, 9, 8, 7, 6, 5, 4, 2, 3, 1, 14],
    );
  });

  group('Frühere', () {
    bool frueher(
      Bewilligung x,
      DateTime stichtag, {
      bool folgebescheid = false,
      bool unklar = false,
      bool antragErledigt = false,
    }) =>
        istFruehere(
          x,
          folgebescheid: folgebescheid,
          unklar: unklar,
          antragErledigt: antragErledigt,
          stichtag: stichtag,
        );

    test('30 Tage nach dem letzten Tag der Stufen', () {
      final wohngeld = b(3, von: anfang, bis: tag(2027, 6, 30));
      expect(frueher(wohngeld, tag(2027, 8, 30)), isFalse);
      expect(frueher(wohngeld, tag(2027, 8, 31)), isTrue);
      final kinderzuschlag = b(3, art: 'kinderzuschlag', von: anfang, bis: tag(2027, 8, 31));
      expect(frueher(kinderzuschlag, tag(2027, 10, 30)), isFalse);
      expect(frueher(kinderzuschlag, tag(2027, 10, 31)), isTrue);
      final geld = b(3, art: 'grundsicherungsgeld', von: anfang, bis: tag(2027, 3, 31));
      expect(frueher(geld, tag(2027, 5, 30)), isFalse);
      expect(frueher(geld, tag(2027, 5, 31)), isTrue);
      final alter = b(3, art: 'grundsicherung_alter', von: anfang, bis: ende);
      expect(frueher(alter, tag(2028, 1, 30)), isFalse);
      expect(frueher(alter, tag(2028, 1, 31)), isTrue);
    });

    test('mit eindeutigem Folgebescheid schon am Tag nach dem Ende', () {
      final x = b(3, von: anfang, bis: tag(2027, 6, 30));
      expect(frueher(x, tag(2027, 6, 30), folgebescheid: true), isFalse);
      expect(frueher(x, tag(2027, 7, 1), folgebescheid: true), isTrue);
      expect(frueher(x, tag(2027, 7, 1), folgebescheid: true, unklar: true), isFalse);
      expect(frueher(x, tag(2027, 8, 31), folgebescheid: true, unklar: true), isTrue);
    });

    test('ein Bescheid ohne Zeitraum nach zwölf Monaten', () {
      final stichtag = tag(2027, 3, 15);
      expect(frueher(b(3, bescheid: tag(2026, 3, 14)), stichtag), isTrue);
      expect(frueher(b(3, bescheid: tag(2026, 3, 15)), stichtag), isFalse);
      expect(frueher(b(3), stichtag), isFalse);
    });

    test('ein Antrag nur, wenn er erledigt ist', () {
      final x = b(3, antrag: tag(2027, 1, 10));
      expect(frueher(x, tag(2027, 6, 1)), isFalse);
      expect(frueher(x, tag(2027, 6, 1), antragErledigt: true), isTrue);
    });

    test('Unvollständiges und Unbekanntes nie', () {
      final spaet = tag(2035, 1, 1);
      expect(frueher(b(3, von: anfang, bescheid: anfang), spaet), isFalse);
      expect(frueher(b(3, art: 'bafoeg', von: anfang, bis: ende), spaet), isFalse);
    });
  });

  test('Wohngeldbescheid von vor 2027', () {
    bool vorher({
      DateTime? bescheid,
      DateTime? bis,
      String art = 'wohngeld',
      DateTime? stichtag,
    }) =>
        bescheidVorNeuemRecht(
          b(3, art: art, von: tag(2026, 7, 1), bis: bis ?? tag(2027, 6, 30), bescheid: bescheid),
          stichtag: stichtag ?? tag(2026, 12, 15),
        );
    final vom = tag(2026, 12, 1);
    expect(vorher(bescheid: vom), isTrue);
    expect(vorher(bescheid: tag(2026, 12, 31)), isTrue);
    expect(vorher(bescheid: tag(2027, 1, 1)), isFalse);
    expect(vorher(), isFalse);
    expect(vorher(bescheid: vom, bis: tag(2026, 12, 31)), isFalse);
    expect(vorher(bescheid: vom, bis: tag(2027, 1, 1)), isTrue);
    // Künftig ja, abgelaufen nein, andere Leistungen nie.
    expect(vorher(bescheid: tag(2026, 6, 1), stichtag: tag(2026, 6, 15)), isTrue);
    expect(vorher(bescheid: vom, stichtag: tag(2027, 6, 30)), isTrue);
    expect(vorher(bescheid: vom, stichtag: tag(2027, 7, 1)), isFalse);
    expect(vorher(bescheid: vom, art: 'kinderzuschlag'), isFalse);
  });
}
