// Das Budget der Finanzmappe über die Anbieter gerechnet: Budget und Ist je
// Kategorie kommen aus der Datenbank über die Wirkung der Buchungstypen und
// den Verlauf der Budgets und gleichen dem Blatt „Budget“.
import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('budget') as Map<String, dynamic>;
  final sollZeilen = (soll['zeilen'] as List).cast<Map<String, dynamic>>();
  final sollMatrix = (soll['matrix'] as List).cast<Map<String, dynamic>>();
  final monat = datumAus(soll['monat'])!;
  double zahl(Object? wert) => (wert as num).toDouble();

  late AppDatenbank db;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await ladeMappe(db);
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(monat),
    ]);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// Der Wert von [anbieter], sobald er geladen ist.
  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) {
    final fertig = Completer<T>();
    final abo = container.listen<AsyncValue<T>>(anbieter, (_, neu) {
      if (neu.hasValue && !fertig.isCompleted) fertig.complete(neu.requireValue);
      if (neu.hasError && !fertig.isCompleted) fertig.completeError(neu.error!);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  test('je Kategorie Budget und Ist des Monats wie im Blatt „Budget“', () async {
    final vergleich = await wert(budgetvergleichProvider(monat));
    final zeilen = {for (final z in vergleich.zeilen) z.kategorie: z};
    expect(zeilen.keys, [for (final s in sollZeilen) s['kategorie']]);
    for (final s in sollZeilen) {
      final kategorie = s['kategorie'] as String;
      final z = zeilen[kategorie]!;
      expect(z.budget, closeTo(zahl(s['budget']), 0.005), reason: kategorie);
      expect(z.ist, closeTo(zahl(s['ist']), 0.005), reason: kategorie);
      expect(z.rest, closeTo(zahl(s['rest']), 0.005), reason: kategorie);
    }
  });

  test('je Kategorie und Monat das Ist wie in der Jahrestabelle des Blatts', () async {
    final matrix = await wert(istJahresmatrixProvider(mappe.planjahr));
    final zeilen = <String, IstJahreszeile>{
      for (final z in matrix.zeilen) z.kategorie: z,
      'Summe': matrix.summe,
    };
    for (final s in sollMatrix) {
      final kategorie = s['kategorie'] as String;
      final zeile = zeilen[kategorie];
      expect(zeile, isNotNull, reason: kategorie);
      final monate = (s['monate'] as List).cast<num>();
      for (var m = 0; m < 12; m++) {
        expect(zeile!.monate[m], closeTo(monate[m].toDouble(), 0.005),
            reason: '$kategorie, Monat ${m + 1}');
      }
      expect(zeile!.durchschnitt, closeTo(zahl(s['durchschnitt']), 0.005), reason: kategorie);
    }
  });
}
