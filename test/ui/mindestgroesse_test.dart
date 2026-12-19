// Das Fenster lässt sich nicht kleiner als 1100 × 700 ziehen. Jedes Modul
// muss bei dieser Größe ohne Überlauf auskommen.
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

void main() {
  testWidgets('jedes Modul passt in ein Fenster von 1100 × 700', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Start');

    for (final modul in Modul.values) {
      final eintrag = find.descendant(
        of: find.byType(Seitenleiste),
        matching: find.text(modul.titel),
      );
      // Bei 700 Höhe rollt die Seitenleiste.
      await tester.ensureVisible(eintrag);
      await tester.pumpAndSettle();
      await tester.tap(eintrag);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: modul.titel);
    }
    await beendeApp(tester);
  });
}
