import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_dialog.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

const _hilfe = 'Nur für Sparraten auf eines deiner Konten: zählt als Ausgabe in Budget und '
    'Sparquote, senkt den geplanten Kontostand aber nicht.';
const _geschlossenSatz =
    'Auf ein geschlossenes Konto geht nichts mehr – wähle ein anderes oder keines.';
const _grau = 'Trag zuerst einen Anfangsstand ein';
const _sparrate = 'Sparrate Tagesgeld';
final _vorschau = 'Monatswert ${euro(300)} · zählt unbefristet';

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

Future<void> _oeffneAusgaben(WidgetTester tester) async {
  await _tippe(tester, find.text('Einnahmen & Ausgaben'));
  await _tippe(tester, find.textContaining('Ausgaben · '));
}

/// Öffnet den Dialog der Ausgabe [bezeichnung] aus der Liste der Ausgaben.
Future<void> _bearbeite(WidgetTester tester, String bezeichnung) async {
  if (find.byType(PostenDialog).evaluate().isEmpty &&
      find.textContaining('Ausgaben · ').evaluate().isEmpty) {
    await _oeffneAusgaben(tester);
  }
  await _tippe(tester, find.text(bezeichnung));
  expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
}

Future<void> _speichern(WidgetTester tester) async {
  await _tippe(tester, find.text('Speichern'));
  expect(find.byType(PostenDialog), findsNothing);
}

/// Das gespeicherte Zielkonto der Ausgabe [bezeichnung].
Future<int?> _gespeichert(WidgetTester tester, AppDatenbank db, String bezeichnung) async =>
    (await tester.runAsync(() =>
            (db.select(db.ausgaben)..where((a) => a.bezeichnung.equals(bezeichnung)))
                .getSingle()))!
        .zielkontoId;

Future<void> _setzeZielkonto(
    WidgetTester tester, AppDatenbank db, String bezeichnung, int? zielkonto) async {
  await tester.runAsync(() => (db.update(db.ausgaben)
        ..where((a) => a.bezeichnung.equals(bezeichnung)))
      .write(AusgabenCompanion(zielkontoId: Value(zielkonto))));
  await tester.pumpAndSettle();
}

/// Legt ein Sparkonto an, ohne Anfangsstand, wenn [anfangsstand] fehlt.
Future<int> _sparkonto(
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

Future<void> _benenne(WidgetTester tester, AppDatenbank db, int konto, String name) async {
  await tester.runAsync(() => (db.update(db.konten)..where((k) => k.id.equals(konto)))
      .write(KontenCompanion(name: Value(name))));
  await tester.pumpAndSettle();
}

/// Zwei Ausgaben und eine Einnahme; die Sparrate ohne Zielkonto. In einem
/// Zug geschrieben, damit die App nur einmal neu liest.
Future<void> _posten(AppDatenbank db) => db.batch((b) {
      for (final (bezeichnung, kategorie, betrag, notiz) in [
        (_sparrate, 'Sparen & Vorsorge', 300.0, 'Dauerauftrag am 1. des Monats'),
        ('Miete Musterstraße 5', 'Wohnen', 1150.0, ''),
      ]) {
        b.insert(
            db.ausgaben,
            AusgabenCompanion.insert(
              bezeichnung: bezeichnung,
              kategorie: kategorie,
              art: 'Fix',
              betrag: betrag,
              intervall: 'monatlich',
              notiz: Value(notiz),
            ));
      }
      b.insert(
          db.einnahmen,
          EinnahmenCompanion.insert(
            bezeichnung: 'Gehalt Jana',
            kategorie: 'Gehalt',
            betrag: 3250,
            intervall: 'monatlich',
          ));
    });

/// Der Beispielhaushalt mit den Posten im Fenster 1100 × 700; das Sparkonto
/// heißt „Tagesgeld“.
Future<(AppDatenbank, Beispielkonten)> _starte(
  WidgetTester tester, {
  List<Override> ueberschreiben = const [],
}) async {
  final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: ueberschreiben);
  await tester.runAsync(() => _posten(db));
  await tester.pumpAndSettle();
  await _benenne(tester, db, k.tagesgeld, 'Tagesgeld');
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  return (db, k);
}

/// Ob der Text [finder] mit „…“ gekürzt ist.
bool _gekuerzt(WidgetTester tester, Finder finder) =>
    tester.renderObject<RenderParagraph>(finder).didExceedMaxLines;

void main() {
  testWidgets(
      'Ausgabe: Strich, Sparkonto mit Anfangsstand wählbar, ohne grau; eigene Zeile unter '
      'Art und Notiz', (tester) async {
    final (db, k) = await _starte(tester);
    final ohne = await _sparkonto(tester, db, 'Festgeld Neu');
    await _bearbeite(tester, _sparrate);

    expect(_zielkonto(), findsOneWidget);
    expect(find.text(_hilfe), findsOneWidget);
    expect(find.text(_geschlossenSatz), findsNothing);
    expect(_wert(tester), isNull);
    // Nur offene Sparkonten – Giro, Haushaltskonto und Karten fehlen.
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
      (ohne, false),
    ]);

    // Die Zeile „Art | Notiz“ bleibt; das Feld steht darunter in voller
    // Breite und über der Vorschau.
    final art = tester.getRect(find.widgetWithText(DropdownButtonFormField<String>, 'Art'));
    final notiz = tester.getRect(find.widgetWithText(TextFormField, 'Notiz'));
    final bezeichnung = tester.getRect(find.widgetWithText(TextFormField, 'Bezeichnung'));
    final feld = tester.getRect(_zielkonto());
    final vorschau = tester.getRect(find.text(_vorschau));
    expect(notiz.top, closeTo(art.top, 0.5));
    expect(notiz.left, greaterThan(art.right));
    expect(art.width, closeTo(bezeichnung.width, 0.5));
    expect(feld.top, greaterThan(notiz.bottom));
    expect(feld.left, closeTo(art.left, 0.5));
    expect(feld.right, closeTo(notiz.right, 0.5));
    expect(vorschau.top, greaterThan(tester.getRect(find.text(_hilfe)).bottom));

    await _tippe(tester, _zielkonto());
    expect(find.text(_grau), findsOneWidget);
    expect(
      tester.getRect(find.text(_grau)).top,
      greaterThan(tester.getRect(find.text('Festgeld Neu').last).bottom - 1),
    );
    // Name und Untertitel grau, das wählbare Konto nicht.
    expect(tester.widget<Text>(find.text('Festgeld Neu').last).style?.color,
        AppFarben.textTertiaer);
    expect(tester.widget<Text>(find.text(_grau)).style?.color, AppFarben.textTertiaer);
    expect(tester.widget<Text>(find.text('Tagesgeld').last).style?.color,
        isNot(AppFarben.textTertiaer));
    // Der graue Eintrag lässt sich nicht wählen; die Liste bleibt offen.
    await tester.tap(find.text('Festgeld Neu').last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text(_grau), findsOneWidget);
    await _tippe(tester, find.text('–').last);
    expect(find.text(_grau), findsNothing);
    expect(_wert(tester), isNull);
    await _tippe(tester, find.text('Abbrechen'));

    // Auch eine neue Ausgabe bekommt das Feld, leer.
    await _tippe(tester, find.widgetWithText(FilledButton, 'Neue Ausgabe'));
    expect(_wert(tester), isNull);
    expect(find.text(_hilfe), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('nie bei einer Einnahme', (tester) async {
    await _starte(tester);
    await _tippe(tester, find.text('Einnahmen & Ausgaben'));
    await _tippe(tester, find.text('Gehalt Jana'));
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    await _tippe(tester, find.widgetWithText(FilledButton, 'Neue Einnahme'));
    expect(find.text('Neue Einnahme'), findsWidgets);
    expect(_zielkonto(), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('Vorschau nennt das gewählte Konto; Speichern schreibt es, „–“ entfernt es',
      (tester) async {
    final (db, k) = await _starte(tester);
    await _bearbeite(tester, _sparrate);
    expect(find.text(_vorschau), findsOneWidget);

    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('Tagesgeld').last);
    expect(_wert(tester), k.tagesgeld);
    expect(find.text('$_vorschau · bleibt auf Tagesgeld'), findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), k.tagesgeld);

    await _bearbeite(tester, _sparrate);
    expect(_wert(tester), k.tagesgeld);
    expect(find.text('$_vorschau · bleibt auf Tagesgeld'), findsOneWidget);
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('–').last);
    expect(find.text(_vorschau), findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), isNull);
    await beendeApp(tester);
  });

  testWidgets('Liste: Kategorie mit Zielkonto zweizeilig, ohne einzeilig wie bisher',
      (tester) async {
    final (db, k) = await _starte(tester);
    await _setzeZielkonto(tester, db, _sparrate, k.tagesgeld);
    await _oeffneAusgaben(tester);

    final zelle = find.byWidgetPredicate((w) => w is Zweizeilig && w.oben == 'Sparen & Vorsorge');
    expect(zelle, findsOneWidget);
    expect(tester.widget<Zweizeilig>(zelle).unten, '→ Tagesgeld');
    expect(
      find.descendant(of: find.byType(Zweizeilig), matching: find.text('Wohnen')),
      findsNothing,
    );
    expect(find.text('Wohnen'), findsOneWidget);
    expect(find.textContaining('→'), findsOneWidget);

    // Oben wie die einzeilige Zelle, unten klein in der Nebenfarbe.
    final text = Theme.of(tester.element(zelle)).textTheme;
    final oben = tester.widget<Text>(find.text('Sparen & Vorsorge')).style!;
    final einzeilig = tester.widget<Text>(find.text('Wohnen')).style!;
    final unten = tester.widget<Text>(find.text('→ Tagesgeld')).style!;
    expect(oben.fontSize, text.bodyMedium!.fontSize);
    expect(oben.fontWeight, einzeilig.fontWeight);
    expect(oben.fontSize, einzeilig.fontSize);
    expect(oben.color, AppFarben.textSekundaer);
    expect(einzeilig.color, AppFarben.textSekundaer);
    expect(unten.fontSize, text.bodySmall!.fontSize);
    expect(unten.color, AppFarben.textSekundaer);
    final obenRect = tester.getRect(find.text('Sparen & Vorsorge'));
    expect(tester.getRect(find.text('→ Tagesgeld')).top, greaterThanOrEqualTo(obenRect.bottom));
    expect(tester.getRect(find.text('→ Tagesgeld')).left, closeTo(obenRect.left, 0.5));

    // Ohne Zielkonto wieder einzeilig.
    await _setzeZielkonto(tester, db, _sparrate, null);
    expect(zelle, findsNothing);
    expect(find.textContaining('→'), findsNothing);
    expect(find.text('Sparen & Vorsorge'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('gespeichertes geschlossenes Konto: letzter Eintrag, Satz statt Hilfetext',
      (tester) async {
    final (db, k) = await _starte(tester);
    final alt = await _sparkonto(tester, db, 'Sparbuch alt',
        anfangsstand: 500,
        anfangsstandAm: DateTime.utc(2025, 1, 1),
        geschlossenAm: DateTime.utc(2026, 6, 30));
    await _setzeZielkonto(tester, db, _sparrate, alt);
    await _oeffneAusgaben(tester);
    expect(find.text('→ Sparbuch alt (geschlossen am 30.06.2026)'), findsOneWidget);

    await _bearbeite(tester, _sparrate);
    expect(_wert(tester), alt);
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
      (alt, true),
    ]);
    expect(find.text('Sparbuch alt (geschlossen am 30.06.2026)'), findsOneWidget);
    expect(find.text(_geschlossenSatz), findsOneWidget);
    expect(find.text(_hilfe), findsNothing);
    expect(find.text('$_vorschau · bleibt auf Sparbuch alt'), findsOneWidget);

    // Ein anderes Konto: wieder der Hilfetext.
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('Tagesgeld').last);
    expect(find.text(_geschlossenSatz), findsNothing);
    expect(find.text(_hilfe), findsOneWidget);
    expect(find.text('$_vorschau · bleibt auf Tagesgeld'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Unverändert gespeichert bleibt das geschlossene Konto.
    await _bearbeite(tester, _sparrate);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), alt);
    await beendeApp(tester);
  });

  testWidgets('mit nur einem Konto kein Feld; Speichern lässt das Zielkonto stehen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _posten(db);
      await (db.update(db.ausgaben)..where((a) => a.bezeichnung.equals(_sparrate)))
          .write(const AusgabenCompanion(zielkontoId: Value(1)));
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffneAusgaben(tester);
    // Die Liste wie mit einem Konto: nur die Kategorie.
    expect(find.byType(Zweizeilig), findsNothing);
    expect(find.textContaining('→'), findsNothing);

    await _bearbeite(tester, _sparrate);
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);
    expect(find.text(_vorschau), findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), 1);
    await beendeApp(tester);
  });

  testWidgets('ohne offenes Sparkonto und ohne Zielkonto kein Feld', (tester) async {
    final (db, k) = await _starte(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((x) => x.id.equals(k.tagesgeld)))
        .write(KontenCompanion(geschlossenAm: Value(DateTime.utc(2026, 11, 30)))));
    await tester.pumpAndSettle();

    await _bearbeite(tester, _sparrate);
    expect(_zielkonto(), findsNothing);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), isNull);
    await beendeApp(tester);
  });

  testWidgets(
      'ohne offenes Sparkonto, aber mit Zielkonto: Feld mit dem geschlossenen Konto, „–“ '
      'entfernt es', (tester) async {
    final (db, k) = await _starte(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((x) => x.id.equals(k.tagesgeld)))
        .write(KontenCompanion(geschlossenAm: Value(DateTime.utc(2026, 10, 31)))));
    await tester.pumpAndSettle();
    await _setzeZielkonto(tester, db, _sparrate, k.tagesgeld);

    await _bearbeite(tester, _sparrate);
    expect(_zielkonto(), findsOneWidget);
    expect(_wert(tester), k.tagesgeld);
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
    ]);
    expect(find.text('Tagesgeld (geschlossen am 31.10.2026)'), findsOneWidget);
    expect(find.text(_geschlossenSatz), findsOneWidget);
    expect(find.text(_hilfe), findsNothing);
    expect(find.text('$_vorschau · bleibt auf Tagesgeld'), findsOneWidget);

    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('–').last);
    expect(find.text(_hilfe), findsOneWidget);
    expect(find.text(_vorschau), findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), isNull);

    // Danach gibt es weder ein offenes Sparkonto noch ein Zielkonto.
    await _bearbeite(tester, _sparrate);
    expect(_zielkonto(), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('eine neue Ausgabe speichert das gewählte von zwei Sparkonten', (tester) async {
    final (db, k) = await _starte(tester);
    final festgeld = await _sparkonto(tester, db, 'Festgeld',
        anfangsstand: 1000, anfangsstandAm: DateTime.utc(2026, 1, 1));
    await _oeffneAusgaben(tester);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Neue Ausgabe'));
    expect([for (final e in _eintraege(tester)) (e.value, e.enabled)], [
      (null, true),
      (k.tagesgeld, true),
      (festgeld, true),
    ]);

    await tester.enterText(find.widgetWithText(TextFormField, 'Bezeichnung'), 'Sparrate Festgeld');
    await tester.enterText(find.widgetWithText(TextFormField, 'Betrag'), '150');
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await _tippe(tester, find.text('Sparen & Vorsorge').last);
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('Festgeld').last);
    expect(_wert(tester), festgeld);
    expect(find.text('Monatswert ${euro(150)} · zählt unbefristet · bleibt auf Festgeld'),
        findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, 'Sparrate Festgeld'), festgeld);
    // Die übrigen Ausgaben bleiben ohne Zielkonto.
    expect(await _gespeichert(tester, db, _sparrate), isNull);
    await beendeApp(tester);
  });

  testWidgets(
      'scheitern die Konten, fehlt das Feld auch bei bekannter Kontenzahl; Speichern lässt '
      'das Zielkonto, wie es ist', (tester) async {
    final fehler = StreamController<void>.broadcast();
    addTearDown(fehler.close);
    final (db, k) = await _starte(tester, ueberschreiben: [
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
      // Die Zahl der Konten bleibt hier fest bei „mehrere“, damit allein der
      // Dialog den Fehler der Konten bemerken muss.
      mehrereKontenProvider.overrideWithValue(true),
    ]);
    await _setzeZielkonto(tester, db, _sparrate, k.tagesgeld);
    await _bearbeite(tester, _sparrate);
    expect(_wert(tester), k.tagesgeld);
    // Die Wahl im Feld zählt nicht mehr, sobald das Feld fehlt.
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('–').last);
    expect(_wert(tester), isNull);

    // Nach dem ersten Wert liefern die Konten einen Fehler; der behaltene
    // alte Wert zählt nicht.
    fehler.addError(StateError('Lesefehler'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(PostenDialog)));
    expect(container.read(kontenProvider).hasError, isTrue);
    expect(container.read(kontenProvider).hasValue, isTrue);
    expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);
    expect(find.text(_vorschau), findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), k.tagesgeld);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets(
      'solange die Konten laden: kein Feld, Speichern lässt das Zielkonto, die Liste wartet '
      'nicht', (tester) async {
    var sperren = false;
    var freigabe = Completer<void>();
    final (db, k) = await _starte(tester, ueberschreiben: [
      kontenProvider.overrideWith((ref) async* {
        if (sperren) await freigabe.future;
        yield* ref.watch(kontenRepositoryProvider).beobachteKonten();
      }),
    ]);
    await _setzeZielkonto(tester, db, _sparrate, k.tagesgeld);
    await _bearbeite(tester, _sparrate);
    expect(_wert(tester), k.tagesgeld);
    // Die Wahl im Feld zählt nicht mehr, sobald das Feld fehlt.
    await _tippe(tester, _zielkonto());
    await _tippe(tester, find.text('–').last);
    expect(_wert(tester), isNull);

    // Die Konten laden neu; der behaltene alte Wert zählt nicht.
    sperren = true;
    freigabe = Completer<void>();
    ProviderScope.containerOf(tester.element(find.byType(PostenDialog)))
        .invalidate(kontenProvider);
    await tester.pump();
    expect(find.text('Ausgabe bearbeiten'), findsOneWidget);
    expect(_zielkonto(), findsNothing);
    expect(find.text(_hilfe), findsNothing);
    expect(find.text(_vorschau), findsOneWidget);
    await _speichern(tester);
    expect(await _gespeichert(tester, db, _sparrate), k.tagesgeld);

    // Die Liste steht, nur ohne das Zielkonto.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(_sparrate), findsOneWidget);
    expect(find.text('Sparen & Vorsorge'), findsOneWidget);
    expect(find.textContaining('→'), findsNothing);

    freigabe.complete();
    await tester.pumpAndSettle();
    expect(find.text('→ Tagesgeld'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Fenster 1100 × 700 mit sehr langem Kontonamen: Liste und Dialog ohne Überlauf',
      (tester) async {
    const lang = 'Tagesgeld für Rücklagen, Urlaub und die nächste große Anschaffung '
        'bei der Beispielbank';
    final (db, k) = await _starte(tester);
    await _benenne(tester, db, k.tagesgeld, lang);
    await _setzeZielkonto(tester, db, _sparrate, k.tagesgeld);
    await _oeffneAusgaben(tester);
    expect(tester.view.physicalSize, const Size(1100, 700));
    expect(find.text('→ $lang'), findsOneWidget);
    expect(_gekuerzt(tester, find.text('→ $lang')), isTrue);
    expect(tester.takeException(), isNull);

    await _bearbeite(tester, _sparrate);
    final imFeld = find.descendant(of: _zielkonto(), matching: find.text(lang));
    expect(imFeld, findsOneWidget);
    expect(_gekuerzt(tester, imFeld), isTrue);
    expect(find.text('$_vorschau · bleibt auf $lang'), findsOneWidget);
    await _tippe(tester, _zielkonto());
    expect(tester.takeException(), isNull);
    await _tippe(tester, find.text('–').last);
    await _tippe(tester, find.text('Abbrechen'));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });
}
