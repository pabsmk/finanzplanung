// Die Steuerschätzung mit zwei Erklärungen und für eine Person: Jede Erklärung
// wird vollständig für sich gerechnet, das Jahr ist ihre Summe.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/erklaerungsschaetzung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = Belegperson.person1;
const _p2 = Belegperson.person2;
const _gemeinsam = Belegperson.gemeinsam;

const _spende = 'Spenden & Mitgliedsbeiträge';
const _dienste = 'Haushaltsnahe Dienstleistungen';
const _handwerker = 'Handwerkerleistungen (Arbeitskosten)';
const _krankheit = 'Krankheitskosten';

const _lohn1 = Personenangaben(
  bruttolohn: 48000,
  lohnsteuer: 5950,
  rvArbeitnehmer: 4464,
  rvArbeitgeber: 4464,
  krankenversicherung: 3984,
  pflegeversicherung: 1152,
  arbeitslosenversicherung: 624,
);

const _lohn2 = Personenangaben(
  bruttolohn: 32000,
  lohnsteuer: 2350,
  rvArbeitnehmer: 2976,
  rvArbeitgeber: 2976,
  krankenversicherung: 2656,
  pflegeversicherung: 768,
  arbeitslosenversicherung: 416,
);

Steuerbeleg _beleg(String kategorie, double betrag, [Belegperson person = _gemeinsam]) =>
    Steuerbeleg(
      datum: DateTime.utc(2026, 5, 1),
      beschreibung: kategorie,
      kategorie: kategorie,
      person: person,
      betrag: betrag,
    );

final _parameter = Parametersatz.ausSeed(2026, steuerparameter2026);

Steuerschaetzung _rechne({
  Personenangaben person1 = const Personenangaben(),
  Personenangaben person2 = const Personenangaben(),
  Steuerform form = Steuerform.unverheiratet,
  int kinder = 0,
  double kapitalertraege = 0,
  double kapitalertragsteuer = 0,
  List<Steuerbeleg> belege = const [],
}) =>
    Steuerschaetzung.berechne(
      haushalt: Haushaltsangaben(
        steuerjahr: 2026,
        form: form,
        kinder: kinder,
        kapitalertraege: kapitalertraege,
        einbehalteneKapitalertragsteuer: kapitalertragsteuer,
      ),
      person1: person1,
      person2: person2,
      belege: belege,
      parameter: _parameter,
    );

/// Zu versteuerndes Einkommen, Steuer laut Tarif und Ergebnis.
void _erwarte(Erklaerungsschaetzung? e, double zvE, int tarif, double ergebnis) {
  expect(e!.zuVersteuerndesEinkommen, closeTo(zvE, 1e-6));
  expect(e.einkommensteuerTarif, tarif);
  expect(e.erstattung, closeTo(ergebnis, 1e-6));
}

/// Alle Werte des Jahres.
List<num> _jahreswerte(Steuerschaetzung s) => [
      s.kapitalertraege,
      s.einbehalteneKapitalertragsteuer,
      s.sparerPauschbetrag,
      s.steuerpflichtigeKapitalertraege,
      s.abgeltungsteuer,
      s.summeEinkuenfte,
      s.sonderausgaben,
      s.aussergewoehnlicheBelastungen,
      s.zumutbareBelastung,
      s.abziehbareBelastungen,
      s.zuVersteuerndesEinkommen,
      s.einkommensteuerTarif,
      s.ermaessigung35a,
      s.festzusetzendeSteuer,
      s.solidaritaetszuschlag,
      s.kirchensteuer,
      s.steuerGesamt,
      s.bereitsGezahlt,
      s.ergebnisEinkommensteuer,
      s.ergebnisKapital,
      s.erstattung,
      s.durchschnittssteuersatz,
    ];

/// Alle Werte einer Erklärung, in derselben Reihenfolge.
List<num> _erklaerungswerte(Erklaerungsschaetzung e) => [
      e.kapitalertraege,
      e.einbehalteneKapitalertragsteuer,
      e.sparerPauschbetrag,
      e.steuerpflichtigeKapitalertraege,
      e.abgeltungsteuer,
      e.summeEinkuenfte,
      e.sonderausgaben,
      e.aussergewoehnlicheBelastungen,
      e.zumutbareBelastung,
      e.abziehbareBelastungen,
      e.zuVersteuerndesEinkommen,
      e.einkommensteuerTarif,
      e.ermaessigung35a,
      e.festzusetzendeSteuer,
      e.solidaritaetszuschlag,
      e.kirchensteuer,
      e.steuerGesamt,
      e.bereitsGezahlt,
      e.ergebnisEinkommensteuer,
      e.ergebnisKapital,
      e.erstattung,
      e.durchschnittssteuersatz,
    ];

void main() {
  group('Zahlenbeispiele mit zwei Erklärungen', () {
    test('zwei Löhne, gemeinsame Spende und Kapitalerträge', () {
      Steuerschaetzung mit(Steuerform form) => _rechne(
            form: form,
            person1: _lohn1,
            person2: _lohn2,
            kapitalertraege: 1800,
            kapitalertragsteuer: 450,
            belege: [_beleg(_spende, 301)],
          );
      final s = mit(Steuerform.unverheiratet);
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect(s.erklaerungen, [e1, e2]);
      expect(s.zaehlende, [e1, e2]);
      expect(e1.schluessel, (steuerjahr: 2026, person: _p1));
      expect((e1.koepfe, e1.anteilHoechstbetrag35a), (1, 0.5));

      expect((e1.summeEinkuenfte, e2.summeEinkuenfte), (46770, 30770));
      expect((e1.sonderausgaben, e2.sonderausgaben), (9591.5, 6444.5));
      _erwarte(e1, 37178.5, 6330, -155);
      _erwarte(e2, 24325.5, 2672, -97);
      expect((e1.ergebnisEinkommensteuer, e1.ergebnisKapital), (-380, 225));
      expect((e2.ergebnisEinkommensteuer, e2.ergebnisKapital), (-322, 225));

      expect(s.summeEinkuenfte, 77540);
      expect(s.zuVersteuerndesEinkommen, 61504);
      expect(s.einkommensteuerTarif, 9002);
      expect(s.bereitsGezahlt, 8300);
      expect(s.abgeltungsteuer, 0);
      expect(s.sparerPauschbetrag, 2000);
      expect(s.ergebnisKapital, 450);
      expect(s.erstattung, -252);
      expect(s.durchschnittssteuersatz, 9002 / 61504);
      expect(s.zuVersteuerndesEinkommenVon(s.person1), 37178.5);
      expect(s.einkommensteuerVon(s.person2), 2672);
      expect(s.summe((p) => p.angaben.bruttolohn), 80000);
      expect(s.verfallend, isNull);
      expect(s.person2Uebergangen, isFalse);

      // Verheiratet mit zwei Erklärungen: dieselben Beträge.
      expect(_jahreswerte(mit(Steuerform.einzeln)), _jahreswerte(s));

      final zusammen = mit(Steuerform.zusammen);
      expect(zusammen.erstattung, closeTo(-110, 1e-6));
      expect(zusammen.erklaerungVon(_gemeinsam), same(zusammen.erklaerungen.single));
      expect(zusammen.erklaerungVon(_p1), isNull);
      expect(zusammen.erklaerungen.single.anteilHoechstbetrag35a, 1);
    });

    test('Lohn und Rente', () {
      final s = _rechne(
        person1: _lohn1,
        person2: Personenangaben(
          rentenbeginn: DateTime.utc(2020, 1, 1),
          gesetzlicheRente: 1500,
          rentenfreibetragBescheid: 3060,
        ),
        kapitalertraege: 1600,
        kapitalertragsteuer: 400,
      );
      _erwarte(s.erklaerungVon(_p1), 37293, 6365, -215);
      final rente = s.erklaerungVon(_p2)!;
      _erwarte(rente, 12471, 17, 183);
      expect(rente.summeEinkuenfte, 14838);
      expect(rente.sonderausgaben, 2367);
      expect(s.einkommensteuerTarif, 6382);
      expect(s.erstattung, -32);
      expect(s.jahrHatEinkuenfte, isTrue);
    });

    test('eine Person ohne eigene Angaben: Ihre Hälfte ist nicht eingerechnet', () {
      Steuerschaetzung mit(Steuerform form) => _rechne(
            form: form,
            person1: _lohn1,
            kapitalertraege: 3000,
            kapitalertragsteuer: 500,
            belege: [_beleg(_spende, 500)],
          );
      final s = mit(Steuerform.unverheiratet);
      final e1 = s.erklaerungVon(_p1)!;
      expect(e1.sonderausgaben, 9691);
      expect((e1.ergebnisEinkommensteuer, e1.ergebnisKapital), (-349, 125));
      _erwarte(e1, 37079, 6299, -224);
      expect(s.erstattung, -224);
      expect(s.zaehlende, [e1]);
      expect(s.erklaerungVon(_p2)!.zaehlt, isFalse);
      expect((s.kapitalertraege, s.einbehalteneKapitalertragsteuer), (1500, 250));
      expect(s.sparerPauschbetrag, 1000);
      expect(
        s.verfallend,
        (person: _p2, belege: 250, kapitalertraege: 1500, kapitalertragsteuer: 250),
      );
      expect(_jahreswerte(mit(Steuerform.einzeln)), _jahreswerte(s));

      // Dieselben Angaben bei einer Person: Alles zählt, nichts verfällt.
      final allein = mit(Steuerform.allein);
      expect(allein.sonderausgaben, 9941);
      expect((allein.ergebnisEinkommensteuer, allein.ergebnisKapital), (-273, 0));
      _erwarte(allein.erklaerungVon(_gemeinsam), 36829, 6223, -273);
      expect(allein.erstattung, -273);
      expect(allein.verfallend, isNull);
    });

    test('ungerade Cent', () {
      final s = _rechne(
        person1: _lohn1,
        person2: _lohn2,
        kapitalertraege: 2500.37,
        kapitalertragsteuer: 125.09,
        belege: [_beleg(_spende, 250.01)],
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect((s.person1.spenden, s.person2.spenden), (125.01, 125));
      expect((e1.kapitalertraege, e2.kapitalertraege), (1250.19, 1250.18));
      expect(
        (e1.einbehalteneKapitalertragsteuer, e2.einbehalteneKapitalertragsteuer),
        (62.55, 62.54),
      );
      expect((e1.abgeltungsteuer, e2.abgeltungsteuer), (62.55, 62.55));
      _erwarte(e1, 37203.99, 6337, -387);
      _erwarte(e2, 24351, 2679, -329.01);
      expect(s.einkommensteuerTarif, 9016);
      expect(s.abgeltungsteuer, 125.1);
      expect(s.ergebnisKapital, -0.01);
      expect(s.erstattung, -716.01);
      expect(s.kapitalertraege, 2500.37);
    });

    test('§ 35a über den Höchstbeträgen: je Person die Hälfte', () {
      final s = _rechne(
        person1: _lohn1,
        person2: _lohn2,
        belege: [_beleg(_dienste, 30000), _beleg(_handwerker, 8000)],
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect((e1.ermaessigung35a, e2.ermaessigung35a), (2600, 2600));
      expect((e1.festzusetzendeSteuer, e2.festzusetzendeSteuer), (3765, 103));
      expect(e1.erstattung, closeTo(2185, 1e-6));
      expect(e2.erstattung, closeTo(2247, 1e-6));
      expect(s.ermaessigung35a, 5200);
      expect(s.festzusetzendeSteuer, 3868);
      expect(s.erstattung, 4432);
    });

    test('Handwerker im Verhältnis 80 zu 20: Ungenutztes geht nicht über', () {
      final s = _rechne(
        person1: _lohn1,
        person2: _lohn2,
        belege: [_beleg(_handwerker, 8000, _p1), _beleg(_handwerker, 2000, _p2)],
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect((e1.ermaessigung35a, e2.ermaessigung35a), (600, 400));
      expect((e1.festzusetzendeSteuer, e2.festzusetzendeSteuer), (5765, 2303));
      expect(e1.erstattung, closeTo(185, 1e-6));
      expect(e2.erstattung, closeTo(47, 1e-6));
      expect(s.erstattung, 232);
    });

    test('Kirchensteuer nur bei der Person, die Mitglied ist', () {
      final s = _rechne(
        person1: const Personenangaben(
          kirchenmitglied: true,
          bruttolohn: 48000,
          lohnsteuer: 5950,
          kirchensteuer: 535.5,
          rvArbeitnehmer: 4464,
          rvArbeitgeber: 4464,
          krankenversicherung: 3984,
          pflegeversicherung: 1152,
          arbeitslosenversicherung: 624,
        ),
        person2: _lohn2,
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect(e1.sonderausgaben, 9976.5);
      _erwarte(e1, 36793.5, 6212, -285.58);
      expect((e1.kirchensteuer, e2.kirchensteuer), (559.08, 0));
      expect(e1.bereitsGezahlt, 6485.5);
      expect(e2.einkommensteuerTarif, 2703);
      expect(e2.erstattung, closeTo(-353, 1e-6));
      expect(s.steuerGesamt, 9474.08);
      expect(s.erstattung, -638.58);
    });

    test('außergewöhnliche Belastungen: zumutbar nach den eigenen Einkünften', () {
      final s = _rechne(
        person1: _lohn1,
        person2: _lohn2,
        belege: [_beleg(_krankheit, 6000)],
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect((e1.zumutbareBelastung, e1.abziehbareBelastungen), (2653, 347));
      expect((e2.zumutbareBelastung, e2.abziehbareBelastungen), (1693, 1307));
      _erwarte(e1, 36946, 6259, -309);
      _erwarte(e2, 23133, 2362, -12);
      expect(s.zumutbareBelastung, 2653 + 1693);
      expect(s.erstattung, -321);
    });
  });

  group('Jede Person für sich', () {
    test('eine von zwei Erklärungen gleicht der einer Person mit denselben Beträgen', () {
      final s = _rechne(
        person1: _lohn1,
        person2: _lohn2,
        kapitalertraege: 2500.37,
        kapitalertragsteuer: 125.09,
        // Alles unter den halben Höchstbeträgen.
        belege: [
          _beleg(_spende, 250.01),
          _beleg('Arbeitsmittel', 1999.99),
          _beleg(_dienste, 700),
          _beleg(_handwerker, 900, _p2),
          _beleg(_krankheit, 9000),
        ],
      );
      final person1 = _rechne(
        form: Steuerform.allein,
        person1: _lohn1,
        kapitalertraege: 1250.19,
        kapitalertragsteuer: 62.55,
        belege: [
          _beleg(_spende, 125.01, _p1),
          _beleg('Arbeitsmittel', 1000, _p1),
          _beleg(_dienste, 350, _p1),
          _beleg(_krankheit, 4500, _p1),
        ],
      );
      final person2 = _rechne(
        form: Steuerform.allein,
        person1: _lohn2,
        kapitalertraege: 1250.18,
        kapitalertragsteuer: 62.54,
        belege: [
          _beleg(_spende, 125, _p1),
          _beleg('Arbeitsmittel', 999.99, _p1),
          _beleg(_dienste, 350, _p1),
          _beleg(_handwerker, 900, _p1),
          _beleg(_krankheit, 4500, _p1),
        ],
      );
      expect(_erklaerungswerte(s.erklaerungVon(_p1)!), _jahreswerte(person1));
      expect(_erklaerungswerte(s.erklaerungVon(_p2)!), _jahreswerte(person2));
    });

    test('Belastungen bei ungleichen Einkünften', () {
      final s = _rechne(
        person1: const Personenangaben(bruttolohn: 41230),
        person2: const Personenangaben(bruttolohn: 11230),
        belege: [_beleg(_krankheit, 4000)],
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect((e1.summeEinkuenfte, e2.summeEinkuenfte), (40000, 10000));
      expect((e1.zumutbareBelastung, e1.abziehbareBelastungen), (2247, 0));
      expect((e2.zumutbareBelastung, e2.abziehbareBelastungen), (500, 1500));
    });

    test('Solidaritätszuschlag mit eigener Freigrenze', () {
      final s = _rechne(
        person1: const Personenangaben(bruttolohn: 80000),
        person2: const Personenangaben(bruttolohn: 80000),
      );
      for (final e in s.erklaerungen) {
        expect(e.festzusetzendeSteuer, 21932);
        expect(e.solidaritaetszuschlag, 188.26);
      }
      expect(s.solidaritaetszuschlag, 376.52);
    });

    test('nicht verbrauchte Ermäßigung nach § 35a geht nicht auf die andere Person über', () {
      final s = _rechne(
        person1: _lohn1,
        person2: const Personenangaben(bruttolohn: 16000),
        belege: [_beleg(_dienste, 10000), _beleg(_handwerker, 8000)],
      );
      final e1 = s.erklaerungVon(_p1)!;
      final e2 = s.erklaerungVon(_p2)!;
      expect((e1.einkommensteuerTarif, e2.einkommensteuerTarif), (6365, 386));
      expect((e1.ermaessigung35a, e2.ermaessigung35a), (1600, 1600));
      expect((e1.festzusetzendeSteuer, e2.festzusetzendeSteuer), (4765, 0));
      expect(s.festzusetzendeSteuer, 4765);
    });

    test('Kinderbetreuung und Schulgeld: halber Höchstbetrag je Person, bei einer der ganze', () {
      (double, double, double, double) mit(Steuerform form) {
        final s = _rechne(
          form: form,
          person1: _lohn1,
          person2: _lohn2,
          kinder: 1,
          belege: [_beleg('Kinderbetreuung', 7000), _beleg('Schulgeld', 20000)],
        );
        return (
          s.person1.kinderbetreuung,
          s.person2.kinderbetreuung,
          s.person1.schulgeld,
          s.person2.schulgeld,
        );
      }

      for (final form in [Steuerform.zusammen, Steuerform.einzeln, Steuerform.unverheiratet]) {
        expect(mit(form), (2400, 2400, 2500, 2500), reason: form.text);
      }
      expect(mit(Steuerform.allein), (4800, 0, 5000, 0));
    });

    test('eine Person: volle Höchstbeträge nach § 35a', () {
      final s = _rechne(
        form: Steuerform.allein,
        person1: const Personenangaben(bruttolohn: 80000),
        belege: [_beleg(_dienste, 30000), _beleg(_handwerker, 8000)],
      );
      expect(s.ermaessigung35a, 5200);
      expect(s.sparerPauschbetrag, 1000);
    });
  });

  group('Welche Erklärung zählt', () {
    List<bool> zaehlt({
      Personenangaben person1 = const Personenangaben(),
      Personenangaben person2 = const Personenangaben(),
      List<Steuerbeleg> belege = const [],
    }) =>
        [
          for (final e in _rechne(
            person1: person1,
            person2: person2,
            belege: belege,
            kapitalertraege: 5000,
          ).erklaerungen)
            e.zaehlt,
        ];

    test('eigene Angaben mit einem Betrag tragen eine Erklärung', () {
      for (final angaben in [
        const Personenangaben(bruttolohn: 1),
        const Personenangaben(lohnersatz: 1),
        const Personenangaben(kapitalertraege: 1),
        const Personenangaben(kapitalertragsteuer: 1),
        Personenangaben(rentenbeginn: DateTime.utc(2026, 12, 1), gesetzlicheRente: 1),
      ]) {
        expect(zaehlt(person1: _lohn1, person2: angaben), [true, true]);
        expect(zaehlt(person2: angaben), [false, true]);
      }
      expect(zaehlt(person1: _lohn1, belege: [_beleg(_spende, 50, _p2)]), [true, true]);
    });

    test('0 €, Info-Belege, spätere Renten und gemeinsame Beträge tragen keine', () {
      for (final angaben in [
        const Personenangaben(),
        const Personenangaben(kapitalertraege: 0, kapitalertragsteuer: 0, lohnersatz: 0),
        Personenangaben(rentenbeginn: DateTime.utc(2027, 1, 1), gesetzlicheRente: 1500),
      ]) {
        expect(zaehlt(person1: _lohn1, person2: angaben), [true, false]);
      }
      expect(
        zaehlt(person1: _lohn1, belege: [_beleg('Riester-Beiträge', 1200, _p2)]),
        [true, false],
      );
      expect(zaehlt(person1: _lohn1, belege: [_beleg(_spende, 500)]), [true, false]);
    });

    test('trägt keine Person etwas, zählen beide', () {
      expect(zaehlt(), [true, true]);
      expect(zaehlt(belege: [_beleg(_spende, 500)]), [true, true]);
      final s = _rechne(kapitalertraege: 5000);
      expect(s.kapitalertraege, 5000);
      expect(s.verfallend, isNull);
    });

    test('eine einzige Erklärung zählt immer', () {
      final s = _rechne(
        form: Steuerform.zusammen,
        kapitalertraege: 5000,
        kapitalertragsteuer: 1000,
      );
      expect(s.erklaerungen.single.zaehlt, isTrue);
      expect(s.erstattung, 250);
      expect(_rechne(form: Steuerform.allein).erklaerungen.single.zaehlt, isTrue);
    });

    test('nichts verfällt, wenn es nichts zu teilen gibt', () {
      expect(_rechne(person1: _lohn1).verfallend, isNull);
      // Info-Belege gehen nirgends ein und verfallen deshalb nicht.
      expect(
        _rechne(person1: _lohn1, belege: [_beleg('Riester-Beiträge', 900)]).verfallend,
        isNull,
      );
      // Person 1 bekommt den Restcent, auch wenn ihre Erklärung nicht zählt.
      expect(
        _rechne(
          person2: _lohn2,
          belege: [_beleg(_spende, 25.01), _beleg(_krankheit, 0.01)],
        ).verfallend,
        (person: _p1, belege: 12.52, kapitalertraege: 0, kapitalertragsteuer: 0),
      );
    });

    test('ohne Belege verfällt allein der Anteil an Kapitalerträgen und Steuer', () {
      expect(
        _rechne(person1: _lohn1, kapitalertraege: 1000, kapitalertragsteuer: 7).verfallend,
        (person: _p2, belege: 0, kapitalertraege: 500, kapitalertragsteuer: 3.5),
      );
      expect(
        _rechne(person1: _lohn1, kapitalertraege: 1000).verfallend,
        (person: _p2, belege: 0, kapitalertraege: 500, kapitalertragsteuer: 0),
      );
      expect(
        _rechne(person1: _lohn1, kapitalertragsteuer: 7).verfallend,
        (person: _p2, belege: 0, kapitalertraege: 0, kapitalertragsteuer: 3.5),
      );
    });

    test('Kapitalerträge des Jahres sind die eingerechneten', () {
      final s = _rechne(
        person1: const Personenangaben(bruttolohn: 48000, kapitalertraege: 2000),
        person2: _lohn2,
        kapitalertraege: 1800,
      );
      expect(s.kapitalertraege, 2000);
      expect(s.haushalt.kapitalertraege, 1800);
      expect(s.erklaerungVon(_p2)!.kapitalertraege, 0);
    });
  });

  group('Eine Person im Haushalt', () {
    test('Angaben von Person 2 bleiben außen vor und werden gemeldet', () {
      Steuerschaetzung mit(Personenangaben person2, List<Steuerbeleg> belege) => _rechne(
            form: Steuerform.allein,
            person1: _lohn1,
            person2: person2,
            kapitalertraege: 1800,
            belege: [_beleg(_spende, 300), ...belege],
          );
      final ohne = mit(const Personenangaben(), const []);
      expect((ohne.person2Uebergangen, ohne.uebergangeneBelege), (false, 0));

      final uebergangen = mit(_lohn2, [_beleg(_spende, 80, _p2), _beleg(_handwerker, 40, _p2)]);
      expect(_jahreswerte(uebergangen), _jahreswerte(ohne));
      expect(uebergangen.summe((p) => p.angaben.bruttolohn), 48000);
      expect(uebergangen.zuVersteuerndesEinkommenVon(uebergangen.person2), 0);
      expect(uebergangen.einkommensteuerVon(uebergangen.person2), 0);
      expect(uebergangen.person2Uebergangen, isTrue);
      expect(uebergangen.uebergangeneBelege, 120);

      // Auch 0 € Kapitalerträge oder ein Info-Beleg sind Angaben.
      expect(mit(const Personenangaben(kapitalertraege: 0), const []).person2Uebergangen, isTrue);
      final info = mit(const Personenangaben(), [_beleg('Riester-Beiträge', 1200, _p2)]);
      expect((info.person2Uebergangen, info.uebergangeneBelege), (true, 0));
    });

    test('Einkünfte im Jahr hat nur, wer rechnet', () {
      bool hat(Steuerform form) => _rechne(form: form, person2: _lohn2).jahrHatEinkuenfte;
      expect(hat(Steuerform.allein), isFalse);
      expect(hat(Steuerform.zusammen), isTrue);
      expect(hat(Steuerform.einzeln), isTrue);
      expect(
        _rechne(person1: const Personenangaben(lohnersatz: 1)).jahrHatEinkuenfte,
        isTrue,
      );
      // Kapitalerträge und Belege sind keine Einkünfte in diesem Sinn.
      expect(
        _rechne(
          person1: const Personenangaben(kapitalertraege: 900),
          kapitalertraege: 1800,
          belege: [_beleg(_spende, 50)],
        ).jahrHatEinkuenfte,
        isFalse,
      );
    });
  });

  test('ohne ausdrückliche Form entscheidet die Zusammenveranlagung', () {
    const ja = Haushaltsangaben(steuerjahr: 2026);
    const nein = Haushaltsangaben(steuerjahr: 2026, zusammenveranlagung: false);
    expect((ja.form, ja.zusammenveranlagung), (Steuerform.zusammen, true));
    expect((nein.form, nein.zusammenveranlagung), (Steuerform.unverheiratet, false));
    for (final form in Steuerform.values) {
      final h = Haushaltsangaben(steuerjahr: 2026, form: form);
      expect((h.form, h.zusammenveranlagung), (form, form == Steuerform.zusammen));
    }
  });

  group('Vorläufiger Lohn', () {
    test('je Erklärung und für das Jahr', () {
      const vorlaeufig = Personenangaben(bruttolohn: 30000, lohnVorlaeufig: true);
      final s = _rechne(person1: _lohn1, person2: vorlaeufig);
      expect([for (final e in s.erklaerungen) e.vorlaeufig], [false, true]);
      expect(s.vorlaeufig, isTrue);
      expect(_rechne(person1: _lohn1, person2: _lohn2).vorlaeufig, isFalse);
      expect(
        _rechne(form: Steuerform.zusammen, person1: _lohn1, person2: vorlaeufig).vorlaeufig,
        isTrue,
      );
      // Bei einer Person zählt nur Person 1, und ohne Lohn ist nichts vorläufig.
      expect(
        _rechne(form: Steuerform.allein, person1: _lohn1, person2: vorlaeufig).vorlaeufig,
        isFalse,
      );
      expect(
        _rechne(person1: const Personenangaben(lohnVorlaeufig: true)).vorlaeufig,
        isFalse,
      );
    });

    test('Angebot nur ohne eigene Beträge und mit endgültigem Lohn im Vorjahr', () {
      bool angebot(Personenangaben jahr, [Personenangaben? vorjahr = _lohn1]) =>
          lohnUebernehmbar(jahr: jahr, vorjahr: vorjahr);
      expect(angebot(const Personenangaben()), isTrue);
      expect(angebot(const Personenangaben(arbeitstage: 200, entfernungKm: 10)), isTrue);
      for (final jahr in const [
        Personenangaben(bruttolohn: 1),
        Personenangaben(lohnsteuer: 1),
        Personenangaben(solidaritaetszuschlag: 1),
        Personenangaben(kirchensteuer: 1),
        Personenangaben(rvArbeitnehmer: 1),
        Personenangaben(rvArbeitgeber: 1),
        Personenangaben(krankenversicherung: 1),
        Personenangaben(pflegeversicherung: 1),
        Personenangaben(arbeitslosenversicherung: 1),
      ]) {
        expect(angebot(jahr), isFalse);
      }
      expect(angebot(const Personenangaben(), null), isFalse);
      expect(angebot(const Personenangaben(), const Personenangaben(lohnsteuer: 5)), isFalse);
      expect(
        angebot(
          const Personenangaben(),
          const Personenangaben(bruttolohn: 48000, lohnVorlaeufig: true),
        ),
        isFalse,
      );
    });

    test('Wege nur, wenn alle drei Angaben leer sind', () {
      expect(wegeUebernehmbar(const Personenangaben(bruttolohn: 5)), isTrue);
      expect(wegeUebernehmbar(const Personenangaben(entfernungKm: 0.5)), isFalse);
      expect(wegeUebernehmbar(const Personenangaben(arbeitstage: 1)), isFalse);
      expect(wegeUebernehmbar(const Personenangaben(homeofficeTage: 1)), isFalse);
    });
  });

  group('Von der Schätzung bis zum erwarteten Ergebnis', () {
    /// Das erwartete Ergebnis des Jahres aus Schätzung, Zeilen und Beträgen.
    double jahr(
      Steuerschaetzung s, {
      List<Erklaerungsdaten> zeilen = const [],
      Map<Belegperson, double> bescheide = const {},
    }) =>
        jahresergebnis([
          for (final e in s.erklaerungen)
            erwartetesErgebnis(
              stand: standVon(
                e.schluessel.person,
                zeilenDesJahres: zeilen,
                archiv: null,
                alterHaken: null,
              ),
              zaehlt: e.zaehlt,
              laufend: e.erstattung,
              bescheid: bescheide[e.schluessel.person],
            ),
        ]);

    List<bool> offen(Steuerschaetzung s, {required List<bool> pflichtWirkt}) => [
          for (final (i, e) in s.erklaerungen.indexed)
            istOffen(
              steuerjahr: s.steuerjahr,
              stand: Erklaerungsstand.offen,
              hatLohnOderRente: e.hatLohnOderRente,
              pflichtWirkt: pflichtWirkt[i],
              pflichtMoeglich: false,
            ),
        ];

    List<bool> erwartet(Steuerschaetzung s, {required List<bool> pflichtWirkt}) => [
          for (final (i, e) in s.erklaerungen.indexed)
            erscheint(
              zaehlt: e.zaehlt,
              stand: Erklaerungsstand.offen,
              pflichtWirkt: pflichtWirkt[i],
            ),
        ];

    test('verheiratet mit zwei Erklärungen, Person 2 ohne Angaben', () {
      final s = _rechne(
        form: Steuerform.einzeln,
        person1: _lohn1,
        kapitalertraege: 3000,
        kapitalertragsteuer: 500,
        belege: [_beleg(_spende, 500)],
      );
      final e2 = s.erklaerungVon(_p2)!;
      expect((e2.zaehlt, e2.hatLohnOderRente), (false, false));
      expect(e2.erstattung, 125);
      // Mit Lohn im Jahr wirkt die vorsorgliche Pflicht für beide.
      expect(s.jahrHatEinkuenfte, isTrue);
      expect(erwartet(s, pflichtWirkt: [true, true]), [true, true]);
      expect(offen(s, pflichtWirkt: [true, true]), [true, true]);
      expect(erwartet(s, pflichtWirkt: [false, false]), [true, false]);
      expect(offen(s, pflichtWirkt: [false, false]), [true, false]);

      // Die Abgabe allein ändert das Ergebnis nicht, erst der Bescheid.
      expect(jahr(s), -224);
      final abgabe = Erklaerungsdaten(person: _p2, abgegebenAm: DateTime.utc(2027, 5, 1));
      expect(jahr(s, zeilen: [abgabe]), -224);
      final bescheid = Erklaerungsdaten(person: _p2, bescheidVom: DateTime.utc(2027, 6, 1));
      expect(jahr(s, zeilen: [bescheid], bescheide: {_p2: 125}), -99);
    });

    test('eine Rente allein macht die Erklärung offen, Lohnersatz allein nicht', () {
      final beginn = DateTime.utc(2020, 1, 1);
      for (final rente in [
        Personenangaben(rentenbeginn: beginn, gesetzlicheRente: 1500),
        Personenangaben(rentenbeginn: beginn, betriebsrente: 1500),
        Personenangaben(rentenbeginn: beginn, privateRente: 1500),
      ]) {
        final s = _rechne(person2: rente);
        expect(s.person2.rentenImJahr, 18000);
        expect([for (final e in s.erklaerungen) e.hatLohnOderRente], [false, true]);
        expect(s.jahrHatEinkuenfte, isTrue);
        expect(offen(s, pflichtWirkt: [false, false]), [false, true]);
      }

      // Beginnt die Rente erst im Folgejahr, fließt in diesem noch nichts.
      final spaeter = _rechne(
        person2: Personenangaben(rentenbeginn: DateTime.utc(2027, 1, 1), gesetzlicheRente: 1500),
      );
      expect([for (final e in spaeter.erklaerungen) e.hatLohnOderRente], [false, false]);
      expect(spaeter.jahrHatEinkuenfte, isFalse);

      final lohnersatz = _rechne(person2: const Personenangaben(lohnersatz: 900));
      expect([for (final e in lohnersatz.erklaerungen) e.hatLohnOderRente], [false, false]);
      expect(lohnersatz.jahrHatEinkuenfte, isTrue);
      expect(offen(lohnersatz, pflichtWirkt: [false, false]), [false, false]);
    });

    test('ein leeres Jahr ist nicht offen, auch nicht mit gemeinsamen Beträgen', () {
      for (final s in [
        _rechne(form: Steuerform.einzeln),
        _rechne(
          form: Steuerform.einzeln,
          kapitalertraege: 1800,
          belege: [_beleg(_spende, 500), _beleg(_dienste, 320.4)],
        ),
      ]) {
        expect(s.jahrHatEinkuenfte, isFalse);
        expect(erwartet(s, pflichtWirkt: [false, false]), [true, true]);
        expect(offen(s, pflichtWirkt: [false, false]), [false, false]);
        // Von Hand auf Pflicht gestellt ist nur diese Erklärung offen.
        expect(offen(s, pflichtWirkt: [true, false]), [true, false]);
        expect(jahr(s), 0);
      }
    });
  });
}
