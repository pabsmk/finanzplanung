// Das Fenster lässt sich nicht kleiner als 1100 × 700 ziehen. Mit mehreren
// Konten zeigen Haushaltsbuch, Kontoimport, Konten und Hilfe mehr als mit
// einem; auch dann muss jede Fläche bei dieser Größe ohne Überlauf auskommen.
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_ansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_ansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/stichwort_dialog.dart';
import 'package:finanzplanung/ui/hilfe/hilfethemen.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/kontofilter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  // Bei 700 Höhe liegt vieles erst nach dem Rollen im Bild.
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

void _ohneUeberlauf(WidgetTester tester, String flaeche) =>
    expect(tester.takeException(), isNull, reason: flaeche);

/// Startet den Beispielhaushalt und stellt das Fenster auf 1100 × 700.
Future<void> _starte(WidgetTester tester) async {
  await starteBeispielhaushalt(tester);
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  _ohneUeberlauf(tester, 'Start');
}

Future<void> _modul(WidgetTester tester, String titel) => _tippe(
    tester, find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel)));

/// Wählt im Kontofilter den Eintrag [eintrag].
Future<void> _filter(WidgetTester tester, String eintrag) async {
  await _tippe(tester, find.byType(Kontofilter));
  await _tippe(tester, find.widgetWithText(MenuItemButton, eintrag));
}

Future<void> _schliesse(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(find.byType(Dialog), findsNothing);
}

void main() {
  testWidgets('jedes Modul passt mit mehreren Konten in ein Fenster von 1100 × 700',
      (tester) async {
    await _starte(tester);
    for (final modul in Modul.values) {
      await _modul(tester, modul.titel);
      _ohneUeberlauf(tester, modul.titel);
      // Im Beispielhaushalt ist kein Übertrag offen; Budget und Dashboard
      // zeigen deshalb keinen Hinweis darauf.
      if (modul == Modul.budget) {
        expect(find.textContaining('zwischen deinen Konten'), findsNothing);
      }
      if (modul == Modul.dashboard) {
        expect(find.text('Kontoimport: Überträge zwischen Konten offen'), findsNothing);
      }
    }

    // Die Hilfe zeigt ab zwei Konten im Thema zum Buchen einen Absatz mehr.
    await _modul(tester, Modul.hilfe.titel);
    await _tippe(tester, find.text('Konten rückwirkend einrichten'));
    _ohneUeberlauf(tester, 'Hilfe, Konten rückwirkend einrichten');
    await _tippe(tester, find.text(hilfethemen[2].titel));
    expect(find.text('${hilfethemen[2].text}\n\n$hilfeUebertraege'), findsOneWidget);
    _ohneUeberlauf(tester, 'Hilfe, Buchen mit dem Absatz zu Überträgen');
    await beendeApp(tester);
  });

  testWidgets('das Haushaltsbuch mit mehreren Konten passt in 1100 × 700', (tester) async {
    await _starte(tester);
    await _modul(tester, 'Haushaltsbuch');
    expect(find.text('Konto'), findsWidgets);
    _ohneUeberlauf(tester, 'Haushaltsbuch mit Spalte „Konto“');
    // Im Beispielhaushalt ist kein Übertrag offen; ein Band steht deshalb nicht.
    expect(find.textContaining('zwischen deinen Konten'), findsNothing);

    await _filter(tester, 'Giro Alltag');
    _ohneUeberlauf(tester, 'Haushaltsbuch, Filter auf ein Konto');

    await _filter(tester, 'Karte alt (geschlossen am 31.03.2026)');
    await _tippe(tester, find.text('Ganzes Jahr'));
    expect(find.text('Gegenbuchung fehlt'), findsNWidgets(2));
    _ohneUeberlauf(tester, 'Haushaltsbuch mit „Gegenbuchung fehlt“');

    await _tippe(tester, find.text('Gegenbuchung fehlt').first);
    expect(find.byType(GegenbuchungFehltDialog), findsOneWidget);
    _ohneUeberlauf(tester, 'Dialog „Gegenbuchung fehlt“');
    await _schliesse(tester);
    await _filter(tester, 'Alle Konten');
    _ohneUeberlauf(tester, 'Haushaltsbuch, ganzes Jahr auf allen Konten');

    await beendeApp(tester);
  });

  testWidgets('Kontoimport und Stichwörter mit mehreren Konten passen in 1100 × 700',
      (tester) async {
    await _starte(tester);
    await _modul(tester, 'Haushaltsbuch');
    await _tippe(tester, find.text('Kontoimport'));
    expect(find.byType(KontoimportAnsicht), findsOneWidget);
    _ohneUeberlauf(tester, 'Importliste aller Konten');

    await _filter(tester, 'Giro Alltag');
    expect(find.textContaining('eingelesen bis'), findsWidgets);
    _ohneUeberlauf(tester, 'Importliste mit Filter auf ein Konto');

    await _tippe(tester, find.text('Baeckerei Korn Filiale 3'));
    expect(find.byType(ImportbuchungDialog), findsOneWidget);
    _ohneUeberlauf(tester, 'Zeilendialog einer offenen Zeile');
    await _schliesse(tester);

    await _tippe(tester, find.text('Neues Stichwort'));
    expect(find.byType(StichwortDialog), findsOneWidget);
    _ohneUeberlauf(tester, 'Stichwortdialog');
    await _schliesse(tester);

    await tester.ensureVisible(find.widgetWithText(Tabellenkopf, 'Einlesevorgänge'));
    await tester.pumpAndSettle();
    _ohneUeberlauf(tester, 'Tabelle „Einlesevorgänge“');
    await beendeApp(tester);
  });

  testWidgets('Konten und Kontoansicht passen in 1100 × 700', (tester) async {
    await _starte(tester);
    await _modul(tester, 'Haushaltsbuch');
    await _tippe(tester, find.widgetWithText(OutlinedButton, 'Konten'));
    expect(find.byType(KontenAnsicht), findsOneWidget);
    // Im Beispielhaushalt ist kein Übertrag offen.
    expect(find.textContaining(RegExp('Übertr(ag|äge) offen')), findsNothing);
    _ohneUeberlauf(tester, 'Kontenliste');

    await _tippe(tester, find.text('Giro Alltag'));
    expect(find.byType(Kontoansicht), findsOneWidget);
    _ohneUeberlauf(tester, 'Kontoansicht „Giro Alltag“');

    await _tippe(tester, find.text('Alle Konten'));
    await _tippe(tester, find.text('Visa Beispielbank'));
    expect(find.byType(Kontoansicht), findsOneWidget);
    _ohneUeberlauf(tester, 'Kontoansicht einer Kreditkarte');
    await beendeApp(tester);
  });
}
