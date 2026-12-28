// Die Bereiche der Zähler mit der Tastatur: Kennzeichen sind erreichbar, und
// eine gehaltene Taste öffnet keinen Dialog zweimal.
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'zaehler_daten.dart';

Future<void> _taste(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyEvent(taste);
  await tester.pumpAndSettle();
}

/// Setzt den Fokus auf den Knopf oder die Zeile um [ziel].
Future<void> _fokussiere(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  Focus.of(tester.element(ziel)).requestFocus();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('„Rechnung erwartet“ zeigt seinen Tag, sobald die Tabulatortaste hinkommt',
      (tester) async {
    await starteZaehler(tester, ladeEineWohnung, heute: tag(2027, 1, 11));
    await oeffneModul(tester);
    final chips = find.widgetWithText(StatusChip, 'Rechnung erwartet');
    expect(chips, findsNWidgets(2));
    final hinweis = find.textContaining('bis 11.02.2027\n\n');
    expect(hinweis, findsNothing);

    await _fokussiere(tester, find.text('Strom').first);
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus!.rect, tester.getRect(chips.first));
    expect(hinweis, findsOneWidget);
    // Weiter: Der Text schließt sich, das nächste Kennzeichen zeigt seinen.
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(hinweis, findsNothing);
    await _fokussiere(tester, find.text('Gas').first);
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus!.rect, tester.getRect(chips.last));
    expect(hinweis, findsOneWidget);
    // Die Eingabetaste öffnet auch von hier den Zähler.
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(find.text('Zähler bearbeiten'), findsOneWidget);
    expect(inhalt(tester, 'Zähler oder Vorrat'), 'Gas');
    await beendeApp(tester);
  });

  for (final (bereich, zeile) in [
    ('Zähler', 'Gas'),
    ('Preise', 'Gas'),
    ('Preise', 'Bonus'),
    ('Ablesungen', '01.11.2026'),
    ('Lieferungen', '01.02.2026'),
    ('Abrechnungen', '01.01.2025 – 31.12.2025'),
  ]) {
    testWidgets('gehaltene Eingabetaste in „$bereich“, Zeile „$zeile“', (tester) async {
      await starteZaehler(tester, (AppDatenbank db) async {
        await ladeEineWohnung(db);
        final repo = ZaehlerRepository(db);
        await repo.speichereGutschrift(
          zaehlerId: 1,
          datum: tag(2026, 3, 1),
          bezeichnung: 'Bonus',
          betrag: 50,
        );
        await repo.speichereAbrechnung(
          zaehlerId: 1,
          von: tag(2025, 1, 1),
          bis: tag(2025, 12, 31),
          anfangsstand: 0,
          endstand: 1000,
        );
      });
      await oeffneModul(tester, bereich);
      await _fokussiere(tester, find.text(zeile).last);
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsOneWidget);
      Focus.of(tester.element(find.text('Abbrechen'))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      // Der Fokus steht wieder auf der Zeile: Ein neuer Druck wirkt.
      await _taste(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsOneWidget);
      await beendeApp(tester);
    });
  }
}
