// Der Dialog „Anfangssaldo“ mit der Summe der geführten Konten: Text je nach
// Zahl der Konten, Summe zum Übernehmen, gespeichert wird erst mit „Speichern“.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/abrechnung_dialog.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Der 10.02.2027: 2027 ist das Planjahr, der 31.12.2026 ist vorbei.
DateTime _imFebruar() => DateTime(2027, 2, 10, 8);

/// Das Konto aus der Umstellung als „Giro“ mit [stand] als Anfangsstand am
/// 01.01.2027.
Future<void> _giro(AppDatenbank db, {double stand = 2000}) async {
  await (db.update(db.konten)..where((k) => k.bestand.equals(true))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: Value(stand),
    anfangsstandAm: Value(_tag(2027, 1, 1)),
  ));
}

/// Ein weiteres Konto, hinten angehängt wie in der Kontenliste.
Future<void> _konto(AppDatenbank db, String name, String art, double stand, DateTime am) async {
  final bisher = await db.select(db.konten).get();
  await db.into(db.konten).insert(KontenCompanion.insert(
        name: name,
        art: art,
        anfangsstand: Value(stand),
        anfangsstandAm: Value(am),
        position: Value(bisher.length + 1),
      ));
}

/// Giro 2.000, Haushaltskonto 500 und Tagesgeld 10.000 ab 01.01.2027; die Visa
/// steht seit dem 01.12.2026 rechnerisch bei −320, ohne Stand laut Bank zum
/// 31.12.2026.
Future<void> _vierKonten(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
  await _giro(db);
  await _konto(db, 'Haushaltskonto', kontoartGemeinschaftskonto, 500, _tag(2027, 1, 1));
  await _konto(db, 'Visa', kontoartKreditkarte, -320, _tag(2026, 12, 1));
  await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, _tag(2027, 1, 1));
}

Future<void> _oeffneDialog(WidgetTester tester) async {
  await tester.tap(find.text('Jahresplan'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Anfangssaldo ändern'));
  await tester.pumpAndSettle();
  expect(find.byType(AnfangssaldoDialog), findsOneWidget);
}

Finder _imDialog(Finder finder) => find.descendant(of: find.byType(Dialog), matching: finder);

String _feld(WidgetTester tester) => tester
    .widget<TextFormField>(find.widgetWithText(TextFormField, 'Anfangssaldo'))
    .controller!
    .text;

/// Der gespeicherte Anfangssaldo.
Future<String?> _gespeichert(WidgetTester tester, AppDatenbank db) async {
  final zeile = await tester.runAsync(() => (db.select(db.einstellungen)
        ..where((e) => e.schluessel.equals(Einstellung.anfangssaldo.schluessel)))
      .getSingleOrNull());
  return zeile?.wert;
}

void main() {
  testWidgets('ohne Konto mit Anfangsstand: der Text wie bisher, keine Summe', (tester) async {
    await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
    });
    await _oeffneDialog(tester);

    expect(
      _imDialog(find.text('Kontostand des Girokontos am 01.01.2027. Von ihm aus rechnet der '
          'Jahresplan den Kontostand jedes Monats.')),
      findsOneWidget,
    );
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    expect(find.text('Übernehmen'), findsNothing);
    expect(_feld(tester), '2.000,00');
    await beendeApp(tester);
  });

  testWidgets('genau ein Konto: „Stand von …“ und die Summe laut Bank', (tester) async {
    await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
      await _giro(db, stand: 2150);
    });
    await _oeffneDialog(tester);

    expect(_imDialog(find.text('Stand von Giro am 01.01.2027.')), findsOneWidget);
    final band = _imDialog(find.byType(Hinweisband));
    expect(band, findsOneWidget);
    final hinweis = tester.widget<Hinweisband>(band);
    expect(hinweis.typ, StatusTyp.info);
    // Ohne Punkt am Ende.
    expect(hinweis.text, 'Summe deiner Konten am 01.01.2027: 2.150,00 € (laut Bank)');
    expect(hinweis.aktion, 'Übernehmen');
    // Reihenfolge: Erklärung, Summe, Feld.
    double oben(Finder f) => tester.getTopLeft(f).dy;
    expect(oben(find.text('Stand von Giro am 01.01.2027.')), lessThan(oben(band)));
    expect(oben(band), lessThan(oben(find.widgetWithText(TextFormField, 'Anfangssaldo'))));
    await beendeApp(tester);
  });

  testWidgets('mehrere Konten: die Liste der Konten und die Herkunft „rechnerisch“',
      (tester) async {
    await starteApp(tester, uhr: _imFebruar, vorbereiten: _vierKonten);
    await _oeffneDialog(tester);

    expect(
      _imDialog(find.text('Summe deiner geführten Konten am 01.01.2027 (Giro, Haushaltskonto, '
          'Visa, Tagesgeld), die Kreditkarte als Minus. Konten, die du nur im Vermögen führst, '
          'gehören nicht dazu. Von ihr aus rechnet der Jahresplan den Kontostand jedes '
          'Monats.')),
      findsOneWidget,
    );
    expect(
      tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
      'Summe deiner Konten am 01.01.2027: 12.180,00 € (Visa rechnerisch)',
    );
    await beendeApp(tester);
  });

  testWidgets('ein Konto beginnt später: es fehlt in der Liste, ein Satz nennt es',
      (tester) async {
    await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
      await _giro(db);
      await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, _tag(2027, 3, 1));
    });
    await _oeffneDialog(tester);

    expect(
      _imDialog(find.text('Stand von Giro am 01.01.2027. Tagesgeld beginnt erst am 01.03.2027 '
          'und ist nicht enthalten.')),
      findsOneWidget,
    );
    expect(
      tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
      'Summe deiner Konten am 01.01.2027: 2.000,00 € (laut Bank)',
    );
    await beendeApp(tester);
  });

  testWidgets('zählt zum Jahresbeginn kein Konto, gilt der Text wie bisher samt Satz zum Konto',
      (tester) async {
    await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
      // Das einzige Konto mit Anfangsstand beginnt erst im Februar.
      await (db.update(db.konten)..where((k) => k.bestand.equals(true))).write(KontenCompanion(
        name: const Value('Giro'),
        anfangsstand: const Value(2000),
        anfangsstandAm: Value(_tag(2027, 2, 1)),
      ));
    });
    await _oeffneDialog(tester);

    expect(
      _imDialog(find.text('Kontostand des Girokontos am 01.01.2027. Von ihm aus rechnet der '
          'Jahresplan den Kontostand jedes Monats. Giro beginnt erst am 01.02.2027 und ist '
          'nicht enthalten.')),
      findsOneWidget,
    );
    // Ohne zählendes Konto gibt es keine Summe.
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('während die Konten neu laden, steht keine Summe zum Übernehmen da',
      (tester) async {
    Stream<List<KontoZeile>>? kontenStrom;
    final kontenNeu = StreamController<List<KontoZeile>>.broadcast();
    addTearDown(kontenNeu.close);
    await starteApp(
      tester,
      uhr: _imFebruar,
      vorbereiten: _vierKonten,
      ueberschreiben: [
        kontenProvider.overrideWith(
            (ref) => kontenStrom ?? ref.watch(kontenRepositoryProvider).beobachteKonten()),
      ],
    );
    await _oeffneDialog(tester);
    expect(find.text('Übernehmen'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(AnfangssaldoDialog)));
    final bisher = container.read(kontenProvider).requireValue;
    kontenStrom = kontenNeu.stream;
    container.invalidate(kontenProvider);
    await tester.pump();
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    expect(find.text('Übernehmen'), findsNothing);
    // Die Erklärung bleibt beim alten Stand stehen.
    expect(_imDialog(find.textContaining('(Giro, Haushaltskonto, Visa, Tagesgeld)')),
        findsOneWidget);

    kontenNeu.add(bisher);
    await tester.pumpAndSettle();
    expect(find.text('Übernehmen'), findsOneWidget);
    expect(_feld(tester), '2.000,00');
    await beendeApp(tester);
  });

  testWidgets('„Übernehmen“ füllt nur das Feld; „Abbrechen“ speichert nichts', (tester) async {
    final db = await starteApp(tester, uhr: _imFebruar, vorbereiten: _vierKonten);
    await _oeffneDialog(tester);
    expect(_feld(tester), '2.000,00');

    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(_feld(tester), '12.180,00');
    expect(find.byType(AnfangssaldoDialog), findsOneWidget);
    expect(await _gespeichert(tester, db), '2000');

    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.byType(AnfangssaldoDialog), findsNothing);
    expect(await _gespeichert(tester, db), '2000');
    expect(find.textContaining('Anfangssaldo 2.000,00'), findsOneWidget);

    // Neu geöffnet steht wieder der gespeicherte Wert im Feld.
    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();
    expect(_feld(tester), '2.000,00');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(await _gespeichert(tester, db), '12180.0');
    expect(find.textContaining('Anfangssaldo 12.180,00'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('bei 1100 × 700 passt der Dialog mit vier Konten', (tester) async {
    await starteApp(tester, uhr: _imFebruar, vorbereiten: _vierKonten);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffneDialog(tester);

    // Der Dialog bleibt 400 breit, das Band darin hat den Knopf unter dem Satz.
    expect(tester.getSize(_imDialog(find.byType(Hinweisband))).width, lessThanOrEqualTo(400));
    final satz = _imDialog(find.textContaining('Summe deiner Konten am'));
    final knopf = tester.getTopLeft(find.text('Übernehmen')).dy;
    expect(knopf, greaterThan(tester.getBottomLeft(satz).dy));
    expect(find.text('Übernehmen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });
}
