import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/dashboard/terminauswahl.dart';
import 'package:finanzplanung/domain/jahresabschluss/jahresabschluss.dart';
import 'package:finanzplanung/domain/sicherung/sicherungshinweis.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/vermoegen/jahresendstand.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_screen.dart';
import 'package:finanzplanung/ui/dashboard/terminkarte.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/jahresplan/prognose_anbieter.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/termine/terminstatus.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/abrechnungsliste.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_screen.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'abrechnungen_daten.dart';
import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'stand_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Bezeichnung, Wert und Zusatz der vier Kennzahlen im Kopf.
List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen der Karte „Bestand und Schulden“, von oben nach unten.
Iterable<Kennzahlzeile> _bestandWidgets(WidgetTester tester) =>
    tester.widgetList<Kennzahlzeile>(find.descendant(
      of: dashboardKarte('Bestand und Schulden'),
      matching: find.byType(Kennzahlzeile),
    ));

/// Werte der Karte „Bestand und Schulden“ nach Bezeichnung.
Map<String, String> _bestand(WidgetTester tester) =>
    {for (final z in _bestandWidgets(tester)) z.bezeichnung: z.wert};

/// Die Bezeichnungen der Karte „Bestand und Schulden“ in ihrer Reihenfolge.
List<String> _bestandzeilen(WidgetTester tester) =>
    [for (final z in _bestandWidgets(tester)) z.bezeichnung];

/// Die Zeile, die die Hinweise ohne Befund zusammenfasst.
final _inOrdnung = find.byKey(const ValueKey('hinweise_in_ordnung'));

/// Ob die Zeile „… in Ordnung“ das Symbol [symbol] trägt.
bool _symbol(IconData symbol) =>
    find.descendant(of: _inOrdnung, matching: find.byIcon(symbol)).evaluate().isNotEmpty;

double _oben(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

/// Unter welcher Überschrift der Karte „Hinweise“ die Zeile [text] steht:
/// „Zu erledigen“ oder „Lage“; `null`, wenn sie unter der Zeile „… in
/// Ordnung“ steht oder über keiner Überschrift.
String? _gruppe(WidgetTester tester, String text) {
  final zeile = _oben(tester, find.text(text));
  if (_inOrdnung.evaluate().isNotEmpty && _oben(tester, _inOrdnung) < zeile) return null;
  String? gruppe;
  var naechste = double.negativeInfinity;
  for (final ueberschrift in ['Zu erledigen', 'Lage']) {
    final f = find.descendant(of: dashboardKarte('Hinweise'), matching: find.text(ueberschrift));
    if (f.evaluate().isEmpty) continue;
    final oben = _oben(tester, f);
    if (oben < zeile && oben > naechste) {
      naechste = oben;
      gruppe = ueberschrift;
    }
  }
  return gruppe;
}

/// Ob der Tastaturfokus in der anklickbaren Fläche sitzt, die den Text [text]
/// trägt.
bool _fokusIn(WidgetTester tester, String text) {
  final kontext = FocusManager.instance.primaryFocus?.context;
  final flaeche = find.ancestor(of: find.text(text), matching: find.byType(InkWell));
  if (kontext == null || flaeche.evaluate().isEmpty) return false;
  final ziel = tester.element(flaeche.first);
  var drin = false;
  kontext.visitAncestorElements((e) {
    drin = identical(e, ziel);
    return !drin;
  });
  return drin;
}

/// Eine Kostenübersicht für [jahr] mit nur der Grundsteuer.
Future<void> _trageKostenuebersichtEin(
  AppDatenbank db,
  int id, {
  required int jahr,
  required double grundsteuer,
}) async {
  final wohnung = (await db.select(db.objekte).get()).first.id;
  await trageAbrechnungEin(db, id, wohnung: wohnung, jahr: jahr, art: 'hauskosten');
  await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id)))
      .write(const NebenkosteneckdatenCompanion(wohnform: Value('Eigenheim')));
  await NebenkostenRepository(db).speicherePosition(
    NebenkostenpositionenCompanion.insert(
      kostenart: 'Grundsteuer',
      schluessel: 'Direkt / Verbrauch',
      kostenHaus: Value(grundsteuer),
    ),
    eckdatenId: id,
  );
}

/// Ein Haushalt im eigenen Haus: 3.000 € Grundsteuer 2025, nichts vorausgezahlt.
Future<void> _ladeEigenesHaus(AppDatenbank db) async {
  // Ohne Einnahmen zeigt die Startseite noch keine Hinweise.
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        betrag: 3000,
        kategorie: 'Gehalt',
        intervall: 'monatlich',
      ));
  await db.update(db.objekte).write(const ObjekteCompanion(wohnform: Value('Eigenheim')));
  await _trageKostenuebersichtEin(db, 1, jahr: 2025, grundsteuer: 3000);
}

/// Text und Farbe des Chips in der Zeile „Nebenkosten“ der Karte „Hinweise“.
(String, StatusTyp) _nebenkostenchip(WidgetTester tester) {
  final chip = tester.widget<StatusChip>(find.descendant(
    of: find.ancestor(
      of: find.textContaining('Nebenkosten 2025: Ergebnis'),
      matching: find.byType(InkWell),
    ),
    matching: find.byType(StatusChip),
  ));
  return (chip.text, chip.typ);
}

/// [d] mit einer anderen Steuerzeile und anderen abgelaufenen Fristen.
DashboardDaten _mitSteuer(
  DashboardDaten d,
  Steuerzeile? steuer, {
  List<AbgelaufeneFrist> fristen = const [],
}) =>
    DashboardDaten(
      plan: d.plan,
      kennzahlen: d.kennzahlen,
      ausgaben: d.ausgaben,
      hinweise: d.hinweise,
      warnfristTage: d.warnfristTage,
      kreditAusgleich: d.kreditAusgleich,
      einnahmenAbweichend: d.einnahmenAbweichend,
      ausgabenAbweichend: d.ausgabenAbweichend,
      budgetUeber: d.budgetUeber,
      vermoegen: d.vermoegen,
      sparzieleRateZuNiedrig: d.sparzieleRateZuNiedrig,
      zaehlerNachzahlung: d.zaehlerNachzahlung,
      zaehlerOhneAbrechnung: d.zaehlerOhneAbrechnung,
      nebenkosten: d.nebenkosten,
      baufinanzierung: d.baufinanzierung,
      steuer: steuer,
      rente: d.rente,
      zuschuesse: d.zuschuesse,
      zuschuesseNurJahr: d.zuschuesseNurJahr,
      szenario: d.szenario,
      versicherungenFehlend: d.versicherungenFehlend,
      importOhneKategorie: d.importOhneKategorie,
      postenUeberfaellig: d.postenUeberfaellig,
      checkliste: d.checkliste,
      mehrjahre: d.mehrjahre,
      vorlaeufig: d.vorlaeufig,
      leer: d.leer,
      abgelaufeneFristen: fristen,
    );

/// Der Chip in der Hinweiszeile [text].
StatusChip _hinweischip(WidgetTester tester, String text) =>
    tester.widget<StatusChip>(find.descendant(
      of: find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first,
      matching: find.byType(StatusChip),
    ));

/// Ein Sicherungslauf, dessen letzte Prüfung Schäden an der Datenbank fand.
class _Beschaedigt extends Sicherungslauf {
  @override
  Sicherungsstand build() => const Sicherungsstand(beschaedigt: true);
}

/// Die Zeilen der Karte „Nächste Termine“: Bezeichnung, Chip, Farbe und
/// Tooltip des Chips, von oben nach unten.
List<(String, String, StatusTyp, String)> _terminzeilen(WidgetTester tester) => [
      for (final chip in tester.widgetList<StatusChip>(find.descendant(
        of: dashboardKarte('Nächste Termine'),
        matching: find.byType(StatusChip),
      )))
        (
          tester
              .widgetList<Text>(find.descendant(
                of: find.ancestor(of: find.byWidget(chip), matching: find.byType(InkWell)).first,
                matching: find.byType(Text),
              ))
              .first
              .data!,
          chip.text,
          chip.typ,
          tester
              .widget<Tooltip>(
                find.ancestor(of: find.byWidget(chip), matching: find.byType(Tooltip)).first,
              )
              .message!,
        ),
    ];

/// Die Zahl aus der Fußzeile „+ n weitere …“ der Karte „Nächste Termine“.
int _weitere(WidgetTester tester) {
  final fuss = tester
      .widgetList<Text>(find.descendant(
        of: dashboardKarte('Nächste Termine'),
        matching: find.textContaining('+ '),
      ))
      .single
      .data!;
  return int.parse(fuss.split(' ')[1]);
}

/// Gehalt 3.000 € und Miete 1.200 € im Monat – sonst nichts.
Future<void> _gehaltUndMiete(AppDatenbank db, {double gehalt = 3000}) async {
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: gehalt,
        intervall: 'monatlich',
      ));
  await _miete(db);
}

Future<void> _miete(AppDatenbank db, {double betrag = 1200}) =>
    db.into(db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: 'Miete',
          kategorie: 'Wohnen',
          art: 'Fix',
          betrag: betrag,
          intervall: 'monatlich',
        ));

/// Ein eigener Termin [tage] Tage nach dem Stichtag der Tests.
Future<void> _eigenerTermin(AppDatenbank db, int tage, String termin) =>
    db.into(db.termine).insert(TermineCompanion.insert(
          datum: DateTime.utc(2026, 12, 3 + tage),
          termin: termin,
          bereich: const Value('Mobilität'),
        ));

/// Ein einmaliger Posten, im Plan berücksichtigt.
Future<void> _posten(
  AppDatenbank db,
  String name,
  DateTime faelligAm, {
  DateTime? bezahltAm,
}) =>
    db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
          name: name,
          faelligAm: Value(faelligAm),
          betrag: -300,
          bezahltAm: Value(bezahltAm),
        ));

/// Der 10.02.2027: Der Januar 2027 ist vorbei, 2027 ist das Planjahr.
DateTime _imFebruar() => DateTime(2027, 2, 10, 8);

/// Das Konto aus der Umstellung mit [stand] als Anfangsstand am 01.01.2027,
/// dazu Gehalt und Miete; mit [vermoegen] eine Position mit diesem Stand.
Future<void> Function(AppDatenbank db) _mitKonto({
  double stand = 2000,
  double gehalt = 4000,
  double? vermoegen = 5000,
}) =>
    (db) async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '$stand');
      await (db.update(db.konten)..where((k) => k.bestand.equals(true))).write(KontenCompanion(
        name: const Value('Giro'),
        anfangsstand: Value(stand),
        anfangsstandAm: Value(DateTime.utc(2027, 1, 1)),
      ));
      if (gehalt > 0) {
        await _gehaltUndMiete(db, gehalt: gehalt);
      } else {
        await _miete(db);
      }
      if (vermoegen != null) {
        await db.into(db.vermoegenspositionen).insert(VermoegenspositionenCompanion.insert(
              bezeichnung: 'Tagesgeld',
              art: 'Tagesgeld',
              stand: vermoegen,
            ));
      }
    };

/// Cashflow- und Bestandkarte in Reihe 2.
(Rect, Rect) _reihe2(WidgetTester tester) => (
      tester.getRect(
        find.ancestor(of: find.textContaining('Cashflow '), matching: find.byType(Card)).first,
      ),
      tester.getRect(dashboardKarte('Bestand und Schulden')),
    );

/// Zeigt die Karte „Nächste Termine“ allein, [breite] breit, mit den
/// Beispieldaten und der Schrift um [schrift] vergrößert.
Future<void> _karteAllein(WidgetTester tester, {required double breite, double schrift = 1}) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatenbank(NativeDatabase.memory(), uhr: () => testUhrzeit);
  addTearDown(() async {
    if (find.byType(Terminkarte, skipOffstage: false).evaluate().isNotEmpty) {
      await beendeApp(tester);
    }
    await db.close();
  });
  await tester.runAsync(() => ladeMappe(db));
  await tester.pumpWidget(ProviderScope(
    overrides: [
      datenbankProvider.overrideWithValue(db),
      uhrProvider.overrideWithValue(() => testUhrzeit),
      stichtagProvider.overrideWithValue(testStichtag),
    ],
    child: MaterialApp(
      theme: appThema(),
      builder: (context, kind) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(schrift)),
        child: kind!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: breite,
              child: Terminkarte(
                onModulOeffnen: (_) {},
                onAusgabenOeffnen: () {},
                onSteuerOeffnen: (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('dashboard') as Map<String, dynamic>;
  double zahl(String name) => (soll[name] as num).toDouble();

  /// Chips der Hinweise mit Befund in der Mappe: erst „Zu erledigen“, dann
  /// „Lage“, in jeder Gruppe Rot vor Gelb vor Blau.
  final mitBefund = [
    // Strom: Betrag weicht ab. Fernseher: eine Rate fehlt.
    '1 Vertrag',
    '1 Kredit',
    '${soll['vertraegeHandlungsbedarf']} Verträge',
    // Die Nebenkostenabrechnung vom 14.11.2026 ist nicht abgehakt.
    '1 Posten',
    // Eingelesene Buchungen ohne Kategorie aus dem Blatt Kontoimport (Dashboard!G87): 1.
    '${mappe.bereich('kontoimport')['dashboard']} Buchung',
    // Jahreswechsel: eine von 16 Aufgaben.
    prozent(1 / 16),
    // Fehlende wichtige Versicherungen aus dem Blatt Versicherungscheck (Dashboard!G85): 1.
    '${mappe.bereich('versicherungscheck')['dashboard']} Versicherung',
    // Notgroschen 9.800 € bei 4.226,91 € Ausgaben im Monat; ein Sparziel braucht mehr Rate.
    'reicht 2,3 Monate',
    '1 Sparziel',
    // Kaltwasser und Gas laufen laut Prognose auf eine Nachzahlung zu.
    '2 Zähler',
    // Nebenkosten 2025: 4.080 € vorausgezahlt, 4.322,25 € abrechenbar.
    'Nachzahlung ${euro(242.25)}',
    // Rentenlücke des Haushalts aus dem Blatt Rente (Dashboard!G80): 533,97 €.
    euro((mappe.bereich('rente')['zeilen']['luecke']['haushalt'] as num).toDouble()),
    // Zusätzlich mögliche Zuschüsse. Das Blatt Zuschüsse nennt 62,61 € (Dashboard!G81), weil es
    // die Arbeitnehmersparzulage je Monat mitzählt; sie ist aber keine laufende Einnahme.
    euro(51.25),
    'Markus +${euro(zahl('kreditAusgleich'))}',
  ];

  /// Chips der Hinweise ohne Befund in der Mappe, in der Reihenfolge der Eingabe.
  final ohneBefund = [
    // Gehälter und Kindergeld sind im Haushaltsbuch wie geplant eingegangen.
    'keine',
    // Miete, Deutschlandticket, Kita und ETF-Sparplan sind wie geplant abgebucht.
    'keine',
    // Budget im Dezember: Noch liegt keine Kategorie darüber.
    'keine',
    // Steuer 2026: Ergebnis der Schätzung aus dem Blatt Steuer.
    'Erstattung ${euro(
      (mappe.bereich('steuer')['zeilen']['erstattung']['haushalt'] as num).toDouble(),
    )}',
    // Saldo im schwächsten Szenario aus dem Blatt Szenarien (Dashboard!G86): 1.312,05 €.
    euro((mappe.bereich('szenarien')['dashboard'] as num).toDouble()),
    // Nettovermögen 2022–2026 wie in der Mappe.
    prozent(
      (mappe.bereich('jahresabschluss')['mehrjahre']['nettoWachstum'] as num).toDouble(),
      nachkommastellen: 1,
    ),
  ];

  testWidgets('zeigt die Kennzahlen des Blatts Dashboard', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    expect(find.text('Stichtag 03.12.2026 · Planjahr 2026'), findsOneWidget);
    expect(_kennzahlen(tester), [
      (
        'Ø Einnahmen pro Monat',
        euro(zahl('einnahmenMonat')),
        'Planjahr, inkl. Sonderzahlungen',
      ),
      ('Ø Ausgaben pro Monat', euro(zahl('ausgabenMonat')), 'Laufende Ausgaben und Verträge'),
      ('Frei verfügbar pro Monat', euro(zahl('freiMonat')), 'Sparziel ${euroGanz(500)} erreicht'),
      (
        'Sparquote',
        prozent(zahl('sparquote'), nachkommastellen: 1),
        'Anteil frei verfügbar am Einkommen',
      ),
    ]);
    // 6.889,19 € Einnahmen, 3.630,34 € Ausgaben, 2.642,10 € frei, 38,4 % Sparquote.
    expect(find.textContaining('6.889,19'), findsOneWidget);
    expect(find.textContaining('38,4'), findsOneWidget);

    // Ohne Konto mit Anfangsstand gibt es keine Prognose: sechs Zeilen.
    expect(_bestand(tester), {
      'Kontostand 31.12. (Plan)': euro(zahl('kontostandJahresende')),
      // 71.250 € Vermögen minus 11.740,39 € Restschuld.
      'Nettovermögen': euro((mappe.bereich('vermoegen')['netto'] as num).toDouble()),
      'Restschuld Kredite': euro(zahl('restschuld')),
      'Davon getilgt': prozent(0.54),
      'Kreditraten pro Monat': euro(zahl('kreditratenMonat')),
      'Zinsen im Planjahr': euro(811.51),
    });
    expect(_bestand(tester)['Nettovermögen'], euro(59509.61));
    expect(_bestandzeilen(tester), [
      'Kontostand 31.12. (Plan)',
      'Nettovermögen',
      'Restschuld Kredite',
      'Davon getilgt',
      'Kreditraten pro Monat',
      'Zinsen im Planjahr',
    ]);
    expect('Davon getilgt: ${_bestand(tester)['Davon getilgt']}'.replaceAll('\u00A0', ' '),
        soll['getilgtHinweis']);
    await beendeApp(tester);
  });

  testWidgets('Cashflow und Ausgaben nach Kategorie stammen aus Plan und Stichtag', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    final kategorien = mappe.bereich('dashboardKategorien') as Map<String, dynamic>;

    expect(find.text('Cashflow 2026 – Plan'), findsOneWidget);
    for (final monat in ['Jan', 'Jun', 'Dez']) {
      expect(find.text(monat), findsOneWidget);
    }

    final summe = (kategorien['summeGesamt'] as num).toDouble();
    expect(find.text('Summe ${euro(summe)}'), findsOneWidget);
    // Jede Kategorie der Mappe hat Ausgaben; dazu kommt die Zeile der Kreditraten.
    for (final k in (kategorien['zeilen'] as List).cast<Map<String, dynamic>>()) {
      expect(find.text(k['kategorie'] as String), findsOneWidget);
      expect(find.text(euro((k['gesamt'] as num).toDouble())), findsOneWidget);
    }
    expect(find.text('Kreditraten'), findsOneWidget);
    // Wohnen ist mit 1.150 € der größte Posten: 27 % von 4.234,38 €.
    expect(find.text(prozent(1150 / summe)), findsOneWidget);
    expect(prozent(1150 / summe), startsWith('27'));
    await beendeApp(tester);
  });

  testWidgets('die Hinweise zählen wie die Mappe und führen in ihr Modul', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    for (final text in [
      'Kündigungsfristen in den nächsten 60 Tagen',
      'Kredite: Ausgleich zwischen Markus und Petra',
      'Einmalige Posten: überfällig',
      'Nebenkosten 2025: Ergebnis der Abrechnung',
      'Rente: Versorgungslücke pro Monat',
      'Zuschüsse: zusätzlich möglich pro Monat',
      'Versicherungscheck: wichtige fehlen',
      'Zu erledigen',
      'Lage',
      '6 weitere in Ordnung',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Was in Ordnung ist, steht zugeklappt nicht da.
    const gruen = [
      'Einnahmen: Eingang weicht vom Plan ab',
      'Ausgaben: Abbuchung weicht vom Plan ab',
      'Budget Dezember 2026: Kategorien über Budget',
      'Steuer 2026: Ergebnis der Schätzung',
      'Szenarien: Saldo pro Monat im schwächsten Fall',
      'Nettovermögen: Wachstum pro Jahr 2022–2026',
    ];
    for (final text in gruen) {
      expect(find.text(text), findsNothing, reason: text);
    }
    // Die Zeile zu den Terminen gibt es nicht mehr; die Karte zeigt sie selbst.
    expect(find.text('Termine: überfällig oder in den nächsten 30 Tagen'), findsNothing);
    expect(hinweisChips(tester), mitBefund);
    expect(_symbol(Icons.expand_more), isTrue);
    // Zusammen die „offenen Zahlungshinweise“ der Mappe.
    expect(soll['zahlungshinweise'], 2);

    await klappeHinweiseAuf(tester);
    for (final text in gruen) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(hinweisChips(tester), [...mitBefund, ...ohneBefund]);
    expect(find.text('6 weitere in Ordnung'), findsOneWidget);
    expect(_symbol(Icons.expand_less), isTrue);

    await _tippe(tester, find.text('Kredite: fehlende Raten'));
    expect(find.text('Neuer Kredit'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Einmalige Posten: überfällig'));
    expect(find.text('Jahresplan 2026'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Kündigungsfristen in den nächsten 60 Tagen'));
    expect(find.text('Neuer Vertrag'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Rente: Versorgungslücke pro Monat'));
    expect(find.text('Deckung des Wunscheinkommens'), findsNothing);
    expect(find.text('Rentenbeginn (angesetzt)'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Zuschüsse: zusätzlich möglich pro Monat'));
    expect(find.text('Zuschüsse & Leistungen – Check'), findsOneWidget);

    // Nach den Sprüngen ins Modul ist die Karte noch aufgeklappt.
    await _tippe(tester, find.text('Dashboard'));
    expect(_symbol(Icons.expand_less), isTrue);
    await _tippe(tester, find.text('Szenarien: Saldo pro Monat im schwächsten Fall'));
    expect(find.text('Szenarien im Vergleich'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Versicherungscheck: wichtige fehlen'));
    expect(find.text('Bedarfsliste'), findsOneWidget);

    // Der Hinweis zum Kontoimport öffnet das Haushaltsbuch gleich in der Import-Ansicht.
    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Kontoimport: Buchungen ohne Kategorie'));
    expect(find.text('Importierte Buchungen'), findsOneWidget);
    expect(find.text('CSV-Datei wählen'), findsOneWidget);
    // Über die Seitenleiste geöffnet, zeigt das Haushaltsbuch wieder seine Buchungen.
    await _tippe(tester, find.text('Dashboard'));
    await _tippe(tester, find.text('Haushaltsbuch'));
    expect(find.text('Importierte Buchungen'), findsNothing);
    expect(find.text('Neue Buchung'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Hinweise stehen in zwei Gruppen, das Rote zuerst', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    final folge = [
      find.text('Zu erledigen'),
      find.text('Verträge: Zahlung überfällig oder abweichend'),
      find.text('Kredite: fehlende Raten'),
      find.text('Kündigungsfristen in den nächsten 60 Tagen'),
      find.text('Einmalige Posten: überfällig'),
      find.text('Kontoimport: Buchungen ohne Kategorie'),
      find.text('Jahreswechsel 2026/2027: Checkliste erledigt'),
      find.text('Lage'),
      find.text('Versicherungscheck: wichtige fehlen'),
      find.textContaining('Notgroschen: '),
      find.text('Kredite: Ausgleich zwischen Markus und Petra'),
      find.text('6 weitere in Ordnung'),
    ];
    for (var i = 1; i < folge.length; i++) {
      expect(_oben(tester, folge[i - 1]), lessThan(_oben(tester, folge[i])), reason: '$i');
    }
    // Die Überschriften sind 36 hoch, der Text sitzt unten.
    final ueberschrift = tester.widget<Text>(find.text('Zu erledigen'));
    expect(ueberschrift.style?.color, AppFarben.textSekundaer);
    expect(
      _oben(tester, find.text('Verträge: Zahlung überfällig oder abweichend')) -
          _oben(tester, find.text('Zu erledigen')),
      lessThan(48),
    );
    await beendeApp(tester);
  });

  testWidgets('jeder Hinweis steht mit Befund in seiner Gruppe', (tester) async {
    // Die Baufinanzierung fließt ein, ihre Zinsbindung endet in vier Monaten;
    // ohne einbehaltene Lohnsteuer ergibt die Schätzung eine Nachzahlung.
    Future<void> vorbereiten(AppDatenbank db) async {
      await ladeMappe(db);
      await db
          .update(db.baufinanzierungen)
          .write(const BaufinanzierungenCompanion(aktiv: Value(true)));
      await db.update(db.steuerangaben).write(const SteuerangabenCompanion(lohnsteuer: Value(0)));
    }

    await starteApp(tester, vorbereiten: vorbereiten);
    final echt = ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)))
        .read(dashboardProvider)
        .requireValue;
    await beendeApp(tester);
    final steuerjahr = echt.steuer!.steuerjahr;
    expect(echt.steuer!.ergebnis, lessThan(0));
    expect(echt.baufinanzierung, isNotNull);

    // Was sich über die Daten nur mühsam herstellen ließe, bekommt hier einen
    // Befund: je eine Abweichung, ein Budget darüber, ein Jahr mit vorläufiger
    // Steuer, ein schrumpfendes Nettovermögen und ein roter schwächster Fall.
    final d = echt;
    final daten = DashboardDaten(
      plan: d.plan,
      kennzahlen: d.kennzahlen,
      ausgaben: d.ausgaben,
      hinweise: d.hinweise,
      warnfristTage: d.warnfristTage,
      kreditAusgleich: d.kreditAusgleich,
      einnahmenAbweichend: 1,
      ausgabenAbweichend: 1,
      budgetUeber: 1,
      vermoegen: d.vermoegen,
      sparzieleRateZuNiedrig: d.sparzieleRateZuNiedrig,
      zaehlerNachzahlung: d.zaehlerNachzahlung,
      zaehlerOhneAbrechnung: d.zaehlerOhneAbrechnung,
      nebenkosten: d.nebenkosten,
      baufinanzierung: d.baufinanzierung,
      steuer: d.steuer,
      rente: d.rente,
      zuschuesse: d.zuschuesse,
      szenario: -100,
      versicherungenFehlend: d.versicherungenFehlend,
      importOhneKategorie: d.importOhneKategorie,
      postenUeberfaellig: d.postenUeberfaellig,
      checkliste: d.checkliste,
      mehrjahre: Mehrjahresuebersicht(
        jahre: [
          for (final (jahr, vermoegen) in [(2024, 10000.0), (2025, 8000.0)])
            Jahreszeile(
              werte: Jahreswerte(
                jahr: jahr,
                einnahmen: 60000,
                ausgaben: 45000,
                gesamtvermoegen: vermoegen,
                schulden: 0,
              ),
              deltaNettovermoegen: jahr == 2024 ? null : -2000,
            ),
        ],
        inflation: 0.02,
      ),
      vorlaeufig: const [(jahr: 2025, steuer: true, nebenkosten: false)],
      leer: d.leer,
    );
    await starteApp(tester, vorbereiten: vorbereiten, ueberschreiben: [
      dashboardProvider.overrideWithValue(AsyncData(daten)),
      jahresendstandProvider.overrideWithValue(
        const Jahresendstand(lage: Jahresendlage.pruefen, planjahr: 2026),
      ),
      zweitordnerstandProvider.overrideWithValue(
        const Zweitordnerstand(ordner: 'Stick', tage: zweitordnerWarnfristTage + 1),
      ),
      sicherungslaufProvider.overrideWith(_Beschaedigt.new),
    ]);

    // Die Gruppen der Tabelle, Zeile für Zeile; die Überträge prüft der Test
    // des Kontoimports, den Stand zum Festhalten der Test zum Jahresende.
    const zuErledigen = 'Zu erledigen';
    const lage = 'Lage';
    final tabelle = [
      ('Jahresende: automatisch festgehaltenen Stand prüfen', zuErledigen),
      ('Kündigungsfristen in den nächsten 60 Tagen', zuErledigen),
      ('Verträge: Zahlung überfällig oder abweichend', zuErledigen),
      ('Kredite: fehlende Raten', zuErledigen),
      ('Einmalige Posten: überfällig', zuErledigen),
      ('Einnahmen: Eingang weicht vom Plan ab', zuErledigen),
      ('Ausgaben: Abbuchung weicht vom Plan ab', zuErledigen),
      ('Budget Dezember 2026: Kategorien über Budget', zuErledigen),
      ('Notgroschen: Ziel ${zahlKurz(d.vermoegen!.notgroschenMonate)} Monatsausgaben', lage),
      ('Sparziele: Rate zu niedrig', lage),
      ('Zähler: Nachzahlung erwartet', lage),
      ('Nebenkosten 2025: Ergebnis der Abrechnung', lage),
      ('Baufinanzierung: Ende der Zinsbindung', zuErledigen),
      ('Steuer $steuerjahr: Ergebnis der Schätzung', lage),
      ('Rente: Versorgungslücke pro Monat', lage),
      ('Zuschüsse: zusätzlich möglich pro Monat', lage),
      ('Szenarien: Saldo pro Monat im schwächsten Fall', lage),
      ('Versicherungscheck: wichtige fehlen', lage),
      ('Kontoimport: Buchungen ohne Kategorie', zuErledigen),
      ('Sicherung im zweiten Ordner', zuErledigen),
      ('Datenbank: Prüfung meldet Schäden', zuErledigen),
      ('Jahreswechsel 2026/2027: Checkliste erledigt', zuErledigen),
      ('Jahr 2025: Steuer noch vorläufig', zuErledigen),
      ('Nettovermögen: Wachstum pro Jahr 2024–2025', lage),
      ('Kredite: Ausgleich zwischen Markus und Petra', lage),
    ];
    for (final (text, gruppe) in tabelle) {
      expect(find.text(text), findsOneWidget, reason: text);
      expect(_gruppe(tester, text), gruppe, reason: text);
    }
    // Alles hat einen Befund: Es gibt keine Zeile „… in Ordnung“.
    expect(_inOrdnung, findsNothing);
    expect(hinweisChips(tester), hasLength(tabelle.length));
    // Der Stand zum Jahresende steht vor dem Roten.
    expect(hinweisChips(tester).first, 'prüfen');
    await beendeApp(tester);
  });

  testWidgets('eigenes Haus ohne Vorauszahlung: Kosten ohne Warnfarbe', (tester) async {
    final db = await starteApp(tester, vorbereiten: _ladeEigenesHaus);
    // Wie ein Guthaben gehört die Zeile zu denen, die in Ordnung sind.
    expect(find.text('Nebenkosten 2025: Ergebnis der Abrechnung'), findsNothing);
    await klappeHinweiseAuf(tester);
    expect(_nebenkostenchip(tester), ('Kosten ${euro(3000)}', StatusTyp.positiv));

    // Mit einer Vorauszahlung gibt es wieder etwas nachzuzahlen.
    await tester.runAsync(() => db
        .update(db.nebenkosteneckdaten)
        .write(const NebenkosteneckdatenCompanion(vorauszahlungSumme: Value(100))));
    await tester.pumpAndSettle();
    expect(_nebenkostenchip(tester), ('Nachzahlung ${euro(2900)}', StatusTyp.warnung));
    expect(_gruppe(tester, 'Nebenkosten 2025: Ergebnis der Abrechnung'), 'Lage');
    await beendeApp(tester);
  });

  testWidgets('eigenes Haus: Startseite und Modul nennen das Ergebnis gleich', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _ladeEigenesHaus(db);
      // Erst ab zwei Abrechnungen gibt es die Liste.
      await _trageKostenuebersichtEin(db, 2, jahr: 2024, grundsteuer: 2800);
    });
    await klappeHinweiseAuf(tester);
    final (wort, _) = _nebenkostenchip(tester);
    expect(wort, 'Kosten ${euro(3000)}');

    await _tippe(tester, find.text('Zähler & Nebenkosten'));
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
    final wahl = (tester.element(find.byType(NebenkostenBereich)) as WidgetRef)
        .read(nebenkostenwahlProvider.notifier)
      ..waehle(1);
    await tester.pumpAndSettle();
    expect(_kennzahlen(tester)[2], ('Ergebnis', wort, 'nachgerechnet'));

    wahl.zeigeListe();
    await tester.pumpAndSettle();
    expect(_kennzahlen(tester).first, ('Ergebnis 2025', wort, 'aus 1 Abrechnung'));
    // Im Gruppenkopf und in der Zeile.
    expect(
      find.descendant(of: find.byType(Abrechnungsuebersicht), matching: find.text(wort)),
      findsNWidgets(2),
    );
    await beendeApp(tester);
  });

  testWidgets('die Zeile „in Ordnung“ klappt per Klick und Tastatur auf und zu', (tester) async {
    final semantik = tester.ensureSemantics();
    await starteApp(tester, vorbereiten: ladeMappe);
    const text = '6 weitere in Ordnung';
    const gruen = 'Steuer 2026: Ergebnis der Schätzung';

    expect(_symbol(Icons.expand_more), isTrue);
    expect(tester.getSemantics(_inOrdnung),
        isSemantics(label: text, isButton: true, hasExpandedState: true, isExpanded: false));
    final zeile = find.ancestor(of: find.text(text), matching: find.byType(InkWell));
    expect(tester.getSize(zeile).height, 48);
    expect(tester.widget<Text>(find.text(text)).style?.color, AppFarben.textSekundaer);
    expect(find.descendant(of: _inOrdnung, matching: find.byType(StatusChip)), findsNothing);

    await _tippe(tester, find.text(text));
    expect(_symbol(Icons.expand_less), isTrue);
    expect(find.text(gruen), findsOneWidget);
    expect(find.text(text), findsOneWidget, reason: 'der Text bleibt');
    expect(tester.getSemantics(_inOrdnung), isSemantics(isExpanded: true));
    // Die Hinweise ohne Befund stehen unter der Zeile.
    expect(_oben(tester, find.text(gruen)), greaterThan(_oben(tester, find.text(text))));

    await _tippe(tester, find.text(text));
    expect(_symbol(Icons.expand_more), isTrue);
    expect(find.text(gruen), findsNothing);

    // Mit der Tastatur: Eingabe klappt auf, Leertaste wieder zu.
    Focus.of(tester.element(find.text(text))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_symbol(Icons.expand_less), isTrue);
    expect(find.text(gruen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(_symbol(Icons.expand_more), isTrue);
    expect(find.text(gruen), findsNothing);
    expect(tester.getSemantics(_inOrdnung), isSemantics(isExpanded: false));
    semantik.dispose();
    await beendeApp(tester);
  });

  testWidgets('eine gehaltene Eingabetaste klappt die Zeile „in Ordnung“ nur einmal um',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    Focus.of(tester.element(find.text('6 weitere in Ordnung'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      expect(_symbol(Icons.expand_less), isTrue, reason: 'nach $i Wiederholungen');
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_symbol(Icons.expand_less), isTrue);
    await beendeApp(tester);
  });

  for (final (ziel, modul) in [
    ('Alle Termine', Modul.termine),
    ('Verträge: Zahlung überfällig oder abweichend', Modul.vertraege),
  ]) {
    testWidgets('eine gehaltene Eingabetaste auf „$ziel“ öffnet nur dieses eine Modul',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      Modul offen() => tester.widget<Seitenleiste>(find.byType(Seitenleiste)).aktiv;

      for (var i = 0; i < 120 && !_fokusIn(tester, ziel); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(_fokusIn(tester, ziel), isTrue);

      // Mit der Startseite verschwindet die Zeile, und der Fokus fällt in die
      // Seitenleiste: Die noch gehaltene Taste darf dort kein Modul öffnen.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        expect(offen(), modul, reason: 'nach $i Wiederholungen');
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(offen(), modul);
      await beendeApp(tester);
    });
  }

  testWidgets('Tab führt nach den Terminen durch die Hinweise bis zur Zeile „in Ordnung“',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    const erste = 'Verträge: Zahlung überfällig oder abweichend';
    const inOrdnung = '6 weitere in Ordnung';

    // Gelesen wird von oben nach unten: erst die Karte „Nächste Termine“,
    // dann die erste Zeile unter „Zu erledigen“.
    var termineVorher = false;
    for (var i = 0; i < 120 && !_fokusIn(tester, erste); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      termineVorher = termineVorher || _fokusIn(tester, 'Alle Termine');
    }
    expect(_fokusIn(tester, erste), isTrue);
    expect(termineVorher, isTrue);

    for (var i = 0; i < 40 && !_fokusIn(tester, inOrdnung); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(_fokusIn(tester, inOrdnung), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_symbol(Icons.expand_less), isTrue);
    await beendeApp(tester);
  });

  testWidgets('Fokus umrandet Hinweiszeilen und die Zeile „in Ordnung“', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    bool umrandet(String text) => find
        .descendant(
          of: find.ancestor(of: find.text(text), matching: find.byType(InkWell)),
          matching: find.byWidgetPredicate((w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border is Border &&
              ((w.decoration as BoxDecoration).border! as Border).left.color ==
                  AppFarben.primaer),
        )
        .evaluate()
        .isNotEmpty;

    for (final text in ['Kredite: fehlende Raten', '6 weitere in Ordnung']) {
      final zeile = find.ancestor(of: find.text(text), matching: find.byType(InkWell));
      expect(tester.widget<InkWell>(zeile).focusColor, Colors.transparent);
      expect(umrandet(text), isFalse, reason: text);
      Focus.of(tester.element(find.text(text))).requestFocus();
      await tester.pumpAndSettle();
      expect(umrandet(text), isTrue, reason: text);
    }
    expect(umrandet('Kredite: fehlende Raten'), isFalse);
    await beendeApp(tester);
  });

  testWidgets('ein abgehakter Termin verschwindet von der Karte', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    const name = 'Freistellungsauftrag & Sparer-Pauschbetrag prüfen';
    List<String> namen() => [for (final z in _terminzeilen(tester)) z.$1];

    expect(namen(), contains(name));
    final vorher = _weitere(tester);

    // Ein eigener Termin am 31.12.2026, in 28 Tagen.
    await tester.runAsync(() async {
      final termin =
          await (db.select(db.termine)..where((t) => t.termin.equals(name))).getSingle();
      await ErledigteTermineRepository(db).abhaken(
        schluessel: (art: Terminart.eigener, kennung: '${termin.id}', anlass: '2026-12-31'),
        erledigtAm: DateTime.utc(2026, 12, 3),
        bezeichnung: name,
        bereich: termin.bereich,
      );
    });
    await tester.pumpAndSettle();
    expect(namen(), isNot(contains(name)));
    expect(namen(), hasLength(6));
    expect(_weitere(tester), vorher - 1);
    await beendeApp(tester);
  });

  group('Karte „Nächste Termine“', () {
    testWidgets('zeigt die ersten sechs Termine der Liste', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      final liste = ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)))
          .read(terminlisteProvider)
          .requireValue;
      final auswahl = waehleTermine(liste);

      expect(_terminzeilen(tester), [
        for (final t in auswahl.zeilen)
          (
            t.eintrag.bezeichnung,
            terminkartenchip(t).text,
            terminkartenchip(t).typ,
            terminkartenchip(t).tooltip,
          ),
      ]);
      // Mit den Beispieldaten: die überfällige Nebenkostenabrechnung und fünf der
      // sechs Termine am 31.12.
      expect(_terminzeilen(tester), [
        ('Abrechnung: Nebenkostenabrechnung', 'Überfällig', StatusTyp.kritisch, 'vor 19 Tagen'),
        ('Kündigungsfrist: Internet & Festnetz', 'in 28 Tagen', StatusTyp.warnung, 'Dringend'),
        ('Kündigungsfrist: Streaming-Abo', 'in 28 Tagen', StatusTyp.warnung, 'Dringend'),
        ('Abrechnungsjahr endet: Kaltwasser', 'in 28 Tagen', StatusTyp.warnung, 'Dringend'),
        ('Abrechnungsjahr endet: Gas Heizung', 'in 28 Tagen', StatusTyp.warnung, 'Dringend'),
        (
          'Freistellungsauftrag & Sparer-Pauschbetrag prüfen',
          'in 28 Tagen',
          StatusTyp.warnung,
          'Dringend',
        ),
      ]);
      expect(weitereText(auswahl), '+ 28 weitere Termine, davon 2 dringend');
      expect(
        find.descendant(
          of: dashboardKarte('Nächste Termine'),
          matching: find.text('+ 28 weitere Termine, davon 2 dringend'),
        ),
        findsOneWidget,
      );
      expect(find.text('Termine: überfällig oder in den nächsten 30 Tagen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Klicks führen wie in der Terminliste', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);

      await _tippe(tester, find.text('Kündigungsfrist: Internet & Festnetz'));
      expect(find.text('Neuer Vertrag'), findsOneWidget);

      await _tippe(tester, find.text('Dashboard'));
      await _tippe(tester, find.text('Freistellungsauftrag & Sparer-Pauschbetrag prüfen'));
      expect(find.text('Termin bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, find.text('Alle Termine'));
      expect(find.text('Neuer Termin'), findsOneWidget);

      await _tippe(tester, find.text('Dashboard'));
      await _tippe(tester, find.text('+ 28 weitere Termine, davon 2 dringend'));
      expect(find.text('Neuer Termin'), findsOneWidget);
      await beendeApp(tester);
    });

    group('Vorauszahlung und Weiterantrag', () {
      Future<void> daten(AppDatenbank db) async {
        await _gehaltUndMiete(db);
        await db.setzeEinstellung(Einstellung.steuerjahr, '2026');
        await db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
              steuerjahr: 2027,
              person: 'Gemeinsam',
              faelligAm: DateTime.utc(2027, 3, 10),
              einkommensteuer: const Value(275),
            ));
        await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
              art: 'wohngeld',
              von: Value(DateTime.utc(2027, 1, 1)),
              bis: Value(DateTime.utc(2027, 6, 30)),
            ));
      }

      final rate = 'Steuervorauszahlung 2027 (${euro(275)})';
      const antrag = 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027';
      DateTime uhr() => DateTime(2027, 3, 15, 8);
      final aufDerKarte = find.byType(Terminkarte);
      Finder zeile(String text) => find.descendant(of: aufDerKarte, matching: find.text(text));

      testWidgets('beide stehen auf der Karte und führen in ihr Modul', (tester) async {
        final db = await starteApp(tester, uhr: uhr, vorbereiten: daten);
        expect(_terminzeilen(tester), [
          (rate, 'Überfällig', StatusTyp.kritisch, 'vor 5 Tagen'),
          (antrag, 'in 47 Tagen', StatusTyp.info, 'Bald'),
        ]);

        await _tippe(tester, zeile(rate));
        expect(find.byType(SteuerScreen), findsOneWidget);
        expect(await tester.runAsync(() => db.einstellung(Einstellung.steuerjahr)), '2027');

        await _tippe(tester, find.text('Dashboard'));
        await _tippe(tester, zeile(antrag));
        expect(find.byType(ZuschuesseScreen), findsOneWidget);
        await beendeApp(tester);
      });

      testWidgets('eine überfällige Rate bringt keine Zeile unter „Hinweise“', (tester) async {
        List<String> hinweise() => [
              for (final t in tester.widgetList<Text>(
                find.descendant(of: dashboardKarte('Hinweise'), matching: find.byType(Text)),
              ))
                t.data!,
            ];
        final db = await starteApp(tester, uhr: uhr, vorbereiten: daten);
        await klappeHinweiseAuf(tester);
        expect(zeile(rate), findsOneWidget);
        final mit = hinweise();
        expect(mit.where((t) => t.contains('orauszahlung')), isEmpty);

        await tester.runAsync(() => db.delete(db.steuervorauszahlungen).go());
        await tester.pumpAndSettle();
        expect(zeile(rate), findsNothing);
        expect(hinweise(), mit);
        await beendeApp(tester);
      });

      testWidgets('lassen sich die Raten nicht lesen, fehlen nur sie, ohne Band', (tester) async {
        await starteApp(tester, uhr: uhr, vorbereiten: daten, ueberschreiben: [
          vorauszahlungenProvider.overrideWith((ref) => Stream.error(StateError('gesperrt'))),
        ]);
        expect(find.byType(KpiKarte), findsNWidgets(4));
        expect(dashboardKarte('Hinweise'), findsOneWidget);
        expect(zeile(rate), findsNothing);
        expect(zeile(antrag), findsOneWidget);
        expect(find.textContaining('ließen sich nicht lesen'), findsNothing);
        await beendeApp(tester);
      });
    });

    testWidgets('mit der Tastatur: Tab bis „Alle Termine“, Eingabe öffnet die Terminliste',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);

      // Der Fokus sitzt in der Schaltfläche selbst, nicht in einem Bereich
      // um sie herum.
      bool fokusBei(String text) {
        final kontext = FocusManager.instance.primaryFocus?.context;
        if (kontext == null) return false;
        final knopf = tester.element(find
            .ancestor(
              of: find.text(text),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            )
            .first);
        var drin = false;
        kontext.visitAncestorElements((e) {
          drin = identical(e, knopf);
          return !drin;
        });
        return drin;
      }

      for (var i = 0; i < 80 && !fokusBei('Alle Termine'); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(fokusBei('Alle Termine'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Neuer Termin'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('mehr als sechs dringende: „+ 2 weitere dringende Termine“', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _miete(db);
        for (var t = 1; t <= 8; t++) {
          await _eigenerTermin(db, t, 'Termin in $t Tagen');
        }
      });

      expect([for (final z in _terminzeilen(tester)) z.$1],
          [for (var t = 1; t <= 6; t++) 'Termin in $t Tagen']);
      expect(find.text('+ 2 weitere dringende Termine'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('nur ferne Termine: der Satz und ein grauer Chip', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _miete(db);
        await _eigenerTermin(db, 200, 'Reisepass verlängern');
      });

      expect(find.text('In den nächsten 30 Tagen steht nichts an.'), findsOneWidget);
      expect(_terminzeilen(tester),
          [('Reisepass verlängern', 'in 200 Tagen', StatusTyp.neutral, 'Geplant')]);
      await beendeApp(tester);
    });

    testWidgets('ohne Termine: „Keine Termine in den nächsten 24 Monaten.“', (tester) async {
      await starteApp(tester, vorbereiten: _miete);

      expect(find.text('Keine Termine in den nächsten 24 Monaten.'), findsOneWidget);
      expect(_terminzeilen(tester), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('eine lange Bezeichnung endet mit „…“ und steht ganz im Tooltip', (tester) async {
      final lang = 'Sonderkündigung wegen Preiserhöhung prüfen ' * 3;
      await starteApp(tester, vorbereiten: (db) async {
        await _miete(db);
        await _eigenerTermin(db, 5, lang.trim());
        await _eigenerTermin(db, 6, 'TÜV');
      });

      final text = tester.widget<Text>(find.text(lang.trim()));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(tooltipMit(lang.trim()), findsOneWidget);
      expect(tooltipMit('TÜV'), findsNothing);
      // Vorgelesen wird sie schon ganz, nicht noch einmal als Tooltip.
      expect(vorgeleseneTooltips(tester), isNot(contains(contains(lang.trim()))));
      await beendeApp(tester);
    });

    testWidgets('lädt die Terminliste, steht die Karte ruhig, der Rest steht', (tester) async {
      await starteApp(
        tester,
        vorbereiten: ladeMappe,
        ueberschreiben: [terminlisteProvider.overrideWithValue(const AsyncLoading())],
      );

      expect(find.text('Termine werden geladen …'), findsOneWidget);
      expect(find.byType(KpiKarte), findsNWidgets(4));
      expect(find.text('Bestand und Schulden'), findsOneWidget);
      expect(hinweisChips(tester), mitBefund);
      await beendeApp(tester);
    });

    testWidgets('bei einem Fehler der Terminliste fällt nur die Karte aus', (tester) async {
      await starteApp(
        tester,
        vorbereiten: ladeMappe,
        ueberschreiben: [
          terminlisteProvider.overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
        ],
      );

      expect(find.text('Termine konnten nicht geladen werden.'), findsOneWidget);
      expect(find.text('Bad state: kaputt'), findsOneWidget);
      expect(find.byType(KpiKarte), findsNWidgets(4));
      // Keine Zeile zählt mit „keine“ dringenden Termine weiter, als wäre nichts.
      expect(find.textContaining('Termine:'), findsNothing);
      expect(hinweisChips(tester), mitBefund);
      await beendeApp(tester);
    });
  });

  group('leere Startseite', () {
    testWidgets('ohne Daten führt der Leerzustand zu den Einnahmen und Ausgaben', (tester) async {
      await starteApp(tester);

      expect(find.text('Noch keine Daten'), findsOneWidget);
      expect(find.byType(KpiKarte), findsNothing);
      expect(find.text('Nächste Termine'), findsNothing);
      expect(find.text('Hinweise'), findsNothing);

      await _tippe(tester, find.text('Einnahmen & Ausgaben erfassen'));
      expect(find.text('Noch keine Daten'), findsNothing);
      expect(find.text('Neue Einnahme'), findsWidgets);
      await beendeApp(tester);
    });

    for (final (tage, chip, typ, satz) in [
      (40, 'in 40 Tagen', StatusTyp.info, true),
      (5, 'in 5 Tagen', StatusTyp.warnung, false),
    ]) {
      testWidgets('mit einem Termin in $tage Tagen steht die Karte unter dem Leerzustand',
          (tester) async {
        await starteApp(tester, vorbereiten: (db) => _eigenerTermin(db, tage, 'TÜV Auto'));

        expect(find.text('Noch keine Daten'), findsOneWidget);
        expect(find.byType(KpiKarte), findsNothing);
        expect(find.text('Hinweise'), findsNothing);
        expect(_terminzeilen(tester).single.$2, chip);
        expect(_terminzeilen(tester).single.$3, typ);
        expect(find.text('In den nächsten 30 Tagen steht nichts an.'),
            satz ? findsOneWidget : findsNothing);
        // Eine Spalte von 464, mittig unter dem Modulkopf, 24 Abstand.
        final leer = tester.getRect(dashboardKarte('Noch keine Daten'));
        final karte = tester.getRect(dashboardKarte('Nächste Termine'));
        expect(leer.width, 464);
        expect(karte.width, 464);
        expect(karte.left, leer.left);
        expect(karte.top - leer.bottom, 24);
        final inhalt = tester.getRect(find.byType(DashboardScreen));
        expect(leer.center.dx, closeTo(inhalt.center.dx, 0.5));

        await _tippe(tester, find.text('TÜV Auto'));
        expect(find.text('Termin bearbeiten'), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('wird der letzte Termin gelöscht, steht der Leerzustand wieder allein',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => _eigenerTermin(db, 40, 'TÜV Auto'));
      expect(find.text('Nächste Termine'), findsOneWidget);

      await tester.runAsync(() => db.delete(db.termine).go());
      await tester.pumpAndSettle();
      expect(find.text('Nächste Termine'), findsNothing);
      expect(find.text('TÜV Auto'), findsNothing);
      expect(find.text('Noch keine Daten'), findsOneWidget);
      await beendeApp(tester);
    });

    for (final (fall, termine) in [
      ('lädt', const AsyncLoading<Terminliste>()),
      ('hat einen Fehler', AsyncError<Terminliste>(StateError('kaputt'), StackTrace.empty)),
    ]) {
      testWidgets('ohne Daten: Die Terminliste $fall – keine Karte', (tester) async {
        await starteApp(
          tester,
          vorbereiten: (db) => _eigenerTermin(db, 5, 'TÜV Auto'),
          ueberschreiben: [terminlisteProvider.overrideWithValue(termine)],
        );

        expect(find.text('Noch keine Daten'), findsOneWidget);
        expect(find.text('Nächste Termine'), findsNothing);
        await beendeApp(tester);
      });
    }
  });

  testWidgets('eine Buchung lässt sich direkt vom Dashboard erfassen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);

    await _tippe(tester, find.text('Buchung erfassen'));
    expect(find.text('Neue Buchung'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.text('Neue Buchung'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ohne Sparziel, Kredite und Fristen bleibt alles im grünen Bereich', (tester) async {
    await starteApp(tester, vorbereiten: _gehaltUndMiete);

    final kennzahlen = _kennzahlen(tester);
    expect(kennzahlen[0].$2, euro(3000));
    expect(kennzahlen[1].$2, euro(1200));
    expect(
      kennzahlen[2],
      ('Frei verfügbar pro Monat', euro(1800), 'nach Ausgaben und Kreditraten'),
    );
    expect(kennzahlen[3].$2, prozent(0.6, nachkommastellen: 1));

    // Kein geteilter Kredit: Die Zeile zum Ausgleich entfällt.
    // Ohne zugeordnetes Gehalt bleibt jedes Szenario beim Saldo von heute.
    // Ohne Verträge sagt der Versicherungscheck noch nichts, ohne Importliste auch der
    // Kontoimport nicht, ohne Buchungen der Abgleich der Einnahmen.
    // Im Dezember steht außerdem der Jahreswechsel an – als einziger Befund.
    expect(hinweisChips(tester), [prozent(0)]);
    expect(find.text('Zu erledigen'), findsOneWidget);
    expect(find.text('Lage'), findsNothing);
    expect(find.text('4 weitere in Ordnung'), findsOneWidget);
    await klappeHinweiseAuf(tester);
    expect(hinweisChips(tester), [prozent(0), 'keine', 'in Ordnung', 'plangemäß', euro(1800)]);
    expect(find.textContaining('Ausgleich'), findsNothing);
    expect(_bestand(tester)['Restschuld Kredite'], euro(0));
    // Ohne Vermögen kein Nettovermögen, ohne Konto mit Anfangsstand keine Prognose.
    expect(_bestandzeilen(tester), [
      'Kontostand 31.12. (Plan)',
      'Restschuld Kredite',
      'Davon getilgt',
      'Kreditraten pro Monat',
      'Zinsen im Planjahr',
    ]);
    // Eine einzige Kategorie trägt die ganze Summe.
    expect(find.text('Wohnen'), findsOneWidget);
    expect(find.text(prozent(1)), findsOneWidget);
    await beendeApp(tester);
  });

  group('Hinweis „Zuschüsse: zusätzlich möglich pro Monat“', () {
    const zeile = 'Zuschüsse: zusätzlich möglich pro Monat';

    /// Eine Person ohne Miete und Kinder; mit einem Beleg ist die Riester-Zulage
    /// schon genutzt.
    Future<void> Function(AppDatenbank) haushalt(double lohn, {bool riester = true}) =>
        (db) async {
          await _gehaltUndMiete(db);
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
          if (lohn > 0) {
            await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
                  steuerjahr: 2026,
                  person: 'Person 1',
                  bruttolohn: Value(lohn),
                ));
          }
          if (riester) {
            await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
                  datum: DateTime.utc(2025, 3, 1),
                  beschreibung: 'Vertrag',
                  steuerkategorie: 'Riester-Beiträge',
                  betrag: 60,
                ));
          }
        };

    for (final (fall, vorbereiten, typ, text) in [
      ('ein Betrag im Monat', haushalt(45000, riester: false), StatusTyp.info, euro(175 / 12)),
      ('nur ein Betrag im Jahr', haushalt(38500), StatusTyp.info, 'nur als Jahresbetrag'),
      ('nichts', haushalt(45000), StatusTyp.neutral, 'nichts'),
    ]) {
      testWidgets(fall, (tester) async {
        await starteApp(tester, vorbereiten: vorbereiten);
        await klappeHinweiseAuf(tester);
        final chip = _hinweischip(tester, zeile);
        expect((chip.typ, chip.text), (typ, text));
        await beendeApp(tester);
      });
    }

    testWidgets('ohne Einkommen keine Zeile', (tester) async {
      await starteApp(tester, vorbereiten: haushalt(0));
      await klappeHinweiseAuf(tester);
      expect(find.text(zeile), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('lassen sich die Bewilligungen nicht lesen, fehlt nur diese Zeile',
        (tester) async {
      await starteApp(tester, vorbereiten: haushalt(38500), ueberschreiben: [
        bewilligungenProvider.overrideWith((ref) => Stream.error(StateError('gesperrt'))),
      ]);
      await klappeHinweiseAuf(tester);
      expect(find.text(zeile), findsNothing);
      expect(find.text('Szenarien: Saldo pro Monat im schwächsten Fall'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('was bewilligt ist, zählt nicht mehr', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await haushalt(18000)(db);
        await db.into(db.zuschussangaben).insert(const ZuschussangabenCompanion(
              id: Value(1),
              mietenstufe: Value('IV'),
              erwachsene: Value(1),
              bruttokaltmiete: Value(550),
            ));
        await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
              art: 'wohngeld',
              von: Value(DateTime.utc(2026, 1, 1)),
              bis: Value(DateTime.utc(2026, 12, 31)),
              betragMonat: const Value(180),
            ));
      });
      await klappeHinweiseAuf(tester);
      // Es bleibt die Wohnungsbauprämie.
      expect(_hinweischip(tester, zeile).text, euro(70 / 12));
      await beendeApp(tester);
    });
  });

  group('Fassungen der Karte „Hinweise“', () {
    testWidgets('ohne jeden Befund: nur „Alle 4 Hinweise in Ordnung“', (tester) async {
      // Im Juni steht der Jahreswechsel noch nicht an.
      await starteApp(tester, uhr: () => DateTime(2026, 6, 10, 8), vorbereiten: _gehaltUndMiete);

      expect(find.text('Alle 4 Hinweise in Ordnung'), findsOneWidget);
      expect(find.text('Zu erledigen'), findsNothing);
      expect(find.text('Lage'), findsNothing);
      expect(hinweisChips(tester), isEmpty);
      await klappeHinweiseAuf(tester);
      expect(hinweisChips(tester), ['keine', 'in Ordnung', 'plangemäß', euro(1800)]);
      expect(find.text('Alle 4 Hinweise in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('nur „Lage“ hat Befunde: keine Überschrift „Zu erledigen“', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2026, 6, 10, 8), vorbereiten: (db) async {
        await legeStandDatenAn(db, kredit: false);
        await _miete(db);
      });

      expect(find.text('Zu erledigen'), findsNothing);
      expect(find.text('Lage'), findsOneWidget);
      // Ohne Einkommen ist der schwächste Fall rot, und das Sparziel braucht mehr Rate.
      expect(hinweisChips(tester), [euro(-1200), '1 Sparziel']);
      expect(find.text('4 weitere in Ordnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein einziger Hinweis ohne Befund: „1 weiterer in Ordnung“', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2026, 6, 10, 8), vorbereiten: (db) async {
        await legeStandDatenAn(db, kredit: false);
        await _miete(db, betrag: 3000);
        // Die Mindestlaufzeit endet am 31.07.2026, gekündigt sein muss bis
        // 30.06.; die letzte Zahlung weicht vom Betrag ab.
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Handy',
              kategorie: 'Kommunikation & Medien',
              betrag: 30,
              intervall: 'monatlich',
              beginn: Value(DateTime.utc(2025, 8, 1)),
              mindestlaufzeitMonate: const Value(12),
              verlaengerungMonate: const Value(12),
              kuendigungsfristMonate: const Value(1),
            ));
        await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: DateTime.utc(2026, 6, 1),
              zahlungsart: 'Vertragszahlung',
              zuordnung: 'Handy',
              betrag: 35,
            ));
      });

      expect(find.text('1 weiterer in Ordnung'), findsOneWidget);
      expect(find.text('Kredite: fehlende Raten'), findsNothing);
      await klappeHinweiseAuf(tester);
      expect(hinweisChips(tester).last, 'plangemäß');
      expect(
        _oben(tester, find.text('Kredite: fehlende Raten')),
        greaterThan(_oben(tester, find.text('1 weiterer in Ordnung'))),
      );
      await beendeApp(tester);
    });

    testWidgets('ab dem 31.12. steht der Stand zum Jahresende als erste Zeile, vor Rot',
        (tester) async {
      await starteApp(tester, uhr: () => DateTime(2026, 12, 31, 8), vorbereiten: ladeMappe);
      const zeile = 'Jahresende: Stand zum 31.12.2026 festhalten';

      expect(hinweisChips(tester).first, 'offen');
      expect(_oben(tester, find.text('Zu erledigen')), lessThan(_oben(tester, find.text(zeile))));
      expect(
        _oben(tester, find.text(zeile)),
        lessThan(_oben(tester, find.text('Verträge: Zahlung überfällig oder abweichend'))),
      );
      await beendeApp(tester);
    });
  });

  group('Hinweis „Einmalige Posten: überfällig“', () {
    Future<void> mitPosten(
      AppDatenbank db, {
      String? offenAb = '2026-11-01',
      DateTime? faellig,
      DateTime? bezahltAm,
      int anzahl = 1,
    }) async {
      await _gehaltUndMiete(db);
      if (offenAb == null) {
        await (db.delete(db.einstellungen)
              ..where((e) => e.schluessel.equals(Einstellung.einmaligOffenAb.schluessel)))
            .go();
      } else {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, offenAb);
      }
      for (var i = 1; i <= anzahl; i++) {
        await _posten(db, 'Nachzahlung $i', faellig ?? DateTime.utc(2026, 12, 1),
            bezahltAm: bezahltAm);
      }
    }

    testWidgets('ein überfälliger Posten meldet sich gelb unter „Zu erledigen“', (tester) async {
      await starteApp(tester, vorbereiten: (db) => mitPosten(db));
      const zeile = 'Einmalige Posten: überfällig';

      expect(find.text(zeile), findsOneWidget);
      final chip = tester.widget<StatusChip>(find.descendant(
        of: find.ancestor(of: find.text(zeile), matching: find.byType(InkWell)),
        matching: find.byType(StatusChip),
      ));
      expect((chip.text, chip.typ), ('1 Posten', StatusTyp.warnung));
      expect(_oben(tester, find.text('Zu erledigen')), lessThan(_oben(tester, find.text(zeile))));
      // Gelb vor Blau: vor der Checkliste zum Jahreswechsel.
      expect(hinweisChips(tester), ['1 Posten', prozent(0)]);

      await _tippe(tester, find.text(zeile));
      expect(find.text('Jahresplan 2026'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('zwei überfällige Posten: „2 Posten“', (tester) async {
      await starteApp(tester, vorbereiten: (db) => mitPosten(db, anzahl: 2));
      expect(hinweisChips(tester).first, '2 Posten');
      await beendeApp(tester);
    });

    for (final (fall, vorbereiten) in <(String, Future<void> Function(AppDatenbank))>[
      ('abgehakt', (db) => mitPosten(db, bezahltAm: DateTime.utc(2026, 12, 2))),
      ('vor „offen ab“ fällig', (db) => mitPosten(db, offenAb: '2026-12-02')),
      ('heute fällig', (db) => mitPosten(db, faellig: DateTime.utc(2026, 12, 3))),
      ('ohne gespeicherten Tag „offen ab“', (db) => mitPosten(db, offenAb: null)),
    ]) {
      testWidgets('$fall: keine Zeile', (tester) async {
        await starteApp(tester, vorbereiten: vorbereiten);
        expect(find.text('Einmalige Posten: überfällig'), findsNothing);
        expect(find.textContaining('konnte nicht berechnet werden'), findsNothing);
        expect(hinweisChips(tester), [prozent(0)]);
        await beendeApp(tester);
      });
    }

    testWidgets('über Nacht: Am Tag nach der Fälligkeit erscheint der Hinweis', (tester) async {
      var jetzt = DateTime(2026, 12, 1, 23, 59, 30);
      await starteApp(tester, uhr: () => jetzt, vorbereiten: (db) => mitPosten(db));
      expect(find.text('Stichtag 01.12.2026 · Planjahr 2026'), findsOneWidget);
      expect(find.text('Einmalige Posten: überfällig'), findsNothing);

      jetzt = DateTime(2026, 12, 2, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();

      expect(find.text('Stichtag 02.12.2026 · Planjahr 2026'), findsOneWidget);
      expect(find.text('Einmalige Posten: überfällig'), findsOneWidget);
      expect(hinweisChips(tester).first, '1 Posten');
      await beendeApp(tester);
    });
  });

  group('„Bestand und Schulden“ mit Prognose und Nettovermögen', () {
    testWidgets('sieben Zeilen, die Prognose wie im Jahresplan', (tester) async {
      await starteApp(tester, uhr: _imFebruar, vorbereiten: _mitKonto());

      expect(_bestandzeilen(tester), [
        'Kontostand 31.12. (Plan)',
        'Kontostand 31.12. (Prognose)',
        'Nettovermögen',
        'Restschuld Kredite',
        'Davon getilgt',
        'Kreditraten pro Monat',
        'Zinsen im Planjahr',
      ]);
      // Plan: 2.000 und 12 × 2.800. Prognose: Januar aus der Summe der Konten
      // (2.000), danach 11 × 2.800.
      expect(_bestand(tester)['Kontostand 31.12. (Plan)'], euro(35600));
      expect(_bestand(tester)['Kontostand 31.12. (Prognose)'], euro(32800));
      expect(_bestand(tester)['Nettovermögen'], euro(5000));

      for (final (zeile, tooltip) in [
        (
          'Kontostand 31.12. (Prognose)',
          'Aus der Summe deiner Konten gerechnet, wie „Kontostand (Prognose)“ im Jahresplan',
        ),
        ('Nettovermögen', 'Vermögen minus Schulden, wie im Modul Vermögen'),
      ]) {
        expect(
          tester
              .widget<Tooltip>(find.ancestor(of: find.text(zeile), matching: find.byType(Tooltip)))
              .message,
          tooltip,
        );
      }
      expect(
        find.ancestor(of: find.text('Restschuld Kredite'), matching: find.byType(Tooltip)),
        findsNothing,
      );

      await _tippe(tester, find.text('Jahresplan'));
      expect(find.text('nach Plan · Prognose ${euro(32800)}'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('im Januar des Planjahres noch keine Prognose', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2027, 1, 15, 8), vorbereiten: _mitKonto());

      expect(find.text('Kontostand 31.12. (Prognose)'), findsNothing);
      expect(_bestandzeilen(tester), hasLength(6));
      await beendeApp(tester);
    });

    for (final (fall, prognose) in [
      ('lädt', const AsyncLoading<List<double>?>()),
      ('hat einen Fehler', AsyncError<List<double>?>(StateError('kaputt'), StackTrace.empty)),
    ]) {
      testWidgets('die Prognose $fall: Die Zeile fehlt, die Startseite steht', (tester) async {
        await starteApp(
          tester,
          uhr: _imFebruar,
          vorbereiten: _mitKonto(),
          ueberschreiben: [kontostandprognoseProvider.overrideWithValue(prognose)],
        );

        expect(find.text('Kontostand 31.12. (Prognose)'), findsNothing);
        expect(_bestandzeilen(tester), hasLength(6));
        expect(find.byType(KpiKarte), findsNWidgets(4));
        expect(find.textContaining('kaputt'), findsNothing);
        await beendeApp(tester);
      });
    }

    testWidgets('negative Werte stehen in der normalen Farbe', (tester) async {
      await starteApp(
        tester,
        uhr: _imFebruar,
        vorbereiten: _mitKonto(stand: 0, gehalt: 0, vermoegen: -500),
      );

      expect(_bestand(tester)['Kontostand 31.12. (Plan)'], euro(-14400));
      expect(_bestand(tester)['Kontostand 31.12. (Prognose)'], euro(-13200));
      expect(_bestand(tester)['Nettovermögen'], euro(-500));
      for (final z in _bestandWidgets(tester)) {
        expect(z.wertFarbe, AppFarben.textPrimaer, reason: z.bezeichnung);
      }
      await beendeApp(tester);
    });
  });

  testWidgets('Cashflow und Bestand sind gleich hoch, bei 5, 6 und 7 Zeilen', (tester) async {
    final hoehen = <int, double>{};
    for (final (zeilen, uhr, vorbereiten) in <(int, DateTime, Future<void> Function(AppDatenbank))>[
      (5, testUhrzeit, _gehaltUndMiete),
      (6, testUhrzeit, ladeMappe),
      (7, _imFebruar(), _mitKonto()),
    ]) {
      await starteApp(tester, uhr: () => uhr, vorbereiten: vorbereiten);
      expect(_bestandzeilen(tester), hasLength(zeilen));
      final (cashflow, bestand) = _reihe2(tester);
      expect(cashflow.top, bestand.top, reason: '$zeilen Zeilen');
      expect(cashflow.bottom, bestand.bottom, reason: '$zeilen Zeilen');
      expect(cashflow.height, bestand.height, reason: '$zeilen Zeilen');
      // Die Säulen: 44 · Zeilen − 40.
      expect(
        find.byWidgetPredicate((w) => w is SizedBox && w.height == 44.0 * zeilen - 40),
        findsNWidgets(12),
        reason: '$zeilen Zeilen',
      );
      hoehen[zeilen] = bestand.height;
      await beendeApp(tester);
    }
    expect(hoehen[6]! - hoehen[5]!, 44);
    expect(hoehen[7]! - hoehen[6]!, 44);
  });

  group('vorläufige Ergebnisse abgeschlossener Jahre', () {
    JahreCompanion jahr(int j, {bool? steuer, bool? nebenkosten}) => JahreCompanion.insert(
          jahr: Value(j),
          einnahmen: 60000,
          ausgaben: 45000,
          gesamtvermoegen: 30000,
          schulden: 0,
          steuerVorlaeufig: Value(steuer),
          nebenkostenVorlaeufig: Value(nebenkosten),
        );

    // Je Zeile Text, Chip und – bei der Steuer – das Jahr, das sie einstellt.
    for (final (fall, jahre, zeilen) in [
      (
        'Steuer',
        [jahr(2026, steuer: true)],
        [('Jahr 2026: Steuer noch vorläufig', 'Bescheid fehlt', 2026)],
      ),
      (
        'Nebenkosten',
        [jahr(2026, nebenkosten: true)],
        [('Jahr 2026: Nebenkosten noch vorläufig', 'Abrechnung fehlt', null)],
      ),
      (
        'beides',
        [jahr(2026, steuer: true, nebenkosten: true)],
        [
          ('Jahr 2026: Steuer noch vorläufig', 'Bescheid fehlt', 2026),
          ('Jahr 2026: Nebenkosten noch vorläufig', 'Abrechnung fehlt', null),
        ],
      ),
      (
        'verschiedene Jahre',
        [jahr(2024, nebenkosten: true), jahr(2025), jahr(2026, steuer: true, nebenkosten: false)],
        [
          ('Jahr 2026: Steuer noch vorläufig', 'Bescheid fehlt', 2026),
          ('Jahr 2024: Nebenkosten noch vorläufig', 'Abrechnung fehlt', null),
        ],
      ),
      (
        'mehrere Steuerjahre führen ins älteste',
        [jahr(2025, steuer: true), jahr(2026, steuer: true)],
        [('Steuer noch vorläufig: 2025, 2026', '2 offen', 2025)],
      ),
    ]) {
      testWidgets('vorläufig: $fall', (tester) async {
        final db = await starteApp(
          tester,
          vorbereiten: (db) async {
            await legeStandDatenAn(db, planjahr: 2027);
            for (final j in jahre) {
              await db.into(db.jahre).insert(j);
            }
          },
          uhr: () => DateTime(2027, 2, 1, 8),
        );
        expect(find.textContaining('noch vorläufig'), findsNWidgets(zeilen.length));
        for (final (text, status, steuerjahr) in zeilen) {
          final chip = _hinweischip(tester, text);
          expect((chip.text, chip.typ), (status, StatusTyp.warnung), reason: text);
          expect(_gruppe(tester, text), 'Zu erledigen', reason: text);
          await _tippe(tester, find.text(text));
          if (steuerjahr == null) {
            expect(find.text('Jahresabschluss 2027'), findsOneWidget);
          } else {
            expect(find.byType(SteuerScreen), findsOneWidget);
            final gewaehlt = await tester.runAsync(() => db.einstellung(Einstellung.steuerjahr));
            expect(gewaehlt, '$steuerjahr');
          }
          await _tippe(tester, find.text('Dashboard'));
        }
        await beendeApp(tester);
      });
    }

    testWidgets('einer von zwei Bescheiden ist da', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
          await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');
          for (final person in ['Person 1', 'Person 2']) {
            await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
                  steuerjahr: 2026,
                  person: person,
                  abgabepflicht: const Value('pflicht'),
                  bescheidVom: Value(person == 'Person 1' ? DateTime.utc(2027, 5, 5) : null),
                  bescheidErgebnis: Value(person == 'Person 1' ? 412 : null),
                ));
          }
          await db.into(db.jahre).insertOnConflictUpdate(jahr(2026, steuer: true));
        },
        uhr: () => DateTime(2027, 6, 1, 8),
      );
      final chip = _hinweischip(tester, 'Jahr 2026: Steuer noch vorläufig');
      expect((chip.text, chip.typ), ('1 von 2 Bescheiden', StatusTyp.warnung));
      await beendeApp(tester);
    });

    testWidgets('ohne vorläufiges Ergebnis keine Zeile', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await legeStandDatenAn(db, planjahr: 2027);
          await db.into(db.jahre).insert(jahr(2026, steuer: false));
        },
      );
      expect(find.textContaining('vorläufig'), findsNothing);
      expect(find.textContaining('Vorläufige'), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Steuer', () {
    /// Zwei Erklärungen für 2026 mit Pflicht zur Abgabe.
    Future<void> zuZweit(AppDatenbank db) async {
      await ladeMappe(db);
      await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
      await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');
      for (final person in ['Person 1', 'Person 2']) {
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: 2026,
              person: person,
              abgabepflicht: const Value('pflicht'),
            ));
      }
    }

    testWidgets('Quelle, Betrag und Farbe der Ergebniszeile', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      final echt = ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)))
          .read(dashboardProvider)
          .requireValue;
      await beendeApp(tester);

      for (final (quelle, ergebnis, text, chip, typ) in [
        (
          Steuerquelle.schaetzung,
          412.0,
          'Steuer 2026: Ergebnis der Schätzung',
          'Erstattung ${euro(412)}',
          StatusTyp.positiv,
        ),
        (
          Steuerquelle.schaetzung,
          -118.37,
          'Steuer 2026: Ergebnis der Schätzung',
          'Nachzahlung ${euro(118.37)}',
          StatusTyp.warnung,
        ),
        (
          Steuerquelle.schaetzung,
          0.0,
          'Steuer 2026: Ergebnis der Schätzung',
          'Erstattung ${euro(0)}',
          StatusTyp.positiv,
        ),
        (
          Steuerquelle.vorlaeufigerLohn,
          -118.37,
          'Steuer 2026: Schätzung mit vorläufigem Lohn',
          'Nachzahlung ${euro(118.37)}',
          StatusTyp.neutral,
        ),
        (
          Steuerquelle.abgabe,
          412.0,
          'Steuer 2026: Schätzung vom Tag der Abgabe',
          'Erstattung ${euro(412)}',
          StatusTyp.positiv,
        ),
        (
          Steuerquelle.abgabe,
          -118.37,
          'Steuer 2026: Schätzung vom Tag der Abgabe',
          'Nachzahlung ${euro(118.37)}',
          StatusTyp.warnung,
        ),
        (
          Steuerquelle.teilweiseBescheid,
          -118.37,
          'Steuer 2026: Ergebnis mit 1 von 2 Bescheiden',
          'Nachzahlung ${euro(118.37)}',
          StatusTyp.warnung,
        ),
        (
          Steuerquelle.teilweiseBescheid,
          293.63,
          'Steuer 2026: Ergebnis mit 1 von 2 Bescheiden',
          'Erstattung ${euro(293.63)}',
          StatusTyp.positiv,
        ),
        (
          Steuerquelle.bescheid,
          -118.37,
          'Steuer 2026: Ergebnis laut Bescheid',
          'Nachzahlung ${euro(118.37)}',
          StatusTyp.neutral,
        ),
        (
          Steuerquelle.keineErklaerung,
          0.0,
          'Steuer 2026',
          'keine Erklärung',
          StatusTyp.neutral,
        ),
      ]) {
        final daten = _mitSteuer(echt, (
          steuerjahr: 2026,
          ergebnis: ergebnis,
          quelle: quelle,
          bescheide: 1,
          erklaerungen: 2,
        ));
        await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
          dashboardProvider.overrideWithValue(AsyncData(daten)),
        ]);
        await klappeHinweiseAuf(tester);
        final gezeigt = _hinweischip(tester, text);
        expect((gezeigt.text, gezeigt.typ), (chip, typ), reason: '$quelle');
        // Ohne Handlungsbedarf steht die Zeile unter „… in Ordnung“.
        expect(_gruppe(tester, text), typ == StatusTyp.warnung ? 'Lage' : null, reason: '$quelle');
        await beendeApp(tester);
      }
    });

    testWidgets('die Ergebniszeile öffnet nur das Modul', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await klappeHinweiseAuf(tester);
      await _tippe(tester, find.text('Steuer 2026: Ergebnis der Schätzung'));
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect(await tester.runAsync(() => db.einstellung(Einstellung.steuerjahr)), '');
      await beendeApp(tester);
    });

    testWidgets('abgelaufene Fristen: zwei Zeilen mit Namen, das Jahr nur bei Abweichung',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: zuZweit,
        uhr: () => DateTime(2027, 8, 3, 8),
      );
      const markus = 'Steuererklärung 2026 von Markus: Frist abgelaufen';
      const petra = 'Steuererklärung 2026 von Petra: Frist abgelaufen';
      for (final text in [markus, petra]) {
        final chip = _hinweischip(tester, text);
        expect((chip.text, chip.typ), ('Frist war 02.08.2027', StatusTyp.kritisch));
        expect(_gruppe(tester, text), 'Zu erledigen');
      }
      expect(_oben(tester, find.text(markus)), lessThan(_oben(tester, find.text(petra))));

      Future<String> gewaehlt() async =>
          (await tester.runAsync(() => db.einstellung(Einstellung.steuerjahr)))!;
      int? gilt() =>
          ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)))
              .read(steuerjahrProvider);
      expect(gilt(), 2027);
      await _tippe(tester, find.text(petra));
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect((await gewaehlt(), gilt()), ('2026', 2026));
      await beendeApp(tester);
    });

    testWidgets('die Zeile unter „Hinweise“ und die Karte „Nächste Termine“ nennen denselben Tag',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
                steuerjahr: 2026,
                person: 'Gemeinsam',
                abgabepflicht: const Value('pflicht'),
              ));
        },
        uhr: () => DateTime(2027, 8, 3, 8),
      );
      final chip = _hinweischip(tester, 'Steuererklärung 2026: Frist abgelaufen');
      expect(chip.text, 'Frist war 02.08.2027');

      final zeile = find.ancestor(
        of: find.descendant(
          of: find.byType(Terminkarte),
          matching: find.text('Steuererklärung 2026 (Pflichtabgabe – von dir festgelegt)'),
        ),
        matching: find.byType(InkWell),
      );
      expect(
        find.descendant(of: zeile, matching: find.text('02.08.2027 · Steuer')),
        findsOneWidget,
      );
      expect(find.descendant(of: zeile, matching: find.text('Überfällig')), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein Klick auf einen Steuertermin der Karte stellt erst sein Steuerjahr ein',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
                steuerjahr: 2026,
                person: 'Gemeinsam',
                bescheidVom: Value(DateTime.utc(2027, 5, 5)),
                bescheidErgebnis: const Value(-450),
              ));
          await db.setzeEinstellung(Einstellung.steuerjahr, '2027');
        },
        uhr: () => DateTime(2027, 5, 10, 8),
      );
      int? gilt() =>
          ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)))
              .read(steuerjahrProvider);
      expect(gilt(), 2027);
      await _tippe(
        tester,
        find.descendant(
          of: find.byType(Terminkarte),
          matching: find.text('Steuerbescheid 2026 prüfen'),
        ),
      );
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect(gilt(), 2026);
      expect(await tester.runAsync(() => db.einstellung(Einstellung.steuerjahr)), '2026');
      await beendeApp(tester);
    });

    testWidgets('gilt das Steuerjahr schon, wird es nicht gespeichert', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) async {
          await zuZweit(db);
          await db.setzeEinstellung(Einstellung.planjahr, '2026');
        },
        uhr: () => DateTime(2027, 8, 3, 8),
      );
      await _tippe(tester, find.text('Steuererklärung 2026 von Markus: Frist abgelaufen'));
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect(await tester.runAsync(() => db.einstellung(Einstellung.steuerjahr)), '');
      await beendeApp(tester);
    });

    testWidgets('mögliche Pflicht als Warnung; ein langer Name passt auch schmal',
        (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      final echt = ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)))
          .read(dashboardProvider)
          .requireValue;
      await beendeApp(tester);
      const lang = 'Petra Alexandra Maximiliane von und zu Musterhausen-Beispielstadt';
      final frist = DateTime.utc(2027, 8, 2);
      await starteApp(tester, vorbereiten: ladeMappe, ueberschreiben: [
        dashboardProvider.overrideWithValue(AsyncData(_mitSteuer(echt, null, fristen: [
          (steuerjahr: 2026, name: null, frist: frist, moeglich: false),
          (steuerjahr: 2026, name: lang, frist: frist, moeglich: true),
        ]))),
      ]);
      expect(find.textContaining('Steuer 2026'), findsNothing);
      expect(
        _hinweischip(tester, 'Steuererklärung 2026: Frist abgelaufen').typ,
        StatusTyp.kritisch,
      );
      final chip = _hinweischip(tester, 'Steuererklärung 2026 von $lang: Abgabepflicht prüfen');
      expect((chip.text, chip.typ), ('Frist war 02.08.2027', StatusTyp.warnung));
      for (final breite in [1424.0, 1200.0, 1100.0, 1000.0]) {
        tester.view.physicalSize = Size(breite, 700);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$breite');
        // Der gekürzte Text steht ganz im Tooltip, der andere braucht keinen.
        expect(
          tooltipMit('Steuererklärung 2026 von $lang: Abgabepflicht prüfen'),
          findsOneWidget,
          reason: '$breite',
        );
        expect(vorgeleseneTooltips(tester), isNot(contains(contains(lang))), reason: '$breite');
      }
      expect(tooltipMit('Steuererklärung 2026: Frist abgelaufen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('lädt die Liste der offenen Erklärungen noch, steht die Startseite da',
        (tester) async {
      await starteApp(
        tester,
        vorbereiten: zuZweit,
        uhr: () => DateTime(2027, 8, 3, 8),
        ueberschreiben: [
          offeneErklaerungenProvider.overrideWithValue(const AsyncLoading()),
        ],
      );
      expect(find.text('Hinweise'), findsOneWidget);
      expect(find.textContaining('Frist abgelaufen'), findsNothing);
      await beendeApp(tester);
    });
  });

  for (final vorlaeufig in [false, true]) {
    testWidgets('alle Karten passen in ein schmales Fenster '
        '(${vorlaeufig ? 'mit' : 'ohne'} Zeile „vorläufig“)', (tester) async {
      await starteApp(
        tester,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 60000,
                ausgaben: 45000,
                gesamtvermoegen: 30000,
                schulden: 0,
                steuerVorlaeufig: Value(vorlaeufig),
              ));
        },
      );
      // Die Checkliste kann grün und damit eingeklappt sein.
      await klappeHinweiseAuf(tester);
      // Ein Überlauf ließe den Test scheitern.
      for (final breite in [1424.0, 1200.0, 1024.0, 1000.0]) {
        tester.view.physicalSize = Size(breite, 921);
        await tester.pumpAndSettle();
        expect(
          find.text('Jahr 2025: Steuer noch vorläufig'),
          vorlaeufig ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('Checkliste erledigt'), findsOneWidget);
        expect(find.text('Nächste Termine'), findsOneWidget);
        final termine = _oben(tester, find.text('Nächste Termine'));
        final hinweise = _oben(tester, find.text('Hinweise'));
        final cashflow = _oben(tester, find.text('Cashflow 2026 – Plan'));
        final bestand = _oben(tester, find.descendant(
          of: dashboardKarte('Bestand und Schulden'),
          matching: find.byType(Kennzahlzeile),
        ).first);
        final ausgaben = _oben(tester, find.text('Monatliche Ausgaben nach Kategorie'));
        if (breite < 1150) {
          // Schmal: Termine, Hinweise, Cashflow, Bestand, Ausgaben untereinander.
          expect(termine, lessThan(hinweise), reason: '$breite');
          expect(hinweise, lessThan(cashflow), reason: '$breite');
          expect(cashflow, lessThan(bestand - 200), reason: '$breite');
          expect(bestand, lessThan(ausgaben), reason: '$breite');
        } else {
          // Breit: Bestand neben dem Cashflow, rechts unten Termine über Hinweisen.
          expect(bestand, lessThan(cashflow + 200), reason: '$breite');
          expect(hinweise, greaterThan(cashflow), reason: '$breite');
          expect(termine, lessThan(hinweise), reason: '$breite');
          expect(
            tester.getTopLeft(find.text('Hinweise')).dx,
            greaterThan(tester.getTopLeft(find.text('Monatliche Ausgaben nach Kategorie')).dx),
            reason: '$breite',
          );
          expect(
            tester.getTopLeft(find.text('Nächste Termine')).dx,
            tester.getTopLeft(find.text('Hinweise')).dx,
            reason: '$breite',
          );
        }
      }
      await beendeApp(tester);
    });
  }

  testWidgets('1100 × 700: Termine und Hinweise direkt unter den Kennzahlen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final kennzahlen = tester.getBottomLeft(find.byType(KpiKarte).first).dy;
    final termine = _oben(tester, find.text('Nächste Termine'));
    final hinweise = _oben(tester, find.text('Hinweise'));
    expect(termine, greaterThan(kennzahlen));
    expect(termine, lessThan(700));
    expect(termine, lessThan(hinweise));
    expect(hinweise, lessThan(_oben(tester, find.text('Cashflow 2026 – Plan'))));
    // Die Karte „Nächste Termine“ nimmt die ganze Breite.
    expect(tester.getSize(dashboardKarte('Nächste Termine')).width,
        tester.getSize(dashboardKarte('Hinweise')).width);
    // Schmal bleiben die Säulen 180 hoch, auch neben sechs Zeilen Bestand.
    expect(
      find.byWidgetPredicate((w) => w is SizedBox && w.height == 180.0),
      findsNWidgets(12),
    );

    await klappeHinweiseAuf(tester);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('mit anderthalbfacher Schrift baut sich die Startseite ohne Ausnahme auf',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await starteApp(tester, vorbereiten: ladeMappe);

    expect(tester.takeException(), isNull);
    await klappeHinweiseAuf(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Nächste Termine'), findsOneWidget);
    expect(find.text('6 weitere in Ordnung'), findsOneWidget);
    await beendeApp(tester);
  });

  for (final breite in [280.0, 340.0, 402.0, 556.0, 788.0]) {
    testWidgets('die Karte „Nächste Termine“ läuft bei doppelter Schrift nicht über '
        '(${breite.toInt()} breit)', (tester) async {
      await _karteAllein(tester, breite: breite, schrift: 2);
      expect(tester.takeException(), isNull);
      // Die Schrift ist wirklich doppelt so groß.
      expect(tester.getSize(find.text('Alle Termine')).height, greaterThanOrEqualTo(36));
      expect(find.text('Nächste Termine'), findsOneWidget);
      expect(find.text('Abrechnung: Nebenkostenabrechnung'), findsOneWidget);
      await beendeApp(tester);
    });
  }

  testWidgets('die Zeile zu den Abbuchungen öffnet den Reiter „Ausgaben“', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    // Die Ausgaben sind in der Mappe in Ordnung und stehen erst aufgeklappt da.
    await klappeHinweiseAuf(tester);

    await _tippe(tester, find.text('Ausgaben: Abbuchung weicht vom Plan ab'));
    expect(find.text('Neue Ausgabe'), findsOneWidget);
    expect(find.text('Warmmiete'), findsOneWidget);

    // Über die Seitenleiste geöffnet, zeigt das Modul wieder die Einnahmen.
    await _tippe(tester, find.text('Budget'));
    await _tippe(tester, find.text('Einnahmen & Ausgaben'));
    expect(find.text('Neue Einnahme'), findsOneWidget);

    // Nach einem weiteren Sprung zu den Ausgaben führt die Zeile zu den
    // Eingängen wieder zu den Einnahmen. Aufgeklappt bleibt die Karte, ohne
    // dass jemand sie wieder aufklappt.
    await _tippe(tester, find.text('Dashboard'));
    expect(_symbol(Icons.expand_less), isTrue);
    await _tippe(tester, find.text('Ausgaben: Abbuchung weicht vom Plan ab'));
    expect(find.text('Neue Ausgabe'), findsOneWidget);
    await _tippe(tester, find.text('Dashboard'));
    expect(_symbol(Icons.expand_less), isTrue);
    await _tippe(tester, find.text('Einnahmen: Eingang weicht vom Plan ab'));
    expect(find.text('Neue Einnahme'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine abweichende Abbuchung zählt, ohne feste Ausgaben fehlt die Zeile',
      (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 1),
            beschreibung: 'Miete Dezember',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 1180,
          ));
    });
    final chip = tester.widget<StatusChip>(find.widgetWithText(StatusChip, '1 Ausgabe'));
    expect(chip.typ, StatusTyp.warnung);
    await beendeApp(tester);

    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.update(db.ausgaben).write(const AusgabenCompanion(art: Value('Variabel')));
    });
    await klappeHinweiseAuf(tester);
    expect(find.text('Einnahmen: Eingang weicht vom Plan ab'), findsOneWidget);
    expect(find.text('Ausgaben: Abbuchung weicht vom Plan ab'), findsNothing);
    // Nach den 14 Befunden folgen die Einnahmen und gleich das Budget.
    expect(hinweisChips(tester).sublist(14, 16), ['keine', 'keine']);
    expect(
      tester.getTopLeft(find.text('Budget Dezember 2026: Kategorien über Budget')).dy,
      greaterThan(tester.getTopLeft(find.text('Einnahmen: Eingang weicht vom Plan ab')).dy),
    );
    await beendeApp(tester);
  });
}
