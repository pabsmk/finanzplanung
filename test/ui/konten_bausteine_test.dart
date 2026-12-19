import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/betragsfeld.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Zeigt [kind] oben links in fester Breite.
Future<void> _zeige(WidgetTester tester, Widget kind, {double breite = 1100}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: breite, child: kind),
      ),
    ),
  ));
}

Color? _farbe(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

Datentabelle _tabelle({required int zeilen, String? fussText, bool rollend = false}) =>
    Datentabelle(
      spalten: const [Tabellenspalte('Datum', breite: 92), Tabellenspalte('Beschreibung')],
      zeilen: zeilen,
      zellen: (context, i) => [Text('Tag $i'), Text('Zeile $i')],
      mindestbreite: 960,
      rollend: rollend,
      leerText: 'Nichts da',
      fussText: fussText,
    );

void main() {
  group('Datentabelle mit Text unter den Zeilen', () {
    const fuss = 'Vor dem Anfangsstand rechnet das Konto keinen Stand.';

    testWidgets('steht unter der letzten Zeile in der Karte, im Stil des Leertexts',
        (tester) async {
      await _zeige(tester, _tabelle(zeilen: 2, fussText: fuss));
      expect(find.text('Zeile 1'), findsOneWidget);
      expect(find.text(fuss), findsOneWidget);
      expect(find.text('Nichts da'), findsNothing);
      expect(
        tester.getTopLeft(find.text(fuss)).dy,
        greaterThan(tester.getBottomLeft(find.text('Zeile 1')).dy),
      );
      expect(find.descendant(of: find.byType(Card), matching: find.text(fuss)), findsOneWidget);
      expect(_farbe(tester, fuss), AppFarben.textSekundaer);
      final abstand = tester.widget<Padding>(
        find.ancestor(of: find.text(fuss), matching: find.byType(Padding)).first,
      );
      expect(abstand.padding, const EdgeInsets.all(Mass.abstand32));
    });

    testWidgets('steht auch unter einer rollenden Tabelle', (tester) async {
      await _zeige(
        tester,
        SizedBox(height: 600, child: _tabelle(zeilen: 3, fussText: fuss, rollend: true)),
      );
      expect(find.text(fuss), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(fuss)).dy,
        greaterThan(tester.getBottomLeft(find.text('Zeile 2')).dy),
      );
    });

    testWidgets('ohne Zeilen gilt nur der Leertext', (tester) async {
      await _zeige(tester, _tabelle(zeilen: 0, fussText: fuss));
      expect(find.text('Nichts da'), findsOneWidget);
      expect(find.text(fuss), findsNothing);
    });

    testWidgets('ohne den Text bleibt die Tabelle wie bisher', (tester) async {
      await _zeige(tester, _tabelle(zeilen: 2));
      expect(find.text('Zeile 1'), findsOneWidget);
      expect(find.text('Nichts da'), findsNothing);
      // Die letzte Zeile hat wie bisher keine Trennlinie.
      final letzte = tester.widget<Container>(
        find.ancestor(of: find.text('Zeile 1'), matching: find.byType(Container)).first,
      );
      expect((letzte.decoration! as BoxDecoration).border, isNull);
      final hoehe = tester.getSize(find.byType(Card)).height;
      await _zeige(tester, _tabelle(zeilen: 2, fussText: fuss));
      expect(tester.getSize(find.byType(Card)).height, greaterThan(hoehe));
    });
  });

  group('Farben der Kennzahlen und Zellen', () {
    testWidgets('KpiKarte färbt den Zusatz nur mit Angabe', (tester) async {
      await _zeige(
        tester,
        const Row(
          children: [
            Expanded(child: KpiKarte(bezeichnung: 'Kontostand', wert: '1,00 €', zusatz: 'bisher')),
            Expanded(
              child: KpiKarte(
                bezeichnung: 'Abgestimmt bis',
                wert: '31.08.2026',
                zusatz: 'gewarnt',
                zusatzFarbe: AppFarben.statusWarnung,
              ),
            ),
          ],
        ),
      );
      expect(_farbe(tester, 'bisher'), AppFarben.textTertiaer);
      expect(_farbe(tester, 'gewarnt'), AppFarben.statusWarnung);
      expect(_farbe(tester, '1,00 €'), AppFarben.textPrimaer);
    });

    testWidgets('Kennzahlzeile färbt den Wert nur mit Angabe', (tester) async {
      await _zeige(
        tester,
        const Column(
          children: [
            Kennzahlzeile(bezeichnung: 'Rechnerischer Stand', wert: '2.801,45 €'),
            Kennzahlzeile(
              bezeichnung: 'Abweichung',
              wert: 'Laut Bank 18,50 € weniger als gerechnet',
              wertFarbe: AppFarben.statusWarnung,
            ),
          ],
        ),
      );
      expect(_farbe(tester, '2.801,45 €'), AppFarben.textPrimaer);
      expect(_farbe(tester, 'Laut Bank 18,50 € weniger als gerechnet'), AppFarben.statusWarnung);
      expect(_farbe(tester, 'Abweichung'), AppFarben.textSekundaer);
    });

    testWidgets('Zweizeilig färbt die untere Zeile nur mit Angabe', (tester) async {
      await _zeige(
        tester,
        const Column(
          children: [
            Zweizeilig('Einnahme', 'Gehalt'),
            Zweizeilig(
              'Laut Bank 2.782,95 €',
              '18,50 € weniger als gerechnet',
              obenFarbe: AppFarben.textTertiaer,
              untenFarbe: AppFarben.statusWarnung,
            ),
          ],
        ),
      );
      expect(_farbe(tester, 'Einnahme'), AppFarben.textPrimaer);
      expect(_farbe(tester, 'Gehalt'), AppFarben.textSekundaer);
      expect(_farbe(tester, 'Laut Bank 2.782,95 €'), AppFarben.textTertiaer);
      expect(_farbe(tester, '18,50 € weniger als gerechnet'), AppFarben.statusWarnung);
    });
  });

  group('Betragsfeld mit eigener Prüfung des leeren Felds', () {
    Future<GlobalKey<FormState>> zeigeFelder(
      WidgetTester tester, {
      required TextEditingController mitPruefung,
      required String? Function() leer,
    }) async {
      final formular = GlobalKey<FormState>();
      await _zeige(
        tester,
        Form(
          key: formular,
          child: Column(
            children: [
              Betragsfeld(
                controller: mitPruefung,
                bezeichnung: 'Anfangsstand',
                negativText: null,
                leerPruefen: leer,
              ),
              Betragsfeld(controller: TextEditingController(), bezeichnung: 'Pflicht'),
              Betragsfeld(
                controller: TextEditingController(),
                bezeichnung: 'Frei',
                leerErlaubt: true,
              ),
            ],
          ),
        ),
        breite: 400,
      );
      return formular;
    }

    testWidgets('leer meldet sie ihren Text, ohne sie prüft das Feld wie bisher',
        (tester) async {
      final controller = TextEditingController();
      final formular = await zeigeFelder(
        tester,
        mitPruefung: controller,
        leer: () => 'Fehlt – gehört zum anderen Feld.',
      );
      expect(formular.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Fehlt – gehört zum anderen Feld.'), findsOneWidget);
      // Nur das Pflichtfeld ohne eigene Prüfung meldet den bisherigen Text.
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);

      // Gefüllt prüft das Feld wie bisher, die eigene Prüfung gilt nur leer.
      controller.text = 'abc';
      formular.currentState!.validate();
      await tester.pump();
      expect(find.text('Fehlt – gehört zum anderen Feld.'), findsNothing);
      expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(2));

      controller.text = '-12,90';
      formular.currentState!.validate();
      await tester.pump();
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      expect(find.text('Der Wert darf nicht negativ sein'), findsNothing);
    });

    testWidgets('liefert sie nichts, ist das leere Feld gültig', (tester) async {
      final formular = await zeigeFelder(
        tester,
        mitPruefung: TextEditingController(),
        leer: () => null,
      );
      formular.currentState!.validate();
      await tester.pump();
      // Gemeldet wird nur das Pflichtfeld ohne eigene Prüfung.
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      final anfangsstand = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Anfangsstand'),
      );
      expect(anfangsstand.validator!(''), isNull);
    });
  });
}
