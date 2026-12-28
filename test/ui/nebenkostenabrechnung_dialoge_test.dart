// „Neue Abrechnung“, „Eckdaten“ und „Abrechnung löschen?“ samt den Wegen dazwischen.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:finanzplanung/domain/nebenkosten/zeitanteil.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/infozeichen.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zaehler/nebenkostenabrechnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';
import 'kostenarten_daten.dart' show ladeHauskosten, trageKostenartEin;
import 'mappe_daten.dart';
import 'nebenkosten_helfer.dart' show kartenzeilen, kennzahlen, leseSteuer;
import 'test_app.dart';

const _langerName = 'Ferienwohnung Müritz mit Bootssteg, Gartenhaus und Stellplatz';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

Finder _imDialog(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));

Finder _feld(String bezeichnung) => find.ancestor(
      of: find.text(bezeichnung),
      matching: find.byType(TextFormField),
    );

String _inhalt(WidgetTester tester, String feld) =>
    tester.widget<TextFormField>(_feld(feld)).controller!.text;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _schreibeIn(WidgetTester tester, String feld, String text) async {
  await tester.enterText(_feld(feld), text);
  await tester.pumpAndSettle();
}

/// „Neue Abrechnung“ im Leerzustand; derselbe Knopf steht auch im Kopf.
final _neuImLeerzustand = find.descendant(
  of: find.byType(Leerzustand),
  matching: find.text('Neue Abrechnung'),
);

Future<void> _speichere(WidgetTester tester) => _tippe(tester, find.text('Speichern'));

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));

/// Wartet nicht auf das Ergebnis: Der Dialog liefert es erst beim Schließen.
Future<void> _oeffneNeue(
  WidgetTester tester, {
  int? wohnungId,
  Abrechnungsart? art,
  DateTime? von,
  DateTime? bis,
  int? berichtigt,
}) async {
  final element = tester.element(find.byType(NebenkostenBereich));
  unawaited(zeigeNeueAbrechnung(
    element,
    element as WidgetRef,
    wohnungId: wohnungId,
    art: art,
    von: von,
    bis: bis,
    berichtigt: berichtigt,
  ));
  await tester.pumpAndSettle();
}

Future<void> _oeffneEckdaten(WidgetTester tester, int id, {Eckdatenstelle? stelle}) async {
  final element = tester.element(find.byType(NebenkostenBereich));
  unawaited(zeigeEckdaten(element, element as WidgetRef, id, stelle: stelle));
  await tester.pumpAndSettle();
}

Future<void> _oeffneLoeschen(WidgetTester tester, int id) async {
  final element = tester.element(find.byType(NebenkostenBereich));
  unawaited(zeigeAbrechnungLoeschen(element, element as WidgetRef, id));
  await tester.pumpAndSettle();
}

Future<AppDatenbank> _starte(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db)? vorbereiten,
  DateTime? heute,
  Size? fenster,
  List<Override> ueberschreiben = const [],
}) async {
  final db = await starteApp(
    tester,
    vorbereiten: vorbereiten,
    uhr: () => heute ?? DateTime(2028, 1, 5, 8),
    ueberschreiben: ueberschreiben,
  );
  if (fenster != null) {
    tester.view.physicalSize = fenster;
    await tester.pumpAndSettle();
  }
  await _tippe(tester, find.text('Zähler & Nebenkosten'));
  await _tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));
  return db;
}

Future<T> _lies<T>(WidgetTester tester, Future<T> Function() lesen) async =>
    (await tester.runAsync(() async => (await lesen(),)))!.$1;

Future<List<NebenkosteneckdatenZeile>> _alle(WidgetTester tester, AppDatenbank db) =>
    _lies(tester, () => db.select(db.nebenkosteneckdaten).get());

Future<NebenkosteneckdatenZeile> _zeile(WidgetTester tester, AppDatenbank db, int id) =>
    _lies(
      tester,
      () => (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).getSingle(),
    );

Future<void> _setze(AppDatenbank db, int id, NebenkosteneckdatenCompanion daten) =>
    (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).write(daten);

List<String> _baender(WidgetTester tester) => [
      for (final b in tester.widgetList<Hinweisband>(find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Hinweisband),
      )))
        b.text,
    ];

/// Auch ein Tooltip, den Vorlesehilfen nicht bekommen; [find.byTooltip] kennt ihn nicht.
Finder _tooltip(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

/// Die weiße Fläche des obersten Dialogs.
Rect _flaeche(WidgetTester tester) => tester.getRect(find
    .descendant(of: find.byType(Dialog).last, matching: find.byType(Material))
    .first);

String? _meldung(WidgetTester tester) {
  final text = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text));
  return text.evaluate().isEmpty ? null : tester.widget<Text>(text.first).data;
}

/// Lässt [was] an [tabelle] scheitern, bis der Trigger wieder fort ist.
Future<void> _stoere(WidgetTester tester, AppDatenbank db, String was, String tabelle) =>
    tester.runAsync(() => db.customStatement(
          'CREATE TRIGGER stoerung BEFORE $was ON $tabelle '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
        ));

Future<void> _heile(WidgetTester tester, AppDatenbank db) =>
    tester.runAsync(() => db.customStatement('DROP TRIGGER stoerung'));

bool _gesperrt(WidgetTester tester, String knopf) => !tester
    .widget<ButtonStyleButton>(find.ancestor(
      of: find.descendant(of: find.byType(Dialog), matching: find.text(knopf)),
      matching: find.bySubtype<ButtonStyleButton>(),
    ).first)
    .enabled;

/// Alle Texte, die in Dialogen gerade zu sehen sind.
List<String> _texte(WidgetTester tester) => [
      for (final t in tester.widgetList<Text>(
        find.descendant(of: find.byType(Dialog), matching: find.byType(Text)),
      ))
        ?t.data,
    ];

/// Die Bezeichnungen aller Felder, auch die in zugeklappten Abschnitten.
Set<String> _felder(WidgetTester tester) => {
      for (final f in tester.widgetList<InputDecorator>(find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(InputDecorator, skipOffstage: false),
        skipOffstage: false,
      )))
        f.decoration.labelText ??
            ((f.decoration.label! as Row).children.first as Flexible).child.toString(),
    };

/// Eine Mietwohnung mit der Abrechnung 2026 unter der Nummer 1.
Future<void> _eineMiete(AppDatenbank db) async {
  final wohnung = (await db.select(db.objekte).get()).first.id;
  await trageAbrechnungEin(db, 1, wohnung: wohnung, jahr: 2026, art: 'betriebskosten');
}

/// Dazu Kostenarten, damit in der Abrechnung etwas steht.
Future<void> _mieteMitKosten(AppDatenbank db) async {
  await _eineMiete(db);
  final repo = NebenkostenRepository(db);
  for (final name in ['Grundsteuer', 'Wasser']) {
    await repo.speicherePosition(
      NebenkostenpositionenCompanion.insert(
        kostenart: name,
        schluessel: 'Direkt / Verbrauch',
        kostenHaus: const Value(100),
      ),
      eckdatenId: 1,
    );
  }
}

/// Ein Repository, das einzelne Schritte scheitern lässt oder anhält.
class _Gestoert extends NebenkostenRepository {
  _Gestoert(super.db, {this.suche, this.angaben, this.warten, this.anlegen});

  final Object? suche;
  final Object? angaben;
  final Object? anlegen;
  final Completer<void>? warten;

  @override
  Future<Belegfund?> sucheBelege(Tagesspanne zeitraum) async {
    await warten?.future;
    if (suche case final fehler?) throw fehler;
    return super.sucheBelege(zeitraum);
  }

  @override
  Future<int> legeAbrechnungAn({
    required int? wohnungId,
    required Abrechnungsart art,
    required Tagesspanne zeitraum,
    required Kostenartenwahl kostenarten,
    int? alteNummer,
    required DateTime am,
  }) async {
    if (anlegen case final fehler?) throw fehler;
    return super.legeAbrechnungAn(
      wohnungId: wohnungId,
      art: art,
      zeitraum: zeitraum,
      kostenarten: kostenarten,
      alteNummer: alteNummer,
      am: am,
    );
  }

  @override
  Future<Loeschangaben> loeschangaben(int id) async {
    if (angaben case final fehler?) throw fehler;
    return super.loeschangaben(id);
  }
}

class _OhneWohnungen extends WohnungenRepository {
  _OhneWohnungen(super.db);

  @override
  Stream<List<Wohnung>> beobachte() => Stream.error(StateError('kaputt'));
}

Override _mit(NebenkostenRepository Function(AppDatenbank db) repo) =>
    nebenkostenRepositoryProvider.overrideWith((ref) => repo(ref.watch(datenbankProvider)));

void main() {
  group('Neue Abrechnung', () {
    testWidgets('aus dem Leerzustand: Vorgaben, Anlegen, danach die Eckdaten', (tester) async {
      final db = await _starte(tester);
      await _tippe(tester, _neuImLeerzustand);
      expect(find.text('Für'), findsNothing);
      expect(_inhalt(tester, 'Zeitraum von'), '01.01.2027');
      expect(_inhalt(tester, 'Zeitraum bis'), '31.12.2027');
      expect(
        find.text('Zeitraum angenommen – trag die Tage aus der Abrechnung ein.'),
        findsOneWidget,
      );
      expect(find.text('von der letzten übernehmen'), findsNothing);
      expect(find.text('Berichtigt eine vorhandene Abrechnung'), findsNothing);

      await _tippe(tester, find.text('Anlegen').last);
      expect(_meldung(tester), 'Betriebs- und Heizkosten 2027 angelegt.');
      expect(find.text('Eckdaten ändern'), findsWidgets);
      // Gebraucht wird der Zugang; die Abschnitte darüber und darunter sind zu.
      final zugang = tester.widget<EditableText>(find.descendant(
        of: _feld('Abrechnung erhalten am'),
        matching: find.byType(EditableText),
      ));
      expect(zugang.focusNode.hasFocus, isTrue);
      expect(find.text('Zeitraum von').hitTestable(), findsNothing);
      expect(find.text('Meine Wohnfläche').hitTestable(), findsNothing);

      await _tippe(tester, find.text('Abbrechen'));
      final e = (await _alle(tester, db)).single;
      expect((e.von, e.bis, e.art), (_tag(2027, 1, 1), _tag(2027, 12, 31), 'beides'));
      expect(await _lies(tester, () => db.select(db.nebenkostenpositionen).get()), hasLength(16));
      await beendeApp(tester);
    });

    testWidgets('„keine“ öffnet das Ergebnis, ein Hausgeld den Beschluss', (tester) async {
      late Wohnungspaar w;
      final db = await _starte(
        tester,
        vorbereiten: (db) async => w = await legeZweiWohnungenAn(db),
      );
      await _oeffneNeue(tester, wohnungId: w.wohnung);
      await _tippe(tester, find.text('keine – nur das Ergebnis'));
      await _tippe(tester, find.text('Anlegen').last);
      expect(find.text('Noch nicht bekannt').hitTestable(), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(await _lies(tester, () => db.select(db.nebenkostenpositionen).get()), isEmpty);

      await _oeffneNeue(tester, wohnungId: w.ferienhaus);
      expect(find.text('Hausgeldabrechnung'), findsOneWidget);
      expect(_imDialog('Heizkosten'), findsNothing);
      await _tippe(tester, find.text('Anlegen').last);
      expect(
        tester
            .widget<EditableText>(find.descendant(
              of: _feld('Beschluss am'),
              matching: find.byType(EditableText),
            ))
            .focusNode
            .hasFocus,
        isTrue,
      );
      await beendeApp(tester);
    });

    testWidgets('schlägt die Zeit nach der letzten vor und nennt ihre Kostenarten',
        (tester) async {
      await _starte(tester, vorbereiten: _mieteMitKosten);
      await _oeffneNeue(tester);
      expect(_inhalt(tester, 'Zeitraum von'), '01.01.2027');
      expect(
        find.text('Vorgeschlagen ist die Zeit nach der letzten Abrechnung.'),
        findsOneWidget,
      );
      expect(find.text('2 Kostenarten aus 2026, ohne Beträge'), findsOneWidget);
      // Zu den Heizkosten gibt es keine letzte.
      await _tippe(tester, find.text('Heizkosten'));
      expect(find.text('von der letzten übernehmen'), findsNothing);
      await _tippe(tester, find.text('Betriebskosten').last);
      expect(find.text('von der letzten übernehmen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der Wechsel der Wohnung ändert den Vorschlag nur ohne eigene Eingabe',
        (tester) async {
      late Wohnungspaar w;
      await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.wohnung, jahr: 2024);
      });
      Future<void> wechsle(String von, String nach) async {
        await _tippe(tester, find.text(von).last);
        await _tippe(tester, find.text(nach).last);
      }

      await _oeffneNeue(tester, wohnungId: w.wohnung);
      expect(_inhalt(tester, 'Zeitraum von'), '01.01.2025');
      await wechsle('Wohnung', 'Ferienhaus');
      expect(_inhalt(tester, 'Zeitraum von'), '01.01.2027');
      expect(_inhalt(tester, 'Zeitraum bis'), '31.12.2027');
      await wechsle('Ferienhaus', 'Wohnung');
      expect(_inhalt(tester, 'Zeitraum von'), '01.01.2025');
      expect(_inhalt(tester, 'Zeitraum bis'), '31.12.2025');
      await wechsle('Wohnung', 'Ferienhaus');
      await _schreibeIn(tester, 'Zeitraum von', '01.03.2027');
      await wechsle('Ferienhaus', 'Wohnung');
      expect(_inhalt(tester, 'Zeitraum von'), '01.03.2027');
      expect(_inhalt(tester, 'Zeitraum bis'), '31.12.2027');
      await beendeApp(tester);
    });

    testWidgets('Prüfungen und leise Hinweise zum Zeitraum', (tester) async {
      final db = await _starte(tester, vorbereiten: _eineMiete);
      await _oeffneNeue(tester);
      for (final (von, bis, meldung) in [
        ('', '31.12.2027', 'Bitte ein Datum angeben'),
        ('32.01.2027', '31.12.2027', 'Datum als TT.MM.JJJJ'),
        ('01.01.2027', '31.12.2026', 'Liegt vor dem Beginn'),
        ('01.01.1949', '31.12.2027', 'Bitte das Jahr prüfen'),
        ('01.01.2027', '06.01.2030', 'Bitte das Jahr prüfen'),
      ]) {
        await _schreibeIn(tester, 'Zeitraum von', von);
        await _schreibeIn(tester, 'Zeitraum bis', bis);
        await _tippe(tester, find.text('Anlegen').last);
        expect(find.text(meldung), findsOneWidget, reason: '$von – $bis');
      }
      expect(await _alle(tester, db), hasLength(1));

      await _schreibeIn(tester, 'Zeitraum von', '01.07.2026');
      await _schreibeIn(tester, 'Zeitraum bis', '31.12.2027');
      expect(find.text(textZeitraumZuLang), findsOneWidget);
      expect(find.text('Überschneidet sich mit 01.01.2026 – 31.12.2026.'), findsOneWidget);
      // Ein einziger Tag ist erlaubt.
      await _schreibeIn(tester, 'Zeitraum von', '31.12.2027');
      await _tippe(tester, find.text('Anlegen').last);
      expect((await _alle(tester, db)).last.von, _tag(2027, 12, 31));
      await beendeApp(tester);
    });

    testWidgets('gibt es den Zeitraum schon, geht es nur über das Band weiter', (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      Future<void> bisZumBand() async {
        await _oeffneNeue(tester, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
        await _tippe(tester, find.text('Anlegen').last);
      }

      await bisZumBand();
      expect(
        find.text(
          'Für diesen Zeitraum gibt es schon eine Abrechnung: Betriebskosten 2026.',
        ),
        findsOneWidget,
      );
      expect(_gesperrt(tester, 'Anlegen'), isTrue);
      await _schreibeIn(tester, 'Zeitraum bis', '30.12.2026');
      expect(find.text('Trotzdem anlegen'), findsNothing);
      expect(_gesperrt(tester, 'Anlegen'), isFalse);
      await _tippe(tester, find.text('Abbrechen'));
      expect(await _alle(tester, db), hasLength(1));

      await bisZumBand();
      await _tippe(tester, find.text('Trotzdem anlegen'));
      expect(_meldung(tester), 'Betriebskosten 2026 angelegt.');
      await _tippe(tester, find.text('Abbrechen'));
      expect((await _alle(tester, db)).map((e) => e.berichtigtId), [null, null]);
      await beendeApp(tester);
    });

    testWidgets('das Band legt auf Wunsch eine Berichtigung an', (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      await _oeffneNeue(tester, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
      await _tippe(tester, find.text('Anlegen').last);
      await _tippe(tester, find.text('Als Berichtigung anlegen'));
      expect(_meldung(tester), 'Betriebskosten 2026 (berichtigt) angelegt.');
      expect(find.text('Eckdaten ändern'), findsWidgets);
      expect((await _alle(tester, db)).last.berichtigtId, 1);
      await beendeApp(tester);
    });

    testWidgets('zwei schnelle Klicks auf das Band legen eine Abrechnung an', (tester) async {
      for (final (erst, dann) in [
        ('Trotzdem anlegen', 'Als Berichtigung anlegen'),
        ('Als Berichtigung anlegen', 'Trotzdem anlegen'),
        ('Als Berichtigung anlegen', 'Als Berichtigung anlegen'),
      ]) {
        final db = await _starte(tester, vorbereiten: _mieteMitKosten);
        await _oeffneNeue(tester, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
        await _tippe(tester, find.text('Anlegen').last);
        await tester.ensureVisible(find.text(dann));
        await tester.pumpAndSettle();
        await tester.tap(find.text(erst));
        await tester.tap(find.text(dann));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final alle = await _alle(tester, db);
        expect(alle, hasLength(2), reason: '$erst, $dann');
        expect(alle.last.berichtigtId, erst == 'Trotzdem anlegen' ? isNull : 1);
        await beendeApp(tester);
      }
    });

    testWidgets('gekürzte Namen in den Auswahlfeldern stehen im Tooltip', (tester) async {
      const name = '$_langerName, dazu Keller, Dachboden und zwei Garagen im Hinterhof';
      late Wohnungspaar w;
      await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db, name: name);
        await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld');
      });
      await _oeffneNeue(tester, wohnungId: w.ferienhaus);
      expect(_tooltip(name), findsOneWidget);
      expect(_tooltip('Wohnung'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Auswahlpunkte stehen im Raster', (tester) async {
      await _starte(tester, vorbereiten: _eineMiete);
      await _oeffneNeue(tester);
      double mitte(String text) => tester.getCenter(find.text(text).last).dy;
      expect(mitte('Betriebskosten') - mitte('Betriebs- und Heizkosten zusammen'), 32);
      expect(mitte('Heizkosten') - mitte('Betriebskosten'), 32);
      expect(mitte('keine – nur das Ergebnis') - mitte('übliche'), 48);
      await beendeApp(tester);
    });

    testWidgets('Betriebs- neben Heizkosten fragt nicht; „zusammen“ nennt beide', (tester) async {
      final db = await _starte(tester, vorbereiten: _eineMiete);
      Future<void> oeffne(Abrechnungsart art) async {
        await _oeffneNeue(tester, art: art, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
        await _tippe(tester, find.text('Anlegen').last);
      }

      await oeffne(Abrechnungsart.heizkosten);
      expect(_meldung(tester), 'Heizkosten 2026 angelegt.');
      await _tippe(tester, find.text('Abbrechen'));
      await oeffne(Abrechnungsart.beides);
      expect(
        find.textContaining('Für diesen Zeitraum gibt es schon Abrechnungen: '),
        findsOneWidget,
      );
      expect(find.textContaining('Betriebskosten 2026'), findsWidgets);
      expect(find.text('Als Berichtigung anlegen'), findsNothing);
      await _tippe(tester, find.text('Trotzdem anlegen'));
      expect((await _alle(tester, db)).map((e) => e.art),
          ['betriebskosten', 'heizkosten', 'beides']);
      await beendeApp(tester);
    });

    testWidgets('das Kästchen „Berichtigt“ ersetzt Art, Zeitraum und Kostenarten',
        (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      await _oeffneNeue(tester);
      await _tippe(tester, find.text('Berichtigt eine vorhandene Abrechnung'));
      expect(find.text('Zeitraum von'), findsNothing);
      expect(find.text('Kostenarten'), findsNothing);
      expect(find.text('Betriebskosten 2026 · 01.01.2026 – 31.12.2026'), findsOneWidget);
      await _tippe(tester, find.text('Berichtigung anlegen'));
      expect(_meldung(tester), 'Betriebskosten 2026 (berichtigt) angelegt.');
      final neu = (await _alle(tester, db)).last;
      expect((neu.berichtigtId, neu.von), (1, _tag(2026, 1, 1)));
      await beendeApp(tester);
    });

    testWidgets('eine inzwischen berichtigte meldet es und lässt den Dialog offen',
        (tester) async {
      await _starte(
        tester,
        vorbereiten: _eineMiete,
        ueberschreiben: [_mit(_SchonBerichtigend.new)],
      );
      await _oeffneNeue(tester, berichtigt: 1);
      await _tippe(tester, find.text('Berichtigung anlegen'));
      expect(_baender(tester), ['Zu dieser Abrechnung gibt es schon eine Berichtigung.']);
      await beendeApp(tester);
    });

    testWidgets('ein Doppelklick legt eine an und öffnet einen Dialog', (tester) async {
      final warten = Completer<void>();
      final db = await _starte(
        tester,
        ueberschreiben: [_mit((db) => _Gestoert(db, warten: warten))],
      );
      final element = tester.element(find.byType(NebenkostenBereich));
      unawaited(zeigeNeueAbrechnung(element, element as WidgetRef));
      unawaited(zeigeNeueAbrechnung(element, element as WidgetRef));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      final druck = tester.widget<FilledButton>(find.ancestor(
        of: find.text('Anlegen'),
        matching: find.bySubtype<FilledButton>(),
      ));
      druck.onPressed!();
      druck.onPressed!();
      await tester.pump();
      warten.complete();
      await tester.pumpAndSettle();
      expect(await _alle(tester, db), hasLength(1));
      await beendeApp(tester);
    });

    testWidgets('scheitert das Schreiben, bleiben Dialog und Eingaben stehen', (tester) async {
      final db = await _starte(tester);
      await _tippe(tester, _neuImLeerzustand);
      await _schreibeIn(tester, 'Zeitraum von', '01.02.2027');
      await _stoere(tester, db, 'INSERT', 'nebenkosteneckdaten');
      await _tippe(tester, find.text('Anlegen').last);
      expect(
        _baender(tester).single,
        allOf(startsWith('Das ließ sich nicht speichern. ('), contains('gestört')),
      );
      expect(_inhalt(tester, 'Zeitraum von'), '01.02.2027');
      await _heile(tester, db);
      await _tippe(tester, find.text('Anlegen').last);
      expect((await _alle(tester, db)).single.von, _tag(2027, 2, 1));
      await beendeApp(tester);
    });

    testWidgets('eine vergebene Nummer und eine fehlende Wohnung stehen im Band', (tester) async {
      for (final (fehler, text) in [
        (
          const NummerVergeben(),
          'Die Steuerbelege gehören inzwischen zu einer anderen Abrechnung.',
        ),
        (
          const WohnungFehlt(),
          'Das ließ sich nicht speichern. (Diese Wohnung gibt es nicht mehr.)',
        ),
      ]) {
        await _starte(
          tester,
          ueberschreiben: [_mit((db) => _Gestoert(db, anlegen: fehler))],
        );
        await _tippe(tester, _neuImLeerzustand);
        await _tippe(tester, find.text('Anlegen').last);
        expect(_baender(tester), [text]);
        await beendeApp(tester);
      }
    });

    testWidgets('sind die Wohnungen nicht lesbar, geht der Dialog nicht auf', (tester) async {
      await _starte(tester, ueberschreiben: [
        wohnungenRepositoryProvider
            .overrideWith((ref) => _OhneWohnungen(ref.watch(datenbankProvider))),
      ]);
      // Die Knöpfe sind dann gesperrt; beide Wege sagen es trotzdem auch selbst.
      await _oeffneNeue(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(_meldung(tester), wohnungenUnlesbarText);
      ScaffoldMessenger.of(tester.element(find.byType(NebenkostenBereich))).clearSnackBars();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      unawaited(ersteAbrechnungAnlegen(tester.element(find.byType(NebenkostenBereich))));
      await tester.pumpAndSettle();
      expect(_meldung(tester), wohnungenUnlesbarText);
      await beendeApp(tester);
    });
  });

  group('Steuerbelege gefunden', () {
    /// Belege einer gelöschten Abrechnung für 2026.
    Future<void> belege(AppDatenbank db, {required int anzahl}) async {
      final repo = NebenkostenRepository(db);
      await _mieteMitKosten(db);
      await repo.halteParagraf35aFest(
        eckdatenId: 1,
        steuerjahr: 2027,
        am: _tag(2027, 6, 1),
        betraege: [
          (art: Paragraf35a.haushaltsnah, betrag: 100),
          if (anzahl > 1) (art: Paragraf35a.handwerker, betrag: 43.2),
        ],
      );
      await repo.loescheAbrechnung(1);
    }

    for (final dazu in [true, false]) {
      testWidgets(dazu ? '„Ja, dazu“ übernimmt sie' : '„Nein“ lässt sie, wie sie sind',
          (tester) async {
        final db = await _starte(tester, vorbereiten: (db) => belege(db, anzahl: 2));
        await _oeffneNeue(tester, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
        await _tippe(tester, find.text('Anlegen').last);
        expect(find.text('Steuerbelege gefunden'), findsOneWidget);
        expect(
          find.text('Zu diesem Zeitraum gibt es schon 2 Steuerbelege (143,20\u00A0€). '
              'Gehören sie zu dieser Abrechnung?'),
          findsOneWidget,
        );
        // Zurück legt nichts an und lässt die Eingaben stehen.
        await _tippe(tester, find.text('Zurück'));
        expect(await _alle(tester, db), isEmpty);
        expect(_inhalt(tester, 'Zeitraum bis'), '31.12.2026');
        await _tippe(tester, find.text('Anlegen').last);
        if (!dazu) await _tippe(tester, find.text('Nein'));
        await _tippe(tester, find.text('Weiter'));
        final e = (await _alle(tester, db)).single;
        expect(e.paragraf35aFestgehaltenAm != null, dazu);
        await beendeApp(tester);
      });
    }

    testWidgets('einer steht in der Einzahl', (tester) async {
      await _starte(tester, vorbereiten: (db) => belege(db, anzahl: 1));
      await _oeffneNeue(tester, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
      await _tippe(tester, find.text('Anlegen').last);
      expect(
        find.text('Zu diesem Zeitraum gibt es schon 1 Steuerbeleg (100,00\u00A0€). '
            'Gehört er zu dieser Abrechnung?'),
        findsOneWidget,
      );
      expect(find.text('Die Einwendungsfrist hattest du schon abgehakt.'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine schon abgehakte Frist steht dabei', (tester) async {
      await _starte(tester, ueberschreiben: [_mit(_MitHaken.new)]);
      await _oeffneNeue(tester);
      await _tippe(tester, find.text('Anlegen').last);
      expect(find.text('Die Einwendungsfrist hattest du schon abgehakt.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('scheitert die Suche, ist nichts angelegt', (tester) async {
      final db = await _starte(
        tester,
        ueberschreiben: [_mit((db) => _Gestoert(db, suche: StateError('kaputt')))],
      );
      await _oeffneNeue(tester);
      await _tippe(tester, find.text('Anlegen').last);
      expect(
        _baender(tester).single,
        allOf(
          startsWith('Die Steuerbelege ließen sich nicht lesen. Angelegt wurde nichts. ('),
          contains('kaputt'),
        ),
      );
      expect(await _alle(tester, db), isEmpty);
      await beendeApp(tester);
    });
  });

  group('Eckdaten', () {
    const immer = {
      'Zeitraum von', 'Zeitraum bis', 'Abrechnung erhalten am', 'Nutzung', 'Meine Wohnfläche',
      'Gesamtwohnfläche Haus', 'Personen im Haushalt', 'Personen im Haus',
      'Wohneinheiten im Haus', 'Vergleichswert pro m²', 'Genutzt von', 'Genutzt bis',
      'Dienstleistungen', 'Handwerkerleistungen',
    };

    testWidgets('jede Nutzung zeigt genau ihre Felder', (tester) async {
      late Wohnungspaar w;
      await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.wohnung, jahr: 2026);
        await trageAbrechnungEin(
          db, 2,
          wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', laut: -210, quote: 0.5,
        );
        await trageAbrechnungEin(db, 3, wohnung: w.wohnung, jahr: 2025, art: 'hauskosten');
        await _setze(db, 3, const NebenkosteneckdatenCompanion(wohnform: Value('Eigenheim')));
      });
      await _oeffneEckdaten(tester, 1);
      expect(find.text('Betriebs- und Heizkosten 2026 · Wohnung'), findsWidgets);
      Set<String> namen() => {
            for (final f in _felder(tester))
              // Eine Bezeichnung mit Infozeichen ist ein Text in einer Zeile.
              RegExp('^Text\\("([^"]*)"').firstMatch(f)?.group(1) ?? f,
          };
      expect(namen(), {
        ...immer, 'Datum der Abrechnung', 'Zahlungsziel laut Schreiben', 'Art',
        'Vorauszahlung pro Monat', 'Laut Abrechnung angerechnet',
      });
      await _tippe(tester, find.text('Abbrechen'));

      await _oeffneEckdaten(tester, 2);
      expect(namen(), {
        ...immer, 'Datum der Abrechnung', 'Zahlungsziel laut Schreiben', 'Beschluss am',
        'Fällig laut Beschluss', 'Bezahlt am', 'Eigene Anteile', 'Anteile gesamt',
        'Beschlossene Vorschüsse', 'davon für die Rücklage', 'Davon gezahlt', 'Betrag',
        'Unser Teil', 'von insgesamt',
      });
      expect(find.text('Nachschuss'), findsOneWidget);
      expect(find.text('Überdeckung'), findsOneWidget);
      await _tippe(tester, find.text('Überdeckung'));
      expect(namen(), contains('Gutgeschrieben am'));
      await _tippe(tester, find.text('Abbrechen'));

      await _oeffneEckdaten(tester, 3);
      expect(namen(), immer);
      expect(find.text('Gehört uns nur zum Teil …'), findsOneWidget);
      await _tippe(tester, find.text('Gehört uns nur zum Teil …'));
      expect(namen(), {...immer, 'Unser Teil', 'von insgesamt'});
      await beendeApp(tester);
    });

    testWidgets('jede Prüfung hat ihren Text', (tester) async {
      late Wohnungspaar w;
      final db = await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(
          db, 1,
          wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', quote: 0.5, laut: -210,
        );
      });
      final vorher = await _zeile(tester, db, 1);
      await _oeffneEckdaten(tester, 1);
      await _tippe(tester, find.text('Ein- oder Auszug in diesem Zeitraum'));
      Future<void> pruefe(Map<String, String> eingaben, String meldung) async {
        final alt = {for (final f in eingaben.keys) f: _inhalt(tester, f)};
        for (final MapEntry(key: feld, value: text) in eingaben.entries) {
          await _schreibeIn(tester, feld, text);
        }
        await _speichere(tester);
        expect(find.text(meldung), findsWidgets, reason: '$eingaben');
        for (final MapEntry(key: feld, value: text) in alt.entries) {
          await _schreibeIn(tester, feld, text);
        }
      }

      const zukunft = 'Das Datum liegt in der Zukunft';
      for (final feld in [
        'Datum der Abrechnung', 'Abrechnung erhalten am', 'Beschluss am', 'Bezahlt am',
      ]) {
        await pruefe({feld: '06.01.2028'}, zukunft);
      }
      await pruefe({'Zahlungsziel laut Schreiben': '01.01.1949'}, 'Bitte das Jahr prüfen');
      await pruefe({'Fällig laut Beschluss': '06.01.2030'}, 'Bitte das Jahr prüfen');
      await pruefe({'Zeitraum bis': '31.12.2025'}, 'Liegt vor dem Beginn');
      await pruefe({'Zeitraum bis': ''}, 'Bitte ein Datum angeben');
      await pruefe(
        {'Meine Wohnfläche': '100', 'Gesamtwohnfläche Haus': '80'},
        'Größer als das ganze Haus',
      );
      await pruefe({'Personen im Haushalt': '3'}, 'Mehr als im ganzen Haus');
      for (final text in ['0', '0x10', '+3', '-3', '2,5']) {
        await pruefe({'Wohneinheiten im Haus': text}, 'Ganze Zahl ab 1');
      }
      await pruefe({'Vergleichswert pro m²': '-1'}, 'Der Wert darf nicht negativ sein');
      await pruefe({'Eigene Anteile': '87'}, 'Trag beide Werte ein oder lass beide leer');
      await pruefe(
        {'Eigene Anteile': '0', 'Anteile gesamt': '1000'},
        'Der Wert muss größer als 0 sein',
      );
      await pruefe(
        {'Eigene Anteile': '1001', 'Anteile gesamt': '1000'},
        'Höchstens der Gesamtwert',
      );
      await pruefe({'Eigene Anteile': 'x'}, 'Bitte eine Zahl angeben');
      await pruefe({'davon für die Rücklage': '600'}, 'Bitte erst die Vorschüsse eintragen');
      await pruefe(
        {'Beschlossene Vorschüsse': '500', 'davon für die Rücklage': '600'},
        'Höchstens so viel wie die Vorschüsse',
      );
      await pruefe({'Betrag': ''}, 'Bitte einen Betrag über 0 angeben');
      await pruefe({'Betrag': '0'}, 'Bitte einen Betrag über 0 angeben');
      await pruefe({'Unser Teil': ''}, 'Bitte eine Zahl angeben');
      await pruefe({'Unser Teil': '0'}, 'Der Wert muss größer als 0 sein');
      await pruefe({'Unser Teil': '3'}, 'Höchstens so viel wie das Ganze');
      await pruefe({'Genutzt von': '31.12.2025'}, 'Liegt außerhalb des Zeitraums');
      await pruefe(
        {'Genutzt von': '01.06.2026', 'Genutzt bis': '31.05.2026'},
        'Liegt vor dem Beginn',
      );
      expect(await _zeile(tester, db, 1), vorher);
      await beendeApp(tester);
    });

    testWidgets('unverändert gespeichert bleibt die Zeile gleich, auch mit jedem Abschnitt offen',
        (tester) async {
      late Wohnungspaar w;
      final db = await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db);
        await (db.update(db.objekte)..where((o) => o.id.equals(w.ferienhaus)))
            .write(ObjekteCompanion(eingezogenAm: Value(_tag(2026, 3, 1))));
        await trageAbrechnungEin(
          db, 1,
          wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', quote: 1 / 3, laut: -210.01,
        );
        await _setze(db, 1, const NebenkosteneckdatenCompanion(
          wohnflaeche: Value(78.123456789),
          wohnflaecheHaus: Value(640),
          vorauszahlungMonat: Value(83.33333333333333),
          vergleichswert: Value(2.123456),
        ));
      });
      final vorher = await _zeile(tester, db, 1);
      await _oeffneEckdaten(tester, 1);
      final titel = [
        'Zeitraum und Daten', 'Nutzung und Größe', 'Vorschüsse', 'Ergebnis laut Abrechnung',
        'Unser Anteil', 'Ein- oder Auszug in diesem Zeitraum',
      ];
      for (final t in [...titel, ...titel]) {
        await _tippe(tester, find.text(t));
      }
      await _speichere(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(await _zeile(tester, db, 1), vorher);
      expect((await _zeile(tester, db, 1)).quote, 1 / 3);
      await beendeApp(tester);
    });

    testWidgets('das Ergebnis: Betrag mit Vorzeichen, 0 für ausgeglichen, leer für unbekannt',
        (tester) async {
      final db = await _starte(tester, vorbereiten: _eineMiete);
      Future<double?> speichere(String chip, [String? betrag]) async {
        await _oeffneEckdaten(tester, 1);
        await _tippe(tester, find.text(chip));
        if (betrag != null) await _schreibeIn(tester, 'Betrag', betrag);
        await _speichere(tester);
        return (await _zeile(tester, db, 1)).ergebnisLautAbrechnung;
      }

      expect(await speichere('Nachzahlung', '317,61'), -317.61);
      // Der Betrag bleibt beim Wechsel stehen.
      expect(await speichere('Guthaben'), 317.61);
      expect(await speichere('Ausgeglichen'), 0);
      expect(await speichere('Noch nicht bekannt'), isNull);
      await beendeApp(tester);
    });

    testWidgets('angerechnet: leer heißt wie vereinbart, 0 heißt nichts', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await _eineMiete(db);
        await _setze(db, 1, const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(160)));
      });
      await _oeffneEckdaten(tester, 1);
      expect(find.text('= 12 Monate × 160,00\u00A0€ = 1.920,00\u00A0€'), findsOneWidget);
      expect(find.text('1.920,00'), findsOneWidget);
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '0');
      await _speichere(tester);
      expect((await _zeile(tester, db, 1)).vorauszahlungAngerechnet, 0);

      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Laut Abrechnung angerechnet', '');
      await _tippe(tester, find.text('als Summe'));
      await _speichere(tester);
      expect(find.text('Bitte einen Betrag angeben'), findsOneWidget);
      await _schreibeIn(tester, 'Vereinbart für den Zeitraum', '1.900,555');
      await _speichere(tester);
      var e = await _zeile(tester, db, 1);
      expect((e.vorauszahlungAngerechnet, e.vorauszahlungMonat), (null, 160));
      expect(e.vorauszahlungSumme, closeTo(1900.56, 0.006));

      await _oeffneEckdaten(tester, 1);
      await _tippe(tester, find.text('pro Monat').first);
      await _speichere(tester);
      e = await _zeile(tester, db, 1);
      expect((e.vorauszahlungSumme, e.vorauszahlungMonat), (null, 160));
      await beendeApp(tester);
    });

    testWidgets('Hausgeld mit einem Monatsbetrag: leer zählt er weiter, sonst die Summe',
        (tester) async {
      late Wohnungspaar w;
      final db = await _starte(tester, vorbereiten: (db) async {
        w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld');
        await _setze(db, 1, const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(160)));
      });
      final vorher = await _zeile(tester, db, 1);
      await _oeffneEckdaten(tester, 1);
      expect(
        find.textContaining('Leer: gerechnet mit 12 Monate × 160,00\u00A0€.'),
        findsOneWidget,
      );
      expect(find.text('1.920,00'), findsWidgets);
      await _speichere(tester);
      expect(await _zeile(tester, db, 1), vorher);

      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Beschlossene Vorschüsse', '3.600');
      await _schreibeIn(tester, 'davon für die Rücklage', '600');
      await _speichere(tester);
      final e = await _zeile(tester, db, 1);
      expect(
        (e.vorauszahlungSumme, e.vorauszahlungMonat, e.vorauszahlungRuecklage),
        (3600, 0, 600),
      );
      await beendeApp(tester);
    });

    group('Monate der Vorauszahlung wie in der Abrechnung', () {
      /// 160 € im Monat für die Abrechnung 1.
      Future<AppDatenbank> starte(
        WidgetTester tester, {
        required DateTime von,
        required DateTime bis,
        bool hausgeld = false,
      }) =>
          _starte(tester, vorbereiten: (db) async {
            await _eineMiete(db);
            if (hausgeld) {
              const nutzung = Value('Eigentumswohnung');
              await db.update(db.objekte).write(const ObjekteCompanion(wohnform: nutzung));
              await _setze(
                db, 1,
                const NebenkosteneckdatenCompanion(wohnform: nutzung, art: Value('hausgeld')),
              );
            }
            await _setze(
              db, 1,
              NebenkosteneckdatenCompanion(
                von: Value(von),
                bis: Value(bis),
                vorauszahlungMonat: const Value(160),
              ),
            );
          });

      String? platzhalter(WidgetTester tester, String feld) => tester
          .widget<InputDecorator>(find.descendant(
            of: _feld(feld),
            matching: find.byType(InputDecorator),
          ))
          .decoration
          .hintText;

      /// Die Rechenzeile unter dem Monatsbetrag; `null`, wenn keine dasteht.
      String? rechenzeile(WidgetTester tester) =>
          _texte(tester).where((t) => t.startsWith('= ')).singleOrNull;

      for (final (name, von, bis, monate, betrag) in [
        ('mitten im Monat begonnen', _tag(2026, 3, 15), _tag(2026, 12, 31), '9', '1.440,00'),
        ('volles Jahr ab Februarmitte', _tag(2027, 2, 15), _tag(2028, 2, 14), '12', '1.920,00'),
      ]) {
        final rechnung = '$monate Monate × 160,00\u00A0€';
        final summe = '$betrag\u00A0€';

        testWidgets('Miete, $name', (tester) async {
          await starte(tester, von: von, bis: bis);
          await _oeffneEckdaten(tester, 1);
          expect(rechenzeile(tester), '= $rechnung = $summe');
          expect(platzhalter(tester, 'Laut Abrechnung angerechnet'), betrag);
          await _tippe(tester, _imDialog('Vorauszahlungen'));
          expect(_imDialog(summe), findsOneWidget);
          await _speichere(tester);
          expect(find.byType(Dialog), findsNothing);
          expect(kennzahlen(tester), contains(('Vorauszahlungen', summe, rechnung)));
          await beendeApp(tester);
        });

        testWidgets('Hausgeld, $name', (tester) async {
          await starte(tester, von: von, bis: bis, hausgeld: true);
          await _oeffneEckdaten(tester, 1);
          expect(find.textContaining('Leer: gerechnet mit $rechnung.'), findsOneWidget);
          expect(platzhalter(tester, 'Beschlossene Vorschüsse'), betrag);
          expect(platzhalter(tester, 'Davon gezahlt'), betrag);
          await _tippe(tester, _imDialog('Vorschüsse'));
          expect(_imDialog(summe), findsOneWidget);
          await _speichere(tester);
          expect(find.byType(Dialog), findsNothing);
          expect(
            kennzahlen(tester),
            contains(('Vorschüsse', summe, 'beschlossene Vorschüsse')),
          );
          expect(
            kartenzeilen(tester, 'Ergebnis'),
            contains(('Beschlossene Vorschüsse', summe)),
          );
          await beendeApp(tester);
        });
      }

      for (final nachMonaten in [false, true]) {
        testWidgets(
            'Ein- und Auszug, Kosten nach ${nachMonaten ? 'Monaten' : 'Tagen'} geteilt: '
            'Dialog und Abrechnung entscheiden gleich', (tester) async {
          final db = await starte(tester, von: _tag(2026, 3, 15), bis: _tag(2026, 12, 31));
          for (final (genutztVon, genutztBis, schonGespeichert, monate, betrag)
              in <(DateTime?, DateTime?, bool, String, String)>[
            (null, null, false, '9', '1.440,00'),
            (_tag(2026, 4, 15), _tag(2026, 9, 25), false, '5,37', '858,67'),
            (_tag(2026, 6, 1), null, false, '7', '1.120,00'),
            (null, _tag(2026, 9, 30), false, '6,55', '1.047,74'),
            // Der ganze Zeitraum teilt nichts auf.
            (_tag(2026, 3, 15), _tag(2026, 12, 31), false, '9', '1.440,00'),
            // Außerhalb des Zeitraums nimmt der Dialog keinen neuen Tag an, einen schon
            // gespeicherten lässt er stehen.
            (_tag(2026, 1, 1), null, true, '9', '1.440,00'),
            (_tag(2026, 1, 1), _tag(2026, 9, 30), true, '6,55', '1.047,74'),
            (_tag(2027, 1, 1), null, true, '9', '1.440,00'),
            (null, _tag(2026, 2, 28), true, '9', '1.440,00'),
            (_tag(2026, 9, 1), _tag(2026, 5, 1), true, '9', '1.440,00'),
          ]) {
            final fall = '$genutztVon – $genutztBis';
            await tester.runAsync(() => _setze(
                  db, 1,
                  NebenkosteneckdatenCompanion(
                    nutzungVon: Value(schonGespeichert ? genutztVon : null),
                    nutzungBis: Value(schonGespeichert ? genutztBis : null),
                    zeitanteilArt: Value(nachMonaten ? 'monate' : null),
                  ),
                ));
            await tester.pumpAndSettle();
            await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.aufteilung);
            if (!schonGespeichert) {
              if (genutztVon != null) {
                await _schreibeIn(tester, 'Genutzt von', datumText(genutztVon));
              }
              if (genutztBis != null) {
                await _schreibeIn(tester, 'Genutzt bis', datumText(genutztBis));
              }
            }
            final rechnung = '$monate Monate × 160,00\u00A0€';
            expect(rechenzeile(tester), '= $rechnung = $betrag\u00A0€', reason: fall);
            await _speichere(tester);
            expect(find.byType(Dialog), findsNothing, reason: fall);
            expect(
              kennzahlen(tester),
              contains(('Vorauszahlungen', '$betrag\u00A0€', rechnung)),
              reason: fall,
            );
          }
          await beendeApp(tester);
        });
      }

      testWidgets('die Rechenzeile folgt den Tagen, die gerade in den Feldern stehen',
          (tester) async {
        final db = await starte(tester, von: _tag(2026, 1, 1), bis: _tag(2026, 12, 31));
        String zeile(String monate, String betrag) =>
            '= $monate × 160,00\u00A0€ = $betrag\u00A0€';
        await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.aufteilung);
        expect(rechenzeile(tester), zeile('12 Monate', '1.920,00'));
        await _schreibeIn(tester, 'Zeitraum von', '15.03.2026');
        expect(rechenzeile(tester), zeile('9 Monate', '1.440,00'));
        await _schreibeIn(tester, 'Zeitraum bis', '14.04.2026');
        expect(rechenzeile(tester), zeile('1 Monat', '160,00'));
        // Kein voller Monat: nichts zu rechnen, auch in der Abrechnung nicht.
        await _schreibeIn(tester, 'Zeitraum bis', '13.04.2026');
        expect(rechenzeile(tester), isNull);
        expect(platzhalter(tester, 'Laut Abrechnung angerechnet'), isNull);
        await _schreibeIn(tester, 'Zeitraum bis', '31.12.2026');
        await _schreibeIn(tester, 'Genutzt von', '15.04.2026');
        expect(rechenzeile(tester), zeile('8,53 Monate', '1.365,33'));
        expect(platzhalter(tester, 'Laut Abrechnung angerechnet'), '1.365,33');
        await _tippe(tester, find.text('Tage entfernen'));
        expect(rechenzeile(tester), zeile('9 Monate', '1.440,00'));
        await _schreibeIn(tester, 'Zeitraum bis', '13.04.2026');
        await _speichere(tester);
        expect(
          kennzahlen(tester),
          contains(('Vorauszahlungen', '–', '0 Monate × 160,00\u00A0€')),
        );
        expect((await _zeile(tester, db, 1)).vorauszahlungMonat, 160);
        await beendeApp(tester);
      });
    });

    testWidgets('Vorschüsse bleiben beim Wechsel der Nutzung sichtbar', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld');
      });
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Beschlossene Vorschüsse', '3.600');
      await _tippe(tester, find.text('Eigentumswohnung').last);
      await _tippe(tester, find.text('Gemietet').last);
      expect(_inhalt(tester, 'Vereinbart für den Zeitraum'), '3.600');
      await _speichere(tester);
      final e = await _zeile(tester, db, 1);
      expect((e.vorauszahlungSumme, e.vorauszahlungMonat), (3600, 0));
      await beendeApp(tester);
    });

    testWidgets('ein getippter Monatsbetrag zählt auch nach dem Wechsel zum Hausgeld',
        (tester) async {
      for (final (text, erwartet) in [('200', 200.0), ('abc', 160.0), ('', 0.0)]) {
        final db = await _starte(tester, vorbereiten: (db) async {
          await _eineMiete(db);
          await _setze(
            db, 1,
            const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(160)),
          );
        });
        await _oeffneEckdaten(tester, 1);
        await _schreibeIn(tester, 'Vorauszahlung pro Monat', text);
        await _tippe(tester, find.text('Gemietet').last);
        await _tippe(tester, find.text('Eigentumswohnung').last);
        expect(
          find.textContaining('Leer: gerechnet mit 12 Monate × ${zahlText(erwartet)}\u00A0€.'),
          erwartet == 0 ? findsNothing : findsOneWidget,
        );
        await _speichere(tester);
        expect((await _zeile(tester, db, 1)).vorauszahlungMonat, erwartet, reason: text);
        await beendeApp(tester);
      }
    });

    testWidgets('die Tabulatortaste geht von links nach rechts, das Infozeichen nach dem Feld',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld');
      });
      await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.vorauszahlungen);
      await tester.tap(_feld('Beschlossene Vorschüsse'));
      await tester.pumpAndSettle();
      bool in_(Finder ziel) {
        final fokus = FocusManager.instance.primaryFocus!.context!;
        final element = ziel.evaluate().single;
        var gefunden = fokus == element;
        fokus.visitAncestorElements((e) {
          gefunden |= e == element;
          return !gefunden;
        });
        return gefunden;
      }

      Future<void> weiter() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }

      final info = find.ancestor(
        of: _tooltip(textRuecklage),
        matching: find.byType(Infozeichen),
      );
      expect(in_(_feld('Beschlossene Vorschüsse')), isTrue);
      await weiter();
      expect(in_(_feld('davon für die Rücklage')), isTrue);
      expect(in_(info), isFalse);
      await weiter();
      expect(in_(info), isTrue);
      await weiter();
      expect(in_(_feld('Davon gezahlt')), isTrue);
      await beendeApp(tester);
    });

    testWidgets('ein Fehler in einem zugeklappten Abschnitt klappt ihn auf', (tester) async {
      await _starte(tester, vorbereiten: _eineMiete);
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Personen im Haus', '0');
      await _tippe(tester, find.text('Nutzung und Größe'));
      expect(find.text('Personen im Haus').hitTestable(), findsNothing);
      await _speichere(tester);
      expect(find.text('Ganze Zahl ab 1').hitTestable(), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Gemietet → Eigenes Haus → Gemietet behält die Art', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await _eineMiete(db);
        await _setze(db, 1, const NebenkosteneckdatenCompanion(art: Value('heizkosten')));
      });
      await _oeffneEckdaten(tester, 1);
      Future<void> wechsle(String von, String nach) async {
        await _tippe(tester, find.text(von).last);
        await _tippe(tester, find.text(nach).last);
      }

      await wechsle('Gemietet', 'Eigenes Haus');
      expect(find.text('Die Angaben der Wohnung ändern sich dadurch nicht.'), findsOneWidget);
      expect(_imDialog('Heizkosten'), findsNothing);
      await wechsle('Eigenes Haus', 'Gemietet');
      expect(_imDialog('Heizkosten'), findsOneWidget);
      await _speichere(tester);
      expect((await _zeile(tester, db, 1)).art, 'heizkosten');
      await beendeApp(tester);
    });

    /// Ein eigenes Haus mit einer Abrechnung ohne Kostenarten, deren Dialog nach dem
    /// Anlegen mit [knopf] ohne Betrag geschlossen ist.
    Future<AppDatenbank> nurErgebnis(WidgetTester tester, String knopf) async {
      final db = await _starte(
        tester,
        vorbereiten: (db) => db
            .update(db.objekte)
            .write(const ObjekteCompanion(wohnform: Value('Eigenheim'))),
      );
      await _tippe(tester, _neuImLeerzustand);
      await _tippe(tester, find.text('keine – nur das Ergebnis'));
      await _tippe(tester, find.text('Anlegen').last);
      expect(_imDialog('Ergebnis laut Abrechnung'), findsOneWidget);
      await _tippe(tester, find.text(knopf));
      expect(find.byType(Dialog), findsNothing);
      return db;
    }

    for (final knopf in ['Speichern', 'Abbrechen']) {
      testWidgets('eigenes Haus ohne Kostenarten: Das Ergebnis lässt sich nach „$knopf“ '
          'nachtragen', (tester) async {
        final db = await nurErgebnis(tester, knopf);
        expect((await _alle(tester, db)).single.ergebnisLautAbrechnung, isNull);
        expect(kartenzeilen(tester, 'Ergebnis').first, ('Ergebnis', 'noch offen'));
        expect(find.text('Eintragen'), findsNothing);

        await _tippe(tester, find.text('Eckdaten ändern'));
        expect(_imDialog('Ergebnis laut Abrechnung'), findsOneWidget);
        await _tippe(tester, _imDialog('Nachzahlung'));
        await _schreibeIn(tester, 'Betrag', '317,61');
        await _speichere(tester);
        expect(find.byType(Dialog), findsNothing);
        expect((await _alle(tester, db)).single.ergebnisLautAbrechnung, -317.61);
        expect(
          kartenzeilen(tester, 'Ergebnis').first,
          ('Laut Abrechnung', 'Nachzahlung 317,61\u00A0€'),
        );
        expect(
          kennzahlen(tester).singleWhere((k) => k.$1.startsWith('Ergebnis')).$2,
          'Nachzahlung 317,61\u00A0€',
        );
        await beendeApp(tester);
      });
    }

    testWidgets('eigenes Haus mit einer Kostenart: Das Ergebnis erscheint nur mit Betrag oder '
        'gezielt', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await ladeHauskosten(db);
        final alle = await db.select(db.nebenkostenpositionen).get();
        await (db.delete(db.nebenkostenpositionen)
              ..where((p) => p.id.isNotValue(alle.first.id)))
            .go();
      });
      await _oeffneEckdaten(tester, 1);
      expect(_imDialog('Ergebnis laut Abrechnung'), findsNothing);
      await _tippe(tester, find.text('Abbrechen'));
      await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.ergebnis);
      expect(_imDialog('Ergebnis laut Abrechnung'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await tester.runAsync(() => _setze(
            db, 1,
            const NebenkosteneckdatenCompanion(ergebnisLautAbrechnung: Value(-300)),
          ));
      await _oeffneEckdaten(tester, 1);
      expect(_imDialog('Ergebnis laut Abrechnung'), findsOneWidget);
      await beendeApp(tester);
    });

    for (final mitKostenart in [false, true]) {
      testWidgets(
          'der Wechsel auf „Eigenes Haus“ zeigt das Ergebnis '
          '${mitKostenart ? 'mit Kostenarten nur, wenn es eins gibt' : 'ohne Kostenarten'}',
          (tester) async {
        await _starte(tester, vorbereiten: mitKostenart ? _mieteMitKosten : _eineMiete);
        await _oeffneEckdaten(tester, 1);
        expect(_imDialog('Ergebnis laut Abrechnung'), findsOneWidget);
        await _tippe(tester, find.text('Gemietet').last);
        await _tippe(tester, find.text('Eigenes Haus').last);
        expect(
          _imDialog('Ergebnis laut Abrechnung'),
          mitKostenart ? findsNothing : findsOneWidget,
        );
        await beendeApp(tester);
      });
    }

    group('Satz unter dem Ergebnis laut Abrechnung', () {
      const nurZaehlt = 'Dieser Betrag zählt überall.';
      const beide = '$nurZaehlt Der nachgerechnete steht daneben.';
      List<String> saetze(WidgetTester tester) => [
            for (final t in _texte(tester))
              if (t.startsWith(nurZaehlt) || t == textBeschluss) t,
          ];

      for (final mitKostenart in [false, true]) {
        testWidgets(
            'eigenes Haus ${mitKostenart ? 'mit' : 'ohne'} Kostenart: '
            'Es gibt keinen nachgerechneten', (tester) async {
          await _starte(tester, vorbereiten: (db) async {
            await (mitKostenart ? _mieteMitKosten : _eineMiete)(db);
            await _setze(db, 1, const NebenkosteneckdatenCompanion(wohnform: Value('Eigenheim')));
          });
          await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.ergebnis);
          expect(saetze(tester), [nurZaehlt]);
          await beendeApp(tester);
        });
      }

      testWidgets('gemietet beide Sätze, beim Hausgeld der zum Beschluss', (tester) async {
        await _starte(tester, vorbereiten: ladeVierAbrechnungen);
        await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.ergebnis);
        expect(saetze(tester), [beide]);
        await _tippe(tester, find.text('Abbrechen'));
        await _oeffneEckdaten(tester, 4, stelle: Eckdatenstelle.ergebnis);
        expect(saetze(tester), [textBeschluss]);
        await beendeApp(tester);
      });

      testWidgets('folgt der Nutzung, die im Dialog gewählt ist', (tester) async {
        await _starte(tester, vorbereiten: _eineMiete);
        await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.ergebnis);
        expect(saetze(tester), [beide]);
        for (final (von, nach, satz) in [
          ('Gemietet', 'Eigenes Haus', nurZaehlt),
          ('Eigenes Haus', 'Eigentumswohnung', textBeschluss),
          ('Eigentumswohnung', 'Gemietet', beide),
        ]) {
          await _tippe(tester, _imDialog(von).last);
          await _tippe(tester, find.text(nach).last);
          expect(saetze(tester), [satz], reason: nach);
        }
        await beendeApp(tester);
      });
    });

    testWidgets('ein alter, ungewöhnlicher Zugang hindert nur, wenn er neu eingetragen wird',
        (tester) async {
      for (final zugang in [_tag(2029, 1, 1), _tag(1926, 5, 1)]) {
        final db = await _starte(tester, vorbereiten: (db) async {
          await _eineMiete(db);
          await _setze(db, 1, NebenkosteneckdatenCompanion(
            erhaltenAm: Value(zugang),
            personenHaus: const Value(9),
          ));
        });
        await _oeffneEckdaten(tester, 1);
        await _schreibeIn(tester, 'Personen im Haushalt', '2');
        await _speichere(tester);
        expect(find.byType(Dialog), findsNothing);
        final e = await _zeile(tester, db, 1);
        expect((e.personen, e.erhaltenAm), (2, zugang));

        await _oeffneEckdaten(tester, 1);
        final text = _inhalt(tester, 'Abrechnung erhalten am');
        await _schreibeIn(tester, 'Abrechnung erhalten am', '');
        await _schreibeIn(tester, 'Abrechnung erhalten am', text);
        await _speichere(tester);
        expect(
          find.text(zugang.year == 1926
              ? 'Bitte das Jahr prüfen'
              : 'Das Datum liegt in der Zukunft'),
          findsOneWidget,
        );
        await beendeApp(tester);
      }
    });

    testWidgets('Einzug und letzter Tag der Wohnung lassen sich übernehmen und entfernen',
        (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await _eineMiete(db);
        await db.update(db.objekte).write(ObjekteCompanion(
              eingezogenAm: Value(_tag(2026, 3, 1)),
              beendetAm: Value(_tag(2026, 9, 30)),
            ));
      });
      await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.aufteilung);
      await _tippe(tester, find.text('Einzug und letzten Tag der Wohnung übernehmen'));
      expect(_inhalt(tester, 'Genutzt von'), '01.03.2026');
      expect(_inhalt(tester, 'Genutzt bis'), '30.09.2026');
      await _tippe(tester, find.text('nach Monaten'));
      await _speichere(tester);
      var e = await _zeile(tester, db, 1);
      expect(
        (e.nutzungVon, e.nutzungBis, e.zeitanteilArt),
        (_tag(2026, 3, 1), _tag(2026, 9, 30), 'monate'),
      );
      await _oeffneEckdaten(tester, 1);
      await _tippe(tester, find.text('Tage entfernen'));
      await _speichere(tester);
      e = await _zeile(tester, db, 1);
      expect((e.nutzungVon, e.nutzungBis), (null, null));

      // Wer den ganzen Zeitraum dort war, ist nicht ein- oder ausgezogen.
      await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.aufteilung);
      await _schreibeIn(tester, 'Genutzt von', '01.01.2026');
      await _schreibeIn(tester, 'Genutzt bis', '31.12.2026');
      await _speichere(tester);
      e = await _zeile(tester, db, 1);
      expect((e.nutzungVon, e.nutzungBis), (null, null));
      await beendeApp(tester);
    });

    testWidgets('ohne Zeitraum heißt der Dialog „eintragen“ und verlangt keinen', (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await _eineMiete(db);
        await _setze(
          db, 1,
          const NebenkosteneckdatenCompanion(von: Value(null), bis: Value(null)),
        );
      });
      await _tippe(tester, find.text('Eckdaten eintragen'));
      expect(find.text('Betriebskosten ohne Zeitraum'), findsWidgets);
      await _speichere(tester);
      expect(find.byType(Dialog), findsNothing);
      expect((await _zeile(tester, db, 1)).von, isNull);
      await beendeApp(tester);
    });

    testWidgets('fragt nach ungewöhnlichen Tagen, einzeln und zusammen', (tester) async {
      final db = await _starte(tester, vorbereiten: _eineMiete);
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Abrechnung erhalten am', '31.12.2026');
      await _schreibeIn(tester, 'Datum der Abrechnung', '15.01.2027');
      await _speichere(tester);
      expect(find.text('Bitte noch einmal ansehen'), findsOneWidget);
      const datum = 'Du hast sie am 31.12.2026 erhalten, also vor dem Datum der Abrechnung '
          '(15.01.2027).';
      expect(find.textContaining(datum), findsOneWidget);
      expect(find.textContaining('vor dem Ende des Zeitraums'), findsNothing);
      await _tippe(tester, find.text('Abbrechen').last);
      await _schreibeIn(tester, 'Abrechnung erhalten am', '30.12.2026');
      await _speichere(tester);
      expect(
        find.textContaining('Du hast sie am 30.12.2026 erhalten, also vor dem Ende des '
            'Zeitraums (31.12.2026).'),
        findsOneWidget,
      );
      expect(find.textContaining('vor dem Datum der Abrechnung (15.01.2027)'), findsOneWidget);
      await _tippe(tester, find.text('Trotzdem speichern'));
      expect((await _zeile(tester, db, 1)).erhaltenAm, _tag(2026, 12, 30));

      // Unverändert fragt er kein zweites Mal.
      await _oeffneEckdaten(tester, 1);
      await _speichere(tester);
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein Beschluss vor dem Ende des Zeitraums wird nachgefragt', (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld');
      });
      await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.beschluss);
      await _schreibeIn(tester, 'Beschluss am', '01.12.2026');
      await _speichere(tester);
      expect(
        find.textContaining(
          'Der Beschluss (01.12.2026) liegt vor dem Ende des Zeitraums (31.12.2026).',
        ),
        findsOneWidget,
      );
      await beendeApp(tester);
    });

    testWidgets('öffnet an jeder Stelle den passenden Abschnitt', (tester) async {
      await _starte(tester, fenster: const Size(1100, 700), vorbereiten: (db) async {
        final w = await legeZweiWohnungenAn(db);
        await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld');
      });
      for (final (stelle, feld) in [
        (Eckdatenstelle.zeitraum, 'Zeitraum von'),
        (Eckdatenstelle.nutzung, 'Nutzung'),
        (Eckdatenstelle.aufteilung, 'Genutzt von'),
        (Eckdatenstelle.vorauszahlungen, 'Beschlossene Vorschüsse'),
        (Eckdatenstelle.ergebnis, 'Noch nicht bekannt'),
        (Eckdatenstelle.beschluss, 'Beschluss am'),
        (Eckdatenstelle.ruecklage, 'davon für die Rücklage'),
        (Eckdatenstelle.verteilung, 'Eigene Anteile'),
        (Eckdatenstelle.getragen35a, 'Dienstleistungen'),
      ]) {
        await _oeffneEckdaten(tester, 1, stelle: stelle);
        final lage = tester.getRect(find.text(feld).last);
        final dialog = tester.getRect(find.byType(SingleChildScrollView).last);
        expect(dialog.top <= lage.top && lage.bottom <= dialog.bottom, isTrue, reason: feld);
        await _tippe(tester, find.text('Abbrechen'));
      }
      await beendeApp(tester);
    });

    testWidgets('wer nicht selbst dort wohnt, sieht den Grund statt der Felder nach § 35a',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await _eineMiete(db);
        await db.update(db.objekte).write(const ObjekteCompanion(selbstBewohnt: Value(false)));
      });
      await _oeffneEckdaten(tester, 1, stelle: Eckdatenstelle.getragen35a);
      expect(find.text(text35aNichtBewohnt), findsOneWidget);
      expect(find.text('Dienstleistungen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ist die Abrechnung fort, bleibt der Dialog mit dem Grund offen', (tester) async {
      final db = await _starte(tester, vorbereiten: _eineMiete);
      await _oeffneEckdaten(tester, 1);
      await tester.runAsync(() => NebenkostenRepository(db).loescheAbrechnung(1));
      await _speichere(tester);
      expect(
        _baender(tester).single,
        allOf(startsWith('Das ließ sich nicht speichern. ('), contains('gibt es nicht mehr')),
      );
      expect(await _alle(tester, db), isEmpty);
      await _tippe(tester, find.text('Abbrechen'));
      await _oeffneEckdaten(tester, 99);
      expect(_meldung(tester), 'Diese Abrechnung gibt es nicht mehr.');
      await beendeApp(tester);
    });

    for (final faktor in [1.0, 1.25]) {
      testWidgets('bei 1100 × 700 und Schrift × $faktor sind alle Knöpfe erreichbar',
          (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = faktor;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        late Wohnungspaar w;
        await _starte(tester, fenster: const Size(1100, 700), vorbereiten: (db) async {
          w = await legeZweiWohnungenAn(db, name: _langerName);
          await trageAbrechnungEin(
            db, 1,
            wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', quote: 0.5, laut: -210,
          );
        });
        await _oeffneEckdaten(tester, 1);
        expect(find.text('Hausgeldabrechnung 2026 · $_langerName'), findsOneWidget);
        await _tippe(tester, find.text('Ein- oder Auszug in diesem Zeitraum'));
        for (final knopf in ['Abrechnung löschen …', 'Abbrechen', 'Speichern']) {
          await tester.ensureVisible(find.text(knopf));
          await tester.pumpAndSettle();
          expect(find.text(knopf).hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await _tippe(tester, find.text('Abbrechen'));
        await _oeffneNeue(tester, wohnungId: w.ferienhaus);
        await tester.ensureVisible(find.text('Anlegen'));
        await tester.pumpAndSettle();
        expect(find.text('Anlegen').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await beendeApp(tester);
      });
    }

    testWidgets('kein Dialog rät oder urteilt', (tester) async {
      late Wohnungspaar w;
      await _starte(tester, vorbereiten: (db) async => w = await ladeVierAbrechnungen(db));
      final texte = <String>[];
      for (final id in [3, 4]) {
        await _oeffneEckdaten(tester, id, stelle: Eckdatenstelle.aufteilung);
        texte.addAll(_texte(tester));
        await _tippe(tester, find.text('Abbrechen'));
      }
      for (final id in [w.wohnung, w.ferienhaus]) {
        await _oeffneNeue(tester, wohnungId: id);
        texte.addAll(_texte(tester));
        await _tippe(tester, find.text('Abbrechen'));
      }
      expect(texte.length, greaterThan(100));
      for (final wort in [
        'empfehl', 'musst', 'fristgerecht', 'verspätet', 'umlagefähig', 'objekt',
      ]) {
        expect(texte.where((t) => t.toLowerCase().contains(wort)), isEmpty, reason: wort);
      }
      await beendeApp(tester);
    });
  });

  group('Andere Tage eingetragen', () {
    testWidgets('bei großer Schrift bleibt die Rückfrage schmal, die Knöpfe untereinander',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _starte(tester, fenster: const Size(1100, 700), vorbereiten: _mieteMitKosten);
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Zeitraum bis', '30.11.2026');
      await _speichere(tester);
      expect(_flaeche(tester).width, lessThanOrEqualTo(480));
      final knoepfe = [
        for (final text in ['Zurück', 'Nur Tage ändern', 'Neue Abrechnung anlegen'])
          tester.getRect(find.ancestor(
            of: find.text(text),
            matching: find.bySubtype<ButtonStyleButton>(),
          )),
      ]..sort((a, b) => a.top.compareTo(b.top));
      for (var i = 1; i < knoepfe.length; i++) {
        expect(knoepfe[i].top - knoepfe[i - 1].bottom, greaterThanOrEqualTo(8));
        expect(knoepfe[i].right, knoepfe.first.right);
      }
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    testWidgets('„Nur Tage ändern“ schreibt, „Zurück“ nichts', (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Zeitraum bis', '30.11.2026');
      await _speichere(tester);
      expect(find.text('Bisher: 01.01.2026 – 31.12.2026'), findsOneWidget);
      expect(find.text('Jetzt: 01.01.2026 – 30.11.2026'), findsOneWidget);
      expect(find.textContaining('Deine übrigen Änderungen'), findsNothing);
      await _tippe(tester, find.text('Zurück'));
      expect((await _zeile(tester, db, 1)).bis, _tag(2026, 12, 31));
      await _speichere(tester);
      await _tippe(tester, find.text('Nur Tage ändern'));
      expect((await _zeile(tester, db, 1)).bis, _tag(2026, 11, 30));
      expect(await _alle(tester, db), hasLength(1));
      await beendeApp(tester);
    });

    testWidgets('„Neue Abrechnung anlegen“ lässt die alte und führt bis zu den Eckdaten',
        (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      final vorher = await _zeile(tester, db, 1);
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Zeitraum von', '01.01.2027');
      await _schreibeIn(tester, 'Zeitraum bis', '31.12.2027');
      await _schreibeIn(tester, 'Vergleichswert pro m²', '2,5');
      await _speichere(tester);
      expect(
        find.text('Deine übrigen Änderungen in diesem Dialog gehen dabei verloren.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Neue Abrechnung anlegen'));
      expect(find.byType(Dialog), findsOneWidget);
      expect(_inhalt(tester, 'Zeitraum von'), '01.01.2027');
      // Die Tage stammen vom Nutzer, nicht von einem Vorschlag.
      expect(find.textContaining('Vorgeschlagen ist'), findsNothing);
      await _tippe(tester, find.text('Anlegen').last);
      expect(find.text('Betriebskosten 2027'), findsWidgets);
      await _tippe(tester, find.text('Abbrechen'));
      expect(await _zeile(tester, db, 1), vorher);
      final neu = (await _alle(tester, db)).last;
      expect((neu.von, neu.bis), (_tag(2027, 1, 1), _tag(2027, 12, 31)));
      // Jeder Weg lässt sich danach wieder öffnen.
      await _oeffneNeue(tester);
      expect(find.text('Was für eine Abrechnung?'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('fragt nicht bei leerer Abrechnung, Berichtigung oder nur neuem Zugang',
        (tester) async {
      final db = await _starte(tester, vorbereiten: (db) async {
        await _mieteMitKosten(db);
        await NebenkostenRepository(db).legeBerichtigungAn(1);
        final wohnung = (await db.select(db.objekte).get()).first.id;
        await trageAbrechnungEin(db, 9, wohnung: wohnung, jahr: 2024);
        await trageAbrechnungEin(db, 10, wohnung: wohnung, jahr: 2023, laut: -5);
      });
      for (final id in [1, 2, 9]) {
        await _oeffneEckdaten(tester, id);
        final jahr = (await _zeile(tester, db, id)).bis!.year;
        await _schreibeIn(tester, 'Zeitraum bis', '30.11.$jahr');
        await _speichere(tester);
        expect(find.byType(Dialog), findsNothing, reason: '$id');
        expect((await _zeile(tester, db, id)).bis, _tag(jahr, 11, 30));
      }
      await _oeffneEckdaten(tester, 10);
      await _schreibeIn(tester, 'Abrechnung erhalten am', '01.06.2024');
      await _speichere(tester);
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein übernommener Haken wird gemeldet', (tester) async {
      await _starte(tester, vorbereiten: _eineMiete, ueberschreiben: [_mit(_MitHaken.new)]);
      await _oeffneEckdaten(tester, 1);
      await _speichere(tester);
      expect(_meldung(tester), 'Die Einwendungsfrist hattest du schon abgehakt.');
      await beendeApp(tester);
    });
  });

  group('Abrechnung löschen', () {
    testWidgets('aus den Eckdaten: Abbrechen lässt die Eingaben, Löschen schließt beide',
        (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      await _oeffneEckdaten(tester, 1);
      await _schreibeIn(tester, 'Vergleichswert pro m²', '2,5');
      await _tippe(tester, find.text('Abrechnung löschen …'));
      expect(find.text('Abrechnung löschen?'), findsOneWidget);
      expect(find.text('Die Abrechnung 2026 mit 2 Kostenarten wird gelöscht.'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      await _tippe(tester, find.text('Abbrechen').last);
      expect(_inhalt(tester, 'Vergleichswert pro m²'), '2,5');
      await _tippe(tester, find.text('Abrechnung löschen …'));
      await _tippe(tester, find.text('Löschen'));
      expect(find.byType(Dialog), findsNothing);
      expect(_meldung(tester), 'Abrechnung gelöscht.');
      expect(await _alle(tester, db), isEmpty);
      expect(find.text('Noch keine Abrechnung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('nennt Wohnung und Namen, wenn es im Jahr mehrere gibt', (tester) async {
      await _starte(tester, vorbereiten: ladeVierAbrechnungen);
      for (final (id, texte) in [
        (1, ['Die Abrechnung 2025 für „Wohnung“ mit 1 Kostenart wird gelöscht.']),
        (
          2,
          [
            'Die Abrechnung „Betriebs- und Heizkosten 2026“ für „Wohnung“ mit 1 Kostenart wird '
                'gelöscht.',
            'Die berichtigte Abrechnung bleibt und zählt weiter.',
          ],
        ),
        (
          3,
          [
            'Die Abrechnung „Betriebs- und Heizkosten 2026 (berichtigt)“ für „Wohnung“ mit '
                '1 Kostenart wird gelöscht.',
            'Danach zählt wieder die ursprüngliche Abrechnung.',
          ],
        ),
        (4, ['Die Abrechnung 2026 für „Ferienhaus“ mit 1 Kostenart wird gelöscht.']),
      ]) {
        await _oeffneLoeschen(tester, id);
        for (final text in texte) {
          expect(find.text(text), findsOneWidget);
        }
        await _tippe(tester, find.text('Abbrechen'));
      }
      await beendeApp(tester);
    });

    testWidgets('die vorige berichtigte, der Posten im Jahresplan und kein Zeitraum',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await _eineMiete(db);
        final repo = NebenkostenRepository(db);
        final zweite = await repo.legeBerichtigungAn(1);
        await repo.legeBerichtigungAn(zweite);
        await trageAbrechnungEin(db, 9, wohnung: null, jahr: 2020);
        await _setze(
          db, 9,
          const NebenkosteneckdatenCompanion(von: Value(null), bis: Value(null)),
        );
      });
      await _oeffneLoeschen(tester, 3);
      expect(
        find.text('Danach zählt wieder die vorige berichtigte Abrechnung.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Abbrechen'));
      await _oeffneLoeschen(tester, 9);
      expect(find.text('Die Abrechnung ohne Zeitraum wird gelöscht.'), findsOneWidget);
      await beendeApp(tester);
    });

    /// Eine Kette aus Fassungen mit einem Betrag nach § 35a; [fest] sind die
    /// festgehaltenen.
    Future<void> kette(AppDatenbank db, int laenge, Set<int> fest) async {
      final wohnung = (await db.select(db.objekte).get()).first.id;
      for (var id = 1; id <= laenge; id++) {
        await trageAbrechnungEin(
          db, id,
          wohnung: wohnung, jahr: 2026, handwerker: 100, zugang: _tag(2027, 5, id),
          berichtigt: id == 1 ? null : id - 1,
        );
        if (!fest.contains(id)) continue;
        await NebenkostenRepository(db).halteParagraf35aFest(
          eckdatenId: id,
          steuerjahr: 2027,
          am: _tag(2027, 6, 1),
          betraege: [(art: Paragraf35a.handwerker, betrag: 100)],
        );
      }
    }

    for (final (fall, laenge, fest, weg, vorgewaehlt, satz) in [
      (
        'die ursprüngliche festgehalten, die berichtigte zählt', 2, {1}, 1, true,
        'Ohne Haken zählen dieser Beleg und die Beträge der berichtigten Abrechnung zusammen.',
      ),
      (
        'die berichtigte festgehalten, danach zählt die ursprüngliche', 2, {2}, 2, true,
        'Ohne Haken zählen dieser Beleg und die Beträge der ursprünglichen Abrechnung zusammen.',
      ),
      (
        'die mittlere festgehalten, die dritte zählt', 3, {2}, 2, true,
        'Ohne Haken zählen dieser Beleg und die Beträge der berichtigten Abrechnung zusammen.',
      ),
      ('nur eine Fassung', 1, {1}, 1, false, 'Ohne Haken bleibt er und zählt weiter.'),
      ('nichts an der gelöschten festgehalten', 2, {1}, 2, null, null),
    ]) {
      testWidgets('Belege mitlöschen: $fall', (tester) async {
        final db = await _starte(tester, vorbereiten: (db) => kette(db, laenge, fest));
        await _oeffneLoeschen(tester, weg);
        if (vorgewaehlt == null) {
          expect(find.byType(Checkbox), findsNothing);
          await beendeApp(tester);
          return;
        }
        expect(find.text('1 Steuerbeleg (100,00\u00A0€) mitlöschen'), findsOneWidget);
        expect(find.text(satz!), findsOneWidget);
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, vorgewaehlt);
        // Eingerückt unter dem Satz, das Kästchen mittig neben beiden Zeilen.
        final rand = _flaeche(tester).left + 24;
        final titel = tester.getRect(find.text('1 Steuerbeleg (100,00\u00A0€) mitlöschen'));
        final kasten = tester.getRect(find.byType(Checkbox));
        expect(titel.left - rand, closeTo(56, 1));
        expect(
          kasten.center.dy,
          closeTo((titel.top + tester.getRect(find.text(satz)).bottom) / 2, 1),
        );
        await _tippe(tester, find.text('Löschen'));
        final belege = await _lies(tester, () => db.select(db.steuerbelege).get());
        expect(belege, hasLength(vorgewaehlt ? 0 : 1));
        await beendeApp(tester);
      });
    }

    /// Eine Abrechnung und ihre Berichtigung mit [anzahl] Beträgen nach § 35a. Die
    /// Fassung [weg] hat ihren Tag und ist festgehalten, die andere hat ihn nur
    /// [mitStichtag].
    Future<void> zweiFassungen(
      AppDatenbank db, {
      required bool hausgeld,
      required int weg,
      required int anzahl,
      bool mitStichtag = false,
    }) async {
      await trageAbrechnungEin(
        db, 1,
        wohnung: (await db.select(db.objekte).get()).first.id,
        jahr: 2026, art: hausgeld ? 'hausgeld' : 'beides', handwerker: 100,
      );
      if (anzahl == 2) {
        await trageKostenartEin(
          db, 'Hausreinigung', 50,
          mehr: const NebenkostenpositionenCompanion(
            art35a: Value('Haushaltsnah'),
            anteil35a: Value(1),
          ),
        );
      }
      final repo = NebenkostenRepository(db);
      expect(await repo.legeBerichtigungAn(1), 2);
      for (final id in mitStichtag ? [1, 2] : [weg]) {
        final tag = Value(_tag(2027, 5, id));
        await _setze(
          db, id,
          hausgeld
              ? NebenkosteneckdatenCompanion(beschlussAm: tag)
              : NebenkosteneckdatenCompanion(erhaltenAm: tag),
        );
      }
      await repo.halteParagraf35aFest(
        eckdatenId: weg,
        steuerjahr: 2027,
        am: _tag(2027, 6, 1),
        betraege: [
          if (anzahl == 2) (art: Paragraf35a.haushaltsnah, betrag: 50),
          (art: Paragraf35a.handwerker, betrag: 100),
        ],
      );
    }

    for (final (hausgeld, feld) in [
      (false, 'Abrechnung erhalten am'),
      (true, 'Beschluss am'),
    ]) {
      for (final (weg, danach) in [(1, 'berichtigten'), (2, 'ursprünglichen')]) {
        for (final anzahl in [1, 2]) {
          final fall = '${hausgeld ? 'Hausgeld' : 'Miete'}, danach zählt die '
              '${weg == 1 ? 'berichtigte' : 'ursprüngliche'}, '
              '$anzahl ${anzahl == 1 ? 'Beleg' : 'Belege'}';
          final kaestchen = anzahl == 1
              ? '1 Steuerbeleg (100,00\u00A0€) mitlöschen'
              : '2 Steuerbelege (150,00\u00A0€) mitlöschen';
          final gezaehlt = [if (anzahl == 2) (50.0, false), (100.0, false)];

          testWidgets('Belege mitlöschen, die andere Fassung ohne Tag: $fall', (tester) async {
            for (final mitHaken in [false, true]) {
              final db = await _starte(
                tester,
                vorbereiten: (db) =>
                    zweiFassungen(db, hausgeld: hausgeld, weg: weg, anzahl: anzahl),
              );
              expect((await leseSteuer(tester, 2027)).$1, gezaehlt);
              await _oeffneLoeschen(tester, weg);
              expect(find.text(kaestchen), findsOneWidget);
              expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
              final satz = '${anzahl == 1 ? 'Ohne Haken bleibt er und zählt weiter.'
                  : 'Ohne Haken bleiben sie und zählen weiter.'} '
                  'Ist bei der $danach Abrechnung später „$feld“ eingetragen, '
                  'zählen ihre Beträge dazu.';
              expect(find.text(satz), findsOneWidget);
              if (mitHaken) await _tippe(tester, find.byType(Checkbox));
              // Mit und ohne Haken steht derselbe Satz da.
              expect(find.text(satz), findsOneWidget);
              await _tippe(tester, find.text('Löschen'));
              expect(find.byType(Dialog), findsNothing);

              final belege = await _lies(tester, () => db.select(db.steuerbelege).get());
              expect(
                {for (final b in belege) (b.steuerjahr, b.betrag)},
                mitHaken ? isEmpty : {for (final (betrag, _) in gezaehlt) (2027, betrag)},
              );
              expect((await leseSteuer(tester, 2027)).$1, mitHaken ? isEmpty : gezaehlt);
              // Die Karte der verbliebenen Fassung nennt dasselbe Feld.
              expect(find.textContaining('Ohne „$feld“ zählen die §'), findsOneWidget);
              await beendeApp(tester);
            }
          });

          testWidgets('Belege mitlöschen, die andere Fassung mit Tag: $fall', (tester) async {
            final db = await _starte(
              tester,
              vorbereiten: (db) => zweiFassungen(
                db,
                hausgeld: hausgeld, weg: weg, anzahl: anzahl, mitStichtag: true,
              ),
            );
            await _oeffneLoeschen(tester, weg);
            expect(find.text(kaestchen), findsOneWidget);
            expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
            expect(
              find.text('Ohne Haken zählen ${anzahl == 1 ? 'dieser Beleg' : 'diese Belege'} '
                  'und die Beträge der $danach Abrechnung zusammen.'),
              findsOneWidget,
            );
            await _tippe(tester, find.text('Löschen'));
            expect(await _lies(tester, () => db.select(db.steuerbelege).get()), isEmpty);
            expect(
              (await leseSteuer(tester, 2027)).$1,
              [for (final (betrag, _) in gezaehlt) (betrag, true)],
            );
            await beendeApp(tester);
          });
        }
      }
    }

    testWidgets('Belege mitlöschen: die andere Fassung ohne Tag und ohne Beträge',
        (tester) async {
      await _starte(tester, vorbereiten: (db) async {
        await zweiFassungen(db, hausgeld: false, weg: 1, anzahl: 1);
        await (db.delete(db.nebenkostenpositionen)..where((p) => p.eckdatenId.equals(2))).go();
      });
      await _oeffneLoeschen(tester, 1);
      expect(find.text('Ohne Haken bleibt er und zählt weiter.'), findsOneWidget);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      await beendeApp(tester);
    });

    for (final (fall, laenge, vorgewaehlt, satz) in [
      (
        'die berichtigte, danach zählt die ursprüngliche', 2, true,
        'Ohne Haken zählen dieser Beleg und die Beträge der ursprünglichen Abrechnung zusammen.',
      ),
      ('die einzige Fassung', 1, false, 'Ohne Haken bleibt er und zählt weiter.'),
    ]) {
      testWidgets('Belege mitlöschen, nicht lesbar: $fall', (tester) async {
        final db = await _starte(tester, vorbereiten: (db) async {
          await kette(db, laenge, {laenge});
          await db.customUpdate(
            "UPDATE nebenkosteneckdaten SET von = 'kaputt' WHERE id = $laenge",
            updates: {db.nebenkosteneckdaten},
          );
        });
        await _oeffneLoeschen(tester, laenge);
        expect(
          find.text('Die nicht lesbare Abrechnung mit 1 Kostenart wird gelöscht.'),
          findsOneWidget,
        );
        expect(find.text('1 Steuerbeleg (100,00\u00A0€) mitlöschen'), findsOneWidget);
        expect(find.text(satz), findsOneWidget);
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, vorgewaehlt);
        await _tippe(tester, find.text('Löschen'));
        final belege = await _lies(tester, () => db.select(db.steuerbelege).get());
        expect(belege, hasLength(vorgewaehlt ? 0 : 1));
        expect(await _alle(tester, db), hasLength(laenge - 1));
        await beendeApp(tester);
      });
    }

    testWidgets('scheitert es, bleibt alles stehen und der Grund ist da', (tester) async {
      final db = await _starte(tester, vorbereiten: _mieteMitKosten);
      await _stoere(tester, db, 'DELETE', 'nebenkosteneckdaten');
      final grund = allOf(startsWith('Das ließ sich nicht löschen. ('), contains('gestört'));
      await _oeffneEckdaten(tester, 1);
      await _tippe(tester, find.text('Abrechnung löschen …'));
      await _tippe(tester, find.text('Löschen'));
      expect(_baender(tester).single, grund);
      await _tippe(tester, find.text('Abbrechen'));
      await _oeffneLoeschen(tester, 1);
      await _tippe(tester, find.text('Löschen'));
      expect(find.byType(Dialog), findsNothing);
      expect(_meldung(tester), grund);
      expect(await _alle(tester, db), hasLength(1));
      await beendeApp(tester);
    });

    testWidgets('scheitern schon die Angaben, geht keine Rückfrage auf', (tester) async {
      await _starte(
        tester,
        vorbereiten: _eineMiete,
        ueberschreiben: [_mit((db) => _Gestoert(db, angaben: StateError('kaputt')))],
      );
      await _oeffneLoeschen(tester, 1);
      expect(find.byType(Dialog), findsNothing);
      expect(
        _meldung(tester),
        allOf(startsWith('Das ließ sich nicht löschen. ('), contains('kaputt')),
      );
      await beendeApp(tester);
    });

    testWidgets('gibt es sie nicht mehr, schließen beide Dialoge', (tester) async {
      await _starte(
        tester,
        vorbereiten: _eineMiete,
        ueberschreiben: [_mit((db) => _Gestoert(db, angaben: const AbrechnungFehlt()))],
      );
      await _oeffneEckdaten(tester, 1);
      await _tippe(tester, find.text('Abrechnung löschen …'));
      expect(find.byType(Dialog), findsNothing);
      expect(_meldung(tester), 'Diese Abrechnung gibt es nicht mehr.');
      await _oeffneLoeschen(tester, 1);
      expect(_meldung(tester), 'Diese Abrechnung gibt es nicht mehr.');
      await beendeApp(tester);
    });

    testWidgets('Belege, die sich nicht lesen lassen, bleiben', (tester) async {
      await _starte(tester, vorbereiten: _eineMiete, ueberschreiben: [_mit(_MitHaken.new)]);
      await _oeffneLoeschen(tester, 1);
      expect(
        find.text('Die Steuerbelege ließen sich nicht lesen; sie bleiben.'),
        findsOneWidget,
      );
      expect(find.text('Der Posten im Jahresplan bleibt.'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      await beendeApp(tester);
    });
  });

  testWidgets('mit der ganzen Mappe öffnet und speichert der Dialog ohne Änderung',
      (tester) async {
    final db = await _starte(tester, vorbereiten: ladeMappe, heute: DateTime(2026, 12, 3, 8));
    final vorher = (await _alle(tester, db)).single;
    await _oeffneEckdaten(tester, vorher.id);
    await _speichere(tester);
    expect(find.byType(Dialog), findsNothing);
    // Die Zeile der Mappe kennt noch keine Art; gespeichert steht die da, mit der
    // die App ohnehin rechnet.
    expect(
      (await _alle(tester, db)).single,
      vorher.copyWith(art: const Value('beides')),
    );
    expect(_container(tester).read(nebenkostenuebersichtProvider).value!.lesbare, hasLength(1));
    await beendeApp(tester);
  });
}

/// Zu jeder Abrechnung gibt es schon eine Berichtigung.
class _SchonBerichtigend extends NebenkostenRepository {
  _SchonBerichtigend(super.db);

  @override
  Future<int> legeBerichtigungAn(int urspruenglichId) async => throw const SchonBerichtigt();
}

/// Die Frist ist schon abgehakt; beim Löschen fehlen die Belege.
class _MitHaken extends NebenkostenRepository {
  _MitHaken(super.db);

  @override
  Future<Belegfund?> sucheBelege(Tagesspanne zeitraum) async =>
      const Belegfund(nummer: 7, anzahl: 1, summe: 10, fristAbgehakt: true);

  @override
  Future<Eckdatenfolge> speichereEckdaten(int id, NebenkosteneckdatenCompanion daten) async =>
      Eckdatenfolge.hakenUebernommen;

  @override
  Future<Loeschangaben> loeschangaben(int id) async => (
        kostenarten: 0,
        belegeLesbar: false,
        belege: 0,
        belegsumme: 0.0,
        hatPosten: true,
        berichtigtId: null,
        hatNachfolger: false,
      );
}
