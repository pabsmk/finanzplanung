// Der Jahresplan mit Zielkonten über die Anbieter: Ausgaben und Verträge,
// deren Geld auf einem eigenen Konto bleibt, senken den Kontostand des Plans
// nicht – Saldo, Sparquote und Budget bleiben, wie sie sind.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await db.setzeEinstellung(Einstellung.planjahr, '2027');
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  /// Die Anbieter mit dem Stichtag 10.02.2027.
  ProviderContainer anbieter({List<Override> dazu = const []}) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(tag(2027, 2, 10)),
        ...dazu,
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

  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) async =>
      (await sobald(anbieter, (AsyncValue<T> w) => w.hasValue)).requireValue;

  /// Der Plan, sobald sein Kontostand am 31.12. [passt].
  Future<Jahresplan> planMit(bool Function(double dezember) passt) async => (await sobald(
        jahresplanProvider,
        (AsyncValue<Jahresplan> p) => p.hasValue && passt(p.requireValue.kontostandJahresende),
      ))
          .requireValue;

  /// Das Tagesgeld neben dem Girokonto der neuen Datenbank; mit
  /// [anfangsstand] am 01.01.2027 – der zählt schon am 31.12.2026.
  Future<int> tagesgeld({double? anfangsstand = 10000, DateTime? geschlossenAm}) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            anfangsstand: Value(anfangsstand),
            anfangsstandAm: Value(anfangsstand == null ? null : tag(2027, 1, 1)),
            geschlossenAm: Value(geschlossenAm),
            position: const Value(2),
          ));

  Future<int> ausgabe(String name, String kategorie, double betrag, {int? zielkontoId}) =>
      db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: name,
            kategorie: kategorie,
            art: 'Fix',
            betrag: betrag,
            intervall: 'monatlich',
            zielkontoId: Value(zielkontoId),
          ));

  /// Der Haushalt des Beispiels: Gehalt 4.000, Miete 1.200, Lebensmittel 700,
  /// Sonstiges 500 – ohne die Sparrate.
  Future<void> haushalt() async {
    await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: 'Gehalt',
          kategorie: 'Gehalt',
          betrag: 4000,
          intervall: 'monatlich',
        ));
    await ausgabe('Miete', 'Wohnen', 1200);
    await ausgabe('Lebensmittel', 'Lebensmittel', 700);
    await ausgabe('Sonstiges', 'Sonstiges', 500);
  }

  Future<void> zielkontoSetzen(int ausgabeId, int? zielkontoId) =>
      (db.update(db.ausgaben)..where((a) => a.id.equals(ausgabeId)))
          .write(AusgabenCompanion(zielkontoId: Value(zielkontoId)));

  Budgetzeile sparen(Budgetvergleich v) =>
      v.zeilen.singleWhere((z) => z.kategorie == 'Sparen & Vorsorge');

  group('Ausgabe mit Zielkonto', () {
    test('erhöht den Kontostand des Plans, Saldo, Sparquote und Budget bleiben', () async {
      await haushalt();
      final konto = await tagesgeld();
      final sparrate = await ausgabe('Sparrate', 'Sparen & Vorsorge', 300);
      anbieter();

      // Ohne Zielkonto: 2.000 + 12 × 1.300.
      final vorher = await planMit((_) => true);
      expect(vorher.kontostandJahresende, 17600);
      expect([for (final m in vorher.monate) m.aufEigeneKonten], List.filled(12, 0.0));
      final budgetVorher = await wert(budgetvergleichProvider(tag(2027, 2, 1)));
      expect(sparen(budgetVorher).plan, closeTo(300, 0.005));

      await zielkontoSetzen(sparrate, konto);
      // 2.000 + 12 × (1.300 + 300)
      final plan = await planMit((d) => d > 17601);
      expect(plan.kontostandJahresende, closeTo(21200, 0.005));
      expect(plan.monate.first.kontostand, closeTo(3600, 0.005));
      for (final (i, m) in plan.monate.indexed) {
        expect(m.aufEigeneKonten, closeTo(300, 0.005), reason: 'Monat ${i + 1}');
        // Die Sparrate bleibt Ausgabe: Saldo und Ausgaben genau wie vorher.
        expect(m.saldo, vorher.monate[i].saldo, reason: 'Monat ${i + 1}');
        expect(m.ausgabenGesamt, vorher.monate[i].ausgabenGesamt, reason: 'Monat ${i + 1}');
      }
      expect(plan.monate.first.saldo, closeTo(1300, 0.005));
      expect(plan.sparquote, vorher.sparquote);
      expect(plan.sparquote, closeTo(0.325, 0.0001));

      final budget = await wert(budgetvergleichProvider(tag(2027, 2, 1)));
      expect(sparen(budget).plan, sparen(budgetVorher).plan);
      expect(budget.summe.plan, budgetVorher.summe.plan);
    });

    test('auch in der Vorschau: Sie beginnt mit dem neuen Kontostand', () async {
      await haushalt();
      final konto = await tagesgeld();
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: konto);
      anbieter();

      final plan = await planMit((_) => true);
      final vorschau = await wert(folgejahrplanProvider);
      expect(vorschau.jahr, 2028);
      expect(vorschau.anfangssaldo, plan.kontostandJahresende);
      // 21.200 + 12 × 1.600; ohne das Zielkonto in der Vorschau wären es
      // 21.200 + 12 × 1.300.
      expect(vorschau.kontostandJahresende, closeTo(40400, 0.005));
      expect(vorschau.monate.last.aufEigeneKonten, closeTo(300, 0.005));
    });

    test('ein Sparkonto ohne Anfangsstand zählt nicht – wie ohne Zielkonto', () async {
      await haushalt();
      final konto = await tagesgeld(anfangsstand: null);
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: konto);
      anbieter();

      final plan = await planMit((_) => true);
      expect(plan.kontostandJahresende, 17600);
      for (final (i, m) in plan.monate.indexed) {
        expect(m.aufEigeneKonten, 0, reason: 'Monat ${i + 1}');
        expect(m.kontostand, 2000 + 1300 * (i + 1), reason: 'Monat ${i + 1}');
      }
    });

    test('ein Zielkonto, das es nicht mehr gibt, zählt nicht – wie ohne Zielkonto', () async {
      await haushalt();
      await tagesgeld();
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: 99);
      anbieter();

      final plan = await planMit((_) => true);
      expect(plan.kontostandJahresende, 17600);
      for (final (i, m) in plan.monate.indexed) {
        expect(m.aufEigeneKonten, 0, reason: 'Monat ${i + 1}');
        expect(m.kontostand, 2000 + 1300 * (i + 1), reason: 'Monat ${i + 1}');
      }
    });

    test('ein geschlossenes Zielkonto zählt nur bis zum Monatsende davor', () async {
      await haushalt();
      final konto = await tagesgeld(geschlossenAm: tag(2027, 9, 15));
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: konto);
      anbieter();

      final plan = await planMit((_) => true);
      // Januar bis August mit der Sparrate, ab September ohne.
      expect(plan.monate[7].aufEigeneKonten, closeTo(300, 0.005));
      expect(plan.monate[8].aufEigeneKonten, 0);
      expect(plan.kontostandJahresende, closeTo(17600 + 8 * 300, 0.005));
    });
  });

  test('ein Vertrag mit Zielkonto aus einer früheren Version wirkt ohne neue Eingabe', () async {
    await haushalt();
    final konto = await tagesgeld();
    // So stand der Vertrag schon vor dem Update in der Datenbank, etwa über
    // das Kästchen beim Einlesen gesetzt.
    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Sparplan Tagesgeld',
          kategorie: 'Sparen & Vorsorge',
          betrag: 300,
          intervall: 'monatlich',
          zielkontoId: Value(konto),
        ));
    anbieter();

    final plan = await planMit((_) => true);
    expect(plan.kontostandJahresende, closeTo(21200, 0.005));
    for (final (i, m) in plan.monate.indexed) {
      expect(m.vertraege, closeTo(300, 0.005), reason: 'Monat ${i + 1}');
      expect(m.aufEigeneKonten, closeTo(300, 0.005), reason: 'Monat ${i + 1}');
      expect(m.saldo, closeTo(1300, 0.005), reason: 'Monat ${i + 1}');
    }
    expect(plan.sparquote, closeTo(0.325, 0.0001));
  });

  test('ein gekündigter Vertrag mit Zielkonto zählt nirgends', () async {
    await haushalt();
    final konto = await tagesgeld();
    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Sparplan Tagesgeld',
          kategorie: 'Sparen & Vorsorge',
          betrag: 300,
          intervall: 'monatlich',
          status: const Value('Gekündigt'),
          zielkontoId: Value(konto),
        ));
    anbieter();

    // Nur der Haushalt: 2.000 + 12 × 1.600.
    final plan = await planMit((_) => true);
    expect(plan.kontostandJahresende, 21200);
    expect([for (final m in plan.monate) m.vertraege], List.filled(12, 0.0));
    expect([for (final m in plan.monate) m.aufEigeneKonten], List.filled(12, 0.0));
  });

  test('Dashboard: der Kontostand am 31.12. steigt, die Sparquote nicht', () async {
    await haushalt();
    final konto = await tagesgeld();
    final sparrate = await ausgabe('Sparrate', 'Sparen & Vorsorge', 300);
    anbieter();

    final vorher = (await wert(dashboardProvider)).kennzahlen;
    expect(vorher.kontostandJahresende, 17600);

    await zielkontoSetzen(sparrate, konto);
    final nachher = (await sobald(
      dashboardProvider,
      (AsyncValue<DashboardDaten> d) =>
          d.hasValue && d.requireValue.kennzahlen.kontostandJahresende > 17601,
    ))
        .requireValue
        .kennzahlen;
    expect(nachher.kontostandJahresende, closeTo(21200, 0.005));
    expect(nachher.sparquote, vorher.sparquote);
  });

  group('Laden und Fehler der Konten', () {
    test('der Plan wartet, solange die Konten noch keinen Wert haben', () async {
      final nie = StreamController<List<KontoZeile>>.broadcast();
      addTearDown(() => unawaited(nie.close()));
      await haushalt();
      anbieter(dazu: [kontenProvider.overrideWith((ref) => nie.stream)]);
      container!.listen(jahresplanProvider, (_, _) {});

      await sobald(postenuebersichtProvider(Postenart.ausgabe), (p) => p.hasValue);
      await sobald(einstellungenProvider, (e) => e.hasValue);
      await pumpEventQueue();
      expect(container!.read(jahresplanProvider).hasValue, isFalse);

      nie.add(const []);
      // 2.000 + 12 × (4.000 − 2.400)
      final plan = await planMit((_) => true);
      expect(plan.kontostandJahresende, 21200);
    });

    test('ein Fehler beim Lesen der Konten ist ein Fehler des Plans', () async {
      await haushalt();
      anbieter(dazu: [
        kontenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);

      final plan = await sobald(jahresplanProvider, (AsyncValue<Jahresplan> p) => p.hasError);
      expect(plan.error, isA<StateError>());
    });

    test('laden die Konten neu, meldet die Vorlage des Abschlusses laedtNeu', () async {
      final konten = StreamController<List<KontoZeile>>.broadcast();
      addTearDown(konten.close);
      anbieter(dazu: [kontenProvider.overrideWith((ref) => konten.stream)]);
      // Wie der offene Dialog: Wer die Vorlage beobachtet, hält ihre Quellen wach.
      container!.listen(abschlussvorlageProvider, (_, _) {});
      await sobald(archivjahreProvider, (a) => a.hasValue);

      final fertig = sobald(abschlussvorlageProvider, (v) => v.hasValue);
      konten.add(const []);
      expect((await fertig).requireValue.laedtNeu, isFalse);

      container!.invalidate(kontenProvider);
      final neu = await sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu ?? false);
      expect(neu.requireValue.abschluss.jahr, 2027);

      final wieder = sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu == false);
      konten.add(const []);
      await wieder;
    });
  });

  group('kontoMitAnfangsstandProvider', () {
    test('erst mit Betrag und Datum, auch an einem geschlossenen Konto', () async {
      anbieter();
      // Solange die Konten laden: false.
      expect(container!.read(kontoMitAnfangsstandProvider), isFalse);
      // Das Girokonto der neuen Datenbank hat keinen Anfangsstand.
      await sobald(kontenProvider, (AsyncValue<List<KontoZeile>> k) => k.hasValue);
      expect(container!.read(kontoMitAnfangsstandProvider), isFalse);

      // Nur der Betrag reicht nicht.
      final id = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            anfangsstand: const Value(10000),
          ));
      await sobald(kontenProvider, (AsyncValue<List<KontoZeile>> k) => k.value?.length == 2);
      expect(container!.read(kontoMitAnfangsstandProvider), isFalse);

      await (db.update(db.konten)..where((k) => k.id.equals(id)))
          .write(KontenCompanion(anfangsstandAm: Value(tag(2027, 1, 1))));
      expect(await sobald(kontoMitAnfangsstandProvider, (bool b) => b), isTrue);

      await (db.update(db.konten)..where((k) => k.id.equals(id)))
          .write(KontenCompanion(geschlossenAm: Value(tag(2027, 3, 31))));
      await sobald(
        kontenProvider,
        (AsyncValue<List<KontoZeile>> k) => k.value?.any((z) => z.geschlossenAm != null) ?? false,
      );
      expect(container!.read(kontoMitAnfangsstandProvider), isTrue);
    });

    test('false, wenn die Konten nicht lesbar sind', () async {
      anbieter(dazu: [
        kontenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      await sobald(kontenProvider, (AsyncValue<List<KontoZeile>> k) => k.hasError);
      expect(container!.read(kontoMitAnfangsstandProvider), isFalse);
    });

    test('false, solange die Konten neu laden – ihr alter Wert zählt nicht', () async {
      await tagesgeld();
      var runde = 0;
      final nie = StreamController<List<KontoZeile>>.broadcast();
      addTearDown(() => unawaited(nie.close()));
      anbieter(dazu: [
        kontenProvider.overrideWith((ref) => runde++ == 0
            ? ref.watch(kontenRepositoryProvider).beobachteKonten()
            : nie.stream),
      ]);
      expect(await sobald(kontoMitAnfangsstandProvider, (bool b) => b), isTrue);

      container!.invalidate(kontenProvider);
      expect(container!.read(kontenProvider).hasValue, isTrue);
      expect(container!.read(kontoMitAnfangsstandProvider), isFalse);
    });
  });
}
