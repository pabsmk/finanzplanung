import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffnePosten(WidgetTester tester) async {
  await tester.tap(find.text('Einnahmen & Ausgaben'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

const _altersrente = 'Altersrente Petra (netto vor Steuer)';

/// Die Mappe und dazu eine Rentenzahlung im November, die 40,65 € über dem
/// Plan von 1.086,86 € liegt.
Future<void> _mappeMitRenteneingang(AppDatenbank db) async {
  await ladeMappe(db);
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: DateTime.utc(2026, 11, 30),
        beschreibung: 'Rente Petra',
        kategorie: 'Rente',
        typ: buchungstypEinnahme,
        betrag: 1127.51,
      ));
}

void main() {
  testWidgets('Kopfzeile zeigt die Monatssummen der Finanzmappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    // Einnahmen im Dezember laut Jahresplan, laufende Ausgaben laut Dashboard.
    expect(find.textContaining('Einnahmen 6.664,19'), findsOneWidget);
    expect(find.textContaining('laufende Ausgaben 3.295,36'), findsOneWidget);
    expect(find.text('Einnahmen · 8'), findsOneWidget);
    expect(find.text('Ausgaben · 14'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Einnahmen zeigen Monatswert, Zeitraum und Status', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    // Jährliches Weihnachtsgeld von 1.400 € zählt mit 116,67 € im Monat.
    expect(find.text('Weihnachtsgeld (netto)'), findsOneWidget);
    expect(find.textContaining('116,67'), findsOneWidget);
    // Der befristete Nebenjob ist seit Ende Juni beendet.
    expect(find.text('bis 30.06.2026'), findsOneWidget);
    expect(find.text('beendet'), findsOneWidget);
    expect(find.text('ab 01.06.2025'), findsOneWidget);
    // Die Spalte „Art“ gibt es nur bei Ausgaben.
    expect(find.text('Art'), findsNothing);

    await tester.tap(find.text('Nur aktive'));
    await tester.pumpAndSettle();
    expect(find.text('Nebenjob'), findsNothing);
    expect(find.text('Kindergeld'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der Reiter Ausgaben zeigt die Kostenart, die Suche findet nach Kategorie',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);
    await tester.tap(find.text('Ausgaben · 14'));
    await tester.pumpAndSettle();

    expect(find.text('Art'), findsOneWidget);
    expect(find.text('Warmmiete'), findsOneWidget);
    expect(find.text('Variabel'), findsWidgets);
    expect(find.text('Neue Ausgabe'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'mobilität');
    await tester.pumpAndSettle();
    expect(find.text('Warmmiete'), findsNothing);
    expect(find.text('Tanken'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine neue jährliche Ausgabe zählt mit einem Zwölftel', (tester) async {
    await starteApp(tester);
    await _oeffnePosten(tester);
    expect(find.text('Noch keine Einnahmen'), findsOneWidget);
    await tester.tap(find.text('Ausgaben · 0'));
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Ausgaben'), findsOneWidget);

    await tester.tap(find.text('Neue Ausgabe').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsNWidgets(2)); // Bezeichnung und Kategorie
    expect(find.text('Betrag angeben, z. B. 120,00'), findsOneWidget);

    await tester.enterText(_feld('Bezeichnung'), 'Kfz-Steuer');
    await tester.enterText(_feld('Betrag'), '120');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mobilität').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Intervall'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('jährlich').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Monatswert 10,00'), findsOneWidget);
    expect(find.textContaining('zählt unbefristet'), findsOneWidget);

    // Ein Ende vor dem Beginn wird abgelehnt.
    await tester.enterText(_feld('Beginn (optional)'), '01.01.2027');
    await tester.enterText(_feld('Ende (optional)'), '31.12.2026');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Ende liegt vor dem Beginn'), findsOneWidget);

    await tester.enterText(_feld('Ende (optional)'), '');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Kfz-Steuer'), findsOneWidget);
    expect(find.text('Ausgaben · 1'), findsOneWidget);
    expect(find.text('ab 01.01.2027'), findsOneWidget);
    // Beginnt erst im nächsten Jahr: noch nicht in der Monatssumme.
    expect(find.text('ab 01/2027'), findsOneWidget);
    expect(find.textContaining('laufende Ausgaben 0,00'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Posten lässt sich ändern und löschen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    await tester.tap(find.text('Kindergeld'));
    await tester.pumpAndSettle();
    expect(find.text('Einnahme bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Betrag'), '518');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    // 259 € mehr als zuvor.
    expect(find.textContaining('Einnahmen 6.923,19'), findsOneWidget);

    await tester.tap(find.text('Kindergeld'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Einnahme löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    expect(find.text('Kindergeld'), findsNothing);
    expect(find.text('Einnahmen · 7'), findsOneWidget);
    expect(find.textContaining('Einnahmen 6.405,19'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Einnahmen zeigen den jüngsten Eingang aus dem Haushaltsbuch', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);

    // Beide Gehälter und das Kindergeld sind im November wie geplant gebucht;
    // für die übrigen Einnahmen gibt es keine Buchung und damit keinen Befund.
    expect(find.text('Eingang November 2026 wie geplant'), findsNWidgets(3));
    expect(find.textContaining('Eingang November 2026:'), findsNothing);

    // Ohne abweichenden Eingang weist der Dialog auf nichts hin.
    await tester.tap(find.text('Kindergeld'));
    await tester.pumpAndSettle();
    expect(find.textContaining('als geplant'), findsNothing);
    expect(find.text('Betrag ändern ab …'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein abweichender Eingang führt vom Dashboard bis zum neuen Betrag', (tester) async {
    await starteApp(tester, vorbereiten: _mappeMitRenteneingang);

    expect(find.text('1 Einnahme'), findsOneWidget);
    await _tippe(tester, find.text('Einnahmen: Eingang weicht vom Plan ab'));
    expect(find.text('Neue Einnahme'), findsOneWidget);
    expect(
      find.text('Eingang November 2026: ${euro(1127.51)} (${euroMitVorzeichen(40.65)})'),
      findsOneWidget,
    );

    await tester.tap(find.text(_altersrente));
    await tester.pumpAndSettle();
    expect(
      find.text('Eingang November 2026: ${euro(1127.51)} – ${euro(40.65)} mehr als geplant.'),
      findsOneWidget,
    );

    // „Betrag ändern“ ist mit dem Eingang und seinem Monat vorbelegt.
    await tester.tap(find.text('Betrag ändern ab …'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '1.127,51'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '01.11.2026'), findsOneWidget);
    expect(
      find.text('Bis 31.10.2026 gelten ${euro(1086.86)}, ab 01.11.2026 ${euro(1127.51)}.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Betrag ändern'));
    await tester.pumpAndSettle();

    // Beide Dialoge sind zu; der bisherige Eintrag endet, der neue schließt an.
    expect(find.text('Einnahme bearbeiten'), findsNothing);
    expect(find.text('Einnahmen · 9'), findsOneWidget);
    expect(find.text(_altersrente), findsNWidgets(2));
    expect(find.text('01.06.2025 – 31.10.2026'), findsOneWidget);
    expect(find.text('ab 01.11.2026'), findsOneWidget);
    expect(find.text('beendet'), findsNWidgets(2));
    // 40,65 € mehr im Monat als die 6.664,19 € zuvor.
    expect(find.textContaining('Einnahmen 6.704,84'), findsOneWidget);
    // Der Eingang passt jetzt zum Plan – auch für das Dashboard.
    expect(find.text('Eingang November 2026 wie geplant'), findsNWidgets(4));
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Einnahmen: Eingang weicht vom Plan ab'), findsOneWidget);
    expect(find.text('1 Einnahme'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Betrag ändern gilt ab dem Monatsersten und prüft den Zeitraum', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffnePosten(tester);
    final aendern = find.widgetWithText(FilledButton, 'Betrag ändern');

    Future<void> oeffne(String posten) async {
      await tester.tap(find.text(posten));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Betrag ändern ab …'));
      await tester.pumpAndSettle();
    }

    Future<void> schliesse() async {
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Abbrechen').last);
        await tester.pumpAndSettle();
      }
    }

    await oeffne('Kindergeld');
    // Vorgabe ist der Erste des Folgemonats.
    expect(find.widgetWithText(TextFormField, '01.01.2027'), findsOneWidget);
    expect(find.text('bisher ${euro(259)} · monatlich'), findsOneWidget);
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Betrag angeben, z. B. 120,00'), findsOneWidget);
    await tester.enterText(_feld('Neuer Betrag'), '259');
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Das ist der bisherige Betrag'), findsOneWidget);

    // Ein Tag mitten im Monat zählt als sein Monatserster.
    await tester.enterText(_feld('Neuer Betrag'), '255');
    await tester.enterText(_feld('Gültig ab'), '15.02.2027');
    await tester.pump();
    expect(
      find.text('Bis 31.01.2027 gelten ${euro(259)}, ab 01.02.2027 ${euro(255)}.'),
      findsOneWidget,
    );
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Kindergeld'), findsNWidgets(2));
    expect(find.text('bis 31.01.2027'), findsOneWidget);
    expect(find.text('ab 01.02.2027'), findsOneWidget);
    expect(find.text('ab 02/2027'), findsOneWidget);
    // Zum Stichtag im Dezember zählt weiter der bisherige Betrag.
    expect(find.textContaining('Einnahmen 6.664,19'), findsOneWidget);

    // Der Nebenjob ist seit Juni beendet, die Rente begann erst im Juni 2025.
    await oeffne('Nebenjob');
    await tester.enterText(_feld('Neuer Betrag'), '500');
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Endet schon am 30.06.2026'), findsOneWidget);
    await schliesse();

    await oeffne(_altersrente);
    await tester.enterText(_feld('Neuer Betrag'), '1100');
    await tester.enterText(_feld('Gültig ab'), '20.06.2025');
    await tester.tap(aendern);
    await tester.pumpAndSettle();
    expect(find.text('Beginnt erst am 01.06.2025 – Betrag dort ändern'), findsOneWidget);
    await schliesse();
    expect(find.text('Einnahmen · 9'), findsOneWidget);
    await beendeApp(tester);
  });
}
