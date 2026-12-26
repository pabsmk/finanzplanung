import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart' show zahlungsartKreditrate;
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenkontofeld.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kaestchentexte.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertraege_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertrag_abschnitt.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragslage_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragstexte.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart'
    show Belegquellen, belegquellenProvider;
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

final _tag = DateTime.utc;

/// Welche Umsätze die Testdaten anlegen.
enum _Umfang {
  /// Sechs Paare, vier mehrdeutige Umsätze und zwei fehlende Auszüge.
  alle,

  /// Vier Gruppen: Kartenausgleich, Sparen, Überweisung an Tom, Bausparen.
  vierGruppen,

  /// Nur die Rücklage aufs Tagesgeld, ohne Stichwort und ohne Vorwahl.
  eineGruppe,
}

/// Giro, Tagesgeld, Haushaltskonto und zwei Kreditkarten; die Visa beginnt
/// im Januar, die Mastercard erst am 1. September.
Future<void> _daten(AppDatenbank db, {_Umfang umfang = _Umfang.alle}) async {
  final alle = umfang == _Umfang.alle;
  final vier = alle || umfang == _Umfang.vierGruppen;
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(_tag(2026, 1, 1)),
  ));
  Future<int> konto(String name, String art, DateTime anfang, int position) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: name,
            art: art,
            anfangsstand: const Value(0),
            anfangsstandAm: Value(anfang),
            position: Value(position),
          ));
  final tagesgeld = await konto('Tagesgeld', kontoartTagesgeld, _tag(2026, 1, 1), 2);
  final haushalt = await konto('Haushaltskonto', kontoartGemeinschaftskonto, _tag(2026, 1, 1), 3);
  final visa = await konto('Visa', kontoartKreditkarte, _tag(2026, 1, 1), 4);
  final karte = await konto('Mastercard', kontoartKreditkarte, _tag(2026, 9, 1), 5);
  for (final (i, (wort, kategorie)) in [
    ('Tagesgeld', 'Sparen & Vorsorge'),
    ('VISA Abrechnung', 'Freizeit & Urlaub'),
    ('Mastercard', 'Sonstiges'),
    ('Bausparen', 'Sparen & Vorsorge'),
    ('Gutschrift Haushaltsgeld', 'Sonstiges'),
    ('Haushaltsgeld', 'Sonstiges'),
  ].indexed) {
    await db.into(db.stichworte).insert(
        StichworteCompanion.insert(position: i + 1, stichwort: wort, kategorie: kategorie));
  }
  if (vier) {
    for (final m in [9, 10, 11]) {
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: _tag(2026, m, 2),
            beschreibung: 'VISA Abrechnung 0$m',
            kategorie: 'Freizeit & Urlaub',
            typ: buchungstypAusgabe,
            betrag: 540,
            kontoId: Value(giro),
          ));
    }
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 6, 1),
          beschreibung: 'Bausparen Rate Juni',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 120,
          kontoId: Value(giro),
          gegenkontoId: Value(tagesgeld),
        ));
  }
  if (alle) {
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 8, 30),
          beschreibung: 'Ausgleich Abrechnung',
          kategorie: 'Sonstiges',
          typ: buchungstypEinnahme,
          betrag: 388.40,
          kontoId: Value(karte),
        ));
  }
  for (final (text, betrag, datum, k) in [
    if (vier) ...[
      ('Dauerauftrag Sparen Tagesgeld', -300.0, _tag(2026, 9, 15), giro),
      ('Gutschrift Sparen', 300.0, _tag(2026, 9, 16), tagesgeld),
      ('Dauerauftrag Sparen Tagesgeld', -300.0, _tag(2026, 10, 15), giro),
      ('Gutschrift Sparen', 300.0, _tag(2026, 10, 16), tagesgeld),
      for (final m in [9, 10, 11]) ('Ausgleich Kartenkonto', 540.0, _tag(2026, m, 3), visa),
    ],
    if (alle) ('Mastercard Abrechnung', -388.40, _tag(2026, 8, 28), giro),
    if (vier) ...[
      ('Ueberweisung Tom', -120.0, _tag(2026, 11, 3), giro),
      ('Gutschrift Tom', 120.0, _tag(2026, 11, 4), haushalt),
    ],
    if (alle) ...[
      ('Haushaltsgeld Monat', -150.0, _tag(2026, 11, 1), giro),
      ('Gutschrift Haushaltsgeld', 150.0, _tag(2026, 11, 2), haushalt),
      ('Haushaltsgeld Monat', -150.0, _tag(2026, 10, 1), giro),
      ('Gutschrift Haushaltsgeld', 150.0, _tag(2026, 10, 2), haushalt),
    ],
    if (umfang != _Umfang.vierGruppen) ...[
      ('Ueberweisung Ruecklage', -250.0, _tag(2026, 11, 5), giro),
      ('Gutschrift', 250.0, _tag(2026, 11, 6), tagesgeld),
    ],
    if (alle) ...[
      ('Ueberweisung A', -400.0, _tag(2026, 11, 10), giro),
      ('Ueberweisung B', -400.0, _tag(2026, 11, 10), giro),
      ('Eingang A', 400.0, _tag(2026, 11, 11), haushalt),
      ('Eingang B', 400.0, _tag(2026, 11, 11), haushalt),
    ],
    if (vier) ('Bausparen Rate November', -120.0, _tag(2026, 11, 15), giro),
    if (alle) ...[
      ('Dauerauftrag Sparen Tagesgeld', -300.0, _tag(2026, 11, 20), giro),
      ('Dauerauftrag Sparen Tagesgeld', -500.0, _tag(2026, 11, 25), giro),
      ('Gutschrift Sparen', 500.0, _tag(2026, 11, 26), tagesgeld),
    ],
  ]) {
    // Der Ausgleich auf der Visa nennt von Hand das Giro: Die Vorwahl hängt
    // dort nicht am Betrag allein.
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: datum,
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(k),
          gegenkontoManuell: Value(k == visa ? giro : null),
        ));
  }
  if (!vier && umfang != _Umfang.eineGruppe) throw StateError('unbekannter Umfang');
}

Future<void> _vierGruppen(AppDatenbank db) => _daten(db, umfang: _Umfang.vierGruppen);

Future<void> _eineGruppe(AppDatenbank db) => _daten(db, umfang: _Umfang.eineGruppe);

/// Giro und Tagesgeld, beide mit Anfangsstand, ohne Stichwörter; am selben
/// Tag zwei Abbuchungen über 100 € auf dem Giro und drei Gutschriften über
/// 100 € auf dem Tagesgeld: Jede der fünf Zeilen ist mehrdeutig.
Future<void> _fuenfMehrdeutige(AppDatenbank db) async {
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
        anfangsstand: const Value(0),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: const Value(2),
      ));
  for (final (text, betrag, konto) in [
    ('Ueberweisung Eins', -100.0, giro),
    ('Ueberweisung Zwei', -100.0, giro),
    ('Gutschrift A', 100.0, tagesgeld),
    ('Gutschrift B', 100.0, tagesgeld),
    ('Gutschrift C', 100.0, tagesgeld),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(2026, 11, 10),
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(konto),
        ));
  }
}

/// Giro, Tagesgeld und Depot, alle mit Anfangsstand; das Stichwort
/// „Umbuchung“ nennt kein Konto. Je ein Übertrag mit genau diesem Text vom
/// Giro aufs Tagesgeld und aufs Depot, beide mit der Gutschrift „Gutschrift“.
Future<void> _zweiZielkonten(AppDatenbank db) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(_tag(2026, 1, 1)),
  ));
  Future<int> konto(String name, int position) => db.into(db.konten).insert(
      KontenCompanion.insert(
        name: name,
        art: kontoartTagesgeld,
        anfangsstand: const Value(0),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: Value(position),
      ));
  final tagesgeld = await konto('Tagesgeld', 2);
  final depot = await konto('Depot', 3);
  await db.into(db.stichworte).insert(StichworteCompanion.insert(
      position: 1, stichwort: 'Umbuchung', kategorie: buchungskategorieUmbuchung));
  for (final (text, betrag, tag, k) in [
    ('Umbuchung', -500.0, 5, giro),
    ('Gutschrift', 500.0, 6, tagesgeld),
    ('Umbuchung', -300.0, 12, giro),
    ('Gutschrift', 300.0, 13, depot),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(2026, 11, tag),
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(k),
        ));
  }
}

/// Giro, Tagesgeld und Depot, alle mit Anfangsstand, ohne Stichwörter; eine
/// Abbuchung über 100 € auf dem Giro am 1. November und am Tag darauf je eine
/// Gutschrift über 100 € auf Tagesgeld und Depot: Jede der drei Zeilen ist
/// mehrdeutig.
Future<void> _dreiMehrdeutige(AppDatenbank db) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(_tag(2026, 1, 1)),
  ));
  Future<int> konto(String name, int position) => db.into(db.konten).insert(
      KontenCompanion.insert(
        name: name,
        art: kontoartTagesgeld,
        anfangsstand: const Value(0),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: Value(position),
      ));
  final tagesgeld = await konto('Tagesgeld', 2);
  final depot = await konto('Depot', 3);
  for (final (text, betrag, tag, k) in [
    ('Ueberweisung Ruecklage', -100.0, 1, giro),
    ('Gutschrift Tagesgeld', 100.0, 2, tagesgeld),
    ('Gutschrift Depot', 100.0, 2, depot),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(2026, 11, tag),
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(k),
        ));
  }
}

/// Wählt am mehrdeutigen Eintrag [zeileId] unter „Passt zu“ den Umsatz [k].
Future<void> _passtZu(WidgetTester tester, Uebertragslage lage, int zeileId, Knoten k) async {
  await _tippe(tester, _imEintrag(zeileId, find.byType(DropdownButtonFormField<Knoten>)));
  await _tippe(tester, find.text(bewegungstext(lage, k)).last);
}

/// Giro und Tagesgeld; das Stichwort der Abbuchung vom Giro nennt einen
/// Vertrag oder mit [kredit] einen Kredit, den es gibt, das Tagesgeld hat den
/// Eingang dazu.
Future<void> _sparplan(AppDatenbank db, {bool kredit = false}) async {
  await db.delete(db.stichworte).go();
  final giro = (await db.select(db.konten).getSingle()).id;
  final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Tagesgeld',
        art: kontoartTagesgeld,
        anfangsstand: const Value(1000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
        position: const Value(2),
      ));
  if (kredit) {
    await db.into(db.kredite).insert(KrediteCompanion.insert(
          name: 'Wohnkredit',
          kreditsumme: 20000,
          zinssatz: 0.04,
          laufzeitMonate: 120,
          ersteRate: _tag(2026, 1, 15),
        ));
  } else {
    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Wohnfonds',
          kategorie: 'Sparen & Vorsorge',
          betrag: 300,
          intervall: 'monatlich',
        ));
  }
  await db.into(db.stichworte).insert(StichworteCompanion.insert(
        position: 1,
        stichwort: 'Sparplan Tagesgeld',
        kategorie: 'Sparen & Vorsorge',
        ziel: const Value('Zahlungen'),
        zahlungsart: Value(kredit ? zahlungsartKreditrate : zahlungsartVertrag),
        zuordnung: Value(kredit ? 'Wohnkredit' : 'Wohnfonds'),
      ));
  for (final (text, betrag, tag, konto) in [
    ('Sparplan Tagesgeld Dauerauftrag', -300.0, 15, giro),
    ('Gutschrift', 300.0, 16, tagesgeld),
  ]) {
    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: _tag(2026, 11, tag),
          verwendungszweck: text,
          betrag: betrag,
          kontoId: Value(konto),
        ));
  }
}

/// Der unter „Passt zu“ gezeigte Umsatz des Eintrags [zeileId].
Knoten? _passtZuGewaehlt(WidgetTester tester, int zeileId) => tester
    .widget<DropdownButtonFormField<Knoten>>(
        _imEintrag(zeileId, find.byType(DropdownButtonFormField<Knoten>)))
    .initialValue;

final _sicherung = Sicherung(
    pfad: 'sicherung.sqlite', art: Dateiart.sicherung, zeitpunkt: testUhrzeit, groesse: 1);

/// Ein Sicherungslauf, der jede Sicherung im [protokoll] vermerkt. [beimSichern]
/// läuft dabei, etwa eine Änderung von außen; [antworten] liefert der Reihe
/// nach, was die Sicherung ergibt (null, eine Sicherung oder einen Fehler),
/// danach gelingt sie.
class _Lauf extends Sicherungslauf {
  _Lauf(this.protokoll);

  final List<Object> protokoll;
  Future<void> Function()? beimSichern;
  final antworten = <Object?>[];

  @override
  Future<Sicherung?> jetzt() async {
    protokoll.add('Sicherung');
    await beimSichern?.call();
    final antwort = antworten.isEmpty ? _sicherung : antworten.removeAt(0);
    if (antwort is Exception) throw antwort;
    return antwort as Sicherung?;
  }
}

/// Schreibt wie das echte und vermerkt je Schritt die offenen Zeilen, die er
/// ändert; beim Schritt [fehlerBeim] scheitert er, ohne zu schreiben. Mit
/// [ladefehlerNachSchreiben] lässt sich der Importverlauf nach dem ersten
/// geschriebenen Schritt nicht mehr lesen; mit [haltNachErstem] wartet der
/// erste Schritt nach dem Schreiben, bis es sich erfüllt.
class _Repo extends KontoimportRepository {
  _Repo(super.db, this.protokoll,
      {this.fehlerBeim, this.ladefehlerNachSchreiben = false, this.haltNachErstem});

  final List<Object> protokoll;
  final int? fehlerBeim;
  final bool ladefehlerNachSchreiben;
  final Future<void>? haltNachErstem;
  var _schritte = 0;

  @override
  Stream<List<ImportverlaufZeile>> beobachteVerlauf() => ladefehlerNachSchreiben && _schritte > 0
      ? Stream.error(StateError('Lesefehler'))
      : super.beobachteVerlauf();

  @override
  Future<void> uebertragSchreiben(Uebertragsschritt schritt,
      {required DateTime verarbeitetAm}) async {
    _schritte++;
    if (_schritte == fehlerBeim) throw StateError('Datenträger voll');
    protokoll.add({
      for (final x in schritt.aenderungen)
        if (x.seite.art == Knotenart.zeile) x.seite.id,
    });
    await super.uebertragSchreiben(schritt, verarbeitetAm: verarbeitetAm);
    if (_schritte == 1 && haltNachErstem != null) await haltNachErstem;
  }
}

typedef _App = ({AppDatenbank db, ProviderContainer container, _Lauf lauf, List<Object> protokoll});

/// Startet die App mit [vorbereiten] und öffnet den Kontoimport.
Future<_App> _start(WidgetTester tester,
    {Future<void> Function(AppDatenbank db) vorbereiten = _daten,
    int? fehlerBeim,
    bool ladefehlerNachSchreiben = false,
    Future<void>? haltNachErstem,
    AsyncValue<Belegquellen> Function()? belege}) async {
  final protokoll = <Object>[];
  final lauf = _Lauf(protokoll);
  final db = await starteApp(tester, vorbereiten: vorbereiten, ueberschreiben: [
    sicherungslaufProvider.overrideWith(() => lauf),
    kontoimportRepositoryProvider.overrideWith((ref) => _Repo(ref.watch(datenbankProvider),
        protokoll,
        fehlerBeim: fehlerBeim,
        ladefehlerNachSchreiben: ladefehlerNachSchreiben,
        haltNachErstem: haltNachErstem)),
    if (belege != null) belegquellenProvider.overrideWith((ref) => belege()),
  ]);
  await _tippe(
    tester,
    find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')),
  );
  await _tippe(tester, find.text('Kontoimport'));
  final container = ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));
  protokoll.clear();
  return (db: db, container: container, lauf: lauf, protokoll: protokoll);
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet „Überträge prüfen“; die Rückgabe sagt, ob der Aufruf zurück ist.
Future<bool Function()> _oeffne(WidgetTester tester) async {
  var zurueck = false;
  zeigeUebertraegePruefen(tester.element(find.byType(Seitenleiste))).then((_) => zurueck = true);
  await tester.pumpAndSettle();
  expect(find.byType(UebertraegeDialog), findsOneWidget);
  return () => zurueck;
}

Finder _imDialog(Finder f) => find.descendant(of: find.byType(UebertraegeDialog), matching: f);

Finder _eintrag(int zeileId) => find.byKey(ValueKey(('uebertrag', zeileId)));

Finder _imEintrag(int zeileId, Finder f) => find.descendant(of: _eintrag(zeileId), matching: f);

FilledButton _hauptknopf(WidgetTester tester) =>
    tester.widget<FilledButton>(_imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));

Future<void> _uebernimm(WidgetTester tester) =>
    _tippe(tester, _imDialog(find.widgetWithText(FilledButton, 'Übernehmen')));

Uebertragsziel? _gewaehlt(WidgetTester tester, int zeileId) => tester
    .widget<DropdownButtonFormField<Uebertragsziel>>(
        _imEintrag(zeileId, find.byType(DropdownButtonFormField<Uebertragsziel>)))
    .initialValue;

Future<void> _ziel(WidgetTester tester, int zeileId, Uebertragsziel ziel) async {
  await _tippe(tester, _imEintrag(zeileId, find.byType(DropdownButtonFormField<Uebertragsziel>)));
  await _tippe(tester, find.text(zieltext[ziel]!).last);
}

({Uebertragslage lage, Map<int, Zuordnung> alle}) _stand(ProviderContainer c) => (
      lage: c.read(uebertragslageProvider).requireValue,
      alle: c.read(einordnungProvider).requireValue,
    );

/// Die Wahl [ziel] am Eintrag [e] mit vorbelegten Pflichtfeldern.
Wahl _wahl(Uebertragslage lage, Zuordnung z, Sammeleintrag e, Uebertragsziel ziel) {
  final p = pflichtfelder(lage, z, ziel, kandidat: e.kandidat);
  return (
    ziel: ziel,
    kandidat: e.kandidat,
    gegenkonto: p.gegenkontoVorbelegt,
    kategorie: p.kategorieAusRegel,
    keinUebertragAn: ziel == Uebertragsziel.keinUebertrag ? e.zeileId : null,
  );
}

Sammeleintrag _eintragVon(List<Sammelgruppe> gruppen, int zeileId) => [
      for (final g in gruppen) ...g.eintraege,
    ].firstWhere((e) => e.zeileId == zeileId);

/// Die id der offenen Zeile mit [text] im Monat [monat], mit [tag] an diesem
/// Tag.
Future<int> _zeile(WidgetTester tester, AppDatenbank db, String text, int monat,
        {int? tag}) async =>
    [
      for (final z in (await tester.runAsync(() => db.select(db.importzeilen).get()))!)
        if (z.verwendungszweck == text &&
            z.buchungstag.month == monat &&
            (tag == null || z.buchungstag.day == tag))
          z.id,
    ].single;

/// Nimmt jeden Haken am Gruppenende weg: Ein neues Stichwort ordnet die
/// übrigen Einträge seiner Gruppe sonst schon neu ein, und sie zählten als
/// übersprungen.
Future<void> _hakenWeg(WidgetTester tester) async {
  final kaestchen = _imDialog(find.byType(Kaestchenzeile));
  // Je Kästchen frisch gelesen: Kästchen zweier Gruppen können sich einen
  // Haken teilen und denselben Titel tragen.
  for (var i = 0; i < tester.widgetList(kaestchen).length; i++) {
    final k = tester.widgetList<Kaestchenzeile>(kaestchen).elementAt(i);
    if (k.angehakt) {
      await _tippe(tester, find.descendant(of: kaestchen.at(i), matching: find.text(k.titel)));
    }
  }
  expect([
    for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))))
      if (k.angehakt) k.titel,
  ], isEmpty);
}

Future<List<ImportZeile>> _offen(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.importzeilen).get()))!;

Future<List<StichwortZeile>> _stichworte(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.stichworte).get()))!;

/// Die Texte der Hinweisbänder im Dialog.
List<String> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(_imDialog(find.byType(Hinweisband)))) b.text,
    ];

/// Die Gruppenköpfe im Dialog, von oben nach unten.
List<String> _koepfe(WidgetTester tester, Iterable<String> moeglich) => [
      for (final t in tester.widgetList<Text>(_imDialog(find.byType(Text))))
        if (t.data case final d? when moeglich.contains(d)) d,
    ];

const _mehrdeutig = 'Mehrere Umsätze passen – wähle den richtigen';

const _koepfeAlle = [
  'Von „Giro“ auf „Mastercard“ · Stichwort „Mastercard“',
  'Von „Giro“ auf „Visa“ · Stichwort „VISA Abrechnung“',
  'Von „Giro“ auf „Tagesgeld“ · Stichwort „Tagesgeld“',
  'Von „Giro“ auf „Haushaltskonto“ · Stichwort „Haushaltsgeld“ · '
      'Eingang „Gutschrift Haushaltsgeld“',
  'Von „Giro“ auf „Haushaltskonto“ · ohne Stichwort',
  'Von „Giro“ auf „Tagesgeld“ · ohne Stichwort',
  _mehrdeutig,
  _mehrdeutig,
  _mehrdeutig,
  _mehrdeutig,
  'Anderer Auszug fehlt noch · „Giro“ · Stichwort „Bausparen“',
  'Anderer Auszug fehlt noch · „Giro“ · Stichwort „Tagesgeld“',
];

/// Ein Dialograhmen zum Ausprobieren seiner Fußzeile.
Future<Future<String?>> _probedialog(WidgetTester tester,
    {String? fusshinweis, String? abbrechenText}) async {
  final formular = GlobalKey<FormState>();
  final ergebnis = showDialog<String>(
    context: tester.element(find.byType(Seitenleiste)),
    builder: (context) => abbrechenText == null
        ? Dialograhmen(
            titel: 'Probe',
            formular: formular,
            kinder: const [Text('Inhalt')],
            fusshinweis: fusshinweis,
            onSpeichern: () async => Navigator.of(context).pop('gespeichert'),
          )
        : Dialograhmen(
            titel: 'Probe',
            formular: formular,
            kinder: const [Text('Inhalt')],
            fusshinweis: fusshinweis,
            abbrechenText: abbrechenText,
            onSpeichern: () async => Navigator.of(context).pop('gespeichert'),
          ),
  );
  await tester.pumpAndSettle();
  return ergebnis;
}

void main() {
  testWidgets('Kopf und Gruppen: erst Paare, dann mehrdeutige, dann fehlende Auszüge, '
      'je der älteste Eintrag zuerst', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final gruppen = sammeldialog(lage, alle);
    expect(_imDialog(find.text(uebertraegePruefenTitel)), findsOneWidget);
    expect(_imDialog(find.text(sammeldialogKopf)), findsOneWidget);
    expect([for (final g in gruppen) g.schluessel.art], [
      for (final _ in Iterable<void>.generate(6)) Eintragsart.paar,
      for (final _ in Iterable<void>.generate(4)) Eintragsart.mehrdeutig,
      Eintragsart.andererAuszug,
      Eintragsart.andererAuszug,
    ]);
    expect(_koepfe(tester, _koepfeAlle), _koepfeAlle);
    // Der Kopf steht über der ersten Gruppe.
    expect(tester.getBottomLeft(_imDialog(find.text(sammeldialogKopf))).dy,
        lessThan(tester.getTopLeft(_imDialog(find.text(_koepfeAlle.first))).dy));

    // In der Gruppe „Haushaltsgeld“ steht der Oktober vor dem November.
    final oktober = await _zeile(tester, app.db, 'Haushaltsgeld Monat', 10);
    final november = await _zeile(tester, app.db, 'Haushaltsgeld Monat', 11);
    expect(oktober, greaterThan(november));
    expect(tester.getTopLeft(_eintrag(oktober)).dy,
        lessThan(tester.getTopLeft(_eintrag(november)).dy));
    // Links stehen die Umsätze, der Abgang zuerst.
    final e = _eintragVon(gruppen, oktober);
    final (:ab, :zu) = seitenVon(lage, (art: Knotenart.zeile, id: oktober), e.kandidat!);
    expect(tester.getTopLeft(_imEintrag(oktober, find.text(bewegungstext(lage, ab)))).dy,
        lessThan(tester.getTopLeft(_imEintrag(oktober, find.text(bewegungstext(lage, zu)))).dy));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Gruppenköpfe wörtlich: mit und ohne Stichwort, mit Eingang, anderer Auszug, '
      'mehrdeutig', (tester) async {
    await _start(tester);
    await _oeffne(tester);
    expect(
        _imDialog(find.text('Von „Giro“ auf „Tagesgeld“ · Stichwort „Tagesgeld“')), findsOneWidget);
    expect(_imDialog(find.text('Von „Giro“ auf „Haushaltskonto“ · ohne Stichwort')),
        findsOneWidget);
    expect(
        _imDialog(find.text('Von „Giro“ auf „Haushaltskonto“ · Stichwort „Haushaltsgeld“ · '
            'Eingang „Gutschrift Haushaltsgeld“')),
        findsOneWidget);
    expect(_imDialog(find.text('Anderer Auszug fehlt noch · „Giro“ · Stichwort „Bausparen“')),
        findsOneWidget);
    expect(_imDialog(find.text(_mehrdeutig)), findsNWidgets(4));
    final kopf = tester.widget<Text>(_imDialog(find.text(_koepfeAlle.first)));
    final theme = Theme.of(tester.element(find.byType(UebertraegeDialog)));
    expect(kopf.style?.fontSize, theme.textTheme.titleSmall?.fontSize);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('vorgewählter Eintrag mit und ohne Hinweis zur Vorwahl; der Hinweis geht mit '
      'der Wahl', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final gruppen = sammeldialog(lage, alle);
    final karte = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 9);
    final september = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 9);
    final oktober = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 10);

    final k = _eintragVon(gruppen, karte);
    expect((k.vorwahl, k.vorwahlNurNachBetrag), (Uebertragsziel.umschichten, false));
    expect(_gewaehlt(tester, karte), Uebertragsziel.umschichten);
    final wirkung = wirkungszeile(lage, alle[karte]!, _wahl(lage, alle[karte]!, k, k.vorwahl!))!;
    expect(_imEintrag(karte, find.text(wirkungssatz(lage, wirkung))), findsOneWidget);
    expect(_imEintrag(karte, find.text(vorwahlPruefenText)), findsNothing);

    for (final id in [september, oktober]) {
      final e = _eintragVon(gruppen, id);
      expect((e.vorwahl, e.vorwahlNurNachBetrag), (Uebertragsziel.sparrate, true));
      expect(_gewaehlt(tester, id), Uebertragsziel.sparrate);
      expect(_imEintrag(id, find.text(vorwahlPruefenText)), findsOneWidget);
    }
    final w = tester.widget<Text>(_imEintrag(september, find.text(vorwahlPruefenText)));
    expect(w.style?.fontSize, 12);
    expect(w.style?.color, AppFarben.textSekundaer);

    await _ziel(tester, september, Uebertragsziel.umschichten);
    expect(_gewaehlt(tester, september), Uebertragsziel.umschichten);
    expect(_imEintrag(september, find.text(vorwahlPruefenText)), findsNothing);
    expect(_imEintrag(oktober, find.text(vorwahlPruefenText)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ohne Vorwahl steht je Eintrag sein Satz', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final gruppen = sammeldialog(lage, alle);
    for (final (text, monat, tag, satz) in <(String, int, int?, Hinweissatz)>[
      ('Mastercard Abrechnung', 8, null, Hinweissatz.einzelnerGleicherBetrag),
      ('Dauerauftrag Sparen Tagesgeld', 11, 20, Hinweissatz.andererAuszugFehlt),
      ('Ueberweisung Tom', 11, null, Hinweissatz.unsicher),
      ('Ueberweisung A', 11, null, Hinweissatz.nichtEindeutig),
      ('Bausparen Rate November', 11, null, Hinweissatz.andererAuszugFehlt),
    ]) {
      final id = await _zeile(tester, app.db, text, monat, tag: tag);
      final e = _eintragVon(gruppen, id);
      expect((e.vorwahl, e.satz), (null, satz), reason: text);
      expect(_gewaehlt(tester, id), isNull, reason: text);
      expect(_imEintrag(id, find.text(hinweissatztext(satz))), findsOneWidget, reason: text);
      expect(_imEintrag(id, find.text('Bitte wählen')), findsWidgets, reason: text);
    }
    // Der Betrag von 500 € kommt in der Gruppe „Tagesgeld“ nur einmal vor.
    final einmal = [
      for (final e in gruppen.expand((g) => g.eintraege))
        if (e.satz == Hinweissatz.betragEinmalInGruppe) e.zeileId,
    ].single;
    expect(_imEintrag(einmal, find.text(hinweissatztext(Hinweissatz.betragEinmalInGruppe))),
        findsOneWidget);
    // Mehrdeutig: „Passt zu“ über „Ziel“, beide Pflicht.
    final a = await _zeile(tester, app.db, 'Ueberweisung A', 11);
    expect(_imEintrag(a, find.widgetWithText(DropdownButtonFormField<Knoten>, 'Passt zu')),
        findsOneWidget);
    expect(
        tester.getTopLeft(_imEintrag(a, find.byType(DropdownButtonFormField<Knoten>))).dy,
        lessThan(tester
            .getTopLeft(_imEintrag(a, find.byType(DropdownButtonFormField<Uebertragsziel>)))
            .dy));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Pflichtfeld Kategorie der Sparrate: leer mit Hinweis, der Eintrag zählt als '
      'ohne Wahl', (tester) async {
    final app = await _start(tester, vorbereiten: _eineGruppe);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Ueberweisung Ruecklage', 11);
    await _ziel(tester, id, Uebertragsziel.sparrate);
    expect(_imEintrag(id, find.text('Kategorie der Sparrate')), findsOneWidget);
    expect(_imEintrag(id, find.text(kategorieWaehlenText)), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNull);
    expect(_imDialog(find.text(ohneWahlText)), findsOneWidget);

    await _tippe(tester, _imEintrag(id, find.byType(DropdownButtonFormField<String>)));
    await _tippe(tester, find.text('Sparen & Vorsorge').last);
    final (:lage, :alle) = _stand(app.container);
    final e = _eintragVon(sammeldialog(lage, alle), id);
    final w = (
      ziel: Uebertragsziel.sparrate,
      kandidat: e.kandidat,
      gegenkonto: null,
      kategorie: 'Sparen & Vorsorge',
      keinUebertragAn: null,
    );
    expect(_imEintrag(id, find.text(kategorieWaehlenText)), findsNothing);
    expect(_imEintrag(id, find.text(wirkungssatz(lage, wirkungszeile(lage, alle[id]!, w)!))),
        findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(_imDialog(find.text(ohneWahlText)), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Pflichtfeld Gegenkonto beim fehlenden Auszug: leer mit Hinweis, dann die '
      'Wirkung', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 11, tag: 20);
    await _ziel(tester, id, Uebertragsziel.sparrate);
    final feld = tester.widget<Gegenkontofeld>(_imEintrag(id, find.byType(Gegenkontofeld)));
    expect(feld.wert, isNull);
    expect([for (final k in feld.angebot.konten) k.name], ['Tagesgeld']);
    expect(_imEintrag(id, find.text(kontoWaehlenText)), findsOneWidget);
    // Statt der Wirkung steht nur der Hinweis des leeren Felds.
    expect(_imEintrag(id, find.textContaining('Sparrate')), findsWidgets);
    final (:lage, :alle) = _stand(app.container);
    final e = _eintragVon(sammeldialog(lage, alle), id);
    final w = _wahl(lage, alle[id]!, e, Uebertragsziel.sparrate);
    expect(wirkungszeile(lage, alle[id]!, w), isNull);

    await _tippe(tester, _imEintrag(id, find.byType(Gegenkontofeld)));
    await _tippe(tester, find.text('Tagesgeld').last);
    final mit = (
      ziel: w.ziel,
      kandidat: null,
      gegenkonto: feld.angebot.konten.single.id,
      kategorie: w.kategorie,
      keinUebertragAn: null,
    );
    expect(_imEintrag(id, find.text(kontoWaehlenText)), findsNothing);
    expect(_imEintrag(id, find.text(wirkungssatz(lage, wirkungszeile(lage, alle[id]!, mit)!))),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kästchen am Gruppenende: je Text eines, Abgang zuerst, vorgewählt oder leer mit '
      'Grund', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final gruppen = sammeldialog(lage, alle);
    final september = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 9);
    final oktober = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 10);
    final g = gruppen.firstWhere((g) => g.eintraege.any((e) => e.zeileId == september));

    void pruefe(Map<int, Wahl> wahlen) {
      final erwartet = kaestchenAmGruppenende(lage, alle, g, wahlen);
      final titel = {for (final gk in erwartet) kaestchenTitel(lage, gk.erstes)};
      final gezeigt = [
        for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))))
          if (titel.contains(k.titel)) k,
      ];
      expect([for (final k in gezeigt) (k.titel, k.satz, k.angehakt)], [
        for (final gk in erwartet)
          (
            kaestchenTitel(lage, gk.erstes),
            kaestchenUntertitel(lage, mitGruppe(gk), angehakt: gk.vorgewaehlt),
            gk.vorgewaehlt,
          ),
      ]);
    }

    Map<int, Wahl> wahlen(Uebertragsziel ziel) => {
          for (final e in g.eintraege)
            if (e.vorwahl != null) e.zeileId: _wahl(lage, alle[e.zeileId]!, e, ziel),
        };

    // Zwei Einträge, aber je Banktext ein Kästchen; der Abgang zuerst.
    final vorher = kaestchenAmGruppenende(lage, alle, g, wahlen(Uebertragsziel.sparrate));
    expect([for (final gk in vorher) (gk.erstes.art, gk.vorgewaehlt, '${gk.eintraege}')], [
      (Kaestchenart.neuesStichwortAbgang, true, '${[september, oktober]}'),
      (Kaestchenart.neuesStichwortZugang, true, '${[september, oktober]}'),
    ]);
    pruefe(wahlen(Uebertragsziel.sparrate));

    await _ziel(tester, september, Uebertragsziel.umschichten);
    await _ziel(tester, oktober, Uebertragsziel.umschichten);
    final nachher = kaestchenAmGruppenende(lage, alle, g, wahlen(Uebertragsziel.umschichten));
    expect([for (final gk in nachher) (gk.erstes.art, gk.vorgewaehlt, gk.grund != null)], [
      (Kaestchenart.neuesStichwortAbgang, false, true),
      (Kaestchenart.neuesStichwortZugang, true, false),
    ]);
    pruefe(wahlen(Uebertragsziel.umschichten));
    // Die Kästchen stehen unter dem letzten Eintrag der Gruppe.
    final letzter = g.eintraege.last.zeileId;
    expect(
        tester.getTopLeft(_imDialog(find.text(kaestchenTitel(lage, nachher.first.erstes)))).dy,
        greaterThan(tester.getBottomLeft(_eintrag(letzter)).dy));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Fußhinweis links neben den Knöpfen; Übernehmen frei, sobald ein Eintrag '
      'vollständig ist, gesperrt ohne Wahl', (tester) async {
    final app = await _start(tester, vorbereiten: _eineGruppe);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Ueberweisung Ruecklage', 11);
    expect(_gewaehlt(tester, id), isNull);
    expect(_hauptknopf(tester).onPressed, isNull);
    final hinweis = _imDialog(find.text(ohneWahlText));
    expect(hinweis, findsOneWidget);
    final abbrechen = _imDialog(find.text('Abbrechen'));
    expect(tester.getTopRight(hinweis).dx, lessThan(tester.getTopLeft(abbrechen).dx));
    expect((tester.getCenter(hinweis).dy - tester.getCenter(abbrechen).dy).abs(), lessThan(20));

    await _ziel(tester, id, Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(_imDialog(find.text(ohneWahlText)), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Übernehmen legt genau eine Sicherung vor dem ersten Schreiben an und wendet in '
      'der Reihenfolge der Tage an', (tester) async {
    final app = await _start(tester);
    final zu = await _oeffne(tester);
    final karten = [
      for (final m in [9, 10, 11]) await _zeile(tester, app.db, 'Ausgleich Kartenkonto', m),
    ];
    final sparen = [
      for (final m in [9, 10]) await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', m),
    ];
    final gutschriften = [
      for (final m in [9, 10]) await _zeile(tester, app.db, 'Gutschrift Sparen', m),
    ];
    await _hakenWeg(tester);
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(zu(), isTrue);
    expect(find.byType(SnackBar), findsNothing);
    expect(app.protokoll, [
      'Sicherung',
      {karten[0]},
      {sparen[0], gutschriften[0]},
      {karten[1]},
      {sparen[1], gutschriften[1]},
      {karten[2]},
    ]);
    final offen = {for (final z in await _offen(tester, app.db)) z.id};
    expect(offen.intersection({...karten, ...sparen, ...gutschriften}), isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('scheitert die Sicherung, wird nichts geschrieben; Wahlen und Haken bleiben',
      (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    app.lauf.antworten.addAll([null, Exception('Ordner fehlt')]);
    final september = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 9);
    final ruecklage = await _zeile(tester, app.db, 'Ueberweisung Ruecklage', 11);
    await _ziel(tester, ruecklage, Uebertragsziel.umschichten);
    final (:lage, :alle) = _stand(app.container);
    final g = sammeldialog(lage, alle)
        .firstWhere((g) => g.eintraege.any((e) => e.zeileId == september));
    final abgang = kaestchenTitel(lage, kaestchenAmGruppenende(lage, alle, g, {
      for (final e in g.eintraege)
        if (e.vorwahl != null) e.zeileId: _wahl(lage, alle[e.zeileId]!, e, e.vorwahl!),
    }).first.erstes);
    await _tippe(tester, _imDialog(find.text(abgang)));
    bool angehakt() => tester
        .widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)))
        .firstWhere((k) => k.titel == abgang)
        .angehakt;
    expect(angehakt(), isFalse);
    final vorher = await _offen(tester, app.db);
    final stichworte = await _stichworte(tester, app.db);

    for (var versuch = 0; versuch < 2; versuch++) {
      await _uebernimm(tester);
      expect(find.byType(UebertraegeDialog), findsOneWidget);
      expect(_imDialog(find.text(sicherungFehltText)), findsOneWidget);
      expect(app.protokoll, ['Sicherung']);
      app.protokoll.clear();
      expect(await _offen(tester, app.db), vorher);
      expect(await _stichworte(tester, app.db), stichworte);
      expect(_gewaehlt(tester, ruecklage), Uebertragsziel.umschichten);
      expect(angehakt(), isFalse);
      expect(_hauptknopf(tester).onPressed, isNotNull);
      expect(_imDialog(find.text('Abbrechen')), findsOneWidget);
    }
    final fehler = tester.widget<Text>(_imDialog(find.text(sicherungFehltText)));
    expect(fehler.style?.color, AppFarben.statusKritisch);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Geändertes wird übersprungen: der Dialog bleibt mit Band in der Mehrzahl und '
      'den übrigen Gruppen', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final gutschriften = [
      for (final m in [9, 10]) await _zeile(tester, app.db, 'Gutschrift Sparen', m),
    ];
    final karten = [
      for (final m in [9, 10, 11]) await _zeile(tester, app.db, 'Ausgleich Kartenkonto', m),
    ];
    app.lauf.beimSichern = () =>
        (app.db.delete(app.db.importzeilen)..where((z) => z.id.isIn(gutschriften))).go();
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(app.protokoll, ['Sicherung', {karten[0]}, {karten[1]}, {karten[2]}]);
    expect(_baender(tester), contains(uebersprungenText(2)));
    expect(
        uebersprungenText(2),
        '2 Einträge wurden nicht übernommen, weil frühere Schritte sie verändert haben – '
        'prüfe sie und übernimm sie dann.');
    // Das Band steht gleich unter dem Kopf.
    final band = _imDialog(find.byWidgetPredicate(
        (w) => w is Hinweisband && w.text == uebersprungenText(2)));
    expect(tester.getTopLeft(band).dy,
        greaterThan(tester.getBottomLeft(_imDialog(find.text(sammeldialogKopf))).dy));
    final (:lage, :alle) = _stand(app.container);
    final koepfe = [for (final g in sammeldialog(lage, alle)) gruppenkopf(lage, g)];
    expect(_koepfe(tester, koepfe), koepfe);
    expect(koepfe, isNot(contains('Von „Giro“ auf „Visa“ · Stichwort „VISA Abrechnung“')));
    expect(tester.getTopLeft(band).dy,
        lessThan(tester.getTopLeft(_imDialog(find.text(koepfe.first))).dy));
    expect(_imDialog(find.text(schliessenText)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein übersprungener Eintrag steht in der Einzahl', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final gutschrift = await _zeile(tester, app.db, 'Gutschrift Sparen', 10);
    app.lauf.beimSichern =
        () => (app.db.delete(app.db.importzeilen)..where((z) => z.id.equals(gutschrift))).go();
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(_baender(tester), contains(uebersprungenText(1)));
    expect(
        uebersprungenText(1),
        '1 Eintrag wurde nicht übernommen, weil ein früherer Schritt ihn verändert hat – '
        'prüfe ihn und übernimm ihn dann.');
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Einträge ohne Wahl bleiben still liegen und zählen nicht als übersprungen',
      (tester) async {
    final app = await _start(tester);
    final zu = await _oeffne(tester);
    final a = await _zeile(tester, app.db, 'Ueberweisung A', 11);
    final tom = await _zeile(tester, app.db, 'Gutschrift Tom', 11);
    // Beide Einträge ändern sich, tragen aber keine Wahl.
    app.lauf.beimSichern =
        () => (app.db.delete(app.db.importzeilen)..where((z) => z.id.isIn([a, tom]))).go();
    await _hakenWeg(tester);
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(zu(), isTrue);
    expect(app.protokoll.whereType<Set<int>>(), hasLength(5));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('zwei mehrdeutige Einträge mit demselben Umsatz: der zweite wird übersprungen, '
      'ohne Fehler im Aufbau, und zeigt danach die leere Auswahl', (tester) async {
    final halt = Completer<void>();
    final app =
        await _start(tester, vorbereiten: _fuenfMehrdeutige, haltNachErstem: halt.future);
    await _oeffne(tester);
    final eins = await _zeile(tester, app.db, 'Ueberweisung Eins', 11);
    final zwei = await _zeile(tester, app.db, 'Ueberweisung Zwei', 11);
    final a = await _zeile(tester, app.db, 'Gutschrift A', 11);
    final (:lage, :alle) = _stand(app.container);
    expect([for (final z in alle.values) z.halt], [for (var i = 0; i < 5; i++) Halt.mehrdeutig]);
    final umsatzA = (art: Knotenart.zeile, id: a);
    for (final id in [eins, zwei]) {
      await _passtZu(tester, lage, id, umsatzA);
      await _ziel(tester, id, Uebertragsziel.umschichten);
      expect((_passtZuGewaehlt(tester, id), _gewaehlt(tester, id)),
          (umsatzA, Uebertragsziel.umschichten));
    }
    await _hakenWeg(tester);
    // Der erste Eintrag ist geschrieben, das Anwenden läuft noch: Der Dialog
    // baut sich mit dem neuen Stand auf, ohne Fehler.
    await _uebernimm(tester);
    expect(tester.takeException(), isNull);
    expect(_stand(app.container).alle.containsKey(a), isFalse);
    expect(_passtZuGewaehlt(tester, zwei), isNull);
    halt.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(_baender(tester), contains(uebersprungenText(1)));
    expect(app.protokoll.whereType<Set<int>>(), [
      {eins, a},
    ]);
    final offen = {for (final z in await _offen(tester, app.db)) z.id};
    expect(offen, isNot(contains(eins)));
    expect(offen, contains(zwei));
    expect((_passtZuGewaehlt(tester, zwei), _gewaehlt(tester, zwei)), (null, null));
    expect(_imDialog(find.text(schliessenText)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  for (final vollstaendig in [false, true]) {
    testWidgets(
        vollstaendig
            ? 'bucht ein früherer Eintrag die Zeile eines Eintrags mit vollständiger Wahl mit, '
                'zählt er als übersprungen'
            : 'bucht ein früherer Eintrag die Zeile eines Eintrags mit unvollständiger Wahl mit, '
                'bleibt er still liegen und der Dialog schließt', (tester) async {
      final app = await _start(tester, vorbereiten: _dreiMehrdeutige);
      final zu = await _oeffne(tester);
      final ab = await _zeile(tester, app.db, 'Ueberweisung Ruecklage', 11);
      final tagesgeld = await _zeile(tester, app.db, 'Gutschrift Tagesgeld', 11);
      final depot = await _zeile(tester, app.db, 'Gutschrift Depot', 11);
      final (:lage, :alle) = _stand(app.container);
      expect([for (final id in [ab, tagesgeld, depot]) alle[id]!.halt],
          [Halt.mehrdeutig, Halt.mehrdeutig, Halt.mehrdeutig]);
      final umsatzTagesgeld = (art: Knotenart.zeile, id: tagesgeld);
      final umsatzAb = (art: Knotenart.zeile, id: ab);
      await _passtZu(tester, lage, ab, umsatzTagesgeld);
      await _ziel(tester, ab, Uebertragsziel.umschichten);
      expect((_passtZuGewaehlt(tester, ab), _gewaehlt(tester, ab)),
          (umsatzTagesgeld, Uebertragsziel.umschichten));
      // Am Tagesgeld nur das Ziel, oder dazu der passende Umsatz.
      if (vollstaendig) await _passtZu(tester, lage, tagesgeld, umsatzAb);
      await _ziel(tester, tagesgeld, Uebertragsziel.umschichten);
      expect((_passtZuGewaehlt(tester, tagesgeld), _gewaehlt(tester, tagesgeld)),
          (vollstaendig ? umsatzAb : null, Uebertragsziel.umschichten));
      expect(_gewaehlt(tester, depot), isNull);
      await _hakenWeg(tester);
      await _uebernimm(tester);
      expect(app.protokoll.whereType<Set<int>>(), [
        {ab, tagesgeld},
      ]);
      if (vollstaendig) {
        expect(find.byType(UebertraegeDialog), findsOneWidget);
        expect(_baender(tester), contains(uebersprungenText(1)));
      } else {
        expect(find.byType(UebertraegeDialog), findsNothing);
        expect(zu(), isTrue);
        expect(find.text(uebersprungenText(1)), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  testWidgets('verschwindet der gewählte Umsatz eines mehrdeutigen Eintrags, gilt er als nicht '
      'gewählt und das Ziel ist verworfen', (tester) async {
    final app = await _start(tester, vorbereiten: _fuenfMehrdeutige);
    await _oeffne(tester);
    final zwei = await _zeile(tester, app.db, 'Ueberweisung Zwei', 11);
    final a = await _zeile(tester, app.db, 'Gutschrift A', 11);
    final (:lage, alle: _) = _stand(app.container);
    final umsatzA = (art: Knotenart.zeile, id: a);
    await _passtZu(tester, lage, zwei, umsatzA);
    await _ziel(tester, zwei, Uebertragsziel.umschichten);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await tester.runAsync(
        () => (app.db.delete(app.db.importzeilen)..where((z) => z.id.equals(a))).go());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_stand(app.container).alle[zwei]!.halt, Halt.mehrdeutig);
    expect((_passtZuGewaehlt(tester, zwei), _gewaehlt(tester, zwei)), (null, null));
    expect(_hauptknopf(tester).onPressed, isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein Stichwort, zwei Zielkonten: jede Gruppe hat ihren eigenen Haken, keiner ist '
      'vorgewählt, und es wird nur das angehakte geschrieben', (tester) async {
    final app = await _start(tester, vorbereiten: _zweiZielkonten);
    await _oeffne(tester);
    final zumTagesgeld = await _zeile(tester, app.db, 'Umbuchung', 11, tag: 5);
    final zumDepot = await _zeile(tester, app.db, 'Umbuchung', 11, tag: 12);
    final (:lage, :alle) = _stand(app.container);
    final konto = {for (final k in lage.konten) k.name: k.id};
    final gruppen = sammeldialog(lage, alle);
    expect(gruppen, hasLength(2));
    for (final id in [zumTagesgeld, zumDepot]) {
      await _ziel(tester, id, Uebertragsziel.umschichten);
    }
    // Je Gruppe das Kästchen der Abgangsseite: gleiche Art, gleicher Text,
    // gleiches Ziel – aber ein anderes Konto für dasselbe Stichwort.
    final abgaenge = [
      for (final g in gruppen)
        kaestchenAmGruppenende(lage, alle, g, {
          for (final e in g.eintraege)
            e.zeileId: _wahl(lage, alle[e.zeileId]!, e, Uebertragsziel.umschichten),
        }).firstWhere((gk) => gk.erstes.stichwort?.ersetztId != null),
    ];
    expect({for (final gk in abgaenge) (gk.erstes.art, gk.erstes.anzeigetext, gk.ziel)},
        hasLength(1));
    expect([for (final gk in abgaenge) gk.erstes.stichwort!.gegenkontoId],
        [konto['Tagesgeld'], konto['Depot']]);
    final titel = [for (final gk in abgaenge) kaestchenTitel(lage, gk.erstes)];
    final zugang = [
      for (final g in gruppen)
        kaestchenAmGruppenende(lage, alle, g, {
          for (final e in g.eintraege)
            e.zeileId: _wahl(lage, alle[e.zeileId]!, e, Uebertragsziel.umschichten),
        }).firstWhere((gk) => gk.erstes.art == Kaestchenart.neuesStichwortZugang),
    ];
    // Die Kästchen der Zugangsseite schreiben dasselbe Stichwort.
    expect(zugang.first.erstes.stichwort, zugang.last.erstes.stichwort);

    List<bool> angehakt(String t) => [
          for (final k in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))))
            if (k.titel == t) k.angehakt,
        ];
    expect([for (final t in titel) angehakt(t)], [
      [false],
      [false],
    ]);
    await _tippe(tester, _imDialog(find.text(titel.last)));
    expect([for (final t in titel) angehakt(t)], [
      [false],
      [true],
    ]);
    await _tippe(tester, _imDialog(find.text(titel.first)));
    expect([for (final t in titel) angehakt(t)], [
      [true],
      [false],
    ]);
    // Wer dasselbe schreibt, teilt den Haken wie bisher.
    final zugangstitel = kaestchenTitel(lage, zugang.first.erstes);
    final vorher = angehakt(zugangstitel);
    expect(vorher, hasLength(2));
    expect(vorher.toSet(), hasLength(1));
    await _tippe(tester, _imDialog(find.text(zugangstitel)).first);
    expect(angehakt(zugangstitel), [!vorher.first, !vorher.first]);

    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    final umbuchung =
        (await _stichworte(tester, app.db)).where((s) => s.stichwort == 'Umbuchung').single;
    expect(umbuchung.gegenkontoId, konto['Tagesgeld']);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  for (final haken in [true, false]) {
    testWidgets(
        haken
            ? 'ein von zwei Gruppen geteilter, angehakter Haken schreibt sein Stichwort genau '
                'einmal; den Eintrag, den es neu einordnet, überspringt der Dialog'
            : 'ein von zwei Gruppen geteilter, abgehakter Haken schreibt kein Stichwort',
        (tester) async {
      final app = await _start(tester, vorbereiten: _zweiZielkonten);
      await _oeffne(tester);
      final zumTagesgeld = await _zeile(tester, app.db, 'Umbuchung', 11, tag: 5);
      final zumDepot = await _zeile(tester, app.db, 'Umbuchung', 11, tag: 12);
      final gutschriftTagesgeld = await _zeile(tester, app.db, 'Gutschrift', 11, tag: 6);
      final gutschriftDepot = await _zeile(tester, app.db, 'Gutschrift', 11, tag: 13);
      final (:lage, :alle) = _stand(app.container);
      final giro = lage.konten.firstWhere((k) => k.name == 'Giro').id;
      final gruppen = sammeldialog(lage, alle);
      expect(gruppen, hasLength(2));
      for (final id in [zumTagesgeld, zumDepot]) {
        await _ziel(tester, id, Uebertragsziel.umschichten);
      }
      final zugang = [
        for (final g in gruppen)
          kaestchenAmGruppenende(lage, alle, g, {
            for (final e in g.eintraege)
              e.zeileId: _wahl(lage, alle[e.zeileId]!, e, Uebertragsziel.umschichten),
          }).firstWhere((gk) => gk.erstes.art == Kaestchenart.neuesStichwortZugang),
      ];
      expect(zugang.first.erstes.stichwort, zugang.last.erstes.stichwort);
      expect(zugang.first.erstes.stichwort!.stichwort, 'Gutschrift');
      final zugangstitel = kaestchenTitel(lage, zugang.first.erstes);

      Map<String, List<bool>> angehakt() {
        final je = <String, List<bool>>{};
        for (final k
            in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)))) {
          je.putIfAbsent(k.titel, () => []).add(k.angehakt);
        }
        return je;
      }

      if (angehakt()[zugangstitel]!.first != haken) {
        await _tippe(tester, _imDialog(find.text(zugangstitel)).first);
      }
      // Nur das geteilte Kästchen der Zugangsseite trägt einen Haken.
      expect(angehakt(), {
        for (final MapEntry(key: t, value: h) in angehakt().entries)
          t: t == zugangstitel ? [haken, haken] : [for (final _ in h) false],
      });
      expect(angehakt()[zugangstitel], [haken, haken]);

      await _uebernimm(tester);
      if (haken) {
        // Das neue Stichwort ordnet die Gutschrift aufs Depot schon selbst
        // ein: Der zweite Eintrag zählt als übersprungen und schreibt nichts.
        expect(app.protokoll.whereType<Set<int>>(), [
          {zumTagesgeld, gutschriftTagesgeld},
        ]);
        expect(_baender(tester), contains(uebersprungenText(1)));
      } else {
        expect(find.byType(UebertraegeDialog), findsNothing);
        expect(app.protokoll.whereType<Set<int>>(), [
          {zumTagesgeld, gutschriftTagesgeld},
          {zumDepot, gutschriftDepot},
        ]);
      }
      final gutschrift = [
        for (final s in await _stichworte(tester, app.db))
          if (s.stichwort == 'Gutschrift') s.gegenkontoId,
      ];
      expect(gutschrift, haken ? [giro] : isEmpty);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  testWidgets('zwei geteilte Haken laufen auseinander: keiner ist angehakt, keiner schreibt',
      (tester) async {
    // Giro und Haushaltskonto sparen mit demselben Text aufs Tagesgeld: zwei
    // Gruppen, deren Kästchen der Abgangsseite dasselbe Stichwort anlegen.
    final app = await _start(tester, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      final giro = (await db.select(db.konten).getSingle()).id;
      await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
        name: const Value('Giro'),
        anfangsstand: const Value(2000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
      ));
      Future<int> konto(String name, String art, int position) =>
          db.into(db.konten).insert(KontenCompanion.insert(
                name: name,
                art: art,
                anfangsstand: const Value(0),
                anfangsstandAm: Value(_tag(2026, 1, 1)),
                position: Value(position),
              ));
      final haushalt = await konto('Haushaltskonto', kontoartGemeinschaftskonto, 2);
      final tagesgeld = await konto('Tagesgeld', kontoartTagesgeld, 3);
      for (final (text, betrag, tag, k) in [
        ('Sparrate Tagesgeld', -300.0, 5, giro),
        ('Gutschrift Giro', 300.0, 6, tagesgeld),
        ('Sparrate Tagesgeld', -200.0, 12, haushalt),
        ('Gutschrift Haushalt', 200.0, 13, tagesgeld),
      ]) {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, tag),
              verwendungszweck: text,
              betrag: betrag,
              kontoId: Value(k),
            ));
      }
    });
    await _oeffne(tester);
    final vomGiro = await _zeile(tester, app.db, 'Sparrate Tagesgeld', 11, tag: 5);
    final vomHaushalt = await _zeile(tester, app.db, 'Sparrate Tagesgeld', 11, tag: 12);
    final (:lage, :alle) = _stand(app.container);
    expect(sammeldialog(lage, alle), hasLength(2));
    Future<void> kategorie(int id, String k) async {
      await _tippe(tester, _imEintrag(id, find.byType(DropdownButtonFormField<String>)));
      await _tippe(tester, find.text(k).last);
    }

    for (final id in [vomGiro, vomHaushalt]) {
      await _ziel(tester, id, Uebertragsziel.sparrate);
      await kategorie(id, 'Sparen & Vorsorge');
    }
    List<Kaestchenzeile> sparrate() => [
          for (final k
              in tester.widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile))))
            if (k.titel.contains('Sparrate')) k,
        ];
    expect(sparrate(), hasLength(2));
    final titel = sparrate().first.titel;
    expect(sparrate().last.titel, titel);
    // Gleicher Inhalt: Ein Haken gilt für beide Gruppen.
    if (!sparrate().first.angehakt) {
      await _tippe(tester, _imDialog(find.text(titel)).first);
    }
    expect([for (final k in sparrate()) k.angehakt], [true, true]);
    // In der zweiten Gruppe schreibt das Kästchen danach eine andere Kategorie;
    // Art, Text und Ziel bleiben gleich.
    await kategorie(vomHaushalt, 'Freizeit & Urlaub');
    expect(sparrate(), hasLength(2));
    expect(sparrate().first.titel, titel);
    expect(sparrate().last.titel, isNot(titel));
    expect([for (final k in sparrate()) k.angehakt], [false, false]);

    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(app.protokoll.whereType<Set<int>>(), hasLength(2));
    expect(
        (await _stichworte(tester, app.db)).where((s) => s.stichwort.contains('Sparrate')),
        isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein abgehaktes Kästchen bleibt abgehakt, wenn sich die Kategorie der Sparrate '
      'ändert', (tester) async {
    final app = await _start(tester, vorbereiten: _eineGruppe);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Ueberweisung Ruecklage', 11);
    await _ziel(tester, id, Uebertragsziel.sparrate);
    Future<void> kategorie(String k) async {
      await _tippe(tester, _imEintrag(id, find.byType(DropdownButtonFormField<String>)));
      await _tippe(tester, find.text(k).last);
    }

    Kaestchenzeile abgang() => tester
        .widgetList<Kaestchenzeile>(_imDialog(find.byType(Kaestchenzeile)))
        .firstWhere((k) => k.titel.contains('Sparrate'));
    await kategorie('Sparen & Vorsorge');
    final vorher = abgang();
    expect(vorher.angehakt, isTrue);
    await _tippe(tester, _imDialog(find.text(vorher.titel)));
    expect(abgang().angehakt, isFalse);
    await kategorie('Freizeit & Urlaub');
    expect(abgang().titel, isNot(vorher.titel));
    expect(abgang().angehakt, isFalse);

    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect((await _stichworte(tester, app.db)).where((s) => s.stichwort.contains('Ruecklage')),
        isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kein Übertrag an einem Paar zweier offener Zeilen merkt nur die Zeile des '
      'Eintrags', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 9);
    final andere = await _zeile(tester, app.db, 'Gutschrift Sparen', 9);
    await _ziel(tester, id, Uebertragsziel.keinUebertrag);
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    final zeilen = {for (final z in await _offen(tester, app.db)) z.id: z.gegenkontoManuell};
    expect((zeilen[id], zeilen[andere]), (gegenkontoKeines, null));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('erster Eintrag einer Gruppe übersprungen: das angehakte Kästchen legt der '
      'nächste an, genau einmal', (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final september = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 9);
    final oktober = await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', 10);
    final gutschrift = await _zeile(tester, app.db, 'Gutschrift Sparen', 9);
    final g = sammeldialog(lage, alle)
        .firstWhere((g) => g.eintraege.any((e) => e.zeileId == september));
    final kaestchen = kaestchenAmGruppenende(lage, alle, g, {
      for (final e in g.eintraege)
        if (e.vorwahl != null) e.zeileId: _wahl(lage, alle[e.zeileId]!, e, e.vorwahl!),
    });
    expect([for (final gk in kaestchen) gk.vorgewaehlt], [true, true]);
    final regeln = {
      for (final gk in kaestchen) (gk.erstes.stichwort!.stichwort, gk.erstes.stichwort!.kategorie),
    };
    // Das Stichwort des Abgangs trägt die Kategorie der Sparrate.
    expect(regeln, contains(('Dauerauftrag Sparen Tagesgeld', 'Sparen & Vorsorge')));
    expect({for (final (wort, _) in regeln) wort},
        {'Dauerauftrag Sparen Tagesgeld', 'Gutschrift Sparen'});
    final woerter = {for (final (wort, _) in regeln) wort};
    app.lauf.beimSichern =
        () => (app.db.delete(app.db.importzeilen)..where((z) => z.id.equals(gutschrift))).go();
    await _uebernimm(tester);
    expect(_baender(tester), contains(uebersprungenText(1)));
    final offen = {for (final z in await _offen(tester, app.db)) z.id};
    expect(offen, contains(september));
    expect(offen, isNot(contains(oktober)));
    final neu = [
      for (final s in await _stichworte(tester, app.db))
        if (woerter.contains(s.stichwort)) (s.stichwort, s.kategorie),
    ];
    expect(neu, unorderedEquals(regeln));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kreditkarte vor ihrem Anfangsdatum: Hinweis am Ende des Eintrags unter dem Satz',
      (tester) async {
    final app = await _start(tester);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Mastercard Abrechnung', 8);
    final (:lage, :alle) = _stand(app.container);
    final e = _eintragVon(sammeldialog(lage, alle), id);
    expect(kreditkarteVorAnfang(lage, id, e.kandidat!), isNotNull);
    final band = _imEintrag(id, find.byType(Hinweisband));
    expect(tester.widget<Hinweisband>(band).text, kreditkartentext('Mastercard'));
    final satz = _imEintrag(id, find.text(hinweissatztext(e.satz!)));
    expect(tester.getTopLeft(band).dy, greaterThanOrEqualTo(tester.getBottomLeft(satz).dy));
    // Das Band reicht über die ganze Breite des Eintrags.
    expect(tester.getSize(band).width, tester.getSize(_eintrag(id)).width);
    // Andere Einträge haben keinen Hinweis zur Kreditkarte.
    final karte = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 9);
    expect(_imEintrag(karte, find.byType(Hinweisband)), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Fehler beim dritten Eintrag: zwei bleiben angewendet, der Dialog zeigt den Rest',
      (tester) async {
    final app = await _start(tester, fehlerBeim: 3);
    await _oeffne(tester);
    final karten = [
      for (final m in [9, 10, 11]) await _zeile(tester, app.db, 'Ausgleich Kartenkonto', m),
    ];
    final sparen = [
      for (final m in [9, 10]) await _zeile(tester, app.db, 'Dauerauftrag Sparen Tagesgeld', m),
    ];
    await _hakenWeg(tester);
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(app.protokoll.whereType<Set<int>>(), hasLength(2));
    expect(
        _imDialog(find.textContaining(
            'Die Buchung konnte nicht übernommen werden – es wurde nichts gebucht. (')),
        findsOneWidget);
    final offen = {for (final z in await _offen(tester, app.db)) z.id};
    expect(offen.containsAll([karten[1], karten[2], sparen[1]]), isTrue);
    expect(offen.intersection({karten[0], sparen[0]}), isEmpty);
    for (final id in [karten[1], karten[2], sparen[1]]) {
      expect(_eintrag(id), findsOneWidget);
    }
    for (final id in [karten[0], sparen[0]]) {
      expect(_eintrag(id), findsNothing);
    }
    expect(_imDialog(find.text(schliessenText)), findsOneWidget);
    expect(_hauptknopf(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('lädt der neue Stand nach dem ersten Eintrag nicht, sagt die Fehlerzeile, dass '
      'bis hierher gebucht ist', (tester) async {
    final app = await _start(tester, ladefehlerNachSchreiben: true);
    await _oeffne(tester);
    final karten = [
      for (final m in [9, 10]) await _zeile(tester, app.db, 'Ausgleich Kartenkonto', m),
    ];
    await _hakenWeg(tester);
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(app.protokoll.whereType<Set<int>>(), [
      {karten[0]},
    ]);
    final offen = {for (final z in await _offen(tester, app.db)) z.id};
    expect(offen, isNot(contains(karten[0])));
    expect(offen, contains(karten[1]));
    expect(_imDialog(find.textContaining('es wurde nichts gebucht')), findsNothing);
    final fehler = neuerStandFehltText('Lesefehler');
    expect(
        fehler,
        'Die Einträge bis hierher sind gebucht. Der neue Stand ließ sich nicht laden. '
        '(Lesefehler)');
    expect(
        _imDialog(find.textContaining(
            'Die Einträge bis hierher sind gebucht. Der neue Stand ließ sich nicht laden. (')),
        findsOneWidget);
    expect(_imDialog(find.text(schliessenText)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Abbrechen vor dem ersten Anwenden schließt ohne Änderung', (tester) async {
    final app = await _start(tester);
    final zu = await _oeffne(tester);
    final vorher = await _offen(tester, app.db);
    expect(_imDialog(find.text(schliessenText)), findsNothing);
    await _tippe(tester, _imDialog(find.text('Abbrechen')));
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(zu(), isTrue);
    expect(await _offen(tester, app.db), vorher);
    expect(app.protokoll, isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('nach dem Anwenden mit Übersprungenem heißt der Knopf „Schließen“ und schließt; '
      'Angewendetes bleibt', (tester) async {
    final app = await _start(tester);
    final zu = await _oeffne(tester);
    final gutschrift = await _zeile(tester, app.db, 'Gutschrift Sparen', 9);
    final karte = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 9);
    app.lauf.beimSichern =
        () => (app.db.delete(app.db.importzeilen)..where((z) => z.id.equals(gutschrift))).go();
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(_imDialog(find.text('Abbrechen')), findsNothing);
    await _tippe(tester, _imDialog(find.text(schliessenText)));
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(zu(), isTrue);
    expect({for (final z in await _offen(tester, app.db)) z.id}, isNot(contains(karte)));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ist alles übersprungen, bleibt der Knopf „Abbrechen“', (tester) async {
    final app = await _start(tester, vorbereiten: _vierGruppen);
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final mitVorwahl = [
      for (final g in sammeldialog(lage, alle))
        for (final e in g.eintraege)
          if (e.vorwahl != null) e.zeileId,
    ];
    expect(mitVorwahl, hasLength(5));
    app.lauf.beimSichern =
        () => (app.db.delete(app.db.importzeilen)..where((z) => z.id.isIn(mitVorwahl))).go();
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(_baender(tester), contains(uebersprungenText(5)));
    expect(app.protokoll, ['Sicherung']);
    expect(_imDialog(find.text('Abbrechen')), findsOneWidget);
    expect(_imDialog(find.text(schliessenText)), findsNothing);
    // Ohne Wahl in den übrigen Gruppen ist „Übernehmen“ gesperrt.
    expect(_hauptknopf(tester).onPressed, isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ohne den neuen Parameter heißt der Knopf „Abbrechen“: im Zeilendialog und im '
      'Dialograhmen', (tester) async {
    await _start(tester);
    await _tippe(tester,
        find.descendant(of: find.byType(Datentabelle), matching: find.text('Ueberweisung Tom')));
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    expect(
        find.descendant(of: find.byType(ImportbuchungDialog), matching: find.text('Abbrechen')),
        findsOneWidget);
    expect(find.text(schliessenText), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final ergebnis = await _probedialog(tester);
    final rahmen = tester.widget<Dialograhmen>(find.byType(Dialograhmen));
    expect((rahmen.abbrechenText, rahmen.fusshinweis), ('Abbrechen', null));
    expect(find.text('Abbrechen'), findsOneWidget);
    // Ohne Fußhinweis stehen in der Fußzeile nur die Knöpfe.
    final fuss = find.ancestor(of: find.text('Abbrechen'), matching: find.byType(Row)).first;
    expect(
        {
          for (final t in tester.widgetList<Text>(
              find.descendant(of: fuss, matching: find.byType(Text))))
            t.data,
        },
        {'Abbrechen', 'Speichern'});
    await _tippe(tester, find.text('Abbrechen'));
    expect(await ergebnis, isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Dialograhmen: der Fußhinweis steht links neben den Knöpfen', (tester) async {
    await _start(tester, vorbereiten: _eineGruppe);
    final ergebnis = await _probedialog(tester, fusshinweis: 'Zwei Felder sind noch leer.');
    final hinweis = find.text('Zwei Felder sind noch leer.');
    expect(hinweis, findsOneWidget);
    final abbrechen = find.text('Abbrechen');
    expect(tester.getTopRight(hinweis).dx, lessThan(tester.getTopLeft(abbrechen).dx));
    expect((tester.getCenter(hinweis).dy - tester.getCenter(abbrechen).dy).abs(), lessThan(20));
    final stil = tester.widget<Text>(hinweis).style;
    expect(stil?.color, AppFarben.textSekundaer);
    await _tippe(tester, find.text('Speichern'));
    expect(await ergebnis, 'gespeichert');
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Dialograhmen: der eigene Text des Abbrechen-Knopfs beschriftet ihn, und er '
      'schließt wie „Abbrechen“', (tester) async {
    await _start(tester, vorbereiten: _eineGruppe);
    final ergebnis = await _probedialog(tester, abbrechenText: 'Fertig');
    expect(find.text('Fertig'), findsOneWidget);
    expect(find.text('Abbrechen'), findsNothing);
    await _tippe(tester, find.text('Fertig'));
    expect(find.byType(Dialograhmen), findsNothing);
    expect(await ergebnis, isNull);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Escape schließt ohne Änderung, Enter tut nichts', (tester) async {
    final app = await _start(tester);
    final zu = await _oeffne(tester);
    final vorher = await _offen(tester, app.db);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(app.protokoll, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(zu(), isTrue);
    expect(await _offen(tester, app.db), vorher);
    expect(app.protokoll, isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('ein Doppelklick auf „Übernehmen“ sichert und schreibt einmal', (tester) async {
    final app = await _start(tester, vorbereiten: _eineGruppe);
    await _oeffne(tester);
    final id = await _zeile(tester, app.db, 'Ueberweisung Ruecklage', 11);
    await _ziel(tester, id, Uebertragsziel.umschichten);
    final knopf = _imDialog(find.widgetWithText(FilledButton, 'Übernehmen'));
    await tester.tap(knopf);
    await tester.tap(knopf, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(app.protokoll, ['Sicherung', isA<Set<int>>()]);
    expect(find.byType(UebertraegeDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('der Verweis im Zeilendialog schließt ihn und öffnet „Überträge prüfen“',
      (tester) async {
    final app = await _start(tester);
    final (:lage, :alle) = _stand(app.container);
    final karte = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 9);
    final vorwahl = vorwahlZeilendialog(lage, alle, karte);
    expect((vorwahl.sammeldialogWaehltVor, vorwahl.anzahlInGruppe), (true, 3));
    await _tippe(
        tester,
        find
            .descendant(of: find.byType(Datentabelle), matching: find.text('Ausgleich Kartenkonto'))
            .first);
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    final band = tester.widget<Hinweisband>(find.byWidgetPredicate(
        (w) => w is Hinweisband && w.text == sammelverweis(vorwahl.anzahlInGruppe)));
    expect(band.aktion, uebertraegePruefenTitel);
    await _tippe(tester, find.text(uebertraegePruefenTitel).last);
    expect(find.byType(ImportbuchungDialog), findsNothing);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Sparrate als Zahlung ohne Vertrag: der Eintrag bleibt still liegen, nichts gebucht',
      (tester) async {
    // Das Stichwort der Abbuchung nennt einen Vertrag, den es nicht gibt.
    final app = await _start(tester, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      final giro = (await db.select(db.konten).getSingle()).id;
      final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            anfangsstand: const Value(1000),
            anfangsstandAm: Value(_tag(2026, 1, 1)),
            position: const Value(2),
          ));
      await db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 1,
            stichwort: 'Sparplan Tagesgeld',
            kategorie: 'Sparen & Vorsorge',
            ziel: const Value('Zahlungen'),
            zahlungsart: const Value(zahlungsartVertrag),
            zuordnung: const Value('Sparplan Tagesgeld'),
          ));
      for (final (text, betrag, tag, konto) in [
        ('Sparplan Tagesgeld Dauerauftrag', -300.0, 15, giro),
        ('Gutschrift', 300.0, 16, tagesgeld),
      ]) {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, tag),
              verwendungszweck: text,
              betrag: betrag,
              kontoId: Value(konto),
            ));
      }
    });
    final abbuchung = await _zeile(tester, app.db, 'Sparplan Tagesgeld Dauerauftrag', 11);
    final zeilen = await _offen(tester, app.db);
    final buchungen = (await tester.runAsync(() => app.db.select(app.db.buchungen).get()))!;
    await _oeffne(tester);
    await _ziel(tester, abbuchung, Uebertragsziel.sparrate);
    final (:lage, :alle) = _stand(app.container);
    final w = (
      ziel: Uebertragsziel.sparrate,
      kandidat: alle[abbuchung]!.zuteilung!.kandidat,
      gegenkonto: null,
      kategorie: null,
      keinUebertragAn: null,
    );
    expect(wirkung(lage, alle[abbuchung]!, w).map((x) => x.art),
        contains(Aenderungsart.zeileAlsZahlung));
    expect(_hauptknopf(tester).onPressed, isNotNull);
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsNothing);
    // Gesichert ist, geschrieben nichts.
    expect(app.protokoll, ['Sicherung']);
    expect(await _offen(tester, app.db), zeilen);
    expect((await tester.runAsync(() => app.db.select(app.db.buchungen).get()))!, buchungen);
    expect((await tester.runAsync(() => app.db.select(app.db.zahlungen).get()))!, isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('wird eine Sparrate erst nach dem Drücken zur Zahlung ohne Vertrag, zählt sie als '
      'übersprungen', (tester) async {
    // Das Stichwort der Abbuchung nennt beim Drücken einen Vertrag, den es
    // gibt.
    final app = await _start(tester, vorbereiten: (db) async {
      await db.delete(db.stichworte).go();
      final giro = (await db.select(db.konten).getSingle()).id;
      final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            anfangsstand: const Value(1000),
            anfangsstandAm: Value(_tag(2026, 1, 1)),
            position: const Value(2),
          ));
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Wohnfonds',
            kategorie: 'Sparen & Vorsorge',
            betrag: 300,
            intervall: 'monatlich',
          ));
      await db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: 1,
            stichwort: 'Sparplan Tagesgeld',
            kategorie: 'Sparen & Vorsorge',
            ziel: const Value('Zahlungen'),
            zahlungsart: const Value(zahlungsartVertrag),
            zuordnung: const Value('Wohnfonds'),
          ));
      for (final (text, betrag, tag, konto) in [
        ('Sparplan Tagesgeld Dauerauftrag', -300.0, 15, giro),
        ('Gutschrift', 300.0, 16, tagesgeld),
      ]) {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, tag),
              verwendungszweck: text,
              betrag: betrag,
              kontoId: Value(konto),
            ));
      }
    });
    final abbuchung = await _zeile(tester, app.db, 'Sparplan Tagesgeld Dauerauftrag', 11);
    final zeilen = await _offen(tester, app.db);
    await _oeffne(tester);
    await _ziel(tester, abbuchung, Uebertragsziel.sparrate);
    final (:lage, :alle) = _stand(app.container);
    final w = (
      ziel: Uebertragsziel.sparrate,
      kandidat: alle[abbuchung]!.zuteilung!.kandidat,
      gegenkonto: null,
      kategorie: null,
      keinUebertragAn: null,
    );
    expect(wirkung(lage, alle[abbuchung]!, w).map((x) => x.art),
        contains(Aenderungsart.zeileAlsZahlung));
    expect(_hauptknopf(tester).onPressed, isNotNull);
    // Während der Sicherung nennt das Stichwort einen Vertrag, den es nicht
    // gibt.
    app.lauf.beimSichern = () => (app.db.update(app.db.stichworte)
          ..where((s) => s.stichwort.equals('Sparplan Tagesgeld')))
        .write(const StichworteCompanion(zuordnung: Value('Altfonds')));
    await _uebernimm(tester);
    expect(find.byType(UebertraegeDialog), findsOneWidget);
    expect(_baender(tester), contains(uebersprungenText(1)));
    expect(app.protokoll, ['Sicherung']);
    expect(await _offen(tester, app.db), zeilen);
    expect((await tester.runAsync(() => app.db.select(app.db.zahlungen).get()))!, isEmpty);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  for (final (fall, kredit) in [
    ('der Vertrag wird gelöscht', false),
    ('der Kredit wird gelöscht', true),
  ]) {
    testWidgets('Sparrate als Zahlung, während der Sicherung $fall: die frische Einordnung sieht '
        'es, der Eintrag zählt als übersprungen', (tester) async {
      final app = await _start(tester, vorbereiten: (db) => _sparplan(db, kredit: kredit));
      final abbuchung = await _zeile(tester, app.db, 'Sparplan Tagesgeld Dauerauftrag', 11);
      final zeilen = await _offen(tester, app.db);
      await _oeffne(tester);
      await _ziel(tester, abbuchung, Uebertragsziel.sparrate);
      final (:lage, :alle) = _stand(app.container);
      final w = (
        ziel: Uebertragsziel.sparrate,
        kandidat: alle[abbuchung]!.zuteilung!.kandidat,
        gegenkonto: null,
        kategorie: null,
        keinUebertragAn: null,
      );
      expect(wirkung(lage, alle[abbuchung]!, w).map((x) => x.art),
          contains(Aenderungsart.zeileAlsZahlung));
      expect(_hauptknopf(tester).onPressed, isNotNull);
      // Die Übersichten, die andere Seiten zeigen, behalten beim Neuladen
      // ihrer Quellen ihren Wert.
      final ohneWert = <String>[];
      final abos = [
        app.container.listen(vertragsuebersichtProvider, (_, v) {
          if (!v.hasValue || v.hasError) ohneWert.add('Verträge');
        }),
        app.container.listen(kredituebersichtProvider, (_, v) {
          if (!v.hasValue || v.hasError) ohneWert.add('Kredite');
        }),
      ];
      app.lauf.beimSichern =
          () => kredit ? app.db.delete(app.db.kredite).go() : app.db.delete(app.db.vertraege).go();
      await _uebernimm(tester);
      for (final abo in abos) {
        abo.close();
      }
      expect(ohneWert, isEmpty);
      expect(find.byType(UebertraegeDialog), findsOneWidget);
      expect(_imDialog(find.textContaining('es wurde nichts gebucht')), findsNothing);
      expect(_baender(tester), contains(uebersprungenText(1)));
      expect(app.protokoll, ['Sicherung']);
      expect(await _offen(tester, app.db), zeilen);
      expect((await tester.runAsync(() => app.db.select(app.db.zahlungen).get()))!, isEmpty);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  }

  testWidgets('1100 × 700 mit vier Gruppen ohne Überlauf', (tester) async {
    final app = await _start(tester, vorbereiten: _vierGruppen);
    tester.view.physicalSize = const Size(1100, 700);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await _oeffne(tester);
    final (:lage, :alle) = _stand(app.container);
    final gruppen = sammeldialog(lage, alle);
    expect(gruppen, hasLength(4));
    final koepfe = [for (final g in gruppen) gruppenkopf(lage, g)];
    expect(_koepfe(tester, koepfe), koepfe);
    expect(tester.getSize(_imDialog(find.byType(Form))).width, lessThanOrEqualTo(920));
    await tester.ensureVisible(_imDialog(find.text(koepfe.last)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('1100 × 700: das Band nach „Übernehmen“ zeigt den ganzen Satz und bleibt im '
      'Dialog', (tester) async {
    final app = await _start(tester);
    tester.view.physicalSize = const Size(1100, 700);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await _oeffne(tester);
    final gutschriften = [
      for (final m in [9, 10]) await _zeile(tester, app.db, 'Gutschrift Sparen', m),
    ];
    app.lauf.beimSichern = () =>
        (app.db.delete(app.db.importzeilen)..where((z) => z.id.isIn(gutschriften))).go();
    await _uebernimm(tester);
    expect(_baender(tester), contains(uebersprungenText(2)));
    final band = _imDialog(find.byWidgetPredicate(
        (w) => w is Hinweisband && w.text == uebersprungenText(2)));
    final satz = find.descendant(of: band, matching: find.text(uebersprungenText(2)));
    // Der Satz darf umbrechen, aber nie abgeschnitten werden: ohne Zeilengrenze,
    // und jedes Zeichen liegt innerhalb des Absatzes.
    final absatz = tester.renderObject<RenderParagraph>(satz);
    expect(absatz.softWrap, isTrue);
    expect(absatz.maxLines, isNull);
    expect(absatz.didExceedMaxLines, isFalse);
    final kaesten = absatz.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: uebersprungenText(2).length));
    expect(kaesten, isNotEmpty);
    for (final k in kaesten) {
      expect(k.right, lessThanOrEqualTo(absatz.size.width + 0.5));
      expect(k.bottom, lessThanOrEqualTo(absatz.size.height + 0.5));
    }
    // Satz im Band, Band im Dialog.
    final rahmen = tester.getRect(_imDialog(find.byType(Form)));
    final bandRechteck = tester.getRect(band);
    final satzRechteck = tester.getRect(satz);
    expect(satzRechteck.left, greaterThanOrEqualTo(bandRechteck.left));
    expect(satzRechteck.right, lessThanOrEqualTo(bandRechteck.right));
    expect(satzRechteck.bottom, lessThanOrEqualTo(bandRechteck.bottom));
    expect(bandRechteck.left, greaterThanOrEqualTo(rahmen.left));
    expect(bandRechteck.right, lessThanOrEqualTo(rahmen.right));
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Steuerbeleg zur Ausgabe: der Satz steht beim Umschichten vor dem Hinweis zur '
      'Vorwahl, ohne ihn nirgends', (tester) async {
    const satz = 'Der Steuerbeleg zu dieser Buchung bleibt und zählt weiter, ist aber nicht mehr '
        'mit ihr verbunden.';
    late int buchung;
    final app = await _start(tester, vorbereiten: (db) async {
      await _vierGruppen(db);
      buchung = (await (db.select(db.buchungen)
                ..where((b) => b.beschreibung.equals('VISA Abrechnung 09')))
              .getSingle())
          .id;
      await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: _tag(2026, 9, 2),
            beschreibung: 'Rechnung',
            steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
            betrag: 540,
            buchungId: Value(buchung),
          ));
    });
    await _oeffne(tester);
    final september = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 9);
    final oktober = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 10);
    expect(_gewaehlt(tester, september), Uebertragsziel.umschichten);
    expect(_imEintrag(september, find.text(satz)), findsOneWidget);
    expect(_imEintrag(oktober, find.text(satz)), findsNothing);
    expect(_imDialog(find.text(satz)), findsOneWidget);
    final klein = tester.widget<Text>(_imEintrag(september, find.text(satz))).style;
    expect((klein?.fontSize, klein?.color), (12, AppFarben.textSekundaer));
    final wirkung = _imEintrag(september, find.textContaining('nicht mehr als Ausgabe ('));
    expect(
      tester.getTopLeft(_imEintrag(september, find.text(satz))).dy -
          tester.getBottomLeft(wirkung).dy,
      4,
    );

    await _ziel(tester, september, Uebertragsziel.keinUebertrag);
    expect(_imDialog(find.text(satz)), findsNothing);
    await _ziel(tester, september, Uebertragsziel.umschichten);
    expect(_imEintrag(september, find.text(satz)), findsOneWidget);
    await _uebernimm(tester);
    final beleg =
        (await tester.runAsync(() => app.db.select(app.db.steuerbelege).get()))!.single;
    expect((beleg.betrag, beleg.buchungId), (540.0, null));
    await beendeApp(tester);
  });

  for (final (fall, wert) in [
    ('laden', () => const AsyncLoading<Belegquellen>()),
    ('nicht lesbar', () => AsyncError<Belegquellen>(StateError('kaputt'), StackTrace.empty)),
  ]) {
    testWidgets('Steuerbelege $fall: kein Satz dazu, übernehmen geht trotzdem', (tester) async {
      final app = await _start(tester, belege: wert, vorbereiten: (db) async {
        await _vierGruppen(db);
        final buchung = await (db.select(db.buchungen)
              ..where((b) => b.beschreibung.equals('VISA Abrechnung 09')))
            .getSingle();
        await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: _tag(2026, 9, 2),
              beschreibung: 'Rechnung',
              steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
              betrag: 540,
              buchungId: Value(buchung.id),
            ));
      });
      await _oeffne(tester);
      final september = await _zeile(tester, app.db, 'Ausgleich Kartenkonto', 9);
      expect(_gewaehlt(tester, september), Uebertragsziel.umschichten);
      expect(_imDialog(find.textContaining('Steuerbeleg')), findsNothing);
      expect(_hauptknopf(tester).onPressed, isNotNull);
      await _uebernimm(tester);
      final beleg =
          (await tester.runAsync(() => app.db.select(app.db.steuerbelege).get()))!.single;
      expect((beleg.betrag, beleg.buchungId), (540.0, null));
      await beendeApp(tester);
    });
  }
}
