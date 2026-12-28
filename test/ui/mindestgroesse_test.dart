// Das Fenster lässt sich nicht kleiner als 1100 × 700 ziehen. Jedes Modul
// muss bei dieser Größe ohne Überlauf auskommen.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart' show buchungstypAusgabe;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/data/vorauszahlungen_repository.dart' show vorauszahlungAus;
import 'package:finanzplanung/domain/steuer/abgabe.dart' show Pflichtgrund;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart' show Vorauszahlung;
import 'package:finanzplanung/domain/termine/termine.dart' show Terminart;
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart' show Bewilligung;
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart'
    show parameterlieferungenProvider;
import 'package:finanzplanung/ui/einstellungen/einstellungen_screen.dart';
import 'package:finanzplanung/ui/hilfe/hilfe_screen.dart';
import 'package:finanzplanung/ui/hilfe/hilfethemen.dart';
import 'package:finanzplanung/ui/jahresabschluss/abrechnungen_uebernehmen_dialog.dart';
import 'package:finanzplanung/ui/rente/rente_screen.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/beleg_aus_zahlung.dart';
import 'package:finanzplanung/ui/steuer/erklaerung_dialoge.dart';
import 'package:finanzplanung/ui/steuer/erklaerungskarte.dart';
import 'package:finanzplanung/ui/steuer/steuer_dialoge.dart' show HaushaltDialog;
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlung_dialoge.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungskarte.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/personentabelle.dart';
import 'package:finanzplanung/ui/widgets/planjahrfehler.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/tabellenkopf.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungskarte.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_dialoge.dart' show ZuschussHaushaltDialog;
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_screen.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'bescheid_daten.dart';
import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'steuermodul.dart';
import 'test_app.dart';

/// Ein Text steht ganz da: nicht über seine Zeilen hinaus gekürzt und – wenn
/// er nicht umbrechen darf – so breit, wie er sein will.
void _ganz(WidgetTester tester, Finder text, String wo) {
  expect(text, findsWidgets, reason: wo);
  for (final element in text.evaluate()) {
    final absatz = element.renderObject! as RenderParagraph;
    expect(absatz.didExceedMaxLines, isFalse, reason: wo);
    if (absatz.maxLines == 1 || !absatz.softWrap) {
      expect(
        absatz.size.width,
        greaterThanOrEqualTo(absatz.getMaxIntrinsicWidth(double.infinity) - 0.5),
        reason: wo,
      );
    }
  }
}

/// Ein Text bleibt in einer Zeile und endet, wenn er zu lang ist, mit „…“.
void _einzeilig(WidgetTester tester, Finder text, String wo) {
  expect(text, findsOneWidget, reason: wo);
  final absatz = text.evaluate().single.renderObject! as RenderParagraph;
  expect((absatz.maxLines, absatz.overflow), (1, TextOverflow.ellipsis), reason: wo);
}

/// Ob ein Tooltip um [element] genau diesen [text] zeigt.
bool _ganzImTooltip(Element element, String text) {
  var gefunden = false;
  element.visitAncestorElements((e) {
    gefunden = switch (e.widget) { Tooltip(:final message) => message == text, _ => false };
    return !gefunden;
  });
  return gefunden;
}

/// Ob ein Text ohne „…“ abgeschnitten ist, weil sein Kasten zu klein ist.
bool _abgeschnitten(RenderParagraph p) =>
    p.textSize.height > p.size.height + 0.5 || p.textSize.width > p.size.width + 0.5;

/// Ein Text steht ganz da und liegt waagrecht im Fenster.
void _ganzImFenster(WidgetTester tester, Finder text, String wo) {
  _ganz(tester, text, wo);
  for (final element in text.evaluate()) {
    final rect = tester.getRect(find.byWidget(element.widget).first);
    expect(rect.left, greaterThanOrEqualTo(0), reason: wo);
    expect(rect.right, lessThanOrEqualTo(1100), reason: wo);
  }
}

/// Die einmaligen Posten am 03.03.2027 in jedem Zustand, mit dem Tag „offen ab“
/// 20.12.2026 – wie im Figma-Entwurf der Liste, dazu ein sehr langer Name.
Future<void> _alleZustaende(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-12-20');
  Future<void> posten(
    String name,
    DateTime faelligAm,
    double betrag, {
    String quelle = '',
    bool beruecksichtigen = true,
    DateTime? bezahltAm,
    double? istBetrag,
  }) =>
      db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: name,
            faelligAm: Value(faelligAm),
            betrag: betrag,
            quelle: Value(quelle),
            beruecksichtigen: Value(beruecksichtigen),
            bezahltAm: Value(bezahltAm),
            istBetrag: Value(istBetrag),
          ));
  await posten('Kfz-Steuer-Nachforderung (Beispiel)', DateTime.utc(2026, 10, 15), -35,
      beruecksichtigen: false);
  // Vor dem Tag „offen ab“ fällig: vergangen.
  await posten('Nebenkostenabrechnung', DateTime.utc(2026, 11, 14), -242.25,
      quelle: 'Blatt Nebenkosten (Zahlung ca. 30 Tage nach Zugang)');
  // Danach, aber im Vorjahr fällig: überfällig und hinter „Frühere anzeigen“.
  await posten('Schornsteinfeger', DateTime.utc(2026, 12, 28), -96);
  await posten('Rundfunkbeitrag Nachzahlung', DateTime.utc(2027, 1, 15), -55.08,
      bezahltAm: DateTime.utc(2027, 1, 15));
  // Mit Jahreszahl im Namen: Die Übernahme benennt ihn um, und das Ist wechselt
  // die Richtung.
  await posten('Wasser und Abwasser 2026', DateTime.utc(2027, 2, 10), -150,
      bezahltAm: DateTime.utc(2027, 2, 12), istBetrag: 25);
  await posten('Jahresabrechnung Kaltwasser', DateTime.utc(2027, 2, 15), -131.31,
      quelle: 'Blatt Zähler');
  await posten('Jahresabrechnung Gas Heizung', DateTime.utc(2027, 2, 15), -167.57,
      quelle: 'Blatt Zähler', bezahltAm: DateTime.utc(2027, 2, 20), istBetrag: -180);
  await posten('Zahnarzt Eigenanteil', DateTime.utc(2027, 2, 20), -120,
      bezahltAm: DateTime.utc(2027, 2, 25), istBetrag: 30);
  await posten(
    'Nachzahlung aus der Betriebskostenabrechnung für die Wohnung im Erdgeschoss mit Garage '
    'und Gartenanteil',
    DateTime.utc(2027, 3, 20),
    -310.4,
    quelle: 'Schreiben der Hausverwaltung vom Februar mit allen Anlagen und der Aufstellung '
        'der umlagefähigen Kosten',
  );
  await posten('Einkommensteuer 2026', DateTime.utc(2027, 6, 30), 4621.25,
      quelle: 'Blatt Steuer');
  await posten('Jahresabrechnung Strom Haushalt', DateTime.utc(2027, 7, 16), 112.4,
      quelle: 'Blatt Zähler');
}

void main() {
  testWidgets('jedes Modul passt in ein Fenster von 1100 × 700', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Start');

    for (final modul in Modul.values) {
      final eintrag = find.descendant(
        of: find.byType(Seitenleiste),
        matching: find.text(modul.titel),
      );
      // Bei 700 Höhe rollt die Seitenleiste.
      await tester.ensureVisible(eintrag);
      await tester.pumpAndSettle();
      await tester.tap(eintrag);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: modul.titel);
    }
    await beendeApp(tester);
  });

  testWidgets('Termine, Verlauf und ihre Dialoge passen in 1100 × 700', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    Future<void> tippe(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await tester.pumpAndSettle();
    }

    Future<void> suchen(String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pumpAndSettle();
    }

    void ohneUeberlauf(String wo) => expect(tester.takeException(), isNull, reason: wo);
    Finder imDialog(String text) =>
        find.descendant(of: find.byType(Dialog), matching: find.text(text));

    await tippe(
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Termine & Fristen')),
    );
    ohneUeberlauf('Liste mit Häkchen');

    await suchen('freistellungsauftrag');
    await tippe(find.byTooltip('Abhaken'));
    // Der knappste Fall: ein Fehler unter „Erledigt am“.
    await tester.enterText(find.widgetWithText(TextFormField, 'Erledigt am'), '04.12.2026');
    await tippe(find.text('Abhaken'));
    expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
    ohneUeberlauf('Termin erledigt');
    await tester.enterText(find.widgetWithText(TextFormField, 'Erledigt am'), '03.12.2026');
    await tester.enterText(find.widgetWithText(TextFormField, 'Notiz'), 'Bei beiden Banken');
    await tippe(find.text('Abhaken'));

    await suchen('Kündigungsfrist: Strom');
    await tippe(find.byTooltip('Läuft weiter oder gekündigt'));
    ohneUeberlauf('Zeilenmenü');
    await tippe(find.text('Läuft weiter …'));
    ohneUeberlauf('Frist geprüft – läuft weiter');
    await tippe(find.text('Abbrechen'));

    await suchen('pflichtabgabe');
    await tippe(find.byTooltip('Abhaken'));
    expect(imDialog('Steuererklärung 2026 abgegeben'), findsOneWidget);
    ohneUeberlauf('Steuererklärung abgegeben');
    await tippe(find.text('Abbrechen'));

    // Zwei Hinweise übereinander.
    await tester.runAsync(
      () => db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: 2026,
            person: 'Gemeinsam',
            bescheidVom: Value(DateTime.utc(2026, 12, 1)),
            bescheidErgebnis: const Value(-450),
          )),
    );
    await tester.pumpAndSettle();
    for (final suche in ['Steuerbescheid', 'Steuernachzahlung']) {
      await suchen(suche);
      await tippe(find.byTooltip('Abhaken'));
      expect(imDialog('Termin erledigt'), findsOneWidget);
      ohneUeberlauf('Termin erledigt mit Hinweis: $suche');
      await tippe(find.text('Abbrechen'));
    }

    await suchen('');
    await tippe(find.widgetWithText(AuswahlChip, 'Eigene Termine'));
    ohneUeberlauf('Eigene Termine');
    await tippe(find.widgetWithText(AuswahlChip, 'Erledigt'));
    ohneUeberlauf('Verlauf');
    await tippe(find.text('Freistellungsauftrag & Sparer-Pauschbetrag prüfen'));
    expect(imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
    ohneUeberlauf('Erledigten Termin bearbeiten');
    await tippe(find.text('Zurücknehmen'));
    expect(find.text('Haken zurücknehmen?'), findsOneWidget);
    ohneUeberlauf('Haken zurücknehmen?');
    await tippe(find.text('Abbrechen').last);
    await tippe(find.text('Abbrechen'));

    await tippe(find.byTooltip('Benachrichtigungen'));
    expect(imDialog('Benachrichtigungen'), findsWidgets);
    ohneUeberlauf('Benachrichtigungen');
    await tippe(find.text('Abbrechen'));

    // Der Termindialog im knappsten Fall: „alle … Monate“ mit zwei Fehlern
    // und einer vierzeiligen Notiz.
    await tippe(find.text('Neuer Termin'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Termin'), 'Personalausweis');
    await tester.enterText(find.widgetWithText(TextFormField, 'Datum'), '15.03.2027');
    await tippe(find.byType(DropdownButtonFormField<int?>));
    await tippe(find.text('alle … Monate').last);
    await tester.enterText(find.widgetWithText(TextFormField, 'Abstand'), '0');
    await tester.enterText(find.widgetWithText(TextFormField, 'Bis'), '01.01.2027');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notiz'),
      'Erste Zeile\nZweite Zeile\nDritte Zeile\nVierte Zeile',
    );
    await tippe(find.text('Speichern'));
    expect(find.text('Ganze Zahl von 1 bis 240'), findsOneWidget);
    expect(find.text('„Bis“ liegt vor dem Datum'), findsOneWidget);
    ohneUeberlauf('Termindialog');
    await tippe(find.text('Abbrechen'));
    await beendeApp(tester);
  });

  testWidgets('die leeren Termine passen in 1100 × 700', (tester) async {
    await starteApp(tester);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Termine & Fristen')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Termine'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('die Startseite mit Terminen, Hinweisen und Bestand passt in 1100 × 700',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      // Ein Konto mit Anfangsstand bringt die Zeile „Kontostand 31.12. (Prognose)“.
      await (db.update(db.konten)..where((k) => k.bestand.equals(true))).write(KontenCompanion(
        anfangsstand: const Value(2000),
        anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
      ));
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    void ohneUeberlauf(String wo) => expect(tester.takeException(), isNull, reason: wo);
    Future<void> zeige(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
    }

    Finder texteIn(Finder f) => find.descendant(of: f, matching: find.byType(Text));
    ohneUeberlauf('Startseite');

    // „Nächste Termine“: sechs Zeilen und die Fußzeile „+ n weitere …“.
    final termine = dashboardKarte('Nächste Termine');
    final chips = find.descendant(of: termine, matching: find.byType(StatusChip));
    expect(chips, findsNWidgets(6));
    final weitere = find.descendant(of: termine, matching: find.textContaining('+ '));
    expect(tester.widget<Text>(weitere).data, matches(RegExp(r'^\+ \d+ weitere ')));
    await zeige(weitere);
    _ganzImFenster(tester, find.descendant(of: termine, matching: find.text('Nächste Termine')),
        'Titel der Terminkarte');
    _ganzImFenster(tester, find.descendant(of: termine, matching: find.text('Alle Termine')),
        'Alle Termine');
    _ganzImFenster(tester, weitere, 'Fußzeile der Terminkarte');
    _ganzImFenster(tester, texteIn(chips), 'Chips der Terminkarte');
    ohneUeberlauf('Nächste Termine');

    // „Hinweise“ zugeklappt: Was in Ordnung ist, steht in einer Zeile.
    final hinweise = dashboardKarte('Hinweise');
    final inOrdnung = find.byKey(const ValueKey('hinweise_in_ordnung'));
    await zeige(inOrdnung);
    _ganzImFenster(tester, texteIn(inOrdnung), 'Zeile „… in Ordnung“');
    _ganzImFenster(tester, find.text('Einmalige Posten: überfällig'), 'Hinweis einmalige Posten');
    _ganzImFenster(
      tester,
      texteIn(find.descendant(of: hinweise, matching: find.byType(StatusChip))),
      'Chips der Hinweise, zugeklappt',
    );
    ohneUeberlauf('Hinweise zugeklappt');

    await klappeHinweiseAuf(tester);
    ohneUeberlauf('Hinweise aufgeklappt');
    final alleChips = find.descendant(of: hinweise, matching: find.byType(StatusChip));
    await zeige(alleChips.last);
    _ganzImFenster(tester, texteIn(alleChips), 'Chips der Hinweise, aufgeklappt');
    _ganzImFenster(tester, texteIn(inOrdnung), 'Zeile „… in Ordnung“ aufgeklappt');

    // „Bestand und Schulden“ mit allen sieben Zeilen.
    final bestand = dashboardKarte('Bestand und Schulden');
    final zeilen = find.descendant(of: bestand, matching: find.byType(Kennzahlzeile));
    expect(
      [for (final z in tester.widgetList<Kennzahlzeile>(zeilen)) z.bezeichnung],
      [
        'Kontostand 31.12. (Plan)',
        'Kontostand 31.12. (Prognose)',
        'Nettovermögen',
        'Restschuld Kredite',
        'Davon getilgt',
        'Kreditraten pro Monat',
        'Zinsen im Planjahr',
      ],
    );
    await zeige(zeilen.last);
    _ganzImFenster(tester, texteIn(zeilen), 'Bestand und Schulden');
    ohneUeberlauf('Bestand und Schulden');
    await beendeApp(tester);
  });

  testWidgets('einmalige Posten, ihre Dialoge, die Übernahme und die Toleranz passen in '
      '1100 × 700', (tester) async {
    await starteApp(tester, uhr: () => DateTime(2027, 3, 3, 9), vorbereiten: _alleZustaende);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    Future<void> tippe(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await tester.pumpAndSettle();
    }

    Future<void> zeige(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
    }

    void ohneUeberlauf(String wo) => expect(tester.takeException(), isNull, reason: wo);
    Finder imDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);
    Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
    Finder modul(String titel) =>
        find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel));
    Finder zeile(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
    Finder inZeile(String name, Finder ziel) => find.descendant(of: zeile(name), matching: ziel);
    // Knöpfe am unteren Rand eines Dialogs bleiben im Fenster.
    void knopfImFenster(String knopf) =>
        expect(tester.getRect(imDialog(find.text(knopf))).bottom, lessThanOrEqualTo(700),
            reason: knopf);

    // Die Liste „Einmalige Posten“ mit allen Zuständen.
    await tippe(modul('Jahresplan'));
    final fruehere = find.text('Frühere anzeigen (3, davon 1 überfällig)');
    await zeige(fruehere);
    _ganzImFenster(tester, fruehere, 'Frühere anzeigen');
    _ganzImFenster(tester, find.text('Neuer einmaliger Posten'), 'Neuer einmaliger Posten');
    ohneUeberlauf('Liste, Frühere ausgeblendet');
    await tippe(fruehere);
    expect(find.text('Frühere ausblenden'), findsOneWidget);
    for (final chip in ['Offen', 'Überfällig', 'Bezahlt', 'Vergangen']) {
      final text = find.descendant(of: find.byType(StatusChip), matching: find.text(chip));
      await zeige(text.first);
      _ganz(tester, text, 'Chip „$chip“');
    }
    // Die Abweichung der Gasabrechnung und ein Name, der mit „…“ endet.
    _ganz(tester, find.text('-12,43\u00A0€'), 'Abweichung');
    _einzeilig(tester, find.textContaining('Nachzahlung aus der Betriebskostenabrechnung'),
        'langer Name');
    ohneUeberlauf('Liste mit allen Zuständen');

    // Der große Dialog mit allen Pflichtfehlern zugleich.
    await tippe(find.text('Neuer einmaliger Posten'));
    await tester.enterText(feld('Tatsächlicher Betrag'), 'abc');
    await tippe(imDialog(find.text('Speichern')));
    for (final fehler in [
      'Pflichtfeld',
      'Bitte ein Datum angeben',
      'Zum tatsächlichen Betrag gehört ein Datum',
    ]) {
      expect(find.text(fehler), findsOneWidget, reason: fehler);
    }
    expect(find.text('Betrag angeben, z. B. 180,00'), findsNWidgets(2));
    for (final text in [
      'Pflichtfeld',
      'Bitte ein Datum angeben',
      'Zum tatsächlichen Betrag gehört ein Datum',
      'Betrag angeben, z. B. 180,00',
      'Ausgabe / Nachzahlung',
    ]) {
      await zeige(find.text(text).first);
      _ganzImFenster(tester, find.text(text), 'Großer Dialog: $text');
    }
    knopfImFenster('Speichern');
    expect(tester.getRect(imDialog(find.text('Neuer einmaliger Posten'))).top,
        greaterThanOrEqualTo(0));
    ohneUeberlauf('Neuer einmaliger Posten mit allen Fehlern');
    await tippe(imDialog(find.text('Abbrechen')));

    // Der kleine Dialog: „Bezahlt am“ morgen ist ein Fehler.
    await tippe(inZeile('Jahresabrechnung Kaltwasser', find.byTooltip('Abhaken')));
    expect(imDialog(find.text('Einmaligen Posten abhaken')), findsOneWidget);
    await tester.enterText(feld('Bezahlt am'), '04.03.2027');
    await tippe(imDialog(find.text('Abhaken')));
    for (final text in [
      'Einmaligen Posten abhaken',
      '„Jahresabrechnung Kaltwasser“ · fällig am 15.02.2027 · geplant -131,31\u00A0€',
      'Das Datum liegt in der Zukunft',
      'Leer: wie geplant. Kam Geld zurück: mit Minus',
    ]) {
      _ganzImFenster(tester, imDialog(find.text(text)), 'Abhaken: $text');
    }
    knopfImFenster('Abhaken');
    ohneUeberlauf('Einmaligen Posten abhaken mit Fehler');
    await tippe(imDialog(find.text('Abbrechen')));
    expect(find.byType(Dialog), findsNothing);

    // Die Rückfrage beim Zurücknehmen eines Hakens mit abweichendem Betrag.
    await tippe(inZeile('Jahresabrechnung Gas Heizung', find.byTooltip('Zurücknehmen')));
    const rueckfrage = '„Jahresabrechnung Gas Heizung“ ist danach nicht mehr abgehakt. Datum und '
        'tatsächlicher Betrag gehen verloren.';
    _ganzImFenster(tester, find.text('Haken zurücknehmen?'), 'Rückfrage, Titel');
    _ganzImFenster(tester, find.text(rueckfrage), 'Rückfrage, Text');
    ohneUeberlauf('Haken zurücknehmen? in der Liste');
    await tippe(find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);

    // Die Übernahme schlägt für die Gasabrechnung den tatsächlichen Betrag vor.
    unawaited(zeigeAbrechnungenUebernehmen(tester.element(find.byType(AppShell)), 2027));
    await tester.pumpAndSettle();
    _ganzImFenster(tester, find.text('Einmalige Posten ins Jahr 2028 übernehmen'),
        'Übernahme, Titel');
    final ausIst = find.text('15.02.2027 → 15.02.2028 · Nachzahlung · Betrag laut Ist');
    await zeige(ausIst);
    _ganzImFenster(tester, ausIst, 'Übernahme, Vorschlag aus dem Ist');
    expect(imDialog(find.text('180,00')), findsOneWidget);
    // Umbenannt und mit gewechselter Richtung: Richtung und „Betrag laut Ist“
    // bleiben trotz der Herkunft ganz sichtbar.
    final umbenannt = find.text('aus „Wasser und Abwasser 2026“ · 10.02.2027 → 10.02.2028 · '
        'Guthaben · Betrag laut Ist');
    await zeige(umbenannt);
    _ganzImFenster(tester, umbenannt, 'Übernahme, umbenannter Vorschlag aus dem Ist');
    expect(imDialog(find.text('25,00')), findsOneWidget);
    knopfImFenster('Übernehmen');
    ohneUeberlauf('Einmalige Posten übernehmen');
    await tippe(imDialog(find.text('Abbrechen')));

    // Die Terminliste: das Häkchen am Termin „Abrechnung: …“.
    await tippe(modul('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'abrechnung:');
    await tester.pumpAndSettle();
    const kaltwasser = 'Abrechnung: Jahresabrechnung Kaltwasser';
    final haekchen = inZeile(kaltwasser, find.byTooltip('Abhaken'));
    await zeige(haekchen);
    expect(tester.getRect(haekchen).right, lessThanOrEqualTo(1100), reason: 'Häkchen');
    // Im schmalen Fenster ist die Spalte „Termin / Frist“ schmal: Der Termin
    // endet mit „…“, wie jeder lange Name.
    _einzeilig(tester, find.text(kaltwasser), 'Termin „Abrechnung: …“');
    _ganz(tester, inZeile(kaltwasser, find.text('Überfällig')), 'Chip des Termins');
    ohneUeberlauf('Terminliste mit einmaligen Posten');

    // „Erledigt“: der abgehakte Posten mit der Notiz zum tatsächlichen Betrag.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    await tippe(find.widgetWithText(AuswahlChip, 'Erledigt'));
    const gas = 'Abrechnung: Jahresabrechnung Gas Heizung';
    const notiz = 'Tatsächlich -180,00\u00A0€ statt -167,57\u00A0€';
    await zeige(find.text(notiz));
    final zuruecknehmen = inZeile(gas, find.byTooltip('Zurücknehmen'));
    await zeige(zuruecknehmen);
    expect(tester.getRect(zuruecknehmen).right, lessThanOrEqualTo(1100),
        reason: 'Zurücknehmen im Verlauf');
    _einzeilig(tester, find.text(gas), 'Verlauf, Termin');
    _einzeilig(tester, find.text(notiz), 'Verlauf, Notiz');
    ohneUeberlauf('Verlauf mit Posten');

    // „Abgehakten Posten bearbeiten“ und die Rückfrage aus dem Dialog.
    await tippe(find.text(gas));
    for (final text in [
      'Abgehakten Posten bearbeiten',
      '„Jahresabrechnung Gas Heizung“ · fällig am 15.02.2027 · geplant -167,57\u00A0€',
      'Bei einem Guthaben: Tag der Gutschrift',
    ]) {
      _ganzImFenster(tester, imDialog(find.text(text)), 'Bearbeiten: $text');
    }
    knopfImFenster('Speichern');
    ohneUeberlauf('Abgehakten Posten bearbeiten');
    await tippe(find.widgetWithText(TextButton, 'Zurücknehmen'));
    _ganzImFenster(tester, find.text(rueckfrage), 'Rückfrage aus dem Dialog');
    ohneUeberlauf('Haken zurücknehmen? aus dem Dialog');
    await tippe(find.text('Abbrechen').last);
    await tippe(imDialog(find.text('Abbrechen')));
    expect(find.byType(Dialog), findsNothing);

    // Einstellungen: der Satz zu „Toleranz Zahlungen“.
    await tippe(modul('Einstellungen'));
    final toleranz =
        find.text('Nach mehr als so vielen Tagen Verzug gilt eine Vertragszahlung als überfällig');
    await zeige(toleranz);
    _ganzImFenster(tester, toleranz, 'Toleranz Zahlungen');
    ohneUeberlauf('Einstellungen');
    await tippe(find.text('Toleranz Zahlungen'));
    _ganzImFenster(
      tester,
      imDialog(find.text('Eine Zahlung darf so viele Tage nach ihrer Fälligkeit eingehen, bevor '
          'der Zahlungscheck warnt. So lange heißt „Beitrag fällig“ in den Terminen noch '
          '„Dringend“, danach „Überfällig“.')),
      'Toleranz Zahlungen, Dialog',
    );
    ohneUeberlauf('Toleranz Zahlungen, Dialog');
    await tippe(imDialog(find.text('Abbrechen')));
    await beendeApp(tester);
  });

  testWidgets('die aufgeklappten Hilfethemen passen in 1100 × 700', (tester) async {
    await starteApp(tester);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hilfe'));
    await tester.pumpAndSettle();
    for (final thema in hilfethemen) {
      final titel = find.text(thema.titel);
      await tester.ensureVisible(titel);
      await tester.pumpAndSettle();
      final text = find.textContaining(thema.text, skipOffstage: false);
      // Das erste Thema steht schon offen.
      if (text.evaluate().isEmpty) await tester.tap(titel);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: thema.titel);
      expect(text, findsOneWidget, reason: thema.titel);
      final absatz = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText), skipOffstage: false),
      );
      expect(absatz.didExceedMaxLines, isFalse, reason: thema.titel);
      // Auch die Knöpfe zu den Modulen unter dem Text sind zu erreichen.
      for (final modul in thema.module) {
        final knopf = find.descendant(
          of: find.byType(HilfeScreen),
          matching: find.widgetWithText(TextButton, modul.titel, skipOffstage: false),
        );
        await tester.ensureVisible(knopf);
        await tester.pumpAndSettle();
        expect(knopf.hitTestable(), findsOneWidget, reason: '${thema.titel}: ${modul.titel}');
        _ganzImFenster(tester, find.descendant(of: knopf, matching: find.text(modul.titel)),
            '${thema.titel}: ${modul.titel}');
      }
    }
    await beendeApp(tester);
  });

  group('Steuerjahr und Zuschüsse in 1100 × 700:', () {
    const lang = ('Markus mit einem sehr langen Anzeigenamen', 'Petra mit einem noch längeren '
        'Anzeigenamen');

    /// Die Beispieldaten am 20.05.2027 mit zwei Erklärungen für 2026. Petra bekommt
    /// neben dem Lohn eine Rente – der Pflichtgrund mit dem längsten Text am Termin.
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      (String, String) namen = const ('Markus', 'Petra'),
      DateTime? am,
      Future<void> Function(AppDatenbank db)? dazu,
      List<Override> ueberschreiben = const [],
    }) async {
      final db = await starteApp(
        tester,
        uhr: () => am ?? DateTime(2027, 5, 20, 9),
        ueberschreiben: ueberschreiben,
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');
          await db.setzeEinstellung(Einstellung.steuerjahr, '2026');
          for (final (rolle, name) in [('Person 1', namen.$1), ('Person 2', namen.$2)]) {
            await (db.update(db.personen)..where((p) => p.person.equals(rolle)))
                .write(PersonenCompanion(name: Value(name)));
            await db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
                  steuerjahr: 2026,
                  person: rolle,
                  bruttolohn: const Value(38000),
                  lohnsteuer: const Value(4200),
                ));
            await db.into(db.rentenangaben).insertOnConflictUpdate(RentenangabenCompanion.insert(
                  person: rolle,
                  rentenbeginn: Value(DateTime.utc(2025, 1, 1)),
                  betriebsrente: const Value(400),
                ));
          }
          await dazu?.call(db);
        },
      );
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      return db;
    }

    Future<void> tippe(WidgetTester tester, Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await tester.pumpAndSettle();
    }

    Future<void> modul(WidgetTester tester, String titel) async {
      // Bei 700 Höhe rollt die Seitenleiste; was weit weg ist, entsteht erst dabei.
      final leiste = find.byType(Seitenleiste);
      final liste = find.descendant(of: leiste, matching: find.byType(Scrollable)).first;
      tester.state<ScrollableState>(liste).position.jumpTo(0);
      await tester.pumpAndSettle();
      final eintrag = find.descendant(of: leiste, matching: find.text(titel));
      await tester.scrollUntilVisible(eintrag, 100, scrollable: liste);
      await tippe(tester, eintrag);
    }

    Future<void> bereich(WidgetTester tester, String name) =>
        tippe(tester, find.widgetWithText(AuswahlChip, name));

    /// Tippt im Modul Steuer auf [ziel], auch wenn es erst beim Rollen entsteht.
    Future<void> tippeImModul(WidgetTester tester, Finder ziel, {double schritt = 200}) async {
      await tester.scrollUntilVisible(
        ziel,
        schritt,
        scrollable: find
            .descendant(of: find.byType(SteuerScreen), matching: find.byType(Scrollable))
            .first,
      );
      await tippe(tester, ziel);
    }

    Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
    Finder imDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);
    Finder inTabelle(Finder f) => find.descendant(of: find.byType(Datentabelle), matching: f);

    /// Kein Text unter [wo] ist gekürzt – auch keiner, der gerade weggerollt ist.
    /// Ohne [tabellen] zählen die Zellen einer [Datentabelle] nicht mit: Dort endet
    /// ein langer Name mit „…“. Mit [tooltip] darf enden, was sein Tooltip ganz zeigt.
    void nichtsGekuerzt(
      Finder wo,
      String was, {
      bool tabellen = true,
      bool tooltip = false,
    }) {
      final texte = find.descendant(of: wo, matching: find.byType(RichText), skipOffstage: false);
      expect(texte, findsWidgets, reason: was);
      for (final e in texte.evaluate()) {
        final absatz = e.renderObject! as RenderParagraph;
        final text = absatz.text.toPlainText();
        if (!tabellen && e.findAncestorWidgetOfExactType<Datentabelle>() != null) continue;
        expect(
          absatz.didExceedMaxLines && !(tooltip && _ganzImTooltip(e, text)),
          isFalse,
          reason: '$was: $text',
        );
        expect(_abgeschnitten(absatz), isFalse, reason: '$was, abgeschnitten: $text');
        expect(absatz.size.width, lessThanOrEqualTo(1100), reason: '$was: $text');
      }
    }

    /// Der offene Dialog läuft nicht über, kürzt nichts, und jeder der [knoepfe]
    /// lässt sich ins Bild rollen.
    Future<void> pruefeDialog(
      WidgetTester tester,
      String was,
      List<String> knoepfe, {
      bool tooltip = false,
    }) async {
      expect(tester.takeException(), isNull, reason: was);
      nichtsGekuerzt(find.byType(Dialog).last, was, tooltip: tooltip);
      for (final text in knoepfe) {
        final knopf = find
            .descendant(
              of: find.byType(Dialog).last,
              matching: find.text(text, skipOffstage: false),
            )
            .last;
        await tester.ensureVisible(knopf);
        await tester.pumpAndSettle();
        expect(knopf.hitTestable(), findsOneWidget, reason: '$was: $text');
        final rahmen = tester.getRect(knopf);
        expect(rahmen.top >= 0 && rahmen.bottom <= 700, isTrue, reason: '$was: $text');
      }
      expect(tester.takeException(), isNull, reason: was);
    }

    /// Öffnet einen Dialog zur Erklärung von Petra so, wie es ein Knopf der App tut.
    Future<void> oeffne(
      WidgetTester tester,
      Future<void> Function(
        BuildContext context,
        WidgetRef ref, {
        required int steuerjahr,
        required Belegperson person,
      }) dialog,
    ) async {
      final app = tester.element(find.byType(AppShell));
      unawaited(dialog(app, app as WidgetRef, steuerjahr: 2026, person: Belegperson.person2));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsWidgets);
    }

    testWidgets('Bescheid mit Nachzahlung und Posten, Frist und Abgabepflicht', (tester) async {
      await starte(tester);
      await oeffne(tester, zeigeBescheid);
      await pruefeDialog(tester, 'Bescheid, leer', ['Abbrechen', 'Bescheid eintragen']);
      await tester.enterText(feld('Bescheid vom'), '05.05.2027');
      await tester.pumpAndSettle();
      await tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Ergebnis'));
      await tippe(tester, find.text('Nachzahlung').last);
      await tester.enterText(feld('Betrag'), '1.450,30');
      await tester.pumpAndSettle();
      final uebernehmen = find.byKey(const ValueKey('Posten übernehmen'));
      await tippe(tester, uebernehmen);
      expect(find.textContaining('„Steuernachzahlung 2026 – Petra“, fällig am'), findsOneWidget);
      await pruefeDialog(
        tester,
        'Bescheid mit Nachzahlung und Posten',
        ['Abbrechen', 'Bescheid eintragen'],
      );
      await tippe(tester, find.widgetWithText(FilledButton, 'Bescheid eintragen'));
      expect(find.byType(Dialog), findsNothing);
      // Danach mit dem Posten, den die App angelegt hat, und dem Knopf zum Entfernen.
      await oeffne(tester, zeigeBescheid);
      await pruefeDialog(tester, 'Bescheid bearbeiten', ['Entfernen', 'Abbrechen', 'Speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await oeffne(tester, zeigeFristUndPflicht);
      expect(find.text('Frist und Abgabepflicht 2026 – Petra'), findsOneWidget);
      await tester.enterText(feld('Abweichende Frist'), '01.10.2027');
      await tester.pumpAndSettle();
      await pruefeDialog(tester, 'Frist und Abgabepflicht', ['Abbrechen', 'Speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    testWidgets('Arbeitslohn und Haushalt', (tester) async {
      await starte(tester);
      await modul(tester, 'Steuer');
      await tippeImModul(tester, find.widgetWithText(AuswahlChip, 'Arbeitslohn'));
      await tippeImModul(tester, find.text('Petra ändern'));
      await pruefeDialog(tester, 'Arbeitslohn', ['Abbrechen', 'Speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await tippeImModul(tester, find.widgetWithText(AuswahlChip, 'Übersicht'), schritt: -200);
      await tippeImModul(tester, find.text('Haushalt ändern'));
      await pruefeDialog(tester, 'Haushalt', ['Abbrechen', 'Speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    testWidgets('Arbeitslohn und Renten: der Kopf passt auch mit langen Namen und vorläufigem '
        'Lohn', (tester) async {
      await starte(
        tester,
        namen: lang,
        dazu: (db) => db
            .update(db.steuerangaben)
            .write(const SteuerangabenCompanion(vorlaeufig: Value(true))),
      );
      await modul(tester, 'Steuer');
      await tippeImModul(tester, find.widgetWithText(AuswahlChip, 'Arbeitslohn'));
      expect(tester.takeException(), isNull);
      _ganzImFenster(
        tester,
        inTabelle(find.text('vorläufig: ${lang.$1} und ${lang.$2}')),
        'Zusammenfassung',
      );
      for (final (chip, dialog) in [
        ('Arbeitslohn', 'Arbeitslohn'),
        ('Renten & Kapital', 'Renten'),
      ]) {
        await tippeImModul(tester, find.widgetWithText(AuswahlChip, chip), schritt: -200);
        for (final name in [lang.$1, lang.$2]) {
          final knopf = find
              .descendant(
                of: find.byType(Personentabelle).first,
                matching: find.text('$name ändern'),
              )
              .first;
          await tester.ensureVisible(knopf);
          await tester.pumpAndSettle();
          _ganzImFenster(tester, knopf, '$chip: $name');
          expect(knopf.hitTestable(), findsOneWidget, reason: '$chip: $name');
          await tester.tap(knopf);
          await tester.pumpAndSettle();
          expect(
            imDialog(find.textContaining('$dialog $name')),
            findsOneWidget,
            reason: '$chip: $name',
          );
          await tippe(tester, imDialog(find.text('Abbrechen')));
        }
      }
      await beendeApp(tester);
    });

    testWidgets('Arbeitslohn mit den Werten des Vorjahres und ein festgehaltener Haushalt',
        (tester) async {
      await starte(tester, dazu: (db) async {
        // Petras Lohn steht nur im Jahr davor.
        await (db.update(db.steuerangaben)..where((a) => a.person.equals('Person 2')))
            .write(const SteuerangabenCompanion(steuerjahr: Value(2025)));
        await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
              steuerjahr: const Value(2026),
              form: 'unverheiratet',
              kinder: 0,
              status1: 'Arbeitnehmer',
              status2: 'Arbeitnehmer',
              kirchensteuer1: false,
              kirchensteuer2: false,
              herkunft: 'bewusst',
              festgehaltenAm: DateTime.utc(2027, 3, 1),
            ));
      });
      await modul(tester, 'Steuer');
      await tippeImModul(tester, find.widgetWithText(AuswahlChip, 'Arbeitslohn'));
      await tippeImModul(tester, find.text('Petra ändern'));
      const uebernehmen = 'Werte aus 2025 übernehmen';
      expect(imDialog(find.text(uebernehmen)), findsOneWidget);
      await pruefeDialog(
        tester,
        'Arbeitslohn, noch leer',
        [uebernehmen, 'Abbrechen', 'Speichern'],
      );
      await tippe(tester, imDialog(find.text(uebernehmen)));
      expect(imDialog(find.textContaining('Werte aus 2025 übernommen.')), findsOneWidget);
      await pruefeDialog(tester, 'Arbeitslohn, übernommen', ['Abbrechen', 'Speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await tippeImModul(tester, find.widgetWithText(AuswahlChip, 'Übersicht'), schritt: -200);
      // Der Hinweis in den Zeilen darunter heißt ebenso.
      await tippeImModul(tester, find.widgetWithText(TextButton, 'Haushalt ändern'));
      await pruefeDialog(
        tester,
        'Haushalt, festgehalten',
        ['Wieder wie in den Einstellungen', 'Abbrechen', 'Speichern'],
      );
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    testWidgets('Terminliste mit zwei Erklärungen und langen Namen', (tester) async {
      final db = await starte(tester, namen: lang);
      await modul(tester, 'Termine & Fristen');
      await tester.enterText(find.byType(TextField).first, 'steuer');
      await tester.pumpAndSettle();
      for (final name in [lang.$1, lang.$2]) {
        final titel =
            'Steuererklärung 2026 – $name (Pflichtabgabe – ${Pflichtgrund.nebeneinkuenfte.kurz})';
        final termin = find.text(titel);
        await tester.ensureVisible(termin);
        await tester.pumpAndSettle();
        // Die Zeile hat nur Platz für den Anfang; ganz steht der Titel beim Zeigen.
        _einzeilig(tester, termin, titel);
        expect(inTabelle(tooltipMit(titel)), findsOneWidget);
        final zeile = find.ancestor(of: termin, matching: find.byType(InkWell)).first;
        _ganzImFenster(
          tester,
          find.descendant(
            of: find.descendant(of: zeile, matching: find.byType(StatusChip)),
            matching: find.byType(Text),
          ),
          'Status: $name',
        );
        final haken = find.descendant(of: zeile, matching: find.byTooltip('Abhaken'));
        expect(tester.getRect(haken).right, lessThanOrEqualTo(1100), reason: name);
        await tippe(tester, haken);
        await pruefeDialog(tester, 'Abgabe von $name', ['Abbrechen', 'Abgabe eintragen']);
        await tippe(tester, imDialog(find.text('Abbrechen')));
      }

      // Die beiden Termine nach dem Bescheid.
      await tester.runAsync(() => bescheid(db, Belegperson.person2, -1450.3));
      await tester.pumpAndSettle();
      for (final (suche, titel) in [
        ('steuerbescheid', 'Steuerbescheid 2026 prüfen – ${lang.$2}'),
        ('steuernachzahlung', 'Steuernachzahlung 2026 – ${lang.$2} (${euro(1450.3)})'),
      ]) {
        await tester.enterText(find.byType(TextField).first, suche);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(titel));
        await tester.pumpAndSettle();
        _einzeilig(tester, find.text(titel), titel);
        expect(inTabelle(tooltipMit(titel)), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('Jahresblatt und Startseite mit zwei Erklärungen', (tester) async {
      final db = await starte(
        tester,
        namen: lang,
        am: DateTime(2027, 9, 1, 9),
        dazu: (db) async {
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2026),
                einnahmen: 61200,
                ausgaben: 49500,
                gesamtvermoegen: 84500,
                schulden: 11320.15,
                planEinnahmen: const Value(60000),
                planAusgaben: const Value(48000),
                abgeschlossenAm: Value(DateTime.utc(2027, 2, 14)),
                steuerErgebnis: const Value(-1234.56),
                steuerSchaetzung: const Value(-1234.56),
                steuerVorlaeufig: const Value(true),
              ));
        },
      );

      Future<void> startseite(List<String> zeilen) async {
        await modul(tester, 'Dashboard');
        await klappeHinweiseAuf(tester);
        final hinweise = dashboardKarte('Hinweise');
        for (final text in zeilen) {
          final zeile = find.descendant(of: hinweise, matching: find.text(text));
          await tester.ensureVisible(zeile);
          await tester.pumpAndSettle();
          // Mit einem langen Namen endet die Zeile mit „…“ und steht beim Zeigen ganz da.
          if (tooltipMit(text).evaluate().isEmpty) {
            _ganzImFenster(tester, zeile, text);
          } else {
            expect(text, startsWith('Steuererklärung 2026 von '));
            _einzeilig(tester, zeile, text);
          }
        }
        _ganzImFenster(
          tester,
          find.descendant(
            of: find.descendant(of: hinweise, matching: find.byType(StatusChip)),
            matching: find.byType(Text),
          ),
          'Chips der Hinweise',
        );
        expect(tester.takeException(), isNull, reason: 'Startseite');
      }

      await startseite([
        'Steuererklärung 2026 von ${lang.$1}: Frist abgelaufen',
        'Steuererklärung 2026 von ${lang.$2}: Frist abgelaufen',
        'Steuer 2026: Ergebnis der Schätzung',
        'Jahr 2026: Steuer noch vorläufig',
      ]);
      await tester.runAsync(() => bescheid(db, Belegperson.person2, -1450.3, schaetzung: -1200));
      await tester.pumpAndSettle();
      await startseite([
        'Steuererklärung 2026 von ${lang.$1}: Frist abgelaufen',
        'Steuer 2026: Ergebnis mit 1 von 2 Bescheiden',
        'Jahr 2026: Steuer noch vorläufig',
      ]);

      await modul(tester, 'Jahresabschluss');
      await bereich(tester, 'Mehrjahresübersicht');
      await tippe(
        tester,
        find.descendant(of: find.byType(Datentabelle).first, matching: find.text('2026')),
      );
      expect(imDialog(find.text('1 von 2 Bescheiden eingetragen')), findsOneWidget);
      _ganz(tester, find.text('Steuer: Erstattung (+) / Nachzahlung (–)'), 'Steuerzeile');
      _ganz(tester, find.text('1 von 2 Bescheiden eingetragen'), 'Zahl der Bescheide');
      await pruefeDialog(
        tester,
        'Jahresblatt',
        [
          'Steuer: Bescheid von ${lang.$1} eintragen …',
          'Steuer: Bescheid von ${lang.$2} ansehen …',
          'Nebenkosten: Ergebnis laut Abrechnung eintragen …',
          'Schließen',
        ],
      );
      await tippe(tester, imDialog(find.text('Schließen')));
      await beendeApp(tester);
    });

    testWidgets('Startseite: Ein überlanger Name im Chip eines Hinweises endet mit „…“',
        (tester) async {
      final namen = ('Markus${' mit einem sehr langen Anzeigenamen' * 3}', 'Petra'
          '${' mit einem noch längeren Anzeigenamen' * 3}');
      await starte(tester, namen: namen);
      await modul(tester, 'Dashboard');
      await klappeHinweiseAuf(tester);
      expect(tester.takeException(), isNull);
      final chip = find.descendant(
        of: dashboardKarte('Hinweise'),
        matching: find.byWidgetPredicate((w) => w is StatusChip && w.text.contains(' +')),
      );
      final status = tester.widget<StatusChip>(chip).text;
      expect(status, anyOf(startsWith(namen.$1), startsWith(namen.$2)));
      _einzeilig(tester, find.text(status), status);
      nichtsGekuerzt(dashboardKarte('Hinweise'), 'Hinweise', tooltip: true);
      await beendeApp(tester);
    });

    // In der Schrift der App ist er auch im breiten Fenster länger als eine Zeile.
    testWidgets('im Jahresblatt ist der Erklärtext zu „Aus dem Ist neu berechnen“ ganz zu lesen',
        (tester) async {
      await starte(
        tester,
        dazu: (db) => db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 61200,
              ausgaben: 49500,
              gesamtvermoegen: 84500,
              schulden: 11320.15,
              abgeschlossenAm: Value(DateTime.utc(2027, 2, 14)),
            )),
      );
      await modul(tester, 'Jahresabschluss');
      await bereich(tester, 'Mehrjahresübersicht');
      await tippe(
        tester,
        find.descendant(of: find.byType(Datentabelle).first, matching: find.text('2026')),
      );
      final titel = find.text('Aus dem Ist neu berechnen');
      await tester.ensureVisible(titel);
      await tester.pumpAndSettle();
      nichtsGekuerzt(
        find.ancestor(of: titel, matching: find.byType(Column)).first,
        'Aus dem Ist neu berechnen',
      );
      await beendeApp(tester);
    });

    testWidgets('Nebenkosten mit festgehaltenen Beträgen und Zuschüsse', (tester) async {
      final db = await starte(tester, am: DateTime(2026, 12, 3, 8));
      await modul(tester, 'Zähler & Nebenkosten');
      await bereich(tester, 'Nebenkosten');
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      await pruefeDialog(tester, '§ 35a festhalten', ['Abbrechen', 'Festhalten']);
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      // Die Belege weichen danach von der Abrechnung ab, und ihre Kosten fehlen.
      await tester.runAsync(
        () => (db.update(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten')))
            .write(const SteuerbelegeCompanion(betrag: Value(1234.56))),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => db
            .update(db.nebenkostenpositionen)
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(0))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Hinweisband), findsNWidgets(2));
      nichtsGekuerzt(find.byType(Hinweisband), 'Bänder der Nebenkosten');
      nichtsGekuerzt(find.byType(NebenkostenKennzahlen), 'Kennzahlen');
      nichtsGekuerzt(find.byType(NebenkostenBereich), 'Nebenkosten', tabellen: false);
      expect(find.text('Festgehalten'), findsOneWidget);
      final loesen = find.text('Festhalten lösen');
      await tester.ensureVisible(loesen);
      await tester.pumpAndSettle();
      _ganzImFenster(tester, loesen, 'Festhalten lösen');
      expect(tester.takeException(), isNull, reason: 'Nebenkosten');

      await modul(tester, 'Zuschüsse');
      final bereiche = [
        for (final c in tester.widgetList<AuswahlChip>(find.byType(AuswahlChip))) c.text,
      ];
      expect(bereiche, isNotEmpty);
      for (final name in bereiche) {
        await bereich(tester, name);
        expect(tester.takeException(), isNull, reason: 'Zuschüsse, $name');
        nichtsGekuerzt(find.byType(ZuschuesseScreen), 'Zuschüsse, $name');
      }
      await beendeApp(tester);
    });

    testWidgets('die Kennzahlen der Nebenkosten sind ganz zu lesen und gleich hoch',
        (tester) async {
      await starte(tester, am: DateTime(2026, 12, 3, 8));
      await modul(tester, 'Zähler & Nebenkosten');
      await bereich(tester, 'Nebenkosten');
      nichtsGekuerzt(find.byType(NebenkostenKennzahlen), 'Kennzahlen der Nebenkosten');
      final karten =
          find.descendant(of: find.byType(NebenkostenKennzahlen), matching: find.byType(KpiKarte));
      expect(karten, findsNWidgets(4));
      final hoehen = {for (var i = 0; i < 4; i++) tester.getSize(karten.at(i)).height};
      expect(hoehen, hasLength(1));
      await beendeApp(tester);
    });

    testWidgets('beim Wohngeld ist „Monatliches Gesamteinkommen (Y)“ ganz zu lesen',
        (tester) async {
      await starte(tester, am: DateTime(2026, 12, 3, 8));
      await modul(tester, 'Zuschüsse');
      await bereich(tester, 'Wohngeld');
      expect(find.text('Monatliches Gesamteinkommen (Y)'), findsOneWidget);
      nichtsGekuerzt(find.byType(ZuschuesseScreen), 'Wohngeld');
      await beendeApp(tester);
    });

    const langeAusgabe = 'Steuervorauszahlung an das Finanzamt für Markus und Petra, viermal im '
        'Jahr vom gemeinsamen Konto, zuerst gezahlt im März und zuletzt gezahlt im Dezember';
    const langeNotiz = 'laut Bescheid vom 12.02.2026, Abschnitt Festsetzung der Vorauszahlungen, '
        'der Ordner mit den Unterlagen steht im Arbeitszimmer im zweiten Regal';
    const langerBeleg = 'Malerarbeiten in Flur, Treppenhaus und Arbeitszimmer mit allen '
        'Vorarbeiten und der Endreinigung';
    const kirchensteuerbeleg = 'Kirchensteuer (zusätzlich gezahlt)';

    /// Zwölf Raten für [jahr]: je vier von Markus, von Petra und gemeinsame, mit
    /// Ausgabe und Notiz; die ersten beiden jeder Reihe sind bezahlt.
    Future<void> zwoelfRaten(AppDatenbank db, int jahr) async {
      final ausgabe = await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: langeAusgabe,
            art: 'Fix',
            kategorie: 'Steuern',
            betrag: 825,
            intervall: 'vierteljährlich',
          ));
      for (final wer in ['Person 1', 'Person 2', 'Gemeinsam']) {
        for (final (i, monat) in [3, 6, 9, 12].indexed) {
          await db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
                steuerjahr: jahr,
                person: wer,
                faelligAm: DateTime.utc(jahr, monat, 10),
                einkommensteuer: const Value(12250),
                soli: const Value(605.5),
                kirchensteuer: const Value(1020.25),
                bezahltAm: Value(i < 2 ? DateTime.utc(jahr, monat, 9) : null),
                ausgabeId: Value(ausgabe),
                notiz: const Value(langeNotiz),
              ));
        }
      }
    }

    /// Eine offene Rate von Markus.
    Future<int> eineRate(AppDatenbank db, DateTime faelligAm, {double est = 250, String? wer}) =>
        db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
              steuerjahr: faelligAm.year,
              person: wer ?? 'Person 1',
              faelligAm: faelligAm,
              einkommensteuer: Value(est),
              soli: const Value(5),
              kirchensteuer: const Value(20),
            ));

    Future<int> steuerbeleg(
      AppDatenbank db,
      DateTime datum,
      String beschreibung, {
      String kategorie = 'Handwerkerleistungen (Arbeitskosten)',
      String person = 'Gemeinsam',
      int? buchung,
      int? zahlung,
    }) =>
        db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: datum,
              beschreibung: beschreibung,
              steuerkategorie: kategorie,
              person: Value(person),
              betrag: 480,
              notiz: const Value(langeNotiz),
              herkunft: Value(zahlung == null ? null : belegherkunftZahlung),
              buchungId: Value(buchung),
              zahlungId: Value(zahlung),
            ));

    final karte = find.byType(Vorauszahlungskarte);

    /// Karten und Bänder über den Bereichen stehen mit 24 Abstand untereinander,
    /// die Bänder unter sich mit 8.
    void pruefeAbstaende(WidgetTester tester, String was) {
      double oben(Finder f) => tester.getTopLeft(f).dy;
      double unten(Finder f) => tester.getBottomLeft(f).dy;
      Finder im(Finder f) =>
          find.descendant(of: find.byType(SteuerScreen), matching: f, skipOffstage: false);
      final baender = im(find.byType(Hinweisband));
      expect(oben(karte) - unten(find.byType(Erklaerungskarte, skipOffstage: false)), 24,
          reason: '$was: unter „Steuererklärung“');
      expect(oben(baender.first) - unten(karte), 24, reason: '$was: vor den Bändern');
      for (var i = 1; i < baender.evaluate().length; i++) {
        expect(oben(baender.at(i)) - unten(baender.at(i - 1)), 8, reason: '$was: Band $i');
      }
      final chip = im(find.widgetWithText(AuswahlChip, 'Übersicht'));
      expect(oben(chip) - unten(baender.last), 24, reason: '$was: vor den Bereichen');
    }

    for (final (fall, jahr, daten, baender) in <(
      String,
      int,
      Future<void> Function(AppDatenbank db),
      List<String>,
    )>[
      (
        'im Jahr danach',
        2026,
        (db) async {
          await zwoelfRaten(db, 2026);
          await eineRate(db, DateTime.utc(2025, 12, 10));
          await db
              .update(db.steuerangaben)
              .write(const SteuerangabenCompanion(vorlaeufig: Value(true)));
          await steuerbeleg(db, DateTime.utc(2026, 4, 1), 'Kirchensteuer',
              kategorie: kirchensteuerbeleg, person: 'Person 1');
        },
        [
          'Bei getrennten Erklärungen',
          'Der Arbeitslohn von',
          'nicht als bezahlt eingetragen und zählen nicht mit',
          'gemeinsame Vorauszahlungen eingetragen',
          'Es gibt auch einen Beleg',
          'Für 2025 ist noch 1 Rate',
        ],
      ),
      (
        'im laufenden Jahr',
        2027,
        (db) async {
          await db.setzeEinstellung(Einstellung.steuerjahr, '2027');
          await db.setzeEinstellung(Einstellung.haushaltsform, '');
          await zwoelfRaten(db, 2027);
          await eineRate(db, DateTime.utc(2025, 12, 10));
          await steuerbeleg(db, DateTime.utc(2027, 4, 1), 'Kirchensteuer',
              kategorie: kirchensteuerbeleg, person: 'Person 1');
        },
        [
          'Bei getrennten Erklärungen',
          'Die App nimmt an: nicht verheiratet',
          'fehlt der Arbeitslohn 2027',
          'gemeinsame Vorauszahlungen eingetragen',
          'in der Schätzung als geplant enthalten',
          'Es gibt auch einen Beleg',
          'Für 2025 ist noch 1 Rate',
        ],
      ),
    ]) {
      testWidgets('Steuer mit zwölf Raten, langen Namen und allen Bändern $fall',
          (tester) async {
        await starte(tester, namen: lang, dazu: daten);
        await modul(tester, 'Steuer');
        expect(tester.takeException(), isNull, reason: 'Steuer');
        expect(find.text('Vorauszahlungen ans Finanzamt $jahr'), findsOneWidget);
        final texte = [
          for (final b in tester.widgetList<Hinweisband>(find.descendant(
            of: find.byType(SteuerScreen),
            matching: find.byType(Hinweisband, skipOffstage: false),
          )))
            b.text,
        ];
        expect(texte, [for (final anfang in baender) contains(anfang)]);
        pruefeAbstaende(tester, 'zugeklappt');
        nichtsGekuerzt(find.byType(Hinweisband), 'Bänder');
        nichtsGekuerzt(find.byType(KpiKarte), 'Kennzahlen');

        // Eine überfällige Rate hinter der achten klappt die Karte von selbst auf.
        if (jahr == 2027) {
          await tippeImModul(tester, find.text('Alle 12 anzeigen'));
          expect(tester.takeException(), isNull, reason: 'alle Raten');
        }
        expect(
          find.descendant(
            of: karte,
            matching: find.text(jahr == 2027 ? 'offen' : 'überfällig – nicht abgehakt'),
          ),
          findsWidgets,
        );
        pruefeAbstaende(tester, 'aufgeklappt');
        nichtsGekuerzt(karte, 'Karte der Vorauszahlungen', tooltip: true);
        // Ausgabe und Notiz enden mit „…“ und stehen ganz im Tooltip.
        for (final satz in ['Ausgabe: $langeAusgabe', langeNotiz]) {
          final zeile = find.descendant(of: karte, matching: find.text(satz));
          expect(zeile, findsNWidgets(12));
          expect(
            tester.renderObjectList<RenderParagraph>(
              find.descendant(of: zeile, matching: find.byType(RichText)),
            ),
            everyElement(
              isA<RenderParagraph>().having((p) => p.didExceedMaxLines, 'gekürzt', isTrue),
            ),
          );
          expect(tooltipMit(satz), findsNWidgets(12));
        }
        // Jede Rate lässt sich bis zur letzten bedienen.
        for (final knopf in ['Bezahlt …', 'Weniger anzeigen']) {
          final ziel = find.descendant(of: karte, matching: find.text(knopf)).last;
          await tester.ensureVisible(ziel);
          await tester.pumpAndSettle();
          _ganzImFenster(tester, ziel, knopf);
          expect(ziel.hitTestable(), findsOneWidget, reason: knopf);
        }

        for (final name in [
          'Übersicht',
          'Arbeitslohn',
          'Renten & Kapital',
          'Abzüge',
          'Belege',
        ]) {
          await tippeImModul(tester, find.widgetWithText(AuswahlChip, name));
          expect(tester.takeException(), isNull, reason: name);
          nichtsGekuerzt(
            find.descendant(of: find.byType(SteuerScreen), matching: find.byType(Datentabelle)),
            name,
            tooltip: true,
          );
        }
        await beendeApp(tester);
      });
    }

    // Ein beschädigter Betrag ist für die Karte ein Lesefehler; die Schätzung darüber
    // braucht ihn bei einer offenen Rate nicht.
    for (final (fall, betrag, satz) in [
      ('ohne Raten', null, 'Keine Vorauszahlungen für 2026'),
      ('mit Lesefehler', double.infinity, 'Die Vorauszahlungen ließen sich nicht lesen.'),
      ('mit Raten', 250.0, 'überfällig – nicht abgehakt'),
    ]) {
      testWidgets('Karte der Vorauszahlungen $fall: Abstände von 24 und nichts gekürzt',
          (tester) async {
        await starte(
          tester,
          dazu: (db) async {
            if (betrag != null) await eineRate(db, DateTime.utc(2026, 12, 10), est: betrag);
          },
        );
        await modul(tester, 'Steuer');
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: karte,
            matching: find.textContaining(satz, skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        pruefeAbstaende(tester, fall);
        nichtsGekuerzt(karte, fall);
        await beendeApp(tester);
      });
    }

    testWidgets('Karte der Vorauszahlungen beim Laden: Abstände von 24', (tester) async {
      final m = Steuermodul(tester);
      await m.starte(
        stichtag: DateTime.utc(2027, 5, 20),
        fenster: kleinesFenster,
        daten: (u) => u.lohn(2026, Belegperson.person1),
        dazu: [ratenkarteProvider(2026).overrideWithValue(const AsyncLoading())],
        ruhe: false,
      );
      expect(tester.takeException(), isNull);
      expect(find.descendant(of: karte, matching: find.byType(CircularProgressIndicator)),
          findsOneWidget);
      pruefeAbstaende(tester, 'beim Laden');
    });

    /// Öffnet einen Dialog so, wie es ein Knopf der App tut.
    Future<void> zeige(WidgetTester tester, Future<void> Function(BuildContext c) dialog) async {
      unawaited(dialog(tester.element(find.byType(AppShell))));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
    }

    testWidgets('die Dialoge der Vorauszahlungen und die Rückfrage vor dem Löschen',
        (tester) async {
      late int id;
      final db = await starte(tester, namen: lang, dazu: (db) async {
        await zwoelfRaten(db, 2026);
        id = await eineRate(db, DateTime.utc(2027, 3, 10), wer: 'Person 2');
        await eineRate(db, DateTime.utc(2027, 6, 10), wer: 'Person 2');
        await (db.update(db.steuervorauszahlungen)..where((r) => r.id.equals(id))).write(
          SteuervorauszahlungenCompanion(
            ausgabeId: Value((await db.select(db.ausgaben).get())
                .singleWhere((a) => a.bezeichnung == langeAusgabe)
                .id),
          ),
        );
      });
      Future<Vorauszahlung> rate() async => (await tester.runAsync(() async => vorauszahlungAus(
            await (db.select(db.steuervorauszahlungen)..where((r) => r.id.equals(id)))
                .getSingle(),
          )))!;

      await zeige(tester, (c) => zeigeVorauszahlungen(c, steuerjahr: 2027));
      await pruefeDialog(tester, 'Vorauszahlungen, leer', ['Abbrechen', 'Eintragen'],
          tooltip: true);
      // Die Person mit dem längeren Namen, die Beträge je Termin und die Fehler.
      await tippe(tester, imDialog(find.byType(DropdownButtonFormField<Belegperson>)));
      nichtsGekuerzt(find.byType(DropdownMenuItem<Belegperson>), 'Auswahl der Person',
          tooltip: true);
      await tippe(tester, find.text(lang.$2).last);
      await tippe(
          tester, imDialog(find.widgetWithText(CheckboxListTile, 'Beträge je Termin verschieden')));
      await pruefeDialog(tester, 'Vorauszahlungen, je Termin', ['Abbrechen', 'Eintragen'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Eintragen')));
      expect(find.byType(Dialog), findsOneWidget);
      await pruefeDialog(tester, 'Vorauszahlungen, Fehler', ['Abbrechen', 'Eintragen'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await zeige(tester, (c) => zeigeEinzelneRate(c, steuerjahr: 2027));
      await pruefeDialog(tester, 'Einzelne Vorauszahlung', ['Abbrechen', 'Eintragen'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Eintragen')));
      await pruefeDialog(tester, 'Einzelne Vorauszahlung, Fehler', ['Abbrechen', 'Eintragen'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      final offen = await rate();
      await zeige(tester, (c) => zeigeEinzelneRate(c, steuerjahr: 2027, bisher: offen));
      await pruefeDialog(
          tester, 'Vorauszahlung bearbeiten', ['Löschen', 'Abbrechen', 'Speichern'],
          tooltip: true);
      // Am 10.06. gibt es schon eine Rate von Petra.
      await tester.ensureVisible(feld('Fällig am'));
      await tester.enterText(feld('Fällig am'), '10.06.2027');
      await tester.pumpAndSettle();
      await tippe(tester, imDialog(find.text('Speichern')));
      expect(find.text('Rate schon eingetragen'), findsOneWidget);
      await pruefeDialog(tester, 'Rate schon eingetragen', ['Abbrechen', 'Trotzdem speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')).last);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await zeige(tester, (c) => zeigeAusgabeZuordnen(c, offen));
      await pruefeDialog(tester, 'Ausgabe zuordnen', ['Abbrechen', 'Zuordnen'], tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await zeige(tester, (c) => zeigeRateBezahlt(c, id));
      await pruefeDialog(tester, 'Vorauszahlung bezahlt', ['Abbrechen', 'Abhaken'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abhaken')));
      expect(find.byType(Dialog), findsNothing);
      await zeige(tester, (c) => zeigeRateBezahlt(c, id));
      await pruefeDialog(tester, 'Vorauszahlung bezahlt, ändern', ['Abbrechen', 'Speichern'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      final bezahlt = await rate();
      await zeige(tester, (c) => loescheRate(c, bezahlt));
      await pruefeDialog(tester, 'Vorauszahlung löschen', ['Abbrechen', 'Löschen']);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    testWidgets('Abgabe und Bescheid mit einer Rate, deren Betrag beschädigt ist',
        (tester) async {
      final db = await starte(tester, namen: lang, dazu: (db) async {
        await eineRate(db, DateTime.utc(2026, 9, 10), wer: 'Person 2');
        await eineRate(db, DateTime.utc(2026, 12, 10), est: double.infinity, wer: 'Person 2');
      });
      await oeffne(tester, zeigeAbgabe);
      expect(
        imDialog(find.textContaining('2 Raten für 2026 sind nicht als bezahlt eingetragen')),
        findsOneWidget,
      );
      await pruefeDialog(tester, 'Abgabe', ['Abbrechen', 'Abgabe eintragen'], tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await oeffne(tester, zeigeBescheid);
      await tester.enterText(feld('Bescheid vom'), '05.05.2027');
      await tester.pumpAndSettle();
      await tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Ergebnis'));
      await tippe(tester, find.text('Nachzahlung').last);
      await tester.enterText(feld('Betrag'), '1.450,30');
      await tester.pumpAndSettle();
      expect(imDialog(find.textContaining('sind noch 2 Raten offen.')), findsOneWidget);
      await pruefeDialog(tester, 'Bescheid', ['Abbrechen', 'Bescheid eintragen'], tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      // Der eingetragene Bescheid führt mit einem eigenen Knopf zu den Vorauszahlungen.
      await tester.runAsync(() => bescheid(db, Belegperson.person2, -1450.3, schaetzung: -1200));
      await tester.pumpAndSettle();
      await oeffne(tester, zeigeBescheid);
      expect(imDialog(find.textContaining('sind noch 2 Raten offen.')), findsOneWidget);
      await pruefeDialog(
        tester,
        'Bescheid bearbeiten',
        ['Entfernen', 'Vorauszahlungen eintragen …', 'Abbrechen', 'Speichern'],
        tooltip: true,
      );
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    /// Eine Buchung und eine Zahlung, deren Texte in keine Zeile passen.
    Future<(int, int)> quellen(AppDatenbank db) async {
      final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 12),
            beschreibung: langerBeleg,
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 480,
          ));
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 13),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Hausreinigung und Gartenpflege im Wechsel für Haus und Hof',
            betrag: 480,
            notiz: const Value('zwei Termine im November, Rechnung liegt im Ordner'),
          ));
      return (buchung, zahlung);
    }

    testWidgets('Belegliste mit Herkunft und Ausgabe', (tester) async {
      await starte(tester, namen: lang, dazu: (db) async {
        final (buchung, zahlung) = await quellen(db);
        await steuerbeleg(db, DateTime.utc(2026, 11, 12), langerBeleg, buchung: buchung);
        await steuerbeleg(db, DateTime.utc(2026, 11, 13), 'Hausreinigung',
            person: 'Person 2', zahlung: zahlung);
      });
      await modul(tester, 'Steuer');
      await tippeImModul(tester, find.widgetWithText(AuswahlChip, 'Belege'));
      await tester.ensureVisible(find.text(langerBeleg));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final text in ['Beleg erfassen', 'Als CSV speichern', 'Kopieren']) {
        _ganzImFenster(tester, find.text(text), text);
      }
      final tabelle = find.byType(Datentabelle);
      nichtsGekuerzt(tabelle, 'Belegliste', tooltip: true);
      // Die Beschreibung bleibt einzeilig; ganz steht sie im Tooltip und im Dialog.
      _einzeilig(tester, find.descendant(of: tabelle, matching: find.text(langerBeleg)), 'Beleg');
      final herkunft = [
        for (final t in tester.widgetList<Tooltip>(
          find.descendant(of: tabelle, matching: find.byType(Tooltip)),
        ))
          if (t.message case final m? when m.endsWith(langeNotiz)) m,
      ];
      expect(herkunft, unorderedEquals([
        'aus dem Haushaltsbuch · $langeNotiz',
        'aus einer Vertragszahlung · $langeNotiz',
      ]));
      for (final satz in herkunft) {
        _einzeilig(tester, find.descendant(of: tabelle, matching: find.text(satz)), satz);
      }
      // Die Tabelle ist breiter als das Fenster und lässt sich verschieben.
      final chips = find.descendant(of: tabelle, matching: find.byType(StatusChip));
      await tester.ensureVisible(chips.first);
      await tester.pumpAndSettle();
      _ganzImFenster(
          tester, find.descendant(of: chips, matching: find.byType(Text)), 'Stand der Belege');
      await tester.ensureVisible(find.text(langerBeleg));
      await tester.pumpAndSettle();

      await tippe(tester, find.text(langerBeleg));
      expect(tester.widget<TextFormField>(feld('Beschreibung')).controller!.text, langerBeleg);
      await pruefeDialog(tester, 'Beleg bearbeiten', ['Löschen', 'Abbrechen', 'Speichern'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      // Dieser gehört Petra; ihr Name passt nicht in das Feld.
      await tippe(tester, find.descendant(of: tabelle, matching: find.text('Hausreinigung')));
      expect(imDialog(find.text(lang.$2)), findsWidgets);
      await pruefeDialog(tester, 'Beleg von Petra', ['Löschen', 'Abbrechen', 'Speichern'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    testWidgets('„Beleg erfassen“ aus einer Buchung und aus einer Zahlung', (tester) async {
      final db = await starte(tester, namen: lang, dazu: (db) async {
        await quellen(db);
        // Zwei ähnliche Belege, damit das Band mit seinem Knopf dasteht.
        for (final tag in [12, 14]) {
          await steuerbeleg(db, DateTime.utc(2026, 11, tag), langerBeleg);
        }
      });
      final (buchung, zahlung) = (await tester.runAsync(() async => (
            await (db.select(db.buchungen)..where((b) => b.beschreibung.equals(langerBeleg)))
                .getSingle(),
            (await db.select(db.zahlungen).get())
                .singleWhere((z) => z.zuordnung.startsWith('Hausreinigung und Garten')),
          )))!;
      for (final (was, dialog) in [
        ('Buchung', BelegAusZahlungDialog.buchung(buchung)),
        ('Zahlung', BelegAusZahlungDialog.zahlung(zahlung)),
      ]) {
        await zeige(tester, (c) => showDialog<void>(context: c, builder: (_) => dialog));
        expect(imDialog(find.textContaining('Übernommen aus der $was')), findsOneWidget);
        await pruefeDialog(tester, 'Beleg aus einer $was',
            ['Diesen Beleg verbinden', 'Abbrechen', 'Speichern'],
            tooltip: true);
        await tester.ensureVisible(feld('Betrag'));
        await tester.enterText(feld('Betrag'), '500');
        await tester.enterText(feld('Erstattung'), '-5');
        await tester.pumpAndSettle();
        expect(imDialog(find.textContaining('Der Betrag ist höher als die Zahlung')),
            findsOneWidget);
        await tippe(tester, imDialog(find.text('Speichern')));
        expect(imDialog(find.text('Pflichtfeld')), findsOneWidget);
        await pruefeDialog(tester, 'Beleg aus einer $was, Fehler',
            ['Diesen Beleg verbinden', 'Abbrechen', 'Speichern'],
            tooltip: true);
        await tippe(tester, imDialog(find.text('Abbrechen')));
      }
      await beendeApp(tester);
    });

    /// Zwei Personen in Mietstufe IV im Planjahr [jahr] ohne die Beispieldaten.
    Future<AppDatenbank> starteZuschuesse(
      WidgetTester tester, {
      int jahr = 2027,
      double lohn = 18000,
      double lohn2 = 0,
      double rente2 = 0,
      int kinder = 0,
      bool kindergeld = false,
      int schwerbehinderte = 1,
      List<(String, double)> bewilligt = const [],
      List<Override> ueberschreiben = const [],
      Future<void> Function(AppDatenbank db)? dazu,
    }) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 3, 8),
        ueberschreiben: [
          // Eigene Lieferungen: Eine spätere Bestätigung der Werte ändert nichts.
          parameterlieferungenProvider.overrideWithValue([
            parameterlieferungen.first,
            const Parameterlieferung(nummer: 2, jahre: {
              2027: [
                GelieferterWert('P_ANPausch', 1430, 'Entwurf', vorlaeufig: true),
                GelieferterWert('P_KiZMax', 297, 'Entwurf', vorlaeufig: true),
              ],
            }),
          ]),
          ...ueberschreiben,
        ],
        vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '$jahr');
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');
          await db.setzeEinstellung(Einstellung.anzahlKinder, '$kinder');
          for (final (rolle, name) in [('Person 1', lang.$1), ('Person 2', lang.$2)]) {
            await (db.update(db.personen)..where((p) => p.person.equals(rolle)))
                .write(PersonenCompanion(name: Value(name)));
          }
          await db.into(db.zuschussangaben).insert(ZuschussangabenCompanion(
                id: const Value(1),
                mietenstufe: const Value('IV'),
                erwachsene: const Value(2),
                bruttokaltmiete: const Value(550),
                schwerbehinderte: Value(schwerbehinderte),
              ));
          for (final (rolle, betrag) in [('Person 1', lohn), ('Person 2', lohn2)]) {
            if (betrag == 0) continue;
            await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                  steuerjahr: jahr,
                  person: rolle,
                  bruttolohn: Value(betrag),
                  lohnsteuer: const Value(500),
                  rvArbeitnehmer: const Value(1674),
                  arbeitstage: const Value(220),
                ));
          }
          if (rente2 > 0) {
            await (db.update(db.personen)..where((p) => p.person.equals('Person 2'))).write(
                PersonenCompanion(
                  status: const Value('Rentner'),
                  geburtsdatum: Value(DateTime.utc(1950, 7, 14)),
                ));
            await db.into(db.rentenangaben).insert(RentenangabenCompanion.insert(
                  person: 'Person 2',
                  gesetzlicheRente: Value(rente2),
                ));
          }
          if (kindergeld) {
            await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                  bezeichnung: 'Kindergeld',
                  kategorie: 'Kindergeld & Zuschüsse',
                  betrag: 259,
                  intervall: 'monatlich',
                ));
          }
          for (final (art, betrag) in bewilligt) {
            await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
                  art: art,
                  von: Value(DateTime.utc(jahr - 1, 12, 1)),
                  bis: Value(DateTime.utc(jahr, 11, 30)),
                  betragMonat: Value(betrag),
                  bescheidVom: Value(DateTime.utc(jahr - 1, 11, 12)),
                ));
          }
          await dazu?.call(db);
        },
      );
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await modul(tester, 'Zuschüsse');
      return db;
    }

    final unlesbareBewilligungen = bewilligungenProvider
        .overrideWith((_) => Stream<List<Bewilligung>>.error(StateError('gesperrt')));

    // Die Fälle schließen einander aus: Nur ohne Bescheide sagt der Hinweis, dass
    // sie sich nicht lesen ließen, und „nur eine der beiden“ entfällt, sobald
    // Wohngeld bewilligt ist. Darum bekommt jeder einen eigenen Test.
    for (final (fall, start, hinweis) in <(
      String,
      Future<void> Function(WidgetTester tester),
      List<String>,
    )>[
      (
        'nicht lesbare Bewilligungen',
        (tester) => starteZuschuesse(tester,
            lohn: 12000,
            rente2: 900,
            kinder: 1,
            kindergeld: true,
            ueberschreiben: [unlesbareBewilligungen]),
        ['Bewilligungen', 'Riester-Zulagen', 'Arbeitnehmersparzulage', 'nur eine der beiden'],
      ),
      (
        'Kinderzuschlag läuft, sonst Entweder–oder',
        (tester) => starteZuschuesse(tester,
            lohn: 12000,
            rente2: 900,
            kinder: 1,
            kindergeld: true,
            bewilligt: [('kinderzuschlag', 250)]),
        [
          'Bewilligt: Kinderzuschlag',
          'Riester-Zulagen',
          'Arbeitnehmersparzulage',
          'nur eine der beiden',
        ],
      ),
      (
        'zwei Bescheide laufen',
        (tester) => starteZuschuesse(tester,
            lohn2: 6000, kinder: 1, bewilligt: [('wohngeld', 180), ('kinderzuschlag', 250)]),
        ['Bewilligt: Wohngeld und Kinderzuschlag', 'Riester-Zulagen', 'Arbeitnehmersparzulage'],
      ),
      (
        'Grundsicherungsgeld schließt anderes aus',
        (tester) => starteZuschuesse(tester,
            kinder: 1, kindergeld: true, bewilligt: [('grundsicherungsgeld', 650)]),
        ['Bewilligt: Grundsicherungsgeld'],
      ),
      (
        'ohne Bescheid',
        (tester) => starteZuschuesse(tester, lohn2: 6000),
        ['Zusätzlich möglich'],
      ),
      (
        'das Planjahr 2028 mit beiden Bändern',
        (tester) => starteZuschuesse(tester, jahr: 2028, lohn2: 6000),
        ['Zusätzlich möglich'],
      ),
    ]) {
      testWidgets('Zuschüsse 2027 und 2028, $fall: nichts ist gekürzt', (tester) async {
        await start(tester);
        expect(tester.takeException(), isNull);
        final baender = [
          for (final b in tester.widgetList<Hinweisband>(
            find.descendant(
              of: find.byType(ZuschuesseScreen),
              matching: find.byType(Hinweisband, skipOffstage: false),
            ),
          ))
            b.text,
        ];
        for (final teil in hinweis) {
          expect(baender.first, contains(teil));
        }
        // Die Prüfung mit Freibetrag steht in jedem Fall darunter.
        expect(baender, hasLength(fall.contains('2028') ? 3 : 2));
        if (fall.contains('2028')) {
          expect(baender[1], startsWith('Die Wohngeldtabellen der App haben den Stand'));
        }
        expect(baender.last, contains('Der Freibetrag für schwerbehinderte'));
        for (final name in ['Check', 'Wohngeld', 'Einkommen']) {
          await bereich(tester, name);
          expect(tester.takeException(), isNull, reason: name);
          nichtsGekuerzt(find.byType(ZuschuesseScreen), name, tooltip: name == 'Einkommen');
          final knopf = find.text('Stimmt so');
          if (name == 'Einkommen') {
            expect(knopf, findsNothing);
            continue;
          }
          await tester.ensureVisible(knopf);
          await tester.pumpAndSettle();
          _ganzImFenster(tester, knopf, 'Stimmt so');
          expect(knopf.hitTestable(), findsOneWidget);
        }
        await beendeApp(tester);
      });
    }

    testWidgets('Zuschüsse 2027 mit dem geplanten Pauschbetrag und zwei Löhnen',
        (tester) async {
      await starteZuschuesse(tester, lohn2: 9000, kinder: 1);
      for (final (name, saetze) in [
        ('Wohngeld', ['Die App rechnet mit dem geltenden Pauschbetrag für Werbungskosten']),
        (
          'Einkommen',
          ['Beim Wohngeld zählt', 'Der Höchstbetrag 2027 beim Kinderzuschlag'],
        ),
      ]) {
        await bereich(tester, name);
        for (final satz in saetze) {
          expect(find.textContaining(satz), findsWidgets, reason: '$name: $satz');
        }
        expect(tester.takeException(), isNull, reason: name);
        nichtsGekuerzt(find.byType(ZuschuesseScreen), name, tooltip: name == 'Einkommen');
      }
      await beendeApp(tester);
    });

    testWidgets('Haushalt, Wohnung und Szenario der Zuschüsse mit Fehlerband', (tester) async {
      final db = await starteZuschuesse(tester);
      await bereich(tester, 'Wohngeld');
      for (final vorgang in ['INSERT', 'UPDATE']) {
        await tester.runAsync(
          () => db.customStatement('CREATE TRIGGER stoerung_$vorgang BEFORE $vorgang ON '
              "zuschussangaben BEGIN SELECT RAISE(ABORT, 'gesperrt'); END"),
        );
      }
      for (final titel in ['Haushalt ändern', 'Wohnung ändern', 'Szenario ändern']) {
        await tippe(tester, find.text(titel));
        await pruefeDialog(tester, titel, ['Abbrechen', 'Speichern'], tooltip: true);
        await tippe(tester, imDialog(find.text('Speichern')));
        expect(imDialog(find.byType(Hinweisband)), findsOneWidget, reason: titel);
        await pruefeDialog(tester, '$titel, Fehler', ['Abbrechen', 'Speichern'], tooltip: true);
        await tippe(tester, imDialog(find.text('Abbrechen')));
      }
      await beendeApp(tester);
    });

    // Bei jeder Länge gibt es den Tooltip genau dann, wenn die Bezeichnung mit
    // „…“ endet – auch, wenn nur ein Buchstabe zu viel ist.
    testWidgets('Felder mit einem Namen: der Tooltip steht da, sobald die Bezeichnung gekürzt ist',
        (tester) async {
      await starteZuschuesse(tester);

      Future<void> pruefeNamen(
        String was,
        Widget Function((String, String) namen) dialog,
        Set<String> felder,
      ) async {
        final gesehen = <bool>{};
        for (var i = 0; i <= 60; i++) {
          final name = 'Petra${'i' * i}';
          unawaited(showDialog<void>(
            context: tester.element(find.byType(AppShell)),
            builder: (_) => dialog(('Markus', name)),
          ));
          await tester.pumpAndSettle();
          for (final feld in felder) {
            final text = feld.replaceFirst('*', name);
            final element = imDialog(find.text(text)).evaluate().first;
            final absatz = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byElementPredicate((e) => e == element),
                matching: find.byType(RichText),
              ),
            );
            expect(_ganzImTooltip(element, text), absatz.didExceedMaxLines, reason: '$was: $text');
            gesehen.add(absatz.didExceedMaxLines);
          }
          await tippe(tester, imDialog(find.text('Abbrechen')));
        }
        expect(gesehen, {true, false}, reason: was);
      }

      await bereich(tester, 'Wohngeld');
      await tippe(tester, find.text('Haushalt ändern'));
      final eingaben =
          tester.widget<ZuschussHaushaltDialog>(find.byType(ZuschussHaushaltDialog)).eingaben;
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await pruefeNamen(
        'Zuschüsse',
        (namen) => ZuschussHaushaltDialog(jahr: 2027, eingaben: eingaben, namen: namen),
        {'Sonstige Einkünfte * im Jahr'},
      );

      await modul(tester, 'Steuer');
      await tippeImModul(tester, find.widgetWithText(TextButton, 'Haushalt ändern'));
      final h = tester.widget<HaushaltDialog>(find.byType(HaushaltDialog));
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await pruefeNamen(
        'Steuer',
        (namen) => HaushaltDialog(
          steuerjahr: h.steuerjahr,
          stand: h.stand,
          namen: namen,
          person2Benutzt: true,
          sperre: h.sperre,
          steuerpersonen: h.steuerpersonen,
          kapitalertraegeEigene: h.kapitalertraegeEigene,
          kapitalertraegeAusEinnahmen: h.kapitalertraegeAusEinnahmen,
          kapitalertragsteuer: h.kapitalertragsteuer,
        ),
        {'Kapitalerträge *'},
      );
      await beendeApp(tester);
    });

    for (final (fall, dazu, erkennbar) in <(
      String,
      Future<void> Function(AppDatenbank db),
      Finder,
    )>[
      ('wie sonst', (_) async {}, find.textContaining('Bewilligt: ')),
      (
        'bei nicht lesbarem Planjahr',
        (db) => db.setzeEinstellung(Einstellung.planjahr, '20x6'),
        find.byType(Planjahrfehler),
      ),
      (
        'bei gescheiterter Prüfung',
        (db) => (db.delete(db.parameterwerte)
              ..where((p) => p.schluessel.equals('P_WoGBewirt')))
            .go(),
        find.textContaining('Die Zuschüsse konnten nicht geprüft werden: '),
      ),
    ]) {
      testWidgets('die Karte der bewilligten Leistungen $fall und ihr Dialog', (tester) async {
        await starteZuschuesse(
          tester,
          bewilligt: [('wohngeld', 180), ('grundsicherung_alter', 210)],
          dazu: dazu,
        );
        expect(tester.takeException(), isNull);
        expect(erkennbar, findsWidgets);
        final leistungen = find.byType(Bewilligungskarte);
        await tester.ensureVisible(find.text('Bewilligung eintragen …'));
        await tester.pumpAndSettle();
        nichtsGekuerzt(leistungen, 'Bewilligte Leistungen', tooltip: true);
        _ganzImFenster(
            tester, find.descendant(of: leistungen, matching: find.byType(Text)), 'Karte');
        await tippe(tester, find.text('Bewilligung eintragen …'));
        await pruefeDialog(tester, 'Bewilligung eintragen', ['Abbrechen', 'Speichern'],
            tooltip: true);
        await tippe(tester, imDialog(find.text('Speichern')));
        expect(imDialog(find.text('Wähle eine Leistung')), findsOneWidget);
        await pruefeDialog(tester, 'Bewilligung, Fehler', ['Abbrechen', 'Speichern'],
            tooltip: true);
        await tippe(tester, imDialog(find.text('Abbrechen')));
        await beendeApp(tester);
      });
    }

    testWidgets('Bewilligung mit langer Einnahme und Notiz: Bearbeiten, Folgebescheid und die '
        'Rückfragen', (tester) async {
      const langeEinnahme = 'Wohngeld der Stadt für die gemeinsame Wohnung, jeweils zum Anfang '
          'des Monats auf das Haushaltskonto gezahlt';
      await starteZuschuesse(
        tester,
        bewilligt: [('wohngeld', 180)],
        dazu: (db) async {
          final einnahme = await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                bezeichnung: langeEinnahme,
                kategorie: 'Kindergeld & Zuschüsse',
                betrag: 175,
                intervall: 'monatlich',
              ));
          await db.update(db.bewilligungen).write(BewilligungenCompanion(
                einnahmeId: Value(einnahme),
                beantragtAm: Value(DateTime.utc(2026, 10, 2)),
                notiz: const Value(langeNotiz),
              ));
        },
      );
      final leistungen = find.byType(Bewilligungskarte);
      await tester.ensureVisible(leistungen);
      await tester.pumpAndSettle();
      nichtsGekuerzt(leistungen, 'Karte', tooltip: true);
      // Einnahme und Notiz enden gewollt mit „…“.
      for (final satz in ['Einnahme im Jahresplan: $langeEinnahme', 'Notiz: $langeNotiz']) {
        _einzeilig(tester, find.text(satz), satz);
        expect(tooltipMit(satz), findsOneWidget);
      }

      await tippe(tester, find.text('Bearbeiten …'));
      expect(imDialog(find.text('Bewilligung bearbeiten')), findsOneWidget);
      expect(imDialog(find.textContaining('Änderst du „Bewilligt bis“')), findsOneWidget);
      expect(tester.widget<TextFormField>(feld('Notiz')).controller!.text, langeNotiz);
      await pruefeDialog(
          tester, 'Bewilligung bearbeiten', ['Löschen', 'Abbrechen', 'Speichern'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Löschen')));
      expect(find.text('Bewilligung löschen?'), findsOneWidget);
      await pruefeDialog(tester, 'Bewilligung löschen?', ['Abbrechen', 'Löschen']);
      await tippe(tester, imDialog(find.text('Abbrechen')).last);
      await tippe(tester, imDialog(find.text('Abbrechen')));

      await tippe(tester, find.descendant(
        of: leistungen,
        matching: find.byTooltip('Weitere Aktionen'),
      ));
      await tippe(tester, find.text('Folgebescheid eintragen …'));
      expect(imDialog(find.text('Folgebescheid eintragen')), findsOneWidget);
      await pruefeDialog(tester, 'Folgebescheid', ['Abbrechen', 'Speichern'], tooltip: true);
      // Er beginnt vor dem Ende des alten und läuft länger als 24 Monate.
      for (final (bezeichnung, tag) in [
        ('Bewilligt von', '01.11.2027'),
        ('Bewilligt bis', '31.12.2030'),
      ]) {
        await tester.ensureVisible(feld(bezeichnung));
        await tester.enterText(feld(bezeichnung), tag);
      }
      await tester.pumpAndSettle();
      await tippe(tester, imDialog(find.text('Speichern')));
      expect(find.text('Bewilligung trotzdem speichern?'), findsOneWidget);
      expect(imDialog(find.textContaining('länger als 24 Monate')), findsOneWidget);
      expect(imDialog(find.textContaining('schon ein Bescheid eingetragen')), findsOneWidget);
      await pruefeDialog(
          tester, 'Trotzdem speichern', ['Abbrechen', 'Trotzdem speichern']);
      await tippe(tester, imDialog(find.text('Abbrechen')).last);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    testWidgets('Person mit festgehaltenen Jahren und die Personenliste', (tester) async {
      await starte(tester, namen: lang, dazu: (db) async {
        for (final jahr in [2024, 2025]) {
          await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
                steuerjahr: Value(jahr),
                form: 'unverheiratet',
                kinder: 0,
                status1: 'Arbeitnehmer',
                status2: 'Arbeitnehmer',
                kirchensteuer1: false,
                kirchensteuer2: false,
                herkunft: 'bewusst',
                festgehaltenAm: DateTime.utc(2027, 3, 1),
              ));
        }
        await db.update(db.personen).write(const PersonenCompanion(
              status: Value('Nicht erwerbstätig'),
              elterneigenschaft: Value(false),
            ));
      });
      await modul(tester, 'Einstellungen');
      await bereich(tester, 'Personen');
      final personen = find.byType(EinstellungenScreen);
      expect(tester.takeException(), isNull);
      for (final name in [lang.$1, lang.$2]) {
        final zeile = find.descendant(of: personen, matching: find.text(name));
        await tester.ensureVisible(zeile);
        await tester.pumpAndSettle();
        _ganzImFenster(tester, zeile, name);
        await tippe(tester, zeile);
        expect(imDialog(find.textContaining('Für 2024 und 2025 sind Status')), findsOneWidget);
        await pruefeDialog(tester, 'Person $name', ['Abbrechen', 'Speichern']);
        await tippe(tester, imDialog(find.text('Abbrechen')));
      }
      _ganzImFenster(tester, find.textContaining('· Kinder: Nein'), 'Angaben der Personen');
      await beendeApp(tester);
    });

    // Fehlt die Angabe, gibt es nichts zu vergleichen: Beide Bänder stehen nie
    // zugleich da.
    for (final (fall, eltern, anfang, knopf) in [
      ('ohne Angabe zu Kindern', null, 'Bitte angeben, ob', 'Angabe ergänzen'),
      ('mit widersprechender Angabe', false, 'Für ${lang.$1} und', 'Angabe prüfen'),
    ]) {
      testWidgets('Rente mit langen Namen $fall', (tester) async {
        final db = await starte(tester, namen: lang, dazu: (db) async {
          await db.setzeEinstellung(Einstellung.anzahlKinder, eltern == null ? '0' : '2');
          await db
              .update(db.personen)
              .write(PersonenCompanion(elterneigenschaft: Value(eltern)));
          await db
              .update(db.rentenangaben)
              .write(const RentenangabenCompanion(gesetzlicheRente: Value(1200)));
        });
        await modul(tester, 'Rente');
        expect(tester.takeException(), isNull);
        final baender = find.descendant(
          of: find.byType(RenteScreen),
          matching: find.byType(Hinweisband),
        );
        expect(baender, findsNWidgets(2));
        expect(tester.widget<Hinweisband>(baender.last).text, startsWith(anfang));
        expect(tester.widget<Hinweisband>(baender.last).text,
            contains('${lang.$1} und ${lang.$2}'));
        nichtsGekuerzt(baender, fall);
        expect(find.text(knopf).hitTestable(), findsOneWidget);
        for (final titel in ['Rentenbeginn', 'Rentenhöhe', 'Versorgungslücke']) {
          await bereich(tester, titel);
          expect(tester.takeException(), isNull, reason: titel);
          final kopf = find.widgetWithText(Tabellenkopf, titel);
          for (final name in [lang.$1, lang.$2]) {
            final aendern = find.descendant(of: kopf, matching: find.text('$name ändern'));
            await tester.ensureVisible(aendern);
            await tester.pumpAndSettle();
            _ganzImFenster(tester, aendern, titel);
            expect(aendern.hitTestable(), findsOneWidget, reason: titel);
          }
          nichtsGekuerzt(find.byType(Personentabelle), titel, tooltip: true);
        }
        // Neben den Balken ist für lange Namen kein Platz.
        for (final name in [lang.$1, lang.$2]) {
          expect(tooltipMit(name), findsNWidgets(2), reason: 'Spaltenkopf und Deckung');
        }

        // Der Dialog der Versorgungslücke, dann mit dem Band nach einem Fehler.
        for (final vorgang in ['INSERT', 'UPDATE']) {
          await tester.runAsync(
            () => db.customStatement('CREATE TRIGGER stoerung_$vorgang BEFORE $vorgang ON '
                "rentenangaben BEGIN SELECT RAISE(ABORT, 'gesperrt'); END"),
          );
        }
        await tippe(
          tester,
          find.descendant(
            of: find.widgetWithText(Tabellenkopf, 'Versorgungslücke'),
            matching: find.text('${lang.$2} ändern'),
          ),
        );
        await pruefeDialog(tester, 'Dialog Versorgungslücke', ['Abbrechen', 'Speichern']);
        await tippe(tester, imDialog(find.text('Speichern')));
        expect(imDialog(find.byType(Hinweisband)), findsOneWidget);
        await pruefeDialog(
            tester, 'Dialog Versorgungslücke, Fehler', ['Abbrechen', 'Speichern']);
        await tippe(tester, imDialog(find.text('Abbrechen')));
        await beendeApp(tester);
      });
    }

    testWidgets('Jahr abschließen mit dem längsten Hinweis zu den Nebenkosten', (tester) async {
      await starte(tester, namen: lang, am: DateTime(2027, 2, 14, 9), dazu: (db) async {
        await db
            .into(db.nebenkosteneckdaten)
            .insertOnConflictUpdate(NebenkosteneckdatenCompanion.insert(
              id: const Value(1),
              von: Value(DateTime.utc(2025)),
              bis: Value(DateTime.utc(2025, 12, 31)),
              objektId: Value(await ersteWohnung(db)),
            ));
      });
      await modul(tester, 'Jahresabschluss');
      await tippe(tester, find.widgetWithText(FilledButton, 'Jahr abschließen'));
      final hinweis = imDialog(
        find.textContaining('Die erfasste Abrechnung gilt für 01.01.2025–31.12.2025'),
      );
      expect(hinweis, findsOneWidget);
      _ganz(tester, hinweis, 'Hinweis zu den Nebenkosten');
      await pruefeDialog(tester, 'Jahr abschließen', ['Abbrechen', 'Jahr abschließen'],
          tooltip: true);
      await tippe(tester, imDialog(find.text('Abbrechen')));
      await beendeApp(tester);
    });

    group('Termine', () {
      const wohngeld = 'Weiterantrag Wohngeld – bewilligt bis 31.07.2027';
      const klaeren = 'Grundsicherung beim Sozialamt klären – bewilligt bis 31.12.2027';
      final offeneRate = 'Steuervorauszahlung 2027 – ${lang.$2} (${euro(275)})';

      /// Offene Raten und Bewilligungen, dazu eine bezahlte Rate und zwei Haken zu
      /// Bewilligungen, von denen es eine nicht mehr gibt.
      Future<AppDatenbank> starteTermine(
        WidgetTester tester, {
        List<Override> ueberschreiben = const [],
      }) =>
          starte(
            tester,
            namen: lang,
            am: DateTime(2027, 6, 1, 9),
            ueberschreiben: ueberschreiben,
            dazu: (db) async {
              await eineRate(db, DateTime.utc(2027, 6, 10), wer: 'Person 2');
              final bezahlt = await eineRate(db, DateTime.utc(2027, 3, 10), wer: 'Person 2');
              await (db.update(db.steuervorauszahlungen)..where((r) => r.id.equals(bezahlt)))
                  .write(SteuervorauszahlungenCompanion(
                      bezahltAm: Value(DateTime.utc(2027, 3, 9))));
              for (final (art, bis) in [
                ('wohngeld', DateTime.utc(2027, 7, 31)),
                ('grundsicherung_alter', DateTime.utc(2027, 12, 31)),
              ]) {
                await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
                      art: art,
                      von: Value(DateTime.utc(2027)),
                      bis: Value(bis),
                      betragMonat: const Value(180),
                    ));
              }
              await ErledigteTermineRepository(db).abhaken(
                schluessel: (art: Terminart.weiterantrag, kennung: '99', anlass: '2027-01-31'),
                erledigtAm: DateTime.utc(2027, 1, 15),
                notiz: langeNotiz,
                bezeichnung: 'Weiterantrag Grundsicherungsgeld – bewilligt bis 31.01.2027',
                bereich: 'Zuschüsse',
              );
            },
          );

      testWidgets('Liste mit Rate und Weiterantrag, ihre Dialoge und der Verlauf',
          (tester) async {
        await starteTermine(tester);
        await modul(tester, 'Termine & Fristen');
        for (final (suche, titel, knopf) in [
          ('steuervorauszahlung', offeneRate, 'Abhaken'),
          ('wohngeld', wohngeld, 'Abhaken'),
          ('sozialamt', klaeren, 'Abhaken'),
        ]) {
          await tester.enterText(find.byType(TextField).first, suche);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: titel);
          final text = inTabelle(find.text(titel));
          _einzeilig(tester, text, titel);
          final gekuerzt = tester
              .renderObject<RenderParagraph>(
                find.descendant(of: text, matching: find.byType(RichText)),
              )
              .didExceedMaxLines;
          expect(inTabelle(tooltipMit(titel)), gekuerzt ? findsOneWidget : findsNothing);
          final zeile = find.ancestor(of: text, matching: find.byType(InkWell)).first;
          _ganzImFenster(
            tester,
            find.descendant(
              of: find.descendant(of: zeile, matching: find.byType(StatusChip)),
              matching: find.byType(Text),
            ),
            'Status: $titel',
          );
          await tippe(tester, find.descendant(of: zeile, matching: find.byTooltip('Abhaken')));
          if (suche != 'steuervorauszahlung') {
            expect(imDialog(find.text('Termin erledigt')), findsOneWidget);
            expect(imDialog(find.textContaining('Maßgeblich')), findsOneWidget);
          }
          await pruefeDialog(tester, titel, ['Abbrechen', knopf], tooltip: true);
          await tippe(tester, imDialog(find.text('Abbrechen')));
        }

        await tester.enterText(find.byType(TextField).first, '');
        await tester.pumpAndSettle();
        await bereich(tester, 'Erledigt');
        expect(tester.takeException(), isNull, reason: 'Verlauf');
        // Der Titel darf neben dem Chip enden; der Chip steht ganz da.
        _ganzImFenster(tester, inTabelle(find.text('Bewilligung gelöscht')), 'Chip');
        for (final titel in [
          'Weiterantrag Grundsicherungsgeld – bewilligt bis 31.01.2027',
          offeneRate,
        ]) {
          _einzeilig(tester, inTabelle(find.text(titel)), titel);
          expect(inTabelle(tooltipMit(titel)), findsOneWidget);
        }
        await beendeApp(tester);
      });

      testWidgets('unter dem längsten Band bleiben zwei Zeilen ganz zu sehen', (tester) async {
        await starteTermine(tester, ueberschreiben: [
          vorauszahlungenProvider.overrideWith(
            (_) => Stream<List<SteuervorauszahlungZeile>>.error(StateError('gesperrt')),
          ),
          unlesbareBewilligungen,
        ]);
        await modul(tester, 'Termine & Fristen');
        expect(tester.takeException(), isNull);
        final band = find.byType(Hinweisband);
        expect(
          tester.widget<Hinweisband>(band).text,
          'Vorauszahlungen und Bewilligungen ließen sich nicht lesen. Die Termine dazu fehlen '
          'hier, auch Abgabefristen der Steuererklärung können fehlen.',
        );
        nichtsGekuerzt(band, 'Band');
        final tabelle = tester.getRect(find.byType(Datentabelle));
        expect(tabelle.bottom, lessThanOrEqualTo(700));
        final ganz = inTabelle(find.byType(StatusChip)).evaluate().where((e) {
          final zeile = find.ancestor(of: find.byWidget(e.widget), matching: find.byType(InkWell));
          final rect = tester.getRect(zeile.first);
          return rect.top >= tabelle.top && rect.bottom <= tabelle.bottom;
        });
        expect(ganz.length, greaterThanOrEqualTo(2));
        await beendeApp(tester);
      });

      testWidgets('Startseite, Karte „Nächste Termine“ mit Rate und Weiterantrag',
          (tester) async {
        await starteTermine(tester);
        await modul(tester, 'Dashboard');
        expect(tester.takeException(), isNull);
        final termine = dashboardKarte('Nächste Termine');
        for (final titel in [offeneRate, wohngeld]) {
          final text = find.descendant(of: termine, matching: find.text(titel));
          expect(text, findsOneWidget, reason: titel);
          await tester.ensureVisible(text);
          await tester.pumpAndSettle();
          _einzeilig(tester, text, titel);
        }
        nichtsGekuerzt(termine, 'Nächste Termine', tooltip: true);
        _ganzImFenster(
          tester,
          find.descendant(
            of: find.descendant(of: termine, matching: find.byType(StatusChip)),
            matching: find.byType(Text),
          ),
          'Chips',
        );
        await beendeApp(tester);
      });
    });
  });
}
