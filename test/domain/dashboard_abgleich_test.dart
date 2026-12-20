// Abgleich der Dashboard-Kennzahlen mit dem Blatt „Dashboard“ der
// Original-Finanzmappe.
import 'package:finanzplanung/domain/dashboard/dashboard.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/kredite/kreditrechner.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:finanzplanung/domain/vertraege/zahlungscheck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final kredite = kreditrechnungenAus(mappe);
  double zahl(Object? wert) => (wert as num).toDouble();

  group('Kennzahlen (Zeilen 6–12)', () {
    final soll = mappe.bereich('dashboard') as Map<String, dynamic>;
    final k = berechneDashboardKennzahlen(
      plan: jahresplanAus(mappe),
      kredite: [
        for (final kredit in kredite)
          (
            kreditsumme: kredit.kredit.kreditsumme,
            restschuld: kredit.stand.restschuldIst,
            zinsenImPlanjahr: kredit.stand.zinsenImPlanjahr,
          ),
      ],
      sparziel: zahl(mappe.name('Sparziel')),
    );

    test('Durchschnitte pro Monat', () {
      expect(k.einnahmenMonat, closeTo(zahl(soll['einnahmenMonat']), 1e-6));
      expect(k.ausgabenMonat, closeTo(zahl(soll['ausgabenMonat']), 1e-6));
      expect(k.kreditratenMonat, closeTo(zahl(soll['kreditratenMonat']), 1e-6));
      expect(k.freiMonat, closeTo(zahl(soll['freiMonat']), 1e-6));
    });

    test('Sparquote, Kontostand und Sparziel', () {
      expect(k.sparquote, closeTo(zahl(soll['sparquote']), 1e-9));
      expect(k.kontostandJahresende, closeTo(zahl(soll['kontostandJahresende']), 1e-6));
      expect(soll['sparzielHinweis'], startsWith('✔'));
      expect(k.sparzielErreicht, isTrue);
    });

    test('Restschuld, getilgter Anteil und Zinsen der Kredite', () {
      expect(k.restschuld, closeTo(zahl(soll['restschuld']), 1e-6));
      expect('Davon getilgt: ${(k.getilgt * 100).round()} %', soll['getilgtHinweis']);
      final summenzeile = mappe.zeilen('tblKredite').last;
      expect(k.zinsenImPlanjahr, closeTo(zahl(summenzeile['Zinsen im Planjahr']), 1e-6));
    });
  });

  group('Ausgaben nach Kategorie (Zeilen 16–28)', () {
    final soll = mappe.bereich('dashboardKategorien') as Map<String, dynamic>;
    final tabelle = berechneAusgabenNachKategorie(
      kategorien: [
        for (final z in mappe.zeilen('tblKatAusgaben')) z['Kategorie Ausgaben'] as String,
      ],
      ausgaben: [
        for (final z in mappe.zeilen('tblAusgaben'))
          if (postenstatus(
                beginn: datumAus(z['Beginn']),
                ende: datumAus(z['Ende']),
                tag: mappe.stichtag,
              ) ==
              Postenstatus.aktiv)
            (kategorie: z['Kategorie'] as String, monatlich: monatlichAus(z)),
      ],
      vertraege: [
        for (final z in mappe.zeilen('tblVertraege'))
          (
            kategorie: z['Kategorie'] as String,
            monatlich: z['Status'] == 'Aktiv' ? monatlichAus(z) : 0.0,
          ),
      ],
      kreditraten: kredite
          .where((k) => k.stand.status == KreditStatus.laeuft)
          .fold(0, (s, k) => s + k.stand.monatsrate),
    );

    test('jede Kategorie in der Reihenfolge der Mappe', () {
      final zeilen = (soll['zeilen'] as List).cast<Map<String, dynamic>>();
      expect(tabelle.kategorien, hasLength(zeilen.length));
      for (final (i, s) in zeilen.indexed) {
        final z = tabelle.kategorien[i];
        expect(z.kategorie, s['kategorie']);
        expect(z.ausgaben, closeTo(zahl(s['ausgaben']), 1e-6), reason: z.kategorie);
        expect(z.vertraege, closeTo(zahl(s['vertraege']), 1e-6), reason: z.kategorie);
        expect(z.gesamt, closeTo(zahl(s['gesamt']), 1e-6), reason: z.kategorie);
      }
    });

    test('Kreditraten und Summen', () {
      expect(tabelle.kreditraten, closeTo(zahl(soll['kreditraten']), 1e-6));
      expect(tabelle.summeAusgaben, closeTo(zahl(soll['summeAusgaben']), 1e-6));
      expect(tabelle.summeVertraege, closeTo(zahl(soll['summeVertraege']), 1e-6));
      expect(tabelle.summeGesamt, closeTo(zahl(soll['summeGesamt']), 1e-6));
    });

    test('die Anteile ergeben zusammen 100 %', () {
      final anteile = [
        for (final z in tabelle.kategorien) tabelle.anteil(z.gesamt),
        tabelle.anteil(tabelle.kreditraten),
      ];
      expect(anteile.reduce((a, b) => a + b), closeTo(1, 1e-9));
      // Wohnen: 1.150 € von 4.234,38 €.
      expect(anteile.first, closeTo(0.2716, 1e-4));
    });
  });

  group('Sonderfälle', () {
    test('eine Kategorie außerhalb der Liste bekommt eine eigene Zeile', () {
      final tabelle = berechneAusgabenNachKategorie(
        kategorien: const ['Wohnen', 'Energie'],
        ausgaben: const [
          (kategorie: 'Wohnen', monatlich: 900),
          (kategorie: 'Haustier', monatlich: 40),
        ],
        vertraege: const [(kategorie: 'Energie', monatlich: 95)],
        kreditraten: 0,
      );
      expect([for (final z in tabelle.kategorien) (z.kategorie, z.gesamt)],
          [('Wohnen', 900.0), ('Energie', 95.0), ('Haustier', 40.0)]);
      expect(tabelle.summeGesamt, 1035);
    });

    test('ohne Ausgaben ist jeder Anteil 0', () {
      final leer = berechneAusgabenNachKategorie(
        kategorien: const ['Wohnen'],
        ausgaben: const [],
        vertraege: const [],
        kreditraten: 0,
      );
      expect(leer.anteil(0), 0);
    });

    test('ohne Kredite und ohne Sparziel', () {
      final k = berechneDashboardKennzahlen(
        plan: berechneJahresplan(planjahr: 2026, anfangssaldo: 1000),
        kredite: const [],
        sparziel: 0,
      );
      expect(k.getilgt, 0);
      expect(k.restschuld, 0);
      expect(k.kontostandJahresende, 1000);
      expect(k.sparzielErreicht, isNull);
    });

    test('ein Sparziel über dem frei Verfügbaren ist verfehlt', () {
      final k = berechneDashboardKennzahlen(
        plan: berechneJahresplan(
          planjahr: 2026,
          anfangssaldo: 0,
          einnahmen: const [(monatlich: 400, beginn: null, ende: null)],
        ),
        kredite: const [],
        sparziel: 500,
      );
      expect(k.freiMonat, 400);
      expect(k.sparzielErreicht, isFalse);
    });

    test('Hinweise zählen nur, was in der Mappe ein Warnzeichen trägt', () {
      final h = zaehleHinweise(
        fristen: const [
          VertragsHinweis.ok,
          VertragsHinweis.fristLaeuftBaldAb,
          VertragsHinweis.abgelaufen,
          VertragsHinweis.gekuendigt,
        ],
        zahlungschecks: const [
          Zahlungscheck.ok,
          Zahlungscheck.keineZahlung,
          Zahlungscheck.nichtAktiv,
          Zahlungscheck.ueberfaellig,
          Zahlungscheck.betragWeichtAb,
        ],
        zahlungsstatus: const [
          Zahlungsstatus.ratenFehlen,
          Zahlungsstatus.plangemaess,
          Zahlungsstatus.plangemaessMitSondertilgung,
          Zahlungsstatus.keineErfassung,
        ],
        termineDringend: 4,
      );
      expect(h.kuendigungsfristen, 2);
      expect(h.zahlungenVertraege, 2);
      expect(h.zahlungenKredite, 1);
      expect(h.zahlungshinweise, 3);
      expect(h.termineDringend, 4);
    });

    test('eine geprüfte Frist zählt nicht als Kündigungsfrist', () {
      final h = zaehleHinweise(
        fristen: const [
          VertragsHinweis.fristGeprueft,
          VertragsHinweis.verlaengert,
          VertragsHinweis.abgelaufen,
        ],
        zahlungschecks: const [],
        zahlungsstatus: const [],
        termineDringend: 0,
      );
      expect(h.kuendigungsfristen, 1);
    });
  });
}
