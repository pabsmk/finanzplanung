// Die Checkliste zum Jahreswechsel mit Erkennen und Ausblenden: Marken, Fußzeile,
// Fortschritt, Knöpfe der Aufgaben und das Laden.
import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/checklistenpruefung.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_screen.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/checkliste_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_screen.dart';
import 'package:finanzplanung/ui/jahresplan/prognose_anbieter.dart' show kontensummeAmProvider;
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderBase;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'bescheid_daten.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

typedef _Parameter = ({int anzahl, int vorlaeufig})?;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Startet die App; der Stand der Parameter des Folgejahrs ist immer ausdrücklich gesetzt,
/// damit kein Fall an den gelieferten Werten hängt.
Future<AppDatenbank> _starte(
  WidgetTester tester, {
  required _Parameter parameter,
  DateTime Function()? uhr,
  Future<void> Function(AppDatenbank db)? vorbereiten,
  List<Override> ueberschreiben = const [],
}) =>
    starteApp(
      tester,
      uhr: uhr,
      vorbereiten: vorbereiten,
      ueberschreiben: [
        parameterjahresstandProvider.overrideWith((ref, jahr) => parameter),
        ...ueberschreiben,
      ],
    );

Future<void> _oeffneCheckliste(WidgetTester tester) async {
  await _tippe(tester, find.text('Jahresabschluss'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Checkliste'));
}

/// Die Zeile einer Aufgabe.
Finder _zeile(String aufgabe) =>
    find.ancestor(of: find.text(aufgabe), matching: find.byType(InkWell)).first;

Finder _inZeile(String aufgabe, Finder finder) =>
    find.descendant(of: _zeile(aufgabe), matching: finder);

bool _haken(WidgetTester tester, String aufgabe) =>
    tester.widget<Checkbox>(_inZeile(aufgabe, find.byType(Checkbox))).value!;

bool _erkannt(String aufgabe) =>
    _inZeile(aufgabe, find.widgetWithText(StatusChip, 'erkannt')).evaluate().isNotEmpty;

TextStyle _stil(WidgetTester tester, String aufgabe) =>
    tester.widget<Text>(find.text(aufgabe)).style!;

const _zaehlerstaende = 'Zählerstände zum 31.12. ablesen und eintragen';
const _vermoegensstaende = 'Vermögensstände zum 31.12. eintragen';
const _anfangssaldo = 'Anfangssaldo mit dem Kontoauszug abgleichen';
const _abrechnungen = 'Einmalige Posten: erwartete fürs neue Jahr eintragen';
const _zaehler = 'Zähler: Jahresabrechnung festhalten';
const _parameter = 'Steuer- und Sozialparameter für das neue Jahr prüfen';
const _parameterHinweis = 'Die Werte kommen mit dem Update – vorläufige und eigene Werte prüfen';

final _neujahr = DateTime(2027, 1, 5, 9);

Future<int> _zaehlerAnlegen(AppDatenbank db, String name, {DateTime? beginn}) async =>
    db.into(db.zaehler).insert(ZaehlerCompanion.insert(
          name: name,
          medium: 'Strom',
          abrechnungsbeginn: Value(beginn),
          objektId: Value(await ersteWohnung(db)),
        ));

Future<void> _ablesung(AppDatenbank db, int zaehler, DateTime datum) =>
    db.into(db.zaehlerstaende).insert(
          ZaehlerstaendeCompanion.insert(zaehlerId: zaehler, datum: datum, stand: 1000),
        );

Future<void> _position(AppDatenbank db) =>
    db.into(db.vermoegenspositionen).insert(VermoegenspositionenCompanion.insert(
          bezeichnung: 'Girokonto',
          art: 'Girokonto',
          stand: 2500,
        ));

Future<void> _standZum31Dezember(AppDatenbank db, {DateTime? automatischAm}) =>
    db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
          monat: DateTime.utc(2026, 12, 31),
          vermoegen: 2500,
          schulden: 0,
          automatischAm: Value(automatischAm),
        ));

Future<void> _abrechnung(
  AppDatenbank db,
  String name,
  DateTime faellig,
  double betrag, {
  bool imPlan = true,
}) =>
    db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
          name: name,
          faelligAm: Value(faellig),
          betrag: betrag,
          beruecksichtigen: Value(imPlan),
        ));

/// Nach dem Abschluss 2026: Planjahr 2027, die Liste gilt dem Wechsel 2026/2027.
Future<void> _nachDemAbschluss(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.planjahr, '2027');
  await db.setzeEinstellung(Einstellung.checklisteJahr, '2026');
}

/// Das abgeschlossene Jahr 2026 mit dem Kontostand laut Auszug [kontostandIst].
Future<void> _jahr2026(AppDatenbank db, double kontostandIst) =>
    db.into(db.jahre).insert(JahreCompanion.insert(
          jahr: const Value(2026),
          einnahmen: 60000,
          ausgaben: 50000,
          gesamtvermoegen: 90000,
          schulden: 0,
          kontostandIst: Value(kontostandIst),
          abgeschlossenAm: Value(DateTime.utc(2027, 1, 2)),
        ));

/// Vier Konten mit Anfangsstand am 01.01.2026: Giro 2.000, Haushaltskonto 500,
/// Visa −300 und Tagesgeld 10.000. Zum 31.12.2026 laut Bank: Giro 17.250,
/// Haushaltskonto 600 und Tagesgeld 13.600; die Visa hat keinen Abgleich und
/// steht nach 70 im Dezember rechnerisch bei −370. Die Summe der Konten am
/// 31.12.2026 ist damit 31.080 – ohne die Visa laut Bank. Abgeschlossen wurde
/// ohne diese Summe: Der Kontostand laut Auszug ist der Stand der Girokonten
/// im Vermögen, 18.000.
Future<void> _kontenOhneVisaAbgleich(AppDatenbank db) async {
  final am = DateTime.utc(2026);
  final ende = DateTime.utc(2026, 12, 31);
  final giro = (await (db.select(db.konten)..where((k) => k.bestand.equals(true))).getSingle()).id;
  await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(am),
  ));
  Future<int> konto(String name, String art, double stand, int position) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: name,
            art: art,
            anfangsstand: Value(stand),
            anfangsstandAm: Value(am),
            position: Value(position),
          ));
  final haushalt = await konto('Haushaltskonto', kontoartGemeinschaftskonto, 500, 2);
  final visa = await konto('Visa', kontoartKreditkarte, -300, 3);
  final tagesgeld = await konto('Tagesgeld', kontoartTagesgeld, 10000, 4);
  await db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: DateTime.utc(2026, 12, 10),
        beschreibung: 'Karte',
        kategorie: 'Sonstiges',
        typ: 'Ausgabe',
        betrag: 70,
        kontoId: Value(visa),
      ));
  for (final (k, stand) in [(giro, 17250.0), (haushalt, 600.0), (tagesgeld, 13600.0)]) {
    await db.into(db.kontoabgleiche).insert(
          KontoabgleicheCompanion.insert(kontoId: k, datum: ende, kontostand: stand),
        );
  }
  await _jahr2026(db, 18000);
}

/// Beim ersten Aufbau der echte Strom, danach einer, der nie liefert: Nach
/// `invalidate` lädt die Quelle neu und behält dabei ihren alten Wert.
Override _neuLadenOhneEnde<T>(StreamProvider<T> p, Stream<T> Function(Ref ref) echt) {
  var aufbauten = 0;
  return p.overrideWith(
    (ref) => aufbauten++ == 0 ? echt(ref) : Completer<T>().future.asStream(),
  );
}

class _ZaehlerMitFehler extends ZaehlerRepository {
  _ZaehlerMitFehler(super.db);

  @override
  Stream<List<ZaehlerZeile>> beobachteZaehler() => Stream.error(StateError('kaputt'));
}

void main() {
  testWidgets('nach dem Abschluss: erkannt, Befunde, Haken von Hand und ausgeblendete Aufgaben',
      (tester) async {
    final db = await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: (anzahl: 67, vorlaeufig: 27),
      vorbereiten: (db) async {
        await _nachDemAbschluss(db);
        final strom = await _zaehlerAnlegen(db, 'Strom', beginn: DateTime.utc(2026));
        await _ablesung(db, strom, DateTime.utc(2026, 12, 31));
        await _position(db);
        await _standZum31Dezember(db);
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 12, 15),
              beschreibung: 'Einkauf',
              kategorie: 'Lebensmittel',
              typ: 'Ausgabe',
              betrag: 42,
            ));
        await db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 60000,
              ausgaben: 50000,
              gesamtvermoegen: 2500,
              schulden: 0,
              kontostandIst: const Value(2480.30),
              abgeschlossenAm: Value(DateTime.utc(2027, 1, 2)),
            ));
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2480.3');
        await db.into(db.erledigteAufgaben).insert(
              ErledigteAufgabenCompanion.insert(schluessel: 'freistellungsauftrag'),
            );
        await db.into(db.erledigteAufgaben).insert(
              ErledigteAufgabenCompanion.insert(schluessel: 'zaehlerstaende'),
            );
      },
    );
    await _oeffneCheckliste(tester);

    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    // 15 sichtbare: Ohne Kredite fehlt „Kredite prüfen“. Erledigt sind zwei erkannte, eine
    // erkannte mit Haken und ein Haken von Hand.
    expect(find.text('4 von 15 erledigt'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(15));
    expect(find.text('Kredite prüfen'), findsNothing);
    expect(find.text('1 Aufgabe ausgeblendet: keine Kredite'), findsOneWidget);
    expect(
      tester.widgetList<KpiKarte>(find.byType(KpiKarte)).last.wert,
      prozent(4 / 15),
    );

    // Erkannt ohne Haken: Kästchen leer, gedämpft, nicht durchgestrichen, Marke und Befund.
    expect(_erkannt(_vermoegensstaende), isTrue);
    expect(_haken(tester, _vermoegensstaende), isFalse);
    expect(_stil(tester, _vermoegensstaende).decoration, isNot(TextDecoration.lineThrough));
    expect(find.text('Stand zum 31.12.2026 festgehalten'), findsOneWidget);
    expect(_erkannt(_anfangssaldo), isTrue);
    expect(find.text('Gleich dem Kontostand laut Auszug vom 31.12.2026'), findsOneWidget);
    // Erkannt und Haken: durchgestrichen, mit Marke und Befund.
    expect(_erkannt(_zaehlerstaende), isTrue);
    expect(_haken(tester, _zaehlerstaende), isTrue);
    expect(_stil(tester, _zaehlerstaende).decoration, TextDecoration.lineThrough);
    expect(find.text('Ablesung zum Jahresende beim Zähler'), findsOneWidget);
    // Haken von Hand: der Hinweis bleibt.
    expect(_haken(tester, 'Freistellungsauftrag prüfen'), isTrue);
    expect(_erkannt('Freistellungsauftrag prüfen'), isFalse);
    expect(find.text('Sparer-Pauschbetrag 1.000 € / 2.000 €'), findsOneWidget);
    // Offen mit Befund: der Befund ersetzt den Hinweis.
    expect(find.text('Letzte Buchung im Dezember: 15.12.2026'), findsOneWidget);
    expect(find.text('Buchungen im Haushaltsbuch vervollständigen'), findsNothing);
    expect(find.text('Abrechnung fehlt: Strom'), findsOneWidget);
    expect(_erkannt(_zaehler), isFalse);
    expect(find.text('Für 2027 sind 27 Werte vorläufig'), findsOneWidget);
    expect(find.text(_parameterHinweis), findsNothing);
    expect(find.widgetWithText(StatusChip, 'erkannt'), findsNWidgets(3));

    // Ein Klick setzt nur den Haken von Hand; erledigt bleibt erledigt.
    await _tippe(tester, find.text(_vermoegensstaende));
    expect(_haken(tester, _vermoegensstaende), isTrue);
    expect(find.text('4 von 15 erledigt'), findsOneWidget);
    await _tippe(tester, find.text(_vermoegensstaende));
    expect(_haken(tester, _vermoegensstaende), isFalse);
    expect(_erkannt(_vermoegensstaende), isTrue);

    // Nichts davon steht als Haken in der Datenbank.
    final haken = (await tester.runAsync(() => db.select(db.erledigteAufgaben).get()))!;
    expect({for (final h in haken) h.schluessel}, {'freistellungsauftrag', 'zaehlerstaende'});
    await beendeApp(tester);
  });

  testWidgets('die Marken „erkannt“ und „vorläufig“ passen in ein schmales Fenster',
      (tester) async {
    await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: (anzahl: 67, vorlaeufig: 27),
      vorbereiten: (db) async {
        await _nachDemAbschluss(db);
        final strom = await _zaehlerAnlegen(db, 'Strom', beginn: DateTime.utc(2026));
        await _ablesung(db, strom, DateTime.utc(2026, 12, 31));
        await _position(db);
        await _standZum31Dezember(db);
        await db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 60000,
              ausgaben: 50000,
              gesamtvermoegen: 2500,
              schulden: 0,
              kontostandIst: const Value(2480.30),
              abgeschlossenAm: Value(DateTime.utc(2027, 1, 2)),
              steuerSchaetzung: const Value(820),
              steuerErgebnis: const Value(820),
              steuerVorlaeufig: const Value(true),
              nebenkostenVorlaeufig: const Value(true),
            ));
        await db.setzeEinstellung(Einstellung.anfangssaldo, '2480.3');
      },
    );
    // Ein Überlauf ließe den Test scheitern.
    tester.view.physicalSize = const Size(1000, 921);
    await tester.pumpAndSettle();
    await _oeffneCheckliste(tester);
    expect(find.widgetWithText(StatusChip, 'erkannt'), findsNWidgets(3));
    expect(_erkannt(_zaehlerstaende), isTrue);

    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Mehrjahresübersicht'));
    expect(find.widgetWithText(StatusChip, 'vorläufig'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'laufend'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('vor dem Abschluss: nur Aufgaben davor haben Befunde; Zurücksetzen ohne Haken '
      'gesperrt', (tester) async {
    await _starte(
      tester,
      uhr: () => DateTime(2026, 12, 28, 9),
      parameter: (anzahl: 67, vorlaeufig: 27),
      vorbereiten: (db) async {
        await _zaehlerAnlegen(db, 'Wasser');
        await _zaehlerAnlegen(db, 'Gas');
        await _position(db);
        await _standZum31Dezember(db);
      },
    );
    await _oeffneCheckliste(tester);

    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    expect(find.text('1 von 15 erledigt'), findsOneWidget);
    expect(find.text('Fehlt noch: Gas, Wasser'), findsOneWidget);
    expect(_erkannt(_vermoegensstaende), isTrue);
    // Buchungen erst ab dem 01.01., Aufgaben nach dem Abschluss erst nach ihm.
    expect(find.text('Buchungen im Haushaltsbuch vervollständigen'), findsOneWidget);
    expect(find.text(_parameterHinweis), findsOneWidget);
    // Der Anfangssaldo ist die Summe der geführten Konten, nicht mehr der Stand
    // eines Girokontos; deshalb nennt der Hinweis die Summe.
    expect(find.text('Summe deiner Konten laut Auszug vom 31.12. verwenden'), findsOneWidget);
    expect(find.text('Tatsächlichen Kontostand vom 31.12. verwenden'), findsNothing);
    expect(find.text('1 Aufgabe ausgeblendet: keine Kredite'), findsOneWidget);
    // Ohne Abrechnung im Jahr der Liste führt der Knopf wie bisher in den Jahresplan.
    expect(_inZeile(_abrechnungen, find.widgetWithText(TextButton, 'Jahresplan')), findsOneWidget);

    // Zurücksetzen entfernt nur Haken – erkannte allein lassen nichts zu tun.
    final zuruecksetzen = find.widgetWithText(TextButton, 'Zurücksetzen');
    expect(tester.widget<TextButton>(zuruecksetzen).onPressed, isNull);
    await _tippe(tester, find.text('Plan und Ist prüfen'));
    expect(find.text('2 von 15 erledigt'), findsOneWidget);
    expect(tester.widget<TextButton>(zuruecksetzen).onPressed, isNotNull);
    await _tippe(tester, zuruecksetzen);
    await _tippe(tester, find.text('Zurücksetzen').last);
    expect(find.text('1 von 15 erledigt'), findsOneWidget);
    expect(_erkannt(_vermoegensstaende), isTrue);
    await beendeApp(tester);
  });

  testWidgets('das Dashboard wartet nicht auf die Erkennung, der Jahresabschluss schon',
      (tester) async {
    await _starte(
      tester,
      parameter: null,
      vorbereiten: ladeMappe,
      ueberschreiben: [checklistenpruefungProvider.overrideWith((ref) => null)],
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    final daten = container.read(dashboardProvider);
    expect(daten.hasValue, isTrue);
    final stand = daten.requireValue.checkliste!;
    expect((stand.pruefungGeladen, stand.gesamt, stand.anzahlErledigt), (false, 16, 1));
    expect(find.text('Jahreswechsel 2026/2027: Checkliste erledigt'), findsOneWidget);
    expect(find.text(prozent(1 / 16)), findsOneWidget);

    await tester.tap(find.text('Jahresabschluss'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(JahresabschlussScreen), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Plan und Ist 2026'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('erkannte Aufgaben allein lassen die Zeile im Dashboard mitten im Jahr weg',
      (tester) async {
    await _starte(
      tester,
      uhr: () => DateTime(2026, 6, 15, 9),
      parameter: (anzahl: 0, vorlaeufig: 0),
      vorbereiten: (db) async {
        await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Gehalt',
              kategorie: 'Gehalt',
              betrag: 3000,
              intervall: 'monatlich',
            ));
        await _position(db);
        await _standZum31Dezember(db);
      },
    );
    expect(find.textContaining('Jahreswechsel 2026/2027'), findsNothing);

    await _oeffneCheckliste(tester);
    expect(find.text('1 von 13 erledigt'), findsOneWidget);
    expect(_erkannt(_vermoegensstaende), isTrue);

    // Ein Haken von Hand heißt: Der Jahreswechsel hat begonnen.
    await _tippe(tester, find.text('Plan und Ist prüfen'));
    // Der Knopf der Aufgabe „Dashboard und Termine …“ heißt ebenso – die Navigation steht vorn.
    await _tippe(tester, find.text('Dashboard').first);
    expect(find.text('Jahreswechsel 2026/2027: Checkliste erledigt'), findsOneWidget);
    expect(find.text(prozent(2 / 13)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Aufgabe einmalige Posten übernimmt, was die Erkennung als offen zählt',
      (tester) async {
    await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: null,
      vorbereiten: (db) async {
        await _nachDemAbschluss(db);
        await _abrechnung(db, 'Strom', DateTime.utc(2026, 3, 15), -86);
        await _abrechnung(db, 'Einkommensteuer 2025', DateTime.utc(2026, 6, 30), 1045.30);
        await _abrechnung(db, 'Kfz-Steuer', DateTime.utc(2026, 10, 15), -35, imPlan: false);
        await _abrechnung(db, 'Strom', DateTime.utc(2027, 3, 20), -90);
      },
    );
    await _oeffneCheckliste(tester);

    expect(find.text('1 aus 2026 noch nicht für 2027 eingetragen'), findsOneWidget);
    expect(_erkannt(_abrechnungen), isFalse);
    expect(_inZeile(_abrechnungen, find.widgetWithText(TextButton, 'Jahresplan')), findsNothing);

    await _tippe(tester, _inZeile(_abrechnungen, find.widgetWithText(TextButton, 'Übernehmen …')));
    expect(find.text('Einmalige Posten ins Jahr 2027 übernehmen'), findsOneWidget);
    // Der Dialog kreuzt genau an, was die Erkennung als offen zählt.
    expect(find.text('1 von 3 ausgewählt'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));

    expect(find.text('Einmalige Posten ins Jahr 2027 übernehmen'), findsNothing);
    expect(find.text('1 einmaliger Posten für 2027 eingetragen.'), findsOneWidget);
    expect(find.text('Alle 2 einmaligen Posten aus 2026 für 2027 eingetragen'), findsOneWidget);
    expect(_erkannt(_abrechnungen), isTrue);
    await beendeApp(tester);
  });

  testWidgets('ein Posten zum Steuerbescheid zählt nicht; der Text der Zeile steht ganz im Tooltip',
      (tester) async {
    late int posten;
    final db = await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: null,
      vorbereiten: (db) async {
        await _nachDemAbschluss(db);
        await db.delete(db.abrechnungen).go();
        await _abrechnung(db, 'Einkommensteuer 2025', DateTime.utc(2026, 6, 30), 1045.3);
        posten = (await db.select(db.abrechnungen).getSingle()).id;
      },
    );
    tester.view.physicalSize = const Size(1100, 700);
    await _oeffneCheckliste(tester);
    // Ohne Verknüpfung ist es ein Posten wie jeder andere.
    expect(_inZeile(_abrechnungen, find.text('Übernehmen …')), findsOneWidget);
    const befund = '1 aus 2026 noch nicht für 2027 eingetragen';
    expect(find.text(befund), findsOneWidget);
    String tooltip(String text) => tester
        .widget<Tooltip>(find.ancestor(
          of: _inZeile(_abrechnungen, find.text(text)),
          matching: find.byType(Tooltip),
        ))
        .message!;
    expect(tooltip(befund), befund);

    await tester.runAsync(
      () => bescheid(db, Belegperson.gemeinsam, 1045.3, jahr: 2025, postenId: posten),
    );
    await tester.pumpAndSettle();
    expect(_inZeile(_abrechnungen, find.text('Übernehmen …')), findsNothing);
    expect(_inZeile(_abrechnungen, find.text('Jahresplan')), findsOneWidget);

    const hinweis = 'z. B. Nebenkosten oder Strom. Eine Steuererstattung oder -nachzahlung legst '
        'du mit dem Bescheid im Modul Steuer an. Die alten Posten stehen lassen, sie gehören '
        'zum alten Jahr.';
    final text = _inZeile(_abrechnungen, find.text(hinweis));
    expect(tester.widget<Text>(text).maxLines, 1);
    expect(tooltip(hinweis), hinweis);
    expect(
      tester
          .widget<Tooltip>(find.ancestor(of: text, matching: find.byType(Tooltip)))
          .constraints
          ?.maxWidth,
      420,
    );
    expect(tester.getSize(_zeile(_abrechnungen)).height, 56);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('die Aufgabe Budgets nennt Budgetänderungen zum 01.01. und bleibt von Hand',
      (tester) async {
    await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: null,
      vorbereiten: _nachDemAbschluss,
    );
    await _oeffneCheckliste(tester);

    const budgets = 'Budgets für das neue Jahr festlegen';
    expect(
      _inZeile(
        budgets,
        find.text('Neue Budgets mit „Budget ändern ab …“ zum 01.01. eintragen – '
            'das alte Jahr behält seine Budgets'),
      ),
      findsOneWidget,
    );
    expect(find.text('Monatsbudget je Kategorie anpassen'), findsNothing);
    // Die App erkennt die Aufgabe nicht: kein Haken, keine Marke, der Knopf führt zum Budget.
    expect(_haken(tester, budgets), isFalse);
    expect(_erkannt(budgets), isFalse);
    await _tippe(tester, _inZeile(budgets, find.widgetWithText(TextButton, 'Budget')));
    expect(find.text('Ganzes Jahr'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein einziger einmaliger Posten: der Befund steht in der Einzahl', (tester) async {
    await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: null,
      vorbereiten: (db) async {
        await _nachDemAbschluss(db);
        await _abrechnung(db, 'Einkommensteuer 2025', DateTime.utc(2026, 6, 30), 1045.30);
        await _abrechnung(db, 'Einkommensteuer 2026', DateTime.utc(2027, 6, 30), 900);
      },
    );
    await _oeffneCheckliste(tester);

    expect(find.text('Einmaliger Posten aus 2026 für 2027 eingetragen'), findsOneWidget);
    expect(_erkannt(_abrechnungen), isTrue);
    await beendeApp(tester);
  });

  group('Aufgabe Parameter', () {
    for (final (parameter, befund, erkannt) in <(_Parameter, String, bool)>[
      (null, _parameterHinweis, false),
      ((anzahl: 0, vorlaeufig: 0), 'Für 2027 sind noch keine Werte eingetragen', false),
      ((anzahl: 67, vorlaeufig: 1), 'Für 2027 ist 1 Wert vorläufig', false),
      ((anzahl: 67, vorlaeufig: 0), 'Werte für 2027 eingetragen, keiner vorläufig', true),
    ]) {
      testWidgets('Stand $parameter: „$befund“', (tester) async {
        await _starte(
          tester,
          uhr: () => _neujahr,
          parameter: parameter,
          vorbereiten: _nachDemAbschluss,
        );
        await _oeffneCheckliste(tester);

        // Auch ohne bekannten Stand lädt die Liste – die Aufgabe hat dann keinen Befund.
        expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
        expect(_inZeile(_parameter, find.text(befund)), findsOneWidget);
        expect(_erkannt(_parameter), erkannt);
        expect(find.text('${erkannt ? 1 : 0} von 12 erledigt'), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('Knopf öffnet die Übersicht der gelieferten Werte des Folgejahrs',
        (tester) async {
      final j = neuestesParameterjahr - 1;
      await _starte(
        tester,
        uhr: () => _neujahr,
        parameter: null,
        vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '${j + 1}');
          await db.setzeEinstellung(Einstellung.checklisteJahr, '$j');
        },
      );
      await _oeffneCheckliste(tester);

      await _tippe(tester, _inZeile(_parameter, find.widgetWithText(TextButton, 'Einstellungen')));
      expect(find.byType(ParameteruebersichtDialog), findsOneWidget);
      expect(find.text('Werte ${j + 1}'), findsOneWidget);
      expect(find.byType(JahresabschlussScreen), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne gelieferte Werte für das Folgejahr öffnet der Knopf die Einstellungen',
        (tester) async {
      await _starte(
        tester,
        parameter: null,
        vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '$neuestesParameterjahr');
          await db.setzeEinstellung(Einstellung.checklisteJahr, '$neuestesParameterjahr');
        },
      );
      await _oeffneCheckliste(tester);
      expect(
        find.text('Checkliste Jahreswechsel $neuestesParameterjahr/${neuestesParameterjahr + 1}'),
        findsOneWidget,
      );

      await _tippe(tester, _inZeile(_parameter, find.widgetWithText(TextButton, 'Einstellungen')));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(find.byType(EinstellungenScreen), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('liefert die App für das Folgejahr nichts, öffnet der Knopf die Einstellungen',
        (tester) async {
      // Die erste Lieferung beginnt mit 2026; für 2025 gibt es keine Übersicht.
      await _starte(
        tester,
        parameter: null,
        vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.planjahr, '2024');
          await db.setzeEinstellung(Einstellung.checklisteJahr, '2024');
        },
      );
      await _oeffneCheckliste(tester);
      expect(find.text('Checkliste Jahreswechsel 2024/2025'), findsOneWidget);

      await _tippe(tester, _inZeile(_parameter, find.widgetWithText(TextButton, 'Einstellungen')));
      expect(find.byType(ParameteruebersichtDialog), findsNothing);
      expect(find.byType(EinstellungenScreen), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Aufgabe Anfangssaldo', () {
    testWidgets('mit Konten: verglichen wird mit der Summe der Konten am 31.12. – offen mit '
        'der Summe, nach dem Anpassen erkannt', (tester) async {
      final db = await _starte(
        tester,
        uhr: () => _neujahr,
        parameter: null,
        vorbereiten: (db) async {
          await _nachDemAbschluss(db);
          await _kontenOhneVisaAbgleich(db);
          // Gleich dem Kontostand laut Auszug – früher hieß das „erkannt“.
          await db.setzeEinstellung(Einstellung.anfangssaldo, '18000');
        },
      );
      await _oeffneCheckliste(tester);

      expect(
        _inZeile(
          _anfangssaldo,
          find.text('Weicht von der Summe deiner Konten ab (${euro(31080)})'),
        ),
        findsOneWidget,
      );
      expect(_erkannt(_anfangssaldo), isFalse);
      expect(find.textContaining('Kontostand laut Auszug'), findsNothing);

      // Der Nutzer übernimmt die Summe der Konten als Anfangssaldo.
      await tester.runAsync(() => db.setzeEinstellung(Einstellung.anfangssaldo, '31080'));
      await tester.pumpAndSettle();
      expect(
        _inZeile(_anfangssaldo, find.text('Gleich der Summe deiner Konten am 31.12.2026')),
        findsOneWidget,
      );
      expect(_erkannt(_anfangssaldo), isTrue);
      expect(find.textContaining('Kontostand laut Auszug'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ohne Konto mit Anfangsstand wie bisher gegen den Kontostand laut Auszug',
        (tester) async {
      final db = await _starte(
        tester,
        uhr: () => _neujahr,
        parameter: null,
        vorbereiten: (db) async {
          await _nachDemAbschluss(db);
          await _jahr2026(db, 2480.30);
          await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
        },
      );
      await _oeffneCheckliste(tester);

      expect(
        _inZeile(
          _anfangssaldo,
          find.text('Weicht vom Kontostand laut Auszug ab (${euro(2480.30)})'),
        ),
        findsOneWidget,
      );
      expect(_erkannt(_anfangssaldo), isFalse);

      await tester.runAsync(() => db.setzeEinstellung(Einstellung.anfangssaldo, '2480.3'));
      await tester.pumpAndSettle();
      expect(
        _inZeile(_anfangssaldo, find.text('Gleich dem Kontostand laut Auszug vom 31.12.2026')),
        findsOneWidget,
      );
      expect(_erkannt(_anfangssaldo), isTrue);
      expect(find.textContaining('Summe deiner Konten'), findsNothing);
      // Auch das Dashboard bekommt die Erkennung wie bisher.
      final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
      final stand = container.read(checklistenstandProvider)!;
      expect(stand.pruefungGeladen, isTrue);
      expect(stand.pruefung.befunde['anfangssaldo']!.erkannt, isTrue);
      await beendeApp(tester);
    });

    for (final (fall, strom, erwartet) in [
      ('lädt', () => Completer<List<KontoabgleichZeile>>().future.asStream(), null),
      (
        'scheitert',
        () => Stream<List<KontoabgleichZeile>>.error(StateError('kaputt')),
        Checklistenpruefung.leer,
      ),
    ]) {
      testWidgets('$fall die Summe der Konten, gilt das für die ganze Erkennung',
          (tester) async {
        await _starte(
          tester,
          uhr: () => _neujahr,
          parameter: (anzahl: 67, vorlaeufig: 0),
          vorbereiten: (db) async {
            await _nachDemAbschluss(db);
            await _jahr2026(db, 2480.30);
            await db.setzeEinstellung(Einstellung.anfangssaldo, '2480.3');
          },
          ueberschreiben: [kontoabgleicheProvider.overrideWith((ref) => strom())],
        );
        final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
        expect(container.read(checklistenpruefungProvider), same(erwartet));
        await beendeApp(tester);
      });
    }

    // Die Summe der Konten behält beim Neuladen ihrer Quellen den alten Wert
    // und meldet kein Laden – die Erkennung muss die Quellen selbst ansehen.
    for (final (name, quelle, ueberschreiben) in <(String, ProviderBase<Object?>, Override)>[
      (
        'die Konten',
        kontenProvider,
        _neuLadenOhneEnde(
          kontenProvider,
          (ref) => ref.watch(kontenRepositoryProvider).beobachteKonten(),
        ),
      ),
      (
        'die Abgleiche',
        kontoabgleicheProvider,
        _neuLadenOhneEnde(
          kontoabgleicheProvider,
          (ref) => ref.watch(kontoabgleicheRepositoryProvider).beobachteAbgleiche(),
        ),
      ),
      (
        'die Zahlungen',
        alleZahlungenProvider,
        _neuLadenOhneEnde(alleZahlungenProvider, (ref) {
          final db = ref.watch(datenbankProvider);
          return db.select(db.zahlungen).watch();
        }),
      ),
    ]) {
      testWidgets('laden $name neu, ist die Erkennung noch nicht da', (tester) async {
        await _starte(
          tester,
          uhr: () => _neujahr,
          parameter: (anzahl: 67, vorlaeufig: 0),
          vorbereiten: (db) async {
            await _nachDemAbschluss(db);
            await _kontenOhneVisaAbgleich(db);
            await db.setzeEinstellung(Einstellung.anfangssaldo, '31080');
          },
          ueberschreiben: [ueberschreiben],
        );
        final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
        expect(container.read(checklistenpruefungProvider)!.befunde['anfangssaldo']!.text,
            'Gleich der Summe deiner Konten am 31.12.2026');

        container.invalidate(quelle);
        await tester.pump();
        final zustand = container.read(quelle) as AsyncValue<Object?>;
        expect((zustand.isLoading, zustand.hasValue), (true, true));
        // Die Summe selbst sieht davon nichts.
        expect(container.read(kontensummeAmProvider(DateTime.utc(2026, 12, 31))).isLoading,
            isFalse);
        expect(container.read(checklistenpruefungProvider), isNull);
        await beendeApp(tester);
      });
    }
  });

  testWidgets('scheitert eine Quelle der Erkennung, erscheint die Liste ohne Marken',
      (tester) async {
    await _starte(
      tester,
      uhr: () => _neujahr,
      parameter: (anzahl: 67, vorlaeufig: 0),
      vorbereiten: (db) async {
        await _nachDemAbschluss(db);
        await _position(db);
        await _standZum31Dezember(db);
      },
      ueberschreiben: [
        zaehlerRepositoryProvider.overrideWith(
          (ref) => _ZaehlerMitFehler(ref.watch(datenbankProvider)),
        ),
      ],
    );
    await _oeffneCheckliste(tester);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    // Wie ohne Erkennung: alle 16 Aufgaben, keine Marke, kein Befund, nichts ausgeblendet.
    expect(find.text('0 von 16 erledigt'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(16));
    expect(find.widgetWithText(StatusChip, 'erkannt'), findsNothing);
    expect(find.textContaining('ausgeblendet'), findsNothing);
    expect(find.text('Kredite prüfen'), findsOneWidget);
    expect(find.text(_parameterHinweis), findsOneWidget);
    await beendeApp(tester);
  });
}
