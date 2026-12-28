import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/angabenkarte.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/infozeichen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Breite einer von zwei Karten nebeneinander im großen und im kleinsten Fenster.
const _breit = 548.0;
const _schmal = 386.0;

Future<void> _zeige(
  WidgetTester tester,
  Widget karte, {
  double breite = _breit,
  double schrift = 1,
}) async {
  tester.view.physicalSize = const Size(1100, 1600);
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
        child: SizedBox(width: breite, child: karte),
      ),
    ),
  ));
}

/// Die ganze Zeile, zu der der Text [inhalt] gehört.
Rect _zeile(WidgetTester tester, String inhalt) => tester.getRect(
      find
          .ancestor(
            of: find.text(inhalt),
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.constraints == const BoxConstraints(minHeight: 40),
            ),
          )
          .first,
    );

TextStyle? _stil(WidgetTester tester, String inhalt) =>
    tester.widget<Text>(find.text(inhalt)).style;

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
  _test('Titel, Zeilen, kleine Zeilen: Aufbau und Maße', (tester) async {
    await _zeige(
      tester,
      const Angabenkarte(
        titel: 'Ergebnis',
        angaben: [
          Angabe('Laut Abrechnung', 'Nachzahlung 317,61 €', betont: true),
          Angabe('Rückstand', '100,00 €', klein: 'nicht im Ergebnis'),
          Angabe('Klage bis', 'Montag, 21.06.2027', klein: 'Erster Satz.\nZweiter Satz.'),
          Angabe('Personen', '2 von 19'),
        ],
      ),
    );
    expect(_stil(tester, 'Ergebnis')?.fontSize, 16);
    expect(_stil(tester, 'Laut Abrechnung')?.color, AppFarben.textSekundaer);
    expect(_stil(tester, 'Nachzahlung 317,61 €')?.fontSize, 16);
    expect(_stil(tester, '100,00 €')?.fontSize, 14);
    expect(_stil(tester, '100,00 €')?.color, AppFarben.textPrimaer);
    expect(_stil(tester, 'nicht im Ergebnis')?.fontSize, 12);
    expect(_stil(tester, 'nicht im Ergebnis')?.color, AppFarben.textSekundaer);

    final erste = _zeile(tester, 'Laut Abrechnung');
    final zweite = _zeile(tester, 'Rückstand');
    final dritte = _zeile(tester, 'Klage bis');
    final vierte = _zeile(tester, 'Personen');
    // Innenabstand 20, Kopf 40, dann 4 vor jeder Zeile.
    expect(erste, const Rect.fromLTWH(20, 64, _breit - 40, 40));
    expect(zweite.top, erste.bottom + 4);
    expect(zweite.height, 47);
    expect(dritte.height, 65);
    expect(vierte.height, 40);
    // Alles unter dem Wert endet mit ihm am rechten Rand.
    for (final inhalt in ['100,00 €', 'nicht im Ergebnis', 'Zweiter Satz.', '2 von 19']) {
      expect(tester.getTopRight(find.text(inhalt)).dx, _breit - 20, reason: inhalt);
    }
    expect(
      tester.getTopLeft(find.text('nicht im Ergebnis')).dy,
      tester.getBottomLeft(find.text('100,00 €')).dy + 2,
    );
    expect(find.byType(Infozeichen), findsNothing);
    expect(find.byType(StatusChip), findsNothing);
  });

  _test('der Kopf ist mit und ohne Knopf gleich hoch', (tester) async {
    const angaben = [Angabe('Stand', 'offen')];
    await _zeige(tester, const Angabenkarte(titel: 'Prüfung', angaben: angaben));
    final ohne = tester.getSize(find.byType(Angabenkarte));
    final titelOhne = tester.getCenter(find.text('Prüfung')).dy;
    var getippt = 0;
    await _zeige(
      tester,
      Angabenkarte(
        titel: 'Prüfung',
        kopfaktion: OutlinedButton(onPressed: () => getippt++, child: const Text('Ändern')),
        angaben: angaben,
      ),
    );
    expect(tester.getSize(find.byType(Angabenkarte)), ohne);
    expect(tester.getCenter(find.text('Prüfung')).dy, titelOhne);
    final knopf = tester.getRect(find.byType(OutlinedButton));
    expect(knopf.right, _breit - 20);
    expect(knopf.center.dy, titelOhne);
    await tester.tap(find.text('Ändern'));
    expect(getippt, 1);
  });

  for (final (titel, knopftext) in [
    ('Abrechnung & Eckdaten', 'Eckdaten ändern'),
    ('§ 35a', '§ 35a für 2027 festhalten'),
  ]) {
    _test('auch in der schmalen Karte steht „$knopftext“ neben dem Titel', (tester) async {
      await _zeige(
        tester,
        Angabenkarte(
          titel: titel,
          kopfaktion: OutlinedButton(onPressed: () {}, child: Text(knopftext)),
        ),
        breite: _schmal,
      );
      final knopf = tester.getRect(find.byType(OutlinedButton));
      expect(knopf.right, _schmal - 20);
      expect(knopf.center.dy, tester.getCenter(find.text(titel)).dy);
      expect(tester.getSize(find.byType(Angabenkarte)).height, 20 + 40 + 20);
    });
  }

  _test('ein Knopf, der nicht neben den Titel passt, steht darunter', (tester) async {
    await _zeige(
      tester,
      Angabenkarte(
        titel: 'Abrechnung & Eckdaten',
        kopfaktion: OutlinedButton(
          onPressed: () {},
          child: const Text('§ 35a für 2027 festhalten'),
        ),
      ),
      breite: _schmal,
      schrift: 1.25,
    );
    final titel = tester.getRect(find.text('Abrechnung & Eckdaten'));
    final knopf = tester.getRect(find.byType(OutlinedButton));
    expect(knopf.top, titel.bottom + 8);
    expect(knopf.left, 20);
    expect(tester.takeException(), isNull);
  });

  _test('das Infozeichen steht am Text, auch wenn er umbricht', (tester) async {
    const kurz = 'Muss zugehen bis';
    const lang = 'Rechnerische Ermäßigung, ohne Höchstbetrag';
    await _zeige(
      tester,
      const Angabenkarte(
        titel: 'Karte',
        angaben: [
          Angabe(kurz, '31.12.2026', info: 'Erklärung eins'),
          Angabe(lang, '2,34 € · über Vergleichswert', info: 'Erklärung zwei'),
        ],
      ),
      breite: _schmal,
    );
    for (final (i, bezeichnung) in [kurz, lang].indexed) {
      final text = tester.getRect(find.text(bezeichnung));
      final zeichen = tester.getRect(find.byType(Infozeichen).at(i));
      expect(zeichen.left, moreOrLessEquals(text.right, epsilon: 0.01));
      expect(zeichen.center.dy, moreOrLessEquals(text.center.dy, epsilon: 0.51));
    }
    expect(tester.getSize(find.text(kurz)).height, 20);
    expect(tester.getSize(find.text(lang)).height, greaterThanOrEqualTo(40));
    // Die Spalte ist breiter als der umbrochene Text: Das Zeichen klebt nicht am Wert.
    final wert = tester.getRect(find.text('2,34 € · über Vergleichswert'));
    expect(wert.left - tester.getRect(find.byType(Infozeichen).at(1)).right, greaterThan(12));

    await tester.tap(find.byType(Infozeichen).at(1));
    await tester.pumpAndSettle();
    expect(find.text('Erklärung zwei'), findsOneWidget);
    expect(find.text('Erklärung eins'), findsNothing);
  });

  _test('das Kennzeichen steht rechts vom Wert, bei Enge darunter', (tester) async {
    const karte = Angabenkarte(
      titel: 'Ergebnis',
      angaben: [
        Angabe(
          'Laut Abrechnung',
          'Nachzahlung 317,61 €',
          kennzeichen: (StatusTyp.neutral, 'zählt'),
          betont: true,
        ),
      ],
    );
    Rect wert() => tester.getRect(find.text('Nachzahlung 317,61 €'));
    Rect chip() => tester.getRect(find.byType(StatusChip));

    await _zeige(tester, karte);
    expect(chip().left, wert().right + 8);
    expect(chip().right, _breit - 20);
    expect(chip().center.dy, wert().center.dy);
    expect(_zeile(tester, 'Laut Abrechnung').height, 40);
    expect(tester.widget<StatusChip>(find.byType(StatusChip)).typ, StatusTyp.neutral);

    await _zeige(tester, karte, breite: _schmal);
    expect(chip().top, wert().bottom + 4);
    expect(chip().right, _schmal - 20);
    expect(wert().right, _schmal - 20);
    expect(_zeile(tester, 'Laut Abrechnung').height, 61);
  });

  _test('Texte, Bänder und Knöpfe stehen unter den Zeilen', (tester) async {
    final getippt = <String>[];
    Widget karte() => Angabenkarte(
          titel: 'Prüfung',
          angaben: const [Angabe('Stand', 'Noch nicht abgeschlossen')],
          fuss: const [
            Hinweisband(typ: StatusTyp.warnung, text: 'Ein Hinweis.'),
            Text('Ein Satz.'),
          ],
          aktionen: [
            for (final name in ['Einwendung festhalten …', 'Prüfung abschließen …'])
              OutlinedButton(onPressed: () => getippt.add(name), child: Text(name)),
          ],
        );
    await _zeige(tester, karte());
    final zeile = _zeile(tester, 'Stand');
    final band = tester.getRect(find.byType(Hinweisband));
    final satz = tester.getRect(find.text('Ein Satz.'));
    Rect knopf(int i) => tester.getRect(find.byType(OutlinedButton).at(i));
    expect(band.top, zeile.bottom + 8);
    expect((band.left, band.right), (20, _breit - 20));
    expect(satz.top, band.bottom + 8);
    expect(knopf(0).top, satz.bottom + 8);
    expect(knopf(0).left, 20);
    expect(knopf(1).left, knopf(0).right + 8);
    expect(knopf(1).top, knopf(0).top);
    expect(tester.getSize(find.byType(Angabenkarte)).height, knopf(0).bottom + 20);

    // Mit der Tastatur in der Reihenfolge, in der sie dastehen.
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(getippt, ['Einwendung festhalten …', 'Prüfung abschließen …']);

    await _zeige(tester, karte(), breite: _schmal);
    expect(knopf(1).left, 20);
    expect(knopf(1).top, knopf(0).bottom + 8);
  });

  _test('mit Tab vom Kopfknopf zum Infozeichen zum Knopf unten', (tester) async {
    final getippt = <String>[];
    await _zeige(
      tester,
      Angabenkarte(
        titel: 'Karte',
        kopfaktion: OutlinedButton(onPressed: () => getippt.add('oben'), child: const Text('A')),
        angaben: const [Angabe('Zeitraum', '–', info: 'Die Erklärung')],
        aktionen: [TextButton(onPressed: () => getippt.add('unten'), child: const Text('B'))],
      ),
    );
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(getippt, ['oben']);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.space);
    expect(find.text('Die Erklärung'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.escape);
    expect(find.text('Die Erklärung'), findsNothing);
    await _taste(tester, LogicalKeyboardKey.tab);
    await _taste(tester, LogicalKeyboardKey.enter);
    expect(getippt, ['oben', 'unten']);
  });

  for (final schrift in [1.0, 1.25]) {
    _test('kein Wort der Bezeichnung zerreißt, Schrift $schrift', (tester) async {
      const bezeichnung = 'Einwendungen beim Vermieter\u00A0bis';
      const klein = 'Rechnerisch ermittelt, ohne Gewähr.';
      await _zeige(
        tester,
        const Angabenkarte(
          titel: 'Karte',
          angaben: [Angabe(bezeichnung, '02.01.2030', klein: klein, info: 'Die Erklärung')],
        ),
        breite: _schmal,
        schrift: schrift,
      );
      final absatz = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(bezeichnung), matching: find.byType(RichText)),
      );
      final gezeigt = <String>[];
      for (var i = 0; i < bezeichnung.length;) {
        final oben = absatz.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dy;
        var ende = i + 1;
        while (ende < bezeichnung.length &&
            absatz.getOffsetForCaret(TextPosition(offset: ende), Rect.zero).dy == oben) {
          ende++;
        }
        gezeigt.add(bezeichnung.substring(i, ende));
        i = ende;
      }
      expect(gezeigt, ['Einwendungen ', 'beim ', 'Vermieter\u00A0bis']);
      // Bei gewöhnlicher Schrift bleibt es bei drei Fünfteln für den Wert:
      // Der kleine Satz passt genau in eine Zeile.
      if (schrift == 1) expect(tester.getSize(find.text(klein)).height, 16);
    });
  }

  _test('ein überlanges Wort lässt dem Wert zwei Fünftel', (tester) async {
    const wert = 'eine Notiz, die über mehrere Zeilen reicht und ganz zu lesen sein muss';
    await _zeige(
      tester,
      const Angabenkarte(
        titel: 'Karte',
        angaben: [Angabe('Donaudampfschifffahrtsgesellschaftskapitän', wert)],
      ),
      breite: _schmal,
    );
    final breite = tester.getSize(find.text(wert)).width;
    expect(breite, lessThanOrEqualTo((_schmal - 40) * 0.4 + 0.01));
    expect(breite, greaterThan(100));
    expect(tester.takeException(), isNull);
  });

  for (final schrift in [1.0, 1.25]) {
    for (final breite in [_breit, _schmal]) {
      _test('lange Texte brechen um, Breite $breite, Schrift $schrift', (tester) async {
        const wert = '02.01.2029 · am verschobenen Fristende – ungewiss';
        const angaben = [
          Angabe(
            'Einwendungen beim Vermieter bis',
            wert,
            klein: 'kann sich auf Dienstag, 02.01.2029 verschieben\n'
                'Rechnerisch ermittelt, ohne Gewähr.',
            info: 'Die Erklärung',
            kennzeichen: (StatusTyp.neutral, 'zählt vorläufig'),
            betont: true,
          ),
          Angabe(
            'Selbst getragen: Haushaltsnahe Dienstleistungen',
            'Hausreinigung: Rechnung angefordert, dazu eine Notiz, die über mehrere Zeilen '
                'reicht und ganz zu lesen sein muss',
            info: 'Noch eine Erklärung',
          ),
          Angabe('Zuführung zur Erhaltungsrücklage', 'noch nicht eingetragen', info: 'Drei'),
        ];
        await _zeige(
          tester,
          Angabenkarte(
            titel: 'Abrechnung & Eckdaten',
            kopfaktion: OutlinedButton(onPressed: () {}, child: const Text('Eckdaten ändern')),
            angaben: angaben,
          ),
          breite: breite,
          schrift: schrift,
        );
        expect(tester.takeException(), isNull);
        final innen = breite - 40;
        for (final angabe in angaben) {
          final text = tester.widget<Text>(find.text(angabe.wert));
          expect(text.maxLines, isNull);
          expect(text.overflow, isNull);
          final rect = tester.getRect(find.text(angabe.wert));
          expect(rect.width, lessThanOrEqualTo(innen * 0.6 + 0.01));
          expect(rect.right, lessThanOrEqualTo(breite - 20 + 0.01));
          final bezeichnung = tester.widget<Text>(find.text(angabe.bezeichnung));
          expect(bezeichnung.maxLines, isNull);
          expect(bezeichnung.overflow, isNull);
        }
        final hoehe = tester.getSize(find.text(angaben[1].wert)).height;
        expect(hoehe, greaterThanOrEqualTo(3 * 20 * schrift - 0.01));
      });
    }
  }
}
