// Abgleich der Rentenplanung mit dem Blatt „Rente“ der Original-Finanzmappe.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rentenplanung.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

typedef _Personenwert = double Function(Rentenperson person);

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
}
