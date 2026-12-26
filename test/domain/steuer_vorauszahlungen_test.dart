import 'dart:math';

import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:flutter_test/flutter_test.dart';

const _gemeinsam = Belegperson.gemeinsam;
const _p1 = Belegperson.person1;
const _p2 = Belegperson.person2;

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

var _naechsteNummer = 1;

Vorauszahlung _rate(
  DateTime faelligAm, {
  int? id,
  int? steuerjahr,
  Belegperson person = _p1,
  double est = 250,
  double soli = 5,
  double kirche = 20,
  DateTime? bezahltAm,
}) =>
    Vorauszahlung(
      id: id ?? _naechsteNummer++,
      steuerjahr: steuerjahr ?? faelligAm.year,
      person: person,
      faelligAm: faelligAm,
      betraege: (einkommensteuer: est, soli: soli, kirchensteuer: kirche),
      bezahltAm: bezahltAm,
    );

/// Vier Raten zu 275 € für 2027, die ersten beiden bezahlt.
List<Vorauszahlung> _vier({Belegperson person = _p1, DateTime? dezemberBezahlt}) => [
      _rate(_tag(2027, 3, 10), id: 1, person: person, bezahltAm: _tag(2027, 3, 9)),
      _rate(_tag(2027, 6, 10), id: 2, person: person, bezahltAm: _tag(2027, 6, 10)),
      _rate(_tag(2027, 9, 10), id: 3, person: person),
      _rate(_tag(2027, 12, 10), id: 4, person: person, bezahltAm: dezemberBezahlt),
    ];

Ratenlage _lage(
  Iterable<Vorauszahlung> raten, {
  int jahr = 2027,
  Steuerform form = Steuerform.zusammen,
  Map<int, Steuerform> formen = const {},
  DateTime? am,
}) =>
    ratenlage(
      raten,
      jahr: jahr,
      formVon: (j) => formen[j] ?? form,
      stichtag: am ?? _tag(2027, 7, 1),
    );

Steuerbetraege _nurEst(double betrag) => (einkommensteuer: betrag, soli: 0, kirchensteuer: 0);

List<int> _nummern(Iterable<Vorauszahlung> raten) => [for (final r in raten) r.id];

void main() {
  group('Rate', () {
    test('die vier üblichen Termine eines Jahres stehen unverschoben da', () {
      expect(regeltermine(2027), [
        _tag(2027, 3, 10),
        _tag(2027, 6, 10),
        _tag(2027, 9, 10),
        _tag(2027, 12, 10),
      ]);
      expect(regeltermine(2028).map((t) => t.month), [3, 6, 9, 12]);
      expect(regeltermine(2028).every((t) => t.day == 10 && t.year == 2028), isTrue);
    });

    test('der Zahltag ist der nächste Werktag, der Tag aus dem Bescheid bleibt', () {
      List<DateTime> zahltage(int jahr) =>
          [for (final t in regeltermine(jahr)) _rate(t).zahltag];
      expect(zahltage(2027), regeltermine(2027));
      expect(zahltage(2028), [
        _tag(2028, 3, 10),
        _tag(2028, 6, 12),
        _tag(2028, 9, 11),
        _tag(2028, 12, 11),
      ]);
      final karsamstag = _rate(_tag(2028, 4, 15), steuerjahr: 2027);
      expect(karsamstag.zahltag, _tag(2028, 4, 18));
      expect(karsamstag.faelligAm, _tag(2028, 4, 15));
    });

    test('am Zahltag ist die Rate noch offen, am Folgetag überfällig', () {
      final rate = _rate(_tag(2028, 6, 10));
      expect(rate.standAm(_tag(2028, 6, 12)), Ratenstand.offen);
      expect(rate.standAm(DateTime(2028, 6, 12, 23, 59)), Ratenstand.offen);
      expect(rate.standAm(_tag(2028, 6, 13)), Ratenstand.ueberfaellig);
      final bezahlt = _rate(_tag(2028, 6, 10), bezahltAm: _tag(2028, 6, 20));
      expect(bezahlt.standAm(_tag(2028, 6, 13)), Ratenstand.bezahlt);
      expect(bezahlt.standAm(_tag(2028, 7, 13)), Ratenstand.bezahlt);
    });

    test('fällig nach dem Steuerjahr ist sie ab dem 1. Januar danach', () {
      expect(_rate(_tag(2027, 12, 31), steuerjahr: 2027).nachSteuerjahr, isFalse);
      expect(_rate(_tag(2028, 1, 1), steuerjahr: 2027).nachSteuerjahr, isTrue);
    });

    test('die Summe rechnet auf den Cent', () {
      expect(_rate(_tag(2027, 3, 10), est: 0.1, soli: 0.2, kirche: 0).summe, 0.3);
      expect(_rate(_tag(2027, 3, 10)).summe, 275);
      expect(summeVon(keineSteuerbetraege), 0);
    });

    test('gültig sind die Beträge nur, wenn es jeder einzelne ist', () {
      expect(gueltigeBetraege(keineSteuerbetraege), isTrue);
      for (final falsch in [double.nan, double.infinity, -double.infinity, 1e308]) {
        expect(gueltigeBetraege((einkommensteuer: falsch, soli: 0, kirchensteuer: 0)), isFalse);
        expect(gueltigeBetraege((einkommensteuer: 0, soli: falsch, kirchensteuer: 0)), isFalse);
        expect(gueltigeBetraege((einkommensteuer: 0, soli: 0, kirchensteuer: falsch)), isFalse);
      }
    });
  });

  group('Rate mit Namen', () {
    final offen = _rate(_tag(2027, 3, 10));

    test('die Bezeichnung nennt Steuerjahr, Namen und Betrag', () {
      expect(
        Vorauszahlungslage(rate: offen).bezeichnung,
        'Steuervorauszahlung 2027 (275,00\u00A0€)',
      );
      expect(
        Vorauszahlungslage(rate: offen, name: 'Petra').bezeichnung,
        'Steuervorauszahlung 2027 – Petra (275,00\u00A0€)',
      );
      // Das Steuerjahr, nicht das Jahr der Fälligkeit.
      expect(
        Vorauszahlungslage(rate: _rate(_tag(2028, 4, 15), steuerjahr: 2027)).bezeichnung,
        startsWith('Steuervorauszahlung 2027 ('),
      );
    });

    test('einen Termin hat nur eine offene Rate mit Betrag', () {
      expect(Vorauszahlungslage(rate: offen).hatTermin, isTrue);
      expect(
        Vorauszahlungslage(rate: _rate(_tag(2027, 3, 10), est: 0, soli: 0, kirche: 0.01)).hatTermin,
        isTrue,
      );
      expect(
        Vorauszahlungslage(rate: _rate(_tag(2027, 3, 10), est: 0, soli: 0, kirche: 0)).hatTermin,
        isFalse,
      );
      expect(
        Vorauszahlungslage(rate: _rate(_tag(2027, 3, 10), bezahltAm: _tag(2027, 3, 9))).hatTermin,
        isFalse,
      );
    });
  });

  group('Personen und Formen', () {
    test('wem eine neue Rate gehören darf', () {
      for (final mitPerson2 in [false, true]) {
        List<Belegperson> fuer(Steuerform f) => ratenpersonen(f, mitPerson2: mitPerson2);
        expect(fuer(Steuerform.zusammen), [_gemeinsam, _p1, _p2]);
        expect(fuer(Steuerform.einzeln), [_gemeinsam, _p1, _p2]);
        expect(fuer(Steuerform.unverheiratet), [_p1, _p2]);
        expect(fuer(Steuerform.allein), mitPerson2 ? [_p1, _p2] : [_p1]);
      }
    });

    test('was zum Haushalt passt', () {
      List<Belegperson> passend(Steuerform f) =>
          [for (final p in Belegperson.values) if (passtZumHaushalt(p, f)) p];
      expect(passend(Steuerform.zusammen), [_p1, _p2, _gemeinsam]);
      expect(passend(Steuerform.einzeln), [_p1, _p2, _gemeinsam]);
      expect(passend(Steuerform.unverheiratet), [_p1, _p2]);
      expect(passend(Steuerform.allein), [_p1, _gemeinsam]);
    });

    test('zu welcher Erklärung eine Rate gehört', () {
      List<Belegperson> erklaerungen(Belegperson person) {
        final rate = _rate(_tag(2027, 3, 10), person: person);
        return [for (final e in Belegperson.values) if (gehoertZu(rate, e)) e];
      }

      expect(erklaerungen(_gemeinsam), [_p1, _p2, _gemeinsam]);
      expect(erklaerungen(_p1), [_p1, _gemeinsam]);
      expect(erklaerungen(_p2), [_p2, _gemeinsam]);
    });
  });

  group('Anrechnung', () {
    test('offene Raten zählen bis zum 31.12. als geplant, danach nicht mehr', () {
      final silvester = _lage(_vier(), am: _tag(2027, 12, 31));
      expect(silvester.person1.summe, 1100);
      expect(silvester.person1.davonGeplant, 550);
      expect(silvester.person1.gezahlt, (einkommensteuer: 500.0, soli: 10.0, kirchensteuer: 40.0));
      expect(silvester.person1.geplant, (einkommensteuer: 500.0, soli: 10.0, kirchensteuer: 40.0));
      expect(silvester.offenNachJahresende, isEmpty);

      final neujahr = _lage(_vier(), am: _tag(2028, 1, 1));
      expect(neujahr.person1.summe, 550);
      expect(neujahr.person1.davonGeplant, 0);
      expect(_nummern(neujahr.offenNachJahresende), [3, 4]);
      expect(_nummern(neujahr.passend), [1, 2, 3, 4]);
    });

    test('für ein künftiges Steuerjahr zählen offene Raten als geplant', () {
      final lage = _lage([_rate(_tag(2028, 3, 10))], jahr: 2028);
      expect(lage.person1.davonGeplant, 275);
      // Als Sonderausgabe erst, wenn das Jahr läuft.
      expect(lage.sonderausgabe1, keinKirchensteueranteil);
    });

    test('überfällig oder erst nach dem Steuerjahr fällig: geplant bleibt geplant', () {
      final lage = _lage(
        [_rate(_tag(2027, 3, 10)), _rate(_tag(2028, 4, 15), steuerjahr: 2027)],
        am: _tag(2027, 12, 31),
      );
      expect(lage.person1.davonGeplant, 550);
    });

    test('eine erst im Folgejahr gezahlte Rate zählt für ihr Steuerjahr', () {
      final raten = _vier(dezemberBezahlt: _tag(2028, 1, 5));
      final lage = _lage(raten, am: _tag(2028, 2, 1));
      expect(lage.person1.summe, 825);
      expect(lage.person1.davonGeplant, 0);
      expect(_nummern(lage.offenNachJahresende), [3]);
      expect(_lage(raten, jahr: 2028, am: _tag(2028, 2, 1)).person1.leer, isTrue);
    });

    test('jede Rate steht bei der Person, der sie gehört', () {
      final lage = _lage([
        _rate(_tag(2027, 3, 10), person: _gemeinsam, est: 100, soli: 0, kirche: 0),
        _rate(_tag(2027, 3, 10), person: _p1, est: 20, soli: 0, kirche: 0),
        _rate(_tag(2027, 3, 10), person: _p2, est: 3, soli: 0, kirche: 0),
      ]);
      expect(lage.gemeinsam.summe, 100);
      expect(lage.person1.summe, 20);
      expect(lage.person2.summe, 3);
      expect(lage.von(_gemeinsam), same(lage.gemeinsam));
      expect(lage.von(_p1), same(lage.person1));
      expect(lage.von(_p2), same(lage.person2));
      expect((lage.gemeinsam + lage.person1 + lage.person2).summe, 123);
    });

    test('Unpassendes zählt nicht, steht aber für sich da', () {
      final raten = [
        _rate(_tag(2027, 3, 10), id: 1, person: _gemeinsam),
        _rate(_tag(2027, 3, 10), id: 2, person: _p1),
        _rate(_tag(2027, 3, 10), id: 3, person: _p2),
      ];
      final unverheiratet = _lage(raten, form: Steuerform.unverheiratet);
      expect(_nummern(unverheiratet.unpassend), [1]);
      expect(_nummern(unverheiratet.passend), [2, 3]);
      expect(unverheiratet.gemeinsam.leer, isTrue);

      final allein = _lage(raten, form: Steuerform.allein);
      expect(_nummern(allein.unpassend), [3]);
      expect(_nummern(allein.passend), [1, 2]);
      expect(allein.person2.leer, isTrue);
      expect((allein.gemeinsam + allein.person1).summe, 550);
      // Auch nach dem Jahresende fehlt Unpassendes unter den offenen.
      expect(
        _nummern(_lage(raten, form: Steuerform.allein, am: _tag(2028, 1, 1)).offenNachJahresende),
        [1, 2],
      );
    });

    test('nur eine eigene angerechnete Rate mit Betrag trägt die Erklärung', () {
      final offen = [_rate(_tag(2027, 3, 10), person: _p2)];
      expect(_lage(offen, am: _tag(2027, 12, 31)).traegt(_p2), isTrue);
      expect(_lage(offen, am: _tag(2027, 12, 31)).traegt(_p1), isFalse);
      expect(_lage(offen, am: _tag(2028, 1, 1)).traegt(_p2), isFalse);

      final gemeinsam = _lage([_rate(_tag(2027, 3, 10), person: _gemeinsam)]);
      expect([for (final p in Belegperson.values) gemeinsam.traegt(p)], everyElement(isFalse));

      final leer = _lage([_rate(_tag(2027, 3, 10), est: 0, soli: 0, kirche: 0)]);
      expect(leer.traegt(_p1), isFalse);

      // Die Kirchensteuer aus einem anderen Steuerjahr trägt nicht.
      final anderesJahr = _lage(
        [_rate(_tag(2027, 12, 10), bezahltAm: _tag(2028, 1, 5))],
        jahr: 2028,
        am: _tag(2028, 2, 1),
      );
      expect(anderesJahr.sonderausgabe1.gezahlt, 20);
      expect(anderesJahr.traegt(_p1), isFalse);
    });

    test('offene eigene Raten zählen erst nach dem Jahresende und nur mit Betrag', () {
      final raten = [
        _rate(_tag(2027, 3, 10), person: _p2),
        _rate(_tag(2027, 6, 10), person: _p2),
        _rate(_tag(2027, 9, 10), person: _p2, est: 0, soli: 0, kirche: 0),
        _rate(_tag(2027, 9, 10), person: _p2, bezahltAm: _tag(2027, 9, 10)),
        _rate(_tag(2027, 9, 10), person: _gemeinsam),
      ];
      final neujahr = _lage(raten, am: _tag(2028, 1, 1));
      expect(neujahr.offenNachJahresende, hasLength(3));
      expect(neujahr.offeneEigene(_p2), 2);
      expect(neujahr.offeneEigene(_p1), 0);
      expect(neujahr.offeneEigene(_gemeinsam), 0);
      expect(_lage(raten, am: _tag(2027, 12, 31)).offeneEigene(_p2), 0);
    });

    test('die Listen stehen nach Zahltag, dann nach Nummer', () {
      final lage = _lage([
        _rate(_tag(2028, 6, 12), id: 7),
        _rate(_tag(2028, 9, 11), id: 1),
        // Samstag, Zahltag ist Montag, der 12.
        _rate(_tag(2028, 6, 10), id: 8),
        _rate(_tag(2028, 3, 10), id: 9),
      ], jahr: 2028);
      expect(_nummern(lage.passend), [9, 7, 8, 1]);
    });

    test('ohne Raten ist alles leer, und niemand fragt nach der Form', () {
      final lage = ratenlage(
        const [],
        jahr: 2027,
        formVon: (_) => fail('nicht nötig'),
        stichtag: _tag(2027, 7, 1),
      );
      for (final l in [lage, Ratenlage.keine]) {
        expect([for (final p in Belegperson.values) l.von(p).leer], everyElement(isTrue));
        expect(l.sonderausgabe1, keinKirchensteueranteil);
        expect(l.sonderausgabe2, keinKirchensteueranteil);
        expect([...l.passend, ...l.unpassend, ...l.offenNachJahresende], isEmpty);
      }
    });

    test('jede Form wird höchstens einmal gefragt', () {
      final gefragt = <int>[];
      ratenlage(
        [
          ..._vier(person: _gemeinsam),
          _rate(_tag(2026, 12, 10), bezahltAm: _tag(2027, 1, 5)),
          _rate(_tag(2026, 9, 10), bezahltAm: _tag(2027, 1, 5)),
        ],
        jahr: 2027,
        formVon: (j) {
          gefragt.add(j);
          return Steuerform.zusammen;
        },
        stichtag: _tag(2027, 7, 1),
      );
      expect(gefragt..sort(), [2026, 2027]);
    });
  });

  group('Kirchensteuer als Sonderausgabe', () {
    test('zählt im Jahr der Zahlung, offen nur im laufenden Jahr', () {
      Kirchensteueranteil anteil(int jahr, DateTime am, {DateTime? dezemberBezahlt}) => _lage(
            _vier(dezemberBezahlt: dezemberBezahlt),
            jahr: jahr,
            form: Steuerform.allein,
            am: am,
          ).sonderausgabe1;

      // Mit 300 € vom Lohn sind das 380 €, 340 € und 20 €.
      expect(anteil(2027, _tag(2027, 7, 1)), (gezahlt: 40.0, geplant: 40.0));
      expect(anteil(2027, _tag(2027, 12, 31)), (gezahlt: 40.0, geplant: 40.0));
      expect(anteil(2027, _tag(2028, 1, 1)), (gezahlt: 40.0, geplant: 0.0));
      final januar = _tag(2028, 1, 5);
      expect(anteil(2027, januar, dezemberBezahlt: januar), (gezahlt: 40.0, geplant: 0.0));
      expect(anteil(2028, januar, dezemberBezahlt: januar), (gezahlt: 20.0, geplant: 0.0));
    });

    test('offen entscheidet der Zahltag, nicht das Steuerjahr', () {
      final nachtraeglich = [_rate(_tag(2028, 4, 15), steuerjahr: 2027)];
      expect(_lage(nachtraeglich, am: _tag(2027, 12, 31)).sonderausgabe1.geplant, 0);
      expect(
        _lage(nachtraeglich, jahr: 2028, am: _tag(2028, 1, 1)).sonderausgabe1.geplant,
        20,
      );
      // Freitag, der 31.12.2027, bleibt; Sonntag, der 31.12.2028, rückt ins neue Jahr.
      expect(_lage([_rate(_tag(2027, 12, 31))]).sonderausgabe1.geplant, 20);
      final silvester = [_rate(_tag(2028, 12, 31))];
      final am = _tag(2028, 7, 1);
      expect(_lage(silvester, jahr: 2028, am: am).sonderausgabe1.geplant, 0);
      expect(_lage(silvester, jahr: 2029, am: am).sonderausgabe1.geplant, 0);
      expect(_lage(silvester, jahr: 2029, am: _tag(2029, 1, 1)).sonderausgabe1.geplant, 20);
    });

    test('gemeinsame wird nach der Form verteilt', () {
      (Kirchensteueranteil, Kirchensteueranteil) teile(Steuerform form, double betrag) {
        final lage = _lage(
          [
            // Aus einem Jahr mit gemeinsamer Erklärung, damit die Rate immer passt.
            _rate(_tag(2026, 12, 10),
                person: _gemeinsam, kirche: betrag, bezahltAm: _tag(2027, 1, 5)),
          ],
          form: form,
          formen: {2026: Steuerform.zusammen},
        );
        return (lage.sonderausgabe1, lage.sonderausgabe2);
      }

      const vierzig = (gezahlt: 40.0, geplant: 0.0);
      expect(teile(Steuerform.zusammen, 80), (vierzig, vierzig));
      expect(teile(Steuerform.einzeln, 80), (vierzig, vierzig));
      expect(teile(Steuerform.unverheiratet, 80), (vierzig, vierzig));
      expect(
        teile(Steuerform.allein, 80),
        ((gezahlt: 80.0, geplant: 0.0), keinKirchensteueranteil),
      );
      // Ungerundet bei einer Erklärung, in Cent bei zweien.
      expect(teile(Steuerform.zusammen, 80.01).$1.gezahlt, 80.01 / 2);
      expect(teile(Steuerform.zusammen, 80.01).$2.gezahlt, 80.01 / 2);
      expect(teile(Steuerform.einzeln, 80.01).$1.gezahlt, 40.01);
      expect(teile(Steuerform.einzeln, 80.01).$2.gezahlt, 40);
    });

    test('geteilt wird die Summe der gemeinsamen, nicht jede Rate für sich', () {
      final lage = _lage(
        [
          _rate(_tag(2027, 3, 10),
              person: _gemeinsam, kirche: 10.01, bezahltAm: _tag(2027, 3, 10)),
          _rate(_tag(2027, 6, 10),
              person: _gemeinsam, kirche: 10.01, bezahltAm: _tag(2027, 6, 10)),
          _rate(_tag(2027, 6, 10), person: _p2, kirche: 1, bezahltAm: _tag(2027, 6, 10)),
        ],
        form: Steuerform.einzeln,
      );
      expect(lage.sonderausgabe1.gezahlt, 10.01);
      expect(lage.sonderausgabe2.gezahlt, 11.01);
    });

    test('auch die offene gemeinsame wird nach der Form verteilt', () {
      (Kirchensteueranteil, Kirchensteueranteil) teile(Steuerform form) {
        final april = _tag(2027, 4, 15);
        final lage = _lage(
          [
            _rate(_tag(2026, 12, 10),
                person: _gemeinsam, kirche: 10.01, bezahltAm: _tag(2027, 1, 5)),
            _rate(april, steuerjahr: 2026, person: _gemeinsam, kirche: 10.01),
            _rate(april, steuerjahr: 2026, person: _p2, kirche: 3),
          ],
          form: form,
          formen: {2026: Steuerform.zusammen},
          am: _tag(2027, 2, 1),
        );
        return (lage.sonderausgabe1, lage.sonderausgabe2);
      }

      const haelfte = 10.01 / 2;
      expect(
        teile(Steuerform.zusammen),
        ((gezahlt: haelfte, geplant: haelfte), (gezahlt: haelfte, geplant: 3 + haelfte)),
      );
      // Geteilt wird Gezahltes und Geplantes zusammen: je 10,01 €. Einzeln geteilt
      // bekäme Person 1 beide Restcent.
      for (final form in [Steuerform.einzeln, Steuerform.unverheiratet]) {
        expect(
          teile(form),
          ((gezahlt: 5.0, geplant: 5.01), (gezahlt: 5.01, geplant: 8.0)),
          reason: '$form',
        );
      }
      expect(
        teile(Steuerform.allein),
        ((gezahlt: 10.01, geplant: 10.01), keinKirchensteueranteil),
      );
    });

    test('eigene und gemeinsame ergeben zusammen einen glatten Betrag', () {
      final maerz = _tag(2027, 3, 10);
      final lage = _lage(
        [
          _rate(maerz, kirche: 0.10, bezahltAm: maerz),
          _rate(maerz, person: _gemeinsam, kirche: 0.20, bezahltAm: maerz),
        ],
        form: Steuerform.allein,
      );
      expect(lage.sonderausgabe1.gezahlt, 0.3);
    });

    test('ob sie passt, sagt das Steuerjahr der Rate, nicht das Jahr der Zahlung', () {
      final ausZusammen = _lage(
        [_rate(_tag(2026, 12, 10), person: _gemeinsam, bezahltAm: _tag(2027, 1, 5))],
        formen: {2026: Steuerform.zusammen, 2027: Steuerform.unverheiratet},
      );
      expect(ausZusammen.sonderausgabe1.gezahlt, 10);
      expect(ausZusammen.sonderausgabe2.gezahlt, 10);

      final ausUnverheiratet = _lage(
        [_rate(_tag(2027, 12, 10), person: _gemeinsam, bezahltAm: _tag(2028, 1, 5))],
        jahr: 2028,
        formen: {2027: Steuerform.unverheiratet, 2028: Steuerform.zusammen},
        am: _tag(2028, 2, 1),
      );
      expect(ausUnverheiratet.sonderausgabe1, keinKirchensteueranteil);
      expect(ausUnverheiratet.sonderausgabe2, keinKirchensteueranteil);
    });

    test('eigene bleibt bei der Person; rechnet nur Person 1, geht Person 2 leer aus', () {
      final raten = [_rate(_tag(2026, 12, 10), person: _p2, bezahltAm: _tag(2027, 1, 5))];
      for (final form in [Steuerform.zusammen, Steuerform.einzeln, Steuerform.unverheiratet]) {
        final lage = _lage(raten, form: form);
        expect(lage.sonderausgabe1.gezahlt, 0, reason: '$form');
        expect(lage.sonderausgabe2.gezahlt, 20, reason: '$form');
      }
      final allein =
          _lage(raten, formen: {2026: Steuerform.unverheiratet, 2027: Steuerform.allein});
      expect(allein.sonderausgabe1, keinKirchensteueranteil);
      expect(allein.sonderausgabe2, keinKirchensteueranteil);
    });
  });

  group('Ungültiger Betrag', () {
    Matcher wirft(String tag) => throwsA(isA<UnsupportedError>()
        .having((e) => e.message, 'message', contains('Vorauszahlung vom $tag')));

    test('trifft das Steuerjahr der Rate, wenn sie passt; sonst steht sie nur da', () {
      for (final person in Belegperson.values) {
        final raten = [_rate(_tag(2027, 3, 10), person: person, soli: double.nan)];
        for (final form in Steuerform.values) {
          if (passtZumHaushalt(person, form)) {
            expect(() => _lage(raten, form: form), wirft('10.03.2027'), reason: '$person $form');
          } else {
            final lage = _lage(raten, form: form);
            expect(lage.unpassend, raten, reason: '$person $form');
            expect(lage.passend, isEmpty);
            expect(lage.von(person).leer, isTrue);
          }
        }
        expect(_lage(raten, jahr: 2028).passend, isEmpty);
      }
    });

    test('auch eine beschädigte Kirchensteuer stört unpassend nicht', () {
      for (final kirche in [double.nan, double.infinity]) {
        for (final bezahltAm in [null, _tag(2027, 3, 9)]) {
          final raten = [
            _rate(_tag(2027, 3, 10), person: _p2, kirche: kirche, bezahltAm: bezahltAm),
            ..._vier(),
          ];
          final lage = _lage(raten, form: Steuerform.allein);
          expect(lage.unpassend, [raten.first]);
          expect(lage.person1.summe, 1100);
          expect(lage.sonderausgabe1, (gezahlt: 40, geplant: 40));
        }
      }
    });

    test('offen nach dem Jahresende zählt sie nicht mehr und steht bei den offenen', () {
      final danach = _tag(2028, 1, 1);
      for (final falsch in [double.nan, double.infinity]) {
        final offen = _rate(_tag(2027, 3, 10), est: falsch, kirche: falsch);
        final lage = _lage([offen], am: danach);
        expect(lage.passend, [offen]);
        expect(lage.offenNachJahresende, [offen]);
        expect((lage.person1.leer, lage.offeneEigene(_p1)), (true, 1));
        // Bezahlt wird sie angerechnet, auch wenn das Jahr vorbei ist.
        final bezahlt = _rate(_tag(2027, 3, 10), est: falsch, bezahltAm: _tag(2027, 3, 9));
        expect(() => _lage([bezahlt], am: danach), wirft('10.03.2027'));
      }
    });

    test('trifft das Jahr der Zahlung nur bei der Kirchensteuer', () {
      Vorauszahlung rate({double soli = 0, double kirche = 20}) => _rate(
            _tag(2027, 12, 10),
            soli: soli,
            kirche: kirche,
            bezahltAm: _tag(2028, 1, 5),
          );
      final am = _tag(2028, 2, 1);
      for (final kirche in [double.nan, double.infinity]) {
        expect(() => _lage([rate(kirche: kirche)], jahr: 2028, am: am), wirft('10.12.2027'));
        expect(_lage([rate(kirche: kirche)], jahr: 2026, am: am).passend, isEmpty);
      }
      expect(
        _lage([rate(soli: double.nan)], jahr: 2028, am: am).sonderausgabe1.gezahlt,
        20,
      );
    });
  });

  group('Gemeinsame Raten auf zwei Erklärungen', () {
    void pruefe(double betrag, (double, double) schuld, (double, double) anteile) => expect(
          teileGemeinsam(betrag, restschuld1: schuld.$1, restschuld2: schuld.$2),
          anteile,
          reason: '$betrag auf $schuld',
        );

    test('reicht es für beide, geht der Überschuss je zur Hälfte', () {
      pruefe(10000, (5000, 3000), (6000, 4000));
      pruefe(900, (450, 0), (675, 225));
      pruefe(10000, (4000, 0), (7000, 3000));
      pruefe(100.01, (0, 0), (50.01, 50));
      pruefe(8000, (5000, 3000), (5000, 3000));
      pruefe(8000.01, (5000, 3000), (5000.01, 3000));
    });

    test('reicht es nicht, bekommt jede ihre Hälfte, höchstens ihre Restschuld', () {
      pruefe(10000, (8000, 4000), (6000, 4000));
      pruefe(10000, (4000, 8000), (4000, 6000));
      pruefe(1000, (800, 700), (500, 500));
      pruefe(100.01, (800, 700), (50.01, 50));
      pruefe(7999.99, (5000, 3000), (4999.99, 3000));
    });

    test('0 und ein negativer Betrag', () {
      pruefe(0, (100, 50), (0, 0));
      pruefe(0, (0, 0), (0, 0));
      pruefe(-10, (0, 0), (-5, -5));
      pruefe(-10, (100, 50), (-5, -5));
    });

    test('ein ungültiger Betrag wird nicht geteilt', () {
      for (final falsch in [double.nan, double.infinity]) {
        expect(
          () => teileGemeinsam(falsch, restschuld1: 0, restschuld2: 0),
          throwsUnsupportedError,
        );
      }
    });

    test('die Anteile ergeben zusammen immer genau den Betrag', () {
      final zufall = Random(4711);
      double cent(int bis) => zufall.nextInt(bis) / 100;
      int inCent(double x) => (x * 100).round();
      for (var i = 0; i < 5000; i++) {
        final gezahlt = zufall.nextInt(4) == 0 ? 0.0 : cent(500000);
        final geplant = zufall.nextInt(4) == 0 ? 0.0 : cent(i.isEven ? 500000 : 5);
        final schuld1 = zufall.nextInt(4) == 0 ? 0.0 : cent(600000);
        final schuld2 = zufall.nextInt(4) == 0 ? 0.0 : cent(600000);
        final grund = '$gezahlt + $geplant auf $schuld1, $schuld2';
        final (a, b) = teileGemeinsameRaten(
          Ratenanteil(gezahlt: _nurEst(gezahlt), geplant: _nurEst(geplant)),
          restschuld1: _nurEst(schuld1),
          restschuld2: _nurEst(schuld2),
        );
        expect(inCent(a.summe) + inCent(b.summe), inCent(gezahlt) + inCent(geplant),
            reason: grund);
        expect(inCent(a.davonGeplant) + inCent(b.davonGeplant), inCent(geplant), reason: grund);
        for (final x in [a, b]) {
          for (final teil in [x.gezahlt.einkommensteuer, x.geplant.einkommensteuer]) {
            expect(teil, greaterThanOrEqualTo(0), reason: grund);
            expect(teil, inCent(teil) / 100, reason: '$grund: glatte Cent');
          }
        }
        // Reicht der Betrag, ist jede Restschuld gedeckt; sonst bekommt niemand mehr.
        final reicht = inCent(gezahlt) + inCent(geplant) >= inCent(schuld1) + inCent(schuld2);
        for (final (x, schuld) in [(a, schuld1), (b, schuld2)]) {
          expect(
            inCent(x.summe),
            reicht ? greaterThanOrEqualTo(inCent(schuld)) : lessThanOrEqualTo(inCent(schuld)),
            reason: grund,
          );
        }
      }
    });

    test('der geplante Teil folgt den Anteilen', () {
      // 1.000 € mit 500 € geplant, geteilt in 700 € und 300 €.
      final (a, b) = teileGemeinsameRaten(
        Ratenanteil(gezahlt: _nurEst(500), geplant: _nurEst(500)),
        restschuld1: _nurEst(400),
        restschuld2: _nurEst(0),
      );
      expect((a.summe, b.summe), (700, 300));
      expect((a.davonGeplant, b.davonGeplant), (350, 150));
      expect((summeVon(a.gezahlt), summeVon(b.gezahlt)), (350, 150));
    });

    test('nie ist mehr geplant, als jemand bekommt', () {
      // Alles geplant: Jeder Anteil ist ganz geplant, auch der Cent.
      final (a, b) = teileGemeinsameRaten(
        Ratenanteil(geplant: _nurEst(0.03)),
        restschuld1: _nurEst(0),
        restschuld2: _nurEst(0),
      );
      expect((a.davonGeplant, b.davonGeplant), (0.02, 0.01));
      expect((summeVon(a.gezahlt), summeVon(b.gezahlt)), (0, 0));
      // Ein geplanter Cent von dreien: zwei Drittel davon sind aufgerundet einer.
      final (c, d) = teileGemeinsameRaten(
        Ratenanteil(gezahlt: _nurEst(0.02), geplant: _nurEst(0.01)),
        restschuld1: _nurEst(0),
        restschuld2: _nurEst(0),
      );
      expect((c.davonGeplant, d.davonGeplant), (0.01, 0));
      expect((summeVon(c.gezahlt), summeVon(d.gezahlt)), (0.01, 0.01));
    });

    test('heben sich Beträge aus fremden Daten auf, teilt sich das Geplante je zur Hälfte', () {
      for (final (gezahlt, geplant) in [(-200.0, 200.0), (-100.0, 200.0), (-300.0, 200.0)]) {
        final (a, b) = teileGemeinsameRaten(
          Ratenanteil(gezahlt: _nurEst(gezahlt), geplant: _nurEst(geplant)),
          restschuld1: _nurEst(0),
          restschuld2: _nurEst(0),
        );
        expect((a.davonGeplant, b.davonGeplant), (100, 100));
        expect((summeVon(a.gezahlt), summeVon(b.gezahlt)), (gezahlt / 2, gezahlt / 2));
      }
    });

    test('ein negativer geplanter Teil aus fremden Daten folgt ebenso den Anteilen', () {
      final (a, b) = teileGemeinsameRaten(
        Ratenanteil(gezahlt: _nurEst(110), geplant: _nurEst(-10)),
        restschuld1: _nurEst(40),
        restschuld2: _nurEst(0),
      );
      expect((a.davonGeplant, b.davonGeplant), (-7, -3));
      expect((summeVon(a.gezahlt), summeVon(b.gezahlt)), (77, 33));
    });

    test('jede Steuerart teilt sich für sich', () {
      const gemeinsam = Ratenanteil(
        gezahlt: (einkommensteuer: 6000, soli: 60, kirchensteuer: 500),
        geplant: (einkommensteuer: 4000, soli: 40, kirchensteuer: 400),
      );
      final (a, b) = teileGemeinsameRaten(
        gemeinsam,
        restschuld1: (einkommensteuer: 5000, soli: 0, kirchensteuer: 450),
        restschuld2: (einkommensteuer: 3000, soli: 80, kirchensteuer: 0),
      );
      // Die Anteile sind 6.000/4.000 €, 10/90 € und 675/225 €.
      expect(a.gezahlt, (einkommensteuer: 3600.0, soli: 6.0, kirchensteuer: 375.0));
      expect(b.gezahlt, (einkommensteuer: 2400.0, soli: 54.0, kirchensteuer: 125.0));
      expect(a.geplant, (einkommensteuer: 2400.0, soli: 4.0, kirchensteuer: 300.0));
      expect(b.geplant, (einkommensteuer: 1600.0, soli: 36.0, kirchensteuer: 100.0));
      expect((a + b).gezahlt, gemeinsam.gezahlt);
      expect((a + b).geplant, gemeinsam.geplant);
    });
  });

  group('Prüfungen beim Eintragen', () {
    test('fällig vom Beginn des Steuerjahres bis zum Ende des übernächsten', () {
      const fehler = 'Der Tag muss zwischen dem 01.01.2027 und dem 31.12.2029 liegen.';
      expect(faelligAmPruefen(_tag(2026, 12, 31), 2027), fehler);
      expect(faelligAmPruefen(_tag(2027, 1, 1), 2027), isNull);
      expect(faelligAmPruefen(_tag(2029, 12, 31), 2027), isNull);
      expect(faelligAmPruefen(DateTime(2029, 12, 31, 18), 2027), isNull);
      expect(faelligAmPruefen(_tag(2030, 1, 1), 2027), fehler);
    });

    test('mindestens ein Betrag, keiner negativ', () {
      const leer = 'Trag mindestens einen Betrag ein.';
      const negativ = 'Der Wert darf nicht negativ sein';
      expect(betraegePruefen(keineSteuerbetraege), leer);
      expect(betraegePruefen(_nurEst(0.004)), leer);
      expect(betraegePruefen(_nurEst(0.01)), isNull);
      expect(betraegePruefen((einkommensteuer: 0, soli: 0.01, kirchensteuer: 0)), isNull);
      expect(betraegePruefen((einkommensteuer: 0, soli: 0, kirchensteuer: 0.01)), isNull);
      expect(betraegePruefen((einkommensteuer: 250, soli: -0.01, kirchensteuer: 0)), negativ);
      expect(betraegePruefen(_nurEst(double.nan)), 'Bitte eine Zahl angeben');
    });

    test('gleich ist eine Rate mit Steuerjahr, Person und Tag aus dem Bescheid', () {
      final raten = [
        _rate(_tag(2027, 3, 10), id: 5),
        _rate(_tag(2027, 3, 10), id: 2, bezahltAm: _tag(2027, 3, 9)),
        _rate(_tag(2027, 3, 10), id: 3, person: _p2),
        _rate(_tag(2027, 3, 11), id: 4),
        _rate(_tag(2027, 3, 10), id: 6, steuerjahr: 2026),
      ];
      List<int> gleiche({int? ausser}) => _nummern(gleicheRaten(
            raten,
            steuerjahr: 2027,
            person: _p1,
            faelligAm: DateTime(2027, 3, 10, 9),
            ausser: ausser,
          ));
      expect(gleiche(), [2, 5]);
      expect(gleiche(ausser: 5), [2]);
    });

    test('der Satzanfang nennt die offenen eigenen Raten', () {
      expect(nichtsEigenes('Petra', offeneRaten: 0), 'Für Petra ist nichts Eigenes eingetragen');
      expect(
        nichtsEigenes('Petra', offeneRaten: 1),
        'Für Petra zählt noch nichts Eigenes: Eine eigene Rate ist nicht als bezahlt eingetragen',
      );
      expect(
        nichtsEigenes('Petra', offeneRaten: 2),
        'Für Petra zählt noch nichts Eigenes: '
        '2 eigene Raten sind nicht als bezahlt eingetragen',
      );
    });
  });
}
