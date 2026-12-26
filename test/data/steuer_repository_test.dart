import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:flutter_test/flutter_test.dart';

SteuerbelegeCompanion _beleg(String beschreibung, DateTime datum, {double betrag = 100}) =>
    SteuerbelegeCompanion.insert(
      datum: datum,
      beschreibung: beschreibung,
      steuerkategorie: 'Arbeitsmittel',
      betrag: betrag,
    );

DateTime _uhr() => DateTime.utc(2026, 12, 23, 9);

final _heute = DateTime.utc(2026, 12, 23);

Jahresangaben _angaben({
  Steuerform form = Steuerform.unverheiratet,
  int kinder = 1,
  String status1 = 'Arbeitnehmer',
  String status2 = 'Rentner',
  bool kirche1 = true,
  bool kirche2 = false,
}) =>
    Jahresangaben(
      form: form,
      kinder: kinder,
      status1: status1,
      status2: status2,
      kirche1: kirche1,
      kirche2: kirche2,
    );

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late SteuerRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
    repo = SteuerRepository(db);
  });
  tearDown(() => db.close());

  test('Belege kommen neueste zuerst und starten mit ihren Vorgaben', () async {
    expect(await repo.beobachteBelege().first, isEmpty);

    await repo.speichereBeleg(_beleg('Laptop', DateTime.utc(2026, 1, 15)));
    await repo.speichereBeleg(_beleg('Kontoführung 1', DateTime.utc(2026, 12, 31)));
    await repo.speichereBeleg(_beleg('Kontoführung 2', DateTime.utc(2026, 12, 31)));
    await repo.speichereBeleg(_beleg('Fachbuch', DateTime.utc(2026, 3, 10)));

    final belege = await repo.beobachteBelege().first;
    // Am selben Tag steht der zuletzt erfasste Beleg oben.
    expect(
      [for (final b in belege) b.beschreibung],
      ['Kontoführung 2', 'Kontoführung 1', 'Fachbuch', 'Laptop'],
    );
    final laptop = belege.last;
    expect(
      (laptop.person, laptop.erstattung, laptop.belegVorhanden, laptop.notiz),
      ('Gemeinsam', 0, true, ''),
    );
  });

  test('ein Beleg lässt sich stückweise ändern und löschen', () async {
    await repo.speichereBeleg(_beleg('Zahnersatz', DateTime.utc(2026, 4, 14), betrag: 1850));
    final id = (await repo.beobachteBelege().first).single.id;

    await repo.speichereBeleg(
      const SteuerbelegeCompanion(
        steuerkategorie: Value('Krankheitskosten'),
        person: Value('Person 2'),
        erstattung: Value(650),
        belegVorhanden: Value(false),
      ),
      id: id,
    );
    final beleg = (await repo.beobachteBelege().first).single;
    expect(
      (beleg.beschreibung, beleg.betrag, beleg.steuerkategorie, beleg.person, beleg.erstattung),
      ('Zahnersatz', 1850, 'Krankheitskosten', 'Person 2', 650),
    );
    expect(beleg.belegVorhanden, isFalse);

    await repo.loescheBeleg(id);
    expect(await repo.beobachteBelege().first, isEmpty);
  });

  test('einen gelöschten Beleg zu ändern ist ein Fehler und legt keinen an', () async {
    await repo.speichereBeleg(_beleg('Laptop', DateTime.utc(2026, 1, 15)));
    final id = (await repo.beobachteBelege().first).single.id;
    // Ohne jede Änderung gibt es die Zeile trotzdem.
    await repo.speichereBeleg(_beleg('Laptop', DateTime.utc(2026, 1, 15)), id: id);
    await repo.loescheBeleg(id);
    await expectLater(
      repo.speichereBeleg(_beleg('Laptop', DateTime.utc(2026, 1, 15)), id: id),
      throwsA(isA<BelegFehlt>()
          .having((f) => '$f', 'Text', 'Diesen Beleg gibt es nicht mehr.')),
    );
    expect(await repo.beobachteBelege().first, isEmpty);
  });

  test('Belege stehen auf den Cent genau da; ein Betrag ohne endlichen Wert wird abgelehnt',
      () async {
    final tag = DateTime.utc(2026, 1, 15);
    await repo.speichereBeleg(
      _beleg('Laptop', tag, betrag: 12.346).copyWith(erstattung: const Value(1.234)),
    );
    var beleg = (await repo.beobachteBelege().first).single;
    expect((beleg.betrag, beleg.erstattung), (12.35, 1.23));

    // 1e307 ist selbst noch endlich, in Cent aber nicht mehr.
    for (final wert in [double.nan, double.infinity, 1e307]) {
      await expectLater(
        repo.speichereBeleg(_beleg('Laptop', tag, betrag: wert)),
        throwsArgumentError,
        reason: '$wert',
      );
      await expectLater(
        repo.speichereBeleg(SteuerbelegeCompanion(erstattung: Value(wert)), id: beleg.id),
        throwsArgumentError,
        reason: '$wert',
      );
    }
    // Was nicht genannt ist, bleibt, wie es war.
    await repo.speichereBeleg(const SteuerbelegeCompanion(notiz: Value('neu')), id: beleg.id);
    beleg = (await repo.beobachteBelege().first).single;
    expect((beleg.betrag, beleg.erstattung, beleg.notiz), (12.35, 1.23, 'neu'));

    // Auch beim Ändern wird auf den Cent gerundet.
    await repo.speichereBeleg(
      const SteuerbelegeCompanion(betrag: Value(20.006), erstattung: Value(2.004)),
      id: beleg.id,
    );
    beleg = (await repo.beobachteBelege().first).single;
    expect((beleg.betrag, beleg.erstattung), (20.01, 2.0));
  });

  test('Lohnangaben gibt es einmal je Steuerjahr und Person', () async {
    Future<void> speichere(
      int jahr,
      String person,
      double brutto, {
      Value<double> km = const Value.absent(),
      Value<int> tage = const Value.absent(),
    }) =>
        repo.speichereLohn(
          angaben: SteuerangabenCompanion.insert(
            steuerjahr: jahr,
            person: person,
            bruttolohn: Value(brutto),
            entfernungKm: km,
            arbeitstage: tage,
            vorlaeufig: const Value(false),
          ),
          steuerklasse: null,
          lohnersatz: null,
          mehrereArbeitgeber: null,
          freibetrag: null,
        );

    await speichere(2026, steuerPerson1, 58000);
    await speichere(2026, steuerPerson2, 25800);
    await speichere(2025, steuerPerson1, 56000);
    // Erneutes Speichern ersetzt die Zeile.
    await speichere(
      2026,
      steuerPerson1,
      59000,
      km: const Value(24),
      tage: const Value(140),
    );

    final zeilen = await repo.beobachteAngaben().first;
    expect(zeilen, hasLength(3));
    final p1 = zeilen.singleWhere((z) => z.steuerjahr == 2026 && z.person == steuerPerson1);
    expect((p1.bruttolohn, p1.entfernungKm, p1.arbeitstage), (59000, 24, 140));
    // Nicht genannte Werte sind 0.
    expect((p1.lohnsteuer, p1.rvArbeitgeber, p1.homeofficeTage), (0, 0, 0));
  });

  test('Renten gibt es einmal je Person; Beginn und Freibetrag dürfen fehlen', () async {
    await repo.speichereRentenangaben(RentenangabenCompanion.insert(
      person: steuerPerson2,
      gesetzlicheRente: const Value(1240),
      ertragsanteil: const Value(0.18),
    ));
    var rente = (await repo.beobachteRentenangaben().first).single;
    expect(
      (rente.rentenbeginn, rente.rentenfreibetrag, rente.gesetzlicheRente, rente.ertragsanteil),
      (null, null, 1240, 0.18),
    );
    expect((rente.betriebsrente, rente.privateRente), (0, 0));

    await repo.speichereRentenangaben(RentenangabenCompanion.insert(
      person: steuerPerson2,
      rentenbeginn: Value(DateTime.utc(2025, 6, 1)),
      gesetzlicheRente: const Value(1260),
      rentenfreibetrag: const Value(2455),
    ));
    rente = (await repo.beobachteRentenangaben().first).single;
    expect(
      (rente.rentenbeginn, rente.rentenfreibetrag, rente.gesetzlicheRente),
      (DateTime.utc(2025, 6, 1), 2455, 1260),
    );
  });

  /// Lässt jedes Schreiben [wann] („INSERT“ oder „UPDATE“) in [tabelle] scheitern.
  Future<void> stoere(String wann, String tabelle, [String bedingung = '']) =>
      db.customStatement('CREATE TRIGGER stoerung BEFORE $wann ON $tabelle $bedingung '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

  /// Zusammenveranlagung, Haushaltsform und Kinderzahl laut Einstellungen.
  Future<(String, String, String)> einstellungen() async => (
        await db.einstellung(Einstellung.zusammenveranlagung),
        await db.einstellung(Einstellung.haushaltsform),
        await db.einstellung(Einstellung.anzahlKinder),
      );

  Future<List<SteuerhaushaltZeile>> haushalte() => repo.beobachteHaushalte().first;

  /// Eine Zeile mit allen Angaben einer Person, auch den Kapitalbeträgen.
  Future<void> volleSteuerperson(int jahr, String person) =>
      db.into(db.steuerpersonen).insert(SteuerpersonenCompanion.insert(
            steuerjahr: jahr,
            person: person,
            steuerklasse: const Value('III'),
            lohnersatz: const Value(512.5),
            mehrereArbeitgeber: const Value(true),
            freibetrag: const Value(false),
            kapitalertraege: const Value(700),
            kapitalertragsteuer: const Value(12.34),
          ));

  group('Lohn', () {
    SteuerangabenCompanion lohn({
      double brutto = 58000,
      Value<bool?> vorlaeufig = const Value(false),
      String person = steuerPerson1,
    }) =>
        SteuerangabenCompanion(
          steuerjahr: const Value(2026),
          person: Value(person),
          bruttolohn: Value(brutto),
          vorlaeufig: vorlaeufig,
        );

    Future<void> speichere(
      SteuerangabenCompanion angaben, {
      String? steuerklasse,
      double? lohnersatz,
      bool? mehrereArbeitgeber,
      bool? freibetrag,
    }) =>
        repo.speichereLohn(
          angaben: angaben,
          steuerklasse: steuerklasse,
          lohnersatz: lohnersatz,
          mehrereArbeitgeber: mehrereArbeitgeber,
          freibetrag: freibetrag,
        );

    test('schreibt Lohn und weitere Angaben; „vorläufig“ geht mit echten Werten auf nein',
        () async {
      await speichere(
        lohn(brutto: 56000, vorlaeufig: const Value(true)),
        steuerklasse: 'IV',
      );
      expect((await repo.beobachteAngaben().first).single.vorlaeufig, isTrue);

      await speichere(
        lohn(),
        steuerklasse: 'IV mit Faktor',
        lohnersatz: 0,
        mehrereArbeitgeber: false,
        freibetrag: true,
      );
      final zeile = (await repo.beobachteAngaben().first).single;
      expect((zeile.bruttolohn, zeile.vorlaeufig), (58000, false));
      final person = (await repo.beobachteSteuerpersonen().first).single;
      expect((person.steuerjahr, person.person), (2026, steuerPerson1));
      expect(
        (person.steuerklasse, person.lohnersatz, person.mehrereArbeitgeber, person.freibetrag),
        ('IV mit Faktor', 0, false, true),
      );
      expect((person.kapitalertraege, person.kapitalertragsteuer), (null, null));
    });

    test('leer bleibt leer, und die eigenen Kapitalbeträge bleiben unberührt', () async {
      await volleSteuerperson(2026, steuerPerson1);
      await volleSteuerperson(2026, steuerPerson2);

      await speichere(lohn());
      final [p1, p2] = await repo.beobachteSteuerpersonen().first;
      expect(
        (p1.steuerklasse, p1.lohnersatz, p1.mehrereArbeitgeber, p1.freibetrag),
        (null, null, null, null),
      );
      expect((p1.kapitalertraege, p1.kapitalertragsteuer), (700, 12.34));
      expect((p2.steuerklasse, p2.lohnersatz), ('III', 512.5));
    });

    test('ohne „vorläufig“, Jahr oder Person ein Fehler, und nichts ist geschrieben', () async {
      for (final angaben in [
        lohn(vorlaeufig: const Value.absent()),
        lohn(vorlaeufig: const Value(null)),
        lohn(person: 'Gemeinsam'),
        const SteuerangabenCompanion(steuerjahr: Value(2026), vorlaeufig: Value(false)),
        const SteuerangabenCompanion(person: Value(steuerPerson1), vorlaeufig: Value(false)),
      ]) {
        await expectLater(speichere(angaben), throwsArgumentError);
      }
      expect(await repo.beobachteAngaben().first, isEmpty);
      expect(await repo.beobachteSteuerpersonen().first, isEmpty);
    });

    test('Beträge stehen auf den Cent da; unendliche weist es ab', () async {
      await speichere(lohn(brutto: 58000.005), lohnersatz: 410.004);
      expect((await repo.beobachteAngaben().first).single.bruttolohn, 58000.01);
      expect((await repo.beobachteSteuerpersonen().first).single.lohnersatz, 410);

      for (final wert in [double.nan, double.infinity, double.negativeInfinity]) {
        await expectLater(speichere(lohn(brutto: wert)), throwsArgumentError);
        await expectLater(speichere(lohn(brutto: 1), lohnersatz: wert), throwsArgumentError);
        await expectLater(
          speichere(lohn(brutto: 1).copyWith(entfernungKm: Value(wert))),
          throwsArgumentError,
        );
      }
      expect((await repo.beobachteAngaben().first).single.bruttolohn, 58000.01);
      expect((await repo.beobachteSteuerpersonen().first).single.lohnersatz, 410);
    });

    test('jeder Lohnbetrag wird für sich gerundet und geprüft', () async {
      SteuerangabenCompanion mitBetraegen(double Function(int nr) betrag) => lohn().copyWith(
            bruttolohn: Value(betrag(1)),
            lohnsteuer: Value(betrag(2)),
            solidaritaetszuschlag: Value(betrag(3)),
            kirchensteuer: Value(betrag(4)),
            rvArbeitnehmer: Value(betrag(5)),
            rvArbeitgeber: Value(betrag(6)),
            krankenversicherung: Value(betrag(7)),
            pflegeversicherung: Value(betrag(8)),
            arbeitslosenversicherung: Value(betrag(9)),
          );

      await speichere(mitBetraegen((nr) => nr + 0.005));
      final z = (await repo.beobachteAngaben().first).single;
      expect(
        [
          z.bruttolohn, z.lohnsteuer, z.solidaritaetszuschlag, z.kirchensteuer,
          z.rvArbeitnehmer, z.rvArbeitgeber, z.krankenversicherung, z.pflegeversicherung,
          z.arbeitslosenversicherung,
        ],
        [1.01, 2.01, 3.01, 4.01, 5.01, 6.01, 7.01, 8.01, 9.01],
      );

      for (final wert in [double.nan, double.infinity]) {
        for (var falsch = 1; falsch <= 9; falsch++) {
          await expectLater(
            speichere(mitBetraegen((nr) => nr == falsch ? wert : 0)),
            throwsArgumentError,
            reason: 'Betrag $falsch',
          );
        }
      }
      expect((await repo.beobachteAngaben().first).single, z);
    });

    test('scheitern die weiteren Angaben, bleibt auch der Lohn, wie er war', () async {
      await speichere(lohn(brutto: 56000, vorlaeufig: const Value(true)), steuerklasse: 'I');
      await stoere('INSERT', 'steuerpersonen');

      await expectLater(speichere(lohn(), steuerklasse: 'II'), throwsA(anything));
      final zeile = (await repo.beobachteAngaben().first).single;
      expect((zeile.bruttolohn, zeile.vorlaeufig), (56000, true));
      expect((await repo.beobachteSteuerpersonen().first).single.steuerklasse, 'I');
    });
  });

  group('Haushalt ab jetzt', () {
    Future<void> speichere({
      int jahr = 2026,
      Steuerform? form,
      int kinder = 1,
      double? ertraege,
      double steuer = 0,
      Map<String, Kapitalbetraege>? jePerson,
      Map<int, Festhalteauftrag> festhalten = const {},
    }) =>
        repo.speichereHaushaltAbJetzt(
          steuerjahr: jahr,
          form: form,
          kinder: kinder,
          kapitalertraege: ertraege,
          kapitalertragsteuer: steuer,
          kapitalJePerson: jePerson,
          festhalten: festhalten,
          am: _heute,
        );

    test('Form und Kinder gelten für alle Jahre, Kapitalerträge je Jahr', () async {
      expect(await einstellungen(), (zusammenveranlagungJa, '', '0'));
      expect(await repo.beobachteSteuerjahre().first, isEmpty);

      await speichere(form: Steuerform.einzeln, kinder: 2, ertraege: 2400, steuer: 100);
      expect(await einstellungen(), (zusammenveranlagungNein, 'einzeln', '2'));
      await speichere(jahr: 2025, form: Steuerform.zusammen);
      // „zusammen“ leert die Form für zwei Erklärungen.
      expect(await einstellungen(), (zusammenveranlagungJa, '', '1'));

      final [j2025, j2026] = await repo.beobachteSteuerjahre().first;
      expect((j2026.steuerjahr, j2026.kapitalertraege, j2026.kapitalertragsteuer),
          (2026, 2400, 100));
      // Ohne eigenen Wert zählen die Einnahmen der Kategorie „Kapitalerträge“.
      expect((j2025.steuerjahr, j2025.kapitalertraege, j2025.kapitalertragsteuer),
          (2025, null, 0));

      await speichere(form: Steuerform.unverheiratet);
      expect(await einstellungen(), (zusammenveranlagungNein, 'unverheiratet', '1'));
      await speichere(form: Steuerform.allein);
      expect(await einstellungen(), (zusammenveranlagungNein, 'allein', '1'));
      final jahre = await repo.beobachteSteuerjahre().first;
      expect(jahre, hasLength(2));
      expect((jahre.last.kapitalertraege, jahre.last.kapitalertragsteuer), (null, 0));
      // Für das bearbeitete Jahr ist damit nichts festgehalten.
      expect(await haushalte(), isEmpty);
    });

    test('ohne Form bleiben beide Einstellungen zur Form unberührt', () async {
      await db.setzeEinstellung(Einstellung.zusammenveranlagung, zusammenveranlagungNein);
      await speichere(kinder: 3);
      // Die nur angenommene Form ist nicht festgelegt.
      expect(await einstellungen(), (zusammenveranlagungNein, '', '3'));

      await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
      await speichere(kinder: 2);
      expect(await einstellungen(), (zusammenveranlagungNein, 'allein', '2'));
    });

    test('eigene Kapitalbeträge lassen die übrigen Angaben der Person stehen', () async {
      await volleSteuerperson(2026, steuerPerson1);
      await volleSteuerperson(2026, steuerPerson2);

      await speichere(ertraege: 3000, jePerson: {
        steuerPerson1: (ertraege: 2500, steuer: null),
      });
      final [p1, p2] = await repo.beobachteSteuerpersonen().first;
      expect((p1.kapitalertraege, p1.kapitalertragsteuer), (2500, null));
      expect(
        (p1.steuerklasse, p1.lohnersatz, p1.mehrereArbeitgeber, p1.freibetrag),
        ('III', 512.5, true, false),
      );
      // Wer nicht genannt ist, behält seine Beträge.
      expect((p2.kapitalertraege, p2.kapitalertragsteuer), (700, 12.34));

      await speichere(ertraege: 3000);
      expect((await repo.beobachteSteuerpersonen().first).first.kapitalertraege, 2500);
    });

    test('hält zuerst die genannten Jahre mit ihren bisherigen Angaben fest', () async {
      await speichere(form: Steuerform.einzeln, kinder: 2, festhalten: {
        2025: (angaben: _angaben(form: Steuerform.zusammen), herkunft: herkunftBewusst),
        2024: (
          angaben: _angaben(form: Steuerform.zusammen, kinder: 0),
          herkunft: herkunftAbgabe,
        ),
      });
      final zeilen = await haushalte();
      expect(
        [for (final z in zeilen) (z.steuerjahr, z.form, z.kinder, z.herkunft, z.festgehaltenAm)],
        [
          (2024, 'zusammen', 0, 'abgabe', _heute),
          (2025, 'zusammen', 1, 'bewusst', _heute),
        ],
      );
      expect(await einstellungen(), (zusammenveranlagungNein, 'einzeln', '2'));
    });

    test('für ein festgehaltenes Jahr ein Fehler, und nichts ist geschrieben', () async {
      await halteAngabenFestIn(
        db,
        steuerjahr: 2026,
        auftrag: (angaben: _angaben(), herkunft: herkunftAbgabe),
        am: _heute,
      );
      await expectLater(
        speichere(form: Steuerform.einzeln, kinder: 4, ertraege: 1, festhalten: {
          2025: (angaben: _angaben(), herkunft: herkunftBewusst),
        }),
        throwsA(isA<JahrSchonFestgehalten>()
            .having((f) => f.steuerjahr, 'steuerjahr', 2026)
            .having((f) => '$f', 'Text', 'Für 2026 sind die Angaben schon festgehalten.')),
      );
      expect(await einstellungen(), (zusammenveranlagungJa, '', '0'));
      expect([for (final z in await haushalte()) z.steuerjahr], [2026]);
      expect(await repo.beobachteSteuerjahre().first, isEmpty);
    });

    test('falsche Eingaben weist es ab, bevor etwas geschrieben ist', () async {
      for (final versuch in [
        () => speichere(ertraege: double.nan),
        () => speichere(steuer: double.infinity),
        () => speichere(jePerson: {steuerPerson1: (ertraege: double.infinity, steuer: 0)}),
        () => speichere(jePerson: {steuerPerson2: (ertraege: 0, steuer: double.nan)}),
        () => speichere(jePerson: {'Gemeinsam': (ertraege: 0, steuer: 0)}),
        () => speichere(festhalten: {
              2026: (angaben: _angaben(), herkunft: herkunftBewusst),
            }),
      ]) {
        await expectLater(versuch(), throwsArgumentError);
      }
      expect(await einstellungen(), (zusammenveranlagungJa, '', '0'));
      expect(await haushalte(), isEmpty);
      expect(await repo.beobachteSteuerjahre().first, isEmpty);
      expect(await repo.beobachteSteuerpersonen().first, isEmpty);
    });

    test('Kapitalbeträge stehen auf den Cent da', () async {
      await speichere(ertraege: 990.005, steuer: -0.001, jePerson: {
        steuerPerson2: (ertraege: 12.344, steuer: 1.005),
      });
      final jahr = (await repo.beobachteSteuerjahre().first).single;
      expect((jahr.kapitalertraege, jahr.kapitalertragsteuer), (990.01, 0));
      expect(jahr.kapitalertragsteuer.isNegative, isFalse);
      final person = (await repo.beobachteSteuerpersonen().first).single;
      expect((person.kapitalertraege, person.kapitalertragsteuer), (12.34, 1.01));
    });

    test('scheitert der letzte Schritt, bleibt alles wie vorher', () async {
      await stoere('INSERT', 'steuerpersonen');
      await expectLater(
        speichere(
          form: Steuerform.einzeln,
          kinder: 2,
          ertraege: 500,
          jePerson: {steuerPerson1: (ertraege: 100, steuer: 0)},
          festhalten: {2025: (angaben: _angaben(), herkunft: herkunftBewusst)},
        ),
        throwsA(anything),
      );
      expect(await einstellungen(), (zusammenveranlagungJa, '', '0'));
      expect(await haushalte(), isEmpty);
      expect(await repo.beobachteSteuerjahre().first, isEmpty);
    });
  });

  group('Haushalt nur für ein Jahr', () {
    Future<void> speichere(
      Jahresangaben angaben, {
      double? ertraege,
      double steuer = 0,
      Map<String, Kapitalbetraege>? jePerson,
      bool gesperrt = false,
      Steuerform bisher = Steuerform.zusammen,
      DateTime? am,
    }) =>
        repo.speichereHaushaltNurFuer(
          steuerjahr: 2026,
          angaben: angaben,
          kapitalertraege: ertraege,
          kapitalertragsteuer: steuer,
          kapitalJePerson: jePerson,
          formGesperrt: gesperrt,
          bisherigeForm: bisher,
          am: am ?? _heute,
        );

    test('legt die Angaben als bewusst festgelegt an, ohne die Einstellungen', () async {
      await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
      await volleSteuerperson(2026, steuerPerson2);
      await speichere(
        _angaben(kinder: 3),
        ertraege: 800,
        steuer: 7.505,
        jePerson: {steuerPerson2: (ertraege: 300, steuer: 5)},
      );
      final z = (await haushalte()).single;
      expect((z.steuerjahr, z.form, z.kinder), (2026, 'unverheiratet', 3));
      expect(
        (z.status1, z.status2, z.kirchensteuer1, z.kirchensteuer2),
        ('Arbeitnehmer', 'Rentner', true, false),
      );
      expect((z.herkunft, z.festgehaltenAm), ('bewusst', _heute));
      expect(await einstellungen(), (zusammenveranlagungJa, 'allein', '0'));
      final jahr = (await repo.beobachteSteuerjahre().first).single;
      expect((jahr.steuerjahr, jahr.kapitalertraege, jahr.kapitalertragsteuer), (2026, 800, 7.51));
      final person = (await repo.beobachteSteuerpersonen().first).single;
      expect(
        (person.kapitalertraege, person.kapitalertragsteuer, person.steuerklasse,
            person.lohnersatz),
        (300, 5, 'III', 512.5),
      );
    });

    test('ein zweites Speichern ändert nur die Werte, nicht Herkunft und Tag', () async {
      await halteAngabenFestIn(
        db,
        steuerjahr: 2026,
        auftrag: (angaben: _angaben(), herkunft: herkunftAbgabe),
        am: DateTime.utc(2027, 3, 15),
      );
      await speichere(
        _angaben(kinder: 0, status1: 'Beamter', status2: 'Student', kirche1: false, kirche2: true),
        gesperrt: true,
        bisher: Steuerform.unverheiratet,
        am: DateTime.utc(2027, 5, 1),
      );
      final z = (await haushalte()).single;
      expect(
        (z.form, z.kinder, z.status1, z.status2, z.kirchensteuer1, z.kirchensteuer2),
        ('unverheiratet', 0, 'Beamter', 'Student', false, true),
      );
      expect((z.herkunft, z.festgehaltenAm), ('abgabe', DateTime.utc(2027, 3, 15)));

      await speichere(_angaben(form: Steuerform.einzeln));
      expect((await haushalte()).single.form, 'einzeln');
    });

    test('eine andere Form ist gesperrt, die übrigen Werte sind es nicht', () async {
      final gesperrt = throwsA(isA<FormGesperrt>()
          .having((f) => f.steuerjahr, 'steuerjahr', 2026)
          .having((f) => '$f', 'Text', 'Die Art der Erklärung für 2026 ist gesperrt.'));
      await expectLater(speichere(_angaben(), ertraege: 5, gesperrt: true), gesperrt);
      expect(await haushalte(), isEmpty);
      expect(await repo.beobachteSteuerjahre().first, isEmpty);

      await speichere(_angaben(form: Steuerform.zusammen, kinder: 2), gesperrt: true);
      expect((await haushalte()).single.kinder, 2);

      // Wer mit einem veralteten Stand speichert, kommt an der festgehaltenen
      // Form nicht vorbei.
      await expectLater(
        speichere(_angaben(), gesperrt: true, bisher: Steuerform.unverheiratet),
        gesperrt,
      );
      expect((await haushalte()).single.form, 'zusammen');
    });

    test('ist die festgehaltene Form unlesbar, zählt für die Sperre die bisherige', () async {
      await speichere(_angaben());
      await db.customStatement("UPDATE steuerhaushalte SET form = 'quer'");
      final einzeln = _angaben(form: Steuerform.einzeln);
      await expectLater(
        speichere(einzeln, gesperrt: true, bisher: Steuerform.allein),
        throwsA(isA<FormGesperrt>()),
      );
      expect((await haushalte()).single.form, 'quer');
      await speichere(einzeln, gesperrt: true, bisher: Steuerform.einzeln);
      expect((await haushalte()).single.form, 'einzeln');
    });

    test('unendliche Beträge weist es ab', () async {
      await expectLater(speichere(_angaben(), ertraege: double.nan), throwsArgumentError);
      await expectLater(speichere(_angaben(), steuer: double.infinity), throwsArgumentError);
      expect(await haushalte(), isEmpty);
    });

    test('scheitern die Kapitalbeträge, bleibt alles wie vorher', () async {
      await speichere(_angaben(), ertraege: 100);
      await stoere('INSERT', 'steuerjahre');
      await expectLater(speichere(_angaben(kinder: 5), ertraege: 200), throwsA(anything));
      expect((await haushalte()).single.kinder, 1);
      expect((await repo.beobachteSteuerjahre().first).single.kapitalertraege, 100);
    });

    test('Lösen löscht nur die Angaben dieses Jahres, nicht die Kapitalbeträge', () async {
      await speichere(_angaben(), ertraege: 100);
      await halteAngabenFestIn(
        db,
        steuerjahr: 2025,
        auftrag: (angaben: _angaben(), herkunft: herkunftBewusst),
        am: _heute,
      );
      await repo.loeseAngaben(2026);
      expect([for (final z in await haushalte()) z.steuerjahr], [2025]);
      expect((await repo.beobachteSteuerjahre().first).single.kapitalertraege, 100);
    });

    group('Lösen und der Stand der Erklärungen', () {
      Future<void> erklaerung(SteuererklaerungenCompanion daten, {int jahr = 2026}) =>
          db.into(db.steuererklaerungen).insert(daten.copyWith(
                steuerjahr: Value(jahr),
                person: const Value('Person 1'),
              ));
      Future<void> haken(int jahr) =>
          db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
                art: 'steuererklaerung',
                kennung: Value('$jahr'),
                erledigtAm: _heute,
                bezeichnung: 'Steuererklärung $jahr',
                bereich: 'Steuer',
              ));
      final abgabe = SteuererklaerungenCompanion(abgegebenAm: Value(_heute));

      for (final (was, stand) in <(String, Future<void> Function())>[
        ('Abgabe', () => erklaerung(abgabe)),
        (
          'Bescheid',
          () => erklaerung(SteuererklaerungenCompanion(
                bescheidVom: Value(_heute),
                bescheidErgebnis: const Value(1),
              )),
        ),
        (
          'keine Erklärung',
          () => erklaerung(SteuererklaerungenCompanion(keineErklaerungAm: Value(_heute))),
        ),
        ('früherer Haken', () => haken(2026)),
      ]) {
        test('mit einem Eintrag löst sich nichts: $was', () async {
          await speichere(_angaben());
          final vorher = await haushalte();
          await stand();
          await expectLater(
            repo.loeseAngaben(2026),
            throwsA(isA<AngabenGebunden>().having((f) => f.steuerjahr, 'steuerjahr', 2026).having(
                  (f) => '$f',
                  'Text',
                  'Die Angaben für 2026 gehören zu einer Erklärung.',
                )),
          );
          expect(await haushalte(), vorher);
        });
      }

      test('Beiwerk und ein Eintrag in einem anderen Jahr binden nicht', () async {
        await speichere(_angaben());
        await erklaerung(const SteuererklaerungenCompanion(beratung: Value(true)));
        await erklaerung(abgabe, jahr: 2025);
        await haken(2024);
        await repo.loeseAngaben(2026);
        expect(await haushalte(), isEmpty);
      });
    });
  });

  group('Festhalten und Lösen in einem größeren Vorgang', () {
    Future<bool> halte(Jahresangaben angaben, String herkunft, {DateTime? am}) =>
        halteAngabenFestIn(
          db,
          steuerjahr: 2026,
          auftrag: (angaben: angaben, herkunft: herkunft),
          am: am ?? _heute,
        );
    Future<Angabenloesung> loese(Jahresangaben ohneZeile) =>
        loeseAngabenNachRuecknahmeIn(db, steuerjahr: 2026, ohneZeile: ohneZeile);

    test('Festhalten überschreibt nichts', () async {
      expect(await halte(_angaben(), herkunftBewusst), isTrue);
      final vorher = (await haushalte()).single;
      expect(
        await halte(_angaben(kinder: 4), herkunftAbgabe, am: DateTime.utc(2027, 3, 15)),
        isFalse,
      );
      expect((await haushalte()).single, vorher);
    });

    test('gleiche Angaben wie ohne Zeile: gelöscht', () async {
      await halte(_angaben(), herkunftAbgabe);
      expect(await loese(_angaben()), Angabenloesung.geloest);
      expect(await haushalte(), isEmpty);
    });

    test('bei einer Person zählen die Angaben von Person 2 nicht mit', () async {
      await halte(_angaben(form: Steuerform.allein), herkunftAbgabe);
      expect(
        await loese(_angaben(form: Steuerform.allein, status2: 'Student', kirche2: true)),
        Angabenloesung.geloest,
      );
    });

    test('jede abweichende Angabe bleibt stehen, jetzt als bewusst festgelegt', () async {
      for (final heute in [
        _angaben(form: Steuerform.zusammen),
        _angaben(kinder: 2),
        _angaben(status1: 'Rentner'),
        _angaben(status2: 'Student'),
        _angaben(kirche1: false),
        _angaben(kirche2: true),
      ]) {
        await repo.loeseAngaben(2026);
        await halte(_angaben(), herkunftAbgabe);
        final vorher = (await haushalte()).single;
        expect(await loese(heute), Angabenloesung.behalten);
        expect((await haushalte()).single, vorher.copyWith(herkunft: herkunftBewusst));
      }
    });

    test('eine unlesbare Form gilt als abweichend und bleibt stehen', () async {
      await halte(_angaben(), herkunftAbgabe);
      await db.customStatement("UPDATE steuerhaushalte SET form = 'quer'");
      final vorher = (await haushalte()).single;
      expect(await loese(_angaben()), Angabenloesung.behalten);
      expect((await haushalte()).single, vorher.copyWith(herkunft: herkunftBewusst));
    });

    test('bewusst Festgelegtes und ein Jahr ohne Zeile bleiben, wie sie sind', () async {
      expect(await loese(_angaben()), Angabenloesung.unveraendert);
      await halte(_angaben(), herkunftBewusst);
      expect(await loese(_angaben()), Angabenloesung.unveraendert);
      expect(await loese(_angaben(kinder: 2)), Angabenloesung.unveraendert);
      expect((await haushalte()).single.herkunft, herkunftBewusst);
    });
  });

  test('Angaben je Person kommen nach Jahr und Person sortiert', () async {
    await volleSteuerperson(2026, steuerPerson2);
    await volleSteuerperson(2025, steuerPerson2);
    await volleSteuerperson(2026, steuerPerson1);
    expect(
      [for (final p in await repo.beobachteSteuerpersonen().first) (p.steuerjahr, p.person)],
      [(2025, steuerPerson2), (2026, steuerPerson1), (2026, steuerPerson2)],
    );
  });

  test('das Steuerjahr folgt dem Planjahr, bis eines gewählt ist', () async {
    expect(await db.einstellung(Einstellung.steuerjahr), '');
    await repo.setzeSteuerjahr(2025);
    expect(await db.einstellung(Einstellung.steuerjahr), '2025');
    await repo.setzeSteuerjahr(null);
    expect(await db.einstellung(Einstellung.steuerjahr), '');
  });

  test('eine Datenbank der Version 7 bekommt die Tabellen und Einstellungen der Steuer',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v7.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    for (final tabelle in ['steuerbelege', 'steuerangaben', 'steuerjahre', 'rentenangaben']) {
      await alt.customStatement('DROP TABLE $tabelle');
    }
    await alt.customStatement(
      "DELETE FROM einstellungen WHERE schluessel IN "
      "('steuerjahr', 'anzahl_kinder', 'zusammenveranlagung', 'haushaltsform')",
    );
    await alt.customStatement('PRAGMA user_version = 7');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(neu.close);
    final neuesRepo = SteuerRepository(neu);
    expect(await neuesRepo.beobachteBelege().first, isEmpty);
    expect(await neuesRepo.beobachteAngaben().first, isEmpty);
    expect(await neuesRepo.beobachteSteuerjahre().first, isEmpty);
    expect(await neuesRepo.beobachteRentenangaben().first, isEmpty);
    expect(await neu.einstellung(Einstellung.steuerjahr), '');
    expect(await neu.einstellung(Einstellung.anzahlKinder), '0');
    expect(await neu.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungJa);
    expect(await neu.einstellung(Einstellung.haushaltsform), '');

    await neuesRepo.speichereBeleg(_beleg('Laptop', DateTime.utc(2026, 1, 15)));
    expect((await neuesRepo.beobachteBelege().first).single.beschreibung, 'Laptop');
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
    // Die Renten bringen die Spalten der Versorgungslücke schon mit.
    await neuesRepo.speichereRentenangaben(const RentenangabenCompanion(
      person: Value(steuerPerson1),
      wunscheinkommen: Value(2400),
    ));
    expect((await neuesRepo.beobachteRentenangaben().first).single.wunscheinkommen, 2400);
  });

  test('die Annahmen zur Versorgungslücke starten mit Vorgaben und lassen die Renten unberührt',
      () async {
    await repo.speichereRentenangaben(RentenangabenCompanion.insert(
      person: steuerPerson1,
      gesetzlicheRente: const Value(1950),
    ));
    var rente = (await repo.beobachteRentenangaben().first).single;
    expect(
      (rente.wunscheinkommen, rente.rentendauerJahre, rente.rendite, rente.angespart),
      (0, 25, 0.03, 0),
    );

    // Der Dialog zur Versorgungslücke nennt nur seine eigenen Spalten.
    await repo.speichereRentenangaben(const RentenangabenCompanion(
      person: Value(steuerPerson1),
      wunscheinkommen: Value(2400),
      rentendauerJahre: Value(30),
      rendite: Value(0.02),
      angespart: Value(18000),
    ));
    rente = (await repo.beobachteRentenangaben().first).single;
    expect(rente.gesetzlicheRente, 1950);
    expect(
      (rente.wunscheinkommen, rente.rentendauerJahre, rente.rendite, rente.angespart),
      (2400, 30, 0.02, 18000),
    );

    // Umgekehrt ändern die Renten die Annahmen nicht.
    await repo.speichereRentenangaben(const RentenangabenCompanion(
      person: Value(steuerPerson1),
      gesetzlicheRente: Value(2000),
    ));
    rente = (await repo.beobachteRentenangaben().first).single;
    expect(
      (rente.gesetzlicheRente, rente.wunscheinkommen, rente.rentendauerJahre),
      (2000, 2400, 30),
    );
  });

  test('eine Datenbank der Version 8 bekommt die Spalten der Versorgungslücke', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v8.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    // Die Tabelle, wie Version 8 sie angelegt hat – mit einer gespeicherten Rente.
    await alt.customStatement('DROP TABLE rentenangaben');
    await alt.customStatement(
      'CREATE TABLE rentenangaben ('
      'person TEXT NOT NULL, rentenbeginn TEXT NULL, '
      'gesetzliche_rente REAL NOT NULL DEFAULT 0, betriebsrente REAL NOT NULL DEFAULT 0, '
      'private_rente REAL NOT NULL DEFAULT 0, rentenfreibetrag REAL NULL, '
      'ertragsanteil REAL NOT NULL DEFAULT 0, PRIMARY KEY (person))',
    );
    await alt.customStatement(
      "INSERT INTO rentenangaben (person, rentenbeginn, gesetzliche_rente, rentenfreibetrag) "
      "VALUES ('Person 2', '2025-06-01', 1240, 2455)",
    );
    await alt.customStatement('PRAGMA user_version = 8');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(neu.close);
    final neuesRepo = SteuerRepository(neu);
    var rente = (await neuesRepo.beobachteRentenangaben().first).single;
    // Die gespeicherte Rente bleibt, die neuen Spalten haben ihre Vorgaben.
    expect(
      (rente.person, rente.rentenbeginn, rente.gesetzlicheRente, rente.rentenfreibetrag),
      (steuerPerson2, DateTime.utc(2025, 6, 1), 1240, 2455),
    );
    expect(
      (rente.wunscheinkommen, rente.rentendauerJahre, rente.rendite, rente.angespart),
      (0, 25, 0.03, 0),
    );

    await neuesRepo.speichereRentenangaben(const RentenangabenCompanion(
      person: Value(steuerPerson2),
      wunscheinkommen: Value(1300),
      rentendauerJahre: Value(22),
    ));
    rente = (await neuesRepo.beobachteRentenangaben().first).single;
    expect(
      (rente.gesetzlicheRente, rente.wunscheinkommen, rente.rentendauerJahre),
      (1240, 1300, 22),
    );
  });

  test('Rentenanpassungen gelten ab dem Monatsersten und kommen nach Datum sortiert', () async {
    expect(await repo.beobachteRentenanpassungen().first, isEmpty);

    Future<void> speichere(String person, DateTime ab, double rente, {DateTime? bisherAb}) =>
        repo.speichereRentenanpassung(
          person: person,
          gueltigAb: ab,
          gesetzlicheRente: rente,
          betriebsrente: 0,
          privateRente: 0,
          bisherAb: bisherAb,
        );
    await speichere(steuerPerson2, DateTime.utc(2027, 7, 1), 1320);
    await speichere(steuerPerson2, DateTime.utc(2026, 7, 15), 1280);
    await speichere(steuerPerson1, DateTime.utc(2026, 7, 1), 2000);

    var liste = await repo.beobachteRentenanpassungen().first;
    expect(
      [for (final a in liste) (a.person, a.gueltigAb, a.gesetzlicheRente)],
      [
        (steuerPerson1, DateTime.utc(2026, 7, 1), 2000),
        (steuerPerson2, DateTime.utc(2026, 7, 1), 1280),
        (steuerPerson2, DateTime.utc(2027, 7, 1), 1320),
      ],
    );

    // Derselbe Monat ersetzt die Anpassung, statt eine zweite anzulegen.
    await speichere(steuerPerson2, DateTime.utc(2026, 7, 1), 1286.38);
    // Ein geändertes Datum verschiebt sie.
    await speichere(
      steuerPerson2,
      DateTime.utc(2027, 8, 1),
      1320,
      bisherAb: DateTime.utc(2027, 7, 1),
    );
    liste = await repo.beobachteRentenanpassungen().first;
    expect(
      [
        for (final a in liste)
          if (a.person == steuerPerson2) (a.gueltigAb, a.gesetzlicheRente),
      ],
      [(DateTime.utc(2026, 7, 1), 1286.38), (DateTime.utc(2027, 8, 1), 1320)],
    );

    await repo.loescheRentenanpassung(steuerPerson2, DateTime.utc(2026, 7, 1));
    liste = await repo.beobachteRentenanpassungen().first;
    expect(liste.map((a) => a.person), [steuerPerson1, steuerPerson2]);
  });

  test('eine Datenbank der Version 13 bekommt die Rentenanpassungen und behält ihre Renten',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v13.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    await SteuerRepository(alt).speichereRentenangaben(const RentenangabenCompanion(
      person: Value(steuerPerson2),
      gesetzlicheRente: Value(1240),
    ));
    await alt.customStatement('DROP TABLE rentenanpassungen');
    await alt.customStatement('PRAGMA user_version = 13');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(neu.close);
    final neuesRepo = SteuerRepository(neu);
    expect(await neuesRepo.beobachteRentenanpassungen().first, isEmpty);
    expect((await neuesRepo.beobachteRentenangaben().first).single.gesetzlicheRente, 1240);
    await neuesRepo.speichereRentenanpassung(
      person: steuerPerson2,
      gueltigAb: DateTime.utc(2026, 7, 1),
      gesetzlicheRente: 1286.38,
      betriebsrente: 0,
      privateRente: 0,
    );
    expect((await neuesRepo.beobachteRentenanpassungen().first).single.gesetzlicheRente, 1286.38);
  });

  group('Beleg aus einer Buchung oder Zahlung', () {
    final januar = DateTime.utc(2027, 1, 4);

    Future<int> buchung({String typ = buchungstypAusgabe}) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: januar,
              beschreibung: 'Malerarbeiten Flur',
              kategorie: 'Wohnen',
              typ: typ,
              betrag: 480,
            ));

    Future<int> zahlung({String art = zahlungsartVertrag, bool? eingang}) =>
        db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: januar,
              zahlungsart: art,
              zuordnung: 'Hausreinigung',
              betrag: 85,
              zufluss: Value(eingang),
            ));

    /// Legt einen Beleg an der Prüfung vorbei an, wie ihn fremde Daten bringen.
    Future<int> vorhanden({
      DateTime? datum,
      String? herkunft,
      int? buchungId,
      int? zahlungId,
      int? steuerjahr,
    }) =>
        db.into(db.steuerbelege).insert(_beleg('Maler', datum ?? januar, betrag: 480).copyWith(
              herkunft: Value(herkunft),
              buchungId: Value(buchungId),
              zahlungId: Value(zahlungId),
              steuerjahr: Value(steuerjahr),
            ));

    Future<List<SteuerbelegZeile>> belege() =>
        (db.select(db.steuerbelege)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

    Future<SteuerbelegZeile> lies(int id) =>
        (db.select(db.steuerbelege)..where((b) => b.id.equals(id))).getSingle();

    /// Beide Vorgänge gegen dieselbe Quelle; der zweite mit dem Beleg [belegId].
    Map<String, Future<void> Function()> vorgaenge(int belegId, {int? buchungId, int? zahlungId}) =>
        {
          'anlegen': () => repo.belegAusQuelleAnlegen(_beleg('Neu', januar),
              buchungId: buchungId, zahlungId: zahlungId),
          'verbinden': () =>
              repo.belegVerbinden(belegId, buchungId: buchungId, zahlungId: zahlungId),
        };

    /// Beide Vorgänge werfen [fehler] mit [text] und schreiben nichts.
    Future<void> beideWerfen(
      Matcher fehler,
      String text, {
      required int belegId,
      int? buchungId,
      int? zahlungId,
    }) async {
      final vorher = await belege();
      final faelle = vorgaenge(belegId, buchungId: buchungId, zahlungId: zahlungId);
      for (final MapEntry(key: name, value: vorgang) in faelle.entries) {
        await expectLater(
          vorgang(),
          throwsA(allOf(fehler, predicate<Object>((f) => '$f' == text, 'mit dem Text „$text“'))),
          reason: name,
        );
        expect(await belege(), vorher, reason: name);
      }
    }

    test('Anlegen liefert die Nummer, nennt genau eine Quelle und rundet auf den Cent', () async {
      final b = await buchung();
      final z = await zahlung();

      final ausBuchung = await repo.belegAusQuelleAnlegen(
        _beleg('Malerarbeiten', januar, betrag: 479.996).copyWith(
          erstattung: const Value(1.234),
          // Verweis und Steuerjahr bestimmt allein der Vorgang.
          herkunft: const Value('nebenkosten'),
          zahlungId: Value(z),
          steuerjahr: const Value(2026),
        ),
        buchungId: b,
      );
      final ausZahlung =
          await repo.belegAusQuelleAnlegen(_beleg('Reinigung', januar), zahlungId: z);

      final eins = await lies(ausBuchung);
      expect((eins.herkunft, eins.buchungId, eins.zahlungId), ('buchung', b, null));
      expect((eins.beschreibung, eins.betrag, eins.erstattung), ('Malerarbeiten', 480, 1.23));
      // Bezahlt am 04.01.2027: Der Beleg zählt 2027.
      expect((eins.steuerjahr, eins.datum.year), (null, 2027));
      final zwei = await lies(ausZahlung);
      expect((zwei.herkunft, zwei.buchungId, zwei.zahlungId), ('zahlung', null, z));
      expect(await belege(), hasLength(2));
    });

    test('Verbinden schreibt nur Herkunft und Nummer', () async {
      final b = await buchung();
      final z = await zahlung();
      final dezember = await vorhanden(datum: DateTime.utc(2026, 12, 28));
      // Ein toter Verweis bindet den Beleg nicht und verschwindet dabei.
      final gewaehlt = await vorhanden(steuerjahr: 2026, herkunft: 'buchung', buchungId: 999);
      final [vorDezember, vorGewaehlt] = await belege();

      await repo.belegVerbinden(dezember, buchungId: b);
      await repo.belegVerbinden(gewaehlt, zahlungId: z);

      expect(await belege(), [
        vorDezember.copyWith(herkunft: const Value('buchung'), buchungId: Value(b)),
        vorGewaehlt.copyWith(
          herkunft: const Value('zahlung'),
          buchungId: const Value(null),
          zahlungId: Value(z),
        ),
      ]);
      expect((await lies(dezember)).datum, DateTime.utc(2026, 12, 28));
      expect((await lies(gewaehlt)).steuerjahr, 2026);
    });

    test('ohne Quelle oder mit zweien ist es ein ArgumentError, noch vor jedem Lesen', () async {
      final b = await buchung();
      final z = await zahlung();
      final id = await vorhanden();
      final vorher = await belege();
      final faelle = {
        ...vorgaenge(id),
        for (final e in vorgaenge(id, buchungId: b, zahlungId: z).entries) '${e.key} 2': e.value,
        // Auch wenn es weder Quelle noch Beleg gibt.
        for (final e in vorgaenge(999, buchungId: 999, zahlungId: 999).entries)
          '${e.key} 3': e.value,
      };
      expect(faelle, hasLength(6));
      for (final MapEntry(key: name, value: vorgang) in faelle.entries) {
        await expectLater(vorgang(), throwsArgumentError, reason: name);
      }
      expect(await belege(), vorher);
    });

    test('ein Betrag ohne endlichen Wert wird abgelehnt', () async {
      final b = await buchung();
      await expectLater(
        repo.belegAusQuelleAnlegen(_beleg('Maler', januar, betrag: double.nan), buchungId: b),
        throwsArgumentError,
      );
      expect(await belege(), isEmpty);
    });

    test('fehlt die Quelle, sagen das beide zuerst – auch wenn der Beleg ebenfalls fehlt',
        () async {
      // Ein alter Verweis auf dieselbe Nummer ändert daran nichts.
      await vorhanden(herkunft: 'buchung', buchungId: 999);
      await beideWerfen(isA<BelegquelleFehlt>().having((f) => f.zahlung, 'zahlung', false),
          'Die Buchung gibt es nicht mehr.',
          belegId: 888, buchungId: 999);
      await beideWerfen(isA<BelegquelleFehlt>().having((f) => f.zahlung, 'zahlung', true),
          'Die Zahlung gibt es nicht mehr.',
          belegId: 888, zahlungId: 999);
    });

    test('ungeeignet ist jede Buchung außer einer Ausgabe; das geht vor „schon vorhanden“',
        () async {
      for (final typ in [
        buchungstypEinnahme,
        buchungstypErstattung,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang,
        'Sonderbuchung',
      ]) {
        final b = await buchung(typ: typ);
        await vorhanden(herkunft: 'buchung', buchungId: b);
        await beideWerfen(isA<BelegquelleUngeeignet>().having((f) => f.zahlung, 'zahlung', false),
            'Die Buchung ist keine Ausgabe mehr.',
            belegId: 888, buchungId: b);
      }
    });

    test('ungeeignet sind Eingänge und Zahlungen, die zu keinem Vertrag gehören', () async {
      Matcher ungeeignet({required bool ohneVertrag}) => isA<BelegquelleUngeeignet>()
          .having((f) => f.zahlung, 'zahlung', true)
          .having((f) => f.ohneVertrag, 'ohneVertrag', ohneVertrag);
      final eingang = await zahlung(eingang: true);
      await vorhanden(herkunft: 'zahlung', zahlungId: eingang);
      await beideWerfen(ungeeignet(ohneVertrag: false),
          'Die Zahlung ist jetzt ein Eingang aufs Konto.',
          belegId: 888, zahlungId: eingang);
      for (final z in [
        await zahlung(art: zahlungsartKreditrate),
        await zahlung(art: zahlungsartSondertilgung),
        await zahlung(art: 'Überweisung'),
        // Gehört die Zahlung zu keinem Vertrag, geht das dem Eingang vor.
        await zahlung(art: zahlungsartKreditrate, eingang: true),
      ]) {
        await vorhanden(herkunft: 'zahlung', zahlungId: z);
        await beideWerfen(ungeeignet(ohneVertrag: true),
            'Die Zahlung gehört nicht mehr zu einem Vertrag.',
            belegId: 888, zahlungId: z);
      }
      expect(const BelegquelleUngeeignet(zahlung: false, ohneVertrag: true).toString(),
          'Die Buchung ist keine Ausgabe mehr.');
      // Ausdrücklich kein Eingang ist wie leer.
      await repo.belegAusQuelleAnlegen(_beleg('Reinigung', januar),
          zahlungId: await zahlung(eingang: false));
    });

    test('schon vorhanden geht vor einem fehlenden Beleg', () async {
      final b = await buchung();
      final z = await zahlung();
      await repo.belegAusQuelleAnlegen(_beleg('Maler', januar), buchungId: b);
      // Maßgeblich ist der Verweis, nicht der Text der Herkunft.
      await vorhanden(zahlungId: z);

      await beideWerfen(isA<BelegSchonVorhanden>().having((f) => f.zahlung, 'zahlung', false),
          'Zu dieser Buchung gibt es schon einen Steuerbeleg.',
          belegId: 888, buchungId: b);
      await beideWerfen(isA<BelegSchonVorhanden>().having((f) => f.zahlung, 'zahlung', true),
          'Zu dieser Zahlung gibt es schon einen Steuerbeleg.',
          belegId: 888, zahlungId: z);
    });

    test('nennt ein Beleg Buchung und Zahlung, gehört er zur Buchung, solange sie zählt',
        () async {
      final b = await buchung();
      final z = await zahlung();
      await vorhanden(herkunft: 'buchung', buchungId: b, zahlungId: z);
      await expectLater(repo.belegAusQuelleAnlegen(_beleg('Neu', januar), buchungId: b),
          throwsA(isA<BelegSchonVorhanden>()));
      await repo.belegAusQuelleAnlegen(_beleg('Reinigung', januar), zahlungId: z);

      // Ist die Buchung eine Umbuchung geworden, gehört er zur Zahlung.
      final umbuchung = await buchung(typ: buchungstypUmbuchungAbgang);
      final andere = await zahlung();
      await vorhanden(herkunft: 'buchung', buchungId: umbuchung, zahlungId: andere);
      await expectLater(repo.belegAusQuelleAnlegen(_beleg('Neu', januar), zahlungId: andere),
          throwsA(isA<BelegSchonVorhanden>()));
    });

    test('Verbinden: Der Beleg fehlt, gehört schon woanders hin oder zur Abrechnung', () async {
      final b = await buchung();
      final andereBuchung = await buchung(typ: buchungstypErstattung);
      final andereZahlung = await zahlung(eingang: true);
      final vergeben = [
        await vorhanden(herkunft: 'buchung', buchungId: andereBuchung),
        await vorhanden(herkunft: 'zahlung', zahlungId: andereZahlung),
        await vorhanden(herkunft: 'nebenkosten'),
      ];
      // Eine Nummer an einem Beleg der Abrechnung ist keine Verbindung: Die
      // Buchung hat damit noch keinen Beleg.
      vergeben.add(await vorhanden(herkunft: 'nebenkosten', buchungId: b));
      final vorher = await belege();

      await expectLater(
        repo.belegVerbinden(888, buchungId: b),
        throwsA(isA<BelegFehlt>()
            .having((f) => '$f', 'Text', 'Diesen Beleg gibt es nicht mehr.')),
      );
      for (final id in vergeben) {
        await expectLater(
          repo.belegVerbinden(id, buchungId: b),
          throwsA(isA<BelegAnderweitigVerbunden>().having(
              (f) => '$f', 'Text', 'Der Beleg gehört schon zu einer anderen Zahlung.')),
          reason: '$id',
        );
      }
      expect(await belege(), vorher);
    });

    test('ein Verweis ins Leere bindet den Beleg nicht', () async {
      final b = await buchung();
      final umbuchung = await buchung(typ: buchungstypUmbuchungZugang);
      final rate = await zahlung(art: zahlungsartKreditrate);
      for (final id in [
        await vorhanden(herkunft: 'buchung', buchungId: umbuchung),
        await vorhanden(herkunft: 'zahlung', zahlungId: rate),
        await vorhanden(herkunft: 'zahlung', zahlungId: 999),
      ]) {
        await repo.belegVerbinden(id, buchungId: b);
        final beleg = await lies(id);
        expect((beleg.herkunft, beleg.buchungId, beleg.zahlungId), ('buchung', b, null));
        await repo.loescheBeleg(id);
      }
    });

    test('zwei gleichzeitige Aufrufe ergeben einen Beleg und einmal „schon vorhanden“', () async {
      Future<Object?> fehlerVon(Future<void> vorgang) =>
          vorgang.then<Object?>((_) => null, onError: (Object f) => f);

      final b = await buchung();
      final anlegen = await Future.wait([
        for (var i = 0; i < 2; i++)
          fehlerVon(repo.belegAusQuelleAnlegen(_beleg('Maler', januar), buchungId: b)),
      ]);
      expect(anlegen, unorderedEquals([null, isA<BelegSchonVorhanden>()]));
      expect(await belege(), hasLength(1));

      final z = await zahlung();
      final frei = [await vorhanden(), await vorhanden()];
      final verbinden = await Future.wait(
          [for (final id in frei) fehlerVon(repo.belegVerbinden(id, zahlungId: z))]);
      expect(verbinden, unorderedEquals([null, isA<BelegSchonVorhanden>()]));
      expect((await belege()).where((x) => x.zahlungId == z), hasLength(1));
    });

    test('Bearbeiten lässt die Verbindung stehen', () async {
      final b = await buchung();
      final id = await repo.belegAusQuelleAnlegen(_beleg('Maler', januar), buchungId: b);

      await repo.speichereBeleg(_beleg('Maler Flur', januar, betrag: 300), id: id);

      final beleg = await lies(id);
      expect((beleg.beschreibung, beleg.herkunft, beleg.buchungId), ('Maler Flur', 'buchung', b));
    });
  });
}
