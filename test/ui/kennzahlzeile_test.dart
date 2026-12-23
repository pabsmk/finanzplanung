import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Zeilen wie in der Karte „Bestand und Schulden“: untereinander, mit kleinem
/// Abstand, eine davon mit sehr langer Bezeichnung und eingefärbtem Wert.
const _zeilen = [
  Kennzahlzeile(bezeichnung: 'Kontostand 31.12. (Plan)', wert: '12.345,67 €'),
  Kennzahlzeile(
    bezeichnung: 'Eine sehr lange Bezeichnung, die in der schmalen Karte nicht in eine Zeile '
        'passt und deshalb mit Auslassungspunkten endet',
    wert: '-1.234.567,89 €',
    wertFarbe: AppFarben.statusKritisch,
  ),
  Kennzahlzeile(bezeichnung: 'Davon getilgt', wert: '42 %'),
];

void main() {
  testWidgets('eine Kennzahlzeile ist so hoch, wie Kennzahlzeile.hoehe sagt', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: appThema(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 360,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(Mass.abstand20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, z) in _zeilen.indexed) ...[
                      if (i > 0) const SizedBox(height: Mass.abstand4),
                      z,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    expect(Kennzahlzeile.hoehe, 40);
    final zeilen = find.byType(Kennzahlzeile);
    expect(zeilen, findsNWidgets(_zeilen.length));
    for (var i = 0; i < _zeilen.length; i++) {
      expect(tester.getSize(zeilen.at(i)).height, Kennzahlzeile.hoehe);
    }
    // Von Zeile zu Zeile genau eine Höhe und der Abstand – darauf baut die
    // Höhe des Cashflow-Diagramms neben der Karte.
    final oben = [for (var i = 0; i < _zeilen.length; i++) tester.getTopLeft(zeilen.at(i)).dy];
    expect(oben[1] - oben[0], Kennzahlzeile.hoehe + Mass.abstand4);
    expect(oben[2] - oben[1], Kennzahlzeile.hoehe + Mass.abstand4);
    expect(tester.takeException(), isNull);
  });
}
