import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart' show euroMitVorzeichen;
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/uebertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchungstexte.dart' show kartenabrechnungText;
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart' show belegquellenProvider;
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart' show festhaltetext;
import 'package:finanzplanung/ui/widgets/status_chip.dart' show StatusTyp;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;

const _kennzeichen = 'Gegenbuchung fehlt';
const _sparen = 'Sparen & Vorsorge';
const _abgang = buchungstypUmbuchungAbgang;
const _zugang = buchungstypUmbuchungZugang;
const _umbuchung = buchungskategorieUmbuchung;

/// Konten, Stichwörter, Jahre und Buchungen eines Falls, von Hand angelegt.
/// Das erste Konto ist das, das jede neue Datenbank mitbringt.
class _Lage {
  final konten = <String, int>{};
  final _schritte = <Future<void> Function(AppDatenbank db)>[];
  var _stichworte = 0;

  int operator [](String konto) => konten[konto]!;

  void konto(String name, String art, double stand, DateTime am, {DateTime? geschlossen}) {
    final erstes = konten.isEmpty;
    konten[name] = konten.length + 1;
    _schritte.add((db) async {
      final werte = KontenCompanion(
        name: Value(name),
        art: Value(art),
        anfangsstand: Value(stand),
        anfangsstandAm: Value(am),
        geschlossenAm: Value(geschlossen),
        position: Value(konten[name]!),
      );
      if (erstes) {
        await (db.update(db.konten)..where((k) => k.id.equals(1))).write(werte);
      } else {
        await db.into(db.konten).insert(werte);
      }
    });
  }

  void stichwort(String wort, String kategorie, {String? gegenkonto}) {
    final position = ++_stichworte;
    _schritte.add((db) => db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: position,
          stichwort: wort,
          kategorie: kategorie,
          gegenkontoId: Value(gegenkonto == null ? null : konten[gegenkonto]),
        )));
  }

  /// Ein abgeschlossenes Jahr.
  void abgeschlossen(int jahr) {
    _schritte.add((db) => db.into(db.jahre).insert(JahreCompanion.insert(
        jahr: Value(jahr), einnahmen: 0, ausgaben: 0, gesamtvermoegen: 0, schulden: 0)));
  }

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

  void abgleich(String konto, DateTime datum, double stand) {
    _schritte.add((db) => db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
        kontoId: konten[konto]!, datum: datum, kontostand: stand)));
  }

  void abgang(String konto, DateTime datum, String text, double betrag, String gegenkonto) =>
      buchung(konto, datum, text, _abgang, _umbuchung, betrag, gegenkonto: gegenkonto);

  void zugang(String konto, DateTime datum, String text, double betrag, String gegenkonto) =>
      buchung(konto, datum, text, _zugang, _umbuchung, betrag, gegenkonto: gegenkonto);

  void ausgabe(String konto, DateTime datum, String text, String kategorie, double betrag,
          {String? gegenkonto}) =>
      buchung(konto, datum, text, buchungstypAusgabe, kategorie, betrag, gegenkonto: gegenkonto);

  Future<void> anlegen(AppDatenbank db) async {
    await db.delete(db.stichworte).go();
    for (final s in _schritte) {
      await s(db);
    }
  }
}

typedef _App = ({AppDatenbank db, ProviderContainer container, _Lage lage});

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Startet die App mit [lage] bei 1100 × 700 und zeigt das ganze Jahr im
/// Haushaltsbuch.
Future<_App> _start(WidgetTester tester, _Lage lage,
    {List<Override> ueberschreiben = const []}) async {
  final db = await starteApp(tester, vorbereiten: lage.anlegen, ueberschreiben: ueberschreiben);
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  await _tippe(
      tester, find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')));
  await _tippe(tester, find.text('Ganzes Jahr'));
  final container = ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));
  // Die Stände bleiben gelesen, auch wenn keine Ansicht sie zeigt.
  container.listen(kontostaendeProvider, (_, _) {});
  await tester.pumpAndSettle();
  return (db: db, container: container, lage: lage);
}

Future<void> _suche(WidgetTester tester, String text) async {
  await tester.enterText(find.widgetWithText(TextField, 'Buchung oder Kategorie suchen'), text);
  await tester.pumpAndSettle();
}

/// Die Zeile der Buchung [text] am [tag] in der Tabelle.
Finder _zeile(String text, DateTime tag) => find
    .ancestor(of: find.text(text), matching: find.byType(InkWell))
    .evaluate()
    .where((e) => find
        .descendant(of: find.byWidget(e.widget), matching: find.text(_kurz(tag)))
        .evaluate()
        .isNotEmpty)
    .map((e) => find.byWidget(e.widget))
    .first;

String _kurz(DateTime tag) =>
    '${tag.day.toString().padLeft(2, '0')}.${tag.month.toString().padLeft(2, '0')}.${tag.year}';

/// Ob die Buchung [text] am [tag] das Kennzeichen zeigt.
Future<bool> _hatKennzeichen(WidgetTester tester, String text, DateTime tag) async {
  await _suche(tester, text);
  return find
      .descendant(of: _zeile(text, tag), matching: find.text(_kennzeichen))
      .evaluate()
      .isNotEmpty;
}

/// Klickt auf das Kennzeichen der Buchung [text] am [tag].
Future<void> _oeffne(WidgetTester tester, String text, DateTime tag) async {
  await _suche(tester, text);
  await _tippe(tester, find.descendant(of: _zeile(text, tag), matching: find.text(_kennzeichen)));
  expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
}

Finder _imDialog(Finder f) =>
    find.descendant(of: find.byType(GegenbuchungFehltDialog), matching: f);

String _n(String s) => s.replaceAll(RegExp('[  ]'), ' ');

Finder _text(String wortlaut) => _imDialog(find.byWidgetPredicate(
    (w) => w is Text && w.data != null && _n(w.data!) == wortlaut,
    description: 'Text „$wortlaut“'));

Future<void> _waehle(WidgetTester tester, String titel) => _tippe(tester, _text(titel));

/// Hakt das Kästchen für die weiteren Buchungen an.
Future<void> _weitere(WidgetTester tester) =>
    _tippe(tester, _imDialog(find.byType(CheckboxListTile)));

Future<void> _datum(WidgetTester tester, String gegenkonto, String datum) async {
  await tester.enterText(
      _imDialog(find.widgetWithText(TextFormField, 'Datum auf „$gegenkonto“')), datum);
  await tester.pumpAndSettle();
}

bool _frei(WidgetTester tester) =>
    tester.widget<FilledButton>(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')))
        .onPressed !=
    null;

Future<void> _uebernimm(WidgetTester tester) async {
  await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
  expect(find.byType(GegenbuchungFehltDialog), findsNothing);
}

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
        _kurz(b.datum),
        b.beschreibung,
        b.typ,
        b.kategorie,
        b.betrag,
        _name(app, b.gegenkontoId) ?? '',
        if (b.vorherTyp != null || b.vorherKategorie != null) ...[b.vorherTyp, b.vorherKategorie],
      ].join(' | '),
  ];
}

Future<List<String>> _stichworte(WidgetTester tester, _App app) async {
  final alle = (await tester.runAsync(() => app.db.select(app.db.stichworte).get()))!
    ..sort((a, b) => a.position.compareTo(b.position));
  return [
    for (final s in alle)
      [
        s.stichwort,
        s.kategorie,
        _name(app, s.gegenkontoId) ?? '',
        if (s.nurText == true) 'ganzer Text',
      ].join(' | '),
  ];
}

/// Prüft den Stand jedes Kontos am Stichtag auf den Cent.
void _pruefeStaende(_App app, Map<String, double> erwartet) {
  final staende = app.container.read(kontostaendeProvider).requireValue;
  expect(app.lage.konten.keys, erwartet.keys);
  for (final MapEntry(:key, :value) in erwartet.entries) {
    expect(staende[app.lage[key]]!.standHeute, closeTo(value, 0.005), reason: key);
  }
}

/// Die Zahl der Buchungen, denen die Gegenbuchung fehlt.
int _fehlend(_App app) =>
    app.container.read(gegenbuchungslageProvider).requireValue.fehlend.length;

List<Umbuchungspaar> _paare(_App app) =>
    app.container.read(gegenbuchungslageProvider).requireValue.paare;

/// Wechselt in den Kontoimport, liest einen Auszug von [konto] ein,
/// übernimmt alle Zeilen, die ohne Frage übernommen werden können, und kehrt
/// ins Haushaltsbuch zurück. Gibt die Zeilen zurück, die offen blieben, mit
/// ihrem Status.
Future<Map<String, Importstatus>> _lies(
    WidgetTester tester, _App app, String konto, List<(DateTime, String, double)> umsaetze) async {
  await _tippe(tester, find.widgetWithText(OutlinedButton, 'Kontoimport'));
  final tage = [for (final u in umsaetze) u.$1]..sort();
  await tester.runAsync(() => KontoimportRepository(app.db).dateiEinlesen(
        kontoId: app.lage[konto],
        lauf: ImportlaeufeCompanion.insert(
          kontoId: app.lage[konto],
          dateiname: Value('$konto.csv'),
          eingelesenAm: testStichtag,
          von: _tag(tage.first.year, tage.first.month),
          bis: _tag(tage.last.year, tage.last.month + 1, 0),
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
  final knopf = find.textContaining(RegExp(r'^\d+ übernehmen$'));
  if (knopf.evaluate().isNotEmpty) await _tippe(tester, knopf);
  final alle = app.container.read(einordnungProvider).requireValue;
  final zeilen = (await tester.runAsync(() => app.db.select(app.db.importzeilen).get()))!;
  await _tippe(tester, find.byIcon(Icons.chevron_left).first);
  return {for (final z in zeilen) z.verwendungszweck: alle[z.id]!.status};
}

/// Öffnet über „Buchung bearbeiten …“ den Buchungsdialog und stellt das
/// Gegenkonto auf [gegenkonto].
Future<void> _gegenkontoAendern(
    WidgetTester tester, String text, DateTime tag, String gegenkonto) async {
  await _oeffne(tester, text, tag);
  await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Buchung bearbeiten …')));
  final dialog = find.byType(BuchungDialog);
  expect(dialog, findsOneWidget);
  await _tippe(tester,
      find.descendant(
          of: dialog,
          matching: find.widgetWithText(DropdownButtonFormField<int>, 'Gegenkonto')));
  await _tippe(tester, find.text(gegenkonto).last);
  // Ein anderes Gegenkonto an einer Umbuchung bietet kein Stichwort an; das
  // einzige Kästchen ist „Gegenbuchung anlegen“. Der Nutzer lässt es hier
  // aus und klärt die Gegenbuchung danach am Kennzeichen.
  expect(find.descendant(of: dialog, matching: find.byType(Kaestchenzeile)), findsNothing);
  final kaestchen = find.descendant(of: dialog, matching: find.byType(CheckboxListTile));
  expect(kaestchen, findsOneWidget);
  expect(find.descendant(of: kaestchen, matching: find.text('Gegenbuchung anlegen')),
      findsOneWidget);
  expect(tester.widget<CheckboxListTile>(kaestchen).value, isTrue);
  await _tippe(tester, kaestchen);
  await _tippe(tester, find.descendant(of: dialog, matching: find.text('Speichern')));
  expect(dialog, findsNothing);
}

/// Ein Repository, dessen Schreiben scheitert.
class _Kaputt extends UebertraegeRepository {
  _Kaputt(super.db);

  var versuche = 0;

  @override
  Future<void> gegenkontoLeeren(int buchungId) async {
    versuche++;
    throw StateError('Platte voll');
  }
}

/// Ein Repository, dessen Schreiben wartet, bis [halt] erfüllt ist, und dann
/// nichts schreibt.
class _Wartend extends UebertraegeRepository {
  _Wartend(super.db);

  final halt = Completer<void>();

  @override
  Future<void> gegenkontoLeeren(int buchungId) => halt.future;
}

/// Hält das Schreiben an, bis [frei] fertig ist, und schreibt dann.
class _Langsam extends UebertraegeRepository {
  _Langsam(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> gegenbuchungenAnlegen(List<NeueGegenbuchung> neue) async {
    await frei.future;
    await super.gegenbuchungenAnlegen(neue);
  }
}

void main() {
  testWidgets('Kartenabrechnung einmal von Hand umgestellt, Gegenbuchungen für alle drei Monate',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -300, _tag(2026, 1, 1))
      ..ausgabe('Visa', _tag(2026, 4, 10), 'Supermarkt April', 'Lebensmittel', 300)
      ..ausgabe('Visa', _tag(2026, 5, 10), 'Supermarkt Mai', 'Lebensmittel', 335)
      ..ausgabe('Visa', _tag(2026, 6, 10), 'Supermarkt Juni', 'Lebensmittel', 280)
      ..abgang('Giro', _tag(2026, 4, 25), 'VISA Abrechnung 04', 300, 'Visa')
      ..abgang('Giro', _tag(2026, 5, 25), 'VISA Abrechnung 05', 335, 'Visa')
      ..abgang('Giro', _tag(2026, 6, 25), 'VISA Abrechnung 06', 280, 'Visa');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 3);

    await _oeffne(tester, 'VISA Abrechnung 04', _tag(2026, 4, 25));
    await _waehle(tester, 'Das Geld kam auf „Visa“ an – Eingang dort eintragen');
    await _weitere(tester);
    await _uebernimm(tester);
    expect(find.text('3 Gegenbuchungen angelegt.'), findsOneWidget);

    expect(_fehlend(app), 0);
    expect(await _hatKennzeichen(tester, 'VISA Abrechnung 04', _tag(2026, 4, 25)), isFalse);
    expect(
        (await _buchungen(tester, app))
            .where((b) => b.startsWith('Visa | ') && b.contains('VISA')),
        [
          'Visa | 25.04.2026 | VISA Abrechnung 04 | $_zugang | $_umbuchung | 300.0 | Giro',
          'Visa | 25.05.2026 | VISA Abrechnung 05 | $_zugang | $_umbuchung | 335.0 | Giro',
          'Visa | 25.06.2026 | VISA Abrechnung 06 | $_zugang | $_umbuchung | 280.0 | Giro',
        ]);
    _pruefeStaende(app, {'Giro': 1085, 'Visa': -300});
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  group('Warnbänder beim Anlegen', () {
    const festgehalten = (jahre: [2025, 2026], staende: <DateTime>[]);

    /// Giro bis 31.03.2026 abgestimmt; auf dem Tagesgeld zwei Eingänge von
    /// Giro ohne Abbuchung, am 10.01. und am 15.03.2026.
    _Lage sparplan() => _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1))
      ..abgleich('Giro', _tag(2026, 3, 31), 2500)
      ..zugang('Tagesgeld', _tag(2026, 1, 10), 'Sparplan Januar', 50, 'Giro')
      ..zugang('Tagesgeld', _tag(2026, 3, 15), 'Sparplan', 100, 'Giro');

    /// Die Bänder im Dialog; jedes muss eine Warnung sein.
    List<String> baender(WidgetTester tester) => [
          for (final b in tester.widgetList<Hinweisband>(_imDialog(find.byType(Hinweisband))))
            b.typ == StatusTyp.warnung ? _n(b.text) : 'keine Warnung: ${b.text}',
        ];

    String abgleich(String ab, double betrag) =>
        'Das Konto „Giro“ ist bis 31.03.2026 abgestimmt. Diese Änderung verschiebt seinen Stand '
        'ab dem $ab um ${_n(euroMitVorzeichen(betrag))}; die Abgleiche danach weichen dann ab.';

    String archiv(List<DateTime> daten) =>
        _n(festhaltetext(daten: daten, restschuld: false, festgehalten: festgehalten)!);

    testWidgets('abgeschlossenes Jahr nur bei Sparrate, Abgleich je Gegenbuchung', (tester) async {
      final app = await _start(tester, sparplan(),
          ueberschreiben: [festgehaltenProvider.overrideWithValue(festgehalten)]);

      await _oeffne(tester, 'Sparplan', _tag(2026, 3, 15));
      expect(baender(tester), isEmpty);
      await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
      expect(baender(tester), [abgleich('15.03.2026', -100)]);

      await _waehle(tester, 'Sparrate – bleibt Ausgabe');
      await _tippe(tester, _imDialog(find.byType(DropdownButtonFormField<String>)));
      await _tippe(tester, find.text(_sparen).last);
      expect(baender(tester), [abgleich('15.03.2026', -100), archiv([_tag(2026, 3, 15)])]);
      // Unter dem Datumsfeld und dem Kästchen.
      final band = tester.getTopLeft(_imDialog(find.byType(Hinweisband)).first).dy;
      expect(band, greaterThan(tester.getTopLeft(_imDialog(find.byType(CheckboxListTile))).dy));
      expect(band, greaterThan(tester.getTopLeft(_imDialog(find.byType(TextFormField))).dy));

      // Mit dem Kästchen auch für die weitere Buchung.
      await _weitere(tester);
      expect(baender(tester), [
        abgleich('10.01.2026', -150),
        archiv([_tag(2026, 3, 15), _tag(2026, 1, 10)]),
      ]);

      // Umschichten zählt nicht als Ausgabe: nur der Abgleich.
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(baender(tester), [abgleich('10.01.2026', -150)]);

      // Die Bänder folgen dem Datum und dem Kästchen.
      await _weitere(tester);
      await _datum(tester, 'Giro', '20.03.2026');
      expect(baender(tester), [abgleich('20.03.2026', -100)]);
      await _datum(tester, 'Giro', '05.04.2026');
      expect(baender(tester), isEmpty);
      await _datum(tester, 'Giro', '15.03.2026');
      expect(_frei(tester), isTrue);
      await _uebernimm(tester);
      expect(_fehlend(app), 1);

      // Die übrigen Wege ändern keine Zahl und zeigen kein Band.
      await _oeffne(tester, 'Sparplan Januar', _tag(2026, 1, 10));
      await _waehle(tester, 'Es ging vor dem 01.01.2026 von „Giro“ ab – vor deinem Anfangsstand');
      expect(baender(tester), isEmpty);
      await _waehle(tester, 'Es kam nie von dort (z. B. Rücklastschrift)');
      expect(baender(tester), isEmpty);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Kontostände mit Fehler: nur Band zum Jahr, Übernehmen frei', (tester) async {
      final app = await _start(tester, sparplan(), ueberschreiben: [
        festgehaltenProvider.overrideWithValue(festgehalten),
        kontostaendeProvider.overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
      ]);
      await _oeffne(tester, 'Sparplan', _tag(2026, 3, 15));
      await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(baender(tester), isEmpty);
      expect(_frei(tester), isTrue);
      // Das Band zum abgeschlossenen Jahr hängt nicht an den Kontoständen.
      await _waehle(tester, 'Sparrate – bleibt Ausgabe');
      await _tippe(tester, _imDialog(find.byType(DropdownButtonFormField<String>)));
      await _tippe(tester, find.text(_sparen).last);
      expect(baender(tester), [archiv([_tag(2026, 3, 15)])]);
      expect(_frei(tester), isTrue);
      await _uebernimm(tester);
      expect(_fehlend(app), 1);
      await beendeApp(tester);
    });

    testWidgets('Kontostände laden nach: nur Band zum Jahr, Übernehmen frei', (tester) async {
      final app = await _start(tester, sparplan(), ueberschreiben: [
        festgehaltenProvider.overrideWithValue(festgehalten),
        kontostaendeLadenProvider.overrideWithValue(true),
      ]);
      await _oeffne(tester, 'Sparplan', _tag(2026, 3, 15));
      await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(baender(tester), isEmpty);
      expect(_frei(tester), isTrue);
      // Das Band zum abgeschlossenen Jahr hängt nicht an den Kontoständen.
      await _waehle(tester, 'Sparrate – bleibt Ausgabe');
      await _tippe(tester, _imDialog(find.byType(DropdownButtonFormField<String>)));
      await _tippe(tester, find.text(_sparen).last);
      expect(baender(tester), [archiv([_tag(2026, 3, 15)])]);
      expect(_frei(tester), isTrue);
      await _uebernimm(tester);
      expect(_fehlend(app), 1);
      await beendeApp(tester);
    });
  });

  testWidgets('Kartenausgleich vor dem Anfangsstand', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 1, 1))
      ..ausgabe('Visa', _tag(2026, 1, 12), 'Supermarkt', 'Lebensmittel', 120)
      ..ausgabe('Visa', _tag(2026, 1, 20), 'Tankstelle', 'Mobilität', 90)
      ..abgang('Giro', _tag(2026, 1, 5), 'VISA Ausgleich Dezember', 300, 'Visa')
      ..abgang('Giro', _tag(2026, 2, 5), 'VISA Ausgleich Januar', 210, 'Visa')
      ..zugang('Visa', _tag(2026, 2, 6), 'Zahlung erhalten', 210, 'Giro');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 1);

    await _oeffne(tester, 'VISA Ausgleich Dezember', _tag(2026, 1, 5));
    await _waehle(tester, 'Es kam vor dem 01.01.2026 auf „Visa“ an – vor deinem Anfangsstand');
    await _uebernimm(tester);
    expect(find.text('Gegenbuchung angelegt.'), findsOneWidget);

    expect(_fehlend(app), 0);
    expect(await _hatKennzeichen(tester, 'VISA Ausgleich Dezember', _tag(2026, 1, 5)), isFalse);
    final neu = (await tester.runAsync(() => app.db.select(app.db.buchungen).get()))!
        .singleWhere((b) => b.datum == _tag(2025, 12, 31));
    expect(neu.kontoId, lage['Visa']);
    expect(neu.gegenkontoId, lage['Giro']);
    expect(neu.typ, _zugang);
    expect(neu.betrag, 300);
    expect(neu.vorherTyp, isNull);
    expect(neu.vorherKategorie, isNull);
    expect(await tester.runAsync(() => app.db.select(app.db.importverlauf).get()), isEmpty);
    _pruefeStaende(app, {'Giro': 2490, 'Visa': 0});
    await beendeApp(tester);
  });

  testWidgets('Rücklastschrift: Gegenkonto entfernen', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3100, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..ausgabe('Giro', _tag(2026, 4, 3), 'Lastschrift Sparplan', _sparen, 300,
          gegenkonto: 'Tagesgeld')
      ..buchung('Giro', _tag(2026, 4, 9), 'Rücklastschrift Sparplan', buchungstypErstattung,
          _sparen, 300);
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Lastschrift Sparplan', _tag(2026, 4, 3));
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');
    await _uebernimm(tester);
    expect(find.text('Gegenkonto entfernt.'), findsOneWidget);

    expect(_fehlend(app), 0);
    expect(await _buchungen(tester, app), [
      'Giro | 03.04.2026 | Lastschrift Sparplan | Ausgabe | $_sparen | 300.0 | ',
      'Giro | 09.04.2026 | Rücklastschrift Sparplan | Erstattung | $_sparen | 300.0 | ',
    ]);
    _pruefeStaende(app, {'Giro': 3100, 'Tagesgeld': 5000});
    await beendeApp(tester);
  });

  testWidgets('nie eingelesenes Konto: drei Gegenbuchungen auf einmal', (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 150, _tag(2026, 1, 1))
      ..konto('Giro Tom', kontoartGirokonto, 1800, _tag(2026, 1, 1));
    for (final monat in [4, 5, 6]) {
      lage
        ..abgang('Giro Jana', _tag(2026, monat, 1), 'Haushaltsgeld', 400, 'Gemeinschaftskonto')
        ..zugang('Gemeinschaftskonto', _tag(2026, monat, 2), 'Jana Muster Haushaltsgeld', 400,
            'Giro Jana')
        ..zugang('Gemeinschaftskonto', _tag(2026, monat, 3), 'Tom Muster Haushaltsgeld', 400,
            'Giro Tom')
        ..ausgabe('Gemeinschaftskonto', _tag(2026, monat, 20), 'Wocheneinkäufe', 'Lebensmittel',
            760);
    }
    final app = await _start(tester, lage);
    expect(_fehlend(app), 3);

    await _oeffne(tester, 'Tom Muster Haushaltsgeld', _tag(2026, 4, 3));
    await _waehle(tester, 'Das Geld kam von „Giro Tom“ – Abbuchung dort eintragen');
    await _weitere(tester);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro Tom')), [
      for (final monat in ['04', '05', '06'])
        'Giro Tom | 03.$monat.2026 | Tom Muster Haushaltsgeld | $_abgang | $_umbuchung | 400.0 '
            '| Gemeinschaftskonto',
    ]);
    _pruefeStaende(app, {'Giro Jana': 1800, 'Gemeinschaftskonto': 270, 'Giro Tom': 600});
    await beendeApp(tester);
  });

  testWidgets('Kartenausgleich nach elf Tagen mit vorhandenem Umsatz verbinden', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -200, _tag(2026, 4, 1))
      ..stichwort('Kreditkarte', 'Sonstiges');
    for (final (monat, betrag, einkauf) in [
      (4, 200.0, 150.0),
      (5, 150.0, 180.0),
      (6, 180.0, 120.0),
    ]) {
      lage
        ..ausgabe('Giro', _tag(2026, monat, 15), 'Kreditkarte Visa Abrechnung', 'Sonstiges', betrag)
        ..zugang('Visa', _tag(2026, monat, 4), 'Zahlung erhalten Danke', betrag, 'Giro')
        ..ausgabe('Visa', _tag(2026, monat, 8), 'Supermarkt', 'Lebensmittel', einkauf);
    }
    final app = await _start(tester, lage);
    expect(_fehlend(app), 3);

    for (final (monat, angehakt) in [(4, false), (5, false), (6, true)]) {
      await _oeffne(tester, 'Zahlung erhalten Danke', _tag(2026, monat, 4));
      await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
      final kaestchen = tester.widget<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)));
      expect(kaestchen.angehakt, angehakt, reason: 'Monat $monat');
      await _uebernimm(tester);
      expect(find.text('Verbunden.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro')), [
      for (final (monat, betrag) in [('04', 200.0), ('05', 150.0), ('06', 180.0)])
        'Giro | 15.$monat.2026 | Kreditkarte Visa Abrechnung | $_abgang | $_umbuchung | $betrag '
            '| Visa | Ausgabe | Sonstiges',
    ]);
    expect(await _stichworte(tester, app), [
      'Kreditkarte Visa Abrechnung | $_umbuchung | Visa | ganzer Text',
      'Kreditkarte | Sonstiges | ',
    ]);
    expect(_paare(app).where((p) => p.weit), hasLength(3));
    _pruefeStaende(app, {'Giro': 2470, 'Visa': -120});
    await beendeApp(tester);
  });

  testWidgets('Gegenbuchung mit eigenem Datum und eine weitere Entnahme in Gegenrichtung',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 4000, _tag(2026, 1, 1))
      ..stichwort('Dauerauftrag Tagesgeld', _sparen, gegenkonto: 'Tagesgeld')
      ..stichwort('Tagesgeld', _sparen);
    for (final monat in [4, 5, 6]) {
      lage.ausgabe('Giro', _tag(2026, monat, 3), 'Dauerauftrag Tagesgeld', _sparen, 300,
          gegenkonto: 'Tagesgeld');
    }
    lage
      ..zugang('Tagesgeld', _tag(2026, 4, 4), 'Gutschrift Sparplan 4', 300, 'Giro')
      ..zugang('Tagesgeld', _tag(2026, 5, 4), 'Gutschrift Sparplan 5', 300, 'Giro')
      ..zugang('Giro', _tag(2026, 6, 1), 'Gutschrift Übertrag Tagesgeld', 1000, 'Tagesgeld');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 2);

    await _oeffne(tester, 'Dauerauftrag Tagesgeld', _tag(2026, 6, 3));
    await _waehle(tester, 'Das Geld kam auf „Tagesgeld“ an – Eingang dort eintragen');
    await _datum(tester, 'Tagesgeld', '04.06.2026');
    expect(
        _text('Auch für die eine weitere Buchung mit Gegenkonto „Tagesgeld“, der die '
            'Gegenbuchung fehlt – mit ihrem eigenen Datum'),
        findsOneWidget);
    await _weitere(tester);
    await _uebernimm(tester);
    expect(find.text('2 Gegenbuchungen angelegt.'), findsOneWidget);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.contains('.06.2026')), [
      'Giro | 01.06.2026 | Gutschrift Übertrag Tagesgeld | $_zugang | $_umbuchung | 1000.0 '
          '| Tagesgeld',
      'Tagesgeld | 01.06.2026 | Gutschrift Übertrag Tagesgeld | $_abgang | $_umbuchung | 1000.0 '
          '| Giro',
      'Giro | 03.06.2026 | Dauerauftrag Tagesgeld | Ausgabe | $_sparen | 300.0 | Tagesgeld',
      'Tagesgeld | 04.06.2026 | Dauerauftrag Tagesgeld | $_zugang | $_umbuchung | 300.0 | Giro',
    ]);
    _pruefeStaende(app, {'Giro': 2600, 'Tagesgeld': 3900});
    await beendeApp(tester);
  });

  testWidgets('Zahler nie eingelesen: Gegenbuchungen für drei Monate über das Kästchen',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro Jana', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Giro Tom', kontoartGirokonto, 1500, _tag(2026, 1, 1))
      ..konto('Gemeinschaftskonto', kontoartGemeinschaftskonto, 100, _tag(2026, 1, 1))
      ..stichwort('Tom Haushaltsgeld', _umbuchung, gegenkonto: 'Giro Tom');
    for (final monat in [4, 5, 6]) {
      lage
        ..zugang('Gemeinschaftskonto', _tag(2026, monat, 2), 'Tom Haushaltsgeld', 400, 'Giro Tom')
        ..ausgabe('Gemeinschaftskonto', _tag(2026, monat, 12), 'Wocheneinkäufe', 'Lebensmittel',
            380);
    }
    final app = await _start(tester, lage);

    // Vom mittleren Monat aus: die beiden anderen mit ihrem eigenen Datum.
    await _oeffne(tester, 'Tom Haushaltsgeld', _tag(2026, 5, 2));
    await _waehle(tester, 'Das Geld kam von „Giro Tom“ – Abbuchung dort eintragen');
    expect(
        _text('Auch für die 2 weiteren Buchungen mit Gegenkonto „Giro Tom“, denen die '
            'Gegenbuchung fehlt – jede mit ihrem eigenen Datum'),
        findsOneWidget);
    await _weitere(tester);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro Tom')), [
      for (final monat in ['04', '05', '06'])
        'Giro Tom | 02.$monat.2026 | Tom Haushaltsgeld | $_abgang | $_umbuchung | 400.0 '
            '| Gemeinschaftskonto',
    ]);
    _pruefeStaende(app, {'Giro Jana': 3000, 'Giro Tom': 300, 'Gemeinschaftskonto': 160});
    await beendeApp(tester);
  });

  testWidgets('vor dem Anfangsstand im Januar, Februar mit Datum am Monatsende', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -60, _tag(2026, 1, 1))
      ..ausgabe('Visa', _tag(2026, 1, 8), 'REWE', 'Lebensmittel', 130)
      ..ausgabe('Visa', _tag(2026, 1, 19), 'Tankstelle', 'Mobilität', 80)
      ..abgang('Giro', _tag(2026, 1, 11), 'VISA Abrechnung 12/2025', 320, 'Visa')
      ..abgang('Giro', _tag(2026, 2, 8), 'VISA Abrechnung 01/2026', 270, 'Visa');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 2);

    await _oeffne(tester, 'VISA Abrechnung 12/2025', _tag(2026, 1, 11));
    await _waehle(tester, 'Es kam vor dem 01.01.2026 auf „Visa“ an – vor deinem Anfangsstand');
    await _uebernimm(tester);

    await _oeffne(tester, 'VISA Abrechnung 01/2026', _tag(2026, 2, 8));
    expect(_imDialog(find.textContaining('vor deinem Anfangsstand')), findsNothing);
    await _waehle(tester, 'Das Geld kam auf „Visa“ an – Eingang dort eintragen');
    await _datum(tester, 'Visa', '31.01.2026');
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect(
        (await _buchungen(tester, app))
            .where((b) => b.startsWith('Visa | ') && b.contains('VISA')),
        [
          'Visa | 31.12.2025 | VISA Abrechnung 12/2025 | $_zugang | $_umbuchung | 320.0 | Giro',
          'Visa | 31.01.2026 | VISA Abrechnung 01/2026 | $_zugang | $_umbuchung | 270.0 | Giro',
        ]);
    expect(await tester.runAsync(() => app.db.select(app.db.importverlauf).get()), isEmpty);
    // Das Paar im Januar ist weit, das im Februar eng.
    expect([for (final p in _paare(app)) p.weit]..sort((a, b) => a ? 1 : -1), [false, true]);
    _pruefeStaende(app, {'Giro': 2410, 'Visa': 0});
    await beendeApp(tester);
  });

  testWidgets('nach „vor dem Anfangsstand“ legt das Bearbeiten keine zweite Gegenbuchung an',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -60, _tag(2026, 1, 1))
      ..abgang('Giro', _tag(2026, 1, 11), 'VISA Abrechnung 12/2025', 320, 'Visa');
    final app = await _start(tester, lage);
    await _oeffne(tester, 'VISA Abrechnung 12/2025', _tag(2026, 1, 11));
    await _waehle(tester, 'Es kam vor dem 01.01.2026 auf „Visa“ an – vor deinem Anfangsstand');
    await _uebernimm(tester);
    // Das entstandene Paar ist weit.
    expect([for (final p in _paare(app)) p.weit], [true]);

    await _suche(tester, 'VISA Abrechnung 12/2025');
    await _tippe(tester, find.descendant(
        of: _zeile('VISA Abrechnung 12/2025', _tag(2026, 1, 11)),
        matching: find.text('VISA Abrechnung 12/2025')));
    final dialog = find.byType(BuchungDialog);
    expect(dialog, findsOneWidget);
    expect(find.text('Gegenbuchung anlegen'), findsNothing);
    final beschreibung = find.descendant(
        of: dialog, matching: find.widgetWithText(TextFormField, 'Beschreibung'));
    await tester.enterText(beschreibung, 'VISA Abrechnung 12/2025 ');
    await tester.pumpAndSettle();
    await _tippe(tester, find.descendant(of: dialog, matching: find.text('Speichern')));
    expect(dialog, findsNothing);

    expect(
        (await _buchungen(tester, app)).where((b) => b.startsWith('Visa | ')),
        ['Visa | 31.12.2025 | VISA Abrechnung 12/2025 | $_zugang | $_umbuchung | 320.0 | Giro']);
    _pruefeStaende(app, {'Giro': 2680, 'Visa': -60});
    await beendeApp(tester);
  });

  testWidgets('Prämiensparen: vorhandene Ausgabe als Sparrate verbinden', (tester) async {
    const dauerauftrag = 'DAUERAUFTRAG PRAEMIENSPAREN VERTRAG 4711-0815';
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2220, _tag(2026, 1, 1))
      ..konto('Praemiensparen', kontoartTagesgeld, 1650, _tag(2026, 1, 1))
      ..stichwort('PRAEMIENSPAREN', _sparen)
      ..ausgabe('Giro', _tag(2026, 4, 25), dauerauftrag, _sparen, 150)
      ..ausgabe('Giro', _tag(2026, 5, 25), dauerauftrag, _sparen, 150)
      ..zugang('Praemiensparen', _tag(2026, 5, 2), 'GUTSCHRIFT SPARRATE', 150, 'Giro')
      ..zugang('Praemiensparen', _tag(2026, 6, 2), 'GUTSCHRIFT SPARRATE', 150, 'Giro');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 2);

    await _oeffne(tester, 'GUTSCHRIFT SPARRATE', _tag(2026, 5, 2));
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    await _tippe(tester,
        _text('Giro · 25.04. · 150,00 € · „$dauerauftrag“ · Ausgabe $_sparen'));
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(tester.widget<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))).angehakt, isTrue);
    await _uebernimm(tester);

    await _oeffne(tester, 'GUTSCHRIFT SPARRATE', _tag(2026, 6, 2));
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    // Das Stichwort sagt es schon.
    expect(_imDialog(find.byType(Kaestchenzeile)), findsNothing);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro')), [
      'Giro | 25.04.2026 | $dauerauftrag | Ausgabe | $_sparen | 150.0 | Praemiensparen',
      'Giro | 25.05.2026 | $dauerauftrag | Ausgabe | $_sparen | 150.0 | Praemiensparen',
    ]);
    expect(await _stichworte(tester, app), [
      '$dauerauftrag | $_sparen | Praemiensparen | ganzer Text',
      'PRAEMIENSPAREN | $_sparen | ',
    ]);
    _pruefeStaende(app, {'Giro': 1920, 'Praemiensparen': 1950});
    await beendeApp(tester);
  });

  testWidgets('erst beide Buchungen bearbeiten, dann Gegenbuchung auf dem neuen Konto',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 4, 1))
      ..konto('Bauspar', kontoartTagesgeld, 0, _tag(2026, 5, 1))
      ..stichwort('Dauerauftrag Sparplan', _umbuchung, gegenkonto: 'Tagesgeld')
      ..abgang('Giro', _tag(2026, 4, 3), 'Dauerauftrag Sparplan', 150, 'Tagesgeld')
      ..zugang('Tagesgeld', _tag(2026, 4, 4), 'Gutschrift Sparplan', 150, 'Giro')
      ..abgang('Giro', _tag(2026, 5, 3), 'Dauerauftrag Sparplan', 150, 'Tagesgeld')
      ..abgang('Giro', _tag(2026, 6, 3), 'Dauerauftrag Sparplan', 150, 'Tagesgeld');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 2);

    await _gegenkontoAendern(tester, 'Dauerauftrag Sparplan', _tag(2026, 5, 3), 'Bauspar');
    await _gegenkontoAendern(tester, 'Dauerauftrag Sparplan', _tag(2026, 6, 3), 'Bauspar');
    expect(_fehlend(app), 2);

    await _oeffne(tester, 'Dauerauftrag Sparplan', _tag(2026, 5, 3));
    await _waehle(tester, 'Das Geld kam auf „Bauspar“ an – Eingang dort eintragen');
    await _datum(tester, 'Bauspar', '04.05.2026');
    expect(
        _text('Auch für die eine weitere Buchung mit Gegenkonto „Bauspar“, der die '
            'Gegenbuchung fehlt – mit ihrem eigenen Datum'),
        findsOneWidget);
    await _weitere(tester);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Bauspar')), [
      'Bauspar | 04.05.2026 | Dauerauftrag Sparplan | $_zugang | $_umbuchung | 150.0 | Giro',
      'Bauspar | 03.06.2026 | Dauerauftrag Sparplan | $_zugang | $_umbuchung | 150.0 | Giro',
    ]);
    _pruefeStaende(app, {'Giro': 2050, 'Tagesgeld': 1150, 'Bauspar': 300});
    await beendeApp(tester);
  });

  testWidgets('Kartenabrechnung von Hand umgestellt nach dem Band in der Kontoansicht',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 3, 1))
      ..ausgabe('Visa', _tag(2026, 3, 12), 'Modehaus', 'Kleidung', 215)
      ..ausgabe('Visa', _tag(2026, 3, 20), 'Supermarkt', 'Lebensmittel', 85)
      ..ausgabe('Visa', _tag(2026, 4, 14), 'Supermarkt', 'Lebensmittel', 335)
      ..buchung('Giro', _tag(2026, 4, 2), 'VISA Abrechnung 03', _abgang, _umbuchung, 300,
          gegenkonto: 'Visa')
      ..buchung('Giro', _tag(2026, 5, 2), 'VISA Abrechnung 04', _abgang, _umbuchung, 335,
          gegenkonto: 'Visa');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 2);

    await _oeffne(tester, 'VISA Abrechnung 03', _tag(2026, 4, 2));
    await _waehle(tester, 'Das Geld kam auf „Visa“ an – Eingang dort eintragen');
    await _weitere(tester);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    _pruefeStaende(app, {'Giro': 1365, 'Visa': 0});
    await beendeApp(tester);
  });

  testWidgets('Eingänge auf einem Sparkonto von einem nie eingelesenen Girokonto: Was war es '
      'wird gefragt, das Kästchen zählt nur Zugänge auf demselben Sparkonto', (tester) async {
    final lage = _Lage()
      ..konto('Giro Max', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Giro Partnerin', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 4000, _tag(2026, 1, 1))
      ..konto('Bauspar', kontoartTagesgeld, 0, _tag(2026, 1, 1))
      ..zugang('Tagesgeld', _tag(2026, 4, 5), 'Sparrate Partnerin', 100, 'Giro Partnerin')
      ..zugang('Tagesgeld', _tag(2026, 5, 5), 'Sparrate Partnerin', 100, 'Giro Partnerin')
      ..zugang('Bauspar', _tag(2026, 4, 20), 'Bausparrate Partnerin', 50, 'Giro Partnerin');
    final app = await _start(tester, lage);
    expect(_fehlend(app), 3);

    await _oeffne(tester, 'Sparrate Partnerin', _tag(2026, 4, 5));
    await _waehle(tester, 'Das Geld kam von „Giro Partnerin“ – Abbuchung dort eintragen');
    expect(_text('Was war es?'), findsOneWidget);
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    await _tippe(tester, _imDialog(find.byType(DropdownButtonFormField<String>)));
    await _tippe(tester, find.text(_sparen).last);
    expect(
        _text('Auch für die eine weitere Buchung mit Gegenkonto „Giro Partnerin“, der die '
            'Gegenbuchung fehlt – mit ihrem eigenen Datum, ebenfalls als „Sparrate“'),
        findsOneWidget);
    await _weitere(tester);
    await _uebernimm(tester);

    // Die Bausparrate fehlt weiter.
    expect(_fehlend(app), 1);
    expect(await _hatKennzeichen(tester, 'Bausparrate Partnerin', _tag(2026, 4, 20)), isTrue);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro Partnerin')), [
      'Giro Partnerin | 05.04.2026 | Sparrate Partnerin | Ausgabe | $_sparen | 100.0 | Tagesgeld',
      'Giro Partnerin | 05.05.2026 | Sparrate Partnerin | Ausgabe | $_sparen | 100.0 | Tagesgeld',
    ]);
    _pruefeStaende(
        app, {'Giro Max': 3000, 'Giro Partnerin': 1800, 'Tagesgeld': 4200, 'Bauspar': 50});
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte nie eingelesen: Band, kein Paar', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 3, 1))
      ..stichwort('VISA', 'Sonstiges')
      ..ausgabe('Visa', _tag(2026, 3, 12), 'Modehaus', 'Kleidung', 300)
      ..ausgabe('Visa', _tag(2026, 4, 14), 'Supermarkt', 'Lebensmittel', 335)
      ..ausgabe('Giro', _tag(2026, 4, 2), 'VISA Abrechnung 03', 'Sonstiges', 300)
      ..ausgabe('Giro', _tag(2026, 5, 2), 'VISA Abrechnung 04', 'Sonstiges', 335);
    final app = await _start(tester, lage);

    expect(_fehlend(app), 0);
    expect(_paare(app), isEmpty);
    expect(await _hatKennzeichen(tester, 'VISA Abrechnung 03', _tag(2026, 4, 2)), isFalse);
    // Der Stand der Kreditkarte bleibt falsch, bis die Abbuchungen umgestellt sind.
    _pruefeStaende(app, {'Giro': 1365, 'Visa': -635});

    // Die Kontoansicht der Kreditkarte sagt, was zu tun ist.
    await _tippe(tester, find.widgetWithText(OutlinedButton, 'Konten'));
    await _tippe(tester, find.text('Visa'));
    final band = find.widgetWithText(Hinweisband, kartenabrechnungText('Visa'));
    expect(band, findsOneWidget);
    expect(tester.widget<Hinweisband>(band).typ, StatusTyp.info);
    await beendeApp(tester);
  });

  testWidgets('vorhandener Umsatz nach elf Tagen nur als weites Paar', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -200, _tag(2026, 4, 1))
      ..ausgabe('Giro', _tag(2026, 4, 15), 'Kreditkarte Visa Abrechnung', 'Sonstiges', 200)
      ..zugang('Visa', _tag(2026, 4, 4), 'Zahlung erhalten Danke', 200, 'Giro');
    final app = await _start(tester, lage);
    expect(_paare(app), isEmpty);

    await _oeffne(tester, 'Zahlung erhalten Danke', _tag(2026, 4, 4));
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect(_paare(app), hasLength(1));
    expect(_paare(app).single.weit, isTrue);
    _pruefeStaende(app, {'Giro': 2800, 'Visa': 0});
    await beendeApp(tester);
  });

  testWidgets('Umsatz im abgeschlossenen Jahr fehlt in der Liste', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2025, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2025, 1, 1))
      ..abgeschlossen(2025)
      ..buchung('Visa', _tag(2025, 12, 28), 'Gutschrift Ausgleich', buchungstypEinnahme,
          'Sonstiges', 86.40)
      ..abgang('Giro', _tag(2026, 1, 8), 'Kreditkarte Ausgleich', 86.40, 'Visa');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Kreditkarte Ausgleich', _tag(2026, 1, 8));
    expect(_imDialog(find.byType(RadioListTile<Gegenbuchungsweg>)), findsNWidgets(2));
    expect(_imDialog(find.textContaining('steht schon auf')), findsNothing);
    await tester.tap(_imDialog(find.widgetWithText(TextButton, 'Abbrechen')));
    await tester.pumpAndSettle();
    expect(_fehlend(app), 1);
    await beendeApp(tester);
  });

  testWidgets('vor dem Anfangsstand ohne Prüfung, ob das Geld wirklich davor kam',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 2000, _tag(2026, 6, 1))
      ..zugang('Giro', _tag(2026, 6, 10), 'Entnahme Tagesgeld', 500, 'Tagesgeld');
    final app = await _start(tester, lage);

    // Das Geld ging erst nach dem Anfangsstand ab; der Weg steht trotzdem.
    await _oeffne(tester, 'Entnahme Tagesgeld', _tag(2026, 6, 10));
    await _waehle(
        tester, 'Es ging vor dem 01.06.2026 von „Tagesgeld“ ab – vor deinem Anfangsstand');
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).first,
        'Tagesgeld | 31.05.2026 | Entnahme Tagesgeld | $_abgang | $_umbuchung | 500.0 | Giro');
    // Der Stand des Tagesgelds bleibt, als sei das Geld davor abgegangen.
    _pruefeStaende(app, {'Giro': 3500, 'Tagesgeld': 2000});
    await beendeApp(tester);
  });

  testWidgets('nur das Gegenkonto ändern: kein Stichwort-Kästchen', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1))
      ..konto('Bauspar', kontoartTagesgeld, 0, _tag(2026, 1, 1))
      ..stichwort('Dauerauftrag Sparplan', _umbuchung, gegenkonto: 'Tagesgeld')
      ..abgang('Giro', _tag(2026, 5, 3), 'Dauerauftrag Sparplan', 150, 'Tagesgeld');
    final app = await _start(tester, lage);

    await _gegenkontoAendern(tester, 'Dauerauftrag Sparplan', _tag(2026, 5, 3), 'Bauspar');
    expect((await _buchungen(tester, app)).single,
        'Giro | 03.05.2026 | Dauerauftrag Sparplan | $_abgang | $_umbuchung | 150.0 | Bauspar');
    expect(await _stichworte(tester, app), ['Dauerauftrag Sparplan | $_umbuchung | Tagesgeld']);
    await beendeApp(tester);
  });

  testWidgets('Zwilling neben einer angelegten Gegenbuchung bleibt', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 2000, _tag(2026, 1, 1))
      ..zugang('Tagesgeld', _tag(2026, 7, 2), 'Übertrag vom Giro', 100, 'Giro');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Übertrag vom Giro', _tag(2026, 7, 2));
    await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
    await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
    await _uebernimm(tester);
    expect(_fehlend(app), 0);

    final offen = await _lies(
        tester, app, 'Giro', [(_tag(2026, 6, 18), 'Stadtwerke Abschlag Juni', -100)]);
    expect(offen, {'Stadtwerke Abschlag Juni': Importstatus.bereitsErfasst});
    // Die Ausgabe fehlt, das Giro zeigt 100 € zu viel.
    _pruefeStaende(app, {'Giro': 2900, 'Tagesgeld': 2100});
    await beendeApp(tester);
  });

  testWidgets('Datum vor dem Anfangsdatum, nach dem Schließtag, zu weit', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Haushaltskonto', kontoartGemeinschaftskonto, 0, _tag(2026, 3, 1),
          geschlossen: _tag(2026, 5, 20))
      ..abgang('Giro', _tag(2026, 4, 30), 'Haushaltsgeld', 500, 'Haushaltskonto');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Haushaltsgeld', _tag(2026, 4, 30));
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');
    for (final datum in ['28.02.2026', '21.05.2026', '29.03.2026']) {
      await _datum(tester, 'Haushaltskonto', datum);
      expect(_frei(tester), isFalse, reason: datum);
    }
    await _datum(tester, 'Haushaltskonto', '30.03.2026');
    expect(_frei(tester), isTrue);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).first,
        'Haushaltskonto | 30.03.2026 | Haushaltsgeld | $_zugang | $_umbuchung | 500.0 | Giro');
    _pruefeStaende(app, {'Giro': 2500, 'Haushaltskonto': 500});
    await beendeApp(tester);
  });

  testWidgets('über Buchung bearbeiten zurück zum Kennzeichen, das Stichwort nennt weiter das '
      'alte Konto', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1))
      ..konto('Bauspar', kontoartTagesgeld, 0, _tag(2026, 1, 1))
      ..stichwort('Dauerauftrag Sparplan', _umbuchung, gegenkonto: 'Tagesgeld')
      ..abgang('Giro', _tag(2026, 5, 3), 'Dauerauftrag Sparplan', 150, 'Tagesgeld');
    final app = await _start(tester, lage);

    await _gegenkontoAendern(tester, 'Dauerauftrag Sparplan', _tag(2026, 5, 3), 'Bauspar');
    expect(_fehlend(app), 1);
    await _oeffne(tester, 'Dauerauftrag Sparplan', _tag(2026, 5, 3));
    expect(_text('Das Geld kam auf „Bauspar“ an – Eingang dort eintragen'), findsOneWidget);
    await tester.tap(_imDialog(find.widgetWithText(TextButton, 'Abbrechen')));
    await tester.pumpAndSettle();
    expect(await _stichworte(tester, app), ['Dauerauftrag Sparplan | $_umbuchung | Tagesgeld']);
    await beendeApp(tester);
  });

  testWidgets('Eingang kommt mehr als fünf Tage vor der Abbuchung: die echte Zeile steht '
      'doppelt, die zweite Buchung zeigt das Kennzeichen', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 2000, _tag(2026, 1, 1))
      ..stichwort('Dauerauftrag Tagesgeld', _umbuchung, gegenkonto: 'Tagesgeld')
      ..zugang('Tagesgeld', _tag(2026, 6, 8), 'Gutschrift Sparen', 400, 'Giro');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Gutschrift Sparen', _tag(2026, 6, 8));
    await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
    await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
    await _uebernimm(tester);
    expect(_fehlend(app), 0);

    final offen =
        await _lies(tester, app, 'Giro', [(_tag(2026, 6, 15), 'Dauerauftrag Tagesgeld', -400)]);
    expect(offen, isEmpty);
    expect(await _hatKennzeichen(tester, 'Dauerauftrag Tagesgeld', _tag(2026, 6, 15)), isTrue);
    expect(_fehlend(app), 1);
    _pruefeStaende(app, {'Giro': 2200, 'Tagesgeld': 2400});
    await beendeApp(tester);
  });

  // Vor und nach der echten Abbuchung vom 15.06.
  for (final tag in [5, 25]) {
    testWidgets('selbst eingetragenes Datum weit neben der echten Zeile: die angelegte Buchung '
        'zeigt das Kennzeichen (Datum ${_kurz(_tag(2026, 6, tag))})', (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 2000, _tag(2026, 1, 1))
        ..stichwort('Dauerauftrag Tagesgeld', _umbuchung, gegenkonto: 'Tagesgeld')
        ..zugang('Tagesgeld', _tag(2026, 6, 15), 'Gutschrift Sparen', 500, 'Giro');
      final app = await _start(tester, lage);

      await _oeffne(tester, 'Gutschrift Sparen', _tag(2026, 6, 15));
      await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      await _datum(tester, 'Giro', _kurz(_tag(2026, 6, tag)));
      await _uebernimm(tester);
      expect(_fehlend(app), 0);

      final offen =
          await _lies(tester, app, 'Giro', [(_tag(2026, 6, 15), 'Dauerauftrag Tagesgeld', -500)]);
      expect(offen, isEmpty);
      expect(await _hatKennzeichen(tester, 'Gutschrift Sparen', _tag(2026, 6, tag)), isTrue);
      expect(
          await _hatKennzeichen(tester, 'Dauerauftrag Tagesgeld', _tag(2026, 6, 15)), isFalse);
      _pruefeStaende(app, {'Giro': 2000, 'Tagesgeld': 2500});
      await beendeApp(tester);
    });
  }

  testWidgets('Kategorie der Sparrate vorbelegt aus fremdem Stichwort', (tester) async {
    final lage = _Lage()
      ..konto('Giro Max', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Giro Erika', kontoartGirokonto, 2500, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 4000, _tag(2026, 1, 1))
      ..stichwort('Sparplan Max', _sparen, gegenkonto: 'Tagesgeld');
    for (final monat in [4, 5, 6]) {
      lage
        ..ausgabe('Giro Max', _tag(2026, monat, 1), 'Sparplan Max', _sparen, 200,
            gegenkonto: 'Tagesgeld')
        ..zugang('Tagesgeld', _tag(2026, monat, 2), 'Gutschrift Sparplan Max', 200, 'Giro Max')
        ..zugang('Tagesgeld', _tag(2026, monat, 10), 'Gutschrift Altersvorsorge Erika', 100,
            'Giro Erika');
    }
    final app = await _start(tester, lage);
    expect(_fehlend(app), 3);

    await _oeffne(tester, 'Gutschrift Altersvorsorge Erika', _tag(2026, 4, 10));
    await _waehle(tester, 'Das Geld kam von „Giro Erika“ – Abbuchung dort eintragen');
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(
        tester
            .widget<DropdownButtonFormField<String>>(
                _imDialog(find.byType(DropdownButtonFormField<String>)))
            .initialValue,
        _sparen);
    await _weitere(tester);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro Erika')), [
      for (final monat in ['04', '05', '06'])
        'Giro Erika | 10.$monat.2026 | Gutschrift Altersvorsorge Erika | Ausgabe | $_sparen '
            '| 100.0 | Tagesgeld',
    ]);
    _pruefeStaende(app, {'Giro Max': 2400, 'Giro Erika': 2200, 'Tagesgeld': 4900});
    await beendeApp(tester);
  });

  testWidgets('Kästchen übernimmt Sparrate auch für Parken', (tester) async {
    final lage = _Lage()
      ..konto('Giro Max', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Giro Erika', kontoartGirokonto, 2400, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 4100, _tag(2026, 1, 1))
      ..zugang('Tagesgeld', _tag(2026, 4, 10), 'Sparrate Erika', 100, 'Giro Erika')
      ..zugang('Tagesgeld', _tag(2026, 5, 10), 'Sparrate Erika', 100, 'Giro Erika')
      ..zugang('Tagesgeld', _tag(2026, 5, 20), 'Parken Erika', 1000, 'Giro Erika');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Sparrate Erika', _tag(2026, 4, 10));
    await _waehle(tester, 'Das Geld kam von „Giro Erika“ – Abbuchung dort eintragen');
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    await _tippe(tester, _imDialog(find.byType(DropdownButtonFormField<String>)));
    await _tippe(tester, find.text(_sparen).last);
    await _weitere(tester);
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect(
        (await _buchungen(tester, app)).where((b) => b.startsWith('Giro Erika')),
        contains('Giro Erika | 20.05.2026 | Parken Erika | Ausgabe | $_sparen | 1000.0 '
            '| Tagesgeld'));
    _pruefeStaende(app, {'Giro Max': 3000, 'Giro Erika': 1200, 'Tagesgeld': 5300});
    await beendeApp(tester);
  });

  testWidgets('zweite gleich hohe Abbuchung im Fenster', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 2000, _tag(2026, 1, 1))
      ..stichwort('Sparrate Tagesgeld', _sparen, gegenkonto: 'Tagesgeld')
      ..zugang('Tagesgeld', _tag(2026, 6, 15), 'Gutschrift Sparrate', 100, 'Giro');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Gutschrift Sparrate', _tag(2026, 6, 15));
    await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    await _uebernimm(tester);
    expect(_fehlend(app), 0);

    final offen = await _lies(tester, app, 'Giro', [
      (_tag(2026, 6, 13), 'Dauerauftrag Sparrate Tagesgeld', -100),
      (_tag(2026, 6, 14), 'Bausparkasse Rate', -100),
    ]);
    expect(offen, {'Bausparkasse Rate': Importstatus.bereitsErfasst});
    expect(
        await _hatKennzeichen(tester, 'Dauerauftrag Sparrate Tagesgeld', _tag(2026, 6, 13)),
        isTrue);
    _pruefeStaende(app, {'Giro': 2800, 'Tagesgeld': 2100});

    // Übernimmt der Nutzer die Bausparrate trotzdem, stimmt das Giro.
    await _tippe(tester, find.widgetWithText(OutlinedButton, 'Kontoimport'));
    await _tippe(tester, find.text('Bausparkasse Rate').first);
    // Ohne Stichwort fehlt der Zeile die Kategorie.
    await _tippe(tester,
        find.descendant(of: find.byType(Dialog), matching: find.text('Kategorie')).first);
    await _tippe(tester, find.text(_sparen).last);
    await _tippe(tester, find.text('Trotzdem übernehmen'));
    expect(find.byType(Dialog), findsNothing);
    await _tippe(tester, find.byIcon(Icons.chevron_left).first);
    _pruefeStaende(app, {'Giro': 2700, 'Tagesgeld': 2100});
    await beendeApp(tester);
  });

  testWidgets('Kartenausgleich nach elf Tagen, Eingang der Kreditkarte als Einnahme: verbinden '
      'stellt ihn auf Umbuchung und bietet das Zugangs-Stichwort an', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 2343.05, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, -75.50, _tag(2026, 1, 1))
      ..stichwort('GUTSCHRIFT', 'Sonstiges')
      ..buchung('Visa', _tag(2026, 4, 4), 'GUTSCHRIFT AUSGLEICH KARTE', buchungstypEinnahme,
          'Sonstiges', 37.75)
      ..abgang('Giro', _tag(2026, 4, 15), 'Kreditkartenabrechnung', 37.75, 'Visa');
    final app = await _start(tester, lage);

    await _oeffne(tester, 'Kreditkartenabrechnung', _tag(2026, 4, 15));
    await _waehle(tester, 'Das Geld steht schon auf „Visa“');
    final kaestchen = tester.widget<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)));
    expect(kaestchen.titel,
        'Neues Stichwort „GUTSCHRIFT AUSGLEICH KARTE“: künftig Geld von „Giro“');
    await _uebernimm(tester);

    expect(_fehlend(app), 0);
    expect((await _buchungen(tester, app)).first,
        'Visa | 04.04.2026 | GUTSCHRIFT AUSGLEICH KARTE | $_zugang | $_umbuchung | 37.75 | Giro '
        '| Einnahme | Sonstiges');
    expect((await _stichworte(tester, app)).first,
        'GUTSCHRIFT AUSGLEICH KARTE | $_umbuchung | Giro | ganzer Text');
    _pruefeStaende(app, {'Giro': 2305.30, 'Visa': -37.75});
    await beendeApp(tester);
  });

  testWidgets('scheitert das Schreiben, bleibt der Dialog offen mit dem Fehler und nichts ist '
      'geschrieben', (tester) async {
    late _Kaputt kaputt;
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3100, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..ausgabe('Giro', _tag(2026, 4, 3), 'Lastschrift Sparplan', _sparen, 300,
          gegenkonto: 'Tagesgeld');
    final app = await _start(tester, lage, ueberschreiben: [
      uebertraegeRepositoryProvider.overrideWith(
          (ref) => kaputt = _Kaputt(ref.watch(datenbankProvider))),
    ]);
    final vorher = await _buchungen(tester, app);

    await _oeffne(tester, 'Lastschrift Sparplan', _tag(2026, 4, 3));
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');
    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(kaputt.versuche, 1);
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(_text('Das hat nicht geklappt: Bad state: Platte voll'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(await _buchungen(tester, app), vorher);
    expect(_fehlend(app), 1);
    await beendeApp(tester);
  });

  for (final kalender in [true, false]) {
    testWidgets(
        '${kalender ? 'ein beim Übernehmen geöffneter Kalender' : 'eine beim Übernehmen geöffnete '
            'Auswahl'} hält „Gegenbuchung fehlt“ nicht offen', (tester) async {
      final frei = Completer<void>();
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 4000, _tag(2026, 1, 1))
        ..zugang('Tagesgeld', _tag(2026, 4, 10), 'Gutschrift Sparplan', 100, 'Giro');
      final app = await _start(tester, lage, ueberschreiben: [
        uebertraegeRepositoryProvider
            .overrideWith((ref) => _Langsam(ref.watch(datenbankProvider), frei)),
      ]);

      await _oeffne(tester, 'Gutschrift Sparplan', _tag(2026, 4, 10));
      await _waehle(tester, 'Das Geld kam von „Giro“ – Abbuchung dort eintragen');
      await _waehle(tester, 'Sparrate – bleibt Ausgabe');
      final kategorie = _imDialog(find.byType(DropdownButtonFormField<String>));
      if (tester.widget<DropdownButtonFormField<String>>(kategorie).initialValue != _sparen) {
        await _tippe(tester, kategorie);
        await _tippe(tester, find.text(_sparen).last);
      }
      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      await _tippe(
        tester,
        kalender ? _imDialog(find.byTooltip('Kalender öffnen')).first : kategorie,
      );
      expect(
        ModalRoute.of(tester.element(find.byType(GegenbuchungFehltDialog)))!.isCurrent,
        isFalse,
      );

      frei.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Gegenbuchung angelegt.'), findsOneWidget);
      expect((await _buchungen(tester, app)).where((b) => b.startsWith('Giro | ')), [
        'Giro | 10.04.2026 | Gutschrift Sparplan | Ausgabe | $_sparen | 100.0 | Tagesgeld',
      ]);
      expect(_fehlend(app), 0);
      await beendeApp(tester);
    });
  }

  testWidgets('solange geschrieben wird, ist auch „Buchung bearbeiten …“ gesperrt',
      (tester) async {
    late _Wartend wartend;
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3100, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..ausgabe('Giro', _tag(2026, 4, 3), 'Lastschrift Sparplan', _sparen, 300,
          gegenkonto: 'Tagesgeld');
    await _start(tester, lage, ueberschreiben: [
      uebertraegeRepositoryProvider.overrideWith(
          (ref) => wartend = _Wartend(ref.watch(datenbankProvider))),
    ]);

    await _oeffne(tester, 'Lastschrift Sparplan', _tag(2026, 4, 3));
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');
    final bearbeiten = _imDialog(find.widgetWithText(TextButton, 'Buchung bearbeiten …'));
    expect(tester.widget<TextButton>(bearbeiten).onPressed, isNotNull);
    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(tester.widget<TextButton>(bearbeiten).onPressed, isNull);
    await tester.tap(bearbeiten, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);

    wartend.halt.complete();
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.byType(BuchungDialog), findsNothing);
    expect(find.text('Gegenkonto entfernt.'), findsOneWidget);
    await beendeApp(tester);
  });

  for (final (fall, wert) in [
    ('laden', () => const AsyncLoading<Never>()),
    ('nicht lesbar', () => AsyncError<Never>(StateError('kaputt'), StackTrace.empty)),
  ]) {
    testWidgets('Steuerbelege $fall: kein Satz dazu, verbinden geht trotzdem', (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
        ..ausgabe('Giro', _tag(2026, 6, 12), 'Malerarbeiten Flur', 'Wohnen', 480)
        ..zugang('Tagesgeld', _tag(2026, 6, 20), 'Gutschrift Sparen', 480, 'Giro');
      final app = await _start(tester, lage, ueberschreiben: [
        belegquellenProvider.overrideWith((ref) => wert()),
      ]);
      await _oeffne(tester, 'Gutschrift Sparen', _tag(2026, 6, 20));
      await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(find.textContaining('Steuerbeleg'), findsNothing);
      expect(_frei(tester), isTrue);
      await _uebernimm(tester);
      expect(_fehlend(app), 0);
      await beendeApp(tester);
    });
  }
}
