// Handgriffe für die Tests an einer einzelnen Abrechnung: öffnen, ablesen, stören.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/widgets/angabenkarte.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Finder eingabefeld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> tippe(WidgetTester tester, Finder ziel) async {
  // Nach einer Eingabe rollt ein langer Dialog mit dem nächsten Bild zu seinem Feld.
  await tester.pumpAndSettle();
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> oeffneNebenkosten(WidgetTester tester) async {
  await tippe(tester, find.text('Zähler & Nebenkosten'));
  await tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
}

List<(String, String, String)> kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen aller Karten.
Map<String, String> zeilen(WidgetTester tester) => {
      for (final karte in tester.widgetList<Angabenkarte>(find.byType(Angabenkarte)))
        for (final angabe in karte.angaben)
          angabe.bezeichnung.replaceAll('\u00A0', ' '): angabe.wert,
    };

/// Die Karte [titel].
Angabenkarte karte(WidgetTester tester, String titel) => tester
    .widgetList<Angabenkarte>(find.byType(Angabenkarte))
    .singleWhere((k) => k.titel == titel);

/// Die Zeilen der Karte [titel] in ihrer Reihenfolge.
List<(String, String)> kartenzeilen(WidgetTester tester, String titel) => [
      for (final a in karte(tester, titel).angaben)
        (a.bezeichnung.replaceAll('\u00A0', ' '), a.wert),
    ];

int kennzeichen(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Startet die App mit den Beispieldaten, die [eckdaten] der Abrechnung
/// angepasst, und öffnet die Nebenkosten. Ohne [uhr] ist es der 03.12.2026.
Future<AppDatenbank> starteMappe(
  WidgetTester tester, {
  NebenkosteneckdatenCompanion? eckdaten,
  Set<int> abgegeben = const {},
  Size? fenster,
  DateTime Function()? uhr,
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(
    tester,
    ueberschreiben: ueberschreiben,
    uhr: uhr ?? () => DateTime(2026, 12, 3, 8),
    vorbereiten: (db) async {
      await ladeMappe(db);
      if (eckdaten != null) await db.update(db.nebenkosteneckdaten).write(eckdaten);
      for (final jahr in abgegeben) {
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: jahr,
              person: 'Gemeinsam',
              abgegebenAm: Value(tag(2026, 5, 4)),
            ));
      }
    },
  );
  if (fenster != null) {
    tester.view.physicalSize = fenster;
    await tester.pumpAndSettle();
  }
  await oeffneNebenkosten(tester);
  return db;
}

/// Wählt die Abrechnung [id]; `null` zeigt die Liste aller.
void waehleAbrechnung(WidgetTester tester, int? id) {
  final wahl = ProviderScope.containerOf(tester.element(find.byType(NebenkostenBereich)))
      .read(nebenkostenwahlProvider.notifier);
  id == null ? wahl.zeigeListe() : wahl.waehle(id);
}

const ohneZugang = NebenkosteneckdatenCompanion(erhaltenAm: Value(null));

/// Führt [schreiben] aus und wartet, bis die Oberfläche es zeigt.
Future<void> schreibe(WidgetTester tester, Future<Object?> Function() schreiben) async {
  await tester.runAsync(schreiben);
  await tester.pumpAndSettle();
}

Future<List<SteuerbelegZeile>> festgehalteneBelege(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(
      () => (db.select(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).get(),
    ))!;

Future<NebenkosteneckdatenZeile> leseEckdaten(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.nebenkosteneckdaten).getSingle()))!;

Future<List<NebenkostenpositionZeile>> lesePositionen(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.nebenkostenpositionen).get()))!;

/// Was das Modul Steuer für [jahr] nach § 35a zählt: je Beleg Betrag und ob er
/// automatisch aus der Abrechnung kommt – dazu das Ergebnis der Schätzung.
Future<(List<(double, bool)>, double)> leseSteuer(WidgetTester tester, int jahr) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
  final abo = container.listen(steueruebersichtFuerProvider(jahr), (_, _) {});
  await tester.pumpAndSettle();
  final u = abo.read().requireValue;
  final texte = {
    for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
      belegtexte35a(art).beschreibung,
  };
  abo.close();
  return (
    [
      for (final b in u.belege)
        // Die Beispieldaten haben auch eigene Belege dieser Kategorien.
        if (texte.contains(b.beschreibung)) (b.betrag, b.automatisch),
    ]..sort((a, b) => a.$1.compareTo(b.$1)),
    u.schaetzung.erstattung,
  );
}

Future<void> halteFest(WidgetTester tester) async {
  await tippe(tester, find.widgetWithText(OutlinedButton, '§ 35a für 2026 festhalten'));
  await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
}

/// Ändert das Ende des Zeitraums, speichert die Eckdaten und bestätigt, dass es um
/// dieselbe Abrechnung geht.
Future<void> aendereZeitraum(WidgetTester tester, [String bis = '30.12.2025']) async {
  await tippe(tester, find.text('Eckdaten ändern'));
  await tester.enterText(eingabefeld('Zeitraum bis'), bis);
  await tippe(tester, find.text('Speichern'));
  if (find.text('Nur Tage ändern').evaluate().isEmpty) return;
  await tippe(tester, find.text('Nur Tage ändern'));
}

Future<void> waehleJahr(WidgetTester tester, String text) async {
  await tester.tap(find.byWidgetPredicate(
    (w) => w is DropdownButtonFormField && w.decoration.labelText == 'Steuerjahr',
  ));
  await tester.pumpAndSettle();
  await tippe(tester, find.text(text).last);
}

/// Was unter „Steuerjahr“ zur Wahl steht.
List<String> steuerjahre(WidgetTester tester) {
  final feld = find.byWidgetPredicate(
    (w) => w is DropdownButtonFormField && w.decoration.labelText == 'Steuerjahr',
  );
  final knopf = tester.widget(find.descendant(
    of: feld,
    matching: find.byWidgetPredicate((w) => w is DropdownButton),
  )) as DropdownButton;
  return [for (final e in knopf.items!) ((e.child as Padding).child! as Text).data!];
}

/// Öffnet „Festhalten lösen?“ und bricht ab. Ergibt, ob dort vor Verlust gewarnt
/// wird; der Knopf ist genau dann rot.
Future<bool> warntBeimLoesen(WidgetTester tester) async {
  await tippe(tester, find.text('Festhalten lösen'));
  final knopf = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Lösen'));
  final rot = knopf.style?.backgroundColor?.resolve({}) == AppFarben.statusKritisch;
  final warnung = baender(tester).contains((
    StatusTyp.warnung,
    'Diese Belege weichen von der Abrechnung ab, weil du sie oder die Abrechnung geändert hast. '
        'Änderungen an den Belegen gehen verloren.',
  ));
  await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
  expect(rot, warnung);
  return warnung;
}

/// Alle Bänder; ein geschütztes Leerzeichen steht hier als gewöhnliches.
List<(StatusTyp, String)> baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband)))
        (b.typ, b.text.replaceAll('§\u00A0', '§ ')),
    ];

/// Lässt jedes Ändern der Eckdaten scheitern, bis [heile] es wieder zulässt.
Future<void> stoere(WidgetTester tester, AppDatenbank db) => schreibe(
      tester,
      () => db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON nebenkosteneckdaten '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
    );

Future<void> heile(WidgetTester tester, AppDatenbank db) =>
    schreibe(tester, () => db.customStatement('DROP TRIGGER stoerung'));

final nichtGespeichertText =
    allOf(startsWith('Das ließ sich nicht speichern. ('), contains('gestört'), endsWith(')'));

void erwarteSchreibfehler(WidgetTester tester) {
  final (typ, text) = baender(tester).single;
  expect(typ, StatusTyp.kritisch);
  expect(text, nichtGespeichertText);
}

/// Prüft, dass [ziel] ganz im sichtbaren Teil des Dialogs steht.
void erwarteImBild(WidgetTester tester, Finder ziel) {
  final sichtbar = sichtbarerTeil(tester);
  final stelle = tester.getRect(ziel);
  expect(stelle.top, greaterThanOrEqualTo(sichtbar.top));
  expect(stelle.bottom, lessThanOrEqualTo(sichtbar.bottom));
}

/// Der Ausschnitt, in dem der Inhalt des Dialogs rollt.
Rect sichtbarerTeil(WidgetTester tester) => tester.getRect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView)).first,
    );

const loesenTitel = 'Festhalten lösen?';

/// Ein Repository, dessen festgehaltene Belege sich zunächst nicht lesen lassen.
class KaputteBelege extends NebenkostenRepository {
  KaputteBelege(super.db, this.kaputt);

  final bool Function() kaputt;

  @override
  Stream<List<SteuerbelegZeile>> beobachteFestgehaltene35a() =>
      kaputt() ? Stream.error(StateError('kaputt')) : super.beobachteFestgehaltene35a();
}

/// Hält das Schreiben der Eckdaten an, bis [frei] fertig ist.
class LangsameEckdaten extends NebenkostenRepository {
  LangsameEckdaten(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<Eckdatenfolge> speichereEckdaten(int id, NebenkosteneckdatenCompanion daten) async {
    await frei.future;
    return super.speichereEckdaten(id, daten);
  }
}
