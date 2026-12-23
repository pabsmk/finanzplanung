import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  late AppDatenbank db;
  late AbrechnungenRepository repo;
  ProviderContainer? container;

  // Stichtag 20.12.2026; die App kennt das Abhaken seit dem 01.12.2026. Beides
  // steht fest, damit kein Ergebnis vom Tag abhängt, an dem der Test läuft.
  final stichtag = tag(2026, 12, 20);
  const offenAb = '2026-12-01';

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 20, 8));
    repo = AbrechnungenRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.einmaligOffenAb, offenAb);
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  void anbieter({DateTime? am, List<Override> dazu = const []}) {
    container?.dispose();
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(am ?? stichtag),
      // Vor der Erinnerungsstunde, damit auch Erinnerungen am Stichtag zählen.
      uhrProvider.overrideWithValue(() => DateTime(2026, 12, 20, 8)),
      ...dazu,
    ]);
  }

  /// Der Wert von [anbieter], sobald er da ist – alles kommt als Strom aus der
  /// Datenbank.
  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) {
    final fertig = Completer<T>();
    final abo = container!.listen<AsyncValue<T>>(anbieter, (_, neu) {
      if (neu.hasValue && !fertig.isCompleted) fertig.complete(neu.requireValue);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<int> posten(
    String name,
    DateTime? faellig, {
    double betrag = -100,
    bool beruecksichtigen = true,
  }) =>
      db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: name,
            faelligAm: Value(faellig),
            betrag: betrag,
            beruecksichtigen: Value(beruecksichtigen),
          ));

  /// Die Termine einmaliger Posten in [liste].
  List<Termin> postentermine(Terminliste liste) => [
        for (final t in liste.termine)
          if (t.eintrag.art == Terminart.abrechnung) t,
      ];

  /// Die Bezeichnungen der Termine einmaliger Posten aus [anbieter].
  Future<List<String>> namen(ProviderListenable<AsyncValue<Terminliste>> anbieter) async =>
      [for (final t in postentermine(await wert(anbieter))) t.eintrag.bezeichnung];

  group('Termine einmaliger Posten', () {
    test('offen und überfällig ergeben einen Termin, überfällig rot und dringend', () async {
      await posten('Offen', tag(2027, 1, 15));
      await posten('Überfällig', tag(2026, 12, 5));
      anbieter();

      final liste = await wert(terminlisteProvider);
      final termine = postentermine(liste);
      expect([for (final t in termine) (t.eintrag.bezeichnung, t.datum)], [
        ('Abrechnung: Überfällig', tag(2026, 12, 5)),
        ('Abrechnung: Offen', tag(2027, 1, 15)),
      ]);
      expect(termine[0].tage, -15);
      expect(termine[0].dringlichkeit, Dringlichkeit.ueberfaellig);
      expect(termine[1].dringlichkeit, Dringlichkeit.dringend);
      expect(liste.anzahl(Dringlichkeit.ueberfaellig), 1);
      expect(liste.dringend, 2);
    });

    test('heute fällig ist offen und dringend, nicht überfällig', () async {
      await posten('Heute', stichtag);
      anbieter();
      final t = postentermine(await wert(terminlisteProvider)).single;
      expect(t.tage, 0);
      expect(t.dringlichkeit, Dringlichkeit.dringend);
    });

    test('ein abgehakter Posten ist kein Termin – auch nicht in Rohliste und Erinnerungen',
        () async {
      final ueberfaellig = await posten('Überfällig', tag(2026, 12, 5));
      final kuenftig = await posten('Künftig', tag(2027, 1, 15));
      await repo.alsBezahltAbhaken(ueberfaellig, bezahltAm: tag(2026, 12, 6));
      await repo.alsBezahltAbhaken(kuenftig, bezahltAm: stichtag, istBetrag: -90);
      anbieter();

      expect(await namen(rohtermineProvider), isEmpty);
      expect(await namen(erinnerungstermineProvider), isEmpty);
      expect(await namen(terminlisteProvider), isEmpty);
      final plan = await wert(erinnerungsplanProvider);
      expect(
        plan.any((e) => e.posten.any((p) => p.termin.eintrag.art == Terminart.abrechnung)),
        isFalse,
      );
      // Der Haken steht am Posten, nicht im Verlauf der erledigten Termine.
      expect(await wert(erledigteTermineProvider), isEmpty);
    });

    test('ein künftiger Posten wird erinnert, bis er abgehakt ist', () async {
      final id = await posten('Künftig', tag(2027, 1, 15));
      anbieter();
      final vorher = await wert(erinnerungsplanProvider);
      expect(
        [
          for (final e in vorher)
            for (final p in e.posten)
              if (p.termin.eintrag.bezeichnung == 'Abrechnung: Künftig') e.zeitpunkt,
        ],
        [DateTime(2027, 1, 8, 9), DateTime(2027, 1, 15, 9)],
      );

      await repo.alsBezahltAbhaken(id, bezahltAm: stichtag);
      anbieter();
      final nachher = await wert(erinnerungsplanProvider);
      expect(
        nachher.any((e) => e.posten.any((p) => p.termin.eintrag.art == Terminart.abrechnung)),
        isFalse,
      );
    });

    test('fällig vor dem Tag „offen ab“: kein Termin; genau am Tag: Termin', () async {
      await posten('Früher', tag(2026, 11, 30));
      await posten('Am Tag', tag(2026, 12, 1));
      anbieter();

      expect(await namen(rohtermineProvider), ['Abrechnung: Am Tag']);
      final t = postentermine(await wert(terminlisteProvider)).single;
      expect(t.datum, tag(2026, 12, 1));
      expect(t.dringlichkeit, Dringlichkeit.ueberfaellig);
    });

    for (final (fall, setzen) in <(String, Future<void> Function())>[
      ('fehlt', () => db.customStatement(
            'DELETE FROM einstellungen WHERE schluessel = ?',
            [Einstellung.einmaligOffenAb.schluessel],
          )),
      ('ist leer', () => db.setzeEinstellung(Einstellung.einmaligOffenAb, '')),
      ('ist unlesbar', () => db.setzeEinstellung(Einstellung.einmaligOffenAb, '01.12.2026')),
    ]) {
      test('der Tag „offen ab“ $fall: vergangene Posten ohne Termin, künftige mit', () async {
        await posten('Überfällig', tag(2026, 12, 5));
        await posten('Gestern', tag(2026, 12, 19));
        await posten('Heute', stichtag);
        await posten('Künftig', tag(2027, 1, 15));
        await setzen();
        anbieter();

        expect(await wert(einmaligOffenAbProvider), isNull);
        expect(await namen(terminlisteProvider), ['Abrechnung: Heute', 'Abrechnung: Künftig']);
      });
    }

    test('„Im Plan berücksichtigen: Nein“ ergibt wie bisher keinen Termin', () async {
      await posten('Vergangen ohne Plan', tag(2026, 12, 5), beruecksichtigen: false);
      await posten('Künftig ohne Plan', tag(2027, 1, 15), beruecksichtigen: false);
      await posten('Künftig', tag(2027, 1, 20));
      anbieter();

      expect(await namen(rohtermineProvider), ['Abrechnung: Künftig']);
    });

    test('ohne Fälligkeit wie bisher kein Termin', () async {
      await posten('Ohne Tag', null);
      anbieter();
      expect(await namen(rohtermineProvider), isEmpty);
    });

    test('ein zurückgenommener Haken bringt den Termin zurück', () async {
      final id = await posten('Überfällig', tag(2026, 12, 5));
      await repo.alsBezahltAbhaken(id, bezahltAm: tag(2026, 12, 6));
      anbieter();
      expect(await namen(terminlisteProvider), isEmpty);

      await repo.bezahltZuruecknehmen(id);
      anbieter();
      final t = postentermine(await wert(terminlisteProvider)).single;
      expect(t.eintrag.bezeichnung, 'Abrechnung: Überfällig');
      expect(t.dringlichkeit, Dringlichkeit.ueberfaellig);
    });

    test('der Haken wirkt sofort, ohne die Anbieter neu aufzubauen', () async {
      final id = await posten('Überfällig', tag(2026, 12, 5));
      anbieter();
      final fertig = Completer<void>();
      final abo = container!.listen<AsyncValue<Terminliste>>(terminlisteProvider, (_, neu) {
        if (neu.hasValue && postentermine(neu.requireValue).isEmpty && !fertig.isCompleted) {
          fertig.complete();
        }
      });
      addTearDown(abo.close);
      expect(await namen(terminlisteProvider), ['Abrechnung: Überfällig']);

      await repo.alsBezahltAbhaken(id, bezahltAm: stichtag);
      await fertig.future.timeout(const Duration(seconds: 10));
    });

    for (final zustand in <AsyncValue<DateTime?>>[
      const AsyncLoading(),
      AsyncError(StateError('nicht lesbar'), StackTrace.empty),
    ]) {
      final wie = zustand.isLoading ? 'lädt' : 'hat einen Fehler';
      test('der Tag „offen ab“ $wie: die Termine ebenso', () async {
        await posten('Künftig', tag(2027, 1, 15));
        anbieter(dazu: [einmaligOffenAbProvider.overrideWithValue(zustand)]);
        for (final p in [rohtermineProvider, erinnerungstermineProvider, terminlisteProvider]) {
          container!.listen(p, (_, _) {});
        }
        await wert(abrechnungenProvider);
        await wert(einstellungenProvider);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await pumpEventQueue();

        for (final p in [rohtermineProvider, erinnerungstermineProvider, terminlisteProvider]) {
          final w = container!.read(p);
          expect(w.hasValue, isFalse, reason: '$p');
          expect(w.isLoading, zustand.isLoading, reason: '$p');
          expect(w.hasError, zustand.hasError, reason: '$p');
          if (zustand.hasError) expect(w.error, same(zustand.error), reason: '$p');
        }
      });
    }
  });

  group('Startseite', () {
    test('zählt nur überfällige Posten, die im Plan zählen', () async {
      anbieter();
      expect((await wert(dashboardProvider)).postenUeberfaellig, 0);

      await posten('Überfällig', tag(2026, 12, 5));
      await posten('Am Tag', tag(2026, 12, 1), betrag: 50);
      await posten('Ohne Plan', tag(2026, 12, 8), beruecksichtigen: false);
      await posten('Früher', tag(2026, 11, 30));
      await posten('Heute', stichtag);
      final bezahlt = await posten('Bezahlt', tag(2026, 12, 2));
      await repo.alsBezahltAbhaken(bezahlt, bezahltAm: tag(2026, 12, 2));
      anbieter();

      expect((await wert(dashboardProvider)).postenUeberfaellig, 2);
    });

    test('zählt auch einen überfälligen Posten aus einem früheren Jahr', () async {
      await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2025-12-01');
      await posten('Vorjahr', tag(2025, 12, 10));
      await posten('Vor dem Tag', tag(2025, 11, 30), betrag: -40);
      anbieter();

      expect(await wert(ueberfaelligePostenZaehlungProvider), (anzahl: 1, summe: -100.0));
      expect((await wert(dashboardProvider)).postenUeberfaellig, 1);
    });

    test('ohne lesbaren Tag „offen ab“ ist nichts überfällig', () async {
      await posten('Überfällig', tag(2026, 12, 5));
      await db.setzeEinstellung(Einstellung.einmaligOffenAb, '');
      anbieter();
      expect((await wert(dashboardProvider)).postenUeberfaellig, 0);
    });

    test('lädt die Zählung, lädt die Startseite; ihr Fehler ist der Fehler der Startseite',
        () async {
      for (final zustand in <AsyncValue<DateTime?>>[
        const AsyncLoading(),
        AsyncError(StateError('nicht lesbar'), StackTrace.empty),
      ]) {
        anbieter(dazu: [einmaligOffenAbProvider.overrideWithValue(zustand)]);
        container!.listen(dashboardProvider, (_, _) {});
        await wert(jahresplanProvider);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await pumpEventQueue();
        final w = container!.read(dashboardProvider);
        expect(w.hasValue, isFalse, reason: '$zustand');
        expect(w.isLoading, zustand.isLoading, reason: '$zustand');
        expect(w.hasError, zustand.hasError, reason: '$zustand');
      }
    });

    test('die Hinweise ohne Befund beginnen zugeklappt und schalten um', () {
      anbieter();
      expect(container!.read(hinweiseAufgeklapptProvider), isFalse);
      container!.read(hinweiseAufgeklapptProvider.notifier).umschalten();
      expect(container!.read(hinweiseAufgeklapptProvider), isTrue);
      container!.read(hinweiseAufgeklapptProvider.notifier).umschalten();
      expect(container!.read(hinweiseAufgeklapptProvider), isFalse);
    });
  });
}
