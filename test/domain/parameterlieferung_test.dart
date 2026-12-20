import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:flutter_test/flutter_test.dart';

Parameterzeile _z(String schluessel, int jahr, double wert, [String hinweis = '']) =>
    (schluessel: schluessel, jahr: jahr, wert: wert, hinweis: hinweis);

/// Eine kleine erste Lieferung für 2026, wie sie jede Datenbank beim Anlegen hat.
const _eins = Parameterlieferung(nummer: 1, jahre: {
  2026: [
    GelieferterWert('P_GFB', 12348, '§ 32a EStG 2026'),
    GelieferterWert('P_KiSt', 0.09, 'BY/BW: 8 %'),
    GelieferterWert('P_KVZusatz', 0.029, 'eigene Kasse prüfen'),
  ],
});

const _zwei = Parameterlieferung(nummer: 2, jahre: {
  2027: [
    GelieferterWert('P_GFB', 12600, '§ 32a EStG 2027', vorlaeufig: true),
    GelieferterWert('P_KiSt', 0.09, 'BY/BW: 8 %'),
    GelieferterWert('P_KVZusatz', 0.031, 'eigene Kasse prüfen'),
  ],
});

/// Eine Berichtigung: der Grundfreibetrag 2027 ist jetzt beschlossen.
const _drei = Parameterlieferung(nummer: 3, jahre: {
  2027: [
    GelieferterWert('P_GFB', 12650, '§ 32a EStG 2027 (beschlossen)'),
    GelieferterWert('P_KiSt', 0.09, 'BY/BW: 8 %'),
    GelieferterWert('P_KVZusatz', 0.031, 'eigene Kasse prüfen'),
  ],
});

List<Parameterzeile> _bestand2026({double kiSt = 0.09, double kvZusatz = 0.029}) => [
      _z('P_GFB', 2026, 12348, '§ 32a EStG 2026'),
      _z('P_KiSt', 2026, kiSt, 'BY/BW: 8 %'),
      _z('P_KVZusatz', 2026, kvZusatz, 'eigene Kasse prüfen'),
    ];

Set<(String, int, double)> _neu(Lieferplan plan) =>
    {for (final n in plan.neu) (n.schluessel, n.jahr, n.wert)};

Parameterjahr _jahr({required int stand, int anzahl = 65, int ohneStand = 0, int vorlaeufig = 0}) =>
    Parameterjahr(
      satz: const Parametersatz(2027, {}),
      stand: stand,
      anzahl: anzahl,
      ohneStand: ohneStand,
      vorlaeufig: vorlaeufig,
    );

void main() {
  group('gleicherParameterwert', () {
    test('Prozente aus der Eingabe gleichen den gelieferten Bruchteilen', () {
      expect(gleicherParameterwert(2.9 / 100, 0.029), isTrue);
      expect(gleicherParameterwert(3.6 / 100, 0.036), isTrue);
      expect(gleicherParameterwert(11.9 / 100, 0.119), isTrue);
      expect(gleicherParameterwert(12348, 12348.0000001), isTrue);
      expect(gleicherParameterwert(0, 0), isTrue);
    });

    test('eine echte Änderung bleibt verschieden', () {
      expect(gleicherParameterwert(0.08, 0.09), isFalse);
      expect(gleicherParameterwert(12348, 12349), isFalse);
    });
  });

  group('planeLieferung', () {
    test('legt die Werte eines neuen Jahres an, auch einen persönlichen wie geliefert', () {
      final plan = planeLieferung(
        bestand: _bestand2026(kvZusatz: 2.9 / 100),
        lieferungen: const [_eins, _zwei],
        eingespielt: 1,
      );
      expect(_neu(plan), {
        ('P_GFB', 2027, 12600.0),
        ('P_KiSt', 2027, 0.09),
        ('P_KVZusatz', 2027, 0.031),
      });
      expect(plan.ersetzt, isEmpty);
      expect(plan.beibehalten, isEmpty);
      expect(plan.stand, 2);
      expect(plan.leer, isFalse);
      final gfb = plan.neu.singleWhere((n) => n.schluessel == 'P_GFB');
      expect(gfb.hinweis, '§ 32a EStG 2027');
      expect(gfb.bezeichnung, 'Grundfreibetrag');
    });

    test('ein geänderter persönlicher Wert bekommt keinen neuen Stand', () {
      final plan = planeLieferung(
        bestand: _bestand2026(kiSt: 0.08, kvZusatz: 0.025),
        lieferungen: const [_eins, _zwei],
        eingespielt: 1,
      );
      expect(_neu(plan), {('P_GFB', 2027, 12600.0)});
      expect(plan.beibehalten, {
        (schluessel: 'P_KiSt', jahr: 2027),
        (schluessel: 'P_KVZusatz', jahr: 2027),
      });
    });

    test('ein eigener Stand vorab, ein gelöschter Stand und ein ganz gelöschter Schlüssel bleiben',
        () {
      // P_KiSt 2027 vom Nutzer angelegt, P_KVZusatz ganz gelöscht.
      final plan = planeLieferung(
        bestand: [
          _z('P_GFB', 2026, 12348),
          _z('P_KiSt', 2026, 0.09),
          _z('P_KiSt', 2027, 0.085),
        ],
        lieferungen: const [_eins, _zwei],
        eingespielt: 1,
      );
      expect(_neu(plan), {('P_GFB', 2027, 12600.0)});
      expect(plan.ersetzt, isEmpty);

      // Ein schon eingespielter und dann gelöschter Stand 2027 kommt nicht wieder.
      final wieder = planeLieferung(
        bestand: _bestand2026(),
        lieferungen: const [_eins, _zwei],
        eingespielt: 2,
      );
      expect(wieder.leer, isTrue);
      expect(wieder.stand, 2);
    });

    test('ein neuer Schlüssel kommt für jedes Jahr, für das die Lieferung ihn bringt', () {
      const neuerSchluessel = Parameterlieferung(nummer: 2, jahre: {
        2026: [
          GelieferterWert('P_Neu', 0, 'gab es noch nicht',
              bezeichnung: 'Neuer Wert', einheit: Parametereinheit.euro),
        ],
        2027: [GelieferterWert('P_Neu', 100, 'ab 2027')],
      });
      final plan = planeLieferung(
        bestand: _bestand2026(),
        lieferungen: const [_eins, neuerSchluessel],
        eingespielt: 1,
      );
      expect(_neu(plan), {('P_Neu', 2026, 0.0), ('P_Neu', 2027, 100.0)});
      expect({for (final n in plan.neu) n.bezeichnung}, {'Neuer Wert'});
    });

    test('eine Berichtigung ersetzt nur einen unveränderten gelieferten Wert', () {
      List<Parameterzeile> mit(double? gfb2027) => [
            ..._bestand2026(),
            if (gfb2027 != null) _z('P_GFB', 2027, gfb2027, '§ 32a EStG 2027'),
            _z('P_KiSt', 2027, 0.09, 'BY/BW: 8 %'),
            _z('P_KVZusatz', 2027, 0.031, 'eigene Kasse prüfen'),
          ];
      const alle = [_eins, _zwei, _drei];

      final unveraendert = planeLieferung(bestand: mit(12600), lieferungen: alle, eingespielt: 2);
      expect(unveraendert.neu, isEmpty);
      expect(unveraendert.ersetzt, hasLength(1));
      final e = unveraendert.ersetzt.single;
      expect((e.schluessel, e.jahr, e.alt, e.wert), ('P_GFB', 2027, 12600.0, 12650.0));
      expect(e.hinweis, '§ 32a EStG 2027 (beschlossen)');
      expect(unveraendert.stand, 3);

      final geaendert = planeLieferung(bestand: mit(12700), lieferungen: alle, eingespielt: 2);
      expect(geaendert.leer, isTrue);

      final geloescht = planeLieferung(bestand: mit(null), lieferungen: alle, eingespielt: 2);
      expect(geloescht.leer, isTrue);
    });

    test('ein beibehaltener persönlicher Wert bleibt auch bei der Berichtigung beibehalten', () {
      final plan = planeLieferung(
        bestand: [..._bestand2026(kiSt: 0.08), _z('P_GFB', 2027, 12600)],
        lieferungen: const [_eins, _zwei, _drei],
        eingespielt: 2,
      );
      expect(plan.neu, isEmpty);
      expect(plan.beibehalten, isEmpty);
      expect(plan.ersetzt.single.schluessel, 'P_GFB');
    });

    test('zwei Lieferungen auf einmal: die Berichtigung greift auf frisch geplante Zeilen', () {
      final plan = planeLieferung(
        bestand: _bestand2026(),
        lieferungen: const [_eins, _zwei, _drei],
        eingespielt: 1,
      );
      expect(plan.ersetzt, isEmpty);
      expect(_neu(plan), {
        ('P_GFB', 2027, 12650.0),
        ('P_KiSt', 2027, 0.09),
        ('P_KVZusatz', 2027, 0.031),
      });
      expect(plan.stand, 3);
    });

    test('ist die höchste Lieferung eingespielt, ist der Plan leer', () {
      final plan = planeLieferung(
        bestand: _bestand2026(),
        lieferungen: const [_eins, _zwei],
        eingespielt: 2,
      );
      expect(plan.leer, isTrue);
      expect(plan.beibehalten, isEmpty);
      expect(plan.stand, 2);
    });
  });

  group('herkunft', () {
    const alle = [_eins, _zwei];
    Parameterherkunft h(String k, int jahr, double wert) =>
        herkunft(schluessel: k, jahr: jahr, wert: wert, lieferungen: alle);

    test('geliefert, vorläufig, eigen und ohne Lieferung', () {
      expect(h('P_GFB', 2026, 12348), Parameterherkunft.geliefert);
      expect(h('P_GFB', 2027, 12600), Parameterherkunft.vorlaeufig);
      expect(h('P_GFB', 2027, 12500), Parameterherkunft.eigen);
      expect(h('P_GFB', 2028, 13000), Parameterherkunft.ohneLieferung);
      expect(h('P_KVZusatz', 2026, 2.9 / 100), Parameterherkunft.geliefert);
    });

    test('ein Wert, der nur einem älteren gelieferten gleicht, ist eigen', () {
      expect(
        herkunft(
          schluessel: 'P_GFB',
          jahr: 2027,
          wert: 12600,
          lieferungen: const [_eins, _zwei, _drei],
        ),
        Parameterherkunft.eigen,
      );
      expect(gelieferterWert('P_GFB', 2027, const [_eins, _zwei, _drei])!.wert, 12650);
      expect(gelieferterWert('P_GFB', 2028, const [_eins, _zwei]), isNull);
    });
  });

  group('lieferaenderung', () {
    // Als Map, damit die Listen Element für Element verglichen werden.
    Map<String, Object> e({
      bool erstmals = false,
      List<String> bestaetigt = const [],
      List<String> berichtigt = const [],
      List<String> neu = const [],
    }) =>
        {'erstmals': erstmals, 'bestaetigt': bestaetigt, 'berichtigt': berichtigt, 'neu': neu};

    Map<String, Object> a(
      List<Parameterlieferung> lieferungen, {
      required int gemeldet,
      required int eingespielt,
      int jahr = 2027,
    }) {
      final x = lieferaenderung(
        jahr: jahr,
        lieferungen: lieferungen,
        gemeldet: gemeldet,
        eingespielt: eingespielt,
      );
      return e(
        erstmals: x.erstmals,
        bestaetigt: x.bestaetigt,
        berichtigt: x.berichtigt,
        neu: x.neu,
      );
    }

    // Der Grundfreibetrag der zweiten Lieferung, jetzt beschlossen.
    const bestaetigt = Parameterlieferung(nummer: 3, jahre: {
      2027: [GelieferterWert('P_GFB', 12600, '§ 32a EStG 2027')],
    });

    test('kannte keine frühere Lieferung das Jahr, ist es erstmals eingetragen', () {
      expect(a(const [_eins, _zwei], gemeldet: 1, eingespielt: 2), e(erstmals: true));
      expect(a(const [_eins, _zwei, _drei], gemeldet: 1, eingespielt: 3), e(erstmals: true));
    });

    test('nennt keine offene Lieferung das Jahr, ist nichts zu melden', () {
      expect(a(const [_eins, _zwei], gemeldet: 2, eingespielt: 2), e());
      expect(a(const [_eins, _zwei, _drei], gemeldet: 3, eingespielt: 2), e());
      // Die offene Lieferung bringt nur 2027.
      expect(a(const [_eins, _zwei], gemeldet: 1, eingespielt: 2, jahr: 2026), e());
      // Eine Lieferung über der eingespielten zählt nicht.
      expect(a(const [_eins, _zwei, _drei], gemeldet: 2, eingespielt: 2), e());
    });

    test('ein Schlüssel, den es im Jahr vorher nicht gab, ist neu', () {
      const neu = Parameterlieferung(nummer: 3, jahre: {
        2027: [
          GelieferterWert('P_GFB', 12600, '§ 32a EStG 2027', vorlaeufig: true),
          GelieferterWert('P_Neu', 5, 'ab 2027',
              bezeichnung: 'Neu', einheit: Parametereinheit.euro),
        ],
      });
      expect(a(const [_eins, _zwei, neu], gemeldet: 2, eingespielt: 3), e(neu: ['P_Neu']));
    });

    test('eine andere Zahl ist berichtigt, gleiche Zahl und Vorläufigkeit zählen nicht', () {
      expect(a(const [_eins, _zwei, _drei], gemeldet: 2, eingespielt: 3),
          e(berichtigt: ['P_GFB']));
    });

    test('dieselbe Zahl, nicht mehr vorläufig, ist bestätigt', () {
      expect(a(const [_eins, _zwei, bestaetigt], gemeldet: 2, eingespielt: 3),
          e(bestaetigt: ['P_GFB']));
    });

    test('jede Liste ist nach dem Schlüssel sortiert und nennt keinen doppelt', () {
      const erste = Parameterlieferung(nummer: 3, jahre: {
        2027: [
          GelieferterWert('P_Zwei', 2, ''),
          GelieferterWert('P_KVZusatz', 0.033, 'eigene Kasse prüfen'),
          GelieferterWert('P_Eins', 1, ''),
        ],
      });
      const zweite = Parameterlieferung(nummer: 4, jahre: {
        2027: [
          GelieferterWert('P_KiSt', 0.08, 'BY/BW: 8 %'),
          GelieferterWert('P_Eins', 1, ''),
          GelieferterWert('P_GFB', 12500, '§ 32a EStG 2027'),
        ],
      });
      expect(a(const [_eins, _zwei, erste, zweite], gemeldet: 2, eingespielt: 4),
          e(berichtigt: ['P_GFB', 'P_KVZusatz', 'P_KiSt'], neu: ['P_Eins', 'P_Zwei']));
    });

    test('nur ein anderer Hinweis zählt nirgends', () {
      const hinweis = Parameterlieferung(nummer: 3, jahre: {
        2027: [GelieferterWert('P_GFB', 12600, 'anderer Hinweis', vorlaeufig: true)],
      });
      expect(a(const [_eins, _zwei, hinweis], gemeldet: 2, eingespielt: 3), e());
      // Vorläufig geworden ist auch nicht bestätigt.
      const zurueck = Parameterlieferung(nummer: 3, jahre: {
        2027: [GelieferterWert('P_KiSt', 0.09, 'BY/BW: 8 %', vorlaeufig: true)],
      });
      expect(a(const [_eins, _zwei, zurueck], gemeldet: 2, eingespielt: 3), e());
    });

    test('erst vorläufig berichtigt, dann bestätigt: zählt nur als berichtigt', () {
      const vorlaeufigBerichtigt = Parameterlieferung(nummer: 3, jahre: {
        2027: [GelieferterWert('P_GFB', 12650, '§ 32a EStG 2027', vorlaeufig: true)],
      });
      const dannBestaetigt = Parameterlieferung(nummer: 4, jahre: {
        2027: [GelieferterWert('P_GFB', 12650, '§ 32a EStG 2027')],
      });
      const alle = [_eins, _zwei, vorlaeufigBerichtigt, dannBestaetigt];
      expect(a(alle, gemeldet: 2, eingespielt: 4), e(berichtigt: ['P_GFB']));
      // Gemeldet war die Berichtigung schon: Dann bleibt die Bestätigung.
      expect(a(alle, gemeldet: 3, eingespielt: 4), e(bestaetigt: ['P_GFB']));
      // Die vierte ist noch nicht eingespielt.
      expect(a(alle, gemeldet: 2, eingespielt: 3), e(berichtigt: ['P_GFB']));
    });

    test('die Reihenfolge der Liste spielt keine Rolle', () {
      const neu = Parameterlieferung(nummer: 4, jahre: {
        2027: [
          GelieferterWert('P_KVZusatz', 0.033, 'eigene Kasse prüfen'),
          GelieferterWert('P_Neu', 5, 'ab 2027',
              bezeichnung: 'Neu', einheit: Parametereinheit.euro),
        ],
      });
      const sortiert = [_eins, _zwei, bestaetigt, neu];
      final erwartet = e(bestaetigt: ['P_GFB'], berichtigt: ['P_KVZusatz'], neu: ['P_Neu']);
      expect(a(sortiert, gemeldet: 2, eingespielt: 4), erwartet);
      expect(a(sortiert.reversed.toList(), gemeldet: 2, eingespielt: 4), erwartet);
      expect(a(const [neu, _zwei, bestaetigt, _eins], gemeldet: 2, eingespielt: 4), erwartet);
      expect(a(const [neu, _zwei, bestaetigt, _eins], gemeldet: 1, eingespielt: 4),
          e(erstmals: true));
    });

    test('die Lieferungen der App: die dritte bestätigt neun Werte für 2027', () {
      expect(
        a(parameterlieferungen, gemeldet: 2, eingespielt: 3),
        e(bestaetigt: [
          'P_AVHoechst',
          'P_FBAlleinerz',
          'P_PVKinderlos',
          'P_RBPaar',
          'P_RBSingle',
          'P_WoGFaktor',
          'P_WoGHeizMehr',
          'P_WoGKlimaMehr',
          'P_WoGMin',
        ]),
      );
      expect(a(parameterlieferungen, gemeldet: 1, eingespielt: 3), e(erstmals: true));
      expect(a(parameterlieferungen, gemeldet: 1, eingespielt: 2), e(erstmals: true));
    });
  });

  group('staendeFuerJahr', () {
    final staende = [_z('P_GFB', 2026, 1), _z('P_GFB', 2028, 2), _z('P_KiSt', 2027, 3)];
    Map<String, double> fuer(int jahr) => {
          for (final e in staendeFuerJahr(jahr, staende,
                  schluessel: (z) => z.schluessel, ab: (z) => z.jahr)
              .entries)
            e.key: e.value.wert,
        };

    test('der jüngste Stand nicht nach dem Jahr', () {
      expect(fuer(2027), {'P_GFB': 1, 'P_KiSt': 3});
      expect(fuer(2030), {'P_GFB': 2, 'P_KiSt': 3});
    });

    test('vor dem ersten Stand der früheste spätere', () {
      expect(fuer(2025), {'P_GFB': 1, 'P_KiSt': 3});
      expect(fuer(2026), {'P_GFB': 1, 'P_KiSt': 3});
    });
  });

  group('berechneJahresuebersicht', () {
    const lieferungen = [
      _eins,
      Parameterlieferung(nummer: 2, jahre: {
        2027: [
          GelieferterWert('P_GFB', 12600, '§ 32a EStG 2027', vorlaeufig: true),
          GelieferterWert('P_KiSt', 0.09, 'BY/BW: 8 %'),
          GelieferterWert('P_KVZusatz', 0.031, 'eigene Kasse prüfen'),
          GelieferterWert('P_KiG', 259, 'ab 2026'),
          GelieferterWert('P_ANPausch', 1430, '§ 9a EStG'),
          GelieferterWert('P_SparerPB', 1000, '§ 20 Abs. 9 EStG'),
          GelieferterWert('P_Km', 0.38, 'ab 2026 ab dem 1. km'),
        ],
      }),
    ];

    test('jeder Status, sortiert nach Status und Bezeichnung, mit Zählung', () {
      final u = berechneJahresuebersicht(
        jahr: 2027,
        bestand: [
          _z('P_GFB', 2026, 12348, '§ 32a EStG 2026'),
          _z('P_GFB', 2027, 12600, '§ 32a EStG 2027'),
          _z('P_KiSt', 2026, 0.08, 'BY/BW: 8 %'),
          _z('P_KVZusatz', 2026, 0.031, 'eigene Kasse prüfen'),
          _z('P_KiG', 2026, 259, 'ab 2026'),
          _z('P_ANPausch', 2026, 1230, '§ 9a EStG'),
          _z('P_ANPausch', 2027, 1430, '§ 9a EStG'),
          _z('P_SparerPB', 2026, 1000, '§ 20 Abs. 9 EStG'),
          _z('P_SparerPB', 2027, 1000, '§ 20 Abs. 9 EStG'),
          _z('P_Km', 2026, 0.38, 'ab 2026 ab dem 1. km'),
          _z('P_Km', 2027, 0.40, 'ab 2026 ab dem 1. km'),
        ],
        lieferungen: lieferungen,
      );
      expect([for (final z in u.zeilen) (z.schluessel, z.status)], [
        ('P_GFB', Vergleichsstatus.vorlaeufig),
        // Kindergeld und KV-Zusatzbeitrag (gleich dem gelieferten) ohne Stand –
        // nach Bezeichnung ohne Rücksicht auf Groß- und Kleinschreibung.
        ('P_KiG', Vergleichsstatus.ohneStand),
        ('P_KVZusatz', Vergleichsstatus.ohneStand),
        ('P_KiSt', Vergleichsstatus.beibehalten),
        ('P_Km', Vergleichsstatus.eigenerWert),
        ('P_ANPausch', Vergleichsstatus.geaendert),
        ('P_SparerPB', Vergleichsstatus.unveraendert),
      ]);
      expect(u.anzahl(Vergleichsstatus.ohneStand), 2);
      expect(u.anzahl(Vergleichsstatus.geaendert), 1);
      expect(u.aenderungen, hasLength(6));

      final kiSt = u.zeilen.singleWhere((z) => z.schluessel == 'P_KiSt');
      expect((kiSt.vorjahr, kiSt.wert, kiSt.geliefert), (0.08, 0.08, 0.09));
      expect(kiSt.bezeichnung, 'Kirchensteuersatz');
      expect(kiSt.einheit, Parametereinheit.prozent);
      final kiG = u.zeilen.singleWhere((z) => z.schluessel == 'P_KiG');
      expect((kiG.wert, kiG.hinweis), (259.0, 'ab 2026'));
      final gfb = u.zeilen.singleWhere((z) => z.schluessel == 'P_GFB');
      expect((gfb.vorjahr, gfb.wert, gfb.hinweis), (12348.0, 12600.0, '§ 32a EStG 2027'));
    });

    test('ohne jede Lieferung für das Jahr steht alles ohne Stand', () {
      final u = berechneJahresuebersicht(
        jahr: 2027,
        bestand: _bestand2026(),
        lieferungen: const [_eins],
      );
      expect({for (final z in u.zeilen) z.status}, {Vergleichsstatus.ohneStand});
      expect(u.anzahl(Vergleichsstatus.ohneStand), 3);
    });
  });

  group('parameterZusatz', () {
    test('alle Lagen', () {
      expect(parameterZusatz(2026, _jahr(stand: 2026)), 'Parameter Stand 2026');
      expect(parameterZusatz(2027, _jahr(stand: 2027)), 'Parameter Stand 2027');
      expect(parameterZusatz(2027, _jahr(stand: 2027, vorlaeufig: 2)),
          'Parameter Stand 2027, 2 vorläufig');
      expect(parameterZusatz(2028, _jahr(stand: 2027, ohneStand: 65)),
          'Parameter Stand 2027 – für 2028 prüfen');
      expect(parameterZusatz(2025, _jahr(stand: 2026, ohneStand: 65)),
          'Parameter Stand 2026 – für 2025 prüfen');
      expect(parameterZusatz(2020, _jahr(stand: 2026, ohneStand: 65)),
          'Parameter Stand 2026 – für 2020 prüfen');
      expect(parameterZusatz(2027, _jahr(stand: 2027, ohneStand: 3)),
          '3 Parameter ohne Stand 2027 – prüfen');
      expect(parameterZusatz(2028, _jahr(stand: 2028, ohneStand: 64)),
          '64 Parameter ohne Stand 2028 – prüfen');
      // Ist das Einspielen gescheitert, fehlt jeder Stand des Jahres.
      expect(parameterZusatz(2027, _jahr(stand: 2026, ohneStand: 65)),
          'Parameter Stand 2026 – für 2027 prüfen');
    });
  });
}
