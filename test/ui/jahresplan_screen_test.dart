import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneJahresplan(WidgetTester tester) async {
  await tester.tap(find.text('Jahresplan'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Die Abrechnungen stehen unter den Tabellen – erst hinrollen, dann tippen.
Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('zeigt Kennzahlen und Monatswerte der Finanzmappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 2.500,00'), findsOneWidget);
    // Jahreswerte des Blatts Jahresplan (Spalte „Summe Jahr“).
    expect(find.textContaining('82.670,32'), findsOneWidget); // Einnahmen
    expect(find.textContaining('50.722,92'), findsOneWidget); // Ausgaben gesamt
    expect(find.textContaining('31.705,15'), findsOneWidget); // Saldo (Testfall 11)
    expect(find.textContaining('34.205,15'), findsOneWidget); // Kontostand 31.12. (Testfall 12)
    expect(find.text('Sparquote 38,4\u00A0%'), findsOneWidget);

    // Plan: Einnahmen Januar bis Juni 7.114 €, danach ohne den befristeten Nebenjob.
    expect(find.text('7.114'), findsNWidgets(6));
    expect(find.text('6.664'), findsNWidgets(6));
    // Verträge: ab April mit dem Fitnessstudio.
    expect(find.text('313'), findsNWidgets(3));
    expect(find.text('342'), findsNWidgets(9));
    // Die Nebenkosten-Nachzahlung zählt im November und in der Jahresspalte.
    expect(find.text('-242'), findsNWidgets(2));
    // Kontostand im Dezember und in der Jahresspalte.
    expect(find.text('34.205'), findsNWidgets(2));

    // Ist: Oktober und November aus dem Haushaltsbuch.
    expect(find.text('5.359'), findsNWidgets(2));
    expect(find.text('10.718'), findsOneWidget);
    // Abweichung: im November 793 € mehr ausgegeben als geplant.
    expect(find.text('793'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine neue Abrechnung zählt im Monat ihrer Fälligkeit', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    await _tippe(tester, find.text('Neue Abrechnung'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    // Februar ist einer der Monate, die die Formel der Mappe übergeht.
    await tester.enterText(_feld('Abrechnung'), 'Autoreparatur');
    await tester.enterText(_feld('Betrag'), '300');
    await tester.enterText(_feld('Fällig am'), '15.02.2026');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Autoreparatur'), findsOneWidget);
    expect(find.text('-300'), findsOneWidget);
    // 300 € weniger am Jahresende als die 34.205,15 € der Mappe.
    expect(find.textContaining('33.905,15'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Guthaben erhöht den Saldo; abgewählt zählt es nicht', (tester) async {
    await starteApp(tester);
    await _oeffneJahresplan(tester);
    expect(find.text('Noch keine Abrechnungen erfasst.'), findsOneWidget);

    await _tippe(tester, find.text('Neue Abrechnung'));
    await tester.enterText(_feld('Abrechnung'), 'Steuererstattung');
    await tester.enterText(_feld('Betrag'), '420');
    await tester.enterText(_feld('Fällig am'), '30.06.2026');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guthaben').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.textContaining('+420,00'), findsOneWidget);
    // Juni, Saldo, Kontostand ab Juni und die Jahresspalten.
    expect(find.text('420'), findsWidgets);
    expect(find.text('Ja'), findsOneWidget);

    await _tippe(tester, find.text('Steuererstattung'));
    expect(find.text('Abrechnung bearbeiten'), findsOneWidget);
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Im Plan berücksichtigen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nein').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Nein'), findsOneWidget);
    expect(find.text('420'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('der Anfangssaldo verschiebt den Kontostand aller Monate', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('am 01.01.2026'), findsOneWidget);
    await tester.enterText(_feld('Anfangssaldo'), '3.500');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Anfangssaldo 3.500,00'), findsOneWidget);
    // 1.000 € mehr als die 34.205,15 € der Mappe.
    expect(find.textContaining('35.205,15'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Daten bleibt der Plan leer und der Kontostand beim Anfangssaldo',
      (tester) async {
    await starteApp(tester);
    await _oeffneJahresplan(tester);

    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('Sparquote 0,0\u00A0%'), findsOneWidget);
    // Kein Monatswert: überall der Strich wie in der Mappe.
    expect(find.text('–'), findsWidgets);
    expect(find.text('Noch keine Abrechnungen erfasst.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Enter speichert den Anfangssaldo genau einmal', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);
    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();

    await tester.enterText(_feld('Anfangssaldo'), '3.500');
    // Zweimal Enter ohne Bild dazwischen: Ein zweites Schließen träfe sonst
    // die Seite hinter dem Dialog.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Anfangssaldo ändern'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 3.500,00'), findsOneWidget);
    await beendeApp(tester);
  });
}
