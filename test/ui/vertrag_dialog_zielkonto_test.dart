import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart' show Postenart;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_dialog.dart';
import 'package:finanzplanung/ui/vertraege/vertrag_dialog.dart';
import 'package:finanzplanung/ui/widgets/zielkontofeld.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

// Seit das Zielkonto im Plan wirkt, sagt der Hilfetext auch das.
const _hilfe = 'Das Sparkonto, auf das dieser Vertrag einzahlt. Dann erkennt die App die '
    'Gutschrift dort als Teil der Sparrate. Sie bleibt Ausgabe in Budget und Sparquote, senkt '
    'den geplanten Kontostand aber nicht.';

/// Der Satz unter dem Feld im Dialog einer Ausgabe – er bleibt, wie er ist.
const _hilfeAusgabe = 'Nur für Sparraten auf eines deiner Konten: zählt als Ausgabe in Budget '
    'und Sparquote, senkt den geplanten Kontostand aber nicht.';

/// Wie viele Zeilen der Hilfetext unter dem Feld höchstens belegen darf.
int? _hilfezeilen(WidgetTester tester) => tester
    .widget<InputDecorator>(
        find.descendant(of: _zielkonto(), matching: find.byType(InputDecorator)))
    .decoration
    .helperMaxLines;

/// Ob der Hilfetext [text] ganz zu sehen ist: nicht mit „…“ gekürzt.
bool _ganz(WidgetTester tester, String text) =>
    !tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

Finder _zielkonto() =>
    find.widgetWithText(DropdownButtonFormField<int?>, 'Zielkonto (optional)');

/// Die Einträge des Felds „Zielkonto (optional)“ in ihrer Reihenfolge.
List<DropdownMenuItem<int?>> _eintraege(WidgetTester tester) => tester
    .widget<DropdownButton<int?>>(
        find.descendant(of: _zielkonto(), matching: find.byType(DropdownButton<int?>)))
    .items!;

int? _wert(WidgetTester tester) => tester.state<FormFieldState<int?>>(_zielkonto()).value;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<VertragZeile> _vertrag(WidgetTester tester, AppDatenbank db, String name) async =>
    (await tester.runAsync(
        () => (db.select(db.vertraege)..where((v) => v.name.equals(name))).getSingle()))!;

Future<void> _oeffne(WidgetTester tester, AppDatenbank db, String name) async {
  final vertrag = await _vertrag(tester, db, name);
  unawaited(showDialog<Object?>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => VertragDialog(bisher: vertrag, vergebeneNamen: const {}),
  ));
  await tester.pumpAndSettle();
  expect(find.text('Vertrag bearbeiten'), findsOneWidget);
}

Future<void> _speichern(WidgetTester tester) async {
  await _tippe(tester, find.text('Speichern'));
  expect(find.byType(Dialog), findsNothing);
}

Future<int> _konto(
  WidgetTester tester,
  AppDatenbank db,
  String name, {
  double? anfangsstand,
  DateTime? anfangsstandAm,
  DateTime? geschlossenAm,
}) async {
  final id = (await tester.runAsync(() => db.into(db.konten).insert(KontenCompanion.insert(
        name: name,
        art: kontoartTagesgeld,
        anfangsstand: Value(anfangsstand),
        anfangsstandAm: Value(anfangsstandAm),
        geschlossenAm: Value(geschlossenAm),
        position: const Value(9),
      ))))!;
  await tester.pumpAndSettle();
  return id;
}

Future<void> _setzeZielkonto(
    WidgetTester tester, AppDatenbank db, String name, int? zielkonto) async {
  await tester.runAsync(() => (db.update(db.vertraege)..where((v) => v.name.equals(name)))
      .write(VertraegeCompanion(zielkontoId: Value(zielkonto))));
  await tester.pumpAndSettle();
}

/// Der Beispielhaushalt in der Fenstergröße 1100 × 700.
Future<(AppDatenbank, Beispielkonten)> _starte(WidgetTester tester) async {
  final ergebnis = await starteBeispielhaushalt(tester);
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  return ergebnis;
}

void main() {
  testWidgets('Feld Zielkonto: Strich, Sparkonto mit Anfangsstand wählbar, ohne grau zweizeilig',
      (tester) async {
    final (db, k) = await _starte(tester);
    final ohne = await _konto(tester, db, 'Festgeld Neu');
    await _oeffne(tester, db, 'Hausrat');

    expect(_zielkonto(), findsOneWidget);
    expect(find.text(_hilfe), findsOneWidget);
    // Unter der Zeile „Kategorie | Vertragsnummer“, über die volle Breite.
    final feld = tester.getRect(_zielkonto());
    final nummer = tester.getRect(find.widgetWithText(TextFormField, 'Vertragsnummer'));
    expect(feld.top, greaterThan(nummer.bottom));
    expect(feld.right, closeTo(nummer.right, 0.5));
    expect(_wert(tester), isNull);
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
      (ohne, false),
    ]);

    await _tippe(tester, _zielkonto());
    expect(find.text('Trag zuerst einen Anfangsstand ein'), findsOneWidget);
    expect(
      tester.getRect(find.text('Trag zuerst einen Anfangsstand ein')).top,
      greaterThan(tester.getRect(find.text('Festgeld Neu').last).bottom - 1),
    );
    // Der graue Eintrag lässt sich nicht wählen.
    await tester.tap(find.text('Festgeld Neu').last, warnIfMissed: false);
    await tester.pumpAndSettle();
    // Die Liste bleibt offen; der Strich schließt sie.
    expect(find.text('Trag zuerst einen Anfangsstand ein'), findsOneWidget);
    await _tippe(tester, find.text('–').last);
    expect(find.text('Trag zuerst einen Anfangsstand ein'), findsNothing);
    expect(_wert(tester), isNull);
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('Tagesgeld Beispielbank').last);
    expect(_wert(tester), k.tagesgeld);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('geschlossenes gespeichertes Zielkonto bleibt', (tester) async {
    final (db, k) = await _starte(tester);
    final alt = await _konto(tester, db, 'Tagesgeld alt',
        anfangsstand: 500,
        anfangsstandAm: DateTime.utc(2025, 1, 1),
        geschlossenAm: DateTime.utc(2026, 6, 30));
    await _setzeZielkonto(tester, db, 'Hausrat', alt);

    await _oeffne(tester, db, 'Hausrat');
    expect(_wert(tester), alt);
    expect(find.text('Tagesgeld alt (geschlossen am 30.06.2026)'), findsOneWidget);
    expect([for (final e in _eintraege(tester)) e.value], [null, k.tagesgeld, alt]);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Hausrat')).zielkontoId, alt);
    await beendeApp(tester);
  });

  testWidgets('offenes gespeichertes Zielkonto ohne Anfangsstand bleibt wählbar am Ende',
      (tester) async {
    final (db, k) = await _starte(tester);
    final ohne = await _konto(tester, db, 'Festgeld Neu');
    await _setzeZielkonto(tester, db, 'Hausrat', ohne);

    await _oeffne(tester, db, 'Hausrat');
    expect(_wert(tester), ohne);
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
      (ohne, true),
    ]);
    await _tippe(tester, _zielkonto());
    // Nur einmal in der Liste, ohne grauen Zusatz.
    expect(find.text('Trag zuerst einen Anfangsstand ein'), findsNothing);
    expect(find.text('Festgeld Neu'), findsNWidgets(2));
    await _tippe(tester, find.text('Festgeld Neu').last);
    expect(find.text('Festgeld Neu'), findsOneWidget);
    expect(_wert(tester), ohne);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Hausrat')).zielkontoId, ohne);
    await beendeApp(tester);
  });

  testWidgets('unbekanntes gespeichertes Zielkonto bleibt als letzter Eintrag', (tester) async {
    final (db, k) = await _starte(tester);
    await _setzeZielkonto(tester, db, 'Hausrat', 9999);

    await _oeffne(tester, db, 'Hausrat');
    expect(_wert(tester), 9999);
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
      (9999, true),
    ]);
    expect(find.text('unbekanntes Konto'), findsOneWidget);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Hausrat')).zielkontoId, 9999);
    await beendeApp(tester);
  });

  testWidgets('solange die Konten laden, fehlt das Feld; danach steht der Wert', (tester) async {
    var sperren = false;
    var freigabe = Completer<void>();
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontenProvider.overrideWith((ref) async* {
        if (sperren) await freigabe.future;
        yield* ref.watch(kontenRepositoryProvider).beobachteKonten();
      }),
    ]);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _setzeZielkonto(tester, db, 'Hausrat', k.tagesgeld);
    await _oeffne(tester, db, 'Hausrat');
    expect(_wert(tester), k.tagesgeld);

    // Die Konten laden neu; der behaltene alte Wert zählt nicht.
    sperren = true;
    freigabe = Completer<void>();
    ProviderScope.containerOf(tester.element(find.byType(VertragDialog)))
        .invalidate(kontenProvider);
    await tester.pump();
    expect(find.text('Vertrag bearbeiten'), findsOneWidget);
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);

    freigabe.complete();
    await tester.pumpAndSettle();
    expect(_zielkonto(), findsOneWidget);
    expect(_wert(tester), k.tagesgeld);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Hausrat')).zielkontoId, k.tagesgeld);
    await beendeApp(tester);
  });

  testWidgets('scheitern die Konten, fehlt das Feld; Speichern lässt das Zielkonto, wie es ist',
      (tester) async {
    final fehler = StreamController<void>.broadcast();
    addTearDown(fehler.close);
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontenProvider.overrideWith((ref) {
        final konten = StreamController<List<KontoZeile>>();
        final ausDb = ref
            .watch(kontenRepositoryProvider)
            .beobachteKonten()
            .listen(konten.add, onError: konten.addError);
        final ausTest = fehler.stream.listen(null, onError: konten.addError);
        ref.onDispose(() {
          ausDb.cancel();
          ausTest.cancel();
          konten.close();
        });
        return konten.stream;
      }),
    ]);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _setzeZielkonto(tester, db, 'Hausrat', k.tagesgeld);
    await _oeffne(tester, db, 'Hausrat');
    expect(_wert(tester), k.tagesgeld);
    // Die Wahl im Feld zählt nicht mehr, sobald das Feld fehlt.
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('–').last);
    expect(_wert(tester), isNull);

    // Nach dem ersten Wert liefern die Konten einen Fehler; der behaltene
    // alte Wert zählt nicht.
    fehler.addError(StateError('Lesefehler'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(VertragDialog)));
    expect(container.read(kontenProvider).hasError, isTrue);
    expect(container.read(kontenProvider).hasValue, isTrue);
    expect(find.text('Vertrag bearbeiten'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Hausrat')).zielkontoId, k.tagesgeld);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Speichern schreibt das Zielkonto', (tester) async {
    final (db, k) = await _starte(tester);
    await _oeffne(tester, db, 'Miete');
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('Tagesgeld Beispielbank').last);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Miete')).zielkontoId, k.tagesgeld);

    await _oeffne(tester, db, 'Miete');
    expect(_wert(tester), k.tagesgeld);
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('–').last);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Miete')).zielkontoId, isNull);
    await beendeApp(tester);
  });

  testWidgets('ohne Feld bleibt der gespeicherte Wert', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Sparplan',
            kategorie: 'Sparen & Vorsorge',
            betrag: 50,
            intervall: 'monatlich',
            zielkontoId: const Value(1),
          ));
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();

    await _oeffne(tester, db, 'Sparplan');
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Sparplan')).zielkontoId, 1);
    await beendeApp(tester);
  });

  testWidgets('ohne offenes Sparkonto kein Feld', (tester) async {
    final (db, k) = await _starte(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((x) => x.id.equals(k.tagesgeld)))
        .write(KontenCompanion(geschlossenAm: Value(DateTime.utc(2026, 11, 30)))));
    await tester.pumpAndSettle();

    await _oeffne(tester, db, 'Hausrat');
    expect(_zielkonto(), findsNothing);
    await _speichern(tester);
    expect((await _vertrag(tester, db, 'Hausrat')).zielkontoId, isNull);
    await beendeApp(tester);
  });

  group('Hilfetext unter dem Feld', () {
    for (final (breite, hoehe) in [(1440, 900), (1100, 700)]) {
      testWidgets('im Vertragsdialog zwei Sätze, ganz zu lesen bei $breite × $hoehe',
          (tester) async {
        final (db, _) = await starteBeispielhaushalt(tester);
        tester.view.physicalSize = Size(breite.toDouble(), hoehe.toDouble());
        await tester.pumpAndSettle();
        await _oeffne(tester, db, 'Hausrat');
        expect(tester.takeException(), isNull);
        expect(find.text(_hilfe), findsOneWidget);
        expect(_hilfezeilen(tester), 3);
        expect(_ganz(tester, _hilfe), isTrue);
        // Das Feld steht ganz im Dialog, der Satz darunter auch.
        final dialog = tester.getRect(find.byType(Dialog));
        final satz = tester.getRect(find.text(_hilfe));
        expect(dialog.contains(satz.topLeft) && dialog.contains(satz.bottomRight), isTrue);
        await _tippe(tester, find.text('Abbrechen'));
        await beendeApp(tester);
      });
    }

    testWidgets('im Dialog einer Ausgabe bleibt der Satz mit zwei Zeilen', (tester) async {
      await _starte(tester);
      unawaited(showDialog<Object?>(
        context: tester.element(find.byType(Scaffold).first),
        builder: (_) => const PostenDialog(art: Postenart.ausgabe),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Neue Ausgabe'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text(_hilfeAusgabe), findsOneWidget);
      expect(tester.widget<Zielkontofeld>(find.byType(Zielkontofeld)).hilfezeilen, 2);
      expect(_hilfezeilen(tester), 2);
      expect(_ganz(tester, _hilfeAusgabe), isTrue);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });
  });
}
