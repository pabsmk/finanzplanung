
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider, stichtagProvider;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'abrechnungen_daten.dart';
import 'kostenarten_daten.dart';
import 'mappe_daten.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';

void main() {
  group('§ 35a festhalten', () {
    testWidgets('ersetzt die automatischen Belege, Lösen stellt sie wieder her', (tester) async {
      final db = await starteMappe(tester);
      final vorher = await leseSteuer(tester, 2026);
      expect(vorher.$1, [(120.0, true), (765.0, true)]);
      expect(
        tester.widget<Tooltip>(find.ancestor(
          of: find.text('§ 35a für 2026 festhalten'),
          matching: find.byType(Tooltip),
        )).message,
        'Legt die Beträge als Belege im Modul Steuer an.',
      );

      await halteFest(tester);
      expect(find.text('2 Belege für 2026 angelegt.'), findsOneWidget);
      expect(zeilen(tester)['Festgehalten'], 'für 2026 · am 03.12.2026');
      expect(zeilen(tester).containsKey('Nicht als Beleg da'), isFalse);
      expect(baender(tester), isEmpty);
      final belege = await festgehalteneBelege(tester, db);
      expect(belege.map((b) => (b.steuerjahr, b.datum)).toSet(), {(2026, tag(2026, 10, 15))});
      // Dieselben Beträge, jeder einmal, jetzt von Hand änderbar.
      final fest = await leseSteuer(tester, 2026);
      expect(fest.$1, [(120.0, false), (765.0, false)]);
      expect(fest.$2, closeTo(vorher.$2, 0.005));

      await tippe(tester, find.text('Festhalten lösen'));
      expect(find.text(loesenTitel), findsOneWidget);
      expect(
        find.text('Die App löscht 2 Belege dieser Abrechnung aus dem Modul Steuer. Danach zählen '
            'wieder die Beträge, die hier stehen, im Steuerjahr 2026.'),
        findsOneWidget,
      );
      // Unverändert: weder Warnung noch anderes Jahr noch Abgabe.
      expect(baender(tester), isEmpty);
      await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect(find.text('Festhalten gelöst.'), findsOneWidget);
      expect(find.text('§ 35a für 2026 festhalten'), findsOneWidget);
      expect(zeilen(tester).containsKey('Festgehalten'), isFalse);
      expect(await festgehalteneBelege(tester, db), isEmpty);
      expect((await leseEckdaten(tester, db)).paragraf35aFestgehaltenAm, isNull);
      final danach = await leseSteuer(tester, 2026);
      expect(danach.$1, vorher.$1);
      expect(danach.$2, closeTo(vorher.$2, 0.005));
      await beendeApp(tester);
    });

    testWidgets('für ein anderes, schon abgegebenes Jahr', (tester) async {
      final db = await starteMappe(tester, abgegeben: {2025});
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      expect(find.text('2026 – Zugang am 15.10.2026'), findsOneWidget);
      expect(find.text('Die Wahl gilt für alle Beträge dieser Abrechnung.'), findsOneWidget);
      expect(baender(tester), isEmpty);
      await waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
      const abgegeben = (
        StatusTyp.neutral,
        'Für 2025 ist schon eine Erklärung abgegeben. Die Schätzung vom Tag der Abgabe ändert '
            'sich nicht.',
      );
      expect(baender(tester), [abgegeben]);
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2025 angelegt.'), findsOneWidget);
      expect(zeilen(tester)['Festgehalten'], 'für 2025 · am 03.12.2026');
      expect((await leseSteuer(tester, 2025)).$1, [(120.0, false), (765.0, false)]);
      expect((await leseSteuer(tester, 2026)).$1, isEmpty);

      await tippe(tester, find.text('Festhalten lösen'));
      expect(baender(tester), [
        (StatusTyp.info, 'Bisher zählen die Belege für 2025, danach für 2026.'),
        abgegeben,
      ]);
      // Abbrechen und Escape lassen die Belege stehen.
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      expect(await festgehalteneBelege(tester, db), hasLength(2));
      await tippe(tester, find.text('Festhalten lösen'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(loesenTitel), findsNothing);
      expect(await festgehalteneBelege(tester, db), hasLength(2));
      await beendeApp(tester);
    });

    testWidgets('ohne Zugang muss das Jahr gewählt werden', (tester) async {
      final db = await starteMappe(tester, eckdaten: ohneZugang);
      expect(baender(tester), [
        (
          StatusTyp.warnung,
          'Ohne „Abrechnung erhalten am“ zählen die § 35a-Beträge in keinem Steuerjahr. Trag das '
              'Datum in den Eckdaten ein oder halte die Beträge für ein Jahr fest.',
        ),
      ]);
      await tippe(tester, find.text('§ 35a festhalten'));
      expect(
        find.text('Das Datum, an dem du die Abrechnung bekommen hast, fehlt. Wähle das '
            'Steuerjahr selbst.'),
        findsOneWidget,
      );
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('Bitte ein Steuerjahr wählen'), findsOneWidget);
      expect(await festgehalteneBelege(tester, db), isEmpty);
      await waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
      expect(find.text('Bitte ein Steuerjahr wählen'), findsNothing);
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2025 angelegt.'), findsOneWidget);
      expect(baender(tester), isEmpty);

      await tippe(tester, find.text('Festhalten lösen'));
      expect(
        find.text('Die App löscht 2 Belege dieser Abrechnung aus dem Modul Steuer. Ohne '
            '„Abrechnung erhalten am“ zählen die Beträge danach in keinem Steuerjahr.'),
        findsOneWidget,
      );
      expect(baender(tester), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('Escape und Abbrechen im Dialog schreiben nichts', (tester) async {
      final db = await starteMappe(tester);
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('§ 35a-Beträge festhalten'), findsNothing);
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      expect(await festgehalteneBelege(tester, db), isEmpty);
      expect((await leseEckdaten(tester, db)).paragraf35aFestgehaltenAm, isNull);
      await beendeApp(tester);
    });

    for (final (wohnform, jahrtext, hinweis) in const [
      (
        'Miete',
        '2026 – Zugang am 15.10.2026, auch Zeitraum der Abrechnung',
        'Du wählst, ob laufende Leistungen im Jahr der Vorauszahlung oder zusammen mit der '
            'Abrechnung zählen; dieselben Kosten stehen nur in einem Jahr. Einmalige Leistungen '
            'rechnet die App bei Mietern im Jahr des Zugangs.',
      ),
      (
        'Eigentumswohnung',
        '2026 – Beschluss am 12.11.2026, auch Zeitraum der Abrechnung',
        'Du wählst, ob laufende Leistungen im Jahr der Vorauszahlung oder zusammen mit der '
            'Abrechnung zählen; dieselben Kosten stehen nur in einem Jahr. Einmalige Leistungen '
            'zählen im Jahr des Beschlusses.',
      ),
      (
        'Eigenheim',
        '2026 – eingetragen: 15.10.2026, auch Zeitraum der Abrechnung',
        'Die App nimmt das Jahr des eingetragenen Datums. Du kannst das Steuerjahr am Beleg '
            'ändern.',
      ),
    ]) {
      testWidgets('Hinweise bei $wohnform', (tester) async {
        await starteMappe(
          tester,
          eckdaten: NebenkosteneckdatenCompanion(
            wohnform: Value(wohnform),
            art: Value(wohnform == 'Eigentumswohnung' ? 'hausgeld' : null),
            beschlussAm: Value(tag(2026, 11, 12)),
            bis: Value(tag(2026, 6, 30)),
          ),
        );
        await tippe(tester, find.text('§ 35a für 2026 festhalten'));
        expect(find.text(jahrtext), findsOneWidget);
        expect(find.text(hinweis), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('geänderte und gelöschte Belege', (tester) async {
      final db = await starteMappe(tester);
      await halteFest(tester);
      Future<void> aendere(double betrag, SteuerbelegeCompanion daten) => schreibe(
            tester,
            () => (db.update(db.steuerbelege)
                  ..where((b) => b.herkunft.equals('nebenkosten') & b.betrag.equals(betrag)))
                .write(daten),
          );
      Future<bool> warnt() => warntBeimLoesen(tester);

      // Weniger als ein Cent ist keine Abweichung.
      await aendere(765, const SteuerbelegeCompanion(betrag: Value(765.001)));
      expect(baender(tester), isEmpty);
      expect(await warnt(), isFalse);
      await aendere(765.001, const SteuerbelegeCompanion(betrag: Value(700)));
      expect(baender(tester), [
        (
          StatusTyp.info,
          'Die festgehaltenen Belege weichen von der Abrechnung ab: Dienstleistungen '
              '${euro(700)} statt ${euro(765)}. Hast du sie selbst geändert, ist nichts zu tun. '
              'Sonst löse das Festhalten und halte die Beträge neu fest.',
        ),
      ]);
      expect(await warnt(), isTrue);
      await aendere(700, const SteuerbelegeCompanion(betrag: Value(765)));
      expect(await warnt(), isFalse);

      for (final (daten, zurueck) in [
        (
          const SteuerbelegeCompanion(person: Value('Person 2')),
          const SteuerbelegeCompanion(person: Value('Gemeinsam')),
        ),
        (
          const SteuerbelegeCompanion(erstattung: Value(10)),
          const SteuerbelegeCompanion(erstattung: Value(0)),
        ),
        (
          const SteuerbelegeCompanion(belegVorhanden: Value(false)),
          const SteuerbelegeCompanion(belegVorhanden: Value(true)),
        ),
        (
          SteuerbelegeCompanion(datum: Value(tag(2026, 10, 16))),
          SteuerbelegeCompanion(datum: Value(tag(2026, 10, 15))),
        ),
        (
          const SteuerbelegeCompanion(notiz: Value('geprüft')),
          const SteuerbelegeCompanion(
            notiz: Value('aus der Nebenkostenabrechnung 01.01.2025 – 31.12.2025'),
          ),
        ),
      ]) {
        await aendere(765, daten);
        expect(await warnt(), isTrue, reason: '$daten');
        await aendere(765, zurueck);
        expect(await warnt(), isFalse, reason: '$zurueck');
      }

      await schreibe(
        tester,
        () => (db.delete(db.steuerbelege)
              ..where((b) => b.herkunft.equals('nebenkosten') & b.betrag.equals(120)))
            .go(),
      );
      expect(zeilen(tester)['Nicht als Beleg da'], 'Handwerkerleistungen ${euro(120)}');
      expect(baender(tester), isEmpty);
      await tippe(tester, find.text('Festhalten lösen'));
      expect(find.textContaining('Die App löscht 1 Beleg dieser Abrechnung'), findsOneWidget);
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

      await schreibe(
        tester,
        () => (db.delete(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).go(),
      );
      expect(zeilen(tester)['Festgehalten'], 'am 03.12.2026 · keine Belege mehr da');
      expect(zeilen(tester).containsKey('Nicht als Beleg da'), isFalse);
      expect(baender(tester), isEmpty);
      await tippe(tester, find.text('Festhalten lösen'));
      expect(
        find.text('Danach zählen wieder die Beträge, die hier stehen, im Steuerjahr 2026.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('ein nachgetragener Zugang ist keine Änderung der Belege', (tester) async {
      final db = await starteMappe(tester, eckdaten: ohneZugang);
      await tippe(tester, find.text('§ 35a festhalten'));
      await waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(await warntBeimLoesen(tester), isFalse);

      await schreibe(
        tester,
        () => NebenkostenRepository(db).speichereEckdaten(
          1,
          NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 10, 15))),
        ),
      );
      expect((await festgehalteneBelege(tester, db)).first.datum, tag(2026, 12, 3));
      expect(await warntBeimLoesen(tester), isFalse);
      // Ein drittes Datum hat jemand von Hand eingetragen.
      await schreibe(
        tester,
        () => (db.update(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten')))
            .write(SteuerbelegeCompanion(datum: Value(tag(2026, 11, 1)))),
      );
      expect(await warntBeimLoesen(tester), isTrue);
      await beendeApp(tester);
    });

    testWidgets('eine danach geänderte Abrechnung lässt die Warnung erscheinen', (tester) async {
      final db = await starteMappe(tester);
      await halteFest(tester);
      expect(await warntBeimLoesen(tester), isFalse);
      await schreibe(
        tester,
        () => (db.update(db.nebenkostenpositionen)..where((p) => p.art35a.equals('Handwerker')))
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(5000))),
      );
      expect((await festgehalteneBelege(tester, db)).map((b) => b.betrag), contains(120));
      expect(await warntBeimLoesen(tester), isTrue);
      await beendeApp(tester);
    });

    testWidgets('ohne Zugang steht auch das Jahr nach dem Zeitraum zur Wahl', (tester) async {
      final db = await starteMappe(tester, eckdaten: ohneZugang);
      await tippe(tester, find.text('§ 35a festhalten'));
      expect(steuerjahre(tester), ['2025 – Zeitraum der Abrechnung', '2026']);
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

      // Nach einer Änderung am Repository gilt beim nächsten Öffnen der neue Stand.
      final repo = NebenkostenRepository(db);
      await schreibe(
        tester,
        () => repo.speichereEckdaten(
          1,
          NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 10, 15))),
        ),
      );
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      expect(steuerjahre(tester), [
        '2026 – Zugang am 15.10.2026',
        '2025 – Zeitraum der Abrechnung',
      ]);
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await schreibe(tester, () => repo.speichereEckdaten(1, ohneZugang));

      await tippe(tester, find.text('§ 35a festhalten'));
      await waehleJahr(tester, '2026');
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2026 angelegt.'), findsOneWidget);
      expect((await festgehalteneBelege(tester, db)).map((b) => b.steuerjahr).toSet(), {2026});
      await beendeApp(tester);
    });

    testWidgets('ein Folgejahr nach dem Stichtag steht nicht zur Wahl', (tester) async {
      await starteMappe(tester, eckdaten: ohneZugang, uhr: () => DateTime(2025, 12, 3, 8));
      await tippe(tester, find.text('§ 35a festhalten'));
      expect(steuerjahre(tester), ['2025 – Zeitraum der Abrechnung']);
      await beendeApp(tester);
    });

    testWidgets('weichen beide Arten ab, nennt das Band sie nacheinander', (tester) async {
      final db = await starteMappe(tester);
      await halteFest(tester);
      for (final (alt, neu) in [(765.0, 700.0), (120.0, 100.0)]) {
        await schreibe(
          tester,
          () => (db.update(db.steuerbelege)
                ..where((b) => b.herkunft.equals('nebenkosten') & b.betrag.equals(alt)))
              .write(SteuerbelegeCompanion(betrag: Value(neu))),
        );
      }
      (StatusTyp, String) abweichung(double dienste, double handwerker) => (
            StatusTyp.info,
            'Die festgehaltenen Belege weichen von der Abrechnung ab: Dienstleistungen '
                '${euro(700)} statt ${euro(dienste)}, Handwerkerleistungen ${euro(100)} statt '
                '${euro(handwerker)}. Hast du sie selbst geändert, ist nichts zu tun. Sonst löse '
                'das Festhalten und halte die Beträge neu fest.',
          );
      expect(baender(tester), [abweichung(765, 120)]);

      // Ohne Kosten steht deren Band zuerst.
      await schreibe(
        tester,
        () => db
            .update(db.nebenkostenpositionen)
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(0))),
      );
      expect(baender(tester), [
        (
          StatusTyp.info,
          'Die Kosten der Abrechnung fehlen noch. Bis du sie einträgst, sagt das Ergebnis nichts '
              'aus.',
        ),
        abweichung(0, 0),
      ]);
      await beendeApp(tester);
    });

    testWidgets('in einer Wohnung, in der ihr nicht selbst wohnt, gibt es keinen Knopf',
        (tester) async {
      final db = await starteMappe(tester);
      expect(find.text('§ 35a für 2026 festhalten'), findsOneWidget);
      await schreibe(
        tester,
        () => db.update(db.objekte).write(const ObjekteCompanion(selbstBewohnt: Value(false))),
      );
      expect(find.widgetWithText(OutlinedButton, '§ 35a für 2026 festhalten'), findsNothing);
      expect(
        find.text('Für diese Wohnung hält die App nichts nach §\u00A035a fest, weil ihr dort '
            'nicht selbst wohnt.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('zur Berichtigung einer festgehaltenen Abrechnung heißt es „Ersetzen“',
        (tester) async {
      final db = await starteMappe(tester);
      await halteFest(tester);
      final repo = NebenkostenRepository(db);
      // Einzeln: Dazwischen liest die App erst neu.
      await schreibe(tester, () => repo.legeBerichtigungAn(1));
      await schreibe(
        tester,
        () => repo.speichereEckdaten(
            2, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 20)))),
      );
      expect(
        zeilen(tester)['Abrechnung erhalten am'],
        '20.11.2026 · innerhalb der gerechneten Frist',
      );
      expect(find.text('§ 35a für 2026 festhalten'), findsNothing);
      expect(find.text('Festhalten lösen'), findsNothing);
      expect(find.text('Ersetzen …'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('wird bei offenem Dialog die ursprüngliche festgehalten, sagt er es',
        (tester) async {
      final db = await starteMappe(tester);
      final repo = NebenkostenRepository(db);
      await schreibe(tester, () => repo.legeBerichtigungAn(1));
      await schreibe(
        tester,
        () => repo.speichereEckdaten(
            2, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 20)))),
      );
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      await schreibe(
        tester,
        () => repo.halteParagraf35aFest(
          eckdatenId: 1,
          steuerjahr: 2026,
          betraege: const [(art: Paragraf35a.handwerker, betrag: 30)],
          am: tag(2026, 12, 3),
        ),
      );
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(baender(tester).last, (
        StatusTyp.kritisch,
        'Eine andere Fassung dieser Abrechnung ist inzwischen festgehalten. Schließ den Dialog '
            'und öffne ihn neu.',
      ));
      expect((await festgehalteneBelege(tester, db)).single.betrag, 30);

      // Danach führt der Weg über „Ersetzen“.
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await tippe(tester, find.text('Ersetzen …'));
      await tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));
      expect(find.text('2 Belege für 2026 ersetzt.'), findsOneWidget);
      expect(await festgehalteneBelege(tester, db), hasLength(2));
      await beendeApp(tester);
    });

    testWidgets('ohne Beträge nach § 35a gibt es nichts festzuhalten', (tester) async {
      final db = await starteMappe(tester);
      expect(find.text('§ 35a für 2026 festhalten'), findsOneWidget);
      await schreibe(
        tester,
        () => db
            .update(db.nebenkostenpositionen)
            .write(const NebenkostenpositionenCompanion(art35a: Value('–'))),
      );
      expect(kartenzeilen(tester, '§ 35a'), isEmpty);
      expect(
        find.text('In dieser Abrechnung stehen keine Beträge nach §\u00A035a.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(OutlinedButton, '§ 35a für 2026 festhalten'), findsNothing);
      expect(find.text('Festhalten lösen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('fallen die Beträge bei offenem Dialog weg, ist „Festhalten“ gesperrt',
        (tester) async {
      final db = await starteMappe(tester);
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      final knopf = find.widgetWithText(FilledButton, 'Festhalten');
      expect(tester.widget<FilledButton>(knopf).onPressed, isNotNull);
      final satz = find.descendant(
        of: find.byType(Dialog),
        matching: find.text('In dieser Abrechnung stehen keine Beträge nach §\u00A035a.'),
      );
      expect(satz, findsNothing);
      await schreibe(
        tester,
        () => db
            .update(db.nebenkostenpositionen)
            .write(const NebenkostenpositionenCompanion(art35a: Value('–'))),
      );
      expect(satz, findsOneWidget);
      expect(tester.widget<FilledButton>(knopf).onPressed, isNull);
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('mit der Tastatur bleibt der Fokus auf dem Knopf der Karte', (tester) async {
      final db = await starteMappe(tester);
      Future<void> fokus(Finder ziel) async {
        await tester.ensureVisible(ziel);
        Focus.of(tester.element(ziel)).requestFocus();
        await tester.pumpAndSettle();
      }

      bool hatFokus(String text) => Focus.of(tester.element(find.text(text))).hasPrimaryFocus;

      await fokus(find.text('§ 35a für 2026 festhalten'));
      for (final (knopf, danach, belege) in [
        ('Festhalten', 'Festhalten lösen', 2),
        ('Lösen', '§ 35a für 2026 festhalten', 0),
      ]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await fokus(find.descendant(
          of: find.widgetWithText(FilledButton, knopf),
          matching: find.text(knopf),
        ));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(hatFokus(danach), isTrue, reason: danach);
        // Die noch gehaltene Taste macht es nicht gleich wieder rückgängig.
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextButton, 'Abbrechen'), findsNothing);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(await festgehalteneBelege(tester, db), hasLength(belege));
      }
      await beendeApp(tester);
    });

    testWidgets('mit nur einer Art entsteht ein Beleg', (tester) async {
      final db = await starteMappe(tester);
      await schreibe(
        tester,
        () => (db.delete(db.nebenkostenpositionen)..where((p) => p.art35a.equals('Handwerker')))
            .go(),
      );
      await halteFest(tester);
      expect(find.text('1 Beleg für 2026 angelegt.'), findsOneWidget);
      expect((await festgehalteneBelege(tester, db)).single.betrag, 765);
      await beendeApp(tester);
    });

    testWidgets('das gewählte Jahr bleibt, wenn bei offenem Dialog das Jahr wechselt',
        (tester) async {
      var jetzt = DateTime(2026, 12, 31, 23, 50);
      final db = await starteMappe(
        tester,
        uhr: () => jetzt,
        eckdaten: const NebenkosteneckdatenCompanion(
          erhaltenAm: Value(null),
          von: Value(null),
          bis: Value(null),
        ),
      );
      await tippe(tester, find.text('§ 35a festhalten'));
      // Ohne Zugang und Zeitraum steht hinter dem Jahr kein Grund.
      await waehleJahr(tester, '2025');
      jetzt = DateTime(2027, 1, 1, 0, 1);
      ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)))
          .invalidate(stichtagProvider);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2025').hitTestable(), findsOneWidget);
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2025 angelegt.'), findsOneWidget);
      expect(zeilen(tester)['Festgehalten'], 'für 2025 · am 01.01.2027');
      expect((await festgehalteneBelege(tester, db)).map((b) => b.steuerjahr).toSet(), {2025});
      await beendeApp(tester);
    });

    testWidgets('scheitert das Schreiben, sagen es Dialog und Meldung', (tester) async {
      final db = await starteMappe(tester);
      await stoere(tester, db);
      await halteFest(tester);
      erwarteSchreibfehler(tester);
      expect(find.text('§ 35a-Beträge festhalten'), findsOneWidget);
      expect(await festgehalteneBelege(tester, db), isEmpty);
      await heile(tester, db);
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2026 angelegt.'), findsOneWidget);

      await stoere(tester, db);
      await tippe(tester, find.text('Festhalten lösen'));
      await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect(find.text('Festhalten gelöst.'), findsNothing);
      final meldung = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text));
      expect(tester.widget<Text>(meldung).data, nichtGespeichertText);
      expect(await festgehalteneBelege(tester, db), hasLength(2));
      await beendeApp(tester);
    });

    testWidgets('unlesbare Belege werden gemeldet, auch beim Speichern der Eckdaten',
        (tester) async {
      var kaputt = true;
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 3, 8),
        vorbereiten: ladeMappe,
        ueberschreiben: [
          nebenkostenRepositoryProvider
              .overrideWith((ref) => KaputteBelege(ref.watch(datenbankProvider), () => kaputt)),
        ],
      );
      await oeffneNebenkosten(tester);
      expect(baender(tester), [
        (StatusTyp.kritisch, 'Ob die § 35a-Beträge festgehalten sind, ließ sich nicht lesen.'),
      ]);
      expect(find.text('§ 35a für 2026 festhalten'), findsNothing);

      // Die Eckdaten hängen nicht an den Belegen.
      await aendereZeitraum(tester);
      expect((await leseEckdaten(tester, db)).bis, tag(2025, 12, 30));
      await beendeApp(tester);
    });

    testWidgets('beim Hausgeld zählt der Beschluss, nicht der Zugang', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 12, 15, 8),
        vorbereiten: (db) => ladeHausgeld(
          db,
          mehr: NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2027, 12, 10))),
        ),
      );
      await oeffneNebenkosten(tester);
      await tippe(tester, find.text('§ 35a für 2027 festhalten'));
      expect(steuerjahre(tester), [
        '2027 – Beschluss am 20.05.2027',
        '2026 – Zeitraum der Abrechnung',
      ]);
      // Zwei Zeilen auf der Karte, zwei im Dialog.
      expect(find.text('Selbst getragen: Handwerkerleistungen'), findsNWidgets(2));
      expect(
        find.text('Vorbelegt mit eurem Anteil. Trag ein, was ihr selbst bezahlt habt.'),
        findsNWidgets(2),
      );
      const einmalig = 'Einmalige Leistungen gehören ins Jahr des Beschlusses. Ändere bei Bedarf '
          'das Steuerjahr am Beleg.';
      expect(find.text(einmalig), findsNothing);
      await waehleJahr(tester, '2026 – Zeitraum der Abrechnung');
      expect(find.textContaining('Ändere bei Bedarf das Steuerjahr am Beleg.'), findsOneWidget);
      await waehleJahr(tester, '2027 – Beschluss am 20.05.2027');
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      final belege = await festgehalteneBelege(tester, db);
      expect(
        belege.map((b) => (b.steuerjahr, b.datum, b.betrag)),
        [(2027, tag(2027, 5, 20), 261), (2027, tag(2027, 5, 20), 261)],
      );
      expect(await warntBeimLoesen(tester), isFalse);
      await beendeApp(tester);
    });

    testWidgets('ohne Eckdaten, aber mit Kostenarten entstehen Zeile und Belege', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 3, 8),
        vorbereiten: (db) async {
          await ladeMappe(db);
          await db.delete(db.nebenkosteneckdaten).go();
        },
      );
      await oeffneNebenkosten(tester);
      await tippe(tester, find.text('§ 35a festhalten'));
      await waehleJahr(tester, '2026');
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(await festgehalteneBelege(tester, db), isNotEmpty);
      final eckdaten = await leseEckdaten(tester, db);
      expect((eckdaten.id, eckdaten.paragraf35aFestgehaltenAm), (1, tag(2026, 12, 3)));
      await beendeApp(tester);
    });

    testWidgets('verschieden gewählte Steuerjahre nennt das Band, solange sie es sind',
        (tester) async {
      await starteApp(tester, uhr: () => DateTime(2026, 12, 3, 8), vorbereiten: (db) async {
        final wohnung = await ersteWohnung(db);
        for (final (id, jahr) in [(1, 2025), (2, 2024)]) {
          await trageAbrechnungEin(
            db, id,
            wohnung: wohnung, jahr: jahr, zugang: tag(2026, 10, id), handwerker: 90,
          );
        }
        await NebenkostenRepository(db).halteParagraf35aFest(
          eckdatenId: 1,
          steuerjahr: 2025,
          betraege: const [(art: Paragraf35a.handwerker, betrag: 90)],
          am: tag(2026, 12, 1),
        );
      });
      await oeffneNebenkosten(tester);
      waehleAbrechnung(tester, 2);
      await tester.pumpAndSettle();
      const verschieden = (
        StatusTyp.neutral,
        'Für Abrechnungen aus 2026 sind verschiedene Steuerjahre gewählt. Die Finanzverwaltung '
            'sieht für ein Jahr eine einheitliche Wahl vor.',
      );
      int imDialog() => find
          .descendant(of: find.byType(Dialog), matching: find.text(verschieden.$2))
          .evaluate()
          .length;
      expect(baender(tester), contains(verschieden));
      await tippe(tester, find.text('§ 35a für 2026 festhalten'));
      expect(imDialog(), 1);
      await waehleJahr(tester, '2024 – Zeitraum der Abrechnung');
      expect(imDialog(), 0);
      await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(baender(tester), isNot(contains(verschieden)));
      await beendeApp(tester);
    });

    testWidgets('Lösen lässt die Belege einer anderen Abrechnung stehen', (tester) async {
      final db = await starteApp(tester, uhr: () => DateTime(2026, 12, 3, 8),
          vorbereiten: (db) async {
        final wohnung = await ersteWohnung(db);
        final repo = NebenkostenRepository(db);
        for (final (id, nummer) in [(1, 2), (2, 1)]) {
          await trageAbrechnungEin(
            db, id,
            wohnung: wohnung, jahr: 2023 + id, zugang: tag(2026, 10, id), handwerker: 90.0 * id,
          );
          await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id)))
              .write(NebenkosteneckdatenCompanion(abrechnungNr: Value(nummer)));
        }
        for (final id in [1, 2]) {
          await repo.halteParagraf35aFest(
            eckdatenId: id,
            steuerjahr: 2026,
            betraege: [(art: Paragraf35a.handwerker, betrag: 90.0 * id)],
            am: tag(2026, 12, 1),
          );
        }
      });
      await oeffneNebenkosten(tester);
      waehleAbrechnung(tester, 1);
      await tester.pumpAndSettle();
      await tippe(tester, find.text('Festhalten lösen'));
      expect(find.textContaining('Die App löscht 1 Beleg dieser Abrechnung'), findsOneWidget);
      await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect((await festgehalteneBelege(tester, db)).map((b) => b.betrag), [180]);
      await beendeApp(tester);
    });
  });

  group('„Festhalten lösen?“ nach einer geänderten Abrechnung', () {
    const loescht = 'Die App löscht 2 Belege dieser Abrechnung aus dem Modul Steuer. ';
    const keine = 'In dieser Abrechnung stehen keine Beträge nach § 35a.';
    const warnung = (
      StatusTyp.warnung,
      'Diese Belege weichen von der Abrechnung ab, weil du sie oder die Abrechnung geändert '
          'hast. Änderungen an den Belegen gehen verloren.',
    );
    (StatusTyp, String) abgegeben(int jahr) => (
          StatusTyp.neutral,
          'Für $jahr ist schon eine Erklärung abgegeben. Die Schätzung vom Tag der Abgabe '
              'ändert sich nicht.',
        );

    /// Hält für 2026 fest und ändert danach, was genannt ist.
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      Set<int> erklaert = const {},
      bool ohneArt = false,
      NebenkosteneckdatenCompanion? eckdaten,
    }) async {
      final db = await starteMappe(
        tester,
        abgegeben: erklaert,
        uhr: () => DateTime(2027, 2, 1, 8),
      );
      await halteFest(tester);
      expect(await festgehalteneBelege(tester, db), hasLength(2));
      if (ohneArt) {
        await schreibe(
          tester,
          () => db
              .update(db.nebenkostenpositionen)
              .write(const NebenkostenpositionenCompanion(art35a: Value('–'))),
        );
      }
      if (eckdaten != null) {
        await schreibe(tester, () => db.update(db.nebenkosteneckdaten).write(eckdaten));
      }
      return db;
    }

    /// Öffnet die Rückfrage und prüft ihren Text und ihre Bänder.
    Future<void> erwarteFrage(
      WidgetTester tester,
      String erwartet,
      List<(StatusTyp, String)> hinweise,
    ) async {
      await tippe(tester, find.text('Festhalten lösen'));
      final dialog = find.ancestor(of: find.text(loesenTitel), matching: find.byType(Dialog));
      final band = find.descendant(of: dialog, matching: find.byType(Hinweisband));
      final text = find.descendant(
        of: dialog,
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').contains(RegExp('Steuerjahr|keine Beträge')),
        ),
      );
      String lesbar(String text) => text.replaceAll('§\u00A0', '§ ');
      expect(lesbar(tester.widget<Text>(text).data!), erwartet);
      expect(
        [for (final b in tester.widgetList<Hinweisband>(band)) (b.typ, lesbar(b.text))],
        hinweise,
      );
    }

    final zugang2027 = NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2027, 1, 15)));

    for (final (fall, ohneArt, eckdaten) in <(String, bool, NebenkosteneckdatenCompanion?)>[
      ('ohne Art nach § 35a', true, null),
      (
        'mit 0 € selbst getragen',
        false,
        const NebenkosteneckdatenCompanion(
          paragraf35aGetragenHaushaltsnah: Value(0),
          paragraf35aGetragenHandwerker: Value(0),
        ),
      ),
      ('ohne Art, mit Zugang im Jahr darauf', true, zugang2027),
    ]) {
      testWidgets('$fall verspricht sie keine Beträge mehr', (tester) async {
        final db = await starte(tester, ohneArt: ohneArt, eckdaten: eckdaten);
        await erwarteFrage(tester, '$loescht$keine', [warnung]);
        await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
        expect(await festgehalteneBelege(tester, db), isEmpty);
        expect(find.text(keine.replaceAll('§ ', '§\u00A0')), findsOneWidget);
        for (final jahr in [2026, 2027]) {
          expect((await leseSteuer(tester, jahr)).$1, isEmpty);
        }
        await beendeApp(tester);
      });
    }

    testWidgets('ohne Beträge zählt nur die Abgabe für das Jahr der Belege', (tester) async {
      await starte(tester, erklaert: {2026, 2027}, ohneArt: true, eckdaten: zugang2027);
      await erwarteFrage(tester, '$loescht$keine', [warnung, abgegeben(2026)]);
      await beendeApp(tester);
    });

    testWidgets('ohne Beträge und ohne Belege bleibt nur ein Satz', (tester) async {
      final db = await starte(tester, erklaert: {2026}, ohneArt: true);
      await schreibe(
        tester,
        () => (db.delete(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).go(),
      );
      await erwarteFrage(tester, keine, const []);
      await beendeApp(tester);
    });

    testWidgets('ohne Beträge und ohne Zugang bleibt der Satz zum Datum', (tester) async {
      await starte(tester, ohneArt: true, eckdaten: ohneZugang);
      await erwarteFrage(
        tester,
        '${loescht}Ohne „Abrechnung erhalten am“ zählen die Beträge danach in keinem Steuerjahr.',
        [warnung],
      );
      await beendeApp(tester);
    });

    testWidgets('an der ersetzten bleibt es auch ohne Beträge bei „in keinem Steuerjahr“',
        (tester) async {
      final db = await starte(tester, erklaert: {2026, 2027}, ohneArt: true, eckdaten: zugang2027);
      await schreibe(tester, () => NebenkostenRepository(db).legeBerichtigungAn(1));
      waehleAbrechnung(tester, 1);
      await tester.pumpAndSettle();
      await erwarteFrage(
        tester,
        '${loescht}Danach zählen sie in keinem Steuerjahr.',
        [warnung, abgegeben(2026)],
      );
      await beendeApp(tester);
    });

    testWidgets('mit unveränderten Beträgen nennt sie Jahr und Wechsel', (tester) async {
      final db = await starte(tester, erklaert: {2026, 2027});
      const zaehlt = 'Danach zählen wieder die Beträge, die hier stehen, im Steuerjahr';
      await erwarteFrage(tester, '$loescht$zaehlt 2026.', [abgegeben(2026)]);
      await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

      await schreibe(tester, () => db.update(db.nebenkosteneckdaten).write(zugang2027));
      await erwarteFrage(
        tester,
        '$loescht$zaehlt 2027.',
        [
          warnung,
          (StatusTyp.info, 'Bisher zählen die Belege für 2026, danach für 2027.'),
          abgegeben(2026),
          abgegeben(2027),
        ],
      );
      await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect((await leseSteuer(tester, 2027)).$1, [(120.0, true), (765.0, true)]);
      await beendeApp(tester);
    });
  });

  group('§ 35a ersetzen', () {
    /// Die Abrechnung ist für 2026 festgehalten und seit dem 20.01.2027 berichtigt.
    Future<AppDatenbank> starte(WidgetTester tester, {Set<int> abgegeben = const {}}) async {
      final db = await starteMappe(
        tester,
        abgegeben: abgegeben,
        uhr: () => DateTime(2027, 2, 1, 8),
      );
      await halteFest(tester);
      final repo = NebenkostenRepository(db);
      await schreibe(tester, () => repo.legeBerichtigungAn(1));
      await schreibe(
        tester,
        () => repo.speichereEckdaten(
          2,
          NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2027, 1, 20))),
        ),
      );
      return db;
    }

    Future<Map<int, DateTime?>> gehalten(WidgetTester tester, AppDatenbank db) async => {
          for (final e in (await tester
              .runAsync(() => db.select(db.nebenkosteneckdaten).get()))!)
            e.id: e.paragraf35aFestgehaltenAm,
        };

    testWidgets('schlägt das bisherige Jahr vor und tauscht die Belege aus', (tester) async {
      final db = await starte(tester, abgegeben: {2026});
      expect(_band35a(tester), [
        (
          StatusTyp.info,
          'Die § 35a-Beträge der ursprünglichen Abrechnung sind für 2026 festgehalten. '
              '„Ersetzen“ löscht diese Belege und hält die berichtigten Beträge fest.',
        ),
      ]);
      final alte = await festgehalteneBelege(tester, db);
      await tippe(tester, find.text('Ersetzen …'));
      expect(find.text('§ 35a-Beträge ersetzen'), findsOneWidget);
      expect(steuerjahre(tester), [
        '2027 – Zugang am 20.01.2027',
        '2026 – bisher festgehalten',
        '2025 – Zeitraum der Abrechnung',
      ]);
      expect(find.text('2026 – bisher festgehalten').hitTestable(), findsOneWidget);
      const loescht = (
        StatusTyp.warnung,
        '2 Belege der ursprünglichen Abrechnung werden gelöscht. Änderungen daran gehen '
            'verloren.',
      );
      const abgegeben = (
        StatusTyp.neutral,
        'Für 2026 ist schon eine Erklärung abgegeben. Die Schätzung vom Tag der Abgabe ändert '
            'sich nicht.',
      );
      expect(baender(tester), containsAllInOrder([loescht, abgegeben]));
      await waehleJahr(tester, '2027 – Zugang am 20.01.2027');
      // Auch für das bisherige Jahr, denn dort verschwinden die Belege.
      expect(baender(tester), contains(abgegeben));

      // Scheitert es, steht alles da wie vorher.
      final davor = await gehalten(tester, db);
      await stoere(tester, db);
      await tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));
      expect(baender(tester).last.$2, nichtGespeichertText);
      expect(await festgehalteneBelege(tester, db), alte);
      expect(await gehalten(tester, db), davor);

      await heile(tester, db);
      await tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));
      expect(find.text('2 Belege für 2027 ersetzt.'), findsOneWidget);
      final neue = await festgehalteneBelege(tester, db);
      expect(neue.map((b) => (b.steuerjahr, b.datum)).toSet(), {(2027, tag(2027, 1, 20))});
      expect(neue, hasLength(2));
      expect(await gehalten(tester, db), {1: null, 2: tag(2027, 2, 1)});
      expect(find.text('Festhalten lösen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne die alten Belege gilt das Jahr des Zugangs', (tester) async {
      final db = await starte(tester);
      await schreibe(
        tester,
        () => (db.delete(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).go(),
      );
      expect(_band35a(tester), [
        (
          StatusTyp.info,
          'Die § 35a-Beträge der ursprünglichen Abrechnung sind festgehalten, Belege dazu gibt '
              'es keine mehr. „Ersetzen“ hält die berichtigten Beträge fest.',
        ),
      ]);
      await tippe(tester, find.text('Ersetzen …'));
      expect(steuerjahre(tester), [
        '2027 – Zugang am 20.01.2027',
        '2025 – Zeitraum der Abrechnung',
      ]);
      expect(find.text('2027 – Zugang am 20.01.2027').hitTestable(), findsOneWidget);
      expect(find.textContaining('gelöscht'), findsNothing);
      await tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));
      expect(find.text('2 Belege für 2027 angelegt.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ist inzwischen eine spätere Fassung festgehalten, sagt es der Dialog',
        (tester) async {
      final db = await starte(tester);
      final repo = NebenkostenRepository(db);
      await tippe(tester, find.text('Ersetzen …'));
      expect(find.text('§ 35a-Beträge ersetzen'), findsOneWidget);
      await schreibe(tester, () => repo.legeBerichtigungAn(2));
      await schreibe(
        tester,
        () => repo.halteParagraf35aFest(
          eckdatenId: 3,
          steuerjahr: 2027,
          betraege: const [(art: Paragraf35a.handwerker, betrag: 30)],
          am: tag(2027, 2, 1),
          ersetzen: true,
        ),
      );
      final belege = await festgehalteneBelege(tester, db);
      final davor = await gehalten(tester, db);
      expect(davor, {1: null, 2: null, 3: tag(2027, 2, 1)});

      await tippe(tester, find.widgetWithText(FilledButton, 'Ersetzen'));
      expect(find.text('§ 35a-Beträge ersetzen'), findsOneWidget);
      expect(baender(tester).last, (
        StatusTyp.kritisch,
        'Eine andere Fassung dieser Abrechnung ist inzwischen festgehalten. Schließ den Dialog '
            'und öffne ihn neu.',
      ));
      expect(await festgehalteneBelege(tester, db), belege);
      expect(belege.single.betrag, 30);
      expect(await gehalten(tester, db), davor);
      await beendeApp(tester);
    });

    testWidgets('die ersetzte lässt sich noch lösen; danach zählt sie nirgends', (tester) async {
      final db = await starte(tester);
      waehleAbrechnung(tester, 1);
      await tester.pumpAndSettle();
      await tippe(tester, find.text('Festhalten lösen'));
      expect(
        find.text('Die App löscht 2 Belege dieser Abrechnung aus dem Modul Steuer. Danach zählen '
            'sie in keinem Steuerjahr.'),
        findsOneWidget,
      );
      await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect(await festgehalteneBelege(tester, db), isEmpty);
      expect(
        find.text('Es zählen die Beträge der berichtigten Abrechnung.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });
  });
}

/// Die Bänder auf der Karte „§ 35a“.
List<(StatusTyp, String)> _band35a(WidgetTester tester) => [
      for (final teil in karte(tester, '§ 35a').fuss)
        if (teil is Hinweisband) (teil.typ, teil.text.replaceAll('§\u00A0', '§ ')),
    ];
