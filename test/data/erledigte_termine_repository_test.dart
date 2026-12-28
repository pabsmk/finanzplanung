import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/termine_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';
import 'steuererwartung_daten.dart';

void main() {
  late AppDatenbank db;
  late ErledigteTermineRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ErledigteTermineRepository(db);
  });
  tearDown(() => db.close());

  Terminschluessel schluessel(Terminart art, {String kennung = '', String anlass = ''}) =>
      (art: art, kennung: kennung, anlass: anlass);

  Future<int> hake(
    Terminschluessel s, {
    DateTime? am,
    String notiz = '',
    String bezeichnung = 'Rauchmelder prüfen',
    String bereich = 'Wohnen',
  }) =>
      repo.abhaken(
        schluessel: s,
        erledigtAm: am ?? DateTime.utc(2026, 12, 3),
        notiz: notiz,
        bezeichnung: bezeichnung,
        bereich: bereich,
      );

  Future<List<ErledigterTerminZeile>> alle() => repo.beobachte().first;

  Future<List<Map<String, Object?>>> roh() async => [
        for (final z in await db.customSelect('SELECT * FROM erledigte_termine ORDER BY id').get())
          z.data,
      ];

  Future<int> vertrag(String name, {int verlaengerungMonate = 12}) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: 'Energie',
            betrag: 95,
            intervall: 'monatlich',
            beginn: Value(DateTime.utc(2025, 6, 1)),
            mindestlaufzeitMonate: const Value(24),
            verlaengerungMonate: Value(verlaengerungMonate),
            kuendigungsfristMonate: const Value(1),
          ));

  Future<DateTime?> geprueftBis(int id) async =>
      (await (db.select(db.vertraege)..where((v) => v.id.equals(id))).getSingle())
          .fristGeprueftBis;

  final ende = DateTime.utc(2027, 5, 31);

  test('in einer neuen Datenbank ist der Verlauf leer', () async {
    expect(await alle(), isEmpty);
  });

  test('der zuletzt erledigte zuerst, am selben Tag der zuletzt angelegte zuerst', () async {
    final a = await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'),
        am: DateTime.utc(2026, 3, 2));
    final b = await hake(schluessel(Terminart.eigener, kennung: '2', anlass: '2026-05-01'),
        am: DateTime.utc(2026, 11, 20));
    final c = await hake(schluessel(Terminart.endeZinsbindung, anlass: '2027-04-30'),
        am: DateTime.utc(2026, 7, 20));
    final d = await hake(schluessel(Terminart.eigener, kennung: '3', anlass: '2026-04-01'),
        am: DateTime.utc(2026, 7, 20));

    expect([for (final e in await alle()) e.id], [b, d, c, a]);
  });

  test('ein zweiter Haken mit demselben Schlüssel ersetzt den ersten und behält die Nummer',
      () async {
    final s = schluessel(Terminart.eigener, kennung: '7', anlass: '2026-03-01');
    final erste = await hake(s, notiz: 'erst', am: DateTime.utc(2026, 3, 2));

    final zweite = await hake(
      s,
      notiz: 'alle vier geprüft',
      am: DateTime.utc(2026, 3, 5),
      bezeichnung: 'Rauchmelder im Haus prüfen',
      bereich: 'Haus',
    );

    expect(zweite, erste);
    final e = (await alle()).single;
    expect(
      (e.id, e.erledigtAm, e.notiz, e.bezeichnung, e.bereich),
      (erste, DateTime.utc(2026, 3, 5), 'alle vier geprüft', 'Rauchmelder im Haus prüfen', 'Haus'),
    );
  });

  test('ein doppelter Klick auf den Haken legt nur einen Eintrag an', () async {
    final s = schluessel(Terminart.eigener, kennung: '7', anlass: '2026-03-01');

    final ids = await Future.wait([
      hake(s, am: DateTime.utc(2026, 12, 3)),
      hake(s, am: DateTime.utc(2026, 12, 4)),
    ]);

    expect(ids[1], ids[0]);
    expect(await roh(), hasLength(1));
  });

  test('gleiche Art und Kennung mit anderem Anlass sind zwei Einträge', () async {
    await hake(schluessel(Terminart.eigener, kennung: '7', anlass: '2026-03-01'));
    await hake(schluessel(Terminart.eigener, kennung: '7', anlass: '2027-03-01'));
    await hake(schluessel(Terminart.eigener, kennung: '8', anlass: '2027-03-01'));
    expect(await alle(), hasLength(3));
  });

  test('finde liefert den Eintrag zum Schlüssel oder null', () async {
    final s = schluessel(Terminart.preisgarantie, kennung: '4', anlass: '2027-01-31');
    final id = await hake(s, notiz: 'Tarif verglichen');

    final gefunden = await repo.finde(s);
    expect((gefunden?.id, gefunden?.notiz), (id, 'Tarif verglichen'));
    expect(await repo.finde(schluessel(Terminart.preisgarantie, kennung: '4')), isNull);
    expect(
      await repo.finde(schluessel(Terminart.sonderkuendigungZaehler, kennung: '4',
          anlass: '2027-01-31')),
      isNull,
    );
  });

  for (final anlass in ['2027-3-1', 'morgen', '2027-02-30', '2027-13-45', '2027-03-01 ']) {
    test('der Anlass „$anlass“ wird abgelehnt, und nichts wird geschrieben', () async {
      expect(ErledigteTermineRepository.anlassGueltig(anlass), isFalse);
      await expectLater(
        hake(schluessel(Terminart.eigener, kennung: '1', anlass: anlass)),
        throwsArgumentError,
      );
      await expectLater(
        repo.zuruecknehmenSchluessel(schluessel(Terminart.eigener, kennung: '1', anlass: anlass)),
        throwsArgumentError,
      );
      expect(await roh(), isEmpty);
    });
  }

  test('einen einmaligen Posten hakt man am Posten ab: abhaken wirft und schreibt nichts',
      () async {
    final s = schluessel(Terminart.abrechnung, kennung: '7', anlass: '2026-11-14');

    await expectLater(
      hake(s, bezeichnung: 'Abrechnung: Nebenkostenabrechnung', bereich: 'Abrechnungen'),
      throwsA(isA<ArgumentError>()
          .having((e) => e.name, 'name', 'schluessel')
          .having((e) => e.invalidValue, 'invalidValue', 'abrechnung')),
    );
    expect(await roh(), isEmpty);
    expect(await repo.finde(s), isNull);

    // Andere Arten hakt es weiter ab.
    await hake(schluessel(Terminart.eigener, kennung: '7', anlass: '2026-11-14'));
    expect([for (final e in await alle()) e.art], ['eigener']);
  });

  test('die Steuererklärung hakt man an der Erklärung ab: Jeder Weg lehnt den früheren Haken ab, '
      'zu lesen bleibt er', () async {
    final alt = schluessel(Terminart.steuererklaerung, kennung: '2025');
    // Gesetzt hat ihn eine frühere Version.
    final id = await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
          art: 'steuererklaerung',
          kennung: const Value('2025'),
          erledigtAm: DateTime.utc(2026, 7, 20),
          notiz: const Value('per ELSTER'),
          bezeichnung: 'Steuererklärung 2025 (Pflichtabgabe)',
          bereich: 'Steuer',
        ));
    final vorher = await roh();

    final abgelehnt = throwsA(isA<ArgumentError>()
        .having((e) => e.invalidValue, 'invalidValue', 'steuererklaerung')
        .having((e) => e.message, 'message', 'Die Steuererklärung hakt man an der Erklärung ab'));
    await expectLater(hake(alt), abgelehnt);
    await expectLater(
        hake(schluessel(Terminart.steuererklaerung, kennung: '2026/1')), abgelehnt);
    await expectLater(
        repo.aendern(id, erledigtAm: DateTime.utc(2026, 8, 1), notiz: 'neu'), abgelehnt);
    await expectLater(repo.zuruecknehmen(id), abgelehnt);
    await expectLater(repo.zuruecknehmenSchluessel(alt), abgelehnt);

    expect(await roh(), vorher);
    expect((await repo.finde(alt))?.bezeichnung, 'Steuererklärung 2025 (Pflichtabgabe)');
    // Die beiden Termine nach dem Bescheid hakt es ab wie jeden anderen.
    for (final art in [Terminart.bescheidPruefen, Terminart.steuernachzahlung]) {
      final s = schluessel(art, kennung: '2026/1', anlass: '2027-05-05');
      await hake(s);
      expect(await repo.zuruecknehmenSchluessel(s), isNotNull, reason: art.name);
    }
  });

  test('eine Vorauszahlung hakt man an der Rate ab: abhaken und zurücknehmen über den Schlüssel '
      'werfen und schreiben nichts', () async {
    final rate = schluessel(Terminart.steuervorauszahlung, kennung: '12');
    final abgelehnt = throwsA(isA<ArgumentError>()
        .having((e) => e.name, 'name', 'schluessel')
        .having((e) => e.invalidValue, 'invalidValue', 'steuervorauszahlung')
        .having((e) => e.message, 'message', 'Eine Vorauszahlung hakt man an der Rate ab'));

    await expectLater(
        hake(rate, bezeichnung: 'Steuervorauszahlung 2027', bereich: 'Steuer'), abgelehnt);
    expect(await roh(), isEmpty);

    // Einen Eintrag dieser Art schreibt die App nie; einer von anderswo lässt
    // sich über seine Nummer ändern und entfernen, nicht über den Schlüssel.
    final id = await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
          art: 'steuervorauszahlung',
          kennung: const Value('12'),
          erledigtAm: DateTime.utc(2027, 3, 10),
          bezeichnung: 'Steuervorauszahlung 2027',
          bereich: 'Steuer',
        ));
    final vorher = await roh();
    await expectLater(hake(rate), abgelehnt);
    await expectLater(repo.zuruecknehmenSchluessel(rate), abgelehnt);
    expect(await roh(), vorher);

    await repo.aendern(id, erledigtAm: DateTime.utc(2027, 3, 11), notiz: 'überwiesen');
    final geaendert = (await alle()).single;
    expect((geaendert.erledigtAm, geaendert.notiz), (DateTime.utc(2027, 3, 11), 'überwiesen'));
    expect((await repo.zuruecknehmen(id))?.kennung, '12');
    expect(await roh(), isEmpty);
  });

  test('ein Weiterantrag wird abgehakt, geändert und zurückgenommen wie jeder andere Termin',
      () async {
    final antrag = schluessel(Terminart.weiterantrag, kennung: '3', anlass: '2027-06-30');
    final id = await hake(
      antrag,
      am: DateTime.utc(2027, 5, 3),
      bezeichnung: 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027',
      bereich: 'Zuschüsse',
    );
    final zeile = (await alle()).single;
    expect((zeile.art, zeile.kennung, zeile.anlass, zeile.bereich),
        ('weiterantrag', '3', '2027-06-30', 'Zuschüsse'));

    await repo.aendern(id, erledigtAm: DateTime.utc(2027, 5, 4), notiz: 'per Post');
    expect((await repo.finde(antrag))?.notiz, 'per Post');
    // Ein anderes Ende ist ein anderer Termin.
    expect(
      await repo.zuruecknehmenSchluessel(
          schluessel(Terminart.weiterantrag, kennung: '3', anlass: '2027-07-31')),
      isNull,
    );
    expect((await repo.zuruecknehmenSchluessel(antrag))?.id, id);
    expect(await roh(), isEmpty);
  });

  test('ein früherer Haken, dessen Kennung kein Jahr nennt, gehört zu keiner Erklärung: Er lässt '
      'sich ändern und entfernen', () async {
    Future<int> alt(String kennung, String anlass) =>
        db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
              art: 'steuererklaerung',
              kennung: Value(kennung),
              anlass: Value(anlass),
              erledigtAm: DateTime.utc(2026, 7, 20),
              bezeichnung: 'Steuererklärung 2025 (Pflichtabgabe)',
              bereich: 'Steuer',
            ));
    for (final (kennung, anlass) in [
      ('neu', ''),
      ('', ''),
      ('2025/1', ''),
      ('2025', '2025-01-01'),
    ]) {
      final id = await alt(kennung, anlass);
      await repo.aendern(id, erledigtAm: DateTime.utc(2026, 8, 1), notiz: 'Az. 1');
      expect((await alle()).single.notiz, 'Az. 1', reason: '$kennung $anlass');
      expect((await repo.zuruecknehmen(id))?.kennung, kennung);
      expect(await alle(), isEmpty, reason: '$kennung $anlass');
    }
  });

  test('ein leerer Anlass und der 29. Februar eines Schaltjahrs gelten', () async {
    expect(ErledigteTermineRepository.anlassGueltig(''), isTrue);
    expect(ErledigteTermineRepository.anlassGueltig('2028-02-29'), isTrue);
    expect(ErledigteTermineRepository.anlassGueltig('2027-02-29'), isFalse);
    await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2028-02-29'));
    expect((await alle()).single.anlass, '2028-02-29');
  });

  test('die Notiz wird ohne Leerraum am Rand gespeichert, ohne Notiz steht leer', () async {
    await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'),
        notiz: '  geprüft  ');
    await repo.abhaken(
      schluessel: schluessel(Terminart.endeZinsbindung, anlass: '2027-04-30'),
      erledigtAm: DateTime.utc(2026, 7, 20),
      bezeichnung: 'Ende Zinsbindung Baufinanzierung',
      bereich: 'Baufinanzierung',
    );
    expect([for (final z in await roh()) z['notiz']], ['geprüft', '']);
  });

  test('erledigt am wird als Tag ohne Uhrzeit gespeichert, die Art mit ihrem Namen', () async {
    await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-12-01'),
        am: DateTime(2026, 12, 20, 15, 30));
    final z = (await roh()).single;
    expect((z['art'], z['kennung'], z['anlass'], z['erledigt_am']),
        (Terminart.eigener.name, '1', '2026-12-01', '2026-12-20'));
  });

  test('aendern ändert nur Datum und Notiz; einen fehlenden Eintrag meldet es', () async {
    final id = await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'),
        notiz: 'erst');

    await repo.aendern(id, erledigtAm: DateTime(2026, 12, 4, 23, 59), notiz: '  danach  ');

    final e = (await alle()).single;
    expect((e.id, e.erledigtAm, e.notiz, e.bezeichnung, e.bereich, e.anlass),
        (id, DateTime.utc(2026, 12, 4), 'danach', 'Rauchmelder prüfen', 'Wohnen', '2026-03-01'));
    await expectLater(
      repo.aendern(9999, erledigtAm: DateTime.utc(2026, 12, 4), notiz: ''),
      throwsStateError,
    );
  });

  test('zuruecknehmen löscht genau die eine Zeile und gibt sie zurück', () async {
    final id = await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'),
        notiz: 'alle vier geprüft');
    await hake(schluessel(Terminart.eigener, kennung: '2', anlass: '2026-03-01'));
    final vorher = (await alle()).firstWhere((e) => e.id == id);

    final weg = await repo.zuruecknehmen(id);

    expect(weg, vorher);
    expect([for (final e in await alle()) e.kennung], ['2']);
  });

  test('eine unbekannte Nummer liefert null und ändert nichts', () async {
    await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'));
    expect(await repo.zuruecknehmen(9999), isNull);
    expect(await alle(), hasLength(1));
  });

  test('zuruecknehmenSchluessel löscht den Eintrag zum Schlüssel', () async {
    final s = schluessel(Terminart.eigener, kennung: '3', anlass: '2026-03-01');
    final id = await hake(s);
    await hake(schluessel(Terminart.eigener, kennung: '3', anlass: '2027-03-01'));

    final weg = await repo.zuruecknehmenSchluessel(s);

    expect(weg?.id, id);
    expect([for (final e in await alle()) e.anlass], ['2027-03-01']);
    expect(await repo.zuruecknehmenSchluessel(s), isNull);
  });

  test('ein Haken an einem eigenen Termin bleibt nach dessen Löschen stehen und lässt sich '
      'zurücknehmen', () async {
    final termine = TermineRepository(db);
    await termine.speichern(TermineRepository.eintrag(
      datum: DateTime.utc(2026, 3, 1),
      termin: 'Rauchmelder prüfen',
      bereich: 'Wohnen',
      wiederholenMonate: 12,
    ));
    final termin = (await termine.beobachteTermine().first).single;
    final id = await hake(schluessel(Terminart.eigener, kennung: '${termin.id}',
        anlass: '2026-03-01'));

    await termine.loeschen(termin.id);

    expect((await alle()).single.id, id);
    expect((await repo.zuruecknehmen(id))?.id, id);
    expect(await alle(), isEmpty);
  });

  test('ein Haken an einem Vertrag bleibt nach dessen Löschen stehen', () async {
    final id = await vertrag('Strom');
    await hake(schluessel(Terminart.sonderkuendigungVertrag, kennung: '$id',
        anlass: '2027-01-01'));
    final zeile = await (db.select(db.vertraege)..where((v) => v.id.equals(id))).getSingle();

    await VertraegeRepository(db).loeschen(zeile);

    expect((await alle()).single.kennung, '$id');
  });

  // Haken bleiben nach dem Löschen ihrer Quelle stehen. Dass sie nie still an
  // einer neu angelegten Quelle hängen, liegt nur daran, dass deren Tabellen
  // eine gelöschte Nummer nie wieder vergeben.
  group('ein stehen gebliebener Haken trifft nie eine neu angelegte Quelle', () {
    Future<void> vergibtNummernNurEinmal(List<String> tabellen) async {
      final aufbau = {
        for (final z in await db
            .customSelect("SELECT name, sql FROM sqlite_master WHERE type = 'table'")
            .get())
          z.read<String>('name'): z.read<String>('sql'),
      };
      for (final t in tabellen) {
        expect(aufbau[t], contains('AUTOINCREMENT'), reason: t);
      }
    }

    test('jede Tabelle, auf deren Nummer ein Haken zeigt, vergibt Nummern nur einmal',
        () => vergibtNummernNurEinmal(const [
              'vertraege',
              'kredite',
              'abrechnungen',
              'zaehler',
              'sparziele',
              'termine',
              'einnahmen',
              'ausgaben',
              'steuervorauszahlungen',
              'bewilligungen',
            ]));

    // Dasselbe gilt für Verweise an Steuererklärungen, Steuerbelegen,
    // Vorauszahlungen und Bewilligungen: Bleibt einer stehen, zeigt er ins
    // Leere und nie auf einen neuen Eintrag.
    test('jede Tabelle, auf deren Nummer ein Verweis ohne Fremdschlüssel zeigt, vergibt Nummern '
        'nur einmal',
        () => vergibtNummernNurEinmal(
            const ['abrechnungen', 'buchungen', 'zahlungen', 'einnahmen', 'ausgaben']));

    Future<void> pruefe({
      required Terminart art,
      required Future<int> Function(String name) anlegen,
      required Future<void> Function(int id) loeschen,
    }) async {
      final alt = await anlegen('Erster');
      final s = schluessel(art, kennung: '$alt', anlass: '2027-03-01');
      await hake(s);

      // Die gelöschte ist die höchste Nummer – ohne Schutz käme sie wieder.
      await loeschen(alt);
      final neu = await anlegen('Zweiter');

      expect(neu, isNot(alt));
      expect(await repo.finde(schluessel(art, kennung: '$neu', anlass: '2027-03-01')), isNull);
      expect((await repo.finde(s))?.kennung, '$alt');
    }

    test('eigener Termin', () async {
      final termine = TermineRepository(db);
      await pruefe(
        art: Terminart.eigener,
        anlegen: (name) async {
          await termine.speichern(TermineRepository.eintrag(
            datum: DateTime.utc(2027, 3, 1),
            termin: name,
            bereich: 'Wohnen',
          ));
          return (await termine.beobachteTermine().first).single.id;
        },
        loeschen: termine.loeschen,
      );
    });

    test('Vertrag', () async {
      await pruefe(
        art: Terminart.sonderkuendigungVertrag,
        anlegen: vertrag,
        loeschen: (id) async => VertraegeRepository(db).loeschen(
            await (db.select(db.vertraege)..where((v) => v.id.equals(id))).getSingle()),
      );
    });

    test('Zähler', () async {
      final zaehler = ZaehlerRepository(db);
      await pruefe(
        art: Terminart.zaehlerablesung,
        anlegen: (name) async => zaehler.speichereZaehler(ZaehlerCompanion.insert(
          name: name,
          medium: 'Strom',
          objektId: Value(await ersteWohnung(db)),
        )),
        loeschen: zaehler.loescheZaehler,
      );
    });
  });

  group('Kündigungsfrist und „Frist geprüft“ am Vertrag', () {
    test('fristGeprueftAbhaken setzt beides und liefert die Nummer', () async {
      final v = await vertrag('Strom');

      final id = await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        notiz: ' Tarif geprüft, bleibt ',
        bezeichnung: 'Kündigungsfrist: Strom',
      );

      expect(await geprueftBis(v), ende);
      final e = (await alle()).single;
      expect(
        (e.id, e.art, e.kennung, e.anlass, e.erledigtAm, e.notiz, e.bezeichnung, e.bereich),
        (
          id,
          'kuendigungsfrist',
          '$v',
          '2027-05-31',
          DateTime.utc(2026, 12, 3),
          'Tarif geprüft, bleibt',
          'Kündigungsfrist: Strom',
          'Verträge',
        ),
      );
    });

    test('auch ohne Verlängerung', () async {
      final v = await vertrag('Zeitschrift', verlaengerungMonate: 0);
      await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Zeitschrift',
      );
      expect(await geprueftBis(v), ende);
      expect((await alle()).single.notiz, '');
    });

    test('ein früherer gewöhnlicher Haken desselben Endes wird ersetzt und behält die Nummer',
        () async {
      final v = await vertrag('Strom');
      final erste = await hake(
        schluessel(Terminart.kuendigungsfrist, kennung: '$v', anlass: '2027-05-31'),
        bezeichnung: 'Kündigungsfrist: Strom',
        bereich: 'Verträge',
      );

      final zweite = await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 4),
        notiz: 'bleibt',
        bezeichnung: 'Kündigungsfrist: Strom',
      );

      expect(zweite, erste);
      final e = (await alle()).single;
      expect((e.erledigtAm, e.notiz), (DateTime.utc(2026, 12, 4), 'bleibt'));
    });

    test('ohne den Vertrag schreibt fristGeprueftAbhaken nichts', () async {
      await expectLater(
        repo.fristGeprueftAbhaken(
          vertragId: 9999,
          kuendbaresEnde: ende,
          erledigtAm: DateTime.utc(2026, 12, 3),
          bezeichnung: 'Kündigungsfrist: Strom',
        ),
        throwsStateError,
      );
      expect(await alle(), isEmpty);
    });

    test('scheitert der Haken, bleibt auch der Vertrag ungeprüft', () async {
      final v = await vertrag('Strom');
      await db.customStatement('CREATE TRIGGER stoerung BEFORE INSERT ON erledigte_termine '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.fristGeprueftAbhaken(
          vertragId: v,
          kuendbaresEnde: ende,
          erledigtAm: DateTime.utc(2026, 12, 3),
          bezeichnung: 'Kündigungsfrist: Strom',
        ),
        throwsA(anything),
      );

      expect(await geprueftBis(v), isNull);
      expect(await alle(), isEmpty);
    });

    test('zuruecknehmen leert die Prüfung, wenn sie zum Haken passt', () async {
      final v = await vertrag('Strom');
      final id = await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Strom',
      );

      final weg = await repo.zuruecknehmen(id);

      expect(weg?.anlass, '2027-05-31');
      expect(await geprueftBis(v), isNull);
      expect(await alle(), isEmpty);
    });

    test('zuruecknehmenSchluessel leert die Prüfung ebenso', () async {
      final v = await vertrag('Strom');
      await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Strom',
      );

      await repo.zuruecknehmenSchluessel(
          schluessel(Terminart.kuendigungsfrist, kennung: '$v', anlass: '2027-05-31'));

      expect(await geprueftBis(v), isNull);
    });

    test('eine Prüfung für ein anderes Ende bleibt beim Zurücknehmen stehen', () async {
      final v = await vertrag('Strom');
      final andere = await vertrag('Gas');
      final id = await hake(
        schluessel(Terminart.kuendigungsfrist, kennung: '$v', anlass: '2027-05-31'),
        bezeichnung: 'Kündigungsfrist: Strom',
        bereich: 'Verträge',
      );
      final spaeter = DateTime.utc(2028, 5, 31);
      await VertraegeRepository(db).fristGeprueftSetzen(v, spaeter);
      await VertraegeRepository(db).fristGeprueftSetzen(andere, ende);

      await repo.zuruecknehmen(id);

      expect(await geprueftBis(v), spaeter);
      // Ein anderer Vertrag mit demselben Ende bleibt erst recht unberührt.
      expect(await geprueftBis(andere), ende);
    });

    test('andere Arten lassen die Prüfung am Vertrag unberührt', () async {
      final v = await vertrag('Strom');
      await VertraegeRepository(db).fristGeprueftSetzen(v, ende);
      final id = await hake(schluessel(Terminart.sonderkuendigungVertrag, kennung: '$v',
          anlass: '2027-05-31'));

      await repo.zuruecknehmen(id);

      expect(await geprueftBis(v), ende);
    });

    test('scheitert das Leeren der Prüfung, bleibt auch der Haken stehen', () async {
      final v = await vertrag('Strom');
      final id = await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Strom',
      );
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON vertraege '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(repo.zuruecknehmen(id), throwsA(anything));

      expect((await alle()).single.id, id);
    });

    test('über den Schlüssel ebenso: scheitert das Leeren, bleibt der Haken', () async {
      final v = await vertrag('Strom');
      final id = await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Strom',
      );
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON vertraege '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.zuruecknehmenSchluessel(
            schluessel(Terminart.kuendigungsfrist, kennung: '$v', anlass: '2027-05-31')),
        throwsA(anything),
      );

      expect((await alle()).single.id, id);
      expect(await geprueftBis(v), ende);
    });

    test('eine Kennung in anderer Schreibweise lässt die Prüfung stehen', () async {
      final v = await vertrag('Strom');
      await VertraegeRepository(db).fristGeprueftSetzen(v, ende);
      final ids = [
        for (final kennung in ['0$v', '+$v', ' $v'])
          await hake(schluessel(Terminart.kuendigungsfrist, kennung: kennung,
              anlass: '2027-05-31')),
      ];

      for (final id in ids) {
        await repo.zuruecknehmen(id);
      }

      expect(await alle(), isEmpty);
      expect(await geprueftBis(v), ende);
    });

    test('pruefungZuruecknehmen löscht beides', () async {
      final v = await vertrag('Strom');
      await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Strom',
      );
      // Ein Haken zu einem anderen Ende desselben Vertrags bleibt.
      await hake(schluessel(Terminart.kuendigungsfrist, kennung: '$v', anlass: '2026-05-31'));

      await repo.pruefungZuruecknehmen(v);

      expect(await geprueftBis(v), isNull);
      expect([for (final e in await alle()) e.anlass], ['2026-05-31']);
    });

    test('scheitert bei pruefungZuruecknehmen das Löschen, bleibt auch die Prüfung', () async {
      final v = await vertrag('Strom');
      final id = await repo.fristGeprueftAbhaken(
        vertragId: v,
        kuendbaresEnde: ende,
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: 'Kündigungsfrist: Strom',
      );
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON erledigte_termine '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(repo.pruefungZuruecknehmen(v), throwsA(anything));

      expect(await geprueftBis(v), ende);
      expect((await alle()).single.id, id);
    });

    test('pruefungZuruecknehmen ohne Verlaufseintrag leert nur die Prüfung', () async {
      final v = await vertrag('Strom');
      await VertraegeRepository(db).fristGeprueftSetzen(v, ende);
      await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2027-05-31'));

      await repo.pruefungZuruecknehmen(v);

      expect(await geprueftBis(v), isNull);
      expect(await alle(), hasLength(1));
    });

    test('pruefungZuruecknehmen ohne Prüfung tut nichts', () async {
      final v = await vertrag('Strom');
      await hake(schluessel(Terminart.kuendigungsfrist, kennung: '$v', anlass: '2027-05-31'));

      await repo.pruefungZuruecknehmen(v);
      await repo.pruefungZuruecknehmen(9999);

      expect(await alle(), hasLength(1));
    });
  });

  test('ein Abbruch des Aufrufers nimmt Haken und Prüfung mit zurück', () async {
    final v = await vertrag('Strom');
    await expectLater(
      db.transaction(() async {
        await repo.fristGeprueftAbhaken(
          vertragId: v,
          kuendbaresEnde: ende,
          erledigtAm: DateTime.utc(2026, 12, 3),
          bezeichnung: 'Kündigungsfrist: Strom',
        );
        await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'));
        throw StateError('Abbruch');
      }),
      throwsStateError,
    );

    expect(await geprueftBis(v), isNull);
    expect(await alle(), isEmpty);
  });

  test('der Jahreswechsel lässt den Verlauf stehen', () async {
    final id = await hake(schluessel(Terminart.eigener, kennung: '1', anlass: '2026-03-01'),
        notiz: 'erledigt');
    final jahre = JahresabschlussRepository(db);
    await jahre.setzeErledigt('anfangssaldo', true);
    for (final jahr in [2026, 2027]) {
      await jahre.jahrAbschliessen(
        werte: JahreCompanion.insert(
          jahr: Value(jahr),
          einnahmen: 70000,
          ausgaben: 45000,
          gesamtvermoegen: 40000,
          schulden: 5000,
        ),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );
    }

    // Die Checkliste des Abschlusses beginnt neu, der Verlauf nicht.
    expect(await jahre.beobachteErledigt().first, isEmpty);
    final e = (await alle()).single;
    expect((e.id, e.notiz), (id, 'erledigt'));
  });

  group('die Prüfung einer Abrechnung', () {
    final am = DateTime.utc(2026, 12, 3);

    Future<void> lege(
      int id, {
      Terminart art = Terminart.einwendungsfrist,
      DateTime? erhalten,
      DateTime? beschluss,
    }) async =>
        db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
              id: Value(id),
              abrechnungNr: Value(id),
              wohnform: Value(
                art == Terminart.einwendungsfrist ? 'Miete' : 'Eigentumswohnung',
              ),
              objektId: Value(await ersteWohnung(db)),
              erhaltenAm: Value(erhalten),
              beschlussAm: Value(beschluss),
            ));

    /// Ein früherer Haken ohne Prüfstand; heute schließt nur noch die Prüfung ihn ab.
    Future<int> alterHaken(Terminschluessel s) =>
        db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
              art: s.art.name,
              kennung: Value(s.kennung),
              anlass: Value(s.anlass),
              erledigtAm: am,
              bezeichnung: 'Einwendungsfrist Nebenkostenabrechnung',
              bereich: 'Nebenkosten',
            ));

    Future<NebenkosteneckdatenZeile> eckdaten(int id) =>
        (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).getSingle();

    Future<(DateTime?, String?)> pruefstand(int id) async {
      final e = await eckdaten(id);
      return (e.erledigtAm, e.erledigtNotiz);
    }

    Future<void> schliesse(int id, {String notiz = ''}) => repo.pruefungAbschliessen(
          eckdatenId: id,
          am: am,
          notiz: notiz,
          bezeichnung: 'Prüfung der Abrechnung',
        );

    for (final (art, tag) in [
      (Terminart.einwendungsfrist, '2027-10-15'),
      (Terminart.beschlussPruefen, '2026-05-20'),
    ]) {
      for (final id in [1, 4]) {
        final kennung = art == Terminart.einwendungsfrist && id == 1 ? '' : '$id';

        Future<void> anlegen() => lege(
              id,
              art: art,
              erhalten: DateTime.utc(2026, 10, 15),
              beschluss: DateTime.utc(2026, 5, 20),
            );

        group('${art.name}, Abrechnung $id:', () {
          setUp(anlegen);

          test('abschließen und öffnen ziehen den Haken mit', () async {
            await schliesse(id, notiz: ' in Ordnung ');
            expect(await pruefstand(id), (am, 'in Ordnung'));
            final h = (await alle()).single;
            expect(
              (h.art, h.kennung, h.erledigtAm, h.notiz, h.bezeichnung, h.bereich),
              (art.name, kennung, am, 'in Ordnung', 'Prüfung der Abrechnung', 'Nebenkosten'),
            );
            expect(h.anlass, tag);

            await repo.pruefungOeffnen(id);
            expect(await pruefstand(id), (null, null));
            expect(await alle(), isEmpty);
          });

          test('ändern im Verlauf ändert auch den Prüfstand', () async {
            await schliesse(id);
            final haken = (await alle()).single.id;
            final tag = DateTime.utc(2026, 12, 1);
            await repo.aendern(haken, erledigtAm: tag, notiz: 'nachgerechnet');
            expect(await pruefstand(id), (tag, 'nachgerechnet'));
            await repo.aendern(haken, erledigtAm: tag, notiz: ' ');
            expect(await pruefstand(id), (tag, null));
          });

          test('zurücknehmen öffnet die Prüfung, auch über den Schlüssel', () async {
            await schliesse(id);
            await repo.zuruecknehmen((await alle()).single.id);
            expect(await pruefstand(id), (null, null));
            await schliesse(id);
            await repo.zuruecknehmenSchluessel(schluesselDerPruefung(await eckdaten(id))!);
            expect(await pruefstand(id), (null, null));
            expect(await alle(), isEmpty);
          });

          test('ein Haken an einem anderen Tag lässt sie unberührt', () async {
            await schliesse(id);
            final fremder =
                await alterHaken(schluessel(art, kennung: kennung, anlass: '2025-01-31'));
            await repo.aendern(fremder, erledigtAm: am, notiz: 'anderer');
            await repo.zuruecknehmen(fremder);
            expect(await pruefstand(id), (am, null));
            expect(await alle(), hasLength(1));
          });

          test('ein Haken ohne Prüfstand bleibt ein Haken', () async {
            final h = await alterHaken(schluesselDerPruefung(await eckdaten(id))!);
            await repo.aendern(h, erledigtAm: am, notiz: 'nur hier');
            expect(await pruefstand(id), (null, null));
          });

          test('nach dem Löschen der Abrechnung gibt es nur noch den Haken', () async {
            await schliesse(id);
            await db.delete(db.nebenkosteneckdaten).go();
            final h = (await alle()).single.id;
            await repo.aendern(h, erledigtAm: am, notiz: 'später');
            expect((await alle()).single.notiz, 'später');
            await repo.zuruecknehmen(h);
            expect(await alle(), isEmpty);
          });

          test('nicht lesbar: nur ohne Prüfstand ändert sich etwas', () async {
            await schliesse(id);
            final h = (await alle()).single.id;
            await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'gestern'");
            final vorher = await roh();
            await expectLater(
              repo.aendern(h, erledigtAm: DateTime.utc(2026, 12, 1), notiz: 'neu'),
              throwsA(anything),
            );
            await expectLater(repo.zuruecknehmen(h), throwsA(anything));
            expect(await roh(), vorher);

            await db.customStatement('UPDATE nebenkosteneckdaten SET erledigt_am = NULL');
            await repo.aendern(h, erledigtAm: am, notiz: 'neu');
            expect((await alle()).single.notiz, 'neu');
            await repo.zuruecknehmen(h);
            expect(await alle(), isEmpty);
          });
        });
      }
    }

    for (final art in [Terminart.einwendungsfrist, Terminart.beschlussPruefen]) {
      test('${art.name}: abhaken wirft und schreibt nichts', () async {
        await lege(
          4,
          art: art,
          erhalten: DateTime.utc(2026, 10, 15),
          beschluss: DateTime.utc(2026, 5, 20),
        );
        final s = schluesselDerPruefung(await eckdaten(4))!;
        expect(s.art, art);
        await expectLater(
          hake(s),
          throwsA(isA<ArgumentError>().having(
            (e) => e.toString(),
            'Text',
            contains('Die Prüfung schließt man an der Abrechnung ab'),
          )),
        );
        expect(await roh(), isEmpty);
        expect(await pruefstand(4), (null, null));
      });
    }

    test('der Zugang ist ein gewöhnlicher Haken und lässt die Abrechnung in Ruhe', () async {
      await lege(4);
      final s = schluessel(Terminart.abrechnungszugang, kennung: '1/beides', anlass: '2027-12-31');
      final h = await hake(s, bezeichnung: 'Nebenkostenabrechnung 2026 muss zugehen bis');
      expect(await pruefstand(4), (null, null));
      await repo.zuruecknehmen(h);
      expect(await alle(), isEmpty);
    });

    test('„01“ und „1“ gehören nicht zur ersten Abrechnung', () async {
      await lege(1, erhalten: DateTime.utc(2026, 10, 15));
      await schliesse(1);
      for (final kennung in ['01', '1']) {
        final h = await alterHaken(schluessel(
          Terminart.einwendungsfrist,
          kennung: kennung,
          anlass: '2027-10-15',
        ));
        await repo.aendern(h, erledigtAm: DateTime.utc(2026, 1, 1), notiz: 'fremd');
        await repo.zuruecknehmen(h);
      }
      expect(await pruefstand(1), (am, null));
    });

    test('auch eine längst abgelaufene Frist lässt sich abhaken', () async {
      await lege(4, erhalten: DateTime.utc(2020, 10, 15));
      await schliesse(4);
      final h = (await alle()).single;
      expect((h.anlass, h.bezeichnung, h.bereich),
          ('2021-10-15', 'Prüfung der Abrechnung', 'Nebenkosten'));
    });

    test('ohne Frist entsteht nur der Prüfstand, mit den Tagen der Einsicht', () async {
      await lege(4);
      await repo.pruefungAbschliessen(
        eckdatenId: 4,
        am: am,
        bezeichnung: 'Prüfung der Abrechnung',
        einsicht: (verlangtAm: DateTime.utc(2026, 11, 1), genommenAm: DateTime.utc(2026, 11, 12)),
      );
      expect(await alle(), isEmpty);
      final e = await eckdaten(4);
      expect((e.erledigtAm, e.einsichtVerlangtAm, e.einsichtGenommenAm),
          (am, DateTime.utc(2026, 11, 1), DateTime.utc(2026, 11, 12)));
      // Ohne genannte Einsicht bleiben ihre Tage.
      await schliesse(4);
      expect((await eckdaten(4)).einsichtGenommenAm, DateTime.utc(2026, 11, 12));
    });

    test('eine Abrechnung, die es nicht gibt', () async {
      await expectLater(schliesse(9), throwsA(isA<AbrechnungFehlt>()));
      await expectLater(repo.pruefungOeffnen(9), throwsA(isA<AbrechnungFehlt>()));
      expect(await alle(), isEmpty);
    });
  });
}
