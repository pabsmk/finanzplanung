// Die Übersicht der Verträge und alle, die daraus rechnen: Vertragslauf je
// Vertrag, Zahlungscheck, Jahresplan, Budget, Dashboard, Versicherungscheck
// und Jahresabschluss.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart';
import 'package:finanzplanung/domain/vertraege/zahlungscheck.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/versicherungen/versicherungen_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await ladeMappe(db);
    // Die Mappe setzt kein Planjahr; ohne rechneten Plan und Vertragslauf
    // mit dem Jahr der Uhr.
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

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

  Future<T> wert<T>(ProviderListenable<AsyncValue<T>> anbieter) async =>
      (await sobald(anbieter, (AsyncValue<T> w) => w.hasValue)).requireValue;

  Future<List<VertragMitStand>> vertraege() => wert(vertragsuebersichtProvider);

  VertragMitStand vertrag(List<VertragMitStand> liste, String name) =>
      liste.singleWhere((v) => v.vertrag.name == name);

  Future<int> idVon(String name) =>
      (db.select(db.vertraege)..where((v) => v.name.equals(name))).map((v) => v.id).getSingle();

  Future<void> endetAm(String name, DateTime ende) async {
    final id = await idVon(name);
    await (db.update(db.vertraege)..where((v) => v.id.equals(id)))
        .write(VertraegeCompanion(endetAm: Value(ende)));
  }

  Future<void> beitrag(String name, DateTime ab, double betrag) async {
    final id = await idVon(name);
    await db.into(db.beitragsaenderungen).insert(
        BeitragsaenderungenCompanion.insert(vertragId: id, gueltigAb: ab, betrag: betrag));
  }

  double planIn(Budgetvergleich budget, String kategorie) =>
      budget.zeilen.singleWhere((z) => z.kategorie == kategorie).plan;

  group('Übersicht der Mappe', () {
    test('der Monatswert am Stichtag ist die Spalte „Monatlich“ der Mappe', () async {
      anbieter(tag(2026, 12, 3));
      final liste = await vertraege();
      final soll = Finanzmappe.laden().zeilen('tblVertraege');
      expect(liste.map((v) => v.vertrag.name).toSet(), {for (final z in soll) z['Vertrag']});
      for (final z in soll) {
        final name = z['Vertrag'] as String;
        expect(vertrag(liste, name).lauf.monatlichAmStichtag,
            closeTo((z['Monatlich'] as num).toDouble(), 0.001),
            reason: name);
      }
      expect(vertrag(liste, 'Zeitschriften-Abo').lauf.monatlichAmStichtag, 0);
    });

    test('die Abschnitte sind ohne Beitragsänderungen der bisherige Planeintrag', () async {
      anbieter(tag(2026, 12, 3));
      final intervalle = await wert(intervalleProvider);
      for (final v in await vertraege()) {
        final name = v.vertrag.name;
        expect(v.beitraege, isEmpty, reason: name);
        if (v.statusAktiv) {
          expect(
            v.lauf.abschnitte,
            [
              (
                monatlich: monatswert(v.vertrag.betrag, intervalle[v.vertrag.intervall]),
                beginn: v.vertrag.beginn,
                ende: null,
              ),
            ],
            reason: name,
          );
        } else {
          // Gekündigt ohne Ende: Der Vertrag zählt nicht – heute ein Eintrag mit 0.
          expect(v.lauf.zaehlt, isFalse, reason: name);
          expect(v.lauf.abschnitte, isEmpty, reason: name);
        }
      }
    });

    test('die Versicherungsbeiträge im Jahresabschluss sind genau 1723', () async {
      anbieter(tag(2026, 12, 3));
      final abschluss = await wert(jahresabschlussProvider);
      expect(abschluss.versicherungsbeitraege, equals(1723.0));
    });
  });

  test('ein gekündigter Vertrag mit Ende zählt bis dahin, auch im Zahlungscheck', () async {
    await endetAm('Zeitschriften-Abo', tag(2026, 12, 31));
    anbieter(tag(2026, 12, 3));
    final mitEnde = await sobald(
      vertragsuebersichtProvider,
      (l) => l.value != null && vertrag(l.value!, 'Zeitschriften-Abo').vertrag.endetAm != null,
    );
    final abo = vertrag(mitEnde.requireValue, 'Zeitschriften-Abo');
    expect(abo.statusAktiv, isFalse);
    expect(abo.lauf.zaehlt, isTrue);
    expect(abo.lauf.monatlichAmStichtag, closeTo(7.99, 0.001));
    expect(abo.zahlungen.check, Zahlungscheck.keineZahlung);

    // Der Jahresplan zählt alle zwölf Monate mit.
    final mitAbo = await wert(jahresplanProvider);
    await endetAm('Zeitschriften-Abo', tag(2025, 12, 31));
    final ohneAbo = await sobald(
      jahresplanProvider,
      (p) => p.hasValue && p.requireValue.monate.first.vertraege < mitAbo.monate.first.vertraege,
    );
    for (var m = 0; m < 12; m++) {
      expect(mitAbo.monate[m].vertraege - ohneAbo.requireValue.monate[m].vertraege,
          closeTo(7.99, 0.001),
          reason: 'Monat ${m + 1}');
    }

    // Nach dem Ende ist der Vertrag nicht mehr aktiv.
    await endetAm('Zeitschriften-Abo', tag(2026, 12, 31));
    container!.dispose();
    anbieter(tag(2027, 1, 1));
    final danach = vertrag(await vertraege(), 'Zeitschriften-Abo');
    expect(danach.lauf.laeuftAmStichtag, isFalse);
    expect(danach.zahlungen.check, Zahlungscheck.nichtAktiv);
  });

  group('Zahlungscheck', () {
    Future<void> wasser({double? betragstoleranz}) async {
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Wasser',
            kategorie: 'Wohnen',
            betrag: 50,
            intervall: 'monatlich',
            betragstoleranz: Value(betragstoleranz),
          ));
      await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: tag(2026, 11, 26),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Wasser',
            betrag: 60,
          ));
    }

    Future<VertragMitStand> wasserAmStichtag() async {
      anbieter(tag(2026, 12, 3));
      final liste = await sobald(
        vertragsuebersichtProvider,
        (l) => l.value?.any((v) => v.vertrag.name == 'Wasser') ?? false,
      );
      return vertrag(liste.requireValue, 'Wasser');
    }

    test('ohne Beitragsänderung und ohne erlaubte Abweichung weicht die Zahlung ab', () async {
      await wasser();
      final w = await wasserAmStichtag();
      expect(w.zahlungen.abweichung, closeTo(10, 0.001));
      expect(w.zahlungen.check, Zahlungscheck.betragWeichtAb);
    });

    test('eine Zahlung kurz vor der Beitragsänderung zählt gegen den neuen Beitrag', () async {
      await wasser();
      // Die Zahlung am 26.11. liegt keine sieben Tage vor dem 01.12.
      await beitrag('Wasser', tag(2026, 12, 1), 60);
      final w = await wasserAmStichtag();
      expect(w.beitraege, hasLength(1));
      expect(w.zahlungen.abweichung, closeTo(0, 0.001));
      expect(w.zahlungen.check, Zahlungscheck.ok);
    });

    test('innerhalb der erlaubten Abweichung ist die Zahlung in Ordnung', () async {
      await wasser(betragstoleranz: 10);
      final w = await wasserAmStichtag();
      expect(w.zahlungen.abweichung, closeTo(10, 0.001));
      expect(w.zahlungen.check, Zahlungscheck.ok);
    });
  });

  test('Beitragsänderungen gehören über die id zum Vertrag, auch nach dem Umbenennen', () async {
    await beitrag('Strom', tag(2027, 1, 1), 105);
    anbieter(tag(2026, 12, 3));
    final vorher = await sobald(
      vertragsuebersichtProvider,
      (l) => l.value != null && vertrag(l.value!, 'Strom').beitraege.isNotEmpty,
    );
    final strom = vertrag(vorher.requireValue, 'Strom');
    expect(strom.lauf.naechsteAenderung?.wert, 105);
    expect([for (final v in vorher.requireValue) v.beitraege.length].reduce((a, b) => a + b), 1);

    await container!
        .read(vertraegeRepositoryProvider)
        .speichern(const VertraegeCompanion(name: Value('Ökostrom')), bisher: strom.vertrag);
    final nachher = await sobald(
      vertragsuebersichtProvider,
      (l) => l.value?.any((v) => v.vertrag.name == 'Ökostrom') ?? false,
    );
    final oeko = vertrag(nachher.requireValue, 'Ökostrom');
    expect(oeko.beitraege.single.betrag, 105);
    expect(oeko.lauf.staende.single.wert, 105);
  });

  test('ein Fehler im Strom der Beitragsänderungen ist ein Fehler der Übersicht', () async {
    anbieter(tag(2026, 12, 3), dazu: [
      beitragsaenderungenProvider.overrideWith((ref) => Stream.error(StateError('kaputt'))),
    ]);
    final v = await sobald(vertragsuebersichtProvider, (v) => v.hasError);
    expect(v.error, isA<StateError>());
  });

  test('solange die Beitragsänderungen laden, lädt die Übersicht', () async {
    final strom = StreamController<List<BeitragsaenderungZeile>>.broadcast();
    addTearDown(strom.close);
    anbieter(tag(2026, 12, 3), dazu: [
      beitragsaenderungenProvider.overrideWith((ref) => strom.stream),
    ]);
    container!.listen(vertragsuebersichtProvider, (_, _) {});
    await wert(intervalleProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container!.read(vertragsuebersichtProvider), isA<AsyncLoading<List<VertragMitStand>>>());
    final fertig = vertraege();
    strom.add(const []);
    expect(await fertig, hasLength(10));
  });

  group('Budget', () {
    test('eine Beitragsänderung zählt ab ihrem Monat', () async {
      await beitrag('Strom', tag(2026, 7, 1), 105);
      anbieter(tag(2026, 12, 3));
      await sobald(
        vertragsuebersichtProvider,
        (l) => l.value != null && vertrag(l.value!, 'Strom').beitraege.isNotEmpty,
      );
      final juni = planIn(await wert(budgetvergleichProvider(tag(2026, 6, 1))), 'Energie');
      final juli = planIn(await wert(budgetvergleichProvider(tag(2026, 7, 1))), 'Energie');
      expect(juli - juni, closeTo(10, 0.001));
      expect(vertrag(await vertraege(), 'Strom').lauf.monatlichImMonat(tag(2026, 6, 15)), 95);
    });

    test('ein Vertrag zählt erst ab dem Monat seines Beginns', () async {
      anbieter(tag(2026, 12, 3));
      final januar = await wert(budgetvergleichProvider(tag(2026, 1, 1)));
      final april = await wert(budgetvergleichProvider(tag(2026, 4, 1)));
      // Das Fitnessstudio beginnt am 01.04.2026; die übrigen Einträge der
      // Kategorie haben keinen Beginn.
      expect(planIn(april, 'Freizeit & Urlaub') - planIn(januar, 'Freizeit & Urlaub'),
          closeTo(29.9, 0.001));
    });
  });

  group('Dashboard', () {
    double vertraegeIn(DashboardDaten d, String kategorie) =>
        d.ausgaben.kategorien.singleWhere((k) => k.kategorie == kategorie).vertraege;

    test('ein schon beendeter Vertrag zählt 0, seine Kategorie bleibt', () async {
      await db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: 'Vereinsbeitrag',
            kategorie: 'Vereine',
            betrag: 10,
            intervall: 'monatlich',
            endetAm: Value(tag(2026, 10, 31)),
          ));
      anbieter(tag(2026, 12, 3));
      final d = await wert(dashboardProvider);
      expect(vertraegeIn(d, 'Vereine'), 0);
    });

    test('ein Vertrag zählt erst ab dem Monat seines Beginns', () async {
      anbieter(tag(2026, 3, 15));
      final maerz = vertraegeIn(await wert(dashboardProvider), 'Freizeit & Urlaub');
      container!.dispose();
      anbieter(tag(2026, 4, 15));
      final april = vertraegeIn(await wert(dashboardProvider), 'Freizeit & Urlaub');
      expect(april - maerz, closeTo(29.9, 0.001));
      expect(maerz, closeTo(13.99, 0.001));
    });
  });

  group('Versicherungscheck', () {
    Versicherungsstatus haftpflicht(Versicherungsuebersicht u) => u.check.zeilen
        .singleWhere((z) => z.versicherung.bezeichnung == 'Privathaftpflicht')
        .status;

    test('eine gekündigte Versicherung zählt bis zu ihrem Ende', () async {
      final id = await idVon('Privathaftpflicht');
      await (db.update(db.vertraege)..where((v) => v.id.equals(id))).write(VertraegeCompanion(
        status: const Value('Gekündigt'),
        endetAm: Value(tag(2027, 3, 31)),
      ));
      anbieter(tag(2026, 12, 3));
      expect(haftpflicht(await wert(versicherungsuebersichtProvider)),
          Versicherungsstatus.vorhanden);
      container!.dispose();
      anbieter(tag(2027, 4, 1));
      expect(haftpflicht(await wert(versicherungsuebersichtProvider)), Versicherungsstatus.fehlt);
    });
  });

  group('Beitragsverlauf in den Jahresrechnungen', () {
    const bu = 'Berufsunfähigkeitsversicherung';

    /// Wartet, bis die Übersicht die Beitragsänderung von [name] kennt.
    Future<void> mitAenderung(String name) async {
      await sobald(
        vertragsuebersichtProvider,
        (l) => l.value != null && vertrag(l.value!, name).beitraege.isNotEmpty,
      );
    }

    test('der Jahresplan rechnet jeden Monat mit dem Beitrag, der in ihm gilt', () async {
      anbieter(tag(2026, 12, 3));
      final ohne = await wert(jahresplanProvider);
      // Strom 95,00 € monatlich, ab 01.07.2026 105,00 €.
      await beitrag('Strom', tag(2026, 7, 1), 105);
      await mitAenderung('Strom');
      final mit = await wert(jahresplanProvider);
      for (var m = 0; m < 12; m++) {
        expect(mit.monate[m].vertraege - ohne.monate[m].vertraege, closeTo(m < 6 ? 0 : 10, 0.001),
            reason: 'Monat ${m + 1}');
      }
    });

    test('eine Änderung im Folgejahr zählt erst in der Vorschau auf das Folgejahr', () async {
      anbieter(tag(2026, 12, 3));
      final ohne = await wert(jahresplanProvider);
      final folgejahrOhne = await wert(folgejahrplanProvider);
      await beitrag('Strom', tag(2027, 1, 1), 105);
      await mitAenderung('Strom');
      final mit = await wert(jahresplanProvider);
      final folgejahrMit = await wert(folgejahrplanProvider);
      for (var m = 0; m < 12; m++) {
        expect(mit.monate[m].vertraege - ohne.monate[m].vertraege, closeTo(0, 0.001),
            reason: 'Monat ${m + 1}');
        expect(folgejahrMit.monate[m].vertraege - folgejahrOhne.monate[m].vertraege,
            closeTo(10, 0.001),
            reason: 'Folgejahr, Monat ${m + 1}');
      }
    });

    test('der Jahresabschluss zählt die Versicherungsbeiträge Monat für Monat', () async {
      // 65 + 98 + 540 + 6 × 85 + 6 × 90 = 1753.
      await beitrag(bu, tag(2026, 7, 1), 90);
      anbieter(tag(2026, 12, 3));
      await mitAenderung(bu);
      expect((await wert(jahresabschlussProvider)).versicherungsbeitraege, closeTo(1753, 0.001));
    });

    test('eine Änderung erst im Folgejahr lässt den Jahresabschluss bei 1723', () async {
      await beitrag(bu, tag(2027, 1, 1), 90);
      anbieter(tag(2026, 12, 3));
      await mitAenderung(bu);
      expect((await wert(jahresabschlussProvider)).versicherungsbeitraege, closeTo(1723, 0.001));
    });

    test('der Versicherungscheck rechnet mit dem Beitrag am Stichtag', () async {
      // Am 03.12.2026 gelten 90,00 € statt 85,00 €: 1723 + 12 × 5 = 1783.
      await beitrag(bu, tag(2026, 7, 1), 90);
      anbieter(tag(2026, 12, 3));
      await mitAenderung(bu);
      expect((await wert(versicherungsuebersichtProvider)).check.beitraegeJahr,
          closeTo(1783, 0.001));
    });

    test('eine Änderung nach dem Stichtag zählt im Versicherungscheck noch nicht', () async {
      await beitrag(bu, tag(2027, 1, 1), 90);
      anbieter(tag(2026, 12, 3));
      await mitAenderung(bu);
      expect((await wert(versicherungsuebersichtProvider)).check.beitraegeJahr,
          closeTo(1723, 0.001));
    });
  });
}
