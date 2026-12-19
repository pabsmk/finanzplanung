import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart' show zahlungsartKreditrate;
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/umbuchungspaare_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'beispielhaushalt.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  ProviderContainer anbieter({List<Override> dazu = const []}) {
    container?.dispose();
    return container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      ...dazu,
    ]);
  }

  /// Der Wert des Anbieters, nachdem alle Ströme angekommen sind.
  Future<AsyncValue<Map<int, Gegenseite>>> lies(ProviderContainer c) async {
    final abo = c.listen(gegenseitenProvider, (_, _) {});
    addTearDown(abo.close);
    for (var i = 0; i < 100 && c.read(gegenseitenProvider).isLoading; i++) {
      await pumpEventQueue();
    }
    return c.read(gegenseitenProvider);
  }

  Future<Map<int, Gegenseite>> gegenseiten() async => (await lies(anbieter())).requireValue;

  Future<int> tagesgeld() => db.into(db.konten).insert(
      KontenCompanion.insert(name: 'Tagesgeld', art: kontoartTagesgeld, position: const Value(1)));

  Future<int> buchung(int? konto, DateTime datum, String typ, double betrag, {int? gegenkonto}) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum,
            beschreibung: 'Umbuchung',
            kategorie: buchungskategorieUmbuchung,
            typ: typ,
            betrag: betrag,
            kontoId: Value(konto),
            gegenkontoId: Value(gegenkonto),
          ));

  Future<int> zahlung(int? konto, DateTime datum, double betrag,
          {String zahlungsart = zahlungsartVertrag}) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsart,
            zuordnung: 'Sparplan',
            betrag: betrag,
            kontoId: Value(konto),
          ));

  group('Laden und Fehler', () {
    for (final quelle in ['Buchungen', 'Zahlungen', 'Konten']) {
      test('solange die $quelle keinen Wert haben, lädt er', () async {
        final nie = StreamController<Never>();
        addTearDown(() => unawaited(nie.close()));
        final c = anbieter(dazu: [
          switch (quelle) {
            'Buchungen' => buchungenProvider.overrideWith((ref) => nie.stream),
            'Zahlungen' => alleZahlungenProvider.overrideWith((ref) => nie.stream),
            _ => kontenProvider.overrideWith((ref) => nie.stream),
          },
        ]);
        final abo = c.listen(gegenseitenProvider, (_, _) {});
        addTearDown(abo.close);
        for (var i = 0; i < 50; i++) {
          await pumpEventQueue();
        }
        expect(c.read(gegenseitenProvider), isA<AsyncLoading<Map<int, Gegenseite>>>());
      });
    }

    test('er reicht den ersten Fehler in der Reihenfolge Buchungen, Zahlungen, Konten weiter',
        () async {
      Override fehler(String welche) => switch (welche) {
            'Buchungen' =>
              buchungenProvider.overrideWith((ref) => Stream.error(StateError(welche))),
            'Zahlungen' =>
              alleZahlungenProvider.overrideWith((ref) => Stream.error(StateError(welche))),
            _ => kontenProvider.overrideWith((ref) => Stream.error(StateError(welche))),
          };
      Future<String> erster(List<String> welche) async {
        final wert = await lies(anbieter(dazu: [for (final w in welche) fehler(w)]));
        expect(wert.hasError, isTrue);
        return (wert.error! as StateError).message;
      }

      expect(await erster(['Konten', 'Zahlungen', 'Buchungen']), 'Buchungen');
      expect(await erster(['Konten', 'Zahlungen']), 'Zahlungen');
      expect(await erster(['Konten']), 'Konten');
    });

    test('ohne Buchungen ist die Zuordnung leer', () async {
      expect(await gegenseiten(), isEmpty);
    });
  });

  group('Paare', () {
    test('zwei Buchungen stehen in beiden Richtungen da, mit Vorzeichen auf ihrem Konto',
        () async {
      final tg = await tagesgeld();
      final ab = await buchung(1, tag(2026, 5, 4), buchungstypUmbuchungAbgang, 250,
          gegenkonto: tg);
      final zu = await buchung(tg, tag(2026, 5, 5), buchungstypUmbuchungZugang, 250,
          gegenkonto: 1);
      expect(await gegenseiten(), {
        ab: (id: zu, zahlung: false, kontoId: tg, datum: tag(2026, 5, 5), betrag: 250.0),
        zu: (id: ab, zahlung: false, kontoId: 1, datum: tag(2026, 5, 4), betrag: -250.0),
      });
    });

    test('nur enge Paare: sechs Tage zwischen Giro und Tagesgeld zählen nicht', () async {
      final tg = await tagesgeld();
      await buchung(1, tag(2026, 5, 1), buchungstypUmbuchungAbgang, 250, gegenkonto: tg);
      await buchung(tg, tag(2026, 5, 7), buchungstypUmbuchungZugang, 250, gegenkonto: 1);
      expect(await gegenseiten(), isEmpty);
    });

    test('eine Zahlung ist nie Schlüssel, auch wenn ihre id einer Buchung gehört', () async {
      final tg = await tagesgeld();
      final andere = await buchung(1, tag(2026, 5, 1), buchungstypAusgabe, 80);
      final z = await zahlung(1, tag(2026, 5, 3), 95);
      final zu = await buchung(tg, tag(2026, 5, 5), buchungstypUmbuchungZugang, 95,
          gegenkonto: 1);
      expect(z, andere);
      expect(await gegenseiten(), {
        zu: (id: z, zahlung: true, kontoId: 1, datum: tag(2026, 5, 3), betrag: -95.0),
      });
    });

    test('eine Kreditrate bildet kein Paar', () async {
      final tg = await tagesgeld();
      await zahlung(1, tag(2026, 5, 3), 95, zahlungsart: zahlungsartKreditrate);
      await buchung(tg, tag(2026, 5, 5), buchungstypUmbuchungZugang, 95, gegenkonto: 1);
      expect(await gegenseiten(), isEmpty);
    });

    test('ein Gegenkonto 0 heißt kein Gegenkonto', () async {
      final tg = await tagesgeld();
      await buchung(1, tag(2026, 5, 5), buchungstypUmbuchungAbgang, 60,
          gegenkonto: gegenkontoKeines);
      await buchung(tg, tag(2026, 5, 5), buchungstypUmbuchungZugang, 60, gegenkonto: 1);
      expect(await gegenseiten(), isEmpty);
    });

    test('eine Zeile ohne Kontospalte gehört zum Konto aus der Umstellung, ohne es zu keinem',
        () async {
      final tg = await tagesgeld();
      final ab = await buchung(null, tag(2026, 5, 5), buchungstypUmbuchungAbgang, 60,
          gegenkonto: tg);
      final zu = await buchung(tg, tag(2026, 5, 5), buchungstypUmbuchungZugang, 60,
          gegenkonto: 1);
      final mitBestand = await gegenseiten();
      expect(mitBestand.keys.toSet(), {ab, zu});
      expect(mitBestand[zu]!.kontoId, 1);

      await db.update(db.konten).write(const KontenCompanion(bestand: Value(false)));
      expect(await gegenseiten(), isEmpty);
    });

    test('ein Zielkonto am Vertrag macht keine Gegenseite', () async {
      final tg = await tagesgeld();
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Sparplan',
            kategorie: 'Sparen & Vorsorge',
            betrag: 95,
            intervall: 'monatlich',
            zielkontoId: Value(tg),
          ));
      // Die Zahlung liegt einen Tag hinter dem engen Fenster.
      final abbuchung = tag(2026, 5, 1);
      final eingang = tag(2026, 5, 1 + gegenseitenfensterTage + 1);
      final z = await zahlung(1, abbuchung, 95);
      final zu = await buchung(tg, eingang, buchungstypUmbuchungZugang, 95, gegenkonto: 1);

      // Mit dem Zielkonto des Vertrags sind beide ein weites Paar …
      expect(
        umbuchungspaare(
          buchungen: [
            (id: zu, kontoId: tg, gegenkontoId: 1, typ: buchungstypUmbuchungZugang,
                vorzeichen: 1, datum: eingang, cent: 9500),
          ],
          zahlungen: [
            (id: z, kontoId: 1, datum: abbuchung, cent: 9500, zufluss: null, zielkontoId: tg,
                kreditrate: false),
          ],
          kontoarten: {1: kontoartGirokonto, tg: kontoartTagesgeld},
        ),
        [(buchungId: zu, andereId: z, andereIstZahlung: true, weit: true)],
      );
      // … aber keine Gegenseite: Der Anbieter kennt nur enge Paare.
      expect(await gegenseiten(), isEmpty);
    });
  });

  test('Beispielhaushalt: genau sechs Schlüssel aus drei Paaren', () async {
    final k = await legeBeispielhaushaltAn(db);
    final g = await gegenseiten();
    expect(g, hasLength(6));
    expect(g[6], (id: 11, zahlung: false, kontoId: k.haushalt, datum: tag(2026, 11, 2),
        betrag: 400.0));
    expect(g[11], (id: 6, zahlung: false, kontoId: k.giro, datum: tag(2026, 11, 2),
        betrag: -400.0));
    expect(g[7], (id: 24, zahlung: false, kontoId: k.tagesgeld, datum: tag(2026, 11, 3),
        betrag: 300.0));
    expect(g[24], (id: 7, zahlung: false, kontoId: k.giro, datum: tag(2026, 11, 3),
        betrag: -300.0));
    expect(g[8], (id: 20, zahlung: false, kontoId: k.visa, datum: tag(2026, 11, 14),
        betrag: 297.15));
    expect(g[20], (id: 8, zahlung: false, kontoId: k.giro, datum: tag(2026, 11, 14),
        betrag: -297.15));
  });
}
