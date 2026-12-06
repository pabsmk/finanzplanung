import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Werte von jetzt aus [legeStandDatenAn]: drei Positionen, davon zwei
/// liquide und ein Girokonto, und ein Sparziel.
const standVermoegen = 27315.87;
const standLiquide = 7315.87;
const standKontostand = 2315.87;
const standSparziele = 800.0;

/// Legt Positionen, ein Sparziel und einen Kredit „Auto“ an, dazu je eine
/// Sondertilgung an den Tagen aus [sondertilgungen] – ohne Zahlungen
/// änderte sich die Restschuld von Monat zu Monat nicht. Das Planjahr wird
/// [planjahr].
Future<void> legeStandDatenAn(
  AppDatenbank db, {
  int planjahr = 2026,
  Map<DateTime, double> sondertilgungen = const {},
  bool kredit = true,
}) async {
  await db.setzeEinstellung(Einstellung.planjahr, '$planjahr');
  final vermoegen = VermoegenRepository(db);
  for (final (bezeichnung, art, stand, liquide) in [
    ('Girokonto gemeinsam', 'Girokonto', standKontostand, true),
    ('Tagesgeld', 'Tagesgeld', 5000.0, true),
    ('ETF-Depot', 'Depot / ETF', 20000.0, false),
  ]) {
    await vermoegen.speicherePosition(VermoegenspositionenCompanion.insert(
      bezeichnung: bezeichnung,
      art: art,
      stand: stand,
      liquide: Value(liquide),
    ));
  }
  await vermoegen.speichereSparziel(SparzieleCompanion.insert(
    name: 'Urlaub',
    zielbetrag: 3000,
    bereitsGespart: const Value(standSparziele),
  ));
  if (!kredit) return;
  final kredite = KrediteRepository(db);
  await kredite.speichern(KrediteCompanion(
    name: const Value('Auto'),
    kreditsumme: const Value(18000),
    zinssatz: const Value(0.049),
    laufzeitMonate: const Value(60),
    ersteRate: Value(DateTime.utc(2024, 4, 15)),
  ));
  for (final MapEntry(key: datum, value: betrag) in sondertilgungen.entries) {
    await kredite.zahlungErfassen(
      kredit: 'Auto',
      datum: datum,
      betrag: betrag,
      sondertilgung: true,
    );
  }
}

/// Die Restschuld aller Kredite zum [tag], wie die laufende App sie rechnet.
Future<double> restschuldAm(WidgetTester tester, DateTime tag) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
  final abo = container.listen(restschuldZumTagProvider(tag), (_, _) {});
  await tester.pumpAndSettle();
  final wert = abo.read().requireValue;
  abo.close();
  return wert;
}

/// Die festgehaltenen Stände, ältester zuerst.
Future<List<VermoegensstandZeile>> staendeIn(WidgetTester tester, AppDatenbank db) async {
  final staende = (await tester.runAsync(() => db.select(db.vermoegensstaende).get()))!;
  return staende..sort((a, b) => a.monat.compareTo(b.monat));
}

Finder standFeld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Der Text im Feld [bezeichnung].
String standFeldText(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(standFeld(bezeichnung)).controller!.text;

Future<void> tippeAuf(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}
