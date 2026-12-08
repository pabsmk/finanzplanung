import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/dateiwahl.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

const _import = 'Importierte Buchungen';
const _stichworte = 'Stichwörter';

/// Ein Kontoauszug im Stil einer Sparkassen-CSV, in Windows-1252 wie von der Bank.
final _auszug = latin1.encode(
  '"Auftragskonto";"Buchungstag";"Valutadatum";"Buchungstext";"Verwendungszweck";'
  '"Beguenstigter/Zahlungspflichtiger";"Betrag";"Waehrung";"Info"\n'
  '"Girokonto";"05.12.26";"05.12.26";"LASTSCHRIFT";"Brötchen-Abo Dezember";"Bäckerei Sonne";'
  '"-12,50";"EUR";"Umsatz gebucht"\n'
  '"Girokonto";"02.12.26";"02.12.26";"KARTENZAHLUNG";"SAGT DANKE 4711";"REWE Markt";'
  '"-84,37";"EUR";"Umsatz gebucht"\n'
  '"Girokonto";"01.12.26";"01.12.26";"LOHN GEHALT";"Dezember";"Muster GmbH";'
  '"3.250,00";"EUR";"Umsatz gebucht"\n'
  '"Girokonto";"";"";"";"Umsatz vorgemerkt";"";"";"EUR";""\n',
);

/// Ersetzt den Datei-Dialog von Windows durch eine feste Datei.
Override _datei(Datei? datei) => dateiwahlProvider.overrideWithValue(() async => datei);

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet das Haushaltsbuch und darin den Kontoimport.
Future<void> _oeffne(WidgetTester tester) async {
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
}

/// Öffnet den Dialog zu einer Zeile der Tabelle [titel].
Future<void> _oeffneZeile(WidgetTester tester, String titel, String text) => _tippe(
      tester,
      find.descendant(of: find.widgetWithText(Datentabelle, titel), matching: find.text(text)),
    );

/// Wählt [wert] im Auswahlfeld [bezeichnung].
Future<void> _waehle<T>(WidgetTester tester, String bezeichnung, String wert) async {
  await _tippe(tester, find.widgetWithText(DropdownButtonFormField<T>, bezeichnung));
  await _tippe(tester, find.text(wert).last);
}

Future<void> _speichere(WidgetTester tester) => _tippe(tester, find.text('Speichern'));

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

Hinweisband _hinweis(WidgetTester tester) => tester.widget<Hinweisband>(find.byType(Hinweisband));

String _zusammenfassung(WidgetTester tester, String titel) =>
    tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, titel)).zusammenfassung;

List<String> _texte(Widget zelle) => switch (zelle) {
      Column(:final children) => [for (final kind in children) ..._texte(kind)],
      Text(:final data?) => [data],
      StatusChip(:final text) => [text],
      _ => const [],
    };

/// Die Zeilen der Tabelle [titel]: je Spalte die Texte der Zelle.
List<List<List<String>>> _tabelle(WidgetTester tester, String titel) {
  final finder = find.widgetWithText(Datentabelle, titel);
  final tabelle = tester.widget<Datentabelle>(finder);
  final context = tester.element(finder);
  return [
    for (var i = 0; i < tabelle.zeilen; i++)
      [for (final zelle in tabelle.zellen(context, i)) _texte(zelle)],
  ];
}

/// Die Zeile der Importliste mit dem Text [text]: Kategorie, Herkunft, die
/// beiden Zeilen der Spalte „Ziel“ (die zweite fehlt bei einer einzeiligen
/// Zelle), Status.
({String kategorie, String woher, String ziel, String? zielUnten, String status}) _zeile(
  WidgetTester tester,
  String text,
) {
  final z = _tabelle(tester, _import).firstWhere((z) => z[1].single == text);
  return (
    kategorie: z[2].first,
    woher: z[2].last,
    ziel: z[3].first,
    zielUnten: z[3].length > 1 ? z[3].last : null,
    status: z[5].single,
  );
}

/// Die Einträge, denen die geöffnete Buchung gleicht: wo sie stehen, wie sie
/// heißen und worunter sie gebucht sind (die Zeilen der Zelle durch „\n“ getrennt).
List<(String, String, String)> _zwillinge(WidgetTester tester) => [
      for (final z in _tabelle(tester, 'Erfasst in'))
        (z[0].single, z[1].single, z[2].join('\n')),
    ];

/// Die Beispieldaten und dazu je ein Eintrag mit dem Tag und dem Betrag zweier
/// Zeilen der Importliste: des Einkaufs bei REWE und der Rate des Autokredits.
Future<void> _mitErfassten(AppDatenbank db) async {
  await ladeMappe(db);
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: DateTime.utc(2026, 12, 2),
        beschreibung: 'Wocheneinkauf',
        kategorie: 'Lebensmittel',
        typ: buchungstypAusgabe,
        betrag: 84.37,
      ));
  await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: DateTime.utc(2026, 12, 8),
        zahlungsart: zahlungsartKreditrate,
        zuordnung: 'Autokredit',
        betrag: 338.86,
      ));
}

Future<int> _anzahl(WidgetTester tester, Future<List<Object>> Function() lesen) async =>
    (await tester.runAsync(lesen))!.length;

/// Der Button, der die zugeordneten Buchungen übernimmt.
FilledButton _uebernehmen(WidgetTester tester) => tester.widget<FilledButton>(
      find.descendant(
        of: find.widgetWithText(Tabellenkopf, _import),
        matching: find.byType(FilledButton),
      ),
    );

String _beschriftung(FilledButton button) => (button.child! as Text).data!;

/// Eine eingelesene Zeile, ohne [tag] vom 09.12.2026 – nach allen Zeilen der Mappe.
ImportzeilenCompanion _neueZeile(
  String text,
  double betrag, {
  String kategorie = '',
  String ziel = '',
  DateTime? tag,
}) =>
    ImportzeilenCompanion.insert(
      buchungstag: tag ?? DateTime.utc(2026, 12, 9),
      verwendungszweck: text,
      betrag: betrag,
      kategorieManuell: Value(kategorie),
      zielManuell: Value(ziel),
    );

/// Der Text des Hinweisbands im offenen Dialog; `null` ohne Band.
String? _band(WidgetTester tester) {
  final band = find.descendant(of: find.byType(Dialog), matching: find.byType(Hinweisband));
  return band.evaluate().isEmpty ? null : tester.widget<Hinweisband>(band).text;
}

/// Die Einträge des Felds „Kategorie“ im Dialog; '' ist der automatische.
List<String> _kategorieeintraege(WidgetTester tester) => [
      for (final eintrag in tester
          .widget<DropdownButton<String>>(find.descendant(
            of: find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'),
            matching: find.byType(DropdownButton<String>),
          ))
          .items!)
        eintrag.value!,
    ];

/// Der gewählte Wert des Auswahlfelds [bezeichnung].
T? _wert<T>(WidgetTester tester, String bezeichnung) => tester
    .state<FormFieldState<T>>(find.widgetWithText(DropdownButtonFormField<T>, bezeichnung))
    .value;

/// Ob sich im Auswahlfeld [bezeichnung] etwas wählen lässt.
bool _waehlbar<T>(WidgetTester tester, String bezeichnung) =>
    tester
        .widget<DropdownButton<T>>(find.descendant(
          of: find.widgetWithText(DropdownButtonFormField<T>, bezeichnung),
          matching: find.byType(DropdownButton<T>),
        ))
        .onChanged !=
    null;

/// Ob der Knopf mit der Aufschrift [text] frei ist.
bool _frei(WidgetTester tester, String text) => tester
    .widget<ButtonStyleButton>(
      find.ancestor(of: find.text(text), matching: find.bySubtype<ButtonStyleButton>()).first,
    )
    .enabled;

/// Merkt am Stichwort „Stadtwerke“ den Vertrag [name].
Future<void> _stichwortAuf(AppDatenbank db, String name) async {
  final n = await (db.update(db.stichworte)..where((s) => s.stichwort.equals('Stadtwerke')))
      .write(StichworteCompanion(
    zahlungsart: const Value(zahlungsartVertrag),
    zuordnung: Value(name),
  ));
  expect(n, 1);
}

/// Setzt das Ende des Vertrags „Strom“ an der App vorbei.
Future<void> _strom(WidgetTester tester, AppDatenbank db, {required DateTime? endetAm}) async {
  await tester.runAsync(
    () => (db.update(db.vertraege)..where((v) => v.name.equals('Strom')))
        .write(VertraegeCompanion(endetAm: Value(endetAm))),
  );
  await tester.pumpAndSettle();
}

/// Kategorie, Ziel, Zahlungsart und Zuordnung des Stichworts [stichwort].
Future<(String, String, String?, String?)> _gemerkt(
  WidgetTester tester,
  AppDatenbank db,
  String stichwort,
) async {
  final s = (await tester.runAsync(
    () => (db.select(db.stichworte)..where((s) => s.stichwort.equals(stichwort))).getSingle(),
  ))!;
  return (s.kategorie, s.ziel, s.zahlungsart, s.zuordnung);
}

/// Lässt die Datenbank bei [wann] scheitern, bis [_entsperre] den Riegel löst.
Future<void> _sperre(WidgetTester tester, AppDatenbank db, String wann) => tester.runAsync(
      () => db.customStatement(
        "CREATE TRIGGER sperre $wann BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
      ),
    );

Future<void> _entsperre(WidgetTester tester, AppDatenbank db) =>
    tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));

/// Das Feld „Vertrag oder Kredit“ im Stichwort-Dialog. Sein Werttyp ist
/// privat; gesucht wird deshalb über die Beschriftung.
Finder _vertragsfeld() => find
    .ancestor(of: find.text('Vertrag oder Kredit'), matching: find.bySubtype<FormField<Object?>>())
    .first;

/// Die Einträge des Felds „Vertrag oder Kredit“.
List<String> _vertragseintraege(WidgetTester tester) => [
      for (final eintrag in tester
          .widget<DropdownButton<Object?>>(find.descendant(
            of: _vertragsfeld(),
            matching: find.bySubtype<DropdownButton<Object?>>(),
          ))
          .items!)
        (eintrag.child as Text).data!,
    ];

/// Der gewählte Wert des Felds „Vertrag oder Kredit“.
Object? _vertragswert(WidgetTester tester) =>
    tester.state<FormFieldState<Object?>>(_vertragsfeld()).value;

/// Wählt [eintrag] im Feld „Vertrag oder Kredit“.
Future<void> _waehleVertrag(WidgetTester tester, String eintrag) async {
  await _tippe(tester, _vertragsfeld());
  await _tippe(tester, find.text(eintrag).last);
}

/// Ein Stichwort mit gemerktem Vertrag oder Kredit am Ende der Liste.
Future<void> _neuesStichwort(
  AppDatenbank db,
  String stichwort, {
  String kategorie = 'Energie',
  String ziel = 'Zahlungen',
  String? zahlungsart,
  String? zuordnung,
}) async {
  final position = (await db.select(db.stichworte).get()).length + 1;
  await db.into(db.stichworte).insert(StichworteCompanion.insert(
        position: position,
        stichwort: stichwort,
        kategorie: kategorie,
        ziel: Value(ziel),
        zahlungsart: Value(zahlungsart),
        zuordnung: Value(zuordnung),
      ));
}

/// Merkt am vorhandenen Stichwort [stichwort] den Wert [zuordnung] mit der Art [zahlungsart].
Future<void> _merke(
  AppDatenbank db,
  String stichwort,
  String? zahlungsart,
  String? zuordnung,
) async {
  final n = await (db.update(db.stichworte)..where((s) => s.stichwort.equals(stichwort)))
      .write(StichworteCompanion(zahlungsart: Value(zahlungsart), zuordnung: Value(zuordnung)));
  expect(n, 1);
}

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('kontoimport') as Map<String, dynamic>;
  final sollZeilen = mappe.zeilen('tblImport');

  testWidgets('zeigt die Importliste der Finanzmappe mit Kategorie, Ziel und Status',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(find.text('Kontoimport'), findsOneWidget);
    // Kontoimport!M30–M32: 10 neu, 1 ohne Kategorie, 0 bereits erfasst.
    expect(_kennzahlen(tester), [
      ('Neue Buchungen', '${soll['neu']}', '8 ins Haushaltsbuch · 2 zu den Zahlungen'),
      ('Ohne Kategorie', '${soll['ohneKategorie']}', 'Zeile anklicken und Kategorie wählen'),
      ('Bereits erfasst', '${soll['bereitsErfasst']}', 'gleicher Tag und gleicher Betrag'),
    ]);
    expect((soll['neu'], soll['ohneKategorie'], soll['bereitsErfasst']), (10, 1, 0));
    expect(
      (_hinweis(tester).typ, _hinweis(tester).text, _hinweis(tester).zusatz),
      (
        StatusTyp.warnung,
        'Eine Buchung hat noch keine Kategorie: PayPal *Spielwaren Online.',
        '10 Buchungen können übernommen werden',
      ),
    );
    expect(_zusammenfassung(tester, _import), '11 Buchungen · 01.12.2026 bis 08.12.2026');
    expect(_beschriftung(_uebernehmen(tester)), '10 übernehmen');

    // Jede Zeile wie in tblImport: Kategorie, Ziel und Status. Unter
    // „Haushaltsbuch“ steht der Typ, bei einer Zahlung der vorgeschlagene
    // Vertrag oder Kredit.
    final zeilen = _tabelle(tester, _import);
    expect(zeilen, hasLength(sollZeilen.length));
    for (final (i, z) in sollZeilen.indexed) {
      final ohneKategorie = z['Kategorie'] == '⚠ zuordnen';
      final betrag = (z['Betrag'] as num).toDouble();
      final ziel = z['Ziel'] != 'Zahlungen'
          ? [z['Ziel'], if (!ohneKategorie) z['Typ']]
          : z['Kategorie'] == 'Kreditraten'
              ? ['Kredit „Autokredit“', 'vorgeschlagen']
              : ['Vertrag „Strom“', 'vorgeschlagen'];
      expect(
        (
          zeilen[i][0].single,
          zeilen[i][1].single,
          zeilen[i][2].first,
          zeilen[i][4].single,
          zeilen[i][5].single,
        ),
        (
          datumText(datumAus(z['Buchungstag'])!),
          z['Verwendungszweck / Empfänger'],
          ohneKategorie ? 'zuordnen' : z['Kategorie'],
          euroMitVorzeichen(betrag),
          ohneKategorie ? 'Kategorie fehlt' : 'neu',
        ),
        reason: '${z['Verwendungszweck / Empfänger']}',
      );
      expect(zeilen[i][3], ziel, reason: '${z['Verwendungszweck / Empfänger']}');
      expect((z['Status'] as String).startsWith('neu'), !ohneKategorie);
    }

    // Woher die Kategorie kommt und worauf eine Zahlung gebucht wird.
    expect(
      _zeile(tester, 'LOHN/GEHALT Muster GmbH Dezember'),
      (
        kategorie: 'Gehalt',
        woher: 'Stichwort „Gehalt“',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Einnahme',
        status: 'neu',
      ),
    );
    expect(
      _zeile(tester, 'Stadtwerke Musterstadt Abschlag Strom'),
      (
        kategorie: 'Energie',
        woher: 'Stichwort „Stadtwerke“',
        ziel: 'Vertrag „Strom“',
        zielUnten: 'vorgeschlagen',
        status: 'neu',
      ),
    );
    // Das Stichwort „Rate “ hat ein Leerzeichen am Ende.
    expect(
      _zeile(tester, 'Musterbank Rate Autokredit'),
      (
        kategorie: 'Kreditraten',
        woher: 'Stichwort „Rate“',
        ziel: 'Kredit „Autokredit“',
        zielUnten: 'vorgeschlagen',
        status: 'neu',
      ),
    );
    expect(_zeile(tester, 'PayPal *Spielwaren Online').woher, 'kein Stichwort passt');

    // Die Stichwörter in der Reihenfolge der Mappe; keines hat sich einen
    // Vertrag oder Kredit gemerkt.
    expect(_zusammenfassung(tester, _stichworte), '22 Stichwörter · das erste passende zählt');
    expect(
      [for (final z in _tabelle(tester, _stichworte)) (z[1].single, z[2].single, z[3].first)],
      [
        for (final z in mappe.zeilen('tblStichworte')) (z['Stichwort'], z['Kategorie'], z['Ziel']),
      ],
    );
    for (final z in _tabelle(tester, _stichworte)) {
      if (z[3].first == 'Zahlungen') {
        expect(z[3].last, 'automatisch', reason: z[1].single);
      } else {
        expect(z[3], hasLength(1), reason: z[1].single);
      }
    }

    // Zurück zu den Buchungen.
    await _tippe(tester, find.byIcon(Icons.chevron_left));
    expect(find.text(_import), findsNothing);
    expect(find.text('Neue Buchung'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine Kategorie von Hand und ein gemerktes Stichwort ordnen die Buchung zu',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'PayPal *Spielwaren Online');
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(
      find.text('07.12.2026 · PayPal *Spielwaren Online · ${euroMitVorzeichen(-49.99)}'),
      findsOneWidget,
    );
    expect(find.text('Automatisch: kein Stichwort passt'), findsOneWidget);
    // Fürs Haushaltsbuch braucht es keinen Vertrag oder Kredit.
    expect(find.text('Zuordnung'), findsNothing);

    // Ein Stichwort braucht eine Kategorie und muss im Text der Buchung stehen.
    await tester.enterText(_feld('Als Stichwort merken'), 'Spielwaren');
    await _speichere(tester);
    expect(find.text('Erst eine Kategorie wählen'), findsOneWidget);

    await _waehle<String>(tester, 'Kategorie', 'Kinder');
    await tester.enterText(_feld('Als Stichwort merken'), 'Spielzeug');
    await _speichere(tester);
    expect(find.text('Kommt im Text dieser Buchung nicht vor'), findsOneWidget);

    await tester.enterText(_feld('Als Stichwort merken'), 'spielwaren');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);

    expect(
      _zeile(tester, 'PayPal *Spielwaren Online'),
      (
        kategorie: 'Kinder',
        woher: 'von Hand gewählt',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Ausgabe',
        status: 'neu',
      ),
    );
    expect(_kennzahlen(tester).map((k) => k.$2), ['11', '0', '0']);
    expect(_kennzahlen(tester)[1].$3, 'alle Buchungen sind zugeordnet');
    expect(
      (_hinweis(tester).typ, _hinweis(tester).text),
      (StatusTyp.positiv, 'Alle neuen Buchungen sind zugeordnet und können übernommen werden.'),
    );
    expect(_beschriftung(_uebernehmen(tester)), '11 übernehmen');

    // Das neue Stichwort steht vorn und zählt vor allgemeineren.
    final stichworte = await tester.runAsync(
      () => (db.select(db.stichworte)..orderBy([(s) => OrderingTerm(expression: s.position)]))
          .get(),
    );
    expect(stichworte, hasLength(23));
    expect(
      (stichworte!.first.stichwort, stichworte.first.kategorie, stichworte.first.ziel),
      ('spielwaren', 'Kinder', 'Haushaltsbuch'),
    );
    expect(_tabelle(tester, _stichworte).first[1].single, 'spielwaren');

    // Ohne die Wahl von Hand greift jetzt das Stichwort.
    await _oeffneZeile(tester, _import, 'PayPal *Spielwaren Online');
    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Kinder');
    await _speichere(tester);
    expect(_zeile(tester, 'PayPal *Spielwaren Online').woher, 'Stichwort „spielwaren“');
    await beendeApp(tester);
  });

  testWidgets('Ziel und Zuordnung lassen sich von Hand wählen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    // Der Vorschlag aus dem Text der Bank steht schon im Dialog.
    await _oeffneZeile(tester, _import, 'Musterbank Rate Autokredit');
    expect(find.text('Automatisch: Kreditraten'), findsOneWidget);
    expect(find.text('Automatisch: Zahlungen'), findsOneWidget);
    expect(find.text('Kredit: Autokredit'), findsOneWidget);
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Kredit: Autokredit (Sondertilgung)');
    await _speichere(tester);
    expect(_zeile(tester, 'Musterbank Rate Autokredit').ziel, 'Sondertilgung „Autokredit“');
    expect(_zeile(tester, 'Musterbank Rate Autokredit').zielUnten, 'von Hand gewählt');

    // Ein Einkauf als Zahlung: Ohne Vertrag oder Kredit lässt er sich nicht übernehmen.
    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    expect(find.text('Vertrag oder Kredit, auf den die Zahlung gebucht wird'), findsOneWidget);
    await _speichere(tester);
    expect(
      _zeile(tester, 'EDEKA Center'),
      (
        kategorie: 'Lebensmittel',
        woher: 'Stichwort „EDEKA“',
        ziel: 'Zahlungen',
        zielUnten: 'Vertrag oder Kredit wählen',
        status: 'Zuordnung fehlt',
      ),
    );
    expect(_kennzahlen(tester).first, (
      'Neue Buchungen',
      '10',
      '7 ins Haushaltsbuch · 3 zu den Zahlungen',
    ));
    expect(_beschriftung(_uebernehmen(tester)), '9 übernehmen');

    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Zeitschriften-Abo');
    await _speichere(tester);
    expect(_zeile(tester, 'EDEKA Center').ziel, 'Vertrag „Zeitschriften-Abo“');
    expect(_zeile(tester, 'EDEKA Center').status, 'neu');
    expect(_beschriftung(_uebernehmen(tester)), '10 übernehmen');

    final zeilen = await tester.runAsync(() => db.select(db.importzeilen).get());
    final edeka = zeilen!.firstWhere((z) => z.verwendungszweck == 'EDEKA Center');
    expect(
      (edeka.zielManuell, edeka.zahlungsart, edeka.zuordnung),
      ('Zahlungen', zahlungsartVertrag, 'Zeitschriften-Abo'),
    );
    final rate = zeilen.firstWhere((z) => z.verwendungszweck == 'Musterbank Rate Autokredit');
    expect((rate.zahlungsart, rate.zuordnung), (zahlungsartSondertilgung, 'Autokredit'));

    // „Entfernen“ nimmt die Zeile aus der Importliste.
    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _tippe(tester, find.text('Entfernen'));
    expect(_zusammenfassung(tester, _import), startsWith('10 Buchungen'));
    await beendeApp(tester);
  });

  testWidgets('ein beendeter Vertrag wird nicht vorgeschlagen, bleibt aber von Hand wählbar',
      (tester) async {
    const strom = 'Stadtwerke Musterstadt Abschlag Strom';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      // Die Buchung vom 03.12.2026 kommt nach dem Ende.
      final n = await (db.update(db.vertraege)..where((v) => v.name.equals('Strom')))
          .write(VertraegeCompanion(endetAm: Value(DateTime.utc(2026, 10, 31))));
      expect(n, 1);
    });
    await _oeffne(tester);

    expect(
      _zeile(tester, strom),
      (
        kategorie: 'Energie',
        woher: 'Stichwort „Stadtwerke“',
        ziel: 'Zahlungen',
        zielUnten: 'Vertrag oder Kredit wählen',
        status: 'Zuordnung fehlt',
      ),
    );

    await _oeffneZeile(tester, _import, strom);
    expect(find.text('Vertrag: Strom'), findsNothing);
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Strom');
    await _speichere(tester);
    expect(_zeile(tester, strom).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, strom).zielUnten, 'von Hand gewählt');
    expect(_zeile(tester, strom).status, 'neu');

    // Die Wahl weicht vom (leeren) Vorschlag ab und wird deshalb festgehalten.
    final zeilen = await tester.runAsync(() => db.select(db.importzeilen).get());
    final zeile = zeilen!.firstWhere((z) => z.verwendungszweck == strom);
    expect((zeile.zahlungsart, zeile.zuordnung), (zahlungsartVertrag, 'Strom'));
    await beendeApp(tester);
  });

  testWidgets('die Vertragsnummer im Text schlägt den Vertrag vor; dieselbe Wahl wird nicht '
      'festgehalten', (tester) async {
    const text = 'SEPA-Lastschrift HR-220146';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      final n = await (db.update(db.vertraege)
            ..where((v) => v.name.equals('Hausratversicherung')))
          .write(const VertraegeCompanion(vertragsnummer: Value('HR-220146')));
      expect(n, 1);
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 1),
            verwendungszweck: text,
            betrag: -14.9,
            kategorieManuell: const Value('Versicherungen'),
            zielManuell: const Value('Zahlungen'),
          ));
    });
    await _oeffne(tester);

    expect(_zeile(tester, text).ziel, 'Vertrag „Hausratversicherung“');
    expect(_zeile(tester, text).zielUnten, 'vorgeschlagen');

    await _oeffneZeile(tester, _import, text);
    expect(find.text('Vertrag: Hausratversicherung'), findsOneWidget);
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Hausratversicherung');
    await _speichere(tester);
    expect(_zeile(tester, text).ziel, 'Vertrag „Hausratversicherung“');
    expect(_zeile(tester, text).zielUnten, 'vorgeschlagen');

    // Die Wahl gleicht dem Vorschlag über die Nummer und bleibt deshalb leer.
    final zeilen = await tester.runAsync(() => db.select(db.importzeilen).get());
    final zeile = zeilen!.firstWhere((z) => z.verwendungszweck == text);
    expect((zeile.zielManuell, zeile.zahlungsart, zeile.zuordnung), ('Zahlungen', '', ''));
    await beendeApp(tester);
  });

  testWidgets('Übernehmen schreibt ins Haushaltsbuch und zu den Zahlungen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungenVorher = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    final zahlungenVorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
    await _oeffne(tester);

    await _tippe(tester, find.text('10 übernehmen'));
    expect(
      find.text('8 Buchungen ins Haushaltsbuch übernommen und 2 Zahlungen gebucht.'),
      findsOneWidget,
    );

    // Die Bereiche „Übernahme“ des Blatts Kontoimport.
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!;
    expect(
      [
        for (final b in buchungen.skip(buchungenVorher))
          (b.datum, b.beschreibung, b.kategorie, b.typ, b.betrag),
      ],
      [
        for (final b in (soll['haushaltsbuch'] as List).cast<Map<String, dynamic>>())
          (
            datumAus(b['datum']),
            b['beschreibung'],
            b['kategorie'],
            b['typ'],
            (b['betrag'] as num).toDouble(),
          ),
      ],
    );
    final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
    expect(
      [
        for (final z in zahlungen.skip(zahlungenVorher))
          (z.datum, z.zahlungsart, z.zuordnung, z.betrag, z.notiz),
      ],
      [
        (
          DateTime.utc(2026, 12, 3),
          zahlungsartVertrag,
          'Strom',
          95.0,
          'Stadtwerke Musterstadt Abschlag Strom',
        ),
        (
          DateTime.utc(2026, 12, 8),
          zahlungsartKreditrate,
          'Autokredit',
          338.86,
          'Musterbank Rate Autokredit',
        ),
      ],
    );
    expect(
      [
        for (final z in (soll['zahlungen'] as List).cast<Map<String, dynamic>>())
          (z['verwendungszweck'], (z['betrag'] as num).toDouble()),
      ],
      [for (final z in zahlungen.skip(zahlungenVorher)) (z.notiz, z.betrag)],
    );

    // Nur die Buchung ohne Kategorie bleibt in der Liste.
    expect(_tabelle(tester, _import).map((z) => z[1].single), ['PayPal *Spielwaren Online']);
    expect(_kennzahlen(tester).map((k) => k.$2), ['0', '1', '0']);
    expect(_kennzahlen(tester).first.$3, 'nichts zu übernehmen');
    expect(_hinweis(tester).zusatz, 'nichts zu übernehmen');
    expect(_uebernehmen(tester).onPressed, isNull);

    // Im Haushaltsbuch zählen die Buchungen im Dezember mit: 3.250 + 1.850 + 259 €.
    await _tippe(tester, find.byIcon(Icons.chevron_left));
    expect(find.textContaining('Dezember 2026 · Einnahmen ${euro(5359)}'), findsOneWidget);
    expect(find.text('REWE SAGT DANKE 4711'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('fehlt der Kredit einer Zahlung, wird nichts übernommen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungenVorher = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    final zahlungenVorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
    await _oeffne(tester);
    expect(_zeile(tester, 'Musterbank Rate Autokredit').ziel, 'Kredit „Autokredit“');

    // Der Kredit verschwindet, nachdem die Liste ihn zugeordnet hat – an der
    // App vorbei, damit die Liste ihn weiter anbietet.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM kredite WHERE name = 'Autokredit'"),
    );
    await _tippe(tester, find.text('10 übernehmen'));

    expect(find.text('Übernahme nicht möglich'), findsOneWidget);
    expect(
      find.text(
        'Den Kredit „Autokredit“ gibt es nicht mehr. Es wurde nichts übernommen. '
        'Ordne die Buchung neu zu.',
      ),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Schließen'));

    // Auch die Buchungen fürs Haushaltsbuch und die Zahlung auf den Vertrag
    // sind nicht geschrieben; die Importliste ist vollständig.
    expect(await tester.runAsync(() => db.select(db.buchungen).get()), hasLength(buchungenVorher));
    expect(await tester.runAsync(() => db.select(db.zahlungen).get()), hasLength(zahlungenVorher));
    expect(_zusammenfassung(tester, _import), startsWith('11 Buchungen'));
    expect(_uebernehmen(tester).onPressed, isNotNull);
    await beendeApp(tester);
  });

  testWidgets('steht eine Zeile nicht mehr in der Liste, wird nichts übernommen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    final zahlungenVorher = await _anzahl(tester, () => db.select(db.zahlungen).get());
    await _oeffne(tester);

    // Die Zeile verschwindet an der App vorbei – die Liste zeigt sie noch.
    await tester.runAsync(
      () => db.customStatement(
        "DELETE FROM importzeilen WHERE verwendungszweck = 'REWE SAGT DANKE 4711'",
      ),
    );
    await _tippe(tester, find.text('10 übernehmen'));

    expect(find.text('Übernahme nicht möglich'), findsOneWidget);
    expect(
      find.text('Eine der Buchungen steht nicht mehr in der Importliste. Es wurde nichts '
          'übernommen – sieh dir die Liste noch einmal an.'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Schließen'));
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    expect(await _anzahl(tester, () => db.select(db.zahlungen).get()), zahlungenVorher);
    expect(await _anzahl(tester, () => db.select(db.importzeilen).get()), 10);
    await beendeApp(tester);
  });

  testWidgets('„Trotzdem übernehmen“ auf eine verschwundene Zeile bucht nichts', (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitErfassten);
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'REWE SAGT DANKE 4711');
    await tester.runAsync(
      () => db.customStatement(
        "DELETE FROM importzeilen WHERE verwendungszweck = 'REWE SAGT DANKE 4711'",
      ),
    );
    await _tippe(tester, find.text('Trotzdem übernehmen'));

    expect(find.text('Importierte Buchung'), findsNothing);
    expect(
      find.text('Die Buchung steht nicht mehr in der Importliste – es wurde nichts übernommen.'),
      findsOneWidget,
    );
    expect(find.text('1 Buchung ins Haushaltsbuch übernommen.'), findsNothing);
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    await beendeApp(tester);
  });

  testWidgets('ein Eingang mit Ausgaben-Kategorie wird als Erstattung gebucht – die '
      'Datenprüfung findet daran nichts', (tester) async {
    final db = await starteApp(
      tester,
      vorbereiten: (db) => db.delete(db.importzeilen).go(),
      ueberschreiben: [
        _datei((
          name: 'erstattung.csv',
          bytes: latin1.encode(
            '"Auftragskonto";"Buchungstag";"Valutadatum";"Buchungstext";"Verwendungszweck";'
            '"Beguenstigter/Zahlungspflichtiger";"Betrag";"Waehrung";"Info"\n'
            '"Girokonto";"04.12.26";"04.12.26";"GUTSCHRIFT";"Pfand";"REWE Markt";'
            '"3,25";"EUR";"Umsatz gebucht"\n',
          ),
        )),
      ],
    );
    await _oeffne(tester);
    await _tippe(tester, find.text('CSV-Datei wählen').first);
    await _tippe(tester, find.text('1 Umsatz einlesen'));

    // Das Stichwort „REWE“ ordnet den Eingang „Lebensmittel“ zu.
    expect(_zeile(tester, 'REWE Markt Pfand').kategorie, 'Lebensmittel');
    expect(_zeile(tester, 'REWE Markt Pfand').zielUnten, 'Erstattung');
    await _tippe(tester, find.text('1 übernehmen'));

    final buchung = (await tester.runAsync(() => db.select(db.buchungen).getSingle()))!;
    expect(
      (buchung.beschreibung, buchung.kategorie, buchung.typ, buchung.betrag),
      ('REWE Markt Pfand', 'Lebensmittel', buchungstypErstattung, 3.25),
    );
    expect(await tester.runAsync(() => DatenpruefungRepository(db).pruefe()), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('was schon im Haushaltsbuch oder bei den Zahlungen steht, gilt als erfasst',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitErfassten);
    await _oeffne(tester);

    expect(_kennzahlen(tester).map((k) => k.$2), ['8', '1', '2']);
    expect(_kennzahlen(tester).first.$3, '7 ins Haushaltsbuch · 1 zu den Zahlungen');
    expect(_zeile(tester, 'REWE SAGT DANKE 4711').status, 'bereits erfasst');
    expect(_zeile(tester, 'Musterbank Rate Autokredit').status, 'bereits erfasst');
    expect(_beschriftung(_uebernehmen(tester)), '8 übernehmen');
    expect(
      find.textContaining('Ist es doch eine andere Buchung, öffne die Zeile und wähle '
          '„Trotzdem übernehmen“.'),
      findsOneWidget,
    );

    // Eine neue Buchung braucht den Umweg nicht.
    await _oeffneZeile(tester, _import, 'EDEKA Center');
    expect(find.text('Trotzdem übernehmen'), findsNothing);
    expect(find.textContaining('Gilt als bereits erfasst'), findsNothing);
    expect(find.byType(Datentabelle), findsNWidgets(2));
    await _tippe(tester, find.text('Abbrechen'));

    // Der Dialog nennt den Eintrag, dem die Buchung gleicht.
    await _oeffneZeile(tester, _import, 'REWE SAGT DANKE 4711');
    expect(
      find.text('Gilt als bereits erfasst: Mit diesem Datum und diesem Betrag steht schon ein '
          'Eintrag in der App.'),
      findsOneWidget,
    );
    expect(_zwillinge(tester), [('Haushaltsbuch', 'Wocheneinkauf', 'Lebensmittel\nAusgabe')]);
    expect(
      find.text('Ist das eine andere Buchung, wähle „Trotzdem übernehmen“ – sie wird sofort '
          'gebucht und aus der Importliste genommen. „Speichern“ merkt nur Kategorie und Ziel.'),
      findsOneWidget,
    );

    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.text('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);

    // Im Haushaltsbuch stehen jetzt beide Einkäufe dieses Tages.
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!;
    expect(
      [
        for (final b in buchungen)
          if (datumText(b.datum) == '02.12.2026' && b.betrag == 84.37)
            (b.beschreibung, b.kategorie, b.typ),
      ],
      [
        ('Wocheneinkauf', 'Lebensmittel', buchungstypAusgabe),
        ('REWE SAGT DANKE 4711', 'Lebensmittel', buchungstypAusgabe),
      ],
    );
    expect(
      _tabelle(tester, _import).map((z) => z[1].single),
      isNot(contains('REWE SAGT DANKE 4711')),
    );
    expect(_zusammenfassung(tester, _import), startsWith('10 Buchungen'));
    expect(_kennzahlen(tester).map((k) => k.$2), ['8', '1', '1']);
    expect(_beschriftung(_uebernehmen(tester)), '8 übernehmen');
    await beendeApp(tester);
  });

  testWidgets('Trotzdem übernehmen bucht eine Zahlung auf den Kredit', (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitErfassten);
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'Musterbank Rate Autokredit');
    // Eine Zahlung ohne Notiz hat keine Beschreibung.
    expect(_zwillinge(tester), [('Zahlungen', '–', 'Kredit: Autokredit')]);
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.text('1 Zahlung gebucht.'), findsOneWidget);

    final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
    expect(
      [
        for (final z in zahlungen)
          if (datumText(z.datum) == '08.12.2026' && z.betrag == 338.86)
            (z.zahlungsart, z.zuordnung, z.notiz),
      ],
      [
        (zahlungsartKreditrate, 'Autokredit', ''),
        (zahlungsartKreditrate, 'Autokredit', 'Musterbank Rate Autokredit'),
      ],
    );
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    expect(_zusammenfassung(tester, _import), startsWith('10 Buchungen'));
    expect(_kennzahlen(tester).map((k) => k.$2), ['8', '1', '1']);
    await beendeApp(tester);
  });

  testWidgets('ein Doppelklick auf „Trotzdem übernehmen“ bucht nur einmal', (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitErfassten);
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'REWE SAGT DANKE 4711');
    // Der zweite Klick kommt, bevor sich der Button sperrt.
    await tester.tap(find.text('Trotzdem übernehmen'));
    await tester.tap(find.text('Trotzdem übernehmen'));
    await tester.pumpAndSettle();

    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher + 1);
    // Nur der Dialog ist zu – die Ansicht dahinter steht noch und meldet einmal.
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.text('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);
    expect(_zusammenfassung(tester, _import), startsWith('10 Buchungen'));
    await beendeApp(tester);
  });

  testWidgets('ein Doppelklick auf „übernehmen“ übernimmt einmal und meldet keinen Fehler',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    final zahlungenVorher = await _anzahl(tester, () => db.select(db.zahlungen).get());
    await _oeffne(tester);

    // Der zweite Klick kommt, bevor sich der Button sperrt.
    await tester.tap(find.text('10 übernehmen'));
    await tester.tap(find.text('10 übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text('Übernahme nicht möglich'), findsNothing);
    final buchungen = await _anzahl(tester, () => db.select(db.buchungen).get());
    final zahlungen = await _anzahl(tester, () => db.select(db.zahlungen).get());
    expect(buchungen + zahlungen, buchungenVorher + zahlungenVorher + 10);
    // Übrig bleibt nur die Zeile, die nichts zum Übernehmen hat.
    expect(await _anzahl(tester, () => db.select(db.importzeilen).get()), 1);
    await beendeApp(tester);
  });

  testWidgets('ohne Kategorie lässt sich nichts trotzdem übernehmen', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 7),
            beschreibung: 'Geburtstagsgeschenk',
            kategorie: 'Freizeit & Urlaub',
            typ: buchungstypAusgabe,
            betrag: 49.99,
          ));
    });
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    await _oeffne(tester);

    // „Bereits erfasst“ geht vor „Kategorie fehlt“.
    expect(_zeile(tester, 'PayPal *Spielwaren Online').status, 'bereits erfasst');
    // Ohne Kategorie bleibt die Zelle „Ziel“ einzeilig.
    expect(_zeile(tester, 'PayPal *Spielwaren Online').zielUnten, isNull);
    expect(_kennzahlen(tester).map((k) => k.$2), ['10', '0', '1']);

    await _oeffneZeile(tester, _import, 'PayPal *Spielwaren Online');
    expect(
      _zwillinge(tester),
      [('Haushaltsbuch', 'Geburtstagsgeschenk', 'Freizeit & Urlaub\nAusgabe')],
    );
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Zum Übernehmen eine Kategorie wählen'), findsOneWidget);
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    expect(await _anzahl(tester, () => db.select(db.importzeilen).get()), 11);

    // Mit Kategorie wird gebucht – und das Stichwort aus dem Dialog gemerkt.
    await _waehle<String>(tester, 'Kategorie', 'Kinder');
    await tester.enterText(_feld('Als Stichwort merken'), 'spielwaren');
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.text('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);

    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!;
    expect(buchungen, hasLength(buchungenVorher + 1));
    final neu = buchungen.singleWhere((b) => b.beschreibung == 'PayPal *Spielwaren Online');
    expect(
      (datumText(neu.datum), neu.kategorie, neu.typ, neu.betrag),
      ('07.12.2026', 'Kinder', buchungstypAusgabe, 49.99),
    );
    expect(await _anzahl(tester, () => db.select(db.importzeilen).get()), 10);
    expect(_tabelle(tester, _stichworte).first.sublist(1).map((z) => z.single), [
      'spielwaren',
      'Kinder',
      'Haushaltsbuch',
    ]);
    expect(_tabelle(tester, _stichworte), hasLength(23));
    await beendeApp(tester);
  });

  testWidgets('eine Zahlung braucht zum Trotzdem-Übernehmen einen Vertrag oder Kredit',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 4),
            beschreibung: 'Großeinkauf',
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 112.45,
          ));
    });
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    final zahlungenVorher = await _anzahl(tester, () => db.select(db.zahlungen).get());
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Zum Übernehmen einen Vertrag oder Kredit wählen'), findsOneWidget);
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(await _anzahl(tester, () => db.select(db.zahlungen).get()), zahlungenVorher);

    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Zeitschriften-Abo');
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.text('1 Zahlung gebucht.'), findsOneWidget);

    final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
    expect(zahlungen, hasLength(zahlungenVorher + 1));
    final neu = zahlungen.singleWhere((z) => z.notiz == 'EDEKA Center');
    expect(
      (datumText(neu.datum), neu.zahlungsart, neu.zuordnung, neu.betrag),
      ('04.12.2026', zahlungsartVertrag, 'Zeitschriften-Abo', 112.45),
    );
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    await beendeApp(tester);
  });

  testWidgets('fehlt der Kredit beim Trotzdem-Übernehmen, sagt es das Feld „Zuordnung“',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitErfassten);
    final zahlungenVorher = await _anzahl(tester, () => db.select(db.zahlungen).get());
    await _oeffne(tester);

    // Der Kredit verschwindet an der App vorbei – der Dialog bietet ihn weiter an.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM kredite WHERE name = 'Autokredit'"),
    );
    await _oeffneZeile(tester, _import, 'Musterbank Rate Autokredit');
    await tester.enterText(_feld('Als Stichwort merken'), 'Musterbank');
    await _tippe(tester, find.text('Trotzdem übernehmen'));

    expect(find.text('Den Kredit „Autokredit“ gibt es nicht mehr.'), findsOneWidget);
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    // Nichts ist geschrieben – auch das Stichwort nicht.
    expect(await _anzahl(tester, () => db.select(db.zahlungen).get()), zahlungenVorher);
    expect(await _anzahl(tester, () => db.select(db.importzeilen).get()), 11);
    expect(await _anzahl(tester, () => db.select(db.stichworte).get()), 22);

    // Mit einem Kredit, den es gibt, geht es weiter; das Stichwort entsteht einmal.
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Kredit: Küchenfinanzierung');
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.text('1 Zahlung gebucht.'), findsOneWidget);
    final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
    expect(zahlungen, hasLength(zahlungenVorher + 1));
    final neu = zahlungen.singleWhere((z) => z.notiz == 'Musterbank Rate Autokredit');
    expect(
      (neu.zahlungsart, neu.zuordnung, neu.betrag),
      (zahlungsartKreditrate, 'Küchenfinanzierung', 338.86),
    );
    final stichworte = (await tester.runAsync(() => db.select(db.stichworte).get()))!;
    expect(stichworte, hasLength(23));
    final gemerkt = stichworte.singleWhere((s) => s.stichwort == 'Musterbank');
    expect((gemerkt.position, gemerkt.kategorie, gemerkt.ziel), (1, 'Kreditraten', 'Zahlungen'));
    await beendeApp(tester);
  });

  testWidgets('Speichern einer erfassten Zeile bucht nichts', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _mitErfassten(db);
      // Ein zweiter Eintrag mit dem Tag und dem Betrag des Einkaufs.
      await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 2),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Strom',
            betrag: 84.37,
            notiz: const Value('Nachzahlung'),
          ));
    });
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    final zahlungenVorher = await _anzahl(tester, () => db.select(db.zahlungen).get());
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'REWE SAGT DANKE 4711');
    expect(
      find.text('Gilt als bereits erfasst: Mit diesem Datum und diesem Betrag stehen schon 2 '
          'Einträge in der App.'),
      findsOneWidget,
    );
    expect(_zwillinge(tester), [
      ('Haushaltsbuch', 'Wocheneinkauf', 'Lebensmittel\nAusgabe'),
      ('Zahlungen', 'Nachzahlung', 'Vertrag: Strom'),
    ]);

    await _waehle<String>(tester, 'Kategorie', 'Freizeit & Urlaub');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      _zeile(tester, 'REWE SAGT DANKE 4711'),
      (
        kategorie: 'Freizeit & Urlaub',
        woher: 'von Hand gewählt',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Ausgabe',
        status: 'bereits erfasst',
      ),
    );
    expect(_zusammenfassung(tester, _import), startsWith('11 Buchungen'));
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    expect(await _anzahl(tester, () => db.select(db.zahlungen).get()), zahlungenVorher);
    await beendeApp(tester);
  });

  testWidgets('eine CSV-Datei wird gelesen, geprüft und nicht doppelt aufgenommen',
      (tester) async {
    final db = await starteApp(
      tester,
      vorbereiten: (db) async {
        await ladeMappe(db);
        await db.delete(db.importzeilen).go();
      },
      ueberschreiben: [_datei((name: 'umsaetze.csv', bytes: _auszug))],
    );
    await _oeffne(tester);

    expect(find.text('Noch nichts eingelesen'), findsOneWidget);
    expect(find.byType(Hinweisband), findsNothing);
    expect(_kennzahlen(tester).map((k) => k.$2), ['0', '0', '0']);

    await _tippe(tester, find.text('CSV-Datei wählen').first);
    expect(find.text('Kontoauszug einlesen'), findsOneWidget);
    expect(
      find.text('„umsaetze.csv“: 3 Umsätze vom 01.12.2026 bis 05.12.2026. Stimmt die Zuordnung '
          'der Spalten?'),
      findsOneWidget,
    );
    expect(find.text('Eine Zeile ohne Datum oder Betrag wird übersprungen.'), findsOneWidget);
    // Empfänger und Verwendungszweck ergeben zusammen den Text – Umlaute aus Windows-1252.
    expect(find.text('Bäckerei Sonne Brötchen-Abo Dezember'), findsOneWidget);
    expect(find.text(euroMitVorzeichen(-12.5)), findsOneWidget);

    // Ohne die Spalte des Empfängers bleibt nur der Verwendungszweck.
    await _waehle<int>(tester, 'Empfänger', '–');
    expect(find.text('Brötchen-Abo Dezember'), findsOneWidget);
    await _waehle<int>(tester, 'Empfänger', 'Beguenstigter/Zahlungspflichtiger');
    expect(find.text('Bäckerei Sonne Brötchen-Abo Dezember'), findsOneWidget);

    await _tippe(tester, find.text('3 Umsätze einlesen'));
    expect(find.text('Kontoauszug einlesen'), findsNothing);
    expect(find.text('3 Umsätze eingelesen.'), findsOneWidget);

    // Die älteste Buchung zuerst; Stichwörter ordnen zwei der drei zu.
    expect(
      [for (final z in _tabelle(tester, _import)) (z[0].single, z[1].single, z[2].first)],
      [
        ('01.12.2026', 'Muster GmbH Dezember', 'zuordnen'),
        ('02.12.2026', 'REWE Markt SAGT DANKE 4711', 'Lebensmittel'),
        ('05.12.2026', 'Bäckerei Sonne Brötchen-Abo Dezember', 'zuordnen'),
      ],
    );
    expect(_kennzahlen(tester).map((k) => k.$2), ['1', '2', '0']);
    expect(_hinweis(tester).text, '2 Buchungen haben noch keine Kategorie.');
    expect(_hinweis(tester).zusatz, '1 Buchung kann übernommen werden');
    final zeilen = await tester.runAsync(() => db.select(db.importzeilen).get());
    expect(zeilen!.map((z) => z.betrag), unorderedEquals([-12.5, -84.37, 3250.0]));

    // Dieselbe Datei noch einmal: Es kommt nichts doppelt hinein.
    await _tippe(tester, find.text('CSV-Datei wählen'));
    expect(
      find.text('Eine Zeile ohne Datum oder Betrag wird übersprungen. 3 Umsätze stehen schon in '
          'der Importliste und kommen nicht doppelt hinein.'),
      findsOneWidget,
    );
    final einlesen = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '0 Umsätze einlesen'),
    );
    expect(einlesen.onPressed, isNull);
    await _tippe(tester, find.text('Abbrechen'));
    expect(_tabelle(tester, _import), hasLength(3));
    await beendeApp(tester);
  });

  testWidgets('eine Datei ohne Buchungen wird abgelehnt, ein Abbruch ändert nichts',
      (tester) async {
    Datei? datei = (name: 'notizen.txt', bytes: utf8.encode('Einkaufsliste;Menge\nBrot;2\n'));
    await starteApp(
      tester,
      ueberschreiben: [dateiwahlProvider.overrideWithValue(() async => datei)],
    );
    await _oeffne(tester);

    await _tippe(tester, find.text('CSV-Datei wählen').first);
    expect(find.text('Kein Kontoauszug erkannt'), findsOneWidget);
    expect(
      find.textContaining('„notizen.txt“: In der Datei wurden keine Buchungen'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Schließen'));
    expect(find.text('Noch nichts eingelesen'), findsOneWidget);

    // Der Datei-Dialog wurde abgebrochen.
    datei = null;
    await _tippe(tester, find.text('CSV-Datei wählen').first);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Noch nichts eingelesen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Liste leeren fragt nach und lässt das Haushaltsbuch unberührt', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    await _oeffne(tester);

    await _tippe(tester, find.text('Liste leeren'));
    expect(find.text('Importliste leeren?'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(_tabelle(tester, _import), hasLength(11));

    await _tippe(tester, find.text('Liste leeren'));
    await _tippe(tester, find.text('Leeren'));
    expect(find.text('Noch nichts eingelesen'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.importzeilen).get()), isEmpty);
    expect((await tester.runAsync(() => db.select(db.buchungen).get()))!.length, buchungen);
    // Die Stichwörter bleiben.
    expect(_tabelle(tester, _stichworte), hasLength(22));
    await beendeApp(tester);
  });

  testWidgets('Stichwörter anlegen, ändern und löschen wirkt sofort auf die Importliste',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    // Neu: Pflichtfelder, dann an erster Stelle einsortiert.
    await _tippe(tester, find.text('Neues Stichwort'));
    expect(find.text('Neues Stichwort'), findsNWidgets(2));
    expect(tester.widget<TextFormField>(_feld('Position')).controller!.text, '23');
    await _speichere(tester);
    expect(find.text('Pflichtfeld'), findsNWidgets(2));

    await tester.enterText(_feld('Stichwort'), 'paypal');
    await tester.enterText(_feld('Position'), '1');
    await _waehle<String>(tester, 'Kategorie', 'Freizeit & Urlaub');
    await _speichere(tester);
    expect(_zusammenfassung(tester, _stichworte), startsWith('23 Stichwörter'));
    expect(
      [for (final z in _tabelle(tester, _stichworte).take(2)) (z[0].single, z[1].single)],
      [('1', 'paypal'), ('2', 'Gehalt')],
    );
    expect(
      _zeile(tester, 'PayPal *Spielwaren Online'),
      (
        kategorie: 'Freizeit & Urlaub',
        woher: 'Stichwort „paypal“',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Ausgabe',
        status: 'neu',
      ),
    );
    expect(_kennzahlen(tester).map((k) => k.$2), ['11', '0', '0']);

    // Ändern: andere Kategorie, Ziel „Zahlungen“.
    await _oeffneZeile(tester, _stichworte, 'paypal');
    expect(find.text('Stichwort bearbeiten'), findsOneWidget);
    await _waehle<String>(tester, 'Kategorie', 'Kinder');
    await _waehle<Importziel>(tester, 'Ziel', 'Zahlungen');
    await _speichere(tester);
    expect(_zeile(tester, 'PayPal *Spielwaren Online').kategorie, 'Kinder');
    expect(_zeile(tester, 'PayPal *Spielwaren Online').ziel, 'Zahlungen');
    expect(_zeile(tester, 'PayPal *Spielwaren Online').zielUnten, 'Vertrag oder Kredit wählen');
    expect(_zeile(tester, 'PayPal *Spielwaren Online').status, 'Zuordnung fehlt');
    expect(
      _hinweis(tester).text,
      'Bei einer Zahlung fehlt noch der Vertrag oder Kredit: PayPal *Spielwaren Online.',
    );

    // Löschen mit Rückfrage: Ohne Stichwort fehlt die Kategorie wieder.
    await _oeffneZeile(tester, _stichworte, 'paypal');
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Stichwort löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(_tabelle(tester, _stichworte), hasLength(22));
    expect(_tabelle(tester, _stichworte).first[1].single, 'Gehalt');
    expect(_zeile(tester, 'PayPal *Spielwaren Online').status, 'Kategorie fehlt');
    await beendeApp(tester);
  });

  testWidgets('in eine leere Stichwortliste lässt sich die Standardliste laden', (tester) async {
    await starteApp(tester, vorbereiten: (db) => db.delete(db.stichworte).go());
    await _oeffne(tester);

    expect(_zusammenfassung(tester, _stichworte), startsWith('0 Stichwörter'));
    expect(find.textContaining('Noch keine Stichwörter'), findsOneWidget);

    await _tippe(tester, find.text('Standardliste laden'));
    expect(_zusammenfassung(tester, _stichworte), startsWith('20 Stichwörter'));
    expect(find.text('Standardliste laden'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine neue Datenbank zeigt die Startliste und den Leerzustand', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    expect(find.text('Noch nichts eingelesen'), findsOneWidget);
    expect(find.text('CSV-Datei wählen'), findsNWidgets(2));
    expect(_zusammenfassung(tester, _stichworte), startsWith('20 Stichwörter'));
    // Ohne Importliste sagt das Dashboard nichts zum Kontoimport.
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Kontoimport: Buchungen ohne Kategorie'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Guthaben vom Vertragspartner wird Einnahme unter „Sonstiges“', (tester) async {
    const text = 'Stadtwerke Musterstadt Guthaben';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.importzeilen).insert(_neueZeile(text, 84.2));
    });
    await _oeffne(tester);

    expect(
      _zeile(tester, text),
      (
        kategorie: 'Sonstiges',
        woher: 'Stichwort „Stadtwerke“',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Einnahme',
        status: 'neu',
      ),
    );

    await _oeffneZeile(tester, _import, text);
    expect(find.text('Automatisch: Sonstiges'), findsOneWidget);
    expect(
      find.text('Wird als Einnahme unter „Sonstiges“ ins Haushaltsbuch übernommen – ein Guthaben '
          'vom Vertragspartner zählt als Einnahme.'),
      findsOneWidget,
    );
    // Ein Stichwort für das Guthaben träfe auch die Abschläge – das sagt schon der Hilfetext.
    const nichtMoeglich = 'hier nicht möglich – auch die Abschläge gingen dann nach „Sonstiges“';
    expect(find.text(nichtMoeglich), findsOneWidget);
    expect(find.textContaining('auch Abbuchungen, bekommen'), findsNothing);
    await tester.enterText(_feld('Als Stichwort merken'), 'Stadtwerke');
    await _speichere(tester);
    expect(
      find.text('Nicht möglich: Auch die Abschläge gingen dann nach „Sonstiges“.'),
      findsOneWidget,
    );
    expect(find.text('Importierte Buchung'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    // Mit „Sonstiges“ von Hand gilt das nicht: Das Stichwort lässt sich merken.
    await _oeffneZeile(tester, _import, text);
    await _waehle<String>(tester, 'Kategorie', 'Sonstiges');
    expect(find.text(nichtMoeglich), findsNothing);
    expect(
      find.text('optional – künftige Buchungen mit diesem Text, auch Abbuchungen, bekommen '
          '„Sonstiges“'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Auch mit dem Ziel „Haushaltsbuch“ von Hand.
    await tester.runAsync(
      () => (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(text)))
          .write(const ImportzeilenCompanion(zielManuell: Value('Haushaltsbuch'))),
    );
    await tester.pumpAndSettle();
    expect(_zeile(tester, text).kategorie, 'Sonstiges');
    expect(_zeile(tester, text).zielUnten, 'Einnahme');

    // Eine Ausgaben-Kategorie von Hand macht das Guthaben zur Erstattung.
    await tester.runAsync(
      () => (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(text))).write(
        const ImportzeilenCompanion(kategorieManuell: Value('Energie'), zielManuell: Value('')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      _zeile(tester, text),
      (
        kategorie: 'Energie',
        woher: 'von Hand gewählt',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Erstattung',
        status: 'neu',
      ),
    );

    // Ohne die Wahl von Hand wird es eine Einnahme unter „Sonstiges“.
    await tester.runAsync(
      () => (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(text)))
          .write(const ImportzeilenCompanion(kategorieManuell: Value(''))),
    );
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('11 übernehmen'));
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!;
    final guthaben = buchungen.singleWhere((b) => b.beschreibung == text);
    expect(
      (datumText(guthaben.datum), guthaben.kategorie, guthaben.typ, guthaben.betrag),
      ('09.12.2026', 'Sonstiges', buchungstypEinnahme, 84.2),
    );
    await beendeApp(tester);
  });

  testWidgets('fehlt „Sonstiges“ in den Einnahmen, fehlt die Kategorie', (tester) async {
    const text = 'Stadtwerke Musterstadt Guthaben';
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      final n = await (db.delete(db.listenwerte)
            ..where((l) => l.liste.equals(Listen.kategorienEinnahmen))
            ..where((l) => l.wert.equals('Sonstiges')))
          .go();
      expect(n, 1);
      await db.into(db.importzeilen).insert(_neueZeile(text, 84.2));
    });
    await _oeffne(tester);

    expect(
      _zeile(tester, text),
      (
        kategorie: 'zuordnen',
        woher: '„Sonstiges“ fehlt',
        ziel: 'Haushaltsbuch',
        zielUnten: null,
        status: 'Kategorie fehlt',
      ),
    );

    await _oeffneZeile(tester, _import, text);
    expect(
      _band(tester),
      'Ein Eingang zum Stichwort „Stadtwerke“ gehört zu „Sonstiges“ bei den Einnahmen – diese '
      'Kategorie fehlt dort. Wähle die Kategorie selbst oder lege „Sonstiges“ in den '
      'Einstellungen an.',
    );
    await beendeApp(tester);
  });

  testWidgets('ein Eingang zum Kreditraten-Stichwort wird keine Kreditrate', (tester) async {
    const text = 'Musterbank Rate Autokredit Rueckbuchung';
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.importzeilen).insert(_neueZeile(text, 338.86));
    });
    await _oeffne(tester);

    expect(
      _zeile(tester, text),
      (
        kategorie: 'zuordnen',
        woher: 'Eingang, keine Kreditrate',
        ziel: 'Haushaltsbuch',
        zielUnten: null,
        status: 'Kategorie fehlt',
      ),
    );

    await _oeffneZeile(tester, _import, text);
    expect(
      _band(tester),
      'Das Stichwort „Rate“ ordnet „Kreditraten“ zu, aber dies ist ein Eingang. Er wird nicht als '
      'Kreditrate gebucht – wähle die Kategorie selbst.',
    );
    // Erst die Einnahmen, dann die Kategorien nur der Ausgaben, „Umbuchung“ zuletzt.
    expect(_kategorieeintraege(tester), [
      '',
      'Gehalt',
      'Nebeneinkommen',
      'Kindergeld & Zuschüsse',
      'Kapitalerträge',
      'Sonstiges',
      'Rente',
      'Wohnen',
      'Energie',
      'Mobilität',
      'Lebensmittel',
      'Versicherungen',
      'Kommunikation & Medien',
      'Freizeit & Urlaub',
      'Gesundheit & Pflege',
      'Kinder',
      'Sparen & Vorsorge',
      'Umbuchung',
    ]);
    expect(find.text('Automatisch: keine'), findsOneWidget);
    expect(find.text('Zum Übernehmen fehlt noch die Kategorie.'), findsOneWidget);

    await _waehle<String>(tester, 'Kategorie', 'Sonstiges');
    expect(_band(tester), isNull);
    await _tippe(tester, find.text('Abbrechen'));

    // Das Dashboard zählt die Zeile zu den Buchungen ohne Kategorie.
    await _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Dashboard')),
    );
    expect(find.text('Kontoimport: Buchungen ohne Kategorie'), findsOneWidget);
    expect(find.text('2 Buchungen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('alte Handwahlen an Eingängen', (tester) async {
    const ohneZiel = 'Musterbank Rückzahlung';
    const haushaltsbuch = 'Musterbank Gebührenerstattung';
    const zahlungen = 'Musterbank Autokredit Gutschrift';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.importzeilen).insert(_neueZeile(ohneZiel, 120, kategorie: 'Kreditraten'));
      await db.into(db.importzeilen).insert(
            _neueZeile(haushaltsbuch, 12.5, kategorie: 'Kreditraten', ziel: 'Haushaltsbuch'),
          );
      await db.into(db.importzeilen).insert(
            _neueZeile(zahlungen, 50, kategorie: 'Kreditraten', ziel: 'Zahlungen'),
          );
    });
    final vorher = await tester.runAsync(() => db.select(db.importzeilen).get());
    await _oeffne(tester);

    for (final text in [ohneZiel, haushaltsbuch]) {
      expect(
        _zeile(tester, text),
        (
          kategorie: 'zuordnen',
          woher: 'Eingang, keine Kreditrate',
          ziel: 'Haushaltsbuch',
          zielUnten: null,
          status: 'Kategorie fehlt',
        ),
        reason: text,
      );
      await _oeffneZeile(tester, _import, text);
      expect(
        _band(tester),
        'Für diese Zeile ist „Kreditraten“ gewählt, aber dies ist ein Eingang. Er wird nicht als '
        'Kreditrate gebucht – wähle die Kategorie selbst.',
        reason: text,
      );
      expect(_wert<String>(tester, 'Kategorie'), 'Kreditraten', reason: text);
      expect(find.text('Zum Übernehmen fehlt noch die Kategorie.'), findsOneWidget, reason: text);
      await _tippe(tester, find.text('Abbrechen'));
    }

    // Mit dem Ziel „Zahlungen“ bleibt es eine Zahlung auf den Kredit im Text.
    expect(
      _zeile(tester, zahlungen),
      (
        kategorie: 'Kreditraten',
        woher: 'von Hand gewählt',
        ziel: 'Kredit „Autokredit“',
        zielUnten: 'vorgeschlagen',
        status: 'neu',
      ),
    );
    await _oeffneZeile(tester, _import, zahlungen);
    expect(_band(tester), isNull);
    expect(
      find.text('Ein Eingang als Zahlung senkt bei einem Kredit die Restschuld'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Das Öffnen ändert an den Zeilen nichts.
    expect(await tester.runAsync(() => db.select(db.importzeilen).get()), vorher);
    await beendeApp(tester);
  });

  testWidgets('eine Erstattung und eine Umbuchung gelten als bereits erfasst', (tester) async {
    const erstattung = 'Reisebüro Sonnenschein Gutschrift';
    const umbuchung = 'Übertrag Tagesgeld';
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 21),
            beschreibung: 'Rückerstattung Reisebüro',
            kategorie: 'Freizeit & Urlaub',
            typ: buchungstypErstattung,
            betrag: 59.95,
          ));
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 28),
            beschreibung: 'Übertrag aufs Tagesgeld',
            kategorie: buchungskategorieUmbuchung,
            typ: buchungstypUmbuchungAbgang,
            betrag: 500,
          ));
      await db
          .into(db.importzeilen)
          .insert(_neueZeile(erstattung, 59.95, tag: DateTime.utc(2026, 11, 21)));
      await db
          .into(db.importzeilen)
          .insert(_neueZeile(umbuchung, -500, tag: DateTime.utc(2026, 11, 28)));
    });
    await _oeffne(tester);

    expect(_zeile(tester, erstattung).status, 'bereits erfasst');
    expect(_zeile(tester, umbuchung).status, 'bereits erfasst');

    await _oeffneZeile(tester, _import, erstattung);
    expect(
      _zwillinge(tester),
      [('Haushaltsbuch', 'Rückerstattung Reisebüro', 'Freizeit & Urlaub\nErstattung')],
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Bei einer Umbuchung steht nur der Typ.
    await _oeffneZeile(tester, _import, umbuchung);
    expect(
      _zwillinge(tester),
      [('Haushaltsbuch', 'Übertrag aufs Tagesgeld', 'Umbuchung (Abgang)')],
    );
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('bei einer langen Kategorie bleibt der Typ des erfassten Eintrags lesbar',
      (tester) async {
    const text = 'Gutschrift Kundenservice Mobilfunk';
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 28),
            beschreibung: 'Gutschrift Mobilfunkvertrag',
            kategorie: 'Kommunikation & Medien',
            typ: buchungstypErstattung,
            betrag: 63.4,
          ));
      await db
          .into(db.importzeilen)
          .insert(_neueZeile(text, 63.4, tag: DateTime.utc(2026, 11, 28)));
    });
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, text);
    expect(
      _zwillinge(tester),
      [('Haushaltsbuch', 'Gutschrift Mobilfunkvertrag', 'Kommunikation & Medien\nErstattung')],
    );
    final typ = find.descendant(
      of: find.widgetWithText(Datentabelle, 'Erfasst in'),
      matching: find.text('Erstattung'),
    );
    expect(tester.renderObject<RenderParagraph>(typ).didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('eine vorhandene Kategorie „Umbuchung“ am Stichwort wird Umbuchung', (tester) async {
    const text = 'Übertrag Tagesgeld';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
            liste: Listen.kategorienAusgaben,
            wert: buchungskategorieUmbuchung,
            position: 99,
          ));
      await db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 23,
            stichwort: 'Tagesgeld',
            kategorie: buchungskategorieUmbuchung,
            ziel: const Value('Zahlungen'),
          ));
      await db.into(db.importzeilen).insert(_neueZeile(text, -500));
    });
    await _oeffne(tester);

    expect(
      _zeile(tester, text),
      (
        kategorie: 'Umbuchung',
        woher: 'Stichwort „Tagesgeld“',
        ziel: 'Haushaltsbuch',
        zielUnten: 'Umbuchung (Abgang)',
        status: 'neu',
      ),
    );
    expect(_kennzahlen(tester).first, (
      'Neue Buchungen',
      '11',
      '9 ins Haushaltsbuch · 2 zu den Zahlungen',
    ));

    await _oeffneZeile(tester, _import, text);
    final eintraege = _kategorieeintraege(tester);
    expect(eintraege.where((k) => k == 'Umbuchung'), hasLength(1));
    expect(eintraege.last, 'Umbuchung');
    expect(_waehlbar<Importziel?>(tester, 'Ziel'), isFalse);
    expect(find.text('Umbuchungen gehen ins Haushaltsbuch'), findsOneWidget);
    expect(find.text('Zuordnung'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    await _tippe(tester, find.text('11 übernehmen'));
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!;
    final neu = buchungen.singleWhere((b) => b.beschreibung == text);
    expect(
      (neu.kategorie, neu.typ, neu.betrag),
      (buchungskategorieUmbuchung, buchungstypUmbuchungAbgang, 500.0),
    );
    await beendeApp(tester);
  });

  testWidgets('Umbuchung von Hand', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    expect(find.text('Zuordnung'), findsOneWidget);

    // „Umbuchung“ sperrt das Ziel auf „Haushaltsbuch“.
    await _waehle<String>(tester, 'Kategorie', 'Umbuchung');
    expect(_wert<Importziel?>(tester, 'Ziel'), Importziel.haushaltsbuch);
    expect(_waehlbar<Importziel?>(tester, 'Ziel'), isFalse);
    expect(find.text('Zuordnung'), findsNothing);

    // Zurück auf eine andere Kategorie: Das Ziel ist wieder automatisch.
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    expect(_wert<Importziel?>(tester, 'Ziel'), isNull);
    expect(find.text('Automatisch: Haushaltsbuch'), findsOneWidget);
    expect(_waehlbar<Importziel?>(tester, 'Ziel'), isTrue);

    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Zeitschriften-Abo');
    await _waehle<String>(tester, 'Kategorie', 'Umbuchung');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);

    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final edeka = zeilen.singleWhere((z) => z.verwendungszweck == 'EDEKA Center');
    expect(
      (edeka.kategorieManuell, edeka.zielManuell, edeka.zahlungsart, edeka.zuordnung),
      (buchungskategorieUmbuchung, '', '', ''),
    );
    expect(_zeile(tester, 'EDEKA Center').zielUnten, 'Umbuchung (Abgang)');
    await beendeApp(tester);
  });

  testWidgets('automatischer Eintrag folgt dem gewählten Ziel', (tester) async {
    const guthaben = 'Stadtwerke Musterstadt Guthaben';
    const rueckbuchung = 'Musterbank Rate Autokredit Rueckbuchung';
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.importzeilen).insert(_neueZeile(guthaben, 84.2));
      await db.into(db.importzeilen).insert(_neueZeile(rueckbuchung, 59.95));
    });
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, guthaben);
    expect(find.text('Automatisch: Sonstiges'), findsOneWidget);
    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    expect(find.text('Automatisch: Energie'), findsOneWidget);
    expect(find.text('Automatisch: Sonstiges'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    await _oeffneZeile(tester, _import, rueckbuchung);
    expect(find.text('Automatisch: keine'), findsOneWidget);
    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    expect(find.text('Automatisch: Kreditraten'), findsOneWidget);
    expect(find.text('Automatisch: keine'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('der gemerkte Vertrag am Stichwort', (tester) async {
    const text = 'Stadtwerke Musterstadt Abschlag';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _stichwortAuf(db, 'Strom');
      await db.into(db.importzeilen).insert(_neueZeile(text, -84.2));
    });
    await _oeffne(tester);

    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'vom Stichwort');
    await _oeffneZeile(tester, _import, text);
    expect(find.text('gemerkt am Stichwort „Stadtwerke“'), findsOneWidget);
    expect(_band(tester), isNull);
    await _tippe(tester, find.text('Abbrechen'));

    // Der gemerkte Vertrag endete vor der Buchung, kein anderer passt.
    await _strom(tester, db, endetAm: DateTime.utc(2026, 10, 31));
    expect(_zeile(tester, text).ziel, 'Zahlungen');
    expect(_zeile(tester, text).zielUnten, 'Vertrag oder Kredit wählen');
    expect(_zeile(tester, text).status, 'Zuordnung fehlt');
    await _oeffneZeile(tester, _import, text);
    expect(
      _band(tester),
      'Das Stichwort „Stadtwerke“ zeigt auf den beendeten Vertrag „Strom“ – wähle den Vertrag '
      'oder Kredit selbst.',
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Ein anderer Vertrag desselben Anbieters wird vorgeschlagen.
    await tester.runAsync(
      () => db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Ökostrom',
            anbieter: const Value('Stadtwerke Musterstadt'),
            kategorie: 'Energie',
            betrag: 84.2,
            intervall: 'monatlich',
          )),
    );
    await tester.pumpAndSettle();
    expect(_zeile(tester, text).ziel, 'Vertrag „Ökostrom“');
    expect(_zeile(tester, text).zielUnten, 'Stichwort-Vertrag beendet');
    expect(
      tester.widget<Text>(find.text('Stichwort-Vertrag beendet').last).style?.color,
      AppFarben.statusWarnung,
    );
    await _oeffneZeile(tester, _import, text);
    expect(
      _band(tester),
      'Das Stichwort „Stadtwerke“ zeigt auf den beendeten Vertrag „Strom“ – die App schlägt '
      'selbst einen Vertrag vor.',
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Das Stichwort zeigt auf einen Vertrag, den es nicht gibt.
    await tester.runAsync(() => _stichwortAuf(db, 'Gibtsnicht'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => (db.delete(db.vertraege)..where((v) => v.name.equals('Ökostrom'))).go(),
    );
    await _strom(tester, db, endetAm: null);
    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'Stichwort zeigt ins Leere');
    await _oeffneZeile(tester, _import, text);
    expect(
      _band(tester),
      'Das Stichwort „Stadtwerke“ zeigt auf „Gibtsnicht“, den es nicht mehr gibt – die App '
      'schlägt selbst einen Vertrag vor. „Daten prüfen“ räumt das auf.',
    );
    await _tippe(tester, find.text('Abbrechen'));

    await _strom(tester, db, endetAm: DateTime.utc(2026, 10, 31));
    expect(_zeile(tester, text).ziel, 'Zahlungen');
    expect(_zeile(tester, text).zielUnten, 'Vertrag oder Kredit wählen');
    await _oeffneZeile(tester, _import, text);
    expect(
      _band(tester),
      'Das Stichwort „Stadtwerke“ zeigt auf „Gibtsnicht“, den es nicht mehr gibt – wähle den '
      'Vertrag oder Kredit selbst. „Daten prüfen“ räumt das auf.',
    );
    await _tippe(tester, find.text('Abbrechen'));

    // Die Wahl des Vorschlags weicht vom Stichwort ab und wird festgehalten.
    await tester.runAsync(() => _stichwortAuf(db, 'Hausratversicherung'));
    await _strom(tester, db, endetAm: null);
    expect(_zeile(tester, text).ziel, 'Vertrag „Hausratversicherung“');
    expect(_zeile(tester, text).zielUnten, 'vom Stichwort');
    await _oeffneZeile(tester, _import, text);
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Strom');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final zeile = zeilen.singleWhere((z) => z.verwendungszweck == text);
    expect((zeile.zahlungsart, zeile.zuordnung), (zahlungsartVertrag, 'Strom'));
    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'von Hand gewählt');
    await beendeApp(tester);
  });

  testWidgets('Handwahl gleich dem Stichwort', (tester) async {
    const text = 'Stadtwerke Musterstadt Abschlag Strom';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _stichwortAuf(db, 'Strom');
      final n = await (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(text)))
          .write(const ImportzeilenCompanion(
        zahlungsart: Value(zahlungsartVertrag),
        zuordnung: Value('Strom'),
      ));
      expect(n, 1);
    });
    await _oeffne(tester);

    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'von Hand gewählt');
    await _oeffneZeile(tester, _import, text);
    expect(find.text('von Hand gewählt'), findsWidgets);
    expect(
      find.descendant(
        of: find.widgetWithText(DropdownButtonFormField<Zahlungszuordnung>, 'Zuordnung'),
        matching: find.text('von Hand gewählt'),
      ),
      findsOneWidget,
    );
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);

    // Dieselbe Wahl wie am Stichwort braucht keine Handwahl.
    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final zeile = zeilen.singleWhere((z) => z.verwendungszweck == text);
    expect((zeile.zahlungsart, zeile.zuordnung), ('', ''));
    expect(_zeile(tester, text).zielUnten, 'vom Stichwort');
    await beendeApp(tester);
  });

  testWidgets('zurück von „Umbuchung“ gilt wieder die Zuordnung von vorher', (tester) async {
    const text = 'Stadtwerke Musterstadt Abschlag Strom';
    const strom = (zahlungsart: zahlungsartVertrag, name: 'Strom');
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _stichwortAuf(db, 'Strom');
    });
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, text);
    expect(_wert<Zahlungszuordnung>(tester, 'Zuordnung'), strom);
    expect(find.text('gemerkt am Stichwort „Stadtwerke“'), findsOneWidget);

    await _waehle<String>(tester, 'Kategorie', 'Umbuchung');
    expect(find.text('Zuordnung'), findsNothing);
    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Energie');
    expect(_wert<Zahlungszuordnung>(tester, 'Zuordnung'), strom);
    expect(find.text('gemerkt am Stichwort „Stadtwerke“'), findsOneWidget);
    expect(find.text('Zum Übernehmen fehlt noch der Vertrag oder Kredit.'), findsNothing);

    // Gleich der automatischen Zuordnung: Die Zeile folgt weiter dem Stichwort.
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final zeile = zeilen.singleWhere((z) => z.verwendungszweck == text);
    expect((zeile.zahlungsart, zeile.zuordnung), ('', ''));
    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'vom Stichwort');
    await beendeApp(tester);
  });

  testWidgets('eine Handwahl übersteht den Abstecher über „Umbuchung“', (tester) async {
    const text = 'Stadtwerke Musterstadt Abschlag Strom';
    const hausrat = (zahlungsart: zahlungsartVertrag, name: 'Hausratversicherung');
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      final n = await (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(text)))
          .write(const ImportzeilenCompanion(
        zahlungsart: Value(zahlungsartVertrag),
        zuordnung: Value('Hausratversicherung'),
      ));
      expect(n, 1);
    });
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, text);
    expect(_wert<Zahlungszuordnung>(tester, 'Zuordnung'), hausrat);
    final hilfe = find.descendant(
      of: find.widgetWithText(DropdownButtonFormField<Zahlungszuordnung>, 'Zuordnung'),
      matching: find.text('von Hand gewählt'),
    );
    expect(hilfe, findsOneWidget);

    // Auch zweimal „Umbuchung“ hintereinander vergisst die Wahl nicht.
    await _waehle<String>(tester, 'Kategorie', 'Umbuchung');
    await _waehle<String>(tester, 'Kategorie', 'Umbuchung');
    await _waehle<String>(tester, 'Kategorie', 'Energie');
    expect(_wert<Zahlungszuordnung>(tester, 'Zuordnung'), hausrat);
    expect(hilfe, findsOneWidget);
    expect(find.text('Zum Übernehmen fehlt noch der Vertrag oder Kredit.'), findsNothing);

    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final zeile = zeilen.singleWhere((z) => z.verwendungszweck == text);
    expect(
      (zeile.kategorieManuell, zeile.zahlungsart, zeile.zuordnung),
      ('Energie', zahlungsartVertrag, 'Hausratversicherung'),
    );
    expect(_zeile(tester, text).ziel, 'Vertrag „Hausratversicherung“');
    expect(_zeile(tester, text).zielUnten, 'von Hand gewählt');
    await beendeApp(tester);
  });

  testWidgets('eine als „Umbuchung“ gespeicherte Zeile bekommt die automatische Zuordnung zurück',
      (tester) async {
    const text = 'Stadtwerke Musterstadt Abschlag Strom';
    const strom = (zahlungsart: zahlungsartVertrag, name: 'Strom');
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await _stichwortAuf(db, 'Strom');
      final n = await (db.update(db.importzeilen)..where((z) => z.verwendungszweck.equals(text)))
          .write(const ImportzeilenCompanion(kategorieManuell: Value('Umbuchung')));
      expect(n, 1);
    });
    await _oeffne(tester);

    await _oeffneZeile(tester, _import, text);
    expect(_wert<String>(tester, 'Kategorie'), 'Umbuchung');
    expect(find.text('Zuordnung'), findsNothing);

    // Der Dialog nennt dieselbe Zuordnung, die nach dem Speichern die Liste zeigt.
    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Energie');
    expect(_wert<Zahlungszuordnung>(tester, 'Zuordnung'), strom);
    expect(find.text('gemerkt am Stichwort „Stadtwerke“'), findsOneWidget);
    expect(find.text('Zum Übernehmen fehlt noch der Vertrag oder Kredit.'), findsNothing);

    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final zeile = zeilen.singleWhere((z) => z.verwendungszweck == text);
    expect((zeile.kategorieManuell, zeile.zahlungsart, zeile.zuordnung), ('', '', ''));
    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'vom Stichwort');
    await beendeApp(tester);
  });

  testWidgets('„Als Stichwort merken“ bei einer Zahlung', (tester) async {
    const pfand = 'REWE Markt Pfand';
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.importzeilen).insert(_neueZeile(pfand, 3.25));
    });
    await _oeffne(tester);

    // Auf einen Vertrag: Das Stichwort merkt sich den Vertrag.
    await _oeffneZeile(tester, _import, 'Stadtwerke Musterstadt Abschlag Strom');
    expect(
      find.text('optional – künftige Abbuchungen mit diesem Text gehen auf „Strom“'),
      findsOneWidget,
    );
    await tester.enterText(_feld('Als Stichwort merken'), 'Abschlag');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(
      await _gemerkt(tester, db, 'Abschlag'),
      ('Energie', 'Zahlungen', zahlungsartVertrag, 'Strom'),
    );

    // Eine Sondertilgung merkt nur Kategorie und Ziel.
    await _oeffneZeile(tester, _import, 'Musterbank Rate Autokredit');
    await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Kredit: Autokredit (Sondertilgung)');
    expect(
      find.text('optional – merkt Kategorie und Ziel; eine Sondertilgung wählst du jedes Mal '
          'selbst'),
      findsOneWidget,
    );
    await tester.enterText(_feld('Als Stichwort merken'), 'Musterbank');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(
      await _gemerkt(tester, db, 'Musterbank'),
      ('Kreditraten', 'Zahlungen', null, null),
    );

    // Eine Erstattung: Ausgaben-Kategorie, Ziel „Haushaltsbuch“.
    await _oeffneZeile(tester, _import, pfand);
    expect(
      find.text('optional – künftige Buchungen mit diesem Text, auch Abbuchungen, bekommen '
          '„Lebensmittel“'),
      findsOneWidget,
    );

    // Ein Eingang als Zahlung und eine Umbuchung haben den üblichen Hilfetext.
    const ueblich = 'optional – künftige Importe mit diesem Text werden genauso zugeordnet';
    await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
    expect(find.text(ueblich), findsOneWidget);
    await _waehle<String>(tester, 'Kategorie', 'Umbuchung');
    expect(find.text(ueblich), findsOneWidget);
    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Lebensmittel');
    await _waehle<Importziel?>(tester, 'Ziel', 'Automatisch: Haushaltsbuch');
    await tester.enterText(_feld('Als Stichwort merken'), 'Pfand');
    await _speichere(tester);
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(
      await _gemerkt(tester, db, 'Pfand'),
      ('Lebensmittel', 'Haushaltsbuch', null, null),
    );
    await beendeApp(tester);
  });

  testWidgets('Speicherfehler im Importdialog', (tester) async {
    final db = await starteApp(tester, vorbereiten: _mitErfassten);
    final buchungenVorher = await _anzahl(tester, () => db.select(db.buchungen).get());
    await _oeffne(tester);

    // Die Zeile lässt sich nicht ändern.
    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _waehle<String>(tester, 'Kategorie', 'Kinder');
    await _sperre(tester, db, 'BEFORE UPDATE ON importzeilen');
    await _speichere(tester);
    expect(
      find.textContaining('Die Angaben zur Buchung konnten nicht gespeichert werden. ('),
      findsOneWidget,
    );
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(_frei(tester, 'Speichern'), isTrue);
    expect(_frei(tester, 'Entfernen'), isTrue);
    await _entsperre(tester, db);

    // Die Zeile ist gespeichert, nur das Stichwort fehlt.
    await _sperre(tester, db, 'BEFORE INSERT ON stichworte');
    await tester.enterText(_feld('Als Stichwort merken'), 'EDEKA');
    await _speichere(tester);
    expect(
      find.textContaining('Die Angaben sind gespeichert, das Stichwort „EDEKA“ konnte aber nicht '
          'angelegt werden. ('),
      findsOneWidget,
    );
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(_frei(tester, 'Speichern'), isTrue);
    final zeilen = (await tester.runAsync(() => db.select(db.importzeilen).get()))!;
    final edeka = zeilen.singleWhere((z) => z.verwendungszweck == 'EDEKA Center');
    expect(edeka.kategorieManuell, 'Kinder');
    expect(await _anzahl(tester, () => db.select(db.stichworte).get()), 22);
    await _entsperre(tester, db);
    await _tippe(tester, find.text('Abbrechen'));

    // Entfernen scheitert.
    await _oeffneZeile(tester, _import, 'EDEKA Center');
    await _sperre(tester, db, 'BEFORE DELETE ON importzeilen');
    await _tippe(tester, find.text('Entfernen'));
    expect(
      find.textContaining('Die Buchung konnte nicht aus der Importliste entfernt werden. ('),
      findsOneWidget,
    );
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(_frei(tester, 'Entfernen'), isTrue);
    await _entsperre(tester, db);
    await _tippe(tester, find.text('Abbrechen'));
    expect(_zusammenfassung(tester, _import), startsWith('11 Buchungen'));

    // „Trotzdem übernehmen“ scheitert und bucht nichts.
    await _oeffneZeile(tester, _import, 'REWE SAGT DANKE 4711');
    await _sperre(tester, db, 'BEFORE INSERT ON buchungen');
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(
      find.textContaining(
        'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. (',
      ),
      findsOneWidget,
    );
    expect(find.text('Importierte Buchung'), findsOneWidget);
    expect(_frei(tester, 'Trotzdem übernehmen'), isTrue);
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher);
    await _entsperre(tester, db);

    // Gebucht ist, nur das Stichwort scheitert: Der Dialog geht zu, die Ansicht sagt es.
    await _sperre(tester, db, 'BEFORE INSERT ON stichworte');
    await tester.enterText(_feld('Als Stichwort merken'), 'SAGT DANKE');
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.text('Importierte Buchung'), findsNothing);
    expect(
      find.text('1 Buchung ins Haushaltsbuch übernommen – das Stichwort „SAGT DANKE“ konnte '
          'nicht angelegt werden.'),
      findsOneWidget,
    );
    expect(await _anzahl(tester, () => db.select(db.buchungen).get()), buchungenVorher + 1);
    await _entsperre(tester, db);
    await beendeApp(tester);
  });

  testWidgets('schmale Fenster', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);
    expect(_hinweis(tester).zusatz, isNotNull);

    for (final (breite, mitZusatz) in [(560.0, false), (940.0, false), (960.0, true)]) {
      tester.view.physicalSize = Size(breite, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$breite');
      expect(_hinweis(tester).zusatz != null, mitZusatz, reason: '$breite');
      // Die Kennzahlkarten stehen nebeneinander.
      final karten = find.byType(KpiKarte);
      expect(
        tester.getTopLeft(karten.at(0)).dy,
        tester.getTopLeft(karten.at(2)).dy,
        reason: '$breite',
      );
    }

    // Auch ohne Importzeilen passt alles hinein.
    tester.view.physicalSize = const Size(560, 900);
    await tester.runAsync(() => db.delete(db.importzeilen).go());
    await tester.pumpAndSettle();
    expect(find.text('Noch nichts eingelesen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Stichwort-Dialog: Vertrag oder Kredit, Umbuchung, Fehler', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      // Eine Ausgaben-Kategorie „Umbuchung“ und ein Stichwort, das sie gespeichert hat.
      await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
            liste: Listen.kategorienAusgaben,
            wert: buchungskategorieUmbuchung,
            position: 99,
          ));
      await _neuesStichwort(db, 'Tagesgeld',
          kategorie: buchungskategorieUmbuchung, ziel: 'Haushaltsbuch');
      // Ein Wert, bei dem die App nicht weiß, ob ein Vertrag oder ein Kredit gemeint ist.
      await _neuesStichwort(db, 'Altvertrag', zuordnung: 'Strom');
    });
    await _oeffne(tester);

    // Ein Stichwort für Zahlungen kann sich einen Vertrag oder Kredit merken.
    await _oeffneZeile(tester, _stichworte, 'Stadtwerke');
    expect(
      find.text('Steht das Stichwort im Text einer Buchung, bekommt sie diese Kategorie. Das '
          'erste passende Stichwort zählt. Bei einem Eingang wird aus einer Kategorie, die nur '
          'in der Liste der Ausgaben steht, eine Erstattung.'),
      findsOneWidget,
    );
    expect(_vertragswert(tester), isNull);
    expect(
      find.text('Gilt nur für Abbuchungen, bei Verträgen bis zum Vertragsende'),
      findsOneWidget,
    );
    final eintraege = _vertragseintraege(tester);
    expect(eintraege.first, 'Automatisch: nach Name, Anbieter oder Vertragsnummer');
    expect(eintraege, containsAllInOrder(['Vertrag: Strom', 'Kredit: Autokredit']));
    final erste = eintraege.indexWhere((e) => e.startsWith('Kredit: '));
    expect(eintraege.skip(1).take(erste - 1), everyElement(startsWith('Vertrag: ')));
    expect(eintraege.skip(erste), everyElement(startsWith('Kredit: ')));
    expect(eintraege.where((e) => e.contains('Sondertilgung')), isEmpty);
    await _waehleVertrag(tester, 'Kredit: Autokredit');
    await _speichere(tester);
    expect(find.text('Stichwort bearbeiten'), findsNothing);
    expect(
      await _gemerkt(tester, db, 'Stadtwerke'),
      ('Energie', 'Zahlungen', zahlungsartKreditrate, 'Autokredit'),
    );

    // Mit dem Ziel „Haushaltsbuch“ fällt das Feld weg, und beide Spalten werden leer.
    await _oeffneZeile(tester, _stichworte, 'Stadtwerke');
    expect(_vertragswert(tester), (zahlungsart: zahlungsartKreditrate, name: 'Autokredit'));
    await _waehle<Importziel>(tester, 'Ziel', 'Haushaltsbuch');
    expect(find.text('Vertrag oder Kredit'), findsNothing);
    await _speichere(tester);
    expect(await _gemerkt(tester, db, 'Stadtwerke'), ('Energie', 'Haushaltsbuch', null, null));

    // „Umbuchung“ steht genau einmal und zuletzt und sperrt das Ziel.
    await _oeffneZeile(tester, _stichworte, 'Tagesgeld');
    final kategorien = _kategorieeintraege(tester);
    expect(kategorien.where((k) => k == buchungskategorieUmbuchung), hasLength(1));
    expect(kategorien.last, buchungskategorieUmbuchung);
    expect(kategorien.toSet(), hasLength(kategorien.length));
    expect(kategorien.where((k) => k == buchungskategorieKreditraten), hasLength(1));
    expect(
      kategorien.indexOf('Lebensmittel') < kategorien.indexOf(buchungskategorieKreditraten) &&
          kategorien.indexOf(buchungskategorieKreditraten) < kategorien.indexOf('Gehalt'),
      isTrue,
    );
    expect(_waehlbar<Importziel>(tester, 'Ziel'), isFalse);
    expect(find.text('Umbuchungen gehen ins Haushaltsbuch'), findsOneWidget);
    expect(
      find.text('Zwischen eigenen Konten; zählt weder als Einnahme noch als Ausgabe'),
      findsOneWidget,
    );
    expect(find.text('Vertrag oder Kredit'), findsNothing);

    // Eine andere Kategorie gibt das Ziel frei; es bleibt beim Haushaltsbuch.
    await _waehle<String>(tester, 'Kategorie', 'Energie');
    expect(_waehlbar<Importziel>(tester, 'Ziel'), isTrue);
    expect(_wert<Importziel>(tester, 'Ziel'), Importziel.haushaltsbuch);
    expect(find.text('Umbuchungen gehen ins Haushaltsbuch'), findsNothing);
    await _waehle<Importziel>(tester, 'Ziel', 'Zahlungen');
    expect(find.text('Vertrag oder Kredit'), findsOneWidget);
    await _waehleVertrag(tester, 'Vertrag: Strom');
    // Zurück zu „Umbuchung“: Ziel gesperrt auf „Haushaltsbuch“, kein Vertrag.
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    expect(_waehlbar<Importziel>(tester, 'Ziel'), isFalse);
    expect(_wert<Importziel>(tester, 'Ziel'), Importziel.haushaltsbuch);
    expect(find.text('Vertrag oder Kredit'), findsNothing);
    await _speichere(tester);
    expect(
      await _gemerkt(tester, db, 'Tagesgeld'),
      (buchungskategorieUmbuchung, 'Haushaltsbuch', null, null),
    );

    // Ein Wert ohne Art bleibt stehen und wirft nicht.
    await _oeffneZeile(tester, _stichworte, 'Altvertrag');
    expect(tester.takeException(), isNull);
    expect(_vertragswert(tester), (zahlungsart: null, name: 'Strom'));
    expect(_vertragseintraege(tester).last, 'Unbekannt: Strom');
    expect(
      find.text('Ob ein Vertrag oder ein Kredit gemeint ist, hat die App nicht gespeichert – '
          'wähle selbst.'),
      findsOneWidget,
    );
    await _speichere(tester);
    expect(await _gemerkt(tester, db, 'Altvertrag'), ('Energie', 'Zahlungen', null, 'Strom'));

    // Anlegen scheitert: Der Dialog bleibt offen und gibt die Knöpfe frei.
    await _tippe(tester, find.text('Neues Stichwort'));
    await tester.enterText(_feld('Stichwort'), 'Bäckerei');
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    await _sperre(tester, db, 'BEFORE INSERT ON stichworte');
    await _speichere(tester);
    expect(
      find.textContaining('Das Stichwort konnte nicht gespeichert werden. ('),
      findsOneWidget,
    );
    expect(find.text('Neues Stichwort'), findsNWidgets(2));
    expect(_frei(tester, 'Speichern'), isTrue);
    await _entsperre(tester, db);
    await _tippe(tester, find.text('Abbrechen'));

    // Ändern scheitert.
    await _oeffneZeile(tester, _stichworte, 'Stadtwerke');
    await _sperre(tester, db, 'BEFORE UPDATE ON stichworte');
    await _speichere(tester);
    expect(
      find.textContaining('Das Stichwort konnte nicht gespeichert werden. ('),
      findsOneWidget,
    );
    // Vom Fehler der Datenbank steht nur die erste Zeile da, nicht die Anweisung.
    expect(find.textContaining('gesperrt'), findsOneWidget);
    expect(find.textContaining('Causing statement'), findsNothing);
    expect(find.textContaining('parameters:'), findsNothing);
    expect(find.text('Stichwort bearbeiten'), findsOneWidget);
    expect(_frei(tester, 'Speichern'), isTrue);
    await _entsperre(tester, db);

    // Löschen scheitert nach der Rückfrage.
    await _sperre(tester, db, 'BEFORE DELETE ON stichworte');
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    expect(
      find.textContaining('Das Stichwort konnte nicht gelöscht werden. ('),
      findsOneWidget,
    );
    expect(find.textContaining('Das Stichwort konnte nicht gespeichert werden.'), findsNothing);
    expect(find.text('Stichwort bearbeiten'), findsOneWidget);
    expect(_frei(tester, 'Löschen'), isTrue);
    await _entsperre(tester, db);
    await _tippe(tester, find.text('Abbrechen'));
    expect(await _anzahl(tester, () => db.select(db.stichworte).get()), 24);
    await beendeApp(tester);
  });

  testWidgets('Stichwortliste zeigt den gemerkten Vertrag', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await (db.update(db.vertraege)..where((v) => v.name.equals('Streaming-Abo')))
          .write(VertraegeCompanion(endetAm: Value(DateTime.utc(2026, 11, 30))));
      await _merke(db, 'Stadtwerke', zahlungsartVertrag, 'Strom');
      await _merke(db, 'Rate ', zahlungsartKreditrate, 'Autokredit');
      await _merke(db, 'StreamFlix', zahlungsartVertrag, 'Streaming-Abo');
      await _merke(db, 'FitPoint', zahlungsartVertrag, 'Gibtsnicht');
      await _merke(db, 'Versicherung', null, 'Hausratversicherung');
      await _merke(db, 'Tilgung', zahlungsartVertrag, '');
    });
    await _oeffne(tester);

    final tabelle = tester.widget<Datentabelle>(find.widgetWithText(Datentabelle, _stichworte));
    expect(tabelle.zeilenhoehe, 56);
    final ziele = {for (final z in _tabelle(tester, _stichworte)) z[1].single: z[3]};
    expect(ziele['Gehalt'], ['Haushaltsbuch']);
    expect(ziele['Stadtwerke'], ['Zahlungen', 'Vertrag „Strom“']);
    expect(ziele['Rate '], ['Zahlungen', 'Kredit „Autokredit“']);
    expect(ziele['StreamFlix'], ['Zahlungen', 'beendet: Streaming-Abo']);
    expect(ziele['FitPoint'], ['Zahlungen', 'fehlt: Gibtsnicht']);
    // Ohne Art zeigt die Zuordnung ins Leere.
    expect(ziele['Versicherung'], ['Zahlungen', 'fehlt: Hausratversicherung']);
    expect(ziele['Tilgung'], ['Zahlungen', 'automatisch']);

    Color? farbe(String text) => tester
        .widget<Text>(find.descendant(
          of: find.widgetWithText(Datentabelle, _stichworte),
          matching: find.text(text),
        ))
        .style
        ?.color;
    expect(farbe('beendet: Streaming-Abo'), AppFarben.statusWarnung);
    expect(farbe('fehlt: Gibtsnicht'), AppFarben.statusWarnung);
    expect(farbe('Vertrag „Strom“'), AppFarben.textSekundaer);
    expect(farbe('automatisch'), AppFarben.textSekundaer);
    await beendeApp(tester);
  });

  testWidgets('Stichwort zeigt beendet am Stichtag, gilt am Buchungstag', (tester) async {
    const text = 'Stadtwerke Musterstadt Abschlag';
    final db = await starteApp(
      tester,
      uhr: () => DateTime(2026, 12, 15, 8),
      vorbereiten: (db) async {
        await ladeMappe(db);
        await _stichwortAuf(db, 'Strom');
        await (db.update(db.vertraege)..where((v) => v.name.equals('Strom')))
            .write(VertraegeCompanion(endetAm: Value(DateTime.utc(2026, 12, 10))));
        await db.into(db.importzeilen).insert(
              _neueZeile(text, -84.2, tag: DateTime.utc(2026, 12, 3)),
            );
      },
    );
    await _oeffne(tester);

    // Am Buchungstag lief der Vertrag noch.
    expect(_zeile(tester, text).ziel, 'Vertrag „Strom“');
    expect(_zeile(tester, text).zielUnten, 'vom Stichwort');
    // Am Stichtag ist er beendet.
    final ziele = {for (final z in _tabelle(tester, _stichworte)) z[1].single: z[3]};
    expect(ziele['Stadtwerke'], ['Zahlungen', 'beendet: Strom']);

    await _oeffneZeile(tester, _stichworte, 'Stadtwerke');
    expect(_vertragswert(tester), (zahlungsart: zahlungsartVertrag, name: 'Strom'));
    final eintraege = _vertragseintraege(tester);
    expect(eintraege, contains('Vertrag: Strom (beendet)'));
    expect(eintraege, isNot(contains('Vertrag: Strom')));
    expect(
      find.text('Vertrag endete am 10.12.2026 – die App schlägt selbst vor'),
      findsOneWidget,
    );
    await _speichere(tester);
    expect(await _gemerkt(tester, db, 'Stadtwerke'),
        ('Energie', 'Zahlungen', zahlungsartVertrag, 'Strom'));
    await beendeApp(tester);
  });
}
