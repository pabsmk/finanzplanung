// Abgleich von Jahresabschluss und Mehrjahresübersicht mit den Blättern
// „Jahresabschluss“ und „Mehrjahresübersicht“ der Original-Finanzmappe.
import 'package:finanzplanung/domain/jahresabschluss/jahresabschluss.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('jahresabschluss') as Map<String, dynamic>;
  final sollWeitere = soll['weitere'] as Map<String, dynamic>;
  final sollVermoegen = soll['vermoegen'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();

  final kredite = kreditrechnungenAus(mappe);
  final abschluss = berechneJahresabschluss(
    plan: jahresplanAus(mappe),
    gesamtvermoegen: zahl(sollVermoegen['gesamt']),
    liquide: zahl(sollVermoegen['liquide']),
    schulden: zahl(sollVermoegen['schulden']),
    zinskosten: kredite.fold(0, (s, k) => s + k.stand.zinsenImPlanjahr),
    tilgung: kredite.fold(0, (s, k) => s + k.stand.tilgungImPlanjahr),
    steuerErgebnis: zahl(sollWeitere['steuer']),
    nebenkostenErgebnis: zahl(sollWeitere['nebenkosten']),
    versicherungsbeitraege: zahl(sollWeitere['versicherungen']),
    sparzieleAngespart:
        mappe.zeilen('tblSparziele').fold(0, (s, z) => s + zahl(z['Bereits gespart'])),
  );

  Jahreswerte ausZeile(Map<String, dynamic> z) => Jahreswerte(
        jahr: (z['Jahr'] as num).toInt(),
        einnahmen: zahl(z['Einnahmen']),
        ausgaben: zahl(z['Ausgaben']),
        gesamtvermoegen: zahl(z['Gesamtvermögen']),
        schulden: zahl(z['Schulden']),
        steuerErgebnis: zahl(z['Steuer-Ergebnis']),
        nebenkostenErgebnis: zahl(z['Nebenkosten-Ergebnis']),
        zinskosten: zahl(z['Zinskosten']),
        notiz: z['Notiz'] as String? ?? '',
      );

  group('Jahresabschluss der Finanzmappe', () {
    test('fünf Monate haben Ist-Daten', () {
      expect(abschluss.istMonate, soll['istMonate']);
      expect(abschluss.istMonate, mappe.name('JA_IstMonate'));
      expect(abschluss.istVollstaendig, isFalse);
      expect(abschluss.jahr, mappe.planjahr);
    });

    test('Plan, Ist, Abweichung und Archivwert jeder Zeile', () {
      final zeilen = soll['planIst'] as Map<String, dynamic>;
      expect(zeilen.keys, [for (final art in PlanIstArt.values) art.name]);
      for (final art in PlanIstArt.values) {
        final z = zeilen[art.name] as Map<String, dynamic>;
        final ist = abschluss.zeile(art);
        Matcher wie(Object? wert) => wert == null ? isNull : closeTo(zahl(wert), 1e-6);
        expect(ist.art, art);
        expect(ist.plan, wie(z['plan']), reason: '${art.name} Plan');
        expect(ist.ist, wie(z['ist']), reason: '${art.name} Ist');
        expect(ist.abweichung, wie(z['abweichung']), reason: '${art.name} Abweichung');
        expect(ist.fuerArchiv, wie(z['fuerArchiv']), reason: '${art.name} Archiv');
      }
    });

    test('Vermögen, Schulden und weitere Jahreswerte', () {
      expect(abschluss.nettovermoegen, closeTo(zahl(sollVermoegen['netto']), 1e-6));
      expect(abschluss.zinskosten, closeTo(zahl(sollWeitere['zinskosten']), 1e-6));
      expect(abschluss.tilgung, closeTo(zahl(sollWeitere['tilgung']), 1e-6));
      expect(abschluss.sparzieleAngespart, zahl(sollWeitere['sparziele']));
    });

    test('die Zeile des Planjahres stimmt mit der Mehrjahresübersicht überein', () {
      final z = mappe.zeilen('tblJahre').last;
      final j = abschluss.jahreswerte;
      expect(z['Status'], 'laufend');
      expect((j.jahr, j.laufend), (z['Jahr'], true));
      expect(j.einnahmen, closeTo(zahl(z['Einnahmen']), 1e-6));
      expect(j.ausgaben, closeTo(zahl(z['Ausgaben']), 1e-6));
      expect(j.saldo, closeTo(zahl(z['Saldo']), 1e-6));
      expect(j.sparquote, closeTo(zahl(z['Sparquote']), 1e-9));
      expect(j.gesamtvermoegen, zahl(z['Gesamtvermögen']));
      expect(j.schulden, zahl(z['Schulden']));
      expect(j.nettovermoegen, closeTo(zahl(z['Nettovermögen']), 1e-6));
      expect(j.steuerErgebnis, zahl(z['Steuer-Ergebnis']));
      expect(j.nebenkostenErgebnis, zahl(z['Nebenkosten-Ergebnis']));
      expect(j.zinskosten, closeTo(zahl(z['Zinskosten']), 1e-6));
    });

    test('eine von elf Aufgaben der Checkliste ist erledigt', () {
      final erledigt = [for (final z in mappe.zeilen('tblCheckliste')) z['Erledigt'] == 'Ja'];
      expect(erledigt, hasLength(11));
      expect(checklistenFortschritt(erledigt), closeTo(zahl(soll['fortschritt']), 1e-12));
      expect(checklistenFortschritt(erledigt), closeTo(zahl(mappe.name('JA_Fortschritt')), 1e-12));
    });
  });

  group('Mehrjahresübersicht der Finanzmappe', () {
    final zeilen = mappe.zeilen('tblJahre');
    final kennzahlen = soll['mehrjahre'] as Map<String, dynamic>;
    final u = berechneMehrjahresuebersicht(
      archiv: [
        for (final z in zeilen)
          if (z['Status'] == 'archiviert') ausZeile(z),
      ],
      laufend: abschluss.jahreswerte,
      inflation: zahl(kennzahlen['inflation']),
    );

    test('jede Zeile: Saldo, Sparquote, Nettovermögen und Veränderung', () {
      expect(u.jahre, hasLength(zeilen.length));
      for (final (i, z) in zeilen.indexed) {
        final j = u.jahre[i];
        final grund = 'Jahr ${z['Jahr']}';
        expect(j.werte.jahr, z['Jahr'], reason: grund);
        expect(j.werte.laufend, z['Status'] == 'laufend', reason: grund);
        expect(j.werte.saldo, closeTo(zahl(z['Saldo']), 1e-6), reason: grund);
        expect(j.werte.sparquote, closeTo(zahl(z['Sparquote']), 1e-9), reason: grund);
        expect(j.werte.nettovermoegen, closeTo(zahl(z['Nettovermögen']), 1e-6), reason: grund);
        expect(
          j.deltaNettovermoegen,
          z['Δ Nettovermögen'] == null ? isNull : closeTo(zahl(z['Δ Nettovermögen']), 1e-6),
          reason: grund,
        );
      }
    });

    test('Kennzahlen', () {
      expect(u.zeitraum, kennzahlen['zeitraum']);
      expect(u.durchschnittSparquote, closeTo(zahl(kennzahlen['sparquote']), 1e-9));
      expect(u.einkommenswachstum, closeTo(zahl(kennzahlen['einkommenswachstum']), 1e-9));
      expect(u.ausgabenwachstum, closeTo(zahl(kennzahlen['ausgabenwachstum']), 1e-9));
      expect(
        u.realesEinkommenswachstum,
        closeTo(zahl(kennzahlen['realesEinkommenswachstum']), 1e-9),
      );
      expect(u.nettoZuwachs, closeTo(zahl(kennzahlen['nettoZuwachs']), 1e-6));
      expect(u.nettoWachstum, closeTo(zahl(kennzahlen['nettoWachstum']), 1e-9));
      expect(u.bestesJahr, kennzahlen['bestesJahr']);
      expect(u.summeSteuer, closeTo(zahl(kennzahlen['summeSteuer']), 1e-6));
      expect(u.summeZinskosten, closeTo(zahl(kennzahlen['summeZinskosten']), 1e-6));
      expect(kennzahlen['ausgabenSchneller'], '✔ Nein');
      expect(u.ausgabenWachsenSchneller, isFalse);
    });
  });

  group('Grenzen des Jahresabschlusses', () {
    Jahresabschluss abschlussAus(Jahresplan plan) => berechneJahresabschluss(
          plan: plan,
          gesamtvermoegen: 10000,
          liquide: 4000,
          schulden: 2500,
          zinskosten: 100,
          tilgung: 900,
          sparzieleAngespart: 0,
        );
    const gehalt = [(monatlich: 3000.0, beginn: null, ende: null)];
    const miete = [(monatlich: 1000.0, beginn: null, ende: null)];
    final nachzahlung = [
      (faelligAm: DateTime.utc(2026, 3, 15), betrag: -240.0, beruecksichtigen: true),
    ];

    test('ohne Ist-Daten gibt es weder Ist noch Abweichung, archiviert wird der Plan', () {
      final a = abschlussAus(berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 500,
        einnahmen: gehalt,
        ausgaben: miete,
        abrechnungen: nachzahlung,
      ));
      expect(a.istMonate, 0);
      for (final z in a.planIst) {
        expect((z.ist, z.abweichung), (null, null), reason: z.art.name);
        expect(z.fuerArchiv, z.plan, reason: z.art.name);
      }
      expect(a.zeile(PlanIstArt.saldo).plan, 12 * 2000 - 240);
      expect(a.zeile(PlanIstArt.kontostand).plan, 500 + 12 * 2000 - 240);
      // Ohne Module für Steuer und Versicherungen bleiben deren Werte offen.
      expect((a.steuerErgebnis, a.nebenkostenErgebnis, a.versicherungsbeitraege), (null, null, null));
      final j = a.jahreswerte;
      expect((j.einnahmen, j.ausgaben, j.saldo), (36000 - 240, 12000, 24000 - 240));
      expect((j.nettovermoegen, j.steuerErgebnis), (7500, null));
    });

    test('die Abweichung vergleicht nur die Monate mit Ist-Daten', () {
      final a = abschlussAus(berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        einnahmen: gehalt,
        ausgaben: miete,
        abrechnungen: nachzahlung,
        buchungen: [
          (datum: DateTime.utc(2026, 1, 31), einnahme: true, betrag: 3100.0),
          (datum: DateTime.utc(2026, 1, 3), einnahme: false, betrag: 950.0),
          // Im März gibt es nur Ausgaben – der Monat zählt trotzdem.
          (datum: DateTime.utc(2026, 3, 20), einnahme: false, betrag: 1300.0),
        ],
      ));
      expect(a.istMonate, 2);
      final einnahmen = a.zeile(PlanIstArt.einnahmen);
      expect((einnahmen.ist, einnahmen.abweichung, einnahmen.fuerArchiv), (3100, -2900, 36000));
      final ausgaben = a.zeile(PlanIstArt.ausgaben);
      expect((ausgaben.ist, ausgaben.abweichung), (2250, 250));
      // Plan-Saldo von Januar und März: 2 × 2.000 € minus die Nachzahlung im März.
      final saldo = a.zeile(PlanIstArt.saldo);
      expect((saldo.ist, saldo.abweichung), (850, 850 - 3760));
      final quote = a.zeile(PlanIstArt.sparquote);
      expect(quote.ist, closeTo(850 / 3100, 1e-12));
      expect(quote.abweichung, closeTo(850 / 3100 - 3760 / 6000, 1e-12));
    });

    test('mit zwölf Ist-Monaten geht das Ist ins Archiv – Abrechnungen nicht doppelt', () {
      final a = abschlussAus(berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        einnahmen: gehalt,
        ausgaben: miete,
        abrechnungen: nachzahlung,
        buchungen: [
          for (var m = 1; m <= 12; m++) ...[
            (datum: DateTime.utc(2026, m, 28), einnahme: true, betrag: 3050.0),
            (datum: DateTime.utc(2026, m, 5), einnahme: false, betrag: 1100.0),
          ],
          // Die Nachzahlung ist als Buchung im Ist enthalten.
          (datum: DateTime.utc(2026, 3, 15), einnahme: false, betrag: 240.0),
        ],
      ));
      expect(a.istVollstaendig, isTrue);
      expect(a.zeile(PlanIstArt.einnahmen).fuerArchiv, 36600);
      expect(a.zeile(PlanIstArt.ausgaben).fuerArchiv, 13440);
      expect(a.zeile(PlanIstArt.saldo).fuerArchiv, 23160);
      expect(a.zeile(PlanIstArt.sparquote).fuerArchiv, closeTo(23160 / 36600, 1e-12));
      expect(a.zeile(PlanIstArt.abrechnungen).fuerArchiv, isNull);
      // Der Kontostand zum Jahresende bleibt der Plan.
      expect(a.zeile(PlanIstArt.kontostand).fuerArchiv, 24000 - 240);
      final j = a.jahreswerte;
      expect((j.einnahmen, j.ausgaben, j.saldo), (36600, 13440, 23160));
    });

    test('ohne Einnahmen ist die Sparquote 0', () {
      final a = abschlussAus(berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        ausgaben: miete,
        buchungen: [(datum: DateTime.utc(2026, 2, 1), einnahme: false, betrag: 80.0)],
      ));
      final quote = a.zeile(PlanIstArt.sparquote);
      expect((quote.plan, quote.ist, quote.abweichung), (0, 0, 0));
    });
  });

  group('Grenzen der Mehrjahresübersicht', () {
    Jahreswerte jahr(
      int jahr, {
      double einnahmen = 50000,
      double ausgaben = 40000,
      double vermoegen = 20000,
      double schulden = 5000,
      double? steuer,
      bool laufend = false,
    }) =>
        Jahreswerte(
          jahr: jahr,
          laufend: laufend,
          einnahmen: einnahmen,
          ausgaben: ausgaben,
          gesamtvermoegen: vermoegen,
          schulden: schulden,
          steuerErgebnis: steuer,
        );
    Mehrjahresuebersicht uebersicht(List<Jahreswerte> archiv, [Jahreswerte? laufend]) =>
        berechneMehrjahresuebersicht(archiv: archiv, laufend: laufend, inflation: 0.02);

    test('ohne Jahre und mit nur einem Jahr gibt es kein Wachstum', () {
      final leer = uebersicht([]);
      expect((leer.zeitraum, leer.bestesJahr, leer.vergleichbar), (null, null, false));
      expect((leer.durchschnittSparquote, leer.nettoZuwachs, leer.summeSteuer), (0, 0, 0));

      final eines = uebersicht([], jahr(2026, laufend: true));
      expect((eines.zeitraum, eines.bestesJahr, eines.vergleichbar), ('2026', 2026, false));
      expect((eines.einkommenswachstum, eines.nettoWachstum, eines.nettoZuwachs), (0, 0, 0));
      expect(eines.jahre.single.deltaNettovermoegen, isNull);
      expect(eines.durchschnittSparquote, closeTo(0.2, 1e-12));
    });

    test('die Jahre werden sortiert, ein archiviertes Planjahr gilt vor dem laufenden', () {
      final u = uebersicht(
        [jahr(2026, einnahmen: 60000), jahr(2024), jahr(2025, vermoegen: 26000)],
        jahr(2026, einnahmen: 99999, laufend: true),
      );
      expect(u.jahre.map((j) => (j.werte.jahr, j.werte.laufend)),
          [(2024, false), (2025, false), (2026, false)]);
      expect(u.jahre.last.werte.einnahmen, 60000);
      expect(u.jahre.map((j) => j.deltaNettovermoegen), [null, 6000, -6000]);
      expect(u.zeitraum, '2024–2026');
    });

    test('Wachstum pro Jahr über die Jahre dazwischen, real nach Abzug der Inflation', () {
      // 50.000 € → 60.500 € in zwei Jahren sind 10 % pro Jahr.
      final u = uebersicht([jahr(2024), jahr(2025)], jahr(2026, einnahmen: 60500, ausgaben: 44100));
      expect(u.einkommenswachstum, closeTo(0.10, 1e-12));
      expect(u.ausgabenwachstum, closeTo(0.05, 1e-12));
      expect(u.realesEinkommenswachstum, closeTo(1.10 / 1.02 - 1, 1e-12));
      expect(u.ausgabenWachsenSchneller, isFalse);
      expect(uebersicht([jahr(2024), jahr(2026, ausgaben: 48400)]).ausgabenWachsenSchneller, isTrue);
    });

    test('ohne Anfangswert oder bei negativem Nettovermögen bleibt das Wachstum 0', () {
      final ohneStart = uebersicht([jahr(2024, einnahmen: 0, ausgaben: 0), jahr(2026)]);
      expect((ohneStart.einkommenswachstum, ohneStart.ausgabenwachstum), (0, 0));
      final verschuldet = uebersicht([jahr(2024, schulden: 30000), jahr(2026)]);
      expect(verschuldet.nettoWachstum, 0);
      expect(verschuldet.nettoZuwachs, 25000);
    });

    test('bestes Jahr ist bei Gleichstand das frühere, offene Steuerwerte zählen als 0', () {
      final u = uebersicht([
        jahr(2023, steuer: 1200),
        jahr(2024, ausgaben: 35000),
        jahr(2025, ausgaben: 35000, steuer: -300),
      ]);
      expect(u.bestesJahr, 2024);
      expect(u.summeSteuer, 900);
    });

    test('Fortschritt der Checkliste', () {
      expect(checklistenFortschritt([]), 0);
      expect(checklistenFortschritt([true, false, true, true]), 0.75);
      expect(checklistenFortschritt([true, true]), 1);
    });
  });
}
