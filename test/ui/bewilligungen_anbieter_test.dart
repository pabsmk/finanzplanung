// Die Anbieter der bewilligten Leistungen: Übersicht der Karte, Haken, Termine
// und verdeckte Enden – mit Lesefehlern und nach dem Austausch der Datenbank.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart' show Stand;
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

/// Hält Abfragen auf eine Tabelle zurück, bis der Test sie freigibt – so
/// liefert ein Strom der neuen Datenbank später als die übrigen.
class _Schleuse extends QueryInterceptor {
  final _gesperrt = <String, Completer<void>>{};

  void sperre(String tabelle) => _gesperrt[tabelle] = Completer<void>();

  void gibFrei(String tabelle) => _gesperrt.remove(tabelle)?.complete();

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    for (final MapEntry(key: tabelle, value: tor) in _gesperrt.entries.toList()) {
      if (RegExp('FROM "?$tabelle"?\\b').hasMatch(statement)) await tor.future;
    }
    return executor.runSelect(statement, args);
  }
}

void main() {
  // Beim Austausch stehen zwei Datenbanken nebeneinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
  final stichtag = tag(2027, 6, 15);

  late AppDatenbank db;
  ProviderContainer? container;

  AppDatenbank datenbank([QueryInterceptor? abfangen]) {
    final roh = NativeDatabase.memory();
    return AppDatenbank(
      abfangen == null ? roh : roh.interceptWith(abfangen),
      uhr: () => DateTime(2027, 6, 15, 8),
    );
  }

  setUp(() => db = datenbank());
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  void starte({List<Override> dazu = const []}) {
    container?.dispose();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
        ...dazu,
      ],
    );
  }

  Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T) passt) {
    final fertig = Completer<T>();
    final abo = container!.listen<T>(anbieter, (_, neu) {
      if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter, [bool Function(T)? passt]) async =>
      (await sobald(anbieter, (AsyncValue<T> w) {
        return w.hasValue && !w.isLoading && (passt == null || passt(w.requireValue));
      }))
          .requireValue;

  Future<Bewilligungsuebersicht> uebersicht({List<Override> dazu = const []}) {
    starte(dazu: dazu);
    return wert(bewilligungsuebersichtProvider);
  }

  Future<int> einnahme({
    double betrag = 180,
    String intervall = 'monatlich',
    DateTime? beginn,
    DateTime? ende,
    AppDatenbank? in_,
  }) {
    final ziel = in_ ?? db;
    return ziel.into(ziel.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: 'Wohngeld Einnahme',
          kategorie: 'Kindergeld & Zuschüsse',
          betrag: betrag,
          intervall: intervall,
          beginn: Value(beginn),
          ende: Value(ende),
        ));
  }

  Future<int> bescheid({
    String art = 'wohngeld',
    DateTime? von,
    DateTime? bis,
    double? betrag = 180,
    int? einnahmeId,
    AppDatenbank? in_,
  }) {
    final ziel = in_ ?? db;
    return ziel.into(ziel.bewilligungen).insert(BewilligungenCompanion.insert(
          art: art,
          von: Value(von ?? tag(2027, 1, 1)),
          bis: Value(bis ?? tag(2027, 12, 31)),
          betragMonat: Value(betrag),
          einnahmeId: Value(einnahmeId),
        ));
  }

  Future<int> antrag(DateTime am) => db.into(db.bewilligungen).insert(
      BewilligungenCompanion.insert(art: 'wohngeld', beantragtAm: Value(am)));

  Future<void> haken(
    int id, {
    DateTime? bis,
    Terminart art = Terminart.weiterantrag,
    AppDatenbank? in_,
  }) {
    final ziel = in_ ?? db;
    return ziel.into(ziel.erledigteTermine).insert(ErledigteTermineCompanion.insert(
          art: art.name,
          kennung: Value('$id'),
          anlass: Value(anlassText(bis ?? tag(2027, 12, 31))),
          erledigtAm: tag(2027, 6, 1),
          bezeichnung: 'Weiterantrag',
          bereich: 'Zuschüsse',
        ));
  }

  /// Die Hinweise einer Zeile mit gewöhnlichem Leerzeichen vor dem „€“.
  List<String> hinweise(Bewilligungszeile z) =>
      [for (final satz in z.hinweise) satz.replaceAll('\u00A0', ' ')];

  Matcher heisst(String name) => isA<Einnahmename>().having((e) => e.name, 'name', name);

  group('Übersicht', () {
    test('leer', () async {
      final u = await uebersicht();
      expect(u.zeilen, isEmpty);
      expect(u.einnahmefehler, isNull);
    });

    test('mit Einnahme, die passt, abweicht, fehlt oder nicht gewählt ist', () async {
      final passt = await einnahme(betrag: 2160, intervall: 'jährlich');
      final zuWenig = await einnahme(ende: tag(2027, 10, 31));
      final a = await bescheid(einnahmeId: passt);
      final b = await bescheid(betrag: 210, einnahmeId: zuWenig);
      final c = await bescheid(einnahmeId: 99);
      final d = await bescheid();
      final u = await uebersicht();
      expect([for (final z in u.zeilen) z.bewilligung.id], [a, b, c, d]);
      expect([for (final z in u.zeilen) z.lage], everyElement(Bewilligungslage.laeuft));
      expect(u.zeilen[0].einnahme, heisst('Wohngeld Einnahme'));
      expect(u.zeilen[0].hinweise, isEmpty);
      expect(hinweise(u.zeilen[1]), [
        'Bewilligt sind 210,00 € im Monat, in den Einnahmen stehen 180,00 €.',
        'Die Einnahme endet schon am 31.10.2027, bewilligt ist bis 31.12.2027.',
      ]);
      expect(u.zeilen[2].einnahme, isA<EinnahmeWeg>());
      expect(u.zeilen[2].hinweise, isEmpty);
      expect(u.zeilen[3].einnahme, isA<KeineEinnahme>());
      expect(u.einnahmefehler, isNull);
    });

    test('künftig zählt der Betrag am ersten Tag', () async {
      final e = await einnahme();
      await db.into(db.einnahmenstaende).insert(EinnahmenstaendeCompanion.insert(
            einnahmeId: e,
            gueltigAb: tag(2027, 7, 1),
            betrag: 200,
          ));
      await bescheid(von: tag(2027, 7, 1), betrag: 210, einnahmeId: e);
      expect(hinweise((await uebersicht()).zeilen.single), [
        'Bewilligt sind ab 01.07.2027 210,00 € im Monat, in den Einnahmen stehen dann 200,00 €.',
      ]);
    });

    test('kein Betragsvergleich bei unbekanntem Intervall und vor dem Beginn', () async {
      await bescheid(betrag: 210, einnahmeId: await einnahme(intervall: 'ab und zu'));
      await bescheid(betrag: 210, einnahmeId: await einnahme(beginn: tag(2027, 8, 1)));
      expect([for (final z in (await uebersicht()).zeilen) hinweise(z)], [
        <String>[],
        ['Die Einnahme beginnt erst am 01.08.2027, bewilligt ist ab 01.01.2027.'],
      ]);
    });

    test('mehrere Bescheide zu einer Einnahme: der gemeinsame Satz nur an der ersten Zeile',
        () async {
      final e = await einnahme();
      final spaet = await bescheid(einnahmeId: e);
      final frueh = await bescheid(bis: tag(2027, 9, 30), betrag: 90, einnahmeId: e);
      // Unbekanntes und Abgelaufenes zählt nicht mit.
      await bescheid(art: 'bafoeg', betrag: 1000, einnahmeId: e);
      await bescheid(
          von: tag(2026, 1, 1), bis: tag(2026, 12, 31), betrag: 500, einnahmeId: e);
      final u = await uebersicht();
      expect([for (final z in u.zeilen.take(2)) z.bewilligung.id], [frueh, spaet]);
      expect([for (final z in u.zeilen) hinweise(z)], [
        ['Zusammen bewilligt sind 270,00 € im Monat, in den Einnahmen stehen 180,00 €.'],
        <String>[],
        <String>[],
        <String>[],
      ]);
    });

    test('zusammen passende Beträge und ein fehlender Betrag: kein Satz', () async {
      final e = await einnahme(betrag: 200);
      await bescheid(betrag: 100, einnahmeId: e);
      await bescheid(betrag: 100, einnahmeId: e);
      final f = await einnahme();
      await bescheid(betrag: 210, einnahmeId: f);
      await bescheid(betrag: null, einnahmeId: f);
      expect([for (final z in (await uebersicht()).zeilen) z.hinweise], everyElement(isEmpty));
    });

    test('Folgebescheid, neuer Antrag, Haken und Frühere', () async {
      final e = await einnahme(ende: tag(2028, 6, 30));
      final alt = await bescheid(
          von: tag(2026, 6, 1), bis: tag(2027, 5, 31), einnahmeId: e);
      final neu = await bescheid(von: tag(2027, 6, 1), bis: tag(2028, 5, 31), einnahmeId: e);
      final kiz = await bescheid(art: 'kinderzuschlag', bis: tag(2027, 6, 30));
      final kizAntrag = await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
            art: 'kinderzuschlag',
            beantragtAm: Value(tag(2027, 6, 10)),
          ));
      final alter = await antrag(tag(2026, 6, 14));
      await haken(kiz, bis: tag(2027, 6, 30));

      final jeId = {
        for (final z in (await uebersicht()).zeilen) z.bewilligung.id: z,
      };
      expect((jeId[alt]!.folgebescheid, jeId[alt]!.frueher), (true, true));
      expect((jeId[neu]!.folgebescheid, jeId[neu]!.frueher), (false, false));
      expect((jeId[kiz]!.abgehakt, jeId[kiz]!.neuerAntrag), (true, tag(2027, 6, 10)));
      expect(jeId[kizAntrag]!.frueher, isFalse);
      expect(jeId[alter]!.frueher, isTrue);
      expect([for (final z in jeId.values) z.folgebescheidUnklar], everyElement(isFalse));
    });

    test('mit Folgebescheid darf die Einnahme weiterlaufen', () async {
      final e = await einnahme(ende: tag(2028, 6, 30));
      final alt = await bescheid(einnahmeId: e);
      const satz = 'Die Einnahme ist bis 30.06.2028 eingetragen, bewilligt ist bis 31.12.2027.';
      expect((await uebersicht()).zeilen.single.hinweise, [satz]);
      await bescheid(von: tag(2028, 1, 1), bis: tag(2028, 6, 30), einnahmeId: e);
      final zeile = (await uebersicht()).zeilen.firstWhere((z) => z.bewilligung.id == alt);
      expect(zeile.hinweise, isEmpty);
    });

    test('unklarer Folgebescheid', () async {
      final a = await bescheid();
      final b = await bescheid();
      await bescheid(von: tag(2028, 1, 1), bis: tag(2028, 12, 31));
      await haken(b);
      final jeId = {for (final z in (await uebersicht()).zeilen) z.bewilligung.id: z};
      expect((jeId[a]!.folgebescheid, jeId[a]!.folgebescheidUnklar), (false, true));
      expect((jeId[b]!.folgebescheid, jeId[b]!.folgebescheidUnklar), (true, true));
    });
  });

  group('Übersicht, Verknüpfungen', () {
    test('laufend und künftig zu einer Einnahme: jeder Vergleichstag hat seinen Satz', () async {
      final e = await einnahme();
      await bescheid(betrag: 200, einnahmeId: e);
      await bescheid(
          von: tag(2028, 1, 1), bis: tag(2028, 12, 31), betrag: 210, einnahmeId: e);
      expect([for (final z in (await uebersicht()).zeilen) hinweise(z)], [
        ['Bewilligt sind 200,00 € im Monat, in den Einnahmen stehen 180,00 €.'],
        [
          'Bewilligt sind ab 01.01.2028 210,00 € im Monat, '
              'in den Einnahmen stehen dann 180,00 €.',
        ],
      ]);
    });

    test('auch ein unklarer Folgebescheid erklärt, dass die Einnahme weiterläuft', () async {
      final e = await einnahme(ende: tag(2028, 6, 30));
      final a = await bescheid(betrag: 90, einnahmeId: e);
      final b = await bescheid(betrag: 90, einnahmeId: e);
      const satz = 'Die Einnahme ist bis 30.06.2028 eingetragen, bewilligt ist bis 31.12.2027.';
      expect([for (final z in (await uebersicht()).zeilen) z.hinweise], everyElement([satz]));

      await bescheid(von: tag(2028, 1, 1), bis: tag(2028, 6, 30), einnahmeId: e);
      final u = await uebersicht();
      final jeId = {for (final z in u.zeilen) z.bewilligung.id: z};
      expect((jeId[a]!.folgebescheid, jeId[a]!.folgebescheidUnklar), (true, true));
      expect((jeId[b]!.folgebescheid, jeId[b]!.folgebescheidUnklar), (false, true));
      expect([for (final z in u.zeilen) z.hinweise], everyElement(isEmpty));
    });

    test('der Haken entscheidet mit, an welcher Zeile der neue Antrag steht', () async {
      final ende = tag(2027, 6, 30);
      final a = await bescheid(von: tag(2026, 7, 1), bis: ende);
      final b = await bescheid(von: tag(2026, 7, 1), bis: ende);
      // Er nennt einen anderen Antrag und erledigt den vom 01.06. nicht.
      await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
            art: 'wohngeld',
            von: Value(tag(2027, 7, 1)),
            bis: Value(tag(2028, 6, 30)),
            beantragtAm: Value(tag(2027, 5, 2)),
          ));
      final am = tag(2027, 6, 1);
      await antrag(am);
      Future<(DateTime?, DateTime?)> neue() async {
        final jeId = {for (final z in (await uebersicht()).zeilen) z.bewilligung.id: z};
        return (jeId[a]!.neuerAntrag, jeId[b]!.neuerAntrag);
      }

      expect(await neue(), (null, am));
      await haken(b, bis: ende);
      expect(await neue(), (am, null));
    });

    test('im selben Container folgt sie Haken, Einnahme, Bescheid und Tageswechsel', () async {
      final e = await einnahme();
      final id = await bescheid(betrag: 210, einnahmeId: e);
      var jetzt = DateTime(2027, 12, 31, 9);
      container = ProviderContainer(retry: (_, _) => null, overrides: [
        datenbankProvider.overrideWithValue(db),
        uhrProvider.overrideWithValue(() => jetzt),
      ]);
      final abo = container!.listen(bewilligungsuebersichtProvider, (_, _) {});
      addTearDown(abo.close);
      Future<Bewilligungszeile> zeile(bool Function(Bewilligungszeile) passt) async =>
          (await wert(bewilligungsuebersichtProvider, (u) => passt(u.zeilen.first)))
              .zeilen
              .first;

      final anfangs = await zeile((_) => true);
      expect((anfangs.abgehakt, anfangs.lage), (false, Bewilligungslage.laeuft));
      expect(anfangs.hinweise, hasLength(1));

      final termine = ErledigteTermineRepository(db);
      final schluessel =
          (art: Terminart.weiterantrag, kennung: '$id', anlass: anlassText(tag(2027, 12, 31)));
      await termine.abhaken(
        schluessel: schluessel,
        erledigtAm: tag(2027, 12, 31),
        bezeichnung: 'Weiterantrag',
        bereich: 'Zuschüsse',
      );
      await zeile((z) => z.abgehakt);
      await termine.zuruecknehmenSchluessel(schluessel);
      await zeile((z) => !z.abgehakt);

      jetzt = DateTime(2028, 1, 1, 9);
      container!.invalidate(stichtagProvider);
      final danach = await zeile((_) => true);
      expect(danach.lage, Bewilligungslage.abgelaufen);
      expect(danach.hinweise, isEmpty);

      await (db.update(db.bewilligungen)..where((b) => b.id.equals(id)))
          .write(BewilligungenCompanion(bis: Value(tag(2028, 12, 31))));
      expect((await zeile((z) => z.lage == Bewilligungslage.laeuft)).hinweise, hasLength(1));

      await (db.delete(db.einnahmen)..where((x) => x.id.equals(e))).go();
      expect((await zeile((z) => z.einnahme is EinnahmeWeg)).hinweise, isEmpty);
    });
  });

  group('Lesefehler', () {
    /// Die drei Quellen des Vergleichs, jede einzeln durch [strom] ersetzt.
    Map<String, Override> einnahmequellen(Stream<T> Function<T>() strom) => {
          'Zeilen': postenzeilenProvider(Postenart.einnahme)
              .overrideWith((ref) => strom<List<Posten>>()),
          'Beträge': betragsstaendeProvider(Postenart.einnahme)
              .overrideWith((ref) => strom<Map<int, List<Stand<double>>>>()),
          'Intervalle': intervalleProvider.overrideWith((ref) => strom<Map<String, int>>()),
        };
    Stream<T> kaputt<T>() => Stream.error(StateError('Einnahmen kaputt'));
    Stream<T> haengt<T>() => Stream.fromFuture(Completer<T>().future);
    Override kaputteHaken() =>
        erledigteTermineProvider.overrideWith((ref) => Stream.error(StateError('Haken kaputt')));

    test('der Einnahmen: Daten ohne Vergleich', () async {
      final e = await einnahme();
      await bescheid(betrag: 210, einnahmeId: e);
      await bescheid();
      for (final MapEntry(key: quelle, value: dazu) in einnahmequellen(kaputt).entries) {
        final u = await uebersicht(dazu: [dazu]);
        expect('${u.einnahmefehler}', contains('Einnahmen kaputt'), reason: quelle);
        expect(u.zeilen[0].einnahme, isA<EinnahmeUnbekannt>(), reason: quelle);
        expect(u.zeilen[1].einnahme, isA<KeineEinnahme>(), reason: quelle);
        expect([for (final z in u.zeilen) z.hinweise], everyElement(isEmpty), reason: quelle);
      }
    });

    test('der Bewilligungen: überall ein Fehler', () async {
      starte(dazu: [
        bewilligungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      Future<void> scheitert<T>(ProviderListenable<AsyncValue<T>> anbieter) async {
        final w = await sobald(anbieter, (AsyncValue<T> w) => w.hasError);
        expect('${w.error}', contains('kaputt'));
      }

      await scheitert(bewilligungsuebersichtProvider);
      await scheitert(abgehakteWeiterantraegeProvider);
      await scheitert(weiterantraegeProvider);
      await scheitert(verdeckteEinnahmeEndenProvider);
    });

    test('der Haken: die Karte rechnet wie ohne, die Termine melden den Fehler', () async {
      final id = await bescheid();
      await haken(id);
      expect((await uebersicht()).zeilen.single.abgehakt, isTrue);
      expect((await uebersicht(dazu: [kaputteHaken()])).zeilen.single.abgehakt, isFalse);
      expect((await sobald(weiterantraegeProvider, (w) => w.hasError)).hasValue, isFalse);
      expect((await sobald(verdeckteEinnahmeEndenProvider, (w) => w.hasError)).hasValue, isFalse);
    });

    test('solange eine Quelle noch nie geladen hat, lädt die Übersicht', () async {
      await bescheid();
      final quellen = {
        ...einnahmequellen(haengt),
        'Haken': erledigteTermineProvider
            .overrideWith((ref) => haengt<List<ErledigterTerminZeile>>()),
        'Bewilligungen': bewilligungenProvider.overrideWith((ref) => haengt<List<Bewilligung>>()),
      };
      for (final MapEntry(key: quelle, value: dazu) in quellen.entries) {
        starte(dazu: [dazu]);
        final abo = container!.listen(bewilligungsuebersichtProvider, (_, _) {});
        // Alles, was nicht hängt, hat danach geliefert.
        if (quelle != 'Bewilligungen') await wert(bewilligungenProvider);
        if (quelle != 'Haken') await wert(erledigteTermineProvider);
        if (quelle != 'Zeilen') await wert(postenzeilenProvider(Postenart.einnahme));
        if (quelle != 'Beträge') await wert(betragsstaendeProvider(Postenart.einnahme));
        if (quelle != 'Intervalle') await wert(intervalleProvider);
        await pumpEventQueue();
        expect(abo.read(), isA<AsyncLoading<Bewilligungsuebersicht>>(), reason: quelle);
        expect(abo.read().hasValue, isFalse, reason: quelle);
        abo.close();
      }
    });
  });

  group('Haken und Termine', () {
    test('nur der Haken dieser Art zum jetzigen Ende zählt; er lässt sich zurücknehmen', () async {
      final a = await bescheid(einnahmeId: 11);
      final b = await bescheid(bis: tag(2027, 9, 30));
      await haken(a);
      await haken(b);
      await haken(b, bis: tag(2027, 9, 30), art: Terminart.eigener);
      starte();
      final abo = container!.listen(abgehakteWeiterantraegeProvider, (_, _) {});
      addTearDown(abo.close);
      expect(await wert(abgehakteWeiterantraegeProvider), {a});
      // Auch abgehakt stehen Termin und verdecktes Ende hier noch.
      expect([for (final w in await wert(weiterantraegeProvider)) w.bewilligungId], [a, b]);
      expect(await wert(verdeckteEinnahmeEndenProvider),
          {(einnahmeId: 11, ende: tag(2027, 12, 31))});

      await (db.delete(db.erledigteTermine)..where((e) => e.kennung.equals('$a'))).go();
      expect(await wert(abgehakteWeiterantraegeProvider, (w) => w.isEmpty), isEmpty);
    });

    test('ein Haken verschiebt die Zuordnung des Folgebescheids', () async {
      final a = await bescheid();
      final b = await bescheid();
      final neu = await bescheid(von: tag(2028, 1, 1), bis: tag(2028, 12, 31));
      starte();
      final abo = container!.listen(weiterantraegeProvider, (_, _) {});
      addTearDown(abo.close);
      List<int> nummern(List<Weiterantrag> w) => [for (final x in w) x.bewilligungId];
      expect(nummern(await wert(weiterantraegeProvider)), [b, neu]);
      await haken(b);
      expect(
        nummern(await wert(weiterantraegeProvider, (w) => w.first.bewilligungId == a)),
        [a, neu],
      );
    });

    test('ein Haken verschiebt auch, welches Ende einer Einnahme verdeckt ist', () async {
      final a = await bescheid(einnahmeId: 11);
      final b = await bescheid(einnahmeId: 12);
      await bescheid(von: tag(2028, 1, 1), bis: tag(2028, 12, 31));
      starte();
      final abo = container!.listen(verdeckteEinnahmeEndenProvider, (_, _) {});
      addTearDown(abo.close);
      final ende = tag(2027, 12, 31);
      expect(await wert(verdeckteEinnahmeEndenProvider), {(einnahmeId: 12, ende: ende)});
      await haken(b);
      expect(await wert(abgehakteWeiterantraegeProvider, (w) => w.isNotEmpty), {b});
      expect(await wert(verdeckteEinnahmeEndenProvider), {(einnahmeId: 11, ende: ende)});
      await db.delete(db.erledigteTermine).go();
      await haken(a);
      expect(await wert(abgehakteWeiterantraegeProvider, (w) => w.contains(a)), {a});
      expect(await wert(verdeckteEinnahmeEndenProvider), {(einnahmeId: 12, ende: ende)});
    });

    test('Termine folgen Datenbank und Stichtag', () async {
      final id = await bescheid(bis: tag(2027, 6, 30));
      var jetzt = DateTime(2027, 5, 1, 9);
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        uhrProvider.overrideWithValue(() => jetzt),
      ]);
      final abo = container!.listen(weiterantraegeProvider, (_, _) {});
      addTearDown(abo.close);
      expect((await wert(weiterantraegeProvider)).single.tag, tag(2027, 5, 1));

      jetzt = DateTime(2027, 5, 2, 9);
      container!.invalidate(stichtagProvider);
      expect((await wert(weiterantraegeProvider)).single.tag, tag(2027, 6, 30));

      await (db.update(db.bewilligungen)..where((b) => b.id.equals(id)))
          .write(BewilligungenCompanion(bis: Value(tag(2027, 9, 30))));
      final neu = await wert(weiterantraegeProvider, (w) => w.single.bis == tag(2027, 9, 30));
      expect(neu.single.tag, tag(2027, 8, 1));
    });
  });

  group('nach dem Austausch der Datenbank kein alter Wert', () {
    // Je Tabelle, die in der neuen Datenbank zuletzt liefert.
    for (final tabelle in [
      'bewilligungen',
      'einnahmen',
      'einnahmenstaende',
      'intervalle',
      'erledigte_termine',
    ]) {
      test('$tabelle liefert zuletzt', () async {
        await bescheid(betrag: 210, einnahmeId: await einnahme());
        await haken(1);
        final schleuse = _Schleuse();
        final neu = datenbank(schleuse);
        addTearDown(neu.close);
        await bescheid(
            betrag: 300, einnahmeId: await einnahme(betrag: 250, in_: neu), in_: neu);
        schleuse.sperre(tabelle);

        var aktuell = db;
        container = ProviderContainer(retry: (_, _) => null, overrides: [
          datenbankProvider.overrideWith((ref) => aktuell),
          stichtagProvider.overrideWithValue(stichtag),
        ]);
        // Vor dem Schließen der neuen Datenbank muss der Container weg sein.
        addTearDown(() {
          container?.dispose();
          container = null;
        });
        const altSatz = 'Bewilligt sind 210,00 € im Monat, in den Einnahmen stehen 180,00 €.';
        const neuSatz = 'Bewilligt sind 300,00 € im Monat, in den Einnahmen stehen 250,00 €.';
        final gesehen = <(bool, String)>[];
        final termine = <AsyncValue<List<Weiterantrag>>>[];
        container!.listen(bewilligungsuebersichtProvider, (_, w) {
          if (!w.hasValue || w.isLoading) return;
          final z = w.requireValue.zeilen.single;
          gesehen.add((z.abgehakt, hinweise(z).join()));
        });
        container!.listen(weiterantraegeProvider, (_, w) => termine.add(w));
        await wert(bewilligungsuebersichtProvider);
        await wert(weiterantraegeProvider);
        expect(gesehen.last, (true, altSatz));
        gesehen.clear();
        termine.clear();

        aktuell = neu;
        container!.invalidate(datenbankProvider);
        await pumpEventQueue(times: 50);
        final wartend = container!.read(bewilligungsuebersichtProvider);
        expect(wartend.isLoading, isTrue);
        expect(wartend.hasValue, isFalse);
        expect(gesehen, isEmpty);
        if (tabelle == 'bewilligungen' || tabelle == 'erledigte_termine') {
          expect(termine.where((w) => w.hasValue && !w.isLoading), isEmpty);
        }

        schleuse.gibFrei(tabelle);
        await wert(bewilligungsuebersichtProvider);
        expect(gesehen, isNotEmpty);
        expect(gesehen, everyElement((false, neuSatz)));
      });
    }

    // War eine Tabelle vorher unlesbar, rechnet die Übersicht ohne sie, bis die
    // neue Datenbank liefert – mit den neuen Bewilligungen, nie mit den alten.
    for (final (tabelle, spalte) in [
      ('einnahmen', 'beginn'),
      ('erledigte_termine', 'erledigt_am'),
    ]) {
      test('$tabelle war vorher unlesbar und liefert zuletzt', () async {
        await bescheid(betrag: 210, einnahmeId: await einnahme());
        await haken(1);
        await db.customStatement("UPDATE $tabelle SET $spalte = 'kaputt'");
        final schleuse = _Schleuse();
        final neu = datenbank(schleuse);
        addTearDown(neu.close);
        final e = await einnahme(betrag: 250, in_: neu);
        await bescheid(betrag: 300, einnahmeId: e, in_: neu);
        await haken(1, in_: neu);
        schleuse.sperre(tabelle);

        var aktuell = db;
        container = ProviderContainer(retry: (_, _) => null, overrides: [
          datenbankProvider.overrideWith((ref) => aktuell),
          stichtagProvider.overrideWithValue(stichtag),
        ]);
        addTearDown(() {
          container?.dispose();
          container = null;
        });
        final gesehen = <(double?, bool, bool, int)>[];
        container!.listen(bewilligungsuebersichtProvider, (_, w) {
          if (!w.hasValue || w.isLoading) return;
          final u = w.requireValue;
          final z = u.zeilen.single;
          gesehen.add((
            z.bewilligung.betragMonat,
            z.abgehakt,
            u.einnahmefehler != null,
            z.hinweise.length,
          ));
        });
        await wert(bewilligungsuebersichtProvider);
        final ohneEinnahmen = tabelle == 'einnahmen';
        expect(gesehen.last, (210, ohneEinnahmen, ohneEinnahmen, ohneEinnahmen ? 0 : 1));
        gesehen.clear();

        aktuell = neu;
        container!.invalidate(datenbankProvider);
        await wert(bewilligungsuebersichtProvider,
            (u) => u.zeilen.single.bewilligung.betragMonat == 300);
        await pumpEventQueue(times: 50);
        expect(gesehen, isNotEmpty);
        expect(gesehen,
            everyElement((300, ohneEinnahmen, ohneEinnahmen, ohneEinnahmen ? 0 : 1)));

        schleuse.gibFrei(tabelle);
        await wert(bewilligungsuebersichtProvider,
            (u) => u.einnahmefehler == null && u.zeilen.single.abgehakt);
        expect(gesehen.last, (300, true, false, 1));
      });
    }
  });
}
