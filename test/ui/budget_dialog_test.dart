// Der Dialog „Budget für …“: Ausgangswert, Budgetverlauf und die Dialoge
// für eine Budgetänderung, aufgerufen aus der Monatsansicht des Budgets.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/budget/budget_dialog.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/verlaufstexte.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

/// Uhr für einen Stichtag im März 2027; das Planjahr ist dann 2027.
DateTime _maerz2027() => DateTime(2027, 3, 15, 8);

const _ohneAenderungen = 'Gilt in jedem Monat, auch in vergangenen. Soll es sich erst ab einem '
    'Monat ändern, nimm „Budget ändern ab …“.';
const _archiv2026 =
    'Das Jahr 2026 ist schon abgeschlossen; seine archivierten Werte rechnet die App nicht neu.';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// [ziel] im obersten Dialog.
Finder _imDialog(Finder ziel) => find.descendant(of: find.byType(Dialog).last, matching: ziel);

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

String _feldtext(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

Future<void> _eingeben(WidgetTester tester, String bezeichnung, String text) async {
  await tester.enterText(_feld(bezeichnung), text);
  await tester.pumpAndSettle();
}

TextButton _textknopf(WidgetTester tester, String text) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, text));

/// Öffnet das Budget und den Dialog der Kategorie [kategorie] im gezeigten
/// Monat; [blaettern] blättert vorher so viele Monate weiter.
Future<void> _oeffne(WidgetTester tester, String kategorie, {int blaettern = 0}) async {
  await _tippe(tester, find.text('Budget'));
  for (var i = 0; i < blaettern; i++) {
    await _tippe(tester, find.byTooltip('Weiter'));
  }
  await _tippe(tester, find.text(kategorie).first);
  expect(find.text('Budget für $kategorie'), findsOneWidget);
}

Future<void> _ausgangswert(AppDatenbank db, String kategorie, double betrag) =>
    BudgetRepository(db).setze(kategorie, betrag);

Future<void> _aenderung(AppDatenbank db, String kategorie, DateTime ab, double betrag) =>
    BudgetRepository(db).standSpeichern(kategorie, gueltigAb: ab, betrag: betrag);

/// Energie mit 180,00 € ab Beginn, 190,00 € ab 01/2027 und 210,00 € ab 04/2027.
Future<void> _energie(AppDatenbank db) async {
  await _ausgangswert(db, 'Energie', 180);
  await _aenderung(db, 'Energie', _tag(2027, 1, 1), 190);
  await _aenderung(db, 'Energie', _tag(2027, 4, 1), 210);
}

Future<Map<String, double>> _budgets(WidgetTester tester, AppDatenbank db) async {
  final zeilen = await tester.runAsync(() => db.select(db.budgets).get());
  return {for (final z in zeilen!) z.kategorie: z.betrag};
}

Future<List<(String, DateTime, double)>> _staende(WidgetTester tester, AppDatenbank db) async {
  final zeilen = await tester.runAsync(() => db.select(db.budgetstaende).get());
  return [for (final z in zeilen!) (z.kategorie, z.gueltigAb, z.betrag)];
}

Future<void> _sql(WidgetTester tester, AppDatenbank db, String befehl) async {
  await tester.runAsync(() => db.customStatement(befehl));
}

String _sperre(String name, String wann, String tabelle) =>
    'CREATE TRIGGER $name $wann ON $tabelle '
    "BEGIN SELECT RAISE(ABORT, 'database is locked'); END";

void main() {
  testWidgets('ohne Budgetänderungen: Feld, Vorschau, Nebenaktion und Feldprüfung',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 250));
    await _oeffne(tester, 'Mobilität');

    expect(
      find.text('Laut Plan fallen im Dezember 2026 ${euro(0)} an. 0 bedeutet: kein Budget.'),
      findsOneWidget,
    );
    expect(_feldtext(tester, 'Monatsbudget'), '250,00');
    final feld = tester.widget<EditableText>(
      find.descendant(of: _feld('Monatsbudget'), matching: find.byType(EditableText)),
    );
    expect(feld.focusNode.hasFocus, isTrue);
    expect(find.text(_ohneAenderungen), findsOneWidget);
    expect(find.text('Budgetverlauf'), findsNothing);
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNotNull);
    expect(find.text(erstSpeichernText), findsNothing);
    expect(find.widgetWithText(TextButton, 'Löschen'), findsNothing);
    final rahmen = tester.getSize(find.descendant(
      of: find.byType(Dialograhmen),
      matching: find.byType(ConstrainedBox),
    ).first);
    expect(rahmen.width, 608);

    // Ein geändertes Feld sperrt die Nebenaktion, bis es wieder stimmt.
    await _eingeben(tester, 'Monatsbudget', '280');
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNull);
    expect(find.text(erstSpeichernText), findsOneWidget);
    await _eingeben(tester, 'Monatsbudget', '250');
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNotNull);
    expect(find.text(erstSpeichernText), findsNothing);

    await _eingeben(tester, 'Monatsbudget', '');
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNull);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.text('Monatsbudget angeben, z. B. 150,00'), findsOneWidget);
    await _eingeben(tester, 'Monatsbudget', '-20');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.text('Monatsbudget darf nicht negativ sein'), findsOneWidget);

    // Keine Obergrenze.
    await _eingeben(tester, 'Monatsbudget', '2000000');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect((await _budgets(tester, db))['Mobilität'], 2000000);
    expect(await _staende(tester, db), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('mit Budgetänderungen: Feld ab Beginn, Vorschau und Karte „Budgetverlauf“',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _energie(db);
      // Ohne Zeile in den Budgets: ab Beginn kein Budget.
      await _aenderung(db, 'Kinder', _tag(2026, 11, 1), 120);
      await _aenderung(db, 'Kinder', _tag(2027, 1, 1), 0);
    });
    await _oeffne(tester, 'Energie');

    expect(_feldtext(tester, 'Monatsbudget ab Beginn'), '180,00');
    expect(
      find.text('Gilt bis 12/2026; ab 01/2027 gelten die Budgetänderungen im Budgetverlauf.'),
      findsOneWidget,
    );
    expect(find.text(_ohneAenderungen), findsNothing);
    expect(_imDialog(find.text('Budgetverlauf')), findsOneWidget);
    // Die Aktion trägt allein die Karte; eine Nebenaktion gibt es nicht.
    expect(_imDialog(find.text('Budget ändern ab …')), findsOneWidget);
    for (final text in [
      'ab Beginn',
      euro(180),
      'ab 01/2027',
      euro(190),
      '${euroMitVorzeichen(10)} (${prozentMitVorzeichen(10 / 180)})',
      'ab 04/2027',
      euro(210),
      '${euroMitVorzeichen(20)} (${prozentMitVorzeichen(20 / 190)})',
    ]) {
      expect(_imDialog(find.text(text)), findsOneWidget, reason: text);
    }
    expect(prozentMitVorzeichen(10 / 180), startsWith('+5,6'));
    expect(prozentMitVorzeichen(20 / 190), startsWith('+10,5'));

    // „ab Beginn“ führt ins Feld und markiert seinen Text.
    final feld = tester.widget<TextFormField>(_feld('Monatsbudget ab Beginn')).controller!;
    feld.selection = const TextSelection.collapsed(offset: 0);
    await _tippe(tester, _imDialog(find.text('ab Beginn')));
    expect(feld.selection, const TextSelection(baseOffset: 0, extentOffset: 6));

    // Ein geändertes Feld sperrt die Karte.
    await _eingeben(tester, 'Monatsbudget ab Beginn', '185');
    expect(_imDialog(find.text(erstSpeichernText)), findsOneWidget);
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNull);
    await _tippe(tester, _imDialog(find.text('ab 04/2027')));
    expect(find.text('Budget ab 04/2027'), findsNothing);

    await _tippe(tester, find.text('Abbrechen'));
    await _tippe(tester, find.text('Kinder').first);
    expect(_feldtext(tester, 'Monatsbudget ab Beginn'), '0,00');
    expect(
      find.text('Gilt bis 10/2026; ab 11/2026 gelten die Budgetänderungen im Budgetverlauf.'),
      findsOneWidget,
    );
    expect(_imDialog(find.text('kein Budget')), findsNWidgets(2));
    expect(_imDialog(find.text(euro(120))), findsOneWidget);
    expect(_imDialog(find.text(euroMitVorzeichen(120))), findsOneWidget);
    expect(_imDialog(find.text('kein Budget mehr')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein später gespeicherter Ausgangswert lässt das Feld stehen', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 250));
    await _oeffne(tester, 'Mobilität');
    await tester.runAsync(() => _ausgangswert(db, 'Mobilität', 300));
    await tester.pumpAndSettle();

    // Das Feld zeigt weiter den Wert vom Öffnen und weicht nun vom
    // gespeicherten ab.
    expect(_feldtext(tester, 'Monatsbudget'), '250,00');
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNull);
    expect(find.text(erstSpeichernText), findsOneWidget);
    await _eingeben(tester, 'Monatsbudget', '300');
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNotNull);
    expect(find.text(erstSpeichernText), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('scheitert das Speichern, bleibt der Dialog offen und nennt den Fehler',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 250));
    await _oeffne(tester, 'Mobilität');
    await _sql(tester, db, _sperre('sperre_neu', 'BEFORE INSERT', 'budgets'));
    await _sql(tester, db, _sperre('sperre_alt', 'BEFORE UPDATE', 'budgets'));

    await _eingeben(tester, 'Monatsbudget', '300');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.text('Budget für Mobilität'), findsOneWidget);
    final fehler = find.textContaining('Das Budget konnte nicht gespeichert werden. (');
    expect(fehler, findsOneWidget);
    expect(tester.widget<Text>(fehler).data, contains('database is locked'));
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
      isNotNull,
    );

    // Ein Versuch, der die Feldprüfung nicht besteht, lässt den Satz stehen.
    await _eingeben(tester, 'Monatsbudget', '');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(fehler, findsOneWidget);

    await _sql(tester, db, 'DROP TRIGGER sperre_neu');
    await _sql(tester, db, 'DROP TRIGGER sperre_alt');
    await _eingeben(tester, 'Monatsbudget', '300');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect((await _budgets(tester, db))['Mobilität'], 300);
    await beendeApp(tester);
  });

  group('Budget ändern ab …', () {
    testWidgets('aus einem späteren Monat gibt er das Datum vor', (tester) async {
      await starteApp(
        tester,
        uhr: _maerz2027,
        vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 250),
      );
      await _oeffne(tester, 'Mobilität', blaettern: 1);
      expect(find.textContaining('Laut Plan fallen im April 2027'), findsOneWidget);
      await _tippe(tester, find.text('Budget ändern ab …'));
      expect(_imDialog(find.text('Budget ändern')), findsNWidgets(2));
      expect(_feldtext(tester, 'Gültig ab'), '01.04.2027');
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      expect(find.text('Budget für Mobilität'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('aus dem Stichtagsmonat der Folgemonat; Speichern schließt beide Dialoge',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _maerz2027,
        vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 250),
      );
      await _oeffne(tester, 'Mobilität');
      expect(find.textContaining('Laut Plan fallen im März 2027'), findsOneWidget);
      await _tippe(tester, find.text('Budget ändern ab …'));
      expect(_feldtext(tester, 'Gültig ab'), '01.04.2027');
      await _eingeben(tester, 'Neues Budget', '280');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Budget ändern'));

      expect(find.byType(Dialog), findsNothing);
      expect(await _staende(tester, db), [('Mobilität', _tag(2027, 4, 1), 280.0)]);
      expect((await _budgets(tester, db))['Mobilität'], 250);
      // März zählt weiter mit dem bisherigen Budget, ab April mit dem neuen.
      expect(find.text('ab 04/2027: ${euro(280)}'), findsOneWidget);
      await _tippe(tester, find.byTooltip('Weiter'));
      expect(find.text(euro(280)), findsWidgets);
      expect(find.text('seit 04/2027'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('aus Dezember 2026 beim Stichtag 03.12.2026 der 01.01.2027', (tester) async {
      await starteApp(tester, vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 250));
      await _oeffne(tester, 'Mobilität');
      await _tippe(tester, find.text('Budget ändern ab …'));
      expect(_feldtext(tester, 'Gültig ab'), '01.01.2027');
      await beendeApp(tester);
    });

    testWidgets('über die Karte bleibt der Budgetdialog offen und das Feld stehen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: _energie);
      await _oeffne(tester, 'Energie');
      await _tippe(tester, _imDialog(find.text('Budget ändern ab …')));
      expect(_imDialog(find.text('Budget ändern')), findsNWidgets(2));
      await _eingeben(tester, 'Neues Budget', '230');
      await _eingeben(tester, 'Gültig ab', '01.07.2027');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Budget ändern'));

      expect(find.text('Budget für Energie'), findsOneWidget);
      expect(_imDialog(find.text('ab 07/2027')), findsOneWidget);
      expect(_imDialog(find.text(euro(230))), findsOneWidget);
      expect(_feldtext(tester, 'Monatsbudget ab Beginn'), '180,00');
      expect(await _staende(tester, db), hasLength(3));
      await beendeApp(tester);
    });
  });

  group('Budget ändern ab … im Januar', () {
    DateTime januar12() => DateTime(2027, 1, 12, 8);
    DateTime januar14() => DateTime(2027, 1, 14, 8);

    testWidgets('ohne Stand im Jahr der Erste des Jahres samt Vorschau', (tester) async {
      await starteApp(
        tester,
        uhr: januar12,
        vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 650),
      );
      await _oeffne(tester, 'Mobilität');
      expect(find.textContaining('Laut Plan fallen im Januar 2027'), findsOneWidget);
      await _tippe(tester, find.text('Budget ändern ab …'));
      expect(_feldtext(tester, 'Gültig ab'), '01.01.2027');
      await _eingeben(tester, 'Neues Budget', '700');
      expect(
        find.text('Bis 31.12.2026 gelten ${euro(650)}, ab 01.01.2027 ${euro(700)}.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('mit einem künftigen Stand im Jahr der Erste nach dem Stichtag',
        (tester) async {
      await starteApp(
        tester,
        uhr: januar14,
        vorbereiten: (db) async {
          await _ausgangswert(db, 'Mobilität', 650);
          await _aenderung(db, 'Mobilität', _tag(2027, 3, 1), 700);
        },
      );
      await _oeffne(tester, 'Mobilität');
      expect(_imDialog(find.text('Budgetverlauf')), findsOneWidget);
      await _tippe(tester, _imDialog(find.text('Budget ändern ab …')));
      expect(_feldtext(tester, 'Gültig ab'), '01.02.2027');
      await beendeApp(tester);
    });

    testWidgets('mit einem Stand ab dem Ersten des Jahres der Erste nach dem Stichtag',
        (tester) async {
      await starteApp(
        tester,
        uhr: januar14,
        vorbereiten: (db) async {
          await _ausgangswert(db, 'Mobilität', 650);
          await _aenderung(db, 'Mobilität', _tag(2027, 1, 1), 700);
        },
      );
      await _oeffne(tester, 'Mobilität');
      await _tippe(tester, _imDialog(find.text('Budget ändern ab …')));
      expect(_feldtext(tester, 'Gültig ab'), '01.02.2027');
      await beendeApp(tester);
    });

    testWidgets('mit einem Stand nur im Vorjahr der Erste des Jahres', (tester) async {
      await starteApp(
        tester,
        uhr: januar14,
        vorbereiten: (db) async {
          await _ausgangswert(db, 'Mobilität', 650);
          await _aenderung(db, 'Mobilität', _tag(2026, 6, 1), 600);
        },
      );
      await _oeffne(tester, 'Mobilität');
      expect(_imDialog(find.text('Budgetverlauf')), findsOneWidget);
      await _tippe(tester, _imDialog(find.text('Budget ändern ab …')));
      expect(_feldtext(tester, 'Gültig ab'), '01.01.2027');
      await beendeApp(tester);
    });

    testWidgets('aus Februar gibt der gezeigte Monat das Datum vor', (tester) async {
      await starteApp(
        tester,
        uhr: januar14,
        vorbereiten: (db) => _ausgangswert(db, 'Mobilität', 650),
      );
      await _oeffne(tester, 'Mobilität', blaettern: 1);
      expect(find.textContaining('Laut Plan fallen im Februar 2027'), findsOneWidget);
      await _tippe(tester, find.text('Budget ändern ab …'));
      expect(_feldtext(tester, 'Gültig ab'), '01.02.2027');
      await beendeApp(tester);
    });
  });

  testWidgets('rückwirkend im abgeschlossenen Jahr: Bänder in Dialog und Löschrückfrage',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _ausgangswert(db, 'Kinder', 120);
      await _aenderung(db, 'Kinder', _tag(2026, 11, 1), 150);
      await db.into(db.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 40000,
            ausgaben: 30000,
            gesamtvermoegen: 5000,
            schulden: 0,
            abgeschlossenAm: Value(_tag(2027, 1, 2)),
          ));
    });
    await _oeffne(tester, 'Kinder');

    await _tippe(tester, _imDialog(find.text('Budget ändern ab …')));
    await _eingeben(tester, 'Neues Budget', '130');
    await _eingeben(tester, 'Gültig ab', '01.10.2026');
    expect(
      find.text('$_archiv2026 Budget und Ansicht „Ganzes Jahr“ zeigen das neue Budget trotzdem '
          'sofort.'),
      findsOneWidget,
    );
    await _tippe(tester, _imDialog(find.text('Abbrechen')));

    await _tippe(tester, _imDialog(find.text('ab 11/2026')));
    expect(_imDialog(find.text('Budget ab 11/2026')), findsOneWidget);
    await _tippe(tester, _imDialog(find.text('Löschen')));
    expect(find.text('Budgetänderung löschen?'), findsOneWidget);
    expect(
      find.textContaining('Die Budgetänderung ab 11/2026 wird gelöscht. Ab dann gilt wieder '
          '${euro(120)}.'),
      findsOneWidget,
    );
    expect(
      find.text('$_archiv2026 Budget und Ansicht „Ganzes Jahr“ zeigen die Änderung trotzdem '
          'sofort.'),
      findsOneWidget,
    );
    await _tippe(tester, _imDialog(find.text('Löschen')));

    // Der Budgetdialog bleibt offen; ohne Budgetänderung gibt es keine Karte.
    expect(find.text('Budget für Kinder'), findsOneWidget);
    expect(find.text('Budgetverlauf'), findsNothing);
    expect(_textknopf(tester, 'Budget ändern ab …').onPressed, isNotNull);
    expect(await _staende(tester, db), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('Fehler beim Speichern und Löschen einer Budgetänderung', (tester) async {
    final db = await starteApp(tester, vorbereiten: _energie);
    await _oeffne(tester, 'Energie');

    await _tippe(tester, _imDialog(find.text('Budget ändern ab …')));
    await _eingeben(tester, 'Neues Budget', '230');
    await _eingeben(tester, 'Gültig ab', '01.07.2027');
    await _sql(tester, db, _sperre('sperre_neu', 'BEFORE INSERT', 'budgetstaende'));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Budget ändern'));
    final speichern = find.textContaining('Die Budgetänderung konnte nicht gespeichert werden. (');
    expect(speichern, findsOneWidget);
    expect(tester.widget<Text>(speichern).data, contains('database is locked'));
    expect(find.widgetWithText(FilledButton, 'Budget ändern'), findsOneWidget);
    await _tippe(tester, _imDialog(find.text('Abbrechen')));
    expect(await _staende(tester, db), hasLength(2));

    await _sql(tester, db, _sperre('sperre_alt', 'BEFORE DELETE', 'budgetstaende'));
    await _tippe(tester, _imDialog(find.text('ab 04/2027')));
    await _tippe(tester, _imDialog(find.text('Löschen')));
    await _tippe(tester, _imDialog(find.text('Löschen')));
    final loeschen = find.textContaining('Die Budgetänderung konnte nicht gelöscht werden. (');
    expect(loeschen, findsOneWidget);
    expect(tester.widget<Text>(loeschen).data, contains('database is locked'));
    expect(find.text('Budget ab 04/2027'), findsOneWidget);
    expect(await _staende(tester, db), hasLength(2));
    await beendeApp(tester);
  });

  testWidgets('0 als Ausgangswert lässt die Budgetänderungen stehen', (tester) async {
    final db = await starteApp(tester, vorbereiten: _energie);
    await _oeffne(tester, 'Energie');
    await _eingeben(tester, 'Monatsbudget ab Beginn', '0');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(await _budgets(tester, db), isNot(contains('Energie')));
    expect(await _staende(tester, db), hasLength(2));

    // Dezember 2026 hat kein Budget mehr, ab Januar gelten die Änderungen.
    expect(find.text('ab 01/2027: ${euro(190)}'), findsOneWidget);
    await _tippe(tester, find.text('Energie').first);
    expect(_feldtext(tester, 'Monatsbudget ab Beginn'), '0,00');
    expect(_imDialog(find.text('Budgetverlauf')), findsOneWidget);
    expect(_imDialog(find.text('kein Budget')), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await _tippe(tester, find.byTooltip('Weiter'));
    expect(find.text(euro(190)), findsWidgets);
    expect(find.text('ab 04/2027: ${euro(210)}'), findsOneWidget);
    await beendeApp(tester);
  });

  group('solange der Budgetverlauf fehlt', () {
    for (final (fall, wert) in <(String, AsyncValue<Never>)>[
      ('lädt', const AsyncLoading()),
      ('ein Fehler', AsyncError(StateError('kaputt'), StackTrace.empty)),
    ]) {
      testWidgets('$fall: nur der Ladekreis, Escape schließt', (tester) async {
        await _zeigeDialog(tester, [
          budgetverlaeufeProvider.overrideWithValue(wert),
          archivjahreProvider.overrideWith((ref) => Stream.value(const <JahrZeile>[])),
        ]);
        expect(_imDialog(find.byType(CircularProgressIndicator)), findsOneWidget);
        expect(find.byType(Dialograhmen), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        // Der Ladekreis dreht sich weiter; darum Bild für Bild statt bis zur Ruhe.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(Dialog), findsNothing);
      });
    }
  });
}

/// Öffnet den Budgetdialog ohne App, nur mit den Anbietern aus [ueberschreiben].
Future<void> _zeigeDialog(WidgetTester tester, List<Override> ueberschreiben) async {
  await tester.pumpWidget(ProviderScope(
    overrides: ueberschreiben,
    child: MaterialApp(
      theme: appThema(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(showDialog<void>(
              context: context,
              builder: (_) => BudgetDialog(kategorie: 'Energie', monat: _tag(2026, 12, 1), plan: 0),
            )),
            child: const Text('öffnen'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('öffnen'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}
