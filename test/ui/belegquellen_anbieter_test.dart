// Welcher Steuerbeleg zu welcher Buchung oder Zahlung gehört, die Belege aus der
// laufenden Nebenkostenabrechnung und die Steuerjahre der Riester-Belege.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart' show kategorieRiester;
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'steuerumgebung.dart';

/// Hält Abfragen auf eine Tabelle zurück, bis der Test sie freigibt.
class _Schleuse extends QueryInterceptor {
  _Schleuse(this.tabelle);

  final String tabelle;
  final frei = Completer<void>();

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (RegExp('FROM "?$tabelle"?\\b').hasMatch(statement)) await frei.future;
    return executor.runSelect(statement, args);
  }
}

void main() {
  // Beim Wechsel stehen zwei Datenbanken nebeneinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Steuerumgebung u;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
  });
  tearDown(() => u.schliesse());

  Future<int> buchung({
    String typ = buchungstypAusgabe,
    double betrag = 480,
    DateTime? datum,
    AppDatenbank? in_,
  }) {
    final db = in_ ?? u.db;
    return db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum ?? tag(2026, 3, 12),
          beschreibung: 'Malerarbeiten Flur',
          kategorie: 'Wohnen',
          typ: typ,
          betrag: betrag,
        ));
  }

  Future<int> zahlung({
    String art = zahlungsartVertrag,
    double betrag = 85,
    DateTime? datum,
  }) =>
      u.db.into(u.db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum ?? tag(2026, 4, 1),
            zahlungsart: art,
            zuordnung: 'Hausreinigung',
            betrag: betrag,
          ));

  Future<int> beleg({
    String? herkunft,
    int? buchung,
    int? zahlung,
    DateTime? datum,
    AppDatenbank? in_,
  }) {
    final db = in_ ?? u.db;
    return db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: datum ?? tag(2026, 3, 12),
          beschreibung: 'Beleg',
          steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
          betrag: 480,
          herkunft: Value(herkunft),
          buchungId: Value(buchung),
          zahlungId: Value(zahlung),
        ));
  }

  Future<Belegquellen> quellen() {
    u.starte();
    return u.wert(belegquellenProvider);
  }

  /// Beleg → (Art, Nummer der Quelle).
  Map<int, (String, int)> jeBeleg(Belegquellen q) => {
        for (final MapEntry(key: beleg, value: quelle) in q.quelleZuBeleg.entries)
          beleg: switch (quelle) {
            Buchungsquelle() => ('Buchung', quelle.id),
            Zahlungsquelle() => ('Zahlung', quelle.id),
          },
      };

  Map<int, int> nummern(Map<int, Steuerbeleg> belege) =>
      belege.map((quelle, beleg) => MapEntry(quelle, beleg.id!));

  void keineQuelle(Belegquellen q) =>
      expect([q.quelleZuBeleg, q.belegZuBuchung, q.belegZuZahlung], everyElement(isEmpty));

  /// Liest [anbieter], tauscht die Datenbank gegen eine neue, die [fuelle]
  /// füllt, und hält dort [tabelle] zurück: Bis sie gelesen ist, darf nur der
  /// Ladezustand ohne Wert dastehen. Liefert den Wert davor und danach.
  Future<(T, T)> wechsel<T>(
    Provider<AsyncValue<T>> anbieter,
    String tabelle, {
    Future<void> Function(AppDatenbank neueDb)? fuelle,
  }) async {
    final schleuse = _Schleuse(tabelle);
    final neueDb = AppDatenbank(
      NativeDatabase.memory().interceptWith(schleuse),
      uhr: () => DateTime(2026, 12, 3, 8),
    );
    var db = u.db;
    final container = ProviderContainer(overrides: [
      datenbankProvider.overrideWith((ref) => db),
      stichtagProvider.overrideWithValue(tag(2026, 12, 3)),
    ]);
    addTearDown(() async {
      if (!schleuse.frei.isCompleted) schleuse.frei.complete();
      container.dispose();
      await neueDb.close();
    });
    final staende = <AsyncValue<T>>[];
    container.listen(anbieter, (_, neu) => staende.add(neu), fireImmediately: true);
    Future<T> fertig() async {
      for (var i = 0; i < 200; i++) {
        final w = container.read(anbieter);
        if (w.hasValue && !w.isLoading) return w.requireValue;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      throw StateError('Der Anbieter wurde nicht fertig.');
    }

    final vorher = await fertig();
    await fuelle?.call(neueDb);

    staende.clear();
    db = neueDb;
    container.invalidate(datenbankProvider);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final waehrend = container.read(anbieter);
    expect((waehrend.isLoading, waehrend.hasValue), (true, false));
    expect(staende.where((w) => w.hasValue && !w.isLoading), isEmpty);

    schleuse.frei.complete();
    return (vorher, await fertig());
  }

  group('Belegquellen', () {
    test('ohne Belege gibt es keine', () async {
      await buchung();
      await zahlung();
      final q = await quellen();
      keineQuelle(q);
      expect(q.alle, isEmpty);
    });

    test('Buchung und Zahlung stehen samt Datum und Betrag an ihrem Beleg', () async {
      // Damit Nummern von Buchung, Zahlung und Beleg auseinanderfallen.
      await buchung();
      final b = await buchung(betrag: 480.5, datum: tag(2027, 1, 4));
      final z = await zahlung(betrag: 85, datum: tag(2026, 4, 2));
      await beleg();
      await beleg();
      final zurBuchung = await beleg(herkunft: belegherkunftBuchung, buchung: b);
      final zurZahlung = await beleg(herkunft: belegherkunftZahlung, zahlung: z);

      final q = await quellen();
      expect(jeBeleg(q), {zurBuchung: ('Buchung', b), zurZahlung: ('Zahlung', z)});
      expect([nummern(q.belegZuBuchung), nummern(q.belegZuZahlung)], [
        {b: zurBuchung},
        {z: zurZahlung},
      ]);
      final ausBuchung = q.quelleZuBeleg[zurBuchung]! as Buchungsquelle;
      expect((ausBuchung.datum, ausBuchung.betrag, ausBuchung.buchung.beschreibung),
          (tag(2027, 1, 4), 480.5, 'Malerarbeiten Flur'));
      final ausZahlung = q.quelleZuBeleg[zurZahlung]! as Zahlungsquelle;
      expect((ausZahlung.datum, ausZahlung.betrag, ausZahlung.zahlung.zuordnung),
          (tag(2026, 4, 2), 85, 'Hausreinigung'));
      expect((q.belegZuBuchung[b]!.buchungId, q.belegZuBuchung[b]!.zahlungId), (b, null));
      expect((q.belegZuZahlung[z]!.buchungId, q.belegZuZahlung[z]!.zahlungId), (null, z));
    });

    test('die Buchung geht vor der Zahlung; eine Umbuchung zählt nicht', () async {
      final z = await zahlung();
      final jeTyp = {
        for (final typ in [...bekannteBuchungstypen, 'Unbekannt']) typ: await buchung(typ: typ),
      };
      final belege = {
        for (final MapEntry(key: typ, value: b) in jeTyp.entries)
          typ: await beleg(herkunft: belegherkunftZahlung, buchung: b, zahlung: z),
      };
      final q = await quellen();
      expect(jeBeleg(q), {
        for (final typ in jeTyp.keys)
          belege[typ]!: typ == buchungstypUmbuchungAbgang || typ == buchungstypUmbuchungZugang
              ? ('Zahlung', z)
              : ('Buchung', jeTyp[typ]!),
      });
      expect(q.belegZuBuchung.keys, isNot(contains(jeTyp[buchungstypUmbuchungAbgang])));
      expect(q.zahlZuZahlungen([z]), 2);
    });

    test('tote Verweise, Umbuchung und Kreditzahlung: der Beleg steht nur in „alle“', () async {
      final umbuchung = await buchung(typ: buchungstypUmbuchungAbgang);
      final rate = await zahlung(art: zahlungsartKreditrate);
      final tilgung = await zahlung(art: zahlungsartSondertilgung);
      final belege = [
        await beleg(herkunft: belegherkunftBuchung, buchung: 77),
        await beleg(herkunft: belegherkunftZahlung, zahlung: 88),
        await beleg(herkunft: belegherkunftBuchung, buchung: umbuchung),
        await beleg(herkunft: belegherkunftZahlung, zahlung: rate),
        await beleg(herkunft: belegherkunftZahlung, zahlung: tilgung),
        await beleg(),
      ];
      final q = await quellen();
      keineQuelle(q);
      expect(q.zahlZuZahlungen([88, rate, tilgung]), 0);
      expect([for (final b in q.alle) b.id], belege.reversed);
    });

    test('ein Beleg aus der Nebenkostenabrechnung hat nie eine Quelle', () async {
      final b = await buchung();
      final z = await zahlung();
      await beleg(herkunft: belegherkunftNebenkosten, buchung: b, zahlung: z);
      final q = await quellen();
      keineQuelle(q);
      expect(q.alle.single.herkunft, belegherkunftNebenkosten);
    });

    test('bei mehreren Belegen zur selben Quelle gilt der mit der kleinsten Nummer', () async {
      final b = await buchung();
      final z = await zahlung();
      // Der erste ist einmal der jüngste und einmal der älteste.
      final belege = [
        await beleg(buchung: b, datum: tag(2026, 5, 1)),
        await beleg(buchung: b, datum: tag(2026, 4, 1)),
        await beleg(zahlung: z, datum: tag(2026, 1, 1)),
        await beleg(zahlung: z, datum: tag(2026, 2, 1)),
      ];
      final q = await quellen();
      expect([nummern(q.belegZuBuchung), nummern(q.belegZuZahlung)], [
        {b: belege[0]},
        {z: belege[2]},
      ]);
      // Eine Quelle haben trotzdem alle.
      expect(q.quelleZuBeleg.keys.toSet(), belege.toSet());
      expect([for (final x in q.alle) x.id], [belege[0], belege[1], belege[3], belege[2]]);
    });

    test('gezählt werden die Belege zu genau den genannten Zahlungen', () async {
      final b = await buchung();
      final z1 = await zahlung();
      final z2 = await zahlung();
      final z3 = await zahlung();
      expect(b, z1, reason: 'dieselbe Nummer auf beiden Seiten');
      await beleg(buchung: b);
      await beleg(zahlung: z2);
      await beleg(zahlung: z2);
      await beleg(zahlung: z3);
      final q = await quellen();
      expect(q.zahlZuZahlungen(const []), 0);
      expect(q.zahlZuZahlungen([z1]), 0);
      expect(q.zahlZuZahlungen([z2, z2]), 2);
      expect(q.zahlZuZahlungen([z1, z2, z3, 99]), 3);
    });

    test('wird die Buchung gelöscht, bleibt der Beleg ohne Quelle', () async {
      final b = await buchung();
      final id = await beleg(herkunft: belegherkunftBuchung, buchung: b);
      u.starte();
      expect((await u.wert(belegquellenProvider)).belegZuBuchung[b]!.id, id);
      // Ohne den Beleg zu lösen – so wie eine ältere App löscht.
      await (u.db.delete(u.db.buchungen)..where((x) => x.id.equals(b))).go();
      final ohne = await u.sobald(belegquellenProvider,
          (AsyncValue<Belegquellen> w) => w.value?.quelleZuBeleg.isEmpty ?? false);
      expect(ohne.requireValue.alle.single.id, id);
    });

    test('zählt die Quelle nicht mehr, meldet er es von selbst', () async {
      final b = await buchung();
      final kredit = await zahlung();
      final weg = await zahlung();
      final belege = [
        await beleg(herkunft: belegherkunftBuchung, buchung: b),
        await beleg(herkunft: belegherkunftZahlung, zahlung: kredit),
        await beleg(herkunft: belegherkunftZahlung, zahlung: weg),
      ];
      u.starte();
      u.container.listen(belegquellenProvider, (_, _) {});
      expect((await u.wert(belegquellenProvider)).quelleZuBeleg.keys, unorderedEquals(belege));

      // Jeweils ohne den Beleg zu lösen – so wie eine ältere App schreibt.
      Future<void> danach(List<int> mitQuelle) async {
        final q = await u.sobald(
            belegquellenProvider,
            (AsyncValue<Belegquellen> w) =>
                !w.isLoading && w.value?.quelleZuBeleg.length == mitQuelle.length);
        expect(q.requireValue.quelleZuBeleg.keys, unorderedEquals(mitQuelle));
        expect([for (final x in q.requireValue.alle) x.id], unorderedEquals(belege));
      }

      await (u.db.update(u.db.buchungen)..where((x) => x.id.equals(b)))
          .write(const BuchungenCompanion(typ: Value(buchungstypUmbuchungAbgang)));
      await danach(belege.sublist(1));
      await (u.db.update(u.db.zahlungen)..where((x) => x.id.equals(kredit)))
          .write(const ZahlungenCompanion(zahlungsart: Value(zahlungsartKreditrate)));
      await danach([belege.last]);
      await (u.db.delete(u.db.zahlungen)..where((x) => x.id.equals(weg))).go();
      await danach([]);
    });

    for (final strom in ['Buchungen', 'Zahlungen']) {
      test('ein Fehler bei den $strom lässt die Steuerübersicht stehen', () async {
        final b = await buchung();
        await u.lohn(2026, p1);
        await beleg(herkunft: belegherkunftBuchung, buchung: b);
        final buchungen = StreamController<List<BuchungZeile>>.broadcast();
        final zahlungen = StreamController<List<ZahlungZeile>>.broadcast();
        addTearDown(() {
          buchungen.close();
          zahlungen.close();
        });
        u.starte(dazu: [
          buchungenProvider.overrideWith((ref) => buchungen.stream),
          alleZahlungenProvider.overrideWith((ref) => zahlungen.stream),
        ]);
        final staende = <AsyncValue<Steueruebersicht>>[];
        u.container.listen(belegquellenProvider, (_, _) {});
        final vorher = await u.wert(steueruebersichtProvider);
        expect(vorher.belege.single.buchungId, b);
        u.container.listen(steueruebersichtProvider, (_, neu) => staende.add(neu));
        buchungen.add(const []);
        zahlungen.add(const []);
        await u.wert(belegquellenProvider);

        final fehler = StateError('$strom nicht lesbar');
        (strom == 'Buchungen' ? buchungen : zahlungen).addError(fehler);
        expect(await u.fehler(belegquellenProvider), same(fehler));
        expect(u.container.read(belegquellenProvider).hasValue, isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(staende, isEmpty);
        expect(u.container.read(steueruebersichtProvider).requireValue, same(vorher));
        expect(await u.wert(steuerquellenProvider(2026).select((w) => w.whenData((_) => true))),
            isTrue);
      });
    }

    test('auch Belege und Buchungen müssen lesbar sein', () async {
      u.starte(dazu: [
        buchungenProvider.overrideWith((ref) => Stream.error(StateError('Buchungen'))),
      ]);
      expect(await u.fehler(belegquellenProvider), isA<StateError>());
      u.starte(dazu: [
        steuerRepositoryProvider.overrideWithValue(
            GehaltenesSteuerRepository(u.db, 'belege', Future.error(StateError('Belege')))),
      ]);
      expect(await u.fehler(belegquellenProvider), isA<StateError>());
    });

    test('nicht lesbare Nebenkosten berühren sie nicht', () async {
      final b = await buchung();
      final id = await beleg(herkunft: belegherkunftBuchung, buchung: b);
      u.starte(dazu: [
        nebenkostenRepositoryProvider.overrideWithValue(GehaltenesNebenkostenRepository(
            u.db, 'abrechnungen', Future.error(StateError('Nebenkosten')))),
      ]);
      expect(await u.fehler(automatischeBelegeProvider), isA<StateError>());
      expect(nummern((await u.wert(belegquellenProvider)).belegZuBuchung), {b: id});
    });

    for (final tabelle in ['steuerbelege', 'buchungen', 'zahlungen']) {
      test('nach einem Wechsel der Datenbank lädt er, bis auch „$tabelle“ neu gelesen ist',
          () async {
        final alt = await buchung();
        await beleg(herkunft: belegherkunftBuchung, buchung: alt);
        late int neu;
        late int neuerBeleg;
        final (vorher, nachher) = await wechsel(
          belegquellenProvider,
          tabelle,
          fuelle: (neueDb) async {
            await buchung(in_: neueDb);
            neu = await buchung(in_: neueDb);
            await beleg(in_: neueDb);
            neuerBeleg = await beleg(herkunft: belegherkunftBuchung, buchung: neu, in_: neueDb);
          },
        );
        expect(nummern(vorher.belegZuBuchung), {alt: 1});
        expect(nummern(nachher.belegZuBuchung), {neu: neuerBeleg});
      });
    }
  });

  group('Automatische Belege', () {
    Future<List<Steuerbeleg>> automatische() {
      u.starte();
      return u.wert(automatischeBelegeProvider);
    }

    test('sie kommen aus der laufenden Abrechnung, egal für welches Steuerjahr', () async {
      await u.abrechnung(haushaltsnah: 300, handwerker: 120, zugang: tag(2025, 11, 14));
      final belege = await automatische();
      expect([
        for (final b in belege) (b.id, b.automatisch, b.datum, b.kategorie, b.betrag, b.steuerjahr),
      ], [
        for (final (art, betrag) in [
          (Paragraf35a.haushaltsnah, 300.0),
          (Paragraf35a.handwerker, 120.0),
        ])
          (null, true, tag(2025, 11, 14), belegtexte35a(art).kategorie, betrag, 2025),
      ]);
    });

    test('sie sind dieselben, mit denen die Schätzung ihres Jahres rechnet', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      final b = (await automatische()).single;
      final s = (await u.wert(steueruebersichtFuerProvider(2026))).belege.single;
      expect((b.beschreibung, b.kategorie, b.betrag, b.datum, b.notiz),
          (s.beschreibung, s.kategorie, s.betrag, s.datum, s.notiz));
    });

    test('ohne Abrechnung und ohne Zugang gibt es keine', () async {
      expect(await automatische(), isEmpty);
      await u.abrechnung(haushaltsnah: 300);
      expect(await automatische(), isEmpty);
    });

    test('nach dem Festhalten gibt es keine mehr, auch ohne die festgehaltenen', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      expect(await automatische(), hasLength(1));
      await NebenkostenRepository(u.db).halteParagraf35aFest(
        eckdatenId: 1,
        betraege: (await u.wert(paragraf35aStandProvider(1))).betraege,
        steuerjahr: 2026,
        am: tag(2026, 12, 3),
      );
      expect(await automatische(), isEmpty);
      expect((await u.wert(belegquellenProvider)).alle, hasLength(1));
      await u.db.delete(u.db.steuerbelege).go();
      expect(await automatische(), isEmpty);
    });

    for (final tabelle in ['nebenkosteneckdaten', 'nebenkostenpositionen', 'steuerbelege']) {
      test('nach einem Wechsel der Datenbank laden sie, bis auch „$tabelle“ neu gelesen ist',
          () async {
        await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
        final (vorher, nachher) = await wechsel(automatischeBelegeProvider, tabelle);
        expect(vorher.single.betrag, 300);
        expect(nachher, isEmpty);
      });
    }

    test('sind die festgehaltenen Belege nicht lesbar, sind sie ein Fehler', () async {
      await u.abrechnung(haushaltsnah: 300, zugang: tag(2026, 11, 14));
      u.starte(dazu: [
        nebenkostenRepositoryProvider.overrideWithValue(GehaltenesNebenkostenRepository(
            u.db, 'festgehaltene Belege', Future.error(StateError('Belege')))),
      ]);
      expect(await u.fehler(automatischeBelegeProvider), isA<StateError>());
      expect(u.container.read(automatischeBelegeProvider).hasValue, isFalse);
      // Die Abrechnung selbst hängt nicht daran.
      expect((await u.wert(nebenkostenuebersichtProvider)).lesbare.single.positionen, hasLength(1));
    });
  });

  group('Steuerjahre der Riester-Belege', () {
    Future<Set<int>> jahre() {
      u.starte();
      return u.wert(riesterbelegjahreProvider);
    }

    test('ohne Beleg keines, andere Kategorien zählen nicht', () async {
      expect(await jahre(), isEmpty);
      await u.beleg(tag(2026, 4, 1), 50);
      await u.beleg(tag(2025, 4, 1), 50, kategorie: 'Spenden & Mitgliedsbeiträge');
      expect(await jahre(), isEmpty);
    });

    test('jedes Jahr einmal; ein eigenes Steuerjahr geht vor dem Datum', () async {
      await u.beleg(tag(2025, 12, 31), 100, kategorie: kategorieRiester);
      await u.beleg(tag(2025, 1, 1), 100, kategorie: kategorieRiester);
      await u.beleg(tag(2028, 5, 1), 100, kategorie: kategorieRiester);
      expect(await jahre(), {2025, 2028});
      await u.beleg(tag(2027, 1, 4), 100, kategorie: kategorieRiester, steuerjahr: 2026);
      expect(await jahre(), {2025, 2026, 2028});
    });

    test('solange die Belege laden, gibt es keine Jahre', () async {
      await u.beleg(tag(2026, 4, 1), 100, kategorie: kategorieRiester);
      final frei = Completer<void>();
      u.starte(dazu: [
        steuerRepositoryProvider
            .overrideWithValue(GehaltenesSteuerRepository(u.db, 'belege', frei.future)),
      ]);
      u.container.listen(riesterbelegjahreProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final w = u.container.read(riesterbelegjahreProvider);
      expect((w.isLoading, w.hasValue), (true, false));
      frei.complete();
      expect(await u.wert(riesterbelegjahreProvider), {2026});
    });

    test('nicht lesbare Belege sind ein Fehler und nicht „keine“', () async {
      u.starte(dazu: [
        steuerRepositoryProvider.overrideWithValue(
            GehaltenesSteuerRepository(u.db, 'belege', Future.error(StateError('Belege')))),
      ]);
      expect(await u.fehler(riesterbelegjahreProvider), isA<StateError>());
      expect(u.container.read(riesterbelegjahreProvider).hasValue, isFalse);
    });
  });
}
