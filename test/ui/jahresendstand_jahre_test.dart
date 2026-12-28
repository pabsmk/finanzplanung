import 'dart:async';

import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/domain/vermoegen/jahresendstand.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

/// Lage und Festhalten zum Jahresende hängen auch an den abgeschlossenen
/// Jahren. Solange die nicht zu lesen sind, weiß die App nicht, ob das
/// Planjahr schon archiviert ist – dann hält sie nichts fest und erinnert an
/// nichts.
void main() {
  late AppDatenbank db;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await VermoegenRepository(db).speicherePosition(VermoegenspositionenCompanion.insert(
      bezeichnung: 'Girokonto',
      art: 'Girokonto',
      stand: 100,
    ));
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(DateTime.utc(2027, 1, 2)),
    ]);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// Wartet, bis [anbieter] einen Wert geliefert hat.
  Future<void> geladen<T>(ProviderListenable<AsyncValue<T>> anbieter) {
    final fertig = Completer<void>();
    final abo = container.listen<AsyncValue<T>>(anbieter, (_, neu) {
      if (neu.hasValue && !fertig.isCompleted) fertig.complete();
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  /// Alles, was Lage und Festhalten sonst brauchen, ist geladen.
  Future<void> allesAndereGeladen() async {
    await geladen(einstellungenProvider);
    await geladen(vermoegenspositionenProvider);
    await geladen(sparzieluebersichtProvider);
    await geladen(kredituebersichtProvider);
    await geladen(vermoegensstaendeProvider);
    await geladen(aktuelleStandwerteProvider);
    await geladen(restschuldZumTagProvider(DateTime.utc(2026, 12, 31)));
  }

  test('sind die abgeschlossenen Jahre zu lesen, ist der Stand fällig', () async {
    final lage = container.listen(jahresendstandProvider, (_, _) {});
    final faellig = container.listen(faelligerJahresendstandProvider, (_, _) {});
    addTearDown(lage.close);
    addTearDown(faellig.close);
    await allesAndereGeladen();
    final uhr = Stopwatch()..start();
    while (faellig.read() == null) {
      if (uhr.elapsed >= const Duration(seconds: 20)) {
        fail('Darauf hat der Test vergeblich gewartet.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(lage.read().lage, Jahresendlage.festhalten);
    expect(faellig.read()!.jahr, 2026);
  });

  test('sind die abgeschlossenen Jahre nicht zu lesen, keine Lage und nichts fällig', () async {
    await db.customStatement('DROP TABLE jahre');
    final lage = container.listen(jahresendstandProvider, (_, _) {});
    final faellig = container.listen(faelligerJahresendstandProvider, (_, _) {});
    addTearDown(lage.close);
    addTearDown(faellig.close);
    await allesAndereGeladen();
    // Die Tabelle wird gelesen und scheitert.
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(lage.read().lage, Jahresendlage.keine);
    expect(lage.read().planjahr, isNull);
    expect(faellig.read(), isNull);
  });
}
