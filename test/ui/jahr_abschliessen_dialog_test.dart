// Dialoge des Jahresabschlusses: „Jahr abschließen“, „Jahr bearbeiten“, „Aus
// dem Ist neu berechnen“ und die Rücknahme.
import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart' show Abrechnungsart;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_dialoge.dart';
import 'package:finanzplanung/ui/jahresplan/abrechnung_dialog.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bescheid_daten.dart';
import 'stand_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);
Finder _imDialog(Finder finder) =>
    find.descendant(of: find.byType(JahrAbschliessenDialog), matching: finder);

String _text(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung).first).controller!.text;

bool _gesperrt(WidgetTester tester, String bezeichnung) =>
    !tester.widget<TextFormField>(_feld(bezeichnung).first).enabled;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _eintragen(WidgetTester tester, String bezeichnung, String text) async {
  await tester.ensureVisible(_feld(bezeichnung).first);
  await tester.enterText(_feld(bezeichnung).first, text);
  await tester.pumpAndSettle();
}

/// Wählt im Auswahlfeld, das [bisher] zeigt, den Eintrag [neu].
Future<void> _waehle(WidgetTester tester, String bisher, String neu) async {
  await _tippe(tester, find.text(bisher).first);
  await _tippe(tester, find.text(neu).last);
}

/// Öffnet den Abschlussdialog über den Knopf des Bildschirms.
Future<void> _oeffneAbschluss(WidgetTester tester) async {
  await _tippe(tester, find.text('Jahresabschluss'));
  await _tippe(tester, find.widgetWithText(FilledButton, 'Jahr abschließen'));
  expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
}

Finder get _abschliessen => find.descendant(
      of: find.byType(Dialog),
      matching: find.widgetWithText(FilledButton, 'Jahr abschließen'),
    );

/// Prüft, dass [ziel] ganz im sichtbaren Teil des Dialogs steht.
void _erwarteImBild(WidgetTester tester, Finder ziel) {
  final sichtbar = _sichtbar(tester);
  final stelle = tester.getRect(ziel);
  expect(stelle.top, greaterThanOrEqualTo(sichtbar.top));
  expect(stelle.bottom, lessThanOrEqualTo(sichtbar.bottom));
}

/// Der Ausschnitt, in dem der Inhalt des Dialogs rollt.
Rect _sichtbar(WidgetTester tester) => tester.getRect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView)).first,
    );

Future<JahrZeile?> _zeile(WidgetTester tester, AppDatenbank db, int jahr) async =>
    tester.runAsync<JahrZeile?>(
      () => (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull(),
    );

Future<String> _einstellung(WidgetTester tester, AppDatenbank db, Einstellung e) async =>
    (await tester.runAsync(() => db.einstellung(e)))!;

/// Eine Seite mit einem `Consumer`, der [bauen] aufruft – so öffnen die Tests
/// die Dialoge direkt, wie es das Jahresblatt tut.
Future<void> _testseite(
  WidgetTester tester,
  Widget Function(BuildContext context, WidgetRef ref) bauen,
) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  navigator.push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(body: Consumer(builder: (context, ref, _) => bauen(context, ref))),
  ));
  await tester.pumpAndSettle();
}

/// Ein Knopf der Testseite, der [dialog] öffnet.
Widget _oeffner(BuildContext context, Widget dialog) => Center(
      child: TextButton(
        onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
        child: const Text('Öffnen'),
      ),
    );

Future<void> _buchung(AppDatenbank db, DateTime datum, String typ, double betrag) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: typ,
          kategorie: typ == 'Einnahme' ? 'Gehalt' : 'Lebensmittel',
          typ: typ,
          betrag: betrag,
        ));

/// Buchungen Januar bis September, Oktober bis Dezember nur Kreditraten.
Future<void> _neunMonateBuchungen(AppDatenbank db, {int jahr = 2026}) async {
  for (var m = 1; m <= 9; m++) {
    await _buchung(db, DateTime.utc(jahr, m, 5), 'Einnahme', 4100);
    await _buchung(db, DateTime.utc(jahr, m, 6), 'Ausgabe', 3200);
  }
  for (var m = 10; m <= 12; m++) {
    await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(jahr, m, 1),
          zahlungsart: 'Kreditrate',
          zuordnung: 'Auto',
          betrag: 800,
        ));
  }
}

Future<void> _standZumJahresende(AppDatenbank db) => VermoegenRepository(db).speichereStand(
      monat: DateTime.utc(2026, 12, 31),
      vermoegen: 71900,
      schulden: 11320.15,
      liquide: 18900,
      kontostand: 2480.30,
      sparziele: 6550,
    );

Future<void> _nurPlanjahr(AppDatenbank db) => db.setzeEinstellung(Einstellung.planjahr, '2026');

DateTime _uhr14022027() => DateTime(2027, 2, 14, 10);

/// Ein Repository, dessen Neuberechnung und Rücknahme an der Datenbank scheitern.
/// Der Dialog rechnet mit der Summe der Konten neu – also scheitert diese
/// Methode, sonst prüfte der Fehlerfall nichts.
class _ScheiterndesRepository extends JahresabschlussRepository {
  _ScheiterndesRepository(super.db);

  @override
  Future<void> ausIstNeuBerechnenMitKonten(
    int jahr, {
    required Istjahr ist,
    VermoegensstandZeile? stand,
    required Kontostandvorbelegung? kontostand,
  }) =>
      Future.error(Exception('Datei gesperrt'));

  @override
  Future<Abschlussvorher> abschlussZuruecknehmen({required Steuererwartung steuerErwartung}) =>
      Future.error(Exception('Datei gesperrt'));
}

/// Schreibt wie das echte Repository und wartet dann, bis [frei] fertig ist.
class _LangsamesRepository extends JahresabschlussRepository {
  _LangsamesRepository(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> speichereJahr(
    JahreCompanion daten, {
    int? bisherigesJahr,
    required Steuererwartung steuerErwartung,
  }) async {
    await super.speichereJahr(
      daten,
      bisherigesJahr: bisherigesJahr,
      steuerErwartung: steuerErwartung,
    );
    await frei.future;
  }

  @override
  Future<void> loescheJahr(int jahr) async {
    await super.loescheJahr(jahr);
    await frei.future;
  }

  @override
  Future<void> ausIstNeuBerechnenMitKonten(
    int jahr, {
    required Istjahr ist,
    VermoegensstandZeile? stand,
    required Kontostandvorbelegung? kontostand,
  }) async {
    // Auch „das Jahr fehlt“ meldet sich erst nach dem Warten.
    try {
      await super.ausIstNeuBerechnenMitKonten(jahr, ist: ist, stand: stand, kontostand: kontostand);
    } finally {
      await frei.future;
    }
  }
}

final _scheitert = jahresabschlussRepositoryProvider
    .overrideWith((ref) => _ScheiterndesRepository(ref.watch(datenbankProvider)));

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

DateTime _uhr08012028() => DateTime(2028, 1, 8, 10);

/// Das Konto aus der Umstellung als „Giro“ mit [stand] als Anfangsstand am [am].
Future<int> _giro(AppDatenbank db, double stand, DateTime am) async {
  final id = (await (db.select(db.konten)..where((k) => k.bestand.equals(true))).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(id))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: Value(stand),
    anfangsstandAm: Value(am),
  ));
  return id;
}

/// Ein weiteres Konto, hinten angehängt wie in der Kontenliste; ohne [stand]
/// ohne Anfangsstand.
Future<int> _konto(AppDatenbank db, String name, String art, double? stand, {DateTime? am}) async {
  final bisher = await db.select(db.konten).get();
  return db.into(db.konten).insert(KontenCompanion.insert(
        name: name,
        art: art,
        anfangsstand: Value(stand),
        anfangsstandAm: Value(stand == null ? null : am),
        position: Value(bisher.length + 1),
      ));
}

Future<void> _abgleich(AppDatenbank db, int konto, DateTime datum, double stand) =>
    db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
          kontoId: konto,
          datum: datum,
          kontostand: stand,
        ));

/// Das Jahr 2027 des Beispiels vor dem Abschluss: Giro 2.000, Haushaltskonto
/// 500, Visa −300 und Tagesgeld 10.000 ab 01.01.2027 – zusammen 12.200, so
/// auch der Anfangssaldo. Der Plan: Gehalt 4.000, Ausgaben 2.400 und die
/// Sparrate 300 aufs Tagesgeld, also laut Plan am 31.12.2027 12.200 + 12 ×
/// 1.600 = 31.400. Die Visa hat im Dezember 70 ausgegeben (rechnerisch −370).
/// Zum 31.12.2027 laut Bank: Giro 17.250, Haushaltskonto 600, Tagesgeld
/// 13.600 und – mit [visaAbgleich] – Visa −350. Im Stand zum 31.12. stehen
/// 18.000 auf den Girokonten.
Future<void> _jahr2027(AppDatenbank db, {bool visaAbgleich = true}) async {
  await db.setzeEinstellung(Einstellung.planjahr, '2027');
  await db.setzeEinstellung(Einstellung.anfangssaldo, '12200');
  final am = _tag(2027, 1, 1);
  final giro = await _giro(db, 2000, am);
  final haushalt = await _konto(db, 'Haushaltskonto', kontoartGemeinschaftskonto, 500, am: am);
  final visa = await _konto(db, 'Visa', kontoartKreditkarte, -300, am: am);
  final tagesgeld = await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, am: am);
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 4000,
        intervall: 'monatlich',
      ));
  for (final (name, betrag, ziel) in [
    ('Miete', 1200.0, null),
    ('Lebensmittel', 700.0, null),
    ('Sonstiges', 500.0, null),
    ('Sparrate', 300.0, tagesgeld),
  ]) {
    await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: name,
          kategorie: name == 'Sparrate' ? 'Sparen & Vorsorge' : 'Sonstiges',
          art: 'Fix',
          betrag: betrag,
          intervall: 'monatlich',
          zielkontoId: Value(ziel),
        ));
  }
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: _tag(2027, 12, 10),
        beschreibung: 'Karte',
        kategorie: 'Sonstiges',
        typ: 'Ausgabe',
        betrag: 70,
        kontoId: Value(visa),
      ));
  final ende = _tag(2027, 12, 31);
  await _abgleich(db, giro, ende, 17250);
  await _abgleich(db, haushalt, ende, 600);
  await _abgleich(db, tagesgeld, ende, 13600);
  if (visaAbgleich) await _abgleich(db, visa, ende, -350);
  await VermoegenRepository(db).speichereStand(
    monat: ende,
    vermoegen: 90000,
    schulden: 0,
    kontostand: 18000,
  );
}

String _wertLautPlan(WidgetTester tester) => tester
    .widgetList<Kennzahlzeile>(_imDialog(find.byType(Kennzahlzeile)))
    .singleWhere((z) => z.bezeichnung == 'Laut Plan')
    .wert;

String _abweichung(WidgetTester tester) =>
    tester.widget<TextFormField>(_feld('Abweichung')).initialValue!;

double _oben(WidgetTester tester, Finder finder) => tester.getTopLeft(finder.first).dy;

void main() {
  group('Jahr abschließen', () {
    testWidgets('mit geprüftem Stand: seine Werte, „Laut Auszug“ und ein folgender Anfangssaldo',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await _standZumJahresende(db);
        },
      );
      final saldoVorher = await _einstellung(tester, db, Einstellung.anfangssaldo);
      await _oeffneAbschluss(tester);

      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      expect(find.text('Aus dem festgehaltenen Stand zum 31.12.2026.'), findsOneWidget);
      final zeilen = {
        for (final z in tester.widgetList<Kennzahlzeile>(_imDialog(find.byType(Kennzahlzeile))))
          z.bezeichnung: z.wert,
      };
      expect(zeilen['Gesamtvermögen'], euro(71900));
      expect(zeilen['Davon liquide'], euro(18900));
      expect(zeilen['Schulden'], euro(11320.15));
      expect(zeilen['Sparziele angespart'], euro(6550));
      final plan = zahlAusText(zeilen['Laut Plan']!)!;

      expect(_text(tester, 'Laut Auszug'), '2.480,30');
      expect(find.text('Aus dem Stand zum 31.12. – Summe deiner Girokonten'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_feld('Abweichung')).initialValue,
        euroMitVorzeichen(2480.30 - plan),
      );
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '2.480,30');
      expect(find.text('Vorbelegt mit dem Kontostand laut Auszug'), findsOneWidget);

      // Der Anfangssaldo folgt dem Auszug, bis er selbst geändert wird.
      await _eintragen(tester, 'Laut Auszug', '2.500');
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '2.500,00');
      expect(
        tester.widget<TextFormField>(_feld('Abweichung')).initialValue,
        euroMitVorzeichen(2500 - plan),
      );
      await _eintragen(tester, 'Anfangssaldo Girokonto 2027', '3.000');
      await _eintragen(tester, 'Laut Auszug', '2.600');
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '3.000');

      await _tippe(tester, _abschliessen);
      expect(find.byType(JahrAbschliessenDialog), findsNothing);

      final z = (await _zeile(tester, db, 2026))!;
      expect((z.kontostandIst, z.gesamtvermoegen, z.schulden), (2600.0, 71900.0, 11320.15));
      expect((z.liquide, z.sparzieleAngespart), (18900.0, 6550.0));
      expect(z.standZum, DateTime.utc(2026, 12, 31));
      expect(datumText(z.abgeschlossenAm!), '14.02.2027');
      expect((z.quelle, z.istMaske, z.werteVonHand), ('plan', 0, false));
      expect((z.istEinnahmen, z.istAusgaben, z.istMonate), (null, null, 0));
      expect((z.steuerVorlaeufig, z.nebenkostenVorlaeufig), (true, false));
      expect(z.kontostandPlan, closeTo(plan, 0.005));
      // Der Anfangssaldo des abgeschlossenen Jahres ist der bisher eingetragene.
      expect(z.anfangssaldo, double.tryParse(saldoVorher));
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '3000.0');
      expect(await _einstellung(tester, db, Einstellung.abschlussVorher), isNot(''));
      await beendeApp(tester);
    });

    testWidgets('automatischer Stand: „Stand prüfen“ und danach seine neuen Werte',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 1, 5, 10),
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await VermoegenRepository(db).halteJahresendstandFest(
            jahr: 2026,
            vermoegen: 71640,
            schulden: 11320.15,
            liquide: 18640,
            kontostand: 2395.10,
            sparziele: 6550,
            am: DateTime.utc(2027, 1, 2),
          );
        },
      );
      await _oeffneAbschluss(tester);

      expect(
        find.text('Den Stand zum 31.12.2026 hat die App am 02.01.2027 selbst festgehalten. '
            'Prüfe ihn gegen deine Auszüge, bevor du abschließt.'),
        findsOneWidget,
      );
      expect(find.text('Von der App am 02.01.2027 festgehalten – noch nicht geprüft.'),
          findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '2.395,10');

      await _tippe(tester, find.widgetWithText(TextButton, 'Stand prüfen'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      await _eintragen(tester, 'Kontostand Girokonto', '2.500');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));

      expect(find.text('Stand bearbeiten'), findsNothing);
      expect(find.textContaining('selbst festgehalten. Prüfe ihn'), findsNothing);
      expect(find.text('Aus dem festgehaltenen Stand zum 31.12.2026.'), findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '2.500,00');
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '2.500,00');
      await beendeApp(tester);
    });

    testWidgets('kein Stand: die Warnung öffnet „Stand festhalten“ zum 31.12.', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          // Den Stand der App hat jemand gelöscht.
          await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
        },
      );
      await _oeffneAbschluss(tester);

      expect(
        find.text('Für den 31.12.2026 ist kein Stand festgehalten – Vermögen, liquide Mittel '
            'und Sparziele wären die von heute.'),
        findsOneWidget,
      );
      expect(
        find.text('Kein Stand zum 31.12. – Vermögen, liquide Mittel und Sparziele von heute '
            '(14.02.2027), Schulden zum 31.12.2026 gerechnet.'),
        findsOneWidget,
      );
      expect(_text(tester, 'Laut Auszug'), '');
      expect(find.text('Trag den Kontostand laut Auszug vom 31.12. ein'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Abweichung')).initialValue, '–');
      expect(find.text('Vorbelegt mit dem Kontostand laut Plan'), findsOneWidget);

      await _tippe(tester, find.widgetWithText(TextButton, 'Stand zum 31.12. festhalten'));
      expect(find.text('Stand festhalten'), findsOneWidget);
      expect(_text(tester, 'Monatsende'), '31.12.2026');
      await _tippe(tester, find.text('Abbrechen').last);
      expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine zu große Zahl meldet ihr Feld; Saldo, Abweichung und Anfangssaldo zählen '
        'sie nicht', (tester) async {
      final db = await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      await _oeffneAbschluss(tester);
      const saldo = 'Anfangssaldo Girokonto 2027';
      for (final zahl in ['1${'0' * 15}', '-1${'0' * 15}', '9' * 307, '9' * 320]) {
        await _eintragen(tester, 'Laut Auszug', zahl);
        expect(tester.takeException(), isNull);
        expect(_abweichung(tester), '–');
        expect(_text(tester, saldo), '0,00');
        expect(_abschliessen, findsOneWidget);
      }
      // Jedes Feld für sich: Dieselbe Zahl in beiden höbe sich auf.
      for (final feld in ['Einnahmen', 'Ausgaben']) {
        for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
          await _eintragen(tester, feld, zahl);
          expect(tester.takeException(), isNull);
          expect(find.textContaining('Saldo: ${euro(0)}'), findsOneWidget, reason: feld);
        }
        await _eintragen(tester, feld, '0');
      }
      const felder = ['Einnahmen', 'Ausgaben', 'Laut Auszug', 'Steuer: Erstattung (+)', saldo];
      for (final feld in felder) {
        await _eintragen(tester, feld, '9' * 307);
      }
      expect(find.textContaining('Saldo: ${euro(0)}'), findsOneWidget);
      await _tippe(tester, _abschliessen);
      for (final feld in felder) {
        expect(
          find.descendant(of: _feld(feld).first, matching: find.text('Die Zahl ist zu groß')),
          findsOneWidget,
          reason: feld,
        );
      }
      expect(await _zeile(tester, db, 2026), isNull);

      await _eintragen(tester, 'Laut Auszug', '-999.999.999.999.999');
      expect(_abweichung(tester), euro(-999999999999999));
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('der Saldo zählt Einnahmen und Ausgaben mit Minus nicht', (tester) async {
      final db = await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Einnahmen', '20');
      await _eintragen(tester, 'Ausgaben', '-5');
      expect(find.textContaining('Saldo: ${euro(20)}'), findsOneWidget);
      await _eintragen(tester, 'Ausgaben', '5');
      expect(find.textContaining('Saldo: ${euro(15)}'), findsOneWidget);
      await _eintragen(tester, 'Einnahmen', '-20');
      expect(find.textContaining('Saldo: ${euro(-5)}'), findsOneWidget);
      // Ein überzogenes Konto ist erlaubt und zählt.
      await _eintragen(tester, 'Laut Auszug', '-20');
      expect(_abweichung(tester), euro(-20));
      await _tippe(tester, _abschliessen);
      expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
      expect(await _zeile(tester, db, 2026), isNull);
      await beendeApp(tester);
    });

    // Über die Eingabe entsteht so ein Betrag nicht mehr; in älteren Daten kann er stehen.
    testWidgets('ein unendlicher einmaliger Posten im Plan: Die Abweichung ist „–“, der Dialog '
        'zeichnet weiter', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
                name: 'Strom',
                faelligAm: Value(DateTime.utc(2026, 9, 15)),
                betrag: double.infinity,
              ));
        },
      );
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Laut Auszug', '100');
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(_abweichung(tester), '–');
      await beendeApp(tester);
    });

    testWidgets('leere Datenbank: nur „Plan“, kein Band, keine Nebenkosten, Fehler und Esc',
        (tester) async {
      final db = await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      await _oeffneAbschluss(tester);

      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      expect(_chip('Plan'), findsOneWidget);
      expect(_chip('Ist'), findsNothing);
      expect(_chip('Ist + Plan'), findsNothing);
      expect(find.text('12 Monate ohne Ist-Daten'), findsOneWidget);
      expect(
        find.text('Einnahmen und Ausgaben laut Plan, einmalige Posten eingerechnet. Vorgeschlagen: '
            'Plan – noch kein Monat hat Ist-Daten.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Januar 2026: keine Ist-Daten'), findsOneWidget);
      expect(find.text('Keine Nebenkostenabrechnung erfasst'), findsOneWidget);
      expect(_gesperrt(tester, 'Nebenkosten: Guthaben (+)'), isTrue);
      expect(find.text('keine Abrechnung'), findsOneWidget);

      // „laut Bescheid“ verlangt einen Betrag.
      await _waehle(tester, 'vorläufig', 'laut Bescheid');
      await _tippe(tester, _abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      // „keine Erklärung“ leert und sperrt das Feld.
      await _eintragen(tester, 'Steuer: Erstattung (+)', '12');
      await _waehle(tester, 'laut Bescheid', 'keine Erklärung');
      expect((_text(tester, 'Steuer: Erstattung (+)'), _gesperrt(tester, 'Steuer: Erstattung (+)')),
          ('', true));

      // Enter schließt nicht ab, Esc schließt ohne Änderung.
      await tester.enterText(_feld('Notiz'), 'Test');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      expect(await _zeile(tester, db, 2026), isNull);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
      await beendeApp(tester);
    });

    for (final auchZurueck in [true, false]) {
      testWidgets(
          'scheitert der Wechsel des Planjahrs, sagt die Fehlerzeile, was geändert ist'
          '${auchZurueck ? '' : ' – auch das Zurückstellen scheitert'}', (tester) async {
        final db = await starteApp(
          tester,
          uhr: _uhr14022027,
          vorbereiten: _nurPlanjahr,
          ueberschreiben: [
            jahresabschlussRepositoryProvider.overrideWith((ref) {
              final db = ref.watch(datenbankProvider);
              // Nach der Archivkopie sperrt die Datenbank das Planjahr – und
              // auf Wunsch auch das Zurückstellen der Zeile.
              return JahresabschlussRepository(db, archivkopie: (_) async {
                await db.customStatement('CREATE TRIGGER IF NOT EXISTS sperre BEFORE UPDATE ON '
                    "einstellungen WHEN NEW.schluessel = 'planjahr' "
                    "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
                if (!auchZurueck) {
                  await db.customStatement('CREATE TRIGGER IF NOT EXISTS halt BEFORE DELETE ON '
                      "jahre BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
                }
                return null;
              });
            }),
          ],
        );
        await _oeffneAbschluss(tester);
        await _tippe(tester, _abschliessen);

        expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
        expect(find.textContaining('Die Archivkopie konnte nicht angelegt werden'), findsNothing);
        expect(
          find.textContaining('es wurde nichts geändert'),
          auchZurueck ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining(auchZurueck
              ? 'Der Jahreswechsel konnte nicht gespeichert werden – es wurde nichts geändert. ('
              : 'Der Abschluss ist nur zum Teil gespeichert: Die Zeile 2026 steht schon in der '
                  'Mehrjahresübersicht, das Planjahr ist noch 2026. Schließ das Jahr noch einmal '
                  'ab. ('),
          findsOneWidget,
        );
        expect(await _zeile(tester, db, 2026), auchZurueck ? isNull : isNotNull);
        expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
        await beendeApp(tester);
      });
    }

    testWidgets('scheitert das Schreiben vor der Archivkopie, nennt die Fehlerzeile sie nicht',
        (tester) async {
      final db = await starteApp(tester, uhr: _uhr14022027, vorbereiten: (db) async {
        await _nurPlanjahr(db);
        await db.customStatement('CREATE TRIGGER sperre BEFORE INSERT ON jahre '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
      });
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Notiz', 'bleibt stehen');
      await _tippe(tester, _abschliessen);

      expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
      final fehler = find.textContaining(
        'Der Jahreswechsel konnte nicht gespeichert werden – es wurde nichts geändert. (',
      );
      expect(fehler, findsOneWidget);
      expect(tester.widget<Text>(fehler).data, allOf(contains('gesperrt'), endsWith(')')));
      expect(find.textContaining('Die Archivkopie konnte nicht angelegt werden'), findsNothing);
      expect(_text(tester, 'Notiz'), 'bleibt stehen');
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNotNull);
      expect(await _zeile(tester, db, 2026), isNull);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
      expect(await _einstellung(tester, db, Einstellung.abschlussVorher), '');

      // Schon ein Versuch, der an der Prüfung hängen bleibt, nimmt die Meldung weg.
      final einnahmen = _text(tester, 'Einnahmen');
      await _eintragen(tester, 'Einnahmen', '');
      await _tippe(tester, _abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      expect(fehler, findsNothing);
      await _eintragen(tester, 'Einnahmen', einnahmen);

      await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
      await _tippe(tester, _abschliessen);
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      expect((await _zeile(tester, db, 2026))!.notiz, 'bleibt stehen');
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      await beendeApp(tester);
    });

    testWidgets('eine beim Abschließen geöffnete Auswahl: Der Dialog schließt und meldet den '
        'Abschluss, nicht einen Fehler', (tester) async {
      final weiter = Completer<String?>();
      final kopien = <int>[];
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: _nurPlanjahr,
        ueberschreiben: [
          jahresabschlussRepositoryProvider.overrideWith((ref) => JahresabschlussRepository(
                ref.watch(datenbankProvider),
                archivkopie: (jahr) {
                  kopien.add(jahr);
                  return weiter.future;
                },
              )),
        ],
      );
      await _oeffneAbschluss(tester);
      await _tippe(tester, _abschliessen);
      expect(kopien, [2026]);
      await _tippe(tester, find.byType(DropdownButtonFormField<Ergebnisstand>).first);
      expect(
        ModalRoute.of(tester.element(find.byType(JahrAbschliessenDialog)))!.isCurrent,
        isFalse,
      );

      weiter.complete(null);
      await tester.pumpAndSettle();
      // Offen und mit freiem Knopf schlösse ein zweiter Klick auch 2027 ab.
      expect(tester.takeException(), isNull);
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      expect(find.byType(DropdownMenuItem<Ergebnisstand>), findsNothing);
      expect(find.textContaining('es wurde nichts geändert'), findsNothing);
      expect(
        find.textContaining('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027.'),
        findsOneWidget,
      );
      expect(await _zeile(tester, db, 2026), isNotNull);
      expect(await _zeile(tester, db, 2027), isNull);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      await beendeApp(tester);
    });

    Future<void> anfangssaldoWeichtAb(AppDatenbank db) async {
      await _nurPlanjahr(db);
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
      await _giro(db, 2000, _tag(2026, 1, 1));
      await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, am: _tag(2026, 1, 1));
    }

    for (final (aktion, vorbereiten) in <(String, Future<void> Function(AppDatenbank db))>[
      ('Anfangssaldo anpassen …', anfangssaldoWeichtAb),
      (
        'Stand prüfen',
        (db) async {
          await legeStandDatenAn(db);
          await VermoegenRepository(db).halteJahresendstandFest(
            jahr: 2026,
            vermoegen: 71640,
            schulden: 11320.15,
            liquide: 18640,
            kontostand: 2395.10,
            sparziele: 6550,
            am: DateTime.utc(2027, 1, 2),
          );
        },
      ),
      (
        'Stand zum 31.12. festhalten',
        (db) async {
          await legeStandDatenAn(db);
          await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
        },
      ),
      (
        'Konten öffnen',
        (db) async {
          await _nurPlanjahr(db);
          await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
          await _giro(db, 2000, _tag(2026, 1, 1));
          await _konto(db, 'Tagesgeld', kontoartTagesgeld, null);
        },
      ),
    ]) {
      testWidgets('während des Abschlusses ist „$aktion“ gesperrt', (tester) async {
        final weiter = Completer<String?>();
        await starteApp(
          tester,
          uhr: _uhr14022027,
          vorbereiten: vorbereiten,
          ueberschreiben: [
            jahresabschlussRepositoryProvider.overrideWith((ref) => JahresabschlussRepository(
                  ref.watch(datenbankProvider),
                  archivkopie: (_) => weiter.future,
                )),
          ],
        );
        await _oeffneAbschluss(tester);
        Hinweisband band() => tester
            .widgetList<Hinweisband>(_imDialog(find.byType(Hinweisband)))
            .singleWhere((b) => b.aktion == aktion);
        expect(band().onAktion, isNotNull);

        await _tippe(tester, _abschliessen);
        // Ein Dialog darüber ginge am Ende des Abschlusses mit zu und schlösse
        // danach noch die Seite; ein geschlossener Dialog meldete nichts mehr.
        expect(band().onAktion, isNull);
        final knopf = _imDialog(find.text(aktion));
        await tester.ensureVisible(knopf);
        await tester.pumpAndSettle();
        await tester.tap(knopf, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);

        weiter.complete(null);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(
          find.textContaining('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027.'),
          findsOneWidget,
        );
        await beendeApp(tester);
      });
    }

    testWidgets('scheitert der Abschluss, sind die Aktionen der Bänder wieder frei',
        (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: anfangssaldoWeichtAb,
        ueberschreiben: [
          jahresabschlussRepositoryProvider.overrideWith((ref) => JahresabschlussRepository(
                ref.watch(datenbankProvider),
                archivkopie: (_) => throw const FileSystemException('Datenträger voll'),
              )),
        ],
      );
      await _oeffneAbschluss(tester);
      await _tippe(tester, _abschliessen);
      final baender = tester.widgetList<Hinweisband>(_imDialog(find.byType(Hinweisband)));
      expect(
        [for (final b in baender) if (b.onAktion != null) b.aktion],
        contains('Anfangssaldo anpassen …'),
      );
      await beendeApp(tester);
    });

    testWidgets('scheitert die Archivkopie, nennt die Fehlerzeile sie wie bisher', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: _nurPlanjahr,
        ueberschreiben: [
          jahresabschlussRepositoryProvider.overrideWith((ref) => JahresabschlussRepository(
                ref.watch(datenbankProvider),
                archivkopie: (_) => throw const FileSystemException('Datenträger voll'),
              )),
        ],
      );
      await _oeffneAbschluss(tester);
      await _tippe(tester, _abschliessen);
      expect(
        find.textContaining(
          'Die Archivkopie konnte nicht angelegt werden – es wurde nichts geändert. (',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Der Jahreswechsel konnte nicht'), findsNothing);
      expect(await _zeile(tester, db, 2026), isNull);
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 rollt der Dialog zum obersten Feld mit Fehler', (tester) async {
      final db = await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Anfangssaldo Girokonto 2027', '');
      await _eintragen(tester, 'Einnahmen', '');
      await tester.ensureVisible(_abschliessen);
      await tester.pumpAndSettle();
      final feld = _imDialog(_feld('Einnahmen'));
      expect(tester.getRect(feld).bottom, lessThan(_sichtbar(tester).top));

      await tester.tap(_abschliessen);
      await tester.pumpAndSettle();
      expect(find.text('Bitte eine Zahl angeben'), findsNWidgets(2));
      _erwarteImBild(tester, feld);
      _erwarteImBild(tester, find.text('Bitte eine Zahl angeben').first);
      expect(await _zeile(tester, db, 2026), isNull);
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 ist der längste Hilfetext ganz zu lesen', (tester) async {
      await starteApp(tester, uhr: _uhr14022027, vorbereiten: (db) async {
        await _nurPlanjahr(db);
        final nk = NebenkostenRepository(db);
        final id = await nk.legeAbrechnungAn(
          wohnungId: (await db.select(db.objekte).getSingle()).id,
          art: Abrechnungsart.beides,
          zeitraum: (von: DateTime.utc(2025), bis: DateTime.utc(2025, 12, 31)),
          kostenarten: Kostenartenwahl.keine,
          am: DateTime.utc(2027, 2, 14),
        );
        await nk.speicherePosition(NebenkostenpositionenCompanion.insert(
          kostenart: 'Grundsteuer',
          schluessel: 'Direkt / Verbrauch',
          kostenHaus: const Value(480),
        ), eckdatenId: id);
      });
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);
      final hilfe = find.text('Die erfasste Abrechnung gilt für 01.01.2025–31.12.2025 – das '
          'Ergebnis für 2026 trägst du später im Jahresblatt ein.');
      await tester.ensureVisible(hilfe);
      await tester.pumpAndSettle();
      expect(tester.renderObject<RenderParagraph>(hilfe).didExceedMaxLines, isFalse);
      expect(tester.widget<Text>(hilfe).maxLines, 4);
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Gleichstand mit dem Plan zeigt die Abweichung ohne Vorzeichen', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          // Kleine Beträge, deren Summe als Gleitkommazahl nicht genau 2,50 ist.
          await db.setzeEinstellung(Einstellung.anfangssaldo, '0.1');
          await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                bezeichnung: 'Zinsen',
                kategorie: 'Zinsen',
                betrag: 0.2,
                intervall: 'monatlich',
              ));
        },
      );
      await _oeffneAbschluss(tester);
      final plan = tester
          .widgetList<Kennzahlzeile>(_imDialog(find.byType(Kennzahlzeile)))
          .singleWhere((z) => z.bezeichnung == 'Laut Plan')
          .wert;
      expect(plan, euro(2.5));
      await _eintragen(tester, 'Laut Auszug', '2,50');
      expect(tester.widget<TextFormField>(_feld('Abweichung')).initialValue, euro(0));
      await beendeApp(tester);
    });

    testWidgets('ein einziger Monat mit Ist-Daten steht in der Einzahl', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _buchung(db, DateTime.utc(2026, 1, 5), 'Einnahme', 4100);
        },
      );
      await _oeffneAbschluss(tester);
      expect(find.textContaining('Plan – erst 1 von 12 Monaten hat Ist-Daten.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Quellen, Monatsleiste, Warnung „nur Zahlungen“ und von Hand geänderte Werte',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db);
        },
      );
      await _oeffneAbschluss(tester);

      expect(
        find.text('3 Monate haben nur Zahlungen und keine Buchungen – „Ist + Plan“ nimmt für '
            'sie den Plan.'),
        findsOneWidget,
      );
      expect(find.text('9 Monate mit Buchungen · 3 nur mit Zahlungen'), findsOneWidget);
      expect(find.byTooltip('September 2026: Buchungen'), findsOneWidget);
      expect(find.byTooltip('Oktober 2026: nur Zahlungen'), findsOneWidget);
      // Alle zwölf Monate haben Ist-Daten: vorgeschlagen ist das Ist.
      expect(find.textContaining('Vorgeschlagen: Ist – alle zwölf Monate'), findsOneWidget);
      expect((_text(tester, 'Einnahmen'), _text(tester, 'Ausgaben')), ('36.900,00', '31.200,00'));
      expect(tester.widget<Monatsleiste>(find.byType(Monatsleiste)).istMaske, isNull);

      await _tippe(tester, _chip('Ist + Plan'));
      // Der Plan ist leer: Oktober bis Dezember zählen mit 0 €.
      expect((_text(tester, 'Einnahmen'), _text(tester, 'Ausgaben')), ('36.900,00', '28.800,00'));
      expect(tester.widget<Monatsleiste>(find.byType(Monatsleiste)).istMaske, 511);

      await _eintragen(tester, 'Einnahmen', '37.000');
      expect(
        find.text('Saldo: ${euro(37000 - 28800)} · von Hand geändert (laut Ist + Plan: '
            '${euro(36900)} / ${euro(28800)})'),
        findsOneWidget,
      );
      // Ein Wechsel der Quelle setzt beide Felder neu.
      await _tippe(tester, _chip('Plan'));
      expect((_text(tester, 'Einnahmen'), _text(tester, 'Ausgaben')), ('0,00', '0,00'));
      expect(find.text('Saldo: ${euro(0)}'), findsOneWidget);

      await _tippe(tester, _chip('Ist + Plan'));
      await _eintragen(tester, 'Ausgaben', '29.000');
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.einnahmen, z.ausgaben), (36900.0, 29000.0));
      expect((z.quelle, z.istMaske, z.werteVonHand, z.istMonate), ('ist_plus_plan', 511, true, 12));
      expect((z.istEinnahmen, z.istAusgaben), (36900.0, 31200.0));
      await beendeApp(tester);
    });

    testWidgets('Nebenkosten des Jahres: Betrag und „laut Abrechnung“; „keine Abrechnung“',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          final nk = NebenkostenRepository(db);
          final id = await nk.legeAbrechnungAn(
            wohnungId: (await db.select(db.objekte).getSingle()).id,
            art: Abrechnungsart.beides,
            zeitraum: (von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31)),
            kostenarten: Kostenartenwahl.keine,
            am: DateTime.utc(2027, 2, 14),
          );
          await nk.speichereEckdaten(
            id,
            const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(50)),
          );
          await nk.speicherePosition(NebenkostenpositionenCompanion.insert(
            kostenart: 'Grundsteuer',
            schluessel: 'Direkt / Verbrauch',
            kostenHaus: const Value(480),
          ), eckdatenId: id);
        },
      );
      await _oeffneAbschluss(tester);

      expect(find.text('Abrechnung 01.01.2026–31.12.2026 aus „Nebenkosten“'), findsOneWidget);
      expect(find.text('laut Abrechnung'), findsOneWidget);
      final betrag = _text(tester, 'Nebenkosten: Guthaben (+)');
      expect(betrag, isNotEmpty);

      await _waehle(tester, 'laut Abrechnung', 'keine Abrechnung');
      expect(_text(tester, 'Nebenkosten: Guthaben (+)'), '');
      expect(_gesperrt(tester, 'Nebenkosten: Guthaben (+)'), isTrue);
      await _waehle(tester, 'keine Abrechnung', 'laut Abrechnung');
      await _tippe(tester, _abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      await _eintragen(tester, 'Nebenkosten: Guthaben (+)', betrag);
      await _tippe(tester, _abschliessen);

      final z = (await _zeile(tester, db, 2026))!;
      expect((z.nebenkostenErgebnis, z.nebenkostenVorlaeufig), (zahlAusText(betrag), false));
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (null, null, true));
      await beendeApp(tester);
    });

    testWidgets('scheitert eine Quelle nach dem ersten Laden, steht der Fehler da',
        (tester) async {
      final fehler = StreamController<List<VermoegensstandZeile>>.broadcast();
      addTearDown(fehler.close);
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: _nurPlanjahr,
        ueberschreiben: [
          vermoegensstaendeProvider.overrideWith((ref) async* {
            yield const <VermoegensstandZeile>[];
            yield* fehler.stream;
          }),
        ],
      );
      await _oeffneAbschluss(tester);
      expect(find.text('Einnahmen und Ausgaben'), findsOneWidget);

      fehler.addError(StateError('kaputt'));
      await tester.pumpAndSettle();
      expect(
        find.text('Die Werte für den Abschluss konnten nicht geladen werden: Bad state: kaputt'),
        findsOneWidget,
      );
      expect(find.text('Einnahmen und Ausgaben'), findsNothing);
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNull);
      await beendeApp(tester);
    });

    testWidgets('vor dem Jahresende und im schmalen Fenster', (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 20, 10),
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db);
        },
      );
      tester.view.physicalSize = const Size(1000, 921);
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);

      expect(
        find.text('Das Jahr 2026 ist noch nicht zu Ende. Schließt du jetzt ab, gehen Vermögen '
            'und Schulden von heute ins Archiv, und die App hält den Stand zum 31.12. nicht '
            'mehr von selbst fest.'),
        findsOneWidget,
      );
      expect(find.text('Noch kein Stand zum 31.12. – Werte und Schulden von heute (20.12.2026).'),
          findsOneWidget);
      final flaeche = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(SingleChildScrollView),
      );
      expect(tester.getSize(flaeche.first).width, 608);
      // Ein Überlauf ließe den Test scheitern – auch ganz unten im Dialog.
      await tester.ensureVisible(find.text('Neues Jahr 2027'));
      await tester.pumpAndSettle();
      await beendeApp(tester);
    });
  });

  group('Steuer beim Abschluss', () {
    const feld = 'Steuer: Erstattung (+)';
    const schaetzung = 'Schätzung aus dem Modul Steuer · Nachzahlung mit Minus';

    Finder auswahl() => find
        .descendant(
          of: find.byType(JahrAbschliessenDialog),
          matching: find.byType(DropdownButtonFormField<Ergebnisstand>),
        )
        .first;

    bool auswahlFrei(WidgetTester tester) => tester
        .widget<DropdownButton<Ergebnisstand>>(find.descendant(
          of: auswahl(),
          matching: find.byType(DropdownButton<Ergebnisstand>),
        ))
        .onChanged !=
        null;

    /// Betrag, Auswahl und Hilfe; gesperrt sind Feld und Auswahl nur zusammen.
    void erwarte(
      WidgetTester tester, {
      required String betrag,
      required String stand,
      required String hilfe,
      required bool gesperrt,
    }) {
      expect(_text(tester, feld), betrag);
      expect(find.descendant(of: auswahl(), matching: find.text(stand)), findsOneWidget);
      expect(find.text(hilfe), findsOneWidget);
      expect(
        (_gesperrt(tester, feld), auswahlFrei(tester)),
        (gesperrt, !gesperrt),
      );
    }

    Future<AppDatenbank> oeffne(
      WidgetTester tester, {
      required Future<void> Function(AppDatenbank db) daten,
      bool rechenfehler = false,
      Size fenster = const Size(1440, 900),
      List<Override> ueberschreiben = const [],
    }) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await daten(db);
        },
        ueberschreiben: [
          if (rechenfehler)
            steueruebersichtFuerProvider(2026)
                .overrideWithValue(AsyncError('kein Parameter', StackTrace.empty)),
          ...ueberschreiben,
        ],
      );
      tester.view.physicalSize = fenster;
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);
      return db;
    }

    testWidgets('kein Bescheid: die Schätzung vorläufig; Umschalten leert und belegt wieder',
        (tester) async {
      await oeffne(tester, daten: eineErklaerung, fenster: const Size(1100, 700));
      final vorbelegt = _text(tester, feld);
      expect(zahlAusText(vorbelegt), isNotNull);
      erwarte(tester, betrag: vorbelegt, stand: 'vorläufig', hilfe: schaetzung, gesperrt: false);

      await _waehle(tester, 'vorläufig', 'laut Bescheid');
      erwarte(
        tester,
        betrag: '',
        stand: 'laut Bescheid',
        hilfe: hilfeSteuerVonHand,
        gesperrt: false,
      );
      await _tippe(tester, _abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      await _waehle(tester, 'laut Bescheid', 'vorläufig');
      erwarte(tester, betrag: vorbelegt, stand: 'vorläufig', hilfe: schaetzung, gesperrt: false);

      // Ein getippter Betrag übersteht den Wechsel in beide Richtungen.
      await _eintragen(tester, feld, '900');
      await _waehle(tester, 'vorläufig', 'laut Bescheid');
      expect(_text(tester, feld), '900');
      await _waehle(tester, 'laut Bescheid', 'vorläufig');
      expect(_text(tester, feld), '900');
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('„vorläufig“ noch einmal gewählt lässt die Schätzung stehen', (tester) async {
      final db = await oeffne(tester, daten: eineErklaerung);
      final vorbelegt = _text(tester, feld);
      expect(zahlAusText(vorbelegt), isNotNull);
      await _waehle(tester, 'vorläufig', 'vorläufig');
      erwarte(tester, betrag: vorbelegt, stand: 'vorläufig', hilfe: schaetzung, gesperrt: false);
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect(z.steuerErgebnis, closeTo(zahlAusText(vorbelegt)!, 0.005));
      expect((z.steuerSchaetzung, z.steuerVorlaeufig), (z.steuerErgebnis, true));
      await beendeApp(tester);
    });

    testWidgets('„keine Erklärung“ von Hand: der Hilfetext spricht nicht mehr von der Schätzung',
        (tester) async {
      final db = await oeffne(tester, daten: eineErklaerung, fenster: const Size(1100, 700));
      await _waehle(tester, 'vorläufig', 'keine Erklärung');
      expect((_text(tester, feld), _gesperrt(tester, feld)), ('', true));
      expect(auswahlFrei(tester), isTrue);
      expect(find.text(schaetzung), findsNothing);
      expect(
        find.text('Gilt nur für den Jahresabschluss – im Modul Steuer bleibt die Erklärung '
            'unverändert'),
        findsOneWidget,
      );
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (null, null, false));
      expect(await tester.runAsync(() => db.select(db.steuererklaerungen).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('nach der Wahl mit der Tastatur behält die Auswahl den Fokus', (tester) async {
      await oeffne(tester, daten: eineErklaerung);
      await tester.ensureVisible(auswahl());
      await tester.tap(_feld(feld));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.descendant(of: auswahl(), matching: find.text('laut Bescheid')), findsOneWidget);

      final fokus = FocusManager.instance.primaryFocus!.context!;
      expect(
        find.ancestor(of: find.byWidget(fokus.widget), matching: auswahl()),
        findsOneWidget,
      );
      // Ein Schritt zurück führt zum Betrag, den der Stand jetzt verlangt.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      final betrag = tester.widget<EditableText>(find.descendant(
        of: _feld(feld),
        matching: find.byType(EditableText),
      ));
      expect(betrag.focusNode.hasFocus, isTrue);
      await beendeApp(tester);
    });

    testWidgets('die Hilfe eines gesperrten Felds bleibt lesbar', (tester) async {
      await oeffne(tester, daten: (db) async {
        await eineErklaerung(db);
        await bescheid(db, Belegperson.gemeinsam, 380.05);
      });
      final hilfe = tester.renderObject<RenderParagraph>(
        find.textContaining('Aus dem Bescheid vom 05.05.2027'),
      );
      expect(hilfe.text.style?.color, AppFarben.textSekundaer);
      await beendeApp(tester);
    });

    testWidgets('„laut Bescheid“ von Hand schreibt nichts an die Erklärung', (tester) async {
      final db = await oeffne(tester, daten: eineErklaerung);
      await _waehle(tester, 'vorläufig', 'laut Bescheid');
      await _eintragen(tester, feld, '640,5');
      await _tippe(tester, _abschliessen);
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (640.5, null, false));
      expect(await tester.runAsync(() => db.select(db.steuererklaerungen).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('1 von 2 Bescheiden: der Rest ist geschätzt und bleibt änderbar', (tester) async {
      await oeffne(tester, daten: (db) async {
        await zweiErklaerungen(db);
        await bescheid(db, Belegperson.person1, 500.1);
      });
      final betrag = _text(tester, feld);
      expect(zahlAusText(betrag), isNotNull);
      expect(betrag, isNot('500,10'));
      erwarte(
        tester,
        betrag: betrag,
        stand: 'vorläufig',
        hilfe: '1 von 2 Bescheiden eingetragen, der Rest geschätzt · Nachzahlung mit Minus',
        gesperrt: false,
      );
      await beendeApp(tester);
    });

    testWidgets('ein Bescheid: Betrag, Stand und festgehaltene Schätzung gehen ins Archiv',
        (tester) async {
      final db = await oeffne(tester, daten: (db) async {
        await eineErklaerung(db);
        await bescheid(
          db,
          Belegperson.gemeinsam,
          380.05,
          vom: DateTime.utc(2027, 2, 5),
          schaetzung: 400,
        );
      });
      erwarte(
        tester,
        betrag: '380,05',
        stand: 'laut Bescheid',
        hilfe: 'Aus dem Bescheid vom 05.02.2027 – ändern kannst du ihn im Modul Steuer',
        gesperrt: true,
      );
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (380.05, 400.0, false));
      await beendeApp(tester);
    });

    testWidgets('zwei Bescheide: ihre Summe; fehlt eine Schätzung, bleibt die Spalte leer',
        (tester) async {
      final db = await oeffne(tester, fenster: const Size(1100, 700), daten: (db) async {
        await zweiErklaerungen(db);
        await bescheid(db, Belegperson.person1, 500.1, schaetzung: 480);
        await bescheid(db, Belegperson.person2, -120.05);
      });
      erwarte(
        tester,
        betrag: '380,05',
        stand: 'laut Bescheid',
        hilfe: 'Aus 2 Bescheiden – ändern kannst du sie im Modul Steuer',
        gesperrt: true,
      );
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (380.05, null, false));
      await beendeApp(tester);
    });

    testWidgets('„keine Erklärung“ im Modul Steuer: leer und gesperrt', (tester) async {
      final db = await oeffne(tester, daten: (db) async {
        await eineErklaerung(db);
        await keineErklaerung(db, Belegperson.gemeinsam);
      });
      erwarte(
        tester,
        betrag: '',
        stand: 'keine Erklärung',
        hilfe: 'Im Modul Steuer als „keine Erklärung“ festgelegt',
        gesperrt: true,
      );
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (null, null, false));
      await beendeApp(tester);
    });

    testWidgets('ohne Einkünfte bleibt das Feld leer und änderbar', (tester) async {
      await oeffne(tester, daten: (_) async {});
      erwarte(
        tester,
        betrag: '',
        stand: 'vorläufig',
        hilfe: 'Keine Einkünfte im Modul Steuer · Nachzahlung mit Minus',
        gesperrt: false,
      );
      await beendeApp(tester);
    });

    testWidgets('Rechenfehler ohne Bescheid: leer, änderbar, und der Abschluss geht',
        (tester) async {
      final db = await oeffne(tester, rechenfehler: true, daten: eineErklaerung);
      erwarte(
        tester,
        betrag: '',
        stand: 'vorläufig',
        hilfe: 'Die Schätzung im Modul Steuer lässt sich gerade nicht berechnen · '
            'Nachzahlung mit Minus',
        gesperrt: false,
      );
      await _eintragen(tester, feld, '55');
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (55.0, 55.0, true));
      await beendeApp(tester);
    });

    testWidgets('Rechenfehler mit Bescheid: der Bescheid gilt', (tester) async {
      await oeffne(tester, rechenfehler: true, daten: (db) async {
        await eineErklaerung(db);
        await bescheid(db, Belegperson.gemeinsam, 380.05);
      });
      erwarte(
        tester,
        betrag: '380,05',
        stand: 'laut Bescheid',
        hilfe: 'Aus dem Bescheid vom 05.05.2027 – ändern kannst du ihn im Modul Steuer',
        gesperrt: true,
      );
      await beendeApp(tester);
    });

    testWidgets('kommt ein Bescheid dazu, gilt er auch nach dem Tippen; danach wieder die '
        'Schätzung', (tester) async {
      final db = await oeffne(tester, daten: eineErklaerung);
      final vorbelegt = _text(tester, feld);
      await _eintragen(tester, feld, '900');

      await tester.runAsync(() => bescheid(db, Belegperson.gemeinsam, 380.05));
      await tester.pumpAndSettle();
      erwarte(
        tester,
        betrag: '380,05',
        stand: 'laut Bescheid',
        hilfe: 'Aus dem Bescheid vom 05.05.2027 – ändern kannst du ihn im Modul Steuer',
        gesperrt: true,
      );

      // Schließen, den Bescheid entfernen und neu öffnen zeigt den neuen Stand.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.runAsync(() => db.delete(db.steuererklaerungen).go());
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);
      erwarte(tester, betrag: vorbelegt, stand: 'vorläufig', hilfe: schaetzung, gesperrt: false);
      await beendeApp(tester);
    });

    testWidgets('solange die Steuer neu lädt, ist „Jahr abschließen“ gesperrt', (tester) async {
      await oeffne(tester, daten: eineErklaerung);
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNotNull);
      final container =
          ProviderScope.containerOf(tester.element(find.byType(JahrAbschliessenDialog)));
      container.invalidate(steuererklaerungenProvider);
      await tester.pump();
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNull);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNotNull);
      await beendeApp(tester);
    });

    testWidgets('solange die Steuer neu lädt, behalten die Felder ihre Eingaben', (tester) async {
      Stream<List<SteuererklaerungZeile>>? haengt;
      final db = await oeffne(
        tester,
        daten: eineErklaerung,
        ueberschreiben: [
          steuererklaerungenProvider.overrideWith(
            (ref) => haengt ?? ref.watch(steuererklaerungenRepositoryProvider).beobachte(),
          ),
        ],
      );
      await _waehle(tester, 'vorläufig', 'laut Bescheid');
      await _eintragen(tester, feld, '900');
      await _eintragen(tester, 'Notiz', 'Bescheid kam per Post');
      void erwarteEingaben() {
        expect(_imDialog(find.byType(CircularProgressIndicator)), findsNothing);
        expect((_text(tester, feld), _text(tester, 'Notiz')), ('900', 'Bescheid kam per Post'));
        expect(
          find.descendant(of: auswahl(), matching: find.text('laut Bescheid')),
          findsOneWidget,
        );
      }

      final container =
          ProviderScope.containerOf(tester.element(find.byType(JahrAbschliessenDialog)));
      haengt = StreamController<List<SteuererklaerungZeile>>().stream;
      container.invalidate(steuererklaerungenProvider);
      // Hinter dem Dialog dreht sich dann ein Ladekreis; er kommt nie zur Ruhe.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      erwarteEingaben();
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNull);
      await tester.tap(_abschliessen);
      await tester.pump(const Duration(milliseconds: 50));
      expect(await _zeile(tester, db, 2026), isNull);

      haengt = null;
      container.invalidate(steuererklaerungenProvider);
      await tester.pumpAndSettle();
      erwarteEingaben();
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNotNull);
      await beendeApp(tester);
    });

    testWidgets('die Rücknahme nimmt nur den Abschluss zurück, der Bescheid bleibt',
        (tester) async {
      final db = await oeffne(tester, daten: (db) async {
        await eineErklaerung(db);
        await bescheid(db, Belegperson.gemeinsam, 380.05);
        await db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 1,
              ausgaben: 2,
              gesamtvermoegen: 3,
              schulden: 4,
              steuerErgebnis: const Value(820),
              steuerVorlaeufig: const Value(true),
            ));
      });
      await _tippe(tester, _abschliessen);
      expect((await _zeile(tester, db, 2026))!.steuerErgebnis, 380.05);
      await _testseite(tester, (context, ref) {
        ref.watch(zuruecknehmbaresJahrProvider);
        return TextButton(
          onPressed: () => abschlussZuruecknehmen(context, ref),
          child: const Text('Zurücknehmen testen'),
        );
      });
      await _tippe(tester, find.text('Zurücknehmen testen'));
      await _tippe(tester, find.text('Zurücknehmen'));
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.einnahmen, z.abgeschlossenAm), (1.0, null));
      // Die vorläufigen 820 der früheren Zeile weichen dem Bescheid.
      expect((z.steuerErgebnis, z.steuerVorlaeufig), (380.05, false));
      expect(await tester.runAsync(() => db.select(db.steuererklaerungen).get()), hasLength(1));
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
      await beendeApp(tester);
    });
  });

  group('Jahr bearbeiten', () {
    JahreCompanion nachgetragen(int jahr) => JahreCompanion.insert(
          jahr: Value(jahr),
          einnahmen: 61250,
          ausgaben: 54980,
          gesamtvermoegen: 50000,
          schulden: 12000,
          planEinnahmen: const Value(60000),
          quelle: const Value('plan'),
          istMaske: const Value(0),
          steuerSchaetzung: const Value(500),
          steuerVorlaeufig: const Value(true),
          standZum: Value(DateTime.utc(jahr, 12, 31)),
        );

    testWidgets('eine nachgetragene Zeile zieht mit allen Spalten in ein anderes Jahr um',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.jahre).insert(nachgetragen(2024));
        },
      );
      final bisher = (await _zeile(tester, db, 2024))!;
      await _testseite(tester, (context, ref) => _oeffner(context, JahrDialog(bisher: bisher)));
      await _tippe(tester, find.text('Öffnen'));

      expect(_gesperrt(tester, 'Jahr'), isFalse);
      expect(find.text('Ein abgeschlossenes Jahr behält seine Jahreszahl'), findsNothing);
      expect(find.text('Nachzahlung mit Minus · vorläufig – den Bescheid trägst du im '
          'Jahresblatt ein'), findsOneWidget);
      expect(find.text('Girokonto'), findsNWidgets(2));
      await _eintragen(tester, 'Jahr', '2023');
      await _eintragen(tester, 'Kontostand 31.12. laut Auszug', '-12,50');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));

      expect(await _zeile(tester, db, 2024), isNull);
      final z = (await _zeile(tester, db, 2023))!;
      expect((z.planEinnahmen, z.quelle, z.istMaske), (60000.0, 'plan', 0));
      expect((z.steuerSchaetzung, z.steuerVorlaeufig), (500.0, true));
      expect(z.standZum, DateTime.utc(2024, 12, 31));
      expect((z.kontostandIst, z.anfangssaldo, z.werteVonHand), (-12.5, null, null));
      await beendeApp(tester);
    });

    testWidgets('eine abgeschlossene Zeile behält ihr Jahr; geänderte Summen sind von Hand',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.jahre).insert(nachgetragen(2025).copyWith(
                abgeschlossenAm: Value(DateTime.utc(2026, 1, 10)),
                kontostandIst: const Value(2480.30),
                anfangssaldo: const Value(2100),
                nebenkostenVorlaeufig: const Value(true),
              ));
        },
      );
      final bisher = (await _zeile(tester, db, 2025))!;
      await _testseite(tester, (context, ref) => _oeffner(context, JahrDialog(bisher: bisher)));
      await _tippe(tester, find.text('Öffnen'));

      expect(_gesperrt(tester, 'Jahr'), isTrue);
      expect(find.text('Ein abgeschlossenes Jahr behält seine Jahreszahl'), findsOneWidget);
      expect(_text(tester, 'Kontostand 31.12. laut Auszug'), '2.480,30');
      expect(_text(tester, 'Anfangssaldo 01.01.'), '2.100,00');
      expect(find.text('Nachzahlung mit Minus · vorläufig – die Abrechnung trägst du im '
          'Jahresblatt ein'), findsOneWidget);

      await _eintragen(tester, 'Einnahmen', '61.300');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
      final z = (await _zeile(tester, db, 2025))!;
      expect((z.einnahmen, z.werteVonHand), (61300.0, true));
      // Schätzung und Kennzeichen schreibt nur das Jahresblatt.
      expect(
        (z.steuerSchaetzung, z.steuerVorlaeufig, z.nebenkostenVorlaeufig),
        (500.0, true, true),
      );
      expect(z.abgeschlossenAm, DateTime.utc(2026, 1, 10));
      await beendeApp(tester);
    });

    const kontostand = 'Kontostand 31.12. laut Auszug';
    const anfangssaldo = 'Anfangssaldo 01.01.';
    const summe = 'Summe der geführten Konten';

    String? hilfe(WidgetTester tester, String bezeichnung) => tester
        .widget<TextField>(
          find.descendant(of: _feld(bezeichnung).first, matching: find.byType(TextField)),
        )
        .decoration!
        .helperText;

    /// Das abgeschlossene Jahr 2026 mit Anfangssaldo 12.200 und Kontostand
    /// [kontostandIst] aus der Quelle [quelle].
    JahreCompanion abgeschlossen2026({required String? quelle, required double? kontostandIst}) =>
        nachgetragen(2026).copyWith(
          abgeschlossenAm: Value(DateTime.utc(2027, 1, 8)),
          kontostandIst: Value(kontostandIst),
          anfangssaldo: const Value(12200),
          kontostandQuelle: Value(quelle),
        );

    Future<AppDatenbank> oeffne(WidgetTester tester, JahreCompanion? zeile) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          if (zeile != null) await db.into(db.jahre).insert(zeile);
        },
      );
      final bisher = zeile == null ? null : (await _zeile(tester, db, zeile.jahr.value))!;
      await _testseite(tester, (context, ref) => _oeffner(context, JahrDialog(bisher: bisher)));
      await _tippe(tester, find.text('Öffnen'));
      return db;
    }

    testWidgets('Kontostand aus den Konten: „Summe der geführten Konten“ darunter, beim '
        'Anfangssaldo kein Hilfetext – auch nach einer Änderung im Feld', (tester) async {
      final db = await oeffne(
        tester,
        abgeschlossen2026(quelle: kontostandQuelleKonten, kontostandIst: 31100),
      );

      expect(find.text('Jahr bearbeiten'), findsOneWidget);
      expect(_text(tester, kontostand), '31.100,00');
      expect(hilfe(tester, kontostand), summe);
      expect(hilfe(tester, anfangssaldo), isNull);
      expect(find.text(summe), findsOneWidget);
      expect(find.text('Girokonto'), findsNothing);

      // Der Hilfetext folgt der gespeicherten Zeile, nicht dem Feld.
      await _eintragen(tester, kontostand, '30.500');
      expect(hilfe(tester, kontostand), summe);
      expect(hilfe(tester, anfangssaldo), isNull);
      // Auch ein geleertes Feld ändert den Hilfetext nicht – auch dann nicht,
      // wenn der Dialog neu aufbaut (etwa nach einer Meldung beim Speichern).
      await _eintragen(tester, kontostand, '');
      tester.element(find.byType(JahrDialog)).markNeedsBuild();
      await tester.pump();
      expect(hilfe(tester, kontostand), summe);
      expect(hilfe(tester, anfangssaldo), isNull);
      expect(find.text('Girokonto'), findsNothing);
      await _eintragen(tester, kontostand, '30.500');

      // Ein geänderter Kontostand verliert beim Speichern seine Quelle.
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.kontostandIst, z.kontostandQuelle), (30500.0, null));
      await beendeApp(tester);
    });

    for (final (fall, zeile) in <(String, JahreCompanion?)>[
      ('ohne Quelle', abgeschlossen2026(quelle: null, kontostandIst: 31100)),
      ('mit einer anderen Quelle', abgeschlossen2026(quelle: 'vermoegen', kontostandIst: 31100)),
      (
        'Quelle der Konten, aber leerer Kontostand',
        abgeschlossen2026(quelle: kontostandQuelleKonten, kontostandIst: null),
      ),
      ('Jahr nachtragen', null),
    ]) {
      testWidgets('$fall: unter beiden Feldern „Girokonto“', (tester) async {
        await oeffne(tester, zeile);

        expect(find.text(zeile == null ? 'Jahr nachtragen' : 'Jahr bearbeiten'), findsOneWidget);
        expect(hilfe(tester, kontostand), 'Girokonto');
        expect(hilfe(tester, anfangssaldo), 'Girokonto');
        expect(find.text('Girokonto'), findsNWidgets(2));
        expect(find.text(summe), findsNothing);
        await beendeApp(tester);
      });
    }
  });

  group('Aus dem Ist neu berechnen', () {
    testWidgets('abgeschlossene Zeile: Vergleich, Stand übernehmen und Übernehmen',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db);
          await _standZumJahresende(db);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2026),
                einnahmen: 58200,
                ausgaben: 51900,
                gesamtvermoegen: 71480,
                schulden: 11402.30,
                quelle: const Value('plan'),
                istMonate: const Value(11),
                notiz: const Value('bleibt'),
                abgeschlossenAm: Value(DateTime.utc(2026, 12, 20)),
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2026))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));

      expect(find.text('2026 aus dem Ist neu berechnen'), findsOneWidget);
      expect(find.text('9 Monate mit Buchungen · 3 nur mit Zahlungen'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      for (final text in [
        euro(58200), euro(36900), euro(51900), euro(31200), 'Plan', 'Ist', '11', '12',
        euro(71480), euro(71900), euro(11402.30), euro(11320.15),
      ]) {
        expect(find.descendant(of: find.byType(Table), matching: find.text(text)), findsOneWidget,
            reason: text);
      }
      final haken = find.byType(CheckboxListTile);
      expect(tester.widget<CheckboxListTile>(haken).value, isTrue);
      expect(find.text('Vermögen und Schulden aus dem Stand zum 31.12.2026 übernehmen'),
          findsOneWidget);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      expect(find.byType(JahrNeuBerechnenDialog), findsNothing);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.einnahmen, z.ausgaben, z.istMonate), (36900.0, 31200.0, 12));
      expect((z.quelle, z.istMaske, z.werteVonHand), ('ist', 4095, false));
      expect((z.gesamtvermoegen, z.schulden, z.kontostandIst), (71900.0, 11320.15, 2480.30));
      expect((z.standZum, z.notiz), (DateTime.utc(2026, 12, 31), 'bleibt'));
      await beendeApp(tester);
    });

    testWidgets('nachgetragene Zeile: Haken aus, Warnung bei wenigen Monaten', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          for (var m = 4; m <= 12; m++) {
            await _buchung(db, DateTime.utc(2025, m, 5), 'Einnahme', 1000);
          }
          await VermoegenRepository(db).speichereStand(
            monat: DateTime.utc(2025, 12, 31),
            vermoegen: 60000,
            schulden: 1000,
          );
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));

      expect(find.text('Nur 9 von 12 Monaten haben Ist-Daten – die übrigen zählen mit 0 €.'),
          findsOneWidget);
      expect(find.text('9 Monate mit Buchungen · 3 ohne Ist-Daten'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
      // Ohne Haken keine Zeilen für Vermögen und Schulden.
      expect(find.descendant(of: find.byType(Table), matching: find.text('Gesamtvermögen')),
          findsNothing);
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(find.descendant(of: find.byType(Table), matching: find.text(euro(60000))),
          findsOneWidget);
      await _tippe(tester, find.byType(CheckboxListTile));

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      final z = (await _zeile(tester, db, 2025))!;
      expect((z.einnahmen, z.ausgaben, z.istMonate, z.gesamtvermoegen), (9000.0, 0.0, 9, 50000.0));
      await beendeApp(tester);
    });

    testWidgets('ein einziger Monat mit Ist-Daten steht in der Einzahl', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _buchung(db, DateTime.utc(2025, 3, 5), 'Einnahme', 1000);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      expect(find.text('Nur 1 von 12 Monaten hat Ist-Daten – die übrigen zählen mit 0 €.'),
          findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('während die Buchungen neu laden, ist „Übernehmen“ gesperrt', (tester) async {
      var buchungen = Stream<List<BuchungZeile>>.value(const []);
      final neuGeladen = StreamController<List<BuchungZeile>>.broadcast();
      addTearDown(neuGeladen.close);
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        ueberschreiben: [buchungenProvider.overrideWith((ref) => buchungen)],
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
                datum: DateTime.utc(2025, 3, 1),
                zahlungsart: 'Kreditrate',
                zuordnung: 'Auto',
                betrag: 800,
              ));
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 1,
                ausgaben: 2,
                gesamtvermoegen: 3,
                schulden: 4,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      VoidCallback? knopf() =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed;
      expect(knopf(), isNotNull);

      buchungen = neuGeladen.stream;
      ProviderScope.containerOf(tester.element(find.byType(JahrNeuBerechnenDialog)))
          .invalidate(buchungenProvider);
      await tester.pump();
      expect(knopf(), isNull);

      neuGeladen.add(const []);
      await tester.pumpAndSettle();
      expect(knopf(), isNotNull);
      await beendeApp(tester);
    });

    testWidgets('ist die Zeile inzwischen gelöscht, schließt „Übernehmen“ mit einer Meldung',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db, jahr: 2025);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      await tester.runAsync(() => (db.delete(db.jahre)..where((j) => j.jahr.equals(2025))).go());
      await tester.pumpAndSettle();

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      expect(find.byType(JahrNeuBerechnenDialog), findsNothing);
      expect(find.text('Das Jahr 2025 steht nicht mehr in der Mehrjahresübersicht.'),
          findsOneWidget);
      expect(await _zeile(tester, db, 2025), isNull);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Speichern, bleibt der Dialog offen und sagt es', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        ueberschreiben: [_scheitert],
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db, jahr: 2025);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));

      expect(tester.takeException(), isNull);
      expect(find.byType(JahrNeuBerechnenDialog), findsOneWidget);
      expect(
        find.text('Das Jahr konnte nicht neu berechnet werden – es wurde nichts geändert. '
            '(Exception: Datei gesperrt)'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed,
        isNotNull,
      );
      expect((await _zeile(tester, db, 2025))!.einnahmen, 61250);
      await beendeApp(tester);
    });

    testWidgets('ohne Buchungen und Zahlungen lässt sich nichts übernehmen', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2024),
                einnahmen: 1,
                ausgaben: 2,
                gesamtvermoegen: 3,
                schulden: 4,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2024))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));

      expect(find.text('Für 2024 gibt es keine Buchungen und keine Zahlungen.'), findsOneWidget);
      expect(find.text('12 Monate ohne Ist-Daten'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed,
        isNull,
      );
      await beendeApp(tester);
    });
  });

  group('nach dem Schreiben schließt', () {
    /// Öffnet über einer Testseite „Jahr bearbeiten“ bzw. „Aus dem Ist neu
    /// berechnen“ für 2025.
    Future<AppDatenbank> oeffne(
      WidgetTester tester,
      Completer<void> frei, {
      required bool neuBerechnen,
    }) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        ueberschreiben: [
          jahresabschlussRepositoryProvider
              .overrideWith((ref) => _LangsamesRepository(ref.watch(datenbankProvider), frei)),
        ],
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db, jahr: 2025);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(
          context,
          neuBerechnen ? JahrNeuBerechnenDialog(zeile: zeile) : JahrDialog(bisher: zeile),
        ),
      );
      await _tippe(tester, find.text('Öffnen'));
      return db;
    }

    for (final (knopf, dialog, jahrFehlt) in [
      ('Speichern', '„Jahr bearbeiten“', false),
      ('Übernehmen', '„Aus dem Ist neu berechnen“', false),
      ('Übernehmen', '„Aus dem Ist neu berechnen“ zu einem inzwischen gelöschten Jahr', true),
    ]) {
      testWidgets('$dialog nur sich selbst, auch wenn er schon ausblendet', (tester) async {
        final frei = Completer<void>();
        final db = await oeffne(tester, frei, neuBerechnen: knopf == 'Übernehmen');
        if (jahrFehlt) {
          await tester
              .runAsync(() => (db.delete(db.jahre)..where((j) => j.jahr.equals(2025))).go());
          await tester.pumpAndSettle();
        }
        final ziel = find.widgetWithText(FilledButton, knopf);
        await tester.ensureVisible(ziel);
        await tester.pumpAndSettle();
        // Escape noch vor dem nächsten Bild: Der Dialog blendet aus, während
        // das Schreiben endet.
        await tester.tap(ziel);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.byType(Dialog), findsOneWidget);
        frei.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(Dialog), findsNothing);
        expect(find.text('Öffnen'), findsOneWidget);
        expect(find.text('Das Jahr 2025 steht nicht mehr in der Mehrjahresübersicht.'),
            jahrFehlt ? findsOneWidget : findsNothing);
        await beendeApp(tester);
      });
    }

    for (final (knopf, dialog) in [
      ('Speichern', '„Jahr bearbeiten“'),
      ('Löschen', '„Jahr bearbeiten“ beim Löschen'),
      ('Übernehmen', '„Aus dem Ist neu berechnen“'),
    ]) {
      testWidgets('$dialog ohne „konnte nicht“, wenn erst das Schließen scheitert',
          (tester) async {
        final frei = Completer<void>();
        final db = await oeffne(tester, frei, neuBerechnen: knopf == 'Übernehmen');
        if (knopf == 'Speichern') await _eintragen(tester, 'Notiz', 'neu');
        final fehler = druecke(tester, knopf);
        await tester.pumpAndSettle();
        if (knopf == 'Löschen') await _tippe(tester, find.text(knopf).last);
        await legeStoerendeSeiteDarueber(tester);
        frei.complete();
        await tester.pumpAndSettle();

        // Der Fehler beim Schließen heißt nicht „es wurde nichts geändert“.
        expect(find.textContaining('konnte nicht'), findsNothing);
        expect(fehler, hasLength(1));
        final danach = await _zeile(tester, db, 2025);
        switch (knopf) {
          case 'Speichern':
            expect(danach!.notiz, 'neu');
          case 'Löschen':
            expect(danach, isNull);
          case _:
            expect(danach!.einnahmen, isNot(61250));
        }
        await beendeApp(tester);
      });
    }
  });

  group('Abschluss zurücknehmen', () {
    testWidgets('ohne Abschluss: „lässt sich nicht mehr zurücknehmen“', (tester) async {
      await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      await _testseite(tester, (context, ref) {
        ref.watch(zuruecknehmbaresJahrProvider);
        return Center(
          child: TextButton(
            onPressed: () => abschlussZuruecknehmen(context, ref),
            child: const Text('Zurücknehmen testen'),
          ),
        );
      });
      await _tippe(tester, find.text('Zurücknehmen testen'));
      expect(find.text('Der Abschluss lässt sich nicht mehr zurücknehmen.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('scheitert die Rücknahme, sagt eine Meldung es', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 20, 10),
        ueberschreiben: [_scheitert],
        vorbereiten: legeStandDatenAn,
      );
      await _oeffneAbschluss(tester);
      await _tippe(tester, _abschliessen);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      // Die Meldung zum Abschluss läuft ab.
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();

      bool? zurueckgenommen;
      await _testseite(tester, (context, ref) {
        ref.watch(zuruecknehmbaresJahrProvider);
        return Center(
          child: TextButton(
            onPressed: () async => zurueckgenommen = await abschlussZuruecknehmen(context, ref),
            child: const Text('Zurücknehmen testen'),
          ),
        );
      });
      await _tippe(tester, find.text('Zurücknehmen testen'));
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));

      expect(tester.takeException(), isNull);
      expect(
        find.text('Der Abschluss konnte nicht zurückgenommen werden – es wurde nichts '
            'geändert. (Exception: Datei gesperrt)'),
        findsOneWidget,
      );
      expect(zurueckgenommen, isFalse);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      await beendeApp(tester);
    });

    testWidgets('von Ende zu Ende: danach hält der Wächter den Stand zum 31.12. fest',
        (tester) async {
      var jetzt = DateTime(2026, 12, 20, 10);
      final db = await starteApp(
        tester,
        uhr: () => jetzt,
        // `starteApp` stellt das Planjahr auf das Jahr der Uhr; hier steht es
        // ausdrücklich auf 2026.
        vorbereiten: legeStandDatenAn,
      );
      final saldoVorher = await _einstellung(tester, db, Einstellung.anfangssaldo);
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Anfangssaldo Girokonto 2027', '13.002,10');
      await _tippe(tester, _abschliessen);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');

      // Über Mitternacht in den Januar.
      jetzt = DateTime(2027, 1, 5, 10);
      await tester.pump(const Duration(hours: 15));
      await tester.pumpAndSettle();

      int? jahr;
      await _testseite(tester, (context, ref) {
        jahr = ref.watch(zuruecknehmbaresJahrProvider);
        return Center(
          child: TextButton(
            onPressed: () => abschlussZuruecknehmen(context, ref),
            child: const Text('Zurücknehmen testen'),
          ),
        );
      });
      expect(jahr, 2026);
      await _tippe(tester, find.text('Zurücknehmen testen'));

      expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
      final alt = euro(double.tryParse(saldoVorher) ?? 0);
      expect(
        find.text('Das Planjahr wird wieder 2026 und der Anfangssaldo wieder $alt – den '
            'Anfangssaldo ${euro(13002.10)} für 2027 trägst du beim nächsten Abschluss neu ein. '
            'Die Zeile 2026 verschwindet aus der Mehrjahresübersicht, auch mit dem, was du '
            'seither dort eingetragen hast. Die Archivkopie vom 20.12.2026 bleibt liegen. Was du '
            'seit dem Abschluss an Einnahmen, Ausgaben und Verträgen geändert hast, zählt danach '
            'im Plan 2026. Danach hält die App den Stand zum 31.12.2026 mit den Werten von heute '
            'fest – prüfe ihn dann unter „Vermögen & Sparziele“.'),
        findsOneWidget,
      );
      // Enter bestätigt nicht.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));

      expect(find.text('Abschluss 2026 zurückgenommen – das Planjahr ist wieder 2026.'),
          findsOneWidget);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), saldoVorher);
      expect(await _zeile(tester, db, 2026), isNull);
      expect(jahr, isNull);

      // Der Wächter hält den Stand zum 31.12.2026 jetzt fest – zum Prüfen.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final stand = (await staendeIn(tester, db)).single;
      expect(
        (stand.monat, stand.automatischAm),
        (DateTime.utc(2026, 12, 31), DateTime.utc(2027, 1, 5)),
      );
      expect(await _einstellung(tester, db, Einstellung.jahresendstandJahr), '2026');
      await beendeApp(tester);
    });
  });

  group('Jahr abschließen mit geführten Konten', () {
    testWidgets('Summe ganz laut Bank: alle Konten, Hilfetext, 31.100, Abweichung und 2028',
        (tester) async {
      final db = await starteApp(tester, uhr: _uhr08012028, vorbereiten: _jahr2027);
      await _oeffneAbschluss(tester);

      // Der Anfangssaldo stimmt mit den Konten, die Summe steht laut Bank fest.
      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      expect(find.text('Kontostand 31.12.2027 – alle Konten'), findsOneWidget);
      expect(find.textContaining('Kontostand Girokonto'), findsNothing);
      expect(_wertLautPlan(tester), euro(31400));
      expect(_text(tester, 'Laut Auszug'), '31.100,00');
      expect(find.text('Summe deiner Konten laut Bank zum 31.12.2027'), findsOneWidget);
      expect(find.text('Aus dem Stand zum 31.12. – Summe deiner Girokonten'), findsNothing);
      expect(_abweichung(tester), euroMitVorzeichen(-300));
      expect(_text(tester, 'Anfangssaldo 2028'), '31.100,00');
      expect(_feld('Anfangssaldo Girokonto 2028'), findsNothing);
      expect(find.text('Vorbelegt mit dem Kontostand laut Auszug'), findsOneWidget);

      await _tippe(tester, _abschliessen);
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      final z = (await _zeile(tester, db, 2027))!;
      expect((z.kontostandIst, z.kontostandQuelle), (31100.0, kontostandQuelleKonten));
      expect(z.kontostandPlan, closeTo(31400, 0.005));
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '31100.0');
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2028');
      await beendeApp(tester);
    });

    testWidgets('Visa ohne Stand laut Bank: Vermögen vorbelegt, das Band bietet 31.080 an',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr08012028,
        vorbereiten: (db) => _jahr2027(db, visaAbgleich: false),
      );
      await _oeffneAbschluss(tester);

      final text = 'Summe deiner Konten übernehmen: ${euro(31080)} (Visa rechnerisch, ohne Stand '
          'laut Bank zum 31.12.2027)';
      final band = find.widgetWithText(Hinweisband, text);
      expect(band, findsOneWidget);
      expect(_imDialog(find.byType(Hinweisband)), findsOneWidget);
      expect(
        (tester.widget<Hinweisband>(band).typ, tester.widget<Hinweisband>(band).aktion),
        (StatusTyp.info, 'Übernehmen'),
      );
      // Im Abschnitt zwischen „Laut Plan“ und den Feldern.
      expect(_oben(tester, find.text('Laut Plan')), lessThan(_oben(tester, band)));
      expect(_oben(tester, band), lessThan(_oben(tester, _feld('Laut Auszug'))));
      expect(find.text('Kontostand 31.12.2027 – alle Konten'), findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '18.000,00');
      expect(find.text('Aus dem Stand zum 31.12. – Summe deiner Girokonten'), findsOneWidget);
      expect(_abweichung(tester), euroMitVorzeichen(-13400));
      expect(_text(tester, 'Anfangssaldo 2028'), '18.000,00');

      await _tippe(tester, find.descendant(of: band, matching: find.text('Übernehmen')));
      expect(_text(tester, 'Laut Auszug'), '31.080,00');
      expect(_text(tester, 'Anfangssaldo 2028'), '31.080,00');
      expect(_abweichung(tester), euroMitVorzeichen(-320));

      // Übernommen ist wie eingetragen: Rechnet die Vorlage neu, bleibt das Feld.
      await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: _tag(2027, 12, 11),
            beschreibung: 'Bäcker',
            kategorie: 'Lebensmittel',
            typ: 'Ausgabe',
            betrag: 5,
          )));
      await tester.pumpAndSettle();
      expect(_text(tester, 'Laut Auszug'), '31.080,00');

      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2027))!;
      expect((z.kontostandIst, z.kontostandQuelle), (31080.0, kontostandQuelleKonten));
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '31080.0');
      await beendeApp(tester);
    });

    group('Hilfetext unter „Laut Auszug“ mit dem Angebot', () {
      const ausDemStand = 'Aus dem Stand zum 31.12. – Summe deiner Girokonten';
      const nichtLautBank = 'Summe deiner Konten zum 31.12.2027 – nicht ganz laut Bank';
      Finder band() => find.widgetWithText(
            Hinweisband,
            'Summe deiner Konten übernehmen: ${euro(31080)} (Visa rechnerisch, ohne Stand '
            'laut Bank zum 31.12.2027)',
          );

      void hilfetext(String erwartet) {
        for (final text in [ausDemStand, nichtLautBank]) {
          expect(find.text(text), text == erwartet ? findsOneWidget : findsNothing, reason: text);
        }
      }

      testWidgets('folgt dem Feld: übernommen, anders getippt, von Hand die Summe getippt',
          (tester) async {
        final db = await starteApp(
          tester,
          uhr: _uhr08012028,
          vorbereiten: (db) => _jahr2027(db, visaAbgleich: false),
        );
        await _oeffneAbschluss(tester);
        expect(band(), findsOneWidget);
        hilfetext(ausDemStand);

        await _tippe(tester, find.descendant(of: band(), matching: find.text('Übernehmen')));
        expect(_text(tester, 'Laut Auszug'), '31.080,00');
        hilfetext(nichtLautBank);

        // Ein Cent daneben ist nicht mehr die Summe der Konten.
        await _eintragen(tester, 'Laut Auszug', '31.080,01');
        hilfetext(ausDemStand);
        await _eintragen(tester, 'Laut Auszug', '31.079,99');
        hilfetext(ausDemStand);
        await _eintragen(tester, 'Laut Auszug', '');
        hilfetext(ausDemStand);

        // Von Hand getippt zählt wie übernommen – auch für die Quelle.
        await _eintragen(tester, 'Laut Auszug', '31080');
        hilfetext(nichtLautBank);
        expect(band(), findsOneWidget);

        await _tippe(tester, _abschliessen);
        final z = (await _zeile(tester, db, 2027))!;
        expect((z.kontostandIst, z.kontostandQuelle), (31080.0, kontostandQuelleKonten));
        await beendeApp(tester);
      });

      testWidgets('nach dem Übernehmen ein anderer Betrag: der bisherige Text, keine Quelle',
          (tester) async {
        final db = await starteApp(
          tester,
          uhr: _uhr08012028,
          vorbereiten: (db) => _jahr2027(db, visaAbgleich: false),
        );
        await _oeffneAbschluss(tester);
        await _tippe(tester, find.descendant(of: band(), matching: find.text('Übernehmen')));
        hilfetext(nichtLautBank);

        await _eintragen(tester, 'Laut Auszug', '31.000');
        hilfetext(ausDemStand);

        await _tippe(tester, _abschliessen);
        final z = (await _zeile(tester, db, 2027))!;
        expect((z.kontostandIst, z.kontostandQuelle), (31000.0, null));
        await beendeApp(tester);
      });

      for (final (fall, uhr, visaAbgleich, erwartet) in [
        (
          'Summe ganz laut Bank',
          _uhr08012028,
          true,
          'Summe deiner Konten laut Bank zum 31.12.2027',
        ),
        ('vor dem Jahresende', () => DateTime(2027, 12, 20, 10), false, ausDemStand),
      ]) {
        testWidgets('ohne Angebot ($fall) nie, auch nicht mit der Summe im Feld',
            (tester) async {
          await starteApp(
            tester,
            uhr: uhr,
            vorbereiten: (db) => _jahr2027(db, visaAbgleich: visaAbgleich),
          );
          await _oeffneAbschluss(tester);
          expect(find.textContaining('Summe deiner Konten übernehmen'), findsNothing);
          expect(find.text(erwartet), findsOneWidget);

          for (final betrag in ['31.080', '31.100', '18.000']) {
            await _eintragen(tester, 'Laut Auszug', betrag);
            expect(find.text(erwartet), findsOneWidget, reason: betrag);
            expect(find.textContaining('nicht ganz laut Bank'), findsNothing, reason: betrag);
          }
          await beendeApp(tester);
        });
      }
    });

    testWidgets('ein von Hand geänderter Anfangssaldo 2028 bleibt beim Übernehmen stehen',
        (tester) async {
      await starteApp(
        tester,
        uhr: _uhr08012028,
        vorbereiten: (db) => _jahr2027(db, visaAbgleich: false),
      );
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Anfangssaldo 2028', '30.000');
      await _tippe(tester, find.widgetWithText(TextButton, 'Übernehmen'));

      expect(_text(tester, 'Laut Auszug'), '31.080,00');
      expect(_text(tester, 'Anfangssaldo 2028'), '30.000');
      await beendeApp(tester);
    });

    testWidgets('vor dem Jahresende gibt es kein Angebot', (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 12, 20, 10),
        vorbereiten: (db) => _jahr2027(db, visaAbgleich: false),
      );
      await _oeffneAbschluss(tester);

      expect(find.textContaining('Summe deiner Konten übernehmen'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Übernehmen'), findsNothing);
      expect(find.text('Kontostand 31.12.2027 – alle Konten'), findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '18.000,00');
      expect(_text(tester, 'Anfangssaldo 2028'), '18.000,00');
      await beendeApp(tester);
    });

    testWidgets('fehlt einem Konto der Anfangsstand, nennt ein Band es mit „Konten öffnen“',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr08012028,
        vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '2027');
          await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
          await _giro(db, 2000, _tag(2027, 1, 1));
          await _konto(db, 'Tagesgeld', kontoartTagesgeld, null);
        },
      );
      await _oeffneAbschluss(tester);

      const text =
          'Für die Summe deiner Konten zum 31.12.2027 fehlt noch der Anfangsstand bei: Tagesgeld.';
      final band = find.widgetWithText(Hinweisband, text);
      expect(band, findsOneWidget);
      expect(
        (tester.widget<Hinweisband>(band).typ, tester.widget<Hinweisband>(band).aktion),
        (StatusTyp.info, 'Konten öffnen'),
      );
      expect(_oben(tester, find.text('Laut Plan')), lessThan(_oben(tester, band)));
      expect(_oben(tester, band), lessThan(_oben(tester, _feld('Laut Auszug'))));
      expect(find.textContaining('Summe deiner Konten übernehmen'), findsNothing);
      // Ohne Anfangsstand fehlt auch der Vergleich mit dem Anfangssaldo.
      expect(find.textContaining('rechnet mit dem Anfangssaldo'), findsNothing);
      expect(find.text('Kontostand 31.12.2027 – alle Konten'), findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '');
      expect(find.text('Trag den Kontostand laut Auszug vom 31.12. ein'), findsOneWidget);

      await _tippe(tester, find.descendant(of: band, matching: find.text('Konten öffnen')));
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      expect(find.text('Konto anlegen'), findsOneWidget);
      expect(await _zeile(tester, db, 2027), isNull);
      await beendeApp(tester);
    });

    testWidgets('weicht der Anfangssaldo ab, öffnet das Warnband den vorbelegten Dialog',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
          await _giro(db, 2000, _tag(2026, 1, 1));
          await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, am: _tag(2026, 1, 1));
        },
      );
      await _oeffneAbschluss(tester);

      final text = '„Laut Plan“ rechnet mit dem Anfangssaldo ${euro(2000)}, deine Konten standen '
          'am 01.01.2026 bei ${euro(12000)}. Passe den Anfangssaldo an, bevor du abschließt.';
      final band = find.widgetWithText(Hinweisband, text);
      expect(band, findsOneWidget);
      expect(
        (tester.widget<Hinweisband>(band).typ, tester.widget<Hinweisband>(band).aktion),
        (StatusTyp.warnung, 'Anfangssaldo anpassen …'),
      );
      // Oben bei den Hinweisen, vor den Einnahmen und Ausgaben.
      expect(_oben(tester, band), lessThan(_oben(tester, find.text('Einnahmen und Ausgaben'))));
      // Zum 31.12.2026 steht keine Summe laut Bank fest: das Angebot mit beiden Konten.
      expect(
        find.widgetWithText(
          Hinweisband,
          'Summe deiner Konten übernehmen: ${euro(12000)} (Giro und Tagesgeld rechnerisch, '
              'ohne Stand laut Bank zum 31.12.2026)',
        ),
        findsOneWidget,
      );
      expect(_wertLautPlan(tester), euro(2000));
      expect(_text(tester, 'Anfangssaldo 2027'), '2.000,00');
      // Gesperrt ist nichts.
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNotNull);

      final anpassen = find.text('Anfangssaldo anpassen …');
      await _tippe(tester, find.descendant(of: band, matching: anpassen));
      final dialog = find.byType(AnfangssaldoDialog);
      expect(dialog, findsOneWidget);
      final feld = find.descendant(of: dialog, matching: find.byType(TextFormField));
      expect(tester.widget<TextFormField>(feld).controller!.text, '12.000,00');
      // Erst „Speichern“ schreibt.
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '2000');
      await _tippe(
        tester,
        find.descendant(of: dialog, matching: find.widgetWithText(FilledButton, 'Speichern')),
      );

      expect(dialog, findsNothing);
      expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '12000.0');
      expect(find.textContaining('rechnet mit dem Anfangssaldo'), findsNothing);
      expect(_wertLautPlan(tester), euro(12000));
      expect(_text(tester, 'Anfangssaldo 2027'), '12.000,00');
      await beendeApp(tester);
    });

    testWidgets('das Warnband geht nur, wenn der gespeicherte Anfangssaldo zur Summe passt',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
          await _giro(db, 2000, _tag(2026, 1, 1));
          await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, am: _tag(2026, 1, 1));
        },
      );
      await _oeffneAbschluss(tester);
      String text(double anfangssaldo) => '„Laut Plan“ rechnet mit dem Anfangssaldo '
          '${euro(anfangssaldo)}, deine Konten standen am 01.01.2026 bei ${euro(12000)}. Passe '
          'den Anfangssaldo an, bevor du abschließt.';
      final dialog = find.byType(AnfangssaldoDialog);
      Finder imAnfangssaldo(Finder f) => find.descendant(of: dialog, matching: f);

      // Abbrechen ändert nichts: Das Band bleibt.
      await _tippe(tester, find.text('Anfangssaldo anpassen …'));
      await _tippe(tester, imAnfangssaldo(find.text('Abbrechen')));
      expect(dialog, findsNothing);
      expect(find.widgetWithText(Hinweisband, text(2000)), findsOneWidget);
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '2000');

      // Ein anderer Betrag passt auch nicht: Das Band nennt ihn.
      await _tippe(tester, find.text('Anfangssaldo anpassen …'));
      await tester.enterText(imAnfangssaldo(find.byType(TextFormField)), '5.000');
      await _tippe(tester, imAnfangssaldo(find.widgetWithText(FilledButton, 'Speichern')));
      expect(dialog, findsNothing);
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '5000.0');
      expect(find.widgetWithText(Hinweisband, text(2000)), findsNothing);
      expect(find.widgetWithText(Hinweisband, text(5000)), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('während die Konten neu laden, übernimmt das Angebot nichts', (tester) async {
      Stream<List<KontoZeile>>? kontenStrom;
      final kontenNeu = StreamController<List<KontoZeile>>.broadcast();
      addTearDown(kontenNeu.close);
      await starteApp(
        tester,
        uhr: _uhr08012028,
        vorbereiten: (db) => _jahr2027(db, visaAbgleich: false),
        ueberschreiben: [
          kontenProvider.overrideWith(
              (ref) => kontenStrom ?? ref.watch(kontenRepositoryProvider).beobachteKonten()),
        ],
      );
      await _oeffneAbschluss(tester);
      final band = find.widgetWithText(Hinweisband, 'Summe deiner Konten übernehmen: '
          '${euro(31080)} (Visa rechnerisch, ohne Stand laut Bank zum 31.12.2027)');
      VoidCallback? aktion() => tester.widget<Hinweisband>(band).onAktion;
      expect(aktion(), isNotNull);

      final container =
          ProviderScope.containerOf(tester.element(find.byType(JahrAbschliessenDialog)));
      final bisher = container.read(kontenProvider).requireValue;
      kontenStrom = kontenNeu.stream;
      container.invalidate(kontenProvider);
      await tester.pump();
      expect(band, findsOneWidget);
      expect(aktion(), isNull);
      expect(_text(tester, 'Laut Auszug'), '18.000,00');

      kontenNeu.add(bisher);
      await tester.pumpAndSettle();
      expect(aktion(), isNotNull);
      await beendeApp(tester);
    });

    testWidgets('im kleinsten Fenster laufen Bänder und Titel nicht über', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
          await _giro(db, 2000, _tag(2026, 1, 1));
          await _konto(db, 'Tagesgeld mit einem sehr langen Namen für die Kontenliste',
              kontoartTagesgeld, 10000, am: _tag(2026, 1, 1));
        },
      );
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);

      expect(find.textContaining('rechnet mit dem Anfangssaldo'), findsOneWidget);
      expect(find.textContaining('Summe deiner Konten übernehmen'), findsOneWidget);
      // Ein Überlauf ließe den Test scheitern – auch ganz unten im Dialog.
      await tester.ensureVisible(find.text('Neues Jahr 2027'));
      await tester.pumpAndSettle();
      await beendeApp(tester);
    });
  });

  group('Aus dem Ist neu berechnen mit geführten Konten', () {
    /// Das archivierte Jahr 2026 ohne Kontostand laut Auszug; das Giro beginnt
    /// am 01.01.2026, mit [abgleich] hat es zum 31.12.2026 einen Stand laut
    /// Bank von 2.480,30. Mit [stand] gibt es einen Stand zum 31.12.2026 mit
    /// einem anderen Kontostand (2.000) und den Haken dazu.
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      bool abgleich = true,
      double? kontostand,
      bool stand = false,
    }) =>
        starteApp(
          tester,
          uhr: _uhr14022027,
          vorbereiten: (db) async {
            final giro = await _giro(db, 2000, _tag(2026, 1, 1));
            await _neunMonateBuchungen(db);
            if (abgleich) await _abgleich(db, giro, _tag(2026, 12, 31), 2480.30);
            if (stand) {
              await VermoegenRepository(db).speichereStand(
                monat: _tag(2026, 12, 31),
                vermoegen: 71900,
                schulden: 11320.15,
                kontostand: 2000,
              );
            }
            await db.into(db.jahre).insert(JahreCompanion.insert(
                  jahr: const Value(2026),
                  einnahmen: 58200,
                  ausgaben: 51900,
                  gesamtvermoegen: 71480,
                  schulden: 11402.30,
                  quelle: const Value('plan'),
                  kontostandIst: Value(kontostand),
                  abgeschlossenAm: Value(_tag(2027, 1, 10)),
                ));
          },
        );

    Future<void> oeffne(WidgetTester tester, AppDatenbank db) async {
      final zeile = (await _zeile(tester, db, 2026))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
    }

    Finder inTabelle(String text) =>
        find.descendant(of: find.byType(Table), matching: find.text(text));

    testWidgets('ein leerer Kontostand kommt aus den Konten – letzte Zeile, ohne Haken',
        (tester) async {
      final db = await starte(tester);
      await oeffne(tester, db);

      final bezeichnung = inTabelle('Kontostand laut Auszug');
      expect(bezeichnung, findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      final hoehe = tester.getCenter(bezeichnung).dy;
      expect(tester.getCenter(inTabelle(euro(2480.30))).dy, hoehe);
      // Bisher stand kein Kontostand da.
      final striche = inTabelle('–');
      expect(
        [for (var i = 0; i < striche.evaluate().length; i++) tester.getCenter(striche.at(i)).dy],
        contains(hoehe),
      );
      // Die letzte Zeile der Tabelle.
      expect(hoehe, greaterThan(tester.getCenter(inTabelle('Monate mit Ist-Daten')).dy));
      expect(find.text('Die Werte stimmen schon mit dem Ist überein.'), findsNothing);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.kontostandIst, z.kontostandQuelle), (2480.30, kontostandQuelleKonten));
      await beendeApp(tester);
    });

    for (final haken in [true, false]) {
      testWidgets(
          'mit Stand zum 31.12., Haken ${haken ? 'an' : 'aus'}: Kontostand aus den Konten',
          (tester) async {
        final db = await starte(tester, stand: true);
        await oeffne(tester, db);

        final kasten = find.byType(CheckboxListTile);
        expect(kasten, findsOneWidget);
        expect(tester.widget<CheckboxListTile>(kasten).value, isTrue);
        if (!haken) await _tippe(tester, kasten);
        expect(tester.widget<CheckboxListTile>(kasten).value, haken);
        expect(inTabelle('Gesamtvermögen'), haken ? findsOneWidget : findsNothing);
        expect(inTabelle('Kontostand laut Auszug'), findsOneWidget);
        expect(inTabelle(euro(2480.30)), findsOneWidget);
        // Nicht der Kontostand aus dem Stand zum 31.12.
        expect(inTabelle(euro(2000)), findsNothing);

        await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
        final z = (await _zeile(tester, db, 2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2480.30, kontostandQuelleKonten));
        expect(z.gesamtvermoegen, haken ? 71900 : 71480);
        await beendeApp(tester);
      });
    }

    for (final (abgleich, kontostand) in [(false, null), (true, 2500.0)]) {
      testWidgets(
          '${abgleich ? 'mit Kontostand' : 'ohne Summe laut Bank'} kommt keiner aus den Konten',
          (tester) async {
        final db = await starte(tester, abgleich: abgleich, kontostand: kontostand);
        await oeffne(tester, db);
        expect(inTabelle('Kontostand laut Auszug'), findsNothing);

        await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
        final z = (await _zeile(tester, db, 2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (kontostand, null));
        await beendeApp(tester);
      });
    }

    for (final konten in [true, false]) {
      testWidgets(
          'während die ${konten ? 'Konten' : 'Abgleiche'} neu laden, ist „Übernehmen“ gesperrt',
          (tester) async {
        Stream<List<KontoZeile>>? kontenStrom;
        Stream<List<KontoabgleichZeile>>? abgleicheStrom;
        final kontenNeu = StreamController<List<KontoZeile>>.broadcast();
        final abgleicheNeu = StreamController<List<KontoabgleichZeile>>.broadcast();
        addTearDown(kontenNeu.close);
        addTearDown(abgleicheNeu.close);
        final db = await starteApp(
          tester,
          uhr: _uhr14022027,
          ueberschreiben: [
            kontenProvider.overrideWith((ref) =>
                kontenStrom ?? ref.watch(kontenRepositoryProvider).beobachteKonten()),
            kontoabgleicheProvider.overrideWith((ref) =>
                abgleicheStrom ?? ref.watch(kontoabgleicheRepositoryProvider).beobachteAbgleiche()),
          ],
          vorbereiten: (db) async {
            final giro = await _giro(db, 2000, _tag(2026, 1, 1));
            await _neunMonateBuchungen(db);
            await _abgleich(db, giro, _tag(2026, 12, 31), 2480.30);
            await db.into(db.jahre).insert(JahreCompanion.insert(
                  jahr: const Value(2026),
                  einnahmen: 1,
                  ausgaben: 2,
                  gesamtvermoegen: 3,
                  schulden: 4,
                ));
          },
        );
        await oeffne(tester, db);
        VoidCallback? knopf() =>
            tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed;
        expect(knopf(), isNotNull);

        final container =
            ProviderScope.containerOf(tester.element(find.byType(JahrNeuBerechnenDialog)));
        final bisherKonten = container.read(kontenProvider).requireValue;
        final bisherAbgleiche = container.read(kontoabgleicheProvider).requireValue;
        if (konten) {
          kontenStrom = kontenNeu.stream;
          container.invalidate(kontenProvider);
        } else {
          abgleicheStrom = abgleicheNeu.stream;
          container.invalidate(kontoabgleicheProvider);
        }
        await tester.pump();
        expect(knopf(), isNull);
        // Auch mit dem alten Wert bleibt die Zeile, übernommen wird aber nichts.
        expect(inTabelle('Kontostand laut Auszug'), findsOneWidget);

        if (konten) {
          kontenNeu.add(bisherKonten);
        } else {
          abgleicheNeu.add(bisherAbgleiche);
        }
        await tester.pumpAndSettle();
        expect(knopf(), isNotNull);

        // Ein Fehler sperrt ebenso – und steht da, statt den Knopf still zu sperren.
        expect(find.textContaining('kaputt'), findsNothing);
        if (konten) {
          kontenNeu.addError(StateError('kaputt'));
        } else {
          abgleicheNeu.addError(StateError('kaputt'));
        }
        await tester.pumpAndSettle();
        expect(knopf(), isNull);
        expect(
          find.text('Das Ist für 2026 konnte nicht berechnet werden: Bad state: kaputt'),
          findsOneWidget,
        );
        await beendeApp(tester);
      });
    }
  });
}
