import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> konto(String name, {int position = 0, DateTime? geschlossenAm}) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: name,
            art: kontoartTagesgeld,
            position: Value(position),
            geschlossenAm: Value(geschlossenAm),
          ));

  test('beobachteKonten ordnet nach position, dann nach id – offen und geschlossen', () async {
    final c = await konto('Konto C', position: 3);
    final a = await konto('Konto A', position: 2, geschlossenAm: DateTime.utc(2026, 6, 30));
    final b = await konto('Konto B', position: 2);

    final konten = await KontenRepository(db).beobachteKonten().first;

    expect([for (final k in konten) k.id], [1, a, b, c]);
    expect(konten.first.name, bestandskontoName);
  });

  test('der Kern eines Kontos trägt seine Merkmale', () async {
    final id = await konto('Kreditkarte', position: 4, geschlossenAm: DateTime.utc(2026, 6, 30));
    final zeile = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
    expect(
      zeile.kern,
      (
        id: id,
        bestand: false,
        hauptkonto: false,
        geschlossenAm: DateTime.utc(2026, 6, 30),
        position: 4,
      ),
    );
  });

  group('bestandskontoIdLesen', () {
    test('liefert in einer neuen Datenbank 1', () async {
      expect(await bestandskontoIdLesen(db), 1);
    });

    test('liefert ohne Konto null', () async {
      await db.customStatement('DELETE FROM konten');
      expect(await bestandskontoIdLesen(db), isNull);
    });

    test('liefert ohne Konto mit bestand null', () async {
      await db.customStatement('UPDATE konten SET bestand = 0');
      await konto('Tagesgeld');
      expect(await bestandskontoIdLesen(db), isNull);
    });
  });

  group('anlegen und ändern', () {
    test('Name: leer, vergeben ohne Groß- und Kleinschreibung, eigener Name erlaubt', () async {
      final repo = KontenRepository(db);
      await expectLater(
        repo.anlegen(name: '   ', art: kontoartGirokonto),
        throwsA(isA<ArgumentError>()),
      );
      for (final name in ['girokonto', ' Girokonto ']) {
        await expectLater(
          repo.anlegen(name: name, art: kontoartGirokonto),
          throwsA(isA<KontonameVergeben>().having(
            (e) => e.toString(),
            'Text',
            'Ein Konto mit diesem Namen gibt es schon.',
          )),
        );
      }
      final tagesgeld = await repo.anlegen(name: ' Tagesgeld ', art: kontoartTagesgeld);
      await expectLater(
        repo.aendern(tagesgeld,
            name: 'GIROKONTO', art: kontoartTagesgeld, inhaber: 'Gemeinsam', kennung: '',
            notiz: ''),
        throwsA(isA<KontonameVergeben>()),
      );
      await repo.aendern(tagesgeld,
          name: 'TAGESGELD', art: kontoartTagesgeld, inhaber: 'Gemeinsam', kennung: '',
          notiz: '');
      final konten = await repo.beobachteKonten().first;
      expect(konten.map((k) => k.name), ['Girokonto', 'TAGESGELD']);
      expect(await db.select(db.konten).get(), hasLength(2));
    });

    test('ein neues Konto kommt ans Ende, ist weder Haupt- noch Bestandskonto', () async {
      final repo = KontenRepository(db);
      await db.customStatement('UPDATE konten SET position = 4');
      final id = await repo.anlegen(
        name: 'Haushaltskonto',
        art: kontoartGemeinschaftskonto,
        kennung: ' 1234 ',
        notiz: ' Notiz ',
      );
      final k = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
      expect(k.position, 5);
      expect(k.hauptkonto, isFalse);
      expect(k.bestand, isFalse);
      expect(k.inhaber, 'Gemeinsam');
      expect(k.kennung, '1234');
      expect(k.notiz, 'Notiz');

      await db.customStatement('DELETE FROM konten');
      final erstes = await repo.anlegen(name: 'Erstes', art: kontoartGirokonto);
      final e = await (db.select(db.konten)..where((k) => k.id.equals(erstes))).getSingle();
      expect(e.position, 0);
    });

    test('Anfangsstand und Anfangsdatum nur zusammen', () async {
      final repo = KontenRepository(db);
      await expectLater(
        repo.anlegen(name: 'A', art: kontoartGirokonto, anfangsstand: 100),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.anlegen(name: 'A', art: kontoartGirokonto, anfangsstandAm: DateTime.utc(2026)),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.aendern(1,
            name: 'Girokonto', art: kontoartGirokonto, inhaber: 'Gemeinsam', anfangsstand: 5,
            kennung: '', notiz: ''),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.aendern(1,
            name: 'Girokonto', art: kontoartGirokonto, inhaber: 'Gemeinsam',
            anfangsstandAm: DateTime.utc(2026), kennung: '', notiz: ''),
        throwsA(isA<ArgumentError>()),
      );
      final k = await (db.select(db.konten)..where((k) => k.id.equals(1))).getSingle();
      expect(k.anfangsstand, isNull);
      expect(k.anfangsstandAm, isNull);
      expect(await db.select(db.konten).get(), hasLength(1));

      final id = await repo.anlegen(
        name: 'Beide',
        art: kontoartKreditkarte,
        anfangsstand: -212.40,
        anfangsstandAm: DateTime(2026, 1, 1, 9),
      );
      final beide = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
      expect(beide.anfangsstand, -212.40);
      expect(beide.anfangsstandAm, DateTime.utc(2026));
    });

    test('ein gespeicherter Inhaber außerhalb der Auswahl darf bleiben, ein neuer nicht',
        () async {
      final repo = KontenRepository(db);
      await expectLater(
        repo.anlegen(name: 'A', art: kontoartGirokonto, inhaber: 'Oma'),
        throwsA(isA<ArgumentError>()),
      );
      await db.customStatement("UPDATE konten SET inhaber = 'Oma' WHERE id = 1");
      await repo.aendern(1,
          name: 'Giro', art: kontoartGirokonto, inhaber: 'Oma', kennung: '', notiz: '');
      await expectLater(
        repo.aendern(1,
            name: 'Giro', art: kontoartGirokonto, inhaber: 'Opa', kennung: '', notiz: ''),
        throwsA(isA<ArgumentError>()),
      );
      final k = await (db.select(db.konten)..where((k) => k.id.equals(1))).getSingle();
      expect((k.name, k.inhaber), ('Giro', 'Oma'));
    });
  });

  group('Hauptkonto', () {
    test('hauptkontoSetzen lässt genau ein Hauptkonto', () async {
      final repo = KontenRepository(db);
      final b = await repo.anlegen(name: 'B', art: kontoartGirokonto);
      final c = await repo.anlegen(name: 'C', art: kontoartGirokonto);
      await repo.hauptkontoSetzen(c);
      final konten = await db.select(db.konten).get();
      expect({for (final k in konten) k.id: k.hauptkonto}, {1: false, b: false, c: true});
    });

    test('ein geschlossenes Konto wird nicht Hauptkonto, und nichts ändert sich', () async {
      final repo = KontenRepository(db);
      final zu = await konto('Zu', geschlossenAm: DateTime.utc(2026, 3, 31));
      await expectLater(repo.hauptkontoSetzen(zu), throwsA(isA<StateError>()));
      await expectLater(
        repo.aendern(zu,
            name: 'Zu', art: kontoartTagesgeld, inhaber: 'Gemeinsam', kennung: '', notiz: 'neu',
            alsHauptkonto: true),
        throwsA(isA<StateError>()),
      );
      await expectLater(repo.hauptkontoSetzen(999), throwsA(isA<StateError>()));
      final konten = await db.select(db.konten).get();
      expect({for (final k in konten) k.id: k.hauptkonto}, {1: true, zu: false});
      expect(konten.last.notiz, '');
    });

    test('anlegen mit alsHauptkonto nimmt dem bisherigen die Rolle', () async {
      final repo = KontenRepository(db);
      final neu = await repo.anlegen(name: 'Neu', art: kontoartGirokonto, alsHauptkonto: true);
      final konten = await db.select(db.konten).get();
      expect({for (final k in konten) k.id: k.hauptkonto}, {1: false, neu: true});
    });

    test('scheitert anlegen mit alsHauptkonto, bleibt alles, wie es war', () async {
      final repo = KontenRepository(db);
      await expectLater(
        repo.anlegen(name: 'girokonto', art: kontoartGirokonto, alsHauptkonto: true),
        throwsA(isA<KontonameVergeben>()),
      );
      final konten = await db.select(db.konten).get();
      expect(konten, hasLength(1));
      expect(konten.single.hauptkonto, isTrue);
    });

    test('aendern ohne alsHauptkonto nimmt dem Hauptkonto die Rolle nicht', () async {
      await KontenRepository(db).aendern(1,
          name: 'Giro', art: kontoartGirokonto, inhaber: 'Gemeinsam', kennung: '', notiz: '');
      final k = await (db.select(db.konten)..where((k) => k.id.equals(1))).getSingle();
      expect(k.hauptkonto, isTrue);
    });
  });

  group('schließen und wieder öffnen', () {
    test('Hauptkonto, vor dem Anfangsdatum und schon geschlossen: StateError', () async {
      final repo = KontenRepository(db);
      await expectLater(repo.schliessen(1, DateTime.utc(2026, 11, 20)), throwsA(isA<StateError>()));
      final id = await repo.anlegen(
        name: 'Haushaltskonto',
        art: kontoartGemeinschaftskonto,
        anfangsstand: 1000,
        anfangsstandAm: DateTime.utc(2026, 7, 1),
      );
      await expectLater(repo.schliessen(id, DateTime.utc(2026, 6, 30)), throwsA(isA<StateError>()));
      await repo.schliessen(id, DateTime.utc(2026, 7, 1));
      var k = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
      expect(k.geschlossenAm, DateTime.utc(2026, 7, 1));
      await expectLater(repo.schliessen(id, DateTime.utc(2026, 8, 1)), throwsA(isA<StateError>()));

      await repo.wiederOeffnen(id);
      k = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
      expect(k.geschlossenAm, isNull);
      final bestand = await (db.select(db.konten)..where((k) => k.id.equals(1))).getSingle();
      expect(bestand.geschlossenAm, isNull);
    });

    test('wiederOeffnen an einem offenen Konto ändert nichts', () async {
      final repo = KontenRepository(db);
      final vorher = await db.select(db.konten).get();
      await repo.wiederOeffnen(1);
      expect(await db.select(db.konten).get(), vorher);
    });

    test('ohne Anfangsdatum gilt beim Schließen keine untere Grenze', () async {
      final repo = KontenRepository(db);
      final id = await repo.anlegen(name: 'Alt', art: kontoartKreditkarte);
      await repo.schliessen(id, DateTime.utc(1999, 1, 1));
      final k = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
      expect(k.geschlossenAm, DateTime.utc(1999, 1, 1));
    });

    test('Anfangsdatum nach dem Schließtag: StateError, am Schließtag selbst erlaubt', () async {
      final repo = KontenRepository(db);
      final id = await repo.anlegen(
        name: 'Karte alt',
        art: kontoartKreditkarte,
        inhaber: 'Person 2',
        anfangsstand: -84.10,
        anfangsstandAm: DateTime.utc(2025, 12, 1),
      );
      await repo.schliessen(id, DateTime.utc(2026, 3, 31));
      await expectLater(
        repo.aendern(id,
            name: 'Karte alt', art: kontoartKreditkarte, inhaber: 'Person 2', anfangsstand: -84.10,
            anfangsstandAm: DateTime.utc(2026, 4, 1), kennung: '', notiz: ''),
        throwsA(isA<StateError>()),
      );
      await repo.aendern(id,
          name: 'Karte alt', art: kontoartKreditkarte, inhaber: 'Person 2', anfangsstand: -84.10,
          anfangsstandAm: DateTime.utc(2026, 3, 31), kennung: '', notiz: '');
      final k = await (db.select(db.konten)..where((k) => k.id.equals(id))).getSingle();
      expect(k.anfangsstandAm, DateTime.utc(2026, 3, 31));
    });
  });

  group('löschen', () {
    late KontenRepository repo;
    late int depot;

    setUp(() async {
      repo = KontenRepository(db);
      depot = await repo.anlegen(name: 'Depot neu', art: kontoartTagesgeld);
    });

    Future<void> buchung({int? kontoId, int? gegenkontoId}) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 2),
              beschreibung: 'Umbuchung',
              kategorie: 'Umbuchung',
              typ: buchungstypUmbuchungAbgang,
              betrag: 400,
              kontoId: Value(kontoId),
              gegenkontoId: Value(gegenkontoId),
            ));

    Future<void> zahlung({int? kontoId}) => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 3),
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Strom',
          betrag: 95,
          kontoId: Value(kontoId),
        ));

    Future<void> importzeile({int? kontoId, int? gegenkontoManuell}) =>
        db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: DateTime.utc(2026, 11, 16),
              verwendungszweck: 'Bäckerei',
              betrag: -6.80,
              kontoId: Value(kontoId),
              gegenkontoManuell: Value(gegenkontoManuell),
            ));

    Future<void> verlauf(int kontoId) => db.into(db.importverlauf).insert(
          ImportverlaufCompanion.insert(
            kontoId: kontoId,
            buchungstag: DateTime.utc(2026, 11, 16),
            verwendungszweck: 'Bäckerei',
            betrag: -6.80,
            status: 'übernommen',
            verarbeitetAm: DateTime.utc(2026, 11, 20),
          ),
        );

    Future<void> gesperrt(int id) async {
      final vorher = await db.select(db.konten).get();
      await expectLater(repo.loeschen(id), throwsA(isA<KontoGesperrt>()));
      expect(await db.select(db.konten).get(), vorher);
    }

    for (final (name, anlegen) in <(String, Future<void> Function(AppDatenbank, int))>[
      ('eine Buchung', (db, id) async {
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 2),
              beschreibung: 'Zinsen',
              kategorie: 'Kapitalerträge',
              typ: buchungstypEinnahme,
              betrag: 8.10,
              kontoId: Value(id),
            ));
      }),
      ('eine Zahlung', (db, id) async {
        await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 3),
              zahlungsart: zahlungsartVertrag,
              zuordnung: 'Strom',
              betrag: 95,
              kontoId: Value(id),
            ));
      }),
      ('ein Abgleich', (db, id) async {
        await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
              kontoId: id,
              datum: DateTime.utc(2026, 10, 31),
              kontostand: 100,
            ));
      }),
      ('ein Einlesevorgang', (db, id) async {
        await db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
              kontoId: id,
              eingelesenAm: DateTime.utc(2026, 11, 20),
              von: DateTime.utc(2026, 11),
              bis: DateTime.utc(2026, 11, 19),
            ));
      }),
      ('eine offene Importzeile', (db, id) async {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: DateTime.utc(2026, 11, 16),
              verwendungszweck: 'Bäckerei',
              betrag: -6.80,
              kontoId: Value(id),
            ));
      }),
      ('eine Ausgabe mit dem Konto als Ziel', (db, id) async {
        await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: 'Sparrate',
              kategorie: 'Sparen & Vorsorge',
              art: 'Fix',
              betrag: 300,
              intervall: 'monatlich',
              zielkontoId: Value(id),
            ));
      }),
      ('ein Vertrag mit dem Konto als Ziel', (db, id) async {
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Sparplan',
              kategorie: 'Sparen & Vorsorge',
              betrag: 300,
              intervall: 'monatlich',
              zielkontoId: Value(id),
            ));
      }),
      ('eine verknüpfte Vermögensposition', (db, id) async {
        await db.into(db.vermoegenspositionen).insert(VermoegenspositionenCompanion.insert(
              bezeichnung: 'Depot',
              art: 'Depot / ETF',
              stand: 1000,
              kontoId: Value(id),
            ));
      }),
    ]) {
      test('$name sperrt das Löschen, und nichts ändert sich', () async {
        await anlegen(db, depot);
        await gesperrt(depot);
      });
    }

    test('das Konto aus der Umstellung und das Hauptkonto sind gesperrt', () async {
      // Konto 1 ist beides; erst ein anderes Hauptkonto trennt die Fälle.
      expect((await repo.verweise(1)).bestand, isTrue);
      await gesperrt(1);
      await repo.hauptkontoSetzen(depot);
      final v = await repo.verweise(depot);
      expect((v.bestand, v.hauptkonto, v.gesperrt), (false, true, true));
      await gesperrt(depot);
      final bestand = await repo.verweise(1);
      expect((bestand.bestand, bestand.hauptkonto, bestand.gesperrt), (true, false, true));
      await expectLater(
        repo.loeschen(1),
        throwsA(isA<KontoGesperrt>().having((e) => e.verweise.bestand, 'bestand', isTrue)),
      );
    });

    test('löschen leert die Gegenkonten und nimmt den Importverlauf mit', () async {
      await buchung(kontoId: 1, gegenkontoId: depot);
      await buchung(kontoId: 1, gegenkontoId: depot);
      await buchung(kontoId: 1, gegenkontoId: 1);
      final stichwort = await db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 99,
            stichwort: 'Depot',
            kategorie: 'Sparen & Vorsorge',
            gegenkontoId: Value(depot),
          ));
      await importzeile(kontoId: 1, gegenkontoManuell: depot);
      await importzeile(kontoId: 1, gegenkontoManuell: gegenkontoKeines);
      for (var i = 0; i < 4; i++) {
        await verlauf(depot);
      }
      await verlauf(1);

      final v = await repo.verweise(depot);
      expect(v.gesperrt, isFalse);
      expect(
        (v.gegenkontoBuchungen, v.gegenkontoStichworte, v.gegenkontoImportzeilen, v.importverlauf),
        (2, 1, 1, 4),
      );

      await repo.loeschen(depot);

      expect(await (db.select(db.konten)..where((k) => k.id.equals(depot))).get(), isEmpty);
      final buchungen = await db.select(db.buchungen).get();
      expect(buchungen.map((b) => b.gegenkontoId), [null, null, 1]);
      final s = await (db.select(db.stichworte)..where((s) => s.id.equals(stichwort))).getSingle();
      expect(s.gegenkontoId, isNull);
      final zeilen = await db.select(db.importzeilen).get();
      expect(zeilen.map((z) => z.gegenkontoManuell), [null, gegenkontoKeines]);
      final verlaeufe = await db.select(db.importverlauf).get();
      expect(verlaeufe.map((v) => v.kontoId), [1]);
    });

    test('beim Konto aus der Umstellung zählen Zeilen ohne Konto mit', () async {
      await buchung();
      await buchung(kontoId: 1);
      await buchung(kontoId: depot);
      await zahlung();
      await zahlung(kontoId: 1);
      await importzeile();
      final bestand = await repo.verweise(1);
      expect((bestand.buchungen, bestand.zahlungen, bestand.offeneImportzeilen), (2, 2, 1));
      final v = await repo.verweise(depot);
      expect((v.buchungen, v.zahlungen, v.offeneImportzeilen), (1, 0, 0));
    });
  });

  group('verschieben', () {
    Future<List<int>> reihenfolge() async =>
        [for (final k in await KontenRepository(db).beobachteKonten().first) k.id];

    test('tauscht mit dem Nachbarn, am Rand geschieht nichts', () async {
      final repo = KontenRepository(db);
      final b = await repo.anlegen(name: 'B', art: kontoartGirokonto);
      final c = await repo.anlegen(name: 'C', art: kontoartGirokonto);
      await repo.verschieben(c, nachOben: true);
      expect(await reihenfolge(), [1, c, b]);
      await repo.verschieben(1, nachOben: false);
      expect(await reihenfolge(), [c, 1, b]);

      final vorher = await db.select(db.konten).get();
      await repo.verschieben(c, nachOben: true);
      await repo.verschieben(b, nachOben: false);
      expect(await db.select(db.konten).get(), vorher);
    });

    test('gleiche Positionen werden vorher in Listenfolge aufgelöst', () async {
      final b = await konto('B', position: 1);
      final c = await konto('C', position: 1);
      await db.customStatement('UPDATE konten SET position = 1');
      await KontenRepository(db).verschieben(c, nachOben: true);
      expect(await reihenfolge(), [1, c, b]);
      final konten = await db.select(db.konten).get();
      expect({for (final k in konten) k.id: k.position}, {1: 0, b: 2, c: 1});
    });
  });

  test('Art, Inhaber, Kennung und Notiz ändern lässt Buchungen und Zahlungen unberührt',
      () async {
    final repo = KontenRepository(db);
    final visa = await repo.anlegen(
      name: 'Visa',
      art: kontoartKreditkarte,
      inhaber: gezahltVonPerson1,
      anfangsstand: -212.40,
      anfangsstandAm: DateTime.utc(2026),
    );
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 7),
          beschreibung: 'Online-Shop',
          kategorie: 'Sonstiges',
          typ: buchungstypAusgabe,
          betrag: 189.99,
          kontoId: Value(visa),
        ));
    await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 3),
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Strom',
          betrag: 95,
          gezahltVon: const Value(gezahltVonPerson1),
          kontoId: Value(visa),
        ));
    final buchungen = await db.select(db.buchungen).get();
    final zahlungen = await db.select(db.zahlungen).get();

    await repo.aendern(visa,
        name: 'Visa',
        art: kontoartGirokonto,
        inhaber: gezahltVonPerson2,
        anfangsstand: -212.40,
        anfangsstandAm: DateTime.utc(2026),
        kennung: '0815',
        notiz: 'neu');

    expect(await db.select(db.buchungen).get(), buchungen);
    expect(await db.select(db.zahlungen).get(), zahlungen);
    final k = await (db.select(db.konten)..where((k) => k.id.equals(visa))).getSingle();
    expect((k.art, k.inhaber, k.kennung, k.notiz, k.anfangsstand),
        (kontoartGirokonto, gezahltVonPerson2, '0815', 'neu', -212.40));
  });
}
