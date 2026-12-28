// Ein abgeschlossenes Jahr mit vorläufigen Nebenkosten: Fehlt die Abrechnung
// noch, oder ist ihr Ergebnis nur noch im Jahresblatt zu übernehmen? Startseite
// und Mehrjahresübersicht sagen dasselbe.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'stand_daten.dart';
import 'test_app.dart';

const _zeile = 'Jahr 2026: Nebenkosten noch vorläufig';
const _fehlt = ('Abrechnung fehlt', 'Nebenkosten: Abrechnung fehlt noch');
const _uebernehmen = ('Ergebnis übernehmen', 'Nebenkosten: Ergebnis noch nicht übernommen');

typedef _Anlegen = Future<void> Function(AppDatenbank db);

/// Der 20.04.2027: 2026 ist abgeschlossen, 2027 das Planjahr.
DateTime _fruehjahr() => DateTime(2027, 4, 20, 8);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _archiviert(AppDatenbank db, int jahr, {bool nebenkosten = true, bool? steuer}) =>
    db.into(db.jahre).insertOnConflictUpdate(JahreCompanion.insert(
          jahr: Value(jahr),
          einnahmen: 60000,
          ausgaben: 45000,
          gesamtvermoegen: 30000,
          schulden: 0,
          // Ein von der App abgeschlossenes Jahr, kein nachgetragenes.
          planEinnahmen: const Value(60000),
          planAusgaben: const Value(45000),
          planAbrechnungen: const Value(0),
          quelle: const Value('plan'),
          istMaske: const Value(0),
          abgeschlossenAm: Value(DateTime.utc(jahr + 1, 1, 15)),
          steuerVorlaeufig: Value(steuer),
          nebenkostenVorlaeufig: Value(nebenkosten),
        ));

/// Startet am 20.04.2027 mit dem Archivjahr 2026, dessen Nebenkosten vorläufig
/// sind, und dem, was [dazu] anlegt.
Future<AppDatenbank> _starte(
  WidgetTester tester, {
  _Anlegen? dazu,
  List<Override> ueberschreiben = const [],
}) =>
    starteApp(
      tester,
      uhr: _fruehjahr,
      ueberschreiben: ueberschreiben,
      vorbereiten: (db) async {
        await legeStandDatenAn(db, planjahr: 2027);
        await _archiviert(db, 2026);
        await dazu?.call(db);
      },
    );

/// Der Chip der Hinweiszeile [text].
StatusChip _hinweis(WidgetTester tester, String text) => tester.widget<StatusChip>(find.descendant(
      of: find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first,
      matching: find.byType(StatusChip),
    ));

Future<void> _mehrjahre(WidgetTester tester) async {
  await _tippe(tester, find.text('Jahresabschluss'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Mehrjahresübersicht'));
}

/// Die Kurzinfos an der Marke „vorläufig“, von oben nach unten.
List<String> _kurzinfos(WidgetTester tester) => [
      for (final t in tester.widgetList<Tooltip>(find.ancestor(
        of: find.widgetWithText(StatusChip, 'vorläufig'),
        matching: find.byType(Tooltip),
      )))
        t.message!,
    ];

/// Prüft Startseite und Kurzinfo und kehrt zur Startseite zurück.
Future<void> _erwarte(WidgetTester tester, (String, String) texte) async {
  final (status, kurzinfo) = texte;
  final chip = _hinweis(tester, _zeile);
  expect((chip.text, chip.typ), (status, StatusTyp.warnung));
  await _mehrjahre(tester);
  expect(_kurzinfos(tester), [kurzinfo]);
  await _tippe(tester, find.text('Dashboard'));
}

/// Alles, was zu lesen ist, auch in Tooltips, in der Reihenfolge des Baums.
List<String> _alleTexte(WidgetTester tester) => [
      for (final w in tester.allWidgets)
        ...switch (w) {
          RichText(:final text) => [text.toPlainText()],
          Tooltip(:final message?) => ['Tooltip: $message'],
          _ => const <String>[],
        },
    ];

Future<void> _kostenart(AppDatenbank db, double kosten) =>
    NebenkostenRepository(db).speicherePosition(
      NebenkostenpositionenCompanion.insert(
        kostenart: 'Grundsteuer',
        schluessel: 'Direkt / Verbrauch',
        kostenHaus: Value(kosten),
      ),
      eckdatenId: 1,
    );

void main() {
  for (final (fall, dazu, texte) in <(String, _Anlegen, (String, String))>[
    ('keine Abrechnung', (db) async {}, _fehlt),
    (
      'nur die Abrechnung des Vorjahrs',
      (db) => trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2025, laut: -50),
      _fehlt,
    ),
    (
      'Abrechnung nur angelegt',
      (db) => trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026),
      _fehlt,
    ),
    (
      'Abrechnung ohne Kosten',
      (db) async {
        await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026);
        await _kostenart(db, 0);
      },
      _fehlt,
    ),
    (
      'nachgerechnetes Ergebnis',
      (db) async {
        await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026);
        await _kostenart(db, 500);
      },
      _uebernehmen,
    ),
    (
      'Ergebnis laut Abrechnung',
      (db) => trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -650.63),
      _uebernehmen,
    ),
    (
      'zwei Abrechnungen, einer fehlt das Ergebnis',
      (db) async {
        await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -50);
        await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2026);
      },
      _fehlt,
    ),
    (
      'zwei Abrechnungen mit Ergebnis',
      (db) async {
        await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -50);
        await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2026, laut: 20);
      },
      _uebernehmen,
    ),
    (
      'eine zweite ist nicht lesbar',
      (db) async {
        await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -50);
        await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2026, laut: 20);
        await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = 2");
      },
      _fehlt,
    ),
  ]) {
    testWidgets('Startseite und Kurzinfo: $fall', (tester) async {
      await _starte(tester, dazu: dazu);
      await _erwarte(tester, texte);
      await beendeApp(tester);
    });
  }

  testWidgets('Hausgeld: erst mit dem Beschluss ist das Ergebnis zu übernehmen', (tester) async {
    final db = await _starte(
      tester,
      dazu: (db) => trageAbrechnungEin(
        db, 1,
        wohnung: 1, jahr: 2026, laut: -200, art: 'hausgeld',
      ),
    );
    await _erwarte(tester, _fehlt);

    await tester.runAsync(() => db
        .update(db.nebenkosteneckdaten)
        .write(NebenkosteneckdatenCompanion(beschlussAm: Value(DateTime.utc(2027, 4, 12)))));
    await tester.pumpAndSettle();
    await _erwarte(tester, _uebernehmen);
    await beendeApp(tester);
  });

  testWidgets('die Zeile führt zum Jahresabschluss und verschwindet mit dem Übernehmen',
      (tester) async {
    final db = await _starte(
      tester,
      dazu: (db) => trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -650.63),
    );
    expect(find.text('Nebenkosten 2026: Ergebnis der Abrechnung'), findsOneWidget);
    expect(_hinweis(tester, _zeile).text, 'Ergebnis übernehmen');
    await _tippe(tester, find.text(_zeile));
    expect(find.text('Jahresabschluss 2027'), findsOneWidget);

    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Mehrjahresübersicht'));
    await _tippe(
      tester,
      find.descendant(of: find.byType(Datentabelle).first, matching: find.text('2026')),
    );
    await _tippe(tester, find.text('Nebenkosten: Ergebnis laut Abrechnung eintragen …'));
    await _tippe(tester, find.widgetWithText(TextButton, 'Übernehmen'));
    await _tippe(tester, find.text('Speichern'));
    await _tippe(tester, find.text('Schließen'));
    expect(_kurzinfos(tester), isEmpty);

    await _tippe(tester, find.text('Dashboard'));
    expect(find.textContaining('noch vorläufig'), findsNothing);
    expect(find.text('Ergebnis übernehmen'), findsNothing);
    expect(find.text('Nebenkosten 2026: Ergebnis der Abrechnung'), findsOneWidget);
    final zeile = (await tester.runAsync(() => db.select(db.jahre).getSingle()))!;
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (-650.63, false));
    await beendeApp(tester);
  });

  testWidgets('zwei vorläufige Jahre: eine Zeile mit ihrer Zahl, je Jahr eine Kurzinfo',
      (tester) async {
    await _starte(tester, dazu: (db) async {
      await _archiviert(db, 2025);
      await _archiviert(db, 2026, steuer: true);
      await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -50);
    });
    expect(_hinweis(tester, 'Nebenkosten noch vorläufig: 2025, 2026').text, '2 offen');
    expect(_hinweis(tester, 'Jahr 2026: Steuer noch vorläufig').text, 'Bescheid fehlt');
    expect(find.text('Ergebnis übernehmen'), findsNothing);
    await _mehrjahre(tester);
    expect(_kurzinfos(tester), [
      'Nebenkosten: Abrechnung fehlt noch',
      'Steuer: Bescheid fehlt noch · Nebenkosten: Ergebnis noch nicht übernommen',
    ]);
    await beendeApp(tester);
  });

  group('sonst bleibt jedes Zeichen', () {
    /// Alle Texte der Startseite, auch der zusammengefassten Hinweise, und der
    /// Mehrjahresübersicht; mit [bisher] so, als gäbe es nur „Abrechnung fehlt“.
    Future<(List<String>, List<String>)> texte(
      WidgetTester tester,
      _Anlegen vorbereiten, {
      required bool bisher,
    }) async {
      await starteApp(tester, uhr: _fruehjahr, vorbereiten: vorbereiten, ueberschreiben: [
        if (bisher) nebenkostenZuUebernehmenProvider.overrideWithValue(const AsyncData({})),
      ]);
      await klappeHinweiseAuf(tester);
      final startseite = _alleTexte(tester);
      await _mehrjahre(tester);
      final mehrjahre = _alleTexte(tester);
      await beendeApp(tester);
      return (startseite, mehrjahre);
    }

    Future<void> grund(AppDatenbank db) async {
      await ladeMappe(db);
      await db.setzeEinstellung(Einstellung.planjahr, '2027');
      await _archiviert(db, 2026, steuer: true);
    }

    for (final (fall, vorbereiten) in <(String, _Anlegen)>[
      ('die Beispieldaten, 2026 vorläufig ohne Abrechnung', grund),
      (
        'ohne vorläufiges Jahr, mit Abrechnung 2026',
        (db) async {
          await grund(db);
          await _archiviert(db, 2026, nebenkosten: false);
          await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2026, laut: -50);
        },
      ),
      ('ohne ein archiviertes Jahr', legeStandDatenAn),
    ]) {
      testWidgets(fall, (tester) async {
        final (startseite, mehrjahre) = await texte(tester, vorbereiten, bisher: false);
        final vorher = await texte(tester, vorbereiten, bisher: true);
        expect(startseite, hasLength(greaterThan(50)));
        expect(startseite, vorher.$1);
        expect(mehrjahre, vorher.$2);
      });
    }

    testWidgets('auch mit Ergebnis ändern sich nur die beiden Texte', (tester) async {
      Future<void> mitErgebnis(AppDatenbank db) async {
        await grund(db);
        await trageAbrechnungEin(db, 2, wohnung: 1, jahr: 2026, laut: -50);
      }

      final (startseite, mehrjahre) = await texte(tester, mitErgebnis, bisher: false);
      final vorher = await texte(tester, mitErgebnis, bisher: true);
      List<(String, String)> unterschiede(List<String> alt, List<String> neu) {
        expect(neu, hasLength(alt.length));
        return [
          for (final (i, text) in alt.indexed)
            if (text != neu[i]) (text, neu[i]),
        ];
      }

      expect(unterschiede(vorher.$1, startseite), [('Abrechnung fehlt', 'Ergebnis übernehmen')]);
      const steuer = 'Tooltip: Steuer: Bescheid fehlt noch';
      expect(unterschiede(vorher.$2, mehrjahre), [
        ('$steuer · ${_fehlt.$2}', '$steuer · ${_uebernehmen.$2}'),
      ]);
    });
  });

  for (final (breite, hoehe, ganz) in [(1100.0, 700.0, true), (1440.0, 900.0, false)]) {
    for (final schrift in [1.0, 1.25]) {
      testWidgets(
          'die Zeile passt bei ${breite.toInt()} × ${hoehe.toInt()} und Schrift '
          '${prozent(schrift, nachkommastellen: 0)}', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = schrift;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _starte(
          tester,
          dazu: (db) => trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -650.63),
        );
        tester.view.physicalSize = Size(breite, hoehe);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final text in [_zeile, 'Ergebnis übernehmen']) {
          final ziel = find.descendant(of: dashboardKarte('Hinweise'), matching: find.text(text));
          await tester.ensureVisible(ziel);
          await tester.pumpAndSettle();
          final rect = tester.getRect(ziel);
          expect(rect.left, greaterThanOrEqualTo(0), reason: text);
          expect(rect.right, lessThanOrEqualTo(breite), reason: text);
          final absatz = tester.renderObject<RenderParagraph>(
            find.descendant(of: ziel, matching: find.byType(RichText)),
          );
          // Neben den Terminen ist die Karte nur halb so breit: Mit größerer Schrift
          // darf der linke Text gekürzt sein, dann steht er ganz im Tooltip.
          final gekuerzt = !ganz && schrift > 1 && text == _zeile;
          expect(absatz.didExceedMaxLines, gekuerzt, reason: text);
          expect(tooltipMit(text), gekuerzt ? findsOneWidget : findsNothing, reason: text);
          expect(absatz.textScaler.scale(100), closeTo(100 * schrift, 0.01), reason: text);
        }
        expect(tester.takeException(), isNull);
        await beendeApp(tester);
      });
    }
  }
}
