// Der Stichwortdialog und die Liste der Stichwörter mit mehreren Konten:
// Gegenkonto, Merkmale und ihre zweiten Zeilen.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart' show Importziel;
import 'package:finanzplanung/ui/haushaltsbuch/gegenkontofeld.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/stichwort_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragstexte.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/formularzeile.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;

/// Der bisherige Hinweis des Dialogs.
const _hinweisEinKonto = 'Steht das Stichwort im Text einer Buchung, bekommt sie diese '
    'Kategorie. Das erste passende Stichwort zählt. Bei einem Eingang wird aus einer Kategorie, '
    'die nur in der Liste der Ausgaben steht, eine Erstattung.';

/// Ein Konto, das es nicht gibt.
const _unbekannt = 99;

// ---------------------------------------------------------------------------
// Lagen
// ---------------------------------------------------------------------------

StichworteCompanion _wort(
  String wort,
  String kategorie, {
  int? gegenkonto,
  bool? nurText,
  bool? keinUebertrag,
  String? ziel,
  String? vertrag,
}) =>
    StichworteCompanion.insert(
      position: 0,
      stichwort: wort,
      kategorie: kategorie,
      gegenkontoId: Value(gegenkonto),
      nurText: Value(nurText),
      keinUebertrag: Value(keinUebertrag),
      ziel: ziel == null ? const Value.absent() : Value(ziel),
      zahlungsart: vertrag == null ? const Value.absent() : const Value(zahlungsartVertrag),
      zuordnung: vertrag == null ? const Value.absent() : Value(vertrag),
    );

Future<void> _stichworte(AppDatenbank db, List<StichworteCompanion> stichworte) async {
  await db.delete(db.stichworte).go();
  for (final (i, s) in stichworte.indexed) {
    await db.into(db.stichworte).insert(s.copyWith(position: Value(i + 1)));
  }
}

/// Girokonto, Tagesgeld, Haushaltskonto und ein geschlossenes Sparbuch; ein
/// Vertrag mit Zielkonto und die Stichwörter der Tests.
Future<void> _mehrereKonten(AppDatenbank db) async {
  final giro = (await db.select(db.konten).getSingle()).id;
  final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Tagesgeld',
        art: kontoartTagesgeld,
        anfangsstand: const Value(1000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: const Value(2),
      ));
  await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Haushaltskonto',
        art: kontoartGemeinschaftskonto,
        anfangsstand: const Value(500),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: const Value(3),
      ));
  final sparbuch = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Altes Sparbuch',
        art: kontoartTagesgeld,
        anfangsstand: const Value(0),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        geschlossenAm: Value(_tag(2026, 6, 30)),
        position: const Value(4),
      ));
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
        name: 'Fondssparplan',
        kategorie: 'Sparen & Vorsorge',
        betrag: 50,
        intervall: 'monatlich',
        zielkontoId: Value(tagesgeld),
      ));
  await _stichworte(db, [
    _wort('Abo ~* Premium', 'Freizeit & Urlaub', nurText: true),
    _wort('Baeckerei', 'Lebensmittel', keinUebertrag: true),
    _wort('Beides', 'Lebensmittel', nurText: true, keinUebertrag: true),
    _wort('Sparuebertrag', buchungskategorieUmbuchung, gegenkonto: tagesgeld),
    _wort('Depotsparen', 'Sparen & Vorsorge', ziel: 'Zahlungen', vertrag: 'Fondssparplan'),
    _wort('Sparbuch alt', buchungskategorieUmbuchung, gegenkonto: sparbuch),
    _wort('Verschwunden', buchungskategorieUmbuchung, gegenkonto: _unbekannt),
    _wort('Kiosk', 'Lebensmittel'),
  ]);
  // Eine Zeile, damit die Liste nicht leer ist.
  await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
        buchungstag: _tag(2026, 11, 20),
        verwendungszweck: 'Kiosk am Markt',
        betrag: -7,
        kontoId: Value(giro),
      ));
}

/// Nur das Girokonto; ein Stichwort trägt dennoch ein Gegenkonto und beide
/// Merkmale.
Future<void> _einKonto(AppDatenbank db) async {
  final giro = (await db.select(db.konten).getSingle()).id;
  await _stichworte(db, [
    _wort('Abo ~* Premium', 'Freizeit & Urlaub', nurText: true),
    _wort('Sparbetrag', buchungskategorieUmbuchung,
        gegenkonto: _unbekannt, nurText: true, keinUebertrag: true),
    _wort('Kiosk', 'Lebensmittel'),
  ]);
  await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
        buchungstag: _tag(2026, 11, 20),
        verwendungszweck: 'Kiosk am Markt',
        betrag: -7,
        kontoId: Value(giro),
      ));
}

// ---------------------------------------------------------------------------
// Hilfen
// ---------------------------------------------------------------------------

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<(AppDatenbank, ProviderContainer)> _start(
    WidgetTester tester, Future<void> Function(AppDatenbank db) vorbereiten) async {
  final db = await starteApp(tester, vorbereiten: vorbereiten);
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
  final container = ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));
  return (db, container);
}

Finder _liste() => find.widgetWithText(Datentabelle, 'Stichwörter');

Finder _imDialog(Finder f) => find.descendant(of: find.byType(StichwortDialog), matching: f);

/// Öffnet das Stichwort in Zeile [zeile] (ab 0) der Liste.
Future<void> _oeffne(WidgetTester tester, int zeile) async {
  final tabelle = tester.widget<Datentabelle>(_liste());
  tabelle.onTap!(zeile);
  await tester.pumpAndSettle();
  expect(find.byType(StichwortDialog), findsOneWidget);
}

Future<void> _neu(WidgetTester tester) async {
  await _tippe(tester, find.text('Neues Stichwort'));
  expect(find.byType(StichwortDialog), findsOneWidget);
}

Future<void> _waehle<T>(WidgetTester tester, String bezeichnung, String wert) async {
  await _tippe(tester, _imDialog(find.widgetWithText(DropdownButtonFormField<T>, bezeichnung)));
  await _tippe(tester, find.text(wert).last);
}

Future<void> _speichere(WidgetTester tester) async {
  await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Speichern')));
  expect(find.byType(StichwortDialog), findsNothing);
}

Gegenkontofeld _feld(WidgetTester tester) =>
    tester.widget<Gegenkontofeld>(_imDialog(find.byType(Gegenkontofeld)));

List<String> _angebot(WidgetTester tester) =>
    [for (final k in _feld(tester).angebot.konten) kontoAnzeige(k)];

List<String> _kaestchen(WidgetTester tester) => [
      for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))))
        '${k.titel}: ${k.angehakt}',
    ];

Future<StichwortZeile> _gespeichert(WidgetTester tester, AppDatenbank db, String wort) async =>
    (await tester.runAsync(() =>
        (db.select(db.stichworte)..where((s) => s.stichwort.equals(wort))).getSingle()))!;

List<String> _texte(Widget zelle) => switch (zelle) {
      Column(:final children) || Row(:final children) => [
          for (final kind in children) ..._texte(kind),
        ],
      Text(:final data?) => [data],
      _ => const [],
    };

/// Die Spalten „Stichwort“ und „Kategorie“ der Liste, je Zeile.
List<List<List<String>>> _zeilen(WidgetTester tester) {
  final tabelle = tester.widget<Datentabelle>(_liste());
  final context = tester.element(_liste());
  return [
    for (var i = 0; i < tabelle.zeilen; i++)
      [_texte(tabelle.zellen(context, i)[1]), _texte(tabelle.zellen(context, i)[2])],
  ];
}

int _kontoId(ProviderContainer c, String name) =>
    c.read(kontenProvider).requireValue.singleWhere((k) => k.name == name).id;

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  testWidgets('ein Konto: Hinweis, Felder und Speichern wie bisher; gespeichertes Gegenkonto und '
      'Merkmale bleiben', (tester) async {
    final (db, _) = await _start(tester, _einKonto);
    await _oeffne(tester, 1);
    expect(_imDialog(find.text(_hinweisEinKonto)), findsOneWidget);
    expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
    expect(_imDialog(find.byType(Kaestchenzeile)), findsNothing);
    // Stichwort und Position teilen sich die Zeile wie bisher.
    final stichwort = _imDialog(find.widgetWithText(TextFormField, 'Stichwort'));
    final position = _imDialog(find.widgetWithText(TextFormField, 'Position'));
    expect(find.ancestor(of: stichwort, matching: find.byType(Formularzeile)), findsOneWidget);
    expect(tester.getSize(stichwort).width, tester.getSize(position).width);
    expect(tester.takeException(), isNull);

    await tester.enterText(position, '3');
    await _waehle<String>(tester, 'Kategorie', 'Sparen & Vorsorge');
    await _speichere(tester);
    final s = await _gespeichert(tester, db, 'Sparbetrag');
    expect((s.position, s.kategorie), (3, 'Sparen & Vorsorge'));
    expect((s.gegenkontoId, s.nurText, s.keinUebertrag), (_unbekannt, true, true));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zwei Konten: Hinweis mit dem Satz zu Sparkonten, Position 100 breit',
      (tester) async {
    await _start(tester, _mehrereKonten);
    await _neu(tester);
    expect(
      _imDialog(find.text('$stichwortHinweisErsterSatz $stichwortHinweisMehrereKonten')),
      findsOneWidget,
    );
    expect(
      '$stichwortHinweisErsterSatz $stichwortHinweisMehrereKonten',
      'Steht das Stichwort im Text einer Buchung, bekommt sie diese Kategorie. Das erste '
          'passende Stichwort zählt. Bei einem Eingang wird aus einer Kategorie, die nur in der '
          'Liste der Ausgaben steht, eine Erstattung – auf einem Sparkonto oder '
          'Gemeinschaftskonto fragt die App vorher nach.',
    );
    final stichwort = _imDialog(find.widgetWithText(TextFormField, 'Stichwort'));
    final position = _imDialog(find.widgetWithText(TextFormField, 'Position'));
    expect(tester.getSize(position).width, 100);
    expect(tester.getTopLeft(position).dx - tester.getTopRight(stichwort).dx, 16);
    expect(tester.getTopLeft(position).dy, tester.getTopLeft(stichwort).dy);
    // Die Hilfetexte bleiben.
    expect(_imDialog(find.text('Groß/klein ist egal')), findsOneWidget);
    expect(_imDialog(find.text('1 wird zuerst geprüft')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Gegenkonto: Umbuchung alle offenen Konten, Ausgabe nur Sparkonten, Einnahme '
      'gesperrt, Zahlungen ohne Feld, Wechsel der Kategorie setzt auf –', (tester) async {
    final (db, container) = await _start(tester, _mehrereKonten);
    await _neu(tester);
    await tester.enterText(_imDialog(find.widgetWithText(TextFormField, 'Stichwort')), 'Umtrag');
    // Ohne Kategorie ist das Feld gesperrt.
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_feld(tester).hilfetext, stichwortGegenkontoHilfe);

    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    expect(_angebot(tester), ['Girokonto', 'Tagesgeld', 'Haushaltskonto']);
    expect(_feld(tester).wert, isNull);
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    expect(_feld(tester).wert, _kontoId(container, 'Tagesgeld'));

    // Eine Ausgabe: nur Sparkonten; das Tagesgeld bleibt gewählt.
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    expect(_angebot(tester), ['Tagesgeld']);
    expect(_feld(tester).wert, _kontoId(container, 'Tagesgeld'));

    // Eine Einnahme sperrt das Feld und setzt es auf „–“.
    await _waehle<String>(tester, 'Kategorie', 'Gehalt');
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_feld(tester).wert, isNull);
    // Zurück zur Umbuchung bleibt es bei „–“.
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    expect(_feld(tester).wert, isNull);

    // Eine Ausgabe auf das Haushaltskonto passt nicht: Der Wechsel setzt auf „–“.
    await _waehle<int?>(tester, 'Gegenkonto', 'Haushaltskonto');
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    expect(_feld(tester).wert, isNull);

    // Ziel Zahlungen: kein Feld.
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    await _waehle<Importziel>(tester, 'Ziel', 'Zahlungen');
    expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
    await _speichere(tester);
    expect((await _gespeichert(tester, db, 'Umtrag')).gegenkontoId, isNull);

    // Gespeichert wird, was das Feld zeigt.
    await _neu(tester);
    await tester.enterText(_imDialog(find.widgetWithText(TextFormField, 'Stichwort')), 'Kasse');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Haushaltskonto');
    await _speichere(tester);
    final kasse = await _gespeichert(tester, db, 'Kasse');
    expect((kasse.gegenkontoId, kasse.nurText, kasse.keinUebertrag),
        (_kontoId(container, 'Haushaltskonto'), null, null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Gegenkonto bleibt mit Zusatz gewählt', (tester) async {
    final (db, container) = await _start(tester, _mehrereKonten);
    final sparbuch = _kontoId(container, 'Altes Sparbuch');
    await _oeffne(tester, 5);
    expect(_feld(tester).wert, sparbuch);
    expect(_imDialog(find.text('Altes Sparbuch (geschlossen am 30.06.2026)')), findsOneWidget);
    expect(_angebot(tester),
        ['Girokonto', 'Tagesgeld', 'Haushaltskonto', 'Altes Sparbuch (geschlossen am 30.06.2026)']);
    expect(tester.takeException(), isNull);

    // Nach einer anderen Wahl ist es nicht mehr zu wählen.
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    expect(_angebot(tester), ['Girokonto', 'Tagesgeld', 'Haushaltskonto']);
    await _speichere(tester);
    expect((await _gespeichert(tester, db, 'Sparbuch alt')).gegenkontoId,
        _kontoId(container, 'Tagesgeld'));

    // Ein Konto, das es nicht gibt, steht als „unbekanntes Konto“ da und bleibt.
    await _oeffne(tester, 6);
    expect(_feld(tester).wert, _unbekannt);
    expect(_imDialog(find.text('unbekanntes Konto')), findsOneWidget);
    await _speichere(tester);
    expect((await _gespeichert(tester, db, 'Verschwunden')).gegenkontoId, _unbekannt);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kästchen ganzer Text und nie als Übertrag nur mit Merkmal; Abhaken löscht es beim '
      'Speichern', (tester) async {
    final (db, _) = await _start(tester, _mehrereKonten);
    // Ein neues Stichwort hat keine Kästchen.
    await _neu(tester);
    expect(_kaestchen(tester), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Ohne Merkmal: keine Kästchen.
    await _oeffne(tester, 7);
    expect(_kaestchen(tester), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Nur „ganzer Text“: das eine Kästchen, angehakt; der Text steht mit Maske da.
    await _oeffne(tester, 0);
    expect(_kaestchen(tester), ['$nurTextTitel: true']);
    expect(_imDialog(find.text(nurTextSatz)), findsOneWidget);
    expect(
        tester
            .widget<TextFormField>(_imDialog(find.widgetWithText(TextFormField, 'Stichwort')))
            .controller!
            .text,
        'Abo ~* Premium');
    await _tippe(tester, _imDialog(find.text(nurTextTitel)));
    // Abgehakt bleibt es stehen.
    expect(_kaestchen(tester), ['$nurTextTitel: false']);
    await _speichere(tester);
    final abo = await _gespeichert(tester, db, 'Abo ~* Premium');
    expect((abo.nurText, abo.keinUebertrag), (null, null));

    // Nur „nie als Übertrag“.
    await _oeffne(tester, 1);
    expect(_kaestchen(tester), ['$keinUebertragTitel: true']);
    expect(_imDialog(find.text(keinUebertragSatz)), findsOneWidget);
    await _speichere(tester);
    final baeckerei = await _gespeichert(tester, db, 'Baeckerei');
    expect((baeckerei.nurText, baeckerei.keinUebertrag), (null, true));

    // Beide: zwei Kästchen; eines abgehakt, das andere bleibt.
    await _oeffne(tester, 2);
    expect(_kaestchen(tester), ['$nurTextTitel: true', '$keinUebertragTitel: true']);
    await _tippe(tester, _imDialog(find.text(keinUebertragTitel)));
    expect(_kaestchen(tester), ['$nurTextTitel: true', '$keinUebertragTitel: false']);
    await _speichere(tester);
    final beides = await _gespeichert(tester, db, 'Beides');
    expect((beides.nurText, beides.keinUebertrag), (true, null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Liste: Zusätze in der zweiten Zeile, beide mit Punkt, Gegenkonto unter der '
      'Kategorie, Vertrag mit Zielkonto', (tester) async {
    final (_, container) = await _start(tester, _mehrereKonten);
    final konten = container.read(kontenProvider).requireValue;
    String gegenkonto(String name) =>
        'Gegenkonto „${kontoAnzeigeZuId(_kontoId(container, name), konten)}“';
    expect(_zeilen(tester), [
      [['Abo * Premium', '(ganzer Text)'], ['Freizeit & Urlaub']],
      [['Baeckerei', '(nie Übertrag)'], ['Lebensmittel']],
      [['Beides', '(ganzer Text) · (nie Übertrag)'], ['Lebensmittel']],
      [['Sparuebertrag'], [buchungskategorieUmbuchung, gegenkonto('Tagesgeld')]],
      [['Depotsparen'], ['Sparen & Vorsorge', gegenkonto('Tagesgeld')]],
      [['Sparbuch alt'], [buchungskategorieUmbuchung, gegenkonto('Altes Sparbuch')]],
      [['Verschwunden'], [buchungskategorieUmbuchung, 'Gegenkonto „unbekanntes Konto“']],
      [['Kiosk'], ['Lebensmittel']],
    ]);
    expect(gegenkonto('Altes Sparbuch'),
        'Gegenkonto „Altes Sparbuch (geschlossen am 30.06.2026)“');
    // Höhe und Breiten bleiben.
    final tabelle = tester.widget<Datentabelle>(_liste());
    expect(tabelle.zeilenhoehe, 56);
    expect(tabelle.mindestbreite, 880);
    expect([for (final s in tabelle.spalten) s.breite], [48, null, 320, 200]);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Liste mit einem Konto: jedes Stichwort einzeilig, wie es gespeichert ist',
      (tester) async {
    await _start(tester, _einKonto);
    expect(_zeilen(tester), [
      [['Abo ~* Premium'], ['Freizeit & Urlaub']],
      [['Sparbetrag'], [buchungskategorieUmbuchung]],
      [['Kiosk'], ['Lebensmittel']],
    ]);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('1100 × 700 ohne Überlauf', (tester) async {
    final (db, _) = await _start(tester, _mehrereKonten);
    tester.view.physicalSize = const Size(1100, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    // Das längste Stichwort: Gegenkonto und beide Kästchen.
    await _waehleUndOeffneBeides(tester, db);
    expect(tester.takeException(), isNull);
    final flaeche =
        find.descendant(of: find.byType(StichwortDialog), matching: find.byType(Material)).first;
    expect(tester.getSize(flaeche).width, 480);
    final letztes = _imDialog(find.text(keinUebertragTitel));
    await tester.ensureVisible(letztes);
    await tester.pumpAndSettle();
    expect(tester.getRect(letztes).bottom, lessThanOrEqualTo(700));
    expect(tester.takeException(), isNull);

    // Enter speichert.
    await tester.enterText(_imDialog(find.widgetWithText(TextFormField, 'Position')), '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(StichwortDialog), findsNothing);
    expect((await _gespeichert(tester, db, 'Beides')).position, 1);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  for (final (breite, hoehe) in const [(1440.0, 900.0), (1100.0, 700.0)]) {
    testWidgets('${breite.round()} × ${hoehe.round()}: der Hilfetext unter „Gegenkonto“ steht '
        'ganz da, mit allen drei Sätzen', (tester) async {
      final (_, container) = await _start(tester, _mehrereKonten);
      tester.view.physicalSize = Size(breite, hoehe);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      // „Sparuebertrag“: Umbuchung mit Gegenkonto Tagesgeld.
      await _oeffne(tester, 3);
      expect(_feld(tester).angebot.gesperrt, isFalse);
      expect(_feld(tester).wert, _kontoId(container, 'Tagesgeld'));
      expect(
          stichwortGegenkontoHilfe,
          'Das eigene Konto, auf das das Geld geht. Mit „Umbuchung“ zählt der Umsatz nicht als '
          'Ausgabe; mit einer Ausgaben-Kategorie bleibt er Ausgabe (Sparrate auf ein '
          'Sparkonto). Auf diesem Konto selbst bucht die App mit „Umbuchung“ Eingänge und '
          'Abbuchungen mit dem Stichwort als Umbuchung, auch ohne Gegenbuchung.');
      final hilfe = _imDialog(find.text(stichwortGegenkontoHilfe));
      expect(hilfe, findsOneWidget);
      await tester.ensureVisible(hilfe);
      await tester.pumpAndSettle();
      // Der Text darf umbrechen, aber nie abgeschnitten werden: Jedes Zeichen
      // liegt innerhalb des Absatzes, der Absatz unter dem Feld und im Bild.
      final absatz = tester.renderObject<RenderParagraph>(hilfe);
      expect(absatz.didExceedMaxLines, isFalse);
      final kaesten = absatz.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: stichwortGegenkontoHilfe.length));
      expect(kaesten, isNotEmpty);
      for (final k in kaesten) {
        expect(k.right, lessThanOrEqualTo(absatz.size.width + 0.5));
        expect(k.bottom, lessThanOrEqualTo(absatz.size.height + 0.5));
      }
      final feld = _imDialog(find.byType(Gegenkontofeld));
      expect(tester.getRect(hilfe).left, greaterThanOrEqualTo(tester.getRect(feld).left));
      expect(tester.getRect(hilfe).right, lessThanOrEqualTo(tester.getRect(feld).right));
      expect(tester.getRect(hilfe).bottom, lessThanOrEqualTo(hoehe));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }
}

/// Gibt dem Stichwort „Beides“ ein Gegenkonto auf dem Tagesgeld und öffnet es
/// dann: Gegenkonto und beide Kästchen.
Future<void> _waehleUndOeffneBeides(WidgetTester tester, AppDatenbank db) async {
  final tagesgeld = (await tester.runAsync(() =>
          (db.select(db.konten)..where((k) => k.name.equals('Tagesgeld'))).getSingle()))!
      .id;
  await tester.runAsync(() => (db.update(db.stichworte)..where((s) => s.stichwort.equals('Beides')))
      .write(StichworteCompanion(gegenkontoId: Value(tagesgeld))));
  await tester.pumpAndSettle();
  await _oeffne(tester, 2);
  expect(_feld(tester).wert, tagesgeld);
  expect(_kaestchen(tester), ['$nurTextTitel: true', '$keinUebertragTitel: true']);
}
