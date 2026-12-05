// Abgleich der Dart-Logik mit den von Excel berechneten Spalten der
// Original-Finanzmappe: jede Tabellenzeile ist ein Testfall.
import 'package:finanzplanung/data/seed/listen.dart';
import 'package:finanzplanung/domain/kredite/kreditrechner.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:finanzplanung/domain/vertraege/zahlungscheck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final stichtag = mappe.stichtag;

  group('Monatswert (tblEinnahmen, tblAusgaben)', () {
    for (final tabelle in ['tblEinnahmen', 'tblAusgaben']) {
      for (final z in mappe.zeilen(tabelle)) {
        test('$tabelle: ${z['Bezeichnung']}', () {
          final berechnet = monatswert((z['Betrag'] as num).toDouble(), intervalle[z['Intervall']]);
          expect(berechnet, closeTo((z['Monatlich'] as num).toDouble(), 1e-9));
        });
      }
    }

    test('unbekanntes Intervall zählt wie in Excel mit 0', () {
      expect(monatswert(100, intervalle['alle zwei Jahre']), 0);
    });

    test('Beginn und Ende begrenzen, in welchen Monaten ein Posten zählt', () {
      final ende = DateTime.utc(2026, 6, 30);
      expect(aktivImMonat(ende: ende, monat: DateTime.utc(2026, 6, 1)), isTrue);
      expect(aktivImMonat(ende: ende, monat: DateTime.utc(2026, 7, 1)), isFalse);
      final beginn = DateTime.utc(2026, 3, 31);
      expect(aktivImMonat(beginn: beginn, monat: DateTime.utc(2026, 2, 1)), isFalse);
      expect(aktivImMonat(beginn: beginn, monat: DateTime.utc(2026, 3, 1)), isTrue);
      expect(aktivImMonat(monat: DateTime.utc(2026, 1, 1)), isTrue);
    });
  });

  group('Kündigungsfristen (tblVertraege)', () {
    final warnfrist = (mappe.name('Warnfrist') as num).toInt();
    const hinweise = {
      'OK': VertragsHinweis.ok,
      '⚠ Frist läuft bald ab': VertragsHinweis.fristLaeuftBaldAb,
      'Abgelaufen – prüfen': VertragsHinweis.abgelaufen,
      'Gekündigt': VertragsHinweis.gekuendigt,
    };

    for (final z in mappe.zeilen('tblVertraege')) {
      test('${z['Vertrag']}', () {
        final f = berechneVertragsfristen(
          beginn: datumAus(z['Beginn']),
          mindestlaufzeitMonate: (z['MLZ Monate'] as num).toInt(),
          verlaengerungMonate: (z['Verlängerung Monate'] as num).toInt(),
          kuendigungsfristMonate: (z['Kündigungsfrist Monate'] as num).toInt(),
          aktiv: z['Status'] == 'Aktiv',
          stichtag: stichtag,
          warnfristTage: warnfrist,
        );
        expect(f.endeMindestlaufzeit, datumAus(z['Ende MLZ']));
        expect(f.naechstesKuendbaresEnde, datumAus(z['Nächstes kündbares Ende']));
        expect(f.kuendigenBis, datumAus(z['Kündigen bis']));
        expect(f.tageBisFrist, z['Tage bis Frist']);
        expect(f.hinweis, hinweise[z['Hinweis']]);
      });
    }
  });

  group('Zahlungscheck (tblVertraege)', () {
    final toleranz = (mappe.name('ToleranzZahlung') as num).toInt();
    final alleZahlungen = mappe.zeilen('tblZahlungen');
    const checks = {
      '–': Zahlungscheck.nichtAktiv,
      'Keine Zahlung erfasst': Zahlungscheck.keineZahlung,
      '⚠ Zahlung überfällig': Zahlungscheck.ueberfaellig,
      '⚠ Betrag weicht ab': Zahlungscheck.betragWeichtAb,
      '✔ OK': Zahlungscheck.ok,
    };
    // Leere Excel-Zellen kommen als null oder leerer Text an.
    double? zahl(Object? wert) => wert is num ? wert.toDouble() : null;

    for (final z in mappe.zeilen('tblVertraege')) {
      test('${z['Vertrag']}', () {
        final aktiv = z['Status'] == 'Aktiv';
        final betrag = (z['Betrag'] as num).toDouble();
        final proJahr = intervalle[z['Intervall']];
        final s = berechneZahlungsstand(
          betrag: betrag,
          zahlungenProJahr: proJahr,
          aktiv: aktiv,
          zahlungen: alleZahlungen
              .where((p) => p['Zuordnung'] == z['Vertrag'] && p['Zahlungsart'] == 'Vertragszahlung')
              .map((p) => (datum: datumAus(p['Datum'])!, betrag: (p['Betrag'] as num).toDouble())),
          stichtag: stichtag,
          planjahr: mappe.planjahr,
          toleranzTage: toleranz,
        );
        expect(s.letzteZahlung, datumAus(z['Letzte Zahlung']));
        expect(s.letzterBetrag, zahl(z['Letzter Betrag']));
        expect(s.abweichung, zahl(z['Abweichung']));
        expect(s.gezahltImPlanjahr, closeTo(zahl(z['Gezahlt Planjahr'])!, 1e-9));
        expect(s.naechsteFaelligkeit, datumAus(z['Nächste Fälligkeit']));
        expect(s.check, checks[z['Zahlungscheck']]);

        // Spalte „Monatlich“: gekündigte Verträge zählen nicht mehr mit.
        expect(aktiv ? monatswert(betrag, proJahr) : 0, closeTo(zahl(z['Monatlich'])!, 1e-9));
      });
    }
  });

  group('Kredite (tblKredite)', () {
    final alleZahlungen = mappe.zeilen('tblZahlungen');
    const status = {
      'Läuft': KreditStatus.laeuft,
      'Abbezahlt': KreditStatus.abbezahlt,
      'Noch nicht gestartet': KreditStatus.nochNichtGestartet,
    };

    // Die Tabelle endet mit einer Summenzeile ohne Datum der ersten Rate.
    for (final z in mappe.zeilen('tblKredite').where((z) => z['Erste Rate'] != null)) {
      test('${z['Kredit']}', () {
        double soll(String spalte) => (z[spalte] as num).toDouble();

        final kredit = Kredit(
          name: z['Kredit'] as String,
          kreditsumme: soll('Kreditsumme'),
          zinssatz: soll('Zinssatz'),
          laufzeitMonate: (z['Laufzeit Monate'] as num).toInt(),
          ersteRate: datumAus(z['Erste Rate'])!,
          erfasstAb: datumAus(z['Erfasst ab']),
        );
        final zahlungen = alleZahlungen
            .where((p) => p['Zuordnung'] == kredit.name && p['Zahlungsart'] != 'Vertragszahlung')
            .map((p) => Kreditzahlung(
                  datum: datumAus(p['Datum'])!,
                  betrag: (p['Betrag'] as num).toDouble(),
                  sondertilgung: p['Zahlungsart'] == 'Sondertilgung',
                ));

        final s = berechneKredit(kredit,
            stichtag: stichtag, planjahr: mappe.planjahr, zahlungen: zahlungen);

        expect(s.monatsrate, closeTo(soll('Monatsrate'), 1e-9));
        expect(s.letzteRate, datumAus(z['Letzte Rate']));
        expect(s.bezahlteRaten, z['Bezahlte Raten']);
        expect(s.offeneRaten, z['Offene Raten']);
        expect(s.restschuldPlan, closeTo(soll('Restschuld'), 1e-6));
        expect(s.zinskostenGesamt, closeTo(soll('Zinskosten gesamt'), 1e-6));
        expect(s.status, status[z['Status']]);
        expect(s.sollRaten, z['Soll-Raten']);
        expect(s.sollBetrag, closeTo(soll('Soll-Betrag'), 1e-6));
        expect(s.istRaten, closeTo(soll('Ist-Raten'), 1e-6));
        expect(s.sondertilgungen, closeTo(soll('Sondertilgungen'), 1e-9));
        expect(s.differenz, closeTo(soll('Differenz'), 1e-9));
        expect(s.restschuldIst, closeTo(soll('Restschuld Ist'), 0.005));
        expect(s.getilgt, closeTo(soll('Getilgt'), 1e-6));
        expect(s.voraussichtlichesEnde, datumAus(z['Voraussichtl. Ende']));
        expect(_statustext(s), z['Zahlungsstatus']);
        expect(s.effektivzins, closeTo(soll('Effektivzins'), 1e-9));
        expect(s.zinsenNaechsteRate, closeTo(soll('Zinsen nächste Rate'), 1e-9));
        expect(s.tilgungNaechsteRate, closeTo(soll('Tilgung nächste Rate'), 1e-6));
        expect(s.zinsenBisher, closeTo(soll('Zinsen bisher'), 1e-6));
        expect(s.zinsenImPlanjahr, closeTo(soll('Zinsen im Planjahr'), 1e-6));
        expect(s.tilgungImPlanjahr, closeTo(soll('Tilgung im Planjahr'), 1e-6));
        expect(s.restzinsen, closeTo(soll('Restzinsen'), 0.005));
      });
    }
  });
}

/// Text der Spalte „Zahlungsstatus“ in der Finanzmappe.
String _statustext(KreditStand s) => switch (s.zahlungsstatus) {
      Zahlungsstatus.keineErfassung => 'Keine Erfassung',
      Zahlungsstatus.ratenFehlen => '⚠ ${s.fehlendeRaten} Rate(n) fehlen',
      Zahlungsstatus.plangemaess => '✔ Plangemäß',
      Zahlungsstatus.plangemaessMitSondertilgung => '✔ Plangemäß + Sondertilgung',
    };
