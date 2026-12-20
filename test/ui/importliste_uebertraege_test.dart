// Die Importliste mit mehreren Konten: Bänder, Chips und zweite Zeilen zu
// Überträgen, Kennzahlen und „N übernehmen“.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_ansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertraege_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragslage_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragstexte.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/kontofilter.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;
const _import = 'Importierte Buchungen';
const _alleZugeordnet = 'Alle neuen Buchungen sind zugeordnet und können übernommen werden.';

// ---------------------------------------------------------------------------
// Lagen
// ---------------------------------------------------------------------------

/// Die Konten der Tests: das Girokonto der Umstellung, ein Tagesgeld und ein
/// Gemeinschaftskonto; dazu keine Stichwörter.
Future<({int giro, int tagesgeld, int gemeinsam})> _konten(AppDatenbank db) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(_tag(2026, 1, 1)),
  ));
  final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Tagesgeld',
        art: kontoartTagesgeld,
        anfangsstand: const Value(1000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: const Value(2),
      ));
  final gemeinsam = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Haushaltskonto',
        art: kontoartGemeinschaftskonto,
        anfangsstand: const Value(500),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: const Value(3),
      ));
  return (giro: giro, tagesgeld: tagesgeld, gemeinsam: gemeinsam);
}

/// Legt die Stichwörter [stichworte] in dieser Reihenfolge an.
Future<void> _stichworte(AppDatenbank db, List<StichworteCompanion> stichworte) async {
  for (final (i, s) in stichworte.indexed) {
    await db.into(db.stichworte).insert(s.copyWith(position: Value(i + 1)));
  }
}

StichworteCompanion _wort(String wort, String kategorie, {int? gegenkonto}) =>
    StichworteCompanion.insert(
        position: 0, stichwort: wort, kategorie: kategorie, gegenkontoId: Value(gegenkonto));

/// Eine gebuchte Bewegung im Haushaltsbuch.
Future<int> _buchung(AppDatenbank db, String text, double betrag, DateTime datum, int konto,
        {String typ = buchungstypAusgabe, String kategorie = 'Lebensmittel', int? gegenkonto}) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: text,
          kategorie: kategorie,
          typ: typ,
          betrag: betrag,
          kontoId: Value(konto),
          gegenkontoId: Value(gegenkonto),
        ));

/// Eine offene Importzeile.
Future<int> _zeile(AppDatenbank db, String text, double betrag, DateTime datum, int konto,
        {String kategorie = ''}) =>
    db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(konto),
          kategorieManuell: Value(kategorie),
        ));

/// Ein mögliches Paar zwischen Girokonto und Tagesgeld: zwei zurückgehaltene
/// Umsätze.
Future<void> _paar(AppDatenbank db) async {
  final k = await _konten(db);
  await _stichworte(db, [_wort('Sparplan', 'Sparen & Vorsorge')]);
  await _zeile(db, 'Dauerauftrag Sparplan', -300, _tag(2026, 11, 3), k.giro);
  await _zeile(db, 'Gutschrift', 300, _tag(2026, 11, 4), k.tagesgeld);
}

/// Ein Umsatz wie eine frühere Umbuchung: ein zurückgehaltener Umsatz.
Future<void> _wieFrueher(AppDatenbank db) async {
  final k = await _konten(db);
  await _stichworte(db, [_wort('Bausparen', 'Sparen & Vorsorge')]);
  await _buchung(db, 'Bausparen Rate Juni', 120, _tag(2026, 6, 1), k.giro,
      typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung,
      gegenkonto: k.tagesgeld);
  await _zeile(db, 'Bausparen Rate November', -120, _tag(2026, 11, 15), k.giro);
}

/// Ein Umsatz auf dem Girokonto, den es von Hand schon auf dem Tagesgeld gibt.
Future<void> _gleicherUmsatz(AppDatenbank db) async {
  final k = await _konten(db);
  await _stichworte(db, [_wort('Kiosk', 'Lebensmittel')]);
  await _buchung(db, 'Einkauf', 77, _tag(2026, 11, 18), k.tagesgeld);
  await _zeile(db, 'Kiosk am Markt', -77, _tag(2026, 11, 20), k.giro);
}

/// Jede Art, zurückgehalten zu werden, dazu ein gleicher Umsatz, zwei Zeilen
/// ohne Kategorie und eine von Hand zugeordnete.
Future<void> _halte(AppDatenbank db) async {
  final k = await _konten(db);
  await _stichworte(db, [
    _wort('Sparplan', 'Sparen & Vorsorge'),
    _wort('Bausparen', 'Sparen & Vorsorge'),
    _wort('Kiosk', 'Lebensmittel'),
    _wort('Bausparkasse', 'Versicherungen'),
  ]);
  // Frühere Umbuchungen mit den Stichwörtern „Bausparen“ und „Bausparkasse“.
  await _buchung(db, 'Bausparen Rate Juni', 120, _tag(2026, 6, 1), k.giro,
      typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung,
      gegenkonto: k.tagesgeld);
  await _buchung(db, 'Bausparkasse Juli', 60, _tag(2026, 7, 1), k.giro,
      typ: buchungstypUmbuchungZugang, kategorie: buchungskategorieUmbuchung,
      gegenkonto: k.tagesgeld);
  // Derselbe Umsatz wie der Kiosk, von Hand auf dem Tagesgeld erfasst.
  await _buchung(db, 'Einkauf', 77, _tag(2026, 11, 18), k.tagesgeld);
  for (final (text, betrag, datum, konto) in [
    ('Dauerauftrag Sparplan', -300.0, _tag(2026, 11, 3), k.giro),
    ('Gutschrift', 300.0, _tag(2026, 11, 4), k.tagesgeld),
    ('Sparplan Sonderzahlung', -50.0, _tag(2026, 11, 22), k.giro),
    ('Bausparen Rate November', -120.0, _tag(2026, 11, 15), k.giro),
    ('Bausparkasse Auszahlung', 60.0, _tag(2026, 11, 16), k.giro),
    ('Kiosk am Markt', -77.0, _tag(2026, 11, 20), k.giro),
    ('Ueberweisung A', -400.0, _tag(2026, 11, 10), k.giro),
    ('Ueberweisung B', -400.0, _tag(2026, 11, 10), k.giro),
    ('Eingang A', 400.0, _tag(2026, 11, 11), k.tagesgeld),
    ('Eingang B', 400.0, _tag(2026, 11, 11), k.tagesgeld),
    ('Zinsen', 3.0, _tag(2026, 11, 30), k.tagesgeld),
    ('Rueckgabe', 20.0, _tag(2026, 11, 29), k.giro),
  ]) {
    await _zeile(db, text, betrag, datum, konto);
  }
  await _zeile(db, 'Baecker', -4.5, _tag(2026, 11, 27), k.giro, kategorie: 'Lebensmittel');
}

/// Wie [_halte], nur beginnt das Girokonto erst am 25.11.2026.
Future<void> _halteSpaeterAnfang(AppDatenbank db) async {
  await _halte(db);
  await (db.update(db.konten)..where((k) => k.name.equals('Girokonto')))
      .write(KontenCompanion(anfangsstandAm: Value(_tag(2026, 11, 25))));
}

/// Je ein Grund, nach dem anderen Konto zu fragen, dazu still eingeordnete
/// Eingänge und ein Stichwort für den ganzen Text.
Future<void> _gruende(AppDatenbank db) async {
  final k = await _konten(db);
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
        name: 'Fondssparplan',
        kategorie: 'Sparen & Vorsorge',
        betrag: 50,
        intervall: 'monatlich',
        zielkontoId: Value(k.tagesgeld),
      ));
  await _stichworte(db, [
    // Kein Umbuchungs-Stichwort: Eines unter „Umbuchung“, das das eigene Konto
    // nennt, bucht die Zeile still als Umbuchung und fragt nicht nach.
    _wort('Zinsertrag', 'Sparen & Vorsorge', gegenkonto: k.tagesgeld),
    _wort('Wochenmarkt', 'Lebensmittel', gegenkonto: k.gemeinsam),
    StichworteCompanion.insert(
        position: 0,
        stichwort: 'Depotsparen',
        kategorie: 'Sparen & Vorsorge',
        ziel: const Value('Zahlungen'),
        zahlungsart: const Value(zahlungsartVertrag),
        zuordnung: const Value('Fondssparplan')),
    _wort('Fondssparen', 'Sparen & Vorsorge'),
    _wort('Kiosk', 'Lebensmittel'),
    _wort('Flohmarkt', 'Sonstiges'),
    _wort('Sparuebertrag', buchungskategorieUmbuchung, gegenkonto: k.giro),
    StichworteCompanion.insert(
        position: 0,
        stichwort: 'Abo ~* Premium',
        kategorie: 'Freizeit & Urlaub',
        nurText: const Value(true)),
  ]);
  await _buchung(db, 'Fondssparen Oktober', 40, _tag(2026, 10, 2), k.giro,
      kategorie: 'Sparen & Vorsorge', gegenkonto: k.tagesgeld);
  await _buchung(db, 'Monatsrate', 610, _tag(2026, 11, 8), k.giro,
      typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung,
      gegenkonto: k.tagesgeld);
  await _buchung(db, 'Rest Sparen', 333, _tag(2026, 11, 6), k.tagesgeld,
      typ: buchungstypUmbuchungZugang, kategorie: buchungskategorieUmbuchung, gegenkonto: k.giro);
  await _buchung(db, 'Sparuebertrag Giro', 555, _tag(2026, 11, 12), k.giro,
      typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung);
  await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: _tag(2026, 11, 5),
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Fondssparplan',
        betrag: 50,
        kontoId: Value(k.giro),
      ));
  for (final (text, betrag, datum, konto) in [
    ('Zinsertrag Abgang', -11.0, _tag(2026, 11, 2), k.tagesgeld),
    ('Zinsertrag Monat', 12.0, _tag(2026, 11, 3), k.tagesgeld),
    ('Wochenmarkt Rueckgabe', 13.0, _tag(2026, 11, 4), k.giro),
    ('Wochenmarkt Samstag', -14.0, _tag(2026, 11, 5), k.giro),
    ('Fondssparen Rueckzahlung', 15.0, _tag(2026, 11, 6), k.giro),
    ('Kiosk Pfand', 16.0, _tag(2026, 11, 7), k.gemeinsam),
    ('Flohmarkt Erloes', 17.0, _tag(2026, 11, 8), k.gemeinsam),
    ('Depotsparen Rueckbuchung', 18.0, _tag(2026, 11, 9), k.giro),
    ('Uebertrag vom Giro', 610.0, _tag(2026, 11, 9), k.tagesgeld),
    ('Rest Sparen', -333.0, _tag(2026, 11, 6), k.giro),
    ('Sparuebertrag Monat', 555.0, _tag(2026, 11, 12), k.tagesgeld),
    ('Fonds Eingang', 50.0, _tag(2026, 11, 6), k.tagesgeld),
    ('Abo * Premium', -18.99, _tag(2026, 11, 10), k.giro),
  ]) {
    await _zeile(db, text, betrag, datum, konto);
  }
}

/// Ein Stichwort unter „Umbuchung“, das das Tagesgeld selbst nennt, mit einem
/// Eingang und einer Abbuchung auf dem Tagesgeld, die es treffen; dazu eine
/// Umbuchung von Hand auf dem Girokonto, deren gespeichertes Gegenkonto das
/// Girokonto selbst ist.
Future<void> _eigenesKonto(AppDatenbank db) async {
  final k = await _konten(db);
  await _stichworte(db, [_wort('Ruecklage', buchungskategorieUmbuchung, gegenkonto: k.tagesgeld)]);
  await _zeile(db, 'Ruecklage Einzahlung', 100, _tag(2026, 11, 5), k.tagesgeld);
  await _zeile(db, 'Ruecklage zurueck', -40, _tag(2026, 11, 20), k.tagesgeld);
  await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
        buchungstag: _tag(2026, 11, 12),
        verwendungszweck: 'Umbuchung Rest',
        betrag: -30,
        kontoId: Value(k.giro),
        kategorieManuell: const Value(buchungskategorieUmbuchung),
        gegenkontoManuell: Value(k.giro),
      ));
}

/// Eine offene Importzeile mit gespeichertem Gegenkonto [gegenkonto] – 0 heißt
/// „ausdrücklich keines“, so steht es nach der Wahl „Kein Übertrag“.
Future<int> _zeileMitWahl(AppDatenbank db, String text, double betrag, DateTime datum, int konto,
        {required int gegenkonto, String kategorie = ''}) =>
    db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(konto),
          kategorieManuell: Value(kategorie),
          gegenkontoManuell: Value(gegenkonto),
        ));

/// Zeilen, an denen „Kein Übertrag“ gespeichert ist, neben Zeilen ohne Wahl:
/// Das Stichwort „Ruecklage“ unter „Umbuchung“ nennt das Tagesgeld selbst und
/// bucht seine Zeilen dort trotzdem als Umbuchung; das Stichwort „Baeckerei“
/// steht unter einer Ausgaben-Kategorie.
Future<void> _keinUebertragGespeichert(AppDatenbank db) async {
  final k = await _konten(db);
  await _stichworte(db, [
    _wort('Ruecklage', buchungskategorieUmbuchung, gegenkonto: k.tagesgeld),
    _wort('Baeckerei', 'Lebensmittel'),
    StichworteCompanion.insert(
        position: 0,
        stichwort: 'Sparen ~* Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        gegenkontoId: Value(k.tagesgeld),
        nurText: const Value(true)),
  ]);
  await _zeileMitWahl(db, 'Sparen * Tagesgeld', 70, _tag(2026, 11, 9), k.tagesgeld,
      gegenkonto: gegenkontoKeines);
  await _zeileMitWahl(db, 'Ruecklage Einzahlung', 100, _tag(2026, 11, 5), k.tagesgeld,
      gegenkonto: gegenkontoKeines);
  await _zeileMitWahl(db, 'Ruecklage zurueck', -40, _tag(2026, 11, 20), k.tagesgeld,
      gegenkonto: gegenkontoKeines);
  // Das eigene Konto als gespeichertes Gegenkonto zählt wie „keines“.
  await _zeileMitWahl(db, 'Ruecklage Rest', -25, _tag(2026, 11, 21), k.tagesgeld,
      gegenkonto: k.tagesgeld);
  await _zeile(db, 'Ruecklage Monat', 60, _tag(2026, 11, 6), k.tagesgeld);
  // Gespeichert ist ein anderes eigenes Konto, nicht „Kein Übertrag“.
  await _zeileMitWahl(db, 'Ruecklage Giro', 50, _tag(2026, 11, 12), k.tagesgeld,
      gegenkonto: k.giro);
  await _zeileMitWahl(db, 'Baeckerei Korn', -4.5, _tag(2026, 11, 7), k.giro,
      gegenkonto: gegenkontoKeines);
  await _zeileMitWahl(db, 'Ruecklage von Hand', -30, _tag(2026, 11, 8), k.tagesgeld,
      gegenkonto: gegenkontoKeines, kategorie: buchungskategorieUmbuchung);
}

/// Nur das Girokonto der Umstellung, mit Stichwörtern wie in [_gruende].
Future<void> _einKonto(AppDatenbank db) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await _stichworte(db, [
    _wort('Kiosk', 'Lebensmittel'),
    StichworteCompanion.insert(
        position: 0,
        stichwort: 'Abo ~* Premium',
        kategorie: 'Freizeit & Urlaub',
        nurText: const Value(true)),
  ]);
  await _buchung(db, 'Einkauf', 77, _tag(2026, 11, 18), giro);
  await _zeile(db, 'Kiosk am Markt', -77, _tag(2026, 11, 20), giro);
  await _zeile(db, 'Abo * Premium Dezember', -18.99, _tag(2026, 11, 10), giro);
  await _zeile(db, 'Zinsen', 3, _tag(2026, 11, 30), giro);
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

/// Startet die App mit [vorbereiten] und öffnet den Kontoimport.
Future<(AppDatenbank, ProviderContainer)> _start(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) vorbereiten, {
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(tester, vorbereiten: vorbereiten, ueberschreiben: ueberschreiben);
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
  final container = ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));
  return (db, container);
}

/// Schreibt [schreiben] neben der App und lässt die Anbieter nachziehen.
Future<void> _schreibe(WidgetTester tester, Future<void> Function() schreiben) async {
  await tester.runAsync(schreiben);
  await tester.pumpAndSettle();
}

/// Die Texte der Bänder über der Liste, von oben nach unten.
List<String> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(
          find.descendant(of: find.byType(KontoimportAnsicht), matching: find.byType(Hinweisband))))
        b.text,
    ];

Hinweisband _band(WidgetTester tester, String text) => tester.widget<Hinweisband>(
    find.byWidgetPredicate((w) => w is Hinweisband && w.text == text));

/// Die Texte einer Zelle; der Text eines Tooltips steht in eckigen Klammern
/// vor dem, was er umgibt.
List<String> _texte(Widget zelle) => switch (zelle) {
      Column(:final children) || Row(:final children) => [
          for (final kind in children) ..._texte(kind),
        ],
      Text(:final data?) => [data],
      StatusChip(:final text) => [text],
      Tooltip(:final child?, :final message?) => ['[$message]', ..._texte(child)],
      _ => const [],
    };

Finder _liste() => find.widgetWithText(Datentabelle, _import);

/// Die Zellen der Zeile mit dem Text [text].
List<Widget> _zellen(WidgetTester tester, String text) {
  final tabelle = tester.widget<Datentabelle>(_liste());
  final context = tester.element(_liste());
  for (var i = 0; i < tabelle.zeilen; i++) {
    final zellen = tabelle.zellen(context, i);
    if (_texte(zellen[1]).first == text) return zellen;
  }
  throw StateError('Keine Zeile „$text“');
}

/// Spalte „Kategorie“ (Kategorie und zweite Zeile) der Zeile [text].
List<String> _kategorie(WidgetTester tester, String text) => _texte(_zellen(tester, text)[2]);

/// Spalte „Status“ der Zeile [text].
List<String> _status(WidgetTester tester, String text) => _texte(_zellen(tester, text)[5]);

/// Die Texte aller Zeilen der Liste in der Spalte [spalte].
List<List<String>> _spalte(WidgetTester tester, int spalte) {
  final tabelle = tester.widget<Datentabelle>(_liste());
  final context = tester.element(_liste());
  return [for (var i = 0; i < tabelle.zeilen; i++) _texte(tabelle.zellen(context, i)[spalte])];
}

List<(String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte))) (k.bezeichnung, k.wert),
    ];

({Uebertragslage lage, Map<int, Zuordnung> alle}) _stand(ProviderContainer c) => (
      lage: c.read(uebertragslageProvider).requireValue,
      alle: c.read(einordnungProvider).requireValue,
    );

Future<int> _id(WidgetTester tester, AppDatenbank db, String text) async =>
    (await tester.runAsync(() => (db.select(db.importzeilen)
              ..where((z) => z.verwendungszweck.equals(text)))
            .getSingle()))!
        .id;

Future<List<String>> _offen(WidgetTester tester, AppDatenbank db) async => [
      for (final z in (await tester.runAsync(() => db.select(db.importzeilen).get()))!)
        z.verwendungszweck,
    ];

Future<BuchungZeile> _gebucht(WidgetTester tester, AppDatenbank db, String text) async =>
    (await tester.runAsync(() => (db.select(db.buchungen)
              ..where((b) => b.beschreibung.equals(text)))
            .getSingle()))!;

/// Merkt sich, welche Art des Übernehmens die Ansicht ruft.
class _MerkendesRepository extends KontoimportRepository {
  _MerkendesRepository(super.db);

  final aufrufe = <String>[];

  @override
  Future<void> uebernehmen(List<Uebernahme> zeilen, {required DateTime verarbeitetAm}) {
    aufrufe.add('uebernehmen');
    return super.uebernehmen(zeilen, verarbeitetAm: verarbeitetAm);
  }

  @override
  Future<void> uebernehmenMitGegenkonten(
    List<Uebernahme> zeilen,
    List<Bewegungsaenderung> gegenkonten, {
    required DateTime verarbeitetAm,
  }) {
    aufrufe.add('mit Gegenkonten');
    return super.uebernehmenMitGegenkonten(zeilen, gegenkonten, verarbeitetAm: verarbeitetAm);
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  testWidgets('ein Konto: keine Bänder, Chips wie bisher, Kategorie ohne Kurzgrund',
      (tester) async {
    final (_, container) = await _start(tester, _einKonto);
    expect(container.read(einordnungProvider).requireValue, isEmpty);

    expect(_baender(tester), ['Eine Buchung hat noch keine Kategorie: Zinsen.']);
    expect(find.text(uebertraegePruefenTitel), findsNothing);
    expect(_status(tester, 'Kiosk am Markt'), ['neu']);
    expect(_status(tester, 'Zinsen'), ['Kategorie fehlt']);
    expect(_kategorie(tester, 'Kiosk am Markt'), ['Lebensmittel', 'Stichwort „Kiosk“']);
    expect(_kategorie(tester, 'Zinsen'), ['zuordnen', 'kein Stichwort passt']);
    // Das Stichwort steht, wie es gespeichert ist – mit seiner Maske.
    expect(_kategorie(tester, 'Abo * Premium Dezember'),
        ['Freizeit & Urlaub', 'Stichwort „Abo ~* Premium“']);
    // Jeder Chip steht ohne Tooltip da.
    for (final text in ['Kiosk am Markt', 'Abo * Premium Dezember', 'Zinsen']) {
      expect(_zellen(tester, text)[5], isA<StatusChip>(), reason: text);
    }
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zwei zurückgehaltene Umsätze: Band in der Mehrzahl mit Aktion, die den '
      'Sammeldialog öffnet', (tester) async {
    await _start(tester, _paar);
    expect(_baender(tester), [uebertraegeBand(2)]);
    expect(
      uebertraegeBand(2),
      '2 eingelesene Umsätze sind vermutlich Überträge zwischen deinen Konten. Bis du sie '
      'prüfst, fehlen sie im Haushaltsbuch, Kontostände stimmen nicht, und ihr Gegenstück auf '
      'dem anderen Konto zählt vielleicht als Ausgabe.',
    );
    final band = _band(tester, uebertraegeBand(2));
    expect(band.typ, StatusTyp.warnung);
    expect(band.aktion, 'Überträge prüfen');
    expect(band.onAktion, isNotNull);
    expect(tester.takeException(), isNull);

    await _tippe(tester, find.text('Überträge prüfen'));
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(UebertraegeDialog), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein zurückgehaltener Umsatz: Band in der Einzahl', (tester) async {
    await _start(tester, _wieFrueher);
    expect(_baender(tester), [uebertraegeBand(1)]);
    expect(
      uebertraegeBand(1),
      '1 eingelesener Umsatz ist vermutlich ein Übertrag zwischen deinen Konten. Bis du ihn '
      'prüfst, fehlt er im Haushaltsbuch, Kontostände stimmen nicht, und sein Gegenstück auf '
      'dem anderen Konto zählt vielleicht als Ausgabe.',
    );
    expect(_band(tester, uebertraegeBand(1)).aktion, 'Überträge prüfen');
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gleicher Umsatz auf einem anderen Konto: Band in Einzahl und Mehrzahl, kein Knopf',
      (tester) async {
    final (db, _) = await _start(tester, _gleicherUmsatz);
    // Die einzige neue Zeile lässt „N übernehmen“ aus: kein Satz darüber.
    expect(_baender(tester), [gleicherUmsatzBand(1)]);
    expect(gleicherUmsatzBand(1),
        '1 neue Buchung gleicht einem Eintrag auf einem anderen Konto. Öffne sie vor dem '
        'Übernehmen.');
    var band = _band(tester, gleicherUmsatzBand(1));
    expect((band.typ, band.aktion, band.onAktion), (StatusTyp.warnung, null, null));
    expect(find.text(uebertraegePruefenTitel), findsNothing);

    // Ein zweiter Umsatz, den es schon auf dem Tagesgeld gibt.
    final tagesgeld = (await tester.runAsync(() =>
            (db.select(db.konten)..where((k) => k.name.equals('Tagesgeld'))).getSingle()))!
        .id;
    final giro = (await tester.runAsync(() =>
            (db.select(db.konten)..where((k) => k.name.equals('Girokonto'))).getSingle()))!
        .id;
    await _schreibe(tester, () => _buchung(db, 'Imbiss', 9, _tag(2026, 11, 18), tagesgeld));
    await _schreibe(tester, () => _zeile(db, 'Kiosk Bahnhof', -9, _tag(2026, 11, 20), giro));
    expect(_baender(tester).last, gleicherUmsatzBand(2));
    expect(gleicherUmsatzBand(2),
        '2 neue Buchungen gleichen einem Eintrag auf einem anderen Konto. Öffne sie vor dem '
        'Übernehmen.');
    band = _band(tester, gleicherUmsatzBand(2));
    expect((band.typ, band.aktion, band.onAktion), (StatusTyp.warnung, null, null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('nur gleiche Umsätze als neue Zeilen: kein Satz über der Liste, das Band zum '
      'gleichen Umsatz steht, Übernehmen gesperrt', (tester) async {
    final (_, container) = await _start(tester, _gleicherUmsatz);
    final u = container.read(kontoimportProvider).requireValue;
    expect(u.neu, 1);
    expect(u.uebernehmbar, isEmpty);
    expect(_baender(tester), [gleicherUmsatzBand(1)]);
    expect(find.text(_alleZugeordnet), findsNothing);
    expect(find.textContaining('bereits erfasst – es gibt nichts zu übernehmen'), findsNothing);
    final knopf = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen'));
    expect(knopf.onPressed, isNull);
    expect(find.textContaining(RegExp(r'^\d+ übernehmen$')), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gleiche Umsätze neben übernehmbaren Zeilen: der Satz über der Liste steht',
      (tester) async {
    await _start(tester, (db) async {
      await _gleicherUmsatz(db);
      final giro = (await (db.select(db.konten)..where((k) => k.name.equals('Girokonto')))
              .getSingle())
          .id;
      await _zeile(db, 'Baecker', -4.5, _tag(2026, 11, 27), giro, kategorie: 'Lebensmittel');
    });
    expect(_baender(tester), [_alleZugeordnet, gleicherUmsatzBand(1)]);
    expect(_band(tester, _alleZugeordnet).typ, StatusTyp.positiv);
    final knopf = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '1 übernehmen'));
    expect(knopf.onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein Konto: der Satz über der Liste steht wie bisher', (tester) async {
    final (_, container) = await _start(tester, (db) async {
      await db.delete(db.stichworte).go();
      final giro = (await db.select(db.konten).getSingle()).id;
      await _stichworte(db, [_wort('Kiosk', 'Lebensmittel')]);
      await _buchung(db, 'Einkauf', 77, _tag(2026, 11, 18), giro);
      await _zeile(db, 'Kiosk am Markt', -77, _tag(2026, 11, 20), giro);
    });
    expect(container.read(einordnungProvider).requireValue, isEmpty);
    expect(_baender(tester), [_alleZugeordnet]);
    expect(_band(tester, _alleZugeordnet).typ, StatusTyp.positiv);
    expect(find.text('1 übernehmen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Reihenfolge der Bänder: Hinweis, Überträge, gleicher Umsatz, Liste',
      (tester) async {
    await _start(tester, _halte);
    final texte = [
      '2 Buchungen haben noch keine Kategorie.',
      uebertraegeBand(9),
      gleicherUmsatzBand(1),
    ];
    expect(_baender(tester), texte);
    final oben = [
      for (final t in texte)
        tester.getRect(find.byWidgetPredicate((w) => w is Hinweisband && w.text == t)),
    ];
    final liste = tester.getRect(_liste());
    for (var i = 1; i < oben.length; i++) {
      expect(oben[i].top - oben[i - 1].bottom, 24);
    }
    expect(liste.top - oben.last.bottom, 24);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Chip und Tooltip je Lage', (tester) async {
    final (db, container) = await _start(tester, _halte);
    final faelle = {
      'Gutschrift': ('Übertrag? – prüfen', 'Vermutlich ein Übertrag von „Girokonto“'),
      'Dauerauftrag Sparplan': ('Übertrag? – prüfen', 'Vermutlich ein Übertrag auf „Tagesgeld“'),
      'Ueberweisung A': ('Übertrag? – prüfen', 'Mehrere Umsätze auf deinen Konten passen'),
      'Sparplan Sonderzahlung': (
        'Übertrag? – prüfen',
        'Ein Umsatz mit demselben Stichwort ist vermutlich ein Übertrag.',
      ),
      'Kiosk am Markt': (
        'doppelt? – prüfen',
        'Gleicher Umsatz auf „Tagesgeld“ – hast du ihn dort schon eingetragen?',
      ),
      'Bausparen Rate November': (
        'wie früher? – prüfen',
        'Diesen Umsatz hast du früher als Umbuchung auf „Tagesgeld“ gebucht.',
      ),
      'Bausparkasse Auszahlung': (
        'wie früher? – prüfen',
        'Diesen Umsatz hast du früher als Umbuchung von „Tagesgeld“ gebucht.',
      ),
    };
    final (:lage, :alle) = _stand(container);
    for (final MapEntry(key: text, value: (chip, tooltip)) in faelle.entries) {
      final zelle = _zellen(tester, text)[5];
      expect(zelle, isA<Tooltip>(), reason: text);
      final t = zelle as Tooltip;
      expect(t.message, tooltip, reason: text);
      final z = alle[await _id(tester, db, text)]!;
      expect(t.message, statuszeilentooltip(lage, z), reason: text);
      final s = t.child! as StatusChip;
      expect((s.typ, s.text), (StatusTyp.warnung, chip), reason: text);
    }
    // Ohne Halt bleibt der Chip von bisher.
    expect(_zellen(tester, 'Zinsen')[5], isA<StatusChip>());
    expect(_status(tester, 'Zinsen'), ['Kategorie fehlt']);
    expect(_status(tester, 'Baecker'), ['neu']);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Bewegungen auf einem unbekannten Konto sind keine Gegenseite und kein Tooltip',
      (tester) async {
    late int fremd, zahlung;
    final (_, container) = await _start(tester, (db) async {
      final k = await _konten(db);
      // Eine fremd bearbeitete Datenbank: Konto 99 gibt es nicht.
      fremd = await _buchung(db, 'Uebertrag Altbestand', 300, _tag(2026, 11, 3), 99,
          typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung,
          gegenkonto: k.tagesgeld);
      zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: _tag(2026, 11, 3),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Fondssparplan',
            betrag: 300,
            kontoId: const Value(0),
          ));
      await _buchung(db, 'Uebertrag Giro', 50, _tag(2026, 11, 2), k.giro,
          typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung,
          gegenkonto: k.tagesgeld);
      await _zeile(db, 'Gutschrift', 300, _tag(2026, 11, 4), k.tagesgeld);
    });
    expect(tester.takeException(), isNull);
    final lage = container.read(uebertragslageProvider).requireValue;
    expect([for (final b in lage.buchungen) b.text], ['Uebertrag Giro']);
    expect(lage.buchungen.map((b) => b.id), isNot(contains(fremd)));
    expect(lage.zahlungen.map((z) => z.id), isNot(contains(zahlung)));
    expect(_status(tester, 'Gutschrift').join(' '), isNot(contains('unbekannt')));
    await beendeApp(tester);
  });

  testWidgets('vor dem Anfangsstand und doppelt: Chip oben, zweite Zeile mit ihrem Tooltip '
      'darunter', (tester) async {
    await _start(tester, _halteSpaeterAnfang);
    expect(_status(tester, 'Kiosk am Markt'), [
      '[Gleicher Umsatz auf „Tagesgeld“ – hast du ihn dort schon eingetragen?]',
      'doppelt? – prüfen',
      '[Zählt im Haushalt, aber nicht zum Kontostand von „Girokonto“ (Anfangsstand am '
          '25.11.2026).]',
      'vor dem Anfangsstand',
    ]);
    final zelle = _zellen(tester, 'Kiosk am Markt')[5] as Column;
    expect((zelle.children.first as Tooltip).child, isA<StatusChip>());
    // Die Zeile bleibt 56 hoch, die Spalte 150 breit.
    final tabelle = tester.widget<Datentabelle>(_liste());
    expect(tabelle.zeilenhoehe, 56);
    expect(tabelle.spalten.last.breite, 150);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kurzgründe', (tester) async {
    final (db, container) = await _start(tester, _gruende);
    final faelle = {
      'Zinsertrag Abgang': (Uebertragsgrund.abgangMitZugangsstichwort, 'Stichwort passt nicht'),
      'Zinsertrag Monat': (Uebertragsgrund.zugangOhneBeleg, 'Eigenes Konto oder Einnahme?'),
      'Wochenmarkt Rueckgabe': (
        Uebertragsgrund.zugangNenntAnderesKonto,
        'Erstattung oder Umbuchung?',
      ),
      'Wochenmarkt Samstag': (Uebertragsgrund.ausgabeAufNichtSparkonto, 'Stichwort passt nicht'),
      'Fondssparen Rueckzahlung': (
        Uebertragsgrund.stichwortEinerSparrate,
        'Erstattung oder Umbuchung?',
      ),
      'Rest Sparen': (Uebertragsgrund.abgangAufSparkonto, 'Sparrate oder umgeschichtet?'),
      'Depotsparen Rueckbuchung': (
        Uebertragsgrund.vertragZahltAufAnderesKonto,
        'Einnahme oder Umbuchung?',
      ),
      // Sammelkonto: einmal Erstattung, einmal Einnahme aus der Grundregel.
      'Kiosk Pfand': (Uebertragsgrund.zugangAufSammelkonto, 'Erstattung oder Umbuchung?'),
      'Flohmarkt Erloes': (Uebertragsgrund.zugangAufSammelkonto, 'Einnahme oder Umbuchung?'),
    };
    final (lage: _, :alle) = _stand(container);
    for (final MapEntry(key: text, value: (grund, satz)) in faelle.entries) {
      final z = alle[await _id(tester, db, text)]!;
      expect(z.uebertragsgrund, grund, reason: text);
      expect(_kategorie(tester, text), ['zuordnen', satz], reason: text);
    }
    expect(alle[await _id(tester, db, 'Kiosk Pfand')]!.basis.typ, buchungstypErstattung);
    expect(alle[await _id(tester, db, 'Flohmarkt Erloes')]!.basis.typ, buchungstypEinnahme);
    expect({for (final (g, _) in faelle.values) g}, Uebertragsgrund.values.toSet());
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('still eingeordnet ohne Stichwort: Übertrag mit dem anderen Konto', (tester) async {
    await _start(tester, _gruende);
    // Die gebuchte Gegenseite nennt das Tagesgeld: still eine Umbuchung.
    expect(_kategorie(tester, 'Uebertrag vom Giro'), ['Umbuchung', 'Übertrag mit „Girokonto“']);
    // Die Gegenseite ist eine Zahlung auf den Vertrag mit Zielkonto.
    expect(_kategorie(tester, 'Fonds Eingang'), ['Umbuchung', 'Übertrag mit „Girokonto“']);
    // Mit einem Stichwort nennt die zweite Zeile das Stichwort.
    expect(_kategorie(tester, 'Sparuebertrag Monat'), ['Umbuchung', 'Stichwort „Sparuebertrag“']);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Stichwort aus einem ganzen Text ohne Masken', (tester) async {
    await _start(tester, _gruende);
    expect(_kategorie(tester, 'Abo * Premium'), ['Freizeit & Urlaub', 'Stichwort „Abo * Premium“']);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zurückgehaltene Zeile: Kategorie und Ziel wie ohne Zurückhaltung, Klick öffnet '
      'den Dialog', (tester) async {
    final (_, container) = await _start(tester, _halte);
    final zeilen = container.read(kontoimportProvider).requireValue.zeilen;
    final b = zeilen.singleWhere((z) => z.zeile.verwendungszweck == 'Dauerauftrag Sparplan');
    expect(b.zurueckgehalten, isTrue);
    expect((b.regel.kategorie, b.regel.typ), ('Sparen & Vorsorge', buchungstypAusgabe));
    expect(_kategorie(tester, 'Dauerauftrag Sparplan'),
        ['Sparen & Vorsorge', 'Stichwort „Sparplan“']);
    expect(_texte(_zellen(tester, 'Dauerauftrag Sparplan')[3]), ['Haushaltsbuch', 'Ausgabe']);
    expect(_texte(_zellen(tester, 'Dauerauftrag Sparplan')[4]), ['-300,00 €']);
    // Auch an einem gleichen Umsatz.
    expect(_kategorie(tester, 'Kiosk am Markt'), ['Lebensmittel', 'Stichwort „Kiosk“']);
    expect(_texte(_zellen(tester, 'Kiosk am Markt')[3]), ['Haushaltsbuch', 'Ausgabe']);

    await _tippe(tester,
        find.descendant(of: _liste(), matching: find.text('Dauerauftrag Sparplan')).first);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kennzahlen: zurückgehaltene Zeilen zählen nicht als neu und nicht ohne Kategorie, '
      'gleicher Umsatz zählt; der Kartenkopf zählt alle; ‚N übernehmen‘ bucht nur Übernehmbares '
      'und lässt die anderen offen', (tester) async {
    final (db, _) = await _start(tester, _halte);
    // Neu: der Kiosk mit gleichem Umsatz und der Bäcker; ohne Kategorie: Zinsen
    // und Rückgabe.
    expect(_kennzahlen(tester), [
      ('Neue Buchungen', '2'),
      ('Ohne Kategorie', '2'),
      ('Bereits erfasst', '0'),
    ]);
    expect(
      tester.widget<Tabellenkopf>(find.widgetWithText(Tabellenkopf, _import)).zusammenfassung,
      startsWith('13 Buchungen · '),
    );
    expect(find.text('1 übernehmen'), findsOneWidget);
    final vorher = await _offen(tester, db);

    await _tippe(tester, find.text('1 übernehmen'));
    expect(find.textContaining('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);
    expect(await _offen(tester, db), unorderedEquals([...vorher]..remove('Baecker')));
    expect((await _gebucht(tester, db, 'Baecker')).kategorie, 'Lebensmittel');
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('N übernehmen gibt der gebuchten Gegenseite ohne Gegenkonto das Konto der Zeile; '
      'eine Gegenseite mit Gegenkonto und eine Zahlung bleiben unverändert', (tester) async {
    late _MerkendesRepository repo;
    final (db, _) = await _start(tester, _gruende, ueberschreiben: [
      kontoimportRepositoryProvider.overrideWith(
          (ref) => repo = _MerkendesRepository(ref.watch(datenbankProvider))),
    ]);
    final zahlungenVorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
    final monatsrate = await _gebucht(tester, db, 'Monatsrate');
    final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
    int konto(String name) => konten.singleWhere((k) => k.name == name).id;
    expect((await _gebucht(tester, db, 'Sparuebertrag Giro')).gegenkontoId, isNull);

    await _tippe(tester, find.text('4 übernehmen'));
    // Die Methode mit Gegenkonten bucht selbst über „uebernehmen“.
    expect(repo.aufrufe.first, 'mit Gegenkonten');
    expect(find.textContaining('4 Buchungen ins Haushaltsbuch übernommen.'), findsOneWidget);
    expect(await _offen(tester, db),
        isNot(anyOf(contains('Sparuebertrag Monat'), contains('Uebertrag vom Giro'))));

    // Die gebuchte Umbuchung ohne Gegenkonto trägt jetzt das Tagesgeld.
    expect((await _gebucht(tester, db, 'Sparuebertrag Giro')).gegenkontoId, konto('Tagesgeld'));
    // Die mit Gegenkonto und die Zahlung bleiben, wie sie waren.
    expect(await _gebucht(tester, db, 'Monatsrate'), monatsrate);
    expect((await tester.runAsync(() => db.select(db.zahlungen).get()))!, zahlungenVorher);
    // Die neuen Umbuchungen tragen das Girokonto als Gegenkonto.
    for (final text in ['Sparuebertrag Monat', 'Uebertrag vom Giro', 'Fonds Eingang']) {
      final b = await _gebucht(tester, db, text);
      expect((b.typ, b.kontoId, b.gegenkontoId),
          (buchungstypUmbuchungZugang, konto('Tagesgeld'), konto('Girokonto')), reason: text);
    }
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('N übernehmen mit einem Konto: wie bisher, ohne Gegenkonten', (tester) async {
    late _MerkendesRepository repo;
    final (db, _) = await _start(tester, _einKonto, ueberschreiben: [
      kontoimportRepositoryProvider.overrideWith(
          (ref) => repo = _MerkendesRepository(ref.watch(datenbankProvider))),
    ]);
    final einkauf = await _gebucht(tester, db, 'Einkauf');
    await _tippe(tester, find.text('2 übernehmen'));
    expect(repo.aufrufe, ['uebernehmen']);
    expect(find.textContaining('2 Buchungen ins Haushaltsbuch übernommen.'), findsOneWidget);
    expect(await _offen(tester, db), ['Zinsen']);
    expect(await _gebucht(tester, db, 'Einkauf'), einkauf);
    expect((await _gebucht(tester, db, 'Kiosk am Markt')).gegenkontoId, isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Stichwort unter „Umbuchung“ mit dem eigenen Konto: Eingang und Abbuchung still als '
      'Umbuchung ohne Gegenkonto; das eigene Konto als Gegenkonto bucht keines', (tester) async {
    final (db, _) = await _start(tester, _eigenesKonto);
    for (final text in ['Ruecklage Einzahlung', 'Ruecklage zurueck']) {
      expect(_kategorie(tester, text), ['Umbuchung', 'Stichwort „Ruecklage“'], reason: text);
      expect(_status(tester, text).last, 'neu', reason: text);
    }
    expect(find.text(uebertraegePruefenTitel), findsNothing);

    await _tippe(tester, find.text('3 übernehmen'));
    expect(await _offen(tester, db), isEmpty);
    final konten = (await tester.runAsync(() => db.select(db.konten).get()))!;
    int konto(String name) => konten.singleWhere((k) => k.name == name).id;
    for (final (text, typ, kontoId) in [
      ('Ruecklage Einzahlung', buchungstypUmbuchungZugang, konto('Tagesgeld')),
      ('Ruecklage zurueck', buchungstypUmbuchungAbgang, konto('Tagesgeld')),
      ('Umbuchung Rest', buchungstypUmbuchungAbgang, konto('Girokonto')),
    ]) {
      final b = await _gebucht(tester, db, text);
      expect((b.typ, b.kategorie, b.kontoId, b.gegenkontoId),
          (typ, buchungskategorieUmbuchung, kontoId, null), reason: text);
    }
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Kein Übertrag“ gespeichert, das Stichwort bucht trotzdem als Umbuchung: die zweite '
      'Zeile sagt es; jede andere Zeile wie bisher', (tester) async {
    final (db, container) = await _start(tester, _keinUebertragGespeichert);
    const trotz = 'trotz „Kein Übertrag“: Stichwort „Ruecklage“';
    final (:lage, :alle) = _stand(container);
    // Eingang, Abbuchung und das eigene Konto als gespeichertes Gegenkonto.
    for (final text in ['Ruecklage Einzahlung', 'Ruecklage zurueck', 'Ruecklage Rest']) {
      // Der ganze Hinweis steht auch als Tooltip an der Zelle: In der Spalte
      // endet er vor dem Namen des Stichworts.
      expect(_kategorie(tester, text), ['[$trotz]', 'Umbuchung', trotz], reason: text);
      expect(_status(tester, text), ['neu'], reason: text);
      final z = alle[await _id(tester, db, text)]!;
      expect(stichwortumbuchungNachKeinemGegenkonto(lage, z), isNotNull, reason: text);
    }
    const trotzMaske = 'trotz „Kein Übertrag“: Stichwort „Sparen * Tagesgeld“';
    expect(_kategorie(tester, 'Sparen * Tagesgeld'), ['[$trotzMaske]', 'Umbuchung', trotzMaske]);
    // Ohne gespeicherte Wahl wie bisher.
    expect(_kategorie(tester, 'Ruecklage Monat'), ['Umbuchung', 'Stichwort „Ruecklage“']);
    // Ein anderes Konto gespeichert: Die Einordnung im Zustand nach „Kein
    // Übertrag“ sähe die Umbuchung, gewählt ist aber das Giro – wie bisher.
    final giro = alle[await _id(tester, db, 'Ruecklage Giro')]!;
    expect(stichwortumbuchungNachKeinemGegenkonto(lage, giro), isNotNull);
    expect(_kategorie(tester, 'Ruecklage Giro'), ['Umbuchung', 'Stichwort „Ruecklage“']);
    // Gespeichertes „keines“, das Stichwort steht unter einer Ausgaben-Kategorie.
    expect(_kategorie(tester, 'Baeckerei Korn'), ['Lebensmittel', 'Stichwort „Baeckerei“']);
    // Gespeichertes „keines“ mit einer Kategorie von Hand.
    expect(_kategorie(tester, 'Ruecklage von Hand'), ['Umbuchung', 'von Hand gewählt']);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Kein Übertrag“ gespeichert mit einem Konto: die zweite Zeile wie bisher',
      (tester) async {
    final (_, container) = await _start(tester, (db) async {
      await db.delete(db.stichworte).go();
      final giro = (await db.select(db.konten).getSingle()).id;
      await _stichworte(db, [_wort('Ruecklage', buchungskategorieUmbuchung)]);
      await _zeileMitWahl(db, 'Ruecklage Einzahlung', 100, _tag(2026, 11, 5), giro,
          gegenkonto: gegenkontoKeines);
      await _zeileMitWahl(db, 'Ruecklage zurueck', -40, _tag(2026, 11, 20), giro,
          gegenkonto: giro);
    });
    expect(container.read(einordnungProvider).requireValue, isEmpty);
    for (final text in ['Ruecklage Einzahlung', 'Ruecklage zurueck']) {
      expect(_kategorie(tester, text), ['Umbuchung', 'Stichwort „Ruecklage“'], reason: text);
    }
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Hinweisband nennt keine zurückgehaltene Zeile; nur zurückgehaltene übrig: kein '
      'Hinweisband', (tester) async {
    final (db, _) = await _start(tester, _paar);
    // Die Gutschrift hat keine Kategorie, ist aber zurückgehalten.
    expect(_status(tester, 'Gutschrift').last, 'Übertrag? – prüfen');
    expect(_baender(tester), [uebertraegeBand(2)]);

    // Eine Zeile ohne Kategorie, die nicht zurückgehalten ist.
    final giro = (await tester.runAsync(() =>
            (db.select(db.konten)..where((k) => k.name.equals('Girokonto'))).getSingle()))!
        .id;
    await _schreibe(tester, () => _zeile(db, 'Zinsen', 3, _tag(2026, 11, 30), giro));
    expect(_baender(tester), [
      'Eine Buchung hat noch keine Kategorie: Zinsen.',
      uebertraegeBand(2),
    ]);
    // Das Überträge-Band rückt an die Stelle des fehlenden Hinweises.
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Filter auf ein Konto: Bänder zählen nur dessen Zeilen, der Sammeldialog zeigt alle',
      (tester) async {
    final (_, container) = await _start(tester, _halte);
    expect(_baender(tester), contains(uebertraegeBand(9)));
    await _tippe(tester, find.byType(Kontofilter));
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Tagesgeld'));
    // Auf dem Tagesgeld: Gutschrift, Eingang A und B; kein gleicher Umsatz.
    expect(_baender(tester),
        ['Eine Buchung hat noch keine Kategorie: Zinsen.', uebertraegeBand(3)]);

    await _tippe(tester, find.text(uebertraegePruefenTitel));
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    final (:lage, :alle) = _stand(container);
    final koepfe = [for (final g in sammeldialog(lage, alle)) gruppenkopf(lage, g)];
    // Auch die Gruppen nur des Girokontos stehen da.
    expect(koepfe.any((k) => k.contains('Girokonto')), isTrue);
    for (final kopf in koepfe) {
      expect(
          find.descendant(
              of: find.byType(UebertraegeDialog),
              matching: find.text(kopf, skipOffstage: false)),
          findsWidgets,
          reason: kopf);
    }
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await beendeApp(tester);
  });

  testWidgets('Lage lädt: Ladeanzeige; Fehler: Satz wie bisher', (tester) async {
    await starteApp(tester,
        vorbereiten: _halte,
        ueberschreiben: [uebertragslageProvider.overrideWithValue(const AsyncLoading())]);
    await _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
    );
    // Die Ladeanzeige dreht sich: Hier wartet der Test nicht, bis alles steht.
    await tester.tap(find.text('Kontoimport'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(_import), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lage mit Fehler: Satz wie bisher', (tester) async {
    await _start(tester, _halte, ueberschreiben: [
      uebertragslageProvider.overrideWithValue(
          AsyncError<Uebertragslage>(StateError('Lage kaputt'), StackTrace.empty)),
    ]);
    expect(
        find.text('Der Kontoimport konnte nicht berechnet werden: Bad state: Lage kaputt'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Einordnung lädt: „Überträge prüfen“ gesperrt', (tester) async {
    await _start(tester, _halte, ueberschreiben: [
      einordnungProvider.overrideWithValue(const AsyncLoading()),
    ]);
    final band = _band(tester, uebertraegeBand(9));
    expect(band.aktion, uebertraegePruefenTitel);
    expect(band.onAktion, isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('1100 × 700 mit beiden Bändern und langer Liste ohne Überlauf', (tester) async {
    await _start(tester, (db) async {
      await _halte(db);
      final giro = (await (db.select(db.konten)..where((k) => k.name.equals('Girokonto')))
              .getSingle())
          .id;
      await db.batch((b) => b.insertAll(db.importzeilen, [
            for (var i = 1; i <= 30; i++)
              ImportzeilenCompanion.insert(
                buchungstag: _tag(2026, 11, i),
                verwendungszweck: 'Lastschrift Nummer $i mit einem recht langen Verwendungszweck',
                betrag: -1.0 - i,
                kontoId: Value(giro),
              ),
          ]));
    });
    tester.view.physicalSize = const Size(1100, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_baender(tester), hasLength(3));
    expect(_spalte(tester, 5).where((s) => s.contains('Übertrag? – prüfen')), hasLength(7));

    // Die Ansicht rollt bis zur letzten Zeile.
    final letzte = find.descendant(
        of: _liste(), matching: find.text('Lastschrift Nummer 30 mit einem recht langen '
            'Verwendungszweck'));
    await tester.ensureVisible(letzte);
    await tester.pumpAndSettle();
    expect(tester.getRect(letzte).bottom, lessThanOrEqualTo(700));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });
}
