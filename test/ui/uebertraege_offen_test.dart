import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchung_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/gegenbuchungstexte.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_ansicht.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertraege_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/uebertragslage_anbieter.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zeitraumwahl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'beispielhaushalt.dart';
import 'dashboard_hilfen.dart';
import 'test_app.dart';

final _tag = DateTime.utc;

const _pruefen = 'Überträge prüfen';
const _dashboardZeile = 'Kontoimport: Überträge zwischen Konten offen';
const _nachbarzeile = 'Kontoimport: Buchungen ohne Kategorie';

/// Zwei Umsatzpaare zwischen „Giro“ und einem zweiten Konto, die als
/// Übertrag zurückgehalten sind; die Texte der zweiten Seite.
const _erstesPaar = ['Dauerauftrag Sparplan', 'Gutschrift Sparplan'];
const _zweitesPaar = ['Umbuchung Reserve', 'Eingang Reserve'];

/// Ein Haushalt mit „Giro“ (dem Konto aus der Umstellung) und „Tagesgeld“,
/// dazu auf Wunsch einem Gemeinschaftskonto „Haushaltskonto“, das den
/// Eingang des zweiten Paars trägt. Alle Konten haben einen Anfangsstand am
/// 01.01.2026, das Tagesgeld nur mit [tagesgeldMitAnfangsstand]. Eine Ausgabe
/// im Dezember 2025 füllt Dashboard und Budget; ohne [mitBuchung] fehlt sie.
Future<void> Function(AppDatenbank db) _haushalt({
  bool tagesgeldMitAnfangsstand = true,
  bool mitHaushaltskonto = false,
  bool mitBuchung = true,
  bool zweitesPaar = true,
}) =>
    (db) async {
      await db.delete(db.stichworte).go();
      await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
        name: const Value('Giro'),
        art: const Value(kontoartGirokonto),
        anfangsstand: const Value(1000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
      ));
      final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            anfangsstand: Value(tagesgeldMitAnfangsstand ? 5000 : null),
            anfangsstandAm: Value(tagesgeldMitAnfangsstand ? _tag(2026, 1, 1) : null),
            position: const Value(1),
          ));
      final haushalt = mitHaushaltskonto
          ? await db.into(db.konten).insert(KontenCompanion.insert(
                name: 'Haushaltskonto',
                art: kontoartGemeinschaftskonto,
                anfangsstand: const Value(200),
                anfangsstandAm: Value(_tag(2026, 1, 1)),
                position: const Value(2),
              ))
          : tagesgeld;
      if (mitBuchung) {
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: _tag(2025, 12, 10),
              beschreibung: 'Wochenmarkt',
              kategorie: 'Lebensmittel',
              typ: buchungstypAusgabe,
              betrag: 40,
              kontoId: const Value(1),
            ));
      }
      for (final (text, betrag, tag, konto) in [
        (_erstesPaar[0], -300.0, 3, 1),
        (_erstesPaar[1], 300.0, 4, tagesgeld),
        if (zweitesPaar) ...[
          (_zweitesPaar[0], -150.0, 10, 1),
          (_zweitesPaar[1], 150.0, 11, haushalt),
        ],
      ]) {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, tag),
              verwendungszweck: text,
              betrag: betrag,
              kontoId: Value(konto),
            ));
      }
    };

/// Startet die App mit [vorbereiten] am 20.11.2026 bei 1100 × 700.
Future<AppDatenbank> _starte(
  WidgetTester tester,
  Future<void> Function(AppDatenbank db) vorbereiten, {
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(
    tester,
    uhr: () => DateTime(2026, 11, 20, 8),
    ueberschreiben: [
      stichtagProvider.overrideWith((ref) => _tag(2026, 11, 20)),
      ...ueberschreiben,
    ],
    vorbereiten: vorbereiten,
  );
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
  return db;
}

/// Bei 1100 × 700 wie die übrigen Tests: nach dem Start umstellen.
Future<void> _kleinesFenster(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1100, 700);
  await tester.pumpAndSettle();
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _modul(WidgetTester tester, String name) => _tippe(
    tester, find.descendant(of: find.byType(Seitenleiste), matching: find.text(name)));

Future<void> _kontenliste(WidgetTester tester) async {
  await _modul(tester, 'Haushaltsbuch');
  await _tippe(tester, find.widgetWithText(OutlinedButton, 'Konten'));
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Seitenleiste)));

/// Der Wert von [offeneUebertraegeProvider], nachdem alles geladen ist.
Future<({int eintraege, Map<int, int> zeilenJeKonto, int zeilen})> _offen(
    WidgetTester tester) async {
  final abo = _container(tester).listen(offeneUebertraegeProvider, (_, _) {});
  await tester.pumpAndSettle();
  final wert = abo.read();
  abo.close();
  return wert.requireValue;
}

void _keineOffen(({int eintraege, Map<int, int> zeilenJeKonto, int zeilen}) offen) {
  expect(offen.eintraege, 0);
  expect(offen.zeilenJeKonto, isEmpty);
  expect(offen.zeilen, 0);
}

Finder _band(String text) => find.widgetWithText(Hinweisband, text);

Rect _rect(WidgetTester tester, Finder f) => tester.getRect(f);

/// Die Tabellenzeile, in der [text] steht.
Finder _zeile(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first;

/// Löscht die Importzeilen mit den Texten [texte] in einem Schreibbefehl.
Future<void> _loescheZeilen(WidgetTester tester, AppDatenbank db, List<String> texte) async {
  await tester.runAsync(
      () => (db.delete(db.importzeilen)..where((z) => z.verwendungszweck.isIn(texte))).go());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'Haushaltsbuch: Band in Einzahl und Mehrzahl zwischen Filterzeile und Liste, '
      'unabhängig vom Filter', (tester) async {
    final db = await _starte(tester, _haushalt());
    expect((await _offen(tester)).eintraege, 2);
    await _modul(tester, 'Haushaltsbuch');

    final mehrzahl = _band(uebertraegeOffenBand(2));
    expect(mehrzahl, findsOneWidget);
    expect(
      find.text('2 Überträge zwischen deinen Konten sind offen – Ausgaben und Kontostände '
          'stimmen erst danach.'),
      findsOneWidget,
    );
    final band = tester.widget<Hinweisband>(mehrzahl);
    expect(band.typ, StatusTyp.warnung);
    expect(band.aktion, _pruefen);
    expect(band.onAktion, isNotNull);

    // Zwischen der Filterzeile und der Liste, je 24 Abstand.
    final filterzeile = find.ancestor(of: find.byType(Suchfeld), matching: find.byType(Wrap));
    expect(_rect(tester, mehrzahl).top - _rect(tester, filterzeile.first).bottom, 24);
    expect(_rect(tester, find.byType(Datentabelle)).top - _rect(tester, mehrzahl).bottom, 24);

    // Typfilter, anderer Monat, Kontofilter und Suche ändern nichts am Band.
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Einnahmen'));
    expect(mehrzahl, findsOneWidget);
    await _tippe(tester, find.byTooltip('Zurück'));
    expect(mehrzahl, findsOneWidget);
    await _tippe(tester, find.textContaining('Konto: '));
    await _tippe(tester, find.widgetWithText(MenuItemButton, 'Tagesgeld'));
    expect(mehrzahl, findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nichts davon');
    await tester.pumpAndSettle();
    // Die Tabelle ist leer, das Band bleibt.
    expect(find.text('Auf „Tagesgeld“ gibt es noch keine Buchungen.'), findsOneWidget);
    expect(mehrzahl, findsOneWidget);

    // Ist nur noch ein Paar offen, steht die Einzahl; ohne offene keines.
    await _loescheZeilen(tester, db, _zweitesPaar);
    expect(mehrzahl, findsNothing);
    expect(
      find.text('1 Übertrag zwischen deinen Konten ist offen – Ausgaben und Kontostände stimmen '
          'erst danach.'),
      findsOneWidget,
    );
    await _loescheZeilen(tester, db, _erstesPaar);
    expect(find.byType(Hinweisband), findsNothing);
    expect(find.text(_pruefen), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Band auch bei leerer Tabelle', (tester) async {
    await _starte(tester, _haushalt(mitBuchung: false));
    await _modul(tester, 'Haushaltsbuch');
    final band = _band(uebertraegeOffenBand(2));
    expect(band, findsOneWidget);
    expect(find.text('Noch keine Buchungen'), findsOneWidget);
    // Ohne Buchungen steht das Band über dem Leerzustand.
    expect(_rect(tester, band).top - _rect(tester, find.byType(Modulkopf)).bottom, 24);
    expect(_rect(tester, find.byType(Leerzustand)).top - _rect(tester, band).bottom, 24);
    await beendeApp(tester);
  });

  final fehler = StateError('Lage kaputt');
  for (final (fall, ueberschreiben) in <(String, List<Override>)>[
    ('ohne Überschreiben', []),
    ('Lage lädt', [uebertragslageProvider.overrideWithValue(const AsyncLoading())]),
    (
      'Lage mit Fehler',
      [
        uebertragslageProvider.overrideWithValue(
            AsyncError<Uebertragslage>(fehler, StackTrace.empty)),
      ],
    ),
    ('Einordnung lädt', [einordnungProvider.overrideWithValue(const AsyncLoading())]),
    (
      'Einordnung mit Fehler',
      [
        einordnungProvider.overrideWithValue(
            AsyncError<Map<int, Zuordnung>>(fehler, StackTrace.empty)),
      ],
    ),
  ]) {
    final da = ueberschreiben.isEmpty;
    testWidgets(
        '$fall: Band, Dashboard-Zeile und Zeilen der Kontenliste '
        '${da ? 'stehen da' : 'fehlen'}', (tester) async {
      await _starte(tester, _haushalt(mitHaushaltskonto: true),
          ueberschreiben: ueberschreiben);
      final erwartet = da ? findsOneWidget : findsNothing;

      await _modul(tester, 'Dashboard');
      expect(find.text(_dashboardZeile), erwartet);
      await _modul(tester, 'Haushaltsbuch');
      expect(_band(uebertraegeOffenBand(2)), erwartet);
      expect(find.text(_pruefen), erwartet);
      await _modul(tester, 'Budget');
      expect(_band(uebertraegeOffenBand(2)), erwartet);
      expect(find.text(_pruefen), erwartet);
      await _kontenliste(tester);
      // Die Zeilen der Konten stehen in jedem Fall da.
      for (final name in ['Giro', 'Tagesgeld', 'Haushaltskonto']) {
        expect(find.ancestor(of: find.text(name), matching: find.byType(InkWell)), findsWidgets,
            reason: name);
      }
      expect(find.descendant(of: _zeile('Giro'), matching: find.text(uebertraegeOffenZeile(2))),
          erwartet);
      for (final name in ['Tagesgeld', 'Haushaltskonto']) {
        expect(
            find.descendant(of: _zeile(name), matching: find.text(uebertraegeOffenZeile(1))),
            erwartet,
            reason: name);
      }
      expect(find.textContaining('Übertr'), da ? findsNWidgets(3) : findsNothing);
      await beendeApp(tester);
    });
  }

  testWidgets('Budget: Band in Monats- und Jahresansicht, über dem Jahreshinweis',
      (tester) async {
    await _starte(tester, _haushalt());
    await _modul(tester, 'Budget');
    final band = _band(uebertraegeOffenBand(2));
    final zeitzeile =
        find.ancestor(of: find.byType(Zeitraumwahl), matching: find.byType(Wrap)).first;

    // Monat: zwischen der Zeitraum-Zeile und der Tabelle.
    expect(band, findsOneWidget);
    expect(tester.widget<Hinweisband>(band).aktion, _pruefen);
    expect(_rect(tester, band).top - _rect(tester, zeitzeile).bottom, 24);
    expect(_rect(tester, find.byType(Datentabelle).first).top - _rect(tester, band).bottom, 24);

    // Ganzes Jahr: ebenso.
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Ganzes Jahr'));
    expect(tester.widget<Zeitraumwahl>(find.byType(Zeitraumwahl)).text, '2026');
    expect(band, findsOneWidget);
    expect(_rect(tester, band).top - _rect(tester, zeitzeile).bottom, 24);
    expect(_rect(tester, find.byType(Datentabelle).first).top - _rect(tester, band).bottom, 24);

    // 2025 steht der Hinweis zum Jahr da – das Band steht darüber.
    await _tippe(tester, find.byTooltip('Zurück'));
    final hinweis = find.widgetWithText(Hinweisband,
        'Für 2025 rechnet die Tabelle mit dem heutigen Monatsbudget – Budgetänderungen gibt es '
        'noch keine.');
    expect(hinweis, findsOneWidget);
    expect(band, findsOneWidget);
    expect(_rect(tester, band).top - _rect(tester, zeitzeile).bottom, 24);
    expect(_rect(tester, hinweis).top - _rect(tester, band).bottom, 24);
    await beendeApp(tester);
  });

  testWidgets('Überträge prüfen öffnet den Sammeldialog', (tester) async {
    final db = await _starte(tester, _haushalt());
    Future<(int, int)> bestand() async => (
          (await tester.runAsync(() => db.select(db.importzeilen).get()))!.length,
          (await tester.runAsync(() => db.select(db.buchungen).get()))!.length,
        );
    final vorher = await bestand();

    for (final modul in ['Haushaltsbuch', 'Budget']) {
      await _modul(tester, modul);
      await _tippe(tester, find.widgetWithText(TextButton, _pruefen));
      expect(find.byType(UebertraegeDialog), findsOneWidget, reason: modul);
      await _tippe(
          tester,
          find.descendant(
              of: find.byType(UebertraegeDialog), matching: find.text('Abbrechen')));
      expect(find.byType(UebertraegeDialog), findsNothing, reason: modul);
      // Abbrechen schreibt nichts; das Band steht weiter.
      expect(await bestand(), vorher, reason: modul);
      expect(_band(uebertraegeOffenBand(2)), findsOneWidget, reason: modul);
    }
    await beendeApp(tester);
  });

  testWidgets('Dashboard: Zeile unter „Zu erledigen“, Klick in den Kontoimport',
      (tester) async {
    await _starte(tester, _haushalt());
    await _modul(tester, 'Dashboard');
    final zeile = _zeile(_dashboardZeile);
    await tester.ensureVisible(zeile);
    await tester.pumpAndSettle();
    final chip = tester.widget<StatusChip>(
        find.descendant(of: zeile, matching: find.byType(StatusChip)));
    expect(chip.text, '2 Überträge');
    expect(chip.typ, StatusTyp.warnung);
    expect(
      tester.getTopLeft(find.text('Zu erledigen')).dy,
      lessThan(tester.getTopLeft(find.text(_dashboardZeile)).dy),
    );
    // In diesem Haushalt hat jede eingelesene Buchung eine Kategorie: Die
    // Nachbarzeile ist ohne Befund und steht zugeklappt unter „… in Ordnung“,
    // die Übertrag-Zeile darüber.
    expect(_container(tester).read(importOhneKategorieProvider), 0);
    final inOrdnung = find.byKey(const ValueKey('hinweise_in_ordnung'));
    expect(_rect(tester, zeile).top, lessThan(_rect(tester, inOrdnung).top));
    expect(find.text(_nachbarzeile), findsNothing);
    await klappeHinweiseAuf(tester);
    expect(_rect(tester, _zeile(_nachbarzeile)).top, greaterThan(_rect(tester, inOrdnung).top));

    await _tippe(tester, zeile);
    expect(find.byType(KontoimportAnsicht), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne offene Überträge keine Zeile, Nachbarzeile unverändert', (tester) async {
    await starteBeispielhaushalt(tester);
    await _kleinesFenster(tester);
    // Im Beispielhaushalt ist kein Übertrag offen.
    _keineOffen(await _offen(tester));

    await _modul(tester, 'Dashboard');
    expect(find.text(_dashboardZeile), findsNothing);
    final ohneKategorie = _container(tester).read(importOhneKategorieProvider);
    expect(ohneKategorie, isNotNull);
    // Ohne Befund steht die Zeile erst aufgeklappt da.
    await klappeHinweiseAuf(tester);
    final nachbar = _zeile(_nachbarzeile);
    await tester.ensureVisible(nachbar);
    await tester.pumpAndSettle();
    final chip = tester.widget<StatusChip>(
        find.descendant(of: nachbar, matching: find.byType(StatusChip)));
    expect(
      chip.text,
      switch (ohneKategorie!) {
        0 => 'keine',
        1 => '1 Buchung',
        final n => '$n Buchungen',
      },
    );
    expect(chip.typ, ohneKategorie == 0 ? StatusTyp.positiv : StatusTyp.warnung);

    await _modul(tester, 'Haushaltsbuch');
    expect(find.text(_pruefen), findsNothing);
    await _modul(tester, 'Budget');
    expect(find.text(_pruefen), findsNothing);
    await _kontenliste(tester);
    expect(find.textContaining('offen'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets(
      'nur ein Konto mit Anfangsstand: kein Band, keine Zeile, aber offene Überträge in der '
      'Kontenliste', (tester) async {
    await _starte(tester, _haushalt(tagesgeldMitAnfangsstand: false));
    final offen = await _offen(tester);
    expect(offen.eintraege, 0);
    expect(offen.zeilenJeKonto, isNotEmpty);
    expect(offen.zeilen, offen.zeilenJeKonto.values.fold<int>(0, (a, b) => a + b));

    await _modul(tester, 'Dashboard');
    expect(find.text(_dashboardZeile), findsNothing);
    await _modul(tester, 'Haushaltsbuch');
    expect(find.text(_pruefen), findsNothing);
    await _modul(tester, 'Budget');
    expect(find.text(_pruefen), findsNothing);

    await _kontenliste(tester);
    for (final (name, id) in [('Giro', 1), ('Tagesgeld', 2)]) {
      final k = offen.zeilenJeKonto[id] ?? 0;
      expect(
        find.descendant(of: _zeile(name), matching: find.text(uebertraegeOffenZeile(k))),
        k >= 1 ? findsOneWidget : findsNothing,
        reason: name,
      );
    }
    expect(offen.zeilenJeKonto[1], 2);
    await beendeApp(tester);
  });

  testWidgets('mit einem Konto: kein Band, keine Zeile, nichts in der Kontenliste',
      (tester) async {
    await _starte(tester, (db) async {
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: _tag(2026, 11, 2),
            beschreibung: 'Wochenmarkt',
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 40,
          ));
      for (final (text, betrag) in [('Dauerauftrag Sparplan', -300.0), ('Gutschrift', 300.0)]) {
        await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: _tag(2026, 11, 3),
              verwendungszweck: text,
              betrag: betrag,
            ));
      }
    });
    _keineOffen(await _offen(tester));
    await _modul(tester, 'Dashboard');
    expect(find.text(_dashboardZeile), findsNothing);
    expect(find.text(_nachbarzeile), findsOneWidget);
    await _modul(tester, 'Haushaltsbuch');
    expect(find.byType(Hinweisband), findsNothing);
    await _modul(tester, 'Budget');
    expect(find.text(_pruefen), findsNothing);
    await _kontenliste(tester);
    expect(find.textContaining('Übertr'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Kontenliste: Zeile in Einzahl und Mehrzahl, Zeilenhöhe bleibt', (tester) async {
    await _starte(tester, (db) async {
      await _haushalt(mitHaushaltskonto: true)(db);
      // Ein Konto ohne offene Zeile zum Vergleich der Zeilenhöhe.
      await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Visa',
            art: kontoartKreditkarte,
            position: const Value(3),
          ));
    });
    final offen = await _offen(tester);
    expect(offen.zeilenJeKonto, {1: 2, 2: 1, 3: 1});
    await _kontenliste(tester);

    final mehrzahl = find.descendant(of: _zeile('Giro'), matching: find.text('2 Überträge offen'));
    expect(mehrzahl, findsOneWidget);
    for (final name in ['Tagesgeld', 'Haushaltskonto']) {
      expect(find.descendant(of: _zeile(name), matching: find.text('1 Übertrag offen')),
          findsOneWidget,
          reason: name);
    }
    expect(find.descendant(of: _zeile('Visa'), matching: find.textContaining('offen')),
        findsNothing);

    final text = tester.widget<Text>(mehrzahl);
    expect(text.style?.color, AppFarben.statusWarnung);
    expect(text.style?.fontSize,
        Theme.of(tester.element(mehrzahl)).textTheme.bodySmall?.fontSize);
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    // Unter dem Tag „Eingelesen bis“ mit 2 Abstand.
    final spalte = find.ancestor(of: mehrzahl, matching: find.byType(Column)).first;
    final tag = find.descendant(of: spalte, matching: find.byType(Text)).first;
    expect(tester.widget<Text>(tag).data, '–');
    expect(_rect(tester, mehrzahl).top - _rect(tester, tag).bottom, 2);

    // Die Zeilenhöhe bleibt 56, mit und ohne zweite Zeile.
    expect(_rect(tester, _zeile('Giro')).height, 56);
    expect(_rect(tester, _zeile('Visa')).height, 56);
    await beendeApp(tester);
  });

  testWidgets(
      'Kontoansicht der Kreditkarte: Band nur, wenn alle vier Bedingungen gelten; '
      'geschlossene Kreditkarte ohne Band', (tester) async {
    late int visa;
    final db = await _starte(tester, (db) async {
      await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
        name: const Value('Giro'),
        art: const Value(kontoartGirokonto),
        anfangsstand: const Value(1000),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
      ));
      visa = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Visa',
            art: kontoartKreditkarte,
            anfangsstand: const Value(0),
            anfangsstandAm: Value(_tag(2026, 1, 1)),
            position: const Value(1),
          ));
    });
    await _kontenliste(tester);
    await _tippe(tester, find.text('Visa'));
    final band = _band(kartenabrechnungText('Visa'));
    expect(band, findsOneWidget);
    expect(
      find.text('Die Abbuchung der Kartenabrechnung vom Girokonto ist keine Ausgabe – die '
          'Einkäufe stehen schon einzeln auf „Visa“. Stell sie im Haushaltsbuch auf „Umbuchung“ '
          'mit Gegenkonto „Visa“; die App merkt sich das auf Wunsch für die nächsten Monate.'),
      findsOneWidget,
    );
    final hinweis = tester.widget<Hinweisband>(band);
    expect(hinweis.typ, StatusTyp.info);
    expect(hinweis.aktion, isNull);
    // Das letzte Band, über der Jahreswahl.
    expect(tester.widget<Hinweisband>(find.byType(Hinweisband).last).text, hinweis.text);
    expect(_rect(tester, band).bottom, lessThan(_rect(tester, find.byType(Zeitraumwahl)).top));

    Future<void> schreibe(Future<void> Function() schritt) async {
      await tester.runAsync(schritt);
      await tester.pumpAndSettle();
    }

    // Ein Stichwort nennt die Kreditkarte als Gegenkonto: kein Band.
    await schreibe(() => db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: 1,
          stichwort: 'Kreditkartenabrechnung',
          kategorie: buchungskategorieUmbuchung,
          gegenkontoId: Value(visa),
        )));
    expect(band, findsNothing);
    await schreibe(() =>
        (db.delete(db.stichworte)..where((s) => s.gegenkontoId.equals(visa))).go());
    expect(band, findsOneWidget);

    // Eine Buchung nennt die Kreditkarte als Gegenkonto: kein Band.
    await schreibe(() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: _tag(2026, 11, 2),
          beschreibung: 'Abrechnung Kreditkarte',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 120,
          kontoId: const Value(1),
          gegenkontoId: Value(visa),
        )));
    expect(band, findsNothing);
    await schreibe(() => db.delete(db.buchungen).go());
    expect(band, findsOneWidget);

    // Ohne Anfangsstand: kein Band.
    await schreibe(() => (db.update(db.konten)..where((k) => k.id.equals(visa)))
        .write(const KontenCompanion(anfangsstand: Value(null), anfangsstandAm: Value(null))));
    expect(band, findsNothing);
    await schreibe(() => (db.update(db.konten)..where((k) => k.id.equals(visa))).write(
        KontenCompanion(anfangsstand: const Value(0), anfangsstandAm: Value(_tag(2026, 1, 1)))));
    expect(band, findsOneWidget);

    // Geschlossen: kein Band.
    await schreibe(() => (db.update(db.konten)..where((k) => k.id.equals(visa)))
        .write(KontenCompanion(geschlossenAm: Value(_tag(2026, 10, 31)))));
    expect(band, findsNothing);
    await schreibe(() => (db.update(db.konten)..where((k) => k.id.equals(visa)))
        .write(const KontenCompanion(geschlossenAm: Value(null))));
    expect(band, findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Kontoansicht: eine Kreditkarte als einziges Konto zeigt kein Band',
      (tester) async {
    await _starte(tester, (db) async {
      await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
        name: const Value('Visa'),
        art: const Value(kontoartKreditkarte),
        anfangsstand: const Value(0),
        anfangsstandAm: Value(_tag(2026, 1, 1)),
      ));
    });
    await _kontenliste(tester);
    await _tippe(tester, find.text('Visa'));
    expect(find.text('Alle Konten'), findsOneWidget);
    expect(find.text(kartenabrechnungText('Visa')), findsNothing);
    await beendeApp(tester);
  });
}
