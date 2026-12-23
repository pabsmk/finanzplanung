// Die Zeile einer Karte zum Anklicken: Linie unten, Überfahren grau, Fokus
// mit Rahmen in der Hauptfarbe, Eingabe- und Leertaste lösen aus.
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/fokuszeile.dart';
import 'package:finanzplanung/ui/widgets/ohne_tastenwiederholung.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Zwei Zeilen „Erste“ und „Zweite“ untereinander; gibt zurück, welche wie oft
/// ausgelöst wurde.
Future<List<String>> _zeige(WidgetTester tester, {double schrift = 1}) async {
  final ausgeloest = <String>[];
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    builder: (context, kind) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
      child: kind!,
    ),
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final name in ['Erste', 'Zweite'])
              Fokuszeile(onTap: () => ausgeloest.add(name), child: Text(name)),
          ],
        ),
      ),
    ),
  ));
  return ausgeloest;
}

/// Der Rahmen rundum, den der Fokus legt, oder `null`. Die Linie unter der
/// Zeile zählt nicht, sie hat keine Seiten.
Border? _rahmenVon(Widget w) => switch (w) {
      DecoratedBox(decoration: BoxDecoration(border: final Border rand))
          when rand.left.style != BorderStyle.none =>
        rand,
      _ => null,
    };

Finder _rahmenFinder(String name) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Fokuszeile)),
      matching: find.byWidgetPredicate((w) => _rahmenVon(w) != null),
    );

bool _umrandet(String name) => _rahmenFinder(name).evaluate().isNotEmpty;

Finder _zeile(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(Fokuszeile));

void main() {
  testWidgets('48 hoch, Linie unten, ein Klick löst aus', (tester) async {
    final ausgeloest = await _zeige(tester);

    expect(tester.getSize(_zeile('Erste')).height, Fokuszeile.hoehe);
    final linie = tester.widget<Container>(find.descendant(
      of: _zeile('Erste'),
      matching: find.byType(Container),
    ));
    final rand = (linie.decoration! as BoxDecoration).border! as Border;
    expect(rand.bottom.color, AppFarben.rahmenStandard);
    expect(rand.top, BorderSide.none);
    expect(_umrandet('Erste'), isFalse);

    await tester.tap(find.text('Zweite'));
    await tester.pumpAndSettle();
    expect(ausgeloest, ['Zweite']);
  });

  testWidgets('der Fokus umrandet die Zeile neben dem Text, Überfahren nicht', (tester) async {
    await _zeige(tester);
    final inkwell = tester.widget<InkWell>(
      find.descendant(of: _zeile('Erste'), matching: find.byType(InkWell)),
    );
    expect(inkwell.focusColor, Colors.transparent);
    expect(inkwell.hoverColor, isNull, reason: 'Überfahren hinterlegt wie im Thema');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_umrandet('Erste'), isTrue);
    expect(_umrandet('Zweite'), isFalse);
    final rahmen = _rahmenVon(tester.widget(_rahmenFinder('Erste')))!;
    for (final seite in [rahmen.top, rahmen.left, rahmen.right, rahmen.bottom]) {
      expect(seite.color, AppFarben.primaer);
      expect(seite.width, 2);
    }
    final form = tester.widget<DecoratedBox>(_rahmenFinder('Erste')).decoration as BoxDecoration;
    expect(form.borderRadius, BorderRadius.circular(4));
    // Seitlich 6 über die Zeile hinaus, oben und unten bündig.
    final zeile = tester.getRect(_zeile('Erste'));
    final rand = tester.getRect(_rahmenFinder('Erste'));
    expect(zeile.left - rand.left, Fokuszeile.fokusAbstand);
    expect(rand.right - zeile.right, Fokuszeile.fokusAbstand);
    expect(rand.top, zeile.top);

    // Die Maus über der anderen Zeile umrandet diese nicht.
    final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(maus.removePointer);
    await maus.addPointer(location: tester.getCenter(find.text('Zweite')));
    await tester.pumpAndSettle();
    expect(_umrandet('Zweite'), isFalse);
    expect(_umrandet('Erste'), isTrue);

    // Wandert der Fokus weiter, wandert der Rahmen mit.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_umrandet('Erste'), isFalse);
    expect(_umrandet('Zweite'), isTrue);
  });

  testWidgets('Eingabe- und Leertaste lösen die Zeile mit dem Fokus aus', (tester) async {
    final ausgeloest = await _zeige(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(ausgeloest, ['Erste', 'Zweite']);
  });

  for (final (name, taste) in [
    ('Eingabetaste', LogicalKeyboardKey.enter),
    ('Eingabetaste des Ziffernblocks', LogicalKeyboardKey.numpadEnter),
    ('Leertaste', LogicalKeyboardKey.space),
  ]) {
    testWidgets('eine gehaltene $name löst die Zeile nur einmal aus', (tester) async {
      final ausgeloest = await _zeige(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);

      await tester.sendKeyDownEvent(taste);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(taste);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(taste);
      expect(ausgeloest, ['Erste']);

      // Ein neuer Druck wirkt wieder.
      await tester.sendKeyEvent(taste);
      await tester.pumpAndSettle();
      expect(ausgeloest, ['Erste', 'Erste']);
    });
  }

  testWidgets('ein gehaltener Tabulator läuft von Zeile zu Zeile weiter', (tester) async {
    await _zeige(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_umrandet('Erste'), isTrue);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
    expect(_umrandet('Erste'), isFalse);
    expect(_umrandet('Zweite'), isTrue);
  });

  testWidgets('der Schutz vor der gehaltenen Taste ist kein eigener Halt für Tab', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            for (final name in ['Erster', 'Zweiter'])
              OhneTastenwiederholung(
                child: IconButton(
                  tooltip: name,
                  icon: const Icon(Icons.undo),
                  onPressed: () {},
                ),
              ),
          ],
        ),
      ),
    ));
    for (final name in ['Erster', 'Zweiter']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<IconButton>()
            ?.tooltip,
        name,
      );
    }
  });

  testWidgets('mit großer Schrift wächst die Zeile, statt abzuschneiden', (tester) async {
    await _zeige(tester, schrift: 4);

    expect(tester.takeException(), isNull);
    expect(tester.getSize(_zeile('Erste')).height, greaterThan(Fokuszeile.hoehe));
  });
}
