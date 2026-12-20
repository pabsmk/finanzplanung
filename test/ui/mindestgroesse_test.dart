// Das Fenster lässt sich nicht kleiner als 1100 × 700 ziehen. Jedes Modul
// muss bei dieser Größe ohne Überlauf auskommen.
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

void main() {
  testWidgets('jedes Modul passt in ein Fenster von 1100 × 700', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Start');

    for (final modul in Modul.values) {
      final eintrag = find.descendant(
        of: find.byType(Seitenleiste),
        matching: find.text(modul.titel),
      );
      // Bei 700 Höhe rollt die Seitenleiste.
      await tester.ensureVisible(eintrag);
      await tester.pumpAndSettle();
      await tester.tap(eintrag);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: modul.titel);
    }
    await beendeApp(tester);
  });

  testWidgets('Termine, Verlauf und ihre Dialoge passen in 1100 × 700', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    Future<void> tippe(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await tester.pumpAndSettle();
    }

    Future<void> suchen(String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pumpAndSettle();
    }

    void ohneUeberlauf(String wo) => expect(tester.takeException(), isNull, reason: wo);
    Finder imDialog(String text) =>
        find.descendant(of: find.byType(Dialog), matching: find.text(text));

    await tippe(
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Termine & Fristen')),
    );
    ohneUeberlauf('Liste mit Häkchen');

    await suchen('freistellungsauftrag');
    await tippe(find.byTooltip('Abhaken'));
    // Der knappste Fall: ein Fehler unter „Erledigt am“.
    await tester.enterText(find.widgetWithText(TextFormField, 'Erledigt am'), '04.12.2026');
    await tippe(find.text('Abhaken'));
    expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
    ohneUeberlauf('Termin erledigt');
    await tester.enterText(find.widgetWithText(TextFormField, 'Erledigt am'), '03.12.2026');
    await tester.enterText(find.widgetWithText(TextFormField, 'Notiz'), 'Bei beiden Banken');
    await tippe(find.text('Abhaken'));

    await suchen('Kündigungsfrist: Strom');
    await tippe(find.byTooltip('Läuft weiter oder gekündigt'));
    ohneUeberlauf('Zeilenmenü');
    await tippe(find.text('Läuft weiter …'));
    ohneUeberlauf('Frist geprüft – läuft weiter');
    await tippe(find.text('Abbrechen'));

    // Zwei Hinweise übereinander.
    await suchen('pflichtabgabe');
    await tippe(find.byTooltip('Abhaken'));
    expect(imDialog('Termin erledigt'), findsOneWidget);
    ohneUeberlauf('Termin erledigt mit Hinweis zur Steuer');
    await tippe(find.text('Abbrechen'));

    await suchen('');
    await tippe(find.widgetWithText(AuswahlChip, 'Eigene Termine'));
    ohneUeberlauf('Eigene Termine');
    await tippe(find.widgetWithText(AuswahlChip, 'Erledigt'));
    ohneUeberlauf('Verlauf');
    await tippe(find.text('Freistellungsauftrag & Sparer-Pauschbetrag prüfen'));
    expect(imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
    ohneUeberlauf('Erledigten Termin bearbeiten');
    await tippe(find.text('Zurücknehmen'));
    expect(find.text('Haken zurücknehmen?'), findsOneWidget);
    ohneUeberlauf('Haken zurücknehmen?');
    await tippe(find.text('Abbrechen').last);
    await tippe(find.text('Abbrechen'));

    await tippe(find.byTooltip('Benachrichtigungen'));
    expect(imDialog('Benachrichtigungen'), findsWidgets);
    ohneUeberlauf('Benachrichtigungen');
    await tippe(find.text('Abbrechen'));

    // Der Termindialog im knappsten Fall: „alle … Monate“ mit zwei Fehlern
    // und einer vierzeiligen Notiz.
    await tippe(find.text('Neuer Termin'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Termin'), 'Personalausweis');
    await tester.enterText(find.widgetWithText(TextFormField, 'Datum'), '15.03.2027');
    await tippe(find.byType(DropdownButtonFormField<int?>));
    await tippe(find.text('alle … Monate').last);
    await tester.enterText(find.widgetWithText(TextFormField, 'Abstand'), '0');
    await tester.enterText(find.widgetWithText(TextFormField, 'Bis'), '01.01.2027');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notiz'),
      'Erste Zeile\nZweite Zeile\nDritte Zeile\nVierte Zeile',
    );
    await tippe(find.text('Speichern'));
    expect(find.text('Ganze Zahl von 1 bis 240'), findsOneWidget);
    expect(find.text('„Bis“ liegt vor dem Datum'), findsOneWidget);
    ohneUeberlauf('Termindialog');
    await tippe(find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('die leeren Termine passen in 1100 × 700', (tester) async {
    await starteApp(tester);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Termine & Fristen')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Termine'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });
}
