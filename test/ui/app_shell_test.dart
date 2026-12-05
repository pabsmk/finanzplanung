import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  testWidgets('Seitenleiste zeigt alle Module, Dashboard ist geöffnet', (tester) async {
    await starteApp(tester);

    for (final modul in Modul.values) {
      expect(find.text(modul.titel), findsAtLeastNWidgets(1), reason: modul.titel);
    }
    // Die Gruppen folgen dem Thema – die Ausbaustufen des Projekts stehen nicht im Menü.
    final leiste = find.byType(Seitenleiste);
    for (final titel in ['ÜBERSICHT', 'HAUSHALT', 'VERMÖGEN & WOHNEN', 'STEUER & VORSORGE']) {
      expect(find.descendant(of: leiste, matching: find.text(titel)), findsOneWidget);
    }
    expect(find.textContaining('AUSBAUSTUFE'), findsNothing);
    expect(
      [for (final m in Modul.values) if (m.gruppe == Modulgruppe.haushalt) m.titel],
      ['Einnahmen & Ausgaben', 'Verträge', 'Kredite & Tilgungsplan', 'Haushaltsbuch', 'Budget'],
    );
    // Ohne Daten erklärt das Dashboard den ersten Schritt.
    expect(find.text('Noch keine Daten'), findsOneWidget);
    expect(find.text('Stichtag 03.12.2026 · Planjahr 2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Klick in der Seitenleiste öffnet das Modul', (tester) async {
    await starteApp(tester);

    // Auch ein Modul aus der letzten Gruppe hat seinen eigenen Screen.
    await tester.tap(find.text('Versicherungscheck'));
    await tester.pumpAndSettle();
    expect(find.text('Bedarfsliste'), findsOneWidget);
    expect(find.text('Noch keine Daten'), findsNothing);

    // Die Bedarfsliste hat selbst eine Spalte „Verträge“.
    await tester.tap(
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Verträge')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Verträge'), findsOneWidget);
    await beendeApp(tester);
  });
}
