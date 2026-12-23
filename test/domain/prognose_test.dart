import 'dart:typed_data';

import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/haushaltsbuch/istsummen.dart';
import 'package:finanzplanung/domain/jahresplan/einmalige_posten.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/jahresplan/prognose.dart';
import 'package:finanzplanung/domain/konten/kontensumme.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Kontoanfang anfang(double stand, DateTime am) => (stand: stand, am: am);

Summenkonto konto(int id, String name, {Kontoanfang? anfang, DateTime? geschlossenAm}) =>
    (id: id, name: name, anfang: anfang, geschlossenAm: geschlossenAm);

var _naechsteId = 0;

Kontobewegung bewegung(DateTime datum, double betrag, {bool zahlung = false}) =>
    (id: ++_naechsteId, zahlung: zahlung, datum: datum, betrag: betrag);

Kontoabgleich abgleich(int id, DateTime datum, double kontostand) =>
    (id: id, datum: datum, kontostand: kontostand);

Buchung einnahme(DateTime datum, double betrag) => (datum: datum, einnahme: true, betrag: betrag);

Buchung ausgabe(DateTime datum, double betrag) => (datum: datum, einnahme: false, betrag: betrag);

PlanPosten monatlich(double betrag) => (monatlich: betrag, beginn: null, ende: null);

typedef Summen = ({Kontensumme vorjahresende, List<Kontensumme> monatsenden});

/// Die Summen der Konten am 31.12. des Vorjahres und an jedem Monatsende.
Summen summenFuer(
  int jahr,
  List<Summenkonto> konten,
  Map<int, List<Kontobewegung>> bewegungen, [
  Map<int, List<Kontoabgleich>> abgleiche = const {},
]) =>
    (
      vorjahresende: kontensummeAm(tag(jahr - 1, 12, 31), konten, bewegungen, abgleiche),
      monatsenden: [
        for (var m = 1; m <= 12; m++)
          kontensummeAm(eomonth(DateTime.utc(jahr, m)), konten, bewegungen, abgleiche),
      ],
    );

List<double?> rechnerisch(Summen s) => [for (final k in s.monatsenden) k.rechnerisch];

List<double> jeMonat(Map<int, double> werte) => [for (var m = 1; m <= 12; m++) werte[m] ?? 0];

void dazu(Map<int, List<Kontobewegung>> bewegungen, int konto, Kontobewegung b) =>
    (bewegungen[konto] ??= []).add(b);

// Der Beispielhaushalt: Giro, Haushaltskonto, Visa und Tagesgeld.
const giro = 1;
const haushaltskonto = 2;
const visa = 3;
const tagesgeld = 4;

/// Ein Monat, der nach Plan läuft: Gehalt 4.000 aufs Giro; Miete 1.200,
/// 800 aufs Haushaltskonto und davon 700 Lebensmittel, 300 Sparrate aufs
/// Tagesgeld, 300 Ausgleich der Visa und dort 300 Einkäufe, 200 Sonstiges.
/// Giro +1.200, Haushaltskonto +100, Visa ±0, Tagesgeld +300: zusammen 1.600.
void monatNachPlan(
  Map<int, List<Kontobewegung>> bewegungen,
  int jahr,
  int m, {
  bool sparrateAlsZahlung = false,
}) {
  DateTime d(int t) => tag(jahr, m, t);
  dazu(bewegungen, giro, bewegung(d(1), 4000));
  dazu(bewegungen, giro, bewegung(d(3), -1200));
  dazu(bewegungen, giro, bewegung(d(5), -800));
  dazu(bewegungen, giro, bewegung(d(6), -300, zahlung: sparrateAlsZahlung));
  dazu(bewegungen, giro, bewegung(d(15), -300));
  dazu(bewegungen, giro, bewegung(d(20), -200));
  dazu(bewegungen, haushaltskonto, bewegung(d(5), 800));
  dazu(bewegungen, haushaltskonto, bewegung(d(12), -700));
  dazu(bewegungen, visa, bewegung(d(15), 300));
  dazu(bewegungen, visa, bewegung(d(18), -300));
  dazu(bewegungen, tagesgeld, bewegung(d(6), 300));
}

/// Das Haushaltsbuch eines solchen Monats: Einnahmen 4.000, Ausgaben 2.700
/// (Umbuchungen zählen nicht), also Ist-Saldo 1.300.
List<Buchung> istNachPlan(int jahr, int m) => [
      einnahme(tag(jahr, m, 1), 4000),
      ausgabe(tag(jahr, m, 3), 1200),
      ausgabe(tag(jahr, m, 12), 700),
      ausgabe(tag(jahr, m, 6), 300),
      ausgabe(tag(jahr, m, 18), 300),
      ausgabe(tag(jahr, m, 20), 200),
    ];

/// Der Plan des Haushalts: Gehalt 4.000; Miete 1.200, Lebensmittel 700,
/// Sonstiges 500 und die Sparrate 300 aufs Tagesgeld. Saldo 1.300, auf eigene
/// Konten 300, der Kontostand steigt je Monat um 1.600.
Jahresplan planDesHaushalts({
  required double anfangssaldo,
  Iterable<Buchung> buchungen = const [],
  int planjahr = 2027,
}) =>
    berechneJahresplan(
      planjahr: planjahr,
      anfangssaldo: anfangssaldo,
      einnahmen: [monatlich(4000)],
      ausgaben: [monatlich(1200), monatlich(700), monatlich(500), monatlich(300)],
      aufEigeneKonten: [monatlich(300)],
      buchungen: buchungen,
    );

List<Summenkonto> haushaltAb(DateTime am, {double giroStand = 2000}) => [
      konto(giro, 'Giro', anfang: anfang(giroStand, am)),
      konto(haushaltskonto, 'Haushaltskonto', anfang: anfang(500, am)),
      konto(visa, 'Visa', anfang: anfang(-300, am)),
      konto(tagesgeld, 'Tagesgeld', anfang: anfang(10000, am)),
    ];

/// Prüft die Zerlegung des Unterschieds zwischen Prognose und Plan für jeden
/// Monat: Startdifferenz + Σ(Ist-Saldo − Saldo) + Σ(Ist auf eigene Konten +
/// 2 × Eingänge − auf eigene Konten) + Rest + Sprünge, summiert über die
/// vorbeigegangenen Monate bis zum letzten mit Summe (danach laufen Plan und
/// Prognose gleich weiter). Als Rest gilt der letzte bis dorthin. Ein
/// [sprung] zählt ab dem Monat, an dessen Ende ein Konto hinzukommt.
void pruefeZerlegung({
  required Jahresplan plan,
  required DateTime stichtag,
  required List<double> prognose,
  required Ueberleitung u,
  required Summen summen,
  required List<double> eigene,
  required List<double> zufluss,
  ({int ab, double betrag})? sprung,
}) {
  final start = summen.vorjahresende.rechnerisch! - plan.anfangssaldo;
  final mitSumme = [
    for (var m = 1; m <= anzahlIstMonate(plan.jahr, stichtag); m++)
      if (summen.monatsenden[m - 1].rechnerischCent != null) m,
  ];
  for (var monat = 1; monat <= 12; monat++) {
    final bis = monat < mitSumme.last ? monat : mitSumme.last;
    var restCent = 0;
    for (var i = 1; i <= bis; i++) {
      restCent = u.restCentJeMonat[i - 1] ?? restCent;
    }
    final rest = restCent / 100;
    final spruenge = sprung != null && bis >= sprung.ab ? sprung.betrag : 0.0;
    var rechts = start + rest + spruenge;
    for (var i = 1; i <= bis; i++) {
      final m = plan.monate[i - 1];
      rechts += m.istSaldo - m.saldo;
      rechts += eigene[i - 1] + 2 * zufluss[i - 1] - m.aufEigeneKonten;
    }
    final links = prognose[monat - 1] - plan.monate[monat - 1].kontostand;
    expect(links, closeTo(rechts, 1e-6), reason: 'Monat $monat');
  }
}

void main() {
  final ab2027 = tag(2027, 1, 1);

  group('vorbeigegangene Monate', () {
    test('ein Monat zählt erst, wenn auch sein letzter Tag vorbei ist', () {
      expect(anzahlIstMonate(2026, tag(2027, 1, 8)), 12);
      expect(anzahlIstMonate(2027, tag(2027, 1, 31)), 0);
      expect(anzahlIstMonate(2027, tag(2027, 2, 1)), 1);
      expect(anzahlIstMonate(2027, tag(2027, 7, 15)), 6);
      expect(anzahlIstMonate(2027, tag(2027, 12, 31)), 11);
      expect(anzahlIstMonate(2028, tag(2027, 12, 31)), 0);
    });
  });

  group('Prognose des Kontostands', () {
    // Konten ab 01.01.2027, Januar nach Plan, Stichtag im Februar.
    final bewegungen = <int, List<Kontobewegung>>{};
    monatNachPlan(bewegungen, 2027, 1);
    final summen = summenFuer(2027, haushaltAb(ab2027), bewegungen);

    test('Januar aus der Summe der Konten, danach mit dem Plan fortgeschrieben', () {
      final plan = planDesHaushalts(anfangssaldo: 2000, buchungen: istNachPlan(2027, 1));
      expect(plan.kontostandJahresende, closeTo(21200, 1e-6));

      final prognose = berechneKontostandprognose(plan, tag(2027, 2, 10), rechnerisch(summen))!;
      expect(prognose, hasLength(12));
      expect(prognose[0], closeTo(13800, 1e-6));
      expect(prognose[1], closeTo(15400, 1e-6));
      expect(prognose[11], closeTo(31400, 1e-6));
    });

    test('mit dem übernommenen Anfangssaldo treffen sich Plan und Prognose', () {
      final plan = planDesHaushalts(anfangssaldo: 12200, buchungen: istNachPlan(2027, 1));
      final prognose = berechneKontostandprognose(plan, tag(2027, 2, 10), rechnerisch(summen))!;
      expect(plan.kontostandJahresende, closeTo(31400, 1e-6));
      expect(prognose[11], closeTo(plan.kontostandJahresende, 1e-6));
    });

    test('ohne vorbeigegangenen Monat gibt es keine Prognose', () {
      final plan = planDesHaushalts(anfangssaldo: 2000);
      expect(berechneKontostandprognose(plan, tag(2027, 1, 31), rechnerisch(summen)), isNull);
      expect(berechneKontostandprognose(plan, tag(2026, 12, 20), rechnerisch(summen)), isNull);
      final ersterFebruar =
          berechneKontostandprognose(plan, tag(2027, 2, 1), rechnerisch(summen))!;
      expect(ersterFebruar[0], closeTo(13800, 1e-6));
    });

    test('ein vergangenes Jahr besteht ganz aus den Summen der Konten', () {
      final plan = planDesHaushalts(anfangssaldo: 2000, planjahr: 2026);
      final werte = [for (var m = 1; m <= 12; m++) 1000.0 * m + 0.25];
      final prognose = berechneKontostandprognose(plan, tag(2027, 1, 8), werte)!;
      for (var i = 0; i < 12; i++) {
        expect(prognose[i], closeTo(werte[i], 1e-9), reason: 'Monat ${i + 1}');
      }
      // Im laufenden Jahr gilt nur der Januar, danach der Plan.
      final laufend = berechneKontostandprognose(plan, tag(2026, 2, 10), werte)!;
      expect(laufend[0], closeTo(1000.25, 1e-9));
      expect(laufend[1], closeTo(2600.25, 1e-9));
    });

    test('ein vorbeigegangener Monat ohne Summe wird fortgeschrieben', () {
      // Das Giro beginnt am 15.03.2027 – Januar und Februar haben keine Summe.
      final konten = [konto(giro, 'Giro', anfang: anfang(2000, tag(2027, 3, 15)))];
      final bew = <int, List<Kontobewegung>>{
        giro: [
          bewegung(tag(2027, 3, 20), 4000),
          bewegung(tag(2027, 3, 25), -2700),
          bewegung(tag(2027, 4, 1), 4000),
          bewegung(tag(2027, 4, 10), -2700),
        ],
      };
      final s = summenFuer(2027, konten, bew);
      final plan = berechneJahresplan(
        planjahr: 2027,
        anfangssaldo: 2000,
        einnahmen: [monatlich(4000)],
        ausgaben: [monatlich(2700)],
      );
      final prognose = berechneKontostandprognose(plan, tag(2027, 5, 10), rechnerisch(s))!;
      expect(prognose[0], closeTo(3300, 1e-6));
      expect(prognose[1], closeTo(4600, 1e-6));
      expect(prognose[2], closeTo(3300, 1e-6));
      expect(prognose[3], closeTo(4600, 1e-6));
      expect(prognose[4], closeTo(5900, 1e-6));
      expect(prognose[11], closeTo(15000, 1e-6));
    });

    test('ohne Anfangsstand eines Kontos gibt es keine Prognose', () {
      // Giro ab 01.01.2027, Tagesgeld angelegt, aber ohne Anfangsstand.
      final konten = [
        konto(giro, 'Giro', anfang: anfang(2000, ab2027)),
        konto(tagesgeld, 'Tagesgeld'),
      ];
      final bew = <int, List<Kontobewegung>>{
        giro: [bewegung(tag(2027, 1, 1), 4000), bewegung(tag(2027, 1, 3), -2700)],
      };
      final s = summenFuer(2027, konten, bew);
      // Die Sparrate wirkt im Plan nicht, solange das Tagesgeld nicht zählt.
      final plan = berechneJahresplan(
        planjahr: 2027,
        anfangssaldo: 2000,
        einnahmen: [monatlich(4000)],
        ausgaben: [monatlich(1200), monatlich(700), monatlich(500), monatlich(300)],
      );
      expect(plan.kontostandJahresende, closeTo(17600, 1e-6));
      expect(berechneKontostandprognose(plan, tag(2027, 2, 10), rechnerisch(s)), isNull);
      expect(
        ueberleitung(
          plan: plan,
          stichtag: tag(2027, 2, 10),
          konten: konten,
          vorjahresende: s.vorjahresende,
          monatsenden: s.monatsenden,
          istAufEigeneKonten: jeMonat({}),
          zuflussZahlungen: jeMonat({}),
        ),
        isNull,
      );
    });

    test('es braucht zwölf Monatssummen', () {
      final plan = planDesHaushalts(anfangssaldo: 2000);
      expect(
        () => berechneKontostandprognose(plan, tag(2027, 2, 10), [13800]),
        throwsArgumentError,
      );
    });
  });

  group('Überleitung', () {
    test('ein Eingang aus einer Zahlung zählt doppelt in der Erwartung', () {
      // Giro 1.000 ab 01.01.2027. Januar: Einnahme 3.000, Ausgaben 2.400,
      // Kreditrate 300 und eine Erstattung des Kreditgebers 450 als Zahlung
      // mit Eingang aufs Konto. Bank 31.01.: 1.750.
      final konten = [konto(giro, 'Giro Alltag', anfang: anfang(1000, ab2027))];
      final bew = <int, List<Kontobewegung>>{
        giro: [
          bewegung(tag(2027, 1, 1), 3000),
          bewegung(tag(2027, 1, 10), -2400),
          bewegung(tag(2027, 1, 15), -300, zahlung: true),
          bewegung(tag(2027, 1, 20), 450, zahlung: true),
        ],
      };
      final s = summenFuer(2027, konten, bew);
      expect(s.monatsenden[0].rechnerischCent, 175000);
      final plan = berechneJahresplan(
        planjahr: 2027,
        anfangssaldo: 1000,
        buchungen: [einnahme(tag(2027, 1, 1), 3000), ausgabe(tag(2027, 1, 10), 2400)],
        zahlungen: [(datum: tag(2027, 1, 15), betrag: 300), (datum: tag(2027, 1, 20), betrag: 450)],
      );
      expect(plan.monate[0].istSaldo, closeTo(-150, 1e-6));

      Ueberleitung mit(double zufluss) => ueberleitung(
            plan: plan,
            stichtag: tag(2027, 2, 10),
            konten: konten,
            vorjahresende: s.vorjahresende,
            monatsenden: s.monatsenden,
            istAufEigeneKonten: jeMonat({}),
            zuflussZahlungen: jeMonat({1: zufluss}),
          )!;
      // 750 − (−150 + 0 + 2 × 450) = 0.
      expect(mit(450).restCent, 0);
      expect(mit(450).zeigen, isFalse);
      // Ohne den Eingang blieben 750 − (−150) = 900 unerklärt.
      expect(mit(0).restCent, 90000);
    });

    test('Plan über alle Konten: Rest 0, die Startdifferenz meldet der Vergleich', () {
      final bewegungen = <int, List<Kontobewegung>>{};
      monatNachPlan(bewegungen, 2027, 1);
      final s = summenFuer(2027, haushaltAb(ab2027), bewegungen);
      final plan = planDesHaushalts(anfangssaldo: 2000, buchungen: istNachPlan(2027, 1));
      final u = ueberleitung(
        plan: plan,
        stichtag: tag(2027, 2, 10),
        konten: haushaltAb(ab2027),
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: jeMonat({1: 300}),
        zuflussZahlungen: jeMonat({}),
      )!;
      expect(s.vorjahresende.rechnerischCent, 1220000);
      expect(u.restmonat, tag(2027, 1, 1));
      // (13.800 − 12.200) − (1.300 + 300) = 0.
      expect(u.restCent, 0);
      expect(u.restCentJeMonat, [0, ...List.filled(11, null)]);
      // 12.200 − 2.000 weichen ab, aber das sagt schon der Vergleich mit dem
      // Anfangssaldo.
      expect(u.startdifferenzCent, isNull);
      expect(u.startdifferenzKonten, isEmpty);
      expect(u.begonnen, isEmpty);
      expect(u.geschlossenMitStand, isEmpty);
      expect(u.zeigen, isFalse);
    });

    test('Umbuchungen auf ein Depot, das die App nicht führt, bleiben als Rest', () {
      // Wie oben, Anfangssaldo 12.200, Stichtag 15.07.2027. Am 10.03. gehen
      // 5.000 vom Tagesgeld ins Depot, am 10.06. kommen 1.000 aufs Giro zurück.
      final bewegungen = <int, List<Kontobewegung>>{};
      for (var m = 1; m <= 6; m++) {
        monatNachPlan(bewegungen, 2027, m);
      }
      dazu(bewegungen, tagesgeld, bewegung(tag(2027, 3, 10), -5000));
      dazu(bewegungen, giro, bewegung(tag(2027, 6, 10), 1000));
      final s = summenFuer(2027, haushaltAb(ab2027), bewegungen);
      final plan = planDesHaushalts(
        anfangssaldo: 12200,
        buchungen: [for (var m = 1; m <= 6; m++) ...istNachPlan(2027, m)],
      );
      final stichtag = tag(2027, 7, 15);

      final prognose = berechneKontostandprognose(plan, stichtag, rechnerisch(s))!;
      expect(prognose[2], closeTo(12000, 1e-6));
      expect(prognose[5], closeTo(17800, 1e-6));
      expect(prognose[11], closeTo(27400, 1e-6));
      expect(plan.monate[5].kontostand, closeTo(21800, 1e-6));
      expect(plan.kontostandJahresende, closeTo(31400, 1e-6));

      final u = ueberleitung(
        plan: plan,
        stichtag: stichtag,
        konten: haushaltAb(ab2027),
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: jeMonat({for (var m = 1; m <= 6; m++) m: 300}),
        zuflussZahlungen: jeMonat({}),
      )!;
      expect(u.restmonat, tag(2027, 6, 1));
      expect(u.restCentJeMonat, [
        0,
        0,
        -500000,
        -500000,
        -500000,
        -400000,
        ...List.filled(6, null),
      ]);
      expect(u.rest, closeTo(-4000, 1e-9));
      expect(u.startdifferenzCent, isNull);
      expect(u.zeigen, isTrue);
    });

    test('ein abweichender Abgleich zum 31.12. zeigt die Startdifferenz auch bei Rest 0', () {
      // Konten ab 01.01.2026; am 31.12.2026 liegt das Giro rechnerisch bei
      // 2.040, laut Bank bei 2.000 (eine Gebühr über 40 fehlt). Anfangssaldo
      // 2027 übernommen: 12.200.
      final ab2026 = tag(2026, 1, 1);
      final konten = haushaltAb(ab2026, giroStand: 2040);
      final abgleiche = <int, List<Kontoabgleich>>{
        giro: [abgleich(1, tag(2026, 12, 31), 2000)],
        haushaltskonto: [abgleich(2, tag(2026, 12, 31), 500)],
        visa: [abgleich(3, tag(2026, 12, 31), -300)],
        tagesgeld: [abgleich(4, tag(2026, 12, 31), 10000)],
      };
      final bewegungen = <int, List<Kontobewegung>>{};
      monatNachPlan(bewegungen, 2027, 1);
      final plan = planDesHaushalts(anfangssaldo: 12200, buchungen: istNachPlan(2027, 1));
      final stichtag = tag(2027, 2, 10);

      Ueberleitung rechne(Summen s) => ueberleitung(
            plan: plan,
            stichtag: stichtag,
            konten: konten,
            vorjahresende: s.vorjahresende,
            monatsenden: s.monatsenden,
            istAufEigeneKonten: jeMonat({1: 300}),
            zuflussZahlungen: jeMonat({}),
          )!;

      final s = summenFuer(2027, konten, bewegungen, abgleiche);
      expect(s.vorjahresende.rechnerischCent, 1224000);
      expect(s.vorjahresende.gemischtCent, 1220000);
      expect(s.monatsenden[0].rechnerischCent, 1384000);
      final prognose = berechneKontostandprognose(plan, stichtag, rechnerisch(s))!;
      expect(prognose[11], closeTo(31440, 1e-6));
      expect(plan.kontostandJahresende, closeTo(31400, 1e-6));

      final u = rechne(s);
      // (13.840 − 12.240) − 1.600 = 0.
      expect(u.restCent, 0);
      expect(u.startdifferenzCent, 4000);
      expect(u.startdifferenz, closeTo(40, 1e-9));
      expect([for (final k in u.startdifferenzKonten) k.name], ['Giro']);
      expect(u.zeigen, isTrue);

      // Die Gebühr wird im Dezember 2026 nacherfasst: kein Unterschied mehr.
      dazu(bewegungen, giro, bewegung(tag(2026, 12, 20), -40));
      final nachher = summenFuer(2027, konten, bewegungen, abgleiche);
      expect(nachher.vorjahresende.rechnerischCent, 1220000);
      final prognoseNachher =
          berechneKontostandprognose(plan, stichtag, rechnerisch(nachher))!;
      expect(prognoseNachher[11], closeTo(31400, 1e-6));
      final un = rechne(nachher);
      expect(un.restCent, 0);
      expect(un.startdifferenzCent, isNull);
      expect(un.startdifferenzKonten, isEmpty);
      expect(un.zeigen, isFalse);
    });

    test('eine Sparrate als Vertrag mit Zielkonto erzeugt keinen Rest', () {
      // Die Sparrate ist der Vertrag „Sparplan Tagesgeld“ über 300 im Monat;
      // im Januar geht sie als Zahlung vom Giro ab.
      final bewegungen = <int, List<Kontobewegung>>{};
      monatNachPlan(bewegungen, 2027, 1, sparrateAlsZahlung: true);
      final s = summenFuer(2027, haushaltAb(ab2027), bewegungen);
      final plan = berechneJahresplan(
        planjahr: 2027,
        anfangssaldo: 2000,
        einnahmen: [monatlich(4000)],
        ausgaben: [monatlich(1200), monatlich(700), monatlich(500)],
        vertraege: [monatlich(300)],
        aufEigeneKonten: [monatlich(300)],
        buchungen: [
          einnahme(tag(2027, 1, 1), 4000),
          ausgabe(tag(2027, 1, 3), 1200),
          ausgabe(tag(2027, 1, 12), 700),
          ausgabe(tag(2027, 1, 18), 300),
          ausgabe(tag(2027, 1, 20), 200),
        ],
        zahlungen: [(datum: tag(2027, 1, 6), betrag: 300)],
      );
      expect(plan.kontostandJahresende, closeTo(21200, 1e-6));
      expect(plan.monate[0].istSaldo, closeTo(1300, 1e-6));

      Ueberleitung mit(double eigene) => ueberleitung(
            plan: plan,
            stichtag: tag(2027, 2, 10),
            konten: haushaltAb(ab2027),
            vorjahresende: s.vorjahresende,
            monatsenden: s.monatsenden,
            istAufEigeneKonten: jeMonat({1: eigene}),
            zuflussZahlungen: jeMonat({}),
          )!;
      expect(mit(300).restCent, 0);
      // Ohne die Zahlung auf den Vertrag mit Zielkonto bliebe ein Scheinrest.
      expect(mit(0).restCent, 30000);
    });

    test('ein Konto, das im Jahr beginnt, verschiebt den Bezug', () {
      // Giro 2.000 und Tagesgeld 10.000 ab 01.01.2027, das Haushaltskonto
      // kommt mit 500 am 01.04.2027 dazu – es zählt schon am Ende des März.
      // Je Monat Giro +1.300, Tagesgeld +300; am 10.05. 1.000 ins Depot.
      final konten = [
        konto(giro, 'Giro', anfang: anfang(2000, ab2027)),
        konto(haushaltskonto, 'Haushaltskonto', anfang: anfang(500, tag(2027, 4, 1))),
        konto(tagesgeld, 'Tagesgeld', anfang: anfang(10000, ab2027)),
      ];
      final bewegungen = <int, List<Kontobewegung>>{};
      for (var m = 1; m <= 6; m++) {
        sparmonat(bewegungen, m);
      }
      final plan = planDesHaushalts(
        anfangssaldo: 12000,
        buchungen: [for (var m = 1; m <= 6; m++) ...sparmonatIst(m)],
      );
      final stichtag = tag(2027, 7, 10);
      Ueberleitung rechne(Summen s) => ueberleitung(
            plan: plan,
            stichtag: stichtag,
            konten: konten,
            vorjahresende: s.vorjahresende,
            monatsenden: s.monatsenden,
            istAufEigeneKonten: jeMonat({for (var m = 1; m <= 6; m++) m: 300}),
            zuflussZahlungen: jeMonat({}),
          )!;

      final ohneDepot = rechne(summenFuer(2027, konten, bewegungen));
      expect(ohneDepot.restCent, 0);
      expect(ohneDepot.begonnen, [
        (id: haushaltskonto, name: 'Haushaltskonto', am: tag(2027, 4, 1), anfangsstandCent: 50000),
      ]);
      // Ein neues Konto allein ist kein Anlass für den Hinweis.
      expect(ohneDepot.zeigen, isFalse);

      dazu(bewegungen, tagesgeld, bewegung(tag(2027, 5, 10), -1000));
      final s = summenFuer(2027, konten, bewegungen);
      expect([for (final k in s.monatsenden.take(6)) k.rechnerischCent],
          [1360000, 1520000, 1730000, 1890000, 1950000, 2110000]);
      final u = rechne(s);
      expect(u.restmonat, tag(2027, 6, 1));
      // Ab Ende März gilt der März als Bezug und hat selbst keinen Rest:
      // Mai (19.500 − 17.300) − 3.200.
      expect(u.restCentJeMonat, [0, 0, null, 0, -100000, -100000, ...List.filled(6, null)]);
      expect(u.begonnen, hasLength(1));
      expect(u.zeigen, isTrue);

      final prognose = berechneKontostandprognose(plan, stichtag, rechnerisch(s))!;
      expect(prognose[5], closeTo(21100, 1e-6));
      expect(prognose[11], closeTo(30700, 1e-6));
      expect(plan.kontostandJahresende, closeTo(31200, 1e-6));
      // Rest −1.000 und der Sprung um den Anfangsstand 500.
      pruefeZerlegung(
        plan: plan,
        stichtag: stichtag,
        prognose: prognose,
        u: u,
        summen: s,
        eigene: jeMonat({for (var m = 1; m <= 6; m++) m: 300}),
        zufluss: jeMonat({}),
        sprung: (ab: 3, betrag: 500),
      );
    });

    test('ein Konto, das erst nach dem letzten vorbeigegangenen Monat beginnt', () {
      // Wie oben, aber das Haushaltskonto beginnt am 01.05.2027 (zählt ab
      // Ende April); Stichtag 10.04.2027, am 10.02. 1.000 ins Depot.
      final konten = [
        konto(giro, 'Giro', anfang: anfang(2000, ab2027)),
        konto(haushaltskonto, 'Haushaltskonto', anfang: anfang(500, tag(2027, 5, 1))),
        konto(tagesgeld, 'Tagesgeld', anfang: anfang(10000, ab2027)),
      ];
      final bewegungen = <int, List<Kontobewegung>>{};
      for (var m = 1; m <= 3; m++) {
        sparmonat(bewegungen, m);
      }
      dazu(bewegungen, tagesgeld, bewegung(tag(2027, 2, 10), -1000));
      final s = summenFuer(2027, konten, bewegungen);
      expect(s.monatsenden[3].rechnerischCent, 1630000);
      final plan = planDesHaushalts(
        anfangssaldo: 12000,
        buchungen: [for (var m = 1; m <= 3; m++) ...sparmonatIst(m)],
      );
      final stichtag = tag(2027, 4, 10);

      final prognose = berechneKontostandprognose(plan, stichtag, rechnerisch(s))!;
      expect(prognose[2], closeTo(15800, 1e-6));
      // Der April ist noch nicht vorbei: fortgeschrieben, ohne Sprung.
      expect(prognose[3], closeTo(17400, 1e-6));
      expect(prognose[11], closeTo(30200, 1e-6));

      final u = ueberleitung(
        plan: plan,
        stichtag: stichtag,
        konten: konten,
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: jeMonat({1: 300, 2: 300, 3: 300}),
        zuflussZahlungen: jeMonat({}),
      )!;
      expect(u.restmonat, tag(2027, 3, 1));
      expect(u.restCentJeMonat, [0, -100000, -100000, ...List.filled(9, null)]);
      expect(u.begonnen, isEmpty);
      expect(u.startdifferenzCent, isNull);
      expect(u.zeigen, isTrue);
    });

    test('kommt am Ende des letzten vorbeigegangenen Monats ein Konto hinzu, bleibt der Rest',
        () {
      // Wie oben, aber das Haushaltskonto beginnt am 01.04.2027 und zählt
      // schon am Ende des März, des letzten vorbeigegangenen Monats.
      final konten = [
        konto(giro, 'Giro', anfang: anfang(2000, ab2027)),
        konto(haushaltskonto, 'Haushaltskonto', anfang: anfang(500, tag(2027, 4, 1))),
        konto(tagesgeld, 'Tagesgeld', anfang: anfang(10000, ab2027)),
      ];
      final bewegungen = <int, List<Kontobewegung>>{};
      for (var m = 1; m <= 3; m++) {
        sparmonat(bewegungen, m);
      }
      dazu(bewegungen, tagesgeld, bewegung(tag(2027, 2, 10), -1000));
      final s = summenFuer(2027, konten, bewegungen);
      expect([for (final k in s.monatsenden.take(3)) k.rechnerischCent],
          [1360000, 1420000, 1630000]);
      final plan = planDesHaushalts(
        anfangssaldo: 12000,
        buchungen: [for (var m = 1; m <= 3; m++) ...sparmonatIst(m)],
      );
      final stichtag = tag(2027, 4, 10);
      final eigene = jeMonat({1: 300, 2: 300, 3: 300});

      final u = ueberleitung(
        plan: plan,
        stichtag: stichtag,
        konten: konten,
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: eigene,
        zuflussZahlungen: jeMonat({}),
      )!;
      // Der März ist Bezug und hat keinen Rest; es bleibt der Februar:
      // (14.200 − 12.000) − 3.200.
      expect(u.restCentJeMonat, [0, -100000, ...List.filled(10, null)]);
      expect(u.restmonat, tag(2027, 2, 1));
      expect(u.restCent, -100000);
      expect(u.rest, closeTo(-1000, 1e-9));
      expect(u.begonnen, [
        (id: haushaltskonto, name: 'Haushaltskonto', am: tag(2027, 4, 1), anfangsstandCent: 50000),
      ]);
      expect(u.zeigen, isTrue);

      final prognose = berechneKontostandprognose(plan, stichtag, rechnerisch(s))!;
      expect(prognose[2], closeTo(16300, 1e-6));
      expect(prognose[11], closeTo(30700, 1e-6));
      expect(plan.kontostandJahresende, closeTo(31200, 1e-6));
      // −500 = Rest −1.000 plus der Sprung um den Anfangsstand 500.
      pruefeZerlegung(
        plan: plan,
        stichtag: stichtag,
        prognose: prognose,
        u: u,
        summen: s,
        eigene: eigene,
        zufluss: jeMonat({}),
        sprung: (ab: 3, betrag: 500),
      );
    });

    test('kommt am Ende des einzigen vorbeigegangenen Monats ein Konto hinzu, gibt es keinen Rest',
        () {
      // Giro und Tagesgeld ab 01.01.2026, am 31.12.2026 Giro rechnerisch 2.040,
      // laut Bank 2.000. Das Haushaltskonto beginnt am 01.02.2027 mit 500 und
      // zählt schon am Ende des Januar. Stichtag 10.02.2027.
      final ab2026 = tag(2026, 1, 1);
      final konten = [
        konto(giro, 'Giro', anfang: anfang(2040, ab2026)),
        konto(haushaltskonto, 'Haushaltskonto', anfang: anfang(500, tag(2027, 2, 1))),
        konto(tagesgeld, 'Tagesgeld', anfang: anfang(10000, ab2026)),
      ];
      final bewegungen = <int, List<Kontobewegung>>{};
      sparmonat(bewegungen, 1);
      final stichtag = tag(2027, 2, 10);

      Ueberleitung? rechne(double anfangssaldo, Map<int, List<Kontoabgleich>> abgleiche) {
        final s = summenFuer(2027, konten, bewegungen, abgleiche);
        return ueberleitung(
          plan: planDesHaushalts(anfangssaldo: anfangssaldo, buchungen: sparmonatIst(1)),
          stichtag: stichtag,
          konten: konten,
          vorjahresende: s.vorjahresende,
          monatsenden: s.monatsenden,
          istAufEigeneKonten: jeMonat({1: 300}),
          zuflussZahlungen: jeMonat({}),
        );
      }

      final abgleiche = {
        giro: [abgleich(1, tag(2026, 12, 31), 2000)],
      };
      final s = summenFuer(2027, konten, bewegungen, abgleiche);
      expect(s.monatsenden[0].rechnerischCent, 1414000);
      final plan = planDesHaushalts(anfangssaldo: 12000, buchungen: sparmonatIst(1));
      final prognose = berechneKontostandprognose(plan, stichtag, rechnerisch(s))!;
      // 14.140 + 11 × 1.600 gegen 12.000 + 12 × 1.600: 40 Startdifferenz und
      // 500 Sprung.
      expect(prognose[11], closeTo(31740, 1e-6));
      expect(plan.kontostandJahresende, closeTo(31200, 1e-6));

      // Es gibt eine Prognose, also auch eine Überleitung – nur ohne Rest.
      final u = rechne(12000, abgleiche)!;
      expect(u.restmonat, isNull);
      expect(u.restCent, isNull);
      expect(u.rest, isNull);
      expect(u.restCentJeMonat, List.filled(12, null));
      expect(u.begonnen, [
        (id: haushaltskonto, name: 'Haushaltskonto', am: tag(2027, 2, 1), anfangsstandCent: 50000),
      ]);
      // Gemischt 12.000 = Anfangssaldo, rechnerisch 12.040: die Startdifferenz.
      expect(u.startdifferenzCent, 4000);
      expect([for (final k in u.startdifferenzKonten) k.name], ['Giro']);
      expect(u.zeigen, isTrue);

      // Ohne Abgleich und mit Anfangssaldo 12.040 bleibt nur das neue Konto:
      // allein kein Anlass.
      final ohne = rechne(12040, const {})!;
      expect(ohne.restmonat, isNull);
      expect(ohne.startdifferenzCent, isNull);
      expect(ohne.begonnen, hasLength(1));
      expect(ohne.zeigen, isFalse);
    });

    test('ohne Summe am Jahresbeginn beginnt der Bezug mit dem ersten Konto', () {
      // Das Giro beginnt am 15.03.2027 mit 2.000.
      final konten = [konto(giro, 'Giro', anfang: anfang(2000, tag(2027, 3, 15)))];
      final bew = <int, List<Kontobewegung>>{
        giro: [
          bewegung(tag(2027, 3, 20), 4000),
          bewegung(tag(2027, 3, 25), -2700),
          bewegung(tag(2027, 4, 1), 4000),
          bewegung(tag(2027, 4, 10), -2700),
        ],
      };
      final s = summenFuer(2027, konten, bew);
      final plan = berechneJahresplan(
        planjahr: 2027,
        anfangssaldo: 2000,
        einnahmen: [monatlich(4000)],
        ausgaben: [monatlich(2700)],
        buchungen: [
          einnahme(tag(2027, 3, 20), 4000),
          ausgabe(tag(2027, 3, 25), 2700),
          einnahme(tag(2027, 4, 1), 4000),
          ausgabe(tag(2027, 4, 10), 2700),
        ],
      );
      final u = ueberleitung(
        plan: plan,
        stichtag: tag(2027, 5, 10),
        konten: konten,
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: jeMonat({}),
        zuflussZahlungen: jeMonat({}),
      )!;
      expect(u.restmonat, tag(2027, 4, 1));
      // Im März kommt das Giro hinzu: Der März ist Bezug und hat keinen Rest.
      expect(u.restCentJeMonat, [null, null, null, 0, ...List.filled(8, null)]);
      expect(u.begonnen, [
        (id: giro, name: 'Giro', am: tag(2027, 3, 15), anfangsstandCent: 200000),
      ]);
      expect(u.startdifferenzCent, isNull);
    });

    test('ein geschlossenes Konto mit Stand wird gemeldet, auch bei Rest 0', () {
      // Giro 2.000 und Sparbuch 12,50 ab 01.01.2027; je Monat Giro +1.300.
      Ueberleitung rechne({required DateTime geschlossenAm, bool ausgeglichen = false}) {
        final konten = [
          konto(giro, 'Giro', anfang: anfang(2000, ab2027)),
          konto(9, 'Sparbuch alt', anfang: anfang(12.50, ab2027), geschlossenAm: geschlossenAm),
        ];
        final bew = <int, List<Kontobewegung>>{
          giro: [
            for (var m = 1; m <= 4; m++) ...[
              bewegung(tag(2027, m, 1), 4000),
              bewegung(tag(2027, m, 3), -2700),
            ],
          ],
          if (ausgeglichen) 9: [bewegung(tag(2027, 3, 31), -12.50)],
        };
        final s = summenFuer(2027, konten, bew);
        final plan = berechneJahresplan(
          planjahr: 2027,
          anfangssaldo: 2012.50,
          einnahmen: [monatlich(4000)],
          ausgaben: [monatlich(2700)],
          buchungen: [
            for (var m = 1; m <= 4; m++) ...[
              einnahme(tag(2027, m, 1), 4000),
              ausgabe(tag(2027, m, 3), 2700),
              if (ausgeglichen && m == 3) ausgabe(tag(2027, 3, 31), 12.50),
            ],
          ],
        );
        return ueberleitung(
          plan: plan,
          stichtag: tag(2027, 5, 10),
          konten: konten,
          vorjahresende: s.vorjahresende,
          monatsenden: s.monatsenden,
          istAufEigeneKonten: jeMonat({}),
          zuflussZahlungen: jeMonat({}),
        )!;
      }

      final offen = rechne(geschlossenAm: tag(2027, 3, 31));
      expect(offen.restmonat, tag(2027, 4, 1));
      expect(offen.restCent, 0);
      expect(offen.geschlossenMitStand, [
        (id: 9, name: 'Sparbuch alt', geschlossenAm: tag(2027, 3, 31), rechnerischCent: 1250),
      ]);
      // Bei der Bank hat es nichts mehr; im Haushaltsbuch fehlt eine Bewegung.
      expect(offen.zeigen, isTrue);

      final ausgeglichen = rechne(geschlossenAm: tag(2027, 3, 31), ausgeglichen: true);
      expect(ausgeglichen.geschlossenMitStand, isEmpty);
      expect(ausgeglichen.zeigen, isFalse);
      // Am letzten Tag des letzten vorbeigegangenen Monats geschlossen: gemeldet.
      expect(rechne(geschlossenAm: tag(2027, 4, 30)).geschlossenMitStand, hasLength(1));
      // Erst danach geschlossen: noch nichts zu melden.
      final spaeter = rechne(geschlossenAm: tag(2027, 5, 1));
      expect(spaeter.geschlossenMitStand, isEmpty);
      expect(spaeter.zeigen, isFalse);
    });

    test('es braucht je Monat einen Wert', () {
      final bewegungen = <int, List<Kontobewegung>>{};
      final s = summenFuer(2027, haushaltAb(ab2027), bewegungen);
      expect(
        () => ueberleitung(
          plan: planDesHaushalts(anfangssaldo: 12200),
          stichtag: tag(2027, 2, 10),
          konten: haushaltAb(ab2027),
          vorjahresende: s.vorjahresende,
          monatsenden: s.monatsenden,
          istAufEigeneKonten: [300],
          zuflussZahlungen: jeMonat({}),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Zerlegung von Prognose minus Plan', () {
    test('Plan über alle Konten: 31.400 − 21.200 = 12.200 − 2.000', () {
      final bewegungen = <int, List<Kontobewegung>>{};
      monatNachPlan(bewegungen, 2027, 1);
      final s = summenFuer(2027, haushaltAb(ab2027), bewegungen);
      final plan = planDesHaushalts(anfangssaldo: 2000, buchungen: istNachPlan(2027, 1));
      final eigene = jeMonat({1: 300});
      final zufluss = jeMonat({});
      final prognose = berechneKontostandprognose(plan, tag(2027, 2, 10), rechnerisch(s))!;
      final u = ueberleitung(
        plan: plan,
        stichtag: tag(2027, 2, 10),
        konten: haushaltAb(ab2027),
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: eigene,
        zuflussZahlungen: zufluss,
      )!;
      expect(prognose[11] - plan.kontostandJahresende, closeTo(10200, 1e-6));
      pruefeZerlegung(
        plan: plan,
        stichtag: tag(2027, 2, 10),
        prognose: prognose,
        u: u,
        summen: s,
        eigene: eigene,
        zufluss: zufluss,
      );
    });

    test('Depot: 27.400 − 31.400 = Rest −4.000', () {
      final bewegungen = <int, List<Kontobewegung>>{};
      for (var m = 1; m <= 6; m++) {
        monatNachPlan(bewegungen, 2027, m);
      }
      dazu(bewegungen, tagesgeld, bewegung(tag(2027, 3, 10), -5000));
      dazu(bewegungen, giro, bewegung(tag(2027, 6, 10), 1000));
      final s = summenFuer(2027, haushaltAb(ab2027), bewegungen);
      final plan = planDesHaushalts(
        anfangssaldo: 12200,
        buchungen: [for (var m = 1; m <= 6; m++) ...istNachPlan(2027, m)],
      );
      final eigene = jeMonat({for (var m = 1; m <= 6; m++) m: 300});
      final zufluss = jeMonat({});
      final prognose = berechneKontostandprognose(plan, tag(2027, 7, 15), rechnerisch(s))!;
      final u = ueberleitung(
        plan: plan,
        stichtag: tag(2027, 7, 15),
        konten: haushaltAb(ab2027),
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: eigene,
        zuflussZahlungen: zufluss,
      )!;
      expect(prognose[11] - plan.kontostandJahresende, closeTo(-4000, 1e-6));
      pruefeZerlegung(
        plan: plan,
        stichtag: tag(2027, 7, 15),
        prognose: prognose,
        u: u,
        summen: s,
        eigene: eigene,
        zufluss: zufluss,
      );
    });

    test('Abgleich zum 31.12. weicht ab: 31.440 − 31.400 = 12.240 − 12.200', () {
      final ab2026 = tag(2026, 1, 1);
      final konten = haushaltAb(ab2026, giroStand: 2040);
      final abgleiche = <int, List<Kontoabgleich>>{
        giro: [abgleich(1, tag(2026, 12, 31), 2000)],
      };
      final bewegungen = <int, List<Kontobewegung>>{};
      monatNachPlan(bewegungen, 2027, 1);
      final s = summenFuer(2027, konten, bewegungen, abgleiche);
      final plan = planDesHaushalts(anfangssaldo: 12200, buchungen: istNachPlan(2027, 1));
      final eigene = jeMonat({1: 300});
      final zufluss = jeMonat({});
      final prognose = berechneKontostandprognose(plan, tag(2027, 2, 10), rechnerisch(s))!;
      final u = ueberleitung(
        plan: plan,
        stichtag: tag(2027, 2, 10),
        konten: konten,
        vorjahresende: s.vorjahresende,
        monatsenden: s.monatsenden,
        istAufEigeneKonten: eigene,
        zuflussZahlungen: zufluss,
      )!;
      expect(prognose[11] - plan.kontostandJahresende, closeTo(40, 1e-6));
      pruefeZerlegung(
        plan: plan,
        stichtag: tag(2027, 2, 10),
        prognose: prognose,
        u: u,
        summen: s,
        eigene: eigene,
        zufluss: zufluss,
      );
    });
  });

  group('überfällige einmalige Posten', () {
    // Planjahr 2026, Stichtag 20.12.2026, Summe der Konten Ende November
    // 10.000, Saldo Dezember ohne Posten +500, nichts auf eigene Konten,
    // „offen ab“ 01.09.2026.
    final dezember = tag(2026, 12, 20);
    final offenAb = tag(2026, 9, 1);
    const novemberSumme = {11: 10000.0};

    Vorhersage dezemberMit(List<EinmaligerPosten> posten, {DateTime? stichtag, DateTime? ab}) =>
        vorhersage(
          planjahr: 2026,
          stichtag: stichtag ?? dezember,
          offenAb: ab ?? offenAb,
          summen: novemberSumme,
          posten: posten,
        );

    test('ohne Posten: Dezember 10.500', () {
      final v = dezemberMit(const []);
      expect(v.werte![10], 10000);
      expect(v.werte![11], 10500);
      expect(v.nachtrag, isNull);
    });

    test('im Dezember bezahlt, fällig im Januar: zählt im Dezember mit dem Ist', () {
      final v = dezemberMit([
        einmalig(tag(2027, 1, 15), -300, bezahlt: tag(2026, 12, 5), ist: -280),
      ]);
      expect(v.werte![11], 10220);
      expect(v.nachtrag, isNull);
      // Ohne Haken zählt die Nachzahlung erst im Januar.
      expect(dezemberMit([einmalig(tag(2027, 1, 15), -300)]).werte![11], 10500);
    });

    test('im Oktober fällig, im Dezember bezahlt: Dezember mit dem Ist, kein Nachtrag', () {
      final v = dezemberMit([
        einmalig(tag(2026, 10, 15), -300, bezahlt: tag(2026, 12, 5), ist: -280),
      ]);
      expect(v.werte![11], 10220);
      expect(v.nachtrag, isNull);
    });

    test('überfällig im laufenden Monat: steckt im Plan, kein Nachtrag', () {
      final v = dezemberMit([einmalig(tag(2026, 12, 10), -300)]);
      expect(v.werte![11], 10200);
      expect(v.nachtrag, isNull);
    });

    test('offen im laufenden Monat: steckt im Plan, kein Nachtrag', () {
      final v = dezemberMit([einmalig(tag(2026, 12, 28), -300)]);
      expect(v.werte![11], 10200);
      expect(v.nachtrag, isNull);
    });

    test('im Oktober bezahlt: steckt in der Summe, kein Nachtrag', () {
      final v = dezemberMit([
        einmalig(tag(2026, 10, 15), -300, bezahlt: tag(2026, 10, 20), ist: -310),
      ]);
      expect(v.werte![11], 10500);
      expect(v.nachtrag, isNull);
    });

    test('im Oktober fällig und nicht bezahlt: Nachtrag im Dezember', () {
      final v = dezemberMit([einmalig(tag(2026, 10, 15), -300)]);
      expect(v.werte![10], 10000);
      expect(v.werte![11], 10200);
      expect(v.nachtrag, (monat: tag(2026, 12, 1), anzahl: 1, summe: -300.0));
    });

    test('nicht im Plan berücksichtigt: kein Nachtrag', () {
      final v = dezemberMit([einmalig(tag(2026, 10, 15), -300, imPlan: false)]);
      expect(v.werte![11], 10500);
      expect(v.nachtrag, isNull);
    });

    test('ein Guthaben erhöht die Prognose', () {
      final v = dezemberMit([einmalig(tag(2026, 10, 15), 50)]);
      expect(v.werte![11], 10550);
      expect(v.nachtrag, (monat: tag(2026, 12, 1), anzahl: 1, summe: 50.0));
    });

    test('mehrere Posten: Nachzahlung und Guthaben zusammen', () {
      final v = dezemberMit([
        einmalig(tag(2026, 10, 15), -300),
        einmalig(tag(2026, 11, 2), 50),
        einmalig(tag(2026, 10, 20), -90, imPlan: false),
      ]);
      expect(v.werte![11], 10250);
      expect(v.nachtrag, (monat: tag(2026, 12, 1), anzahl: 2, summe: -250.0));
    });

    test('ein früherer Posten bekommt keinen Nachtrag', () {
      final v = dezemberMit([einmalig(tag(2026, 8, 31), -300)]);
      expect(v.werte![11], 10500);
      expect(v.nachtrag, isNull);
    });

    test('Monatsgrenze: fällig im letzten Monat mit Summe zählt, im Monat danach nicht', () {
      final letzterTag = dezemberMit([einmalig(tag(2026, 11, 30), -300)]);
      expect(letzterTag.nachtrag, (monat: tag(2026, 12, 1), anzahl: 1, summe: -300.0));
      expect(letzterTag.werte![11], 10200);
      final ersterTag = dezemberMit([einmalig(tag(2026, 12, 1), -300)]);
      expect(ersterTag.nachtrag, isNull);
      // Hier zieht der Plan des Dezembers die Nachzahlung ab.
      expect(ersterTag.werte![11], 10200);
    });

    group('Monat ohne Summe', () {
      // Summe Ende Oktober 9.800, November ohne vollständige Summe, Saldo
      // November +400, Dezember +500.
      Vorhersage mit(List<EinmaligerPosten> posten) => vorhersage(
            planjahr: 2026,
            stichtag: dezember,
            offenAb: offenAb,
            summen: const {10: 9800.0},
            posten: posten,
            einnahmen: [monatlich(400), (monatlich: 100, beginn: tag(2026, 12, 1), ende: null)],
          );

      test('ohne Posten: November 10.200, Dezember 10.700', () {
        final v = mit(const []);
        expect(v.werte![10], 10200);
        expect(v.werte![11], 10700);
      });

      test('fällig im Oktober: November fortgeschrieben, Nachtrag im Dezember', () {
        final v = mit([einmalig(tag(2026, 10, 15), -300)]);
        expect(v.werte![9], 9800);
        expect(v.werte![10], 10200);
        expect(v.werte![11], 10400);
        expect(v.nachtrag, (monat: tag(2026, 12, 1), anzahl: 1, summe: -300.0));
      });

      test('fällig im November: steckt in der Fortschreibung, kein Nachtrag', () {
        final v = mit([einmalig(tag(2026, 11, 15), -300)]);
        expect(v.werte![10], 9900);
        expect(v.werte![11], 10400);
        expect(v.nachtrag, isNull);
      });

      test('Monatsgrenze: 31.10. zählt, 01.11. nicht', () {
        expect(mit([einmalig(tag(2026, 10, 31), -300)]).nachtrag, isNotNull);
        expect(mit([einmalig(tag(2026, 11, 1), -300)]).nachtrag, isNull);
      });
    });

    test('der Nachtrag wirkt im laufenden und in allen folgenden Monaten', () {
      final v = vorhersage(
        planjahr: 2026,
        stichtag: tag(2026, 6, 15),
        offenAb: tag(2026, 1, 1),
        summen: const {5: 10000.0},
        posten: [einmalig(tag(2026, 3, 10), -300)],
      );
      // Derselbe Posten als früherer: gleicher Plan, aber kein Nachtrag.
      final ohne = vorhersage(
        planjahr: 2026,
        stichtag: tag(2026, 6, 15),
        offenAb: tag(2026, 4, 1),
        summen: const {5: 10000.0},
        posten: [einmalig(tag(2026, 3, 10), -300)],
      );
      expect(ohne.nachtrag, isNull);
      expect(v.nachtrag, (monat: tag(2026, 6, 1), anzahl: 1, summe: -300.0));
      expect(v.werte![4], 10000);
      expect(v.werte![5], 10200);
      expect(v.werte![6], 10700);
      expect(v.werte![11], 13200);
      for (var i = 0; i < 12; i++) {
        expect(v.werte![i], ohne.werte![i] - (i >= 5 ? 300 : 0), reason: 'Monat ${i + 1}');
      }
    });

    test('ein Posten vor dem Planjahr zählt im laufenden Monat', () {
      final v = dezemberMit([einmalig(tag(2025, 11, 20), -300)], ab: tag(2025, 9, 1));
      expect(v.werte![11], 10200);
      expect(v.nachtrag, (monat: tag(2026, 12, 1), anzahl: 1, summe: -300.0));
    });

    group('Vorjahresposten im neuen Planjahr', () {
      // Planjahr 2027, Stichtag 10.02.2027, „offen ab“ 01.12.2026, Summe Ende
      // Januar 10.000, Saldo Februar +500.
      Vorhersage februarMit(List<EinmaligerPosten> posten) => vorhersage(
            planjahr: 2027,
            stichtag: tag(2027, 2, 10),
            offenAb: tag(2026, 12, 1),
            summen: const {1: 10000.0},
            posten: posten,
          );

      test('im Dezember fällig, nicht bezahlt: Nachtrag im Februar', () {
        final v = februarMit([einmalig(tag(2026, 12, 28), -300)]);
        expect(v.werte![1], 10200);
        expect(v.nachtrag, (monat: tag(2027, 2, 1), anzahl: 1, summe: -300.0));
      });

      test('im Januar bezahlt: steckt in der Summe', () {
        final v = februarMit([
          einmalig(tag(2026, 12, 28), -300, bezahlt: tag(2027, 1, 5), ist: -300),
        ]);
        expect(v.werte![1], 10500);
        expect(v.nachtrag, isNull);
      });

      test('im Februar bezahlt: zählt im Plan des Februars', () {
        final v = februarMit([einmalig(tag(2026, 12, 28), -300, bezahlt: tag(2027, 2, 3))]);
        expect(v.werte![1], 10200);
        expect(v.nachtrag, isNull);
      });
    });

    test('Januar: keine Prognose, kein Nachtrag', () {
      final v = vorhersage(
        planjahr: 2027,
        stichtag: tag(2027, 1, 15),
        offenAb: tag(2026, 12, 1),
        summen: const {1: 10000.0},
        posten: [einmalig(tag(2026, 12, 28), -300)],
      );
      expect(v.werte, isNull);
      expect(v.nachtrag, isNull);
    });

    test('künftiges Planjahr: keine Prognose, kein Nachtrag', () {
      final v = vorhersage(
        planjahr: 2027,
        stichtag: dezember,
        offenAb: offenAb,
        summen: const {11: 10000.0},
        posten: [einmalig(tag(2026, 10, 15), -300)],
      );
      expect(v.werte, isNull);
      expect(v.nachtrag, isNull);
    });

    test('vergangenes Planjahr: alle Monate aus den Summen, kein Nachtrag', () {
      final summen = {for (var m = 1; m <= 12; m++) m: 1000.0 * m + 0.1};
      final v = vorhersage(
        planjahr: 2025,
        stichtag: tag(2026, 3, 10),
        offenAb: tag(2025, 1, 1),
        summen: summen,
        posten: [einmalig(tag(2025, 6, 1), -300)],
      );
      expect(v.nachtrag, isNull);
      for (var i = 0; i < 12; i++) {
        expect(bits(v.werte![i]), bits(summen[i + 1]!), reason: 'Monat ${i + 1}');
      }
    });

    group('falsch datierter Haken', () {
      // Abhaken seit dem 20.12.2026, Stichtag 21.12.2026. Die Nebenkosten
      // wurden im November gezahlt und stecken in der Summe Ende November.
      final heute = tag(2026, 12, 21);
      final ab = tag(2026, 12, 20);
      final faellig = tag(2026, 11, 14);

      test('ohne Haken: früher, Dezember 10.500', () {
        expect(
          postenzustand(faelligAm: faellig, bezahltAm: null, stichtag: heute, offenAb: ab),
          Postenzustand.frueher,
        );
        final v = dezemberMit([einmalig(faellig, -242.25)], stichtag: heute, ab: ab);
        expect(v.werte![11], 10500);
        expect(v.nachtrag, isNull);
      });

      test('mit dem heutigen Tag abgehakt: zählt doppelt, 10.257,75', () {
        final v = dezemberMit(
          [einmalig(faellig, -242.25, bezahlt: heute)],
          stichtag: heute,
          ab: ab,
        );
        expect(v.werte![11], 10257.75);
      });

      test('mit der Vorbelegung abgehakt: zählt einmal, 10.500', () {
        final bezahlt = vorgabeBezahltAm(
          faelligAm: faellig,
          bezahltAm: null,
          zustand: Postenzustand.frueher,
          stichtag: heute,
        );
        expect(bezahlt, faellig);
        final v = dezemberMit(
          [einmalig(faellig, -242.25, bezahlt: bezahlt)],
          stichtag: heute,
          ab: ab,
        );
        expect(v.werte![11], 10500);
        expect(v.nachtrag, isNull);
      });
    });

    group('wann es keinen Nachtrag gibt', () {
      final plan2026 = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        einnahmen: [monatlich(500)],
      );
      final summen = [for (var m = 1; m <= 12; m++) m == 11 ? 10000.0 : null];
      final posten = <UeberfaelligerPosten>[(faelligAm: tag(2026, 10, 15), betrag: -300)];

      test('mit allem, was es braucht, gibt es einen', () {
        expect(
          prognosenachtrag(plan2026, dezember, summen, posten),
          (monat: tag(2026, 12, 1), anzahl: 1, summe: -300.0),
        );
      });

      test('Planjahr nach dem Jahr des Stichtags', () {
        expect(prognosenachtrag(plan2026, tag(2025, 12, 20), summen, posten), isNull);
      });

      test('noch kein Monat vorbei (Januar)', () {
        expect(prognosenachtrag(plan2026, tag(2026, 1, 31), summen, posten), isNull);
      });

      test('alle zwölf Monate vorbei (vergangenes Planjahr)', () {
        // Bei gleichem Jahr ist nie ein ganzes Planjahr vorbei; diesen Fall
        // fängt deshalb schon der Vergleich der Jahre ab.
        final alle = [for (var m = 1; m <= 12; m++) 10000.0];
        expect(prognosenachtrag(plan2026, tag(2027, 1, 8), alle, posten), isNull);
      });

      test('kein vorbeigegangener Monat mit Summe', () {
        expect(
          prognosenachtrag(plan2026, dezember, List<double?>.filled(12, null), posten),
          isNull,
        );
        // Eine Summe im laufenden Monat zählt nicht.
        final nurDezember = [for (var m = 1; m <= 12; m++) m == 12 ? 10000.0 : null];
        expect(prognosenachtrag(plan2026, dezember, nurDezember, posten), isNull);
      });

      test('kein Posten passt', () {
        expect(prognosenachtrag(plan2026, dezember, summen, const []), isNull);
        expect(
          prognosenachtrag(plan2026, dezember, summen, [
            (faelligAm: tag(2026, 12, 1), betrag: -300),
            (faelligAm: tag(2027, 1, 5), betrag: -300),
          ]),
          isNull,
        );
      });

      test('Uhrzeiten an Monats- und Jahresgrenzen ordnen nach dem Kalendertag', () {
        expect(
          prognosenachtrag(plan2026, DateTime.utc(2026, 12, 20, 18), summen, [
            (faelligAm: DateTime.utc(2026, 11, 30, 23, 59), betrag: -300),
            (faelligAm: DateTime.utc(2026, 12, 1, 0, 1), betrag: -90),
          ]),
          (monat: tag(2026, 12, 1), anzahl: 1, summe: -300.0),
        );
        expect(
          prognosenachtrag(plan2026, dezember, summen, [
            (faelligAm: DateTime(2025, 12, 31, 23, 30), betrag: -50),
          ])?.anzahl,
          1,
        );
      });

      test('es braucht zwölf Monatssummen', () {
        expect(() => prognosenachtrag(plan2026, dezember, [10000], posten), throwsArgumentError);
      });
    });

    test('ohne überfällige Posten gleicht jeder Wert Bit für Bit dem bisherigen', () {
      final plan = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 1234.567,
        einnahmen: [monatlich(4000.1)],
        ausgaben: [monatlich(1200.3), monatlich(0.7)],
        aufEigeneKonten: [monatlich(0.3)],
        abrechnungen: [(faelligAm: tag(2026, 7, 14), betrag: -242.25, beruecksichtigen: true)],
      );
      final summenListen = <List<double?>>[
        [for (var m = 1; m <= 12; m++) m == 5 ? 9876.543 + 0.1 + 0.2 : null],
        [for (var m = 1; m <= 12; m++) m.isEven ? 1000.0 * m + 0.1 : null],
        [for (var m = 1; m <= 12; m++) 333.3 * m],
      ];
      final stichtage = [
        tag(2026, 1, 15),
        tag(2026, 2, 1),
        tag(2026, 6, 15),
        tag(2026, 12, 31),
        tag(2027, 1, 8),
        tag(2025, 12, 20),
      ];
      // Überfällig, aber nach dem letzten Monat mit Summe fällig.
      final nachDemLetzten = <UeberfaelligerPosten>[(faelligAm: tag(2026, 12, 31), betrag: -300)];
      for (final summen in summenListen) {
        for (final stichtag in stichtage) {
          final grund = '$stichtag, $summen';
          final bisher = bisherigePrognose(plan, stichtag, summen);
          final ohne = berechneKontostandprognose(plan, stichtag, summen);
          final leer = berechneKontostandprognose(plan, stichtag, summen, ueberfaellig: const []);
          final unpassend =
              berechneKontostandprognose(plan, stichtag, summen, ueberfaellig: nachDemLetzten);
          if (bisher == null) {
            expect([ohne, leer, unpassend], [null, null, null], reason: grund);
            continue;
          }
          for (final werte in [ohne!, leer!, unpassend!]) {
            expect([for (final w in werte) bits(w)], [for (final w in bisher) bits(w)],
                reason: grund);
          }
        }
      }
    });
  });
}

/// Ein Monat mit Giro und Tagesgeld: Gehalt 4.000, Miete 1.200,
/// Lebensmittel 700, Sonstiges 500, Sparrate 300 aufs Tagesgeld.
/// Giro +1.300, Tagesgeld +300.
void sparmonat(Map<int, List<Kontobewegung>> bewegungen, int m) {
  DateTime d(int t) => tag(2027, m, t);
  dazu(bewegungen, giro, bewegung(d(1), 4000));
  dazu(bewegungen, giro, bewegung(d(3), -1200));
  dazu(bewegungen, giro, bewegung(d(6), -300));
  dazu(bewegungen, giro, bewegung(d(12), -700));
  dazu(bewegungen, giro, bewegung(d(20), -500));
  dazu(bewegungen, tagesgeld, bewegung(d(6), 300));
}

/// Das Haushaltsbuch dazu: Einnahmen 4.000, Ausgaben 2.700.
List<Buchung> sparmonatIst(int m) => [
      einnahme(tag(2027, m, 1), 4000),
      ausgabe(tag(2027, m, 3), 1200),
      ausgabe(tag(2027, m, 6), 300),
      ausgabe(tag(2027, m, 12), 700),
      ausgabe(tag(2027, m, 20), 500),
    ];

/// Ein einmaliger Posten mit Fälligkeit, geplantem Betrag, „bezahlt am“,
/// tatsächlichem Betrag und „Im Plan berücksichtigen“.
typedef EinmaligerPosten = ({
  DateTime? faellig,
  double betrag,
  DateTime? bezahlt,
  double? ist,
  bool imPlan,
});

EinmaligerPosten einmalig(
  DateTime? faellig,
  double betrag, {
  DateTime? bezahlt,
  double? ist,
  bool imPlan = true,
}) =>
    (faellig: faellig, betrag: betrag, bezahlt: bezahlt, ist: ist, imPlan: imPlan);

typedef Vorhersage = ({List<double>? werte, Prognosenachtrag? nachtrag});

/// Die Prognose, wie die App sie aus einmaligen Posten rechnet: Der Plan nimmt
/// den wirksamen Tag und Betrag, nachgetragen werden die überfälligen Posten,
/// die im Plan zählen. [summen] nennt je Monat (1 bis 12) die Summe der
/// Konten; Monate ohne Eintrag haben keine. Ohne Angabe sind die Einnahmen
/// 500 je Monat, sonst gibt es nichts.
Vorhersage vorhersage({
  required int planjahr,
  required DateTime stichtag,
  required DateTime? offenAb,
  required Map<int, double> summen,
  List<EinmaligerPosten> posten = const [],
  List<PlanPosten>? einnahmen,
}) {
  final plan = berechneJahresplan(
    planjahr: planjahr,
    anfangssaldo: 0,
    einnahmen: einnahmen ?? [monatlich(500)],
    abrechnungen: [
      for (final p in posten)
        (
          faelligAm: wirksamerTag(faelligAm: p.faellig, bezahltAm: p.bezahlt),
          betrag: wirksamerBetrag(betrag: p.betrag, bezahltAm: p.bezahlt, istBetrag: p.ist),
          beruecksichtigen: p.imPlan,
        ),
    ],
  );
  final ueberfaellig = <UeberfaelligerPosten>[
    for (final p in posten)
      if (p.imPlan &&
          postenzustand(
                faelligAm: p.faellig,
                bezahltAm: p.bezahlt,
                stichtag: stichtag,
                offenAb: offenAb,
              ) ==
              Postenzustand.ueberfaellig)
        (faelligAm: p.faellig!, betrag: p.betrag),
  ];
  final liste = [for (var m = 1; m <= 12; m++) summen[m]];
  return (
    werte: berechneKontostandprognose(plan, stichtag, liste, ueberfaellig: ueberfaellig),
    nachtrag: prognosenachtrag(plan, stichtag, liste, ueberfaellig),
  );
}

/// Die Bits einer Zahl – so fällt jeder Unterschied auf, auch der zwischen
/// 0.0 und -0.0.
int bits(double d) => (ByteData(8)..setFloat64(0, d)).getInt64(0);

/// Die Prognose, wie sie ohne überfällige einmalige Posten gerechnet wurde –
/// der Maßstab dafür, dass ohne sie jedes Bit gleich bleibt.
List<double>? bisherigePrognose(Jahresplan plan, DateTime stichtag, List<double?> summen) {
  final ist = anzahlIstMonate(plan.jahr, stichtag);
  var mitSumme = false;
  var vorwert = plan.anfangssaldo;
  final werte = <double>[];
  for (var i = 0; i < 12; i++) {
    final summe = summen[i];
    final m = plan.monate[i];
    if (i < ist && summe != null) {
      mitSumme = true;
      vorwert = summe;
    } else {
      vorwert = vorwert + m.saldo + m.aufEigeneKonten;
    }
    werte.add(vorwert);
  }
  return mitSumme ? werte : null;
}
