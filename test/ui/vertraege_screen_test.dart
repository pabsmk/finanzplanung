import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

/// Drei Verträge nach dem Muster der Finanzmappe: einer mit abweichender
/// Zahlung, einer mit bald ablaufender Frist, einer gekündigt.
Future<void> _beispielvertraege(AppDatenbank db) async {
  VertraegeCompanion vertrag(
    String name,
    String anbieter,
    String kategorie,
    double betrag, {
    String status = 'Aktiv',
    required DateTime beginn,
    required int mlz,
    required int verlaengerung,
    required int frist,
  }) =>
      VertraegeCompanion.insert(
        name: name,
        anbieter: Value(anbieter),
        kategorie: kategorie,
        betrag: betrag,
        intervall: 'monatlich',
        status: Value(status),
        beginn: Value(beginn),
        mindestlaufzeitMonate: Value(mlz),
        verlaengerungMonate: Value(verlaengerung),
        kuendigungsfristMonate: Value(frist),
      );

  await db.batch((b) => b.insertAll(db.vertraege, [
        vertrag('Strom', 'Stadtwerke', 'Energie', 95,
            beginn: DateTime.utc(2025, 6, 1), mlz: 12, verlaengerung: 12, frist: 1),
        vertrag('Internet & Festnetz', 'NetSpeed DSL', 'Kommunikation & Medien', 39.99,
            beginn: DateTime.utc(2025, 2, 1), mlz: 24, verlaengerung: 1, frist: 1),
        vertrag('Zeitschriften-Abo', 'Leselust Verlag', 'Kommunikation & Medien', 7.99,
            status: 'Gekündigt',
            beginn: DateTime.utc(2025, 1, 1),
            mlz: 12,
            verlaengerung: 1,
            frist: 1),
      ]));
  await VertraegeRepository(db)
      .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 105);
}

Future<void> _oeffneVertraege(WidgetTester tester) async {
  await tester.tap(find.text('Verträge'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

void main() {
  testWidgets('zeigt Verträge mit Kündigungsfrist und Zahlungscheck', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    expect(find.textContaining('3 Verträge'), findsOneWidget);
    expect(find.textContaining('1 Kündigungsfrist läuft bald ab'), findsOneWidget);
    // Strom: Frist weit entfernt, letzte Zahlung 10 € über dem Vertrag.
    expect(find.text('OK · 148 Tage'), findsOneWidget);
    expect(find.text('Betrag weicht ab'), findsOneWidget);
    // Internet: Kündigung nur noch bis 31.12. möglich, noch keine Zahlung.
    expect(find.text('Frist in 28 Tagen'), findsOneWidget);
    expect(find.text('Keine Zahlung erfasst'), findsOneWidget);
    // Gekündigt steht im Filter und als Status des Zeitschriften-Abos.
    expect(find.text('Gekündigt'), findsNWidgets(2));
    await beendeApp(tester);
  });

  testWidgets('Filter und Suche schränken die Liste ein', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Frist läuft bald ab'));
    await tester.pumpAndSettle();
    expect(find.text('Internet & Festnetz'), findsOneWidget);
    expect(find.text('Strom'), findsNothing);

    await tester.tap(find.text('Alle'));
    await tester.enterText(find.byType(TextField).first, 'stadtwerke');
    await tester.pumpAndSettle();
    expect(find.text('Strom'), findsOneWidget);
    expect(find.text('Internet & Festnetz'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Kein Vertrag passt zu Suche und Filter.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein neuer Vertrag erscheint nach dem Speichern in der Liste', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Neuer Vertrag'));
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Vertrag'), 'Fitnessstudio');
    await tester.enterText(_feld('Betrag'), '29,90');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freizeit & Urlaub').last);
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Beginn'), '01.04.2026');
    await tester.enterText(_feld('Mindestlaufzeit'), '12');
    await tester.enterText(_feld('Verlängerung'), '1');
    await tester.enterText(_feld('Kündigungsfrist'), '1');
    await tester.pump();
    expect(find.text('Kündbar zum 31.03.2027 · Kündigung bis 28.02.2027'), findsOneWidget);

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Fitnessstudio'), findsOneWidget);
    expect(find.text('OK · 87 Tage'), findsOneWidget);
    expect(find.textContaining('4 Verträge'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Pflichtfelder und doppelte Namen werden abgelehnt', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    await tester.tap(find.text('Neuer Vertrag'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsNWidgets(2)); // Vertrag und Kategorie
    expect(find.text('Betrag angeben, z. B. 39,99'), findsOneWidget);

    await tester.enterText(_feld('Vertrag'), 'Strom');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Diesen Namen gibt es schon'), findsOneWidget);

    final gespeichert = await tester.runAsync(() => db.select(db.vertraege).get());
    expect(gespeichert, hasLength(3));
    await beendeApp(tester);
  });

  testWidgets('der Name eines gekündigten Vertrags wird mit Hinweis auf den Nachfolger abgelehnt',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    const hinweis = 'So heißt schon ein gekündigter Vertrag – gib dem neuen einen eigenen Namen, '
        'z. B. mit Jahr';

    await tester.tap(find.text('Neuer Vertrag'));
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Vertrag'), 'Zeitschriften-Abo');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text(hinweis), findsOneWidget);
    expect(find.text('Diesen Namen gibt es schon'), findsNothing);
    // Der Satz steht ganz unter dem Feld, auch wenn es nur die halbe Breite hat.
    expect(tester.renderObject<RenderParagraph>(find.text(hinweis)).didExceedMaxLines, isFalse);

    // Ein laufender Vertrag gleichen Namens bekommt die kurze Meldung.
    await tester.enterText(_feld('Vertrag'), 'Strom');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Diesen Namen gibt es schon'), findsOneWidget);
    expect(find.text(hinweis), findsNothing);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    // Auch ein vorhandener Vertrag darf nicht so heißen wie der gekündigte …
    await tester.tap(find.text('Strom'));
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Vertrag'), 'Zeitschriften-Abo');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text(hinweis), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    // … der gekündigte selbst behält seinen Namen.
    await tester.tap(find.text('Zeitschriften-Abo'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag bearbeiten'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag bearbeiten'), findsNothing);

    final gespeichert = await tester.runAsync(() => db.select(db.vertraege).get());
    expect(
      gespeichert!.map((v) => v.name),
      unorderedEquals(['Strom', 'Internet & Festnetz', 'Zeitschriften-Abo']),
    );
    await beendeApp(tester);
  });

  testWidgets('eine erfasste Zahlung aktualisiert den Zahlungscheck', (tester) async {
    await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    expect(find.text('OK'), findsNothing);

    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    // Vorbelegt: erster Vertrag der Liste mit seinem vereinbarten Betrag und dem Stichtag.
    expect(find.textContaining('Vereinbart: 39,99'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '03.12.2026'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Keine Zahlung erfasst'), findsNothing);
    expect(find.text('OK'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('gibt es den Vertrag nicht mehr, wird die Zahlung nicht erfasst', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vereinbart: 39,99'), findsOneWidget);

    // Der vorbelegte Vertrag verschwindet, während der Dialog offen ist – an
    // der App vorbei, damit der Dialog davon nichts erfährt.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM vertraege WHERE name = 'Internet & Festnetz'"),
    );
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Den Vertrag „Internet & Festnetz“ gibt es nicht mehr.'), findsOneWidget);
    // Der Dialog bleibt offen und lässt sich weiter bedienen.
    expect(find.textContaining('Vereinbart: 39,99'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
      isNotNull,
    );
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen!.map((z) => z.zuordnung), ['Strom']);
    await beendeApp(tester);
  });

  testWidgets('ein Vertrag lässt sich bearbeiten und samt Zahlungen löschen', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);

    // Umbenennen: die erfasste Zahlung bleibt dem Vertrag zugeordnet.
    await tester.tap(find.text('Strom'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Vertrag'), 'Ökostrom');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Ökostrom'), findsOneWidget);
    expect(find.text('Betrag weicht ab'), findsOneWidget);

    await tester.tap(find.text('Ökostrom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Vertrag löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    expect(find.text('Ökostrom'), findsNothing);
    expect(find.textContaining('2 Verträge'), findsOneWidget);
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen, isEmpty);
    await beendeApp(tester);
  });

  testWidgets('ohne Verträge erklärt der Leerzustand den ersten Schritt', (tester) async {
    await starteApp(tester);
    await _oeffneVertraege(tester);

    expect(find.text('Noch keine Verträge'), findsOneWidget);
    final zahlungErfassen = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Zahlung erfassen'),
    );
    expect(zahlungErfassen.onPressed, isNull);
    await beendeApp(tester);
  });

  testWidgets('Enter speichert die erfasste Zahlung', (tester) async {
    final db = await starteApp(tester, vorbereiten: _beispielvertraege);
    await _oeffneVertraege(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Notiz'), 'Dezember');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('OK'), findsOneWidget);
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen!.where((z) => z.zuordnung == 'Internet & Festnetz'), hasLength(1));
    await beendeApp(tester);
  });
}
