import 'dart:async';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider, stichtagProvider;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester) async {
  await _tippe(tester, find.text('Zähler & Nebenkosten'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Die Zeilen der Karten „Abrechnung & Eckdaten“ und „Ergebnis“.
Map<String, String> _zeilen(WidgetTester tester) => {
      for (final z in tester.widgetList<Kennzahlzeile>(find.byType(Kennzahlzeile)))
        z.bezeichnung: z.wert,
    };

int _hinweise(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Startet die App mit den Beispieldaten, die [eckdaten] der Abrechnung
/// angepasst, und öffnet die Nebenkosten. Ohne [uhr] ist es der 03.12.2026.
Future<AppDatenbank> _starte(
  WidgetTester tester, {
  NebenkosteneckdatenCompanion? eckdaten,
  Set<int> abgegeben = const {},
  Size? fenster,
  DateTime Function()? uhr,
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(
    tester,
    ueberschreiben: ueberschreiben,
    uhr: uhr ?? () => DateTime(2026, 12, 3, 8),
    vorbereiten: (db) async {
      await ladeMappe(db);
      if (eckdaten != null) await db.update(db.nebenkosteneckdaten).write(eckdaten);
      for (final jahr in abgegeben) {
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: jahr,
              person: 'Gemeinsam',
              abgegebenAm: Value(_tag(2026, 5, 4)),
            ));
      }
    },
  );
  if (fenster != null) {
    tester.view.physicalSize = fenster;
    await tester.pumpAndSettle();
  }
  await _oeffne(tester);
  return db;
}

const _ohneZugang = NebenkosteneckdatenCompanion(erhaltenAm: Value(null));

/// Führt [schreiben] aus und wartet, bis die Oberfläche es zeigt.
Future<void> _schreibe(WidgetTester tester, Future<Object?> Function() schreiben) async {
  await tester.runAsync(schreiben);
  await tester.pumpAndSettle();
}

Future<List<SteuerbelegZeile>> _festgehaltene(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(
      () => (db.select(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).get(),
    ))!;

Future<NebenkosteneckdatenZeile> _eckdaten(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.nebenkosteneckdaten).getSingle()))!;

Future<List<NebenkostenpositionZeile>> _positionen(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.nebenkostenpositionen).get()))!;

/// Was das Modul Steuer für [jahr] nach § 35a zählt: je Beleg Betrag und ob er
/// automatisch aus der Abrechnung kommt – dazu das Ergebnis der Schätzung.
Future<(List<(double, bool)>, double)> _steuer(WidgetTester tester, int jahr) async {
  final container = ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
  final abo = container.listen(steueruebersichtFuerProvider(jahr), (_, _) {});
  await tester.pumpAndSettle();
  final u = abo.read().requireValue;
  final texte = {
    for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
      belegtexte35a(art).beschreibung,
  };
  abo.close();
  return (
    [
      for (final b in u.belege)
        // Die Beispieldaten haben auch eigene Belege dieser Kategorien.
        if (texte.contains(b.beschreibung)) (b.betrag, b.automatisch),
    ]..sort((a, b) => a.$1.compareTo(b.$1)),
    u.schaetzung.erstattung,
  );
}

Future<void> _halteFest(WidgetTester tester) async {
  await _tippe(tester, find.widgetWithText(OutlinedButton, '§ 35a für 2026 festhalten'));
  await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
}

/// Ändert das Ende des Zeitraums und speichert die Eckdaten.
Future<void> _aendereZeitraum(WidgetTester tester, [String bis = '30.12.2025']) async {
  await _tippe(tester, find.text('Eckdaten ändern'));
  await tester.enterText(_feld('Zeitraum bis'), bis);
  await _tippe(tester, find.text('Speichern'));
}

Future<void> _waehleJahr(WidgetTester tester, String text) async {
  await tester.tap(find.byWidgetPredicate(
    (w) => w is DropdownButtonFormField && w.decoration.labelText == 'Steuerjahr',
  ));
  await tester.pumpAndSettle();
  await _tippe(tester, find.text(text).last);
}

/// Was unter „Steuerjahr“ zur Wahl steht.
List<String> _steuerjahre(WidgetTester tester) {
  final feld = find.byWidgetPredicate(
    (w) => w is DropdownButtonFormField && w.decoration.labelText == 'Steuerjahr',
  );
  final knopf = tester.widget(find.descendant(
    of: feld,
    matching: find.byWidgetPredicate((w) => w is DropdownButton),
  )) as DropdownButton;
  return [for (final e in knopf.items!) ((e.child as Padding).child! as Text).data!];
}

/// Öffnet „Festhalten lösen?“ und bricht ab. Ergibt, ob dort vor Verlust gewarnt
/// wird; der Knopf ist genau dann rot.
Future<bool> _warntBeimLoesen(WidgetTester tester) async {
  await _tippe(tester, find.text('Festhalten lösen'));
  final knopf = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Lösen'));
  final rot = knopf.style?.backgroundColor?.resolve({}) == AppFarben.statusKritisch;
  final warnung = _baender(tester).contains((
    StatusTyp.warnung,
    'Diese Belege weichen von der Abrechnung ab, weil du sie oder die Abrechnung geändert hast. '
        'Änderungen an den Belegen gehen verloren.',
  ));
  await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
  expect(rot, warnung);
  return warnung;
}

List<(StatusTyp, String)> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) (b.typ, b.text),
    ];

/// Lässt jedes Ändern der Eckdaten scheitern, bis [_heile] es wieder zulässt.
Future<void> _stoere(WidgetTester tester, AppDatenbank db) => _schreibe(
      tester,
      () => db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON nebenkosteneckdaten '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
    );

Future<void> _heile(WidgetTester tester, AppDatenbank db) =>
    _schreibe(tester, () => db.customStatement('DROP TRIGGER stoerung'));

final _nichtGespeichert =
    allOf(startsWith('Das ließ sich nicht speichern. ('), contains('gestört'), endsWith(')'));

void _erwarteSchreibfehler(WidgetTester tester) {
  final (typ, text) = _baender(tester).single;
  expect(typ, StatusTyp.kritisch);
  expect(text, _nichtGespeichert);
}

/// Prüft, dass [ziel] ganz im sichtbaren Teil des Dialogs steht.
void _erwarteImBild(WidgetTester tester, Finder ziel) {
  final sichtbar = _sichtbar(tester);
  final stelle = tester.getRect(ziel);
  expect(stelle.top, greaterThanOrEqualTo(sichtbar.top));
  expect(stelle.bottom, lessThanOrEqualTo(sichtbar.bottom));
}

/// Der Ausschnitt, in dem der Inhalt des Dialogs rollt.
Rect _sichtbar(WidgetTester tester) => tester.getRect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(SingleChildScrollView)).first,
    );

const _kaestchen = 'Die Kosten der neuen Abrechnung stehen schon da';

const _frage = 'Ist das eine neue Abrechnung?';
const _loesenTitel = 'Festhalten lösen?';
final _ja = find.widgetWithText(FilledButton, 'Ja, neue Abrechnung');
final _nein = find.widgetWithText(TextButton, 'Nein, nur berichtigt');

/// Ein Repository, dessen festgehaltene Belege sich zunächst nicht lesen lassen.
class _KaputteBelege extends NebenkostenRepository {
  _KaputteBelege(super.db, this.kaputt);

  final bool Function() kaputt;

  @override
  Stream<List<SteuerbelegZeile>> beobachteFestgehaltene35a() =>
      kaputt() ? Stream.error(StateError('kaputt')) : super.beobachteFestgehaltene35a();
}

/// Hält das Schreiben der Eckdaten an, bis [frei] fertig ist.
class _LangsameEckdaten extends NebenkostenRepository {
  _LangsameEckdaten(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> speichereEckdaten(NebenkosteneckdatenCompanion daten) async {
    await frei.future;
    await super.speichereEckdaten(daten);
  }

  @override
  Future<int> beginneAbrechnung(
    NebenkosteneckdatenCompanion eckdaten, {
    ({int steuerjahr, List<Paragraf35aBetrag> betraege})? vorherFesthalten,
    Map<int, double>? anteileAlsVorjahr,
    required DateTime am,
  }) async {
    await frei.future;
    return super.beginneAbrechnung(
      eckdaten,
      vorherFesthalten: vorherFesthalten,
      anteileAlsVorjahr: anteileAlsVorjahr,
      am: am,
    );
  }
}

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('nebenkosten')['ergebnis'] as Map<String, dynamic>;
  double zahl(String name) => (soll[name] as num).toDouble();

  testWidgets('zeigt die geprüfte Abrechnung der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(_kennzahlen(tester), [
      ('Abrechenbare Kosten', euro(zahl('abrechenbar')), 'mein Anteil ohne nicht Umlagefähiges'),
      ('Vorauszahlungen', euro(zahl('vorauszahlungen')), '12 Monate × ${euro(340)}'),
      (
        'Ergebnis',
        euroMitVorzeichen(zahl('ergebnis')),
        'Nachzahlung · laut Vermieter ${euroMitVorzeichen(zahl('lautVermieter'))}',
      ),
      (
        'Empfohlene Vorauszahlung',
        euro(zahl('empfohleneVorauszahlung')),
        '${euroMitVorzeichen(zahl('anpassung'))} pro Monat',
      ),
    ]);
    // Testfall 15: 242,25 € Nachzahlung nach Abzug der nicht umlagefähigen Posten.
    expect(euroMitVorzeichen(zahl('ergebnis')), startsWith('-242,25'));

    expect(_zeilen(tester), {
      'Wohnsituation': 'Miete',
      'Abrechnungszeitraum': '01.01.2025 – 31.12.2025',
      'Abrechnung erhalten am': '15.10.2026 · fristgerecht',
      'Einwendungen möglich bis': '15.10.2027',
      'Wohnfläche': '85 m² von 640 m²',
      'Personen': '3 von 19',
      'Wohneinheiten im Haus': '8',
      'Vergleichswert pro m² und Monat': euro(zahl('vergleichswert')),
      'Kosten gesamt (mein Anteil)': euro(zahl('kostenGesamt')),
      'davon nicht umlagefähig': euro(zahl('nichtUmlagefaehig')),
      'Laut Vermieter-Abrechnung': euroMitVorzeichen(zahl('lautVermieter')),
      'Kosten pro m² und Monat': '${euro(zahl('proQmMonat'))} · über Vergleichswert',
      '§ 35a haushaltsnahe Dienstleistungen': euro(zahl('haushaltsnah')),
      '§ 35a Handwerkerleistungen': euro(zahl('handwerker')),
      'Steuerermäßigung daraus (ca.)': euro(zahl('steuerermaessigung')),
    });

    // 16 Positionen: Kabel-TV und Verwaltung sind nicht umlagefähig, die
    // Hausreinigung ist um 13 % gestiegen.
    expect(_hinweise(tester, 'Nicht umlagefähig'), 2);
    expect(_hinweise(tester, '+13 % ggü. Vorjahr'), 1);
    expect(_hinweise(tester, 'In Ordnung'), 13);
    expect(find.text('16 Positionen'), findsOneWidget);
    expect(find.text(euro(26174)), findsOneWidget);
    // Testfall 5: Grundsteuer 3.200 € bei 85 von 640 m².
    expect(find.text('§ 2 Nr. 1 · Wohnfläche'), findsOneWidget);
    expect(find.text(euro(425)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Positionen ändern und anlegen wirkt auf das Ergebnis', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    // Der Vermieter belegt, dass der Kabelanschluss doch umlagefähig ist.
    await _tippe(tester, find.text('Kabel-TV (Sammelvertrag)'));
    expect(find.text('Kostenposition bearbeiten'), findsOneWidget);
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Umlagefähig'));
    await _tippe(tester, find.text('Ja').last);
    await _tippe(tester, find.text('Speichern'));
    expect(_hinweise(tester, 'Nicht umlagefähig'), 1);
    expect(_kennzahlen(tester).first.$2, euro(zahl('abrechenbar') + 120));

    await _tippe(tester, find.text('Neue Kostenart'));
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(_feld('Kostenart'), 'Aufzug');
    await tester.enterText(_feld('Kosten Haus'), '800');
    await _tippe(
      tester,
      find.widgetWithText(DropdownButtonFormField<Umlageschluessel>, 'Umlageschlüssel'),
    );
    await _tippe(tester, find.text('Einheiten').last);
    await _tippe(tester, find.text('Speichern'));

    // 800 € auf acht Wohneinheiten.
    expect(find.text('Aufzug'), findsOneWidget);
    expect(find.text(euro(100)), findsOneWidget);
    expect(find.text('17 Positionen'), findsOneWidget);
    expect(_zeilen(tester)['Kosten gesamt (mein Anteil)'], euro(zahl('kostenGesamt') + 100));

    await _tippe(tester, find.text('Aufzug'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Kostenposition löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Aufzug'), findsNothing);
    await beendeApp(tester);
  });

  group('Kostenposition: scheitert das Schreiben', () {
    Future<void> sperre(WidgetTester tester, AppDatenbank db, String vorgang) => _schreibe(
          tester,
          () => db.customStatement('CREATE TRIGGER stoerung BEFORE $vorgang ON '
              "nebenkostenpositionen BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
        );

    void erwarteFrei(WidgetTester tester) {
      for (final knopf in [
        find.widgetWithText(FilledButton, 'Speichern'),
        find.widgetWithText(TextButton, 'Abbrechen'),
        find.widgetWithText(TextButton, 'Löschen'),
      ]) {
        expect(tester.widget<ButtonStyleButton>(knopf).onPressed, isNotNull);
      }
    }

    Finder band() =>
        find.descendant(of: find.byType(Dialog), matching: find.byType(Hinweisband));

    testWidgets('beim Speichern bleiben Dialog und Eingaben, der zweite Versuch gelingt',
        (tester) async {
      final db = await _starte(tester);
      final vorher = await _positionen(tester, db);
      await _tippe(tester, find.text('Schornsteinfeger'));
      const eingaben = {
        'Kostenart': 'Kaminkehrer',
        'BetrKV': '§ 2 Nr. 12',
        'Kosten Haus': '512,50',
        'Mein Anteil im Vorjahr': '61,20',
        '§ 35a-Anteil': '80',
      };
      for (final MapEntry(key: feld, value: text) in eingaben.entries) {
        await tester.enterText(_feld(feld), text);
      }
      await sperre(tester, db, 'UPDATE');
      // Im niedrigen Fenster läge das Band sonst unter dem Rand.
      tester.view.physicalSize = const Size(1100, 460);
      await tester.pumpAndSettle();
      await tester.showKeyboard(_feld('Kostenart'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('Kostenposition bearbeiten'), findsOneWidget);
      final gezeigt = tester.widget<Hinweisband>(band());
      expect(gezeigt.typ, StatusTyp.kritisch);
      expect(gezeigt.text, _nichtGespeichert);
      _erwarteImBild(tester, band());
      expect(
        {
          for (final feld in eingaben.keys)
            feld: tester.widget<TextFormField>(_feld(feld)).controller!.text,
        },
        eingaben,
      );
      erwarteFrei(tester);
      expect(await _positionen(tester, db), vorher);

      // Schon ein Versuch, der an der Prüfung hängen bleibt, nimmt die Meldung weg.
      await tester.enterText(_feld('Kostenart'), '');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Speichern'));
      expect(band(), findsNothing);
      await tester.enterText(_feld('Kostenart'), 'Kaminkehrer');
      await tester.pumpAndSettle();

      await _heile(tester, db);
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final danach = await _positionen(tester, db);
      expect(danach, hasLength(vorher.length));
      final neu = danach.singleWhere((p) => p.kostenart == 'Kaminkehrer');
      expect(
        (neu.betrkv, neu.kostenHaus, neu.vorjahrAnteil, neu.anteil35a),
        ('§ 2 Nr. 12', 512.5, 61.2, 0.8),
      );
      await beendeApp(tester);
    });

    testWidgets('beim Anlegen bleibt der Dialog offen und nichts entsteht', (tester) async {
      final db = await _starte(tester);
      final vorher = await _positionen(tester, db);
      await sperre(tester, db, 'INSERT');
      await _tippe(tester, find.text('Neue Kostenart'));
      await tester.enterText(_feld('Kostenart'), 'Aufzug');
      await tester.enterText(_feld('Kosten Haus'), '800');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Neue Kostenposition'), findsOneWidget);
      expect(tester.widget<Hinweisband>(band()).text, _nichtGespeichert);
      expect(await _positionen(tester, db), vorher);

      await _heile(tester, db);
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(await _positionen(tester, db), hasLength(vorher.length + 1));
      await beendeApp(tester);
    });

    testWidgets('beim Löschen bleiben Dialog und Position, der zweite Versuch gelingt',
        (tester) async {
      final db = await _starte(tester);
      final vorher = await _positionen(tester, db);
      await _tippe(tester, find.text('Schornsteinfeger'));
      await tester.enterText(_feld('BetrKV'), 'geändert');
      await sperre(tester, db, 'DELETE');
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);

      expect(find.text('Kostenposition bearbeiten'), findsOneWidget);
      final gezeigt = tester.widget<Hinweisband>(band());
      expect(gezeigt.typ, StatusTyp.kritisch);
      expect(
        gezeigt.text,
        allOf(startsWith('Das ließ sich nicht löschen. ('), contains('gestört'), endsWith(')')),
      );
      _erwarteImBild(tester, band());
      expect(tester.widget<TextFormField>(_feld('BetrKV')).controller!.text, 'geändert');
      erwarteFrei(tester);
      expect(await _positionen(tester, db), vorher);

      await _heile(tester, db);
      await _tippe(tester, find.text('Löschen'));
      await _tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(
        await _positionen(tester, db),
        [for (final p in vorher) if (p.kostenart != 'Schornsteinfeger') p],
      );
      await beendeApp(tester);
    });
  });

  testWidgets('negative Zahlen der Kostenposition nennen ihren Fehler ungekürzt', (tester) async {
    final db = await _starte(tester);
    final vorher = await _positionen(tester, db);
    await _tippe(tester, find.text('Schornsteinfeger'));
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    const felder = ['Kosten Haus', 'Mein Anteil im Vorjahr', '§ 35a-Anteil'];
    for (final feld in felder) {
      await tester.enterText(_feld(feld), '-5');
    }
    await _tippe(tester, find.text('Speichern'));
    for (final feld in felder) {
      final fehler = find.descendant(
        of: _feld(feld),
        matching: find.text('Der Wert darf nicht negativ sein'),
      );
      expect(tester.renderObject<RenderParagraph>(fehler).didExceedMaxLines, isFalse);
    }
    expect(await _positionen(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('ohne Kostenart rollt der Dialog zum Feld und speichert nichts', (tester) async {
    final db = await _starte(tester);
    final vorher = await _positionen(tester, db);
    await _tippe(tester, find.text('Schornsteinfeger'));
    await tester.enterText(_feld('Kostenart'), ' ');
    await tester.enterText(_feld('Kosten Haus'), '');
    tester.view.physicalSize = const Size(1100, 460);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(tester.getRect(_feld('Kostenart')).top, lessThan(_sichtbar(tester).top));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Kostenposition bearbeiten'), findsOneWidget);
    _erwarteImBild(tester, _feld('Kostenart'));
    _erwarteImBild(tester, find.text('Pflichtfeld'));
    expect(await _positionen(tester, db), vorher);
    await beendeApp(tester);
  });

  testWidgets('zu große Kosten meldet ihr Feld, auch wenn § 35a festgehalten ist', (tester) async {
    final db = await _starte(tester);
    await _halteFest(tester);
    const felder = ['Kosten Haus', 'Mein Anteil im Vorjahr'];
    await _tippe(tester, find.text('Schornsteinfeger'));
    for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
      for (final feld in felder) {
        await tester.enterText(_feld(feld), zahl);
      }
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Kostenposition bearbeiten'), findsOneWidget);
      expect(find.text('Die Zahl ist zu groß'), findsNWidgets(2));
    }
    for (final feld in felder) {
      await tester.enterText(_feld(feld), '999.999.999.999.999');
    }
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Kostenposition bearbeiten'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(
      [for (final p in await _positionen(tester, db)) p.kostenHaus],
      contains(999999999999999),
    );
    // Der Bereich zeichnet weiter und lässt sich bedienen.
    expect(find.text('Festhalten lösen'), findsOneWidget);
    expect(find.text('Schornsteinfeger'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('zu große Eckdaten meldet ihr Feld, bei der Vorauszahlung in beiden Einheiten',
      (tester) async {
    final db = await _starte(tester);
    final vorher = await _eckdaten(tester, db);
    const flaechen = ['Meine Wohnfläche', 'Gesamtwohnfläche Haus', 'Vergleichswert pro m²'];
    const vorauszahlung = 'Vorauszahlung pro Monat';
    await _tippe(tester, find.text('Eckdaten ändern'));
    for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
      for (final feld in [...flaechen, vorauszahlung]) {
        await tester.enterText(_feld(feld), zahl);
      }
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Die Zahl ist zu groß'), findsNWidgets(4));
    }
    for (final feld in flaechen) {
      await tester.enterText(_feld(feld), '999.999.999.999.999');
    }
    // Im Monat noch erlaubt, im Jahr zu groß.
    await tester.enterText(_feld(vorauszahlung), '100.000.000.000.000');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
    await tester.tap(find.text('pro Monat'));
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
    expect(await _eckdaten(tester, db), vorher);

    await tester.enterText(_feld(vorauszahlung), '999.999.999.999.999');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Eckdaten ändern'), findsOneWidget);
    expect((await _eckdaten(tester, db)).wohnflaeche, 999999999999999);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('∞'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein winziger Vorjahresanteil lässt die Position stehen und wieder öffnen',
      (tester) async {
    final db = await _starte(tester);
    for (final stellen in [306, 14]) {
      await _tippe(tester, find.text('Schornsteinfeger'));
      await tester.enterText(_feld('Mein Anteil im Vorjahr'), '0,${'0' * stellen}1');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Kostenposition bearbeiten'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.textContaining('9223372036854775807'), findsNothing);
      expect(find.text('Schornsteinfeger'), findsOneWidget);
    }
    await _tippe(tester, find.text('Schornsteinfeger'));
    await tester.enterText(_feld('Mein Anteil im Vorjahr'), '10');
    await _tippe(tester, find.text('Speichern'));
    expect(
      (await _positionen(tester, db))
          .singleWhere((p) => p.kostenart == 'Schornsteinfeger')
          .vorjahrAnteil,
      10,
    );
    await beendeApp(tester);
  });

  testWidgets('eine winzige Wohnfläche des Hauses lässt den Bereich zeichnen', (tester) async {
    await _starte(tester);
    await _tippe(tester, find.text('Eckdaten ändern'));
    await tester.enterText(_feld('Gesamtwohnfläche Haus'), '0,${'0' * 304}1');
    await _tippe(tester, find.text('Speichern'));
    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.textContaining('∞'), findsNothing);
    expect(find.text('Schornsteinfeger'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der § 35a-Anteil einer Position ist höchstens 100 %', (tester) async {
    final db = await _starte(tester);
    final vorher = await _positionen(tester, db);
    await _tippe(tester, find.text('Schornsteinfeger'));
    for (final zahl in ['100,01', '101', '1${'0' * 15}']) {
      await tester.enterText(_feld('§ 35a-Anteil'), zahl);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Kostenposition bearbeiten'), findsOneWidget, reason: zahl);
      expect(
        find.descendant(of: _feld('§ 35a-Anteil'), matching: find.text('Höchstens 100')),
        findsOneWidget,
        reason: zahl,
      );
    }
    expect(await _positionen(tester, db), vorher);
    await tester.enterText(_feld('§ 35a-Anteil'), '100');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Kostenposition bearbeiten'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('zu viele Personen oder Wohneinheiten melden ihr Feld', (tester) async {
    final db = await _starte(tester);
    final vorher = await _eckdaten(tester, db);
    const felder = ['Personen im Haushalt', 'Personen im Haus', 'Wohneinheiten im Haus'];
    await _tippe(tester, find.text('Eckdaten ändern'));
    for (final (zahl, meldung) in [
      ('1${'0' * 15}', 'Die Zahl ist zu groß'),
      ('9223372036854775807', 'Die Zahl ist zu groß'),
      ('9' * 307, 'Die Zahl ist zu groß'),
      ('9' * 320, 'Die Zahl ist zu groß'),
      ('0', 'Ganze Zahl ab 1'),
      ('1,5', 'Ganze Zahl ab 1'),
      ('', 'Ganze Zahl ab 1'),
    ]) {
      for (final feld in felder) {
        await tester.enterText(_feld(feld), zahl);
      }
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(meldung), findsNWidgets(3), reason: zahl);
    }
    expect(await _eckdaten(tester, db), vorher);
    for (final feld in felder) {
      await tester.enterText(_feld(feld), '9' * 15);
    }
    await _tippe(tester, find.text('Speichern'));
    expect((await _eckdaten(tester, db)).personen, 999999999999999);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Eckdaten steuern Fristen und Umlage', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Eckdaten ändern'));
    await tester.enterText(_feld('Zeitraum bis'), '31.12.2024');
    await tester.enterText(_feld('Personen im Haus'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Liegt vor dem Beginn'), findsOneWidget);
    expect(find.text('Ganze Zahl ab 1'), findsOneWidget);

    await tester.enterText(_feld('Zeitraum bis'), '31.12.2025');
    await tester.enterText(_feld('Personen im Haus'), '19');
    // Zugang erst nach dem 31.12.2026: zu spät.
    await tester.enterText(_feld('Abrechnung erhalten am'), '15.01.2027');
    await _tippe(tester, find.text('Speichern'));
    // Der Zugang ist geändert, und die Abrechnung hat Beträge nach § 35a.
    expect(find.text(_frage), findsOneWidget);
    await _tippe(tester, _nein);
    expect(_zeilen(tester)['Abrechnung erhalten am'], '15.01.2027 · verspätet');
    expect(_zeilen(tester)['Einwendungen möglich bis'], '15.01.2028');

    // Die neue Frist steht auch bei den Terminen und führt zurück ins Modul.
    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Einwendungsfrist');
    await tester.pumpAndSettle();
    expect(find.text('15.01.2028'), findsOneWidget);
    await _tippe(tester, find.text('Einwendungsfrist Nebenkostenabrechnung'));
    await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));

    // Im Eigenheim gibt es weder Fristen noch nicht umlagefähige Posten.
    await _tippe(tester, find.text('Eckdaten ändern'));
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<Wohnform>, 'Wohnsituation'));
    await _tippe(tester, find.text('Eigenheim').last);
    await _tippe(tester, find.text('Speichern'));
    expect(find.text(_frage), findsNothing);
    final zeilen = _zeilen(tester);
    expect(zeilen['Wohnsituation'], 'Eigenheim');
    expect(zeilen.containsKey('Abrechnung erhalten am'), isFalse);
    expect(zeilen.containsKey('Laut Vermieter-Abrechnung'), isFalse);
    expect(zeilen['Kosten gesamt (mein Anteil)'], euro(26174));
    expect(_hinweise(tester, 'Nicht umlagefähig'), 0);
    await beendeApp(tester);
  });

  testWidgets('ohne Positionen bietet der Leerzustand die üblichen Kostenarten an', (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    expect(find.text('Noch keine Kostenpositionen'), findsOneWidget);
    expect(_zeilen(tester)['Abrechnung erhalten am'], 'noch offen');
    expect(_kennzahlen(tester).first.$2, euro(0));
    // Ohne Kosten und Vorauszahlungen ist das Ergebnis weder Guthaben noch Nachzahlung.
    expect(_kennzahlen(tester)[2].$3, 'ausgeglichen');

    await _tippe(tester, find.text('Übliche Kostenarten anlegen'));
    expect(find.text('Noch keine Kostenpositionen'), findsNothing);
    expect(find.text('16 Positionen'), findsOneWidget);
    expect(find.text('Grundsteuer'), findsOneWidget);
    // Ohne Vorjahreswerte gibt es nur den Hinweis auf nicht Umlagefähiges.
    expect(_hinweise(tester, 'Nicht umlagefähig'), 2);
    expect(_hinweise(tester, 'In Ordnung'), 14);
    expect(find.text('Prüftipps'), findsOneWidget);
    expect(_baender(tester), [
      (
        StatusTyp.info,
        'Die Kosten der Abrechnung fehlen noch. Bis du sie einträgst, sagt das Ergebnis nichts '
            'aus.',
      ),
    ]);
    await beendeApp(tester);
  });

  group('§ 35a festhalten', () {
    testWidgets('ersetzt die automatischen Belege, Lösen stellt sie wieder her', (tester) async {
      final db = await _starte(tester);
      final vorher = await _steuer(tester, 2026);
      expect(vorher.$1, [(120.0, true), (765.0, true)]);
      expect(
        tester.widget<Tooltip>(find.ancestor(
          of: find.text('§ 35a für 2026 festhalten'),
          matching: find.byType(Tooltip),
        )).message,
        'Legt die Beträge als Belege im Modul Steuer an. Sie bleiben, wenn du die nächste '
        'Abrechnung einträgst.',
      );

      await _halteFest(tester);
      expect(find.text('2 Belege für 2026 angelegt.'), findsOneWidget);
      expect(_zeilen(tester)['§ 35a festgehalten'], 'für 2026 · am 03.12.2026');
      expect(_zeilen(tester).containsKey('Nicht als Beleg da'), isFalse);
      expect(_baender(tester), isEmpty);
      final belege = await _festgehaltene(tester, db);
      expect(belege.map((b) => (b.steuerjahr, b.datum)).toSet(), {(2026, _tag(2026, 10, 15))});
      // Dieselben Beträge, jeder einmal, jetzt von Hand änderbar.
      final fest = await _steuer(tester, 2026);
      expect(fest.$1, [(120.0, false), (765.0, false)]);
      expect(fest.$2, closeTo(vorher.$2, 0.005));

      await _tippe(tester, find.text('Festhalten lösen'));
      expect(find.text(_loesenTitel), findsOneWidget);
      expect(
        find.text('Die App löscht 2 Belege dieser Abrechnung aus dem Modul Steuer. Danach zählen '
            'wieder die Beträge, die hier stehen, im Steuerjahr 2026.'),
        findsOneWidget,
      );
      // Unverändert: weder Warnung noch anderes Jahr noch Abgabe.
      expect(_baender(tester), isEmpty);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect(find.text('Festhalten gelöst.'), findsOneWidget);
      expect(find.text('§ 35a für 2026 festhalten'), findsOneWidget);
      expect(_zeilen(tester).containsKey('§ 35a festgehalten'), isFalse);
      expect(await _festgehaltene(tester, db), isEmpty);
      expect((await _eckdaten(tester, db)).paragraf35aFestgehaltenAm, isNull);
      final danach = await _steuer(tester, 2026);
      expect(danach.$1, vorher.$1);
      expect(danach.$2, closeTo(vorher.$2, 0.005));
      await beendeApp(tester);
    });

    testWidgets('für ein anderes, schon abgegebenes Jahr', (tester) async {
      final db = await _starte(tester, abgegeben: {2025});
      await _tippe(tester, find.text('§ 35a für 2026 festhalten'));
      expect(find.text('2026 – Abrechnung erhalten am 15.10.2026'), findsOneWidget);
      expect(find.text('Die Wahl gilt für alle Beträge dieser Abrechnung.'), findsOneWidget);
      expect(_baender(tester), isEmpty);
      await _waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
      const abgegeben = (
        StatusTyp.neutral,
        'Für 2025 ist schon eine Erklärung abgegeben. Die Schätzung vom Tag der Abgabe ändert '
            'sich nicht.',
      );
      expect(_baender(tester), [abgegeben]);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2025 angelegt.'), findsOneWidget);
      expect(_zeilen(tester)['§ 35a festgehalten'], 'für 2025 · am 03.12.2026');
      expect((await _steuer(tester, 2025)).$1, [(120.0, false), (765.0, false)]);
      expect((await _steuer(tester, 2026)).$1, isEmpty);

      await _tippe(tester, find.text('Festhalten lösen'));
      expect(_baender(tester), [
        (StatusTyp.info, 'Bisher zählen die Belege für 2025, danach für 2026.'),
        abgegeben,
      ]);
      // Abbrechen und Escape lassen die Belege stehen.
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      expect(await _festgehaltene(tester, db), hasLength(2));
      await _tippe(tester, find.text('Festhalten lösen'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(_loesenTitel), findsNothing);
      expect(await _festgehaltene(tester, db), hasLength(2));
      await beendeApp(tester);
    });

    testWidgets('ohne Zugang muss das Jahr gewählt werden', (tester) async {
      final db = await _starte(tester, eckdaten: _ohneZugang);
      expect(_baender(tester), [
        (
          StatusTyp.warnung,
          'Ohne „Abrechnung erhalten am“ zählen die § 35a-Beträge in keinem Steuerjahr. Trag das '
              'Datum in den Eckdaten ein oder halte die Beträge für ein Jahr fest.',
        ),
      ]);
      await _tippe(tester, find.text('§ 35a festhalten'));
      expect(
        find.text('Das Datum, an dem du die Abrechnung bekommen hast, fehlt. Wähle das '
            'Steuerjahr selbst.'),
        findsOneWidget,
      );
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('Bitte ein Steuerjahr wählen'), findsOneWidget);
      expect(await _festgehaltene(tester, db), isEmpty);
      await _waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
      expect(find.text('Bitte ein Steuerjahr wählen'), findsNothing);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2025 angelegt.'), findsOneWidget);
      expect(_baender(tester), isEmpty);

      await _tippe(tester, find.text('Festhalten lösen'));
      expect(
        find.text('Die App löscht 2 Belege dieser Abrechnung aus dem Modul Steuer. Ohne '
            '„Abrechnung erhalten am“ zählen die Beträge danach in keinem Steuerjahr.'),
        findsOneWidget,
      );
      expect(_baender(tester), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('Escape und Abbrechen im Dialog schreiben nichts', (tester) async {
      final db = await _starte(tester);
      await _tippe(tester, find.text('§ 35a für 2026 festhalten'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('§ 35a-Beträge festhalten'), findsNothing);
      await _tippe(tester, find.text('§ 35a für 2026 festhalten'));
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      expect(await _festgehaltene(tester, db), isEmpty);
      expect((await _eckdaten(tester, db)).paragraf35aFestgehaltenAm, isNull);
      await beendeApp(tester);
    });

    for (final (wohnform, hinweise) in const [
      (
        'Miete',
        [
          'Vorgabe ist das Jahr, in dem du die Abrechnung bekommen hast. Laufende Leistungen wie '
              'Reinigung darfst du auch im Jahr der Vorauszahlungen ansetzen, aber nie doppelt.',
          'Weist die Abrechnung die Beträge nicht getrennt aus, bitte den Vermieter um eine '
              'Bescheinigung nach § 35a EStG.',
        ],
      ),
      (
        'Eigenheim',
        [
          'Bei eigenen Rechnungen zählt das Jahr, in dem du bezahlt hast, in einer '
              'Eigentümergemeinschaft in der Regel das Jahr des Beschlusses über die Abrechnung. '
              'Setz keinen Betrag doppelt an.',
          'Weist eine Abrechnung der Eigentümergemeinschaft die Beträge nicht getrennt aus, bitte '
              'den Verwalter um eine Bescheinigung nach § 35a EStG.',
        ],
      ),
    ]) {
      testWidgets('Hinweise bei $wohnform', (tester) async {
        await _starte(
          tester,
          eckdaten: NebenkosteneckdatenCompanion(
            wohnform: Value(wohnform),
            bis: Value(_tag(2026, 6, 30)),
          ),
        );
        await _tippe(tester, find.text('§ 35a für 2026 festhalten'));
        expect(
          find.text('2026 – erhalten am 15.10.2026, auch Zeitraum der Abrechnung'),
          findsOneWidget,
        );
        for (final hinweis in hinweise) {
          expect(find.text(hinweis), findsOneWidget);
        }
        await beendeApp(tester);
      });
    }

    testWidgets('geänderte und gelöschte Belege', (tester) async {
      final db = await _starte(tester);
      await _halteFest(tester);
      Future<void> aendere(double betrag, SteuerbelegeCompanion daten) => _schreibe(
            tester,
            () => (db.update(db.steuerbelege)
                  ..where((b) => b.herkunft.equals('nebenkosten') & b.betrag.equals(betrag)))
                .write(daten),
          );
      Future<bool> warnt() => _warntBeimLoesen(tester);

      // Weniger als ein Cent ist keine Abweichung.
      await aendere(765, const SteuerbelegeCompanion(betrag: Value(765.001)));
      expect(_baender(tester), isEmpty);
      expect(await warnt(), isFalse);
      await aendere(765.001, const SteuerbelegeCompanion(betrag: Value(700)));
      expect(_baender(tester), [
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
          SteuerbelegeCompanion(datum: Value(_tag(2026, 10, 16))),
          SteuerbelegeCompanion(datum: Value(_tag(2026, 10, 15))),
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

      await _schreibe(
        tester,
        () => (db.delete(db.steuerbelege)
              ..where((b) => b.herkunft.equals('nebenkosten') & b.betrag.equals(120)))
            .go(),
      );
      expect(_zeilen(tester)['Nicht als Beleg da'], 'Handwerkerleistungen ${euro(120)}');
      expect(_baender(tester), isEmpty);
      await _tippe(tester, find.text('Festhalten lösen'));
      expect(find.textContaining('Die App löscht 1 Beleg dieser Abrechnung'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

      await _schreibe(
        tester,
        () => (db.delete(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).go(),
      );
      expect(_zeilen(tester)['§ 35a festgehalten'], 'am 03.12.2026 · keine Belege mehr da');
      expect(_zeilen(tester).containsKey('Nicht als Beleg da'), isFalse);
      expect(_baender(tester), isEmpty);
      await _tippe(tester, find.text('Festhalten lösen'));
      expect(
        find.text('Danach zählen wieder die Beträge, die hier stehen, im Steuerjahr 2026.'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('ein nachgetragener Zugang ist keine Änderung der Belege', (tester) async {
      final db = await _starte(tester, eckdaten: _ohneZugang);
      await _tippe(tester, find.text('§ 35a festhalten'));
      await _waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(await _warntBeimLoesen(tester), isFalse);

      await _schreibe(
        tester,
        () => NebenkostenRepository(db).speichereEckdaten(
          NebenkosteneckdatenCompanion(erhaltenAm: Value(_tag(2026, 10, 15))),
        ),
      );
      expect((await _festgehaltene(tester, db)).first.datum, _tag(2026, 12, 3));
      expect(await _warntBeimLoesen(tester), isFalse);
      // Ein drittes Datum hat jemand von Hand eingetragen.
      await _schreibe(
        tester,
        () => (db.update(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten')))
            .write(SteuerbelegeCompanion(datum: Value(_tag(2026, 11, 1)))),
      );
      expect(await _warntBeimLoesen(tester), isTrue);
      await beendeApp(tester);
    });

    testWidgets('eine danach geänderte Abrechnung lässt die Warnung erscheinen', (tester) async {
      final db = await _starte(tester);
      await _halteFest(tester);
      expect(await _warntBeimLoesen(tester), isFalse);
      await _schreibe(
        tester,
        () => (db.update(db.nebenkostenpositionen)..where((p) => p.art35a.equals('Handwerker')))
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(5000))),
      );
      expect((await _festgehaltene(tester, db)).map((b) => b.betrag), contains(120));
      expect(await _warntBeimLoesen(tester), isTrue);
      await beendeApp(tester);
    });

    testWidgets('ohne Zugang steht auch das Jahr nach dem Zeitraum zur Wahl', (tester) async {
      final db = await _starte(tester, eckdaten: _ohneZugang);
      await _tippe(tester, find.text('§ 35a festhalten'));
      expect(_steuerjahre(tester), ['2025 – Zeitraum der Abrechnung', '2026']);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));

      // Nach einer Änderung am Repository gilt beim nächsten Öffnen der neue Stand.
      final repo = NebenkostenRepository(db);
      await _schreibe(
        tester,
        () => repo.speichereEckdaten(
          NebenkosteneckdatenCompanion(erhaltenAm: Value(_tag(2026, 10, 15))),
        ),
      );
      await _tippe(tester, find.text('§ 35a für 2026 festhalten'));
      expect(_steuerjahre(tester), [
        '2026 – Abrechnung erhalten am 15.10.2026',
        '2025 – Zeitraum der Abrechnung',
      ]);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen'));
      await _schreibe(tester, () => repo.speichereEckdaten(_ohneZugang));

      await _tippe(tester, find.text('§ 35a festhalten'));
      await _waehleJahr(tester, '2026');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2026 angelegt.'), findsOneWidget);
      expect((await _festgehaltene(tester, db)).map((b) => b.steuerjahr).toSet(), {2026});
      await beendeApp(tester);
    });

    testWidgets('ein Folgejahr nach dem Stichtag steht nicht zur Wahl', (tester) async {
      await _starte(tester, eckdaten: _ohneZugang, uhr: () => DateTime(2025, 12, 3, 8));
      await _tippe(tester, find.text('§ 35a festhalten'));
      expect(_steuerjahre(tester), ['2025 – Zeitraum der Abrechnung']);
      await beendeApp(tester);
    });

    testWidgets('weichen beide Arten ab, nennt das Band sie nacheinander', (tester) async {
      final db = await _starte(tester);
      await _halteFest(tester);
      for (final (alt, neu) in [(765.0, 700.0), (120.0, 100.0)]) {
        await _schreibe(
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
      expect(_baender(tester), [abweichung(765, 120)]);

      // Ohne Kosten steht deren Band zuerst.
      await _schreibe(
        tester,
        () => db
            .update(db.nebenkostenpositionen)
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(0))),
      );
      expect(_baender(tester), [
        (
          StatusTyp.info,
          'Die Kosten der Abrechnung fehlen noch. Bis du sie einträgst, sagt das Ergebnis nichts '
              'aus.',
        ),
        abweichung(0, 0),
      ]);
      await beendeApp(tester);
    });

    testWidgets('ohne Beträge nach § 35a gibt es nichts festzuhalten', (tester) async {
      final db = await _starte(tester);
      expect(find.text('§ 35a für 2026 festhalten'), findsOneWidget);
      await _schreibe(
        tester,
        () => db
            .update(db.nebenkostenpositionen)
            .write(const NebenkostenpositionenCompanion(art35a: Value('–'))),
      );
      final zeilen = _zeilen(tester);
      expect(zeilen['§ 35a haushaltsnahe Dienstleistungen'], euro(0));
      expect(zeilen['§ 35a Handwerkerleistungen'], euro(0));
      expect(find.text('Ergebnis'), findsWidgets);
      expect(find.textContaining('festhalten'), findsNothing);
      expect(find.text('Festhalten lösen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('mit nur einer Art entsteht ein Beleg', (tester) async {
      final db = await _starte(tester);
      await _schreibe(
        tester,
        () => (db.delete(db.nebenkostenpositionen)..where((p) => p.art35a.equals('Handwerker')))
            .go(),
      );
      await _halteFest(tester);
      expect(find.text('1 Beleg für 2026 angelegt.'), findsOneWidget);
      expect((await _festgehaltene(tester, db)).single.betrag, 765);
      await beendeApp(tester);
    });

    testWidgets('das gewählte Jahr bleibt, wenn bei offenem Dialog das Jahr wechselt',
        (tester) async {
      var jetzt = DateTime(2026, 12, 31, 23, 50);
      final db = await _starte(
        tester,
        uhr: () => jetzt,
        eckdaten: const NebenkosteneckdatenCompanion(
          erhaltenAm: Value(null),
          von: Value(null),
          bis: Value(null),
        ),
      );
      await _tippe(tester, find.text('§ 35a festhalten'));
      // Ohne Zugang und Zeitraum steht hinter dem Jahr kein Grund.
      await _waehleJahr(tester, '2025');
      jetzt = DateTime(2027, 1, 1, 0, 1);
      ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)))
          .invalidate(stichtagProvider);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2025').hitTestable(), findsOneWidget);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2025 angelegt.'), findsOneWidget);
      expect(_zeilen(tester)['§ 35a festgehalten'], 'für 2025 · am 01.01.2027');
      expect((await _festgehaltene(tester, db)).map((b) => b.steuerjahr).toSet(), {2025});
      await beendeApp(tester);
    });

    testWidgets('scheitert das Schreiben, sagen es Dialog und Meldung', (tester) async {
      final db = await _starte(tester);
      await _stoere(tester, db);
      await _halteFest(tester);
      _erwarteSchreibfehler(tester);
      expect(find.text('§ 35a-Beträge festhalten'), findsOneWidget);
      expect(await _festgehaltene(tester, db), isEmpty);
      await _heile(tester, db);
      await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
      expect(find.text('2 Belege für 2026 angelegt.'), findsOneWidget);

      await _stoere(tester, db);
      await _tippe(tester, find.text('Festhalten lösen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
      expect(find.text('Festhalten gelöst.'), findsNothing);
      final meldung = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text));
      expect(tester.widget<Text>(meldung).data, _nichtGespeichert);
      expect(await _festgehaltene(tester, db), hasLength(2));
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
              .overrideWith((ref) => _KaputteBelege(ref.watch(datenbankProvider), () => kaputt)),
        ],
      );
      await _oeffne(tester);
      expect(_baender(tester), [
        (StatusTyp.kritisch, 'Ob die § 35a-Beträge festgehalten sind, ließ sich nicht lesen.'),
      ]);
      expect(find.text('§ 35a für 2026 festhalten'), findsNothing);

      const band = 'Die bisherige Abrechnung ließ sich nicht lesen. Gespeichert wurde nichts. '
          'Bitte noch einmal speichern.';
      await _aendereZeitraum(tester);
      expect(find.text(band), findsOneWidget);
      expect((await _eckdaten(tester, db)).bis, _tag(2025, 12, 31));
      kaputt = false;
      // Der alte Fehler zählt nicht mehr: Schon der nächste Versuch gelingt.
      await _tippe(tester, find.text('Speichern'));
      expect(find.text(band), findsNothing);
      expect(find.text(_frage), findsOneWidget);
      await _tippe(tester, _nein);
      expect((await _eckdaten(tester, db)).bis, _tag(2025, 12, 30));
      await beendeApp(tester);
    });
  });

  group('neue Abrechnung', () {
    const kostensatz = 'Die Kosten setzt die App dann auf 0 €, dein bisheriger Anteil wird zum '
        'Vorjahr.';

    testWidgets('hält vorher fest, leert die Kosten und füllt das Vorjahr', (tester) async {
      final db = await _starte(tester);
      final vorher = await _positionen(tester, db);
      final alteNr = (await _eckdaten(tester, db)).abrechnungNr;
      await _aendereZeitraum(tester);
      expect(
        find.text('Du hast Zeitraum oder Zugang geändert. Bei einer neuen Abrechnung hält die '
            'App vorher die § 35a-Beträge der bisherigen fest: zusammen ${euro(885)} für 2026.'),
        findsOneWidget,
      );
      expect(find.text(kostensatz), findsOneWidget);
      await _tippe(tester, _ja);

      expect(
        find.text('2 Belege für 2026 angelegt. Trag jetzt die Kosten der neuen Abrechnung ein.'),
        findsOneWidget,
      );
      expect(find.text('Eckdaten ändern'), findsOneWidget);
      final nachher = await _positionen(tester, db);
      expect(nachher.map((p) => p.kostenHaus).toSet(), {0.0});
      // Grundsteuer: 3.200 € auf 85 von 640 m².
      expect(vorher.first.kostenHaus, 3200);
      expect(nachher.first.vorjahrAnteil, closeTo(425, 0.005));
      final eckdaten = await _eckdaten(tester, db);
      expect(eckdaten.bis, _tag(2025, 12, 30));
      expect(eckdaten.abrechnungNr, isNot(alteNr));
      expect(eckdaten.paragraf35aFestgehaltenAm, isNull);
      expect(await _festgehaltene(tester, db), hasLength(2));
      expect((await _steuer(tester, 2026)).$1, [(120.0, false), (765.0, false)]);
      expect(_baender(tester).single.$2, startsWith('Die Kosten der Abrechnung fehlen noch.'));
      await beendeApp(tester);
    });

    testWidgets('eine Position ohne Kosten behält kein altes Vorjahr',
        (tester) async {
      final db = await _starte(tester);
      await _schreibe(
        tester,
        () => (db.update(db.nebenkostenpositionen)..where((p) => p.kostenart.equals('Grundsteuer')))
            .write(const NebenkostenpositionenCompanion(kostenHaus: Value(0))),
      );
      await _aendereZeitraum(tester);
      await _tippe(tester, _ja);
      // 410 € standen dort; ohne Anteil gibt es keinen Vorjahreswert.
      expect((await _positionen(tester, db)).first.vorjahrAnteil, isNull);
      await beendeApp(tester);
    });

    testWidgets('nach dem Festhalten bleiben die Belege stehen', (tester) async {
      final db = await _starte(tester);
      await _halteFest(tester);
      await _aendereZeitraum(tester);
      expect(
        find.text('Du hast Zeitraum oder Zugang geändert. Bei einer neuen Abrechnung bleiben die '
            'festgehaltenen § 35a-Belege der bisherigen stehen. Hast du nur berichtigt, ändert '
            'sich an den Belegen nichts.'),
        findsOneWidget,
      );
      expect(find.text('Dann bleiben die Kosten, wie sie sind.'), findsOneWidget);
      await _tippe(tester, _ja);
      expect(find.text('Trag jetzt die Kosten der neuen Abrechnung ein.'), findsOneWidget);
      expect(await _festgehaltene(tester, db), hasLength(2));
      expect((await _eckdaten(tester, db)).paragraf35aFestgehaltenAm, isNull);
      expect((await _positionen(tester, db)).map((p) => p.kostenHaus).toSet(), {0.0});
      await beendeApp(tester);
    });

    testWidgets('mit Kästchen bleiben die Kosten, und nichts wird festgehalten', (tester) async {
      final db = await _starte(tester, eckdaten: _ohneZugang);
      final vorher = await _positionen(tester, db);
      await _aendereZeitraum(tester);
      expect(
        find.text('Dann bleiben die Kosten, wie sie sind, und für die bisherige Abrechnung hält '
            'die App nichts fest. Fehlen ihre § 35a-Beträge, trag sie im Modul „Steuer“ als '
            'Beleg ein.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text(_kaestchen));
      expect(find.text(kostensatz), findsNothing);
      expect(find.text('Steuerjahr'), findsNothing);
      await _tippe(tester, _ja);
      expect(find.text('Neue Abrechnung begonnen.'), findsOneWidget);
      expect(await _positionen(tester, db), vorher);
      expect(await _festgehaltene(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('mit Kästchen wird auch bei bekanntem Zugang nichts festgehalten',
        (tester) async {
      final db = await _starte(tester);
      final vorher = await _positionen(tester, db);
      final alteNr = (await _eckdaten(tester, db)).abrechnungNr ?? 1;
      await _aendereZeitraum(tester);
      await _tippe(tester, find.text(_kaestchen));
      await _tippe(tester, _ja);
      expect(find.text('Neue Abrechnung begonnen.'), findsOneWidget);
      // Dort stehen schon die Kosten der neuen Abrechnung.
      expect(await _festgehaltene(tester, db), isEmpty);
      expect(await _positionen(tester, db), vorher);
      expect((await _eckdaten(tester, db)).abrechnungNr, alteNr + 1);
      await beendeApp(tester);
    });

    for (final neu in [true, false]) {
      testWidgets(
          'ein beim Speichern geöffneter Kalender hält „Eckdaten ändern“ nicht offen: '
          '${neu ? 'neue Abrechnung' : 'gleicher Zeitraum'}', (tester) async {
        final frei = Completer<void>();
        final db = await _starte(tester, ueberschreiben: [
          nebenkostenRepositoryProvider
              .overrideWith((ref) => _LangsameEckdaten(ref.watch(datenbankProvider), frei)),
        ]);
        final vorher = await _positionen(tester, db);
        final alteNr = (await _eckdaten(tester, db)).abrechnungNr ?? 1;
        if (neu) {
          await _aendereZeitraum(tester);
          await _tippe(tester, find.text(_kaestchen));
          await _tippe(tester, _ja);
        } else {
          await _tippe(tester, find.text('Eckdaten ändern'));
          await _tippe(tester, find.text('Speichern'));
        }
        await _tippe(tester, find.byTooltip('Kalender öffnen').first);
        expect(find.byType(DatePickerDialog), findsOneWidget);

        frei.complete();
        await tester.pumpAndSettle();
        // Offen fragte „Speichern“ noch einmal und leerte die neuen Kosten.
        expect(tester.takeException(), isNull);
        expect(find.byType(Dialog), findsNothing);
        expect(
          find.text('Neue Abrechnung begonnen.'),
          neu ? findsOneWidget : findsNothing,
        );
        expect((await _eckdaten(tester, db)).abrechnungNr ?? 1, neu ? alteNr + 1 : alteNr);
        expect(await _positionen(tester, db), vorher);
        await beendeApp(tester);
      });
    }

    for (final neu in [true, false]) {
      testWidgets(
          'scheitert erst das Schließen, meldet „Eckdaten ändern“ kein gescheitertes Speichern: '
          '${neu ? 'neue Abrechnung' : 'gleicher Zeitraum'}', (tester) async {
        final frei = Completer<void>();
        final db = await _starte(tester, ueberschreiben: [
          nebenkostenRepositoryProvider
              .overrideWith((ref) => _LangsameEckdaten(ref.watch(datenbankProvider), frei)),
        ]);
        final alteNr = (await _eckdaten(tester, db)).abrechnungNr ?? 1;
        await _tippe(tester, find.text('Eckdaten ändern'));
        if (neu) await tester.enterText(_feld('Zeitraum bis'), '30.12.2025');
        final fehler = druecke(tester, 'Speichern');
        await tester.pumpAndSettle();
        if (neu) {
          await _tippe(tester, find.text(_kaestchen));
          await _tippe(tester, _ja);
        }
        await legeStoerendeSeiteDarueber(tester);
        frei.complete();
        await tester.pumpAndSettle();

        expect(find.textContaining('Das ließ sich nicht speichern.'), findsNothing);
        expect(fehler, hasLength(1));
        expect((await _eckdaten(tester, db)).abrechnungNr ?? 1, neu ? alteNr + 1 : alteNr);
        await beendeApp(tester);
      });
    }

    testWidgets('bei „Nein, nur berichtigt“ bleibt das Kästchen ohne Folge', (tester) async {
      final db = await _starte(tester);
      final eckdaten = await _eckdaten(tester, db);
      final positionen = await _positionen(tester, db);
      await _aendereZeitraum(tester);
      await _tippe(tester, find.text(_kaestchen));
      await _tippe(tester, _nein);
      expect(find.byType(SnackBar), findsNothing);
      expect(await _eckdaten(tester, db), eckdaten.copyWith(bis: Value(_tag(2025, 12, 30))));
      expect(await _positionen(tester, db), positionen);
      expect(await _festgehaltene(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Schreiben, bleibt der Dialog offen und sagt es', (tester) async {
      final db = await _starte(tester);
      final positionen = await _positionen(tester, db);
      await _stoere(tester, db);
      for (final antwort in [_nein, _ja]) {
        if (antwort == _nein) {
          await _aendereZeitraum(tester);
        } else {
          await _tippe(tester, find.text('Speichern'));
        }
        await _tippe(tester, antwort);
        _erwarteSchreibfehler(tester);
        expect(find.text('30.12.2025'), findsOneWidget);
        expect((await _eckdaten(tester, db)).bis, _tag(2025, 12, 31));
        expect(await _positionen(tester, db), positionen);
        expect(await _festgehaltene(tester, db), isEmpty);
      }
      await _heile(tester, db);
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, _ja);
      expect(await _festgehaltene(tester, db), hasLength(2));
      await beendeApp(tester);
    });

    for (final (wahl, belege, meldung) in const [
      (
        '2025 – Zeitraum der Abrechnung',
        2,
        '2 Belege für 2025 angelegt. Trag jetzt die Kosten der neuen Abrechnung ein.',
      ),
      ('nicht festhalten', 0, 'Trag jetzt die Kosten der neuen Abrechnung ein.'),
    ]) {
      testWidgets('ohne Zugang mit der Wahl „$wahl“', (tester) async {
        final db = await _starte(tester, eckdaten: _ohneZugang);
        await _aendereZeitraum(tester);
        expect(
          find.text('Du hast Zeitraum oder Zugang geändert. Die bisherige Abrechnung hat '
              '§ 35a-Beträge von zusammen ${euro(885)}, aber kein Datum unter „Abrechnung '
              'erhalten am“. Wähle, für welches Steuerjahr die App sie bei einer neuen '
              'Abrechnung festhält.'),
          findsOneWidget,
        );
        await _tippe(tester, _ja);
        expect(find.text('Bitte ein Steuerjahr wählen'), findsOneWidget);
        expect(find.text(_frage), findsOneWidget);
        await _waehleJahr(tester, wahl);
        await _tippe(tester, _ja);
        expect(find.text(meldung), findsOneWidget);
        final angelegt = await _festgehaltene(tester, db);
        expect(angelegt, hasLength(belege));
        expect(angelegt.every((b) => b.steuerjahr == 2025), isTrue);
        expect((await _positionen(tester, db)).map((p) => p.kostenHaus).toSet(), {0.0});
        await beendeApp(tester);
      });
    }

    testWidgets('ohne Zugang steht auch hier das Jahr nach dem Zeitraum zur Wahl',
        (tester) async {
      final db = await _starte(tester, eckdaten: _ohneZugang);
      await _aendereZeitraum(tester);
      expect(
        _steuerjahre(tester),
        ['2025 – Zeitraum der Abrechnung', '2026', 'nicht festhalten'],
      );
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen').last);
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen').last);

      // Zur Wahl stehen immer die Jahre der gespeicherten Abrechnung.
      await _schreibe(
        tester,
        () => NebenkostenRepository(db).speichereEckdaten(
          NebenkosteneckdatenCompanion(
            von: Value(_tag(2023, 7, 1)),
            bis: Value(_tag(2024, 6, 30)),
          ),
        ),
      );
      await _aendereZeitraum(tester);
      expect(_steuerjahre(tester), [
        '2023 – Zeitraum der Abrechnung',
        '2024 – Zeitraum der Abrechnung',
        '2025',
        'nicht festhalten',
      ]);
      await _waehleJahr(tester, '2025');
      await _tippe(tester, _ja);
      expect((await _festgehaltene(tester, db)).map((b) => b.steuerjahr).toSet(), {2025});
      await beendeApp(tester);
    });

    testWidgets('Abbrechen, Escape und die Eingabetaste schreiben nichts', (tester) async {
      final db = await _starte(tester);
      final eckdaten = await _eckdaten(tester, db);
      final positionen = await _positionen(tester, db);
      await _aendereZeitraum(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text(_frage), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(_frage), findsNothing);
      // Der Dialog dahinter bleibt mit der Eingabe offen.
      expect(find.text('30.12.2025'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      await _tippe(tester, find.widgetWithText(TextButton, 'Abbrechen').last);
      expect(find.text(_frage), findsNothing);
      expect(await _eckdaten(tester, db), eckdaten);
      expect(await _positionen(tester, db), positionen);
      expect(await _festgehaltene(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('eine Berichtigung lässt festgehaltene Belege, wie sie sind', (tester) async {
      final db = await _starte(tester);
      await _halteFest(tester);
      final belege = await _festgehaltene(tester, db);
      await _aendereZeitraum(tester);
      await _tippe(tester, _nein);
      expect((await _eckdaten(tester, db)).bis, _tag(2025, 12, 30));
      expect(await _festgehaltene(tester, db), belege);
      expect(_zeilen(tester)['§ 35a festgehalten'], 'für 2026 · am 03.12.2026');
      await beendeApp(tester);
    });
  });

  testWidgets('bei 1100 × 700 sind alle Knöpfe erreichbar und die Zeilen vollständig',
      (tester) async {
    final db = await _starte(
      tester,
      eckdaten: _ohneZugang,
      abgegeben: {2025},
      fenster: const Size(1100, 700),
    );
    await _tippe(tester, find.text('§ 35a festhalten'));
    await _waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
    await _tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
    await _schreibe(
      tester,
      () => (db.delete(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).go(),
    );
    // Der Wert braucht zwei Zeilen; keine Bezeichnung endet mit „…“.
    final wert = find.text('am 03.12.2026 · keine Belege mehr da');
    expect(tester.getSize(wert).height, greaterThan(30));
    for (final z in find.byType(Kennzahlzeile).evaluate()) {
      for (final text in find
          .descendant(of: find.byWidget(z.widget), matching: find.byType(Text))
          .evaluate()) {
        expect((text.widget as Text).overflow, isNull);
      }
    }
    await _tippe(tester, find.text('Festhalten lösen'));
    await _tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
    await _aendereZeitraum(tester);
    for (final knopf in ['Abbrechen', 'Nein, nur berichtigt', 'Ja, neue Abrechnung']) {
      await tester.ensureVisible(find.text(knopf).last);
      await tester.pumpAndSettle();
      expect(find.text(knopf).last.hitTestable(), findsOneWidget, reason: knopf);
    }
    await beendeApp(tester);
  });
}
