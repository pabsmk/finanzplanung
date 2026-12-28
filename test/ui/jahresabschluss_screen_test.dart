import 'dart:async';

import 'package:drift/drift.dart' hide isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/kategorienjahre.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/baufinanzierung/verlauf_diagramm.dart' show achsenmaximum;
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_screen.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahre_diagramme.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_screen.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'abrechnungen_daten.dart';
import 'bescheid_daten.dart';
import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'stand_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(tester, find.text('Jahresabschluss'));
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen der Kennzahlkarten: Bezeichnung → Wert.
Map<String, String> _zeilen(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

/// Das Band unter den Kennzahlen; in der Mehrjahresübersicht kann ein zweites folgen.
Hinweisband _hinweis(WidgetTester tester) =>
    tester.widgetList<Hinweisband>(find.byType(Hinweisband)).first;

/// Ein Text in der Tabelle – die Achsen der Diagramme tragen ähnliche Beträge.
Finder _inTabelle(String text) =>
    find.descendant(of: find.byType(Datentabelle), matching: find.text(text));

/// Ein Text in der Tabelle „Jahre“; sie steht vor der Tabelle der Kategorien.
Finder _inJahren(String text) =>
    find.descendant(of: find.byType(Datentabelle).first, matching: find.text(text));

/// Prüft, dass [ziel] ganz im sichtbaren Teil des Dialogs steht.
void _erwarteImBild(WidgetTester tester, Finder ziel) {
  final sichtbar = _sichtbar(tester);
  final stelle = tester.getRect(ziel);
  expect(stelle.top, greaterThanOrEqualTo(sichtbar.top));
  expect(stelle.bottom, lessThanOrEqualTo(sichtbar.bottom));
}

/// Der Ausschnitt, in dem der Inhalt des Dialogs rollt.
Rect _sichtbar(WidgetTester tester) => tester.getRect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView)).first,
    );

JahreCompanion _jahr(int jahr) => JahreCompanion.insert(
      jahr: Value(jahr),
      einnahmen: 60000,
      ausgaben: 45000,
      gesamtvermoegen: 30000,
      schulden: 10000,
    );

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('jahresabschluss') as Map<String, dynamic>;
  final planIst = soll['planIst'] as Map<String, dynamic>;
  final vermoegen = soll['vermoegen'] as Map<String, dynamic>;
  final weitere = soll['weitere'] as Map<String, dynamic>;
  final mehrjahre = soll['mehrjahre'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();
  double wert(String zeile, String spalte) => zahl((planIst[zeile] as Map)[spalte]);

  testWidgets('zeigt Plan und Ist, Vermögen und Jahreswerte der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(find.text('Jahresabschluss 2026'), findsOneWidget);
    final vorjahr = mappe.zeilen('tblJahre')[3];
    expect(vorjahr['Jahr'], 2025);
    expect(_kennzahlen(tester), [
      ('Monate mit Ist-Daten', '5 von 12', 'Vorgeschlagen: Plan'),
      (
        'Saldo laut Plan',
        euro(wert('saldo', 'plan')),
        'Ist bisher ${euro(wert('saldo', 'ist'))}',
      ),
      (
        'Nettovermögen',
        euro(zahl(vermoegen['netto'])),
        '${euroMitVorzeichen(zahl(vermoegen['netto']) - zahl(vorjahr['Nettovermögen']))} '
            'gegenüber 2025',
      ),
      // Eine von 16 Aufgaben der App; die Mappe zählt eine von elf.
      ('Checkliste', prozent(1 / 16), '1 von 16 Aufgaben erledigt'),
    ]);
    expect(euro(zahl(vermoegen['netto'])), startsWith('59.509,61'));

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.info);
    expect(
      hinweis.text,
      'Erst 5 von 12 Monaten haben Ist-Daten – vorgeschlagen ist deshalb der Plan.',
    );
    expect(hinweis.zusatz, 'Ab zwölf Monaten ist das Ist vorgeschlagen');
    expect(find.text('Vermögen und Schulden heute'), findsOneWidget);

    // Plan, Ist, Abweichung und Archivwert wie in den Zeilen 6–11 des Blatts.
    expect(find.text('Plan und Ist 2026'), findsOneWidget);
    for (final zeile in ['einnahmen', 'ausgaben', 'saldo']) {
      expect(find.text(euro(wert(zeile, 'plan'))), findsAtLeastNWidgets(1), reason: zeile);
      expect(find.text(euro(wert(zeile, 'ist'))), findsOneWidget, reason: zeile);
      expect(
        find.text(euroMitVorzeichen(wert(zeile, 'abweichung'))),
        findsOneWidget,
        reason: zeile,
      );
    }
    expect(find.text('Einmalige Posten (Guthaben / Nachzahlungen)'), findsOneWidget);
    // Die einzige Abrechnung der Mappe ist die Nebenkosten-Nachzahlung: Plan, Archivwert und
    // die Zeile „Nebenkosten“ zeigen denselben Betrag.
    expect(find.text(euro(wert('abrechnungen', 'plan'))), findsNWidgets(3));
    expect(wert('abrechnungen', 'plan'), zahl(weitere['nebenkosten']));
    expect(find.text(prozent(wert('sparquote', 'plan'), nachkommastellen: 1)), findsNWidgets(2));
    expect(find.text(prozent(wert('sparquote', 'ist'), nachkommastellen: 1)), findsOneWidget);
    final quote = wert('sparquote', 'abweichung');
    expect(
      find.text('${quote > 0 ? '+' : ''}${prozent(quote, nachkommastellen: 1)}-Pkt.'),
      findsOneWidget,
    );
    // Der Kontostand hat weder Ist noch Abweichung.
    expect(find.text(euro(wert('kontostand', 'plan'))), findsNWidgets(2));
    expect(euro(wert('kontostand', 'plan')), startsWith('34.205,15'));

    expect(_zeilen(tester), {
      'Gesamtvermögen': euro(zahl(vermoegen['gesamt'])),
      'davon liquide': euro(zahl(vermoegen['liquide'])),
      'Schulden (Restschuld Kredite)': euro(zahl(vermoegen['schulden'])),
      'Nettovermögen': euro(zahl(vermoegen['netto'])),
      'Zinskosten Kredite im Planjahr': euro(zahl(weitere['zinskosten'])),
      'Tilgung Kredite im Planjahr': euro(zahl(weitere['tilgung'])),
      // Die Erstattung aus dem Modul Steuer (Testfall 6), die Beiträge aus den Verträgen.
      'Steuer: Erstattung (+) / Nachzahlung (–)': euroMitVorzeichen(zahl(weitere['steuer'])),
      'Nebenkosten: Guthaben (+) / Nachzahlung (–)':
          euroMitVorzeichen(zahl(weitere['nebenkosten'])),
      'Versicherungsbeiträge im Jahr': euro(zahl(weitere['versicherungen'])),
      'Auf Sparziele angespart': euro(zahl(weitere['sparziele'])),
    });
    await beendeApp(tester);
  });

  testWidgets('die Mehrjahresübersicht rechnet wie das Blatt der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Mehrjahresübersicht');

    expect(find.text('Plan und Ist 2026'), findsNothing);
    expect(find.byType(EinnahmenAusgabenDiagramm), findsOneWidget);
    expect(find.byType(VermoegenDiagramm), findsOneWidget);
    expect(find.text('4 archivierte Jahre und das laufende Planjahr'), findsOneWidget);
    expect(tester.widgetList<StatusChip>(find.byType(StatusChip)).map((c) => c.text), ['laufend']);

    final jahre = mappe.zeilen('tblJahre');
    expect(jahre, hasLength(5));
    for (final z in jahre) {
      final grund = 'Jahr ${z['Jahr']}';
      expect(find.text('${z['Jahr']}'), findsAtLeastNWidgets(1), reason: grund);
      for (final spalte in ['Einnahmen', 'Ausgaben', 'Saldo', 'Gesamtvermögen', 'Nettovermögen']) {
        expect(find.text(euroGanz(zahl(z[spalte]))), findsAtLeastNWidgets(1),
            reason: '$grund $spalte');
      }
      expect(
        find.text(prozent(zahl(z['Sparquote']), nachkommastellen: 1)),
        findsAtLeastNWidgets(1),
        reason: grund,
      );
      final delta = z['Δ Nettovermögen'];
      if (delta != null) {
        expect(
          find.text('${zahl(delta) > 0 ? '+' : ''}${euroGanz(zahl(delta))}'),
          findsOneWidget,
          reason: grund,
        );
      }
    }

    // Die Kennzahlen R5–R16; die Steuer des laufenden Jahres kommt aus dem Modul Steuer.
    String anteil(String name) => prozent(zahl(mehrjahre[name]), nachkommastellen: 2);
    expect(_zeilen(tester), {
      'Durchschnittliche Sparquote': prozent(zahl(mehrjahre['sparquote']), nachkommastellen: 1),
      'Einkommenswachstum pro Jahr': anteil('einkommenswachstum'),
      'Ausgabenwachstum pro Jahr': anteil('ausgabenwachstum'),
      'Inflation (Annahme)': anteil('inflation'),
      'Reales Einkommenswachstum pro Jahr': anteil('realesEinkommenswachstum'),
      'Wachsen die Ausgaben schneller als die Einnahmen?': 'Nein',
      'Zuwachs des Nettovermögens': euroMitVorzeichen(zahl(mehrjahre['nettoZuwachs'])),
      'Wachstum des Nettovermögens pro Jahr': anteil('nettoWachstum'),
      'Bestes Jahr (höchster Saldo)': '${mehrjahre['bestesJahr']}',
      'Summe Steuer: Erstattung (+) / Nachzahlung (–)': euro(zahl(mehrjahre['summeSteuer'])),
      'Summe Zinskosten Kredite': euro(zahl(mehrjahre['summeZinskosten'])),
    });
    expect(find.text('Entwicklung ${mehrjahre['zeitraum']}'), findsOneWidget);
    expect(mehrjahre['ausgabenSchneller'], contains('Nein'));
    expect(euro(zahl(mehrjahre['summeSteuer'])), startsWith('14.631,25'));

    // Das laufende Jahr führt zurück zum Abschluss.
    await _tippe(tester, find.widgetWithText(StatusChip, 'laufend'));
    expect(find.text('Plan und Ist 2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Jahr nachtragen“ nimmt höchstens 15 Stellen vor dem Komma, die Übersicht '
      'zeichnet weiter', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Mehrjahresübersicht');
    await _tippe(tester, find.text('Jahr nachtragen'));
    await tester.enterText(_feld('Jahr'), '2025');
    const ohneMinus = [
      'Zinskosten Kredite',
      'Einnahmen',
      'Ausgaben',
      'Gesamtvermögen',
      'Schulden',
    ];
    const mitMinus = [
      'Steuer: Erstattung (+)',
      'Nebenkosten: Guthaben (+)',
      'Kontostand 31.12. laut Auszug',
      'Anfangssaldo 01.01.',
    ];
    for (final zahl in ['1${'0' * 15}', '9' * 64, '9' * 307, '9' * 320]) {
      for (final (felder, minus) in [(ohneMinus, ''), (mitMinus, '-')]) {
        for (final feld in felder) {
          await tester.enterText(_feld(feld), '$minus$zahl');
        }
      }
      await _tippe(tester, find.text('Speichern'));
      expect(
        find.text('Die Zahl ist zu groß'),
        findsNWidgets(ohneMinus.length + mitMinus.length),
        reason: '${zahl.length} Stellen',
      );
    }
    expect(await tester.runAsync(() => db.select(db.jahre).get()), isEmpty);

    for (final feld in [...ohneMinus, ...mitMinus]) {
      await tester.enterText(_feld(feld), '999.999.999.999.999');
    }
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Jahr nachtragen'), findsOneWidget);
    expect(find.byType(EinnahmenAusgabenDiagramm), findsOneWidget);
    expect(find.text('nicht lesbar'), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  test('die Betragsachse der Diagramme hat auch bei sehr großen Beträgen ihren Höchstwert', () {
    expect(achsenmaximum(280000), 300000);
    for (final wert in [1e18, 1e19, 1e25, 1e64, 1e100, 1e300]) {
      expect(achsenmaximum(wert), inInclusiveRange(wert, wert * 1.5), reason: '$wert');
    }
  });

  // Über die Eingabe entsteht so ein Betrag nicht mehr; in älteren Daten kann er stehen.
  testWidgets('die Übersicht zeichnet auch ein Jahr mit Beträgen aus mehr als 64 Stellen',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) => db.into(db.jahre).insert(_jahr(2025).copyWith(
            einnahmen: const Value(1e64),
            ausgaben: const Value(1e64),
            gesamtvermoegen: const Value(1e100),
            schulden: const Value(1e100),
          )),
    );
    await _oeffne(tester, 'Mehrjahresübersicht');
    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.byType(EinnahmenAusgabenDiagramm), findsOneWidget);
    expect(find.byType(VermoegenDiagramm), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Jahre nachtragen, ändern und löschen', (tester) async {
    await starteApp(tester);
    await _oeffne(tester, 'Mehrjahresübersicht');

    // Ohne Daten gibt es nur das laufende Jahr und noch keine Diagramme.
    expect(find.text('Nur das laufende Planjahr'), findsOneWidget);
    expect(find.byType(EinnahmenAusgabenDiagramm), findsNothing);
    expect(_hinweis(tester).text, startsWith('Noch kein Monat hat Ist-Daten'));
    expect(
      find.textContaining('In der Tabelle „Jahre“ steht bisher nur ein Jahr.'),
      findsOneWidget,
    );
    expect(_zeilen(tester)['Einkommenswachstum pro Jahr'], '–');

    await _tippe(tester, find.text('Jahr nachtragen'));
    expect(find.text('Löschen'), findsNothing);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Jahr von 1990 bis 2100'), findsOneWidget);
    expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(4));

    await tester.enterText(_feld('Jahr'), '2025');
    await tester.enterText(_feld('Einnahmen'), '60000');
    await tester.enterText(_feld('Ausgaben'), '45000');
    await tester.enterText(_feld('Gesamtvermögen'), '30000');
    await tester.enterText(_feld('Schulden'), '-1');
    await tester.enterText(_feld('Nebenkosten: Guthaben (+)'), '-180,50');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(_feld('Schulden'), '10000');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('1 archiviertes Jahr und das laufende Planjahr'), findsOneWidget);
    expect(find.byType(VermoegenDiagramm), findsOneWidget);
    expect(
      find.textContaining('In der Tabelle „Jahre“ steht bisher nur ein Jahr.'),
      findsNothing,
    );
    expect(_inTabelle(euroGanz(60000)), findsOneWidget);
    expect(_inTabelle(euroGanz(15000)), findsOneWidget);
    expect(_inTabelle(prozent(0.25, nachkommastellen: 1)), findsOneWidget);
    expect(_inTabelle(euroGanz(-180.5)), findsOneWidget);
    expect(_zeilen(tester)['Bestes Jahr (höchster Saldo)'], '2025');
    // Vom Vorjahr mit 20.000 € netto auf 0 € im leeren Planjahr.
    expect(_zeilen(tester)['Zuwachs des Nettovermögens'], euro(-20000));

    // Ein zweites Jahr; dasselbe Jahr noch einmal geht nicht.
    await _tippe(tester, find.text('Jahr nachtragen'));
    for (final (feld, eingabe) in const [
      ('Jahr', '2025'),
      ('Einnahmen', '50000'),
      ('Ausgaben', '40000'),
      ('Gesamtvermögen', '20000'),
      ('Schulden', '0'),
    ]) {
      await tester.enterText(_feld(feld), eingabe);
    }
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Für 2025 gibt es schon eine Zeile'), findsOneWidget);
    await tester.enterText(_feld('Jahr'), '2024');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('2 archivierte Jahre und das laufende Planjahr'), findsOneWidget);

    // Ändern: Ein Klick öffnet das Jahresblatt, „Bearbeiten …“ den Dialog mit den
    // gespeicherten Werten.
    await _tippe(tester, _inTabelle('2025'));
    expect(find.text('Jahresblatt 2025'), findsOneWidget);
    await _tippe(tester, find.text('Bearbeiten …'));
    expect(find.text('Jahresblatt 2025'), findsNothing);
    expect(find.text('Jahr bearbeiten'), findsOneWidget);
    expect(tester.widget<TextFormField>(_feld('Nebenkosten: Guthaben (+)')).controller!.text,
        '-180,50');
    await tester.enterText(_feld('Einnahmen'), '64000');
    await tester.enterText(_feld('Notiz'), 'Bonus');
    await _tippe(tester, find.text('Speichern'));
    expect(_inTabelle(euroGanz(64000)), findsOneWidget);
    expect(_inTabelle(euroGanz(60000)), findsNothing);

    // Löschen fragt nach.
    await _tippe(tester, _inTabelle('2024'));
    expect(find.text('Jahresblatt 2024'), findsOneWidget);
    await _tippe(tester, find.text('Bearbeiten …'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Jahr 2024 löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('1 archiviertes Jahr und das laufende Planjahr'), findsOneWidget);
    expect(_inTabelle(euroGanz(50000)), findsNothing);
    await beendeApp(tester);
  });

  group('Jahr bearbeiten im niedrigen Fenster', () {
    /// Öffnet das Jahr 2024 neben 2025 und rollt zu „Speichern“ hinunter.
    Future<AppDatenbank> oeffne(WidgetTester tester, Map<String, String> eingaben) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.jahre).insert(_jahr(2024));
        await db.into(db.jahre).insert(_jahr(2025));
      });
      await _oeffne(tester, 'Mehrjahresübersicht');
      await _tippe(tester, _inJahren('2024'));
      await _tippe(tester, find.text('Bearbeiten …'));
      for (final MapEntry(key: feld, value: text) in eingaben.entries) {
        await tester.enterText(_feld(feld), text);
      }
      tester.view.physicalSize = const Size(1100, 460);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Speichern'));
      await tester.pumpAndSettle();
      return db;
    }

    Future<List<int>> jahre(WidgetTester tester, AppDatenbank db) async => [
          for (final z in (await tester.runAsync(() => db.select(db.jahre).get()))!) z.jahr,
        ];

    testWidgets('mit vergebenem Jahr rollt der Dialog zum Feld „Jahr“', (tester) async {
      final db = await oeffne(tester, {'Jahr': '2025'});
      expect(tester.getRect(_feld('Jahr')).bottom, lessThan(_sichtbar(tester).top));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      _erwarteImBild(tester, _feld('Jahr'));
      final fehler = find.text('Für 2025 gibt es schon eine Zeile');
      _erwarteImBild(tester, fehler);
      expect(tester.renderObject<RenderParagraph>(fehler).didExceedMaxLines, isFalse);
      expect(await jahre(tester, db), [2024, 2025]);

      await tester.enterText(_feld('Jahr'), '2023');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(await jahre(tester, db), unorderedEquals([2023, 2025]));
      await beendeApp(tester);
    });

    testWidgets('mit leeren Pflichtfeldern rollt der Dialog zum obersten', (tester) async {
      await oeffne(tester, {'Schulden': '', 'Einnahmen': ''});
      expect(tester.getRect(_feld('Einnahmen')).top, lessThan(_sichtbar(tester).top));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(2));
      _erwarteImBild(tester, _feld('Einnahmen'));
      _erwarteImBild(tester, find.text('Bitte eine Zahl angeben').first);
      await beendeApp(tester);
    });

    testWidgets('der längste Hilfetext unter einem Betrag ist ganz zu lesen', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) => db.into(db.jahre).insert(_jahr(2024).copyWith(
              steuerErgebnis: const Value(820),
              steuerVorlaeufig: const Value(true),
              nebenkostenErgebnis: const Value(10),
              nebenkostenVorlaeufig: const Value(true),
            )),
      );
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffne(tester, 'Mehrjahresübersicht');
      await _tippe(tester, _inJahren('2024'));
      await _tippe(tester, find.text('Bearbeiten …'));
      for (final text in [
        'Nachzahlung mit Minus · vorläufig – den Bescheid trägst du im Jahresblatt ein',
        'Nachzahlung mit Minus · vorläufig – die Abrechnung trägst du im Jahresblatt ein',
      ]) {
        final hilfe = find.descendant(of: find.byType(Dialog), matching: find.text(text));
        expect(tester.renderObject<RenderParagraph>(hilfe).didExceedMaxLines, isFalse);
        expect(tester.widget<Text>(hilfe).maxLines, 4);
      }
      await beendeApp(tester);
    });

    testWidgets('ein negativer Betrag nennt seinen Fehler ungekürzt', (tester) async {
      await oeffne(tester, {'Einnahmen': '-5'});
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      final fehler = find.text('Der Wert darf nicht negativ sein');
      _erwarteImBild(tester, _feld('Einnahmen'));
      _erwarteImBild(tester, fehler);
      expect(tester.renderObject<RenderParagraph>(fehler).didExceedMaxLines, isFalse);
      await beendeApp(tester);
    });

    testWidgets('der nächste Versuch nimmt die alte Meldung weg, auch mit leerem Feld',
        (tester) async {
      final db = await oeffne(tester, {});
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre BEFORE UPDATE ON jahre '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      await _tippe(tester, find.text('Speichern'));
      final meldung = find.textContaining('Das Jahr konnte nicht gespeichert werden. (');
      expect(meldung, findsOneWidget);
      await tester.enterText(_feld('Einnahmen'), '');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      expect(meldung, findsNothing);
      await beendeApp(tester);
    });
  });

  testWidgets('die Checkliste lässt sich abhaken, zurücksetzen und führt in die Module',
      (tester) async {
    await starteApp(tester);
    await _oeffne(tester, 'Checkliste');

    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    // Ohne Zähler, Kredite und Vermögen blendet die Liste vier Aufgaben aus.
    expect(find.text('0 von 12 erledigt'), findsOneWidget);
    expect(find.text('Vor dem Abschluss'), findsOneWidget);
    expect(find.text('Nach dem Abschluss'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(12));
    expect(
      find.text('4 Aufgaben ausgeblendet: keine Zähler, keine Kredite, nichts im Vermögen'),
      findsOneWidget,
    );
    // Die alten einmaligen Posten gehören zum alten Jahr – die Checkliste rät
    // nicht, sie zu löschen.
    expect(find.text('Einmalige Posten: erwartete fürs neue Jahr eintragen'), findsOneWidget);
    expect(
      find.text('z. B. Nebenkosten oder Strom. Eine Steuererstattung oder -nachzahlung legst du '
          'mit dem Bescheid im Modul Steuer an. Die alten Posten stehen lassen, sie gehören zum '
          'alten Jahr.'),
      findsOneWidget,
    );
    final zuruecksetzen = find.widgetWithText(TextButton, 'Zurücksetzen');
    expect(tester.widget<TextButton>(zuruecksetzen).onPressed, isNull);

    await _tippe(tester, find.text('Freistellungsauftrag prüfen'));
    await _tippe(tester, find.text('Budgets für das neue Jahr festlegen'));
    expect(find.text('2 von 12 erledigt'), findsOneWidget);
    expect(_kennzahlen(tester).last, ('Checkliste', prozent(2 / 12), '2 von 12 Aufgaben erledigt'));
    expect(
      tester.widgetList<Checkbox>(find.byType(Checkbox)).where((c) => c.value == true),
      hasLength(2),
    );

    // Ein zweiter Klick nimmt den Haken wieder weg.
    await _tippe(tester, find.text('Budgets für das neue Jahr festlegen'));
    expect(find.text('1 von 12 erledigt'), findsOneWidget);

    // Der Name des Moduls führt dorthin; die Haken bleiben.
    await _tippe(tester, find.widgetWithText(TextButton, 'Haushaltsbuch'));
    expect(find.byType(HaushaltsbuchScreen), findsOneWidget);
    expect(find.byType(JahresabschlussScreen), findsNothing);
    await _oeffne(tester, 'Checkliste');
    expect(find.text('1 von 12 erledigt'), findsOneWidget);

    await _tippe(tester, zuruecksetzen);
    expect(find.text('Checkliste zurücksetzen?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('1 von 12 erledigt'), findsOneWidget);
    await _tippe(tester, zuruecksetzen);
    await _tippe(tester, find.text('Zurücksetzen').last);
    expect(find.text('0 von 12 erledigt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Abrechnung zum Übernehmen kommt die Meldung gleich nach dem Abschluss',
      (tester) async {
    await starteApp(tester);
    await _oeffne(tester);
    await _tippe(tester, find.text('Jahr abschließen'));
    await _tippe(tester, find.text('Jahr abschließen').last);

    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027. Zurücknehmen kannst du '
          'den Abschluss im Jahresblatt 2026.'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('Jahr abschließen archiviert die Werte und wechselt das Planjahr', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    await _oeffne(tester);

    await _tippe(tester, find.text('Jahr abschließen'));
    expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
    expect(find.textContaining('Es werden keine Daten gelöscht.'), findsOneWidget);
    // Am 03.12.2026 gibt es noch keinen Stand zum 31.12.
    expect(
      find.text(
        'Das Jahr 2026 ist noch nicht zu Ende. Schließt du jetzt ab, gehen Vermögen und '
        'Schulden von heute ins Archiv, und die App hält den Stand zum 31.12. nicht mehr von '
        'selbst fest.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Einnahmen und Ausgaben laut Plan, einmalige Posten eingerechnet. Vorgeschlagen: Plan – '
        'erst 5 von 12 Monaten haben Ist-Daten.',
      ),
      findsOneWidget,
    );
    // Die Zeile „laufend“ der Mehrjahresübersicht geht ins Archiv.
    final laufend = mappe.zeilen('tblJahre').last;
    final dialog = find.byType(Dialog);
    Finder imDialog(String text) => find.descendant(of: dialog, matching: find.text(text));
    String feldText(String bezeichnung) =>
        tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;
    expect(feldText('Einnahmen'), zahlText(zahl(laufend['Einnahmen'])));
    expect(feldText('Ausgaben'), zahlText(zahl(laufend['Ausgaben'])));
    expect(imDialog(euro(zahl(laufend['Schulden']))), findsOneWidget);
    // Die Abrechnung der Mappe gilt für 2025 und ist nicht das Ergebnis 2026 – anders als in
    // der Mappe bleibt das Feld leer.
    expect(feldText('Nebenkosten: Guthaben (+)'), isEmpty);
    expect(
      imDialog('Die erfasste Abrechnung gilt für 01.01.2025–31.12.2025 – das Ergebnis für '
          '2026 trägst du später im Jahresblatt ein.'),
      findsOneWidget,
    );

    // Vorbelegt ist der Kontostand zum Jahresende laut Plan.
    final anfangssaldo = _feld('Anfangssaldo Girokonto 2027');
    expect(
      tester.widget<TextFormField>(anfangssaldo).controller!.text,
      zahlText(wert('kontostand', 'plan')),
    );
    await tester.enterText(anfangssaldo, '');
    await tester.enterText(_feld('Steuer: Erstattung (+)'), 'viel');
    await _tippe(tester, find.text('Jahr abschließen').last);
    expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(2));

    await tester.enterText(anfangssaldo, '30.000');
    await tester.enterText(_feld('Steuer: Erstattung (+)'), '4.621,25');
    await tester.enterText(_feld('Notiz'), 'Erster Abschluss');
    await _tippe(tester, find.text('Jahr abschließen').last);

    // Danach schlägt die App die einmaligen Posten 2026 für 2027 vor: die Nebenkostenabrechnung
    // angekreuzt, die Kfz-Steuer-Nachforderung nicht – sie zählt nicht im Plan.
    expect(find.text('Jahr 2026 abschließen'), findsNothing);
    expect(find.text('Einmalige Posten ins Jahr 2027 übernehmen'), findsOneWidget);
    Checkbox kaestchen(String name) => tester.widget<Checkbox>(find.descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first,
          matching: find.byType(Checkbox),
        ));
    expect(kaestchen('Nebenkostenabrechnung').value, isTrue);
    expect(kaestchen('Kfz-Steuer-Nachforderung (Beispiel)').value, isFalse);
    expect(find.textContaining('14.11.2026 → 14.11.2027'), findsOneWidget);
    // Die Meldung zum Abschluss wartet, bis dieser Dialog geschlossen ist – sonst liefe sie
    // ungelesen hinter ihm ab.
    expect(find.textContaining('Jahr 2026 abgeschlossen'), findsNothing);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027. Zurücknehmen kannst du '
          'den Abschluss im Jahresblatt 2026.'),
      findsOneWidget,
    );
    expect(find.text('Jahresabschluss 2027'), findsOneWidget);
    // Die Checkliste bleibt beim abgeschlossenen Jahr: Jetzt stehen die Aufgaben danach an.
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    expect(find.text('1 von 16 erledigt'), findsOneWidget);

    final (zeile, planjahr, saldo, anzahl) = (await tester.runAsync(() async => (
          await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle(),
          await db.einstellung(Einstellung.planjahr),
          await db.einstellung(Einstellung.anfangssaldo),
          (await db.select(db.buchungen).get()).length,
        )))!;
    expect(zeile.einnahmen, closeTo(zahl(laufend['Einnahmen']), 1e-6));
    expect(zeile.ausgaben, closeTo(zahl(laufend['Ausgaben']), 1e-6));
    expect(zeile.gesamtvermoegen, zahl(laufend['Gesamtvermögen']));
    expect(zeile.schulden, zahl(laufend['Schulden']));
    expect(zeile.zinskosten, closeTo(zahl(laufend['Zinskosten']), 1e-6));
    // Bewusst anders als die Mappe: Die Abrechnung 2025 ist nicht das Ergebnis 2026, es steht
    // noch aus.
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (null, true));
    expect((zeile.steuerErgebnis, zeile.notiz), (4621.25, 'Erster Abschluss'));
    expect((planjahr, double.parse(saldo)), ('2027', 30000));
    // Nichts wurde gelöscht.
    expect(anzahl, buchungen);

    // Mit der Steuer des Jahres 2026 stimmt jetzt auch die Summe der Mappe.
    await _tippe(tester, _chip('Mehrjahresübersicht'));
    expect(find.text('5 archivierte Jahre und das laufende Planjahr'), findsOneWidget);
    expect(find.text('Entwicklung 2022–2027'), findsOneWidget);
    final summeSteuer = _zeilen(tester)['Summe Steuer: Erstattung (+) / Nachzahlung (–)'];
    expect(summeSteuer, euro(zahl(mehrjahre['summeSteuer'])));

    // 2026 wartet auf Bescheid und Nebenkostenabrechnung: Marke mit Hinweis, beide Ergebnisse
    // in Warnfarbe, das fehlende als „offen“.
    final marke = find.widgetWithText(StatusChip, 'vorläufig');
    expect(marke, findsOneWidget);
    expect(
      tester.widget<Tooltip>(find.ancestor(of: marke, matching: find.byType(Tooltip))).message,
      'Steuer: Bescheid fehlt noch · Nebenkosten: Abrechnung fehlt noch',
    );
    Color? farbe(String text) => tester.widget<Text>(_inTabelle(text)).style?.color;
    expect(farbe('offen'), AppFarben.statusWarnung);
    expect(farbe(euroGanz(4621.25)), AppFarben.statusWarnung);

    // Jahresplan und Dashboard rechnen für das neue Jahr.
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Stichtag 03.12.2026 · Planjahr 2027'), findsOneWidget);
    expect(find.text('Jahreswechsel 2026/2027: Checkliste erledigt'), findsOneWidget);

    // Ein Klick auf die Zeile öffnet das Jahresblatt; von dort geht es weiter.
    await _oeffne(tester, 'Mehrjahresübersicht');
    await _tippe(tester, _inJahren('2026'));
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    await _tippe(tester, find.text('Aus dem Ist neu berechnen'));
    expect(find.text('Jahresblatt 2026'), findsNothing);
    expect(find.text('2026 aus dem Ist neu berechnen'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);

    await _tippe(tester, _inJahren('2026'));
    await _tippe(tester, find.text('Abschluss zurücknehmen'));
    expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
    await _tippe(tester, find.text('Zurücknehmen'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Jahresabschluss 2026'), findsOneWidget);
    expect(await tester.runAsync(() => db.einstellung(Einstellung.planjahr)), '2026');
    await beendeApp(tester);
  });

  testWidgets('ein schon archiviertes Planjahr gilt in der Übersicht und warnt', (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await db.into(db.jahre).insert(_jahr(2025));
        await db.into(db.jahre).insert(_jahr(2026));
        await db.setzeEinstellung(Einstellung.checklisteJahr, '2025');
      },
    );
    await _oeffne(tester);

    final hinweis = _hinweis(tester);
    expect(hinweis.typ, StatusTyp.warnung);
    expect(hinweis.text, startsWith('Für 2026 gibt es schon archivierte Werte'));
    expect(_kennzahlen(tester)[2].$3, '${euro(-20000)} gegenüber 2025');

    await _tippe(tester, _chip('Mehrjahresübersicht'));
    expect(find.text('2 archivierte Jahre'), findsOneWidget);
    expect(find.byType(StatusChip), findsNothing);
    expect(_inTabelle(euroGanz(60000)), findsNWidgets(2));

    // Die Liste eines früheren Jahres lässt sich auch ohne Haken neu beginnen.
    await _tippe(tester, _chip('Checkliste'));
    expect(find.text('Checkliste Jahreswechsel 2025/2026'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(TextButton, 'Zurücksetzen'));
    expect(find.textContaining('Jahreswechsel 2026/2027.'), findsOneWidget);
    await _tippe(tester, find.text('Zurücksetzen').last);
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('alle Bereiche passen auch in ein schmaleres Fenster', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Mehrjahresübersicht');

    // Ein Überlauf einer Zelle ließe den Test scheitern.
    for (final breite in [1424.0, 1200.0, 1000.0]) {
      // 1424 × 921 ist der Inhalt des App-Fensters in Standardgröße.
      tester.view.physicalSize = Size(breite, 921);
      await tester.pumpAndSettle();
      expect(_inJahren('2026'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Datentabelle).first, matching: find.text('laufend')),
        findsOneWidget,
      );
    }
    // Auch die beiden anderen Bereiche kommen mit der schmalen Breite zurecht.
    await _tippe(tester, _chip('Checkliste'));
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    await _tippe(tester, _chip('Abschluss'));
    expect(find.text('Plan und Ist 2026'), findsOneWidget);

    await beendeApp(tester);
  });

  testWidgets('bei 1100 × 700 rollt die Tabelle „Jahre“ quer, ihr Kopf bleibt stehen',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffne(tester, 'Mehrjahresübersicht');

    final zelle = _inJahren('2026');
    await tester.ensureVisible(zelle);
    await tester.pumpAndSettle();
    final karte = find.ancestor(of: zelle, matching: find.byType(Card)).first;
    expect(tester.getSize(karte).width, lessThan(1104));

    final titel = _inJahren('Jahre');
    final nachtragen = find.text('Jahr nachtragen');
    final titelOben = tester.getTopLeft(titel);
    final nachtragenOben = tester.getTopLeft(nachtragen);
    final zelleLinks = tester.getTopLeft(zelle).dx;
    await tester.drag(zelle, const Offset(-300, 0));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(titel), titelOben);
    expect(tester.getTopLeft(nachtragen), nachtragenOben);
    expect(tester.getTopLeft(zelle).dx, lessThan(zelleLinks));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Enter schließt das Jahr nicht ab', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Jahr abschließen'));
    await tester.enterText(_feld('Notiz'), 'Erster Abschluss');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
    final (jahre, planjahr, vorher) = (await tester.runAsync(() async => (
          await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).get(),
          await db.einstellung(Einstellung.planjahr),
          await db.einstellung(Einstellung.abschlussVorher),
        )))!;
    expect(jahre, isEmpty);
    expect(planjahr, '2026');
    // Nichts zum Zurücknehmen gemerkt.
    expect(vorher, '');
    await beendeApp(tester);
  });

  for (final (monate, vorschlag, typ, band) in [
    (
      0,
      'Plan',
      StatusTyp.info,
      'Noch kein Monat hat Ist-Daten – vorgeschlagen ist deshalb der Plan.',
    ),
    (
      1,
      'Plan',
      StatusTyp.info,
      'Erst 1 von 12 Monaten hat Ist-Daten – vorgeschlagen ist deshalb der Plan.',
    ),
    (
      12,
      'Ist',
      StatusTyp.positiv,
      'Alle zwölf Monate haben Ist-Daten – vorgeschlagen ist das Ist.',
    ),
  ]) {
    testWidgets('mit $monate Monaten Ist-Daten sagt das Band, was vorgeschlagen ist',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                bezeichnung: 'Gehalt',
                kategorie: 'Gehalt',
                betrag: 3000,
                intervall: 'monatlich',
              ));
          for (var m = 1; m <= monate; m++) {
            await db.into(db.buchungen).insert(BuchungenCompanion.insert(
                  datum: DateTime.utc(2026, m, 5),
                  beschreibung: 'Gehalt',
                  kategorie: 'Gehalt',
                  typ: 'Einnahme',
                  betrag: 3000,
                ));
          }
        },
      );
      await _oeffne(tester);

      expect(
        _kennzahlen(tester).first,
        ('Monate mit Ist-Daten', '$monate von 12', 'Vorgeschlagen: $vorschlag'),
      );
      final hinweis = _hinweis(tester);
      expect((hinweis.typ, hinweis.text), (typ, band));
      await beendeApp(tester);
    });
  }

  testWidgets('eine Abrechnung ohne Kosten gilt nicht als „keine Abrechnung erfasst“',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) => db.into(db.nebenkostenpositionen).insert(
            NebenkostenpositionenCompanion.insert(
              kostenart: 'Grundsteuer',
              schluessel: 'Direkt / Verbrauch',
              eckdatenId: const Value(1),
            ),
          ),
    );
    await _oeffne(tester);
    for (final breite in [1440.0, 1100.0, 1000.0]) {
      tester.view.physicalSize = Size(breite, 700);
      await tester.pumpAndSettle();
      expect(find.text('offen – Kosten der Abrechnung fehlen noch'), findsOneWidget);
    }
    expect(find.text('keine Abrechnung erfasst'), findsNothing);
    await beendeApp(tester);
  });

  for (final (fall, abrechnungen, kaputt, bezeichnung, wert) in [
    (
      'eine Abrechnung',
      [(2026, -50.0)],
      null,
      'Nebenkosten: Guthaben (+) / Nachzahlung (–)',
      euroMitVorzeichen(-50),
    ),
    (
      'zwei im Jahr',
      [(2026, -50.0), (2026, 20.0)],
      null,
      'Nebenkosten 2026 (2 Abrechnungen): Guthaben\u00A0(+)\u00A0/ Nachzahlung\u00A0(–)',
      euroMitVorzeichen(-30),
    ),
    (
      'drei im Bestand, eine im Jahr',
      [(2026, -50.0), (2025, 20.0), (2024, 30.0)],
      null,
      'Nebenkosten 2026: Guthaben\u00A0(+)\u00A0/ Nachzahlung\u00A0(–)',
      euroMitVorzeichen(-50),
    ),
    (
      'eine von zweien nicht lesbar',
      [(2026, -50.0), (2026, 20.0)],
      2,
      'Nebenkosten 2026 (1 von 2 Abrechnungen): '
          'Guthaben\u00A0(+)\u00A0/ Nachzahlung\u00A0(–)',
      euroMitVorzeichen(-50),
    ),
    (
      'beide ohne Ergebnis',
      [(2026, null), (2026, null)],
      null,
      'Nebenkosten: Guthaben (+) / Nachzahlung (–)',
      'offen – bei 2 Abrechnungen fehlt das Ergebnis',
    ),
  ]) {
    testWidgets('Jahreswerte, Nebenkosten: $fall', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        for (final (i, (jahr, laut)) in abrechnungen.indexed) {
          await trageAbrechnungEin(db, i + 1, wohnung: 1, jahr: jahr, laut: laut);
        }
        if (kaputt != null) {
          await db.customStatement(
            "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = $kaputt",
          );
        }
      });
      await _oeffne(tester);
      for (final breite in [1440.0, 1100.0]) {
        tester.view.physicalSize = Size(breite, 700);
        await tester.pumpAndSettle();
        final zeile = find.ancestor(
          of: find.text(bezeichnung),
          matching: find.byType(Kennzahlzeile),
        );
        expect(find.descendant(of: zeile, matching: find.text(wert)), findsOneWidget);
      }
      await beendeApp(tester);
    });
  }

  testWidgets('ohne Steuerangaben passen die Karten des Abschlusses in ein schmales Fenster',
      (tester) async {
    await starteApp(tester, vorbereiten: legeStandDatenAn);
    await _oeffne(tester);
    expect(find.text('offen – noch keine Angaben im Modul Steuer'), findsOneWidget);

    // Ein Überlauf einer Kennzahlzeile ließe den Test scheitern.
    for (final breite in [1424.0, 1200.0, 1024.0, 1000.0]) {
      tester.view.physicalSize = Size(breite, 921);
      await tester.pumpAndSettle();
      final vermoegen = tester.getTopLeft(find.text('Vermögen und Schulden heute'));
      final weitere = tester.getTopLeft(find.text('Weitere Jahreswerte'));
      // Schmal stehen die Karten untereinander, sonst nebeneinander.
      expect(weitere.dy > vermoegen.dy, breite < 1100, reason: '$breite');
    }
    await beendeApp(tester);
  });

  for (final zwei in [false, true]) {
    testWidgets(
        'gibt es ${zwei ? 'für beide' : 'für das Planjahr'} keine Erklärung, steht das da und '
        'nicht 0,00 €', (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await db.setzeEinstellung(Einstellung.planjahr, '2026');
          await (zwei ? zweiErklaerungen(db) : eineErklaerung(db));
          for (final person in zwei
              ? [Belegperson.person1, Belegperson.person2]
              : [Belegperson.gemeinsam]) {
            await keineErklaerung(db, person);
          }
        },
      );
      await klappeHinweiseAuf(tester);
      expect(hinweisChips(tester), contains('keine Erklärung'), reason: 'Startseite');
      await _oeffne(tester);
      expect(find.text('Jahresabschluss 2026'), findsOneWidget);
      expect(_zeilen(tester)['Steuer: Erstattung (+) / Nachzahlung (–)'], 'keine Erklärung');
      await beendeApp(tester);
    });
  }

  group('Steuerbescheide im Archivjahr', () {
    JahreCompanion vorlaeufig(int jahr) => _jahr(jahr).copyWith(
          steuerErgebnis: const Value(820),
          steuerSchaetzung: const Value(820),
          steuerVorlaeufig: const Value(true),
        );

    Future<JahrZeile> zeile(WidgetTester tester, AppDatenbank db, int jahr) async =>
        (await tester.runAsync(
          () => (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingle(),
        ))!;

    String tooltip(WidgetTester tester) => tester
        .widget<Tooltip>(find.ancestor(
          of: find.widgetWithText(StatusChip, 'vorläufig'),
          matching: find.byType(Tooltip),
        ))
        .message!;

    Finder rueckseite(String text) =>
        find.descendant(of: find.byType(Dialog), matching: find.text(text));

    bool speichernFrei(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed !=
        null;

    Future<void> bearbeiten(WidgetTester tester, int jahr) async {
      await _tippe(tester, _inJahren('$jahr'));
      await _tippe(tester, find.text('Bearbeiten …'));
      expect(find.text('Jahr bearbeiten'), findsOneWidget);
    }

    TextFormField steuerfeld(WidgetTester tester) =>
        tester.widget<TextFormField>(_feld('Steuer: Erstattung (+)'));

    testWidgets('der Tooltip nennt 1 von 2 Bescheiden, sobald einer da ist', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await zweiErklaerungen(db);
          await db.into(db.jahre).insert(
                vorlaeufig(2026).copyWith(nebenkostenVorlaeufig: const Value(true)),
              );
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      expect(tooltip(tester), 'Steuer: Bescheid fehlt noch · Nebenkosten: Abrechnung fehlt noch');

      await tester.runAsync(() => bescheid(db, Belegperson.person1, 500.1));
      await tester.pumpAndSettle();
      expect(
        tooltip(tester),
        'Steuer: 1 von 2 Bescheiden da · Nebenkosten: Abrechnung fehlt noch',
      );
      await beendeApp(tester);
    });

    testWidgets('Jahr bearbeiten: ein Bescheid sperrt Steuerfeld und Jahreszahl, „So lassen“ '
        'bleibt', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db);
          // Der Betrag von Hand weicht vom Bescheid ab und wurde so gelassen.
          await db.into(db.jahre).insert(_jahr(2026).copyWith(
                steuerErgebnis: const Value(700),
                steuerVorlaeufig: const Value(false),
              ));
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');

      await bearbeiten(tester, 2026);
      expect(steuerfeld(tester).enabled, isTrue);
      expect(tester.widget<TextFormField>(_feld('Jahr')).enabled, isTrue);
      expect(rueckseite('Nachzahlung mit Minus'), findsNWidgets(2));
      await _tippe(tester, find.text('Abbrechen'));

      await tester.runAsync(() => bescheid(db, Belegperson.gemeinsam, 380.05));
      await tester.pumpAndSettle();
      await bearbeiten(tester, 2026);
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue), (false, '700,00'));
      expect(
        find.text('Laut Bescheid ${euroMitVorzeichen(380.05)} – ändern kannst du ihn im Modul '
            'Steuer'),
        findsOneWidget,
      );
      expect(tester.widget<TextFormField>(_feld('Jahr')).enabled, isFalse);
      expect(find.text('Für dieses Jahr ist ein Steuerbescheid eingetragen'), findsOneWidget);

      await tester.enterText(_feld('Notiz'), 'nur die Notiz');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final z = await zeile(tester, db, 2026);
      expect((z.steuerErgebnis, z.steuerVorlaeufig, z.notiz), (700.0, false, 'nur die Notiz'));
      await beendeApp(tester);
    });

    testWidgets('ein beschädigtes Steuerergebnis steht weder in der Tabelle noch in der Summe',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db);
          await db.into(db.jahre).insert(
                _jahr(2025).copyWith(steuerErgebnis: const Value(700)),
              );
          await db.into(db.jahre).insert(
                _jahr(2026).copyWith(steuerErgebnis: const Value(double.infinity)),
              );
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      expect(tester.takeException(), isNull);
      expect(_inJahren('nicht lesbar'), findsOneWidget);
      expect(_inJahren(euroGanz(700)), findsOneWidget);
      expect(
        _zeilen(tester)['Summe Steuer: Erstattung (+) / Nachzahlung (–)'],
        'nicht lesbar',
      );
      expect(find.textContaining('∞'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('heben sich zwei beschädigte Steuerergebnisse auf, bleibt die Summe nicht lesbar',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db);
          for (final (jahr, betrag) in [(2025, double.infinity), (2026, double.negativeInfinity)]) {
            await db.into(db.jahre).insert(_jahr(jahr).copyWith(steuerErgebnis: Value(betrag)));
          }
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      expect(tester.takeException(), isNull);
      expect(_inJahren('nicht lesbar'), findsNWidgets(2));
      // Aus +∞ und −∞ wird beim Summieren keine Zahl.
      expect(
        _zeilen(tester)['Summe Steuer: Erstattung (+) / Nachzahlung (–)'],
        'nicht lesbar',
      );
      expect(find.textContaining('NaN'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Jahr bearbeiten: ein beschädigtes Steuerergebnis lässt sich neu eintragen',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db);
          await db.into(db.jahre).insert(
                _jahr(2026).copyWith(steuerErgebnis: const Value(double.infinity)),
              );
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2026);
      expect((steuerfeld(tester).enabled, steuerfeld(tester).controller!.text), (true, ''));
      expect(
        rueckseite('Der gespeicherte Betrag ist keine gültige Zahl – trag ihn neu ein'),
        findsOneWidget,
      );
      // Ohne Eingabe wird daraus nicht still „kein Ergebnis“.
      await tester.enterText(_feld('Notiz'), 'nur die Notiz');
      await _tippe(tester, find.text('Speichern'));
      final ohne = await zeile(tester, db, 2026);
      expect((ohne.steuerErgebnis, ohne.notiz), (double.infinity, 'nur die Notiz'));

      await bearbeiten(tester, 2026);
      await tester.enterText(_feld('Steuer: Erstattung (+)'), '5');
      await _tippe(tester, find.text('Speichern'));
      expect((await zeile(tester, db, 2026)).steuerErgebnis, 5.0);
      expect(_inJahren('nicht lesbar'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Jahr bearbeiten: mit Bescheid bleibt ein beschädigtes Steuerergebnis gesperrt, '
        'der Dialog geht auf', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db);
          await bescheid(db, Belegperson.gemeinsam, 300);
          await db.into(db.jahre).insert(
                _jahr(2026).copyWith(steuerErgebnis: const Value(double.infinity)),
              );
        },
      );
      tester.view.physicalSize = const Size(1100, 700);
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2026);
      expect(tester.takeException(), isNull);
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue), (false, ''));
      final hilfe =
          rueckseite('Der gespeicherte Betrag ist keine gültige Zahl – hier hilft eine Sicherung');
      expect(hilfe, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(hilfe).didExceedMaxLines, isFalse);
      expect(find.textContaining('∞'), findsNothing);
      await tester.enterText(_feld('Notiz'), 'nur die Notiz');
      await _tippe(tester, find.text('Speichern'));
      final z = await zeile(tester, db, 2026);
      expect((z.steuerErgebnis, z.notiz), (double.infinity, 'nur die Notiz'));
      await beendeApp(tester);
    });

    testWidgets('Jahr bearbeiten mit 1 von 2: der vorläufige Betrag bleibt gesperrt stehen',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await zweiErklaerungen(db);
          await bescheid(db, Belegperson.person1, 500.1);
          await db.into(db.jahre).insert(
                vorlaeufig(2026).copyWith(abgeschlossenAm: Value(DateTime.utc(2027, 1, 5))),
              );
        },
      );
      tester.view.physicalSize = const Size(1100, 700);
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2026);

      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue), (false, '820,00'));
      expect(
        find.text('1 von 2 Bescheiden eingetragen – den zweiten trägst du im Jahresblatt ein'),
        findsOneWidget,
      );
      final hilfe = find.textContaining('1 von 2 Bescheiden eingetragen – den zweiten');
      expect(tester.renderObject<RenderParagraph>(hilfe).didExceedMaxLines, isFalse);
      expect(tester.widget<Text>(hilfe).maxLines, 4);
      // Der Hinweis zum Abschluss geht vor.
      expect(find.text('Ein abgeschlossenes Jahr behält seine Jahreszahl'), findsOneWidget);
      expect(find.text('Für dieses Jahr ist ein Steuerbescheid eingetragen'), findsNothing);

      await tester.enterText(_feld('Notiz'), 'x');
      await _tippe(tester, find.text('Speichern'));
      final z = await zeile(tester, db, 2026);
      expect((z.steuerErgebnis, z.steuerVorlaeufig, z.steuerSchaetzung), (820.0, true, 820.0));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Jahr nachtragen: die Summe der Bescheide steht nach der Jahreszahl gesperrt da',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await zweiErklaerungen(db, jahr: 2025);
          await bescheid(db, Belegperson.person1, 500.1, jahr: 2025);
          await bescheid(db, Belegperson.person2, -120.05, jahr: 2025);
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await _tippe(tester, find.text('Jahr nachtragen'));
      await tester.enterText(_feld('Jahr'), '2024');
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Steuer: Erstattung (+)'), '12');
      expect(steuerfeld(tester).enabled, isTrue);

      await tester.enterText(_feld('Jahr'), '2025');
      await tester.pumpAndSettle();
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue), (false, '380,05'));
      // Die Jahreszahl bleibt frei; ein anderes Jahr bringt die Eingabe zurück.
      expect(tester.widget<TextFormField>(_feld('Jahr')).enabled, isTrue);
      await tester.enterText(_feld('Jahr'), '2024');
      await tester.pumpAndSettle();
      expect(steuerfeld(tester).controller!.text, '12');

      await tester.enterText(_feld('Jahr'), '2025');
      await tester.pumpAndSettle();
      for (final feld in ['Einnahmen', 'Ausgaben', 'Gesamtvermögen', 'Schulden']) {
        await tester.enterText(_feld(feld), '10');
      }
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final z = await zeile(tester, db, 2025);
      expect((z.steuerErgebnis, z.steuerVorlaeufig), (380.05, false));
      await beendeApp(tester);
    });

    testWidgets('Jahr nachtragen mit „keine Erklärung“: das Steuerfeld ist leer und gesperrt',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db, jahr: 2025);
          await keineErklaerung(db, Belegperson.gemeinsam, jahr: 2025);
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await _tippe(tester, find.text('Jahr nachtragen'));
      await tester.enterText(_feld('Steuer: Erstattung (+)'), '500');
      await tester.enterText(_feld('Jahr'), '2025');
      await tester.pumpAndSettle();
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue ?? ''), (false, ''));
      expect(find.text('Im Modul Steuer als „keine Erklärung“ festgelegt'), findsOneWidget);
      for (final feld in ['Einnahmen', 'Ausgaben', 'Gesamtvermögen', 'Schulden']) {
        await tester.enterText(_feld(feld), '10');
      }
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final z = await zeile(tester, db, 2025);
      expect((z.steuerErgebnis, z.steuerVorlaeufig), (null, false));

      // In der vorhandenen Zeile gilt, was der Nutzer dort einträgt.
      await bearbeiten(tester, 2025);
      expect(steuerfeld(tester).enabled, isTrue);
      await tester.enterText(_feld('Steuer: Erstattung (+)'), '500');
      await _tippe(tester, find.text('Speichern'));
      expect((await zeile(tester, db, 2025)).steuerErgebnis, 500);
      await beendeApp(tester);
    });

    testWidgets('steht nicht fest, ob ein Bescheid fehlt, heißt der Betrag nicht „laut Bescheid“',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '2026');
          await zweiErklaerungen(db);
          await bescheid(db, Belegperson.person1, 380.05);
          await db.into(db.jahre).insert(vorlaeufig(2026));
        },
        ueberschreiben: [
          steueruebersichtFuerProvider(2026)
              .overrideWithValue(AsyncError('kein Parameter', StackTrace.empty)),
        ],
      );
      await _oeffne(tester);
      expect(find.text('offen – lässt sich gerade nicht berechnen'), findsOneWidget);
      expect(find.text('offen – noch keine Angaben im Modul Steuer'), findsNothing);
      await _tippe(tester, find.text('Mehrjahresübersicht'));
      await bearbeiten(tester, 2026);
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue), (false, '820,00'));
      expect(find.textContaining('Laut Bescheid'), findsNothing);
      expect(
        find.text('Ein Bescheid ist eingetragen – einen weiteren trägst du im Jahresblatt ein'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('kommt bei offenem Dialog ein Bescheid dazu, zeigt das Feld den neuen Betrag',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await eineErklaerung(db);
          await db.into(db.jahre).insert(vorlaeufig(2026));
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2026);
      await tester.runAsync(() => bescheid(db, Belegperson.gemeinsam, 380.05));
      await tester.pumpAndSettle();
      await tester.runAsync(() => db.update(db.jahre).write(const JahreCompanion(
            steuerErgebnis: Value(380.05),
            steuerVorlaeufig: Value(false),
          )));
      await tester.pumpAndSettle();
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue), (false, '380,05'));
      expect(find.text('Laut Bescheid – ändern kannst du ihn im Modul Steuer'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Löschen, steht eine rote Zeile da, und der Dialog bleibt offen',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => db.into(db.jahre).insert(_jahr(2025)),
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2025);
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre BEFORE DELETE ON jahre '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);
      final fehler = find.textContaining('Das Jahr konnte nicht gelöscht werden. (');
      expect(tester.widget<Text>(fehler).style?.color, AppFarben.statusKritisch);
      expect(speichernFrei(tester), isTrue);

      await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Jahr nachtragen mit 1 von 2: das Feld bleibt leer, keine Teilsumme',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 6, 1, 8),
        vorbereiten: (db) async {
          await zweiErklaerungen(db, jahr: 2025);
          await bescheid(db, Belegperson.person1, 500.1, jahr: 2025);
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await _tippe(tester, find.text('Jahr nachtragen'));
      await tester.enterText(_feld('Jahr'), '2025');
      await tester.pumpAndSettle();
      expect((steuerfeld(tester).enabled, steuerfeld(tester).initialValue ?? ''), (false, ''));
      expect(find.textContaining('1 von 2 Bescheiden eingetragen'), findsOneWidget);
      for (final feld in ['Einnahmen', 'Ausgaben', 'Gesamtvermögen', 'Schulden']) {
        await tester.enterText(_feld(feld), '10');
      }
      await _tippe(tester, find.text('Speichern'));
      expect((await zeile(tester, db, 2025)).steuerErgebnis, isNull);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Speichern, steht eine rote Zeile da und „Speichern“ ist frei',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => db.into(db.jahre).insert(_jahr(2025)),
      );
      tester.view.physicalSize = const Size(1100, 700);
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2025);
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre BEFORE UPDATE ON jahre '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      await _tippe(tester, find.text('Speichern'));

      final fehler = find.textContaining('Das Jahr konnte nicht gespeichert werden. (');
      expect(fehler, findsOneWidget);
      expect(tester.widget<Text>(fehler).style?.color, AppFarben.statusKritisch);
      expect(speichernFrei(tester), isTrue);

      await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('lassen sich die Erklärungen nicht lesen, sagt der Dialog es und speichert nicht',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) => db.into(db.jahre).insert(_jahr(2025)),
        ueberschreiben: [
          archivsteuerProvider(2025).overrideWithValue(AsyncError('kaputt', StackTrace.empty)),
        ],
      );
      await _oeffne(tester, 'Mehrjahresübersicht');
      await bearbeiten(tester, 2025);
      expect(
        rueckseite('Die Steuererklärungen konnten nicht gelesen werden: kaputt'),
        findsOneWidget,
      );
      expect(speichernFrei(tester), isFalse);
      await beendeApp(tester);
    });

    testWidgets('liegt im Jahr nur ein Posten zum Bescheid, folgt dem Abschluss kein Dialog',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await db.delete(db.abrechnungen).go();
          final id = await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
                name: 'Einkommensteuer 2025',
                faelligAm: Value(DateTime.utc(2026, 6, 30)),
                betrag: 1045.3,
              ));
          await bescheid(db, Belegperson.gemeinsam, 1045.3, jahr: 2025, postenId: id);
        },
      );
      await _oeffne(tester);
      await _tippe(tester, find.text('Jahr abschließen'));
      await _tippe(tester, find.text('Jahr abschließen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('Jahr 2026 abgeschlossen'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Ausgaben je Kategorie', () {
    /// Die Tabelle der Kategorien; sie steht nach der Tabelle „Jahre“.
    Finder kategorientabelle() => find.byType(Datentabelle).last;
    Finder inKategorien(Finder f) => find.descendant(of: kategorientabelle(), matching: f);
    Finder zweizeilig(String oben, String unten) => find.byWidgetPredicate(
          (w) => w is Zweizeilig && w.oben == oben && w.unten == unten,
        );

    Future<void> buche(
      AppDatenbank db,
      DateTime tag,
      String kategorie,
      double betrag, {
      String typ = buchungstypAusgabe,
    }) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: tag,
              beschreibung: kategorie,
              kategorie: kategorie,
              typ: typ,
              betrag: betrag,
            ));

    Future<void> zahle(AppDatenbank db, DateTime tag, String art, double betrag) =>
        db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: tag,
              zahlungsart: art,
              zuordnung: 'Auto',
              betrag: betrag,
            ));

    /// Zwei Jahre mit Daten, die Tabelle „Jahre“ hat nur das Planjahr.
    Future<void> zweiJahre(AppDatenbank db) async {
      await buche(db, DateTime.utc(2025, 3, 4), 'Wohnen', 1000);
      await buche(db, DateTime.utc(2025, 3, 6), 'Lebensmittel', 300);
      await buche(db, DateTime.utc(2025, 4, 2), 'Haustier', 480);
      await buche(db, DateTime.utc(2025, 4, 1), 'Gehalt', 3000, typ: buchungstypEinnahme);
      await buche(db, DateTime.utc(2026, 2, 4), 'Wohnen', 1250);
      await buche(db, DateTime.utc(2026, 2, 9), 'Wohnen', 50, typ: buchungstypErstattung);
      await buche(db, DateTime.utc(2026, 2, 6), 'Lebensmittel', 300);
      await buche(
        db,
        DateTime.utc(2026, 2, 7),
        buchungskategorieUmbuchung,
        900,
        typ: buchungstypUmbuchungAbgang,
      );
      await zahle(db, DateTime.utc(2026, 5, 1), zahlungsartKreditrate, 150);
      await zahle(db, DateTime.utc(2026, 6, 1), zahlungsartSondertilgung, 500);
    }

    testWidgets('die Mappe zeigt nur das Planjahr, einzeilig und ohne Diagramm', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Mehrjahresübersicht');

      expect(find.text('Ausgaben je Kategorie und Jahr'), findsOneWidget);
      expect(find.byType(KategorienDiagramm), findsNothing);
      final tabelle = tester.widget<Datentabelle>(kategorientabelle());
      expect([for (final s in tabelle.spalten) (s.titel, s.untertitel)], [
        ('Kategorie', null),
        ('2026', 'laufend'),
      ]);
      expect(tabelle.mindestbreite, 280 + 108);
      // Ohne Vorjahr gibt es keine Veränderung: Beträge stehen einzeilig.
      final mitVeraenderung = find.byWidgetPredicate((w) => w is Zweizeilig && w.rechts);
      expect(inKategorien(mitVeraenderung), findsNothing);
      expect(inKategorien(find.text(zeileOhneZuordnung)), findsOneWidget);
      expect(inKategorien(find.text('Kreditraten')), findsOneWidget);
      expect(inKategorien(find.text('Summe')), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('zwei Jahre zeigen Diagramm, Veränderung und Sammelzeile neben dem Band',
        (tester) async {
      await starteApp(tester, vorbereiten: zweiJahre);
      await _oeffne(tester, 'Mehrjahresübersicht');

      // Die Tabelle „Jahre“ hat nur 2026; die Kategorien richten sich nach ihren Daten.
      expect(
        find.textContaining('In der Tabelle „Jahre“ steht bisher nur ein Jahr.'),
        findsOneWidget,
      );
      final tabelle = tester.widget<Datentabelle>(kategorientabelle());
      expect([for (final s in tabelle.spalten.skip(1)) (s.titel, s.untertitel)], [
        ('2025', 'nur 2 Monate'),
        ('2026', 'laufend'),
      ]);

      // Linien und Legende in der Rangfolge der Summen.
      final diagramm = tester.widget<KategorienDiagramm>(find.byType(KategorienDiagramm));
      expect(diagramm.jahre, [2025, 2026]);
      expect(
        [for (final l in diagramm.linien) l.name],
        ['Wohnen', 'Lebensmittel', 'Haustier', 'Kreditraten'],
      );
      final karte =
          find.ancestor(of: find.byType(KategorienDiagramm), matching: find.byType(Card));
      expect(find.descendant(of: karte, matching: find.text('Ausgaben je Kategorie')),
          findsOneWidget);
      final links = [
        for (final name in ['Wohnen', 'Lebensmittel', 'Haustier', 'Kreditraten'])
          tester.getTopLeft(find.descendant(of: karte, matching: find.text(name))).dx,
      ];
      expect(links, orderedEquals([...links]..sort()));
      expect(find.descendant(of: karte, matching: find.text('Übrige')), findsNothing);

      // Betrag und Veränderung zum Vorjahr; die Erstattung mindert, die Umbuchung zählt nicht.
      expect(zweizeilig(euroGanz(1200), '+${euroGanz(200)}'), findsOneWidget);
      expect(zweizeilig(euroGanz(300), '–'), findsOneWidget);
      expect(zweizeilig('–', euroGanz(-480)), findsOneWidget);
      expect(zweizeilig(euroGanz(150), '+${euroGanz(150)}'), findsOneWidget);
      expect(zweizeilig(euroGanz(2150), '+${euroGanz(370)}'), findsOneWidget);
      expect(inKategorien(find.text(euroGanz(1780))), findsOneWidget);
      expect(inKategorien(find.text(buchungskategorieUmbuchung)), findsNothing);
      expect(inKategorien(find.text('Gehalt')), findsNothing);
      // Eine Zeile ohne Beträge steht einzeilig mit „–“.
      expect(zweizeilig('–', '–'), findsNothing);
      expect(zweizeilig('Energie', 'nicht mehr in der Liste'), findsNothing);
      expect(inKategorien(find.text('Energie')), findsOneWidget);

      // Eine Kategorie außerhalb der Liste und die Sammelzeile.
      expect(zweizeilig('Haustier', 'nicht mehr in der Liste'), findsOneWidget);
      final sammel = zweizeilig(zeileOhneZuordnung, 'ohne Kategorie, zählt nicht im Budget');
      expect(sammel, findsOneWidget);
      final tooltip =
          tester.widget<Tooltip>(find.ancestor(of: sammel, matching: find.byType(Tooltip)));
      expect(
        tooltip.message,
        'Sondertilgungen und Zahlungen, zu denen es keinen Vertrag gibt. Sie haben keine '
        'Kategorie und zählen im Budget nicht.',
      );
      expect(tooltip.constraints?.maxWidth, 320);
      expect(
        tester.widget<Text>(find.text(zeileOhneZuordnung)).style?.color,
        AppFarben.textSekundaer,
      );
      expect(zweizeilig(euroGanz(500), '+${euroGanz(500)}'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Buchungen und Zahlungen steht der Leertext', (tester) async {
      await starteApp(tester);
      await _oeffne(tester, 'Mehrjahresübersicht');

      final leer = find.text('Noch keine Buchungen oder Zahlungen.');
      await tester.ensureVisible(leer);
      await tester.pumpAndSettle();
      final karte = find.ancestor(of: leer, matching: find.byType(Card)).first;
      expect(find.descendant(of: karte, matching: find.text('Ausgaben je Kategorie und Jahr')),
          findsOneWidget);
      expect(find.descendant(of: karte, matching: find.textContaining('Aus Haushaltsbuch')),
          findsOneWidget);
      // Ohne Jahresspalten keine Kopfzeile; der Text steht mittig in der Karte.
      expect(find.descendant(of: karte, matching: find.text('Kategorie')), findsNothing);
      expect(find.descendant(of: karte, matching: find.byType(Datentabelle)), findsNothing);
      expect(tester.getCenter(leer).dx, closeTo(tester.getCenter(karte).dx, 1));
      expect(find.byType(KategorienDiagramm), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein Fehler betrifft nur die Kategorien', (tester) async {
      await starteApp(
        tester,
        vorbereiten: ladeMappe,
        ueberschreiben: [
          listenwerteProvider(Listen.kategorienAusgaben)
              .overrideWith((ref) => Stream.error('database is locked')),
        ],
      );
      await _oeffne(tester, 'Mehrjahresübersicht');

      final fehler =
          find.text('Die Ausgaben je Kategorie konnten nicht berechnet werden: database is locked');
      expect(fehler, findsOneWidget);
      expect(tester.widget<Text>(fehler).style?.color, AppFarben.statusKritisch);
      expect(find.text('Ausgaben je Kategorie und Jahr'), findsOneWidget);
      expect(find.byType(KategorienDiagramm), findsNothing);
      // Der übrige Bereich steht wie sonst.
      expect(find.text('4 archivierte Jahre und das laufende Planjahr'), findsOneWidget);
      expect(find.byType(VermoegenDiagramm), findsOneWidget);
      expect(find.text('Entwicklung ${mehrjahre['zeitraum']}'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('acht Jahre brauchen 1144 Breite und lassen sich verschieben', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          for (var jahr = 2019; jahr <= 2026; jahr++) {
            await buche(db, DateTime.utc(jahr, 5, 3), 'Wohnen', 1000.0 + jahr - 2019);
          }
        },
      );
      tester.view.physicalSize = const Size(1000, 921);
      await _oeffne(tester, 'Mehrjahresübersicht');

      final tabelle = tester.widget<Datentabelle>(kategorientabelle());
      expect(tabelle.spalten, hasLength(9));
      expect(tabelle.mindestbreite, 1144);
      expect(find.byType(KategorienDiagramm), findsOneWidget);
      // Wohnen und die Summe.
      expect(zweizeilig(euroGanz(1007), '+${euroGanz(1)}'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    for (final (jahre, breite) in [(5, 1024.0), (8, 1280.0)]) {
      testWidgets('$jahre Jahre bei ${breite.toInt()} Breite: Titel und Satz rollen nicht mit',
          (tester) async {
        await starteApp(
          tester,
          vorbereiten: (db) async {
            for (var jahr = 2027 - jahre; jahr <= 2026; jahr++) {
              await buche(db, DateTime.utc(jahr, 5, 3), 'Wohnen', 1000);
            }
          },
        );
        tester.view.physicalSize = Size(breite, 900);
        await _oeffne(tester, 'Mehrjahresübersicht');

        final tabelle = tester.widget<Datentabelle>(kategorientabelle());
        expect(tabelle.spalten, hasLength(jahre + 1));
        final satz = find.textContaining('Aus Haushaltsbuch und Zahlungen');
        await tester.ensureVisible(satz);
        await tester.pumpAndSettle();
        final karte = find.ancestor(of: satz, matching: find.byType(Card)).first;
        final titel = find.text('Ausgaben je Kategorie und Jahr');
        // Die Tabelle ist breiter als die Karte; Titel und Satz brechen in der Karte um.
        expect(tester.getSize(karte).width, lessThan(tabelle.mindestbreite));
        expect(tester.getRect(satz).right, lessThanOrEqualTo(tester.getRect(karte).right));
        expect(tester.getRect(titel).right, lessThanOrEqualTo(tester.getRect(karte).right));

        // Verschoben wird nur die Tabelle, Titel und Satz bleiben stehen.
        final links = tester.getTopLeft(satz).dx;
        await tester.drag(inKategorien(find.text('Kategorie')), const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(satz).dx, links);
        expect(tester.getTopLeft(inKategorien(find.text('Kategorie'))).dx, lessThan(links));
        expect(tester.takeException(), isNull);
        await beendeApp(tester);
      });
    }

    testWidgets('mehr als fünf Kategorien: „Übrige“ steht zuletzt als Linie in der Legende',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          final kategorien = ['Wohnen', 'Lebensmittel', 'Energie', 'Mobilität', 'Kinder'];
          for (final (i, k) in [...kategorien, 'Haustier', 'Bücher'].indexed) {
            await buche(db, DateTime.utc(2025, 3, 4), k, 700.0 - i * 50);
            await buche(db, DateTime.utc(2026, 3, 4), k, 700.0 - i * 50);
          }
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');

      final diagramm = tester.widget<KategorienDiagramm>(find.byType(KategorienDiagramm));
      expect(
        [for (final l in diagramm.linien) (l.name, l.farbindex)],
        [
          ('Wohnen', 0),
          ('Lebensmittel', 1),
          ('Energie', 2),
          ('Mobilität', 3),
          ('Kinder', 4),
          ('Übrige', null),
        ],
      );
      expect(diagramm.linien.last.werte, [450 + 400, 450 + 400]);
      final karte =
          find.ancestor(of: find.byType(KategorienDiagramm), matching: find.byType(Card));
      final uebrige = find.descendant(of: karte, matching: find.text('Übrige'));
      final kinder = find.descendant(of: karte, matching: find.text('Kinder'));
      expect(tester.getTopLeft(uebrige).dx, greaterThan(tester.getTopLeft(kinder).dx));
      // Die Marke vor dem Namen: eine Linie 16 × 2 statt des Quadrats 10 × 10.
      Size marke(Finder name) => tester.getSize(find
          .descendant(
            of: find.ancestor(of: name, matching: find.byType(Row)).first,
            matching: find.byType(Container),
          )
          .first);
      expect(marke(uebrige), const Size(16, 2));
      expect(marke(kinder), const Size(10, 10));
      await beendeApp(tester);
    });

    testWidgets('eine Kategorie „Übrige“ zeigt in der Legende ihr Quadrat, nur die Sammellinie '
        'einen Strich', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
                liste: Listen.kategorienAusgaben,
                wert: 'Übrige',
                position: 98,
              ));
          final kategorien = ['Übrige', 'Wohnen', 'Lebensmittel', 'Energie', 'Mobilität'];
          for (final (i, k) in [...kategorien, 'Kinder', 'Sonstiges'].indexed) {
            await buche(db, DateTime.utc(2025, 3, 4), k, 900.0 - i * 100);
            await buche(db, DateTime.utc(2026, 3, 4), k, 900.0 - i * 100);
          }
        },
      );
      await _oeffne(tester, 'Mehrjahresübersicht');

      final diagramm = tester.widget<KategorienDiagramm>(find.byType(KategorienDiagramm));
      expect(
        [for (final l in diagramm.linien) (l.name, l.farbindex)],
        [
          ('Übrige', 0),
          ('Wohnen', 1),
          ('Lebensmittel', 2),
          ('Energie', 3),
          ('Mobilität', 4),
          ('Übrige', null),
        ],
      );
      final karte =
          find.ancestor(of: find.byType(KategorienDiagramm), matching: find.byType(Card));
      final eintraege = find.descendant(of: karte, matching: find.text('Übrige'));
      expect(eintraege, findsNWidgets(2));
      Container marke(Finder name) => tester.widget<Container>(find
          .descendant(
            of: find.ancestor(of: name, matching: find.byType(Row)).first,
            matching: find.byType(Container),
          )
          .first);
      // Zuerst die Kategorie mit dem größten Betrag, zuletzt die Sammellinie.
      final kategorie = tester.getSize(find.byWidget(marke(eintraege.first)));
      final sammellinie = tester.getSize(find.byWidget(marke(eintraege.last)));
      expect(kategorie, const Size(10, 10));
      expect(
        (marke(eintraege.first).decoration! as BoxDecoration).color,
        KategorienDiagramm.farbe(diagramm.linien.first),
      );
      expect(sammellinie, const Size(16, 2));
      await beendeApp(tester);
    });

    testWidgets('solange die Kategorien laden, dreht sich nur in ihrer Karte ein Kreisel',
        (tester) async {
      // Wann der Anbieter lädt, prüft die Gruppe darunter; hier zählt die Karte.
      await starteApp(
        tester,
        vorbereiten: ladeMappe,
        ueberschreiben: [kategorienjahreProvider.overrideWithValue(const AsyncLoading())],
      );
      await _oeffne(tester);
      // Der Kreisel kommt nie zur Ruhe; deshalb einzelne Bilder statt pumpAndSettle.
      final chip = _chip('Mehrjahresübersicht');
      await tester.ensureVisible(chip);
      await tester.pump();
      await tester.tap(chip);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final kreisel = find.byType(CircularProgressIndicator);
      expect(kreisel, findsOneWidget);
      final karte = find.ancestor(of: kreisel, matching: find.byType(Card));
      expect(find.descendant(of: karte, matching: find.text('Ausgaben je Kategorie und Jahr')),
          findsOneWidget);
      expect(find.descendant(of: karte, matching: find.textContaining('Aus Haushaltsbuch')),
          findsOneWidget);
      expect(find.byType(KategorienDiagramm), findsNothing);
      // Der übrige Bereich steht wie sonst.
      expect(find.text('4 archivierte Jahre und das laufende Planjahr'), findsOneWidget);
      expect(find.byType(VermoegenDiagramm), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Laden und Fehler der Ausgaben je Kategorie', () {
    /// Alle Quellen des Anbieters ohne Datenbank; [buchungen], [liste] und
    /// [einstellungen] lassen sich ersetzen. Jede liefert bei jedem Abhören einen
    /// neuen Strom: Nach einem Fehler hört der Anbieter nach kurzer Zeit noch
    /// einmal ab, und ein schon abgehörter Strom ergäbe dann einen anderen Fehler.
    ProviderContainer quellen({
      Stream<List<BuchungZeile>> Function()? buchungen,
      Stream<List<String>> Function()? liste,
      Stream<Map<String, String>> Function()? einstellungen,
    }) {
      final container = ProviderContainer(overrides: [
        buchungenProvider.overrideWith((ref) => buchungen?.call() ?? Stream.value(const [])),
        alleZahlungenProvider.overrideWith((ref) => Stream.value(const [])),
        vertragsuebersichtProvider.overrideWithValue(const AsyncData([])),
        listenwerteProvider(Listen.kategorienAusgaben)
            .overrideWith((ref) => liste?.call() ?? Stream.value(const ['Wohnen'])),
        archivjahreProvider.overrideWith((ref) => Stream.value(const [])),
        einstellungenProvider.overrideWith(
          (ref) =>
              einstellungen?.call() ?? Stream.value({Einstellung.planjahr.schluessel: '2026'}),
        ),
      ]);
      addTearDown(container.dispose);
      container.listen(kategorienjahreProvider, (_, _) {});
      return container;
    }

    Future<AsyncValue<Kategorienjahre>> nachDenStroemen(ProviderContainer c) async {
      await pumpEventQueue();
      return c.read(kategorienjahreProvider);
    }

    test('mit allen Quellen gibt es einen Wert', () async {
      final wert = await nachDenStroemen(quellen());
      expect(wert.hasValue, isTrue);
      expect(wert.requireValue.jahre, isEmpty);
    });

    test('lädt, solange eine Quelle lädt', () async {
      final nie = StreamController<List<BuchungZeile>>();
      addTearDown(nie.close);
      final wert = await nachDenStroemen(quellen(buchungen: () => nie.stream));
      expect(wert.isLoading, isTrue);
      expect(wert.hasError, isFalse);
    });

    test('lädt ohne Planjahr, solange die Einstellungen keinen Fehler haben', () async {
      final wert = await nachDenStroemen(quellen(einstellungen: () => Stream.value(const {})));
      expect(wert.isLoading, isTrue);
      expect(wert.hasError, isFalse);
    });

    test('ein Fehler geht vor dem Laden einer anderen Quelle', () async {
      final nie = StreamController<List<BuchungZeile>>();
      addTearDown(nie.close);
      final wert = await nachDenStroemen(
        quellen(buchungen: () => nie.stream, liste: () => Stream.error('database is locked')),
      );
      expect(wert.hasError, isTrue);
      expect(wert.error, 'database is locked');
    });

    test('ein Fehler der Einstellungen ist ein Fehler, kein Laden', () async {
      final wert = await nachDenStroemen(
        quellen(einstellungen: () => Stream.error('database is locked')),
      );
      expect(wert.hasError, isTrue);
    });
  });
}
