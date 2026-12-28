// Was die Startseite über Steuererklärungen, Fristen, Bescheide und die
// Nebenkosten erfährt.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'abrechnungen_daten.dart';
import 'steuerumgebung.dart';

SteuererklaerungenCompanion _abgegeben({double? ergebnis, bool vorlaeufig = false}) =>
    SteuererklaerungenCompanion(
      abgegebenAm: Value(tag(2027, 3, 1)),
      schaetzungAm: Value(ergebnis == null ? null : tag(2027, 3, 1)),
      schaetzungErgebnis: Value(ergebnis),
      schaetzungZve: Value(ergebnis == null ? null : 1),
      schaetzungEinkommensteuer: Value(ergebnis == null ? null : 2),
      schaetzungSoli: Value(ergebnis == null ? null : 3),
      schaetzungKirchensteuer: Value(ergebnis == null ? null : 4),
      schaetzungAbgeltungsteuer: Value(ergebnis == null ? null : 5),
      schaetzungBereitsGezahlt: Value(ergebnis == null ? null : 6),
      schaetzungVorlaeufig: Value(ergebnis == null ? null : vorlaeufig),
    );

final _keineErklaerung =
    SteuererklaerungenCompanion(keineErklaerungAm: Value(tag(2027, 3, 1)));

const _pflicht = SteuererklaerungenCompanion(abgabepflicht: Value('pflicht'));

void main() {
  late Steuerumgebung u;
  final sommer2027 = tag(2027, 6, 1);

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
  });
  tearDown(() => u.schliesse());

  /// Die Startseite, nachdem alle Erklärungen gerechnet sind.
  Future<DashboardDaten> dashboard({DateTime? stichtag, int steuerjahr = 2026}) async {
    u.starte(stichtag: stichtag ?? sommer2027);
    final abo = u.container.listen(dashboardProvider, (_, _) {});
    await u.wert(archivjahreProvider);
    await u.sobald(offeneErklaerungenProvider, (w) => w.hasValue && w.requireValue.vollstaendig);
    await u.sobald(
      erklaerungsjahrProvider(steuerjahr),
      (w) => !w.isLoading && (w.hasValue || w.hasError),
    );
    final daten = await u.wert(dashboardProvider);
    abo.close();
    return daten;
  }

  Future<void> zuZweit({List<int> jahre = const [2026]}) async {
    await u.namen();
    await u.einstellungForm(Steuerform.unverheiratet);
    for (final j in jahre) {
      await u.lohn(j, p1);
      await u.lohn(j, p2, brutto: 30000, steuer: 3000);
    }
  }

  Future<void> allein({List<int> jahre = const [2026]}) async {
    await u.einstellungForm(Steuerform.allein);
    for (final j in jahre) {
      await u.lohn(j, p1);
    }
  }

  group('Steuerzeile', () {
    Future<(Steuerquelle, int, int)> quelle() async {
      final s = (await dashboard()).steuer!;
      expect(s.steuerjahr, 2026);
      return (s.quelle, s.bescheide, s.erklaerungen);
    }

    test('laufende Schätzung einer und zweier Erklärungen', () async {
      await allein();
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 1));
      await zuZweit();
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 2));
      final jahr = await u.wert(erklaerungsjahrProvider(2026));
      expect((await dashboard()).steuer!.ergebnis, jahr.erwartetesErgebnis);
    });

    test('vorläufiger Lohn einer Person genügt', () async {
      await zuZweit();
      await u.lohn(2026, p2, vorlaeufig: true);
      expect(await quelle(), (Steuerquelle.vorlaeufigerLohn, 0, 2));
      // Auch dann noch, wenn die andere schon abgegeben hat.
      await u.erklaerung(2026, p1, _abgegeben(ergebnis: 100));
      expect(await quelle(), (Steuerquelle.vorlaeufigerLohn, 0, 2));
    });

    test('vorläufiger Lohn einer schon abgegebenen Erklärung zählt nicht', () async {
      await zuZweit();
      await u.lohn(2026, p1, vorlaeufig: true);
      await u.erklaerung(2026, p1, _abgegeben(ergebnis: 100, vorlaeufig: true));
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 2));
    });

    test('Abgabe erst, wenn beide abgegeben haben', () async {
      await zuZweit();
      await u.erklaerung(2026, p1, _abgegeben(ergebnis: 100));
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 2));
      await u.erklaerung(2026, p2, _abgegeben(ergebnis: 20.5, vorlaeufig: true));
      // Festgehalten geht vor vorläufigem Lohn.
      expect(await quelle(), (Steuerquelle.abgabe, 0, 2));
      expect((await dashboard()).steuer!.ergebnis, 120.5);
    });

    test('eine abgegeben, für die andere keine Erklärung: vom Tag der Abgabe', () async {
      await zuZweit();
      await u.erklaerung(2026, p1, _abgegeben(ergebnis: 100));
      await u.erklaerung(2026, p2, _keineErklaerung);
      expect(await quelle(), (Steuerquelle.abgabe, 0, 2));
    });

    test('ohne festgehaltene Schätzung gilt weiter die laufende', () async {
      await allein();
      await u.haken(2026, tag(2027, 3, 4));
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 1));
      await u.lohn(2026, p1, vorlaeufig: true);
      expect(await quelle(), (Steuerquelle.vorlaeufigerLohn, 0, 1));
    });

    test('ein Bescheid von zweien, dann beide', () async {
      await zuZweit();
      await u.lohn(2026, p2, vorlaeufig: true);
      await u.bescheid(2026, p1, 412);
      expect(await quelle(), (Steuerquelle.teilweiseBescheid, 1, 2));
      final petra = (await u.wert(erklaerungsjahrProvider(2026))).lagen.last;
      expect((await dashboard()).steuer!.ergebnis, 412 + petra.erwartetesErgebnis!);
      await u.bescheid(2026, p2, -118.37);
      expect(await quelle(), (Steuerquelle.bescheid, 2, 2));
      expect((await dashboard()).steuer!.ergebnis, 293.63);
    });

    test('Bescheid und keine Erklärung: laut Bescheid', () async {
      await zuZweit();
      await u.bescheid(2026, p1, 412);
      await u.erklaerung(2026, p2, _keineErklaerung);
      expect(await quelle(), (Steuerquelle.bescheid, 1, 2));
    });

    test('keine Erklärung erst, wenn es für beide keine gibt', () async {
      await zuZweit();
      await u.erklaerung(2026, p1, _keineErklaerung);
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 2));
      await u.erklaerung(2026, p2, _keineErklaerung);
      expect(await quelle(), (Steuerquelle.keineErklaerung, 0, 2));
      expect((await dashboard()).steuer!.ergebnis, 0);
    });

    test('wer weder Einkünfte noch Stand noch Pflicht hat, zählt nicht mit', () async {
      await u.namen();
      await u.einstellungForm(Steuerform.unverheiratet);
      await u.lohn(2026, p1);
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 1));
      await u.bescheid(2026, p1, 412);
      expect(await quelle(), (Steuerquelle.bescheid, 1, 1));
    });

    // Bei getrennter Abgabe müssen beide, sonst nur mit der Angabe von Hand.
    for (final (form, vonHand) in [
      (Steuerform.einzeln, false),
      (Steuerform.unverheiratet, true),
    ]) {
      test('wer ohne Einkünfte abgeben muss, zählt mit: ${form.text}', () async {
        await u.namen();
        await u.einstellungForm(form);
        await u.lohn(2026, p1);
        if (vonHand) await u.erklaerung(2026, p2, _pflicht);
        await u.archivjahr(2026, vorlaeufig: true);
        await u.bescheid(2026, p1, 412);
        expect(await quelle(), (Steuerquelle.teilweiseBescheid, 1, 2));
        final daten = await dashboard();
        expect(daten.steuer!.ergebnis, 412);
        // Dieselbe Zahl wie in der Zeile „Steuer noch vorläufig“.
        expect(daten.bescheide, {2026: (da: 1, von: 2)});
      });
    }

    test('fehlt nur die Abgabe ohne Einkünfte, gilt die Schätzung der anderen', () async {
      await u.namen();
      await u.einstellungForm(Steuerform.einzeln);
      await u.lohn(2026, p1);
      await u.erklaerung(2026, p1, _abgegeben(ergebnis: 100));
      expect(await quelle(), (Steuerquelle.abgabe, 0, 2));
      expect((await dashboard()).steuer!.ergebnis, 100);
    });

    test('keine Erklärung für die eine, die andere muss noch abgeben', () async {
      await u.namen();
      await u.einstellungForm(Steuerform.einzeln);
      await u.lohn(2026, p1);
      await u.erklaerung(2026, p1, _keineErklaerung);
      expect(await quelle(), (Steuerquelle.schaetzung, 0, 2));
    });

    test('der Betrag des Jahresabschlusses gilt allein, auch neben einer Abgabe', () async {
      await zuZweit();
      await u.archivjahr(2026, steuer: 500, vorlaeufig: false);
      await u.erklaerung(2026, p1, _abgegeben(ergebnis: 100));
      expect((await quelle()).$1, Steuerquelle.bescheid);
      expect((await dashboard()).steuer!.ergebnis, 500);
    });

    test('ohne Einkünfte erst mit einem Bescheid', () async {
      await u.einstellungForm(Steuerform.allein);
      expect((await dashboard()).steuer, isNull);
      await u.bescheid(2026, gemeinsam, 90);
      expect(await quelle(), (Steuerquelle.bescheid, 1, 1));
    });

    test('folgt dem gewählten Steuerjahr', () async {
      await allein(jahre: [2026, 2027]);
      await u.db.setzeEinstellung(Einstellung.steuerjahr, '2027');
      expect((await dashboard(steuerjahr: 2027)).steuer!.steuerjahr, 2027);
    });
  });

  group('abgelaufene Frist', () {
    test('erst am Tag nach der Frist', () async {
      await allein();
      await u.erklaerung(2026, gemeinsam, _pflicht);
      expect((await dashboard(stichtag: tag(2027, 8, 2))).abgelaufeneFristen, isEmpty);
      expect((await dashboard(stichtag: tag(2027, 8, 3))).abgelaufeneFristen, [
        (steuerjahr: 2026, name: null, frist: tag(2027, 8, 2), moeglich: false),
      ]);
    });

    test('bei zwei Erklärungen je eine mit Namen', () async {
      await zuZweit();
      await u.erklaerung(2026, p1, _pflicht);
      await u.erklaerung(2026, p2, _pflicht);
      expect((await dashboard(stichtag: tag(2027, 8, 3))).abgelaufeneFristen, [
        (steuerjahr: 2026, name: 'Markus', frist: tag(2027, 8, 2), moeglich: false),
        (steuerjahr: 2026, name: 'Petra', frist: tag(2027, 8, 2), moeglich: false),
      ]);
    });

    test('auch frühere Jahre als das gewählte, das älteste zuerst', () async {
      await allein(jahre: [2026, 2027]);
      await u.db.setzeEinstellung(Einstellung.steuerjahr, '2027');
      await u.erklaerung(2026, gemeinsam, _pflicht);
      await u.erklaerung(2027, gemeinsam, _pflicht);
      final daten = await dashboard(stichtag: tag(2028, 8, 1), steuerjahr: 2027);
      expect(daten.steuer!.steuerjahr, 2027);
      expect([for (final f in daten.abgelaufeneFristen) (f.steuerjahr, f.frist)], [
        (2026, tag(2027, 8, 2)),
        (2027, tag(2028, 7, 31)),
      ]);
    });

    test('eine mögliche Pflicht ist als solche zu erkennen', () async {
      // Zwei Löhne in einer gemeinsamen Erklärung, die Steuerklassen fehlen.
      await u.einstellungForm(Steuerform.zusammen);
      await u.lohn(2026, p1);
      await u.lohn(2026, p2);
      expect((await dashboard(stichtag: tag(2027, 8, 3))).abgelaufeneFristen, [
        (steuerjahr: 2026, name: null, frist: tag(2027, 8, 2), moeglich: true),
      ]);
    });

    test('eine eigene Frist ersetzt die berechnete', () async {
      await allein();
      await u.erklaerung(
        2026,
        gemeinsam,
        _pflicht.copyWith(fristAbweichend: Value(tag(2027, 10, 15))),
      );
      expect((await dashboard(stichtag: tag(2027, 10, 15))).abgelaufeneFristen, isEmpty);
      expect(
        (await dashboard(stichtag: tag(2027, 10, 16))).abgelaufeneFristen.single.frist,
        tag(2027, 10, 15),
      );
    });

    for (final (fall, vorbereiten) in <(String, Future<void> Function())>[
      ('freiwillig', () async {}),
      (
        'freiwillig mit eigener Frist',
        () => u.erklaerung(2026, gemeinsam,
            SteuererklaerungenCompanion(fristAbweichend: Value(tag(2027, 5, 1)))),
      ),
      (
        'abgegeben',
        () => u.erklaerung(
            2026, gemeinsam, _abgegeben().copyWith(abgabepflicht: const Value('pflicht'))),
      ),
      (
        'keine Erklärung',
        () => u.erklaerung(
            2026, gemeinsam, _keineErklaerung.copyWith(abgabepflicht: const Value('pflicht'))),
      ),
      ('mit Bescheid', () => u.bescheid(2026, gemeinsam, 90)),
      (
        'früherer Haken',
        () async {
          await u.erklaerung(2026, gemeinsam, _pflicht);
          await u.haken(2026, tag(2027, 3, 4));
        },
      ),
    ]) {
      test('$fall: keine Zeile', () async {
        await allein();
        await vorbereiten();
        expect((await dashboard(stichtag: tag(2028, 12, 31))).abgelaufeneFristen, isEmpty);
      });
    }

    test('vor 2026 führt die App keine Frist', () async {
      await allein(jahre: [2025]);
      await u.erklaerung(2025, gemeinsam, _pflicht);
      expect((await dashboard(stichtag: tag(2027, 8, 3))).abgelaufeneFristen, isEmpty);
    });

    test('ein Jahr, das sich nicht rechnen lässt, verdeckt die anderen nicht', () async {
      await allein(jahre: [2026, 2027]);
      await u.erklaerung(2026, gemeinsam, _pflicht);
      // Ein Bescheid ohne Betrag.
      await u.erklaerung(
        2027,
        gemeinsam,
        SteuererklaerungenCompanion(bescheidVom: Value(tag(2028, 5, 5))),
      );
      final daten = await dashboard(stichtag: tag(2028, 8, 3));
      expect(u.container.read(erklaerungsjahrProvider(2027)).hasError, isTrue);
      expect(daten.abgelaufeneFristen, [
        (steuerjahr: 2026, name: null, frist: tag(2027, 8, 2), moeglich: false),
      ]);
    });

    test('lädt oder scheitert die Liste, steht die Startseite ohne sie da', () async {
      await allein();
      await u.erklaerung(2026, gemeinsam, _pflicht);
      final frei = Completer<void>();
      u.starte(stichtag: tag(2027, 8, 3), dazu: [
        steuererklaerungenRepositoryProvider
            .overrideWithValue(GehaltenesErklaerungenRepository(u.db, frei.future)),
      ]);
      final abo = u.container.listen(dashboardProvider, (_, _) {});
      final daten = await u.wert(dashboardProvider);
      expect(daten.abgelaufeneFristen, isEmpty);
      expect(daten.steuer, isNull);
      frei.complete();
      // Kommt sie nach, erscheint auch die Zeile.
      final danach = await u.sobald(
        dashboardProvider,
        (w) => w.hasValue && w.requireValue.abgelaufeneFristen.isNotEmpty,
      );
      expect(danach.requireValue.abgelaufeneFristen, hasLength(1));
      abo.close();

      u.starte(stichtag: tag(2027, 8, 3), dazu: [
        steuererklaerungenProvider.overrideWithValue(
          AsyncError(StateError('kaputt'), StackTrace.empty),
        ),
      ]);
      expect((await u.wert(dashboardProvider)).abgelaufeneFristen, isEmpty);
      expect(u.container.read(offeneErklaerungenProvider).hasError, isTrue);
    });
  });

  test('Bescheide je vorläufigem Archivjahr', () async {
    await zuZweit(jahre: [2026, 2027]);
    await u.archivjahr(2026, vorlaeufig: true);
    await u.archivjahr(2027, vorlaeufig: false);
    await u.bescheid(2026, p1, 412);
    final daten = await dashboard(stichtag: tag(2028, 2, 1));
    expect(daten.vorlaeufig, [(jahr: 2026, steuer: true, nebenkosten: false)]);
    expect(daten.bescheide, {2026: (da: 1, von: 2)});
  });

  group('Nebenkosten eines Archivjahrs, die nur noch zu übernehmen sind', () {
    final fruehjahr = tag(2027, 4, 20);

    Future<void> vorlaeufig(int jahr, {bool nebenkosten = true}) async {
      await u.archivjahr(jahr);
      await (u.db.update(u.db.jahre)..where((j) => j.jahr.equals(jahr)))
          .write(JahreCompanion(nebenkostenVorlaeufig: Value(nebenkosten)));
    }

    test('nur vorläufige Jahre, deren Ergebnis feststeht', () async {
      for (final jahr in [2024, 2025]) {
        await vorlaeufig(jahr);
      }
      await vorlaeufig(2026, nebenkosten: false);
      await trageAbrechnungEin(u.db, 1, wohnung: 1, jahr: 2025, laut: -50);
      await trageAbrechnungEin(u.db, 2, wohnung: 1, jahr: 2026, laut: -70);
      final daten = await dashboard(stichtag: fruehjahr);
      expect(daten.nebenkostenergebnisse, {2025});
    });

    test('bis die Kostenarten da sind, gibt es keinen halben Wert', () async {
      await vorlaeufig(2026);
      await trageAbrechnungEin(u.db, 1, wohnung: 1, jahr: 2026, handwerker: 200);
      final frei = Completer<void>();
      final repo = NebenkostenRepository(u.db);
      u.starte(stichtag: fruehjahr, dazu: [
        abrechnungspositionenProvider
            .overrideWith((ref) => zurueckgehalten(repo.beobachtePositionen(), frei.future)),
      ]);
      final gesehen = <AsyncValue<DashboardDaten>>[];
      final abo = u.container
          .listen(dashboardProvider, (_, neu) => gesehen.add(neu), fireImmediately: true);
      final jahre = <AsyncValue<Set<int>>>[];
      final jahresabo = u.container
          .listen(nebenkostenZuUebernehmenProvider, (_, neu) => jahre.add(neu));
      await u.sobald(archivjahreProvider, (w) => w.hasValue);
      expect(u.container.read(nebenkostenZuUebernehmenProvider).isLoading, isTrue);
      expect(gesehen.where((w) => w.hasValue), isEmpty);

      frei.complete();
      await u.wert(dashboardProvider);
      expect(
        {for (final w in gesehen) if (w.hasValue) w.requireValue.nebenkostenergebnisse.toString()},
        {'{2026}'},
      );
      expect({for (final w in jahre) if (w.hasValue) w.requireValue.toString()}, {'{2026}'});
      abo.close();
      jahresabo.close();
    });

    test('lädt oder scheitert nur diese Auskunft, wartet die Startseite bzw. steht ohne sie da',
        () async {
      await vorlaeufig(2026);
      await trageAbrechnungEin(u.db, 1, wohnung: 1, jahr: 2026, laut: -650.63);
      u.starte(stichtag: fruehjahr, dazu: [
        nebenkostenZuUebernehmenProvider
            .overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
      ]);
      final daten = await u.wert(dashboardProvider);
      expect(daten.vorlaeufig, [(jahr: 2026, steuer: false, nebenkosten: true)]);
      expect(daten.nebenkosten!.betrag, -650.63);
      expect(daten.nebenkostenergebnisse, isEmpty);

      final frei = Completer<void>();
      final quelle = FutureProvider<void>((ref) => frei.future);
      u.starte(stichtag: fruehjahr, dazu: [
        nebenkostenZuUebernehmenProvider.overrideWith(
          (ref) => ref.watch(quelle).whenData((_) => {2026}),
        ),
      ]);
      final gesehen = <Set<int>>[];
      final abo = u.container.listen(dashboardProvider, (_, neu) {
        if (neu.hasValue) gesehen.add(neu.requireValue.nebenkostenergebnisse);
      });
      await u.wert(offeneErklaerungenProvider);
      await u.wert(mehrjahresuebersichtProvider);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(gesehen, isEmpty);
      frei.complete();
      await u.wert(dashboardProvider);
      expect(gesehen.first, {2026});
      abo.close();
    });
  });

  test('ohne Kosten sagt die Nebenkostenabrechnung noch nichts', () async {
    expect((await dashboard()).nebenkosten, isNull);
    final repo = NebenkostenRepository(u.db);
    final id = await u.abrechnung();
    await repo.speicherePosition(
      NebenkostenpositionenCompanion.insert(kostenart: 'Heizung', schluessel: 'Einheiten'),
      eckdatenId: id,
    );
    expect((await dashboard()).nebenkosten, isNull);
    await repo.speicherePosition(NebenkostenpositionenCompanion.insert(
      kostenart: 'Müll',
      schluessel: 'Einheiten',
      kostenHaus: const Value(100),
    ), eckdatenId: id);
    expect((await dashboard()).nebenkosten, isNotNull);
  });
}
