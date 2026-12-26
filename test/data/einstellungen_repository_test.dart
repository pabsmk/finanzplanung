import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/seed/listen.dart' as listen;
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late EinstellungenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime.utc(2026, 12, 23, 9));
    repo = EinstellungenRepository(db);
  });
  tearDown(() => db.close());

  Future<void> stichwort(String stichwort, String kategorie) =>
      db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 99,
            stichwort: stichwort,
            kategorie: kategorie,
          ));

  /// Eine offene Importzeile, deren Kategorie von Hand gewählt ist.
  Future<void> importzeile(double betrag, String kategorie) =>
      db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 1),
            verwendungszweck: 'Umsatz',
            betrag: betrag,
            kategorieManuell: Value(kategorie),
          ));

  /// Kategorie je Stichwort.
  Future<Map<String, String>> stichworte() async =>
      {for (final s in await db.select(db.stichworte).get()) s.stichwort: s.kategorie};

  /// Von Hand gewählte Kategorie je Betrag der Importzeile.
  Future<Map<double, String>> handwahl() async =>
      {for (final z in await db.select(db.importzeilen).get()) z.betrag: z.kategorieManuell};

  Future<Map<String, double>> budgets() async =>
      {for (final b in await db.select(db.budgets).get()) b.kategorie: b.betrag};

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

    test('Umbenennen zieht auch Erstattungen mit: Eingänge unter einer Ausgaben-Kategorie',
        () async {
      Future<void> buchung(String beschreibung, String kategorie, String typ) =>
          db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2026, 11, 5),
                beschreibung: beschreibung,
                kategorie: kategorie,
                typ: typ,
                betrag: 3.2,
              ));
      await buchung('Pfand REWE', 'Lebensmittel', 'Einnahme');
      await buchung('Wocheneinkauf', 'Lebensmittel', 'Ausgabe');
      // Eine Rückzahlung: Abbuchung unter einer Kategorie der Einnahmen.
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
      await buchung('Nebenkosten zurück', 'Mieteinnahmen', 'Ausgabe');

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Lebensmittel', 'Essen');
      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

      final buchungen = await db.select(db.buchungen).get();
      expect({for (final b in buchungen) b.beschreibung: b.kategorie}, {
        'Pfand REWE': 'Essen',
        'Wocheneinkauf': 'Essen',
        'Nebenkosten zurück': 'Vermietung',
      });
      expect((await stichworte())['REWE'], 'Essen');
    });

    test('Umbenennen einer Einnahmen-Kategorie zieht Einnahmen mit', () async {
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Einliegerwohnung',
            kategorie: 'Mieteinnahmen',
            betrag: 450,
            intervall: 'monatlich',
          ));

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

      expect((await db.select(db.einnahmen).getSingle()).kategorie, 'Vermietung');
      expect((await db.listenwerteVon(Listen.kategorienEinnahmen)).last, 'Vermietung');
    });

    test('Umbenennen zieht Stichwörter und die Handwahl offener Importzeilen mit', () async {
      // Die Startliste führt das Stichwort „Stadtwerke“ unter „Energie“.
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Energie');
      await importzeile(-95, 'Energie');
      await importzeile(0, 'Energie');
      await importzeile(40, 'Energie');
      await importzeile(-60, 'Wohnen');

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Energie', 'Strom & Wärme');

      final nachher = await stichworte();
      expect(nachher['Stadtwerke'], 'Strom & Wärme');
      expect(nachher['Miete'], 'Wohnen');
      expect(await handwahl(), {
        -95: 'Strom & Wärme',
        // Ohne Betrag gilt die Zeile wie beim Buchen als Ausgabe.
        0: 'Strom & Wärme',
        // Der Eingang gehört zur gleichnamigen Kategorie der Einnahmen.
        40: 'Energie',
        -60: 'Wohnen',
      });
    });

    test('Umbenennen einer Einnahmen-Kategorie zieht ihre Stichwörter mit', () async {
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
      await stichwort('Untermiete', 'Mieteinnahmen');
      await stichwort('Stellplatz', 'Mieteinnahmen');
      await importzeile(450, 'Mieteinnahmen');
      await importzeile(-30, 'Mieteinnahmen');

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

      final nachher = await stichworte();
      expect((nachher['Untermiete'], nachher['Stellplatz']), ('Vermietung', 'Vermietung'));
      expect(nachher['Gehalt'], 'Gehalt');
      // Eine Abbuchung kann keine Kategorie der Einnahmen meinen.
      expect(await handwahl(), {450: 'Vermietung', -30: 'Mieteinnahmen'});
    });

    test('führen beide Listen den Namen, bleiben die Stichwörter bei den Ausgaben', () async {
      await stichwort('Amazon', 'Sonstiges');

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Sonstiges', 'Übrige Einnahmen');
      expect((await stichworte())['Amazon'], 'Sonstiges');

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Sonstiges', 'Verschiedenes');
      expect((await stichworte())['Amazon'], 'Verschiedenes');
    });

    test('Stichwörter für „Kreditraten“ zählen nie zu den Einnahmen', () async {
      // „Kreditraten“ steht in keiner Liste, gehört aber fest zu den Ausgaben.
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Kreditraten');

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Kreditraten', 'Rückzahlungen');

      final nachher = await stichworte();
      expect((nachher['Rate '], nachher['Tilgung']), ('Kreditraten', 'Kreditraten'));
    });

    test('Löschen entfernt nur den einen Wert', () async {
      await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Kinder');

      final liste = await db.listenwerteVon(Listen.kategorienAusgaben);
      expect(liste, hasLength(10));
      expect(liste, isNot(contains('Kinder')));
    });

    group('feste Kategorien', () {
      const feste = [
        (Listen.kategorienEinnahmen, 'Gehalt'),
        (Listen.kategorienEinnahmen, 'Nebeneinkommen'),
        (Listen.kategorienEinnahmen, 'Rente'),
        (Listen.kategorienEinnahmen, 'Kapitalerträge'),
        (Listen.kategorienEinnahmen, 'Kindergeld & Zuschüsse'),
        (Listen.kategorienAusgaben, 'Versicherungen'),
      ];

      Matcher fest(String wert) =>
          throwsA(isA<ListenwertFest>().having((f) => f.wert, 'wert', wert));

      test('eine feste Kategorie lässt sich weder umbenennen noch löschen', () async {
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Versicherungen', betrag: 150));

        for (final (liste, wert) in feste) {
          expect(EinstellungenRepository.istFesteKategorie(liste, wert), isTrue, reason: wert);
          await expectLater(repo.listenwertUmbenennen(liste, wert, 'Anders'), fest(wert));
          await expectLater(repo.listenwertLoeschen(liste, wert), fest(wert));
          await expectLater(repo.listenwertLoeschen(liste, wert, ersatz: 'Sonstiges'), fest(wert));
          // Auch „Ersetzen“ nimmt sie nicht aus der Liste.
          await expectLater(repo.kategorieErsetzen(liste, wert, 'Sonstiges'), fest(wert));
        }

        expect(await db.listenwerteVon(Listen.kategorienEinnahmen), listen.kategorienEinnahmen);
        expect(await db.listenwerteVon(Listen.kategorienAusgaben), listen.kategorienAusgaben);
        // Die Stichwörter ab Werk buchen weiter unter „Gehalt“, das Budget bleibt.
        expect((await stichworte())['Gehalt'], 'Gehalt');
        expect(await budgets(), {'Versicherungen': 150});
        expect(
          '${const ListenwertFest('Gehalt')}',
          'Die Kategorie „Gehalt“ ist fest und lässt sich nicht ändern.',
        );
      });

      test('in der anderen Liste ist derselbe Name eine Kategorie wie jede andere', () async {
        for (final (liste, wert) in feste) {
          final andere = liste == Listen.kategorienEinnahmen
              ? Listen.kategorienAusgaben
              : Listen.kategorienEinnahmen;
          expect(EinstellungenRepository.istFesteKategorie(andere, wert), isFalse, reason: wert);
        }
        expect(
          EinstellungenRepository.istFesteKategorie(Listen.kategorienAusgaben, 'Wohnen'),
          isFalse,
        );

        await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Gehalt');
        await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Gehalt', 'Löhne');
        await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Löhne');

        expect(await db.listenwerteVon(Listen.kategorienAusgaben), listen.kategorienAusgaben);
        expect(await db.listenwerteVon(Listen.kategorienEinnahmen), contains('Gehalt'));
      });

      test('fehlt sie in der Liste, lässt sich eine andere Kategorie auf ihren Namen bringen',
          () async {
        // So steht es da, wenn „Gehalt“ vor diesem Schutz umbenannt wurde.
        await (db.update(db.listenwerte)
              ..where((l) => l.liste.equals(Listen.kategorienEinnahmen) & l.wert.equals('Gehalt')))
            .write(const ListenwerteCompanion(wert: Value('Lohn')));

        await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Lohn', 'Gehalt');

        expect(await db.listenwerteVon(Listen.kategorienEinnahmen), listen.kategorienEinnahmen);
        // Zurück in der Liste, ist sie wieder geschützt.
        await expectLater(
          repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Gehalt', 'Lohn'),
          fest('Gehalt'),
        );
      });
    });

    group('Löschen mit Ersatz', () {
      setUp(() async {
        await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Haustier');
        await stichwort('Fressnapf', 'Haustier');
        await importzeile(-20, 'Haustier');
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Haustier', betrag: 50));
      });

      test('hängt Stichwörter und Handwahl um', () async {
        await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Haustier', ersatz: 'Sonstiges');

        expect(await db.listenwerteVon(Listen.kategorienAusgaben), isNot(contains('Haustier')));
        expect((await stichworte())['Fressnapf'], 'Sonstiges');
        expect(await handwahl(), {-20: 'Sonstiges'});
        // Das Budget der gelöschten Kategorie entfällt wie beim Löschen ohne Ersatz.
        expect(await budgets(), isEmpty);
      });

      test('ein unbekannter Ersatz ändert nichts', () async {
        for (final ersatz in ['Gibt es nicht', 'Haustier', 'Gehalt']) {
          await expectLater(
            repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Haustier', ersatz: ersatz),
            throwsArgumentError,
            reason: ersatz,
          );
        }

        expect(await db.listenwerteVon(Listen.kategorienAusgaben), contains('Haustier'));
        expect((await stichworte())['Fressnapf'], 'Haustier');
        expect(await handwahl(), {-20: 'Haustier'});
        expect(await budgets(), {'Haustier': 50});
      });

      test('ohne Ersatz behält der Kontoimport den Namen', () async {
        await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Haustier');

        expect(await db.listenwerteVon(Listen.kategorienAusgaben), isNot(contains('Haustier')));
        expect((await stichworte())['Fressnapf'], 'Haustier');
        expect(await handwahl(), {-20: 'Haustier'});
      });
    });

    group('kategorieErsetzen', () {
      /// Alles, was die Kategorie „Hobby“ der Ausgaben tragen kann – und eine
      /// Einnahme-Buchung und ein Eingang gleichen Namens. Beide gehören nur
      /// dazu, solange „Hobby“ in der Liste der Ausgaben steht und nicht in der
      /// der Einnahmen: Dann sind sie Erstattungen dieser Kategorie.
      Future<void> hobbyAnlegen() async {
        await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Hobby');
        await db.batch((b) {
          b.insert(
            db.ausgaben,
            AusgabenCompanion.insert(
              bezeichnung: 'Vereinsbeitrag',
              kategorie: 'Hobby',
              art: 'Fix',
              betrag: 120,
              intervall: 'jährlich',
            ),
          );
          b.insert(
            db.vertraege,
            VertraegeCompanion.insert(
              name: 'Bastelkiste',
              kategorie: 'Hobby',
              betrag: 15,
              intervall: 'monatlich',
            ),
          );
          b.insertAll(db.buchungen, [
            BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 5),
              beschreibung: 'Bastelladen',
              kategorie: 'Hobby',
              typ: 'Ausgabe',
              betrag: 23.5,
            ),
            BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 6),
              beschreibung: 'Flohmarkt',
              kategorie: 'Hobby',
              typ: 'Einnahme',
              betrag: 40,
            ),
          ]);
          b.insert(db.budgets, BudgetsCompanion.insert(kategorie: 'Hobby', betrag: 80));
        });
        await stichwort('Bastelladen', 'Hobby');
        await importzeile(-12, 'Hobby');
        await importzeile(5, 'Hobby');
      }

      Future<void> erwarteUmgezogen(
        String neu, {
        String flohmarkt = 'Hobby',
        String eingang = 'Hobby',
      }) async {
        expect((await db.select(db.ausgaben).getSingle()).kategorie, neu);
        expect((await db.select(db.vertraege).getSingle()).kategorie, neu);
        final buchungen = await db.select(db.buchungen).get();
        expect({for (final b in buchungen) b.beschreibung: b.kategorie}, {
          'Bastelladen': neu,
          'Flohmarkt': flohmarkt,
        });
        expect((await stichworte())['Bastelladen'], neu);
        expect(await handwahl(), {-12: neu, 5: eingang});
      }

      test('zieht alle Träger um, auch Stichwörter und Importliste, und nimmt das Budget mit',
          () async {
        await hobbyAnlegen();
        // So steht es da, wenn die Kategorie aus der Liste verschwunden ist.
        await (db.delete(db.listenwerte)..where((l) => l.wert.equals('Hobby'))).go();

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Freizeit & Urlaub');

        await erwarteUmgezogen('Freizeit & Urlaub');
        expect(await budgets(), {'Freizeit & Urlaub': 80});
        expect(await db.listenwerteVon(Listen.kategorienAusgaben), hasLength(11));
      });

      test('hat die neue Kategorie schon ein Budget, entfällt das alte', () async {
        await hobbyAnlegen();
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Freizeit & Urlaub', betrag: 200));

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Freizeit & Urlaub');

        // Stand „Hobby“ noch in der Liste, war die Einnahme-Buchung eine
        // Erstattung – sie zieht mit, statt danach ins Leere zu zeigen.
        await erwarteUmgezogen(
          'Freizeit & Urlaub',
          flohmarkt: 'Freizeit & Urlaub',
          eingang: 'Freizeit & Urlaub',
        );
        expect(await budgets(), {'Freizeit & Urlaub': 200});
        // Stand die alte Kategorie noch in der Liste, ist sie jetzt entfernt.
        final liste = await db.listenwerteVon(Listen.kategorienAusgaben);
        expect(liste, hasLength(11));
        expect(liste, isNot(contains('Hobby')));
      });

      test(
          'eine Kategorie der Einnahmen nimmt Einnahmen mit, Eingänge unter '
          'Ausgaben-Kategorien nicht', () async {
        await hobbyAnlegen();
        await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Flohmarktstand',
              kategorie: 'Hobby',
              betrag: 300,
              intervall: 'jährlich',
            ));

        await repo.kategorieErsetzen(Listen.kategorienEinnahmen, 'Hobby', 'Nebeneinkommen');

        expect((await db.select(db.einnahmen).getSingle()).kategorie, 'Nebeneinkommen');
        final buchungen = await db.select(db.buchungen).get();
        expect({for (final b in buchungen) b.beschreibung: b.kategorie}, {
          'Bastelladen': 'Hobby',
          // Die Ausgaben führen „Hobby“: Die Einnahme-Buchung ist eine Erstattung
          // und gehört dorthin, nicht zum Befund der Einnahmen.
          'Flohmarkt': 'Hobby',
        });
        expect(await handwahl(), {-12: 'Hobby', 5: 'Hobby'});
        // Ausgaben, Vertrag, Budget und – weil die Ausgaben „Hobby“ führen – das
        // Stichwort bleiben, wo sie sind.
        expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Hobby');
        expect((await db.select(db.vertraege).getSingle()).kategorie, 'Hobby');
        expect((await stichworte())['Bastelladen'], 'Hobby');
        expect(await budgets(), {'Hobby': 80});
        expect(await db.listenwerteVon(Listen.kategorienAusgaben), contains('Hobby'));
      });

      test('Ersetzen bei den Ausgaben lässt die Stichwörter einer Einnahmen-Kategorie stehen',
          () async {
        // Eine Abbuchung, die das Stichwort „Rente“ ab Werk als Ausgabe unter
        // „Rente“ gebucht hat – die Ausgaben führen den Namen nicht.
        await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: 'Rentenversicherung',
              kategorie: 'Rente',
              art: 'Fix',
              betrag: 50,
              intervall: 'monatlich',
            ));
        await importzeile(-50, 'Rente');
        await importzeile(1480, 'Rente');
        await stichwort('Flohmarkt', 'Hobby');
        await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Hobby');

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Rente', 'Sparen & Vorsorge');
        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Sonstiges');

        expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Sparen & Vorsorge');
        expect(await handwahl(), {-50: 'Sparen & Vorsorge', 1480: 'Rente'});
        // Die Einnahmen führen „Rente“ und „Hobby“: Ihre Stichwörter bleiben.
        final nachher = await stichworte();
        expect((nachher['Rente'], nachher['Flohmarkt']), ('Rente', 'Hobby'));
        expect(
          await db.listenwerteVon(Listen.kategorienEinnahmen),
          containsAll(['Rente', 'Hobby']),
        );
      });

      test('Ersetzen bei den Einnahmen lässt die Stichwörter einer Ausgaben-Kategorie stehen',
          () async {
        await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Pfand',
              kategorie: 'Lebensmittel',
              betrag: 3,
              intervall: 'monatlich',
            ));

        await repo.kategorieErsetzen(Listen.kategorienEinnahmen, 'Lebensmittel', 'Sonstiges');

        expect((await db.select(db.einnahmen).getSingle()).kategorie, 'Sonstiges');
        expect((await stichworte())['REWE'], 'Lebensmittel');
      });

      test('ein Stichwort, dessen Kategorie in keiner Liste steht, zieht bei den Ausgaben mit',
          () async {
        await stichwort('Bastelladen', 'Hobby');

        // Welche Liste das Stichwort meint, steht nirgends – es zählt zu den
        // Ausgaben, nicht zu beiden.
        await repo.kategorieErsetzen(Listen.kategorienEinnahmen, 'Hobby', 'Nebeneinkommen');
        expect((await stichworte())['Bastelladen'], 'Hobby');

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Sonstiges');
        expect((await stichworte())['Bastelladen'], 'Sonstiges');
      });

      test('fehlt eine feste Kategorie der Einnahmen, zählen ihre Stichwörter zu den Einnahmen',
          () async {
        // So steht es da, wenn „Gehalt“ früher umbenannt wurde.
        await (db.update(db.listenwerte)
              ..where((l) => l.liste.equals(Listen.kategorienEinnahmen) & l.wert.equals('Gehalt')))
            .write(const ListenwerteCompanion(wert: Value('Lohn & Gehalt')));

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Gehalt', 'Sonstiges');
        expect((await stichworte())['Lohn'], 'Gehalt');

        await repo.kategorieErsetzen(Listen.kategorienEinnahmen, 'Gehalt', 'Lohn & Gehalt');
        expect((await stichworte())['Lohn'], 'Lohn & Gehalt');
      });

      test('Einträge ohne Kategorie bekommen eine, Importzeilen ohne Handwahl bleiben',
          () async {
        await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: 'Vereinsbeitrag',
              kategorie: '',
              art: 'Fix',
              betrag: 120,
              intervall: 'jährlich',
            ));
        await stichwort('Bastelladen', '');
        // Leer heißt bei einer Importzeile „über die Stichwörter“.
        await importzeile(-12, '');
        await importzeile(-20, 'Wohnen');

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, '', 'Sonstiges');

        expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Sonstiges');
        expect((await stichworte())['Bastelladen'], 'Sonstiges');
        expect(await handwahl(), {-12: '', -20: 'Wohnen'});
      });

      test('eine unbekannte oder dieselbe Kategorie ändert nichts', () async {
        await hobbyAnlegen();

        for (final neu in ['Gibt es nicht', 'Hobby', 'Kreditraten', 'Gehalt']) {
          await expectLater(
            repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', neu),
            throwsArgumentError,
            reason: neu,
          );
        }

        await erwarteUmgezogen('Hobby');
        expect(await budgets(), {'Hobby': 80});
        expect(await db.listenwerteVon(Listen.kategorienAusgaben), contains('Hobby'));
      });

      /// Zwei zur Umbuchung umgestellte Buchungen, die vorher „Hobby“ trugen:
      /// eine Ausgabe und eine Einnahme, beide auf dem Konto 1.
      Future<void> umgestellteAnlegen() async {
        for (final (beschreibung, vorherTyp) in [
          ('Sparrate Bastelkasse', buchungstypAusgabe),
          ('Rückzahlung Bastelkasse', buchungstypEinnahme),
        ]) {
          await db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2026, 11, 7),
                beschreibung: beschreibung,
                kategorie: buchungskategorieUmbuchung,
                typ: buchungstypUmbuchungAbgang,
                betrag: 50,
                kontoId: const Value(1),
                gegenkontoId: const Value(2),
                vorherTyp: Value(vorherTyp),
                vorherKategorie: const Value('Hobby'),
              ));
        }
      }

      /// Je Buchung: Kategorie, Kategorie vor dem Umstellen und Konto.
      Future<Map<String, (String, String?, int?)>> buchungsstand() async => {
            for (final b in await db.select(db.buchungen).get())
              b.beschreibung: (b.kategorie, b.vorherKategorie, b.kontoId),
          };

      test('die Kategorie vor dem Umstellen zieht nach derselben Regel mit wie die Kategorie',
          () async {
        await hobbyAnlegen();
        await umgestellteAnlegen();
        await (db.delete(db.listenwerte)..where((l) => l.wert.equals('Hobby'))).go();

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Freizeit & Urlaub');

        // Die Einnahme vor dem Umstellen bleibt wie die Einnahme-Buchung
        // „Flohmarkt“; Kategorie und Konto der Umbuchungen bleiben.
        expect(await buchungsstand(), {
          'Bastelladen': ('Freizeit & Urlaub', null, null),
          'Flohmarkt': ('Hobby', null, null),
          'Sparrate Bastelkasse': ('Umbuchung', 'Freizeit & Urlaub', 1),
          'Rückzahlung Bastelkasse': ('Umbuchung', 'Hobby', 1),
        });
      });

      test('Umbenennen schreibt die Kategorie vor dem Umstellen ebenso um', () async {
        await hobbyAnlegen();
        await umgestellteAnlegen();

        await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Hobby', 'Basteln');

        // Nur die Ausgaben führen „Hobby“: Eine Einnahme darunter ist eine
        // Erstattung und zieht mit – vor dem Umstellen genauso wie danach.
        expect(await buchungsstand(), {
          'Bastelladen': ('Basteln', null, null),
          'Flohmarkt': ('Basteln', null, null),
          'Sparrate Bastelkasse': ('Umbuchung', 'Basteln', 1),
          'Rückzahlung Bastelkasse': ('Umbuchung', 'Basteln', 1),
        });
      });

      test('führen auch die Einnahmen den Namen, bleibt die Einnahme vor dem Umstellen',
          () async {
        await hobbyAnlegen();
        await umgestellteAnlegen();
        await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Hobby');

        await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Hobby', 'Basteln');

        expect(await buchungsstand(), {
          'Bastelladen': ('Basteln', null, null),
          'Flohmarkt': ('Hobby', null, null),
          'Sparrate Bastelkasse': ('Umbuchung', 'Basteln', 1),
          'Rückzahlung Bastelkasse': ('Umbuchung', 'Hobby', 1),
        });
      });
    });

    group('Umbenennen einer Einnahmen-Kategorie und das Budget', () {
      /// Eine Rückzahlung: Abbuchung unter einer eigenen Kategorie der
      /// Einnahmen. Das Budget zeigt sie als Zeile und lässt dort ein Budget
      /// setzen.
      setUp(() async {
        await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 5),
              beschreibung: 'Nebenkosten zurück',
              kategorie: 'Mieteinnahmen',
              typ: 'Ausgabe',
              betrag: 30,
            ));
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Mieteinnahmen', betrag: 40));
      });

      test('das Budget zieht mit wie die Buchung', () async {
        await repo.listenwertUmbenennen(
            Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

        expect((await db.select(db.buchungen).getSingle()).kategorie, 'Vermietung');
        expect(await budgets(), {'Vermietung': 40});
      });

      test('hat der neue Name schon ein Budget, bleiben beide stehen', () async {
        await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Vermietung');
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Vermietung', betrag: 15));

        await repo.listenwertUmbenennen(
            Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

        expect(await budgets(), {'Mieteinnahmen': 40, 'Vermietung': 15});
      });

      test('das Budget einer gleichnamigen Ausgaben-Kategorie bleibt', () async {
        // „Sonstiges“ steht ab Werk in beiden Listen; sein Budget gehört zu
        // den Ausgaben.
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Sonstiges', betrag: 60));

        await repo.listenwertUmbenennen(
            Listen.kategorienEinnahmen, 'Sonstiges', 'Übrige Einnahmen');

        expect(await budgets(), {'Mieteinnahmen': 40, 'Sonstiges': 60});
      });
    });

    group('das Budget einer Einnahmen-Kategorie', () {
      /// Eine eigene Kategorie der Einnahmen mit Budget – die Ausgaben führen
      /// den Namen nicht.
      setUp(() async {
        await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Mieteinnahmen', betrag: 50));
      });

      Future<void> ausgabe(String kategorie) =>
          db.into(db.ausgaben).insert(AusgabenCompanion.insert(
                bezeichnung: 'Altposten',
                kategorie: kategorie,
                art: 'Fix',
                betrag: 20,
                intervall: 'monatlich',
              ));

      test('bleibt stehen, wenn ein Ausgabe-Posten mit ihrem Namen eine andere Kategorie '
          'bekommt', () async {
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 5),
              beschreibung: 'Nebenkosten zurück',
              kategorie: 'Mieteinnahmen',
              typ: 'Ausgabe',
              betrag: 30,
            ));
        // Ein Altbestand: Die Ausgaben führen „Mieteinnahmen“ nicht.
        await ausgabe('Mieteinnahmen');
        await db
            .into(db.budgets)
            .insert(BudgetsCompanion.insert(kategorie: 'Lebensmittel', betrag: 400));

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Mieteinnahmen', 'Lebensmittel');

        expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Lebensmittel');
        // Die Abbuchung gehört zu den Einnahmen und mit ihr das Budget.
        expect((await db.select(db.buchungen).getSingle()).kategorie, 'Mieteinnahmen');
        expect(await budgets(), {'Mieteinnahmen': 50, 'Lebensmittel': 400});
        expect(await db.listenwerteVon(Listen.kategorienEinnahmen), contains('Mieteinnahmen'));
      });

      test('bleibt auch stehen, wenn die neue Kategorie noch kein Budget hat', () async {
        await ausgabe('Mieteinnahmen');

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Mieteinnahmen', 'Lebensmittel');

        expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Lebensmittel');
        expect(await budgets(), {'Mieteinnahmen': 50});
      });

      test('ein Budget für einen Namen, den keine Liste führt, zieht beim Ersetzen weiter um',
          () async {
        await ausgabe('Hobby');
        await db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: 'Hobby', betrag: 70));

        await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Lebensmittel');

        expect((await db.select(db.ausgaben).getSingle()).kategorie, 'Lebensmittel');
        expect(await budgets(), {'Mieteinnahmen': 50, 'Lebensmittel': 70});
      });

      test('geht mit, wenn die Kategorie gelöscht wird', () async {
        expect(await DatenpruefungRepository(db).pruefe(), isEmpty);

        await repo.listenwertLoeschen(Listen.kategorienEinnahmen, 'Mieteinnahmen');

        expect(await budgets(), isEmpty);
        expect(await DatenpruefungRepository(db).pruefe(), isEmpty);
      });

      test('führen die Ausgaben denselben Namen, bleibt es beim Löschen', () async {
        await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Mieteinnahmen');

        await repo.listenwertLoeschen(Listen.kategorienEinnahmen, 'Mieteinnahmen');

        expect(await budgets(), {'Mieteinnahmen': 50});
        expect(await db.listenwerteVon(Listen.kategorienAusgaben), contains('Mieteinnahmen'));
      });
    });
  });

  group('Umbuchung, Budgetänderungen und Buchungstypen', () {
    Future<void> budget(String kategorie, double betrag) =>
        db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: kategorie, betrag: betrag));

    /// Eine Budgetänderung zum Ersten eines Monats 2027.
    Future<void> budgetaenderung(String kategorie, int monat, {double betrag = 100}) =>
        db.into(db.budgetstaende).insert(BudgetstaendeCompanion.insert(
              kategorie: kategorie,
              gueltigAb: DateTime.utc(2027, monat),
              betrag: betrag,
            ));

    /// „Kategorie Monat“ je Budgetänderung, sortiert.
    Future<List<String>> budgetaenderungen() async => [
          for (final s in await db.select(db.budgetstaende).get())
            '${s.kategorie} ${s.gueltigAb.month}',
        ]..sort();

    Future<int> buchung(String typ, String kategorie) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 5),
              beschreibung: typ,
              kategorie: kategorie,
              typ: typ,
              betrag: 20,
            ));

    /// Kategorie je Typ der Buchung.
    Future<Map<String, String>> buchungen() async =>
        {for (final b in await db.select(db.buchungen).get()) b.typ: b.kategorie};

    /// Eine Buchung jedes Typs unter [kategorie], dazu ein unbekannter Typ.
    Future<void> alleTypen(String kategorie) async {
      for (final typ in [
        buchungstypEinnahme,
        buchungstypAusgabe,
        buchungstypErstattung,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang,
        'Bonus',
      ]) {
        await buchung(typ, kategorie);
      }
    }

    test('ob eine Importzeile mit Handwahl zu einer Liste zählt', () {
      const einnahmen = ['Gehalt', 'Sonstiges'];
      // Dieselben Ergebnisse, wenn die Ausgaben „Kreditraten“ und „Umbuchung“ führen.
      for (final ausgaben in const [
        ['Lebensmittel', 'Sonstiges'],
        ['Lebensmittel', 'Sonstiges', 'Kreditraten', 'Umbuchung'],
      ]) {
        (bool, bool) zaehlt(double betrag, String kategorie) => (
              EinstellungenRepository.importzeileZaehltZu(
                Listen.kategorienEinnahmen,
                betrag: betrag,
                kategorie: kategorie,
                einnahmen: einnahmen,
                ausgaben: ausgaben,
              ),
              EinstellungenRepository.importzeileZaehltZu(
                Listen.kategorienAusgaben,
                betrag: betrag,
                kategorie: kategorie,
                einnahmen: einnahmen,
                ausgaben: ausgaben,
              ),
            );
        final faelle = {
          // Leer heißt „über die Stichwörter“; „Umbuchung“ zählt zu keiner Liste.
          (30.0, ''): (false, false),
          (-30.0, ''): (false, false),
          (30.0, 'Umbuchung'): (false, false),
          (-30.0, 'Umbuchung'): (false, false),
          // Eine Abbuchung – auch ein Betrag 0 – zählt zu den Ausgaben.
          for (final k in ['Gehalt', 'Lebensmittel', 'Sonstiges', 'Nirgends', 'Kreditraten']) ...{
            (-30.0, k): (false, true),
            (0.0, k): (false, true),
          },
          // Ein Eingang unter einer Kategorie nur der Ausgaben wird eine Erstattung.
          (30.0, 'Lebensmittel'): (false, true),
          (30.0, 'Gehalt'): (true, false),
          (30.0, 'Sonstiges'): (true, false),
          (30.0, 'Nirgends'): (true, false),
          (30.0, 'Kreditraten'): (true, false),
        };
        for (final MapEntry(key: (betrag, kategorie), value: erwartet) in faelle.entries) {
          expect(zaehlt(betrag, kategorie), erwartet, reason: '$betrag $kategorie $ausgaben');
        }
      }
    });

    test('„Umbuchung“ lässt sich weder anlegen noch als neuer Name wählen', () async {
      Matcher reserviert() => throwsA(
            isA<ListenwertReserviert>().having((f) => f.wert, 'wert', buchungskategorieUmbuchung),
          );
      for (final liste in [Listen.kategorienEinnahmen, Listen.kategorienAusgaben]) {
        await expectLater(repo.listenwertAnlegen(liste, 'Umbuchung'), reserviert());
      }
      await expectLater(
        repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Wohnen', 'Umbuchung'),
        reserviert(),
      );
      await expectLater(
        repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Sonstiges', 'Umbuchung'),
        reserviert(),
      );

      expect(await db.listenwerteVon(Listen.kategorienEinnahmen), listen.kategorienEinnahmen);
      expect(await db.listenwerteVon(Listen.kategorienAusgaben), listen.kategorienAusgaben);
      expect(
        '${const ListenwertReserviert('Umbuchung')}',
        'Der Name „Umbuchung“ ist fest vergeben.',
      );

      // Andere Schreibungen sind erlaubt.
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Umbuchungen');
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'umbuchung');
    });

    test('eine vorhandene Kategorie „Umbuchung“ lässt sich umbenennen', () async {
      await db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Umbuchung');
      // Unverändert gespeichert ist kein neuer Name.
      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Umbuchung', 'Umbuchung');

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Umbuchung', 'Umlagen');

      final liste = await db.listenwerteVon(Listen.kategorienAusgaben);
      expect(liste.last, 'Umlagen');
      expect(liste, isNot(contains('Umbuchung')));
    });

    test('Umbenennen bei den Ausgaben bringt Budget und Budgetänderungen ganz unter den neuen '
        'Namen', () async {
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Hobby');
      await budget('Hobby', 80);
      await budgetaenderung('Hobby', 1);
      await budgetaenderung('Hobby', 6);
      // Was unter dem neuen Namen schon stand, entfällt.
      await budget('Basteln', 200);
      await budgetaenderung('Basteln', 3);

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Hobby', 'Basteln');

      expect(await budgets(), {'Basteln': 80});
      expect(await budgetaenderungen(), ['Basteln 1', 'Basteln 6']);
    });

    test('Umbenennen bei den Einnahmen zieht Budget und Budgetänderungen nur auf einen Namen '
        'ohne beides', () async {
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
      await budget('Mieteinnahmen', 40);
      await budgetaenderung('Mieteinnahmen', 1);
      await budgetaenderung('Mieteinnahmen', 4);

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');
      expect(await budgets(), {'Vermietung': 40});
      expect(await budgetaenderungen(), ['Vermietung 1', 'Vermietung 4']);

      // Hat der neue Name schon eine Budgetänderung, bleiben beide beim alten.
      await budgetaenderung('Pacht', 2);
      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Vermietung', 'Pacht');
      expect(await budgets(), {'Vermietung': 40});
      expect(await budgetaenderungen(), ['Pacht 2', 'Vermietung 1', 'Vermietung 4']);
    });

    test('Löschen nimmt die Budgetänderungen mit – mit und ohne Ersatz', () async {
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Hobby');
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Haustier');
      await budget('Hobby', 80);
      await budgetaenderung('Hobby', 1);
      await budgetaenderung('Haustier', 2);
      await budgetaenderung('Haustier', 5);
      await stichwort('Fressnapf', 'Haustier');
      // „Sonstiges“ führen beide Listen: Löschen bei den Einnahmen lässt das
      // Budget der Ausgaben-Kategorie.
      await budgetaenderung('Sonstiges', 3);

      await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Hobby');
      // Budget und Budgetänderungen gehen nicht auf den Ersatz über.
      await repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Haustier', ersatz: 'Wohnen');
      await repo.listenwertLoeschen(Listen.kategorienEinnahmen, 'Sonstiges');

      expect(await budgets(), isEmpty);
      expect(await budgetaenderungen(), ['Sonstiges 3']);
      expect((await stichworte())['Fressnapf'], 'Wohnen');
    });

    test('was beim Löschen am Budget wegfällt', () async {
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Hobby');
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Haustier');
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Garten');
      await budget('Hobby', 80);
      await budget('Haustier', 50);
      await budgetaenderung('Haustier', 1);
      await budgetaenderung('Haustier', 7);
      await budgetaenderung('Garten', 4);
      await budget('Sonstiges', 60);
      await budgetaenderung('Sonstiges', 2);

      Future<(bool, int)> wegfall(String liste, String wert) async {
        final b = await repo.budgetBeimLoeschen(liste, wert);
        return (b.budget, b.budgetaenderungen);
      }

      expect(await wegfall(Listen.kategorienAusgaben, 'Wohnen'), (false, 0));
      expect(await wegfall(Listen.kategorienAusgaben, 'Hobby'), (true, 0));
      expect(await wegfall(Listen.kategorienAusgaben, 'Haustier'), (true, 2));
      expect(await wegfall(Listen.kategorienAusgaben, 'Garten'), (false, 1));
      expect(await wegfall(Listen.kategorienAusgaben, 'Sonstiges'), (true, 1));
      // Das gehört der gleichnamigen Ausgaben-Kategorie.
      expect(await wegfall(Listen.kategorienEinnahmen, 'Sonstiges'), (false, 0));
    });

    test('Ersetzen zieht Budgetänderungen mit oder lässt sie entfallen wie das Budget', () async {
      await budget('Hobby', 80);
      await budgetaenderung('Hobby', 1);
      await budgetaenderung('Hobby', 6);

      await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Freizeit & Urlaub');
      expect(await budgets(), {'Freizeit & Urlaub': 80});
      expect(await budgetaenderungen(), ['Freizeit & Urlaub 1', 'Freizeit & Urlaub 6']);

      // Hat die neue Kategorie nur Budgetänderungen, entfallen die alten.
      await budget('Basteln', 30);
      await budgetaenderung('Basteln', 2);
      await budgetaenderung('Kinder', 9);
      await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Basteln', 'Kinder');
      expect(await budgets(), {'Freizeit & Urlaub': 80});
      expect(
        await budgetaenderungen(),
        ['Freizeit & Urlaub 1', 'Freizeit & Urlaub 6', 'Kinder 9'],
      );
    });

    test('„Umbuchung“ ist nie Ersatz und nie neue Kategorie', () async {
      await db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Umbuchung');
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Hobby');
      await stichwort('Bastelladen', 'Hobby');
      await buchung(buchungstypAusgabe, 'Hobby');

      await expectLater(
        repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Umbuchung'),
        throwsArgumentError,
      );
      await expectLater(
        repo.listenwertLoeschen(Listen.kategorienAusgaben, 'Hobby', ersatz: 'Umbuchung'),
        throwsArgumentError,
      );

      expect(await db.listenwerteVon(Listen.kategorienAusgaben), contains('Hobby'));
      expect((await stichworte())['Bastelladen'], 'Hobby');
      expect(await buchungen(), {buchungstypAusgabe: 'Hobby'});
    });

    test('Umbenennen und Ersetzen ziehen Buchungen nach ihrer Wirkung mit, Umbuchungen nie',
        () async {
      await repo.listenwertAnlegen(Listen.kategorienAusgaben, 'Hobby');
      await alleTypen('Hobby');

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Hobby', 'Basteln');
      final umbenannt = {
        // „Hobby“ führen nur die Ausgaben: Auch die Einnahme gehört dorthin.
        buchungstypEinnahme: 'Basteln',
        buchungstypAusgabe: 'Basteln',
        buchungstypErstattung: 'Basteln',
        'Bonus': 'Basteln',
        buchungstypUmbuchungAbgang: 'Hobby',
        buchungstypUmbuchungZugang: 'Hobby',
      };
      expect(await buchungen(), umbenannt);

      await repo.kategorieErsetzen(Listen.kategorienAusgaben, 'Basteln', 'Freizeit & Urlaub');
      expect(await buchungen(), {
        for (final MapEntry(key: typ, value: kategorie) in umbenannt.entries)
          typ: kategorie == 'Basteln' ? 'Freizeit & Urlaub' : kategorie,
      });
    });

    test('bei den Einnahmen zieht die Ausgabenseite nur mit, wenn die Ausgaben den Namen nicht '
        'führen', () async {
      await repo.listenwertAnlegen(Listen.kategorienEinnahmen, 'Mieteinnahmen');
      await alleTypen('Mieteinnahmen');

      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

      expect(await buchungen(), {
        buchungstypEinnahme: 'Vermietung',
        // Die Ausgaben führen den Namen nicht: Die Ausgabenseite gehört zu den
        // Einnahmen wie eine Rückzahlung.
        buchungstypAusgabe: 'Vermietung',
        buchungstypErstattung: 'Vermietung',
        'Bonus': 'Vermietung',
        buchungstypUmbuchungAbgang: 'Mieteinnahmen',
        buchungstypUmbuchungZugang: 'Mieteinnahmen',
      });

      // „Sonstiges“ führen beide Listen: Nur die Einnahme gehört zu den Einnahmen.
      await db.delete(db.buchungen).go();
      await alleTypen('Sonstiges');
      await repo.listenwertUmbenennen(Listen.kategorienEinnahmen, 'Sonstiges', 'Übrige Einnahmen');
      expect(await buchungen(), {
        buchungstypEinnahme: 'Übrige Einnahmen',
        buchungstypAusgabe: 'Sonstiges',
        buchungstypErstattung: 'Sonstiges',
        'Bonus': 'Sonstiges',
        buchungstypUmbuchungAbgang: 'Sonstiges',
        buchungstypUmbuchungZugang: 'Sonstiges',
      });
    });

    test('Umbenennen der Ausgaben-Kategorie „Umbuchung“ lässt Umbuchungen und Kontoimport',
        () async {
      await db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Umbuchung');
      await alleTypen('Umbuchung');
      await stichwort('Sparkonto', 'Umbuchung');
      await importzeile(-30, 'Umbuchung');
      await importzeile(30, 'Umbuchung');

      await repo.listenwertUmbenennen(Listen.kategorienAusgaben, 'Umbuchung', 'Umlagen');

      expect(await buchungen(), {
        buchungstypEinnahme: 'Umlagen',
        buchungstypAusgabe: 'Umlagen',
        buchungstypErstattung: 'Umlagen',
        'Bonus': 'Umlagen',
        buchungstypUmbuchungAbgang: 'Umbuchung',
        buchungstypUmbuchungZugang: 'Umbuchung',
      });
      // Im Kontoimport meint „Umbuchung“ die Umbuchung, nicht die Kategorie.
      expect((await stichworte())['Sparkonto'], 'Umbuchung');
      expect(await handwahl(), {-30: 'Umbuchung', 30: 'Umbuchung'});
    });

    test('ein Eingang mit Handwahl „Kreditraten“ zieht beim Ersetzen bei den Einnahmen mit',
        () async {
      await importzeile(30, 'Kreditraten');
      await importzeile(-338.86, 'Kreditraten');
      final pruefung = DatenpruefungRepository(db);
      final befund = (await pruefung.pruefe()).single;
      expect((befund.bezug, befund.einnahmen), ('Kreditraten', true));

      await repo.kategorieErsetzen(Listen.kategorienEinnahmen, 'Kreditraten', 'Sonstiges');

      expect(await handwahl(), {30: 'Sonstiges', -338.86: 'Kreditraten'});
      // Die Stichwörter für „Kreditraten“ gehören zu den Ausgaben.
      expect((await stichworte())['Tilgung'], 'Kreditraten');
      expect(await pruefung.pruefe(), isEmpty);
    });
  });

  group('Steuerparameter', () {
    // Eigene Stände liegen hinter dem jüngsten gelieferten Jahr – sonst
    // stießen sie auf dessen Stände.
    final n = neuestesParameterjahr;

    Future<List<ParameterwertZeile>> staende(String schluessel) async => [
          for (final p in await repo.beobachteParameter().first)
            if (p.schluessel == schluessel) p,
        ];

    test('ein neuer Stand gilt ab seinem Jahr und übernimmt Bezeichnung und den Hinweis des '
        'nächstälteren Stands', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: n + 1, wert: 13000);

      final geliefert = gelieferterWert('P_GFB', n, parameterlieferungen)!;
      expect((await db.parametersatz(n)).wert('P_GFB'), geliefert.wert);
      expect((await db.parametersatz(n + 1)).wert('P_GFB'), 13000);
      final p = await staende('P_GFB');
      expect(p.map((s) => s.gueltigAbJahr), [2026, n, n + 1]);
      expect(p.last.bezeichnung, 'Grundfreibetrag');
      expect(p.last.hinweis, p[1].hinweis);
    });

    test('ein neuer Stand für ein geliefertes Jahr bekommt den Hinweis der Lieferung', () async {
      await repo.loescheParameter('P_GFB', n);
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: n, wert: 12000);

      final stand = (await staende('P_GFB')).singleWhere((s) => s.gueltigAbJahr == n);
      expect(stand.wert, 12000);
      expect(stand.hinweis, gelieferterWert('P_GFB', n, parameterlieferungen)!.hinweis);
    });

    test('der nächstältere Stand zählt nach dem Jahr, nicht nach der Reihenfolge der Anlage',
        () async {
      Future<void> lege(int jahr, String hinweis) =>
          db.into(db.parameterwerte).insert(ParameterwerteCompanion.insert(
                schluessel: 'P_GFB',
                gueltigAbJahr: jahr,
                wert: 13000,
                bezeichnung: 'Grundfreibetrag',
                hinweis: Value(hinweis),
              ));
      await lege(n + 3, 'drei');
      await lege(n + 1, 'eins');

      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: n + 4, wert: 13500);

      final stand = (await staende('P_GFB')).singleWhere((s) => s.gueltigAbJahr == n + 4);
      expect(stand.hinweis, 'drei');
    });

    test('ein vorhandener Stand wird geändert statt verdoppelt', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: 2026, wert: 12400);

      final p = (await staende('P_GFB')).where((s) => s.gueltigAbJahr == 2026);
      expect(p.single.wert, 12400);
      expect(await staende('P_GFB'), hasLength(2));
    });

    test('„auch für“ schreibt dieselbe Zahl nur in vorhandene Stände', () async {
      await repo.speichereParameter(
        schluessel: 'P_KiSt',
        gueltigAbJahr: 2026,
        wert: 0.08,
        auchFuer: {n, n + 1},
      );

      expect({for (final s in await staende('P_KiSt')) s.gueltigAbJahr: s.wert},
          {2026: 0.08, n: 0.08});
    });

    test('nach dem Löschen gilt wieder der ältere Stand', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: n + 1, wert: 13000);
      await repo.loescheParameter('P_GFB', n + 1);

      expect((await db.parametersatz(n + 1)).wert('P_GFB'),
          gelieferterWert('P_GFB', n, parameterlieferungen)!.wert);
    });

    test('der früheste Stand lässt sich nicht löschen – spätere schon', () async {
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: n + 1, wert: 12600);
      await repo.speichereParameter(schluessel: 'P_GFB', gueltigAbJahr: n + 2, wert: 12900);
      Future<List<int>> jahre() async => [for (final p in await staende('P_GFB')) p.gueltigAbJahr];

      await expectLater(
        repo.loescheParameter('P_GFB', 2026),
        throwsA(isA<ParameterstandFest>()
            .having((f) => (f.schluessel, f.gueltigAbJahr), 'Stand', ('P_GFB', 2026))),
      );
      expect(await jahre(), [2026, n, n + 1, n + 2]);

      await repo.loescheParameter('P_GFB', n + 1);
      expect(await jahre(), [2026, n, n + 2]);
      await repo.loescheParameter('P_GFB', n + 2);
      await repo.loescheParameter('P_GFB', n);
      expect(await jahre(), [2026]);

      // Auch der einzige ist der früheste.
      await expectLater(repo.loescheParameter('P_GFB', 2026), throwsA(isA<ParameterstandFest>()));
      expect(await jahre(), [2026]);
      expect((await db.parametersatz(2026)).wert('P_GFB'), 12348);
    });

    test('unbekannte Parameter lassen sich nicht anlegen', () async {
      await expectLater(
        repo.speichereParameter(schluessel: 'P_GIBT_ES_NICHT', gueltigAbJahr: n, wert: 1),
        throwsArgumentError,
      );
    });
  });

  group('Marken der Parameterlieferung', () {
    test('„gemeldet“ geht nie zurück', () async {
      await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '1');

      await repo.merkeParameterlieferungGemeldet(2);
      expect(await db.einstellung(Einstellung.parameterLieferungGemeldet), '2');
      await repo.merkeParameterlieferungGemeldet(1);
      expect(await db.einstellung(Einstellung.parameterLieferungGemeldet), '2');
    });

    test('offen ist das jüngste Jahr der eingespielten, noch nicht gemeldeten Lieferungen',
        () async {
      // Eine neue Datenbank hat nichts zu melden.
      expect(await repo.offeneParameteruebersicht(), isNull);

      await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '1');
      expect(await repo.offeneParameteruebersicht(), neuestesParameterjahr);

      const lieferungen = [
        Parameterlieferung(nummer: 1, jahre: {2026: []}),
        Parameterlieferung(nummer: 2, jahre: {2027: []}),
        Parameterlieferung(nummer: 3, jahre: {2027: [], 2028: []}),
        Parameterlieferung(nummer: 4, jahre: {2029: []}),
      ];
      final eigene = EinstellungenRepository(db, lieferungen: lieferungen);
      await db.setzeEinstellung(Einstellung.parameterLieferung, '3');
      expect(await eigene.offeneParameteruebersicht(), 2028);
      await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '3');
      expect(await eigene.offeneParameteruebersicht(), isNull);
      // Unlesbare Marken zählen als 1.
      await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, 'x');
      expect(await eigene.offeneParameteruebersicht(), 2028);
    });

    test('die Meldung nennt das offene Jahr und was die Lieferungen dort ändern', () async {
      // Als Map, damit die Listen Element für Element verglichen werden.
      Map<String, Object> e(
        int jahr, {
        bool erstmals = false,
        List<String> bestaetigt = const [],
      }) =>
          {
            'jahr': jahr,
            'erstmals': erstmals,
            'bestaetigt': bestaetigt,
            'berichtigt': const <String>[],
            'neu': const <String>[],
          };

      Future<Map<String, Object>?> meldung() async {
        final m = await repo.offeneParametermeldung();
        if (m == null) return null;
        final a = m.aenderung;
        return {
          'jahr': m.jahr,
          'erstmals': a.erstmals,
          'bestaetigt': a.bestaetigt,
          'berichtigt': a.berichtigt,
          'neu': a.neu,
        };
      }

      Future<void> marken(String eingespielt, String gemeldet) async {
        await db.setzeEinstellung(Einstellung.parameterLieferung, eingespielt);
        await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, gemeldet);
      }

      // Eine neue Datenbank hat nichts zu melden.
      expect(await meldung(), isNull);
      await marken('2', '2');
      expect(await meldung(), isNull);
      expect(await repo.offeneParameteruebersicht(), isNull);

      // Die dritte Lieferung bestätigt nur Werte, die vorläufig waren.
      await marken('3', '2');
      expect(
        await meldung(),
        e(2027, bestaetigt: [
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
      expect(await repo.offeneParameteruebersicht(), 2027);

      // Wer die Werte 2027 noch nie gemeldet bekam, sieht sie erstmals.
      await marken('3', '1');
      expect(await meldung(), e(2027, erstmals: true));
      // Unlesbare Marken zählen als 1.
      await marken('3', 'x');
      expect(await meldung(), e(2027, erstmals: true));
    });

    test('die Meldung zählt mit den Lieferungen des Repositorys', () async {
      const lieferungen = [
        Parameterlieferung(nummer: 1, jahre: {
          2026: [GelieferterWert('P_GFB', 12348, '')],
        }),
        Parameterlieferung(nummer: 2, jahre: {
          2027: [GelieferterWert('P_GFB', 12600, '', vorlaeufig: true)],
        }),
        Parameterlieferung(nummer: 3, jahre: {
          2027: [GelieferterWert('P_GFB', 12650, '')],
          2028: [GelieferterWert('P_GFB', 12900, '')],
        }),
      ];
      final eigene = EinstellungenRepository(db, lieferungen: lieferungen);
      await db.setzeEinstellung(Einstellung.parameterLieferung, '3');
      await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '2');
      // Das jüngste Jahr ist 2028, für das es vorher nichts gab.
      final m = (await eigene.offeneParametermeldung())!;
      expect((m.jahr, m.aenderung.erstmals), (2028, true));
      await db.setzeEinstellung(Einstellung.parameterLieferungGemeldet, '3');
      expect(await eigene.offeneParametermeldung(), isNull);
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

  test('die Angabe zu Kindern lässt sich setzen und wieder leeren', () async {
    Future<PersonZeile> person1() =>
        (db.select(db.personen)..where((p) => p.person.equals('Person 1'))).getSingle();
    final vorher = await person1();
    expect(vorher.elterneigenschaft, isNull);
    // Ein festgehaltenes Jahr mit anderen Angaben als die Person.
    await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
          steuerjahr: const Value(2025),
          form: 'einzeln',
          kinder: 2,
          status1: 'Rentner',
          status2: 'Arbeitnehmer',
          kirchensteuer1: !vorher.kirchensteuer,
          kirchensteuer2: true,
          herkunft: herkunftBewusst,
          festgehaltenAm: DateTime.utc(2026, 12, 3),
        ));
    final festgehalten = await db.select(db.steuerhaushalte).get();

    for (final wert in [true, false, null]) {
      await repo.speicherePerson(
          vorher.id, PersonenCompanion(elterneigenschaft: Value(wert)));
      // Status, Kirchensteuer und alles Übrige bleiben, wie sie sind.
      expect(await person1(), vorher.copyWith(elterneigenschaft: Value(wert)));
      expect(await db.select(db.steuerhaushalte).get(), festgehalten);
    }
  });

  test('wer die Angabe zu Kindern nicht nennt, lässt sie stehen', () async {
    Future<PersonZeile> person1() =>
        (db.select(db.personen)..where((p) => p.person.equals('Person 1'))).getSingle();
    final id = (await person1()).id;
    for (final wert in [true, false]) {
      await repo.speicherePerson(id, PersonenCompanion(elterneigenschaft: Value(wert)));
      await repo.speicherePerson(
        id,
        PersonenCompanion(
          name: Value('Markus $wert'),
          geburtsdatum: Value(DateTime.utc(1972, 8, 20)),
          status: const Value('Rentner'),
          kirchensteuer: Value(wert),
        ),
      );
      final p = await person1();
      expect((p.name, p.kirchensteuer, p.elterneigenschaft), ('Markus $wert', wert, wert));
    }
  });

  group('Person mit festgehaltenen Steuerjahren', () {
    const bisher = Jahresangaben(
      form: Steuerform.zusammen,
      kinder: 1,
      status1: 'Arbeitnehmer',
      status2: 'Arbeitnehmer',
      kirche1: false,
      kirche2: false,
    );
    const auftraege = <int, Festhalteauftrag>{
      2025: (angaben: bisher, herkunft: herkunftBewusst),
      2024: (angaben: bisher, herkunft: herkunftAbgabe),
    };
    const neu = PersonenCompanion(status: Value('Rentner'), kirchensteuer: Value(true));
    final heute = DateTime.utc(2026, 12, 23);

    Future<PersonZeile> person1() =>
        (db.select(db.personen)..where((p) => p.person.equals('Person 1'))).getSingle();

    test('die Jahre behalten die bisherigen Angaben, die Person bekommt die neuen', () async {
      await repo.speicherePerson((await person1()).id, neu, festhalten: auftraege, am: heute);

      final p = await person1();
      expect((p.status, p.kirchensteuer), ('Rentner', true));
      final zeilen = await (db.select(db.steuerhaushalte)
            ..orderBy([(h) => OrderingTerm(expression: h.steuerjahr)]))
          .get();
      expect(
        [for (final z in zeilen) (z.steuerjahr, z.herkunft, z.festgehaltenAm)],
        [(2024, 'abgabe', heute), (2025, 'bewusst', heute)],
      );
      for (final z in zeilen) {
        expect(
          (z.form, z.kinder, z.status1, z.status2, z.kirchensteuer1, z.kirchensteuer2),
          ('zusammen', 1, 'Arbeitnehmer', 'Arbeitnehmer', false, false),
        );
      }
    });

    test('ohne Tag ein Fehler, und nichts ist geschrieben', () async {
      final vorher = await person1();
      await expectLater(
        repo.speicherePerson(vorher.id, neu, festhalten: auftraege),
        throwsArgumentError,
      );
      expect(await person1(), vorher);
      expect(await db.select(db.steuerhaushalte).get(), isEmpty);
    });

    test('scheitert die Person, ist auch kein Jahr festgehalten', () async {
      final vorher = await person1();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON personen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
        repo.speicherePerson(vorher.id, neu, festhalten: auftraege, am: heute),
        throwsA(anything),
      );
      expect(await person1(), vorher);
      expect(await db.select(db.steuerhaushalte).get(), isEmpty);
    });
  });

  test('mehrere Vorgaben werden zusammen geschrieben – oder keine', () async {
    await repo.setzeMehrere({
      Einstellung.benachrichtigungVorlaufTage: '14',
      Einstellung.benachrichtigungStunde: '18',
    });
    expect(await db.einstellung(Einstellung.benachrichtigungVorlaufTage), '14');
    expect(await db.einstellung(Einstellung.benachrichtigungStunde), '18');

    // Scheitert der zweite Wert, bleibt auch der erste, wie er war.
    await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON einstellungen '
        "WHEN NEW.schluessel = '${Einstellung.benachrichtigungStunde.schluessel}' "
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
    await expectLater(
      repo.setzeMehrere({
        Einstellung.benachrichtigungVorlaufTage: '30',
        Einstellung.benachrichtigungStunde: '7',
      }),
      throwsA(anything),
    );
    expect(await db.einstellung(Einstellung.benachrichtigungVorlaufTage), '14');
    expect(await db.einstellung(Einstellung.benachrichtigungStunde), '18');
  });

  test('eine Vorgabe lässt sich setzen', () async {
    await repo.setze(Einstellung.warnfristTage, '45');
    expect(await db.einstellung(Einstellung.warnfristTage), '45');
  });
}
