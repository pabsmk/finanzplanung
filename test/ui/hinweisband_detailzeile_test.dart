import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/detailzeile.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _zeige(WidgetTester tester, Widget kind, {double breite = 800}) =>
    tester.pumpWidget(MaterialApp(
      theme: appThema(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: breite, child: kind),
        ),
      ),
    ));

void main() {
  group('Hinweisband', () {
    const satz = 'Für den 31.12. ist noch kein Stand festgehalten.';

    testWidgets('ohne Aktion wie bisher: Punkt und Satz, kein Knopf', (tester) async {
      await _zeige(tester, const Hinweisband(typ: StatusTyp.warnung, text: satz));
      expect(find.text(satz), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(LayoutBuilder), findsNothing);
    });

    testWidgets('breit steht der Knopf rechts neben dem Satz', (tester) async {
      var geklickt = 0;
      await _zeige(
        tester,
        Hinweisband(
          typ: StatusTyp.warnung,
          text: satz,
          aktion: 'Stand prüfen',
          onAktion: () => geklickt++,
        ),
      );
      final knopf = find.widgetWithText(TextButton, 'Stand prüfen');
      expect(tester.getCenter(knopf).dy, closeTo(tester.getCenter(find.text(satz)).dy, 1));
      expect(tester.getTopLeft(knopf).dx, greaterThan(tester.getTopRight(find.text(satz)).dx));
      await tester.tap(knopf);
      expect(geklickt, 1);
    });

    testWidgets('schmal steht der Knopf unter dem Satz', (tester) async {
      await _zeige(
        tester,
        Hinweisband(typ: StatusTyp.warnung, text: satz, aktion: 'Übernehmen', onAktion: () {}),
        breite: 432,
      );
      final knopf = find.widgetWithText(TextButton, 'Übernehmen');
      expect(tester.getTopLeft(knopf).dy, greaterThan(tester.getBottomLeft(find.text(satz)).dy));
    });

    testWidgets('ohne onAktion ist der Knopf ausgegraut', (tester) async {
      await _zeige(
        tester,
        const Hinweisband(typ: StatusTyp.warnung, text: satz, aktion: 'Übernehmen'),
      );
      expect(tester.widget<TextButton>(find.byType(TextButton)).onPressed, isNull);
    });
  });

  group('Detailzeile', () {
    const lang = 'Vermögen 68.900,00 € · Schulden 10.640,00 € · und noch viel mehr Text, der '
        'nicht in die Zeile passt';

    testWidgets('mit Chip vor dem Wert bleibt sie einzeilig und gleich hoch', (tester) async {
      await _zeige(
        tester,
        Detailzeile(
          titel: 'Dezember 2026',
          beschreibung: lang,
          wert: '58.260,00 €',
          onTap: () {},
          status: const StatusChip(typ: StatusTyp.warnung, text: 'automatisch'),
        ),
        breite: 520,
      );
      final chip = find.byType(StatusChip);
      expect(chip, findsOneWidget);
      expect(tester.getTopRight(chip).dx, lessThan(tester.getTopLeft(find.text('58.260,00 €')).dx));
      expect(tester.getSize(find.byType(Detailzeile)).height, 64);
      final beschreibung = tester.widget<Text>(find.text(lang));
      expect((beschreibung.maxLines, beschreibung.overflow), (1, TextOverflow.ellipsis));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ohne Chip wie bisher', (tester) async {
      await _zeige(
        tester,
        const Detailzeile(titel: 'Heute', beschreibung: 'Vermögen · Schulden', wert: '1,00 €'),
      );
      expect(find.byType(StatusChip), findsNothing);
      expect(tester.getSize(find.byType(Detailzeile)).height, 64);
    });
  });
}
