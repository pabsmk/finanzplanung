import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/betragsfeld.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Der Text [text] innerhalb des Felds [bezeichnung] – etwa der Knopf
/// „pro Monat“, den derselbe Dialog mehrfach zeigt.
Finder _imFeld(String bezeichnung, String text) =>
    find.descendant(of: _feld(bezeichnung), matching: find.text(text));

Finder _knopfIm(Finder feld) => find.descendant(of: feld, matching: find.byType(TextButton));

InputDecoration _dekoration(WidgetTester tester, Finder feld) => tester
    .widget<InputDecorator>(find.descendant(of: feld, matching: find.byType(InputDecorator)))
    .decoration;

String _text(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

/// Platz, der im Feld [bezeichnung] neben seinem Text frei bleibt; unter 0
/// wäre der Text verdeckt oder verschoben.
double _luft(WidgetTester tester, String bezeichnung) {
  final eingabe = find.descendant(of: _feld(bezeichnung), matching: find.byType(EditableText));
  final e = tester.widget<EditableText>(eingabe);
  final maler = TextPainter(
    text: TextSpan(text: e.controller.text, style: e.style),
    textDirection: TextDirection.ltr,
  )..layout();
  final breite = maler.width;
  maler.dispose();
  return tester.getSize(eingabe).width - breite;
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _modul(WidgetTester tester, String modul, [String? bereich]) async {
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text(modul)),
  );
  if (bereich != null) await _tippe(tester, find.widgetWithText(AuswahlChip, bereich));
}

void main() {
  group('Controller', () {
    test('ohne Wert bleibt das Feld leer, auch nach einem Wechsel', () {
      final c = BetragController(gespeichert: Betragseinheit.monat, leerBeiNull: true);
      expect(c.text, '');
      expect(c.wert, isNull);
      expect(c.eingabe, Betragseinheit.monat);
      c.wechsle();
      expect(c.eingabe, Betragseinheit.jahr);
      expect(c.text, '');
      expect(c.wert, isNull);
    });

    test('1.000 pro Jahr ergibt ungerundet ein Zwölftel im Monat', () {
      final c = BetragController(gespeichert: Betragseinheit.monat)..wechsle();
      c.text = '1.000';
      expect(c.wert, 1000 / 12);
      expect(c.wert, closeTo(83.3333, 1e-4));
    });

    test('erneut geöffnet liefert das Feld den genauen Wert, auch hin und zurück', () {
      final c = BetragController(wert: 1000 / 12, gespeichert: Betragseinheit.monat);
      expect(c.text, '83,33');
      // Unverändert gespeichert bleibt es bei 83,333… und wird nicht 999,96 € im Jahr.
      expect(c.wert, 1000 / 12);
      c.wechsle();
      expect(c.eingabe, Betragseinheit.jahr);
      expect(c.text, '1.000,00');
      expect(c.wert, 1000 / 12);
      c.wechsle();
      expect(c.eingabe, Betragseinheit.monat);
      expect(c.text, '83,33');
      expect(c.wert, 1000 / 12);
    });

    test('0 erscheint nach Wunsch leer oder als „0,00“; die Anzeige folgt dem Format', () {
      final leer = BetragController(wert: 0, gespeichert: Betragseinheit.monat, leerBeiNull: true);
      expect(leer.text, '');
      expect(leer.wert, 0);
      leer.wechsle();
      expect(leer.text, '');
      expect(leer.wert, 0);
      final null0 = BetragController(wert: 0, gespeichert: Betragseinheit.monat);
      expect(null0.text, '0,00');
      expect(null0.wert, 0);
      final genau =
          BetragController(wert: 83.3333, gespeichert: Betragseinheit.monat, format: zahlGenau);
      expect(genau.text, '83,3333');
      genau.wechsle();
      expect(genau.text, '999,9996');
      expect(genau.wert, 83.3333);
    });

    test('ein geänderter Text gilt als neue Eingabe', () {
      final c = BetragController(wert: 1000 / 12, gespeichert: Betragseinheit.monat);
      c.text = '90';
      expect(c.wert, 90);
      c.text = '83,33';
      expect(c.wert, 1000 / 12);
    });

    test('unlesbarer Text ergibt keinen Wert; der Wechsel lässt ihn stehen', () {
      final c = BetragController(wert: 50, gespeichert: Betragseinheit.monat);
      c.text = 'abc';
      expect(c.wert, isNull);
      c.wechsle();
      expect(c.eingabe, Betragseinheit.jahr);
      expect(c.text, 'abc');
      expect(c.wert, isNull);
      // Der früher angezeigte Text gilt jetzt als Jahresbetrag.
      c.text = '50,00';
      expect(c.wert, closeTo(50 / 12, 1e-9));
    });

    test('gespeichert im Jahr: 50 pro Monat ergeben 600', () {
      final c = BetragController(wert: 420, gespeichert: Betragseinheit.jahr);
      expect(c.text, '420,00');
      c.wechsle();
      expect(c.eingabe, Betragseinheit.monat);
      expect(c.text, '35,00');
      expect(c.wert, 420);
      c.text = '50';
      expect(c.wert, closeTo(600, 1e-9));
    });

    test('jeder Wechsel meldet sich, auch wenn der Text gleich bleibt', () {
      final c = BetragController(gespeichert: Betragseinheit.monat);
      var meldungen = 0;
      c.addListener(() => meldungen++);
      c.wechsle();
      expect(meldungen, greaterThan(0));
    });
  });

  group('Feld', () {
    Future<GlobalKey<FormState>> zeige(
      WidgetTester tester,
      TextEditingController controller, {
      String? hilfe,
      bool leerErlaubt = false,
      bool begrenzt = false,
    }) async {
      final formular = GlobalKey<FormState>();
      await tester.pumpWidget(MaterialApp(
        theme: appThema(),
        home: Material(
          child: Form(
            key: formular,
            child: SizedBox(
              width: 400,
              child: Betragsfeld(
                controller: controller,
                bezeichnung: 'Bruttokaltmiete im Monat',
                hilfe: hilfe,
                leerErlaubt: leerErlaubt,
                begrenzt: begrenzt,
              ),
            ),
          ),
        ),
      ));
      return formular;
    }

    final feld = find.byType(Betragsfeld);

    testWidgets('trägt den Umschalter rechts im Feld; die Bezeichnung bleibt', (tester) async {
      final c = BetragController(wert: 850, gespeichert: Betragseinheit.monat);
      await zeige(tester, c, hilfe: 'ohne Heizung und Warmwasser');

      final knopf = _knopfIm(feld);
      expect(knopf, findsOneWidget);
      expect(find.descendant(of: knopf, matching: find.byIcon(Icons.swap_horiz)), findsOneWidget);
      expect(tester.widget<Icon>(find.byIcon(Icons.swap_horiz)).size, 18);
      expect(find.descendant(of: knopf, matching: find.text('pro Monat')), findsOneWidget);
      expect(_dekoration(tester, feld).suffixIcon, isA<TextButton>());
      expect(_dekoration(tester, feld).suffixText, '€');
      expect(_dekoration(tester, feld).helperText, 'ohne Heizung und Warmwasser');
      expect(_dekoration(tester, feld).floatingLabelBehavior, FloatingLabelBehavior.always);

      await tester.tap(knopf);
      await tester.pump();
      expect(find.descendant(of: knopf, matching: find.text('pro Jahr')), findsOneWidget);
      expect(c.eingabe, Betragseinheit.jahr);
      expect(c.text, '10.200,00');
      expect(_dekoration(tester, feld).labelText, 'Bruttokaltmiete im Monat');
      expect(_dekoration(tester, feld).suffixText, '€');
      expect(_dekoration(tester, feld).helperText, '= ${euro(850)} im Monat');
      expect(find.text('= ${euro(850)} im Monat'), findsOneWidget);
    });

    testWidgets('die Hilfe nennt den gespeicherten Wert und folgt jeder Eingabe', (tester) async {
      final c = BetragController(gespeichert: Betragseinheit.monat, leerBeiNull: true);
      await zeige(tester, c, hilfe: 'X', leerErlaubt: true);
      expect(_dekoration(tester, feld).helperText, 'X');

      await tester.tap(_knopfIm(feld));
      await tester.pump();
      expect(_dekoration(tester, feld).helperText, 'X');
      await tester.enterText(feld, '1.000');
      await tester.pump();
      expect(_dekoration(tester, feld).helperText, '= ${euro(1000 / 12)} im Monat');
      expect(find.text('= 83,33 € im Monat'), findsOneWidget);
      expect(c.wert, closeTo(1000 / 12, 1e-9));

      // Unlesbar oder leer: wieder die gewöhnliche Hilfe.
      await tester.enterText(feld, 'abc');
      await tester.pump();
      expect(_dekoration(tester, feld).helperText, 'X');
      await tester.enterText(feld, '');
      await tester.pump();
      expect(_dekoration(tester, feld).helperText, 'X');

      // Zurück in der gespeicherten Einheit: die gewöhnliche Hilfe.
      await tester.enterText(feld, '1.200');
      await tester.tap(_knopfIm(feld));
      await tester.pump();
      expect(c.text, '100,00');
      expect(_dekoration(tester, feld).helperText, 'X');
    });

    testWidgets('gespeichert im Jahr nennt die Hilfe den Jahresbetrag', (tester) async {
      final c = BetragController(wert: 420, gespeichert: Betragseinheit.jahr, leerBeiNull: true);
      await zeige(tester, c, hilfe: 'laut Grundsteuerbescheid', leerErlaubt: true);
      expect(find.descendant(of: feld, matching: find.text('pro Jahr')), findsOneWidget);
      await tester.tap(_knopfIm(feld));
      await tester.pump();
      expect(find.descendant(of: feld, matching: find.text('pro Monat')), findsOneWidget);
      expect(c.text, '35,00');
      expect(_dekoration(tester, feld).helperText, '= ${euro(420)} im Jahr');
      await tester.enterText(feld, '50');
      await tester.pump();
      expect(_dekoration(tester, feld).helperText, '= ${euro(600)} im Jahr');
    });

    for (final wert in [0.0, null]) {
      testWidgets('ein leeres Feld zeigt nach dem Wechsel die gewöhnliche Hilfe (Wert $wert)',
          (tester) async {
        final c =
            BetragController(wert: wert, gespeichert: Betragseinheit.monat, leerBeiNull: true);
        await zeige(tester, c, hilfe: 'X', leerErlaubt: true);
        await tester.tap(_knopfIm(feld));
        await tester.pump();
        expect(find.descendant(of: feld, matching: find.text('pro Jahr')), findsOneWidget);
        expect(c.text, '');
        expect(c.wert, wert);
        expect(Betragsfeld.wert(c), wert);
        expect(_dekoration(tester, feld).helperText, 'X');
        expect(find.textContaining('= '), findsNothing);
      });
    }

    testWidgets('ein leeres Feld zeigt seine Bezeichnung auch im schmalen Feld ganz',
        (tester) async {
      final c = BetragController(wert: 0, gespeichert: Betragseinheit.monat, leerBeiNull: true);
      await tester.pumpWidget(MaterialApp(
        theme: appThema(),
        home: Material(
          child: Center(
            // So breit wie ein halbes Feld im schmalen Dialog.
            child: SizedBox(
              width: 208,
              child: Betragsfeld(
                controller: c,
                bezeichnung: 'Vorauszahlung pro Monat',
                leerErlaubt: true,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(c.text, '');
      final bezeichnung = tester.renderObject<RenderParagraph>(
        find.descendant(of: feld, matching: find.text('Vorauszahlung pro Monat')),
      );
      expect(bezeichnung.didExceedMaxLines, isFalse);
    });

    testWidgets('geprüft wird der eingegebene Text', (tester) async {
      final c = BetragController(gespeichert: Betragseinheit.monat);
      final formular = await zeige(tester, c);
      await tester.tap(_knopfIm(feld));
      await tester.pump();

      Future<String?> fehler(String text) async {
        await tester.enterText(feld, text);
        formular.currentState!.validate();
        await tester.pump();
        return _dekoration(tester, feld).errorText;
      }

      expect(await fehler('-5'), 'Der Wert darf nicht negativ sein');
      expect(await fehler('abc'), 'Bitte eine Zahl angeben');
      expect(await fehler(''), 'Bitte eine Zahl angeben');
      expect(await fehler('1.200'), isNull);
      expect(Betragsfeld.wert(c), closeTo(100, 1e-9));
    });

    testWidgets('zu groß ist ein begrenzter Betrag in jeder Einheit, ein anderer nie',
        (tester) async {
      const zuGross = 'Die Zahl ist zu groß';
      Future<String?> fehler(BetragController c, String text, {bool begrenzt = true}) async {
        final formular = await zeige(tester, c, begrenzt: begrenzt);
        await tester.enterText(feld, text);
        formular.currentState!.validate();
        await tester.pump();
        return _dekoration(tester, feld).errorText;
      }

      BetragController im(Betragseinheit eingabe) {
        final c = BetragController(gespeichert: Betragseinheit.monat);
        if (c.eingabe != eingabe) c.wechsle();
        return c;
      }

      // Im Monat 100 Billionen sind im Jahr 1.200 Billionen.
      expect(await fehler(im(Betragseinheit.monat), '100.000.000.000.000'), zuGross);
      expect(await fehler(im(Betragseinheit.monat), '83.333.333.333.333'), isNull);
      expect(await fehler(im(Betragseinheit.jahr), '1.000.000.000.000.000'), zuGross);
      expect(await fehler(im(Betragseinheit.jahr), '999.999.999.999.999'), isNull);
      expect(await fehler(im(Betragseinheit.monat), '9' * 320), zuGross);
      expect(
        await fehler(im(Betragseinheit.monat), '100.000.000.000.000', begrenzt: false),
        isNull,
      );
    });

    testWidgets('ein leeres Feld ist mit „leer erlaubt“ gültig', (tester) async {
      final c = BetragController(gespeichert: Betragseinheit.monat, leerBeiNull: true);
      final formular = await zeige(tester, c, leerErlaubt: true);
      await tester.tap(_knopfIm(feld));
      await tester.pump();
      expect(formular.currentState!.validate(), isTrue);
    });

    testWidgets('ohne Umschalter liest das Feld nur den Text und zeigt keinen Knopf',
        (tester) async {
      final c = TextEditingController(text: '1.234,50');
      await zeige(tester, c, hilfe: 'X');
      expect(_knopfIm(feld), findsNothing);
      expect(_dekoration(tester, feld).suffixIcon, isNull);
      expect(_dekoration(tester, feld).floatingLabelBehavior, FloatingLabelBehavior.auto);
      expect(_dekoration(tester, feld).helperText, 'X');
      expect(Betragsfeld.wert(c), 1234.5);
      final umschaltbar = BetragController(wert: 1000 / 12, gespeichert: Betragseinheit.monat);
      expect(Betragsfeld.wert(umschaltbar), 1000 / 12);
    });

    testWidgets('der Umschalter ist mit der Tastatur erreichbar und auslösbar', (tester) async {
      final c = BetragController(wert: 850, gespeichert: Betragseinheit.monat);
      await zeige(tester, c);
      await tester.tap(find.byType(EditableText));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final knopfFokus = Focus.of(tester.element(find.text('pro Monat')));
      expect(knopfFokus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.descendant(of: feld, matching: find.text('pro Jahr')), findsOneWidget);
      expect(c.text, '10.200,00');
    });
  });

  group('Zuschüsse', () {
    testWidgets('Grundsteuer pro Monat eingegeben wird im Jahr gespeichert', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _modul(tester, 'Zuschüsse', 'Wohngeld');
      await _tippe(tester, find.text('Wohnung ändern'));

      for (final bezeichnung in [
        'Bruttokaltmiete im Monat',
        'Heiz- und Warmwasserkosten im Monat',
        'Zinsen Baufinanzierung im Monat',
        'Tilgung Baufinanzierung im Monat',
      ]) {
        expect(_imFeld(bezeichnung, 'pro Monat'), findsOneWidget, reason: bezeichnung);
        expect(
          _dekoration(tester, _feld(bezeichnung)).floatingLabelBehavior,
          FloatingLabelBehavior.always,
          reason: bezeichnung,
        );
      }
      for (final bezeichnung in [
        'Wohnfläche',
        'Verwaltungskosten im Monat',
        'Kalte Nebenkosten im Monat',
      ]) {
        expect(_knopfIm(_feld(bezeichnung)), findsNothing, reason: bezeichnung);
      }

      await _tippe(tester, _imFeld('Grundsteuer im Jahr', 'pro Jahr'));
      expect(_imFeld('Grundsteuer im Jahr', 'pro Monat'), findsOneWidget);
      expect(_dekoration(tester, _feld('Grundsteuer im Jahr')).labelText, 'Grundsteuer im Jahr');
      await tester.enterText(_feld('Grundsteuer im Jahr'), '50');
      await tester.pump();
      expect(_imFeld('Grundsteuer im Jahr', '= ${euro(600)} im Jahr'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      expect(_feld('Grundsteuer im Jahr'), findsNothing);

      final angaben = await tester.runAsync(() => db.select(db.zuschussangaben).getSingle());
      expect(angaben!.grundsteuer, closeTo(600, 1e-9));
      await beendeApp(tester);
    });

    testWidgets('im Haushalt tragen nur die sonstigen Einkünfte den Umschalter', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _modul(tester, 'Zuschüsse', 'Wohngeld');
      await _tippe(tester, find.text('Haushalt ändern'));

      final sonstige = find.byWidgetPredicate(
        (w) => w is TextFormField && w.controller is BetragController,
      );
      expect(sonstige, findsNWidgets(2));
      for (final bezeichnung in [
        'Sonstige Einkünfte Markus im Jahr',
        'Sonstige Einkünfte Petra im Jahr',
      ]) {
        expect(_imFeld(bezeichnung, 'pro Jahr'), findsOneWidget, reason: bezeichnung);
      }
      for (final bezeichnung in [
        'Gezahlter Unterhalt im Jahr',
        'Freibetrag Grundrentenzeiten im Jahr',
      ]) {
        expect(_knopfIm(_feld(bezeichnung)), findsNothing, reason: bezeichnung);
      }
      await beendeApp(tester);
    });
  });

  group('Rente', () {
    testWidgets('Wunscheinkommen pro Jahr wird als Monatswert gespeichert und bleibt genau',
        (tester) async {
      final db = await starteApp(tester);
      await _modul(tester, 'Rente', 'Versorgungslücke');
      await _tippe(tester, find.text('Person 1 ändern'));

      const bezeichnung = 'Wunscheinkommen im Alter';
      const hilfe = 'im Monat, etwa 70–80 % vom Netto';
      expect(_text(tester, bezeichnung), '');
      expect(_imFeld(bezeichnung, 'pro Monat'), findsOneWidget);
      expect(_dekoration(tester, _feld(bezeichnung)).helperText, hilfe);

      // Ein leeres Feld behält nach dem Wechsel seine Hilfe.
      await _tippe(tester, _imFeld(bezeichnung, 'pro Monat'));
      expect(_imFeld(bezeichnung, 'pro Jahr'), findsOneWidget);
      expect(_text(tester, bezeichnung), '');
      expect(_dekoration(tester, _feld(bezeichnung)).helperText, hilfe);
      expect(find.textContaining('= '), findsNothing);

      await tester.enterText(_feld(bezeichnung), '1.000');
      await tester.pump();
      expect(_imFeld(bezeichnung, '= ${euro(1000 / 12)} im Monat'), findsOneWidget);
      expect(find.text('= 83,33 € im Monat'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Versorgungslücke Person 1'), findsNothing);

      Future<double> gespeichert() async {
        final zeilen = await tester.runAsync(() => db.select(db.rentenangaben).get());
        return zeilen!.singleWhere((r) => r.person == steuerPerson1).wunscheinkommen;
      }

      final erst = await gespeichert();
      expect(erst, closeTo(1000 / 12, 1e-9));

      // Erneut geöffnet und unverändert gespeichert: derselbe genaue Wert.
      await _tippe(tester, find.text('Person 1 ändern'));
      expect(_text(tester, bezeichnung), '83,33');
      expect(_imFeld(bezeichnung, 'pro Monat'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      expect(await gespeichert(), equals(erst));
      await beendeApp(tester);
    });
  });

  group('Sparziel', () {
    testWidgets('die geplante Rate zeigt 0 als „0,00“ und prüft wie bisher', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _tippe(tester, find.text('Vermögen & Sparziele'));
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Sparziele'));
      await _tippe(tester, find.text('Neues Sparziel'));

      const bezeichnung = 'Geplante Rate';
      expect(_text(tester, bezeichnung), '0,00');
      expect(_imFeld(bezeichnung, 'pro Monat'), findsOneWidget);
      expect(_dekoration(tester, _feld(bezeichnung)).helperText, isNull);
      expect(_knopfIm(_feld('Zielbetrag')), findsNothing);
      expect(_knopfIm(_feld('Bereits gespart')), findsNothing);

      await tester.enterText(_feld(bezeichnung), '');
      await _tippe(tester, find.text('Speichern'));
      expect(_imFeld(bezeichnung, 'Betrag angeben, z. B. 1.250,00'), findsOneWidget);
      await tester.enterText(_feld(bezeichnung), '-1');
      await _tippe(tester, find.text('Speichern'));
      expect(_imFeld(bezeichnung, 'Betrag darf nicht negativ sein'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine Rate pro Jahr wird als Monatsrate gespeichert', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _tippe(tester, find.text('Vermögen & Sparziele'));
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Sparziele'));
      await _tippe(tester, find.text('Neues Sparziel'));

      const bezeichnung = 'Geplante Rate';
      await tester.enterText(_feld('Sparziel'), 'Fahrrad');
      await tester.enterText(_feld('Zielbetrag'), '1.200');
      await _tippe(tester, _imFeld(bezeichnung, 'pro Monat'));
      expect(_imFeld(bezeichnung, 'pro Jahr'), findsOneWidget);
      expect(_text(tester, bezeichnung), '0,00');
      await tester.enterText(_feld(bezeichnung), '1.250');
      await tester.pump();
      expect(_imFeld(bezeichnung, '= ${euro(1250 / 12)} im Monat'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      expect(_feld(bezeichnung), findsNothing);

      final ziele = await tester.runAsync(() => db.select(db.sparziele).get());
      expect(ziele!.singleWhere((z) => z.name == 'Fahrrad').geplanteRate, closeTo(1250 / 12, 1e-9));
      await beendeApp(tester);
    });

    testWidgets('der Jahresbetrag einer Monatsrate steht nach dem Wechsel ganz im Feld',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _tippe(tester, find.text('Vermögen & Sparziele'));
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Sparziele'));
      await _tippe(tester, find.text('Neues Sparziel'));

      const bezeichnung = 'Geplante Rate';
      await tester.enterText(_feld(bezeichnung), '12.500');
      await _tippe(tester, _imFeld(bezeichnung, 'pro Monat'));
      expect(_text(tester, bezeichnung), '150.000,00');
      expect(_luft(tester, bezeichnung), greaterThan(0));
      await beendeApp(tester);
    });
  });

  group('Nebenkosten', () {
    Future<void> eckdaten(WidgetTester tester, double vorauszahlung) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await db.update(db.nebenkosteneckdaten).write(
              NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(vorauszahlung)),
            );
      });
      await _tippe(tester, find.text('Zähler & Nebenkosten'));
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
      await _tippe(tester, find.text('Eckdaten ändern'));
    }

    const bezeichnung = 'Vorauszahlung pro Monat';

    testWidgets('0 bleibt leer; der Umschalter steht ohne Hilfe im Feld', (tester) async {
      await eckdaten(tester, 0);
      expect(_text(tester, bezeichnung), '');
      expect(_imFeld(bezeichnung, 'pro Monat'), findsOneWidget);
      expect(_dekoration(tester, _feld(bezeichnung)).helperText, isNull);
      // Die Bezeichnung steht über dem leeren Feld und wird nicht gekürzt.
      expect(
        _dekoration(tester, _feld(bezeichnung)).floatingLabelBehavior,
        FloatingLabelBehavior.always,
      );
      await _tippe(tester, _imFeld(bezeichnung, 'pro Monat'));
      expect(_imFeld(bezeichnung, 'pro Jahr'), findsOneWidget);
      expect(_text(tester, bezeichnung), '');
      expect(_dekoration(tester, _feld(bezeichnung)).helperText, isNull);
      await beendeApp(tester);
    });

    testWidgets('bis zu sechs Nachkommastellen; die Bezeichnung bleibt nach dem Wechsel',
        (tester) async {
      await eckdaten(tester, 83.3333);
      expect(_text(tester, bezeichnung), '83,3333');
      expect(_imFeld(bezeichnung, 'pro Monat'), findsOneWidget);
      expect(_dekoration(tester, _feld(bezeichnung)).helperText, isNull);
      await _tippe(tester, _imFeld(bezeichnung, 'pro Monat'));
      expect(_imFeld(bezeichnung, 'pro Jahr'), findsOneWidget);
      expect(_dekoration(tester, _feld(bezeichnung)).labelText, bezeichnung);
      expect(_text(tester, bezeichnung), '999,9996');
      expect(_imFeld(bezeichnung, '= ${euro(83.3333)} im Monat'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein langer Jahresbetrag steht nach dem Wechsel ganz im Feld', (tester) async {
      await eckdaten(tester, 150.123456);
      await _tippe(tester, _imFeld(bezeichnung, 'pro Monat'));
      expect(_text(tester, bezeichnung), '1.801,481472');
      expect(_luft(tester, bezeichnung), greaterThan(0));
      await beendeApp(tester);
    });
  });
}
