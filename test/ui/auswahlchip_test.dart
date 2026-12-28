import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _lang = 'Ferienwohnung Müritz mit Bootssteg und Gartenhaus';

Future<void> _zeige(
  WidgetTester tester,
  List<Widget> chips, {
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
        child: SizedBox(
          width: breite,
          child: Wrap(spacing: Mass.abstand8, runSpacing: Mass.abstand8, children: chips),
        ),
      ),
    ),
  ));
}

AuswahlChip _chip(
  String text, {
  bool ausgewaehlt = false,
  double? hoechstbreite,
  String? zusatz,
  VoidCallback? onTap,
}) =>
    AuswahlChip(
      text: text,
      ausgewaehlt: ausgewaehlt,
      onTap: onTap ?? () {},
      hoechstbreite: hoechstbreite,
      zusatz: zusatz,
    );

/// Der Chip, wie er ohne Höchstbreite und Zusatz schon immer aufgebaut ist –
/// zum Vergleich festgehalten, nicht aus dem Baustein abgeleitet.
class _Vergleichschip extends StatelessWidget {
  const _Vergleichschip({required this.text, required this.ausgewaehlt});

  final String text;
  final bool ausgewaehlt;

  @override
  Widget build(BuildContext context) {
    final form = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: ausgewaehlt ? BorderSide.none : const BorderSide(color: AppFarben.rahmenStark),
    );
    return Material(
      color: ausgewaehlt ? AppFarben.sekundaerContainer : Colors.transparent,
      shape: form,
      child: InkWell(
        onTap: () {},
        customBorder: form,
        child: SizedBox(
          height: 32,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              widthFactor: 1,
              child: Text(
                text,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color:
                          ausgewaehlt ? AppFarben.aufSekundaerContainer : AppFarben.textSekundaer,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Alle Widgets unter [ziel] in ihrer Reihenfolge, der Art nach.
List<Type> _aufbau(Finder ziel) => [
      for (final e
          in find.descendant(of: ziel, matching: find.byElementPredicate((_) => true)).evaluate())
        e.widget.runtimeType,
    ];

Color? _flaeche(WidgetTester tester, Finder ziel) => tester
    .widget<Material>(find.descendant(of: ziel, matching: find.byType(Material)))
    .color;

Future<void> _taste(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyEvent(taste);
  await tester.pumpAndSettle();
}

final _tooltip = find.byType(Tooltip);

/// Ein Test mit den Maßen von Windows: Knöpfe ohne den Rand, den Flutter ihnen
/// auf Geräten mit Berührung gibt.
void _test(String name, WidgetTesterCallback ablauf) => testWidgets(
      name,
      ablauf,
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

void main() {
  for (final schrift in [1.0, 1.25]) {
    _test('ohne neue Angaben bleibt jeder Chip, wie er war, Schrift $schrift', (tester) async {
      const beschriftungen = [
        'Alle',
        'Ganzes Jahr',
        'Nebenkosten',
        'Tilgungsverlauf',
        'Einnahmen & Ausgaben',
        'Eine sehr lange Beschriftung, die für sich allein mehr Platz braucht, als die Zeile hat, '
            'und deshalb umbricht statt mit Auslassungspunkten zu enden',
      ];
      for (final gewaehlt in [false, true]) {
        for (final text in beschriftungen) {
          await _zeige(
            tester,
            [
              _chip(text, ausgewaehlt: gewaehlt),
              _Vergleichschip(text: text, ausgewaehlt: gewaehlt),
            ],
            schrift: schrift,
          );
          final neu = find.byType(AuswahlChip);
          final alt = find.byType(_Vergleichschip);
          expect(tester.getSize(neu), tester.getSize(alt), reason: text);
          expect(_aufbau(neu), _aufbau(alt), reason: text);
          expect(_aufbau(neu).length, greaterThan(10));
          final texte = tester.widgetList<Text>(find.text(text)).toList();
          expect(texte, hasLength(2));
          expect(texte.first.style, texte.last.style);
          expect(texte.first.maxLines, isNull);
          expect(texte.first.overflow, isNull);
          expect(_flaeche(tester, neu), _flaeche(tester, alt));
        }
      }
      expect(_tooltip, findsNothing);
    });
  }

  _test('kurze Namen mit Höchstbreite sind so breit wie ohne', (tester) async {
    await _zeige(tester, [_chip('Wohnung'), _chip('Wohnung', hoechstbreite: 280)]);
    final chips = find.byType(AuswahlChip);
    expect(
      tester.getSize(chips.last).width,
      moreOrLessEquals(tester.getSize(chips.first).width, epsilon: 0.01),
    );
    expect(tester.getSize(chips.last).height, 32);
    expect(_tooltip, findsNothing);
  });

  _test('der Zusatz steht mit Mittelpunkt hinter dem Namen', (tester) async {
    await _zeige(tester, [
      _chip('Ferienhaus', hoechstbreite: 280, zusatz: '½'),
      _chip('Altbau', zusatz: 'beendet'),
    ]);
    expect(find.text('Ferienhaus'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(' · ½')).dx,
      tester.getTopRight(find.text('Ferienhaus')).dx,
    );
    expect(find.text(' · beendet'), findsOneWidget);
    expect(_tooltip, findsNothing);
  });

  for (final schrift in [1.0, 1.25]) {
    _test('ein langer Name endet mit „…“, der Zusatz bleibt, Schrift $schrift',
        (tester) async {
      await _zeige(
        tester,
        [
          _chip('Alle', ausgewaehlt: true, hoechstbreite: 280),
          _chip(_lang, hoechstbreite: 280, zusatz: '1/3'),
          _chip(_lang, hoechstbreite: 280, zusatz: 'beendet'),
          _chip(_lang, hoechstbreite: 280),
        ],
        schrift: schrift,
      );
      expect(tester.takeException(), isNull);
      final chips = find.byType(AuswahlChip);
      for (var i = 1; i < 4; i++) {
        final chip = tester.getRect(chips.at(i));
        expect(chip.width, lessThanOrEqualTo(280));
        expect(chip.width, greaterThan(250));
        expect(chip.height, 32);
        final name = tester.renderObject<RenderBox>(find.text(_lang).at(i - 1));
        expect(name.size.width, lessThan(name.getMaxIntrinsicWidth(double.infinity)));
      }
      for (final (i, zusatz) in [' · 1/3', ' · beendet'].indexed) {
        final box = tester.renderObject<RenderBox>(find.text(zusatz));
        expect(
          box.size.width,
          moreOrLessEquals(box.getMaxIntrinsicWidth(double.infinity), epsilon: 0.01),
        );
        // Rechts vom Zusatz nur der Rand, links davon gleich das „…“: Die Lücke,
        // die beim Kürzen frei wird, gehört nicht in den Chip.
        final chip = tester.getRect(chips.at(i + 1));
        expect(tester.getTopRight(find.text(zusatz)).dx, moreOrLessEquals(chip.right - 16));
        final name = tester.getRect(find.text(_lang).at(i));
        expect(tester.getTopLeft(find.text(zusatz)).dx, moreOrLessEquals(name.right));
        expect(chip.width, lessThan(279));
      }
      expect(
        [for (final t in tester.widgetList<Tooltip>(_tooltip)) t.message],
        ['$_lang · 1/3', '$_lang · beendet', _lang],
      );
    });
  }

  _test('die Höchstbreite gilt für den ganzen Chip, auf den Punkt genau', (tester) async {
    await _zeige(tester, [_chip('Wohnung Lindenstraße', zusatz: 'beendet')]);
    final breite = tester.getSize(find.byType(AuswahlChip)).width;
    Future<Finder> mit(double hoechstens) async {
      await _zeige(tester, [
        _chip('Wohnung Lindenstraße', zusatz: 'beendet', hoechstbreite: hoechstens),
      ]);
      return find.byType(AuswahlChip);
    }

    expect(tester.getSize(await mit(breite.ceilToDouble())).width, breite);
    expect(_tooltip, findsNothing);
    expect(tester.getSize(await mit(breite - 1)).width, lessThanOrEqualTo(breite - 1));
    expect(_tooltip, findsOneWidget);
  });

  _test('Maus: Klick auf Name und Zusatz wählt, Überfahren zeigt alles', (tester) async {
    var getippt = 0;
    await _zeige(tester, [
      _chip(_lang, hoechstbreite: 280, zusatz: '1/3', onTap: () => getippt++),
    ]);
    await tester.tap(find.text(_lang));
    await tester.tap(find.text(' · 1/3'));
    expect(getippt, 2);
    final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await maus.addPointer(location: const Offset(900, 600));
    addTearDown(maus.removePointer);
    await maus.moveTo(tester.getCenter(find.byType(AuswahlChip)));
    await tester.pumpAndSettle();
    expect(find.text('$_lang · 1/3'), findsOneWidget);
  });

  _test('Tastatur: Tab geht von Chip zu Chip, Eingabe- und Leertaste wählen',
      (tester) async {
    final getippt = <String>[];
    await _zeige(tester, [
      for (final name in ['Alle', _lang, 'Garten'])
        _chip(name, hoechstbreite: 280, zusatz: '½', onTap: () => getippt.add(name)),
    ]);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.space);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(getippt, ['Alle', _lang, 'Garten']);
  });

  _test('Vorlesehilfen lesen Name und Zusatz zusammen und einmal', (tester) async {
    final semantik = tester.ensureSemantics();
    await _zeige(tester, [_chip(_lang, hoechstbreite: 280, zusatz: '1/3')]);
    expect(
      tester.getSemantics(find.bySemanticsLabel('$_lang · 1/3')),
      isSemantics(label: '$_lang · 1/3', tooltip: '', hasTapAction: true),
    );
    semantik.dispose();
  });
}
