import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _text = 'Trag die Abrechnung deines Vermieters oder deiner Verwaltung oder deine eigenen '
    'Hauskosten ein.';

Future<void> _zeige(
  WidgetTester tester,
  Widget kind, {
  double breite = 788,
  double schrift = 1,
}) async {
  tester.view.physicalSize = const Size(1100, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
      child: app!,
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: breite, child: Center(heightFactor: 1, child: kind)),
      ),
    ),
  ));
}

Leerzustand _leer({
  VoidCallback? onAktion,
  String? zweiteAktion,
  VoidCallback? onZweiteAktion,
  String aktion = 'Neue Abrechnung',
}) =>
    Leerzustand(
      icon: Icons.receipt_long_outlined,
      titel: 'Noch keine Abrechnung',
      erklaerung: _text,
      aktion: aktion,
      onAktion: onAktion ?? () {},
      zweiteAktion: zweiteAktion,
      onZweiteAktion: onZweiteAktion,
    );

const _zweite = 'Übliche Kostenarten anlegen';

final _gefuellt = find.byWidgetPredicate((w) => w is FilledButton);
final _umriss = find.byType(OutlinedButton);

Future<void> _taste(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyEvent(taste);
  await tester.pumpAndSettle();
}

/// Ein Test mit den Maßen von Windows: Knöpfe ohne den Rand, den Flutter ihnen
/// auf Geräten mit Berührung gibt.
void _test(String name, WidgetTesterCallback ablauf) => testWidgets(
      name,
      ablauf,
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

void main() {
  _test('ohne zweite Aktion wie bisher: ein Knopf in der Mitte', (tester) async {
    var getippt = 0;
    await _zeige(tester, _leer(onAktion: () => getippt++));
    // 56 Rand oben und unten, Kreis 56, Titel 24, zwei Zeilen zu 20, Knopf 40, dreimal 12;
    // quer der 400 breite Text und zweimal 32.
    expect(tester.getSize(find.byType(Leerzustand)), const Size(464, 308));
    expect(_umriss, findsNothing);
    expect(find.byType(Wrap), findsNothing);
    // Der Knopf steht unmittelbar in der Spalte, das letzte ihrer sieben Teile.
    final spalte = tester.widget<Column>(
      find.descendant(of: find.byType(Leerzustand), matching: find.byType(Column)).first,
    );
    expect(spalte.children, hasLength(7));
    expect(spalte.children.last, isA<FilledButton>());
    final knopf = tester.getRect(_gefuellt);
    expect(knopf.height, 40);
    expect(knopf.center.dx, 394);
    expect(knopf.bottom, 308 - 56);
    expect(find.descendant(of: _gefuellt, matching: find.byIcon(Icons.add)), findsOneWidget);
    await tester.tap(_gefuellt);
    expect(getippt, 1);
  });

  _test('Beschriftung und Rückruf wirken nur zusammen', (tester) async {
    await _zeige(tester, _leer(zweiteAktion: _zweite));
    expect(_umriss, findsNothing);
    expect(find.text(_zweite), findsNothing);
    expect(tester.getSize(find.byType(Leerzustand)), const Size(464, 308));
    await _zeige(tester, _leer(onZweiteAktion: () {}));
    expect(_umriss, findsNothing);
    expect(tester.getSize(find.byType(Leerzustand)), const Size(464, 308));
  });

  _test('die zweite Aktion steht als Umrissknopf neben der ersten', (tester) async {
    final getippt = <String>[];
    await _zeige(
      tester,
      _leer(
        onAktion: () => getippt.add('erste'),
        zweiteAktion: _zweite,
        onZweiteAktion: () => getippt.add('zweite'),
      ),
    );
    final erster = tester.getRect(_gefuellt);
    final zweiter = tester.getRect(_umriss);
    // Gleich hoch wie mit einem Knopf; breiter nur, soweit die Knöpfe es brauchen.
    final karte = tester.getSize(find.byType(Leerzustand));
    expect(karte.height, 308);
    expect(karte.width, moreOrLessEquals(zweiter.right - erster.left + 64, epsilon: 0.01));
    expect(zweiter.left, moreOrLessEquals(erster.right + 8, epsilon: 0.01));
    expect(zweiter.top, erster.top);
    expect(zweiter.height, 40);
    expect((erster.left + zweiter.right) / 2, moreOrLessEquals(394, epsilon: 0.01));
    expect(find.descendant(of: _umriss, matching: find.byType(Icon)), findsNothing);
    await tester.tap(find.text(_zweite));
    await tester.tap(find.text('Neue Abrechnung'));
    expect(getippt, ['zweite', 'erste']);
  });

  _test('mit der Tastatur erst die erste, dann die zweite Aktion', (tester) async {
    final getippt = <String>[];
    await _zeige(
      tester,
      _leer(
        onAktion: () => getippt.add('erste'),
        zweiteAktion: _zweite,
        onZweiteAktion: () => getippt.add('zweite'),
      ),
    );
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.space);
    expect(getippt, ['erste', 'zweite']);
  });

  _test('ein Sperrgrund macht beide Knöpfe grau und steht als Tooltip daran', (tester) async {
    const grund = 'Die Wohnungen ließen sich nicht lesen.';
    var getippt = 0;
    await _zeige(
      tester,
      Leerzustand(
        icon: Icons.receipt_long_outlined,
        titel: 'Noch keine Abrechnung',
        erklaerung: _text,
        aktion: 'Neue Abrechnung',
        onAktion: () => getippt++,
        zweiteAktion: _zweite,
        onZweiteAktion: () => getippt++,
        sperrgrund: grund,
      ),
    );
    for (final knopf in [_gefuellt, _umriss]) {
      expect(tester.widget<ButtonStyleButton>(knopf).onPressed, isNull);
      expect(
        find.ancestor(
          of: knopf,
          matching: find.byWidgetPredicate((w) => w is Tooltip && w.message == grund),
        ),
        findsOneWidget,
      );
      await tester.tap(knopf, warnIfMissed: false);
    }
    expect(getippt, 0);
    expect(tester.getSize(find.byType(Leerzustand)).height, 308);
  });

  _test('bei 125 % Schrift läuft nichts über', (tester) async {
    await _zeige(tester, _leer(zweiteAktion: _zweite, onZweiteAktion: () {}), schrift: 1.25);
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(_umriss).dy, tester.getTopLeft(_gefuellt).dy);
  });

  _test('passen die Knöpfe nicht nebeneinander, stehen sie mittig untereinander',
      (tester) async {
    await _zeige(
      tester,
      _leer(
        aktion: 'Eine lange Beschriftung für die erste Aktion',
        zweiteAktion: 'Eine lange Beschriftung für die zweite Aktion',
        onZweiteAktion: () {},
      ),
      breite: 480,
      schrift: 1.25,
    );
    expect(tester.takeException(), isNull);
    final erster = tester.getRect(_gefuellt);
    final zweiter = tester.getRect(_umriss);
    expect(zweiter.top, erster.bottom + 8);
    expect(zweiter.center.dx, moreOrLessEquals(erster.center.dx, epsilon: 0.01));
  });
}
