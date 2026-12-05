import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late EinstellungenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = EinstellungenRepository(db);
  });
  tearDown(() => db.close());

  group('Auswahllisten', () {
    test('ein neuer Wert steht am Ende der Liste', () async {
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Haustier');

      final liste = await db.listenwerteVon(Listen.kategorienAusgaben);
      expect(liste.first, 'Wohnen');
      expect(liste.last, 'Haustier');
      expect(liste, hasLength(12));
    });

    test('ein Wert kann in einer Liste nur einmal stehen', () async {
      expect(
        () => repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Wohnen'),
        throwsA(isA<ListenwertVergeben>()),
      );
      expect(
        () => repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Energie', 'Wohnen'),
        throwsA(isA<ListenwertVergeben>()),
      );
      // Derselbe Name in der anderen Liste ist erlaubt.
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Wohnen');
      expect(await db.listenwerteVon(Listen.kategorienEinnahmen), contains('Wohnen'));
    });

    test('Umbenennen zieht Ausgaben, Verträge und Ausgabe-Buchungen mit', () async {
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Energie');
      await db.batch((b) {
        b.insert(
          db.ausgaben,
          AusgabenCompanion.insert(
            bezeichnung: 'Heizöl',
            kategorie: 'Energie',
            art: 'Variabel',
            betrag: 900,
            intervall: 'jährlich',
          ),
        );
        b.insert(
          db.vertraege,
          VertraegeCompanion.insert(
            name: 'Strom',
            kategorie: 'Energie',
            betrag: 95,
            intervall: 'monatlich',
          ),
        );
        b.insertAll(db.buchungen, [
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 5),
            beschreibung: 'Abschlag Gas',
            kategorie: 'Energie',
            typ: 'Ausgabe',
            betrag: 110,
          ),
          BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 6),
            beschreibung: 'Einspeisevergütung',
            kategorie: 'Energie',
            typ: 'Einnahme',
            betrag: 40,
          ),
        ]);
      });

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Energie', 'Strom & Wärme');

      final liste = await db.listenwerteVon(Listen.kategorienAusgaben);
      // Der Wert behält seinen Platz in der Liste.
      expect(liste[1], 'Strom & Wärme');
      expect(liste, isNot(contains('Energie')));
      expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Strom & Wärme');
      expect((await db.select(db.vertraege).getSingle()).kategorie, 'Strom & Wärme');
      final buchungen = await db.select(db.buchungen).get();
      expect({for (final b in buchungen) b.beschreibung: b.kategorie}, {
        'Abschlag Gas': 'Strom & Wärme',
        // Die Einnahme gehört zur gleichnamigen Kategorie der anderen Liste.
        'Einspeisevergütung': 'Energie',
      });
      expect(await db.listenwerteVon(Listen.kategorienEinnahmen), contains('Energie'));
    });

    test('Umbenennen einer Einnahmen-Kategorie zieht Einnahmen mit', () async {
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Lohn',
            kategorie: 'Gehalt',
            betrag: 3000,
            intervall: 'monatlich',
          ));

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Gehalt', 'Lohn & Gehalt');

      expect((await db.select(db.einnahmen).getSingle()).kategorie, 'Lohn & Gehalt');
      expect((await db.listenwerteVon(Listen.kategorienEinnahmen)).first, 'Lohn & Gehalt');
    });

    test('Löschen entfernt nur den einen Wert', () async {
      await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Kinder');

      final liste = await db.listenwerteVon(Listen.kategorienAusgaben);
      expect(liste, hasLength(10));
      expect(liste, isNot(contains('Kinder')));
    });
  });

  group('Steuerparameter', () {
    test('ein neuer Stand gilt ab seinem Jahr und übernimmt Bezeichnung und Hinweis', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: 2027, wert: 12600);

      expect((await db.parametersatz(2026)).wert('P_GFB'), 12348);
      expect((await db.parametersatz(2027)).wert('P_GFB'), 12600);
      final staende = (await repo.beobachteParameter().first)
          .where((p) => p.schluessel == 'P_GFB')
          .toList();
      expect(staende.map((p) => p.gueltigAbJahr), [2026, 2027]);
      expect(staende.last.bezeichnung, 'Grundfreibetrag');
      expect(staende.last.hinweis, staende.first.hinweis);
    });

    test('ein vorhandener Stand wird geändert statt verdoppelt', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: 2026, wert: 12400);

      final staende = (await repo.beobachteParameter().first).where((p) => p.schluessel == 'P_GFB');
      expect(staende.single.wert, 12400);
    });

    test('nach dem Löschen gilt wieder der ältere Stand', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: 2027, wert: 12600);
      await repo.loescheParameter('P_GFB', 2027);

      expect((await db.parametersatz(2027)).wert('P_GFB'), 12348);
    });

    test('unbekannte Parameter lassen sich nicht anlegen', () {
      expect(
        () => repo.speichereParameter(schluessel: 'P_GIBT_ES_NICHT', gueltigAbJahr: 2027, wert: 1),
        throwsArgumentError,
      );
    });
  });

  test('Personen: Name, Geburtsdatum, Status und Kirchensteuer lassen sich ändern', () async {
    final person1 = (await db.select(db.personen).get()).firstWhere((p) => p.person == 'Person 1');

    await repo.speicherePerson(
      person1.id,
      PersonenCompanion(
        name: const Value('Alex'),
        geburtsdatum: Value(DateTime.utc(1980, 5, 17)),
        status: const Value('Rentner'),
        kirchensteuer: const Value(true),
      ),
    );

    final personen = await db.select(db.personen).get();
    final geaendert = personen.firstWhere((p) => p.id == person1.id);
    expect((geaendert.person, geaendert.name, geaendert.geburtsdatum, geaendert.status,
        geaendert.kirchensteuer), ('Person 1', 'Alex', DateTime.utc(1980, 5, 17), 'Rentner', true));
    expect(personen.firstWhere((p) => p.id != person1.id).name, 'Person 2');
  });

  test('eine Vorgabe lässt sich setzen', () async {
    await repo.setze(Einstellung.warnfristTage, '45');
    expect(await db.einstellung(Einstellung.warnfristTage), '45');
  });
}
