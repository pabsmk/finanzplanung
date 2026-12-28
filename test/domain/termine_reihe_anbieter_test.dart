import 'dart:async';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/termine_repository.dart';
import 'package:finanzplanung/domain/dashboard/terminauswahl.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  late AppDatenbank db;
  late ErledigteTermineRepository erledigte;
  ProviderContainer? container;

  setUp(() {
    // Mit fester Uhr: Das Planjahr einer neuen Datenbank ist das Jahr, in dem sie zum ersten Mal
    // geöffnet wird, und die Termine der Mappe gehören zu 2026 – kein Test soll vom Tag abhängen,
    // an dem er läuft.
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
    erledigte = ErledigteTermineRepository(db);
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  final stichtag = tag(2026, 12, 3);

  void anbieter({DateTime? am, List<Override> zusaetzlich = const []}) {
    container?.dispose();
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(am ?? stichtag),
      ...zusaetzlich,
    ]);
  }

  /// Der Wert von [anbieter], sobald er da ist – alles kommt als Strom aus der
  /// Datenbank.
  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) {
    final fertig = Completer<T>();
    final abo = container!.listen<AsyncValue<T>>(anbieter, (_, neu) {
      if (neu.hasValue && !fertig.isCompleted) fertig.complete(neu.requireValue);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  /// Wie [wert], aber erst, wenn auch alle Steuerjahre gerechnet sind. Auf sie
  /// wartet die Liste nicht; ihr erster Wert kann deshalb ohne sie dastehen.
  Future<Terminliste> gerechnet(ProviderListenable<AsyncValue<Terminliste>> anbieter) async {
    final abo = container!.listen(anbieter, (_, _) {});
    await wert(vormerktermineProvider);
    final liste = abo.read().requireValue;
    abo.close();
    return liste;
  }

  /// Die Tage der Termine von [anbieter], die zum eigenen Termin [id] gehören.
  Future<List<DateTime>> tageVon(
    ProviderListenable<AsyncValue<Terminliste>> anbieter,
    int id,
  ) async {
    final liste = await wert(anbieter);
    return [
      for (final t in liste.termine)
        if (t.eintrag.eigenerTerminId == id) t.datum,
    ];
  }

  /// Die ersten [anzahl] Monatsvorkommen ab [erstes], jeweils am 15.
  List<DateTime> monatlich(DateTime erstes, int anzahl) =>
      [for (var k = 0; k < anzahl; k++) DateTime.utc(erstes.year, erstes.month + k, 15)];

  Future<int> termin(String name, DateTime datum, {int? monate, DateTime? bis}) =>
      db.into(db.termine).insert(
        TermineRepository.eintrag(
          datum: datum,
          termin: name,
          bereich: 'Wohnen',
          wiederholenMonate: monate,
          wiederholenBis: bis,
        ),
      );

  Future<int> hake(int id, DateTime vorkommen) => erledigte.abhaken(
        schluessel: (art: Terminart.eigener, kennung: '$id', anlass: anlassText(vorkommen)),
        erledigtAm: stichtag,
        bezeichnung: 'Zählerstand notieren',
        bereich: 'Wohnen',
      );

  group('Die drei Schichten mit einer monatlichen Reihe', () {
    test('ohne Haken: jedes Vorkommen in Roh- und Erinnerungsliste, in der Liste das '
        'Überfällige und das nächste', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      anbieter();

      final alle = monatlich(tag(2026, 11, 15), 25);
      expect(alle.last, tag(2028, 11, 15));
      expect(await tageVon(rohtermineProvider, id), alle);
      expect(await tageVon(erinnerungstermineProvider, id), alle);
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 11, 15), tag(2026, 12, 15)]);

      final liste = await wert(terminlisteProvider);
      expect(liste.dringend, 2);
      expect(liste.anzahl(Dringlichkeit.ueberfaellig), 1);
    });

    test('ein Haken nimmt genau sein Vorkommen aus Erinnerungen und Liste, nicht aus der '
        'Rohliste', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      final einmalig = await termin('Reisepass verlängern', tag(2026, 11, 15));
      await hake(id, tag(2026, 11, 15));
      anbieter();

      expect(await tageVon(rohtermineProvider, id), monatlich(tag(2026, 11, 15), 25));
      expect(await tageVon(erinnerungstermineProvider, id), monatlich(tag(2026, 12, 15), 24));
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 12, 15)]);
      // Ein anderer Termin am selben Tag bleibt offen.
      expect(await tageVon(erinnerungstermineProvider, einmalig), [tag(2026, 11, 15)]);
      expect(await tageVon(terminlisteProvider, einmalig), [tag(2026, 11, 15)]);

      final liste = await wert(terminlisteProvider);
      expect(liste.dringend, 2);
      expect(liste.anzahl(Dringlichkeit.ueberfaellig), 1);
    });

    test('ein Haken am nächsten Vorkommen lässt das folgende nachrücken', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      await hake(id, tag(2026, 12, 15));
      anbieter();

      expect(await tageVon(terminlisteProvider, id), [tag(2026, 11, 15), tag(2027, 1, 15)]);
      expect(await tageVon(erinnerungstermineProvider, id), hasLength(24));
      expect((await wert(terminlisteProvider)).naechster!.datum, tag(2027, 1, 15));
    });

    test('ein neuer Haken wirkt sofort, ein zurückgenommener gibt das Vorkommen frei', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      anbieter();
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 11, 15), tag(2026, 12, 15)]);
      final abo = container!.listen(terminlisteProvider, (_, _) {});

      final haken = await hake(id, tag(2026, 12, 15));
      await pumpEventQueue();
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 11, 15), tag(2027, 1, 15)]);

      await erledigte.zuruecknehmen(haken);
      await pumpEventQueue();
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 11, 15), tag(2026, 12, 15)]);
      abo.close();
    });

    test('ein Haken einer unbekannten Art oder mit anderer Kennung stört nicht', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      for (final (art, kennung) in [('gibtEsNochNicht', '$id'), ('eigener', '0$id')]) {
        await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
              art: art,
              kennung: Value(kennung),
              anlass: const Value('2026-11-15'),
              erledigtAm: stichtag,
              bezeichnung: 'Zählerstand notieren',
              bereich: 'Wohnen',
            ));
      }
      anbieter();

      expect(await wert(erledigteTermineProvider), hasLength(2));
      expect(await tageVon(erinnerungstermineProvider, id), hasLength(25));
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 11, 15), tag(2026, 12, 15)]);
      expect(container!.read(eigeneErledigtProvider), isEmpty);
    });
  });

  group('Vorkommen einer Reihe im Fenster der Liste', () {
    test('eine Reihe mit „bis“ endet mit ihrem letzten Vorkommen', () async {
      final id =
          await termin('Heizung warten', tag(2023, 11, 10), monate: 12, bis: tag(2026, 11, 10));
      anbieter();

      for (final schicht in [rohtermineProvider, erinnerungstermineProvider, terminlisteProvider]) {
        expect(await tageVon(schicht, id), [tag(2026, 11, 10)]);
      }
      final liste = await wert(terminlisteProvider);
      expect(liste.dringend, 1);
      expect(liste.anzahl(Dringlichkeit.ueberfaellig), 1);

      anbieter(am: tag(2026, 12, 11));
      expect(await tageVon(rohtermineProvider, id), isEmpty);
    });

    test('das Fenster reicht von genau 30 Tagen zurück bis zum letzten Tag der Vorschau',
        () async {
      final genau = await termin('Miete prüfen', tag(2026, 1, 3), monate: 1);
      final frueher = await termin('Abschlag prüfen', tag(2026, 1, 2), monate: 1);
      final spaeter = await termin('Kontoauszug ablegen', tag(2026, 1, 4), monate: 1);
      anbieter();

      final rand = await tageVon(rohtermineProvider, genau);
      expect((rand.first, rand.last, rand.length), (tag(2026, 11, 3), tag(2028, 12, 3), 26));
      final davor = await tageVon(rohtermineProvider, frueher);
      expect((davor.first, davor.last, davor.length), (tag(2026, 12, 2), tag(2028, 12, 2), 25));
      final danach = await tageVon(rohtermineProvider, spaeter);
      expect((danach.first, danach.last, danach.length), (tag(2026, 11, 4), tag(2028, 11, 4), 25));
    });
  });

  group('Solange der Verlauf nicht gelesen ist, gibt es keine Liste', () {
    test('während er zum ersten Mal lädt', () async {
      await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      final verlauf = StreamController<List<ErledigterTerminZeile>>();
      // Nicht abwarten: Ein Strom ohne Hörer meldet das Schließen nie.
      addTearDown(() => unawaited(verlauf.close()));
      anbieter(zusaetzlich: [erledigteTermineProvider.overrideWith((ref) => verlauf.stream)]);

      // Auch die Rohliste wartet: Ob eine Steuererklärung offen ist, hängt von
      // den früheren Haken ab.
      final abo = container!.listen(terminlisteProvider, (_, _) {});
      addTearDown(abo.close);
      await wert(steuererklaerungenProvider);
      await wert(eigeneTermineProvider);
      await pumpEventQueue();
      expect(container!.read(rohtermineProvider).hasValue, isFalse);
      expect(container!.read(erinnerungstermineProvider).isLoading, isTrue);
      expect(container!.read(erinnerungstermineProvider).hasValue, isFalse);
      expect(container!.read(terminlisteProvider).hasValue, isFalse);
      expect(container!.read(eigeneErledigtProvider), isEmpty);

      verlauf.add(const []);
      expect(await wert(terminlisteProvider), isA<Terminliste>());
    });

    test('während er neu lädt, auch wenn noch ein alter Wert da ist', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      final haken = ErledigterTerminZeile(
        id: 1,
        art: 'eigener',
        kennung: '$id',
        anlass: '2026-11-15',
        erledigtAm: stichtag,
        notiz: '',
        bezeichnung: 'Zählerstand notieren',
        bereich: 'Wohnen',
      );
      final spaeter = StreamController<List<ErledigterTerminZeile>>.broadcast();
      addTearDown(() => unawaited(spaeter.close()));
      var quelle = () => Stream.value([haken]);
      anbieter(zusaetzlich: [erledigteTermineProvider.overrideWith((ref) => quelle())]);
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 12, 15)]);
      final abo = container!.listen(terminlisteProvider, (_, _) {});

      // Der Verlauf lädt neu und hat noch keinen neuen Stand.
      quelle = () => spaeter.stream;
      container!.invalidate(erledigteTermineProvider);
      final verlauf = container!.read(erledigteTermineProvider);
      expect(verlauf.isLoading, isTrue);
      expect(verlauf.hasValue, isTrue);
      expect(container!.read(erinnerungstermineProvider).hasValue, isFalse);
      expect(container!.read(terminlisteProvider).hasValue, isFalse);
      // Für den Dialog gilt der alte Wert weiter.
      expect(container!.read(eigeneErledigtProvider), {
        id: {tag(2026, 11, 15)},
      });

      spaeter.add([haken]);
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 12, 15)]);
      abo.close();
    });

    test('mit einem Fehler beim Lesen', () async {
      await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      anbieter(zusaetzlich: [
        erledigteTermineProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      // Der Fehler zählt, sobald die Quellen vor ihm gelesen sind.
      final fertig = Completer<void>();
      final abo = container!.listen(terminlisteProvider, (_, neu) {
        if (neu.hasError && !fertig.isCompleted) fertig.complete();
      }, fireImmediately: true);
      await fertig.future.timeout(const Duration(seconds: 10));

      expect(container!.read(erinnerungstermineProvider).hasError, isTrue);
      expect(container!.read(erinnerungstermineProvider).hasValue, isFalse);
      expect(container!.read(terminlisteProvider).error, isA<StateError>());
      expect(container!.read(eigeneErledigtProvider), isEmpty);
      abo.close();
    });

    test('mit einem Fehler nach einem ersten Stand', () async {
      final id = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      final verlauf = StreamController<List<ErledigterTerminZeile>>();
      addTearDown(() => unawaited(verlauf.close()));
      anbieter(zusaetzlich: [erledigteTermineProvider.overrideWith((ref) => verlauf.stream)]);
      final abo = container!.listen(terminlisteProvider, (_, _) {});
      verlauf.add([
        ErledigterTerminZeile(
          id: 1,
          art: 'eigener',
          kennung: '$id',
          anlass: '2026-11-15',
          erledigtAm: stichtag,
          notiz: '',
          bezeichnung: 'Zählerstand notieren',
          bereich: 'Wohnen',
        ),
      ]);
      expect(await tageVon(terminlisteProvider, id), [tag(2026, 12, 15)]);

      verlauf.addError(StateError('kaputt'));
      await pumpEventQueue();
      final stand = container!.read(erledigteTermineProvider);
      expect((stand.hasError, stand.hasValue), (true, true));
      expect(container!.read(erinnerungstermineProvider).error, isA<StateError>());
      expect(container!.read(terminlisteProvider).error, isA<StateError>());
      expect(container!.read(terminlisteProvider).hasValue, isFalse);
      // Der Dialog rechnet mit den Haken, die zuletzt gelesen waren.
      expect(container!.read(eigeneErledigtProvider), {
        id: {tag(2026, 11, 15)},
      });
      abo.close();
    });
  });

  group('Abgehakte Vorkommen je eigenem Termin', () {
    test('je Nummer die Tage der Haken, nur von eigenen Terminen mit lesbarem Anlass',
        () async {
      final reihe = await termin('Zählerstand notieren', tag(2026, 1, 15), monate: 1);
      final einmalig = await termin('Reisepass verlängern', tag(2027, 1, 10));
      await hake(reihe, tag(2026, 11, 15));
      await hake(reihe, tag(2027, 3, 15));
      await hake(einmalig, tag(2027, 1, 10));
      // Ein anderer Termin mit derselben Nummer als Kennung zählt nicht.
      await erledigte.abhaken(
        schluessel: (art: Terminart.sparziel, kennung: '$reihe', anlass: '2026-10-15'),
        erledigtAm: stichtag,
        bezeichnung: 'Sparziel: Urlaub',
        bereich: 'Sparziele',
      );
      await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: 'eigener',
            kennung: Value('$reihe'),
            anlass: const Value(''),
            erledigtAm: stichtag,
            bezeichnung: 'Zählerstand notieren',
            bereich: 'Wohnen',
          ));
      anbieter();
      await wert(erledigteTermineProvider);

      expect(container!.read(eigeneErledigtProvider), {
        reihe: {tag(2026, 11, 15), tag(2027, 3, 15)},
        einmalig: {tag(2027, 1, 10)},
      });
    });

    test('ohne Haken eine leere Zuordnung', () async {
      anbieter();
      expect(container!.read(eigeneErledigtProvider), isEmpty);
      await wert(erledigteTermineProvider);
      expect(container!.read(eigeneErledigtProvider), isEmpty);
    });
  });

  group('Haken an einem Termin der Finanzmappe', () {
    test('die abgehakte Einwendungsfrist fehlt in Rohliste, Erinnerungen und Liste', () async {
      await ladeMappe(db);
      anbieter();
      const name = 'Einwendungsfrist Nebenkostenabrechnung';
      List<String> namen(Terminliste l) => [for (final t in l.termine) t.eintrag.bezeichnung];
      final vorher = await gerechnet(terminlisteProvider);
      final frist = vorher.termine.singleWhere((t) => t.eintrag.bezeichnung == name);
      expect(frist.eintrag.schluessel,
          (art: Terminart.einwendungsfrist, kennung: '', anlass: anlassText(frist.datum)));

      await erledigte.pruefungAbschliessen(
        eckdatenId: frist.eintrag.abrechnungId!,
        am: stichtag,
        bezeichnung: name,
      );
      anbieter();

      // Mit der Prüfung ist der Termin schon in der Rohliste nicht mehr da.
      expect(namen(await gerechnet(rohtermineProvider)), isNot(contains(name)));
      expect(namen(await gerechnet(erinnerungstermineProvider)), isNot(contains(name)));
      final nachher = await gerechnet(terminlisteProvider);
      expect(namen(nachher), isNot(contains(name)));
      expect(nachher.termine, hasLength(vorher.termine.length - 1));
      // Die Frist liegt in fernerer Zukunft und war nicht dringend.
      expect(frist.tage, greaterThan(dringendBisTage));
      expect((vorher.dringend, nachher.dringend), (8, 8));
    });

    test('eine dringende Kündigungsfrist, als geprüft abgehakt, zählt nicht mehr', () async {
      await ladeMappe(db);
      anbieter();
      const name = 'Kündigungsfrist: Streaming-Abo';
      final vorher = await gerechnet(terminlisteProvider);
      final frist = vorher.termine.singleWhere((t) => t.eintrag.bezeichnung == name);
      expect(frist.dringlichkeit, Dringlichkeit.dringend);

      await erledigte.fristGeprueftAbhaken(
        vertragId: int.parse(frist.eintrag.kennung!),
        kuendbaresEnde: frist.eintrag.anlasstag!,
        erledigtAm: stichtag,
        bezeichnung: name,
      );
      anbieter();

      final nachher = await gerechnet(terminlisteProvider);
      expect([for (final t in nachher.termine) t.eintrag.bezeichnung], isNot(contains(name)));
      expect(nachher.termine, hasLength(vorher.termine.length - 1));
      expect((vorher.dringend, nachher.dringend), (8, 7));
    });

    test('jeder Termin trägt die Nummer seiner Quelle und den Tag seines Anlasses', () async {
      await ladeMappe(db);
      Future<String> nr(String tabelle, String name) async => '${(await db.customSelect(
            'SELECT id FROM $tabelle WHERE name = ?',
            variables: [Variable.withString(name)],
          ).getSingle()).read<int>('id')}';

      // Dazu eine Erhöhung durch den Anbieter, ein Vertragsende, ein neuer
      // Strompreis und eine Baufinanzierung, die zählt.
      final internet = await nr('vertraege', 'Internet & Festnetz');
      await db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
            vertragId: int.parse(internet),
            gueltigAb: tag(2027, 3, 1),
            betrag: 44.99,
            erhoehungDurchAnbieter: const Value(true),
          ));
      await (db.update(db.vertraege)..where((v) => v.name.equals('Zeitschriften-Abo')))
          .write(VertraegeCompanion(endetAm: Value(tag(2026, 12, 31))));
      final strom = await nr('zaehler', 'Strom Haushalt');
      await db.into(db.preisstaende).insert(PreisstaendeCompanion.insert(
            zaehlerId: int.parse(strom),
            gueltigAb: tag(2027, 2, 1),
            preisgarantieBis: Value(tag(2027, 6, 30)),
          ));
      await db.update(db.baufinanzierungen).write(const BaufinanzierungenCompanion(
            aktiv: Value(true),
          ));
      anbieter();

      final roh = await gerechnet(rohtermineProvider);
      final schluessel = {
        for (final t in roh.termine)
          t.eintrag.bezeichnung: t.eintrag.schluessel,
      };
      Terminschluessel s(Terminart art, String kennung, [String anlass = '']) =>
          (art: art, kennung: kennung, anlass: anlass);
      expect(schluessel, containsPair('Kündigungsfrist: Internet & Festnetz',
          s(Terminart.kuendigungsfrist, internet, '2027-01-31')));
      expect(schluessel, containsPair('Kündigungsfrist: Strom',
          s(Terminart.kuendigungsfrist, await nr('vertraege', 'Strom'), '2027-05-31')));
      expect(schluessel, containsPair('Vertrag endet: Zeitschriften-Abo',
          s(Terminart.vertragsende, await nr('vertraege', 'Zeitschriften-Abo'), '2026-12-31')));
      expect(schluessel, containsPair('Sonderkündigung prüfen: Internet & Festnetz',
          s(Terminart.sonderkuendigungVertrag, internet, '2027-03-01')));
      expect(schluessel, containsPair('Zählerablesung: Kaltwasser',
          s(Terminart.zaehlerablesung, await nr('zaehler', 'Kaltwasser'))));
      expect(schluessel, containsPair('Zählerstand zum Preiswechsel ablesen: Strom Haushalt',
          s(Terminart.ablesungZumPreiswechsel, strom, '2027-02-01')));
      expect(schluessel, containsPair('Preisgarantie endet: Strom Haushalt',
          s(Terminart.preisgarantie, strom, '2027-06-30')));
      expect(schluessel, containsPair('Letzte Rate: Küchenfinanzierung',
          s(Terminart.letzteRate, await nr('kredite', 'Küchenfinanzierung'))));
      expect(schluessel, containsPair('Sparziel: Urlaub Sommer 2027',
          s(Terminart.sparziel, await nr('sparziele', 'Urlaub Sommer 2027'))));
      expect(schluessel, containsPair('Abrechnung: Jahresabrechnung Kaltwasser',
          s(Terminart.abrechnung, await nr('abrechnungen', 'Jahresabrechnung Kaltwasser'),
              '2027-02-15')));
      const steuer = 'Steuererklärung 2026 (Pflichtabgabe – Renten neben dem Lohn)';
      expect(schluessel, containsPair(steuer, s(Terminart.steuererklaerung, '2026')));
      expect(
        [for (final t in roh.termine) if (t.eintrag.bezeichnung == steuer) t.datum],
        [tag(2027, 8, 2)],
      );
      expect(schluessel, containsPair('Ende Zinsbindung Baufinanzierung',
          s(Terminart.endeZinsbindung, '', '2027-04-30')));

      // Der Vergleich der Forward-Darlehen nennt als Anlass das Ende der
      // Zinsbindung, nicht seinen eigenen Tag.
      anbieter(am: tag(2024, 5, 15));
      final frueh = await gerechnet(rohtermineProvider);
      expect(
        [
          for (final t in frueh.termine)
            if (t.eintrag.art == Terminart.forwardDarlehen) t.eintrag.schluessel,
        ],
        [s(Terminart.forwardDarlehen, '', '2027-04-30')],
      );
      // Vor dem ersten Steuerjahr mit Terminen steht keiner der Steuer da.
      expect(
        [for (final t in frueh.termine) t.eintrag.quelle],
        isNot(contains(Terminquelle.steuer)),
      );
    });
  });

  group('Ob eine Kündigungsfrist offen ist, sagt allein der Vertrag', () {
    // Zwei Haken für zwei Enden: Die Laufzeit wird verlängert, die neue Frist
    // abgehakt und die Laufzeit danach wieder berichtigt. Am Vertrag gilt nur
    // die Prüfung des neuen Endes, das alte ist wieder offen.
    test('ein Haken für ein früheres Ende verbirgt die wieder offene Frist nicht', () async {
      const name = 'Kündigungsfrist: Handy';
      final id = await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Handy',
            kategorie: 'Kommunikation',
            betrag: 20,
            intervall: 'monatlich',
            beginn: Value(tag(2025, 1, 1)),
            mindestlaufzeitMonate: const Value(24),
            kuendigungsfristMonate: const Value(1),
          ));
      Future<void> laufzeit(int monate) =>
          (db.update(db.vertraege)..where((v) => v.id.equals(id)))
              .write(VertraegeCompanion(mindestlaufzeitMonate: Value(monate)));
      Future<void> pruefe(DateTime ende) => erledigte.fristGeprueftAbhaken(
            vertragId: id,
            kuendbaresEnde: ende,
            erledigtAm: stichtag,
            bezeichnung: name,
          );

      await pruefe(tag(2026, 12, 31));
      await laufzeit(36);
      await pruefe(tag(2027, 12, 31));
      await laufzeit(24);
      anbieter();

      final vertrag = (await wert(vertragsuebersichtProvider)).single;
      expect(vertrag.fristen.naechstesKuendbaresEnde, tag(2026, 12, 31));
      expect(vertrag.fristen.hinweis, VertragsHinweis.abgelaufen);
      expect(vertrag.fristen.fristOffen, isTrue);
      expect(
        [for (final e in await erledigte.beobachte().first) e.anlass],
        unorderedEquals(['2026-12-31', '2027-12-31']),
      );

      for (final schicht in [erinnerungstermineProvider, terminlisteProvider]) {
        final fristen = [
          for (final t in (await wert(schicht)).termine)
            if (t.eintrag.bezeichnung == name) t.datum,
        ];
        expect(fristen, [tag(2026, 11, 30)], reason: '$schicht');
      }
    });
  });

  group('Die Startseite zählt wie die Liste', () {
    test('eine Reihe mit zwei Vorkommen in den nächsten 30 Tagen zählt einmal', () async {
      await termin('Miete überweisen', tag(2027, 4, 1), monate: 1);
      anbieter(am: tag(2027, 4, 1));

      // Am 01.04. und am 01.05. – beide höchstens 30 Tage entfernt.
      expect((await wert(erinnerungstermineProvider)).dringend, 2);
      expect((await wert(terminlisteProvider)).dringend, 1);
      // Die Zahl steht nicht mehr auf der Startseite; sie bleibt für den
      // Abgleich. Die Terminliste ist oben schon abgewartet.
      expect((await wert(dashboardProvider)).hinweise.termineDringend, 1);
      // Auch die Karte „Nächste Termine“ zählt die Reihe einmal.
      expect(waehleTermine(await wert(terminlisteProvider)).dringend, 1);
    });

    test('lädt die Terminliste noch, rechnet die Startseite trotzdem', () async {
      await termin('Miete überweisen', tag(2027, 4, 1), monate: 1);
      anbieter(
        am: tag(2027, 4, 1),
        zusaetzlich: [terminlisteProvider.overrideWithValue(const AsyncLoading())],
      );

      final daten = await wert(dashboardProvider);
      expect(daten.hinweise.termineDringend, 0);
      expect(container!.read(dashboardProvider).hasValue, isTrue);
      expect(container!.read(dashboardProvider).hasError, isFalse);
    });

    test('hat die Terminliste einen Fehler, rechnet die Startseite trotzdem', () async {
      await termin('Miete überweisen', tag(2027, 4, 1), monate: 1);
      anbieter(
        am: tag(2027, 4, 1),
        zusaetzlich: [
          terminlisteProvider.overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
        ],
      );

      final daten = await wert(dashboardProvider);
      expect(daten.hinweise.termineDringend, 0);
      expect(container!.read(dashboardProvider).hasError, isFalse);
    });
  });
}
