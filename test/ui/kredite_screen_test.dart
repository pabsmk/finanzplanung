import 'package:fl_chart/fl_chart.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneKredite(WidgetTester tester) async {
  await tester.tap(find.text('Kredite & Tilgungsplan'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

void main() {
  testWidgets('Übersicht zeigt die Kredite der Finanzmappe mit den Werten aus Excel',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);

    // Kopfzeile: Kreditraten laufender Kredite und Summe „Restschuld Ist“ (Dashboard der Mappe).
    expect(find.textContaining('3 Kredite'), findsOneWidget);
    expect(find.textContaining('596,57'), findsOneWidget);
    expect(find.textContaining('11.740,39'), findsOneWidget);

    // Zeile Autokredit: Rate, Restschuld Ist, Getilgt, voraussichtliches Ende.
    expect(find.textContaining('338,86'), findsWidgets);
    expect(find.textContaining('7.948,49'), findsOneWidget);
    expect(find.text('15.12.2028'), findsOneWidget);
    expect(find.text('Plangemäß + Sondertilgung'), findsNWidgets(2));
    expect(find.text('1 Rate fehlt'), findsOneWidget);

    // Aufteilung nach Personen mit den Namen aus den Einstellungen.
    expect(find.textContaining('Markus hat 500'), findsOneWidget);
    expect(find.textContaining('Petra hat 437'), findsOneWidget);
    expect(find.text('ausgeglichen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Detailansicht zeigt Kennzahlen, Diagramm und Tilgungsplan', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    await tester.tap(find.text('Autokredit').first);
    await tester.pumpAndSettle();

    // Kennzahlen des Blatts Tilgungsplan.
    expect(find.textContaining('7.948,43'), findsWidgets); // Restschuld heute
    expect(find.text('15.12.2028'), findsWidgets); // letzte Rate
    expect(find.text('noch 25 Raten'), findsOneWidget);
    expect(find.textContaining('2.216,00'), findsOneWidget); // Zinsen gesamt
    expect(find.textContaining('115,49'), findsOneWidget); // Zinsersparnis
    expect(find.text('57 Raten · 32 fällig · 0 fehlen'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);

    // Der Plan steht bei den zuletzt fälligen Raten, nicht am Kreditbeginn.
    expect(find.text('15.11.2026'), findsOneWidget);
    expect(find.text('15.04.2024'), findsNothing);
    expect(find.text('bezahlt'), findsWidgets);
    expect(find.text('geplant'), findsWidgets);

    await tester.tap(find.text('Kredite'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 Kredite'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine nachgetragene Rate behebt den Zahlungsrückstand', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    expect(find.text('1 Rate fehlt'), findsOneWidget);

    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    // Vorbelegt: erster Kredit der Liste (der Fernseher) mit seiner Rate und dem Stichtag.
    expect(find.textContaining('Vereinbarte Rate: 60,00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '60,00'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('1 Rate fehlt'), findsNothing);
    expect(find.text('Plangemäß'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('gibt es den Kredit nicht mehr, wird die Zahlung nicht erfasst', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final vorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
    await _oeffneKredite(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vereinbarte Rate: 60,00'), findsOneWidget);

    // Der vorbelegte Kredit verschwindet, während der Dialog offen ist – an
    // der App vorbei, damit der Dialog davon nichts erfährt.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM kredite WHERE name = '0%-Finanzierung Fernseher'"),
    );
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(
      find.text('Den Kredit „0%-Finanzierung Fernseher“ gibt es nicht mehr.'),
      findsOneWidget,
    );
    // Der Dialog bleibt offen und lässt sich weiter bedienen.
    expect(find.textContaining('Vereinbarte Rate: 60,00'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
      isNotNull,
    );
    expect(await tester.runAsync(() => db.select(db.zahlungen).get()), hasLength(vorher));
    await beendeApp(tester);
  });

  testWidgets('eine Sondertilgung senkt die Restschuld', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    await tester.tap(find.text('Küchenfinanzierung').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sondertilgung').last);
    await tester.pumpAndSettle();
    // Eine Sondertilgung hat keinen üblichen Betrag – das Feld ist leer.
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Betrag angeben, z. B. 250,00'), findsOneWidget);

    await tester.enterText(_feld('Betrag'), '1.000');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    final neu = zahlungen!.last;
    expect(neu.zuordnung, 'Küchenfinanzierung');
    expect(neu.zahlungsart, zahlungsartSondertilgung);
    expect(neu.betrag, 1000);
    // Sondertilgungen bisher 500 €, jetzt 1.500 €.
    expect(find.textContaining('1.500,00'), findsWidgets);
    await beendeApp(tester);
  });

  testWidgets('ein neuer Kredit erscheint mit berechneter Rate in der Übersicht', (tester) async {
    await starteApp(tester);
    await _oeffneKredite(tester);
    expect(find.text('Noch keine Kredite'), findsOneWidget);

    await tester.tap(find.text('Neuer Kredit').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsOneWidget); // Name
    expect(find.text('Betrag über 0 angeben'), findsOneWidget);
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    await tester.enterText(_feld('Kredit'), 'Autokredit');
    await tester.enterText(_feld('Kreditsumme'), '18.000');
    await tester.enterText(_feld('Zinssatz pro Jahr'), '4,9');
    await tester.enterText(_feld('Laufzeit'), '60');
    await tester.enterText(_feld('Erste Rate'), '15.04.2024');
    await tester.pump();
    // Dieselben Werte wie für den Autokredit in der Finanzmappe.
    expect(find.textContaining('Monatsrate 338,86'), findsOneWidget);
    expect(find.textContaining('letzte Rate 15.03.2029'), findsOneWidget);
    expect(find.textContaining('Zinsen gesamt 2.331,49'), findsOneWidget);

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Autokredit'), findsOneWidget);
    expect(find.textContaining('1 Kredit ·'), findsOneWidget);
    // Ohne „Zahlungen erfasst ab“ gilt der Kredit als planmäßig bedient.
    expect(find.text('Keine Erfassung'), findsOneWidget);
    expect(find.textContaining('8.948,49'), findsWidgets); // Restschuld nach Plan
    // Allein getragen: keine Aufteilung nach Personen.
    expect(find.text('Aufteilung nach Personen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Kredit lässt sich aus der Detailansicht löschen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    await tester.tap(find.text('Autokredit').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Kredit bearbeiten'), findsOneWidget);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    // Zurück in der Übersicht, ohne den Kredit und ohne seine Zahlungen.
    expect(find.textContaining('2 Kredite'), findsOneWidget);
    expect(find.text('Autokredit'), findsNothing);
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen!.where((z) => z.zuordnung == 'Autokredit'), isEmpty);
    // Zahlungen auf Verträge bleiben erhalten.
    expect(zahlungen.where((z) => z.zahlungsart == 'Vertragszahlung'), isNotEmpty);
    await beendeApp(tester);
  });
}
