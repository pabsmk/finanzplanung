// Der Jahreswechsel von 2026 auf 2027 als Ganzes: Abschluss, Übernahme der
// einmaligen Posten, Checkliste mit den gelieferten Werten 2027, Hinweis im
// Dashboard, Jahresblatt, Rücknahme und Vorschau im Jahresplan – mit den
// Anbietern der App, ohne einen davon zu ersetzen.
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

/// Kurz nach Neujahr: Die Checkliste prüft dann auch die Aufgaben nach dem Abschluss.
final _januar = DateTime(2027, 1, 5, 9);

const _parameter = 'Steuer- und Sozialparameter für das neue Jahr prüfen';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Ein Modul über die Navigation – manche Namen tragen auch Knöpfe im Modul.
Future<void> _modul(WidgetTester tester, String name) => _tippe(tester, find.text(name).first);

Future<void> _bereich(WidgetTester tester, String bereich) =>
    _tippe(tester, find.widgetWithText(AuswahlChip, bereich));

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Die Zeile einer Aufgabe der Checkliste.
Finder _aufgabe(String aufgabe, Finder finder) => find.descendant(
      of: find.ancestor(of: find.text(aufgabe), matching: find.byType(InkWell)).first,
      matching: finder,
    );

/// Die Mappe mit dem Planjahr 2026 – die Testapp stellt es sonst auf das Jahr
/// der Uhr.
Future<AppDatenbank> _starte(WidgetTester tester) => starteApp(
      tester,
      uhr: () => _januar,
      vorbereiten: (db) async {
        await ladeMappe(db);
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
      },
    );

/// „Jahr abschließen“ für 2026 mit vorläufiger Steuer, bis zum Vorschlag der
/// einmaligen Posten für 2027.
Future<void> _schliesseAb(WidgetTester tester) async {
  await _modul(tester, 'Jahresabschluss');
  expect(find.text('Jahresabschluss 2026'), findsOneWidget);
  await _tippe(tester, find.text('Jahr abschließen'));
  expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
  await tester.enterText(_feld('Steuer: Erstattung (+)'), '4.621,25');
  await _tippe(tester, find.text('Jahr abschließen').last);
  expect(find.text('Jahr 2026 abschließen'), findsNothing);
  expect(find.text('Einmalige Posten ins Jahr 2027 übernehmen'), findsOneWidget);
}

Future<void> _oeffneJahresblatt(WidgetTester tester, String jahr) async {
  await _modul(tester, 'Jahresabschluss');
  await _bereich(tester, 'Mehrjahresübersicht');
  await _tippe(
    tester,
    find.descendant(of: find.byType(Datentabelle).first, matching: find.text(jahr)),
  );
  expect(find.text('Jahresblatt $jahr'), findsOneWidget);
}

Future<T> _lies<T>(WidgetTester tester, Future<T> Function() abfrage) async =>
    (await tester.runAsync(abfrage)) as T;

/// Befund der Aufgabe „parameter“ bei [n] vorläufigen Werten 2027.
String _befund(int n) =>
    n == 1 ? 'Für 2027 ist 1 Wert vorläufig' : 'Für 2027 sind $n Werte vorläufig';

/// Anfang des Bands der Übersicht bei [n] vorläufigen Werten.
String _band(int n) => n == 1 ? '1 Wert ist vorläufig: ' : '$n Werte sind vorläufig: ';

void main() {
  // Was die jüngste Lieferung für 2027 mitbringt – so, wie die App es liest.
  final geliefert = {
    for (final k in parameterkatalog.keys) k: ?gelieferterWert(k, 2027, parameterlieferungen),
  };
  final vorlaeufig2027 = geliefert.values.where((w) => w.vorlaeufig).length;

  testWidgets(
      'nach dem Abschluss: einmalige Posten übernehmen, Aufgabe „parameter“ mit den gelieferten '
      'Werten, Hinweis „vorläufig“ bis zum Ergebnis', (tester) async {
    final db = await _starte(tester);
    final abrechnungen = await _lies(tester, () => db.select(db.abrechnungen).get());

    // Nach dem Abschluss schlägt die App den einmaligen Posten des alten Jahres ein
    // Jahr später vor und trägt ihn ein.
    await _schliesseAb(tester);
    expect(find.textContaining('14.11.2026 → 14.11.2027'), findsOneWidget);
    await _tippe(tester, find.text('Übernehmen'));
    expect(find.byType(Dialog), findsNothing);
    final danach = await _lies(tester, () => db.select(db.abrechnungen).get());
    expect(danach, hasLength(abrechnungen.length + 1));
    expect(danach.last.faelligAm, DateTime.utc(2027, 11, 14));
    expect(await _lies(tester, () => db.einstellung(Einstellung.planjahr)), '2027');

    // Die Checkliste des Wechsels erkennt die Übernahme und kennt den Stand der
    // gelieferten Werte 2027.
    await _bereich(tester, 'Checkliste');
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    expect(find.text('Einmaliger Posten aus 2026 für 2027 eingetragen'), findsOneWidget);
    // Ohne vorläufigen Wert gilt die Aufgabe als erkannt.
    expect(
      _aufgabe(
        _parameter,
        find.text(vorlaeufig2027 > 0
            ? _befund(vorlaeufig2027)
            : 'Werte für 2027 eingetragen, keiner vorläufig'),
      ),
      findsOneWidget,
    );

    // Ihr Knopf öffnet die Übersicht der Werte 2027 – mit denselben vorläufigen
    // Werten, die das Update mitgebracht hat.
    await _tippe(tester, _aufgabe(_parameter, find.widgetWithText(TextButton, 'Einstellungen')));
    expect(find.byType(ParameteruebersichtDialog), findsOneWidget);
    expect(find.text('Werte 2027'), findsOneWidget);
    // Jeder Schlüssel hat seinen gelieferten Wert 2027 – keiner fehlt, keiner
    // gilt als eigener Wert.
    final dialog = find.byType(ParameteruebersichtDialog);
    Finder imDialog(Finder f) => find.descendant(of: dialog, matching: f);
    if (vorlaeufig2027 > 0) {
      expect(find.textContaining(_band(vorlaeufig2027)), findsOneWidget);
    } else {
      expect(imDialog(find.textContaining('vorläufig: ')), findsNothing);
    }
    expect(imDialog(find.text('Alle (${parameterkatalog.length})')), findsOneWidget);
    expect(imDialog(find.textContaining('Stand 2027')), findsNothing);
    expect(imDialog(find.textContaining('Stand für 2027')), findsNothing);
    expect(imDialog(find.textContaining(RegExp('eigener? Wert'))), findsNothing);
    final uebersicht = ProviderScope.containerOf(tester.element(dialog))
        .read(parameterjahresuebersichtProvider(2027))
        .requireValue;
    expect({for (final z in uebersicht.zeilen) z.schluessel}, geliefert.keys.toSet());
    for (final z in uebersicht.zeilen) {
      final w = geliefert[z.schluessel]!;
      expect(gleicherParameterwert(z.wert, w.wert), isTrue, reason: z.schluessel);
      expect(z.status == Vergleichsstatus.vorlaeufig, w.vorlaeufig, reason: z.schluessel);
    }
    // Die erste Zeile zeigt den Wert so, wie das Update ihn mitgebracht hat.
    final erste = uebersicht.zeilen.first;
    final ersteZeile =
        find.ancestor(of: imDialog(find.text(erste.bezeichnung)), matching: find.byType(InkWell));
    expect(
      find.descendant(
        of: ersteZeile.first,
        matching: find.text(parameterText(geliefert[erste.schluessel]!.wert, erste.einheit)),
      ),
      findsOneWidget,
    );
    await _tippe(tester, find.text('OK'));
    expect(find.byType(ParameteruebersichtDialog), findsNothing);
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);

    // Steuer und Nebenkosten 2026 sind vorläufig – das Dashboard erinnert daran …
    await _modul(tester, 'Dashboard');
    expect(find.text('Stichtag 05.01.2027 · Planjahr 2027'), findsOneWidget);
    expect(find.text('Jahr 2026: Steuer und Nebenkosten noch vorläufig'), findsOneWidget);
    expect(find.text('2 offen'), findsOneWidget);

    // … bis die Ergebnisse im Jahresblatt stehen.
    await _oeffneJahresblatt(tester, '2026');
    await _tippe(tester, find.text('Steuer: Ergebnis laut Bescheid eintragen …'));
    expect(find.text('Steuer 2026: Ergebnis laut Bescheid'), findsOneWidget);
    await tester.enterText(_feld('Erstattung (+)'), '4.700');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Steuer 2026: Ergebnis laut Bescheid'), findsNothing);
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    await _tippe(tester, find.text('Schließen'));
    await _modul(tester, 'Dashboard');
    expect(find.text('Jahr 2026: Nebenkosten noch vorläufig'), findsOneWidget);
    expect(find.text('Abrechnung fehlt'), findsOneWidget);

    await _oeffneJahresblatt(tester, '2026');
    await _tippe(tester, find.text('Nebenkosten: Ergebnis laut Abrechnung eintragen …'));
    await tester.enterText(_feld('Guthaben (+)'), '-120');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsNothing);
    await _tippe(tester, find.text('Schließen'));
    await _modul(tester, 'Dashboard');
    expect(find.text('Stichtag 05.01.2027 · Planjahr 2027'), findsOneWidget);
    expect(find.textContaining('noch vorläufig'), findsNothing);
    expect(find.text('Abrechnung fehlt'), findsNothing);

    final zeile = await _lies(
      tester,
      () => (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle(),
    );
    expect(
      (zeile.steuerErgebnis, zeile.steuerVorlaeufig, zeile.steuerSchaetzung),
      (4700.0, false, 4621.25),
    );
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (-120.0, false));
    await beendeApp(tester);
  });

  testWidgets('Rücknahme über das Jahresblatt bis zur Vorschau im Jahresplan', (tester) async {
    final db = await _starte(tester);

    // Vor dem Abschluss: Planjahr 2026, daneben die Vorschau auf 2027.
    await _modul(tester, 'Jahresplan');
    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('2026 · Planjahr'), findsOneWidget);
    expect(find.text('2027 · Vorschau'), findsOneWidget);
    await _tippe(tester, find.text('2027 · Vorschau'));
    expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);

    await _schliesseAb(tester);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027. Zurücknehmen kannst du '
          'den Abschluss im Jahresblatt 2026.'),
      findsOneWidget,
    );
    final merkwert = await _lies(tester, () => db.einstellung(Einstellung.abschlussVorher));
    expect(merkwert, isNotEmpty);

    // Danach plant der Jahresplan 2027, die Vorschau gilt 2028.
    await _modul(tester, 'Jahresplan');
    expect(find.text('Jahresplan 2027'), findsOneWidget);
    expect(find.text('2027 · Planjahr'), findsOneWidget);
    expect(find.text('2028 · Vorschau'), findsOneWidget);
    expect(find.text('2026 · Planjahr'), findsNothing);

    // Das Jahresblatt 2026 nimmt den Abschluss zurück.
    await _oeffneJahresblatt(tester, '2026');
    await _tippe(tester, find.text('Abschluss zurücknehmen'));
    expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
    await _tippe(tester, find.text('Zurücknehmen'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Jahresabschluss 2026'), findsOneWidget);

    final (planjahr, vorher, jahre) = await _lies(
      tester,
      () async => (
        await db.einstellung(Einstellung.planjahr),
        await db.einstellung(Einstellung.abschlussVorher),
        [for (final j in await db.select(db.jahre).get()) j.jahr],
      ),
    );
    expect((planjahr, vorher), ('2026', ''));
    expect(jahre, isNot(contains(2026)));

    // Der Jahresplan ist wieder beim Planjahr 2026 mit der Vorschau auf 2027.
    await _modul(tester, 'Jahresplan');
    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('2026 · Planjahr'), findsOneWidget);
    expect(find.text('2027 · Vorschau'), findsOneWidget);
    expect(find.text('2028 · Vorschau'), findsNothing);
    await _tippe(tester, find.text('2027 · Vorschau'));
    expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
    await beendeApp(tester);
  });
}
