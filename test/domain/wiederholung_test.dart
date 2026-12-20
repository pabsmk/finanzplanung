import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/termine/wiederholung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

final stichtag = tag(2026, 12, 3);

/// Vorkommen im Fenster der Terminliste: 30 Tage zurück bis zum Ende der
/// Vorschau.
List<DateTime> imFenster({
  required DateTime erstes,
  required int? monate,
  DateTime? bis,
  DateTime? am,
  int vorschau = 24,
}) =>
    vorkommenImFenster(
      erstes: erstes,
      monate: monate,
      wiederholenBis: bis,
      fensterVon: plusTage(am ?? stichtag, -rueckschauTage),
      fensterBis: edate(am ?? stichtag, vorschau),
    );

/// Die Terminliste einer Reihe vor dem Zuschnitt je Reihe; abgehakte
/// Vorkommen fehlen schon.
Terminliste rohliste({
  required DateTime erstes,
  required int? monate,
  DateTime? bis,
  DateTime? am,
  Set<DateTime> erledigt = const {},
}) =>
    berechneTermine(
      stichtag: am ?? stichtag,
      horizontMonate: 24,
      eintraege: [
        for (final d in imFenster(erstes: erstes, monate: monate, bis: bis, am: am))
          if (!erledigt.contains(d))
            Termineintrag.eigener(
              id: 7,
              datum: d,
              termin: 'Zählerstand notieren',
              bereich: 'Wohnen',
            ),
      ],
    );

List<(DateTime, int)> tageDerListe(Terminliste liste) => [
      for (final t in liste.termine) (t.datum, t.tage),
    ];

void main() {
  group('Vorkommen', () {
    test('ohne Abstand, mit 0 oder negativ ist ein Termin einmalig – „bis“ wirkt nicht', () {
      for (final monate in [null, 0, -3]) {
        expect(wiederholt(monate), isFalse, reason: '$monate');
        for (final bis in [null, tag(2026, 1, 1), tag(2030, 1, 1)]) {
          expect(
            vorkommenImFenster(
              erstes: tag(2027, 3, 15),
              monate: monate,
              wiederholenBis: bis,
              fensterVon: tag(2027, 1, 1),
              fensterBis: tag(2030, 12, 31),
            ),
            [tag(2027, 3, 15)],
            reason: '$monate bis $bis',
          );
        }
      }
      expect(wiederholt(1), isTrue);
      expect(wiederholt(hoechsterAbstandMonate), isTrue);
    });

    test('jedes Vorkommen zählt vom ersten Datum aus, auch über den Februar', () {
      expect([for (var k = 0; k < 5; k++) vorkommenNr(tag(2027, 1, 31), 1, k)], [
        tag(2027, 1, 31),
        tag(2027, 2, 28),
        tag(2027, 3, 31),
        tag(2027, 4, 30),
        tag(2027, 5, 31),
      ]);
      // Eine Uhrzeit am ersten Datum ändert den Tag nicht.
      expect(vorkommenNr(DateTime(2027, 1, 31, 14, 30), 1, 1), tag(2027, 2, 28));
    });

    test('Monatsende: monatlich ab 31.01.2027 bis Ende Mai', () {
      expect(
        vorkommenImFenster(
          erstes: tag(2027, 1, 31),
          monate: 1,
          wiederholenBis: null,
          fensterVon: tag(2027, 1, 1),
          fensterBis: tag(2027, 5, 31),
        ),
        [tag(2027, 1, 31), tag(2027, 2, 28), tag(2027, 3, 31), tag(2027, 4, 30), tag(2027, 5, 31)],
      );
      expect(
        vorkommenImFenster(
          erstes: tag(2026, 11, 30),
          monate: 3,
          wiederholenBis: null,
          fensterVon: tag(2026, 12, 1),
          fensterBis: tag(2027, 5, 31),
        ),
        [tag(2027, 2, 28), tag(2027, 5, 30)],
      );
    });

    test('Schaltjahr: jährlich ab 29.02.2028', () {
      expect(
        vorkommenImFenster(
          erstes: tag(2028, 2, 29),
          monate: 12,
          wiederholenBis: null,
          fensterVon: tag(2029, 1, 1),
          fensterBis: tag(2032, 12, 31),
        ),
        [tag(2029, 2, 28), tag(2030, 2, 28), tag(2031, 2, 28), tag(2032, 2, 29)],
      );
    });

    test('ein Start vor Jahren liefert nur die Vorkommen im Fenster', () {
      expect(imFenster(erstes: tag(2019, 3, 15), monate: 24), [tag(2027, 3, 15)]);

      final seit1900 = vorkommenImFenster(
        erstes: tag(1900, 1, 1),
        monate: 1,
        wiederholenBis: null,
        fensterVon: tag(2026, 11, 3),
        fensterBis: tag(2028, 12, 3),
      );
      expect(seit1900, hasLength(25));
      expect(seit1900.first, tag(2026, 12, 1));
      expect(seit1900.last, tag(2028, 12, 1));
    });

    test('Start 1990, monatlich: die Rechnung springt ins Fenster, statt zu zählen', () {
      final seit1990 = imFenster(erstes: tag(1990, 1, 31), monate: 1);
      expect(seit1990, hasLength(25));
      expect(seit1990.take(4), [
        tag(2026, 11, 30),
        tag(2026, 12, 31),
        tag(2027, 1, 31),
        tag(2027, 2, 28),
      ]);
      expect(seit1990.last, tag(2028, 11, 30));
      expect(
        naechstesVorkommen(erstes: tag(1990, 1, 31), monate: 1, wiederholenBis: null, ab: stichtag),
        tag(2026, 12, 31),
      );
    });

    test('ein Start vor 200000 Jahren kostet nicht mehr als einer im Vorjahr', () {
      final uralt = DateTime.utc(-200000, 1, 1);
      final uhr = Stopwatch()..start();
      final fenster = imFenster(erstes: uralt, monate: 1);
      final naechstes = naechstesVorkommen(
        erstes: uralt,
        monate: 1,
        wiederholenBis: null,
        ab: stichtag,
      );
      final uebersicht = uebersichtsdatum(
        erstes: uralt,
        monate: 1,
        wiederholenBis: null,
        stichtag: stichtag,
      );
      final text = wiederholungshinweis(
        erstes: uralt,
        monate: 1,
        wiederholenBis: null,
        stichtag: stichtag,
      );
      uhr.stop();

      expect(fenster, hasLength(25));
      expect(fenster.first, tag(2026, 12, 1));
      expect(naechstes, tag(2027, 1, 1));
      expect(uebersicht, tag(2027, 1, 1));
      expect(text, 'Nächster Termin: 01.01.2027 · dazu überfällig: 01.12.2026');
      // Vom ersten Datum an gezählt bräuchte jeder dieser Aufrufe gut zwei
      // Millionen Schritte, zusammen mehrere Sekunden.
      expect(uhr.elapsedMilliseconds, lessThan(2000));
    });

    test('ein Start in der Zukunft hat nichts davor', () {
      final ab = imFenster(erstes: tag(2027, 6, 1), monate: 1);
      expect(ab.first, tag(2027, 6, 1));
      expect(ab, hasLength(19));
      expect(
        vorkommenImFenster(
          erstes: tag(2027, 6, 1),
          monate: 1,
          wiederholenBis: null,
          fensterVon: tag(2027, 1, 1),
          fensterBis: tag(2027, 5, 31),
        ),
        isEmpty,
      );
    });

    test('„bis“ zählt einschließlich', () {
      List<DateTime> jaehrlich(DateTime bis) => vorkommenImFenster(
            erstes: tag(2023, 11, 10),
            monate: 12,
            wiederholenBis: bis,
            fensterVon: tag(2023, 1, 1),
            fensterBis: tag(2030, 12, 31),
          );
      expect(jaehrlich(tag(2026, 11, 10)), [
        tag(2023, 11, 10),
        tag(2024, 11, 10),
        tag(2025, 11, 10),
        tag(2026, 11, 10),
      ]);
      expect(jaehrlich(tag(2026, 11, 9)).last, tag(2025, 11, 10));
    });

    test('ein „bis“ vor dem ersten Datum lässt genau das erste Vorkommen stehen', () {
      expect(
        vorkommenImFenster(
          erstes: tag(2023, 11, 10),
          monate: 12,
          wiederholenBis: tag(2020, 1, 1),
          fensterVon: tag(2023, 1, 1),
          fensterBis: tag(2030, 12, 31),
        ),
        [tag(2023, 11, 10)],
      );
      expect(
        letztesVorkommen(erstes: tag(2023, 11, 10), monate: 12, wiederholenBis: tag(2020, 1, 1)),
        tag(2023, 11, 10),
      );
    });

    test('Fenstergrenzen: 30 Tage zurück und der letzte Vorschautag gehören dazu', () {
      // Jährliche Reihen, damit im Fenster höchstens zwei Vorkommen liegen.
      expect(imFenster(erstes: tag(2025, 11, 3), monate: 12).first, tag(2026, 11, 3));
      expect(imFenster(erstes: tag(2025, 11, 2), monate: 12).first, tag(2027, 11, 2));
      expect(imFenster(erstes: tag(2026, 12, 3), monate: 12).last, tag(2028, 12, 3));
      expect(imFenster(erstes: tag(2026, 12, 4), monate: 12).last, tag(2027, 12, 4));
      expect(imFenster(erstes: tag(2027, 6, 3), monate: 12, vorschau: 6), [tag(2027, 6, 3)]);
      expect(imFenster(erstes: tag(2027, 6, 4), monate: 12, vorschau: 6), isEmpty);

      // Dieselben Grenzen wie die Vorschau der Terminliste.
      final roh = rohliste(erstes: tag(2025, 11, 3), monate: 1);
      expect(roh.termine.first.tage, -rueckschauTage);
      expect(roh.termine.last.datum, tag(2028, 12, 3));
      expect(roh.termine, hasLength(imFenster(erstes: tag(2025, 11, 3), monate: 1).length));
    });

    test('große Abstände: 120 und 240 Monate', () {
      expect(imFenster(erstes: tag(2017, 6, 30), monate: 120), [tag(2027, 6, 30)]);
      expect(
        vorkommenImFenster(
          erstes: tag(2008, 2, 29),
          monate: hoechsterAbstandMonate,
          wiederholenBis: null,
          fensterVon: tag(2009, 1, 1),
          fensterBis: tag(2050, 12, 31),
        ),
        [tag(2028, 2, 29), tag(2048, 2, 29)],
      );
      // Im Monat von „bis“ fiele das Vorkommen einen Tag zu spät.
      expect(
        letztesVorkommen(
          erstes: tag(2008, 2, 29),
          monate: hoechsterAbstandMonate,
          wiederholenBis: tag(2048, 2, 28),
        ),
        tag(2028, 2, 29),
      );
    });

    test('ein Abstand über 240 Monate rechnet wie jeder andere', () {
      expect(wiederholt(300), isTrue);
      expect(vorkommenNr(tag(2000, 1, 1), 300, 1), tag(2025, 1, 1));
      expect(
        naechstesVorkommen(
          erstes: tag(2000, 1, 1),
          monate: 300,
          wiederholenBis: null,
          ab: stichtag,
        ),
        tag(2050, 1, 1),
      );
    });

    test('ein unsinnig großer Abstand aus der Datenbank endet am 31.12.9999', () {
      for (final monate in [100000, 3300000, 1000000000, 1 << 62]) {
        final r = 'monate $monate';
        expect(imFenster(erstes: tag(2020, 1, 1), monate: monate), isEmpty, reason: r);
        expect(
          naechstesVorkommen(
            erstes: tag(2020, 1, 1),
            monate: monate,
            wiederholenBis: null,
            ab: stichtag,
          ),
          isNull,
          reason: r,
        );
        expect(
          uebersichtsdatum(
            erstes: tag(2020, 1, 1),
            monate: monate,
            wiederholenBis: null,
            stichtag: stichtag,
          ),
          tag(2020, 1, 1),
          reason: r,
        );
        expect(
          letztesVorkommen(erstes: tag(2020, 1, 1), monate: monate, wiederholenBis: null),
          isNull,
          reason: r,
        );
        expect(
          letztesVorkommen(
            erstes: tag(2020, 1, 1),
            monate: monate,
            wiederholenBis: tag(50000, 1, 1),
          ),
          tag(2020, 1, 1),
          reason: r,
        );
        expect(
          wiederholungshinweis(
            erstes: tag(2020, 1, 1),
            monate: monate,
            wiederholenBis: null,
            stichtag: stichtag,
          ),
          'Die Wiederholung ist vorbei – letzter Termin am 01.01.2020',
          reason: r,
        );
      }

      // Monatlich am Kalenderende: der 15.12.9999 ist das letzte Vorkommen.
      final spaet = tag(9999, 12, 20);
      expect(
        vorkommenImFenster(
          erstes: tag(9999, 10, 15),
          monate: 1,
          wiederholenBis: null,
          fensterVon: tag(9999, 1, 1),
          fensterBis: tag(10001, 1, 1),
        ),
        [tag(9999, 10, 15), tag(9999, 11, 15), tag(9999, 12, 15)],
      );
      expect(
        naechstesVorkommen(erstes: tag(9999, 10, 15), monate: 1, wiederholenBis: null, ab: spaet),
        isNull,
      );
      expect(
        uebersichtsdatum(
          erstes: tag(9999, 10, 15),
          monate: 1,
          wiederholenBis: null,
          stichtag: spaet,
        ),
        tag(9999, 12, 15),
      );
    });
  });

  group('nächstes, letztes Vorkommen und Übersichtsdatum', () {
    test('das nächste Vorkommen überspringt erledigte', () {
      DateTime? naechstes(DateTime ab, [Set<DateTime> erledigt = const {}]) => naechstesVorkommen(
            erstes: tag(2026, 1, 15),
            monate: 1,
            wiederholenBis: null,
            ab: ab,
            erledigt: erledigt,
          );
      expect(naechstes(stichtag), tag(2026, 12, 15));
      expect(naechstes(tag(2026, 12, 15)), tag(2026, 12, 15));
      expect(naechstes(stichtag, {tag(2026, 12, 15), tag(2027, 1, 15)}), tag(2027, 2, 15));
      // Haken vor dem Stichtag ändern nichts.
      expect(naechstes(stichtag, {tag(2026, 11, 15)}), tag(2026, 12, 15));
      expect(naechstes(tag(2025, 6, 1)), tag(2026, 1, 15));
    });

    test('Haken und Grenzen mit Uhrzeit zählen als ihr Kalendertag', () {
      expect(
        naechstesVorkommen(
          erstes: DateTime(2026, 1, 15, 23, 59),
          monate: 1,
          wiederholenBis: DateTime(2027, 1, 15, 1),
          ab: DateTime(2026, 12, 3, 22),
          erledigt: {DateTime(2026, 12, 15, 10)},
        ),
        tag(2027, 1, 15),
      );
      expect(
        uebersichtsdatum(
          erstes: tag(2026, 1, 15),
          monate: 1,
          wiederholenBis: null,
          stichtag: DateTime(2026, 12, 3, 23, 30),
          erledigt: {DateTime(2026, 12, 15, 10)},
        ),
        tag(2027, 1, 15),
      );
    });

    test('sind alle künftigen bis „bis“ erledigt, gilt das letzte Vorkommen', () {
      final erledigt = {tag(2027, 3, 15), tag(2029, 3, 15), tag(2031, 3, 15)};
      expect(
        naechstesVorkommen(
          erstes: tag(2019, 3, 15),
          monate: 24,
          wiederholenBis: tag(2031, 3, 15),
          ab: stichtag,
          erledigt: erledigt,
        ),
        isNull,
      );
      expect(
        letztesVorkommen(erstes: tag(2019, 3, 15), monate: 24, wiederholenBis: tag(2031, 3, 15)),
        tag(2031, 3, 15),
      );
      expect(
        uebersichtsdatum(
          erstes: tag(2019, 3, 15),
          monate: 24,
          wiederholenBis: tag(2031, 3, 15),
          stichtag: stichtag,
          erledigt: erledigt,
        ),
        tag(2031, 3, 15),
      );
    });

    test('eine Reihe ohne „bis“ hat kein letztes Vorkommen', () {
      expect(letztesVorkommen(erstes: tag(2019, 3, 15), monate: 24, wiederholenBis: null), isNull);
    });

    test('eine vorbei gegangene Reihe steht mit ihrem letzten Datum', () {
      expect(
        uebersichtsdatum(
          erstes: tag(2023, 11, 10),
          monate: 12,
          wiederholenBis: tag(2026, 11, 10),
          stichtag: stichtag,
        ),
        tag(2026, 11, 10),
      );
    });

    test('das Übersichtsdatum liegt auch hinter der Vorschau', () {
      expect(
        uebersichtsdatum(
          erstes: tag(2019, 3, 15),
          monate: 24,
          wiederholenBis: null,
          stichtag: tag(2027, 3, 1),
          erledigt: {tag(2027, 3, 15)},
        ),
        tag(2029, 3, 15),
      );
      expect(
        uebersichtsdatum(
          erstes: tag(2019, 3, 15),
          monate: 24,
          wiederholenBis: null,
          stichtag: stichtag,
        ),
        tag(2027, 3, 15),
      );
    });

    test('einmalig: das Datum, solange es offen und nicht vorbei ist', () {
      final datum = tag(2027, 3, 15);
      DateTime? naechstes({required DateTime ab, Set<DateTime> erledigt = const {}}) =>
          naechstesVorkommen(
            erstes: datum,
            monate: null,
            wiederholenBis: tag(2030, 1, 1),
            ab: ab,
            erledigt: erledigt,
          );
      expect(naechstes(ab: stichtag), datum);
      expect(naechstes(ab: datum), datum);
      expect(naechstes(ab: tag(2027, 3, 16)), isNull);
      expect(naechstes(ab: stichtag, erledigt: {datum}), isNull);
      expect(letztesVorkommen(erstes: datum, monate: 0, wiederholenBis: null), datum);
      expect(letztesVorkommen(erstes: datum, monate: 0, wiederholenBis: tag(2030, 1, 1)), datum);

      // Abgehakt oder vorbei: weiter das Datum.
      expect(
        uebersichtsdatum(
          erstes: datum,
          monate: null,
          wiederholenBis: null,
          stichtag: tag(2027, 3, 1),
          erledigt: {datum},
        ),
        datum,
      );
      expect(
        uebersichtsdatum(
          erstes: datum,
          monate: null,
          wiederholenBis: null,
          stichtag: tag(2027, 6, 1),
        ),
        datum,
      );
    });
  });

  group('wiederholungshinweis', () {
    String? hinweis({
      required DateTime erstes,
      required int? monate,
      DateTime? bis,
      DateTime? am,
      Set<DateTime> erledigt = const {},
    }) =>
        wiederholungshinweis(
          erstes: erstes,
          monate: monate,
          wiederholenBis: bis,
          stichtag: am ?? stichtag,
          erledigt: erledigt,
        );

    test('nächster Termin und das Überfällige einer Reihe mit altem Start', () {
      expect(
        hinweis(erstes: tag(2026, 1, 15), monate: 1),
        'Nächster Termin: 15.12.2026 · dazu überfällig: 15.11.2026',
      );
      expect(
        hinweis(erstes: tag(2026, 1, 15), monate: 1, erledigt: {tag(2026, 11, 15)}),
        'Nächster Termin: 15.12.2026',
      );
      expect(
        hinweis(erstes: tag(2027, 1, 1), monate: 1, am: tag(2027, 3, 3)),
        'Nächster Termin: 01.04.2027 · dazu überfällig: 01.02.2027, 01.03.2027',
      );
    });

    test('ein Haken mit Uhrzeit zählt als sein Kalendertag', () {
      expect(
        hinweis(
          erstes: tag(2026, 1, 15),
          monate: 1,
          am: DateTime(2026, 12, 3, 23, 30),
          erledigt: {DateTime(2026, 11, 15, 8)},
        ),
        'Nächster Termin: 15.12.2026',
      );
      expect(
        hinweis(
          erstes: tag(2026, 1, 15),
          monate: 1,
          erledigt: {DateTime(2026, 11, 15, 8), DateTime(2026, 12, 15, 10)},
        ),
        'Nächster Termin: 15.01.2027',
      );
    });

    test('überfällig sind die offenen Vorkommen der letzten 30 Tage, nicht das heutige', () {
      expect(
        hinweis(erstes: tag(2026, 11, 3), monate: 1),
        'Nächster Termin: 03.12.2026 · dazu überfällig: 03.11.2026',
      );
      expect(
        hinweis(erstes: tag(2026, 10, 2), monate: 1),
        'Nächster Termin: 02.01.2027 · dazu überfällig: 02.12.2026',
      );
    });

    test('ohne „bis“, mit „bis“ und am letzten Termin', () {
      expect(hinweis(erstes: tag(2019, 3, 15), monate: 24), 'Nächster Termin: 15.03.2027');
      expect(
        hinweis(erstes: tag(2019, 3, 15), monate: 24, bis: tag(2031, 3, 15)),
        'Nächster Termin: 15.03.2027 · letzter am 15.03.2031',
      );
      expect(
        hinweis(erstes: tag(2019, 3, 15), monate: 24, bis: tag(2027, 3, 15)),
        'Nächster Termin: 15.03.2027 · danach keiner mehr',
      );
      expect(
        hinweis(erstes: tag(2026, 1, 15), monate: 1, bis: tag(2027, 3, 15)),
        'Nächster Termin: 15.12.2026 · letzter am 15.03.2027 · dazu überfällig: 15.11.2026',
      );
      expect(hinweis(erstes: tag(2017, 6, 30), monate: 120), 'Nächster Termin: 30.06.2027');
    });

    test('Monatsende: der nächste Termin ist der 28.02.', () {
      expect(
        hinweis(erstes: tag(2027, 1, 31), monate: 1, am: tag(2027, 2, 3)),
        'Nächster Termin: 28.02.2027 · dazu überfällig: 31.01.2027',
      );
      expect(
        hinweis(
          erstes: tag(2027, 1, 31),
          monate: 1,
          am: tag(2027, 2, 3),
          erledigt: {tag(2027, 1, 31)},
        ),
        'Nächster Termin: 28.02.2027',
      );
    });

    test('eine vorbei gegangene Reihe nennt den letzten Termin, offen höchstens 30 Tage', () {
      final erstes = tag(2023, 11, 10);
      final bis = tag(2026, 11, 10);
      expect(
        hinweis(erstes: erstes, monate: 12, bis: bis),
        'Die Wiederholung ist vorbei – letzter Termin am 10.11.2026 · noch offen',
      );
      expect(
        hinweis(erstes: erstes, monate: 12, bis: bis, erledigt: {bis}),
        'Die Wiederholung ist vorbei – letzter Termin am 10.11.2026',
      );
      expect(
        hinweis(erstes: erstes, monate: 12, bis: bis, am: tag(2026, 12, 11)),
        'Die Wiederholung ist vorbei – letzter Termin am 10.11.2026',
      );
      expect(
        hinweis(erstes: tag(2025, 11, 3), monate: 12, bis: tag(2026, 11, 3)),
        'Die Wiederholung ist vorbei – letzter Termin am 03.11.2026 · noch offen',
      );
      expect(
        hinweis(erstes: tag(2025, 11, 3), monate: 12, bis: tag(2026, 11, 3), am: tag(2026, 12, 4)),
        'Die Wiederholung ist vorbei – letzter Termin am 03.11.2026',
      );
    });

    test('sind alle restlichen Termine abgehakt, sagt die Zeile das', () {
      expect(
        hinweis(
          erstes: tag(2019, 3, 15),
          monate: 24,
          bis: tag(2031, 3, 15),
          erledigt: {tag(2027, 3, 15), tag(2029, 3, 15), tag(2031, 3, 15)},
        ),
        'Alle Termine der Reihe sind erledigt – letzter am 15.03.2031',
      );
    });

    test('einmalige Termine haben keine Hilfszeile', () {
      expect(hinweis(erstes: tag(2027, 3, 15), monate: null), isNull);
      expect(hinweis(erstes: tag(2027, 3, 15), monate: 0, bis: tag(2030, 1, 1)), isNull);
    });

    test('keine Hilfszeile endet mit einem Punkt', () {
      final texte = [
        hinweis(erstes: tag(2026, 1, 15), monate: 1),
        hinweis(erstes: tag(2019, 3, 15), monate: 24),
        hinweis(erstes: tag(2019, 3, 15), monate: 24, bis: tag(2031, 3, 15)),
        hinweis(erstes: tag(2019, 3, 15), monate: 24, bis: tag(2027, 3, 15)),
        hinweis(erstes: tag(2023, 11, 10), monate: 12, bis: tag(2026, 11, 10)),
        hinweis(
          erstes: tag(2023, 11, 10),
          monate: 12,
          bis: tag(2026, 11, 10),
          am: tag(2026, 12, 11),
        ),
        hinweis(
          erstes: tag(2019, 3, 15),
          monate: 24,
          bis: tag(2031, 3, 15),
          erledigt: {tag(2027, 3, 15), tag(2029, 3, 15), tag(2031, 3, 15)},
        ),
      ];
      for (final text in texte) {
        expect(text, isNotNull);
        expect(text!.endsWith('.'), isFalse, reason: text);
      }
    });
  });

  group('Texte', () {
    test('rhythmusText', () {
      const erwartet = {
        1: 'monatlich',
        2: 'alle 2 Monate',
        3: 'vierteljährlich',
        5: 'alle 5 Monate',
        6: 'halbjährlich',
        12: 'jährlich',
        18: 'alle 18 Monate',
        24: 'alle 2 Jahre',
        36: 'alle 3 Jahre',
        120: 'alle 10 Jahre',
        240: 'alle 20 Jahre',
        null: 'einmalig',
        0: 'einmalig',
        -1: 'einmalig',
      };
      for (final MapEntry(key: monate, value: text) in erwartet.entries) {
        expect(rhythmusText(monate), text, reason: '$monate');
      }
      expect([for (final n in wiederholungsauswahl) rhythmusText(n)], [
        'monatlich',
        'vierteljährlich',
        'halbjährlich',
        'jährlich',
        'alle 2 Jahre',
      ]);
    });

    test('terminzusatz: Rhythmus, „bis“ und die erste nicht leere Zeile der Notiz', () {
      expect(terminzusatz(monate: 24, wiederholenBis: null, notiz: null), 'alle 2 Jahre');
      expect(
        terminzusatz(monate: 12, wiederholenBis: tag(2026, 11, 10), notiz: null),
        'jährlich bis 10.11.2026',
      );
      expect(
        terminzusatz(monate: 24, wiederholenBis: null, notiz: 'Termin bei DEKRA\nUnterlagen'),
        'alle 2 Jahre · Termin bei DEKRA',
      );
      expect(
        terminzusatz(monate: 24, wiederholenBis: null, notiz: '\n  Termin bei DEKRA\nx'),
        'alle 2 Jahre · Termin bei DEKRA',
      );
      expect(
        terminzusatz(monate: 24, wiederholenBis: null, notiz: 'Termin bei DEKRA\r\nx'),
        'alle 2 Jahre · Termin bei DEKRA',
      );
      expect(terminzusatz(monate: 24, wiederholenBis: null, notiz: '\n   \n'), 'alle 2 Jahre');
      expect(
        terminzusatz(monate: 12, wiederholenBis: tag(2026, 11, 10), notiz: 'Ordner Auto'),
        'jährlich bis 10.11.2026 · Ordner Auto',
      );
    });

    test('terminzusatz: einmalig nur die Notiz, ohne Notiz nichts', () {
      expect(
        terminzusatz(monate: null, wiederholenBis: null, notiz: 'Unterlagen liegen im Ordner Auto'),
        'Unterlagen liegen im Ordner Auto',
      );
      expect(terminzusatz(monate: null, wiederholenBis: null, notiz: null), isNull);
      expect(terminzusatz(monate: null, wiederholenBis: null, notiz: ''), isNull);
      expect(terminzusatz(monate: 0, wiederholenBis: null, notiz: ' \n\t\n'), isNull);
      expect(terminzusatz(monate: 0, wiederholenBis: tag(2026, 11, 10), notiz: null), isNull);
    });
  });

  group('Vorkommen in der Terminliste', () {
    test('monatlich ab 15.01.2026: das Überfällige und alle künftigen im Fenster', () {
      final roh = rohliste(erstes: tag(2026, 1, 15), monate: 1);
      expect(roh.termine, hasLength(25));
      expect(tageDerListe(roh).take(2), [(tag(2026, 11, 15), -18), (tag(2026, 12, 15), 12)]);
      expect(roh.termine.last.datum, tag(2028, 11, 15));
      expect(roh.dringend, 2);
      expect(roh.anzahl(Dringlichkeit.ueberfaellig), 1);

      final abgehakt = rohliste(erstes: tag(2026, 1, 15), monate: 1, erledigt: {tag(2026, 11, 15)});
      expect(abgehakt.termine, hasLength(24));
      expect(abgehakt.dringend, 1);

      final spaeter = rohliste(erstes: tag(2026, 1, 15), monate: 1, am: tag(2026, 12, 16));
      expect(tageDerListe(spaeter).take(2), [(tag(2026, 12, 15), -1), (tag(2027, 1, 15), 30)]);
      expect(spaeter.dringend, 2);
    });

    test('TÜV alle 24 Monate ab 15.03.2019', () {
      final roh = rohliste(erstes: tag(2019, 3, 15), monate: 24);
      expect(tageDerListe(roh), [(tag(2027, 3, 15), 102)]);
      expect(roh.dringend, 0);

      final kurzVorher = rohliste(erstes: tag(2019, 3, 15), monate: 24, am: tag(2027, 3, 1));
      expect(tageDerListe(kurzVorher), [(tag(2027, 3, 15), 14)]);
      expect(kurzVorher.dringend, 1);

      // Abgehakt: das nächste liegt hinter dem Ende der Vorschau am 01.03.2029.
      final erledigt = {tag(2027, 3, 15)};
      final abgehakt = rohliste(
        erstes: tag(2019, 3, 15),
        monate: 24,
        am: tag(2027, 3, 1),
        erledigt: erledigt,
      );
      expect(abgehakt.termine, isEmpty);
      expect(abgehakt.dringend, 0);
      final naechstes = naechstesVorkommen(
        erstes: tag(2019, 3, 15),
        monate: 24,
        wiederholenBis: null,
        ab: tag(2027, 3, 1),
        erledigt: erledigt,
      );
      expect(naechstes, tag(2029, 3, 15));
      expect(naechstes!.isAfter(edate(tag(2027, 3, 1), 24)), isTrue);
    });

    test('abgelaufenes „bis“: der letzte Termin bleibt 30 Tage überfällig', () {
      final roh = rohliste(erstes: tag(2023, 11, 10), monate: 12, bis: tag(2026, 11, 10));
      expect(tageDerListe(roh), [(tag(2026, 11, 10), -23)]);
      expect(roh.dringend, 1);
      expect(roh.anzahl(Dringlichkeit.ueberfaellig), 1);

      final spaeter = rohliste(
        erstes: tag(2023, 11, 10),
        monate: 12,
        bis: tag(2026, 11, 10),
        am: tag(2026, 12, 11),
      );
      expect(spaeter.termine, isEmpty);
    });

    test('zwei Vorkommen in der Rückschau über den Februar', () {
      final roh = rohliste(erstes: tag(2027, 1, 1), monate: 1, am: tag(2027, 3, 3));
      expect(tageDerListe(roh).take(3), [
        (tag(2027, 2, 1), -30),
        (tag(2027, 3, 1), -2),
        (tag(2027, 4, 1), 29),
      ]);
      expect(roh.dringend, 3);
      expect(roh.anzahl(Dringlichkeit.ueberfaellig), 2);

      final abgehakt = rohliste(
        erstes: tag(2027, 1, 1),
        monate: 1,
        am: tag(2027, 3, 3),
        erledigt: {tag(2027, 2, 1)},
      );
      expect(abgehakt.dringend, 2);
    });
  });
}
