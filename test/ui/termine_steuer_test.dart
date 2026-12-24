// Die Steuer in „Termine & Fristen“: Abgabe eintragen statt abhaken, der
// Verlauf der Erklärungen und die beiden Termine nach dem Bescheid.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/steuer/abgabe.dart' show bekanntgabe, einspruchsende;
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_screen.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

const _titel = 'Steuererklärung 2026 (Pflichtabgabe – von dir festgelegt)';
const _pruefen = 'Steuerbescheid 2026 prüfen';
final _zahlen = 'Steuernachzahlung 2026 (${euro(450)})';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _inTabelle(String text) =>
    find.descendant(of: find.byType(Datentabelle), matching: find.text(text));
Finder _imDialog(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));
Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

/// Das Symbol [tooltip] in der Zeile [bezeichnung].
Finder _symbol(String bezeichnung, String tooltip) => find.descendant(
      of: find.ancestor(of: _inTabelle(bezeichnung), matching: find.byType(InkWell)).first,
      matching: find.byTooltip(tooltip),
    );

Future<void> _verlauf(WidgetTester tester) =>
    _tippe(tester, find.widgetWithText(AuswahlChip, 'Erledigt'));
Future<void> _alle(WidgetTester tester) =>
    _tippe(tester, find.widgetWithText(AuswahlChip, 'Alle'));

/// Die Bezeichnungen im Verlauf von oben nach unten.
List<String> _zeilen(WidgetTester tester, Iterable<String> namen) {
  final treffer = [
    for (final name in namen)
      if (_inTabelle(name).evaluate().isNotEmpty) (tester.getTopLeft(_inTabelle(name)).dy, name),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, name) in treffer) name];
}

Future<void> _erklaerung(AppDatenbank db, String person, SteuererklaerungenCompanion daten) =>
    db.into(db.steuererklaerungen).insertOnConflictUpdate(daten.copyWith(
          steuerjahr: const Value(2026),
          person: Value(person),
        ));

Future<void> _lohn(AppDatenbank db, String person) =>
    db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
          steuerjahr: 2026,
          person: person,
          bruttolohn: const Value(40000),
          lohnsteuer: const Value(6000),
        ));

const _pflicht = SteuererklaerungenCompanion(abgabepflicht: Value('pflicht'));

/// Eine Person, eine Erklärung für 2026 mit Abgabepflicht.
Future<void> _allein(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
  await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
  await _lohn(db, 'Person 1');
  await _erklaerung(db, 'Gemeinsam', _pflicht);
}

/// Markus und Petra mit getrennten Erklärungen für 2026.
Future<void> _zuZweit(AppDatenbank db) async {
  await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
  await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');
  for (final (person, name) in [('Person 1', 'Markus'), ('Person 2', 'Petra')]) {
    await (db.update(db.personen)..where((p) => p.person.equals(person)))
        .write(PersonenCompanion(name: Value(name)));
    await _lohn(db, person);
    await _erklaerung(db, person, _pflicht);
  }
}

Future<void> _haken(AppDatenbank db, int jahr, {String notiz = '', String? kennung}) =>
    db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
          art: 'steuererklaerung',
          kennung: Value(kennung ?? '$jahr'),
          erledigtAm: _tag(2027, 3, 14),
          notiz: Value(notiz),
          bezeichnung: 'Steuererklärung $jahr (Pflichtabgabe)',
          bereich: 'Steuer',
        ));

SteuererklaerungenCompanion _bescheid(double ergebnis, {DateTime? abgegeben}) =>
    SteuererklaerungenCompanion(
      abgegebenAm: Value(abgegeben),
      bescheidVom: Value(_tag(2027, 5, 5)),
      bescheidErgebnis: Value(ergebnis),
    );

/// Startet die App am 10.05.2027 und öffnet „Termine & Fristen“.
Future<AppDatenbank> _oeffne(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) daten, {
  List<Override> dazu = const [],
}) async {
  final db = await starteApp(
    tester,
    vorbereiten: daten,
    uhr: () => DateTime(2027, 5, 10, 8),
    ueberschreiben: dazu,
  );
  await _tippe(tester, find.text('Termine & Fristen'));
  return db;
}

ProviderContainer _anbieter(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)));

void main() {
  group('Abgabe statt Haken', () {
    testWidgets('abhaken, im Verlauf bearbeiten und zurücknehmen', (tester) async {
      final db = await _oeffne(tester, _allein);
      expect(_inTabelle(_titel), findsOneWidget);
      expect(_inTabelle('02.08.2027'), findsOneWidget);

      await _tippe(tester, _symbol(_titel, 'Abhaken'));
      expect(_imDialog('Steuererklärung 2026 abgegeben'), findsOneWidget);
      // Escape schließt, ohne etwas einzutragen.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(_inTabelle(_titel), findsOneWidget);

      await _tippe(tester, _symbol(_titel, 'Abhaken'));
      expect(_inhalt(tester, 'Abgegeben am'), '10.05.2027');
      await tester.enterText(_feld('Abgegeben am'), '08.05.2027');
      await tester.enterText(_feld('Notiz'), 'per ELSTER');
      await _tippe(tester, find.text('Abgabe eintragen'));
      expect(find.byType(Dialog), findsNothing);
      expect(_inTabelle(_titel), findsNothing);
      expect(
        find.text('Die Abgabe der Steuererklärung 2026 ist eingetragen.'),
        findsOneWidget,
      );
      // Der Haken steht an der Erklärung, nicht unter den erledigten Terminen.
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);

      await _verlauf(tester);
      const name = 'Steuererklärung 2026';
      for (final text in [name, '08.05.2027', 'Steuerjahr 2026', 'Steuer', 'per ELSTER']) {
        expect(_inTabelle(text), findsOneWidget, reason: text);
      }

      // Geändert, während der Dialog zu ist: Er zeigt danach den neuen Stand.
      await _tippe(tester, _inTabelle(name));
      expect(_imDialog('Abgabe 2026 bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Notiz'), 'per ELSTER');
      await _tippe(tester, find.text('Abbrechen'));
      await tester.runAsync(() => (db.update(db.steuererklaerungen)).write(
            const SteuererklaerungenCompanion(notiz: Value('Az. 7')),
          ));
      await tester.pumpAndSettle();
      expect(_inTabelle('Az. 7'), findsOneWidget);
      await _tippe(tester, _inTabelle(name));
      expect(_inhalt(tester, 'Notiz'), 'Az. 7');
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _symbol(name, 'Zurücknehmen'));
      expect(find.text('Abgabe zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(find.text('Die Steuererklärung 2026 ist wieder offen.'), findsOneWidget);
      expect(find.text('Noch keine erledigten Termine.'), findsOneWidget);
      await _alle(tester);
      expect(_inTabelle(_titel), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('„Rückgängig“ in der Meldung bringt den Termin zurück', (tester) async {
      await _oeffne(tester, _allein);
      await _tippe(tester, _symbol(_titel, 'Abhaken'));
      await _tippe(tester, find.text('Abgabe eintragen'));
      expect(_inTabelle(_titel), findsNothing);
      await _tippe(tester, find.text('Rückgängig'));
      expect(_inTabelle(_titel), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('bei zwei Erklärungen verschwindet nur die eingetragene', (tester) async {
      await _oeffne(tester, _zuZweit);
      const markus = 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)';
      const petra = 'Steuererklärung 2026 – Petra (Pflichtabgabe – von dir festgelegt)';
      expect(_zeilen(tester, [petra, markus]), [markus, petra]);

      await _tippe(tester, _symbol(petra, 'Abhaken'));
      expect(_imDialog('Steuererklärung 2026 abgegeben – Petra'), findsOneWidget);
      await _tippe(tester, find.text('Abgabe eintragen'));
      expect(_zeilen(tester, [petra, markus]), [markus]);
      await _verlauf(tester);
      expect(_inTabelle('Steuererklärung 2026 – Petra'), findsOneWidget);
      expect(_inTabelle('Steuererklärung 2026 – Markus'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('gibt es sonst nichts, bleibt der Verlauf mit der Abgabe erreichbar',
        (tester) async {
      await _oeffne(
        tester,
        (db) => _erklaerung(
          db,
          'Gemeinsam',
          SteuererklaerungenCompanion(abgegebenAm: Value(_tag(2027, 3, 12))),
        ),
      );
      expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);
      expect(find.text('Noch keine Termine'), findsNothing);
      await _verlauf(tester);
      expect(_inTabelle('Steuererklärung 2026'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('solange das Steuerjahr lädt, sind Haken und Verlauf gesperrt', (tester) async {
      Future<void> daten(AppDatenbank db) async {
        await _zuZweit(db);
        await _erklaerung(
            db, 'Person 2', SteuererklaerungenCompanion(abgegebenAm: Value(_tag(2027, 3, 12))));
      }

      // Die Lage von Markus aus einem ersten Lauf: Lädt das Jahr, gibt es sie
      // sonst noch nicht.
      await _oeffne(tester, daten);
      final offen = _anbieter(tester).read(offeneErklaerungenProvider);
      expect(offen.requireValue.offen, hasLength(1));
      await beendeApp(tester);

      await _oeffne(tester, daten, dazu: [
        offeneErklaerungenProvider.overrideWithValue(offen),
        jahresrahmenProvider(2026).overrideWithValue(const AsyncLoading()),
      ]);
      IconButton knopf(String tooltip) => tester.widget<IconButton>(
          find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)));
      expect(knopf('Abhaken').onPressed, isNull);
      await _verlauf(tester);
      expect(knopf('Zurücknehmen').onPressed, isNull);
      await _tippe(tester, _inTabelle('Steuererklärung 2026 – Petra'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });
  });

  testWidgets('ein Klick stellt erst das Steuerjahr des Termins ein', (tester) async {
    Future<void> daten(AppDatenbank db) async {
      await _allein(db);
      await _erklaerung(db, 'Gemeinsam', _bescheid(-450));
      await db.setzeEinstellung(Einstellung.steuerjahr, '2027');
    }

    final db = await _oeffne(tester, daten);
    for (final titel in [_pruefen, _zahlen]) {
      expect(_anbieter(tester).read(steuerjahrProvider), 2027);
      await _tippe(tester, _inTabelle(titel));
      expect(find.byType(SteuerScreen), findsOneWidget, reason: titel);
      expect(_anbieter(tester).read(steuerjahrProvider), 2026, reason: titel);
      await tester.runAsync(() => db.setzeEinstellung(Einstellung.steuerjahr, '2027'));
      await _tippe(tester, find.text('Termine & Fristen'));
    }
    await beendeApp(tester);
  });

  group('Verlauf', () {
    testWidgets('mit einem Bescheid lässt sich die Abgabe ansehen, aber nicht zurücknehmen',
        (tester) async {
      await _oeffne(tester, (db) async {
        await _allein(db);
        await _erklaerung(db, 'Gemeinsam', _bescheid(300, abgegeben: _tag(2027, 3, 12)));
        await db.setzeEinstellung(Einstellung.steuerjahr, '2027');
      });
      await _verlauf(tester);
      const name = 'Steuererklärung 2026';
      await _tippe(tester, _inTabelle(name));
      expect(_imDialog('Abgabe 2026 bearbeiten'), findsOneWidget);
      expect(_imDialog('Zurücknehmen'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _symbol(name, 'Zurücknehmen'));
      expect(find.byType(Dialog), findsNothing);
      expect(
        find.text('Für 2026 ist schon ein Bescheid eingetragen. Entferne ihn zuerst im Modul '
            'Steuer.'),
        findsOneWidget,
      );
      // Der Knopf wirkt auch aus einem anderen Modul.
      await _tippe(tester, find.text('Verträge'));
      await _tippe(tester, find.text('Öffnen'));
      expect(find.byType(SteuerScreen), findsOneWidget);
      expect(_anbieter(tester).read(steuerjahrProvider), 2026);
      await beendeApp(tester);
    });

    testWidgets('bei zwei Erklärungen nennt die Sperre die Person', (tester) async {
      await _oeffne(tester, (db) async {
        await _zuZweit(db);
        await _erklaerung(db, 'Person 1', _bescheid(300, abgegeben: _tag(2027, 3, 12)));
      });
      await _verlauf(tester);
      await _tippe(tester, _symbol('Steuererklärung 2026 – Markus', 'Zurücknehmen'));
      expect(
        find.text('Für 2026 ist bei Markus schon ein Bescheid eingetragen. Entferne ihn zuerst '
            'im Modul Steuer.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('ein früherer Haken gilt bei zwei Erklärungen für beide', (tester) async {
      final db = await _oeffne(tester, (db) async {
        await _zuZweit(db);
        await _haken(db, 2026, notiz: 'alt');
      });
      expect(find.textContaining('Steuererklärung 2026'), findsNothing);
      await _verlauf(tester);
      const name = 'Steuererklärung 2026 (Pflichtabgabe)';
      expect(_inTabelle(name), findsOneWidget);
      expect(_inTabelle('Steuerjahr 2026'), findsOneWidget);

      await _tippe(tester, _inTabelle(name));
      expect(_imDialog('Gilt für Markus und Petra.'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      await _tippe(tester, _symbol(name, 'Zurücknehmen'));
      expect(find.text('Abgabe zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(
        find.text('Die Steuererklärungen 2026 von Markus und Petra sind wieder offen.'),
        findsOneWidget,
      );
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      await _alle(tester);
      for (final wer in ['Markus', 'Petra']) {
        expect(
          _inTabelle('Steuererklärung 2026 – $wer (Pflichtabgabe – von dir festgelegt)'),
          findsOneWidget,
        );
      }
      await beendeApp(tester);
    });

    testWidgets('beim Bearbeiten wird aus dem früheren Haken je Erklärung eine Zeile',
        (tester) async {
      await _oeffne(tester, (db) async {
        await _zuZweit(db);
        await _haken(db, 2026);
      });
      await _verlauf(tester);
      await _tippe(tester, _inTabelle('Steuererklärung 2026 (Pflichtabgabe)'));
      await tester.enterText(_feld('Notiz'), 'Az. 1');
      await _tippe(tester, find.text('Speichern'));
      expect(
        _zeilen(tester, [
          'Steuererklärung 2026 (Pflichtabgabe)',
          'Steuererklärung 2026 – Petra',
          'Steuererklärung 2026 – Markus',
        ]),
        ['Steuererklärung 2026 – Markus', 'Steuererklärung 2026 – Petra'],
      );
      expect(_inTabelle('Az. 1'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('ein Haken von vor 2026 lässt sich entfernen, ebenso einer ohne lesbares Jahr',
        (tester) async {
      final db = await _oeffne(tester, (db) async {
        await _allein(db);
        await _haken(db, 2025);
        await _haken(db, 2024, kennung: 'neu');
      });
      await _verlauf(tester);
      await _tippe(tester, _symbol('Steuererklärung 2025 (Pflichtabgabe)', 'Zurücknehmen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(
        find.text('Der Haken für die Steuererklärung 2025 ist zurückgenommen.'),
        findsOneWidget,
      );

      const unlesbar = 'Steuererklärung 2024 (Pflichtabgabe)';
      expect(_inTabelle('–'), findsWidgets);
      await _tippe(tester, _inTabelle(unlesbar));
      expect(_imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(tester, _symbol(unlesbar, 'Zurücknehmen'));
      expect(_inTabelle(unlesbar), findsNothing);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('neben einer eingetragenen Abgabe steht der frühere Haken nicht im Verlauf',
        (tester) async {
      final db = await _oeffne(tester, (db) async {
        await _allein(db);
        await _haken(db, 2026, notiz: 'alt');
        await _erklaerung(db, 'Gemeinsam',
            SteuererklaerungenCompanion(abgegebenAm: Value(_tag(2027, 4, 1))));
      });
      await _verlauf(tester);
      const haken = 'Steuererklärung 2026 (Pflichtabgabe)';
      expect(_inTabelle('Steuererklärung 2026'), findsOneWidget);
      expect(_inTabelle(haken), findsNothing);

      // Ohne die Abgabe gilt er wieder und ist zu sehen und zurückzunehmen.
      await tester.runAsync(() => db.update(db.steuererklaerungen).write(
            const SteuererklaerungenCompanion(abgegebenAm: Value(null)),
          ));
      await tester.pumpAndSettle();
      expect(_inTabelle('Steuererklärung 2026'), findsNothing);
      await _tippe(tester, _symbol(haken, 'Zurücknehmen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('am selben Tag: Termine, Erklärungen, einmalige Posten; die Suche trifft alle',
        (tester) async {
      final am = _tag(2027, 5, 8);
      await _oeffne(tester, (db) async {
        await _zuZweit(db);
        for (final (person, notiz) in [('Person 2', 'Az. 2'), ('Person 1', 'Az. 1')]) {
          await _erklaerung(
            db,
            person,
            SteuererklaerungenCompanion(abgegebenAm: Value(am), notiz: Value(notiz)),
          );
        }
        await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: 'Heizöl',
              betrag: -80,
              faelligAm: Value(am),
              bezahltAm: Value(am),
            ));
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '77', anlass: '2027-05-08'),
          erledigtAm: am,
          bezeichnung: 'Ölwechsel',
          bereich: 'Mobilität',
        );
      });
      await _verlauf(tester);
      const reihe = [
        'Ölwechsel',
        'Steuererklärung 2026 – Markus',
        'Steuererklärung 2026 – Petra',
        'Abrechnung: Heizöl',
      ];
      expect(_zeilen(tester, reihe.reversed), reihe);
      await tester.enterText(find.byType(TextField).first, 'az. 2');
      await tester.pumpAndSettle();
      expect(_zeilen(tester, reihe), ['Steuererklärung 2026 – Petra']);
      await beendeApp(tester);
    });
  });

  group('Termine nach dem Bescheid', () {
    for (final (titel, hinweis) in [
      (
        _pruefen,
        'Geschätzt aus dem Bescheiddatum. Maßgeblich ist die Rechtsbehelfsbelehrung im '
            'Bescheid. Ein Einspruch muss an diesem Tag beim Finanzamt sein.',
      ),
      (
        _zahlen,
        'Im Bescheid steht der genaue Zahlungstag; er geht vor. Auch wenn du Einspruch '
            'einlegst, musst du zunächst zahlen, außer das Finanzamt setzt die Zahlung auf '
            'Antrag aus.',
      ),
    ]) {
      testWidgets('„$titel“ hakt der gewöhnliche Dialog mit einem Hinweis ab', (tester) async {
        final db = await _oeffne(tester, (db) async {
          await _allein(db);
          await _erklaerung(db, 'Gemeinsam', _bescheid(-450));
        });
        await _tippe(tester, _symbol(titel, 'Abhaken'));
        expect(_imDialog('Termin erledigt'), findsOneWidget);
        expect(_imDialog('„$titel“ am 10.06.2027'), findsOneWidget);
        expect(_imDialog(hinweis), findsOneWidget);
        await _tippe(tester, find.text('Abbrechen'));

        // Neuer Bescheid, während der Dialog zu ist: Er nennt danach den neuen Tag.
        await tester.runAsync(() => (db.update(db.steuererklaerungen))
            .write(SteuererklaerungenCompanion(bescheidVom: Value(_tag(2027, 5, 12)))));
        await tester.pumpAndSettle();
        await _tippe(tester, _symbol(titel, 'Abhaken'));
        final neu = datumText(einspruchsende(bekanntgabe(_tag(2027, 5, 12))));
        expect(neu, isNot('10.06.2027'));
        expect(_imDialog('„$titel“ am $neu'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(find.text('„$titel“ ist erledigt.'), findsOneWidget);
        expect(_inTabelle(titel), findsNothing);
        await _tippe(tester, find.text('Rückgängig'));
        expect(_inTabelle(titel), findsOneWidget);
        await beendeApp(tester);
      });
    }
  });

  testWidgets('ein gekürzter Titel steht ganz im Tooltip, auch bei 1100 × 700', (tester) async {
    const lang = 'Steuererklärung 2026 – Markus (Pflichtabgabe – mehrere Arbeitgeber)';
    const termin = 'Ein eigener Termin, dessen Name für seine Spalte viel zu lang ist und endet';
    await _oeffne(tester, (db) async {
      await _zuZweit(db);
      await _erklaerung(db, 'Person 1',
          const SteuererklaerungenCompanion(abgabepflicht: Value(null)));
      await db.into(db.steuerpersonen).insert(SteuerpersonenCompanion.insert(
            steuerjahr: 2026,
            person: 'Person 1',
            mehrereArbeitgeber: const Value(true),
          ));
      await _erklaerung(db, 'Person 2', _bescheid(300, abgegeben: _tag(2027, 5, 8)));
      await db.into(db.termine).insert(TermineCompanion.insert(
            datum: _tag(2027, 6, 1),
            termin: termin,
            notiz: const Value('Unterlagen im Schrank'),
          ));
    });
    // Breit genug steht er ganz da und braucht keinen.
    tester.view.physicalSize = const Size(1900, 960);
    await tester.pumpAndSettle();
    expect(_inTabelle(lang), findsOneWidget);
    expect(find.byTooltip(lang), findsNothing);

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip(lang), findsOneWidget);
    // Mit einer Notiz bleibt es in der Tabelle bei deren Tooltip.
    expect(
      find.descendant(of: find.byType(Datentabelle), matching: find.byTooltip(termin)),
      findsNothing,
    );
    expect(find.byTooltip('Unterlagen im Schrank'), findsOneWidget);
    await _verlauf(tester);
    expect(tester.takeException(), isNull);
    expect(_inTabelle('Steuererklärung 2026 – Petra'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Kennzahl „Nächster Termin“ zeigt einen gekürzten Titel ganz im Tooltip',
      (tester) async {
    const titel = 'Steuererklärung 2026 – Markus (Pflichtabgabe – von dir festgelegt)';
    await _oeffne(tester, _zuZweit);
    final karte = find.widgetWithText(KpiKarte, 'Nächster Termin');
    expect(tester.widget<KpiKarte>(karte).zusatz, titel);
    final hinweis = find.ancestor(of: karte, matching: find.byTooltip(titel));
    final zusatz = find.descendant(of: karte, matching: find.text(titel));
    bool gekuerzt() => tester.renderObject<RenderParagraph>(zusatz).didExceedMaxLines;
    for (final (fenster, passt) in [
      (const Size(1100, 700), false),
      (const Size(1600, 1100), false),
      (const Size(2200, 1100), true),
    ]) {
      tester.view.physicalSize = fenster;
      await tester.pumpAndSettle();
      expect(gekuerzt(), !passt, reason: '$fenster');
      expect(hinweis, passt ? findsNothing : findsOneWidget, reason: '$fenster');
    }
    // Was in seine Karte passt, braucht keinen.
    for (final name in ['Dringend', 'Bald', 'Geplant']) {
      expect(
        find.ancestor(of: find.widgetWithText(KpiKarte, name), matching: find.byType(Tooltip)),
        findsNothing,
        reason: name,
      );
    }
    await beendeApp(tester);
  });
}
