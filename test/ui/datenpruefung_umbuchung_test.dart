// „Daten prüfen“: eine Buchung mit eigenem Konto als Gegenkonto zur Umbuchung
// machen, und welche Konten „Zuordnen …“ an Stichwort und Vertrag anbietet.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/konten/konten.dart'
    show bestandskontoName, kontoartGirokonto, kontoartTagesgeld;
import 'package:finanzplanung/ui/einstellungen/datenpruefung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart'
    show kontostaendeLadenProvider;
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungen_anbieter.dart' show festgehaltenProvider;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

const _knopftext = 'Zur Umbuchung machen …';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _knopf(String text) => find.widgetWithText(TextButton, text);

Finder _imDialog(Finder finder) =>
    find.descendant(of: find.byType(AlertDialog), matching: finder);

/// Öffnet „Daten prüfen“ wie die Einstellungen und wartet, bis die Prüfung
/// gelaufen ist.
Future<void> _oeffne(WidgetTester tester, {List<Befund>? befunde}) async {
  unawaited(zeigeDatenpruefung(tester.element(find.byType(AppShell)), befunde: befunde));
  await tester.pumpAndSettle();
}

Future<void> _schliessen(WidgetTester tester) =>
    _tippe(tester, find.widgetWithText(FilledButton, 'Schließen'));

/// Startet die App bei 1100 × 700.
Future<AppDatenbank> _starte(
  WidgetTester tester, {
  required Future<void> Function(AppDatenbank db) vorbereiten,
  TestSicherung? sicherung,
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(
    tester,
    vorbereiten: vorbereiten,
    sicherung: sicherung,
    ueberschreiben: ueberschreiben,
  );
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  return db;
}

Future<int> _konto(
  AppDatenbank db,
  String name, {
  String art = kontoartGirokonto,
  int position = 2,
  double? anfangsstand,
  DateTime? anfangsstandAm,
}) =>
    db.into(db.konten).insert(KontenCompanion.insert(
          name: name,
          art: art,
          position: Value(position),
          anfangsstand: Value(anfangsstand),
          anfangsstandAm: Value(anfangsstandAm),
        ));

/// Eine Buchung auf dem Konto aus der Umstellung.
Future<int> _buchung(
  AppDatenbank db, {
  required DateTime datum,
  required String beschreibung,
  required double betrag,
  required int gegenkonto,
  String typ = buchungstypAusgabe,
  String kategorie = 'Lebensmittel',
}) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: beschreibung,
          kategorie: kategorie,
          typ: typ,
          betrag: betrag,
          kontoId: const Value(1),
          gegenkontoId: Value(gegenkonto),
        ));

/// Zwei Ausgaben und eine Einnahme mit „Giro Alltag“ als Gegenkonto.
Future<void> _dreiBuchungen(AppDatenbank db) async {
  final alltag = await _konto(db, 'Giro Alltag');
  await _buchung(db,
      datum: DateTime.utc(2026, 9, 22),
      beschreibung: 'Blumen Wochenmarkt',
      betrag: 27.5,
      gegenkonto: alltag);
  await _buchung(db,
      datum: DateTime.utc(2026, 10, 2),
      beschreibung: 'Bäckerei am Markt',
      betrag: 6.4,
      gegenkonto: alltag);
  await _buchung(db,
      datum: DateTime.utc(2026, 7, 4),
      beschreibung: 'Gutschrift Jana',
      betrag: 500,
      typ: buchungstypEinnahme,
      kategorie: 'Nebeneinkommen',
      gegenkonto: alltag);
}

const _ausgabenTitel = '2 Ausgaben mit dem Gegenkonto „Giro Alltag“';
const _einnahmeTitel = '1 Einnahme mit dem Gegenkonto „Giro Alltag“';

Finder _karte(String titel) => find.ancestor(
      of: find.text(titel),
      matching: find.byWidgetPredicate((w) => w is DecoratedBox),
    );

/// Der Knopf auf der Karte mit dem Titel [titel].
Finder _knopfAuf(String titel, String text) =>
    find.descendant(of: _karte(titel).first, matching: _knopf(text));

Future<BuchungZeile> _lies(WidgetTester tester, AppDatenbank db, String beschreibung) async =>
    (await tester.runAsync(() => db.select(db.buchungen).get()))!
        .singleWhere((b) => b.beschreibung == beschreibung);

void main() {
  testWidgets('Knopf Zur Umbuchung machen an der Karte, gesperrt beim Laden der Kontostände',
      (tester) async {
    for (final laedt in [false, true]) {
      await _starte(
        tester,
        vorbereiten: _dreiBuchungen,
        ueberschreiben: [if (laedt) kontostaendeLadenProvider.overrideWithValue(true)],
      );
      await _oeffne(tester);

      expect(find.text(_ausgabenTitel), findsOneWidget);
      expect(find.text(_einnahmeTitel), findsOneWidget);
      for (final titel in [_ausgabenTitel, _einnahmeTitel]) {
        final knopf = _knopfAuf(titel, _knopftext);
        expect(knopf, findsOneWidget, reason: titel);
        expect(
          tester.widget<TextButton>(knopf).onPressed,
          laedt ? isNull : isNotNull,
          reason: '$titel, lädt: $laedt',
        );
      }
      await _schliessen(tester);
      await beendeApp(tester);
    }

    // Eine Buchung, die ihr eigenes Konto als Gegenkonto nennt, ist kein
    // Hinweis: Zur Umbuchung gemacht, hätte sie keine Gegenseite.
    await _starte(
      tester,
      vorbereiten: (db) => _buchung(db,
          datum: DateTime.utc(2026, 9, 22),
          beschreibung: 'Blumen Wochenmarkt',
          betrag: 27.5,
          gegenkonto: 1),
    );
    await _oeffne(tester);
    expect(find.text('1 Ausgabe mit dem Gegenkonto „$bestandskontoName“'), findsNothing);
    expect(_knopf(_knopftext), findsNothing);
    await _schliessen(tester);
    await beendeApp(tester);

    // Ohne die Abhilfe an der Karte fehlt der Knopf.
    await _starte(tester, vorbereiten: _dreiBuchungen);
    await _oeffne(tester, befunde: [
      Befund(
        art: Befundart.bewegungAnEigenesKonto,
        bezug: 'Giro Alltag',
        buchungstyp: buchungstypAusgabe,
        zeilen: const [
          Befundzeile(tabelle: Prueftabelle.buchungen, kennung: '1', bezeichnung: 'Blumen'),
        ],
        abhilfen: const {},
      ),
    ]);
    expect(_knopf(_knopftext), findsNothing);
    await _schliessen(tester);
    await beendeApp(tester);
  });

  testWidgets('Rückfrage für Abbuchung und Eingang mit drei Absätzen', (tester) async {
    await _starte(tester, vorbereiten: _dreiBuchungen);
    await _oeffne(tester);

    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    expect(_imDialog(find.text('Zur Umbuchung machen?')), findsOneWidget);
    expect(
      _imDialog(find.text('„Blumen Wochenmarkt“ vom 22.09.2026 über ${euro(27.5)} wird zur '
          'Umbuchung (Abgang) auf „Giro Alltag“.\n\nDanach zählt die Buchung nicht mehr als '
          'Ausgabe: Die Ausgaben unter „Lebensmittel“ im September 2026 sinken um '
          '${euro(27.5)}, im Budget ebenso; die Sparquote ändert sich. Der Kontostand von '
          '„$bestandskontoName“ bleibt gleich.\n\nFehlt auf „Giro Alltag“ der passende Eingang, '
          'zeigt das Haushaltsbuch danach „Gegenbuchung fehlt“.')),
      findsOneWidget,
    );
    // Kein Kästchen, ohne archiviertes Jahr kein Band; Knöpfe „Abbrechen“, „Umstellen“.
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(Hinweisband), findsNothing);
    expect(
      [
        for (final k in tester.widgetList<TextButton>(_imDialog(find.byType(TextButton))))
          (k.child! as Text).data,
      ],
      ['Abbrechen', 'Umstellen'],
    );
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));

    await _tippe(tester, _knopfAuf(_einnahmeTitel, _knopftext));
    expect(
      _imDialog(find.text('„Gutschrift Jana“ vom 04.07.2026 über ${euro(500)} wird zur '
          'Umbuchung (Zugang) von „Giro Alltag“.\n\nDanach zählt die Buchung nicht mehr als '
          'Einnahme: Die Einnahmen unter „Nebeneinkommen“ im Juli 2026 sinken um ${euro(500)}; '
          'die Sparquote ändert sich. Der Kontostand von „$bestandskontoName“ bleibt gleich.'
          '\n\nFehlt auf „Giro Alltag“ die passende Abbuchung, zeigt das Haushaltsbuch danach '
          '„Gegenbuchung fehlt“.')),
      findsOneWidget,
    );
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));
    await _schliessen(tester);
    await beendeApp(tester);

    // Liegt die Buchung in einem archivierten Jahr, warnt das Band davor.
    await _starte(
      tester,
      vorbereiten: _dreiBuchungen,
      ueberschreiben: [
        festgehaltenProvider.overrideWithValue((jahre: const [2026], staende: const [])),
      ],
    );
    await _oeffne(tester);
    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    final band = tester.widget<Hinweisband>(_imDialog(find.byType(Hinweisband)));
    expect(band.typ, StatusTyp.warnung);
    expect(band.text, contains('2026'));
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));
    await _schliessen(tester);
    await beendeApp(tester);
  });

  testWidgets('hat die Buchung einen Steuerbeleg, sagt ein Band, dass er bleibt', (tester) async {
    const band = 'Der Steuerbeleg zu dieser Buchung bleibt und zählt weiter, ist aber nicht mehr '
        'mit ihr verbunden.';
    Future<void> daten(AppDatenbank db) async {
      await _dreiBuchungen(db);
      final blumen = await (db.select(db.buchungen)
            ..where((b) => b.beschreibung.equals('Blumen Wochenmarkt')))
          .getSingle();
      await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: DateTime.utc(2026, 9, 22),
            beschreibung: 'Blumen',
            steuerkategorie: 'Haushaltsnahe Dienstleistungen',
            betrag: 27.5,
            herkunft: const Value(belegherkunftBuchung),
            buchungId: Value(blumen.id),
          ));
    }

    List<(StatusTyp, String)> baender() => [
          for (final b in tester.widgetList<Hinweisband>(_imDialog(find.byType(Hinweisband))))
            (b.typ, b.text),
        ];

    final db = await _starte(tester,
        vorbereiten: daten,
        sicherung: TestSicherung(datei: '$testDatenordner\\finanzplanung.sqlite'));
    await _oeffne(tester);
    // Die Einnahme hat keinen Beleg.
    await _tippe(tester, _knopfAuf(_einnahmeTitel, _knopftext));
    expect(baender(), isEmpty);
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));

    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    expect(baender(), [(StatusTyp.info, band)]);
    await _tippe(tester, _imDialog(_knopf('Umstellen')));
    expect(find.text('„Blumen Wochenmarkt“ ist jetzt eine Umbuchung.'), findsOneWidget);
    final beleg = (await tester.runAsync(() => db.select(db.steuerbelege).getSingle()))!;
    expect((beleg.buchungId, beleg.herkunft, beleg.betrag), (null, null, 27.5));
    // Die nächste Buchung der Karte hat keinen.
    await _tippe(
      tester,
      _knopfAuf('1 Ausgabe mit dem Gegenkonto „Giro Alltag“', _knopftext),
    );
    expect(baender(), isEmpty);
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));
    await _schliessen(tester);
    await beendeApp(tester);

    // In einem archivierten Jahr steht das Band unter der Warnung.
    await _starte(tester, vorbereiten: daten, ueberschreiben: [
      festgehaltenProvider.overrideWithValue((jahre: const [2026], staende: const [])),
    ]);
    await _oeffne(tester);
    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    expect([for (final (typ, _) in baender()) typ], [StatusTyp.warnung, StatusTyp.info]);
    expect(baender().last.$2, band);
    expect(tester.takeException(), isNull);
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));
    await _schliessen(tester);
    await beendeApp(tester);
  });

  testWidgets('Bestätigen: Sicherung, Spalten, Karte nennt eine Buchung weniger', (tester) async {
    final sicherung = TestSicherung(datei: '$testDatenordner\\finanzplanung.sqlite');
    final db = await _starte(tester, vorbereiten: _dreiBuchungen, sicherung: sicherung);
    await _oeffne(tester);

    // Abbrechen ändert nichts.
    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    await _tippe(tester, _imDialog(_knopf('Abbrechen')));
    expect(sicherung.aufrufe, isNot(contains('sichere')));
    expect((await _lies(tester, db, 'Blumen Wochenmarkt')).typ, buchungstypAusgabe);

    // Die älteste Buchung der Karte wird umgestellt.
    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    await _tippe(tester, _imDialog(_knopf('Umstellen')));

    expect(find.text('„Blumen Wochenmarkt“ ist jetzt eine Umbuchung.'), findsOneWidget);
    expect(sicherung.aufrufe, contains('sichere'));
    final blumen = await _lies(tester, db, 'Blumen Wochenmarkt');
    expect(
      (blumen.typ, blumen.kategorie, blumen.vorherTyp, blumen.vorherKategorie),
      (buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, buchungstypAusgabe, 'Lebensmittel'),
    );
    final baeckerei = await _lies(tester, db, 'Bäckerei am Markt');
    // Konto, Datum, Betrag und Gegenkonto bleiben.
    expect(
      (blumen.kontoId, blumen.datum, blumen.betrag, blumen.gegenkontoId),
      (1, DateTime.utc(2026, 9, 22), 27.5, baeckerei.gegenkontoId),
    );
    expect(baeckerei.typ, buchungstypAusgabe);
    expect(find.text(_ausgabenTitel), findsNothing);
    expect(find.text('1 Ausgabe mit dem Gegenkonto „Giro Alltag“'), findsOneWidget);
    expect(find.text('Das hat nicht geklappt'), findsNothing);

    // Der Eingang wird zur Umbuchung (Zugang).
    await _tippe(tester, _knopfAuf(_einnahmeTitel, _knopftext));
    await _tippe(tester, _imDialog(_knopf('Umstellen')));
    expect(find.text('„Gutschrift Jana“ ist jetzt eine Umbuchung.'), findsOneWidget);
    final jana = await _lies(tester, db, 'Gutschrift Jana');
    expect(
      (jana.typ, jana.kategorie, jana.vorherTyp, jana.vorherKategorie),
      (
        buchungstypUmbuchungZugang,
        buchungskategorieUmbuchung,
        buchungstypEinnahme,
        'Nebeneinkommen',
      ),
    );
    expect(find.text(_einnahmeTitel), findsNothing);
    await _schliessen(tester);
    await beendeApp(tester);
  });

  testWidgets('ist die Buchung inzwischen anders, wird nichts umgestellt', (tester) async {
    final sicherung = TestSicherung(datei: '$testDatenordner\\finanzplanung.sqlite');
    final db = await _starte(tester, vorbereiten: _dreiBuchungen, sicherung: sicherung);
    await _oeffne(tester);

    await _tippe(tester, _knopfAuf(_einnahmeTitel, _knopftext));
    // Zwischen Rückfrage und Bestätigen wird die Einnahme eine Erstattung.
    await tester.runAsync(() async {
      final jana = (await db.select(db.buchungen).get())
          .singleWhere((b) => b.beschreibung == 'Gutschrift Jana');
      await (db.update(db.buchungen)..where((b) => b.id.equals(jana.id)))
          .write(const BuchungenCompanion(typ: Value(buchungstypErstattung)));
    });
    await _tippe(tester, _imDialog(_knopf('Umstellen')));

    expect(find.text('Nichts umgestellt – die Buchung ist inzwischen anders.'), findsOneWidget);
    final jana = await _lies(tester, db, 'Gutschrift Jana');
    expect((jana.typ, jana.vorherTyp), (buchungstypErstattung, null));
    await _schliessen(tester);
    await beendeApp(tester);
  });

  testWidgets('ohne Sicherung wird nichts umgestellt', (tester) async {
    // Ohne Datei legt der Sicherungsdienst der Tests keine Sicherung an.
    final db = await _starte(tester, vorbereiten: _dreiBuchungen);
    await _oeffne(tester);

    await _tippe(tester, _knopfAuf(_ausgabenTitel, _knopftext));
    await _tippe(tester, _imDialog(_knopf('Umstellen')));

    expect(find.text('Das hat nicht geklappt'), findsOneWidget);
    expect(
      find.text('Die Sicherung ließ sich nicht anlegen – es wurde nichts umgestellt.'),
      findsOneWidget,
    );
    expect(find.textContaining('ist jetzt eine Umbuchung'), findsNothing);
    final blumen = await _lies(tester, db, 'Blumen Wochenmarkt');
    expect((blumen.typ, blumen.kategorie, blumen.vorherTyp), (
      buchungstypAusgabe,
      'Lebensmittel',
      null,
    ));
    expect(find.text(_ausgabenTitel), findsOneWidget);
    await _schliessen(tester);
    await beendeApp(tester);
  });

  group('übrige Karten unverändert', () {
    testWidgets('die übrigen Karten tragen ihre bisherigen Knöpfe', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await _dreiBuchungen(db);
        // Eine Einnahme unter einer Ausgabenkategorie ohne Gegenkonto.
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 3),
              beschreibung: 'Rückgabe',
              kategorie: 'Lebensmittel',
              typ: buchungstypEinnahme,
              betrag: 12.5,
              kontoId: const Value(1),
            ));
        // Eine Ausgabe, deren Gegenkonto es nicht gibt.
        await _buchung(db,
            datum: DateTime.utc(2026, 11, 4),
            beschreibung: 'Übertrag',
            betrag: 40,
            gegenkonto: 99);
      });
      await _oeffne(tester);

      expect(
        _knopfAuf('1 Buchung nennt ein Konto, das es nicht gibt', 'Verweis entfernen'),
        findsOneWidget,
      );
      expect(
        _knopfAuf('1 Buchung nennt ein Konto, das es nicht gibt', 'Zuordnen …'),
        findsNothing,
      );
      expect(_knopf('Als Erstattung führen …'), findsOneWidget);
      expect(_knopf(_knopftext), findsNWidgets(2));
      await _schliessen(tester);
      await beendeApp(tester);
    });

    testWidgets('Zuordnen an Stichwort und Vertrag bietet die Konten nach Feld an',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await _konto(db, 'Tagesgeld Beispielbank',
            art: kontoartTagesgeld,
            position: 3,
            anfangsstand: 1000,
            anfangsstandAm: DateTime.utc(2026));
        await _konto(db, 'Tagesgeld neu', art: kontoartTagesgeld, position: 4);
        await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 100,
              stichwort: 'Sparplan Muster',
              kategorie: 'Sparen & Vorsorge',
              gegenkontoId: const Value(77),
            ));
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Bausparen Muster',
              kategorie: 'Sparen & Vorsorge',
              betrag: 50,
              intervall: 'monatlich',
              zielkontoId: const Value(78),
            ));
      });
      await _oeffne(tester);

      List<String?> konten() => [
            for (final i in tester
                .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
                .items!)
              (i.child as Text).data,
          ];

      // Stichwort mit einer Ausgabenkategorie: jedes offene Sparkonto.
      await _tippe(
        tester,
        _knopfAuf('1 Stichwort nennt ein Gegenkonto, das es nicht gibt', 'Zuordnen …'),
      );
      expect(konten(), ['Tagesgeld Beispielbank', 'Tagesgeld neu']);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

      // Vertrag: nur ein offenes Sparkonto mit Anfangsstand.
      await _tippe(
        tester,
        _knopfAuf('1 Vertrag nennt ein Konto, das es nicht gibt', 'Zuordnen …'),
      );
      expect(konten(), ['Tagesgeld Beispielbank']);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _schliessen(tester);
      await beendeApp(tester);
    });
  });
}
