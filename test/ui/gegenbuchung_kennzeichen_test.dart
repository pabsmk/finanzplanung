import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm, Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'test_app.dart';

const _kennzeichen = 'Gegenbuchung fehlt';

// Die Formatierer setzen vor „€“ ein geschütztes Leerzeichen.
const _eur = ' €';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Stellt das Fenster auf 1100 × 700 und öffnet das Haushaltsbuch.
Future<void> _oeffneHaushaltsbuch(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  await _tippe(tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text('Haushaltsbuch')));
}

/// Zeigt das ganze Jahr auf dem Konto [eintrag] des Kontofilters.
Future<void> _ganzesJahrAuf(WidgetTester tester, String eintrag) async {
  await _tippe(tester, find.text('Ganzes Jahr'));
  await _tippe(tester, find.textContaining('Konto: '));
  await _tippe(tester, find.widgetWithText(MenuItemButton, eintrag));
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

/// Die Tabellenzeile mit der Beschreibung [beschreibung]; bei mehreren die
/// [nr]-te.
Finder _zeile(String beschreibung, [int nr = 0]) =>
    find.ancestor(of: find.text(beschreibung), matching: find.byType(InkWell)).at(nr);

Finder _kennzeichenIn(Finder zeile) =>
    find.descendant(of: zeile, matching: find.text(_kennzeichen));

Tooltip _tooltip(WidgetTester tester, Finder kennzeichen) => tester
    .widget<Tooltip>(find.ancestor(of: kennzeichen, matching: find.byType(Tooltip)).first);

/// Die ids der Buchungen mit „Gegenbuchung fehlt“ laut Anbieter.
Future<Set<int>> _fehlend(WidgetTester tester) async {
  final abo = _container(tester).listen(gegenbuchungslageProvider, (_, _) {});
  await tester.pumpAndSettle();
  final wert = abo.read();
  abo.close();
  return wert.requireValue.fehlend;
}

Future<int> _buchung(
  WidgetTester tester,
  AppDatenbank db, {
  required int konto,
  required DateTime datum,
  required String beschreibung,
  required String typ,
  String kategorie = buchungskategorieUmbuchung,
  double betrag = 100,
  int? gegenkonto,
  String? vorherTyp,
  String? vorherKategorie,
}) async {
  final id = await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: datum,
        beschreibung: beschreibung,
        kategorie: kategorie,
        typ: typ,
        betrag: betrag,
        kontoId: Value(konto),
        gegenkontoId: Value(gegenkonto),
        vorherTyp: Value(vorherTyp),
        vorherKategorie: Value(vorherKategorie),
      )));
  await tester.pumpAndSettle();
  return id!;
}

/// Ein Haushalt mit „Giro“ (das Konto aus der Umstellung) und, wenn
/// [mitTagesgeld], „Tagesgeld“; beide mit Anfangsstand am 01.01.2026.
Future<(AppDatenbank, int?)> _starte(
  WidgetTester tester, {
  DateTime Function()? stichtag,
  bool mitTagesgeld = true,
}) async {
  int? tagesgeld;
  final tag = stichtag ?? () => DateTime.utc(2026, 11, 20);
  final db = await starteApp(
    tester,
    uhr: () => DateTime(tag().year, tag().month, tag().day, 8),
    ueberschreiben: [stichtagProvider.overrideWith((ref) => tag())],
    vorbereiten: (db) async {
      await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
        name: const Value('Giro'),
        art: const Value(kontoartGirokonto),
        anfangsstand: const Value(1000),
        anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
      ));
      if (mitTagesgeld) {
        tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
              name: 'Tagesgeld',
              art: kontoartTagesgeld,
              anfangsstand: const Value(5000),
              anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
              position: const Value(1),
            ));
      }
    },
  );
  return (db, tagesgeld);
}

void main() {
  testWidgets('Beispielhaushalt zeigt das Kennzeichen an beiden Zugängen auf Karte alt',
      (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _oeffneHaushaltsbuch(tester);
    final zugaenge = (await tester.runAsync(() => (db.select(db.buchungen)
          ..where((b) => b.kontoId.equals(k.karteAlt) & b.typ.equals(buchungstypUmbuchungZugang))
          ..orderBy([(b) => OrderingTerm(expression: b.datum)]))
        .get()))!;
    expect([for (final b in zugaenge) b.datum],
        [DateTime.utc(2026, 1, 12), DateTime.utc(2026, 4, 3)]);
    // Sonst fehlt keiner Buchung des Beispielhaushalts die Gegenbuchung.
    expect(await _fehlend(tester), {for (final b in zugaenge) b.id});

    await _ganzesJahrAuf(tester, 'Karte alt (geschlossen am 31.03.2026)');
    expect(find.text(_kennzeichen), findsNWidgets(2));
    final meldungen = <String?>{};
    for (final nr in [0, 1]) {
      final kennzeichen = _kennzeichenIn(_zeile('Ausgleich von Giro Alltag', nr));
      expect(kennzeichen, findsOneWidget);
      final tooltip = _tooltip(tester, kennzeichen);
      meldungen.add(tooltip.message);
      expect(tooltip.constraints?.maxWidth, 420);
      final text = tester.widget<Text>(kennzeichen);
      final theme = Theme.of(tester.element(kennzeichen));
      expect(text.style?.color, AppFarben.statusWarnung);
      expect(text.style?.fontSize, theme.textTheme.bodySmall?.fontSize);
      expect(text.maxLines, 1);
    }
    expect(meldungen, {
      for (final (betrag, tag) in [('96,40', '12.01.'), ('12,90', '03.04.')])
        'Auf „Giro Alltag“ fehlt ein passender Abgang über $betrag$_eur (bis 10 Tage vor oder '
            'nach dem $tag). Lies den Auszug von „Giro Alltag“ ein, oder klick hier, um zu '
            'sagen, was passiert ist.',
    });
    // Die Ausgabe dazwischen trägt keines.
    expect(_kennzeichenIn(_zeile('Jahresgebühr')), findsNothing);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Kennzeichen verdrängt umgestellt', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _buchung(
      tester,
      db,
      konto: k.giro,
      datum: DateTime.utc(2026, 11, 2),
      beschreibung: 'Sparrate umgestellt',
      typ: buchungstypUmbuchungAbgang,
      betrag: 77,
      gegenkonto: k.tagesgeld,
      vorherTyp: buchungstypAusgabe,
      vorherKategorie: 'Sparen & Vorsorge',
    );
    await _oeffneHaushaltsbuch(tester);
    // Die Liste baut nur, was zu sehen ist; die Suche holt die Zeile nach oben.
    await tester.enterText(
        find.widgetWithText(TextField, 'Buchung oder Kategorie suchen'), 'Sparrate umgestellt');
    await tester.pumpAndSettle();

    final zeile = _zeile('Sparrate umgestellt');
    await tester.ensureVisible(zeile);
    await tester.pumpAndSettle();
    expect(_kennzeichenIn(zeile), findsOneWidget);
    expect(find.descendant(of: zeile, matching: find.text('umgestellt')), findsNothing);
    expect(find.text('umgestellt'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Fenster: am fünften Tag nicht, am sechsten ja', (tester) async {
    var stichtag = DateTime.utc(2026, 6, 8);
    final (db, tagesgeld) = await _starte(tester, stichtag: () => stichtag);
    await _buchung(
      tester,
      db,
      konto: 1,
      datum: DateTime.utc(2026, 6, 3),
      beschreibung: 'Sparuebertrag Juni',
      typ: buchungstypUmbuchungAbgang,
      betrag: 250,
      gegenkonto: tagesgeld,
    );
    await _oeffneHaushaltsbuch(tester);
    await tester.ensureVisible(_zeile('Sparuebertrag Juni'));
    await tester.pumpAndSettle();
    expect(_kennzeichenIn(_zeile('Sparuebertrag Juni')), findsNothing);

    stichtag = DateTime.utc(2026, 6, 9);
    _container(tester).invalidate(stichtagProvider);
    await tester.pumpAndSettle();
    final kennzeichen = _kennzeichenIn(_zeile('Sparuebertrag Juni'));
    expect(kennzeichen, findsOneWidget);
    expect(
      _tooltip(tester, kennzeichen).message,
      'Auf „Tagesgeld“ fehlt ein passender Eingang über 250,00$_eur (bis 5 Tage vor oder nach '
      'dem 03.06.). Lies den Auszug von „Tagesgeld“ ein, oder klick hier, um zu sagen, was '
      'passiert ist.',
    );
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto kein Kennzeichen, auch mit Gegenkonto auf das eine Konto',
      (tester) async {
    final (db, _) = await _starte(tester, mitTagesgeld: false);
    await _buchung(
      tester,
      db,
      konto: 1,
      datum: DateTime.utc(2026, 11, 2),
      beschreibung: 'Alter Übertrag',
      typ: buchungstypUmbuchungAbgang,
      gegenkonto: 1,
    );
    await _oeffneHaushaltsbuch(tester);
    await tester.ensureVisible(_zeile('Alter Übertrag'));
    await tester.pumpAndSettle();
    expect(find.text(_kennzeichen), findsNothing);
    expect(await _fehlend(tester), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto bleibt der Tooltip an umgestellt ohne Breitengrenze',
      (tester) async {
    final (db, _) = await _starte(tester, mitTagesgeld: false);
    await _buchung(
      tester,
      db,
      konto: 1,
      datum: DateTime.utc(2026, 11, 2),
      beschreibung: 'Sparrate umgestellt',
      typ: buchungstypUmbuchungAbgang,
      vorherTyp: buchungstypAusgabe,
      vorherKategorie: 'Sparen & Vorsorge',
    );
    await _oeffneHaushaltsbuch(tester);
    final zeile = _zeile('Sparrate umgestellt');
    await tester.ensureVisible(zeile);
    await tester.pumpAndSettle();
    final umgestellt = find.descendant(of: zeile, matching: find.text('umgestellt'));
    expect(umgestellt, findsOneWidget);
    expect(_tooltip(tester, umgestellt).constraints, isNull);
    await beendeApp(tester);
  });

  testWidgets('nach dem Löschen einer Seite eines weiten Paars zeigt die andere das Kennzeichen',
      (tester) async {
    final (db, tagesgeld) = await _starte(tester);
    await _buchung(
      tester,
      db,
      konto: 1,
      datum: DateTime.utc(2026, 11, 1),
      beschreibung: 'Sparuebertrag Herbst',
      typ: buchungstypUmbuchungAbgang,
      gegenkonto: tagesgeld,
    );
    await _buchung(
      tester,
      db,
      konto: tagesgeld!,
      datum: DateTime.utc(2026, 11, 19),
      beschreibung: 'Gutschrift Sparuebertrag',
      typ: buchungstypUmbuchungZugang,
      gegenkonto: 1,
    );
    await _oeffneHaushaltsbuch(tester);
    await tester.ensureVisible(_zeile('Sparuebertrag Herbst'));
    await tester.pumpAndSettle();
    // Achtzehn Tage auseinander: ein weites Paar, keiner fehlt etwas.
    expect(find.text(_kennzeichen), findsNothing);

    await _tippe(tester, _zeile('Gutschrift Sparuebertrag'));
    await _tippe(tester, find.text('Löschen'));
    // Der Löschdialog kennt nur enge Paare und bietet kein „… mit löschen“ an.
    expect(find.textContaining('mit löschen'), findsNothing);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Gutschrift Sparuebertrag'), findsNothing);

    await tester.ensureVisible(_zeile('Sparuebertrag Herbst'));
    await tester.pumpAndSettle();
    expect(_kennzeichenIn(_zeile('Sparuebertrag Herbst')), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('lädt die Lage oder hat sie einen Fehler, steht die Liste ohne Kennzeichen',
      (tester) async {
    AsyncValue<Gegenbuchungslage> wert = const AsyncLoading();
    await starteBeispielhaushalt(tester, ueberschreiben: [
      gegenbuchungslageProvider.overrideWith((ref) => wert),
    ]);
    await _oeffneHaushaltsbuch(tester);
    await _ganzesJahrAuf(tester, 'Karte alt (geschlossen am 31.03.2026)');

    for (final naechster in <AsyncValue<Gegenbuchungslage>>[
      AsyncError(StateError('Lesefehler'), StackTrace.empty),
      const AsyncLoading(),
    ]) {
      expect(find.text(_kennzeichen), findsNothing);
      expect(find.textContaining('Lesefehler'), findsNothing);
      expect(tester.widget<Datentabelle>(find.byType(Datentabelle)).zeilen, 3);
      expect(find.text('Ausgleich von Giro Alltag'), findsNWidgets(2));
      wert = naechster;
      _container(tester).invalidate(gegenbuchungslageProvider);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(_kennzeichen), findsNothing);
    await beendeApp(tester);
  });
}
