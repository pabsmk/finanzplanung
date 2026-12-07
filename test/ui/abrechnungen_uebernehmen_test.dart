import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/jahresabschluss/abrechnungen_uebernehmen_dialog.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

const _titel = 'Abrechnungen ins Jahr 2027 übernehmen';

AbrechnungenCompanion _abrechnung(
  String name,
  DateTime? faelligAm,
  double betrag, {
  bool beruecksichtigen = true,
  String quelle = '',
}) =>
    AbrechnungenCompanion(
      name: Value(name),
      faelligAm: Value(faelligAm),
      betrag: Value(betrag),
      quelle: Value(quelle),
      beruecksichtigen: Value(beruecksichtigen),
    );

/// Die Lage aus dem Figma-Entwurf: eine „Strom“ steht schon für 2027 im Plan.
Future<void> _vorschlaege(AppDatenbank db) async {
  await db.delete(db.abrechnungen).go();
  for (final a in [
    _abrechnung('Strom', DateTime.utc(2026, 3, 15), -86),
    _abrechnung('Strom', DateTime.utc(2027, 3, 20), -86),
    _abrechnung('Einkommensteuer 2025', DateTime.utc(2026, 6, 30), 1045.3, quelle: 'Bescheid'),
    _abrechnung('Strom', DateTime.utc(2026, 9, 15), -42.5),
    _abrechnung(
      'Kfz-Steuer-Nachforderung',
      DateTime.utc(2026, 10, 15),
      -35,
      beruecksichtigen: false,
    ),
    _abrechnung('Nebenkosten 2024/2025', DateTime.utc(2026, 11, 14), 120.4),
    _abrechnung('Ohne Datum', null, -10),
  ]) {
    await db.into(db.abrechnungen).insert(a);
  }
}

/// Öffnet den Dialog direkt über der App, wie es später der Bildschirm tut.
Future<Future<int?>> _oeffnen(WidgetTester tester) async {
  final ergebnis = zeigeAbrechnungenUebernehmen(tester.element(find.byType(AppShell)), 2026);
  await tester.pumpAndSettle();
  return ergebnis;
}

Finder _zeile(String text) => find.ancestor(
      of: find.text(text),
      matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Vorschlagszeile'),
    );

Finder _kaestchen(String zweiteZeile) =>
    find.descendant(of: _zeile(zweiteZeile), matching: find.byType(Checkbox));

Finder _betrag(String zweiteZeile) =>
    find.descendant(of: _zeile(zweiteZeile), matching: find.byType(TextFormField));

FilledButton _uebernehmen(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen'));

Future<List<AbrechnungZeile>> _alle(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => (db.select(db.abrechnungen)
          ..orderBy([(a) => OrderingTerm(expression: a.id)]))
        .get()))!;

const _steuerZeile = 'aus „Einkommensteuer 2025“ · 30.06.2026 → 30.06.2027 · Guthaben';
const _stromZeile = '15.09.2026 → 15.09.2027 · Nachzahlung';
const _kfzZeile = '15.10.2026 → 15.10.2027 · Nachzahlung · nicht im Plan berücksichtigt';
const _nebenkostenZeile = 'aus „Nebenkosten 2024/2025“ · 14.11.2026 → 14.11.2027 · Guthaben';

void main() {
  testWidgets('zeigt die Abrechnungen des Jahres mit neuem Datum und neuem Namen', (tester) async {
    await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);

    expect(find.text(_titel), findsOneWidget);
    expect(
      find.text('Die Abrechnungen aus 2026, je mit demselben Tag ein Jahr später. Kreuze an, '
          'was 2027 wiederkommt, und passe die Beträge an. Die Abrechnungen aus 2026 bleiben '
          'stehen.'),
      findsOneWidget,
    );
    expect(find.text('3 von 5 ausgewählt'), findsOneWidget);
    expect(find.text('Ohne Datum'), findsNothing);

    // Nach neuem Datum: die eingetragene „Strom“ vom März zuerst.
    final zweiteZeilen = [
      'schon für 2027 eingetragen',
      _steuerZeile,
      _stromZeile,
      _kfzZeile,
      _nebenkostenZeile,
    ];
    final oben = [for (final z in zweiteZeilen) tester.getTopLeft(find.text(z)).dy];
    expect(oben, [...oben]..sort());
    for (final (name, zweite) in [
      ('Strom', 'schon für 2027 eingetragen'),
      ('Einkommensteuer 2026', _steuerZeile),
      ('Strom', _stromZeile),
      ('Kfz-Steuer-Nachforderung', _kfzZeile),
      ('Nebenkosten 2025/2026', _nebenkostenZeile),
    ]) {
      expect(find.descendant(of: _zeile(zweite), matching: find.text(name)), findsOneWidget);
    }
    expect(
      find.descendant(of: _zeile('schon für 2027 eingetragen'), matching: find.text(euro(86))),
      findsOneWidget,
    );

    // Schon eingetragen: Kästchen gesperrt und leer, kein Betragsfeld.
    final schon = tester.widget<Checkbox>(_kaestchen('schon für 2027 eingetragen'));
    expect((schon.value, schon.onChanged), (false, null));
    expect(_betrag('schon für 2027 eingetragen'), findsNothing);

    expect(tester.widget<Checkbox>(_kaestchen(_steuerZeile)).value, isTrue);
    expect(tester.widget<Checkbox>(_kaestchen(_stromZeile)).value, isTrue);
    expect(tester.widget<Checkbox>(_kaestchen(_kfzZeile)).value, isFalse);
    expect(tester.widget<Checkbox>(_kaestchen(_nebenkostenZeile)).value, isTrue);
    expect(
      tester.widget<TextFormField>(_betrag(_steuerZeile)).controller!.text,
      '1.045,30',
    );
    expect(tester.widget<TextFormField>(_betrag(_stromZeile)).controller!.text, '42,50');
    await beendeApp(tester);
  });

  testWidgets('Ankreuzen zählt mit; ohne Auswahl ist „Übernehmen“ gesperrt', (tester) async {
    await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);

    await tester.tap(find.text('Kfz-Steuer-Nachforderung'));
    await tester.pump();
    expect(find.text('4 von 5 ausgewählt'), findsOneWidget);

    for (final z in [_kfzZeile, _steuerZeile, _stromZeile, _nebenkostenZeile]) {
      await tester.tap(_kaestchen(z));
      await tester.pump();
    }
    expect(find.text('0 von 5 ausgewählt'), findsOneWidget);
    expect(_uebernehmen(tester).onPressed, isNull);

    // Die schon eingetragene lässt sich nicht ankreuzen.
    await tester.tap(find.text('schon für 2027 eingetragen'));
    await tester.pump();
    expect(find.text('0 von 5 ausgewählt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('prüft nur die Beträge der angekreuzten Zeilen', (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    final vorher = await _alle(tester, db);

    await tester.enterText(_betrag(_stromZeile), '');
    await tester.enterText(_betrag(_nebenkostenZeile), '0');
    await tester.enterText(_betrag(_kfzZeile), '');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text('Betrag angeben, z. B. 180,00'), findsOneWidget);
    expect(find.text('Betrag muss größer als 0 sein'), findsOneWidget);
    expect(find.text(_titel), findsOneWidget);
    expect(await _alle(tester, db), vorher);

    // Abgewählt verschwindet der Prüftext der Zeile.
    await tester.tap(_kaestchen(_stromZeile));
    await tester.pump();
    expect(find.text('Betrag angeben, z. B. 180,00'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Enter in einem Betragsfeld trägt nichts ein', (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    final vorher = await _alle(tester, db);

    await tester.tap(_betrag(_stromZeile));
    await tester.enterText(_betrag(_stromZeile), '50');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text(_titel), findsOneWidget);
    expect(await _alle(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('trägt die angekreuzten ein, lässt die alten stehen und meldet die Zahl',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    final ergebnis = await _oeffnen(tester);
    final vorher = await _alle(tester, db);

    await tester.enterText(_betrag(_stromZeile), '55,10');
    await tester.tap(_kaestchen(_kfzZeile));
    await tester.tap(_kaestchen(_nebenkostenZeile));
    await tester.pump();
    expect(find.text('3 von 5 ausgewählt'), findsOneWidget);
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text(_titel), findsNothing);
    expect(await ergebnis, 3);
    expect(find.text('3 Abrechnungen für 2027 eingetragen.'), findsOneWidget);

    final nachher = await _alle(tester, db);
    expect(nachher.take(vorher.length), vorher);
    expect(
      nachher
          .skip(vorher.length)
          .map((a) => (a.name, a.faelligAm, a.betrag, a.quelle, a.beruecksichtigen)),
      [
        ('Einkommensteuer 2026', DateTime.utc(2027, 6, 30), 1045.3, 'Bescheid', true),
        ('Strom', DateTime.utc(2027, 9, 15), -55.1, '', true),
        ('Kfz-Steuer-Nachforderung', DateTime.utc(2027, 10, 15), -35, '', false),
      ],
    );

    // Die übernommene Abrechnung ist gleich ein Termin zum neuen Datum.
    final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    final termine = container.read(terminlisteProvider).requireValue.termine;
    final steuer =
        termine.where((t) => t.eintrag.bezeichnung == 'Abrechnung: Einkommensteuer 2026');
    expect(steuer.single.datum, DateTime.utc(2027, 6, 30));

    // Ein zweites Öffnen zeigt sie als eingetragen.
    await _oeffnen(tester);
    expect(find.text('schon für 2027 eingetragen'), findsNWidgets(4));
    expect(find.text('1 von 5 ausgewählt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine einzelne Abrechnung meldet sich in der Einzahl', (tester) async {
    await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);

    await tester.tap(_kaestchen(_steuerZeile));
    await tester.tap(_kaestchen(_stromZeile));
    await tester.pump();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text('1 Abrechnung für 2027 eingetragen.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Abbrechen“ trägt nichts ein und meldet nichts', (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    final ergebnis = await _oeffnen(tester);
    final vorher = await _alle(tester, db);

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    expect(await ergebnis, isNull);
    expect(find.byType(SnackBar), findsNothing);
    expect(await _alle(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('ohne Abrechnung mit Fälligkeit im Jahr gibt es nichts zu übernehmen',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.delete(db.abrechnungen).go();
      await db.into(db.abrechnungen).insert(_abrechnung('Ohne Datum', null, -10));
      await db.into(db.abrechnungen).insert(_abrechnung('Strom', DateTime.utc(2027, 3, 1), -10));
    });
    await _oeffnen(tester);

    expect(
      find.text('Für 2026 ist keine Abrechnung mit Datum „Fällig am“ erfasst – es gibt nichts '
          'zu übernehmen. Erwartete Abrechnungen trägst du im Jahresplan unter „Neue '
          'Abrechnung“ ein.'),
      findsOneWidget,
    );
    expect(find.textContaining('ausgewählt'), findsNothing);
    expect(_uebernehmen(tester).onPressed, isNull);
    await beendeApp(tester);
  });

  testWidgets('steht schon alles im Folgejahr, sagt der Dialog das', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.delete(db.abrechnungen).go();
      for (final a in [
        _abrechnung('Strom', DateTime.utc(2026, 3, 15), -86),
        _abrechnung('Gas', DateTime.utc(2026, 4, 1), -20),
        _abrechnung('Strom', DateTime.utc(2027, 3, 15), -86),
        _abrechnung('Gas', DateTime.utc(2027, 4, 1), -20),
      ]) {
        await db.into(db.abrechnungen).insert(a);
      }
    });
    await _oeffnen(tester);

    expect(
      find.text('Alle Abrechnungen aus 2026 stehen schon für 2027 im Jahresplan.'),
      findsOneWidget,
    );
    expect(find.text('0 von 2 ausgewählt'), findsOneWidget);
    expect(find.text('schon für 2027 eingetragen'), findsNWidgets(2));
    expect(_uebernehmen(tester).onPressed, isNull);
    await beendeApp(tester);
  });

  testWidgets('scheitert das Eintragen, bleibt der Dialog mit roter Zeile offen', (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    final vorher = await _alle(tester, db);

    // Eine Sperre in der Datenbank lässt das Eintragen scheitern.
    await tester.runAsync(() => db.customStatement(
          'CREATE TRIGGER sperre BEFORE INSERT ON abrechnungen '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
        ));
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text(_titel), findsOneWidget);
    expect(
      find.textContaining('Die Abrechnungen konnten nicht eingetragen werden – es wurde nichts '
          'geändert. ('),
      findsOneWidget,
    );
    expect(await _alle(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('lädt die Abrechnungen noch, zeigt der Dialog den Kreis', (tester) async {
    final quelle = StreamController<List<AbrechnungZeile>>();
    addTearDown(quelle.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [abrechnungenProvider.overrideWith((ref) => quelle.stream)],
      child: const MaterialApp(home: AbrechnungenUebernehmenDialog(jahr: 2026)),
    ));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_uebernehmen(tester).onPressed, isNull);

    quelle.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('es gibt nichts zu übernehmen'), findsOneWidget);
  });

  testWidgets('lassen sich die Abrechnungen nicht lesen, sagt der Dialog das', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [abrechnungenProvider.overrideWith((ref) => Stream.error('kaputt'))],
      child: const MaterialApp(home: AbrechnungenUebernehmenDialog(jahr: 2026)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Die Abrechnungen konnten nicht gelesen werden: kaputt'), findsOneWidget);
    expect(_uebernehmen(tester).onPressed, isNull);
  });

  testWidgets('im schmalen Fenster kürzen die Namen, nichts läuft über', (tester) async {
    tester.view.physicalSize = const Size(460, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        abrechnungenProvider.overrideWith((ref) => Stream.value([
              AbrechnungZeile(
                id: 1,
                name: 'Einkommensteuer 2025 mit einem sehr langen Namen, der nicht passt',
                faelligAm: DateTime.utc(2026, 6, 30),
                betrag: 1045.3,
                quelle: '',
                beruecksichtigen: true,
              ),
              AbrechnungZeile(
                id: 2,
                name: 'Kfz-Steuer-Nachforderung',
                faelligAm: DateTime.utc(2026, 10, 15),
                betrag: -35,
                quelle: '',
                beruecksichtigen: false,
              ),
            ])),
      ],
      child: const MaterialApp(home: AbrechnungenUebernehmenDialog(jahr: 2026)),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('1 von 2 ausgewählt'), findsOneWidget);
    expect(tester.getSize(_betrag(_kfzZeile)).width, 140);
  });
}
