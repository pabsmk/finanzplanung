import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/ui/widgets/datum_feld.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'stand_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Uhr am 02.01.2027 – der erste Arbeitstag nach dem Jahreswechsel.
DateTime _januar() => DateTime(2027, 1, 2, 9);

/// Uhr am 20.12.2026 – kurz vor dem Jahreswechsel.
DateTime _dezember() => DateTime(2026, 12, 20, 9);

/// Drei Datumsfelder nebeneinander – je Art eines – und ein Textfeld zum
/// Verlassen; [geprueft] sammelt, was die Prüfung je Feld bekommt.
Future<GlobalKey<FormState>> _zeigeFelder(
  WidgetTester tester, {
  required DateTime stichtag,
  required Map<String, DateTime> geprueft,
}) async {
  final formular = GlobalKey<FormState>();
  DatumFeld feld(TextEditingController controller, String bezeichnung) => DatumFeld(
        controller: controller,
        bezeichnung: bezeichnung,
        kalenderStart: stichtag,
        pruefen: (datum) {
          geprueft[bezeichnung] = datum;
          return null;
        },
      );
  await tester.pumpWidget(ProviderScope(
    overrides: [stichtagProvider.overrideWithValue(stichtag)],
    child: MaterialApp(
      home: Scaffold(
        body: Form(
          key: formular,
          child: Column(children: [
            feld(DatumController(art: Datumsart.vergangen), 'Gebucht am'),
            feld(DatumController(art: Datumsart.kuenftig), 'Termin am'),
            feld(TextEditingController(), 'Gültig ab'),
            const TextField(decoration: InputDecoration(labelText: 'Notiz')),
          ]),
        ),
      ),
    ),
  ));
  return formular;
}

Future<void> _kurzformen(WidgetTester tester, String text) async {
  for (final bezeichnung in ['Gebucht am', 'Termin am', 'Gültig ab']) {
    await tester.enterText(_feld(bezeichnung), text);
  }
  await tester.tap(find.widgetWithText(TextField, 'Notiz'));
  await tester.pumpAndSettle();
}

void main() {
  group('DatumFeld', () {
    testWidgets('schreibt eine Kurzform nach der Art des Controllers aus', (tester) async {
      await _zeigeFelder(tester, stichtag: DateTime.utc(2027, 1, 2), geprueft: {});

      await _kurzformen(tester, '31.12.');
      expect(_inhalt(tester, 'Gebucht am'), '31.12.2026');
      expect(_inhalt(tester, 'Termin am'), '31.12.2027');
      // Ein gewöhnlicher Controller bleibt beim Jahr des Stichtags.
      expect(_inhalt(tester, 'Gültig ab'), '31.12.2027');

      await _kurzformen(tester, '20.1.');
      expect(_inhalt(tester, 'Gebucht am'), '20.01.2027');
      expect(_inhalt(tester, 'Termin am'), '20.01.2027');
      expect(_inhalt(tester, 'Gültig ab'), '20.01.2027');
    });

    testWidgets('die Prüfung bekommt das Datum nach der Art – auch vor dem Ausschreiben',
        (tester) async {
      final geprueft = <String, DateTime>{};
      final formular =
          await _zeigeFelder(tester, stichtag: DateTime.utc(2026, 12, 20), geprueft: geprueft);

      for (final bezeichnung in ['Gebucht am', 'Termin am', 'Gültig ab']) {
        await tester.enterText(_feld(bezeichnung), '15.1.');
      }
      // Der Fokus steht noch im letzten Feld; ausgeschrieben ist nichts.
      expect(_inhalt(tester, 'Gültig ab'), '15.1.');
      expect(formular.currentState!.validate(), isTrue);
      expect(geprueft, {
        'Gebucht am': DateTime.utc(2026, 1, 15),
        'Termin am': DateTime.utc(2027, 1, 15),
        'Gültig ab': DateTime.utc(2026, 1, 15),
      });
    });

    testWidgets('der Kalender beginnt beim Datum nach der Art', (tester) async {
      await _zeigeFelder(tester, stichtag: DateTime.utc(2027, 1, 2), geprueft: {});
      await tester.enterText(_feld('Gebucht am'), '31.12.');

      await tester.tap(find.descendant(
        of: _feld('Gebucht am'),
        matching: find.byTooltip('Kalender öffnen'),
      ));
      await tester.pumpAndSettle();
      final kalender = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      expect(kalender.initialDate, DateTime(2026, 12, 31));
    });

    testWidgets('ein unlesbares Datum meldet die Prüfung des Felds, gleich welcher Art',
        (tester) async {
      final geprueft = <String, DateTime>{};
      final formular =
          await _zeigeFelder(tester, stichtag: DateTime.utc(2027, 1, 2), geprueft: geprueft);
      await _kurzformen(tester, '29.2.');

      expect(formular.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Datum als TT.MM.JJJJ'), findsNWidgets(3));
      expect(geprueft, isEmpty);
      expect(_inhalt(tester, 'Gebucht am'), '29.2.');
    });
  });

  group('Geschehenes: „31.12.“ am 02.01.2027 ist der 31.12.2026', () {
    Future<void> buchungAusfuellen(WidgetTester tester) async {
      await _tippe(tester, find.text('Haushaltsbuch'));
      await _tippe(tester, find.text('Neue Buchung').first);
      await tester.enterText(_feld('Beschreibung'), 'Silvestereinkauf');
      await tester.enterText(_feld('Betrag'), '42,90');
      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
      await _tippe(tester, find.text('Lebensmittel').last);
    }

    Future<List<String>> buchungen(WidgetTester tester, AppDatenbank db) async => [
          for (final b in (await tester.runAsync(() => db.select(db.buchungen).get()))!)
            datumText(b.datum),
        ];

    testWidgets('Buchung, gespeichert mit dem Knopf', (tester) async {
      final db = await starteApp(tester, uhr: _januar);
      await buchungAusfuellen(tester);
      await tester.enterText(_feld('Datum'), '31.12.');
      await _tippe(tester, _feld('Beschreibung'));
      expect(_inhalt(tester, 'Datum'), '31.12.2026');
      await _tippe(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      expect(await buchungen(tester, db), ['31.12.2026']);
      await beendeApp(tester);
    });

    testWidgets('Buchung, gespeichert mit Enter, solange der Fokus im Datumsfeld steht',
        (tester) async {
      final db = await starteApp(tester, uhr: _januar);
      await buchungAusfuellen(tester);
      await tester.enterText(_feld('Datum'), '31.12.');
      expect(_inhalt(tester, 'Datum'), '31.12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(await buchungen(tester, db), ['31.12.2026']);
      await beendeApp(tester);
    });

    testWidgets('Vertragszahlung', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _januar,
        vorbereiten: (db) => db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Strom',
              kategorie: 'Energie',
              betrag: 95,
              intervall: 'monatlich',
            )),
      );
      await _tippe(tester, find.text('Verträge'));
      await _tippe(tester, find.text('Zahlung erfassen'));
      await tester.enterText(_feld('Datum'), '31.12.');
      await _tippe(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
      expect([for (final z in zahlungen) (z.zuordnung, datumText(z.datum))], [
        ('Strom', '31.12.2026'),
      ]);
      await beendeApp(tester);
    });

    testWidgets('Vertragszahlung, bearbeitet und unverändert gespeichert', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _januar,
        vorbereiten: (db) async {
          await db.into(db.vertraege).insert(VertraegeCompanion.insert(
                name: 'Strom',
                kategorie: 'Energie',
                betrag: 95,
                intervall: 'monatlich',
              ));
          await VertraegeRepository(db)
              .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2024, 3, 15), betrag: 95);
        },
      );
      await _tippe(tester, find.text('Verträge'));
      await _tippe(tester, find.text('Strom'));
      await _tippe(tester, find.text('15.03.2024'));
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Datum'), '15.03.2024');
      await _tippe(tester, find.text('Speichern'));

      // Ein volles Datum in der Vergangenheit bleibt, wie es ist.
      expect(find.byType(Dialog), findsNothing);
      final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
      expect([for (final z in zahlungen) (z.zuordnung, datumText(z.datum))], [
        ('Strom', '15.03.2024'),
      ]);
      await beendeApp(tester);
    });

    testWidgets('Kreditzahlung, gespeichert mit Enter im Datumsfeld', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _januar,
        vorbereiten: (db) => db.into(db.kredite).insert(KrediteCompanion.insert(
              name: 'Autokredit',
              kreditsumme: 18000,
              zinssatz: 0.049,
              laufzeitMonate: 60,
              ersteRate: DateTime.utc(2026, 4, 15),
            )),
      );
      await _tippe(tester, find.text('Kredite & Tilgungsplan'));
      await _tippe(tester, find.text('Zahlung erfassen'));
      await tester.enterText(_feld('Datum'), '31.12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      final zahlungen = (await tester.runAsync(() => db.select(db.zahlungen).get()))!;
      expect([for (final z in zahlungen) (z.zuordnung, datumText(z.datum))], [
        ('Autokredit', '31.12.2026'),
      ]);
      await beendeApp(tester);
    });

    testWidgets('Nebenkosten: „erhalten am“ im Vorjahr, der Zeitraum daneben bleibt frei',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _januar,
        vorbereiten: (db) async => NebenkostenRepository(db)
            .legeUeblicheKostenartenAn(wohnungId: await ersteWohnung(db)),
      );
      await _tippe(tester, find.text('Zähler & Nebenkosten'));
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
      await _tippe(tester, find.text('Eckdaten ändern'));
      await tester.enterText(_feld('Zeitraum von'), '1.1.');
      await tester.enterText(_feld('Zeitraum bis'), '31.12.');
      await tester.enterText(_feld('Abrechnung erhalten am'), '31.12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      // Der Zugang liegt vor dem Ende des Zeitraums; danach fragt der Dialog.
      await _tippe(tester, find.text('Trotzdem speichern'));

      expect(find.byType(Dialog), findsNothing);
      final eckdaten =
          (await tester.runAsync(() => db.select(db.nebenkosteneckdaten).getSingle()))!;
      expect(
        [datumText(eckdaten.von!), datumText(eckdaten.bis!), datumText(eckdaten.erhaltenAm!)],
        ['01.01.2027', '31.12.2027', '31.12.2026'],
      );
      await beendeApp(tester);
    });

    Future<AppDatenbank> ablesungOeffnen(WidgetTester tester) async {
      final db = await starteApp(
        tester,
        uhr: _januar,
        vorbereiten: (db) async => db.into(db.zaehler).insert(ZaehlerCompanion.insert(
              name: 'Strom',
              medium: 'Strom',
              objektId: Value(await ersteWohnung(db)),
            )),
      );
      await _tippe(tester, find.text('Zähler & Nebenkosten'));
      await _tippe(tester, find.widgetWithText(AuswahlChip, 'Ablesungen'));
      await _tippe(tester, find.text('Neue Ablesung'));
      return db;
    }

    Future<List<String>> ablesungen(WidgetTester tester, AppDatenbank db) async => [
          for (final a in (await tester.runAsync(() => db.select(db.zaehlerstaende).get()))!)
            datumText(a.datum),
        ];

    testWidgets('Ablesung – die Prüfung „in der Zukunft“ sieht das Vorjahr', (tester) async {
      final db = await ablesungOeffnen(tester);
      await tester.enterText(_feld('Zählerstand'), '46.600');
      await tester.enterText(_feld('Datum'), '31.12.');
      await _tippe(tester, find.text('Speichern'));

      // Mit dem Jahr des Stichtags läge der Tag in der Zukunft – gefragt würde.
      expect(find.text('Ablesung trotzdem speichern?'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(await ablesungen(tester, db), ['31.12.2026']);
      await beendeApp(tester);
    });

    testWidgets('Ablesung – ein getipptes Jahr gilt wörtlich und liegt dann in der Zukunft',
        (tester) async {
      final db = await ablesungOeffnen(tester);
      await tester.enterText(_feld('Zählerstand'), '46.600');
      await tester.enterText(_feld('Datum'), '31.12.2027');
      await _tippe(tester, find.text('Speichern'));

      expect(find.text('Ablesung trotzdem speichern?'), findsOneWidget);
      expect(find.text('Das Datum liegt in der Zukunft.'), findsOneWidget);
      await _tippe(tester, find.text('Trotzdem speichern'));
      expect(await ablesungen(tester, db), ['31.12.2027']);
      await beendeApp(tester);
    });

    for (final (eingabe, erwartet) in [('31.12.', '31.12.2026'), ('2.1.', '02.01.2027')]) {
      testWidgets('„Bezahlt am“ eines einmaligen Postens: „$eingabe“ ist der $erwartet',
          (tester) async {
        final db = await starteApp(tester, uhr: _januar);
        await _tippe(tester, find.text('Jahresplan'));
        await _tippe(tester, find.text('Neuer einmaliger Posten'));
        await tester.enterText(_feld('Bezeichnung'), 'Heizkosten');
        await tester.enterText(_feld('Geplanter Betrag'), '240');
        await tester.enterText(_feld('Fällig am'), '15.12.2026');
        // Gespeichert mit Enter, solange die Kurzform noch nicht ausgeschrieben
        // ist.
        await tester.enterText(_feld('Bezahlt am'), eingabe);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsNothing);
        final posten = (await tester.runAsync(() => db.select(db.abrechnungen).get()))!;
        expect([for (final a in posten) (a.name, datumText(a.bezahltAm!), a.istBetrag)], [
          ('Heizkosten', erwartet, null),
        ]);
        await beendeApp(tester);
      });
    }
  });

  group('Termine: „15.1.“ am 20.12.2026 ist der 15.01.2027', () {
    Future<List<String>> termine(WidgetTester tester, AppDatenbank db) async => [
          for (final t in (await tester.runAsync(() => db.select(db.termine).get()))!)
            '${t.termin} ${datumText(t.datum)}',
        ];

    testWidgets('gespeichert mit dem Knopf', (tester) async {
      final db = await starteApp(tester, uhr: _dezember);
      await _tippe(tester, find.text('Termine & Fristen').first);
      await _tippe(tester, find.text('Neuer Termin').first);
      await tester.enterText(_feld('Termin'), 'Reisepass verlängern');
      await tester.enterText(_feld('Datum'), '15.1.');
      await _tippe(tester, _feld('Termin'));
      expect(_inhalt(tester, 'Datum'), '15.01.2027');
      await _tippe(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      expect(await termine(tester, db), ['Reisepass verlängern 15.01.2027']);
      await beendeApp(tester);
    });

    testWidgets('gespeichert mit Enter im Datumsfeld; ein Termin dieses Monats bleibt',
        (tester) async {
      final db = await starteApp(tester, uhr: _dezember);
      await _tippe(tester, find.text('Termine & Fristen').first);
      await _tippe(tester, find.text('Neuer Termin').first);
      await tester.enterText(_feld('Termin'), 'Reisepass verlängern');
      await tester.enterText(_feld('Datum'), '15.1.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      // Gerade verstrichen: „5.12.“ bleibt in diesem Jahr.
      await _tippe(tester, find.text('Neuer Termin').first);
      await tester.enterText(_feld('Termin'), 'Kfz-Steuer');
      await tester.enterText(_feld('Datum'), '5.12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(await termine(tester, db), [
        'Reisepass verlängern 15.01.2027',
        'Kfz-Steuer 05.12.2026',
      ]);
      await beendeApp(tester);
    });

    Future<void> monatlichWaehlen(WidgetTester tester) async {
      await _tippe(tester, find.byType(DropdownButtonFormField<int?>));
      await _tippe(tester, find.text('monatlich').last);
    }

    testWidgets('auch „Bis“ einer Wiederholung liegt künftig', (tester) async {
      final db = await starteApp(tester, uhr: _dezember);
      await _tippe(tester, find.text('Termine & Fristen').first);
      await _tippe(tester, find.text('Neuer Termin').first);
      await tester.enterText(_feld('Termin'), 'Kfz-Steuer');
      await tester.enterText(_feld('Datum'), '5.12.');
      await monatlichWaehlen(tester);
      await tester.enterText(_feld('Bis'), '15.1.');
      await _tippe(tester, _feld('Termin'));
      expect(_inhalt(tester, 'Datum'), '05.12.2026');
      expect(_inhalt(tester, 'Bis'), '15.01.2027');
      await _tippe(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      final t = (await tester.runAsync(() => db.select(db.termine).get()))!.single;
      expect(
        (datumText(t.datum), t.wiederholenMonate, datumText(t.wiederholenBis!)),
        ('05.12.2026', 1, '15.01.2027'),
      );
      await beendeApp(tester);
    });

    testWidgets('„Bis“ prüft gegen das künftige Datum', (tester) async {
      final db = await starteApp(tester, uhr: _dezember);
      await _tippe(tester, find.text('Termine & Fristen').first);
      await _tippe(tester, find.text('Neuer Termin').first);
      await tester.enterText(_feld('Termin'), 'Kfz-Steuer');
      await monatlichWaehlen(tester);
      await tester.enterText(_feld('Bis'), '1.1.27');
      // Gespeichert mit Enter, solange „15.1.“ noch nicht ausgeschrieben ist:
      // Frei gelesen wäre das der 15.01.2026, und „Bis“ ginge durch.
      await tester.enterText(_feld('Datum'), '15.1.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('„Bis“ liegt vor dem Datum'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(await termine(tester, db), isEmpty);
      await beendeApp(tester);
    });
  });

  group('Frei: „31.12.“ am 02.01.2027 bleibt im Jahr des Stichtags', () {
    testWidgets('Fällig am eines erwarteten einmaligen Postens', (tester) async {
      final db = await starteApp(tester, uhr: _januar);
      await _tippe(tester, find.text('Jahresplan'));
      await _tippe(tester, find.text('Neuer einmaliger Posten'));
      await tester.enterText(_feld('Bezeichnung'), 'Nebenkosten');
      await tester.enterText(_feld('Geplanter Betrag'), '240');
      await tester.enterText(_feld('Fällig am'), '31.12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      final abrechnungen = (await tester.runAsync(() => db.select(db.abrechnungen).get()))!;
      expect([for (final a in abrechnungen) (a.name, datumText(a.faelligAm!))], [
        ('Nebenkosten', '31.12.2027'),
      ]);
      // Nicht abgehakt.
      expect(abrechnungen.single.bezahltAm, isNull);
      await beendeApp(tester);
    });
  });

  group('Vermögen & Sparziele', () {
    Future<void> oeffne(WidgetTester tester, {bool sparziele = false}) async {
      await _tippe(tester, find.text('Vermögen & Sparziele'));
      if (sparziele) await _tippe(tester, find.widgetWithText(AuswahlChip, 'Sparziele'));
    }

    testWidgets('„Stand per“ einer Position ist geschehen: „31.12.“ am 02.01.2027',
        (tester) async {
      final db = await starteApp(tester, uhr: _januar);
      await oeffne(tester);
      await _tippe(tester, find.text('Neue Position').first);
      await tester.enterText(_feld('Position'), 'Sparbuch');
      await tester.enterText(_feld('Stand'), '1.000');
      await tester.enterText(_feld('Stand per'), '31.12.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      final positionen =
          (await tester.runAsync(() => db.select(db.vermoegenspositionen).get()))!;
      expect([for (final p in positionen) (p.bezeichnung, datumText(p.standPer!))], [
        ('Sparbuch', '31.12.2026'),
      ]);
      await beendeApp(tester);
    });

    testWidgets('„Monatsende“ eines Stands ist geschehen: „30.11.“ am 02.01.2027',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _januar,
        vorbereiten: (db) => legeStandDatenAn(
          db,
          planjahr: 2027,
          sondertilgungen: {DateTime.utc(2026, 12, 10): 500},
        ),
      );
      await oeffne(tester);
      await _tippe(tester, find.text('Stand festhalten'));
      expect(_inhalt(tester, 'Monatsende'), '31.12.2026');
      final zumDezember = _inhalt(tester, 'Schulden');

      // Schon beim Tippen folgen die Schulden dem November des Vorjahrs – mit
      // dem Jahr des Stichtags läge er nach dem laufenden Monat.
      await tester.enterText(_feld('Monatsende'), '30.11.');
      await tester.pumpAndSettle();
      final zumNovember = zahlText(await restschuldAm(tester, DateTime.utc(2026, 11, 30)));
      expect(_inhalt(tester, 'Schulden'), zumNovember);
      expect(zumNovember, isNot(zumDezember));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect([for (final s in await staendeIn(tester, db)) datumText(s.monat)], ['30.11.2026']);
      await beendeApp(tester);
    });

    testWidgets('„Zieldatum“ eines Sparziels steht an: „15.1.“ am 20.12.2026', (tester) async {
      final db = await starteApp(tester, uhr: _dezember);
      await oeffne(tester, sparziele: true);
      await _tippe(tester, find.text('Neues Sparziel').first);
      await tester.enterText(_feld('Sparziel'), 'Fahrrad');
      await tester.enterText(_feld('Zielbetrag'), '1.200');
      await tester.enterText(_feld('Zieldatum'), '15.1.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      final ziele = (await tester.runAsync(() => db.select(db.sparziele).get()))!;
      expect([for (final z in ziele) (z.name, datumText(z.zieldatum!))], [
        ('Fahrrad', '15.01.2027'),
      ]);
      await beendeApp(tester);
    });
  });
}
