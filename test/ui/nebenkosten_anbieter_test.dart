// Die Beträge nach § 35a der laufenden Abrechnung und was davon festgehalten ist.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'steuerumgebung.dart';

void main() {
  late Steuerumgebung u;
  late NebenkostenRepository repo;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
    repo = NebenkostenRepository(u.db);
  });
  tearDown(() => u.schliesse());

  Future<Paragraf35aStand> stand() {
    u.starte();
    return u.wert(paragraf35aStandProvider);
  }

  Future<void> festhalten() async {
    final s = await stand();
    await repo.halteParagraf35aFest(
      betraege: s.betraege,
      steuerjahr: 2026,
      am: tag(2026, 12, 3),
    );
  }

  test('ohne Abrechnung gibt es nichts, auch kein fehlendes Jahr', () async {
    final s = await stand();
    expect([...s.betraege, ...s.belege, ...s.abweichungen, ...s.ohneBeleg], isEmpty);
    expect(s.zugang, isNull);
    expect((s.festgehalten, s.ohneJahr), (false, false));
  });

  test('Beträge ohne Zugang haben kein Steuerjahr, mit Zugang schon', () async {
    await u.abrechnung(haushaltsnah: 200, handwerker: 100);
    var s = await stand();
    expect(s.betraege, [
      (art: Paragraf35a.haushaltsnah, betrag: 200.0),
      (art: Paragraf35a.handwerker, betrag: 100.0),
    ]);
    expect((s.ohneJahr, s.festgehalten), (true, false));
    // Vor dem Festhalten ist kein fehlender Beleg ein Befund.
    expect([...s.abweichungen, ...s.ohneBeleg], isEmpty);

    await repo.speichereEckdaten(
        NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 14))));
    s = await stand();
    expect((s.ohneJahr, s.zugang), (false, tag(2026, 11, 14)));
  });

  test('festgehalten: Belege, Tag und keine Abweichung', () async {
    await u.abrechnung(haushaltsnah: 200, handwerker: 100, zugang: tag(2026, 11, 14));
    await festhalten();
    final s = await stand();
    expect((s.festgehalten, s.festgehaltenAm, s.ohneJahr), (true, tag(2026, 12, 3), false));
    expect([for (final b in s.belege) (b.beschreibung, b.betrag)], unorderedEquals([
      (belegtexte35a(Paragraf35a.haushaltsnah).beschreibung, 200.0),
      (belegtexte35a(Paragraf35a.handwerker).beschreibung, 100.0),
    ]));
    expect([...s.abweichungen, ...s.ohneBeleg], isEmpty);
  });

  test('eine geänderte Abrechnung weicht je Art ab, auch wenn dort nichts mehr steht', () async {
    await u.abrechnung(haushaltsnah: 200, handwerker: 100, zugang: tag(2026, 11, 14));
    await festhalten();
    final positionen = await repo.beobachtePositionen().first;
    await repo.speicherePosition(
      const NebenkostenpositionenCompanion(kostenHaus: Value(200.01)),
      id: positionen.first.id,
    );
    final abweichung = (await stand()).abweichungen.single;
    expect((abweichung.art, abweichung.beleg), (Paragraf35a.haushaltsnah, 200));
    expect(abweichung.abrechnung, closeTo(200.01, 1e-9));

    await repo.loeschePosition(positionen.last.id);
    final s = await stand();
    expect([for (final a in s.abweichungen) (a.art, a.abrechnung > 0)],
        [(Paragraf35a.haushaltsnah, true), (Paragraf35a.handwerker, false)]);
    expect(s.ohneBeleg, isEmpty);
  });

  test('ein gelöschter Beleg: der Betrag steht ohne Beleg da, nicht als Abweichung', () async {
    await u.abrechnung(haushaltsnah: 200, handwerker: 100, zugang: tag(2026, 11, 14));
    await festhalten();
    await (u.db.delete(u.db.steuerbelege)..where((b) => b.betrag.equals(100))).go();
    var s = await stand();
    expect(s.ohneBeleg, [(art: Paragraf35a.handwerker, betrag: 100.0)]);
    expect(s.abweichungen, isEmpty);

    await u.db.delete(u.db.steuerbelege).go();
    s = await stand();
    expect((s.festgehalten, s.ohneBeleg.length), (true, 2));
  });

  test('ohne lesbares Planjahr gibt es einen Fehler und kein endloses Laden', () async {
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    await u.db.setzeEinstellung(Einstellung.planjahr, 'abc');
    u.starte();
    expect(await u.fehler(paragraf35aStandProvider),
        isA<PlanjahrUnlesbar>().having((f) => f.wert, 'wert', 'abc'));
  });

  test('nicht lesbare Einstellungen sind ein Fehler und kein endloses Laden', () async {
    u.starte(dazu: [
      einstellungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    ]);
    expect(await u.fehler(paragraf35aStandProvider), isA<StateError>());
  });

  test('auch die Abrechnung selbst meldet das unlesbare Planjahr und die Einstellungen', () async {
    await u.abrechnung(haushaltsnah: 200);
    await u.db.setzeEinstellung(Einstellung.planjahr, 'abc');
    u.starte();
    expect(await u.fehler(nebenkostenProvider),
        isA<PlanjahrUnlesbar>().having((f) => f.wert, 'wert', 'abc'));
    u.starte(dazu: [
      einstellungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    ]);
    expect(await u.fehler(nebenkostenProvider), isA<StateError>());
  });

  group('die Steuerermäßigung rechnet mit den Sätzen des Steuerjahres, in dem sie zählt:', () {
    // Handwerker: 20 % für 2026, 15 % für 2027.
    const mit2026 = 100.08;
    const mit2027 = 91.08;

    Future<double> ermaessigung({List<Override> dazu = const []}) async {
      await u.db.setzeEinstellung(Einstellung.planjahr, '2027');
      u.starte(stichtag: tag(2027, 3, 10), dazu: dazu);
      return (await u.wert(nebenkostenProvider)).ergebnis.steuerermaessigung;
    }

    Future<void> abrechnung([DateTime? zugang]) =>
        u.abrechnung(haushaltsnah: 320.40, handwerker: 180, zugang: zugang);

    test('im Jahr des Zugangs, auch wenn das Planjahr weiter ist', () async {
      await abrechnung(tag(2026, 10, 15));
      expect(await ermaessigung(), mit2026);
    });

    test('ohne Zugang im Planjahr', () async {
      await abrechnung();
      expect(await ermaessigung(), mit2027);
    });

    test('festgehalten im Jahr der Belege, nicht des Zugangs', () async {
      await abrechnung(tag(2027, 1, 15));
      expect(await ermaessigung(), mit2027);
      final s = await u.wert(paragraf35aStandProvider);
      await repo.halteParagraf35aFest(
        betraege: s.betraege,
        steuerjahr: 2026,
        am: tag(2027, 3, 10),
      );
      expect(await ermaessigung(), mit2026);
    });

    test('sind die festgehaltenen Belege nicht lesbar, im Jahr des Zugangs', () async {
      await abrechnung(tag(2026, 10, 15));
      final kaputt = Future<void>.error(StateError('nicht lesbar'))..ignore();
      final repository = GehaltenesNebenkostenRepository(u.db, 'festgehaltene Belege', kaputt);
      expect(
        await ermaessigung(dazu: [nebenkostenRepositoryProvider.overrideWithValue(repository)]),
        mit2026,
      );
    });
  });

  for (final quelle in ['eckdaten', 'positionen', 'festgehaltene Belege']) {
    test('solange „$quelle“ lädt, gibt es keinen Stand', () async {
      await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      final frei = Completer<void>();
      u.starte(dazu: [
        nebenkostenRepositoryProvider
            .overrideWithValue(GehaltenesNebenkostenRepository(u.db, quelle, frei.future)),
      ]);
      final abo = u.container.listen(paragraf35aStandProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((abo.read().isLoading, abo.read().hasValue), (true, false));
      frei.complete();
      expect((await u.wert(paragraf35aStandProvider)).betraege.single.betrag, 200);
    });
  }
}
