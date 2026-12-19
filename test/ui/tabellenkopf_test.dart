import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _titel = 'Importierte Buchungen';
const _zusatz = '5 Buchungen · 16.11.2026 bis 18.11.2026';

/// Zeigt den Kopf mit einem Button in einer Karte der Breite [breite].
Future<void> _zeige(WidgetTester tester, double breite, {required bool umbrechend}) async {
  tester.view.physicalSize = const Size(2400, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: breite,
          child: Tabellenkopf(
            _titel,
            _zusatz,
            umbrechend: umbrechend,
            aktion: FilledButton(onPressed: () {}, child: const Text('3 übernehmen')),
          ),
        ),
      ),
    ),
  ));
}

Rect _knopf(WidgetTester tester) => tester.getRect(find.byType(FilledButton));

void main() {
  testWidgets('umbrechend: mit genug Platz sieht der Kopf aus wie ohne Umbruch', (tester) async {
    await _zeige(tester, 2000, umbrechend: false);
    final groesse = tester.getSize(find.byType(Tabellenkopf));
    final titel = tester.getRect(find.text(_titel));
    final zusatz = tester.getRect(find.text(_zusatz));
    final knopf = _knopf(tester);

    await _zeige(tester, 2000, umbrechend: true);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Tabellenkopf)), groesse);
    expect(tester.getRect(find.text(_titel)).topLeft, titel.topLeft);
    expect(tester.getRect(find.text(_zusatz)), zusatz);
    expect(_knopf(tester), knopf);

    // Auch wenn es gerade noch passt.
    final titelbreite = tester.getSize(find.text(_titel)).width;
    final noetig = 40 + titelbreite + 16 + zusatz.width + 16 + knopf.width;
    await _zeige(tester, noetig + 1, umbrechend: true);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Tabellenkopf)).height, groesse.height);
    expect(_knopf(tester).center.dy, tester.getRect(find.text(_zusatz)).center.dy);
  });

  testWidgets('umbrechend: fehlt der Platz, rückt der Button unter die Zusammenfassung',
      (tester) async {
    await _zeige(tester, 2000, umbrechend: true);
    final hoehe = tester.getSize(find.byType(Tabellenkopf)).height;
    final titelbreite = tester.getSize(find.text(_titel)).width;
    final zusatzbreite = tester.getSize(find.text(_zusatz)).width;
    final knopfbreite = _knopf(tester).width;
    final noetig = 40 + titelbreite + 16 + zusatzbreite + 16 + knopfbreite;

    await _zeige(tester, noetig - 2, umbrechend: true);
    expect(tester.takeException(), isNull);
    final titel = tester.getRect(find.text(_titel));
    final zusatz = tester.getRect(find.text(_zusatz));
    final knopf = _knopf(tester);
    // Der Titel bleibt einzeilig und ganz; Zusammenfassung und Button stehen rechts untereinander.
    expect(titel.width, titelbreite);
    expect(titel.left, 20);
    expect(zusatz.right, noetig - 2 - 20);
    expect(knopf.right, noetig - 2 - 20);
    expect(knopf.top, greaterThanOrEqualTo(zusatz.bottom));
    expect(titel.center.dy, zusatz.center.dy);
    expect(tester.getSize(find.byType(Tabellenkopf)).height, greaterThan(hoehe));
  });

  testWidgets('ohne Umbruch bleibt der Kopf, wie er war: der Titel nimmt den freien Platz',
      (tester) async {
    await _zeige(tester, 900, umbrechend: false);
    expect(tester.takeException(), isNull);
    final titel = tester.getRect(find.text(_titel));
    final zusatz = tester.getRect(find.text(_zusatz));
    expect(titel.left, 20);
    expect(titel.right, zusatz.left);
    expect(_knopf(tester).right, 880);
    expect(zusatz.right, _knopf(tester).left - 16);
  });
}
