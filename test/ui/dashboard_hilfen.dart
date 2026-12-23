// Gemeinsame Hilfen für Tests, die auf der Startseite lesen oder klicken.
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Die Karte der Startseite mit dem Titel [titel].
Finder dashboardKarte(String titel) =>
    find.ancestor(of: find.text(titel), matching: find.byType(Card)).first;

/// Texte der Status-Chips in der Karte „Hinweise“, von oben nach unten – ohne
/// die Chips der Karte „Nächste Termine“.
List<String> hinweisChips(WidgetTester tester) => [
      for (final c in tester.widgetList<StatusChip>(
        find.descendant(of: dashboardKarte('Hinweise'), matching: find.byType(StatusChip)),
      ))
        c.text,
    ];

/// Klappt die Hinweise ohne Befund auf; tut nichts, wenn es die Zeile nicht
/// gibt oder sie schon aufgeklappt ist (Symbol expand_less).
Future<void> klappeHinweiseAuf(WidgetTester tester) async {
  final zeile = find.byKey(const ValueKey('hinweise_in_ordnung'));
  if (zeile.evaluate().isEmpty) return;
  final zu = find.descendant(of: zeile, matching: find.byIcon(Icons.expand_more));
  if (zu.evaluate().isEmpty) return;
  await tester.ensureVisible(zeile);
  await tester.pumpAndSettle();
  await tester.tap(zeile);
  await tester.pumpAndSettle();
}
