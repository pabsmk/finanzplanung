import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;

const _kennzeichen = 'Gegenbuchung fehlt';
const _sparen = 'Sparen & Vorsorge';

/// Konten, Stichwörter, Verträge, Buchungen und Zahlungen eines Falls. Das
/// erste Konto ist das, das jede neue Datenbank mitbringt.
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

  void vertrag(String name, String kategorie, double betrag, {String? zielkonto}) {
    _schritte.add((db) => db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: name,
          kategorie: kategorie,
          betrag: betrag,
          intervall: 'monatlich',
          zielkontoId: Value(zielkonto == null ? null : konten[zielkonto]),
        )));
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

  /// Ein Abgang als Umbuchung mit Gegenkonto.
  void abgang(String konto, DateTime datum, String text, double betrag, String gegenkonto) =>
      buchung(konto, datum, text, buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, betrag,
          gegenkonto: gegenkonto);

  /// Ein Zugang als Umbuchung mit Gegenkonto.
  void zugang(String konto, DateTime datum, String text, double betrag, String gegenkonto) =>
      buchung(konto, datum, text, buchungstypUmbuchungZugang, buchungskategorieUmbuchung, betrag,
          gegenkonto: gegenkonto);

  void zahlung(String konto, DateTime datum, String vertrag, double betrag, String notiz) {
    _schritte.add((db) => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: datum,
          zahlungsart: zahlungsartVertrag,
          zuordnung: vertrag,
          betrag: betrag,
          notiz: Value(notiz),
          kontoId: Value(konten[konto]),
        )));
  }

  /// Ein Steuerbeleg zu der Buchung oder Zahlung mit dieser Nummer.
  void steuerbeleg({int? buchung, int? zahlung}) {
    _schritte.add((db) => db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: _tag(2026, 6, 1),
          beschreibung: 'Rechnung',
          steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
          betrag: 100,
          buchungId: Value(buchung),
          zahlungId: Value(zahlung),
        )));
  }

  Future<void> anlegen(AppDatenbank db) async {
    await db.delete(db.stichworte).go();
    for (final s in _schritte) {
      await s(db);
    }
  }
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Startet die App mit [lage] bei 1100 × 700 und zeigt das ganze Jahr im
/// Haushaltsbuch.
Future<AppDatenbank> _start(WidgetTester tester, _Lage lage,
    {List<Override> ueberschreiben = const []}) async {
  final db = await starteApp(tester, vorbereiten: lage.anlegen, ueberschreiben: ueberschreiben);
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  await _tippe(
      tester, find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')));
  await _tippe(tester, find.text('Ganzes Jahr'));
  return db;
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));

/// Sucht die Buchung [text] und klickt auf ihr Kennzeichen.
Future<void> _oeffne(WidgetTester tester, String text) async {
  await tester.enterText(find.widgetWithText(TextField, 'Buchung oder Kategorie suchen'), text);
  await tester.pumpAndSettle();
  final zeile =
      find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first;
  await _tippe(tester, find.descendant(of: zeile, matching: find.text(_kennzeichen)));
  expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
}

Finder _imDialog(Finder f) =>
    find.descendant(of: find.byType(GegenbuchungFehltDialog), matching: f);

/// Geschützte Leerzeichen der Beträge als einfache.
String _n(String s) => s.replaceAll(RegExp('[  ]'), ' ');

/// Ein Text im Dialog mit genau diesem Wortlaut (Leerzeichen vereinheitlicht).
Finder _text(String wortlaut) => _imDialog(find.byWidgetPredicate(
    (w) => w is Text && w.data != null && _n(w.data!) == wortlaut,
    description: 'Text „$wortlaut“'));

bool _frei(WidgetTester tester) =>
    tester.widget<FilledButton>(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')))
        .onPressed !=
    null;

List<Gegenbuchungsweg> _wege(WidgetTester tester) => [
      for (final r in tester.widgetList<RadioListTile<Gegenbuchungsweg>>(
          _imDialog(find.byType(RadioListTile<Gegenbuchungsweg>))))
        r.value,
    ];

Gegenbuchungsweg? _gewaehlterWeg(WidgetTester tester) => tester
    .widget<RadioGroup<Gegenbuchungsweg>>(_imDialog(find.byType(RadioGroup<Gegenbuchungsweg>)))
    .groupValue;

Future<void> _waehle(WidgetTester tester, String titel) => _tippe(tester, _text(titel));

/// Die Fehlertexte unter Eingabefeldern des Dialogs.
List<String> _fehlertexte(WidgetTester tester) => [
      for (final f in tester.widgetList<InputDecorator>(_imDialog(find.byType(InputDecorator))))
        ?f.decoration.errorText,
    ];

Future<void> _datum(WidgetTester tester, String gegenkonto, String datum) async {
  await tester.enterText(
      _imDialog(find.widgetWithText(TextFormField, 'Datum auf „$gegenkonto“')), datum);
  await tester.pumpAndSettle();
}

String? _kategorieDerSparrate(WidgetTester tester) => tester
    .widget<DropdownButtonFormField<String>>(
        _imDialog(find.byType(DropdownButtonFormField<String>)))
    .initialValue;

Future<List<BuchungZeile>> _buchungen(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.buchungen).get()))!;

/// Giro mit einer Umbuchung auf das Haushaltskonto am 03.07.2026; das
/// Haushaltskonto führt die App ab dem 01.07.2026.
_Lage _haushaltskonto({DateTime? geschlossen, DateTime? buchung}) => _Lage()
  ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
  ..konto('Haushaltskonto', kontoartGemeinschaftskonto, 0, _tag(2026, 7, 1),
      geschlossen: geschlossen)
  ..abgang('Giro', buchung ?? _tag(2026, 7, 3), 'Dauerauftrag Haushaltsgeld', 500,
      'Haushaltskonto');

/// Tagesgeld mit Eingängen von Giro: am 16.07., 16.08., 16.09.2026 je 300.
/// Ein Stichwort nennt das Tagesgeld mit einer Ausgabenkategorie; dazu ein
/// Bausparkonto mit einem Eingang ohne passendes Stichwort.
_Lage _sparkonto({bool stichwortZuZahlungen = false}) {
  final lage = _Lage()
    ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
    ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
    ..konto('Bausparen', kontoartTagesgeld, 0, _tag(2026, 1, 1));
  if (stichwortZuZahlungen) {
    lage
      ..vertrag('Sparplan', _sparen, 300)
      ..stichwort('Sparplan', _sparen, gegenkonto: 'Tagesgeld', vertrag: 'Sparplan');
  } else {
    lage.stichwort('Sparen Tagesgeld', _sparen, gegenkonto: 'Tagesgeld');
  }
  return lage
    ..zugang('Tagesgeld', _tag(2026, 7, 16), 'Gutschrift Sparen', 300, 'Giro')
    ..zugang('Tagesgeld', _tag(2026, 8, 16), 'Gutschrift Sparen August', 300, 'Giro')
    ..zugang('Tagesgeld', _tag(2026, 9, 16), 'Gutschrift Sparen September', 300, 'Giro')
    ..zugang('Bausparen', _tag(2026, 7, 20), 'Gutschrift Bausparrate', 120, 'Giro');
}

const _anlegenSparen = 'Das Geld kam von „Giro“ – Abbuchung dort eintragen';

/// Eine Abbuchung vom Giro mit Gegenkonto Tagesgeld am 01.03.2026; auf dem
/// Tagesgeld acht Tage später der Eingang, als Umbuchung ohne Gegenkonto
/// gebucht. Mit [zweite] steht dort eine zweite solche Umbuchung, mit
/// [mitEinnahme] neben ihr eine Einnahme, mit [nurEinnahme] statt der
/// Umbuchung eine Einnahme.
_Lage _ruecklage({bool zweite = false, bool mitEinnahme = false, bool nurEinnahme = false}) {
  final lage = _Lage()
    ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
    ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1))
    ..abgang('Giro', _tag(2026, 3, 1), 'Uebertrag Ruecklage', 200, 'Tagesgeld');
  if (nurEinnahme) {
    return lage
      ..buchung('Tagesgeld', _tag(2026, 3, 9), 'Gutschrift Ruecklage', buchungstypEinnahme,
          'Sonstiges', 200);
  }
  lage.buchung('Tagesgeld', _tag(2026, 3, 9), 'Gutschrift Ruecklage', buchungstypUmbuchungZugang,
      buchungskategorieUmbuchung, 200);
  if (zweite) {
    lage.buchung('Tagesgeld', _tag(2026, 3, 12), 'Gutschrift Ruecklage Nachtrag',
        buchungstypUmbuchungZugang, buchungskategorieUmbuchung, 200);
  }
  if (mitEinnahme) {
    lage.buchung('Tagesgeld', _tag(2026, 3, 10), 'Zinsgutschrift', buchungstypEinnahme,
        'Sonstiges', 200);
  }
  return lage;
}

const _verbindenRuecklage = 'Das Geld steht schon auf „Tagesgeld“';
const _anlegenRuecklage = 'Das Geld kam auf „Tagesgeld“ an – Eingang dort eintragen';

int? _gewaehlterUmsatz(WidgetTester tester) =>
    tester.widget<RadioGroup<int>>(_imDialog(find.byType(RadioGroup<int>))).groupValue;

void main() {
  testWidgets('Kopf, Frage und drei Wege ohne Vorwahl, Übernehmen gesperrt', (tester) async {
    await _start(tester, _haushaltskonto());
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');

    expect(_text('Giro · 03.07. · 500,00 € · „Dauerauftrag Haushaltsgeld“'), findsOneWidget);
    expect(_text('Was ist mit dem Geld passiert?'), findsOneWidget);
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    expect(_wege(tester), [
      Gegenbuchungsweg.anlegen,
      Gegenbuchungsweg.vorAnfangsstand,
      Gegenbuchungsweg.gegenkontoLeeren,
    ]);
    for (final titel in [
      'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen',
      'Es kam vor dem 01.07.2026 auf „Haushaltskonto“ an – vor deinem Anfangsstand',
      'Es kam nie an (z. B. Rücklastschrift)',
    ]) {
      expect(_text(titel), findsOneWidget);
    }
    expect(_gewaehlterWeg(tester), isNull);
    expect(_frei(tester), isFalse);
    expect(
        _text('Falsches Konto, oder war es gar kein Übertrag? Dann bearbeite die Buchung.'),
        findsOneWidget);
    expect(_imDialog(find.widgetWithText(TextButton, 'Buchung bearbeiten …')), findsOneWidget);
    expect(_imDialog(find.widgetWithText(TextButton, 'Abbrechen')), findsOneWidget);
    // Die Frage steht zwischen Kopf und Wegen.
    final frage = tester.getTopLeft(_text('Was ist mit dem Geld passiert?')).dy;
    expect(tester.getTopLeft(_text('Giro · 03.07. · 500,00 € · „Dauerauftrag Haushaltsgeld“')).dy,
        lessThan(frage));
    expect(tester.getTopLeft(find.byType(RadioListTile<Gegenbuchungsweg>).first).dy,
        greaterThan(frage));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('vorhandener Umsatz: vier Wege, verbinden zuerst, Hinweis über den Wegen',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 4, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 4, 1))
      ..buchung('Giro', _tag(2026, 4, 15), 'Kreditkarte Visa Abrechnung', buchungstypAusgabe,
          'Sonstiges', 635)
      ..zugang('Visa', _tag(2026, 4, 17), 'Ausgleich Abrechnung März', 635, 'Giro');
    await _start(tester, lage);
    await _oeffne(tester, 'Ausgleich Abrechnung März');

    expect(_wege(tester), [
      Gegenbuchungsweg.verbinden,
      Gegenbuchungsweg.anlegen,
      Gegenbuchungsweg.vorAnfangsstand,
      Gegenbuchungsweg.gegenkontoLeeren,
    ]);
    for (final titel in [
      'Die Abbuchung steht schon auf „Giro“',
      'Das Geld kam von „Giro“ – Abbuchung dort eintragen',
      'Es ging vor dem 01.04.2026 von „Giro“ ab – vor deinem Anfangsstand',
      'Es kam nie von dort (z. B. Rücklastschrift)',
    ]) {
      expect(_text(titel), findsOneWidget);
    }
    final band = tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband)));
    expect(_n(band.text),
        'Auf „Giro“ steht schon ein Umsatz über 635,00 € vom 15.04. Ist es dieser, wähle '
        '„Die Abbuchung steht schon auf „Giro““.');
    final bandOben = tester.getTopLeft(_imDialog(find.byType(Hinweisband))).dy;
    expect(bandOben, greaterThan(tester.getTopLeft(_text('Was ist mit dem Geld passiert?')).dy));
    expect(bandOben,
        lessThan(tester.getTopLeft(find.byType(RadioListTile<Gegenbuchungsweg>).first).dy));
    expect(_gewaehlterWeg(tester), isNull);
    expect(_frei(tester), isFalse);
    await beendeApp(tester);
  });

  testWidgets('vor dem Anfangsstand nur bis 31 Tage nach dem Anfangsdatum', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 1, 1))
      ..abgang('Giro', _tag(2026, 1, 5), 'Kartenausgleich Januar', 120, 'Visa')
      ..abgang('Giro', _tag(2026, 2, 8), 'Kartenausgleich Februar', 270, 'Visa');
    await _start(tester, lage);

    await _oeffne(tester, 'Kartenausgleich Januar');
    expect(_wege(tester), contains(Gegenbuchungsweg.vorAnfangsstand));
    expect(_text('Es kam vor dem 01.01.2026 auf „Visa“ an – vor deinem Anfangsstand'),
        findsOneWidget);
    // Der Satz steht auch, solange der Weg nicht gewählt ist.
    expect(
        _text('Nur wählen, wenn das Geld vor dem 01.01.2026 auf „Visa“ ankam und deshalb schon '
            'im Anfangsstand steckt.'),
        findsOneWidget);
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));

    await _oeffne(tester, 'Kartenausgleich Februar');
    expect(_wege(tester), [Gegenbuchungsweg.anlegen, Gegenbuchungsweg.gegenkontoLeeren]);
    expect(_imDialog(find.textContaining('vor deinem Anfangsstand')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Datumsfeld vorbelegt, Fehlertexte einzeln', (tester) async {
    await _start(tester, _haushaltskonto(geschlossen: _tag(2026, 7, 20)));
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');

    final feld = _imDialog(find.widgetWithText(TextFormField, 'Datum auf „Haushaltskonto“'));
    expect(tester.widget<TextFormField>(feld).controller!.text, '03.07.2026');
    expect(tester.getSize(feld).width, 280);
    expect(_fehlertexte(tester), isEmpty);
    expect(_frei(tester), isTrue);

    for (final (eingabe, fehler) in [
      (
        '28.06.2026',
        'Frühestens 01.07.2026 – ab diesem Tag führst du „Haushaltskonto“ in der App.',
      ),
      ('25.07.2026', 'Spätestens 20.07.2026 – an diesem Tag hast du „Haushaltskonto“ geschlossen.'),
      // Nach dem Schließtag und zu weit: Es steht nur der erste Fehler.
      ('10.08.2026', 'Spätestens 20.07.2026 – an diesem Tag hast du „Haushaltskonto“ geschlossen.'),
    ]) {
      await _datum(tester, 'Haushaltskonto', eingabe);
      expect(_fehlertexte(tester), [fehler], reason: eingabe);
      expect(_frei(tester), isFalse, reason: eingabe);
    }
    await _datum(tester, 'Haushaltskonto', '15.07.2026');
    expect(_fehlertexte(tester), isEmpty);
    expect(_frei(tester), isTrue);
    await _datum(tester, 'Haushaltskonto', 'kein Datum');
    expect(_fehlertexte(tester), ['Datum als TT.MM.JJJJ']);
    expect(_frei(tester), isFalse);
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Gegenkonto: Schließtag vorbelegt mit Satz', (tester) async {
    await _start(
        tester, _haushaltskonto(geschlossen: _tag(2026, 7, 20), buchung: _tag(2026, 8, 3)));
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');

    final feld = _imDialog(find.widgetWithText(TextFormField, 'Datum auf „Haushaltskonto“'));
    expect(tester.widget<TextFormField>(feld).controller!.text, '20.07.2026');
    expect(
        _text('Die Gegenbuchung bekommt das Datum 20.07.2026 – an diesem Tag hast du '
            '„Haushaltskonto“ geschlossen.'),
        findsOneWidget);
    expect(_imDialog(find.byType(CheckboxListTile)), findsNothing);
    expect(_frei(tester), isTrue);
    expect(_imDialog(find.textContaining('mehr als 31 Tage vor dieser Buchung')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Gegenkonto, Schließtag 50 Tage vor der Buchung: kein Anlegen, '
      'nur der Satz', (tester) async {
    final db = await _start(
        tester, _haushaltskonto(geschlossen: _tag(2026, 7, 20), buchung: _tag(2026, 9, 8)));
    final vorher = await _buchungen(tester, db);
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');

    expect(_wege(tester), [Gegenbuchungsweg.gegenkontoLeeren]);
    expect(_imDialog(find.textContaining('Eingang dort eintragen')), findsNothing);
    final satz = _text('„Haushaltskonto“ hast du am 20.07.2026 geschlossen – mehr als 31 Tage '
        'vor dieser Buchung. Eine Gegenbuchung dort würde nicht mehr zu ihr passen.');
    expect(satz, findsOneWidget);
    final stil = tester.widget<Text>(satz).style!;
    expect(stil.fontSize, 12);
    expect(stil.color, AppFarben.textSekundaer);
    // Der Satz steht an der Stelle des Wegs, vor „Es kam nie an“ und bündig mit dessen Titel.
    final nieAn = tester.getTopLeft(_text('Es kam nie an (z. B. Rücklastschrift)'));
    expect(tester.getTopLeft(satz).dy, lessThan(nieAn.dy));
    expect(tester.getTopLeft(satz).dx, nieAn.dx);
    expect(_gewaehlterWeg(tester), isNull);
    expect(_imDialog(find.byType(TextFormField)), findsNothing);
    expect(_frei(tester), isFalse);
    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(await _buchungen(tester, db), vorher);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Gegenkonto: das Kästchen zählt nur Buchungen bis 31 Tage nach dem '
      'Schließtag', (tester) async {
    final lage = _haushaltskonto(geschlossen: _tag(2026, 7, 20))
      ..abgang('Giro', _tag(2026, 7, 10), 'Haushaltsgeld Nachzahlung', 500, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 8, 15), 'Haushaltsgeld August', 500, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 9, 8), 'Haushaltsgeld September', 500, 'Haushaltskonto');
    final db = await _start(tester, lage);
    List<int> fehlend() =>
        _container(tester).read(gegenbuchungslageProvider).requireValue.fehlend.toList();
    expect(fehlend(), hasLength(4));
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');

    expect(
        _text('Auch für die 2 weiteren Buchungen mit Gegenkonto „Haushaltskonto“, denen die '
            'Gegenbuchung fehlt – jede mit ihrem eigenen Datum, spätestens am 20.07.2026'),
        findsOneWidget);
    await _tippe(tester, _imDialog(find.byType(CheckboxListTile)));
    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.text('3 Gegenbuchungen angelegt.'), findsOneWidget);
    final neu = [
      for (final b in await _buchungen(tester, db))
        if (b.kontoId == lage['Haushaltskonto']) b.datum,
    ]..sort();
    expect(neu, [_tag(2026, 7, 3), _tag(2026, 7, 10), _tag(2026, 7, 20)]);
    // Nur die Buchung im September bleibt ohne Gegenbuchung.
    expect(fehlend(), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Gegenkonto: 31 Tage nach dem Schließtag zählt mit, 32 nicht',
      (tester) async {
    final lage = _haushaltskonto(geschlossen: _tag(2026, 7, 20))
      ..abgang('Giro', _tag(2026, 7, 10), 'Haushaltsgeld Nachzahlung', 500, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 8, 20), 'Haushaltsgeld Rest', 500, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 8, 21), 'Haushaltsgeld Nachtrag', 500, 'Haushaltskonto');
    final db = await _start(tester, lage);
    List<int> fehlend() =>
        _container(tester).read(gegenbuchungslageProvider).requireValue.fehlend.toList();
    expect(fehlend(), hasLength(4));
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');

    expect(
        _text('Auch für die 2 weiteren Buchungen mit Gegenkonto „Haushaltskonto“, denen die '
            'Gegenbuchung fehlt – jede mit ihrem eigenen Datum, spätestens am 20.07.2026'),
        findsOneWidget);
    await _tippe(tester, _imDialog(find.byType(CheckboxListTile)));
    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.text('3 Gegenbuchungen angelegt.'), findsOneWidget);
    final neu = [
      for (final b in await _buchungen(tester, db))
        if (b.kontoId == lage['Haushaltskonto']) b.datum,
    ]..sort();
    expect(neu, [_tag(2026, 7, 3), _tag(2026, 7, 10), _tag(2026, 7, 20)]);
    // Nur die Buchung 32 Tage nach dem Schließtag bleibt ohne Gegenbuchung.
    expect(fehlend(), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('geschlossenes Gegenkonto: weitere Buchungen nur bis zum Schließtag ohne Zusatz',
      (tester) async {
    final lage = _haushaltskonto(geschlossen: _tag(2026, 7, 20))
      ..abgang('Giro', _tag(2026, 7, 10), 'Haushaltsgeld Nachzahlung', 500, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 9, 8), 'Haushaltsgeld September', 500, 'Haushaltskonto');
    await _start(tester, lage);
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');
    expect(
        _text('Auch für die eine weitere Buchung mit Gegenkonto „Haushaltskonto“, der die '
            'Gegenbuchung fehlt – mit ihrem eigenen Datum'),
        findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Kästchen für weitere Buchungen in Einzahl und Mehrzahl, fehlt bei null',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Haushaltskonto', kontoartGemeinschaftskonto, 0, _tag(2026, 1, 1))
      ..konto('Visa', kontoartKreditkarte, 0, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 0, _tag(2026, 1, 1))
      ..abgang('Giro', _tag(2026, 5, 3), 'Haushaltsgeld Mai', 400, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 6, 3), 'Haushaltsgeld Juni', 400, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 7, 3), 'Haushaltsgeld Juli', 400, 'Haushaltskonto')
      ..abgang('Giro', _tag(2026, 5, 10), 'Kartenausgleich Mai', 90, 'Visa')
      ..abgang('Giro', _tag(2026, 6, 10), 'Kartenausgleich Juni', 80, 'Visa')
      ..abgang('Giro', _tag(2026, 5, 20), 'Sparrate Mai', 50, 'Tagesgeld');
    await _start(tester, lage);

    await _oeffne(tester, 'Haushaltsgeld Mai');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');
    final mehrzahl = _text('Auch für die 2 weiteren Buchungen mit Gegenkonto „Haushaltskonto“, '
        'denen die Gegenbuchung fehlt – jede mit ihrem eigenen Datum');
    expect(mehrzahl, findsOneWidget);
    final kaestchen = tester.widget<CheckboxListTile>(_imDialog(find.byType(CheckboxListTile)));
    expect(kaestchen.value, isFalse);
    expect(kaestchen.dense, isTrue);
    expect(kaestchen.controlAffinity, ListTileControlAffinity.leading);
    // Unter dem Datumsfeld.
    expect(tester.getTopLeft(mehrzahl).dy,
        greaterThan(tester.getTopLeft(_imDialog(find.byType(TextFormField))).dy));
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));

    await _oeffne(tester, 'Kartenausgleich Mai');
    await _waehle(tester, 'Das Geld kam auf „Visa“ an – Eingang dort eintragen');
    expect(
        _text('Auch für die eine weitere Buchung mit Gegenkonto „Visa“, der die Gegenbuchung '
            'fehlt – mit ihrem eigenen Datum'),
        findsOneWidget);
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));

    await _oeffne(tester, 'Sparrate Mai');
    await _waehle(tester, 'Das Geld kam auf „Tagesgeld“ an – Eingang dort eintragen');
    expect(_imDialog(find.byType(CheckboxListTile)), findsNothing);
    expect(_imDialog(find.textContaining('Auch für')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Was war es ohne Vorwahl mit Hinweis, Kategorie vorbelegt oder leer, Kästchen '
      'erst nach der Wahl mit Zusatz', (tester) async {
    await _start(tester, _sparkonto());
    await _oeffne(tester, 'Gutschrift Sparen');
    await _waehle(tester, _anlegenSparen);

    expect(_text('Was war es?'), findsOneWidget);
    expect(tester.widget<RadioGroup<bool>>(_imDialog(find.byType(RadioGroup<bool>))).groupValue,
        isNull);
    expect(_text('Bitte wähle Sparrate oder Umschichten.'), findsOneWidget);
    // Das Datumsfeld steht schon, das Kästchen noch nicht.
    expect(_imDialog(find.widgetWithText(TextFormField, 'Datum auf „Giro“')), findsOneWidget);
    expect(_imDialog(find.byType(CheckboxListTile)), findsNothing);
    expect(_imDialog(find.byType(DropdownButtonFormField<String>)), findsNothing);
    expect(_frei(tester), isFalse);

    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(_text('Bitte wähle Sparrate oder Umschichten.'), findsNothing);
    expect(_kategorieDerSparrate(tester), _sparen);
    expect(
        tester.getSize(_imDialog(find.byType(DropdownButtonFormField<String>))).width, 280);
    expect(
        _text('Auch für die 2 weiteren Buchungen mit Gegenkonto „Giro“, denen die Gegenbuchung '
            'fehlt – jede mit ihrem eigenen Datum, ebenfalls als „Sparrate“'),
        findsOneWidget);
    expect(_frei(tester), isTrue);
    // Reihenfolge: Frage, Kategorie, Datum, Kästchen.
    final oben = [
      _text('Was war es?'),
      _imDialog(find.byType(DropdownButtonFormField<String>)),
      _imDialog(find.byType(TextFormField)),
      _imDialog(find.byType(CheckboxListTile)),
    ].map((f) => tester.getTopLeft(f).dy).toList();
    expect(oben, [...oben]..sort());

    await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
    expect(
        _text('Auch für die 2 weiteren Buchungen mit Gegenkonto „Giro“, denen die Gegenbuchung '
            'fehlt – jede mit ihrem eigenen Datum, ebenfalls als „Umschichten“'),
        findsOneWidget);
    expect(_imDialog(find.byType(DropdownButtonFormField<String>)), findsNothing);
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));

    // Ohne Stichwort zum Sparkonto bleibt die Kategorie leer.
    await _oeffne(tester, 'Gutschrift Bausparrate');
    await _waehle(tester, _anlegenSparen);
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(_kategorieDerSparrate(tester), isNull);
    expect(_text('Bitte wähle eine Kategorie.'), findsOneWidget);
    expect(_imDialog(find.textContaining('Danach steht')), findsNothing);
    expect(_frei(tester), isFalse);
    await _tippe(tester, _imDialog(find.byType(DropdownButtonFormField<String>)));
    await _tippe(tester, find.text('Kinder').last);
    expect(_text('Bitte wähle eine Kategorie.'), findsNothing);
    expect(_frei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('Wirkungszeile für Sparrate und Umschichten', (tester) async {
    await _start(tester, _sparkonto());
    await _oeffne(tester, 'Gutschrift Sparen');
    await _waehle(tester, _anlegenSparen);
    expect(_imDialog(find.textContaining('Danach steht')), findsNothing);

    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    final sparrate = _text('Danach steht „Gutschrift Sparen“ auf „Giro“ als Ausgabe Sparen & '
        'Vorsorge 300,00 €; dieser Eingang auf „Tagesgeld“ ist die Umbuchung dazu.');
    expect(sparrate, findsOneWidget);
    // Zwischen Kategorie und Datumsfeld.
    expect(tester.getTopLeft(sparrate).dy,
        greaterThan(tester.getTopLeft(_imDialog(find.byType(DropdownButtonFormField<String>))).dy));
    expect(tester.getTopLeft(sparrate).dy,
        lessThan(tester.getTopLeft(_imDialog(find.byType(TextFormField))).dy));

    await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
    expect(
        _text('Danach steht „Gutschrift Sparen“ auf „Giro“ als Umbuchung auf „Tagesgeld“ und '
            'zählt nicht als Ausgabe.'),
        findsOneWidget);
    expect(sparrate, findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Es kam nie an: Satz ohne Kästchen', (tester) async {
    final lage = _haushaltskonto()
      ..abgang('Giro', _tag(2026, 8, 3), 'Dauerauftrag Haushaltsgeld August', 500,
          'Haushaltskonto');
    await _start(tester, lage);
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld August');
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');
    expect(
        _text('Die Buchung bleibt „Umbuchung (Abgang)“ unter „Umbuchung“, nur ohne Gegenkonto. '
            'War es eine Ausgabe oder Einnahme, nimm unten „Buchung bearbeiten …“.'),
        findsOneWidget);
    expect(_imDialog(find.byType(CheckboxListTile)), findsNothing);
    expect(_frei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('Liste der Umsätze: ein Eintrag vorgewählt; von zweien die einzige Umbuchung samt '
      'Weg vorgewählt', (tester) async {
    final lage = _haushaltskonto()
      ..konto('Visa', kontoartKreditkarte, -200, _tag(2026, 4, 1))
      ..buchung('Haushaltskonto', _tag(2026, 7, 4), 'Gutschrift Jana', buchungstypEinnahme,
          'Sonstiges', 500)
      ..buchung('Haushaltskonto', _tag(2026, 7, 11), 'Einzahlung', buchungstypUmbuchungZugang,
          buchungskategorieUmbuchung, 500)
      ..buchung('Giro', _tag(2026, 4, 15), 'Kreditkarte Visa Abrechnung', buchungstypAusgabe,
          'Sonstiges', 200)
      ..zugang('Visa', _tag(2026, 4, 4), 'Zahlung erhalten Danke', 200, 'Giro');
    await _start(tester, lage);

    // Genau ein Umsatz: vorgewählt, Wirkungszeile sofort.
    await _oeffne(tester, 'Zahlung erhalten Danke');
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    expect(_text('Welcher Umsatz auf „Giro“ ist es?'), findsOneWidget);
    expect(_text('Giro · 15.04. · 200,00 € · „Kreditkarte Visa Abrechnung“ · Ausgabe Sonstiges'),
        findsOneWidget);
    expect(tester.widget<RadioGroup<int>>(_imDialog(find.byType(RadioGroup<int>))).groupValue, 0);
    expect(_text('Bitte wähle den Umsatz.'), findsNothing);
    expect(
        _text('Danach zählt „Kreditkarte Visa Abrechnung“ vom 15.04. nicht mehr als Ausgabe '
            '(Sonstiges im April 2026 −200,00 €). Kontostände bleiben.'),
        findsOneWidget);
    expect(_frei(tester), isTrue);
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));

    // Zwei Umsätze, der nächste zuerst; der einzige vom Typ Umbuchung ist mit
    // dem Weg vorgewählt.
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.verbinden);
    final eintraege = [
      for (final r in tester
          .widgetList<RadioListTile<int>>(_imDialog(find.byType(RadioListTile<int>))))
        _n((r.title! as Text).data!),
    ];
    expect(eintraege, [
      'Haushaltskonto · 04.07. · 500,00 € · „Gutschrift Jana“ · Einnahme Sonstiges',
      'Haushaltskonto · 11.07. · 500,00 € · „Einzahlung“ · Umbuchung (Zugang)',
    ]);
    expect(tester.widget<RadioGroup<int>>(_imDialog(find.byType(RadioGroup<int>))).groupValue, 1);
    expect(_text('Bitte wähle den Umsatz.'), findsNothing);
    expect(
        _text('Danach gehören „Einzahlung“ vom 11.07. auf „Haushaltskonto“ und diese Buchung '
            'zusammen. Kontostände bleiben.'),
        findsOneWidget);
    expect(_frei(tester), isTrue);

    await _tippe(tester, _text(eintraege.first));
    expect(_text('Bitte wähle den Umsatz.'), findsNothing);
    expect(
        _text('Danach zählt „Gutschrift Jana“ vom 04.07. nicht mehr als Einnahme (Sonstiges im '
            'Juli 2026 −500,00 €). Kontostände bleiben.'),
        findsOneWidget);
    final kaestchen = tester.widget<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)));
    expect(kaestchen.titel, 'Neues Stichwort „Gutschrift Jana“: künftig Geld von „Giro“');
    expect(_frei(tester), isTrue);

    // Ein anderer Eintrag gilt mit seiner eigenen Wirkung.
    await _tippe(tester, _text(eintraege.last));
    expect(
        _text('Danach gehören „Einzahlung“ vom 11.07. auf „Haushaltskonto“ und diese Buchung '
            'zusammen. Kontostände bleiben.'),
        findsOneWidget);
    expect(_imDialog(find.textContaining('nicht mehr als Einnahme')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Zahlung: Sparrate nur, wenn wählbar', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..konto('Bausparen', kontoartTagesgeld, 0, _tag(2026, 1, 1))
      ..vertrag('Sparvertrag', _sparen, 150)
      ..vertrag('Bausparvertrag', _sparen, 80, zielkonto: 'Bausparen')
      ..zahlung('Giro', _tag(2026, 6, 1), 'Sparvertrag', 150, 'Sparvertrag Rate')
      ..zahlung('Giro', _tag(2026, 6, 2), 'Bausparvertrag', 80, 'Bausparvertrag Rate')
      ..zugang('Tagesgeld', _tag(2026, 6, 9), 'Gutschrift Sparvertrag', 150, 'Giro')
      ..zugang('Tagesgeld', _tag(2026, 6, 12), 'Gutschrift Bausparen', 80, 'Giro');
    await _start(tester, lage);

    // Der Vertrag kann sich das Tagesgeld merken: „Was war es?“ mit Sparrate.
    await _oeffne(tester, 'Gutschrift Sparvertrag');
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    expect(_text('Giro · 01.06. · 150,00 € · „Sparvertrag Rate“ · Zahlung Sparvertrag'),
        findsOneWidget);
    expect(_text('Was war es?'), findsOneWidget);
    expect(_frei(tester), isFalse);
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(
        _text('Danach bleibt „Sparvertrag Rate“ vom 01.06. Zahlung an „Sparvertrag“ über '
            '150,00 €; diese Buchung ist der Eingang dazu.'),
        findsOneWidget);
    final kaestchen = tester.widget<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)));
    expect(kaestchen.titel, 'Vertrag „Sparvertrag“ merkt sich das Zielkonto „Tagesgeld“');
    expect(kaestchen.angehakt, isTrue);
    expect(_frei(tester), isTrue);
    await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
    expect(
        _text('Die Zahlung an „Sparvertrag“ wird zur Umbuchung auf „Tagesgeld“ – sie zählt nicht '
            'mehr als Ausgabe.'),
        findsOneWidget);
    expect(_imDialog(find.byType(Kaestchenzeile)), findsNothing);
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));

    // Der Vertrag nennt ein anderes Zielkonto: Umschichten ohne Frage.
    await _oeffne(tester, 'Gutschrift Bausparen');
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    expect(_text('Was war es?'), findsNothing);
    expect(
        _text('Die Zahlung an „Bausparvertrag“ wird zur Umbuchung auf „Tagesgeld“ – sie zählt '
            'nicht mehr als Ausgabe.'),
        findsOneWidget);
    expect(_frei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('Zahlung als Sparrate ohne Haken am Zielkonto: Übernehmen gesperrt mit Satz, mit '
      'Haken verbunden', (tester) async {
    const ohneHaken = 'Ohne den Haken ändert sich nichts: Erst das Zielkonto am Vertrag '
        'verbindet die Zahlung mit dieser Buchung.';
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..vertrag('Sparvertrag', _sparen, 150)
      ..zahlung('Giro', _tag(2026, 6, 1), 'Sparvertrag', 150, 'Sparvertrag Rate')
      ..zugang('Tagesgeld', _tag(2026, 6, 9), 'Gutschrift Sparvertrag', 150, 'Giro');
    final db = await _start(tester, lage);
    Future<List<Object>> bestand() async => [
          ...await _buchungen(tester, db),
          ...(await tester.runAsync(() => db.select(db.zahlungen).get()))!,
          ...(await tester.runAsync(() => db.select(db.vertraege).get()))!,
        ];
    final vorher = await bestand();
    Kaestchenzeile kaestchen() =>
        tester.widget<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)));

    await _oeffne(tester, 'Gutschrift Sparvertrag');
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    // Vorgewählt: Der Vertrag merkt sich das Tagesgeld.
    expect(kaestchen().angehakt, isTrue);
    expect(_frei(tester), isTrue);
    expect(_text(ohneHaken), findsNothing);

    // Ohne den Haken schriebe die Wahl nichts.
    await _tippe(tester, _imDialog(find.byType(Checkbox)));
    expect(kaestchen().angehakt, isFalse);
    expect(_frei(tester), isFalse);
    expect(_text(ohneHaken), findsOneWidget);
    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(await bestand(), vorher);

    // Umschichten schreibt auch ohne Kästchen: frei, kein Satz.
    await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
    expect(_imDialog(find.byType(Kaestchenzeile)), findsNothing);
    expect(_frei(tester), isTrue);
    expect(_text(ohneHaken), findsNothing);

    // Zurück zur Sparrate, Haken heraus und wieder hinein.
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    await _tippe(tester, _imDialog(find.byType(Checkbox)));
    expect(_frei(tester), isFalse);
    await _tippe(tester, _imDialog(find.byType(Checkbox)));
    expect(kaestchen().angehakt, isTrue);
    expect(_frei(tester), isTrue);
    expect(_text(ohneHaken), findsNothing);

    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.text('Verbunden.'), findsOneWidget);
    final vertraege = (await tester.runAsync(() => db.select(db.vertraege).get()))!;
    expect(vertraege.single.zielkontoId, lage['Tagesgeld']);
    expect(find.text(_kennzeichen), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Abbrechen und Esc ändern nichts', (tester) async {
    final db = await _start(tester, _haushaltskonto());
    final vorher = await _buchungen(tester, db);

    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Abbrechen')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(await _buchungen(tester, db), vorher);

    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(await _buchungen(tester, db), vorher);
    expect(find.byType(SnackBar), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Enter übernimmt nur, wenn Übernehmen frei ist', (tester) async {
    final lage = _haushaltskonto(geschlossen: _tag(2026, 7, 20));
    final db = await _start(tester, lage);
    final vorher = await _buchungen(tester, db);
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Das Geld kam auf „Haushaltskonto“ an – Eingang dort eintragen');

    // Das Datumsfeld zeigt einen Fehler: Enter schreibt nichts.
    await _datum(tester, 'Haushaltskonto', '25.07.2026');
    expect(_fehlertexte(tester), isNotEmpty);
    expect(_frei(tester), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(await _buchungen(tester, db), vorher);

    // Mit gültigem Datum schreibt Enter und schließt den Dialog.
    await _datum(tester, 'Haushaltskonto', '15.07.2026');
    expect(_frei(tester), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.text('Gegenbuchung angelegt.'), findsOneWidget);
    final neu = (await _buchungen(tester, db)).where((b) => !vorher.contains(b)).toList();
    expect(neu, hasLength(1));
    expect(neu.single.kontoId, lage['Haushaltskonto']);
    expect(neu.single.datum, _tag(2026, 7, 15));
    expect(neu.single.typ, buchungstypUmbuchungZugang);
    await beendeApp(tester);
  });

  testWidgets('Buchung bearbeiten öffnet den Buchungsdialog der Buchung', (tester) async {
    await _start(tester, _haushaltskonto());
    // Der Klick auf die übrige Zeile öffnet wie bisher den Buchungsdialog.
    await tester.enterText(find.widgetWithText(TextField, 'Buchung oder Kategorie suchen'),
        'Dauerauftrag Haushaltsgeld');
    await tester.pumpAndSettle();
    await _tippe(tester,
        find.descendant(
            of: find.byType(Datentabelle), matching: find.text('Dauerauftrag Haushaltsgeld')));
    expect(find.byType(BuchungDialog), findsOneWidget);
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    await _tippe(tester,
        find.descendant(of: find.byType(BuchungDialog), matching: find.text('Abbrechen')));

    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _tippe(tester, _imDialog(find.widgetWithText(TextButton, 'Buchung bearbeiten …')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.byType(BuchungDialog), findsOneWidget);
    expect(tester.widget<BuchungDialog>(find.byType(BuchungDialog)).bisher?.beschreibung,
        'Dauerauftrag Haushaltsgeld');
    await beendeApp(tester);
  });

  testWidgets('ein Zugang weit gepaart mit der Zahlung eines Vertrags: kein „Gegenbuchung anlegen“',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1))
      ..vertrag('Sparplan', _sparen, 150, zielkonto: 'Tagesgeld')
      ..zahlung('Giro', _tag(2026, 6, 1), 'Sparplan', 150, 'Sparplan Juni')
      ..zugang('Tagesgeld', _tag(2026, 6, 20), 'Sparplan', 150, 'Giro');
    final db = await _start(tester, lage);
    final paare = _container(tester).read(gegenbuchungslageProvider).requireValue.paare;
    expect([for (final p in paare) (p.andereIstZahlung, p.weit)], [(true, true)]);

    await tester.enterText(find.widgetWithText(TextField, 'Buchung oder Kategorie suchen'),
        'Sparplan');
    await tester.pumpAndSettle();
    await _tippe(tester, find.ancestor(
        of: find.text('Sparplan'), matching: find.byType(InkWell)).first);
    final dialog = find.byType(BuchungDialog);
    expect(dialog, findsOneWidget);
    expect(find.text('Gegenbuchung anlegen'), findsNothing);
    await _tippe(tester, find.descendant(of: dialog, matching: find.text('Speichern')));
    expect(dialog, findsNothing);
    expect(await _buchungen(tester, db), hasLength(1));
    final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
    expect(zahlungen, hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('eine Buchung auf einem unbekannten Konto: kein Kennzeichen, der Dialog hält stand',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 1000, _tag(2026, 1, 1));
    // Eine fremd bearbeitete Datenbank: Konto 99 gibt es nicht.
    lage._schritte.add((db) => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 3, 1),
          beschreibung: 'Uebertrag Altbestand',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 200,
          kontoId: const Value(99),
          gegenkontoId: Value(lage['Tagesgeld']),
        )));
    // Eine leere Kontospalte gehört weiter zum Konto aus der Umstellung.
    lage._schritte.add((db) => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 4, 1),
          beschreibung: 'Uebertrag ohne Konto',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 250,
          gegenkontoId: Value(lage['Tagesgeld']),
        )));
    final db = await _start(tester, lage);
    final buchungen = await _buchungen(tester, db);
    final id = buchungen.singleWhere((b) => b.beschreibung == 'Uebertrag Altbestand').id;
    final ohneKonto = buchungen.singleWhere((b) => b.beschreibung == 'Uebertrag ohne Konto');
    expect(ohneKonto.kontoId, isNull);
    final gegen = _container(tester).read(gegenbuchungslageProvider).requireValue;
    expect([for (final b in gegen.buchungen) (b.id, b.kontoId)], [(ohneKonto.id, lage['Giro'])]);
    expect(gegen.fehlend, {ohneKonto.id});
    expect(find.text('Uebertrag Altbestand'), findsOneWidget);
    expect(
        find.descendant(
            of: find.ancestor(of: find.text('Uebertrag Altbestand'), matching: find.byType(InkWell))
                .first,
            matching: find.text(_kennzeichen)),
        findsNothing);
    expect(find.text(_kennzeichen), findsOneWidget);

    final kontext = tester.element(find.byType(Seitenleiste));
    final ergebnis = showDialog<Gegenbuchungsergebnis>(
        context: kontext, builder: (_) => GegenbuchungFehltDialog(buchungId: id));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_text('Für diese Buchung fehlt keine Gegenbuchung mehr.'), findsOneWidget);
    await _tippe(tester, _imDialog(find.text('Abbrechen')));
    expect(await ergebnis, isNull);
    await beendeApp(tester);
  });

  testWidgets('Laden zeigt den Ladekreis, Fehler den Satz und nur Abbrechen', (tester) async {
    AsyncValue<Gegenbuchungslage> wert = const AsyncLoading();
    await _start(tester, _haushaltskonto(),
        ueberschreiben: [gegenbuchungslageProvider.overrideWith((ref) => wert)]);
    final kontext = tester.element(find.byType(Seitenleiste));
    final ergebnis =
        showDialog<Gegenbuchungsergebnis>(
            context: kontext, builder: (_) => const GegenbuchungFehltDialog(buchungId: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_imDialog(find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(_imDialog(find.text('Übernehmen')), findsNothing);

    wert = AsyncError(StateError('Lesefehler'), StackTrace.empty);
    _container(tester).invalidate(gegenbuchungslageProvider);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_imDialog(find.byType(CircularProgressIndicator)), findsNothing);
    expect(
        _text('Die Daten für diesen Dialog konnten nicht geladen werden: Bad state: Lesefehler'),
        findsOneWidget);
    expect(_imDialog(find.byType(TextButton)), findsOneWidget);
    expect(_imDialog(find.text('Übernehmen')), findsNothing);
    expect(_imDialog(find.byType(RadioListTile<Gegenbuchungsweg>)), findsNothing);
    await tester.tap(_imDialog(find.text('Abbrechen')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await ergebnis, isNull);
    await beendeApp(tester);
  });

  testWidgets('Buchung inzwischen gepaart: keine Gegenbuchung mehr', (tester) async {
    final lage = _haushaltskonto();
    final db = await _start(tester, lage);
    await _oeffne(tester, 'Dauerauftrag Haushaltsgeld');
    await _waehle(tester, 'Es kam nie an (z. B. Rücklastschrift)');

    await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 7, 4),
          beschreibung: 'Haushaltsgeld von Giro',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungZugang,
          betrag: 500,
          kontoId: Value(lage['Haushaltskonto']),
          gegenkontoId: Value(lage['Giro']),
        )));
    await tester.pumpAndSettle();
    expect(_text('Für diese Buchung fehlt keine Gegenbuchung mehr.'), findsOneWidget);
    expect(_imDialog(find.byType(RadioListTile<Gegenbuchungsweg>)), findsNothing);
    expect(_imDialog(find.text('Übernehmen')), findsNothing);
    await _tippe(tester, _imDialog(find.text('Abbrechen')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('längste Fassung bei 1100 × 700 ohne Überlauf, Übernehmen nach Rollen erreichbar',
      (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 6, 1))
      ..buchung('Giro', _tag(2026, 6, 15), 'Dauerauftrag Sparen Tagesgeld', buchungstypAusgabe,
          _sparen, 300)
      ..buchung('Giro', _tag(2026, 6, 12), 'Ueberweisung Handwerker', buchungstypAusgabe,
          'Wohnen', 300)
      ..buchung('Giro', _tag(2026, 6, 22), 'Ueberweisung Ferienhaus', buchungstypAusgabe,
          'Freizeit & Urlaub', 300)
      ..zugang('Tagesgeld', _tag(2026, 6, 16), 'Gutschrift Sparen', 300, 'Giro');
    await _start(tester, lage);
    await _oeffne(tester, 'Gutschrift Sparen');
    await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
    expect(_imDialog(find.byType(RadioListTile<int>)), findsNWidgets(3));
    await _tippe(tester, _imDialog(find.byType(RadioListTile<int>)).first);
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(
        _text('Danach bleibt „Dauerauftrag Sparen Tagesgeld“ vom 15.06. Ausgabe Sparen & '
            'Vorsorge 300,00 €; diese Buchung ist der Eingang dazu.'),
        findsOneWidget);
    expect(_imDialog(find.byType(Kaestchenzeile)), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Der Dialog bleibt 608 breit.
    expect(
        tester.getSize(find.descendant(
            of: find.byType(GegenbuchungFehltDialog),
            matching: find.byType(SingleChildScrollView))).width,
        608);

    final knopf = _imDialog(find.widgetWithText(FilledButton, 'Übernehmen'));
    await tester.ensureVisible(knopf);
    await tester.pumpAndSettle();
    expect(tester.getRect(knopf).bottom, lessThanOrEqualTo(700));
    expect(_frei(tester), isTrue);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('vor dem Anfangsstand an einem Zugang auf einem Sparkonto: keine Frage nach '
      'Sparrate, Übernehmen sofort frei', (tester) async {
    final lage = _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 7, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..zugang('Tagesgeld', _tag(2026, 7, 5), 'Gutschrift Sparen Juli', 300, 'Giro');
    await _start(tester, lage);
    await _oeffne(tester, 'Gutschrift Sparen Juli');
    expect(
        _text('Nur wählen, wenn das Geld vor dem 01.07.2026 von „Giro“ abging und deshalb im '
            'Anfangsstand schon fehlt.'),
        findsOneWidget);
    await _waehle(tester, 'Es ging vor dem 01.07.2026 von „Giro“ ab – vor deinem Anfangsstand');
    expect(_text('Was war es?'), findsNothing);
    expect(_imDialog(find.byType(DropdownButtonFormField<String>)), findsNothing);
    expect(_imDialog(find.byType(CheckboxListTile)), findsNothing);
    expect(
        _text('Die Gegenbuchung bekommt das Datum 30.06.2026, den Tag vor dem Anfangsstand. Der '
            'Stand von „Giro“ ändert sich dadurch nicht.'),
        findsOneWidget);
    expect(_frei(tester), isTrue);
    await beendeApp(tester);
  });

  testWidgets('Wegwechsel behält die Eingaben, es gilt nur der gewählte Weg', (tester) async {
    await _start(tester, _sparkonto());
    await _oeffne(tester, 'Gutschrift Sparen');
    await _waehle(tester, _anlegenSparen);
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    await _datum(tester, 'Giro', '01.01.2025');
    expect(_frei(tester), isFalse);

    await _waehle(tester, 'Es kam nie von dort (z. B. Rücklastschrift)');
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.gegenkontoLeeren);
    expect(_text('Was war es?'), findsNothing);
    expect(_frei(tester), isTrue);

    await _waehle(tester, _anlegenSparen);
    expect(tester.widget<RadioGroup<bool>>(_imDialog(find.byType(RadioGroup<bool>))).groupValue,
        isTrue);
    expect(_kategorieDerSparrate(tester), _sparen);
    expect(
        tester
            .widget<TextFormField>(
                _imDialog(find.widgetWithText(TextFormField, 'Datum auf „Giro“')))
            .controller!
            .text,
        '01.01.2025');
    expect(_frei(tester), isFalse);
    await beendeApp(tester);
  });

  testWidgets('ein Stichwort mit Ziel Zahlungen ändert die vorbelegte Kategorie der Sparrate '
      'nicht', (tester) async {
    await _start(tester, _sparkonto(stichwortZuZahlungen: true));
    await _oeffne(tester, 'Gutschrift Sparen');
    await _waehle(tester, _anlegenSparen);
    await _waehle(tester, 'Sparrate – bleibt Ausgabe');
    expect(_kategorieDerSparrate(tester), isNull);
    expect(_text('Bitte wähle eine Kategorie.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('das Gegenstück steht schon als Umbuchung ohne Gegenkonto: „verbinden“ und diese '
      'Umbuchung vorgewählt, Übernehmen verbindet ohne neue Buchung', (tester) async {
    final lage = _ruecklage();
    final db = await _start(tester, lage);
    final vorher = await _buchungen(tester, db);
    expect(vorher, hasLength(2));
    final gutschrift = vorher.singleWhere((b) => b.beschreibung == 'Gutschrift Ruecklage');
    expect(gutschrift.gegenkontoId, isNull);
    expect(_container(tester).read(gegenbuchungslageProvider).requireValue.fehlend, hasLength(1));

    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.verbinden);
    expect(_text('Welcher Umsatz auf „Tagesgeld“ ist es?'), findsOneWidget);
    expect(
        _text('Tagesgeld · 09.03. · 200,00 € · „Gutschrift Ruecklage“ · Umbuchung (Zugang)'),
        findsOneWidget);
    expect(_gewaehlterUmsatz(tester), 0);
    expect(_text('Bitte wähle den Umsatz.'), findsNothing);
    expect(
        _text('Danach gehören „Gutschrift Ruecklage“ vom 09.03. auf „Tagesgeld“ und diese '
            'Buchung zusammen. Kontostände bleiben.'),
        findsOneWidget);
    // Der Weg „anlegen“ steht weiter zur Wahl, nur nicht vorgewählt.
    expect(_wege(tester), contains(Gegenbuchungsweg.anlegen));
    expect(_frei(tester), isTrue);
    // Geschrieben ist noch nichts.
    expect(await _buchungen(tester, db), vorher);

    await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
    expect(find.byType(GegenbuchungFehltDialog), findsNothing);
    expect(find.text('Verbunden.'), findsOneWidget);
    final nachher = await _buchungen(tester, db);
    expect(nachher, hasLength(2));
    expect(nachher.singleWhere((b) => b.id == gutschrift.id).gegenkontoId, lage['Giro']);
    final g = _container(tester).read(gegenbuchungslageProvider).requireValue;
    expect(g.fehlend, isEmpty);
    expect(g.paare, hasLength(1));
    expect(find.text(_kennzeichen), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zwei Umbuchungen oder keine: ohne Vorwahl wie bisher', (tester) async {
    await _start(tester, _ruecklage(zweite: true));
    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_gewaehlterWeg(tester), isNull);
    expect(_frei(tester), isFalse);
    await _waehle(tester, _verbindenRuecklage);
    expect(_imDialog(find.byType(RadioListTile<int>)), findsNWidgets(2));
    expect(_gewaehlterUmsatz(tester), isNull);
    expect(_text('Bitte wähle den Umsatz.'), findsOneWidget);
    expect(_imDialog(find.textContaining('Danach')), findsNothing);
    expect(_imDialog(find.byType(Kaestchenzeile)), findsNothing);
    expect(_frei(tester), isFalse);
    await beendeApp(tester);
  });

  testWidgets('ohne Vorwahl geöffnet: wählt auch nicht vor, wenn nach neuen Daten nur noch eine '
      'Umbuchung dasteht', (tester) async {
    final db = await _start(tester, _ruecklage(zweite: true));
    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_gewaehlterWeg(tester), isNull);

    // Die zweite Umbuchung verschwindet; es bleibt genau eine.
    final nachtrag = (await _buchungen(tester, db))
        .singleWhere((b) => b.beschreibung == 'Gutschrift Ruecklage Nachtrag');
    await tester.runAsync(
        () => (db.delete(db.buchungen)..where((t) => t.id.equals(nachtrag.id))).go());
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(_gewaehlterWeg(tester), isNull);
    expect(_frei(tester), isFalse);
    await _waehle(tester, _verbindenRuecklage);
    expect(_imDialog(find.byType(RadioListTile<int>)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die vorgewählte Umbuchung verschwindet: kein anderer Umsatz rückt nach, '
      'Übernehmen gesperrt', (tester) async {
    final db = await _start(tester, _ruecklage(mitEinnahme: true));
    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.verbinden);
    expect(_imDialog(find.byType(RadioListTile<int>)), findsNWidgets(2));
    expect(_gewaehlterUmsatz(tester), 0);
    expect(_frei(tester), isTrue);

    final gutschrift = (await _buchungen(tester, db))
        .singleWhere((b) => b.beschreibung == 'Gutschrift Ruecklage');
    await tester.runAsync(
        () => (db.delete(db.buchungen)..where((t) => t.id.equals(gutschrift.id))).go());
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(_imDialog(find.byType(RadioListTile<int>)), findsOneWidget);
    expect(_gewaehlterUmsatz(tester), isNull);
    expect(_text('Bitte wähle den Umsatz.'), findsOneWidget);
    expect(_frei(tester), isFalse);
    // Wählt der Nutzer den Umsatz selbst, geht es weiter wie bisher.
    await _tippe(tester, _text('Tagesgeld · 10.03. · 200,00 € · „Zinsgutschrift“ · '
        'Einnahme Sonstiges'));
    expect(_gewaehlterUmsatz(tester), 0);
    await beendeApp(tester);
  });

  testWidgets('hat der Nutzer die vorgewählte Umbuchung selbst wieder gewählt und verschwindet '
      'sie: der einzige verbleibende Umsatz rückt nach wie bisher', (tester) async {
    final db = await _start(tester, _ruecklage(mitEinnahme: true));
    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.verbinden);
    expect(_gewaehlterUmsatz(tester), 0);

    // Erst die Einnahme, dann wieder die Umbuchung: Beides wählt der Nutzer.
    await _tippe(tester, _text('Tagesgeld · 10.03. · 200,00 € · „Zinsgutschrift“ · '
        'Einnahme Sonstiges'));
    expect(_gewaehlterUmsatz(tester), 1);
    await _tippe(
        tester,
        _text('Tagesgeld · 09.03. · 200,00 € · „Gutschrift Ruecklage“ · Umbuchung (Zugang)'));
    expect(_gewaehlterUmsatz(tester), 0);

    final gutschrift = (await _buchungen(tester, db))
        .singleWhere((b) => b.beschreibung == 'Gutschrift Ruecklage');
    await tester.runAsync(
        () => (db.delete(db.buchungen)..where((t) => t.id.equals(gutschrift.id))).go());
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(_imDialog(find.byType(RadioListTile<int>)), findsOneWidget);
    expect(_gewaehlterUmsatz(tester), 0);
    expect(_text('Bitte wähle den Umsatz.'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('nur eine Einnahme auf dem Gegenkonto: kein Weg vorgewählt, unter „verbinden“ steht '
      'sie wie bisher als einziger Umsatz gewählt', (tester) async {
    await _start(tester, _ruecklage(nurEinnahme: true));
    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_wege(tester).first, Gegenbuchungsweg.verbinden);
    expect(_gewaehlterWeg(tester), isNull);
    expect(_frei(tester), isFalse);
    await _waehle(tester, _verbindenRuecklage);
    expect(_gewaehlterUmsatz(tester), 0);
    await beendeApp(tester);
  });

  testWidgets('nach der Vorwahl „anlegen“ gewählt: bleibt, auch wenn die Daten neu laden',
      (tester) async {
    final lage = _ruecklage();
    final db = await _start(tester, lage);
    await _oeffne(tester, 'Uebertrag Ruecklage');
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.verbinden);

    await _waehle(tester, _anlegenRuecklage);
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.anlegen);
    expect(_imDialog(find.widgetWithText(TextFormField, 'Datum auf „Tagesgeld“')), findsOneWidget);

    // Neue Daten: Der Dialog rechnet neu, wählt aber nicht noch einmal vor.
    await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 3, 20),
          beschreibung: 'Wochenmarkt',
          kategorie: 'Lebensmittel',
          typ: buchungstypAusgabe,
          betrag: 30,
          kontoId: Value(lage['Giro']),
        )));
    await tester.pumpAndSettle();
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    expect(_gewaehlterWeg(tester), Gegenbuchungsweg.anlegen);
    expect(_imDialog(find.byType(RadioGroup<int>)), findsNothing);
    await beendeApp(tester);
  });

  group('Steuerbeleg', () {
    const zurBuchung = 'Der Steuerbeleg zu dieser Buchung bleibt und zählt weiter, ist aber '
        'nicht mehr mit ihr verbunden.';
    const zurZahlung = 'Der Steuerbeleg zu dieser Zahlung bleibt und zählt weiter, ist aber '
        'nicht mehr mit ihr verbunden.';

    _Lage malerarbeiten() => _Lage()
      ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
      ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
      ..buchung('Giro', _tag(2026, 6, 12), 'Malerarbeiten Flur', buchungstypAusgabe, 'Wohnen',
          480)
      ..zugang('Tagesgeld', _tag(2026, 6, 20), 'Gutschrift Sparen', 480, 'Giro');

    testWidgets('der Satz steht 4 unter der Wirkung, nur beim Umschichten', (tester) async {
      final db = await _start(tester, malerarbeiten()..steuerbeleg(buchung: 1));
      await _oeffne(tester, 'Gutschrift Sparen');
      await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
      expect(_text(zurBuchung), findsNothing);
      await _waehle(tester, 'Sparrate – bleibt Ausgabe');
      expect(_text(zurBuchung), findsNothing);
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(_text(zurBuchung), findsOneWidget);
      final wirkung = _text('Danach zählt „Malerarbeiten Flur“ vom 12.06. nicht mehr als Ausgabe '
          '(Wohnen im Juni 2026 −480,00 €). Kontostände bleiben.');
      expect(tester.getTopLeft(_text(zurBuchung)).dy - tester.getBottomLeft(wirkung).dy, 4);
      expect(tester.widget<Text>(_text(zurBuchung)).style, tester.widget<Text>(wirkung).style);

      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(find.byType(GegenbuchungFehltDialog), findsNothing);
      final beleg = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!.single;
      expect((beleg.betrag, beleg.buchungId), (100.0, null));
      await beendeApp(tester);
    });

    testWidgets('ohne Beleg steht der Satz nie da', (tester) async {
      await _start(tester, malerarbeiten());
      await _oeffne(tester, 'Gutschrift Sparen');
      await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(find.textContaining('Steuerbeleg'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung, die zur Umbuchung wird', (tester) async {
      final lage = _Lage()
        ..konto('Giro', kontoartGirokonto, 3000, _tag(2026, 1, 1))
        ..konto('Tagesgeld', kontoartTagesgeld, 5000, _tag(2026, 1, 1))
        ..vertrag('Hausreinigung', 'Wohnen', 85)
        ..zahlung('Giro', _tag(2026, 6, 12), 'Hausreinigung', 85, 'Reinigung Juni')
        ..zugang('Tagesgeld', _tag(2026, 6, 20), 'Gutschrift Sparen', 85, 'Giro')
        ..steuerbeleg(zahlung: 1);
      final db = await _start(tester, lage);
      await _oeffne(tester, 'Gutschrift Sparen');
      await _waehle(tester, 'Die Abbuchung steht schon auf „Giro“');
      expect(_text('Was war es?'), findsOneWidget);
      expect(_text(zurZahlung), findsNothing);
      await _waehle(tester, 'Umschichten – zählt nicht als Ausgabe');
      expect(_text(zurZahlung), findsOneWidget);
      await _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      expect(find.byType(GegenbuchungFehltDialog), findsNothing);
      final beleg = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!.single;
      expect((beleg.betrag, beleg.zahlungId), (100.0, null));
      await beendeApp(tester);
    });
  });
}
