// Die Anbieter des Budgets mit Verlauf: wählbare Jahre, die Ansicht
// „Ganzes Jahr“ und der Vergleich eines Monats mit Budgetänderungen.
import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/budget/budgettexte.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late BudgetRepository budget;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    budget = BudgetRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  /// Die Anbieter mit festem [stichtag].
  ProviderContainer anbieter(DateTime stichtag, {List<Override> dazu = const []}) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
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

  Future<void> buchung(double betrag, DateTime datum, {String kategorie = 'Lebensmittel'}) =>
      BuchungenRepository(db).speichern(BuchungenCompanion.insert(
        datum: datum,
        beschreibung: 'Einkauf',
        kategorie: kategorie,
        typ: buchungstypAusgabe,
        betrag: betrag,
      ));

  Future<void> zahlung(DateTime datum) => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: datum,
        zahlungsart: zahlungsartKreditrate,
        zuordnung: 'Auto',
        betrag: 250,
      ));

  Future<void> planjahr(String wert) => db.setzeEinstellung(Einstellung.planjahr, wert);

  group('Wählbare Jahre', () {
    test('eine Zahlung älter als jede Buchung legt das erste Jahr fest', () async {
      await planjahr('2027');
      await buchung(40, tag(2025, 3, 14));
      await zahlung(tag(2023, 7, 1));
      anbieter(tag(2027, 3, 15));
      expect(await wert(budgetjahreProvider), (von: 2023, bis: 2027));
    });

    test('die erste Buchung legt das erste Jahr fest', () async {
      await planjahr('2027');
      await buchung(40, tag(2025, 3, 14));
      await buchung(40, tag(2026, 8, 1));
      anbieter(tag(2027, 3, 15));
      expect(await wert(budgetjahreProvider), (von: 2025, bis: 2027));
    });

    test('ohne Daten gibt es nur das Planjahr', () async {
      await planjahr('2027');
      anbieter(tag(2027, 3, 15));
      expect(await wert(budgetjahreProvider), (von: 2027, bis: 2027));
    });

    test('Daten nur nach dem Planjahr: nur das Planjahr', () async {
      await planjahr('2027');
      await buchung(40, tag(2028, 2, 1));
      await zahlung(tag(2028, 3, 1));
      anbieter(tag(2027, 3, 15));
      expect(await wert(buchungenProvider), hasLength(1));
      expect(await wert(budgetjahreProvider), (von: 2027, bis: 2027));
    });

    test('der Stichtag nach dem Planjahr ist nicht wählbar', () async {
      await buchung(40, tag(2026, 3, 14));
      anbieter(tag(2027, 1, 10));
      expect(await wert(budgetjahreProvider), (von: 2026, bis: 2026));
    });

    test('ohne Planjahr lädt die Jahreswahl', () async {
      await (db.delete(db.einstellungen)
            ..where((e) => e.schluessel.equals(Einstellung.planjahr.schluessel)))
          .go();
      await buchung(40, tag(2025, 3, 14));
      anbieter(tag(2027, 3, 15));
      await wert(buchungenProvider);
      await wert(alleZahlungenProvider);
      await wert(einstellungenProvider);
      expect(container!.read(planjahrProvider), isNull);
      expect(container!.read(budgetjahreProvider).isLoading, isTrue);
      expect(container!.read(budgetjahreProvider).hasValue, isFalse);
      expect(container!.read(budgetjahrProvider(2026)).isLoading, isTrue);
    });
  });

  group('Ganzes Jahr', () {
    test('eine Budgetänderung zum Folgejahr lässt das laufende Jahr unverändert', () async {
      await budget.setze('Lebensmittel', 600);
      for (var m = 1; m <= 10; m++) {
        await buchung(600, tag(2026, m, 5));
      }
      await buchung(500, tag(2026, 11, 5));
      await buchung(450, tag(2026, 12, 2));
      anbieter(tag(2026, 12, 3));

      Budgetjahreszeile lebensmittel(Budgetjahr j) =>
          j.zeilen.singleWhere((z) => z.kategorie == 'Lebensmittel');
      void pruefe(Budgetjahr j) {
        final z = lebensmittel(j);
        expect(j.bisMonat, 12);
        expect(z.budgetSeitJanuar, closeTo(7200, 0.005));
        expect(z.istSeitJanuar, closeTo(6950, 0.005));
        expect(z.budgetImJahr, closeTo(7200, 0.005));
        expect(z.rest, closeTo(250, 0.005));
      }

      final vorher = await sobald(
        budgetjahrProvider(2026),
        (j) => j.hasValue && lebensmittel(j.requireValue).istSeitJanuar > 6900,
      );
      pruefe(vorher.requireValue);
      expect(vorher.requireValue.ersteAenderung, isNull);
      expect(await wert(budgetjahreProvider), (von: 2026, bis: 2026));

      await budget.standSpeichern('Lebensmittel', gueltigAb: tag(2027, 1, 1), betrag: 650);
      final nachher = await sobald(
        budgetjahrProvider(2026),
        (j) => j.hasValue && j.requireValue.ersteAenderung != null,
      );
      pruefe(nachher.requireValue);
      expect(nachher.requireValue.ersteAenderung, tag(2027, 1, 1));
      // Im Planjahr steht kein Band.
      expect(
        budgetjahrHinweis(
          jahr: 2026,
          planjahr: container!.read(planjahrProvider)!,
          ersteAenderung: nachher.requireValue.ersteAenderung,
        ),
        isNull,
      );

      // Nach dem Jahresabschluss ist 2027 das Planjahr: 2026 wird ein früheres Jahr.
      await planjahr('2027');
      expect(
        (await sobald(budgetjahreProvider, (j) => j.hasValue && j.requireValue.bis == 2027))
            .requireValue,
        (von: 2026, bis: 2027),
      );
      final frueher = await wert(budgetjahrProvider(2026));
      pruefe(frueher);
      expect(
        budgetjahrHinweis(jahr: 2026, planjahr: 2027, ersteAenderung: frueher.ersteAenderung),
        'Für 2026 rechnet die Tabelle mit dem Monatsbudget ab Beginn – Budgetänderungen gibt es '
        'erst ab Januar 2027.',
      );
      final folgejahr = await wert(budgetjahrProvider(2027));
      expect(
        budgetjahrHinweis(jahr: 2027, planjahr: 2027, ersteAenderung: folgejahr.ersteAenderung),
        isNull,
      );
      expect(folgejahr.bisMonat, 0);
      expect(lebensmittel(folgejahr).budgetImJahr, closeTo(7800, 0.005));
    });
  });

  group('Monat mit Budgetänderung', () {
    test('eine Budgetänderung im Stichtagsmonat gilt ab diesem Monat', () async {
      await budget.setze('Lebensmittel', 100);
      await buchung(120, tag(2026, 11, 10));
      await buchung(120, tag(2026, 12, 2));
      anbieter(tag(2026, 12, 3));

      final dezember = monatsanfang(tag(2026, 12, 3));
      final vorher = await sobald(
        budgetvergleichProvider(dezember),
        (v) => v.hasValue && v.requireValue.ueberBudget == 1,
      );
      Budgetzeile lebensmittel(Budgetvergleich v) =>
          v.zeilen.singleWhere((z) => z.kategorie == 'Lebensmittel');
      expect(lebensmittel(vorher.requireValue).budget, 100);

      await budget.standSpeichern('Lebensmittel', gueltigAb: dezember, betrag: 150);
      final nachher = await sobald(
        budgetvergleichProvider(dezember),
        (v) => v.hasValue && v.requireValue.ueberBudget == 0,
      );
      final zeile = lebensmittel(nachher.requireValue);
      expect(zeile.budget, 150);
      expect(zeile.rest, closeTo(30, 0.005));

      // Im Monat davor gilt das alte Budget.
      final november = await wert(budgetvergleichProvider(tag(2026, 11, 1)));
      expect(lebensmittel(november).budget, 100);
      expect(november.ueberBudget, 1);
    });

    test('die Verläufe laden, solange die Budgetänderungen laden', () async {
      final staende = StreamController<Map<String, List<Stand<double>>>>.broadcast();
      addTearDown(staende.close);
      anbieter(tag(2026, 12, 3), dazu: [
        budgetstaendeProvider.overrideWith((ref) => staende.stream),
      ]);
      // Wer die Verläufe beobachtet, hält ihre Quellen wach.
      container!.listen(budgetverlaeufeProvider, (_, _) {});
      await wert(budgetsProvider);
      expect(container!.read(budgetverlaeufeProvider).isLoading, isTrue);
      expect(container!.read(budgetverlaeufeProvider).hasValue, isFalse);
      expect(container!.read(budgetvergleichProvider(tag(2026, 12, 1))).hasValue, isFalse);

      staende.add({
        'Lebensmittel': [Stand(gueltigAb: tag(2027, 1, 1), wert: 650)],
      });
      final verlaeufe = await wert(budgetverlaeufeProvider);
      expect(verlaeufe['Lebensmittel']!.imMonat(tag(2027, 1, 1)), 650);
    });

    test('ein Fehler der Budgetänderungen ist ein Fehler der Verläufe', () async {
      anbieter(tag(2026, 12, 3), dazu: [
        budgetstaendeProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      final verlaeufe = await sobald(budgetverlaeufeProvider, (v) => v.hasError);
      expect(verlaeufe.error, isA<StateError>());
      final vergleich = await sobald(budgetvergleichProvider(tag(2026, 12, 1)), (v) => v.hasError);
      expect(vergleich.error, isA<StateError>());
    });
  });
}
