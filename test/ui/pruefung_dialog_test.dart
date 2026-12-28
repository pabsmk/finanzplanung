// „Einwendung festhalten“ und „Prüfung abschließen“: ein Dialog für den Termin
// und für die Karte der Abrechnung.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/datum_feld.dart';
import 'package:finanzplanung/ui/widgets/infozeichen.dart';
import 'package:finanzplanung/ui/zaehler/pruefung_dialog.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'abrechnungen_daten.dart';

DateTime _tag(int j, int m, int t) => DateTime.utc(j, m, t);

const _einwendung = Pruefvorgang.einwendung;
const _abschliessen = Pruefvorgang.abschliessen;

/// Eine leere Seite, von der aus sich der Dialog öffnet.
class _Seite {
  _Seite(this.tester, this.stichtag);

  final WidgetTester tester;
  final DateTime stichtag;
  late final AppDatenbank db;
  late BuildContext context;
  late WidgetRef ref;

  Future<void> starte(
    Future<void> Function(AppDatenbank db) daten, {
    Size fenster = const Size(1100, 700),
  }) async {
    tester.view.physicalSize = fenster;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => stichtag);
    addTearDown(() async {
      await beende();
      await db.close();
    });
    await tester.runAsync(() => daten(db));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
      ],
      child: MaterialApp(
        theme: appThema(),
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) {
            this.context = context;
            this.ref = ref;
            return const SizedBox.expand();
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> beende() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<bool> oeffne(Pruefvorgang vorgang, {int id = 1}) async {
    final ergebnis = zeigePruefungDialog(context, ref, eckdatenId: id, vorgang: vorgang);
    unawaited(ergebnis);
    await tester.pumpAndSettle();
    return offen;
  }

  Future<void> wiederOeffnen({int id = 1}) async {
    unawaited(pruefungWiederOeffnen(context, ref, eckdatenId: id));
    await tester.pumpAndSettle();
  }

  bool get offen => find.byType(PruefungDialog).evaluate().isNotEmpty;

  Future<void> trage(String feld, String text) async {
    await tester.enterText(find.widgetWithText(TextFormField, feld), text);
    await tester.pumpAndSettle();
  }

  String text(String feld) => tester
      .widget<EditableText>(find.descendant(
        of: find.widgetWithText(TextFormField, feld),
        matching: find.byType(EditableText),
      ))
      .controller
      .text;

  Future<void> tippe(String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<NebenkosteneckdatenZeile?> eckdaten([int id = 1]) async => (await tester.runAsync(
        () => (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).get(),
      ))!
          .firstOrNull;

  Future<List<ErledigterTerminZeile>> haken() async =>
      (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!;

  Future<void> sperre(String tabelle) async => await tester.runAsync(() async {
        for (final art in ['INSERT', 'UPDATE', 'DELETE']) {
          await db.customStatement('CREATE TRIGGER sperre_$art BEFORE $art ON $tabelle '
              "BEGIN SELECT RAISE(ABORT, 'Platte voll'); END");
        }
      });

  Future<void> freigeben() async => await tester.runAsync(() async {
        for (final art in ['INSERT', 'UPDATE', 'DELETE']) {
          await db.customStatement('DROP TRIGGER sperre_$art');
        }
      });
}

/// Der vorhandene Haken an der Frist der ersten Abrechnung (15.10.2027).
Future<int> _alterHaken(AppDatenbank db, {String notiz = 'schon geprüft'}) =>
    db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
          art: 'einwendungsfrist',
          anlass: const Value('2027-10-15'),
          erledigtAm: _tag(2026, 11, 2),
          bezeichnung: 'Einwendungsfrist Nebenkostenabrechnung',
          bereich: 'Nebenkosten',
          notiz: Value(notiz),
        ));

/// Eine Abrechnung 2025 der ersten Wohnung mit Zugang am 15.10.2026.
Future<void> Function(AppDatenbank) _miete({DateTime? zugang, bool ohneZugang = false}) =>
    (db) async => trageAbrechnungEin(
          db,
          1,
          wohnung: (await db.select(db.objekte).get()).first.id,
          jahr: 2025,
          laut: -242.25,
          zugang: ohneZugang ? null : zugang ?? _tag(2026, 10, 15),
        );

const _erledigt = 'Der Termin gilt damit als erledigt.';
const _speicherfehler = 'Das ließ sich nicht speichern.';

void main() {
  _Seite seite(WidgetTester tester, [DateTime? stichtag]) =>
      _Seite(tester, stichtag ?? _tag(2026, 12, 3));

  testWidgets('abschließen schreibt Prüfstand und Haken in einem Zug', (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    await s.oeffne(_abschliessen);
    expect(find.text('Prüfung abschließen'), findsOneWidget);
    expect(find.text('Betriebs- und Heizkosten 2025'), findsOneWidget);
    expect(s.text('Abgeschlossen am'), '03.12.2026');
    expect(find.text(_erledigt), findsOneWidget);
    expect(find.text('Einwendung entfernen'), findsNothing);
    await s.trage('Notiz', '  alles stimmig ');
    await s.tippe('Abschließen');
    expect(s.offen, isFalse);
    expect(find.text('Die Prüfung ist abgeschlossen.'), findsOneWidget);
    expect(find.text('Rückgängig'), findsOneWidget);
    final e = (await s.eckdaten())!;
    expect((e.erledigtAm, e.erledigtNotiz), (_tag(2026, 12, 3), 'alles stimmig'));
    final h = (await s.haken()).single;
    expect((h.art, h.kennung, h.anlass), ('einwendungsfrist', '', '2027-10-15'));
    expect((h.erledigtAm, h.notiz), (_tag(2026, 12, 3), 'alles stimmig'));
    expect((h.bezeichnung, h.bereich), ('Einwendungsfrist Nebenkostenabrechnung', 'Nebenkosten'));

    // „Rückgängig“ fragt nicht: Den Haken gab es vorher nicht.
    await s.tippe('Rückgängig');
    expect(find.text('Die Prüfung ist wieder offen.'), findsOneWidget);
    expect((await s.eckdaten())!.erledigtAm, isNull);
    expect(await s.haken(), isEmpty);
    await s.beende();
  });

  testWidgets('ein alter Haken behält seine Nummer und gibt Tag und Notiz vor', (tester) async {
    final s = seite(tester);
    late int nummer;
    await s.starte((db) async {
      await _miete()(db);
      nummer = await _alterHaken(db);
    });
    await s.oeffne(_abschliessen);
    expect((s.text('Abgeschlossen am'), s.text('Notiz')), ('02.11.2026', 'schon geprüft'));
    expect(
      find.text('Der Termin ist abgehakt. Datum und Notiz sind von dort übernommen.'),
      findsOneWidget,
    );
    await s.trage('Notiz', 'noch einmal geprüft');
    await s.tippe('Abschließen');
    final h = (await s.haken()).single;
    expect((h.id, h.erledigtAm, h.notiz), (nummer, _tag(2026, 11, 2), 'noch einmal geprüft'));

    // Jetzt ginge mit „Rückgängig“ eine Notiz verloren, die schon da war.
    await s.tippe('Rückgängig');
    expect(find.text('Prüfung wieder öffnen?'), findsOneWidget);
    expect(
      find.text('Datum und Notiz des Abschlusses gehen verloren. '
          'Der Haken am Termin wird zurückgenommen.'),
      findsOneWidget,
    );
    await s.tippe('Abbrechen');
    expect((await s.eckdaten())!.erledigtAm, _tag(2026, 11, 2));
    expect(await s.haken(), hasLength(1));
    await s.beende();
  });

  testWidgets('ohne Frist gibt es keinen Haken', (tester) async {
    for (final (name, daten) in <(String, Future<void> Function(AppDatenbank))>[
      ('ohne Zugang', _miete(ohneZugang: true)),
      (
        'ohne Beschluss',
        (db) async {
          final w = await legeZweiWohnungenAn(db);
          await trageAbrechnungEin(db, 1, wohnung: w.ferienhaus, jahr: 2025, art: 'hausgeld');
        },
      ),
    ]) {
      final s = seite(tester);
      await s.starte(daten);
      await s.oeffne(_abschliessen);
      expect(find.text(_erledigt), findsNothing, reason: name);
      await s.tippe('Abschließen');
      expect((await s.eckdaten())!.erledigtAm, _tag(2026, 12, 3), reason: name);
      expect(await s.haken(), isEmpty, reason: name);
      await s.beende();
    }
  });

  testWidgets('beim Hausgeld gehört der Haken zum Beschluss, Einsicht gibt es nicht',
      (tester) async {
    final s = seite(tester, _tag(2027, 6, 1));
    await s.starte((db) async {
      final w = await legeZweiWohnungenAn(db);
      await trageAbrechnungEin(
        db, 4,
        wohnung: w.ferienhaus, jahr: 2026, art: 'hausgeld', beschluss: _tag(2027, 5, 20),
      );
    });
    await s.oeffne(_abschliessen, id: 4);
    expect(find.text('Hausgeldabrechnung 2026 · Ferienhaus'), findsOneWidget);
    expect(find.text('Einsicht verlangt am'), findsNothing);
    await s.trage('Abgeschlossen am', '01.05.2027');
    expect(find.text('Liegt vor dem Beschluss am 20.05.2027.'), findsOneWidget);
    await s.trage('Abgeschlossen am', '01.06.2027');
    await s.tippe('Abschließen');
    final h = (await s.haken()).single;
    expect((h.art, h.kennung, h.anlass), ('beschlussPruefen', '4', '2027-05-20'));
    await s.beende();
  });

  testWidgets('Zukunft, leeres Datum und „genommen“ vor „verlangt“ halten auf', (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    await s.oeffne(_abschliessen);
    await s.trage('Abgeschlossen am', '04.12.2026');
    await s.trage('Einsicht verlangt am', '10.11.2026');
    await s.trage('Einsicht genommen am', '09.11.2026');
    await s.tippe('Abschließen');
    expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
    expect(find.text('Liegt vor dem Tag, an dem du sie verlangt hast'), findsOneWidget);
    await s.trage('Abgeschlossen am', '');
    await s.trage('Einsicht verlangt am', '');
    await s.tippe('Abschließen');
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);
    expect(find.text('Liegt vor dem Tag, an dem du sie verlangt hast'), findsNothing);
    expect(s.offen, isTrue);
    expect((await s.eckdaten())!.erledigtAm, isNull);
    // „Genommen“ ohne „verlangt“ ist erlaubt; die Einsicht ändert keine Frist.
    await s.trage('Abgeschlossen am', '03.12.2026');
    await s.tippe('Abschließen');
    final e = (await s.eckdaten())!;
    expect((e.einsichtVerlangtAm, e.einsichtGenommenAm), (null, _tag(2026, 11, 9)));
    expect((await s.haken()).single.anlass, '2027-10-15');
    await s.beende();
  });

  testWidgets('Einwendung: festhalten, ändern, entfernen; der Termin bleibt', (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    await s.oeffne(_einwendung);
    expect(find.text('Einwendung festhalten'), findsOneWidget);
    expect(find.text('Einwendung entfernen'), findsNothing);
    expect(
      find.text('Einwendungen beim Vermieter bis 15.10.2027. $textOhneGewaehr'),
      findsOneWidget,
    );
    await s.trage('Notiz', 'Grundsteuer');
    await s.tippe('Festhalten');
    expect(find.text('Die Einwendung ist festgehalten.'), findsOneWidget);
    var e = (await s.eckdaten())!;
    expect((e.einwendungAm, e.einwendungNotiz, e.erledigtAm),
        (_tag(2026, 12, 3), 'Grundsteuer', null));
    expect(await s.haken(), isEmpty);

    await s.oeffne(_einwendung);
    expect(find.text('Einwendung ändern'), findsOneWidget);
    expect(s.text('Notiz'), 'Grundsteuer');
    await s.tippe('Einwendung entfernen');
    expect(find.text('Einwendung entfernen?'), findsOneWidget);
    expect(find.text('Datum und Notiz der Einwendung gehen verloren.'), findsOneWidget);
    await s.tippe('Abbrechen');
    expect(s.offen, isTrue);
    await s.tippe('Einwendung entfernen');
    await s.tippe('Entfernen');
    expect(s.offen, isFalse);
    e = (await s.eckdaten())!;
    expect((e.einwendungAm, e.einwendungNotiz), (null, null));
    await s.beende();
  });

  testWidgets('die Hinweise folgen dem eingetippten Tag', (tester) async {
    final s = seite(tester, _tag(2028, 1, 10));
    // Frist: Sa, 25.12.2027, der nächste Werktag ist Mo, 27.12.2027.
    await s.starte(_miete(zugang: _tag(2026, 12, 25)));
    await s.oeffne(_einwendung);
    for (final (tag, satz) in [
      ('25.12.2027', 'Einwendungen beim Vermieter bis 25.12.2027. $textOhneGewaehr'),
      ('27.12.2027', textWochenende),
      (
        '28.12.2027',
        'Die Frist ist nach dieser Rechnung abgelaufen. Ausnahmen sind möglich.',
      ),
    ]) {
      await s.trage('Einwendung erhoben am', tag);
      expect(find.text(satz), findsOneWidget, reason: tag);
      expect(tester.takeException(), isNull);
    }
    await s.trage('Einwendung erhoben am', '24.12.2026');
    expect(find.text('Liegt vor dem Zugang am 25.12.2026.'), findsOneWidget);
    await s.beende();
  });

  testWidgets('Einwendung ohne Zugang: die App rechnet keine Frist', (tester) async {
    final s = seite(tester);
    await s.starte(_miete(ohneZugang: true));
    await s.oeffne(_einwendung);
    expect(
      find.text('Ohne „Abrechnung erhalten am“ rechnet die App keine Frist.'),
      findsOneWidget,
    );
    await s.beende();
  });

  testWidgets('„Wieder öffnen“ fragt nur, wenn eine Notiz verloren ginge', (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    await s.oeffne(_abschliessen);
    await s.tippe('Abschließen');
    await s.wiederOeffnen();
    expect(find.text('Prüfung wieder öffnen?'), findsNothing);
    expect((await s.eckdaten())!.erledigtAm, isNull);

    await s.oeffne(_abschliessen);
    await s.trage('Notiz', 'fertig');
    await s.trage('Einsicht verlangt am', '10.11.2026');
    await s.tippe('Abschließen');
    await s.wiederOeffnen();
    expect(
      find.text('Datum und Notiz des Abschlusses gehen verloren. Der Haken am Termin wird '
          'zurückgenommen. Die Angaben zur Einsicht bleiben.'),
      findsOneWidget,
    );
    await s.tippe('Wieder öffnen');
    final e = (await s.eckdaten())!;
    expect((e.erledigtAm, e.erledigtNotiz), (null, null));
    expect(e.einsichtVerlangtAm, _tag(2026, 11, 10));
    expect(await s.haken(), isEmpty);
    await s.beende();
  });

  testWidgets('scheitert das Schreiben, bleibt der Dialog offen, der nächste Versuch gelingt',
      (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    await s.oeffne(_abschliessen);
    await s.trage('Notiz', 'fertig');
    await s.sperre('erledigte_termine');
    await s.tippe('Abschließen');
    expect(s.offen, isTrue);
    expect(find.textContaining(_speicherfehler), findsOneWidget);
    expect((await s.eckdaten())!.erledigtAm, isNull);
    expect(await s.haken(), isEmpty);
    expect(s.text('Notiz'), 'fertig');
    await s.freigeben();
    await s.tippe('Abschließen');
    expect(s.offen, isFalse);
    expect((await s.eckdaten())!.erledigtAm, _tag(2026, 12, 3));

    // Auch „Rückgängig“ meldet, dass es nicht ging.
    await s.sperre('erledigte_termine');
    await s.tippe('Rückgängig');
    expect(find.textContaining(_speicherfehler), findsOneWidget);
    expect((await s.eckdaten())!.erledigtAm, _tag(2026, 12, 3));
    await s.beende();
  });

  testWidgets('ist die Abrechnung inzwischen gelöscht, nimmt „Rückgängig“ nur den Haken weg',
      (tester) async {
    for (final (id, frueher) in [(1, false), (1, true), (3, false), (3, true)]) {
      final fall = 'Abrechnung $id, ${frueher ? 'mit' : 'ohne'} früheren Haken';
      final s = seite(tester);
      await s.starte((db) async {
        await trageAbrechnungEin(
          db, id,
          wohnung: (await db.select(db.objekte).get()).first.id,
          jahr: 2025,
          zugang: _tag(2026, 10, 15),
        );
        // Einer, der zu keiner Abrechnung gehört, bleibt stehen.
        await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
              art: 'einwendungsfrist',
              kennung: const Value('8'),
              anlass: const Value('2027-10-15'),
              erledigtAm: _tag(2026, 11, 2),
              bezeichnung: 'Einwendungsfrist',
              bereich: 'Nebenkosten',
            ));
        if (!frueher) return;
        final nummer = await _alterHaken(db);
        await (db.update(db.erledigteTermine)..where((e) => e.id.equals(nummer)))
            .write(ErledigteTermineCompanion(kennung: Value(id == 1 ? '' : '$id')));
      });
      await s.oeffne(_abschliessen, id: id);
      await s.tippe('Abschließen');
      expect(await s.haken(), hasLength(2), reason: fall);
      await tester.runAsync(() => NebenkostenRepository(s.db).loescheAbrechnung(id));
      await tester.pump();
      expect(await s.haken(), hasLength(2), reason: fall);
      await s.tippe('Rückgängig');
      expect([for (final h in await s.haken()) h.kennung], ['8'], reason: fall);
      expect(find.byType(SnackBar), findsNothing, reason: fall);
      expect(find.text('Prüfung wieder öffnen?'), findsNothing, reason: fall);
      expect(tester.takeException(), isNull);
      await s.beende();
    }
  });

  testWidgets('scheitert „Rückgängig“ nach dem Löschen, steht das als Meldung da',
      (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    await s.oeffne(_abschliessen);
    await s.tippe('Abschließen');
    await tester.runAsync(() => NebenkostenRepository(s.db).loescheAbrechnung(1));
    await s.sperre('erledigte_termine');
    await s.tippe('Rückgängig');
    expect(find.textContaining(_speicherfehler), findsOneWidget);
    expect(await s.haken(), hasLength(1));
    await s.beende();
  });

  for (final (schrift, zusatz) in [(1.0, ''), (1.25, ', auch mit größerer Schrift')]) {
    testWidgets('die Tabulatortaste geht Feld, Infozeichen, Kalender durch, dann das '
        'nächste$zusatz',
        (tester) async {
      final s = seite(tester);
      await s.starte(_miete());
      tester.platformDispatcher.textScaleFactorTestValue = schrift;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await s.oeffne(_einwendung);
      final felder = [
        'Einwendung erhoben am',
        'Notiz',
        'Einsicht verlangt am',
        'Einsicht genommen am',
      ];
      // Das Feld um den Fokus und was darin ihn hat.
      String stelle() {
        final knoten = FocusManager.instance.primaryFocus!.context!;
        final mitte = tester.getCenter(find.byElementPredicate((e) => e == knoten));
        for (final feld in felder) {
          final rahmen = find.ancestor(
            of: find.widgetWithText(TextFormField, feld),
            matching: find.byType(DatumFeld),
          );
          final ganz = rahmen.evaluate().isEmpty
              ? find.widgetWithText(TextFormField, feld)
              : rahmen;
          if (!tester.getRect(ganz).contains(mitte)) continue;
          if (knoten.findAncestorWidgetOfExactType<Infozeichen>() != null) return '$feld: Info';
          if (knoten.findAncestorWidgetOfExactType<EditableText>() != null) return feld;
          return '$feld: Kalender';
        }
        return 'Knopf';
      }

      final folge = <String>[];
      for (var i = 0; i < 11; i++) {
        folge.add(stelle());
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(folge, [
        'Einwendung erhoben am',
        'Einwendung erhoben am: Kalender',
        'Notiz',
        'Einsicht verlangt am',
        'Einsicht verlangt am: Info',
        'Einsicht verlangt am: Kalender',
        'Einsicht genommen am',
        'Einsicht genommen am: Info',
        'Einsicht genommen am: Kalender',
        'Knopf',
        'Knopf',
      ]);
      await s.beende();
    });
  }

  testWidgets('das Infozeichen reagiert auf seiner ganzen Fläche, auch über dem Rahmen',
      (tester) async {
    for (final schrift in [1.0, 1.25]) {
      final s = seite(tester);
      await s.starte(_miete());
      tester.platformDispatcher.textScaleFactorTestValue = schrift;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await s.oeffne(_einwendung);
      expect(find.byType(Infozeichen), findsNWidgets(2));
      for (final zeichen in [find.byType(Infozeichen).first, find.byType(Infozeichen).last]) {
        final flaeche = tester.getRect(zeichen);
        if (schrift == 1) {
          expect(flaeche.width, moreOrLessEquals(24, epsilon: 0.1));
          expect(flaeche.height, moreOrLessEquals(24, epsilon: 0.1));
        }
        for (final dy in [-10.0, -8.0, 0.0, 8.0, 10.0]) {
          final maus = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await maus.addPointer(location: Offset.zero);
          await maus.moveTo(flaeche.center + Offset(0, dy));
          await tester.pumpAndSettle();
          expect(find.text(textEinsicht), findsOneWidget, reason: 'Schrift $schrift, $dy');
          await maus.moveTo(Offset.zero);
          await tester.pumpAndSettle(const Duration(seconds: 1));
          expect(find.text(textEinsicht), findsNothing);
          await maus.removePointer();
        }
      }
      // Bezeichnung und Zeichen stehen nebeneinander, der Abstand der Zeilen bleibt 20.
      final notiz = tester.getRect(find.widgetWithText(TextFormField, 'Notiz'));
      final verlangt = tester.getRect(find.widgetWithText(TextFormField, 'Einsicht verlangt am'));
      expect(verlangt.top - notiz.bottom, 20);
      expect(tester.takeException(), isNull);
      await s.beende();
    }
  });

  testWidgets('ein Doppelklick öffnet einen Dialog', (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    unawaited(zeigePruefungDialog(s.context, s.ref, eckdatenId: 1, vorgang: _abschliessen));
    await s.oeffne(_abschliessen);
    expect(find.byType(PruefungDialog), findsOneWidget);
    // Esc schließt ohne zu speichern.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(s.offen, isFalse);
    expect((await s.eckdaten())!.erledigtAm, isNull);
    await s.beende();
  });

  testWidgets('der Vorgang an der einen lässt die andere Abrechnung in Ruhe', (tester) async {
    final s = seite(tester);
    await s.starte((db) async {
      await _miete()(db);
      await trageAbrechnungEin(
        db, 3,
        wohnung: (await db.select(db.objekte).get()).first.id,
        jahr: 2024,
        zugang: _tag(2026, 3, 2),
      );
      await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(3)))
          .write(const NebenkosteneckdatenCompanion(abrechnungNr: Value(1)));
    });
    final vorher = await s.eckdaten();
    await s.oeffne(_abschliessen, id: 3);
    expect(find.text('Betriebs- und Heizkosten 2024'), findsOneWidget);
    await s.tippe('Abschließen');
    expect(await s.eckdaten(), vorher);
    expect((await s.eckdaten(3))!.erledigtAm, isNotNull);
    expect((await s.haken()).single.kennung, '3');
    await s.beende();
  });

  testWidgets('30 Tage nach der Frist gilt der Termin noch als erledigt, nach 31 nicht mehr',
      (tester) async {
    for (final (stichtag, mitSatz) in [(_tag(2027, 11, 14), true), (_tag(2027, 11, 15), false)]) {
      final s = seite(tester, stichtag);
      await s.starte(_miete());
      await s.oeffne(_abschliessen);
      expect(find.text(_erledigt), mitSatz ? findsOneWidget : findsNothing);
      await s.tippe('Abschließen');
      // Der Haken steht in beiden Fällen im Verlauf.
      expect(await s.haken(), hasLength(1));
      await s.beende();
    }
  });

  testWidgets('Kostenarten ohne Eckdaten: Die erste Zeile entsteht mit dem Vorgang',
      (tester) async {
    for (final vorgang in Pruefvorgang.values) {
      final s = seite(tester);
      await s.starte((db) async {
        await db.delete(db.nebenkosteneckdaten).go();
        await db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
              kostenart: 'Grundsteuer',
              schluessel: 'Direkt / Verbrauch',
            ));
      });
      final knopf = vorgang == _einwendung ? 'Festhalten' : 'Abschließen';
      await s.oeffne(vorgang);
      await s.sperre('nebenkosteneckdaten');
      await s.tippe(knopf);
      expect(find.textContaining(_speicherfehler), findsOneWidget);
      expect(await s.eckdaten(), isNull);
      await s.freigeben();
      await s.tippe(knopf);
      final e = (await s.eckdaten())!;
      expect(vorgang == _einwendung ? e.einwendungAm : e.erledigtAm, _tag(2026, 12, 3));
      await s.beende();
    }
  });

  testWidgets('gibt es die Abrechnung nicht mehr, steht das als Meldung da', (tester) async {
    final s = seite(tester);
    await s.starte(_miete());
    for (final vorgang in Pruefvorgang.values) {
      expect(await s.oeffne(vorgang, id: 7), isFalse);
      expect(find.text('Diese Abrechnung gibt es nicht mehr.'), findsOneWidget);
    }
    await s.beende();
  });

  testWidgets('eine nicht lesbare Abrechnung öffnet nichts und nennt den Grund', (tester) async {
    final s = seite(tester);
    await s.starte((db) async {
      await _miete()(db);
      await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'kaputt'");
    });
    expect(await s.oeffne(_abschliessen), isFalse);
    expect(
      find.textContaining('Die Nebenkostenabrechnung ließ sich nicht lesen. ('),
      findsOneWidget,
    );
    await s.beende();
  });

  testWidgets('langer Name und alle Hinweise passen in 1100 × 700', (tester) async {
    const name = 'Ferienhaus an der Mecklenburgischen Seenplatte mit Bootssteg';
    final s = seite(tester, _tag(2028, 1, 10));
    await s.starte((db) async {
      final w = await legeZweiWohnungenAn(db, name: name);
      await trageAbrechnungEin(
        db, 2,
        wohnung: w.ferienhaus, jahr: 2025, zugang: _tag(2026, 12, 25),
      );
    });
    await s.oeffne(_einwendung, id: 2);
    await s.trage('Einwendung erhoben am', '27.12.2027');
    await s.trage('Notiz', List.filled(12, 'Die Grundsteuer ist doppelt.').join(' '));
    expect(find.textContaining(name), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byType(DatumFeld), findsNWidgets(3));
    final dialog = tester.getRect(find.byType(Dialog));
    expect(dialog.bottom, lessThanOrEqualTo(700));
    expect(tester.getRect(find.text('Festhalten')).bottom, lessThanOrEqualTo(700));
    await s.beende();
  });
}
