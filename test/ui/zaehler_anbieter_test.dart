// Was die Zähler aus ihren neuen Angaben machen – und dass sich ohne sie
// nichts ändert.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/abschlagsanhalt.dart';
import 'package:finanzplanung/domain/zaehler/jahresrechnung.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/erste_wohnung.dart';
import 'steuerumgebung.dart';

/// Liefert die Abrechnungen in umgekehrter Folge.
class _UmgekehrteAbrechnungen extends ZaehlerRepository {
  _UmgekehrteAbrechnungen(super.db);

  @override
  Stream<List<ZaehlerabrechnungZeile>> beobachteAbrechnungen() =>
      super.beobachteAbrechnungen().map((zeilen) => zeilen.reversed.toList());
}

void main() {
  late Steuerumgebung u;
  late ZaehlerRepository repo;
  late int wohnung;
  late int strom;

  setUp(() async {
    u = Steuerumgebung();
    await u.vorbereiten();
    repo = ZaehlerRepository(u.db);
    wohnung = await ersteWohnung(u.db);
    strom = await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Strom',
      medium: 'Strom',
      abrechnungsbeginn: Value(tag(2026, 1, 1)),
      standBeiBeginn: const Value(1000),
      objektId: Value(wohnung),
    ));
    await repo.speicherePreisstand(
      zaehlerId: strom,
      stand: Preisstand(
        gueltigAb: tag(2026, 1, 1),
        abschlagMonat: 80,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.3),
        ],
      ),
    );
    await repo.speichereStand(zaehlerId: strom, datum: tag(2026, 11, 1), stand: 3000);
    u.starte();
  });
  tearDown(() => u.schliesse());

  Future<List<ZaehlerMitStand>> alle() => u.wert(zaehleruebersichtProvider);
  Future<ZaehlerMitStand> zaehler() async => (await alle()).firstWhere((z) => z.zeile.id == strom);

  /// Schreibt am Repository vorbei; die Anbieter erfahren davon.
  Future<void> schreibe(String sql) =>
      u.db.customUpdate(sql, updates: u.db.allTables.toSet());

  Future<ZaehlerMitStand> nach(String sql) async {
    await schreibe(sql);
    u.starte();
    return zaehler();
  }

  /// Das ganze Ergebnis der Prognose.
  (Object?, Object?, Object?, Object?, Object?) zahlen(ZaehlerMitStand z) => (
        z.stand.verbrauchSeitBeginn,
        z.stand.abschlaegeJahr,
        z.stand.prognoseErgebnis,
        z.stand.status,
        z.stand.naechsteAblesung,
      );

  test('Abschläge: zwölf ohne Angabe, gesetzte zählen, Unsinniges gilt als leer', () async {
    final ohne = zahlen(await zaehler());
    expect(ohne.$2, 960);
    Future<double?> mit(int zahl) async =>
        (await nach('UPDATE preisstaende SET abschlaege_jahr = $zahl')).stand.abschlaegeJahr;
    expect(await mit(11), 880);
    expect(await mit(0), 0);
    for (final unsinn in [-3, 13, 99999]) {
      final z = await nach('UPDATE preisstaende SET abschlaege_jahr = $unsinn');
      expect(zahlen(z), ohne, reason: '$unsinn');
      expect(z.preisstaende.single.zeile.abschlaegeJahr, unsinn);
    }
  });

  test('die übrigen Angaben des Preisstands kommen im Preisverlauf an', () async {
    final vorher = await zaehler();
    final leer = vorher.preisstaende.single.stand;
    expect((leer.mitgeteiltAm, leer.bestandteile.single.zaehlwerk,
        leer.bestandteile.single.ohneAbzugszaehler), (null, null, null));
    await schreibe('UPDATE preisbestandteile SET zaehlwerk = 1');
    final z = await nach("UPDATE preisstaende SET mitgeteilt_am = '2026-10-15'");
    final stand = z.preisstaende.single.stand;
    expect((stand.mitgeteiltAm, stand.bestandteile.single.zaehlwerk), (tag(2026, 10, 15), 1));
    expect(zahlen(z), zahlen(vorher));
    final ohneAbzug = await nach('UPDATE preisbestandteile SET ohne_abzugszaehler = 1');
    expect(ohneAbzug.preisstaende.single.stand.bestandteile.single.ohneAbzugszaehler, true);
  });

  test('Ableseintervall: leer die Einstellung, 0 nie, sonst der eigene Wert', () async {
    Future<DateTime?> mit(String wert) async =>
        (await nach('UPDATE zaehler SET ableseintervall_tage = $wert')).stand.naechsteAblesung;
    final einstellung = (await zaehler()).stand.naechsteAblesung;
    expect(einstellung, tag(2026, 11, 1).add(const Duration(days: 35)));
    expect(await mit('NULL'), einstellung);
    expect(await mit('0'), null);
    expect(await mit('60'), tag(2026, 12, 31));
    for (final unsinn in ['-1', '367']) {
      expect(await mit(unsinn), einstellung, reason: unsinn);
    }
  });

  test('ein letzter Tag schließt ab, auch einer in der Zukunft', () async {
    final vorher = await zaehler();
    expect((vorher.istAbgeschlossen, vorher.jahresrechnung?.stufe != null), (false, true));
    for (final am in ['2026-11-30', '2026-12-31']) {
      final z = await nach("UPDATE zaehler SET abgeschlossen_am = '$am'");
      expect((z.istAbgeschlossen, z.jahresrechnung), (true, null));
    }
    expect(await alle(), hasLength(1), reason: 'er bleibt in der Übersicht');
  });

  test('welche Jahresabrechnungen fehlen, hängt am Stichtag', () async {
    Future<List<String>> fehlend(DateTime stichtag) async {
      u.starte(stichtag: stichtag);
      return [for (final z in ohneJahresabrechnung(await alle())) z.zeile.name];
    }

    expect(await fehlend(tag(2026, 12, 3)), isEmpty);
    expect((await zaehler()).jahresrechnung, isA<Jahresrechnungslage>());
    expect(await fehlend(tag(2027, 6, 1)), ['Strom']);
    await schreibe("UPDATE zaehler SET abgeschlossen_am = '2026-12-31'");
    expect(await fehlend(tag(2027, 6, 1)), isEmpty);
  });

  group('der Anteil des Haushalts', () {
    Future<ZaehlerMitStand> bei(String wohnform, String quote, String mitQuote) async {
      await schreibe(
          "UPDATE objekte SET wohnform = '$wohnform', quote = $quote");
      return nach('UPDATE zaehler SET mit_quote = $mitQuote');
    }

    test('gilt nur, wenn der Zähler mitzählt und die Wohnung ihn hat', () async {
      final ohne = await zaehler();
      expect((ohne.quote, ohne.haushalt(1264), ohne.wohnung?.id), (null, 1264, wohnung));
      final halb = await bei('Eigenheim', '0.5', '1');
      expect((halb.quote, halb.haushalt(1264)), (0.5, 632));
      expect(zahlen(halb), zahlen(ohne), reason: 'die Prognose bleibt voll');
      for (final (form, quote, mit) in [
        ('Eigenheim', '0.5', 'NULL'),
        ('Eigenheim', '0.5', '0'),
        ('Eigenheim', 'NULL', '1'),
        ('Eigenheim', '1.5', '1'),
        ('Miete', '0.5', '1'),
      ]) {
        expect((await bei(form, quote, mit)).quote, null, reason: '$form $quote $mit');
      }
    });

    test('eine festgehaltene Abrechnung behält ihren eigenen', () async {
      await repo.speichereAbrechnung(
        zaehlerId: strom,
        von: tag(2025, 1, 1),
        bis: tag(2025, 12, 31),
        anfangsstand: 0,
        endstand: 1000,
        kosten: 1264,
        quote: const Value(0.5),
      );
      final z = await bei('Eigenheim', '0.3333', '1');
      expect((z.quote, z.abrechnungen.single.quote), (0.3333, 0.5));
      expect(z.abrechnungen.single.zeile.kosten, 1264);
      for (final unsinn in ['0', '1', '-1', '1.5', 'NULL']) {
        final kaputt = await nach('UPDATE zaehlerabrechnungen SET quote = $unsinn');
        expect(kaputt.abrechnungen.single.quote, null, reason: unsinn);
      }
    });
  });

  test('ein Zähler ohne oder mit toter Wohnung bleibt und zählt voll', () async {
    await schreibe('UPDATE zaehler SET mit_quote = 1');
    for (final id in ['NULL', '99']) {
      final z = await nach('UPDATE zaehler SET objekt_id = $id');
      expect((z.wohnung, z.quote), (null, null));
    }
  });

  test('sind die Wohnungen nicht lesbar, bleiben die Zähler mit allen Zahlen', () async {
    final vorher = zahlen(await zaehler());
    u.starte(dazu: [
      wohnungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
    ]);
    final z = await zaehler();
    expect((z.wohnung, zahlen(z)), (null, vorher));
  });

  test('solange die Wohnungen laden, lädt die Übersicht', () async {
    final frei = Completer<void>();
    u.starte(dazu: [
      wohnungenProvider.overrideWith((ref) =>
          zurueckgehalten(ref.watch(wohnungenRepositoryProvider).beobachte(), frei.future)),
    ]);
    u.container.listen(zaehleruebersichtProvider, (_, _) {});
    await u.wert(einstellungenProvider);
    await pumpEventQueue();
    expect(u.container.read(zaehleruebersichtProvider), isA<AsyncLoading<Object?>>());
    frei.complete();
    expect((await zaehler()).wohnung?.id, wohnung);
  });

  group('der Verbrauch bis zur ersten Ablesung', () {
    /// Ein Zähler mit 10 € Grundpreis im Monat und den [ablesungen].
    Future<int> lege(
      List<(DateTime, double)> ablesungen, {
      double anfang = 1000,
      double arbeitspreis = 0.3,
      String medium = 'Strom',
      bool? mitQuote,
    }) async {
      final id = await repo.speichereZaehler(ZaehlerCompanion.insert(
        name: 'Zweiter',
        medium: medium,
        abrechnungsbeginn: Value(tag(2026, 1, 1)),
        standBeiBeginn: Value(anfang),
        mitQuote: Value(mitQuote),
        objektId: Value(wohnung),
      ));
      await repo.speicherePreisstand(
        zaehlerId: id,
        stand: Preisstand.einfach(
          gueltigAb: tag(2026, 1, 1),
          arbeitspreis: arbeitspreis,
          grundpreisMonat: 10,
          abschlagMonat: 80,
        ),
      );
      for (final (datum, stand) in ablesungen) {
        await repo.speichereStand(zaehlerId: id, datum: datum, stand: stand);
      }
      return id;
    }

    Future<void> rechneAb(
      int id,
      double anfangsstand,
      double endstand, {
      DateTime? von,
      DateTime? bis,
      Value<double?> quote = const Value.absent(),
    }) =>
        repo.speichereAbrechnung(
          zaehlerId: id,
          von: von ?? tag(2026, 1, 1),
          bis: bis ?? tag(2026, 12, 31),
          anfangsstand: anfangsstand,
          endstand: endstand,
          quote: quote,
        );

    Future<ZaehlerMitStand> lies(int id, {DateTime? stichtag, bool umgekehrt = false}) async {
      u.starte(stichtag: stichtag ?? tag(2027, 2, 10), dazu: [
        if (umgekehrt) zaehlerRepositoryProvider.overrideWithValue(_UmgekehrteAbrechnungen(u.db)),
      ]);
      return (await alle()).singleWhere((z) => z.zeile.id == id);
    }

    double? rund(double? wert) => wert == null ? null : (wert * 100).round() / 100;

    /// Verbrauch, Tage und Kosten je Ablesung, älteste zuerst.
    List<(double?, int?, double?)> zeilen(ZaehlerMitStand z) => [
          for (final a in z.ablesungen)
            (rund(a.verbrauch.verbrauch), a.verbrauch.tage, rund(a.verbrauch.gesamtkosten)),
        ];

    /// Der Verbrauch je Monat, nur die Monate mit einem.
    Map<int, double?> monate(ZaehlerMitStand z) => {
          for (final (i, v) in z.jahr.verbrauch.indexed)
            if (v != 0) i + 1: rund(v),
        };

    (double?, double?) summe(ZaehlerMitStand z) =>
        (rund(z.jahr.summeVerbrauch), rund(z.jahr.summeGesamtkosten));

    /// Alles, was „Ablesungen“ und „Verbrauch je Monat“ zeigen, ungerundet.
    (List<Object?>, List<Object?>) anzeige(ZaehlerMitStand z) => (
          [
            for (final a in z.ablesungen)
              (
                a.verbrauch.datum,
                a.verbrauch.stand,
                a.verbrauch.verbrauch,
                a.verbrauch.tage,
                a.verbrauch.proTag,
                a.verbrauch.gesamtkosten,
              ),
          ],
          [...z.jahr.verbrauch, ...z.jahr.kosten, ...z.jahr.grundkosten],
        );

    void gleich(ZaehlerMitStand jetzt, ZaehlerMitStand vorher) {
      final (reihe, monatswerte) = anzeige(jetzt);
      final (reiheVorher, monatswerteVorher) = anzeige(vorher);
      expect(reihe, reiheVorher);
      expect(monatswerte, monatswerteVorher);
    }

    double verbrauch(ZaehlerMitStand z) =>
        z.ablesungen.fold(0, (s, a) => s + (a.verbrauch.verbrauch ?? 0));

    test('bleibt nach der Jahresabrechnung und nach ihrem Löschen: eine Ablesung am letzten Tag',
        () async {
      final gas = await lege(
        [(tag(2026, 12, 31), 6200.123)],
        anfang: 5000.123,
        arbeitspreis: 1.1,
        medium: 'Gas',
      );
      // 1.200 m³ zu 1,10 € und 364 von 365 Tagen von 120 €.
      const erwartet = [(1200.0, 364, 1439.67)];
      final vorher = await lies(gas);
      expect(zeilen(vorher), erwartet);

      await rechneAb(gas, 5000.123, 6200.123);
      final danach = await lies(gas);
      expect(danach.zeile.abrechnungsbeginn, tag(2027, 1, 1));
      expect(zeilen(danach), erwartet);
      expect(monate(danach), {12: 1200.0});
      expect(summe(danach), (1200, 1439.67));
      gleich(danach, vorher);
      expect(verbrauch(danach), danach.abrechnungen.single.vergleich.verbrauch);

      await repo.loescheAbrechnung(danach.abrechnungen.single.zeile.id);
      gleich(await lies(gas), vorher);
    });

    test('bleibt nach der Jahresabrechnung: mehrere Ablesungen im Jahr', () async {
      final id = await lege([
        (tag(2026, 7, 1), 2000),
        (tag(2026, 12, 1), 3000),
        (tag(2026, 12, 31), 3200),
      ]);
      final vorher = await lies(id);
      await rechneAb(id, 1000, 3200);
      final danach = await lies(id);
      // Je kWh 0,30 €, je Tag 120 ÷ 365 €.
      expect(zeilen(danach), [(1000.0, 181, 359.51), (1000.0, 153, 350.3), (200.0, 30, 69.86)]);
      expect(monate(danach), {6: 1000.0, 11: 1000.0, 12: 200.0});
      expect(summe(danach), (2200, 779.67));
      expect(verbrauch(danach), danach.abrechnungen.single.vergleich.verbrauch);
      gleich(danach, vorher);
    });

    test('bleibt nach der Schlussabrechnung und dem Wiederöffnen', () async {
      final id = await lege([(tag(2026, 7, 1), 2000), (tag(2026, 12, 1), 3000)]);
      await repo.schliesseZaehlerAb(
        id: id,
        am: tag(2026, 12, 15),
        name: 'Zweiter (bis 15.12.2026)',
        stand: 3100,
        schlussabrechnung: (quote: null),
      );
      final zu = await lies(id, stichtag: tag(2026, 12, 15));
      const erwartet = [(1000.0, 181, 359.51), (1000.0, 153, 350.3), (100.0, 14, 34.6)];
      expect(zeilen(zu), erwartet);

      await repo.oeffneZaehlerWieder(id);
      final offen = await lies(id, stichtag: tag(2026, 12, 15));
      expect(offen.zeile.abrechnungsbeginn, tag(2026, 12, 16));
      expect(zeilen(offen), erwartet);
      expect(monate(offen), {6: 1000.0, 11: 1000.0, 12: 100.0});
      expect(summe(offen), (2100, 744.41));
      expect(verbrauch(offen), offen.abrechnungen.single.vergleich.verbrauch);
      gleich(offen, zu);
    });

    test('bleibt über zwei Abrechnungsjahre; ohne die erste Abrechnung fehlt er', () async {
      final id = await lege([(tag(2026, 7, 1), 2000)]);
      await rechneAb(id, 1000, 3200);
      await rechneAb(id, 3200, 5400, von: tag(2027, 1, 1), bis: tag(2027, 12, 31));
      final z = await lies(id, stichtag: tag(2028, 1, 10));
      expect(z.zeile.abrechnungsbeginn, tag(2028, 1, 1));
      expect(zeilen(z), [(1000.0, 181, 359.51), (1200.0, 183, 420.16), (2200.0, 365, 780.0)]);
      expect(summe(z), (2200, 779.67));
      expect([for (final a in z.abrechnungen) a.vergleich.verbrauch], [2200, 2200]);
      expect(verbrauch(z), 4400);

      await repo.loescheAbrechnung(z.abrechnungen.last.zeile.id);
      final danach = await lies(id, stichtag: tag(2028, 1, 10));
      expect(zeilen(danach).first, (null, null, null));
      expect(monate(danach), {12: 1200.0});
    });

    test('gilt auch ohne Abrechnungsbeginn oder Stand bei Beginn', () async {
      final id = await lege([(tag(2026, 7, 1), 2000)]);
      await rechneAb(id, 1000, 3200);
      for (final spalte in ['stand_bei_beginn', 'abrechnungsbeginn']) {
        await schreibe('UPDATE zaehler SET $spalte = NULL WHERE id = $id');
        expect(zeilen(await lies(id)).first, (1000.0, 181, 359.51), reason: spalte);
      }
    });

    test('kommt nicht dazu, wenn am ersten Tag der Abrechnung abgelesen ist', () async {
      final id = await lege([(tag(2026, 1, 1), 1000), (tag(2026, 7, 1), 2000)]);
      await rechneAb(id, 990, 3200);
      final z = await lies(id);
      expect(zeilen(z), [(null, null, null), (1000.0, 181, 359.51), (1200.0, 183, 420.16)]);
      expect(monate(z), {6: 1000.0, 12: 1200.0});
    });

    test('kommt nicht aus einer Abrechnung, die davor endet', () async {
      final id = await lege([(tag(2026, 1, 1), 1000), (tag(2026, 7, 1), 2000)]);
      await rechneAb(id, 200, 990, von: tag(2025, 1, 1), bis: tag(2025, 12, 31));
      // Die Ablesung, die mit der Abrechnung entstand, ist gelöscht.
      final amEnde = (await lies(id)).ablesungen.first.zeile;
      expect(amEnde.datum, tag(2025, 12, 31));
      await repo.loescheStand(amEnde.id);
      final z = await lies(id);
      expect(zeilen(z), [(null, null, null), (1000.0, 181, 359.51)]);
      expect(monate(z), {6: 1000.0});
    });

    test('bleibt mit einem Tausch an der ersten Ablesung und am letzten Tag', () async {
      final id = await lege([]);
      await repo.speichereStand(
          zaehlerId: id, datum: tag(2026, 7, 1), stand: 2000, neuerStand: 50);
      await repo.speichereStand(
          zaehlerId: id, datum: tag(2026, 12, 31), stand: 1250, neuerStand: 5);
      final vorher = await lies(id);
      await rechneAb(id, 1000, 1250);
      final danach = await lies(id);
      expect((danach.zeile.abrechnungsbeginn, danach.zeile.standBeiBeginn), (tag(2027, 1, 1), 5));
      expect(zeilen(danach), [(1000.0, 181, 359.51), (1200.0, 183, 420.16)]);
      expect(verbrauch(danach), danach.abrechnungen.single.vergleich.verbrauch);
      gleich(danach, vorher);
    });

    test('bleibt mit zwei Tauschen im selben Jahr', () async {
      final id = await lege([(tag(2026, 7, 1), 100), (tag(2026, 12, 31), 107)]);
      await repo.speichereStand(
          zaehlerId: id, datum: tag(2026, 3, 1), stand: 1500, neuerStand: 10);
      await repo.speichereStand(
          zaehlerId: id, datum: tag(2026, 10, 1), stand: 400, neuerStand: 7);
      final vorher = await lies(id);
      await rechneAb(id, 1000, 107);
      final danach = await lies(id);
      // 1.500 − 1.000, 100 − 10, 400 − 100 und 107 − 7.
      expect(zeilen(danach),
          [(500.0, 59, 169.4), (90.0, 122, 67.11), (300.0, 92, 120.25), (100.0, 91, 59.92)]);
      expect(verbrauch(danach), closeTo(990, 1e-9));
      expect(danach.abrechnungen.single.vergleich.verbrauch, closeTo(990, 1e-9));
      gleich(danach, vorher);
    });

    test('ist auch bei einem Anteil der volle', () async {
      await schreibe("UPDATE objekte SET wohnform = 'Eigenheim', quote = 0.5");
      final id = await lege([(tag(2026, 7, 1), 2000)], mitQuote: true);
      await rechneAb(id, 1000, 3200, quote: const Value(0.5));
      final z = await lies(id);
      expect((z.quote, z.abrechnungen.single.quote), (0.5, 0.5));
      expect(zeilen(z), [(1000.0, 181, 359.51), (1200.0, 183, 420.16)]);
      expect(summe(z), (2200, 779.67));
      expect(verbrauch(z), z.abrechnungen.single.vergleich.verbrauch);
    });

    test('beginnt bei zwei sich überschneidenden Abrechnungen mit der früheren', () async {
      final januar = (tag(2026, 1, 1), 1000.0);
      final maerz = (tag(2026, 3, 1), 1300.0);
      for (final folge in [[januar, maerz], [maerz, januar]]) {
        final id = await lege([(tag(2026, 7, 1), 2000)]);
        for (final (von, stand) in folge) {
          await rechneAb(id, stand, 3200, von: von);
        }
        for (final umgekehrt in [false, true]) {
          final z = await lies(id, umgekehrt: umgekehrt);
          final grund = '${folge.first}, umgekehrt: $umgekehrt';
          expect(z.abrechnungen, hasLength(2));
          expect(zeilen(z), [(1000.0, 181, 359.51), (1200.0, 183, 420.16)], reason: grund);
          expect(monate(z), {6: 1000.0, 12: 1200.0}, reason: grund);
        }
        await repo.loescheZaehler(id);
      }
    });

    test('beginnt bei gleichem Anfang mit der zuletzt festgehaltenen Abrechnung', () async {
      for (final (frueher, spaeter) in [(1000.0, 1100.0), (1100.0, 1000.0)]) {
        final id = await lege([(tag(2026, 7, 1), 2000)]);
        await rechneAb(id, frueher, 3200);
        await rechneAb(id, spaeter, 3200);
        for (final umgekehrt in [false, true]) {
          final z = await lies(id, umgekehrt: umgekehrt);
          expect(zeilen(z).first.$1, 2000 - spaeter, reason: '$spaeter, umgekehrt: $umgekehrt');
        }
        await repo.loescheZaehler(id);
      }
    });

    test('ändert am laufenden Abrechnungsjahr und an der Abrechnung nichts', () async {
      final id = await lege([(tag(2026, 7, 1), 2000)]);
      await rechneAb(id, 1000, 3200);
      await repo.speichereStand(zaehlerId: id, datum: tag(2027, 2, 1), stand: 3400);
      final z = await lies(id);
      final s = z.stand;
      expect((z.zeile.abrechnungsbeginn, z.zeile.standBeiBeginn), (tag(2027, 1, 1), 3200));
      expect(
        (s.letzteAblesung, s.letzterStand, s.verbrauchSeitBeginn, s.tageSeitBeginn),
        (tag(2027, 2, 1), 3400, 200, 31),
      );
      // Ohne Toleranz: 31 Tage sind abgelesen, 334 hochgerechnet.
      expect(s.prognoseJahresverbrauch, 200 / 31 * 365);
      const kosten = 200 * 0.3 + 200 / 31 * 334 * 0.3 + 120;
      expect(
        (s.prognoseJahreskosten, s.abschlaegeJahr, s.prognoseErgebnis, s.gutschriften),
        (kosten, 960, 960 - kosten, 0),
      );
      expect(
        (s.status, s.naechsteAblesung, s.abrechnungsende, s.ohneAbschlag, s.vorrat),
        (Zaehlerstatus.guthaben, tag(2027, 3, 8), tag(2028, 1, 1), false, null),
      );
      expect((z.jahresrechnung!.letzterTag, z.jahresrechnung!.stufe),
          (tag(2027, 12, 31), Jahresrechnungsstufe.laeuft));
      expect(z.preistermine, isEmpty);

      final v = z.abrechnungen.single.vergleich;
      expect((v.verbrauch, v.tage, v.kostenLautApp, v.abschlaegeLautApp), (2200, 365, 780, 960));
      // 780 € auf zwölf Abschläge.
      expect(
        abschlagsanhalt(
          stand: z.preisstaende.single.stand,
          letzteAbrechnung: (verbrauch: v.verbrauch, tage: v.tage),
          hochrechnung: s.prognoseJahresverbrauch,
        ),
        (betrag: 65, nachHochrechnung: false),
      );
    });
  });
}
