// Zähler und Vorräte in einer oder zwei Wohnungen für die Tests des Moduls
// „Zähler & Nebenkosten“.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'abrechnungen_daten.dart';
import 'test_app.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Ein laufender Zähler mit Preisstand und zwei Ablesungen; sein Jahr beginnt am
/// [beginn] mit 1.000.
Future<int> legeZaehlerAn(
  AppDatenbank db,
  int? wohnung,
  String name, {
  String medium = 'Strom',
  DateTime? beginn,
  bool ohneBeginn = false,
  double abschlag = 80,
  int? abschlaegeJahr,
  double arbeitspreis = 0.3,
  double endstand = 3000,
  bool? mitQuote,
}) async {
  final repo = ZaehlerRepository(db);
  final von = beginn ?? tag(2026, 1, 1);
  final id = await repo.speichereZaehler(ZaehlerCompanion.insert(
    name: name,
    medium: medium,
    zaehlernummer: const Value('1EBZ0100123456'),
    einheit: Value(medium == 'Strom' ? 'kWh' : 'm³'),
    abrechnungsbeginn: Value(ohneBeginn ? null : von),
    standBeiBeginn: Value(ohneBeginn ? null : 1000),
    mitQuote: Value(mitQuote),
    objektId: Value(wohnung),
  ));
  await repo.speicherePreisstand(
    zaehlerId: id,
    stand: Preisstand(
      gueltigAb: von,
      anbieter: 'Stadtwerke',
      tarif: 'Basis',
      abschlagMonat: abschlag,
      abschlaegeJahr: abschlaegeJahr,
      bestandteile: [
        Preisbestandteil(
          bezeichnung: 'Arbeitspreis',
          art: Preisart.jeEinheit,
          betrag: arbeitspreis,
        ),
        const Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeMonat, betrag: 10),
      ],
    ),
  );
  await repo.speichereStand(
    zaehlerId: id,
    datum: DateTime.utc(von.year, von.month + 6, 1),
    stand: 2000,
  );
  await repo.speichereStand(
    zaehlerId: id,
    datum: DateTime.utc(von.year, von.month + 11, 1),
    stand: endstand,
  );
  return id;
}

/// Ein Vorrat mit einer Lieferung und einem Bestand.
Future<int> legeVorratAn(AppDatenbank db, int? wohnung, String name) async {
  final repo = ZaehlerRepository(db);
  final id = await repo.speichereZaehler(ZaehlerCompanion.insert(
    name: name,
    medium: 'Heizöl',
    einheit: const Value('l'),
    istVorrat: const Value(true),
    objektId: Value(wohnung),
  ));
  await repo.speichereLieferung(
    zaehlerId: id,
    datum: tag(2026, 2, 1),
    menge: 1500,
    betrag: 1350,
    bestandDanach: 2000,
  );
  await repo.speichereStand(zaehlerId: id, datum: tag(2026, 11, 1), stand: 900);
  return id;
}

/// Strom, Gas und der Vorrat Heizöl in der einen Wohnung.
Future<void> ladeEineWohnung(AppDatenbank db) async {
  final wohnung = await ersteWohnung(db);
  await legeZaehlerAn(db, wohnung, 'Strom');
  await legeZaehlerAn(db, wohnung, 'Gas', medium: 'Gas', abschlag: 100, arbeitspreis: 0.9);
  await legeVorratAn(db, wohnung, 'Heizöl');
}

/// Dazu das Ferienhaus, das zur Hälfte dem Haushalt gehört, mit einem Zähler,
/// der mit diesem Anteil rechnet.
Future<void> ladeZweiWohnungen(
  AppDatenbank db, {
  String wohnung = 'Ferienhaus',
  String zaehler = 'Strom Ferienhaus',
}) async {
  await ladeEineWohnung(db);
  final w = await legeZweiWohnungenAn(db, name: wohnung);
  final id = await legeZaehlerAn(db, w.ferienhaus, zaehler, mitQuote: true);
  await ZaehlerRepository(db).speichereAbrechnung(
    zaehlerId: id,
    von: tag(2025, 1, 1),
    bis: tag(2025, 12, 31),
    anfangsstand: 200,
    endstand: 1000,
    kosten: 400,
    abschlaege: 500,
    quote: const Value(0.5),
  );
}

Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

String inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(feld(bezeichnung)).controller!.text;

Future<void> tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet das Modul, auf Wunsch gleich im [bereich].
Future<void> oeffneModul(WidgetTester tester, [String? bereich]) async {
  await tippe(tester, find.text('Zähler & Nebenkosten'));
  if (bereich != null) await zeigeBereich(tester, bereich);
}

Future<void> zeigeBereich(WidgetTester tester, String bereich) =>
    tippe(tester, find.widgetWithText(AuswahlChip, bereich).first);

/// Wählt im Auswahlfeld [bezeichnung] den Eintrag [text].
Future<void> waehle(WidgetTester tester, String bezeichnung, String text) async {
  await tippe(
    tester,
    find.byWidgetPredicate(
      (w) => w is DropdownButtonFormField && w.decoration.labelText == bezeichnung,
    ),
  );
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

ProviderContainer behaelter(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));

/// Der Zähler [name], wie die Oberfläche ihn gerade kennt.
ZaehlerMitStand zaehlerMit(WidgetTester tester, String name) => behaelter(tester)
    .read(zaehleruebersichtProvider)
    .requireValue
    .singleWhere((z) => z.zeile.name == name);

/// Liest oder schreibt in der Datenbank und wartet, bis die Oberfläche folgt.
Future<T> inDb<T>(WidgetTester tester, Future<T> Function() vorgang) async {
  final ergebnis = await tester.runAsync(vorgang);
  await tester.pumpAndSettle();
  return ergebnis as T;
}

/// Schließt den Zähler [name] am [am] ab.
Future<void> schliesseAb(
  WidgetTester tester,
  AppDatenbank db,
  String name,
  DateTime am, {
  double? stand,
}) =>
    inDb(
      tester,
      () => ZaehlerRepository(db).schliesseZaehlerAb(
        id: zaehlerMit(tester, name).zeile.id,
        am: am,
        name: name,
        stand: stand,
      ),
    );

/// Startet die App mit [daten] am [heute], 08:00 Uhr.
Future<AppDatenbank> starteZaehler(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) daten, {
  DateTime? heute,
  Size? fenster,
}) async {
  final t = heute ?? testStichtag;
  final db = await starteApp(
    tester,
    vorbereiten: daten,
    uhr: () => DateTime(t.year, t.month, t.day, 8),
  );
  if (fenster != null) {
    tester.view.physicalSize = fenster;
    await tester.pumpAndSettle();
  }
  return db;
}
