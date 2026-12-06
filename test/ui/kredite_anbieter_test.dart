import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Restschuld zu einem Tag', () {
    final stichtag = DateTime.utc(2026, 12, 3);
    late AppDatenbank db;
    late KrediteRepository repo;
    late ProviderContainer c;

    setUp(() {
      db = AppDatenbank(NativeDatabase.memory());
      repo = KrediteRepository(db);
      c = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
      ]);
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    /// Der Wert von [anbieter], sobald er [passt] – Kredite und Zahlungen
    /// kommen als Strom aus der Datenbank.
    Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
      final fertig = Completer<T>();
      final abo = c.listen<T>(anbieter, (_, neu) {
        if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    Future<double> restschuld(DateTime tag, {bool Function(double)? passt}) async =>
        (await sobald(
          restschuldZumTagProvider(tag),
          (AsyncValue<double> w) => w.hasValue && (passt?.call(w.requireValue) ?? true),
        ))
            .requireValue;

    Future<void> kredite() async {
      await repo.speichern(KrediteCompanion(
        name: const Value('Auto'),
        kreditsumme: const Value(18000),
        zinssatz: const Value(0.049),
        laufzeitMonate: const Value(60),
        ersteRate: Value(DateTime.utc(2024, 4, 15)),
      ));
      // Einer mit erfassten Zahlungen: Bei ihm zählt jede Rate.
      await repo.speichern(KrediteCompanion(
        name: const Value('Küche'),
        kreditsumme: const Value(6000),
        zinssatz: const Value(0.059),
        laufzeitMonate: const Value(36),
        ersteRate: Value(DateTime.utc(2026, 1, 15)),
        erfasstAb: Value(DateTime.utc(2026, 1, 1)),
      ));
      for (var monat = 1; monat <= 11; monat++) {
        await repo.zahlungErfassen(
          kredit: 'Küche',
          datum: DateTime.utc(2026, monat, 15),
          betrag: 182.07,
          sondertilgung: false,
        );
      }
    }

    test('ohne Kredite 0', () async {
      expect(await restschuld(stichtag), 0);
      expect(await restschuld(DateTime.utc(2026, 11, 30)), 0);
    });

    test('für den Stichtag dieselbe Summe wie in der Übersicht der Kredite', () async {
      await kredite();
      final uebersicht = (await sobald(
        kredituebersichtProvider,
        (AsyncValue<List<KreditMitStand>> w) => (w.value?.length ?? 0) == 2,
      ))
          .requireValue;
      final summe = uebersicht.fold(0.0, (s, k) => s + k.stand.restschuldIst);

      expect(summe, greaterThan(0));
      expect(await restschuld(stichtag, passt: (r) => r > 0), summe);
    });

    test('Zahlungen nach dem Tag ändern nichts', () async {
      await kredite();
      final ende = DateTime.utc(2026, 11, 30);
      final vorher = await restschuld(ende, passt: (r) => r > 0);
      final heuteVorher = await restschuld(stichtag, passt: (r) => r > 0);

      await repo.zahlungErfassen(
        kredit: 'Auto',
        datum: DateTime.utc(2026, 12, 2),
        betrag: 1000,
        sondertilgung: true,
      );
      final heute = await restschuld(stichtag, passt: (r) => r != heuteVorher);
      expect(heute, closeTo(heuteVorher - 1000, 0.005));
      expect(await restschuld(ende), vorher);
    });

    test('ein Tag mit Uhrzeit zählt als ganzer Tag', () async {
      await kredite();
      final ganz = await restschuld(DateTime.utc(2026, 11, 15), passt: (r) => r > 0);
      expect(await restschuld(DateTime(2026, 11, 15, 8), passt: (r) => r > 0), ganz);
    });
  });
}
