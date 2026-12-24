import 'package:drift/drift.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Markus mit Arbeitslohn [jahr] und einer einzigen Erklärung.
Future<void> eineErklaerung(AppDatenbank db, {int jahr = 2026}) async {
  await _form(db, Steuerform.allein);
  await _namen(db);
  await _lohn(db, jahr, Belegperson.person1);
}

/// Markus und Petra mit Arbeitslohn [jahr] und je einer eigenen Erklärung.
Future<void> zweiErklaerungen(AppDatenbank db, {int jahr = 2026}) async {
  await _form(db, Steuerform.unverheiratet);
  await _namen(db);
  await _lohn(db, jahr, Belegperson.person1);
  await _lohn(db, jahr, Belegperson.person2, brutto: 30000, steuer: 3000);
}

Future<void> _form(AppDatenbank db, Steuerform form) async {
  await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
  await db.setzeEinstellung(Einstellung.haushaltsform, form.text);
}

Future<void> _namen(AppDatenbank db) async {
  for (final (person, name) in [
    (Belegperson.person1, 'Markus'),
    (Belegperson.person2, 'Petra'),
  ]) {
    await (db.update(db.personen)..where((p) => p.person.equals(person.bezeichnung)))
        .write(PersonenCompanion(name: Value(name)));
  }
}

Future<void> _lohn(
  AppDatenbank db,
  int jahr,
  Belegperson person, {
  double brutto = 40000,
  double steuer = 6000,
}) =>
    db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
          steuerjahr: jahr,
          person: person.bezeichnung,
          bruttolohn: Value(brutto),
          lohnsteuer: Value(steuer),
        ));

/// Trägt direkt in die Tabelle einen Bescheid ein, mit [schaetzung] auch die bei
/// der Abgabe festgehaltene Schätzung.
Future<void> bescheid(
  AppDatenbank db,
  Belegperson person,
  double ergebnis, {
  int jahr = 2026,
  DateTime? vom,
  double? schaetzung,
  int? postenId,
}) =>
    db.into(db.steuererklaerungen).insertOnConflictUpdate(SteuererklaerungenCompanion.insert(
          steuerjahr: jahr,
          person: person.bezeichnung,
          bescheidVom: Value(vom ?? DateTime.utc(2027, 5, 5)),
          bescheidErgebnis: Value(ergebnis),
          schaetzungErgebnis: Value(schaetzung),
          abrechnungId: Value(postenId),
        ));

/// Legt für [person] „keine Erklärung“ fest.
Future<void> keineErklaerung(AppDatenbank db, Belegperson person, {int jahr = 2026}) =>
    db.into(db.steuererklaerungen).insertOnConflictUpdate(SteuererklaerungenCompanion.insert(
          steuerjahr: jahr,
          person: person.bezeichnung,
          keineErklaerungAm: Value(DateTime.utc(jahr + 1, 1, 20)),
        ));

/// Füllt im offenen Bescheid-Dialog Datum und Betrag aus und speichert.
Future<void> bescheidAusfuellen(
  WidgetTester tester, {
  required String vom,
  required String betrag,
  bool nachzahlung = false,
}) async {
  Future<void> tippe(Finder ziel) async {
    await tester.ensureVisible(ziel);
    await tester.pumpAndSettle();
    await tester.tap(ziel);
    await tester.pumpAndSettle();
  }

  await tester.enterText(find.widgetWithText(TextFormField, 'Bescheid vom'), vom);
  await tester.pumpAndSettle();
  if (nachzahlung) {
    await tippe(find.widgetWithText(DropdownButtonFormField<bool>, 'Ergebnis'));
    await tester.tap(find.text('Nachzahlung').last);
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.widgetWithText(TextFormField, 'Betrag'), betrag);
  await tester.pumpAndSettle();
  await tippe(find.widgetWithText(FilledButton, 'Bescheid eintragen'));
}
