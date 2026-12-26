import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/vorauszahlungen_repository.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

final _maerz = _tag(2027, 3, 10);
final _juni = _tag(2027, 6, 10);
final _september = _tag(2027, 9, 10);

Ratenangaben _angaben(
  DateTime faelligAm, {
  int steuerjahr = 2027,
  Belegperson person = Belegperson.gemeinsam,
  double est = 250,
  double soli = 5,
  double kirche = 20,
  int? ausgabeId,
  String notiz = '',
}) =>
    Ratenangaben(
      steuerjahr: steuerjahr,
      person: person,
      faelligAm: faelligAm,
      betraege: (einkommensteuer: est, soli: soli, kirchensteuer: kirche),
      ausgabeId: ausgabeId,
      notiz: notiz,
    );

/// Startet einen zweiten Vorgang genau dann, wenn der erste aus einer Tabelle
/// gelesen und noch nichts geschrieben hat.
class _Dazwischen extends QueryInterceptor {
  (String, Future<void> Function())? _geplant;
  Future<void>? _gestartet;

  /// Beim nächsten Lesen aus [tabelle] startet [vorgang] – außerhalb der
  /// Transaktion, die gerade liest.
  void beimLesenAus(String tabelle, Future<void> Function() vorgang) =>
      _geplant = (tabelle, Zone.current.bindCallback(vorgang));

  /// Wartet das Ende des zweiten Vorgangs ab.
  Future<void> fertig() => _gestartet ?? (throw StateError('Der Vorgang ist nie gestartet.'));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final zeilen = await super.runSelect(executor, statement, args);
    if (_geplant case (final tabelle, final vorgang)
        when RegExp('FROM "?$tabelle"?\\b').hasMatch(statement)) {
      _geplant = null;
      final gestartet = _gestartet = vorgang();
      // Käme er jetzt schon zum Zug, wäre er danach fertig. Eine Transaktion
      // hält ihn auf; darum nicht auf sein Ende warten.
      await Future.any([gestartet, pumpEventQueue(times: 200)]);
    }
    return zeilen;
  }
}

void main() {
  late AppDatenbank db;
  late _Dazwischen dazwischen;
  late VorauszahlungenRepository repo;

  setUp(() {
    dazwischen = _Dazwischen();
    db = AppDatenbank(
      NativeDatabase.memory().interceptWith(dazwischen),
      uhr: () => DateTime(2027, 7, 1),
    );
    repo = VorauszahlungenRepository(db);
  });
  tearDown(() => db.close());

  Future<List<SteuervorauszahlungZeile>> zeilen() => (db.select(db.steuervorauszahlungen)
        ..orderBy([(r) => OrderingTerm(expression: r.id)]))
      .get();

  Future<int> ausgabe() => db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Vorauszahlung Finanzamt',
        kategorie: 'Steuern',
        art: 'Fix',
        betrag: 275,
        intervall: 'vierteljährlich',
      ));

  Future<int> anlegen(Ratenangaben angaben, {DateTime? bezahltAm}) async =>
      (await repo.anlegen([(angaben: angaben, bezahltAm: bezahltAm)])).single;

  /// Schreibt an allen Prüfungen vorbei, wie es fremde Daten könnten.
  Future<int> roh({String person = 'Gemeinsam', int? ausgabeId, DateTime? faelligAm}) =>
      db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
            steuerjahr: 2027,
            person: person,
            faelligAm: faelligAm ?? _maerz,
            ausgabeId: Value(ausgabeId),
          ));

  /// Lässt jedes Schreiben scheitern, auf das [wann] zutrifft.
  Future<void> stoere(String vorgang, String wann) => db.customStatement(
      'CREATE TRIGGER stoerung BEFORE $vorgang ON steuervorauszahlungen WHEN $wann '
      "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

  final gestoert = throwsA(predicate((e) => '$e'.contains('gestört')));
  final fehlt = throwsA(isA<VorauszahlungFehlt>());
  final ausgabeFehlt = throwsA(isA<AusgabeFehlt>());

  group('Anlegen', () {
    test('mehrere in einem Zug, teils bezahlt, mit allen Angaben', () async {
      final a = await ausgabe();
      final ids = await repo.anlegen([
        (
          angaben: _angaben(
            DateTime(2027, 3, 10, 18),
            person: Belegperson.person2,
            est: 250.004,
            soli: 1.005,
            kirche: -0.001,
            ausgabeId: a,
            notiz: ' Bescheid ',
          ),
          bezahltAm: DateTime(2027, 3, 9, 7),
        ),
        (angaben: _angaben(_juni), bezahltAm: null),
      ]);
      expect(ids, hasLength(2));
      final [erste, zweite] = await zeilen();
      expect([erste.id, zweite.id], ids);
      expect(
        erste,
        SteuervorauszahlungZeile(
          id: ids.first,
          steuerjahr: 2027,
          person: 'Person 2',
          faelligAm: _maerz,
          einkommensteuer: 250,
          soli: 1.01,
          kirchensteuer: 0,
          bezahltAm: _tag(2027, 3, 9),
          ausgabeId: a,
          notiz: 'Bescheid',
        ),
      );
      expect(erste.kirchensteuer.isNegative, isFalse);
      expect((zweite.person, zweite.bezahltAm, zweite.ausgabeId, zweite.notiz),
          ('Gemeinsam', null, null, ''));
    });

    test('scheitert die dritte, entsteht keine', () async {
      await stoere('INSERT', "NEW.faellig_am = '2027-09-10'");
      await expectLater(
        repo.anlegen([
          for (final t in [_maerz, _juni, _september]) (angaben: _angaben(t), bezahltAm: null),
        ]),
        gestoert,
      );
      expect(await zeilen(), isEmpty);
    });

    test('negative und unendliche Beträge gehen nicht', () async {
      for (final falsch in [-0.01, double.nan, double.infinity]) {
        for (final angaben in [
          _angaben(_juni, est: falsch),
          _angaben(_juni, soli: falsch),
          _angaben(_juni, kirche: falsch),
        ]) {
          await expectLater(
            repo.anlegen([
              (angaben: _angaben(_maerz), bezahltAm: null),
              (angaben: angaben, bezahltAm: null),
            ]),
            throwsArgumentError,
          );
        }
      }
      expect(await zeilen(), isEmpty);
    });

    test('eine gleiche Rate braucht die Bestätigung', () async {
      final erste = await anlegen(_angaben(_maerz));
      final neue = [
        (angaben: _angaben(_maerz, est: 50), bezahltAm: null),
        (angaben: _angaben(_juni), bezahltAm: null),
      ];
      await expectLater(
        repo.anlegen(neue),
        throwsA(isA<RateVorhanden>()
            .having((e) => [for (final r in e.raten) r.id], 'raten', [erste])
            .having((e) => '$e', 'Text', 'Für diesen Tag gibt es schon eine Rate.')),
      );
      expect(await zeilen(), hasLength(1));

      await repo.anlegen(neue, auchDoppelte: true);
      expect([for (final z in await zeilen()) z.einkommensteuer], [250, 50, 250]);
    });

    test('mehrere vorhandene stehen nach Tag, nicht nach der Eingabe', () async {
      final juni = await anlegen(_angaben(_juni));
      final maerz = await anlegen(_angaben(_maerz));
      await expectLater(
        repo.anlegen([
          for (final t in [_juni, _maerz]) (angaben: _angaben(t), bezahltAm: null),
        ]),
        throwsA(isA<RateVorhanden>()
            .having((e) => [for (final r in e.raten) r.id], 'raten', [maerz, juni])),
      );
    });

    test('andere Person, anderes Steuerjahr und anderer Tag sind nicht gleich', () async {
      await anlegen(_angaben(_maerz));
      await anlegen(_angaben(_maerz, person: Belegperson.person1));
      await anlegen(_angaben(_maerz, steuerjahr: 2026));
      await anlegen(_angaben(_tag(2027, 3, 11)));
      expect(await zeilen(), hasLength(4));
    });

    test('auch zwei gleiche in einer Eingabe fallen auf', () async {
      final drei = [
        for (final est in [1.0, 2.0, 3.0]) (angaben: _angaben(_maerz, est: est), bezahltAm: null),
      ];
      await expectLater(
        repo.anlegen(drei),
        throwsA(isA<RateVorhanden>().having(
          (e) => [for (final r in e.raten) (r.id, r.betraege.einkommensteuer)],
          'raten',
          [(0, 1.0)],
        )),
      );
      expect(await zeilen(), isEmpty);
      expect(await repo.anlegen(drei, auchDoppelte: true), hasLength(3));
    });

    test('die Ausgabe muss es geben', () async {
      final a = await ausgabe();
      await expectLater(
        repo.anlegen([
          (angaben: _angaben(_maerz, ausgabeId: a), bezahltAm: null),
          (angaben: _angaben(_juni, ausgabeId: a + 1), bezahltAm: null),
        ]),
        throwsA(isA<AusgabeFehlt>().having(
          (e) => '$e',
          'Text',
          'Die zugeordnete Ausgabe gibt es nicht mehr.',
        )),
      );
      expect(await zeilen(), isEmpty);
    });
  });

  group('Ändern', () {
    test('schreibt alles außer dem Tag der Zahlung, ohne mit sich selbst anzustoßen', () async {
      final a = await ausgabe();
      final id = await anlegen(_angaben(_maerz), bezahltAm: _tag(2027, 3, 9));
      await repo.aendern(id, _angaben(_maerz, notiz: 'neu'));
      expect((await zeilen()).single.notiz, 'neu');

      await repo.aendern(
        id,
        _angaben(
          _tag(2028, 4, 15),
          steuerjahr: 2028,
          person: Belegperson.person1,
          est: 1,
          soli: 2,
          kirche: 3,
          ausgabeId: a,
        ),
      );
      expect(
        (await zeilen()).single,
        SteuervorauszahlungZeile(
          id: id,
          steuerjahr: 2028,
          person: 'Person 1',
          faelligAm: _tag(2028, 4, 15),
          einkommensteuer: 1,
          soli: 2,
          kirchensteuer: 3,
          bezahltAm: _tag(2027, 3, 9),
          ausgabeId: a,
          notiz: '',
        ),
      );
    });

    test('auf den Tag einer anderen Rate nur mit Bestätigung', () async {
      final maerz = await anlegen(_angaben(_maerz));
      final juni = await anlegen(_angaben(_juni));
      await expectLater(
        repo.aendern(juni, _angaben(_maerz)),
        throwsA(isA<RateVorhanden>()
            .having((e) => [for (final r in e.raten) r.id], 'raten', [maerz])),
      );
      expect((await zeilen()).last.faelligAm, _juni);
      await repo.aendern(juni, _angaben(_maerz), auchDoppelte: true);
      expect((await zeilen()).last.faelligAm, _maerz);
    });

    test('ohne anderen Tag fragt eine schon bestätigte gleiche Rate nicht noch einmal', () async {
      await anlegen(_angaben(_maerz));
      final zweite = (await repo.anlegen(
        [(angaben: _angaben(_maerz, est: 50), bezahltAm: null)],
        auchDoppelte: true,
      ))
          .single;
      await repo.aendern(zweite, _angaben(_maerz, est: 60, notiz: 'neu'));
      final zeile = (await zeilen()).last;
      expect((zeile.einkommensteuer, zeile.notiz), (60, 'neu'));

      // Ein anderer Tag, an dem es schon eine Rate gibt, braucht sie weiter.
      await anlegen(_angaben(_juni));
      await expectLater(repo.aendern(zweite, _angaben(_juni)), throwsA(isA<RateVorhanden>()));
      // Ebenso eine andere Person oder ein anderes Steuerjahr am selben Tag.
      await anlegen(_angaben(_maerz, person: Belegperson.person1));
      await expectLater(
        repo.aendern(zweite, _angaben(_maerz, person: Belegperson.person1)),
        throwsA(isA<RateVorhanden>()),
      );
      expect((await zeilen())[1].faelligAm, _maerz);
    });

    test('eine neue Ausgabe muss es geben, die bisherige darf fehlen', () async {
      final id = await roh(ausgabeId: 77);
      await expectLater(repo.aendern(id, _angaben(_maerz, ausgabeId: 78)), ausgabeFehlt);
      expect((await zeilen()).single.ausgabeId, 77);
      await repo.aendern(id, _angaben(_maerz, ausgabeId: 77, notiz: 'neu'));
      final zeile = (await zeilen()).single;
      expect((zeile.ausgabeId, zeile.notiz), (77, 'neu'));
      await repo.aendern(id, _angaben(_maerz));
      expect((await zeilen()).single.ausgabeId, isNull);
    });

    test('ein negativer Betrag und eine fehlende Rate gehen nicht', () async {
      final id = await anlegen(_angaben(_maerz));
      final vorher = await zeilen();
      await expectLater(repo.aendern(id, _angaben(_maerz, est: -1)), throwsArgumentError);
      await expectLater(repo.aendern(id + 1, _angaben(_juni)), fehlt);
      expect(await zeilen(), vorher);
      expect('${const VorauszahlungFehlt()}', 'Diese Vorauszahlung gibt es nicht mehr.');
    });
  });

  test('bezahlt setzen und zurücknehmen ändern nur diesen Tag und haken nichts ab', () async {
    final id = await anlegen(_angaben(_maerz, ausgabeId: await ausgabe(), notiz: 'x'));
    await anlegen(_angaben(_juni));
    final [vorher, andere] = await zeilen();

    await repo.bezahltSetzen(id, DateTime(2027, 3, 9, 20));
    expect(await zeilen(), [vorher.copyWith(bezahltAm: Value(_tag(2027, 3, 9))), andere]);
    await repo.bezahltSetzen(id, _maerz);
    expect((await zeilen()).first.bezahltAm, _maerz);

    expect(await repo.bezahltZuruecknehmen(id), _maerz);
    expect(await zeilen(), [vorher, andere]);
    expect(await repo.bezahltZuruecknehmen(id), isNull);
    expect(await db.select(db.erledigteTermine).get(), isEmpty);

    await expectLater(repo.bezahltSetzen(99, _maerz), fehlt);
    await expectLater(repo.bezahltZuruecknehmen(99), fehlt);
    expect(await zeilen(), [vorher, andere]);
  });

  group('Ausgabe zuordnen', () {
    test('allen genannten und nur die Ausgabe', () async {
      final a = await ausgabe();
      final maerz = await anlegen(_angaben(_maerz), bezahltAm: _maerz);
      final juni = await anlegen(_angaben(_juni));
      await anlegen(_angaben(_september));
      final vorher = await zeilen();

      await repo.ausgabeZuordnen([maerz, juni], a);
      expect(await zeilen(), [
        vorher[0].copyWith(ausgabeId: Value(a)),
        vorher[1].copyWith(ausgabeId: Value(a)),
        vorher[2],
      ]);
      await repo.ausgabeZuordnen([maerz, juni], null);
      expect(await zeilen(), vorher);
      await repo.ausgabeZuordnen([], a);
      expect(await zeilen(), vorher);
    });

    test('fehlt eine Rate oder die Ausgabe, ändert sich keine', () async {
      final a = await ausgabe();
      final maerz = await anlegen(_angaben(_maerz));
      final vorher = await zeilen();
      await expectLater(repo.ausgabeZuordnen([maerz, 99], a), fehlt);
      await expectLater(repo.ausgabeZuordnen([maerz], a + 1), ausgabeFehlt);
      expect(await zeilen(), vorher);
    });

    test('scheitert das Schreiben mittendrin, ändert sich keine', () async {
      final a = await ausgabe();
      final maerz = await anlegen(_angaben(_maerz));
      final juni = await anlegen(_angaben(_juni));
      await stoere('UPDATE', 'NEW.id = $juni');
      await expectLater(repo.ausgabeZuordnen([maerz, juni], a), gestoert);
      expect([for (final z in await zeilen()) z.ausgabeId], [null, null]);
    });

    test('ein unveränderter Verweis ins Leere stört nicht', () async {
      final tot = await roh(ausgabeId: 77);
      final ohne = await roh(faelligAm: _juni);
      await repo.ausgabeZuordnen([tot], 77);
      await expectLater(repo.ausgabeZuordnen([tot, ohne], 77), ausgabeFehlt);
      expect([for (final z in await zeilen()) z.ausgabeId], [77, null]);
    });
  });

  group('Prüfen und Schreiben sind ein Vorgang', () {
    // Käme das Löschen zwischen Prüfen und Schreiben, zeigte die Rate danach auf
    // eine Ausgabe, die es nicht mehr gibt.
    for (final (name, vorgang) in <(String, Future<void> Function(int, int))>[
      (
        'Anlegen',
        (_, a) => repo.anlegen([(angaben: _angaben(_juni, ausgabeId: a), bezahltAm: null)]),
      ),
      ('Ändern', (id, a) => repo.aendern(id, _angaben(_maerz, ausgabeId: a))),
      ('Zuordnen', (id, a) => repo.ausgabeZuordnen([id], a)),
    ]) {
      test('$name, während die Ausgabe gelöscht wird: keine Rate verweist ins Leere', () async {
        final a = await ausgabe();
        final id = await anlegen(_angaben(_maerz));
        final posten = PostenRepository(db);
        final zuLoeschen =
            (await posten.beobachte(Postenart.ausgabe).first).singleWhere((p) => p.id == a);
        dazwischen.beimLesenAus('ausgaben', () => posten.loeschen(zuLoeschen));
        await vorgang(id, a);
        await dazwischen.fertig();
        expect(await db.select(db.ausgaben).get(), isEmpty);
        expect([for (final z in await zeilen()) z.ausgabeId], everyElement(isNull));
      });
    }

    test('Zurücknehmen, während ein anderer Tag eingetragen wird: der neue Tag bleibt', () async {
      final id = await anlegen(_angaben(_maerz), bezahltAm: _maerz);
      dazwischen.beimLesenAus('steuervorauszahlungen', () => repo.bezahltSetzen(id, _juni));
      expect(await repo.bezahltZuruecknehmen(id), _maerz);
      await dazwischen.fertig();
      expect((await zeilen()).single.bezahltAm, _juni);
    });
  });

  test('Löschen trifft nur die eine Rate; fehlt sie schon, geschieht nichts', () async {
    final maerz = await anlegen(_angaben(_maerz));
    final juni = await anlegen(_angaben(_juni));
    await repo.loeschen(maerz);
    await repo.loeschen(maerz);
    expect([for (final z in await zeilen()) z.id], [juni]);
  });

  test('eine Zeile mit unbekannter Person bleibt gespeichert und wird übergangen', () async {
    final fremd = await roh(person: 'Kind');
    // Sie zählt nicht als gleiche Rate, auch nicht als gemeinsame.
    final eigene = await anlegen(_angaben(_maerz, notiz: 'x'), bezahltAm: _maerz);
    final alle = await zeilen();
    expect([for (final z in alle) z.id], [fremd, eigene]);
    expect(vorauszahlungAus(alle.first), isNull);

    final rate = vorauszahlungAus(alle.last)!;
    expect(
      (rate.id, rate.steuerjahr, rate.person, rate.faelligAm, rate.betraege),
      (
        eigene,
        2027,
        Belegperson.gemeinsam,
        _maerz,
        (einkommensteuer: 250.0, soli: 5.0, kirchensteuer: 20.0),
      ),
    );
    expect((rate.bezahltAm, rate.ausgabeId, rate.notiz), (_maerz, null, 'x'));
  });

  test('der Strom liefert nach dem Tag aus dem Bescheid, dann nach Nummer', () async {
    final juni = await anlegen(_angaben(_juni));
    final zweite = await anlegen(_angaben(_maerz, person: Belegperson.person1));
    final dritte = await anlegen(_angaben(_maerz, person: Belegperson.person2));
    final fremd = await roh(person: 'Kind', faelligAm: _tag(2027, 1, 10));
    final erwartet = [fremd, zweite, dritte, juni];
    expect([for (final z in await repo.beobachte().first) z.id], erwartet);

    final container = ProviderContainer(
      overrides: [datenbankProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final abo = container.listen(vorauszahlungenProvider, (_, _) {});
    addTearDown(abo.close);
    expect(
      [for (final z in await container.read(vorauszahlungenProvider.future)) z.id],
      erwartet,
    );
  });

  test('der Strom liefert nach jedem Schreiben den neuen Stand', () async {
    final a = await ausgabe();
    final staende = <List<SteuervorauszahlungZeile>>[];
    final abo = repo.beobachte().listen(staende.add);
    addTearDown(abo.cancel);

    Future<void> erwarte(
      Object? Function(SteuervorauszahlungZeile) feld,
      List<Object?> werte,
    ) async {
      await pumpEventQueue();
      expect([for (final z in staende.last) feld(z)], werte);
      staende.clear();
    }

    await erwarte((z) => z.id, []);
    final id = await anlegen(_angaben(_maerz));
    await erwarte((z) => z.id, [id]);
    await repo.aendern(id, _angaben(_juni));
    await erwarte((z) => z.faelligAm, [_juni]);
    await repo.bezahltSetzen(id, _maerz);
    await erwarte((z) => z.bezahltAm, [_maerz]);
    await repo.bezahltZuruecknehmen(id);
    await erwarte((z) => z.bezahltAm, [null]);
    await repo.ausgabeZuordnen([id], a);
    await erwarte((z) => z.ausgabeId, [a]);
    await repo.loeschen(id);
    await erwarte((z) => z.id, []);
  });
}
