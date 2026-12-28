import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenbegriffe.dart' show Paragraf35a;
import 'package:finanzplanung/ui/widgets/angabenkarte.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/infozeichen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zaehler/abrechnungskarten.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'abrechnungen_daten.dart';
import 'kostenarten_daten.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';

typedef _Aenderung = NebenkosteneckdatenCompanion;
typedef _Laden = Future<void> Function(AppDatenbank db, {_Aenderung mehr});

/// Öffnet das Beispiel aus [laden] mit [mehr] am Tag [am], sonst am 03.12.2026.
Future<AppDatenbank> _oeffne(
  WidgetTester tester,
  _Laden laden, {
  _Aenderung mehr = const _Aenderung(),
  DateTime? am,
  Future<void> Function(AppDatenbank db)? dazu,
}) async {
  final db = await starteApp(
    tester,
    uhr: () => am ?? testUhrzeit,
    vorbereiten: (db) async {
      await laden(db, mehr: mehr);
      await dazu?.call(db);
    },
  );
  await oeffneNebenkosten(tester);
  return db;
}

Angabe _angabe(WidgetTester tester, String titel, String bezeichnung) => karte(tester, titel)
    .angaben
    .singleWhere((a) => a.bezeichnung.replaceAll('\u00A0', ' ') == bezeichnung);

/// Was die Karte [titel] unter ihren Zeilen sagt.
List<String> _fuss(WidgetTester tester, String titel) => [
      for (final text in tester.widgetList<Text>(find.descendant(
        of: find.byWidget(karte(tester, titel)),
        matching: find.byType(Text),
      )))
        (text.data ?? '').replaceAll('\u00A0', ' '),
    ].where((t) => t.endsWith('.')).toList();

/// Die Kennzeichen der Karte „Ergebnis“ mit ihrer Zeile.
List<(String, (StatusTyp, String))> _zaehlt(WidgetTester tester) => [
      for (final a in karte(tester, 'Ergebnis').angaben)
        if (a.kennzeichen case final k?) (a.bezeichnung, k),
    ];

/// Alles, was auf den Karten und in ihren Tooltips steht.
String _alles(WidgetTester tester) => [
      for (final t in tester.widgetList<Text>(
        find.descendant(of: find.byType(EineAbrechnung), matching: find.byType(Text)),
      ))
        t.data ?? '',
      for (final t in tester.widgetList<Tooltip>(
        find.descendant(of: find.byType(EineAbrechnung), matching: find.byType(Tooltip)),
      ))
        t.message ?? '',
      for (final i in tester.widgetList<Infozeichen>(find.byType(Infozeichen))) i.text,
    ].join('\n');

const _neutral = StatusTyp.neutral;
const _hgOhneBeschluss = _Aenderung(beschlussAm: Value(null));

void main() {
  group('Beträge mit Wort', () {
    for (final (betrag, miete, hausgeld) in [
      (84.2, 'Guthaben 84,20 €', 'Überdeckung 84,20 €'),
      (-120.0, 'Nachzahlung 120,00 €', 'Nachschuss 120,00 €'),
      (0.0, 'ausgeglichen', 'ausgeglichen'),
      (-0.004, 'ausgeglichen', 'ausgeglichen'),
      (-0.01, 'Nachzahlung 0,01 €', 'Nachschuss 0,01 €'),
    ]) {
      testWidgets('$betrag', (tester) async {
        for (final (_Laden laden, wort) in [(ladeMietwohnung, miete), (ladeHausgeld, hausgeld)]) {
          await _oeffne(tester, laden, mehr: _Aenderung(ergebnisLautAbrechnung: Value(betrag)));
          expect(
            _angabe(tester, 'Ergebnis', 'Laut Abrechnung').wert.replaceAll('\u00A0', ' '),
            wort,
          );
          await beendeApp(tester);
        }
      });
    }
  });

  group('Miete', () {
    testWidgets('mit Betrag laut Abrechnung', (tester) async {
      await _oeffne(tester, ladeMietwohnung);
      expect(kartenzeilen(tester, 'Abrechnung & Eckdaten'), [
        ('Nutzung', 'Gemietet'),
        ('Art', 'Betriebs- und Heizkosten zusammen'),
        ('Zeitraum', '01.01.2025 – 31.12.2025'),
        ('Datum der Abrechnung', '08.10.2026'),
        ('Muss zugehen bis', '31.12.2026'),
        ('Abrechnung erhalten am', '15.10.2026 · innerhalb der gerechneten Frist'),
        ('Einwendungen beim Vermieter bis', '15.10.2027'),
        ('Wohnfläche', '78,5\u00A0m² von 640\u00A0m²'),
        ('Personen', '2 von 19'),
        ('Wohneinheiten im Haus', '8'),
        ('Vergleichswert pro m² und Monat', euro(2.5)),
      ]);
      expect(kartenzeilen(tester, 'Ergebnis'), [
        ('Laut Abrechnung', 'Nachzahlung ${euro(317.61)}'),
        ('Nachgerechnet', 'Nachzahlung ${euro(281.81)}'),
        ('Unterschied', euro(35.8)),
        ('Ohne Herausrechnen', 'Nachzahlung ${euro(544.31)}'),
        ('Vereinbarte Vorauszahlungen', euro(1920)),
        ('Kosten (dein Anteil)', euro(2464.31)),
        ('Davon herausgerechnet', euro(262.5)),
        ('Kosten pro m² und Monat', '${euro(2.34)} · im Rahmen'),
        ('Offen seit (Anhalt)', '15.10.2026'),
      ]);
      expect(_zaehlt(tester), [('Laut Abrechnung', (_neutral, 'zählt'))]);
      expect(kartenzeilen(tester, '§ 35a'), [
        ('Haushaltsnahe Dienstleistungen', euro(314)),
        ('Handwerkerleistungen', euro(64.04)),
        ('Steuerjahr', '2026 · Zugang am 15.10.2026'),
        ('Rechnerische Ermäßigung, ohne Höchstbetrag', euro(75.61)),
      ]);
      expect(
        _angabe(tester, 'Abrechnung & Eckdaten', 'Einwendungen beim Vermieter bis').klein,
        'Rechnerisch ermittelt, ohne Gewähr.',
      );
      await beendeApp(tester);
    });

    testWidgets('ohne Betrag laut Abrechnung und mit weniger angerechnet', (tester) async {
      await _oeffne(
        tester,
        ladeMietwohnung,
        mehr: const _Aenderung(ergebnisLautAbrechnung: Value(null)),
      );
      expect(kartenzeilen(tester, 'Ergebnis').take(3), [
        ('Nachgerechnet', 'Nachzahlung ${euro(281.81)}'),
        ('Ohne Herausrechnen', 'Nachzahlung ${euro(544.31)}'),
        ('Vereinbarte Vorauszahlungen', euro(1920)),
      ]);
      expect(_zaehlt(tester), [('Nachgerechnet', (_neutral, 'zählt'))]);
      expect(find.text('Betrag laut Abrechnung noch nicht eingetragen'), findsOneWidget);
      expect(zeilen(tester).keys.where((z) => z.startsWith('Offen')), isEmpty);
      await tippe(tester, find.widgetWithText(TextButton, 'Eintragen'));
      expect(find.byType(Dialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await beendeApp(tester);

      await _oeffne(
        tester,
        ladeMietwohnung,
        mehr: const _Aenderung(vorauszahlungAngerechnet: Value(1820)),
      );
      expect(kartenzeilen(tester, 'Ergebnis').skip(1).take(6), [
        ('Nachgerechnet', 'Nachzahlung ${euro(381.81)}'),
        ('Unterschied', euro(64.2)),
        ('Ohne Herausrechnen', 'Nachzahlung ${euro(644.31)}'),
        ('Vereinbarte Vorauszahlungen', euro(1920)),
        ('Laut Abrechnung angerechnet', euro(1820)),
        ('Rückstand', euro(100)),
      ]);
      expect(_angabe(tester, 'Ergebnis', 'Rückstand').klein, 'nicht im Ergebnis');
      await beendeApp(tester);
    });

    testWidgets('nur mit dem Betrag laut Abrechnung stehen keine Kosten da', (tester) async {
      await _oeffne(
        tester,
        ladeMietwohnung,
        dazu: (db) => db.delete(db.nebenkostenpositionen).go(),
      );
      expect(kartenzeilen(tester, 'Ergebnis'), [
        ('Laut Abrechnung', 'Nachzahlung ${euro(317.61)}'),
        ('Vereinbarte Vorauszahlungen', euro(1920)),
        ('Offen seit (Anhalt)', '15.10.2026'),
      ]);
      expect(
        find.text('Keine Kostenarten eingetragen. Es zählt der Betrag laut Abrechnung.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    for (final (erhalten, werktag) in [
      (tag(2026, 12, 25), 'Montag, 27.12.2027'),
      (tag(2027, 12, 31), 'Dienstag, 02.01.2029'),
      (tag(2027, 6, 15), null),
    ]) {
      testWidgets('Frist ab ${datumText(erhalten)}: ${werktag ?? 'Werktag'}', (tester) async {
        await _oeffne(tester, ladeMietwohnung, mehr: _Aenderung(erhaltenAm: Value(erhalten)));
        final klein =
            _angabe(tester, 'Abrechnung & Eckdaten', 'Einwendungen beim Vermieter bis').klein;
        expect(
          klein,
          [
            if (werktag != null) 'kann sich auf $werktag verschieben',
            'Rechnerisch ermittelt, ohne Gewähr.',
          ].join('\n'),
        );
        await beendeApp(tester);
      });
    }

    testWidgets('das Infozeichen an der Art steht nur bei beidem zusammen', (tester) async {
      for (final (_Laden laden, art, mitInfo) in [
        (ladeMietwohnung, 'beides', true),
        (ladeMietwohnung, 'betriebskosten', false),
        (ladeMietwohnung, 'heizkosten', false),
        (ladeHausgeld, 'hausgeld', false),
        (ladeHauskosten, null, false),
      ]) {
        await _oeffne(tester, laden, mehr: _Aenderung(art: Value(art)));
        expect(
          _angabe(tester, 'Abrechnung & Eckdaten', 'Art').info,
          mitInfo ? isNotNull : isNull,
          reason: art,
        );
        await beendeApp(tester);
      }
    });
  });

  group('Hausgeld', () {
    final am = DateTime(2027, 6, 1, 8);

    testWidgets('mit Beschluss und halbem Anteil', (tester) async {
      await _oeffne(tester, ladeHausgeld, am: am);
      expect(kartenzeilen(tester, 'Abrechnung & Eckdaten'), [
        ('Nutzung', 'Eigentumswohnung'),
        ('Art', 'Hausgeldabrechnung'),
        ('Zeitraum', '01.01.2026 – 31.12.2026'),
        ('Abrechnung erhalten am', '28.04.2027'),
        ('Beschluss am', '20.05.2027'),
        ('Klage bis', 'Montag, 21.06.2027'),
        ('Begründung bis', 'Dienstag, 20.07.2027'),
        ('Wohnfläche', '78\u00A0m² von 960\u00A0m²'),
        ('Personen', '2 von 24'),
        ('Wohneinheiten im Haus', '12'),
        ('Miteigentumsanteile', '87 von 1.000'),
        ('Unser Anteil am Eigentum', '½'),
        ('Vergleichswert pro m² und Monat', euro(3.5)),
      ]);
      expect(kartenzeilen(tester, 'Ergebnis'), [
        ('Laut Abrechnung', 'Nachschuss ${euro(210)}'),
        ('Dein Teil (½)', 'Nachschuss ${euro(105)}'),
        ('Nachgerechnet', 'Nachschuss ${euro(210)}'),
        ('Kostenanteil', euro(3210)),
        ('Zuführung zur Erhaltungsrücklage', euro(600)),
        ('Beschlossene Vorschüsse', euro(3600)),
        ('Rückstand', euro(300)),
        ('Kosten pro m² und Monat', '${euro(3.43)} · im Rahmen'),
        ('Fällig', 'kein Tag eingetragen'),
      ]);
      expect(_zaehlt(tester), [('Dein Teil (½)', (_neutral, 'zählt'))]);
      expect(kartenzeilen(tester, '§ 35a').first, (
        'Selbst getragen: Haushaltsnahe Dienstleistungen',
        euro(261),
      ));
      expect(
        [for (final (_, text) in baender(tester)) text],
        ['Vorbelegt mit eurem Anteil. Trag ein, was ihr selbst bezahlt habt.'],
      );
      await beendeApp(tester);
    });

    testWidgets('ohne Beschluss zählt es vorläufig', (tester) async {
      await _oeffne(tester, ladeHausgeld, am: am, mehr: _hgOhneBeschluss);
      expect(_zaehlt(tester), [('Dein Teil (½)', (_neutral, 'zählt vorläufig'))]);
      expect(zeilen(tester)['Beschluss am'], 'Noch kein Beschluss eingetragen');
      expect(zeilen(tester).keys, isNot(contains('Klage bis')));
      expect(zeilen(tester).keys, isNot(contains('Fällig')));
      await tippe(tester, find.widgetWithText(TextButton, 'Beschluss eintragen'));
      expect(find.byType(Dialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await beendeApp(tester);
    });

    testWidgets('ohne Beitrag zur Rücklage sagt es ein Band', (tester) async {
      await _oeffne(
        tester,
        ladeHausgeld,
        am: am,
        mehr: const _Aenderung(vorauszahlungRuecklage: Value(null)),
      );
      expect(zeilen(tester)['Zuführung zur Erhaltungsrücklage'], 'noch nicht eingetragen');
      expect(baender(tester).first, (
        StatusTyp.info,
        'Der Beitrag zur Erhaltungsrücklage fehlt noch. Ist er in den Vorschüssen enthalten, '
            'stimmt der nachgerechnete Wert nicht.',
      ));
      await beendeApp(tester);
    });

    testWidgets('wer mehr gezahlt hat, hat keinen Rückstand', (tester) async {
      await _oeffne(
        tester,
        ladeHausgeld,
        am: am,
        mehr: const _Aenderung(vorauszahlungAngerechnet: Value(3700)),
      );
      expect(zeilen(tester)['Rückstand'], 'keiner');
      await beendeApp(tester);
    });

    testWidgets('eine Kostenart aus der Rücklage steht unter der Summe und öffnet sich selbst',
        (tester) async {
      await _oeffne(tester, ladeHausgeld, am: am);
      final summe = tester.getTopLeft(find.text('5 Positionen')).dy;
      expect(tester.getTopLeft(find.text('Dachreparatur')).dy, greaterThan(summe));
      final tabelle = find.byType(Datentabelle);
      for (final text in ['Kostenanteil', euro(25122), euro(3210)]) {
        expect(find.descendant(of: tabelle, matching: find.text(text)), findsOneWidget);
      }
      expect(
        find.text('87 von 1.000 Anteilen · aus der Rücklage bezahlt'),
        findsOneWidget,
      );
      await tippe(tester, find.descendant(of: tabelle, matching: find.text('Kostenanteil')));
      expect(find.byType(Dialog), findsNothing);
      for (final art in ['Dachreparatur', 'Allgemeinstrom']) {
        await tippe(tester, find.text(art));
        expect(
          tester.widget<TextFormField>(eingabefeld('Kostenart')).controller!.text,
          art,
        );
        await tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      }
      await beendeApp(tester);
    });
  });

  group('eigenes Haus', () {
    testWidgets('ohne Vorauszahlung sind es Kosten und kein Ergebnis', (tester) async {
      await _oeffne(tester, ladeHauskosten);
      expect(kartenzeilen(tester, 'Ergebnis'), [
        ('Kosten', euro(3000)),
        ('Kosten pro m² und Monat', euro(1.79)),
      ]);
      expect(_zaehlt(tester), isEmpty);
      expect(kartenzeilen(tester, 'Abrechnung & Eckdaten').take(4), [
        ('Nutzung', 'Eigenes Haus'),
        ('Art', 'Kostenübersicht'),
        ('Zeitraum', '01.01.2026 – 31.12.2026'),
        ('Wohnfläche', '140\u00A0m² von 140\u00A0m²'),
      ]);
      expect(zeilen(tester)['Steuerjahr'], '2026 · eingetragen: 02.11.2026');
      expect(find.text('Einwendung festhalten …'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('mit halbem Anteil', (tester) async {
      const halb = _Aenderung(quote: Value(0.5), mitQuote: Value(true));
      await _oeffne(tester, ladeHauskosten, mehr: halb);
      expect(kartenzeilen(tester, 'Ergebnis').take(2), [
        ('Kosten', euro(3000)),
        ('Dein Teil (½)', euro(1500)),
      ]);
      expect(_zaehlt(tester), [('Dein Teil (½)', (_neutral, 'zählt'))]);
      expect(_alles(tester), isNot(contains('Nachzahlung')));
      expect(_alles(tester), isNot(contains('dein Anteil')));
      await beendeApp(tester);

      await _oeffne(
        tester,
        ladeHauskosten,
        mehr: halb.copyWith(vorauszahlungSumme: const Value(2400)),
      );
      expect(kartenzeilen(tester, 'Ergebnis').take(4), [
        ('Nachgerechnet', 'Nachzahlung ${euro(600)}'),
        ('Dein Teil (½)', 'Nachzahlung ${euro(300)}'),
        ('Vorauszahlungen', euro(2400)),
        ('Kosten', euro(3000)),
      ]);
      expect(_zaehlt(tester), [('Dein Teil (½)', (_neutral, 'zählt'))]);
      await beendeApp(tester);
    });
  });

  group('ein unvollständiger Schlüssel', () {
    const satz = 'Ein Schlüssel ist unvollständig. Bis du ihn ergänzt, zählt das nachgerechnete '
        'Ergebnis nicht.';
    const ohneBetrag = _Aenderung(ergebnisLautAbrechnung: Value(null));

    Future<void> ohneWerte(AppDatenbank db) =>
        (db.update(db.nebenkostenpositionen)..where((p) => p.kostenart.equals('Grundsteuer')))
            .write(const NebenkostenpositionenCompanion(schluessel: Value('Eigener Schlüssel')));

    testWidgets('bei der Miete: das nachgerechnete Ergebnis zählt nicht', (tester) async {
      await _oeffne(tester, ladeMietwohnung, mehr: ohneBetrag, dazu: ohneWerte);
      expect(kartenzeilen(tester, 'Ergebnis'), [
        ('Nachgerechnet', 'Guthaben ${euro(110.69)}'),
        ('Ohne Herausrechnen', 'Nachzahlung ${euro(151.81)}'),
        ('Vereinbarte Vorauszahlungen', euro(1920)),
        ('Kosten (dein Anteil)', euro(2071.81)),
        ('Davon herausgerechnet', euro(262.5)),
      ]);
      expect(_angabe(tester, 'Ergebnis', 'Nachgerechnet').klein, satz);
      expect(_zaehlt(tester), isEmpty);
      await beendeApp(tester);

      // Der Betrag laut Abrechnung zählt auch dann.
      await _oeffne(tester, ladeMietwohnung, dazu: ohneWerte);
      expect(kartenzeilen(tester, 'Ergebnis').take(3), [
        ('Laut Abrechnung', 'Nachzahlung ${euro(317.61)}'),
        ('Nachgerechnet', 'Guthaben ${euro(110.69)}'),
        ('Ohne Herausrechnen', 'Nachzahlung ${euro(151.81)}'),
      ]);
      expect(_zaehlt(tester), [('Laut Abrechnung', (_neutral, 'zählt'))]);
      await beendeApp(tester);
    });

    testWidgets('beim Hausgeld: ohne Miteigentumsanteile auch kein „Dein Teil“', (tester) async {
      await _oeffne(
        tester,
        ladeHausgeld,
        mehr: ohneBetrag.copyWith(meaEigen: const Value(null), meaGesamt: const Value(null)),
      );
      expect(kartenzeilen(tester, 'Ergebnis'), [
        ('Nachgerechnet', 'Überdeckung ${euro(1878)}'),
        ('Kostenanteil', euro(1122)),
        ('Zuführung zur Erhaltungsrücklage', euro(600)),
        ('Beschlossene Vorschüsse', euro(3600)),
        ('Rückstand', euro(300)),
      ]);
      expect(_angabe(tester, 'Ergebnis', 'Nachgerechnet').klein, satz);
      expect(_zaehlt(tester), isEmpty);
      expect(zeilen(tester)['Miteigentumsanteile'], 'noch nicht eingetragen');
      await beendeApp(tester);
    });
  });

  group('Zugang nach Ablauf', () {
    final spaet = tag(2027, 2, 15);
    const nachAblauf = ' · nach Ablauf der gerechneten Frist';

    testWidgets('nennt, was über den Vorauszahlungen liegt', (tester) async {
      await _oeffne(
        tester,
        ladeMietwohnung,
        mehr: _Aenderung(erhaltenAm: Value(spaet), ergebnisLautAbrechnung: const Value(-300)),
      );
      expect(zeilen(tester)['Abrechnung erhalten am'], '15.02.2027$nachAblauf');
      expect(baender(tester).single.$1, StatusTyp.warnung);
      expect(baender(tester).single.$2, contains(euro(300)));
      await beendeApp(tester);
    });

    for (final (vorher, jetzt, unterschied) in [
      (300.0, 100.0, 200.0),
      (-120.0, -300.0, 180.0),
      (-300.0, -120.0, null),
      (null, -300.0, 300.0),
    ]) {
      testWidgets('Berichtigung von $vorher auf $jetzt: ${unterschied ?? 'nichts'}',
          (tester) async {
        await _oeffne(
          tester,
          ladeMietwohnung,
          mehr: _Aenderung(ergebnisLautAbrechnung: Value(vorher)),
          dazu: (db) async {
            final id = await NebenkostenRepository(db).legeBerichtigungAn(1);
            await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).write(
              _Aenderung(erhaltenAm: Value(spaet), ergebnisLautAbrechnung: Value(jetzt)),
            );
          },
        );
        expect(
          zeilen(tester)['Abrechnung erhalten am'],
          '15.02.2027${unterschied == null ? '' : nachAblauf}',
        );
        expect(zeilen(tester)['Berichtigt'], 'die Abrechnung vom 08.10.2026');
        final warnungen = [
          for (final (typ, text) in baender(tester))
            if (typ == StatusTyp.warnung) text,
        ];
        expect(
          warnungen,
          unterschied == null ? isEmpty : [contains(euro(unterschied))],
        );

        // Die ersetzte zählt nicht mehr.
        waehleAbrechnung(tester, 1);
        await tester.pumpAndSettle();
        expect(zeilen(tester)['Ersetzt durch'], isNotNull);
        expect(_zaehlt(tester), isEmpty);
        await beendeApp(tester);
      });
    }
  });

  group('Zahlung', () {
    Future<List<(String, String)>> zeile(
      WidgetTester tester,
      _Laden laden,
      _Aenderung mehr, {
      DateTime? am,
    }) async {
      await _oeffne(tester, laden, mehr: mehr, am: am ?? DateTime(2027, 6, 1, 8));
      final gezeigt = [
        for (final z in kartenzeilen(tester, 'Ergebnis'))
          if (RegExp('^(Zu zahlen|Offen|Guthaben|Fällig|Bezahlt|Gutgeschrieben)').hasMatch(z.$1))
            z,
      ];
      await beendeApp(tester);
      return gezeigt;
    }

    testWidgets('das Zahlungsziel ist erst am Tag danach überschritten', (tester) async {
      final ziel = _Aenderung(zahlungsziel: Value(tag(2027, 7, 15)));
      expect(
        await zeile(tester, ladeMietwohnung, ziel, am: DateTime(2027, 7, 15, 8)),
        [('Zu zahlen bis', '15.07.2027')],
      );
      expect(
        await zeile(tester, ladeMietwohnung, ziel, am: DateTime(2027, 7, 16, 8)),
        [('Zu zahlen bis', '15.07.2027 · noch offen')],
      );
    });

    testWidgets('bezahlt, gutgeschrieben oder ohne Ergebnis', (tester) async {
      final beglichen = Value(tag(2027, 3, 1));
      expect(
        await zeile(tester, ladeMietwohnung, _Aenderung(beglichenAm: beglichen)),
        [('Bezahlt am', '01.03.2027')],
      );
      expect(
        await zeile(
          tester,
          ladeMietwohnung,
          _Aenderung(beglichenAm: beglichen, ergebnisLautAbrechnung: const Value(50)),
        ),
        [('Gutgeschrieben am', '01.03.2027')],
      );
      expect(
        await zeile(
          tester,
          ladeMietwohnung,
          _Aenderung(beglichenAm: beglichen, ergebnisLautAbrechnung: const Value(0)),
        ),
        [('Bezahlt oder gutgeschrieben am', '01.03.2027')],
      );
    });

    testWidgets('beim Hausgeld gibt es ohne Beschluss nichts zu zahlen', (tester) async {
      expect(
        await zeile(
          tester,
          ladeHausgeld,
          _hgOhneBeschluss.copyWith(zahlungsziel: Value(tag(2027, 7, 15))),
        ),
        isEmpty,
      );
      final mitBeschluss = await zeile(
        tester,
        ladeHausgeld,
        _Aenderung(faelligLautBeschluss: Value(tag(2027, 7, 15))),
      );
      expect(mitBeschluss.single.$2, contains('15.07.2027'));
    });
  });

  group('Prüfung', () {
    const abgelaufen = 'Die Frist ist nach dieser Rechnung abgelaufen. Ausnahmen sind möglich.';

    testWidgets('offen, mit Einwendung und abgeschlossen', (tester) async {
      await _oeffne(tester, ladeMietwohnung);
      expect(kartenzeilen(tester, 'Prüfung'), [
        ('Stand', 'Noch nicht abgeschlossen'),
        ('Einwendungen beim Vermieter bis', '15.10.2027'),
      ]);
      expect(find.text('Einwendung festhalten …'), findsOneWidget);
      await beendeApp(tester);

      final einwendung = _Aenderung(
        einwendungAm: Value(tag(2026, 11, 2)),
        einwendungNotiz: const Value('Der Beleg zur Heizung fehlt.'),
        einsichtVerlangtAm: Value(tag(2026, 11, 3)),
        einsichtGenommenAm: Value(tag(2026, 11, 20)),
      );
      await _oeffne(tester, ladeMietwohnung, mehr: einwendung);
      expect(kartenzeilen(tester, 'Prüfung'), [
        ('Stand', 'Einwendung erhoben am 02.11.2026'),
        ('Notiz', 'Der Beleg zur Heizung fehlt.'),
        ('Einwendungen beim Vermieter bis', '15.10.2027'),
        ('Einsicht verlangt am', '03.11.2026'),
        ('Einsicht genommen am', '20.11.2026'),
      ]);
      expect(find.text('Einwendung ändern …'), findsOneWidget);
      await beendeApp(tester);

      await _oeffne(
        tester,
        ladeMietwohnung,
        mehr: einwendung.copyWith(
          erledigtAm: Value(tag(2026, 12, 1)),
          erledigtNotiz: const Value('Beleg nachgereicht.'),
        ),
      );
      expect(kartenzeilen(tester, 'Prüfung'), [
        ('Stand', 'Abgeschlossen am 01.12.2026'),
        ('Notiz', 'Beleg nachgereicht.'),
        ('Einwendung erhoben am', '02.11.2026'),
        ('Notiz zur Einwendung', 'Der Beleg zur Heizung fehlt.'),
        ('Einsicht verlangt am', '03.11.2026'),
        ('Einsicht genommen am', '20.11.2026'),
      ]);
      expect(find.text('Wieder öffnen'), findsOneWidget);
      expect(find.text('Prüfung abschließen …'), findsNothing);
      await beendeApp(tester);
    });

    for (final (am, vorbei) in [
      (DateTime(2027, 12, 27, 8), false),
      (DateTime(2027, 12, 28, 8), true),
    ]) {
      testWidgets('Frist am Wochenende, am ${datumText(am)}: ${vorbei ? 'vorbei' : 'offen'}',
          (tester) async {
        await _oeffne(
          tester,
          ladeMietwohnung,
          am: am,
          mehr: _Aenderung(erhaltenAm: Value(tag(2026, 12, 25))),
        );
        expect(_angabe(tester, 'Prüfung', 'Stand').klein, vorbei ? abgelaufen : null);
        await beendeApp(tester);
      });
    }

    testWidgets('beim Hausgeld bis zur Klagefrist', (tester) async {
      await _oeffne(tester, ladeHausgeld, am: DateTime(2027, 6, 1, 8));
      expect(kartenzeilen(tester, 'Prüfung'), [
        ('Stand', 'Noch nicht abgeschlossen'),
        ('Klage bis', 'Montag, 21.06.2027'),
      ]);
      await beendeApp(tester);
      await _oeffne(tester, ladeHausgeld, am: DateTime(2027, 6, 22, 8));
      expect(kartenzeilen(tester, 'Prüfung'), [('Stand', 'Noch nicht abgeschlossen')]);
      expect(
        _angabe(tester, 'Abrechnung & Eckdaten', 'Klage bis').klein,
        startsWith('Die Frist ist nach dieser Rechnung abgelaufen.'),
      );
      await beendeApp(tester);
    });

    testWidgets('ein abgehakter Termin steht vor der abgelaufenen Frist', (tester) async {
      Future<void> hakeAb(AppDatenbank db) =>
          db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
                art: 'einwendungsfrist',
                anlass: const Value('2027-10-15'),
                erledigtAm: tag(2026, 11, 2),
                bezeichnung: 'Einwendungsfrist Nebenkostenabrechnung',
                bereich: 'Nebenkosten',
              ));
      for (final (am, klein) in [
        (DateTime(2027, 10, 15, 8), 'Der Termin ist abgehakt.'),
        (DateTime(2027, 10, 18, 8), 'Der Termin ist abgehakt.\n$abgelaufen'),
      ]) {
        await _oeffne(tester, ladeMietwohnung, am: am, dazu: hakeAb);
        expect(_angabe(tester, 'Prüfung', 'Stand').klein, klein);
        await beendeApp(tester);
      }
    });
  });

  group('§ 35a', () {
    testWidgets('nicht selbst bewohnt, auch ohne Zugang', (tester) async {
      Future<void> vermietet(AppDatenbank db) =>
          db.update(db.objekte).write(const ObjekteCompanion(selbstBewohnt: Value(false)));
      const miete = 'Für diese Wohnung hält die App nichts nach § 35a fest, weil ihr dort nicht '
          'selbst wohnt.';
      for (final mehr in [const _Aenderung(), ohneZugang]) {
        await _oeffne(tester, ladeMietwohnung, mehr: mehr, dazu: vermietet);
        expect(_fuss(tester, '§ 35a'), [miete]);
        expect(karte(tester, '§ 35a').kopfaktion, isNull);
        expect(kartenzeilen(tester, '§ 35a'), hasLength(2));
        await beendeApp(tester);
      }
      await _oeffne(tester, ladeHausgeld, dazu: vermietet);
      expect(_fuss(tester, '§ 35a'), ['$miete Miteigentum allein reicht dafür nicht.']);
      await beendeApp(tester);
    });

    testWidgets('ohne Datum zählt es nirgends', (tester) async {
      for (final (_Laden laden, mehr, datum) in [
        (ladeMietwohnung, ohneZugang, 'Abrechnung erhalten am'),
        (ladeHausgeld, _hgOhneBeschluss, 'Beschluss am'),
        (ladeHauskosten, ohneZugang, 'Abrechnung erhalten am'),
      ]) {
        await _oeffne(tester, laden, mehr: mehr);
        expect(baender(tester), contains((
          StatusTyp.warnung,
          'Ohne „$datum“ zählen die § 35a-Beträge in keinem Steuerjahr. Trag das Datum in den '
              'Eckdaten ein oder halte die Beträge für ein Jahr fest.',
        )));
        expect(find.widgetWithText(OutlinedButton, '§ 35a festhalten'), findsOneWidget);
        expect(zeilen(tester).keys, isNot(contains('Steuerjahr')));
        await beendeApp(tester);
      }
    });

    testWidgets('fehlt der Satz einer Art mit Betrag, steht er statt der Ermäßigung da',
        (tester) async {
      const zeile = 'Rechnerische Ermäßigung, ohne Höchstbetrag';
      const fehlt = 'Der Satz für Handwerkerleistungen 2026 fehlt.';
      Future<void> ohneSatz(AppDatenbank db) =>
          (db.delete(db.parameterwerte)..where((p) => p.schluessel.equals('P_HWQuote'))).go();
      await _oeffne(tester, ladeMietwohnung, dazu: ohneSatz);
      expect(_fuss(tester, '§ 35a'), [fehlt]);
      expect(zeilen(tester).keys, isNot(contains(zeile)));
      await beendeApp(tester);

      // Ohne Handwerkerbetrag braucht es seinen Satz nicht.
      await _oeffne(tester, ladeMietwohnung, dazu: (db) async {
        await ohneSatz(db);
        await (db.delete(db.nebenkostenpositionen)
              ..where((p) => p.kostenart.equals('Schornsteinfeger')))
            .go();
      });
      expect(_fuss(tester, '§ 35a'), isEmpty);
      expect(zeilen(tester)[zeile], euro(62.8));
      expect(_angabe(tester, '§ 35a', zeile).kennzeichen, isNull);
      await beendeApp(tester);
    });

    testWidgets('mit noch nicht beschlossenem Satz ist die Ermäßigung vorläufig', (tester) async {
      await _oeffne(
        tester,
        ladeMietwohnung,
        mehr: _Aenderung(erhaltenAm: Value(tag(2027, 1, 15))),
        am: DateTime(2027, 2, 1, 8),
      );
      final ermaessigung =
          _angabe(tester, '§ 35a', 'Rechnerische Ermäßigung, ohne Höchstbetrag');
      expect(ermaessigung.wert, euro(72.41));
      expect(ermaessigung.kennzeichen, (_neutral, 'vorläufig'));
      await beendeApp(tester);
    });

    testWidgets('selbst Getragenes bleibt ungeteilt stehen', (tester) async {
      await _oeffne(
        tester,
        ladeHausgeld,
        mehr: const _Aenderung(
          paragraf35aGetragenHandwerker: Value(300),
          paragraf35aGetragenHaushaltsnah: Value(0),
        ),
      );
      expect(kartenzeilen(tester, '§ 35a').take(2), [
        ('Selbst getragen: Haushaltsnahe Dienstleistungen', euro(0)),
        ('Selbst getragen: Handwerkerleistungen', euro(300)),
      ]);
      expect(find.textContaining('Vorbelegt mit eurem Anteil.'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Berichtigung ohne Beträge und Kette aus drei Fassungen', (tester) async {
      final db = await starteApp(tester, uhr: () => DateTime(2027, 12, 3, 8),
          vorbereiten: (db) async {
        final wohnung = await ersteWohnung(db);
        await trageAbrechnungEin(
          db, 1,
          wohnung: wohnung, jahr: 2026, laut: -300, zugang: tag(2027, 6, 15), handwerker: 90,
        );
        await trageAbrechnungEin(
          db, 2,
          wohnung: wohnung, jahr: 2026, laut: -200, zugang: tag(2027, 7, 15), berichtigt: 1,
          handwerker: 80,
        );
        await trageAbrechnungEin(
          db, 3,
          wohnung: wohnung, jahr: 2026, laut: -100, zugang: tag(2027, 8, 15), berichtigt: 2,
        );
        await NebenkostenRepository(db).halteParagraf35aFest(
          eckdatenId: 1,
          steuerjahr: 2027,
          betraege: const [(art: Paragraf35a.handwerker, betrag: 90)],
          am: tag(2027, 6, 20),
        );
      });
      await oeffneNebenkosten(tester);
      expect(baender(tester), contains((
        StatusTyp.info,
        'Die § 35a-Beträge der ursprünglichen Abrechnung sind für 2027 festgehalten und zählen '
            'weiter. Lösen kannst du sie dort.',
      )));
      expect(find.text('Ersetzen …'), findsNothing);

      await schreibe(tester, () => trageKostenartEin(
            db, 'Schornsteinfeger', 70,
            eckdaten: 3,
            mehr: const NebenkostenpositionenCompanion(
              art35a: Value('Handwerker'),
              anteil35a: Value(1),
            ),
          ));
      expect(find.text('Ersetzen …'), findsOneWidget);

      waehleAbrechnung(tester, 2);
      await tester.pumpAndSettle();
      expect(karte(tester, '§ 35a').kopfaktion, isNull);
      expect(
        _fuss(tester, '§ 35a'),
        ['Es zählen die Beträge der berichtigten Abrechnung.'],
      );
      waehleAbrechnung(tester, 1);
      await tester.pumpAndSettle();
      expect(find.text('Festhalten lösen'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  // Mit den Maßen von Windows: Woanders bekommen Knöpfe einen Rand für die Berührung.
  testWidgets(
    'Titel und erste Zeile zweier Karten nebeneinander stehen auf einer Höhe',
    (tester) async {
      double mitte(String karte, String text) => tester
          .getCenter(find.descendant(
            of: find.byWidgetPredicate((w) => w is Angabenkarte && w.titel == karte),
            matching: find.text(text),
          ))
          .dy;
      await _oeffne(tester, ladeMietwohnung);
      for (final ((links, zeileLinks), (rechts, zeileRechts)) in [
        (('Abrechnung & Eckdaten', 'Nutzung'), ('Ergebnis', 'Laut Abrechnung')),
        (('Prüfung', 'Stand'), ('§ 35a', 'Haushaltsnahe Dienstleistungen')),
      ]) {
        expect(mitte(links, links), closeTo(mitte(rechts, rechts), 0.01));
        expect(mitte(links, zeileLinks), closeTo(mitte(rechts, zeileRechts), 0.01));
      }
      await beendeApp(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('ohne Eckdaten, nur mit Kostenarten, zeichnen alle Karten', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMietwohnung(db);
      await db.delete(db.nebenkosteneckdaten).go();
    });
    await oeffneNebenkosten(tester);
    expect(tester.takeException(), isNull);
    expect(
      [for (final k in tester.widgetList<Angabenkarte>(find.byType(Angabenkarte))) k.titel],
      ['Abrechnung & Eckdaten', 'Ergebnis', 'Prüfung', '§ 35a'],
    );
    expect(zeilen(tester)['Zeitraum'], '–');
    await beendeApp(tester);
  });

  testWidgets('kein Text wertet oder verlangt etwas', (tester) async {
    final verboten = RegExp(
      'objekt|hauptwohnung|umlagefähig|fristgerecht|verspätet|empfehl|empfiehl|empfohlen|'
      'falsch|unzulässig|du musst|anspruch',
      caseSensitive: false,
    );
    for (final (_Laden laden, mehr) in <(_Laden, _Aenderung)>[
      (ladeMietwohnung, const _Aenderung()),
      (ladeMietwohnung, _Aenderung(erhaltenAm: Value(tag(2027, 2, 15)))),
      (ladeMietwohnung, ohneZugang),
      (ladeHausgeld, const _Aenderung()),
      (ladeHausgeld, _hgOhneBeschluss.copyWith(vorauszahlungRuecklage: const Value(null))),
      (ladeHauskosten, const _Aenderung()),
    ]) {
      await _oeffne(tester, laden, mehr: mehr);
      final texte = _alles(tester);
      expect(texte, contains('Gut zu wissen'));
      expect(verboten.allMatches(texte).map((m) => m[0]), isEmpty);
      await beendeApp(tester);
    }
  });

  group('die gehaltene Eingabetaste öffnet nicht noch einmal:', () {
    const ohneBetrag = _Aenderung(ergebnisLautAbrechnung: Value(null));
    for (final (laden, mehr, knopf) in <(_Laden, _Aenderung, String)>[
      (ladeMietwohnung, const _Aenderung(), 'Eckdaten ändern'),
      (ladeMietwohnung, ohneBetrag, 'Eintragen'),
      (ladeMietwohnung, const _Aenderung(), 'Einwendung festhalten …'),
      (ladeMietwohnung, const _Aenderung(), 'Prüfung abschließen …'),
      (ladeMietwohnung, const _Aenderung(), '§ 35a für 2026 festhalten'),
      (ladeMietwohnung, const _Aenderung(), 'Grundsteuer'),
      (ladeHausgeld, _hgOhneBeschluss, 'Beschluss eintragen'),
    ]) {
      testWidgets(knopf, (tester) async {
        await _oeffne(tester, laden, mehr: mehr);
        final ziel = find.text(knopf);
        await tester.ensureVisible(ziel);
        Focus.of(tester.element(ziel)).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        final zu = find.descendant(of: find.byType(Dialog), matching: find.text('Abbrechen'));
        Focus.of(tester.element(zu)).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(Focus.of(tester.element(ziel)).hasPrimaryFocus, isTrue);
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsNothing);
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        // Danach geht es wieder.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        await beendeApp(tester);
      });
    }
  });

  for (final (name, laden, mehr) in <(String, _Laden, _Aenderung)>[
    ('Miete', ladeMietwohnung, _Aenderung(erhaltenAm: Value(tag(2027, 2, 15)))),
    (
      'Hausgeld',
      ladeHausgeld,
      _hgOhneBeschluss.copyWith(vorauszahlungRuecklage: const Value(null)),
    ),
    ('eigenes Haus', ladeHauskosten, ohneZugang),
  ]) {
    testWidgets('$name: passt mit großer Schrift in 1100 × 700', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await starteApp(tester, vorbereiten: (db) => laden(db, mehr: mehr));
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await oeffneNebenkosten(tester);
      expect(tester.takeException(), isNull);
      final titel = tester.getRect(find.text('Abrechnung & Eckdaten'));
      final karte = tester.getRect(find.byType(EckdatenKarte));
      expect(titel.left, greaterThanOrEqualTo(karte.left));
      expect(titel.right, lessThanOrEqualTo(karte.right));
      for (final knopf in ['Eckdaten ändern', 'Prüfung abschließen …', '§ 35a festhalten']) {
        final ziel = find.widgetWithText(ButtonStyleButton, knopf);
        if (ziel.evaluate().isEmpty) continue;
        await tester.ensureVisible(ziel);
        await tester.pumpAndSettle();
        expect(find.text(knopf).hitTestable(), findsOneWidget, reason: knopf);
      }
      await beendeApp(tester);
    });
  }
}
