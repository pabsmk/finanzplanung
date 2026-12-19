import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_screen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

const _erstattungHilfe = 'Mindert die Ausgaben dieser Kategorie im Monat des Datums.';
const _umbuchungHilfe = 'Umbuchungen zählen weder als Einnahme noch als Ausgabe.';
const _abgangHilfe =
    'Nenne hier das Konto, auf das das Geld geht – z. B. „Übertrag auf Tagesgeld“.';
const _zugangHilfe =
    'Nenne hier das Konto, von dem das Geld kommt – z. B. „Übertrag vom Tagesgeld“.';
const _satz2025 = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die '
    'App nicht neu. Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu '
    'berechnen“.';

String _typband(String typ) => 'Den Typ „$typ“ kennt die App nicht; bis du einen anderen Typ '
    'wählst, zählt die Buchung als Ausgabe.';

Finder _imDialog(Finder finder) => find.descendant(of: find.byType(Dialog), matching: finder);

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Finder _auswahl(String bezeichnung) =>
    find.widgetWithText(DropdownButtonFormField<String>, bezeichnung);

/// Der gewählte Wert eines Auswahlfelds.
String? _wert(WidgetTester tester, String bezeichnung) =>
    tester.state<FormFieldState<String>>(_auswahl(bezeichnung)).value;

DropdownButton<String> _knopf(WidgetTester tester, String bezeichnung) =>
    tester.widget<DropdownButton<String>>(
      find.descendant(of: _auswahl(bezeichnung), matching: find.byType(DropdownButton<String>)),
    );

/// Die Werte, die ein Auswahlfeld anbietet, in ihrer Reihenfolge.
List<String?> _werte(WidgetTester tester, String bezeichnung) =>
    [for (final e in _knopf(tester, bezeichnung).items!) e.value];

Future<void> _buchung(
  AppDatenbank db,
  DateTime datum,
  String beschreibung,
  String kategorie,
  String typ,
  double betrag,
) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: beschreibung,
          kategorie: kategorie,
          typ: typ,
          betrag: betrag,
        ));

/// Legt 2025 als abgeschlossenes Jahr an.
Future<void> _abgeschlossen2025(AppDatenbank db) => db.into(db.jahre).insert(JahreCompanion.insert(
      jahr: const Value(2025),
      einnahmen: 52000,
      ausgaben: 48000,
      gesamtvermoegen: 30000,
      schulden: 9000,
    ));

Future<List<BuchungZeile>> _gespeichert(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.buchungen).get()))!;

Future<void> _settle(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _neueBuchung(WidgetTester tester) async {
  await _settle(tester, find.text('Haushaltsbuch'));
  await _settle(tester, find.text('Neue Buchung').first);
}

/// Öffnet die Buchung [beschreibung]; das Haushaltsbuch zeigt dafür das ganze
/// Jahr [jahr].
Future<void> _bearbeite(WidgetTester tester, String beschreibung, {int jahr = 2026}) async {
  await _settle(tester, find.text('Haushaltsbuch'));
  await _settle(tester, find.text('Ganzes Jahr'));
  for (var j = 2026; j > jahr; j--) {
    await _settle(tester, find.byTooltip('Zurück'));
  }
  await _settle(tester, find.text(beschreibung));
  expect(find.text('Buchung bearbeiten'), findsOneWidget);
}

/// Wählt im Typmenü den Eintrag [eintrag].
Future<void> _typ(WidgetTester tester, String eintrag) async {
  await _settle(tester, _auswahl('Typ'));
  await _settle(tester, find.text(eintrag).last);
}

Future<void> _kategorie(WidgetTester tester, String kategorie) async {
  await _settle(tester, _auswahl('Kategorie'));
  await _settle(tester, find.text(kategorie).last);
}

bool _frei<T extends ButtonStyleButton>(WidgetTester tester, String text) =>
    tester.widget<T>(find.widgetWithText(T, text)).onPressed != null;

/// Wartet beim Speichern, bis der Test es freigibt.
class _WartendesRepository extends BuchungenRepository {
  _WartendesRepository(super.db);

  final completer = Completer<void>();

  @override
  Future<void> speichern(
    BuchungenCompanion daten, {
    int? id,
    int? kontoId,
    bool gegenbuchungAnlegen = false,
    int? gegenbuchungUmstellen,
  }) async {
    await completer.future;
    await super.speichern(daten,
        id: id,
        kontoId: kontoId,
        gegenbuchungAnlegen: gegenbuchungAnlegen,
        gegenbuchungUmstellen: gegenbuchungUmstellen);
  }
}

void main() {
  group('Typmenü', () {
    testWidgets('fünf Einträge; geschlossen steht der kurze Typ', (tester) async {
      final db = await starteApp(tester);
      await _neueBuchung(tester);

      // Die Fläche des Dialogs ist 608 breit, die halben Felder je 272.
      final flaeche = find.descendant(of: find.byType(Dialog), matching: find.byType(Material));
      expect(tester.getSize(flaeche.first).width, 608);
      expect(tester.getSize(_auswahl('Typ')).width, 272);
      expect(tester.getSize(_feld('Beschreibung')).width, 560);

      expect(_wert(tester, 'Typ'), buchungstypAusgabe);
      expect(_werte(tester, 'Typ'), [
        'Ausgabe',
        'Einnahme',
        'Erstattung',
        'Umbuchung (Abgang)',
        'Umbuchung (Zugang)',
      ]);
      await _settle(tester, _auswahl('Typ'));
      final eintraege = [
        'Ausgabe',
        'Einnahme',
        'Erstattung (mindert Ausgaben)',
        'Umbuchung (Abgang)',
        'Umbuchung (Zugang)',
      ];
      for (final (i, e) in eintraege.indexed.skip(1)) {
        expect(
          tester.getTopLeft(find.text(e).last).dy,
          greaterThan(tester.getTopLeft(find.text(eintraege[i - 1]).last).dy),
          reason: e,
        );
      }
      await _settle(tester, find.text('Erstattung (mindert Ausgaben)'));

      expect(_wert(tester, 'Typ'), buchungstypErstattung);
      expect(find.text('Erstattung (mindert Ausgaben)'), findsNothing);
      expect(
        find.descendant(of: _auswahl('Typ'), matching: find.text('Erstattung')),
        findsOneWidget,
      );

      await tester.enterText(_feld('Beschreibung'), 'Rücksendung Sporthaus Beispiel');
      await tester.enterText(_feld('Betrag'), '59,95');
      await _kategorie(tester, 'Freizeit & Urlaub');
      await _settle(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      final b = (await _gespeichert(tester, db)).single;
      expect(b.typ, 'Erstattung');
      expect(b.kategorie, 'Freizeit & Urlaub');
      expect(b.betrag, closeTo(59.95, 0.001));
      await beendeApp(tester);
    });
  });

  group('Erstattung', () {
    testWidgets('Kategorien der Ausgaben ohne „Kreditraten“, mit Hilfetext', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        // Auch wenn die Liste der Ausgaben den Namen selbst führt.
        await db.into(db.listenwerte).insert(ListenwerteCompanion.insert(
              liste: Listen.kategorienAusgaben,
              wert: buchungskategorieKreditraten,
              position: 99,
            ));
      });
      await _neueBuchung(tester);
      expect(_werte(tester, 'Kategorie'), contains('Kreditraten'));
      expect(find.text(_erstattungHilfe), findsNothing);

      await _typ(tester, 'Erstattung (mindert Ausgaben)');
      final werte = _werte(tester, 'Kategorie');
      expect(werte, isNot(contains('Kreditraten')));
      expect(werte, containsAll(['Sonstiges', 'Lebensmittel']));
      expect(werte, isNot(contains('Gehalt')));
      expect(find.text(_erstattungHilfe), findsOneWidget);

      // Ohne Kategorie ersetzt „Pflichtfeld“ den Hilfetext.
      await tester.enterText(_feld('Beschreibung'), 'Pfand Getränkemarkt');
      await tester.enterText(_feld('Betrag'), '3,10');
      await _settle(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(find.text(_erstattungHilfe), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('im schmalen Fenster steht der Hilfetext unter „Kategorie“ ganz da',
        (tester) async {
      await starteApp(tester);
      await _neueBuchung(tester);
      tester.view.physicalSize = const Size(560, 800);
      await tester.pumpAndSettle();
      // Die Kopfzeile des Haushaltsbuchs hinter dem Dialog reicht bei dieser
      // Breite über den Rand; um sie geht es hier nicht.
      expect('${tester.takeException()}', contains('overflowed'));
      // Der Dialog ist schmaler als sonst, das halbe Feld entsprechend.
      expect(tester.getSize(_auswahl('Kategorie')).width, lessThan(272));

      for (final (typ, hilfe) in [
        ('Erstattung (mindert Ausgaben)', _erstattungHilfe),
        ('Umbuchung (Abgang)', _umbuchungHilfe),
      ]) {
        await _typ(tester, typ);
        expect(
          tester.renderObject<RenderParagraph>(_imDialog(find.text(hilfe))).didExceedMaxLines,
          isFalse,
          reason: typ,
        );
      }
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });
  });

  group('Typwechsel', () {
    testWidgets('Ausgabe → Erstattung behält die Kategorie', (tester) async {
      await starteApp(tester);
      await _neueBuchung(tester);
      await _kategorie(tester, 'Lebensmittel');
      await _typ(tester, 'Erstattung (mindert Ausgaben)');
      expect(_wert(tester, 'Kategorie'), 'Lebensmittel');

      // Zur Einnahme gehört die Kategorie nicht.
      await _typ(tester, 'Einnahme');
      expect(_wert(tester, 'Kategorie'), isNull);
      await beendeApp(tester);
    });

    testWidgets('Ausgabe „Kreditraten“ → Erstattung leert die Kategorie', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _buchung(db, DateTime.utc(2026, 11, 15), 'Rate Autokredit',
            buchungskategorieKreditraten, buchungstypAusgabe, 338.86);
      });
      await _bearbeite(tester, 'Rate Autokredit');
      expect(_wert(tester, 'Kategorie'), 'Kreditraten');
      await _typ(tester, 'Erstattung (mindert Ausgaben)');
      expect(_wert(tester, 'Kategorie'), isNull);
      expect(_werte(tester, 'Kategorie'), isNot(contains('Kreditraten')));
      await beendeApp(tester);
    });

    testWidgets('zwischen den Umbuchungen bleibt „Umbuchung“, zurück zur Ausgabe ist sie leer',
        (tester) async {
      await starteApp(tester);
      await _neueBuchung(tester);
      await _kategorie(tester, 'Lebensmittel');
      await _typ(tester, 'Umbuchung (Abgang)');
      expect(_wert(tester, 'Kategorie'), buchungskategorieUmbuchung);
      await _typ(tester, 'Umbuchung (Zugang)');
      expect(_wert(tester, 'Kategorie'), buchungskategorieUmbuchung);
      await _typ(tester, 'Ausgabe');
      expect(_wert(tester, 'Kategorie'), isNull);
      expect(_werte(tester, 'Kategorie'), isNot(contains('Umbuchung')));
      await beendeApp(tester);
    });

    testWidgets('ein unbekannter Typ mit „Sonstiges“ behält sie bei „Ausgabe“', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _buchung(db, DateTime.utc(2026, 11, 30), 'Gutschrift Bonusprogramm', 'Sonstiges',
            'Bonus', 15);
      });
      await _bearbeite(tester, 'Gutschrift Bonusprogramm');
      await _typ(tester, 'Ausgabe');
      expect(_wert(tester, 'Kategorie'), 'Sonstiges');
      await beendeApp(tester);
    });

    testWidgets('eine gespeicherte Kategorie außerhalb der Listen verschwindet nach dem Wechsel',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _buchung(db, DateTime.utc(2026, 11, 20), 'Flohmarkt', 'Altkat',
            buchungstypAusgabe, 12);
      });
      await _bearbeite(tester, 'Flohmarkt');
      expect(_werte(tester, 'Kategorie'), contains('Altkat'));
      await _typ(tester, 'Erstattung (mindert Ausgaben)');
      expect(_wert(tester, 'Kategorie'), isNull);
      await _typ(tester, 'Ausgabe');
      expect(_wert(tester, 'Kategorie'), isNull);
      expect(_werte(tester, 'Kategorie'), isNot(contains('Altkat')));
      await beendeApp(tester);
    });
  });

  group('Umbuchung', () {
    testWidgets('gesperrte Kategorie, Hilfetexte je Richtung, speichert „Umbuchung“',
        (tester) async {
      final db = await starteApp(tester);
      await _neueBuchung(tester);
      expect(find.text(_abgangHilfe), findsNothing);
      await _typ(tester, 'Umbuchung (Abgang)');

      expect(_knopf(tester, 'Kategorie').onChanged, isNull);
      expect(
        find.descendant(of: _auswahl('Kategorie'), matching: find.text('Umbuchung')),
        findsWidgets,
      );
      expect(find.text(_umbuchungHilfe), findsOneWidget);
      expect(find.text(_abgangHilfe), findsOneWidget);
      expect(find.text(_zugangHilfe), findsNothing);

      await _typ(tester, 'Umbuchung (Zugang)');
      expect(find.text(_zugangHilfe), findsOneWidget);
      expect(find.text(_abgangHilfe), findsNothing);
      await _typ(tester, 'Umbuchung (Abgang)');

      // Die gesperrte Kategorie fällt aus der Tastaturreihenfolge.
      await tester.enterText(_feld('Beschreibung'), 'Übertrag auf Tagesgeld');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final betrag = tester.widget<EditableText>(
        find.descendant(of: _feld('Betrag'), matching: find.byType(EditableText)),
      );
      expect(betrag.focusNode.hasFocus, isTrue);

      await tester.enterText(_feld('Betrag'), '500');
      await _settle(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final b = (await _gespeichert(tester, db)).single;
      expect(b.typ, 'Umbuchung (Abgang)');
      expect(b.kategorie, 'Umbuchung');
      expect(b.betrag, closeTo(500, 0.001));
      await beendeApp(tester);
    });

    testWidgets('eine gespeicherte Umbuchung mit anderer Kategorie zeigt und speichert „Umbuchung“',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _buchung(db, DateTime.utc(2026, 11, 28), 'Übertrag auf Tagesgeld', 'Foo',
            buchungstypUmbuchungAbgang, 500);
      });
      await _bearbeite(tester, 'Übertrag auf Tagesgeld');
      expect(tester.takeException(), isNull);
      expect(_imDialog(find.text('Umbuchung')), findsWidgets);
      expect(_imDialog(find.text('Foo')), findsNothing);

      await _settle(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect((await _gespeichert(tester, db)).single.kategorie, 'Umbuchung');
      await beendeApp(tester);
    });
  });

  group('unbekannter Typ', () {
    testWidgets('„Bonus“ bleibt wählbar, mit Band, und wird zurückgeschrieben', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await _buchung(db, DateTime.utc(2026, 11, 30), 'Gutschrift Bonusprogramm', 'Sonstiges',
            'Bonus', 15);
      });
      await _bearbeite(tester, 'Gutschrift Bonusprogramm');
      expect(tester.takeException(), isNull);
      expect(_wert(tester, 'Typ'), 'Bonus');
      expect(_werte(tester, 'Typ'), [...bekannteBuchungstypen, 'Bonus']);
      expect(find.text(_typband('Bonus')), findsOneWidget);
      // Bei einem unbekannten Typ hat „Kategorie“ keinen Hilfetext.
      expect(find.text(_erstattungHilfe), findsNothing);

      await _settle(tester, _auswahl('Typ'));
      expect(
        tester.getTopLeft(find.text('Bonus').last).dy,
        greaterThan(tester.getTopLeft(find.text('Umbuchung (Zugang)').last).dy),
      );
      await _settle(tester, find.text('Ausgabe').last);
      expect(find.text(_typband('Bonus')), findsNothing);
      expect(_werte(tester, 'Typ'), [...bekannteBuchungstypen, 'Bonus']);

      await _typ(tester, 'Bonus');
      expect(find.text(_typband('Bonus')), findsOneWidget);

      await _settle(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect((await _gespeichert(tester, db)).single.typ, 'Bonus');
      await beendeApp(tester);
    });

    testWidgets('ein leerer gespeicherter Typ gilt als unbekannt', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _buchung(db, DateTime.utc(2026, 11, 30), 'Ohne Typ', 'Sonstiges', '', 15);
      });
      await _bearbeite(tester, 'Ohne Typ');
      expect(tester.takeException(), isNull);
      expect(_wert(tester, 'Typ'), '');
      expect(_werte(tester, 'Typ'), [...bekannteBuchungstypen, '']);
      expect(find.text(_typband('')), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Archivband', () {
    Future<void> daten(AppDatenbank db) async {
      await _abgeschlossen2025(db);
      await _buchung(db, DateTime.utc(2025, 3, 14), 'Supermarkt Musterstadt', 'Lebensmittel',
          buchungstypAusgabe, 86.40);
      await _buchung(db, DateTime.utc(2025, 11, 30), 'Gutschrift Bonusprogramm', 'Sonstiges',
          'Bonus', 15);
      await _buchung(db, DateTime.utc(2026, 11, 25), 'Wochenmarkt', 'Lebensmittel',
          buchungstypAusgabe, 23.50);
    }

    testWidgets('folgt Betrag und Typ einer Buchung im abgeschlossenen Jahr', (tester) async {
      await starteApp(tester, vorbereiten: daten);
      await _bearbeite(tester, 'Supermarkt Musterstadt', jahr: 2025);
      expect(find.text(_satz2025), findsNothing);

      await tester.enterText(_feld('Betrag'), '76,40');
      await tester.pump();
      expect(find.text(_satz2025), findsOneWidget);
      await tester.enterText(_feld('Betrag'), '86,40');
      await tester.pump();
      expect(find.text(_satz2025), findsNothing);

      // Beschreibung und Kategorie lösen es nicht aus.
      await tester.enterText(_feld('Beschreibung'), 'Supermarkt am Markt');
      await _kategorie(tester, 'Sonstiges');
      expect(find.text(_satz2025), findsNothing);

      await _typ(tester, 'Erstattung (mindert Ausgaben)');
      expect(find.text(_satz2025), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('„Neue Buchung“ mit einem Datum im abgeschlossenen Jahr', (tester) async {
      await starteApp(tester, vorbereiten: daten);
      await _neueBuchung(tester);
      expect(find.text(_satz2025), findsNothing);
      await tester.enterText(_feld('Datum'), '14.03.2025');
      await tester.pump();
      expect(find.text(_satz2025), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine Buchung im offenen Jahr hat kein Band', (tester) async {
      await starteApp(tester, vorbereiten: daten);
      await _bearbeite(tester, 'Wochenmarkt');
      await tester.enterText(_feld('Betrag'), '25');
      await tester.pump();
      expect(find.textContaining('abgeschlossen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('unbekannter Typ im abgeschlossenen Jahr: erst das Typband, dann das Jahr',
        (tester) async {
      await starteApp(tester, vorbereiten: daten);
      await _bearbeite(tester, 'Gutschrift Bonusprogramm', jahr: 2025);
      expect(find.text(_typband('Bonus')), findsOneWidget);
      expect(find.text(_satz2025), findsNothing);

      await tester.enterText(_feld('Betrag'), '16,00');
      await tester.pump();
      expect(find.text(_satz2025), findsOneWidget);
      Rect band(String satz) => tester.getRect(
            find.ancestor(of: find.text(satz), matching: find.byType(Hinweisband)),
          );
      final typband = band(_typband('Bonus'));
      final jahrband = band(_satz2025);
      // Erst das Typband, 12 Abstand, dann das Jahr, 20 Abstand vor der Knopfzeile
      // (dazu kommen die 4 des Rahmens).
      expect(jahrband.top - typband.bottom, 12);
      final knoepfe = tester.getRect(find.ancestor(
        of: find.widgetWithText(FilledButton, 'Speichern'),
        matching: find.byType(Row),
      ).first);
      expect(knoepfe.top - jahrband.bottom, 24);
      await beendeApp(tester);
    });
  });

  group('Rückfrage', () {
    testWidgets('im abgeschlossenen Jahr mit Warnband, sonst ohne', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await _abgeschlossen2025(db);
        await _buchung(db, DateTime.utc(2025, 3, 14), 'Supermarkt Musterstadt', 'Lebensmittel',
            buchungstypAusgabe, 86.40);
        await _buchung(db, DateTime.utc(2026, 11, 21), 'Rücksendung Sporthaus Beispiel',
            'Freizeit & Urlaub', buchungstypErstattung, 59.95);
      });
      await _bearbeite(tester, 'Supermarkt Musterstadt', jahr: 2025);
      await _settle(tester, find.text('Löschen'));
      expect(find.text('Buchung löschen?'), findsOneWidget);
      expect(
        find.text('„Supermarkt Musterstadt“ vom 14.03.2025 über ${euro(86.40)} wird gelöscht.'),
        findsOneWidget,
      );
      expect(find.text(_satz2025), findsOneWidget);
      await _settle(tester, find.text('Abbrechen').last);
      await _settle(tester, find.text('Abbrechen'));

      await _settle(tester, find.byTooltip('Weiter'));
      await _settle(tester, find.text('Rücksendung Sporthaus Beispiel'));
      await _settle(tester, find.text('Löschen'));
      expect(
        find.text('„Rücksendung Sporthaus Beispiel“ vom 21.11.2026 über ${euro(59.95)} wird '
            'gelöscht.'),
        findsOneWidget,
      );
      expect(find.textContaining('abgeschlossen'), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Fehler', () {
    Future<void> eineBuchung(AppDatenbank db) => _buchung(db, DateTime.utc(2026, 11, 25),
        'Supermarkt Musterstadt', 'Lebensmittel', buchungstypAusgabe, 86.40);

    testWidgets('scheitert das Speichern, bleibt der Dialog offen und nennt den Fehler',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: eineBuchung);
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre BEFORE INSERT ON buchungen '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      await _neueBuchung(tester);
      await tester.enterText(_feld('Beschreibung'), 'Wochenmarkt');
      await tester.enterText(_feld('Betrag'), '23,50');
      await _kategorie(tester, 'Lebensmittel');
      await _settle(tester, find.text('Speichern'));

      expect(find.text('Neue Buchung'), findsWidgets);
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        find.textContaining('Die Buchung konnte nicht gespeichert werden. ('),
        findsOneWidget,
      );
      expect(find.textContaining('gesperrt'), findsOneWidget);
      // Der Satz steht rot als letztes über der Knopfzeile, 20 Abstand darunter
      // (dazu kommen die 4 des Rahmens).
      final satz = find.textContaining('Die Buchung konnte nicht gespeichert werden. (');
      expect(tester.widget<Text>(satz).style?.color, AppFarben.statusKritisch);
      final knoepfe = find.ancestor(
        of: find.widgetWithText(FilledButton, 'Speichern'),
        matching: find.byType(Row),
      ).first;
      expect(tester.getRect(knoepfe).top - tester.getRect(satz).bottom, 24);
      expect(
        tester.getRect(satz).top,
        greaterThan(tester.getRect(_auswahl('Kategorie')).bottom),
      );
      expect(_frei<FilledButton>(tester, 'Speichern'), isTrue);
      expect(tester.widget<EditableText>(
        find.descendant(of: _feld('Beschreibung'), matching: find.byType(EditableText)),
      ).controller.text, 'Wochenmarkt');

      // Scheitert die Feldprüfung, bleibt der Satz stehen.
      await tester.enterText(_feld('Beschreibung'), '');
      await _settle(tester, find.text('Speichern'));
      expect(find.text('Pflichtfeld'), findsOneWidget);
      expect(
        find.textContaining('Die Buchung konnte nicht gespeichert werden. ('),
        findsOneWidget,
      );
      await _settle(tester, find.text('Abbrechen'));

      // Dasselbe beim Ändern einer vorhandenen Buchung.
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre2 BEFORE UPDATE ON buchungen '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      await _settle(tester, find.text('Ganzes Jahr'));
      await _settle(tester, find.text('Supermarkt Musterstadt'));
      await tester.enterText(_feld('Betrag'), '90');
      await _settle(tester, find.text('Speichern'));
      expect(find.text('Buchung bearbeiten'), findsOneWidget);
      expect(
        find.textContaining('Die Buchung konnte nicht gespeichert werden. ('),
        findsOneWidget,
      );
      expect(_frei<FilledButton>(tester, 'Speichern'), isTrue);
      expect((await _gespeichert(tester, db)).single.betrag, closeTo(86.40, 0.001));
      await beendeApp(tester);
    });

    testWidgets('scheitert das Löschen, bleibt der Dialog offen und nennt den Fehler',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: eineBuchung);
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER sperre BEFORE DELETE ON buchungen '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
          ));
      await _bearbeite(tester, 'Supermarkt Musterstadt');
      await _settle(tester, find.text('Löschen'));
      await _settle(tester, find.text('Löschen').last);

      const satz = 'Die Buchung konnte nicht gelöscht werden. (';
      expect(find.text('Buchung bearbeiten'), findsOneWidget);
      expect(find.textContaining(satz), findsOneWidget);
      expect(_frei<TextButton>(tester, 'Löschen'), isTrue);

      // Wer die Rückfrage abbricht, ändert nichts am Satz.
      await _settle(tester, find.text('Löschen'));
      await _settle(tester, find.text('Abbrechen').last);
      expect(find.text('Buchung löschen?'), findsNothing);
      expect(find.textContaining(satz), findsOneWidget);

      await tester.runAsync(() => db.customStatement('DROP TRIGGER sperre'));
      await _settle(tester, find.text('Löschen'));
      await _settle(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(await _gespeichert(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('solange gespeichert wird, sind alle Knöpfe grau und Escape schließt nicht',
        (tester) async {
      late _WartendesRepository repository;
      await starteApp(
        tester,
        vorbereiten: eineBuchung,
        ueberschreiben: [
          buchungenRepositoryProvider.overrideWith(
            (ref) => repository = _WartendesRepository(ref.watch(datenbankProvider)),
          ),
        ],
      );
      await _bearbeite(tester, 'Supermarkt Musterstadt');
      await tester.enterText(_feld('Betrag'), '90');
      await tester.tap(find.text('Speichern'));
      await tester.pump();

      expect(find.text('Löschen'), findsOneWidget);
      expect(_frei<TextButton>(tester, 'Löschen'), isFalse);
      expect(_frei<TextButton>(tester, 'Abbrechen'), isFalse);
      expect(_frei<FilledButton>(tester, 'Speichern'), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Buchung bearbeiten'), findsOneWidget);

      repository.completer.complete();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(euro(90)), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Konto', () {
    /// Legt ein zweites Konto an und liefert seine id.
    Future<int> zweitesKonto(AppDatenbank db) => db.into(db.konten).insert(
          KontenCompanion.insert(name: 'Tagesgeld', art: kontoartTagesgeld),
        );

    /// Öffnet [dialog] über dem Haushaltsbuch, wie es die Ansichten tun.
    Future<void> oeffne(WidgetTester tester, BuchungDialog dialog) async {
      await _settle(tester, find.text('Haushaltsbuch'));
      unawaited(showDialog<DateTime>(
        context: tester.element(find.byType(HaushaltsbuchScreen)),
        builder: (_) => dialog,
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('eine neue Buchung mit vorgabeKonto steht bei diesem Konto', (tester) async {
      late int tagesgeld;
      final db = await starteApp(tester, vorbereiten: (db) async {
        tagesgeld = await zweitesKonto(db);
      });
      await oeffne(
        tester,
        BuchungDialog(vorgabeDatum: DateTime.utc(2026, 11, 20), vorgabeKonto: tagesgeld),
      );
      expect(find.text('Neue Buchung'), findsWidgets);
      await tester.enterText(_feld('Beschreibung'), 'Wochenmarkt');
      await tester.enterText(_feld('Betrag'), '23,50');
      await _kategorie(tester, 'Lebensmittel');
      await _settle(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      final zeile = (await _gespeichert(tester, db)).single;
      expect(zeile.beschreibung, 'Wochenmarkt');
      expect(zeile.kontoId, tagesgeld);
      await beendeApp(tester);
    });

    testWidgets('beim Bearbeiten bleibt das Konto der Buchung, auch mit vorgabeKonto',
        (tester) async {
      late int tagesgeld;
      final db = await starteApp(tester, vorbereiten: (db) async {
        tagesgeld = await zweitesKonto(db);
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 25),
              beschreibung: 'Supermarkt Musterstadt',
              kategorie: 'Lebensmittel',
              typ: buchungstypAusgabe,
              betrag: 86.40,
              kontoId: Value(tagesgeld),
            ));
      });
      final bisher = (await _gespeichert(tester, db)).single;
      await oeffne(
        tester,
        BuchungDialog(bisher: bisher, vorgabeDatum: DateTime.utc(2026, 11, 20), vorgabeKonto: 1),
      );
      expect(find.text('Buchung bearbeiten'), findsOneWidget);
      await tester.enterText(_feld('Betrag'), '90');
      await _settle(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      final zeile = (await _gespeichert(tester, db)).single;
      expect(zeile.betrag, closeTo(90, 0.001));
      expect(zeile.kontoId, tagesgeld);
      await beendeApp(tester);
    });
  });
}
