import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_screen.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/jahresplan/abrechnung_dialog.dart';
import 'package:finanzplanung/ui/kredite/kredit_dialog.dart';
import 'package:finanzplanung/ui/kredite/kreditzahlung_dialog.dart';
import 'package:finanzplanung/ui/posten/posten_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/shell/umstellung_dialog.dart';
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart';
import 'package:finanzplanung/ui/termine/termin_dialog.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_dialoge.dart';
import 'package:finanzplanung/ui/versicherungen/versicherung_dialog.dart';
import 'package:finanzplanung/ui/vertraege/vertrag_dialog.dart';
import 'package:finanzplanung/ui/vertraege/zahlung_dialog.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_dialoge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, String modul) => _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text(modul)),
    );

/// Drückt [taste] mit gehaltener Strg-Taste; `true`, wenn jemand die Taste
/// verbraucht hat.
Future<bool> _strg(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  final verbraucht = await tester.sendKeyEvent(taste);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
  return verbraucht;
}

/// Schließt den offenen Dialog über „Abbrechen“.
Future<void> _abbrechen(WidgetTester tester) async {
  await _tippe(
    tester,
    find.descendant(of: find.byType(Dialog), matching: find.text('Abbrechen')),
  );
  expect(find.byType(Dialog), findsNothing);
}

/// Das Eingabefeld im Suchfeld des sichtbaren Moduls.
TextField _suchfeld(WidgetTester tester) => tester.widget<TextField>(
      find.descendant(of: find.byType(Suchfeld), matching: find.byType(TextField)),
    );

void main() {
  testWidgets('Seitenleiste zeigt alle Module, Dashboard ist geöffnet', (tester) async {
    await starteApp(tester);

    for (final modul in Modul.values) {
      expect(find.text(modul.titel), findsAtLeastNWidgets(1), reason: modul.titel);
    }
    // Die Gruppen folgen dem Thema – die Ausbaustufen des Projekts stehen nicht im Menü.
    final leiste = find.byType(Seitenleiste);
    for (final titel in ['ÜBERSICHT', 'HAUSHALT', 'VERMÖGEN & WOHNEN', 'STEUER & VORSORGE']) {
      expect(find.descendant(of: leiste, matching: find.text(titel)), findsOneWidget);
    }
    expect(find.textContaining('AUSBAUSTUFE'), findsNothing);
    expect(
      [for (final m in Modul.values) if (m.gruppe == Modulgruppe.haushalt) m.titel],
      ['Einnahmen & Ausgaben', 'Verträge', 'Kredite & Tilgungsplan', 'Haushaltsbuch', 'Budget'],
    );
    // Ohne Daten erklärt das Dashboard den ersten Schritt.
    expect(find.text('Noch keine Daten'), findsOneWidget);
    expect(find.text('Stichtag 03.12.2026 · Planjahr 2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Klick in der Seitenleiste öffnet das Modul', (tester) async {
    await starteApp(tester);

    // Auch ein Modul aus der letzten Gruppe hat seinen eigenen Screen.
    await tester.tap(find.text('Versicherungscheck'));
    await tester.pumpAndSettle();
    expect(find.text('Bedarfsliste'), findsOneWidget);
    expect(find.text('Noch keine Daten'), findsNothing);

    // Die Bedarfsliste hat selbst eine Spalte „Verträge“.
    await tester.tap(
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Verträge')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Verträge'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Tastenkürzel', () {
    testWidgets('Strg+N öffnet „Neu“ des sichtbaren Moduls – außer über einem Dialog',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);

      expect(find.byType(DashboardScreen), findsOneWidget);
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(BuchungDialog), findsOneWidget);
      // Über dem Dialog öffnet sich kein zweiter.
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(Dialog), findsOneWidget);
      await _abbrechen(tester);

      for (final (modul, dialog) in [
        ('Jahresplan', AbrechnungDialog),
        ('Verträge', VertragDialog),
        ('Termine & Fristen', TerminDialog),
        ('Haushaltsbuch', BuchungDialog),
        ('Steuer', BelegDialog),
        ('Vermögen & Sparziele', PositionDialog),
        ('Zähler & Nebenkosten', ZaehlerDialog),
        ('Versicherungscheck', VersicherungDialog),
      ]) {
        await _oeffne(tester, modul);
        await _strg(tester, LogicalKeyboardKey.keyN);
        expect(find.byType(dialog), findsOneWidget, reason: modul);
        await _abbrechen(tester);
      }
      await _oeffne(tester, 'Termine & Fristen');
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neuer Termin')),
        findsOneWidget,
      );
      await _abbrechen(tester);

      // Je Reiter das passende „Neu“.
      await _oeffne(tester, 'Einnahmen & Ausgaben');
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(PostenDialog), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neue Einnahme')),
        findsOneWidget,
      );
      await _abbrechen(tester);
      await _tippe(tester, find.textContaining('Ausgaben · '));
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neue Ausgabe')),
        findsOneWidget,
      );
      await _abbrechen(tester);
      await beendeApp(tester);
    });

    testWidgets('Strg+N tut nichts ohne „Neu“ und nichts zusammen mit Alt', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);

      for (final modul in ['Budget', 'Einstellungen', 'Hilfe']) {
        await _oeffne(tester, modul);
        expect(await _strg(tester, LogicalKeyboardKey.keyN), isFalse, reason: modul);
        expect(find.byType(Dialog), findsNothing, reason: modul);
      }

      await _oeffne(tester, 'Verträge');
      // AltGr meldet sich unter Windows als Strg+Alt.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      // Der Kontoimport bietet kein „Neu“ an, auch wenn das Haushaltsbuch es hat.
      await _oeffne(tester, 'Haushaltsbuch');
      await _tippe(tester, find.text('Kontoimport'));
      expect(find.text('CSV-Datei wählen'), findsWidgets);
      await _strg(tester, LogicalKeyboardKey.keyN);
      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('über einer offenen Auswahlliste tun die Kürzel nichts', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Termine & Fristen');

      await _tippe(tester, find.text('Vorschau: 24 Monate'));
      expect(find.text('36 Monate'), findsOneWidget);
      await _strg(tester, LogicalKeyboardKey.keyN);
      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(find.byType(Dialog), findsNothing);
      expect(_suchfeld(tester).focusNode!.hasFocus, isFalse);

      await _tippe(tester, find.text('12 Monate'));
      expect(find.text('36 Monate'), findsNothing);
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(TerminDialog), findsOneWidget);
      await _abbrechen(tester);
      await beendeApp(tester);
    });

    testWidgets('solange der Dialog nach der Umstellung offen ist, tun die Kürzel nichts',
        (tester) async {
      final bericht = Umstellungsbericht(
        von: 14,
        nach: AppDatenbank.schema,
        kopie: 'finanzplanung-vor-update-schema14-2026-12-03.sqlite',
        pruefung: const Pruefergebnis(dateiInOrdnung: true, verglichen: true, abweichungen: []),
      );
      await starteApp(
        tester,
        vorbereiten: (db) => db.merkeUmstellungsbericht(bericht),
        ueberschreiben: [
          datenbankstartProvider.overrideWith(
            (ref) async => Startergebnis(ordner: r'D:\Finanzdaten', bericht: bericht),
          ),
        ],
      );
      expect(find.byType(UmstellungDialog), findsOneWidget);

      await _strg(tester, LogicalKeyboardKey.keyN);
      await _strg(tester, LogicalKeyboardKey.keyF);
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(find.byType(UmstellungDialog), findsOneWidget);
      expect(find.byType(BuchungDialog), findsNothing);
      expect(find.byType(DashboardScreen), findsOneWidget);

      await _tippe(tester, find.text('OK'));
      expect(find.byType(Dialog), findsNothing);
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(BuchungDialog), findsOneWidget);
      await _abbrechen(tester);
      await beendeApp(tester);
    });

    testWidgets('Strg+F setzt die Schreibmarke ins Suchfeld', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Einnahmen & Ausgaben');
      await _tippe(tester, find.textContaining('Ausgaben · '));
      expect(_suchfeld(tester).focusNode!.hasFocus, isFalse);

      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(_suchfeld(tester).focusNode!.hasFocus, isTrue);
      expect(find.text('Warmmiete'), findsOneWidget);
      tester.testTextInput.enterText('mobilität');
      await tester.pumpAndSettle();
      expect(find.text('Warmmiete'), findsNothing);
      expect(find.text('Tanken'), findsOneWidget);

      // Ein zweites Mal markiert den Suchtext, damit er sich gleich überschreiben lässt.
      _suchfeld(tester).controller!.selection = const TextSelection.collapsed(offset: 3);
      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(
        _suchfeld(tester).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 9),
      );
      // Strg+N wirkt auch aus dem Suchfeld heraus.
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(PostenDialog), findsOneWidget);
      await _abbrechen(tester);

      for (final (modul, hinweis) in [
        ('Verträge', 'Vertrag, Nummer oder Notiz suchen'),
        ('Haushaltsbuch', 'Buchung oder Kategorie suchen'),
        ('Termine & Fristen', 'Termin, Bereich oder Notiz suchen'),
      ]) {
        await _oeffne(tester, modul);
        await _strg(tester, LogicalKeyboardKey.keyF);
        expect(_suchfeld(tester).focusNode!.hasFocus, isTrue, reason: modul);
        expect(find.text(hinweis), findsOneWidget, reason: modul);
      }
      await beendeApp(tester);
    });

    testWidgets('Strg+F wechselt in der Steuer zu den Belegen', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Steuer');
      expect(find.byType(Suchfeld), findsNothing);

      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(find.text('Beleg oder Kategorie suchen'), findsOneWidget);
      expect(_suchfeld(tester).focusNode!.hasFocus, isTrue);
      await beendeApp(tester);
    });

    testWidgets('Strg+F wechselt in den Einstellungen zu den Steuerparametern', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Einstellungen');
      expect(find.byType(Suchfeld), findsNothing);

      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(find.text('Parameter suchen'), findsOneWidget);
      expect(_suchfeld(tester).focusNode!.hasFocus, isTrue);
      await beendeApp(tester);
    });

    testWidgets('Strg+F tut nichts, solange das Modul kein Suchfeld zeigt', (tester) async {
      await starteApp(tester);

      for (final modul in [
        'Verträge',
        'Haushaltsbuch',
        'Termine & Fristen',
        'Kredite & Tilgungsplan',
      ]) {
        await _oeffne(tester, modul);
        // Ohne Suchfeld bleibt die Taste unverbraucht – und kein Fokus wartet
        // darauf, dass später eins erscheint.
        expect(await _strg(tester, LogicalKeyboardKey.keyF), isFalse, reason: modul);
        expect(find.byType(Suchfeld), findsNothing, reason: modul);
        expect(tester.takeException(), isNull, reason: modul);
      }
      expect(find.text('Noch keine Kredite'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('nach einem Modulwechsel gilt das neue Modul', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);

      await _oeffne(tester, 'Verträge');
      await _oeffne(tester, 'Kredite & Tilgungsplan');
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(KreditDialog), findsOneWidget);
      expect(find.byType(VertragDialog), findsNothing);
      await _abbrechen(tester);

      // In der Detailansicht eines Kredits erfasst Strg+N eine Zahlung.
      await _tippe(tester, find.text('Autokredit').first);
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(KreditzahlungDialog), findsOneWidget);
      await _abbrechen(tester);
      await beendeApp(tester);
    });

    testWidgets('in der Ansicht eines Vertrags erfasst Strg+N eine Zahlung auf ihn',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Verträge');
      await _tippe(tester, find.text('Strom'));

      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(ZahlungDialog), findsOneWidget);
      expect(find.byType(VertragDialog), findsNothing);
      expect(
        find.descendant(
          of: find.byType(DropdownButtonFormField<int>),
          matching: find.text('Strom'),
        ),
        findsOneWidget,
      );
      await _abbrechen(tester);

      // Die Ansicht hat kein Suchfeld: Strg+F bleibt frei.
      expect(await _strg(tester, LogicalKeyboardKey.keyF), isFalse);
      expect(find.byType(Suchfeld), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Strg+F holt das Suchfeld ins Bild', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffne(tester, 'Steuer');
      await _tippe(tester, find.text('Belege'));
      final fenster = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Suchfeld)).bottom, lessThan(0));

      await _strg(tester, LogicalKeyboardKey.keyF);
      expect(_suchfeld(tester).focusNode!.hasFocus, isTrue);
      final feld = tester.getRect(find.byType(Suchfeld));
      expect(feld.top, greaterThanOrEqualTo(0));
      expect(feld.bottom, lessThanOrEqualTo(fenster.height));
      await beendeApp(tester);
    });
  });

  test('„Konten“ und „Kontoimport“ setzen sich gegenseitig zurück', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final auswahl = container.read(ausgewaehltesModulProvider.notifier);

    auswahl.oeffneKontoimport();
    auswahl.oeffneKonten();
    expect(container.read(ausgewaehltesModulProvider), Modul.haushaltsbuch);
    expect(auswahl.kontenZuerst, isTrue);
    expect(auswahl.kontoimportZuerst, isFalse);

    auswahl.oeffneKontoimport();
    expect(auswahl.kontenZuerst, isFalse);
    expect(auswahl.kontoimportZuerst, isTrue);

    auswahl.oeffneKonten();
    auswahl.waehle(Modul.haushaltsbuch);
    expect((auswahl.kontenZuerst, auswahl.kontoimportZuerst), (false, false));

    auswahl.oeffneKonten();
    auswahl.oeffneAusgaben();
    expect((auswahl.kontenZuerst, auswahl.kontoimportZuerst), (false, false));
    expect(auswahl.ausgabenZuerst, isTrue);
  });
}
