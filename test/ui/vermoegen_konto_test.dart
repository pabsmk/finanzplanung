import 'dart:async';

import 'package:drift/drift.dart' show Batch, Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_dialoge.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

const _neuer = 'Kontostand neuer';
const _uebernehmen = 'Stand übernehmen';
const _negativ = 'Der Kontostand ist negativ und lässt sich als Position nicht übernehmen.';
const _ohneAnfang = 'noch ohne Anfangsstand';
const _notgroschen = 'Tagesgeld Notgroschen';
const _giroPosition = 'Girokonto gemeinsam';
const _depot = 'ETF-Depot';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

String _bank(String tag, double stand) => 'Stand laut Bank am $tag: ${euro(stand)}';

Finder _kontofeld() => find.widgetWithText(DropdownButtonFormField<int?>, 'Geführtes Konto');
Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Die Einträge des Felds „Geführtes Konto“ in ihrer Reihenfolge.
List<DropdownMenuItem<int?>> _eintraege(WidgetTester tester) => tester
    .widget<DropdownButton<int?>>(
        find.descendant(of: _kontofeld(), matching: find.byType(DropdownButton<int?>)))
    .items!;

List<(int?, bool)> _auswahl(WidgetTester tester) =>
    [for (final e in _eintraege(tester)) (e.value, e.enabled)];

int? _wert(WidgetTester tester) => tester.state<FormFieldState<int?>>(_kontofeld()).value;

String _text(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffneVermoegen(WidgetTester tester) =>
    _tippe(tester, find.text('Vermögen & Sparziele'));

/// Öffnet den Dialog der Position [bezeichnung] aus der Tabelle.
Future<void> _bearbeite(WidgetTester tester, String bezeichnung) async {
  await _tippe(tester, find.text(bezeichnung));
  expect(find.text('Position bearbeiten'), findsOneWidget);
}

Future<void> _neuePosition(WidgetTester tester) async {
  await _tippe(tester, find.widgetWithText(FilledButton, 'Neue Position'));
  expect(find.byType(PositionDialog), findsOneWidget);
}

Future<void> _waehle(WidgetTester tester, String eintrag) async {
  await _tippe(tester, _kontofeld());
  await _tippe(tester, find.text(eintrag).last);
}

Future<void> _speichern(WidgetTester tester) async {
  await _tippe(tester, find.text('Speichern'));
  expect(find.byType(PositionDialog), findsNothing);
}

/// Schreibt in einem Zug, damit die App nur einmal neu liest.
Future<void> _schreibe(WidgetTester tester, AppDatenbank db, void Function(Batch b) inhalt) async {
  await tester.runAsync(() => db.batch(inhalt));
  await tester.pumpAndSettle();
}

void _position(
  Batch b,
  AppDatenbank db,
  String bezeichnung, {
  String art = 'Tagesgeld',
  String institut = 'Beispielbank',
  required double stand,
  DateTime? standPer,
  bool liquide = true,
  String notiz = '',
  int? konto,
}) =>
    b.insert(
        db.vermoegenspositionen,
        VermoegenspositionenCompanion.insert(
          bezeichnung: bezeichnung,
          art: art,
          institut: Value(institut),
          stand: stand,
          standPer: Value(standPer),
          liquide: Value(liquide),
          notiz: Value(notiz),
          kontoId: Value(konto),
        ));

void _abgleich(Batch b, AppDatenbank db, int konto, DateTime datum, double stand) => b.insert(
    db.kontoabgleiche,
    KontoabgleicheCompanion.insert(kontoId: konto, datum: datum, kontostand: stand));

/// Die gespeicherte Position [bezeichnung].
Future<VermoegenZeile> _gelesen(WidgetTester tester, AppDatenbank db, String bezeichnung) async =>
    (await tester.runAsync(() => (db.select(db.vermoegenspositionen)
          ..where((p) => p.bezeichnung.equals(bezeichnung)))
        .getSingle()))!;

/// Setzt die Verknüpfung der Position [bezeichnung].
Future<void> _verknuepfe(
    WidgetTester tester, AppDatenbank db, String bezeichnung, int? konto) async {
  await tester.runAsync(() => (db.update(db.vermoegenspositionen)
        ..where((p) => p.bezeichnung.equals(bezeichnung)))
      .write(VermoegenspositionenCompanion(kontoId: Value(konto))));
  await tester.pumpAndSettle();
}

/// Legt ein Konto der Art Tagesgeld an, ohne Anfangsstand, wenn er fehlt.
Future<int> _sparkonto(
  WidgetTester tester,
  AppDatenbank db,
  String name, {
  double? anfangsstand,
  DateTime? anfangsstandAm,
}) async {
  final id = (await tester.runAsync(() => db.into(db.konten).insert(KontenCompanion.insert(
        name: name,
        art: kontoartTagesgeld,
        anfangsstand: Value(anfangsstand),
        anfangsstandAm: Value(anfangsstandAm),
        position: const Value(9),
      ))))!;
  await tester.pumpAndSettle();
  return id;
}

/// Der Beispielhaushalt (Stichtag 20.11.2026) mit drei Positionen: dem
/// Tagesgeld zum 01.10.2026, dem Giro zum 31.10.2026 – dem Tag seines letzten
/// Abgleichs – und einem Depot ohne Konto. Verknüpft nur mit [verknuepft];
/// dazu die [abgleiche] als (Konto, Tag, Stand).
Future<(AppDatenbank, Beispielkonten)> _starte(
  WidgetTester tester, {
  bool verknuepft = true,
  List<(int Function(Beispielkonten), DateTime, double)> abgleiche = const [],
  List<Override> ueberschreiben = const [],
}) async {
  final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: ueberschreiben);
  await _schreibe(tester, db, (b) {
    _position(b, db, _notgroschen,
        stand: 9500,
        standPer: _tag(2026, 10, 1),
        notiz: 'Notgroschen',
        konto: verknuepft ? k.tagesgeld : null);
    _position(b, db, _giroPosition,
        art: 'Girokonto',
        institut: 'Hausbank',
        stand: 2782.95,
        standPer: _tag(2026, 10, 31),
        konto: verknuepft ? k.giro : null);
    _position(b, db, _depot,
        art: 'Depot / ETF', institut: 'Broker', stand: 18000, standPer: _tag(2025, 11, 30),
        liquide: false);
    for (final (konto, datum, stand) in abgleiche) {
      _abgleich(b, db, konto(k), datum, stand);
    }
  });
  await _oeffneVermoegen(tester);
  return (db, k);
}

/// Die Abgleiche des Tagesgelds: einer am 15.11.2026 vor dem Stichtag, einer
/// am 31.12.2026 im Voraus.
final _tagesgeldAbgleiche = <(int Function(Beispielkonten), DateTime, double)>[
  ((k) => k.tagesgeld, _tag(2026, 11, 15), 10300),
  ((k) => k.tagesgeld, _tag(2026, 12, 31), 12000),
];

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zelle „Stand per“ mit Marke, die das Datum [datum] trägt: das Datum,
/// darunter die Marke.
Finder _markenzelle(String datum) => find.byWidgetPredicate((w) =>
    w is Column &&
    w.children.length == 2 &&
    w.children.first is Text &&
    (w.children.first as Text).data == datum &&
    w.children.last is Tooltip &&
    ((w.children.last as Tooltip).child as Text?)?.data == _neuer);

/// Der Tooltip an der Marke in der Zelle mit dem Datum [datum].
Tooltip _tooltip(WidgetTester tester, String datum) => tester.widget<Tooltip>(
    find.descendant(of: _markenzelle(datum), matching: find.byType(Tooltip)));

/// Die Breite der Spalte „Stand per“ der Positionstabelle.
double _spaltenbreite(WidgetTester tester) => tester
    .getSize(find.ancestor(of: find.text('Stand per'), matching: find.byType(SizedBox)).first)
    .width;

bool _gekuerzt(WidgetTester tester, Finder finder) =>
    tester.renderObject<RenderParagraph>(finder).didExceedMaxLines;

void main() {
  testWidgets('ohne Konto mit Anfangsstand kein Feld; eine neue Position bleibt ohne Konto',
      (tester) async {
    final db = await starteApp(tester);
    await _oeffneVermoegen(tester);
    await _neuePosition(tester);
    expect(_kontofeld(), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    await tester.enterText(_feld('Position'), 'Sparbuch');
    await tester.enterText(_feld('Stand'), '1.000');
    await _speichern(tester);
    final p = await _gelesen(tester, db, 'Sparbuch');
    expect((p.stand, p.kontoId), (1000.0, null));
    await beendeApp(tester);
  });

  testWidgets(
      'eine verknüpfte Position zeigt das Feld auch ohne Anfangsstand; Speichern lässt das '
      'Konto, „–“ löst es', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.vermoegenspositionen).insert(VermoegenspositionenCompanion.insert(
          bezeichnung: 'Girokonto Hausbank',
          art: 'Girokonto',
          stand: 1500,
          kontoId: const Value(1)));
    });
    await _oeffneVermoegen(tester);
    // Eine neue Position bekommt kein Feld: Das Konto hat keinen Anfangsstand.
    await _neuePosition(tester);
    expect(_kontofeld(), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    await _bearbeite(tester, 'Girokonto Hausbank');
    expect(_kontofeld(), findsOneWidget);
    expect(_wert(tester), 1);
    expect(_auswahl(tester), [(null, true), (1, true)]);
    // Im Feld nur der Name, in der Liste darunter der Untertitel.
    expect(find.descendant(of: _kontofeld(), matching: find.text('Girokonto')), findsOneWidget);
    expect(find.text(_ohneAnfang), findsNothing);
    // Ohne Anfangsstand gibt es keinen Stand laut Bank und kein Band.
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, _kontofeld());
    expect(find.text(_ohneAnfang), findsOneWidget);
    expect(tester.widget<Text>(find.text(_ohneAnfang)).style?.color, AppFarben.textTertiaer);
    await _tippe(tester, find.text('Girokonto').last);
    await _speichern(tester);
    expect((await _gelesen(tester, db, 'Girokonto Hausbank')).kontoId, 1);

    await _bearbeite(tester, 'Girokonto Hausbank');
    await _waehle(tester, '–');
    expect(_wert(tester), isNull);
    await _speichern(tester);
    expect((await _gelesen(tester, db, 'Girokonto Hausbank')).kontoId, isNull);

    // Jetzt ist die Position nicht verknüpft, und es fehlt ein Anfangsstand.
    await _bearbeite(tester, 'Girokonto Hausbank');
    expect(_kontofeld(), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets(
      'Auswahl: offene Konten außer Kreditkarten nach der Kontenliste, keins von einer anderen '
      'Position; ein gespeichertes nicht wählbares bleibt als letzter Eintrag', (tester) async {
    final (db, k) = await _starte(tester);
    final urlaub = await _sparkonto(tester, db, 'Sparkonto Urlaub');
    await _schreibe(tester, db, (b) {
      _position(b, db, 'Alte Karte', art: 'Sonstiges', stand: 0, konto: k.karteAlt);
      _position(b, db, 'Kreditrahmen', art: 'Sonstiges', stand: 0, konto: k.visa);
    });

    // Neue Position: Tagesgeld und Giro hängen schon an Positionen.
    await _neuePosition(tester);
    expect(_wert(tester), isNull);
    expect(_auswahl(tester), [(null, true), (k.haushalt, true), (urlaub, true)]);
    await _tippe(tester, _kontofeld());
    // Ein Konto ohne Anfangsstand ist wählbar, mit Untertitel darunter.
    expect(find.text(_ohneAnfang), findsOneWidget);
    expect(
      tester.getRect(find.text(_ohneAnfang)).top,
      greaterThan(tester.getRect(find.text('Sparkonto Urlaub').last).bottom - 1),
    );
    await _tippe(tester, find.text('Sparkonto Urlaub').last);
    expect(_wert(tester), urlaub);
    expect(find.text(_ohneAnfang), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    // Die eigene Position bietet ihr Konto an, in der Reihenfolge der Kontenliste.
    await _bearbeite(tester, _notgroschen);
    expect(_wert(tester), k.tagesgeld);
    expect(_auswahl(tester),
        [(null, true), (k.haushalt, true), (k.tagesgeld, true), (urlaub, true)]);
    await _tippe(tester, find.text('Abbrechen'));
    await _bearbeite(tester, _giroPosition);
    expect(_auswahl(tester),
        [(null, true), (k.giro, true), (k.haushalt, true), (urlaub, true)]);
    await _tippe(tester, find.text('Abbrechen'));

    // Geschlossen oder Kreditkarte: nur noch als letzter Eintrag.
    await _bearbeite(tester, 'Alte Karte');
    expect(_wert(tester), k.karteAlt);
    expect(_auswahl(tester),
        [(null, true), (k.haushalt, true), (urlaub, true), (k.karteAlt, true)]);
    expect(
      find.descendant(
        of: _kontofeld(),
        matching: find.text('Karte alt (geschlossen am 31.03.2026)'),
      ),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen'));
    await _bearbeite(tester, 'Kreditrahmen');
    expect(_auswahl(tester),
        [(null, true), (k.haushalt, true), (urlaub, true), (k.visa, true)]);
    expect(find.descendant(of: _kontofeld(), matching: find.text('Visa Beispielbank')),
        findsOneWidget);
    // Unverändert gespeichert bleibt die Verknüpfung.
    await _speichern(tester);
    expect((await _gelesen(tester, db, 'Kreditrahmen')).kontoId, k.visa);
    expect((await _gelesen(tester, db, 'Alte Karte')).kontoId, k.karteAlt);
    await beendeApp(tester);
  });

  testWidgets('Speichern schreibt die Wahl; die Wahl schlägt weder Art noch Institut vor',
      (tester) async {
    final (db, k) = await _starte(tester, verknuepft: false);
    await _neuePosition(tester);
    expect(_auswahl(tester), [
      (null, true),
      (k.giro, true),
      (k.haushalt, true),
      (k.tagesgeld, true),
    ]);
    await tester.enterText(_feld('Position'), 'Haushaltsgeld');
    await tester.enterText(_feld('Stand'), '700');
    await _waehle(tester, 'Haushaltskonto');
    expect(_wert(tester), k.haushalt);
    expect(_text(tester, 'Institut'), '');
    await _speichern(tester);
    final p = await _gelesen(tester, db, 'Haushaltsgeld');
    expect((p.art, p.institut, p.stand, p.kontoId), ('Girokonto', '', 700.0, k.haushalt));

    await _bearbeite(tester, _notgroschen);
    await _waehle(tester, 'Tagesgeld Beispielbank');
    await _speichern(tester);
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.tagesgeld);
    // Die übrigen Positionen bleiben ohne Konto.
    expect((await _gelesen(tester, db, _giroPosition)).kontoId, isNull);
    expect((await _gelesen(tester, db, _depot)).kontoId, isNull);
    await beendeApp(tester);
  });

  testWidgets(
      'Band unter dem Feld: folgt Kontowahl und „Stand per“; „Stand übernehmen“ füllt nur '
      'Stand und Stand per', (tester) async {
    final (db, k) = await _starte(tester, abgleiche: [
      ..._tagesgeldAbgleiche,
      ((k) => k.haushalt, _tag(2026, 11, 19), 650),
    ]);
    final band = _bank('15.11.2026', 10300);
    await _bearbeite(tester, _notgroschen);
    expect(find.text(band), findsOneWidget);
    expect(find.widgetWithText(TextButton, _uebernehmen), findsOneWidget);
    expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).typ, StatusTyp.info);

    // Reihenfolge: [Art, Institut], Feld in voller Breite, Band, [Stand, Stand per].
    final art = tester.getRect(find.widgetWithText(DropdownButtonFormField<String>, 'Art'));
    final institut = tester.getRect(_feld('Institut'));
    final feld = tester.getRect(_kontofeld());
    final bandRect = tester.getRect(find.byType(Hinweisband));
    final stand = tester.getRect(_feld('Stand'));
    final standPer = tester.getRect(_feld('Stand per'));
    expect(feld.top, greaterThan(art.bottom));
    expect(feld.left, closeTo(art.left, 0.5));
    expect(feld.right, closeTo(institut.right, 0.5));
    expect(bandRect.top, greaterThan(feld.bottom));
    expect(stand.top, greaterThan(bandRect.bottom));
    expect(standPer.top, closeTo(stand.top, 0.5));

    // „Stand per“: am selben Tag nicht neuer, einen Tag früher schon, leer auch;
    // ein halb getipptes Datum zeigt nichts.
    for (final (eingabe, zeigt) in [
      ('15.11.2026', false),
      ('14.11.2026', true),
      ('', true),
      ('abc', false),
      ('20.11.2026', false),
      ('01.10.2026', true),
    ]) {
      await tester.enterText(_feld('Stand per'), eingabe);
      await tester.pump();
      expect(find.text(band), zeigt ? findsOneWidget : findsNothing, reason: eingabe);
    }

    // Kontowahl: Das Haushaltskonto steht am 19.11. bei 650,00 €, ab „Stand
    // per“ 19.11. nicht mehr neuer; ohne Konto kein Band. Das Giro hängt an
    // der anderen Position und steht nicht zur Wahl.
    expect(_auswahl(tester), [(null, true), (k.haushalt, true), (k.tagesgeld, true)]);
    await _waehle(tester, 'Haushaltskonto');
    expect(find.text(_bank('19.11.2026', 650)), findsOneWidget);
    expect(find.text(band), findsNothing);
    await tester.enterText(_feld('Stand per'), '19.11.2026');
    await tester.pump();
    expect(find.byType(Hinweisband), findsNothing);
    await tester.enterText(_feld('Stand per'), '01.10.2026');
    await tester.pump();
    await _waehle(tester, '–');
    expect(find.byType(Hinweisband), findsNothing);
    await _waehle(tester, 'Tagesgeld Beispielbank');
    expect(find.text(band), findsOneWidget);

    await _tippe(tester, find.widgetWithText(TextButton, _uebernehmen));
    expect(_text(tester, 'Stand'), '10.300,00');
    expect(_text(tester, 'Stand per'), '15.11.2026');
    expect(find.byType(Hinweisband), findsNothing);
    expect(_text(tester, 'Position'), _notgroschen);
    expect(_text(tester, 'Institut'), 'Beispielbank');
    expect(_text(tester, 'Notiz'), 'Notgroschen');
    // Gespeichert ist noch nichts.
    var p = await _gelesen(tester, db, _notgroschen);
    expect((p.stand, p.standPer), (9500.0, _tag(2026, 10, 1)));

    await _speichern(tester);
    p = await _gelesen(tester, db, _notgroschen);
    expect(
      (p.stand, p.standPer, p.kontoId, p.art, p.institut, p.liquide, p.notiz),
      (10300.0, _tag(2026, 11, 15), k.tagesgeld, 'Tagesgeld', 'Beispielbank', true,
          'Notgroschen'),
    );
    // Danach ist der Stand nicht mehr neuer: keine Marke, kein Band.
    expect(find.text(_neuer), findsNothing);
    await _bearbeite(tester, _notgroschen);
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('gleicher Betrag mit neuerem Tag: Band und Marke; „Stand übernehmen“ setzt den Tag',
      (tester) async {
    final (db, k) = await _starte(tester, abgleiche: [
      ((k) => k.giro, _tag(2026, 11, 19), 2782.95),
    ]);
    final text = _bank('19.11.2026', 2782.95);
    expect(_markenzelle('31.10.2026'), findsOneWidget);
    await _bearbeite(tester, _giroPosition);
    expect(find.text(text), findsOneWidget);
    await _tippe(tester, find.widgetWithText(TextButton, _uebernehmen));
    expect((_text(tester, 'Stand'), _text(tester, 'Stand per')), ('2.782,95', '19.11.2026'));
    await _speichern(tester);
    final p = await _gelesen(tester, db, _giroPosition);
    expect((p.stand, p.standPer, p.kontoId), (2782.95, _tag(2026, 11, 19), k.giro));
    expect(find.text(_neuer), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('negativer Stand: das Band nennt nur den Grund, ohne Aktion', (tester) async {
    final (db, k) = await _starte(tester, abgleiche: [
      ((k) => k.giro, _tag(2026, 11, 19), -150),
    ]);
    // Die Tabelle markiert die Position trotzdem.
    expect(_markenzelle('31.10.2026'), findsOneWidget);
    expect(_tooltip(tester, '31.10.2026').message, _bank('19.11.2026', -150));

    await _bearbeite(tester, _giroPosition);
    expect(find.text(_negativ), findsOneWidget);
    expect(find.text(_uebernehmen), findsNothing);
    expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).aktion, isNull);
    expect(find.textContaining('Stand laut Bank'), findsNothing);
    // Gespeichert bleibt alles, wie es war.
    await _speichern(tester);
    final p = await _gelesen(tester, db, _giroPosition);
    expect((p.stand, p.standPer, p.kontoId), (2782.95, _tag(2026, 10, 31), k.giro));
    await beendeApp(tester);
  });

  testWidgets(
      'Stände nach dem Stichtag zählen nicht: ein Abgleich im Voraus und ein künftiger '
      'Anfangsstand geben weder Marke noch Band', (tester) async {
    final (db, k) = await _starte(tester, abgleiche: [
      ((k) => k.tagesgeld, _tag(2026, 12, 31), 12000),
    ]);
    // Das Tagesgeld steht zuletzt am 30.06.2026 laut Bank – vor dem 01.10.2026.
    expect(find.text(_neuer), findsNothing);
    await _bearbeite(tester, _notgroschen);
    expect(_kontofeld(), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    // Erst ohne „Stand per“ zählt der Stand vom 30.06.2026 – nicht der vom 31.12.
    await tester.enterText(_feld('Stand per'), '');
    await tester.pump();
    expect(find.text(_bank('30.06.2026', 9300)), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Ein Konto, dessen Anfangsstand erst am 01.12.2026 gilt.
    final festgeld = await _sparkonto(tester, db, 'Festgeld neu',
        anfangsstand: 5000, anfangsstandAm: _tag(2026, 12, 1));
    await _schreibe(tester, db, (b) {
      _position(b, db, 'Festgeld Hausbank', art: 'Festgeld', stand: 5000, konto: festgeld);
    });
    expect(find.text(_neuer), findsNothing);
    await _bearbeite(tester, 'Festgeld Hausbank');
    expect(_wert(tester), festgeld);
    expect(_text(tester, 'Stand per'), '');
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.tagesgeld);
    await beendeApp(tester);
  });

  testWidgets(
      'die Grenze ist der Stichtag selbst: ein Abgleich am Tag danach zählt nicht, einer am '
      'Stichtag schon', (tester) async {
    final (db, k) = await _starte(tester, abgleiche: [
      ((k) => k.giro, _tag(2026, 11, 21), 3000),
    ]);
    expect(find.text(_neuer), findsNothing);
    await _bearbeite(tester, _giroPosition);
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    await _schreibe(tester, db, (b) => _abgleich(b, db, k.giro, _tag(2026, 11, 20), 2900));
    expect(_markenzelle('31.10.2026'), findsOneWidget);
    expect(_tooltip(tester, '31.10.2026').message, _bank('20.11.2026', 2900));
    await _bearbeite(tester, _giroPosition);
    expect(find.text(_bank('20.11.2026', 2900)), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets(
      'Tabelle: Marke unter dem Datum nur bei neuerem Stand laut Bank; Kennzahlen und Werte '
      'zum Festhalten bleiben', (tester) async {
    final (db, k) = await _starte(tester, verknuepft: false, abgleiche: _tagesgeldAbgleiche);
    final vorher = _kennzahlen(tester);
    expect(vorher.first, ('Gesamtvermögen', euro(30282.95), 'davon liquide ${euro(12282.95)}'));
    expect(find.text(_neuer), findsNothing);
    // Ohne Marke ist die Spalte so breit wie bisher.
    expect(_spaltenbreite(tester), 96);

    await _verknuepfe(tester, db, _notgroschen, k.tagesgeld);
    await _verknuepfe(tester, db, _giroPosition, k.giro);
    // Nur das Tagesgeld kennt einen neueren Stand; das Giro steht am Tag seines
    // Abgleichs, das Depot hat kein Konto.
    expect(find.text(_neuer), findsOneWidget);
    expect(_spaltenbreite(tester), 112);
    final zelle = _markenzelle('01.10.2026');
    expect(zelle, findsOneWidget);
    expect(find.text('31.10.2026'), findsOneWidget);
    expect(find.text('30.11.2025'), findsOneWidget);
    // Der Tooltip gehört zur Marke, nicht zum Datum.
    expect(_tooltip(tester, '01.10.2026').message, _bank('15.11.2026', 10300));
    expect(
      find.ancestor(of: find.text('01.10.2026'), matching: find.byType(Tooltip)),
      findsNothing,
    );
    // Datum wie die übrigen, darunter klein in der Warnfarbe.
    final text = Theme.of(tester.element(zelle)).textTheme;
    final datum = tester.widget<Text>(find.text('01.10.2026')).style!;
    final marke = tester.widget<Text>(find.text(_neuer)).style!;
    final ohne = tester.widget<Text>(find.text('31.10.2026')).style!;
    expect((datum.fontSize, datum.fontWeight, datum.color),
        (ohne.fontSize, ohne.fontWeight, ohne.color));
    expect((marke.fontSize, marke.color), (text.bodySmall!.fontSize, AppFarben.statusWarnung));
    expect(tester.getRect(find.text(_neuer)).top,
        greaterThanOrEqualTo(tester.getRect(find.text('01.10.2026')).bottom));
    // Die Marke steht ganz da, auch im Fenster 1100 × 700.
    expect(_gekuerzt(tester, find.text(_neuer)), isFalse);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(_gekuerzt(tester, find.text(_neuer)), isFalse);
    tester.view.physicalSize = const Size(1440, 960);
    await tester.pumpAndSettle();

    // Nichts wird fortgeschrieben.
    expect(_kennzahlen(tester), vorher);
    await _tippe(tester, find.text('Stand festhalten'));
    expect(_text(tester, 'Vermögen'), zahlText(30282.95));
    expect(_text(tester, 'Davon liquide'), zahlText(12282.95));
    expect(_text(tester, 'Kontostand Girokonto'), zahlText(2782.95));
    await _tippe(tester, find.text('Abbrechen'));
    final p = await _gelesen(tester, db, _notgroschen);
    expect((p.stand, p.standPer), (9500.0, _tag(2026, 10, 1)));
    await beendeApp(tester);
  });

  testWidgets(
      'scheitern die Konten, fehlen Feld, Band und Marke; Speichern lässt die Verknüpfung',
      (tester) async {
    final fehler = StreamController<void>.broadcast();
    addTearDown(fehler.close);
    final (db, k) = await _starte(tester, abgleiche: _tagesgeldAbgleiche, ueberschreiben: [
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
    expect(find.text(_neuer), findsOneWidget);
    await _bearbeite(tester, _notgroschen);
    expect(_wert(tester), k.tagesgeld);
    // Die Wahl im Feld zählt nicht mehr, sobald das Feld fehlt.
    await _waehle(tester, '–');
    expect(_wert(tester), isNull);

    // Nach dem ersten Wert liefern die Konten einen Fehler; der behaltene alte
    // Wert zählt nicht.
    fehler.addError(StateError('Lesefehler'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(PositionDialog)));
    expect(container.read(kontenProvider).hasError, isTrue);
    expect(container.read(kontenProvider).hasValue, isTrue);
    expect(_kontofeld(), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    await _speichern(tester);
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.tagesgeld);
    expect(find.text(_neuer), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets(
      'solange die Konten neu laden: kein Feld, kein Band, Speichern lässt die Verknüpfung; '
      'die Tabelle wartet nicht', (tester) async {
    var sperren = false;
    var freigabe = Completer<void>();
    final (db, k) = await _starte(tester, abgleiche: _tagesgeldAbgleiche, ueberschreiben: [
      kontenProvider.overrideWith((ref) async* {
        if (sperren) await freigabe.future;
        yield* ref.watch(kontenRepositoryProvider).beobachteKonten();
      }),
    ]);
    await _bearbeite(tester, _notgroschen);
    await _waehle(tester, '–');
    expect(_wert(tester), isNull);

    sperren = true;
    freigabe = Completer<void>();
    ProviderScope.containerOf(tester.element(find.byType(PositionDialog)))
        .invalidate(kontenProvider);
    await tester.pump();
    expect(find.text('Position bearbeiten'), findsOneWidget);
    expect(_kontofeld(), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    await _speichern(tester);
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.tagesgeld);

    // Die Tabelle steht, nur ohne Marke.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(_notgroschen), findsOneWidget);
    expect(find.text(_neuer), findsNothing);
    freigabe.complete();
    await tester.pumpAndSettle();
    expect(find.text(_neuer), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets(
      'scheitern die Abgleiche, fehlen Band und Marke; das Feld bleibt, Speichern schreibt die '
      'Wahl', (tester) async {
    final fehler = StreamController<void>.broadcast();
    addTearDown(fehler.close);
    final (db, k) = await _starte(tester, abgleiche: _tagesgeldAbgleiche, ueberschreiben: [
      kontoabgleicheProvider.overrideWith((ref) {
        final abgleiche = StreamController<List<KontoabgleichZeile>>();
        final ausDb = ref
            .watch(kontoabgleicheRepositoryProvider)
            .beobachteAbgleiche()
            .listen(abgleiche.add, onError: abgleiche.addError);
        final ausTest = fehler.stream.listen(null, onError: abgleiche.addError);
        ref.onDispose(() {
          ausDb.cancel();
          ausTest.cancel();
          abgleiche.close();
        });
        return abgleiche.stream;
      }),
    ]);
    expect(find.text(_neuer), findsOneWidget);
    await _bearbeite(tester, _notgroschen);
    expect(find.text(_bank('15.11.2026', 10300)), findsOneWidget);

    // Nach dem ersten Wert liefern die Abgleiche einen Fehler; der behaltene
    // alte Stand zählt nicht.
    fehler.addError(StateError('Lesefehler'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(PositionDialog)));
    expect(container.read(kontoabgleicheProvider).hasError, isTrue);
    expect(container.read(kontoabgleicheProvider).hasValue, isTrue);
    expect(_kontofeld(), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    await _waehle(tester, 'Haushaltskonto');
    expect(find.byType(Hinweisband), findsNothing);
    await _speichern(tester);
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.haushalt);
    expect(find.text(_neuer), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('solange die Abgleiche neu laden: kein Band und keine Marke', (tester) async {
    var sperren = false;
    var freigabe = Completer<void>();
    await _starte(tester, abgleiche: _tagesgeldAbgleiche, ueberschreiben: [
      kontoabgleicheProvider.overrideWith((ref) async* {
        if (sperren) await freigabe.future;
        yield* ref.watch(kontoabgleicheRepositoryProvider).beobachteAbgleiche();
      }),
    ]);
    await _bearbeite(tester, _notgroschen);
    expect(find.text(_bank('15.11.2026', 10300)), findsOneWidget);

    sperren = true;
    freigabe = Completer<void>();
    ProviderScope.containerOf(tester.element(find.byType(PositionDialog)))
        .invalidate(kontoabgleicheProvider);
    await tester.pump();
    expect(_kontofeld(), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text(_neuer), findsNothing);
    expect(find.text(_notgroschen), findsOneWidget);

    freigabe.complete();
    await tester.pumpAndSettle();
    expect(find.text(_neuer), findsOneWidget);
    await _bearbeite(tester, _notgroschen);
    expect(find.text(_bank('15.11.2026', 10300)), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('solange die Positionen neu laden: kein Feld, Speichern lässt die Verknüpfung',
      (tester) async {
    var sperren = false;
    var freigabe = Completer<void>();
    final (db, k) = await _starte(tester, abgleiche: _tagesgeldAbgleiche, ueberschreiben: [
      vermoegenspositionenProvider.overrideWith((ref) async* {
        if (sperren) await freigabe.future;
        yield* ref.watch(vermoegenRepositoryProvider).beobachtePositionen();
      }),
    ]);
    await _bearbeite(tester, _notgroschen);
    await _waehle(tester, '–');
    expect(_wert(tester), isNull);

    sperren = true;
    freigabe = Completer<void>();
    ProviderScope.containerOf(tester.element(find.byType(PositionDialog)))
        .invalidate(vermoegenspositionenProvider);
    await tester.pump();
    expect(find.text('Position bearbeiten'), findsOneWidget);
    expect(_kontofeld(), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    await _speichern(tester);
    freigabe.complete();
    await tester.pumpAndSettle();
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.tagesgeld);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets(
      'hängt das gewählte Konto inzwischen an einer anderen Position, bleibt es als letzter '
      'Eintrag, und Speichern lässt die gespeicherte Verknüpfung', (tester) async {
    final (db, k) = await _starte(tester);
    await _bearbeite(tester, _notgroschen);
    await _waehle(tester, 'Haushaltskonto');
    expect(_wert(tester), k.haushalt);

    await _verknuepfe(tester, db, _depot, k.haushalt);
    expect(_auswahl(tester), [(null, true), (k.tagesgeld, true), (k.haushalt, true)]);
    expect(_wert(tester), k.haushalt);
    await _speichern(tester);
    expect((await _gelesen(tester, db, _notgroschen)).kontoId, k.tagesgeld);
    expect((await _gelesen(tester, db, _depot)).kontoId, k.haushalt);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  // Bei einer neuen Position steht „Stand per“ auf dem Stichtag; ein Stand laut
  // Bank bis zum Stichtag ist dann nie neuer. Früher erschien das Band deshalb
  // erst, wenn man das Datum leerte – gerade beim Anlegen eines Kontos als
  // Position, wo das Angebot am meisten nützt. Jetzt zählt bei leerem „Stand“
  // allein, ob das Konto einen Stand laut Bank hat.
  testWidgets(
      'neue Position mit leerem Stand: das Band erscheint sofort und folgt dem Feld „Stand“; '
      '„Stand übernehmen“ füllt beide Felder', (tester) async {
    await _starte(tester, verknuepft: false, abgleiche: [
      ((k) => k.haushalt, _tag(2026, 11, 19), 650),
    ]);
    final band = _bank('19.11.2026', 650);
    await _neuePosition(tester);
    expect((_text(tester, 'Stand'), _text(tester, 'Stand per')), ('', '20.11.2026'));
    // Ohne gewähltes Konto kein Band.
    expect(find.byType(Hinweisband), findsNothing);
    await _waehle(tester, 'Haushaltskonto');
    expect(find.text(band), findsOneWidget);
    expect(find.widgetWithText(TextButton, _uebernehmen), findsOneWidget);
    expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).typ, StatusTyp.info);

    // Mit einem Eintrag in „Stand“ zählt wieder nur ein neuerer Stand: „Stand
    // per“ 20.11. ist nicht älter als der 19.11. Auch ein unlesbarer Eintrag
    // ist nicht leer; nur Leerzeichen zählen als leer.
    for (final (eingabe, zeigt) in [
      ('700', false),
      ('', true),
      ('abc', false),
      ('   ', true),
      ('650,00', false),
      ('', true),
    ]) {
      await tester.enterText(_feld('Stand'), eingabe);
      await tester.pump();
      expect(find.text(band), zeigt ? findsOneWidget : findsNothing, reason: eingabe);
    }
    // Bei leerem Stand hält auch ein halb getipptes Datum das Band nicht auf;
    // mit einem Betrag zeigt es dann keines.
    await tester.enterText(_feld('Stand per'), '20.11.202');
    await tester.pump();
    expect(find.text(band), findsOneWidget);
    await tester.enterText(_feld('Stand'), '700');
    await tester.pump();
    expect(find.byType(Hinweisband), findsNothing);
    await tester.enterText(_feld('Stand'), '');
    await tester.pump();
    expect(find.text(band), findsOneWidget);
    await tester.enterText(_feld('Stand per'), '20.11.2026');
    await tester.pump();

    // Ohne Konto verschwindet es, mit dem Konto ist es wieder da.
    await _waehle(tester, '–');
    expect(find.byType(Hinweisband), findsNothing);
    await _waehle(tester, 'Haushaltskonto');
    expect(find.text(band), findsOneWidget);

    await _tippe(tester, find.widgetWithText(TextButton, _uebernehmen));
    expect((_text(tester, 'Stand'), _text(tester, 'Stand per')), ('650,00', '19.11.2026'));
    expect(find.byType(Hinweisband), findsNothing);
    expect((_text(tester, 'Position'), _text(tester, 'Institut')), ('', ''));
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text(_neuer), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('neue Position mit negativem Stand laut Bank: das Band nennt nur den Grund',
      (tester) async {
    await _starte(tester, verknuepft: false, abgleiche: [
      ((k) => k.haushalt, _tag(2026, 11, 19), -150),
    ]);
    await _neuePosition(tester);
    await _waehle(tester, 'Haushaltskonto');
    expect(find.text(_negativ), findsOneWidget);
    expect(find.text(_uebernehmen), findsNothing);
    expect(tester.widget<Hinweisband>(find.byType(Hinweisband)).aktion, isNull);
    expect(find.textContaining('Stand laut Bank'), findsNothing);
    expect(_text(tester, 'Stand'), '');
    // Mit einem Betrag ist der Stand vom 19.11. nicht neuer als der 20.11.
    await tester.enterText(_feld('Stand'), '100');
    await tester.pump();
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets(
      'neue Position mit einem Konto, das erst nach dem Stichtag einen Stand hat: kein Band',
      (tester) async {
    final (db, _) = await _starte(tester, verknuepft: false);
    final festgeld = await _sparkonto(tester, db, 'Festgeld neu',
        anfangsstand: 5000, anfangsstandAm: _tag(2026, 12, 1));
    await _schreibe(tester, db, (b) => _abgleich(b, db, festgeld, _tag(2026, 12, 15), 5100));
    await _neuePosition(tester);
    await _waehle(tester, 'Festgeld neu');
    expect(_wert(tester), festgeld);
    expect(_text(tester, 'Stand'), '');
    expect(find.byType(Hinweisband), findsNothing);
    await tester.enterText(_feld('Stand per'), '');
    await tester.pump();
    expect(find.byType(Hinweisband), findsNothing);
    // Zum Vergleich: Das Haushaltskonto steht zuletzt am 30.09.2026 laut Bank.
    await _waehle(tester, 'Haushaltskonto');
    expect(find.text(_bank('30.09.2026', 580)), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets(
      'bestehende Position mit Stand am Tag des Stands laut Bank: kein Band; erst mit leerem '
      'Stand bietet es ihn an', (tester) async {
    await _starte(tester);
    expect(find.text(_neuer), findsNothing);
    await _bearbeite(tester, _giroPosition);
    expect((_text(tester, 'Stand'), _text(tester, 'Stand per')), ('2.782,95', '31.10.2026'));
    expect(_kontofeld(), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    await tester.enterText(_feld('Stand'), '');
    await tester.pump();
    expect(find.text(_bank('31.10.2026', 2782.95)), findsOneWidget);
    await tester.enterText(_feld('Stand'), '2.782,95');
    await tester.pump();
    expect(find.byType(Hinweisband), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    // Die Marke in der Tabelle bleibt, wie sie war.
    expect(find.text(_neuer), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Fenster 1100 × 700 mit sehr langem Kontonamen: Dialog und Tabelle ohne Überlauf',
      (tester) async {
    const lang = 'Tagesgeld für Rücklagen, Urlaub und die nächste große Anschaffung '
        'bei der Beispielbank';
    final (db, k) = await _starte(tester, abgleiche: _tagesgeldAbgleiche);
    await tester.runAsync(() => (db.update(db.konten)..where((x) => x.id.equals(k.tagesgeld)))
        .write(const KontenCompanion(name: Value(lang))));
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(_markenzelle('01.10.2026'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _bearbeite(tester, _notgroschen);
    final imFeld = find.descendant(of: _kontofeld(), matching: find.text(lang));
    expect(imFeld, findsOneWidget);
    expect(_gekuerzt(tester, imFeld), isTrue);
    expect(find.text(_bank('15.11.2026', 10300)), findsOneWidget);
    await _tippe(tester, _kontofeld());
    expect(tester.takeException(), isNull);
    await _tippe(tester, find.text('–').last);
    await _tippe(tester, find.text('Abbrechen'));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });
}
