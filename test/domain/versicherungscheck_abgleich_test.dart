// Abgleich des Versicherungschecks mit dem Blatt „Versicherungscheck“ der
// Original-Finanzmappe.
import 'package:finanzplanung/core/excel/suchmuster.dart';
import 'package:finanzplanung/data/seed/versicherungen.dart';
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

/// So schreibt die Mappe den Status.
const _statustext = {
  Versicherungsstatus.fehlt: '⚠ fehlt',
  Versicherungsstatus.doppelt: '● doppelt? prüfen',
  Versicherungsstatus.kuendbar: '● evtl. kündbar',
  Versicherungsstatus.nichtNoetig: '● evtl. nicht nötig',
  Versicherungsstatus.vorhanden: '✔ vorhanden',
  Versicherungsstatus.beiBedarf: '○ bei Bedarf prüfen',
  Versicherungsstatus.ohne: '–',
};

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('versicherungscheck') as Map<String, dynamic>;
  final sollZeilen = mappe.zeilen('tblVersicherungen');
  double zahl(Object? wert) => (wert as num).toDouble();

  final check = versicherungscheckAus(mappe);

  /// Der Status einer frei gewählten Versicherung.
  Versicherungsstatus status({
    Versicherungsprioritaet prioritaet = Versicherungsprioritaet.sinnvoll,
    bool relevant = true,
    bool manuell = false,
    int vertraege = 0,
  }) =>
      Versicherungspruefung(
        versicherung: Versicherung(
          bezeichnung: 'Test',
          prioritaet: prioritaet,
          manuellVorhanden: manuell,
        ),
        relevant: relevant,
        vertraege: [for (var i = 0; i < vertraege; i++) 'Vertrag $i'],
        beitragJahr: 0,
      ).status;

  /// Ein Check mit einer einzigen Versicherung zum Suchbegriff [suchbegriff].
  Versicherungspruefung pruefung(
    String suchbegriff,
    List<Versicherungsvertrag> vertraege, {
    Relevanzregel relevanz = Relevanzregel.ja,
    Haushaltslage lage = const Haushaltslage(),
  }) =>
      Versicherungscheck.berechne(
        versicherungen: [
          Versicherung(bezeichnung: 'Test', suchbegriff: suchbegriff, relevanz: relevanz),
        ],
        vertraege: vertraege,
        lage: lage,
        einnahmenJahr: 0,
      ).zeilen.single;

  Versicherungsvertrag vertrag(
    String name, {
    String kategorie = kategorieVersicherungen,
    bool aktiv = true,
    double monatlich = 10,
  }) =>
      (vertrag: name, kategorie: kategorie, aktiv: aktiv, monatlich: aktiv ? monatlich : 0);

  group('Bedarfsliste (tblVersicherungen)', () {
    test('enthält dieselben Versicherungen wie die Mappe', () {
      expect(check.zeilen, hasLength(sollZeilen.length));
      expect(check.zeilen, hasLength(14));
    });

    for (final (i, z) in sollZeilen.indexed) {
      final name = z['Versicherung'] as String;
      test('$name: Relevanz, Verträge, Beitrag und Status wie in der Mappe', () {
        final ist = check.zeilen[i];
        expect(ist.versicherung.bezeichnung, name);
        expect(ist.relevant, z['Relevant'] == 'Ja', reason: 'Relevant');
        expect(ist.anzahlVertraege, z['Anzahl Verträge'], reason: 'Anzahl Verträge');
        expect(ist.beitragJahr, closeTo(zahl(z['Beitrag / Jahr']), 1e-6), reason: 'Beitrag');
        expect(_statustext[ist.status], z['Status'], reason: 'Status');
      });
    }

    test('nennt die Verträge, die zum Suchbegriff passen', () {
      final kfz = check.zeilen.firstWhere((z) => z.versicherung.suchbegriff == 'Kfz');
      expect(kfz.vertraege, ['Kfz-Versicherung']);
    });
  });

  group('Zusammenfassung', () {
    test('Versicherungsbeiträge pro Jahr (C21)', () {
      expect(check.beitraegeJahr, closeTo(zahl(soll['beitraegeJahr']), 1e-6));
      expect(check.beitraegeJahr, closeTo(1723, 1e-6));
    });

    test('Anteil am Nettoeinkommen (C22)', () {
      expect(check.anteilAmEinkommen, closeTo(zahl(soll['anteilAmEinkommen']), 1e-9));
    });

    test('Fehlende wichtige Versicherungen (C23) – auch im Dashboard', () {
      expect(check.fehlend, soll['fehlend']);
      expect(check.fehlend, soll['dashboard']);
      expect(mappe.name('VC_Fehlend'), check.fehlend);
    });

    test('Prüfhinweise (C24)', () {
      expect(check.pruefhinweise, soll['pruefhinweise']);
    });

    test('ohne Einnahmen ist der Anteil 0', () {
      final ohne = Versicherungscheck.berechne(
        versicherungen: const [],
        vertraege: [vertrag('Hausrat')],
        lage: const Haushaltslage(),
        einnahmenJahr: 0,
      );
      expect(ohne.beitraegeJahr, 120);
      expect(ohne.anteilAmEinkommen, 0);
    });

    test('zählt nur Verträge der Kategorie Versicherungen', () {
      final gemischt = Versicherungscheck.berechne(
        versicherungen: const [],
        vertraege: [
          vertrag('Hausrat', monatlich: 8),
          vertrag('Strom', kategorie: 'Energie', monatlich: 95),
          vertrag('Alte Police', aktiv: false),
        ],
        lage: const Haushaltslage(),
        einnahmenJahr: 9600,
      );
      expect(gemischt.beitraegeJahr, 96);
      expect(gemischt.anteilAmEinkommen, closeTo(0.01, 1e-12));
    });
  });

  group('Status', () {
    test('wichtig, relevant und nicht vorhanden: fehlt', () {
      expect(status(prioritaet: Versicherungsprioritaet.muss), Versicherungsstatus.fehlt);
      expect(status(prioritaet: Versicherungsprioritaet.sehrSinnvoll), Versicherungsstatus.fehlt);
    });

    test('von Hand als vorhanden markiert: vorhanden statt fehlt', () {
      expect(
        status(prioritaet: Versicherungsprioritaet.muss, manuell: true),
        Versicherungsstatus.vorhanden,
      );
    });

    test('nicht relevant und nicht vorhanden: nichts zu tun', () {
      expect(
        status(prioritaet: Versicherungsprioritaet.muss, relevant: false),
        Versicherungsstatus.ohne,
      );
    });

    test('mehr als ein Vertrag: doppelt', () {
      expect(status(vertraege: 2), Versicherungsstatus.doppelt);
      expect(
        status(prioritaet: Versicherungsprioritaet.meistUnnoetig, vertraege: 2),
        Versicherungsstatus.doppelt,
      );
    });

    test('meist unnötig, aber vorhanden: evtl. kündbar', () {
      expect(
        status(prioritaet: Versicherungsprioritaet.meistUnnoetig, vertraege: 1),
        Versicherungsstatus.kuendbar,
      );
    });

    test('meist unnötig und nur von Hand markiert: vorhanden', () {
      expect(
        status(prioritaet: Versicherungsprioritaet.meistUnnoetig, manuell: true),
        Versicherungsstatus.vorhanden,
      );
    });

    test('nicht relevant, aber ein Vertrag: evtl. nicht nötig', () {
      expect(status(relevant: false, vertraege: 1), Versicherungsstatus.nichtNoetig);
    });

    test('ein Vertrag: vorhanden', () {
      expect(status(vertraege: 1), Versicherungsstatus.vorhanden);
    });

    test('relevant, weder wichtig noch vorhanden: bei Bedarf prüfen', () {
      expect(status(), Versicherungsstatus.beiBedarf);
      expect(status(prioritaet: Versicherungsprioritaet.optional), Versicherungsstatus.beiBedarf);
    });

    test('meist unnötig und nicht vorhanden: nichts zu tun', () {
      expect(
        status(prioritaet: Versicherungsprioritaet.meistUnnoetig),
        Versicherungsstatus.ohne,
      );
    });

    test('Prüfhinweise sind doppelt, evtl. kündbar und evtl. nicht nötig', () {
      expect(
        Versicherungsstatus.values.where((s) => s.pruefhinweis),
        [
          Versicherungsstatus.doppelt,
          Versicherungsstatus.kuendbar,
          Versicherungsstatus.nichtNoetig,
        ],
      );
    });
  });

  group('Zuordnung der Verträge', () {
    test('der Suchbegriff muss im Namen vorkommen – Groß-/Kleinschreibung egal', () {
      final p = pruefung('hausrat', [vertrag('Hausratversicherung'), vertrag('Privathaftpflicht')]);
      expect(p.vertraege, ['Hausratversicherung']);
      expect(p.beitragJahr, 120);
    });

    test('ohne Suchbegriff passt kein Vertrag', () {
      final p = pruefung('', [vertrag('Hausratversicherung')]);
      expect(p.anzahlVertraege, 0);
      expect(p.beitragJahr, 0);
    });

    test('gekündigte Verträge zählen nicht', () {
      final p = pruefung('Hausrat', [vertrag('Hausrat alt', aktiv: false), vertrag('Hausrat')]);
      expect(p.vertraege, ['Hausrat']);
      expect(p.beitragJahr, 120);
    });

    test('zwei passende Verträge ergeben „doppelt“ und die Summe der Beiträge', () {
      final p = pruefung('Haftpflicht', [
        vertrag('Privathaftpflicht', monatlich: 5),
        vertrag('Haftpflicht Hund', monatlich: 7),
      ]);
      expect(p.status, Versicherungsstatus.doppelt);
      expect(p.beitragJahr, 144);
    });

    test('der Vertrag muss nicht in der Kategorie Versicherungen stehen', () {
      final p = pruefung('Kfz', [vertrag('Kfz-Versicherung', kategorie: 'Mobilität')]);
      expect(p.anzahlVertraege, 1);
    });

    test('Platzhalter wie in Excel: * und ?', () {
      expect(pruefung('Kfz*Haft', [vertrag('Kfz-Haftpflicht')]).anzahlVertraege, 1);
      expect(pruefung('K?z', [vertrag('Kfz-Haftpflicht')]).anzahlVertraege, 1);
      expect(pruefung('K?z', [vertrag('Kranken')]).anzahlVertraege, 0);
    });
  });

  group('Suchmuster', () {
    test('trifft den ganzen Text', () {
      expect(suchmuster('Tanken*').hasMatch('Tanken'), isTrue);
      expect(suchmuster('Tanken*').hasMatch('tanken & Pflege'), isTrue);
      expect(suchmuster('Tanken*').hasMatch('Auto tanken'), isFalse);
      expect(suchmuster('Versicherungen').hasMatch('versicherungen'), isTrue);
      expect(suchmuster('Versicherungen').hasMatch('Versicherungen & mehr'), isFalse);
    });

    test('Umlaute unabhängig von Groß- und Kleinschreibung', () {
      expect(suchmuster('*gebäude*').hasMatch('WOHNGEBÄUDE'), isTrue);
    });

    test('Tilde nimmt den Platzhaltern die Sonderrolle', () {
      expect(suchmuster('*~**').hasMatch('5*-Tarif'), isTrue);
      expect(suchmuster('*~**').hasMatch('Tarif'), isFalse);
      expect(suchmuster('~?').hasMatch('?'), isTrue);
      expect(suchmuster('~?').hasMatch('a'), isFalse);
    });

    test('Sonderzeichen stehen für sich selbst', () {
      expect(suchmuster('*(Rücklage)*').hasMatch('Werkstatt & TÜV (Rücklage)'), isTrue);
      expect(suchmuster('*a.b*').hasMatch('axb'), isFalse);
    });
  });

  group('Relevanz aus der Lage des Haushalts', () {
    final lage = haushaltslageAus(mappe);

    test('die Mappe: Auto, Miete, ein Arbeitnehmer, ein Kind', () {
      expect(lage.auto, isTrue);
      expect(lage.eigenheim, isFalse);
      expect(lage.arbeitnehmer, 1);
      expect(lage.kinder, 1);
      expect(lage.restschuldKredite, closeTo(11740.39, 0.005));
      expect(lage.baufinanzierungAktiv, isFalse);
      expect(lage.absicherungNoetig, isTrue);
    });

    test('Auto: Ausgaben mit „Kfz“ oder beginnend mit „Tanken“', () {
      expect(const Haushaltslage(ausgaben: ['Warmmiete']).auto, isFalse);
      expect(const Haushaltslage(ausgaben: ['kfz-Steuer']).auto, isTrue);
      expect(const Haushaltslage(ausgaben: ['Steuer KFZ']).auto, isTrue);
      expect(const Haushaltslage(ausgaben: ['Tanken']).auto, isTrue);
      expect(const Haushaltslage(ausgaben: ['Auto tanken']).auto, isFalse);
    });

    test('Absicherung: Kinder, Kredite über 50.000 € oder Baufinanzierung', () {
      expect(const Haushaltslage().absicherungNoetig, isFalse);
      expect(const Haushaltslage(kinder: 1).absicherungNoetig, isTrue);
      expect(const Haushaltslage(restschuldKredite: 50000).absicherungNoetig, isFalse);
      expect(const Haushaltslage(restschuldKredite: 50000.01).absicherungNoetig, isTrue);
      expect(const Haushaltslage(baufinanzierungAktiv: true).absicherungNoetig, isTrue);
    });

    test('jede Regel ergibt Ja oder Nein', () {
      const leer = Haushaltslage();
      const voll = Haushaltslage(
        ausgaben: ['Kfz-Steuer'],
        eigenheim: true,
        arbeitnehmer: 2,
        kinder: 2,
      );
      expect(leer.relevant(Relevanzregel.ja), isTrue);
      expect(leer.relevant(Relevanzregel.nein), isFalse);
      for (final regel in Relevanzregel.values.where((r) => r.automatisch)) {
        expect(leer.relevant(regel), isFalse, reason: regel.name);
        expect(voll.relevant(regel), isTrue, reason: regel.name);
      }
    });

    test('Eigenheim macht Wohngebäude und Elementar relevant – Wohngebäude fehlt dann', () {
      final eigenheim = Versicherungscheck.berechne(
        versicherungen: versicherungenAus(mappe),
        vertraege: versicherungsvertraegeAus(mappe),
        lage: const Haushaltslage(eigenheim: true),
        einnahmenJahr: 0,
      );
      Versicherungsstatus statusVon(String name) =>
          eigenheim.zeilen.firstWhere((z) => z.versicherung.bezeichnung == name).status;
      expect(statusVon('Wohngebäudeversicherung'), Versicherungsstatus.fehlt);
      expect(statusVon('Elementarschaden'), Versicherungsstatus.beiBedarf);
      // Ohne Auto-Ausgaben ist die Kfz-Versicherung nicht nötig, ohne Kinder
      // und Arbeitnehmer fehlt nichts weiter.
      expect(statusVon('Kfz-Haftpflicht'), Versicherungsstatus.nichtNoetig);
      expect(statusVon('Berufsunfähigkeit'), Versicherungsstatus.nichtNoetig);
      expect(statusVon('Risikolebensversicherung'), Versicherungsstatus.ohne);
      expect(eigenheim.fehlend, 1);
      expect(eigenheim.pruefhinweise, 2);
    });
  });

  group('Standardliste der App', () {
    test('entspricht der Bedarfsliste der Mappe', () {
      final mappenliste = versicherungenAus(mappe);
      expect(bedarfsliste, hasLength(mappenliste.length));
      for (final (i, seed) in bedarfsliste.indexed) {
        final v = mappenliste[i];
        expect(seed.bezeichnung, v.bezeichnung);
        expect(Versicherungsprioritaet.von(seed.prioritaet), v.prioritaet);
        expect(seed.suchbegriff, v.suchbegriff);
        expect(Relevanzregel.von(seed.relevanz), v.relevanz);
        expect(seed.manuellVorhanden, v.manuellVorhanden);
        expect(seed.empfehlung, v.empfehlung);
      }
    });

    test('kennt nur Prioritäten aus der Liste der Mappe (tblVersPrio)', () {
      expect(
        [for (final p in Versicherungsprioritaet.values) p.bezeichnung],
        [for (final z in mappe.zeilen('tblVersPrio')) z['Versicherungspriorität']],
      );
      for (final seed in bedarfsliste) {
        expect(
          Versicherungsprioritaet.values.map((p) => p.bezeichnung),
          contains(seed.prioritaet),
        );
        expect(Relevanzregel.values.asNameMap(), contains(seed.relevanz));
      }
    });

    test('ist nach Priorität geordnet', () {
      final reihenfolge = [
        for (final seed in bedarfsliste) Versicherungsprioritaet.von(seed.prioritaet).index,
      ];
      expect(reihenfolge, [...reihenfolge]..sort());
    });
  });
}
