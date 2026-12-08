import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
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
