import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenkontofeld.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertraege_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragslage_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragstexte.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;

const _sparen = 'Sparen & Vorsorge';

/// Baut die Lage eines Falls auf: Konten, Stichwörter, Verträge und schon
/// gebuchte Umsätze. Das erste Konto ist das, das jede neue Datenbank
/// mitbringt; es bekommt nur Name, Art und Anfangsstand.
class _Lage {
  final konten = <String, int>{};
  final _schritte = <Future<void> Function(AppDatenbank db)>[];
  var _stichworte = 0;

  int operator [](String konto) => konten[konto]!;

  /// Ein Konto mit Anfangsstand [stand] am [am].
  void konto(String name, String art, double stand, DateTime am) {
    final erstes = konten.isEmpty;
    konten[name] = konten.length + 1;
    _schritte.add((db) async {
      final werte = KontenCompanion(
        name: Value(name),
        art: Value(art),
        anfangsstand: Value(stand),
        anfangsstandAm: Value(am),
        position: Value(konten[name]!),
      );
      if (erstes) {
        await (db.update(db.konten)..where((k) => k.id.equals(1))).write(werte);
      } else {
        await db.into(db.konten).insert(werte);
      }
    });
  }

  /// Ein Stichwort am Ende der Liste; mit [vertrag] zu den Zahlungen.
  void stichwort(String wort, String kategorie, {String? gegenkonto, String? vertrag}) {
    final position = ++_stichworte;
    _schritte.add((db) => db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: position,
          stichwort: wort,
          kategorie: kategorie,
          ziel: Value(vertrag == null ? 'Haushaltsbuch' : 'Zahlungen'),
          zahlungsart: Value(vertrag == null ? null : zahlungsartVertrag),
          zuordnung: Value(vertrag),
          gegenkontoId: Value(gegenkonto == null ? null : konten[gegenkonto]),
        )));
  }

  /// Ein Vertrag ohne Zielkonto.
  void vertrag(String name, String kategorie, double betrag) {
    _schritte.add((db) => db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: name,
          kategorie: kategorie,
          betrag: betrag,
          intervall: 'monatlich',
        )));
  }

  /// Eine schon gebuchte Bewegung auf [konto].
  void buchung(String konto, DateTime datum, String text, String typ, String kategorie,
      double betrag, {String? gegenkonto}) {
    _schritte.add((db) => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: text,
          kategorie: kategorie,
          typ: typ,
          betrag: betrag,
          kontoId: Value(konten[konto]),
          gegenkontoId: Value(gegenkonto == null ? null : konten[gegenkonto]),
        )));
  }

  Future<void> anlegen(AppDatenbank db) async {
    await db.delete(db.stichworte).go();
    for (final s in _schritte) {
      await s(db);
    }
  }
}

final _sicherung = Sicherung(
    pfad: 'sicherung.sqlite', art: Dateiart.sicherung, zeitpunkt: testUhrzeit, groesse: 1);

/// Ein Sicherungslauf, der jede Sicherung gelingen lässt und zählt.
class _Lauf extends Sicherungslauf {
  var sicherungen = 0;

  @override
  Future<Sicherung?> jetzt() async {
    sicherungen++;
    return _sicherung;
  }
}

typedef _App = ({AppDatenbank db, ProviderContainer container, _Lage lage, _Lauf lauf});

/// Startet die App mit [lage] und öffnet den Kontoimport.
Future<_App> _start(WidgetTester tester, _Lage lage) async {
  final lauf = _Lauf();
  final db = await starteApp(tester,
      vorbereiten: lage.anlegen, ueberschreiben: [sicherungslaufProvider.overrideWith(() => lauf)]);
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
  final container = ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));
  return (db: db, container: container, lage: lage, lauf: lauf);
}

typedef _Umsatz = (DateTime tag, String text, double betrag);

/// Liest einen Auszug von [konto] über `dateiEinlesen` ein; der Zeitraum der
/// Datei reicht vom ersten Tag des ersten bis zum letzten Tag des letzten
/// Monats der Umsätze.
Future<void> _lies(WidgetTester tester, _App app, String konto, List<_Umsatz> umsaetze) async {
  final tage = [for (final u in umsaetze) u.$1]..sort();
  final von = _tag(tage.first.year, tage.first.month);
  final bis = _tag(tage.last.year, tage.last.month + 1, 0);
  await tester.runAsync(() => KontoimportRepository(app.db).dateiEinlesen(
        kontoId: app.lage[konto],
        lauf: ImportlaeufeCompanion.insert(
          kontoId: app.lage[konto],
          dateiname: Value('$konto.csv'),
          eingelesenAm: testStichtag,
          von: von,
          bis: bis,
          gelesen: Value(umsaetze.length),
          neu: Value(umsaetze.length),
        ),
        zeilen: [
          for (final (tag, text, betrag) in umsaetze)
            Umsatz(buchungstag: tag, text: text, betrag: betrag),
        ],
        wiederAufgenommen: const [],
      ));
  await tester.pumpAndSettle();
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _imDialog(Finder f) => find.descendant(of: find.byType(ImportbuchungDialog), matching: f);

Finder _imSammeldialog(Finder f) =>
    find.descendant(of: find.byType(UebertraegeDialog), matching: f);

/// Öffnet den Zeilendialog der offenen Zeile mit [text].
Future<void> _oeffne(WidgetTester tester, String text) async {
  await _tippe(
      tester, find.descendant(of: find.byType(Datentabelle), matching: find.text(text)).first);
  expect(find.byType(ImportbuchungDialog), findsOneWidget);
}

/// Wählt [wert] im Auswahlfeld [bezeichnung] des Zeilendialogs.
Future<void> _waehle<T>(WidgetTester tester, String bezeichnung, String wert) async {
  await _tippe(tester, _imDialog(find.widgetWithText(DropdownButtonFormField<T>, bezeichnung)));
  await _tippe(tester, find.text(wert).last);
}

Future<void> _ziel(WidgetTester tester, Uebertragsziel ziel) =>
    _tippe(tester, _imDialog(find.text(zieltext[ziel]!)));

Future<void> _speichere(WidgetTester tester) async {
  await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Speichern')));
  expect(find.byType(ImportbuchungDialog), findsNothing);
}

Future<void> _uebernimm(WidgetTester tester) async {
  await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
  expect(find.byType(ImportbuchungDialog), findsNothing);
}

/// Drückt „N übernehmen“ über der Importliste.
Future<void> _alleUebernehmen(WidgetTester tester, int anzahl) =>
    _tippe(tester, find.text('$anzahl übernehmen'));

/// Die Kästchen des offenen Dialogs als Titel und Haken.
Map<String, bool> _kaestchen(WidgetTester tester) => {
      for (final k in tester.widgetList<Kaestchenzeile>(find.byType(Kaestchenzeile)))
        k.titel: k.angehakt,
    };

/// Öffnet „Überträge prüfen“ über das Band der Importliste.
Future<void> _sammeldialog(WidgetTester tester) async {
  await _tippe(
      tester,
      find.descendant(
          of: find.byType(Hinweisband), matching: find.text(uebertraegePruefenTitel)));
  expect(find.byType(UebertraegeDialog), findsOneWidget);
}

({Uebertragslage lage, Map<int, Zuordnung> alle}) _stand(_App app) => (
      lage: app.container.read(uebertragslageProvider).requireValue,
      alle: app.container.read(einordnungProvider).requireValue,
    );

/// Die offenen Zeilen als (Text, id).
Future<Map<String, int>> _offen(WidgetTester tester, _App app) async => {
      for (final z in (await tester.runAsync(() => app.db.select(app.db.importzeilen).get()))!)
        z.verwendungszweck: z.id,
    };

/// Die Zahl der offenen Zeilen.
Future<int> _anzahlOffen(WidgetTester tester, _App app) async =>
    (await tester.runAsync(() => app.db.select(app.db.importzeilen).get()))!.length;

/// Der Name des Kontos [id] in den Erwartungen; ohne Konto null.
String? _name(_App app, int? id) =>
    id == null ? null : app.lage.konten.entries.firstWhere((e) => e.value == id).key;

/// Jede Buchung als (Konto, Tag, Text, Typ, Kategorie, Betrag, Gegenkonto,
/// vorher Typ, vorher Kategorie), nach Tag und Text.
Future<List<String>> _buchungen(WidgetTester tester, _App app) async {
  final alle = (await tester.runAsync(() => app.db.select(app.db.buchungen).get()))!
    ..sort((a, b) {
      final t = a.datum.compareTo(b.datum);
      return t != 0 ? t : a.beschreibung.compareTo(b.beschreibung);
    });
  return [
    for (final b in alle)
      [
        _name(app, b.kontoId),
        '${b.datum.day}.${b.datum.month}.',
        b.beschreibung,
        b.typ,
        b.kategorie,
        b.betrag,
        _name(app, b.gegenkontoId),
        if (b.vorherTyp != null || b.vorherKategorie != null) ...[b.vorherTyp, b.vorherKategorie],
      ].join(' | '),
  ];
}

/// Jedes Stichwort als (Text, Kategorie, Ziel, Gegenkonto, Merkmale) nach
/// Position.
Future<List<String>> _stichworte(WidgetTester tester, _App app) async {
  final alle = (await tester.runAsync(() => app.db.select(app.db.stichworte).get()))!
    ..sort((a, b) => a.position.compareTo(b.position));
  expect([for (final s in alle) s.position], [for (var i = 1; i <= alle.length; i++) i]);
  return [
    for (final s in alle)
      [
        s.stichwort,
        s.kategorie,
        if (s.ziel != 'Haushaltsbuch') ...[s.ziel, s.zuordnung],
        _name(app, s.gegenkontoId),
        if (s.nurText == true) 'ganzer Text',
        if (s.keinUebertrag == true) 'nie Übertrag',
      ].join(' | '),
  ];
}

/// Jeder Eintrag des Verlaufs als (Konto, Text, Status, Buchung oder Zahlung).
Future<List<String>> _verlauf(WidgetTester tester, _App app) async {
  final alle = (await tester.runAsync(() => app.db.select(app.db.importverlauf).get()))!
    ..sort((a, b) => a.id.compareTo(b.id));
  return [
    for (final v in alle)
      [
        _name(app, v.kontoId),
        v.verwendungszweck,
        v.status,
        if (v.buchungId != null) 'Buchung',
        if (v.zahlungId != null) 'Zahlung',
      ].join(' | '),
  ];
}

/// Der Stand jedes Kontos am Stichtag.
Map<String, double?> _staende(_App app) {
  final staende = app.container.read(kontostaendeProvider).requireValue;
  return {for (final e in app.lage.konten.entries) e.key: staende[e.value]!.standHeute};
}

/// Das gewählte Ziel im Abschnitt „Übertrag“ des Zeilendialogs.
Uebertragsziel? _gewaehlt(WidgetTester tester) =>
    tester.widget<RadioGroup<Uebertragsziel>>(_imDialog(find.byType(RadioGroup<Uebertragsziel>)))
        .groupValue;

/// Der Wert des Felds „Gegenkonto“ im Zeilendialog.
int? _feldwert(WidgetTester tester) =>
    tester.widget<Gegenkontofeld>(_imDialog(find.byType(Gegenkontofeld))).wert;

/// Die Texte der Hinweisbänder im Sammeldialog.
List<String> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(_imSammeldialog(find.byType(Hinweisband))))
        b.text,
    ];

/// Jeder Vertrag als (Name, Zielkonto).
Future<List<String>> _vertraege(WidgetTester tester, _App app) async => [
      for (final v in (await tester.runAsync(() => app.db.select(app.db.vertraege).get()))!)
        '${v.name} | ${_name(app, v.zielkontoId)}',
    ];

/// Jede Zahlung als (Konto, Tag, Vertrag, Betrag), nach Tag.
Future<List<String>> _zahlungen(WidgetTester tester, _App app) async {
  final alle = (await tester.runAsync(() => app.db.select(app.db.zahlungen).get()))!
    ..sort((a, b) => a.datum.compareTo(b.datum));
  return [
    for (final z in alle)
      '${_name(app, z.kontoId)} | ${z.datum.day}.${z.datum.month}. | ${z.zuordnung} | ${z.betrag}',
  ];
}

/// Prüft den Stand jedes Kontos am Stichtag auf den Cent.
void _pruefeStaende(_App app, Map<String, double> erwartet) {
  final staende = _staende(app);
  expect(staende.keys, erwartet.keys);
  for (final MapEntry(:key, :value) in erwartet.entries) {
    expect(staende[key], closeTo(value, 0.005), reason: key);
  }
}

/// Die offene Zeile mit [text].
Future<ImportZeile> _zeile(WidgetTester tester, _App app, String text) async =>
    (await tester.runAsync(() => app.db.select(app.db.importzeilen).get()))!
        .singleWhere((z) => z.verwendungszweck == text);

/// Der Knopf „Übernehmen“ des Zeilendialogs.
FilledButton _hauptknopf(WidgetTester tester) =>
    tester.widget<FilledButton>(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));

/// Die Sätze unter den Kästchen des offenen Dialogs, geschützte Leerzeichen
/// als einfache.
List<String> _saetze(WidgetTester tester) => [
      for (final k in tester.widgetList<Kaestchenzeile>(find.byType(Kaestchenzeile)))
        k.satz.replaceAll(RegExp('[\u00a0\u202f]'), ' '),
    ];

/// Wählt [ziel] am Eintrag der Zeile [zeileId] im Sammeldialog.
Future<void> _sammelziel(WidgetTester tester, int zeileId, Uebertragsziel ziel) async {
  await _tippe(
      tester,
      find.descendant(
          of: find.byKey(ValueKey(('uebertrag', zeileId))),
          matching: find.byType(DropdownButtonFormField<Uebertragsziel>)));
  await _tippe(tester, find.text(zieltext[ziel]!).last);
}

/// Die vorgewählte Wahl am Eintrag der Zeile [zeileId] im Sammeldialog.
Uebertragsziel? _sammelwahl(WidgetTester tester, int zeileId) => tester
    .widget<DropdownButtonFormField<Uebertragsziel>>(find.descendant(
        of: find.byKey(ValueKey(('uebertrag', zeileId))),
        matching: find.byType(DropdownButtonFormField<Uebertragsziel>)))
    .initialValue;

/// Die id der offenen Zeile mit [text] am [tag].
Future<int> _zeilenId(WidgetTester tester, _App app, String text, DateTime tag) async => [
      for (final z in (await tester.runAsync(() => app.db.select(app.db.importzeilen).get()))!)
        if (z.verwendungszweck == text && z.buchungstag == tag) z.id,
    ].single;

void main() {
  testWidgets('Sparrate mit Stichwort und Gegenkonto, Sparkonto zuerst: Umbuchung von Hand, '
      'das Stichwort des Eingangs ist vorgewählt', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..stichwort('Sparplan', _sparen, gegenkonto: 'Tagesgeld');
    final app = await _start(tester, lage);

    await _lies(
        tester, app, 'Tagesgeld', [(_tag(2026, 4, 4), 'Gutschrift Sparplan von Giro', 300)]);
    final gutschrift = (await _offen(tester, app))['Gutschrift Sparplan von Giro']!;
    expect(_stand(app).alle[gutschrift]!.status, Importstatus.kategorieFehlt);
    await _oeffne(tester, 'Gutschrift Sparplan von Giro');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
    expect(_kaestchen(tester),
        {'Neues Stichwort „Gutschrift Sparplan von Giro“: künftig Geld von „Giro“': true});
    await _speichere(tester);
    await _alleUebernehmen(tester, 1);

    // Die Abbuchung ist jetzt stimmig und kommt ohne Frage.
    await _lies(tester, app, 'Giro', [(_tag(2026, 4, 3), 'Dauerauftrag Sparplan', -300)]);
    final abbuchung = (await _offen(tester, app))['Dauerauftrag Sparplan']!;
    expect(_stand(app).alle[abbuchung]!.halt, Halt.keiner);
    expect(find.text(uebertraegeBand(1)), findsNothing);
    await _alleUebernehmen(tester, 1);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro | 3.4. | Dauerauftrag Sparplan | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
      'Tagesgeld | 4.4. | Gutschrift Sparplan von Giro | Umbuchung (Zugang) | Umbuchung | 300.0 '
          '| Giro',
    ]);
    expect(await _stichworte(tester, app), [
      'Gutschrift Sparplan von Giro | Umbuchung | Giro | ganzer Text',
      'Sparplan | Sparen & Vorsorge | Tagesgeld',
    ]);
    expect(await _verlauf(tester, app), [
      'Tagesgeld | Gutschrift Sparplan von Giro | übernommen | Buchung',
      'Giro | Dauerauftrag Sparplan | übernommen | Buchung',
    ]);
    expect(_staende(app), {'Giro': 1700, 'Tagesgeld': 5300});
    expect(app.lauf.sicherungen, 0);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Stichwort ohne Gegenkonto, Giro zuerst: ohne Vorwahl, Sparrate mit Kästchen',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..stichwort('Sparplan', _sparen);
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Giro', [(_tag(2026, 4, 3), 'Dauerauftrag Sparplan', -300)]);
    await _alleUebernehmen(tester, 1);
    await _lies(
        tester, app, 'Tagesgeld', [(_tag(2026, 4, 4), 'Gutschrift Sparplan von Giro', 300)]);
    expect(find.text(uebertraegeBand(1)), findsOneWidget);
    await _oeffne(tester, 'Gutschrift Sparplan von Giro');
    expect(_imDialog(find.text(hinweissatztext(Hinweissatz.nurBetragPasst))), findsOneWidget);
    expect(_gewaehlt(tester), isNull);
    await _ziel(tester, Uebertragsziel.sparrate);
    expect(_kaestchen(tester), {
      'Neues Stichwort „Dauerauftrag Sparplan“: künftig Sparen & Vorsorge, Sparrate auf '
          '„Tagesgeld“': true,
    });
    await _uebernimm(tester);
    expect(find.textContaining('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro | 3.4. | Dauerauftrag Sparplan | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
      'Tagesgeld | 4.4. | Gutschrift Sparplan von Giro | Umbuchung (Zugang) | Umbuchung | 300.0 '
          '| Giro',
    ]);
    expect(await _stichworte(tester, app), [
      'Dauerauftrag Sparplan | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Sparplan | Sparen & Vorsorge | null',
    ]);
    expect(await _verlauf(tester, app), [
      'Giro | Dauerauftrag Sparplan | übernommen | Buchung',
      'Tagesgeld | Gutschrift Sparplan von Giro | übernommen | Buchung',
    ]);
    expect(_staende(app), {'Giro': 1700, 'Tagesgeld': 5300});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  group('drei Monate Sparrate im Sammeldialog', () {
    _Lage dreiMonate() => _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..stichwort('Sparplan', _sparen);
    final giro = [
      for (final m in [4, 5, 6]) (_tag(2026, m, 3), 'Dauerauftrag Sparplan $m', -300.0),
    ];
    final tagesgeld = [
      for (final m in [4, 5, 6]) (_tag(2026, m, 4), 'Gutschrift Sparplan $m', 300.0),
    ];
    const kaestchen = 'Neues Stichwort „Dauerauftrag Sparplan 4“: künftig Sparen & Vorsorge, '
        'Sparrate auf „Tagesgeld“';
    final gebucht = [
      for (final m in [4, 5, 6]) ...[
        'Giro | 3.$m. | Dauerauftrag Sparplan $m | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
        'Tagesgeld | 4.$m. | Gutschrift Sparplan $m | Umbuchung (Zugang) | Umbuchung | 300.0 '
            '| Giro',
      ],
    ];
    const stichworte = [
      'Dauerauftrag Sparplan 4 | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Sparplan | Sparen & Vorsorge | null',
    ];

    testWidgets('beide Auszüge eingelesen und keine Zeile übernommen: ein Stichwort, zwei '
        'übersprungen; danach bucht „N übernehmen“ Mai und Juni', (tester) async {
      final app = await _start(tester, dreiMonate());
      await _lies(tester, app, 'Giro', giro);
      await _lies(tester, app, 'Tagesgeld', tagesgeld);
      expect(find.text(uebertraegeBand(6)), findsOneWidget);
      await _sammeldialog(tester);
      expect(_kaestchen(tester), {kaestchen: true});
      await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(_baender(tester), [uebersprungenText(2)]);
      expect(
          uebersprungenText(2),
          '2 Einträge wurden nicht übernommen, weil frühere Schritte sie verändert haben – '
          'prüfe sie und übernimm sie dann.');
      expect(_imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')), findsOneWidget);
      await _tippe(tester, _imSammeldialog(find.text(schliessenText)));
      expect(find.byType(UebertraegeDialog), findsNothing);
      expect(app.lauf.sicherungen, 1);

      // Mai und Juni sind stimmig und legen beim Übernehmen nichts mehr an.
      expect(find.text(uebertraegeBand(4)), findsNothing);
      await _alleUebernehmen(tester, 4);
      expect(await _offen(tester, app), isEmpty);
      expect(await _buchungen(tester, app), gebucht);
      expect(await _stichworte(tester, app), stichworte);
      expect(await _verlauf(tester, app), [
        for (final m in [4, 5, 6]) ...[
          'Giro | Dauerauftrag Sparplan $m | übernommen | Buchung',
          'Tagesgeld | Gutschrift Sparplan $m | übernommen | Buchung',
        ],
      ]);
      expect(_staende(app), {'Giro': 1100, 'Tagesgeld': 5900});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('die Ausgaben auf dem Giro schon übernommen: alle drei Einträge angewendet, '
        'kein Hinweis auf Übersprungenes, ein Stichwort', (tester) async {
      final app = await _start(tester, dreiMonate());
      await _lies(tester, app, 'Giro', giro);
      await _alleUebernehmen(tester, 3);
      await _lies(tester, app, 'Tagesgeld', tagesgeld);
      expect(find.text(uebertraegeBand(3)), findsOneWidget);
      await _sammeldialog(tester);
      expect(_kaestchen(tester), {kaestchen: true});
      await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(find.byType(UebertraegeDialog), findsNothing);
      expect(find.text(uebersprungenText(1)), findsNothing);
      expect(app.lauf.sicherungen, 1);

      expect(await _offen(tester, app), isEmpty);
      expect(await _buchungen(tester, app), gebucht);
      expect(await _stichworte(tester, app), stichworte);
      expect(await _verlauf(tester, app), [
        for (final m in [4, 5, 6]) 'Giro | Dauerauftrag Sparplan $m | übernommen | Buchung',
        for (final m in [4, 5, 6]) 'Tagesgeld | Gutschrift Sparplan $m | übernommen | Buchung',
      ]);
      expect(_staende(app), {'Giro': 1100, 'Tagesgeld': 5900});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });

  testWidgets('Sparrate ohne Stichwort, Sparkonto jeden Monat zuerst: zwei Fragen im ersten '
      'Monat, danach keine', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 4000, _tag(2026, 1, 1));
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Tagesgeld', [(_tag(2026, 4, 2), 'Eingang Ruecklage Kinder', 250)]);
    await _oeffne(tester, 'Eingang Ruecklage Kinder');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
    expect(_kaestchen(tester),
        {'Neues Stichwort „Eingang Ruecklage Kinder“: künftig Geld von „Giro“': true});
    await _speichere(tester);
    await _alleUebernehmen(tester, 1);

    // Die Abbuchung ist stimmig, aber kein Stichwort nennt das Sparkonto.
    await _lies(tester, app, 'Giro', [(_tag(2026, 4, 1), 'Dauerauftrag Ruecklage Kinder', -250)]);
    final abbuchung = (await _offen(tester, app))['Dauerauftrag Ruecklage Kinder']!;
    final z = _stand(app).alle[abbuchung]!;
    expect((z.status, z.uebertragsgrund, z.gegenkontoId),
        (Importstatus.kategorieFehlt, Uebertragsgrund.abgangAufSparkonto, app.lage['Tagesgeld']));
    await _oeffne(tester, 'Dauerauftrag Ruecklage Kinder');
    await _waehle<String>(tester, 'Kategorie', _sparen);
    expect(_feldwert(tester), app.lage['Tagesgeld']);
    expect(_kaestchen(tester), {
      'Neues Stichwort „Dauerauftrag Ruecklage Kinder“: künftig Sparen & Vorsorge, Sparrate auf '
          '„Tagesgeld“': true,
    });
    await _speichere(tester);
    await _alleUebernehmen(tester, 1);

    for (final m in [5, 6]) {
      await _lies(tester, app, 'Tagesgeld', [(_tag(2026, m, 2), 'Eingang Ruecklage Kinder', 250)]);
      expect(find.text(uebertraegeBand(1)), findsNothing);
      await _alleUebernehmen(tester, 1);
      await _lies(tester, app, 'Giro', [(_tag(2026, m, 1), 'Dauerauftrag Ruecklage Kinder', -250)]);
      expect(find.text(uebertraegeBand(1)), findsNothing);
      await _alleUebernehmen(tester, 1);
    }

    expect(await _buchungen(tester, app), [
      for (final m in [4, 5, 6]) ...[
        'Giro | 1.$m. | Dauerauftrag Ruecklage Kinder | Ausgabe | Sparen & Vorsorge | 250.0 '
            '| Tagesgeld',
        'Tagesgeld | 2.$m. | Eingang Ruecklage Kinder | Umbuchung (Zugang) | Umbuchung | 250.0 '
            '| Giro',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Dauerauftrag Ruecklage Kinder | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Eingang Ruecklage Kinder | Umbuchung | Giro | ganzer Text',
    ]);
    expect(await _verlauf(tester, app), [
      for (final _ in [4, 5, 6]) ...[
        'Tagesgeld | Eingang Ruecklage Kinder | übernommen | Buchung',
        'Giro | Dauerauftrag Ruecklage Kinder | übernommen | Buchung',
      ],
    ]);
    expect(_staende(app), {'Giro': 1250, 'Tagesgeld': 4750});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Sparrate als Vertrag: der Vertrag merkt sich das Zielkonto; nach „N übernehmen“ '
      'der Giro-Zahlungen tragen die Eingänge vom 16.02. und 16.03. das Gegenkonto Giro',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 10000, _tag(2026, 1, 1))
      ..vertrag('Sparplan Tagesgeld', _sparen, 300)
      ..stichwort('Sparplan Tagesgeld', _sparen, vertrag: 'Sparplan Tagesgeld');
    final app = await _start(tester, lage);

    for (final m in [1, 2, 3]) {
      await _lies(
          tester, app, 'Tagesgeld', [(_tag(2026, m, 16), 'Gutschrift Sparplan Tagesgeld', 300)]);
      if (m == 1) {
        final id = (await _offen(tester, app))['Gutschrift Sparplan Tagesgeld']!;
        expect(_stand(app).alle[id]!.status, Importstatus.kategorieFehlt);
        await _oeffne(tester, 'Gutschrift Sparplan Tagesgeld');
        await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
        await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
        expect(_kaestchen(tester),
            {'Vertrag „Sparplan Tagesgeld“ merkt sich das Zielkonto „Tagesgeld“': true});
        await _speichere(tester);
        expect(await _vertraege(tester, app), ['Sparplan Tagesgeld | Tagesgeld']);
      }
      await _alleUebernehmen(tester, 1);
      if (m == 2) {
        // Ohne den Auszug des Girokontos steht der Eingang noch ohne Gegenkonto da.
        expect(await _buchungen(tester, app), contains(
            'Tagesgeld | 16.2. | Gutschrift Sparplan Tagesgeld | Umbuchung (Zugang) | Umbuchung '
            '| 300.0 | null'));
      }
      await _lies(
          tester, app, 'Giro', [(_tag(2026, m, 15), 'Sparplan Tagesgeld Dauerauftrag', -300)]);
      expect(find.text(uebertraegeBand(1)), findsNothing);
      await _alleUebernehmen(tester, 1);
    }

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final m in [1, 2, 3])
        'Tagesgeld | 16.$m. | Gutschrift Sparplan Tagesgeld | Umbuchung (Zugang) | Umbuchung '
            '| 300.0 | Giro',
    ]);
    expect(await _zahlungen(tester, app), [
      for (final m in [1, 2, 3]) 'Giro | 15.$m. | Sparplan Tagesgeld | 300.0',
    ]);
    expect(await _stichworte(tester, app),
        ['Sparplan Tagesgeld | Sparen & Vorsorge | Zahlungen | Sparplan Tagesgeld | null']);
    expect(await _vertraege(tester, app), ['Sparplan Tagesgeld | Tagesgeld']);
    expect(await _verlauf(tester, app), [
      for (final _ in [1, 2, 3]) ...[
        'Tagesgeld | Gutschrift Sparplan Tagesgeld | übernommen | Buchung',
        'Giro | Sparplan Tagesgeld Dauerauftrag | übernommen | Zahlung',
      ],
    ]);
    _pruefeStaende(app, {'Giro': 1100, 'Tagesgeld': 10900});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Vertrag, Ziel kein Sparkonto: Stichwort des Eingangs statt Zielkonto',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 200, _tag(2026, 1, 1))
      ..konto('Giro Tom', kontoartGirokonto, 1500, _tag(2026, 1, 1))
      ..vertrag('Garage', 'Wohnen', 80)
      ..stichwort('Miete', 'Wohnen', vertrag: 'Garage');
    final app = await _start(tester, lage);

    await _lies(
        tester, app, 'Gemeinschaftskonto', [(_tag(2026, 4, 2), 'Miete Stellplatz Tom', 60)]);
    final id = (await _offen(tester, app))['Miete Stellplatz Tom']!;
    expect(_stand(app).alle[id]!.status, Importstatus.kategorieFehlt);
    await _oeffne(tester, 'Miete Stellplatz Tom');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro Tom');
    expect(_kaestchen(tester),
        {'Neues Stichwort „Miete Stellplatz Tom“: künftig Geld von „Giro Tom“': true});
    await _speichere(tester);
    await _alleUebernehmen(tester, 1);
    // Toms Abbuchung ist danach stimmig.
    await _lies(tester, app, 'Giro Tom', [(_tag(2026, 4, 1), 'Dauerauftrag Stellplatz', -60)]);
    expect(find.text(uebertraegeBand(1)), findsNothing);
    await _alleUebernehmen(tester, 1);

    expect(await _buchungen(tester, app), [
      'Giro Tom | 1.4. | Dauerauftrag Stellplatz | Umbuchung (Abgang) | Umbuchung | 60.0 '
          '| Gemeinschaftskonto',
      'Gemeinschaftskonto | 2.4. | Miete Stellplatz Tom | Umbuchung (Zugang) | Umbuchung | 60.0 '
          '| Giro Tom',
    ]);
    expect(await _stichworte(tester, app), [
      'Miete Stellplatz Tom | Umbuchung | Giro Tom | ganzer Text',
      'Miete | Wohnen | Zahlungen | Garage | null',
    ]);
    expect(await _vertraege(tester, app), ['Garage | null']);
    expect(await _verlauf(tester, app), [
      'Gemeinschaftskonto | Miete Stellplatz Tom | übernommen | Buchung',
      'Giro Tom | Dauerauftrag Stellplatz | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro Jana': 3000, 'Gemeinschaftskonto': 260, 'Giro Tom': 1440});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Parken vor der ersten Sparrate: zwei neue Stichwörter, das alte Stichwort bleibt',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 8000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 0, _tag(2026, 6, 1))
      ..stichwort('Tagesgeld', _sparen);
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Giro', [(_tag(2026, 6, 5), 'Übertrag Tagesgeld', -3000)]);
    await _alleUebernehmen(tester, 1);
    await _lies(tester, app, 'Tagesgeld', [(_tag(2026, 6, 6), 'Gutschrift Giro', 3000)]);
    await _oeffne(tester, 'Gutschrift Giro');
    expect(_gewaehlt(tester), isNull);
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_kaestchen(tester), {
      'Neues Stichwort „Übertrag Tagesgeld“: künftig Umbuchung auf „Tagesgeld“': true,
      'Neues Stichwort „Gutschrift Giro“: künftig Geld von „Giro“': true,
    });
    await _uebernimm(tester);

    // Die erste Sparrate trifft weiter das alte Stichwort.
    await _lies(tester, app, 'Giro', [(_tag(2026, 7, 3), 'Sparplan Tagesgeld', -200)]);
    await _alleUebernehmen(tester, 1);
    await _lies(tester, app, 'Tagesgeld', [(_tag(2026, 7, 4), 'Gutschrift Giro', 200)]);
    await _oeffne(tester, 'Gutschrift Giro');
    expect(_gewaehlt(tester), isNull);
    await _ziel(tester, Uebertragsziel.sparrate);
    expect(_kaestchen(tester), {
      'Neues Stichwort „Sparplan Tagesgeld“: künftig Sparen & Vorsorge, Sparrate auf '
          '„Tagesgeld“': true,
    });
    await _uebernimm(tester);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro | 5.6. | Übertrag Tagesgeld | Umbuchung (Abgang) | Umbuchung | 3000.0 | Tagesgeld '
          '| Ausgabe | Sparen & Vorsorge',
      'Tagesgeld | 6.6. | Gutschrift Giro | Umbuchung (Zugang) | Umbuchung | 3000.0 | Giro',
      'Giro | 3.7. | Sparplan Tagesgeld | Ausgabe | Sparen & Vorsorge | 200.0 | Tagesgeld',
      'Tagesgeld | 4.7. | Gutschrift Giro | Umbuchung (Zugang) | Umbuchung | 200.0 | Giro',
    ]);
    expect(await _stichworte(tester, app), [
      'Gutschrift Giro | Umbuchung | Giro | ganzer Text',
      'Übertrag Tagesgeld | Umbuchung | Tagesgeld | ganzer Text',
      'Sparplan Tagesgeld | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Tagesgeld | Sparen & Vorsorge | null',
    ]);
    expect(await _verlauf(tester, app), [
      'Giro | Übertrag Tagesgeld | übernommen | Buchung',
      'Tagesgeld | Gutschrift Giro | übernommen | Buchung',
      'Giro | Sparplan Tagesgeld | übernommen | Buchung',
      'Tagesgeld | Gutschrift Giro | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro': 4800, 'Tagesgeld': 3200});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Zufall ohne Hinweis: Kein Übertrag, die anderen Zeilen kommen frei',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 1, 1))
      ..stichwort('PayPal', 'Sonstiges')
      ..stichwort('VISA', buchungskategorieUmbuchung, gegenkonto: 'Visa');
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Visa', [
      (_tag(2026, 5, 4), 'Zahlung erhalten Danke', 150),
      (_tag(2026, 5, 6), 'Ticketshop Online', -25),
      (_tag(2026, 5, 12), 'Storno Ticketshop Online', 25),
    ]);
    await _oeffne(tester, 'Ticketshop Online');
    await _waehle<String>(tester, 'Kategorie', 'Freizeit & Urlaub');
    await _speichere(tester);
    await _oeffne(tester, 'Storno Ticketshop Online');
    await _waehle<String>(tester, 'Kategorie', 'Freizeit & Urlaub');
    await _speichere(tester);
    await _oeffne(tester, 'Zahlung erhalten Danke');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
    await _speichere(tester);
    await _alleUebernehmen(tester, 3);

    await _lies(tester, app, 'Giro', [
      (_tag(2026, 5, 3), 'VISA Abrechnung 04', -150),
      (_tag(2026, 5, 13), 'PayPal Europe Kleinanzeigen', -25),
      (_tag(2026, 5, 15), 'PayPal Europe Musikladen', -12.99),
      (_tag(2026, 5, 20), 'PayPal Europe Buchhandel', -34.5),
    ]);
    final offen = await _offen(tester, app);
    expect([
      for (final t in [
        'VISA Abrechnung 04',
        'PayPal Europe Kleinanzeigen',
        'PayPal Europe Musikladen',
        'PayPal Europe Buchhandel',
      ])
        _stand(app).alle[offen[t]]!.halt,
    ], [Halt.keiner, Halt.moeglich, Halt.gleichesStichwort, Halt.gleichesStichwort]);
    expect(find.text('1 übernehmen'), findsOneWidget);
    await _oeffne(tester, 'PayPal Europe Kleinanzeigen');
    expect(_gewaehlt(tester), isNull);
    expect(_imDialog(find.text(hinweissatztext(Hinweissatz.nurBetragPasst))), findsOneWidget);
    await _ziel(tester, Uebertragsziel.keinUebertrag);
    await _uebernimm(tester);
    expect((await _zeile(tester, app, 'PayPal Europe Kleinanzeigen')).gegenkontoManuell,
        gegenkontoKeines);
    expect(find.text(uebertraegeBand(1)), findsNothing);
    await _alleUebernehmen(tester, 4);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro | 3.5. | VISA Abrechnung 04 | Umbuchung (Abgang) | Umbuchung | 150.0 | Visa',
      'Visa | 4.5. | Zahlung erhalten Danke | Umbuchung (Zugang) | Umbuchung | 150.0 | Giro',
      'Visa | 6.5. | Ticketshop Online | Ausgabe | Freizeit & Urlaub | 25.0 | null',
      'Visa | 12.5. | Storno Ticketshop Online | Erstattung | Freizeit & Urlaub | 25.0 | null',
      'Giro | 13.5. | PayPal Europe Kleinanzeigen | Ausgabe | Sonstiges | 25.0 | null',
      'Giro | 15.5. | PayPal Europe Musikladen | Ausgabe | Sonstiges | 12.99 | null',
      'Giro | 20.5. | PayPal Europe Buchhandel | Ausgabe | Sonstiges | 34.5 | null',
    ]);
    expect(await _stichworte(tester, app), [
      'Zahlung erhalten Danke | Umbuchung | Giro | ganzer Text',
      'PayPal | Sonstiges | null',
      'VISA | Umbuchung | Visa',
    ]);
    expect((await _verlauf(tester, app)).skip(3), [
      'Giro | VISA Abrechnung 04 | übernommen | Buchung',
      'Giro | PayPal Europe Kleinanzeigen | übernommen | Buchung',
      'Giro | PayPal Europe Musikladen | übernommen | Buchung',
      'Giro | PayPal Europe Buchhandel | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro': 2277.51, 'Visa': 150});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte rückwirkend: Sammeldialog Umschichten mit zwei Kästchen, die alten '
      'Ausgaben umgestellt', (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 2340, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -612.30, _tag(2026, 1, 1))
      ..stichwort('REWE', 'Lebensmittel')
      ..stichwort('VISA', 'Sonstiges');
    for (final (m, betrag) in [(1, 540.0), (2, 482.30), (3, 370.0)]) {
      lage.buchung('Giro Jana', _tag(2026, m, 2), 'VISA Abrechnung 0$m', buchungstypAusgabe,
          'Sonstiges', betrag);
    }
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Visa', [
      (_tag(2026, 1, 2), 'Ausgleich Kartenkonto Danke', 540),
      (_tag(2026, 1, 5), 'REWE City', -120),
      (_tag(2026, 2, 2), 'Ausgleich Kartenkonto Danke', 482.30),
      (_tag(2026, 2, 3), 'REWE City', -180),
      (_tag(2026, 3, 2), 'Ausgleich Kartenkonto Danke', 370),
      (_tag(2026, 3, 5), 'REWE City', -120),
    ]);
    expect(find.text(uebertraegeBand(3)), findsOneWidget);
    await _sammeldialog(tester);
    expect(_imSammeldialog(find.text('Von „Giro Jana“ auf „Visa“ · Stichwort „VISA“')),
        findsOneWidget);
    expect(_imSammeldialog(find.text(zieltext[Uebertragsziel.umschichten]!)), findsNWidgets(3));
    // Die Abgangsseite zuerst, beide vorgewählt.
    expect(_kaestchen(tester), {
      'Neues Stichwort „VISA Abrechnung 01“: künftig Umbuchung auf „Visa“': true,
      'Neues Stichwort „Ausgleich Kartenkonto Danke“: künftig Geld von „Giro Jana“': true,
    });
    await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(app.lauf.sicherungen, 1);
    await _alleUebernehmen(tester, 3);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final (m, betrag, einkauf) in [(1, 540.0, 5), (2, 482.3, 3), (3, 370.0, 5)]) ...[
        'Visa | 2.$m. | Ausgleich Kartenkonto Danke | Umbuchung (Zugang) | Umbuchung | $betrag '
            '| Giro Jana',
        'Giro Jana | 2.$m. | VISA Abrechnung 0$m | Umbuchung (Abgang) | Umbuchung | $betrag '
            '| Visa | Ausgabe | Sonstiges',
        'Visa | $einkauf.$m. | REWE City | Ausgabe | Lebensmittel | ${m == 2 ? 180.0 : 120.0} '
            '| null',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Ausgleich Kartenkonto Danke | Umbuchung | Giro Jana | ganzer Text',
      'REWE | Lebensmittel | null',
      'VISA Abrechnung 01 | Umbuchung | Visa | ganzer Text',
      'VISA | Sonstiges | null',
    ]);
    expect(await _verlauf(tester, app), [
      for (final _ in [1, 2, 3]) 'Visa | Ausgleich Kartenkonto Danke | übernommen | Buchung',
      for (final _ in [1, 2, 3]) 'Visa | REWE City | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro Jana': 947.70, 'Visa': 360});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kartenabrechnung mit gleichem Umsatz: „Nein, das ist ein anderer Umsatz – '
      'übernehmen“ bucht nach der Einordnung', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 1, 1))
      ..stichwort('VISA', 'Sonstiges')
      ..buchung('Visa', _tag(2026, 3, 30), 'Wocheneinkauf', buchungstypAusgabe, 'Lebensmittel',
          300);
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Giro', [(_tag(2026, 4, 3), 'VISA Abrechnung 04', -300)]);
    expect(find.text(gleicherUmsatzBand(1)), findsOneWidget);
    await _oeffne(tester, 'VISA Abrechnung 04');
    expect(_imDialog(find.text('Hast du diesen Umsatz schon von Hand auf „Visa“ eingetragen?')),
        findsOneWidget);
    expect(
        _imDialog(find.text('Ja, das ist mein Eintrag „Wocheneinkauf“ vom 30.03. – auf „Giro“ '
            'umhängen')),
        findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);
    await _tippe(tester, _imDialog(find.text('Nein, das ist ein anderer Umsatz – übernehmen')));
    await _uebernimm(tester);
    expect(find.textContaining('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Visa | 30.3. | Wocheneinkauf | Ausgabe | Lebensmittel | 300.0 | null',
      'Giro | 3.4. | VISA Abrechnung 04 | Ausgabe | Sonstiges | 300.0 | null',
    ]);
    expect(await _stichworte(tester, app), ['VISA | Sonstiges | null']);
    expect(await _verlauf(tester, app), ['Giro | VISA Abrechnung 04 | übernommen | Buchung']);
    _pruefeStaende(app, {'Giro': 1700, 'Visa': -300});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Schwesterzeilen aus einer Datei: das erste Kästchen ist leer mit Grund, im '
      'nächsten Monat vorgewählt', (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 100, _tag(2026, 1, 1))
      ..stichwort('Haushaltsgeld', 'Lebensmittel');
    final app = await _start(tester, lage);

    await _lies(
        tester, app, 'Gemeinschaftskonto', [(_tag(2026, 4, 2), 'Jana Haushaltsgeld', 400)]);
    await _oeffne(tester, 'Jana Haushaltsgeld');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro Jana');
    expect(_kaestchen(tester),
        {'Neues Stichwort „Jana Haushaltsgeld“: künftig Geld von „Giro Jana“': true});
    await _speichere(tester);
    await _alleUebernehmen(tester, 1);
    // April ist stimmig, Mai und Juni finden noch keinen Eingang.
    await _lies(tester, app, 'Giro Jana', [
      for (final m in [4, 5, 6]) (_tag(2026, m, 1), 'Haushaltsgeld Gemeinschaftskonto', -400.0),
    ]);
    await _alleUebernehmen(tester, 3);

    const kaestchen = 'Neues Stichwort „Haushaltsgeld Gemeinschaftskonto“: künftig Umbuchung auf '
        '„Gemeinschaftskonto“';
    await _lies(
        tester, app, 'Gemeinschaftskonto', [(_tag(2026, 5, 2), 'Jana Haushaltsgeld', 400)]);
    await _oeffne(tester, 'Jana Haushaltsgeld');
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_kaestchen(tester), {kaestchen: false});
    expect(_saetze(tester), [
      'Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders gebucht ist: Giro '
          'Jana 01.06. 400,00 € „Haushaltsgeld Gemeinschaftskonto“. Ist dieser Umsatz auch ein '
          'Übertrag, setze den Haken trotzdem.',
    ]);
    await _uebernimm(tester);
    expect(await _stichworte(tester, app), hasLength(2));

    await _lies(
        tester, app, 'Gemeinschaftskonto', [(_tag(2026, 6, 2), 'Jana Haushaltsgeld', 400)]);
    await _oeffne(tester, 'Jana Haushaltsgeld');
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_kaestchen(tester), {kaestchen: true});
    await _uebernimm(tester);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro Jana | 1.4. | Haushaltsgeld Gemeinschaftskonto | Umbuchung (Abgang) | Umbuchung '
          '| 400.0 | Gemeinschaftskonto',
      'Gemeinschaftskonto | 2.4. | Jana Haushaltsgeld | Umbuchung (Zugang) | Umbuchung | 400.0 '
          '| Giro Jana',
      for (final m in [5, 6]) ...[
        'Giro Jana | 1.$m. | Haushaltsgeld Gemeinschaftskonto | Umbuchung (Abgang) | Umbuchung '
            '| 400.0 | Gemeinschaftskonto | Ausgabe | Lebensmittel',
        'Gemeinschaftskonto | 2.$m. | Jana Haushaltsgeld | Umbuchung (Zugang) | Umbuchung '
            '| 400.0 | Giro Jana',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Jana Haushaltsgeld | Umbuchung | Giro Jana | ganzer Text',
      'Haushaltsgeld Gemeinschaftskonto | Umbuchung | Gemeinschaftskonto | ganzer Text',
      'Haushaltsgeld | Lebensmittel | null',
    ]);
    expect(await _verlauf(tester, app), [
      'Gemeinschaftskonto | Jana Haushaltsgeld | übernommen | Buchung',
      for (final _ in [4, 5, 6])
        'Giro Jana | Haushaltsgeld Gemeinschaftskonto | übernommen | Buchung',
      for (final _ in [5, 6]) 'Gemeinschaftskonto | Jana Haushaltsgeld | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro Jana': 1800, 'Gemeinschaftskonto': 1300});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Rücklastschrift einer Sparrate: Kästchen „nie als Übertrag“', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..stichwort('Sparplan', _sparen, gegenkonto: 'Tagesgeld');
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Giro', [
      (_tag(2026, 4, 3), 'Lastschrift Sparplan', -300),
      (_tag(2026, 4, 8), 'Rücklastschrift Sparplan', 300),
    ]);
    final id = (await _offen(tester, app))['Rücklastschrift Sparplan']!;
    final stand = _stand(app);
    expect(stand.alle[id]!.uebertragsgrund, Uebertragsgrund.zugangNenntAnderesKonto);
    await _oeffne(tester, 'Rücklastschrift Sparplan');
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
        grundband(stand.lage, stand.alle[id]!));
    await _waehle<String>(tester, 'Kategorie', _sparen);
    expect(_kaestchen(tester), {
      'Neues Stichwort „Rücklastschrift Sparplan“: künftig Sparen & Vorsorge, nie als Übertrag':
          true,
    });
    await _speichere(tester);
    await _alleUebernehmen(tester, 2);

    expect(await _buchungen(tester, app), [
      'Giro | 3.4. | Lastschrift Sparplan | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
      'Giro | 8.4. | Rücklastschrift Sparplan | Erstattung | Sparen & Vorsorge | 300.0 | null',
    ]);
    expect(await _stichworte(tester, app), [
      'Rücklastschrift Sparplan | Sparen & Vorsorge | null | ganzer Text | nie Übertrag',
      'Sparplan | Sparen & Vorsorge | Tagesgeld',
    ]);
    expect(await _verlauf(tester, app), [
      'Giro | Lastschrift Sparplan | übernommen | Buchung',
      'Giro | Rücklastschrift Sparplan | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro': 2000, 'Tagesgeld': 5000});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Parken neben der Sparrate, beide Reihenfolgen: je Zeile das eigene Ziel',
      (tester) async {
    final giro = <_Umsatz>[
      (_tag(2026, 6, 3), 'Dauerauftrag Tagesgeld', -300),
      (_tag(2026, 6, 10), 'Überweisung auf Tagesgeld', -5000),
    ];
    final tagesgeld = <_Umsatz>[
      (_tag(2026, 6, 4), 'Gutschrift Jana Muster', 300),
      (_tag(2026, 6, 11), 'Gutschrift Jana Muster', 5000),
    ];
    const sparrate = 'Neues Stichwort „Dauerauftrag Tagesgeld“: künftig Sparen & Vorsorge, '
        'Sparrate auf „Tagesgeld“';
    const eingang = 'Neues Stichwort „Gutschrift Jana Muster“: künftig Geld von „Giro“';
    const parken = 'Neues Stichwort „Überweisung auf Tagesgeld“: künftig Umbuchung auf „Tagesgeld“';
    const stichworte = [
      'Gutschrift Jana Muster | Umbuchung | Giro | ganzer Text',
      'Dauerauftrag Tagesgeld | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Überweisung auf Tagesgeld | Umbuchung | Tagesgeld | ganzer Text',
      'Tagesgeld | Sparen & Vorsorge | null',
    ];
    List<String> gebucht({required bool umgestellt}) => [
          'Giro | 3.6. | Dauerauftrag Tagesgeld | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
          'Tagesgeld | 4.6. | Gutschrift Jana Muster | Umbuchung (Zugang) | Umbuchung | 300.0 '
              '| Giro',
          'Giro | 10.6. | Überweisung auf Tagesgeld | Umbuchung (Abgang) | Umbuchung | 5000.0 '
              '| Tagesgeld${umgestellt ? ' | Ausgabe | Sparen & Vorsorge' : ''}',
          'Tagesgeld | 11.6. | Gutschrift Jana Muster | Umbuchung (Zugang) | Umbuchung | 5000.0 '
              '| Giro',
        ];

    for (final tagesgeldZuerst in [true, false]) {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 9000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1))
        ..stichwort('Tagesgeld', _sparen);
      final app = await _start(tester, lage);
      if (tagesgeldZuerst) {
        // Ohne Gegenseite fragt der Eingang nach der Kategorie.
        await _lies(tester, app, 'Tagesgeld', tagesgeld);
        await _oeffne(tester, 'Gutschrift Jana Muster');
        await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
        await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
        expect(_kaestchen(tester), {eingang: true});
        await _speichere(tester);
        await _alleUebernehmen(tester, 2);
        await _lies(tester, app, 'Giro', giro);
        await _oeffne(tester, 'Dauerauftrag Tagesgeld');
        await _waehle<String>(tester, 'Kategorie', _sparen);
        expect(_feldwert(tester), app.lage['Tagesgeld']);
        expect(_kaestchen(tester), {sparrate: true});
        await _speichere(tester);
        await _oeffne(tester, 'Überweisung auf Tagesgeld');
        await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
        expect(_feldwert(tester), app.lage['Tagesgeld']);
        expect(_kaestchen(tester), {parken: true});
        await _speichere(tester);
        await _alleUebernehmen(tester, 2);
      } else {
        // Das Giro bucht beide Abgänge nach dem alten Stichwort als Ausgabe.
        await _lies(tester, app, 'Giro', giro);
        await _alleUebernehmen(tester, 2);
        await _lies(tester, app, 'Tagesgeld', tagesgeld);
        await _oeffne(tester, 'Gutschrift Jana Muster');
        expect(_imDialog(find.text(hinweissatztext(Hinweissatz.nurBetragPasst))), findsOneWidget);
        expect(_gewaehlt(tester), isNull);
        await _ziel(tester, Uebertragsziel.sparrate);
        expect(_kaestchen(tester), {sparrate: true, eingang: true});
        await _uebernimm(tester);
        await _oeffne(tester, 'Gutschrift Jana Muster');
        expect(_imDialog(find.text(hinweissatztext(Hinweissatz.unsicher))), findsOneWidget);
        expect(_gewaehlt(tester), isNull);
        await _ziel(tester, Uebertragsziel.umschichten);
        expect(_kaestchen(tester), {parken: true});
        await _uebernimm(tester);
      }

      expect(await _offen(tester, app), isEmpty, reason: '$tagesgeldZuerst');
      expect(await _buchungen(tester, app), gebucht(umgestellt: !tagesgeldZuerst));
      expect(await _stichworte(tester, app), stichworte);
      expect(await _verlauf(tester, app), [
        if (tagesgeldZuerst)
          for (final _ in [1, 2]) 'Tagesgeld | Gutschrift Jana Muster | übernommen | Buchung',
        'Giro | Dauerauftrag Tagesgeld | übernommen | Buchung',
        'Giro | Überweisung auf Tagesgeld | übernommen | Buchung',
        if (!tagesgeldZuerst)
          for (final _ in [1, 2]) 'Tagesgeld | Gutschrift Jana Muster | übernommen | Buchung',
      ]);
      _pruefeStaende(app, {'Giro': 3700, 'Tagesgeld': 6300});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
      // Die zweite Reihenfolge beginnt mit einer neuen Datenbank.
      await tester.runAsync(app.db.close);
    }
  });

  testWidgets('gemeinsames Konto als Girokonto: Sammeldialog mit Januar ohne Vorwahl, Geld von '
      'einem deiner Konten', (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2025, 12, 1))
      ..konto('Giro Tom', kontoartGirokonto, 2400, _tag(2026, 1, 1))
      ..konto('Gemeinschaftskonto', kontoartGirokonto, 500, _tag(2026, 1, 1))
      ..stichwort('Haushaltsgeld', 'Lebensmittel');
    for (final d in [_tag(2025, 12, 28), _tag(2026, 1, 28), _tag(2026, 2, 26)]) {
      lage.buchung('Giro Jana', d, 'Haushaltsgeld Gemeinschaftskonto', buchungstypAusgabe,
          'Lebensmittel', 450);
    }
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Gemeinschaftskonto', [
      (_tag(2026, 1, 2), 'Jana Haushaltsgeld', 450),
      (_tag(2026, 1, 5), 'Tom Haushaltsgeld', 300),
      (_tag(2026, 1, 30), 'Jana Haushaltsgeld', 450),
      (_tag(2026, 2, 5), 'Tom Haushaltsgeld', 300),
      (_tag(2026, 3, 2), 'Jana Haushaltsgeld', 450),
      (_tag(2026, 3, 5), 'Tom Haushaltsgeld', 300),
    ]);
    final jana = [
      for (final (m, t) in [(1, 2), (1, 30), (3, 2)])
        await _zeilenId(tester, app, 'Jana Haushaltsgeld', _tag(2026, m, t)),
    ];
    final tom = [
      for (final m in [1, 2, 3])
        await _zeilenId(tester, app, 'Tom Haushaltsgeld', _tag(2026, m, 5)),
    ];
    // Als Girokonto gilt die Ausnahme für Sammelkonten nicht; die Eingänge wären Erstattungen.
    expect([for (final id in [...jana, ...tom]) _stand(app).alle[id]!.halt], [
      for (final _ in jana) Halt.moeglich,
      for (final _ in tom) Halt.gleichesStichwort,
    ]);
    await _sammeldialog(tester);
    expect([for (final id in [...jana, ...tom]) _sammelwahl(tester, id)],
        [null, Uebertragsziel.umschichten, Uebertragsziel.umschichten, null, null, null]);
    expect(
        find.descendant(
            of: find.byKey(ValueKey(('uebertrag', jana.first))),
            matching: find.text(hinweissatztext(Hinweissatz.unsicher))),
        findsOneWidget);
    expect(_imSammeldialog(find.text(hinweissatztext(Hinweissatz.andererAuszugFehlt))),
        findsNWidgets(3));
    await _sammelziel(tester, jana.first, Uebertragsziel.umschichten);
    for (final id in tom) {
      await _sammelziel(tester, id, Uebertragsziel.geldVon);
    }
    expect(_kaestchen(tester), {
      'Neues Stichwort „Haushaltsgeld Gemeinschaftskonto“: künftig Umbuchung auf '
          '„Gemeinschaftskonto“': true,
    });
    await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(app.lauf.sicherungen, 1);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final (ab, zu, tomTag) in [
        ('28.12.', '2.1.', '5.1.'),
        ('28.1.', '30.1.', '5.2.'),
        ('26.2.', '2.3.', '5.3.'),
      ]) ...[
        'Giro Jana | $ab | Haushaltsgeld Gemeinschaftskonto | Umbuchung (Abgang) | Umbuchung '
            '| 450.0 | Gemeinschaftskonto | Ausgabe | Lebensmittel',
        'Gemeinschaftskonto | $zu | Jana Haushaltsgeld | Umbuchung (Zugang) | Umbuchung | 450.0 '
            '| Giro Jana',
        'Gemeinschaftskonto | $tomTag | Tom Haushaltsgeld | Umbuchung (Zugang) | Umbuchung '
            '| 300.0 | null',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Haushaltsgeld Gemeinschaftskonto | Umbuchung | Gemeinschaftskonto | ganzer Text',
      'Haushaltsgeld | Lebensmittel | null',
    ]);
    expect(await _verlauf(tester, app), [
      for (final _ in [1, 2, 3]) ...[
        'Gemeinschaftskonto | Jana Haushaltsgeld | übernommen | Buchung',
        'Gemeinschaftskonto | Tom Haushaltsgeld | übernommen | Buchung',
      ],
    ]);
    _pruefeStaende(app, {'Giro Jana': 1650, 'Giro Tom': 2400, 'Gemeinschaftskonto': 2750});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Bonus mit Vertragsstichwort: nie als Übertrag', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 500, _tag(2026, 4, 1))
      ..vertrag('Strom', 'Wohnen', 80)
      ..stichwort('Stadtwerke', 'Wohnen', vertrag: 'Strom');
    final app = await _start(tester, lage);

    for (final m in [4, 5, 6]) {
      await _lies(tester, app, 'Gemeinschaftskonto', [
        (_tag(2026, m, 5), 'Stadtwerke Abschlag $m/2026', -80),
        (_tag(2026, m, 20), 'Stadtwerke Treuebonus $m/2026', 5),
      ]);
      final id = (await _offen(tester, app))['Stadtwerke Treuebonus $m/2026']!;
      final stand = _stand(app);
      if (m == 4) {
        expect(stand.alle[id]!.uebertragsgrund, Uebertragsgrund.zugangAufSammelkonto);
        await _oeffne(tester, 'Stadtwerke Treuebonus 4/2026');
        expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
            grundband(stand.lage, stand.alle[id]!));
        await _waehle<String>(tester, 'Kategorie', 'Sonstiges');
        expect(_kaestchen(tester), {
          'Neues Stichwort „Stadtwerke Treuebonus 4/2026“: künftig Sonstiges, nie als Übertrag':
              true,
        });
        await _speichere(tester);
      } else {
        expect((stand.alle[id]!.status, stand.alle[id]!.typ),
            (Importstatus.neuHaushaltsbuch, buchungstypEinnahme));
      }
      await _alleUebernehmen(tester, 2);
    }

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final m in [4, 5, 6])
        'Gemeinschaftskonto | 20.$m. | Stadtwerke Treuebonus $m/2026 | Einnahme | Sonstiges | 5.0 '
            '| null',
    ]);
    expect(await _zahlungen(tester, app), [
      for (final m in [4, 5, 6]) 'Gemeinschaftskonto | 5.$m. | Strom | 80.0',
    ]);
    expect(await _stichworte(tester, app), [
      'Stadtwerke Treuebonus 4/2026 | Sonstiges | null | ganzer Text | nie Übertrag',
      'Stadtwerke | Wohnen | Zahlungen | Strom | null',
    ]);
    expect(await _verlauf(tester, app), [
      for (final m in [4, 5, 6]) ...[
        'Gemeinschaftskonto | Stadtwerke Abschlag $m/2026 | übernommen | Zahlung',
        'Gemeinschaftskonto | Stadtwerke Treuebonus $m/2026 | übernommen | Buchung',
      ],
    ]);
    _pruefeStaende(app, {'Giro': 2000, 'Gemeinschaftskonto': 275});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Entnahme trifft das Stichwort der Sparrate: April Sparrate, Juni Handwahl',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 4000, _tag(2026, 1, 1))
      ..stichwort('Tagesgeld', _sparen);
    final app = await _start(tester, lage);

    for (final m in [4, 5]) {
      await _lies(tester, app, 'Giro', [(_tag(2026, m, 3), 'Dauerauftrag Tagesgeld', -300)]);
      await _alleUebernehmen(tester, 1);
      await _lies(tester, app, 'Tagesgeld', [(_tag(2026, m, 4), 'Gutschrift Sparplan $m', 300)]);
      if (m == 4) {
        await _oeffne(tester, 'Gutschrift Sparplan 4');
        expect(_gewaehlt(tester), isNull);
        await _ziel(tester, Uebertragsziel.sparrate);
        expect(_kaestchen(tester), {
          'Neues Stichwort „Dauerauftrag Tagesgeld“: künftig Sparen & Vorsorge, Sparrate auf '
              '„Tagesgeld“': true,
          'Neues Stichwort „Gutschrift Sparplan 4“: künftig Geld von „Giro“': true,
        });
        await _uebernimm(tester);
      } else {
        expect(find.text(uebertraegeBand(1)), findsNothing);
        await _alleUebernehmen(tester, 1);
      }
    }

    // Im Juni entnimmt der Nutzer Geld; den Auszug des Tagesgelds liest er nicht ein.
    await _lies(tester, app, 'Giro', [
      (_tag(2026, 6, 1), 'Gutschrift Übertrag Tagesgeld', 1000),
      (_tag(2026, 6, 3), 'Dauerauftrag Tagesgeld', -300),
    ]);
    final id = (await _offen(tester, app))['Gutschrift Übertrag Tagesgeld']!;
    final stand = _stand(app);
    expect((stand.alle[id]!.status, stand.alle[id]!.uebertragsgrund),
        (Importstatus.kategorieFehlt, Uebertragsgrund.stichwortEinerSparrate));
    await _oeffne(tester, 'Gutschrift Übertrag Tagesgeld');
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
        grundband(stand.lage, stand.alle[id]!));
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    expect(_feldwert(tester), isNull);
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    expect(_kaestchen(tester),
        {'Neues Stichwort „Gutschrift Übertrag Tagesgeld“: künftig Geld von „Tagesgeld“': true});
    await _speichere(tester);
    await _alleUebernehmen(tester, 2);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final m in [4, 5]) ...[
        'Giro | 3.$m. | Dauerauftrag Tagesgeld | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
        'Tagesgeld | 4.$m. | Gutschrift Sparplan $m | Umbuchung (Zugang) | Umbuchung | 300.0 '
            '| Giro',
      ],
      'Giro | 1.6. | Gutschrift Übertrag Tagesgeld | Umbuchung (Zugang) | Umbuchung | 1000.0 '
          '| Tagesgeld',
      'Giro | 3.6. | Dauerauftrag Tagesgeld | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
    ]);
    expect(await _stichworte(tester, app), [
      'Gutschrift Sparplan 4 | Umbuchung | Giro | ganzer Text',
      'Dauerauftrag Tagesgeld | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Gutschrift Übertrag Tagesgeld | Umbuchung | Tagesgeld | ganzer Text',
      'Tagesgeld | Sparen & Vorsorge | null',
    ]);
    expect(await _verlauf(tester, app), [
      for (final m in [4, 5]) ...[
        'Giro | Dauerauftrag Tagesgeld | übernommen | Buchung',
        'Tagesgeld | Gutschrift Sparplan $m | übernommen | Buchung',
      ],
      'Giro | Gutschrift Übertrag Tagesgeld | übernommen | Buchung',
      'Giro | Dauerauftrag Tagesgeld | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro': 2600, 'Tagesgeld': 4600});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Mietanteil und Garage: wie früher, Kein Übertrag mit Kästchen', (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 4, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 1500, _tag(2026, 4, 1))
      ..stichwort('Gehalt', 'Gehalt')
      ..stichwort('Miete', 'Wohnen')
      ..stichwort('REWE', 'Lebensmittel');
    final app = await _start(tester, lage);

    for (final m in [4, 5, 6]) {
      await _lies(tester, app, 'Gemeinschaftskonto', [
        (_tag(2026, m, 2), 'Jana Muster Anteil Miete', 900),
        (_tag(2026, m, 3), 'Hausverwaltung Kramer Miete Wohnung', -1300),
      ]);
      if (m == 4) {
        await _oeffne(tester, 'Jana Muster Anteil Miete');
        await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
        await _waehle<int?>(tester, 'Gegenkonto', 'Giro Jana');
        expect(_kaestchen(tester),
            {'Neues Stichwort „Jana Muster Anteil Miete“: künftig Geld von „Giro Jana“': true});
        await _speichere(tester);
      }
      await _alleUebernehmen(tester, 2);
      await _lies(tester, app, 'Giro Jana', [
        (_tag(2026, m, 1), 'Gemeinschaftskonto Muster Anteil Miete', -900),
        (_tag(2026, m, 5), 'Autohaus Lenz Garagenmiete Stellplatz', -75),
      ]);
      if (m == 5) {
        // Das Stichwort „Miete“ ist im April als Umbuchung gebucht worden.
        final id = (await _offen(tester, app))['Autohaus Lenz Garagenmiete Stellplatz']!;
        expect(_stand(app).alle[id]!.halt, Halt.wieFrueher);
        expect(find.text(uebertraegeBand(1)), findsOneWidget);
        await _oeffne(tester, 'Autohaus Lenz Garagenmiete Stellplatz');
        expect(
            _imDialog(find.text('Umsätze mit diesem Stichwort hast du früher als Umbuchung auf '
                '„Gemeinschaftskonto“ gebucht. Ist es diesmal auch Geld auf eines deiner '
                'Konten?')),
            findsOneWidget);
        await _ziel(tester, Uebertragsziel.keinUebertrag);
        expect(_kaestchen(tester), {
          'Neues Stichwort „Autohaus Lenz Garagenmiete Stellplatz“: künftig Wohnen, nie als '
              'Übertrag': true,
        });
        // „Übernehmen“ merkt die Wahl; die Zeile bleibt offen.
        await _uebernimm(tester);
        expect((await _zeile(tester, app, 'Autohaus Lenz Garagenmiete Stellplatz'))
            .gegenkontoManuell, gegenkontoKeines);
        await _alleUebernehmen(tester, 2);
      } else {
        expect(find.text(uebertraegeBand(1)), findsNothing);
        await _alleUebernehmen(tester, 2);
      }
    }

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final m in [4, 5, 6]) ...[
        'Giro Jana | 1.$m. | Gemeinschaftskonto Muster Anteil Miete | Umbuchung (Abgang) '
            '| Umbuchung | 900.0 | Gemeinschaftskonto',
        'Gemeinschaftskonto | 2.$m. | Jana Muster Anteil Miete | Umbuchung (Zugang) | Umbuchung '
            '| 900.0 | Giro Jana',
        'Gemeinschaftskonto | 3.$m. | Hausverwaltung Kramer Miete Wohnung | Ausgabe | Wohnen '
            '| 1300.0 | null',
        'Giro Jana | 5.$m. | Autohaus Lenz Garagenmiete Stellplatz | Ausgabe | Wohnen | 75.0 '
            '| null',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Gehalt | Gehalt | null',
      'Jana Muster Anteil Miete | Umbuchung | Giro Jana | ganzer Text',
      'Autohaus Lenz Garagenmiete Stellplatz | Wohnen | null | ganzer Text | nie Übertrag',
      'Miete | Wohnen | null',
      'REWE | Lebensmittel | null',
    ]);
    expect(await _verlauf(tester, app), [
      for (final _ in [4, 5, 6]) ...[
        'Gemeinschaftskonto | Jana Muster Anteil Miete | übernommen | Buchung',
        'Gemeinschaftskonto | Hausverwaltung Kramer Miete Wohnung | übernommen | Buchung',
        'Giro Jana | Gemeinschaftskonto Muster Anteil Miete | übernommen | Buchung',
        'Giro Jana | Autohaus Lenz Garagenmiete Stellplatz | übernommen | Buchung',
      ],
    ]);
    _pruefeStaende(app, {'Giro Jana': 75, 'Gemeinschaftskonto': 300});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Zahler nie eingelesen: Handwahl mit Stichwort des Eingangs', (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 4, 1))
      ..konto('Giro Tom', kontoartGirokonto, 1500, _tag(2026, 4, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 100, _tag(2026, 4, 1))
      ..stichwort('Haushaltsgeld', 'Lebensmittel')
      ..stichwort('REWE', 'Lebensmittel');
    final app = await _start(tester, lage);

    for (final m in [4, 5, 6]) {
      await _lies(tester, app, 'Gemeinschaftskonto', [
        (_tag(2026, m, 2), 'Tom Haushaltsgeld', 400),
        (_tag(2026, m, 15), 'REWE Einkauf $m', -380),
      ]);
      final id = (await _offen(tester, app))['Tom Haushaltsgeld']!;
      if (m == 4) {
        expect(_stand(app).alle[id]!.status, Importstatus.kategorieFehlt);
        await _oeffne(tester, 'Tom Haushaltsgeld');
        await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
        expect(_feldwert(tester), isNull);
        await _waehle<int?>(tester, 'Gegenkonto', 'Giro Tom');
        expect(_kaestchen(tester),
            {'Neues Stichwort „Tom Haushaltsgeld“: künftig Geld von „Giro Tom“': true});
        await _speichere(tester);
      } else {
        expect((_stand(app).alle[id]!.typ, _stand(app).alle[id]!.gegenkontoId),
            (buchungstypUmbuchungZugang, app.lage['Giro Tom']));
      }
      await _alleUebernehmen(tester, 2);
    }

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final m in [4, 5, 6]) ...[
        'Gemeinschaftskonto | 2.$m. | Tom Haushaltsgeld | Umbuchung (Zugang) | Umbuchung | 400.0 '
            '| Giro Tom',
        'Gemeinschaftskonto | 15.$m. | REWE Einkauf $m | Ausgabe | Lebensmittel | 380.0 | null',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Tom Haushaltsgeld | Umbuchung | Giro Tom | ganzer Text',
      'Haushaltsgeld | Lebensmittel | null',
      'REWE | Lebensmittel | null',
    ]);
    expect(await _verlauf(tester, app), [
      for (final m in [4, 5, 6]) ...[
        'Gemeinschaftskonto | Tom Haushaltsgeld | übernommen | Buchung',
        'Gemeinschaftskonto | REWE Einkauf $m | übernommen | Buchung',
      ],
    ]);
    _pruefeStaende(app, {'Giro Jana': 3000, 'Giro Tom': 1500, 'Gemeinschaftskonto': 160});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gemerktes Stichwort gleich dem Kästchen: nur eines', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Praemiensparen', kontoartTagesgeld, 1200, _tag(2026, 1, 1))
      ..stichwort('PRAEMIENSPAREN', _sparen);
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Giro',
        [(_tag(2026, 4, 25), 'DAUERAUFTRAG PRAEMIENSPAREN VERTRAG 4711-0815', -150)]);
    await _alleUebernehmen(tester, 1);
    // Der Eingang kommt sieben Tage später, außerhalb des Fensters.
    await _lies(tester, app, 'Praemiensparen', [(_tag(2026, 5, 2), 'GUTSCHRIFT SPARRATE', 150)]);
    await _oeffne(tester, 'GUTSCHRIFT SPARRATE');
    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
    expect(_kaestchen(tester),
        {'Neues Stichwort „GUTSCHRIFT SPARRATE“: künftig Geld von „Giro“': true});
    await tester.enterText(
        _imDialog(find.widgetWithText(TextField, 'Als Stichwort merken')), 'Gutschrift Sparrate');
    await tester.pumpAndSettle();
    await _speichere(tester);
    await _alleUebernehmen(tester, 1);

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro | 25.4. | DAUERAUFTRAG PRAEMIENSPAREN VERTRAG 4711-0815 | Ausgabe | Sparen & Vorsorge '
          '| 150.0 | null',
      'Praemiensparen | 2.5. | GUTSCHRIFT SPARRATE | Umbuchung (Zugang) | Umbuchung | 150.0 '
          '| Giro',
    ]);
    expect(await _stichworte(tester, app), [
      'GUTSCHRIFT SPARRATE | Umbuchung | Giro | ganzer Text',
      'PRAEMIENSPAREN | Sparen & Vorsorge | null',
    ]);
    expect(await _verlauf(tester, app), [
      'Giro | DAUERAUFTRAG PRAEMIENSPAREN VERTRAG 4711-0815 | übernommen | Buchung',
      'Praemiensparen | GUTSCHRIFT SPARRATE | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro': 2850, 'Praemiensparen': 1350});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Monatsname und Referenz im Banktext: ein Stichwort für alle Monate',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 4, 1));
    final app = await _start(tester, lage);
    const monate = {4: 'April', 5: 'Mai', 6: 'Juni'};
    String referenz(int m) => 'EREF+20260${m}03SP SVWZ+Sparplan Tagesgeld';
    String eingang(int m) => 'Max Muster EREF+20260${m}03SP Sparplan Tagesgeld';

    for (final m in [4, 5, 6]) {
      await _lies(tester, app, 'Giro', [
        (_tag(2026, m, 3), 'Max Muster Sparrate ${monate[m]}', -250),
        (_tag(2026, m, 3), referenz(m), -150),
      ]);
      await _lies(tester, app, 'Tagesgeld', [
        (_tag(2026, m, 4), 'Max Muster Sparrate ${monate[m]}', 250),
        (_tag(2026, m, 4), eingang(m), 150),
      ]);
      if (m > 4) {
        expect(find.text(uebertraegeBand(4)), findsNothing);
        await _alleUebernehmen(tester, 4);
        continue;
      }
      expect(find.text(uebertraegeBand(4)), findsOneWidget);
      for (final (eingangstext, abgangstext) in [
        (eingang(4), referenz(4)),
        ('Max Muster Sparrate April', 'Max Muster Sparrate April'),
      ]) {
        await _tippe(
            tester,
            find
                .descendant(of: find.byType(Datentabelle), matching: find.text(eingangstext))
                .last);
        expect(_imDialog(find.text(hinweissatztext(Hinweissatz.nurBetragPasst))), findsOneWidget);
        await _ziel(tester, Uebertragsziel.sparrate);
        // Erst mit der Kategorie der Sparrate stehen die Kästchen da.
        expect(_kaestchen(tester), isEmpty);
        expect(_hauptknopf(tester).onPressed, isNull);
        await _waehle<String>(tester, 'Kategorie der Sparrate', _sparen);
        expect(_kaestchen(tester), {
          'Neues Stichwort „$abgangstext“: künftig Sparen & Vorsorge, Sparrate auf „Tagesgeld“':
              true,
          'Neues Stichwort „$eingangstext“: künftig Geld von „Giro“': true,
        });
        await _uebernimm(tester);
      }
    }

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      for (final m in [4, 5, 6]) ...[
        'Giro | 3.$m. | ${referenz(m)} | Ausgabe | Sparen & Vorsorge | 150.0 | Tagesgeld',
        'Giro | 3.$m. | Max Muster Sparrate ${monate[m]} | Ausgabe | Sparen & Vorsorge | 250.0 '
            '| Tagesgeld',
        'Tagesgeld | 4.$m. | ${eingang(m)} | Umbuchung (Zugang) | Umbuchung | 150.0 | Giro',
        'Tagesgeld | 4.$m. | Max Muster Sparrate ${monate[m]} | Umbuchung (Zugang) | Umbuchung '
            '| 250.0 | Giro',
      ],
    ]);
    expect(await _stichworte(tester, app), [
      'Max Muster Sparrate April | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      'Max Muster Sparrate April | Umbuchung | Giro | ganzer Text',
      '${referenz(4)} | Sparen & Vorsorge | Tagesgeld | ganzer Text',
      '${eingang(4)} | Umbuchung | Giro | ganzer Text',
    ]);
    expect(await _verlauf(tester, app), [
      'Giro | ${referenz(4)} | übernommen | Buchung',
      'Tagesgeld | ${eingang(4)} | übernommen | Buchung',
      'Giro | Max Muster Sparrate April | übernommen | Buchung',
      'Tagesgeld | Max Muster Sparrate April | übernommen | Buchung',
      for (final m in [5, 6]) ...[
        'Giro | Max Muster Sparrate ${monate[m]} | übernommen | Buchung',
        'Giro | ${referenz(m)} | übernommen | Buchung',
        'Tagesgeld | Max Muster Sparrate ${monate[m]} | übernommen | Buchung',
        'Tagesgeld | ${eingang(m)} | übernommen | Buchung',
      ],
    ]);
    _pruefeStaende(app, {'Giro': 1800, 'Tagesgeld': 2200});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Gutschrift hält keine Einnahme mehr zurück', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 6000, _tag(2026, 1, 1))
      ..stichwort('Lohn', 'Gehalt')
      ..stichwort('Gutschrift', 'Sonstiges');
    final app = await _start(tester, lage);

    await _lies(tester, app, 'Giro', [
      (_tag(2026, 4, 8), 'Gutschrift Übertrag Tagesgeld 0815', 1000),
      (_tag(2026, 4, 20), 'Gutschrift Retoure Zalando 4711', 23.50),
      (_tag(2026, 4, 27), 'Gutschrift Lohn 04/2026', 2600),
    ]);
    await _lies(
        tester, app, 'Tagesgeld', [(_tag(2026, 4, 8), 'Übertrag auf Referenzkonto', -1000)]);
    final retoure = (await _offen(tester, app))['Gutschrift Retoure Zalando 4711']!;
    expect(_stand(app).alle[retoure]!.halt, Halt.gleichesStichwort);
    await _oeffne(tester, 'Gutschrift Übertrag Tagesgeld 0815');
    expect(_imDialog(find.text(hinweissatztext(Hinweissatz.unsicher))), findsOneWidget);
    expect(_gewaehlt(tester), isNull);
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_kaestchen(tester),
        {'Neues Stichwort „Übertrag auf Referenzkonto“: künftig Umbuchung auf „Giro“': true});
    await _uebernimm(tester);
    // Die Retoure ist danach frei.
    expect(_stand(app).alle[retoure]!.halt, Halt.keiner);
    await _alleUebernehmen(tester, 2);

    for (final (m, text, betrag) in [
      (5, 'Gutschrift Pfandrückgabe Getränke Hoffmann', 8.25),
      (6, 'Gutschrift Reisekosten Mustermann GmbH 06/2026', 142.80),
    ]) {
      await _lies(tester, app, 'Giro', [
        (_tag(2026, m, 12), text, betrag),
        (_tag(2026, m, 27), 'Gutschrift Lohn 0$m/2026', 2600),
      ]);
      expect(find.text(uebertraegeBand(1)), findsNothing);
      await _alleUebernehmen(tester, 2);
    }

    expect(await _offen(tester, app), isEmpty);
    expect(await _buchungen(tester, app), [
      'Giro | 8.4. | Gutschrift Übertrag Tagesgeld 0815 | Umbuchung (Zugang) | Umbuchung | 1000.0 '
          '| Tagesgeld',
      'Tagesgeld | 8.4. | Übertrag auf Referenzkonto | Umbuchung (Abgang) | Umbuchung | 1000.0 '
          '| Giro',
      'Giro | 20.4. | Gutschrift Retoure Zalando 4711 | Einnahme | Sonstiges | 23.5 | null',
      'Giro | 27.4. | Gutschrift Lohn 04/2026 | Einnahme | Gehalt | 2600.0 | null',
      'Giro | 12.5. | Gutschrift Pfandrückgabe Getränke Hoffmann | Einnahme | Sonstiges | 8.25 '
          '| null',
      'Giro | 27.5. | Gutschrift Lohn 05/2026 | Einnahme | Gehalt | 2600.0 | null',
      'Giro | 12.6. | Gutschrift Reisekosten Mustermann GmbH 06/2026 | Einnahme | Sonstiges '
          '| 142.8 | null',
      'Giro | 27.6. | Gutschrift Lohn 06/2026 | Einnahme | Gehalt | 2600.0 | null',
    ]);
    expect(await _stichworte(tester, app), [
      'Übertrag auf Referenzkonto | Umbuchung | Giro | ganzer Text',
      'Lohn | Gehalt | null',
      'Gutschrift | Sonstiges | null',
    ]);
    expect(await _verlauf(tester, app), [
      'Tagesgeld | Übertrag auf Referenzkonto | übernommen | Buchung',
      'Giro | Gutschrift Übertrag Tagesgeld 0815 | übernommen | Buchung',
      'Giro | Gutschrift Retoure Zalando 4711 | übernommen | Buchung',
      'Giro | Gutschrift Lohn 04/2026 | übernommen | Buchung',
      'Giro | Gutschrift Pfandrückgabe Getränke Hoffmann | übernommen | Buchung',
      'Giro | Gutschrift Lohn 05/2026 | übernommen | Buchung',
      'Giro | Gutschrift Reisekosten Mustermann GmbH 06/2026 | übernommen | Buchung',
      'Giro | Gutschrift Lohn 06/2026 | übernommen | Buchung',
    ]);
    _pruefeStaende(app, {'Giro': 10974.55, 'Tagesgeld': 5000});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  group('bekannte Grenzen', () {
    testWidgets('veraltetes Stichwort auf der Abgangsseite: im ersten Monat leeres Kästchen mit '
        'Grund, die Schwesterzeilen bleiben Ausgabe', (tester) async {
      final lage = _Lage()
        ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 1, 1))
        ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 100, _tag(2026, 1, 1))
        ..stichwort('Haushaltsgeld', 'Lebensmittel');
      final app = await _start(tester, lage);

      await _lies(tester, app, 'Giro Jana', [
        for (final m in [4, 5, 6]) (_tag(2026, m, 1), 'Haushaltsgeld Gemeinschaftskonto', -400.0),
      ]);
      await _alleUebernehmen(tester, 3);
      await _lies(
          tester, app, 'Gemeinschaftskonto', [(_tag(2026, 4, 2), 'Jana Haushaltsgeld', 400)]);
      await _oeffne(tester, 'Jana Haushaltsgeld');
      expect(_gewaehlt(tester), isNull);
      await _ziel(tester, Uebertragsziel.umschichten);
      expect(_kaestchen(tester), {
        'Neues Stichwort „Haushaltsgeld Gemeinschaftskonto“: künftig Umbuchung auf '
            '„Gemeinschaftskonto“': false,
      });
      expect(_saetze(tester), [
        'Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders gebucht ist: Giro '
            'Jana 01.05. 400,00 € „Haushaltsgeld Gemeinschaftskonto“ und 1 weiterer. Ist dieser '
            'Umsatz auch ein Übertrag, setze den Haken trotzdem.',
      ]);
      await _uebernimm(tester);

      expect(await _offen(tester, app), isEmpty);
      expect(await _buchungen(tester, app), [
        'Giro Jana | 1.4. | Haushaltsgeld Gemeinschaftskonto | Umbuchung (Abgang) | Umbuchung '
            '| 400.0 | Gemeinschaftskonto | Ausgabe | Lebensmittel',
        'Gemeinschaftskonto | 2.4. | Jana Haushaltsgeld | Umbuchung (Zugang) | Umbuchung | 400.0 '
            '| Giro Jana',
        for (final m in [5, 6])
          'Giro Jana | 1.$m. | Haushaltsgeld Gemeinschaftskonto | Ausgabe | Lebensmittel | 400.0 '
              '| null',
      ]);
      expect(await _stichworte(tester, app), ['Haushaltsgeld | Lebensmittel | null']);
      _pruefeStaende(app, {'Giro Jana': 1800, 'Gemeinschaftskonto': 500});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('veraltetes Stichwort auf der Zugangsseite, zwei Zahler gleichen Betrags: '
        'mehrdeutiger Eintrag ohne Vorwahl im Sammeldialog', (tester) async {
      final lage = _Lage()
        ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 1500, _tag(2026, 1, 1))
        ..konto('Giro Tom', kontoartGirokonto, 900, _tag(2026, 4, 1))
        ..stichwort('Lohn', 'Gehalt')
        ..stichwort('Haushaltsgeld', 'Lebensmittel')
        ..stichwort('REWE', 'Lebensmittel');
      final app = await _start(tester, lage);

      await _lies(tester, app, 'Gemeinschaftskonto', [
        (_tag(2026, 4, 1), 'Tom Muster Haushaltsgeld', 600),
        (_tag(2026, 4, 1), 'Erika Muster Haushaltsgeld', 600),
        (_tag(2026, 4, 8), 'REWE Markt Musterstadt 4', -314),
      ]);
      await _lies(tester, app, 'Giro Tom', [
        (_tag(2026, 4, 1), 'Dauerauftrag Haushaltsgeld Gemeinschaftskonto', -600),
        (_tag(2026, 4, 27), 'Lohn 04/2026 Beispiel AG', 2400),
      ]);
      final offen = await _offen(tester, app);
      final paar = [
        offen['Tom Muster Haushaltsgeld']!,
        offen['Erika Muster Haushaltsgeld']!,
        offen['Dauerauftrag Haushaltsgeld Gemeinschaftskonto']!,
      ];
      expect([for (final id in paar) _stand(app).alle[id]!.halt],
          [Halt.mehrdeutig, Halt.mehrdeutig, Halt.mehrdeutig]);
      expect(find.text(uebertraegeBand(3)), findsOneWidget);
      await _sammeldialog(tester);
      expect([for (final id in paar) _sammelwahl(tester, id)], [null, null, null]);
      expect(_imSammeldialog(find.text(hinweissatztext(Hinweissatz.nichtEindeutig))),
          findsNWidgets(3));
      expect(_kaestchen(tester), isEmpty);
      await _tippe(tester, _imSammeldialog(find.text('Abbrechen')));
      expect(find.byType(UebertraegeDialog), findsNothing);

      expect(await _anzahlOffen(tester, app), 5);
      expect(await _buchungen(tester, app), isEmpty);
      expect(app.lauf.sicherungen, 0);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Sammeldialog wählt bei zwei fremden gleichen Beträgen Umschichten vor, mit '
        'Hinweis prüfe die Vorwahl', (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
        ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 4, 1))
        ..stichwort('PayPal', 'Sonstiges');
      final app = await _start(tester, lage);

      await _lies(tester, app, 'Giro', [
        (_tag(2026, 4, 10), 'PayPal Europe Kauf 4', -25),
        (_tag(2026, 5, 10), 'PayPal Europe Kauf 5', -25),
      ]);
      await _lies(tester, app, 'Visa', [
        (_tag(2026, 4, 10), 'Gutschrift Storno Shop', 25),
        (_tag(2026, 5, 10), 'Gutschrift Storno Shop', 25),
      ]);
      expect(find.text(uebertraegeBand(4)), findsOneWidget);
      await _sammeldialog(tester);
      final abgaenge = [
        for (final m in [4, 5])
          await _zeilenId(tester, app, 'PayPal Europe Kauf $m', _tag(2026, m, 10)),
      ];
      expect([for (final id in abgaenge) _sammelwahl(tester, id)],
          [Uebertragsziel.umschichten, Uebertragsziel.umschichten]);
      expect(_imSammeldialog(find.text(vorwahlPruefenText)), findsNWidgets(2));
      expect(_kaestchen(tester), {
        'Neues Stichwort „PayPal Europe Kauf 4“: künftig Umbuchung auf „Visa“': true,
        'Neues Stichwort „Gutschrift Storno Shop“: künftig Geld von „Giro“': true,
      });
      await _tippe(tester, _imSammeldialog(find.text('Abbrechen')));

      expect(await _anzahlOffen(tester, app), 4);
      expect(await _buchungen(tester, app), isEmpty);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Kästchen am Gruppenende nennt die Kategorie des ältesten Eintrags',
        (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
        ..stichwort('Sparplan', _sparen);
      for (final (m, kategorie) in [(1, 'Versicherungen'), (2, _sparen), (3, _sparen)]) {
        lage.buchung('Giro', _tag(2026, m, 3), 'Dauerauftrag Sparplan $m', buchungstypAusgabe,
            kategorie, 300);
      }
      final app = await _start(tester, lage);

      await _lies(tester, app, 'Tagesgeld', [
        for (final m in [1, 2, 3]) (_tag(2026, m, 4), 'Gutschrift Sparplan $m', 300.0),
      ]);
      await _sammeldialog(tester);
      final ids = (await _offen(tester, app)).values.toList();
      expect([for (final id in ids) _sammelwahl(tester, id)],
          [for (final _ in ids) Uebertragsziel.sparrate]);
      expect(_kaestchen(tester), {
        'Neues Stichwort „Dauerauftrag Sparplan 1“: künftig Versicherungen, Sparrate auf '
            '„Tagesgeld“': true,
      });
      await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(find.byType(UebertraegeDialog), findsNothing);

      expect(await _offen(tester, app), isEmpty);
      expect(await _buchungen(tester, app), [
        for (final (m, kategorie) in [(1, 'Versicherungen'), (2, _sparen), (3, _sparen)]) ...[
          'Giro | 3.$m. | Dauerauftrag Sparplan $m | Ausgabe | $kategorie | 300.0 | Tagesgeld',
          'Tagesgeld | 4.$m. | Gutschrift Sparplan $m | Umbuchung (Zugang) | Umbuchung | 300.0 '
              '| Giro',
        ],
      ]);
      expect(await _stichworte(tester, app), [
        'Dauerauftrag Sparplan 1 | Versicherungen | Tagesgeld | ganzer Text',
        'Sparplan | Sparen & Vorsorge | null',
      ]);
      _pruefeStaende(app, {'Giro': 1100, 'Tagesgeld': 5900});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('zwei Kästchen mit widersprechendem Ziel: der Mai wird übersprungen, Info-Band '
        'mit zwei Einträgen', (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
        ..stichwort('Sparplan', _sparen);
      final app = await _start(tester, lage);

      await _lies(tester, app, 'Giro', [
        for (final m in [4, 5, 6]) (_tag(2026, m, 3), 'Dauerauftrag Sparplan $m', -300.0),
      ]);
      await _lies(tester, app, 'Tagesgeld', [
        for (final m in [4, 5, 6]) (_tag(2026, m, 4), 'Gutschrift Sparplan $m', 300.0),
      ]);
      await _sammeldialog(tester);
      final offen = await _offen(tester, app);
      await _sammelziel(tester, offen['Dauerauftrag Sparplan 5']!, Uebertragsziel.umschichten);
      expect(_kaestchen(tester), {
        'Neues Stichwort „Dauerauftrag Sparplan 4“: künftig Sparen & Vorsorge, Sparrate auf '
            '„Tagesgeld“': true,
        'Neues Stichwort „Dauerauftrag Sparplan 5“: künftig Umbuchung auf „Tagesgeld“': true,
      });
      await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(_baender(tester), [uebersprungenText(2)]);
      await _tippe(tester, _imSammeldialog(find.text(schliessenText)));
      expect(app.lauf.sicherungen, 1);

      expect((await _offen(tester, app)).keys, unorderedEquals([
        for (final m in [5, 6]) ...['Dauerauftrag Sparplan $m', 'Gutschrift Sparplan $m'],
      ]));
      expect(await _buchungen(tester, app), [
        'Giro | 3.4. | Dauerauftrag Sparplan 4 | Ausgabe | Sparen & Vorsorge | 300.0 | Tagesgeld',
        'Tagesgeld | 4.4. | Gutschrift Sparplan 4 | Umbuchung (Zugang) | Umbuchung | 300.0 | Giro',
      ]);
      expect(await _stichworte(tester, app), [
        'Dauerauftrag Sparplan 4 | Sparen & Vorsorge | Tagesgeld | ganzer Text',
        'Sparplan | Sparen & Vorsorge | null',
      ]);
      _pruefeStaende(app, {'Giro': 1700, 'Tagesgeld': 5300});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Fenster-Zwilling einer fremden Zeile: Band bereits erfasst nennt die Buchung, '
        'Trotzdem übernehmen bucht', (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
        ..stichwort('Stadtwerke', 'Wohnen')
        ..buchung('Giro', _tag(2026, 7, 2), 'Übertrag Tagesgeld', buchungstypUmbuchungAbgang,
            buchungskategorieUmbuchung, 100,
            gegenkonto: 'Tagesgeld');
      final app = await _start(tester, lage);

      await _lies(tester, app, 'Giro', [(_tag(2026, 6, 28), 'Stadtwerke Abschlag Juni', -100)]);
      final id = (await _offen(tester, app))['Stadtwerke Abschlag Juni']!;
      final stand = _stand(app);
      expect(stand.alle[id]!.status, Importstatus.bereitsErfasst);
      await _oeffne(tester, 'Stadtwerke Abschlag Juni');
      final band = fensterZwillingBand(stand.lage, stand.alle[id]!);
      expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text, band);
      expect(band.replaceAll(RegExp('[\\u00a0\\u202f]'), ' '),
          'Gilt als bereits erfasst: Auf „Giro“ steht schon „Übertrag Tagesgeld“ vom 02.07. über '
          '100,00 € (Umbuchung mit „Tagesgeld“). Ist das ein anderer Umsatz, wähle „Trotzdem '
          'übernehmen“.');
      await _tippe(tester, _imDialog(find.text('Trotzdem übernehmen')));
      expect(find.byType(ImportbuchungDialog), findsNothing);

      expect(await _offen(tester, app), isEmpty);
      expect(await _buchungen(tester, app), [
        'Giro | 28.6. | Stadtwerke Abschlag Juni | Ausgabe | Wohnen | 100.0 | null',
        'Giro | 2.7. | Übertrag Tagesgeld | Umbuchung (Abgang) | Umbuchung | 100.0 | Tagesgeld',
      ]);
      expect(await _verlauf(tester, app),
          ['Giro | Stadtwerke Abschlag Juni | übernommen | Buchung']);
      _pruefeStaende(app, {'Giro': 1800, 'Tagesgeld': 5000});
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });

  group('Kein Übertrag an einer Abbuchung, deren Stichwort unter „Umbuchung“ ihr eigenes Konto '
      'nennt', () {
    const satz = 'Danach bucht die App diese Zeile wegen des Stichworts „Übertrag Rücklage“ als '
        'Umbuchung ohne Gegenkonto – sie zählt nicht als Ausgabe; „Gutschrift Rücklage“ auf '
        '„Giro“ bleibt, wie es ist. Soll sie Ausgabe sein, wähle in der Zeile selbst eine '
        'Kategorie.';

    /// Giro und Tagesgeld, das Stichwort „Übertrag Rücklage“ unter „Umbuchung“
    /// mit dem Tagesgeld; auf dem Tagesgeld die Abbuchung, auf dem Giro einen
    /// Tag später der gleich hohe Eingang ohne Stichwort. Liefert die id der
    /// Abbuchung.
    Future<(_App, int)> starte(WidgetTester tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
        ..stichwort('Übertrag Rücklage', buchungskategorieUmbuchung, gegenkonto: 'Tagesgeld');
      final app = await _start(tester, lage);
      await _lies(
          tester, app, 'Tagesgeld', [(_tag(2026, 3, 10), 'Übertrag Rücklage zurück', -100)]);
      await _lies(tester, app, 'Giro', [(_tag(2026, 3, 11), 'Gutschrift Rücklage', 100)]);
      final id = (await _offen(tester, app))['Übertrag Rücklage zurück']!;
      final z = _stand(app).alle[id]!;
      expect((z.typ, z.gegenkontoId, z.halt), (buchungstypUmbuchungAbgang, null, Halt.moeglich));
      return (app, id);
    }

    /// Nach „Kein Übertrag“: Die Zeile merkt sich „ausdrücklich kein
    /// Gegenkonto“, die Einordnung bucht sie still als Umbuchung ohne
    /// Gegenkonto, und „1 übernehmen“ legt genau diese Buchung an.
    Future<void> pruefeUebernahme(WidgetTester tester, _App app, int id) async {
      expect((await _zeile(tester, app, 'Übertrag Rücklage zurück')).gegenkontoManuell,
          gegenkontoKeines);
      final z = _stand(app).alle[id]!;
      expect((z.stufe, z.typ, z.gegenkontoId, z.halt),
          (5, buchungstypUmbuchungAbgang, null, Halt.keiner));
      await _alleUebernehmen(tester, 1);
      expect(await _buchungen(tester, app), [
        'Tagesgeld | 10.3. | Übertrag Rücklage zurück | Umbuchung (Abgang) | Umbuchung | 100.0 '
            '| null',
      ]);
      expect((await _offen(tester, app)).keys, ['Gutschrift Rücklage']);
      _pruefeStaende(app, {'Giro': 2000, 'Tagesgeld': 4900});
    }

    testWidgets('im Zeilendialog: der Satz unter der Wahl sagt die Umbuchung, übernommen steht '
        'sie ohne Gegenkonto im Haushaltsbuch', (tester) async {
      final (app, id) = await starte(tester);
      await _oeffne(tester, 'Übertrag Rücklage zurück');
      await _ziel(tester, Uebertragsziel.keinUebertrag);
      expect(_gewaehlt(tester), Uebertragsziel.keinUebertrag);
      expect(_imDialog(find.text(satz)), findsOneWidget);
      expect(
          _imDialog(find.textContaining('wie eine normale Einnahme oder Ausgabe')), findsNothing);
      // Der Text der Wahl bleibt.
      expect(_imDialog(find.text('Kein Übertrag – normal buchen')), findsOneWidget);
      await _uebernimm(tester);
      await pruefeUebernahme(tester, app, id);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('in „Überträge prüfen“: derselbe Satz am Eintrag, übernommen steht die Umbuchung '
        'ohne Gegenkonto im Haushaltsbuch', (tester) async {
      final (app, id) = await starte(tester);
      await _sammeldialog(tester);
      await _sammelziel(tester, id, Uebertragsziel.keinUebertrag);
      expect(
          find.descendant(
              of: find.byKey(ValueKey(('uebertrag', id))), matching: find.text(satz)),
          findsOneWidget);
      await _tippe(tester, _imSammeldialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(find.byType(UebertraegeDialog), findsNothing);
      await pruefeUebernahme(tester, app, id);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });
}
