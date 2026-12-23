// Ein einmaliger Posten auf seinem Weg durch die App: angelegt im Jahresplan,
// überfällig am Tag nach der Fälligkeit, abgehakt in der Terminliste,
// zurückgenommen im Jahresplan, mit der Tastatur abgehakt – und daneben ein
// Posten, der schon vor dem Update fällig war. Nach jedem Schritt wird
// geprüft, dass Liste, Terminliste, Startseite, Plan, Prognose und die
// Erinnerungen bei Windows dasselbe sagen. Uhr und Tag „offen ab“ sind fest
// gesetzt; kein Ergebnis hängt vom Tag ab, an dem der Test läuft.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungswaechter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_hilfen.dart';
import 'test_app.dart';

/// Merkt sich jeden Plan, den die App bei Windows vormerkt.
class _Erinnerungen implements Benachrichtigungsdienst {
  bool _gestartet = false;
  final plaene = <List<Erinnerung>>[];

  @override
  bool get verfuegbar => _gestartet;

  @override
  Future<void> starten({required void Function() onGeoeffnet}) async => _gestartet = true;

  @override
  Future<void> vormerken(List<Erinnerung> plan) async => plaene.add(plan);

  @override
  Future<void> zeigen({required String titel, required String text}) async {}

  /// Ob der zuletzt vorgemerkte Plan an den Termin [termin] erinnert.
  bool erinnertAn(String termin) =>
      plaene.last.any((e) => e.posten.any((p) => p.termin.eintrag.bezeichnung == termin));
}

const _nebenkosten = 'Nebenkostenabrechnung';
const _nebenkostenTermin = 'Abrechnung: Nebenkostenabrechnung';
const _wartung = 'Wartung Heizung';
const _wartungTermin = 'Abrechnung: Wartung Heizung';
const _hinweis = 'Einmalige Posten: überfällig';

/// Ein Betrag mit dem geschützten Leerzeichen vor „€“.
String _e(String betrag) => '$betrag\u00A0€';

/// Gehalt 4.000 € und Miete 1.200 € im Monat, das Konto mit 2.000 € am
/// 01.01.2027, „offen ab“ am 01.02.2027 und eine Wartung im April, die noch
/// lange nicht fällig ist.
Future<void> _haushalt(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
  await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2027-02-01');
  await (db.update(db.konten)..where((k) => k.bestand.equals(true))).write(KontenCompanion(
    name: const Value('Giro'),
    anfangsstand: const Value(2000),
    anfangsstandAm: Value(DateTime.utc(2027, 1, 1)),
  ));
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 4000,
        intervall: 'monatlich',
      ));
  await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Miete',
        kategorie: 'Wohnen',
        art: 'Fix',
        betrag: 1200,
        intervall: 'monatlich',
      ));
  await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
        name: _wartung,
        faelligAm: Value(DateTime.utc(2027, 4, 10)),
        betrag: -90,
      ));
}

void main() {
  testWidgets('ein einmaliger Posten sagt überall dasselbe: offen, überfällig, abgehakt, '
      'zurückgenommen, vergangen', (tester) async {
    // Immer kurz vor Mitternacht: So springt der Stichtag nach dem Stellen der
    // Uhr spätestens nach einer Minute auf den neuen Tag.
    var jetzt = DateTime(2027, 2, 25, 23, 59);
    final windows = _Erinnerungen();
    final db = await starteApp(
      tester,
      uhr: () => jetzt,
      vorbereiten: _haushalt,
      ueberschreiben: [benachrichtigungsdienstProvider.overrideWithValue(windows)],
    );

    Future<void> tippe(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await tester.pumpAndSettle();
    }

    Future<void> oeffne(String modul) =>
        tippe(find.descendant(of: find.byType(Seitenleiste), matching: find.text(modul)));
    Future<void> uhrStellen(DateTime neu) async {
      jetzt = neu;
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
    }

    Future<void> abgleichen() async {
      await tester.pump(Benachrichtigungswaechter.wartezeit);
      await tester.pumpAndSettle();
    }

    Finder feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
    Finder imDialog(String text) =>
        find.descendant(of: find.byType(Dialog), matching: find.text(text));
    Finder zeile(Finder text) => find.ancestor(of: text, matching: find.byType(InkWell)).first;

    /// Text und Farbe des ersten Status-Chips in der Zeile mit [text].
    (String, StatusTyp) chip(Finder text) {
      final c = tester.widget<StatusChip>(
        find.descendant(of: zeile(text), matching: find.byType(StatusChip)).first,
      );
      return (c.text, c.typ);
    }

    Future<(DateTime?, double?)> haken(String name) async {
      final a = (await tester.runAsync(
        () => (db.select(db.abrechnungen)..where((a) => a.name.equals(name))).getSingle(),
      ))!;
      return (a.bezahltAm, a.istBetrag);
    }

    // ---------------------------------------------------------------- Prüfungen

    /// Die Liste „Einmalige Posten“: der Chip des Postens [name].
    Future<void> listenchip(String name, (String, StatusTyp) erwartet) async {
      await oeffne('Jahresplan');
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      expect(chip(find.text(name)), erwartet, reason: 'Liste: $name');
    }

    /// Die Zeile „Einmalige Posten“ der Plantabelle, Monat → Betrag; nur die
    /// Spalten mit einem Betrag, ohne die mit „–“.
    Map<String, String> planzeile() {
      Rect rechteck(Element e) => tester.getRect(find.byElementPredicate((x) => x == e));
      final name = find.text('Einmalige Posten').first;
      final mitte = tester.getCenter(name).dy;
      final rechtsVomNamen = tester.getRect(name).right;
      final spalten = {
        for (final monat in const [
          'Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
          'Jahr', //
        ])
          // Der Kopf der Plantabelle: der nächste über der Zeile.
          monat: (find.text(monat).evaluate().map(rechteck).where((r) => r.center.dy < mitte)
                  .toList()
                ..sort((a, b) => b.top.compareTo(a.top)))
              .first
              .right,
      };
      return {
        for (final e in find.byType(Text).evaluate())
          if ((rechteck(e).center.dy - mitte).abs() <= 2 &&
              rechteck(e).left > rechtsVomNamen &&
              (e.widget as Text).data != '–')
            for (final MapEntry(key: monat, value: rechts) in spalten.entries)
              if ((rechteck(e).right - rechts).abs() < 1) monat: (e.widget as Text).data!,
      };
    }

    /// Plan und Prognose im Jahresplan: Planzeile, Wert der Prognose und der
    /// Satz, den die Erklärung der Prognose über einen überfälligen Posten sagt.
    Future<void> jahresplan({
      required Map<String, String> plan,
      required double prognose,
      required String? ueberfaellig,
    }) async {
      await oeffne('Jahresplan');
      expect(planzeile(), plan, reason: 'Planzeile');
      expect(find.text('nach Plan · Prognose ${euro(prognose)}'), findsOneWidget);
      final erklaerung = tester
          .widget<Tooltip>(find.ancestor(
            of: find.text('Kontostand (Prognose)'),
            matching: find.byType(Tooltip),
          ))
          .message!;
      if (ueberfaellig == null) {
        expect(erklaerung, isNot(contains('überfällig')));
      } else {
        expect(erklaerung, endsWith(ueberfaellig));
      }
    }

    /// Die Terminliste: Chip des Termins [termin], `null`, wenn er fehlt.
    Future<void> terminliste(String termin, (String, StatusTyp)? erwartet) async {
      await oeffne('Termine & Fristen');
      // Unter „Alle“, nicht im Verlauf.
      await tippe(find.widgetWithText(AuswahlChip, 'Alle'));
      expect(tester.widget<AuswahlChip>(find.widgetWithText(AuswahlChip, 'Alle')).ausgewaehlt,
          isTrue);
      final text = find.descendant(of: find.byType(Datentabelle), matching: find.text(termin));
      if (erwartet == null) {
        expect(text, findsNothing, reason: 'Terminliste: $termin');
      } else {
        expect(chip(text), erwartet, reason: 'Terminliste: $termin');
      }
    }

    /// Die Startseite: Chip des Termins [termin] auf der Karte „Nächste
    /// Termine“ (`null`: keine Zeile), der Hinweis zu den überfälligen Posten
    /// mit seinem Chip (`null`: keine Zeile) und die Prognose zum 31.12.
    Future<void> startseite({
      required String termin,
      required (String, StatusTyp)? karte,
      required String? hinweis,
      required double prognose,
    }) async {
      await oeffne('Dashboard');
      final zeileKarte =
          find.descendant(of: dashboardKarte('Nächste Termine'), matching: find.text(termin));
      if (karte == null) {
        expect(zeileKarte, findsNothing, reason: 'Karte: $termin');
      } else {
        expect(chip(zeileKarte), karte, reason: 'Karte: $termin');
      }
      final zeileHinweis = find.text(_hinweis);
      if (hinweis == null) {
        expect(zeileHinweis, findsNothing);
      } else {
        expect(chip(zeileHinweis), (hinweis, StatusTyp.warnung));
        final oben = tester.getTopLeft(zeileHinweis).dy;
        final zuErledigen = find.descendant(
          of: dashboardKarte('Hinweise'),
          matching: find.text('Zu erledigen'),
        );
        expect(tester.getTopLeft(zuErledigen).dy, lessThan(oben));
        final lage = find.descendant(of: dashboardKarte('Hinweise'), matching: find.text('Lage'));
        if (lage.evaluate().isNotEmpty) expect(oben, lessThan(tester.getTopLeft(lage).dy));
      }
      final bestand = {
        for (final z in tester.widgetList<Kennzahlzeile>(find.descendant(
          of: dashboardKarte('Bestand und Schulden'),
          matching: find.byType(Kennzahlzeile),
        )))
          z.bezeichnung: z.wert,
      };
      expect(bestand['Kontostand 31.12. (Prognose)'], euro(prognose));
    }

    // Die Prognose ohne überfälligen Posten ab dem 01.03.2027: Januar und
    // Februar aus der Summe des Kontos (2.000 €), danach zehn Monate mit je
    // 2.800 € und die Wartung im April.
    const ohneUeberfaellige = 2000 + 10 * 2800 - 90.0;

    /// Alles, was nach dem Tag der Fälligkeit gilt, solange der Posten nicht
    /// abgehakt ist.
    Future<void> wieUeberfaellig() async {
      await listenchip(_nebenkosten, ('Überfällig', StatusTyp.kritisch));
      await jahresplan(
        plan: {
          'Feb': betragGanz(-300),
          'Apr': betragGanz(-90),
          'Jahr': betragGanz(-390),
        },
        // Der Plan rechnet ihn im Februar; die Summe des Kontos Ende Februar
        // kennt ihn nicht – also zieht die Prognose ihn im März ab.
        prognose: ohneUeberfaellige - 300,
        ueberfaellig:
            ' Im März zählt außerdem ein überfälliger einmaliger Posten mit (${_e('-300,00')}).',
      );
      await terminliste(_nebenkostenTermin, ('Überfällig', StatusTyp.kritisch));
      await startseite(
        termin: _nebenkostenTermin,
        karte: ('Überfällig', StatusTyp.kritisch),
        hinweis: '1 Posten',
        prognose: ohneUeberfaellige - 300,
      );
    }

    // ------------------------------------------------- (1) Anlegen im Jahresplan
    await oeffne('Jahresplan');
    await tippe(find.text('Neuer einmaliger Posten'));
    await tester.enterText(feld('Bezeichnung'), _nebenkosten);
    await tester.enterText(feld('Geplanter Betrag'), '300');
    await tester.enterText(feld('Fällig am'), '28.02.2027');
    await tippe(imDialog('Speichern'));
    expect(find.byType(Dialog), findsNothing);

    await listenchip(_nebenkosten, ('Offen', StatusTyp.info));
    await jahresplan(
      plan: {'Feb': betragGanz(-300), 'Apr': betragGanz(-90), 'Jahr': betragGanz(-390)},
      // Januar aus der Summe des Kontos, danach elf Monate nach Plan.
      prognose: 2000 + 11 * 2800 - 300 - 90.0,
      ueberfaellig: null,
    );
    await terminliste(_nebenkostenTermin, ('Dringend', StatusTyp.warnung));
    await startseite(
      termin: _nebenkostenTermin,
      karte: ('in 3 Tagen', StatusTyp.warnung),
      hinweis: null,
      prognose: 2000 + 11 * 2800 - 300 - 90.0,
    );
    await abgleichen();
    expect(windows.erinnertAn(_nebenkostenTermin), isTrue);
    expect(windows.erinnertAn(_wartungTermin), isTrue);

    // ------------------------------------ (2) Am Tag nach der Fälligkeit
    await uhrStellen(DateTime(2027, 3, 1, 23, 59));
    expect(find.textContaining('Stichtag 01.03.2027'), findsOneWidget);
    await wieUeberfaellig();
    // Woran Windows erinnert hätte, ist vorbei; das Überfällige zeigt die
    // Startseite.
    await abgleichen();
    expect(windows.erinnertAn(_nebenkostenTermin), isFalse);

    // ----------- (3) In der Terminliste abgehakt, anderer Betrag, im März bezahlt
    await oeffne('Termine & Fristen');
    await tippe(find.descendant(
      of: zeile(find.text(_nebenkostenTermin)),
      matching: find.byTooltip('Abhaken'),
    ));
    expect(imDialog('Einmaligen Posten abhaken'), findsOneWidget);
    expect(tester.widget<TextFormField>(feld('Bezahlt am')).controller!.text, '01.03.2027');
    await tester.enterText(feld('Tatsächlicher Betrag'), '320');
    await tippe(imDialog('Abhaken'));
    expect(find.text('„$_nebenkostenTermin“ ist erledigt.'), findsOneWidget);
    expect(await haken(_nebenkosten), (DateTime.utc(2027, 3, 1), -320.0));

    await terminliste(_nebenkostenTermin, null);
    // Der Verlauf zeigt ihn mit dem Tag der Zahlung und dem anderen Betrag.
    await tippe(find.widgetWithText(AuswahlChip, 'Erledigt'));
    final verlauf = zeile(find.text(_nebenkostenTermin));
    for (final text in [
      '01.03.2027',
      '28.02.2027',
      'Abrechnungen',
      'Tatsächlich ${_e('-320,00')} statt ${_e('-300,00')}',
    ]) {
      expect(find.descendant(of: verlauf, matching: find.text(text)), findsOneWidget,
          reason: text);
    }
    await listenchip(_nebenkosten, ('Bezahlt', StatusTyp.positiv));
    final listenzeile = zeile(find.text(_nebenkosten));
    expect(find.descendant(of: listenzeile, matching: find.text(_e('-320,00'))), findsOneWidget);
    expect(find.descendant(of: listenzeile, matching: find.text(_e('-20,00'))), findsOneWidget);
    await jahresplan(
      // Jetzt im Monat der Zahlung mit dem tatsächlichen Betrag.
      plan: {'Mrz': betragGanz(-320), 'Apr': betragGanz(-90), 'Jahr': betragGanz(-410)},
      prognose: ohneUeberfaellige - 320,
      ueberfaellig: null,
    );
    await startseite(
      termin: _nebenkostenTermin,
      karte: null,
      hinweis: null,
      prognose: ohneUeberfaellige - 320,
    );
    await abgleichen();
    expect(windows.erinnertAn(_nebenkostenTermin), isFalse);

    // ------------------------------- (4) Im Jahresplan zurückgenommen, mit Rückfrage
    await oeffne('Jahresplan');
    await tippe(find.descendant(
      of: zeile(find.text(_nebenkosten)),
      matching: find.byTooltip('Zurücknehmen'),
    ));
    expect(find.text('Haken zurücknehmen?'), findsOneWidget);
    expect(
      find.text('„$_nebenkosten“ ist danach nicht mehr abgehakt. Datum und tatsächlicher '
          'Betrag gehen verloren.'),
      findsOneWidget,
    );
    await tippe(find.widgetWithText(FilledButton, 'Zurücknehmen'));
    expect(find.text('„$_nebenkosten“ ist nicht mehr abgehakt.'), findsOneWidget);
    expect(await haken(_nebenkosten), (null, null));
    await wieUeberfaellig();
    // Auch der Verlauf kennt ihn nicht mehr.
    await oeffne('Termine & Fristen');
    await tippe(find.widgetWithText(AuswahlChip, 'Erledigt'));
    expect(
        tester.widget<AuswahlChip>(find.widgetWithText(AuswahlChip, 'Erledigt')).ausgewaehlt,
        isTrue);
    expect(
      find.descendant(of: find.byType(Datentabelle), matching: find.text(_nebenkostenTermin)),
      findsNothing,
    );

    // ------------------------------------------ (5) Mit der Tastatur abgehakt
    await abgleichen();
    expect(windows.erinnertAn(_wartungTermin), isTrue);
    // In 40 Tagen fällig: vorher steht der Termin in der Liste.
    await terminliste(_wartungTermin, ('Bald', StatusTyp.info));
    await oeffne('Jahresplan');
    final wartungszeile = tester.element(zeile(find.text(_wartung)));
    bool imHaekchen() {
      final kontext = FocusManager.instance.primaryFocus?.context;
      if (kontext?.findAncestorWidgetOfExactType<IconButton>()?.tooltip != 'Abhaken') {
        return false;
      }
      var drin = false;
      kontext!.visitAncestorElements((e) => !(drin = identical(e, wartungszeile)));
      return drin;
    }

    for (var i = 0; i < 400 && !imHaekchen(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(imHaekchen(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(imDialog('Einmaligen Posten abhaken'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(await haken(_wartung), (DateTime.utc(2027, 3, 1), null));
    expect(chip(find.text(_wartung)), ('Bezahlt', StatusTyp.positiv));
    // Die vorgemerkten Erinnerungen an die Wartung entfallen.
    await abgleichen();
    expect(windows.erinnertAn(_wartungTermin), isFalse);
    await terminliste(_wartungTermin, null);

    // ------------------- (6) Ein Posten, der schon vor dem Update fällig war
    await oeffne('Jahresplan');
    await tippe(find.text('Neuer einmaliger Posten'));
    await tester.enterText(feld('Bezeichnung'), 'Schornsteinfeger');
    await tester.enterText(feld('Geplanter Betrag'), '50');
    await tester.enterText(feld('Fällig am'), '20.01.2027');
    await tippe(imDialog('Speichern'));
    await listenchip('Schornsteinfeger', ('Vergangen', StatusTyp.neutral));
    await jahresplan(
      // Die Wartung zählt jetzt im März, bezahlt wie geplant.
      plan: {
        'Jan': betragGanz(-50),
        'Feb': betragGanz(-300),
        'Mrz': betragGanz(-90),
        'Jahr': betragGanz(-440),
      },
      // Kein Abzug: Er gilt ohne Haken als erledigt.
      prognose: ohneUeberfaellige - 300,
      ueberfaellig:
          ' Im März zählt außerdem ein überfälliger einmaliger Posten mit (${_e('-300,00')}).',
    );
    await terminliste('Abrechnung: Schornsteinfeger', null);
    await startseite(
      termin: 'Abrechnung: Schornsteinfeger',
      karte: null,
      hinweis: '1 Posten',
      prognose: ohneUeberfaellige - 300,
    );

    // ------------- Über Nacht im offenen Dialog: Vorbelegung bleibt, geprüft
    // wird gegen den neuen Tag.
    await oeffne('Termine & Fristen');
    await tippe(find.descendant(
      of: zeile(find.text(_nebenkostenTermin)),
      matching: find.byTooltip('Abhaken'),
    ));
    expect(tester.widget<TextFormField>(feld('Bezahlt am')).controller!.text, '01.03.2027');
    await uhrStellen(DateTime(2027, 3, 2, 0, 0, 30));
    expect(tester.widget<TextFormField>(feld('Bezahlt am')).controller!.text, '01.03.2027');
    await tester.enterText(feld('Bezahlt am'), '03.03.2027');
    await tippe(imDialog('Abhaken'));
    expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
    // Am Abend zuvor läge auch der 02.03. noch in der Zukunft.
    await tester.enterText(feld('Bezahlt am'), '02.03.2027');
    await tippe(imDialog('Abhaken'));
    expect(find.byType(Dialog), findsNothing);
    expect(await haken(_nebenkosten), (DateTime.utc(2027, 3, 2), null));
    await terminliste(_nebenkostenTermin, null);
    await listenchip(_nebenkosten, ('Bezahlt', StatusTyp.positiv));
    await startseite(
      termin: _nebenkostenTermin,
      karte: null,
      hinweis: null,
      prognose: ohneUeberfaellige - 300,
    );
    await beendeApp(tester);
  });
}
