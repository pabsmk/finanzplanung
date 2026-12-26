// Rückfragen mit Kästchen und mehreren Bändern.
import 'dart:async';

import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/rueckfrage.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _text = '„Umbuchung“ vom 02.11.2026 über 400,00 € wird gelöscht.';
const _kaestchentext = 'Gegenbuchung auf „Haushaltskonto“ vom 02.11.2026 mit löschen';
const _festgehalten = 'Das Jahr 2025 ist schon abgeschlossen.';
const _abgleich = 'Das Konto „Giro Alltag“ ist bis 31.10.2026 abgestimmt.';
const _gegenseite = 'Das Konto „Haushaltskonto“ ist bis 30.09.2026 abgestimmt.';
const _verlauf = 'Liest du einen Kontoauszug mit dieser Buchung noch einmal ein, erscheint sie '
    'wieder als neu.';

/// Öffnet eine Seite und darauf die Rückfrage aus [frage]; liefert die Antwort,
/// sobald sie da ist.
Future<Future<bool>> _zeige(
    WidgetTester tester, Future<bool> Function(BuildContext) frage) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Seite dahinter'))));
  final antwort = frage(tester.element(find.text('Seite dahinter')));
  await tester.pumpAndSettle();
  return antwort;
}

/// Der Inhalt der Rückfrage innerhalb der Textbreite.
Widget? _inhalt(WidgetTester tester) => tester
    .widget<ConstrainedBox>(find.byWidgetPredicate(
        (w) => w is ConstrainedBox && w.constraints.maxWidth == rueckfrageTextbreite))
    .child;

double _oben(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;
double _unten(WidgetTester tester, Finder f) => tester.getBottomLeft(f).dy;

Finder _band(String text) => find.widgetWithText(Hinweisband, text);

Future<void> _abbrechen(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextButton, 'Abbrechen'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Text, Kästchen und Bänder stehen untereinander mit 16, 16 und 8', (tester) async {
    final kaestchen = Rueckfragekaestchen(_kaestchentext);
    final antwort = await _zeige(
      tester,
      (c) => rueckfrage(
        c,
        titel: 'Buchung löschen?',
        text: _text,
        bestaetigen: 'Löschen',
        hinweis: _festgehalten,
        hinweisTyp: StatusTyp.warnung,
        hinweise: const [
          Rueckfragehinweis(StatusTyp.warnung, _abgleich),
          Rueckfragehinweis(StatusTyp.warnung, _gegenseite, nurMitKaestchen: true),
          Rueckfragehinweis(StatusTyp.info, _verlauf),
        ],
        kaestchen: kaestchen,
      ),
    );

    final kachel = find.byType(CheckboxListTile);
    expect(_oben(tester, kachel) - _unten(tester, find.text(_text)), 16);
    expect(_oben(tester, _band(_festgehalten)) - _unten(tester, kachel), 16);
    expect(_oben(tester, _band(_abgleich)) - _unten(tester, _band(_festgehalten)), 8);
    expect(_oben(tester, _band(_gegenseite)) - _unten(tester, _band(_abgleich)), 8);
    expect(_oben(tester, _band(_verlauf)) - _unten(tester, _band(_gegenseite)), 8);
    expect(tester.widget<Hinweisband>(_band(_festgehalten)).typ, StatusTyp.warnung);
    expect(tester.widget<Hinweisband>(_band(_verlauf)).typ, StatusTyp.info);

    final tile = tester.widget<CheckboxListTile>(kachel);
    expect(tile.value, isTrue);
    expect(tile.contentPadding, EdgeInsets.zero);
    expect(tile.dense, isTrue);
    expect(tile.controlAffinity, ListTileControlAffinity.leading);
    expect(find.text(_kaestchentext), findsOneWidget);

    // Abhaken nimmt das Band, das nur mit dem Kästchen gilt; Anhaken bringt es wieder.
    await tester.tap(kachel);
    await tester.pumpAndSettle();
    expect(kaestchen.wert, isFalse);
    expect(_band(_gegenseite), findsNothing);
    expect(_oben(tester, _band(_verlauf)) - _unten(tester, _band(_abgleich)), 8);
    await tester.tap(kachel);
    await tester.pumpAndSettle();
    expect(kaestchen.wert, isTrue);
    expect(_band(_gegenseite), findsOneWidget);

    await tester.tap(kachel);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(await antwort, isTrue);
    expect(kaestchen.wert, isFalse);
  });

  testWidgets('ohne die neuen Angaben ist der Inhalt ein einzelner Text wie bisher',
      (tester) async {
    await _zeige(tester, (c) => rueckfrage(c, titel: 'Wirklich?', text: _text, bestaetigen: 'Ja'));
    expect(_inhalt(tester), isA<Text>());
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    await _abbrechen(tester);

    // Mit einem Hinweis: Text, 16, Band – wie bisher.
    await _zeige(tester,
        (c) => loeschenBestaetigen(c, 'Buchung löschen?', _text, hinweis: _festgehalten));
    final inhalt = _inhalt(tester);
    expect(inhalt, isA<Column>());
    expect((inhalt! as Column).children.map((w) => w.runtimeType),
        [Text, SizedBox, Hinweisband]);
  });

  testWidgets('im kleinsten Fenster rollt eine lange Rückfrage, statt überzulaufen',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const lang = ' Diese Änderung verschiebt seinen Stand ab dem 15.08.2026 um 400,00 €; die '
        'Abgleiche danach weichen dann ab.';
    await _zeige(
      tester,
      (c) => loeschenBestaetigen(
        c,
        'Buchung löschen?',
        _text,
        hinweis: _festgehalten + lang,
        hinweisTyp: StatusTyp.warnung,
        hinweise: const [
          Rueckfragehinweis(StatusTyp.warnung, _abgleich + lang),
          Rueckfragehinweis(StatusTyp.warnung, _gegenseite + lang, nurMitKaestchen: true),
          Rueckfragehinweis(StatusTyp.info, _verlauf + lang),
        ],
        kaestchen: Rueckfragekaestchen(_kaestchentext),
      ),
    );
    expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable, isTrue);
    expect(_band(_verlauf + lang), findsOneWidget);
    await _abbrechen(tester);

    // Ohne die neuen Angaben bleibt der Dialog wie bisher.
    await _zeige(tester,
        (c) => loeschenBestaetigen(c, 'Buchung löschen?', _text, hinweis: _festgehalten));
    expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable, isFalse);
  });

  testWidgets('ohne Kästchen steht ein Band, das nur mit Kästchen gilt, nie', (tester) async {
    await _zeige(
      tester,
      (c) => rueckfrage(c,
          titel: 'Buchung löschen?',
          text: _text,
          bestaetigen: 'Löschen',
          hinweise: const [
            Rueckfragehinweis(StatusTyp.warnung, _gegenseite, nurMitKaestchen: true),
          ]),
    );
    expect(find.byType(Hinweisband), findsNothing);
    expect(_inhalt(tester), isA<Text>());
    await _abbrechen(tester);

    // Ohne Kästchen folgt das erste Band mit 16 direkt auf den Text.
    await _zeige(
      tester,
      (c) => rueckfrage(c,
          titel: 'Buchung löschen?',
          text: _text,
          bestaetigen: 'Löschen',
          hinweise: const [Rueckfragehinweis(StatusTyp.warnung, _abgleich)]),
    );
    expect(_oben(tester, _band(_abgleich)) - _unten(tester, find.text(_text)), 16);
  });

  testWidgets('loeschenBestaetigen reicht Bänder und Kästchen durch', (tester) async {
    final kaestchen = Rueckfragekaestchen(_kaestchentext, vorgabe: false);
    final antwort = await _zeige(
      tester,
      (c) => loeschenBestaetigen(
        c,
        'Buchung löschen?',
        _text,
        hinweise: const [Rueckfragehinweis(StatusTyp.info, _verlauf)],
        kaestchen: kaestchen,
      ),
    );
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
    expect(_band(_verlauf), findsOneWidget);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await _abbrechen(tester);
    expect(await antwort, isFalse);
    // Der Wert steht trotzdem; der Aufrufer liest ihn nur nach Bestätigen.
    expect(kaestchen.wert, isTrue);

    // Mit Kästchen und ohne Bänder endet der Inhalt nach dem Kästchen.
    unawaited(loeschenBestaetigen(
      tester.element(find.text('Seite dahinter')),
      'Buchung löschen?',
      _text,
      kaestchen: Rueckfragekaestchen(_kaestchentext),
    ));
    await tester.pumpAndSettle();
    final spalte = find.descendant(
        of: find.byType(StatefulBuilder), matching: find.byType(Column)).first;
    expect(tester.widget<Column>(spalte).children.last, isA<CheckboxListTile>());
  });

  group('Zwei Kästchen', () {
    const belegtext = 'Steuerbeleg vom 12.03.2027 über 480,00 € mit löschen';
    const belegBleibt = 'Der Steuerbeleg bleibt und zählt weiter.';
    const belegGeht = 'Der Steuerbeleg fehlt danach in der Schätzung.';
    Finder kachel(String text) => find.widgetWithText(CheckboxListTile, text);

    testWidgets('stehen mit 16, 8 und 16 untereinander und schalten unabhängig', (tester) async {
      final erstes = Rueckfragekaestchen(_kaestchentext);
      final zweites = Rueckfragekaestchen(belegtext, vorgabe: false);
      final antwort = await _zeige(
        tester,
        (c) => rueckfrage(
          c,
          titel: 'Buchung löschen?',
          text: _text,
          bestaetigen: 'Löschen',
          hinweise: [
            const Rueckfragehinweis(StatusTyp.warnung, _gegenseite, nurMitKaestchen: true),
            Rueckfragehinweis(StatusTyp.info, belegBleibt, nurOhne: zweites),
            Rueckfragehinweis(StatusTyp.info, belegGeht, nurMit: zweites),
          ],
          kaestchen: erstes,
          zweitesKaestchen: zweites,
        ),
      );

      final oben = kachel(_kaestchentext);
      final unten = kachel(belegtext);
      expect(_oben(tester, oben) - _unten(tester, find.text(_text)), 16);
      expect(_oben(tester, unten) - _unten(tester, oben), 8);
      expect(_oben(tester, _band(_gegenseite)) - _unten(tester, unten), 16);
      expect(_oben(tester, _band(belegBleibt)) - _unten(tester, _band(_gegenseite)), 8);
      expect(_band(belegGeht), findsNothing);
      expect([for (final k in [oben, unten]) tester.widget<CheckboxListTile>(k).value],
          [true, false]);

      // Das zweite lässt das erste und dessen Band stehen.
      await tester.tap(unten);
      await tester.pumpAndSettle();
      expect((erstes.wert, zweites.wert), (true, true));
      expect(_band(_gegenseite), findsOneWidget);
      expect(_band(belegBleibt), findsNothing);
      expect(_band(belegGeht), findsOneWidget);

      // Und umgekehrt.
      await tester.tap(oben);
      await tester.pumpAndSettle();
      expect((erstes.wert, zweites.wert), (false, true));
      expect(_band(_gegenseite), findsNothing);
      expect(_band(belegGeht), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
      await tester.pumpAndSettle();
      expect(await antwort, isTrue);
      expect((erstes.wert, zweites.wert), (false, true));
    });

    testWidgets('nurMit und nurOhne gelten auch für das erste', (tester) async {
      final erstes = Rueckfragekaestchen(_kaestchentext);
      await _zeige(
        tester,
        (c) => loeschenBestaetigen(
          c,
          'Buchung löschen?',
          _text,
          hinweise: [
            Rueckfragehinweis(StatusTyp.info, belegBleibt, nurMit: erstes),
            Rueckfragehinweis(StatusTyp.info, _verlauf, nurOhne: erstes),
          ],
          kaestchen: erstes,
          zweitesKaestchen: Rueckfragekaestchen(belegtext, vorgabe: false),
        ),
      );
      expect(_band(belegBleibt), findsOneWidget);
      expect(_band(_verlauf), findsNothing);
      await tester.tap(kachel(_kaestchentext));
      await tester.pumpAndSettle();
      expect(_band(belegBleibt), findsNothing);
      expect(_band(_verlauf), findsOneWidget);
      await _abbrechen(tester);
    });

    testWidgets('das zweite allein: 16 nach dem Text, und sein Band wechselt', (tester) async {
      final zweites = Rueckfragekaestchen(belegtext, vorgabe: false);
      await _zeige(
        tester,
        (c) => loeschenBestaetigen(
          c,
          'Buchung löschen?',
          _text,
          hinweise: [
            // Ohne erstes Kästchen steht dieses nie, auch nicht mit dem zweiten.
            const Rueckfragehinweis(StatusTyp.warnung, _gegenseite, nurMitKaestchen: true),
            Rueckfragehinweis(StatusTyp.info, belegBleibt, nurOhne: zweites),
          ],
          zweitesKaestchen: zweites,
        ),
      );
      expect(find.byType(CheckboxListTile), findsOneWidget);
      expect(_oben(tester, kachel(belegtext)) - _unten(tester, find.text(_text)), 16);
      expect(_oben(tester, _band(belegBleibt)) - _unten(tester, kachel(belegtext)), 16);

      await tester.tap(kachel(belegtext));
      await tester.pumpAndSettle();
      expect(zweites.wert, isTrue);
      expect(find.byType(Hinweisband), findsNothing);
      await tester.tap(kachel(belegtext));
      await tester.pumpAndSettle();
      expect(zweites.wert, isFalse);
      expect(_band(belegBleibt), findsOneWidget);
      await _abbrechen(tester);
    });

    testWidgets('das zweite allein: Im kleinen Fenster rollt die Rückfrage', (tester) async {
      tester.view.physicalSize = const Size(600, 260);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _zeige(
        tester,
        (c) => loeschenBestaetigen(
          c,
          'Buchung löschen?',
          '$_text $_verlauf $_verlauf $_verlauf',
          zweitesKaestchen: Rueckfragekaestchen(belegtext, vorgabe: false),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable, isTrue);
      await tester.ensureVisible(kachel(belegtext));
      await tester.pumpAndSettle();
      await tester.tap(kachel(belegtext));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(kachel(belegtext)).value, isTrue);
      await _abbrechen(tester);
    });
  });
}
