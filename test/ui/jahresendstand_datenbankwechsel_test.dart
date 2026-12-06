import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/domain/vermoegen/jahresendstand.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

/// Hält Abfragen auf einzelne Tabellen zurück, bis der Test sie freigibt –
/// so liefert ein Strom der neuen Datenbank später als die übrigen. Lässt
/// sie auf Wunsch auch scheitern.
class _Schleuse extends QueryInterceptor {
  final _gesperrt = <String, Completer<void>>{};
  final _kaputt = <String>{};

  void sperre(String tabelle) => _gesperrt[tabelle] = Completer<void>();

  void gibFrei(String tabelle) => _gesperrt.remove(tabelle)?.complete();

  void brich(String tabelle) => _kaputt.add(tabelle);

  void heile(String tabelle) => _kaputt.remove(tabelle);

  static bool _betrifft(String statement, String tabelle) =>
      RegExp('FROM "?$tabelle"?\\b').hasMatch(statement);

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    for (final MapEntry(key: tabelle, value: tor) in _gesperrt.entries.toList()) {
      if (_betrifft(statement, tabelle)) await tor.future;
    }
    for (final tabelle in _kaputt) {
      if (_betrifft(statement, tabelle)) throw StateError('$tabelle ist nicht zu lesen.');
    }
    return executor.runSelect(statement, args);
  }
}

/// Öffnet die App die Datenbank neu (Wiederherstellen, Wechsel des
/// Datenordners), bauen sich die Ströme neu auf und behalten ihren alten Wert,
/// bis die neue Datenbank liefert. Was der Wächter festhält, darf nie aus
/// Werten der vorigen Datenbank bestehen – auch nicht zum Teil.
void main() {
  // Der Test arbeitet mit mehreren Datenbanken nebeneinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final stichtag = DateTime.utc(2027, 1, 2);

  late AppDatenbank a;
  late AppDatenbank b;
  late _Schleuse schleuse;
  late AppDatenbank aktuell;
  ProviderContainer? container;

  /// Eine Datenbank mit Planjahr 2026, einer Position über [stand], einem
  /// Sparziel mit [gespart] und einem Kredit [kredit] über [summe].
  Future<AppDatenbank> datenbank({
    required double stand,
    required double gespart,
    required String kredit,
    required double summe,
    double? sondertilgung,
    QueryInterceptor? abfangen,
  }) async {
    final roh = NativeDatabase.memory();
    final db = AppDatenbank(abfangen == null ? roh : roh.interceptWith(abfangen));
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    final vermoegen = VermoegenRepository(db);
    await vermoegen.speicherePosition(VermoegenspositionenCompanion.insert(
      bezeichnung: 'Girokonto',
      art: 'Girokonto',
      stand: stand,
      liquide: const Value(true),
    ));
    await vermoegen.speichereSparziel(SparzieleCompanion.insert(
      name: 'Urlaub',
      zielbetrag: 5000,
      bereitsGespart: Value(gespart),
    ));
    final kredite = KrediteRepository(db);
    await kredite.speichern(KrediteCompanion(
      name: Value(kredit),
      kreditsumme: Value(summe),
      zinssatz: const Value(0.049),
      laufzeitMonate: const Value(60),
      ersteRate: Value(DateTime.utc(2024, 4, 15)),
    ));
    if (sondertilgung != null) {
      await kredite.zahlungErfassen(
        kredit: kredit,
        datum: DateTime.utc(2026, 6, 1),
        betrag: sondertilgung,
        sondertilgung: true,
      );
    }
    return db;
  }

  setUp(() async {
    schleuse = _Schleuse();
    a = await datenbank(stand: 1000, gespart: 100, kredit: 'Auto', summe: 18000);
    b = await datenbank(
      stand: 2000,
      gespart: 200,
      kredit: 'Haus',
      summe: 30000,
      sondertilgung: 1000,
      abfangen: schleuse,
    );
    aktuell = a;
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await a.close();
    await b.close();
  });

  /// Der Wert von [anbieter] in [c], sobald er [passt].
  Future<T> sobald<T>(
    ProviderContainer c,
    ProviderListenable<T> anbieter,
    bool Function(T) passt,
  ) {
    final fertig = Completer<T>();
    final abo = c.listen<T>(anbieter, (_, neu) {
      if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  /// Das Vorhaben in [c], sobald es [passt].
  Future<Jahresendvorhaben?> faellig(
    ProviderContainer c,
    bool Function(Jahresendvorhaben?) passt,
  ) =>
      sobald<Jahresendvorhaben?>(c, faelligerJahresendstandProvider, passt);

  /// Was die App für [db] festhielte, wenn sie nur diese je geöffnet hätte.
  Future<Jahresendvorhaben> vorhabenAllein(AppDatenbank db) async {
    final c = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(stichtag),
    ]);
    try {
      return (await faellig(c, (v) => v != null))!;
    } finally {
      c.dispose();
    }
  }

  /// Die Anbieter; die Datenbank ist, was [aktuell] nennt.
  ProviderContainer anbieter([List<Override> weitere = const []]) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWith((ref) => aktuell),
        stichtagProvider.overrideWithValue(stichtag),
        ...weitere,
      ]);

  /// Öffnet die Datenbank neu – wie die App nach dem Wiederherstellen.
  void umschalten() {
    aktuell = b;
    container!.invalidate(datenbankProvider);
  }

  /// Bisher A, ab jetzt B: Startet mit A, wartet auf deren Vorhaben und
  /// schaltet um. Gibt alles zurück, was der Anbieter ab dem Umschalten
  /// zeigt – das Erste ist der Wert sofort danach.
  Future<List<Jahresendvorhaben?>> wechsel(Jahresendvorhaben vonA) async {
    final c = container!;
    final gesehen = <Jahresendvorhaben?>[];
    final abo = c.listen(faelligerJahresendstandProvider, (_, v) => gesehen.add(v));
    addTearDown(abo.close);
    expect(await faellig(c, (v) => v != null), vonA);
    gesehen.clear();
    umschalten();
    gesehen.add(c.read(faelligerJahresendstandProvider));
    return gesehen;
  }

  test('Riverpod lässt den Strömen beim Neuöffnen den alten Wert', () async {
    final c = anbieter();
    final abo = c.listen(vermoegenspositionenProvider, (_, _) {});
    addTearDown(abo.close);
    await sobald(c, vermoegenspositionenProvider, (p) => p.hasValue);
    umschalten();

    final sofort = c.read(vermoegenspositionenProvider);
    expect(c.read(datenbankProvider), same(b));
    expect(sofort.isLoading, isTrue);
    expect(sofort.hasValue, isTrue);
    expect(sofort.value!.single.stand, 1000);
  });

  test('nach dem Neuöffnen sofort nichts, dann das Vorhaben der neuen Datenbank', () async {
    final vonA = await vorhabenAllein(a);
    final vonB = await vorhabenAllein(b);
    expect(vonA.werte.vermoegen, 1000);
    expect(vonB.werte.vermoegen, 2000);
    expect(vonB.werte.sparziele, 200);
    expect(vonB.schulden, isNot(vonA.schulden));

    anbieter();
    final gesehen = await wechsel(vonA);
    expect(gesehen.first, isNull);

    expect(await faellig(container!, (v) => v != null), vonB);
    expect(gesehen.nonNulls.toSet(), {vonB});
  });

  test('liefern die Positionen später, entsteht kein Gemisch', () async {
    final vonA = await vorhabenAllein(a);
    final vonB = await vorhabenAllein(b);
    final zeichen = Completer<void>();
    anbieter([
      vermoegenspositionenProvider.overrideWith((ref) {
        final db = ref.watch(datenbankProvider);
        final strom = VermoegenRepository(db).beobachtePositionen();
        if (!identical(db, b)) return strom;
        return (() async* {
          await zeichen.future;
          yield* strom;
        })();
      }),
    ]);
    final gesehen = await wechsel(vonA);

    // Alles andere kommt schon aus B.
    await sobald(container!, sparzieluebersichtProvider,
        (s) => s.value?.ziele.single.ziel.bereitsGespart == 200);
    await sobald(container!, kredituebersichtProvider,
        (k) => k.value?.single.zeile.name == 'Haus');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(container!.read(vermoegenspositionenProvider).value!.single.stand, 1000);
    expect(container!.read(faelligerJahresendstandProvider), isNull);

    zeichen.complete();
    expect(await faellig(container!, (v) => v != null), vonB);
    expect(gesehen.nonNulls.toSet(), {vonB});
  });

  /// Schaltet um, während die neue Datenbank [tabelle] zurückhält, und wartet,
  /// bis [uebrigeDa] zeigt, dass der Rest aus B kommt. Bis zur Freigabe darf
  /// nichts fällig sein; danach [danach]. Gibt alles Gesehene zurück.
  Future<List<Jahresendvorhaben?>> zurueckgehalten(
    String tabelle, {
    required Future<void> Function() uebrigeDa,
    required Future<void> Function() danach,
  }) async {
    final vonA = await vorhabenAllein(a);
    anbieter();
    schleuse.sperre(tabelle);
    final gesehen = await wechsel(vonA);
    await uebrigeDa();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(container!.read(faelligerJahresendstandProvider), isNull);

    schleuse.gibFrei(tabelle);
    await danach();
    return gesehen;
  }

  /// Positionen und Sparziele kommen aus B.
  Future<void> werteAusB() => sobald<AsyncValue<Standwerte>>(container!,
      aktuelleStandwerteProvider, (w) => w.value?.vermoegen == 2000 && w.value?.sparziele == 200);

  group('auch eine einzelne spätere Quelle sperrt', () {
    test('Sparziele', () async {
      final vonB = await vorhabenAllein(b);
      final gesehen = await zurueckgehalten(
        'sparziele',
        uebrigeDa: () async {
          await sobald(container!, vermoegenspositionenProvider,
              (p) => !p.isLoading && p.value?.single.stand == 2000);
          await sobald(container!, kredituebersichtProvider,
              (k) => k.value?.single.zeile.name == 'Haus');
        },
        danach: () => faellig(container!, (v) => v == vonB),
      );
      expect(gesehen.nonNulls.toSet(), {vonB});
    });

    test('Kredite', () async {
      final vonB = await vorhabenAllein(b);
      final gesehen = await zurueckgehalten(
        'kredite',
        uebrigeDa: werteAusB,
        danach: () => faellig(container!, (v) => v == vonB),
      );
      expect(gesehen.nonNulls.toSet(), {vonB});
    });

    test('Kreditzahlungen', () async {
      final vonB = await vorhabenAllein(b);
      final gesehen = await zurueckgehalten(
        'zahlungen',
        uebrigeDa: werteAusB,
        danach: () => faellig(container!, (v) => v == vonB),
      );
      expect(gesehen.nonNulls.toSet(), {vonB});
    });

    test('abgeschlossene Jahre: B hat 2026 schon abgeschlossen', () async {
      await b.into(b.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 60000,
            ausgaben: 45000,
            gesamtvermoegen: 30000,
            schulden: 10000,
          ));
      final gesehen = await zurueckgehalten(
        'jahre',
        uebrigeDa: () async {
          await werteAusB();
          await sobald(container!, kredituebersichtProvider,
              (k) => k.value?.single.zeile.name == 'Haus');
        },
        danach: () => sobald<Jahresendstand>(container!, jahresendstandProvider,
            (j) => j.planjahr == 2026 && j.lage == Jahresendlage.keine),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(gesehen.nonNulls, isEmpty);
    });

    test('Einstellungen: B hat das Jahr schon gemerkt', () async {
      await b.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      final gesehen = await zurueckgehalten(
        'einstellungen',
        uebrigeDa: () async {
          await werteAusB();
          await sobald(container!, kredituebersichtProvider,
              (k) => k.value?.single.zeile.name == 'Haus');
        },
        danach: () => sobald<AsyncValue<Map<String, String>>>(
          container!,
          einstellungenProvider,
          (e) => !e.isLoading && e.value?[Einstellung.jahresendstandJahr.schluessel] == '2026',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(gesehen.nonNulls, isEmpty);
    });
  });

  // Scheitert ein Strom, behält er den alten Wert – ohne zu laden.
  group('scheitert eine Quelle der neuen Datenbank, gilt ihr alter Wert nicht', () {
    test('Einstellungen: B hat das Jahr schon gemerkt', () async {
      final vonA = await vorhabenAllein(a);
      final vonB = await vorhabenAllein(b);
      await b.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      anbieter();
      schleuse.brich('einstellungen');
      final gesehen = await wechsel(vonA);
      await werteAusB();
      await sobald(container!, kredituebersichtProvider,
          (k) => k.value?.single.zeile.name == 'Haus');
      final einstellungen = await sobald(
          container!, einstellungenProvider, (e) => !e.isLoading && e.hasError);
      // Noch die Einstellungen von A – ohne Merker.
      expect(
        gemerktesJahrAus(einstellungen.value![Einstellung.jahresendstandJahr.schluessel]),
        isNull,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(gesehen.nonNulls, isEmpty);

      // Ist sie wieder zu lesen, zählt, was B sagt.
      schleuse.heile('einstellungen');
      await b.setzeEinstellung(Einstellung.jahresendstandJahr, '');
      expect(await faellig(container!, (v) => v != null), vonB);
      expect(gesehen.nonNulls.toSet(), {vonB});
    });

    test('abgeschlossene Jahre: B hat 2026 schon abgeschlossen', () async {
      final vonA = await vorhabenAllein(a);
      final vonB = await vorhabenAllein(b);
      await b.into(b.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 60000,
            ausgaben: 45000,
            gesamtvermoegen: 30000,
            schulden: 10000,
          ));
      anbieter();
      schleuse.brich('jahre');
      final gesehen = await wechsel(vonA);
      await werteAusB();
      await sobald(container!, kredituebersichtProvider,
          (k) => k.value?.single.zeile.name == 'Haus');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(gesehen.nonNulls, isEmpty);

      schleuse.heile('jahre');
      await b.delete(b.jahre).go();
      expect(await faellig(container!, (v) => v != null), vonB);
      expect(gesehen.nonNulls.toSet(), {vonB});
    });
  });
}
