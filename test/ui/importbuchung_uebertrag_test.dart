import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/sicherung.dart' show Sicherung;
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/data/zahlungsziel.dart' show ZahlungszielFehlt;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenkontofeld.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kaestchentexte.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragslage_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragstexte.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart'
    show Belegquellen, belegquellenProvider;
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;

/// Die Konten und die Zeilen der Tests: zwei Konten, ein mögliches Paar
/// (Sparplan → Gutschrift), zwei mehrdeutige Paare, eine Zeile mit gleichem
/// Stichwort, eine wie früher und eine mit gleichem Umsatz.
Future<void> _daten(AppDatenbank db) async {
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
  for (final (i, (wort, kategorie)) in [
    ('Sparplan', 'Sparen & Vorsorge'),
    ('Bausparen', 'Sparen & Vorsorge'),
    ('Kiosk', 'Lebensmittel'),
  ].indexed) {
    await db.into(db.stichworte).insert(
        StichworteCompanion.insert(position: i + 1, stichwort: wort, kategorie: kategorie));
  }
  // Eine frühere Umbuchung mit dem Stichwort „Bausparen“ aufs Tagesgeld.
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: _tag(2026, 6, 1),
        beschreibung: 'Bausparen Rate Juni',
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungAbgang,
        betrag: 120,
        kontoId: Value(giro),
        gegenkontoId: Value(tagesgeld),
      ));
  // Derselbe Umsatz wie der Kiosk, von Hand auf dem Tagesgeld erfasst.
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: _tag(2026, 11, 18),
        beschreibung: 'Einkauf',
        kategorie: 'Lebensmittel',
        typ: buchungstypAusgabe,
        betrag: 77,
        kontoId: Value(tagesgeld),
      ));
  for (final (text, betrag, datum, konto) in [
    ('Dauerauftrag Sparplan', -300.0, _tag(2026, 11, 3), giro),
    ('Gutschrift', 300.0, _tag(2026, 11, 4), tagesgeld),
    ('Sparplan Sonderzahlung', -50.0, _tag(2026, 11, 22), giro),
    ('Bausparen Rate November', -120.0, _tag(2026, 11, 15), giro),
    ('Kiosk am Markt', -77.0, _tag(2026, 11, 20), giro),
    ('Ueberweisung A', -400.0, _tag(2026, 11, 10), giro),
    ('Ueberweisung B', -400.0, _tag(2026, 11, 10), giro),
    ('Eingang A', 400.0, _tag(2026, 11, 11), tagesgeld),
    ('Eingang B', 400.0, _tag(2026, 11, 11), tagesgeld),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(konto),
        ));
  }
}

/// Die Konten und Zeilen der Tests mit den Feldern: Giro, Tagesgeld und ein
/// Gemeinschaftskonto; eine Zeile mit einem Eintrag zwei Tage davor, ein
/// Eingang mit gebuchter Gegenseite, eine von Hand als Umbuchung gemerkte
/// Zeile mit Eintrag am selben Tag und drei Zeilen ohne Kategorie.
Future<void> _datenFelder(AppDatenbank db) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    name: const Value('Giro'),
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
  await db.into(db.stichworte).insert(StichworteCompanion.insert(
      position: 1,
      stichwort: 'Sparuebertrag',
      kategorie: buchungskategorieUmbuchung,
      gegenkontoId: Value(tagesgeld)));
  await db.into(db.stichworte).insert(StichworteCompanion.insert(
      position: 2,
      stichwort: 'Wochenmarkt',
      kategorie: 'Lebensmittel',
      gegenkontoId: Value(gemeinsam)));
  for (final (text, betrag, datum, typ, gegen) in [
    ('Umbuchung Oktober', 250.0, _tag(2026, 11, 3), buchungstypUmbuchungAbgang, tagesgeld),
    ('Monatsrate', 610.0, _tag(2026, 11, 8), buchungstypUmbuchungAbgang, tagesgeld),
    ('Umbuchung Tagesgeld Nov', 180.0, _tag(2026, 11, 12), buchungstypAusgabe, null),
  ]) {
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: text,
          kategorie: typ == buchungstypAusgabe ? 'Sonstiges' : buchungskategorieUmbuchung,
          typ: typ,
          betrag: betrag,
          kontoId: Value(giro),
          gegenkontoId: Value(gegen),
        ));
  }
  for (final (text, betrag, datum, konto) in [
    ('Rest Oktober', -250.0, _tag(2026, 11, 5), giro),
    ('Uebertrag vom Giro', 610.0, _tag(2026, 11, 9), tagesgeld),
    ('Umbuchung Tagesgeld Nov', -180.0, _tag(2026, 11, 12), giro),
    ('Sparuebertrag Dezember', 90.0, _tag(2026, 11, 20), tagesgeld),
    ('Wochenmarkt Samstag', -35.5, _tag(2026, 11, 21), giro),
    ('Zinsgutschrift', 12.34, _tag(2026, 11, 30), tagesgeld),
  ]) {
    final handwahl = text == 'Umbuchung Tagesgeld Nov';
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(konto),
          kategorieManuell: Value(handwahl ? buchungskategorieUmbuchung : ''),
          gegenkontoManuell: Value(handwahl ? tagesgeld : null),
        ));
  }
}

/// Wie [_datenFelder], aber das Stichwort „Sparuebertrag“ merkt eine Sparrate
/// statt einer Umbuchung. Unter „Umbuchung“ würde der Eingang auf dem
/// Tagesgeld, dessen Konto das Stichwort selbst nennt, still als Umbuchung
/// gebucht; als Sparrate fehlt ihm die Kategorie, und der Dialog fragt.
Future<void> _datenFelderEingangOhneKategorie(AppDatenbank db) async {
  await _datenFelder(db);
  await (db.update(db.stichworte)..where((s) => s.stichwort.equals('Sparuebertrag')))
      .write(const StichworteCompanion(kategorie: Value('Sparen & Vorsorge')));
}

/// Wie [_datenFelder], dazu zwei Abbuchungen vom Giro, die schon als
/// Umbuchung von Hand mit dem Haushaltskonto gespeichert sind: eine mit dem
/// Stichwort einer Umbuchung, eine ohne Stichwort.
Future<void> _datenGespeicherteUmbuchung(AppDatenbank db) async {
  await _datenFelder(db);
  final konten = await db.select(db.konten).get();
  int id(String name) => konten.singleWhere((k) => k.name == name).id;
  for (final (text, betrag, datum) in [
    ('Sparuebertrag Januar', -75.0, _tag(2026, 11, 25)),
    ('Bargeld Automat', -60.0, _tag(2026, 11, 26)),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(id('Giro')),
          kategorieManuell: const Value(buchungskategorieUmbuchung),
          gegenkontoManuell: Value(id('Haushaltskonto')),
        ));
  }
}

/// Die id des Kontos [name].
int _konto(Uebertragslage lage, String name) =>
    lage.konten.singleWhere((k) => k.name == name).id;

Gegenkontofeld _feld(WidgetTester tester) =>
    tester.widget<Gegenkontofeld>(_imDialog(find.byType(Gegenkontofeld)));

/// Die Titel der Kästchen im Dialog.
List<String> _kaestchen(WidgetTester tester) => [
      for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))))
        k.titel,
    ];

Future<ImportZeile> _zeile(WidgetTester tester, AppDatenbank db, int id) async =>
    (await tester.runAsync(
        () => (db.select(db.importzeilen)..where((x) => x.id.equals(id))).getSingle()))!;

Future<StichwortZeile?> _stichwort(WidgetTester tester, AppDatenbank db, String wort) async =>
    (await tester.runAsync<List<StichwortZeile>>(
            () => (db.select(db.stichworte)..where((s) => s.stichwort.equals(wort))).get()))!
        .firstOrNull;

Future<void> _merke(WidgetTester tester, String wort) async {
  await tester.enterText(
      _imDialog(find.widgetWithText(TextFormField, 'Als Stichwort merken')), wort);
  await tester.pumpAndSettle();
}

Future<void> _speichere(WidgetTester tester) =>
    _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Speichern')));

Future<void> _trotzdem(WidgetTester tester) =>
    _tippe(tester, _imDialog(find.text('Trotzdem übernehmen')));

TextButton _nebenaktion(WidgetTester tester) => tester.widget<TextButton>(
    _imDialog(find.widgetWithText(TextButton, 'Trotzdem übernehmen')));

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Was der Ersatz des Repositorys tut, bevor ein Schreibweg der Überträge
/// schreibt.
class _Eingriff {
  /// Hält jeden Schreibweg an, bis er erfüllt ist.
  Completer<void>? halt;

  /// Das wirft der Schreibweg, statt zu schreiben.
  Object? fehler;

  /// Diese Zeile verschwindet vorher aus der Importliste.
  int? zeileWeg;

  /// Das wirft das nächste Lesen der Importzeilen.
  Object? lesefehler;
}

/// Schreibt wie das echte Repository, nach dem [_Eingriff].
class _Ersatz extends KontoimportRepository {
  _Ersatz(this._datenbank, this._eingriff) : super(_datenbank);

  final AppDatenbank _datenbank;
  final _Eingriff _eingriff;

  Future<void> _vorher() async {
    await _eingriff.halt?.future;
    if (_eingriff.fehler case final fehler?) throw fehler;
    if (_eingriff.zeileWeg case final id?) {
      await _datenbank.customStatement('DELETE FROM importzeilen WHERE id = $id');
    }
  }

  @override
  Stream<List<ImportZeile>> beobachteImport() async* {
    if (_eingriff.lesefehler case final fehler?) throw fehler;
    yield* super.beobachteImport();
  }

  @override
  Future<void> uebertragSchreiben(Uebertragsschritt schritt,
      {required DateTime verarbeitetAm}) async {
    await _vorher();
    await super.uebertragSchreiben(schritt, verarbeitetAm: verarbeitetAm);
  }

  @override
  Future<void> uebernehmenMitGegenkonten(
      List<Uebernahme> zeilen, List<Bewegungsaenderung> gegenkonten,
      {required DateTime verarbeitetAm}) async {
    await _vorher();
    await super.uebernehmenMitGegenkonten(zeilen, gegenkonten, verarbeitetAm: verarbeitetAm);
  }

  @override
  Future<void> gleichenUmsatzUmhaengen(
      {required int importId, required Knoten eintrag, required DateTime verarbeitetAm}) async {
    await _vorher();
    await super.gleichenUmsatzUmhaengen(
        importId: importId, eintrag: eintrag, verarbeitetAm: verarbeitetAm);
  }
}

/// Liest die Konten wie das echte Repository – außer [lesefehler] ist gesetzt.
class _Kontenlesen extends KontenRepository {
  _Kontenlesen(super.db);

  /// Das wirft das nächste Lesen der Konten.
  Object? lesefehler;

  @override
  Stream<List<KontoZeile>> beobachteKonten() async* {
    if (lesefehler case final fehler?) throw fehler;
    yield* super.beobachteKonten();
  }
}

/// Ein Sicherungslauf, der nur zählt, wie oft gesichert wird.
class _Zaehler extends Sicherungslauf {
  var sicherungen = 0;

  @override
  Future<Sicherung?> jetzt() async {
    sicherungen++;
    return null;
  }
}

/// Startet die App mit [vorbereiten] und öffnet den Kontoimport; mit
/// [eingriff] schreibt der Ersatz des Repositorys, mit [lauf] sichert der
/// Zähler, mit [konten] liest der Ersatz die Konten, mit [belege] steht der
/// Stand der Steuerbelege fest.
Future<(AppDatenbank, ProviderContainer)> _start(WidgetTester tester,
    {Future<void> Function(AppDatenbank db) vorbereiten = _daten,
    _Eingriff? eingriff,
    _Zaehler? lauf,
    _Kontenlesen Function(AppDatenbank db)? konten,
    AsyncValue<Belegquellen> Function()? belege}) async {
  final db = await starteApp(tester, vorbereiten: vorbereiten, ueberschreiben: [
    if (eingriff != null)
      kontoimportRepositoryProvider
          .overrideWith((ref) => _Ersatz(ref.watch(datenbankProvider), eingriff)),
    if (lauf != null) sicherungslaufProvider.overrideWith(() => lauf),
    if (konten != null)
      kontenRepositoryProvider.overrideWith((ref) => konten(ref.watch(datenbankProvider))),
    if (belege != null) belegquellenProvider.overrideWith((ref) => belege()),
  ]);
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
  final container = ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));
  return (db, container);
}

/// Öffnet den Dialog zur Zeile mit dem Text [text].
Future<void> _oeffne(WidgetTester tester, String text) async {
  await _tippe(
      tester, find.descendant(of: find.byType(Datentabelle), matching: find.text(text)).first);
  expect(find.byType(ImportbuchungDialog), findsOneWidget);
}

Finder _imDialog(Finder f) => find.descendant(of: find.byType(ImportbuchungDialog), matching: f);

FilledButton _hauptknopf(WidgetTester tester) =>
    tester.widget<FilledButton>(_imDialog(find.byType(FilledButton)));

Future<void> _uebernimm(WidgetTester tester) =>
    _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));

Future<void> _ziel(WidgetTester tester, Uebertragsziel ziel) =>
    _tippe(tester, _imDialog(find.text(zieltext[ziel]!)));

/// Wählt [wert] im Auswahlfeld [bezeichnung] des Dialogs.
Future<void> _waehle<T>(WidgetTester tester, String bezeichnung, String wert) async {
  await _tippe(tester, _imDialog(find.widgetWithText(DropdownButtonFormField<T>, bezeichnung)));
  await _tippe(tester, find.text(wert).last);
}

Uebertragsziel? _gewaehlt(WidgetTester tester) =>
    tester.widget<RadioGroup<Uebertragsziel>>(find.byType(RadioGroup<Uebertragsziel>)).groupValue;

({Uebertragslage lage, Map<int, Zuordnung> alle}) _stand(ProviderContainer c) => (
      lage: c.read(uebertragslageProvider).requireValue,
      alle: c.read(einordnungProvider).requireValue,
    );

Future<int> _zeileId(WidgetTester tester, AppDatenbank db, String text) async =>
    (await tester.runAsync(() => (db.select(db.importzeilen)
          ..where((z) => z.verwendungszweck.equals(text)))
        .getSingle()))!
        .id;

Future<List<BuchungZeile>> _buchungen(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.buchungen).get()))!;

Future<List<String>> _offen(WidgetTester tester, AppDatenbank db) async => [
      for (final z in (await tester.runAsync(() => db.select(db.importzeilen).get()))!)
        z.verwendungszweck,
    ];

/// Schreibt [schreiben] neben der App und lässt die Anbieter nachziehen.
Future<void> _schreibe(WidgetTester tester, Future<void> Function() schreiben) async {
  await tester.runAsync(schreiben);
  await tester.pumpAndSettle();
}

/// Benennt das Konto jeder neuen Datenbank in „Giro“ um und legt die Konten
/// [weitere] als (Name, Art, Anfangsdatum) an; alle mit Anfangsstand. Leert
/// die Stichwörter. Liefert die ids nach Namen.
Future<Map<String, int>> _konten(AppDatenbank db, List<(String, String, DateTime)> weitere) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(_tag(2026, 1, 1)),
  ));
  final ids = {'Giro': giro};
  for (final (i, (name, art, am)) in weitere.indexed) {
    ids[name] = await db.into(db.konten).insert(KontenCompanion.insert(
          name: name,
          art: art,
          anfangsstand: const Value(500),
          anfangsstandAm: Value(am),
          position: Value(i + 2),
        ));
  }
  return ids;
}

Future<void> _neuesStichwort(AppDatenbank db, int position, String wort, String kategorie,
        {int? gegenkonto, String? vertrag}) =>
    db.into(db.stichworte).insert(StichworteCompanion.insert(
      position: position,
      stichwort: wort,
      kategorie: kategorie,
      ziel: Value(vertrag == null ? 'Haushaltsbuch' : 'Zahlungen'),
      zahlungsart: Value(vertrag == null ? null : zahlungsartVertrag),
      zuordnung: Value(vertrag),
      gegenkontoId: Value(gegenkonto),
    ));

Future<void> _neueBuchung(AppDatenbank db, int konto, DateTime datum, String text, String typ,
        String kategorie, double betrag, {int? gegenkonto}) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
      datum: datum,
      beschreibung: text,
      kategorie: kategorie,
      typ: typ,
      betrag: betrag,
      kontoId: Value(konto),
      gegenkontoId: Value(gegenkonto),
    ));

Future<void> _neueZeile(AppDatenbank db, int konto, DateTime datum, String text, double betrag,
        {int? gegenkontoManuell}) =>
    db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
      buchungstag: datum,
      verwendungszweck: text,
      betrag: betrag,
      kontoId: Value(konto),
      gegenkontoManuell: Value(gegenkontoManuell),
    ));

/// Die Wahl, die der Abschnitt beim Klick auf [ziel] bildet: am zugeteilten
/// Umsatz (oder [kandidat]) mit vorbelegten Pflichtfeldern.
Wahl _wahlBeimKlick(Uebertragslage lage, Zuordnung z, Uebertragsziel ziel, {Knoten? kandidat}) {
  final k = kandidat ?? (z.halt == Halt.moeglich ? z.zuteilung?.kandidat : null);
  final p = pflichtfelder(lage, z, ziel, kandidat: k);
  return (
    ziel: ziel,
    kandidat: k,
    gegenkonto: p.gegenkontoVorbelegt,
    kategorie: p.kategorieAusRegel,
    keinUebertragAn: ziel == Uebertragsziel.keinUebertrag ? z.zeileId : null,
  );
}

/// Ein Satz mit geschützten Leerzeichen als einfache.
String _einfach(String satz) => satz.replaceAll(RegExp('[  ]'), ' ');

/// Der Wirkungssatz, den der Dialog unter dem gewählten Ziel zeigen muss.
String _wirkungssatzZu(Uebertragslage lage, Zuordnung z, Wahl w) =>
    wirkungssatz(lage, wirkungszeile(lage, z, w)!);

/// Öffnet die Zeile [text], wählt [ziel] und prüft, dass genau der
/// Wirkungssatz der Textfunktion darunter steht; liefert ihn ohne geschützte
/// Leerzeichen.
Future<String> _wirkungImDialog(WidgetTester tester, AppDatenbank db, ProviderContainer c,
    String text, Uebertragsziel ziel) async {
  final id = await _zeileId(tester, db, text);
  await _oeffne(tester, text);
  final (:lage, :alle) = _stand(c);
  final z = alle[id]!;
  expect(z.halt, isNot(Halt.keiner), reason: text);
  await _ziel(tester, ziel);
  final satz = _wirkungssatzZu(lage, z, _wahlBeimKlick(lage, z, ziel));
  expect(_imDialog(find.text(satz)), findsOneWidget, reason: text);
  expect(_hauptknopf(tester).onPressed, isNotNull, reason: text);
  expect(tester.takeException(), isNull);
  await _tippe(tester, _imDialog(find.text('Abbrechen')));
  expect(find.byType(ImportbuchungDialog), findsNothing);
  return _einfach(satz);
}

/// Die Texte unter jedem Kästchen des Dialogs, ohne den Titel.
List<List<String>> _saetzeUnterKaestchen(WidgetTester tester) => [
      for (final e in _imDialog(find.byType(Kaestchenzeile)).evaluate())
        [
          for (final t in tester.widgetList<Text>(
              find.descendant(of: find.byWidget(e.widget), matching: find.byType(Text))))
            if (t.data != (e.widget as Kaestchenzeile).titel) t.data ?? '',
        ],
    ];

/// Giro, Tagesgeld, Visa und Haushaltskonto mit je einem Paar für die Sätze
/// ohne Vorwahl: eine gebuchte Sparrate mit erklärtem Eingang (einmal), ein
/// Eingang auf dem Haushaltskonto ohne Stichwort, eine Gutschrift auf der
/// Karte ohne jedes Stichwort und ein Eingang, zu dem zwei Überweisungen
/// passen.
Future<void> _datenOhneVorwahl(AppDatenbank db) async {
  final k = await _konten(db, [
    ('Tagesgeld', kontoartTagesgeld, _tag(2026, 1, 1)),
    ('Visa', kontoartKreditkarte, _tag(2026, 1, 1)),
    ('Haushaltskonto', kontoartGemeinschaftskonto, _tag(2026, 1, 1)),
  ]);
  final giro = k['Giro']!;
  await _neueBuchung(db, giro, _tag(2026, 11, 3), 'Sparplan', buchungstypAusgabe,
      'Sparen & Vorsorge', 300);
  await _neueZeile(db, k['Tagesgeld']!, _tag(2026, 11, 4), 'Gutschrift Sparplan', 300,
      gegenkontoManuell: giro);
  await _neueZeile(db, giro, _tag(2026, 11, 10), 'Ueberweisung Haushalt', -250);
  await _neueZeile(db, k['Haushaltskonto']!, _tag(2026, 11, 11), 'Gutschrift Haushalt', 250);
  await _neueZeile(db, giro, _tag(2026, 11, 15), 'PayPal Shop', -19.99);
  await _neueZeile(db, k['Visa']!, _tag(2026, 11, 17), 'PayPal Gutschrift', 19.99);
  await _neueZeile(db, giro, _tag(2026, 11, 20), 'Ueberweisung Nord', -400);
  await _neueZeile(db, giro, _tag(2026, 11, 20), 'Ueberweisung Sued', -400);
  await _neueZeile(db, k['Haushaltskonto']!, _tag(2026, 11, 21), 'Eingang Haushalt', 400);
}

/// Giro, Tagesgeld und Visa mit Paaren an gebuchten Gegenseiten: Ausgabe,
/// Einnahme, Erstattung, Umbuchung (Abgang) und Umbuchung (Zugang), einer
/// Zahlung an einen Vertrag und einem Eingang, den früher eine Umbuchung traf.
Future<void> _datenWirkung(AppDatenbank db) async {
  final k = await _konten(db, [
    ('Tagesgeld', kontoartTagesgeld, _tag(2026, 1, 1)),
    ('Visa', kontoartKreditkarte, _tag(2026, 1, 1)),
  ]);
  final giro = k['Giro']!, tagesgeld = k['Tagesgeld']!, visa = k['Visa']!;
  await _neueBuchung(db, giro, _tag(2026, 11, 2), 'VISA Abrechnung November', buchungstypAusgabe,
      'Freizeit & Urlaub', 540);
  await _neueZeile(db, visa, _tag(2026, 11, 3), 'Ausgleich Kartenkonto', 540);
  await _neueZeile(db, giro, _tag(2026, 11, 5), 'Uebertrag Tagesgeld', -150);
  await _neueBuchung(
      db, tagesgeld, _tag(2026, 11, 6), 'Bonus', buchungstypEinnahme, 'Kapitalerträge', 150);
  await _neueZeile(db, giro, _tag(2026, 11, 8), 'Kartenausgleich Haendler', -60);
  await _neueBuchung(db, visa, _tag(2026, 11, 7), 'Gutschrift Haendler', buchungstypErstattung,
      'Freizeit & Urlaub', 60);
  await _neueBuchung(db, giro, _tag(2026, 11, 8), 'Monatsuebertrag', buchungstypUmbuchungAbgang,
      buchungskategorieUmbuchung, 610);
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 9), 'Eingang Monatsuebertrag', 610);
  await _neueZeile(db, giro, _tag(2026, 11, 12), 'Uebertrag Ruecklage', -720);
  await _neueBuchung(db, tagesgeld, _tag(2026, 11, 12), 'Ruecklage', buchungstypUmbuchungZugang,
      buchungskategorieUmbuchung, 720);
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
      name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge', betrag: 100, intervall: 'monatlich'));
  await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: _tag(2026, 11, 1),
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Bausparvertrag',
        betrag: 100,
        notiz: const Value('Rate Bausparen'),
        kontoId: Value(giro),
      ));
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 2), 'Eingang Bausparen', 100);
  await _neuesStichwort(db, 1, 'Rueckzahlung Kasse', 'Lebensmittel');
  await _neueBuchung(db, giro, _tag(2026, 6, 10), 'Rueckzahlung Kasse Juni',
      buchungstypUmbuchungZugang, buchungskategorieUmbuchung, 30,
      gegenkonto: tagesgeld);
  await _neueZeile(db, giro, _tag(2026, 11, 15), 'Rueckzahlung Kasse November', 35);
}

/// Giro und Tagesgeld mit Paaren, deren Kästchen leer bleiben: drei Texte
/// ohne Stichwort, die eine, zwei und vier frühere Ausgaben träfen, und zwei
/// Stichwörter, die auch eine bzw. zwei offene Abbuchungen vom Tagesgeld
/// treffen.
Future<void> _datenKaestchen(AppDatenbank db) async {
  final k = await _konten(db, [('Tagesgeld', kontoartTagesgeld, _tag(2026, 1, 1))]);
  final giro = k['Giro']!, tagesgeld = k['Tagesgeld']!;
  for (final (i, (wort, monate)) in [
    ('Urlaubskasse', [3]),
    ('Autokasse', [3, 4]),
    ('Gartenkasse', [3, 4, 5, 6]),
  ].indexed) {
    for (final m in monate) {
      await _neueBuchung(db, giro, _tag(2026, m, 3 + i), 'Dauerauftrag $wort', buchungstypAusgabe,
          'Freizeit & Urlaub', 25);
    }
    await _neueZeile(db, giro, _tag(2026, 11, 3 + 2 * i), 'Dauerauftrag $wort', -300.0 - 10 * i);
    await _neueZeile(
        db, tagesgeld, _tag(2026, 11, 4 + 2 * i), 'Gutschrift $wort', 300.0 + 10 * i);
  }
  await _neuesStichwort(db, 1, 'Transfer', 'Lebensmittel');
  await _neuesStichwort(db, 2, 'Ruecklage', 'Lebensmittel');
  await _neueZeile(db, giro, _tag(2026, 11, 12), 'Transfer', -500);
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 13), 'Eingang vom Girokonto A', 500);
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 14), 'Transfer zurueck', -40);
  await _neueZeile(db, giro, _tag(2026, 11, 16), 'Ruecklage', -600);
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 17), 'Eingang vom Girokonto B', 600);
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 18), 'Ruecklage zurueck', -45);
  await _neueZeile(db, tagesgeld, _tag(2026, 11, 19), 'Ruecklage Rest', -46);
}

/// Giro, Tagesgeld und Bauspar: ein Stichwort und ein Vertrag nennen das
/// Tagesgeld, das im Oktober noch Eingänge dazu bekam; im November gehen sie
/// auf Bauspar ein.
Future<void> _datenBisherigesKonto(AppDatenbank db) async {
  final k = await _konten(db, [
    ('Tagesgeld', kontoartTagesgeld, _tag(2026, 1, 1)),
    ('Bauspar', kontoartTagesgeld, _tag(2026, 1, 1)),
  ]);
  final giro = k['Giro']!, tagesgeld = k['Tagesgeld']!, bauspar = k['Bauspar']!;
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
        name: 'Praemiensparen',
        kategorie: 'Sparen & Vorsorge',
        betrag: 50,
        intervall: 'monatlich',
        zielkontoId: Value(tagesgeld),
      ));
  await _neuesStichwort(db, 1, 'Sparplan', 'Sparen & Vorsorge', gegenkonto: tagesgeld);
  await _neuesStichwort(db, 2, 'Praemie', 'Sparen & Vorsorge', vertrag: 'Praemiensparen');
  await _neueBuchung(db, tagesgeld, _tag(2026, 10, 3), 'Sparplan Oktober',
      buchungstypUmbuchungZugang, buchungskategorieUmbuchung, 200,
      gegenkonto: giro);
  await _neueBuchung(db, tagesgeld, _tag(2026, 10, 6), 'Praemie Oktober',
      buchungstypUmbuchungZugang, buchungskategorieUmbuchung, 50,
      gegenkonto: giro);
  await _neueZeile(db, bauspar, _tag(2026, 11, 3), 'Sparplan November', 200);
  await _neueZeile(db, bauspar, _tag(2026, 11, 5), 'Praemie November', 50);
}

/// Giro und Visa mit Anfang am 1. März: eine gebuchte Giro-Ausgabe und eine
/// gebuchte Erstattung auf der Karte, beide vor dem Anfang der Karte, je mit
/// offener Gegenseite; dazu eine Giro-Abbuchung mit dem Stichwort der einen
/// offenen Seite, aber ohne Gegenseite.
Future<void> _datenKarte(AppDatenbank db) async {
  final k = await _konten(db, [('Visa', kontoartKreditkarte, _tag(2026, 3, 1))]);
  final giro = k['Giro']!, visa = k['Visa']!;
  await _neuesStichwort(db, 1, 'Kartenkonto', 'Freizeit & Urlaub');
  await _neueBuchung(db, giro, _tag(2026, 2, 27), 'VISA Abrechnung Februar', buchungstypAusgabe,
      'Freizeit & Urlaub', 540);
  await _neueZeile(db, visa, _tag(2026, 3, 2), 'Ausgleich Visa', 540);
  await _neueBuchung(db, visa, _tag(2026, 2, 25), 'Gutschrift Reisebuero', buchungstypErstattung,
      'Freizeit & Urlaub', 310);
  await _neueZeile(db, giro, _tag(2026, 3, 3), 'Kartenkonto Ausgleich', -310);
  await _neueZeile(db, giro, _tag(2026, 3, 10), 'Kartenkonto Gebuehr', -12);
}

/// Giro, Tagesgeld, Haushaltskonto und das geschlossene Sparkonto „Altspar“
/// mit vier Stichwörtern: zwei Umbuchungen mit Konto, eine Sparrate mit
/// Sparkonto und eine Ausgabe ohne Konto. Liefert die ids nach Namen.
Future<Map<String, int>> _datenGegenkonto(AppDatenbank db) async {
  final k = await _konten(db, [
    ('Tagesgeld', kontoartTagesgeld, _tag(2026, 1, 1)),
    ('Haushaltskonto', kontoartGemeinschaftskonto, _tag(2026, 1, 1)),
    ('Altspar', kontoartTagesgeld, _tag(2026, 1, 1)),
  ]);
  await (db.update(db.konten)..where((x) => x.id.equals(k['Altspar']!)))
      .write(KontenCompanion(geschlossenAm: Value(_tag(2026, 6, 30))));
  const umbuchung = buchungskategorieUmbuchung;
  await _neuesStichwort(db, 1, 'Sparuebertrag', umbuchung, gegenkonto: k['Tagesgeld']);
  await _neuesStichwort(db, 2, 'Haushaltsgeld', umbuchung, gegenkonto: k['Haushaltskonto']);
  await _neuesStichwort(db, 3, 'Sparrate', 'Sparen & Vorsorge', gegenkonto: k['Tagesgeld']);
  await _neuesStichwort(db, 4, 'Supermarkt', 'Lebensmittel');
  return k;
}

/// Die id zu einem Namen der Fälle: ein Konto, „–“ für „kein Gegenkonto“,
/// „weg“ für ein Konto, das es nicht mehr gibt; null bleibt null.
int? _gegenkontoId(Map<String, int> ids, String? name) => switch (name) {
      null => null,
      '–' => gegenkontoKeines,
      'weg' => 999,
      _ => ids[name]!,
    };

/// Das Gegenkonto, mit dem die Liste die Zeile [id] bucht: aus der Einordnung
/// und aus der Übernahme, die die Liste bildet (ohne Kategorie gibt es keine).
(int?, int?) _listengegenkonto(ProviderContainer c, int id) {
  final b = c.read(kontoimportProvider).requireValue.zeilen.singleWhere((b) => b.zeile.id == id);
  int? uebernahme;
  if (b.regel.kategorie == null) {
    uebernahme = b.uebertrag?.gegenkontoId;
  } else if (b.regel.ziel == Importziel.haushaltsbuch) {
    final g = b.uebernahme.buchung!.gegenkontoId;
    uebernahme = g.present ? g.value : null;
  }
  return (c.read(einordnungProvider).requireValue[id]?.gegenkontoId, uebernahme);
}

/// Was das Feld „Kategorie“ des Dialogs gerade zeigt.
String? _kategorieImFeld(WidgetTester tester) =>
    tester.widget<DropdownButton<String>>(_imDialog(find.byType(DropdownButton<String>))).value;

typedef _Schritt = Future<void> Function(WidgetTester tester);

_Schritt _kategorieWahl(String k) => (t) => _waehle<String>(t, 'Kategorie', k);
_Schritt _gegenkontoWahl(String konto) => (t) => _waehle<int?>(t, 'Gegenkonto', konto);
_Schritt _zielWahl(String ziel) => (t) => _waehle<Importziel?>(t, 'Ziel', ziel);

/// Ein Fall des Felds „Gegenkonto“: die Zeile [text] über [betrag] auf
/// [konto] mit den gespeicherten Spalten [k0], [g0] (Namen wie bei
/// [_gegenkontoId]) und [z0], auf Wunsch mit einer gebuchten Umbuchung zwischen
/// Giro und Tagesgeld als stimmiger Gegenseite ([paar]); die [schritte] im Dialog; was das Feld
/// danach zeigt ([feld], dazu [kategorie] im Feld „Kategorie“
/// und [angebot]), was „Speichern“ an die Zeile schreibt ([spalten]) und mit
/// welchem Gegenkonto die Liste danach bucht ([liste]). [zurueck] heißt: Die
/// Kategorie steht wieder auf „Automatisch“ – das Feld ist gesperrt, nennt
/// kein Konto und zeigt den Hilfetext. [gesperrt] heißt: Die Kategorie lässt
/// keine Wahl zu, das Feld nennt nur das Konto der Einordnung. Auf Wunsch
/// kommt ein fünftes Stichwort dazu: [stichwort] mit Wort, Kategorie und
/// Gegenkonto oder [vertragswort] auf den Vertrag „Bausparvertrag“.
class _Fall {
  const _Fall(
    this.name, {
    required this.text,
    required this.betrag,
    this.konto = 'Giro',
    this.k0 = '',
    this.g0,
    this.z0 = '',
    this.paar = false,
    this.stichwort,
    this.vertragswort,
    this.schritte = const [],
    this.kategorie,
    this.angebot,
    required this.feld,
    this.zurueck = false,
    this.gesperrt = false,
    required this.spalten,
    required this.liste,
  });

  final String name, text, konto, k0, z0;
  final double betrag;
  final String? g0, kategorie, feld, liste, vertragswort;
  final bool paar, zurueck, gesperrt;
  final (String, String, String?)? stichwort;
  final List<_Schritt> schritte;
  final List<String>? angebot;
  final (String, String?) spalten;
}

/// Prüft einen [_Fall]: Anzeige des Felds vor „Speichern“, die Spalten der
/// Zeile danach, das Gegenkonto von Einordnung und Übernahme der Liste und
/// die Anzeige beim nächsten Öffnen. Außer nach dem Wechsel zurück auf
/// „Automatisch“ nennen alle vier dasselbe Konto; danach zeigt das nächste
/// Öffnen das Konto der Einordnung. Die Liste führt die Zeile danach im
/// Haushaltsbuch – nur dort gibt es das Feld.
Future<void> _pruefeFall(WidgetTester tester, _Fall f) async {
  var ids = <String, int>{};
  final (db, c) = await _start(tester, vorbereiten: (db) async {
    ids = await _datenGegenkonto(db);
    if (f.stichwort case (final wort, final kategorie, final gegenkonto)?) {
      await _neuesStichwort(db, 5, wort, kategorie, gegenkonto: _gegenkontoId(ids, gegenkonto));
    }
    if (f.vertragswort case final wort?) {
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Bausparvertrag',
          kategorie: 'Sparen & Vorsorge',
          betrag: 90,
          intervall: 'monatlich'));
      await _neuesStichwort(db, 5, wort, 'Sparen & Vorsorge', vertrag: 'Bausparvertrag');
    }
    if (f.paar) {
      // Zu einem Eingang der Abgang vom Giro, zu einer Abbuchung der Zugang
      // auf dem Tagesgeld.
      final eingang = f.betrag > 0;
      await _neueBuchung(db, ids[eingang ? 'Giro' : 'Tagesgeld']!, _tag(2026, 11, 8),
          'Monatsrate', eingang ? buchungstypUmbuchungAbgang : buchungstypUmbuchungZugang,
          buchungskategorieUmbuchung, f.betrag.abs(),
          gegenkonto: ids[eingang ? 'Tagesgeld' : 'Giro']);
    }
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(2026, 11, 9),
          verwendungszweck: f.text,
          betrag: f.betrag,
          kontoId: Value(ids[f.konto]!),
          kategorieManuell: Value(f.k0),
          zielManuell: Value(f.z0),
          gegenkontoManuell: Value(_gegenkontoId(ids, f.g0)),
        ));
  });
  int? id(String? name) => _gegenkontoId(ids, name);
  final grund = f.name;
  final zeileId = await _zeileId(tester, db, f.text);
  await _oeffne(tester, f.text);
  for (final schritt in f.schritte) {
    await schritt(tester);
  }

  // Was das Feld vor „Speichern“ zeigt.
  final feld = _feld(tester);
  if (f.kategorie case final k?) expect(_kategorieImFeld(tester), k, reason: grund);
  expect(feld.angebot.gesperrt, f.zurueck || f.gesperrt, reason: grund);
  expect(feld.wert, id(f.feld), reason: grund);
  if (feld.wert case final wert?) {
    expect([for (final k in feld.angebot.konten) k.id], contains(wert), reason: grund);
  }
  if (f.angebot case final namen?) {
    expect([for (final k in feld.angebot.konten) k.id], [for (final n in namen) ids[n]],
        reason: grund);
  }
  expect(_imDialog(find.text(gegenkontoAutomatischText)),
      f.zurueck ? findsOneWidget : findsNothing,
      reason: grund);

  // Was „Speichern“ an die Zeile schreibt.
  await _speichere(tester);
  expect(find.byType(ImportbuchungDialog), findsNothing, reason: grund);
  final zeile = await _zeile(tester, db, zeileId);
  expect((zeile.kategorieManuell, zeile.gegenkontoManuell), (f.spalten.$1, id(f.spalten.$2)),
      reason: grund);

  // Wohin und womit Einordnung und Übernahme der Liste danach buchen.
  final (zielEinordnung, zielListe, liste) = _listenziel(c, zeileId);
  expect((zielEinordnung, zielListe), (Importziel.haushaltsbuch, Importziel.haushaltsbuch),
      reason: grund);
  expect(liste, (id(f.liste), id(f.liste)), reason: grund);
  if (!f.zurueck) expect(liste.$1, feld.wert, reason: grund);

  // Was das Feld beim nächsten Öffnen zeigt.
  await _oeffne(tester, f.text);
  expect(_feld(tester).wert, liste.$1, reason: grund);
  expect(_imDialog(find.text(gegenkontoAutomatischText)), findsNothing, reason: grund);
  await _tippe(tester, _imDialog(find.text('Abbrechen')));
  expect(tester.takeException(), isNull, reason: grund);
  await beendeApp(tester);
}

const _umbuchung = buchungskategorieUmbuchung;

/// Die Fälle des Felds „Gegenkonto“ nach seinen Zuständen: wie gespeichert,
/// Feld geändert, Kategorie von Hand gewechselt, Ziel einer Zahlung von Hand
/// gewechselt, zurück auf „Automatisch“.
final _faelle = <String, List<_Fall>>{
  'wie gespeichert': [
    _Fall('frische Zeile, Vorschlag aus einem stimmigen Paar',
        text: 'Uebertrag vom Giro', betrag: 610, konto: 'Tagesgeld', paar: true,
        feld: 'Giro', spalten: ('', null), liste: 'Giro'),
    _Fall('frische Zeile, Umbuchung mit Konto aus dem Stichwort',
        text: 'Haushaltsgeld Maerz', betrag: -80,
        feld: 'Haushaltskonto', spalten: ('', null), liste: 'Haushaltskonto'),
    _Fall('frische Zeile, Ausgabe mit Sparkonto aus dem Stichwort',
        text: 'Sparrate Maerz', betrag: -90,
        feld: 'Tagesgeld', spalten: ('', null), liste: 'Tagesgeld'),
    _Fall('frische Zeile ohne Vorschlag',
        text: 'Supermarkt Nord', betrag: -23.45,
        feld: null, spalten: ('', null), liste: null),
    _Fall('frische Zeile mit gespeichertem Konto ohne Kategorie, das die Einordnung nicht bucht',
        text: 'Sparuebertrag April', betrag: -40, g0: 'Haushaltskonto',
        feld: 'Tagesgeld', spalten: ('', 'Haushaltskonto'), liste: 'Tagesgeld'),
    _Fall('frische Zeile mit gespeichertem „–“ ohne Kategorie, Stichwort mit Konto',
        text: 'Sparuebertrag Mai', betrag: -41, g0: '–',
        feld: 'Tagesgeld', spalten: ('', '–'), liste: 'Tagesgeld'),
    _Fall('gespeicherte Umbuchung mit offenem Konto',
        text: 'Bargeld Automat', betrag: -60, k0: _umbuchung, g0: 'Haushaltskonto',
        feld: 'Haushaltskonto', spalten: (_umbuchung, 'Haushaltskonto'),
        liste: 'Haushaltskonto'),
    _Fall('gespeicherte Umbuchung mit geschlossenem Konto',
        text: 'Bargeld Automat', betrag: -61, k0: _umbuchung, g0: 'Altspar',
        feld: 'Altspar', spalten: (_umbuchung, 'Altspar'), liste: 'Altspar'),
    _Fall('gespeicherte Umbuchung mit „–“',
        text: 'Sparuebertrag Juli', betrag: -62, k0: _umbuchung, g0: '–',
        feld: null, spalten: (_umbuchung, '–'), liste: null),
    _Fall('gespeicherte Umbuchung ohne Konto, Vorschlag aus dem Stichwort',
        text: 'Sparuebertrag Juni', betrag: -42, k0: _umbuchung,
        feld: 'Tagesgeld', spalten: (_umbuchung, null), liste: 'Tagesgeld'),
    _Fall('gespeicherte Ausgabe mit Sparkonto',
        text: 'Einkauf Markt', betrag: -15, k0: 'Lebensmittel', g0: 'Tagesgeld',
        feld: 'Tagesgeld', spalten: ('Lebensmittel', 'Tagesgeld'), liste: 'Tagesgeld'),
    _Fall('gespeicherte Ausgabe mit einem Konto, das kein Sparkonto ist',
        text: 'Einkauf Markt', betrag: -16, k0: 'Lebensmittel', g0: 'Haushaltskonto',
        feld: null, spalten: ('Lebensmittel', 'Haushaltskonto'), liste: null),
    _Fall('gespeichertes Konto, das es nicht mehr gibt',
        text: 'Bargeld Automat', betrag: -63, k0: _umbuchung, g0: 'weg',
        feld: null, spalten: (_umbuchung, 'weg'), liste: null),
    _Fall('„Automatisch“ und wieder die gespeicherte Kategorie',
        text: 'Sparuebertrag Januar', betrag: -76, k0: _umbuchung, g0: 'Haushaltskonto',
        schritte: [_kategorieWahl('Automatisch: Umbuchung'), _kategorieWahl(_umbuchung)],
        kategorie: _umbuchung,
        feld: 'Haushaltskonto', spalten: (_umbuchung, 'Haushaltskonto'),
        liste: 'Haushaltskonto'),
    // Mit einem im Dialog gewählten Ziel rechnet der Dialog nach der Regel von
    // Hand, die Liste nach der Einordnung mit dem gespeicherten Ziel. An einer
    // Sparrate mit Sparkonto aus dem Stichwort steht das Ziel fest.
    _Fall('Ziel im Dialog gewählt, Ausgabe ohne Vorschlag',
        text: 'Supermarkt Nord', betrag: -25, schritte: [_zielWahl('Haushaltsbuch')],
        feld: null, spalten: ('', null), liste: null),
    // Unter einer Kategorie, die keine Wahl zulässt, nennt das gesperrte Feld
    // kein Konto: Die Einordnung behält ein Sparkonto nur unter einer Kategorie
    // der Ausgaben.
    _Fall('gespeicherte „Kreditraten“ im Haushaltsbuch, Sparkonto aus dem Stichwort',
        text: 'Sparrate Maerz', betrag: -97, k0: buchungskategorieKreditraten,
        z0: 'Haushaltsbuch', gesperrt: true,
        feld: null, spalten: (buchungskategorieKreditraten, null), liste: null),
    _Fall('gespeicherte Kategorie, die in keiner Liste steht, mit Sparkonto',
        text: 'Einkauf Markt', betrag: -18, k0: 'Hobby', g0: 'Tagesgeld', gesperrt: true,
        feld: null, spalten: ('Hobby', 'Tagesgeld'), liste: null),
    _Fall('gespeicherte Kategorie, die in keiner Liste steht, mit einem Konto ohne Sparkonto',
        text: 'Einkauf Markt', betrag: -19, k0: 'Hobby', g0: 'Haushaltskonto', gesperrt: true,
        feld: null, spalten: ('Hobby', 'Haushaltskonto'), liste: null),
    _Fall('gespeicherte Kategorie, die in keiner Liste steht, Sparkonto aus der Gegenseite',
        text: 'Ueberweisung Juli', betrag: -300, k0: 'Hobby', paar: true, gesperrt: true,
        feld: null, spalten: ('Hobby', null), liste: null),
    // Aus einem Stichwort bucht die Einordnung unter einer solchen Kategorie
    // ohne Gegenkonto.
    _Fall('Stichwort mit Sparkonto und einer Kategorie, die in keiner Liste steht: kein Konto',
        text: 'Vereinskasse Beitrag', betrag: -21,
        stichwort: ('Vereinskasse', 'Hobby', 'Tagesgeld'), gesperrt: true,
        feld: null, spalten: ('', null), liste: null),
  ],
  'Feld geändert': [
    _Fall('Eingang, anderes Konto unter „Automatisch: Umbuchung“',
        text: 'Uebertrag vom Giro', betrag: 610, konto: 'Tagesgeld', paar: true,
        schritte: [_gegenkontoWahl('Haushaltskonto')],
        kategorie: _umbuchung, angebot: ['Giro', 'Haushaltskonto'],
        feld: 'Haushaltskonto', spalten: (_umbuchung, 'Haushaltskonto'),
        liste: 'Haushaltskonto'),
    _Fall('Abbuchung, anderes Konto unter „Automatisch: Umbuchung“',
        text: 'Haushaltsgeld Maerz', betrag: -80, schritte: [_gegenkontoWahl('Tagesgeld')],
        kategorie: _umbuchung,
        feld: 'Tagesgeld', spalten: (_umbuchung, 'Tagesgeld'), liste: 'Tagesgeld'),
    _Fall('„–“ unter „Automatisch: Umbuchung“',
        text: 'Haushaltsgeld Maerz', betrag: -81, schritte: [_gegenkontoWahl('–')],
        kategorie: _umbuchung, feld: null, spalten: (_umbuchung, '–'), liste: null),
    _Fall('Wahl im Feld unter „Automatisch: Umbuchung“, dann wieder „Automatisch“',
        text: 'Uebertrag vom Giro', betrag: 611, konto: 'Tagesgeld', paar: true,
        schritte: [
          _gegenkontoWahl('Haushaltskonto'),
          _kategorieWahl('Automatisch: Umbuchung'),
        ],
        kategorie: '',
        feld: 'Giro', spalten: ('', null), liste: 'Giro'),
    _Fall('Sparkonto unter „Automatisch: Lebensmittel“',
        text: 'Supermarkt Nord', betrag: -24, schritte: [_gegenkontoWahl('Tagesgeld')],
        kategorie: 'Lebensmittel',
        feld: 'Tagesgeld', spalten: ('Lebensmittel', 'Tagesgeld'), liste: 'Tagesgeld'),
    _Fall('Wahl im Feld unter einer Kategorie von Hand',
        text: 'Bargeld Automat', betrag: -64, k0: _umbuchung, g0: 'Haushaltskonto',
        schritte: [_gegenkontoWahl('Tagesgeld')],
        feld: 'Tagesgeld', spalten: (_umbuchung, 'Tagesgeld'), liste: 'Tagesgeld'),
    _Fall('Wahl im Feld, dann eine Kategorie, unter der sie nicht angeboten wird',
        text: 'Sparuebertrag Juni', betrag: -43, k0: _umbuchung,
        schritte: [_gegenkontoWahl('Haushaltskonto'), _kategorieWahl('Lebensmittel')],
        kategorie: 'Lebensmittel', angebot: ['Tagesgeld'],
        feld: null, spalten: ('Lebensmittel', '–'), liste: null),
    _Fall('Wahl im Feld, eine Kategorie, unter der sie nicht angeboten wird, und zurück',
        text: 'Sparuebertrag Juni', betrag: -44, k0: _umbuchung,
        schritte: [
          _gegenkontoWahl('Haushaltskonto'),
          _kategorieWahl('Lebensmittel'),
          _kategorieWahl(_umbuchung),
        ],
        kategorie: _umbuchung,
        feld: 'Haushaltskonto', spalten: (_umbuchung, 'Haushaltskonto'),
        liste: 'Haushaltskonto'),
  ],
  'Kategorie von Hand gewechselt': [
    _Fall('frische Zeile, Umbuchung von Hand behält den Vorschlag',
        text: 'Haushaltsgeld Maerz', betrag: -82, schritte: [_kategorieWahl(_umbuchung)],
        feld: 'Haushaltskonto', spalten: (_umbuchung, 'Haushaltskonto'),
        liste: 'Haushaltskonto'),
    _Fall('frische Zeile, Vorschlag ohne Sparkonto, dann Lebensmittel',
        text: 'Haushaltsgeld Maerz', betrag: -83, schritte: [_kategorieWahl('Lebensmittel')],
        feld: null, spalten: ('Lebensmittel', '–'), liste: null),
    _Fall('gespeicherte Umbuchung mit Sparkonto, dann Lebensmittel',
        text: 'Bargeld Automat', betrag: -65, k0: _umbuchung, g0: 'Tagesgeld',
        schritte: [_kategorieWahl('Lebensmittel')],
        feld: 'Tagesgeld', spalten: ('Lebensmittel', 'Tagesgeld'), liste: 'Tagesgeld'),
    _Fall('gespeicherte Umbuchung mit geschlossenem Sparkonto, dann Lebensmittel',
        text: 'Bargeld Automat', betrag: -66, k0: _umbuchung, g0: 'Altspar',
        schritte: [_kategorieWahl('Lebensmittel')], angebot: ['Tagesgeld', 'Altspar'],
        feld: 'Altspar', spalten: ('Lebensmittel', 'Altspar'), liste: 'Altspar'),
    _Fall('gespeicherte Umbuchung mit einem Konto, das kein Sparkonto ist, dann Lebensmittel',
        text: 'Bargeld Automat', betrag: -67, k0: _umbuchung, g0: 'Haushaltskonto',
        schritte: [_kategorieWahl('Lebensmittel')], angebot: ['Tagesgeld'],
        feld: null, spalten: ('Lebensmittel', '–'), liste: null),
    _Fall('gespeicherte Ausgabe mit „–“, dann Umbuchung',
        text: 'Sparuebertrag August', betrag: -17, k0: 'Lebensmittel', g0: '–',
        schritte: [_kategorieWahl(_umbuchung)],
        feld: null, spalten: (_umbuchung, '–'), liste: null),
  ],
  // Eine Zeile mit Kategorie von Hand und Ziel „Zahlungen“ führt die Einordnung
  // ohne Gegenkonto. Stellt der Nutzer das Ziel aufs Haushaltsbuch, zeigt das
  // Feld die gespeicherte Wahl oder keines – nicht das Konto, das die
  // Einordnung sonst aus Stichwort oder Gegenseite nähme.
  'Ziel einer Zahlung von Hand gewechselt': [
    _Fall('Ziel „Haushaltsbuch“, Stichwort mit Sparkonto: kein Konto',
        text: 'Sparrate Maerz', betrag: -90, k0: 'Sparen & Vorsorge', z0: 'Zahlungen',
        schritte: [_zielWahl('Haushaltsbuch')],
        feld: null, spalten: ('Sparen & Vorsorge', '–'), liste: null),
    _Fall('Ziel „Automatisch“, Stichwort mit Sparkonto: kein Konto',
        text: 'Sparrate Maerz', betrag: -91, k0: 'Sparen & Vorsorge', z0: 'Zahlungen',
        schritte: [_zielWahl('Automatisch: Haushaltsbuch')],
        feld: null, spalten: ('Sparen & Vorsorge', '–'), liste: null),
    _Fall('Ziel „Haushaltsbuch“, andere Ausgabe von Hand, Stichwort mit Sparkonto: kein Konto',
        text: 'Sparrate Maerz', betrag: -92, k0: 'Lebensmittel', z0: 'Zahlungen',
        schritte: [_zielWahl('Haushaltsbuch')],
        feld: null, spalten: ('Lebensmittel', '–'), liste: null),
    _Fall('Ziel „Haushaltsbuch“, gespeichertes Sparkonto: dieses Konto',
        text: 'Sparrate Maerz', betrag: -93, k0: 'Sparen & Vorsorge', z0: 'Zahlungen',
        g0: 'Altspar', schritte: [_zielWahl('Haushaltsbuch')],
        feld: 'Altspar', spalten: ('Sparen & Vorsorge', 'Altspar'), liste: 'Altspar'),
    _Fall('Ziel „Haushaltsbuch“, gespeichertes „–“: kein Konto',
        text: 'Sparrate Maerz', betrag: -94, k0: 'Sparen & Vorsorge', z0: 'Zahlungen', g0: '–',
        schritte: [_zielWahl('Haushaltsbuch')],
        feld: null, spalten: ('Sparen & Vorsorge', '–'), liste: null),
    _Fall('Ziel „Haushaltsbuch“, danach ein Konto im Feld gewählt',
        text: 'Sparrate Maerz', betrag: -95, k0: 'Sparen & Vorsorge', z0: 'Zahlungen',
        schritte: [_zielWahl('Haushaltsbuch'), _gegenkontoWahl('Tagesgeld')],
        feld: 'Tagesgeld', spalten: ('Sparen & Vorsorge', 'Tagesgeld'), liste: 'Tagesgeld'),
    _Fall('Zeile im Haushaltsbuch, Ziel ausdrücklich „Haushaltsbuch“: Konto der Einordnung',
        text: 'Sparrate Maerz', betrag: -96, k0: 'Sparen & Vorsorge',
        schritte: [_zielWahl('Haushaltsbuch')],
        feld: 'Tagesgeld', spalten: ('Sparen & Vorsorge', null), liste: 'Tagesgeld'),
    // Das Ziel „Zahlungen“ kommt hier nicht aus der Spalte, sondern aus dem
    // Stichwort auf einen Vertrag.
    _Fall('Ziel „Zahlungen“ aus dem Stichwort, Ziel „Haushaltsbuch“: kein Konto',
        text: 'Praemie Juni', betrag: -98, k0: 'Sparen & Vorsorge', vertragswort: 'Praemie',
        schritte: [_zielWahl('Haushaltsbuch')],
        feld: null, spalten: ('Sparen & Vorsorge', '–'), liste: null),
    _Fall('Ziel „Zahlungen“ aus dem Stichwort, gespeichertes Sparkonto: dieses Konto',
        text: 'Praemie Juni', betrag: -99, k0: 'Sparen & Vorsorge', g0: 'Tagesgeld',
        vertragswort: 'Praemie', schritte: [_zielWahl('Haushaltsbuch')],
        feld: 'Tagesgeld', spalten: ('Sparen & Vorsorge', 'Tagesgeld'), liste: 'Tagesgeld'),
  ],
  'zurück auf „Automatisch“': [
    _Fall('Umbuchung mit Konto, Stichwort mit Konto',
        text: 'Sparuebertrag Januar', betrag: -75, k0: _umbuchung, g0: 'Haushaltskonto',
        schritte: [_kategorieWahl('Automatisch: Umbuchung')], kategorie: '',
        feld: null, zurueck: true, spalten: ('', null), liste: 'Tagesgeld'),
    _Fall('Umbuchung mit Konto, ohne Stichwort',
        text: 'Bargeld Automat', betrag: -68, k0: _umbuchung, g0: 'Haushaltskonto',
        schritte: [_kategorieWahl('Automatisch: kein Stichwort passt')],
        feld: null, zurueck: true, spalten: ('', null), liste: null),
    _Fall('Umbuchung mit „–“, Stichwort mit Konto',
        text: 'Sparuebertrag Mai', betrag: -45, k0: _umbuchung, g0: '–',
        schritte: [_kategorieWahl('Automatisch: Umbuchung')],
        feld: null, zurueck: true, spalten: ('', null), liste: 'Tagesgeld'),
    _Fall('Umbuchung mit „–“, ohne Stichwort',
        text: 'Bargeld Automat', betrag: -69, k0: _umbuchung, g0: '–',
        schritte: [_kategorieWahl('Automatisch: kein Stichwort passt')],
        feld: null, zurueck: true, spalten: ('', null), liste: null),
    _Fall('Umbuchung ohne Konto, Stichwort mit Konto',
        text: 'Sparuebertrag Juni', betrag: -46, k0: _umbuchung,
        schritte: [_kategorieWahl('Automatisch: Umbuchung')],
        feld: null, zurueck: true, spalten: ('', null), liste: 'Tagesgeld'),
    _Fall('Umbuchung ohne Konto, ohne Stichwort',
        text: 'Bargeld Automat', betrag: -70, k0: _umbuchung,
        schritte: [_kategorieWahl('Automatisch: kein Stichwort passt')],
        feld: null, zurueck: true, spalten: ('', null), liste: null),
    _Fall('Ausgabe von Hand ohne Konto, Stichwort einer Umbuchung mit Konto',
        text: 'Haushaltsgeld Februar', betrag: -85, k0: 'Lebensmittel',
        schritte: [_kategorieWahl('Automatisch: Umbuchung')],
        feld: null, zurueck: true, spalten: ('', null), liste: 'Haushaltskonto'),
  ],
};

/// Ein Fall von „Als Stichwort merken“ ab zwei Konten: die Zeile wie bei
/// [_Fall] ([k0], [g0], [z0]), auf Wunsch schon erfasst ([erfasst]); die [schritte] und das
/// gemerkte [wort]; was das Feld „Gegenkonto“ vor „Speichern“ zeigt ([feld],
/// [gesperrt]; [ohneFeld]: kein Feld, auch nicht beim nächsten Öffnen); das
/// Stichwort danach ([stichwort]: Kategorie, Ziel, Gegenkonto), die Spalten
/// der Zeile, womit die Liste bucht ([liste]) und was das Feld beim nächsten
/// Öffnen zeigt ([danach]). [gleich] heißt: Feld davor, Stichwort, Liste und
/// Feld danach nennen dasselbe Konto.
class _Merkfall {
  const _Merkfall(
    this.name, {
    required this.text,
    required this.betrag,
    this.konto = 'Giro',
    this.k0 = '',
    this.g0,
    this.z0 = '',
    this.erfasst = false,
    this.schritte = const [],
    required this.wort,
    this.ohneFeld = false,
    this.gesperrt = false,
    required this.feld,
    required this.stichwort,
    required this.spalten,
    required this.liste,
    required this.danach,
    this.gleich = false,
  });

  final String name, text, konto, k0, z0, wort;
  final double betrag;
  final String? g0, feld, liste, danach;
  final bool erfasst, ohneFeld, gesperrt, gleich;
  final List<_Schritt> schritte;
  final (String, String, String?) stichwort;
  final (String, String?) spalten;
}

/// Prüft einen [_Merkfall]: das Feld vor „Speichern“, das angelegte
/// Stichwort und die Spalten der Zeile danach, das Gegenkonto von Einordnung
/// und Übernahme der Liste und das Feld beim nächsten Öffnen.
Future<void> _pruefeMerkfall(WidgetTester tester, _Merkfall f) async {
  var ids = <String, int>{};
  final (db, c) = await _start(tester, vorbereiten: (db) async {
    ids = await _datenGegenkonto(db);
    if (f.erfasst) {
      await _neueBuchung(db, ids[f.konto]!, _tag(2026, 11, 9), 'Bargeld', buchungstypAusgabe,
          'Sonstiges', f.betrag.abs());
    }
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(2026, 11, 9),
          verwendungszweck: f.text,
          betrag: f.betrag,
          kontoId: Value(ids[f.konto]!),
          kategorieManuell: Value(f.k0),
          zielManuell: Value(f.z0),
          gegenkontoManuell: Value(_gegenkontoId(ids, f.g0)),
        ));
  });
  int? id(String? name) => _gegenkontoId(ids, name);
  final grund = f.name;
  final zeileId = await _zeileId(tester, db, f.text);
  await _oeffne(tester, f.text);
  for (final schritt in f.schritte) {
    await schritt(tester);
  }

  // Was das Feld vor „Speichern“ zeigt.
  expect(_imDialog(find.byType(Gegenkontofeld)), f.ohneFeld ? findsNothing : findsOneWidget,
      reason: grund);
  int? gezeigt;
  if (!f.ohneFeld) {
    final feld = _feld(tester);
    expect(feld.angebot.gesperrt, f.gesperrt, reason: grund);
    expect(feld.wert, id(f.feld), reason: grund);
    gezeigt = feld.wert;
  }

  // Das Stichwort und die Spalten der Zeile nach „Speichern“.
  await _merke(tester, f.wort);
  await _speichere(tester);
  expect(find.byType(ImportbuchungDialog), findsNothing, reason: grund);
  final s = await _stichwort(tester, db, f.wort);
  expect(s, isNotNull, reason: grund);
  expect((s!.position, s.kategorie, s.ziel, s.gegenkontoId),
      (1, f.stichwort.$1, f.stichwort.$2, id(f.stichwort.$3)),
      reason: grund);
  final zeile = await _zeile(tester, db, zeileId);
  expect((zeile.kategorieManuell, zeile.gegenkontoManuell), (f.spalten.$1, id(f.spalten.$2)),
      reason: grund);

  // Womit Einordnung und Übernahme der Liste danach buchen.
  final liste = _listengegenkonto(c, zeileId);
  expect(liste, (id(f.liste), id(f.liste)), reason: grund);

  // Was das Feld beim nächsten Öffnen zeigt.
  await _oeffne(tester, f.text);
  expect(_imDialog(find.byType(Gegenkontofeld)), f.ohneFeld ? findsNothing : findsOneWidget,
      reason: grund);
  if (!f.ohneFeld) expect(_feld(tester).wert, id(f.danach), reason: grund);
  if (f.gleich) {
    expect(s.gegenkontoId, gezeigt, reason: grund);
    expect(liste.$1, gezeigt, reason: grund);
    expect(_feld(tester).wert, gezeigt, reason: grund);
  }
  await _tippe(tester, _imDialog(find.text('Abbrechen')));
  expect(tester.takeException(), isNull, reason: grund);
  await beendeApp(tester);
}

const _hb = 'Haushaltsbuch';

/// Die Fälle von „Als Stichwort merken“ nach den vier Zuständen des Felds
/// „Gegenkonto“ und ohne sichtbares Feld.
final _merkfaelle = <String, List<_Merkfall>>{
  'wie gespeichert': [
    _Merkfall('Abbuchung, Umbuchung mit Konto aus dem Stichwort',
        text: 'Sparuebertrag April', betrag: -40, wort: 'April',
        feld: 'Tagesgeld', stichwort: (_umbuchung, _hb, 'Tagesgeld'), spalten: ('', null),
        liste: 'Tagesgeld', danach: 'Tagesgeld', gleich: true),
    _Merkfall('Abbuchung, Sparrate mit Sparkonto aus dem Stichwort',
        text: 'Sparrate Maerz', betrag: -90, wort: 'Maerz',
        feld: 'Tagesgeld', stichwort: ('Sparen & Vorsorge', _hb, 'Tagesgeld'),
        spalten: ('', null), liste: 'Tagesgeld', danach: 'Tagesgeld', gleich: true),
    _Merkfall('Eingang, Umbuchung mit Konto aus dem Stichwort',
        text: 'Sparuebertrag zurueck', betrag: 55, wort: 'zurueck',
        feld: 'Tagesgeld', stichwort: (_umbuchung, _hb, 'Tagesgeld'), spalten: ('', null),
        liste: 'Tagesgeld', danach: 'Tagesgeld', gleich: true),
    _Merkfall('gespeicherte Umbuchung ohne Konto, Konto aus dem Stichwort',
        text: 'Sparuebertrag Juni', betrag: -42, k0: _umbuchung, wort: 'Juni',
        feld: 'Tagesgeld', stichwort: (_umbuchung, _hb, 'Tagesgeld'),
        spalten: (_umbuchung, null), liste: 'Tagesgeld', danach: 'Tagesgeld', gleich: true),
    _Merkfall('gespeichertes Konto ohne Kategorie, das die Einordnung nicht bucht',
        text: 'Sparuebertrag April', betrag: -40, g0: 'Haushaltskonto', wort: 'April',
        feld: 'Tagesgeld', stichwort: (_umbuchung, _hb, 'Tagesgeld'),
        spalten: ('', 'Haushaltskonto'), liste: 'Tagesgeld', danach: 'Tagesgeld', gleich: true),
    _Merkfall('gespeicherte Kategorie, die in keiner Liste steht, mit Sparkonto',
        text: 'Einkauf Markt', betrag: -18, k0: 'Hobby', g0: 'Tagesgeld', wort: 'Markt',
        gesperrt: true, feld: null, stichwort: ('Hobby', _hb, null),
        spalten: ('Hobby', 'Tagesgeld'), liste: null, danach: null, gleich: true),
    _Merkfall('gespeicherte „Kreditraten“ im Haushaltsbuch, Sparkonto aus dem Stichwort',
        text: 'Sparrate Maerz', betrag: -97, k0: buchungskategorieKreditraten, z0: _hb,
        wort: 'Maerz', gesperrt: true, feld: null,
        stichwort: (buchungskategorieKreditraten, _hb, null),
        spalten: (buchungskategorieKreditraten, null), liste: null, danach: null,
        gleich: true),
  ],
  'Feld geändert': [
    _Merkfall('Konto im Feld unter „Automatisch: Umbuchung“',
        text: 'Haushaltsgeld Maerz', betrag: -80, schritte: [_gegenkontoWahl('Tagesgeld')],
        wort: 'Maerz', feld: 'Tagesgeld', stichwort: (_umbuchung, _hb, 'Tagesgeld'),
        spalten: (_umbuchung, 'Tagesgeld'), liste: 'Tagesgeld', danach: 'Tagesgeld',
        gleich: true),
    _Merkfall('„–“ im Feld unter „Automatisch: Umbuchung“',
        text: 'Haushaltsgeld Maerz', betrag: -81, schritte: [_gegenkontoWahl('–')],
        wort: 'Maerz', feld: null, stichwort: (_umbuchung, _hb, null),
        spalten: (_umbuchung, '–'), liste: null, danach: null, gleich: true),
  ],
  'Kategorie von Hand gewechselt': [
    _Merkfall('Umbuchung von Hand behält den Vorschlag',
        text: 'Haushaltsgeld Maerz', betrag: -82, schritte: [_kategorieWahl(_umbuchung)],
        wort: 'Maerz', feld: 'Haushaltskonto', stichwort: (_umbuchung, _hb, 'Haushaltskonto'),
        spalten: (_umbuchung, 'Haushaltskonto'), liste: 'Haushaltskonto',
        danach: 'Haushaltskonto', gleich: true),
    _Merkfall('Lebensmittel, unter der der Vorschlag nicht gilt',
        text: 'Haushaltsgeld Maerz', betrag: -83, schritte: [_kategorieWahl('Lebensmittel')],
        wort: 'Maerz', feld: null, stichwort: ('Lebensmittel', _hb, null),
        spalten: ('Lebensmittel', '–'), liste: null, danach: null, gleich: true),
    _Merkfall('Eingang, Umbuchung von Hand mit „–“: das eigene Konto',
        text: 'Eingang Bargeld', betrag: 70, konto: 'Tagesgeld',
        schritte: [_kategorieWahl(_umbuchung)], wort: 'Bargeld',
        feld: null, stichwort: (_umbuchung, _hb, 'Tagesgeld'), spalten: (_umbuchung, '–'),
        liste: null, danach: null),
    _Merkfall('Eingang, Kategorie ohne Gegenkonto: gesperrtes Feld ohne Konto',
        text: 'Zinsgutschrift', betrag: 12.34, konto: 'Tagesgeld',
        schritte: [_kategorieWahl('Kapitalerträge')], wort: 'Zins', gesperrt: true,
        feld: null, stichwort: ('Kapitalerträge', _hb, null), spalten: ('Kapitalerträge', '–'),
        liste: null, danach: null),
  ],
  'zurück auf „Automatisch“': [
    _Merkfall('Abbuchung: kein Konto',
        text: 'Sparuebertrag Januar', betrag: -75, k0: _umbuchung, g0: 'Haushaltskonto',
        schritte: [_kategorieWahl('Automatisch: Umbuchung')], wort: 'Januar', gesperrt: true,
        feld: null, stichwort: (_umbuchung, _hb, null), spalten: ('', null),
        liste: null, danach: null),
    _Merkfall('Eingang: das eigene Konto',
        text: 'Sparuebertrag Dezember', betrag: 90, konto: 'Tagesgeld', k0: _umbuchung,
        g0: 'Giro', schritte: [_kategorieWahl('Automatisch: Umbuchung')], wort: 'Dezember',
        gesperrt: true, feld: null, stichwort: (_umbuchung, _hb, 'Tagesgeld'),
        spalten: ('', null), liste: null, danach: null),
  ],
  'ohne sichtbares Feld': [
    _Merkfall('Ziel „Zahlungen“: kein Konto',
        text: 'Supermarkt Nord', betrag: -25, schritte: [_zielWahl('Zahlungen')],
        wort: 'Nord', ohneFeld: true, feld: null,
        stichwort: ('Lebensmittel', 'Zahlungen', null), spalten: ('', null),
        liste: null, danach: null),
    _Merkfall('bereits erfasste Zeile: das gespeicherte Konto der Zeile',
        text: 'Bargeld Kasse', betrag: -33, k0: _umbuchung, g0: 'Haushaltskonto',
        erfasst: true, wort: 'Kasse', ohneFeld: true, feld: null,
        stichwort: (_umbuchung, _hb, 'Haushaltskonto'),
        spalten: (_umbuchung, 'Haushaltskonto'), liste: 'Haushaltskonto', danach: null),
  ],
};

/// Was das Feld „Ziel“ des Dialogs gerade ist.
DropdownButton<Importziel?> _zielfeld(WidgetTester tester) => tester
    .widget<DropdownButton<Importziel?>>(_imDialog(find.byType(DropdownButton<Importziel?>)));

/// Giro, Tagesgeld, Haushaltskonto und Altspar mit den Stichwörtern von
/// [_datenGegenkonto], dazu ein Bausparvertrag und die Abbuchung
/// „Sparrate Maerz“, die die App als Sparrate mit dem Tagesgeld bucht – mit
/// dem gespeicherten Ziel [ziel].
Future<void> _datenSparrate(AppDatenbank db, {String ziel = ''}) async {
  final ids = await _datenGegenkonto(db);
  await db.into(db.vertraege).insert(VertraegeCompanion.insert(
      name: 'Bausparvertrag', kategorie: 'Sparen & Vorsorge', betrag: 90, intervall: 'monatlich'));
  await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
        buchungstag: _tag(2026, 11, 9),
        verwendungszweck: 'Sparrate Maerz',
        betrag: -90,
        kontoId: Value(ids['Giro']!),
        zielManuell: Value(ziel),
      ));
}

/// Prüft das gesperrte Feld „Ziel“ an „Sparrate Maerz“: Es zeigt
/// „Haushaltsbuch“ mit dem Hilfetext, das Feld „Gegenkonto“ das Tagesgeld,
/// der Satz darunter das Haushaltsbuch; keine Zuordnung.
void _pruefeZielGesperrt(WidgetTester tester, int tagesgeld) {
  expect(_zielfeld(tester).onChanged, isNull);
  expect(_zielfeld(tester).value, Importziel.haushaltsbuch);
  expect(_imDialog(find.text(zielMitGegenkontoText)), findsOneWidget);
  expect(_imDialog(find.text('Umbuchungen gehen ins Haushaltsbuch')), findsNothing);
  expect(_feld(tester).wert, tagesgeld);
  expect(
      _imDialog(find.text(
          'Wird als Ausgabe unter „Sparen & Vorsorge“ ins Haushaltsbuch übernommen.')),
      findsOneWidget);
  expect(_imDialog(find.text('Zuordnung')), findsNothing);
}

/// Ziel und Gegenkonto, mit denen Einordnung und Liste die Zeile [id] buchen.
(Importziel?, Importziel, (int?, int?)) _listenziel(ProviderContainer c, int id) {
  final b = c.read(kontoimportProvider).requireValue.zeilen.singleWhere((b) => b.zeile.id == id);
  return (
    c.read(einordnungProvider).requireValue[id]?.ziel,
    b.regel.ziel,
    _listengegenkonto(c, id),
  );
}

void main() {
  testWidgets('mögliches Paar: Vorwahl, Statussatz, Wirkung und Buchen beider Zeilen',
      (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Dauerauftrag Sparplan');
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.moeglich);

    expect(_imDialog(find.text('Übertrag')), findsOneWidget);
    expect(_imDialog(find.text(statussatz(lage, z))), findsOneWidget);
    expect(_imDialog(find.widgetWithText(DropdownButtonFormField<Knoten>, 'Passt zu')),
        findsOneWidget);
    expect(_imDialog(find.text(bewegungstext(lage, z.zuteilung!.kandidat!))), findsOneWidget);
    // Die bisherigen Felder stehen nicht da.
    expect(_imDialog(find.text('Als Stichwort merken')), findsNothing);
    expect(_imDialog(find.text('Kategorie')), findsNothing);
    expect(_imDialog(find.text('Speichern')), findsNothing);
    for (final ziel in zieleFuer(lage, alle, id, kandidat: z.zuteilung!.kandidat)) {
      expect(_imDialog(find.text(zieltext[ziel]!)), findsOneWidget);
    }
    final vorwahl = vorwahlZeilendialog(lage, alle, id).ziel;
    expect(_gewaehlt(tester), vorwahl);
    expect(tester.takeException(), isNull);

    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_gewaehlt(tester), Uebertragsziel.umschichten);
    final w = (
      ziel: Uebertragsziel.umschichten,
      kandidat: z.zuteilung!.kandidat,
      gegenkonto: null,
      kategorie: null,
      keinUebertragAn: null,
    );
    expect(_imDialog(find.text(wirkungssatz(lage, wirkungszeile(lage, z, w)!))), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    // Kästchen abhaken: Die Stichwörter bleiben, wie sie sind.
    for (final k in tester.widgetList<Kaestchenzeile>(find.byType(Kaestchenzeile)).toList()) {
      if (k.angehakt) await _tippe(tester, find.text(k.titel));
    }
    final stichworte = (await tester.runAsync(() => db.select(db.stichworte).get()))!;

    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.textContaining('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);
    final offen = await _offen(tester, db);
    expect(offen, isNot(contains('Dauerauftrag Sparplan')));
    expect(offen, isNot(contains('Gutschrift')));
    final neu = (await _buchungen(tester, db)).where((b) => b.datum.month == 11 && b.betrag == 300);
    expect({for (final b in neu) b.kategorie}, {buchungskategorieUmbuchung});
    expect(neu, hasLength(2));
    expect((await tester.runAsync(() => db.select(db.stichworte).get()))!, stichworte);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('mögliches Paar: angehakte Kästchen legen Stichwörter an, das der Abgangsseite '
      'zuerst', (tester) async {
    // Kein Stichwort trifft die beiden Zeilen: Beide Kästchen legen ein
    // Stichwort an erster Stelle an.
    final (db, container) = await _start(tester, vorbereiten: (db) async {
      await _daten(db);
      await (db.delete(db.stichworte)..where((s) => s.stichwort.equals('Sparplan'))).go();
      await db.customStatement('UPDATE stichworte SET position = position - 1');
    });
    final id = await _zeileId(tester, db, 'Dauerauftrag Sparplan');
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    await _ziel(tester, Uebertragsziel.umschichten);
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    final w = (
      ziel: Uebertragsziel.umschichten,
      kandidat: z.zuteilung!.kandidat,
      gegenkonto: null,
      kategorie: null,
      keinUebertragAn: null,
    );
    final angebote = kaestchenZurWahl(lage, alle, z, w);
    expect([for (final k in angebote) k.angebot.art],
        [Kaestchenart.neuesStichwortAbgang, Kaestchenart.neuesStichwortZugang]);
    final zeilen = tester.widgetList<Kaestchenzeile>(find.byType(Kaestchenzeile)).toList();
    expect([for (final k in zeilen) k.titel], [
      'Neues Stichwort „Dauerauftrag Sparplan“: künftig Umbuchung auf „Tagesgeld“',
      'Neues Stichwort „Gutschrift“: künftig Geld von „Girokonto“',
    ]);
    // Unter dem Kästchen steht genau ein Satz.
    expect(find.byType(Divider), findsWidgets);
    // Alle Kästchen anhaken.
    for (final k in zeilen) {
      if (!k.angehakt) await _tippe(tester, find.text(k.titel));
    }
    expect(tester.widgetList<Kaestchenzeile>(find.byType(Kaestchenzeile)).every((k) => k.angehakt),
        isTrue);
    await _uebernimm(tester);
    final nachher = (await tester.runAsync(() => (db.select(db.stichworte)
          ..orderBy([(s) => OrderingTerm.asc(s.position)]))
        .get()))!;
    expect([for (final s in nachher) (s.position, s.stichwort, s.kategorie)], [
      (1, 'Dauerauftrag Sparplan', buchungskategorieUmbuchung),
      (2, 'Gutschrift', buchungskategorieUmbuchung),
      (3, 'Bausparen', 'Sparen & Vorsorge'),
      (4, 'Kiosk', 'Lebensmittel'),
    ]);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('mehrdeutig: „Bitte wählen“, Pflichtwahl des Umsatzes, dann frei', (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Eingang A');
    await _oeffne(tester, 'Eingang A');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.mehrdeutig);
    expect(_imDialog(find.text('Bitte wählen')), findsOneWidget);
    expect(_gewaehlt(tester), isNull);
    expect(_hauptknopf(tester).onPressed, isNull);
    final satz = vorwahlZeilendialog(lage, alle, id).satz;
    expect(satz, Hinweissatz.nichtEindeutig);
    expect(_imDialog(find.text(hinweissatztext(satz!))), findsOneWidget);

    // Ein Ziel ohne Umsatz reicht nicht.
    final ziele = zieleFuer(lage, alle, id);
    expect(ziele, contains(Uebertragsziel.umschichten));
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNull);
    expect(_imDialog(find.text(hinweissatztext(satz))), findsNothing);

    final kandidat = z.zuteilung!.kandidaten.first;
    await _waehle<Knoten>(tester, 'Passt zu', bewegungstext(lage, kandidat));
    expect(_gewaehlt(tester), Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);

    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final offen = await _offen(tester, db);
    expect(offen, isNot(contains('Eingang A')));
    expect(offen.where((t) => t.startsWith('Ueberweisung')), hasLength(1));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gleiches Stichwort: Band statt Statussatz, Sparrate mit Pflicht-Gegenkonto',
      (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Sparplan Sonderzahlung');
    await _oeffne(tester, 'Sparplan Sonderzahlung');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.gleichesStichwort);
    final band = tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband)));
    expect((band.typ, band.text), (StatusTyp.warnung, haltband(lage, z)));
    expect(_imDialog(find.text('Passt zu')), findsNothing);
    expect(_imDialog(find.text(statussatz(lage, z))), findsNothing);
    expect(_gewaehlt(tester), isNull);
    expect(_hauptknopf(tester).onPressed, isNull);

    expect(zieleFuer(lage, alle, id), contains(Uebertragsziel.sparrate));
    await _ziel(tester, Uebertragsziel.sparrate);
    expect(_imDialog(find.text(kontoWaehlenText)), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    expect(_imDialog(find.text(kontoWaehlenText)), findsNothing);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(find.byType(Kaestchenzeile), findsNothing);

    await _uebernimm(tester);
    final b = (await _buchungen(tester, db)).singleWhere((b) => b.betrag == 50);
    final tagesgeld = lage.konten.singleWhere((k) => k.name == 'Tagesgeld').id;
    expect((b.typ, b.kategorie, b.gegenkontoId),
        (buchungstypAusgabe, 'Sparen & Vorsorge', tagesgeld));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('wie früher: Gegenkonto vorbelegt; „Kein Übertrag“ merkt nur die Zeile',
      (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Bausparen Rate November');
    await _oeffne(tester, 'Bausparen Rate November');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.wieFrueher);
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
        haltband(lage, z));
    expect(_gewaehlt(tester), isNull);

    await _ziel(tester, Uebertragsziel.geldAuf);
    // Das Konto der früheren Umbuchung steht schon da.
    expect(_imDialog(find.text('Tagesgeld')), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNotNull);

    await _ziel(tester, Uebertragsziel.keinUebertrag);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    final zeile = (await tester.runAsync(
        () => (db.select(db.importzeilen)..where((x) => x.id.equals(id))).getSingle()))!;
    expect(zeile.gegenkontoManuell, gegenkontoKeines);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gleicher Umsatz: Frage, nichts vorgewählt, „Ja“ hängt den Eintrag um',
      (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Kiosk am Markt');
    await _oeffne(tester, 'Kiosk am Markt');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.gleicherUmsatz);
    final zeile = lage.zeilen.singleWhere((x) => x.id == id);
    final eintrag = z.gleicherUmsatz.single;
    expect(_imDialog(find.text(gleicherUmsatzFrage(lage, z))), findsOneWidget);
    expect(_imDialog(find.text(umhaengenText(lage, eintrag, zeile.kontoId))), findsOneWidget);
    expect(_imDialog(find.text(umhaengenDatum(lage, eintrag, zeile.datum))), findsOneWidget);
    expect(_imDialog(find.text(anderesUmsatzText)), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);

    await _tippe(tester, _imDialog(find.text(umhaengenText(lage, eintrag, zeile.kontoId))));
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    final b = (await _buchungen(tester, db)).singleWhere((b) => b.id == eintrag.id);
    expect((b.kontoId, b.datum), (zeile.kontoId, zeile.datum));
    expect(await _offen(tester, db), isNot(contains('Kiosk am Markt')));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gleicher Umsatz: „Nein“ bucht mit der Einordnung', (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Kiosk am Markt');
    await _oeffne(tester, 'Kiosk am Markt');
    final z = _stand(container).alle[id]!;
    final vorher = await _buchungen(tester, db);
    await _tippe(tester, _imDialog(find.text(anderesUmsatzText)));
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.textContaining('1 Buchung ins Haushaltsbuch übernommen.'), findsOneWidget);
    final neu = (await _buchungen(tester, db)).where((b) => !vorher.contains(b)).single;
    expect((neu.typ, neu.kategorie, neu.betrag, neu.gegenkontoId),
        (z.typ, z.kategorie, 77.0, z.gegenkontoId));
    // Der Eintrag auf dem Tagesgeld bleibt, wo er ist.
    expect((await _buchungen(tester, db)).where((b) => vorher.contains(b)),
        hasLength(vorher.length));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Tastatur: Enter bucht nicht, Escape schließt, ein Doppelklick bucht einmal',
      (tester) async {
    final (db, _) = await _start(tester);
    await _oeffne(tester, 'Kiosk am Markt');
    await _tippe(tester, _imDialog(find.text(anderesUmsatzText)));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(await _offen(tester, db), contains('Kiosk am Markt'));

    final vorher = (await _buchungen(tester, db)).length;
    await _oeffne(tester, 'Kiosk am Markt');
    await _tippe(tester, _imDialog(find.text(anderesUmsatzText)));
    final knopf = _imDialog(find.widgetWithText(FilledButton, 'Übernehmen'));
    await tester.tap(knopf);
    await tester.tap(knopf, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect((await _buchungen(tester, db)).length, vorher + 1);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('geänderte Einordnung setzt die Wahl zurück; verschwundene Zeile sperrt',
      (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Eingang A');
    final b = await _zeileId(tester, db, 'Ueberweisung B');
    final eingangB = await _zeileId(tester, db, 'Eingang B');
    await _oeffne(tester, 'Eingang A');
    await _ziel(tester, Uebertragsziel.keinUebertrag);
    expect(_gewaehlt(tester), Uebertragsziel.keinUebertrag);

    // Ohne die zweite Überweisung und den zweiten Eingang ist das Paar nicht
    // mehr mehrdeutig.
    await _schreibe(tester,
        () => (db.delete(db.importzeilen)..where((z) => z.id.isIn([b, eingangB]))).go());
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.moeglich);
    expect(_gewaehlt(tester), vorwahlZeilendialog(lage, alle, id).ziel);
    expect(_imDialog(find.text(bewegungstext(lage, z.zuteilung!.kandidat!))), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _schreibe(
        tester, () => (db.delete(db.importzeilen)..where((z) => z.id.equals(id))).go());
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);
    await _tippe(tester, _imDialog(find.text('Abbrechen')));
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Schreibfehler: Fehlerzeile, der Dialog bleibt offen, nichts gebucht',
      (tester) async {
    final (db, _) = await _start(tester);
    await _oeffne(tester, 'Kiosk am Markt');
    await _tippe(tester, _imDialog(find.text(anderesUmsatzText)));
    await tester.runAsync(() => db.customStatement(
        "CREATE TRIGGER gesperrt BEFORE INSERT ON buchungen BEGIN SELECT RAISE(ABORT, 'nein'); "
        'END'));
    final vorher = (await _buchungen(tester, db)).length;
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(
        _imDialog(find.textContaining(
            'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht.')),
        findsOneWidget);
    expect((await _buchungen(tester, db)).length, vorher);
    expect(await _offen(tester, db), contains('Kiosk am Markt'));
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('1100 × 700: längster Abschnitt rollt ohne Überlauf', (tester) async {
    final (db, container) = await _start(tester);
    tester.view.physicalSize = const Size(1100, 700);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    final id = await _zeileId(tester, db, 'Ueberweisung A');
    await _oeffne(tester, 'Ueberweisung A');
    await _ziel(tester, Uebertragsziel.umschichten);
    final (:lage, :alle) = _stand(container);
    await _waehle<Knoten>(
        tester, 'Passt zu', bewegungstext(lage, alle[id]!.zuteilung!.kandidaten.last));
    expect(find.byType(Kaestchenzeile), findsWidgets);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Uebertragsabschnitt)).width, lessThanOrEqualTo(608));
    await beendeApp(tester);
  });

  testWidgets('Kein Übertrag an zwei offenen Zeilen merkt nur die geöffnete', (tester) async {
    final (db, _) = await _start(tester);
    final id = await _zeileId(tester, db, 'Dauerauftrag Sparplan');
    final andere = await _zeileId(tester, db, 'Gutschrift');
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    await _ziel(tester, Uebertragsziel.keinUebertrag);
    expect(find.byType(Kaestchenzeile), findsNothing);
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    final zeilen = {
      for (final z in (await tester.runAsync(() => db.select(db.importzeilen).get()))!)
        z.id: z.gegenkontoManuell,
    };
    expect((zeilen[id], zeilen[andere]), (gegenkontoKeines, null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Sparrate am Paar ohne Stichwort: Kategorie der Sparrate ist Pflicht',
      (tester) async {
    final (db, container) = await _start(tester);
    final id = await _zeileId(tester, db, 'Ueberweisung A');
    await _oeffne(tester, 'Ueberweisung A');
    final (:lage, :alle) = _stand(container);
    final kandidat = alle[id]!.zuteilung!.kandidaten.first;
    await _waehle<Knoten>(tester, 'Passt zu', bewegungstext(lage, kandidat));
    expect(zieleFuer(lage, alle, id, kandidat: kandidat), contains(Uebertragsziel.sparrate));
    await _ziel(tester, Uebertragsziel.sparrate);
    expect(_imDialog(find.text('Kategorie der Sparrate')), findsOneWidget);
    expect(_imDialog(find.text(kategorieWaehlenText)), findsOneWidget);
    expect(_imDialog(find.text('Gegenkonto')), findsNothing);
    expect(_hauptknopf(tester).onPressed, isNull);
    await _waehle<String>(tester, 'Kategorie der Sparrate', 'Sparen & Vorsorge');
    expect(_imDialog(find.text(kategorieWaehlenText)), findsNothing);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    // Ein anderer Umsatz behält das Ziel, wenn es dort gilt.
    await _waehle<Knoten>(
        tester, 'Passt zu', bewegungstext(lage, alle[id]!.zuteilung!.kandidaten.last));
    expect(_gewaehlt(tester), Uebertragsziel.sparrate);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein Konto: der Dialog bleibt wie 1.6.0', (tester) async {
    await _start(tester, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      await db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: 1, stichwort: 'Sparplan', kategorie: 'Sparen & Vorsorge'));
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: _tag(2026, 11, 3),
            verwendungszweck: 'Dauerauftrag Sparplan',
            betrag: -300,
          ));
    });
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    expect(_imDialog(find.text('Übertrag')), findsNothing);
    expect(_imDialog(find.text('Als Stichwort merken')), findsOneWidget);
    expect(_imDialog(find.widgetWithText(FilledButton, 'Speichern')), findsOneWidget);
    expect(find.byType(Uebertragsabschnitt), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Eintrag an einem anderen Tag: Band statt Satz und Tabelle, Fußtext bleibt',
      (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Rest Oktober');
    await _oeffne(tester, 'Rest Oktober');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.fensterZwilling, isNotNull);
    final band = tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband)));
    expect((band.typ, band.text), (StatusTyp.info, fensterZwillingBand(lage, z)));
    expect(_imDialog(find.byType(Datentabelle)), findsNothing);
    expect(_imDialog(find.textContaining('Mit diesem Datum und diesem Betrag')), findsNothing);
    expect(_imDialog(find.textContaining('„Speichern“ merkt nur Kategorie')), findsOneWidget);
    expect(_imDialog(find.text('Trotzdem übernehmen')), findsOneWidget);
    expect(_imDialog(find.widgetWithText(FilledButton, 'Speichern')), findsOneWidget);
    expect(find.byType(Uebertragsabschnitt), findsNothing);
    expect(find.byType(Gegenkontofeld), findsNothing);
    await _tippe(tester, _imDialog(find.text('Abbrechen')));

    // Der Eintrag am selben Tag steht wie bisher als Tabelle da.
    await _oeffne(tester, 'Umbuchung Tagesgeld Nov');
    expect(_imDialog(find.byType(Datentabelle)), findsOneWidget);
    expect(_imDialog(find.textContaining('Mit diesem Datum und diesem Betrag')), findsOneWidget);
    expect(_imDialog(find.byType(Hinweisband)), findsNothing);
    expect(_imDialog(find.textContaining('„Speichern“ merkt nur Kategorie')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Trotzdem übernehmen“ bucht mit dem Gegenkonto der Einordnung und merkt das '
      'Stichwort mit dem gespeicherten Konto', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Umbuchung Tagesgeld Nov');
    await _oeffne(tester, 'Umbuchung Tagesgeld Nov');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    final tagesgeld = _konto(lage, 'Tagesgeld');
    expect((z.status, z.typ, z.gegenkontoId),
        (Importstatus.bereitsErfasst, buchungstypUmbuchungAbgang, tagesgeld));
    final vorher = await _buchungen(tester, db);
    await _merke(tester, 'Tagesgeld Nov');
    await _trotzdem(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final nachher = await _buchungen(tester, db);
    final neu = nachher.where((b) => !vorher.contains(b)).single;
    expect((neu.typ, neu.kategorie, neu.betrag, neu.gegenkontoId),
        (buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, 180.0, tagesgeld));
    // Der Eintrag, der die Zeile schon abbildete, bleibt, wie er war.
    expect(nachher.where(vorher.contains), hasLength(vorher.length));
    final s = (await _stichwort(tester, db, 'Tagesgeld Nov'))!;
    expect((s.position, s.kategorie, s.gegenkontoId), (1, buchungskategorieUmbuchung, tagesgeld));
    expect(await _offen(tester, db), isNot(contains('Umbuchung Tagesgeld Nov')));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Trotzdem übernehmen“ mit anderem Typ bucht ohne Gegenkonto', (tester) async {
    final (db, _) = await _start(tester, vorbereiten: _datenFelder);
    await _oeffne(tester, 'Umbuchung Tagesgeld Nov');
    await _waehle<String>(tester, 'Kategorie', 'Sonstiges');
    final vorher = await _buchungen(tester, db);
    await _trotzdem(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final nachher = await _buchungen(tester, db);
    final neu = nachher.where((b) => !vorher.contains(b)).single;
    expect((neu.typ, neu.kategorie, neu.betrag, neu.gegenkontoId),
        (buchungstypAusgabe, 'Sonstiges', 180.0, null));
    expect(nachher.where(vorher.contains), hasLength(vorher.length));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler bei einer bereits erfassten Zeile: „Trotzdem übernehmen“ gesperrt; '
      'wieder geladen frei, bucht mit dem Gegenkonto der Einordnung', (tester) async {
    final eingriff = _Eingriff();
    late _Kontenlesen konten;
    final (db, container) = await _start(tester,
        vorbereiten: _datenFelder,
        eingriff: eingriff,
        konten: (db) => konten = _Kontenlesen(db));
    final id = await _zeileId(tester, db, 'Umbuchung Tagesgeld Nov');
    await _oeffne(tester, 'Umbuchung Tagesgeld Nov');
    final (:lage, :alle) = _stand(container);
    final tagesgeld = _konto(lage, 'Tagesgeld');
    expect((alle[id]!.status, alle[id]!.gegenkontoId), (Importstatus.bereitsErfasst, tagesgeld));
    expect(_nebenaktion(tester).onPressed, isNotNull);
    final vorher = await _buchungen(tester, db);

    // Die Importzeilen können nicht gelesen werden: Lage und Einordnung haben
    // einen Fehler.
    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(container.read(uebertragslageProvider).hasError, isTrue);
    expect(container.read(einordnungProvider).hasError, isTrue);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(_nebenaktion(tester).onPressed, isNull);
    await tester.tap(_imDialog(find.text('Trotzdem übernehmen')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(await _buchungen(tester, db), vorher);

    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(_nebenaktion(tester).onPressed, isNotNull);

    // Die Konten können nicht gelesen werden: Der Dialog zählt sie nicht als
    // ein Konto und bucht nicht ohne Gegenkonto.
    konten.lesefehler = StateError('Datei gesperrt');
    container.invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(container.read(mehrereKontenProvider), isFalse);
    expect(_nebenaktion(tester).onPressed, isNull);

    konten.lesefehler = null;
    container.invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(_nebenaktion(tester).onPressed, isNotNull);
    await _trotzdem(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final nachher = await _buchungen(tester, db);
    final neu = nachher.where((b) => !vorher.contains(b)).single;
    expect((neu.typ, neu.kategorie, neu.betrag, neu.gegenkontoId),
        (buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, 180.0, tagesgeld));
    expect(await _offen(tester, db), isNot(contains('Umbuchung Tagesgeld Nov')));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler bei einer bereits erfassten Zeile mit einem Konto: „Trotzdem '
      'übernehmen“ bleibt frei wie 1.6.0', (tester) async {
    final eingriff = _Eingriff();
    final (db, container) = await _start(tester, eingriff: eingriff, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      await _neuesStichwort(db, 1, 'Baumarkt', 'Sonstiges');
      final giro = (await db.select(db.konten).getSingle()).id;
      await _neueBuchung(db, giro, _tag(2026, 11, 12), 'Baumarkt Holz', buchungstypAusgabe,
          'Sonstiges', 42);
      await _neueZeile(db, giro, _tag(2026, 11, 12), 'Baumarkt Holz', -42);
    });
    await _oeffne(tester, 'Baumarkt Holz');
    expect(container.read(mehrereKontenProvider), isFalse);
    expect(find.byType(Uebertragsabschnitt), findsNothing);
    expect(_nebenaktion(tester).onPressed, isNotNull);

    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(_nebenaktion(tester).onPressed, isNotNull);

    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    final vorher = await _buchungen(tester, db);
    await _trotzdem(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final nachher = await _buchungen(tester, db);
    final neu = nachher.where((b) => !vorher.contains(b)).single;
    expect((neu.typ, neu.kategorie, neu.betrag, neu.gegenkontoId),
        (buchungstypAusgabe, 'Sonstiges', 42.0, null));
    expect(await _offen(tester, db), isNot(contains('Baumarkt Holz')));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Trotzdem übernehmen“: scheitert nur das Stichwort, ist trotzdem gebucht',
      (tester) async {
    final (db, _) = await _start(tester, vorbereiten: _datenFelder);
    await tester.runAsync(() => db.customStatement(
        "CREATE TRIGGER gesperrt BEFORE INSERT ON stichworte BEGIN SELECT RAISE(ABORT, 'nein'); "
        'END'));
    await _oeffne(tester, 'Umbuchung Tagesgeld Nov');
    final vorher = (await _buchungen(tester, db)).length;
    await _merke(tester, 'Tagesgeld Nov');
    await _trotzdem(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect((await _buchungen(tester, db)).length, vorher + 1);
    expect(find.textContaining('das Stichwort „Tagesgeld Nov“ konnte nicht angelegt werden'),
        findsOneWidget);
    expect(await _stichwort(tester, db, 'Tagesgeld Nov'), isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kategorie fehlt am Eingang: Band nach dem Grund, Umbuchung von Hand fragt nach '
      'dem Konto, ein Kästchen', (tester) async {
    final (db, container) =
        await _start(tester, vorbereiten: _datenFelderEingangOhneKategorie);
    final id = await _zeileId(tester, db, 'Sparuebertrag Dezember');
    await _oeffne(tester, 'Sparuebertrag Dezember');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.status, Importstatus.kategorieFehlt);
    final grund = grundband(lage, z);
    expect(grund, isNotNull);
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text, grund);
    expect(_imDialog(find.widgetWithText(FilledButton, 'Speichern')), findsOneWidget);
    expect(_imDialog(find.text('Automatisch: keine')), findsOneWidget);
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_kaestchen(tester), isEmpty);

    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    expect(_feld(tester).angebot.gesperrt, isFalse);
    expect(_feld(tester).wert, isNull);
    expect(_imDialog(find.text(gegenkontoHandwahlText)), findsOneWidget);
    final ohneKonto = kaestchenHandwahlUmbuchung(lage, alle, id);
    expect(_kaestchen(tester), [if (ohneKonto != null) kaestchenTitel(lage, ohneKonto)]);

    final giro = _konto(lage, 'Giro');
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
    expect(_feld(tester).wert, giro);
    expect(_imDialog(find.text(gegenkontoHandwahlText)), findsNothing);
    final mitKonto = kaestchenZugang(lage, alle,
            zu: (art: Knotenart.zeile, id: id),
            gegenkonto: giro,
            anlass: Kaestchenanlass.handwahl) ??
        kaestchenHandwahlUmbuchung(lage, alle, id);
    expect(_kaestchen(tester), [if (mitKonto != null) kaestchenTitel(lage, mitKonto)]);

    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), (buchungskategorieUmbuchung, giro));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zurück auf „Automatisch“ nach Umbuchung mit Konto: Speichern gibt das Gegenkonto '
      'wieder frei', (tester) async {
    final (db, _) = await _start(tester, vorbereiten: _datenFelderEingangOhneKategorie);
    final id = await _zeileId(tester, db, 'Sparuebertrag Dezember');
    await _oeffne(tester, 'Sparuebertrag Dezember');
    expect(_feld(tester).angebot.gesperrt, isTrue);

    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Giro');
    await _waehle<String>(tester, 'Kategorie', 'Automatisch: keine');
    expect(_feld(tester).angebot.gesperrt, isTrue);

    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Automatisch: Umbuchung“ mit freiem Feld: die Wahl eines Kontos stellt die '
      'Kategorie sichtbar auf „Umbuchung“ von Hand; Ziel, Angebot und Kästchen wie nach einer '
      'Wahl von Hand', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Uebertrag vom Giro');
    await _oeffne(tester, 'Uebertrag vom Giro');
    final (:lage, :alle) = _stand(container);
    final haushalt = _konto(lage, 'Haushaltskonto');
    DropdownButton<Importziel?> zielfeld() => tester
        .widget<DropdownButton<Importziel?>>(_imDialog(find.byType(DropdownButton<Importziel?>)));
    List<int> angebot() => [for (final k in _feld(tester).angebot.konten) k.id];
    expect(_imDialog(find.text('Automatisch: Umbuchung')), findsOneWidget);
    expect(_kategorieImFeld(tester), '');
    expect(_feld(tester).angebot.gesperrt, isFalse);
    expect(_feld(tester).wert, _konto(lage, 'Giro'));
    final zielVorher = zielfeld().value;
    final angebotVorher = angebot();
    expect(zielVorher, Importziel.haushaltsbuch);
    expect(angebotVorher, [_konto(lage, 'Giro'), haushalt]);

    await _waehle<int?>(tester, 'Gegenkonto', 'Haushaltskonto');
    expect(_kategorieImFeld(tester), buchungskategorieUmbuchung);
    expect(
        find.descendant(
            of: _imDialog(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie')),
            matching: find.text(buchungskategorieUmbuchung)),
        findsOneWidget);
    expect(zielfeld().value, zielVorher);
    expect(zielfeld().onChanged, isNull);
    expect(angebot(), angebotVorher);
    expect(_feld(tester).wert, haushalt);
    final kaestchen = kaestchenZugang(lage, alle,
            zu: (art: Knotenart.zeile, id: id),
            gegenkonto: haushalt,
            anlass: Kaestchenanlass.handwahl) ??
        kaestchenHandwahlUmbuchung(lage, alle, id);
    expect(_kaestchen(tester), [if (kaestchen != null) kaestchenTitel(lage, kaestchen)]);

    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell),
        (buchungskategorieUmbuchung, haushalt));
    expect(_listengegenkonto(container, id), (haushalt, haushalt));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zurück auf „Automatisch“ verwirft die Wahl im Feld: es zeigt wieder den '
      'Vorschlag, Speichern lässt das Gegenkonto frei', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Uebertrag vom Giro');
    await _oeffne(tester, 'Uebertrag vom Giro');
    final lage = _stand(container).lage;
    final giro = _konto(lage, 'Giro');
    expect(_feld(tester).wert, giro);

    await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
    await _waehle<int?>(tester, 'Gegenkonto', 'Haushaltskonto');
    expect(_feld(tester).wert, _konto(lage, 'Haushaltskonto'));
    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Umbuchung');
    expect(_feld(tester).angebot.gesperrt, isFalse);
    expect(_feld(tester).wert, giro);

    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gespeicherte Umbuchung mit Konto, zurück auf „Automatisch“: das Feld ist gesperrt '
      'mit Hilfetext, Speichern gibt das Gegenkonto frei, die Liste bucht nach dem Stichwort',
      (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenGespeicherteUmbuchung);
    final id = await _zeileId(tester, db, 'Sparuebertrag Januar');
    await _oeffne(tester, 'Sparuebertrag Januar');
    final lage = _stand(container).lage;
    final tagesgeld = _konto(lage, 'Tagesgeld');
    expect(_feld(tester).wert, _konto(lage, 'Haushaltskonto'));

    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Umbuchung');
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_feld(tester).wert, isNull);
    expect(_imDialog(find.text(gegenkontoAutomatischText)), findsOneWidget);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(_listengegenkonto(container, id), (tagesgeld, tagesgeld));

    // Beim nächsten Öffnen zeigt das Feld das Konto, mit dem die Liste bucht.
    await _oeffne(tester, 'Sparuebertrag Januar');
    expect(_feld(tester).wert, tagesgeld);
    expect(_imDialog(find.text(gegenkontoAutomatischText)), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gespeicherte Umbuchung mit „–“, zurück auf „Automatisch“, ohne gemerktes Stichwort: '
      'Speichern gibt das Gegenkonto frei, die Liste bucht nach dem Stichwort', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: (db) async {
      await _datenGespeicherteUmbuchung(db);
      await (db.update(db.importzeilen)
            ..where((z) => z.verwendungszweck.equals('Sparuebertrag Januar')))
          .write(const ImportzeilenCompanion(gegenkontoManuell: Value(gegenkontoKeines)));
    });
    final id = await _zeileId(tester, db, 'Sparuebertrag Januar');
    await _oeffne(tester, 'Sparuebertrag Januar');
    final tagesgeld = _konto(_stand(container).lage, 'Tagesgeld');
    expect(_feld(tester).wert, isNull);

    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Umbuchung');
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_feld(tester).wert, isNull);
    expect(_imDialog(find.text(gegenkontoAutomatischText)), findsOneWidget);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(_listengegenkonto(container, id), (tagesgeld, tagesgeld));

    await _oeffne(tester, 'Sparuebertrag Januar');
    expect(_feld(tester).wert, tagesgeld);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('gespeicherte Umbuchung mit Konto an einer Zeile mit dem Stichwort eines Vertrags, '
      'zurück auf „Automatisch“: ohne Feld schreibt Speichern trotzdem kein Gegenkonto',
      (tester) async {
    final (db, container) = await _start(tester, vorbereiten: (db) async {
      final ids = await _datenGegenkonto(db);
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Vereinsbeitrag',
          kategorie: 'Freizeit & Urlaub',
          betrag: 30,
          intervall: 'monatlich'));
      await _neuesStichwort(db, 5, 'Beitrag', 'Freizeit & Urlaub', vertrag: 'Vereinsbeitrag');
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: _tag(2026, 11, 9),
            verwendungszweck: 'Beitrag Verein',
            betrag: -30,
            kontoId: Value(ids['Giro']!),
            kategorieManuell: const Value(buchungskategorieUmbuchung),
            gegenkontoManuell: Value(ids['Haushaltskonto']),
          ));
    });
    final id = await _zeileId(tester, db, 'Beitrag Verein');
    await _oeffne(tester, 'Beitrag Verein');
    expect(_feld(tester).wert, _konto(_stand(container).lage, 'Haushaltskonto'));

    await _waehle<String>(tester, 'Kategorie', 'Automatisch: Freizeit & Urlaub');
    expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(_listengegenkonto(container, id), (null, null));

    await _oeffne(tester, 'Beitrag Verein');
    expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Als Stichwort merken“: ein gespeichertes Konto, das das Feld unter der Kategorie '
      'nicht zeigt, bekommt auch das Stichwort nicht', (tester) async {
    final (db, _) = await _start(tester, vorbereiten: (db) async {
      final ids = await _datenGegenkonto(db);
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: _tag(2026, 11, 9),
            verwendungszweck: 'Einkauf Markt',
            betrag: -18,
            kontoId: Value(ids['Giro']!),
            kategorieManuell: const Value('Sparen & Vorsorge'),
            gegenkontoManuell: Value(ids['Haushaltskonto']),
          ));
    });
    final id = await _zeileId(tester, db, 'Einkauf Markt');
    await _oeffne(tester, 'Einkauf Markt');
    expect(_feld(tester).angebot.gesperrt, isFalse);
    expect(_feld(tester).wert, isNull);

    await _merke(tester, 'Markt');
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final s = (await _stichwort(tester, db, 'Markt'))!;
    expect((s.kategorie, s.gegenkontoId), ('Sparen & Vorsorge', null));
    // Die Spalte selbst bleibt unberührt.
    final zeile = await _zeile(tester, db, id);
    expect(zeile.gegenkontoManuell, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('„Als Stichwort merken“: ein gespeichertes Konto, das es nicht mehr gibt, bekommt '
      'das Stichwort nicht; ein gezeigtes bekommt es', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: (db) async {
      final ids = await _datenGegenkonto(db);
      for (final (text, konto) in [('Bargeld Automat', 999), ('Bargeld Kasse', ids['Tagesgeld'])]) {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, 9),
              verwendungszweck: text,
              betrag: text == 'Bargeld Automat' ? -50 : -51,
              kontoId: Value(ids['Giro']!),
              kategorieManuell: const Value(buchungskategorieUmbuchung),
              gegenkontoManuell: Value(konto),
            ));
      }
    });
    final tagesgeld = _konto(_stand(container).lage, 'Tagesgeld');

    await _oeffne(tester, 'Bargeld Automat');
    expect(_feld(tester).wert, isNull);
    await _merke(tester, 'Automat');
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final weg = (await _stichwort(tester, db, 'Automat'))!;
    expect((weg.kategorie, weg.gegenkontoId), (buchungskategorieUmbuchung, null));

    await _oeffne(tester, 'Bargeld Kasse');
    expect(_feld(tester).wert, tagesgeld);
    await _merke(tester, 'Kasse');
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final gezeigt = (await _stichwort(tester, db, 'Kasse'))!;
    expect((gezeigt.kategorie, gezeigt.gegenkontoId), (buchungskategorieUmbuchung, tagesgeld));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kategorie fehlt an der Abbuchung: „Automatisch: keine“ bleibt, Sparrate mit '
      'Sparkonto, Stichwort mit Konto', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Wochenmarkt Samstag');
    await _oeffne(tester, 'Wochenmarkt Samstag');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.status, Importstatus.kategorieFehlt);
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text,
        grundband(lage, z));
    expect(_imDialog(find.text('Automatisch: keine')), findsOneWidget);
    expect(_imDialog(find.text('Zum Übernehmen fehlt noch die Kategorie.')), findsOneWidget);
    await _merke(tester, 'Samstag');
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(_imDialog(find.text('Erst eine Kategorie wählen')), findsOneWidget);

    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    expect(_imDialog(find.text('Wird als Ausgabe unter „Lebensmittel“ ins Haushaltsbuch '
        'übernommen.')), findsOneWidget);
    // Der automatische Eintrag nennt weiter, was ohne Wahl gälte.
    await _tippe(
        tester, _imDialog(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie')));
    expect(find.text('Automatisch: keine'), findsWidgets);
    await _tippe(tester, find.text('Lebensmittel').last);

    final tagesgeld = _konto(lage, 'Tagesgeld');
    expect(_feld(tester).angebot.gesperrt, isFalse);
    expect([for (final k in _feld(tester).angebot.konten) k.id], [tagesgeld]);
    expect(_kaestchen(tester), isEmpty);
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    final sparrate = kaestchenSparrateHandwahl(lage, alle, id,
        kategorie: 'Lebensmittel', gegenkonto: tagesgeld);
    expect(_kaestchen(tester), [if (sparrate != null) kaestchenTitel(lage, sparrate)]);

    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('Lebensmittel', tagesgeld));
    final s = (await _stichwort(tester, db, 'Samstag'))!;
    expect((s.position, s.kategorie, s.gegenkontoId), (1, 'Lebensmittel', tagesgeld));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kategorie fehlt nur wegen des Kontos: Zusatzsatz; Einnahme sperrt das Gegenkonto',
      (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Zinsgutschrift');
    await _oeffne(tester, 'Zinsgutschrift');
    final (:lage, :alle) = _stand(container);
    final grund = grundband(lage, alle[id]!);
    expect(grund, isNotNull);
    expect(tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband))).text, grund);

    await _waehle<String>(tester, 'Kategorie', 'Kapitalerträge');
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_feld(tester).wert, isNull);
    final nie = kaestchenNieUebertrag(lage, alle, id,
        kategorie: 'Kapitalerträge', nachKeinUebertrag: false);
    expect(_kaestchen(tester), [if (nie != null) kaestchenTitel(lage, nie)]);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('Kapitalerträge', gegenkontoKeines));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Eingang mit gebuchter Gegenseite: Umbuchung automatisch, Konto vorbelegt, '
      'Stichwort mit Umbuchung', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Uebertrag vom Giro');
    await _oeffne(tester, 'Uebertrag vom Giro');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect((z.typ, z.kategorie), (buchungstypUmbuchungZugang, buchungskategorieUmbuchung));
    expect(_imDialog(find.text('Automatisch: Umbuchung')), findsOneWidget);
    // Eine Umbuchung geht ins Haushaltsbuch; das Ziel steht fest.
    expect(_imDialog(find.text('Haushaltsbuch')), findsOneWidget);
    expect(_imDialog(find.text('Umbuchungen gehen ins Haushaltsbuch')), findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<Importziel?>>(
                _imDialog(find.byType(DropdownButton<Importziel?>)))
            .onChanged,
        isNull);
    expect(_imDialog(find.text('Zuordnung')), findsNothing);
    final regel = Importregel(
      status: z.status,
      typ: z.typ,
      kategorie: z.kategorie,
      ziel: z.ziel,
      grund: z.grund,
      vertragspartner: z.vertragspartner,
    );
    final umsatz = Umsatz(buchungstag: _tag(2026, 11, 9), text: 'Uebertrag vom Giro', betrag: 610);
    expect(_imDialog(find.text(vorschausatz(regel: regel, umsatz: umsatz, zuordnung: null))),
        findsOneWidget);
    expect(_feld(tester).wert, _konto(lage, 'Giro'));
    expect(_kaestchen(tester), isEmpty);

    await _merke(tester, 'Giro');
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    // Das Stichwort bekommt das Konto, das das Feld zeigte.
    final s = (await _stichwort(tester, db, 'Giro'))!;
    expect((s.position, s.kategorie, s.gegenkontoId),
        (1, buchungskategorieUmbuchung, _konto(lage, 'Giro')));
    expect(_listengegenkonto(container, id), (_konto(lage, 'Giro'), _konto(lage, 'Giro')));
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Speichern ab zwei Konten: Schreibfehler hält den Dialog offen, nichts gemerkt',
      (tester) async {
    final (db, _) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Zinsgutschrift');
    await _oeffne(tester, 'Zinsgutschrift');
    await _waehle<String>(tester, 'Kategorie', 'Kapitalerträge');
    await _merke(tester, 'Zins');
    await tester.runAsync(() => db.customStatement(
        "CREATE TRIGGER gesperrt BEFORE INSERT ON stichworte BEGIN SELECT RAISE(ABORT, 'nein'); "
        'END'));
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(
        _imDialog(
            find.textContaining('Die Angaben zur Buchung konnten nicht gespeichert werden.')),
        findsOneWidget);
    // Alles oder nichts: auch die Wahl an der Zeile ist nicht gespeichert.
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('', null));
    expect(await _stichwort(tester, db, 'Zins'), isNull);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Speichern an einer inzwischen übernommenen Zeile meldet es und schließt',
      (tester) async {
    final (db, _) = await _start(tester, vorbereiten: _datenFelder);
    final id = await _zeileId(tester, db, 'Zinsgutschrift');
    await _oeffne(tester, 'Zinsgutschrift');
    await _waehle<String>(tester, 'Kategorie', 'Kapitalerträge');
    // Die Zeile verschwindet, ohne dass der Dialog es schon sieht.
    await tester.runAsync(() => db.customStatement('DELETE FROM importzeilen WHERE id = $id'));
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.text(importzeileFehltText), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein Konto: „Speichern“ merkt Wahl und Stichwort wie 1.6.0', (tester) async {
    final (db, _) = await _start(tester, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: _tag(2026, 11, 3),
            verwendungszweck: 'Wochenmarkt Samstag',
            betrag: -35.5,
          ));
    });
    final id = await _zeileId(tester, db, 'Wochenmarkt Samstag');
    await _oeffne(tester, 'Wochenmarkt Samstag');
    expect(find.byType(Gegenkontofeld), findsNothing);
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    expect(find.byType(Kaestchenzeile), findsNothing);
    await _merke(tester, 'Wochenmarkt');
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('Lebensmittel', null));
    final s = (await _stichwort(tester, db, 'Wochenmarkt'))!;
    expect((s.position, s.kategorie, s.gegenkontoId), (1, 'Lebensmittel', null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  for (final (knopf, text) in [
    ('Übernehmen', 'Dauerauftrag Sparplan'),
    ('Nein, anderer Umsatz', 'Kiosk am Markt'),
    ('Umhängen', 'Kiosk am Markt'),
  ]) {
    testWidgets('Zeile während des offenen Dialogs entfernt: „$knopf“ meldet es und schließt',
        (tester) async {
      final eingriff = _Eingriff();
      final (db, _) = await _start(tester, eingriff: eingriff);
      final id = await _zeileId(tester, db, text);
      await _oeffne(tester, text);
      switch (knopf) {
        case 'Übernehmen':
          await _ziel(tester, Uebertragsziel.umschichten);
        case 'Umhängen':
          await _tippe(tester, _imDialog(find.byType(RadioListTile<int>)).first);
        default:
          await _tippe(tester, _imDialog(find.text(anderesUmsatzText)));
      }
      final buchungen = await _buchungen(tester, db);
      final stichworte = (await tester.runAsync(() => db.select(db.stichworte).get()))!;
      eingriff.zeileWeg = id;
      await _uebernimm(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      expect(find.text(importzeileFehltText), findsOneWidget);
      expect(await _buchungen(tester, db), buchungen);
      expect((await tester.runAsync(() => db.select(db.stichworte).get()))!, stichworte);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  for (final (fall, fehler, satz) in [
    (
      'Vertrag fehlt',
      const ZahlungszielFehlt(kredit: false, name: 'Sparplan'),
      'Den Vertrag „Sparplan“ gibt es nicht mehr.',
    ),
    (
      'Umsatz fehlt',
      const BewegungFehlt((art: Knotenart.buchung, id: 1)),
      'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. (Ein Umsatz auf '
          'dem anderen Konto ist inzwischen geändert oder gelöscht.)',
    ),
    (
      'anderer Fehler',
      StateError('Datenträger voll'),
      'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. (Bad state: '
          'Datenträger voll)',
    ),
  ]) {
    testWidgets('Fehler beim Schreiben, $fall: Satz in der Fehlerzeile, Dialog offen, nichts '
        'geschrieben', (tester) async {
      final eingriff = _Eingriff();
      final (db, _) = await _start(tester, eingriff: eingriff);
      await _oeffne(tester, 'Dauerauftrag Sparplan');
      await _ziel(tester, Uebertragsziel.umschichten);
      final buchungen = await _buchungen(tester, db);
      final offen = await _offen(tester, db);
      final stichworte = (await tester.runAsync(() => db.select(db.stichworte).get()))!;
      eingriff.fehler = fehler;
      await _uebernimm(tester);
      expect(find.byType(ImportbuchungDialog), findsOneWidget);
      expect(_imDialog(find.text(satz)), findsOneWidget);
      expect(await _buchungen(tester, db), buchungen);
      expect(await _offen(tester, db), offen);
      expect((await tester.runAsync(() => db.select(db.stichworte).get()))!, stichworte);
      expect(_hauptknopf(tester).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  for (final (fall, text) in [
    ('am Paar', 'Dauerauftrag Sparplan'),
    ('bei gleichem Umsatz', 'Kiosk am Markt'),
  ]) {
    testWidgets('während des Schreibens ist der Abschnitt $fall gesperrt', (tester) async {
      final eingriff = _Eingriff()..halt = Completer<void>();
      final (db, _) = await _start(tester, eingriff: eingriff);
      await _oeffne(tester, text);
      if (text == 'Kiosk am Markt') {
        await _tippe(tester, _imDialog(find.text(anderesUmsatzText)));
      } else {
        await _ziel(tester, Uebertragsziel.umschichten);
        expect(_imDialog(find.byType(Kaestchenzeile)), findsWidgets);
      }
      await tester.tap(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));
      await tester.pump();
      expect(find.byType(ImportbuchungDialog), findsOneWidget);
      for (final r in [
        ...tester.widgetList<RadioListTile<Uebertragsziel>>(
            _imDialog(find.byType(RadioListTile<Uebertragsziel>))),
        ...tester.widgetList<RadioListTile<int>>(_imDialog(find.byType(RadioListTile<int>))),
      ]) {
        expect(r.enabled, isFalse);
      }
      for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)))) {
        expect(k.onChanged, isNull);
      }
      for (final f in tester.widgetList<DropdownButton<Knoten>>(
          _imDialog(find.byType(DropdownButton<Knoten>)))) {
        expect(f.onChanged, isNull);
      }
      eingriff.halt!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ImportbuchungDialog), findsNothing);
      expect(await _offen(tester, db), isNot(contains(text)));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  testWidgets('Escape gleich nach „Übernehmen“ am Paar schließt nur „Importierte Buchung“, '
      'nicht die Seite dahinter', (tester) async {
    final eingriff = _Eingriff()..halt = Completer<void>();
    final (db, _) = await _start(tester, eingriff: eingriff);
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    await _ziel(tester, Uebertragsziel.umschichten);
    final vorher = (await _buchungen(tester, db)).length;
    final offen = (await _offen(tester, db)).length;
    final knopf = _imDialog(find.widgetWithText(FilledButton, 'Übernehmen'));
    await tester.ensureVisible(knopf);
    await tester.pumpAndSettle();
    // Ohne ein Bild dazwischen ist der Dialog noch nicht gesperrt.
    await tester.tap(knopf);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // Der Dialog blendet noch aus, wenn das Schreiben endet.
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(
        ModalRoute.of(tester.element(find.byType(ImportbuchungDialog)))!.isActive, isFalse);

    eingriff.halt!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.byType(Seitenleiste), findsOneWidget);
    // Beide Seiten des Übertrags sind gebucht und aus der Importliste weg.
    expect((await _buchungen(tester, db)).length, vorher + 2);
    expect((await _offen(tester, db)).length, offen - 2);
    await beendeApp(tester);
  });

  testWidgets('Lage mit Fehler: Übernehmen gesperrt, wieder geladen frei', (tester) async {
    final eingriff = _Eingriff();
    final (_, container) = await _start(tester, eingriff: eingriff);
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(container.read(uebertragslageProvider).hasError, isTrue);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);
    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(find.byType(Uebertragsabschnitt), findsOneWidget);
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Einordnung mit Fehler: Speichern mit den Feldern gesperrt, wieder geladen frei',
      (tester) async {
    final eingriff = _Eingriff();
    final (_, container) =
        await _start(tester, vorbereiten: _datenFelder, eingriff: eingriff);
    await _oeffne(tester, 'Zinsgutschrift');
    expect(find.byType(Uebertragsabschnitt), findsNothing);
    await _waehle<String>(tester, 'Kategorie', 'Kapitalerträge');
    expect(_hauptknopf(tester).onPressed, isNotNull);
    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(container.read(einordnungProvider).hasError, isTrue);
    // Ohne Einordnung speicherte der Dialog sonst wie mit einem Konto.
    expect(_hauptknopf(tester).onPressed, isNull);
    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Umschichten an einer gebuchten Ausgabe im Zeilendialog: umgestellt, keine '
      'Sicherung angelegt', (tester) async {
    final lauf = _Zaehler();
    final (db, container) = await _start(tester, lauf: lauf, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      final giro = (await db.select(db.konten).getSingle()).id;
      await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
        name: const Value('Giro'),
        anfangsstand: const Value(2000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
      ));
      final visa = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Visa',
            art: kontoartKreditkarte,
            anfangsstand: const Value(0),
            anfangsstandAm: Value(_tag(2026, 1, 1)),
            position: const Value(2),
          ));
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: _tag(2026, 11, 2),
            beschreibung: 'VISA Abrechnung November',
            kategorie: 'Freizeit & Urlaub',
            typ: buchungstypAusgabe,
            betrag: 540,
            kontoId: Value(giro),
          ));
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: _tag(2026, 11, 3),
            verwendungszweck: 'Ausgleich Kartenkonto',
            betrag: 540,
            kontoId: Value(visa),
          ));
    });
    final id = await _zeileId(tester, db, 'Ausgleich Kartenkonto');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    expect(z.halt, Halt.moeglich);
    final kandidat = z.zuteilung!.kandidat!;
    expect(kandidat.art, Knotenart.buchung);
    await _oeffne(tester, 'Ausgleich Kartenkonto');
    await _ziel(tester, Uebertragsziel.umschichten);
    final w = (
      ziel: Uebertragsziel.umschichten,
      kandidat: kandidat,
      gegenkonto: null,
      kategorie: null,
      keinUebertragAn: null,
    );
    expect(_imDialog(find.text(wirkungssatz(lage, wirkungszeile(lage, z, w)!))), findsOneWidget);
    for (final k in tester.widgetList<Kaestchenzeile>(find.byType(Kaestchenzeile)).toList()) {
      if (k.angehakt) await _tippe(tester, find.text(k.titel));
    }
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final umgestellt = (await _buchungen(tester, db)).singleWhere((b) => b.id == kandidat.id);
    expect(
      (umgestellt.typ, umgestellt.kategorie, umgestellt.gegenkontoId),
      (buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, _konto(lage, 'Visa')),
    );
    expect(await _offen(tester, db), isEmpty);
    expect(lauf.sicherungen, 0);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler bei offenem Abschnitt: Wahl und Wirkungssatz bleiben stehen, alles '
      'gesperrt; wieder geladen frei ohne neue Wahl', (tester) async {
    final eingriff = _Eingriff();
    final (db, container) = await _start(tester, eingriff: eingriff);
    final id = await _zeileId(tester, db, 'Dauerauftrag Sparplan');
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    await _ziel(tester, Uebertragsziel.umschichten);
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    final satz = _wirkungssatzZu(lage, z, _wahlBeimKlick(lage, z, Uebertragsziel.umschichten));
    final kaestchen = _kaestchen(tester);
    expect(kaestchen, isNotEmpty);
    expect(_hauptknopf(tester).onPressed, isNotNull);

    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(container.read(uebertragslageProvider).hasError, isTrue);
    expect(container.read(einordnungProvider).hasError, isTrue);
    expect(find.byType(Uebertragsabschnitt), findsOneWidget);
    expect(_imDialog(find.text('Übertrag')), findsOneWidget);
    expect(_imDialog(find.text(statussatz(lage, z))), findsOneWidget);
    expect(_gewaehlt(tester), Uebertragsziel.umschichten);
    expect(_imDialog(find.text(satz)), findsOneWidget);
    expect(_kaestchen(tester), kaestchen);
    expect(_hauptknopf(tester).onPressed, isNull);
    for (final r in tester.widgetList<RadioListTile<Uebertragsziel>>(
        _imDialog(find.byType(RadioListTile<Uebertragsziel>)))) {
      expect(r.enabled, isFalse);
    }
    for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)))) {
      expect(k.onChanged, isNull);
    }
    for (final f in tester
        .widgetList<DropdownButton<Knoten>>(_imDialog(find.byType(DropdownButton<Knoten>)))) {
      expect(f.onChanged, isNull);
    }
    // Ein Klick auf den gesperrten Knopf schreibt nichts.
    final buchungen = await _buchungen(tester, db);
    await tester.tap(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(await _buchungen(tester, db), buchungen);

    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(_gewaehlt(tester), Uebertragsziel.umschichten);
    expect(_imDialog(find.text(satz)), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(await _offen(tester, db), isNot(contains('Dauerauftrag Sparplan')));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler bei offenen Feldern: Feld „Gegenkonto“ und Kästchen bleiben stehen, '
      'Speichern gesperrt; wieder geladen frei', (tester) async {
    final eingriff = _Eingriff();
    final (db, container) =
        await _start(tester, vorbereiten: _datenFelder, eingriff: eingriff);
    final id = await _zeileId(tester, db, 'Wochenmarkt Samstag');
    await _oeffne(tester, 'Wochenmarkt Samstag');
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    final tagesgeld = _konto(_stand(container).lage, 'Tagesgeld');
    expect(_feld(tester).wert, tagesgeld);
    final kaestchen = _kaestchen(tester);
    expect(kaestchen, isNotEmpty);
    expect(_hauptknopf(tester).onPressed, isNotNull);

    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(container.read(einordnungProvider).hasError, isTrue);
    expect(find.byType(Uebertragsabschnitt), findsNothing);
    expect(_imDialog(find.byType(Gegenkontofeld)), findsOneWidget);
    expect(_imDialog(find.text('Gegenkonto')), findsOneWidget);
    expect(_feld(tester).wert, tagesgeld);
    expect(_kaestchen(tester), kaestchen);
    expect(_hauptknopf(tester).onPressed, isNull);

    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(_feld(tester).wert, tagesgeld);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('Lebensmittel', tagesgeld));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler mit einem Konto: der Dialog bleibt wie 1.6.0, Speichern frei',
      (tester) async {
    final eingriff = _Eingriff();
    final (db, container) = await _start(tester, eingriff: eingriff, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: _tag(2026, 11, 3),
            verwendungszweck: 'Wochenmarkt Samstag',
            betrag: -35.5,
          ));
    });
    final id = await _zeileId(tester, db, 'Wochenmarkt Samstag');
    await _oeffne(tester, 'Wochenmarkt Samstag');
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    expect(_hauptknopf(tester).onPressed, isNotNull);
    eingriff.lesefehler = StateError('Datei gesperrt');
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(find.byType(Uebertragsabschnitt), findsNothing);
    expect(find.byType(Gegenkontofeld), findsNothing);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    eingriff.lesefehler = null;
    container.invalidate(importzeilenProvider);
    await tester.pumpAndSettle();
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect((await _zeile(tester, db, id)).kategorieManuell, 'Lebensmittel');
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler der Konten bei offenem Abschnitt: der Abschnitt bleibt stehen, '
      'Übernehmen gesperrt; wieder geladen frei', (tester) async {
    late _Kontenlesen konten;
    final (db, container) =
        await _start(tester, konten: (db) => konten = _Kontenlesen(db));
    await _oeffne(tester, 'Dauerauftrag Sparplan');
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);

    konten.lesefehler = StateError('Datei gesperrt');
    container.invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(container.read(kontenProvider).hasError, isTrue);
    // Die Konten zählen jetzt nicht – der Dialog bleibt trotzdem bei zwei.
    expect(container.read(mehrereKontenProvider), isFalse);
    expect(find.byType(Uebertragsabschnitt), findsOneWidget);
    expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
    expect(_gewaehlt(tester), Uebertragsziel.umschichten);
    expect(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);
    for (final r in tester.widgetList<RadioListTile<Uebertragsziel>>(
        _imDialog(find.byType(RadioListTile<Uebertragsziel>)))) {
      expect(r.enabled, isFalse);
    }
    final buchungen = await _buchungen(tester, db);
    await tester.tap(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(await _buchungen(tester, db), buchungen);

    konten.lesefehler = null;
    container.invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(_gewaehlt(tester), Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await _uebernimm(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(await _offen(tester, db), isNot(contains('Dauerauftrag Sparplan')));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Lesefehler der Konten bei offenen Feldern: Feld „Gegenkonto“ bleibt stehen, '
      'Speichern gesperrt; wieder geladen speichert es mit dem Gegenkonto', (tester) async {
    late _Kontenlesen konten;
    final (db, container) = await _start(tester,
        vorbereiten: _datenFelder, konten: (db) => konten = _Kontenlesen(db));
    final id = await _zeileId(tester, db, 'Wochenmarkt Samstag');
    await _oeffne(tester, 'Wochenmarkt Samstag');
    await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    final tagesgeld = _konto(_stand(container).lage, 'Tagesgeld');
    expect(_hauptknopf(tester).onPressed, isNotNull);

    konten.lesefehler = StateError('Datei gesperrt');
    container.invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(container.read(kontenProvider).hasError, isTrue);
    expect(_imDialog(find.byType(Gegenkontofeld)), findsOneWidget);
    expect(_feld(tester).wert, tagesgeld);
    expect(_hauptknopf(tester).onPressed, isNull);

    konten.lesefehler = null;
    container.invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(_feld(tester).wert, tagesgeld);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    final zeile = await _zeile(tester, db, id);
    expect((zeile.kategorieManuell, zeile.gegenkontoManuell), ('Lebensmittel', tagesgeld));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  for (final (fall, text, erwartet) in [
    ('ein anderer Umsatz passt genauso', 'Eingang Haushalt', Hinweissatz.nichtEindeutig),
    ('nicht sicher', 'Gutschrift Haushalt', Hinweissatz.unsicher),
    ('nur der Betrag passt', 'PayPal Gutschrift', Hinweissatz.nurBetragPasst),
    ('einzelner gleicher Betrag', 'Gutschrift Sparplan', Hinweissatz.einzelnerGleicherBetrag),
  ]) {
    testWidgets('ohne Vorwahl, $fall: Satz, nichts gewählt, Knopf gesperrt; nach der Wahl die '
        'Wirkungszeile statt des Satzes', (tester) async {
      final (db, container) = await _start(tester, vorbereiten: _datenOhneVorwahl);
      final id = await _zeileId(tester, db, text);
      await _oeffne(tester, text);
      final (:lage, :alle) = _stand(container);
      final z = alle[id]!;
      expect(vorwahlZeilendialog(lage, alle, id).satz, erwartet);
      final hinweis = hinweissatztext(erwartet);
      expect(_imDialog(find.text(hinweis)), findsOneWidget);
      // Die anderen Sätze stehen nicht da.
      for (final s in Hinweissatz.values) {
        if (s != erwartet) expect(_imDialog(find.text(hinweissatztext(s))), findsNothing);
      }
      expect(_gewaehlt(tester), isNull);
      expect(_hauptknopf(tester).onPressed, isNull);

      Knoten? kandidat;
      if (erwartet == Hinweissatz.nichtEindeutig) {
        expect(z.halt, Halt.mehrdeutig);
        kandidat = z.zuteilung!.kandidaten.first;
        await _waehle<Knoten>(tester, 'Passt zu', bewegungstext(lage, kandidat));
      } else {
        expect(z.halt, Halt.moeglich);
      }
      final ziel = erwartet == Hinweissatz.einzelnerGleicherBetrag
          ? Uebertragsziel.sparrate
          : Uebertragsziel.umschichten;
      await _ziel(tester, ziel);
      final satz = _wirkungssatzZu(lage, z, _wahlBeimKlick(lage, z, ziel, kandidat: kandidat));
      expect(_imDialog(find.text(satz)), findsOneWidget);
      expect(_imDialog(find.text(hinweis)), findsNothing);
      expect(_hauptknopf(tester).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  testWidgets('Wirkungszeilen wörtlich an gebuchten Gegenseiten: Ausgabe mit Klammer, Einnahme '
      'und Erstattung auf der Zugangsseite, gebuchte Umbuchungen ohne Klammer', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenWirkung);
    Future<String> wirkung(String text) =>
        _wirkungImDialog(tester, db, container, text, Uebertragsziel.umschichten);

    expect(
        await wirkung('Ausgleich Kartenkonto'),
        'Danach zählt „VISA Abrechnung November“ nicht mehr als Ausgabe (Freizeit & Urlaub im '
        'November 2026 −540,00 €). Kontostände bleiben.');
    expect(
        await wirkung('Uebertrag Tagesgeld'),
        'Danach zählt „Uebertrag Tagesgeld“ nicht mehr als Ausgabe. Kontostände bleiben. '
        '„Bonus“ auf „Tagesgeld“ zählt nicht mehr als Einnahme (Kapitalerträge im November '
        '2026 −150,00 €).');
    expect(
        await wirkung('Kartenausgleich Haendler'),
        'Danach zählt „Kartenausgleich Haendler“ nicht mehr als Ausgabe. Kontostände bleiben. '
        '„Gutschrift Haendler“ auf „Visa“ mindert die Ausgaben nicht mehr (Freizeit & Urlaub im '
        'November 2026 +60,00 €).');
    // Eine gebuchte Umbuchung als Abgangsseite: keine Klammer.
    expect(await wirkung('Eingang Monatsuebertrag'),
        'Danach zählt „Monatsuebertrag“ nicht mehr als Ausgabe. Kontostände bleiben.');
    // Eine gebuchte Umbuchung (Zugang) auf der Zugangsseite einer offenen
    // Abbuchung: keine Klammer, kein Satz zum Eingang.
    expect(await wirkung('Uebertrag Ruecklage'),
        'Danach zählt „Uebertrag Ruecklage“ nicht mehr als Ausgabe. Kontostände bleiben.');
    await beendeApp(tester);
  });

  testWidgets('Wirkungszeilen an einer Zahlung und ohne andere Seite: Zahlung wird Umbuchung und '
      'Sparrate mit Vertrag wörtlich mit dem Konto des Eingangs, Geld von wörtlich',
      (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenWirkung);
    // Die Zahlung ist nur von der Zugangsseite aus zu öffnen; der Satz nennt
    // das Konto, auf dem der Eingang steht, nicht das der Zahlung.
    expect(
        await _wirkungImDialog(
            tester, db, container, 'Eingang Bausparen', Uebertragsziel.umschichten),
        'Die Zahlung an „Bausparvertrag“ wird zur Umbuchung auf „Tagesgeld“ – sie zählt nicht '
        'mehr als Ausgabe.');
    expect(
        await _wirkungImDialog(
            tester, db, container, 'Eingang Bausparen', Uebertragsziel.sparrate),
        'Danach bleibt „Rate Bausparen“ Zahlung an „Bausparvertrag“ über 100,00 €; auf '
        '„Tagesgeld“ steht der Eingang als Umbuchung.');
    final id = await _zeileId(tester, db, 'Rueckzahlung Kasse November');
    expect(_stand(container).alle[id]!.halt, Halt.wieFrueher);
    expect(
        await _wirkungImDialog(
            tester, db, container, 'Rueckzahlung Kasse November', Uebertragsziel.geldVon),
        'Danach zählt der Eingang nicht als Einnahme. Kommt der Auszug des anderen Kontos, '
        'verbindet die App beides.');
    await beendeApp(tester);
  });

  testWidgets('Wirkungszeilen wörtlich: Sparrate mit Kategorie, Sparrate ohne andere Seite, Geld '
      'auf, Kein Übertrag mit und ohne andere Seite', (tester) async {
    final (db, container) = await _start(tester);
    // Die Kategorie der Sparrate kommt aus dem Stichwort der Abbuchung.
    expect(
        await _wirkungImDialog(
            tester, db, container, 'Dauerauftrag Sparplan', Uebertragsziel.sparrate),
        'Danach bleibt „Dauerauftrag Sparplan“ Ausgabe Sparen & Vorsorge 300,00 €; auf '
        '„Tagesgeld“ steht der Eingang als Umbuchung.');
    // Sparrate ohne andere Seite braucht das Gegenkonto.
    final id = await _zeileId(tester, db, 'Sparplan Sonderzahlung');
    await _oeffne(tester, 'Sparplan Sonderzahlung');
    await _ziel(tester, Uebertragsziel.sparrate);
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    final (:lage, :alle) = _stand(container);
    final z = alle[id]!;
    final sparrate = _wirkungssatzZu(lage, z, (
      ziel: Uebertragsziel.sparrate,
      kandidat: null,
      gegenkonto: _konto(lage, 'Tagesgeld'),
      kategorie: null,
      keinUebertragAn: null,
    ));
    expect(_imDialog(find.text(sparrate)), findsOneWidget);
    expect(
        _einfach(sparrate),
        'Danach bleibt „Sparplan Sonderzahlung“ Ausgabe Sparen & Vorsorge 50,00 €. Kommt der '
        'Auszug von „Tagesgeld“, verbindet die App beides.');
    await _tippe(tester, _imDialog(find.text('Abbrechen')));

    expect(
        await _wirkungImDialog(
            tester, db, container, 'Bausparen Rate November', Uebertragsziel.geldAuf),
        'Danach zählt die Abbuchung nicht als Ausgabe.');
    expect(
        await _wirkungImDialog(
            tester, db, container, 'Bausparen Rate November', Uebertragsziel.keinUebertrag),
        'Danach ordnet die App diese Zeile wie eine normale Einnahme oder Ausgabe ein.');
    expect(
        await _wirkungImDialog(
            tester, db, container, 'Dauerauftrag Sparplan', Uebertragsziel.keinUebertrag),
        'Danach ordnet die App diese Zeile wie eine normale Einnahme oder Ausgabe ein; '
        '„Gutschrift“ auf „Tagesgeld“ bleibt, wie es ist.');
    await beendeApp(tester);
  });

  testWidgets('Kästchen leer, weil anders gebucht: ein Treffer, „und 1 weiterer“, „und 3 '
      'weitere“; angehakt der Wirkungssatz, wieder abgehakt der Grund', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenKaestchen);
    for (final (wort, weitere, zusatz, tag) in [
      ('Urlaubskasse', 0, '', '03.03.'),
      ('Autokasse', 1, ' und 1 weiterer', '04.03.'),
      ('Gartenkasse', 3, ' und 3 weitere', '05.03.'),
    ]) {
      final text = 'Dauerauftrag $wort';
      final id = await _zeileId(tester, db, text);
      await _oeffne(tester, text);
      await _ziel(tester, Uebertragsziel.umschichten);
      final (:lage, :alle) = _stand(container);
      final z = alle[id]!;
      final (:ab, :zu) = seitenVon(lage, (art: Knotenart.zeile, id: id), z.zuteilung!.kandidat!);
      final k = kaestchenAbgang(lage, alle, ab, zu, Uebertragsziel.umschichten)!;
      final grund = k.grund;
      expect(grund, isA<GrundAndersGebucht>(), reason: text);
      expect((grund! as GrundAndersGebucht).weitere, weitere, reason: text);
      final titel = kaestchenTitel(lage, k);
      Kaestchenzeile zeile() => tester.widget<Kaestchenzeile>(
          _imDialog(find.widgetWithText(Kaestchenzeile, titel)));
      final leer = kaestchenUntertitel(lage, k, angehakt: false);
      expect((zeile().angehakt, zeile().satz), (false, leer), reason: text);
      expect(
          _einfach(leer),
          'Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders gebucht ist: Giro '
          '$tag 25,00 € „$text“$zusatz. Ist dieser Umsatz auch ein Übertrag, setze den Haken '
          'trotzdem.',
          reason: text);

      await _tippe(tester, _imDialog(find.text(titel)));
      expect(zeile().angehakt, isTrue);
      expect(zeile().satz, kaestchenUntertitel(lage, k, angehakt: true));
      expect(
          zeile().satz,
          'Es trifft künftig nur Umsätze mit diesem Text – Datum, Monat und kurze Nummern dürfen '
          'abweichen, lange Nummern wie Karten- und Kontonummern nicht.');
      await _tippe(tester, _imDialog(find.text(titel)));
      expect((zeile().angehakt, zeile().satz), (false, leer));
      // Unter jedem Kästchen steht genau ein Satz.
      for (final saetze in _saetzeUnterKaestchen(tester)) {
        expect(saetze, hasLength(1));
      }
      expect(tester.takeException(), isNull);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
    }
    await beendeApp(tester);
  });

  testWidgets('Kästchen leer wegen Abbuchungen vom Konto selbst: eine und zwei', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenKaestchen);
    for (final (text, anzahl, abbuchungen) in [
      ('Transfer', 1, '1 Abbuchung'),
      ('Ruecklage', 2, '2 Abbuchungen'),
    ]) {
      final id = await _zeileId(tester, db, text);
      await _oeffne(tester, text);
      await _ziel(tester, Uebertragsziel.umschichten);
      final (:lage, :alle) = _stand(container);
      final z = alle[id]!;
      final (:ab, :zu) = seitenVon(lage, (art: Knotenart.zeile, id: id), z.zuteilung!.kandidat!);
      final k = kaestchenAbgang(lage, alle, ab, zu, Uebertragsziel.umschichten)!;
      expect(k.grund, isA<GrundAbbuchungenVomKontoSelbst>(), reason: text);
      expect((k.grund! as GrundAbbuchungenVomKontoSelbst).anzahl, anzahl);
      final titel = kaestchenTitel(lage, k);
      expect(titel, 'Stichwort „$text“ künftig als Umbuchung auf „Tagesgeld“ einordnen');
      final zeile = tester.widget<Kaestchenzeile>(
          _imDialog(find.widgetWithText(Kaestchenzeile, titel)));
      expect(zeile.angehakt, isFalse);
      expect(zeile.satz, kaestchenUntertitel(lage, k, angehakt: false));
      expect(
          zeile.satz,
          'Das Stichwort „$text“ passt auch auf $abbuchungen von „Tagesgeld“ selbst, deshalb ist '
          'das Kästchen leer. Ein genaueres Stichwort legst du unter Einstellungen › Stichwörter '
          'an.');
      await _tippe(tester, _imDialog(find.text(titel)));
      expect(
          tester.widget<Kaestchenzeile>(_imDialog(find.widgetWithText(Kaestchenzeile, titel))).satz,
          kaestchenUntertitel(lage, k, angehakt: true));
      for (final saetze in _saetzeUnterKaestchen(tester)) {
        expect(saetze, hasLength(1));
      }
      expect(tester.takeException(), isNull);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
    }
    await beendeApp(tester);
  });

  testWidgets('Kästchen leer wegen eines Eingangs auf dem bisherigen Konto: Stichwort und '
      'Vertrag', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenBisherigesKonto);
    for (final (text, wort, fuerVertrag) in [
      ('Sparplan November', 'Sparplan', false),
      ('Praemie November', 'Praemie', true),
    ]) {
      final id = await _zeileId(tester, db, text);
      await _oeffne(tester, text);
      await _waehle<String>(tester, 'Kategorie', buchungskategorieUmbuchung);
      final (:lage, :alle) = _stand(container);
      final wert = _feld(tester).wert;
      final k = (wert == null
          ? null
          : kaestchenZugang(lage, alle,
              zu: (art: Knotenart.zeile, id: id),
              gegenkonto: wert,
              anlass: Kaestchenanlass.handwahl)) ??
          kaestchenHandwahlUmbuchung(lage, alle, id);
      expect(k, isNotNull, reason: text);
      final grund = k!.grund;
      expect(grund, isA<GrundEingangAufBisherigemKonto>(), reason: text);
      expect((grund! as GrundEingangAufBisherigemKonto).fuerVertrag, fuerVertrag);
      final titel = kaestchenTitel(lage, k);
      final zeile = tester.widget<Kaestchenzeile>(
          _imDialog(find.widgetWithText(Kaestchenzeile, titel)));
      expect(zeile.angehakt, isFalse);
      expect(zeile.satz, kaestchenUntertitel(lage, k, angehakt: false));
      final tag = fuerVertrag ? '06.10.' : '03.10.';
      final schluss = fuerVertrag
          ? 'Zahlt der Vertrag künftig auf „Bauspar“, setze den Haken trotzdem.'
          : 'Geht das Geld künftig auf „Bauspar“, setze den Haken trotzdem.';
      expect(
          _einfach(zeile.satz),
          'Das Kästchen ist leer, weil auf „Tagesgeld“ erst am $tag ein Eingang mit „$wort“ '
          'gebucht wurde. $schluss');
      await _tippe(tester, _imDialog(find.text(titel)));
      expect(
          tester.widget<Kaestchenzeile>(_imDialog(find.widgetWithText(Kaestchenzeile, titel))).satz,
          kaestchenUntertitel(lage, k, angehakt: true));
      for (final saetze in _saetzeUnterKaestchen(tester)) {
        expect(saetze, hasLength(1));
      }
      expect(tester.takeException(), isNull);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
    }
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte vor dem Anfangsdatum: Hinweis mit dem Namen der Karte unter „Passt zu“ '
      'und über den Zielen, auch an der Giro-Zeile; gleiches Stichwort ohne Kandidat: kein '
      'Hinweis', (tester) async {
    final (db, container) = await _start(tester, vorbereiten: _datenKarte);
    final hinweis = kreditkartentext('Visa');
    for (final text in ['Ausgleich Visa', 'Kartenkonto Ausgleich']) {
      final id = await _zeileId(tester, db, text);
      await _oeffne(tester, text);
      final (:lage, :alle) = _stand(container);
      final z = alle[id]!;
      expect(z.halt, Halt.moeglich, reason: text);
      expect(kreditkarteVorAnfang(lage, id, z.zuteilung!.kandidat!), _konto(lage, 'Visa'),
          reason: text);
      final band = _imDialog(find.widgetWithText(Hinweisband, hinweis));
      expect(band, findsOneWidget, reason: text);
      final passtZu = _imDialog(find.widgetWithText(DropdownButtonFormField<Knoten>, 'Passt zu'));
      final ersteWahl = _imDialog(find.byType(RadioListTile<Uebertragsziel>)).first;
      expect(tester.getTopLeft(band).dy, greaterThan(tester.getBottomLeft(passtZu).dy));
      expect(tester.getBottomLeft(band).dy, lessThan(tester.getTopLeft(ersteWahl).dy));
      expect(tester.takeException(), isNull);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
    }

    final id = await _zeileId(tester, db, 'Kartenkonto Gebuehr');
    expect(_stand(container).alle[id]!.halt, Halt.gleichesStichwort);
    await _oeffne(tester, 'Kartenkonto Gebuehr');
    expect(find.byType(Uebertragsabschnitt), findsOneWidget);
    expect(_imDialog(find.text(hinweis)), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  group('Feld „Gegenkonto“: was das Feld zeigt, bucht die Liste', () {
    test('Hilfetext nach dem Wechsel zurück auf „Automatisch“', () {
      expect(gegenkontoAutomatischText,
          'Nach dem Speichern bestimmt die App das Gegenkonto wieder selbst.');
    });

    for (final MapEntry(key: zustand, value: faelle) in _faelle.entries) {
      for (final f in faelle) {
        testWidgets('$zustand: ${f.name}', (tester) => _pruefeFall(tester, f));
      }
    }

    testWidgets('Ziel bleibt „Zahlungen“: kein Feld, „Speichern“ lässt die Spalte unberührt',
        (tester) async {
      var ids = <String, int>{};
      final (db, c) = await _start(tester, vorbereiten: (db) async {
        ids = await _datenGegenkonto(db);
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, 9),
              verwendungszweck: 'Sparrate Maerz',
              betrag: -89,
              kontoId: Value(ids['Giro']!),
              kategorieManuell: const Value('Sparen & Vorsorge'),
              zielManuell: const Value('Zahlungen'),
              gegenkontoManuell: Value(ids['Tagesgeld']),
            ));
      });
      final id = await _zeileId(tester, db, 'Sparrate Maerz');
      await _oeffne(tester, 'Sparrate Maerz');
      expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      final zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell, zeile.gegenkontoManuell),
          ('Sparen & Vorsorge', 'Zahlungen', ids['Tagesgeld']));
      expect(_listenziel(c, id), (Importziel.zahlungen, Importziel.zahlungen, (null, null)));

      await _oeffne(tester, 'Sparrate Maerz');
      expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });

  group('„Als Stichwort merken“: das Stichwort ordnet die Zeile ein, wie der Dialog sie zeigt',
      () {
    for (final MapEntry(key: zustand, value: faelle) in _merkfaelle.entries) {
      for (final f in faelle) {
        testWidgets('$zustand: ${f.name}', (tester) => _pruefeMerkfall(tester, f));
      }
    }
  });

  group('Feld „Ziel“ an einer Zeile, die die App mit Gegenkonto ins Haushaltsbuch bucht', () {
    test('Hilfetext unter dem gesperrten Feld', () {
      expect(zielMitGegenkontoText,
          'Mit Gegenkonto geht die Buchung ins Haushaltsbuch. Für ein anderes Ziel wähle erst '
          'die Kategorie selbst.');
    });

    testWidgets('„Automatisch“: das Ziel ist gesperrt und zeigt „Haushaltsbuch“',
        (tester) async {
      final (_, c) = await _start(tester, vorbereiten: _datenSparrate);
      await _oeffne(tester, 'Sparrate Maerz');
      _pruefeZielGesperrt(tester, _konto(_stand(c).lage, 'Tagesgeld'));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('gespeichertes Ziel „Zahlungen“: gesperrt mit „Haushaltsbuch“, „Speichern“ lässt '
        'die Spalte unberührt, die Liste bucht ins Haushaltsbuch', (tester) async {
      final (db, c) =
          await _start(tester, vorbereiten: (db) => _datenSparrate(db, ziel: 'Zahlungen'));
      final id = await _zeileId(tester, db, 'Sparrate Maerz');
      final tagesgeld = _konto(_stand(c).lage, 'Tagesgeld');
      await _oeffne(tester, 'Sparrate Maerz');
      _pruefeZielGesperrt(tester, tagesgeld);

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      final zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell, zeile.gegenkontoManuell),
          ('', 'Zahlungen', null));
      expect(_listenziel(c, id),
          (Importziel.haushaltsbuch, Importziel.haushaltsbuch, (tagesgeld, tagesgeld)));

      await _oeffne(tester, 'Sparrate Maerz');
      _pruefeZielGesperrt(tester, tagesgeld);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('gespeichertes Ziel „Zahlungen“ mit Zuordnung: „Speichern“ am gesperrten Ziel '
        'lässt beides stehen, mit der Kategorie von Hand gilt das Ziel wieder', (tester) async {
      final (db, c) = await _start(tester, vorbereiten: (db) async {
        await _datenSparrate(db, ziel: 'Zahlungen');
        await (db.update(db.importzeilen)
              ..where((z) => z.verwendungszweck.equals('Sparrate Maerz')))
            .write(const ImportzeilenCompanion(
                zahlungsart: Value(zahlungsartVertrag), zuordnung: Value('Bausparvertrag')));
      });
      final id = await _zeileId(tester, db, 'Sparrate Maerz');
      final tagesgeld = _konto(_stand(c).lage, 'Tagesgeld');
      await _oeffne(tester, 'Sparrate Maerz');
      _pruefeZielGesperrt(tester, tagesgeld);

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      var zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell, zeile.zahlungsart, zeile.zuordnung),
          ('', 'Zahlungen', zahlungsartVertrag, 'Bausparvertrag'));
      expect(_listenziel(c, id),
          (Importziel.haushaltsbuch, Importziel.haushaltsbuch, (tagesgeld, tagesgeld)));

      await _oeffne(tester, 'Sparrate Maerz');
      _pruefeZielGesperrt(tester, tagesgeld);
      await _waehle<String>(tester, 'Kategorie', 'Sparen & Vorsorge');
      expect(_zielfeld(tester).value, Importziel.zahlungen);
      expect(_zielfeld(tester).onChanged, isNotNull);
      await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Bausparvertrag');

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell, zeile.zahlungsart, zeile.zuordnung),
          ('Sparen & Vorsorge', 'Zahlungen', zahlungsartVertrag, 'Bausparvertrag'));
      expect(_listenziel(c, id), (Importziel.zahlungen, Importziel.zahlungen, (null, null)));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Kategorie von Hand: das Ziel ist frei, „Zahlungen“ mit Vertrag gilt in der Liste '
        'und beim nächsten Öffnen', (tester) async {
      final (db, c) = await _start(tester, vorbereiten: _datenSparrate);
      final id = await _zeileId(tester, db, 'Sparrate Maerz');
      await _oeffne(tester, 'Sparrate Maerz');
      await _waehle<String>(tester, 'Kategorie', 'Sparen & Vorsorge');
      expect(_zielfeld(tester).onChanged, isNotNull);
      expect(_imDialog(find.text(zielMitGegenkontoText)), findsNothing);
      await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
      expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
      await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Bausparvertrag');

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      final zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell, zeile.zuordnung),
          ('Sparen & Vorsorge', 'Zahlungen', 'Bausparvertrag'));
      expect(_listenziel(c, id), (Importziel.zahlungen, Importziel.zahlungen, (null, null)));

      await _oeffne(tester, 'Sparrate Maerz');
      expect(_zielfeld(tester).value, Importziel.zahlungen);
      expect(_zielfeld(tester).onChanged, isNotNull);
      expect(_imDialog(find.text('Vertrag: Bausparvertrag')), findsOneWidget);
      expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('gespeichertes Ziel „Zahlungen“, Kategorie von Hand: das Ziel ist wieder zu sehen '
        'und gilt nach dem Speichern', (tester) async {
      final (db, c) =
          await _start(tester, vorbereiten: (db) => _datenSparrate(db, ziel: 'Zahlungen'));
      final id = await _zeileId(tester, db, 'Sparrate Maerz');
      await _oeffne(tester, 'Sparrate Maerz');
      await _waehle<String>(tester, 'Kategorie', 'Sparen & Vorsorge');
      expect(_zielfeld(tester).value, Importziel.zahlungen);
      expect(_zielfeld(tester).onChanged, isNotNull);
      expect(_imDialog(find.text(zielMitGegenkontoText)), findsNothing);
      expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      final zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell), ('Sparen & Vorsorge', 'Zahlungen'));
      expect(_listenziel(c, id).$1, Importziel.zahlungen);
      expect(_listenziel(c, id).$2, Importziel.zahlungen);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    for (final (wahl, spalte, gebucht) in [
      ('–', '–', null),
      ('Tagesgeld', 'Tagesgeld', 'Tagesgeld'),
    ]) {
      testWidgets('gespeichertes Ziel „Zahlungen“, „$wahl“ im Feld „Gegenkonto“: die Kategorie '
          'springt, das Ziel steht auf „Haushaltsbuch“', (tester) async {
        var ids = <String, int>{};
        final (db, c) = await _start(tester, vorbereiten: (db) async {
          await _datenSparrate(db, ziel: 'Zahlungen');
          ids = {for (final k in await db.select(db.konten).get()) k.name: k.id};
        });
        int? id(String? name) => _gegenkontoId(ids, name);
        final zeileId = await _zeileId(tester, db, 'Sparrate Maerz');
        await _oeffne(tester, 'Sparrate Maerz');
        await _waehle<int?>(tester, 'Gegenkonto', wahl);
        expect(_kategorieImFeld(tester), 'Sparen & Vorsorge');
        expect(_zielfeld(tester).value, Importziel.haushaltsbuch);
        expect(_zielfeld(tester).onChanged, isNotNull);
        expect(_feld(tester).wert, id(gebucht));

        await _speichere(tester);
        expect(find.byType(ImportbuchungDialog), findsNothing);
        final zeile = await _zeile(tester, db, zeileId);
        expect((zeile.kategorieManuell, zeile.gegenkontoManuell, zeile.zielManuell),
            ('Sparen & Vorsorge', id(spalte), 'Haushaltsbuch'));
        expect(_listenziel(c, zeileId),
            (Importziel.haushaltsbuch, Importziel.haushaltsbuch, (id(gebucht), id(gebucht))));

        await _oeffne(tester, 'Sparrate Maerz');
        expect(_kategorieImFeld(tester), 'Sparen & Vorsorge');
        expect(_zielfeld(tester).value, Importziel.haushaltsbuch);
        expect(_feld(tester).wert, id(gebucht));
        expect(tester.takeException(), isNull);
        await beendeApp(tester);
      });
    }

    for (final gespeichert in ['', 'Zahlungen']) {
      testWidgets('zurück auf „Automatisch“ nach Kategorie und Ziel von Hand, gespeichertes Ziel '
          '„$gespeichert“: Ziel und Zuordnung wie beim Öffnen, das Ziel wieder gesperrt',
          (tester) async {
        final (db, c) =
            await _start(tester, vorbereiten: (db) => _datenSparrate(db, ziel: gespeichert));
        final id = await _zeileId(tester, db, 'Sparrate Maerz');
        final tagesgeld = _konto(_stand(c).lage, 'Tagesgeld');
        await _oeffne(tester, 'Sparrate Maerz');
        await _waehle<String>(tester, 'Kategorie', 'Sparen & Vorsorge');
        if (gespeichert.isEmpty) {
          await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
          await _waehle<Zahlungszuordnung>(tester, 'Zuordnung', 'Vertrag: Bausparvertrag');
        } else {
          await _waehle<Importziel?>(tester, 'Ziel', 'Haushaltsbuch');
        }
        await _waehle<String>(tester, 'Kategorie', 'Automatisch: Sparen & Vorsorge');
        expect(_kategorieImFeld(tester), '');
        _pruefeZielGesperrt(tester, tagesgeld);

        await _speichere(tester);
        expect(find.byType(ImportbuchungDialog), findsNothing);
        final zeile = await _zeile(tester, db, id);
        expect(
            (
              zeile.kategorieManuell,
              zeile.zielManuell,
              zeile.zahlungsart,
              zeile.zuordnung,
              zeile.gegenkontoManuell,
            ),
            ('', gespeichert, '', '', null));
        expect(_listenziel(c, id),
            (Importziel.haushaltsbuch, Importziel.haushaltsbuch, (tagesgeld, tagesgeld)));

        await _oeffne(tester, 'Sparrate Maerz');
        _pruefeZielGesperrt(tester, tagesgeld);
        expect(tester.takeException(), isNull);
        await beendeApp(tester);
      });
    }

    testWidgets('zurück auf „Automatisch“ an einer Umbuchung aus einem stimmigen Paar: das Ziel '
        'steht wieder fest', (tester) async {
      var ids = <String, int>{};
      final (db, c) = await _start(tester, vorbereiten: (db) async {
        ids = await _datenGegenkonto(db);
        await _neueBuchung(db, ids['Giro']!, _tag(2026, 11, 8), 'Monatsrate',
            buchungstypUmbuchungAbgang, _umbuchung, 610,
            gegenkonto: ids['Tagesgeld']);
        await _neueZeile(db, ids['Tagesgeld']!, _tag(2026, 11, 9), 'Uebertrag vom Giro', 610);
      });
      final id = await _zeileId(tester, db, 'Uebertrag vom Giro');
      await _oeffne(tester, 'Uebertrag vom Giro');
      expect(_zielfeld(tester).onChanged, isNull);
      await _waehle<String>(tester, 'Kategorie', 'Kapitalerträge');
      await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
      expect(_imDialog(find.text('Zuordnung')), findsOneWidget);
      await _waehle<String>(tester, 'Kategorie', 'Automatisch: kein Stichwort passt');
      expect(_kategorieImFeld(tester), '');
      expect(_zielfeld(tester).onChanged, isNull);
      expect(_zielfeld(tester).value, Importziel.haushaltsbuch);
      expect(_imDialog(find.text('Umbuchungen gehen ins Haushaltsbuch')), findsOneWidget);
      expect(_imDialog(find.text('Zuordnung')), findsNothing);
      expect(_feld(tester).wert, ids['Giro']);

      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      final zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell, zeile.gegenkontoManuell), ('', '', null));
      expect(_listenziel(c, id),
          (Importziel.haushaltsbuch, Importziel.haushaltsbuch, (ids['Giro'], ids['Giro'])));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('zurück auf „Automatisch“ an einer Zeile, deren Einordnung dem Ziel folgt: das '
        'Ziel von Hand bleibt', (tester) async {
      final (db, c) = await _start(tester, vorbereiten: (db) async {
        final ids = await _datenGegenkonto(db);
        await _neueZeile(db, ids['Giro']!, _tag(2026, 11, 9), 'Supermarkt Nord', -25);
      });
      final id = await _zeileId(tester, db, 'Supermarkt Nord');
      await _oeffne(tester, 'Supermarkt Nord');
      await _waehle<String>(tester, 'Kategorie', 'Lebensmittel');
      await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
      await _waehle<String>(tester, 'Kategorie', 'Automatisch: Lebensmittel');
      expect(_zielfeld(tester).value, Importziel.zahlungen);
      expect(_zielfeld(tester).onChanged, isNotNull);
      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      final zeile = await _zeile(tester, db, id);
      expect((zeile.kategorieManuell, zeile.zielManuell), ('', 'Zahlungen'));
      expect(_listenziel(c, id).$1, Importziel.zahlungen);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('„Automatisch: Umbuchung“ an einer Abbuchung: gesperrt mit dem Satz zur Umbuchung',
        (tester) async {
      await _start(tester, vorbereiten: (db) async {
        final ids = await _datenGegenkonto(db);
        await _neueZeile(db, ids['Giro']!, _tag(2026, 11, 9), 'Haushaltsgeld Maerz', -80);
      });
      await _oeffne(tester, 'Haushaltsgeld Maerz');
      expect(_zielfeld(tester).onChanged, isNull);
      expect(_zielfeld(tester).value, Importziel.haushaltsbuch);
      expect(_imDialog(find.text('Umbuchungen gehen ins Haushaltsbuch')), findsOneWidget);
      expect(_imDialog(find.text(zielMitGegenkontoText)), findsNothing);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Stichwort ohne Konto: das Ziel ist frei, „Zahlungen“ gilt nach dem Speichern',
        (tester) async {
      final (db, c) = await _start(tester, vorbereiten: (db) async {
        final ids = await _datenGegenkonto(db);
        await _neueZeile(db, ids['Giro']!, _tag(2026, 11, 9), 'Supermarkt Nord', -25);
      });
      final id = await _zeileId(tester, db, 'Supermarkt Nord');
      await _oeffne(tester, 'Supermarkt Nord');
      expect(_zielfeld(tester).onChanged, isNotNull);
      expect(_imDialog(find.text(zielMitGegenkontoText)), findsNothing);
      await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      expect((await _zeile(tester, db, id)).zielManuell, 'Zahlungen');
      expect(_listenziel(c, id).$1, Importziel.zahlungen);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Stichwort auf einen Vertrag: das Ziel ist frei', (tester) async {
      await _start(tester, vorbereiten: (db) async {
        final ids = await _datenGegenkonto(db);
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Vereinsbeitrag',
            kategorie: 'Freizeit & Urlaub',
            betrag: 30,
            intervall: 'monatlich'));
        await _neuesStichwort(db, 5, 'Beitrag', 'Freizeit & Urlaub', vertrag: 'Vereinsbeitrag');
        await _neueZeile(db, ids['Giro']!, _tag(2026, 11, 9), 'Beitrag Verein', -30);
      });
      await _oeffne(tester, 'Beitrag Verein');
      expect(_zielfeld(tester).onChanged, isNotNull);
      expect(_imDialog(find.text(zielMitGegenkontoText)), findsNothing);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('ein Konto: das Ziel ist frei wie bisher', (tester) async {
      final (db, _) = await _start(tester, vorbereiten: (db) async {
        await db.delete(db.stichworte).go();
        await _neuesStichwort(db, 1, 'Sparrate', 'Sparen & Vorsorge');
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, 9),
              verwendungszweck: 'Sparrate Maerz',
              betrag: -90,
            ));
      });
      final id = await _zeileId(tester, db, 'Sparrate Maerz');
      await _oeffne(tester, 'Sparrate Maerz');
      expect(_imDialog(find.byType(Gegenkontofeld)), findsNothing);
      expect(_zielfeld(tester).onChanged, isNotNull);
      expect(_imDialog(find.text(zielMitGegenkontoText)), findsNothing);
      await _waehle<Importziel?>(tester, 'Ziel', 'Zahlungen');
      await _speichere(tester);
      expect(find.byType(ImportbuchungDialog), findsNothing);
      expect((await _zeile(tester, db, id)).zielManuell, 'Zahlungen');
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });

  testWidgets('Kategorie fehlt, die Einordnung sieht das Geld schon auf dem Tagesgeld: das Feld '
      'ist gesperrt und nennt das Konto; eine Kategorie gibt es frei', (tester) async {
    final (db, c) = await _start(tester, vorbereiten: (db) async {
      final ids = await _datenGegenkonto(db);
      await _neueBuchung(db, ids['Tagesgeld']!, _tag(2026, 11, 9), 'Eingang Ruecklage',
          buchungstypUmbuchungZugang, _umbuchung, 250,
          gegenkonto: ids['Giro']);
      await _neueZeile(db, ids['Giro']!, _tag(2026, 11, 8), 'Dauerauftrag Ruecklage', -250);
    });
    final id = await _zeileId(tester, db, 'Dauerauftrag Ruecklage');
    final (:lage, :alle) = _stand(c);
    final tagesgeld = _konto(lage, 'Tagesgeld');
    expect((alle[id]!.status, alle[id]!.gegenkontoId), (Importstatus.kategorieFehlt, tagesgeld));
    await _oeffne(tester, 'Dauerauftrag Ruecklage');
    expect(_feld(tester).angebot.gesperrt, isTrue);
    expect(_feld(tester).wert, tagesgeld);
    expect([for (final k in _feld(tester).angebot.konten) k.id], [tagesgeld]);

    await _waehle<String>(tester, 'Kategorie', 'Sparen & Vorsorge');
    expect(_feld(tester).angebot.gesperrt, isFalse);
    expect(_feld(tester).wert, tagesgeld);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ab zwei Konten: „Speichern“ an einer Zeile, die die Liste nicht mehr hat, meldet es '
      'und legt kein Stichwort an', (tester) async {
    final (db, c) = await _start(tester, vorbereiten: (db) async {
      final ids = await _datenGegenkonto(db);
      await _neueZeile(db, ids['Giro']!, _tag(2026, 11, 9), 'Haushaltsgeld Maerz', -80);
    });
    final id = await _zeileId(tester, db, 'Haushaltsgeld Maerz');
    await _oeffne(tester, 'Haushaltsgeld Maerz');
    await _waehle<int?>(tester, 'Gegenkonto', 'Tagesgeld');
    await _merke(tester, 'Maerz');
    // Die Zeile verschwindet, und die Liste lädt neu.
    await _schreibe(tester,
        () => (db.delete(db.importzeilen)..where((z) => z.id.equals(id))).go());
    expect(c.read(einordnungProvider).requireValue[id], isNull);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.text(importzeileFehltText), findsOneWidget);
    expect(await _stichwort(tester, db, 'Maerz'), isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ab zwei Konten: fehlt die Zeile, deren Kategorie nur aus der Gegenseite kam, meldet '
      '„Speichern“ das auch mit einem Text in „Als Stichwort merken“', (tester) async {
    final (db, c) = await _start(tester, vorbereiten: (db) async {
      final ids = await _datenGegenkonto(db);
      await _neueBuchung(db, ids['Giro']!, _tag(2026, 11, 8), 'Monatsrate',
          buchungstypUmbuchungAbgang, _umbuchung, 610,
          gegenkonto: ids['Tagesgeld']);
      await _neueZeile(db, ids['Tagesgeld']!, _tag(2026, 11, 9), 'Uebertrag vom Giro', 610);
    });
    final id = await _zeileId(tester, db, 'Uebertrag vom Giro');
    await _oeffne(tester, 'Uebertrag vom Giro');
    expect(_kategorieImFeld(tester), '');
    expect(_feld(tester).wert, _konto(_stand(c).lage, 'Giro'));
    await _merke(tester, 'vom Giro');
    // Die Zeile verschwindet, und die Liste lädt neu: Ohne Einordnung nennt
    // „Automatisch“ keine Kategorie mehr.
    await _schreibe(tester,
        () => (db.delete(db.importzeilen)..where((z) => z.id.equals(id))).go());
    expect(c.read(einordnungProvider).requireValue[id], isNull);
    await _speichere(tester);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.text(importzeileFehltText), findsOneWidget);
    expect(await _stichwort(tester, db, 'vom Giro'), isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Steuerbelege zu einer Zahlung: der Satz steht nur unter „Umschichten“, bei zweien '
      'in der Mehrzahl', (tester) async {
    Future<void> beleg(AppDatenbank db) async {
      final zahlung = (await db.select(db.zahlungen).getSingle()).id;
      await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: _tag(2026, 11, 1),
            beschreibung: 'Rechnung',
            steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
            betrag: 100,
            zahlungId: Value(zahlung),
          ));
    }

    final (db, _) = await _start(tester, vorbereiten: (db) async {
      await _datenWirkung(db);
      await beleg(db);
    });
    const einer = 'Der Steuerbeleg zu dieser Zahlung bleibt und zählt weiter, ist aber nicht '
        'mehr mit ihr verbunden.';
    const zwei = 'Die 2 Steuerbelege dazu bleiben und zählen weiter, sind aber nicht mehr '
        'verbunden.';
    await _oeffne(tester, 'Eingang Bausparen');
    await _ziel(tester, Uebertragsziel.sparrate);
    expect(find.textContaining('Steuerbeleg'), findsNothing);
    await _ziel(tester, Uebertragsziel.umschichten);
    expect(_imDialog(find.text(einer)), findsOneWidget);
    final wirkung = _imDialog(find.textContaining('wird zur Umbuchung auf „Tagesgeld“'));
    expect(
      tester.getTopLeft(_imDialog(find.text(einer))).dy - tester.getBottomLeft(wirkung).dy,
      4,
    );
    // Kommt bei offenem Dialog einer dazu, stimmt der Satz weiter.
    await tester.runAsync(() => beleg(db));
    await tester.pumpAndSettle();
    expect(_imDialog(find.text(zwei)), findsOneWidget);
    await _uebernimm(tester);
    expect([
      for (final b in (await tester.runAsync(() => db.select(db.steuerbelege).get()))!)
        b.zahlungId,
    ], [null, null]);
    await beendeApp(tester);
  });

  for (final (fall, wert) in [
    ('laden', () => const AsyncLoading<Belegquellen>()),
    ('nicht lesbar', () => AsyncError<Belegquellen>(StateError('kaputt'), StackTrace.empty)),
  ]) {
    testWidgets('Steuerbelege $fall: kein Satz dazu, übernehmen geht trotzdem', (tester) async {
      final (db, _) = await _start(tester, belege: wert, vorbereiten: (db) async {
        await _datenWirkung(db);
        final zahlung = (await db.select(db.zahlungen).getSingle()).id;
        await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: _tag(2026, 11, 1),
              beschreibung: 'Rechnung',
              steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
              betrag: 100,
              zahlungId: Value(zahlung),
            ));
      });
      await _oeffne(tester, 'Eingang Bausparen');
      await _ziel(tester, Uebertragsziel.umschichten);
      expect(_imDialog(find.textContaining('Steuerbeleg')), findsNothing);
      expect(_hauptknopf(tester).onPressed, isNotNull);
      await _uebernimm(tester);
      final beleg = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!.single;
      expect((beleg.betrag, beleg.zahlungId), (100.0, null));
      await beendeApp(tester);
    });
  }
}
