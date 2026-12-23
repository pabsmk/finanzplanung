import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/termine/zahltermine.dart';
import 'package:finanzplanung/domain/vertraege/zahlungscheck.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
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

    void anbieter({DateTime? am}) => container = ProviderContainer(overrides: [
          datenbankProvider.overrideWithValue(db),
          stichtagProvider.overrideWithValue(am ?? stichtag),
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
    Future<List<(String, DateTime)>> vertragstermine({DateTime? am}) async {
      anbieter(am: am);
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
      expect(termine.where((t) => t.$1.startsWith('Kündigungsfrist: ')), hasLength(8));
      expect(termine.where((t) => t.$1.startsWith('Beitrag fällig: ')), [
        ('Beitrag fällig: Kfz-Versicherung (${euro(540)})', tag(2027, 1, 2)),
        ('Beitrag fällig: Hausratversicherung (${euro(98)})', tag(2027, 7, 1)),
        ('Beitrag fällig: Privathaftpflicht (${euro(65)})', tag(2027, 7, 1)),
      ]);
      expect(termine, hasLength(11));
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
      expect(termine, hasLength(9));
      final erinnerungen = await erinnert();
      expect(erinnerungen, isNot(contains('Kündigungsfrist: Streaming-Abo')));
      expect(erinnerungen, isNot(contains('Kündigungsfrist: Strom')));
      expect(erinnerungen, contains('Kündigungsfrist: Internet & Festnetz'));
    });

    test('eine geprüfte Frist ohne Verlängerung: keine Kündigungsfrist und keine Erinnerung',
        () async {
      // Ohne Verlängerung ist der 31.01.2027 das letzte kündbare Ende.
      await aendere(
          'Internet & Festnetz', const VertraegeCompanion(verlaengerungMonate: Value(0)));
      final vorher = await vertragstermine();
      expect(vorher, contains(('Kündigungsfrist: Internet & Festnetz', tag(2026, 12, 31))));
      container!.dispose();

      await aendere(
          'Internet & Festnetz', VertraegeCompanion(fristGeprueftBis: Value(tag(2027, 1, 31))));
      final termine = (await vertragstermine()).map((t) => t.$1);
      expect(termine, isNot(contains('Kündigungsfrist: Internet & Festnetz')));
      expect(termine, hasLength(vorher.length - 1));
      expect(await erinnert(), isNot(contains('Kündigungsfrist: Internet & Festnetz')));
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

    test('eine abgehakte Sonderkündigung bleibt weg, auch umbenannt und am Vortag', () async {
      await beitrag('Internet & Festnetz', tag(2027, 3, 1), 44.99);
      final id = await idVon('Internet & Festnetz');
      // Am 02.02.2027 ist der Termin vom Monat vorher auf den Vortag gerückt.
      final vorher = await vertragstermine(am: tag(2027, 2, 2));
      expect(vorher, contains(('Sonderkündigung prüfen: Internet & Festnetz', tag(2027, 2, 28))));
      container!.dispose();

      // Abgehakt noch am Monat vorher, danach umbenannt.
      await ErledigteTermineRepository(db).abhaken(
        schluessel: (art: Terminart.sonderkuendigungVertrag, kennung: '$id', anlass: '2027-03-01'),
        erledigtAm: tag(2027, 2, 1),
        bezeichnung: 'Sonderkündigung prüfen: Internet & Festnetz',
        bereich: 'Verträge',
      );
      await aendere('Internet & Festnetz', const VertraegeCompanion(name: Value('Internet')));

      final termine = await vertragstermine(am: tag(2027, 2, 2));
      expect(termine.where((t) => t.$1.startsWith('Sonderkündigung')), isEmpty);
      expect(termine, hasLength(vorher.length - 1));
      expect(
        (await erinnert()).where((n) => n.startsWith('Sonderkündigung')),
        isEmpty,
      );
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

    /// Die Termine „Beitrag fällig“ eines Vertrags als (Bezeichnung, Tag).
    Future<List<(String, DateTime)>> beitragstermine(String name, {DateTime? am}) async => [
          for (final t in await vertragstermine(am: am))
            if (t.$1.startsWith('Beitrag fällig: $name ')) t,
        ];

    test('ein gekündigter Jahresvertrag ohne Ende hat keinen fälligen Beitrag', () async {
      await aendere('Kfz-Versicherung', const VertraegeCompanion(status: Value('Gekündigt')));
      expect(await beitragstermine('Kfz-Versicherung'), isEmpty);
    });

    test('ein gekündigter Jahresvertrag zahlt bis einschließlich seines letzten Tags', () async {
      await aendere(
        'Kfz-Versicherung',
        VertraegeCompanion(status: const Value('Gekündigt'), endetAm: Value(tag(2027, 1, 2))),
      );
      expect(await beitragstermine('Kfz-Versicherung'), [
        ('Beitrag fällig: Kfz-Versicherung (${euro(540)})', tag(2027, 1, 2)),
      ]);
      container!.dispose();

      await aendere('Kfz-Versicherung', VertraegeCompanion(endetAm: Value(tag(2027, 1, 1))));
      expect(await beitragstermine('Kfz-Versicherung'), isEmpty);
    });

    test('am selben Tag steht der fällige Beitrag hinter dem Vertragsende', () async {
      await aendere('Kfz-Versicherung', VertraegeCompanion(endetAm: Value(tag(2027, 1, 2))));
      final termine = await vertragstermine();
      expect(
        [
          for (final t in termine)
            if (t.$2 == tag(2027, 1, 2)) t.$1,
        ],
        ['Vertrag endet: Kfz-Versicherung', 'Beitrag fällig: Kfz-Versicherung (${euro(540)})'],
      );
    });

    test('der Beitrag ist der, der am Zahltag gilt', () async {
      await beitrag('Kfz-Versicherung', tag(2027, 1, 1), 560, erhoehung: false);
      expect(await beitragstermine('Kfz-Versicherung'), [
        ('Beitrag fällig: Kfz-Versicherung (${euro(560)})', tag(2027, 1, 2)),
      ]);
    });

    test('eine neu erfasste Zahlung schiebt den fälligen Beitrag ein Jahr weiter', () async {
      await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: tag(2027, 1, 2),
            zahlungsart: 'Vertragszahlung',
            zuordnung: 'Kfz-Versicherung',
            betrag: 540,
          ));
      expect(await beitragstermine('Kfz-Versicherung', am: tag(2027, 1, 3)), [
        ('Beitrag fällig: Kfz-Versicherung (${euro(540)})', tag(2028, 1, 2)),
      ]);
    });

    test('ein Beitrag von 0 am Zahltag ergibt keinen Termin', () async {
      await beitrag('Kfz-Versicherung', tag(2027, 1, 1), 0, erhoehung: false);
      expect(await beitragstermine('Kfz-Versicherung'), isEmpty);
      final kfz = (await wert(vertragsuebersichtProvider))
          .singleWhere((v) => v.vertrag.name == 'Kfz-Versicherung');
      expect(kfz.beitragstermin, isNull);
    });

    test('ohne erfasste Zahlung zählt erst das Vertragsjahr, dann der Beginn', () async {
      Future<VertragMitStand> kfz() async {
        anbieter();
        return (await wert(vertragsuebersichtProvider))
            .singleWhere((v) => v.vertrag.name == 'Kfz-Versicherung');
      }

      // Mit Zahlung gibt der Zahlungscheck den Tag unter dem Intervall vor.
      final mitZahlung = await kfz();
      expect(mitZahlung.beitragstermin,
          (datum: tag(2027, 1, 2), herkunft: Beitragsherkunft.letzteZahlung));
      expect(mitZahlung.naechsterBeitragstag, mitZahlung.zahlungen.naechsteFaelligkeit);
      container!.dispose();

      await (db.delete(db.zahlungen)..where((z) => z.zuordnung.equals('Kfz-Versicherung'))).go();
      await aendere(
        'Kfz-Versicherung',
        VertraegeCompanion(beginn: Value(tag(2024, 3, 15)), laufzeitAb: Value(tag(2025, 1, 1))),
      );
      final ausVertragsjahr = await kfz();
      expect(ausVertragsjahr.beitragstermin,
          (datum: tag(2027, 1, 1), herkunft: Beitragsherkunft.vertragsjahr));
      expect(ausVertragsjahr.naechsterBeitragstag, tag(2027, 1, 1));
      container!.dispose();
      expect(await beitragstermine('Kfz-Versicherung'), [
        ('Beitrag fällig: Kfz-Versicherung (${euro(540)})', tag(2027, 1, 1)),
      ]);
      container!.dispose();

      await aendere('Kfz-Versicherung', const VertraegeCompanion(laufzeitAb: Value(null)));
      final ausBeginn = await kfz();
      expect(ausBeginn.beitragstermin,
          (datum: tag(2027, 3, 15), herkunft: Beitragsherkunft.beginn));
      expect(ausBeginn.naechsterBeitragstag, tag(2027, 3, 15));
    });

    test('unter dem Intervall steht die Fälligkeit des Zahlungschecks vor dem Beitragstermin',
        () async {
      // Die letzte Zahlung liegt über 30 Tage zurück: Der Zahlungscheck nennt
      // die versäumte Fälligkeit, der Beitragstermin schon den nächsten Zahltag.
      anbieter(am: tag(2027, 2, 15));
      final kfz = (await wert(vertragsuebersichtProvider))
          .singleWhere((v) => v.vertrag.name == 'Kfz-Versicherung');
      expect(kfz.zahlungen.naechsteFaelligkeit, tag(2027, 1, 2));
      expect(kfz.beitragstermin,
          (datum: tag(2028, 1, 2), herkunft: Beitragsherkunft.letzteZahlung));
      expect(kfz.naechsterBeitragstag, tag(2027, 1, 2));
    });

    test('ein monatlicher Vertrag hat weder Beitragstermin noch Tag unter dem Intervall',
        () async {
      anbieter();
      final strom = (await wert(vertragsuebersichtProvider))
          .singleWhere((v) => v.vertrag.name == 'Strom');
      expect(strom.beitragstermin, isNull);
      expect(strom.zahlungen.naechsteFaelligkeit, isNotNull);
      expect(strom.naechsterBeitragstag, isNull);
    });

    test('der fällige Beitrag hat Nummer und Zahltag als Kennung und lässt sich nicht abhaken',
        () async {
      anbieter();
      final liste = await wert(terminlisteProvider);
      final beitrag = liste.termine
          .singleWhere((t) => t.eintrag.bezeichnung.startsWith('Beitrag fällig: Kfz'))
          .eintrag;
      expect(beitrag.schluessel, (
        art: Terminart.beitragFaellig,
        kennung: '${await idVon('Kfz-Versicherung')}',
        anlass: '2027-01-02',
      ));
      expect(beitrag.art!.abhakbar, isFalse);
      expect(beitrag.bereich, 'Verträge');
    });

    group('„Beitrag fällig“ mit der Toleranz des Zahlungschecks', () {
      // Die Kfz-Versicherung zahlte zuletzt am 02.01.2026; ihr Zahltag ist der
      // 02.01.2027. Die Toleranz der Mappe ist die Vorgabe von 7 Tagen.
      final zahltag = tag(2027, 1, 2);

      /// Termin und Zahlungscheck der Kfz-Versicherung am Tag [am].
      Future<(Termin, Zahlungscheck)> kfzAm(DateTime am) async {
        container?.dispose();
        anbieter(am: am);
        final liste = await wert(terminlisteProvider);
        final termin = liste.termine
            .singleWhere((t) => t.eintrag.bezeichnung.startsWith('Beitrag fällig: Kfz'));
        final kfz = (await wert(vertragsuebersichtProvider))
            .singleWhere((v) => v.vertrag.name == 'Kfz-Versicherung');
        return (termin, kfz.zahlungen.check);
      }

      test('am 7. Tag nach dem Zahltag noch dringend, der Zahlungscheck mahnt nicht', () async {
        final (termin, check) = await kfzAm(tag(2027, 1, 9));
        expect(termin.datum, zahltag);
        expect(termin.tage, -7);
        expect(termin.eintrag.toleranzTage, 7);
        expect(termin.dringlichkeit, Dringlichkeit.dringend);
        expect(check, isNot(Zahlungscheck.ueberfaellig));
      });

      test('am 8. Tag überfällig – am selben Tag wie der Zahlungscheck', () async {
        final (termin, check) = await kfzAm(tag(2027, 1, 10));
        expect(termin.datum, zahltag);
        expect(termin.tage, -8);
        expect(termin.dringlichkeit, Dringlichkeit.ueberfaellig);
        expect(check, Zahlungscheck.ueberfaellig);
      });

      test('mit Toleranz 0 am Zahltag dringend, am Tag danach überfällig wie der Check',
          () async {
        await db.setzeEinstellung(Einstellung.toleranzZahlungTage, '0');
        final (amZahltag, checkAmZahltag) = await kfzAm(zahltag);
        expect(amZahltag.tage, 0);
        expect(amZahltag.eintrag.toleranzTage, 0);
        expect(amZahltag.dringlichkeit, Dringlichkeit.dringend);
        expect(checkAmZahltag, isNot(Zahlungscheck.ueberfaellig));

        final (danach, checkDanach) = await kfzAm(tag(2027, 1, 3));
        expect(danach.datum, zahltag);
        expect(danach.tage, -1);
        expect(danach.dringlichkeit, Dringlichkeit.ueberfaellig);
        expect(checkDanach, Zahlungscheck.ueberfaellig);
      });

      test('eine geänderte Toleranz wirkt sofort, ohne die Anbieter neu aufzubauen', () async {
        final (vorher, _) = await kfzAm(tag(2027, 1, 9));
        expect(vorher.dringlichkeit, Dringlichkeit.dringend);

        final fertig = Completer<Termin>();
        final abo = container!.listen<AsyncValue<Terminliste>>(terminlisteProvider, (_, neu) {
          if (!neu.hasValue || fertig.isCompleted) return;
          final kfz = neu.requireValue.termine
              .where((t) => t.eintrag.bezeichnung.startsWith('Beitrag fällig: Kfz'));
          if (kfz.length == 1 && kfz.single.eintrag.toleranzTage == 6) {
            fertig.complete(kfz.single);
          }
        });
        addTearDown(abo.close);

        await db.setzeEinstellung(Einstellung.toleranzZahlungTage, '6');
        final nachher = await fertig.future.timeout(const Duration(seconds: 10));
        expect(nachher.tage, -7);
        expect(nachher.dringlichkeit, Dringlichkeit.ueberfaellig);
      });

      test('mit Toleranz 40 bis zum Ende der Rückschau dringend, dann der nächste Zahltag',
          () async {
        await db.setzeEinstellung(Einstellung.toleranzZahlungTage, '40');
        final (amEnde, _) = await kfzAm(tag(2027, 2, 1));
        expect(amEnde.datum, zahltag);
        expect(amEnde.tage, -30);
        expect(amEnde.dringlichkeit, Dringlichkeit.dringend);

        final (danach, _) = await kfzAm(tag(2027, 2, 2));
        expect(danach.datum, tag(2028, 1, 2));
      });
    });
  });
}
