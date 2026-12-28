import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'abrechnungen_daten.dart';
import 'kostenarten_daten.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';

void main() {
  group('scheitert das Schreiben', () {
    Future<void> sperre(WidgetTester tester, AppDatenbank db, String vorgang) => schreibe(
          tester,
          () => db.customStatement('CREATE TRIGGER stoerung BEFORE $vorgang ON '
              "nebenkostenpositionen BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
        );

    void erwarteFrei(WidgetTester tester) {
      for (final knopf in [
        find.widgetWithText(FilledButton, 'Speichern'),
        find.widgetWithText(TextButton, 'Abbrechen'),
        find.widgetWithText(TextButton, 'Löschen'),
      ]) {
        expect(tester.widget<ButtonStyleButton>(knopf).onPressed, isNotNull);
      }
    }

    Finder band() =>
        find.descendant(of: find.byType(Dialog), matching: find.byType(Hinweisband));

    testWidgets('beim Speichern bleiben Dialog und Eingaben, der zweite Versuch gelingt',
        (tester) async {
      final db = await starteMappe(tester);
      final vorher = await lesePositionen(tester, db);
      await tippe(tester, find.text('Schornsteinfeger'));
      const eingaben = {
        'Kostenart': 'Kaminkehrer',
        'Kosten Haus': '512,50',
        'Mein Anteil im Vorjahr': '61,20',
        'Arbeitskostenanteil': '80',
      };
      for (final MapEntry(key: feld, value: text) in eingaben.entries) {
        await tester.enterText(eingabefeld(feld), text);
      }
      await sperre(tester, db, 'UPDATE');
      // Im niedrigen Fenster läge das Band sonst unter dem Rand.
      tester.view.physicalSize = const Size(1100, 460);
      await tester.pumpAndSettle();
      await tester.showKeyboard(eingabefeld('Kostenart'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('Kostenart bearbeiten'), findsOneWidget);
      final gezeigt = tester.widget<Hinweisband>(band());
      expect(gezeigt.typ, StatusTyp.kritisch);
      expect(gezeigt.text, nichtGespeichertText);
      erwarteImBild(tester, band());
      expect(
        {
          for (final feld in eingaben.keys)
            feld: tester.widget<TextFormField>(eingabefeld(feld)).controller!.text,
        },
        eingaben,
      );
      erwarteFrei(tester);
      expect(await lesePositionen(tester, db), vorher);

      // Schon ein Versuch, der an der Prüfung hängen bleibt, nimmt die Meldung weg.
      await tester.enterText(eingabefeld('Kostenart'), '');
      await tester.pumpAndSettle();
      await tippe(tester, find.text('Speichern'));
      expect(band(), findsNothing);
      await tester.enterText(eingabefeld('Kostenart'), 'Kaminkehrer');
      await tester.pumpAndSettle();

      await heile(tester, db);
      await tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final danach = await lesePositionen(tester, db);
      expect(danach, hasLength(vorher.length));
      final neu = danach.singleWhere((p) => p.kostenart == 'Kaminkehrer');
      expect(
        (neu.betrkv, neu.kostenHaus, neu.vorjahrAnteil, neu.anteil35a),
        ('§ 2 Nr. 12', 512.5, 61.2, 0.8),
      );
      await beendeApp(tester);
    });

    testWidgets('beim Anlegen bleibt der Dialog offen und nichts entsteht', (tester) async {
      final db = await starteMappe(tester);
      final vorher = await lesePositionen(tester, db);
      await sperre(tester, db, 'INSERT');
      await tippe(tester, find.text('Neue Kostenart'));
      await tester.enterText(eingabefeld('Kostenart'), 'Aufzug');
      await tester.enterText(eingabefeld('Kosten Haus'), '800');
      await tippe(tester, find.text('Speichern'));
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neue Kostenart')),
        findsOneWidget,
      );
      expect(tester.widget<Hinweisband>(band()).text, nichtGespeichertText);
      expect(await lesePositionen(tester, db), vorher);

      await heile(tester, db);
      await tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(await lesePositionen(tester, db), hasLength(vorher.length + 1));
      await beendeApp(tester);
    });

    testWidgets('beim Löschen bleiben Dialog und Position, der zweite Versuch gelingt',
        (tester) async {
      final db = await starteMappe(tester);
      final vorher = await lesePositionen(tester, db);
      await tippe(tester, find.text('Schornsteinfeger'));
      await tester.enterText(eingabefeld('Kostenart'), 'geändert');
      await sperre(tester, db, 'DELETE');
      await tippe(tester, find.text('Löschen'));
      await tippe(tester, find.text('Löschen').last);

      expect(find.text('Kostenart bearbeiten'), findsOneWidget);
      final gezeigt = tester.widget<Hinweisband>(band());
      expect(gezeigt.typ, StatusTyp.kritisch);
      expect(
        gezeigt.text,
        allOf(startsWith('Das ließ sich nicht löschen. ('), contains('gestört'), endsWith(')')),
      );
      erwarteImBild(tester, band());
      expect(tester.widget<TextFormField>(eingabefeld('Kostenart')).controller!.text, 'geändert');
      erwarteFrei(tester);
      expect(await lesePositionen(tester, db), vorher);

      await heile(tester, db);
      await tippe(tester, find.text('Löschen'));
      await tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(
        await lesePositionen(tester, db),
        [for (final p in vorher) if (p.kostenart != 'Schornsteinfeger') p],
      );
      await beendeApp(tester);
    });
  });

  testWidgets('ist die Kostenart inzwischen gelöscht, sagt es das Band auf Deutsch',
      (tester) async {
    final db = await starteMappe(tester);
    await tippe(tester, find.text('Schornsteinfeger'));
    await schreibe(
      tester,
      () => (db.delete(db.nebenkostenpositionen)
            ..where((p) => p.kostenart.equals('Schornsteinfeger')))
          .go(),
    );
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Speichern'));
    expect(
      tester
          .widget<Hinweisband>(
            find.descendant(of: find.byType(Dialog), matching: find.byType(Hinweisband)),
          )
          .text,
      'Das ließ sich nicht speichern. (Diese Kostenart gibt es in der Abrechnung nicht mehr.)',
    );
    expect(await lesePositionen(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('was vor dem Wechsel des Schlüssels eingetippt war, wird nicht gespeichert',
      (tester) async {
    final db = await starteMappe(tester);
    Future<void> eigener() async {
      await _waehleWert(tester, 'Schlüssel', 'Eigener Schlüssel');
      await tester.enterText(eingabefeld('Dein Wert'), '-120');
      await tester.enterText(eingabefeld('Gesamt'), '9' * 19);
      await tester.enterText(eingabefeld('Einheit'), 'Plätze');
      await tippe(tester, find.text('Speichern'));
      expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
      expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
      await _waehleWert(tester, 'Schlüssel', 'Wohnfläche');
      await tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
    }

    await tippe(tester, find.text('Neue Kostenart'));
    await tester.enterText(eingabefeld('Kostenart'), 'Stellplatz');
    await tester.enterText(eingabefeld('Kosten Haus'), '100');
    await eigener();
    var p = await _position(tester, db, 'Stellplatz');
    expect(
      (p.schluessel, p.eigenerWert, p.gesamtwert, p.massEinheit),
      ('Wohnfläche', null, null, null),
    );

    // An einer vorhandenen bleibt stehen, was gespeichert war.
    await schreibe(
      tester,
      () => (db.update(db.nebenkostenpositionen)..where((x) => x.id.equals(p.id))).write(
        const NebenkostenpositionenCompanion(
          eigenerWert: Value(1),
          gesamtwert: Value(8),
          massEinheit: Value('Stellplätze'),
        ),
      ),
    );
    await tippe(tester, find.text('Stellplatz'));
    await eigener();
    p = await _position(tester, db, 'Stellplatz');
    expect((p.eigenerWert, p.gesamtwert, p.massEinheit), (1, 8, 'Stellplätze'));
    await beendeApp(tester);
  });

  testWidgets('die gehaltene Eingabetaste klappt die Liste der Arten nicht auf', (tester) async {
    await starteMappe(tester);
    final knopf = find.text('Neue Kostenart');
    await tester.ensureVisible(knopf);
    Focus.of(tester.element(knopf)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    final eintrag = find.text('Grundsteuer und andere öffentliche Lasten').hitTestable();
    final vorher = eintrag.evaluate().length;
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(eintrag, findsNWidgets(vorher));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    // Ein neuer Druck öffnet sie.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(eintrag, findsNWidgets(vorher + 1));
    await beendeApp(tester);
  });

  testWidgets(
    'Schalter und Kästchen beginnen an der Kante ihrer Spalte',
    (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 6, 1, 8), vorbereiten: ladeHausgeld);
      await oeffneNebenkosten(tester);
      await tippe(tester, find.text('Dachreparatur'));
      final links = tester.getRect(eingabefeld('Mein Anteil laut Abrechnung'));
      final rechts = tester.getRect(eingabefeld('Mein Anteil im Vorjahr'));
      const ruecklage = 'Aus der Rücklage bezahlt';
      const heizkosten = 'Gehört zu den Heizkosten';
      expect(tester.getRect(find.byType(Switch)).left, links.left);
      expect(tester.getRect(find.byType(Checkbox)).left, rechts.left);
      expect(tester.getRect(find.text(ruecklage)).left, links.left + 52 + 12);
      expect(tester.getRect(find.text(heizkosten)).left, rechts.left + 18 + 12);
      expect(tester.getSize(find.text('Zählt dann nicht zum Kostenanteil.')).height, 16);

      bool schalter() => tester.widget<Switch>(find.byType(Switch)).value;
      bool kaestchen() => tester.widget<Checkbox>(find.byType(Checkbox)).value!;
      expect((schalter(), kaestchen()), (true, false));
      // Der Klick gilt auf dem Text wie auf dem Zeichen; vorgelesen wird beides zusammen.
      for (final (text, stelle, wert) in [
        (ruecklage, find.byType(Switch), schalter),
        (heizkosten, find.byType(Checkbox), kaestchen),
      ]) {
        final vorher = wert();
        await tippe(tester, find.text(text));
        expect(wert(), !vorher);
        await tippe(tester, stelle);
        expect(wert(), vorher);
        expect(tester.getSemantics(stelle).label, startsWith(text));
      }
      // Mit Tab in der Reihenfolge, in der sie dastehen, jeder ein Halt.
      await tester.showKeyboard(eingabefeld('Mein Anteil im Vorjahr'));
      for (final erwartet in [(false, false), (false, true)]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect((schalter(), kaestchen()), erwartet);
      }
      await beendeApp(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('negative Zahlen nennen ihren Fehler ungekürzt', (tester) async {
    final db = await starteMappe(tester);
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Schornsteinfeger'));
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    const felder = ['Kosten Haus', 'Mein Anteil im Vorjahr', 'Arbeitskostenanteil'];
    for (final feld in felder) {
      await tester.enterText(eingabefeld(feld), '-5');
    }
    await tippe(tester, find.text('Speichern'));
    for (final feld in felder) {
      final fehler = find.descendant(
        of: eingabefeld(feld),
        matching: find.text('Der Wert darf nicht negativ sein'),
      );
      expect(tester.renderObject<RenderParagraph>(fehler).didExceedMaxLines, isFalse);
    }
    expect(await lesePositionen(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('ohne Kostenart rollt der Dialog zum Feld und speichert nichts', (tester) async {
    final db = await starteMappe(tester);
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Schornsteinfeger'));
    await tester.enterText(eingabefeld('Kostenart'), ' ');
    await tester.enterText(eingabefeld('Kosten Haus'), '');
    tester.view.physicalSize = const Size(1100, 460);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(tester.getRect(eingabefeld('Kostenart')).top, lessThan(sichtbarerTeil(tester).top));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Kostenart bearbeiten'), findsOneWidget);
    erwarteImBild(tester, eingabefeld('Kostenart'));
    erwarteImBild(tester, find.text('Pflichtfeld'));
    expect(await lesePositionen(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('zu große Kosten meldet ihr Feld, auch wenn § 35a festgehalten ist', (tester) async {
    final db = await starteMappe(tester);
    await halteFest(tester);
    const felder = ['Kosten Haus', 'Mein Anteil im Vorjahr'];
    await tippe(tester, find.text('Schornsteinfeger'));
    for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
      for (final feld in felder) {
        await tester.enterText(eingabefeld(feld), zahl);
      }
      await tippe(tester, find.text('Speichern'));
      expect(find.text('Kostenart bearbeiten'), findsOneWidget);
      expect(find.text('Die Zahl ist zu groß'), findsNWidgets(2));
    }
    for (final feld in felder) {
      await tester.enterText(eingabefeld(feld), '999.999.999.999.999');
    }
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Kostenart bearbeiten'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(
      [for (final p in await lesePositionen(tester, db)) p.kostenHaus],
      contains(999999999999999),
    );
    // Der Bereich zeichnet weiter und lässt sich bedienen.
    expect(find.text('Festhalten lösen'), findsOneWidget);
    expect(find.text('Schornsteinfeger'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein winziger Vorjahresanteil lässt die Position stehen und wieder öffnen',
      (tester) async {
    final db = await starteMappe(tester);
    for (final stellen in [306, 14]) {
      await tippe(tester, find.text('Schornsteinfeger'));
      await tester.enterText(eingabefeld('Mein Anteil im Vorjahr'), '0,${'0' * stellen}1');
      await tippe(tester, find.text('Speichern'));
      expect(find.text('Kostenart bearbeiten'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.textContaining('9223372036854775807'), findsNothing);
      expect(find.text('Schornsteinfeger'), findsOneWidget);
    }
    await tippe(tester, find.text('Schornsteinfeger'));
    await tester.enterText(eingabefeld('Mein Anteil im Vorjahr'), '10');
    await tippe(tester, find.text('Speichern'));
    expect(
      (await lesePositionen(tester, db))
          .singleWhere((p) => p.kostenart == 'Schornsteinfeger')
          .vorjahrAnteil,
      10,
    );
    await beendeApp(tester);
  });

  testWidgets('der Arbeitskostenanteil ist höchstens 100 %', (tester) async {
    final db = await starteMappe(tester);
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Schornsteinfeger'));
    for (final zahl in ['100,01', '101', '1${'0' * 15}']) {
      await tester.enterText(eingabefeld('Arbeitskostenanteil'), zahl);
      await tippe(tester, find.text('Speichern'));
      expect(find.text('Kostenart bearbeiten'), findsOneWidget, reason: zahl);
      expect(
        find.descendant(
          of: eingabefeld('Arbeitskostenanteil'),
          matching: find.text('Höchstens 100'),
        ),
        findsOneWidget,
        reason: zahl,
      );
    }
    expect(await lesePositionen(tester, db), vorher);
    await tester.enterText(eingabefeld('Arbeitskostenanteil'), '100');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Kostenart bearbeiten'), findsNothing);
    await beendeApp(tester);
  });

  group('Art der Kosten', () {
    testWidgets('setzt Name, Fundstelle und § 35a, aber nie einen Arbeitskostenanteil',
        (tester) async {
      final db = await starteMappe(tester);
      await tippe(tester, find.text('Neue Kostenart'));
      await _waehleWert(tester, 'Art der Kosten', 'Schornsteinreinigung');
      expect(_inhalt(tester, 'Kostenart'), 'Schornsteinreinigung');
      expect(find.text('Handwerker').hitTestable(), findsOneWidget);
      expect(_inhalt(tester, 'Arbeitskostenanteil'), '');
      expect(find.text('Arbeitskosten laut Abrechnung eintragen'), findsOneWidget);
      expect(
        find.text('Fehlt der Arbeitskostenanteil in der Abrechnung, kann die App ihn nicht '
            'schätzen.'),
        findsOneWidget,
      );
      await tester.enterText(eingabefeld('Kosten Haus'), '320');
      await tippe(tester, find.text('Speichern'));
      final p = (await lesePositionen(tester, db)).last;
      expect(
        (p.kostenart, p.katalog, p.betrkv, p.art35a, p.anteil35a, p.umlagefaehig),
        ('Schornsteinreinigung', 'nr12', '§ 2 Nr. 12', 'Handwerker', 0, true),
      );
      await beendeApp(tester);
    });

    testWidgets('ersetzt nur einen Namen, den sie selbst gesetzt hat', (tester) async {
      await starteMappe(tester);
      await tippe(tester, find.text('Neue Kostenart'));
      await _waehleWert(tester, 'Art der Kosten', 'Gartenpflege');
      await _waehleWert(tester, 'Art der Kosten', 'Hauswart');
      expect(_inhalt(tester, 'Kostenart'), 'Hauswart');
      await tester.enterText(eingabefeld('Kostenart'), 'Hausmeister und Winterdienst');
      await _waehleWert(tester, 'Art der Kosten', 'Gartenpflege');
      expect(_inhalt(tester, 'Kostenart'), 'Hausmeister und Winterdienst');
      await beendeApp(tester);
    });

    testWidgets('„Sonstige Betriebskosten“ verlangt die genaue Bezeichnung', (tester) async {
      final db = await starteMappe(tester);
      final vorher = await lesePositionen(tester, db);
      await tippe(tester, find.text('Neue Kostenart'));
      await _waehleWert(tester, 'Art der Kosten', 'Sonstige Betriebskosten');
      await tester.enterText(eingabefeld('Kosten Haus'), '100');
      await tippe(tester, find.text('Speichern'));
      expect(
        find.descendant(
          of: eingabefeld('Genaue Bezeichnung'),
          matching: find.text('Pflichtfeld'),
        ),
        findsOneWidget,
      );
      expect(await lesePositionen(tester, db), vorher);
      await beendeApp(tester);
    });

    testWidgets('„Verwaltung“ zählt bei der Miete neu nicht mit', (tester) async {
      final db = await starteMappe(tester);
      await tippe(tester, find.text('Neue Kostenart'));
      for (final art in ['Instandhaltung', 'Verwaltung']) {
        await _waehleWert(tester, 'Art der Kosten', art);
        expect(find.text('Steht nicht im Katalog.'), findsOneWidget, reason: art);
      }
      expect(find.text('Nein').hitTestable(), findsOneWidget);
      expect(find.text('Zählt nicht zum nachgerechneten Ergebnis.'), findsOneWidget);
      await tester.enterText(eingabefeld('Kosten Haus'), '100');
      await tippe(tester, find.text('Speichern'));
      expect((await lesePositionen(tester, db)).last.umlagefaehig, isFalse);

      // An einer vorhandenen Kostenart ändert die Zuordnung daran nichts.
      final vorher = await _position(tester, db, 'Schornsteinfeger');
      await tippe(tester, find.text('Schornsteinfeger'));
      await _waehleWert(tester, 'Art der Kosten', 'Verwaltung');
      await tippe(tester, find.text('Speichern'));
      final p = await _position(tester, db, 'Schornsteinfeger');
      expect((p.katalog, p.betrkv, p.heizkosten), ('verwaltung', '', vorher.heizkosten));
      expect(
        (p.umlagefaehig, p.schluessel, p.art35a, p.anteil35a),
        (true, vorher.schluessel, vorher.art35a, vorher.anteil35a),
      );
      await beendeApp(tester);
    });

    for (final (von, bis, mitzaehlen) in [
      (tag(2024, 1, 1), tag(2024, 6, 30), 'Ja'),
      (tag(2024, 7, 1), tag(2025, 6, 30), 'Nein'),
    ]) {
      testWidgets('der Kabelanschluss ab ${datumText(von)} steht auf „$mitzaehlen“',
          (tester) async {
        await starteMappe(
          tester,
          eckdaten: NebenkosteneckdatenCompanion(von: Value(von), bis: Value(bis)),
        );
        await tippe(tester, find.text('Neue Kostenart'));
        await _waehleWert(tester, 'Art der Kosten', 'Grundgebühr Kabelanschluss');
        expect(find.text(mitzaehlen).hitTestable(), findsOneWidget);
        await beendeApp(tester);
      });
    }
  });

  group('Rechenzeile', () {
    Future<void> neue(WidgetTester tester, String schluessel, String kosten) async {
      await tippe(tester, find.text('Neue Kostenart'));
      await _waehleWert(tester, 'Schlüssel', schluessel);
      await tester.enterText(eingabefeld('Kosten Haus'), kosten);
      await tester.pumpAndSettle();
    }

    for (final (schluessel, kosten, eckdaten, zeile) in [
      (
        'Miteigentumsanteile',
        '10000',
        const NebenkosteneckdatenCompanion(meaEigen: Value(87), meaGesamt: Value(1000)),
        '870,00 € = 10.000,00 € × 87 / 1.000',
      ),
      (
        'Wohnfläche',
        '3200',
        const NebenkosteneckdatenCompanion(),
        '425,00 € = 3.200,00 € × 85 m² / 640 m²',
      ),
      (
        'Wohneinheiten',
        '320',
        const NebenkosteneckdatenCompanion(),
        '40,00 € = 320,00 € / 8 Wohneinheiten',
      ),
      (
        'Miteigentumsanteile',
        '10000',
        const NebenkosteneckdatenCompanion(),
        'Trag in den Eckdaten die Miteigentumsanteile ein. Bis dahin ist der Anteil 0 €.',
      ),
      (
        'Eigener Schlüssel',
        '960',
        const NebenkosteneckdatenCompanion(),
        'Trag deinen Wert und den Gesamtwert ein. Bis dahin ist der Anteil 0 €.',
      ),
      (
        'Wohnfläche',
        '3200',
        const NebenkosteneckdatenCompanion(wohnflaecheHaus: Value(0)),
        'Die Angabe zum Haus fehlt in den Eckdaten. Bis dahin ist der Anteil 0 €.',
      ),
      (
        'Wohnfläche',
        '3200',
        const NebenkosteneckdatenCompanion(wohnflaeche: Value(0), wohnflaecheHaus: Value(0)),
        'Die Wohnfläche fehlt in den Eckdaten. Bis dahin ist der Anteil 0 €.',
      ),
      ('Verbrauch oder fester Betrag', '412', const NebenkosteneckdatenCompanion(), null),
      // Was das Feld ablehnt, rechnet der Dialog nicht vor.
      ('Wohnfläche', '-5', const NebenkosteneckdatenCompanion(), null),
      ('Wohnfläche', '9999999999999999', const NebenkosteneckdatenCompanion(), null),
    ]) {
      testWidgets('$schluessel, $kosten: ${zeile ?? 'keine'}', (tester) async {
        await starteMappe(tester, eckdaten: eckdaten);
        await neue(tester, schluessel, kosten);
        expect(_rechenzeile(tester), zeile);
        await beendeApp(tester);
      });
    }

    testWidgets('mit eigenem Schlüssel und nur für einen Teil des Zeitraums', (tester) async {
      await starteMappe(
        tester,
        eckdaten: NebenkosteneckdatenCompanion(nutzungVon: Value(tag(2025, 4, 3))),
      );
      await neue(tester, 'Verbrauch oder fester Betrag', '500');
      await _waehleWert(tester, 'Anteil für die Zeit der Nutzung', 'Anteilig');
      expect(_rechenzeile(tester), '373,97 € = 500,00 € × 273 / 365 Tage');
      await _waehleWert(tester, 'Anteil für die Zeit der Nutzung', 'Voll');
      expect(_rechenzeile(tester), isNull);

      await _waehleWert(tester, 'Schlüssel', 'Eigener Schlüssel');
      await tester.enterText(eingabefeld('Kosten Haus'), '960');
      await tester.enterText(eingabefeld('Dein Wert'), '12');
      await tester.enterText(eingabefeld('Gesamt'), '96');
      await tester.pumpAndSettle();
      expect(_rechenzeile(tester), '120,00 € = 960,00 € × 12 / 96');
      await tester.enterText(eingabefeld('Dein Wert'), '0');
      await tester.pumpAndSettle();
      expect(_rechenzeile(tester), '0,00 € = 960,00 € × 0 / 96');
      await tester.enterText(eingabefeld('Dein Wert'), '97');
      await tester.enterText(eingabefeld('Kostenart'), 'Aufzug');
      await tippe(tester, find.text('Speichern'));
      expect(
        find.descendant(
          of: eingabefeld('Dein Wert'),
          matching: find.text('Größer als der Gesamtwert'),
        ),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('ein unbekannter Schlüssel bleibt, bis ein anderer gewählt ist', (tester) async {
      final db = await starteMappe(tester);
      await schreibe(
        tester,
        () => (db.update(db.nebenkostenpositionen)
              ..where((p) => p.kostenart.equals('Schornsteinfeger')))
            .write(const NebenkostenpositionenCompanion(schluessel: Value('nach Kaminen'))),
      );
      await tippe(tester, find.text('Schornsteinfeger'));
      expect(find.text('nach Kaminen').hitTestable(), findsOneWidget);
      expect(_rechenzeile(tester), isNull);
      await _waehleWert(tester, 'Schlüssel', 'Wohneinheiten');
      expect(_rechenzeile(tester), '40,00 € = 320,00 € / 8 Wohneinheiten');
      await tippe(tester, find.text('Speichern'));
      expect((await _position(tester, db, 'Schornsteinfeger')).schluessel, 'Einheiten');
      await beendeApp(tester);
    });
  });

  testWidgets('ohne „Kosten Haus“ speichert er nichts, auch nicht mit dem Betrag laut Abrechnung',
      (tester) async {
    final db = await starteMappe(tester);
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Neue Kostenart'));
    await tester.enterText(eingabefeld('Kostenart'), 'Allgemeines');
    await tester.enterText(eingabefeld('Mein Anteil laut Abrechnung'), '412');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    expect(await lesePositionen(tester, db), vorher);
    await _waehleWert(tester, 'Schlüssel', 'Verbrauch oder fester Betrag');
    await tester.enterText(eingabefeld('Kosten Haus'), '412');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Laut Abrechnung ${euro(412)}'), findsOneWidget);
    expect(kennzeichen(tester, 'Kein Hinweis'), 14);
    await beendeApp(tester);
  });

  testWidgets('Öffnen und Speichern ändert nichts, auch nicht an Unbekanntem', (tester) async {
    final db = await starteMappe(
      tester,
      eckdaten: NebenkosteneckdatenCompanion(nutzungVon: Value(tag(2025, 4, 1))),
    );
    await schreibe(
      tester,
      () => (db.update(db.nebenkostenpositionen)
            ..where((p) => p.kostenart.equals('Schornsteinfeger')))
          .write(const NebenkostenpositionenCompanion(
        zeitanteil: Value('monatsanteile'),
        katalog: Value('nr99'),
        schluessel: Value('nach Kaminen'),
        kostenHaus: Value(320.123456),
        vorjahrAnteil: Value(39.98765),
        anteil35a: Value(0.3333333),
        massEinheit: Value('Kamine'),
        eigenerWert: Value(1),
        gesamtwert: Value(8),
      )),
    );
    final vorher = await lesePositionen(tester, db);
    for (final p in vorher) {
      await tippe(tester, find.text(p.kostenart));
      await tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
    }
    expect(await lesePositionen(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('der Anteil aus dem Vorjahr steht als Platzhalter da und wird nicht gespeichert',
      (tester) async {
    final db = await starteApp(tester, uhr: () => DateTime(2026, 12, 3, 8),
        vorbereiten: (db) async {
      final wohnung = await ersteWohnung(db);
      for (final (id, jahr, kosten) in [(1, 2024, 400.0), (2, 2025, 456.0)]) {
        await trageAbrechnungEin(db, id, wohnung: wohnung, jahr: jahr);
        await trageKostenartEin(
          db, 'Hausreinigung', kosten,
          eckdaten: id,
          mehr: const NebenkostenpositionenCompanion(katalog: Value('nr9')),
        );
      }
    });
    await oeffneNebenkosten(tester);
    waehleAbrechnung(tester, 2);
    await tester.pumpAndSettle();
    expect(kennzeichen(tester, '+14 % ggü. Vorjahr'), 1);
    // An der Kostenart und in der Summe.
    expect(find.text(euro(400)), findsNWidgets(2));
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Hausreinigung'));
    expect(find.text('${euro(400)} aus 2024'), findsOneWidget);
    await tippe(tester, find.text('Speichern'));
    expect(await lesePositionen(tester, db), vorher);
    await beendeApp(tester);
  });

  group('mit einer Abrechnung davor', () {
    /// Zwei Jahre „Grundsteuer“, das zweite mit dem eigenen Vorjahreswert 100 €.
    Future<AppDatenbank> starte(WidgetTester tester) async {
      final db = await starteApp(tester, uhr: () => DateTime(2027, 3, 1, 8),
          vorbereiten: (db) async {
        final wohnung = await ersteWohnung(db);
        for (final (id, jahr) in [(1, 2025), (2, 2026)]) {
          await trageAbrechnungEin(db, id, wohnung: wohnung, jahr: jahr);
        }
        await trageKostenartEin(db, 'Grundsteuer', 392.5);
        await trageKostenartEin(db, 'Heizung', 911.27);
        await trageKostenartEin(
          db, 'Grundsteuer', 400,
          eckdaten: 2,
          mehr: const NebenkostenpositionenCompanion(vorjahrAnteil: Value(100)),
        );
      });
      await oeffneNebenkosten(tester);
      waehleAbrechnung(tester, 2);
      await tester.pumpAndSettle();
      return db;
    }

    testWidgets('nennt das geleerte Feld den Wert, der danach gilt', (tester) async {
      final db = await starte(tester);
      expect(find.byTooltip('aus der Abrechnung 2025'), findsNothing);
      final platzhalter = find.text('${euro(392.5)} aus 2025');
      final feld = eingabefeld('Mein Anteil im Vorjahr');

      await tippe(tester, find.text('Grundsteuer'));
      expect(_inhalt(tester, 'Mein Anteil im Vorjahr'), '100,00');
      expect(platzhalter, findsNothing);
      await tester.enterText(feld, '');
      await tester.pumpAndSettle();
      expect(platzhalter, findsOneWidget);
      // Mit einer Eingabe verschwindet er wieder.
      await tester.enterText(feld, '120');
      await tester.pumpAndSettle();
      expect(platzhalter, findsNothing);
      await tester.enterText(feld, '');
      await tippe(tester, find.text('Speichern'));

      expect((await lesePositionen(tester, db)).last.vorjahrAnteil, isNull);
      expect(
        find.descendant(
          of: find.byTooltip('aus der Abrechnung 2025'),
          matching: find.text(euro(392.5)),
        ),
        findsOneWidget,
      );
      await tippe(tester, find.text('Grundsteuer'));
      expect(platzhalter, findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('hat eine neue Kostenart keinen Platzhalter', (tester) async {
      await starte(tester);
      await tippe(tester, find.text('Neue Kostenart'));
      await tester.enterText(eingabefeld('Kostenart'), 'Heizung');
      await tester.enterText(eingabefeld('Kosten Haus'), '950');
      await tester.showKeyboard(eingabefeld('Mein Anteil im Vorjahr'));
      await tester.pumpAndSettle();
      expect(_inhalt(tester, 'Mein Anteil im Vorjahr'), '');
      expect(find.textContaining('aus 2025'), findsNothing);
      await beendeApp(tester);
    });
  });

  group('ohne Umlage', () {
    testWidgets('eine Kostenart des eigenen Hauses hat weder Schlüssel noch „mitzählen“',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeHauskosten);
      await oeffneNebenkosten(tester);
      await tippe(tester, find.text('Neue Kostenart'));
      for (final fehlt in [
        'Schlüssel',
        'Kosten Haus',
        'Mein Anteil laut Abrechnung',
        'Beim Nachrechnen mitzählen',
        'Aus der Rücklage bezahlt',
        'Anteil für die Zeit der Nutzung',
      ]) {
        expect(
          find.descendant(of: find.byType(Dialog), matching: find.text(fehlt)),
          findsNothing,
          reason: fehlt,
        );
      }
      await tester.enterText(eingabefeld('Kostenart'), 'Müllabfuhr');
      await tester.enterText(eingabefeld('Kosten'), '480');
      await tippe(tester, find.text('Speichern'));
      final neu = (await lesePositionen(tester, db)).last;
      expect(
        (neu.kostenart, neu.schluessel, neu.umlagefaehig, neu.eckdatenId),
        ('Müllabfuhr', 'Direkt / Verbrauch', true, 1),
      );

      await schreibe(
        tester,
        () => db.update(db.nebenkostenpositionen).write(const NebenkostenpositionenCompanion(
              schluessel: Value('Wohnfläche'),
              umlagefaehig: Value(false),
            )),
      );
      await tippe(tester, find.text('Grundsteuer'));
      await tester.enterText(eingabefeld('Kosten'), '500');
      await tippe(tester, find.text('Speichern'));
      final p = await _position(tester, db, 'Grundsteuer');
      expect((p.kostenHaus, p.schluessel, p.umlagefaehig), (500, 'Wohnfläche', false));
      await beendeApp(tester);
    });

    testWidgets('beim Hausgeld heißt es „Aus der Rücklage bezahlt“', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: ladeHausgeld,
      );
      await oeffneNebenkosten(tester);
      await tippe(tester, find.text('Neue Kostenart'));
      expect(find.text('Miteigentumsanteile').hitTestable(), findsOneWidget);
      await _waehleWert(tester, 'Art der Kosten', 'Verwaltung');
      expect(find.text('Beim Nachrechnen mitzählen'), findsNothing);
      expect(find.text('Steht nicht im Katalog.'), findsNothing);
      await tester.enterText(eingabefeld('Kosten Haus'), '1000');
      await tippe(tester, find.text('Aus der Rücklage bezahlt'));
      await tippe(tester, find.text('Speichern'));
      final neu = (await lesePositionen(tester, db)).last;
      expect((neu.umlagefaehig, neu.teil, neu.eckdatenId), (true, 'aus_ruecklage', 1));

      await tippe(tester, find.text('Dachreparatur'));
      await tippe(tester, find.text('Aus der Rücklage bezahlt'));
      await tippe(tester, find.text('Speichern'));
      expect((await _position(tester, db, 'Dachreparatur')).teil, isNull);
      await beendeApp(tester);
    });
  });

  testWidgets('der Arbeitskostenanteil nennt den Betrag und verschwindet mit der Art',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMietwohnung);
    await oeffneNebenkosten(tester);
    await tippe(tester, find.text('Hausreinigung'));
    await tester.enterText(eingabefeld('Arbeitskostenanteil'), '80');
    await tester.pumpAndSettle();
    expect(find.text('= ${euro(251.2)} Arbeitskosten'), findsOneWidget);
    await tester.enterText(eingabefeld('Mein Anteil laut Abrechnung'), '300');
    await tester.pumpAndSettle();
    expect(
      find.text('= ${euro(240)} Arbeitskosten aus dem Anteil laut Abrechnung'),
      findsOneWidget,
    );
    await _waehleWert(tester, '§ 35a', '–');
    expect(eingabefeld('Arbeitskostenanteil'), findsNothing);
    await tippe(tester, find.text('Speichern'));
    final p = await _position(tester, db, 'Hausreinigung');
    expect((p.art35a, p.anteil35a, p.anteilLautAbrechnung), ('–', 0, 300));
    await beendeApp(tester);
  });

  testWidgets('eine neue Rechenzeile nimmt keinem Feld seine Meldung', (tester) async {
    await starteMappe(tester);
    await tippe(tester, find.text('Heizkosten (Heizkostenabrechnung)'));
    expect(_rechenzeile(tester), isNull);
    await tester.showKeyboard(eingabefeld('Mein Anteil im Vorjahr'));
    await tester.enterText(eingabefeld('Mein Anteil im Vorjahr'), '-5');
    await tippe(tester, find.text('Speichern'));
    const meldung = 'Der Wert darf nicht negativ sein';
    expect(find.text(meldung), findsOneWidget);
    await _waehleWert(tester, 'Schlüssel', 'Wohnfläche');
    expect(_rechenzeile(tester), isNotNull);
    expect(find.text(meldung), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Escape schließt ihn ohne zu speichern', (tester) async {
    final db = await starteMappe(tester);
    final vorher = await lesePositionen(tester, db);
    await tippe(tester, find.text('Schornsteinfeger'));
    await tester.enterText(eingabefeld('Kosten Haus'), '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(await lesePositionen(tester, db), vorher);
    await beendeApp(tester);
  });

  for (final (fall, laden, zeile) in [
    ('Miete', ladeMietwohnung, 'Hausreinigung'),
    ('Hausgeld', ladeHausgeld, 'Dachreparatur'),
    ('eigenes Haus', ladeHauskosten, 'Schornsteinfeger'),
  ]) {
    testWidgets('$fall: rollt bei 1100 × 700 mit großer Schrift bis zu den Knöpfen',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await starteApp(tester, vorbereiten: laden);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await oeffneNebenkosten(tester);
      await tippe(tester, find.text(zeile));
      expect(tester.takeException(), isNull);
      for (final knopf in ['Löschen', 'Abbrechen', 'Speichern']) {
        final ziel = find.descendant(of: find.byType(Dialog), matching: find.text(knopf));
        await tester.ensureVisible(ziel);
        await tester.pumpAndSettle();
        expect(ziel.hitTestable(), findsOneWidget, reason: knopf);
      }
      await beendeApp(tester);
    });
  }
}

/// Wählt im Feld [bezeichnung] den Eintrag [text], auch weiter unten in der Liste.
Future<void> _waehleWert(WidgetTester tester, String bezeichnung, String text) async {
  await tippe(
    tester,
    find.descendant(of: find.byType(Dialog), matching: find.text(bezeichnung)),
  );
  final liste = find.byType(ListView).last;
  final eintrag = find.descendant(of: liste, matching: find.text(text));
  await tester.dragUntilVisible(eintrag, liste, const Offset(0, -200));
  await tester.pumpAndSettle();
  await tester.tap(eintrag);
  await tester.pumpAndSettle();
}

String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(eingabefeld(bezeichnung)).controller!.text;

/// Wie der eigene Anteil laut Dialog entsteht oder was dafür fehlt.
String? _rechenzeile(WidgetTester tester) {
  final texte = [
    for (final text in tester.widgetList<Text>(
      find.descendant(of: find.byType(Dialog), matching: find.byType(Text)),
    ))
      (text.data ?? '').replaceAll('\u00A0', ' '),
  ].where((t) => t.contains(' € = ') || t.endsWith('Anteil 0 €.'));
  return texte.singleOrNull;
}

Future<NebenkostenpositionZeile> _position(
  WidgetTester tester,
  AppDatenbank db,
  String kostenart,
) async =>
    (await lesePositionen(tester, db)).singleWhere((p) => p.kostenart == kostenart);
