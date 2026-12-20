import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart' show Postenart;
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart' show sparzieluebersichtProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  group('Fällige und endende Einnahmen und Ausgaben der Finanzmappe', () {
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

    /// Der Wert von [anbieter], sobald er da ist – alles kommt als Strom aus
    /// der Datenbank.
    Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) {
      final fertig = Completer<T>();
      final abo = container!.listen<AsyncValue<T>>(anbieter, (_, neu) {
        if (neu.hasValue && !fertig.isCompleted) fertig.complete(neu.requireValue);
      }, fireImmediately: true);
      return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    /// Die Termine der Einnahmen und Ausgaben am Stichtag [am].
    Future<List<Termin>> postentermine({DateTime? am}) async {
      container?.dispose();
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(am ?? tag(2026, 12, 3)),
      ]);
      final liste = await wert(terminlisteProvider);
      return [
        for (final t in liste.termine)
          if (t.eintrag.quelle == Terminquelle.posten) t,
      ];
    }

    /// Dieselben Termine als (Bezeichnung, Tag).
    Future<List<(String, DateTime)>> paare({DateTime? am}) async =>
        [for (final t in await postentermine(am: am)) (t.eintrag.bezeichnung, t.datum)];

    Future<int> ausgabeId(String bezeichnung) async =>
        (await (db.select(db.ausgaben)..where((a) => a.bezeichnung.equals(bezeichnung)))
                .getSingle())
            .id;

    Future<void> ausgabe(String bezeichnung, AusgabenCompanion daten) async {
      final n = await (db.update(db.ausgaben)..where((a) => a.bezeichnung.equals(bezeichnung)))
          .write(daten);
      expect(n, 1);
    }

    Future<void> einnahme(String bezeichnung, EinnahmenCompanion daten) async {
      final n = await (db.update(db.einnahmen)..where((e) => e.bezeichnung.equals(bezeichnung)))
          .write(daten);
      expect(n, 1);
    }

    test('ohne Beginn und ohne künftiges Ende gibt es keine Termine', () async {
      expect(await postentermine(), isEmpty);
    });

    test('eine jährliche Ausgabe mit Beginn ist am nächsten Zahltag fällig', () async {
      await ausgabe('Kfz-Steuer', AusgabenCompanion(beginn: Value(tag(2024, 3, 10))));
      final termine = await postentermine();
      expect(
        [for (final t in termine) (t.eintrag.bezeichnung, t.datum)],
        [('Ausgabe fällig: Kfz-Steuer (${euro(168)})', tag(2027, 3, 10))],
      );
      expect(termine.single.eintrag.bereich, 'Einnahmen & Ausgaben');
      expect(termine.single.eintrag.art, Terminart.ausgabeFaellig);
    });

    test('am Zahltag steht der Termin mit 0 Tagen, am Folgetag rückt er weiter', () async {
      await ausgabe('Kfz-Steuer', AusgabenCompanion(beginn: Value(tag(2024, 3, 10))));
      final amTag = await postentermine(am: tag(2027, 3, 10));
      expect([for (final t in amTag) (t.datum, t.tage)], [(tag(2027, 3, 10), 0)]);
      expect(await paare(am: tag(2027, 3, 11)), [
        ('Ausgabe fällig: Kfz-Steuer (${euro(168)})', tag(2028, 3, 10)),
      ]);
    });

    test('fällig ist der Betrag, der am Zahltag gilt', () async {
      await ausgabe('Kfz-Steuer', AusgabenCompanion(beginn: Value(tag(2024, 3, 10))));
      await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
            ausgabeId: await ausgabeId('Kfz-Steuer'),
            gueltigAb: tag(2027, 1, 1),
            betrag: 180,
          ));
      expect(await paare(), [('Ausgabe fällig: Kfz-Steuer (${euro(180)})', tag(2027, 3, 10))]);
    });

    test('ein Betrag von 0 am Zahltag ergibt keinen Termin', () async {
      await ausgabe('Kfz-Steuer', AusgabenCompanion(beginn: Value(tag(2024, 3, 10))));
      await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
            ausgabeId: await ausgabeId('Kfz-Steuer'),
            gueltigAb: tag(2027, 1, 1),
            betrag: 0,
          ));
      expect(await postentermine(), isEmpty);
    });

    test('eine endende Einnahme steht bis einschließlich ihres letzten Tags da', () async {
      await einnahme('Nebenjob', EinnahmenCompanion(ende: Value(tag(2026, 12, 31))));
      expect(await paare(), [('Einnahme endet: Nebenjob', tag(2026, 12, 31))]);
      expect(await paare(am: tag(2026, 12, 31)), [('Einnahme endet: Nebenjob', tag(2026, 12, 31))]);
      expect(await paare(am: tag(2027, 1, 1)), isEmpty);
    });

    test('mit einem Nachfolger am Folgetag endet die Einnahme nicht', () async {
      await einnahme('Nebenjob', EinnahmenCompanion(ende: Value(tag(2026, 12, 31))));
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Nebenjob',
            kategorie: 'Nebeneinkommen',
            betrag: 450,
            intervall: 'monatlich',
            beginn: Value(tag(2027, 1, 1)),
          ));
      expect(await postentermine(), isEmpty);
    });

    test('fällt der letzte Zahltag auf das Ende, steht erst „fällig“, dann „endet“', () async {
      await einnahme(
        'Weihnachtsgeld (netto)',
        EinnahmenCompanion(beginn: Value(tag(2024, 11, 30)), ende: Value(tag(2027, 11, 30))),
      );
      expect(await paare(), [
        ('Einnahme fällig: Weihnachtsgeld (netto) (${euro(1400)})', tag(2027, 11, 30)),
        ('Einnahme endet: Weihnachtsgeld (netto)', tag(2027, 11, 30)),
      ]);
    });

    test('am selben Tag: Einnahme fällig, Ausgabe fällig, Einnahme endet, Ausgabe endet',
        () async {
      await einnahme(
        'Weihnachtsgeld (netto)',
        EinnahmenCompanion(beginn: Value(tag(2024, 3, 10)), ende: Value(tag(2027, 3, 10))),
      );
      await ausgabe(
        'Kfz-Steuer',
        AusgabenCompanion(beginn: Value(tag(2024, 3, 10)), ende: Value(tag(2027, 3, 10))),
      );
      expect(await paare(), [
        ('Einnahme fällig: Weihnachtsgeld (netto) (${euro(1400)})', tag(2027, 3, 10)),
        ('Ausgabe fällig: Kfz-Steuer (${euro(168)})', tag(2027, 3, 10)),
        ('Einnahme endet: Weihnachtsgeld (netto)', tag(2027, 3, 10)),
        ('Ausgabe endet: Kfz-Steuer', tag(2027, 3, 10)),
      ]);
    });

    test('auch eine Sparrate auf ein eigenes Konto ist fällig', () async {
      final konto = (await db.select(db.konten).get()).first.id;
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Bausparvertrag',
            kategorie: 'Sparen',
            art: 'Fix',
            betrag: 600,
            intervall: 'jährlich',
            beginn: Value(tag(2025, 6, 15)),
            zielkontoId: Value(konto),
          ));
      expect(await paare(), [('Ausgabe fällig: Bausparvertrag (${euro(600)})', tag(2027, 6, 15))]);
    });

    test('Kennung ist die Nummer des Postens, Anlass der Zahl- bzw. Endtag', () async {
      await ausgabe(
        'Kfz-Steuer',
        AusgabenCompanion(beginn: Value(tag(2024, 3, 10)), ende: Value(tag(2027, 12, 31))),
      );
      final id = '${await ausgabeId('Kfz-Steuer')}';
      final termine = await postentermine();
      expect([for (final t in termine) t.eintrag.schluessel], [
        (art: Terminart.ausgabeFaellig, kennung: id, anlass: '2027-03-10'),
        (art: Terminart.ausgabeEndet, kennung: id, anlass: '2027-12-31'),
      ]);
      expect(termine.every((t) => !t.eintrag.art!.abhakbar), isTrue);
    });

    for (final (art, name) in [
      (Postenart.einnahme, 'Einnahmen'),
      (Postenart.ausgabe, 'Ausgaben'),
    ]) {
      test('lädt die Übersicht der $name neu, lädt auch die Liste; ihren Fehler zeigt sie',
          () async {
        // Die Sparziele hängen über den Jahresplan auch an den Posten; hier
        // stehen sie fest, damit allein die Übersicht der Posten lädt.
        await postentermine();
        final sparziele = await wert(sparzieluebersichtProvider);
        container!.dispose();

        AsyncValue<List<PostenMitStand>> uebersicht = const AsyncData([]);
        container = ProviderContainer(overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(tag(2026, 12, 3)),
          sparzieluebersichtProvider.overrideWithValue(AsyncData(sparziele)),
          postenuebersichtProvider(art).overrideWith((ref) => uebersicht),
        ]);
        final abo = container!.listen(terminlisteProvider, (_, _) {});
        // Alle Quellen sind gelesen.
        await wert(rohtermineProvider);

        void setze(AsyncValue<List<PostenMitStand>> neu) {
          uebersicht = neu;
          container!.invalidate(postenuebersichtProvider(art));
        }

        setze(const AsyncLoading());
        expect(container!.read(rohtermineProvider).isLoading, isTrue);
        expect(container!.read(rohtermineProvider).hasValue, isFalse);
        expect(container!.read(terminlisteProvider).hasValue, isFalse);

        setze(AsyncError(StateError('kaputt'), StackTrace.empty));
        expect(container!.read(rohtermineProvider).error, isA<StateError>());
        expect(container!.read(terminlisteProvider).error, isA<StateError>());

        setze(const AsyncData([]));
        expect(container!.read(terminlisteProvider).hasValue, isTrue);
        abo.close();
      });
    }
  });
}
