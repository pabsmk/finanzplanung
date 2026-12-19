import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

void main() {
  testWidgets('offene Importzeilen eines Kontos bis zu einem Tag', (tester) async {
    final (_, k) = await starteBeispielhaushalt(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
    final abo = container.listen(kontoimportProvider, (_, _) {});
    await tester.pumpAndSettle();
    final u = container.read(kontoimportProvider).requireValue;
    abo.close();

    final anfang = DateTime.utc(2026);
    int bis(int tag, {int? konto, DateTime? ab}) => offeneImportzeilen(u,
        kontoId: konto ?? k.giro, ab: ab ?? anfang, bis: DateTime.utc(2026, 11, tag));
    expect(bis(19), 4);
    expect(bis(18), 4);
    expect(bis(17), 3);
    expect(bis(16), 1);
    expect(bis(15), 0);
    expect(bis(19, ab: DateTime.utc(2026, 11, 18)), 1);
    expect(bis(19, ab: DateTime.utc(2026, 11, 17)), 3);
    expect(offeneImportzeilen(u, kontoId: k.giro, ab: null, bis: DateTime.utc(2026, 11, 19)), 4);
    expect(bis(19, konto: k.haushalt), 0);
    expect(bis(19, konto: k.visa), 0);

    // Die Hausrat-Zeile vom 18.11. gilt als bereits erfasst und zählt nicht.
    final hausrat = u.zeilen.singleWhere((z) => z.zeile.verwendungszweck.contains('Hausrat'));
    expect(hausrat.bereitsErfasst, isTrue);
    expect(hausrat.konto?.id, k.giro);

    await beendeApp(tester);
  });

  group('offene Importzeilen je Konto', () {
    late AppDatenbank db;
    ProviderContainer? container;

    setUp(() => db = AppDatenbank(NativeDatabase.memory()));
    tearDown(() async {
      container?.dispose();
      container = null;
      await db.close();
    });

    ProviderContainer mit([List<Override> ueberschreiben = const []]) =>
        container = ProviderContainer(overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(beispielStichtag),
          ...ueberschreiben,
        ]);

    Future<AsyncValue<Map<int, List<ImportierteBuchung>>>> lesen(ProviderContainer c) async {
      final abo = c.listen(importzeilenJeKontoProvider, (_, _) {});
      addTearDown(abo.close);
      for (var i = 0; i < 200 && c.read(importzeilenJeKontoProvider).isLoading; i++) {
        await pumpEventQueue();
      }
      return c.read(importzeilenJeKontoProvider);
    }

    test('nach Buchungstag und id, ohne die bereits erfasste Zeile', () async {
      final k = await legeBeispielhaushaltAn(db);
      final je = (await lesen(mit())).requireValue;
      expect(je.keys, [k.giro]);
      expect([for (final z in je[k.giro]!) z.zeile.verwendungszweck], [
        'Baeckerei Korn Filiale 3',
        'Tankstelle Nord Kartenzahlung',
        'Ruecklastschrift Fitnessstudio Aktiv',
        'Muster Telekom Mobilfunk 11/2026',
      ]);
      final summe = je[k.giro]!.fold<int>(0, (n, z) => n + (z.zeile.betrag * 100).round());
      expect(summe, -5509);
    });

    test('eine Zeile ohne Konto steht beim Konto aus der Umstellung', () async {
      final frueh = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 11, 3),
            verwendungszweck: 'Alte Zeile',
            betrag: -12,
          ));
      final spaet = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 11, 2),
            verwendungszweck: 'Noch ältere Zeile',
            betrag: -3,
            kontoId: const Value(1),
          ));
      final je = (await lesen(mit())).requireValue;
      expect([for (final z in je[1]!) z.zeile.id], [spaet, frueh]);
    });

    test('lädt, solange der Kontoimport lädt, und reicht seinen Fehler weiter', () async {
      final nie = StreamController<List<ImportZeile>>();
      addTearDown(() => unawaited(nie.close()));
      final c = mit([importzeilenProvider.overrideWith((ref) => nie.stream)]);
      final abo = c.listen(importzeilenJeKontoProvider, (_, _) {});
      addTearDown(abo.close);
      for (var i = 0; i < 50; i++) {
        await pumpEventQueue();
      }
      expect(c.read(importzeilenJeKontoProvider), isA<AsyncLoading<Object?>>());
      c.dispose();

      final f = mit([
        importzeilenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      final wert = await lesen(f);
      expect(wert.hasError, isTrue);
      expect(wert.error, isA<StateError>());
    });
  });
}
