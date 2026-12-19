import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'beispielhaushalt.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  ProviderContainer mitDatenbank() => container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
      ]);

  /// Die Konten kommen nie an.
  ProviderContainer laedt() {
    final nie = StreamController<List<KontoZeile>>();
    // Nicht warten: Ohne Zuhörer käme das Ende nie an.
    addTearDown(() => unawaited(nie.close()));
    return container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      kontenProvider.overrideWith((ref) => nie.stream),
    ]);
  }

  /// Die Konten lassen sich nicht lesen.
  ProviderContainer fehler() => container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        kontenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);

  /// Wartet, bis die Konten aus der Datenbank angekommen sind.
  Future<List<KontoZeile>> geladen(ProviderContainer c) async {
    final abo = c.listen(kontenProvider, (_, _) {});
    addTearDown(abo.close);
    for (var i = 0; i < 100 && !(c.read(kontenProvider).hasValue); i++) {
      await pumpEventQueue();
    }
    return c.read(kontenProvider).requireValue;
  }

  Future<void> wartenBisFehler(ProviderContainer c) async {
    final abo = c.listen(kontenProvider, (_, _) {});
    addTearDown(abo.close);
    for (var i = 0; i < 100 && !c.read(kontenProvider).hasError; i++) {
      await pumpEventQueue();
    }
    expect(c.read(kontenProvider).hasError, isTrue);
  }

  Future<int> zweitesKonto({DateTime? geschlossenAm, bool hauptkonto = false}) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            position: const Value(2),
            hauptkonto: Value(hauptkonto),
            geschlossenAm: Value(geschlossenAm),
          ));

  group('mehrereKontenProvider', () {
    test('mit einem Konto false', () async {
      final c = mitDatenbank();
      expect(await geladen(c), hasLength(1));
      expect(c.read(mehrereKontenProvider), isFalse);
    });

    test('mit einem offenen und einem geschlossenen Konto true', () async {
      await zweitesKonto(geschlossenAm: DateTime.utc(2026, 6, 30));
      final c = mitDatenbank();
      expect(await geladen(c), hasLength(2));
      expect(c.read(mehrereKontenProvider), isTrue);
    });

    test('solange die Konten laden, false', () async {
      await zweitesKonto();
      final c = laedt();
      await pumpEventQueue();
      expect(c.read(kontenProvider).isLoading, isTrue);
      expect(c.read(mehrereKontenProvider), isFalse);
    });

    test('wenn die Konten nicht lesbar sind, false', () async {
      final c = fehler();
      await wartenBisFehler(c);
      expect(c.read(mehrereKontenProvider), isFalse);
    });

    test('ein Fehler nach zwei Konten ergibt false, auch wenn der alte Wert noch da ist',
        () async {
      await zweitesKonto();
      final zwei = await db.select(db.konten).get();
      final quelle = StreamController<List<KontoZeile>>();
      addTearDown(() => unawaited(quelle.close()));
      final c = container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        kontenProvider.overrideWith((ref) => quelle.stream),
      ]);
      final abo = c.listen(kontenProvider, (_, _) {});
      addTearDown(abo.close);

      quelle.add(zwei);
      for (var i = 0; i < 100 && !c.read(kontenProvider).hasValue; i++) {
        await pumpEventQueue();
      }
      expect(c.read(mehrereKontenProvider), isTrue);

      quelle.addError(StateError('nicht lesbar'));
      await wartenBisFehler(c);
      expect(c.read(kontenProvider).value, hasLength(2));
      expect(c.read(mehrereKontenProvider), isFalse);
    });
  });

  group('Bestands- und Hauptkonto', () {
    test('laden, solange die Konten laden', () async {
      final c = laedt();
      await pumpEventQueue();
      expect(c.read(bestandskontoProvider), isA<AsyncLoading<KontoZeile?>>());
      expect(c.read(hauptkontoProvider), isA<AsyncLoading<KontoZeile?>>());
    });

    test('reichen den Fehler der Konten weiter', () async {
      final c = fehler();
      await wartenBisFehler(c);
      for (final anbieter in [bestandskontoProvider, hauptkontoProvider]) {
        final wert = c.read(anbieter);
        expect(wert.hasError, isTrue);
        expect(wert.error, isA<StateError>());
      }
    });

    test('ohne passendes Konto Daten mit null', () async {
      await db.customStatement('DELETE FROM konten');
      final c = mitDatenbank();
      expect(await geladen(c), isEmpty);
      expect(c.read(bestandskontoProvider), const AsyncData<KontoZeile?>(null));
      expect(c.read(hauptkontoProvider), const AsyncData<KontoZeile?>(null));
    });

    test('in einer neuen Datenbank beide das Konto aus der Umstellung', () async {
      final c = mitDatenbank();
      await geladen(c);
      expect(c.read(bestandskontoProvider).value?.id, 1);
      expect(c.read(hauptkontoProvider).value?.id, 1);
    });

    test('ein offenes Hauptkonto geht dem Bestandskonto als Vorgabe vor', () async {
      await db.customStatement('UPDATE konten SET hauptkonto = 0');
      final tagesgeld = await zweitesKonto(hauptkonto: true);
      final c = mitDatenbank();
      await geladen(c);
      expect(c.read(bestandskontoProvider).value?.id, 1);
      expect(c.read(hauptkontoProvider).value?.id, tagesgeld);
    });
  });

  group('Kontostände im Beispielhaushalt', () {
    ProviderContainer beispiel({List<Override> ueberschreiben = const []}) =>
        container = ProviderContainer(overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(beispielStichtag),
          ...ueberschreiben,
        ]);

    /// Wartet, bis die Kontostände einen Wert haben, und hört weiter zu.
    Future<Map<int, Kontostandinfo>> staende(ProviderContainer c) async {
      final abo = c.listen(kontostaendeProvider, (_, _) {});
      addTearDown(abo.close);
      for (var i = 0; i < 200 && !c.read(kontostaendeProvider).hasValue; i++) {
        await pumpEventQueue();
      }
      return c.read(kontostaendeProvider).requireValue;
    }

    test('Stand, abgestimmt bis, Abweichungen, davor, nach der Schließung, eingelesen bis',
        () async {
      final k = await legeBeispielhaushaltAn(db);
      final s = await staende(beispiel());
      final reihe = [k.giro, k.haushalt, k.visa, k.tagesgeld, k.karteAlt];
      expect(s.keys.toSet(), reihe.toSet());
      expect([for (final id in reihe) centVon(s[id]!.standHeute!)],
          [348440, 72765, -31875, 989640, 0]);
      expect([for (final id in reihe) s[id]!.abgestimmtBis], [
        DateTime.utc(2026, 8, 31),
        DateTime.utc(2026, 9, 30),
        DateTime.utc(2025, 12, 31),
        DateTime.utc(2026, 6, 30),
        DateTime.utc(2025, 11, 30),
      ]);
      expect(s[k.visa]!.abgestimmtBisAnfang, isTrue);
      expect(s[k.giro]!.abgestimmtBisAnfang, isFalse);
      expect(s[k.giro]!.abweichungen, [(datum: DateTime.utc(2026, 10, 31), cent: -1850)]);
      for (final id in reihe.skip(1)) {
        expect(s[id]!.abweichungen, isEmpty);
      }
      expect(s[k.giro]!.gleicheAbweichungCent, isNull);
      expect([for (final id in reihe) s[id]!.davor], [3, 0, 0, 0, 0]);
      expect([for (final id in reihe) s[id]!.nachSchliessung], [0, 0, 0, 0, 1]);
      expect(s[k.giro]!.eingelesenBis,
          (bis: DateTime.utc(2026, 11, 19), datei: 'giro_2026-11.csv'));
      expect(s[k.visa]!.eingelesenBis,
          (bis: DateTime.utc(2026, 10, 31), datei: 'visa_2026-10.csv'));
      expect(s[k.tagesgeld]!.eingelesenBis, isNull);
      expect(s[k.karteAlt]!.eingelesenBis, isNull);
      expect(s[k.giro]!.anfang, (stand: 2350.0, am: DateTime.utc(2026)));
      expect(s[k.giro]!.abgleiche.map((a) => a.datum),
          [DateTime.utc(2026, 8, 31), DateTime.utc(2026, 10, 31)]);
    });

    test('bei gleichem Ende gilt der spätere Einlesevorgang', () async {
      final k = await legeBeispielhaushaltAn(db);
      await db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
            kontoId: k.giro,
            dateiname: const Value('giro_nochmal.csv'),
            eingelesenAm: DateTime.utc(2026, 11, 20),
            von: DateTime.utc(2026, 11, 10),
            bis: DateTime.utc(2026, 11, 19),
          ));
      final s = await staende(beispiel());
      expect(s[k.giro]!.eingelesenBis,
          (bis: DateTime.utc(2026, 11, 19), datei: 'giro_nochmal.csv'));
    });

    test('mit einem anderen Stichtag rechnet er neu', () async {
      final k = await legeBeispielhaushaltAn(db);
      final c = container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(DateTime.utc(2026, 10, 31)),
      ]);
      final s = await staende(c);
      expect(centVon(s[k.giro]!.standHeute!), 280145);
      expect(centVon(s[k.haushalt]!.standHeute!), 45231);
    });

    test('ohne Anfangsstand: kein Stand, kein „abgestimmt bis“, nichts davor', () async {
      final k = await legeBeispielhaushaltAn(db);
      await (db.update(db.konten)..where((x) => x.id.equals(k.giro))).write(
          const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null)));
      final s = await staende(beispiel());
      final giro = s[k.giro]!;
      expect(
        (giro.anfang, giro.standHeute, giro.abgestimmtBis, giro.davor, giro.abgestimmtBisAnfang),
        (null, null, null, 0, false),
      );
      expect(giro.abweichungen, isEmpty);
      expect(giro.bewegungen, hasLength(13));
    });

    test('Bewegungen je Konto zählen nur beim eigenen Konto', () async {
      final k = await legeBeispielhaushaltAn(db);
      Future<int> buchung(int? kontoId, String typ, double betrag, {int? gegenkonto}) =>
          db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2026, 11, 19),
                beschreibung: 'Test',
                kategorie: 'Sonstiges',
                typ: typ,
                betrag: betrag,
                kontoId: Value(kontoId),
                gegenkontoId: Value(gegenkonto),
              ));
      final null0 = await buchung(0, buchungstypAusgabe, 5);
      final fremd = await buchung(999, buchungstypAusgabe, 7);
      final zufluss = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 19),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Hausrat',
            betrag: 20,
            kontoId: Value(k.haushalt),
            zufluss: const Value(true),
          ));

      final konten = await db.select(db.konten).get();
      final buchungen = await db.select(db.buchungen).get();
      final zahlungen = await db.select(db.zahlungen).get();
      final je = bewegungenJeKonto(konten, buchungen, zahlungen);

      expect(je.keys.toSet(), {k.giro, k.haushalt, k.visa, k.tagesgeld, k.karteAlt});
      final alle = [for (final b in je.values) ...b];
      expect(alle.where((b) => !b.zahlung && (b.id == null0 || b.id == fremd)), isEmpty);
      expect(je.values.fold<int>(0, (n, b) => n + b.length),
          buchungen.length + zahlungen.length - 2);

      // Die drei Zeilen ohne Konto gehören zum Konto aus der Umstellung.
      expect(je[k.giro]!.where((b) => b.datum.year == 2025), hasLength(3));

      // Die Umbuchung vom 02.11. zählt je Seite genau einmal.
      List<double> am0211(int konto) => [
            for (final b in je[konto]!)
              if (b.datum == DateTime.utc(2026, 11, 2) && centVon(b.betrag).abs() == 40000)
                b.betrag,
          ];
      expect(am0211(k.giro), [-400.0]);
      expect(am0211(k.haushalt), [400.0]);

      // Eine Zahlung mit Zufluss ist ein Eingang, sonst ein Abgang.
      expect(je[k.haushalt]!.singleWhere((b) => b.zahlung && b.id == zufluss).betrag, 20);
      expect(je[k.giro]!.where((b) => b.zahlung).map((b) => b.betrag).every((b) => b < 0), isTrue);

      // Ohne Konto aus der Umstellung fehlen die Zeilen ohne Konto.
      final ohneBestand = [for (final x in konten) x.copyWith(bestand: false)];
      final ohne = bewegungenJeKonto(ohneBestand, buchungen, zahlungen);
      expect(ohne[k.giro]!.where((b) => b.datum.year == 2025), isEmpty);
      expect(ohne[k.giro]!.length, je[k.giro]!.length - 3);
    });

    test('lädt, solange die Buchungen keinen Wert haben, und reicht Fehler weiter', () async {
      await legeBeispielhaushaltAn(db);
      final nie = StreamController<List<BuchungZeile>>();
      addTearDown(() => unawaited(nie.close()));
      final c = beispiel(ueberschreiben: [buchungenProvider.overrideWith((ref) => nie.stream)]);
      final abo = c.listen(kontostaendeProvider, (_, _) {});
      addTearDown(abo.close);
      for (var i = 0; i < 50; i++) {
        await pumpEventQueue();
      }
      expect(c.read(kontostaendeProvider), isA<AsyncLoading<Map<int, Kontostandinfo>>>());
      expect(c.read(kontostaendeLadenProvider), isTrue);
      c.dispose();

      final f = container = beispiel(ueberschreiben: [
        buchungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      final abo2 = f.listen(kontostaendeProvider, (_, _) {});
      addTearDown(abo2.close);
      for (var i = 0; i < 100 && !f.read(kontostaendeProvider).hasError; i++) {
        await pumpEventQueue();
      }
      final wert = f.read(kontostaendeProvider);
      expect(wert.hasError, isTrue);
      expect(wert.error, isA<StateError>());
    });

    test('ohne Einlesevorgänge ist „eingelesen bis“ überall leer', () async {
      final k = await legeBeispielhaushaltAn(db, mitEinlesevorgaengen: false);
      final s = await staende(beispiel());
      for (final id in [k.giro, k.haushalt, k.visa, k.tagesgeld, k.karteAlt]) {
        expect(s[id]!.eingelesenBis, isNull);
      }
      expect(await db.select(db.importlaeufe).get(), isEmpty);
      expect((await db.select(db.importzeilen).get()).map((z) => z.importlaufId).toSet(), {null});
    });

    test('das Ladekennzeichen ist wahr, solange eine Quelle mit altem Wert neu lädt', () async {
      final k = await legeBeispielhaushaltAn(db);
      final erster = await db.select(db.kontoabgleiche).get();
      var aufrufe = 0;
      final nie = StreamController<List<KontoabgleichZeile>>();
      addTearDown(() => unawaited(nie.close()));
      final c = beispiel(ueberschreiben: [
        kontoabgleicheProvider.overrideWith(
          (ref) => aufrufe++ == 0 ? Stream.value(erster) : nie.stream,
        ),
      ]);
      final s = await staende(c);
      final laden = c.listen(kontostaendeLadenProvider, (_, _) {});
      addTearDown(laden.close);
      expect(s[k.giro]!.abgestimmtBis, DateTime.utc(2026, 8, 31));
      expect(c.read(kontostaendeLadenProvider), isFalse);

      // Neu laden: Der Strom behält seinen alten Wert, bis ein neuer kommt.
      c.invalidate(kontoabgleicheProvider);
      await pumpEventQueue();
      expect(c.read(kontoabgleicheProvider).isLoading, isTrue);
      expect(c.read(kontoabgleicheProvider).hasValue, isTrue);
      expect(c.read(kontostaendeLadenProvider), isTrue);
      expect(c.read(kontostaendeProvider).value?[k.giro]?.abgestimmtBis,
          DateTime.utc(2026, 8, 31));

      nie.add(erster);
      await pumpEventQueue();
      expect(c.read(kontostaendeLadenProvider), isFalse);
    });

    test('Anzeige eines Kontos, einer gespeicherten id und des Inhabers', () async {
      final k = await legeBeispielhaushaltAn(db);
      final konten = await db.select(db.konten).get();
      KontoZeile zeile(int id) => konten.singleWhere((x) => x.id == id);
      expect(kontoAnzeige(zeile(k.karteAlt)), 'Karte alt (geschlossen am 31.03.2026)');
      expect(kontoAnzeige(zeile(k.giro)), 'Giro Alltag');
      expect(kontoAnzeigeZuId(k.visa, konten), 'Visa Beispielbank');
      expect(kontoAnzeigeZuId(k.karteAlt, konten), 'Karte alt (geschlossen am 31.03.2026)');
      expect(kontoAnzeigeZuId(999, konten), 'unbekanntes Konto');
      expect(kontoAnzeigeZuId(0, konten), 'unbekanntes Konto');
      const namen = ('Jana', 'Tom');
      expect(inhaberAnzeige('Person 1', namen), 'Jana');
      expect(inhaberAnzeige('Person 2', namen), 'Tom');
      expect(inhaberAnzeige('Gemeinsam', namen), 'Gemeinsam');
      expect(inhaberAnzeige('Oma', namen), 'Oma');
    });
  });

  test('Altstand: Der Stand des Kontos aus der Umstellung trifft den gespeicherten Abgleich',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung-konten');
    final datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
    File('test/fixtures/schema/finanzplanung-v20.sqlite').copySync(datei.path);
    // Statt der leeren Datenbank gilt hier die Kopie. Sie muss zu sein, bevor
    // der Ordner weg kann; das allgemeine Abräumen schließt danach eine leere.
    await db.close();
    final alt = AppDatenbank(NativeDatabase(datei));
    final c = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(alt),
      stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 31)),
    ]);
    addTearDown(() async {
      c.dispose();
      await alt.close();
      ordner.deleteSync(recursive: true);
      db = AppDatenbank(NativeDatabase.memory());
    });

    final konten = await alt.select(alt.konten).get();
    final bestand = bestandskontoId([for (final k in konten) k.kern])!;
    final konto = konten.singleWhere((k) => k.id == bestand);
    final anfang = (stand: konto.anfangsstand!, am: konto.anfangsstandAm!);
    final je = bewegungenJeKonto(
      konten,
      await alt.select(alt.buchungen).get(),
      await alt.select(alt.zahlungen).get(),
    );
    final abgleich = (await (alt.select(alt.kontoabgleiche)
              ..where((a) =>
                  a.kontoId.equals(bestand) & a.datum.equalsValue(DateTime.utc(2026, 12, 31))))
            .getSingle())
        .kontostand;
    expect(centVon(kontostandAm(anfang, je[bestand]!, DateTime.utc(2026, 12, 31))!),
        centVon(abgleich));

    final abo = c.listen(kontostaendeProvider, (_, _) {});
    addTearDown(abo.close);
    for (var i = 0; i < 200 && !c.read(kontostaendeProvider).hasValue; i++) {
      await pumpEventQueue();
    }
    final info = c.read(kontostaendeProvider).requireValue[bestand]!;
    expect(info.abweichungen, isEmpty);
    expect(info.abgestimmtBis, DateTime.utc(2026, 12, 31));
  });
}
