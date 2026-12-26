import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/abgleich_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konto_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontotexte.dart';
import 'package:finanzplanung/ui/kredite/kreditzahlung_dialog.dart';
import 'package:finanzplanung/ui/vertraege/zahlung_dialog.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet über das Haushaltsbuch und die Kontenliste die Ansicht von [konto].
Future<void> _oeffneKonto(WidgetTester tester, String konto) async {
  await _tippe(tester, find.text('Haushaltsbuch'));
  await _tippe(tester, find.widgetWithText(OutlinedButton, 'Konten'));
  await _tippe(tester, find.text(konto));
  expect(find.text('Alle Konten'), findsOneWidget);
}

Future<T> _db<T>(WidgetTester tester, Future<T> Function() schritt) async {
  final ergebnis = (await tester.runAsync(schritt)) as T;
  await tester.pumpAndSettle();
  return ergebnis;
}

KpiKarte _kennzahl(WidgetTester tester, String bezeichnung) =>
    tester.widget<KpiKarte>(find.widgetWithText(KpiKarte, bezeichnung));

Color? _farbe(WidgetTester tester, Finder text) => tester.widget<Text>(text).style?.color;

Finder _band(String text) => find.widgetWithText(Hinweisband, text);

Future<void> _escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(find.byType(Dialog), findsNothing);
}

Future<void> _blaettere(WidgetTester tester, String richtung) async {
  await tester.tap(find.byTooltip(richtung));
  await tester.pumpAndSettle();
}

bool _blaetterbar(WidgetTester tester, String richtung) {
  final knopf = find.ancestor(of: find.byTooltip(richtung), matching: find.byType(IconButton));
  return tester.widget<IconButton>(knopf).onPressed != null;
}

double _oben(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

void main() {
  testWidgets('Giro Alltag: Kopf, Kennzahlen, Startzeile, Abgleich und Beträge',
      (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Giro Alltag');

    expect(find.descendant(of: find.byType(Modulkopf), matching: find.text('Giro Alltag')),
        findsOneWidget);
    expect(find.text('Girokonto · Gemeinsam · Hauptkonto · Konto aus der Umstellung'),
        findsOneWidget);

    final stand = _kennzahl(tester, 'Kontostand');
    expect((stand.wert, stand.zusatz), (euro(3484.40), 'am 20.11.2026'));
    final abgestimmt = _kennzahl(tester, 'Abgestimmt bis');
    expect(abgestimmt.wert, '31.08.2026');
    expect(abgestimmt.zusatz, 'Abgleich 31.10. weicht ab (${euroMitVorzeichen(-18.50)})');
    expect(abgestimmt.zusatzFarbe, AppFarben.statusWarnung);
    final anfang = _kennzahl(tester, 'Anfangsstand');
    expect((anfang.wert, anfang.zusatz), (euro(2350), 'am 01.01.2026'));
    final eingelesen = _kennzahl(tester, 'Eingelesen bis');
    expect((eingelesen.wert, eingelesen.zusatz), ('19.11.2026', 'giro_2026-11.csv'));

    // Die drei Zeilen aus dem Dezember 2025 liegen vor dem Anfangsdatum.
    expect(_band(davorText(3, DateTime.utc(2026))), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);

    for (final spalte in ['Datum', 'Beschreibung', 'Art', 'Betrag', 'Stand']) {
      expect(find.text(spalte), findsOneWidget, reason: spalte);
    }
    final tabelle = tester.widget<Datentabelle>(find.byType(Datentabelle));
    expect((tabelle.rollend, tabelle.mindestbreite, tabelle.kopfFest), (false, 960, false));

    // Die erste Zeile ist der Anfangsstand, abgesetzt.
    final start = find.text('Anfangsstand').last;
    expect(_oben(tester, find.text('01.01.2026')), _oben(tester, start));
    expect(find.text('Stand laut Bank am Ende des 31.12.2025'), findsOneWidget);
    expect(find.text(euro(2350)), findsNWidgets(2));
    expect(tabelle.hervorgehoben!(0), isTrue);
    expect(tabelle.hervorgehoben!(1), isFalse);

    // Der Abgleich vom 31.10.: Stand laut Bank, die Abweichung in Warnfarbe.
    expect(find.text('Laut Bank ${euro(2782.95)}'), findsOneWidget);
    final weniger = find.text('${euro(18.50)} weniger als gerechnet');
    expect(weniger, findsOneWidget);
    expect(_farbe(tester, weniger), AppFarben.statusWarnung);
    expect(find.text('Laut Bank ${euro(2918.30)}'), findsOneWidget);
    expect(_farbe(tester, find.text('stimmt')), AppFarben.textSekundaer);
    expect(find.text(euro(2801.45)), findsNWidgets(2));

    // Bewegungen mit Vorzeichen, Stände ohne Pluszeichen und ohne Rot.
    expect(find.text(euroMitVorzeichen(3250)), findsOneWidget);
    expect(find.text(euroMitVorzeichen(-400)), findsOneWidget);
    expect(find.text(euro(6051.45)), findsOneWidget);
    expect(_farbe(tester, find.text(euro(3484.40)).last), AppFarben.textPrimaer);
    await beendeApp(tester);
  });

  testWidgets('ein Jahr vor dem Anfangsstand zeigt nur seine Abgleiche ohne Vergleich',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Giro Alltag');
    await _blaettere(tester, 'Zurück');
    expect(find.text('2025'), findsOneWidget);

    final satz = find.text('Vor dem Anfangsstand am 01.01.2026 rechnet das Konto keinen Stand.');
    expect(satz, findsOneWidget);
    expect(find.text('Abgleich'), findsNothing);
    // Die Bewegungen vor dem Anfangsdatum zählen nicht zum Stand und stehen
    // deshalb nicht in der Tabelle.
    expect(find.text('Gehalt Dezember'), findsNothing);

    final id = await _db(
        tester,
        () => db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
            kontoId: k.giro, datum: DateTime.utc(2025, 12, 15), kontostand: 2410)));
    expect(find.text('Abgleich'), findsOneWidget);
    expect(find.text('Laut Bank ${euro(2410)}'), findsOneWidget);
    expect(find.text('vor dem Anfangsstand – ohne Vergleich'), findsOneWidget);
    expect(_oben(tester, find.text('Abgleich')), lessThan(_oben(tester, satz)));
    expect(find.text('15.12.2025'), findsOneWidget);

    // Der Abgleich zählt nicht: „abgestimmt bis“ bleibt der 31.08.2026.
    expect(_kennzahl(tester, 'Abgestimmt bis').wert, '31.08.2026');
    await _db(tester, () => (db.delete(db.kontoabgleiche)..where((a) => a.id.equals(id))).go());
    expect(find.text('Abgleich'), findsNothing);
    expect(satz, findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('das Jahr reicht von der frühesten Bewegung bis zum Stichtag', (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Giro Alltag');

    expect(find.text('2026'), findsOneWidget);
    expect(_blaetterbar(tester, 'Weiter'), isFalse);
    expect(_blaetterbar(tester, 'Zurück'), isTrue);
    await _blaettere(tester, 'Zurück');
    expect(find.text('2025'), findsOneWidget);
    expect(_blaetterbar(tester, 'Zurück'), isFalse);
    expect(_blaetterbar(tester, 'Weiter'), isTrue);
    await _blaettere(tester, 'Weiter');
    expect(find.text('2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Anfangsdatum im neuen Jahr öffnet dieses Jahr noch nicht', (tester) async {
    final db = await starteApp(
      tester,
      uhr: () => DateTime(2026, 12, 31, 8),
      ueberschreiben: [stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 31))],
      vorbereiten: (db) async => legeBeispielhaushaltAn(db),
    );
    await _db(
        tester,
        () => KontenRepository(db).anlegen(
              name: 'Depot neu',
              art: kontoartTagesgeld,
              anfangsstand: 500,
              anfangsstandAm: DateTime.utc(2027),
            ));
    await _oeffneKonto(tester, 'Depot neu');

    expect(find.text('2026'), findsOneWidget);
    expect(_blaetterbar(tester, 'Weiter'), isFalse);
    expect(_blaetterbar(tester, 'Zurück'), isFalse);
    expect(find.text('Vor dem Anfangsstand am 01.01.2027 rechnet das Konto keinen Stand.'),
        findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Anfangsstand fehlen Stand und Spalte „Stand“', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _db(
        tester,
        () => (db.update(db.konten)..where((x) => x.id.equals(k.visa))).write(
            const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    await _oeffneKonto(tester, 'Visa Beispielbank');

    expect(find.text('Stand'), findsNothing);
    final stand = _kennzahl(tester, 'Kontostand');
    expect((stand.wert, stand.zusatz), ('–', 'kein Anfangsstand'));
    expect(_kennzahl(tester, 'Abgestimmt bis').wert, '–');
    final anfang = _kennzahl(tester, 'Anfangsstand');
    expect((anfang.wert, anfang.zusatz), ('–', 'noch nicht eingetragen'));
    final band = _band('Trag einen Anfangsstand ein, dann rechnet das Konto einen Stand.');
    expect(band, findsOneWidget);
    expect(find.text('Online-Shop Bestellung'), findsOneWidget);

    await _tippe(tester, find.descendant(of: band, matching: find.text('Bearbeiten')));
    expect(find.byType(KontoDialog), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Karte alt: Jahresanfang als erste Zeile, Bewegung nach der Schließung',
      (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Karte alt');

    expect(find.text('Kreditkarte · Tom · geschlossen am 31.03.2026'), findsOneWidget);
    expect(_band('Eine Bewegung nach der Schließung am 31.03.2026 zählt weiter zum Kontostand.'),
        findsOneWidget);
    final start = find.text('Stand am 31.12.2025');
    expect(_oben(tester, find.text('01.01.2026')), _oben(tester, start));
    expect(_oben(tester, find.text(euro(-96.40))), _oben(tester, start));
    expect(_oben(tester, start), lessThan(_oben(tester, find.text('12.01.2026'))));
    expect(find.text('von Giro Alltag'), findsNWidgets(2));

    // Der Jahresanfang öffnet nichts.
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    // Auch ein geschlossenes Konto lässt sich abgleichen.
    await _tippe(tester, find.widgetWithText(FilledButton, 'Abgleichen …'));
    expect(find.byType(AbgleichDialog), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('weichen alle Abgleiche gleich ab, rät ein Band zum Anfangsstand',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _db(
        tester,
        () => (db.update(db.kontoabgleiche)
              ..where((a) => a.kontostand.equals(2918.30)))
            .write(const KontoabgleicheCompanion(kontostand: Value(2899.80))));
    await _oeffneKonto(tester, 'Giro Alltag');

    // Schon der erste Abgleich weicht ab: abgestimmt ist nur der Anfangsstand.
    final abgestimmt = _kennzahl(tester, 'Abgestimmt bis');
    expect(abgestimmt.wert, '31.12.2025');
    expect(abgestimmt.zusatz,
        '(Anfangsstand) · Abgleich 31.08. weicht ab (${euroMitVorzeichen(-18.50)}) + 1 weiterer');

    final text = gleicheAbweichungText(2, -1850, DateTime.utc(2026, 8, 31));
    expect(text, startsWith('Alle 2 Abgleiche weichen um ${euroMitVorzeichen(-18.50)} ab.'));
    final band = _band(text);
    expect(band, findsOneWidget);
    expect(tester.widget<Hinweisband>(band).zusatz, isNull);

    // Der Vorschlag ist Anfangsstand plus Abweichung; gespeichert wird nichts.
    await _tippe(tester, find.descendant(of: band, matching: find.text('Anfangsstand prüfen')));
    expect(find.byType(KontoDialog), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Anfangsstand'))
          .controller!
          .text,
      zahlText(2331.50),
    );
    await _escape(tester);
    final giro = await _db(
        tester, () => (db.select(db.konten)..where((x) => x.id.equals(k.giro))).getSingle());
    expect(giro.anfangsstand, 2350);

    // Steht vor dem ersten Abgleich noch ein Umsatz in der Importliste, sagt
    // das der Zusatz, und es gibt keinen Vorschlag.
    await _db(
        tester,
        () => db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: DateTime.utc(2026, 8, 20),
              verwendungszweck: 'Kiosk am Bahnhof',
              betrag: -7.77,
              kontoId: Value(k.giro),
            )));
    expect(
      tester.widget<Hinweisband>(band).zusatz,
      'Dazu steht 1 eingelesener Umsatz bis zum ersten Abgleich noch in der Importliste.',
    );
    await _tippe(tester, find.descendant(of: band, matching: find.text('Anfangsstand prüfen')));
    expect(
      tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Anfangsstand'))
          .controller!
          .text,
      zahlText(2350),
    );
    await beendeApp(tester);
  });

  testWidgets('ein Klick auf eine Zeile öffnet, was sie bearbeitet', (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Giro Alltag');

    await _tippe(tester, find.text('Anfangsstand').last);
    expect(find.byType(KontoDialog), findsOneWidget);
    expect(find.text('Konto bearbeiten'), findsOneWidget);
    await _escape(tester);

    await _tippe(tester, find.text('Abgleich').last);
    expect(find.byType(AbgleichDialog), findsOneWidget);
    expect(find.text('Abgleich bearbeiten'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Datum')).controller!.text,
      '31.10.2026',
    );
    await _escape(tester);

    await _tippe(tester, find.text('Gehalt Muster GmbH'));
    expect(find.byType(BuchungDialog), findsOneWidget);
    await _escape(tester);

    await _tippe(tester, find.text('Abschlag Strom'));
    expect(find.byType(ZahlungDialog), findsOneWidget);
    await _escape(tester);

    await _tippe(tester, find.text('Rate Autokredit'));
    expect(find.byType(KreditzahlungDialog), findsOneWidget);
    await _escape(tester);
    await beendeApp(tester);
  });

  testWidgets('die Art einer Bewegung nennt Typ und Kategorie oder die Gegenseite',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _db(
        tester,
        () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 6),
              beschreibung: 'Bargeld',
              kategorie: buchungskategorieUmbuchung,
              typ: buchungstypUmbuchungAbgang,
              betrag: 50,
              kontoId: Value(k.giro),
            )));
    await _db(
        tester,
        () => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 7),
              zahlungsart: zahlungsartVertrag,
              zuordnung: 'Strom Stadtwerke',
              betrag: 20,
              kontoId: Value(k.giro),
            )));
    await _oeffneKonto(tester, 'Giro Alltag');

    expect(find.text('Umbuchung (Abgang)'), findsNWidgets(3));
    expect(find.text('an Haushaltskonto'), findsOneWidget);
    expect(find.text('an Visa Beispielbank'), findsOneWidget);
    expect(find.text('an nicht geführtes Konto'), findsOneWidget);
    expect(find.text('Kreditrate'), findsOneWidget);
    expect(find.text('Autokredit'), findsOneWidget);
    expect(find.text('Vertragszahlung'), findsNWidgets(4));
    expect(find.text('Sparen & Vorsorge'), findsOneWidget);
    // Ohne Notiz steht der Vertrag als Beschreibung.
    expect(find.text('Strom Stadtwerke'), findsNWidgets(3));
    expect(find.text(euroMitVorzeichen(-20)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Gegenseite einer Umbuchung ohne oder mit unbekanntem Gegenkonto',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Giro Alltag');
    // Ausgangslage: Giro Alltag hat nur Abgänge mit geführtem Gegenkonto.
    expect(find.text('Umbuchung (Zugang)'), findsNothing);
    expect(find.text('an nicht geführtes Konto'), findsNothing);
    expect(find.text('von nicht geführtem Konto'), findsNothing);
    expect(find.text('an unbekanntes Konto'), findsNothing);
    expect(find.text('von unbekanntem Konto'), findsNothing);
    await _tippe(tester, find.text('Alle Konten'));

    Future<void> umbuchung(int tag, String typ, String text, double betrag, int? gegen) =>
        _db(
            tester,
            () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
                  datum: DateTime.utc(2026, 11, tag),
                  beschreibung: text,
                  kategorie: buchungskategorieUmbuchung,
                  typ: typ,
                  betrag: betrag,
                  kontoId: Value(k.giro),
                  gegenkontoId: Value(gegen),
                )));
    await umbuchung(8, buchungstypUmbuchungZugang, 'Bareinzahlung', 30, null);
    await umbuchung(9, buchungstypUmbuchungAbgang, 'Abhebung Automat', 40, gegenkontoKeines);
    await umbuchung(10, buchungstypUmbuchungZugang, 'Rückgabe Kasse', 60, 999);
    await umbuchung(11, buchungstypUmbuchungAbgang, 'Abgabe Kasse', 70, 998);
    await _tippe(tester, find.text('Giro Alltag'));

    expect(find.text('Umbuchung (Zugang)'), findsNWidgets(2));
    expect(find.text('von nicht geführtem Konto'), findsOneWidget);
    // Die 0 gilt wie kein Gegenkonto.
    expect(find.text('an nicht geführtes Konto'), findsOneWidget);
    expect(find.text('von unbekanntem Konto'), findsOneWidget);
    expect(find.text('an unbekanntes Konto'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Jahr ohne Bewegungen zeigt die Startzeile und einen Satz darunter',
      (tester) async {
    late Beispielkonten k;
    final db = await starteApp(
      tester,
      uhr: () => DateTime(2027, 3, 1, 8),
      ueberschreiben: [stichtagProvider.overrideWithValue(DateTime.utc(2027, 3))],
      vorbereiten: (db) async => k = await legeBeispielhaushaltAn(db),
    );
    await _oeffneKonto(tester, 'Tagesgeld Beispielbank');

    expect(find.text('2027'), findsOneWidget);
    expect(find.text('Stand am 31.12.2026'), findsOneWidget);
    expect(find.text(euro(9896.40)), findsNWidgets(2));
    expect(find.text('Keine Bewegungen in 2027'), findsOneWidget);
    await _tippe(tester, find.text('Alle Konten'));

    // Ohne Anfangsstand steht derselbe Satz als Leertext.
    await _db(
        tester,
        () => (db.update(db.konten)..where((x) => x.id.equals(k.tagesgeld))).write(
            const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    await _tippe(tester, find.text('Tagesgeld Beispielbank'));
    expect(find.text('Stand am 31.12.2026'), findsNothing);
    expect(find.text('Keine Bewegungen in 2027'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Strg+N gleicht das Konto ab, Strg+F tut nichts', (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneKonto(tester, 'Haushaltskonto');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(AbgleichDialog), findsOneWidget);
    expect(find.text('Kontostand abgleichen'), findsOneWidget);
    expect(find.textContaining('Konto „Haushaltskonto“'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('fehlt das offene Konto, steht wieder die Liste da', (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    final id = await _db(
        tester, () => KontenRepository(db).anlegen(name: 'Depot neu', art: kontoartTagesgeld));
    await _oeffneKonto(tester, 'Depot neu');

    await _db(tester, () => KontenRepository(db).loeschen(id));
    expect(find.text('Alle Konten'), findsNothing);
    expect(find.text('Depot neu'), findsNothing);
    expect(find.text('Anfangsstand, Kontostand und Abgleich deiner Konten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('aus der Kontoansicht hat die Buchung denselben Weg zum Steuerbeleg',
      (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    Future<int> ausgabe(int tag, String text, double betrag) => _db(
          tester,
          () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
                datum: DateTime.utc(2026, 11, tag),
                beschreibung: text,
                kategorie: 'Wohnen',
                typ: buchungstypAusgabe,
                betrag: betrag,
                kontoId: const Value(1),
              )),
        );
    // Einzeln, damit die Anzeige zwischen den Schritten nachkommt.
    await ausgabe(13, 'Fensterputzer', 60);
    final maler = await ausgabe(12, 'Malerarbeiten Flur', 480);
    await _db(
      tester,
      () => db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: 'Maler',
            steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
            betrag: 480,
            buchungId: Value(maler),
          )),
    );
    await _oeffneKonto(tester, 'Giro Alltag');
    await _tippe(tester, find.text('Malerarbeiten Flur'));
    expect(find.widgetWithText(TextButton, 'Steuerbeleg öffnen'), findsOneWidget);
    expect(_band('Dazu gibt es einen Steuerbeleg vom 12.11.2026 über ${euro(480)}.'),
        findsOneWidget);
    await _escape(tester);
    await _tippe(tester, find.text('Fensterputzer'));
    expect(find.widgetWithText(TextButton, 'Als Steuerbeleg …'), findsOneWidget);
    await _escape(tester);
    await beendeApp(tester);
  });

  for (final mit in [false, true]) {
    testWidgets('Löschen aus der Kontoansicht, der Steuerbeleg ${mit ? 'geht mit' : 'bleibt'}',
        (tester) async {
      final (db, _) = await starteBeispielhaushalt(tester);
      final maler = await _db(
        tester,
        () => db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 12),
              beschreibung: 'Malerarbeiten Flur',
              kategorie: 'Wohnen',
              typ: buchungstypAusgabe,
              betrag: 480,
              kontoId: const Value(1),
            )),
      );
      await _db(
        tester,
        () => db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2026, 11, 12),
              beschreibung: 'Maler',
              steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
              betrag: 480,
              buchungId: Value(maler),
            )),
      );
      await _oeffneKonto(tester, 'Giro Alltag');
      await _tippe(tester, find.text('Malerarbeiten Flur'));
      await _tippe(tester, find.text('Löschen'));
      if (mit) await _tippe(tester, find.byType(CheckboxListTile));
      await _tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Malerarbeiten Flur'), findsNothing);
      final belege = await _db(tester, () => db.select(db.steuerbelege).get());
      expect([for (final b in belege) (b.betrag, b.buchungId)], mit ? isEmpty : [(480.0, null)]);
      await beendeApp(tester);
    });
  }
}
