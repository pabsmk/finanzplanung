import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/datum_feld.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Finder _kalender(String bezeichnung) =>
    find.descendant(of: _feld(bezeichnung), matching: find.byTooltip('Kalender öffnen'));

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet den Dialog „Person 1 bearbeiten“ (Geburtsdatum der Mappe: 20.08.1972).
Future<void> _personOeffnen(WidgetTester tester) async {
  await _tippe(tester, find.text('Einstellungen'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Personen'));
  await _tippe(tester, find.text('Markus'));
  expect(find.text('Person 1 bearbeiten'), findsOneWidget);
}

DatePickerDialog _kalenderdialog(WidgetTester tester) =>
    tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));

void main() {
  group('Kalender', () {
    testWidgets('öffnet auch bei einem Geburtsdatum vor 1990 und übernimmt die Wahl',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _personOeffnen(tester);

      await _tippe(tester, _kalender('Geburtsdatum'));
      expect(tester.takeException(), isNull);
      expect(_kalenderdialog(tester).initialDate, DateTime(1972, 8, 20));

      await _tippe(tester, find.text('OK'));
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(tester.widget<TextFormField>(_feld('Geburtsdatum')).controller!.text, '20.08.1972');
      await beendeApp(tester);
    });

    testWidgets('ein leeres Geburtsdatum beginnt im Kalender 1980', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _personOeffnen(tester);
      await tester.enterText(_feld('Geburtsdatum'), '');

      await _tippe(tester, _kalender('Geburtsdatum'));
      expect(tester.takeException(), isNull);
      expect(_kalenderdialog(tester).initialDate, DateTime(1980));
      await _tippe(tester, find.text('Abbrechen').last);
      expect(tester.widget<TextFormField>(_feld('Geburtsdatum')).controller!.text, '');
      await beendeApp(tester);
    });

    testWidgets('ein Datum weit nach 2100 lässt den Kalender nicht scheitern', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _personOeffnen(tester);
      await tester.enterText(_feld('Geburtsdatum'), '01.01.2200');

      await _tippe(tester, _kalender('Geburtsdatum'));
      expect(tester.takeException(), isNull);
      expect(_kalenderdialog(tester).initialDate, DateTime(2200));
      await _tippe(tester, find.text('Abbrechen').last);
      await beendeApp(tester);
    });

    testWidgets('„heute“ ist im Kalender der Stichtag, nicht die Uhr des Rechners',
        (tester) async {
      await starteApp(tester);
      await _tippe(tester, find.text('Haushaltsbuch'));
      await _tippe(tester, find.text('Neue Buchung').first);

      await _tippe(tester, _kalender('Datum'));
      expect(_kalenderdialog(tester).currentDate, DateTime(2026, 12, 3));
      await _tippe(tester, find.text('Abbrechen').last);
      await beendeApp(tester);
    });
  });

  group('Kurzform', () {
    testWidgets('im Januar ist „31.12.“ einer Buchung der Dezember davor – der Stichtag zählt, '
        'nicht das Planjahr', (tester) async {
      // Planjahr 2026 (starteApp), Uhr und Stichtag schon im Januar 2027.
      await starteApp(tester, uhr: () => DateTime(2027, 1, 5, 9));
      await _tippe(tester, find.text('Haushaltsbuch'));
      await _tippe(tester, find.text('Neue Buchung').first);

      await tester.enterText(_feld('Datum'), '31.12.');
      await _tippe(tester, _feld('Beschreibung'));
      expect(tester.widget<TextFormField>(_feld('Datum')).controller!.text, '31.12.2026');

      await _tippe(tester, _kalender('Datum'));
      expect(_kalenderdialog(tester).initialDate, DateTime(2026, 12, 31));
      expect(_kalenderdialog(tester).currentDate, DateTime(2027, 1, 5));
      await _tippe(tester, find.text('Abbrechen').last);
      await beendeApp(tester);
    });

    testWidgets('im Januar ist „31.12.“ eines freien Felds der Dezember des neuen Jahres',
        (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 1, 5, 9));
      await _tippe(tester, find.text('Einnahmen & Ausgaben'));
      await _tippe(tester, find.text('Neue Einnahme').first);

      await tester.enterText(_feld('Beginn (optional)'), '31.12.');
      await _tippe(tester, _feld('Ende (optional)'));
      expect(tester.widget<TextFormField>(_feld('Beginn (optional)')).controller!.text,
          '31.12.2027');
      await beendeApp(tester);
    });

    testWidgets('auch Querprüfungen lesen die Kurzform', (tester) async {
      await starteApp(tester);
      await _tippe(tester, find.text('Einnahmen & Ausgaben'));
      await _tippe(tester, find.text('Neue Einnahme').first);

      await tester.enterText(_feld('Beginn (optional)'), '1.6.');
      await tester.enterText(_feld('Ende (optional)'), '1.3.');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Ende liegt vor dem Beginn'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Beginn (optional)')).controller!.text,
          '01.06.2026');

      await tester.enterText(_feld('Ende (optional)'), '1.3.27');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Ende liegt vor dem Beginn'), findsNothing);
      await beendeApp(tester);
    });
  });

  testWidgets('eine eigene Prüfung des leeren Felds gilt statt der Pflicht; ohne sie wie bisher',
      (tester) async {
    final formular = GlobalKey<FormState>();
    final controller = TextEditingController();
    await tester.pumpWidget(ProviderScope(
      overrides: [stichtagProvider.overrideWithValue(DateTime.utc(2026, 11, 20))],
      child: MaterialApp(
        theme: appThema(),
        home: Scaffold(
          body: Form(
            key: formular,
            child: Column(
              children: [
                DatumFeld(
                  controller: controller,
                  bezeichnung: 'Mit Prüfung',
                  kalenderStart: DateTime.utc(2026, 11, 20),
                  pflicht: true,
                  leerPruefen: () => 'Fehlt – gehört zum anderen Feld.',
                ),
                DatumFeld(
                  controller: TextEditingController(),
                  bezeichnung: 'Pflicht',
                  kalenderStart: DateTime.utc(2026, 11, 20),
                  pflicht: true,
                ),
                DatumFeld(
                  controller: TextEditingController(),
                  bezeichnung: 'Frei',
                  kalenderStart: DateTime.utc(2026, 11, 20),
                ),
              ],
            ),
          ),
        ),
      ),
    ));

    expect(formular.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.text('Fehlt – gehört zum anderen Feld.'), findsOneWidget);
    // Nur das Pflichtfeld ohne eigene Prüfung meldet den bisherigen Text.
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    // Ein gefülltes Feld prüft wie bisher; die eigene Prüfung gilt nur leer.
    controller.text = '31.02.2026';
    formular.currentState!.validate();
    await tester.pump();
    expect(find.text('Fehlt – gehört zum anderen Feld.'), findsNothing);
    expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);
  });
}
