import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/budget/budget_screen.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/fortschrittsbalken.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zeitraumwahl.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet das Budget und blättert vom Dezember (Stichtag) in den November,
/// den Auswertungsmonat der Mappe.
Future<void> _oeffneNovember(WidgetTester tester) async {
  await _tippe(tester, find.text('Budget'));
  expect(find.text('Dezember 2026'), findsWidgets);
  await _tippe(tester, find.byTooltip('Zurück'));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Texte der Status-Chips: zwölf Kategorien und die Summe.
List<String> _status(WidgetTester tester) =>
    [for (final c in tester.widgetList<StatusChip>(find.byType(StatusChip))) c.text];

int _anzahl(WidgetTester tester, String status) => _status(tester).where((s) => s == status).length;

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

/// Uhr für einen Stichtag im März 2027; das Planjahr ist dann 2027.
DateTime _maerz2027() => DateTime(2027, 3, 15, 8);

const _istSatz = 'Das Ist zählt Ausgaben aus dem Haushaltsbuch (Erstattungen mindern sie, '
    'Umbuchungen zählen nicht) und Zahlungen auf Verträge und Kredite – ohne Sondertilgungen '
    'und ohne Zahlungen auf Verträge, die es nicht mehr gibt. Die Ausgaben im '
    'Jahresabschluss zählen alle Zahlungen und können darum höher sein.';

Future<void> _ausgangswert(AppDatenbank db, String kategorie, double betrag) =>
    BudgetRepository(db).setze(kategorie, betrag);

Future<void> _aenderung(AppDatenbank db, String kategorie, DateTime ab, double betrag) =>
    BudgetRepository(db).standSpeichern(kategorie, gueltigAb: ab, betrag: betrag);

Future<void> _buchung(
  AppDatenbank db,
  String kategorie,
  DateTime datum,
  double betrag, {
  String typ = buchungstypAusgabe,
}) =>
    BuchungenRepository(db).speichern(BuchungenCompanion.insert(
      datum: datum,
      beschreibung: 'Einkauf',
      kategorie: kategorie,
      typ: typ,
      betrag: betrag,
    ));

final _chip = find.widgetWithText(AuswahlChip, 'Ganzes Jahr');

/// Die Tabelle mit der Kopfzeile [titel].
Finder _tabelle(String titel) =>
    find.ancestor(of: find.text(titel), matching: find.byType(Datentabelle));

/// Die Soll/Ist-Tabelle der Monatsansicht.
Finder get _monatstabelle => find.byType(Datentabelle).first;

/// Die Zeile der Kategorie [kategorie] in [tabelle].
Finder _zeile(Finder tabelle, String kategorie) => find
    .ancestor(
      of: find.descendant(of: tabelle, matching: find.text(kategorie)),
      matching: find.byType(Row),
    )
    .first;

/// Die Texte der Zeile [kategorie] in [tabelle], von links nach rechts.
List<Text> _zeilentexte(WidgetTester tester, Finder tabelle, String kategorie) => tester
    .widgetList<Text>(find.descendant(of: _zeile(tabelle, kategorie), matching: find.byType(Text)))
    .toList();

List<String?> _inhalte(WidgetTester tester, Finder tabelle, String kategorie) =>
    [for (final t in _zeilentexte(tester, tabelle, kategorie)) t.data];

/// Je Monat der Matrix [jahr], ob die Zeile [kategorie] rot steht.
List<bool> _matrixRot(WidgetTester tester, int jahr, String kategorie) => [
      for (final t in _zeilentexte(
        tester,
        _tabelle('Ist-Ausgaben je Kategorie und Monat $jahr'),
        kategorie,
      ).sublist(1, 13))
        t.style?.color == AppFarben.statusKritisch,
    ];

IconButton _pfeil(WidgetTester tester, String tooltip) => tester.widget<IconButton>(
      find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
    );

/// Schaltet im Test das Planjahr ab.
class _Schalter extends Notifier<bool> {
  @override
  bool build() => false;

  void an() => state = true;
}

final _ohnePlanjahr = NotifierProvider<_Schalter, bool>(_Schalter.new);

ProviderContainer _anbieter(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(BudgetScreen)));

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('budget') as Map<String, dynamic>;
  final summe = soll['summe'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();

  testWidgets('zeigt den Soll/Ist-Vergleich der Mappe für November', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);

    expect(_kennzahlen(tester), [
      ('Budget', euro(zahl(summe['budget'])), 'November 2026'),
      ('Ist-Ausgaben', euro(zahl(summe['ist'])), '${prozent(zahl(soll['genutzt']))} des Budgets'),
      ('Rest', euro(zahl(summe['rest'])), 'noch verfügbar'),
      ('Über Budget', '${soll['ueberBudget']}', 'von 12 Kategorien'),
    ]);
    // 4.360 € Budget, davon 3.526,99 € (81 %) verbraucht.
    expect(prozent(zahl(soll['genutzt'])), startsWith('81'));

    // Energie, Gesundheit & Pflege und Sonstiges liegen über dem Budget,
    // die Kreditraten knapp darunter.
    expect(_anzahl(tester, 'Überschritten'), 3);
    expect(_anzahl(tester, 'Knapp'), 1);
    expect(_anzahl(tester, 'Im Rahmen'), 9);
    expect(_status(tester).last, 'Im Rahmen');

    // Ist aus Buchungen und Zahlungen, z. B. Mobilität 157,60 € und der
    // Stromabschlag von 105 € als Vertragszahlung.
    for (final betrag in [157.6, 483.9, 91.15, 233.9, 105.0]) {
      expect(find.text(euro(betrag)), findsOneWidget, reason: '$betrag');
    }
    // Rest von Sonstiges: 200 € Budget, 233,90 € ausgegeben.
    expect(find.text(euro(-33.9)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Jahrestabelle verteilt die Ist-Ausgaben auf die Monate', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);

    expect(find.text('Ist-Ausgaben je Kategorie und Monat 2026'), findsOneWidget);
    final gesamt = (soll['matrix'] as List).cast<Map<String, dynamic>>().last;
    // Summenzeile: Oktober, November, Dezember, Jahr und Durchschnitt.
    final monate = (gesamt['monate'] as List).cast<num>();
    for (final wert in [monate[9], monate[10], gesamt['summe'], gesamt['durchschnitt']]) {
      expect(find.text(betragGanz(zahl(wert))), findsOneWidget, reason: '$wert');
    }
    expect(betragGanz(zahl(gesamt['summe'])), '8.093');
    await beendeApp(tester);
  });

  testWidgets('ein geändertes Budget wirkt auf Status und Kennzahlen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);

    await _tippe(tester, find.text('Energie').first);
    expect(find.text('Budget für Energie'), findsOneWidget);
    expect(find.textContaining('Laut Plan fallen im November 2026'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monatsbudget'), '-5');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Monatsbudget darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monatsbudget'), '120');
    await _tippe(tester, find.text('Speichern'));

    // 105 € von 120 €: wieder im Rahmen.
    expect(_anzahl(tester, 'Überschritten'), 2);
    expect(_kennzahlen(tester)[0].$2, euro(zahl(summe['budget']) + 20));
    expect(_kennzahlen(tester)[3].$2, '2');

    await _tippe(tester, find.text('Energie').first);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monatsbudget'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(_anzahl(tester, 'Kein Budget'), 1);
    await beendeApp(tester);
  });

  testWidgets('ohne Budgets steht jede Kategorie auf „Kein Budget“', (tester) async {
    await starteApp(tester);
    await _tippe(tester, find.text('Budget'));

    final kennzahlen = _kennzahlen(tester);
    expect(kennzahlen[0], ('Budget', euro(0), 'Dezember 2026'));
    expect(kennzahlen[1].$3, 'kein Budget festgelegt');
    expect(kennzahlen[3], ('Über Budget', '0', 'von 12 Kategorien'));
    // Elf Kategorien der Liste, die Kreditraten und die Summe.
    expect(_status(tester), List.filled(13, 'Kein Budget'));
    await beendeApp(tester);
  });

  testWidgets('mit Budgetänderungen hat die Spalte „Budget“ eine zweite Zeile', (tester) async {
    await starteApp(tester, uhr: _maerz2027, vorbereiten: (db) async {
      await _ausgangswert(db, 'Lebensmittel', 600);
      await _aenderung(db, 'Lebensmittel', _tag(2027, 1, 1), 650);
      await _ausgangswert(db, 'Energie', 180);
      await _aenderung(db, 'Energie', _tag(2027, 1, 1), 190);
      await _aenderung(db, 'Energie', _tag(2027, 4, 1), 210);
      await _ausgangswert(db, 'Drogerie', 80);
    });
    await _tippe(tester, find.text('Budget'));
    expect(find.text('März 2027'), findsWidgets);

    final energie = tester.widget<Zweizeilig>(
      find.descendant(of: _zeile(_monatstabelle, 'Energie'), matching: find.byType(Zweizeilig)),
    );
    expect((energie.oben, energie.unten), (euro(190), 'ab 04/2027: ${euro(210)}'));
    expect(energie.rechts && energie.ganz, isTrue);
    final lebensmittel = tester.widget<Zweizeilig>(find.descendant(
      of: _zeile(_monatstabelle, 'Lebensmittel'),
      matching: find.byType(Zweizeilig),
    ));
    expect((lebensmittel.oben, lebensmittel.unten), (euro(650), 'seit 01/2027'));
    // Ohne Budgetänderung bleibt die Zelle einzeilig, ebenso die Summe.
    expect(
      find.descendant(of: _zeile(_monatstabelle, 'Drogerie'), matching: find.byType(Zweizeilig)),
      findsNothing,
    );
    expect(_inhalte(tester, _monatstabelle, 'Drogerie'), contains(euro(80)));
    expect(
      find.descendant(of: _zeile(_monatstabelle, 'Summe'), matching: find.byType(Zweizeilig)),
      findsNothing,
    );
    expect(find.byType(Zweizeilig), findsNWidgets(2));

    expect(tester.widget<Datentabelle>(_monatstabelle).mindestbreite, 1100);
    final kopf = find.descendant(of: _monatstabelle, matching: find.text('Budget'));
    expect(tester.getSize(find.ancestor(of: kopf, matching: find.byType(SizedBox)).first).width,
        132);
    await beendeApp(tester);
  });

  testWidgets('ohne Budgetänderungen färbt die Matrix wie bisher gegen das Monatsbudget',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);
    final anbieter = _anbieter(tester);
    final matrix = anbieter.read(istJahresmatrixProvider(2026)).requireValue;
    final budgets = anbieter.read(budgetsProvider).requireValue;
    var rote = 0;
    for (final z in matrix.zeilen) {
      final budget = budgets[z.kategorie] ?? 0;
      final erwartet = [for (final wert in z.monate) budget > 0 && wert > budget];
      expect(_matrixRot(tester, 2026, z.kategorie), erwartet, reason: z.kategorie);
      rote += erwartet.where((r) => r).length;
    }
    expect(rote, greaterThan(0));
    await beendeApp(tester);
  });

  testWidgets('eine Budgetänderung färbt die Matrix genau ab ihrem Monat um', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _ausgangswert(db, 'Lebensmittel', 300);
      await _aenderung(db, 'Lebensmittel', _tag(2025, 9, 1), 400);
      await _aenderung(db, 'Lebensmittel', _tag(2026, 6, 1), 300);
      for (var m = 1; m <= 12; m++) {
        await _buchung(db, 'Lebensmittel', _tag(2025, m, 10), 350);
        if (m < 12) await _buchung(db, 'Lebensmittel', _tag(2026, m, 10), 350);
      }
    });
    await _tippe(tester, find.text('Budget'));

    // 2026: bis Mai 400,00 €, ab Juni 300,00 €; im Dezember noch nichts.
    final ab2026 = [for (var m = 1; m <= 12; m++) m >= 6 && m <= 11];
    expect(_matrixRot(tester, 2026, 'Lebensmittel'), ab2026);

    await _tippe(tester, _chip);
    expect(_matrixRot(tester, 2026, 'Lebensmittel'), ab2026);
    await _tippe(tester, find.byTooltip('Zurück'));
    expect(find.text('Ist-Ausgaben je Kategorie und Monat 2025'), findsOneWidget);
    // 2025: bis August 300,00 €, ab September 400,00 €.
    expect(_matrixRot(tester, 2025, 'Lebensmittel'), [for (var m = 1; m <= 12; m++) m < 9]);
    await beendeApp(tester);
  });

  testWidgets('„Ganzes Jahr“ zeigt Budget und Ist seit Januar je Kategorie', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _ausgangswert(db, 'Lebensmittel', 600);
      await _ausgangswert(db, 'Mobilität', 250);
      await _buchung(db, 'Lebensmittel', _tag(2026, 5, 10), 7300);
      await _buchung(db, 'Kinder', _tag(2026, 6, 10), 40);
      await _buchung(db, 'Mobilität', _tag(2025, 3, 1), 100);
    });
    await _oeffneNovember(tester);
    expect(tester.widget<AuswahlChip>(_chip).ausgewaehlt, isFalse);

    // Der Chip springt aufs Planjahr, nicht ins Jahr des gezeigten Monats.
    await _tippe(tester, _chip);
    expect(tester.widget<AuswahlChip>(_chip).ausgewaehlt, isTrue);
    expect(tester.widget<Zeitraumwahl>(find.byType(Zeitraumwahl)).text, '2026');
    expect(find.text('Budget und Ist 2026'), findsOneWidget);
    expect(find.text('Januar bis Dezember 2026 · Rest bezogen auf das ganze Jahr'), findsOneWidget);
    expect(_kennzahlen(tester), [
      ('Budget seit Januar', euro(10200), 'Januar bis Dezember 2026'),
      ('Ist seit Januar', euro(7340), '${prozent(7340 / 10200)} des Budgets seit Januar'),
      ('Rest fürs Jahr', euro(2860), 'von ${euro(10200)} im Jahr'),
    ]);
    expect(find.text(_istSatz), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    expect(find.text('Über Budget'), findsNothing);
    expect(find.textContaining('Ist-Ausgaben je Kategorie und Monat 2026'), findsOneWidget);

    final jahr = _tabelle('Budget und Ist 2026');
    expect(_inhalte(tester, jahr, 'Lebensmittel'),
        ['Lebensmittel', euro(7200), euro(7300), euro(7200), euro(-100)]);
    expect(_zeilentexte(tester, jahr, 'Lebensmittel').last.style?.color, AppFarben.statusKritisch);
    expect(_zeilentexte(tester, jahr, 'Mobilität').last.style?.color, AppFarben.textPrimaer);
    // Ohne Budget im Jahr: „–“ bei Budget und Rest, das Ist steht da.
    expect(_inhalte(tester, jahr, 'Kinder'), ['Kinder', '–', euro(40), '–', '–']);
    expect(_inhalte(tester, jahr, 'Summe'),
        ['Summe', euro(10200), euro(7340), euro(10200), euro(2860)]);

    // Das Planjahr ist das letzte wählbare Jahr, 2025 das erste.
    expect(_pfeil(tester, 'Weiter').onPressed, isNull);
    expect(_pfeil(tester, 'Zurück').onPressed, isNotNull);
    await _tippe(tester, find.byTooltip('Zurück'));
    expect(find.text('Budget und Ist 2025'), findsOneWidget);
    expect(_pfeil(tester, 'Zurück').onPressed, isNull);
    expect(_pfeil(tester, 'Weiter').onPressed, isNotNull);
    expect(
      find.text('Für 2025 rechnet die Tabelle mit dem heutigen Monatsbudget – Budgetänderungen '
          'gibt es noch keine.'),
      findsOneWidget,
    );
    expect(_inhalte(tester, _tabelle('Budget und Ist 2025'), 'Mobilität'),
        ['Mobilität', euro(3000), euro(100), euro(3000), euro(2900)]);
    await _tippe(tester, find.byTooltip('Weiter'));
    expect(find.text('Budget und Ist 2026'), findsOneWidget);

    // Zurück in die Monatsansicht mit dem zuletzt gezeigten Monat.
    await _tippe(tester, _chip);
    expect(tester.widget<Zeitraumwahl>(find.byType(Zeitraumwahl)).text, 'November 2026');
    expect(find.text('Budget und Ist 2026'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein negatives Ist durch eine Erstattung zeigt 0 % und einen leeren Balken',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _ausgangswert(db, 'Drogerie', 80);
      await _buchung(db, 'Drogerie', _tag(2026, 12, 2), 15, typ: buchungstypErstattung);
    });
    await _tippe(tester, find.text('Budget'));

    final zeile = _inhalte(tester, _monatstabelle, 'Drogerie');
    expect(zeile, containsAllInOrder([euro(80), euro(-15), euro(95), prozent(0), 'Im Rahmen']));
    final balken = tester.widget<Fortschrittsbalken>(find.descendant(
      of: _zeile(_monatstabelle, 'Drogerie'),
      matching: find.byType(Fortschrittsbalken),
    ));
    expect(balken.anteil, lessThan(0));
    expect(_kennzahlen(tester)[1], ('Ist-Ausgaben', euro(-15), '${prozent(0)} des Budgets'));
    final matrix = _zeilentexte(tester, _tabelle('Ist-Ausgaben je Kategorie und Monat 2026'),
        'Drogerie');
    expect(matrix[12].data, '-15');
    expect(matrix[12].style?.color, AppFarben.textPrimaer);
    await beendeApp(tester);
  });

  testWidgets('hebt eine Erstattung die Ausgaben genau auf, steht nirgends „-0,00 €“',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _ausgangswert(db, 'Lebensmittel', 400);
      await _buchung(db, 'Lebensmittel', _tag(2026, 12, 2), 10.10);
      await _buchung(db, 'Lebensmittel', _tag(2026, 12, 3), 20.20);
      await _buchung(db, 'Lebensmittel', _tag(2026, 12, 20), 30.30, typ: buchungstypErstattung);
    });
    await _tippe(tester, find.text('Budget'));

    final zeile = _inhalte(tester, _monatstabelle, 'Lebensmittel');
    expect(zeile, containsAllInOrder([euro(400), '0,00 €', euro(400), prozent(0)]));
    expect(_kennzahlen(tester)[1], ('Ist-Ausgaben', '0,00 €', '${prozent(0)} des Budgets'));
    expect(find.textContaining('-0,00'), findsNothing);

    await _tippe(tester, _chip);
    expect(find.textContaining('Budget und Ist 2026'), findsWidgets);
    expect(find.textContaining('-0,00'), findsNothing);

    await _tippe(tester, find.text('Haushaltsbuch'));
    expect(find.textContaining('Ausgaben 0,00 €'), findsWidgets);
    expect(find.textContaining('-0,00'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Klick im Jahr öffnet den Budgetdialog mit dem Plan des Stichtagsmonats',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _buchung(db, 'Hobby', _tag(2026, 5, 10), 30);
    });
    await _tippe(tester, find.text('Budget'));
    await _tippe(tester, _chip);
    final plan = _anbieter(tester)
        .read(budgetvergleichProvider(_tag(2026, 12, 1)))
        .requireValue
        .zeilen
        .firstWhere((z) => z.kategorie == 'Energie')
        .plan;
    expect(plan, greaterThan(0));

    final jahr = _tabelle('Budget und Ist 2026');
    await _tippe(tester, find.descendant(of: jahr, matching: find.text('Energie')));
    expect(find.text('Budget für Energie'), findsOneWidget);
    expect(
      find.text('Laut Plan fallen im Dezember 2026 ${euro(plan)} an. 0 bedeutet: kein Budget.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Eine Kategorie ohne Zeile im Stichtagsmonat hat keinen Plan.
    await _tippe(tester, find.descendant(of: jahr, matching: find.text('Hobby')));
    expect(
      find.text('Laut Plan fallen im Dezember 2026 ${euro(0)} an. 0 bedeutet: kein Budget.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Budget ändern ab …'));
    final ab = tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Gültig ab'));
    expect(ab.controller!.text, '01.01.2027');
    await beendeApp(tester);
  });

  testWidgets('sinkt das Planjahr, rückt das gezeigte Jahr an die Grenze', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _ausgangswert(db, 'Lebensmittel', 600);
      await _buchung(db, 'Lebensmittel', _tag(2025, 3, 10), 50);
      await db.setzeEinstellung(Einstellung.planjahr, '2027');
    });
    await _tippe(tester, find.text('Budget'));
    await _tippe(tester, _chip);
    expect(find.text('Budget und Ist 2027'), findsOneWidget);
    expect(_kennzahlen(tester)[0], ('Budget seit Januar', '–', '2027 hat noch nicht begonnen'));

    await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '2026'));
    await tester.pumpAndSettle();
    expect(find.text('Budget und Ist 2026'), findsOneWidget);
    expect(_pfeil(tester, 'Weiter').onPressed, isNull);

    // Steigt die Grenze wieder, ohne dass geblättert wurde, gilt das alte Jahr.
    await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '2027'));
    await tester.pumpAndSettle();
    expect(find.text('Budget und Ist 2027'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Planjahr tut der Chip nichts, und es gibt keine Matrix', (tester) async {
    // Erst auf der Seite fehlt das Planjahr; die Einstellung selbst bleibt, weil
    // andere Module sie voraussetzen. Ohne Planjahr lädt die Kreditübersicht
    // endlos – hier steht sie fest, damit die Monatsansicht überhaupt rechnet.
    await starteApp(
      tester,
      vorbereiten: (db) => _ausgangswert(db, 'Lebensmittel', 600),
      ueberschreiben: [
        planjahrProvider.overrideWith((ref) => ref.watch(_ohnePlanjahr) ? null : 2026),
        kredituebersichtProvider.overrideWithValue(const AsyncData(<KreditMitStand>[])),
      ],
    );
    await _tippe(tester, find.text('Budget'));
    expect(find.textContaining('Ist-Ausgaben je Kategorie und Monat'), findsOneWidget);
    // Ohne Planjahr laden andere Teile der App endlos (Ladekreis); darum Schritt
    // für Schritt statt bis zur Ruhe.
    _anbieter(tester).read(_ohnePlanjahr.notifier).an();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Ist-Ausgaben je Kategorie und Monat'), findsNothing);
    expect(_inhalte(tester, _monatstabelle, 'Lebensmittel'), contains(euro(600)));

    await tester.tap(_chip);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<AuswahlChip>(_chip).ausgewaehlt, isFalse);
    expect(tester.widget<Zeitraumwahl>(find.byType(Zeitraumwahl)).text, 'Dezember 2026');
    expect(find.textContaining('Budget und Ist'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('scheitert die Jahreswahl, nennt die Ansicht den Fehler', (tester) async {
    await starteApp(tester, ueberschreiben: [
      budgetjahreProvider.overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
    ]);
    await _tippe(tester, find.text('Budget'));
    expect(find.text('Dezember 2026'), findsWidgets);
    await _tippe(tester, _chip);
    expect(
      find.text('Das Budget konnte nicht berechnet werden: Bad state: kaputt'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('solange die Jahreswahl lädt, dreht sich der Ladekreis', (tester) async {
    await starteApp(tester, ueberschreiben: [
      budgetjahreProvider.overrideWithValue(const AsyncLoading()),
    ]);
    await _tippe(tester, find.text('Budget'));
    expect(find.text('Dezember 2026'), findsWidgets);
    await tester.tap(_chip);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(AuswahlChip), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ohne Budgets steht im ganzen Jahr „–“ bei Budget und Rest', (tester) async {
    await starteApp(tester);
    await _tippe(tester, find.text('Budget'));
    await _tippe(tester, _chip);

    expect(_kennzahlen(tester), [
      ('Budget seit Januar', '–', 'kein Budget für 2026'),
      ('Ist seit Januar', euro(0), 'Januar bis Dezember 2026'),
      ('Rest fürs Jahr', '–', 'kein Budget für 2026'),
    ]);
    expect(
      _inhalte(tester, _tabelle('Budget und Ist 2026'), 'Summe'),
      ['Summe', '–', euro(0), '–', '–'],
    );
    await beendeApp(tester);
  });
}
