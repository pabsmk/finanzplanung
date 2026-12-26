// Abgleich der Zuschussprüfung mit dem Blatt „Zuschüsse“ der Original-Finanzmappe.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/wohngeldtabellen.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeld.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeldregeln.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('zuschuesse') as Map<String, dynamic>;
  final parameter = Parametersatz.ausSeed(2026, steuerparameter2026);
  Matcher wie(Object? wert) => closeTo((wert as num).toDouble(), 1e-6);
  String jaNein(bool wert) => wert ? 'Ja' : 'Nein';

  final pruefung = zuschusspruefungAus(mappe);

  group('Blatt Zuschüsse', () {
    test('Haushalt und Eigenheim: Mitglieder, Pauschale und Belastung (Zeilen 7–24)', () {
      final e = soll['eingaben'] as Map<String, dynamic>;
      expect(pruefung.kinder, e['kinder']);
      expect(pruefung.haushaltsmitglieder, e['haushaltsmitglieder']);
      // Die Mappe kennt nur Konsumkredite: Zinsen und Tilgung sind die Werte von Hand.
      expect(pruefung.kapitaldienstAusKrediten, isFalse);
      expect(pruefung.zinsen, wie(e['zinsen']));
      expect(pruefung.tilgung, wie(e['tilgung']));
      expect(pruefung.pauschale, wie(e['pauschale']));
      expect(pruefung.belastung, wie(e['belastung']));
    });

    test('Einkommen nach WoGG je Person und für den Haushalt (Zeilen 27–39)', () {
      final zeilen = soll['einkommen'] as Map<String, dynamic>;
      Object? zelle(String zeile, String spalte) => (zeilen[zeile] as Map<String, dynamic>)[spalte];
      final personen = {'person1': pruefung.person1, 'person2': pruefung.person2};

      final betraege = <String, double Function(Wohngeldeinkommen)>{
        'bruttolohn': (p) => p.bruttolohn,
        'werbungskosten': (p) => -p.werbungskosten,
        'renten': (p) => p.renten,
        'werbungskostenRente': (p) => -p.werbungskostenRente,
        'sonstige': (p) => p.sonstige,
        'summe': (p) => p.summe,
        'jahreseinkommen': (p) => p.jahreseinkommen,
      };
      for (final MapEntry(key: zeile, value: wert) in betraege.entries) {
        for (final MapEntry(key: spalte, value: person) in personen.entries) {
          expect(wert(person), wie(zelle(zeile, spalte)), reason: '$zeile $spalte');
        }
        expect(pruefung.summe(wert), wie(zelle(zeile, 'haushalt')), reason: '$zeile Haushalt');
      }

      for (final MapEntry(key: spalte, value: p) in personen.entries) {
        expect(jaNein(p.zahltSteuern), zelle('steuern', spalte), reason: spalte);
        expect(jaNein(p.zahltKrankenversicherung), zelle('kvPv', spalte), reason: spalte);
        expect(jaNein(p.zahltRentenversicherung), zelle('rv', spalte), reason: spalte);
        expect(p.pauschalabzug, wie(zelle('pauschalabzug', spalte)), reason: spalte);
      }
      expect(pruefung.person1.pauschalabzug, closeTo(0.3, 1e-12));
      expect(pruefung.person2.pauschalabzug, closeTo(0.2, 1e-12));

      expect(-pruefung.freibetraege, wie(zelle('freibetraege', 'haushalt')));
      expect(pruefung.gesamteinkommen, wie(zelle('gesamteinkommen', 'haushalt')));
      expect(pruefung.hatEinkommen, isTrue);
    });

    test('Wohngeld nach § 19 WoGG für heute und für das Szenario (Zeilen 43–59)', () {
      final zeilen = soll['wohngeld'] as Map<String, dynamic>;
      for (final (spalte, w) in [('aktuell', pruefung.wohngeld), ('szenario', pruefung.szenario)]) {
        Object? zelle(String zeile) => (zeilen[zeile] as Map<String, dynamic>)[spalte];
        expect(w.haushaltsmitglieder, zelle('haushaltsmitglieder'), reason: spalte);
        expect(w.mietenstufe, zelle('mietenstufe'), reason: spalte);
        expect(w.wohnform, zelle('wohnform'), reason: spalte);
        final werte = {
          'miete': w.miete,
          'einkommen': w.einkommen,
          'hoechstbetrag': w.hoechstbetrag,
          'klima': w.klimakomponente,
          'heizkosten': w.heizkosten,
          'm': w.m,
          'yAngesetzt': w.y,
          'a': w.a,
          'b': w.b,
          'c': w.c,
          'ungerundet': w.ungerundet,
          'wohngeld': w.betrag,
          'einkommensgrenze': w.einkommensgrenze,
        };
        for (final MapEntry(key: zeile, value: wert) in werte.entries) {
          expect(wert, wie(zelle(zeile)), reason: '$zeile $spalte');
        }
        expect('✖ ${w.status.bezeichnung}', zelle('status'), reason: spalte);
      }

      // Die Werte der Mappe zum Nachlesen.
      expect(pruefung.wohngeld.m, closeTo(856.8, 1e-9));
      expect(pruefung.wohngeld.ungerundet, closeTo(-1782.5932110383, 1e-6));
      expect(pruefung.wohngeld.einkommensgrenze, closeTo(2551.2034949183, 1e-6));
      expect(pruefung.szenario.m, closeTo(718.4, 1e-9));
      expect(pruefung.szenario.einkommen, 3188.7);
      expect(pruefung.szenarioAusRenten, isTrue);
      expect(pruefung.szenario.eigenheim, isTrue);
    });

    test('Check-Liste: Status, Beträge und was zusätzlich möglich ist (Zeilen 62–76)', () {
      final zeilen = (soll['check'] as List).cast<Map<String, dynamic>>();
      expect(pruefung.zeilen, hasLength(zeilen.length));
      expect(pruefung.zeilen.map((z) => z.leistung), Leistung.values);

      for (final (i, z) in pruefung.zeilen.indexed) {
        final erwartet = zeilen[i];
        final name = erwartet['leistung'] as String;
        expect(z.leistung.bezeichnung, name);
        // Gewollt anders als die Mappe: Die App kennt nur ihre Einträge, nicht den Bescheid
        // der Familienkasse.
        if (z.leistung == Leistung.kindergeld) {
          expect(erwartet['status'], '✔ wird bezogen');
          expect(z.statustext, '✔ in den Einnahmen erfasst');
        } else {
          expect(z.statustext, erwartet['status'], reason: name);
        }
        // Gewollt anders als die Mappe. Sie rechnet 29 % von 470 € und zeigt den Betrag je
        // Monat. Fonds sind aber nur bis 400 € gefördert, gerundet wird je Vertrag auf volle
        // Euro, und ausgezahlt wird meist erst nach der Sperrfrist.
        if (z.leistung == Leistung.sparzulage) {
          expect(erwartet['jahr'], wie(136.3));
          expect((z.monat, z.jahr, z.zusaetzlich), (null, 123, 0));
          continue;
        }
        expect(z.monat, erwartet['monat'] == null ? isNull : wie(erwartet['monat']), reason: name);
        expect(z.jahr, erwartet['jahr'] == null ? isNull : wie(erwartet['jahr']), reason: name);
        expect(z.zusaetzlich, wie(erwartet['zusaetzlich']), reason: name);
      }

      // Die Summe der Mappe ohne ihre Sparzulage: Riester 475 € und Prämie 140 € im Jahr.
      expect(soll['zusaetzlichMoeglich'], wie(soll['dashboard']));
      expect(
        pruefung.zusaetzlichMoeglich,
        wie((soll['zusaetzlichMoeglich'] as num) - 136.3 / 12),
      );
      expect(pruefung.zusaetzlichMoeglich, closeTo(51.25, 1e-9));
      expect(
        pruefung.zeilen.where((z) => z.zusaetzlich > 0).map((z) => z.leistung),
        [Leistung.riester, Leistung.wohnungsbaupraemie],
      );
    });

    test('Hilfsrechnung Kinderzuschlag und Grundsicherung (Zeilen 80–87)', () {
      final h = soll['hilfsrechnung'] as Map<String, dynamic>;
      expect(pruefung.unterkunftskosten, wie(h['unterkunftskosten']));
      expect(pruefung.erwerbseinkommen, wie(h['erwerbseinkommen']));
      expect(pruefung.grundlagen.nettoeinkommen, wie(h['nettoeinkommen']));
      expect(pruefung.elternbedarf, wie(h['elternbedarf']));
      expect(pruefung.kinderzuschlag, wie(h['kinderzuschlag']));
      expect(pruefung.mindesteinkommenErreicht, h['mindesteinkommen']);
      expect(pruefung.bedarfGrundsicherung, wie(h['bedarfGrundsicherung']));
      expect(pruefung.grundlagen.rentenNetto, wie(h['rentenNetto']));
    });
  });

  group('Wohngeld', () {
    Wohngeld wohngeld({
      int mitglieder = 3,
      String stufe = 'III',
      double miete = 950,
      required double einkommen,
    }) =>
        Wohngeld.berechne(
          haushaltsmitglieder: mitglieder,
          mietenstufe: stufe,
          wohnform: wohnformMiete,
          miete: miete,
          einkommen: einkommen,
          parameter: parameter,
          regeln: Wohngeldregeln.fuer(parameter),
        );

    test('unter der Einkommensgrenze gibt es Wohngeld, auf ganze Euro gerundet', () {
      final w = wohngeld(einkommen: 2000);
      // M = min(950; 657 + 29,60) + 170,20 = 856,80
      // 1,15 × (856,80 − (0,02 + 0,0002917 × 856,80 + 0,0000245 × 2000) × 2000) = 251,78
      expect(w.ungerundet, closeTo(251.784312, 1e-6));
      expect(w.betrag, 252);
      expect(w.status, Wohngeldstatus.anspruch);
    });

    test('an der Einkommensgrenze ergibt die Formel den Mindestbetrag', () {
      final grenze = wohngeld(einkommen: 0).einkommensgrenze;
      expect(wohngeld(einkommen: grenze).ungerundet, closeTo(10, 1e-6));
      expect(wohngeld(einkommen: grenze - 1).betrag, greaterThanOrEqualTo(10));
      expect(wohngeld(einkommen: grenze + 10).betrag, 0);
    });

    test('bis 10 % über der Grenze lohnt der Antrag, darüber nicht', () {
      final grenze = wohngeld(einkommen: 0).einkommensgrenze;
      expect(wohngeld(einkommen: grenze * 1.05).status, Wohngeldstatus.knapp);
      expect(wohngeld(einkommen: grenze * 1.1).status, Wohngeldstatus.knapp);
      expect(wohngeld(einkommen: grenze * 1.11).status, Wohngeldstatus.zuHoch);
    });

    test('das Einkommen zählt mindestens mit dem Wert der Anlage 3', () {
      final w = wohngeld(miete: 20, einkommen: 100);
      expect(w.y, 906);
      // 20 € Miete plus 170,20 € Heizkostenentlastung liegen über dem Mindestwert von 79 €.
      expect(w.m, closeTo(190.2, 1e-9));
      expect(wohngeld(mitglieder: 12, miete: 20, einkommen: 0).y, 2943);
    });

    test('die Miete zählt höchstens bis Höchstbetrag plus Klimakomponente', () {
      expect(wohngeld(miete: 600, einkommen: 2000).m, closeTo(770.2, 1e-9));
      expect(wohngeld(miete: 5000, einkommen: 2000).m, closeTo(856.8, 1e-9));
      expect(wohngeld(stufe: 'VII', miete: 5000, einkommen: 2000).hoechstbetrag, 975);
      expect(wohngeld(stufe: 'I', miete: 5000, einkommen: 2000).hoechstbetrag, 521);
    });

    test('ab dem sechsten Haushaltsmitglied kommen Zuschläge je weiterer Person dazu', () {
      final w = wohngeld(mitglieder: 7, einkommen: 3000);
      expect(w.hoechstbetrag, 875 + 2 * 106);
      expect(w.klimakomponente, closeTo(39.2 + 2 * 4.8, 1e-9));
      expect(w.heizkosten, closeTo(225.4 + 2 * 27.6, 1e-9));
      expect((w.a, w.b, w.c), (-0.02, 0.0001592, 0.0000165));
      // Über 12 Personen gelten die Rechenwerte der letzten Zeile.
      final gross = wohngeld(mitglieder: 14, einkommen: 3000);
      expect((gross.a, gross.b, gross.c), (-0.12, 0.0001107, 0.0000221));
      expect(gross.hoechstbetrag, 875 + 9 * 106);
    });

    test('ohne Miete oder Belastung gibt es kein Wohngeld', () {
      final w = wohngeld(miete: 0, einkommen: 0);
      // Die Formel der Mappe ergäbe allein aus der Heizkostenentlastung einen Betrag.
      expect(w.ungerundet, greaterThan(10));
      expect(w.betrag, 0);
      expect(w.status, Wohngeldstatus.ohneWohnkosten);
    });

    test('die Tabellen decken alle Mietenstufen und Haushaltsgrößen ab', () {
      expect(mietenstufen, ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII']);
      expect(wohngeldHoechstbetraege, hasLength(6));
      expect(wohngeldHoechstbetraege.every((z) => z.length == mietenstufen.length), isTrue);
      expect(wohngeldwerte, hasLength(12));
      expect(wohngeldwerte.take(5).every((w) => w.heizkosten != null && w.klima != null), isTrue);
      // Eine unbekannte Stufe rechnet wie Stufe I, null Mitglieder wie eines.
      final w = wohngeld(mitglieder: 0, stufe: 'X', einkommen: 0);
      expect((w.haushaltsmitglieder, w.mietenstufe, w.hoechstbetrag), (1, 'I', 361));
    });
  });

  group('Zuschussprüfung', () {
    const person = Einkommensangaben(
      bruttolohn: 24000,
      werbungskosten: 1230,
      zahltLohnsteuer: true,
      zahltRentenversicherung: true,
    );
    Zuschussgrundlagen grundlagen({
      int kinder = 2,
      Einkommensangaben person1 = person,
      Einkommensangaben person2 = const Einkommensangaben(),
      double zuVersteuerndesEinkommen = 15000,
      int arbeitnehmer = 1,
      List<Einkommensgruppe>? erklaerungen,
      bool kindergeldErfasst = false,
      Set<int> riesterjahre = const {},
      double nettoeinkommen = 1700,
      Kapitaldienst? kapitaldienst,
      double rentenBrutto = 0,
      double rentenNetto = 0,
    }) =>
        Zuschussgrundlagen(
          kinder: kinder,
          person1: person1,
          person2: person2,
          erklaerungen: erklaerungen ??
              [
                (
                  zuVersteuerndesEinkommen: zuVersteuerndesEinkommen,
                  koepfe: 2,
                  arbeitnehmer: arbeitnehmer,
                ),
              ],
          kindergeldErfasst: kindergeldErfasst,
          riesterjahre: riesterjahre,
          nettoeinkommen: nettoeinkommen,
          kapitaldienst: kapitaldienst,
          rentenBrutto: rentenBrutto,
          rentenNetto: rentenNetto,
        );
    Zuschusspruefung pruefe(Zuschusseingaben eingaben, [Zuschussgrundlagen? g]) =>
        Zuschusspruefung.berechne(
          eingaben: eingaben,
          grundlagen: g ?? grundlagen(),
          parameter: parameter,
        );
    const miete = Zuschusseingaben(mietenstufe: 'III', bruttokaltmiete: 800, heizkosten: 150);

    test('Wohngeld, Kinderzuschlag und Kindergeld zählen als zusätzlich möglich', () {
      final p = pruefe(miete);
      // 24.000 − 1.230 = 22.770; 30 % Abzug: 15.939 im Jahr, 1.328,25 im Monat.
      expect(p.gesamteinkommen, closeTo(1328.25, 1e-9));
      expect(p.wohngeld.status, Wohngeldstatus.anspruch);
      expect(p.zeile(Leistung.wohngeld).statustext, '✔ Anspruch wahrscheinlich');
      expect(p.zeile(Leistung.wohngeld).zusaetzlich, p.wohngeld.betrag);

      // Elternbedarf: 2 × 506 + 950 × 2/4 = 1.487; 1.700 netto liegen 213 darüber.
      expect(p.elternbedarf, closeTo(1487, 1e-9));
      expect(p.kinderzuschlag, closeTo(2 * 297 - 0.45 * 213, 1e-9));
      expect(p.zeile(Leistung.kinderzuschlag).statustext, '● möglich – KiZ-Lotse prüfen');
      expect(p.zeile(Leistung.kindergeld).statustext, '● nicht erfasst – bitte prüfen');
      expect(p.zeile(Leistung.kindergeld).zusaetzlich, 2 * 259);
      expect(p.zeile(Leistung.bildungTeilhabe).statustext, '● möglich');
      expect(p.zeile(Leistung.sozialtarife).statustext, '● vor Ort prüfen');

      final riester = (175 + 2 * 300) / 12;
      final praemie = 700 * 0.1 * 2 / 12;
      expect(
        p.zusaetzlichMoeglich,
        closeTo(
          p.wohngeld.betrag + p.kinderzuschlag + 2 * 259 + riester + praemie,
          1e-9,
        ),
      );
      // Die Sparzulage ist möglich, aber keine Einnahme im Monat.
      final sparzulage = p.zeile(Leistung.sparzulage);
      expect((sparzulage.statustext, sparzulage.jahr), ('● möglich', 123));
      expect(sparzulage.monat, isNull);
      expect(sparzulage.zusaetzlich, 0);
    });

    test('was schon bezogen oder genutzt wird, zählt nicht als zusätzlich', () {
      final p = pruefe(miete, grundlagen(kindergeldErfasst: true, riesterjahre: {2026}));
      expect(p.zeile(Leistung.kindergeld).statustext, '✔ in den Einnahmen erfasst');
      expect(p.zeile(Leistung.kindergeld).zusaetzlich, 0);
      expect(p.zeile(Leistung.riester).statustext, '✔ genutzt');
      expect(p.zeile(Leistung.riester).zusaetzlich, 0);
    });

    test('ohne Kinder entfallen Kindergeld, Kinderzuschlag und Bildung & Teilhabe', () {
      final p = pruefe(miete, grundlagen(kinder: 0));
      for (final leistung in [
        Leistung.kindergeld,
        Leistung.kinderzuschlag,
        Leistung.bildungTeilhabe,
      ]) {
        expect(p.zeile(leistung).status, Zuschussstatus.entfaellt, reason: leistung.name);
        expect(p.zeile(leistung).statustext, '–');
        expect(p.zeile(leistung).zusaetzlich, 0);
      }
      expect(p.haushaltsmitglieder, 2);
      expect(p.kinderzuschlag, 0);
      // Riester ohne Kinderzulage.
      expect(p.zeile(Leistung.riester).jahr, 175);
    });

    test('ohne Arbeitnehmer entfallen Riester-Zulage und Sparzulage', () {
      final p = pruefe(miete, grundlagen(arbeitnehmer: 0));
      expect(p.zeile(Leistung.riester).status, Zuschussstatus.entfaellt);
      expect(p.zeile(Leistung.riester).jahr, 0);
      final sparzulage = p.zeile(Leistung.sparzulage);
      expect(sparzulage.status, Zuschussstatus.entfaellt);
      expect((sparzulage.monat, sparzulage.jahr), (null, 0));
      expect(p.zeile(Leistung.wohnungsbaupraemie).statustext, '● möglich');
    });

    test('über den Einkommensgrenzen gibt es weder Sparzulage noch Wohnungsbauprämie', () {
      Zuschusspruefung mit(double zvE) => pruefe(miete, grundlagen(zuVersteuerndesEinkommen: zvE));
      expect(mit(70000).zeile(Leistung.wohnungsbaupraemie).statustext, '● möglich');
      expect(mit(70000.01).zeile(Leistung.wohnungsbaupraemie).statustext, '✖ Einkommen zu hoch');
      expect(mit(80000).zeile(Leistung.sparzulage).statustext, '● möglich');
      expect(mit(80000.01).zeile(Leistung.sparzulage).statustext, '✖ Einkommen zu hoch');
    });

    /// Status, Betrag im Monat und im Jahr und was zusätzlich zählt.
    (String, double?, double?, double) kurz(Zuschusspruefung p, Leistung leistung) {
      final z = p.zeile(leistung);
      return (z.statustext, z.monat, z.jahr, z.zusaetzlich);
    }

    test('Sparzulage: je Arbeitnehmer 80 € für Fonds und 43 € fürs Bausparen', () {
      expect(pruefe(miete).fondsHoechstbetrag, 400);
      for (final (arbeitnehmer, jahr) in [(1, 123.0), (2, 246.0)]) {
        expect(
          kurz(pruefe(miete, grundlagen(arbeitnehmer: arbeitnehmer)), Leistung.sparzulage),
          ('● möglich', null, jahr, 0),
        );
      }

      // Jeder Vertrag wird für sich auf volle Euro aufgerundet.
      Zuschusspruefung mitWerten(Map<String, double> werte) => Zuschusspruefung.berechne(
            eingaben: miete,
            grundlagen: grundlagen(),
            parameter: Parametersatz(2026, {
              for (final p in steuerparameter2026) p.schluessel: werte[p.schluessel] ?? p.wert,
            }),
          );
      expect(mitWerten({'P_VLFonds': 0.2001}).zeile(Leistung.sparzulage).jahr, 81 + 43);
      // Der Parameter gilt nur fürs Bausparen: 9 % von 500 € sind genau 45 €.
      expect(mitWerten({'P_VLMax': 500}).zeile(Leistung.sparzulage).jahr, 80 + 45);
    });

    group('zwei Erklärungen', () {
      Zuschusspruefung mit(double zvE1, double zvE2, {int an1 = 1, int an2 = 1}) => pruefe(
            miete,
            grundlagen(erklaerungen: [
              (zuVersteuerndesEinkommen: zvE1, koepfe: 1, arbeitnehmer: an1),
              (zuVersteuerndesEinkommen: zvE2, koepfe: 1, arbeitnehmer: an2),
            ]),
          );

      test('jede Person wird mit ihrem eigenen Einkommen geprüft', () {
        // Zusammen lägen sie mit 61.000 € über beiden Grenzen.
        final eine = mit(41000, 20000);
        expect(
          kurz(eine, Leistung.sparzulage),
          ('● möglich für eine Person', null, 123, 0),
        );
        expect(
          kurz(eine, Leistung.wohnungsbaupraemie),
          ('● möglich für eine Person', 70 / 12, 70, 70 / 12),
        );
        expect(kurz(mit(20000, 41000), Leistung.sparzulage), kurz(eine, Leistung.sparzulage));

        final beide = mit(30000, 20000);
        expect(kurz(beide, Leistung.sparzulage), ('● möglich', null, 246, 0));
        expect(
          kurz(beide, Leistung.wohnungsbaupraemie),
          ('● möglich', 140 / 12, 140, 140 / 12),
        );

        final keine = mit(41000, 50000);
        expect(kurz(keine, Leistung.sparzulage), ('✖ Einkommen zu hoch', null, 246, 0));
        expect(
          kurz(keine, Leistung.wohnungsbaupraemie),
          ('✖ Einkommen zu hoch', 140 / 12, 140, 0),
        );
        // Riester zählt beide Arbeitnehmer, unabhängig vom Einkommen.
        expect(keine.zeile(Leistung.riester).jahr, 2 * 175 + 2 * 300);
      });

      test('genau auf der Grenze ist es noch möglich', () {
        expect(mit(40000, 90000).zeile(Leistung.sparzulage).jahr, 123);
        expect(
          mit(40000.01, 90000).zeile(Leistung.sparzulage).statustext,
          '✖ Einkommen zu hoch',
        );
        expect(mit(35000, 90000).zeile(Leistung.wohnungsbaupraemie).jahr, 70);
        expect(
          mit(35000.01, 90000).zeile(Leistung.wohnungsbaupraemie).statustext,
          '✖ Einkommen zu hoch',
        );
      });

      test('bei der Sparzulage zählt nur, wer Arbeitnehmer ist', () {
        // Der Rentner unter der Grenze macht sie für den anderen nicht möglich.
        expect(
          kurz(mit(45000, 15000, an2: 0), Leistung.sparzulage),
          ('✖ Einkommen zu hoch', null, 123, 0),
        );
        // Der einzige Arbeitnehmer erfüllt sie: kein Zusatz „für eine Person“.
        expect(
          kurz(mit(30000, 90000, an2: 0), Leistung.sparzulage),
          ('● möglich', null, 123, 0),
        );
        expect(
          mit(30000, 20000, an1: 0, an2: 0).zeile(Leistung.sparzulage).status,
          Zuschussstatus.entfaellt,
        );
      });
    });

    group('Grundlagen aus der Steuerschätzung', () {
      Zuschussgrundlagen aus(
        Steuerform form,
        (String, String) personenstatus, {
        Personenangaben person2 = const Personenangaben(),
      }) =>
          Zuschussgrundlagen.aus(
            steuer: Steuerschaetzung.berechne(
              haushalt: Haushaltsangaben(steuerjahr: 2026, form: form),
              person1: const Personenangaben(bruttolohn: 30000),
              person2: person2,
              belege: const [],
              parameter: parameter,
            ),
            rente: rentenplanungAus(mappe),
            personenstatus: personenstatus,
            einnahmen: const [],
            riesterjahre: const {},
            kredite: const [],
          );
      const beide = (statusArbeitnehmer, statusArbeitnehmer);
      // 30.000 € abzüglich 1.230 € und 36 € je Person der Erklärung.
      const zvE = 30000.0 - 1230 - 36;

      test('eine Gruppe je Erklärung, auch wenn sie in der Schätzung nicht zählt', () {
        for (final form in [Steuerform.unverheiratet, Steuerform.einzeln]) {
          final g = aus(form, beide);
          expect(g.erklaerungen, [
            (zuVersteuerndesEinkommen: zvE, koepfe: 1, arbeitnehmer: 1),
            (zuVersteuerndesEinkommen: 0.0, koepfe: 1, arbeitnehmer: 1),
          ]);
          expect(g.arbeitnehmer, 2);
          expect(pruefe(miete, g).zeile(Leistung.wohnungsbaupraemie).jahr, 140);
        }
        expect(aus(Steuerform.zusammen, beide).erklaerungen, [
          (zuVersteuerndesEinkommen: zvE - 36, koepfe: 2, arbeitnehmer: 2),
        ]);
      });

      test('der Status gehört zur Person ihrer Erklärung', () {
        List<int> arbeitnehmer(Steuerform form, (String, String) status) =>
            [for (final e in aus(form, status).erklaerungen) e.arbeitnehmer];
        const erste = (statusArbeitnehmer, 'Rentner');
        const zweite = ('Rentner', statusArbeitnehmer);
        expect(arbeitnehmer(Steuerform.unverheiratet, erste), [1, 0]);
        expect(arbeitnehmer(Steuerform.unverheiratet, zweite), [0, 1]);
        expect(arbeitnehmer(Steuerform.zusammen, zweite), [1]);
        expect(arbeitnehmer(Steuerform.allein, erste), [1]);
        expect(arbeitnehmer(Steuerform.allein, zweite), [0]);
      });

      test('eine Person allein: Person 2 zählt nirgends mit', () {
        final g = aus(
          Steuerform.allein,
          beide,
          person2: const Personenangaben(bruttolohn: 90000),
        );
        expect(g.erklaerungen, [
          (zuVersteuerndesEinkommen: zvE, koepfe: 1, arbeitnehmer: 1),
        ]);
        final p = pruefe(miete, g);
        expect(kurz(p, Leistung.sparzulage), ('● möglich', null, 123, 0));
        expect(p.zeile(Leistung.wohnungsbaupraemie).jahr, 70);
        expect(p.zeile(Leistung.riester).jahr, 175);
      });
    });

    test('Alleinerziehende: Freibetrag, Entlastungsbetrag und niedrigeres Mindesteinkommen', () {
      const allein = Zuschusseingaben(
        mietenstufe: 'III',
        erwachsene: 1,
        bruttokaltmiete: 800,
        heizkosten: 150,
        alleinerziehend: true,
        schwerbehinderte: 1,
        unterhalt: 600,
      );
      const teilzeit = Einkommensangaben(bruttolohn: 8400, werbungskosten: 1230);
      final p = pruefe(allein, grundlagen(person1: teilzeit, nettoeinkommen: 650));
      expect(p.freibetraege, 1800 + 1320 + 600);
      // 8.400 − 1.230 = 7.170; nur der Abzug für die Krankenversicherung: 6.453.
      expect(p.person1.pauschalabzug, closeTo(0.1, 1e-12));
      expect(p.gesamteinkommen, closeTo((6453 - 3720) / 12, 1e-9));
      expect(p.zeile(Leistung.entlastungsbetrag).statustext, '✔ in Steuerklasse II / Erklärung');
      expect(p.zeile(Leistung.entlastungsbetrag).jahr, 4260 + 240);
      expect(p.zeile(Leistung.entlastungsbetrag).zusaetzlich, 0);
      // 700 € brutto im Monat reichen Alleinerziehenden (600 €), Paaren nicht (900 €).
      expect(p.mindesteinkommenErreicht, isTrue);
      expect(p.elternbedarf, closeTo(563 + 950 / 3, 1e-9));
      const paar = Zuschusseingaben(mietenstufe: 'III', bruttokaltmiete: 800, heizkosten: 150);
      final ohne = pruefe(paar, grundlagen(person1: teilzeit, nettoeinkommen: 650));
      expect(ohne.mindesteinkommenErreicht, isFalse);
      expect(
        ohne.zeile(Leistung.kinderzuschlag).statustext,
        '✖ Mindesteinkommen nicht erreicht',
      );
      expect(ohne.zeile(Leistung.kinderzuschlag).zusaetzlich, 0);
    });

    test('Eigenheim: Belastung statt Miete, Kapitaldienst aus den Krediten', () {
      const haus = Zuschusseingaben(
        mietenstufe: 'III',
        heizkosten: 180,
        wohnform: wohnformEigenheim,
        wohnflaeche: 100,
        zinsen: 300,
        tilgung: 200,
        grundsteuer: 600,
        verwaltungskosten: 25,
        kalteNebenkosten: 140,
      );
      final vonHand = pruefe(haus);
      expect(vonHand.kapitaldienstAusKrediten, isFalse);
      expect(vonHand.pauschale, 300);
      expect(vonHand.belastung, 300 + 200 + 50 + 25 + 300);
      expect(vonHand.wohngeld.miete, 875);
      expect(vonHand.wohngeld.eigenheim, isTrue);
      // Für den Bedarf zählen Zinsen, Grundsteuer und Nebenkosten – nicht die Tilgung.
      expect(vonHand.unterkunftskosten, 300 + 50 + 25 + 140);
      expect(
        vonHand.zeile(Leistung.heizungstausch).statustext,
        '● prüfen – vor Auftragsvergabe beantragen',
      );
      expect(vonHand.zeile(Leistung.sanierung).statustext, '● möglich bei Sanierung');

      final ausKrediten = pruefe(haus, grundlagen(kapitaldienst: (zinsen: 410, tilgung: 390)));
      expect(ausKrediten.kapitaldienstAusKrediten, isTrue);
      expect(ausKrediten.belastung, 410 + 390 + 50 + 25 + 300);
      expect(pruefe(miete).zeile(Leistung.heizungstausch).status, Zuschussstatus.entfaellt);
    });

    test('nur laufende Kredite, die nicht dem Konsum dienen, zählen zum Kapitaldienst', () {
      final mappeGrundlagen = pruefung.grundlagen;
      expect(mappeGrundlagen.kapitaldienst, isNull);
      expect(mappeGrundlagen.arbeitnehmer, 1);
      expect(mappeGrundlagen.kindergeldErfasst, isTrue);
      expect(mappeGrundlagen.riesterjahre, isEmpty);

      final g = Zuschussgrundlagen.aus(
        steuer: steuerschaetzungAus(mappe),
        rente: rentenplanungAus(mappe),
        personenstatus: const ('Rentner', 'Rentner mit Job'),
        einnahmen: const [
          (kategorie: 'Gehalt', bezeichnung: 'Gehalt', monatlich: 2000),
          (kategorie: 'Sonstiges', bezeichnung: 'Kindergeld', monatlich: 500),
          (kategorie: 'Rente', bezeichnung: 'Rente', monatlich: 900),
        ],
        riesterjahre: const {2025},
        kredite: const [
          (verwendung: 'Baufinanzierung', laeuft: true, zinsen: 400, tilgung: 350),
          (verwendung: 'Modernisierung', laeuft: true, zinsen: 30, tilgung: 120),
          (verwendung: 'Baufinanzierung', laeuft: false, zinsen: 99, tilgung: 99),
          (verwendung: verwendungKonsum, laeuft: true, zinsen: 20, tilgung: 80),
        ],
      );
      expect(g.kapitaldienst, (zinsen: 430.0, tilgung: 470.0));
      expect(g.arbeitnehmer, 0);
      expect(g.kindergeldErfasst, isFalse);
      expect(g.riesterjahre, {2025});
      expect(g.nettoeinkommen, 2900);
    });

    test('Grundsicherung im Alter: nur wenn die Renten unter dem Bedarf liegen', () {
      const rentner = Einkommensangaben(renten: 14400);
      Zuschusspruefung mit(double rentenNetto) => pruefe(
            miete,
            grundlagen(
              kinder: 0,
              person1: rentner,
              arbeitnehmer: 0,
              rentenBrutto: 1200,
              rentenNetto: rentenNetto,
            ),
          );
      // Bedarf: 2 × 506 + 800 + 150 = 1.962.
      final knapp = mit(1070);
      expect(knapp.bedarfGrundsicherung, 1962);
      // Daneben wäre Wohngeld möglich; gezählt ist nur die höhere der beiden.
      expect(knapp.zeile(Leistung.wohngeld).zusaetzlich, 0);
      expect(
        knapp.zeile(Leistung.grundsicherung).statustext,
        '● entweder – oder mit Wohngeld',
      );
      expect(
        knapp.zeile(Leistung.grundsicherung).schaetzung!.statustext,
        '● prüfen – Sozialamt',
      );
      expect(knapp.zeile(Leistung.grundsicherung).zusaetzlich, 892);
      expect(knapp.zeile(Leistung.grundsicherung).monat, 892);
      expect(knapp.zeile(Leistung.grundrentenzuschlag).statustext, 'automatisch');
      expect(knapp.zeile(Leistung.rundfunkbeitrag).statustext, '● bei Grundsicherung möglich');
      expect(knapp.zeile(Leistung.sozialtarife).statustext, '● vor Ort prüfen');
      // Die Rente: 14.400 − 102 Pauschbetrag, 10 % Abzug für die Krankenversicherung.
      expect(knapp.person1.werbungskostenRente, 102);
      expect(knapp.gesamteinkommen, closeTo(14298 * 0.9 / 12, 1e-9));

      final gedeckt = mit(2000);
      expect(gedeckt.zeile(Leistung.grundsicherung).statustext, '✖ Bedarf gedeckt');
      expect(gedeckt.zeile(Leistung.grundsicherung).monat, 0);
      expect(gedeckt.zeile(Leistung.rundfunkbeitrag).statustext, '✖ nur bei Sozialleistungen');

      final ohne = mit(0);
      expect(ohne.zeile(Leistung.grundsicherung).status, Zuschussstatus.entfaellt);
      expect(ohne.zeile(Leistung.grundrentenzuschlag).status, Zuschussstatus.entfaellt);
      expect(ohne.zeile(Leistung.grundsicherung).zusaetzlich, 0);
    });

    test('das Szenario rechnet mit eigener Haushaltsgröße, Wohnform und eigenem Einkommen', () {
      const eingaben = Zuschusseingaben(
        mietenstufe: 'IV',
        bruttokaltmiete: 700,
        szenarioMitglieder: 1,
        szenarioEinkommen: 1100,
      );
      final p = pruefe(eingaben, grundlagen(rentenBrutto: 2500));
      expect(p.szenarioAusRenten, isFalse);
      expect(p.szenario.haushaltsmitglieder, 1);
      expect(p.szenario.mietenstufe, 'IV');
      expect(p.szenario.einkommen, 1100);
      expect(p.szenario.miete, 700);
      expect(p.szenario.status, Wohngeldstatus.anspruch);

      // Ohne eigenen Wert: nur die Renten, zwei Pauschbeträge, 10 % Abzug.
      const ohne = Zuschusseingaben(mietenstufe: 'IV', bruttokaltmiete: 700);
      final ausRenten = pruefe(ohne, grundlagen(rentenBrutto: 2500));
      expect(ausRenten.szenarioAusRenten, isTrue);
      expect(ausRenten.szenarioEinkommen, closeTo((30000 - 204) * 0.9 / 12, 0.005));
      expect(pruefe(ohne).szenarioEinkommen, 0);
    });

    test('ohne Angaben gibt es weder Einkommen noch Wohngeld', () {
      final p = pruefe(
        const Zuschusseingaben(),
        grundlagen(kinder: 0, person1: const Einkommensangaben(), arbeitnehmer: 0),
      );
      expect(p.hatEinkommen, isFalse);
      expect(p.gesamteinkommen, 0);
      expect(p.wohngeld.status, Wohngeldstatus.ohneWohnkosten);
      expect(p.zeile(Leistung.wohngeld).statustext, 'Wohnkosten fehlen');
      expect(p.zeile(Leistung.wohngeld).status, Zuschussstatus.entfaellt);
      expect(p.belastung, 0);
    });

    test('ein fehlender Parameter fällt schon beim Rechnen auf', () {
      final ohne = Parametersatz.ausSeed(
        2026,
        steuerparameter2026.where((p) => p.schluessel != 'P_WoPSatz'),
      );
      expect(
        () => Zuschusspruefung.berechne(
          eingaben: miete,
          grundlagen: grundlagen(),
          parameter: ohne,
        ),
        throwsStateError,
      );
    });
  });
}
