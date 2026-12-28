import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenbegriffe.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../data/erste_wohnung.dart';
import 'steuerumgebung.dart';

void main() {
  Wohnung w(int id, {bool haupt = false, bool beendet = false, int? position}) => Wohnung(
        id: id,
        name: 'Wohnung $id',
        position: position ?? id,
        hauptsaechlich: haupt,
        beendetAm: beendet ? tag(2026, 1, 1) : null,
      );

  group('welche Wohnung das Modul zeigt', () {
    final alle = [w(1), w(2, haupt: true), w(3, beendet: true)];
    int? gewaehlt(String gemerkt, {String? jetzt, List<Wohnung>? von}) =>
        gewaehlteWohnung(von ?? alle, gemerkt: gemerkt, jetzt: jetzt)?.id;

    test('gemerkt: eine laufende, „Alle“ oder die Vorauswahl', () {
      expect(gewaehlt('1'), 1);
      expect(gewaehlt('alle'), null);
      for (final text in ['', 'abc', '99', '3', ' 1']) {
        expect(gewaehlt(text), 2, reason: '„$text“');
      }
      expect(gewaehlt('', von: [w(5, position: 9), w(6)]), 6);
      expect(gewaehlt('', von: [w(1, beendet: true), w(2, beendet: true)]), null);
    });

    test('seit dem Start: auch eine beendete, eine gelöschte zeigt „Alle“', () {
      expect(gewaehlt('1', jetzt: '3'), 3);
      expect(gewaehlt('1', jetzt: 'alle'), null);
      expect(gewaehlt('1', jetzt: '99'), null);
    });

    test('bei nur einer Wohnung wird nie gefiltert', () {
      for (final text in ['1', '99', 'alle', '']) {
        expect(gewaehlt(text, jetzt: text, von: [w(1, haupt: true)]), null);
      }
      expect(gewaehlt('1', von: []), null);
    });
  });

  test('wozu Neues gehört', () {
    int? vorgabe(List<Wohnung> alle, [Wohnung? gewaehlt]) =>
        Wohnungswahl(alle: alle, gewaehlt: gewaehlt).vorgabeId;
    final beendet = w(3, beendet: true);
    final alle = [w(1), w(2, haupt: true), beendet];
    expect(vorgabe(alle, alle.first), 1);
    expect(vorgabe(alle), 2);
    expect(vorgabe(alle, beendet), 2);
    expect(vorgabe([w(1), beendet]), 1);
    expect(vorgabe([beendet]), 3);
    expect(vorgabe([]), null);
    expect(Wohnungswahl(alle: alle).laufende.map((w) => w.id), [1, 2]);
  });

  test('der Name erscheint erst ab der zweiten Wohnung, auch der einer beendeten', () {
    final eine = Wohnungswahl(alle: [w(1)]);
    expect((eine.mehrere, eine.nameFuer(1)), (false, null));
    final zwei = Wohnungswahl(alle: [w(1), w(2, beendet: true)], gewaehlt: w(1));
    expect((zwei.mehrere, zwei.nameFuer(2), zwei.nameFuer(99), zwei.nameFuer(null)),
        (true, 'Wohnung 2', null, null));
    expect([for (final id in [1, 2, null]) zwei.zeigt(id)], [true, false, false]);
    expect([for (final id in [1, 99, null]) eine.zeigt(id)], [true, true, true]);
  });

  group('mit Datenbank', () {
    late Steuerumgebung u;
    late int erste;
    late int zweite;

    setUp(() async {
      u = Steuerumgebung();
      await u.vorbereiten();
      u.starte();
      erste = await ersteWohnung(u.db);
      zweite = await u.container.read(wohnungenRepositoryProvider).anlegen(
            const Wohnungseingabe(name: 'Ferienhaus', nutzung: Wohnform.eigenheim),
          );
    });
    tearDown(() => u.schliesse());

    /// Was gilt, wenn alles Geschriebene angekommen ist.
    Future<T> danach<T>(ProviderListenable<AsyncValue<T>> anbieter) async {
      final abo = u.container.listen(anbieter, (_, _) {});
      await u.wert(anbieter);
      await pumpEventQueue();
      final wert = await u.wert(anbieter);
      abo.close();
      return wert;
    }

    Future<int?> gezeigt() async => (await danach(wohnungswahlProvider)).gewaehlt?.id;
    Future<String?> gemerkt() async =>
        (await u.einstellungen().first)[Einstellung.zaehlerObjekt.schluessel];
    Wohnungsspeicher speicher() => u.container.read(wohnungsspeicherProvider.notifier);

    test('eine Wahl übersteht den Neustart, ein Sprung nicht', () async {
      expect(await gezeigt(), erste);
      await speicher().waehle(zweite);
      expect((await gezeigt(), await gemerkt()), (zweite, '$zweite'));

      speicher().zeige(null);
      expect((await gezeigt(), await gemerkt()), (null, '$zweite'));
      speicher().vergiss();
      expect(await gezeigt(), zweite);
      speicher().zeige(erste);
      expect((await gezeigt(), await gemerkt()), (erste, '$zweite'));

      u.starte();
      expect(await gezeigt(), zweite);
      await speicher().waehle(null);
      u.starte();
      expect((await gezeigt(), await gemerkt()), (null, 'alle'));
    });

    test('scheitert das Merken, gilt die Wahl trotzdem', () async {
      await u.db.customStatement('CREATE TRIGGER i BEFORE INSERT ON einstellungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await u.db.customStatement('CREATE TRIGGER a BEFORE UPDATE ON einstellungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
          speicher().waehle(zweite), throwsA(predicate((e) => '$e'.contains('gestört'))));
      expect(await gezeigt(), zweite);
    });

    test('die Verweise folgen den Einträgen', () async {
      expect((await danach(wohnungsverweiseProvider))[erste]?.leer ?? true, true);
      await u.db.into(u.db.zaehler).insert(ZaehlerCompanion.insert(
          name: 'Strom', medium: 'Strom', objektId: Value(zweite)));
      final verweise = await danach(wohnungsverweiseProvider);
      expect((verweise[zweite]?.text, verweise[erste]?.leer ?? true), ('1 Zähler', true));
    });

    test('sind die Wohnungen nicht lesbar, bleibt alles ungefiltert', () async {
      u.starte(dazu: [
        wohnungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      await u.fehler(wohnungenProvider);
      final wahl = await u.sobald(
          wohnungswahlProvider, (AsyncValue<Wohnungswahl> w) => w.value?.fehler != null);
      final wert = wahl.requireValue;
      expect((wert.gewaehlt, wert.vorgabeId, wert.kannZuordnen, wert.zeigt(99), wahl.hasError),
          (null, null, false, true, false));
    });

    test('ohne lesbare Einstellungen gilt die Vorauswahl', () async {
      await speicher().waehle(zweite);
      u.starte(dazu: [
        einstellungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      await u.fehler(einstellungenProvider);
      expect(await gezeigt(), erste);
    });

    test('eine andere Datenbank vergisst die Wahl seit dem Start', () async {
      // Zwei Datenbanken zugleich sind hier gewollt.
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);
      final andere = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
      final container = ProviderContainer(overrides: [datenbankProvider.overrideWithValue(u.db)]);
      container.listen(wohnungsspeicherProvider, (_, _) {});
      container.read(wohnungsspeicherProvider.notifier).zeige(zweite);
      expect(container.read(wohnungsspeicherProvider), '$zweite');
      container.updateOverrides([datenbankProvider.overrideWithValue(andere)]);
      expect(container.read(wohnungsspeicherProvider), null);
      container.dispose();
      await andere.close();
    });

    test('solange die Einstellungen neu laden, gilt die Vorauswahl', () async {
      await speicher().waehle(zweite);
      var frei = Completer<void>()..complete();
      u.starte(dazu: [
        einstellungenProvider
            .overrideWith((ref) => zurueckgehalten(u.einstellungen(), frei.future)),
      ]);
      u.container.listen(wohnungswahlProvider, (_, _) {});
      expect(await gezeigt(), zweite);
      frei = Completer<void>();
      u.container.invalidate(einstellungenProvider);
      // Die alte Auswahl steht noch da, gehört aber womöglich zur vorigen Datenbank.
      expect(u.container.read(einstellungenProvider).value?[Einstellung.zaehlerObjekt.schluessel],
          '$zweite');
      final wahl = u.container.read(wohnungswahlProvider).requireValue;
      expect((wahl.gewaehlt?.id, wahl.vorgabeId), (erste, erste));
      frei.complete();
      await u.wert(einstellungenProvider);
      expect(await gezeigt(), zweite);
    });

    test('solange die Wohnungen neu laden, gibt es keine alte Auswahl', () async {
      var frei = Completer<void>()..complete();
      u.starte(dazu: [
        wohnungenProvider.overrideWith((ref) => zurueckgehalten(
            ref.watch(wohnungenRepositoryProvider).beobachte(), frei.future)),
      ]);
      u.container.listen(wohnungswahlProvider, (_, _) {});
      expect(await gezeigt(), erste);
      frei = Completer<void>();
      u.container.invalidate(wohnungenProvider);
      expect(u.container.read(wohnungswahlProvider).hasValue, false);
      frei.complete();
      expect(await gezeigt(), erste);
    });
  });
}
