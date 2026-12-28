import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/infozeichen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _kurz = 'So sähe das Ergebnis aus, wenn alle Kostenarten mitzählten.';
const _lang = 'Bis zu diesem Tag muss dir die Abrechnung nach dem Gesetz zugegangen sein. Ob sie '
    'rechtzeitig war, hängt vom tatsächlichen Zugang ab, nicht vom Datum im Briefkopf.';

/// Zwei Zeichen zwischen zwei Knöpfen – für die Reihenfolge der Tastatur.
Widget _seite() => Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(onPressed: () {}, child: const Text('davor')),
          const Infozeichen(_kurz),
          const SizedBox(width: 200),
          const Infozeichen(_lang),
          TextButton(onPressed: () {}, child: const Text('danach')),
        ],
      ),
    );

Future<void> _zeige(WidgetTester tester, {double schrift = 1, Widget? kind}) async {
  tester.view.physicalSize = const Size(1100, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
      child: app!,
    ),
    home: Scaffold(body: kind ?? _seite()),
  ));
}

final _erstes = find.byType(Infozeichen).first;
final _zweites = find.byType(Infozeichen).last;

/// Klickt wie eine echte Maus: hinfahren, drücken, loslassen.
Future<TestGesture> _maus(WidgetTester tester, Offset ort) async {
  final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await maus.addPointer(location: ort);
  addTearDown(maus.removePointer);
  await tester.pumpAndSettle();
  return maus;
}

Future<void> _klick(WidgetTester tester, TestGesture maus, [Finder? ziel]) async {
  await maus.down(tester.getCenter(ziel ?? _erstes));
  await tester.pump(const Duration(milliseconds: 90));
  await maus.up();
  await tester.pumpAndSettle();
}

Future<void> _taste(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyEvent(taste);
  await tester.pumpAndSettle();
}

/// Ob die Umrandung des Fokus um das Zeichen [ziel] steht.
bool _umrandet(WidgetTester tester, Finder ziel) =>
    tester
        .widget<Container>(find.descendant(of: ziel, matching: find.byType(Container)).first)
        .foregroundDecoration !=
    null;

/// Ein Test mit den Maßen von Windows: Knöpfe ohne den Rand, den Flutter ihnen
/// auf Geräten mit Berührung gibt.
void _test(String name, WidgetTesterCallback ablauf) => testWidgets(
      name,
      ablauf,
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

void main() {
  _test('ein Kreis mit „i“, 16 groß in dritter Textfarbe, Fläche 24', (tester) async {
    await _zeige(tester);
    final bild = find.descendant(of: _erstes, matching: find.byType(Icon));
    final icon = tester.widget<Icon>(bild);
    expect(icon.icon, Icons.info_outline);
    expect(icon.color, AppFarben.textTertiaer);
    expect(tester.getSize(bild), const Size(16, 16));
    expect(tester.getSize(_erstes), const Size(24, 24));
    expect(tester.getCenter(bild), tester.getCenter(_erstes));
    expect(find.text(_kurz), findsNothing);
    // Bis an den Rand der Fläche lässt es sich treffen, nicht nur auf dem Bild.
    await tester.tapAt(tester.getTopLeft(_erstes) + const Offset(1, 12));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsOneWidget);
  });

  _test('Überfahren zeigt den Text, Verlassen schließt ihn', (tester) async {
    await _zeige(tester);
    final maus = await _maus(tester, Offset.zero);
    expect(find.text(_kurz), findsNothing);
    await maus.moveTo(tester.getCenter(_erstes));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsOneWidget);
    await maus.moveTo(Offset.zero);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsNothing);
  });

  _test('ein Klick hält den Text offen, bis man woanders hinklickt', (tester) async {
    await _zeige(tester);
    final maus = await _maus(tester, tester.getCenter(_erstes));
    await _klick(tester, maus);
    expect(find.text(_kurz), findsOneWidget);
    // Noch ein Klick schließt ihn nicht.
    await _klick(tester, maus);
    expect(find.text(_kurz), findsOneWidget);
    // Auch nach langer Zeit und ohne die Maus darüber bleibt er stehen.
    await maus.moveTo(const Offset(10, 10));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsOneWidget);
    await maus.down(const Offset(10, 10));
    await maus.up();
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsNothing);
  });

  _test('ein angeklickter Text übersteht erneutes Überfahren', (tester) async {
    await _zeige(tester);
    final maus = await _maus(tester, tester.getCenter(_erstes));
    await _klick(tester, maus);
    Future<void> hinUndWeg() async {
      await maus.moveTo(const Offset(10, 10));
      await tester.pump(const Duration(seconds: 1));
      await maus.moveTo(tester.getCenter(_erstes));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(_kurz), findsOneWidget);
      await maus.moveTo(const Offset(10, 10));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }

    await hinUndWeg();
    await hinUndWeg();
    expect(find.text(_kurz), findsOneWidget);
    // Nach Escape gilt wieder das bloße Überfahren.
    await _taste(tester, LogicalKeyboardKey.escape);
    expect(find.text(_kurz), findsNothing);
    await hinUndWeg();
    expect(find.text(_kurz), findsNothing);
  });

  _test('Escape unter der Maus schließt, Wegfahren öffnet nicht wieder', (tester) async {
    await _zeige(tester);
    final maus = await _maus(tester, tester.getCenter(_erstes));
    await _klick(tester, maus);
    await _taste(tester, LogicalKeyboardKey.escape);
    expect(find.text(_kurz), findsNothing);
    await maus.moveTo(const Offset(10, 10));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsNothing);
  });

  _test('der Text des nächsten Zeichens löst den angeklickten ab', (tester) async {
    await _zeige(tester);
    final maus = await _maus(tester, tester.getCenter(_erstes));
    await _klick(tester, maus);
    await maus.moveTo(tester.getCenter(_zweites));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsNothing);
    expect(find.text(_lang), findsOneWidget);
    // Angeklickt bleibt der zweite stehen, obwohl das erste den Fokus verliert.
    await _klick(tester, maus, _zweites);
    await maus.moveTo(const Offset(10, 10));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(_lang), findsOneWidget);
  });

  _test('nach einem Klick geht Tab vom Zeichen weiter und schließt den Text', (tester) async {
    await _zeige(tester);
    final maus = await _maus(tester, tester.getCenter(_erstes));
    await _klick(tester, maus);
    await maus.moveTo(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsOneWidget);
    expect(_umrandet(tester, _erstes), isFalse, reason: 'Umrandet wird nur mit der Tastatur.');
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(find.text(_kurz), findsNothing);
    expect(_umrandet(tester, _zweites), isTrue);
  });

  _test('Rollen schließt den angeklickten Text', (tester) async {
    final rollt = ScrollController();
    addTearDown(rollt.dispose);
    await _zeige(
      tester,
      kind: ListView(
        controller: rollt,
        children: const [
          SizedBox(height: 300),
          Center(child: Infozeichen(_kurz)),
          SizedBox(height: 2000),
        ],
      ),
    );
    final maus = await _maus(tester, tester.getCenter(_erstes));
    await _klick(tester, maus);
    expect(find.text(_kurz), findsOneWidget);
    await maus.moveTo(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsOneWidget);
    await tester.sendEventToBinding(
      const PointerScrollEvent(position: Offset(10, 10), scrollDelta: Offset(0, 50)),
    );
    await tester.pumpAndSettle();
    expect(rollt.offset, 50);
    expect(find.text(_kurz), findsNothing);
    expect(tester.takeException(), isNull);
  });

  _test('es ist immer nur ein Text offen', (tester) async {
    await _zeige(tester);
    await tester.tap(_erstes);
    await tester.pumpAndSettle();
    await tester.tap(_zweites);
    await tester.pumpAndSettle();
    expect(find.text(_kurz), findsNothing);
    expect(find.text(_lang), findsOneWidget);
  });

  _test('Tab erreicht es, Eingabe- und Leertaste öffnen, Escape schließt', (tester) async {
    await _zeige(tester);
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(_umrandet(tester, _erstes), isFalse);
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(_umrandet(tester, _erstes), isTrue);
    expect(_umrandet(tester, _zweites), isFalse);
    expect(find.text(_kurz), findsNothing, reason: 'Der Fokus allein öffnet nichts.');
    for (final taste in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await _taste(tester, taste);
      expect(find.text(_kurz), findsOneWidget, reason: '$taste');
      await tester.pump(const Duration(seconds: 30));
      expect(find.text(_kurz), findsOneWidget, reason: '$taste');
      await _taste(tester, LogicalKeyboardKey.escape);
      expect(find.text(_kurz), findsNothing, reason: '$taste');
      expect(_umrandet(tester, _erstes), isTrue);
    }
  });

  _test('wer mit Tab weitergeht, schließt den Text', (tester) async {
    await _zeige(tester);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    await _taste(tester, LogicalKeyboardKey.tab);
    expect(find.text(_kurz), findsNothing);
    expect(_umrandet(tester, _erstes), isFalse);
    expect(_umrandet(tester, _zweites), isTrue);
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(find.text(_lang), findsOneWidget);
  });

  _test('im Dialog schließt Escape erst den Text, dann den Dialog', (tester) async {
    await _zeige(
      tester,
      kind: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const AlertDialog(title: Text('Dialog'), content: Infozeichen(_kurz)),
          ),
          child: const Text('öffnen'),
        ),
      ),
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(find.text(_kurz), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.escape);
    expect(find.text(_kurz), findsNothing);
    expect(find.text('Dialog'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.escape);
    expect(find.text('Dialog'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  _test('Vorlesehilfen bekommen den Text einmal, als Beschriftung', (tester) async {
    final semantik = tester.ensureSemantics();
    await _zeige(tester);
    expect(find.bySemanticsLabel(_kurz), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(_kurz)),
      isSemantics(
        label: _kurz,
        tooltip: '',
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    semantik.dispose();
  });

  for (final schrift in [1.0, 1.25]) {
    _test('ein langer Text bricht bei 360 um, Schrift $schrift', (tester) async {
      await _zeige(tester, schrift: schrift);
      await tester.tap(_zweites);
      await tester.pumpAndSettle();
      final rand = find.ancestor(of: find.text(_lang), matching: find.byType(DecoratedBox)).first;
      final groesse = tester.getSize(rand);
      expect(groesse.width, lessThanOrEqualTo(360));
      expect(groesse.width, greaterThan(300));
      final zeilen = schrift == 1 ? 3 : 4;
      expect(groesse.height, moreOrLessEquals(12 + zeilen * 16 * schrift, epsilon: 1));
      expect(tester.getTopLeft(rand).dy, greaterThan(tester.getBottomLeft(_zweites).dy));
      expect(tester.getSize(_zweites), const Size(24, 24));
      expect(tester.takeException(), isNull);
    });
  }

  _test('am Fensterrand rückt der Text ins Fenster', (tester) async {
    await _zeige(
      tester,
      kind: const Align(alignment: Alignment.bottomRight, child: Infozeichen(_lang)),
    );
    await tester.tap(_erstes);
    await tester.pumpAndSettle();
    final text = tester.getRect(find.text(_lang));
    expect(text.right, lessThanOrEqualTo(1100));
    expect(text.bottom, lessThanOrEqualTo(700));
  });
}
