// „Eckdaten“ zeigt im offenen Dialog, was nach dem Speichern gilt: die Beträge nach
// § 35a, den Tag der Zahlung und beim ersten Zeitraum die Tage der Wohnung.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zaehler/nebenkostenabrechnung_dialoge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'kostenarten_daten.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';

typedef _Aenderung = NebenkosteneckdatenCompanion;

const _dienst = 'Dienstleistungen';
const _handwerk = 'Handwerkerleistungen';
const _nochOffen = _Aenderung(ergebnisLautAbrechnung: Value(null));
const _einAuszug = 'Ein- oder Auszug in diesem Zeitraum';

Finder _feld(String bezeichnung) => find.ancestor(
      of: find.text(bezeichnung, skipOffstage: false),
      matching: find.byType(TextFormField, skipOffstage: false),
    );

TextEditingController _controller(WidgetTester tester, String feld) =>
    tester.widget<TextFormField>(_feld(feld)).controller!;

String _inhalt(WidgetTester tester, String feld) => _controller(tester, feld).text;

/// Auch in einem zugeklappten Abschnitt.
String? _platzhalter(WidgetTester tester, String feld) => tester
    .widget<InputDecorator>(find.descendant(
      of: _feld(feld),
      matching: find.byType(InputDecorator, skipOffstage: false),
      skipOffstage: false,
    ))
    .decoration
    .hintText;

(String?, String?) _paragraf35a(WidgetTester tester) =>
    (_platzhalter(tester, _dienst), _platzhalter(tester, _handwerk));

Future<void> _schreibeIn(WidgetTester tester, String feld, String text) async {
  await tester.enterText(_feld(feld), text);
  await tester.pumpAndSettle();
}

Future<void> _speichere(WidgetTester tester) async {
  await tippe(tester, find.text('Speichern'));
  if (find.text('Nur Tage ändern').evaluate().isNotEmpty) {
    await tippe(tester, find.text('Nur Tage ändern'));
  }
  if (find.text('Trotzdem speichern').evaluate().isNotEmpty) {
    await tippe(tester, find.text('Trotzdem speichern'));
  }
  expect(find.byType(Dialog), findsNothing);
}

Future<void> _oeffne(WidgetTester tester, {Eckdatenstelle? stelle}) async {
  final element = tester.element(find.byType(NebenkostenBereich));
  unawaited(zeigeEckdaten(element, element as WidgetRef, 1, stelle: stelle));
  await tester.pumpAndSettle();
}

Future<AppDatenbank> _starte(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) vorbereiten, {
  DateTime? heute,
}) async {
  final db = await starteApp(
    tester,
    vorbereiten: vorbereiten,
    uhr: () => heute ?? DateTime(2027, 6, 1, 8),
  );
  await oeffneNebenkosten(tester);
  return db;
}

Nebenkostenergebnis _ergebnis(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)))
        .read(nebenkostenuebersichtProvider)
        .requireValue
        .lesbare
        .single
        .ergebnis;

/// Dienst- und Handwerkerleistungen, wie die Karte „§ 35a“ sie nennt.
(String?, String?) _karte35a(WidgetTester tester) {
  final alle = zeilen(tester);
  String? wert(String art) =>
      alle.entries.where((z) => z.key.endsWith(art)).singleOrNull?.value;
  return (wert('Haushaltsnahe Dienstleistungen'), wert(_handwerk));
}

void main() {
  group('§ 35a: selbst getragen', () {
    /// Tippt [eingaben] und prüft, dass die Platzhalter vor dem Speichern dieselben
    /// Beträge nennen wie danach die Karte und der neu geöffnete Dialog.
    Future<void> pruefe(
      WidgetTester tester,
      (String?, String?) vorher,
      Map<String, String> eingaben,
      (String?, String?) nachher, {
      String? knopf,
    }) async {
      await _oeffne(tester, stelle: Eckdatenstelle.aufteilung);
      expect(_paragraf35a(tester), vorher);
      for (final MapEntry(key: feld, value: text) in eingaben.entries) {
        await _schreibeIn(tester, feld, text);
      }
      if (knopf != null) await tippe(tester, find.text(knopf));
      expect(_paragraf35a(tester), nachher);
      await _speichere(tester);
      String? mitEuro(String? betrag) => betrag == null ? null : '$betrag\u00A0€';
      expect(_karte35a(tester), (mitEuro(nachher.$1), mitEuro(nachher.$2)));
      await _oeffne(tester);
      expect(_paragraf35a(tester), nachher);
      await tippe(tester, find.text('Abbrechen'));
    }

    testWidgets('folgt Wohnfläche und Einheiten', (tester) async {
      await _starte(tester, ladeMietwohnung);
      await pruefe(
        tester,
        ('314,00', '64,04'),
        {'Meine Wohnfläche': '157', 'Wohneinheiten im Haus': '4'},
        ('628,00', '128,09'),
      );
      await beendeApp(tester);
    });

    testWidgets('folgt den Personen', (tester) async {
      await _starte(tester, (db) async {
        await ladeMietwohnung(db);
        await (db.update(db.nebenkostenpositionen)
              ..where((p) => p.kostenart.equals('Hausreinigung')))
            .write(const NebenkostenpositionenCompanion(schluessel: Value('Personen')));
      });
      await pruefe(
        tester,
        ('269,47', '64,04'),
        {'Personen im Haus': '20', 'Personen im Haushalt': '4'},
        ('512,00', '64,04'),
      );
      await beendeApp(tester);
    });

    testWidgets('folgt Ein- und Auszug nach Tagen und nach Monaten', (tester) async {
      await _starte(tester, ladeMietwohnung);
      await pruefe(
        tester,
        ('314,00', '64,04'),
        {'Genutzt von': '15.09.2025'},
        // 108 von 365 Tagen.
        ('92,91', '18,95'),
      );
      await pruefe(
        tester,
        ('92,91', '18,95'),
        const {},
        // 3 Monate und 16 von 30 Tagen.
        ('92,46', '18,86'),
        knopf: 'nach Monaten',
      );
      await beendeApp(tester);
    });

    testWidgets('folgt dem Zeitraum, wenn darin ein Auszug liegt', (tester) async {
      await _starte(
        tester,
        (db) => ladeMietwohnung(db, mehr: _Aenderung(nutzungBis: Value(tag(2025, 3, 31)))),
      );
      await pruefe(
        tester,
        // 90 von 365, danach 90 von 181 Tagen.
        ('77,42', '15,79'),
        {'Zeitraum bis': '30.06.2025'},
        ('156,13', '31,84'),
      );
      await beendeApp(tester);
    });

    testWidgets('Hausgeld: folgt Miteigentumsanteilen und Anteil', (tester) async {
      await _starte(tester, ladeHausgeld);
      await pruefe(
        tester,
        ('261,00', '261,00'),
        {
          'Eigene Anteile': '174',
          // Nacheinander: Der eigene Teil darf nie über dem Ganzen liegen.
          'von insgesamt': '3',
          'Unser Teil': '1',
        },
        ('348,00', '348,00'),
      );
      await pruefe(
        tester,
        ('348,00', '348,00'),
        const {},
        ('1.044,00', '1.044,00'),
        knopf: 'Mit unserem Anteil rechnen',
      );
      await beendeApp(tester);
    });

    testWidgets('folgt der Nutzung: Beim eigenen Haus wirkt kein Schlüssel', (tester) async {
      await _starte(tester, ladeMietwohnung);
      await _oeffne(tester);
      await tippe(tester, find.text('Gemietet').last);
      await tippe(tester, find.text('Eigenes Haus').last);
      expect(_paragraf35a(tester), ('2.560,00', '512,35'));
      await _speichere(tester);
      expect(_karte35a(tester), ('2.560,00\u00A0€', '512,35\u00A0€'));
      await beendeApp(tester);
    });

    testWidgets('ohne lesbares Feld steht kein Platzhalter', (tester) async {
      await _starte(tester, ladeMietwohnung);
      await _oeffne(tester, stelle: Eckdatenstelle.aufteilung);
      for (final (feld, unlesbar) in [
        ('Meine Wohnfläche', 'abc'),
        ('Meine Wohnfläche', '-5'),
        ('Gesamtwohnfläche Haus', '6e'),
        ('Personen im Haushalt', ''),
        ('Personen im Haus', '1,5'),
        ('Wohneinheiten im Haus', '0'),
        ('Zeitraum von', '32.01.2025'),
        ('Zeitraum bis', ''),
        ('Genutzt von', 'im Mai'),
        ('Genutzt bis', '31.13.2025'),
      ]) {
        final vorher = _inhalt(tester, feld);
        await _schreibeIn(tester, feld, unlesbar);
        expect(_paragraf35a(tester), (null, null), reason: '$feld: $unlesbar');
        await _schreibeIn(tester, feld, vorher);
        expect(_paragraf35a(tester), ('314,00', '64,04'), reason: feld);
      }
      // Was nicht in die Beträge eingeht, ändert auch unlesbar nichts daran.
      for (final feld in ['Vergleichswert pro m²', 'Vorauszahlung pro Monat']) {
        await _schreibeIn(tester, feld, 'abc');
        expect(_paragraf35a(tester), ('314,00', '64,04'), reason: feld);
      }
      await beendeApp(tester);
    });

    testWidgets('Hausgeld: Anteile, die sich nicht lesen lassen', (tester) async {
      await _starte(tester, ladeHausgeld);
      await _oeffne(tester);
      for (final (feld, unlesbar) in [
        ('Eigene Anteile', ''),
        ('Anteile gesamt', 'abc'),
        ('Unser Teil', ''),
        ('Unser Teil', '3'),
        ('von insgesamt', 'abc'),
      ]) {
        final vorher = _inhalt(tester, feld);
        await _schreibeIn(tester, feld, unlesbar);
        expect(_paragraf35a(tester), (null, null), reason: '$feld: $unlesbar');
        await _schreibeIn(tester, feld, vorher);
        expect(_paragraf35a(tester), ('261,00', '261,00'), reason: feld);
      }
      // Ohne beide Zahlen gehört die Wohnung ganz dem Haushalt.
      await _schreibeIn(tester, 'Unser Teil', '');
      await _schreibeIn(tester, 'von insgesamt', '');
      expect(_paragraf35a(tester), ('522,00', '522,00'));
      await beendeApp(tester);
    });

    testWidgets('ein ungewöhnlicher gespeicherter Wert zählt wie bisher', (tester) async {
      await _starte(
        tester,
        (db) => ladeMietwohnung(db, mehr: const _Aenderung(personenHaus: Value(0))),
      );
      await _oeffne(tester);
      expect(_paragraf35a(tester), ('314,00', '64,04'));
      await beendeApp(tester);
    });

    testWidgets('Kostenarten ohne Eckdaten rechnen mit den Vorgaben', (tester) async {
      await _starte(tester, (db) async {
        await trageKostenartEin(
          db, 'Hausreinigung', 100,
          mehr: const NebenkostenpositionenCompanion(
            art35a: Value('Haushaltsnah'),
            anteil35a: Value(0.5),
          ),
        );
      });
      await _oeffne(tester);
      expect(_paragraf35a(tester), ('50,00', null));
      expect(find.text('Bezahlt am'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Tag der Zahlung, solange das Ergebnis nicht bekannt ist', () {
    /// Welches der beiden Felder im Dialog steht; die Karte dahinter nennt den Tag auch.
    String? feld(WidgetTester tester) => [
          for (final name in ['Bezahlt am', 'Gutgeschrieben am'])
            if (find.widgetWithText(TextFormField, name).evaluate().isNotEmpty) name,
        ].singleOrNull;

    testWidgets('heißt nach dem Vorzeichen, das aus den Feldern entsteht', (tester) async {
      final db = await _starte(tester, (db) => ladeMietwohnung(db, mehr: _nochOffen));
      await _oeffne(tester);
      expect(feld(tester), 'Bezahlt am');
      await _schreibeIn(tester, 'Bezahlt am', '20.11.2026');
      await _schreibeIn(tester, 'Vorauszahlung pro Monat', '300');
      expect(feld(tester), 'Gutgeschrieben am');
      expect(_inhalt(tester, 'Gutgeschrieben am'), '20.11.2026');
      await _speichere(tester);
      expect((await leseEckdaten(tester, db)).beglichenAm, tag(2026, 11, 20));
      expect(_ergebnis(tester).ergebnisAbrechnung, closeTo(1398.19, 0.005));
      await _oeffne(tester);
      expect(feld(tester), 'Gutgeschrieben am');
      await beendeApp(tester);
    });

    testWidgets('folgt auch Summe, Anrechnung und Größe', (tester) async {
      await _starte(tester, (db) => ladeMietwohnung(db, mehr: _nochOffen));
      await _oeffne(tester);
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '2.201,82');
      expect(feld(tester), 'Gutgeschrieben am');
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '2.201,80');
      expect(feld(tester), 'Bezahlt am');
      await _schreibeIn(tester, 'Meine Wohnfläche', '50');
      expect(feld(tester), 'Gutgeschrieben am');
      await _schreibeIn(tester, 'Meine Wohnfläche', '78,5');
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '');
      await tippe(tester, find.text('als Summe'));
      await _schreibeIn(tester, 'Vereinbart für den Zeitraum', '3.000');
      expect(feld(tester), 'Gutgeschrieben am');
      await beendeApp(tester);
    });

    testWidgets('wird das Ergebnis ausgeglichen oder nicht rechenbar, bleibt das Feld',
        (tester) async {
      final db = await _starte(tester, (db) => ladeMietwohnung(db, mehr: _nochOffen));
      await _oeffne(tester);
      // Beim Öffnen war es zu sehen; deshalb bleibt es auch leer.
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '2.201,81');
      expect(feld(tester), 'Bezahlt am');
      await _schreibeIn(tester, 'Bezahlt am', '20.11.2026');
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', 'abc');
      expect(_inhalt(tester, 'Bezahlt am'), '20.11.2026');
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '2.201,81');
      await tippe(tester, find.text('Ausgeglichen'));
      expect(_inhalt(tester, 'Bezahlt am'), '20.11.2026');
      await _speichere(tester);
      expect((await leseEckdaten(tester, db)).beglichenAm, tag(2026, 11, 20));
      await beendeApp(tester);
    });

    testWidgets('ohne lesbares Feld bleibt die Beschriftung, wie sie war', (tester) async {
      await _starte(
        tester,
        (db) => ladeMietwohnung(
          db,
          mehr: const _Aenderung(
            ergebnisLautAbrechnung: Value(null),
            vorauszahlungMonat: Value(300),
          ),
        ),
      );
      await _oeffne(tester);
      expect(feld(tester), 'Gutgeschrieben am');
      for (final (name, unlesbar) in [
        ('Laut Abrechnung angerechnet', 'abc'),
        ('Meine Wohnfläche', '78,5x'),
        ('Personen im Haus', ''),
        ('Zeitraum bis', '31.12.202'),
      ]) {
        final vorher = _inhalt(tester, name);
        await _schreibeIn(tester, name, unlesbar);
        expect(feld(tester), 'Gutgeschrieben am', reason: name);
        await _schreibeIn(tester, name, vorher);
        expect(feld(tester), 'Gutgeschrieben am', reason: name);
      }
      await _schreibeIn(tester, 'Vorauszahlung pro Monat', '160');
      expect(feld(tester), 'Bezahlt am');
      await _schreibeIn(tester, 'Meine Wohnfläche', 'abc');
      expect(feld(tester), 'Bezahlt am');
      await beendeApp(tester);
    });

    testWidgets('beim eigenen Haus gibt es kein Vorzeichen zu behalten', (tester) async {
      final db = await _starte(
        tester,
        (db) => ladeMietwohnung(
          db,
          mehr: _Aenderung(
            ergebnisLautAbrechnung: const Value(null),
            vorauszahlungMonat: const Value(300),
            beglichenAm: Value(tag(2026, 11, 20)),
          ),
        ),
      );
      await _oeffne(tester);
      expect(feld(tester), 'Gutgeschrieben am');
      await tippe(tester, find.text('Gemietet').last);
      await tippe(tester, find.text('Eigenes Haus').last);
      expect(feld(tester), 'Bezahlt am');
      await _speichere(tester);
      expect((await leseEckdaten(tester, db)).beglichenAm, tag(2026, 11, 20));
      await _oeffne(tester);
      expect(feld(tester), 'Bezahlt am');
      await beendeApp(tester);
    });

    testWidgets('ausgeglichen geöffnet, erscheint es bei unlesbarer Zahl nicht',
        (tester) async {
      await _starte(
        tester,
        (db) => ladeMietwohnung(
          db,
          mehr: const _Aenderung(
            ergebnisLautAbrechnung: Value(null),
            vorauszahlungAngerechnet: Value(2201.81),
          ),
        ),
      );
      await _oeffne(tester);
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', 'abc');
      expect(feld(tester), isNull);
      await beendeApp(tester);
    });

    testWidgets('erscheint mit dem Vorzeichen und bleibt, solange etwas darin steht',
        (tester) async {
      final db = await _starte(
        tester,
        (db) => ladeMietwohnung(
          db,
          mehr: const _Aenderung(
            ergebnisLautAbrechnung: Value(null),
            vorauszahlungAngerechnet: Value(2201.81),
          ),
        ),
      );
      await _oeffne(tester);
      expect(feld(tester), isNull);
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '2.500');
      expect(feld(tester), 'Gutgeschrieben am');
      await _schreibeIn(tester, 'Gutgeschrieben am', '20.11.2026');
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '2.201,81');
      expect(_inhalt(tester, 'Bezahlt am'), '20.11.2026');
      await _speichere(tester);
      expect((await leseEckdaten(tester, db)).beglichenAm, tag(2026, 11, 20));
      await beendeApp(tester);
    });

    testWidgets('ein leeres Feld verschwindet bei „Ausgeglichen“ wie bisher', (tester) async {
      await _starte(tester, (db) => ladeMietwohnung(db, mehr: _nochOffen));
      await _oeffne(tester);
      await tippe(tester, find.text('Ausgeglichen'));
      expect(feld(tester), isNull);
      await tippe(tester, find.text('Guthaben'));
      expect(feld(tester), 'Gutgeschrieben am');
      await tippe(tester, find.text('Nachzahlung'));
      expect(feld(tester), 'Bezahlt am');
      await beendeApp(tester);
    });

    testWidgets('Hausgeld: folgt den beschlossenen Vorschüssen', (tester) async {
      await _starte(tester, (db) => ladeHausgeld(db, mehr: _nochOffen));
      await _oeffne(tester);
      // 3.600 € Vorschüsse, davon 600 € Rücklage, gegen 3.210 € Kosten.
      expect(feld(tester), 'Bezahlt am');
      await _schreibeIn(tester, 'Beschlossene Vorschüsse', '4.000');
      expect(feld(tester), 'Gutgeschrieben am');
      await beendeApp(tester);
    });
  });

  group('Der erste Zeitraum bringt Einzug und letzten Tag der Wohnung mit', () {
    Future<AppDatenbank> starte(
      WidgetTester tester, {
      DateTime? einzug,
      DateTime? letzter,
      String nutzung = 'Miete',
    }) =>
        _starte(
          tester,
          (db) => db.update(db.objekte).write(ObjekteCompanion(
                wohnform: Value(nutzung),
                wohnflaeche: const Value(80),
                eingezogenAm: Value(einzug),
                beendetAm: Value(letzter),
              )),
          heute: DateTime(2026, 12, 3, 8),
        );

    Future<void> tageEintragen(WidgetTester tester, String von, String bis) async {
      await _schreibeIn(tester, 'Zeitraum von', von);
      await _schreibeIn(tester, 'Zeitraum bis', bis);
    }

    /// Legt die üblichen Kostenarten an und öffnet „Eckdaten eintragen“.
    Future<void> uebliche(WidgetTester tester) async {
      await tippe(tester, find.text('Übliche Kostenarten anlegen'));
      await tippe(tester, find.text('Eckdaten eintragen').first);
    }

    (String, String) nutzung(WidgetTester tester) =>
        (_inhalt(tester, 'Genutzt von'), _inhalt(tester, 'Genutzt bis'));

    /// Was nach dem Speichern gilt: die Tage, der Anteil an 3.650 € Grundsteuer für 80
    /// von 800 m² und die Zeile der Karte.
    Future<(DateTime?, DateTime?, double, String?)> stand(
      WidgetTester tester,
      AppDatenbank db,
    ) async {
      final e = await leseEckdaten(tester, db);
      await schreibe(
        tester,
        () => (db.update(db.nebenkostenpositionen)
              ..where((p) => p.kostenart.equals('Grundsteuer')))
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(3650))),
      );
      final anteil = _ergebnis(tester)
          .positionen
          .singleWhere((p) => p.position.kostenart == 'Grundsteuer')
          .meinAnteil;
      return (
        e.nutzungVon,
        e.nutzungBis,
        double.parse(anteil.toStringAsFixed(2)),
        zeilen(tester)['Eigene Nutzung'],
      );
    }

    for (final (name, wohnform, einzug, letzter, erwartet)
        in <(String, String, DateTime?, DateTime?, (DateTime?, DateTime?, double, String?))>[
      (
        'Einzug im Zeitraum', 'Miete', tag(2025, 9, 15), null,
        (tag(2025, 9, 15), null, 108, '15.09.2025 – 31.12.2025 · nach Tagen'),
      ),
      (
        'letzter Tag im Zeitraum', 'Miete', tag(2020, 5, 1), tag(2025, 3, 31),
        (null, tag(2025, 3, 31), 90, '01.01.2025 – 31.03.2025 · nach Tagen'),
      ),
      (
        'beides im Zeitraum', 'Miete', tag(2025, 2, 1), tag(2025, 2, 10),
        (tag(2025, 2, 1), tag(2025, 2, 10), 10, '01.02.2025 – 10.02.2025 · nach Tagen'),
      ),
      ('Einzug davor', 'Miete', tag(2024, 12, 31), null, (null, null, 365, null)),
      ('Einzug danach', 'Miete', tag(2026, 1, 1), null, (null, null, 365, null)),
      (
        'Einzug am ersten Tag', 'Miete', tag(2025, 1, 1), null,
        (tag(2025, 1, 1), null, 365, '01.01.2025 – 31.12.2025 · nach Tagen'),
      ),
      (
        'Einzug am letzten Tag', 'Miete', tag(2025, 12, 31), null,
        (tag(2025, 12, 31), null, 1, '31.12.2025 – 31.12.2025 · nach Tagen'),
      ),
      ('kein Tag an der Wohnung', 'Miete', null, null, (null, null, 365, null)),
      (
        'eigenes Haus', 'Eigenheim', tag(2025, 9, 15), null,
        // Beim eigenen Haus wirkt kein Schlüssel.
        (tag(2025, 9, 15), null, 1080, '15.09.2025 – 31.12.2025 · nach Tagen'),
      ),
      (
        'Eigentumswohnung', 'Eigentumswohnung', tag(2025, 9, 15), null,
        // Nach Miteigentumsanteilen, die hier fehlen: Verglichen werden die Tage.
        (tag(2025, 9, 15), null, 0, '15.09.2025 – 31.12.2025 · nach Tagen'),
      ),
    ]) {
      // Hier setzt der Datenzugriff die Tage beim Anlegen.
      testWidgets('„Neue Abrechnung“: $name', (tester) async {
        final db = await starte(tester, einzug: einzug, letzter: letzter, nutzung: wohnform);
        await tippe(tester, find.text('Neue Abrechnung').last);
        await tageEintragen(tester, '01.01.2025', '31.12.2025');
        await tippe(tester, find.text('Anlegen').last);
        final angelegt = await leseEckdaten(tester, db);
        expect((angelegt.nutzungVon, angelegt.nutzungBis), (erwartet.$1, erwartet.$2));
        // Direkt nach dem Anlegen ist der Abschnitt zugeklappt.
        await tippe(tester, find.text('Nutzung und Größe'));
        await _schreibeIn(tester, 'Gesamtwohnfläche Haus', '800');
        await _speichere(tester);
        expect(await stand(tester, db), erwartet);
        await beendeApp(tester);
      });

      // Hier kommt der Zeitraum erst im Dialog dazu; es gilt dasselbe.
      testWidgets('„Übliche Kostenarten anlegen“: $name', (tester) async {
        final db = await starte(tester, einzug: einzug, letzter: letzter, nutzung: wohnform);
        await uebliche(tester);
        expect(nutzung(tester), ('', ''));
        await tageEintragen(tester, '01.01.2025', '31.12.2025');
        final gesetzt = erwartet.$1 != null || erwartet.$2 != null;
        expect(find.text('Genutzt von'), gesetzt ? findsOneWidget : findsNothing);
        await _schreibeIn(tester, 'Gesamtwohnfläche Haus', '800');
        await _speichere(tester);
        expect(await stand(tester, db), erwartet);
        await beendeApp(tester);
      });
    }

    testWidgets('die Tage folgen dem Zeitraum, zugeklappt bleibt der Abschnitt zu',
        (tester) async {
      await starte(tester, einzug: tag(2025, 9, 15), letzter: tag(2026, 4, 30));
      await uebliche(tester);
      expect(find.text('nicht eingetragen'), findsWidgets);
      await tageEintragen(tester, '01.01.2025', '31.12.2025');
      expect(nutzung(tester), ('15.09.2025', ''));
      expect(find.text('Einzug der Wohnung übernehmen'), findsNothing);
      await tester.ensureVisible(find.text(_einAuszug));
      await tippe(tester, find.text(_einAuszug));
      expect(find.text('Genutzt von'), findsNothing);
      expect(find.text('15.09.2025 – 31.12.2025 · nach Tagen'), findsOneWidget);

      await tageEintragen(tester, '01.01.2026', '31.12.2026');
      expect(nutzung(tester), ('', '30.04.2026'));
      await _schreibeIn(tester, 'Zeitraum von', '01.07.2025');
      expect(nutzung(tester), ('15.09.2025', '30.04.2026'));
      // Solange ein Tag des Zeitraums fehlt, gibt es nichts, wohin sie fallen könnten.
      await _schreibeIn(tester, 'Zeitraum bis', '31.');
      expect(nutzung(tester), ('', ''));
      await _schreibeIn(tester, 'Zeitraum bis', '31.12.2024');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Genutzt von'), findsNothing);
      await beendeApp(tester);
    });

    /// Tippt [text] Zeichen für Zeichen wie auf der Tastatur.
    Future<void> tippeEin(WidgetTester tester, String feld, String text) async {
      for (var n = 1; n <= text.length; n++) {
        await _schreibeIn(tester, feld, text.substring(0, n));
      }
    }

    testWidgets('beim Tippen des Datums bleibt der Abschnitt nicht leer offen',
        (tester) async {
      await starte(tester, einzug: tag(2026, 3, 1));
      await uebliche(tester);
      await tippeEin(tester, 'Zeitraum von', '01.01.2025');
      // „31.12“ meint für sich den 31.12. des laufenden Jahres.
      await tippeEin(tester, 'Zeitraum bis', '31.12');
      expect(nutzung(tester), ('01.03.2026', ''));
      expect(find.text('Genutzt von'), findsOneWidget);
      await _schreibeIn(tester, 'Zeitraum bis', '31.12.2');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Genutzt von'), findsNothing);
      await tippeEin(tester, 'Zeitraum bis', '31.12.2025');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Genutzt von'), findsNothing);
      // Mit einem Zeitraum, in den der Einzug fällt, geht er wieder auf.
      await tippeEin(tester, 'Zeitraum bis', '31.12.2026');
      expect(nutzung(tester), ('01.03.2026', ''));
      expect(find.text('Genutzt von'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein selbst geöffneter Abschnitt bleibt offen', (tester) async {
      await starte(tester, einzug: tag(2026, 3, 1));
      await uebliche(tester);
      await tippe(tester, find.text(_einAuszug));
      await tageEintragen(tester, '01.01.2025', '31.12');
      expect(nutzung(tester), ('01.03.2026', ''));
      await _schreibeIn(tester, 'Zeitraum bis', '31.12.2025');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Genutzt von'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('wer „nach Monaten“ gewählt hat, behält den Abschnitt offen', (tester) async {
      await starte(tester, einzug: tag(2025, 9, 15));
      await uebliche(tester);
      await tageEintragen(tester, '01.01.2025', '31.12.2025');
      await tippe(tester, find.text('nach Monaten'));
      await _schreibeIn(tester, 'Zeitraum bis', '31.08.2025');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Genutzt von'), findsOneWidget);
      await beendeApp(tester);
    });

    /// Trägt an der Abrechnung ohne Zeitraum ein, was schon gespeichert sein soll.
    Future<void> gespeichert(
      WidgetTester tester,
      AppDatenbank db,
      _Aenderung daten,
    ) async {
      await tippe(tester, find.text('Übliche Kostenarten anlegen'));
      await schreibe(tester, () => db.update(db.nebenkosteneckdaten).write(daten));
      await _oeffne(tester);
    }

    testWidgets('ein halber Zeitraum gilt noch als keiner', (tester) async {
      for (final (daten, feld, text) in [
        (_Aenderung(von: Value(tag(2025, 1, 1))), 'Zeitraum bis', '31.12.2025'),
        (_Aenderung(bis: Value(tag(2025, 12, 31))), 'Zeitraum von', '01.01.2025'),
      ]) {
        final db = await starte(tester, einzug: tag(2025, 9, 15));
        await gespeichert(tester, db, daten);
        expect(nutzung(tester), ('', ''));
        await _schreibeIn(tester, feld, text);
        expect(nutzung(tester), ('15.09.2025', ''), reason: feld);
        await beendeApp(tester);
      }
    });

    testWidgets('neben einem gespeicherten Tag der Nutzung wird nichts gesetzt',
        (tester) async {
      final db = await starte(tester, einzug: tag(2025, 9, 15));
      await gespeichert(tester, db, _Aenderung(nutzungBis: Value(tag(2025, 11, 30))));
      await tageEintragen(tester, '01.01.2025', '31.12.2025');
      expect(nutzung(tester), ('', '30.11.2025'));
      expect(find.text('Einzug der Wohnung übernehmen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein angefasstes Feld bleibt, auch geleert', (tester) async {
      final db = await starte(tester, einzug: tag(2025, 9, 15), letzter: tag(2025, 11, 30));
      await uebliche(tester);
      await tageEintragen(tester, '01.01.2025', '31.12.2025');
      expect(nutzung(tester), ('15.09.2025', '30.11.2025'));
      await _schreibeIn(tester, 'Genutzt von', '');
      await _schreibeIn(tester, 'Zeitraum von', '01.02.2025');
      expect(nutzung(tester), ('', '30.11.2025'));
      await _speichere(tester);
      final e = await leseEckdaten(tester, db);
      expect((e.von, e.nutzungVon, e.nutzungBis), (tag(2025, 2, 1), null, tag(2025, 11, 30)));
      await beendeApp(tester);
    });

    testWidgets('„Tage entfernen“ gilt auch nach einem anderen Zeitraum', (tester) async {
      final db = await starte(tester, einzug: tag(2025, 9, 15));
      await uebliche(tester);
      await tageEintragen(tester, '01.01.2025', '31.12.2025');
      await tippe(tester, find.text('Tage entfernen'));
      await _schreibeIn(tester, 'Zeitraum von', '01.02.2025');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Einzug der Wohnung übernehmen'), findsOneWidget);
      await _speichere(tester);
      expect((await leseEckdaten(tester, db)).nutzungVon, isNull);
      await beendeApp(tester);
    });

    testWidgets('wer vorher selbst einen Tag einträgt, behält ihn', (tester) async {
      await starte(tester, einzug: tag(2025, 9, 15));
      await uebliche(tester);
      await tippe(tester, find.text(_einAuszug));
      await _schreibeIn(tester, 'Genutzt von', '01.10.2025');
      await tageEintragen(tester, '01.01.2025', '31.12.2025');
      expect(nutzung(tester), ('01.10.2025', ''));
      expect(find.text('Einzug der Wohnung übernehmen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('mit vorhandenem Zeitraum bleibt es beim Textknopf', (tester) async {
      await _starte(tester, (db) async {
        await ladeMietwohnung(db);
        await db.update(db.objekte).write(ObjekteCompanion(eingezogenAm: Value(tag(2025, 9, 15))));
      });
      await _oeffne(tester);
      expect(find.text('Genutzt von'), findsNothing);
      await _schreibeIn(tester, 'Zeitraum von', '01.02.2025');
      expect(nutzung(tester), ('', ''));
      expect(find.text('Genutzt von'), findsNothing);
      await tippe(tester, find.text(_einAuszug));
      await tippe(tester, find.text('Einzug der Wohnung übernehmen'));
      expect(nutzung(tester), ('15.09.2025', ''));
      await beendeApp(tester);
    });
  });
}
