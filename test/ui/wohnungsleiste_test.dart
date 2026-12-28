// Die Auswahl der Wohnung in „Zähler & Nebenkosten“ und die leise Zeile bei nur
// einer Wohnung.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/wohnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungsleiste.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'wohnungsrahmen.dart';

const _lang = 'Ferienwohnung Müritz mit Bootssteg und Gartenhaus';
const _gestoert = 'Die Wohnungen ließen sich nicht lesen. (Exception: Datei ist gesperrt)';

void _test(String name, WidgetTesterCallback ablauf) => testWidgets(
      name,
      ablauf,
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Ein Knopf der Leiste; „Zähler“ & Co. darunter sind Knöpfe derselben Art.
Finder _knopf(String text) => find.descendant(
      of: find.byType(Wohnungsleiste),
      matching: find.byWidgetPredicate((w) => w is AuswahlChip && w.text == text),
    );

Finder _bereich(String text) =>
    find.byWidgetPredicate((w) => w is AuswahlChip && w.text == text);

String? _gewaehlt(WidgetTester tester) => tester
    .widgetList<AuswahlChip>(find.descendant(
      of: find.byType(Wohnungsleiste),
      matching: find.byType(AuswahlChip),
    ))
    .where((c) => c.ausgewaehlt)
    .map((c) => c.text)
    .singleOrNull;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)));

Future<AppDatenbank> _oeffne(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) daten, {
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(tester, vorbereiten: daten, ueberschreiben: ueberschreiben);
  _container(tester).read(ausgewaehltesModulProvider.notifier).waehle(Modul.zaehler);
  await tester.pumpAndSettle();
  return db;
}

/// Zwei Wohnungen mit je einem Zähler und ein Zähler ohne Wohnung.
Future<void> _zweiMitZaehlern(AppDatenbank db) async {
  final erste = await gemietete(db);
  final zweite = await ferienhaus(db);
  await zaehlerVon(db, erste, 'Strom daheim');
  await zaehlerVon(db, zweite, 'Strom am See');
  await zaehlerVon(db, null, 'Strom ohne Ort');
}

Future<String?> _gemerkt(WidgetTester tester, AppDatenbank db) =>
    tester.runAsync<String?>(() async {
      final zeile = await (db.select(db.einstellungen)
            ..where((e) => e.schluessel.equals(Einstellung.zaehlerObjekt.schluessel)))
          .getSingleOrNull();
      return zeile?.wert;
    });

final _nichtLesbar = wohnungenProvider
    .overrideWith((ref) => Stream.error(Exception('Datei ist gesperrt')));

void main() {
  group('Leiste', () {
    _test('bei einer Wohnung gibt es sie nicht, auch keinen Abstand und kein „Verwalten“',
        (tester) async {
      await _oeffne(tester, (db) async {
        final w = await gemietete(db);
        await zaehlerVon(db, w, 'Strom');
        await zaehlerVon(db, 77, 'Ohne Wohnung');
      });
      expect(find.byType(Wohnungsleiste), findsNothing);
      expect(find.textContaining('Verwalten'), findsNothing);
      // Unter dem Kopf folgen wie immer nach 24 die Kennzahlen.
      final kopf = tester.getRect(find.byType(Modulkopf)).bottom;
      final kennzahl = tester.getRect(
        find.ancestor(of: find.text('Abschläge im Jahr'), matching: find.byType(Card)).first,
      );
      expect(kennzahl.top, moreOrLessEquals(kopf + Mass.abstand24, epsilon: 4.1));
      expect(find.text('Strom'), findsWidgets);
      expect(find.text('Ohne Wohnung'), findsWidgets);
      await beendeApp(tester);
    });

    _test('ab zwei stehen „Alle“, die laufenden mit Anteil und „Verwalten …“ da',
        (tester) async {
      await _oeffne(tester, (db) async {
        await _zweiMitZaehlern(db);
        await weitere(db, 'Wohnung Lindenstraße',
            beendet: DateTime.utc(2026, 11, 30), position: 3);
      });
      expect(
        [
          for (final c in tester.widgetList<AuswahlChip>(find.descendant(
            of: find.byType(Wohnungsleiste),
            matching: find.byType(AuswahlChip),
          )))
            (c.text, c.zusatz),
        ],
        [('Alle', null), ('Wohnung', null), ('Ferienhaus', '½')],
      );
      expect(_gewaehlt(tester), 'Wohnung');
      final verwalten = tester.getRect(find.widgetWithText(TextButton, 'Verwalten …'));
      final alle = tester.getRect(_knopf('Alle'));
      expect((verwalten.top, verwalten.height), (alle.top, alle.height));
      expect(verwalten.right, tester.getRect(find.byType(Wohnungsleiste)).right);
      await beendeApp(tester);
    });

    _test('die Auswahl gilt in allen Bereichen; ohne Wohnung nur unter „Alle“', (tester) async {
      final db = await _oeffne(tester, _zweiMitZaehlern);
      expect(find.text('Strom daheim'), findsWidgets);
      expect(find.text('Strom am See'), findsNothing);
      expect(find.text('Strom ohne Ort'), findsNothing);

      await _tippe(tester, _knopf('Ferienhaus'));
      expect(await _gemerkt(tester, db), '2');
      for (final bereich in ['Preise', 'Ablesungen', 'Abrechnungen', 'Nebenkosten', 'Zähler']) {
        await _tippe(tester, _bereich(bereich));
        expect(_gewaehlt(tester), 'Ferienhaus', reason: bereich);
        expect(find.text('Strom daheim'), findsNothing, reason: bereich);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Strom am See'), findsWidgets);
      expect(find.text('1 Zähler'), findsOneWidget);

      await _tippe(tester, _knopf('Alle'));
      expect(await _gemerkt(tester, db), 'alle');
      for (final name in ['Strom daheim', 'Strom am See', 'Strom ohne Ort']) {
        expect(find.text(name), findsWidgets, reason: name);
      }
      expect(find.text('3 Zähler'), findsOneWidget);
      await beendeApp(tester);
    });

    _test('nach einem Neustart gilt die gemerkte Wohnung', (tester) async {
      await _oeffne(tester, (db) async {
        await _zweiMitZaehlern(db);
        await db.setzeEinstellung(Einstellung.zaehlerObjekt, '2');
      });
      expect(_gewaehlt(tester), 'Ferienhaus');
      expect(find.text('Strom am See'), findsWidgets);
      expect(find.text('Strom daheim'), findsNothing);
      await beendeApp(tester);
    });

    _test('ein Sprung wählt vor, ohne sich etwas zu merken', (tester) async {
      final db = await _oeffne(tester, (db) async {
        await _zweiMitZaehlern(db);
        await db.setzeEinstellung(Einstellung.zaehlerObjekt, '1');
      });
      final auswahl = _container(tester).read(ausgewaehltesModulProvider.notifier);
      for (final (objekt, name) in [(2, 'Ferienhaus'), (null, 'Alle'), (99, 'Alle')]) {
        auswahl.waehle(Modul.dashboard);
        await tester.pumpAndSettle();
        auswahl.oeffneNebenkosten(
          (nebenkosten: false, objektId: objekt, abrechnungId: null, zaehlerId: null),
        );
        await tester.pumpAndSettle();
        expect(_gewaehlt(tester), name, reason: '$objekt');
        expect(await _gemerkt(tester, db), '1', reason: '$objekt');
      }
      await beendeApp(tester);
    });

    _test('eine beendete steht nur da, solange sie vorübergehend gewählt ist', (tester) async {
      await _oeffne(tester, (db) async {
        await gemietete(db);
        await weitere(db, 'Wohnung Lindenstraße',
            einzug: DateTime.utc(2020), beendet: DateTime.utc(2026, 11, 30));
      });
      expect(_knopf('Wohnung Lindenstraße'), findsNothing);
      _container(tester).read(wohnungsspeicherProvider.notifier).zeige(2);
      await tester.pumpAndSettle();
      expect(tester.widget<AuswahlChip>(_knopf('Wohnung Lindenstraße')).zusatz, 'beendet');
      expect(_gewaehlt(tester), 'Wohnung Lindenstraße');
      await _tippe(tester, _knopf('Alle'));
      expect(_knopf('Wohnung Lindenstraße'), findsNothing);
      await beendeApp(tester);
    });

    _test('ein Klick auf die gewählte schreibt nichts; ein Schreibfehler wird gemeldet',
        (tester) async {
      final db = await _oeffne(tester, _zweiMitZaehlern);
      final vorher = await _gemerkt(tester, db);
      await _tippe(tester, _knopf('Wohnung'));
      expect(await _gemerkt(tester, db), vorher);
      await tester.runAsync(() async {
        for (final bei in ['INSERT', 'UPDATE']) {
          await db.customStatement('CREATE TRIGGER s$bei BEFORE $bei ON einstellungen '
              "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
        }
      });
      await _tippe(tester, _knopf('Ferienhaus'));
      expect(find.textContaining('Die Auswahl ließ sich nicht merken. ('), findsOneWidget);
      // Sie gilt trotzdem, bis die App schließt.
      expect(_gewaehlt(tester), 'Ferienhaus');
      expect(await _gemerkt(tester, db), vorher);
      await beendeApp(tester);
    });

    _test('ein Lesefehler sperrt nur, was eine Wohnung braucht', (tester) async {
      await _oeffne(tester, _zweiMitZaehlern, ueberschreiben: [_nichtLesbar]);
      expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).text, _gestoert);
      expect(find.textContaining('Verwalten'), findsNothing);
      // Alles bleibt ungefiltert zu sehen.
      for (final name in ['Strom daheim', 'Strom am See', 'Strom ohne Ort']) {
        expect(find.text(name), findsWidgets, reason: name);
      }

      FilledButton knopf(String text) =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, text).first);
      for (final (bereich, text) in [
        ('Zähler', 'Neuer Zähler'),
        ('Abrechnungen', 'Abrechnung festhalten'),
        ('Nebenkosten', 'Neue Abrechnung'),
      ]) {
        await _tippe(tester, _bereich(bereich));
        expect(knopf(text).onPressed, isNull, reason: text);
        expect(
          find.ancestor(
            of: find.widgetWithText(FilledButton, text).first,
            matching: tooltipMit(wohnungenUnlesbarText),
          ),
          findsOneWidget,
          reason: text,
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing, reason: text);
      }
      await _tippe(tester, _bereich('Ablesungen'));
      expect(knopf('Neue Ablesung').onPressed, isNotNull);
      expect(tooltipMit(wohnungenUnlesbarText), findsNothing);
      await beendeApp(tester);
    });

    _test('solange die Wohnungen laden, stehen keine fremden Zähler da', (tester) async {
      final strom = StreamController<Never>();
      final r = await starteWohnungsrahmen(tester, vorbereiten: _zweiMitZaehlern);
      addTearDown(() => unawaited(strom.close()));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          datenbankProvider.overrideWithValue(r.db),
          stichtagProvider.overrideWithValue(wohnungstag),
          wohnungenProvider.overrideWith((ref) => strom.stream),
        ],
        child: MaterialApp(
          theme: appThema(),
          home: const Scaffold(
            body: Column(children: [Wohnungszeile(), Expanded(child: ZaehlerScreen())]),
          ),
        ),
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Strom am See'), findsNothing);
      expect(find.byType(AuswahlChip), findsNothing);
      await beendeWohnungsrahmen(tester);
    });

    for (final (schrift, reihen) in [(1.0, 2), (1.25, 3)]) {
      _test('sechs lange Namen passen bei Schrift $schrift in 788', (tester) async {
        await starteWohnungsrahmen(
          tester,
          schrift: schrift,
          fenster: const Size(836, 400),
          kind: const Align(alignment: Alignment.topLeft, child: Wohnungsleiste()),
          vorbereiten: (db) async {
            await gemietete(db);
            await ferienhaus(db);
            await weitere(db, _lang, wohnform: 'Eigentumswohnung', quote: 1 / 3, position: 3);
            await weitere(db, 'Elternhaus am alten Garten',
                wohnform: 'Eigenheim', quote: 7 / 20, position: 4);
            await weitere(db, 'Stadtwohnung am Alten Markt', position: 5);
            await weitere(db, 'Garten', position: 6);
          },
        );
        expect(tester.takeException(), isNull);
        final knopf = tester.getRect(_knopf(_lang));
        expect(knopf.width, lessThanOrEqualTo(280));
        // Gekürzt ist nur der Name; der Tooltip nennt beides ganz.
        final anteil =
            find.descendant(of: _knopf(_lang), matching: find.textContaining('· 1/3'));
        expect(tester.getRect(anteil.last).right, lessThanOrEqualTo(knopf.right));
        expect(tooltipMit('$_lang · 1/3'), findsOneWidget);
        final hoehen = {
          for (final e in find.byType(AuswahlChip).evaluate())
            tester.getRect(find.byWidget(e.widget)).top,
        };
        expect(hoehen, hasLength(reihen));
        expect(
          tester.getRect(find.widgetWithText(TextButton, 'Verwalten …')).top,
          tester.getRect(_knopf('Alle')).top,
        );
        await beendeWohnungsrahmen(tester);
      });
    }

    _test('„Verwalten …“ öffnet die Liste', (tester) async {
      await _oeffne(tester, _zweiMitZaehlern);
      await _tippe(tester, find.text('Verwalten …'));
      expect(find.text('Wohnungen und Häuser'), findsOneWidget);
      await _tippe(tester, find.text('Schließen'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });
  });

  /// Schließt den Dialog, den [knopf] öffnet, mit einer gehaltenen Eingabetaste
  /// auf [schliesst] und prüft, dass sie ihn nicht wieder öffnet.
  Future<void> haltNach(Wohnungsrahmen r, String knopf, Finder schliesst) async {
    final tester = r.tester;
    Focus.of(tester.element(find.text(knopf))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await r.warte();
    expect(find.byType(Dialog), findsOneWidget);
    Focus.of(tester.element(schliesst)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await r.warte();
    expect(find.byType(Dialog), findsNothing);
    expect(Focus.of(tester.element(find.text(knopf))).hasPrimaryFocus, isTrue);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await r.warte();
      expect(find.byType(Dialog), findsNothing, reason: 'nach $i Wiederholungen');
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  }

  _test('eine gehaltene Eingabetaste öffnet „Verwalten …“ nicht noch einmal', (tester) async {
    final r = await starteWohnungsrahmen(
      tester,
      vorbereiten: ferienhaus,
      kind: const Align(alignment: Alignment.topLeft, child: Wohnungsleiste()),
    );
    await haltNach(r, 'Verwalten …', find.text('Schließen'));
    await beendeWohnungsrahmen(tester);
  });

  _test('eine gehaltene Eingabetaste öffnet „Ändern“ nicht noch einmal', (tester) async {
    final r = await starteWohnungsrahmen(
      tester,
      vorbereiten: gemietete,
      kind: const Align(alignment: Alignment.topLeft, child: Wohnungszeile()),
    );
    await haltNach(r, 'Ändern', find.text('Speichern'));
    await beendeWohnungsrahmen(tester);
  });

  group('Zeile', () {
    Future<Wohnungsrahmen> zeige(
      WidgetTester tester,
      Future<void> Function(AppDatenbank db) daten, {
      double breite = 1000,
      List<Override> ueberschreiben = const [],
    }) =>
        starteWohnungsrahmen(
          tester,
          vorbereiten: daten,
          ueberschreiben: ueberschreiben,
          kind: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: breite, child: const Wohnungszeile()),
          ),
        );

    Finder eintrag(String text) => find.widgetWithText(MenuItemButton, text);

    for (final (fall, daten, text, knopf) in [
      ('mit Angaben', gemietete, 'Wohnung · Gemietet · 78,5 m² · 2 Personen', 'Ändern'),
      ('ohne Angaben', (AppDatenbank db) async {}, 'Wohnung · ', 'Angaben ergänzen'),
      (
        'beendet',
        (AppDatenbank db) =>
            setzeErste(db, ObjekteCompanion(beendetAm: Value(DateTime.utc(2026, 11, 30)))),
        'Wohnung · beendet am 30.11.2026',
        'Ändern',
      ),
      (
        'ohne Wohnung',
        (AppDatenbank db) => db.delete(db.objekte).go(),
        'Noch keine Wohnung angelegt',
        'Anlegen',
      ),
    ]) {
      _test(fall, (tester) async {
        await zeige(tester, daten);
        expect(find.text(text), findsOneWidget);
        expect(tester.getSize(find.byType(Wohnungszeile)).height, 40);
        expect(find.byType(Wohnungsmenue), fall == 'ohne Wohnung' ? findsNothing : findsOneWidget);
        await _tippe(tester, find.widgetWithText(TextButton, knopf));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(
          find.text(fall == 'ohne Wohnung' ? 'Wohnung oder Haus anlegen' : 'Wohnung bearbeiten'),
          findsOneWidget,
        );
        await beendeWohnungsrahmen(tester);
      });
    }

    _test('das Menü einer laufenden führt zur zweiten und zum Beenden', (tester) async {
      final r = await zeige(tester, gemietete);
      await _tippe(tester, find.byType(IconButton));
      expect(find.byType(MenuItemButton), findsNWidgets(2));
      await _tippe(tester, eintrag('Beenden …'));
      await r.warte();
      expect(find.text('Wohnung beenden'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(tester, find.byType(IconButton));
      await _tippe(tester, eintrag('Weitere Wohnung oder Haus'));
      await r.warte();
      expect(find.text('Wohnung oder Haus anlegen'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('vor dem Einzug ist „Beenden …“ grau und nennt den Grund', (tester) async {
      await zeige(tester, (db) => gemietete(db, einzug: DateTime.utc(2027, 1, 15)));
      await _tippe(tester, find.byType(IconButton));
      expect(tester.widget<MenuItemButton>(eintrag('Beenden …')).onPressed, isNull);
      expect(
        find.ancestor(
          of: eintrag('Beenden …'),
          matching: tooltipMit('Der Einzug liegt noch in der Zukunft. Ändere ihn zuerst.'),
        ),
        findsOneWidget,
      );
      await beendeWohnungsrahmen(tester);
    });

    _test('eine beendete lässt sich wieder öffnen; ein Fehler wird gemeldet', (tester) async {
      final r = await zeige(
        tester,
        (db) => setzeErste(db, ObjekteCompanion(beendetAm: Value(DateTime.utc(2026, 11, 30)))),
      );
      await stoere(r);
      await _tippe(tester, find.byType(IconButton));
      await _tippe(tester, eintrag('Wieder öffnen'));
      await r.warte();
      expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
      await stoereNichtMehr(r);
      await _tippe(tester, find.byType(IconButton));
      await _tippe(tester, eintrag('Wieder öffnen'));
      await r.warte();
      expect((await r.alle()).single.istBeendet, isFalse);
      expect(find.text('Angaben ergänzen'), findsOneWidget);
      await beendeWohnungsrahmen(tester);
    });

    _test('zu lang wird sie gekürzt und steht ganz im Tooltip', (tester) async {
      await zeige(
        tester,
        (db) => setzeErste(
          db,
          const ObjekteCompanion(
            name: Value(_lang), wohnform: Value('Eigentumswohnung'), quote: Value(1 / 3), //
            wohnflaeche: Value(64), personen: Value(2),
          ),
        ),
        breite: 600,
      );
      expect(tester.takeException(), isNull);
      expect(
        tooltipMit('$_lang · Eigentumswohnung · 1/3 · 64 m² · 2 Personen'),
        findsOneWidget,
      );
      expect(tester.getRect(find.byType(Wohnungsmenue)).right, lessThanOrEqualTo(624));
      await beendeWohnungsrahmen(tester);
    });

    for (final (fall, fehler) in [('ab zwei Wohnungen', false), ('nach einem Lesefehler', true)]) {
      _test('$fall steht sie nicht da', (tester) async {
        await zeige(
          tester,
          fehler ? gemietete : ferienhaus,
          ueberschreiben: [if (fehler) _nichtLesbar],
        );
        expect(tester.getSize(find.byType(Wohnungszeile)).height, 0);
        await beendeWohnungsrahmen(tester);
      });
    }
  });
}
