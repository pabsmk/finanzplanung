// Abgleich der Rentenplanung mit dem Blatt „Rente“ der Original-Finanzmappe.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/rente/rentenplanung.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

typedef _Personenwert = double Function(Rentenperson person);

/// Beitrag zur Kranken- und zur Pflegeversicherung, Rente netto, Lücke,
/// Kapitalbedarf, Sparrate und Deckung.
typedef _Abzuege = (double, double, double, double, double, double?, double?);

/// Regelaltersgrenze in Monaten, Rentenbeginn, „in Rente“, Jahre und Monate bis
/// dahin, Besteuerungsanteil, steuerpflichtiger Teil, Freibetrag, Grenze
/// erreicht und Aktivrente.
typedef _Beginn = (
  int?,
  DateTime?,
  bool,
  double?,
  int,
  double?,
  double,
  double,
  bool?,
  Aktivrentenstand?,
);

void main() {
  final mappe = Finanzmappe.laden();
  final zeilen = (mappe.bereich('rente') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  final parameter = Parametersatz.ausSeed(2026, steuerparameter2026);
  Object? zelle(String zeile, String spalte) => (zeilen[zeile] as Map<String, dynamic>)[spalte];
  Matcher wie(Object? wert) => closeTo((wert as num).toDouble(), 1e-6);

  final plan = rentenplanungAus(mappe);
  final personen = {'person1': plan.person1, 'person2': plan.person2};

  /// Prüft Zeilen, die das Blatt je Person rechnet und für den Haushalt summiert.
  void pruefeBetraege(Map<String, _Personenwert> werte) {
    for (final MapEntry(key: zeile, value: wert) in werte.entries) {
      for (final MapEntry(key: spalte, value: person) in personen.entries) {
        expect(wert(person), wie(zelle(zeile, spalte)), reason: '$zeile $spalte');
      }
      expect(plan.summe(wert), wie(zelle(zeile, 'haushalt')), reason: '$zeile Haushalt');
    }
  }

  group('Blatt Rente', () {
    test('Rentenbeginn: Regelaltersgrenze, Beginn und Stand (Zeilen 10–16)', () {
      for (final MapEntry(key: spalte, value: p) in personen.entries) {
        expect(p.regelaltersgrenze, zelle('regelaltersgrenzeMonate', spalte), reason: spalte);
        expect(p.regelaltersrente, datumAus(zelle('regelaltersrenteAb', spalte)), reason: spalte);
        expect(p.rentenbeginn, datumAus(zelle('rentenbeginn', spalte)), reason: spalte);
        expect(p.monateBisRentenbeginn, zelle('monateBisRentenbeginn', spalte), reason: spalte);

        // Excel hängt die gerundeten Jahre mit Dezimalkomma an den Text.
        final jahre = p.jahreBisRentenbeginn;
        final stand = jahre == null
            ? 'in Rente'
            : 'noch ${jahre.toStringAsFixed(1).replaceAll('.', ',')} Jahre';
        expect(p.inRente, jahre == null, reason: spalte);
        expect(stand, zelle('stand', spalte), reason: spalte);
      }
      expect(plan.person1.jahreBisRentenbeginn, 12.7);
      expect(plan.person2.inRente, isTrue);
    });

    test('Rentenhöhe: Renten, Beiträge und Netto (Zeilen 18–23)', () {
      pruefeBetraege({
        'gesetzlicheRente': (p) => p.angaben.gesetzlicheRente,
        'betriebsrente': (p) => p.angaben.betriebsrente,
        'privateRente': (p) => p.angaben.privateRente,
        'krankenversicherung': (p) => p.krankenversicherung,
        'pflegeversicherung': (p) => p.pflegeversicherung,
        'renteNetto': (p) => p.renteNetto,
      });
      expect(plan.renteNetto, wie(zelle('renteNetto', 'haushalt')));
    });

    test('Besteuerung: Anteil, steuerpflichtiger Teil und Freibetrag (Zeilen 25–28)', () {
      for (final MapEntry(key: spalte, value: p) in personen.entries) {
        expect(p.jahrRentenbeginn, zelle('jahrRentenbeginn', spalte), reason: spalte);
        expect(p.besteuerungsanteil, wie(zelle('besteuerungsanteil', spalte)), reason: spalte);
      }
      pruefeBetraege({
        'steuerpflichtigerTeil': (p) => p.steuerpflichtigerTeil,
        'rentenfreibetrag': (p) => p.rentenfreibetrag,
      });
    });

    test('Versorgungslücke: Lücke, Kapitalbedarf und Sparrate (Zeilen 30–36)', () {
      for (final MapEntry(key: spalte, value: p) in personen.entries) {
        expect(p.angaben.rentendauerJahre, zelle('rentendauerJahre', spalte), reason: spalte);
        expect(p.angaben.rendite, wie(zelle('rendite', spalte)), reason: spalte);
        // „–“: Wer in Rente ist, kann nichts mehr ansparen.
        final sparrate = zelle('sparrate', spalte);
        if (sparrate is num) {
          expect(p.sparrate, wie(sparrate), reason: spalte);
        } else {
          expect(sparrate, '–');
          expect(p.sparrate, isNull, reason: spalte);
        }
      }
      pruefeBetraege({
        'wunscheinkommen': (p) => p.angaben.wunscheinkommen,
        'luecke': (p) => p.luecke,
        'kapitalbedarf': (p) => p.kapitalbedarf,
        'angespart': (p) => p.angaben.angespart,
      });
      expect(plan.wunscheinkommen, wie(zelle('wunscheinkommen', 'haushalt')));
      expect(plan.luecke, wie(zelle('luecke', 'haushalt')));
      expect(plan.kapitalbedarf, wie(zelle('kapitalbedarf', 'haushalt')));
      expect(plan.angespart, wie(zelle('angespart', 'haushalt')));
      expect(plan.sparrate, wie(zelle('sparrate', 'haushalt')));
    });

    test('Aktivrente: erreicht, genutzt oder erst später (Zeilen 38–39)', () {
      for (final MapEntry(key: spalte, value: p) in personen.entries) {
        expect(
          p.regelaltersgrenzeErreicht,
          zelle('regelaltersgrenzeErreicht', spalte) == 'Ja',
          reason: spalte,
        );
        final text = zelle('aktivrente', spalte) as String;
        final erwartet = text.startsWith('✔')
            ? Aktivrentenstand.genutzt
            : text.startsWith('möglich')
                ? Aktivrentenstand.moeglich
                : Aktivrentenstand.spaeter;
        expect(p.aktivrente, erwartet, reason: spalte);
        if (erwartet == Aktivrentenstand.spaeter) {
          final ab = p.regelaltersrente!;
          expect('ab ${'${ab.month}'.padLeft(2, '0')}/${ab.year}', text);
        }
      }
      // „bis 2.000 €/Monat Lohn steuerfrei“
      expect(plan.aktivrenteMonat, 2000);
    });

    test('Testfälle 8 und 9 der Spezifikation: Rente netto und Rentenlücke', () {
      expect(plan.renteNetto, closeTo(3166.03, 0.005));
      expect(plan.luecke, closeTo(533.97, 0.005));
      expect(plan.hatAngaben, isTrue);
    });

    test('die Deckung misst die Netto-Rente am Wunscheinkommen', () {
      for (final p in personen.values) {
        expect(p.gedeckt, closeTo(p.renteNetto, 1e-9));
        expect(p.deckung, closeTo(p.renteNetto / p.angaben.wunscheinkommen, 1e-9));
      }
      expect(plan.gedeckt, closeTo(plan.renteNetto, 1e-9));
      expect(plan.deckung, closeTo(3166.03 / 3700, 1e-9));
    });
  });

  group('Grenzfälle', () {
    final stichtag = datum(2026, 12, 3);
    Rentenperson person(Renteneingaben angaben, {int kinder = 1}) =>
        Rentenperson(angaben, stichtag: stichtag, kinder: kinder, parameter: parameter);

    test('ohne Geburtsdatum gibt es weder Rentenbeginn noch Aktivrente', () {
      final p = person(const Renteneingaben(gesetzlicheRente: 1000, wunscheinkommen: 1500));
      expect(p.regelaltersgrenze, isNull);
      expect(p.rentenbeginn, isNull);
      expect(p.inRente, isFalse);
      expect(p.jahreBisRentenbeginn, isNull);
      expect(p.monateBisRentenbeginn, 0);
      expect(p.besteuerungsanteil, isNull);
      expect(p.steuerpflichtigerTeil, 0);
      expect(p.regelaltersgrenzeErreicht, isNull);
      expect(p.aktivrente, isNull);
      // Die Lücke lässt sich trotzdem beziffern, eine Sparrate nicht.
      expect(p.luecke, greaterThan(0));
      expect(p.sparrate, isNull);
    });

    test('ein abweichender Rentenbeginn zählt für Stand, Besteuerung und Sparrate', () {
      final regel = person(Renteneingaben(
        geburtsdatum: datum(1972, 8, 20),
        gesetzlicheRente: 1950,
        wunscheinkommen: 2400,
      ));
      final frueh = person(Renteneingaben(
        geburtsdatum: datum(1972, 8, 20),
        abweichenderRentenbeginn: datum(2035, 9, 1),
        gesetzlicheRente: 1950,
        wunscheinkommen: 2400,
      ));
      expect(frueh.regelaltersrente, regel.regelaltersrente);
      expect(frueh.rentenbeginn, datum(2035, 9, 1));
      expect(frueh.jahrRentenbeginn, 2035);
      expect(frueh.monateBisRentenbeginn, 104);
      expect(frueh.besteuerungsanteil, lessThan(regel.besteuerungsanteil!));
      // Weniger Monate zum Sparen: Die Rate steigt.
      expect(frueh.sparrate, greaterThan(regel.sparrate!));
      // Die Aktivrente richtet sich weiter nach der Regelaltersgrenze.
      expect(frueh.aktivrente, Aktivrentenstand.spaeter);
    });

    test('ohne Lücke braucht es weder Kapital noch Sparrate', () {
      final p = person(Renteneingaben(
        geburtsdatum: datum(1972, 8, 20),
        gesetzlicheRente: 2500,
        wunscheinkommen: 2000,
      ));
      expect(p.luecke, 0);
      expect(p.gedeckt, 2000);
      expect(p.deckung, 1);
      expect(p.kapitalbedarf, 0);
      expect(p.sparrate, 0);
    });

    test('reicht das Ersparte schon, ist die Sparrate 0', () {
      final p = person(Renteneingaben(
        geburtsdatum: datum(1972, 8, 20),
        gesetzlicheRente: 1950,
        wunscheinkommen: 2400,
        angespart: 100000,
      ));
      expect(p.kapitalbedarf, greaterThan(0));
      expect(p.sparrate, 0);
    });

    test('ohne Rendite ist der Kapitalbedarf die Summe aller Lücken', () {
      final p = person(Renteneingaben(
        geburtsdatum: datum(1972, 8, 20),
        gesetzlicheRente: 1000,
        wunscheinkommen: 1500,
        rentendauerJahre: 20,
        rendite: 0,
        angespart: 5000,
      ));
      expect(p.kapitalbedarf, closeTo(p.luecke * 240, 1e-6));
      expect(p.sparrate, closeTo((p.kapitalbedarf - 5000) / 152, 1e-6));
    });

    test('Kinderlose zahlen den höheren Pflegebeitrag', () {
      const angaben = Renteneingaben(gesetzlicheRente: 1240);
      expect(person(angaben).pflegeversicherung, -44.64);
      expect(person(angaben, kinder: 0).pflegeversicherung, -52.08);
      expect(person(angaben).deckung, isNull);
    });

    test('ohne Eingaben hat die Planung nichts zu sagen', () {
      final leer = Rentenplanung.berechne(
        person1: Renteneingaben(geburtsdatum: datum(1972, 8, 20)),
        person2: const Renteneingaben(),
        stichtag: stichtag,
        kinder: 0,
        parameter: parameter,
      );
      expect(leer.hatAngaben, isFalse);
      expect(leer.deckung, isNull);
      expect(leer.luecke, 0);
      expect(leer.sparrate, 0);
      expect(leer.person1.aktivrente, Aktivrentenstand.spaeter);
    });

    test('nach Erreichen der Grenze ist die Aktivrente ohne Job nur möglich', () {
      final rentner = person(Renteneingaben(geburtsdatum: datum(1959, 3, 15), status: 'Rentner'));
      final mitJob =
          person(Renteneingaben(geburtsdatum: datum(1959, 3, 15), status: 'Rentner mit Job'));
      expect(rentner.aktivrente, Aktivrentenstand.moeglich);
      expect(mitJob.aktivrente, Aktivrentenstand.genutzt);
    });
  });

  group('Feste Werte für Rentenhöhe und Abzüge', () {
    final satz2027 = Parametersatz(2027, {
      for (final p in steuerparameter2026) p.schluessel: p.wert,
      for (final p in steuerparameter2027) p.schluessel: p.wert,
    });

    /// Mit 2.400 € Wunscheinkommen und 5.000 € Erspartem, damit auch Lücke,
    /// Kapitalbedarf und Sparrate Werte haben.
    Rentenperson person(int jahr, double rente, DateTime? geburtsdatum, int kinder) =>
        Rentenperson(
          Renteneingaben(
            geburtsdatum: geburtsdatum,
            gesetzlicheRente: rente,
            wunscheinkommen: 2400,
            angespart: 5000,
          ),
          stichtag: jahr == 2026 ? datum(2026, 12, 3) : datum(2027, 6, 15),
          kinder: kinder,
          parameter: jahr == 2026 ? parameter : satz2027,
        );
    const renten = [0.0, 1240.0, 1433.33, 1500.0];
    final jahrgang1972 = datum(1972, 8, 20);
    final neujahr1940 = datum(1940, 1, 1);
    final silvester1939 = datum(1939, 12, 31);

    _Abzuege abzuege(Rentenperson p) => (
          p.krankenversicherung,
          p.pflegeversicherung,
          p.renteNetto,
          p.luecke,
          p.kapitalbedarf,
          p.sparrate,
          p.deckung,
        );

    void pruefe(Map<(int, double, int), _Abzuege> soll, List<DateTime?> jahrgaenge) {
      for (final MapEntry(key: (jahr, rente, kinder), value: werte) in soll.entries) {
        for (final geburtsdatum in jahrgaenge) {
          final p = person(jahr, rente, geburtsdatum, kinder);
          final fall = '$jahr, $rente €, $kinder Kinder, geboren $geburtsdatum';
          expect(abzuege(p), werte, reason: fall);
          expect(p.renteBrutto, rente, reason: fall);
          expect(p.gedeckt, 2400 - werte.$4, reason: fall);
        }
      }
    }

    // Ohne Geburtsdatum und in Rente gibt es keine Sparrate.
    test('Abzüge und Lücke ohne Geburtsdatum und mit Jahrgang 1940', () {
      final soll = <(int, double, int), _Abzuege>{
        (2026, 0.0, 0): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2026, 0.0, 1): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2026, 0.0, 3): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2026, 1240.0, 0): (-108.5, -52.08, 1079.42, 1320.58, 278479.2267517118, null,
          0.44975833333333337),
        (2026, 1240.0, 1): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2026, 1240.0, 3): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2026, 1433.33, 0): (-125.42, -60.2, 1247.7099999999998, 1152.2900000000002,
          242990.8284191265, null, 0.5198791666666666),
        (2026, 1433.33, 1): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2026, 1433.33, 3): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2026, 1500.0, 0): (-131.25, -63.0, 1305.75, 1094.25, 230751.55906727398, null, 0.5440625),
        (2026, 1500.0, 1): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
        (2026, 1500.0, 3): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
        (2027, 0.0, 0): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2027, 0.0, 1): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2027, 0.0, 3): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2027, 1240.0, 0): (-108.5, -55.8, 1075.7, 1324.3, 279263.68715813657, null,
          0.4482083333333334),
        (2027, 1240.0, 1): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2027, 1240.0, 3): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2027, 1433.33, 0): (-125.42, -64.5, 1243.4099999999999, 1156.5900000000001,
          243897.59716848843, null, 0.5180874999999999),
        (2027, 1433.33, 1): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2027, 1433.33, 3): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2027, 1500.0, 0): (-131.25, -67.5, 1301.25, 1098.75, 231700.5031073039, null, 0.5421875),
        (2027, 1500.0, 1): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
        (2027, 1500.0, 3): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
      };
      expect(soll, hasLength(2 * renten.length * 3));
      pruefe(soll, [null, neujahr1940]);
    });

    test('Abzüge, Lücke und Sparrate mit Jahrgang 1972', () {
      final soll = <(int, double, int), _Abzuege>{
        (2026, 0.0, 0): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, 2701.499710521904, 0.0),
        (2026, 0.0, 1): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, 2701.499710521904, 0.0),
        (2026, 0.0, 3): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, 2701.499710521904, 0.0),
        (2026, 1240.0, 0): (-108.5, -52.08, 1079.42, 1320.58, 278479.2267517118,
          1468.6761641824166, 0.44975833333333337),
        (2026, 1240.0, 1): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624,
          1460.1788163615815, 0.4528583333333333),
        (2026, 1240.0, 3): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624,
          1460.1788163615815, 0.4528583333333333),
        (2026, 1433.33, 0): (-125.42, -60.2, 1247.7099999999998, 1152.2900000000002,
          242990.8284191265, 1276.469354401727, 0.5198791666666666),
        (2026, 1433.33, 1): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265,
          1266.6471512754927, 0.5234624999999999),
        (2026, 1433.33, 3): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265,
          1266.6471512754927, 0.5234624999999999),
        (2026, 1500.0, 0): (-131.25, -63.0, 1305.75, 1094.25, 230751.55906727398,
          1210.1809044660724, 0.5440625),
        (2026, 1500.0, 1): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414,
          1199.9018546828042, 0.5478125),
        (2026, 1500.0, 3): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414,
          1199.9018546828042, 0.5478125),
        (2027, 0.0, 0): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, 2835.5979620125645, 0.0),
        (2027, 0.0, 1): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, 2835.5979620125645, 0.0),
        (2027, 0.0, 3): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, 2835.5979620125645, 0.0),
        (2027, 1240.0, 0): (-108.5, -55.8, 1075.7, 1324.3, 279263.68715813657, 1546.3194198007081,
          0.4482083333333334),
        (2027, 1240.0, 1): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624,
          1532.9436193627753, 0.4528583333333333),
        (2027, 1240.0, 3): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624,
          1532.9436193627753, 0.4528583333333333),
        (2027, 1433.33, 0): (-125.42, -64.5, 1243.4099999999999, 1156.5900000000001,
          243897.59716848843, 1345.3108632195513, 0.5180874999999999),
        (2027, 1433.33, 1): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265,
          1329.84958851979, 0.5234624999999999),
        (2027, 1433.33, 3): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265,
          1329.84958851979, 0.5234624999999999),
        (2027, 1500.0, 0): (-131.25, -67.5, 1301.25, 1098.75, 231700.5031073039,
          1275.9868222401574, 0.5421875),
        (2027, 1500.0, 1): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414,
          1259.8064184845935, 0.5478125),
        (2027, 1500.0, 3): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414,
          1259.8064184845935, 0.5478125),
      };
      expect(soll, hasLength(2 * renten.length * 3));
      pruefe(soll, [jahrgang1972]);
    });

    test('Abzüge mit Kindern bei Geburt vor dem 01.01.1940', () {
      final soll = <(int, double, int), _Abzuege>{
        (2026, 0.0, 1): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2026, 0.0, 3): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2026, 1240.0, 1): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2026, 1240.0, 3): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2026, 1433.33, 1): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2026, 1433.33, 3): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2026, 1500.0, 1): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
        (2026, 1500.0, 3): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
        (2027, 0.0, 1): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2027, 0.0, 3): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
        (2027, 1240.0, 1): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2027, 1240.0, 3): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
          0.4528583333333333),
        (2027, 1433.33, 1): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2027, 1433.33, 3): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
          0.5234624999999999),
        (2027, 1500.0, 1): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
        (2027, 1500.0, 3): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null, 0.5478125),
      };
      expect(soll, hasLength(2 * renten.length * 2));
      pruefe(soll, [silvester1939]);
    });

    test('Rentenbeginn und Besteuerung hängen nicht an der Kinderzahl', () {
      _Beginn beginn(Rentenperson p) => (
            p.regelaltersgrenze,
            p.rentenbeginn,
            p.inRente,
            p.jahreBisRentenbeginn,
            p.monateBisRentenbeginn,
            p.besteuerungsanteil,
            p.steuerpflichtigerTeil,
            p.rentenfreibetrag,
            p.regelaltersgrenzeErreicht,
            p.aktivrente,
          );
      DateTime tag(int j, int m, int t) => datum(j, m, t);
      final soll = <(int, double, DateTime?), _Beginn>{
        (2026, 0.0, null): (null, null, false, null, 0, null, 0.0, 0.0, null, null),
        (2026, 0.0, jahrgang1972): (804, tag(2039, 9, 1), false, 12.7, 152, 0.905, 0.0, 0.0, false,
          Aktivrentenstand.spaeter),
        (2026, 0.0, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 0.0, 0.0, true,
          Aktivrentenstand.moeglich),
        (2026, 0.0, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 0.0, 0.0, true,
          Aktivrentenstand.moeglich),
        (2026, 1240.0, null): (null, null, false, null, 0, null, 0.0, 14880.0, null, null),
        (2026, 1240.0, jahrgang1972): (804, tag(2039, 9, 1), false, 12.7, 152, 0.905, 13466.0,
          1414.0, false, Aktivrentenstand.spaeter),
        (2026, 1240.0, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 7440.0, 7440.0,
          true, Aktivrentenstand.moeglich),
        (2026, 1240.0, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 7440.0, 7440.0,
          true, Aktivrentenstand.moeglich),
        (2026, 1433.33, null): (null, null, false, null, 0, null, 0.0, 17199.96, null, null),
        (2026, 1433.33, jahrgang1972): (804, tag(2039, 9, 1), false, 12.7, 152, 0.905, 15566.0,
          1633.9599999999991, false, Aktivrentenstand.spaeter),
        (2026, 1433.33, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 8600.0, 8599.96,
          true, Aktivrentenstand.moeglich),
        (2026, 1433.33, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 8600.0, 8599.96,
          true, Aktivrentenstand.moeglich),
        (2026, 1500.0, null): (null, null, false, null, 0, null, 0.0, 18000.0, null, null),
        (2026, 1500.0, jahrgang1972): (804, tag(2039, 9, 1), false, 12.7, 152, 0.905, 16290.0,
          1710.0, false, Aktivrentenstand.spaeter),
        (2026, 1500.0, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 9000.0, 9000.0,
          true, Aktivrentenstand.moeglich),
        (2026, 1500.0, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 9000.0, 9000.0,
          true, Aktivrentenstand.moeglich),
        (2027, 0.0, null): (null, null, false, null, 0, null, 0.0, 0.0, null, null),
        (2027, 0.0, jahrgang1972): (804, tag(2039, 9, 1), false, 12.2, 146, 0.905, 0.0, 0.0, false,
          Aktivrentenstand.spaeter),
        (2027, 0.0, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 0.0, 0.0, true,
          Aktivrentenstand.moeglich),
        (2027, 0.0, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 0.0, 0.0, true,
          Aktivrentenstand.moeglich),
        (2027, 1240.0, null): (null, null, false, null, 0, null, 0.0, 14880.0, null, null),
        (2027, 1240.0, jahrgang1972): (804, tag(2039, 9, 1), false, 12.2, 146, 0.905, 13466.0,
          1414.0, false, Aktivrentenstand.spaeter),
        (2027, 1240.0, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 7440.0, 7440.0,
          true, Aktivrentenstand.moeglich),
        (2027, 1240.0, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 7440.0, 7440.0,
          true, Aktivrentenstand.moeglich),
        (2027, 1433.33, null): (null, null, false, null, 0, null, 0.0, 17199.96, null, null),
        (2027, 1433.33, jahrgang1972): (804, tag(2039, 9, 1), false, 12.2, 146, 0.905, 15566.0,
          1633.9599999999991, false, Aktivrentenstand.spaeter),
        (2027, 1433.33, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 8600.0, 8599.96,
          true, Aktivrentenstand.moeglich),
        (2027, 1433.33, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 8600.0, 8599.96,
          true, Aktivrentenstand.moeglich),
        (2027, 1500.0, null): (null, null, false, null, 0, null, 0.0, 18000.0, null, null),
        (2027, 1500.0, jahrgang1972): (804, tag(2039, 9, 1), false, 12.2, 146, 0.905, 16290.0,
          1710.0, false, Aktivrentenstand.spaeter),
        (2027, 1500.0, neujahr1940): (780, tag(2005, 2, 1), true, null, 0, 0.5, 9000.0, 9000.0,
          true, Aktivrentenstand.moeglich),
        (2027, 1500.0, silvester1939): (780, tag(2005, 1, 1), true, null, 0, 0.5, 9000.0, 9000.0,
          true, Aktivrentenstand.moeglich),
      };
      expect(soll, hasLength(2 * renten.length * 4));
      for (final MapEntry(key: (jahr, rente, geburtsdatum), value: werte) in soll.entries) {
        for (final kinder in [0, 1, 3]) {
          expect(
            beginn(person(jahr, rente, geburtsdatum, kinder)),
            werte,
            reason: '$jahr, $rente €, $kinder Kinder, geboren $geburtsdatum',
          );
        }
      }
    });

    test('der Haushalt mit zwei Renten', () {
      const soll = <(int, int, double, double, double, double?, double?)>[
        (2026, 0, 2553.46, 2246.54, 473742.3874864005, 1210.1809044660724, 0.5319708333333334),
        (2026, 1, 2571.06, 2228.94, 470030.9619076168, 1199.9018546828042, 0.5356375),
        (2026, 3, 2571.06, 2228.94, 470030.9619076168, 1199.9018546828042, 0.5356375),
        (2027, 0, 2544.66, 2255.34, 475598.1002757923, 1275.9868222401574, 0.5301374999999999),
        (2027, 1, 2571.06, 2228.94, 470030.9619076168, 1259.8064184845935, 0.5356375),
        (2027, 3, 2571.06, 2228.94, 470030.9619076168, 1259.8064184845935, 0.5356375),
      ];
      for (final (jahr, kinder, netto, luecke, kapitalbedarf, sparrate, deckung) in soll) {
        final plan = Rentenplanung.berechne(
          person1: person(jahr, 1500, jahrgang1972, kinder).angaben,
          person2: person(jahr, 1433.33, neujahr1940, kinder).angaben,
          stichtag: person(jahr, 0, null, kinder).stichtag,
          kinder: kinder,
          parameter: person(jahr, 0, null, kinder).parameter,
        );
        expect(
          (plan.renteNetto, plan.luecke, plan.kapitalbedarf, plan.sparrate, plan.deckung),
          (netto, luecke, kapitalbedarf, sparrate, deckung),
          reason: '$jahr, $kinder Kinder',
        );
        expect((plan.wunscheinkommen, plan.angespart), (4800, 10000));
      }
    });

    group('Geboren vor dem 01.01.1940 und ohne Kinder: kein Zuschlag für Kinderlose', () {
      test('Abzüge und Lücke mit dem niedrigeren Pflegebeitrag', () {
        final soll = <(int, double, int), _Abzuege>{
          for (final jahr in [2026, 2027]) ...{
            (jahr, 0.0, 0): (0.0, 0.0, 0.0, 2400.0, 506103.48801595386, null, 0.0),
            (jahr, 1240.0, 0): (-108.5, -44.64, 1086.86, 1313.14, 276910.3059388624, null,
              0.4528583333333333),
            (jahr, 1433.33, 0): (-125.42, -51.6, 1256.31, 1143.69, 241177.29092040265, null,
              0.5234624999999999),
            (jahr, 1500.0, 0): (-131.25, -54.0, 1314.75, 1085.25, 228853.67098721414, null,
              0.5478125),
          },
        };
        expect(soll, hasLength(2 * renten.length));
        pruefe(soll, [silvester1939]);
      });
    });
  });

  group('Angabe zu Kindern', () {
    final satz2027 = Parametersatz(2027, {
      for (final p in steuerparameter2026) p.schluessel: p.wert,
      for (final p in steuerparameter2027) p.schluessel: p.wert,
    });

    Rentenplanung haushalt(bool? angabe1, bool? angabe2, int kinder, [Parametersatz? satz]) =>
        Rentenplanung.berechne(
          person1: Renteneingaben(
            geburtsdatum: datum(1955, 6, 17),
            elterneigenschaft: angabe1,
            gesetzlicheRente: 1500,
          ),
          person2: Renteneingaben(
            geburtsdatum: datum(1957, 2, 3),
            elterneigenschaft: angabe2,
            gesetzlicheRente: 1240,
          ),
          stichtag: datum(2026, 12, 3),
          kinder: kinder,
          parameter: satz ?? parameter,
        );

    test('jede Person rechnet mit ihrer eigenen Angabe', () {
      for (final kinder in [0, 2]) {
        for (final (satz, kinderlos, beitrag2, netto) in [
          (parameter, 0.042, -52.08, 2394.17),
          (satz2027, 0.045, -55.8, 2390.45),
        ]) {
          final plan = haushalt(true, false, kinder, satz);
          final grund = '${satz.jahr}, $kinder Kinder';
          expect(plan.person1.pflegebeitragsgrund, Pflegebeitragsgrund.kinderAngegeben,
              reason: grund);
          expect(plan.person2.pflegebeitragsgrund, Pflegebeitragsgrund.kinderlosAngegeben,
              reason: grund);
          expect((plan.person1.pflegebeitragssatz, plan.person2.pflegebeitragssatz),
              (0.036, kinderlos), reason: grund);
          expect((plan.person1.pflegeversicherung, plan.person2.pflegeversicherung),
              (-54, beitrag2), reason: grund);
          expect(plan.renteNetto, closeTo(netto, 1e-9), reason: grund);
        }
      }
    });

    test('„Nein“ geht vor ein Kind im Haushalt, die Kinderzahl bleibt', () {
      final plan = haushalt(false, null, 1);
      expect((plan.person1.pflegeversicherung, plan.person2.pflegeversicherung), (-63, -44.64));
      expect(plan.person2.pflegebeitragsgrund, Pflegebeitragsgrund.kinderImHaushalt);
      expect((plan.person1.kinder, plan.person2.kinder), (1, 1));
    });

    test('ohne Angabe und ohne Kind ist der Zuschlag angenommen', () {
      final plan = haushalt(null, true, 0);
      expect(plan.person1.pflegebeitragsgrund, Pflegebeitragsgrund.kinderlosAngenommen);
      expect((plan.person1.pflegeversicherung, plan.person2.pflegeversicherung), (-63, -44.64));
    });
  });
}
