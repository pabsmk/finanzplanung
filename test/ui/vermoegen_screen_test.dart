import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, {bool sparziele = false}) async {
  await _tippe(tester, find.text('Vermögen & Sparziele'));
  if (sparziele) await _tippe(tester, _chip('Sparziele'));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

int _status(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

/// Hält Speichern und Löschen eines Stands an, bis [frei] fertig ist.
class _LangsameStaende extends VermoegenRepository {
  _LangsameStaende(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> speichereStand({
    required DateTime monat,
    required double vermoegen,
    required double schulden,
    double? liquide,
    double? kontostand,
    double? sparziele,
    DateTime? bisherigerMonat,
  }) async {
    await frei.future;
    await super.speichereStand(
      monat: monat,
      vermoegen: vermoegen,
      schulden: schulden,
      liquide: liquide,
      kontostand: kontostand,
      sparziele: sparziele,
      bisherigerMonat: bisherigerMonat,
    );
  }

  @override
  Future<void> loescheStand(DateTime monat) async {
    await frei.future;
    await super.loescheStand(monat);
  }
}

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('vermoegen') as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();

  testWidgets('zeigt die Übersicht des Blatts Vermögen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(_kennzahlen(tester), [
      ('Gesamtvermögen', euro(zahl(soll['gesamt'])), 'davon liquide ${euro(zahl(soll['liquide']))}'),
      ('Verbindlichkeiten', euro(zahl(soll['verbindlichkeiten'])), 'Restschuld der Kredite'),
      ('Nettovermögen', euro(zahl(soll['netto'])), 'Vermögen minus Schulden'),
      ('Notgroschen', euro(zahl(soll['notgroschen'])), 'reicht für 2,3 von 3 Monaten'),
    ]);
    // 71.250 € Vermögen, 11.740,39 € Schulden, 59.509,61 € netto (Testfall 13).
    expect(find.textContaining('59.509,61'), findsWidgets);

    // Positionen mit Institut, Stand und Liquidität.
    expect(find.text('ETF-Depot'), findsOneWidget);
    expect(find.text('Muster-Broker'), findsOneWidget);
    expect(_status(tester, 'Ja'), 3);
    expect(_status(tester, 'Nein'), 5);

    // Vermögen nach Art: Das Depot ist mit 18.450 € der größte Posten.
    expect(find.text('Summe ${euro(zahl(soll['gesamt']))}'), findsOneWidget);
    expect(find.text('Depot / ETF'), findsNWidgets(2));
    expect(find.text(prozent(18450 / zahl(soll['gesamt']))), findsOneWidget);

    // Verlauf: heute und die elf festgehaltenen Monate der Mappe.
    expect(find.text('Heute'), findsOneWidget);
    expect(find.text('Januar 2026'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text(euro(45420)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Positionen anlegen und löschen, Stand festhalten', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Neue Position'));
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Betrag angeben, z. B. 1.250,00'), findsOneWidget);
    await tester.enterText(_feld('Position'), 'Sparbuch');
    await tester.enterText(_feld('Stand'), '1.000');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Sparbuch'), findsOneWidget);
    // Neue Positionen sind als Girokonto und liquide vorbelegt.
    expect(_kennzahlen(tester).first, (
      'Gesamtvermögen',
      euro(zahl(soll['gesamt']) + 1000),
      'davon liquide ${euro(zahl(soll['liquide']) + 1000)}',
    ));

    await _tippe(tester, find.text('Stand festhalten'));
    // Vorbelegt mit dem letzten abgeschlossenen Monat und den heutigen Werten.
    expect(tester.widget<TextFormField>(_feld('Monatsende')).controller!.text, '30.11.2026');
    await tester.enterText(_feld('Monatsende'), '15.12.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Dezember 2026'), findsOneWidget);

    await _tippe(tester, find.text('Dezember 2026'));
    expect(find.text('Stand bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Dezember 2026'), findsNothing);

    await _tippe(tester, find.text('Sparbuch'));
    expect(find.text('Position bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Position löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Sparbuch'), findsNothing);
    expect(_kennzahlen(tester).first.$2, euro(zahl(soll['gesamt'])));
    await beendeApp(tester);
  });

  testWidgets('beim Bearbeiten gehen die Beträge, die der Dialog nicht zeigt, mit', (tester) async {
    final november = DateTime.utc(2026, 11, 30);
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await (db.update(db.vermoegensstaende)..where((s) => s.monat.equalsValue(november)))
          .write(VermoegensstaendeCompanion(
        liquide: const Value(18450.25),
        kontostand: const Value(2315.87),
        sparziele: const Value(6300),
        automatischAm: Value(DateTime.utc(2026, 12, 1)),
      ));
    });
    await _oeffne(tester);
    /// Die Stände ab November.
    Future<List<VermoegensstandZeile>> staende() async => [
          for (final s in (await tester.runAsync(() => db.select(db.vermoegensstaende).get()))!)
            if (!s.monat.isBefore(november)) s,
        ];

    await _tippe(tester, find.text('November 2026'));
    expect(find.text('Stand bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Vermögen'), '71.300');
    await _tippe(tester, find.text('Speichern'));
    var s = (await staende()).single;
    expect(
      (s.monat, s.vermoegen, s.liquide, s.kontostand, s.sparziele, s.automatischAm),
      (november, 71300.0, 18450.25, 2315.87, 6300.0, null),
    );

    // Ein anderer Monat: Der Stand zieht samt Beträgen um.
    await _tippe(tester, find.text('November 2026'));
    await tester.enterText(_feld('Monatsende'), '15.12.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('November 2026'), findsNothing);
    expect(find.text('Dezember 2026'), findsOneWidget);
    s = (await staende()).single;
    expect(
      (s.monat, s.vermoegen, s.liquide, s.kontostand, s.sparziele),
      (DateTime.utc(2026, 12, 31), 71300.0, 18450.25, 2315.87, 6300.0),
    );
    await beendeApp(tester);
  });

  for (final loeschen in [true, false]) {
    testWidgets(
        'ein beim ${loeschen ? 'Löschen' : 'Speichern'} geöffneter Kalender hält '
        '„Stand bearbeiten“ nicht offen', (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
        vermoegenRepositoryProvider
            .overrideWith((ref) => _LangsameStaende(ref.watch(datenbankProvider), frei)),
      ]);
      await _oeffne(tester);
      Future<int> anzahl() async =>
          (await tester.runAsync(() => db.select(db.vermoegensstaende).get()))!.length;
      final vorher = await anzahl();
      await _tippe(tester, find.text('November 2026'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text(loeschen ? 'Löschen' : 'Speichern'));
      await _tippe(tester, find.byTooltip('Kalender öffnen').first);
      expect(find.byType(DatePickerDialog), findsOneWidget);

      frei.complete();
      await tester.pumpAndSettle();
      // Offen legte „Speichern“ den gelöschten Stand wieder an.
      expect(tester.takeException(), isNull);
      expect(find.byType(Dialog), findsNothing);
      expect(await anzahl(), loeschen ? vorher - 1 : vorher);
      expect(find.text('November 2026'), loeschen ? findsNothing : findsOneWidget);
      await beendeApp(tester);
    });
  }

  testWidgets('zeigt Sparziele und Sparplan-Check der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, sparziele: true);
    final plan = soll['sparplan'] as Map<String, dynamic>;

    expect(_kennzahlen(tester), [
      ('Ø frei verfügbar', euro(zahl(plan['frei'])), 'pro Monat laut Jahresplan'),
      (
        'Geplante Sparraten',
        euro(zahl(plan['geplant'])),
        'nötig wären ${euro(zahl(plan['benoetigt']))}',
      ),
      ('Verbleibt', euro(zahl(plan['verbleibt'])), 'nach den geplanten Raten'),
      ('Gesamtfortschritt', prozent(zahl(plan['fortschritt'])), 'aller Zielbeträge'),
    ]);

    // Fünf Ziele; nur die Anzahlung fürs Auto braucht mehr als die geplante Rate.
    expect(_status(tester, 'Im Plan'), 4);
    expect(_status(tester, 'Rate zu niedrig'), 1);
    expect(find.text('Neues Auto (Anzahlung)'), findsOneWidget);
    expect(find.text('nötig ${euro(263.89)}'), findsOneWidget);
    expect(find.text('03.02.2030'), findsOneWidget);
    expect(find.text('fehlen ${euro(9500)}'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein neues Sparziel wird bewertet und erscheint bei den Terminen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, sparziele: true);

    await _tippe(tester, find.text('Neues Sparziel'));
    await tester.enterText(_feld('Zielbetrag'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Betrag muss größer als 0 sein'), findsOneWidget);

    await tester.enterText(_feld('Sparziel'), 'Fahrrad');
    await tester.enterText(_feld('Zielbetrag'), '1.200');
    await tester.enterText(_feld('Zieldatum'), '03.12.2027');
    await tester.enterText(_feld('Geplante Rate'), '100');
    await _tippe(tester, find.text('Speichern'));

    // 1.200 € in 12 Monaten: 100 € reichen genau.
    expect(find.text('Fahrrad'), findsOneWidget);
    expect(find.text('nötig ${euro(100)}'), findsOneWidget);
    expect(_status(tester, 'Im Plan'), 5);

    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Fahrrad');
    await tester.pumpAndSettle();
    expect(find.text('Sparziel: Fahrrad'), findsOneWidget);
    // Ein Klick auf den Termin führt zurück zum Modul.
    await _tippe(tester, find.text('Sparziel: Fahrrad'));
    expect(find.text('Neue Position'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Daten zeigen beide Bereiche ihre Leerhinweise', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    expect(_kennzahlen(tester).last, ('Notgroschen', euro(0), 'reicht für 0 von 3 Monaten'));
    expect(find.text('Noch keine Vermögenspositionen erfasst.'), findsOneWidget);
    expect(find.text('Noch keine Positionen erfasst.'), findsOneWidget);
    expect(find.text('Heute'), findsOneWidget);

    await _tippe(tester, _chip('Sparziele'));
    expect(find.text('Noch keine Sparziele erfasst.'), findsOneWidget);
    expect(_kennzahlen(tester).last, ('Gesamtfortschritt', prozent(0), 'aller Zielbeträge'));
    await beendeApp(tester);
  });
}
