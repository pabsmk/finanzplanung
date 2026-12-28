// Mehrere Nebenkostenabrechnungen wirken in jedem Modul: Startseite, Termine,
// Jahresabschluss und Steuer lesen denselben Datenstand.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_screen.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'dashboard_hilfen.dart';
import 'test_app.dart';

/// Startet die App am 01.12.2027 im Planjahr 2026 mit den vier Abrechnungen und
/// dem, was [dazu] daran ändert.
Future<AppDatenbank> _starte(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db, Wohnungspaar w)? dazu,
}) =>
    starteApp(
      tester,
      uhr: () => DateTime(2027, 12, 1, 9),
      vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        // Ohne Einnahmen zeigt die Startseite noch keine Hinweise.
        await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Gehalt',
              betrag: 3000,
              kategorie: 'Gehalt',
              intervall: 'monatlich',
            ));
        final w = await ladeVierAbrechnungen(db);
        await dazu?.call(db, w);
      },
    );

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)));

Future<AsyncValue<T>> _lies<T>(
  WidgetTester tester,
  ProviderListenable<AsyncValue<T>> anbieter,
) async {
  final abo = _container(tester).listen(anbieter, (_, _) {});
  await tester.pumpAndSettle();
  final wert = abo.read();
  abo.close();
  return wert;
}

/// Tag, Betrag, Zusatz und Abrechnung der automatischen Belege eines Jahres.
Future<List<(DateTime, double, String, int?)>> _belege(WidgetTester tester, int jahr) async => [
      for (final b in (await _lies(tester, steueruebersichtFuerProvider(jahr))).requireValue.belege)
        if (b.automatisch && b.datum.year == jahr)
          (b.datum, b.betrag, b.anzeigezusatz, b.abrechnungId),
    ];

Future<List<Termin>> _nebenkostentermine(WidgetTester tester) async => [
      for (final t in (await _lies(tester, terminlisteProvider)).requireValue.termine)
        if (t.eintrag.quelle == Terminquelle.nebenkosten) t,
    ];

/// Der Status hinter der Zeile „Nebenkosten“ der Startseite.
Future<String> _zeile(WidgetTester tester, String titel) async {
  await klappeHinweiseAuf(tester);
  expect(find.text(titel), findsOneWidget);
  return hinweisChips(tester).singleWhere(
    (t) => RegExp('^(Nachzahlung|Guthaben|Nachschuss|Überdeckung)').hasMatch(t),
  );
}

void main() {
  const mehrzahl = 'Nebenkosten 2026: Ergebnis der Abrechnungen';

  testWidgets('Startseite: die Summe des Planjahres, ein Klick führt zur Liste', (tester) async {
    await _starte(tester);
    expect(await _zeile(tester, mehrzahl), 'Nachzahlung ${euro(220)} · 2 Abrechnungen');
    await _tippe(tester, find.text(mehrzahl));
    final auswahl = _container(tester).read(ausgewaehltesModulProvider.notifier);
    expect(_container(tester).read(ausgewaehltesModulProvider), Modul.zaehler);
    expect(auswahl.nebenkostenziel, (
      nebenkosten: true,
      objektId: null,
      abrechnungId: null,
      zaehlerId: null,
    ));
    await beendeApp(tester);
  });

  testWidgets('Jahresabschluss: Betrag, Auswahl und Hilfetext, darunter die Abrechnungen',
      (tester) async {
    await _starte(tester);
    await _tippe(tester, find.text('Jahresabschluss'));
    expect(
      find.text('Nebenkosten 2026 (2 Abrechnungen): '
          'Guthaben\u00A0(+)\u00A0/ Nachzahlung\u00A0(–)'),
      findsOneWidget,
    );
    await _tippe(tester, find.widgetWithText(FilledButton, 'Jahr abschließen'));
    expect(
      tester
          .widget<EditableText>(find.descendant(
            of: find.widgetWithText(TextFormField, 'Nebenkosten: Guthaben (+)'),
            matching: find.byType(EditableText),
          ))
          .controller
          .text,
      '-220,00',
    );
    expect(find.text('laut Abrechnung'), findsOneWidget);
    expect(find.text('Summe aus 2 Abrechnungen, die 2026 enden'), findsOneWidget);

    expect(find.textContaining('Hausgeldabrechnung 2026'), findsNothing);
    await _tippe(tester, find.text('Abrechnungen zeigen'));
    expect(find.text('Betriebs- und Heizkosten 2026 (berichtigt) · Wohnung'), findsOneWidget);
    expect(find.text('Hausgeldabrechnung 2026 · Ferienhaus'), findsOneWidget);
    expect(find.text(euroMitVorzeichen(-120)), findsOneWidget);
    expect(find.text(euroMitVorzeichen(-100)), findsOneWidget);
    await _tippe(tester, find.text('Abrechnungen ausblenden'));
    expect(find.text('Hausgeldabrechnung 2026 · Ferienhaus'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Steuer: je Abrechnung ein Beleg in ihrem Jahr, nur aus der letzten Fassung',
      (tester) async {
    await _starte(tester);
    expect(await _belege(tester, 2027), [
      (DateTime.utc(2027, 11, 20), 180.0, 'Wohnung', 3),
      (DateTime.utc(2027, 5, 20), 64.04, 'Ferienhaus', 4),
    ]);
    expect(await _belege(tester, 2026), [(DateTime.utc(2026, 10, 15), 90.0, 'Wohnung', 1)]);
    await beendeApp(tester);
  });

  testWidgets('Termine: jede Fassung hat ihre eigene Einwendungsfrist', (tester) async {
    await _starte(tester);
    final termine = await _nebenkostentermine(tester);
    expect([
      for (final Termin(:datum, :eintrag) in termine)
        (datum, eintrag.bezeichnung, eintrag.zusatz, eintrag.kennung),
    ], [
      (
        DateTime.utc(2028, 6, 15),
        'Einwendungsfrist Nebenkostenabrechnung 2026 (ursprüngliche Abrechnung) – Wohnung',
        'Wohnung · ursprüngliche Abrechnung',
        '2',
      ),
      (
        DateTime.utc(2028, 11, 20),
        'Einwendungsfrist Nebenkostenabrechnung 2026 (berichtigte Abrechnung) – Wohnung',
        'Wohnung · berichtigte Abrechnung',
        '3',
      ),
    ]);
    await beendeApp(tester);
  });

  testWidgets('ohne die Berichtigung zählt wieder die ursprüngliche', (tester) async {
    await _starte(tester, dazu: (db, _) => NebenkostenRepository(db).loescheAbrechnung(3));
    expect(await _zeile(tester, mehrzahl), 'Nachzahlung ${euro(400)} · 2 Abrechnungen');
    expect(
      [for (final (_, betrag, _, _) in await _belege(tester, 2027)) betrag],
      [200.0, 64.04],
    );
    await beendeApp(tester);
  });

  testWidgets('ist die ursprüngliche festgehalten, kommt aus der Berichtigung kein Beleg',
      (tester) async {
    await _starte(tester, dazu: (db, _) async {
      await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(2))).write(
        NebenkosteneckdatenCompanion(paragraf35aFestgehaltenAm: Value(DateTime.utc(2027, 7, 1))),
      );
    });
    expect([for (final b in await _belege(tester, 2027)) b.$4], [4]);
    await beendeApp(tester);
  });

  testWidgets('wohnt der Haushalt dort nicht, fehlt nur der Beleg', (tester) async {
    await _starte(tester, dazu: (db, w) async {
      await (db.update(db.objekte)..where((o) => o.id.equals(w.ferienhaus)))
          .write(const ObjekteCompanion(selbstBewohnt: Value(false)));
    });
    expect(await _zeile(tester, mehrzahl), 'Nachzahlung ${euro(220)} · 2 Abrechnungen');
    expect([for (final b in await _belege(tester, 2027)) b.$4], [3]);
    await beendeApp(tester);
  });

  testWidgets('bleibt nur das Hausgeld, heißt es Nachschuss, und der Klick führt dorthin',
      (tester) async {
    late Wohnungspaar wohnungen;
    await _starte(tester, dazu: (db, w) async {
      wohnungen = w;
      final repo = NebenkostenRepository(db);
      await repo.loescheAbrechnung(3);
      await repo.loescheAbrechnung(2);
    });
    const titel = 'Nebenkosten 2026: Ergebnis der Abrechnung';
    expect(await _zeile(tester, titel), 'Nachschuss ${euro(100)}');
    await _tippe(tester, find.text(titel));
    expect(
      _container(tester).read(ausgewaehltesModulProvider.notifier).nebenkostenziel,
      (nebenkosten: true, objektId: wohnungen.ferienhaus, abrechnungId: 4, zaehlerId: null),
    );
    await beendeApp(tester);
  });

  testWidgets('eine nicht lesbare Abrechnung nimmt die übrigen nicht mit, nur die Steuer',
      (tester) async {
    await _starte(
      tester,
      dazu: (db, _) => db.customStatement(
        "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = 1",
      ),
    );
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(
      await _zeile(tester, mehrzahl),
      'Nachzahlung ${euro(220)} · 2 Abrechnungen · 1 nicht lesbar',
    );
    expect((await _lies(tester, steueruebersichtFuerProvider(2027))).hasError, isTrue);

    await _tippe(tester, find.text('Termine & Fristen').first);
    expect(await _nebenkostentermine(tester), hasLength(2));
    expect(
      find.descendant(
        of: find.byType(Hinweisband),
        matching: find.text(
          '1 Nebenkostenabrechnung ließ sich nicht lesen. Ihre Fristen fehlen hier. '
          'Auch Abgabefristen der Steuererklärung können fehlen.',
        ),
      ),
      findsOneWidget,
    );

    await _tippe(tester, find.text('Jahresabschluss'));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Jahr abschließen'));
    expect(
      find.text('1 Abrechnung ist nicht lesbar – die Summe ist vorläufig.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abrechnungen zeigen'));
    expect(find.text('Abrechnung nicht lesbar · Wohnung'), findsOneWidget);
    await beendeApp(tester);
  });
}
