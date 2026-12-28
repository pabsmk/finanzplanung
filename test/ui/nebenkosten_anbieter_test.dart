// Die Abrechnungen der Nebenkosten: welche zählt, welche zu sehen ist, die Summen und
// was von den Beträgen nach § 35a festgehalten ist.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart'
    show erledigteTermineProvider, erledigteTermineRepositoryProvider;
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'steuerumgebung.dart';

/// Merkt sich jeden Strom, der gelesen wird.
final class _GeleseneStroeme extends ProviderObserver {
  final alle = <Object>{};

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    if (context.provider case final StreamProvider<Object?> strom) alle.add(strom);
  }
}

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
    return u.wert(paragraf35aStandProvider(1));
  }

  Future<void> festhalten() async {
    final s = await stand();
    await repo.halteParagraf35aFest(
      eckdatenId: 1,
      betraege: s.betraege,
      steuerjahr: 2026,
      am: tag(2026, 12, 3),
    );
  }

  test('ohne Abrechnung gibt es nichts, auch kein fehlendes Jahr', () async {
    u.starte();
    expect(await u.wert(paragraf35aStaendeProvider), isEmpty);
    expect((await u.wert(nebenkostenuebersichtProvider)).leer, isTrue);
    expect(await u.wert(laufendeNebenkostenProvider), isNull);
    expect(await u.fehler(paragraf35aStandProvider(1)), isA<AbrechnungFehlt>());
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
        1, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 14))));
    s = await stand();
    expect((s.ohneJahr, s.stichtag), (false, tag(2026, 11, 14)));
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
      eckdatenId: 1,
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
    expect(await u.fehler(paragraf35aStandProvider(1)),
        isA<PlanjahrUnlesbar>().having((f) => f.wert, 'wert', 'abc'));
  });

  test('nicht lesbare Einstellungen sind ein Fehler und kein endloses Laden', () async {
    u.starte(dazu: [
      einstellungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    ]);
    expect(await u.fehler(paragraf35aStandProvider(1)), isA<StateError>());
  });

  test('auch die Abrechnung selbst meldet das unlesbare Planjahr und die Einstellungen', () async {
    await u.abrechnung(haushaltsnah: 200);
    await u.db.setzeEinstellung(Einstellung.planjahr, 'abc');
    u.starte();
    expect(await u.fehler(nebenkostenuebersichtProvider),
        isA<PlanjahrUnlesbar>().having((f) => f.wert, 'wert', 'abc'));
    u.starte(dazu: [
      einstellungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    ]);
    expect(await u.fehler(nebenkostenuebersichtProvider), isA<StateError>());
  });

  group('die Steuerermäßigung rechnet mit den Sätzen des Steuerjahres, in dem sie zählt:', () {
    // Handwerker: 20 % für 2026, 15 % für 2027.
    const mit2026 = 100.08;
    const mit2027 = 91.08;

    Future<double?> ermaessigung({List<Override> dazu = const []}) async {
      await u.db.setzeEinstellung(Einstellung.planjahr, '2027');
      u.starte(stichtag: tag(2027, 3, 10), dazu: dazu);
      return (await u.wert(nebenkostenuebersichtProvider))
          .lesbare
          .single
          .ergebnis
          .steuerermaessigung;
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
      final s = await u.wert(paragraf35aStandProvider(1));
      await repo.halteParagraf35aFest(
        eckdatenId: 1,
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

    test('ohne Satz gibt es keinen Betrag', () async {
      await abrechnung(tag(2026, 10, 15));
      final ohne = parameteruebersichtFuerProvider(2026)
          .overrideWithValue(const AsyncData(<ParameterStand>[]));
      expect(await ermaessigung(dazu: [ohne]), isNull);
    });
  });

  // Alles, woraus die Abrechnungen entstehen: ob die Übersicht ohne diese Quelle noch
  // etwas sagt, und ob der Stand nach § 35a es tut.
  final quellen = <String, (bool, bool, Override Function(Future<void> frei))>{
    for (final (name, uebersicht) in [
      ('abrechnungen', false),
      ('positionen', false),
      ('festgehaltene Belege', true), //
    ])
      name: (
        uebersicht,
        false,
        (frei) => nebenkostenRepositoryProvider
            .overrideWithValue(GehaltenesNebenkostenRepository(u.db, name, frei)),
      ),
    'Wohnungen': (
      true,
      false,
      (frei) => wohnungenProvider.overrideWith((ref) =>
          zurueckgehalten(ref.watch(wohnungenRepositoryProvider).beobachte(), frei)),
    ),
    'erledigte Termine': (
      true,
      true,
      (frei) => erledigteTermineProvider.overrideWith((ref) =>
          zurueckgehalten(ref.watch(erledigteTermineRepositoryProvider).beobachte(), frei)),
    ),
    'Einstellungen': (
      false,
      false,
      (frei) =>
          einstellungenProvider.overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei)),
    ),
    'Parameter': (
      false,
      false,
      (frei) => parameterzeilenProvider.overrideWith(
          (ref) => zurueckgehalten(u.db.select(u.db.parameterwerte).watch(), frei)),
    ),
  };
  for (final MapEntry(key: name, value: (uebersicht, stand, halte)) in quellen.entries) {
    test('solange „$name“ lädt, gibt es weder Abrechnungen noch Stand', () async {
      await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      final frei = Completer<void>();
      u.starte(dazu: [halte(frei.future)]);
      final alle = u.container.listen(nebenkostenuebersichtProvider, (_, _) {});
      final abo = u.container.listen(paragraf35aStandProvider(1), (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((alle.read().isLoading, alle.read().hasValue), (true, false));
      expect((abo.read().isLoading, abo.read().hasValue), (true, false));
      frei.complete();
      expect((await u.wert(paragraf35aStandProvider(1))).betraege.single.betrag, 200);
    });

    test('ist „$name“ nicht lesbar, fehlt nur, was daran hängt', () async {
      await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      u.starte(dazu: [halte(Future<void>.error(StateError('nicht lesbar'))..ignore())]);
      Future<bool> da<T>(ProviderListenable<AsyncValue<T>> anbieter) async {
        final w = await u.sobald(
            anbieter, (AsyncValue<T> w) => !w.isLoading && (w.hasValue || w.hasError));
        if (w.hasError) expect(w.error, isA<StateError>());
        return !w.hasError;
      }

      expect(await da(nebenkostenuebersichtProvider), uebersicht);
      expect(await da(paragraf35aStandProvider(1)), stand);
    });
  }

  test('fremde Belege und fremde Haken rechnen die Abrechnungen nicht neu', () async {
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    u.starte();
    var gemeldet = 0;
    u.container.listen(nebenkostenuebersichtProvider, (_, _) => gemeldet++);
    await u.wert(nebenkostenuebersichtProvider);
    final belege = u.container.listen(paragraf35aStaendeProvider, (_, _) {});
    await u.wert(paragraf35aStaendeProvider);
    gemeldet = 0;
    await u.beleg(tag(2026, 5, 5), 50);
    await u.haken(2024, tag(2025, 5, 1));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(gemeldet, 0);
    // Ein eigener Beleg schon.
    await repo.halteParagraf35aFest(
      eckdatenId: 1,
      steuerjahr: 2026,
      betraege: belege.read().requireValue.single.betraege,
      am: tag(2026, 12, 3),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(gemeldet, isPositive);
  });

  test('laden Wohnungen oder Haken neu, bleiben die Abrechnungen stehen', () async {
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    for (final neuGelesen in [wohnungenRepositoryProvider, erledigteTermineRepositoryProvider]) {
      var frei = Completer<void>()..complete();
      u.starte(dazu: [
        wohnungenProvider.overrideWith((ref) => zurueckgehalten(
            ref.watch(wohnungenRepositoryProvider).beobachte(), frei.future)),
        erledigteTermineProvider.overrideWith((ref) => zurueckgehalten(
            ref.watch(erledigteTermineRepositoryProvider).beobachte(), frei.future)),
      ]);
      final alle = u.container.listen(nebenkostenuebersichtProvider, (_, _) {});
      await u.wert(nebenkostenuebersichtProvider);
      frei = Completer<void>();
      u.container.invalidate(neuGelesen);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(alle.read().hasValue, isTrue);
      frei.complete();
    }
  });

  // ---- Mehrere Abrechnungen ----

  Future<int> lege({
    int jahr = 2026,
    int? wohnung,
    Abrechnungsart art = Abrechnungsart.beides,
    double? laut,
    double monat = 0,
  }) async {
    final id = await repo.legeAbrechnungAn(
      wohnungId: wohnung ?? (await u.db.select(u.db.objekte).get()).first.id,
      art: art,
      zeitraum: (von: tag(jahr, 1, 1), bis: tag(jahr, 12, 31)),
      kostenarten: Kostenartenwahl.keine,
      am: tag(2026, 12, 3),
    );
    await repo.speichereEckdaten(
      id,
      NebenkosteneckdatenCompanion(
        ergebnisLautAbrechnung: Value(laut),
        vorauszahlungMonat: Value(monat),
      ),
    );
    return id;
  }

  Future<int> wohnung(String name, {String nutzung = 'Miete', double? quote}) =>
      u.db.into(u.db.objekte).insert(ObjekteCompanion.insert(
            name: name,
            wohnform: Value(nutzung),
            quote: Value(quote),
          ));

  Future<void> unlesbar(int id) => u.db.customUpdate(
        "UPDATE nebenkosteneckdaten SET von = 'gestern' WHERE id = $id",
        updates: {u.db.nebenkosteneckdaten},
      );

  Future<Abrechnungsliste> liste() {
    u.starte();
    return u.wert(nebenkostenuebersichtProvider);
  }

  group('welche zählt:', () {
    test('die Berichtigung, nicht die ursprüngliche', () async {
      await lege(laut: -300);
      await repo.legeBerichtigungAn(1);
      await repo.speichereEckdaten(
          2, const NebenkosteneckdatenCompanion(ergebnisLautAbrechnung: Value(-120)));
      final l = await liste();
      expect((await u.wert(laufendeNebenkostenProvider))!.betrag, -120);
      expect([for (final a in l.zaehlende) a.id], [2]);
      final [erste, zweite] = l.lesbare;
      expect((erste.ersetztDurchId, erste.urspruenglichId, erste.zaehlt), (2, null, false));
      expect((zweite.ersetztDurchId, zweite.urspruenglichId, zweite.zaehlt), (null, 1, true));
      expect((erste.name, zweite.name), (
        'Betriebs- und Heizkosten 2026',
        'Betriebs- und Heizkosten 2026 (berichtigt)',
      ));
      expect([l.kette(1), l.kette(2), l.kette(9)], [
        [1, 2],
        [1, 2],
        [9],
      ]);
    });

    test('eine nicht lesbare Berichtigung gibt nicht das alte Ergebnis zurück', () async {
      await lege(laut: -300);
      await repo.legeBerichtigungAn(1);
      await unlesbar(2);
      final l = await liste();
      final summe = await u.wert(nebenkostensummeProvider(2026));
      expect((summe.betrag, summe.unlesbar), (null, 1));
      expect(l.nichtLesbare.single.id, 2);
      expect(l.zaehlende, isEmpty);
    });

    test('von drei Abrechnungen ist eine nicht lesbar: Die übrigen stehen da', () async {
      for (final jahr in [2024, 2025, 2026]) {
        await lege(jahr: jahr, laut: -10);
      }
      await unlesbar(2);
      final l = await liste();
      expect([for (final a in l.lesbare) a.id], [1, 3]);
      expect(l.nichtLesbare.single.fehler, isNotNull);
      expect(await u.wert(nebenkostenabrechnungProvider(2)), isNull);
      expect((await u.wert(nebenkostenabrechnungProvider(3)))!.jahr, 2026);
      // Was in die Steuer gehört, lässt sich so nicht vollständig sagen.
      expect(await u.fehler(paragraf35aStaendeProvider), isNotNull);
    });

    test('ist keine lesbar, ist es der Fehler der ersten; genannt werden alle', () async {
      for (final jahr in [2025, 2026]) {
        await lege(jahr: jahr);
      }
      await unlesbar(1);
      await unlesbar(2);
      u.starte();
      final alle = await u.wert(nichtLesbareAbrechnungenProvider);
      expect([for (final a in alle) a.id], [1, 2]);
      expect(await u.fehler(nebenkostenuebersichtProvider), same(alle.first.fehler));
      expect(await u.fehler(gezeigteAbrechnungenProvider), same(alle.first.fehler));
    });
  });

  group('Summen:', () {
    test('über alle Wohnungen, beim Eigentum nur der eigene Anteil', () async {
      final eigen =
          await wohnung('Wohnung Lindenstraße', nutzung: 'Eigentumswohnung', quote: 0.5);
      final miete = (await u.db.select(u.db.objekte).get()).first.id;
      await lege(wohnung: miete, art: Abrechnungsart.betriebskosten, laut: -120, monat: 160);
      await lege(wohnung: miete, art: Abrechnungsart.heizkosten, laut: 84.20, monat: 40);
      final hausgeld = await lege(wohnung: eigen, art: Abrechnungsart.hausgeld, laut: -210);
      await repo.speichereEckdaten(
        hausgeld,
        const NebenkosteneckdatenCompanion(vorauszahlungSumme: Value(3600)),
      );
      u.starte();
      final summe = (await u.wert(laufendeNebenkostenProvider))!;
      expect(summe.betrag, closeTo(-140.80, 1e-9));
      expect(summe.vorauszahlungen, closeTo(4200, 1e-9));
      expect((summe.jahr, summe.abrechnungen.length, summe.ohneBeschluss), (2026, 3, 1));
    });

    test('ohne Ergebnis zählt eine Abrechnung nirgends mit', () async {
      await lege(art: Abrechnungsart.betriebskosten, laut: -120, monat: 160);
      await lege(art: Abrechnungsart.heizkosten, monat: 40);
      u.starte();
      final summe = await u.wert(nebenkostensummeProvider(2026));
      expect((summe.betrag, summe.vorauszahlungen, summe.ohneErgebnis), (-120, 1920, 1));
    });

    test('das laufende Jahr ist das Planjahr, wenn es dort ein Ergebnis gibt', () async {
      await repo.legeUeblicheKostenartenAn(
          wohnungId: (await u.db.select(u.db.objekte).get()).first.id);
      u.starte();
      expect((await u.wert(laufendeNebenkostenProvider))!.jahr, isNull);

      await lege(jahr: 2025, laut: -50);
      await lege();
      u.starte();
      var summe = (await u.wert(laufendeNebenkostenProvider))!;
      expect((summe.jahr, summe.betrag), (2025, -50));

      await repo.speichereEckdaten(
          3, const NebenkosteneckdatenCompanion(ergebnisLautAbrechnung: Value(7)));
      u.starte();
      summe = (await u.wert(laufendeNebenkostenProvider))!;
      expect((summe.jahr, summe.betrag), (2026, 7));
    });
  });

  group('welche zu sehen ist:', () {
    test('ohne Wahl die zuletzt beendete, bei gleichem Ende die umfassendere', () async {
      expect(gezeigteAbrechnung(const Abrechnungsliste(), const OhneWahl(), alleWohnungen: true),
          isNull);
      await lege(jahr: 2025);
      int? zeigt(Abrechnungsliste l, [Nebenkostenwahl wahl = const OhneWahl()]) =>
          gezeigteAbrechnung(l, wahl, alleWohnungen: true);

      // Bei einer einzigen gibt es nichts zu wählen.
      var l = await liste();
      expect([zeigt(l), zeigt(l, const ListeGewaehlt()), zeigt(l, const EineGewaehlt(9))],
          [1, 1, 1]);

      await lege(art: Abrechnungsart.heizkosten);
      await lege(art: Abrechnungsart.betriebskosten);
      l = await liste();
      expect(
        [
          zeigt(l),
          zeigt(l, const ListeGewaehlt()),
          zeigt(l, const EineGewaehlt(1)),
          zeigt(l, const EineGewaehlt(9)),
        ],
        [3, null, 1, 3],
      );
      await unlesbar(3);
      l = await liste();
      expect((zeigt(l), zeigt(l, const EineGewaehlt(3))), (2, 3));
    });

    test('bei mehreren Wohnungen die Liste, und die Wahl übersteht den Wechsel', () async {
      final erste = (await u.db.select(u.db.objekte).get()).first.id;
      final haus = await wohnung('Ferienhaus');
      await lege(jahr: 2025);
      await lege();
      await lege(wohnung: haus);
      u.starte();
      final wahl = u.container.read(nebenkostenwahlProvider.notifier)..waehle(1);
      Future<int?> zeigt(int? wohnungId) async {
        u.container.read(wohnungsspeicherProvider.notifier).zeige(wohnungId);
        return gezeigteAbrechnung(
          await u.wert(gezeigteAbrechnungenProvider),
          u.container.read(nebenkostenwahlProvider),
          alleWohnungen: wohnungId == null,
        );
      }

      expect(await zeigt(null), 1);
      expect(await zeigt(haus), 3);
      expect(await zeigt(erste), 1);
      wahl.zeigeListe();
      expect((await zeigt(null), await zeigt(haus)), (null, 3));
      u.starte();
      expect((await zeigt(null), await zeigt(erste)), (null, 2));
    });
  });

  group('Beträge nach § 35a mehrerer Abrechnungen:', () {
    test('je Abrechnung ein Stand, gezählt wird nur die letzte Fassung', () async {
      for (var i = 0; i < 2; i++) {
        await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      }
      await repo.legeBerichtigungAn(2);
      await repo.speichereEckdaten(
          3, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 12, 1))));
      u.starte();
      final staende = await u.wert(paragraf35aStaendeProvider);
      expect([for (final s in staende) (s.abrechnungId, s.lage, s.automatisch)], [
        (1, Paragraf35aLage.offen, true),
        (2, Paragraf35aLage.zaehltNicht, false),
        (3, Paragraf35aLage.offen, true),
      ]);
    });

    test('eine festgehaltene erste sperrt noch die dritte Fassung', () async {
      await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      await festhalten();
      for (final id in [1, 2]) {
        await repo.legeBerichtigungAn(id);
      }
      await repo.speichereEckdaten(
          3, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 12, 1))));
      u.starte();
      final s = await u.wert(paragraf35aStandProvider(3));
      expect((s.lage, s.automatisch), (Paragraf35aLage.urspruenglicheFestgehalten, false));
      expect(s.fruehereFestgehalten, (steuerjahr: 2026, belege: 1));
    });

    test('wer dort nicht selbst wohnt, setzt nichts an; ohne die Wohnung gilt „ja“', () async {
      await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      await u.db.update(u.db.objekte).write(const ObjekteCompanion(selbstBewohnt: Value(false)));
      expect((await stand()).lage, Paragraf35aLage.nichtSelbstBewohnt);
      await u.db.delete(u.db.objekte).go();
      expect((await stand()).lage, Paragraf35aLage.offen);
    });

    test('ohne lesbare Wohnungen ist jeder Stand ein Fehler, das Ergebnis bleibt', () async {
      await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
      u.starte(dazu: [
        wohnungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      final a = (await u.wert(nebenkostenuebersichtProvider)).lesbare.single;
      expect(a.ergebnis.kostenHaus, 200);
      expect((a.wohnung, a.paragraf35a.hasError), (null, true));
      expect(await u.fehler(paragraf35aStandProvider(1)), isA<StateError>());
    });
  });

  test('nicht lesbare Kostenarten sind ein Fehler, nicht lesbare Haken nicht', () async {
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    u.starte(dazu: [
      erledigteTermineProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    ]);
    final a = (await u.wert(nebenkostenuebersichtProvider)).lesbare.single;
    expect((a.haken, a.prueftermin!.tag), (null, tag(2027, 11, 14)));
    final kaputt = Future<void>.error(StateError('nicht lesbar'))..ignore();
    u.starte(dazu: [
      nebenkostenRepositoryProvider
          .overrideWithValue(GehaltenesNebenkostenRepository(u.db, 'positionen', kaputt)),
    ]);
    expect(await u.fehler(nebenkostenuebersichtProvider), isA<StateError>());
  });

  test('der Prüftermin behält lange nach der Frist seinen Titel', () async {
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    u.starte(stichtag: tag(2028, 1, 14));
    final a = (await u.wert(nebenkostenuebersichtProvider)).lesbare.single;
    expect((a.prueftitel, a.prueftermin!.tag),
        ('Einwendungsfrist Nebenkostenabrechnung', tag(2027, 11, 14)));
  });

  test('für die Rückfrage beim Ändern einer Wohnung zählen nur ihre zählenden', () async {
    final haus = await wohnung('Ferienhaus');
    final erste = (await u.db.select(u.db.objekte).get()).first.id;
    await u.abrechnung(haushaltsnah: 200);
    await repo.legeBerichtigungAn(1);
    await u.abrechnung(wohnungId: haus);
    u.starte();
    final angaben = await u.wert(abrechnungsangabenProvider(erste));
    expect([for (final a in angaben) (a.id, a.offene35a)], [(2, true)]);
    final dort = await u.wert(abrechnungsangabenProvider(haus));
    expect([for (final a in dort) (a.id, a.offene35a)], [(3, false)]);
  });

  test('welche Abrechnung noch fehlt, sagt der Stichtag', () async {
    await lege(jahr: 2025);
    u.starte(stichtag: tag(2026, 12, 31));
    expect(await u.wert(erwarteteAbrechnungenProvider), isEmpty);
    u.starte(stichtag: tag(2027, 1, 1));
    final fehlt = (await u.wert(erwarteteAbrechnungenProvider)).single;
    expect((fehlt.von, fehlt.bis, fehlt.art),
        (tag(2026, 1, 1), tag(2026, 12, 31), Abrechnungsart.beides));
    // Ohne die Wohnungen sähe es aus, als fehlte keine.
    u.starte(stichtag: tag(2027, 1, 1), dazu: [
      wohnungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
    ]);
    expect(await u.fehler(erwarteteAbrechnungenProvider), isA<StateError>());
  });

  test('eine andere Datenbank vergisst die gewählte Abrechnung', () async {
    // Zwei Datenbanken zugleich sind hier gewollt.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);
    final andere = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
    final container = ProviderContainer(overrides: [datenbankProvider.overrideWithValue(u.db)]);
    container.listen(nebenkostenwahlProvider, (_, _) {});
    container.read(nebenkostenwahlProvider.notifier).waehle(2);
    expect(container.read(nebenkostenwahlProvider), isA<EineGewaehlt>());
    container.updateOverrides([datenbankProvider.overrideWithValue(andere)]);
    expect(container.read(nebenkostenwahlProvider), isA<OhneWahl>());
    container.dispose();
    await andere.close();
  });

  test('jeder Strom hinter den Abrechnungen ist genannt', () async {
    await u.abrechnung(haushaltsnah: 200, zugang: tag(2026, 11, 14));
    final gelesen = _GeleseneStroeme();
    final container = ProviderContainer(
      overrides: [
        datenbankProvider.overrideWithValue(u.db),
        stichtagProvider.overrideWithValue(tag(2026, 12, 3)),
      ],
      observers: [gelesen],
    );
    addTearDown(container.dispose);
    container
      ..listen(nebenkostenuebersichtProvider, (_, _) {})
      ..listen(paragraf35aStaendeProvider, (_, _) {})
      ..listen(gezeigteAbrechnungenProvider, (_, _) {})
      ..listen(erwarteteAbrechnungenProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(container.read(paragraf35aStaendeProvider).requireValue, hasLength(1));
    expect(nebenkostenstroeme, hasLength(4));
    // Die drei weiteren gehören nicht nur zu den Nebenkosten; wer die Ströme
    // verwirft, nennt sie daneben.
    expect(gelesen.alle, {
      ...nebenkostenstroeme,
      einstellungenProvider,
      parameterzeilenProvider,
      erledigteTermineProvider,
    });
  });
}
