import 'dart:async';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:fl_chart/fl_chart.dart';
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart' show KontoimportRepository;
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/zahlungen_repository.dart'
    show ZahlungFehlt, ZahlungenRepository;
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart'
    show kontoimportRepositoryProvider;
import 'package:finanzplanung/ui/kredite/kredite_anbieter.dart';
import 'package:finanzplanung/ui/kredite/kredite_screen.dart';
import 'package:finanzplanung/ui/kredite/kreditzahlung_dialog.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart'
    show zahlungenRepositoryProvider;
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneKredite(WidgetTester tester) async {
  await tester.tap(find.text('Kredite & Tilgungsplan'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Öffnet die Detailansicht des Autokredits.
Future<void> _oeffneAutokredit(WidgetTester tester) async {
  await _oeffneKredite(tester);
  await tester.tap(find.text('Autokredit').first);
  await tester.pumpAndSettle();
}

/// Tippt den Chip [text] über der Tabelle der Detailansicht an.
Future<void> _waehle(WidgetTester tester, String text) async {
  final chip = find.widgetWithText(AuswahlChip, text);
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

bool _gewaehlt(WidgetTester tester, String text) =>
    tester.widget<AuswahlChip>(find.widgetWithText(AuswahlChip, text)).ausgewaehlt;

/// Öffnet „Zahlung bearbeiten“ für die Zeile vom [datum] der Zahlungstabelle.
Future<void> _bearbeite(WidgetTester tester, String datum) async {
  await tester.tap(find.text(datum));
  await tester.pumpAndSettle();
  expect(find.text('Zahlung bearbeiten'), findsOneWidget);
}

/// Wählt im Auswahlfeld [feld] des Dialogs den Eintrag [eintrag].
Future<void> _auswahl<T>(WidgetTester tester, String feld, String eintrag) async {
  await tester.tap(find.widgetWithText(DropdownButtonFormField<T>, feld));
  await tester.pumpAndSettle();
  await tester.tap(find.text(eintrag).last);
  await tester.pumpAndSettle();
}

Finder _imDialog(Finder finder) =>
    find.descendant(of: find.byType(Dialograhmen), matching: finder);

/// Die Rate des Autokredits vom 15.11.2026 aus der Finanzmappe.
Future<ZahlungZeile> _novemberrate(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => (db.select(db.zahlungen)
          ..where((z) =>
              z.zuordnung.equals('Autokredit') &
              z.datum.equalsValue(DateTime.utc(2026, 11, 15))))
        .getSingle()))!;

/// Hält das Ändern und Löschen einer Zahlung an, bis [frei] fertig ist.
class _LangsameZahlungen extends ZahlungenRepository {
  _LangsameZahlungen(super.db, this.frei);

  final Completer<void> frei;
  int aufrufe = 0;

  @override
  Future<void> aendern(
    int id, {
    required bool kredit,
    required String zuordnung,
    required String zahlungsart,
    required DateTime datum,
    required double betrag,
    required String notiz,
    String? gezahltVon,
    int? kontoId,
    bool? eingang,
  }) {
    aufrufe++;
    return frei.future;
  }

  @override
  Future<void> loeschen(int id, {required bool kredit, bool mitBeleg = false}) {
    aufrufe++;
    return frei.future;
  }
}

/// Hält das Erfassen einer Zahlung an, bis [frei] fertig ist.
class _LangsamesErfassen extends KrediteRepository {
  _LangsamesErfassen(super.db, this.frei);

  final Completer<void> frei;
  int aufrufe = 0;

  @override
  Future<void> zahlungErfassen({
    required String kredit,
    required DateTime datum,
    required double betrag,
    required bool sondertilgung,
    String gezahltVon = gezahltVonGemeinsam,
    String notiz = '',
    int? kontoId,
    bool eingang = false,
  }) async {
    aufrufe++;
    await frei.future;
    await super.zahlungErfassen(
      kredit: kredit,
      datum: datum,
      betrag: betrag,
      sondertilgung: sondertilgung,
      gezahltVon: gezahltVon,
      notiz: notiz,
      kontoId: kontoId,
      eingang: eingang,
    );
  }
}

const _artsatzSondertilgung = 'Als Sondertilgung zählt die Zahlung nicht mehr als Rate – der '
    'Kredit kann dann eine fehlende Rate melden –, und im Budget zählt sie nicht mehr. Die '
    'Restschuld bleibt gleich.';

/// Ein Kontoimport, der die Stichwörter zu einem Kredit nicht zählen kann.
class _OhneZaehlung extends KontoimportRepository {
  _OhneZaehlung(super.db);

  @override
  Future<int> stichwoerterAuf({required bool kredit, required String name}) =>
      Future.error(StateError('gesperrt'));
}

void main() {
  testWidgets('Übersicht zeigt die Kredite der Finanzmappe mit den Werten aus Excel',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);

    // Kopfzeile: Kreditraten laufender Kredite und Summe „Restschuld Ist“ (Dashboard der Mappe).
    expect(find.textContaining('3 Kredite'), findsOneWidget);
    expect(find.textContaining('596,57'), findsOneWidget);
    expect(find.textContaining('11.740,39'), findsOneWidget);

    // Zeile Autokredit: Rate, Restschuld Ist, Getilgt, voraussichtliches Ende.
    expect(find.textContaining('338,86'), findsWidgets);
    expect(find.textContaining('7.948,49'), findsOneWidget);
    expect(find.text('15.12.2028'), findsOneWidget);
    expect(find.text('Plangemäß + Sondertilgung'), findsNWidgets(2));
    expect(find.text('1 Rate fehlt'), findsOneWidget);

    // Aufteilung nach Personen mit den Namen aus den Einstellungen.
    expect(find.textContaining('Markus hat 500'), findsOneWidget);
    expect(find.textContaining('Petra hat 437'), findsOneWidget);
    expect(find.text('ausgeglichen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Detailansicht zeigt Kennzahlen, Diagramm und Tilgungsplan', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    await tester.tap(find.text('Autokredit').first);
    await tester.pumpAndSettle();

    // Kennzahlen des Blatts Tilgungsplan.
    expect(find.textContaining('7.948,43'), findsWidgets); // Restschuld heute
    expect(find.text('15.12.2028'), findsWidgets); // letzte Rate
    expect(find.text('noch 25 Raten'), findsOneWidget);
    expect(find.textContaining('2.216,00'), findsOneWidget); // Zinsen gesamt
    expect(find.textContaining('115,49'), findsOneWidget); // Zinsersparnis
    expect(find.text('57 Raten · 32 fällig · 0 fehlen'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);

    // Der Plan steht bei den zuletzt fälligen Raten, nicht am Kreditbeginn.
    expect(find.text('15.11.2026'), findsOneWidget);
    expect(find.text('15.04.2024'), findsNothing);
    expect(find.text('bezahlt'), findsWidgets);
    expect(find.text('geplant'), findsWidgets);

    await tester.tap(find.text('Kredite'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 Kredite'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine nachgetragene Rate behebt den Zahlungsrückstand', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    expect(find.text('1 Rate fehlt'), findsOneWidget);

    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    // Vorbelegt: erster Kredit der Liste (der Fernseher) mit seiner Rate und dem Stichtag.
    expect(find.textContaining('Vereinbarte Rate: 60,00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '60,00'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('1 Rate fehlt'), findsNothing);
    expect(find.text('Plangemäß'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine beim Speichern geöffnete Auswahl hält „Zahlung erfassen“ nicht offen',
      (tester) async {
    final weiter = Completer<void>();
    late _LangsamesErfassen repository;
    final db = await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
      krediteRepositoryProvider.overrideWith(
        (ref) => repository = _LangsamesErfassen(ref.watch(datenbankProvider), weiter),
      ),
    ]);
    final vorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
    await _oeffneKredite(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
    await tester.pumpAndSettle();
    expect(ModalRoute.of(tester.element(find.byType(Dialograhmen)))!.isCurrent, isFalse);

    weiter.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Dialograhmen), findsNothing);
    expect(find.byType(KrediteScreen), findsOneWidget);
    expect(repository.aufrufe, 1);
    expect(await tester.runAsync(() => db.select(db.zahlungen).get()), hasLength(vorher + 1));
    await beendeApp(tester);
  });

  testWidgets('gibt es den Kredit nicht mehr, wird die Zahlung nicht erfasst', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    final vorher = (await tester.runAsync(() => db.select(db.zahlungen).get()))!.length;
    await _oeffneKredite(tester);
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vereinbarte Rate: 60,00'), findsOneWidget);

    // Der vorbelegte Kredit verschwindet, während der Dialog offen ist – an
    // der App vorbei, damit der Dialog davon nichts erfährt.
    await tester.runAsync(
      () => db.customStatement("DELETE FROM kredite WHERE name = '0%-Finanzierung Fernseher'"),
    );
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(
      find.text('Den Kredit „0%-Finanzierung Fernseher“ gibt es nicht mehr.'),
      findsOneWidget,
    );
    // Der Dialog bleibt offen und lässt sich weiter bedienen.
    expect(find.textContaining('Vereinbarte Rate: 60,00'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed,
      isNotNull,
    );
    expect(await tester.runAsync(() => db.select(db.zahlungen).get()), hasLength(vorher));
    await beendeApp(tester);
  });

  testWidgets('eine Sondertilgung senkt die Restschuld', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    await tester.tap(find.text('Küchenfinanzierung').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zahlung erfassen'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sondertilgung').last);
    await tester.pumpAndSettle();
    // Eine Sondertilgung hat keinen üblichen Betrag – das Feld ist leer.
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Betrag angeben, z. B. 250,00'), findsOneWidget);

    await tester.enterText(_feld('Betrag'), '1.000');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    final neu = zahlungen!.last;
    expect(neu.zuordnung, 'Küchenfinanzierung');
    expect(neu.zahlungsart, zahlungsartSondertilgung);
    expect(neu.betrag, 1000);
    // Sondertilgungen bisher 500 €, jetzt 1.500 €.
    expect(find.textContaining('1.500,00'), findsWidgets);
    await beendeApp(tester);
  });

  testWidgets('ein neuer Kredit erscheint mit berechneter Rate in der Übersicht', (tester) async {
    await starteApp(tester);
    await _oeffneKredite(tester);
    expect(find.text('Noch keine Kredite'), findsOneWidget);

    await tester.tap(find.text('Neuer Kredit').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsOneWidget); // Name
    expect(find.text('Betrag über 0 angeben'), findsOneWidget);
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    await tester.enterText(_feld('Kredit'), 'Autokredit');
    await tester.enterText(_feld('Kreditsumme'), '18.000');
    await tester.enterText(_feld('Zinssatz pro Jahr'), '4,9');
    await tester.enterText(_feld('Laufzeit'), '60');
    await tester.enterText(_feld('Erste Rate'), '15.04.2024');
    await tester.pump();
    // Dieselben Werte wie für den Autokredit in der Finanzmappe.
    expect(find.textContaining('Monatsrate 338,86'), findsOneWidget);
    expect(find.textContaining('letzte Rate 15.03.2029'), findsOneWidget);
    expect(find.textContaining('Zinsen gesamt 2.331,49'), findsOneWidget);

    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Autokredit'), findsOneWidget);
    expect(find.textContaining('1 Kredit ·'), findsOneWidget);
    // Ohne „Zahlungen erfasst ab“ gilt der Kredit als planmäßig bedient.
    expect(find.text('Keine Erfassung'), findsOneWidget);
    expect(find.textContaining('8.948,49'), findsWidgets); // Restschuld nach Plan
    // Allein getragen: keine Aufteilung nach Personen.
    expect(find.text('Aufteilung nach Personen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Kredit lässt sich aus der Detailansicht löschen', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneKredite(tester);
    await tester.tap(find.text('Autokredit').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Kredit bearbeiten'), findsOneWidget);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    // Zurück in der Übersicht, ohne den Kredit und ohne seine Zahlungen.
    expect(find.textContaining('2 Kredite'), findsOneWidget);
    expect(find.text('Autokredit'), findsNothing);
    final zahlungen = await tester.runAsync(() => db.select(db.zahlungen).get());
    expect(zahlungen!.where((z) => z.zuordnung == 'Autokredit'), isEmpty);
    // Zahlungen auf Verträge bleiben erhalten.
    expect(zahlungen.where((z) => z.zahlungsart == 'Vertragszahlung'), isNotEmpty);
    await beendeApp(tester);
  });

  testWidgets('die Rückfrage zum Löschen nennt die Stichwörter, die sich den Kredit merken',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneAutokredit(tester);
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();

    // Ohne Stichwort lautet die Rückfrage wie bisher.
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(
      find.text('„Autokredit“ und alle dazu erfassten Raten und Sondertilgungen werden '
          'gelöscht. Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();

    // Zwei Stichwörter haben sich den Kredit gemerkt; eine Sondertilgung zählt nicht.
    await tester.runAsync(() async {
      for (final (position, stichwort, zahlungsart) in [
        (1, 'Musterbank', zahlungsartKreditrate),
        (2, 'Darlehen', zahlungsartKreditrate),
        (3, 'Sonderzahlung', zahlungsartSondertilgung),
      ]) {
        await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: position,
              stichwort: stichwort,
              kategorie: 'Kreditraten',
              ziel: const Value('Zahlungen'),
              zahlungsart: Value(zahlungsart),
              zuordnung: const Value('Autokredit'),
            ));
      }
    });
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(
      find.text('„Autokredit“ und alle dazu erfassten Raten und Sondertilgungen werden '
          'gelöscht. 2 Stichwörter verlieren ihre Zuordnung; der Kontoimport schlägt dann '
          'selbst vor. Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    final stichworte = (await tester.runAsync(() => db.select(db.stichworte).get()))!;
    final gemerkt = {for (final s in stichworte) s.stichwort: (s.zahlungsart, s.zuordnung)};
    expect(gemerkt['Musterbank'], (null, null));
    expect(gemerkt['Darlehen'], (null, null));
    expect(gemerkt['Sonderzahlung'], (zahlungsartSondertilgung, 'Autokredit'));
    await beendeApp(tester);
  });

  testWidgets('lassen sich die Stichwörter nicht zählen, fragt „Kredit löschen?“ wie bisher',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await ladeMappe(db);
        await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 1,
              stichwort: 'Musterbank',
              kategorie: 'Kreditraten',
              ziel: const Value('Zahlungen'),
              zahlungsart: const Value(zahlungsartKreditrate),
              zuordnung: const Value('Autokredit'),
            ));
      },
      ueberschreiben: [
        kontoimportRepositoryProvider
            .overrideWith((ref) => _OhneZaehlung(ref.watch(datenbankProvider))),
      ],
    );
    await _oeffneAutokredit(tester);
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(
      find.text('„Autokredit“ und alle dazu erfassten Raten und Sondertilgungen werden '
          'gelöscht. Das lässt sich nicht rückgängig machen.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();
    await beendeApp(tester);
  });

  group('Zahlungen eines Kredits', () {
    testWidgets('die Detailansicht schaltet zwischen Tilgungsplan und Zahlungen um',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      final person1 = (await tester.runAsync(() => (db.select(db.personen)
                ..where((p) => p.person.equals(gezahltVonPerson1)))
              .getSingle()))!
          .name;
      await _oeffneAutokredit(tester);
      expect(_gewaehlt(tester, 'Tilgungsplan'), isTrue);

      await _waehle(tester, 'Zahlungen');
      expect(_gewaehlt(tester, 'Zahlungen'), isTrue);
      expect(find.text('3 Zahlungen'), findsOneWidget);
      // Jetzt steht die Zahlung da, nicht mehr die Rate des Plans.
      expect(find.text('15.11.2026'), findsOneWidget);
      expect(find.text('15.10.2026'), findsOneWidget);
      expect(find.text('20.11.2026'), findsOneWidget);
      expect(find.text('aus Weihnachtsgeld'), findsOneWidget);
      expect(find.text(person1), findsOneWidget);
      expect(find.text('Gemeinsam'), findsNWidgets(2));
      expect(find.text('Sondertilgung'), findsOneWidget);
      expect(find.text('Kreditrate'), findsNWidgets(2));
      expect(find.text('15.04.2024'), findsNothing);
      // Neueste zuerst.
      expect(
        tester.getTopLeft(find.text('20.11.2026')).dy,
        lessThan(tester.getTopLeft(find.text('15.11.2026')).dy),
      );

      await _waehle(tester, 'Tilgungsplan');
      expect(find.text('15.11.2026'), findsOneWidget);
      expect(find.text('57 Raten · 32 fällig · 0 fehlen'), findsOneWidget);
      expect(find.text('aus Weihnachtsgeld'), findsNothing);

      // Zurück und neu geöffnet beginnt die Ansicht wieder beim Tilgungsplan.
      await _waehle(tester, 'Zahlungen');
      await tester.tap(find.text('Kredite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Autokredit').first);
      await tester.pumpAndSettle();
      expect(_gewaehlt(tester, 'Tilgungsplan'), isTrue);
      expect(find.text('57 Raten · 32 fällig · 0 fehlen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Zahlung sagt die Tabelle das', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await (db.delete(db.zahlungen)..where((z) => z.zuordnung.equals('Autokredit'))).go();
      });
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      expect(find.text('0 Zahlungen'), findsOneWidget);
      expect(find.text('Für diesen Kredit ist noch keine Zahlung erfasst.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung lässt sich bearbeiten; die Hinweise folgen der Eingabe',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      final rate = await _novemberrate(tester, db);
      await _oeffneAutokredit(tester);

      // Beim Erfassen gibt es keine Hinweise.
      await tester.tap(find.text('Zahlung erfassen'));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung erfassen'), findsNWidgets(2));
      await tester.enterText(_feld('Betrag'), '300');
      await tester.pump();
      expect(find.byType(Hinweisband), findsNothing);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');
      expect(find.widgetWithText(TextFormField, '338,86'), findsOneWidget);
      expect(_imDialog(find.text(zahlungsartKreditrate)), findsOneWidget);
      expect(_imDialog(find.text('Autokredit')), findsOneWidget);
      expect(_imDialog(find.text('Löschen')), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);

      // Die Art schlägt keinen Betrag vor; der Satz zur Art erscheint.
      await _auswahl<bool>(tester, 'Art', zahlungsartSondertilgung);
      expect(find.widgetWithText(TextFormField, '338,86'), findsOneWidget);
      expect(find.text(_artsatzSondertilgung), findsOneWidget);
      expect(find.byType(Hinweisband), findsOneWidget);

      // Auch ein anderer Kredit ändert den Betrag nicht.
      await _auswahl<KreditMitStand>(tester, 'Kredit', 'Küchenfinanzierung');
      expect(find.widgetWithText(TextFormField, '338,86'), findsOneWidget);
      await _auswahl<KreditMitStand>(tester, 'Kredit', 'Autokredit');
      expect(find.widgetWithText(TextFormField, '338,86'), findsOneWidget);
      expect(find.byType(Hinweisband), findsOneWidget);

      await tester.enterText(_feld('Betrag'), '300');
      await tester.pump();
      final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
      expect([for (final b in baender) b.typ],
          [StatusTyp.info, StatusTyp.warnung, StatusTyp.info]);
      expect(baender[0].text, importsatzAendern);
      expect(baender[1].text, contains('ab dem 30.11.2026'));
      expect(baender[2].text, _artsatzSondertilgung);

      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung bearbeiten'), findsNothing);
      final gespeichert = (await tester.runAsync(() =>
          (db.select(db.zahlungen)..where((z) => z.id.equals(rate.id))).getSingle()))!;
      expect(gespeichert.betrag, closeTo(300, 0.001));
      expect(gespeichert.zahlungsart, zahlungsartSondertilgung);
      expect(gespeichert.zuordnung, 'Autokredit');
      expect(gespeichert.gezahltVon, gezahltVonGemeinsam);
      // Die Ansicht bleibt bei den Zahlungen.
      expect(_gewaehlt(tester, 'Zahlungen'), isTrue);
      expect(find.text('Sondertilgung'), findsNWidgets(2));
      expect(find.text(euro(300)), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('halbe Cent zeigen unverändert kein Band, ein Cent weniger schon',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await (db.update(db.zahlungen)
              ..where((z) =>
                  z.zuordnung.equals('Autokredit') &
                  z.datum.equalsValue(DateTime.utc(2026, 11, 15))))
            .write(const ZahlungenCompanion(betrag: Value(1.045)));
      });
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');
      expect(find.widgetWithText(TextFormField, '1,04'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await tester.enterText(_feld('Betrag'), '1,03');
      await tester.pump();
      final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
      expect(baender, hasLength(2));
      expect(baender[0].text, importsatzAendern);
      expect(baender[1].text, contains('ab dem 30.11.2026'));
      await tester.enterText(_feld('Betrag'), '1,04');
      await tester.pump();
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung lässt sich nach einer Rückfrage löschen', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      final rate = await _novemberrate(tester, db);
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');

      await tester.tap(_imDialog(find.text('Löschen')));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung löschen?'), findsOneWidget);
      expect(
        find.text('Die Zahlung vom 15.11.2026 über ${euro(338.86)} auf „Autokredit“ wird '
            'gelöscht. Liest du einen Kontoauszug mit dieser Zahlung noch einmal ein, erscheint '
            'die Buchung wieder als neu.'),
        findsOneWidget,
      );
      final band = tester.widget<Hinweisband>(find.byType(Hinweisband));
      expect(band.typ, StatusTyp.warnung);
      expect(band.text, startsWith('Festgehaltene Monatsstände ab dem 30.11.2026 '));

      // Abbrechen lässt alles stehen.
      await tester.tap(find.text('Abbrechen').last);
      await tester.pumpAndSettle();
      expect(find.text('Zahlung löschen?'), findsNothing);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(
        await tester.runAsync(() =>
            (db.select(db.zahlungen)..where((z) => z.id.equals(rate.id))).getSingleOrNull()),
        isNotNull,
      );

      await tester.tap(_imDialog(find.text('Löschen')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(find.text('Zahlung bearbeiten'), findsNothing);
      expect(
        await tester.runAsync(() =>
            (db.select(db.zahlungen)..where((z) => z.id.equals(rate.id))).getSingleOrNull()),
        isNull,
      );
      expect(_gewaehlt(tester, 'Zahlungen'), isTrue);
      expect(find.text('2 Zahlungen'), findsOneWidget);
      expect(find.text('15.11.2026'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('zu einer Kreditzahlung gibt es keinen Steuerbeleg', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        final rate = await (db.select(db.zahlungen)
              ..where((z) =>
                  z.zuordnung.equals('Autokredit') &
                  z.datum.equalsValue(DateTime.utc(2026, 11, 15))))
            .getSingle();
        // Ein Verweis auf sie zählt nicht: Der Beleg gilt als von Hand erfasst.
        await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2026, 11, 15),
              beschreibung: 'Rate',
              steuerkategorie: 'Haushaltsnahe Dienstleistungen',
              betrag: 338.86,
              herkunft: const Value('zahlung'),
              zahlungId: Value(rate.id),
            ));
      });
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      expect(find.text('Steuerbeleg'), findsNothing);
      await _bearbeite(tester, '15.11.2026');
      expect(_imDialog(find.textContaining('Steuerbeleg')), findsNothing);

      await tester.tap(_imDialog(find.text('Löschen')));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung löschen?'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.textContaining('Steuerbeleg'), findsNothing);
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      final belege = (await tester.runAsync(() => db.select(db.steuerbelege).get()))!;
      expect(belege.where((b) => b.beschreibung == 'Rate'), hasLength(1));
      await beendeApp(tester);
    });

    testWidgets('ohne festgehaltenen Monatsstand danach warnt der Dialog nicht davor',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        final weg = await (db.delete(db.vermoegensstaende)
              ..where((v) => v.monat.equalsValue(DateTime.utc(2026, 11, 30))))
            .go();
        expect(weg, 1);
      });
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');

      await _auswahl<bool>(tester, 'Art', zahlungsartSondertilgung);
      await tester.enterText(_feld('Betrag'), '300');
      await tester.pump();
      final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
      expect([for (final b in baender) b.text], [importsatzAendern, _artsatzSondertilgung]);
      expect(find.textContaining('Festgehaltene Monatsstände'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('in einem niedrigen Fenster stehen beide Tabellen in fester Höhe',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      tester.view.physicalSize = const Size(1440, 800);
      await tester.pumpAndSettle();
      await _oeffneAutokredit(tester);

      await _waehle(tester, 'Zahlungen');
      expect(find.text('3 Zahlungen'), findsOneWidget);
      expect(tester.getSize(find.byType(Datentabelle)).height, 420);

      // Zurück beim Tilgungsplan steht wieder die zuletzt fällige Rate da.
      await _waehle(tester, 'Tilgungsplan');
      expect(tester.getSize(find.byType(Datentabelle)).height, 420);
      expect(find.text('15.11.2026'), findsOneWidget);
      expect(find.text('15.04.2024'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('in einem kleineren Fenster bleibt die Zahlungstabelle ganz zu sehen',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      tester.view.physicalSize = const Size(1280, 960);
      await tester.pumpAndSettle();
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');

      // Die Anzahl rechts im Kopf ragt nicht über den Rand des Fensters.
      expect(tester.getRect(find.text('3 Zahlungen')).right, lessThan(1280 - 24));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('eine Zahlung auf einen fehlenden Kredit verlangt einen Kredit',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneKredite(tester);
      final ort = tester.element(find.byType(KrediteScreen));
      final kredite = ProviderScope.containerOf(ort).read(kredituebersichtProvider).requireValue;
      unawaited(showDialog<void>(
        context: ort,
        builder: (_) => KreditzahlungDialog(
          kredite: kredite,
          bisher: ZahlungZeile(
            id: 9999,
            datum: DateTime.utc(2026, 11, 15),
            zahlungsart: zahlungsartKreditrate,
            zuordnung: 'Gibt es nicht',
            betrag: 120,
            notiz: '',
            gezahltVon: gezahltVonGemeinsam,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(
        tester
            .widget<DropdownButtonFormField<KreditMitStand>>(
                find.byType(DropdownButtonFormField<KreditMitStand>))
            .initialValue,
        isNull,
      );
      expect(find.textContaining('Vereinbarte Rate'), findsNothing);
      expect(find.byType(Hinweisband), findsNothing);

      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Kredit wählen'), findsOneWidget);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    for (final (loeschen, fehlt) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      testWidgets(
          'eine beim ${loeschen ? 'Löschen' : 'Speichern'} geöffnete Auswahl hält '
          '„Zahlung bearbeiten“ nicht offen'
          '${fehlt ? ', auch wenn es die Zahlung nicht mehr gibt' : ''}', (tester) async {
        final weiter = Completer<void>();
        late _LangsameZahlungen repository;
        await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
          zahlungenRepositoryProvider.overrideWith(
            (ref) => repository = _LangsameZahlungen(ref.watch(datenbankProvider), weiter),
          ),
        ]);
        await _oeffneAutokredit(tester);
        await _waehle(tester, 'Zahlungen');
        await _bearbeite(tester, '15.11.2026');
        await tester.tap(_imDialog(find.text(loeschen ? 'Löschen' : 'Speichern')));
        await tester.pumpAndSettle();
        if (loeschen) {
          await tester.tap(find.text('Löschen').last);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
        await tester.pumpAndSettle();
        expect(ModalRoute.of(tester.element(find.byType(Dialograhmen)))!.isCurrent, isFalse);

        fehlt ? weiter.completeError(const ZahlungFehlt(1)) : weiter.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(Dialograhmen), findsNothing);
        // Die Zahlungstabelle dahinter steht noch da.
        expect(find.text('15.11.2026'), findsOneWidget);
        expect(
          find.text('Die Zahlung gibt es nicht mehr.'),
          fehlt ? findsOneWidget : findsNothing,
        );
        expect(repository.aufrufe, 1);
        await beendeApp(tester);
      });
    }

    testWidgets('verschwindet die Zahlung, während der Dialog offen ist, schließt er',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      final rate = await _novemberrate(tester, db);
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');

      // An der App vorbei, damit der Dialog davon nichts erfährt.
      await tester.runAsync(
        () => db.customStatement('DELETE FROM zahlungen WHERE id = ${rate.id}'),
      );
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text('Zahlung bearbeiten'), findsNothing);
      expect(find.text('Die Zahlung gibt es nicht mehr.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('verschwindet die Zahlung vor dem Löschen, schließt der Dialog ebenso',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      final rate = await _novemberrate(tester, db);
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');

      // An der App vorbei, damit der Dialog davon nichts erfährt.
      await tester.runAsync(
        () => db.customStatement('DELETE FROM zahlungen WHERE id = ${rate.id}'),
      );
      await tester.tap(_imDialog(find.text('Löschen')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();

      expect(find.text('Zahlung löschen?'), findsNothing);
      expect(find.text('Zahlung bearbeiten'), findsNothing);
      expect(find.text('Die Zahlung gibt es nicht mehr.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('fehlt der gewählte Kredit beim Speichern, bleibt der Dialog offen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      final rate = await _novemberrate(tester, db);
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      await _bearbeite(tester, '15.11.2026');
      await _auswahl<KreditMitStand>(tester, 'Kredit', 'Küchenfinanzierung');

      // An der App vorbei, damit der Dialog davon nichts erfährt.
      await tester.runAsync(
        () => db.customStatement("DELETE FROM kredite WHERE name = 'Küchenfinanzierung'"),
      );
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text('Den Kredit „Küchenfinanzierung“ gibt es nicht mehr.'), findsOneWidget);
      expect(find.text('Zahlung bearbeiten'), findsOneWidget);
      // Wieder bedienbar: Zurück zum Autokredit lässt sich speichern.
      await _auswahl<KreditMitStand>(tester, 'Kredit', 'Autokredit');
      await tester.enterText(_feld('Betrag'), '300');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Zahlung bearbeiten'), findsNothing);
      final gespeichert = (await tester.runAsync(() =>
          (db.select(db.zahlungen)..where((z) => z.id.equals(rate.id))).getSingle()))!;
      expect(gespeichert.zuordnung, 'Autokredit');
      expect(gespeichert.betrag, closeTo(300, 0.001));
      await beendeApp(tester);
    });

    testWidgets('ein anderer Zahler als die festen bleibt wählbar und gespeichert',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await (db.update(db.zahlungen)
              ..where((z) =>
                  z.zuordnung.equals('Autokredit') &
                  z.datum.equalsValue(DateTime.utc(2026, 11, 15))))
            .write(const ZahlungenCompanion(gezahltVon: Value('Oma')));
      });
      final rate = await _novemberrate(tester, db);
      await _oeffneAutokredit(tester);
      await _waehle(tester, 'Zahlungen');
      expect(find.text('Oma'), findsOneWidget);

      await _bearbeite(tester, '15.11.2026');
      expect(_imDialog(find.text('Oma')), findsOneWidget);
      // „Oma“ steht als vierter Eintrag neben den drei festen in der Auswahl.
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Gezahlt von'));
      await tester.pumpAndSettle();
      final eintraege = tester
          .widgetList<DropdownMenuItem<String>>(find.byType(DropdownMenuItem<String>))
          .map((e) => e.value)
          .toSet();
      expect(eintraege, {gezahltVonGemeinsam, gezahltVonPerson1, gezahltVonPerson2, 'Oma'});
      await tester.tap(find.text('Oma').last);
      await tester.pumpAndSettle();

      await tester.enterText(_feld('Notiz'), 'Geschenk');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      final gespeichert = (await tester.runAsync(() =>
          (db.select(db.zahlungen)..where((z) => z.id.equals(rate.id))).getSingle()))!;
      expect(gespeichert.gezahltVon, 'Oma');
      expect(gespeichert.notiz, 'Geschenk');
      await beendeApp(tester);
    });
  });
}
