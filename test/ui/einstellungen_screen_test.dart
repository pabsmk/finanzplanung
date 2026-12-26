import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider, personenProvider;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/ui/einstellungen/einstellung_dialoge.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/widgets/detailzeile.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);
Finder _imDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(tester, find.text('Einstellungen'));
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

/// Trägt [wert] in das Feld [bezeichnung] ein und speichert den Dialog.
Future<void> _speichere(WidgetTester tester, String bezeichnung, String wert) async {
  await tester.enterText(_feld(bezeichnung), wert);
  await _tippe(tester, find.text('Speichern'));
}

Future<void> _kategorie(AppDatenbank db, String liste, String wert) =>
    db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
          liste: liste,
          wert: wert,
          position: 99,
        ));

Future<void> _stichwort(AppDatenbank db, String stichwort, String kategorie) =>
    db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: 99,
          stichwort: stichwort,
          kategorie: kategorie,
        ));

/// Eine offene Zeile der Importliste, deren Kategorie von Hand gewählt ist.
Future<void> _importzeile(AppDatenbank db, double betrag, String kategorie) =>
    db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: DateTime.utc(2026, 12, 1),
          verwendungszweck: 'Umsatz $betrag',
          betrag: betrag,
          kategorieManuell: Value(kategorie),
        ));

/// Was die Zeile der Kategorie [name] rechts über deren Verwendung sagt.
String _verwendung(WidgetTester tester, String name) {
  final zeile = find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
  final texte = find.descendant(of: zeile, matching: find.byType(Text));
  return tester.widgetList<Text>(texte).last.data!;
}

/// Der rote Button der Rückfrage – der obere von zweien, die „Löschen“ heißen.
TextButton _loeschenInRueckfrage(WidgetTester tester) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, 'Löschen').last);

/// Die Kategorie „Haustier“ der Ausgaben, die nur ein Stichwort verwendet.
Future<void> _nurImKontoimport(AppDatenbank db) async {
  await ladeMappe(db);
  await _kategorie(db, Listen.kategorienAusgaben, 'Haustier');
  await _stichwort(db, 'Fressnapf', 'Haustier');
}

Future<void> _budget(AppDatenbank db, String kategorie) =>
    db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: kategorie, betrag: 80));

/// [anzahl] Budgetänderungen, je zum Ersten eines Monats 2026.
Future<void> _budgetaenderungen(AppDatenbank db, String kategorie, int anzahl) async {
  for (var monat = 1; monat <= anzahl; monat++) {
    await db.into(db.budgetstaende).insert(BudgetstaendeCompanion.insert(
          kategorie: kategorie,
          gueltigAb: DateTime.utc(2026, monat),
          betrag: 50.0 + monat,
        ));
  }
}

Future<void> _buchung(AppDatenbank db, String typ, String kategorie) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 5),
          beschreibung: typ,
          kategorie: kategorie,
          typ: typ,
          betrag: 20,
        ));

/// Lehnt „Haustier“ als fest vergeben ab, wie es die Datenbank für einen
/// Namen täte, den der Dialog nicht kennt.
class _HaustierVergeben extends EinstellungenRepository {
  _HaustierVergeben(super.db);

  @override
  Future<void> listenwertAnlegen(String liste, String wert) async {
    if (wert == 'Haustier') throw ListenwertReserviert(wert);
    await super.listenwertAnlegen(liste, wert);
  }
}

/// Budget und Budgetänderungen lassen sich nicht lesen.
class _BudgetGesperrt extends EinstellungenRepository {
  _BudgetGesperrt(super.db);

  @override
  Future<({bool budget, int budgetaenderungen})> budgetBeimLoeschen(
    String liste,
    String wert,
  ) async =>
      throw StateError('Datenbank gesperrt');
}

const _vergebenUmbuchung = '„Umbuchung“ ist fest vergeben – wähle einen anderen Namen.';

/// Das jüngste Jahr mit gelieferten Parametern und der Grundfreibetrag darin –
/// aus dem Code, damit ein Tausch der Werte die Tests nicht bricht.
final _n = neuestesParameterjahr;

/// Je Schlüssel der jüngste gelieferte Wert für [_n]: Eine spätere Lieferung
/// darf nur einzelne Werte bestätigen.
final _geliefert = {
  for (final l in parameterlieferungen)
    for (final w in l.jahre[_n] ?? const <GelieferterWert>[]) w.schluessel: w,
}.values.toList();
final _gfb = _geliefert.singleWhere((w) => w.schluessel == 'P_GFB');

String _euro(double wert) => parameterText(wert, Parametereinheit.euro);

/// Die echten Lieferungen, nur sind genau [vorlaeufig] vorläufig.
List<Parameterlieferung> _lieferungen(Set<String> vorlaeufig) => [
      parameterlieferungen.first,
      Parameterlieferung(nummer: parameterlieferungen.last.nummer, jahre: {
        _n: [
          for (final w in _geliefert)
            GelieferterWert(
              w.schluessel,
              w.wert,
              w.hinweis,
              vorlaeufig: vorlaeufig.contains(w.schluessel),
            ),
        ],
      }),
    ];

String _text(WidgetTester tester, String feld) =>
    tester.widget<TextFormField>(_feld(feld)).controller!.text;

/// Die Stände von [schluessel] in der Datenbank, nach Jahr.
Future<Map<int, double>> _staende(WidgetTester tester, AppDatenbank db, String schluessel) async {
  final zeilen = await tester.runAsync(() => db.select(db.parameterwerte).get()) ?? [];
  return {
    for (final p in zeilen..sort((a, b) => a.gueltigAbJahr.compareTo(b.gueltigAbJahr)))
      if (p.schluessel == schluessel) p.gueltigAbJahr: p.wert,
  };
}

void main() {
  testWidgets('zeigt die Vorgaben; eine neue Warnfrist wirkt auf das Dashboard', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(find.text('2026'), findsOneWidget);
    expect(find.text(euro(2500)), findsOneWidget);
    expect(find.text(euro(500)), findsOneWidget);
    expect(find.text('60 Tage'), findsOneWidget);
    expect(find.text('7 Tage'), findsOneWidget);
    expect(find.text('24 Monate'), findsOneWidget);

    await _tippe(tester, find.text('Warnfrist Kündigung'));
    await _speichere(tester, 'Warnfrist Kündigung', 'bald');
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await _speichere(tester, 'Warnfrist Kündigung', '400');
    expect(find.text('Wert zwischen 0 und 365'), findsOneWidget);
    await _speichere(tester, 'Warnfrist Kündigung', '60,5');
    expect(find.text('Bitte eine ganze Zahl angeben'), findsOneWidget);
    await _speichere(tester, 'Warnfrist Kündigung', '90');
    expect(find.text('90 Tage'), findsOneWidget);

    // Mit 90 Tagen fällt auch das Fitnessstudio (87 Tage) unter die Warnung.
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Kündigungsfristen in den nächsten 90 Tagen'), findsOneWidget);
    expect(find.text('3 Verträge'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Toleranz Zahlungen“ sagt, ab wann eine Zahlung und „Beitrag fällig“ überfällig '
      'sind', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    // Der Zahlungscheck warnt erst nach mehr als so vielen Tagen, nicht schon ab dem letzten.
    expect(find.text('Nach mehr als so vielen Tagen Verzug gilt eine Vertragszahlung als '
        'überfällig'), findsOneWidget);
    expect(find.textContaining('Ab so vielen Tagen Verzug'), findsNothing);

    await _tippe(tester, find.text('Toleranz Zahlungen'));
    expect(
      _imDialog(find.text('Eine Zahlung darf so viele Tage nach ihrer Fälligkeit eingehen, bevor '
          'der Zahlungscheck warnt. So lange heißt „Beitrag fällig“ in den Terminen noch '
          '„Dringend“, danach „Überfällig“.')),
      findsOneWidget,
    );
    expect(_text(tester, 'Toleranz Zahlungen'), '7');
    await beendeApp(tester);
  });

  testWidgets('die angenommene Inflation wirkt auf die Mehrjahresübersicht', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);
    expect(find.text(prozent(0.022, nachkommastellen: 1)), findsOneWidget);

    await _tippe(tester, find.text('Inflation (Annahme)'));
    await _speichere(tester, 'Inflation (Annahme)', '30');
    expect(find.text('Wert zwischen -5 und 25'), findsOneWidget);
    await _speichere(tester, 'Inflation (Annahme)', '3,5');
    expect(find.text(prozent(0.035, nachkommastellen: 1)), findsOneWidget);

    await _tippe(tester, find.text('Jahresabschluss'));
    await _tippe(tester, _chip('Mehrjahresübersicht'));
    expect(find.text(prozent(0.035, nachkommastellen: 2)), findsOneWidget);
    // Die Einnahmen wachsen um 3,73 % pro Jahr, real bleiben davon 0,22 %.
    expect(find.text(prozent(1.0372866 / 1.035 - 1, nachkommastellen: 2)), findsOneWidget);
    expect(prozent(1.0372866 / 1.035 - 1, nachkommastellen: 2), startsWith('0,22'));
    await beendeApp(tester);
  });

  testWidgets('Planjahr, Anfangssaldo und Sparziel steuern Jahresplan und Dashboard',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Sparziel pro Monat'));
    await _speichere(tester, 'Sparziel pro Monat', '3.000');
    expect(find.text(euro(3000)), findsOneWidget);
    await _tippe(tester, find.text('Dashboard'));
    // Frei verfügbar sind 2.642,10 € – weniger als das neue Ziel.
    expect(find.text('Sparziel ${euroGanz(3000)} verfehlt'), findsOneWidget);

    await _oeffne(tester);
    await _tippe(tester, find.text('Anfangssaldo Girokonto'));
    await _speichere(tester, 'Anfangssaldo', '4.000');
    expect(find.text(euro(4000)), findsOneWidget);

    await _tippe(tester, find.text('Planjahr'));
    await _speichere(tester, 'Planjahr', '2027');
    expect(find.text('2027'), findsOneWidget);
    await _tippe(tester, find.text('Jahresplan'));
    expect(find.text('Jahresplan 2027'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 4.000,00'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Personen lassen sich bearbeiten; der Name erscheint in den Modulen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Personen');

    expect(
      find.text('Person 1 · geboren 20.08.1972 · Arbeitnehmer · Kirchensteuer: Ja'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Markus'));
    expect(find.text('Person 1 bearbeiten'), findsOneWidget);

    await tester.enterText(_feld('Name'), '');
    await tester.enterText(_feld('Geburtsdatum'), '20.08.2030');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);

    await tester.enterText(_feld('Name'), 'Max');
    await tester.enterText(_feld('Geburtsdatum'), '21.08.1971');
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Kirchensteuer'));
    await _tippe(tester, find.text('Nein').last);
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Status'));
    await _tippe(tester, find.text('Rentner').last);
    await _tippe(tester, find.text('Speichern'));
    // Status und Kirchensteuer wirken auf das Steuerjahr der Beispieldaten.
    expect(find.text('Soll 2026 die bisherigen Angaben behalten?'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);

    expect(find.text('Max'), findsOneWidget);
    expect(
      find.text('Person 1 · geboren 21.08.1971 · Rentner · Kirchensteuer: Nein'),
      findsOneWidget,
    );
    expect(find.text('Petra'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Kredite: Ausgleich zwischen Max und Petra'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Dialog der Person und die Steuerjahre', () {
    const mehrere = 'Sollen frühere Jahre die bisherigen Angaben behalten?';
    const einzeln = 'Soll 2026 die bisherigen Angaben behalten?';
    const lesefehler = 'Die Steuerjahre ließen sich nicht lesen. Gespeichert wurde nichts. Bitte '
        'noch einmal speichern.';

    /// Die Beispieldaten mit Arbeitslohn auch für 2025, offen beim Dialog von
    /// [name].
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      String name = 'Markus',
      List<int> festgehalten = const [],
      SteuererklaerungenCompanion? erklaerung,
      List<Override> dazu = const [],
    }) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 3, 8),
        ueberschreiben: dazu,
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                steuerjahr: 2025,
                person: 'Person 1',
                bruttolohn: const Value(45000),
                lohnsteuer: const Value(6000),
              ));
          for (final jahr in festgehalten) {
            await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
                  steuerjahr: Value(jahr),
                  form: 'zusammen',
                  kinder: 1,
                  status1: 'Arbeitnehmer',
                  status2: 'Arbeitnehmer',
                  kirchensteuer1: true,
                  kirchensteuer2: true,
                  herkunft: 'bewusst',
                  festgehaltenAm: DateTime.utc(2026, 2, 1),
                ));
          }
          if (erklaerung != null) await db.into(db.steuererklaerungen).insert(erklaerung);
        },
      );
      await _oeffne(tester, 'Personen');
      await _tippe(tester, find.text(name));
      return db;
    }

    Future<void> kirchensteuerNein(WidgetTester tester) async {
      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Kirchensteuer'));
      await _tippe(tester, find.text('Nein').last);
    }

    Future<List<SteuerhaushaltZeile>> zeilen(WidgetTester tester, AppDatenbank db) async =>
        (await tester.runAsync(() => db.select(db.steuerhaushalte).get()))!;

    Future<bool> kirchensteuer(WidgetTester tester, AppDatenbank db) async =>
        (await tester.runAsync(
          () => (db.select(db.personen)..where((p) => p.person.equals('Person 1'))).getSingle(),
        ))!
            .kirchensteuer;

    Future<double> schaetzung(WidgetTester tester, int jahr) async {
      final container = ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
      final abo = container.listen(steueruebersichtFuerProvider(jahr), (_, _) {});
      await tester.pumpAndSettle();
      final wert = abo.read().requireValue.schaetzung.erstattung;
      abo.close();
      return wert;
    }

    testWidgets('ein angekreuztes Jahr behält seine Schätzung', (tester) async {
      final db = await starte(tester);
      expect(find.textContaining('sind Status und Kirchensteuer festgehalten'), findsNothing);
      final vorher = (await schaetzung(tester, 2025), await schaetzung(tester, 2026));
      await kirchensteuerNein(tester);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(mehrere), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
      expect(find.text('Person 1 bearbeiten'), findsNothing);

      final fest = (await zeilen(tester, db)).single;
      expect((fest.steuerjahr, fest.kirchensteuer1, fest.herkunft), (2025, true, 'bewusst'));
      expect(fest.festgehaltenAm, DateTime.utc(2026, 12, 3));
      expect(await kirchensteuer(tester, db), isFalse);
      expect(await schaetzung(tester, 2025), vorher.$1);
      expect(await schaetzung(tester, 2026), isNot(vorher.$2));

      await _tippe(tester, find.text('Markus'));
      expect(
        find.text('Für 2025 sind Status und Kirchensteuer festgehalten. Eine Änderung an diesen '
            'beiden gilt dort nicht. Ändern kannst du sie im Modul „Steuer“ unter „Haushalt“.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('schon ein neuer Status allein fragt nach den früheren Jahren', (tester) async {
      final db = await starte(tester);
      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Status'));
      await _tippe(tester, find.text('Rentner').last);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(mehrere), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
      expect(find.text('Person 1 bearbeiten'), findsNothing);
      final fest = (await zeilen(tester, db)).single;
      expect((fest.steuerjahr, fest.status1), (2025, 'Arbeitnehmer'));
      await beendeApp(tester);
    });

    testWidgets('mehrere festgehaltene Jahre stehen im Hinweis', (tester) async {
      await starte(tester, name: 'Petra', festgehalten: [2025, 2024]);
      expect(find.textContaining('Für 2024 und 2025 sind Status und Kirchensteuer'),
          findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Abbrechen lässt den Dialog mit den Eingaben offen', (tester) async {
      final db = await starte(tester);
      await tester.enterText(_feld('Name'), 'Markus W.');
      await kirchensteuerNein(tester);
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen').last);
      expect(find.text(mehrere), findsNothing);
      expect(find.text('Person 1 bearbeiten'), findsOneWidget);
      expect(find.text('Markus W.'), findsOneWidget);
      expect(await kirchensteuer(tester, db), isTrue);
      expect(await zeilen(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('Name und Geburtsdatum von Person 1 fragen nicht', (tester) async {
      final db = await starte(tester);
      await tester.enterText(_feld('Geburtsdatum'), '21.08.1972');
      await _speichere(tester, 'Name', 'Markus W.');
      expect(find.text(mehrere), findsNothing);
      expect(find.text('Markus W.'), findsOneWidget);
      expect(await zeilen(tester, db), isEmpty);
      await beendeApp(tester);
    });

    for (final (feld, wert) in const [('Name', 'Petra'), ('Geburtsdatum', '12.03.1975')]) {
      testWidgets('bei Person 2 kann schon „$feld“ die Art der Erklärung ändern', (tester) async {
        final db = await starteApp(
          tester,
          uhr: () => DateTime(2026, 12, 3, 8),
          vorbereiten: (db) async {
            await (db.update(db.einstellungen)
                  ..where((e) => e.schluessel.equals('zusammenveranlagung')))
                .write(const EinstellungenCompanion(wert: Value('nein')));
            await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                  steuerjahr: 2025,
                  person: 'Person 1',
                  bruttolohn: const Value(45000),
                  lohnsteuer: const Value(6000),
                ));
          },
        );
        Future<PersonZeile> person2() async => (await tester.runAsync(
              () => (db.select(db.personen)..where((p) => p.person.equals('Person 2')))
                  .getSingle(),
            ))!;
        final vorher = await person2();
        await _oeffne(tester, 'Personen');
        await _tippe(tester, find.text('Person 2').last);
        expect(find.text('Person 2 bearbeiten'), findsOneWidget);
        await _speichere(tester, feld, wert);
        expect(find.text(mehrere), findsOneWidget);
        expect(find.textContaining('bisher: eine Person · '), findsWidgets);

        await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen').last);
        expect(await person2(), vorher);
        expect(await zeilen(tester, db), isEmpty);

        await _tippe(tester, find.text('Speichern'));
        await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
        final fest = (await zeilen(tester, db)).firstWhere((z) => z.steuerjahr == 2025);
        expect((fest.form, fest.herkunft), ('allein', 'bewusst'));
        expect(await person2(), isNot(vorher));
        await beendeApp(tester);
      });
    }

    testWidgets('scheitert das Schreiben, sagt es der Dialog, und nichts ist geändert',
        (tester) async {
      final db = await starte(tester);
      await kirchensteuerNein(tester);
      await tester.runAsync(
        () => db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON personen '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
      );
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
      final band = tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband)));
      expect(band.typ, StatusTyp.kritisch);
      expect(band.text, startsWith('Das ließ sich nicht speichern. ('));
      expect(band.text, contains('gestört'));
      expect(await kirchensteuer(tester, db), isTrue);
      expect(await zeilen(tester, db), isEmpty);
      await tester.runAsync(() => db.customStatement('DROP TRIGGER stoerung'));
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
      expect(await kirchensteuer(tester, db), isFalse);
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 passt der Dialog mit Hinweis und Fehlerband', (tester) async {
      var kaputt = false;
      await starte(tester, festgehalten: [2024, 2025], dazu: [
        personenProvider.overrideWith((ref) {
          final db = ref.watch(datenbankProvider);
          return kaputt ? Stream.error(StateError('kaputt')) : db.select(db.personen).watch();
        }),
      ]);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await kirchensteuerNein(tester);
      kaputt = true;
      await _tippe(tester, find.text('Speichern'));
      for (final ziel in [
        find.textContaining('Für 2024 und 2025 sind Status und Kirchensteuer'),
        find.text(lesefehler),
        find.text('Abbrechen'),
        find.text('Speichern'),
      ]) {
        await tester.ensureVisible(ziel);
        await tester.pumpAndSettle();
        expect(ziel.hitTestable(), findsOneWidget, reason: '$ziel');
        expect(tester.renderObject<RenderParagraph>(ziel).didExceedMaxLines, isFalse);
      }
      await beendeApp(tester);
    });

    testWidgets('ein abgegebenes Jahr wird ohne Wahl festgehalten und gemeldet', (tester) async {
      final db = await starte(
        tester,
        festgehalten: [2026],
        erklaerung: SteuererklaerungenCompanion.insert(
          steuerjahr: 2025,
          person: 'Gemeinsam',
          abgegebenAm: Value(DateTime.utc(2026, 5, 4)),
        ),
      );
      await kirchensteuerNein(tester);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(einzeln), findsNothing);
      expect(
        find.text('2025 ist schon abgegeben und behält die bisherigen Angaben.'),
        findsOneWidget,
      );
      final fest = (await zeilen(tester, db)).firstWhere((z) => z.steuerjahr == 2025);
      expect((fest.herkunft, fest.kirchensteuer1), ('abgabe', true));
      await beendeApp(tester);
    });

    testWidgets('ein Jahr ohne Erklärung heißt in der Meldung nicht abgegeben', (tester) async {
      await starte(
        tester,
        festgehalten: [2026],
        erklaerung: SteuererklaerungenCompanion.insert(
          steuerjahr: 2025,
          person: 'Gemeinsam',
          keineErklaerungAm: Value(DateTime.utc(2026, 5, 4)),
        ),
      );
      await kirchensteuerNein(tester);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Für 2025 sind die bisherigen Angaben festgehalten.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('lässt sich eine Quelle nicht lesen, wird nichts gespeichert', (tester) async {
      var kaputt = false;
      final db = await starte(tester, dazu: [
        personenProvider.overrideWith((ref) {
          final db = ref.watch(datenbankProvider);
          return kaputt ? Stream.error(StateError('kaputt')) : db.select(db.personen).watch();
        }),
      ]);
      await kirchensteuerNein(tester);
      kaputt = true;
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(lesefehler), findsOneWidget);
      expect(await kirchensteuer(tester, db), isTrue);
      kaputt = false;
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(lesefehler), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
      expect(await kirchensteuer(tester, db), isFalse);
      await beendeApp(tester);
    });

    testWidgets('das Speichern wartet auf eine Quelle, die noch lädt', (tester) async {
      Completer<void>? frei;
      final db = await starte(tester, dazu: [
        personenProvider.overrideWith((ref) async* {
          final db = ref.watch(datenbankProvider);
          await frei?.future;
          yield* db.select(db.personen).watch();
        }),
      ]);
      await kirchensteuerNein(tester);
      frei = Completer<void>();
      await tester.tap(find.text('Speichern'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(mehrere), findsNothing);
      expect(await kirchensteuer(tester, db), isTrue);
      frei.complete();
      await tester.pumpAndSettle();
      expect(find.text(mehrere), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Angabe zu Kindern', () {
    const hinweis = '„Hat oder hatte Kinder“ zählt nur für den Pflegebeitrag auf die gesetzliche '
        'Rente und gilt für alle Jahre. Auch erwachsene oder verstorbene Kinder zählen. Bei '
        'Adoptiv- und Stiefkindern gibt es Ausnahmen, wenn das Kind bei Adoption oder Heirat '
        'schon erwachsen war. Mit zwei oder mehr Kindern unter 25 Jahren ist der Beitrag etwas '
        'niedriger; diesen Abschlag rechnet die App nicht.';
    const lesefehler = 'Die Steuerjahre ließen sich nicht lesen. Gespeichert wurde nichts. Bitte '
        'noch einmal speichern.';
    const markus = 'Person 1 · geboren 20.08.1972 · Arbeitnehmer · Kirchensteuer: Ja';

    final feld = find.widgetWithText(DropdownButtonFormField<bool?>, 'Hat oder hatte Kinder');

    /// Was das zugeklappte Feld zeigt.
    void erwarteWert(WidgetTester tester, String wert) => expect(
          find.descendant(of: feld, matching: find.text(wert)).hitTestable(),
          findsOneWidget,
        );

    Future<void> waehle(WidgetTester tester, String wert) async {
      await _tippe(tester, feld);
      await _tippe(tester, find.text(wert).last);
    }

    Future<PersonZeile> person(WidgetTester tester, AppDatenbank db, String rolle) async =>
        (await tester.runAsync(
          () => (db.select(db.personen)..where((p) => p.person.equals(rolle))).getSingle(),
        ))!;

    Future<void> setze(AppDatenbank db, String rolle, bool? wert) =>
        (db.update(db.personen)..where((p) => p.person.equals(rolle)))
            .write(PersonenCompanion(elterneigenschaft: Value(wert)));

    /// Die Beispieldaten mit einem früheren Steuerjahr, nach dem eine Änderung
    /// von Status oder Kirchensteuer fragen würde.
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      List<Override> dazu = const [],
      Future<void> Function(AppDatenbank db)? zusatz,
    }) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 3, 8),
        ueberschreiben: dazu,
        vorbereiten: (db) async {
          await ladeMappe(db);
          for (final rolle in ['Person 1', 'Person 2']) {
            await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                  steuerjahr: 2025,
                  person: rolle,
                  bruttolohn: const Value(45000),
                  lohnsteuer: const Value(6000),
                ));
          }
          await zusatz?.call(db);
        },
      );
      await _oeffne(tester, 'Personen');
      return db;
    }

    testWidgets('das Feld bietet drei Werte und zeigt den gespeicherten', (tester) async {
      final db = await starte(tester);
      expect(find.text(markus), findsOneWidget);
      await _tippe(tester, find.text('Markus'));
      expect(find.text(hinweis), findsOneWidget);
      erwarteWert(tester, 'Nicht angegeben');
      expect(
        [
          for (final wert in tester
              .widget<DropdownButton<bool?>>(
                  find.descendant(of: feld, matching: find.byType(DropdownButton<bool?>)))
              .items!)
            (wert.value, (wert.child as Text).data),
        ],
        [(null, 'Nicht angegeben'), (true, 'Ja'), (false, 'Nein')],
      );

      await waehle(tester, 'Ja');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('$markus · Kinder: Ja'), findsOneWidget);
      expect((await person(tester, db, 'Person 1')).elterneigenschaft, isTrue);

      await _tippe(tester, find.text('Markus'));
      erwarteWert(tester, 'Ja');
      await waehle(tester, 'Nein');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('$markus · Kinder: Nein'), findsOneWidget);
      expect((await person(tester, db, 'Person 1')).elterneigenschaft, isFalse);

      // Zurück auf „Nicht angegeben“ leert die Angabe.
      await _tippe(tester, find.text('Markus'));
      erwarteWert(tester, 'Nein');
      await waehle(tester, 'Nicht angegeben');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(markus), findsOneWidget);
      expect(find.textContaining('Kinder: '), findsNothing);
      expect((await person(tester, db, 'Person 1')).elterneigenschaft, isNull);
      await beendeApp(tester);
    });

    testWidgets('eine Änderung an anderer Stelle behält die Angabe', (tester) async {
      final db = await starte(tester, zusatz: (db) => setze(db, 'Person 1', false));
      await _tippe(tester, find.text('Markus'));
      await _speichere(tester, 'Name', 'Markus W.');
      final p = await person(tester, db, 'Person 1');
      expect((p.name, p.elterneigenschaft), ('Markus W.', false));
      await beendeApp(tester);
    });

    testWidgets('sie wird auch auf dem Weg über die Rückfrage gespeichert', (tester) async {
      final db = await starte(tester, zusatz: (db) => setze(db, 'Person 1', true));
      await _tippe(tester, find.text('Markus'));
      await waehle(tester, 'Nicht angegeben');
      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Kirchensteuer'));
      await _tippe(tester, find.text('Nein').last);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Sollen frühere Jahre die bisherigen Angaben behalten?'), findsOneWidget);
      expect((await person(tester, db, 'Person 1')).elterneigenschaft, isTrue);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
      final p = await person(tester, db, 'Person 1');
      expect((p.kirchensteuer, p.elterneigenschaft), (false, null));
      await beendeApp(tester);
    });

    for (final (rolle, name) in const [('Person 1', 'Markus'), ('Person 2', 'Petra')]) {
      testWidgets('bei $rolle fragt sie nicht nach früheren Jahren', (tester) async {
        final db = await starte(tester);
        final vorher = await person(tester, db, rolle);
        await _tippe(tester, find.text(name));
        await waehle(tester, 'Ja');
        await _tippe(tester, find.text('Speichern'));
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(
          await person(tester, db, rolle),
          vorher.copyWith(elterneigenschaft: const Value(true)),
        );
        expect(await tester.runAsync(() => db.select(db.steuerhaushalte).get()), isEmpty);
        await beendeApp(tester);
      });
    }

    testWidgets('bei Person 2 braucht sie die Steuerjahre nicht, ihr Name und ihr Geburtsdatum '
        'schon', (tester) async {
      var kaputt = false;
      final db = await starte(tester, dazu: [
        personenProvider.overrideWith((ref) {
          final db = ref.watch(datenbankProvider);
          return kaputt ? Stream.error(StateError('kaputt')) : db.select(db.personen).watch();
        }),
      ]);
      final vorher = await person(tester, db, 'Person 2');
      kaputt = true;
      await _tippe(tester, find.text('Petra'));
      await waehle(tester, 'Ja');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final mitKindern = vorher.copyWith(elterneigenschaft: const Value(true));
      expect(await person(tester, db, 'Person 2'), mitKindern);

      for (final (bezeichnung, wert) in const [
        ('Name', 'Petra W.'),
        ('Geburtsdatum', '16.03.1959'),
      ]) {
        await _tippe(tester, find.text('Petra'));
        await _speichere(tester, bezeichnung, wert);
        expect(find.text(lesefehler), findsOneWidget, reason: bezeichnung);
        expect(await person(tester, db, 'Person 2'), mitKindern, reason: bezeichnung);
        // Für die nächste Runde ist die Liste wieder lesbar.
        kaputt = false;
        ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)))
            .invalidate(personenProvider);
        await _tippe(tester, find.text('Abbrechen'));
        kaputt = true;
      }
      await beendeApp(tester);
    });

    testWidgets('„Nein“ mit Kind im Haushalt speichert ohne Frage und lässt die Kinderzahl',
        (tester) async {
      final db = await starte(tester);
      expect(await tester.runAsync(() => db.einstellung(Einstellung.anzahlKinder)), '1');
      await _tippe(tester, find.text('Petra'));
      await waehle(tester, 'Nein');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect((await person(tester, db, 'Person 2')).elterneigenschaft, isFalse);
      expect(await tester.runAsync(() => db.einstellung(Einstellung.anzahlKinder)), '1');
      await beendeApp(tester);
    });

    testWidgets('nach einem Fehler rollt der Dialog zum obersten Feld damit', (tester) async {
      await starte(tester);
      await _tippe(tester, find.text('Markus'));
      tester.view.physicalSize = const Size(1100, 420);
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Name'), '');
      await tester.enterText(_feld('Geburtsdatum'), '20.08.2030');
      // „Speichern“ steht unten; der Name liegt dann über dem Rand.
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Pflichtfeld').hitTestable(), findsOneWidget);
      final sichtbar = tester.getRect(_imDialog(find.byType(SingleChildScrollView)).first);
      expect(tester.getRect(_feld('Name')).top, greaterThanOrEqualTo(sichtbar.top));
      await beendeApp(tester);
    });

    for (final lesbar in [true, false]) {
      testWidgets(
          'im niedrigen Fenster rollt die Meldung ins Bild, wenn '
          '${lesbar ? 'das Schreiben scheitert' : 'die Steuerjahre nicht lesbar sind'}',
          (tester) async {
        var kaputt = false;
        final db = await starte(tester, dazu: [
          personenProvider.overrideWith((ref) {
            final db = ref.watch(datenbankProvider);
            return kaputt ? Stream.error(StateError('kaputt')) : db.select(db.personen).watch();
          }),
        ]);
        await _tippe(tester, find.text('Petra'));
        if (lesbar) {
          await waehle(tester, 'Ja');
          await tester.runAsync(
            () => db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON personen '
                "BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
          );
        } else {
          kaputt = true;
          await tester.enterText(_feld('Name'), 'Petra W.');
        }
        tester.view.physicalSize = const Size(1100, 380);
        await tester.pumpAndSettle();
        await tester.ensureVisible(_feld('Name'));
        await tester.showKeyboard(_feld('Name'));
        await tester.pumpAndSettle();
        final sichtbar = tester.getRect(_imDialog(find.byType(SingleChildScrollView)).first);
        // Über den Knöpfen steht die Meldung; sie liegen vorher unter dem Rand.
        expect(tester.getRect(find.text('Speichern')).top, greaterThan(sichtbar.bottom));

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        final band = _imDialog(find.byType(Hinweisband));
        expect(
          tester.widget<Hinweisband>(band).text,
          lesbar ? startsWith('Das ließ sich nicht speichern. (') : lesefehler,
        );
        expect(tester.getRect(band).top, greaterThanOrEqualTo(sichtbar.top));
        expect(tester.getRect(band).bottom, lessThanOrEqualTo(sichtbar.bottom));
        await beendeApp(tester);
      });
    }

    testWidgets('bei 1100 × 700 passen Liste und Dialog mit langem Namen ganz ins Bild',
        (tester) async {
      const beschreibung = 'Person 1 · geboren 20.08.1972 · Nicht erwerbstätig · '
          'Kirchensteuer: Nein · Kinder: Nein';
      await starte(tester, zusatz: (db) async {
        await (db.update(db.personen)..where((p) => p.person.equals('Person 1')))
            .write(const PersonenCompanion(
          name: Value('Markus mit einem besonders langen Anzeigenamen'),
          status: Value('Nicht erwerbstätig'),
          kirchensteuer: Value(false),
          elterneigenschaft: Value(false),
        ));
      });
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      final zeile = find.text(beschreibung);
      expect(tester.renderObject<RenderParagraph>(zeile).didExceedMaxLines, isFalse);
      await _tippe(tester, zeile);
      for (final ziel in [
        find.text('Hat oder hatte Kinder'),
        find.text(hinweis),
        find.text('Abbrechen'),
        find.text('Speichern'),
      ]) {
        expect(ziel.hitTestable(), findsOneWidget, reason: '$ziel');
        expect(tester.renderObject<RenderParagraph>(ziel).didExceedMaxLines, isFalse);
      }
      await beendeApp(tester);
    });

    testWidgets('mit Tab folgt sie auf die Kirchensteuer', (tester) async {
      await starte(tester);
      await _tippe(tester, find.text('Markus'));
      await tester.tap(_feld('Name'));
      bool imFeld(Finder f) => find
          .descendant(
            of: f,
            matching: find.byElementPredicate(
              (e) => e == FocusManager.instance.primaryFocus?.context,
            ),
            matchRoot: true,
          )
          .evaluate()
          .isNotEmpty;
      final reihe = <String>[];
      final felder = {
        'Status': find.widgetWithText(DropdownButtonFormField<String>, 'Status'),
        'Kirchensteuer': find.widgetWithText(DropdownButtonFormField<bool>, 'Kirchensteuer'),
        'Kinder': feld,
        'Speichern': find.widgetWithText(FilledButton, 'Speichern'),
      };
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        for (final MapEntry(key: name, value: ort) in felder.entries) {
          if (imFeld(ort) && !reihe.contains(name)) reihe.add(name);
        }
      }
      expect(reihe, ['Status', 'Kirchensteuer', 'Kinder', 'Speichern']);
      await beendeApp(tester);
    });
  });

  testWidgets('Kategorien anlegen, umbenennen und löschen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Auswahllisten');

    expect(find.text('Kategorien Einnahmen'), findsOneWidget);
    expect(find.text('Kategorien Ausgaben'), findsOneWidget);

    // Neu in der Liste der Ausgaben (zweite Karte).
    await _tippe(tester, find.text('Neue Kategorie').last);
    await _speichere(tester, 'Bezeichnung', 'Wohnen');
    expect(find.text('Diese Kategorie gibt es schon'), findsOneWidget);
    await _speichere(tester, 'Bezeichnung', 'Haustier');
    expect(find.text('Haustier'), findsOneWidget);

    // Unbenutzt: lässt sich löschen.
    await _tippe(tester, find.text('Haustier'));
    expect(find.text('Wird noch nicht verwendet.'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Kategorie löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Haustier'), findsNothing);

    // Benutzt: nur umbenennen, die Einträge ziehen mit.
    await _tippe(tester, find.text('Energie'));
    expect(find.textContaining('mit umbenannt'), findsOneWidget);
    expect(find.text('Löschen'), findsNothing);
    await _speichere(tester, 'Bezeichnung', 'Strom & Wärme');
    expect(find.text('Energie'), findsNothing);
    expect(find.text('Strom & Wärme'), findsOneWidget);
    // Auch der Kontoimport bucht künftig unter dem neuen Namen.
    final stichworte = await tester.runAsync(() => db.select(db.stichworte).get());
    expect(
      stichworte!.singleWhere((s) => s.stichwort == 'Stadtwerke').kategorie,
      'Strom & Wärme',
    );

    await _tippe(tester, find.text('Verträge'));
    // Der Stromvertrag trägt jetzt die umbenannte Kategorie.
    expect(find.text('Strom & Wärme'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine feste Kategorie ist im Dialog gesperrt', (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      // Auch unbenutzt und mit Ersatz zur Hand bleibt eine feste Kategorie stehen.
      await _importzeile(db, 3250, 'Gehalt');
    });
    await _oeffne(tester, 'Auswahllisten');
    const hinweis = 'Diese Kategorie ist fest: Szenarien, Zuschüsse, Steuer und '
        'Versicherungscheck erkennen sie am Namen.';

    for (final kategorie in [
      'Gehalt',
      'Nebeneinkommen',
      'Rente',
      'Kapitalerträge',
      'Kindergeld & Zuschüsse',
      'Versicherungen',
    ]) {
      // „Rente“ heißt auch ein Modul in der Seitenleiste – die Liste steht dahinter.
      await _tippe(tester, find.text(kategorie).last);
      expect(find.text('Kategorie bearbeiten'), findsOneWidget, reason: kategorie);
      expect(find.text(hinweis), findsOneWidget, reason: kategorie);
      // Der Hinweis steht statt der Verwendung da.
      expect(find.textContaining('Wird '), findsNothing, reason: kategorie);
      expect(tester.widget<TextFormField>(_feld('Bezeichnung')).enabled, isFalse);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
        isNull,
        reason: kategorie,
      );
      expect(find.text('Löschen'), findsNothing, reason: kategorie);
      // Ein Klick auf das gesperrte „Speichern“ ändert nichts und schließt nichts.
      await tester.tap(find.text('Speichern'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Kategorie bearbeiten'), findsOneWidget, reason: kategorie);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Kategorie bearbeiten'), findsNothing, reason: kategorie);
    }

    // Daneben bleibt jede andere Kategorie änderbar – auch eine, die bei den
    // Einnahmen fest wäre, in der Liste der Ausgaben.
    await _tippe(tester, find.text('Neue Kategorie').last);
    await _speichere(tester, 'Bezeichnung', 'Rente');
    await _tippe(tester, find.text('Rente').last);
    expect(find.text(hinweis), findsNothing);
    expect(tester.widget<TextFormField>(_feld('Bezeichnung')).enabled, isTrue);
    await _speichere(tester, 'Bezeichnung', 'Rentenbeiträge');
    expect(find.text('Rentenbeiträge'), findsOneWidget);

    final einnahmen = await tester.runAsync(() => db.listenwerteVon(Listen.kategorienEinnahmen));
    expect(einnahmen, containsAll(['Gehalt', 'Nebeneinkommen', 'Rente', 'Kapitalerträge']));
    await beendeApp(tester);
  });

  testWidgets('eine Kategorie, die nur der Kontoimport benutzt, wird mit Ersatz gelöscht',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: _nurImKontoimport);
    await _oeffne(tester, 'Auswahllisten');

    expect(_verwendung(tester, 'Haustier'), '1 Stichwort');
    await _tippe(tester, find.text('Haustier'));
    expect(
      find.text('Wird von 1 Stichwort verwendet. Es wird mit umbenannt. Zum Löschen wählst du '
          'eine Ersatzkategorie.'),
      findsOneWidget,
    );

    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Kategorie löschen?'), findsOneWidget);
    expect(
      find.text('„Haustier“ wird aus der Liste entfernt. Der Kontoimport verwendet die '
          'Kategorie noch (1 Stichwort). Wähle die Kategorie, die dort stattdessen gelten soll.'),
      findsOneWidget,
    );
    // Zur Wahl stehen die übrigen Kategorien der Ausgaben in ihrer Reihenfolge.
    final ausgaben = await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben));
    expect(
      tester.widget<ErsatzkategorieDialog>(find.byType(ErsatzkategorieDialog)).kandidaten,
      [...ausgaben!]..remove('Haustier'),
    );
    expect(ausgaben, isNot(contains('Kreditraten')));
    // Ohne Ersatz lässt sich nicht löschen.
    expect(_loeschenInRueckfrage(tester).onPressed, isNull);

    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Ersatzkategorie'));
    await _tippe(tester, find.text('Sonstiges').last);
    expect(_loeschenInRueckfrage(tester).onPressed, isNotNull);
    await _tippe(tester, find.text('Löschen').last);

    // Beide Dialoge sind zu, die Kategorie fehlt in der Karte.
    expect(find.text('Kategorie löschen?'), findsNothing);
    expect(find.text('Kategorie bearbeiten'), findsNothing);
    expect(find.text('Haustier'), findsNothing);
    expect(
      await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben)),
      [...ausgaben]..remove('Haustier'),
    );
    final stichworte = await tester.runAsync(() => db.select(db.stichworte).get());
    expect(stichworte!.singleWhere((s) => s.stichwort == 'Fressnapf').kategorie, 'Sonstiges');
    await beendeApp(tester);
  });

  testWidgets('Abbrechen der Ersatzfrage ändert nichts', (tester) async {
    final db = await starteApp(tester, vorbereiten: _nurImKontoimport);
    await _oeffne(tester, 'Auswahllisten');

    await _tippe(tester, find.text('Haustier'));
    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Ersatzkategorie'));
    await _tippe(tester, find.text('Sonstiges').last);
    await _tippe(tester, find.text('Abbrechen').last);

    // Die Rückfrage ist zu, der Dialog der Kategorie steht noch.
    expect(find.text('Kategorie löschen?'), findsNothing);
    expect(find.text('Kategorie bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(_verwendung(tester, 'Haustier'), '1 Stichwort');
    final stichworte = await tester.runAsync(() => db.select(db.stichworte).get());
    expect(stichworte!.singleWhere((s) => s.stichwort == 'Fressnapf').kategorie, 'Haustier');
    await beendeApp(tester);
  });

  testWidgets('Listenzeile und Dialog nennen Einträge, Stichwörter und Importzeilen',
      (tester) async {
    // Eine neue Datenbank bringt die Stichwörter ab Werk mit: „Stadtwerke“
    // zeigt auf „Energie“, „Miete“ auf „Wohnen“.
    final db = await starteApp(tester, vorbereiten: (db) async {
      await _kategorie(db, Listen.kategorienAusgaben, 'Haustier');
      await _stichwort(db, 'Fressnapf', 'Haustier');
      await _stichwort(db, 'Futterhaus', 'Haustier');
      await _importzeile(db, -20, 'Haustier');
      await _importzeile(db, -35, 'Freizeit & Urlaub');
      for (final (bezeichnung, betrag) in [('Brennholz', 300.0), ('Heizöl', 1200.0)]) {
        await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: bezeichnung,
              kategorie: 'Energie',
              art: 'Variabel',
              betrag: betrag,
              intervall: 'jährlich',
            ));
      }
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Miete',
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: 900,
            intervall: 'monatlich',
          ));
      // Bei den Einnahmen bleibt eine einzige Kategorie – ohne Ersatz.
      await (db.delete(db.listenwerte)
            ..where((l) => l.liste.equals(Listen.kategorienEinnahmen)))
          .go();
      await _kategorie(db, Listen.kategorienEinnahmen, 'Flohmarkt');
      await _stichwort(db, 'Trödel', 'Flohmarkt');
    });
    await _oeffne(tester, 'Auswahllisten');

    Future<void> pruefe(
      String kategorie,
      String zeile,
      String hinweis, {
      bool loeschbar = false,
    }) async {
      expect(_verwendung(tester, kategorie), zeile);
      await _tippe(tester, find.text(kategorie));
      expect(find.text(hinweis), findsOneWidget, reason: kategorie);
      expect(find.text('Löschen'), loeschbar ? findsOneWidget : findsNothing, reason: kategorie);
      await _tippe(tester, find.text('Abbrechen'));
    }

    await pruefe(
      'Energie',
      '2 Einträge · 1 Stichwort',
      'Wird von 2 Einträgen und 1 Stichwort verwendet. Sie werden mit umbenannt.',
    );
    await pruefe(
      'Wohnen',
      '1 Eintrag · 1 Stichwort',
      'Wird von 1 Eintrag und 1 Stichwort verwendet. Sie werden mit umbenannt.',
    );
    await pruefe(
      'Haustier',
      '2 Stichwörter · 1 Importzeile',
      'Wird von 2 Stichwörtern und 1 Zeile der Importliste verwendet. Sie werden mit umbenannt. '
          'Zum Löschen wählst du eine Ersatzkategorie.',
      loeschbar: true,
    );
    await pruefe(
      'Freizeit & Urlaub',
      '1 Importzeile',
      'Wird von 1 Zeile der Importliste verwendet. Sie wird mit umbenannt. Zum Löschen wählst '
          'du eine Ersatzkategorie.',
      loeschbar: true,
    );
    // Die einzige Kategorie ihrer Liste hat keinen Ersatz – sie bleibt.
    await pruefe(
      'Flohmarkt',
      '1 Stichwort',
      'Wird von 1 Stichwort verwendet. Es wird mit umbenannt.',
    );

    // Die Rückfrage nennt Stichwörter und Importzeilen; der Ersatz gilt für beide.
    await _tippe(tester, find.text('Haustier'));
    await _tippe(tester, find.text('Löschen'));
    expect(
      find.text('„Haustier“ wird aus der Liste entfernt. Der Kontoimport verwendet die '
          'Kategorie noch (2 Stichwörter, 1 Zeile der Importliste). Wähle die Kategorie, die '
          'dort stattdessen gelten soll.'),
      findsOneWidget,
    );
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Ersatzkategorie'));
    await _tippe(tester, find.text('Freizeit & Urlaub').last);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Haustier'), findsNothing);
    expect(_verwendung(tester, 'Freizeit & Urlaub'), '2 Stichwörter · 2 Importzeilen');
    final zeilen = await tester.runAsync(() => db.select(db.importzeilen).get());
    expect(zeilen!.map((z) => z.kategorieManuell), everyElement('Freizeit & Urlaub'));
    await beendeApp(tester);
  });

  group('„Umbuchung“, Budget und Budgetänderungen', () {
    testWidgets('„Umbuchung“ lässt sich weder anlegen noch als neuer Name wählen',
        (tester) async {
      final db = await starteApp(tester);
      await _oeffne(tester, 'Auswahllisten');

      // Neu in beiden Listen.
      for (final neu in [find.text('Neue Kategorie').first, find.text('Neue Kategorie').last]) {
        await _tippe(tester, neu);
        await _speichere(tester, 'Bezeichnung', 'Umbuchung');
        expect(find.text(_vergebenUmbuchung), findsOneWidget);
        expect(find.text('Neue Kategorie'), findsWidgets);
        await _tippe(tester, find.text('Abbrechen'));
      }
      // Umbenennen: „Sonstiges“ der Einnahmen steht vor dem der Ausgaben.
      for (final bisher in [find.text('Sonstiges').first, find.text('Energie')]) {
        await _tippe(tester, bisher);
        await _speichere(tester, 'Bezeichnung', ' Umbuchung ');
        expect(find.text(_vergebenUmbuchung), findsOneWidget);
        expect(find.text('Kategorie bearbeiten'), findsOneWidget);
        await _tippe(tester, find.text('Abbrechen'));
      }

      final listen = await tester.runAsync(() async => (
            await db.listenwerteVon(Listen.kategorienEinnahmen),
            await db.listenwerteVon(Listen.kategorienAusgaben),
          ));
      expect(listen!.$1, isNot(contains('Umbuchung')));
      expect(listen.$2, isNot(contains('Umbuchung')));
      expect(listen.$1, contains('Sonstiges'));
      expect(listen.$2, contains('Energie'));
      await beendeApp(tester);
    });

    testWidgets('eine vorhandene Kategorie „Umbuchung“ lässt sich speichern und umbenennen',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => _kategorie(db, Listen.kategorienAusgaben, 'Umbuchung'),
      );
      await _oeffne(tester, 'Auswahllisten');

      await _tippe(tester, find.text('Umbuchung'));
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(_vergebenUmbuchung), findsNothing);
      expect(find.text('Kategorie bearbeiten'), findsNothing);
      expect(find.text('Umbuchung'), findsOneWidget);

      await _tippe(tester, find.text('Umbuchung'));
      await _speichere(tester, 'Bezeichnung', 'Umlagen');
      expect(find.text('Kategorie bearbeiten'), findsNothing);
      expect(find.text('Umbuchung'), findsNothing);
      expect(find.text('Umlagen'), findsOneWidget);
      expect(
        (await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben)))!.last,
        'Umlagen',
      );
      await beendeApp(tester);
    });

    testWidgets('lehnt das Repository einen Namen als fest vergeben ab, zeigt das Feld es',
        (tester) async {
      await starteApp(tester, ueberschreiben: [
        einstellungenRepositoryProvider.overrideWith(
          (ref) => _HaustierVergeben(ref.watch(datenbankProvider)),
        ),
      ]);
      await _oeffne(tester, 'Auswahllisten');

      await _tippe(tester, find.text('Neue Kategorie').last);
      await _speichere(tester, 'Bezeichnung', 'Haustier');

      expect(
        find.text('„Haustier“ ist fest vergeben – wähle einen anderen Namen.'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
        isNotNull,
      );
      await _speichere(tester, 'Bezeichnung', 'Haustiere');
      expect(find.text('Neue Kategorie'), findsNWidgets(2));
      expect(find.text('Haustiere'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('die Rückfrage beim Löschen nennt Budget und Budgetänderungen', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        for (final kategorie in ['Haustier', 'Hobby', 'Garten', 'Reisen', 'Kunst', 'Musik']) {
          await _kategorie(db, Listen.kategorienAusgaben, kategorie);
        }
        await _budget(db, 'Hobby');
        await _budget(db, 'Garten');
        await _budgetaenderungen(db, 'Garten', 1);
        await _budget(db, 'Reisen');
        await _budgetaenderungen(db, 'Reisen', 2);
        await _budgetaenderungen(db, 'Kunst', 1);
        await _budgetaenderungen(db, 'Musik', 3);
        // Das Budget von „Sonstiges“ gehört der Kategorie der Ausgaben.
        await _budget(db, 'Sonstiges');
      });
      await _oeffne(tester, 'Auswahllisten');
      const folge = 'auch vergangene Monate zeigen dann kein Budget mehr.';

      final faelle = {
        'Haustier': '„Haustier“ wird aus der Liste entfernt.',
        'Hobby': '„Hobby“ wird aus der Liste entfernt. Das Budget der Kategorie wird '
            'mitgelöscht; $folge',
        'Garten': '„Garten“ wird aus der Liste entfernt. Das Budget der Kategorie und seine '
            'Budgetänderung werden mitgelöscht; $folge',
        'Reisen': '„Reisen“ wird aus der Liste entfernt. Das Budget der Kategorie und seine 2 '
            'Budgetänderungen werden mitgelöscht; $folge',
        'Kunst': '„Kunst“ wird aus der Liste entfernt. Die Budgetänderung der Kategorie wird '
            'mitgelöscht; $folge',
        'Musik': '„Musik“ wird aus der Liste entfernt. Die 3 Budgetänderungen der Kategorie '
            'werden mitgelöscht; $folge',
      };
      for (final MapEntry(key: kategorie, value: text) in faelle.entries) {
        await _tippe(tester, find.text(kategorie));
        await _tippe(tester, find.text('Löschen'));
        expect(find.text('Kategorie löschen?'), findsOneWidget, reason: kategorie);
        expect(find.text(text), findsOneWidget, reason: kategorie);
        await _tippe(tester, find.text('Abbrechen').last);
        await _tippe(tester, find.text('Abbrechen'));
      }

      await _tippe(tester, find.text('Sonstiges').first);
      await _tippe(tester, find.text('Löschen'));
      expect(find.text('„Sonstiges“ wird aus der Liste entfernt.'), findsOneWidget);
      await _tippe(tester, find.text('Löschen').last);

      // Gelöscht wird mit allem, was die Rückfrage nannte.
      await _tippe(tester, find.text('Reisen'));
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);
      expect(find.text('Reisen'), findsNothing);
      final (budgets, aenderungen) = (await tester.runAsync(() async => (
            await db.select(db.budgets).get(),
            await db.select(db.budgetstaende).get(),
          )))!;
      expect(budgets.map((b) => b.kategorie), unorderedEquals(['Hobby', 'Garten', 'Sonstiges']));
      expect(aenderungen.map((a) => a.kategorie).toSet(), {'Garten', 'Kunst', 'Musik'});
      await beendeApp(tester);
    });

    testWidgets('mit Ersatz nennt die Rückfrage das Budget; „Umbuchung“ steht nicht zur Wahl',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _nurImKontoimport(db);
        await _kategorie(db, Listen.kategorienAusgaben, 'Umbuchung');
        await _budget(db, 'Haustier');
        await _budgetaenderungen(db, 'Haustier', 2);
      });
      await _oeffne(tester, 'Auswahllisten');

      await _tippe(tester, find.text('Haustier'));
      await _tippe(tester, find.text('Löschen'));
      expect(
        find.text('„Haustier“ wird aus der Liste entfernt. Das Budget der Kategorie und seine 2 '
            'Budgetänderungen werden mitgelöscht; auch vergangene Monate zeigen dann kein '
            'Budget mehr. Der Kontoimport verwendet die Kategorie noch (1 Stichwort). Wähle die '
            'Kategorie, die dort stattdessen gelten soll.'),
        findsOneWidget,
      );
      final kandidaten =
          tester.widget<ErsatzkategorieDialog>(find.byType(ErsatzkategorieDialog)).kandidaten;
      expect(kandidaten, isNot(contains('Umbuchung')));
      expect(kandidaten, isNot(contains('Haustier')));
      expect(kandidaten, contains('Sonstiges'));

      await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Ersatzkategorie'));
      expect(find.text('Umbuchung'), findsOneWidget);
      await _tippe(tester, find.text('Sonstiges').last);
      await _tippe(tester, find.text('Löschen').last);

      expect(find.text('Haustier'), findsNothing);
      final (budgets, aenderungen, stichworte) = (await tester.runAsync(() async => (
            await db.select(db.budgets).get(),
            await db.select(db.budgetstaende).get(),
            await db.select(db.stichworte).get(),
          )))!;
      // Die Beispieldaten bringen eigene Budgets mit; von „Haustier“ ist nichts geblieben.
      expect(budgets.map((b) => b.kategorie), isNot(contains('Haustier')));
      expect(aenderungen, isEmpty);
      expect(stichworte.singleWhere((s) => s.stichwort == 'Fressnapf').kategorie, 'Sonstiges');
      await beendeApp(tester);
    });

    testWidgets('lässt sich das Budget nicht lesen, fragt das Löschen nicht und löscht nichts',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await _nurImKontoimport(db);
          await _kategorie(db, Listen.kategorienAusgaben, 'Hobby');
        },
        ueberschreiben: [
          einstellungenRepositoryProvider.overrideWith(
            (ref) => _BudgetGesperrt(ref.watch(datenbankProvider)),
          ),
        ],
      );
      await _oeffne(tester, 'Auswahllisten');

      // Ohne und mit Ersatz.
      for (final kategorie in ['Hobby', 'Haustier']) {
        await _tippe(tester, find.text(kategorie));
        await _tippe(tester, find.text('Löschen'));
        expect(tester.takeException(), isNull, reason: kategorie);
        expect(find.text('Kategorie löschen?'), findsNothing, reason: kategorie);
        expect(find.text('Kategorie bearbeiten'), findsOneWidget, reason: kategorie);
        await _tippe(tester, find.text('Abbrechen'));
      }
      expect(
        await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben)),
        containsAll(['Hobby', 'Haustier']),
      );
      await beendeApp(tester);
    });

    testWidgets('die Verwendung zählt Umbuchungen nicht; ein Eingang unter einer Kategorie der '
        'Ausgaben zählt dort', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _kategorie(db, Listen.kategorienAusgaben, 'Haustier');
        await _kategorie(db, Listen.kategorienAusgaben, 'Umbuchung');
        await _buchung(db, buchungstypAusgabe, 'Haustier');
        await _buchung(db, buchungstypEinnahme, 'Haustier');
        await _buchung(db, buchungstypUmbuchungAbgang, 'Haustier');
        await _buchung(db, buchungstypUmbuchungZugang, 'Haustier');
        await _importzeile(db, 15, 'Haustier');
        // „Umbuchung“ meint im Kontoimport die Umbuchung, nicht die Kategorie.
        await _buchung(db, buchungstypUmbuchungAbgang, 'Umbuchung');
        await _stichwort(db, 'Sparkonto', 'Umbuchung');
        await _importzeile(db, -30, 'Umbuchung');
        await _importzeile(db, 30, 'Umbuchung');
      });
      await _oeffne(tester, 'Auswahllisten');

      expect(_verwendung(tester, 'Haustier'), '2 Einträge · 1 Importzeile');
      await _tippe(tester, find.text('Umbuchung'));
      expect(find.text('Wird noch nicht verwendet.'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });
  });

  testWidgets('die längste Verwendung lässt dem Namen auch im schmalen Fenster Platz',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _kategorie(db, Listen.kategorienAusgaben, 'Haustier');
      for (var i = 1; i <= 12; i++) {
        await _stichwort(db, 'Futter $i', 'Haustier');
        await _importzeile(db, -10.0 - i, 'Haustier');
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, i),
              beschreibung: 'Tierbedarf',
              kategorie: 'Haustier',
              typ: buchungstypAusgabe,
              betrag: 5,
            ));
      }
    });
    await _oeffne(tester, 'Auswahllisten');

    bool gekuerzt(String text) =>
        tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;
    const verwendung = '12 Einträge · 12 Stichwörter · 12 Importzeilen';
    expect(_verwendung(tester, 'Haustier'), verwendung);
    expect(gekuerzt(verwendung), isFalse);

    // Schmaler kürzt die Verwendung, nicht der Name; ein Überlauf ließe den Test scheitern.
    tester.view.physicalSize = const Size(1000, 960);
    await tester.pumpAndSettle();
    expect(gekuerzt(verwendung), isTrue);
    expect(gekuerzt('Haustier'), isFalse);

    // Der Dialog zählt alle drei auf; mit Einträgen bleibt nur das Umbenennen.
    await _tippe(tester, find.text('Haustier'));
    expect(
      find.text('Wird von 12 Einträgen, 12 Stichwörtern und 12 Zeilen der Importliste verwendet. '
          'Sie werden mit umbenannt.'),
      findsOneWidget,
    );
    expect(find.text('Löschen'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('Steuerparameter: ein neuer Stand gilt ab seinem Jahr', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Steuerparameter');

    expect(find.textContaining('Stand für das Planjahr 2026'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'grundfrei');
    await tester.pumpAndSettle();
    expect(find.text('Grundfreibetrag'), findsOneWidget);
    expect(find.text(euroGanz(12348)), findsOneWidget);

    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(find.textContaining('bisher ${euroGanz(12348)} seit 2026'), findsOneWidget);
    // Der Stand 2026 ist der früheste: Er lässt sich nicht löschen.
    expect(find.textContaining('löschen'), findsNothing);
    await tester.enterText(_feld('Gültig ab Jahr'), '27');
    await _speichere(tester, 'Wert', 'viel');
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    expect(find.text('Jahr von 2000 bis 2100'), findsOneWidget);
    // Das Jahr des gelieferten Stands: Der Stand wird geändert, nicht verdoppelt.
    await tester.enterText(_feld('Gültig ab Jahr'), '$_n');
    await _speichere(tester, 'Wert', '13.999');
    expect(await _staende(tester, db, 'P_GFB'), {2026: 12348.0, _n: 13999.0});

    // Für 2026 gilt weiter der alte Stand.
    expect(find.text(euroGanz(12348)), findsOneWidget);

    await _tippe(tester, _chip('Allgemein'));
    await _tippe(tester, find.text('Planjahr'));
    await _speichere(tester, 'Planjahr', '$_n');
    await _tippe(tester, _chip('Steuerparameter'));
    expect(find.text(euroGanz(13999)), findsOneWidget);
    expect(find.text('$_n'), findsOneWidget);

    await _tippe(tester, find.text('Grundfreibetrag'));
    await _tippe(tester, find.text('Stand $_n löschen'));
    expect(find.text(euroGanz(12348)), findsOneWidget);
    expect((await _staende(tester, db, 'P_GFB')).keys.toList(), [2026]);
    await beendeApp(tester);
  });

  testWidgets('Steuerparameter: der früheste von mehreren Ständen bleibt erhalten',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      for (final (jahr, wert) in [(_n + 1, 20000.0), (_n + 2, 21000.0)]) {
        await db.into(db.parameterwerte).insert(ParameterwerteCompanion.insert(
              schluessel: 'P_GFB',
              gueltigAbJahr: jahr,
              wert: wert,
              bezeichnung: 'Grundfreibetrag',
            ));
      }
    });
    await _oeffne(tester, 'Steuerparameter');
    Future<void> planjahr(int jahr) async {
      await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '$jahr'));
      await tester.pumpAndSettle();
    }

    // Im Planjahr 2026 gilt der früheste Stand: Löschen gibt es nicht, der
    // Hinweis sagt, warum.
    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(
      find.textContaining(
        'bisher ${euroGanz(12348)} seit 2026 · mitgeliefert · frühester Stand – bleibt erhalten',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('löschen'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));

    // Die späteren lassen sich löschen.
    await planjahr(_n + 2);
    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(find.textContaining('bisher ${euroGanz(21000)} seit ${_n + 2}'), findsOneWidget);
    expect(find.textContaining('frühester Stand'), findsNothing);
    await _tippe(tester, find.text('Stand ${_n + 2} löschen'));

    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(find.textContaining('bisher ${euroGanz(20000)} seit ${_n + 1}'), findsOneWidget);
    await _tippe(tester, find.text('Stand ${_n + 1} löschen'));

    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(find.textContaining('bisher ${_euro(_gfb.wert)} seit $_n'), findsOneWidget);
    expect(find.textContaining('frühester Stand'), findsNothing);
    await _tippe(tester, find.text('Abbrechen'));
    expect((await _staende(tester, db, 'P_GFB')).keys.toList(), [2026, _n]);
    await beendeApp(tester);
  });

  testWidgets('Steuerparameter: der Verlauf zeigt jeden Stand mit Herkunft und wählt ihn',
      (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Steuerparameter');

    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(find.text('Verlauf'), findsOneWidget);
    expect(_imDialog(find.text('ab 2026')), findsOneWidget);
    expect(_imDialog(find.text('ab $_n')), findsOneWidget);
    expect(find.text(_gfb.vorlaeufig ? 'vorläufig' : 'mitgeliefert'), findsWidgets);
    expect(find.text('eigener Wert'), findsNothing);

    await _tippe(tester, _imDialog(find.text('ab $_n')));
    expect(_text(tester, 'Wert'), parameterZahl(_gfb.wert, Parametereinheit.euro));
    expect(_text(tester, 'Gültig ab Jahr'), '$_n');
    expect(find.textContaining('bisher ${_euro(_gfb.wert)} seit $_n'), findsOneWidget);
    await _tippe(tester, find.text('Stand $_n löschen'));
    expect((await _staende(tester, db, 'P_GFB')).keys.toList(), [2026]);
    await beendeApp(tester);
  });

  testWidgets('Steuerparameter: ein eigener Wert lässt sich durch den mitgelieferten ersetzen',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await db.customStatement('UPDATE parameterwerte SET wert = 11111 '
          "WHERE schluessel = 'P_GFB' AND gueltig_ab_jahr = $_n");
      await db.setzeEinstellung(Einstellung.planjahr, '$_n');
    });
    await _oeffne(tester, 'Steuerparameter');

    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(
      find.textContaining('bisher ${euroGanz(11111)} seit $_n · eigener Wert, mitgeliefert '
          '${_euro(_gfb.wert)}'),
      findsOneWidget,
    );
    expect(_imDialog(find.text('eigener Wert')), findsOneWidget);
    await _tippe(tester, find.text('Mitgelieferten Wert einsetzen'));
    expect(_text(tester, 'Wert'), parameterZahl(_gfb.wert, Parametereinheit.euro));
    expect(find.text('Mitgelieferten Wert einsetzen'), findsNothing);
    await _tippe(tester, find.text('Speichern'));
    expect((await _staende(tester, db, 'P_GFB'))[_n], _gfb.wert);
    await beendeApp(tester);
  });

  for (final auchFuer in [true, false]) {
    testWidgets(
        'Kirchensteuersatz: ein eigener Wert gilt ${auchFuer ? 'auch' : 'nicht'} im '
        'mitgelieferten Stand danach', (tester) async {
      final db = await starteApp(tester);
      await _oeffne(tester, 'Steuerparameter');

      // Sachliche Parameter fragen nicht.
      await _tippe(tester, find.text('Grundfreibetrag'));
      expect(find.textContaining('Auch für'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));

      await tester.enterText(find.byType(TextField).first, 'Kirchensteuer');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Kirchensteuersatz'));
      expect(find.text('Auch für $_n verwenden'), findsOneWidget);
      expect(find.text('Dort steht noch der mitgelieferte Wert.'), findsOneWidget);
      if (!auchFuer) await _tippe(tester, find.byType(CheckboxListTile));
      await _speichere(tester, 'Wert', '8');

      expect(await _staende(tester, db, 'P_KiSt'), {2026: 0.08, _n: auchFuer ? 0.08 : 0.09});
      await beendeApp(tester);
    });
  }

  testWidgets('Steuerparameter: Band und Status-Chips zeigen vorläufige und eigene Werte',
      (tester) async {
    final db = await starteApp(
      tester,
      ueberschreiben: [parameterlieferungenProvider.overrideWithValue(_lieferungen({'P_GFB'}))],
      vorbereiten: (db) => db.customStatement(
          "UPDATE parameterwerte SET wert = 0.08 WHERE schluessel = 'P_KiSt' "
          'AND gueltig_ab_jahr = 2026'),
    );
    await _oeffne(tester, 'Steuerparameter');
    expect(find.text('Werte $_n ansehen'), findsOneWidget);
    expect(find.text('Für $_n ist 1 Wert vorläufig.'), findsOneWidget);
    expect(find.text('Übersicht $_n'), findsOneWidget);

    Finder chipIn(String zeile) => find.descendant(
          of: find.ancestor(of: find.text(zeile), matching: find.byType(InkWell)).first,
          matching: find.byType(StatusChip),
        );
    Future<String?> chip(String zeile) async {
      await tester.enterText(find.byType(TextField).first, zeile);
      await tester.pumpAndSettle();
      return chipIn(zeile).evaluate().isEmpty
          ? null
          : tester.widget<StatusChip>(chipIn(zeile)).text;
    }

    // Planjahr 2026: der eigene Kirchensteuersatz, der Grundfreibetrag ohne Chip.
    expect(await chip('Kirchensteuersatz'), 'eigener Wert');
    expect(await chip('Grundfreibetrag'), isNull);

    await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '$_n'));
    await tester.pumpAndSettle();
    expect(await chip('Grundfreibetrag'), 'vorläufig');
    expect(await chip('Kirchensteuersatz'), isNull);
    await beendeApp(tester);
  });

  for (final (vorlaeufig, satz) in [
    (<String>{}, '2 Werte haben keinen Stand für $_n.'),
    ({'P_GFB'}, 'Für $_n ist 1 Wert vorläufig, 2 Werte haben keinen Stand.'),
    ({'P_GFB', 'P_KiG'}, 'Für $_n sind 2 Werte vorläufig, 2 Werte haben keinen Stand.'),
  ]) {
    testWidgets('Steuerparameter: Band „$satz“ öffnet die Übersicht', (tester) async {
      await starteApp(
        tester,
        ueberschreiben: [parameterlieferungenProvider.overrideWithValue(_lieferungen(vorlaeufig))],
        vorbereiten: (db) => db.customStatement('DELETE FROM parameterwerte '
            "WHERE schluessel IN ('P_ANPausch', 'P_SparerPB') AND gueltig_ab_jahr = $_n"),
      );
      await _oeffne(tester, 'Steuerparameter');
      expect(find.text(satz), findsOneWidget);
      await _tippe(tester, find.text('Übersicht $_n'));
      expect(find.byType(ParameteruebersichtDialog), findsOneWidget);
      expect(find.text('Werte $_n'), findsOneWidget);
      await _tippe(tester, find.text('OK'));
      await beendeApp(tester);
    });
  }

  testWidgets('Steuerparameter: ohne vorläufige Werte und mit allen Ständen kein Band',
      (tester) async {
    await starteApp(
      tester,
      ueberschreiben: [parameterlieferungenProvider.overrideWithValue(_lieferungen({}))],
    );
    await _oeffne(tester, 'Steuerparameter');
    expect(find.byType(Hinweisband), findsNothing);
    expect(find.text('Werte $_n ansehen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Prozentwerte werden als Prozent gezeigt und eingegeben', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Steuerparameter');

    await tester.enterText(find.byType(TextField).first, 'KV allgemeiner');
    await tester.pumpAndSettle();
    expect(find.text('14,6\u00A0%'), findsOneWidget);

    await _tippe(tester, find.text('KV allgemeiner Beitragssatz'));
    expect(tester.widget<TextFormField>(_feld('Wert')).controller!.text, '14,6');
    await _speichere(tester, 'Wert', '14,75');
    expect(find.text('14,75\u00A0%'), findsOneWidget);

    final satz = await tester.runAsync(() => db.parametersatz(testStichtag.year));
    expect(satz!.wert('P_KV'), closeTo(0.1475, 1e-12));

    await tester.enterText(find.byType(TextField).first, 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Kein Parameter passt zur Suche.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Enter speichert den Dialog; ein ungültiger Wert bleibt mit Fehlertext offen',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    for (final (taste, tage) in [
      (LogicalKeyboardKey.enter, '90'),
      (LogicalKeyboardKey.numpadEnter, '45'),
    ]) {
      await _tippe(tester, find.text('Warnfrist Kündigung'));
      await tester.enterText(_feld('Warnfrist Kündigung'), 'bald');
      await tester.sendKeyEvent(taste);
      await tester.pumpAndSettle();
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);

      await tester.enterText(_feld('Warnfrist Kündigung'), tage);
      await tester.sendKeyEvent(taste);
      await tester.pumpAndSettle();
      expect(find.text('$tage Tage'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    }
    await beendeApp(tester);
  });

  testWidgets('Enter legt eine neue Kategorie genau einmal an', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Auswahllisten');

    await _tippe(tester, find.text('Neue Kategorie').last);
    await tester.enterText(_feld('Bezeichnung'), 'Haustier');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Kategorien Ausgaben'), findsOneWidget);
    final ausgaben = await tester.runAsync(() => db.listenwerteVon(Listen.kategorienAusgaben));
    expect(ausgaben!.where((k) => k == 'Haustier'), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('die Zeile „Konten“ folgt „Anfangssaldo Girokonto“ und öffnet die Kontenliste',
      (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    final konten = find.widgetWithText(Detailzeile, 'Konten');
    expect(konten, findsOneWidget);
    expect(
      find.descendant(
        of: konten,
        matching: find.text(
            'Name, Anfangsstand und Abgleich deiner Konten verwaltest du im Haushaltsbuch.'),
      ),
      findsOneWidget,
    );
    expect(find.descendant(of: konten, matching: find.text('Konten verwalten …')),
        findsOneWidget);
    final zeilen = tester.widgetList<Detailzeile>(find.byType(Detailzeile)).toList();
    final saldo = zeilen.indexWhere((z) => z.titel == 'Anfangssaldo Girokonto');
    expect(zeilen[saldo + 1].titel, 'Konten');
    expect(zeilen.last.titel, 'Daten prüfen');

    await _tippe(tester, konten);
    expect(find.text('Anfangsstand, Kontostand und Abgleich deiner Konten'), findsOneWidget);
    expect(find.text('Girokonto · Gemeinsam · Hauptkonto'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(TextButton, 'Haushaltsbuch'));
    expect(find.text('Noch keine Buchungen'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Anfangssaldo mit Konten', () {
    const titel = 'Anfangssaldo';
    const beschreibung = 'Summe deiner geführten Konten am 01.01. des Planjahres';

    /// Die Zeile zum Anfangssaldo und ihre Nachbarin.
    (Detailzeile, Detailzeile) zeile(WidgetTester tester) {
      final zeilen = tester.widgetList<Detailzeile>(find.byType(Detailzeile)).toList();
      final i = zeilen.indexWhere((z) => z.titel.startsWith('Anfangssaldo'));
      return (zeilen[i], zeilen[i + 1]);
    }

    testWidgets('ein Konto mit Anfangsstand macht aus „Anfangssaldo Girokonto“ die Summe der '
        'Konten; ohne Anfangsstand steht wieder der alte Text', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => db.update(db.konten).write(KontenCompanion(
              anfangsstand: const Value(1000),
              anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
            )),
      );
      await _oeffne(tester);
      var (saldo, naechste) = zeile(tester);
      expect((saldo.titel, saldo.beschreibung), (titel, beschreibung));
      expect(naechste.titel, 'Konten');
      expect(find.text('Anfangssaldo Girokonto'), findsNothing);
      expect(find.text('Kontostand am 01.01. des Planjahres'), findsNothing);

      // Ohne Datum gilt der Anfangsstand nicht – die Zeile ist wieder die alte.
      await tester.runAsync(() => db
          .update(db.konten)
          .write(const KontenCompanion(anfangsstandAm: Value(null))));
      await tester.pumpAndSettle();
      (saldo, naechste) = zeile(tester);
      expect((saldo.titel, saldo.beschreibung),
          ('Anfangssaldo Girokonto', 'Kontostand am 01.01. des Planjahres'));
      expect(find.text(beschreibung), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('im Beispielhaushalt öffnet „Anfangssaldo“ den Dialog mit der Summe der Konten',
        (tester) async {
      await starteBeispielhaushalt(tester);
      await _oeffne(tester);
      final (saldo, naechste) = zeile(tester);
      expect((saldo.titel, saldo.beschreibung), (titel, beschreibung));
      expect(naechste.titel, 'Konten');

      await _tippe(tester, find.widgetWithText(Detailzeile, titel));
      expect(_imDialog(find.text(titel)), findsWidgets);
      expect(_imDialog(find.textContaining('Summe deiner geführten Konten am 01.01.')),
          findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });
  });
}
