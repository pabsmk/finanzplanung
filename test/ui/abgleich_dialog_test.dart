import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoabgleiche_repository.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/abgleich_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

/// Abstand vor dem Eurozeichen, wie ihn die Formatierer der App setzen.
const _e = ' €';

const _vierOffen = '4 eingelesene Umsätze bis zu diesem Tag sind noch nicht übernommen – die '
    'Abweichung kann daher kommen.';

/// Öffnet [dialog] über der laufenden App.
Future<void> _oeffne(WidgetTester tester, Widget dialog) async {
  unawaited(showDialog<void>(
    context: tester.element(find.byType(Scaffold).first),
    builder: (_) => dialog,
  ));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, String bezeichnung, String text) async {
  await tester.enterText(_feld(bezeichnung), text);
  await tester.pumpAndSettle();
}

Finder get _speichernKnopf => find.widgetWithText(FilledButton, 'Speichern');

Future<void> _speichern(WidgetTester tester) async {
  await tester.ensureVisible(_speichernKnopf);
  await tester.tap(_speichernKnopf);
  await tester.pumpAndSettle();
}

bool _speichernFrei(WidgetTester tester) =>
    tester.widget<FilledButton>(_speichernKnopf).onPressed != null;

String _wert(WidgetTester tester, String bezeichnung) => tester
    .widget<Kennzahlzeile>(find.widgetWithText(Kennzahlzeile, bezeichnung))
    .wert;

Color _wertFarbe(WidgetTester tester, String bezeichnung) => tester
    .widget<Kennzahlzeile>(find.widgetWithText(Kennzahlzeile, bezeichnung))
    .wertFarbe;

Future<List<KontoabgleichZeile>> _abgleiche(
  WidgetTester tester,
  AppDatenbank db,
  int konto,
) async =>
    (await tester.runAsync(() => (db.select(db.kontoabgleiche)
          ..where((a) => a.kontoId.equals(konto))
          ..orderBy([(a) => OrderingTerm(expression: a.datum)]))
        .get()))!;

/// Hält das Speichern und Löschen an, bis [frei] fertig ist.
class _LangsameAbgleiche extends KontoabgleicheRepository {
  _LangsameAbgleiche(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> speichern({
    required int kontoId,
    required DateTime datum,
    required double kontostand,
    String notiz = '',
    int? bisherId,
  }) async {
    await frei.future;
    await super.speichern(
      kontoId: kontoId,
      datum: datum,
      kontostand: kontostand,
      notiz: notiz,
      bisherId: bisherId,
    );
  }

  @override
  Future<void> loeschen(int id) async {
    await frei.future;
    await super.loeschen(id);
  }
}

double _oben(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

void main() {
  testWidgets('rechnerischer Stand und Abweichung live, Teile in ihrer Reihenfolge',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    expect(find.text('Kontostand abgleichen'), findsOneWidget);
    expect(_feld('20.11.2026'), findsOneWidget);
    expect(_wert(tester, 'Rechnerischer Stand'), '–');
    expect(_wert(tester, 'Abweichung'), '–');

    // Neu: Datum ist der Stichtag, der Stand leer – darüber das Band der Datei,
    // darunter das Warnband zu den offenen Importzeilen.
    final teile = [
      find.textContaining('Gemeint ist der Stand am Ende des gewählten Tags'),
      find.textContaining('Laut Datei'),
      _feld('Datum'),
      find.text('Rechnerischer Stand'),
      find.text('Abweichung'),
      find.text(_vierOffen),
      _feld('Notiz'),
    ];
    for (var i = 1; i < teile.length; i++) {
      expect(_oben(tester, teile[i]), greaterThan(_oben(tester, teile[i - 1])));
    }
    expect(find.text('Konto „Giro Alltag“ · Gemeint ist der Stand am Ende des gewählten Tags, '
        'wie ihn der Kontoauszug zeigt.'), findsOneWidget);
    expect(_feld('Stand laut Bank'), findsOneWidget);
    expect(_feld('Datum'), findsOneWidget);
    expect(_feld('Notiz'), findsOneWidget);

    await _tippe(tester, 'Datum', '31.10.2026');
    await _tippe(tester, 'Stand laut Bank', '2.782,95');
    expect(_wert(tester, 'Rechnerischer Stand'), '2.801,45$_e');
    expect(_wert(tester, 'Abweichung'), 'Laut Bank 18,50$_e weniger als gerechnet');
    expect(_wertFarbe(tester, 'Abweichung'), AppFarben.statusWarnung);

    await _tippe(tester, 'Stand laut Bank', '2.805,45');
    expect(_wert(tester, 'Abweichung'), 'Laut Bank 4,00$_e mehr als gerechnet');

    await _tippe(tester, 'Stand laut Bank', '2.801,45');
    expect(_wert(tester, 'Abweichung'), 'stimmt');
    expect(_wertFarbe(tester, 'Abweichung'), AppFarben.textPrimaer);

    await _tippe(tester, 'Stand laut Bank', '');
    expect(_wert(tester, 'Rechnerischer Stand'), '–');
    expect(_wert(tester, 'Abweichung'), '–');
    expect(await _abgleiche(tester, db, k.giro), hasLength(2));
    await beendeApp(tester);
  });

  testWidgets('ein negativer Bankstand ist erlaubt und legt keine Buchung an', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final buchungen = (await tester.runAsync(() => db.select(db.buchungen).get()))!.length;
    await _oeffne(tester, AbgleichDialog(kontoId: k.visa));
    await _tippe(tester, 'Datum', '31.10.2026');
    await _tippe(tester, 'Stand laut Bank', '-297,15');
    expect(_wert(tester, 'Rechnerischer Stand'), '-297,15$_e');
    expect(_wert(tester, 'Abweichung'), 'stimmt');
    await _speichern(tester);
    expect(find.text('Kontostand abgleichen'), findsNothing);

    final visa = await _abgleiche(tester, db, k.visa);
    expect(visa, hasLength(1));
    expect(visa.single.datum, DateTime.utc(2026, 10, 31));
    expect(visa.single.kontostand, closeTo(-297.15, 0.001));
    expect((await tester.runAsync(() => db.select(db.buchungen).get()))!, hasLength(buchungen));
    await beendeApp(tester);
  });

  for (final loeschen in [false, true]) {
    testWidgets(
        'ein beim ${loeschen ? 'Löschen' : 'Speichern'} geöffneter Kalender hält '
        '${loeschen ? '„Abgleich bearbeiten“' : '„Kontostand abgleichen“'} nicht offen',
        (tester) async {
      final frei = Completer<void>();
      final (db, k) = await starteBeispielhaushalt(tester, ueberschreiben: [
        kontoabgleicheRepositoryProvider
            .overrideWith((ref) => _LangsameAbgleiche(ref.watch(datenbankProvider), frei)),
      ]);
      final konto = loeschen ? k.giro : k.visa;
      final vorher = await _abgleiche(tester, db, konto);
      if (loeschen) {
        await _oeffne(tester, AbgleichDialog(kontoId: konto, bisher: vorher.first));
        await tester.tap(find.text('Löschen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Löschen').last);
        await tester.pumpAndSettle();
      } else {
        await _oeffne(tester, AbgleichDialog(kontoId: konto));
        await _tippe(tester, 'Datum', '31.10.2026');
        await _tippe(tester, 'Stand laut Bank', '-297,15');
        await _speichern(tester);
      }
      await tester.tap(find.byTooltip('Kalender öffnen'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);

      frei.complete();
      await tester.pumpAndSettle();
      // Offen legte „Speichern“ mit einem anderen Tag einen zweiten Abgleich an.
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(find.byType(AbgleichDialog), findsNothing);
      expect(find.byType(Scaffold), findsWidgets);
      expect(
        [for (final a in await _abgleiche(tester, db, konto)) a.datum],
        loeschen ? [for (final a in vorher.skip(1)) a.datum] : [DateTime.utc(2026, 10, 31)],
      );
      await beendeApp(tester);
    });
  }

  testWidgets('Grenzen des Datums', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    await _tippe(tester, 'Stand laut Bank', '2.350,00');

    await _tippe(tester, 'Datum', '31.12.2025');
    expect(find.text('Der Anfangsstand gilt schon als Stand am 31.12.2025.'), findsOneWidget);
    expect(_speichernFrei(tester), isFalse);
    expect(_wert(tester, 'Rechnerischer Stand'), '–');
    expect(_wert(tester, 'Abweichung'), '–');

    await _tippe(tester, 'Datum', '21.11.2026');
    expect(find.text('Der Anfangsstand gilt schon als Stand am 31.12.2025.'), findsNothing);
    await _speichern(tester);
    expect(find.text('Spätestens heute, 20.11.2026.'), findsOneWidget);

    await _tippe(tester, 'Datum', '30.12.2025');
    expect(_speichernFrei(tester), isTrue);
    await _speichern(tester);
    expect(find.text('Frühestens der 01.01.2026 – davor rechnet das Konto keinen Stand.'),
        findsOneWidget);
    expect(find.text('Kontostand abgleichen'), findsOneWidget);

    // Das Anfangsdatum selbst ist erlaubt.
    await _tippe(tester, 'Datum', '01.01.2026');
    await _speichern(tester);
    expect(find.text('Kontostand abgleichen'), findsNothing);
    expect([for (final a in await _abgleiche(tester, db, k.giro)) a.datum],
        contains(DateTime.utc(2026)));
    await beendeApp(tester);
  });

  testWidgets('Warnband zu eingelesenen Umsätzen bis zum gewählten Tag', (tester) async {
    final (_, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    await _tippe(tester, 'Datum', '19.11.2026');
    expect(find.text(_vierOffen), findsOneWidget);
    await _tippe(tester, 'Datum', '16.11.2026');
    expect(
      find.text('1 eingelesener Umsatz bis zu diesem Tag ist noch nicht übernommen – die '
          'Abweichung kann daher kommen.'),
      findsOneWidget,
    );
    await _tippe(tester, 'Datum', '15.11.2026');
    expect(find.textContaining('noch nicht übernommen'), findsNothing);
    await _tippe(tester, 'Datum', '19.11.');
    expect(find.text(_vierOffen), findsOneWidget);
    await _tippe(tester, 'Datum', 'neunzehnter');
    expect(find.textContaining('noch nicht übernommen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Band „Laut Datei“: spätester Stand bis zum Tag, „Übernehmen“ trägt ihn ein',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    expect(find.text('Laut Datei „giro_2026-11.csv“: 3.429,31$_e am 19.11.2026.'),
        findsOneWidget);

    await _tippe(tester, 'Datum', '18.11.2026');
    expect(find.text('Laut Datei „giro_2026-10-11.csv“: 3.499,30$_e am 15.11.2026.'),
        findsOneWidget);
    // Ohne lesbares Datum gilt der Stichtag.
    await _tippe(tester, 'Datum', '');
    expect(find.textContaining('„giro_2026-11.csv“'), findsOneWidget);
    await _tippe(tester, 'Datum', '14.11.2026');
    expect(find.textContaining('Laut Datei'), findsNothing);

    await _tippe(tester, 'Datum', '18.11.2026');
    await tester.tap(find.widgetWithText(TextButton, 'Übernehmen'));
    await tester.pumpAndSettle();
    expect(_feld('15.11.2026'), findsOneWidget);
    expect(_feld('3.499,30'), findsOneWidget);
    expect(_wert(tester, 'Abweichung'), 'stimmt');
    expect(find.text('Kontostand abgleichen'), findsOneWidget);
    expect(await _abgleiche(tester, db, k.giro), hasLength(2));
    await beendeApp(tester);
  });

  testWidgets('ohne Einlesevorgänge kein Band „Laut Datei“; ein Lauf ohne Bankstand zählt nicht',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester, mitEinlesevorgaengen: false);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    await _tippe(tester, 'Datum', '19.11.2026');
    expect(find.textContaining('Laut Datei'), findsNothing);
    // Die offenen Importzeilen sind trotzdem da.
    expect(find.text(_vierOffen), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    // Beide Läufe in einem Schreibvorgang: Eine zweite Schreibanfrage im selben
    // runAsync wartete auf die neue Abfrage der Einlesevorgänge, die erst mit
    // dem nächsten pump weiterläuft.
    await tester.runAsync(() => db.batch((b) => b.insertAll(db.importlaeufe, [
          for (final (bankstand, bankstandAm) in [
            (null, DateTime.utc(2026, 11, 19)),
            (3429.31, null),
          ])
            ImportlaeufeCompanion.insert(
              kontoId: k.giro,
              dateiname: const Value('ohne_stand.csv'),
              eingelesenAm: DateTime.utc(2026, 11, 20),
              von: DateTime.utc(2026, 11, 1),
              bis: DateTime.utc(2026, 11, 19),
              bankstand: Value(bankstand),
              bankstandAm: Value(bankstandAm),
            ),
        ])));
    await tester.pumpAndSettle();
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    expect(find.textContaining('Laut Datei'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('„Abgleich ersetzen?“ vor dem Speichern auf einen belegten Tag', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    await _tippe(tester, 'Datum', '31.10.2026');
    await _tippe(tester, 'Stand laut Bank', '2.801,45');
    await _speichern(tester);
    expect(find.text('Abgleich ersetzen?'), findsOneWidget);
    expect(
      find.text('Am 31.10.2026 gibt es schon einen Abgleich (2.782,95$_e). Er wird durch den '
          'neuen ersetzt.'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Abbrechen').last);
    await tester.pumpAndSettle();
    expect(find.text('Abgleich ersetzen?'), findsNothing);
    expect(find.text('Kontostand abgleichen'), findsOneWidget);
    expect([for (final a in await _abgleiche(tester, db, k.giro)) a.kontostand],
        [closeTo(2918.30, 0.001), closeTo(2782.95, 0.001)]);

    await _speichern(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Ersetzen'));
    await tester.pumpAndSettle();
    expect(find.text('Kontostand abgleichen'), findsNothing);
    final giro = await _abgleiche(tester, db, k.giro);
    expect([for (final a in giro) a.datum],
        [DateTime.utc(2026, 8, 31), DateTime.utc(2026, 10, 31)]);
    expect(giro.last.kontostand, closeTo(2801.45, 0.001));
    await beendeApp(tester);
  });

  testWidgets('ein Abgleich auf den Tag eines anderen geändert ersetzt diesen',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final august = (await _abgleiche(tester, db, k.giro)).first;
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro, bisher: august));
    await _tippe(tester, 'Datum', '31.10.2026');
    await _speichern(tester);
    expect(find.textContaining('Am 31.10.2026 gibt es schon einen Abgleich'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Ersetzen'));
    await tester.pumpAndSettle();
    final giro = await _abgleiche(tester, db, k.giro);
    expect(giro, hasLength(1));
    expect(giro.single.id, august.id);
    expect(giro.single.datum, DateTime.utc(2026, 10, 31));
    expect(giro.single.kontostand, closeTo(2918.30, 0.001));
    await beendeApp(tester);
  });

  testWidgets('ohne Anfangsstand gesperrt; „Konto bearbeiten …“ öffnet den Kontodialog',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((z) => z.id.equals(k.visa))).write(
        const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    await tester.pumpAndSettle();
    await _oeffne(tester, AbgleichDialog(kontoId: k.visa));
    expect(find.text('Kontostand abgleichen'), findsOneWidget);
    expect(find.text('Konto „Visa Beispielbank“'), findsOneWidget);
    expect(find.text('Trag zuerst einen Anfangsstand ein.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.widgetWithText(TextButton, 'Abbrechen'), findsOneWidget);
    // Einen neuen Abgleich gibt es noch nicht – also nichts zu löschen.
    expect(find.text('Löschen'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Konto bearbeiten …'));
    await tester.pumpAndSettle();
    expect(find.text('Kontostand abgleichen'), findsNothing);
    expect(find.text('Konto bearbeiten'), findsOneWidget);
    expect(_feld('Visa Beispielbank'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein gespeicherter Abgleich lässt sich auch ohne Anfangsstand löschen',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await tester.runAsync(() => (db.update(db.konten)..where((z) => z.id.equals(k.giro))).write(
        const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    await tester.pumpAndSettle();
    final august = (await _abgleiche(tester, db, k.giro)).first;
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro, bisher: august));
    expect(find.text('Abgleich bearbeiten'), findsOneWidget);
    expect(find.text('Trag zuerst einen Anfangsstand ein.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Konto bearbeiten …'), findsOneWidget);

    // Scheitert das Löschen, bleibt der Dialog offen und nennt den Fehler.
    await tester.runAsync(() => db.customStatement('CREATE TRIGGER sperre BEFORE DELETE ON '
        "kontoabgleiche BEGIN SELECT RAISE(ABORT, 'database is locked'); END"));
    await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Abgleich löschen?'), findsOneWidget);
    expect(find.text('Der Abgleich vom 31.08.2026 (laut Bank 2.918,30$_e) wird gelöscht.'),
        findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Löschen').last);
    await tester.pumpAndSettle();
    final fehler = find.textContaining('Der Abgleich konnte nicht gelöscht werden. (');
    expect(fehler, findsOneWidget);
    expect(tester.widget<Text>(fehler).data, contains('database is locked'));
    expect(find.text('Abgleich bearbeiten'), findsOneWidget);
    expect(await _abgleiche(tester, db, k.giro), hasLength(2));

    await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
    await tester.tap(find.widgetWithText(TextButton, 'Löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Löschen').last);
    await tester.pumpAndSettle();
    expect(find.text('Abgleich bearbeiten'), findsNothing);
    expect([for (final a in await _abgleiche(tester, db, k.giro)) a.datum],
        [DateTime.utc(2026, 10, 31)]);
    await beendeApp(tester);
  });

  testWidgets('ein geschlossenes Konto lässt sich abgleichen', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.karteAlt));
    await _tippe(tester, 'Datum', '31.03.2026');
    await _tippe(tester, 'Stand laut Bank', '-12,90');
    expect(_wert(tester, 'Abweichung'), 'stimmt');
    await _speichern(tester);
    expect(find.text('Kontostand abgleichen'), findsNothing);
    final karte = await _abgleiche(tester, db, k.karteAlt);
    expect(karte.single.kontostand, closeTo(-12.90, 0.001));
    await beendeApp(tester);
  });

  testWidgets('„Speichern“ ist gesperrt, solange die Kontostände neu laden', (tester) async {
    final (_, k) = await starteBeispielhaushalt(
      tester,
      ueberschreiben: [kontostaendeLadenProvider.overrideWithValue(true)],
    );
    await _oeffne(tester, AbgleichDialog(kontoId: k.karteAlt));
    await _tippe(tester, 'Datum', '31.03.2026');
    await _tippe(tester, 'Stand laut Bank', '-12,90');
    expect(_speichernFrei(tester), isFalse);
    await beendeApp(tester);
  });

  testWidgets('„Abgleich löschen?“ fragt nach und löscht erst dann', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final august = (await _abgleiche(tester, db, k.giro)).first;
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro, bisher: august));
    expect(find.text('Abgleich bearbeiten'), findsOneWidget);
    expect(_feld('31.08.2026'), findsOneWidget);
    expect(_feld('2.918,30'), findsOneWidget);
    expect(_wert(tester, 'Abweichung'), 'stimmt');

    final loeschen = find.widgetWithText(TextButton, 'Löschen');
    await tester.tap(loeschen);
    await tester.pumpAndSettle();
    expect(find.text('Abgleich löschen?'), findsOneWidget);
    expect(find.text('Der Abgleich vom 31.08.2026 (laut Bank 2.918,30$_e) wird gelöscht.'),
        findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Abbrechen').last);
    await tester.pumpAndSettle();
    expect(find.text('Abgleich bearbeiten'), findsOneWidget);
    expect(await _abgleiche(tester, db, k.giro), hasLength(2));

    await tester.tap(loeschen);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Löschen').last);
    await tester.pumpAndSettle();
    expect(find.text('Abgleich bearbeiten'), findsNothing);
    final giro = await _abgleiche(tester, db, k.giro);
    expect([for (final a in giro) a.datum], [DateTime.utc(2026, 10, 31)]);
    await beendeApp(tester);
  });

  testWidgets('erscheinen beide Bänder zugleich, bleibt das Datumsfeld beim Tippen',
      (tester) async {
    final (_, k) = await starteBeispielhaushalt(tester);
    await _oeffne(tester, AbgleichDialog(kontoId: k.giro));
    final eingabe = find.descendant(of: _feld('Datum'), matching: find.byType(EditableText));

    // Am 14.11. gibt es weder einen Stand laut Datei noch offene Umsätze.
    await _tippe(tester, 'Datum', '14.11.2026');
    expect(find.textContaining('Laut Datei'), findsNothing);
    expect(find.text(_vierOffen), findsNothing);
    final vorher = tester.state<EditableTextState>(eingabe);
    expect(vorher.widget.focusNode.hasFocus, isTrue);

    // Am 19.11. kommen beide Bänder im selben Bild dazu.
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '19.11.2026',
      selection: TextSelection.collapsed(offset: 10),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Laut Datei'), findsOneWidget);
    expect(find.text(_vierOffen), findsOneWidget);
    final nachher = tester.state<EditableTextState>(eingabe);
    expect(identical(nachher, vorher), isTrue);
    expect(nachher.widget.focusNode.hasFocus, isTrue);
    await beendeApp(tester);
  });
}
