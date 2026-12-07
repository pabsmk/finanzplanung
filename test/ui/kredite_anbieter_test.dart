import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungen_repository.dart';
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

  group('Zahlung geändert', () {
    final stichtag = DateTime.utc(2026, 12, 3);
    late AppDatenbank db;
    late KrediteRepository repo;
    late ZahlungenRepository zahlungen;
    late ProviderContainer c;

    setUp(() {
      db = AppDatenbank(NativeDatabase.memory());
      repo = KrediteRepository(db);
      zahlungen = ZahlungenRepository(db);
      c = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
        planjahrProvider.overrideWithValue(2026),
      ]);
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
      final fertig = Completer<T>();
      final abo = c.listen<T>(anbieter, (_, neu) {
        if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    /// Der Kredit [name] aus der Übersicht, sobald er [passt].
    Future<KreditMitStand> kredit(String name, bool Function(KreditMitStand k) passt) async {
      final liste = await sobald(
        kredituebersichtProvider,
        (AsyncValue<List<KreditMitStand>> w) =>
            w.value?.any((k) => k.zeile.name == name && passt(k)) ?? false,
      );
      return liste.requireValue.firstWhere((k) => k.zeile.name == name && passt(k));
    }

    Future<void> anlegen(String name, {DateTime? erfasstAb}) => repo.speichern(
          KrediteCompanion(
            name: Value(name),
            kreditsumme: const Value(18000),
            zinssatz: const Value(0.049),
            laufzeitMonate: const Value(60),
            ersteRate: Value(DateTime.utc(2024, 4, 15)),
            erfasstAb: Value(erfasstAb),
          ),
        );

    Future<int> zahlung(String kredit, DateTime datum, double betrag,
            {String art = zahlungsartKreditrate}) =>
        db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum, zahlungsart: art, zuordnung: kredit, betrag: betrag));

    Future<void> aendern(int id, String kredit, DateTime datum, double betrag,
            {String art = zahlungsartKreditrate}) =>
        zahlungen.aendern(id,
            kredit: true,
            zuordnung: kredit,
            zahlungsart: art,
            datum: datum,
            betrag: betrag,
            notiz: '');

    bool hatZahlung(KreditMitStand k, {DateTime? datum, double? betrag, bool? sondertilgung}) =>
        k.zahlungen.any((z) =>
            (datum == null || z.datum == datum) &&
            (betrag == null || z.betrag == betrag) &&
            (sondertilgung == null || z.sondertilgung == sondertilgung));

    test('mit „Zahlungen erfasst ab“: Betrag ändert die Restschuld, die Art nur die Raten',
        () async {
      await anlegen('Auto', erfasstAb: DateTime.utc(2026, 10, 1));
      await zahlung('Auto', DateTime.utc(2026, 10, 15), 338.86);
      final november = await zahlung('Auto', DateTime.utc(2026, 11, 15), 338.86);
      final vorher = await kredit('Auto', (k) => k.zahlungen.length == 2);
      expect(vorher.stand.fehlendeRaten, 0);

      await aendern(november, 'Auto', DateTime.utc(2026, 11, 15), 300);
      final weniger = await kredit('Auto', (k) => hatZahlung(k, betrag: 300));
      expect(weniger.stand.restschuldIst, closeTo(vorher.stand.restschuldIst + 38.86, 0.005));

      await aendern(november, 'Auto', DateTime.utc(2026, 11, 15), 338.86,
          art: zahlungsartSondertilgung);
      final sonder = await kredit('Auto', (k) => hatZahlung(k, sondertilgung: true));
      expect(sonder.stand.restschuldIst, closeTo(vorher.stand.restschuldIst, 0.005));
      expect(sonder.stand.fehlendeRaten, vorher.stand.fehlendeRaten + 1);
    });

    test('ohne „Zahlungen erfasst ab“: nur eine Sondertilgung senkt die Restschuld', () async {
      await anlegen('Möbel');
      final oktober = await zahlung('Möbel', DateTime.utc(2026, 10, 15), 338.86);
      final november = await zahlung('Möbel', DateTime.utc(2026, 11, 15), 300);
      final vorher = await kredit('Möbel', (k) => k.zahlungen.length == 2);

      await aendern(oktober, 'Möbel', DateTime.utc(2026, 10, 15), 150);
      final rate = await kredit('Möbel', (k) => hatZahlung(k, betrag: 150));
      expect(rate.stand.restschuldIst, closeTo(vorher.stand.restschuldIst, 0.005));

      await aendern(november, 'Möbel', DateTime.utc(2026, 11, 15), 300,
          art: zahlungsartSondertilgung);
      final sonder = await kredit('Möbel', (k) => hatZahlung(k, sondertilgung: true));
      expect(sonder.stand.restschuldIst, closeTo(vorher.stand.restschuldIst - 300, 0.005));
    });

    test('ein Datum vor „Zahlungen erfasst ab“ oder nach heute zählt nicht mehr', () async {
      await anlegen('Auto', erfasstAb: DateTime.utc(2026, 10, 1));
      final oktober = await zahlung('Auto', DateTime.utc(2026, 10, 15), 338.86);
      await zahlung('Auto', DateTime.utc(2026, 11, 15), 338.86);
      final vorher = await kredit('Auto', (k) => k.zahlungen.length == 2);

      await aendern(oktober, 'Auto', DateTime.utc(2026, 9, 15), 338.86);
      final davor =
          await kredit('Auto', (k) => hatZahlung(k, datum: DateTime.utc(2026, 9, 15)));
      expect(davor.stand.istRaten, closeTo(vorher.stand.istRaten! - 338.86, 0.005));
      expect(davor.stand.restschuldIst, greaterThan(vorher.stand.restschuldIst));

      await aendern(oktober, 'Auto', DateTime.utc(2026, 12, 5), 338.86);
      final danach =
          await kredit('Auto', (k) => hatZahlung(k, datum: DateTime.utc(2026, 12, 5)));
      expect(danach.stand.istRaten, closeTo(davor.stand.istRaten!, 0.005));
      expect(danach.stand.restschuldIst, closeTo(davor.stand.restschuldIst, 0.005));
    });

    test('die Zeilen eines Kredits: nur seine, neueste zuerst, auch nach dem Umbenennen',
        () async {
      await anlegen('Auto', erfasstAb: DateTime.utc(2026, 10, 1));
      await anlegen('Küche');
      final oktober = await zahlung('Auto', DateTime.utc(2026, 10, 15), 338.86);
      final november = await zahlung('Auto', DateTime.utc(2026, 11, 15), 338.86);
      final sonder =
          await zahlung('Auto', DateTime.utc(2026, 11, 20), 1000, art: zahlungsartSondertilgung);
      // Am selben Tag erfasst: Die spätere steht zuerst.
      final nachtrag = await zahlung('Auto', DateTime.utc(2026, 11, 15), 12.5);
      await zahlung('Küche', DateTime.utc(2026, 11, 30), 197.71);
      // Ein gleichnamiger Vertrag gehört nicht dazu.
      await zahlung('Auto', DateTime.utc(2026, 11, 25), 45, art: zahlungsartVertrag);
      final auto =
          await (db.select(db.kredite)..where((k) => k.name.equals('Auto'))).getSingle();

      expect(c.read(kreditzahlungszeilenProvider(auto.id)), isNull);
      final zeilen = await sobald(
          kreditzahlungszeilenProvider(auto.id), (List<ZahlungZeile>? z) => z != null);
      expect(zeilen!.map((z) => z.id), [sonder, nachtrag, november, oktober]);
      expect(c.read(kreditzahlungszeilenProvider(999)), isNull);

      await repo.speichern(
        KrediteCompanion(
          name: const Value('Autokredit'),
          kreditsumme: const Value(18000),
          zinssatz: const Value(0.049),
          laufzeitMonate: const Value(60),
          ersteRate: Value(DateTime.utc(2024, 4, 15)),
          erfasstAb: Value(DateTime.utc(2026, 10, 1)),
        ),
        bisher: auto,
      );
      // Kredite und Zahlungen melden sich nacheinander; dazwischen passt kein Name.
      final umbenannt = await sobald(
          kreditzahlungszeilenProvider(auto.id),
          (List<ZahlungZeile>? z) =>
              z != null && z.isNotEmpty && z.every((e) => e.zuordnung == 'Autokredit'));
      expect(umbenannt!.map((z) => z.id), [sonder, nachtrag, november, oktober]);
    });
  });
}
