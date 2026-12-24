// Abgleich der Steuerschätzung mit den Blättern „Steuer“, „Steuerbelege“ und
// „Rente“ der Original-Finanzmappe.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

typedef _Personenwert = double Function(Personenergebnis person);

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('steuer') as Map<String, dynamic>;
  final zeilen = soll['zeilen'] as Map<String, dynamic>;
  final rente = (mappe.bereich('rente') as Map<String, dynamic>)['zeilen'] as Map<String, dynamic>;
  final p = Parametersatz.ausSeed(2026, steuerparameter2026);
  double zahl(Object? wert) => (wert as num).toDouble();
  Object? zelle(String zeile, String spalte) => (zeilen[zeile] as Map<String, dynamic>)[spalte];
  Matcher wie(Object? wert) => closeTo(zahl(wert), 1e-6);

  final s = steuerschaetzungAus(mappe);

  // Zeilen, die das Blatt je Person rechnet und für den Haushalt summiert.
  final jePerson = <String, _Personenwert>{
    'bruttolohn': (e) => e.angaben.bruttolohn,
    'aktivrente': (e) => e.aktivrente,
    'steuerpflichtigerLohn': (e) => e.steuerpflichtigerLohn,
    'lohnsteuer': (e) => e.angaben.lohnsteuer,
    'soli': (e) => e.angaben.solidaritaetszuschlag,
    'kirchensteuer': (e) => e.angaben.kirchensteuer,
    'rvArbeitnehmer': (e) => e.angaben.rvArbeitnehmer,
    'rvArbeitgeber': (e) => e.angaben.rvArbeitgeber,
    'kv': (e) => e.angaben.krankenversicherung,
    'pv': (e) => e.angaben.pflegeversicherung,
    'av': (e) => e.angaben.arbeitslosenversicherung,
    'entfernungspauschale': (e) => e.entfernungspauschale,
    'homeofficePauschale': (e) => e.homeofficePauschale,
    'weitereWerbungskosten': (e) => e.weitereWerbungskosten,
    'werbungskostenTatsaechlich': (e) => e.werbungskostenTatsaechlich,
    'werbungskostenAngesetzt': (e) => e.werbungskostenAngesetzt,
    'gewerkschaft': (e) => e.gewerkschaft,
    'einkuenfteLohn': (e) => e.einkuenfteLohn,
    'gesetzlicheRente': (e) => e.gesetzlicheRente,
    'rentenfreibetrag': (e) => e.rentenfreibetrag,
    'steuerpflichtigeRente': (e) => e.steuerpflichtigeRente,
    'betriebsrente': (e) => e.betriebsrente,
    'privateRente': (e) => e.privateRente,
    'steuerpflichtigePrivateRente': (e) => e.steuerpflichtigePrivateRente,
    'werbungskostenRente': (e) => e.werbungskostenRente,
    'einkuenfteRente': (e) => e.einkuenfteRente,
    'summeEinkuenfte': (e) => e.summeEinkuenfte,
    'altersvorsorge': (e) => e.altersvorsorge,
    'altersvorsorgeAbziehbar': (e) => e.altersvorsorgeAbziehbar,
    'basisKvPv': (e) => e.basisKvPv,
    'sonstigeVorsorge': (e) => e.sonstigeVorsorge,
    'vorsorgeAbziehbar': (e) => e.vorsorgeAbziehbar,
    'kirchensteuerGezahlt': (e) => e.kirchensteuerGezahlt,
    'spenden': (e) => e.spenden,
    'kinderbetreuung': (e) => e.kinderbetreuung,
    'schulgeld': (e) => e.schulgeld,
    'uebrigeSonderausgaben': (e) => e.uebrigeSonderausgaben,
    'sonderausgaben': (e) => e.sonderausgaben,
    'aussergewoehnlicheBelastungen': (e) => e.aussergewoehnlicheBelastungen,
    'zuVersteuerndesEinkommen': s.zuVersteuerndesEinkommenVon,
    'einkommensteuer': (e) => s.einkommensteuerVon(e).toDouble(),
  };

  // Zeilen, die es nur für den Haushalt gibt.
  final nurHaushalt = <String, double>{
    'kapitalertraege': s.haushalt.kapitalertraege,
    'sparerPauschbetrag': s.sparerPauschbetrag,
    'steuerpflichtigeKapitalertraege': s.steuerpflichtigeKapitalertraege,
    'abgeltungsteuer': s.abgeltungsteuer,
    'einbehalteneKapitalertragsteuer': s.haushalt.einbehalteneKapitalertragsteuer,
    'zumutbareBelastung': s.zumutbareBelastung,
    'abziehbareBelastungen': s.abziehbareBelastungen,
    'ermaessigung35a': s.ermaessigung35a,
    'festzusetzendeSteuer': s.festzusetzendeSteuer,
    'solidaritaetszuschlag': s.solidaritaetszuschlag,
    'kirchensteuerFestgesetzt': s.kirchensteuer,
    'steuerGesamt': s.steuerGesamt,
    'bereitsGezahlt': s.bereitsGezahlt,
    'ergebnisEinkommensteuer': s.ergebnisEinkommensteuer,
    'ergebnisKapital': s.ergebnisKapital,
    'erstattung': s.erstattung,
    'durchschnittssteuersatz': s.durchschnittssteuersatz,
  };

  // Eingaben und Texte, die eigene Prüfungen haben.
  const eigens = {
    'status',
    'regelaltersgrenzeErreicht',
    'kirchenmitglied',
    'entfernungKm',
    'arbeitstage',
    'homeofficeTage',
    'rentenmonate',
    'besteuerungsanteil',
    'rentenfreibetragBescheid',
    'ertragsanteil',
    'abgabepflicht',
  };

  group('Steuerschätzung der Finanzmappe', () {
    test('jede Zeile des Blatts wird geprüft', () {
      expect(
        {...jePerson.keys, ...nurHaushalt.keys, ...eigens},
        zeilen.keys.toSet(),
      );
      expect(s.steuerjahr, mappe.name('Steuerjahr'));
    });

    test('die Spalten beider Personen stimmen Zeile für Zeile', () {
      for (final MapEntry(key: zeile, value: wert) in jePerson.entries) {
        for (final (spalte, person) in [('person1', s.person1), ('person2', s.person2)]) {
          final erwartet = zelle(zeile, spalte);
          // Leere Zellen rechnet das Blatt als null.
          expect(wert(person), wie(erwartet ?? 0), reason: '$zeile $spalte');
        }
      }
    });

    test('die Spalte Haushalt summiert beide Personen', () {
      for (final MapEntry(key: zeile, value: wert) in jePerson.entries) {
        final erwartet = zelle(zeile, 'haushalt');
        // Zu versteuerndes Einkommen und Steuer des Haushalts sind keine Summen.
        if (erwartet == null || zeile == 'zuVersteuerndesEinkommen' || zeile == 'einkommensteuer') {
          continue;
        }
        expect(s.summe(wert), wie(erwartet), reason: zeile);
      }
      expect(s.summeEinkuenfte, wie(zelle('summeEinkuenfte', 'haushalt')));
      expect(s.sonderausgaben, wie(zelle('sonderausgaben', 'haushalt')));
      expect(
        s.aussergewoehnlicheBelastungen,
        wie(zelle('aussergewoehnlicheBelastungen', 'haushalt')),
      );
    });

    test('Kapitalerträge, Belastungen und Steuerberechnung des Haushalts', () {
      for (final MapEntry(key: zeile, value: wert) in nurHaushalt.entries) {
        expect(wert, wie(zelle(zeile, 'haushalt')), reason: zeile);
      }
    });

    test('Testfälle 6 und 7 der Spezifikation', () {
      expect(s.zuVersteuerndesEinkommen, closeTo(48609.20, 1e-6));
      expect(s.zuVersteuerndesEinkommen, wie(zelle('zuVersteuerndesEinkommen', 'haushalt')));
      expect(s.einkommensteuerTarif, zelle('einkommensteuer', 'haushalt'));
      expect(s.erstattung, closeTo(4621.25, 1e-6));
      expect(s.erstattung.round(), 4621);
    });

    test('Regelaltersgrenze, Rentenmonate und Besteuerungsanteil', () {
      for (final (spalte, person) in [('person1', s.person1), ('person2', s.person2)]) {
        expect(
          person.regelaltersgrenzeErreicht,
          zelle('regelaltersgrenzeErreicht', spalte) == 'Ja',
          reason: spalte,
        );
        expect(person.rentenmonate, zelle('rentenmonate', spalte), reason: spalte);
        final anteil = zelle('besteuerungsanteil', spalte);
        expect(person.besteuerungsanteil, anteil == null ? isNull : wie(anteil), reason: spalte);
      }
      // Markus arbeitet noch, Petra bezieht das ganze Jahr Rente und arbeitet weiter.
      expect((s.person1.rentenmonate, s.person2.rentenmonate), (0, 12));
      expect(s.person2.aktivrente, 24000);
    });

    test('Abgabepflicht und Frist', () {
      final pflicht = pruefePflicht(s.erklaerungen.single);
      expect(
        pflicht.lage == Pflichtlage.pflicht,
        (zelle('abgabepflicht', 'haushalt') as String).startsWith('⚠'),
      );
      expect(pflicht.lage, Pflichtlage.pflicht);
      expect(pflicht.gruende, [Pflichtgrund.nebeneinkuenfte]);
      // Gewollt anders als die Mappe: Der 31.07.2027 ist ein Samstag, die Frist endet am Montag.
      final termin = (mappe.bereich('termine') as Map<String, dynamic>)['steuererklaerung'];
      expect(datumAus(termin['datum']), DateTime.utc(2027, 7, 31));
      expect(
        abgabefrist(steuerjahr: s.steuerjahr, lage: pflicht.lage),
        DateTime.utc(2027, 8, 2),
      );
    });
  });

  group('Steuerbelege der Finanzmappe', () {
    final belege = steuerbelegeAus(mappe);

    test('Absetzbar, Bereich, Anlage und Steuerjahr jeder Zeile', () {
      final excel = mappe.zeilen('tblSteuerbelege');
      expect(belege, hasLength(excel.length));
      for (final (i, z) in excel.indexed) {
        final b = belege[i];
        expect(b.absetzbar, wie(z['Absetzbar']), reason: b.beschreibung);
        expect(b.bereich?.bezeichnung, z['Bereich'], reason: b.beschreibung);
        expect(b.anlage, z['Anlage'], reason: b.beschreibung);
        expect(b.steuerjahr, z['Steuerjahr'], reason: b.beschreibung);
      }
    });

    test('Anzahl und Summe je Bereich wie neben der Tabelle', () {
      final sollSummen = (soll['belegsummen'] as List).cast<Map<String, dynamic>>();
      final summen = s.belege.summen;
      expect([for (final x in summen) x.bereich.bezeichnung], [for (final x in sollSummen) x['bereich']]);
      for (final (i, x) in sollSummen.indexed) {
        expect(summen[i].anzahl, x['belege'], reason: '${x['bereich']}');
        expect(summen[i].absetzbar, wie(x['absetzbar']), reason: '${x['bereich']}');
      }
      expect(s.belege.fehlendeBelege, soll['fehlendeBelege']);
    });

    test('gemeinsame Belege zählen je zur Hälfte', () {
      final a = Belegauswertung(belege, 2026);
      // Zwei Spenden: 150 € gemeinsam, 50 € von Person 2.
      expect(a.anteil(Steuerbereich.spenden, Belegperson.person1), 75);
      expect(a.anteil(Steuerbereich.spenden, Belegperson.person2), 125);
      expect(a.summe(Steuerbereich.spenden), 200);
    });

    test('jede Kategorie der Mappe hat einen bekannten Bereich', () {
      expect(steuerkategorienliste, hasLength(mappe.zeilen('tblSteuerKat').length));
      for (final z in mappe.zeilen('tblSteuerKat')) {
        final k = steuerkategorie(z['Steuerkategorie'] as String)!;
        expect(k.bereich.bezeichnung, z['Bereich']);
        expect(k.anlage, z['Anlage']);
      }
      expect(steuerkategorie('Gibt es nicht'), isNull);
    });
  });

  group('Rentenbeginn und Rentenbeiträge der Finanzmappe', () {
    Object? r(String zeile, String spalte) => (rente[zeile] as Map<String, dynamic>)[spalte];

    test('Regelaltersgrenze und Beginn der Regelaltersrente', () {
      for (final spalte in ['person1', 'person2']) {
        final geburtsdatum = datumAus(r('geburtsdatum', spalte))!;
        expect(regelaltersgrenzeMonate(geburtsdatum), r('regelaltersgrenzeMonate', spalte));
        expect(regelaltersrenteAb(geburtsdatum), datumAus(r('regelaltersrenteAb', spalte)));
      }
    });

    test('Besteuerungsanteil nach dem Jahr des Rentenbeginns', () {
      for (final spalte in ['person1', 'person2']) {
        final jahr = (r('jahrRentenbeginn', spalte) as num).toInt();
        expect(besteuerungsanteil(jahr), wie(r('besteuerungsanteil', spalte)));
      }
      for (final z in mappe.zeilen('tblBestAnteil')) {
        expect(besteuerungsanteil((z['Rentenbeginn'] as num).toInt()), wie(z['Anteil']));
      }
      // Außerhalb der Tabelle gilt ihr Rand.
      expect(besteuerungsanteil(1998), 0.5);
      expect(besteuerungsanteil(2070), 1);
    });

    test('Kranken- und Pflegeversicherung auf die gesetzliche Rente', () {
      final kinder = (soll['kinder'] as num).toInt();
      for (final spalte in ['person1', 'person2']) {
        final monatsrente = zahl(r('gesetzlicheRente', spalte));
        expect(
          krankenversicherungRentner(monatsrente, p),
          wie(r('krankenversicherung', spalte)),
        );
        expect(
          pflegeversicherungRentner(monatsrente, p, kinder: kinder),
          wie(r('pflegeversicherung', spalte)),
        );
      }
    });
  });

  group('Steuerschätzung jenseits der Beispieldaten', () {
    Steuerschaetzung rechne({
      Personenangaben person1 = const Personenangaben(),
      Personenangaben person2 = const Personenangaben(),
      bool zusammen = false,
      int kinder = 0,
      double kapitalertraege = 0,
      double kapitalertragsteuer = 0,
      List<Steuerbeleg> belege = const [],
      int steuerjahr = 2026,
    }) =>
        Steuerschaetzung.berechne(
          haushalt: Haushaltsangaben(
            steuerjahr: steuerjahr,
            zusammenveranlagung: zusammen,
            kinder: kinder,
            kapitalertraege: kapitalertraege,
            einbehalteneKapitalertragsteuer: kapitalertragsteuer,
          ),
          person1: person1,
          person2: person2,
          belege: belege,
          parameter: p,
        );

    Steuerbeleg beleg(String kategorie, double betrag,
            {Belegperson person = Belegperson.person1, int jahr = 2026, double erstattung = 0}) =>
        Steuerbeleg(
          datum: DateTime.utc(jahr, 5, 1),
          beschreibung: kategorie,
          kategorie: kategorie,
          person: person,
          betrag: betrag,
          erstattung: erstattung,
        );

    test('ohne Angaben ist alles null und die Abgabe freiwillig', () {
      final leer = rechne();
      expect(leer.zuVersteuerndesEinkommen, 0);
      expect(leer.steuerGesamt, 0);
      expect(leer.erstattung, 0);
      expect(leer.durchschnittssteuersatz, 0);
      expect(leer.kirchensteuer, 0);
      for (final e in leer.erklaerungen) {
        final lage = pruefePflicht(e).lage;
        expect(lage, Pflichtlage.keinGrund);
        expect(abgabefrist(steuerjahr: 2026, lage: lage), DateTime.utc(2030, 12, 31));
      }
    });

    test('zwei Erklärungen: Grundtarif je Person, jede mit eigenem Sparer-Pauschbetrag', () {
      const lohn = Personenangaben(bruttolohn: 60000, lohnsteuer: 11000);
      final einzeln = rechne(person1: lohn, kapitalertraege: 1500);
      // 60.000 € abzüglich Pauschbetrag 1.230 € und Sonderausgaben-Pauschbetrag 36 €. Person 2
      // hat keine eigenen Angaben; ihre Erklärung zählt nicht.
      expect(einzeln.zuVersteuerndesEinkommen, 60000 - 1230 - 36);
      expect(einzeln.zuVersteuerndesEinkommenVon(einzeln.person1), 60000 - 1230 - 36);
      expect(
        einzeln.einkommensteuerTarif,
        einzeln.einkommensteuerVon(einzeln.person1) + einzeln.einkommensteuerVon(einzeln.person2),
      );
      expect(einzeln.sparerPauschbetrag, 1000);
      // Die Hälfte von Person 1, 750 €, liegt unter ihrem Pauschbetrag.
      expect(einzeln.steuerpflichtigeKapitalertraege, 0);
      expect(einzeln.abgeltungsteuer, 0);
      expect(einzeln.ergebnisKapital, 0);

      // Zusammen veranlagt zahlt derselbe Haushalt weniger.
      final zusammen = rechne(person1: lohn, zusammen: true, kapitalertraege: 1500);
      expect(zusammen.einkommensteuerTarif, lessThan(einzeln.einkommensteuerTarif));
      expect(zusammen.sparerPauschbetrag, 2000);
      expect(zusammen.ergebnisKapital, 0);
    });

    test('Werbungskosten: Pauschbetrag als Minimum, Arbeitslohn als Obergrenze', () {
      final wenig = rechne(person1: const Personenangaben(bruttolohn: 800));
      expect(wenig.person1.werbungskostenAngesetzt, 800);
      expect(wenig.person1.einkuenfteLohn, 0);

      final viel = rechne(
        person1: const Personenangaben(
          bruttolohn: 40000,
          entfernungKm: 30,
          arbeitstage: 200,
          homeofficeTage: 250,
        ),
      );
      // 30 km × 200 Tage × 0,38 € und die gedeckelte Homeoffice-Pauschale.
      expect(viel.person1.entfernungspauschale, closeTo(2280, 1e-9));
      expect(viel.person1.homeofficePauschale, 1260);
      expect(viel.person1.werbungskostenAngesetzt, closeTo(3540, 1e-9));
    });

    test('Aktivrente gilt nur für Rentner mit Job ab der Regelaltersgrenze', () {
      Personenangaben person(String status, DateTime? regelaltersrente) => Personenangaben(
            status: status,
            regelaltersrenteAb: regelaltersrente,
            bruttolohn: 30000,
          );
      final erreicht = DateTime.utc(2026, 12, 1);
      final spaeter = DateTime.utc(2027, 1, 1);
      expect(rechne(person1: person(statusRentnerMitJob, erreicht)).person1.aktivrente, 24000);
      expect(rechne(person1: person(statusRentnerMitJob, spaeter)).person1.aktivrente, 0);
      expect(rechne(person1: person(statusRentnerMitJob, null)).person1.aktivrente, 0);
      expect(rechne(person1: person('Arbeitnehmer', erreicht)).person1.aktivrente, 0);
      // Kleiner Lohn bleibt ganz steuerfrei.
      final klein = rechne(
        person1: Personenangaben(
          status: statusRentnerMitJob,
          regelaltersrenteAb: erreicht,
          bruttolohn: 9000,
        ),
      );
      expect(klein.person1.aktivrente, 9000);
      expect(klein.person1.steuerpflichtigerLohn, 0);
      expect(klein.person1.werbungskostenAngesetzt, 0);
    });

    test('Rentenmonate im Jahr des Rentenbeginns, davor und danach', () {
      int monate(DateTime? beginn) => rechne(
            person1: Personenangaben(rentenbeginn: beginn, gesetzlicheRente: 1000),
          ).person1.rentenmonate;
      expect(monate(null), 0);
      expect(monate(DateTime.utc(2027, 1, 1)), 0);
      expect(monate(DateTime.utc(2026, 12, 1)), 1);
      expect(monate(DateTime.utc(2026, 4, 1)), 9);
      expect(monate(DateTime.utc(2026, 1, 1)), 12);
      expect(monate(DateTime.utc(2019, 7, 1)), 12);
    });

    test('Rentenfreibetrag: geschätzt oder laut Steuerbescheid', () {
      Personenergebnis rentner({double? bescheid}) => rechne(
            person1: Personenangaben(
              rentenbeginn: DateTime.utc(2020, 1, 1),
              gesetzlicheRente: 1500,
              privateRente: 200,
              ertragsanteil: 0.18,
              rentenfreibetragBescheid: bescheid,
            ),
          ).person1;
      // Rentenbeginn 2020: 80 % steuerpflichtig, 20 % von 18.000 € bleiben frei.
      final geschaetzt = rentner();
      expect(geschaetzt.besteuerungsanteil, 0.8);
      expect(geschaetzt.rentenfreibetrag, 3600);
      expect(geschaetzt.steuerpflichtigeRente, 14400);
      expect(geschaetzt.steuerpflichtigePrivateRente, 432);
      expect(geschaetzt.werbungskostenRente, 102);
      expect(geschaetzt.einkuenfteRente, 14400 + 432 - 102);

      expect(rentner(bescheid: 3111).rentenfreibetrag, 3111);
      expect(rentner(bescheid: 0).rentenfreibetrag, 3600);
    });

    test('nur Rente: Pflicht erst über dem Grundfreibetrag', () {
      Steuerschaetzung rentner(double monatsrente) => rechne(
            person1: Personenangaben(
              rentenbeginn: DateTime.utc(2015, 1, 1),
              gesetzlicheRente: monatsrente,
            ),
          );
      Pflichtlage lage(Steuerschaetzung s) => pruefePflicht(s.erklaerungen.first).lage;
      expect(lage(rentner(1000)), Pflichtlage.keinGrund);
      final hoch = rentner(2500);
      expect(hoch.zuVersteuerndesEinkommen, greaterThan(p.wert('P_GFB')));
      expect(lage(hoch), Pflichtlage.pflicht);
      // Montag, weil der 31.07.2027 ein Samstag ist.
      expect(abgabefrist(steuerjahr: 2026, lage: lage(hoch)), DateTime.utc(2027, 8, 2));
    });

    test('zumutbare Belastung nach Familienstand und Kinderzahl', () {
      const lohn = Personenangaben(bruttolohn: 61230);
      // Einkünfte genau 60.000 €; Krankheitskosten 5.000 €.
      Steuerschaetzung mit({required bool zusammen, required int kinder}) => rechne(
            person1: lohn,
            zusammen: zusammen,
            kinder: kinder,
            belege: [beleg('Krankheitskosten', 5000)],
          );
      double zumutbar(List<int> saetze) =>
          (15340 * saetze[0] + (51130 - 15340) * saetze[1] + (60000 - 51130) * saetze[2]) / 100;
      final fall = mit(zusammen: false, kinder: 0);
      expect(fall.summeEinkuenfte, 60000);
      expect(fall.zumutbareBelastung, zumutbar([5, 6, 7]).roundToDouble());
      expect(mit(zusammen: true, kinder: 0).zumutbareBelastung, zumutbar([4, 5, 6]).roundToDouble());
      expect(mit(zusammen: true, kinder: 2).zumutbareBelastung, zumutbar([2, 3, 4]).roundToDouble());
      expect(mit(zusammen: false, kinder: 3).zumutbareBelastung, zumutbar([1, 1, 2]).roundToDouble());
      expect(
        mit(zusammen: false, kinder: 3).abziehbareBelastungen,
        5000 - zumutbar([1, 1, 2]).roundToDouble(),
      );
    });

    test('Belege: nur das Steuerjahr zählt, Erstattungen mindern, Info bleibt außen vor', () {
      final s = rechne(
        person1: const Personenangaben(bruttolohn: 50000),
        belege: [
          beleg('Arbeitsmittel', 2000),
          beleg('Arbeitsmittel', 999, jahr: 2025),
          beleg('Fortbildung', 600, erstattung: 900),
          beleg('Riester-Beiträge', 1200),
          beleg('Unbekannte Kategorie', 500),
          beleg('Spenden & Mitgliedsbeiträge', 300, person: Belegperson.gemeinsam),
        ],
      );
      expect(s.belege.belege, hasLength(5));
      expect(s.person1.weitereWerbungskosten, 2000);
      expect(s.person1.spenden, 150);
      expect(s.person2.spenden, 150);
      expect(s.belege.summe(Steuerbereich.info), 1200);
      expect(s.belege.summen.map((x) => x.bereich), isNot(contains(Steuerbereich.info)));
      // Die unbekannte Kategorie hat keinen Bereich und zählt nirgends.
      expect(s.belege.belege.where((b) => b.bereich == null), hasLength(1));
    });

    test('§ 35a: 20 % der Kosten, je Art gedeckelt, nie mehr als die Steuer', () {
      const lohn = Personenangaben(bruttolohn: 80000);
      final s = rechne(
        person1: lohn,
        belege: [
          beleg('Haushaltsnahe Dienstleistungen', 30000),
          beleg('Handwerkerleistungen (Arbeitskosten)', 2000, person: Belegperson.gemeinsam),
        ],
      );
      // Bei zwei Erklärungen zählt je Person der halbe Höchstbetrag und die Hälfte der
      // gemeinsamen Kosten; Person 2 hat keine eigenen Angaben und zählt nicht.
      expect(s.ermaessigung35a, 2000 + 200);
      expect(s.festzusetzendeSteuer, s.einkommensteuerTarif - 2200);

      final wenigSteuer = rechne(
        person1: const Personenangaben(bruttolohn: 16000),
        belege: [beleg('Haushaltsnahe Dienstleistungen', 30000)],
      );
      expect(wenigSteuer.einkommensteuerTarif, lessThan(4000));
      expect(wenigSteuer.festzusetzendeSteuer, 0);
    });

    test('Solidaritätszuschlag: Freigrenze, Milderungszone und voller Satz', () {
      Steuerschaetzung mitLohn(double lohn, {bool zusammen = false}) =>
          rechne(person1: Personenangaben(bruttolohn: lohn), zusammen: zusammen);
      final unter = mitLohn(70000);
      expect(unter.festzusetzendeSteuer, lessThanOrEqualTo(20350));
      expect(unter.solidaritaetszuschlag, 0);

      final mild = mitLohn(95000);
      expect(mild.festzusetzendeSteuer, greaterThan(20350));
      expect(
        mild.solidaritaetszuschlag,
        closeTo((mild.festzusetzendeSteuer - 20350) * 0.119, 0.0051),
      );
      expect(mild.solidaritaetszuschlag, lessThan(mild.festzusetzendeSteuer * 0.055));

      final voll = mitLohn(300000);
      expect(voll.solidaritaetszuschlag, closeTo(voll.festzusetzendeSteuer * 0.055, 0.0051));

      // Zusammen veranlagt gilt die doppelte Freigrenze.
      final paar = mitLohn(150000, zusammen: true);
      expect(paar.festzusetzendeSteuer, inInclusiveRange(20350, 40700));
      expect(paar.solidaritaetszuschlag, 0);
    });

    test('Kirchensteuer nach dem Anteil der Mitglieder an den Einkünften', () {
      const mitglied = Personenangaben(bruttolohn: 60000, kirchenmitglied: true);
      const ohne = Personenangaben(bruttolohn: 60000);
      final beide = rechne(person1: mitglied, person2: mitglied, zusammen: true);
      expect(beide.kirchensteuer, closeTo(beide.festzusetzendeSteuer * 0.09, 0.0051));
      final einer = rechne(person1: mitglied, person2: ohne, zusammen: true);
      expect(einer.kirchensteuer, closeTo(einer.festzusetzendeSteuer * 0.09 / 2, 0.0051));
      expect(rechne(person1: ohne, person2: ohne, zusammen: true).kirchensteuer, 0);
    });

    test('Vorsorge: Arbeitgeberanteil mindert, sonstige Vorsorge füllt nur bis 1.900 € auf', () {
      final s = rechne(
        person1: const Personenangaben(
          bruttolohn: 20000,
          rvArbeitnehmer: 1860,
          rvArbeitgeber: 1860,
          krankenversicherung: 1000,
          pflegeversicherung: 300,
          arbeitslosenversicherung: 260,
        ),
        belege: [beleg('Sonstige Vorsorge (Haftpflicht, BU, Unfall)', 900)],
      ).person1;
      expect(s.altersvorsorge, 3720);
      expect(s.altersvorsorgeAbziehbar, 1860);
      // 96 % von 1.000 € plus Pflegeversicherung.
      expect(s.basisKvPv, 1260);
      expect(s.sonstigeVorsorge, 1160);
      expect(s.vorsorgeAbziehbar, 1900);
    });

    test('Regelaltersgrenze der Jahrgänge', () {
      int monate(int jahrgang) => regelaltersgrenzeMonate(DateTime.utc(jahrgang, 6, 15));
      expect(monate(1940), 780);
      expect(monate(1946), 780);
      expect(monate(1947), 781);
      expect(monate(1958), 792);
      expect(monate(1959), 794);
      expect(monate(1963), 802);
      expect(monate(1964), 804);
      expect(monate(1990), 804);
      // Am Monatsersten Geborene erreichen die Grenze einen Monat früher nicht – es zählt
      // der Monat nach dem Geburtstag.
      expect(regelaltersrenteAb(DateTime.utc(1964, 1, 1)), DateTime.utc(2031, 2, 1));
      expect(regelaltersrenteAb(DateTime.utc(1964, 1, 31)), DateTime.utc(2031, 2, 1));
    });
  });
}
