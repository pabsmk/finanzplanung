import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  group('Vertrag endet', () {
    test('steht bis einschließlich des letzten Tags da, ab dem Folgetag nicht mehr', () {
      final ende = tag(2026, 12, 31);
      expect(vertragsendetag(endetAm: ende, stichtag: tag(2026, 12, 3)), ende);
      expect(vertragsendetag(endetAm: ende, stichtag: ende), ende);
      expect(vertragsendetag(endetAm: ende, stichtag: tag(2027, 1, 1)), isNull);
      expect(vertragsendetag(endetAm: null, stichtag: tag(2026, 12, 3)), isNull);
    });

    test('der Termin heißt nach dem Vertrag und gehört zu den Verträgen', () {
      final e = Termineintrag.vertragsende(vertrag: 'Strom', datum: tag(2026, 12, 31));
      expect(e.bezeichnung, 'Vertrag endet: Strom');
      expect(e.quelle, Terminquelle.vertraege);
      expect(e.bereich, 'Verträge');
    });
  });

  group('Sonderkündigung prüfen', () {
    final ab = tag(2027, 3, 1);

    test('erst einen Monat vorher, dann am Vortag, danach gar nicht', () {
      expect(sonderkuendigungstag(gueltigAb: ab, stichtag: tag(2026, 12, 3)), tag(2027, 2, 1));
      expect(sonderkuendigungstag(gueltigAb: ab, stichtag: tag(2027, 2, 1)), tag(2027, 2, 1));
      expect(sonderkuendigungstag(gueltigAb: ab, stichtag: tag(2027, 2, 2)), tag(2027, 2, 28));
      expect(sonderkuendigungstag(gueltigAb: ab, stichtag: tag(2027, 2, 28)), tag(2027, 2, 28));
      expect(sonderkuendigungstag(gueltigAb: ab, stichtag: tag(2027, 3, 1)), isNull);
    });

    test('der Termin heißt nach dem Vertrag und gehört zu den Verträgen', () {
      final e = Termineintrag.sonderkuendigungVertrag(vertrag: 'Strom', datum: tag(2027, 2, 1));
      expect(e.bezeichnung, 'Sonderkündigung prüfen: Strom');
      expect(e.quelle, Terminquelle.vertraege);
    });

    test('Windows erinnert für dieselbe Erhöhung zweimal – gewollt', () {
      List<(DateTime, String)> erinnerungen(DateTime stichtag) {
        final liste = berechneTermine(
          stichtag: stichtag,
          horizontMonate: 12,
          eintraege: [
            Termineintrag.sonderkuendigungVertrag(
              vertrag: 'Strom',
              datum: sonderkuendigungstag(gueltigAb: ab, stichtag: stichtag),
            ),
          ],
        );
        return [
          for (final e in planeErinnerungen(
            termine: liste.termine,
            jetzt: DateTime(stichtag.year, stichtag.month, stichtag.day, 8),
            vorlaufTage: 7,
            stunde: 9,
          ))
            (e.zeitpunkt, [for (final p in e.posten) p.termin.eintrag.bezeichnung].join(' | ')),
        ];
      }

      // Bis zum Monat vorher: am 01.02. selbst; der Vorlauf am 25.01. liegt zurück.
      expect(erinnerungen(tag(2027, 2, 1)), [
        (DateTime(2027, 2, 1, 9), 'Sonderkündigung prüfen: Strom'),
      ]);
      // Ab dem Tag danach: am Vortag des Wirksamwerdens und eine Woche davor.
      expect(erinnerungen(tag(2027, 2, 2)), [
        (DateTime(2027, 2, 21, 9), 'Sonderkündigung prüfen: Strom'),
        (DateTime(2027, 2, 28, 9), 'Sonderkündigung prüfen: Strom'),
      ]);
    });
  });

  group('Terminliste der Finanzmappe', () {
    late AppDatenbank db;
    ProviderContainer? container;

    setUp(() async {
      db = AppDatenbank(NativeDatabase.memory());
      await ladeMappe(db);
    });
    tearDown(() async {
      container?.dispose();
      container = null;
      await db.close();
    });

    final stichtag = tag(2026, 12, 3);

    void anbieter() => container = ProviderContainer(overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(stichtag),
          // Vor der Erinnerungsstunde, damit auch Erinnerungen am Stichtag zählen.
          uhrProvider.overrideWithValue(() => DateTime(2026, 12, 3, 8)),
        ]);

    /// Der Wert von [anbieter], sobald er da ist – alles kommt als Strom aus
    /// der Datenbank.
    Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) {
      final fertig = Completer<T>();
      final abo = container!.listen<AsyncValue<T>>(anbieter, (_, neu) {
        if (neu.hasValue && !fertig.isCompleted) fertig.complete(neu.requireValue);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    /// Die Termine der Verträge als (Bezeichnung, Tag), in der Reihenfolge der Liste.
    Future<List<(String, DateTime)>> vertragstermine() async {
      anbieter();
      final liste = await wert(terminlisteProvider);
      return [
        for (final t in liste.termine)
          if (t.eintrag.quelle == Terminquelle.vertraege) (t.eintrag.bezeichnung, t.datum),
      ];
    }

    /// Alle Bezeichnungen, an die Windows erinnern soll.
    Future<Set<String>> erinnert() async {
      final plan = await wert(erinnerungsplanProvider);
      return {
        for (final e in plan)
          for (final p in e.posten) p.termin.eintrag.bezeichnung,
      };
    }

    Future<int> idVon(String name) async =>
        (await (db.select(db.vertraege)..where((v) => v.name.equals(name))).getSingle()).id;

    Future<void> aendere(String name, VertraegeCompanion daten) async {
      final n = await (db.update(db.vertraege)..where((v) => v.name.equals(name))).write(daten);
      expect(n, 1);
    }

    Future<void> beitrag(String name, DateTime ab, double betrag, {bool erhoehung = true}) async =>
        db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
              vertragId: await idVon(name),
              gueltigAb: ab,
              betrag: betrag,
              erhoehungDurchAnbieter: Value(erhoehung),
            ));

    test('ohne neue Angaben dieselben Termine wie bisher', () async {
      final termine = await vertragstermine();
      expect(termine, contains(('Kündigungsfrist: Internet & Festnetz', tag(2026, 12, 31))));
      expect(termine, contains(('Kündigungsfrist: Strom', tag(2027, 4, 30))));
      expect(termine.map((t) => t.$1), everyElement(startsWith('Kündigungsfrist: ')));
      expect(termine, hasLength(8));
      expect(termine.map((t) => t.$1), isNot(contains('Kündigungsfrist: Zeitschriften-Abo')));
      expect(await erinnert(), contains('Kündigungsfrist: Internet & Festnetz'));
    });

    test('jederzeit kündbar und geprüft: keine Kündigungsfrist und keine Erinnerung', () async {
      final vorher = (await vertragstermine()).map((t) => t.$1);
      expect(vorher, containsAll(['Kündigungsfrist: Streaming-Abo', 'Kündigungsfrist: Strom']));
      expect(await erinnert(), contains('Kündigungsfrist: Streaming-Abo'));
      container!.dispose();

      await aendere('Streaming-Abo', const VertraegeCompanion(jederzeitKuendbar: Value(true)));
      await aendere('Strom', VertraegeCompanion(fristGeprueftBis: Value(tag(2027, 5, 31))));

      final termine = (await vertragstermine()).map((t) => t.$1);
      expect(termine, isNot(contains('Kündigungsfrist: Streaming-Abo')));
      expect(termine, isNot(contains('Kündigungsfrist: Strom')));
      expect(termine, hasLength(6));
      final erinnerungen = await erinnert();
      expect(erinnerungen, isNot(contains('Kündigungsfrist: Streaming-Abo')));
      expect(erinnerungen, isNot(contains('Kündigungsfrist: Strom')));
      expect(erinnerungen, contains('Kündigungsfrist: Internet & Festnetz'));
    });

    test('ein Vertrag mit Ende hat statt der Kündigungsfrist den Termin „Vertrag endet“',
        () async {
      await aendere(
          'Zeitschriften-Abo', VertraegeCompanion(endetAm: Value(tag(2026, 12, 31))));
      await aendere(
          'Internet & Festnetz', VertraegeCompanion(endetAm: Value(tag(2027, 1, 31))));

      final termine = await vertragstermine();
      expect(termine, contains(('Vertrag endet: Zeitschriften-Abo', tag(2026, 12, 31))));
      expect(termine, contains(('Vertrag endet: Internet & Festnetz', tag(2027, 1, 31))));
      expect(termine.map((t) => t.$1), isNot(contains('Kündigungsfrist: Zeitschriften-Abo')));
      expect(termine.map((t) => t.$1), isNot(contains('Kündigungsfrist: Internet & Festnetz')));
    });

    test('eine Erhöhung durch den Anbieter bringt „Sonderkündigung prüfen“, nur wenn sie zählt',
        () async {
      await beitrag('Internet & Festnetz', tag(2027, 3, 1), 44.99);
      // Vor dem Beginn ruht die Beitragsänderung; ohne Kennzeichen gibt es nichts zu prüfen.
      await beitrag('Internet & Festnetz', tag(2025, 1, 1), 34.99);
      await beitrag('Strom', tag(2027, 2, 1), 99, erhoehung: false);
      // Ein gekündigter Vertrag ohne Ende zählt nicht.
      await beitrag('Zeitschriften-Abo', tag(2027, 2, 1), 8.99);

      final termine = await vertragstermine();
      final sonder = [
        for (final t in termine)
          if (t.$1.startsWith('Sonderkündigung')) t,
      ];
      expect(sonder, [('Sonderkündigung prüfen: Internet & Festnetz', tag(2027, 2, 1))]);
      expect(await erinnert(), contains('Sonderkündigung prüfen: Internet & Festnetz'));
    });

    test('am selben Tag: Kündigungsfrist, dann Vertragsende, dann Sonderkündigung', () async {
      await aendere(
          'Zeitschriften-Abo', VertraegeCompanion(endetAm: Value(tag(2026, 12, 31))));
      // Ein Monat vorher wäre der 01.12.2026 – vorbei, also der Vortag.
      await beitrag('Strom', tag(2027, 1, 1), 105);

      final termine = await vertragstermine();
      expect(
        [
          for (final t in termine)
            if (t.$2 == tag(2026, 12, 31)) t.$1,
        ],
        [
          'Kündigungsfrist: Internet & Festnetz',
          'Kündigungsfrist: Streaming-Abo',
          'Vertrag endet: Zeitschriften-Abo',
          'Sonderkündigung prüfen: Strom',
        ],
      );
    });
  });
}
