import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart' show Zuordnung;
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart'
    show einordnungProvider, kontoimportProvider;
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart' show Kaestchenzeile;
import 'package:finanzplanung/ui/haushaltsbuch/umbuchungspaare_anbieter.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

// Die Formatierer setzen vor „€“ ein geschütztes Leerzeichen.
const _eur = ' €';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Finder _auswahl(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<String>, bezeichnung);

/// „Konto“ oder „Gegenkonto“.
Finder _kontoauswahl(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<int>, bezeichnung);

/// Die Texte aller Hinweisbänder von oben nach unten.
List<String> _baender(WidgetTester tester) =>
    [for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) b.text];

Kaestchenzeile _kaestchen(WidgetTester tester) =>
    tester.widget<Kaestchenzeile>(find.byType(Kaestchenzeile));

bool? _haken(WidgetTester tester, String text) =>
    tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, text)).value;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _waehle(WidgetTester tester, String feld, String eintrag) async {
  await _tippe(tester, _kontoauswahl(feld));
  await _tippe(tester, find.text(eintrag).last);
}

Future<void> _typ(WidgetTester tester, String eintrag) async {
  await _tippe(tester, _auswahl('Typ'));
  await _tippe(tester, find.text(eintrag).last);
}

Future<void> _eingeben(WidgetTester tester, String feld, String text) async {
  await tester.enterText(_feld(feld), text);
  await tester.pumpAndSettle();
}

Future<void> _bearbeite(WidgetTester tester, AppDatenbank db, String beschreibung) async =>
    _oeffne(tester, (await _zeilen(tester, db, beschreibung)).single);

Future<void> _oeffne(WidgetTester tester, BuchungZeile zeile) async {
  unawaited(showDialog<Object?>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => BuchungDialog(bisher: zeile, vorgabeDatum: beispielStichtag),
  ));
  await tester.pumpAndSettle();
  expect(find.text('Buchung bearbeiten'), findsOneWidget);
}

/// Entfernt die Stichworte, die jede neue Datenbank mitbringt.
Future<void> _ohneStichworte(WidgetTester tester, AppDatenbank db) async {
  await tester.runAsync(() => db.delete(db.stichworte).go());
  await tester.pumpAndSettle();
}

Future<void> _abbrechen(WidgetTester tester) async {
  await _tippe(tester, find.text('Abbrechen'));
  expect(find.byType(Dialog), findsNothing);
}

Future<void> _speichern(WidgetTester tester) async {
  await _tippe(tester, find.text('Speichern'));
  expect(find.byType(Dialog), findsNothing);
}

Future<List<BuchungZeile>> _zeilen(
  WidgetTester tester,
  AppDatenbank db,
  String beschreibung,
) async =>
    (await tester.runAsync(() =>
        (db.select(db.buchungen)..where((b) => b.beschreibung.equals(beschreibung))).get()))!;

Future<BuchungZeile> _zeile(WidgetTester tester, AppDatenbank db, String beschreibung) async =>
    (await _zeilen(tester, db, beschreibung)).single;

/// Die Stichworte nach ihrer Stelle.
Future<List<StichwortZeile>> _stichworte(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => (db.select(db.stichworte)
          ..orderBy([(s) => OrderingTerm(expression: s.position)]))
        .get()))!;

Future<int> _lege(WidgetTester tester, AppDatenbank db, BuchungenCompanion zeile) async {
  final id = (await tester.runAsync(() => db.into(db.buchungen).insert(zeile)))!;
  await tester.pumpAndSettle();
  return id;
}

Future<int> _stichwort(
  WidgetTester tester,
  AppDatenbank db, {
  required int position,
  required String stichwort,
  required String kategorie,
  int? gegenkonto,
}) async {
  final id = (await tester.runAsync(() => db.into(db.stichworte).insert(
        StichworteCompanion.insert(
          position: position,
          stichwort: stichwort,
          kategorie: kategorie,
          ziel: const Value('Haushaltsbuch'),
          gegenkontoId: Value(gegenkonto),
        ),
      )))!;
  await tester.pumpAndSettle();
  return id;
}

/// Der Beispielhaushalt in der Fenstergröße 1100 × 700.
Future<(AppDatenbank, Beispielkonten)> _starte(WidgetTester tester) async {
  final ergebnis = await starteBeispielhaushalt(tester);
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  return ergebnis;
}

void main() {
  testWidgets('Wirkungsband beim Umstellen von Ausgabe, Einnahme und Erstattung', (tester) async {
    final (db, _) = await _starte(tester);

    await _bearbeite(tester, db, 'Online-Shop Bestellung');
    expect(_baender(tester), isEmpty);
    await _typ(tester, 'Umbuchung (Abgang)');
    expect(
      _baender(tester).first,
      'Danach zählt die Buchung nicht mehr als Ausgabe: Die Ausgaben unter „Sonstiges“ im '
      'November 2026 sinken um 189,99$_eur, im Budget ebenso; die Sparquote ändert sich. Der '
      'Kontostand von „Visa Beispielbank“ bleibt gleich.',
    );
    // Betrag und Monat kommen aus den Feldern.
    await _eingeben(tester, 'Betrag', '150');
    await _eingeben(tester, 'Datum', '30.10.2026');
    expect(_baender(tester).first, contains('im Oktober 2026 sinken um 150,00$_eur,'));
    // Das Band steht unter den Feldern.
    expect(
      tester.getRect(find.byType(Hinweisband).first).top,
      greaterThan(tester.getRect(_feld('Betrag')).bottom),
    );
    // Zurück auf „Ausgabe“: kein Band mehr.
    await _typ(tester, 'Ausgabe');
    expect(_baender(tester), isNot(contains(startsWith('Danach'))));
    await _abbrechen(tester);

    await _bearbeite(tester, db, 'Zinsen November');
    await _typ(tester, 'Umbuchung (Zugang)');
    expect(
      _baender(tester).first,
      'Danach zählt die Buchung nicht mehr als Einnahme: Die Einnahmen unter „Kapitalerträge“ '
      'im November 2026 sinken um 8,10$_eur; die Sparquote ändert sich. Der Kontostand von '
      '„Tagesgeld Beispielbank“ bleibt gleich.',
    );
    await _abbrechen(tester);

    await _bearbeite(tester, db, 'Frischmarkt Retoure');
    await _typ(tester, 'Umbuchung (Zugang)');
    expect(
      _baender(tester).first,
      'Danach mindert die Buchung die Ausgaben nicht mehr: Die Ausgaben unter „Lebensmittel“ im '
      'November 2026 steigen um 12,49$_eur, im Budget ebenso; die Sparquote ändert sich. Der '
      'Kontostand von „Haushaltskonto“ bleibt gleich.',
    );
    await _abbrechen(tester);
    await beendeApp(tester);
  });

  testWidgets('Zusatz zur festen Ausgabe bei 24 Prozent Abweichung, keiner bei 26',
      (tester) async {
    final (db, k) = await _starte(tester);
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 10),
          beschreibung: 'Hausverwaltung Abschlag',
          kategorie: 'Sonstiges',
          typ: buchungstypAusgabe,
          betrag: 100,
          kontoId: Value(k.giro),
        ));
    final posten = (await tester.runAsync(() => db.into(db.ausgaben).insert(
          AusgabenCompanion.insert(
            bezeichnung: 'Nebenkosten',
            kategorie: 'Sonstiges',
            art: 'Fix',
            betrag: 124,
            intervall: 'monatlich',
          ),
        )))!;
    await tester.pumpAndSettle();

    await _bearbeite(tester, db, 'Hausverwaltung Abschlag');
    await _typ(tester, 'Umbuchung (Abgang)');
    expect(
      _baender(tester).first,
      endsWith('Der Kontostand von „Giro Alltag“ bleibt gleich. Der Abgleich der festen Ausgabe '
          '„Nebenkosten“ findet diese Abbuchung dann nicht mehr.'),
    );
    await _abbrechen(tester);

    await tester.runAsync(() => (db.update(db.ausgaben)..where((a) => a.id.equals(posten)))
        .write(const AusgabenCompanion(betrag: Value(126))));
    await tester.pumpAndSettle();
    await _bearbeite(tester, db, 'Hausverwaltung Abschlag');
    await _typ(tester, 'Umbuchung (Abgang)');
    expect(_baender(tester).first, endsWith('Der Kontostand von „Giro Alltag“ bleibt gleich.'));
    await _abbrechen(tester);
    await beendeApp(tester);
  });

  testWidgets('Speichern schreibt die vorherigen Werte nur, wenn sie leer sind', (tester) async {
    final (db, k) = await _starte(tester);

    await _bearbeite(tester, db, 'Online-Shop Bestellung');
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Giro Alltag');
    await _speichern(tester);
    final umgestellt = await _zeile(tester, db, 'Online-Shop Bestellung');
    expect(
      (umgestellt.typ, umgestellt.kategorie, umgestellt.gegenkontoId, umgestellt.vorherTyp,
          umgestellt.vorherKategorie),
      (buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, k.giro, buchungstypAusgabe,
          'Sonstiges'),
    );

    // Trägt die Buchung schon vorherige Werte, bleiben sie.
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 11),
          beschreibung: 'Rückzahlung Kaution',
          kategorie: 'Sonstiges',
          typ: buchungstypErstattung,
          betrag: 250,
          kontoId: Value(k.giro),
          vorherTyp: const Value(buchungstypEinnahme),
          vorherKategorie: const Value('Gehalt'),
        ));
    await _bearbeite(tester, db, 'Rückzahlung Kaution');
    await _typ(tester, 'Umbuchung (Zugang)');
    await _waehle(tester, 'Gegenkonto', 'Haushaltskonto');
    await _speichern(tester);
    final schonUmgestellt = await _zeile(tester, db, 'Rückzahlung Kaution');
    expect(
      (schonUmgestellt.typ, schonUmgestellt.vorherTyp, schonUmgestellt.vorherKategorie),
      (buchungstypUmbuchungZugang, buchungstypEinnahme, 'Gehalt'),
    );
    await beendeApp(tester);
  });

  testWidgets('Stichwort-Kästchen vorgewählt und leer mit Grund', (tester) async {
    final (db, k) = await _starte(tester);
    for (final (datum, betrag) in [
      (DateTime.utc(2026, 8, 28), 310.40),
      (DateTime.utc(2026, 10, 15), 200.0),
    ]) {
      await _lege(
          tester,
          db,
          BuchungenCompanion.insert(
            datum: datum,
            beschreibung: 'Kreditkarte Visa Abrechnung',
            kategorie: 'Sonstiges',
            typ: buchungstypAusgabe,
            betrag: betrag,
            kontoId: Value(k.giro),
          ));
    }
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 16),
          beschreibung: 'Ausgleich Kreditkartenkonto',
          kategorie: 'Sonstiges',
          typ: buchungstypAusgabe,
          betrag: 120,
          kontoId: Value(k.giro),
        ));
    const titel = 'Neues Stichwort „Ausgleich Kreditkartenkonto“: künftig Umbuchung auf „Visa '
        'Beispielbank“';

    // Ohne anders gebuchten Umsatz mit gleichem Text: vorgewählt, direkt unter
    // dem Wirkungsband.
    await _bearbeite(tester, db, 'Ausgleich Kreditkartenkonto');
    await _typ(tester, 'Umbuchung (Abgang)');
    expect(find.byType(Kaestchenzeile), findsNothing);
    await _waehle(tester, 'Gegenkonto', 'Visa Beispielbank');
    expect(_kaestchen(tester).titel, titel);
    expect(_kaestchen(tester).angehakt, isTrue);
    expect(
      tester.getRect(find.byType(Kaestchenzeile)).top,
      greaterThan(tester.getRect(find.byType(Hinweisband).first).bottom),
    );
    expect(_baender(tester).first, startsWith('Danach zählt die Buchung nicht mehr als Ausgabe'));
    // Haken heraus, anderes Gegenkonto: wieder vorgewählt.
    await _tippe(tester, find.byType(Kaestchenzeile));
    expect(_kaestchen(tester).angehakt, isFalse);
    await _waehle(tester, 'Gegenkonto', 'Haushaltskonto');
    expect(_kaestchen(tester).angehakt, isTrue);
    expect(_kaestchen(tester).titel, contains('Umbuchung auf „Haushaltskonto“'));
    await _abbrechen(tester);

    // Ein Umsatz mit gleichem Text ist als Ausgabe gebucht: leer, mit Grund.
    final oktober = (await _zeilen(tester, db, 'Kreditkarte Visa Abrechnung'))
        .singleWhere((b) => b.betrag == 200);
    await _oeffne(tester, oktober);
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Visa Beispielbank');
    expect(_kaestchen(tester).angehakt, isFalse);
    expect(
      _kaestchen(tester).satz,
      startsWith('Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders gebucht '
          'ist: Giro Alltag 28.08. 310,40$_eur „Kreditkarte Visa Abrechnung“'),
    );
    await _abbrechen(tester);
    await beendeApp(tester);
  });

  testWidgets('lädt die Einordnung neu, bleibt der Haken des Stichwort-Kästchens, wie er war',
      (tester) async {
    // Die Einordnung wie in der App, nur dass der Test sie laden lassen kann.
    var laedt = false;
    final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
      einordnungProvider.overrideWith((ref) {
        final wert = ref.watch(kontoimportProvider).whenData((u) => {
              for (final z in u.zeilen) z.zeile.id: ?z.uebertrag,
            });
        return laedt ? const AsyncLoading<Map<int, Zuordnung>>() : wert;
      }),
    ]);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 16),
          beschreibung: 'Ausgleich Kreditkartenkonto',
          kategorie: 'Sonstiges',
          typ: buchungstypAusgabe,
          betrag: 120,
          kontoId: Value(k.giro),
        ));
    await _bearbeite(tester, db, 'Ausgleich Kreditkartenkonto');
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Visa Beispielbank');
    expect(_kaestchen(tester).angehakt, isTrue);
    await _tippe(tester, find.byType(Kaestchenzeile));
    expect(_kaestchen(tester).angehakt, isFalse);

    // Solange die Einordnung lädt, fehlt das Kästchen; danach steht es wieder
    // da – ohne Haken.
    final container = ProviderScope.containerOf(tester.element(find.byType(BuchungDialog)));
    laedt = true;
    container.invalidate(einordnungProvider);
    await tester.pumpAndSettle();
    expect(find.byType(Kaestchenzeile), findsNothing);
    laedt = false;
    container.invalidate(einordnungProvider);
    await tester.pumpAndSettle();
    expect(_kaestchen(tester).angehakt, isFalse);
    await _speichern(tester);
    final stichworte = await _stichworte(tester, db);
    expect(stichworte.where((s) => s.stichwort == 'Ausgleich Kreditkartenkonto'), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('kein Kästchen, wenn die Buchung schon Umbuchung (Abgang) war', (tester) async {
    final (db, k) = await _starte(tester);
    final abgang = (await _zeilen(tester, db, 'Visa-Abrechnung Oktober'))
        .singleWhere((b) => b.kontoId == k.giro);
    await _oeffne(tester, abgang);
    await _waehle(tester, 'Gegenkonto', 'Tagesgeld Beispielbank');
    expect(find.byType(Kaestchenzeile), findsNothing);
    expect(_baender(tester), isNot(contains(startsWith('Danach'))));
    await _abbrechen(tester);
    await beendeApp(tester);
  });

  testWidgets('angehaktes Kästchen schreibt das Stichwort vor das erste passende',
      (tester) async {
    final (db, k) = await _starte(tester);
    await _ohneStichworte(tester, db);
    await _stichwort(tester, db, position: 1, stichwort: 'Miete', kategorie: 'Wohnen');
    final visa =
        await _stichwort(tester, db, position: 2, stichwort: 'Visa', kategorie: 'Sonstiges');
    await _stichwort(tester, db, position: 3, stichwort: 'Strom', kategorie: 'Energie');
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 16),
          beschreibung: 'Ausgleich Visa Abrechnung',
          kategorie: 'Sonstiges',
          typ: buchungstypAusgabe,
          betrag: 120,
          kontoId: Value(k.giro),
        ));

    await _bearbeite(tester, db, 'Ausgleich Visa Abrechnung');
    await _typ(tester, 'Umbuchung (Abgang)');
    await _waehle(tester, 'Gegenkonto', 'Visa Beispielbank');
    expect(_kaestchen(tester).angehakt, isTrue);
    await _speichern(tester);

    final stichworte = await _stichworte(tester, db);
    expect([for (final s in stichworte) s.stichwort],
        ['Miete', 'Ausgleich Visa Abrechnung', 'Visa', 'Strom']);
    final neu = stichworte[1];
    expect(
      (neu.kategorie, neu.ziel, neu.gegenkontoId, neu.nurText),
      (buchungskategorieUmbuchung, 'Haushaltsbuch', k.visa, true),
    );
    expect(stichworte[2].id, visa);
    final buchung = await _zeile(tester, db, 'Ausgleich Visa Abrechnung');
    expect(
      (buchung.typ, buchung.gegenkontoId, buchung.vorherTyp, buchung.vorherKategorie),
      (buchungstypUmbuchungAbgang, k.visa, buchungstypAusgabe, 'Sonstiges'),
    );
    await beendeApp(tester);
  });

  testWidgets('Kontowechsel mit zweitem Kästchen: Stichwort merkt sich das neue Konto',
      (tester) async {
    final (db, k) = await _starte(tester);
    await _ohneStichworte(tester, db);
    final sparplan = await _stichwort(tester, db,
        position: 1,
        stichwort: 'Sparrate von Giro',
        kategorie: buchungskategorieUmbuchung,
        gegenkonto: k.giro);
    const umstellen = 'Die Gegenbuchung auf „Tagesgeld Beispielbank“ nennt „Giro Alltag“ als '
        'Gegenkonto – mit umstellen';
    const merken = 'Stichwort „Sparrate von Giro“ merkt sich künftig „Haushaltskonto“';

    await _bearbeite(tester, db, 'Sparrate Tagesgeld');
    expect(find.text(merken), findsNothing);
    await _waehle(tester, 'Konto', 'Haushaltskonto');
    expect(_haken(tester, umstellen), isTrue);
    expect(_haken(tester, merken), isTrue);
    expect(
      tester.getRect(find.widgetWithText(CheckboxListTile, merken)).top,
      greaterThan(tester.getRect(find.widgetWithText(CheckboxListTile, umstellen)).bottom),
    );
    // Es steht nur, solange das erste angehakt ist.
    await _tippe(tester, find.widgetWithText(CheckboxListTile, umstellen));
    expect(find.text(merken), findsNothing);
    await _tippe(tester, find.widgetWithText(CheckboxListTile, umstellen));
    expect(_haken(tester, merken), isTrue);
    await _speichern(tester);

    expect((await _zeile(tester, db, 'Sparrate Tagesgeld')).kontoId, k.haushalt);
    expect((await _zeile(tester, db, 'Sparrate von Giro Alltag')).gegenkontoId, k.haushalt);
    final stichwort = (await _stichworte(tester, db)).single;
    expect(
      (stichwort.id, stichwort.stichwort, stichwort.kategorie, stichwort.gegenkontoId),
      (sparplan, 'Sparrate von Giro', buchungskategorieUmbuchung, k.haushalt),
    );

    // Ohne Haken am zweiten Kästchen bleibt das Stichwort.
    await _bearbeite(tester, db, 'Sparrate Tagesgeld');
    await _waehle(tester, 'Konto', 'Giro Alltag');
    const zurueck = 'Stichwort „Sparrate von Giro“ merkt sich künftig „Giro Alltag“';
    await _tippe(tester, find.widgetWithText(CheckboxListTile, zurueck));
    await _speichern(tester);
    expect((await _zeile(tester, db, 'Sparrate von Giro Alltag')).gegenkontoId, k.giro);
    expect((await _stichworte(tester, db)).single.gegenkontoId, k.haushalt);
    await beendeApp(tester);
  });

  testWidgets('Zahlung als Gegenseite: weder mit umstellen noch mit löschen', (tester) async {
    final (db, k) = await _starte(tester);
    final id = await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 3),
          beschreibung: 'Rücklage Strom',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungZugang,
          betrag: 95,
          kontoId: Value(k.tagesgeld),
          gegenkontoId: Value(k.giro),
        ));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    expect(container.read(gegenseitenProvider).value![id]?.zahlung, isTrue);

    await _bearbeite(tester, db, 'Rücklage Strom');
    await _waehle(tester, 'Konto', 'Haushaltskonto');
    expect(_baender(tester).first, startsWith('Wechselt das Konto:'));
    expect(find.textContaining('mit umstellen'), findsNothing);
    expect(find.byType(Kaestchenzeile), findsNothing);
    await _tippe(tester, find.text('Löschen'));
    expect(find.textContaining('mit löschen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto weder Band noch Kästchen noch vorherige Werte', (tester) async {
    late int id;
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 1,
            stichwort: 'Einkauf',
            kategorie: 'Lebensmittel',
          ));
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Wocheneinkauf',
            kategorie: 'Lebensmittel',
            art: 'Fix',
            betrag: 60,
            intervall: 'monatlich',
          ));
      id = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 5, 4),
            beschreibung: 'Einkauf Wochenmarkt',
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 60,
            kontoId: const Value(1),
          ));
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();

    await _bearbeite(tester, db, 'Einkauf Wochenmarkt');
    await _typ(tester, 'Umbuchung (Abgang)');
    expect(_baender(tester), isEmpty);
    expect(find.byType(Kaestchenzeile), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    await _speichern(tester);
    final zeile = (await tester.runAsync(
        () => (db.select(db.buchungen)..where((b) => b.id.equals(id))).getSingle()))!;
    expect((zeile.typ, zeile.vorherTyp, zeile.vorherKategorie),
        (buchungstypUmbuchungAbgang, null, null));
    await beendeApp(tester);
  });

  testWidgets('Band Umgestellt mit neuem Wortlaut und Stichwort im Zusatz', (tester) async {
    final (db, k) = await _starte(tester);
    final stichwort = await _stichwort(tester, db,
        position: 1,
        stichwort: 'Ausgleich Kreditkarte',
        kategorie: buchungskategorieUmbuchung,
        gegenkonto: k.visa);
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 16),
          beschreibung: 'Ausgleich Kreditkarte Oktober',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 120,
          kontoId: Value(k.giro),
          gegenkontoId: Value(k.visa),
          vorherTyp: const Value(buchungstypAusgabe),
          vorherKategorie: const Value('Sonstiges'),
        ));
    await _lege(
        tester,
        db,
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 10, 17),
          beschreibung: 'Bargeld Flohmarkt',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungZugang,
          betrag: 35,
          kontoId: Value(k.giro),
          gegenkontoId: Value(k.haushalt),
          vorherTyp: const Value(buchungstypEinnahme),
        ));

    await _bearbeite(tester, db, 'Ausgleich Kreditkarte Oktober');
    expect(_baender(tester), [
      'Umgestellt aus „Ausgabe“ unter „Sonstiges“ – jetzt Umbuchung auf „Visa Beispielbank“.\n'
          'Das Stichwort „Ausgleich Kreditkarte“ bleibt, wie es ist.',
    ]);
    await _abbrechen(tester);

    await _bearbeite(tester, db, 'Bargeld Flohmarkt');
    expect(_baender(tester), ['Umgestellt aus „Einnahme“ – jetzt Umbuchung von „Haushaltskonto“.']);
    await _abbrechen(tester);

    // Nennt das Stichwort ein anderes Konto, fehlt es im Zusatz.
    await tester.runAsync(() => (db.update(db.stichworte)..where((s) => s.id.equals(stichwort)))
        .write(StichworteCompanion(gegenkontoId: Value(k.tagesgeld))));
    await tester.pumpAndSettle();
    await _bearbeite(tester, db, 'Ausgleich Kreditkarte Oktober');
    expect(_baender(tester), [
      'Umgestellt aus „Ausgabe“ unter „Sonstiges“ – jetzt Umbuchung auf „Visa Beispielbank“.',
    ]);
    await _abbrechen(tester);
    await beendeApp(tester);
  });
}
