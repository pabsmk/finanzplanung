import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/jahresplan/einmalige_posten.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Das Neuöffnen tauscht bewusst eine zweite Datenbank im Arbeitsspeicher ein.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2500');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  /// Die Anbieter mit festem [stichtag].
  ProviderContainer anbieter(DateTime stichtag, {List<Override> weitere = const []}) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
        ...weitere,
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

  Future<Jahresplan> plan(ProviderListenable<AsyncValue<Jahresplan>> anbieter) async =>
      (await sobald(anbieter, (AsyncValue<Jahresplan> p) => p.hasValue)).requireValue;

  Future<void> jahrAbschliessen(int jahr) => db.into(db.jahre).insert(JahreCompanion.insert(
        jahr: Value(jahr),
        einnahmen: 0,
        ausgaben: 0,
        gesamtvermoegen: 0,
        schulden: 0,
      ));

  group('folgejahrplanProvider', () {
    setUp(() async {
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Gehalt',
            kategorie: 'Gehalt',
            betrag: 3000,
            intervall: 'monatlich',
          ));
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Miete',
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: 1200,
            intervall: 'monatlich',
          ));
      await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: 'Nebenkosten 2025',
            faelligAm: Value(tag(2026, 11, 14)),
            betrag: -242,
          ));
      await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: 'Strom 2026',
            faelligAm: Value(tag(2027, 3, 15)),
            betrag: 180,
          ));
      // Im Planjahr ein Monat mit Ist, dazu Buchung und Zahlung im Januar des
      // Folgejahrs – die zählen weder hier noch dort.
      for (final (datum, betrag) in [(tag(2026, 11, 3), 900.0), (tag(2027, 1, 5), 450.0)]) {
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: datum,
              beschreibung: 'Einkauf',
              kategorie: 'Lebensmittel',
              typ: 'Ausgabe',
              betrag: betrag,
            ));
      }
      await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: tag(2027, 1, 3),
            zahlungsart: 'Vertragszahlung',
            zuordnung: 'Fitnessstudio',
            betrag: 39,
          ));
    });

    test('rechnet das Jahr nach dem Planjahr ab dessen Kontostand am 31.12.', () async {
      anbieter(tag(2026, 12, 3));
      final planjahr = await plan(jahresplanProvider);
      final vorschau = await plan(folgejahrplanProvider);

      expect(planjahr.jahr, 2026);
      // 2.500 + 12 × 1.800 − 242
      expect(planjahr.kontostandJahresende, 23858);
      expect(vorschau.jahr, 2027);
      expect(vorschau.anfangssaldo, planjahr.kontostandJahresende);
      // Dieselbe Rechnung wie die Domäne mit denselben Eingaben.
      final erwartet = berechneFolgejahr(
        plan: planjahr,
        einnahmen: [(monatlich: 3000, beginn: null, ende: null)],
        ausgaben: [(monatlich: 1200, beginn: null, ende: null)],
        abrechnungen: [
          (faelligAm: tag(2026, 11, 14), betrag: -242, beruecksichtigen: true),
          (faelligAm: tag(2027, 3, 15), betrag: 180, beruecksichtigen: true),
        ],
      );
      for (final (i, m) in vorschau.monate.indexed) {
        expect(m.kontostand, erwartet.monate[i].kontostand, reason: 'Monat ${i + 1}');
        expect(m.abrechnungen, erwartet.monate[i].abrechnungen, reason: 'Monat ${i + 1}');
      }
      expect(vorschau.kontostandJahresende, 23858 + 12 * 1800 + 180);
    });

    test('Buchungen und Zahlungen im Folgejahr sind kein Ist – weder dort noch im Planjahr',
        () async {
      anbieter(tag(2027, 1, 7));
      final planjahr = await plan(jahresplanProvider);
      final vorschau = await plan(folgejahrplanProvider);

      for (final m in vorschau.monate) {
        expect(m.istEinnahmen, 0);
        expect(m.istAusgaben, 0);
        expect(m.abweichungAusgaben, isNull);
      }
      expect(planjahr.summe((m) => m.istAusgaben), 900);
      expect(planjahr.monate[10].istAusgaben, 900);
      expect(planjahr.monate.first.istAusgaben, 0);
    });
  });

  group('vorschauMoeglichProvider', () {
    test('solange die Quellen laden, nicht angeboten; danach ja', () async {
      anbieter(tag(2026, 12, 3));
      expect(container!.read(vorschauMoeglichProvider), isNull);
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);
    });

    test('auch im Januar des Folgejahrs', () async {
      anbieter(tag(2027, 1, 5));
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);
    });

    test('nicht, wenn das Planjahr abgeschlossen ist', () async {
      anbieter(tag(2026, 12, 3));
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);
      await jahrAbschliessen(2026);
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m == false), isFalse);
    });

    test('ein anderes abgeschlossenes Jahr ändert nichts', () async {
      await jahrAbschliessen(2025);
      anbieter(tag(2026, 12, 3));
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);
    });

    test('nicht für ein Folgejahr, das schon vorbei ist', () async {
      await db.setzeEinstellung(Einstellung.planjahr, '2024');
      anbieter(tag(2027, 1, 5));
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isFalse);
    });

    test('nicht, solange die Einstellungen neu laden – ihr alter Wert zählt nicht', () async {
      var runde = 0;
      // Liefert nie: Die Einstellungen bleiben nach dem Neuaufbau beim Laden.
      final nie = StreamController<Map<String, String>>.broadcast();
      addTearDown(() => unawaited(nie.close()));
      anbieter(tag(2026, 12, 3), weitere: [
        einstellungenProvider.overrideWith((ref) => runde++ == 0
            ? Stream.value({Einstellung.planjahr.schluessel: '2026'})
            : nie.stream),
      ]);
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);

      container!.invalidate(einstellungenProvider);
      // Das Planjahr kommt weiter aus dem alten Wert …
      expect(container!.read(planjahrProvider), 2026);
      // … die Vorschau wird trotzdem nicht angeboten.
      expect(container!.read(vorschauMoeglichProvider), isNull);
    });

    test('nicht, wenn die Einstellungen nicht zu lesen sind', () async {
      anbieter(tag(2026, 12, 3), weitere: [
        einstellungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      await sobald(einstellungenProvider, (AsyncValue<Map<String, String>> e) => e.hasError);
      expect(container!.read(vorschauMoeglichProvider), isNull);
    });

    /// Die Anbieter über einer zweiten Datenbank nach dem Neuöffnen: Erst
    /// gilt [db], nach `invalidate(datenbankProvider)` das, was [danach]
    /// liefert. Die Einstellungen stehen fest, damit nur die abgeschlossenen
    /// Jahre neu laden.
    ProviderContainer neuoeffnen(AppDatenbank Function() danach) {
      var runde = 0;
      return container = ProviderContainer(overrides: [
        datenbankProvider.overrideWith((ref) => runde++ == 0 ? db : danach()),
        stichtagProvider.overrideWithValue(tag(2026, 12, 3)),
        einstellungenProvider
            .overrideWith((ref) => Stream.value({Einstellung.planjahr.schluessel: '2026'})),
      ]);
    }

    test('nicht, solange die abgeschlossenen Jahre neu laden – ihr alter Wert zählt nicht',
        () async {
      final andere = AppDatenbank(NativeDatabase.memory());
      // Erst die Anbieter weg, sonst wartet das Schließen auf ihren Strom.
      addTearDown(() async {
        container?.dispose();
        container = null;
        await andere.close();
      });
      await andere.into(andere.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 0,
            ausgaben: 0,
            gesamtvermoegen: 0,
            schulden: 0,
          ));
      neuoeffnen(() => andere);
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);

      container!.invalidate(datenbankProvider);
      // Die Jahre der vorigen Datenbank gelten nicht mehr …
      expect(container!.read(vorschauMoeglichProvider), isNull);
      // … die der neuen sagen: 2026 ist abgeschlossen.
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isFalse);
    });

    test('nicht, wenn die abgeschlossenen Jahre nach dem Neuöffnen nicht zu lesen sind',
        () async {
      neuoeffnen(() => throw StateError('Im Ordner liegt keine Datenbank.'));
      expect(await sobald(vorschauMoeglichProvider, (bool? m) => m != null), isTrue);

      container!.invalidate(datenbankProvider);
      await pumpEventQueue();
      expect(container!.read(vorschauMoeglichProvider), isNull);
    });
  });

  group('einmalige Posten', () {
    setUp(() async {
      // Der Tag „offen ab“ steht fest – sonst hinge der Zustand der Posten am
      // Tag, an dem der Test läuft.
      await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-09-01');
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Gehalt',
            kategorie: 'Gehalt',
            betrag: 3000,
            intervall: 'monatlich',
          ));
    });

    Future<int> posten(
      String name, {
      DateTime? faellig,
      required double betrag,
      DateTime? bezahlt,
      double? ist,
      bool beruecksichtigen = true,
    }) =>
        db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: name,
              faelligAm: Value(faellig),
              betrag: betrag,
              bezahltAm: Value(bezahlt),
              istBetrag: Value(ist),
              beruecksichtigen: Value(beruecksichtigen),
            ));

    /// Der Plan ohne jeden Posten – zum Vergleich.
    Future<Jahresplan> ohnePosten() async {
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);
      container!.dispose();
      container = null;
      return p;
    }

    test('ein bezahlter Posten zählt im Monat der Zahlung mit dem tatsächlichen Betrag',
        () async {
      final vorher = await ohnePosten();
      await posten('Heizkosten', faellig: tag(2026, 3, 15), betrag: -400,
          bezahlt: tag(2026, 5, 20), ist: -430);
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);

      expect(p.monate[2].abrechnungen, 0);
      expect(p.monate[3].abrechnungen, 0);
      expect(p.monate[4].abrechnungen, -430);
      for (var i = 0; i < 4; i++) {
        expect(p.monate[i].kontostand, vorher.monate[i].kontostand, reason: 'Monat ${i + 1}');
      }
      for (var i = 4; i < 12; i++) {
        expect(p.monate[i].kontostand, vorher.monate[i].kontostand - 430,
            reason: 'Monat ${i + 1}');
      }
    });

    test('bezahlt im Folgejahr: fehlt im Dezember, zählt im Januar der Vorschau', () async {
      await posten('Wasser', faellig: tag(2026, 12, 15), betrag: -500,
          bezahlt: tag(2027, 1, 10), ist: -480);
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);
      final vorschau = await plan(folgejahrplanProvider);

      expect(p.monate[11].abrechnungen, 0);
      expect(p.summe((m) => m.abrechnungen), 0);
      expect(vorschau.monate[0].abrechnungen, -480);
      expect(vorschau.summe((m) => m.abrechnungen), -480);
    });

    test('fällig im Vorjahr, bezahlt im Planjahr: zählt im Monat der Zahlung wie geplant',
        () async {
      await posten('Strom 2025', faellig: tag(2025, 11, 20), betrag: -300,
          bezahlt: tag(2026, 1, 15));
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);

      expect(p.monate[0].abrechnungen, -300);
      expect(p.summe((m) => m.abrechnungen), -300);
    });

    test('ein bezahlter Posten, der nicht berücksichtigt wird, zählt nicht', () async {
      await posten('Kfz-Steuer', faellig: tag(2026, 6, 1), betrag: -200,
          bezahlt: tag(2026, 6, 3), ist: -210, beruecksichtigen: false);
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);

      for (final m in p.monate) {
        expect(m.abrechnungen, 0);
      }
    });

    test('ohne Fälligkeit, aber bezahlt: zählt im Monat der Zahlung', () async {
      await posten('Erstattung', betrag: 80, bezahlt: tag(2026, 4, 2));
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);

      expect(p.monate[3].abrechnungen, 80);
      expect(p.summe((m) => m.abrechnungen), 80);
    });

    test('ohne bezahlte Posten rechnet der Plan Bit für Bit mit Fälligkeit und Plan',
        () async {
      await posten('Nebenkosten', faellig: tag(2026, 2, 14), betrag: -242.25);
      await posten('Guthaben', faellig: tag(2026, 7, 3), betrag: 0.1);
      await posten('Ohne Plan', faellig: tag(2026, 7, 3), betrag: -0.2, beruecksichtigen: false);
      await posten('Ohne Tag', betrag: -33.33);
      // Ein tatsächlicher Betrag ohne „bezahlt am“ wird übergangen.
      await posten('Nur Ist', faellig: tag(2026, 9, 9), betrag: -0.3, ist: -12345);
      anbieter(tag(2026, 12, 3));
      final p = await plan(jahresplanProvider);

      final erwartet = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 2500,
        einnahmen: [(monatlich: 3000, beginn: null, ende: null)],
        abrechnungen: [
          (faelligAm: null, betrag: -33.33, beruecksichtigen: true),
          (faelligAm: tag(2026, 2, 14), betrag: -242.25, beruecksichtigen: true),
          (faelligAm: tag(2026, 7, 3), betrag: 0.1, beruecksichtigen: true),
          (faelligAm: tag(2026, 7, 3), betrag: -0.2, beruecksichtigen: false),
          (faelligAm: tag(2026, 9, 9), betrag: -0.3, beruecksichtigen: true),
        ],
      );
      for (final (i, m) in p.monate.indexed) {
        expect(m.abrechnungen, erwartet.monate[i].abrechnungen, reason: 'Monat ${i + 1}');
        expect(m.kontostand, erwartet.monate[i].kontostand, reason: 'Monat ${i + 1}');
        expect(m.saldo, erwartet.monate[i].saldo, reason: 'Monat ${i + 1}');
      }
      expect(p.monate[8].abrechnungen, -0.3);
    });

    group('einmaligOffenAbProvider', () {
      Future<AsyncValue<DateTime?>> offenAb() =>
          sobald(einmaligOffenAbProvider, (AsyncValue<DateTime?> v) => v.hasValue);

      test('liest den gespeicherten Tag', () async {
        anbieter(tag(2026, 12, 20));
        expect((await offenAb()).requireValue, tag(2026, 9, 1));
      });

      test('leer oder nicht genau ein Kalendertag: null', () async {
        for (final text in ['', ' 2026-09-01', '2026-02-30', '01.09.2026']) {
          await db.setzeEinstellung(Einstellung.einmaligOffenAb, text);
          anbieter(tag(2026, 12, 20));
          expect((await offenAb()).requireValue, isNull, reason: '„$text“');
          container!.dispose();
          container = null;
        }
      });

      test('lädt, solange die Einstellungen laden, und reicht ihren Fehler weiter', () async {
        final nie = StreamController<Map<String, String>>.broadcast();
        addTearDown(() => unawaited(nie.close()));
        anbieter(tag(2026, 12, 20), weitere: [
          einstellungenProvider.overrideWith((ref) => nie.stream),
        ]);
        final abo = container!.listen(ueberfaelligePostenZaehlungProvider, (_, _) {});
        addTearDown(abo.close);
        await pumpEventQueue();
        expect(container!.read(einmaligOffenAbProvider).isLoading, isTrue);
        expect(container!.read(postenzustaendeProvider).isLoading, isTrue);
        expect(container!.read(ueberfaelligePostenProvider).isLoading, isTrue);
        expect(container!.read(ueberfaelligePostenZaehlungProvider).isLoading, isTrue);

        final kaputt = StateError('kaputt');
        nie.addError(kaputt);
        await pumpEventQueue();
        expect(container!.read(einmaligOffenAbProvider).error, same(kaputt));
        expect(container!.read(postenzustaendeProvider).error, same(kaputt));
        expect(container!.read(ueberfaelligePostenProvider).error, same(kaputt));
        expect(container!.read(ueberfaelligePostenZaehlungProvider).error, same(kaputt));
        expect(container!.read(ueberfaelligePostenZaehlungProvider).hasValue, isFalse);
      });

      test('lädt nach dem Neuöffnen, bis die Einstellungen der neuen Datenbank da sind – '
          'der Tag der vorigen zählt nicht', () async {
        final andere = AppDatenbank(NativeDatabase.memory());
        // Erst die Anbieter weg, sonst wartet das Schließen auf ihren Strom.
        addTearDown(() async {
          container?.dispose();
          container = null;
          await andere.close();
        });
        await andere.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-12-01');
        var runde = 0;
        container = ProviderContainer(overrides: [
          datenbankProvider.overrideWith((ref) => runde++ == 0 ? db : andere),
          stichtagProvider.overrideWithValue(tag(2026, 12, 20)),
        ]);
        final abo = container!.listen(ueberfaelligePostenZaehlungProvider, (_, _) {});
        addTearDown(abo.close);
        expect((await offenAb()).requireValue, tag(2026, 9, 1));

        container!.invalidate(datenbankProvider);
        // Die Einstellungen behalten beim Neuaufbau ihren alten Wert …
        expect(container!.read(einstellungenProvider).isLoading, isTrue);
        expect(container!.read(einstellungenProvider).hasValue, isTrue);
        // … der Tag „offen ab“ und alles darüber warten trotzdem.
        expect(container!.read(einmaligOffenAbProvider).hasValue, isFalse);
        expect(container!.read(einmaligOffenAbProvider).isLoading, isTrue);
        expect(container!.read(postenzustaendeProvider).hasValue, isFalse);
        expect(container!.read(ueberfaelligePostenZaehlungProvider).hasValue, isFalse);

        expect((await offenAb()).requireValue, tag(2026, 12, 1));
      });

      test('nach dem Neuöffnen wird kein Posten der vorigen Datenbank mit dem neuen Tag '
          'überfällig, auch wenn die Posten zuletzt ankommen', () async {
        // Fällig vor dem Tag der ersten Datenbank, aber nach dem der zweiten.
        final alt = await posten('Alt', faellig: tag(2026, 8, 31), betrag: -100);
        final andere = AppDatenbank(NativeDatabase.memory());
        final neuePosten = StreamController<List<AbrechnungZeile>>();
        addTearDown(() async {
          container?.dispose();
          container = null;
          unawaited(neuePosten.close());
          await andere.close();
        });
        await andere.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-06-01');
        var runde = 0;
        container = ProviderContainer(overrides: [
          datenbankProvider.overrideWith((ref) => runde++ == 0 ? db : andere),
          stichtagProvider.overrideWithValue(tag(2026, 12, 20)),
          abrechnungenProvider.overrideWith((ref) => ref.watch(datenbankProvider) == db
              ? AbrechnungenRepository(db).beobachteAbrechnungen()
              : neuePosten.stream),
        ]);
        final gemeldet = <AsyncValue<List<AbrechnungZeile>>>[];
        final abo = container!.listen(ueberfaelligePostenProvider, (_, neu) => gemeldet.add(neu));
        addTearDown(abo.close);
        final vorher = await sobald(
            postenzustaendeProvider, (AsyncValue<Map<int, Postenzustand>> v) => v.hasValue);
        expect(vorher.requireValue, {alt: Postenzustand.frueher});

        container!.invalidate(datenbankProvider);
        // Der neue Tag ist da, die Posten sind noch die der vorigen Datenbank.
        await sobald(einmaligOffenAbProvider,
            (AsyncValue<DateTime?> v) => v.value == tag(2026, 6, 1));
        await pumpEventQueue();
        expect(container!.read(abrechnungenProvider).requireValue.single.id, alt);
        expect(container!.read(abrechnungenProvider).isLoading, isTrue);
        expect(container!.read(postenzustaendeProvider).isLoading, isTrue);
        expect(container!.read(postenzustaendeProvider).hasValue, isFalse);
        expect(container!.read(ueberfaelligePostenProvider).hasValue, isFalse);

        neuePosten.add(const []);
        final nachher = await sobald(
            postenzustaendeProvider, (AsyncValue<Map<int, Postenzustand>> v) => v.hasValue);
        expect(nachher.requireValue, isEmpty);
        await pumpEventQueue();
        expect(container!.read(ueberfaelligePostenProvider).requireValue, isEmpty);
        expect([for (final v in gemeldet) ...?v.value], isEmpty);
      });
    });

    group('Zustände und überfällige Posten', () {
      // Stichtag 20.12.2026, Tag „offen ab“ 01.09.2026.
      final stichtag = tag(2026, 12, 20);
      late Map<String, int> nr;

      setUp(() async {
        nr = {
          'überfällig': await posten('Überfällig', faellig: tag(2026, 10, 15), betrag: -300),
          'früher': await posten('Früher', faellig: tag(2026, 8, 31), betrag: -100),
          'ohne Plan': await posten('Ohne Plan', faellig: tag(2026, 11, 2), betrag: -90,
              beruecksichtigen: false),
          'bezahlt': await posten('Bezahlt', faellig: tag(2026, 10, 1), betrag: -70,
              bezahlt: tag(2026, 10, 3)),
          'heute': await posten('Heute', faellig: stichtag, betrag: -60),
          'gestern': await posten('Gestern', faellig: tag(2026, 12, 19), betrag: -5),
          'am Tag offen ab': await posten('Am Tag', faellig: tag(2026, 9, 1), betrag: 50),
          'gleicher Tag': await posten('Gleicher Tag', faellig: tag(2026, 10, 15), betrag: 20),
          'ohne Tag': await posten('Ohne Tag', betrag: -10),
        };
      });

      /// Die überfälligen Posten, sobald sie da sind und [passt] zutrifft.
      Future<List<AbrechnungZeile>> ueberfaellige(
        bool Function(List<AbrechnungZeile> liste) passt,
      ) async =>
          (await sobald(ueberfaelligePostenProvider,
                  (AsyncValue<List<AbrechnungZeile>> v) => v.hasValue && passt(v.requireValue)))
              .requireValue;

      test('je Posten sein Zustand – „Im Plan“ ändert ihn nicht', () async {
        anbieter(stichtag);
        final zustaende = (await sobald(postenzustaendeProvider,
                (AsyncValue<Map<int, Postenzustand>> v) => v.hasValue))
            .requireValue;
        expect(zustaende, {
          nr['überfällig']: Postenzustand.ueberfaellig,
          nr['früher']: Postenzustand.frueher,
          nr['ohne Plan']: Postenzustand.ueberfaellig,
          nr['bezahlt']: Postenzustand.bezahlt,
          nr['heute']: Postenzustand.offen,
          nr['gestern']: Postenzustand.ueberfaellig,
          nr['am Tag offen ab']: Postenzustand.ueberfaellig,
          nr['gleicher Tag']: Postenzustand.ueberfaellig,
          nr['ohne Tag']: Postenzustand.offen,
        });
      });

      test('überfällig und im Plan, nach Fälligkeit, dann Nummer; dazu Anzahl und Summe',
          () async {
        anbieter(stichtag);
        final liste = await ueberfaellige((_) => true);
        expect([for (final a in liste) a.id], [
          nr['am Tag offen ab'],
          nr['überfällig'],
          nr['gleicher Tag'],
          nr['gestern'],
        ]);
        final zaehlung = (await sobald(ueberfaelligePostenZaehlungProvider,
                (AsyncValue<Postensumme> v) => v.hasValue))
            .requireValue;
        expect(zaehlung, (anzahl: 4, summe: 50.0 - 300 + 20 - 5));
      });

      test('sortiert selbst – auch wenn die Posten in anderer Reihenfolge ankommen',
          () async {
        // Rückwärts nach Nummer: Am selben Tag käme die größere Nummer zuerst,
        // und „Gestern“ stünde vor allen anderen.
        final rueckwaerts = (await db.select(db.abrechnungen).get()).reversed.toList();
        anbieter(stichtag, weitere: [
          abrechnungenProvider.overrideWith((ref) => Stream.value(rueckwaerts)),
        ]);
        expect([for (final a in await ueberfaellige((_) => true)) a.id], [
          nr['am Tag offen ab'],
          nr['überfällig'],
          nr['gleicher Tag'],
          nr['gestern'],
        ]);
      });

      test('ein abgehakter Posten fällt heraus, ein zurückgenommener kommt wieder', () async {
        anbieter(stichtag);
        await ueberfaellige((l) => l.length == 4);
        final repo = AbrechnungenRepository(db);

        await repo.alsBezahltAbhaken(nr['überfällig']!, bezahltAm: stichtag);
        final danach = await ueberfaellige((l) => l.length == 3);
        expect([for (final a in danach) a.id], isNot(contains(nr['überfällig'])));
        expect(
          (await sobald(ueberfaelligePostenZaehlungProvider,
                  (AsyncValue<Postensumme> v) => v.value?.anzahl == 3))
              .requireValue,
          (anzahl: 3, summe: 50.0 + 20 - 5),
        );
        expect(
          (await sobald(postenzustaendeProvider,
                  (AsyncValue<Map<int, Postenzustand>> v) => v.hasValue))
              .requireValue[nr['überfällig']],
          Postenzustand.bezahlt,
        );

        await repo.bezahltZuruecknehmen(nr['überfällig']!);
        expect(await ueberfaellige((l) => l.length == 4), hasLength(4));
      });

      test('am Tag nach der Fälligkeit wird ein offener Posten überfällig', () async {
        anbieter(tag(2026, 12, 20));
        expect(
          [for (final a in await ueberfaellige((_) => true)) a.id],
          isNot(contains(nr['heute'])),
        );
        container!.dispose();
        anbieter(tag(2026, 12, 21));
        expect(
          [for (final a in await ueberfaellige((_) => true)) a.id],
          contains(nr['heute']),
        );
      });

      test('ohne lesbaren Tag „offen ab“ ist kein Posten überfällig', () async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '');
        anbieter(stichtag);
        expect(await ueberfaellige((_) => true), isEmpty);
        expect(
          (await sobald(ueberfaelligePostenZaehlungProvider,
                  (AsyncValue<Postensumme> v) => v.hasValue))
              .requireValue,
          (anzahl: 0, summe: 0.0),
        );
      });
    });
  });

  test('Umbuchungen machen keinen Monat mit Buchungen, Erstattungen schon', () async {
    await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: 'Gehalt',
          kategorie: 'Gehalt',
          betrag: 3000,
          intervall: 'monatlich',
        ));
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(2026, 4, 10),
          beschreibung: 'Auf das Tagesgeld',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 500,
        ));
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(2026, 5, 12),
          beschreibung: 'Retoure',
          kategorie: 'Lebensmittel',
          typ: buchungstypErstattung,
          betrag: 20,
        ));
    anbieter(tag(2026, 12, 3));
    final jahresplan = await plan(jahresplanProvider);

    final april = jahresplan.monate[3];
    expect(april.abweichungEinnahmen, isNull);
    expect(april.abweichungAusgaben, isNull);
    final mai = jahresplan.monate[4];
    expect(mai.abweichungEinnahmen, closeTo(-3000, 0.001));
    expect(mai.abweichungAusgaben, closeTo(-20, 0.001));
    expect(jahresplan.abweichungEinnahmen, closeTo(-3000, 0.001));
  });
}
