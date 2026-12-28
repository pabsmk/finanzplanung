// Ein Zählertausch am letzten Tag des Abrechnungsjahres: Das neue Jahr beginnt
// mit dem Stand des neuen Zählers.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/tausch.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late ZaehlerRepository repo;
  late int strom;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
  final silvester = tag(2026, 12, 31);
  final neujahr = tag(2027, 1, 1);

  Future<int> lege(String name, {DateTime? beginn, double? stand, bool vorrat = false}) async =>
      repo.speichereZaehler(ZaehlerCompanion.insert(
        name: name,
        medium: 'Strom',
        istVorrat: Value(vorrat),
        abrechnungsbeginn: Value(beginn),
        standBeiBeginn: Value(stand),
        objektId: Value(await ersteWohnung(db)),
      ));

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
    strom = await lege('Strom', beginn: neujahr, stand: 1600);
  });
  tearDown(() => db.close());

  Future<(DateTime?, double?)> beginn([int? id]) async {
    final z = await (db.select(db.zaehler)..where((z) => z.id.equals(id ?? strom))).getSingle();
    return (z.abrechnungsbeginn, z.standBeiBeginn);
  }

  Future<int> lies(double stand, {double? neu, DateTime? am, int? zaehler}) async {
    final datum = am ?? silvester;
    await repo.speichereStand(
        zaehlerId: zaehler ?? strom, datum: datum, stand: stand, neuerStand: neu);
    return (await repo.beobachteStaende().first)
        .firstWhere((s) => s.zaehlerId == (zaehler ?? strom) && s.datum == datum)
        .id;
  }

  Future<void> aendere(int id, double stand, {double? neu, DateTime? am, String notiz = ''}) =>
      repo.speichereStand(
        zaehlerId: strom,
        datum: am ?? silvester,
        stand: stand,
        neuerStand: neu,
        notiz: notiz,
        id: id,
      );

  /// Eine Abrechnung bis Silvester, ohne dass sie den Beginn berührt.
  Future<int> abrechnung(double endstand, {double anfang = 1000, DateTime? von, DateTime? bis}) =>
      db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
            zaehlerId: strom,
            von: von ?? tag(2026, 1, 1),
            bis: bis ?? silvester,
            anfangsstand: anfang,
            endstand: endstand,
          ));

  Future<double?> verbrauch() async {
    final container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(tag(2027, 6, 1)),
    ]);
    try {
      final abo = container.listen(zaehleruebersichtProvider, (_, _) {});
      while (!abo.read().hasValue) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      return abo.read().requireValue.single.stand.verbrauchSeitBeginn;
    } finally {
      container.dispose();
    }
  }

  test('eine Abrechnung mit Tausch am letzten Tag beginnt beim neuen Zähler', () async {
    await (db.update(db.zaehler)).write(ZaehlerCompanion(
      abrechnungsbeginn: Value(tag(2026, 1, 1)),
      standBeiBeginn: const Value(1000),
    ));
    await lies(1600, neu: 5);
    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: tag(2026, 1, 1),
      bis: silvester,
      anfangsstand: 1000,
      endstand: 1600,
    );
    expect(await beginn(), (neujahr, 5.0));
    expect((await repo.beobachteAbrechnungen().first).single.endstand, 1600);
    await lies(405, am: tag(2027, 5, 1));
    expect(await verbrauch(), 400);

    // Die Abrechnung des neuen Jahres beginnt mit 5; wird sie gelöscht, gilt das wieder.
    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: neujahr,
      bis: tag(2027, 5, 1),
      anfangsstand: 5,
      endstand: 405,
    );
    expect(await beginn(), (tag(2027, 5, 2), 405.0));
    await repo.loescheAbrechnung((await repo.beobachteAbrechnungen().first).first.id);
    expect(await beginn(), (neujahr, 5.0));
  });

  group('der Stand bei Beginn folgt der Ablesung am Tag davor', () {
    test('Tausch nachgetragen, berichtigt und mit der Ablesung gelöscht', () async {
      final id = await lies(1600);
      expect(await beginn(), (neujahr, 1600.0));
      await aendere(id, 1600, neu: 5);
      expect(await beginn(), (neujahr, 5.0));
      await aendere(id, 1600, neu: 7);
      expect(await beginn(), (neujahr, 7.0));
      // Ohne Abrechnung gibt es danach keinen Stand, der an seine Stelle träte.
      await repo.loescheStand(id);
      expect(await beginn(), (neujahr, 7.0));
      await repo.loescheStand(99);
    });

    test('mit einer Abrechnung gilt nach dem Löschen oder Verschieben ihr Endstand', () async {
      await abrechnung(1600);
      var id = await lies(1600, neu: 5);
      expect(await beginn(), (neujahr, 5.0));
      await repo.loescheStand(id);
      expect(await beginn(), (neujahr, 1600.0));
      id = await lies(1600, neu: 5);
      await aendere(id, 1600, neu: 5, am: tag(2026, 12, 30));
      expect(await beginn(), (neujahr, 1600.0));
    });

    test('ein abweichender Endstand geht der Ablesung vor', () async {
      await abrechnung(1600);
      final id = await lies(1590);
      await aendere(id, 1610);
      expect(await beginn(), (neujahr, 1600.0));
      await aendere(id, 1590);
      await aendere(id, 1590, neu: 5);
      expect(await beginn(), (neujahr, 5.0));
      await lies(405, am: tag(2027, 5, 1));
      expect(await verbrauch(), 400);
    });

    test('eine berichtigte Ablesung ohne Abrechnung nimmt den Beginn mit', () async {
      final id = await lies(1600);
      await aendere(id, 1610);
      expect(await beginn(), (neujahr, 1610.0));
    });

    test('ein von Hand gesetzter Beginn und eine nur geänderte Notiz ändern nichts', () async {
      await (db.update(db.zaehler)).write(const ZaehlerCompanion(standBeiBeginn: Value(3)));
      final id = await lies(1600);
      await aendere(id, 1600, neu: 5);
      expect(await beginn(), (neujahr, 3.0));
      await (db.update(db.zaehler)).write(const ZaehlerCompanion(standBeiBeginn: Value(1600)));
      await aendere(id, 1600, neu: 5, notiz: 'nachgesehen');
      expect(await beginn(), (neujahr, 1600.0));
    });

    test('wandert die Ablesung zu einem anderen Zähler, gilt es für beide', () async {
      final gas = await lege('Gas', beginn: neujahr, stand: 1600);
      await abrechnung(1600);
      final id = await lies(1600, neu: 5);
      expect(await beginn(), (neujahr, 5.0));
      await repo.speichereStand(
          zaehlerId: gas, datum: silvester, stand: 1600, neuerStand: 5, id: id);
      expect(await beginn(), (neujahr, 1600.0));
      expect(await beginn(gas), (neujahr, 5.0));
    });

    test('ein Vorrat kennt keinen Tausch', () async {
      final oel = await lege('Heizöl', beginn: neujahr, stand: 1600, vorrat: true);
      await lies(1600, neu: 5, zaehler: oel);
      expect(await beginn(oel), (neujahr, 1600.0));

      // Auch nicht beim Abrechnen und beim Wiederöffnen.
      await (db.update(db.zaehler)..where((z) => z.id.equals(oel)))
          .write(ZaehlerCompanion(abrechnungsbeginn: Value(tag(2026, 1, 1))));
      await repo.speichereAbrechnung(
        zaehlerId: oel,
        von: tag(2026, 1, 1),
        bis: silvester,
        anfangsstand: 1000,
        endstand: 1600,
      );
      expect(await beginn(oel), (neujahr, 1600.0));
      await (db.update(db.zaehler)..where((z) => z.id.equals(oel))).write(ZaehlerCompanion(
        abrechnungsbeginn: Value(tag(2026, 1, 1)),
        standBeiBeginn: const Value(1000),
        abgeschlossenAm: Value(silvester),
      ));
      await repo.oeffneZaehlerWieder(oel);
      expect(await beginn(oel), (neujahr, 1600.0));
    });

    test('scheitert das Mitziehen, bleibt auch die Ablesung aus', () async {
      await db.customStatement('CREATE TRIGGER s BEFORE UPDATE ON zaehler '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
          lies(1600, neu: 5), throwsA(predicate((e) => '$e'.contains('gestört'))));
      expect(await repo.beobachteStaende().first, isEmpty);
    });
  });

  group('einen Befund richtigstellen', () {
    /// Wie in Daten von früher: Der Beginn blieb beim alten Zähler.
    Future<void> altstand() async {
      await lies(1600, neu: 5);
      await (db.update(db.zaehler)).write(const ZaehlerCompanion(standBeiBeginn: Value(1600)));
    }

    test('der Stand bei Beginn, genau einmal', () async {
      await altstand();
      final Tauschbefund befund = (
        zaehlerId: strom,
        abrechnungId: null,
        tauschtag: silvester,
        bisher: 1600,
        richtig: 5,
      );
      expect(await repo.stelleTauschRichtig(befund), true);
      expect(await beginn(), (neujahr, 5.0));
      expect(await repo.stelleTauschRichtig(befund), false);
      await repo.loescheZaehler(strom);
      expect(await repo.stelleTauschRichtig(befund), false);
    });

    test('auch wenn eine Abrechnung mit dem alten Stand gelöscht ist', () async {
      // Der Tausch wurde erst nach der Folgeabrechnung nachgetragen; mit ihrem
      // Löschen gilt wieder ihr Anfangsstand.
      await abrechnung(1600);
      final folge = await abrechnung(2000, anfang: 1600, von: neujahr, bis: tag(2027, 5, 1));
      await (db.update(db.zaehler)).write(ZaehlerCompanion(
        abrechnungsbeginn: Value(tag(2027, 5, 2)),
        standBeiBeginn: const Value(2000),
      ));
      await lies(1600, neu: 5);
      await repo.loescheAbrechnung(folge);
      expect(await beginn(), (neujahr, 1600.0));
      expect(
        await repo.stelleTauschRichtig((
          zaehlerId: strom,
          abrechnungId: null,
          tauschtag: silvester,
          bisher: 1600,
          richtig: 5,
        )),
        true,
      );
      expect(await beginn(), (neujahr, 5.0));
    });

    test('der Anfangsstand der folgenden Abrechnung, sonst nichts', () async {
      await altstand();
      final folge =
          await abrechnung(405, anfang: 1600, von: neujahr, bis: tag(2027, 12, 31));
      final vorher = (await repo.beobachteAbrechnungen().first).single;
      expect(
        await repo.stelleTauschRichtig((
          zaehlerId: strom,
          abrechnungId: folge,
          tauschtag: silvester,
          bisher: 1600,
          richtig: 5,
        )),
        true,
      );
      expect((await repo.beobachteAbrechnungen().first).single, vorher.copyWith(anfangsstand: 5));
      expect(await beginn(), (neujahr, 1600.0));
    });

    test('hat sich der Wert inzwischen geändert, bleibt er', () async {
      await altstand();
      await (db.update(db.zaehler)).write(const ZaehlerCompanion(standBeiBeginn: Value(3)));
      expect(
        await repo.stelleTauschRichtig((
          zaehlerId: strom,
          abrechnungId: null,
          tauschtag: silvester,
          bisher: 1600,
          richtig: 5,
        )),
        false,
      );
      expect(await beginn(), (neujahr, 3.0));
    });
  });
}
