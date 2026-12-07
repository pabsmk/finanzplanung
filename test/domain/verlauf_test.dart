import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Stand<double> stand(DateTime ab, double wert) => Stand(gueltigAb: ab, wert: wert);

/// Je zwei aufeinanderfolgende Abschnitte schließen ohne Lücke und ohne
/// Überlappung aneinander an.
void erwarteLueckenlos<T>(Zerlegung<T> z) {
  expect(z.abschnitte, isNotEmpty);
  for (var i = 1; i < z.abschnitte.length; i++) {
    final vorher = z.abschnitte[i - 1];
    final nachher = z.abschnitte[i];
    expect(plusTage(vorher.bis!, 1), nachher.von, reason: 'Abschnitt $i');
  }
}

void main() {
  group('ohne Stand', () {
    final verlauf = Verlauf<double>(ausgangswert: 100);

    test('gilt an jedem Tag der Ausgangswert', () {
      expect(verlauf.wertAm(tag(1990, 1, 1)), 100);
      expect(verlauf.wertAm(tag(2040, 12, 31)), 100);
      expect(verlauf.imMonat(tag(2026, 6, 1)), 100);
      expect(verlauf.naechsterNach(tag(2026, 1, 1)), isNull);
    });

    test('gibt es genau einen Abschnitt, auch ohne Beginn, ohne Ende oder mit Ende vor Beginn',
        () {
      for (final (b, e) in [
        (tag(2026, 1, 1), tag(2026, 12, 31)),
        (null, tag(2026, 12, 31)),
        (tag(2026, 1, 1), null),
        (null, null),
        (tag(2026, 6, 1), tag(2026, 3, 31)),
      ]) {
        final z = verlauf.zerlege(beginn: b, ende: e);
        expect(z.abschnitte, hasLength(1));
        final a = z.abschnitte.single;
        expect(a.von, b);
        expect(a.bis, e);
        expect(a.wert, 100);
        expect(a.stand, isNull);
        expect(z.wirksam, isEmpty);
        expect(z.ruhend, isEmpty);
        expect(z.beginn, b);
        expect(z.ende, e);
        expect(identical(z.verlauf, verlauf), isTrue);
      }
    });
  });

  group('Verlauf', () {
    final verlauf = Verlauf<double>(
      ausgangswert: 1000,
      // Absichtlich ungeordnet und mit Uhrzeit.
      staende: [
        stand(DateTime.utc(2027, 3, 1, 14, 30), 1150),
        stand(tag(2026, 11, 1), 1100),
      ],
    );

    test('übernimmt die Stände als reines Datum, der früheste zuerst', () {
      expect(verlauf.staende, [stand(tag(2026, 11, 1), 1100), stand(tag(2027, 3, 1), 1150)]);
      expect(verlauf.staende.last.gueltigAb, tag(2027, 3, 1));
      expect(() => verlauf.staende.add(stand(tag(2028, 1, 1), 1)), throwsUnsupportedError);
    });

    test('vor dem ersten Stand gilt der Ausgangswert, am Standtag schon der neue Wert', () {
      expect(verlauf.wertAm(tag(2026, 10, 31)), 1000);
      expect(verlauf.wertAm(tag(2026, 11, 1)), 1100);
      expect(verlauf.wertAm(DateTime.utc(2026, 11, 1, 23, 59)), 1100);
      expect(verlauf.wertAm(tag(2027, 2, 28)), 1100);
      expect(verlauf.wertAm(tag(2027, 3, 1)), 1150);
      expect(verlauf.wertAm(tag(2040, 1, 1)), 1150);
    });

    test('ein Stand mitten im Monat gilt für den ganzen Monat', () {
      final mitte = Verlauf<double>(ausgangswert: 50, staende: [stand(tag(2026, 7, 15), 60)]);
      expect(mitte.imMonat(tag(2026, 6, 1)), 50);
      expect(mitte.imMonat(tag(2026, 7, 1)), 60);
      expect(mitte.wertAm(tag(2026, 7, 1)), 50);
      expect(mitte.imMonat(tag(2026, 8, 31)), 60);
    });

    test('vorgaenger ist der Wert am Tag davor', () {
      expect(verlauf.vorgaenger(verlauf.staende.first), 1000);
      expect(verlauf.vorgaenger(verlauf.staende.last), 1100);
      // Auch für einen Stand, den es nicht gibt.
      expect(verlauf.vorgaenger(stand(tag(2027, 1, 1), 1)), 1100);
    });

    test('naechsterNach liefert den ersten Stand nach dem Tag', () {
      expect(verlauf.naechsterNach(tag(2026, 1, 1)), stand(tag(2026, 11, 1), 1100));
      expect(verlauf.naechsterNach(tag(2026, 11, 1)), stand(tag(2027, 3, 1), 1150));
      expect(verlauf.naechsterNach(tag(2027, 3, 1)), isNull);
    });

    test('ohne lässt den Stand des Tages weg, sonst bleibt alles', () {
      final ohne = verlauf.ohne(DateTime.utc(2026, 11, 1, 8));
      expect(ohne.ausgangswert, 1000);
      expect(ohne.staende, [stand(tag(2027, 3, 1), 1150)]);
      expect(verlauf.staende, hasLength(2));
      final gleich = verlauf.ohne(tag(2026, 12, 1));
      expect(gleich.staende, verlauf.staende);
    });

    test('zwei Stände am selben Tag sind ein Fehler', () {
      expect(
        () => Verlauf<double>(
          ausgangswert: 1,
          staende: [stand(tag(2026, 5, 1), 2), stand(DateTime.utc(2026, 5, 1, 12), 3)],
        ),
        throwsArgumentError,
      );
    });

    test('Stände sind gleich, wenn Tag und Wert gleich sind', () {
      expect(stand(DateTime.utc(2026, 5, 1, 9), 2), stand(tag(2026, 5, 1), 2));
      expect(stand(DateTime.utc(2026, 5, 1, 9), 2).hashCode, stand(tag(2026, 5, 1), 2).hashCode);
      expect(stand(tag(2026, 5, 1), 2), isNot(stand(tag(2026, 5, 1), 3)));
      expect(stand(tag(2026, 5, 1), 2), isNot(stand(tag(2026, 6, 1), 2)));
    });
  });

  group('Abschnitt', () {
    test('von und bis zählen mit, null heißt ohne Grenze', () {
      final a = Abschnitt<double>(von: tag(2026, 3, 1), bis: tag(2026, 3, 31), wert: 1);
      expect(a.enthaelt(tag(2026, 2, 28)), isFalse);
      expect(a.enthaelt(tag(2026, 3, 1)), isTrue);
      expect(a.enthaelt(DateTime.utc(2026, 3, 31, 23)), isTrue);
      expect(a.enthaelt(tag(2026, 4, 1)), isFalse);
      const offen = Abschnitt<double>(von: null, bis: null, wert: 1);
      expect(offen.enthaelt(tag(1900, 1, 1)), isTrue);
      expect(offen.enthaelt(tag(2100, 1, 1)), isTrue);
    });
  });

  group('Zerlegung', () {
    test('ein Stand am Beginn, davor und nach dem Ende ruht', () {
      final verlauf = Verlauf<double>(
        ausgangswert: 10,
        staende: [
          stand(tag(2025, 12, 1), 5),
          stand(tag(2026, 1, 1), 11),
          stand(tag(2026, 4, 1), 12),
          stand(tag(2027, 1, 1), 13),
        ],
      );
      final z = verlauf.zerlege(beginn: tag(2026, 1, 1), ende: tag(2026, 12, 31));
      expect(z.wirksam, [stand(tag(2026, 4, 1), 12)]);
      expect(z.ruhend, [
        stand(tag(2025, 12, 1), 5),
        stand(tag(2026, 1, 1), 11),
        stand(tag(2027, 1, 1), 13),
      ]);
      expect(z.istRuhend(stand(tag(2026, 1, 1), 11)), isTrue);
      expect(z.istRuhend(stand(tag(2026, 4, 1), 12)), isFalse);
      expect(z.abschnitte, hasLength(2));
      expect(z.abschnitte[0].von, tag(2026, 1, 1));
      expect(z.abschnitte[0].bis, tag(2026, 3, 31));
      expect(z.abschnitte[0].wert, 10);
      expect(z.abschnitte[0].stand, isNull);
      expect(z.abschnitte[1].von, tag(2026, 4, 1));
      expect(z.abschnitte[1].bis, tag(2026, 12, 31));
      expect(z.abschnitte[1].wert, 12);
      expect(z.abschnitte[1].stand, stand(tag(2026, 4, 1), 12));
      erwarteLueckenlos(z);
    });

    test('ein Stand genau am Ende wirkt, sein Abschnitt dauert einen Tag', () {
      final verlauf = Verlauf<double>(ausgangswert: 10, staende: [stand(tag(2026, 6, 30), 20)]);
      final z = verlauf.zerlege(beginn: tag(2026, 1, 1), ende: tag(2026, 6, 30));
      expect(z.wirksam, hasLength(1));
      expect(z.ruhend, isEmpty);
      expect(z.abschnitte.last.von, tag(2026, 6, 30));
      expect(z.abschnitte.last.bis, tag(2026, 6, 30));
      expect(z.abschnitte.last.wert, 20);
      erwarteLueckenlos(z);
    });

    test('endet die Laufzeit im Monat eines Stands, endet dort auch sein Abschnitt', () {
      final verlauf = Verlauf<double>(ausgangswert: 1000, staende: [stand(tag(2026, 6, 1), 1100)]);
      final z = verlauf.zerlege(beginn: tag(2026, 1, 1), ende: tag(2026, 6, 15));
      expect([for (final a in z.abschnitte) (a.von, a.bis, a.wert)], [
        (tag(2026, 1, 1), tag(2026, 5, 31), 1000),
        (tag(2026, 6, 1), tag(2026, 6, 15), 1100),
      ]);
      erwarteLueckenlos(z);
    });

    test('mit k wirksamen Ständen gibt es k + 1 lückenlose Abschnitte', () {
      final verlauf = Verlauf<double>(
        ausgangswert: 1000,
        staende: [stand(tag(2026, 11, 1), 1100), stand(tag(2027, 3, 1), 1150)],
      );
      for (final (b, e) in [
        (null, null),
        (tag(2025, 6, 1), null),
        (null, tag(2027, 12, 31)),
        (tag(2025, 6, 1), tag(2027, 12, 31)),
      ]) {
        final z = verlauf.zerlege(beginn: b, ende: e);
        expect(z.abschnitte, hasLength(3));
        expect(z.abschnitte.first.von, b);
        expect(z.abschnitte.first.bis, tag(2026, 10, 31));
        expect(z.abschnitte[1].bis, tag(2027, 2, 28));
        expect(z.abschnitte.last.bis, e);
        expect([for (final a in z.abschnitte) a.wert], [1000, 1100, 1150]);
        expect([for (final a in z.abschnitte) a.stand], [null, ...verlauf.staende]);
        erwarteLueckenlos(z);
      }
    });

    test('Beginn und Ende kommen unverändert in den ersten und letzten Abschnitt', () {
      final beginn = DateTime.utc(2026, 1, 15, 10);
      final ende = DateTime.utc(2026, 12, 20, 18);
      final z = Verlauf<double>(
        ausgangswert: 1,
        staende: [stand(tag(2026, 6, 1), 2)],
      ).zerlege(beginn: beginn, ende: ende);
      expect(identical(z.abschnitte.first.von, beginn), isTrue);
      expect(identical(z.abschnitte.last.bis, ende), isTrue);
    });

    test('liegt das Ende vor dem Beginn, ruhen alle Stände', () {
      final verlauf = Verlauf<double>(
        ausgangswert: 10,
        staende: [stand(tag(2026, 4, 1), 20), stand(tag(2026, 5, 1), 30)],
      );
      final z = verlauf.zerlege(beginn: tag(2026, 6, 1), ende: tag(2026, 3, 31));
      expect(z.wirksam, isEmpty);
      expect(z.ruhend, verlauf.staende);
      expect(z.abschnitte, hasLength(1));
      expect(z.abschnitte.single.wert, 10);
      for (final t in [tag(2026, 3, 31), tag(2026, 4, 15), tag(2026, 6, 1)]) {
        expect(z.abschnittAm(t), isNull);
        expect(z.wertAm(t), 10);
      }
    });

    test('wertAm ist an Beginn und Ende geklemmt, abschnittAm außerhalb null', () {
      final verlauf = Verlauf<double>(
        ausgangswert: 10,
        staende: [
          stand(tag(2025, 1, 1), 5),
          stand(tag(2026, 4, 1), 20),
          stand(tag(2027, 1, 1), 30),
        ],
      );
      final z = verlauf.zerlege(beginn: tag(2026, 1, 1), ende: tag(2026, 12, 31));
      expect(z.wertAm(tag(2025, 6, 1)), 10);
      expect(verlauf.wertAm(tag(2025, 6, 1)), 5);
      expect(z.wertAm(tag(2026, 3, 31)), 10);
      expect(z.wertAm(tag(2026, 4, 1)), 20);
      expect(z.wertAm(tag(2027, 6, 1)), 20);
      expect(verlauf.wertAm(tag(2027, 6, 1)), 30);
      expect(z.abschnittAm(tag(2025, 12, 31)), isNull);
      expect(z.abschnittAm(tag(2027, 1, 1)), isNull);
      expect(z.abschnittAm(tag(2026, 1, 1)), same(z.abschnitte.first));
      expect(z.abschnittAm(tag(2026, 12, 31)), same(z.abschnitte.last));
    });

    test('vorgaenger nimmt den Abschnitt davor und lehnt ruhende Stände ab', () {
      final verlauf = Verlauf<double>(
        ausgangswert: 10,
        staende: [
          stand(tag(2025, 1, 1), 5),
          stand(tag(2026, 4, 1), 20),
          stand(tag(2026, 8, 1), 25),
        ],
      );
      final z = verlauf.zerlege(beginn: tag(2026, 1, 1), ende: tag(2026, 12, 31));
      expect(z.vorgaenger(stand(tag(2026, 4, 1), 20)), 10);
      expect(z.vorgaenger(stand(tag(2026, 8, 1), 25)), 20);
      // Der Verlauf selbst sähe vor dem 01.04.2026 noch den ruhenden Stand.
      expect(verlauf.vorgaenger(stand(tag(2026, 4, 1), 20)), 5);
      expect(() => z.vorgaenger(stand(tag(2025, 1, 1), 5)), throwsArgumentError);
      expect(() => z.vorgaenger(stand(tag(2026, 5, 1), 1)), throwsArgumentError);
      expect(() => z.vorgaenger(stand(tag(2026, 4, 1), 21)), throwsArgumentError);
    });

    test('naechsterNach zählt nur wirksame Stände', () {
      final verlauf = Verlauf<double>(
        ausgangswert: 10,
        staende: [stand(tag(2026, 4, 1), 20), stand(tag(2027, 2, 1), 30)],
      );
      final z = verlauf.zerlege(beginn: tag(2026, 1, 1), ende: tag(2026, 12, 31));
      expect(z.naechsterNach(tag(2026, 1, 1)), stand(tag(2026, 4, 1), 20));
      expect(z.naechsterNach(tag(2026, 4, 1)), isNull);
      expect(verlauf.naechsterNach(tag(2026, 4, 1)), stand(tag(2027, 2, 1), 30));
    });
  });
}
