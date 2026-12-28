import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresblatt_dialog.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'bescheid_daten.dart';
import 'test_app.dart';

/// Das Jahr 2026 aus dem Entwurf: abgeschlossen am 14.02.2027, Quelle Ist mit
/// zwölf Monaten, Stand zum 31.12. genutzt, Steuer vorläufig, Nebenkosten fehlt
/// noch.
JahreCompanion _abgeschlossen({
  int jahr = 2026,
  String? quelle = 'ist',
  int? istMonate = 12,
  int? istMaske = 4095,
  bool? werteVonHand,
  DateTime? standZum,
  double? liquide = 18900,
  double? steuerErgebnis = 820,
  bool? steuerVorlaeufig = true,
}) =>
    JahreCompanion(
      jahr: Value(jahr),
      einnahmen: const Value(61200),
      ausgaben: const Value(49500),
      gesamtvermoegen: const Value(84500),
      schulden: const Value(11320.15),
      steuerErgebnis: Value(steuerErgebnis),
      nebenkostenErgebnis: const Value(null),
      zinskosten: const Value(1240),
      notiz: const Value('Neues Auto im Mai, Urlaub teurer als geplant.'),
      planEinnahmen: const Value(60000),
      planAusgaben: const Value(48000),
      planAbrechnungen: const Value(-300),
      istEinnahmen: const Value(61200),
      istAusgaben: const Value(49500),
      istMonate: Value(istMonate),
      quelle: Value(quelle),
      istMaske: Value(istMaske),
      werteVonHand: Value(werteVonHand),
      tilgung: const Value(4820.5),
      versicherungsbeitraege: const Value(2140),
      liquide: Value(liquide),
      sparzieleAngespart: const Value(6550),
      anfangssaldo: const Value(2000),
      kontostandPlan: const Value(13700),
      kontostandIst: const Value(13250),
      standZum: Value(standZum ?? DateTime.utc(jahr, 12, 31)),
      abgeschlossenAm: Value(DateTime.utc(jahr + 1, 2, 14)),
      steuerSchaetzung: Value(steuerErgebnis),
      steuerVorlaeufig: Value(steuerVorlaeufig),
      nebenkostenSchaetzung: const Value(null),
      nebenkostenVorlaeufig: const Value(true),
    );

/// Eine nachgetragene Zeile: nur die Summen.
JahreCompanion _nachgetragen({double? kontostandIst}) => JahreCompanion(
      jahr: const Value(2025),
      einnahmen: const Value(59100),
      ausgaben: const Value(48700),
      gesamtvermoegen: const Value(77900),
      schulden: const Value(13600),
      steuerErgebnis: const Value(1020),
      nebenkostenErgebnis: const Value(140),
      zinskosten: const Value(1330),
      kontostandIst: Value(kontostandIst),
    );

/// Stand zum 31.12.2026 wie beim Abschluss – oder mit anderen Werten.
VermoegensstaendeCompanion _stand({
  double vermoegen = 84500,
  double schulden = 11320.15,
  double? liquide = 18900,
  DateTime? automatischAm,
}) =>
    VermoegensstaendeCompanion(
      monat: Value(DateTime.utc(2026, 12, 31)),
      vermoegen: Value(vermoegen),
      schulden: Value(schulden),
      liquide: Value(liquide),
      automatischAm: Value(automatischAm),
    );

/// Trägt das Ergebnis ein wie das echte Repository und kehrt erst zurück, wenn
/// [frei] erfüllt ist.
class _LangsamesRepository extends JahresabschlussRepository {
  _LangsamesRepository(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> nebenkostenErgebnisEintragen({required int jahr, double? betrag}) async {
    await super.nebenkostenErgebnisEintragen(jahr: jahr, betrag: betrag);
    await frei.future;
  }
}

/// Mit [frei] endet das Eintragen des Nebenkostenergebnisses erst, wenn es
/// erfüllt ist.
///
/// [zuruecknehmbar] ersetzt immer den Anbieter des Jahres, das sich zurücknehmen
/// lässt – `null` heißt: keines. So hängt kein Fall davon ab, was der Anbieter
/// in der App gerade rechnet.
Future<AppDatenbank> _starte(
  WidgetTester tester, {
  List<JahreCompanion> jahre = const [],
  VermoegensstaendeCompanion? stand,
  int? zuruecknehmbar,
  DateTime Function()? uhr,
  Future<void> Function(AppDatenbank db)? dazu,
  Completer<void>? frei,
}) =>
    starteApp(
      tester,
      uhr: uhr,
      vorbereiten: (db) async {
        await dazu?.call(db);
        for (final j in jahre) {
          await db.into(db.jahre).insert(j);
        }
        if (stand != null) await db.into(db.vermoegensstaende).insert(stand);
      },
      ueberschreiben: [
        zuruecknehmbaresJahrProvider.overrideWith((ref) => zuruecknehmbar),
        if (frei != null)
          jahresabschlussRepositoryProvider
              .overrideWith((ref) => _LangsamesRepository(ref.watch(datenbankProvider), frei)),
      ],
    );

/// Eine Zeile für Blätter ohne Datenbank.
final _zeileOhneDatenbank = JahrZeile(
  jahr: 2026,
  einnahmen: 61200,
  ausgaben: 49500,
  gesamtvermoegen: 84500,
  schulden: 11320.15,
  steuerErgebnis: 820,
  nebenkostenErgebnis: null,
  zinskosten: 1240,
  notiz: '',
  planEinnahmen: 1234567.89,
  planAusgaben: 48000,
  planAbrechnungen: -300,
  abgeschlossenAm: DateTime.utc(2027, 2, 14),
  steuerVorlaeufig: true,
);

/// Öffnet das Blatt direkt über der App, wie es später der Bildschirm tut.
Future<Future<Jahresblattaktion?>> _oeffnen(WidgetTester tester, [int jahr = 2026]) async {
  final aktion = zeigeJahresblatt(tester.element(find.byType(AppShell)), jahr);
  await tester.pumpAndSettle();
  return aktion;
}

Future<void> _tippe(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// Der Wert rechts neben [bezeichnung] in einer Zeile des Blatts.
Finder _wert(String bezeichnung, String wert) => find.descendant(
      of: find.ancestor(of: find.text(bezeichnung), matching: find.byType(Row)).first,
      matching: find.text(wert),
    );

/// [finder] nur im Jahresblatt, nicht im Bildschirm dahinter.
Finder _imBlatt(Finder finder) =>
    find.descendant(of: find.byType(JahresblattDialog), matching: finder);

Future<JahrZeile> _zeile(WidgetTester tester, AppDatenbank db, int jahr) async =>
    (await tester.runAsync(
      () => (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingle(),
    ))!;

void main() {
  testWidgets('ein abgeschlossenes Jahr zeigt alle Abschnitte im Wortlaut des Entwurfs',
      (tester) async {
    await _starte(tester, jahre: [_abgeschlossen()], stand: _stand(), zuruecknehmbar: 2026);
    await _oeffnen(tester);

    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    expect(
      find.text('Abgeschlossen am 14.02.2027 · Quelle: Ist – alle zwölf Monate mit Ist-Daten'),
      findsOneWidget,
    );
    expect(find.byType(Hinweisband), findsNothing);
    // Keine Monatsleiste im Jahresblatt.
    expect(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == 'Monatsleiste'),
      findsNothing,
    );

    // Der Abschnitt heißt „Kontostand“: Mit geführten Konten ist er nicht mehr
    // der Stand eines Girokontos. Ohne die Quelle der Konten steht kein Zusatz.
    expect(find.text('Kontostand Girokonto'), findsNothing);
    expect(find.text('Summe der geführten Konten'), findsNothing);
    for (final titel in [
      'Plan und Ist',
      'Werte in der Mehrjahresübersicht',
      'Kontostand',
      'Vermögen zum 31.12.2026',
      'Kredite und Versicherungen',
      'Steuer und Nebenkosten',
      'Notiz',
      'Abschluss',
    ]) {
      expect(find.text(titel), findsOneWidget, reason: titel);
    }

    // Plan und Ist
    for (final kopf in ['Position', 'Plan', 'Ist', 'Abweichung']) {
      expect(find.text(kopf), findsWidgets, reason: kopf);
    }
    expect(_wert('Einmalige Posten', euro(-300)), findsOneWidget);
    expect(find.text('+${euro(1200)}'), findsOneWidget);
    expect(find.text('+${euro(1500)}'), findsOneWidget);
    expect(find.text(euro(60000)), findsOneWidget);
    expect(find.text(euro(48000)), findsOneWidget);
    expect(find.text(euro(11700)), findsNWidgets(3));
    expect(find.text(euro(0)), findsOneWidget);
    expect(find.text('Abweichung erst bei zwölf Monaten mit Ist-Daten'), findsNothing);

    // Werte, Kontostand, Vermögen, Kredite
    expect(_wert('Sparquote', prozent(11700 / 61200, nachkommastellen: 1)), findsOneWidget);
    expect(_wert('Anfangssaldo 01.01.2026', euro(2000)), findsOneWidget);
    expect(_wert('Kontostand 31.12.2026 laut Plan', euro(13700)), findsOneWidget);
    expect(_wert('Kontostand 31.12.2026 laut Auszug', euro(13250)), findsOneWidget);
    expect(find.text(euro(-450)), findsOneWidget);
    expect(_wert('Gesamtvermögen', euro(84500)), findsOneWidget);
    expect(_wert('davon liquide', euro(18900)), findsOneWidget);
    expect(_wert('Schulden (Restschuld Kredite)', euro(11320.15)), findsOneWidget);
    expect(_wert('Nettovermögen', euro(73179.85)), findsOneWidget);
    expect(_wert('Auf Sparziele angespart', euro(6550)), findsOneWidget);
    expect(_wert('Zinskosten Kredite (laut Plan)', euro(1240)), findsOneWidget);
    expect(_wert('Tilgung Kredite (laut Plan)', euro(4820.5)), findsOneWidget);
    expect(
      _wert('Versicherungsbeiträge im Jahr (Stand 14.02.2027)', euro(2140)),
      findsOneWidget,
    );
    expect(find.textContaining('nach dem Abschluss geändert'), findsNothing);
    expect(find.textContaining('noch nicht geprüft'), findsNothing);

    // Steuer und Nebenkosten
    expect(_wert('Steuer: Erstattung (+) / Nachzahlung (–)', '+${euro(820)}'), findsOneWidget);
    expect(_wert('Steuer: Erstattung (+) / Nachzahlung (–)', 'vorläufig'), findsOneWidget);
    expect(_wert('Nebenkosten: Guthaben (+) / Nachzahlung (–)', 'offen'), findsOneWidget);
    expect(_wert('Nebenkosten: Guthaben (+) / Nachzahlung (–)', 'fehlt noch'), findsOneWidget);
    expect(find.textContaining('Schätzung'), findsNothing);
    expect(find.text('Steuer: Bescheid eintragen …'), findsOneWidget);
    expect(find.text('Nebenkosten: Ergebnis laut Abrechnung eintragen …'), findsOneWidget);

    expect(find.text('Neues Auto im Mai, Urlaub teurer als geplant.'), findsOneWidget);
    expect(find.text('Aus dem Ist neu berechnen'), findsOneWidget);
    expect(
      find.text('Einnahmen und Ausgaben aus Haushaltsbuch und Zahlungen von 2026 neu '
          'zusammenzählen'),
      findsOneWidget,
    );
    expect(find.text('Abschluss zurücknehmen'), findsOneWidget);
    expect(
      find.text('Planjahr und Anfangssaldo wie vor dem Abschluss – die Archivkopie bleibt'),
      findsOneWidget,
    );
    expect(find.text('Bearbeiten …'), findsOneWidget);
    expect(find.text('Schließen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine nachgetragene Zeile zeigt nur die Summen', (tester) async {
    await _starte(tester, jahre: [_nachgetragen()]);
    await _oeffnen(tester, 2025);

    expect(find.text('Jahresblatt 2025'), findsOneWidget);
    expect(
      find.text('Für 2025 sind nur die Summen der Mehrjahresübersicht festgehalten – das Jahr '
          'wurde nachgetragen oder mit einer früheren Version abgeschlossen.'),
      findsOneWidget,
    );
    expect(find.textContaining('Abgeschlossen am'), findsNothing);
    expect(find.text('Plan und Ist'), findsNothing);
    // Ohne Kontostand gibt es den Abschnitt nicht – er heißt jetzt „Kontostand“.
    expect(_imBlatt(find.text('Kontostand')), findsNothing);
    expect(find.text('Vermögen'), findsOneWidget);
    expect(find.text('davon liquide'), findsNothing);
    expect(find.text('Auf Sparziele angespart'), findsNothing);
    expect(find.text('Tilgung Kredite (laut Plan)'), findsNothing);
    expect(find.textContaining('Versicherungsbeiträge'), findsNothing);
    expect(_wert('Sparquote', prozent(10400 / 59100, nachkommastellen: 1)), findsOneWidget);
    expect(_wert('Nettovermögen', euro(64300)), findsOneWidget);
    expect(_wert('Steuer: Erstattung (+) / Nachzahlung (–)', '+${euro(1020)}'), findsOneWidget);
    expect(_wert('Nebenkosten: Guthaben (+) / Nachzahlung (–)', '+${euro(140)}'), findsOneWidget);
    expect(find.byType(StatusChip), findsNothing);
    expect(find.textContaining('Ergebnis laut'), findsNothing);
    expect(find.text('Notiz'), findsNothing);
    expect(find.text('Aus dem Ist neu berechnen'), findsOneWidget);
    expect(find.text('Abschluss zurücknehmen'), findsNothing);
    expect(find.text('Bearbeiten …'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine nachgetragene Zeile mit Kontostand laut Auszug zeigt den Kontostand',
      (tester) async {
    await _starte(tester, jahre: [_nachgetragen(kontostandIst: 3100)]);
    await _oeffnen(tester, 2025);

    // Der Abschnitt heißt jetzt „Kontostand“; die Zeile hat keine Quelle.
    expect(_imBlatt(find.text('Kontostand')), findsOneWidget);
    expect(find.text('Summe der geführten Konten'), findsNothing);
    expect(_wert('Kontostand 31.12.2025 laut Auszug', euro(3100)), findsOneWidget);
    expect(_wert('Anfangssaldo 01.01.2025', 'nicht festgehalten'), findsOneWidget);
    expect(_wert('Kontostand 31.12.2025 laut Plan', 'nicht festgehalten'), findsOneWidget);
    expect(find.text('Abweichung'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('stammt der Kontostand aus den Konten, steht „Summe der geführten Konten“ darunter',
      (tester) async {
    await _starte(tester, jahre: [
      _abgeschlossen().copyWith(kontostandQuelle: const Value('konten')),
      _abgeschlossen(jahr: 2025).copyWith(kontostandQuelle: const Value('vermoegen')),
    ]);
    await _oeffnen(tester);

    final titel = _imBlatt(find.text('Kontostand'));
    final zusatz = _imBlatt(find.text('Summe der geführten Konten'));
    expect(titel, findsOneWidget);
    expect(zusatz, findsOneWidget);
    // Klein und in der dritten Textfarbe, mit 2 Abstand direkt unter dem Titel
    // und vor der ersten Zeile des Abschnitts.
    final stil = tester.widget<Text>(zusatz).style!;
    final theme = Theme.of(tester.element(zusatz)).textTheme;
    expect((stil.color, stil.fontSize), (AppFarben.textTertiaer, theme.bodySmall!.fontSize));
    expect(tester.getTopLeft(zusatz).dy - tester.getBottomLeft(titel).dy, 2);
    expect(tester.getTopLeft(zusatz).dx, tester.getTopLeft(titel).dx);
    expect(
      tester.getBottomLeft(zusatz).dy,
      lessThan(tester.getTopLeft(find.text('Anfangssaldo 01.01.2026')).dy),
    );
    expect(_wert('Kontostand 31.12.2026 laut Auszug', euro(13250)), findsOneWidget);
    await _tippe(tester, 'Schließen');

    // Eine andere Quelle ist nicht die Summe der Konten.
    await _oeffnen(tester, 2025);
    expect(_imBlatt(find.text('Kontostand')), findsOneWidget);
    expect(find.text('Summe der geführten Konten'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Quelle der Konten, aber kein Kontostand laut Auszug: kein Zusatz', (tester) async {
    await _starte(tester, jahre: [
      _abgeschlossen().copyWith(
        kontostandQuelle: const Value('konten'),
        kontostandIst: const Value(null),
      ),
    ]);
    await _oeffnen(tester);

    expect(_imBlatt(find.text('Kontostand')), findsOneWidget);
    expect(find.text('Summe der geführten Konten'), findsNothing);
    expect(_wert('Kontostand 31.12.2026 laut Auszug', 'nicht festgehalten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Vermögen nach und vor dem Jahresende: Titel und Satz', (tester) async {
    await _starte(tester, jahre: [
      _abgeschlossen(standZum: DateTime.utc(2027, 2, 14)),
      _abgeschlossen(jahr: 2025, standZum: DateTime.utc(2025, 12, 20), liquide: null),
    ]);
    await _oeffnen(tester);

    expect(find.text('Vermögen am 14.02.2027'), findsOneWidget);
    expect(
      find.text('Beim Abschluss war kein Stand zum 31.12.2026 festgehalten – Vermögen, liquide '
          'Mittel und Sparziele sind vom 14.02.2027, die Schulden zum 31.12.2026 gerechnet.'),
      findsOneWidget,
    );
    await _tippe(tester, 'Schließen');

    await _oeffnen(tester, 2025);
    expect(find.text('Vermögen am 20.12.2025'), findsOneWidget);
    expect(
      find.text('Das Jahr wurde vor seinem Ende abgeschlossen – alle Werte sind vom '
          '20.12.2025.'),
      findsOneWidget,
    );
    // Abgeschlossen, aber ohne liquide Mittel festgehalten.
    expect(_wert('davon liquide', 'nicht festgehalten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein automatischer Stand zum 31.12. ist noch nicht geprüft', (tester) async {
    await _starte(
      tester,
      jahre: [_abgeschlossen()],
      stand: _stand(automatischAm: DateTime.utc(2027, 1, 2)),
    );
    await _oeffnen(tester);

    expect(
      find.text('Den Stand zum 31.12.2026 hat die App am 02.01.2027 selbst festgehalten – er '
          'ist noch nicht geprüft.'),
      findsOneWidget,
    );
    expect(find.textContaining('nach dem Abschluss geändert'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein später geänderter Stand verweist auf „Bearbeiten …“ – nur bei Vermögen oder '
      'Schulden', (tester) async {
    const satz = 'Der Stand zum 31.12.2026 wurde nach dem Abschluss geändert – Gesamtvermögen '
        'und Schulden passt du mit „Bearbeiten …“ an.';
    final db = await _starte(tester, jahre: [_abgeschlossen()], stand: _stand(liquide: 1));
    await _oeffnen(tester);
    expect(find.text(satz), findsNothing);

    await tester.runAsync(() => db.into(db.vermoegensstaende).insertOnConflictUpdate(
          _stand(schulden: 11320.16),
        ));
    await tester.pumpAndSettle();
    expect(find.text(satz), findsOneWidget);

    await tester.runAsync(() => db.into(db.vermoegensstaende).insertOnConflictUpdate(
          _stand(vermoegen: 84500.004),
        ));
    await tester.pumpAndSettle();
    expect(find.text(satz), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('die Quelle in allen Varianten und „von Hand geändert“', (tester) async {
    await _starte(tester, jahre: [
      _abgeschlossen(jahr: 2021, quelle: 'plan', istMonate: 1, istMaske: 0),
      _abgeschlossen(jahr: 2022, istMonate: 9),
      _abgeschlossen(jahr: 2023, quelle: 'plan', istMonate: 7, istMaske: 0),
      _abgeschlossen(jahr: 2024, quelle: 'ist_plus_plan', istMaske: 511, werteVonHand: true),
      _abgeschlossen(jahr: 2025, quelle: 'gemischt'),
    ]);
    for (final (jahr, unterzeile) in [
      (2021, 'Abgeschlossen am 14.02.2022 · Quelle: Plan – 1 von 12 Monaten hatte Ist-Daten'),
      (
        2022,
        'Abgeschlossen am 14.02.2023 · Quelle: Ist – 9 von 12 Monaten mit Ist-Daten, die '
            'übrigen zählen mit 0 €',
      ),
      (2023, 'Abgeschlossen am 14.02.2024 · Quelle: Plan – 7 von 12 Monaten hatten Ist-Daten'),
      (
        2024,
        'Abgeschlossen am 14.02.2025 · Quelle: Ist + Plan – 9 Monate aus dem Ist, 3 aus dem '
            'Plan · Einnahmen oder Ausgaben von Hand geändert',
      ),
      (2025, 'Abgeschlossen am 14.02.2026'),
    ]) {
      await _oeffnen(tester, jahr);
      expect(find.text(unterzeile), findsOneWidget, reason: '$jahr');
      if (jahr == 2022) {
        // Weniger als zwölf Ist-Monate: keine Abweichung.
        expect(find.text('Abweichung erst bei zwölf Monaten mit Ist-Daten'), findsOneWidget);
        expect(find.text('+${euro(1200)}'), findsNothing);
      }
      await _tippe(tester, 'Schließen');
    }
    await beendeApp(tester);
  });

  const steuerzeile = 'Steuer: Erstattung (+) / Nachzahlung (–)';
  DateTime juni2027() => DateTime(2027, 6, 1, 8);
  Finder knopf(String text) => find.widgetWithText(TextButton, text);

  testWidgets('Bescheid eintragen: der Chip verschwindet, die Abweichung erscheint',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [_abgeschlossen()],
      uhr: juni2027,
      dazu: eineErklaerung,
    );
    await _tippe(tester, 'Jahresabschluss');
    await _tippe(tester, 'Mehrjahresübersicht');
    expect(find.widgetWithText(StatusChip, 'vorläufig'), findsOneWidget);
    await _oeffnen(tester);

    await _tippe(tester, 'Steuer: Bescheid eintragen …');
    expect(find.text('Steuerbescheid 2026 eintragen'), findsOneWidget);
    await bescheidAusfuellen(tester, vom: '05.05.2027', betrag: '1.045,30');

    expect(find.text('Steuerbescheid 2026 eintragen'), findsNothing);
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    final zeile = await _zeile(tester, db, 2026);
    expect((zeile.steuerErgebnis, zeile.steuerVorlaeufig, zeile.steuerSchaetzung),
        (1045.3, false, 820));
    expect(_wert(steuerzeile, '+${euro(1045.3)}'), findsOneWidget);
    expect(_imBlatt(find.text('vorläufig')), findsNothing);
    expect(knopf('Steuer: Bescheid ansehen …'), findsOneWidget);
    expect(knopf('Steuer: Bescheid eintragen …'), findsNothing);
    // Blatt und Tabelle dahinter folgen ohne neues Öffnen; eine Marke bleibt
    // wegen der Nebenkosten.
    expect(find.text(euroGanz(1045.3), skipOffstage: false), findsWidgets);

    // Ein zweites Öffnen zeigt den eingetragenen Bescheid.
    await _tippe(tester, 'Steuer: Bescheid ansehen …');
    expect(find.text('Steuerbescheid 2026 bearbeiten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Bescheid entfernt: wieder die vorläufige Schätzung', (tester) async {
    final db = await _starte(
      tester,
      jahre: [_abgeschlossen(steuerVorlaeufig: false, steuerErgebnis: 820)],
      uhr: juni2027,
      dazu: (db) async {
        await eineErklaerung(db);
        await bescheid(db, Belegperson.gemeinsam, 820, schaetzung: 800);
      },
    );
    await _oeffnen(tester);
    expect(_imBlatt(find.text('vorläufig')), findsNothing);
    // Verglichen wird mit der bei der Abgabe festgehaltenen Schätzung.
    expect(find.text('Schätzung +${euro(800)} · Abweichung +${euro(20)}'), findsOneWidget);

    await _tippe(tester, 'Steuer: Bescheid ansehen …');
    await _tippe(tester, 'Entfernen');
    await tester.tap(find.text('Entfernen').last);
    await tester.pumpAndSettle();

    final zeile = await _zeile(tester, db, 2026);
    expect((zeile.steuerErgebnis, zeile.steuerVorlaeufig, zeile.steuerSchaetzung),
        (820, true, 820));
    expect(_wert(steuerzeile, '+${euro(820)}'), findsOneWidget);
    expect(_wert(steuerzeile, 'vorläufig'), findsOneWidget);
    expect(knopf('Steuer: Bescheid eintragen …'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„keine Erklärung“ zeigt „–“; ein Bescheid lässt sich trotzdem eintragen',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [_abgeschlossen(steuerErgebnis: null, steuerVorlaeufig: false)],
      uhr: juni2027,
      dazu: (db) async {
        await eineErklaerung(db);
        await keineErklaerung(db, Belegperson.gemeinsam);
      },
    );
    await _oeffnen(tester);
    expect(_wert(steuerzeile, '–'), findsOneWidget);
    expect(find.textContaining('Schätzung'), findsNothing);

    await _tippe(tester, 'Steuer: Bescheid eintragen …');
    await bescheidAusfuellen(tester, vom: '05.05.2027', betrag: '310,5', nachzahlung: true);

    final zeile = await _zeile(tester, db, 2026);
    expect((zeile.steuerErgebnis, zeile.steuerVorlaeufig), (-310.5, false));
    expect(_wert(steuerzeile, euro(-310.5)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('zwei Erklärungen: je Person ein Knopf, nach dem ersten Bescheid „1 von 2“',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [_abgeschlossen()],
      uhr: juni2027,
      dazu: (db) async {
        await zweiErklaerungen(db);
        await bescheid(db, Belegperson.person1, 500.1, schaetzung: 480);
      },
    );
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffnen(tester);

    expect(knopf('Steuer: Bescheid von Markus ansehen …'), findsOneWidget);
    expect(knopf('Steuer: Bescheid von Petra eintragen …'), findsOneWidget);
    expect(find.text('1 von 2 Bescheiden eingetragen'), findsOneWidget);
    expect(_wert(steuerzeile, 'vorläufig'), findsOneWidget);
    expect(find.textContaining('Schätzung +'), findsNothing);
    // Petras Knopf steht vor dem der Nebenkosten.
    final petra = tester.getTopLeft(knopf('Steuer: Bescheid von Petra eintragen …'));
    final nebenkosten =
        tester.getTopLeft(knopf('Nebenkosten: Ergebnis laut Abrechnung eintragen …'));
    expect(petra.dy, lessThanOrEqualTo(nebenkosten.dy));

    await _tippe(tester, 'Steuer: Bescheid von Petra eintragen …');
    expect(find.text('Steuerbescheid 2026 eintragen – Petra'), findsOneWidget);
    await bescheidAusfuellen(tester, vom: '05.05.2027', betrag: '120,05', nachzahlung: true);
    expect(_wert(steuerzeile, '+${euro(380.05)}'), findsOneWidget);
    expect(find.text('1 von 2 Bescheiden eingetragen'), findsNothing);
    // Zu Petras Bescheid gibt es keine Schätzung vom Tag der Abgabe.
    final z = await tester.runAsync(() => (db.select(db.steuererklaerungen)
          ..where((e) => e.person.equals(Belegperson.person2.bezeichnung)))
        .getSingle());
    final verglichen = z!.schaetzungErgebnis == null ? 820.0 : 480 + z.schaetzungErgebnis!;
    expect(
      find.text('Schätzung ${euroMitVorzeichen(verglichen)} · '
          'Abweichung ${euroMitVorzeichen(380.05 - verglichen)}'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('der Vergleich nimmt die Summe der festgehaltenen Schätzungen', (tester) async {
    await _starte(
      tester,
      jahre: [_abgeschlossen(steuerErgebnis: 380.05, steuerVorlaeufig: false)],
      uhr: juni2027,
      dazu: (db) async {
        await zweiErklaerungen(db);
        await bescheid(db, Belegperson.person1, 500.1, schaetzung: 480);
        await bescheid(db, Belegperson.person2, -120.05, schaetzung: -80);
      },
    );
    await _oeffnen(tester);
    expect(
      find.text('Schätzung +${euro(400)} · Abweichung ${euro(-19.95)}'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('auch bei einem sehr großen Bescheid stimmt die Abweichung', (tester) async {
    await _starte(
      tester,
      jahre: [_abgeschlossen(steuerErgebnis: 1e17, steuerVorlaeufig: false)],
      uhr: juni2027,
      dazu: (db) async {
        await eineErklaerung(db);
        await bescheid(db, Belegperson.gemeinsam, 1e17, schaetzung: -1e17);
      },
    );
    await _oeffnen(tester);
    expect(
      find.text('Schätzung ${euroMitVorzeichen(-1e17)} · '
          'Abweichung ${euroMitVorzeichen(2e17)}'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('ein Betrag von Hand wird nur mit der Schätzung vom Abschluss verglichen',
      (tester) async {
    await _starte(
      tester,
      jahre: [
        _abgeschlossen(steuerErgebnis: 500, steuerVorlaeufig: false)
            .copyWith(steuerSchaetzung: const Value(480)),
      ],
      uhr: juni2027,
      dazu: (db) async {
        await eineErklaerung(db);
        await bescheid(db, Belegperson.gemeinsam, 790, schaetzung: 812);
      },
    );
    await _oeffnen(tester);
    expect(_wert(steuerzeile, '+${euro(500)}'), findsOneWidget);
    expect(find.text('Schätzung +${euro(480)} · Abweichung +${euro(20)}'), findsOneWidget);
    await beendeApp(tester);
  });

  for (final (fall, ergebnis, vorlaeufig, mitBescheid) in [
    ('ohne Bescheid', double.infinity, false, false),
    ('mit Bescheid', double.infinity, false, true),
    ('vorläufig', double.negativeInfinity, true, false),
  ]) {
    testWidgets('ein beschädigtes Steuerergebnis steht nie als Betrag im Blatt: $fall',
        (tester) async {
      await _starte(
        tester,
        jahre: [
          _abgeschlossen(steuerErgebnis: ergebnis, steuerVorlaeufig: vorlaeufig)
              .copyWith(steuerSchaetzung: const Value(5)),
        ],
        uhr: juni2027,
        dazu: (db) async {
          await eineErklaerung(db);
          if (mitBescheid) await bescheid(db, Belegperson.gemeinsam, 300, schaetzung: 280);
        },
      );
      await _oeffnen(tester);
      expect(tester.takeException(), isNull);
      expect(_wert(steuerzeile, 'nicht lesbar'), findsOneWidget);
      expect(find.text('Der gespeicherte Betrag ist keine gültige Zahl.'), findsOneWidget);
      expect(_imBlatt(find.textContaining('∞')), findsNothing);
      expect(_imBlatt(find.textContaining('Abweichung +')), findsNothing);
      expect(
        knopf('Steuer: Bescheid ${mitBescheid ? 'ansehen' : 'eintragen'} …'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });
  }

  testWidgets('eine beschädigte Steuerschätzung steht nicht im Vergleich, das Ergebnis bleibt',
      (tester) async {
    await _starte(
      tester,
      jahre: [
        _abgeschlossen(steuerErgebnis: 5, steuerVorlaeufig: false)
            .copyWith(steuerSchaetzung: const Value(double.infinity)),
      ],
      uhr: juni2027,
      dazu: eineErklaerung,
    );
    await _oeffnen(tester);
    expect(tester.takeException(), isNull);
    expect(_wert(steuerzeile, '+${euro(5)}'), findsOneWidget);
    expect(find.text('Die gespeicherte Schätzung ist keine gültige Zahl.'), findsOneWidget);
    expect(_imBlatt(find.textContaining('∞')), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein endgültiger Betrag bleibt, auch wenn inzwischen eine zweite Erklärung '
      'erwartet wird', (tester) async {
    await _starte(
      tester,
      jahre: [_abgeschlossen(steuerErgebnis: 500.1, steuerVorlaeufig: false)],
      uhr: juni2027,
      dazu: (db) async {
        await zweiErklaerungen(db);
        await bescheid(db, Belegperson.person1, 500.1);
      },
    );
    await _oeffnen(tester);
    expect(_wert(steuerzeile, '+${euro(500.1)}'), findsOneWidget);
    expect(_imBlatt(find.text('vorläufig')), findsNothing);
    expect(find.text('1 von 2 Bescheiden eingetragen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein nachgetragenes Jahr nimmt den Bescheid an, die Nebenkosten nicht',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [_nachgetragen()],
      uhr: juni2027,
      dazu: (db) => eineErklaerung(db, jahr: 2025),
    );
    await _oeffnen(tester, 2025);
    expect(knopf('Nebenkosten: Ergebnis laut Abrechnung eintragen …'), findsNothing);
    await _tippe(tester, 'Steuer: Bescheid eintragen …');
    expect(find.text('Steuerbescheid 2025 eintragen'), findsOneWidget);
    // Der Betrag von Hand passt zum Bescheid – es gibt nichts zu fragen.
    await bescheidAusfuellen(tester, vom: '05.05.2026', betrag: '1.020');
    final zeile = await _zeile(tester, db, 2025);
    expect((zeile.steuerErgebnis, zeile.steuerVorlaeufig), (1020, false));
    expect(knopf('Steuer: Bescheid ansehen …'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('laden die Erklärungen noch, ist der Knopf gesperrt; ein Fehler steht da',
      (tester) async {
    for (final (stand, gesperrt) in [
      (const AsyncLoading<Archivsteuer>(), true),
      (AsyncError<Archivsteuer>('kaputt', StackTrace.empty), false),
    ]) {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          zuruecknehmbaresJahrProvider.overrideWith((ref) => null),
          archivsteuerProvider.overrideWith((ref, jahr) => stand),
          archivjahreProvider.overrideWith((ref) => Stream.value([_zeileOhneDatenbank])),
        ],
        child: const MaterialApp(home: JahresblattDialog(jahr: 2026)),
      ));
      await tester.pump();
      await tester.pump();
      if (gesperrt) {
        expect(
          tester.widget<TextButton>(knopf('Steuer: Bescheid eintragen …')).onPressed,
          isNull,
        );
      } else {
        expect(knopf('Steuer: Bescheid eintragen …'), findsNothing);
        expect(
          find.text('Die Steuererklärungen konnten nicht gelesen werden: kaputt'),
          findsOneWidget,
        );
      }
      expect(knopf('Nebenkosten: Ergebnis laut Abrechnung eintragen …'), findsOneWidget);
    }
  });

  testWidgets('Nebenkosten: Ergebnis laut Abrechnung – fehlt noch, Enter speichert',
      (tester) async {
    final db = await _starte(tester, jahre: [_abgeschlossen()]);
    await _oeffnen(tester);

    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsOneWidget);
    expect(
      find.text('Bisher steht kein Ergebnis fest. Trag das Ergebnis laut Abrechnung ein.'),
      findsOneWidget,
    );
    expect(find.text('Keine Nebenkostenabrechnung für 2026'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Guthaben (+)'), '-120,4');
    expect(find.textContaining('Abweichung zur Schätzung'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsNothing);
    final zeile = await _zeile(tester, db, 2026);
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (-120.4, false));
    await tester.pumpAndSettle();
    expect(
      _wert('Nebenkosten: Guthaben (+) / Nachzahlung (–)', euro(-120.4)),
      findsOneWidget,
    );
    expect(find.text('fehlt noch'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('die Summe der Abrechnungen steht als Vorschlag da und lässt sich übernehmen',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [_abgeschlossen()],
      uhr: () => DateTime(2027, 12, 1, 9),
      dazu: ladeVierAbrechnungen,
    );
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    expect(
      find.text('Summe aus 2 Abrechnungen, die 2026 enden: ${euroMitVorzeichen(-220)}'),
      findsOneWidget,
    );
    // Von selbst steht der Betrag nicht im Feld; „Übernehmen“ nimmt den Haken heraus.
    await _tippe(tester, 'Keine Nebenkostenabrechnung für 2026');
    Finder uebernehmen() => find.widgetWithText(TextButton, 'Übernehmen');
    await _tippe(tester, 'Übernehmen');
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
    expect(tester.widget<TextButton>(uebernehmen()).onPressed, isNull);
    await _tippe(tester, 'Speichern');
    final zeile = await _zeile(tester, db, 2026);
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (-220.0, false));
    await beendeApp(tester);
  });

  testWidgets('lassen sich die Abrechnungen nicht lesen, geht das Eintragen trotzdem',
      (tester) async {
    final db = await _starte(tester, jahre: [_abgeschlossen()], dazu: (db) async {
      await trageAbrechnungEin(db, 1, wohnung: 1, jahr: 2026, laut: -50);
      await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'kaputt'");
    });
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    expect(find.widgetWithText(TextButton, 'Übernehmen'), findsNothing);
    expect(
      find.text('Die Summe der Abrechnungen lässt sich gerade nicht berechnen.'),
      findsOneWidget,
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Guthaben (+)'), '-50');
    await _tippe(tester, 'Speichern');
    expect((await _zeile(tester, db, 2026)).nebenkostenErgebnis, -50);
    await beendeApp(tester);
  });

  testWidgets('ein zu großes Nebenkostenergebnis meldet sein Feld, der Dialog bleibt stehen',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [
        _abgeschlossen().copyWith(
          nebenkostenErgebnis: const Value(100),
          nebenkostenSchaetzung: const Value(100),
        ),
      ],
    );
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    final feld = find.widgetWithText(TextFormField, 'Guthaben (+)');
    final abweichung = find.textContaining('Abweichung zur Schätzung');
    for (final zahl in ['1${'0' * 15}', '-1${'0' * 15}', '9' * 307, '9' * 320]) {
      await tester.enterText(feld, zahl);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(abweichung, findsNothing);
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
    }
    expect((await _zeile(tester, db, 2026)).nebenkostenErgebnis, 100);

    await tester.enterText(feld, '-999.999.999.999.999');
    await tester.pumpAndSettle();
    expect(abweichung, findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect((await _zeile(tester, db, 2026)).nebenkostenErgebnis, -999999999999999);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('mit einer beschädigten Schätzung zeigt der Ergebnis-Dialog keine Abweichung',
      (tester) async {
    final db = await _starte(
      tester,
      jahre: [
        _abgeschlossen().copyWith(
          nebenkostenErgebnis: const Value(100),
          nebenkostenSchaetzung: const Value(double.infinity),
        ),
      ],
    );
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    await tester.enterText(find.widgetWithText(TextFormField, 'Guthaben (+)'), '12');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Abweichung zur Schätzung'), findsNothing);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect((await _zeile(tester, db, 2026)).nebenkostenErgebnis, 12);
    await beendeApp(tester);
  });

  testWidgets('scheitert das Speichern, bleibt der Ergebnis-Dialog mit roter Zeile offen',
      (tester) async {
    final db = await _starte(tester, jahre: [_abgeschlossen()]);
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    await tester.enterText(find.widgetWithText(TextFormField, 'Guthaben (+)'), '12');

    await tester.runAsync(() => db.customStatement(
          'CREATE TRIGGER sperre BEFORE UPDATE ON jahre '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
        ));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsOneWidget);
    expect(find.textContaining('Das Ergebnis konnte nicht gespeichert werden. ('), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('scheitert erst das Schließen, meldet der Ergebnis-Dialog kein gescheitertes '
      'Speichern', (tester) async {
    final db = await _starte(tester, jahre: [_abgeschlossen()]);
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    await tester.enterText(find.widgetWithText(TextFormField, 'Guthaben (+)'), '12');
    await legeStoerendeSeiteDarueber(tester);
    final fehler = druecke(tester, 'Speichern');
    await tester.pumpAndSettle();

    expect(find.textContaining('Das Ergebnis konnte nicht gespeichert werden.'), findsNothing);
    expect(fehler, hasLength(1));
    expect((await _zeile(tester, db, 2026)).nebenkostenErgebnis, 12);
    await beendeApp(tester);
  });

  testWidgets('Escape gleich nach „Speichern“ schließt nur den Ergebnis-Dialog, nicht das '
      'Jahresblatt dahinter', (tester) async {
    final frei = Completer<void>();
    final db = await _starte(tester, jahre: [_abgeschlossen()], frei: frei);
    await _oeffnen(tester);
    await _tippe(tester, 'Nebenkosten: Ergebnis laut Abrechnung eintragen …');
    await tester.enterText(find.widgetWithText(TextFormField, 'Guthaben (+)'), '12');
    await tester.pumpAndSettle();
    // Escape noch vor dem nächsten Bild: Der Dialog blendet aus, während das
    // Schreiben endet.
    await tester.tap(find.text('Speichern'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsOneWidget);
    frei.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsNothing);
    expect(find.byType(JahresblattDialog), findsOneWidget);
    expect((await _zeile(tester, db, 2026)).nebenkostenErgebnis, 12);
    await beendeApp(tester);
  });

  testWidgets('„Bearbeiten …“, „Aus dem Ist neu berechnen“ und „Abschluss zurücknehmen“ '
      'schließen das Blatt mit ihrer Aktion', (tester) async {
    await _starte(tester, jahre: [_abgeschlossen()], zuruecknehmbar: 2026);

    var aktion = await _oeffnen(tester);
    await _tippe(tester, 'Bearbeiten …');
    expect(find.text('Jahresblatt 2026'), findsNothing);
    expect(await aktion, Jahresblattaktion.bearbeiten);

    aktion = await _oeffnen(tester);
    await _tippe(tester, 'Aus dem Ist neu berechnen');
    expect(find.text('Jahresblatt 2026'), findsNothing);
    expect(await aktion, Jahresblattaktion.neuBerechnen);

    aktion = await _oeffnen(tester);
    await _tippe(tester, 'Abschluss zurücknehmen');
    expect(find.text('Jahresblatt 2026'), findsNothing);
    expect(await aktion, Jahresblattaktion.zuruecknehmen);

    aktion = await _oeffnen(tester);
    await _tippe(tester, 'Schließen');
    expect(await aktion, isNull);

    aktion = await _oeffnen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Jahresblatt 2026'), findsNothing);
    expect(await aktion, isNull);
    await beendeApp(tester);
  });

  testWidgets('„Abschluss zurücknehmen“ nur beim Jahr, das sich zurücknehmen lässt',
      (tester) async {
    // Der Anbieter liefert `null`, solange etwas lädt oder nichts zurückzunehmen ist.
    await _starte(tester, jahre: [_abgeschlossen()], zuruecknehmbar: null);
    await _oeffnen(tester);
    expect(find.text('Abschluss zurücknehmen'), findsNothing);
    expect(find.text('Aus dem Ist neu berechnen'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('„Abschluss zurücknehmen“ fehlt bei einem anderen Jahr', (tester) async {
    await _starte(tester, jahre: [_abgeschlossen()], zuruecknehmbar: 2027);
    await _oeffnen(tester);
    expect(find.text('Abschluss zurücknehmen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('verschwindet die Zeile, zeigt das Blatt den Leerzustand', (tester) async {
    final db = await _starte(tester, jahre: [_abgeschlossen()]);
    final aktion = await _oeffnen(tester);

    await tester.runAsync(() => (db.delete(db.jahre)..where((j) => j.jahr.equals(2026))).go());
    await tester.pumpAndSettle();

    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    expect(find.text('Das Jahr 2026 steht nicht mehr in der Mehrjahresübersicht.'), findsOneWidget);
    expect(find.text('Bearbeiten …'), findsNothing);
    expect(find.text('Aus dem Ist neu berechnen'), findsNothing);
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();
    expect(await aktion, isNull);
    await beendeApp(tester);
  });

  testWidgets('lädt die Mehrjahresübersicht noch, zeigt das Blatt den Kreis; bei einem Fehler '
      'den Fehler', (tester) async {
    final quelle = StreamController<List<JahrZeile>>();
    addTearDown(quelle.close);
    // Nach einem Fehler hört der Anbieter nach kurzer Zeit noch einmal ab; ein schon
    // abgehörter Strom ergäbe dann einen anderen Fehler.
    var gescheitert = false;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        zuruecknehmbaresJahrProvider.overrideWith((ref) => null),
        archivjahreProvider.overrideWith(
          (ref) => gescheitert ? Stream.error('database is locked') : quelle.stream,
        ),
      ],
      child: const MaterialApp(home: JahresblattDialog(jahr: 2026)),
    ));
    await tester.pump();
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Bearbeiten …'), findsNothing);
    expect(find.text('Schließen'), findsOneWidget);

    gescheitert = true;
    quelle.addError('database is locked');
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Das Jahr konnte nicht gelesen werden: database is locked'), findsOneWidget);
    expect(find.text('Bearbeiten …'), findsNothing);
  });

  testWidgets('bei 1000 Pixel Breite läuft nichts über', (tester) async {
    await _starte(tester, jahre: [_abgeschlossen()], stand: _stand(), zuruecknehmbar: 2026);
    tester.view.physicalSize = const Size(1000, 921);
    await tester.pumpAndSettle();
    await _oeffnen(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('im schmalen Dialog stehen die Knöpfe untereinander', (tester) async {
    tester.view.physicalSize = const Size(460, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        // Sonst läse das Blatt über die echten Anbieter die Datenbank der App.
        zuruecknehmbaresJahrProvider.overrideWith((ref) => null),
        archivsteuerProvider.overrideWith((ref, jahr) => const AsyncLoading()),
        archivjahreProvider.overrideWith((ref) => Stream.value([
              _zeileOhneDatenbank,
            ])),
      ],
      child: const MaterialApp(home: JahresblattDialog(jahr: 2026)),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final bearbeiten = tester.getTopLeft(find.text('Bearbeiten …'));
    final schliessen = tester.getTopLeft(find.text('Schließen'));
    expect(bearbeiten.dy, lessThan(schliessen.dy));
  });
}
