import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zeitraumwahl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _modul(WidgetTester tester, String titel) => _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel)),
    );

Future<void> _oeffneHaushaltsbuch(WidgetTester tester) => _modul(tester, 'Haushaltsbuch');

Finder get _kontofilter => find.textContaining('Konto: ');

/// Der Knopf mit der Beschriftung [text], mit oder ohne Icon.
Finder _knopf(String text) => find
    .ancestor(of: find.text(text), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))
    .first;

/// Wählt im Kontofilter [eintrag] („Alle Konten“ oder die Anzeige eines Kontos).
Future<void> _filter(WidgetTester tester, String eintrag) async {
  await _tippe(tester, _kontofilter);
  await _tippe(tester, find.widgetWithText(MenuItemButton, eintrag));
}

Modulkopf _kopf(WidgetTester tester) => tester.widget<Modulkopf>(find.byType(Modulkopf));

Datentabelle _tabelle(WidgetTester tester) =>
    tester.widget<Datentabelle>(find.byType(Datentabelle));

List<String> _spalten(WidgetTester tester) => [for (final s in _tabelle(tester).spalten) s.titel];

/// Alle Texte der Tabellenzeile mit der Beschreibung [beschreibung].
List<String> _zeile(WidgetTester tester, String beschreibung) {
  final zeile = find.ancestor(of: find.text(beschreibung), matching: find.byType(InkWell)).first;
  final texte = find.descendant(of: zeile, matching: find.byType(Text));
  return [for (final t in tester.widgetList<Text>(texte)) t.data ?? ''];
}

/// Wie weit sich die Tabelle quer verschieben lässt.
double _querweg(WidgetTester tester) {
  for (final s in tester.stateList<ScrollableState>(
    find.descendant(of: find.byType(Datentabelle), matching: find.byType(Scrollable)),
  )) {
    if (s.position.axis == Axis.horizontal) return s.position.maxScrollExtent;
  }
  fail('Die Tabelle rollt nicht quer.');
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

Future<void> _buchung(
  WidgetTester tester,
  AppDatenbank db,
  String beschreibung, {
  required int konto,
  int? gegenkonto,
  String typ = buchungstypUmbuchungAbgang,
  String kategorie = buchungskategorieUmbuchung,
  String? vorherTyp,
  String? vorherKategorie,
}) async {
  await tester.runAsync(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
        datum: DateTime.utc(2026, 11, 19),
        beschreibung: beschreibung,
        kategorie: kategorie,
        typ: typ,
        betrag: 50,
        kontoId: Value(konto),
        gegenkontoId: Value(gegenkonto),
        vorherTyp: Value(vorherTyp),
        vorherKategorie: Value(vorherKategorie),
      )));
  await tester.pumpAndSettle();
}

/// Öffnet „Neue Buchung“ und liefert den Wert des Felds „Konto“.
Future<int?> _kontoDerNeuenBuchung(WidgetTester tester, Finder knopf) async {
  await _tippe(tester, knopf);
  final wert = tester
      .state<FormFieldState<int>>(find.widgetWithText(DropdownButtonFormField<int>, 'Konto'))
      .value;
  await _tippe(tester, find.text('Abbrechen'));
  return wert;
}

void main() {
  testWidgets('der Untertitel des Haushaltsbuchs steht unter den Knöpfen, sonst daneben',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    for (final (modul, knopf) in [
      ('Haushaltsbuch', 'Neue Buchung'),
      ('Verträge', 'Neuer Vertrag'),
      ('Kredite & Tilgungsplan', 'Neuer Kredit'),
    ]) {
      await _modul(tester, modul);
      final kopf = _kopf(tester);
      final untertitel = tester.getRect(
        find.descendant(of: find.byType(Modulkopf), matching: find.text(kopf.untertitel)),
      );
      final unten = tester.getRect(_knopf(knopf)).bottom;
      if (modul == 'Haushaltsbuch') {
        expect(kopf.untertitelEigeneZeile, isTrue);
        expect(kopf.untertitel, startsWith('Dezember 2026 · Einnahmen '));
        expect(untertitel.top, greaterThanOrEqualTo(unten), reason: modul);
      } else {
        expect(kopf.untertitelEigeneZeile, isFalse, reason: modul);
        expect(untertitel.top, lessThan(unten), reason: modul);
      }
    }
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto bei 1100 × 700: kein Kontofilter, keine Spalte „Konto“',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffneHaushaltsbuch(tester);
    await _tippe(tester, find.byTooltip('Zurück'));
    expect(tester.takeException(), isNull);
    expect(_kontofilter, findsNothing);
    expect(_spalten(tester), ['Datum', 'Beschreibung', 'Kategorie', 'Typ', 'Betrag']);
    expect(_tabelle(tester).zeilenhoehe, 48);
    expect(_tabelle(tester).mindestbreite, 880);
    expect(_tabelle(tester).zeilen, greaterThan(0));
    await beendeApp(tester);
  });

  testWidgets('mit mehreren Konten: Kontofilter nach den Typen, Spalte „Konto“, Zeilen 56',
      (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneHaushaltsbuch(tester);

    final filter = tester.getRect(find.text('Konto: Alle Konten'));
    final umbuchungen = tester.getRect(find.widgetWithText(AuswahlChip, 'Umbuchungen'));
    expect(filter.left, greaterThan(umbuchungen.right));
    expect(filter.center.dy, closeTo(umbuchungen.center.dy, 1));
    expect(_spalten(tester),
        ['Datum', 'Beschreibung', 'Konto', 'Kategorie', 'Typ', 'Betrag']);
    expect(_tabelle(tester).zeilenhoehe, 56);
    expect(_tabelle(tester).mindestbreite, 960);
    final konto = tester.getRect(find.text('Konto').first);
    final kategorie = tester.getRect(find.text('Kategorie').first);
    expect(kategorie.left - konto.left, 150 + _tabelle(tester).spaltenabstand);

    tester.view.physicalSize = const Size(1280, 960);
    await tester.pumpAndSettle();
    expect(_querweg(tester), 0);

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_querweg(tester), greaterThan(0));
    expect(tester.getRect(find.byType(Suchfeld)).top,
        greaterThan(tester.getRect(find.byType(Zeitraumwahl)).bottom));
    await beendeApp(tester);
  });

  testWidgets('der Kontofilter wirkt auf Tabelle und Summen, Typ und Suche nur auf die Tabelle',
      (tester) async {
    await starteBeispielhaushalt(tester);
    await _oeffneHaushaltsbuch(tester);
    await _filter(tester, 'Haushaltskonto');

    expect(find.text('Konto: Haushaltskonto'), findsOneWidget);
    expect(_tabelle(tester).zeilen, 5);
    expect(find.text('Gehalt Muster GmbH'), findsNothing);
    const kopf = 'November 2026 · Haushaltskonto ohne Umbuchungen';
    final summen = 'Einnahmen ${euro(0)} · Ausgaben ${euro(124.66)} · Saldo ${euro(-124.66)}';
    expect(_kopf(tester).untertitel, '$kopf · $summen');
    // Beträge wie ohne Filter: ohne Vorzeichen, die Erstattung mit Minus.
    expect(_zeile(tester, 'Frischmarkt Retoure'), contains(euro(-12.49)));
    expect(_zeile(tester, 'Umbuchung von Giro Alltag'), contains(euro(400)));

    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Ausgaben'));
    expect(_tabelle(tester).zeilen, 4);
    expect(_kopf(tester).untertitel, '$kopf · $summen');
    await tester.enterText(find.byType(TextField).first, 'kino');
    await tester.pumpAndSettle();
    expect(_tabelle(tester).zeilen, 1);
    expect(_kopf(tester).untertitel, '$kopf · $summen');

    await _filter(tester, 'Alle Konten');
    expect(_kopf(tester).untertitel, startsWith('November 2026 · Einnahmen '));
    await beendeApp(tester);
  });

  testWidgets('die Kontozelle nennt das Konto und darunter das Gegenkonto', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _buchung(tester, db, 'Übertrag ohne Gegenkonto', konto: k.giro);
    await _buchung(tester, db, 'Übertrag mit leerem Gegenkonto', konto: k.giro, gegenkonto: 0);
    await _buchung(tester, db, 'Übertrag an fremdes Konto', konto: k.giro, gegenkonto: 999);
    // Hoch genug, dass jede Zeile des Novembers gebaut ist.
    tester.view.physicalSize = const Size(1440, 2400);
    await _oeffneHaushaltsbuch(tester);

    List<String> zweiteZeile(String beschreibung) => [
          for (final t in _zeile(tester, beschreibung))
            if (t.startsWith('an ') || t.startsWith('von ')) t,
        ];
    expect(_zeile(tester, 'Umbuchung Haushaltskonto'), contains('Giro Alltag'));
    expect(zweiteZeile('Umbuchung Haushaltskonto'), ['an Haushaltskonto']);
    expect(_zeile(tester, 'Umbuchung von Giro Alltag'), contains('Haushaltskonto'));
    expect(zweiteZeile('Umbuchung von Giro Alltag'), ['von Giro Alltag']);
    expect(_zeile(tester, 'Sparrate Tagesgeld'), contains('Giro Alltag'));
    expect(zweiteZeile('Sparrate Tagesgeld'), ['an Tagesgeld Beispielbank']);
    expect(_zeile(tester, 'Gehalt Muster GmbH'), contains('Giro Alltag'));
    expect(zweiteZeile('Gehalt Muster GmbH'), isEmpty);
    expect(zweiteZeile('Übertrag ohne Gegenkonto'), isEmpty);
    expect(zweiteZeile('Übertrag mit leerem Gegenkonto'), isEmpty);
    expect(zweiteZeile('Übertrag an fremdes Konto'), ['an unbekanntes Konto']);

    // Der Kontoname steht in normaler Schrift, das Gegenkonto klein darunter.
    final zeile =
        find.ancestor(of: find.text('Gehalt Muster GmbH'), matching: find.byType(InkWell)).first;
    final name = find.descendant(of: zeile, matching: find.text('Giro Alltag'));
    final theme = Theme.of(tester.element(name));
    expect(tester.widget<Text>(name).style?.fontSize, theme.textTheme.bodyMedium?.fontSize);
    final gegen = find.text('an Tagesgeld Beispielbank');
    expect(tester.widget<Text>(gegen).style?.fontSize, theme.textTheme.bodySmall?.fontSize);
    final sparrate =
        find.ancestor(of: find.text('Sparrate Tagesgeld'), matching: find.byType(InkWell)).first;
    expect(
      tester.getRect(gegen).top,
      greaterThan(
          tester.getRect(find.descendant(of: sparrate, matching: find.text('Giro Alltag'))).top),
    );
    await beendeApp(tester);
  });

  testWidgets('eine umgestellte Buchung trägt unter der Kategorie „umgestellt“', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    await _buchung(
      tester,
      db,
      'Sparrate umgestellt',
      konto: k.giro,
      gegenkonto: k.tagesgeld,
      vorherTyp: buchungstypAusgabe,
      vorherKategorie: 'Sparen & Vorsorge',
    );
    await _oeffneHaushaltsbuch(tester);

    expect(find.text('umgestellt'), findsOneWidget);
    expect(_zeile(tester, 'Sparrate umgestellt'), contains('umgestellt'));
    final tooltip = tester.widget<Tooltip>(
      find.ancestor(of: find.text('umgestellt'), matching: find.byType(Tooltip)).first,
    );
    expect(
      tooltip.message,
      'Umgestellt aus „Ausgabe“ unter „Sparen & Vorsorge“. Öffne die Buchung, um das '
      'rückgängig zu machen.',
    );
    final zeile =
        find.ancestor(of: find.text('Sparrate umgestellt'), matching: find.byType(InkWell)).first;
    final kategorie = find.descendant(of: zeile, matching: find.text('Umbuchung'));
    expect(tester.getRect(find.text('umgestellt')).top,
        greaterThanOrEqualTo(tester.getRect(kategorie).bottom));
    await beendeApp(tester);
  });

  testWidgets('der gewählte Filter bleibt beim Laden und gilt nicht für ein gelöschtes Konto',
      (tester) async {
    var laden = false;
    final wartet = StreamController<List<KontoZeile>>();
    addTearDown(wartet.close);
    final (db, _) = await starteBeispielhaushalt(tester, ueberschreiben: [
      kontenProvider.overrideWith((ref) =>
          laden ? wartet.stream : ref.watch(kontenRepositoryProvider).beobachteKonten()),
    ]);
    await _oeffneHaushaltsbuch(tester);
    final alle = _tabelle(tester).zeilen;
    await _filter(tester, 'Haushaltskonto');
    expect(_tabelle(tester).zeilen, 5);

    // Solange die Konten neu laden, bleibt der Filter auf dem gewählten Konto.
    laden = true;
    _container(tester).invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(_container(tester).read(kontenProvider).isLoading, isTrue);
    expect(_tabelle(tester).zeilen, 5);
    expect(find.text('Gehalt Muster GmbH'), findsNothing);
    laden = false;
    _container(tester).invalidate(kontenProvider);
    await tester.pumpAndSettle();
    expect(find.text('Konto: Haushaltskonto'), findsOneWidget);
    expect(_tabelle(tester).zeilen, 5);

    // Ein Konto mit Buchungen lässt sich nicht löschen; ein neues ohne schon.
    final depot = (await tester.runAsync(() =>
        KontenRepository(db).anlegen(name: 'Depot neu', art: kontoartTagesgeld)))!;
    await tester.pumpAndSettle();
    await _filter(tester, 'Depot neu');
    expect(find.text('Konto: Depot neu'), findsOneWidget);
    await tester.runAsync(() => KontenRepository(db).loeschen(depot));
    await tester.pumpAndSettle();
    expect(find.text('Konto: Alle Konten'), findsOneWidget);
    expect(_tabelle(tester).zeilen, alle);
    expect(_kopf(tester).untertitel, startsWith('November 2026 · Einnahmen '));
    await beendeApp(tester);
  });

  testWidgets('Leertext: ein Konto ohne Buchungen sagt es, sonst gilt der Zeitraum',
      (tester) async {
    final (db, _) = await starteBeispielhaushalt(tester);
    await tester.runAsync(() =>
        KontenRepository(db).anlegen(name: 'Depot neu', art: kontoartTagesgeld));
    await tester.pumpAndSettle();
    await _oeffneHaushaltsbuch(tester);

    await _filter(tester, 'Depot neu');
    expect(find.text('Auf „Depot neu“ gibt es noch keine Buchungen.'), findsOneWidget);
    expect(find.text('Keine Buchungen in diesem Zeitraum.'), findsNothing);

    await _filter(tester, 'Haushaltskonto');
    for (var i = 0; i < 6; i++) {
      await _tippe(tester, find.byTooltip('Zurück'));
    }
    expect(_kopf(tester).untertitel, startsWith('Mai 2026 · Haushaltskonto ohne Umbuchungen'));
    expect(find.text('Keine Buchungen in diesem Zeitraum.'), findsOneWidget);
    // Der Leerzustand des ganzen Moduls kommt nicht: Es gibt ja Buchungen.
    expect(find.text('Noch keine Buchungen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('„Neue Buchung“ beginnt auf dem gefilterten Konto, wenn es offen ist',
      (tester) async {
    final (_, k) = await starteBeispielhaushalt(tester);
    await _oeffneHaushaltsbuch(tester);
    final neu = _knopf('Neue Buchung');

    expect(await _kontoDerNeuenBuchung(tester, neu), k.giro);
    await _filter(tester, 'Haushaltskonto');
    expect(await _kontoDerNeuenBuchung(tester, neu), k.haushalt);
    // Ein geschlossenes Konto wird nie vorgeschlagen; dann gilt das Hauptkonto.
    await _filter(tester, 'Karte alt (geschlossen am 31.03.2026)');
    expect(await _kontoDerNeuenBuchung(tester, neu), k.giro);
    await beendeApp(tester);
  });

  testWidgets('„Buchung erfassen“ im Dashboard beginnt auf dem Hauptkonto', (tester) async {
    final (db, k) = await starteBeispielhaushalt(tester);
    final erfassen = _knopf('Buchung erfassen');

    expect(await _kontoDerNeuenBuchung(tester, erfassen), k.giro);
    await tester.runAsync(() => KontenRepository(db).hauptkontoSetzen(k.haushalt));
    await tester.pumpAndSettle();
    expect(await _kontoDerNeuenBuchung(tester, erfassen), k.haushalt);
    await beendeApp(tester);
  });
}
