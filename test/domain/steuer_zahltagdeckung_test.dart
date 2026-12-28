import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:finanzplanung/domain/termine/zahltermine.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

Vorauszahlung _rate(
  DateTime faelligAm, {
  int? steuerjahr,
  int? ausgabe = 1,
  Belegperson person = Belegperson.person1,
  DateTime? bezahltAm,
}) =>
    Vorauszahlung(
      id: 1,
      steuerjahr: steuerjahr ?? faelligAm.year,
      person: person,
      faelligAm: faelligAm,
      betraege: (einkommensteuer: 250, soli: 5, kirchensteuer: 20),
      bezahltAm: bezahltAm,
      ausgabeId: ausgabe,
    );

typedef _Abschnitt = ({int ausgabe, Zahlungsposten glied});

/// Ein Abschnitt der Ausgabe [ausgabe], [jeJahr]-mal im Jahr gezahlt.
_Abschnitt _abschnitt(
  int ausgabe,
  DateTime beginn, {
  int jeJahr = 4,
  double betrag = 275,
  DateTime? ende,
}) =>
    (
      ausgabe: ausgabe,
      glied: (
        posten: ausgabe,
        bezeichnung: 'Vorauszahlung Finanzamt',
        intervall: '$jeJahr-mal im Jahr',
        zahlungenProJahr: jeJahr,
        betrag: betrag,
        beginn: beginn,
        ende: ende,
      ),
    );

/// Die Ketten der [abschnitte] mit allen Zahltagen von 2026 bis 2029.
List<Ausgabenkette> _ketten(List<_Abschnitt> abschnitte) => [
      for (final k in zahltageJeKette(
        [for (final a in abschnitte) a.glied],
        von: _tag(2026, 1, 1),
        bis: _tag(2029, 12, 31),
      ))
        (
          ausgaben: {for (final i in k.glieder) abschnitte[i].ausgabe},
          abstandMonate: k.abstandMonate,
          zahltage: [
            for (final t in k.tage)
              (tag: t.datum, betrag: abschnitte[t.glied].glied.betrag, glied: t.glied),
          ],
        ),
    ];

/// Eine Kette der Ausgabe 1 mit genau diesen Zahltagen.
Ausgabenkette _kette(List<DateTime> tage, {int abstand = 3, Set<int> ausgaben = const {1}}) => (
      ausgaben: ausgaben,
      abstandMonate: abstand,
      zahltage: [for (final t in tage) (tag: t, betrag: 275.0, glied: 0)],
    );

DateTime? _gedeckt(Vorauszahlung rate, List<Ausgabenkette> ketten) =>
    gedeckterZahltag(rate, ketten)?.zahltag.tag;

void main() {
  test('vierteljährlich am 1. und am 15. deckt jede Rate den Zahltag ihres Monats', () {
    for (final t in [1, 15]) {
      final ketten = _ketten([_abschnitt(1, _tag(2027, 3, t))]);
      for (final termin in regeltermine(2027)) {
        expect(_gedeckt(_rate(termin), ketten), _tag(2027, termin.month, t));
      }
    }
  });

  test('jährlich deckt nur die Rate in der Nähe', () {
    final ketten = _ketten([_abschnitt(1, _tag(2027, 7, 1), jeJahr: 1)]);
    // 21 Tage davor, 113 davor und 71 danach.
    expect(_gedeckt(_rate(_tag(2027, 6, 10)), ketten), _tag(2027, 7, 1));
    expect(_gedeckt(_rate(_tag(2027, 3, 10)), ketten), isNull);
    expect(_gedeckt(_rate(_tag(2027, 9, 10)), ketten), isNull);
  });

  test('45 Tage gehen, 46 nicht – davor wie danach', () {
    for (final abstand in [3, 4, 6, 12]) {
      final ketten = [
        _kette([_tag(2027, 6, 15)], abstand: abstand),
      ];
      expect(_gedeckt(_rate(_tag(2027, 5, 1)), ketten), isNotNull, reason: '$abstand');
      expect(_gedeckt(_rate(_tag(2027, 4, 30)), ketten), isNull, reason: '$abstand');
      expect(_gedeckt(_rate(_tag(2027, 7, 30)), ketten), isNotNull, reason: '$abstand');
      expect(_gedeckt(_rate(_tag(2027, 7, 31)), ketten), isNull, reason: '$abstand');
    }
  });

  test('alle zwei Monate gehen 30 Tage, 31 nicht', () {
    final ketten = [
      _kette([_tag(2027, 6, 15)], abstand: 2),
    ];
    expect(_gedeckt(_rate(_tag(2027, 5, 16)), ketten), isNotNull);
    expect(_gedeckt(_rate(_tag(2027, 5, 15)), ketten), isNull);
    expect(_gedeckt(_rate(_tag(2027, 7, 15)), ketten), isNotNull);
    expect(_gedeckt(_rate(_tag(2027, 7, 16)), ketten), isNull);
  });

  test('bei gleichem Abstand gewinnt der frühere Tag', () {
    final ketten = [
      _kette([_tag(2027, 5, 31), _tag(2027, 6, 20)]),
    ];
    expect(_gedeckt(_rate(_tag(2027, 6, 10)), ketten), _tag(2027, 5, 31));
    expect(_gedeckt(_rate(_tag(2027, 6, 11)), ketten), _tag(2027, 6, 20));
  });

  test('gemessen wird ab dem Tag aus dem Bescheid, nicht ab dem Werktag danach', () {
    // Samstag, der 10.06.2028; Zahltag der Rate ist Montag, der 12.
    final ketten = [
      _kette([_tag(2028, 6, 8), _tag(2028, 6, 13)]),
    ];
    expect(_gedeckt(_rate(_tag(2028, 6, 10)), ketten), _tag(2028, 6, 8));
  });

  test('fällig nach dem Steuerjahr deckt nichts, am 31.12. noch schon', () {
    final ketten = _ketten([_abschnitt(1, _tag(2027, 3, 10))]);
    expect(_gedeckt(_rate(_tag(2028, 4, 15), steuerjahr: 2027), ketten), isNull);
    expect(_gedeckt(_rate(_tag(2028, 4, 15), steuerjahr: 2028), ketten), _tag(2028, 3, 10));
    expect(_gedeckt(_rate(_tag(2027, 12, 31), steuerjahr: 2027), ketten), _tag(2027, 12, 10));
    expect(_gedeckt(_rate(_tag(2028, 1, 1), steuerjahr: 2027), ketten), isNull);
  });

  test('ohne Ausgabe, mit gelöschter Ausgabe und bei monatlicher Zahlung deckt nichts', () {
    final rate = _tag(2027, 3, 10);
    final ketten = _ketten([_abschnitt(1, _tag(2027, 3, 10))]);
    expect(_gedeckt(_rate(rate, ausgabe: null), ketten), isNull);
    expect(_gedeckt(_rate(rate, ausgabe: 99), ketten), isNull);
    expect(_gedeckt(_rate(rate), const []), isNull);
    expect(_gedeckt(_rate(rate), [_kette(const [])]), isNull);
    expect(
      _gedeckt(_rate(rate), _ketten([_abschnitt(1, _tag(2027, 3, 10), jeJahr: 12)])),
      isNull,
    );
  });

  test('bezahlte Raten decken wie offene', () {
    final ketten = _ketten([_abschnitt(1, _tag(2027, 3, 1))]);
    final bezahlt = _rate(_tag(2027, 3, 10), bezahltAm: _tag(2027, 2, 20));
    expect(_gedeckt(bezahlt, ketten), _tag(2027, 3, 1));
  });

  test('zwei Raten decken denselben Zahltag, keiner rückt nach', () {
    final ketten = _ketten([_abschnitt(1, _tag(2027, 3, 1))]);
    final raten = [
      _rate(_tag(2027, 3, 10)),
      _rate(_tag(2027, 3, 10), person: Belegperson.person2),
      _rate(_tag(2027, 6, 10)),
      _rate(_tag(2027, 9, 10), ausgabe: null),
    ];
    expect(gedeckteZahltage(raten, ketten), {
      (kette: 0, tag: _tag(2027, 3, 1)),
      (kette: 0, tag: _tag(2027, 6, 1)),
    });
    expect(gedeckteZahltage(const [], ketten), isEmpty);
  });

  test('Tage mit lokaler Uhrzeit zählen als Kalendertage', () {
    // Der Abstand ist genau 45 Tage, über die Zeitumstellung hinweg.
    final ketten = [
      _kette([DateTime(2027, 4, 24, 23, 30)]),
    ];
    final rate = _rate(DateTime(2027, 3, 10, 0, 15));
    expect(gedeckteZahltage([rate], ketten), {(kette: 0, tag: _tag(2027, 4, 24))});
    // Dieselbe Entfernung bleibt ein Gleichstand, auch mit Uhrzeiten.
    final gleich = [
      _kette([DateTime(2027, 3, 5, 23), DateTime(2027, 3, 15, 1)]),
    ];
    expect(gedeckteZahltage([rate], gleich), {(kette: 0, tag: _tag(2027, 3, 5))});
  });

  group('Mehrere Ausgaben und Ketten', () {
    test('eine Rate an einem späteren Glied deckt auch die Tage des früheren', () {
      final ketten = _ketten([
        _abschnitt(1, _tag(2027, 3, 1), ende: _tag(2027, 6, 30)),
        _abschnitt(2, _tag(2027, 7, 1), betrag: 350),
      ]);
      expect(ketten, hasLength(1));
      for (final ausgabe in [1, 2]) {
        final maerz = gedeckterZahltag(_rate(_tag(2027, 3, 10), ausgabe: ausgabe), ketten)!;
        expect(maerz, (kette: 0, zahltag: (tag: _tag(2027, 3, 1), betrag: 275.0, glied: 0)));
        // Im September zahlt das zweite Glied mit seinem Betrag.
        final herbst = gedeckterZahltag(_rate(_tag(2027, 9, 10), ausgabe: ausgabe), ketten)!;
        expect(herbst, (kette: 0, zahltag: (tag: _tag(2027, 9, 1), betrag: 350.0, glied: 1)));
      }
    });

    test('zwei gleichnamige Ausgaben mit Änderung am selben Tag bleiben getrennt', () {
      List<_Abschnitt> ausgabe(int nummer) => [
            _abschnitt(nummer, _tag(2027, 2, 15), ende: _tag(2027, 6, 30)),
            _abschnitt(nummer, _tag(2027, 7, 1), betrag: 350),
          ];
      final ketten = _ketten([...ausgabe(1), ...ausgabe(2)]);
      expect([for (final k in ketten) k.ausgaben], [
        {1},
        {2},
      ]);
      // 26 Tage nach dem 15.05.; der 01.07. ist kein Zahltag, der nächste ist
      // erst der 15.08.
      final juni = _tag(2027, 6, 10);
      expect(gedeckteZahltage([_rate(juni)], ketten), {(kette: 0, tag: _tag(2027, 5, 15))});
      expect(
        gedeckteZahltage([_rate(juni, ausgabe: 2)], ketten),
        {(kette: 1, tag: _tag(2027, 5, 15))},
      );
    });

    test('bei Gleichstand zwischen Ketten zählt erst der frühere Tag, dann die erste Kette', () {
      final rate = _rate(_tag(2027, 6, 10));
      final spaet = _kette([_tag(2027, 6, 15)]);
      final frueh = _kette([_tag(2027, 6, 5)]);
      expect(gedeckteZahltage([rate], [spaet, frueh]), {(kette: 1, tag: _tag(2027, 6, 5))});
      expect(gedeckteZahltage([rate], [frueh, spaet]), {(kette: 0, tag: _tag(2027, 6, 5))});
      expect(gedeckteZahltage([rate], [frueh, frueh]), {(kette: 0, tag: _tag(2027, 6, 5))});
      // Eine fremde Kette davor zählt nicht mit, verschiebt aber den Index.
      final fremd = _kette([_tag(2027, 6, 10)], ausgaben: {2});
      expect(gedeckteZahltage([rate], [fremd, frueh]), {(kette: 1, tag: _tag(2027, 6, 5))});
    });

    test('ist der nächste Zahltag zu weit weg, weicht die Rate nicht aus', () {
      // 40 Tage in der Kette alle zwei Monate, 44 Tage in der jährlichen.
      final ketten = [
        _kette([_tag(2027, 7, 20)], abstand: 2),
        _kette([_tag(2027, 7, 24)], abstand: 12),
      ];
      final rate = _rate(_tag(2027, 6, 10));
      expect(gedeckterZahltag(rate, ketten), isNull);
      expect(_gedeckt(rate, [ketten[1]]), _tag(2027, 7, 24));
    });
  });
}
