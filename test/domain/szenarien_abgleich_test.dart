// Abgleich des Szenario- und Krisenrechners mit dem Blatt „Szenarien“ der
// Original-Finanzmappe.
import 'package:finanzplanung/domain/szenarien/szenarien.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('szenarien') as Map<String, dynamic>;
  final sollSpalten = soll['spalten'] as Map<String, dynamic>;
  final sollAnnahmen = soll['annahmen'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();
  Matcher nahe(Object? wert) => closeTo(zahl(wert), 1e-6);

  final eingaben = szenarioeingabenAus(mappe);
  final grundlagen = szenariogrundlagenAus(mappe);
  final rechnung = Szenariorechnung.berechne(eingaben: eingaben, grundlagen: grundlagen);

  /// Ein Szenario mit frei gewählten Werten.
  Szenario szenario({
    double einnahmen = 3000,
    double ausgaben = 3000,
    double mehrausgaben = 0,
    double reserven = 12000,
    DateTime? stichtag,
  }) =>
      Szenario(
        art: Szenarioart.eigenes,
        einnahmenHeute: einnahmen,
        wegfall: 0,
        ersatz: 0,
        ausgabenHeute: ausgaben,
        mehrausgaben: mehrausgaben,
        reserven: reserven,
        stichtag: stichtag ?? mappe.stichtag,
      );

  group('Grundlagen aus den anderen Blättern', () {
    test('Ø Einnahmen und Ausgaben aus dem Jahresplan, Reserven aus dem Vermögen', () {
      final basis = sollSpalten['basis'] as Map<String, dynamic>;
      expect(grundlagen.einnahmenMonat, nahe(basis['einnahmenHeute']));
      expect(grundlagen.ausgabenMonat, nahe(basis['ausgabenHeute']));
      expect(grundlagen.reserven, zahl(basis['reserven']));
      expect(grundlagen.reserven, 32100);
    });

    test('Gehälter je Person aus den Einnahmen', () {
      expect(grundlagen.gehalt1, 3250);
      expect(grundlagen.gehalt2, 1850);
      expect(grundlagen.gehalt1, zahl((sollSpalten['jobverlust1'] as Map)['wegfall']));
      expect(grundlagen.gehalt2, zahl((sollSpalten['jobverlust2'] as Map)['wegfall']));
    });

    test('Rente, Kinder und Baufinanzierung', () {
      expect(grundlagen.kinder, 1);
      expect(grundlagen.renteNetto1, closeTo(2079.17, 0.005));
      expect(grundlagen.regelaltersgrenze1, 804);
      expect(grundlagen.baufinanzierungAktiv, isFalse);
      expect(grundlagen.stressZins, isNull);
      expect(grundlagen.stressMehrbelastung, 0);
    });
  });

  group('Annahmen', () {
    test('Vorgaben entsprechen den Annahmen der Mappe', () {
      const vorgabe = Szenarioannahmen();
      expect(vorgabe.algOhneKind, sollAnnahmen['algOhneKind']);
      expect(vorgabe.algMitKind, sollAnnahmen['algMitKind']);
      expect(vorgabe.abschlagJeMonat, sollAnnahmen['abschlagJeMonat']);
      expect(vorgabe.fruehesterRentenbeginn, sollAnnahmen['fruehesterRentenbeginn']);
    });

    test('mit Kind gilt der höhere Satz des Arbeitslosengelds', () {
      expect(rechnung.algSatz, sollAnnahmen['algMitKind']);
    });

    test('Abschlag von Person 1 bei Rente mit 63', () {
      expect(rechnung.abschlagPerson1, nahe(sollAnnahmen['abschlagPerson1']));
      expect(rechnung.abschlagPerson1, closeTo(0.144, 1e-12));
    });
  });

  group('Szenarien der Mappe', () {
    const spalten = {
      Szenarioart.basis: 'basis',
      Szenarioart.jobverlust1: 'jobverlust1',
      Szenarioart.jobverlust2: 'jobverlust2',
      Szenarioart.rente63: 'rente63',
      Szenarioart.zinsanstieg: 'zinsanstieg',
      Szenarioart.eigenes: 'eigenes',
    };

    test('die Reihenfolge entspricht den Spalten C bis H', () {
      expect([for (final s in rechnung.szenarien) s.art], Szenarioart.values);
    });

    for (final MapEntry(key: art, value: spalte) in spalten.entries) {
      test('Spalte $spalte: Einnahmen, Ausgaben, Saldo und Reserve', () {
        final s = rechnung.szenario(art);
        final z = sollSpalten[spalte] as Map<String, dynamic>;
        expect(s.einnahmenHeute, nahe(z['einnahmenHeute']));
        expect(s.wegfall, nahe(z['wegfall']));
        expect(s.ersatz, nahe(z['ersatz']));
        expect(s.einnahmen, nahe(z['einnahmen']));
        expect(s.ausgabenHeute, nahe(z['ausgabenHeute']));
        expect(s.mehrausgaben, nahe(z['mehrausgaben']));
        expect(s.ausgaben, nahe(z['ausgaben']));
        expect(s.saldo, nahe(z['saldo']));
        expect(rechnung.veraenderung(s), nahe(z['veraenderung']));
        expect(s.reserven, zahl(z['reserven']));
        // In der Mappe sind alle Szenarien tragbar.
        expect(z['reichweite'], 'dauerhaft tragbar');
        expect(s.reichweite, isNull);
        expect(z['aufgebraucht'], '–');
        expect(s.aufgebraucht, isNull);
        expect(z['bewertung'], '✔ tragbar');
        expect(s.bewertung, Szenariobewertung.tragbar);
      });
    }

    test('Saldo bei Jobverlust von Person 1 (Testfall 14)', () {
      expect(rechnung.szenario(Szenarioart.jobverlust1).saldo, closeTo(1669.78, 0.005));
    });

    test('schwächstes Szenario wie auf dem Dashboard', () {
      expect(rechnung.schwaechstes.art, Szenarioart.rente63);
      expect(rechnung.schwaechstes.saldo, nahe(soll['dashboard']));
      expect(rechnung.schwaechstes.saldo, closeTo(1312.05, 0.005));
      expect(rechnung.kuerzesteReichweite, isNull);
    });
  });

  group('Gehalt einer Person', () {
    const einnahmen = <Szenarioeinnahme>[
      (bezeichnung: 'Nettogehalt Person 1', kategorie: 'Gehalt', monatlich: 3000),
      (bezeichnung: 'Gehalt MARKUS (Nebenjob)', kategorie: 'Gehalt', monatlich: 450),
      (bezeichnung: 'Nettogehalt person 2', kategorie: 'gehalt', monatlich: 1800),
      (bezeichnung: 'Weihnachtsgeld (netto)', kategorie: 'Gehalt', monatlich: 100),
      (bezeichnung: 'Altersrente Markus', kategorie: 'Rente', monatlich: 900),
    ];

    test('die Rolle zählt wie in der Mappe, ohne Rücksicht auf Groß- und Kleinschreibung', () {
      expect(gehaltVon(einnahmen, rolle: 'Person 1'), 3000);
      expect(gehaltVon(einnahmen, rolle: 'Person 2'), 1800);
    });

    test('der Name der Person zählt zusätzlich', () {
      expect(gehaltVon(einnahmen, rolle: 'Person 1', name: 'Markus'), 3450);
      expect(gehaltVon(einnahmen, rolle: 'Person 2', name: 'Petra'), 1800);
    });

    test('ein leerer Name passt auf nichts', () {
      expect(gehaltVon(einnahmen, rolle: 'Person 1', name: ' '), 3000);
    });

    test('ohne Zuordnung zählt ein Gehalt bei keiner Person', () {
      final nurWeihnachtsgeld = [einnahmen[3]];
      expect(gehaltVon(nurWeihnachtsgeld, rolle: 'Person 1', name: 'Markus'), 0);
    });
  });

  group('Abweichende Annahmen', () {
    Szenariogrundlagen mit({int? kinder, int? regelaltersgrenze = 804, bool ohneGrenze = false}) =>
        Szenariogrundlagen(
          einnahmenMonat: grundlagen.einnahmenMonat,
          ausgabenMonat: grundlagen.ausgabenMonat,
          gehalt1: grundlagen.gehalt1,
          gehalt2: grundlagen.gehalt2,
          kinder: kinder ?? grundlagen.kinder,
          renteNetto1: grundlagen.renteNetto1,
          regelaltersgrenze1: ohneGrenze ? null : regelaltersgrenze,
          baufinanzierungAktiv: false,
          stressZins: null,
          stressMehrbelastung: 0,
          reserven: grundlagen.reserven,
          stichtag: grundlagen.stichtag,
        );

    test('ohne Kind gilt der niedrigere Satz des Arbeitslosengelds', () {
      final r = Szenariorechnung.berechne(eingaben: eingaben, grundlagen: mit(kinder: 0));
      expect(r.algSatz, 0.6);
      expect(r.szenario(Szenarioart.jobverlust1).ersatz, closeTo(3250 * 0.6, 1e-9));
      expect(r.szenario(Szenarioart.jobverlust2).ersatz, closeTo(1850 * 0.6, 1e-9));
    });

    test('der Abschlag wächst mit jedem Monat vor der Regelaltersgrenze', () {
      // Regelaltersgrenze 65 Jahre: 24 Monate vor dem Rentenbeginn mit 63.
      final r = Szenariorechnung.berechne(
        eingaben: eingaben,
        grundlagen: mit(regelaltersgrenze: 65 * 12),
      );
      expect(r.abschlagPerson1, closeTo(0.072, 1e-12));
      expect(
        r.szenario(Szenarioart.rente63).ersatz,
        closeTo(grundlagen.renteNetto1 * (1 - 0.072), 1e-9),
      );
    });

    test('kein Abschlag, wenn der früheste Rentenbeginn nach der Regelaltersgrenze liegt', () {
      const spaet = Szenarioeingaben(annahmen: Szenarioannahmen(fruehesterRentenbeginn: 68));
      final r = Szenariorechnung.berechne(eingaben: spaet, grundlagen: mit());
      expect(r.abschlagPerson1, 0);
      expect(r.szenario(Szenarioart.rente63).ersatz, grundlagen.renteNetto1);
    });

    test('der Abschlag ist auf 14,4 % begrenzt', () {
      const frueh = Szenarioeingaben(annahmen: Szenarioannahmen(fruehesterRentenbeginn: 60));
      final r = Szenariorechnung.berechne(eingaben: frueh, grundlagen: mit());
      expect(r.abschlagPerson1, hoechsterRentenabschlag);
    });

    test('ohne Geburtsdatum gilt der höchste Abschlag', () {
      final r = Szenariorechnung.berechne(eingaben: eingaben, grundlagen: mit(ohneGrenze: true));
      expect(r.abschlagPerson1, hoechsterRentenabschlag);
    });

    test('ohne Eingaben ändern die vorgegebenen Szenarien nur die Einnahmen', () {
      final r = Szenariorechnung.berechne(
        eingaben: const Szenarioeingaben(),
        grundlagen: grundlagen,
      );
      for (final s in r.szenarien) {
        expect(s.mehrausgaben, 0);
      }
      expect(r.szenario(Szenarioart.eigenes).saldo, r.basis.saldo);
      expect(r.veraenderung(r.szenario(Szenarioart.jobverlust1)), closeTo(-3250 * 0.33, 1e-9));
    });
  });

  group('Zinsanstieg der Baufinanzierung', () {
    final bf = (mappe.bereich('baufinanzierung') as Map<String, dynamic>)['darlehen']
        as Map<String, dynamic>;

    test('eine aktive Baufinanzierung erhöht die Ausgaben um die Mehrbelastung', () {
      final g = szenariogrundlagenAus(mappe, baufinanzierungAktiv: true);
      final r = Szenariorechnung.berechne(eingaben: eingaben, grundlagen: g);
      final mehr = zahl(bf['stressRate']) - zahl(bf['rate']);

      expect(g.baufinanzierungAktiv, isTrue);
      expect(g.stressZins, 0.05);
      expect(g.stressMehrbelastung, closeTo(mehr, 1e-6));
      expect(mehr, closeTo(242.52, 0.005));

      final s = r.szenario(Szenarioart.zinsanstieg);
      expect(s.mehrausgaben, closeTo(mehr, 1e-6));
      expect(s.einnahmen, r.basis.einnahmen);
      expect(r.veraenderung(s), closeTo(-mehr, 1e-6));
    });

    test('ohne Baufinanzierung bleibt das Szenario beim Stand von heute', () {
      final ohne = Szenariogrundlagen.aus(
        plan: jahresplanAus(mappe),
        einnahmen: const [],
        namen: (null, null),
        kinder: 0,
        rente: rentenplanungAus(mappe),
        baufinanzierung: null,
        reserven: 0,
        stichtag: mappe.stichtag,
      );
      expect(ohne.baufinanzierungAktiv, isFalse);
      expect(ohne.stressMehrbelastung, 0);
      expect((ohne.gehalt1, ohne.gehalt2), (0, 0));
    });
  });

  group('Reserve und Bewertung', () {
    test('positiver Saldo: dauerhaft tragbar', () {
      final s = szenario(einnahmen: 3200);
      expect(s.saldo, 200);
      expect(s.tragbar, isTrue);
      expect(s.reichweite, isNull);
      expect(s.aufgebraucht, isNull);
      expect(s.bewertung, Szenariobewertung.tragbar);
    });

    test('Saldo unter 200 € ist knapp – auch bei genau null', () {
      expect(szenario(einnahmen: 3199.99).bewertung, Szenariobewertung.knapp);
      final null_ = szenario();
      expect(null_.saldo, 0);
      expect(null_.reichweite, isNull);
      expect(null_.bewertung, Szenariobewertung.knapp);
    });

    test('Defizit: Reichweite der Reserven und Monat, in dem sie aufgebraucht sind', () {
      // 12.000 € Reserve bei 800 € Defizit: 15 Monate.
      final s = szenario(mehrausgaben: 800);
      expect(s.saldo, -800);
      expect(s.reichweite, 15);
      expect(s.aufgebraucht, DateTime.utc(2028, 3, 3));
      expect(s.bewertung, Szenariobewertung.defizitGedeckt);
    });

    test('angebrochene Monate zählen beim Datum nicht mit', () {
      // 12.000 € bei 1.250 € Defizit: 9,6 Monate.
      final s = szenario(mehrausgaben: 1250);
      expect(s.reichweite, closeTo(9.6, 1e-12));
      expect(s.aufgebraucht, DateTime.utc(2027, 9, 3));
      expect(s.bewertung, Szenariobewertung.reserveKnapp);
    });

    test('genau zwölf Monate gelten als gedeckt, knapp darunter nicht', () {
      expect(szenario(mehrausgaben: 1000).bewertung, Szenariobewertung.defizitGedeckt);
      expect(szenario(mehrausgaben: 1000.01).bewertung, Szenariobewertung.reserveKnapp);
    });

    test('ohne Reserven ist das Geld sofort aufgebraucht', () {
      final s = szenario(mehrausgaben: 100, reserven: 0);
      expect(s.reichweite, 0);
      expect(s.aufgebraucht, mappe.stichtag);
      expect(s.bewertung, Szenariobewertung.reserveKnapp);
    });

    test('reichen die Reserven länger als hundert Jahre, gibt es kein Datum', () {
      final s = szenario(mehrausgaben: 0.01, reserven: 100000);
      expect(s.reichweite, greaterThan(1200));
      expect(s.aufgebraucht, isNull);
      expect(s.bewertung, Szenariobewertung.defizitGedeckt);
    });

    test('schwächstes Szenario und kürzeste Reichweite bei einem Defizit', () {
      final r = Szenariorechnung.berechne(
        eingaben: const Szenarioeingaben(eigenesWegfall: 5000, eigenesMehrausgaben: 337.72),
        grundlagen: grundlagen,
      );
      final eigenes = r.szenario(Szenarioart.eigenes);
      expect(eigenes.saldo, lessThan(0));
      expect(r.schwaechstes.art, Szenarioart.eigenes);
      expect(r.kuerzesteReichweite!.art, Szenarioart.eigenes);
      expect(eigenes.reichweite, closeTo(32100 / -eigenes.saldo, 1e-12));
      expect(r.veraenderung(eigenes), closeTo(-5337.72, 1e-9));
    });
  });
}
