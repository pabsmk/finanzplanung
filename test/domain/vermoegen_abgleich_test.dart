// Abgleich von Vermögen und Sparzielen mit den Blättern „Vermögen“ und
// „Sparziele“ der Original-Finanzmappe.
import 'package:finanzplanung/data/seed/listen.dart' as listen;
import 'package:finanzplanung/domain/vermoegen/sparziele.dart';
import 'package:finanzplanung/domain/vermoegen/vermoegen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('vermoegen') as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();
  final plan = jahresplanAus(mappe);

  group('Übersicht des Blatts Vermögen', () {
    final u = berechneVermoegen(
      positionen: [
        for (final z in mappe.zeilen('tblVermoegen'))
          (art: z['Art'] as String, stand: zahl(z['Stand']), liquide: z['Liquide'] == 'Ja'),
      ],
      arten: listen.vermoegensarten,
      verbindlichkeiten:
          kreditrechnungenAus(mappe).fold(0, (s, k) => s + k.stand.restschuldIst),
      ausgabenMonat: plan.summe((m) => m.ausgabenGesamt) / 12,
      notgroschenMonate: zahl(mappe.name('NotgroschenMonate')),
    );

    test('Vermögen, Schulden und Nettovermögen (Testfall 13)', () {
      expect(u.gesamt, zahl(soll['gesamt']));
      expect(u.liquide, zahl(soll['liquide']));
      expect(u.verbindlichkeiten, closeTo(zahl(soll['verbindlichkeiten']), 1e-6));
      expect(u.netto, closeTo(zahl(soll['netto']), 1e-6));
      expect(u.netto, closeTo(59509.61, 0.005));
    });

    test('Notgroschen: Stand, Ziel und Reichweite', () {
      expect(u.notgroschen, zahl(soll['notgroschen']));
      expect(u.notgroschenZiel, closeTo(zahl(soll['notgroschenZiel']), 1e-6));
      expect(u.reichweiteMonate, closeTo(zahl(soll['reichweite']), 1e-9));
      // 2,3 Monate bei gewünschten 3: Ziel noch nicht erreicht.
      expect(u.notgroschenErreicht, isFalse);
    });

    test('Vermögen nach Art in der Reihenfolge der Liste', () {
      final arten = (soll['nachArt'] as List).cast<Map<String, dynamic>>();
      expect([for (final a in u.nachArt) (a.art, a.stand)],
          [for (final a in arten) (a['art'], zahl(a['stand']))]);
    });
  });

  group('Sparziele (tblSparziele)', () {
    const status = {
      '✔ Erreicht': Sparzielstatus.erreicht,
      '✔ Im Plan': Sparzielstatus.imPlan,
      '⚠ Rate zu niedrig': Sparzielstatus.rateZuNiedrig,
    };
    final zeilen = mappe.zeilen('tblSparziele');
    SparzielStand stand(Map<String, dynamic> z) => berechneSparziel(
          zielbetrag: zahl(z['Zielbetrag']),
          zieldatum: datumAus(z['Zieldatum']),
          bereitsGespart: zahl(z['Bereits gespart']),
          geplanteRate: zahl(z['Geplante Rate']),
          stichtag: mappe.stichtag,
        );

    for (final z in zeilen) {
      test('${z['Sparziel']}', () {
        final s = stand(z);
        expect(s.fehlbetrag, zahl(z['Fehlbetrag']));
        expect(s.monateBisZiel, z['Monate bis Ziel']);
        expect(s.benoetigteRate, closeTo(zahl(z['Benötigte Rate']), 1e-9));
        expect(s.fortschritt, closeTo(zahl(z['Fortschritt']), 1e-12));
        expect(s.voraussichtlichErreicht, datumAus(z['Voraussichtlich erreicht']));
        expect(s.status, status[z['Status']]);
      });
    }

    test('Sparplan-Check', () {
      final sollPlan = soll['sparplan'] as Map<String, dynamic>;
      final sparplan = berechneSparplan(
        freiMonat: plan.summe((m) => m.saldo) / 12,
        ziele: [
          for (final z in zeilen)
            (
              zielbetrag: zahl(z['Zielbetrag']),
              bereitsGespart: zahl(z['Bereits gespart']),
              geplanteRate: zahl(z['Geplante Rate']),
            ),
        ],
        staende: zeilen.map(stand),
      );
      expect(sparplan.freiMonat, closeTo(zahl(sollPlan['frei']), 1e-6));
      expect(sparplan.summeGeplant, zahl(sollPlan['geplant']));
      expect(sparplan.summeBenoetigt, closeTo(zahl(sollPlan['benoetigt']), 1e-9));
      expect(sparplan.verbleibt, closeTo(zahl(sollPlan['verbleibt']), 1e-6));
      expect(sparplan.gesamtfortschritt, closeTo(zahl(sollPlan['fortschritt']), 1e-12));
      // Nur die Anzahlung fürs Auto braucht mehr als die geplante Rate.
      expect(sparplan.rateZuNiedrig, 1);
    });
  });

  group('Sonderfälle', () {
    final tag = DateTime.utc(2026, 12, 3);
    SparzielStand ziel({
      double zielbetrag = 1000,
      DateTime? zieldatum,
      double gespart = 0,
      double rate = 0,
    }) =>
        berechneSparziel(
          zielbetrag: zielbetrag,
          zieldatum: zieldatum,
          bereitsGespart: gespart,
          geplanteRate: rate,
          stichtag: tag,
        );

    test('ein erreichtes Ziel braucht keine Rate mehr', () {
      final s = ziel(gespart: 1200, rate: 50, zieldatum: DateTime.utc(2027, 6, 1));
      expect(s.fehlbetrag, 0);
      expect(s.fortschritt, 1);
      expect(s.benoetigteRate, 0);
      expect(s.voraussichtlichErreicht, isNull);
      expect(s.status, Sparzielstatus.erreicht);
    });

    test('ohne Zieldatum oder nach dessen Ablauf ist der ganze Fehlbetrag nötig', () {
      expect(ziel(gespart: 400).monateBisZiel, isNull);
      expect(ziel(gespart: 400).benoetigteRate, 600);
      final verstrichen = ziel(gespart: 400, zieldatum: DateTime.utc(2026, 12, 3), rate: 100);
      expect(verstrichen.monateBisZiel, 0);
      expect(verstrichen.benoetigteRate, 600);
      expect(verstrichen.status, Sparzielstatus.rateZuNiedrig);
    });

    test('ohne Rate gibt es kein voraussichtliches Datum', () {
      final s = ziel(zieldatum: DateTime.utc(2027, 12, 3));
      expect(s.voraussichtlichErreicht, isNull);
      expect(s.status, Sparzielstatus.rateZuNiedrig);
    });

    test('die Rate reicht auch, wenn nur ein Rundungsrest fehlt', () {
      // 1.000 € in 12 Monaten: 83,33 € statt 83,3333… €.
      final s = ziel(zieldatum: DateTime.utc(2027, 12, 3), rate: 83.33);
      expect(s.monateBisZiel, 12);
      expect(s.status, Sparzielstatus.imPlan);
      // 13 Raten von 83,33 € sind nötig, um 1.000 € zu erreichen.
      expect(s.voraussichtlichErreicht, DateTime.utc(2028, 1, 3));
    });

    test('ohne Ausgaben und ohne Positionen bleibt die Übersicht bei null', () {
      final leer = berechneVermoegen(
        positionen: const [],
        arten: const ['Girokonto'],
        verbindlichkeiten: 0,
        ausgabenMonat: 0,
        notgroschenMonate: 3,
      );
      expect(leer.gesamt, 0);
      expect(leer.reichweiteMonate, 0);
      expect(leer.notgroschenErreicht, isFalse);
      expect(leer.nachArt.single.stand, 0);
    });

    test('eine Art außerhalb der Liste bekommt eine eigene Zeile', () {
      final u = berechneVermoegen(
        positionen: const [(art: 'Krypto', stand: 500, liquide: true)],
        arten: const ['Girokonto'],
        verbindlichkeiten: 0,
        ausgabenMonat: 1000,
        notgroschenMonate: 3,
      );
      expect([for (final a in u.nachArt) a.art], ['Girokonto', 'Krypto']);
      expect(u.liquide, 500);
    });
  });
}
