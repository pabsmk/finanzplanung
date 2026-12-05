// Abgleich von Tilgungsplan und Personenaufteilung mit den Blättern
// „Tilgungsplan“ und „Kredite“ der Original-Finanzmappe.
import 'package:finanzplanung/core/excel/runden.dart';
import 'package:finanzplanung/domain/kredite/aufteilung.dart';
import 'package:finanzplanung/domain/kredite/kreditrechner.dart';
import 'package:finanzplanung/domain/kredite/tilgungsplan.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final stichtag = mappe.stichtag;
  // Ohne die Summenzeile am Tabellenende.
  final kreditzeilen =
      mappe.zeilen('tblKredite').where((z) => z['Erste Rate'] != null).toList();

  Kredit kredit(String name) {
    final z = kreditzeilen.firstWhere((z) => z['Kredit'] == name);
    return Kredit(
      name: name,
      kreditsumme: (z['Kreditsumme'] as num).toDouble(),
      zinssatz: (z['Zinssatz'] as num).toDouble(),
      laufzeitMonate: (z['Laufzeit Monate'] as num).toInt(),
      ersteRate: datumAus(z['Erste Rate'])!,
      erfasstAb: datumAus(z['Erfasst ab']),
    );
  }

  List<Kreditzahlung> zahlungen(String name) => [
        for (final z in mappe.zeilen('tblZahlungen'))
          if (z['Zuordnung'] == name && z['Zahlungsart'] != 'Vertragszahlung')
            Kreditzahlung(
              datum: datumAus(z['Datum'])!,
              betrag: (z['Betrag'] as num).toDouble(),
              sondertilgung: z['Zahlungsart'] == 'Sondertilgung',
              gezahltVon: switch (z['Gezahlt von']) {
                'Person 1' => Zahler.person1,
                'Person 2' => Zahler.person2,
                _ => Zahler.gemeinsam,
              },
            ),
      ];

  group('Tilgungsplan (Blatt Tilgungsplan)', () {
    final soll = mappe.bereich('tilgungsplan') as Map<String, dynamic>;
    final name = soll['kredit'] as String;
    final plan = berechneTilgungsplan(kredit(name), stichtag: stichtag, zahlungen: zahlungen(name));
    const status = {
      '✔ vor Erfassung': Ratenstatus.vorErfassung,
      '✔ bezahlt': Ratenstatus.bezahlt,
      '⚠ fehlt': Ratenstatus.fehlt,
      'geplant': Ratenstatus.geplant,
    };

    test('$name: jede Zeile stimmt mit Excel überein', () {
      final zeilen = (soll['zeilen'] as List).cast<Map<String, dynamic>>();
      expect(plan.zeilen, hasLength(zeilen.length));
      for (final (i, s) in zeilen.indexed) {
        final z = plan.zeilen[i];
        double wert(String spalte) => (s[spalte] as num).toDouble();
        final grund = 'Zeile ${s['nr']}';
        expect(z.nr, s['nr'], reason: grund);
        expect(z.faelligkeit, datumAus(s['faelligkeit']), reason: grund);
        expect(z.anfangssaldo, closeTo(wert('anfangssaldo'), 1e-6), reason: grund);
        expect(z.zinsen, closeTo(wert('zinsen'), 1e-6), reason: grund);
        expect(z.planRate, closeTo(wert('planRate'), 1e-6), reason: grund);
        expect(z.istRate, closeTo(wert('istRate'), 1e-6), reason: grund);
        expect(z.sondertilgung, closeTo(wert('sondertilgung'), 1e-6), reason: grund);
        expect(z.angesetzteRate, closeTo(wert('angesetzteRate'), 1e-6), reason: grund);
        expect(z.tilgung, closeTo(wert('tilgung'), 1e-6), reason: grund);
        expect(z.restschuld, closeTo(wert('restschuld'), 1e-6), reason: grund);
        expect(z.status, status[s['status']], reason: grund);
      }
    });

    test('$name: Kennzahlen über dem Plan', () {
      expect(plan.restschuldHeute, closeTo((soll['restschuldHeute'] as num).toDouble(), 1e-6));
      expect(plan.letzteRate, datumAus(soll['letzteRate']));
      expect(plan.zinsenGesamt, closeTo((soll['zinsenGesamt'] as num).toDouble(), 1e-6));
      expect(plan.zinsenUrsprungsplan,
          closeTo((soll['zinsenUrsprungsplan'] as num).toDouble(), 1e-6));
      expect(plan.zinsersparnis, closeTo((soll['zinsersparnis'] as num).toDouble(), 1e-6));
      expect(plan.fehlendeRaten, soll['fehlendeRaten']);
    });

    test('$name: Vergleichslinie „Ursprungsplan“ des Diagramms', () {
      final linie = (soll['ursprungsplan'] as List).cast<num>();
      expect(plan.ursprungsplan, hasLength(linie.length));
      for (final (i, wert) in linie.indexed) {
        expect(plan.ursprungsplan[i], closeTo(wert.toDouble(), 1e-6), reason: 'Monat ${i + 1}');
      }
    });
  });

  group('Tilgungsplan und Kreditübersicht passen zusammen', () {
    for (final z in kreditzeilen) {
      final name = z['Kredit'] as String;
      test(name, () {
        final k = kredit(name);
        final plan = berechneTilgungsplan(k, stichtag: stichtag, zahlungen: zahlungen(name));
        final stand = berechneKredit(k,
            stichtag: stichtag, planjahr: mappe.planjahr, zahlungen: zahlungen(name));

        expect(plan.fehlendeRaten, stand.fehlendeRaten);
        // Der Plan rundet Zinsen in jeder Zeile auf Cent, die Übersicht rechnet
        // mit der geschlossenen Formel – wie in der Mappe weichen beide um
        // wenige Cent voneinander ab.
        expect(plan.restschuldHeute, closeTo(stand.restschuldIst, 0.25));
        expect(plan.vollstaendigGetilgt, isTrue);
        // Die Restschuld wird je Zeile auf Cent gerundet, die Tilgung nicht:
        // je Zeile kann ein halber Cent Unterschied entstehen.
        final getilgt = plan.zeilen.fold<double>(0, (summe, zeile) => summe + zeile.tilgung);
        expect(getilgt, closeTo(k.kreditsumme, 0.005 * plan.zeilen.length + 0.005));
      });
    }
  });

  group('Tilgungsplan ohne Excel-Vorlage', () {
    final autokredit = kredit('Autokredit');

    test('ohne erfasste Zahlungen endet der Plan mit der vereinbarten Laufzeit', () {
      final ohneErfassung = Kredit(
        name: autokredit.name,
        kreditsumme: autokredit.kreditsumme,
        zinssatz: autokredit.zinssatz,
        laufzeitMonate: autokredit.laufzeitMonate,
        ersteRate: autokredit.ersteRate,
      );
      final plan = berechneTilgungsplan(ohneErfassung, stichtag: stichtag);
      // Durch das Runden je Zeile kann ein Restbetrag von wenigen Cent eine
      // zusätzliche Schlussrate ergeben.
      expect(plan.zeilen.length, inInclusiveRange(60, 61));
      expect(plan.zeilen.every((z) => z.status != Ratenstatus.fehlt), isTrue);
      expect(plan.zinsersparnis.abs(), lessThan(0.5));
    });

    test('eine Sondertilgung verkürzt die Laufzeit und spart Zinsen', () {
      final plan = berechneTilgungsplan(autokredit, stichtag: stichtag, zahlungen: [
        Kreditzahlung(datum: DateTime.utc(2024, 6, 20), betrag: 5000, sondertilgung: true),
      ]);
      expect(plan.zeilen.length, lessThan(60));
      expect(plan.zinsersparnis, greaterThan(100));
    });

    test('vor der ersten Rate ist die Restschuld die Kreditsumme', () {
      final plan = berechneTilgungsplan(autokredit, stichtag: DateTime.utc(2024, 1, 1));
      expect(plan.restschuldHeute, autokredit.kreditsumme);
      expect(plan.zeilen.first.status, Ratenstatus.geplant);
    });

    test('ist die Schuld im berechneten Zeitraum nicht getilgt, fehlt die letzte Rate', () {
      final plan = berechneTilgungsplan(autokredit, stichtag: stichtag, maxMonate: 12);
      expect(plan.zeilen, hasLength(12));
      expect(plan.vollstaendigGetilgt, isFalse);
      expect(plan.letzteRate, isNull);
    });
  });

  group('Aufteilung nach Personen (Blatt Kredite)', () {
    final personen = mappe.zeilen('tblPersonen');
    final namen = [for (final p in personen) p['Name'] as String];

    for (final s in (mappe.bereich('kreditaufteilung') as List).cast<Map<String, dynamic>>()) {
      final name = s['kredit'] as String;
      test(name, () {
        double soll(String spalte) => (s[spalte] as num).toDouble();
        final zeile = kreditzeilen.firstWhere((z) => z['Kredit'] == name);
        final stand = berechneKredit(kredit(name),
            stichtag: stichtag, planjahr: mappe.planjahr, zahlungen: zahlungen(name));
        final a = berechneAufteilung(
          anteilPerson1: (zeile['Anteil Person 1'] as num).toDouble(),
          monatsrate: stand.monatsrate,
          restschuldIst: stand.restschuldIst,
          zahlungen: zahlungen(name),
          stichtag: stichtag,
        );

        expect(a.anteil1, closeTo(soll('anteil1'), 1e-9));
        expect(a.anteil2, closeTo(soll('anteil2'), 1e-9));
        expect(a.rate1, closeTo(soll('rate1'), 1e-6));
        expect(a.rate2, closeTo(soll('rate2'), 1e-6));
        expect(a.raten1, closeTo(soll('raten1'), 1e-6));
        expect(a.raten2, closeTo(soll('raten2'), 1e-6));
        expect(a.sondertilgung1, closeTo(soll('sonder1'), 1e-6));
        expect(a.sondertilgung2, closeTo(soll('sonder2'), 1e-6));
        expect(a.getilgt1, closeTo(soll('getilgt1'), 1e-6));
        expect(a.getilgt2, closeTo(soll('getilgt2'), 1e-6));
        expect(a.ausgleich1, closeTo(soll('ausgleich1'), 1e-9));
        expect(a.ausgleich2, closeTo(soll('ausgleich2'), 1e-9));
        expect(a.restschuldIntern1, closeTo(soll('intern1'), 0.005));
        expect(a.restschuldIntern2, closeTo(soll('intern2'), 0.005));

        final betrag = round(a.ausgleich1.abs()).toInt();
        final hinweis = switch (a.hinweis) {
          Ausgleichshinweis.keineZahlungen => 'keine Zahlungen erfasst',
          Ausgleichshinweis.ausgeglichen => '✔ ausgeglichen',
          Ausgleichshinweis.person1HatMehrGetilgt => '${namen[0]} hat $betrag € mehr getilgt',
          Ausgleichshinweis.person2HatMehrGetilgt => '${namen[1]} hat $betrag € mehr getilgt',
        };
        expect(hinweis, s['hinweis']);
      });
    }
  });
}
