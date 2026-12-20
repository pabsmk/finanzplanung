import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'stand_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Bezeichnung, Wert und Zusatz der vier Kennzahlen im Kopf.
List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Werte der Karte „Bestand und Schulden“ nach Bezeichnung.
Map<String, String> _bestand(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

/// Texte der Status-Chips in der Karte „Hinweise“, von oben nach unten.
List<String> _hinweise(WidgetTester tester) =>
    [for (final c in tester.widgetList<StatusChip>(find.byType(StatusChip))) c.text];

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('dashboard') as Map<String, dynamic>;
  double zahl(String name) => (soll[name] as num).toDouble();

  testWidgets('zeigt die Kennzahlen des Blatts Dashboard', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    expect(find.text('Stichtag 03.12.2026 · Planjahr 2026'), findsOneWidget);
    expect(_kennzahlen(tester), [
      (
        'Ø Einnahmen pro Monat',
        euro(zahl('einnahmenMonat')),
        'Planjahr, inkl. Sonderzahlungen',
      ),
      ('Ø Ausgaben pro Monat', euro(zahl('ausgabenMonat')), 'Laufende Ausgaben und Verträge'),
      ('Frei verfügbar pro Monat', euro(zahl('freiMonat')), 'Sparziel ${euroGanz(500)} erreicht'),
      (
        'Sparquote',
        prozent(zahl('sparquote'), nachkommastellen: 1),
        'Anteil frei verfügbar am Einkommen',
      ),
    ]);
    // 6.889,19 € Einnahmen, 3.630,34 € Ausgaben, 2.642,10 € frei, 38,4 % Sparquote.
    expect(find.textContaining('6.889,19'), findsOneWidget);
    expect(find.textContaining('38,4'), findsOneWidget);

    expect(_bestand(tester), {
      'Kontostand 31.12. (Plan)': euro(zahl('kontostandJahresende')),
      'Restschuld Kredite': euro(zahl('restschuld')),
      'Davon getilgt': prozent(0.54),
      'Kreditraten pro Monat': euro(zahl('kreditratenMonat')),
      'Zinsen im Planjahr': euro(811.51),
    });
    expect('Davon getilgt: ${_bestand(tester)['Davon getilgt']}'.replaceAll('\u00A0', ' '),
        soll['getilgtHinweis']);
    await beendeApp(tester);
  });

  testWidgets('Cashflow und Ausgaben nach Kategorie stammen aus Plan und Stichtag', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    final kategorien = mappe.bereich('dashboardKategorien') as Map<String, dynamic>;

    expect(find.text('Cashflow 2026 – Plan'), findsOneWidget);
    for (final monat in ['Jan', 'Jun', 'Dez']) {
      expect(find.text(monat), findsOneWidget);
    }

    final summe = (kategorien['summeGesamt'] as num).toDouble();
    expect(find.text('Summe ${euro(summe)}'), findsOneWidget);
    // Jede Kategorie der Mappe hat Ausgaben; dazu kommt die Zeile der Kreditraten.
    for (final k in (kategorien['zeilen'] as List).cast<Map<String, dynamic>>()) {
      expect(find.text(k['kategorie'] as String), findsOneWidget);
      expect(find.text(euro((k['gesamt'] as num).toDouble())), findsOneWidget);
    }
    expect(find.text('Kreditraten'), findsOneWidget);
    // Wohnen ist mit 1.150 € der größte Posten: 27 % von 4.234,38 €.
    expect(find.text(prozent(1150 / summe)), findsOneWidget);
    expect(prozent(1150 / summe), startsWith('27'));
    await beendeApp(tester);
  });

  testWidgets('die Hinweise zählen wie die Mappe und führen in ihr Modul', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    expect(find.text('Kündigungsfristen in den nächsten 60 Tagen'), findsOneWidget);
    expect(find.text('Kredite: Ausgleich zwischen Markus und Petra'), findsOneWidget);
    expect(find.text('Einnahmen: Eingang weicht vom Plan ab'), findsOneWidget);
    expect(find.text('Ausgaben: Abbuchung weicht vom Plan ab'), findsOneWidget);
    expect(find.text('Budget Dezember 2026: Kategorien über Budget'), findsOneWidget);
    expect(find.text('Nebenkosten 2025: Ergebnis der Abrechnung'), findsOneWidget);
    expect(find.text('Steuer 2026: Ergebnis der Schätzung'), findsOneWidget);
    expect(find.text('Rente: Versorgungslücke pro Monat'), findsOneWidget);
    expect(find.text('Zuschüsse: zusätzlich möglich pro Monat'), findsOneWidget);
    expect(find.text('Szenarien: Saldo pro Monat im schwächsten Fall'), findsOneWidget);
    expect(find.text('Versicherungscheck: wichtige fehlen'), findsOneWidget);
    expect(_hinweise(tester), [
      '${soll['vertraegeHandlungsbedarf']} Verträge',
      // Strom: Betrag weicht ab. Fernseher: eine Rate fehlt.
      '1 Vertrag',
      '1 Kredit',
      // Die App nennt zusätzlich den fälligen Beitrag der Kfz-Versicherung am 02.01.2027.
      '${(soll['termineDringend'] as int) + 1} Termine',
      // Gehälter und Kindergeld sind im Haushaltsbuch wie geplant eingegangen.
      'keine',
      // Miete, Deutschlandticket, Kita und ETF-Sparplan sind wie geplant abgebucht.
      'keine',
      // Budget im Dezember: Noch liegt keine Kategorie darüber.
      'keine',
      // Notgroschen 9.800 € bei 4.226,91 € Ausgaben im Monat; ein Sparziel braucht mehr Rate.
      'reicht 2,3 Monate',
      '1 Sparziel',
      // Kaltwasser und Gas laufen laut Prognose auf eine Nachzahlung zu.
      '2 Zähler',
      // Nebenkosten 2025: 4.080 € vorausgezahlt, 4.322,25 € abrechenbar.
      'Nachzahlung ${euro(242.25)}',
      // Steuer 2026: Ergebnis der Schätzung aus dem Blatt Steuer.
      'Erstattung ${euro(
        (mappe.bereich('steuer')['zeilen']['erstattung']['haushalt'] as num).toDouble(),
      )}',
      // Rentenlücke des Haushalts aus dem Blatt Rente (Dashboard!G80): 533,97 €.
      euro((mappe.bereich('rente')['zeilen']['luecke']['haushalt'] as num).toDouble()),
      // Zusätzlich mögliche Zuschüsse aus dem Blatt Zuschüsse (Dashboard!G81): 62,61 €.
      euro((mappe.bereich('zuschuesse')['dashboard'] as num).toDouble()),
      // Saldo im schwächsten Szenario aus dem Blatt Szenarien (Dashboard!G86): 1.312,05 €.
      euro((mappe.bereich('szenarien')['dashboard'] as num).toDouble()),
      // Fehlende wichtige Versicherungen aus dem Blatt Versicherungscheck (Dashboard!G85): 1.
      '${mappe.bereich('versicherungscheck')['dashboard']} Versicherung',
      // Eingelesene Buchungen ohne Kategorie aus dem Blatt Kontoimport (Dashboard!G87): 1.
      '${mappe.bereich('kontoimport')['dashboard']} Buchung',
      // Jahreswechsel: eine von 16 Aufgaben; Nettovermögen 2022–2026 wie in der Mappe.
      prozent(1 / 16),
      prozent(
        (mappe.bereich('jahresabschluss')['mehrjahre']['nettoWachstum'] as num).toDouble(),
        nachkommastellen: 1,
      ),
      'Markus +${euro(zahl('kreditAusgleich'))}',
    ]);
    // Zusammen die „offenen Zahlungshinweise“ der Mappe.
    expect(soll['zahlungshinweise'], 2);

    await _tippe(tester, find.text('Kredite: fehlende Raten'));
    expect(find.text('Neuer Kredit'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Termine: überfällig oder in den nächsten 30 Tagen'));
    expect(find.text('Neuer Termin'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Kündigungsfristen in den nächsten 60 Tagen'));
    expect(find.text('Neuer Vertrag'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Rente: Versorgungslücke pro Monat'));
    expect(find.text('Deckung des Wunscheinkommens'), findsNothing);
    expect(find.text('Rentenbeginn (angesetzt)'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Zuschüsse: zusätzlich möglich pro Monat'));
    expect(find.text('Zuschüsse & Leistungen – Check'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Szenarien: Saldo pro Monat im schwächsten Fall'));
    expect(find.text('Szenarien im Vergleich'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Versicherungscheck: wichtige fehlen'));
    expect(find.text('Bedarfsliste'), findsOneWidget);

    // Der Hinweis zum Kontoimport öffnet das Haushaltsbuch gleich in der Import-Ansicht.
    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Kontoimport: Buchungen ohne Kategorie'));
    expect(find.text('Importierte Buchungen'), findsOneWidget);
    expect(find.text('CSV-Datei wählen'), findsOneWidget);
    // Über die Seitenleiste geöffnet, zeigt das Haushaltsbuch wieder seine Buchungen.
    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Haushaltsbuch'));
    expect(find.text('Importierte Buchungen'), findsNothing);
    expect(find.text('Neue Buchung'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein abgehakter Termin zählt nicht mehr zu den dringenden', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    const zeile = 'Termine: überfällig oder in den nächsten 30 Tagen';
    String chip() => tester
        .widget<StatusChip>(find.descendant(
          of: find.ancestor(of: find.text(zeile), matching: find.byType(InkWell)).first,
          matching: find.byType(StatusChip),
        ))
        .text;
    final vorher = int.parse(chip().split(' ').first);

    // Ein eigener Termin am 31.12.2026, in 28 Tagen.
    await tester.runAsync(() async {
      const name = 'Freistellungsauftrag & Sparer-Pauschbetrag prüfen';
      final termin =
          await (db.select(db.termine)..where((t) => t.termin.equals(name))).getSingle();
      await ErledigteTermineRepository(db).abhaken(
        schluessel: (art: Terminart.eigener, kennung: '${termin.id}', anlass: '2026-12-31'),
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: name,
        bereich: termin.bereich,
      );
    });
    await tester.pumpAndSettle();
    expect(chip(), '${vorher - 1} Termine');
    await beendeApp(tester);
  });

  testWidgets('eine Buchung lässt sich direkt vom Dashboard erfassen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    await _tippe(tester, find.text('Buchung erfassen'));
    expect(find.text('Neue Buchung'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Neue Buchung'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ohne Daten führt der Leerzustand zu den Einnahmen und Ausgaben', (tester) async {
    await starteApp(tester);

    expect(find.text('Noch keine Daten'), findsOneWidget);
    expect(find.byType(KpiKarte), findsNothing);

    await _tippe(tester, find.text('Einnahmen & Ausgaben erfassen'));
    expect(find.text('Noch keine Daten'), findsNothing);
    expect(find.text('Neue Einnahme'), findsWidgets);
    await beendeApp(tester);
  });

  testWidgets('ohne Sparziel, Kredite und Fristen bleibt alles im grünen Bereich', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: 'Gehalt',
            kategorie: 'Gehalt',
            betrag: 3000,
            intervall: 'monatlich',
          ));
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Miete',
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: 1200,
            intervall: 'monatlich',
          ));
    });

    final kennzahlen = _kennzahlen(tester);
    expect(kennzahlen[0].$2, euro(3000));
    expect(kennzahlen[1].$2, euro(1200));
    expect(
      kennzahlen[2],
      ('Frei verfügbar pro Monat', euro(1800), 'nach Ausgaben und Kreditraten'),
    );
    expect(kennzahlen[3].$2, prozent(0.6, nachkommastellen: 1));

    // Kein geteilter Kredit: Die Zeile zum Ausgleich entfällt.
    // Ohne zugeordnetes Gehalt bleibt jedes Szenario beim Saldo von heute.
    // Ohne Verträge sagt der Versicherungscheck noch nichts, ohne Importliste auch der
    // Kontoimport nicht, ohne Buchungen der Abgleich der Einnahmen.
    // Im Dezember steht außerdem der Jahreswechsel an.
    expect(
      _hinweise(tester),
      ['keine', 'in Ordnung', 'plangemäß', 'keine', euro(1800), prozent(0)],
    );
    expect(find.textContaining('Ausgleich'), findsNothing);
    expect(_bestand(tester)['Restschuld Kredite'], euro(0));
    // Eine einzige Kategorie trägt die ganze Summe.
    expect(find.text('Wohnen'), findsOneWidget);
    expect(find.text(prozent(1)), findsOneWidget);
    await beendeApp(tester);
  });

  group('vorläufige Ergebnisse abgeschlossener Jahre', () {
    JahreCompanion jahr(int j, {bool? steuer, bool? nebenkosten}) => JahreCompanion.insert(
          jahr: Value(j),
          einnahmen: 60000,
          ausgaben: 45000,
          gesamtvermoegen: 30000,
          schulden: 0,
          steuerVorlaeufig: Value(steuer),
          nebenkostenVorlaeufig: Value(nebenkosten),
        );

    for (final (jahre, text, status) in [
      ([jahr(2026, steuer: true)], 'Jahr 2026: Steuer noch vorläufig', 'Bescheid fehlt'),
      (
        [jahr(2026, nebenkosten: true)],
        'Jahr 2026: Nebenkosten noch vorläufig',
        'Abrechnung fehlt',
      ),
      (
        [jahr(2026, steuer: true, nebenkosten: true)],
        'Jahr 2026: Steuer und Nebenkosten noch vorläufig',
        '2 offen',
      ),
      (
        [jahr(2024, nebenkosten: true), jahr(2025), jahr(2026, steuer: true, nebenkosten: false)],
        'Vorläufige Ergebnisse: 2024, 2026',
        '2 offen',
      ),
    ]) {
      testWidgets('„$text“ führt in den Jahresabschluss', (tester) async {
        await starteApp(
          tester,
          vorbereiten: (db) async {
            await legeStandDatenAn(db, planjahr: 2027);
            for (final j in jahre) {
              await db.into(db.jahre).insert(j);
            }
          },
        );

        final zeile = find.text(text);
        expect(zeile, findsOneWidget);
        expect(
          find.descendant(
            of: find.ancestor(of: zeile, matching: find.byType(InkWell)).first,
            matching: find.widgetWithText(StatusChip, status),
          ),
          findsOneWidget,
        );
        await _tippe(tester, zeile);
        expect(find.text('Jahresabschluss 2027'), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('ohne vorläufiges Ergebnis keine Zeile', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await legeStandDatenAn(db, planjahr: 2027);
          await db.into(db.jahre).insert(jahr(2026, steuer: false));
        },
      );
      expect(find.textContaining('vorläufig'), findsNothing);
      expect(find.textContaining('Vorläufige'), findsNothing);
      await beendeApp(tester);
    });
  });

  for (final vorlaeufig in [false, true]) {
    testWidgets('alle Karten passen in ein schmales Fenster '
        '(${vorlaeufig ? 'mit' : 'ohne'} Zeile „vorläufig“)', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 60000,
                ausgaben: 45000,
                gesamtvermoegen: 30000,
                schulden: 0,
                steuerVorlaeufig: Value(vorlaeufig),
              ));
        },
      );
      // Ein Überlauf ließe den Test scheitern.
      for (final breite in [1424.0, 1200.0, 1024.0, 1000.0]) {
        tester.view.physicalSize = Size(breite, 921);
        await tester.pumpAndSettle();
        expect(
          find.text('Jahr 2025: Steuer noch vorläufig'),
          vorlaeufig ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('Checkliste erledigt'), findsOneWidget);
        final cashflow = tester.getTopLeft(find.text('Cashflow 2026 – Plan'));
        final bestand = tester.getTopLeft(find.byType(Kennzahlzeile).first);
        // Schmal rückt der Bestand unter den Cashflow.
        expect(bestand.dy > cashflow.dy + 200, breite < 1150, reason: '$breite');
      }
      await beendeApp(tester);
    });
  }

  testWidgets('die Zeile zu den Abbuchungen öffnet den Reiter „Ausgaben“', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    await _tippe(tester, find.text('Ausgaben: Abbuchung weicht vom Plan ab'));
    expect(find.text('Neue Ausgabe'), findsOneWidget);
    expect(find.text('Warmmiete'), findsOneWidget);

    // Über die Seitenleiste geöffnet, zeigt das Modul wieder die Einnahmen.
    await _tippe(tester, find.text('Budget'));
    await _tippe(tester, find.text('Einnahmen & Ausgaben'));
    expect(find.text('Neue Einnahme'), findsOneWidget);

    // Nach einem weiteren Sprung zu den Ausgaben führt die Zeile zu den
    // Eingängen wieder zu den Einnahmen.
    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Ausgaben: Abbuchung weicht vom Plan ab'));
    expect(find.text('Neue Ausgabe'), findsOneWidget);
    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Einnahmen: Eingang weicht vom Plan ab'));
    expect(find.text('Neue Einnahme'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine abweichende Abbuchung zählt, ohne feste Ausgaben fehlt die Zeile',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 1),
            beschreibung: 'Miete Dezember',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 1180,
          ));
    });
    final chip = tester.widget<StatusChip>(find.widgetWithText(StatusChip, '1 Ausgabe'));
    expect(chip.typ, StatusTyp.warnung);
    await beendeApp(tester);

    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.update(db.ausgaben).write(const AusgabenCompanion(art: Value('Variabel')));
    });
    expect(find.text('Einnahmen: Eingang weicht vom Plan ab'), findsOneWidget);
    expect(find.text('Ausgaben: Abbuchung weicht vom Plan ab'), findsNothing);
    // Auf die Einnahmen folgt direkt das Budget, dann der Notgroschen.
    expect(_hinweise(tester).sublist(4, 7), ['keine', 'keine', 'reicht 2,3 Monate']);
    expect(
      tester.getTopLeft(find.text('Budget Dezember 2026: Kategorien über Budget')).dy,
      greaterThan(tester.getTopLeft(find.text('Einnahmen: Eingang weicht vom Plan ab')).dy),
    );
    await beendeApp(tester);
  });
}
