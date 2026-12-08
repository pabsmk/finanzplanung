import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/jahresplan/abrechnung_dialog.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneJahresplan(WidgetTester tester) async {
  await tester.tap(find.text('Jahresplan'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Die Abrechnungen stehen unter den Tabellen – erst hinrollen, dann tippen.
Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _vorschau(WidgetTester tester, {String chip = '2027 · Vorschau'}) async {
  await tester.tap(find.text(chip));
  await tester.pumpAndSettle();
}

Future<void> _abrechnung(AppDatenbank db, String name, DateTime faelligAm, double betrag) =>
    db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
          name: name,
          faelligAm: Value(faelligAm),
          betrag: betrag,
        ));

const _satzOhneAbrechnung = 'Für 2027 steht noch keine Abrechnung im Plan.';

void main() {
  testWidgets('zeigt Kennzahlen und Monatswerte der Finanzmappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 2.500,00'), findsOneWidget);
    // Jahreswerte des Blatts Jahresplan (Spalte „Summe Jahr“).
    expect(find.textContaining('82.670,32'), findsOneWidget); // Einnahmen
    expect(find.textContaining('50.722,92'), findsOneWidget); // Ausgaben gesamt
    expect(find.textContaining('31.705,15'), findsOneWidget); // Saldo (Testfall 11)
    expect(find.textContaining('34.205,15'), findsOneWidget); // Kontostand 31.12. (Testfall 12)
    expect(find.text('Sparquote 38,4\u00A0%'), findsOneWidget);

    // Plan: Einnahmen Januar bis Juni 7.114 €, danach ohne den befristeten Nebenjob.
    expect(find.text('7.114'), findsNWidgets(6));
    expect(find.text('6.664'), findsNWidgets(6));
    // Verträge: ab April mit dem Fitnessstudio.
    expect(find.text('313'), findsNWidgets(3));
    expect(find.text('342'), findsNWidgets(9));
    // Die Nebenkosten-Nachzahlung zählt im November und in der Jahresspalte.
    expect(find.text('-242'), findsNWidgets(2));
    // Kontostand im Dezember und in der Jahresspalte.
    expect(find.text('34.205'), findsNWidgets(2));

    // Ist: Oktober und November aus dem Haushaltsbuch.
    expect(find.text('5.359'), findsNWidgets(2));
    expect(find.text('10.718'), findsOneWidget);
    // Abweichung: im November 793 € mehr ausgegeben als geplant.
    expect(find.text('793'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Tabelle „Ist“ zeigt die Abweichung der Einnahmen mit Erklärung',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    // Zwischen „Ist-Saldo“ und „Abweichung Ausgaben“.
    double oben(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(oben('Ist-Saldo'), lessThan(oben('Abweichung Einnahmen')));
    expect(oben('Abweichung Einnahmen'), lessThan(oben('Abweichung Ausgaben')));

    // Oktober und November je 5.359 € statt 6.664,19 €; im Jahr die Summe der
    // ungerundeten Monatswerte.
    final monate = find.text('-1.305');
    expect(monate, findsNWidgets(2));
    final jahr = find.text('-2.610');
    expect(jahr, findsOneWidget);
    for (final e in [...monate.evaluate(), ...jahr.evaluate()]) {
      expect((e.widget as Text).style?.color, AppFarben.statusKritisch);
    }

    const einnahmen = 'Ist-Einnahmen minus geplante Einnahmen, nur in Monaten mit Buchungen '
        '(ohne Umbuchungen). Weniger als geplant steht in Rot. Jährliche Beträge sind im Plan '
        'auf alle Monate verteilt. Ein Guthaben vom Versorger zählt im Ist als Einnahme, im '
        'Plan unter „Abrechnungen“. Der laufende Monat ist erst vollständig, wenn alle '
        'Eingänge gebucht sind.';
    const ausgaben = 'Ist-Ausgaben minus geplante Ausgaben gesamt, nur in Monaten mit '
        'Buchungen (ohne Umbuchungen). Mehr als geplant steht in Rot.';
    // Nur die beiden Abweichungen erklären sich, und zwar am Namen.
    for (final (name, erklaerung) in [
      ('Abweichung Einnahmen', einnahmen),
      ('Abweichung Ausgaben', ausgaben),
    ]) {
      final tooltip = tester.widget<Tooltip>(
        find.ancestor(of: find.text(name), matching: find.byType(Tooltip)),
      );
      expect(tooltip.message, erklaerung);
      expect(tooltip.constraints?.maxWidth, 320);
    }
    for (final name in ['Ist-Einnahmen', 'Ist-Ausgaben', 'Ist-Saldo', 'Einnahmen']) {
      expect(
        find.ancestor(of: find.text(name).first, matching: find.byType(Tooltip)),
        findsNothing,
        reason: name,
      );
    }

    final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await maus.addPointer(location: Offset.zero);
    addTearDown(maus.removePointer);
    for (final (name, erklaerung) in [
      ('Abweichung Einnahmen', einnahmen),
      ('Abweichung Ausgaben', ausgaben),
    ]) {
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await maus.moveTo(tester.getCenter(find.text(name)));
      await tester.pumpAndSettle();
      expect(find.text(erklaerung), findsOneWidget, reason: name);
      expect(tester.getSize(find.text(erklaerung)).width, lessThanOrEqualTo(320), reason: name);
      await maus.moveTo(Offset.zero);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.text(erklaerung), findsNothing, reason: name);
    }
    await beendeApp(tester);
  });

  testWidgets('die Vorschau aufs Folgejahr hat keine Tabelle „Ist“', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);
    expect(find.text('Abweichung Einnahmen'), findsOneWidget);
    await _vorschau(tester);
    expect(find.text('Ist'), findsNothing);
    expect(find.text('Abweichung Einnahmen'), findsNothing);
    expect(find.text('Abweichung Ausgaben'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine Abweichung der Einnahmen, die gerundet 0 ist, steht als „–“ ohne Rot',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await ladeMappe(db);
        // Im Oktober fehlen dann nur noch 0,19 € zu den geplanten Einnahmen.
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 10, 20),
              beschreibung: 'Nachzahlung',
              kategorie: 'Sonstiges',
              typ: buchungstypEinnahme,
              betrag: 1305,
            ));
      },
    );
    await _oeffneJahresplan(tester);

    final name = find.text('Abweichung Einnahmen');
    await tester.ensureVisible(name);
    await tester.pumpAndSettle();
    final hoehe = tester.getCenter(name).dy;
    final striche = [
      for (final e in find.text('–').evaluate())
        if ((tester.getCenter(find.byWidget(e.widget)).dy - hoehe).abs() < 1) e.widget as Text,
    ];
    // Oktober; die Monate ohne Buchungen bleiben leer.
    expect(striche, hasLength(1));
    expect(striche.single.style?.color, AppFarben.textPrimaer);
    // November weiter -1.305, das Jahr -1.305,39.
    final rot = find.text('-1.305');
    expect(rot, findsNWidgets(2));
    for (final e in rot.evaluate()) {
      expect((e.widget as Text).style?.color, AppFarben.statusKritisch);
    }
    await beendeApp(tester);
  });

  testWidgets('eine neue Abrechnung zählt im Monat ihrer Fälligkeit', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    await _tippe(tester, find.text('Neue Abrechnung'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    // Februar ist einer der Monate, die die Formel der Mappe übergeht.
    await tester.enterText(_feld('Abrechnung'), 'Autoreparatur');
    await tester.enterText(_feld('Betrag'), '300');
    await tester.enterText(_feld('Fällig am'), '15.02.2026');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Autoreparatur'), findsOneWidget);
    expect(find.text('-300'), findsOneWidget);
    // 300 € weniger am Jahresende als die 34.205,15 € der Mappe.
    expect(find.textContaining('33.905,15'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Guthaben erhöht den Saldo; abgewählt zählt es nicht', (tester) async {
    await starteApp(tester);
    await _oeffneJahresplan(tester);
    expect(find.text('Noch keine Abrechnungen erfasst.'), findsOneWidget);

    await _tippe(tester, find.text('Neue Abrechnung'));
    await tester.enterText(_feld('Abrechnung'), 'Steuererstattung');
    await tester.enterText(_feld('Betrag'), '420');
    await tester.enterText(_feld('Fällig am'), '30.06.2026');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guthaben').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.textContaining('+420,00'), findsOneWidget);
    // Juni, Saldo, Kontostand ab Juni und die Jahresspalten.
    expect(find.text('420'), findsWidgets);
    expect(find.text('Ja'), findsOneWidget);

    await _tippe(tester, find.text('Steuererstattung'));
    expect(find.text('Abrechnung bearbeiten'), findsOneWidget);
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Im Plan berücksichtigen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nein').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Nein'), findsOneWidget);
    expect(find.text('420'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('der Anfangssaldo verschiebt den Kontostand aller Monate', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('am 01.01.2026'), findsOneWidget);
    await tester.enterText(_feld('Anfangssaldo'), '3.500');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Anfangssaldo 3.500,00'), findsOneWidget);
    // 1.000 € mehr als die 34.205,15 € der Mappe.
    expect(find.textContaining('35.205,15'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Daten bleibt der Plan leer und der Kontostand beim Anfangssaldo',
      (tester) async {
    await starteApp(tester);
    await _oeffneJahresplan(tester);

    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('Sparquote 0,0\u00A0%'), findsOneWidget);
    // Kein Monatswert: überall der Strich wie in der Mappe.
    expect(find.text('–'), findsWidgets);
    expect(find.text('Noch keine Abrechnungen erfasst.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Enter speichert den Anfangssaldo genau einmal', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);
    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();

    await tester.enterText(_feld('Anfangssaldo'), '3.500');
    // Zweimal Enter ohne Bild dazwischen: Ein zweites Schließen träfe sonst
    // die Seite hinter dem Dialog.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Anfangssaldo ändern'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 3.500,00'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Vorschau auf das Folgejahr', () {
    testWidgets('(1) die Jahreswahl bietet Planjahr und Vorschau an', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);

      expect(find.text('2026 · Planjahr'), findsOneWidget);
      expect(find.text('2027 · Vorschau'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('(2) die Vorschau rechnet 2027 ab dem Kontostand des Plans 2026', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);

      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.textContaining('Anfangssaldo 34.205,15'), findsOneWidget);
      // Die Vorschau rechnet mit den Beträgen, die 2027 gelten.
      expect(find.textContaining('Mit den Beträgen, die dann gelten · Anfangssaldo 34.205,15'),
          findsOneWidget);
      expect(find.byType(Hinweisband), findsOneWidget);
      expect(find.textContaining('Vorschau auf 2027 – beginnt mit dem geplanten Kontostand zum '
          '31.12.2026'), findsOneWidget);
      expect(find.textContaining('rechnet mit den Beträgen, die dann gelten – auch mit schon '
          'erfassten Betragsänderungen; Abrechnungen'), findsOneWidget);
      expect(find.textContaining('Beträgen von heute'), findsNothing);
      // Die Mappe hat Abrechnungen 2027 – kein Satz, dass sie fehlen.
      expect(find.textContaining(_satzOhneAbrechnung), findsNothing);
      expect(find.text('Anfangssaldo ändern'), findsNothing);
      expect(find.text('Ist'), findsNothing);
      expect(find.text('Ist-Einnahmen'), findsNothing);
      expect(find.text('Vorschau'), findsWidgets);
      expect(find.text('Vorschau 2027'), findsOneWidget);
      // Der Nebenjob endet 2026: zwölf Monate mit 6.664 €.
      expect(find.text('6.664'), findsNWidgets(12));
      expect(find.text('7.114'), findsNothing);
      // Abrechnungen 2027 im Monat ihrer Fälligkeit: Kaltwasser und Gas im
      // Februar, die Steuererstattung im Juni, Strom im Juli.
      expect(find.text('-299'), findsOneWidget);
      expect(find.text('4.621'), findsOneWidget);
      expect(find.text('112'), findsOneWidget);

      // Die Nebenkostenabrechnung war 2026 fällig, ebenso die Kfz-Steuer.
      expect(find.text('Frühere anzeigen (2)'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung'), findsNothing);
      await _tippe(tester, find.text('Frühere anzeigen (2)'));
      expect(find.text('Nebenkostenabrechnung'), findsOneWidget);
      expect(find.text('Frühere ausblenden'), findsOneWidget);
      // Ausblenden ändert keine Summe.
      expect(find.text('-299'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(3) zurück auf das Planjahr zeigt den Plan wie vorher', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);
      await _vorschau(tester, chip: '2026 · Planjahr');

      expect(find.text('Jahresplan 2026'), findsOneWidget);
      expect(find.textContaining('Anfangssaldo 2.500,00'), findsOneWidget);
      expect(find.textContaining('82.670,32'), findsOneWidget);
      expect(find.textContaining('50.722,92'), findsOneWidget);
      expect(find.textContaining('31.705,15'), findsOneWidget);
      expect(find.textContaining('34.205,15'), findsOneWidget);
      expect(find.text('Sparquote 38,4 %'), findsOneWidget);
      expect(find.text('Plan 2026'), findsOneWidget);
      expect(find.text('7.114'), findsNWidgets(6));
      expect(find.text('5.359'), findsNWidgets(2));
      expect(find.text('Ist'), findsOneWidget);
      expect(find.text('Anfangssaldo ändern'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      // Die Mappe hat keine Abrechnung vor 2026.
      expect(find.textContaining('Frühere'), findsNothing);
      expect(find.text('Nebenkostenabrechnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(4) Strg+N öffnet auch in der Vorschau „Neue Abrechnung“', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byType(AbrechnungDialog), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neue Abrechnung')),
        findsOneWidget,
      );
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(5) ohne Daten sagt das Band, dass 2027 noch keine Abrechnung im Plan steht',
        (tester) async {
      await starteApp(tester);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);

      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.textContaining('Anfangssaldo 0,00'), findsOneWidget);
      expect(find.textContaining(_satzOhneAbrechnung), findsOneWidget);
      expect(find.text('Noch keine Abrechnungen erfasst.'), findsOneWidget);

      await _tippe(tester, find.text('Neue Abrechnung'));
      await tester.enterText(_feld('Abrechnung'), 'Stromabrechnung');
      await tester.enterText(_feld('Betrag'), '180');
      await tester.enterText(_feld('Fällig am'), '15.03.2027');
      await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guthaben').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.textContaining(_satzOhneAbrechnung), findsNothing);
      expect(find.text('Stromabrechnung'), findsOneWidget);
      // Im März Abrechnung und Saldo, Kontostand von März bis Dezember,
      // dazu die drei Jahreswerte.
      expect(find.text('180'), findsNWidgets(15));
      await beendeApp(tester);
    });

    testWidgets('(6) ein abgeschlossenes Planjahr hat keine Jahreswahl', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 0,
              ausgaben: 0,
              gesamtvermoegen: 0,
              schulden: 0,
            ));
      });
      await _oeffneJahresplan(tester);

      expect(find.text('Jahresplan 2026'), findsOneWidget);
      expect(find.text('2026 · Planjahr'), findsNothing);
      expect(find.text('2027 · Vorschau'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('(7) rückt das Planjahr bei offener Vorschau vor, zeigt der Screen das neue',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);
      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);

      await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '2027'));
      await tester.pumpAndSettle();

      expect(find.text('Jahresplan 2027'), findsOneWidget);
      expect(find.text('Jahresplan 2027 · Vorschau'), findsNothing);
      expect(find.text('2027 · Planjahr'), findsOneWidget);
      expect(find.text('2028 · Vorschau'), findsOneWidget);
      expect(find.text('Anfangssaldo ändern'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('(9) im Januar: Vorschau ohne Ist, das Dashboard bleibt beim Planjahr',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 1, 5, 8),
        vorbereiten: (db) async {
          await ladeMappe(db);
          // Die Testapp stellt das Planjahr auf das Jahr der Uhr.
          await db.setzeEinstellung(Einstellung.planjahr, '2026');
          await db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2027, 1, 5),
                beschreibung: 'Wocheneinkauf',
                kategorie: 'Lebensmittel',
                typ: 'Ausgabe',
                betrag: 4321,
              ));
        },
      );
      await _oeffneJahresplan(tester);
      expect(find.text('Jahresplan 2026'), findsOneWidget);
      // Die Buchung im Januar 2027 gehört nicht zum Ist 2026.
      expect(find.text('5.359'), findsNWidgets(2));
      expect(find.text('4.321'), findsNothing);

      await _vorschau(tester);
      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.text('Ist'), findsNothing);
      expect(find.text('4.321'), findsNothing);
      expect(find.text('6.664'), findsNWidgets(12));

      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Planjahr 2026'), findsOneWidget);
      expect(find.text('Cashflow 2026 – Plan'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(10) sind alle Abrechnungen früher, sagt die Tabelle es', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 'Heizkostenabrechnung 2024', DateTime.utc(2025, 9, 15), -180);
        await _abrechnung(db, 'Wasserabrechnung 2025', DateTime.utc(2026, 1, 1), 40);
        await _abrechnung(db, 'Nebenkostenabrechnung 2025', DateTime.utc(2026, 11, 14), -240);
      });
      await _oeffneJahresplan(tester);
      // Im Planjahr ist nur die von 2025 früher; fällig am 01.01. zählt zum Jahr.
      expect(find.text('Heizkostenabrechnung 2024'), findsNothing);
      expect(find.text('Wasserabrechnung 2025'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung 2025'), findsOneWidget);
      expect(find.text('Frühere anzeigen (1)'), findsOneWidget);

      await _vorschau(tester);
      expect(find.text('Heizkostenabrechnung 2024'), findsNothing);
      expect(find.text('Wasserabrechnung 2025'), findsNothing);
      expect(find.text('Nebenkostenabrechnung 2025'), findsNothing);
      expect(find.text('Keine Abrechnungen ab 2027 – frühere sind ausgeblendet.'), findsOneWidget);
      expect(find.text('Frühere anzeigen (3)'), findsOneWidget);
      expect(find.textContaining(_satzOhneAbrechnung), findsOneWidget);

      await _tippe(tester, find.text('Frühere anzeigen (3)'));
      expect(find.text('Heizkostenabrechnung 2024'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung 2025'), findsOneWidget);
      expect(find.text('Keine Abrechnungen ab 2027 – frühere sind ausgeblendet.'), findsNothing);
      expect(find.text('Frühere ausblenden'), findsOneWidget);

      // Eingeblendet bleibt eingeblendet, auch zurück im Planjahr.
      await _vorschau(tester, chip: '2026 · Planjahr');
      expect(find.text('Heizkostenabrechnung 2024'), findsOneWidget);
      expect(find.text('Frühere ausblenden'), findsOneWidget);
      await beendeApp(tester);
    });
  });
}
