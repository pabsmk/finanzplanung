// Anbieter des Jahresabschlusses: Vorlage des Dialogs, die Zeile, die der
// Abschluss schreibt, das Ist eines Jahres und die Rücknahme.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/steuererklaerungen_repository.dart'
    show SteuererklaerungenRepository;
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/jahresabschluss/jahresabschluss.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart' show Abrechnungsart;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/versicherungen/versicherungen_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable, ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';

import '../data/steuererwartung_daten.dart';
import 'bescheid_daten.dart';
import 'mappe_daten.dart';

/// Eine Quelle, deren Strom sich anhalten lässt: Solange sie [haengt], bringt
/// jedes Neuladen nichts.
class _Quelle {
  bool haengt = false;

  Stream<T> strom<T>(Stream<T> echt) => haengt ? StreamController<T>().stream : echt;
}

/// Hält einen der Ströme an, die das Modul Steuer nur für sich liest.
class _SteuerRepository extends SteuerRepository {
  _SteuerRepository(super.db, this.quelle, this.name);

  final _Quelle quelle;
  final String name;

  Stream<T> _von<T>(String strom, Stream<T> echt) => strom == name ? quelle.strom(echt) : echt;

  @override
  Stream<List<SteuerbelegZeile>> beobachteBelege() => _von('Belege', super.beobachteBelege());

  @override
  Stream<List<SteuerangabenZeile>> beobachteAngaben() => _von('Lohn', super.beobachteAngaben());

  @override
  Stream<List<SteuerpersonZeile>> beobachteSteuerpersonen() =>
      _von('Angaben je Person', super.beobachteSteuerpersonen());

  @override
  Stream<List<SteuerjahrZeile>> beobachteSteuerjahre() =>
      _von('Kapitalbeträge', super.beobachteSteuerjahre());

  @override
  Stream<List<SteuerhaushaltZeile>> beobachteHaushalte() =>
      _von('Haushalt', super.beobachteHaushalte());

  @override
  Stream<List<RentenangabenZeile>> beobachteRentenangaben() =>
      _von('Renten', super.beobachteRentenangaben());
}

void main() {
  late AppDatenbank db;
  late VermoegenRepository vermoegen;
  late JahresabschlussRepository jahre;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    vermoegen = VermoegenRepository(db);
    jahre = JahresabschlussRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  /// Die Anbieter mit festem [stichtag].
  ProviderContainer anbieter(DateTime stichtag, {List<Override> dazu = const []}) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag),
        ...dazu,
      ]);

  /// Der Wert von [anbieter], sobald er [passt] – alles kommt als Strom aus
  /// der Datenbank und damit erst nach dem Schreiben an.
  Future<T> sobald<T>(ProviderListenable<T> anbieter, bool Function(T wert) passt) {
    final fertig = Completer<T>();
    final abo = container!.listen<T>(anbieter, (_, neu) {
      if (passt(neu) && !fertig.isCompleted) fertig.complete(neu);
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  Future<Abschlussvorlage> vorlage() async =>
      (await sobald(abschlussvorlageProvider, (v) => v.hasValue && !v.value!.laedtNeu))
          .requireValue;

  Future<void> position(double stand) => vermoegen.speicherePosition(
        VermoegenspositionenCompanion.insert(
          bezeichnung: 'Tagesgeld',
          art: 'Tagesgeld',
          stand: stand,
          liquide: const Value(true),
        ),
      );

  Future<void> standZumJahresende() => vermoegen.speichereStand(
        monat: DateTime.utc(2026, 12, 31),
        vermoegen: 71900,
        schulden: 11320.15,
        liquide: 18900,
        kontostand: 2480.30,
        sparziele: 6550,
      );

  Future<void> nebenkosten({required DateTime von, required DateTime bis}) async {
    final nk = NebenkostenRepository(db);
    final id = await nk.legeAbrechnungAn(
      wohnungId: (await db.select(db.objekte).getSingle()).id,
      art: Abrechnungsart.beides,
      zeitraum: (von: von, bis: bis),
      kostenarten: Kostenartenwahl.keine,
      am: DateTime.utc(2027, 2, 14),
    );
    await nk.speichereEckdaten(
      id,
      const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(50)),
    );
    await nk.speicherePosition(NebenkostenpositionenCompanion.insert(
      kostenart: 'Grundsteuer',
      schluessel: 'Direkt / Verbrauch',
      kostenHaus: const Value(480),
    ), eckdatenId: id);
  }

  group('Steuer', () {
    test('ohne Bescheid: das erwartete Ergebnis, ungerundet in Zeile und Vorlage', () async {
      await eineErklaerung(db);
      anbieter(DateTime.utc(2027, 2, 14));
      final v = await vorlage();
      final uebersicht = await sobald(steueruebersichtFuerProvider(2026), (u) => u.hasValue);
      final erstattung = uebersicht.requireValue.schaetzung.erstattung;
      expect(v.abschluss.steuerErgebnis, erstattung);
      expect((v.steuer.betrag, v.steuer.stand), (erstattung, Ergebnisstand.vorlaeufig));
      expect(v.steuerErwartung.personen, [Belegperson.gemeinsam]);
      expect(v.steuerErwartung.sicher, isTrue);
    });

    test('ein Betrag von Hand im Archiv wird im Abschluss nicht zur Schätzung', () async {
      await eineErklaerung(db);
      for (final (betrag, vorlaeufig) in [(500.0, null), (500.0, false), (null, false)]) {
        await db.into(db.jahre).insertOnConflictUpdate(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 1,
              ausgaben: 2,
              gesamtvermoegen: 3,
              schulden: 4,
              steuerErgebnis: Value(betrag),
              steuerVorlaeufig: Value(vorlaeufig),
            ));
        anbieter(DateTime.utc(2027, 6, 1));
        final v = await vorlage();
        final uebersicht = await sobald(steueruebersichtFuerProvider(2026), (u) => u.hasValue);
        final erstattung = uebersicht.requireValue.schaetzung.erstattung;
        expect(erstattung, isNot(anyOf(500, 0)));
        expect(
          (v.steuer.betrag, v.steuer.stand, v.steuer.hilfe),
          (
            erstattung,
            Ergebnisstand.vorlaeufig,
            'Schätzung aus dem Modul Steuer · Nachzahlung mit Minus',
          ),
          reason: '$betrag, $vorlaeufig',
        );
        container!.dispose();
      }
      container = null;
    });

    test('neben einem Betrag von Hand zählen der Bescheid und die Schätzung der anderen', () async {
      await zweiErklaerungen(db);
      await bescheid(db, Belegperson.person1, 500.1);
      anbieter(DateTime.utc(2027, 6, 1));
      final ohneZeile = (await vorlage()).steuer.betrag;
      container!.dispose();
      await db.into(db.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2026),
            einnahmen: 1,
            ausgaben: 2,
            gesamtvermoegen: 3,
            schulden: 4,
            steuerErgebnis: const Value(7000),
            steuerVorlaeufig: const Value(false),
          ));
      anbieter(DateTime.utc(2027, 6, 1));
      expect((await vorlage()).steuer.betrag, ohneZeile);
      expect(ohneZeile, isNot(500.1));
    });

    test('Bescheide ohne Einkünfte: einer von zweien steht da, alle gelten in der Zeile',
        () async {
      await zweiErklaerungen(db);
      await db.delete(db.steuerangaben).go();
      await bescheid(db, Belegperson.person1, 380.05);
      anbieter(DateTime.utc(2027, 6, 1));
      var v = await vorlage();
      expect((v.steuer.betrag, v.steuer.stand), (380.05, Ergebnisstand.vorlaeufig));
      expect(
        v.steuer.hilfe,
        '1 von 2 Bescheiden eingetragen, der Rest geschätzt · Nachzahlung mit Minus',
      );
      container!.dispose();
      await bescheid(db, Belegperson.person2, 20);
      anbieter(DateTime.utc(2027, 6, 1));
      v = await vorlage();
      expect((v.steuer.betrag, v.steuer.gesperrt), (400.05, true));
      expect(
        await sobald(jahresabschlussProvider, (a) => a.value?.steuerErgebnis != null),
        isA<AsyncData<Jahresabschluss>>()
            .having((a) => a.value.steuerErgebnis, 'steuerErgebnis', 400.05),
      );
    });

    group('ohne Lohn und Rente nennen Startseite, Jahreswert und Vorlage dasselbe:', () {
      /// Der Betrag der Startseite, der laufenden Zeile und der Vorlage.
      Future<(double?, double?, double?)> betraege() async {
        anbieter(DateTime.utc(2027, 6, 1));
        final v = await vorlage();
        final start = await sobald(dashboardProvider, (d) => d.hasValue && !d.isLoading);
        final werte =
            (start.requireValue.steuer?.ergebnis, v.abschluss.steuerErgebnis, v.steuer.betrag);
        container!.dispose();
        container = null;
        return werte;
      }

      Future<void> nurLohnersatz(Belegperson person) async {
        await db.delete(db.steuerangaben).go();
        await db.into(db.steuerpersonen).insert(SteuerpersonenCompanion.insert(
              steuerjahr: 2026,
              person: person.bezeichnung,
              lohnersatz: const Value(9000),
            ));
      }

      test('vor der Abgabe nichts, danach die festgehaltene Schätzung', () async {
        await eineErklaerung(db);
        await nurLohnersatz(Belegperson.person1);
        expect(await betraege(), (null, null, null));

        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: 2026,
              person: Belegperson.gemeinsam.bezeichnung,
              abgegebenAm: Value(DateTime.utc(2027, 3, 1)),
              schaetzungAm: Value(DateTime.utc(2027, 3, 1)),
              schaetzungErgebnis: const Value(200),
              schaetzungZve: const Value(0),
              schaetzungEinkommensteuer: const Value(0),
              schaetzungSoli: const Value(0),
              schaetzungKirchensteuer: const Value(0),
              schaetzungAbgeltungsteuer: const Value(500),
              schaetzungBereitsGezahlt: const Value(0),
              schaetzungVorlaeufig: const Value(false),
            ));
        expect(await betraege(), (200, 200, 200));
      });

      test('nach dem ersten von zwei Bescheiden', () async {
        await zweiErklaerungen(db);
        await nurLohnersatz(Belegperson.person1);
        await db.into(db.steuerpersonen).insert(SteuerpersonenCompanion.insert(
              steuerjahr: 2026,
              person: Belegperson.person2.bezeichnung,
              lohnersatz: const Value(9000),
            ));
        await bescheid(db, Belegperson.person1, 200);
        expect(await betraege(), (200, 200, 200));
      });
    });

    test('ein unendlicher Bescheid steht nirgends als Betrag', () async {
      await eineErklaerung(db);
      await bescheid(db, Belegperson.gemeinsam, double.infinity);
      anbieter(DateTime.utc(2027, 6, 1));
      final abschluss = await sobald(jahresabschlussProvider, (a) => a.hasValue && !a.isLoading);
      await sobald(erwartetesSteuerergebnisProvider(2026), (e) => e.hasError);
      expect(abschluss.requireValue.steuerErgebnis, isNull);
      expect(container!.read(jahresabschlussProvider).requireValue.steuerErgebnis, isNull);
      final v = await sobald(abschlussvorlageProvider, (v) => v.hasError || v.hasValue);
      expect(v.error, isA<UnsupportedError>());
    });

    test('alle Bescheide: Summe, festgehaltene Schätzung und die laufende Zeile', () async {
      await zweiErklaerungen(db);
      await bescheid(db, Belegperson.person1, 500.1, schaetzung: 480);
      await bescheid(db, Belegperson.person2, -120.05, schaetzung: -80);
      anbieter(DateTime.utc(2027, 6, 1));
      final v = await vorlage();
      expect((v.steuer.betrag, v.steuer.schaetzung, v.steuer.gesperrt), (380.05, 400.0, true));
      expect(v.abschluss.steuerErgebnis, closeTo(380.05, 0.001));

      final z = abschlusszeile(
        v,
        Abschlusseingabe(
          quelle: Archivquelle.plan,
          einnahmen: 0,
          ausgaben: 0,
          steuer: v.steuer.betrag,
          steuerStand: v.steuer.stand,
          nebenkostenStand: Ergebnisstand.entfaellt,
        ),
      );
      expect((z.steuerErgebnis.value, z.steuerSchaetzung.value, z.steuerVorlaeufig.value),
          (380.05, 400.0, false));
    });

    group('lädt eine Quelle neu, bleibt der letzte Stand stehen:', () {
      ProviderContainer mitQuelle(_Quelle quelle, Object ziel) {
        final repo = PostenRepository(db);
        return anbieter(DateTime.utc(2027, 6, 1), dazu: [
          if (ziel is String)
            steuerRepositoryProvider.overrideWith((ref) => _SteuerRepository(db, quelle, ziel)),
          if (ziel == steuererklaerungenProvider)
            steuererklaerungenProvider.overrideWith(
              (ref) => quelle.strom(SteuererklaerungenRepository(db).beobachte()),
            ),
          if (ziel == einstellungenProvider)
            einstellungenProvider.overrideWith(
              (ref) => quelle.strom(db
                  .select(db.einstellungen)
                  .watch()
                  .map((zeilen) => {for (final z in zeilen) z.schluessel: z.wert})),
            ),
          if (ziel == personenProvider)
            personenProvider.overrideWith(
              (ref) => quelle.strom((db.select(db.personen)
                    ..orderBy([(p) => OrderingTerm(expression: p.person)]))
                  .watch()),
            ),
          if (ziel == betragsstaendeProvider(Postenart.einnahme))
            betragsstaendeProvider(Postenart.einnahme).overrideWith(
              (ref) => quelle.strom(repo.beobachteStaende(Postenart.einnahme)),
            ),
          if (ziel == postenzeilenProvider(Postenart.einnahme))
            postenzeilenProvider(Postenart.einnahme).overrideWith(
              (ref) => quelle.strom(repo.beobachte(Postenart.einnahme)),
            ),
        ]);
      }

      for (final (name, ziel) in <(String, Object)>[
        for (final strom in [
          'Lohn', 'Belege', 'Angaben je Person', 'Kapitalbeträge', 'Haushalt', 'Renten',
        ])
          (strom, strom),
        ('Erklärungen', steuererklaerungenProvider),
        ('Einstellungen', einstellungenProvider),
        ('Personen', personenProvider),
        ('Beträge der Einnahmen', betragsstaendeProvider(Postenart.einnahme)),
        ('Einnahmen', postenzeilenProvider(Postenart.einnahme)),
      ]) {
        test(name, () async {
          await zweiErklaerungen(db);
          await bescheid(db, Belegperson.person1, 500.1, schaetzung: 480);
          final quelle = _Quelle();
          mitQuelle(quelle, ziel);
          container!.listen(abschlussvorlageProvider, (_, _) {});
          Object steuer(Abschlussvorlage v) => (
                v.steuer.betrag, v.steuer.stand, v.steuer.hilfe, v.steuer.gesperrt,
                v.steuer.schaetzung,
              );
          final vorher = await vorlage();
          expect(vorher.steuer.hilfe, startsWith('1 von 2 Bescheiden eingetragen'));

          final ProviderOrFamily anbieterDerQuelle = switch (ziel) {
            final ProviderOrFamily p => p,
            _ => steuerRepositoryProvider,
          };
          quelle.haengt = true;
          container!.invalidate(anbieterDerQuelle);
          // Ohne Wert wäre die Vorlage hier verschwunden.
          final neu = await sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu ?? true);
          expect(steuer(neu.requireValue), steuer(vorher));
          expect(neu.requireValue.steuerErwartung, same(vorher.steuerErwartung));

          // Der Bescheid trifft ein, während noch geladen wird: Er zählt erst danach.
          await bescheid(db, Belegperson.person2, -120.05, schaetzung: -80);
          await Future<void>.delayed(const Duration(milliseconds: 50));
          final waehrend = container!.read(abschlussvorlageProvider).requireValue;
          expect(waehrend.laedtNeu, isTrue);
          expect(steuer(waehrend), steuer(vorher));
          // Wer die Steuer selbst liest, bekommt solange keinen Wert.
          expect(container!.read(archivsteuerProvider(2026)).hasValue, isFalse);

          quelle.haengt = false;
          container!.invalidate(anbieterDerQuelle);
          final danach = (await sobald(
            abschlussvorlageProvider,
            (v) => v.value?.laedtNeu == false && v.value!.steuer.gesperrt,
          ))
              .requireValue;
          expect((danach.steuer.betrag, danach.steuer.schaetzung), (380.05, 400.0));
        });
      }
    });

    test('nach dem Abschluss nennt die Vorlage nie die Steuer des alten Jahres', () async {
      await eineErklaerung(db);
      await bescheid(db, Belegperson.gemeinsam, 380.05, schaetzung: 400);
      anbieter(DateTime.utc(2027, 6, 1));
      final gesehen = <Abschlussvorlage>[];
      container!.listen(abschlussvorlageProvider, (_, neu) {
        if (neu.value case final v?) gesehen.add(v);
      });
      expect((await vorlage()).steuer.betrag, 380.05);

      await db.setzeEinstellung(Einstellung.planjahr, '2027');
      await sobald(
        abschlussvorlageProvider,
        (v) => v.value?.abschluss.jahr == 2027 && !v.value!.laedtNeu,
      );
      expect({for (final v in gesehen) v.abschluss.jahr}, {2026, 2027});
      for (final v in gesehen) {
        expect(
          (v.steuer.betrag, v.steuer.schaetzung, v.steuer.gesperrt),
          v.abschluss.jahr == 2026 ? (380.05, 400.0, true) : (null, null, false),
        );
      }
    });

    test('lassen sich die Erklärungen nicht lesen, ist das ein Fehler der Vorlage', () async {
      final erklaerungen = StreamController<List<SteuererklaerungZeile>>.broadcast();
      addTearDown(erklaerungen.close);
      anbieter(DateTime.utc(2027, 6, 1), dazu: [
        steuererklaerungenProvider.overrideWith((ref) => erklaerungen.stream),
      ]);
      container!.listen(abschlussvorlageProvider, (_, _) {});
      // Beim ersten Laden gibt es noch keinen Stand, der stehen bleiben könnte.
      await sobald(archivjahreProvider, (a) => a.hasValue);
      await sobald(steueruebersichtFuerProvider(2026), (u) => u.hasValue);
      expect(container!.read(abschlussvorlageProvider), isA<AsyncLoading<Abschlussvorlage>>());

      final fertig = vorlage();
      erklaerungen.add(const []);
      await fertig;

      final gescheitert = sobald(abschlussvorlageProvider, (v) => v.hasError);
      erklaerungen.addError(StateError('kaputt'));
      final v = await gescheitert;
      expect(v.error, isA<StateError>());
      expect(v.hasValue, isFalse);
    });

    test('Erklärungen eines Archivjahres: wer, mit Namen nur bei zweien, und wie viele', () async {
      Future<Archivsteuer> lies() async =>
          (await sobald(archivsteuerProvider(2026), (a) => a.hasValue)).requireValue;
      await zweiErklaerungen(db);
      await bescheid(db, Belegperson.person1, 500.1, schaetzung: 480);
      anbieter(DateTime.utc(2027, 6, 1));
      var a = await lies();
      expect(a.erklaerungen, [
        (person: Belegperson.person1, name: 'Markus', hatBescheid: true),
        (person: Belegperson.person2, name: 'Petra', hatBescheid: false),
      ]);
      expect((a.teilweise, a.festgehalten), ((da: 1, von: 2), 480));
      expect(a.bescheidVom, DateTime.utc(2027, 5, 5));

      // Wer nichts abzugeben und keinen Stand hat, bekommt keinen Knopf.
      container!.dispose();
      await (db.delete(db.steuerangaben)
            ..where((z) => z.person.equals(Belegperson.person2.bezeichnung)))
          .go();
      anbieter(DateTime.utc(2027, 6, 1));
      a = await lies();
      expect(a.erklaerungen, [
        (person: Belegperson.person1, name: null, hatBescheid: true),
      ]);
      expect((a.teilweise, a.bescheide.vollstaendig), (null, true));

      // Lässt sich das Jahr nicht rechnen, kommen alle in Frage.
      container!.dispose();
      anbieter(DateTime.utc(2027, 6, 1), dazu: [
        steueruebersichtFuerProvider(2026)
            .overrideWithValue(AsyncError('kein Parameter', StackTrace.empty)),
      ]);
      a = await lies();
      expect(
        [for (final e in a.erklaerungen) e.person],
        [Belegperson.person1, Belegperson.person2],
      );
      expect(a.erwartung.sicher, isFalse);
    });

    test('lassen sich die Erklärungen nicht lesen, scheitert die Vorlage', () async {
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        steuererklaerungenProvider.overrideWith((ref) => Stream.error('kaputt')),
      ]);
      final v = await sobald(abschlussvorlageProvider, (v) => v.hasError);
      expect(v.error, 'kaputt');
    });
  });

  test('eine Abrechnung ohne Kosten ist noch kein Ergebnis', () async {
    await nebenkosten(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31));
    await db.update(db.nebenkostenpositionen).write(
          const NebenkostenpositionenCompanion(kostenHaus: Value(0)),
        );
    anbieter(DateTime.utc(2027, 2, 14));
    final v = await vorlage();
    expect(v.abschluss.nebenkostenErgebnis, isNull);
    expect((v.nebenkosten.betrag, v.nebenkosten.stand), (null, Ergebnisstand.vorlaeufig));
    expect(
      v.nebenkosten.hilfe,
      'Die Kosten der Abrechnung fehlen noch – das Ergebnis für 2026 trägst du später im '
      'Jahresblatt ein.',
    );
  });

  group('Vorlage des Abschlussdialogs', () {
    test('mit geprüftem Stand zum 31.12.: seine Werte, keine Warnung', () async {
      await position(19310);
      await standZumJahresende();
      anbieter(DateTime.utc(2027, 2, 14));

      final v = await vorlage();
      expect(v.abschluss.jahr, 2026);
      expect(v.jahresende.herkunft, Jahresendherkunft.stand);
      expect(v.jahresende.standZum, DateTime.utc(2026, 12, 31));
      expect(
        (v.jahresende.vermoegen, v.jahresende.schulden, v.jahresende.kontostandIst),
        (71900.0, 11320.15, 2480.30),
      );
      expect(v.dezemberstand?.monat, DateTime.utc(2026, 12, 31));
      expect(v.warnungen, isEmpty);
      expect(v.vorhandeneZeile, isNull);
      // Ohne Buchungen ist kein Monat mit Ist-Daten da: vorgeschlagen ist der Plan.
      expect(v.monate, List.filled(12, Monatsdaten.keine));
      expect(v.vorgabe, Archivquelle.plan);
      expect(v.stichtag, DateTime.utc(2027, 2, 14));
    });

    test('mit automatischem Stand: Warnung „ungeprüft“', () async {
      await position(19310);
      await vermoegen.halteJahresendstandFest(
        jahr: 2026,
        vermoegen: 71900,
        schulden: 0,
        kontostand: 2480.30,
        am: DateTime.utc(2027, 1, 2),
      );
      anbieter(DateTime.utc(2027, 1, 5));

      final v = await vorlage();
      expect(v.jahresende.herkunft, Jahresendherkunft.standAutomatisch);
      expect(v.jahresende.automatischAm, DateTime.utc(2027, 1, 2));
      expect(v.warnungen, [Abschlusswarnung.standUngeprueft]);
    });

    test('ohne Stand: Werte von heute und die Warnung „kein Stand“', () async {
      await position(19310);
      anbieter(DateTime.utc(2027, 2, 14));

      final v = await vorlage();
      expect(v.jahresende.herkunft, Jahresendherkunft.heute);
      expect(v.jahresende.standZum, DateTime.utc(2027, 2, 14));
      expect(v.jahresende.vermoegen, container!.read(aktuelleStandwerteProvider).value!.vermoegen);
      expect(v.jahresende.kontostandIst, isNull);
      expect(v.dezemberstand, isNull);
      expect(v.warnungen, [Abschlusswarnung.keinStand]);
    });

    test('eine leere Datenbank hat nichts festzuhalten: keine Warnung', () async {
      anbieter(DateTime.utc(2027, 2, 14));
      expect((await vorlage()).warnungen, isEmpty);
    });

    test('vor dem Jahresende und mit vorhandener Zeile', () async {
      await jahre.speichereJahr(JahreCompanion.insert(
        jahr: const Value(2026),
        einnahmen: 1,
        ausgaben: 2,
        gesamtvermoegen: 3,
        schulden: 4,
      ), steuerErwartung: keineErwartung);
      anbieter(DateTime.utc(2026, 12, 20));

      final v = await vorlage();
      expect(v.vorhandeneZeile?.einnahmen, 1);
      expect(v.warnungen, [Abschlusswarnung.vorJahresende, Abschlusswarnung.zeileVorhanden]);
    });

    test('Nebenkosten: die Abrechnung des Vorjahrs bleibt draußen', () async {
      await nebenkosten(von: DateTime.utc(2025), bis: DateTime.utc(2025, 12, 31));
      anbieter(DateTime.utc(2027, 2, 14));

      final nk = (await vorlage()).nebenkosten;
      expect((nk.betrag, nk.stand), (null, Ergebnisstand.vorlaeufig));
      expect(nk.hilfe, contains('01.01.2025–31.12.2025'));
    });

    test('Nebenkosten: die Abrechnung des Jahres ist das Ergebnis', () async {
      await nebenkosten(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31));
      anbieter(DateTime.utc(2027, 2, 14));

      final nk = (await vorlage()).nebenkosten;
      expect(nk.stand, Ergebnisstand.endgueltig);
      expect(nk.betrag, container!.read(laufendeNebenkostenProvider).value!.betrag);
      expect(nk.betrag, isNotNull);
      expect(nk.hilfe, 'Abrechnung 01.01.2026–31.12.2026 aus „Nebenkosten“');
    });

    test('lädt, solange die Steuerschätzung lädt; ihr Fehler sperrt nichts', () async {
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        steueruebersichtFuerProvider(2026).overrideWithValue(const AsyncLoading()),
      ]);
      // Alle anderen Quellen sind längst da.
      await sobald(jahresabschlussProvider, (a) => a.hasValue);
      await sobald(archivjahreProvider, (a) => a.hasValue);
      expect(container!.read(abschlussvorlageProvider).isLoading, isTrue);
      expect(container!.read(abschlussvorlageProvider).hasValue, isFalse);

      container!.dispose();
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        steueruebersichtFuerProvider(2026)
            .overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty)),
      ]);
      expect((await vorlage()).abschluss.jahr, 2026);
    });

    test('der Fehler einer anderen Quelle ist ein Fehler der Vorlage', () async {
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        vermoegensstaendeProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      final v = await sobald(abschlussvorlageProvider, (v) => v.hasError);
      expect(v.error, isA<StateError>());
    });

    test('lädt ein Strom neu, behält die Vorlage ihre Werte und meldet laedtNeu', () async {
      final buchungen = StreamController<List<BuchungZeile>>.broadcast();
      addTearDown(buchungen.close);
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        buchungenProvider.overrideWith((ref) => buchungen.stream),
      ]);
      // Wie der offene Dialog: Wer die Vorlage beobachtet, hält ihre Quellen wach.
      container!.listen(abschlussvorlageProvider, (_, _) {});
      // Erst ohne Buchungen: Die Vorlage wartet.
      await sobald(archivjahreProvider, (a) => a.hasValue);
      expect(container!.read(abschlussvorlageProvider).hasValue, isFalse);

      final fertig = sobald(abschlussvorlageProvider, (v) => v.hasValue);
      buchungen.add(const []);
      expect((await fertig).requireValue.laedtNeu, isFalse);

      container!.invalidate(buchungenProvider);
      final neu = await sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu ?? false);
      expect(neu.requireValue.abschluss.jahr, 2026);

      final wieder = sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu == false);
      buchungen.add(const []);
      await wieder;
    });

    test('scheitern die Einstellungen nach dem ersten Wert, ist das ein Fehler der Vorlage',
        () async {
      final einstellungen = StreamController<Map<String, String>>.broadcast();
      addTearDown(einstellungen.close);
      final werte = {
        for (final z in await db.select(db.einstellungen).get()) z.schluessel: z.wert,
      };
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        einstellungenProvider.overrideWith((ref) => einstellungen.stream),
      ]);
      container!.listen(abschlussvorlageProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);

      final fertig = sobald(abschlussvorlageProvider, (v) => v.hasValue && !v.value!.laedtNeu);
      einstellungen.add(werte);
      await fertig;

      // Das Planjahr liest die Einstellungen ohne Blick auf den Fehler und
      // behält den alten Wert – der Fehler kommt trotzdem an, über die
      // Quellen, die aus den Einstellungen rechnen. Der Dialog zeigt ihn dann.
      final gescheitert = sobald(abschlussvorlageProvider, (v) => v.hasError);
      einstellungen.addError(StateError('kaputt'));
      final v = await gescheitert;
      expect(v.error, isA<StateError>());
      expect(v.hasValue, isFalse);
      expect(container!.read(planjahrProvider), 2026);
    });
  });

  group('Zeile des Abschlusses', () {
    Future<Abschlussvorlage> mitStand() async {
      await position(19310);
      await standZumJahresende();
      anbieter(DateTime.utc(2027, 2, 14, 9, 30));
      return vorlage();
    }

    test('schreibt jede Spalte ausdrücklich', () async {
      final v = await mitStand();
      final z = abschlusszeile(
        v,
        const Abschlusseingabe(
          quelle: Archivquelle.plan,
          einnahmen: 0,
          ausgaben: 0,
          kontostandIst: 2480.30,
          steuer: 612,
          steuerStand: Ergebnisstand.vorlaeufig,
          nebenkosten: -84.2,
          nebenkostenStand: Ergebnisstand.endgueltig,
          notiz: 'Umzug',
        ),
      );

      // Keine Spalte fehlt – sonst bliebe beim Ersetzen ein alter Wert stehen.
      expect(z.toColumns(false).keys.toSet(), db.jahre.$columns.map((c) => c.name).toSet());
      expect(z.jahr.value, 2026);
      expect((z.einnahmen.value, z.ausgaben.value), (0.0, 0.0));
      expect((z.gesamtvermoegen.value, z.schulden.value), (71900.0, 11320.15));
      expect((z.liquide.value, z.sparzieleAngespart.value), (18900.0, 6550.0));
      expect(z.standZum.value, DateTime.utc(2026, 12, 31));
      expect((z.steuerErgebnis.value, z.steuerSchaetzung.value, z.steuerVorlaeufig.value),
          (612.0, 612.0, true));
      expect(
        (
          z.nebenkostenErgebnis.value,
          z.nebenkostenSchaetzung.value,
          z.nebenkostenVorlaeufig.value,
        ),
        (-84.2, null, false),
      );
      expect((z.zinskosten.value, z.tilgung.value, z.versicherungsbeitraege.value),
          (v.abschluss.zinskosten, v.abschluss.tilgung, v.abschluss.versicherungsbeitraege));
      expect(z.notiz.value, 'Umzug');
      expect(z.planEinnahmen.value, v.abschluss.zeile(PlanIstArt.einnahmen).plan);
      // Ohne Monat mit Ist-Daten bleibt das Ist leer.
      expect((z.istEinnahmen.value, z.istAusgaben.value, z.istMonate.value), (null, null, 0));
      expect((z.quelle.value, z.istMaske.value, z.werteVonHand.value), ('plan', 0, false));
      expect(z.kontostandPlan.value, v.plan.kontostandJahresende);
      expect(z.kontostandIst.value, 2480.30);
      // Ohne Konto mit Anfangsstand kommt der Kontostand aus dem Vermögen: keine Quelle.
      expect(z.kontostandQuelle, const Value<String?>(null));
      // Den Anfangssaldo setzt das Repository aus den Einstellungen.
      expect(z.anfangssaldo, const Value<double?>(null));
      expect(z.abgeschlossenAm.value, DateTime.utc(2027, 2, 14));
    });

    test('„von Hand“ ab einer Abweichung von 0,005 €', () async {
      final v = await mitStand();
      bool vonHand(double einnahmen, double ausgaben) => abschlusszeile(
            v,
            Abschlusseingabe(
              quelle: Archivquelle.ist,
              einnahmen: einnahmen,
              ausgaben: ausgaben,
              steuerStand: Ergebnisstand.entfaellt,
              nebenkostenStand: Ergebnisstand.entfaellt,
            ),
          ).werteVonHand.value!;

      expect(vonHand(0, 0), isFalse);
      expect(vonHand(0.004, -0.004), isFalse);
      expect(vonHand(0.005, 0), isTrue);
      expect(vonHand(0, -0.005), isTrue);
    });

    test('ohne Ergebnis und ohne Kontostand bleiben die Spalten leer', () async {
      final v = await mitStand();
      final z = abschlusszeile(
        v,
        const Abschlusseingabe(
          quelle: Archivquelle.ist,
          einnahmen: 0,
          ausgaben: 0,
          steuer: 99,
          steuerStand: Ergebnisstand.entfaellt,
          nebenkostenStand: Ergebnisstand.vorlaeufig,
        ),
      );
      expect(
        (z.steuerErgebnis.value, z.steuerSchaetzung.value, z.steuerVorlaeufig.value),
        (null, null, false),
      );
      expect((z.nebenkostenErgebnis.value, z.nebenkostenVorlaeufig.value), (null, true));
      expect(z.kontostandIst, const Value<double?>(null));
      expect(z.kontostandQuelle, const Value<String?>(null));
      expect((z.quelle.value, z.istMaske.value), ('ist', 4095));
    });
  });

  group('Ergebnis der Nebenkosten, das nur noch zu übernehmen ist', () {
    Future<void> archiviert({bool? vorlaeufig}) =>
        db.into(db.jahre).insert(JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 60000,
              ausgaben: 45000,
              gesamtvermoegen: 30000,
              schulden: 0,
              nebenkostenVorlaeufig: Value(vorlaeufig),
            ));

    Future<AsyncValue<Set<int>>> jahreJetzt() =>
        sobald(nebenkostenZuUebernehmenProvider, (w) => !w.isLoading);

    test('dieselbe Regel wie die Vorbelegung des Abschlusses, Schritt für Schritt', () async {
      await archiviert(vorlaeufig: true);
      anbieter(DateTime.utc(2027, 4, 20));
      expect((await jahreJetzt()).requireValue, isEmpty);

      await nebenkosten(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31));
      expect(await sobald(nebenkostenZuUebernehmenProvider, (w) => w.value?.isNotEmpty ?? false),
          const TypeMatcher<AsyncData<Set<int>>>());
      expect(container!.read(nebenkostenZuUebernehmenProvider).requireValue, {2026});
      expect((await vorlage()).nebenkosten.stand, Ergebnisstand.endgueltig);

      // Ohne Kosten gibt es kein Ergebnis mehr, und der Abschluss schlüge es nicht vor.
      await db.update(db.nebenkostenpositionen).write(
            const NebenkostenpositionenCompanion(kostenHaus: Value(0)),
          );
      await sobald(nebenkostenZuUebernehmenProvider, (w) => w.value?.isEmpty ?? false);
      expect((await vorlage()).nebenkosten.stand, Ergebnisstand.vorlaeufig);
    });

    test('ein Jahr, das nicht vorläufig ist, zählt nicht', () async {
      await archiviert(vorlaeufig: false);
      await nebenkosten(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31));
      anbieter(DateTime.utc(2027, 4, 20));
      expect((await jahreJetzt()).requireValue, isEmpty);
    });

    test('nicht lesbare Abrechnungen sind nur mit einem vorläufigen Jahr ein Fehler', () async {
      await archiviert(vorlaeufig: true);
      final kaputt = nebenkostenuebersichtProvider
          .overrideWithValue(AsyncError(StateError('kaputt'), StackTrace.empty));
      anbieter(DateTime.utc(2027, 4, 20), dazu: [kaputt]);
      expect((await jahreJetzt()).hasError, isTrue);

      await db.update(db.jahre).write(const JahreCompanion(nebenkostenVorlaeufig: Value(false)));
      container!.dispose();
      anbieter(DateTime.utc(2027, 4, 20), dazu: [kaputt]);
      expect((await jahreJetzt()).requireValue, isEmpty);
    });
  });

  group('Kontostand aus den Konten', () {
    late int giro, haushalt, visa, tagesgeld;

    /// Ein Konto mit Anfangsstand am 01.01.2027; ohne [stand] ohne Anfangsstand.
    Future<int> konto(String name, String art, double? stand) =>
        db.into(db.konten).insert(KontenCompanion.insert(
              name: name,
              art: art,
              anfangsstand: Value(stand),
              anfangsstandAm: Value(stand == null ? null : DateTime.utc(2027)),
            ));

    Future<void> buchung(int konto, String typ, double betrag) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2027, 6, 10),
              beschreibung: typ,
              kategorie: typ == buchungstypEinnahme ? 'Gehalt' : 'Sonstiges',
              typ: typ,
              betrag: betrag,
              kontoId: Value(konto),
            ));

    Future<void> abgleich(int konto, double stand) =>
        db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
              kontoId: konto,
              datum: DateTime.utc(2027, 12, 31),
              kontostand: stand,
            ));

    /// Planjahr 2027 mit dem [anfangssaldo]. Giro (das Konto der neuen
    /// Datenbank) 2.000, Haushaltskonto 500, Visa −300 und Tagesgeld 10.000 am
    /// 01.01.2027 – zusammen 12.200 laut Bank am 31.12.2026. Im Jahr kommen
    /// 15.290, 100 und 3.600 dazu, die Visa geht um 70 weiter ins Minus:
    /// rechnerisch am 31.12.2027 17.290 / 600 / −370 / 13.600 = 31.120. Laut
    /// Bank stehen dort Giro 17.250, Haushaltskonto 600, Visa −350 (ohne
    /// [visaAbgleich] fehlt er) und Tagesgeld 13.600. Im Vermögen steht zum
    /// 31.12.2027 ein Kontostand von 18.000. Ohne [mitTagesgeldstand] fehlt
    /// dem Tagesgeld der Anfangsstand.
    Future<void> konten2027({
      double anfangssaldo = 12200,
      bool visaAbgleich = true,
      bool mitTagesgeldstand = true,
    }) async {
      await db.setzeEinstellung(Einstellung.planjahr, '2027');
      await db.setzeEinstellung(Einstellung.anfangssaldo, '$anfangssaldo');
      giro = (await (db.select(db.konten)..where((k) => k.bestand.equals(true))).getSingle()).id;
      await (db.update(db.konten)..where((k) => k.id.equals(giro))).write(KontenCompanion(
        anfangsstand: const Value(2000),
        anfangsstandAm: Value(DateTime.utc(2027)),
      ));
      haushalt = await konto('Haushaltskonto', kontoartGemeinschaftskonto, 500);
      visa = await konto('Visa', kontoartKreditkarte, -300);
      tagesgeld = await konto('Tagesgeld', kontoartTagesgeld, mitTagesgeldstand ? 10000 : null);
      await buchung(giro, buchungstypEinnahme, 15290);
      await buchung(haushalt, buchungstypEinnahme, 100);
      await buchung(visa, buchungstypAusgabe, 70);
      await buchung(tagesgeld, buchungstypEinnahme, 3600);
      await abgleich(giro, 17250);
      await abgleich(haushalt, 600);
      if (visaAbgleich) await abgleich(visa, -350);
      await abgleich(tagesgeld, 13600);
      await vermoegen.speichereStand(
        monat: DateTime.utc(2027, 12, 31),
        vermoegen: 50000,
        schulden: 0,
        kontostand: 18000,
      );
    }

    JahreCompanion zeileMit(Abschlussvorlage v, double? kontostand) => abschlusszeile(
          v,
          Abschlusseingabe(
            quelle: Archivquelle.plan,
            einnahmen: 0,
            ausgaben: 0,
            kontostandIst: kontostand,
            steuerStand: Ergebnisstand.entfaellt,
            nebenkostenStand: Ergebnisstand.entfaellt,
          ),
        );

    String? quelleBei(Abschlussvorlage v, double? kontostand) =>
        zeileMit(v, kontostand).kontostandQuelle.value;

    test('ohne Konto mit Anfangsstand: der Stand aus dem Vermögen, kein Vergleich', () async {
      await position(19310);
      await standZumJahresende();
      anbieter(DateTime.utc(2027, 2, 14));

      final v = await vorlage();
      final k = v.kontostandVorbelegung;
      expect((k.herkunft, k.wert, k.angebot, k.zaehlt),
          (Kontostandherkunft.vermoegen, 2480.30, null, false));
      expect(k.ohneStand, isEmpty);
      expect(v.anfangssaldoAbweichung, isNull);
      expect(quelleBei(v, 2480.30), isNull);
    });

    test('ganz laut Bank: vorbelegt 31.100 aus den Konten, übernommen mit Quelle', () async {
      await konten2027();
      anbieter(DateTime.utc(2028, 1, 8));

      final v = await vorlage();
      final k = v.kontostandVorbelegung;
      expect(k.herkunft, Kontostandherkunft.konten);
      expect(k.wert, closeTo(31100, 0.001));
      expect((k.angebot, k.zaehlt), (null, true));
      expect(k.ohneStand, isEmpty);
      // Der Anfangssaldo 12.200 ist die Summe am 31.12.2026.
      expect(v.anfangssaldoAbweichung, isNull);

      expect(quelleBei(v, 31100), 'konten');
      expect(zeileMit(v, 31100).kontostandIst.value, 31100);
      // Auf den Cent: um einen Cent geändert ist es ein Wert von Hand.
      expect(quelleBei(v, 31100.01), isNull);
      expect(quelleBei(v, 31099.99), isNull);
      expect(quelleBei(v, 31100.004), 'konten');
      expect(quelleBei(v, null), isNull);
      // Der Stand im Vermögen ist hier nicht die Summe der Konten.
      expect(quelleBei(v, 18000), isNull);
    });

    test('nicht ganz laut Bank: vorbelegt 18.000 aus dem Vermögen, Angebot 31.080', () async {
      await konten2027(visaAbgleich: false);
      anbieter(DateTime.utc(2028, 1, 8));

      final v = await vorlage();
      final k = v.kontostandVorbelegung;
      expect((k.herkunft, k.wert, k.zaehlt), (Kontostandherkunft.vermoegen, 18000.0, true));
      expect(k.angebot!.wert, closeTo(31080, 0.001));
      expect(k.angebot!.rechnerisch, [(id: visa, name: 'Visa')]);
      expect(k.ohneStand, isEmpty);

      expect(quelleBei(v, 31080), 'konten');
      expect(quelleBei(v, 31080.01), isNull);
      expect(quelleBei(v, 18000), isNull);
      // Die rechnerische Summe ist weder Vorbelegung noch Angebot.
      expect(quelleBei(v, 31120), isNull);
    });

    test('vor dem Jahresende gibt es kein Angebot', () async {
      await konten2027(visaAbgleich: false);
      anbieter(DateTime.utc(2027, 12, 20));

      final v = await vorlage();
      final k = v.kontostandVorbelegung;
      expect((k.herkunft, k.wert, k.angebot, k.zaehlt),
          (Kontostandherkunft.vermoegen, 18000.0, null, true));
      expect(quelleBei(v, 31080), isNull);
    });

    test('fehlt einem Konto der Anfangsstand: die Konten statt eines Angebots', () async {
      await konten2027(mitTagesgeldstand: false);
      anbieter(DateTime.utc(2028, 1, 8));

      final v = await vorlage();
      final k = v.kontostandVorbelegung;
      expect((k.herkunft, k.wert, k.angebot, k.zaehlt),
          (Kontostandherkunft.vermoegen, 18000.0, null, true));
      expect(k.ohneStand, [(id: tagesgeld, name: 'Tagesgeld')]);
      // Auch der Anfangssaldo lässt sich dann nicht vergleichen.
      expect(v.anfangssaldoAbweichung, isNull);
      expect(quelleBei(v, 18000), isNull);
    });

    test('der Anfangssaldo weicht von der Summe am 31.12. des Vorjahres ab', () async {
      await konten2027(anfangssaldo: 2000);
      anbieter(DateTime.utc(2028, 1, 8));

      final a = (await vorlage()).anfangssaldoAbweichung!;
      expect((a.summeCent, a.abweichungCent, a.lautBank), (1220000, 1020000, true));
      expect(a.summe, closeTo(12200, 0.001));
      expect(a.beginnenSpaeter, isEmpty);
    });

    test('um einen Cent daneben ist schon eine Abweichung', () async {
      await konten2027(anfangssaldo: 12199.99);
      anbieter(DateTime.utc(2028, 1, 8));
      expect((await vorlage()).anfangssaldoAbweichung!.abweichungCent, 1);
    });

    test('je Jahr: auch für ein Jahr vor dem Planjahr', () async {
      await konten2027();
      await db.setzeEinstellung(Einstellung.planjahr, '2028');
      anbieter(DateTime.utc(2028, 3, 1));

      final k = (await sobald(kontostandVorbelegungFuerProvider(2027), (k) => k.hasValue))
          .requireValue;
      expect((k.herkunft, k.zaehlt), (Kontostandherkunft.konten, true));
      expect(k.wert, closeTo(31100, 0.001));
      // Ein Jahr, an dessen Ende noch kein Konto zählt: wie vor den Konten, ohne Stand leer.
      final frueher = (await sobald(kontostandVorbelegungFuerProvider(2025), (k) => k.hasValue))
          .requireValue;
      expect((frueher.herkunft, frueher.wert, frueher.zaehlt),
          (Kontostandherkunft.vermoegen, null, false));
    });

    for (final quelle in ['Konten', 'Abgleiche']) {
      test('lädt, solange die $quelle laden, und meldet laedtNeu beim Neuladen', () async {
        final konten = StreamController<List<KontoZeile>>.broadcast();
        final abgleiche = StreamController<List<KontoabgleichZeile>>.broadcast();
        addTearDown(konten.close);
        addTearDown(abgleiche.close);
        final ausKonten = quelle == 'Konten';
        await konten2027();
        final kontenJetzt = await db.select(db.konten).get();
        final abgleicheJetzt = await db.select(db.kontoabgleiche).get();
        anbieter(DateTime.utc(2028, 1, 8), dazu: [
          if (ausKonten) kontenProvider.overrideWith((ref) => konten.stream),
          if (!ausKonten) kontoabgleicheProvider.overrideWith((ref) => abgleiche.stream),
        ]);
        container!.listen(abschlussvorlageProvider, (_, _) {});
        await sobald(archivjahreProvider, (a) => a.hasValue);
        await sobald(vermoegensstaendeProvider, (a) => a.hasValue);
        await sobald(buchungenProvider, (a) => a.hasValue);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(container!.read(abschlussvorlageProvider).hasValue, isFalse);

        void senden() =>
            ausKonten ? konten.add(kontenJetzt) : abgleiche.add(abgleicheJetzt);
        final fertig = sobald(abschlussvorlageProvider, (v) => v.hasValue);
        senden();
        final v = (await fertig).requireValue;
        expect(v.laedtNeu, isFalse);
        expect(v.kontostandVorbelegung.wert, closeTo(31100, 0.001));

        container!.invalidate(ausKonten ? kontenProvider : kontoabgleicheProvider);
        final neu = await sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu ?? false);
        expect(neu.requireValue.kontostandVorbelegung.herkunft, Kontostandherkunft.konten);

        final wieder = sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu == false);
        senden();
        await wieder;
      });
    }

    test('ein Fehler beim Lesen der Konten ist ein Fehler der Vorlage', () async {
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        kontenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      final v = await sobald(abschlussvorlageProvider, (v) => v.hasError);
      expect(v.error, isA<StateError>());
    });

    test('ein Fehler beim Lesen der Abgleiche ist ein Fehler der Vorlage', () async {
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        kontoabgleicheProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
      ]);
      final v = await sobald(abschlussvorlageProvider, (v) => v.hasError);
      expect(v.error, isA<StateError>());
    });
  });

  group('Ist eines Jahres', () {
    test('aus Buchungen und Zahlungen', () async {
      final buchungen = BuchungenRepository(db);
      await buchungen.speichern(BuchungenCompanion.insert(
        datum: DateTime.utc(2025, 3, 5),
        typ: buchungstypEinnahme,
        betrag: 2000,
        kategorie: 'Gehalt',
        beschreibung: 'Lohn',
      ));
      await buchungen.speichern(BuchungenCompanion.insert(
        datum: DateTime.utc(2026, 3, 5),
        typ: 'Ausgabe',
        betrag: 99,
        kategorie: 'Lebensmittel',
        beschreibung: 'Markt',
      ));
      anbieter(DateTime.utc(2027, 2, 14));

      final ist = (await sobald(istjahrProvider(2025), (i) => i.hasValue)).requireValue;
      expect((ist.jahr, ist.einnahmen, ist.ausgaben, ist.istMonate), (2025, 2000.0, 0.0, 1));
      expect(ist.monate[2], Monatsdaten.buchungen);
    });
  });

  group('Rücknahme', () {
    /// Schließt 2026 am 10.01.2027 ab; das Planjahr steht danach auf 2027.
    Future<void> abschliessen() async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '1500');
      await jahre.jahrAbschliessen(
        werte: JahreCompanion(
          jahr: const Value(2026),
          einnahmen: const Value(1),
          ausgaben: const Value(2),
          gesamtvermoegen: const Value(3),
          schulden: const Value(4),
          abgeschlossenAm: Value(DateTime.utc(2027, 1, 10)),
        ),
        anfangssaldo: 2480.30,
        steuerErwartung: keineErwartung,
      );
    }

    Future<Ruecknahme?> ruecknahme() async {
      // Erst wenn alle Ströme da sind, ist `null` eine Antwort.
      await sobald(sparzieluebersichtProvider, (s) => s.hasValue);
      await sobald(einstellungenProvider, (e) => e.hasValue);
      await sobald(archivjahreProvider, (a) => a.hasValue);
      await sobald(vermoegensstaendeProvider, (a) => a.hasValue);
      return container!.read(ruecknahmeProvider);
    }

    test('ohne Merkwert nichts', () async {
      anbieter(DateTime.utc(2027, 1, 10));
      expect(await ruecknahme(), isNull);
      expect(container!.read(zuruecknehmbaresJahrProvider), isNull);
    });

    test('nach dem Abschluss: das Jahr, der Anfangssaldo von jetzt', () async {
      await abschliessen();
      anbieter(DateTime.utc(2027, 1, 10));

      final r = await sobald(ruecknahmeProvider, (r) => r != null);
      expect(r!.vorher.jahr, 2026);
      expect(r.vorher.anfangssaldo, '1500');
      expect(r.anfangssaldoJetzt, 2480.30);
      // Nichts festzuhalten: Es folgt kein Stand.
      expect(r.standFolgt, isFalse);
      expect(container!.read(zuruecknehmbaresJahrProvider), 2026);
    });

    test('nicht, solange offen ist, auf wen das Jahr bei der Steuer wartet', () async {
      await abschliessen();
      for (final (wert, da) in <(AsyncValue<Steuererwartung>, bool)>[
        (const AsyncLoading(), false),
        (AsyncError('kaputt', StackTrace.empty), false),
        (const AsyncData(keineErwartung), true),
      ]) {
        anbieter(DateTime.utc(2027, 1, 10), dazu: [
          steuererwartungProvider(2026).overrideWithValue(wert),
        ]);
        if (da) {
          expect((await sobald(ruecknahmeProvider, (r) => r != null))!.vorher.jahr, 2026);
        } else {
          expect(await ruecknahme(), isNull);
        }
        container!.dispose();
      }
      container = null;
    });

    test('nicht mit dem Planjahr des Abschlusses und nicht ohne seine Zeile', () async {
      await abschliessen();
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      anbieter(DateTime.utc(2027, 1, 10));
      expect(await ruecknahme(), isNull);

      container!.dispose();
      await db.setzeEinstellung(Einstellung.planjahr, '2027');
      await jahre.loescheJahr(2026);
      anbieter(DateTime.utc(2027, 1, 10));
      expect(await ruecknahme(), isNull);
      expect(container!.read(zuruecknehmbaresJahrProvider), isNull);
    });

    test('ein unlesbarer Merkwert heißt: nichts zurückzunehmen', () async {
      await abschliessen();
      await db.setzeEinstellung(Einstellung.abschlussVorher, '{kaputt');
      anbieter(DateTime.utc(2027, 1, 10));
      expect(await ruecknahme(), isNull);
    });

    test('der Stand folgt im Januar danach, wenn etwas festzuhalten ist', () async {
      await abschliessen();
      await position(19310);
      anbieter(DateTime.utc(2027, 1, 10));
      expect((await sobald(ruecknahmeProvider, (r) => r != null))!.standFolgt, isTrue);
    });

    test('der Stand folgt nicht, wenn es ihn gibt, das Jahr gemerkt ist oder später', () async {
      await abschliessen();
      await position(19310);

      await standZumJahresende();
      anbieter(DateTime.utc(2027, 1, 10));
      expect((await sobald(ruecknahmeProvider, (r) => r != null))!.standFolgt, isFalse);
      container!.dispose();

      await vermoegen.loescheStand(DateTime.utc(2026, 12, 31));
      await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
      anbieter(DateTime.utc(2027, 1, 10));
      expect((await sobald(ruecknahmeProvider, (r) => r != null))!.standFolgt, isFalse);
      container!.dispose();

      await db.setzeEinstellung(Einstellung.jahresendstandJahr, '');
      anbieter(DateTime.utc(2028, 1, 10));
      expect((await sobald(ruecknahmeProvider, (r) => r != null))!.standFolgt, isFalse);
    });

    test('der Stand folgt nicht, wenn eine Zeile wiederkommt', () async {
      await jahre.speichereJahr(JahreCompanion.insert(
        jahr: const Value(2026),
        einnahmen: 1,
        ausgaben: 2,
        gesamtvermoegen: 3,
        schulden: 4,
      ), steuerErwartung: keineErwartung);
      await abschliessen();
      await position(19310);
      anbieter(DateTime.utc(2027, 1, 10));

      final r = await sobald(ruecknahmeProvider, (r) => r != null);
      expect(r!.vorher.zeileBisher?.einnahmen, 1);
      expect(r.standFolgt, isFalse);
    });

    test('null, solange eine Quelle lädt, neu lädt oder einen Fehler hat', () async {
      await abschliessen();
      final strom = StreamController<List<JahrZeile>>.broadcast();
      addTearDown(strom.close);
      anbieter(DateTime.utc(2027, 1, 10), dazu: [
        archivjahreProvider.overrideWith((ref) => strom.stream),
      ]);
      // Wie das Jahresblatt: Wer den Anbieter beobachtet, hält seine Quellen wach.
      container!.listen(ruecknahmeProvider, (_, _) {});
      final zeilen = await jahre.beobachteJahre().first;

      // Lädt noch.
      await sobald(einstellungenProvider, (e) => e.hasValue);
      await sobald(vermoegensstaendeProvider, (e) => e.hasValue);
      await sobald(sparzieluebersichtProvider, (e) => e.hasValue);
      expect(container!.read(ruecknahmeProvider), isNull);

      var da = sobald(zuruecknehmbaresJahrProvider, (j) => j != null);
      strom.add(zeilen);
      expect(await da, 2026);

      // Lädt neu: Der alte Wert ist noch da, zählt aber nicht.
      container!.invalidate(archivjahreProvider);
      expect(await sobald(zuruecknehmbaresJahrProvider, (j) => j == null), isNull);
      expect(container!.read(archivjahreProvider).hasValue, isTrue);

      da = sobald(zuruecknehmbaresJahrProvider, (j) => j != null);
      strom.add(zeilen);
      expect(await da, 2026);

      // Fehler.
      strom.addError(StateError('kaputt'));
      expect(await sobald(ruecknahmeProvider, (r) => r == null), isNull);
      expect(container!.read(archivjahreProvider).hasError, isTrue);
    });
  });

  group('Versicherungsbeiträge im Planjahr', () {
    Future<void> versicherung({
      String kategorie = 'Versicherungen',
      double betrag = 20,
      String status = 'Aktiv',
      DateTime? beginn,
      DateTime? endetAm,
    }) =>
        db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Privathaftpflicht',
              kategorie: kategorie,
              betrag: betrag,
              intervall: 'monatlich',
              status: Value(status),
              beginn: Value(beginn),
              endetAm: Value(endetAm),
            ));

    Future<double?> beitraege(DateTime stichtag) async {
      anbieter(stichtag);
      final abschluss = await sobald(jahresabschlussProvider, (a) => a.hasValue);
      return abschluss.requireValue.versicherungsbeitraege;
    }

    test('eine Versicherung, die erst nach dem Planjahr beginnt, kostet darin nichts', () async {
      await versicherung(beginn: DateTime.utc(2027, 2, 1));
      expect(await beitraege(DateTime.utc(2027, 1, 7)), closeTo(0, 0.001));
    });

    test('eine, die im Planjahr beginnt, zählt ihre Monate darin', () async {
      await versicherung(beginn: DateTime.utc(2026, 7, 1));
      expect(await beitraege(DateTime.utc(2027, 1, 7)), closeTo(120, 0.001));
    });

    test('eine gekündigte mit Ende am 31.12. zählt das ganze Planjahr', () async {
      await versicherung(status: 'Gekündigt', endetAm: DateTime.utc(2026, 12, 31));
      expect(await beitraege(DateTime.utc(2027, 1, 7)), closeTo(240, 0.001));
    });

    test('die Kategorie zählt ohne Rücksicht auf Groß- und Kleinschreibung', () async {
      await versicherung(kategorie: 'versicherungen', betrag: 10);
      expect(await beitraege(DateTime.utc(2027, 1, 7)), closeTo(120, 0.001));
    });

    test('ohne Versicherungsverträge ist der Wert 0, nicht leer', () async {
      expect(await beitraege(DateTime.utc(2027, 1, 7)), 0);
    });

    test('die Mappe: genau die Summe der Monate, Vertrag für Vertrag', () async {
      await ladeMappe(db);
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      expect(await beitraege(DateTime.utc(2026, 12, 3)), equals(1723.0));
    });

    test('die Vorlage wartet nicht auf den Versicherungscheck', () async {
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        versicherungsuebersichtProvider.overrideWithValue(const AsyncLoading()),
      ]);
      final v = await vorlage();
      expect(v.abschluss.versicherungsbeitraege, 0);
    });

    test('lädt der Strom der Beitragsänderungen neu, meldet die Vorlage laedtNeu', () async {
      final strom = StreamController<List<BeitragsaenderungZeile>>.broadcast();
      addTearDown(strom.close);
      anbieter(DateTime.utc(2027, 2, 14), dazu: [
        beitragsaenderungenProvider.overrideWith((ref) => strom.stream),
      ]);
      container!.listen(abschlussvorlageProvider, (_, _) {});
      // Ohne Beitragsänderungen fehlt die Vertragsübersicht und mit ihr die Vorlage.
      await sobald(archivjahreProvider, (a) => a.hasValue);
      expect(container!.read(abschlussvorlageProvider).hasValue, isFalse);

      final fertig = sobald(abschlussvorlageProvider, (v) => v.hasValue);
      strom.add(const []);
      expect((await fertig).requireValue.laedtNeu, isFalse);

      container!.invalidate(beitragsaenderungenProvider);
      final neu = await sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu ?? false);
      expect(neu.requireValue.abschluss.jahr, 2026);

      final wieder = sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu == false);
      strom.add(const []);
      await wieder;
    });
  });
}
