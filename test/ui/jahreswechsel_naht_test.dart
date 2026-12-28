// Der Jahreswechsel von 2026 auf 2027 als Ganzes: Abschluss, Übernahme der
// einmaligen Posten, Checkliste mit den gelieferten Werten 2027, Hinweis im
// Dashboard, Jahresblatt, Rücknahme und Vorschau im Jahresplan – mit den
// Anbietern der App, ohne einen davon zu ersetzen. Danach dasselbe Jahr mit einer
// und mit zwei Steuererklärungen: Abgabe, Bescheid, Abschluss und zurück.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Steuerform, erklaerungskennung;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/steuer/steuerposten.dart' show ergebnistext;
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/parameteruebersicht_dialog.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/erklaerungskarte.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'bescheid_daten.dart';
import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

/// Kurz nach Neujahr: Die Checkliste prüft dann auch die Aufgaben nach dem Abschluss.
final _januar = DateTime(2027, 1, 5, 9);

const _parameter = 'Steuer- und Sozialparameter für das neue Jahr prüfen';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Ein Modul über die Navigation – manche Namen tragen auch Knöpfe im Modul.
Future<void> _modul(WidgetTester tester, String name) => _tippe(tester, find.text(name).first);

Future<void> _bereich(WidgetTester tester, String bereich) =>
    _tippe(tester, find.widgetWithText(AuswahlChip, bereich));

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

/// Die Zeile einer Aufgabe der Checkliste.
Finder _aufgabe(String aufgabe, Finder finder) => find.descendant(
      of: find.ancestor(of: find.text(aufgabe), matching: find.byType(InkWell)).first,
      matching: finder,
    );

/// Die Mappe mit dem Planjahr 2026 – die Testapp stellt es sonst auf das Jahr
/// der Uhr.
Future<AppDatenbank> _starte(WidgetTester tester) => starteApp(
      tester,
      uhr: () => _januar,
      vorbereiten: (db) async {
        await ladeMappe(db);
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
      },
    );

/// „Jahr abschließen“ für 2026 mit vorläufiger Steuer, bis zum Vorschlag der
/// einmaligen Posten für 2027.
Future<void> _schliesseAb(WidgetTester tester) async {
  await _modul(tester, 'Jahresabschluss');
  expect(find.text('Jahresabschluss 2026'), findsOneWidget);
  await _tippe(tester, find.text('Jahr abschließen'));
  expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
  await tester.enterText(_feld('Steuer: Erstattung (+)'), '4.621,25');
  await _tippe(tester, find.text('Jahr abschließen').last);
  expect(find.text('Jahr 2026 abschließen'), findsNothing);
  expect(find.text('Einmalige Posten ins Jahr 2027 übernehmen'), findsOneWidget);
}

Future<void> _oeffneJahresblatt(WidgetTester tester, String jahr) async {
  await _modul(tester, 'Jahresabschluss');
  await _bereich(tester, 'Mehrjahresübersicht');
  await _tippe(
    tester,
    find.descendant(of: find.byType(Datentabelle).first, matching: find.text(jahr)),
  );
  expect(find.text('Jahresblatt $jahr'), findsOneWidget);
}

Future<T> _lies<T>(WidgetTester tester, Future<T> Function() abfrage) async =>
    (await tester.runAsync(abfrage)) as T;

/// Befund der Aufgabe „parameter“ bei [n] vorläufigen Werten 2027.
String _befund(int n) =>
    n == 1 ? 'Für 2027 ist 1 Wert vorläufig' : 'Für 2027 sind $n Werte vorläufig';

/// Anfang des Bands der Übersicht bei [n] vorläufigen Werten.
String _band(int n) => n == 1 ? '1 Wert ist vorläufig: ' : '$n Werte sind vorläufig: ';

// ---- Ein Steuerjahr mit einer oder zwei Erklärungen ----

/// Eine Erklärung des Haushalts; [name] steht nur bei zweien.
typedef _Erklaerung = ({Belegperson person, String? name});

const _gemeinsame = <_Erklaerung>[(person: Belegperson.gemeinsam, name: null)];
const _getrennte = <_Erklaerung>[
  (person: Belegperson.person1, name: 'Markus'),
  (person: Belegperson.person2, name: 'Petra'),
];

const _formen = [('eine gemeinsame Erklärung', _gemeinsame), ('zwei Erklärungen', _getrennte)];

String _mitName(String text, _Erklaerung e) => e.name == null ? text : '$text – ${e.name}';

String _termin(_Erklaerung e, [int jahr = 2026]) =>
    '${_mitName('Steuererklärung $jahr', e)} (Pflichtabgabe – von dir festgelegt)';

/// Markus und Petra mit Arbeitslohn und Pflichtabgabe in jedem der [jahre]. Dass
/// sie selbst abgeben, steht schon fest: So ändert eine Abgabe daran nichts.
/// Ohne [zeilen] hat noch niemand etwas zu den Erklärungen angegeben.
Future<void> _haushalt(
  AppDatenbank db,
  List<_Erklaerung> erklaerungen, {
  List<int> jahre = const [2026],
  bool zeilen = true,
}) async {
  for (final jahr in jahre) {
    await zweiErklaerungen(db, jahr: jahr);
    for (final e in zeilen ? erklaerungen : const <_Erklaerung>[]) {
      await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: jahr,
            person: e.person.bezeichnung,
            abgabepflicht: const Value('pflicht'),
            beratung: const Value(false),
          ));
    }
  }
  if (erklaerungen.length == 1) {
    await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'ja');
    await db.setzeEinstellung(Einstellung.haushaltsform, '');
  }
  await db.setzeEinstellung(Einstellung.steuerjahr, '2026');
  // Ohne laufende Einnahmen und Ausgaben zeigt die Startseite keine Hinweise.
  await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 4000,
        intervall: 'monatlich',
      ));
  await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Miete',
        kategorie: 'Wohnen',
        art: 'Fix',
        betrag: 1200,
        intervall: 'monatlich',
      ));
}

/// Startet am 20.05.2027 mit dem Planjahr [planjahr].
Future<AppDatenbank> _starteSteuer(
  WidgetTester tester,
  List<_Erklaerung> erklaerungen, {
  int planjahr = 2026,
  List<int> jahre = const [2026],
  bool zeilen = true,
  Future<void> Function(AppDatenbank db)? dazu,
}) =>
    starteApp(
      tester,
      uhr: () => DateTime(2027, 5, 20, 9),
      vorbereiten: (db) async {
        await _haushalt(db, erklaerungen, jahre: jahre, zeilen: zeilen);
        await db.setzeEinstellung(Einstellung.planjahr, '$planjahr');
        await dazu?.call(db);
      },
    );

/// Der frühere Haken am Termin „Steuererklärung 2026“, gesetzt am 14.03.2027.
Future<void> _frueherHaken(AppDatenbank db) =>
    db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
          art: 'steuererklaerung',
          kennung: const Value('2026'),
          erledigtAm: DateTime.utc(2027, 3, 14),
          bezeichnung: 'Steuererklärung 2026',
          bereich: 'Steuer',
        ));

/// Eine Nebenkostenabrechnung, zugegangen am [zugang], mit zwei Beträgen nach
/// § 35a EStG: 320,40 € haushaltsnah und 180,00 € für Handwerker.
Future<void> _nebenkosten35a(AppDatenbank db, DateTime zugang) async {
  await db.into(db.nebenkosteneckdaten).insertOnConflictUpdate(
        NebenkosteneckdatenCompanion(
          id: const Value(1),
          erhaltenAm: Value(zugang),
          objektId: Value(await ersteWohnung(db)),
        ),
      );
  for (final (art, betrag) in [('Haushaltsnah', 320.4), ('Handwerker', 180.0)]) {
    await db.into(db.nebenkostenpositionen).insert(
          NebenkostenpositionenCompanion.insert(
            kostenart: art,
            schluessel: 'Einheiten',
            kostenHaus: Value(betrag),
            art35a: Value(art),
            anteil35a: const Value(1),
            eckdatenId: const Value(1),
          ),
        );
  }
}

/// Die Beträge aller Belege, die im Steuerjahr [jahr] zählen.
Future<List<double>> _belege(WidgetTester tester, int jahr) async {
  final u = await _wert(tester, steueruebersichtFuerProvider(jahr));
  return [for (final b in u.belege) b.betrag]..sort();
}

/// Steuerjahr und Betrag der gespeicherten Belege aus der Nebenkostenabrechnung.
Future<List<(int?, double)>> _gespeichert35a(WidgetTester tester, AppDatenbank db) => _lies(
      tester,
      () async => [
        for (final b in await (db.select(db.steuerbelege)
              ..where((b) => b.herkunft.equals('nebenkosten')))
            .get())
          (b.steuerjahr, b.betrag),
      ]..sort((a, b) => a.$2.compareTo(b.$2)),
    );

Future<void> _seite(WidgetTester tester, String modul) => _tippe(
      tester,
      find.descendant(of: find.byType(Seitenleiste), matching: find.text(modul)),
    );

Finder _inTabelle(String text) =>
    find.descendant(of: find.byType(Datentabelle), matching: find.text(text));

Finder _inZeile(String bezeichnung, Finder finder) => find.descendant(
      of: find.ancestor(of: _inTabelle(bezeichnung), matching: find.byType(InkWell)).first,
      matching: finder,
    );

Finder _symbol(String bezeichnung, String tooltip) =>
    _inZeile(bezeichnung, find.byTooltip(tooltip));

/// Die Terminliste nennt [termin] am [tag].
void _erwarteTermin(String termin, String tag) {
  expect(_inTabelle(termin), findsOneWidget);
  expect(_inZeile(termin, find.text(tag)), findsOneWidget, reason: termin);
}

/// Was von [e] in der Karte „Steuererklärung“ steht.
Finder _inKarte(_Erklaerung e, Finder finder) => find.descendant(
      of: find.descendant(
        of: find.byType(Erklaerungskarte),
        matching: find.byKey(ValueKey(
          erklaerungskennung((steuerjahr: 2026, person: e.person)),
        )),
      ),
      matching: finder,
    );

/// Wählt [aktion] in der Karte des Moduls Steuer: die Haupthandlung oder einen
/// Eintrag unter „Weitere Aktionen“.
Future<void> _waehleInKarte(
  WidgetTester tester,
  Erklaerungsaktion aktion,
  _Erklaerung e,
) async {
  await _seite(tester, 'Steuer');
  final text = aktion.text(2026);
  final haupt = _inKarte(e, find.widgetWithText(TextButton, text));
  if (haupt.evaluate().isNotEmpty) return _tippe(tester, haupt);
  await _tippe(tester, _inKarte(e, find.byTooltip('Weitere Aktionen')));
  await _tippe(tester, find.widgetWithText(MenuItemButton, text));
}

/// Die Karte im Modul Steuer zeigt bei [e] diesen [chip] und jede der [zeilen],
/// mit [kopf] rechts neben dem Titel – ohne steht dort nichts.
Future<void> _erwarteKarte(
  WidgetTester tester,
  _Erklaerung e,
  String chip, {
  List<String> zeilen = const [],
  String? kopf,
}) async {
  await _seite(tester, 'Steuer');
  final chips = _inKarte(e, find.byType(StatusChip));
  expect([for (final c in tester.widgetList<StatusChip>(chips)) c.text], [chip]);
  for (final zeile in zeilen) {
    expect(_inKarte(e, find.text(zeile)), findsOneWidget, reason: zeile);
  }
  final koepfe = find.descendant(
    of: find.byType(Erklaerungskarte),
    matching: find.textContaining(RegExp(r'^\d von 2 ')),
  );
  expect([for (final k in tester.widgetList<Text>(koepfe)) k.data], [?kopf]);
}

/// Trägt die Abgabe über den Termin ein.
Future<void> _gibAb(WidgetTester tester, _Erklaerung e, {String? am}) async {
  await _seite(tester, 'Termine & Fristen');
  await _bereich(tester, 'Alle');
  await _tippe(tester, _symbol(_termin(e), 'Abhaken'));
  expect(find.text(_mitName('Steuererklärung 2026 abgegeben', e)), findsOneWidget);
  if (am != null) await tester.enterText(_feld('Abgegeben am'), am);
  await _tippe(tester, find.widgetWithText(FilledButton, 'Abgabe eintragen'));
  expect(find.byType(Dialog), findsNothing);
}

/// Nimmt die Abgabe über den Verlauf der Termine zurück.
Future<void> _nimmAbgabeZurueck(WidgetTester tester, _Erklaerung e) async {
  await _seite(tester, 'Termine & Fristen');
  await _bereich(tester, 'Erledigt');
  await _tippe(tester, _symbol(_mitName('Steuererklärung 2026', e), 'Zurücknehmen'));
  await _tippe(tester, find.widgetWithText(FilledButton, 'Zurücknehmen'));
  expect(find.byType(Dialog), findsNothing);
}

/// Füllt den offenen Bescheid-Dialog aus und speichert; mit [posten] steht das
/// Ergebnis danach im Jahresplan, eine Erstattung am Tag [gutschrift].
Future<void> _trageBescheidEin(
  WidgetTester tester, {
  required String betrag,
  required bool nachzahlung,
  bool posten = false,
  String? gutschrift,
}) async {
  await tester.enterText(_feld('Bescheid vom'), '05.05.2027');
  await tester.pumpAndSettle();
  // Vorgewählt ist, was die Schätzung vom Tag der Abgabe erwarten lässt.
  await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Ergebnis'));
  await _tippe(tester, find.text(nachzahlung ? 'Nachzahlung' : 'Erstattung').last);
  await tester.enterText(_feld('Betrag'), betrag);
  await tester.pumpAndSettle();
  if (posten) await _tippe(tester, find.byKey(const ValueKey('Posten übernehmen')));
  if (gutschrift != null) {
    await tester.enterText(_feld('Gutschrift am'), gutschrift);
    await tester.pumpAndSettle();
  }
  await _tippe(tester, find.widgetWithText(FilledButton, 'Bescheid eintragen'));
  expect(find.widgetWithText(FilledButton, 'Bescheid eintragen'), findsNothing);
}

String _bescheidknopf(_Erklaerung e, String was) =>
    'Steuer: Bescheid ${e.name == null ? '' : 'von ${e.name} '}$was …';

/// Öffnet „Jahr abschließen“ für 2026.
Future<void> _oeffneAbschluss(WidgetTester tester) async {
  await _seite(tester, 'Jahresabschluss');
  await _bereich(tester, 'Abschluss');
  await _tippe(tester, find.text('Jahr abschließen'));
  expect(find.text('Jahr 2026 abschließen'), findsOneWidget);
}

/// Schließt 2026 mit den Werten ab, die der Dialog vorschlägt.
Future<void> _schliesseJahr(WidgetTester tester) async {
  await _oeffneAbschluss(tester);
  await _tippe(tester, find.text('Jahr abschließen').last);
  // Gibt es einmalige Posten, schlägt die App sie für das nächste Jahr vor.
  final uebernahme = find.text('Einmalige Posten ins Jahr 2027 übernehmen');
  if (uebernahme.evaluate().isNotEmpty) await _tippe(tester, find.text('Abbrechen'));
  expect(find.byType(Dialog), findsNothing);
}

Future<void> _nimmAbschlussZurueck(WidgetTester tester) async {
  await _oeffneJahresblatt(tester, '2026');
  await _tippe(tester, find.text('Abschluss zurücknehmen'));
  await _tippe(tester, find.text('Zurücknehmen'));
  expect(find.byType(Dialog), findsNothing);
}

/// Was im Feld „Steuer: Erstattung (+)“ steht und ob es sich ändern lässt.
(String, bool) _steuerfeld(WidgetTester tester) {
  final feld = tester.widget<TextFormField>(_feld('Steuer: Erstattung (+)'));
  return (feld.controller?.text ?? feld.initialValue!, feld.enabled);
}

/// Die Startseite nennt das Steuerjahr 2026 mit [text] und dem [ergebnis].
Future<void> _erwarteStartseite(WidgetTester tester, String text, double ergebnis) async {
  await _seite(tester, 'Dashboard');
  await klappeHinweiseAuf(tester);
  expect(find.text(text), findsOneWidget);
  expect(
    hinweisChips(tester),
    contains('${ergebnis < 0 ? 'Nachzahlung' : 'Erstattung'} ${euro(ergebnis.abs())}'),
  );
}

Future<List<SteuererklaerungZeile>> _erklaerungen(WidgetTester tester, AppDatenbank db) => _lies(
      tester,
      () => (db.select(db.steuererklaerungen)..where((e) => e.steuerjahr.equals(2026))).get(),
    );

Future<JahrZeile> _archivjahr(WidgetTester tester, AppDatenbank db) => _lies(
      tester,
      () => (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle(),
    );

Future<List<AbrechnungZeile>> _posten(WidgetTester tester, AppDatenbank db) =>
    _lies(tester, () => db.select(db.abrechnungen).get());

/// Alles, woran Abgabe, Bescheid und Abschluss etwas ändern, Zeile für Zeile.
Future<Map<String, List<Map<String, Object?>>>> _abzug(WidgetTester tester, AppDatenbank db) =>
    _lies(tester, () async {
      final abzug = <String, List<Map<String, Object?>>>{};
      for (final tabelle in [
        'steuererklaerungen',
        'steuerhaushalte',
        'steuerpersonen',
        'steuerbelege',
        'nebenkosteneckdaten',
        'abrechnungen',
        'erledigte_termine',
        'jahre',
      ]) {
        final zeilen = await db.customSelect('SELECT * FROM $tabelle ORDER BY 1, 2').get();
        abzug[tabelle] = [for (final z in zeilen) z.data];
      }
      abzug['planjahr'] = [
        {'wert': await db.einstellung(Einstellung.planjahr)},
      ];
      return abzug;
    });

/// Was ein Anbieter der App gerade sagt, sobald er fertig ist.
Future<T> _wert<T>(WidgetTester tester, ProviderListenable<AsyncValue<T>> anbieter) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
  final abo = container.listen(anbieter, (_, _) {});
  await tester.pumpAndSettle();
  final wert = abo.read().requireValue;
  abo.close();
  return wert;
}

/// Das Ergebnis der laufenden Schätzung für [jahr], alle Erklärungen zusammen.
Future<double> _schaetzung(WidgetTester tester, int jahr) async =>
    (await _wert(tester, steueruebersichtFuerProvider(jahr))).schaetzung.erstattung;

/// Chip und Tooltip „vorläufig“ in der Mehrjahresübersicht; `null` ohne Chip.
Future<String?> _vorlaeufigTooltip(WidgetTester tester) async {
  await _seite(tester, 'Jahresabschluss');
  await _bereich(tester, 'Mehrjahresübersicht');
  final chip = find.widgetWithText(StatusChip, 'vorläufig');
  if (chip.evaluate().isEmpty) return null;
  return tester
      .widget<Tooltip>(find.ancestor(of: chip, matching: find.byType(Tooltip)))
      .message;
}

void main() {
  // Was die jüngste Lieferung für 2027 mitbringt – so, wie die App es liest.
  final geliefert = {
    for (final k in parameterkatalog.keys) k: ?gelieferterWert(k, 2027, parameterlieferungen),
  };
  final vorlaeufig2027 = geliefert.values.where((w) => w.vorlaeufig).length;

  testWidgets(
      'nach dem Abschluss: einmalige Posten übernehmen, Aufgabe „parameter“ mit den gelieferten '
      'Werten, Hinweis „vorläufig“ bis zum Ergebnis', (tester) async {
    final db = await _starte(tester);
    final abrechnungen = await _lies(tester, () => db.select(db.abrechnungen).get());

    // Nach dem Abschluss schlägt die App den einmaligen Posten des alten Jahres ein
    // Jahr später vor und trägt ihn ein.
    await _schliesseAb(tester);
    expect(find.textContaining('14.11.2026 → 14.11.2027'), findsOneWidget);
    await _tippe(tester, find.text('Übernehmen'));
    expect(find.byType(Dialog), findsNothing);
    final danach = await _lies(tester, () => db.select(db.abrechnungen).get());
    expect(danach, hasLength(abrechnungen.length + 1));
    expect(danach.last.faelligAm, DateTime.utc(2027, 11, 14));
    expect(await _lies(tester, () => db.einstellung(Einstellung.planjahr)), '2027');

    // Die Checkliste des Wechsels erkennt die Übernahme und kennt den Stand der
    // gelieferten Werte 2027.
    await _bereich(tester, 'Checkliste');
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);
    expect(find.text('Einmaliger Posten aus 2026 für 2027 eingetragen'), findsOneWidget);
    // Ohne vorläufigen Wert gilt die Aufgabe als erkannt.
    expect(
      _aufgabe(
        _parameter,
        find.text(vorlaeufig2027 > 0
            ? _befund(vorlaeufig2027)
            : 'Werte für 2027 eingetragen, keiner vorläufig'),
      ),
      findsOneWidget,
    );

    // Ihr Knopf öffnet die Übersicht der Werte 2027 – mit denselben vorläufigen
    // Werten, die das Update mitgebracht hat.
    await _tippe(tester, _aufgabe(_parameter, find.widgetWithText(TextButton, 'Einstellungen')));
    expect(find.byType(ParameteruebersichtDialog), findsOneWidget);
    expect(find.text('Werte 2027'), findsOneWidget);
    // Jeder Schlüssel hat seinen gelieferten Wert 2027 – keiner fehlt, keiner
    // gilt als eigener Wert.
    final dialog = find.byType(ParameteruebersichtDialog);
    Finder imDialog(Finder f) => find.descendant(of: dialog, matching: f);
    if (vorlaeufig2027 > 0) {
      expect(find.textContaining(_band(vorlaeufig2027)), findsOneWidget);
    } else {
      expect(imDialog(find.textContaining('vorläufig: ')), findsNothing);
    }
    expect(imDialog(find.text('Alle (${parameterkatalog.length})')), findsOneWidget);
    expect(imDialog(find.textContaining('Stand 2027')), findsNothing);
    expect(imDialog(find.textContaining('Stand für 2027')), findsNothing);
    expect(imDialog(find.textContaining(RegExp('eigener? Wert'))), findsNothing);
    final uebersicht = ProviderScope.containerOf(tester.element(dialog))
        .read(parameterjahresuebersichtProvider(2027))
        .requireValue;
    expect({for (final z in uebersicht.zeilen) z.schluessel}, geliefert.keys.toSet());
    for (final z in uebersicht.zeilen) {
      final w = geliefert[z.schluessel]!;
      expect(gleicherParameterwert(z.wert, w.wert), isTrue, reason: z.schluessel);
      expect(z.status == Vergleichsstatus.vorlaeufig, w.vorlaeufig, reason: z.schluessel);
    }
    // Die erste Zeile zeigt den Wert so, wie das Update ihn mitgebracht hat.
    final erste = uebersicht.zeilen.first;
    final ersteZeile =
        find.ancestor(of: imDialog(find.text(erste.bezeichnung)), matching: find.byType(InkWell));
    expect(
      find.descendant(
        of: ersteZeile.first,
        matching: find.text(parameterText(geliefert[erste.schluessel]!.wert, erste.einheit)),
      ),
      findsOneWidget,
    );
    await _tippe(tester, find.text('OK'));
    expect(find.byType(ParameteruebersichtDialog), findsNothing);
    expect(find.text('Checkliste Jahreswechsel 2026/2027'), findsOneWidget);

    // Steuer und Nebenkosten 2026 sind vorläufig – das Dashboard erinnert daran …
    await _modul(tester, 'Dashboard');
    expect(find.text('Stichtag 05.01.2027 · Planjahr 2027'), findsOneWidget);
    expect(find.text('Jahr 2026: Steuer noch vorläufig'), findsOneWidget);
    expect(find.text('Bescheid fehlt'), findsOneWidget);
    expect(find.text('Jahr 2026: Nebenkosten noch vorläufig'), findsOneWidget);
    expect(find.text('Abrechnung fehlt'), findsOneWidget);

    // … bis die Ergebnisse im Jahresblatt stehen.
    await _oeffneJahresblatt(tester, '2026');
    await _tippe(tester, find.text('Steuer: Bescheid eintragen …'));
    expect(find.text('Steuerbescheid 2026 eintragen'), findsOneWidget);
    await bescheidAusfuellen(tester, vom: '04.01.2027', betrag: '4.700');
    expect(find.text('Steuerbescheid 2026 eintragen'), findsNothing);
    expect(find.text('Jahresblatt 2026'), findsOneWidget);
    await _tippe(tester, find.text('Schließen'));
    await _modul(tester, 'Dashboard');
    expect(find.text('Jahr 2026: Nebenkosten noch vorläufig'), findsOneWidget);
    expect(find.text('Abrechnung fehlt'), findsOneWidget);

    await _oeffneJahresblatt(tester, '2026');
    await _tippe(tester, find.text('Nebenkosten: Ergebnis laut Abrechnung eintragen …'));
    await tester.enterText(_feld('Guthaben (+)'), '-120');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Nebenkosten 2026: Ergebnis laut Abrechnung'), findsNothing);
    await _tippe(tester, find.text('Schließen'));
    await _modul(tester, 'Dashboard');
    expect(find.text('Stichtag 05.01.2027 · Planjahr 2027'), findsOneWidget);
    expect(find.textContaining('noch vorläufig'), findsNothing);
    expect(find.text('Abrechnung fehlt'), findsNothing);

    final zeile = await _lies(
      tester,
      () => (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle(),
    );
    expect(
      (zeile.steuerErgebnis, zeile.steuerVorlaeufig, zeile.steuerSchaetzung),
      (4700.0, false, 4621.25),
    );
    expect((zeile.nebenkostenErgebnis, zeile.nebenkostenVorlaeufig), (-120.0, false));
    await beendeApp(tester);
  });

  testWidgets('Rücknahme über das Jahresblatt bis zur Vorschau im Jahresplan', (tester) async {
    final db = await _starte(tester);

    // Vor dem Abschluss: Planjahr 2026, daneben die Vorschau auf 2027.
    await _modul(tester, 'Jahresplan');
    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('2026 · Planjahr'), findsOneWidget);
    expect(find.text('2027 · Vorschau'), findsOneWidget);
    await _tippe(tester, find.text('2027 · Vorschau'));
    expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);

    await _schliesseAb(tester);
    await _tippe(tester, find.text('Abbrechen'));
    expect(find.byType(Dialog), findsNothing);
    expect(
      find.text('Jahr 2026 abgeschlossen – das Planjahr ist jetzt 2027. Zurücknehmen kannst du '
          'den Abschluss im Jahresblatt 2026.'),
      findsOneWidget,
    );
    final merkwert = await _lies(tester, () => db.einstellung(Einstellung.abschlussVorher));
    expect(merkwert, isNotEmpty);

    // Danach plant der Jahresplan 2027, die Vorschau gilt 2028.
    await _modul(tester, 'Jahresplan');
    expect(find.text('Jahresplan 2027'), findsOneWidget);
    expect(find.text('2027 · Planjahr'), findsOneWidget);
    expect(find.text('2028 · Vorschau'), findsOneWidget);
    expect(find.text('2026 · Planjahr'), findsNothing);

    // Das Jahresblatt 2026 nimmt den Abschluss zurück.
    await _oeffneJahresblatt(tester, '2026');
    await _tippe(tester, find.text('Abschluss zurücknehmen'));
    expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
    await _tippe(tester, find.text('Zurücknehmen'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Jahresabschluss 2026'), findsOneWidget);

    final (planjahr, vorher, jahre) = await _lies(
      tester,
      () async => (
        await db.einstellung(Einstellung.planjahr),
        await db.einstellung(Einstellung.abschlussVorher),
        [for (final j in await db.select(db.jahre).get()) j.jahr],
      ),
    );
    expect((planjahr, vorher), ('2026', ''));
    expect(jahre, isNot(contains(2026)));

    // Der Jahresplan ist wieder beim Planjahr 2026 mit der Vorschau auf 2027.
    await _modul(tester, 'Jahresplan');
    expect(find.text('Jahresplan 2026'), findsOneWidget);
    expect(find.text('2026 · Planjahr'), findsOneWidget);
    expect(find.text('2027 · Vorschau'), findsOneWidget);
    expect(find.text('2028 · Vorschau'), findsNothing);
    await _tippe(tester, find.text('2027 · Vorschau'));
    expect(find.text('Jahresplan 2027 · Vorschau'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets(
      'verheiratet mit zwei Erklärungen: vom Haushalt über Abgabe und Bescheid bis zum Abschluss',
      (tester) async {
    final db = await _starteSteuer(tester, _gemeinsame, zeilen: false);
    final [markus, petra] = _getrennte;
    // Ob beide abgeben müssen, hängt an den Steuerklassen; die fehlen.
    await _erwarteKarte(tester, _gemeinsame.single, 'Bitte prüfen');
    final gemeinsam = await _schaetzung(tester, 2026);

    // Im Modul Steuer auf zwei Erklärungen umstellen.
    await _tippe(tester, find.widgetWithText(TextButton, 'Haushalt ändern'));
    await _tippe(
      tester,
      find.widgetWithText(DropdownButtonFormField<Steuerform>, 'Art der Erklärung'),
    );
    await _tippe(tester, find.text('Verheiratet oder verpartnert – jede Person eine eigene').last);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.textContaining('Einzelveranlagung · '), findsOneWidget);
    final schaetzung = (await _wert(tester, steueruebersichtFuerProvider(2026))).schaetzung;
    expect(schaetzung.form, Steuerform.einzeln);
    final [fuerMarkus, fuerPetra] = [for (final e in schaetzung.erklaerungen) e.erstattung];
    // Jede Person rechnet mit ihrem eigenen Lohn und dem Grundtarif.
    expect(fuerMarkus, isNot(closeTo(fuerPetra, 0.005)));
    expect(fuerMarkus + fuerPetra, isNot(closeTo(gemeinsam, 0.005)));
    for (final (e, betrag) in [(markus, fuerMarkus), (petra, fuerPetra)]) {
      await _erwarteKarte(tester, e, 'Offen', zeilen: ['Geschätzt: ${ergebnistext(betrag)}']);
    }
    await _erwarteStartseite(
      tester,
      'Steuer 2026: Ergebnis der Schätzung',
      fuerMarkus + fuerPetra,
    );

    // Markus gibt ab, Petra ist noch offen.
    await _waehleInKarte(tester, Erklaerungsaktion.abgabeEintragen, markus);
    expect(find.text('Steuererklärung 2026 abgegeben – Markus'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(FilledButton, 'Abgabe eintragen'));
    await _erwarteKarte(
      tester,
      markus,
      'Abgegeben',
      zeilen: [
        'Abgegeben am 20.05.2027',
        'Schätzung bei Abgabe: ${ergebnistext(fuerMarkus)}',
      ],
      kopf: '1 von 2 abgegeben',
    );
    await _erwarteKarte(tester, petra, 'Offen', kopf: '1 von 2 abgegeben');
    expect(
      [for (final z in await _erklaerungen(tester, db)) (z.person, z.abgegebenAm)],
      contains(('Person 1', DateTime.utc(2027, 5, 20))),
    );

    // Sein Bescheid nennt nur ihn, in Karte, Terminliste und Startseite.
    await _waehleInKarte(tester, Erklaerungsaktion.bescheidEintragen, markus);
    await _trageBescheidEin(tester, betrag: '612,40', nachzahlung: false);
    await _erwarteKarte(
      tester,
      markus,
      'Bescheid da',
      zeilen: ['Erstattung laut Bescheid: ${euro(612.4)}'],
      kopf: '1 von 2 Bescheiden',
    );
    await _seite(tester, 'Termine & Fristen');
    _erwarteTermin('Steuerbescheid 2026 prüfen – Markus', '10.06.2027');
    expect(_inTabelle('Steuerbescheid 2026 prüfen – Petra'), findsNothing);
    await _erwarteStartseite(
      tester,
      'Steuer 2026: Ergebnis mit 1 von 2 Bescheiden',
      612.4 + fuerPetra,
    );

    // Der Abschluss bleibt vorläufig, bis auch Petras Bescheid da ist.
    await _schliesseJahr(tester);
    var archiv = await _archivjahr(tester, db);
    expect(archiv.steuerErgebnis, closeTo(612.4 + fuerPetra, 0.005));
    expect(archiv.steuerVorlaeufig, isTrue);
    expect(await _vorlaeufigTooltip(tester), contains('Steuer: 1 von 2 Bescheiden da'));
    await _erwarteKarte(tester, petra, 'Offen', kopf: '1 von 2 Bescheiden');
    await _waehleInKarte(tester, Erklaerungsaktion.bescheidEintragen, petra);
    await _trageBescheidEin(tester, betrag: '100,10', nachzahlung: true);
    archiv = await _archivjahr(tester, db);
    expect(archiv.steuerErgebnis, closeTo(612.4 - 100.1, 0.005));
    expect(archiv.steuerVorlaeufig, isFalse);
    await _erwarteKarte(
      tester,
      petra,
      'Bescheid da',
      zeilen: ['Nachzahlung laut Bescheid: ${euro(100.1)}'],
      kopf: '2 von 2 Bescheiden',
    );
    await _erwarteStartseite(tester, 'Steuer 2026: Ergebnis laut Bescheid', 612.4 - 100.1);
    await beendeApp(tester);
  });

  for (final (form, erklaerungen) in _formen) {
    group('Steuerjahr 2026, $form:', () {
      testWidgets('Abgabe über den Termin, danach gilt überall ihr Ergebnis', (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        final laufend = await _schaetzung(tester, 2026);
        await _erwarteStartseite(tester, 'Steuer 2026: Ergebnis der Schätzung', laufend);

        for (final e in erklaerungen) {
          await _seite(tester, 'Termine & Fristen');
          expect(_inTabelle(_termin(e)), findsOneWidget);
          await _gibAb(tester, e, am: '18.05.2027');
          expect(_inTabelle(_termin(e)), findsNothing);
        }
        await _bereich(tester, 'Erledigt');
        for (final e in erklaerungen) {
          final name = _mitName('Steuererklärung 2026', e);
          expect(_inTabelle(name), findsOneWidget);
        }
        expect(_inTabelle('18.05.2027'), findsNWidgets(erklaerungen.length));

        final zeilen = await _erklaerungen(tester, db);
        expect([for (final z in zeilen) z.abgegebenAm],
            List.filled(erklaerungen.length, DateTime.utc(2027, 5, 18)));
        final festgehalten = zeilen.fold<double>(0, (s, z) => s + z.schaetzungErgebnis!);
        expect(festgehalten, closeTo(laufend, 0.005));
        Future<void> karteNachAbgabe() async {
          for (final (i, e) in erklaerungen.indexed) {
            await _erwarteKarte(
              tester,
              e,
              'Abgegeben',
              zeilen: [
                'Abgegeben am 18.05.2027',
                'Schätzung bei Abgabe: ${ergebnistext(zeilen[i].schaetzungErgebnis!)}',
              ],
              kopf: e.name == null ? null : '2 von 2 abgegeben',
            );
          }
        }

        await karteNachAbgabe();

        // Was danach noch an den Angaben geändert wird, zählt nicht mehr: Es gilt
        // das Ergebnis vom Tag der Abgabe.
        await _seite(tester, 'Steuer');
        await _bereich(tester, 'Arbeitslohn');
        await _tippe(tester, find.text('Markus ändern'));
        await tester.enterText(_feld('Lohnsteuer (Zeile 4)'), '7.500');
        await tester.pumpAndSettle();
        await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
        expect(find.byType(Dialog), findsNothing);
        expect(await _schaetzung(tester, 2026), closeTo(laufend + 1500, 0.005));
        await karteNachAbgabe();

        await _erwarteStartseite(
          tester,
          'Steuer 2026: Schätzung vom Tag der Abgabe',
          festgehalten,
        );
        await _oeffneAbschluss(tester);
        expect(_steuerfeld(tester), (zahlText(festgehalten), true));
        await _tippe(tester, find.text('Abbrechen'));
        await beendeApp(tester);
      });

      // Der Bescheid vom 05.05.2027 gilt am 10.05. als bekannt gegeben: Bis zum
      // 10.06. laufen Einspruch und Zahlung.
      const fristende = '10.06.2027';
      for (final (fall, betrag, nachzahlung, posten, gutschrift) in [
        ('Erstattung mit künftiger Gutschrift', 612.4, false, true, '28.05.2027'),
        ('Erstattung mit vergangener Gutschrift', 612.4, false, true, '18.05.2027'),
        ('Nachzahlung mit Posten', 450.3, true, true, null),
        ('Nachzahlung ohne Posten', 450.3, true, false, null),
      ]) {
        testWidgets('Bescheid im Jahresblatt, $fall', (tester) async {
          final db = await _starteSteuer(tester, erklaerungen);
          await _schliesseJahr(tester);
          final geschaetzt = (await _archivjahr(tester, db)).steuerErgebnis!;
          final planVorher = (await _wert(tester, jahresplanProvider)).kontostandJahresende;
          final ergebnis = nachzahlung ? -betrag : betrag;

          // Bei zweien bekommt Petra ihren Bescheid zuerst.
          final e = erklaerungen.last;
          await _oeffneJahresblatt(tester, '2026');
          await _tippe(tester, find.text(_bescheidknopf(e, 'eintragen')));
          await _trageBescheidEin(
            tester,
            betrag: zahlText(betrag),
            nachzahlung: nachzahlung,
            posten: posten,
            gutschrift: gutschrift,
          );
          expect(find.text(_bescheidknopf(e, 'ansehen')), findsOneWidget);
          final blatt = find.byType(Dialog);
          if (e.name == null) {
            // Der einzige Bescheid ist da: Das Jahr steht fest.
            expect(
              find.descendant(of: blatt, matching: find.text(euroMitVorzeichen(ergebnis))),
              findsOneWidget,
            );
          } else {
            expect(find.text('1 von 2 Bescheiden eingetragen'), findsOneWidget);
          }
          await _tippe(tester, find.text('Schließen'));
          final archiv = await _archivjahr(tester, db);
          expect(
            (archiv.steuerErgebnis, archiv.steuerVorlaeufig, archiv.steuerSchaetzung),
            e.name == null ? (ergebnis, false, geschaetzt) : (geschaetzt, true, geschaetzt),
          );

          // Der Posten: Name, Betrag und Tag kommen aus dem Bescheid.
          final art = nachzahlung ? 'Steuernachzahlung' : 'Steuererstattung';
          final name = _mitName('$art 2026', e);
          final gutgeschrieben = gutschrift == '18.05.2027';
          final angelegt = await _posten(tester, db);
          expect(
            [for (final p in angelegt) (p.name, p.betrag, datumText(p.faelligAm!), p.bezahltAm)],
            [
              if (posten)
                (
                  name,
                  ergebnis,
                  gutschrift ?? fristende,
                  gutgeschrieben ? DateTime.utc(2027, 5, 18) : null,
                ),
            ],
          );
          final zeile = (await _erklaerungen(tester, db))
              .singleWhere((z) => z.person == e.person.bezeichnung);
          expect(zeile.abrechnungId, posten ? angelegt.single.id : null);
          final planDanach = (await _wert(tester, jahresplanProvider)).kontostandJahresende;
          expect(planDanach, closeTo(planVorher + (posten ? ergebnis : 0), 0.005));

          await _seite(tester, 'Jahresplan');
          expect(find.text(name), posten ? findsOneWidget : findsNothing);
          if (posten) {
            expect(
              find.descendant(
                of: find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first,
                matching: find.widgetWithText(StatusChip, gutgeschrieben ? 'Bezahlt' : 'Offen'),
              ),
              findsOneWidget,
            );
          }

          // Die Termine: Die Erklärung ist erledigt, der Bescheid zu prüfen. Um die
          // Zahlung kümmert sich entweder der Posten oder ein eigener Termin.
          await _seite(tester, 'Termine & Fristen');
          await _bereich(tester, 'Alle');
          expect(_inTabelle(_termin(e)), findsNothing);
          _erwarteTermin(_mitName('Steuerbescheid 2026 prüfen', e), fristende);
          if (posten && !gutgeschrieben) {
            _erwarteTermin('Abrechnung: $name', gutschrift ?? fristende);
          } else {
            expect(_inTabelle('Abrechnung: $name'), findsNothing);
          }
          if (nachzahlung && !posten) {
            _erwarteTermin('$name (${euro(betrag)})', fristende);
          } else {
            expect(
              find.descendant(
                of: find.byType(Datentabelle),
                matching: find.textContaining(RegExp('^Steuernachzahlung 2026')),
              ),
              findsNothing,
            );
          }
          for (final andere in erklaerungen.where((a) => a != e)) {
            expect(_inTabelle(_termin(andere)), findsOneWidget);
          }

          // Die Karte im Modul Steuer sagt dasselbe.
          await _erwarteKarte(
            tester,
            e,
            'Bescheid da',
            zeilen: [
              'Bescheid vom 05.05.2027 · Einspruch voraussichtlich bis $fristende'
                  '${nachzahlung && !posten ? ' · voraussichtlich zahlbar bis $fristende' : ''}',
              '${nachzahlung ? 'Nachzahlung' : 'Erstattung'} laut Bescheid: ${euro(betrag)}',
              if (e.name == null)
                'Schätzung beim Jahresabschluss ${euroMitVorzeichen(geschaetzt)} · '
                    'Bescheid ${euroMitVorzeichen(ergebnis)} · '
                    'Abweichung ${euroMitVorzeichen(ergebnis - geschaetzt)}',
            ],
            kopf: e.name == null ? null : '1 von 2 Bescheiden',
          );
          for (final andere in erklaerungen.where((a) => a != e)) {
            await _erwarteKarte(tester, andere, 'Offen', kopf: '1 von 2 Bescheiden');
          }

          if (e.name == null) {
            await _erwarteStartseite(tester, 'Steuer 2026: Ergebnis laut Bescheid', ergebnis);
            expect(find.text('Jahr 2026: Steuer noch vorläufig'), findsNothing);
          } else {
            final uebersicht = await _wert(tester, steueruebersichtFuerProvider(2026));
            final markus = uebersicht.schaetzung.erklaerungen.first.erstattung;
            await _erwarteStartseite(
              tester,
              'Steuer 2026: Ergebnis mit 1 von 2 Bescheiden',
              markus + ergebnis,
            );
            expect(find.text('Jahr 2026: Steuer noch vorläufig'), findsOneWidget);
            expect(hinweisChips(tester), contains('1 von 2 Bescheiden'));
          }
          await beendeApp(tester);
        });
      }

      testWidgets('Abschluss nach allen Bescheiden ist nicht vorläufig', (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        Future<void> karteMitBescheid(int i, {required int bescheide}) => _erwarteKarte(
              tester,
              erklaerungen[i],
              'Bescheid da',
              zeilen: ['Erstattung laut Bescheid: ${euro(300.25 + i)}'],
              kopf: erklaerungen.length == 1 ? null : '$bescheide von 2 Bescheiden',
            );
        var summe = 0.0;
        for (final (i, e) in erklaerungen.indexed) {
          await _erwarteKarte(tester, e, 'Offen', kopf: i == 0 ? null : '1 von 2 Bescheiden');
          await _waehleInKarte(tester, Erklaerungsaktion.bescheidEintragen, e);
          await _trageBescheidEin(tester, betrag: '${300 + i},25', nachzahlung: false);
          summe += 300.25 + i;
          await karteMitBescheid(i, bescheide: i + 1);
        }
        await _oeffneAbschluss(tester);
        expect(_steuerfeld(tester), (zahlText(summe), false));
        await _tippe(tester, find.text('Abbrechen'));
        await _schliesseJahr(tester);
        final archiv = await _archivjahr(tester, db);
        expect((archiv.steuerErgebnis, archiv.steuerVorlaeufig), (summe, false));
        expect(await _vorlaeufigTooltip(tester), isNot(contains('Steuer')));
        for (var i = 0; i < erklaerungen.length; i++) {
          await karteMitBescheid(i, bescheide: erklaerungen.length);
        }
        await beendeApp(tester);
      });

      testWidgets('Abschluss nach der Abgabe bleibt vorläufig, bis jeder Bescheid da ist',
          (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        for (final e in erklaerungen) {
          await _gibAb(tester, e);
        }
        final festgehalten = (await _erklaerungen(tester, db))
            .fold<double>(0, (s, z) => s + z.schaetzungErgebnis!);
        await _schliesseJahr(tester);
        var archiv = await _archivjahr(tester, db);
        expect(archiv.steuerErgebnis, closeTo(festgehalten, 0.005));
        expect(archiv.steuerVorlaeufig, isTrue);
        expect(await _vorlaeufigTooltip(tester), contains('Steuer: Bescheid fehlt noch'));
        // Der Abschluss mit einer Schätzung ändert an der Erklärung nichts.
        for (final e in erklaerungen) {
          await _erwarteKarte(
            tester,
            e,
            'Abgegeben',
            zeilen: ['Abgegeben am 20.05.2027'],
            kopf: e.name == null ? null : '2 von 2 abgegeben',
          );
        }

        var summe = 0.0;
        for (final (i, e) in erklaerungen.indexed) {
          if (i > 0) {
            expect(await _vorlaeufigTooltip(tester), contains('Steuer: 1 von 2 Bescheiden da'));
          }
          await _oeffneJahresblatt(tester, '2026');
          await _tippe(tester, find.text(_bescheidknopf(e, 'eintragen')));
          await _trageBescheidEin(tester, betrag: '${200 + i},5', nachzahlung: false);
          await _tippe(tester, find.text('Schließen'));
          summe += 200.5 + i;
        }
        archiv = await _archivjahr(tester, db);
        expect((archiv.steuerErgebnis, archiv.steuerVorlaeufig), (summe, false));
        expect(archiv.steuerSchaetzung, closeTo(festgehalten, 0.005));
        expect(await _vorlaeufigTooltip(tester), isNot(contains('Steuer')));
        await beendeApp(tester);
      });

      testWidgets('Abschluss mit „keine Erklärung“ hat kein Steuerergebnis', (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        Future<void> karteOhneErklaerung() async {
          for (final e in erklaerungen) {
            await _erwarteKarte(
              tester,
              e,
              'Keine Erklärung',
              zeilen: ['Am 20.05.2027 festgelegt'],
            );
          }
        }

        for (final e in erklaerungen) {
          await _waehleInKarte(tester, Erklaerungsaktion.keineErklaerung, e);
          await _tippe(tester, find.widgetWithText(FilledButton, 'Keine Erklärung'));
        }
        await karteOhneErklaerung();
        await _seite(tester, 'Dashboard');
        await klappeHinweiseAuf(tester);
        expect(find.text('Steuer 2026'), findsOneWidget);
        expect(hinweisChips(tester), contains('keine Erklärung'));
        await _seite(tester, 'Termine & Fristen');
        expect(find.textContaining('Steuererklärung 2026'), findsNothing);

        await _oeffneAbschluss(tester);
        expect(find.text('Im Modul Steuer als „keine Erklärung“ festgelegt'), findsOneWidget);
        await _tippe(tester, find.text('Abbrechen'));
        await _schliesseJahr(tester);
        final archiv = await _archivjahr(tester, db);
        expect((archiv.steuerErgebnis, archiv.steuerVorlaeufig), (null, false));
        expect(await _vorlaeufigTooltip(tester), isNot(contains('Steuer')));
        await karteOhneErklaerung();
        await beendeApp(tester);
      });

      testWidgets('alles zurückgenommen: Abschluss, Bescheid, Abgabe', (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        final anfang = await _abzug(tester, db);
        final laufend = await _schaetzung(tester, 2026);

        for (final e in erklaerungen) {
          await _gibAb(tester, e);
        }
        final nachAbgabe = await _abzug(tester, db);
        for (final e in erklaerungen) {
          await _waehleInKarte(tester, Erklaerungsaktion.bescheidEintragen, e);
          await _trageBescheidEin(tester, betrag: '450,30', nachzahlung: true);
        }
        final nachBescheid = await _abzug(tester, db);
        await _schliesseJahr(tester);
        // Neben dem Ergebnis der Bescheide steht, was bei der Abgabe erwartet war.
        final archiv = await _archivjahr(tester, db);
        expect(archiv.steuerErgebnis, closeTo(-450.3 * erklaerungen.length, 0.005));
        expect(archiv.steuerVorlaeufig, isFalse);
        final festgehalten = (await _erklaerungen(tester, db))
            .fold<double>(0, (s, z) => s + z.schaetzungErgebnis!);
        expect(archiv.steuerSchaetzung, closeTo(festgehalten, 0.005));
        expect(festgehalten, closeTo(laufend, 0.005));

        await _nimmAbschlussZurueck(tester);
        expect(await _abzug(tester, db), nachBescheid);
        for (final e in erklaerungen.reversed) {
          await _erwarteKarte(
            tester,
            e,
            'Bescheid da',
            kopf: e.name == null ? null : '${1 + erklaerungen.indexOf(e)} von 2 Bescheiden',
          );
          await _waehleInKarte(tester, Erklaerungsaktion.bescheidEntfernen, e);
          await _tippe(tester, find.widgetWithText(TextButton, 'Entfernen').last);
        }
        expect(await _abzug(tester, db), nachAbgabe);
        for (final e in erklaerungen.reversed) {
          await _erwarteKarte(
            tester,
            e,
            'Abgegeben',
            kopf: e.name == null ? null : '${1 + erklaerungen.indexOf(e)} von 2 abgegeben',
          );
          await _nimmAbgabeZurueck(tester, e);
        }
        expect(await _abzug(tester, db), anfang);

        // Auch die Oberfläche steht wieder am Anfang.
        for (final (i, e) in erklaerungen.indexed) {
          final u = await _wert(tester, steueruebersichtFuerProvider(2026));
          await _erwarteKarte(
            tester,
            e,
            'Offen',
            zeilen: ['Geschätzt: ${ergebnistext(u.schaetzung.erklaerungen[i].erstattung)}'],
          );
        }
        await _seite(tester, 'Termine & Fristen');
        await _bereich(tester, 'Alle');
        for (final e in erklaerungen) {
          expect(_inTabelle(_termin(e)), findsOneWidget);
        }
        await _erwarteStartseite(tester, 'Steuer 2026: Ergebnis der Schätzung', laufend);
        await beendeApp(tester);
      });

      testWidgets('alles zurückgenommen: Bescheid mit Posten im Jahresblatt, Abschluss, Abgabe',
          (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        final anfang = await _abzug(tester, db);
        for (final e in erklaerungen) {
          await _gibAb(tester, e);
        }
        final nachAbgabe = await _abzug(tester, db);
        await _schliesseJahr(tester);
        final nachAbschluss = await _abzug(tester, db);
        await _oeffneJahresblatt(tester, '2026');
        for (final e in erklaerungen) {
          await _tippe(tester, find.text(_bescheidknopf(e, 'eintragen')));
          await _trageBescheidEin(tester, betrag: '450,30', nachzahlung: true, posten: true);
        }
        expect(await _posten(tester, db), hasLength(erklaerungen.length));

        for (final e in erklaerungen.reversed) {
          await _tippe(tester, find.text(_bescheidknopf(e, 'ansehen')));
          await _tippe(tester, find.widgetWithText(TextButton, 'Entfernen').last);
          expect(find.text('Bescheid entfernen?'), findsOneWidget);
          await _tippe(tester, find.widgetWithText(TextButton, 'Entfernen').last);
        }
        await _tippe(tester, find.text('Schließen'));
        expect(await _abzug(tester, db), nachAbschluss);
        await _nimmAbschlussZurueck(tester);
        expect(await _abzug(tester, db), nachAbgabe);
        for (final e in erklaerungen.reversed) {
          await _nimmAbgabeZurueck(tester, e);
        }
        expect(await _abzug(tester, db), anfang);
        await beendeApp(tester);
      });

      testWidgets('eine zurückgenommene Abgabe hinterlässt keinen Stand, § 35a bleibt festgehalten',
          (tester) async {
        final db = await _starteSteuer(
          tester,
          erklaerungen,
          zeilen: false,
          dazu: (db) => _nebenkosten35a(db, DateTime.utc(2026, 10, 15)),
        );
        final anfang = await _abzug(tester, db);
        final laufend = await _schaetzung(tester, 2026);
        expect(anfang['steuererklaerungen'], isEmpty);

        for (var runde = 1; runde <= 2; runde++) {
          for (final e in erklaerungen) {
            // Die Frist einer freiwilligen Abgabe liegt noch außerhalb der Vorschau:
            // Einen Termin zum Abhaken gibt es nicht bei jeder Form, die Karte immer.
            await _erwarteKarte(
              tester,
              e,
              // Bei der gemeinsamen fehlen die Steuerklassen.
              e.name == null ? 'Bitte prüfen' : 'Offen',
              kopf: e == erklaerungen.first ? null : '1 von 2 abgegeben',
            );
            await _waehleInKarte(tester, Erklaerungsaktion.abgabeEintragen, e);
            await _tippe(tester, find.widgetWithText(FilledButton, 'Abgabe eintragen'));
          }
          expect(await _gespeichert35a(tester, db), [(2026, 180.0), (2026, 320.4)]);
          for (final e in erklaerungen.reversed) {
            await _nimmAbgabeZurueck(tester, e);
          }

          final danach = await _abzug(tester, db);
          // Je Erklärung bleibt eine Zeile ohne Stand und ohne Schätzung. Die
          // Beratung ist eine Angabe für sich, kein Teil des Standes.
          final zeilen = danach['steuererklaerungen']!;
          expect(
            [for (final z in zeilen) z['person']],
            [for (final e in erklaerungen) e.person.bezeichnung],
          );
          for (final zeile in zeilen) {
            expect(
              {
                for (final MapEntry(:key, :value) in zeile.entries)
                  if (value != null && !{'steuerjahr', 'person', 'beratung'}.contains(key))
                    key: value,
              },
              {'notiz': ''},
            );
          }
          // Die Beträge aus der Nebenkostenabrechnung bleiben festgehalten und
          // zählen weiter genau einmal.
          expect(danach['nebenkosteneckdaten'], [
            {
              ...anfang['nebenkosteneckdaten']!.single,
              'abrechnung_nr': danach['nebenkosteneckdaten']!.single['abrechnung_nr'],
              'paragraf35a_festgehalten_am': '2027-05-20',
            },
          ]);
          expect(await _gespeichert35a(tester, db), [(2026, 180.0), (2026, 320.4)]);
          expect(await _belege(tester, 2026), [180.0, 320.4]);
          for (final tabelle in anfang.keys) {
            if ({'steuererklaerungen', 'nebenkosteneckdaten', 'steuerbelege'}.contains(tabelle)) {
              continue;
            }
            expect(danach[tabelle], anfang[tabelle], reason: tabelle);
          }
          expect(await _schaetzung(tester, 2026), closeTo(laufend, 0.005));
        }
        await beendeApp(tester);
      });

      testWidgets('der frühere Haken wird mit dem Bescheid zur Abgabe und lässt sich zurücknehmen',
          (tester) async {
        final db = await _starteSteuer(tester, erklaerungen, dazu: _frueherHaken);
        final anfang = await _abzug(tester, db);
        final laufend = await _schaetzung(tester, 2026);
        for (final e in erklaerungen) {
          await _erwarteKarte(
            tester,
            e,
            'Abgegeben',
            zeilen: ['In der Terminliste abgehakt am 14.03.2027'],
            kopf: e.name == null ? null : '2 von 2 abgegeben',
          );
        }
        await _schliesseJahr(tester);
        var archiv = await _archivjahr(tester, db);
        expect(archiv.steuerErgebnis, closeTo(laufend, 0.005));
        expect(archiv.steuerVorlaeufig, isTrue);

        final e = erklaerungen.last;
        await _oeffneJahresblatt(tester, '2026');
        await _tippe(tester, find.text(_bescheidknopf(e, 'eintragen')));
        await _trageBescheidEin(tester, betrag: '450,30', nachzahlung: true);
        await _tippe(tester, find.text('Schließen'));
        final zeilen = await _erklaerungen(tester, db);
        expect([for (final z in zeilen) z.abgegebenAm],
            List.filled(erklaerungen.length, DateTime.utc(2027, 3, 14)));
        expect((await _abzug(tester, db))['erledigte_termine'], isEmpty);
        archiv = await _archivjahr(tester, db);
        expect(archiv.steuerVorlaeufig, e.name != null);

        // Die Karte kennt den Haken jetzt als Abgabe.
        for (final andere in erklaerungen.where((a) => a != e)) {
          await _erwarteKarte(
            tester,
            andere,
            'Abgegeben',
            zeilen: ['Abgegeben am 14.03.2027'],
            kopf: '1 von 2 Bescheiden',
          );
        }
        await _waehleInKarte(tester, Erklaerungsaktion.bescheidEntfernen, e);
        await _tippe(tester, find.widgetWithText(TextButton, 'Entfernen').last);
        await _erwarteKarte(
          tester,
          e,
          'Abgegeben',
          zeilen: ['Abgegeben am 14.03.2027'],
          kopf: e.name == null ? null : '2 von 2 abgegeben',
        );
        archiv = await _archivjahr(tester, db);
        expect(archiv.steuerErgebnis, closeTo(laufend, 0.005));
        expect(archiv.steuerVorlaeufig, isTrue);
        await _nimmAbschlussZurueck(tester);
        for (final e in erklaerungen.reversed) {
          await _nimmAbgabeZurueck(tester, e);
        }
        // Wie am Anfang, nur ohne den Haken: Die Erklärungen sind wieder offen.
        expect(await _abzug(tester, db), {...anfang, 'erledigte_termine': isEmpty});
        await _bereich(tester, 'Alle');
        for (final e in erklaerungen) {
          expect(_inTabelle(_termin(e)), findsOneWidget);
        }
        await beendeApp(tester);
      });

      testWidgets('ein Bescheid trotz „keine Erklärung“ geht vor, bis er wieder entfernt ist',
          (tester) async {
        final db = await _starteSteuer(tester, erklaerungen);
        final anfang = await _abzug(tester, db);
        for (final e in erklaerungen) {
          await _waehleInKarte(tester, Erklaerungsaktion.keineErklaerung, e);
          await _tippe(tester, find.widgetWithText(FilledButton, 'Keine Erklärung'));
        }
        final ohneErklaerung = await _abzug(tester, db);

        // Bei zweien: Markus gibt keine ab, Petra hat einen Bescheid.
        final e = erklaerungen.last;
        await _waehleInKarte(tester, Erklaerungsaktion.bescheidEintragen, e);
        await _trageBescheidEin(tester, betrag: '612,40', nachzahlung: false);
        // Gezählt wird nur, wer eine Erklärung abgibt: Bei einer steht keine Zahl da.
        await _erwarteKarte(
          tester,
          e,
          'Bescheid da',
          zeilen: ['Erstattung laut Bescheid: ${euro(612.4)}'],
        );
        for (final andere in erklaerungen.where((a) => a != e)) {
          await _erwarteKarte(tester, andere, 'Keine Erklärung');
        }
        await _oeffneAbschluss(tester);
        expect(_steuerfeld(tester), (zahlText(612.4), false));
        await _tippe(tester, find.text('Abbrechen'));
        await _schliesseJahr(tester);
        final archiv = await _archivjahr(tester, db);
        expect((archiv.steuerErgebnis, archiv.steuerVorlaeufig), (612.4, false));
        expect(await _vorlaeufigTooltip(tester), isNot(contains('Steuer')));

        await _nimmAbschlussZurueck(tester);
        await _waehleInKarte(tester, Erklaerungsaktion.bescheidEntfernen, e);
        await _tippe(tester, find.widgetWithText(TextButton, 'Entfernen').last);
        expect(await _abzug(tester, db), ohneErklaerung);
        for (final e in erklaerungen.reversed) {
          await _erwarteKarte(tester, e, 'Keine Erklärung');
          await _waehleInKarte(tester, Erklaerungsaktion.keineErklaerungZuruecknehmen, e);
          await _erwarteKarte(tester, e, 'Offen');
        }
        expect(await _abzug(tester, db), anfang);
        await beendeApp(tester);
      });

      testWidgets('über Neujahr kommt das beendete Jahr zu dem noch offenen davor',
          (tester) async {
        var jetzt = DateTime(2027, 12, 31, 23, 59, 30);
        final db = await starteApp(
          tester,
          uhr: () => jetzt,
          vorbereiten: (db) => _haushalt(db, erklaerungen, jahre: const [2026, 2027]),
        );

        Future<void> pruefe(String stichtag) async {
          await _seite(tester, 'Dashboard');
          expect(find.text('Stichtag $stichtag · Planjahr 2027'), findsOneWidget);
          // Die Frist für 2026 ist längst vorbei: Daran erinnert die Startseite,
          // nicht mehr die Terminliste.
          for (final e in erklaerungen) {
            final von = e.name == null ? '' : ' von ${e.name}';
            expect(find.text('Steuererklärung 2026$von: Frist abgelaufen'), findsOneWidget);
            expect(find.text('Steuererklärung 2027$von: Frist abgelaufen'), findsNothing);
          }
          expect(
            [for (final c in hinweisChips(tester)) if (c == 'Frist war 02.08.2027') c],
            hasLength(erklaerungen.length),
          );
          await _seite(tester, 'Termine & Fristen');
          for (final e in erklaerungen) {
            expect(_inTabelle(_termin(e)), findsNothing);
            expect(_inTabelle(_termin(e, 2027)), findsOneWidget);
          }
          expect(_inTabelle('31.07.2028'), findsNWidgets(erklaerungen.length));
          for (final e in erklaerungen) {
            await _erwarteKarte(tester, e, 'Frist abgelaufen');
          }
          await _seite(tester, 'Termine & Fristen');
        }

        /// Ob die Karte für 2026 unten auch auf 2027 verweist.
        Future<bool> auchOffen2027() async {
          await _seite(tester, 'Steuer');
          return find
              .descendant(
                of: find.byType(Erklaerungskarte),
                matching: find.widgetWithText(TextButton, '2027'),
              )
              .evaluate()
              .isNotEmpty;
        }

        Future<void> abgabe2027(String am) async {
          await _tippe(tester, _symbol(_termin(erklaerungen.last, 2027), 'Abhaken'));
          await tester.enterText(_feld('Abgegeben am'), am);
          await _tippe(tester, find.widgetWithText(FilledButton, 'Abgabe eintragen'));
        }

        Future<List<int>> abgegeben() => _lies(
              tester,
              () async => [
                for (final z in await (db.select(db.steuererklaerungen)
                      ..where((e) => e.abgegebenAm.isNotNull()))
                    .get())
                  z.steuerjahr,
              ],
            );

        await pruefe('31.12.2027');
        // Am letzten Tag des Jahres geht das für 2027 noch nicht.
        await abgabe2027('31.12.2027');
        expect(await abgegeben(), isEmpty);
        expect(find.byType(Dialog), findsOneWidget);
        await _tippe(tester, find.text('Abbrechen'));
        jetzt = DateTime(2028, 1, 1, 0, 0, 1);
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
        await pruefe('01.01.2028');
        expect(await auchOffen2027(), isTrue);
        await _seite(tester, 'Termine & Fristen');

        // Seit heute lässt sich auch 2027 abgeben; 2026 bleibt davon unberührt.
        await abgabe2027('01.01.2028');
        expect(find.byType(Dialog), findsNothing);
        expect(await abgegeben(), [2027]);
        expect(_inTabelle(_termin(erklaerungen.last, 2027)), findsNothing);
        await _seite(tester, 'Dashboard');
        expect(find.textContaining('Steuererklärung 2026'), findsNWidgets(erklaerungen.length));
        await beendeApp(tester);
      });

      for (final vorher in [true, false]) {
        testWidgets(
            '§ 35a aus den Nebenkosten zählt einmal, '
            '${vorher ? 'vorher festgehalten' : 'festgehalten erst mit der Abgabe'}',
            (tester) async {
          final db = await _starteSteuer(
            tester,
            erklaerungen,
            dazu: (db) => _nebenkosten35a(db, DateTime.utc(2026, 10, 15)),
          );
          Future<List<double>> belege(int jahr) => _belege(tester, jahr);
          Future<List<(int?, double)>> gespeichert() => _gespeichert35a(tester, db);

          const einmal = [180.0, 320.4];
          final laufend = await _schaetzung(tester, 2026);
          expect(await belege(2026), einmal);
          expect(await gespeichert(), isEmpty);

          if (vorher) {
            await _seite(tester, 'Zähler & Nebenkosten');
            await _bereich(tester, 'Nebenkosten');
            await _tippe(tester, find.text('§ 35a für 2026 festhalten'));
            await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
            expect(await gespeichert(), [(2026, 180.0), (2026, 320.4)]);
            expect(await belege(2026), einmal);
          }
          for (final e in erklaerungen) {
            await _gibAb(tester, e);
          }
          expect(await gespeichert(), [(2026, 180.0), (2026, 320.4)]);
          expect(await belege(2026), einmal);
          expect(await belege(2025), isEmpty);
          expect(await belege(2027), isEmpty);
          expect(await _schaetzung(tester, 2026), closeTo(laufend, 0.005));
          final festgehalten = (await _erklaerungen(tester, db))
              .fold<double>(0, (s, z) => s + z.schaetzungErgebnis!);
          expect(festgehalten, closeTo(laufend, 0.005));
          await beendeApp(tester);
        });
      }

      testWidgets('§ 35a zählt im Jahr des Zugangs, nicht im Jahr der abgegebenen Erklärung',
          (tester) async {
        final db = await _starteSteuer(
          tester,
          erklaerungen,
          dazu: (db) => _nebenkosten35a(db, DateTime.utc(2027, 2, 15)),
        );
        for (final e in erklaerungen) {
          await _gibAb(tester, e);
        }
        expect(await _gespeichert35a(tester, db), isEmpty);
        expect(await _belege(tester, 2026), isEmpty);
        expect(await _belege(tester, 2027), [180.0, 320.4]);
        await beendeApp(tester);
      });

      for (final frueherHaken in [false, true]) {
        testWidgets(
            'eine geänderte Person lässt das abgegebene Jahr, wie es ist'
            '${frueherHaken ? ', auch mit dem früheren Haken am Termin' : ''}', (tester) async {
          final db = await _starteSteuer(
            tester,
            erklaerungen,
            jahre: const [2025, 2026, 2027],
            dazu: (db) async {
              await db.update(db.personen).write(
                    const PersonenCompanion(kirchensteuer: Value(false)),
                  );
              if (frueherHaken) await _frueherHaken(db);
            },
          );
          if (!frueherHaken) {
            for (final e in erklaerungen) {
              await _gibAb(tester, e);
            }
          }
          final vorher = {
            for (final j in [2025, 2026, 2027]) j: await _schaetzung(tester, j),
          };
          final abgaben = await _erklaerungen(tester, db);

          await _seite(tester, 'Einstellungen');
          await _bereich(tester, 'Personen');
          await _tippe(tester, find.text('Markus'));
          await _tippe(
              tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Kirchensteuer'));
          await _tippe(tester, find.text('Ja').last);
          await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
          expect(
            find.text('Sollen frühere Jahre die bisherigen Angaben behalten?'),
            findsOneWidget,
          );
          final kaestchen = {
            for (final k in tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)))
              (k.title! as Text).data!: (k.value, k.onChanged == null),
          };
          // Mit der Abgabe sind die Angaben 2026 festgehalten, dann fragt niemand
          // mehr danach. Der frühere Haken hielt nichts fest: Das Jahr steht
          // gesperrt da.
          expect(kaestchen, {
            '2025': (true, false),
            if (frueherHaken) '2026 (schon abgegeben)': (true, true),
            '2027 (laufendes Jahr)': (false, false),
          });
          await _tippe(tester, find.text('2025'));
          await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern').last);
          expect(find.byType(Dialog), findsNothing);

          expect(await _schaetzung(tester, 2026), vorher[2026]);
          expect(await _erklaerungen(tester, db), abgaben);
          for (final j in [2025, 2027]) {
            expect(await _schaetzung(tester, j), lessThan(vorher[j]!), reason: '$j');
          }
          await _erwarteStartseite(
            tester,
            frueherHaken
                ? 'Steuer 2026: Ergebnis der Schätzung'
                : 'Steuer 2026: Schätzung vom Tag der Abgabe',
            vorher[2026]!,
          );
          await beendeApp(tester);
        });
      }
    });
  }
}
