// Das Fenster lässt sich nicht kleiner als 1100 × 700 ziehen. Mit mehreren
// Konten zeigen Haushaltsbuch, Kontoimport, Konten und Hilfe mehr als mit
// einem; auch dann muss jede Fläche bei dieser Größe ohne Überlauf auskommen.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart' show buchungstypAusgabe;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importbuchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_ansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_ansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/stichwort_dialog.dart';
import 'package:finanzplanung/ui/hilfe/hilfethemen.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/beleg_aus_zahlung.dart';
import 'package:finanzplanung/ui/vertraege/zahlung_dialog.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kontofilter.dart';
import 'package:finanzplanung/ui/widgets/listenausgabe.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'mappe_daten.dart';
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
Future<AppDatenbank> _starte(WidgetTester tester) async {
  final (db, _) = await starteBeispielhaushalt(tester);
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  _ohneUeberlauf(tester, 'Start');
  return db;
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

Finder _imDialog(Finder ziel) => find.descendant(of: find.byType(Dialog).last, matching: ziel);
/// Auch ein Tooltip, der sich vor Vorleseprogrammen verbirgt.
Finder _tooltip(String text) => find.byWidgetPredicate((w) => w is Tooltip && w.message == text);
Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Was unter [wo] mit „…“ endet, ohne ganz in einem Tooltip darum zu stehen, oder
/// in einem zu kleinen Kasten abgeschnitten ist.
List<String> _gekuerzt(Finder wo) => [
      for (final e in find
          .descendant(of: wo, matching: find.byType(RichText), skipOffstage: false)
          .evaluate())
        if (e.renderObject case final RenderParagraph p
            when p.didExceedMaxLines && !_ganzImTooltip(e, p.text.toPlainText()) ||
                p.textSize.height > p.size.height + 0.5 ||
                p.textSize.width > p.size.width + 0.5)
          p.text.toPlainText(),
    ];

bool _ganzImTooltip(Element element, String text) {
  var gefunden = false;
  element.visitAncestorElements((e) {
    gefunden = switch (e.widget) { Tooltip(:final message) => message == text, _ => false };
    return !gefunden;
  });
  return gefunden;
}

/// Der offene Dialog läuft nicht über, kürzt nichts, und jeder der [knoepfe] lässt
/// sich ins Bild rollen.
Future<void> _pruefeDialog(WidgetTester tester, String was, List<String> knoepfe) async {
  _ohneUeberlauf(tester, was);
  expect(_gekuerzt(find.byType(Dialog).last), isEmpty, reason: was);
  for (final text in knoepfe) {
    final knopf = _imDialog(find.text(text)).last;
    await tester.ensureVisible(knopf);
    await tester.pumpAndSettle();
    expect(knopf.hitTestable(), findsOneWidget, reason: '$was: $text');
    final rahmen = tester.getRect(knopf);
    expect(rahmen.top >= 0 && rahmen.bottom <= 700, isTrue, reason: '$was: $text');
  }
  _ohneUeberlauf(tester, was);
}

/// Die Bänder des offenen Dialogs.
List<String> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(
        _imDialog(find.byType(Hinweisband, skipOffstage: false)),
      ))
        b.text,
    ];

/// Ein Steuerbeleg zur Buchung [buchung] oder zur Zahlung [zahlung].
Future<void> _beleg(
  WidgetTester tester,
  AppDatenbank db,
  DateTime datum, {
  int? buchung,
  int? zahlung,
}) async {
  await tester.runAsync(
    () => db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: datum,
          beschreibung: 'Beleg',
          steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
          betrag: 1234.56,
          herkunft: Value(zahlung == null ? null : belegherkunftZahlung),
          buchungId: Value(buchung),
          zahlungId: Value(zahlung),
        )),
  );
  await tester.pumpAndSettle();
}

/// Die Knöpfe des Haushaltsbuchs stehen ganz im Fenster, und unter der umgebrochenen
/// Filterzeile bleiben mindestens [zeilen] Zeilen ganz zu sehen.
void _pruefeListe(WidgetTester tester, String was, {required int zeilen}) {
  _ohneUeberlauf(tester, was);
  final ausgabe = find.byType(Listenausgabe);
  expect(_gekuerzt(ausgabe), isEmpty, reason: was);
  for (final text in ['Als CSV speichern', 'Kopieren', 'Neue Buchung']) {
    final knopf = find.text(text);
    expect(knopf.hitTestable(), findsOneWidget, reason: '$was: $text');
    expect(tester.getRect(knopf).right, lessThanOrEqualTo(1100), reason: '$was: $text');
  }
  final tabelle = tester.getRect(find.byType(Datentabelle));
  expect(tabelle.top, greaterThan(tester.getRect(ausgabe).bottom), reason: was);
  expect(tabelle.bottom, lessThanOrEqualTo(700), reason: was);
  final ganz = find
      .descendant(of: find.byType(Datentabelle), matching: find.byType(InkWell))
      .evaluate()
      .where((e) {
    final rect = tester.getRect(find.byWidget(e.widget));
    return rect.top >= tabelle.top && rect.bottom <= tabelle.bottom;
  });
  expect(ganz.length, greaterThanOrEqualTo(zeilen), reason: was);
}

/// Das Kennzeichen der einen Buchung mit Steuerbeleg steht ganz da.
void _pruefeKennzeichen(WidgetTester tester, String was) {
  expect(find.byType(Belegkennzeichen), findsOneWidget, reason: was);
  expect(_gekuerzt(find.byType(Belegkennzeichen)), isEmpty, reason: was);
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

  testWidgets('das Haushaltsbuch mit Steuerbeleg und Ausgabe passt mit einem Konto in 1100 × 700',
      (tester) async {
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      for (var i = 1; i <= 12; i++) {
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 12, 2),
              beschreibung: 'Einkauf auf dem Wochenmarkt $i',
              kategorie: 'Lebensmittel',
              typ: 'Ausgabe',
              betrag: 20.0 + i,
            ));
      }
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    final buchung = (await tester.runAsync(() => db.select(db.buchungen).get()))!
        .firstWhere((b) => b.beschreibung.endsWith(' 12'));
    await _beleg(tester, db, buchung.datum, buchung: buchung.id);
    await _modul(tester, 'Haushaltsbuch');
    expect(find.byType(Kontofilter), findsNothing);
    _pruefeListe(tester, 'ein Konto', zeilen: 4);
    _pruefeKennzeichen(tester, 'ein Konto');
    await beendeApp(tester);
  });

  group('mit mehreren Konten, Steuerbelegen und langen Namen in 1100 × 700:', () {
    const langesKonto = 'Tagesgeld bei der Beispielbank für Rücklagen, Urlaub und Reparaturen am '
        'Haus';
    const langerVertrag = 'Hausreinigung und Gartenpflege im Wechsel für Haus, Hof und das '
        'Treppenhaus im Hinterhaus';

    /// Der Beispielhaushalt mit je einem Beleg zur Sparrate und zur Zahlung auf den
    /// Vertrag mit dem langen Namen.
    Future<AppDatenbank> starte(WidgetTester tester) async {
      final db = await _starte(tester);
      final giro = (await tester.runAsync(() => db.select(db.konten).get()))!
          .singleWhere((k) => k.name == 'Giro Alltag')
          .id;
      // 2025 ist abgeschlossen, und eine Umbuchung war vorher eine Ausgabe. Nach jedem
      // Schreiben lädt die App nach; erst danach folgt das nächste.
      for (final schreiben in <Future<void> Function()>[
        () => (db.update(db.konten)..where((k) => k.name.equals('Tagesgeld Beispielbank')))
            .write(const KontenCompanion(name: Value(langesKonto))),
        () => (db.update(db.vertraege)..where((v) => v.name.equals('Hausrat')))
            .write(const VertraegeCompanion(name: Value(langerVertrag))),
        () => (db.update(db.zahlungen)..where((z) => z.zuordnung.equals('Hausrat')))
            .write(const ZahlungenCompanion(zuordnung: Value(langerVertrag))),
        () => db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2025),
              einnahmen: 52000,
              ausgaben: 48000,
              gesamtvermoegen: 30000,
              schulden: 9000,
            )),
        () => (db.update(db.buchungen)
                  ..where((b) => b.beschreibung.equals('Umbuchung Haushaltskonto')))
                .write(const BuchungenCompanion(
              vorherTyp: Value(buchungstypAusgabe),
              vorherKategorie: Value('Lebensmittel'),
            )),
        // Giro ist bis zum 19.11.2026 abgestimmt; der Abgleich davor stimmt dafür auch.
        () => (db.update(db.kontoabgleiche)..where((a) => a.kontostand.equals(2782.95)))
            .write(const KontoabgleicheCompanion(kontostand: Value(2801.45))),
        () => db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
              kontoId: giro,
              datum: DateTime.utc(2026, 11, 19),
              kontostand: 3484.40,
            )),
      ]) {
        await tester.runAsync(schreiben);
        await tester.pumpAndSettle();
      }
      final (buchung, zahlung) = (await tester.runAsync(() async => (
            (await db.select(db.buchungen).get())
                .singleWhere((b) => b.beschreibung == 'Sparrate Tagesgeld'),
            (await db.select(db.zahlungen).get())
                .singleWhere((z) => z.zuordnung == langerVertrag),
          )))!;
      await _beleg(tester, db, buchung.datum, buchung: buchung.id);
      await _beleg(tester, db, zahlung.datum, zahlung: zahlung.id);
      return db;
    }

    /// Aus dem offenen Dialog der [quelle] der verbundene Beleg und die beiden
    /// Rückfragen vor dem Löschen; danach steht der Dialog der [quelle] wieder da.
    Future<void> pruefeBelegUndLoeschen(
      WidgetTester tester,
      String quelle, {
      required int kaestchen,
    }) async {
      final offen = find.byType(Dialog).evaluate().length;
      await _tippe(tester, _imDialog(find.text('Steuerbeleg öffnen')));
      expect(_imDialog(find.text('Beleg bearbeiten')), findsOneWidget);
      await _pruefeDialog(tester, 'Verbundener Beleg', ['Löschen', 'Abbrechen', 'Speichern']);
      await _tippe(tester, _imDialog(find.text('Löschen')));
      expect(_imDialog(find.text('Beleg löschen?')), findsOneWidget);
      expect(_imDialog(find.textContaining('Die $quelle bleibt.')), findsOneWidget);
      await _pruefeDialog(tester, 'Beleg löschen?', ['Abbrechen', 'Löschen']);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      expect(find.byType(Dialog), findsNWidgets(offen));

      await _tippe(tester, _imDialog(find.text('Löschen')));
      expect(_imDialog(find.text('$quelle löschen?')), findsOneWidget);
      expect(_imDialog(find.byType(Checkbox)), findsNWidgets(kaestchen));
      expect(_baender(tester), contains('Der Steuerbeleg bleibt und zählt weiter.'));
      await _pruefeDialog(tester, '$quelle löschen?', ['Abbrechen', 'Löschen']);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      expect(find.byType(Dialog), findsNWidgets(offen));
    }

    testWidgets('die Liste mit Kennzeichen und Ausgabe', (tester) async {
      await starte(tester);
      await _modul(tester, 'Haushaltsbuch');
      _pruefeListe(tester, 'mehrere Konten', zeilen: 4);
      // Die gekennzeichnete Zeile steht weiter unten; die Suche holt sie herauf.
      await tester.enterText(find.byType(TextField).first, 'spar');
      await tester.pumpAndSettle();
      expect(find.text('Steuerbeleg'), findsOneWidget);
      _pruefeListe(tester, 'mehrere Konten, gesucht', zeilen: 1);
      _pruefeKennzeichen(tester, 'mehrere Konten');
      // In der Zeile endet ein langer Kontoname gewollt mit „…“; ganz steht er im
      // Dialog der Buchung, im Tooltip seines Felds.
      final gegenkonto = find.descendant(
        of: find.byType(Datentabelle),
        matching: find.text('an $langesKonto'),
      );
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(of: gegenkonto, matching: find.byType(RichText)),
            )
            .didExceedMaxLines,
        isTrue,
      );
      await _tippe(tester, find.text('Sparrate Tagesgeld'));
      expect(_imDialog(_tooltip(langesKonto)), findsWidgets);
      await beendeApp(tester);
    });

    testWidgets('der Buchungsdialog mit allen Bändern und dem Weg zum Steuerbeleg',
        (tester) async {
      await starte(tester);
      await _modul(tester, 'Haushaltsbuch');
      await tester.enterText(find.byType(TextField).first, 'sparrate tagesgeld');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Sparrate Tagesgeld'));
      expect(find.byType(BuchungDialog), findsOneWidget);
      expect(_baender(tester), contains(contains('Dazu gibt es einen Steuerbeleg vom')));
      const knoepfe = ['Löschen', 'Steuerbeleg öffnen', 'Abbrechen', 'Speichern'];
      await _pruefeDialog(tester, 'Buchung mit Beleg', knoepfe);
      await pruefeBelegUndLoeschen(tester, 'Buchung', kaestchen: 2);

      // Ein Tag im abgeschlossenen Jahr.
      await tester.ensureVisible(_feld('Datum'));
      await tester.enterText(_feld('Datum'), '15.06.2025');
      await tester.enterText(_feld('Betrag'), '350');
      await tester.pumpAndSettle();
      final baender = _baender(tester);
      expect(baender.join(' '), allOf(
        contains('abgestimmt'),
        contains('Das Jahr 2025 ist schon abgeschlossen'),
      ));
      expect(baender.last, contains('bleibt, wie er ist'));
      await _pruefeDialog(tester, 'Buchung, alle Bänder', [
        'Speichere zuerst deine Änderungen und öffne die Buchung dann noch einmal.',
        ...knoepfe,
      ]);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));

      // Eine umgestellte Umbuchung mit Gegenbuchung.
      await tester.enterText(find.byType(TextField).first, 'umbuchung haushaltskonto');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Umbuchung Haushaltskonto').first);
      expect(_imDialog(find.text('Wieder als Ausgabe führen')), findsOneWidget);
      await tester.ensureVisible(_feld('Datum'));
      await tester.enterText(_feld('Datum'), '15.06.2025');
      await tester.enterText(_feld('Betrag'), '350');
      await tester.pumpAndSettle();
      expect(_baender(tester).length, greaterThanOrEqualTo(4));
      await _pruefeDialog(tester, 'Umbuchung, alle Bänder',
          ['Wieder als Ausgabe führen', 'Löschen', 'Abbrechen', 'Speichern']);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));

      // Ohne Beleg legt derselbe Platz einen an.
      await tester.enterText(find.byType(TextField).first, 'online-shop');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Online-Shop Bestellung'));
      await _pruefeDialog(tester, 'Buchung ohne Beleg',
          ['Löschen', 'Als Steuerbeleg …', 'Abbrechen', 'Speichern']);
      await _tippe(tester, _imDialog(find.text('Als Steuerbeleg …')));
      expect(find.byType(BelegAusZahlungDialog), findsOneWidget);
      await _pruefeDialog(tester, 'Beleg aus der Buchung', ['Abbrechen', 'Speichern']);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));
      expect(find.byType(BuchungDialog), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der Zahlungsdialog mit allen Bändern und dem Weg zum Steuerbeleg',
        (tester) async {
      await starte(tester);
      await _modul(tester, 'Verträge');
      await _tippe(tester, find.text(langerVertrag).first);
      await _tippe(tester, find.text('18.11.2026'));
      expect(find.byType(ZahlungDialog), findsOneWidget);
      expect(_baender(tester), contains(contains('Dazu gibt es einen Steuerbeleg vom')));
      const knoepfe = ['Löschen', 'Steuerbeleg öffnen', 'Abbrechen', 'Speichern'];
      expect(_imDialog(_tooltip(langerVertrag)), findsWidgets);
      await _pruefeDialog(tester, 'Zahlung mit Beleg', knoepfe);
      await pruefeBelegUndLoeschen(tester, 'Zahlung', kaestchen: 1);

      await tester.ensureVisible(_feld('Datum'));
      await tester.enterText(_feld('Datum'), '15.06.2025');
      await tester.enterText(_feld('Betrag'), '350');
      await tester.pumpAndSettle();
      expect(_baender(tester).join(' '), allOf(
        contains('abgestimmt'),
        contains('Das Jahr 2025 ist schon abgeschlossen'),
      ));
      expect(_baender(tester).join(' '), contains('Der Steuerbeleg vom'));
      await _pruefeDialog(tester, 'Zahlung, alle Bänder', [
        'Speichere zuerst deine Änderungen und öffne die Zahlung dann noch einmal.',
        ...knoepfe,
      ]);
      await _tippe(tester, _imDialog(find.text('Abbrechen')));

      // Ohne Beleg legt derselbe Platz einen an.
      await _tippe(tester, find.text('Alle Verträge'));
      await _tippe(tester, find.text('Strom Stadtwerke').first);
      await _tippe(tester, find.text('03.11.2026'));
      await _pruefeDialog(tester, 'Zahlung ohne Beleg',
          ['Löschen', 'Als Steuerbeleg …', 'Abbrechen', 'Speichern']);
      await _tippe(tester, _imDialog(find.text('Als Steuerbeleg …')));
      expect(
        _imDialog(find.textContaining('vom 03.11.2026 über ${euro(95)}')),
        findsOneWidget,
      );
      await _pruefeDialog(tester, 'Beleg aus der Zahlung', ['Abbrechen', 'Speichern']);
      await beendeApp(tester);
    });
  });
}
