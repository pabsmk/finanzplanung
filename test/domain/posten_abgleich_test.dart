// Abgleich der wiederkehrenden Einnahmen und Ausgaben mit dem Jahresplan
// und dem Dashboard der Original-Finanzmappe.
import 'package:finanzplanung/data/seed/listen.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final jahresplan = mappe.bereich('jahresplan') as Map<String, dynamic>;

  double monatlich(Map<String, dynamic> z) =>
      monatswert((z['Betrag'] as num).toDouble(), intervalle[z['Intervall']]);

  group('Jahresplan: Summe je Monat des Planjahres', () {
    for (final (tabelle, zeile) in [('tblEinnahmen', 'einnahmen'), ('tblAusgaben', 'laufendeAusgaben')]) {
      test('$tabelle ergibt die Zeile „$zeile“', () {
        final soll = (jahresplan[zeile]['monate'] as List).cast<num>();
        for (var monat = 1; monat <= 12; monat++) {
          final summe = mappe
              .zeilen(tabelle)
              .where((z) => aktivImMonat(
                    beginn: datumAus(z['Beginn']),
                    ende: datumAus(z['Ende']),
                    monat: DateTime.utc(mappe.planjahr, monat),
                  ))
              .fold<double>(0, (s, z) => s + monatlich(z));
          expect(summe, closeTo(soll[monat - 1].toDouble(), 1e-6), reason: 'Monat $monat');
        }
      });
    }
  });

  group('Dashboard: laufende Ausgaben zum Stichtag', () {
    final dashboard = mappe.bereich('dashboardKategorien') as Map<String, dynamic>;
    final aktiv = mappe.zeilen('tblAusgaben').where((z) =>
        postenstatus(beginn: datumAus(z['Beginn']), ende: datumAus(z['Ende']), tag: mappe.stichtag) ==
        Postenstatus.aktiv);

    test('Summe', () {
      final summe = aktiv.fold<double>(0, (s, z) => s + monatlich(z));
      expect(summe, closeTo((dashboard['summeAusgaben'] as num).toDouble(), 1e-6));
    });

    for (final k in (dashboard['zeilen'] as List).cast<Map<String, dynamic>>()) {
      test('Kategorie ${k['kategorie']}', () {
        final summe = aktiv
            .where((z) => z['Kategorie'] == k['kategorie'])
            .fold<double>(0, (s, z) => s + monatlich(z));
        expect(summe, closeTo((k['ausgaben'] as num).toDouble(), 1e-6));
      });
    }
  });

  group('Status eines Postens am Stichtag', () {
    final tag = DateTime.utc(2026, 12, 3);

    test('ohne Beginn und Ende ist ein Posten immer aktiv', () {
      expect(postenstatus(tag: tag), Postenstatus.aktiv);
    });

    test('Beginn und Ende zählen selbst noch mit', () {
      expect(postenstatus(beginn: tag, tag: tag), Postenstatus.aktiv);
      expect(postenstatus(ende: tag, tag: tag), Postenstatus.aktiv);
    });

    test('vor dem Beginn zukünftig, nach dem Ende beendet', () {
      expect(postenstatus(beginn: DateTime.utc(2026, 12, 4), tag: tag), Postenstatus.zukuenftig);
      expect(postenstatus(ende: DateTime.utc(2026, 12, 2), tag: tag), Postenstatus.beendet);
      // Der befristete Nebenjob der Finanzmappe endete am 30.06.2026.
      expect(postenstatus(ende: DateTime.utc(2026, 6, 30), tag: tag), Postenstatus.beendet);
    });
  });
}
