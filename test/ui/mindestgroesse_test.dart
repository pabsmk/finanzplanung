// Das Fenster lässt sich nicht kleiner als 1100 × 700 ziehen. Jedes Modul
// muss bei dieser Größe ohne Überlauf auskommen.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/jahresabschluss/abrechnungen_uebernehmen_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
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
    await starteApp(tester, vorbereiten: ladeMappe);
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

    // Zwei Hinweise übereinander.
    await suchen('pflichtabgabe');
    await tippe(find.byTooltip('Abhaken'));
    expect(imDialog('Termin erledigt'), findsOneWidget);
    ohneUeberlauf('Termin erledigt mit Hinweis zur Steuer');
    await tippe(find.text('Abbrechen'));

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
}
