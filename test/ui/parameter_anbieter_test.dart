import 'dart:async';

import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

/// Ein Repository, dessen Parameter sich nicht lesen lassen.
class _Unlesbar extends EinstellungenRepository {
  _Unlesbar(super.db);

  @override
  Stream<List<ParameterwertZeile>> beobachteParameter() =>
      Stream.error(StateError('database is locked'));
}

void main() {
  late AppDatenbank db;
  ProviderContainer? container;
  final n = neuestesParameterjahr;
  // Je Schlüssel der jüngste gelieferte Wert: Eine spätere Lieferung darf nur
  // einzelne Werte bestätigen.
  final geliefert = {
    for (final l in parameterlieferungen)
      for (final w in l.jahre[n] ?? const <GelieferterWert>[]) w.schluessel: w,
  }.values.toList();
  final vorlaeufig = geliefert.where((w) => w.vorlaeufig).length;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  ProviderContainer anbieter({List<Override> overrides = const []}) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWith((ref) => db),
        ...overrides,
      ]);

  Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
    final fertig = Completer<T>();
    final abo = container!.listen<T>(anbieter, (_, neu) {
      if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  group('parameterjahresstandProvider', () {
    test('zählt die Stände eines Jahres und die vorläufigen darunter', () async {
      anbieter();
      expect(
        await sobald(parameterjahresstandProvider(n), (p) => p != null),
        (anzahl: geliefert.length, vorlaeufig: vorlaeufig),
      );
      expect(container!.read(parameterjahresstandProvider(2026)),
          (anzahl: steuerparameter2026.length, vorlaeufig: 0));
      expect(container!.read(parameterjahresstandProvider(n + 1)), (anzahl: 0, vorlaeufig: 0));
    });

    test('ein geänderter vorläufiger Wert zählt nicht mehr als vorläufig', () async {
      final erster = geliefert.firstWhere((w) => w.vorlaeufig, orElse: () => geliefert.first);
      await db.customStatement('UPDATE parameterwerte SET wert = wert + 1 '
          "WHERE schluessel = '${erster.schluessel}' AND gueltig_ab_jahr = $n");
      anbieter();
      final p = await sobald(parameterjahresstandProvider(n), (p) => p != null);
      expect(p!.vorlaeufig, erster.vorlaeufig ? vorlaeufig - 1 : vorlaeufig);
    });

    test('vorläufig nach eigener Lieferung, ohne Bezug zur Marke', () async {
      final eigene = [
        parameterlieferungen.first,
        Parameterlieferung(nummer: 2, jahre: {
          n: [
            for (final w in geliefert)
              GelieferterWert(w.schluessel, w.wert, w.hinweis, vorlaeufig: true),
          ],
        }),
      ];
      anbieter(overrides: [parameterlieferungenProvider.overrideWithValue(eigene)]);
      expect(await sobald(parameterjahresstandProvider(n), (p) => p != null),
          (anzahl: geliefert.length, vorlaeufig: geliefert.length));
    });

    test('null, solange die Werte laden, neu laden oder nicht zu lesen sind', () async {
      anbieter();
      expect(container!.read(parameterjahresstandProvider(n)), isNull);
      await sobald(parameterjahresstandProvider(n), (p) => p != null);

      // Wie nach einem Wechsel der Datenbank: Der Strom lädt neu und behält
      // dabei den alten Wert.
      container!.invalidate(einstellungenRepositoryProvider);
      expect(container!.read(parameterjahresstandProvider(n)), isNull);
      expect(await sobald(parameterjahresstandProvider(n), (p) => p != null), isNotNull);
      container!.dispose();

      anbieter(overrides: [
        einstellungenRepositoryProvider.overrideWith((ref) => _Unlesbar(db)),
      ]);
      await sobald(parameteruebersichtFuerProvider(n), (u) => u.hasError);
      expect(container!.read(parameterjahresstandProvider(n)), isNull);
    });
  });

  group('parameterjahrProvider', () {
    test('ohne Stand und vorläufig für das gerechnete Jahr; persönliche zählen nicht', () async {
      await db.customStatement(
          "DELETE FROM parameterwerte WHERE schluessel IN ('P_GFB', 'P_KiSt') "
          'AND gueltig_ab_jahr = $n');
      anbieter();
      final p = (await sobald(parameterjahrProvider(n), (p) => p.hasValue)).requireValue;
      final sachlich = parameterkatalog.keys.where((k) => !persoenlicheParameter.contains(k));
      expect(p.anzahl, sachlich.length);
      expect(p.ohneStand, 1);
      expect(p.stand, n);
      expect(p.satz.wert('P_GFB'), 12348);
      final geloescht = {'P_GFB', 'P_KiSt'};
      expect(p.vorlaeufig,
          geliefert.where((w) => w.vorlaeufig && !geloescht.contains(w.schluessel)).length);
      expect(parameterZusatz(n, p), '1 Parameter ohne Stand $n – prüfen');

      final spaeter = container!.read(parameterjahrProvider(n + 1)).requireValue;
      expect(spaeter.ohneStand, spaeter.anzahl);
      expect(parameterZusatz(n + 1, spaeter), 'Parameter Stand $n – für ${n + 1} prüfen');

      final frueher = container!.read(parameterjahrProvider(2025)).requireValue;
      expect(parameterZusatz(2025, frueher), 'Parameter Stand 2026 – für 2025 prüfen');
    });

    test('Fehler der Quelle werden weitergegeben', () async {
      anbieter(overrides: [
        einstellungenRepositoryProvider.overrideWith((ref) => _Unlesbar(db)),
      ]);
      expect((await sobald(parameterjahrProvider(n), (p) => p.hasError)).hasError, isTrue);
    });
  });

  group('Übersichten', () {
    test('Stand je Jahr mit Herkunft und gelieferten Wert', () async {
      await db.customStatement('UPDATE parameterwerte SET wert = 0.08 '
          "WHERE schluessel = 'P_KiSt' AND gueltig_ab_jahr = 2026");
      anbieter();
      final staende =
          (await sobald(parameteruebersichtFuerProvider(2026), (u) => u.hasValue)).requireValue;
      final kiSt = staende.singleWhere((s) => s.gueltig.schluessel == 'P_KiSt');
      expect(kiSt.herkunft, Parameterherkunft.eigen);
      expect(kiSt.geliefert!.wert, 0.09);
      expect(kiSt.jahr, 2026);
      expect(kiSt.einheit, Parametereinheit.prozent);
      expect(kiSt.staende.map((s) => s.gueltigAbJahr), [2026, n]);

      final imJahr = container!.read(parameteruebersichtFuerProvider(n)).requireValue;
      final gfb = imJahr.singleWhere((s) => s.gueltig.schluessel == 'P_GFB');
      final gfbGeliefert = geliefert.singleWhere((w) => w.schluessel == 'P_GFB');
      expect(gfb.gueltig.gueltigAbJahr, n);
      expect(gfb.herkunft,
          gfbGeliefert.vorlaeufig ? Parameterherkunft.vorlaeufig : Parameterherkunft.geliefert);
    });

    test('die Jahresübersicht lädt auch beim Neuladen', () async {
      anbieter();
      final u = await sobald(parameterjahresuebersichtProvider(n), (u) => u.hasValue);
      expect(u.requireValue.zeilen, hasLength(parameterkatalog.length));
      expect(u.requireValue.anzahl(Vergleichsstatus.vorlaeufig), vorlaeufig);

      container!.invalidate(einstellungenRepositoryProvider);
      expect(container!.read(parameterjahresuebersichtProvider(n)).hasValue, isFalse);
      await sobald(parameterjahresuebersichtProvider(n), (u) => u.hasValue);
    });
  });
}
