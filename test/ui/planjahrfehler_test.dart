// Ein Planjahr, das keine Zahl ist: Verträge, Kredite, Zähler und Zuschüsse zeigen einen Satz
// mit dem Weg in die Einstellungen statt einer Ausnahme oder eines Ladekreises,
// das Dashboard nennt denselben Satz in seinem Fehlerzustand.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_screen.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/widgets/planjahrfehler.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligung_dialog.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungskarte.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

const _satz20x6 = 'Das Planjahr „20x6“ in den Einstellungen ist nicht lesbar. Trag es unter '
    '„Einstellungen › Allgemein“ neu ein.';
const _satzLeer = 'Das Planjahr in den Einstellungen ist nicht lesbar. Trag es unter '
    '„Einstellungen › Allgemein“ neu ein.';

Future<AppDatenbank> _starte(WidgetTester tester, String planjahr) => starteApp(
      tester,
      vorbereiten: (db) => db.setzeEinstellung(Einstellung.planjahr, planjahr),
    );

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _modul(WidgetTester tester, String titel) => _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel)),
    );

Future<void> _strgN(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// Der Knopf mit [text] im Kopf der Seite; `null` heißt gesperrt.
VoidCallback? _knopf<T extends ButtonStyleButton>(WidgetTester tester, String text) =>
    tester.widget<T>(find.widgetWithText(T, text)).onPressed;

bool _chipGewaehlt(WidgetTester tester, String text) =>
    tester.widget<AuswahlChip>(find.widgetWithText(AuswahlChip, text)).ausgewaehlt;

void main() {
  for (final (modul, kopf, neu) in [
    ('Verträge', 'Verträge', 'Neuer Vertrag'),
    ('Kredite & Tilgungsplan', 'Kredite & Tilgungsplan', 'Neuer Kredit'),
  ]) {
    testWidgets('$modul: Satz, Kopf und gesperrte Knöpfe bei unlesbarem Planjahr',
        (tester) async {
      await _starte(tester, '20x6');
      await _modul(tester, modul);

      expect(find.byType(Planjahrfehler), findsOneWidget);
      expect(find.text(_satz20x6), findsOneWidget);
      // Der Titel steht im Kopf, die Seitenleiste nennt das Modul ein zweites Mal.
      expect(find.text(kopf), findsNWidgets(2));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(_knopf<OutlinedButton>(tester, 'Zahlung erfassen'), isNull);
      expect(_knopf<FilledButton>(tester, neu), isNull);
      expect(_knopf<OutlinedButton>(tester, 'Zu den Einstellungen'), isNotNull);
      expect(find.textContaining('konnten nicht geladen werden'), findsNothing);

      // Der Satz steht 24 unter dem Kopf, nicht mitten in der Fläche.
      final kopfUnten = tester.getBottomLeft(find.widgetWithText(FilledButton, neu)).dy;
      final satzOben = tester.getTopLeft(find.text(_satz20x6)).dy;
      expect(satzOben - kopfUnten, lessThan(60));

      await _strgN(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  testWidgets('Zähler & Nebenkosten: Satz, Kopf und gesperrter Knopf statt eines Ladekreises',
      (tester) async {
    for (final (planjahr, satz) in [('20x6', _satz20x6), ('', _satzLeer)]) {
      await _starte(tester, planjahr);
      await _modul(tester, 'Zähler & Nebenkosten');

      expect(find.byType(Planjahrfehler), findsOneWidget);
      expect(find.text(satz), findsOneWidget);
      expect(find.text('Zähler & Nebenkosten'), findsNWidgets(2));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(_knopf<FilledButton>(tester, 'Neuer Zähler'), isNull);
      await _strgN(tester);
      expect(find.byType(Dialog), findsNothing);

      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Zu den Einstellungen'));
      expect(find.byType(EinstellungenScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    }
  });

  testWidgets('im Bereich „Nebenkosten“ legt auch Strg+N keine Abrechnung an', (tester) async {
    final db = await _starte(tester, '2026');
    await _modul(tester, 'Zähler & Nebenkosten');
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
    await _strgN(tester);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '20x6'));
    await tester.pumpAndSettle();
    expect(find.text(_satz20x6), findsOneWidget);
    expect(_knopf<FilledButton>(tester, 'Neue Abrechnung'), isNull);
    await _strgN(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Zuschüsse: Satz und Kopf mit dem Weg in die Einstellungen', (tester) async {
    for (final (planjahr, satz) in [('20x6', _satz20x6), ('', _satzLeer)]) {
      await _starte(tester, planjahr);
      await _modul(tester, 'Zuschüsse');

      expect(find.byType(Planjahrfehler), findsOneWidget);
      expect(find.text(satz), findsOneWidget);
      expect(find.text('Zuschüsse'), findsNWidgets(2));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('konnten nicht geprüft werden'), findsNothing);

      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Zu den Einstellungen'));
      expect(find.byType(EinstellungenScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    }
  });

  testWidgets('Zuschüsse: Die bewilligten Leistungen stehen unter dem Satz und lassen sich '
      'ändern, löschen und eintragen', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.planjahr, '20x6');
      await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
            art: 'wohngeld',
            von: Value(DateTime.utc(2026, 12, 1)),
            bis: Value(DateTime.utc(2027, 11, 30)),
            betragMonat: const Value(180),
          ));
    });
    await _modul(tester, 'Zuschüsse');

    final karte = find.byType(Bewilligungskarte);
    expect(
      find.descendant(of: karte, matching: find.text('Wohngeld / Lastenzuschuss')),
      findsOneWidget,
    );
    expect(find.descendant(of: karte, matching: find.text('Läuft bis 30.11.2027')), findsOneWidget);
    expect(
      tester.getTopLeft(karte).dy,
      greaterThan(tester.getBottomLeft(find.byType(Planjahrfehler)).dy),
    );

    // Ist das Fenster niedrig, rollt die Seite.
    tester.view.physicalSize = const Size(1100, 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _tippe(tester, find.text('Bewilligung eintragen …'));
    final dialog = find.byType(BewilligungDialog);
    expect(dialog, findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    Future<List<(String, double?)>> gespeichert() async => [
          for (final z in (await tester.runAsync(() => db.select(db.bewilligungen).get()))!)
            (z.art, z.betragMonat),
        ];
    Finder feld(String text) => find.widgetWithText(TextFormField, text);

    await _tippe(tester, find.text('Bearbeiten …'));
    await tester.enterText(feld('Betrag im Monat'), '190');
    await _tippe(tester, find.text('Speichern'));
    expect(dialog, findsNothing);
    expect(await gespeichert(), [('wohngeld', 190.0)]);

    await _tippe(tester, find.byTooltip('Weitere Aktionen'));
    await _tippe(tester, find.text('Löschen …'));
    await _tippe(tester, find.text('Löschen'));
    expect(await gespeichert(), isEmpty);

    await _tippe(tester, find.text('Bewilligung eintragen …'));
    await _tippe(tester, find.descendant(
      of: dialog,
      matching: find.byType(DropdownButtonFormField<Bewilligungsart>),
    ));
    await _tippe(tester, find.text('Kinderzuschlag').last);
    await tester.enterText(feld('Beantragt am'), '05.11.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(dialog, findsNothing);
    expect(await gespeichert(), [('kinderzuschlag', null)]);
    expect(find.byType(Planjahrfehler), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('die Steuerparameter in den Einstellungen nennen den Satz statt eines Ladekreises',
      (tester) async {
    await _starte(tester, '20x6');
    await _modul(tester, 'Einstellungen');
    await tester.tap(find.widgetWithText(AuswahlChip, 'Steuerparameter'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Parameter konnten nicht geladen werden: $_satz20x6'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Zu den Einstellungen“ öffnet die Einstellungen im Bereich „Allgemein“',
      (tester) async {
    await _starte(tester, '20x6');
    // Zuvor stand ein anderer Bereich offen; die Einstellungen beginnen neu.
    await _modul(tester, 'Einstellungen');
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Auswahllisten'));
    expect(_chipGewaehlt(tester, 'Auswahllisten'), isTrue);

    for (final modul in ['Verträge', 'Kredite & Tilgungsplan']) {
      await _modul(tester, modul);
      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Zu den Einstellungen'));
      expect(find.byType(EinstellungenScreen), findsOneWidget, reason: modul);
      expect(find.byType(Planjahrfehler), findsNothing, reason: modul);
      expect(_chipGewaehlt(tester, 'Allgemein'), isTrue, reason: modul);
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Auswahllisten'));
    }
    await beendeApp(tester);
  });

  testWidgets('ein leerer Eintrag ergibt den Satz ohne Anführung', (tester) async {
    await _starte(tester, '  ');
    await _modul(tester, 'Verträge');
    expect(find.text(_satzLeer), findsOneWidget);
    await _modul(tester, 'Kredite & Tilgungsplan');
    expect(find.text(_satzLeer), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('das Dashboard nennt den Satz in seinem Fehlerzustand', (tester) async {
    await _starte(tester, '20x6');
    expect(
      find.text('Das Dashboard konnte nicht berechnet werden: $_satz20x6'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  test('der Satz nennt den gespeicherten Text, ohne Eintrag keinen', () {
    expect('${const PlanjahrUnlesbar('20x6')}', _satz20x6);
    expect('${const PlanjahrUnlesbar(null)}', _satzLeer);
    expect('${const PlanjahrUnlesbar('')}', _satzLeer);
  });

  group('die Übersichten', () {
    late AppDatenbank db;
    late ProviderContainer c;

    setUp(() {
      db = AppDatenbank(NativeDatabase.memory());
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    ProviderContainer container([List<Override> weitere = const []]) => c = ProviderContainer(
          overrides: [
            datenbankProvider.overrideWithValue(db),
            stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
            ...weitere,
          ],
        );

    /// Der erste Wert von [anbieter], der kein Laden mehr ist.
    Future<AsyncValue<T>> fertig<T>(ProviderListenable<AsyncValue<T>> anbieter) {
      final ergebnis = Completer<AsyncValue<T>>();
      final abo = c.listen<AsyncValue<T>>(anbieter, (_, neu) {
        if (!neu.isLoading && !ergebnis.isCompleted) ergebnis.complete(neu);
      }, fireImmediately: true);
      return ergebnis.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
    }

    test('ein unlesbares Planjahr ist ein Fehler, kein Laden', () async {
      await db.setzeEinstellung(Einstellung.planjahr, '20x6');
      container();

      final kredite = await fertig(kredituebersichtProvider);
      expect(kredite.error, isA<PlanjahrUnlesbar>());
      expect((kredite.error! as PlanjahrUnlesbar).wert, '20x6');
      final vertraege = await fertig(vertragsuebersichtProvider);
      expect(vertraege.error, isA<PlanjahrUnlesbar>());
      expect((vertraege.error! as PlanjahrUnlesbar).wert, '20x6');
      // Das Planjahr selbst bleibt, wie es war.
      expect(c.read(planjahrProvider), isNull);
    });

    test('die Kredite melden den Fehler der Einstellungen', () async {
      final kaputt = StateError('Einstellungen nicht lesbar');
      container([einstellungenProvider.overrideWith((ref) => Stream.error(kaputt))]);

      final kredite = await fertig(kredituebersichtProvider);
      expect(kredite.error, same(kaputt));
    });

    test('die Steuerparameter melden Planjahr und Einstellungen, die nicht lesbar sind', () async {
      await db.setzeEinstellung(Einstellung.planjahr, '20x6');
      final erster = container();
      final unlesbar = await fertig(parameteruebersichtProvider);
      expect(unlesbar.error, isA<PlanjahrUnlesbar>().having((f) => f.wert, 'wert', '20x6'));
      erster.dispose();

      final kaputt = StateError('Einstellungen nicht lesbar');
      container([einstellungenProvider.overrideWith((ref) => Stream.error(kaputt))]);
      expect((await fertig(parameteruebersichtProvider)).error, same(kaputt));
    });

    test('die Kredite warten nur, solange die Einstellungen laden', () async {
      final einstellungen = StreamController<Map<String, String>>.broadcast();
      addTearDown(() => unawaited(einstellungen.close()));
      container([einstellungenProvider.overrideWith((ref) => einstellungen.stream)]);

      final abo = c.listen(kredituebersichtProvider, (_, _) {}, fireImmediately: true);
      addTearDown(abo.close);
      await pumpEventQueue();
      expect(c.read(kredituebersichtProvider).isLoading, isTrue);

      einstellungen.add({Einstellung.planjahr.schluessel: 'zwanzig'});
      final kredite = await fertig(kredituebersichtProvider);
      expect(kredite.error, isA<PlanjahrUnlesbar>());
      expect((kredite.error! as PlanjahrUnlesbar).wert, 'zwanzig');
    });

    test('ein späterer Fehler der Einstellungen geht dem alten Wert vor', () async {
      final einstellungen = StreamController<Map<String, String>>.broadcast();
      addTearDown(() => unawaited(einstellungen.close()));
      container([einstellungenProvider.overrideWith((ref) => einstellungen.stream)]);
      final abo = c.listen(kredituebersichtProvider, (_, _) {}, fireImmediately: true);
      addTearDown(abo.close);
      await pumpEventQueue();

      einstellungen.add({Einstellung.planjahr.schluessel: 'zwanzig'});
      await fertig(kredituebersichtProvider);
      // Die Einstellungen behalten beim Fehler ihren alten Wert; gemeldet wird
      // trotzdem der Fehler, nicht das alte Planjahr.
      final kaputt = StateError('Einstellungen nicht lesbar');
      einstellungen.addError(kaputt);
      await pumpEventQueue();
      expect(c.read(einstellungenProvider).hasValue, isTrue);
      expect(c.read(kredituebersichtProvider).error, same(kaputt));
    });

    test('mit lesbarem Planjahr rechnen sie wie bisher', () async {
      container();
      expect((await fertig(parameteruebersichtProvider)).value, isNotEmpty);
      expect((await fertig(kredituebersichtProvider)).value, isEmpty);
      expect((await fertig(vertragsuebersichtProvider)).value, isEmpty);
    });
  });
}
