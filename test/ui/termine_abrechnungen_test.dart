// Die Terminliste mit mehreren Abrechnungen, Wohnungen und Zählern: Prüfung
// abschließen, Sprung zur Abrechnung, Bänder und lange Namen.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/pruefung_dialog.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'test_app.dart';

const _langerName = 'Ferienhaus an der Mecklenburgischen Seenplatte';

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<AppDatenbank> _starte(
  WidgetTester tester,
  DateTime heute,
  Future<void> Function(AppDatenbank db) daten,
) async {
  final db = await starteApp(tester, uhr: () => heute, vorbereiten: daten);
  await _tippe(tester, find.text('Termine & Fristen').first);
  return db;
}

Future<void> _suchen(WidgetTester tester, String text) async {
  await tester.enterText(
    find.byType(TextField).first,
    text,
  );
  await tester.pumpAndSettle();
}

Finder _inTabelle(Finder was) =>
    find.descendant(of: find.byType(Datentabelle), matching: was);

/// Was der Bildschirmleser und der Tooltip einer Zeile sagen.
Iterable<String> _tooltips(WidgetTester tester) => tester
    .widgetList<Tooltip>(_inTabelle(find.byType(Tooltip)))
    .map((t) => t.message ?? '');

AusgewaehltesModul _auswahl(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)))
        .read(ausgewaehltesModulProvider.notifier);

Future<List<ErledigterTerminZeile>> _haken(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!;

Future<int> _ersteWohnung(AppDatenbank db) async =>
    (await db.select(db.objekte).get()).first.id;

void main() {
  const einwendung = 'Einwendungsfrist Nebenkostenabrechnung';
  final heute = DateTime(2026, 12, 3, 8);

  testWidgets('das Häkchen einer Einwendungsfrist öffnet „Prüfung abschließen“, „Rückgängig“ '
      'öffnet sie wieder', (tester) async {
    final db = await _starte(tester, heute, (db) async => trageAbrechnungEin(
          db, 1,
          wohnung: await _ersteWohnung(db), jahr: 2025, zugang: _tag(2026, 10, 15),
        ));
    expect(_inTabelle(find.text(einwendung)), findsOneWidget);
    await _tippe(tester, _inTabelle(find.byTooltip('Abhaken')));
    expect(find.byType(PruefungDialog), findsOneWidget);
    expect(find.text('Termin erledigt'), findsNothing);
    await _tippe(tester, find.text('Abschließen'));
    expect(find.text('Die Prüfung ist abgeschlossen.'), findsOneWidget);
    expect(_inTabelle(find.text(einwendung)), findsNothing);
    expect((await _haken(tester, db)).single.anlass, '2027-10-15');

    await _tippe(tester, find.text('Rückgängig'));
    expect(find.text('Die Prüfung ist wieder offen.'), findsOneWidget);
    expect(_inTabelle(find.text(einwendung)), findsOneWidget);
    expect(await _haken(tester, db), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('drei Arten in einer Liste; jede Zeile sagt im Tooltip, was zu tun ist',
      (tester) async {
    await _starte(tester, DateTime(2027, 6, 1, 8), (db) async {
      final w = await legeZweiWohnungenAn(db);
      await trageAbrechnungEin(
        db, 1,
        wohnung: w.wohnung, jahr: 2025, zugang: _tag(2026, 10, 15),
      );
      await trageAbrechnungEin(
        db, 4,
        wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', beschluss: _tag(2027, 5, 20),
      );
      await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
            name: 'Strom Haushalt',
            medium: 'Strom',
            objektId: Value(w.wohnung),
            abrechnungsbeginn: Value(_tag(2026, 7, 1)),
            standBeiBeginn: const Value(100),
          ));
    });
    await _suchen(tester, 'Wohnung');
    expect(_inTabelle(find.textContaining('$einwendung 2025')), findsOneWidget);
    await _suchen(tester, 'Ferienhaus');
    expect(_inTabelle(find.textContaining('2026')), findsWidgets);
    await _suchen(tester, 'Abrechnungsjahr endet');
    expect(
      _tooltips(tester),
      contains(contains('Lies den Zählerstand an diesem Tag ab.')),
    );
    await _tippe(tester, _inTabelle(find.text('Abrechnungsjahr endet: Strom Haushalt')));
    final ziel = _auswahl(tester).nebenkostenziel!;
    expect((ziel.nebenkosten, ziel.zaehlerId, ziel.objektId), (false, 1, 1));
    await beendeApp(tester);
  });

  testWidgets('auch 40 Tage nach dem letzten Tag steht der Zugang da und lässt sich abhaken',
      (tester) async {
    final db = await _starte(tester, DateTime(2027, 2, 9, 8), (db) async => trageAbrechnungEin(
          db, 1,
          wohnung: await _ersteWohnung(db), jahr: 2025,
        ));
    const titel = 'Nebenkostenabrechnung 2025 muss zugehen bis';
    expect(_inTabelle(find.text(titel)), findsOneWidget);
    expect(_inTabelle(find.text('Überfällig')), findsOneWidget);
    await _tippe(tester, _inTabelle(find.byTooltip('Abhaken')).first);
    expect(find.text('Termin erledigt'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Abhaken'));
    final haken = (await _haken(tester, db)).single;
    expect((haken.art, haken.anlass), (Terminart.abrechnungszugang.name, '2026-12-31'));
    expect(_inTabelle(find.text(titel)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Weiterantrag bekommt keinen Tooltip mit Hinweis', (tester) async {
    await _starte(tester, DateTime(2027, 3, 15, 8), (db) async {
      await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
            art: 'wohngeld',
            von: Value(_tag(2027, 1, 1)),
            bis: Value(_tag(2027, 6, 30)),
            betragMonat: const Value(180),
          ));
    });
    await _suchen(tester, 'wohngeld');
    expect(_inTabelle(find.textContaining('Wohngeld')), findsWidgets);
    expect(_tooltips(tester).where((t) => t.contains('\n\n')), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('lassen sich die Wohnungen nicht lesen, sagt das Band, was fehlt', (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async => trageAbrechnungEin(
        db, 1,
        wohnung: await _ersteWohnung(db), jahr: 2025, zugang: _tag(2026, 10, 15),
      ),
      ueberschreiben: [
        wohnungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ],
    );
    await _tippe(tester, find.text('Termine & Fristen').first);
    expect(
      find.descendant(
        of: find.byType(Hinweisband),
        matching: find.textContaining(
          'Die Wohnungen ließen sich nicht lesen. Erwartete Abrechnungen fehlen hier.',
        ),
      ),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  for (final (fall, unlesbar, ohneWohnungen, saetze) in [
    ('alles lesbar', false, false, null),
    (
      'eine Abrechnung',
      true,
      false,
      '1 Nebenkostenabrechnung ließ sich nicht lesen. Ihre Fristen fehlen hier.',
    ),
    (
      'die Wohnungen',
      false,
      true,
      'Die Wohnungen ließen sich nicht lesen. Erwartete Abrechnungen fehlen hier.',
    ),
    (
      'beides',
      true,
      true,
      '1 Nebenkostenabrechnung ließ sich nicht lesen. Ihre Fristen fehlen hier. '
          'Die Wohnungen ließen sich nicht lesen. Erwartete Abrechnungen fehlen hier.',
    ),
  ]) {
    testWidgets('nicht lesbar – $fall: Das Band nennt auch die Abgabefristen', (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 7, 10, 8),
        vorbereiten: (db) async {
          await ladeVierAbrechnungen(db);
          await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
                steuerjahr: 2026,
                person: 'Gemeinsam',
                abgabepflicht: const Value('pflicht'),
              ));
          if (unlesbar) {
            await db.customStatement(
              "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = 1",
            );
          }
        },
        ueberschreiben: [
          if (ohneWohnungen)
            wohnungenProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
        ],
      );
      await _tippe(tester, find.text('Termine & Fristen').first);
      expect(
        [for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) b.text],
        [if (saetze != null) '$saetze Auch Abgabefristen der Steuererklärung können fehlen.'],
      );
      expect(
        _inTabelle(find.textContaining('Steuererklärung 2026')),
        saetze == null ? findsOneWidget : findsNothing,
      );
      await beendeApp(tester);
    });
  }

  testWidgets('der Verlauf nennt eine gelöschte Abrechnung und eine gelöschte Wohnung',
      (tester) async {
    await _starte(tester, heute, (db) async {
      for (final (art, kennung) in [
        ('einwendungsfrist', '9'),
        ('abrechnungszugang', '8/beides'),
      ]) {
        await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
              art: art,
              kennung: Value(kennung),
              anlass: const Value('2026-11-30'),
              erledigtAm: _tag(2026, 12, 1),
              bezeichnung: art,
              bereich: 'Nebenkosten',
            ));
      }
    });
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Erledigt'));
    expect(find.textContaining('Abrechnung gelöscht'), findsOneWidget);
    expect(find.textContaining('Wohnung gelöscht'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('bei 1100 × 700 bleibt neben dem langen Namen die Fassung zu lesen',
      (tester) async {
    await _starte(tester, DateTime(2027, 12, 1, 8), (db) async {
      final w = await legeZweiWohnungenAn(db, name: _langerName);
      await trageAbrechnungEin(
        db, 2,
        wohnung: w.ferienhaus, jahr: 2026, zugang: _tag(2027, 6, 15),
      );
      await trageAbrechnungEin(
        db, 3,
        wohnung: w.ferienhaus, jahr: 2026, berichtigt: 2, zugang: _tag(2027, 11, 20),
      );
    });
    for (final fenster in [const Size(1440, 900), const Size(1100, 700)]) {
      tester.view.physicalSize = fenster;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final fassung in ['ursprüngliche', 'berichtigte']) {
        final text = _inTabelle(find.text(' · $fassung Abrechnung'));
        expect(text, findsOneWidget);
        final zeichnung = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(zeichnung.didExceedMaxLines, isFalse, reason: '$fassung bei $fenster');
      }
      expect(_inTabelle(find.text(_langerName)), findsNWidgets(2));
    }
    expect(_tooltips(tester), contains(contains('(berichtigte Abrechnung) – $_langerName')));
    await _tippe(tester, _inTabelle(find.text(' · berichtigte Abrechnung')));
    final ziel = _auswahl(tester).nebenkostenziel!;
    expect((ziel.nebenkosten, ziel.abrechnungId), (true, 3));
    await beendeApp(tester);
  });

  testWidgets('hakt man ab, sagt der Dialog beim Zugang, was danach kommt', (tester) async {
    await _starte(tester, heute, (db) async => trageAbrechnungEin(
          db, 1,
          wohnung: await _ersteWohnung(db), jahr: 2025,
        ));
    await _suchen(tester, 'muss zugehen');
    await _tippe(tester, _inTabelle(find.byTooltip('Abhaken')));
    expect(find.text('Termin erledigt'), findsOneWidget);
    expect(find.text(textNachHakenZugang), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });
}
