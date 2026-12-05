import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:flutter_test/flutter_test.dart';

SteuerbelegeCompanion _beleg(String beschreibung, DateTime datum, {double betrag = 100}) =>
    SteuerbelegeCompanion.insert(
      datum: datum,
      beschreibung: beschreibung,
      steuerkategorie: 'Arbeitsmittel',
      betrag: betrag,
    );

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late SteuerRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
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

  test('Lohnangaben gibt es einmal je Steuerjahr und Person', () async {
    SteuerangabenCompanion angaben(int jahr, String person, double brutto) =>
        SteuerangabenCompanion.insert(
          steuerjahr: jahr,
          person: person,
          bruttolohn: Value(brutto),
        );

    await repo.speichereAngaben(angaben(2026, steuerPerson1, 58000));
    await repo.speichereAngaben(angaben(2026, steuerPerson2, 25800));
    await repo.speichereAngaben(angaben(2025, steuerPerson1, 56000));
    // Erneutes Speichern ersetzt die Zeile.
    await repo.speichereAngaben(SteuerangabenCompanion.insert(
      steuerjahr: 2026,
      person: steuerPerson1,
      bruttolohn: const Value(59000),
      entfernungKm: const Value(24),
      arbeitstage: const Value(140),
    ));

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

  test('der Haushalt speichert Veranlagung und Kinder für alle Jahre, Kapitalerträge je Jahr',
      () async {
    expect(await db.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungJa);
    expect(await db.einstellung(Einstellung.anzahlKinder), '0');
    expect(await repo.beobachteSteuerjahre().first, isEmpty);

    await repo.speichereHaushalt(
      steuerjahr: 2026,
      zusammenveranlagung: false,
      kinder: 2,
      kapitalertraege: 2400,
      kapitalertragsteuer: 100,
    );
    await repo.speichereHaushalt(
      steuerjahr: 2025,
      zusammenveranlagung: true,
      kinder: 1,
      kapitalertraege: null,
      kapitalertragsteuer: 0,
    );

    expect(await db.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungJa);
    expect(await db.einstellung(Einstellung.anzahlKinder), '1');
    final jahre = await repo.beobachteSteuerjahre().first;
    final j2026 = jahre.singleWhere((j) => j.steuerjahr == 2026);
    final j2025 = jahre.singleWhere((j) => j.steuerjahr == 2025);
    expect((j2026.kapitalertraege, j2026.kapitalertragsteuer), (2400, 100));
    // Ohne eigenen Wert zählen die Einnahmen der Kategorie „Kapitalerträge“.
    expect((j2025.kapitalertraege, j2025.kapitalertragsteuer), (null, 0));

    await repo.speichereHaushalt(
      steuerjahr: 2026,
      zusammenveranlagung: false,
      kinder: 1,
      kapitalertraege: null,
      kapitalertragsteuer: 0,
    );
    expect(await db.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungNein);
    expect(await repo.beobachteSteuerjahre().first, hasLength(2));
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

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    for (final tabelle in ['steuerbelege', 'steuerangaben', 'steuerjahre', 'rentenangaben']) {
      await alt.customStatement('DROP TABLE $tabelle');
    }
    await alt.customStatement(
      "DELETE FROM einstellungen WHERE schluessel IN "
      "('steuerjahr', 'anzahl_kinder', 'zusammenveranlagung')",
    );
    await alt.customStatement('PRAGMA user_version = 7');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = SteuerRepository(neu);
    expect(await neuesRepo.beobachteBelege().first, isEmpty);
    expect(await neuesRepo.beobachteAngaben().first, isEmpty);
    expect(await neuesRepo.beobachteSteuerjahre().first, isEmpty);
    expect(await neuesRepo.beobachteRentenangaben().first, isEmpty);
    expect(await neu.einstellung(Einstellung.steuerjahr), '');
    expect(await neu.einstellung(Einstellung.anzahlKinder), '0');
    expect(await neu.einstellung(Einstellung.zusammenveranlagung), zusammenveranlagungJa);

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

    final alt = AppDatenbank(NativeDatabase(datei));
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

    final neu = AppDatenbank(NativeDatabase(datei));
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

    final alt = AppDatenbank(NativeDatabase(datei));
    await SteuerRepository(alt).speichereRentenangaben(const RentenangabenCompanion(
      person: Value(steuerPerson2),
      gesetzlicheRente: Value(1240),
    ));
    await alt.customStatement('DROP TABLE rentenanpassungen');
    await alt.customStatement('PRAGMA user_version = 13');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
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
}
