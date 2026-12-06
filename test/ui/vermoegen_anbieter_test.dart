import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/domain/vermoegen/jahresendstand.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late VermoegenRepository repo;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = VermoegenRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  /// Die Anbieter mit festem [stichtag].
  ProviderContainer anbieter(DateTime stichtag) => container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
      ]);

  /// Der Wert von [anbieter], sobald er [passt] – alles kommt als Strom aus
  /// der Datenbank und damit erst nach dem Schreiben an.
  Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
    final fertig = Completer<T>();
    final abo = container!.listen<T>(anbieter, (_, neu) {
      if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<void> position(String art, double stand, {bool liquide = false}) =>
      repo.speicherePosition(VermoegenspositionenCompanion.insert(
        bezeichnung: '$art ${stand.round()}',
        art: art,
        stand: stand,
        liquide: Value(liquide),
      ));

  Future<void> sparziel(double gespart) => repo.speichereSparziel(SparzieleCompanion.insert(
        name: 'Ziel ${gespart.round()}',
        zielbetrag: 5000,
        bereitsGespart: Value(gespart),
      ));

  Future<void> kredit() async {
    final kredite = KrediteRepository(db);
    await kredite.speichern(KrediteCompanion(
      name: const Value('Auto'),
      kreditsumme: const Value(18000),
      zinssatz: const Value(0.049),
      laufzeitMonate: const Value(60),
      ersteRate: Value(DateTime.utc(2024, 4, 15)),
    ));
    // Eine Sondertilgung nach dem Jahresende zählt für den 31.12. nicht.
    await kredite.zahlungErfassen(
      kredit: 'Auto',
      datum: DateTime.utc(2027, 1, 1),
      betrag: 500,
      sondertilgung: true,
    );
  }

  group('Werte von jetzt', () {
    test('die Art der Girokonten ist die aus der Liste', () {
      expect(artGirokonto, 'Girokonto');
    });

    test('ohne Positionen und Sparziele: 0, und Kontostand und Sparziele leer', () async {
      anbieter(DateTime.utc(2026, 12, 6));
      final werte = (await sobald(aktuelleStandwerteProvider, (w) => w.hasValue)).requireValue;
      expect(werte, (vermoegen: 0.0, liquide: 0.0, kontostand: null, sparziele: null));
    });

    test('Summen aus Positionen und Sparzielen', () async {
      await position('Girokonto', 2315.87, liquide: true);
      await position('Girokonto', 400);
      await position('Tagesgeld', 12000, liquide: true);
      await position('Sachwerte', 14500);
      await sparziel(800);
      await sparziel(1250.5);
      anbieter(DateTime.utc(2026, 12, 6));

      final werte = (await sobald(
        aktuelleStandwerteProvider,
        (AsyncValue<Standwerte> w) => w.value?.sparziele != null,
      ))
          .requireValue;
      expect(werte.vermoegen, closeTo(29215.87, 0.001));
      expect(werte.liquide, closeTo(14315.87, 0.001));
      expect(werte.kontostand, closeTo(2715.87, 0.001));
      expect(werte.sparziele, 2050.5);
    });

    test('ohne Girokonto bleibt der Kontostand leer', () async {
      await position('Tagesgeld', 12000, liquide: true);
      anbieter(DateTime.utc(2026, 12, 6));
      final werte = (await sobald(
        aktuelleStandwerteProvider,
        (AsyncValue<Standwerte> w) => (w.value?.vermoegen ?? 0) > 0,
      ))
          .requireValue;
      expect(werte, (vermoegen: 12000.0, liquide: 12000.0, kontostand: null, sparziele: null));
    });
  });

  group('Lage zum Jahresende', () {
    Future<Jahresendstand> lage(bool Function(Jahresendstand j) passt) =>
        sobald(jahresendstandProvider, passt);

    test('solange etwas lädt, keine', () {
      final c = anbieter(DateTime.utc(2027, 1, 2));
      final j = c.read(jahresendstandProvider);
      expect((j.lage, j.planjahr, j.dezemberstand), (Jahresendlage.keine, null, null));
    });

    test('ohne Positionen, Kredite und Sparziele keine', () async {
      anbieter(DateTime.utc(2027, 1, 2));
      final j = await lage((j) => j.planjahr != null);
      expect((j.lage, j.planjahr, j.dezemberstand), (Jahresendlage.keine, 2026, null));
    });

    test('festhalten, dann prüfen, dann nichts mehr', () async {
      await sparziel(300);
      anbieter(DateTime.utc(2027, 1, 2));
      expect((await lage((j) => j.planjahr != null)).lage, Jahresendlage.festhalten);

      await repo.halteJahresendstandFest(
          jahr: 2026, vermoegen: 1, schulden: 0, am: DateTime.utc(2027, 1, 2));
      final pruefen = await lage((j) => j.lage == Jahresendlage.pruefen);
      expect(pruefen.dezemberstand!.monat, DateTime.utc(2026, 12, 31));
      expect(pruefen.dezemberstand!.automatischAm, DateTime.utc(2027, 1, 2));

      await repo.speichereStand(
          monat: DateTime.utc(2026, 12, 31), vermoegen: 1, schulden: 0);
      final geprueft = await lage((j) => j.dezemberstand?.automatischAm == null);
      expect(geprueft.lage, Jahresendlage.keine);
      expect(geprueft.dezemberstand, isNotNull);
    });

    test('ein Kredit allein ist schon etwas festzuhalten', () async {
      await kredit();
      anbieter(DateTime.utc(2026, 12, 31));
      expect((await lage((j) => j.planjahr != null)).lage, Jahresendlage.festhalten);
    });

    test('vor dem 31.12. keine', () async {
      await position('Girokonto', 100);
      anbieter(DateTime.utc(2026, 12, 30));
      final j = await lage((j) => j.planjahr != null);
      expect(j.lage, Jahresendlage.keine);
    });
  });

  group('von selbst festhalten', () {
    test('fällig im Jahr nach dem Planjahr – mit den Werten von jetzt und den Schulden zum '
        '31.12.', () async {
      await position('Girokonto', 2315.87, liquide: true);
      await position('Depot / ETF', 20000);
      await sparziel(800);
      await kredit();
      anbieter(DateTime.utc(2027, 1, 2));

      final vorhaben = (await sobald(faelligerJahresendstandProvider, (v) => v != null))!;
      final schulden = (await sobald(
        restschuldZumTagProvider(DateTime.utc(2026, 12, 31)),
        (AsyncValue<double> w) => w.hasValue,
      ))
          .requireValue;
      final heute = (await sobald(
        restschuldZumTagProvider(DateTime.utc(2027, 1, 2)),
        (AsyncValue<double> w) => w.hasValue,
      ))
          .requireValue;
      expect(vorhaben.jahr, 2026);
      expect(vorhaben.werte.vermoegen, closeTo(22315.87, 0.001));
      expect(vorhaben.werte.liquide, 2315.87);
      expect(vorhaben.werte.kontostand, 2315.87);
      expect(vorhaben.werte.sparziele, 800);
      expect(schulden, greaterThan(0));
      expect(vorhaben.schulden, schulden);
      // Die Sondertilgung am 1.1. zählt für den 31.12. nicht mit.
      expect(heute, closeTo(schulden - 500, 0.005));
    });

    test('nach dem Festhalten nicht mehr fällig', () async {
      await position('Girokonto', 100);
      anbieter(DateTime.utc(2027, 1, 2));
      final vorhaben = (await sobald(faelligerJahresendstandProvider, (v) => v != null))!;

      await repo.halteJahresendstandFest(
        jahr: vorhaben.jahr,
        vermoegen: vorhaben.werte.vermoegen,
        schulden: vorhaben.schulden,
        liquide: vorhaben.werte.liquide,
        kontostand: vorhaben.werte.kontostand,
        sparziele: vorhaben.werte.sparziele,
        am: DateTime.utc(2027, 1, 2),
      );
      expect(await sobald(faelligerJahresendstandProvider, (v) => v == null), isNull);
      expect(
        (await sobald(jahresendstandProvider, (j) => j.lage == Jahresendlage.pruefen))
            .dezemberstand!
            .kontostand,
        100,
      );
    });

    test('am 31.12. selbst, ohne etwas festzuhalten und solange etwas lädt nicht fällig',
        () async {
      var c = anbieter(DateTime.utc(2027, 1, 2));
      // Gelesen, bevor irgendetwas geladen ist.
      expect(c.read(faelligerJahresendstandProvider), isNull);
      await sobald(einstellungenProvider, (w) => w.hasValue);
      await sobald(vermoegenspositionenProvider, (w) => w.hasValue);
      await sobald(kredituebersichtProvider, (w) => w.hasValue);
      expect(c.read(faelligerJahresendstandProvider), isNull);
      c.dispose();

      await position('Girokonto', 100);
      c = anbieter(DateTime.utc(2026, 12, 31));
      await sobald(jahresendstandProvider, (j) => j.lage == Jahresendlage.festhalten);
      expect(c.read(faelligerJahresendstandProvider), isNull);
    });

    test('ein gemerktes Planjahr ist nicht mehr fällig', () async {
      await position('Girokonto', 100);
      await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      final c = anbieter(DateTime.utc(2027, 1, 2));
      await sobald(jahresendstandProvider, (j) => j.lage == Jahresendlage.festhalten);
      expect(c.read(faelligerJahresendstandProvider), isNull);
    });
  });
}
