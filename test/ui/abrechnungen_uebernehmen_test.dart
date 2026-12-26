import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/jahresabschluss/abrechnungen_uebernehmen_dialog.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bescheid_daten.dart';
import 'test_app.dart';

const _titel = 'Einmalige Posten ins Jahr 2027 übernehmen';

AbrechnungenCompanion _abrechnung(
  String name,
  DateTime? faelligAm,
  double betrag, {
  bool beruecksichtigen = true,
  String quelle = '',
  DateTime? bezahltAm,
  double? istBetrag,
}) =>
    AbrechnungenCompanion(
      name: Value(name),
      faelligAm: Value(faelligAm),
      betrag: Value(betrag),
      quelle: Value(quelle),
      beruecksichtigen: Value(beruecksichtigen),
      bezahltAm: Value(bezahltAm),
      istBetrag: Value(istBetrag),
    );

/// Für Dialoge ohne Datenbank: Kein Posten gehört zu einem Steuerbescheid.
final _ohneSteuerposten = steuerpostenProvider.overrideWithValue(const AsyncData({}));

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

/// Abgehakte Posten 2026 mit und ohne tatsächlichen Betrag. Geschrieben wird
/// direkt in die Tabelle – so auch ein tatsächlicher Betrag ohne Haken, den die
/// Oberfläche nie anlegt.
Future<void> _mitIst(AppDatenbank db) async {
  await db.delete(db.abrechnungen).go();
  final bezahlt = DateTime.utc(2026, 11, 20);
  for (final a in [
    _abrechnung('Zahnarzt', DateTime.utc(2026, 2, 20), -100, bezahltAm: bezahlt, istBetrag: 30),
    _abrechnung('Gutschrift', DateTime.utc(2026, 3, 10), 50, bezahltAm: bezahlt, istBetrag: 0),
    _abrechnung('Winzig', DateTime.utc(2026, 3, 11), -40, bezahltAm: bezahlt, istBetrag: 0.004),
    _abrechnung('Wie geplant', DateTime.utc(2026, 3, 12), -60, bezahltAm: bezahlt),
    _abrechnung('Knapp', DateTime.utc(2026, 3, 13), -70, bezahltAm: bezahlt, istBetrag: -70.004),
    _abrechnung('Ohne Haken', DateTime.utc(2026, 3, 14), -80, istBetrag: -95),
    _abrechnung('Strom', DateTime.utc(2026, 3, 15), -86, bezahltAm: bezahlt, istBetrag: -99),
    _abrechnung('Strom', DateTime.utc(2027, 3, 15), -86),
    _abrechnung(
      'Nebenkostenabrechnung',
      DateTime.utc(2026, 11, 14),
      -297.15,
      bezahltAm: bezahlt,
      istBetrag: -320,
    ),
    _abrechnung(
      'Kombi 2025',
      DateTime.utc(2026, 2, 4),
      -50,
      beruecksichtigen: false,
      bezahltAm: bezahlt,
      istBetrag: -65,
    ),
  ]) {
    await db.into(db.abrechnungen).insert(a);
  }
}

/// Trägt ein wie das echte Repository und kehrt erst zurück, wenn [frei]
/// erfüllt ist.
class _LangsamesRepository extends AbrechnungenRepository {
  _LangsamesRepository(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<int> uebernehmen(List<AbrechnungenCompanion> neue) async {
    final anzahl = await super.uebernehmen(neue);
    await frei.future;
    return anzahl;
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

const _zahnarztZeile = '20.02.2026 → 20.02.2027 · Guthaben · Betrag laut Ist';
const _gutschriftZeile = '10.03.2026 → 10.03.2027 · Guthaben';
const _winzigZeile = '11.03.2026 → 11.03.2027 · Nachzahlung';
const _wieGeplantZeile = '12.03.2026 → 12.03.2027 · Nachzahlung';
const _knappZeile = '13.03.2026 → 13.03.2027 · Nachzahlung';
const _ohneHakenZeile = '14.03.2026 → 14.03.2027 · Nachzahlung';
const _nachzahlungIstZeile = '14.11.2026 → 14.11.2027 · Nachzahlung · Betrag laut Ist';
const _kombiZeile = 'aus „Kombi 2025“ · 04.02.2026 → 04.02.2027 · Nachzahlung · '
    'Betrag laut Ist · nicht im Plan berücksichtigt';

void main() {
  testWidgets('zeigt die einmaligen Posten des Jahres mit neuem Datum und neuem Namen',
      (tester) async {
    await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);

    expect(find.text(_titel), findsOneWidget);
    expect(
      find.text('Die einmaligen Posten aus 2026, je mit demselben Tag ein Jahr später. Kreuze '
          'an, was 2027 wiederkommt, und passe die Beträge an – vorgeschlagen ist der '
          'tatsächliche Betrag, wenn du einen festgehalten hast. Die Posten aus 2026 bleiben '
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

  /// Verknüpft „Einkommensteuer 2025“ mit einem Steuerbescheid.
  Future<void> steuerpostenVerknuepfen(AppDatenbank db) async {
    final posten = await (db.select(db.abrechnungen)
          ..where((a) => a.name.equals('Einkommensteuer 2025')))
        .getSingle();
    await bescheid(db, Belegperson.gemeinsam, 1045.3, jahr: 2025, postenId: posten.id);
  }

  testWidgets('ein Posten zu einem Steuerbescheid fehlt, auch beim nächsten Öffnen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    // Ohne Verknüpfung ist es ein Posten wie jeder andere.
    await _oeffnen(tester);
    expect(find.text(_steuerZeile), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.runAsync(() => steuerpostenVerknuepfen(db));
    await tester.pumpAndSettle();
    await _oeffnen(tester);
    expect(find.text(_steuerZeile), findsNothing);
    expect(find.text(_stromZeile), findsOneWidget);
    expect(find.text('2 von 4 ausgewählt'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Steuerposten laden noch oder sind nicht lesbar: Kreis und Fehler',
      (tester) async {
    for (final (stand, kreis, fehler) in [
      (const AsyncLoading<Set<int>>(), findsOneWidget, findsNothing),
      (AsyncError<Set<int>>('kaputt', StackTrace.empty), findsNothing, findsOneWidget),
    ]) {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          abrechnungenProvider.overrideWith((ref) => Stream.value(const [])),
          steuerpostenProvider.overrideWithValue(stand),
        ],
        child: const MaterialApp(home: AbrechnungenUebernehmenDialog(jahr: 2026)),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), kreis);
      expect(
        find.text('Die einmaligen Posten konnten nicht gelesen werden: kaputt'),
        fehler,
      );
      expect(_uebernehmen(tester).onPressed, isNull);
    }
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

  testWidgets('bei vielen Posten rollt „Übernehmen“ zum obersten Fehler, Ankreuzen rollt nicht',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.delete(db.abrechnungen).go();
      for (var i = 1; i <= 20; i++) {
        await db.into(db.abrechnungen).insert(
              _abrechnung('Posten $i', DateTime.utc(2026, 5, i), -10.0 * i),
            );
      }
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffnen(tester);
    final vorher = await _alle(tester, db);
    String zeile(int tag) {
      final t = '$tag'.padLeft(2, '0');
      return '$t.05.2026 → $t.05.2027 · Nachzahlung';
    }

    for (final tag in [1, 8]) {
      await tester.ensureVisible(_kaestchen(zeile(tag)));
      await tester.pumpAndSettle();
      if (!tester.widget<Checkbox>(_kaestchen(zeile(tag))).value!) {
        await tester.tap(_kaestchen(zeile(tag)));
        await tester.pumpAndSettle();
      }
      await tester.enterText(_betrag(zeile(tag)), '');
      await tester.pumpAndSettle();
    }
    final inhalt = find
        .descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView))
        .first;
    final rollen = tester
        .state<ScrollableState>(
          find.descendant(of: inhalt, matching: find.byType(Scrollable)).first,
        )
        .position;
    await tester.ensureVisible(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(tester.getRect(_betrag(zeile(1))).bottom, lessThan(tester.getRect(inhalt).top));
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    final fehler = find.text('Betrag angeben, z. B. 180,00');
    expect(fehler, findsNWidgets(2));
    final sichtbar = tester.getRect(inhalt);
    expect(tester.getRect(_betrag(zeile(1))).top, greaterThanOrEqualTo(sichtbar.top));
    expect(tester.getRect(fehler.first).bottom, lessThanOrEqualTo(sichtbar.bottom));
    expect(await _alle(tester, db), vorher);

    // Weiter unten ab- und wieder ankreuzen: Oben fehlt noch ein Betrag, doch der Dialog bleibt
    // stehen. Mit der Zeile davor am oberen Rand liegt das Kästchen frei.
    await tester.ensureVisible(_kaestchen(zeile(7)));
    await tester.pumpAndSettle();
    final stand = rollen.pixels;
    expect(stand, greaterThan(0));
    for (final anzahl in [1, 2]) {
      await tester.tap(_kaestchen(zeile(8)));
      await tester.pumpAndSettle();
      expect(fehler, findsNWidgets(anzahl));
      expect(rollen.pixels, stand);
    }
    await beendeApp(tester);
  });

  testWidgets('ein zu großer Betrag meldet seine Zeile und wird nicht eingetragen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    final vorher = await _alle(tester, db);
    for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
      await tester.enterText(_betrag(_stromZeile), zahl);
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: _zeile(_stromZeile), matching: find.text('Die Zahl ist zu groß')),
        findsOneWidget,
      );
    }
    expect(await _alle(tester, db), vorher);

    await tester.enterText(_betrag(_stromZeile), '999.999.999.999.999');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(find.text(_titel), findsNothing);
    expect(
      [for (final a in await _alle(tester, db)) a.betrag],
      contains(-999999999999999),
    );
    await beendeApp(tester);
  });

  testWidgets('jede Meldung unter dem schmalen Betragsfeld ist ganz zu lesen', (tester) async {
    await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    for (final (eingabe, meldung) in [
      ('1${'0' * 15}', 'Die Zahl ist zu groß'),
      ('', 'Betrag angeben, z. B. 180,00'),
      ('0', 'Betrag muss größer als 0 sein'),
    ]) {
      await tester.enterText(_betrag(_stromZeile), eingabe);
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      final text = find.descendant(of: _zeile(_stromZeile), matching: find.text(meldung));
      expect(
        tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
        isFalse,
        reason: meldung,
      );
    }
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
    expect(find.text('3 einmalige Posten für 2027 eingetragen.'), findsOneWidget);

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

    // Der übernommene Posten ist gleich ein Termin zum neuen Datum.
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

  testWidgets('ein einzelner Posten meldet sich in der Einzahl', (tester) async {
    await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);

    await tester.tap(_kaestchen(_steuerZeile));
    await tester.tap(_kaestchen(_stromZeile));
    await tester.pump();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text('1 einmaliger Posten für 2027 eingetragen.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('schlägt den tatsächlichen Betrag samt Richtung vor, sonst den geplanten',
      (tester) async {
    await starteApp(tester, vorbereiten: _mitIst);
    await _oeffnen(tester);

    expect(find.text('7 von 9 ausgewählt'), findsOneWidget);
    for (final (name, zweite, betrag) in [
      // Geplant als Nachzahlung, gekommen als Guthaben: Richtung und Betrag aus dem Ist.
      ('Zahnarzt', _zahnarztZeile, '30,00'),
      // Ein tatsächlicher Betrag von 0 oder unter einem halben Cent schlägt den Plan vor.
      ('Gutschrift', _gutschriftZeile, '50,00'),
      ('Winzig', _winzigZeile, '40,00'),
      // Abgehakt ohne tatsächlichen Betrag: wie geplant.
      ('Wie geplant', _wieGeplantZeile, '60,00'),
      // Weicht das Ist um weniger als einen halben Cent ab, fehlt der Zusatz.
      ('Knapp', _knappZeile, '70,00'),
      // Ohne Haken zählt ein tatsächlicher Betrag nicht.
      ('Ohne Haken', _ohneHakenZeile, '80,00'),
      ('Nebenkostenabrechnung', _nachzahlungIstZeile, '320,00'),
      // Reihenfolge der Zusätze: Richtung, Herkunft des Betrags, Plan.
      ('Kombi 2026', _kombiZeile, '65,00'),
    ]) {
      expect(find.descendant(of: _zeile(zweite), matching: find.text(name)), findsOneWidget,
          reason: name);
      expect(tester.widget<TextFormField>(_betrag(zweite)).controller!.text, betrag,
          reason: name);
    }
    expect(find.textContaining('Betrag laut Ist'), findsNWidgets(3));
    expect(tester.widget<Checkbox>(_kaestchen(_kombiZeile)).value, isFalse);

    // Schon eingetragen: rechts der geplante Betrag, nicht der tatsächliche.
    final schon = _zeile('schon für 2027 eingetragen');
    expect(find.descendant(of: schon, matching: find.text('Strom')), findsOneWidget);
    expect(find.descendant(of: schon, matching: find.text(euro(86))), findsOneWidget);
    expect(find.text(euro(99)), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('„Betrag laut Ist“ nur, wenn Plan und Ist verschieden dastehen – auch bei einem '
      'Plan mit drei Nachkommastellen', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.delete(db.abrechnungen).go();
      final bezahlt = DateTime.utc(2026, 11, 20);
      for (final a in [
        _abrechnung('Wasserdreier', DateTime.utc(2026, 3, 1), -100.005,
            bezahltAm: bezahlt, istBetrag: -100),
        _abrechnung('Wassercent', DateTime.utc(2026, 3, 2), -100.005,
            bezahltAm: bezahlt, istBetrag: -100.01),
        _abrechnung('Gasdreier', DateTime.utc(2026, 3, 3), 60.125,
            bezahltAm: bezahlt, istBetrag: 60.13),
      ]) {
        await db.into(db.abrechnungen).insert(a);
      }
    });
    await _oeffnen(tester);

    for (final (name, zweite, betrag) in [
      ('Wasserdreier', '01.03.2026 → 01.03.2027 · Nachzahlung', '100,00'),
      ('Wassercent', '02.03.2026 → 02.03.2027 · Nachzahlung · Betrag laut Ist', '100,01'),
      ('Gasdreier', '03.03.2026 → 03.03.2027 · Guthaben', '60,13'),
    ]) {
      expect(find.descendant(of: _zeile(zweite), matching: find.text(name)), findsOneWidget,
          reason: name);
      expect(tester.widget<TextFormField>(_betrag(zweite)).controller!.text, betrag,
          reason: name);
    }
    expect(find.textContaining('Betrag laut Ist'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('trägt die vorgeschlagenen Beträge ohne Haken und tatsächlichen Betrag ein',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitIst);
    final ergebnis = await _oeffnen(tester);
    final vorher = await _alle(tester, db);

    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();

    expect(await ergebnis, 7);
    expect(find.text('7 einmalige Posten für 2027 eingetragen.'), findsOneWidget);
    final nachher = await _alle(tester, db);
    // Die Posten aus 2026 behalten Haken und tatsächlichen Betrag.
    expect(nachher.take(vorher.length), vorher);
    expect(
      nachher
          .skip(vorher.length)
          .map((a) => (a.name, a.faelligAm, a.betrag, a.bezahltAm, a.istBetrag)),
      [
        ('Zahnarzt', DateTime.utc(2027, 2, 20), 30, null, null),
        ('Gutschrift', DateTime.utc(2027, 3, 10), 50, null, null),
        ('Winzig', DateTime.utc(2027, 3, 11), -40, null, null),
        ('Wie geplant', DateTime.utc(2027, 3, 12), -60, null, null),
        ('Knapp', DateTime.utc(2027, 3, 13), -70, null, null),
        ('Ohne Haken', DateTime.utc(2027, 3, 14), -80, null, null),
        ('Nebenkostenabrechnung', DateTime.utc(2027, 11, 14), -320, null, null),
      ],
    );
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

  testWidgets('ohne einmaligen Posten mit Fälligkeit im Jahr gibt es nichts zu übernehmen',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.delete(db.abrechnungen).go();
      await db.into(db.abrechnungen).insert(_abrechnung('Ohne Datum', null, -10));
      await db.into(db.abrechnungen).insert(_abrechnung('Strom', DateTime.utc(2027, 3, 1), -10));
    });
    await _oeffnen(tester);

    expect(
      find.text('Für 2026 ist kein einmaliger Posten mit Datum „Fällig am“ erfasst – es gibt '
          'nichts zu übernehmen. Erwartete Posten trägst du im Jahresplan unter „Neuer '
          'einmaliger Posten“ ein.'),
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
      find.text('Alle einmaligen Posten aus 2026 stehen schon für 2027 im Jahresplan.'),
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
      find.textContaining('Die einmaligen Posten konnten nicht eingetragen werden – es wurde '
          'nichts geändert. ('),
      findsOneWidget,
    );
    expect(await _alle(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('scheitert erst das Schließen, heißt es nicht „es wurde nichts geändert“',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    final vorher = (await _alle(tester, db)).length;
    await legeStoerendeSeiteDarueber(tester);
    final fehler = druecke(tester, 'Übernehmen');
    await tester.pumpAndSettle();

    expect(find.textContaining('es wurde nichts geändert'), findsNothing);
    expect(fehler, hasLength(1));
    expect((await _alle(tester, db)).length, greaterThan(vorher));
    await beendeApp(tester);
  });

  testWidgets('Escape gleich nach „Übernehmen“ schließt nur den Dialog, nicht die Seite dahinter',
      (tester) async {
    final frei = Completer<void>();
    final db = await starteApp(tester, vorbereiten: _vorschlaege, ueberschreiben: [
      abrechnungenRepositoryProvider
          .overrideWith((ref) => _LangsamesRepository(ref.watch(datenbankProvider), frei)),
    ]);
    await _oeffnen(tester);
    final vorher = (await _alle(tester, db)).length;
    await tester.ensureVisible(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    // Escape noch vor dem nächsten Bild: Der Dialog blendet aus, während das
    // Schreiben endet.
    await tester.tap(find.text('Übernehmen'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text(_titel), findsOneWidget);
    frei.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(_titel), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    expect((await _alle(tester, db)).length, greaterThan(vorher));
    await beendeApp(tester);
  });

  testWidgets('der nächste Versuch nimmt die alte Meldung weg, auch ohne Betrag', (tester) async {
    final db = await starteApp(tester, vorbereiten: _vorschlaege);
    await _oeffnen(tester);
    await tester.runAsync(() => db.customStatement(
          'CREATE TRIGGER sperre BEFORE INSERT ON abrechnungen '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
        ));
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    final meldung = find.textContaining('Die einmaligen Posten konnten nicht eingetragen werden');
    expect(meldung, findsOneWidget);

    await tester.enterText(_betrag(_steuerZeile), '');
    await tester.ensureVisible(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(find.text('Betrag angeben, z. B. 180,00'), findsOneWidget);
    expect(meldung, findsNothing);
    await beendeApp(tester);
  });

  testWidgets('laden die Posten noch, zeigt der Dialog den Kreis', (tester) async {
    final quelle = StreamController<List<AbrechnungZeile>>();
    addTearDown(quelle.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        abrechnungenProvider.overrideWith((ref) => quelle.stream),
        _ohneSteuerposten,
      ],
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

  testWidgets('lassen sich die Posten nicht lesen, sagt der Dialog das', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        abrechnungenProvider.overrideWith((ref) => Stream.error('kaputt')),
        _ohneSteuerposten,
      ],
      child: const MaterialApp(home: AbrechnungenUebernehmenDialog(jahr: 2026)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Die einmaligen Posten konnten nicht gelesen werden: kaputt'), findsOneWidget);
    expect(_uebernehmen(tester).onPressed, isNull);
  });

  testWidgets('im schmalen Fenster kürzen die Namen, nichts läuft über', (tester) async {
    tester.view.physicalSize = const Size(460, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        _ohneSteuerposten,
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
