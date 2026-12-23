import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/abrechnung_dialog.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneJahresplan(WidgetTester tester) async {
  await tester.tap(find.text('Jahresplan'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Die Abrechnungen stehen unter den Tabellen – erst hinrollen, dann tippen.
Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _vorschau(WidgetTester tester, {String chip = '2027 · Vorschau'}) async {
  await tester.tap(find.text(chip));
  await tester.pumpAndSettle();
}

Future<void> _abrechnung(AppDatenbank db, String name, DateTime faelligAm, double betrag) =>
    db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
          name: name,
          faelligAm: Value(faelligAm),
          betrag: betrag,
        ));

const _satzOhneAbrechnung = 'Für 2027 ist noch kein einmaliger Posten geplant.';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Die Tabelle „Ist“, erkannt an ihrem Hinweis: „Ist“ heißt auch eine Spalte
/// der einmaligen Posten.
final _tabelleIst = find.text('Haushaltsbuch und Zahlungen auf Verträge und Kredite');

/// Der 10.02.2027: Der Januar ist vorbei, 2027 ist das Planjahr.
DateTime _imFebruar() => DateTime(2027, 2, 10, 8);

/// Das Konto aus der Umstellung als „Giro“ mit [stand] als Anfangsstand am
/// [am] (vorgegeben 01.01.2027).
Future<int> _giro(AppDatenbank db, {double stand = 2000, DateTime? am}) async {
  final id = (await (db.select(db.konten)..where((k) => k.bestand.equals(true))).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(id))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: Value(stand),
    anfangsstandAm: Value(am ?? _tag(2027, 1, 1)),
  ));
  return id;
}

/// Ein weiteres Konto, hinten angehängt wie in der Kontenliste; ohne [stand]
/// ohne Anfangsstand.
Future<int> _konto(
  AppDatenbank db,
  String name,
  String art,
  double? stand, {
  DateTime? am,
  DateTime? geschlossenAm,
}) async {
  final bisher = await db.select(db.konten).get();
  return db.into(db.konten).insert(KontenCompanion.insert(
        name: name,
        art: art,
        anfangsstand: Value(stand),
        anfangsstandAm: Value(stand == null ? null : am ?? _tag(2027, 1, 1)),
        geschlossenAm: Value(geschlossenAm),
        position: Value(bisher.length + 1),
      ));
}

/// Giro 2.000, Haushaltskonto 500, Visa −300 und Tagesgeld 10.000, alle mit
/// Anfangsstand am [am] (vorgegeben 01.01.2027).
Future<({int giro, int haushalt, int visa, int tagesgeld})> _vierKonten(
  AppDatenbank db, {
  DateTime? am,
  double giroStand = 2000,
}) async =>
    (
      giro: await _giro(db, stand: giroStand, am: am),
      haushalt: await _konto(db, 'Haushaltskonto', kontoartGemeinschaftskonto, 500, am: am),
      visa: await _konto(db, 'Visa', kontoartKreditkarte, -300, am: am),
      tagesgeld: await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, am: am),
    );

Future<void> _ausgabe(
  AppDatenbank db,
  String name,
  String kategorie,
  double betrag, {
  int? zielkontoId,
}) =>
    db.into(db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: name,
          kategorie: kategorie,
          art: 'Fix',
          betrag: betrag,
          intervall: 'monatlich',
          zielkontoId: Value(zielkontoId),
        ));

/// Der Plan des Beispiels: Gehalt 4.000, Miete 1.200, Lebensmittel 700,
/// Sonstiges 500 und die Sparrate 300 mit dem Zielkonto [sparkonto].
Future<void> _haushalt(AppDatenbank db, {required int? sparkonto}) async {
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 4000,
        intervall: 'monatlich',
      ));
  await _ausgabe(db, 'Miete', 'Wohnen', 1200);
  await _ausgabe(db, 'Lebensmittel', 'Lebensmittel', 700);
  await _ausgabe(db, 'Sonstiges', 'Sonstiges', 500);
  await _ausgabe(db, 'Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: sparkonto);
}

Future<void> _buchung(
  AppDatenbank db,
  int kontoId,
  DateTime datum,
  String typ,
  double betrag, {
  String kategorie = 'Sonstiges',
  int? gegenkonto,
}) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: typ,
          kategorie: typ.startsWith('Umbuchung') ? buchungskategorieUmbuchung : kategorie,
          typ: typ,
          betrag: betrag,
          kontoId: Value(kontoId),
          gegenkontoId: Value(gegenkonto),
        ));

/// Der Januar 2027 nach Plan: Gehalt aufs Giro; vom Giro Miete, Haushaltsgeld
/// aufs Haushaltskonto, die Sparrate aufs Tagesgeld, der Visa-Ausgleich und
/// Sonstiges 200; Lebensmittel vom Haushaltskonto, Sonstiges 300 mit der Visa.
Future<void> _januarNachPlan(
  AppDatenbank db,
  ({int giro, int haushalt, int visa, int tagesgeld}) k,
) async {
  DateTime am(int t) => _tag(2027, 1, t);
  await _buchung(db, k.giro, am(1), buchungstypEinnahme, 4000, kategorie: 'Gehalt');
  await _buchung(db, k.giro, am(2), buchungstypAusgabe, 1200, kategorie: 'Wohnen');
  await _buchung(db, k.giro, am(3), buchungstypUmbuchungAbgang, 800, gegenkonto: k.haushalt);
  await _buchung(db, k.haushalt, am(3), buchungstypUmbuchungZugang, 800, gegenkonto: k.giro);
  await _buchung(db, k.giro, am(3), buchungstypAusgabe, 300,
      kategorie: 'Sparen & Vorsorge', gegenkonto: k.tagesgeld);
  await _buchung(db, k.tagesgeld, am(4), buchungstypUmbuchungZugang, 300, gegenkonto: k.giro);
  await _buchung(db, k.haushalt, am(10), buchungstypAusgabe, 700, kategorie: 'Lebensmittel');
  await _buchung(db, k.visa, am(12), buchungstypAusgabe, 300);
  await _buchung(db, k.giro, am(15), buchungstypAusgabe, 200);
  await _buchung(db, k.giro, am(20), buchungstypUmbuchungAbgang, 300, gegenkonto: k.visa);
  await _buchung(db, k.visa, am(20), buchungstypUmbuchungZugang, 300, gegenkonto: k.giro);
}

/// Der Beispielhaushalt am 10.02.2027: vier Konten ab 01.01.2027 (Summe laut
/// Bank 12.200), die Sparrate aufs Tagesgeld, ein Januar nach Plan; der
/// Anfangssaldo steht noch auf 2.000.
Future<void> _beispiel(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
  final konten = await _vierKonten(db);
  await _haushalt(db, sparkonto: konten.tagesgeld);
  await _januarNachPlan(db, konten);
}

/// Der Tooltip am Positionsnamen [name]; `null` ohne Tooltip.
String? _erklaerung(WidgetTester tester, String name) {
  final tooltip = find.ancestor(of: find.text(name), matching: find.byType(Tooltip));
  return tooltip.evaluate().isEmpty ? null : tester.widget<Tooltip>(tooltip).message;
}

/// Der gespeicherte Anfangssaldo.
Future<String?> _anfangssaldo(WidgetTester tester, AppDatenbank db) async {
  final zeile = await tester.runAsync(() => (db.select(db.einstellungen)
        ..where((e) => e.schluessel.equals(Einstellung.anfangssaldo.schluessel)))
      .getSingleOrNull());
  return zeile?.wert;
}

/// Oberkante des Texts [text].
double _oben(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

const _abweichungLautBank = 'Der Anfangssaldo 2027 (2.000,00\u00A0€) weicht von der Summe '
    'deiner Konten am 01.01.2027 ab: 12.200,00\u00A0€ (laut Bank).';
const _kontostandErklaerung =
    'Summe deiner Konten laut Plan: Anfangssaldo plus Saldo plus Ausgaben auf eigene Konten.';
const _eigeneErklaerung = 'Geplante Ausgaben mit Zielkonto (z. B. Sparrate aufs Tagesgeld). '
    'Sie zählen im Saldo und in der Sparquote als Ausgabe, bleiben aber auf deinen Konten: '
    'Der Kontostand sinkt um sie nicht.';
const _restsatzJuni = 'Bis Ende Juni weicht die Summe deiner Konten um '
    '-4.000,00\u00A0€ von dem ab, was das Haushaltsbuch erwarten lässt. Das sind meist '
    'Umbuchungen auf oder von Konten, die die App nicht führt (etwa ein Depot), Umbuchungen '
    'ohne Gegenbuchung oder Sparbuchungen ohne Gegenkonto im Haushaltsbuch. Der Plan kennt '
    'diese Bewegungen nicht.';

void main() {
  testWidgets('zeigt Kennzahlen und Monatswerte der Finanzmappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 2.500,00'), findsOneWidget);
    // Jahreswerte des Blatts Jahresplan (Spalte „Summe Jahr“).
    expect(find.textContaining('82.670,32'), findsOneWidget); // Einnahmen
    expect(find.textContaining('50.722,92'), findsOneWidget); // Ausgaben gesamt
    expect(find.textContaining('31.705,15'), findsOneWidget); // Saldo (Testfall 11)
    expect(find.textContaining('34.205,15'), findsOneWidget); // Kontostand 31.12. (Testfall 12)
    expect(find.text('Sparquote 38,4\u00A0%'), findsOneWidget);

    // Plan: Einnahmen Januar bis Juni 7.114 €, danach ohne den befristeten Nebenjob.
    expect(find.text('7.114'), findsNWidgets(6));
    expect(find.text('6.664'), findsNWidgets(6));
    // Verträge: ab April mit dem Fitnessstudio.
    expect(find.text('313'), findsNWidgets(3));
    expect(find.text('342'), findsNWidgets(9));
    // Die Nebenkosten-Nachzahlung zählt im November und in der Jahresspalte.
    expect(find.text('-242'), findsNWidgets(2));
    // Kontostand im Dezember und in der Jahresspalte.
    expect(find.text('34.205'), findsNWidgets(2));

    // Ist: Oktober und November aus dem Haushaltsbuch.
    expect(find.text('5.359'), findsNWidgets(2));
    expect(find.text('10.718'), findsOneWidget);
    // Abweichung: im November 793 € mehr ausgegeben als geplant.
    expect(find.text('793'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Tabelle „Ist“ zeigt die Abweichung der Einnahmen mit Erklärung',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    // Zwischen „Ist-Saldo“ und „Abweichung Ausgaben“.
    double oben(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(oben('Ist-Saldo'), lessThan(oben('Abweichung Einnahmen')));
    expect(oben('Abweichung Einnahmen'), lessThan(oben('Abweichung Ausgaben')));

    // Oktober und November je 5.359 € statt 6.664,19 €; im Jahr die Summe der
    // ungerundeten Monatswerte.
    final monate = find.text('-1.305');
    expect(monate, findsNWidgets(2));
    final jahr = find.text('-2.610');
    expect(jahr, findsOneWidget);
    for (final e in [...monate.evaluate(), ...jahr.evaluate()]) {
      expect((e.widget as Text).style?.color, AppFarben.statusKritisch);
    }

    const einnahmen = 'Ist-Einnahmen minus geplante Einnahmen, nur in Monaten mit Buchungen '
        '(ohne Umbuchungen). Weniger als geplant steht in Rot. Jährliche Beträge sind im Plan '
        'auf alle Monate verteilt. Ein Guthaben vom Versorger zählt im Ist als Einnahme, im '
        'Plan unter „Einmalige Posten“. Der laufende Monat ist erst vollständig, wenn alle '
        'Eingänge gebucht sind.';
    const ausgaben = 'Ist-Ausgaben minus geplante Ausgaben gesamt, nur in Monaten mit '
        'Buchungen (ohne Umbuchungen). Mehr als geplant steht in Rot. Eine Nachzahlung zählt '
        'im Ist als Ausgabe, im Plan unter „Einmalige Posten“ – hier steht sie deshalb als '
        'Mehrausgabe.';
    // Die beiden Abweichungen erklären sich am Namen.
    for (final (name, erklaerung) in [
      ('Abweichung Einnahmen', einnahmen),
      ('Abweichung Ausgaben', ausgaben),
    ]) {
      final tooltip = tester.widget<Tooltip>(
        find.ancestor(of: find.text(name), matching: find.byType(Tooltip)),
      );
      expect(tooltip.message, erklaerung);
      expect(tooltip.constraints?.maxWidth, 320);
    }
    // Ohne Konto mit Anfangsstand und ohne Zielkonto auch „Kontostand“ nicht,
    // und eine Zeile „Auf eigene Konten“ gibt es nicht.
    for (final name in ['Ist-Einnahmen', 'Ist-Ausgaben', 'Ist-Saldo', 'Einnahmen', 'Kontostand']) {
      expect(
        find.ancestor(of: find.text(name).first, matching: find.byType(Tooltip)),
        findsNothing,
        reason: name,
      );
    }
    expect(find.text('Auf eigene Konten'), findsNothing);
    expect(find.text('Kontostand (Prognose)'), findsNothing);

    final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await maus.addPointer(location: Offset.zero);
    addTearDown(maus.removePointer);
    for (final (name, erklaerung) in [
      ('Abweichung Einnahmen', einnahmen),
      ('Abweichung Ausgaben', ausgaben),
    ]) {
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await maus.moveTo(tester.getCenter(find.text(name)));
      await tester.pumpAndSettle();
      expect(find.text(erklaerung), findsOneWidget, reason: name);
      expect(tester.getSize(find.text(erklaerung)).width, lessThanOrEqualTo(320), reason: name);
      await maus.moveTo(Offset.zero);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.text(erklaerung), findsNothing, reason: name);
    }
    await beendeApp(tester);
  });

  testWidgets('die Vorschau aufs Folgejahr hat keine Tabelle „Ist“', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);
    expect(find.text('Abweichung Einnahmen'), findsOneWidget);
    await _vorschau(tester);
    expect(_tabelleIst, findsNothing);
    expect(find.text('Abweichung Einnahmen'), findsNothing);
    expect(find.text('Abweichung Ausgaben'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine Abweichung der Einnahmen, die gerundet 0 ist, steht als „–“ ohne Rot',
      (tester) async {
    await starteApp(
      tester,
      vorbereiten: (db) async {
        await ladeMappe(db);
        // Im Oktober fehlen dann nur noch 0,19 € zu den geplanten Einnahmen.
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 10, 20),
              beschreibung: 'Nachzahlung',
              kategorie: 'Sonstiges',
              typ: buchungstypEinnahme,
              betrag: 1305,
            ));
      },
    );
    await _oeffneJahresplan(tester);

    final name = find.text('Abweichung Einnahmen');
    await tester.ensureVisible(name);
    await tester.pumpAndSettle();
    final hoehe = tester.getCenter(name).dy;
    final striche = [
      for (final e in find.text('–').evaluate())
        if ((tester.getCenter(find.byWidget(e.widget)).dy - hoehe).abs() < 1) e.widget as Text,
    ];
    // Oktober; die Monate ohne Buchungen bleiben leer.
    expect(striche, hasLength(1));
    expect(striche.single.style?.color, AppFarben.textPrimaer);
    // November weiter -1.305, das Jahr -1.305,39.
    final rot = find.text('-1.305');
    expect(rot, findsNWidgets(2));
    for (final e in rot.evaluate()) {
      expect((e.widget as Text).style?.color, AppFarben.statusKritisch);
    }
    await beendeApp(tester);
  });

  testWidgets('ein neuer einmaliger Posten zählt im Monat seiner Fälligkeit', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    await _tippe(tester, find.text('Neuer einmaliger Posten'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    // Februar ist einer der Monate, die die Formel der Mappe übergeht.
    await tester.enterText(_feld('Bezeichnung'), 'Autoreparatur');
    await tester.enterText(_feld('Geplanter Betrag'), '300');
    await tester.enterText(_feld('Fällig am'), '15.02.2026');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Autoreparatur'), findsOneWidget);
    expect(find.text('-300'), findsOneWidget);
    // 300 € weniger am Jahresende als die 34.205,15 € der Mappe.
    expect(find.textContaining('33.905,15'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Guthaben erhöht den Saldo; abgewählt zählt es nicht', (tester) async {
    await starteApp(tester);
    await _oeffneJahresplan(tester);
    expect(find.text('Noch keine einmaligen Posten erfasst.'), findsOneWidget);

    await _tippe(tester, find.text('Neuer einmaliger Posten'));
    await tester.enterText(_feld('Bezeichnung'), 'Steuererstattung');
    await tester.enterText(_feld('Geplanter Betrag'), '420');
    await tester.enterText(_feld('Fällig am'), '30.06.2026');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Einnahme / Guthaben').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.textContaining('+420,00'), findsOneWidget);
    // Juni, Saldo, Kontostand ab Juni und die Jahresspalten.
    expect(find.text('420'), findsWidgets);
    expect(find.text('Ja'), findsOneWidget);

    await _tippe(tester, find.text('Steuererstattung'));
    expect(find.text('Einmaligen Posten bearbeiten'), findsOneWidget);
    await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Im Plan berücksichtigen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nein').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Nein'), findsOneWidget);
    expect(find.text('420'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('der Anfangssaldo verschiebt den Kontostand aller Monate', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);

    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('am 01.01.2026'), findsOneWidget);
    await tester.enterText(_feld('Anfangssaldo'), '3.500');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Anfangssaldo 3.500,00'), findsOneWidget);
    // 1.000 € mehr als die 34.205,15 € der Mappe.
    expect(find.textContaining('35.205,15'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Daten bleibt der Plan leer und der Kontostand beim Anfangssaldo',
      (tester) async {
    await starteApp(tester);
    await _oeffneJahresplan(tester);

    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('Sparquote 0,0\u00A0%'), findsOneWidget);
    // Kein Monatswert: überall der Strich wie in der Mappe.
    expect(find.text('–'), findsWidgets);
    expect(find.text('Noch keine einmaligen Posten erfasst.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Enter speichert den Anfangssaldo genau einmal', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneJahresplan(tester);
    await tester.tap(find.text('Anfangssaldo ändern'));
    await tester.pumpAndSettle();

    await tester.enterText(_feld('Anfangssaldo'), '3.500');
    // Zweimal Enter ohne Bild dazwischen: Ein zweites Schließen träfe sonst
    // die Seite hinter dem Dialog.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Anfangssaldo ändern'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 3.500,00'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Vorschau auf das Folgejahr', () {
    testWidgets('(1) die Jahreswahl bietet Planjahr und Vorschau an', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);

      expect(find.text('2026 · Planjahr'), findsOneWidget);
      expect(find.text('2027 · Vorschau'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('(2) die Vorschau rechnet 2027 ab dem Kontostand des Plans 2026', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);

      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.textContaining('Anfangssaldo 34.205,15'), findsOneWidget);
      // Die Vorschau rechnet mit den Beträgen, die 2027 gelten.
      expect(find.textContaining('Mit den Beträgen, die dann gelten · Anfangssaldo 34.205,15'),
          findsOneWidget);
      expect(find.byType(Hinweisband), findsOneWidget);
      expect(find.textContaining('Vorschau auf 2027 – beginnt mit dem geplanten Kontostand zum '
          '31.12.2026'), findsOneWidget);
      expect(find.textContaining('rechnet mit den Beträgen, die dann gelten – auch mit schon '
          'erfassten Betragsänderungen; einmalige Posten'), findsOneWidget);
      expect(find.textContaining('Beträgen von heute'), findsNothing);
      // Die Mappe hat Abrechnungen 2027 – kein Satz, dass sie fehlen.
      expect(find.textContaining(_satzOhneAbrechnung), findsNothing);
      expect(find.text('Anfangssaldo ändern'), findsNothing);
      expect(_tabelleIst, findsNothing);
      expect(find.text('Ist-Einnahmen'), findsNothing);
      expect(find.text('Vorschau'), findsWidgets);
      expect(find.text('Vorschau 2027'), findsOneWidget);
      // Der Nebenjob endet 2026: zwölf Monate mit 6.664 €.
      expect(find.text('6.664'), findsNWidgets(12));
      expect(find.text('7.114'), findsNothing);
      // Abrechnungen 2027 im Monat ihrer Fälligkeit: Kaltwasser und Gas im
      // Februar, die Steuererstattung im Juni, Strom im Juli.
      expect(find.text('-299'), findsOneWidget);
      expect(find.text('4.621'), findsOneWidget);
      expect(find.text('112'), findsOneWidget);

      // Die Nebenkostenabrechnung war 2026 fällig, ebenso die Kfz-Steuer.
      expect(find.text('Frühere anzeigen (2, davon 1 überfällig)'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung'), findsNothing);
      await _tippe(tester, find.text('Frühere anzeigen (2, davon 1 überfällig)'));
      expect(find.text('Nebenkostenabrechnung'), findsOneWidget);
      expect(find.text('Frühere ausblenden'), findsOneWidget);
      // Ausblenden ändert keine Summe.
      expect(find.text('-299'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(3) zurück auf das Planjahr zeigt den Plan wie vorher', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);
      await _vorschau(tester, chip: '2026 · Planjahr');

      expect(find.text('Jahresplan 2026'), findsOneWidget);
      expect(find.textContaining('Anfangssaldo 2.500,00'), findsOneWidget);
      expect(find.textContaining('82.670,32'), findsOneWidget);
      expect(find.textContaining('50.722,92'), findsOneWidget);
      expect(find.textContaining('31.705,15'), findsOneWidget);
      expect(find.textContaining('34.205,15'), findsOneWidget);
      expect(find.text('Sparquote 38,4 %'), findsOneWidget);
      expect(find.text('Plan 2026'), findsOneWidget);
      expect(find.text('7.114'), findsNWidgets(6));
      expect(find.text('5.359'), findsNWidgets(2));
      expect(_tabelleIst, findsOneWidget);
      expect(find.text('Anfangssaldo ändern'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      // Die Mappe hat keine Abrechnung vor 2026.
      expect(find.textContaining('Frühere'), findsNothing);
      expect(find.text('Nebenkostenabrechnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(4) Strg+N öffnet auch in der Vorschau „Neuer einmaliger Posten“', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byType(AbrechnungDialog), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('Neuer einmaliger Posten')),
        findsOneWidget,
      );
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(5) ohne Daten sagt das Band, dass für 2027 noch kein einmaliger Posten geplant '
        'ist', (tester) async {
      await starteApp(tester);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);

      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.textContaining('Anfangssaldo 0,00'), findsOneWidget);
      expect(find.textContaining(_satzOhneAbrechnung), findsOneWidget);
      expect(find.text('Noch keine einmaligen Posten erfasst.'), findsOneWidget);

      await _tippe(tester, find.text('Neuer einmaliger Posten'));
      await tester.enterText(_feld('Bezeichnung'), 'Stromabrechnung');
      await tester.enterText(_feld('Geplanter Betrag'), '180');
      await tester.enterText(_feld('Fällig am'), '15.03.2027');
      await tester.tap(find.widgetWithText(DropdownButtonFormField<bool>, 'Art'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Einnahme / Guthaben').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(find.textContaining(_satzOhneAbrechnung), findsNothing);
      expect(find.text('Stromabrechnung'), findsOneWidget);
      // Im März Abrechnung und Saldo, Kontostand von März bis Dezember,
      // dazu die drei Jahreswerte.
      expect(find.text('180'), findsNWidgets(15));
      await beendeApp(tester);
    });

    testWidgets('(6) ein abgeschlossenes Planjahr hat keine Jahreswahl', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 0,
              ausgaben: 0,
              gesamtvermoegen: 0,
              schulden: 0,
            ));
      });
      await _oeffneJahresplan(tester);

      expect(find.text('Jahresplan 2026'), findsOneWidget);
      expect(find.text('2026 · Planjahr'), findsNothing);
      expect(find.text('2027 · Vorschau'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('(7) rückt das Planjahr bei offener Vorschau vor, zeigt der Screen das neue',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneJahresplan(tester);
      await _vorschau(tester);
      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);

      await tester.runAsync(() => db.setzeEinstellung(Einstellung.planjahr, '2027'));
      await tester.pumpAndSettle();

      expect(find.text('Jahresplan 2027'), findsOneWidget);
      expect(find.text('Jahresplan 2027 · Vorschau'), findsNothing);
      expect(find.text('2027 · Planjahr'), findsOneWidget);
      expect(find.text('2028 · Vorschau'), findsOneWidget);
      expect(find.text('Anfangssaldo ändern'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('(9) im Januar: Vorschau ohne Ist, das Dashboard bleibt beim Planjahr',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 1, 5, 8),
        vorbereiten: (db) async {
          await ladeMappe(db);
          // Die Testapp stellt das Planjahr auf das Jahr der Uhr.
          await db.setzeEinstellung(Einstellung.planjahr, '2026');
          await db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2027, 1, 5),
                beschreibung: 'Wocheneinkauf',
                kategorie: 'Lebensmittel',
                typ: 'Ausgabe',
                betrag: 4321,
              ));
        },
      );
      await _oeffneJahresplan(tester);
      expect(find.text('Jahresplan 2026'), findsOneWidget);
      // Die Buchung im Januar 2027 gehört nicht zum Ist 2026.
      expect(find.text('5.359'), findsNWidgets(2));
      expect(find.text('4.321'), findsNothing);

      await _vorschau(tester);
      expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
      expect(_tabelleIst, findsNothing);
      expect(find.text('4.321'), findsNothing);
      expect(find.text('6.664'), findsNWidgets(12));

      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Planjahr 2026'), findsOneWidget);
      expect(find.text('Cashflow 2026 – Plan'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('(10) sind alle Abrechnungen früher, sagt die Tabelle es', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abrechnung(db, 'Heizkostenabrechnung 2024', DateTime.utc(2025, 9, 15), -180);
        await _abrechnung(db, 'Wasserabrechnung 2025', DateTime.utc(2026, 1, 1), 40);
        await _abrechnung(db, 'Nebenkostenabrechnung 2025', DateTime.utc(2026, 11, 14), -240);
      });
      await _oeffneJahresplan(tester);
      // Im Planjahr ist nur die von 2025 früher; fällig am 01.01. zählt zum Jahr.
      expect(find.text('Heizkostenabrechnung 2024'), findsNothing);
      expect(find.text('Wasserabrechnung 2025'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung 2025'), findsOneWidget);
      expect(find.text('Frühere anzeigen (1)'), findsOneWidget);

      await _vorschau(tester);
      expect(find.text('Heizkostenabrechnung 2024'), findsNothing);
      expect(find.text('Wasserabrechnung 2025'), findsNothing);
      expect(find.text('Nebenkostenabrechnung 2025'), findsNothing);
      const keine = 'Keine einmaligen Posten ab 2027 – frühere sind ausgeblendet.';
      expect(find.text(keine), findsOneWidget);
      expect(find.text('Frühere anzeigen (3)'), findsOneWidget);
      expect(find.textContaining(_satzOhneAbrechnung), findsOneWidget);

      await _tippe(tester, find.text('Frühere anzeigen (3)'));
      expect(find.text('Heizkostenabrechnung 2024'), findsOneWidget);
      expect(find.text('Nebenkostenabrechnung 2025'), findsOneWidget);
      expect(find.text(keine), findsNothing);
      expect(find.text('Frühere ausblenden'), findsOneWidget);

      // Eingeblendet bleibt eingeblendet, auch zurück im Planjahr.
      await _vorschau(tester, chip: '2026 · Planjahr');
      expect(find.text('Heizkostenabrechnung 2024'), findsOneWidget);
      expect(find.text('Frühere ausblenden'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Konten und Zielkonto', () {
    testWidgets('Sparrate aufs Tagesgeld: Zeile „Auf eigene Konten“, Band, Prognose und Kennzahl',
        (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: _beispiel);
      await _oeffneJahresplan(tester);

      // Das Band zum Anfangssaldo zwischen Jahreswahl und Kennzahlen.
      final band = find.widgetWithText(Hinweisband, _abweichungLautBank);
      expect(band, findsOneWidget);
      expect(tester.widget<Hinweisband>(band).typ, StatusTyp.info);
      expect(tester.widget<Hinweisband>(band).aktion, 'Summe übernehmen …');
      expect(_oben(tester, '2027 · Planjahr'), lessThan(_oben(tester, _abweichungLautBank)));
      expect(_oben(tester, _abweichungLautBank), lessThan(_oben(tester, 'Kontostand am 31.12.')));
      // Der Rest ist 0, die Abweichung zum Jahresbeginn meldet schon das Band
      // oben: kein Überleitungsband.
      expect(find.byType(Hinweisband), findsOneWidget);

      // Die Kennzahl rechnet mit der Sparrate, die auf dem Tagesgeld bleibt.
      expect(find.text('21.200,00\u00A0€'), findsOneWidget);
      expect(find.text('nach Plan · Prognose 31.400,00\u00A0€'), findsOneWidget);
      expect(find.text('nach Plan'), findsNothing);

      // „Auf eigene Konten“ zwischen Saldo und Kontostand: 300 je Monat,
      // 3.600 im Jahr – so viel steht auch im Januar im Kontostand.
      expect(_oben(tester, 'Saldo (frei verfügbar)'), lessThan(_oben(tester, 'Auf eigene Konten')));
      expect(_oben(tester, 'Auf eigene Konten'), lessThan(_oben(tester, 'Kontostand')));
      expect(find.text('300'), findsNWidgets(12));
      expect(find.text('3.600'), findsNWidgets(2));
      // Eine normale Zeile wie „Einnahmen“, nicht fett wie „Kontostand“.
      final normal = tester.widget<Text>(find.text('4.000').first).style;
      final fett = tester.widget<Text>(find.text('21.200').first).style;
      expect(normal?.fontWeight, isNot(fett?.fontWeight));
      for (final e in find.text('300').evaluate()) {
        expect((e.widget as Text).style?.fontWeight, normal?.fontWeight);
      }
      expect(find.text('21.200'), findsNWidgets(2));
      expect(_erklaerung(tester, 'Auf eigene Konten'), _eigeneErklaerung);
      expect(_erklaerung(tester, 'Kontostand'), _kontostandErklaerung);

      // Die Prognose als letzte Zeile der Tabelle „Ist“: Januar aus der Summe
      // der Konten, danach je Monat 1.600 mehr.
      final prognosezeile = _oben(tester, 'Kontostand (Prognose)');
      expect(_oben(tester, 'Abweichung Ausgaben'), lessThan(prognosezeile));
      expect(find.text('13.800'), findsOneWidget);
      expect(find.text('15.400'), findsOneWidget);
      expect(find.text('31.400'), findsNWidgets(2));
      expect(
        _erklaerung(tester, 'Kontostand (Prognose)'),
        'Bis Ende Januar die Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach '
        'fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
      // Fett wie eine Summenzeile.
      final januar = tester.widget<Text>(find.text('13.800')).style;
      expect(januar?.fontWeight, fett?.fontWeight);
      expect(januar?.fontSize, fett?.fontSize);
      await beendeApp(tester);
    });

    testWidgets('„Summe übernehmen …“ öffnet den Dialog mit der Summe; erst „Speichern“ schreibt',
        (tester) async {
      final db = await starteApp(tester, uhr: _imFebruar, vorbereiten: _beispiel);
      await _oeffneJahresplan(tester);

      await tester.tap(find.text('Summe übernehmen …'));
      await tester.pumpAndSettle();
      expect(find.byType(AnfangssaldoDialog), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Anfangssaldo')).controller!.text, '12.200,00');
      // Das Band steht im Dialog trotzdem.
      expect(find.text('Summe deiner Konten am 01.01.2027: 12.200,00\u00A0€ (laut Bank)'),
          findsOneWidget);
      expect(await _anfangssaldo(tester, db), '2000');

      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(await _anfangssaldo(tester, db), '2000');
      expect(find.textContaining('Anfangssaldo 2.000,00'), findsOneWidget);
      expect(find.text(_abweichungLautBank), findsOneWidget);

      await tester.tap(find.text('Summe übernehmen …'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(await _anfangssaldo(tester, db), '12200.0');
      expect(find.textContaining('Anfangssaldo 12.200,00'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      // Der Plan beginnt jetzt bei der Summe der Konten und endet bei der Prognose.
      expect(find.text('31.400,00\u00A0€'), findsOneWidget);
      expect(find.text('nach Plan · Prognose 31.400,00\u00A0€'), findsOneWidget);
      expect(find.text('31.400'), findsNWidgets(4));
      await beendeApp(tester);
    });

    testWidgets('ein Konto beginnt später: das Band nennt es hinter der Summe', (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
        await _giro(db);
        await _konto(db, 'Haushaltskonto', kontoartGemeinschaftskonto, 500);
        await _konto(db, 'Visa', kontoartKreditkarte, -300);
        await _konto(db, 'Tagesgeld', kontoartTagesgeld, 10000, am: _tag(2027, 3, 1));
      });
      await _oeffneJahresplan(tester);

      const text = 'Der Anfangssaldo 2027 (2.000,00\u00A0€) weicht von der Summe deiner Konten am '
          '01.01.2027 ab: 2.200,00\u00A0€ (laut Bank). Tagesgeld beginnt erst am 01.03.2027 '
          'und ist nicht enthalten.';
      expect(find.widgetWithText(Hinweisband, text), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('zwei Konten ohne Stand laut Bank: die Herkunft zählt beide auf', (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
        // Beide beginnen am 01.12.2026; zum 31.12.2026 hat keines einen Abgleich.
        await _giro(db, am: _tag(2026, 12, 1));
        await _konto(db, 'Visa', kontoartKreditkarte, -300, am: _tag(2026, 12, 1));
      });
      await _oeffneJahresplan(tester);

      final text = 'Der Anfangssaldo 2027 (${euro(2000)}) weicht von der Summe deiner Konten am '
          '01.01.2027 ab: ${euro(1700)} (Giro und Visa rechnerisch).';
      expect(find.widgetWithText(Hinweisband, text), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine negative Prognose steht in der Warnfarbe wie der Kontostand', (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.anfangssaldo, '-300');
        await _giro(db, stand: 0);
        await _konto(db, 'Visa', kontoartKreditkarte, -300);
      });
      await _oeffneJahresplan(tester);

      // Ohne Plan bleibt es bei −300: zwölf Monate und das Jahr, je in „Kontostand“
      // und in „Kontostand (Prognose)“.
      final werte = find.text('-300');
      expect(werte, findsNWidgets(26));
      for (final e in werte.evaluate()) {
        expect((e.widget as Text).style?.color, AppFarben.statusKritisch);
      }
      // Die Prognosezeile liegt unter der Zeile „Kontostand“ des Plans.
      final prognose = tester.getTopLeft(find.text('Kontostand (Prognose)')).dy;
      expect(tester.getTopLeft(werte.last).dy, closeTo(prognose, 16));
      expect(find.text('nach Plan · Prognose ${euro(-300)}'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('während die Konten neu laden, öffnet „Summe übernehmen …“ nichts',
        (tester) async {
      Stream<List<KontoZeile>>? kontenStrom;
      final kontenNeu = StreamController<List<KontoZeile>>.broadcast();
      addTearDown(kontenNeu.close);
      await starteApp(
        tester,
        uhr: _imFebruar,
        vorbereiten: _beispiel,
        ueberschreiben: [
          kontenProvider.overrideWith(
              (ref) => kontenStrom ?? ref.watch(kontenRepositoryProvider).beobachteKonten()),
        ],
      );
      await _oeffneJahresplan(tester);
      final band = find.widgetWithText(Hinweisband, _abweichungLautBank);
      VoidCallback? aktion() => tester.widget<Hinweisband>(band).onAktion;
      expect(aktion(), isNotNull);

      final container = ProviderScope.containerOf(tester.element(find.byType(Hinweisband).first));
      final bisher = container.read(kontenProvider).requireValue;
      kontenStrom = kontenNeu.stream;
      container.invalidate(kontenProvider);
      await tester.pump();
      // Das Band bleibt mit dem alten Betrag stehen, übernommen wird er nicht.
      expect(find.text(_abweichungLautBank), findsOneWidget);
      expect(aktion(), isNull);

      kontenNeu.add(bisher);
      await tester.pumpAndSettle();
      expect(aktion(), isNotNull);
      await beendeApp(tester);
    });

    testWidgets('einem Konto fehlt der Anfangsstand: Band mit „Konten öffnen“, keine Prognose',
        (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
        final giro = await _giro(db);
        final tagesgeld = await _konto(db, 'Tagesgeld', kontoartTagesgeld, null);
        await _haushalt(db, sparkonto: tagesgeld);
        await _buchung(db, giro, _tag(2027, 1, 1), buchungstypEinnahme, 4000);
      });
      await _oeffneJahresplan(tester);

      const text = 'Für Prognose und Vergleich mit dem Anfangssaldo fehlt noch der Anfangsstand '
          'bei: Tagesgeld.';
      final band = find.widgetWithText(Hinweisband, text);
      expect(band, findsOneWidget);
      expect(tester.widget<Hinweisband>(band).aktion, 'Konten öffnen');
      expect(find.byType(Hinweisband), findsOneWidget);
      // Das Tagesgeld zählt nicht: Die Sparrate senkt den Plan wie jede
      // Ausgabe, Dezember 2.000 + 12 × 1.300.
      expect(find.text('17.600,00\u00A0€'), findsOneWidget);
      expect(find.text('nach Plan'), findsOneWidget);
      expect(find.text('Auf eigene Konten'), findsNothing);
      expect(find.text('Kontostand (Prognose)'), findsNothing);
      // Das Giro hat einen Anfangsstand, also erklärt sich der Kontostand.
      expect(_erklaerung(tester, 'Kontostand'), _kontostandErklaerung);

      await tester.tap(find.text('Konten öffnen'));
      await tester.pumpAndSettle();
      expect(find.text('Konto anlegen'), findsOneWidget);
      await beendeApp(tester);
    });

    // Rechnerisch über und unter dem Stand laut Bank: Der Satz nennt den
    // Betrag ohne Vorzeichen, die Prognose trägt die Differenz mit.
    for (final (giroStand, prognose) in [(2040.0, '31.440,00'), (1960.0, '31.360,00')]) {
      testWidgets('Abgleich zum 31.12. weicht ab (Giro rechnerisch ${euro(giroStand)}): '
          'Überleitungsband mit „Konten öffnen“', (tester) async {
        await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.anfangssaldo, '12200');
          // Das Giro steht rechnerisch bei [giroStand], laut Bank bei 2.000.
          final k = await _vierKonten(db, am: _tag(2026, 1, 1), giroStand: giroStand);
          for (final (id, stand) in [
            (k.giro, 2000.0),
            (k.haushalt, 500.0),
            (k.visa, -300.0),
            (k.tagesgeld, 10000.0),
          ]) {
            await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
                  kontoId: id,
                  datum: _tag(2026, 12, 31),
                  kontostand: stand,
                ));
          }
          await _haushalt(db, sparkonto: k.tagesgeld);
          await _januarNachPlan(db, k);
        });
        await _oeffneJahresplan(tester);

        const text = 'Am 31.12.2026 weichen deine Konten rechnerisch um 40,00\u00A0€ vom Stand '
            'laut Bank ab (Giro). Diese Differenz trägt die Prognose das ganze Jahr mit.';
        final band = find.widgetWithText(Hinweisband, text);
        expect(band, findsOneWidget);
        expect(tester.widget<Hinweisband>(band).aktion, 'Konten öffnen');
        // Der Anfangssaldo stimmt laut Bank: kein Band oben.
        expect(find.byType(Hinweisband), findsOneWidget);
        expect(find.text('nach Plan · Prognose $prognose\u00A0€'), findsOneWidget);
        expect(find.text('31.400,00\u00A0€'), findsOneWidget);
        // Direkt unter der Tabelle „Ist“, über den Abrechnungen.
        expect(_oben(tester, 'Kontostand (Prognose)'), lessThan(_oben(tester, text)));
        // „Einmalige Posten“ heißt auch die Zeile im Plan; der Titel der Liste
        // ist der letzte Treffer.
        expect(
          _oben(tester, text),
          lessThan(tester.getTopLeft(find.text('Einmalige Posten').last).dy),
        );

        await _tippe(tester, find.text('Konten öffnen'));
        expect(find.text('Konto anlegen'), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('nur ein Rest: ein Satz ohne „Konten öffnen“', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 7, 15, 8), vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
        final giro = await _giro(db);
        // Aufs Depot, das die App nicht führt.
        await _buchung(db, giro, _tag(2027, 6, 10), buchungstypUmbuchungAbgang, 4000);
      });
      await _oeffneJahresplan(tester);

      final band = find.widgetWithText(Hinweisband, _restsatzJuni);
      expect(band, findsOneWidget);
      expect(tester.widget<Hinweisband>(band).aktion, isNull);
      expect(find.text('Konten öffnen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('alle vier Aussagen der Überleitung, jede in einer eigenen Zeile', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 7, 15, 8), vorbereiten: (db) async {
        // Am 31.12.2026 laut Bank 2.000 + 12,50, rechnerisch 40 mehr.
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2012.5');
        final giro = await _giro(db, stand: 2040, am: _tag(2026, 1, 1));
        final sparbuch = await _konto(db, 'Sparbuch alt', kontoartTagesgeld, 12.5,
            am: _tag(2026, 1, 1), geschlossenAm: _tag(2027, 3, 31));
        for (final (id, stand) in [(giro, 2000.0), (sparbuch, 12.5)]) {
          await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
                kontoId: id,
                datum: _tag(2026, 12, 31),
                kontostand: stand,
              ));
        }
        await _konto(db, 'Haushaltskonto', kontoartGemeinschaftskonto, 500,
            am: _tag(2027, 4, 1));
        await _buchung(db, giro, _tag(2027, 6, 10), buchungstypUmbuchungAbgang, 4000);
      });
      await _oeffneJahresplan(tester);

      const text = '$_restsatzJuni\n'
          'Haushaltskonto zählt ab 01.04.2027 mit (500,00\u00A0€); die Prognose springt dort.\n'
          'Sparbuch alt ist seit 31.03.2027 geschlossen, sein rechnerischer Stand ist aber '
          '12,50\u00A0€.\n'
          'Am 31.12.2026 weichen deine Konten rechnerisch um 40,00\u00A0€ vom Stand laut Bank ab '
          '(Giro). Diese Differenz trägt die Prognose das ganze Jahr mit.';
      final band = find.widgetWithText(Hinweisband, text);
      expect(band, findsOneWidget);
      expect(tester.widget<Hinweisband>(band).aktion, 'Konten öffnen');
      // Die Summe zum Jahresbeginn stimmt laut Bank mit dem Anfangssaldo.
      expect(find.byType(Hinweisband), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein Konto mit Anfangsstand ohne Zielkonto; vergangenes Jahr ganz aus Summen',
        (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
        await _giro(db, am: _tag(2026, 1, 1));
      });
      await _oeffneJahresplan(tester);

      expect(find.text('Jahresplan 2026'), findsOneWidget);
      expect(find.text('Auf eigene Konten'), findsNothing);
      expect(_erklaerung(tester, 'Kontostand'), _kontostandErklaerung);
      // Alle zwölf Monate sind vorbei und haben eine Summe.
      expect(
        _erklaerung(tester, 'Kontostand (Prognose)'),
        'Je Monatsende die Summe deiner Konten (rechnerisch, Kreditkarte als Minus).',
      );
      expect(find.text('nach Plan · Prognose 2.000,00\u00A0€'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('das Konto beginnt erst im März: Januar und Februar nach Plan', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 5, 20, 8), vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.anfangssaldo, '1200');
        await _giro(db, stand: 1000, am: _tag(2027, 3, 15));
      });
      await _oeffneJahresplan(tester);

      expect(
        _erklaerung(tester, 'Kontostand (Prognose)'),
        'Bis Ende Februar wie der Plan, vom Anfangssaldo aus gerechnet; von März bis April die '
        'Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach fortgeschrieben mit '
        'dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
      // Ohne Plan: „Kontostand“ zwölfmal und im Jahr 1.200; die Prognose im
      // Januar und Februar ebenso, ab März die Summe der Konten.
      expect(find.text('1.200'), findsNWidgets(13 + 2));
      expect(find.text('1.000'), findsNWidgets(10 + 1));
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Vorschau hat die Zeile „Auf eigene Konten“, aber keine Bänder',
        (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: _beispiel);
      await _oeffneJahresplan(tester);
      await _vorschau(tester, chip: '2028 · Vorschau');

      expect(find.text('Jahresplan 2028 · Vorschau'), findsOneWidget);
      // Nur der Satz über der Vorschau.
      expect(find.byType(Hinweisband), findsOneWidget);
      expect(find.text(_abweichungLautBank), findsNothing);
      expect(_tabelleIst, findsNothing);
      expect(find.text('Kontostand (Prognose)'), findsNothing);
      expect(find.text('Vorschau'), findsWidgets);
      expect(find.textContaining('Prognose'), findsNothing);
      expect(find.text('300'), findsNWidgets(12));
      expect(find.text('3.600'), findsOneWidget);
      expect(_erklaerung(tester, 'Auf eigene Konten'), _eigeneErklaerung);
      expect(_erklaerung(tester, 'Kontostand'), _kontostandErklaerung);
      // Ab dem Kontostand des Plans 2027, 21.200 + 12 × 1.600.
      expect(find.text('40.400,00\u00A0€'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('bei 1100 × 700 steht nur „Prognose …“, und nichts läuft über', (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: _beispiel);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneJahresplan(tester);

      expect(find.text('Prognose 31.400,00\u00A0€'), findsOneWidget);
      expect(find.text('nach Plan · Prognose 31.400,00\u00A0€'), findsNothing);
      await tester.ensureVisible(find.text('Kontostand (Prognose)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });
}
