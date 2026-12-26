// Die Übersicht der Einnahmen und Ausgaben und alle, die daraus rechnen:
// Betragsverlauf je Posten, Werte am Stichtag, Jahresplan, Budget, Steuer,
// Einnahmencheck, Dashboard, Szenarien, Zuschüsse und Abschlussvorlage. Dazu die
// Glieder der Posten und die Zahltage ihrer Ketten.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/posten/abbuchungscheck.dart';
import 'package:finanzplanung/domain/posten/betragsverlauf.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/termine/zahltermine.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:finanzplanung/ui/budget/budget_anbieter.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/posten/posten_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/szenarien/szenarien_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'mappe_daten.dart';

/// Eine Ausgabe mit ihrem Betragsverlauf am 03.12.2026, ohne Datenbank.
PostenMitStand ausgabeMitStand(
  int? id, {
  String bezeichnung = 'Vorauszahlung Finanzamt',
  String intervall = 'vierteljährlich',
  int? zahlungenProJahr = 4,
  double betrag = 275,
  DateTime? beginn,
  DateTime? ende,
  Map<DateTime, double> staende = const {},
}) =>
    PostenMitStand(
      posten: Posten(
        id: id,
        art: Postenart.ausgabe,
        bezeichnung: bezeichnung,
        kategorie: 'Steuern',
        betrag: betrag,
        intervall: intervall,
        beginn: beginn,
        ende: ende,
      ),
      verlauf: Betragsverlauf(
        betrag: betrag,
        zahlungenProJahr: zahlungenProJahr,
        beginn: beginn,
        ende: ende,
        staende: [
          for (final MapEntry(key: ab, value: wert) in staende.entries)
            Stand(gueltigAb: ab, wert: wert),
        ],
      ),
      status: postenstatus(beginn: beginn, ende: ende, tag: DateTime.utc(2026, 12, 3)),
      stichtag: DateTime.utc(2026, 12, 3),
    );

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2500');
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

  Future<List<PostenMitStand>> uebersicht(Postenart art) => wert(postenuebersichtProvider(art));

  Future<int> einnahme(
    String name,
    double betrag, {
    String kategorie = 'Gehalt',
    String intervall = 'monatlich',
    DateTime? beginn,
    DateTime? ende,
  }) =>
      db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: name,
            kategorie: kategorie,
            betrag: betrag,
            intervall: intervall,
            beginn: Value(beginn),
            ende: Value(ende),
          ));

  Future<int> ausgabe(String name, double betrag,
          {String kategorie = 'Wohnen', DateTime? beginn}) =>
      db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: name,
            kategorie: kategorie,
            art: 'Fix',
            betrag: betrag,
            intervall: 'monatlich',
            beginn: Value(beginn),
          ));

  Future<void> einnahmestand(int id, DateTime ab, double betrag) => db
      .into(db.einnahmenstaende)
      .insert(EinnahmenstaendeCompanion.insert(einnahmeId: id, gueltigAb: ab, betrag: betrag));

  Future<void> ausgabestand(int id, DateTime ab, double betrag) => db
      .into(db.ausgabenstaende)
      .insert(AusgabenstaendeCompanion.insert(ausgabeId: id, gueltigAb: ab, betrag: betrag));

  PostenMitStand posten(List<PostenMitStand> liste, String name) =>
      liste.singleWhere((p) => p.posten.bezeichnung == name);

  List<double> einnahmenJeMonat(Jahresplan plan) => [for (final m in plan.monate) m.einnahmen];

  double planIn(Budgetvergleich budget, String kategorie) =>
      budget.zeilen.singleWhere((z) => z.kategorie == kategorie).plan;

  test('ohne Betragsänderungen rechnet die Mappe wie bisher', () async {
    await ladeMappe(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    anbieter(tag(2026, 12, 3));
    final einnahmen = await uebersicht(Postenart.einnahme);
    final ausgaben = await uebersicht(Postenart.ausgabe);
    final intervalle = (await wert(intervalleProvider));

    expect(summeAktiv(einnahmen), closeTo(6664.19, 0.005));
    expect(summeAktiv(ausgaben), closeTo(3295.36, 0.005));
    for (final p in [...einnahmen, ...ausgaben]) {
      final name = p.posten.bezeichnung;
      expect(p.staende, isEmpty, reason: name);
      final a = p.abschnitte.single;
      expect(a.beginn, same(p.posten.beginn), reason: name);
      expect(a.ende, same(p.posten.ende), reason: name);
      expect(a.betrag, p.posten.betrag, reason: name);
      expect(a.monatlich, monatswert(p.posten.betrag, intervalle[p.posten.intervall]),
          reason: name);
      expect(p.monatlichAmStichtag, monatswert(p.posten.betrag, intervalle[p.posten.intervall]),
          reason: name);
      expect(p.betragAmStichtag, p.posten.betrag, reason: name);
      expect(p.naechsterStand, isNull, reason: name);
    }
  });

  test('Werte am Stichtag für künftige, laufende und beendete Posten', () async {
    final kuenftig = await einnahme('Künftig', 100, beginn: tag(2027, 3, 1));
    await einnahmestand(kuenftig, tag(2027, 6, 1), 150);
    final laufend = await einnahme('Laufend', 100);
    await einnahmestand(laufend, tag(2026, 11, 1), 120);
    await einnahmestand(laufend, tag(2027, 2, 1), 130);
    final beendet = await einnahme('Beendet', 100, ende: tag(2026, 10, 31));
    await einnahmestand(beendet, tag(2026, 6, 1), 110);
    // Liegt nach dem Ende und ruht.
    await einnahmestand(beendet, tag(2027, 1, 1), 140);
    anbieter(tag(2026, 12, 3));

    final liste = await uebersicht(Postenart.einnahme);
    final k = posten(liste, 'Künftig');
    expect((k.betragAmStichtag, k.monatlichAmStichtag), (100.0, 100.0));
    expect(k.naechsterStand, Stand(gueltigAb: tag(2027, 6, 1), wert: 150.0));
    final l = posten(liste, 'Laufend');
    expect((l.betragAmStichtag, l.monatlichAmStichtag), (120.0, 120.0));
    expect(l.naechsterStand, Stand(gueltigAb: tag(2027, 2, 1), wert: 130.0));
    expect(l.abschnittAmStichtag?.beginn, tag(2026, 11, 1));
    final b = posten(liste, 'Beendet');
    expect((b.betragAmStichtag, b.monatlichAmStichtag), (110.0, 110.0));
    expect(b.naechsterStand, isNull);
    expect(b.abschnittAmStichtag, isNull);
    expect(b.staende, hasLength(2));
    expect(b.zerlegung.ruhend, [Stand(gueltigAb: tag(2027, 1, 1), wert: 140.0)]);
  });

  test('der Jahresplan rechnet jeden Monat mit dem Betrag, der in ihm gilt', () async {
    final gehalt = await einnahme('Gehalt', 1000);
    await einnahmestand(gehalt, tag(2026, 7, 1), 1200);
    // Der Stand liegt genau am Ende: Der Oktober zählt genau einmal.
    final nebenjob = await einnahme('Nebenjob', 100, ende: tag(2026, 10, 1));
    await einnahmestand(nebenjob, tag(2026, 10, 1), 150);
    anbieter(tag(2026, 12, 3));

    final plan = await sobald(
      jahresplanProvider,
      (p) => p.value?.monate.first.einnahmen == 1100 && p.value!.monate[6].einnahmen == 1300,
    );
    final monate = einnahmenJeMonat(plan.requireValue);
    expect(monate, [
      for (var m = 1; m <= 6; m++) closeTo(1100, 0.001),
      for (var m = 7; m <= 9; m++) closeTo(1300, 0.001),
      closeTo(1350, 0.001),
      closeTo(1200, 0.001),
      closeTo(1200, 0.001),
    ]);
  });

  test('im Januar vor dem Abschluss rechnet das alte Jahr mit seinen eigenen Beträgen', () async {
    final gehalt = await einnahme('Gehalt', 1000);
    await einnahmestand(gehalt, tag(2027, 1, 1), 1300);
    anbieter(tag(2027, 1, 15));

    final liste = await sobald(
      postenuebersichtProvider(Postenart.einnahme),
      (l) => l.value?.single.staende.isNotEmpty ?? false,
    );
    // Am Stichtag gilt schon der neue Betrag …
    expect(liste.requireValue.single.monatlichAmStichtag, 1300);
    // … im Planjahr 2026 aber noch kein Monat.
    final plan = await wert(jahresplanProvider);
    expect(plan.jahr, 2026);
    expect(einnahmenJeMonat(plan), List.filled(12, closeTo(1000, 0.001)));
    final folgejahr = await wert(folgejahrplanProvider);
    expect(folgejahr.jahr, 2027);
    expect(einnahmenJeMonat(folgejahr), List.filled(12, closeTo(1300, 0.001)));
  });

  test('das Budget eines Monats vor der Änderung rechnet mit dem alten Betrag', () async {
    final miete = await ausgabe('Miete', 1000);
    await ausgabestand(miete, tag(2026, 7, 1), 1100);
    anbieter(tag(2026, 12, 3));

    final juni = await sobald(
      budgetvergleichProvider(tag(2026, 6, 1)),
      (b) => b.hasValue && planIn(b.requireValue, 'Wohnen') > 0,
    );
    expect(planIn(juni.requireValue, 'Wohnen'), closeTo(1000, 0.001));
    final juli = await wert(budgetvergleichProvider(tag(2026, 7, 1)));
    expect(planIn(juli, 'Wohnen'), closeTo(1100, 0.001));
    final dezember = await wert(budgetvergleichProvider(tag(2026, 12, 1)));
    expect(planIn(dezember, 'Wohnen'), closeTo(1100, 0.001));
  });

  test('der Einnahmencheck vergleicht keinen Eingang vor dem geltenden Betrag', () async {
    final gehalt = await einnahme('Gehalt', 3000);
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(2026, 11, 28),
          beschreibung: 'Gehalt November',
          kategorie: 'Gehalt',
          typ: buchungstypEinnahme,
          betrag: 3000,
        ));
    anbieter(tag(2026, 12, 3));
    // Ohne Betragsänderung gehört der November-Eingang zum Gehalt.
    final ohne = await sobald(einnahmenabgleichProvider, (a) => a.value?.isNotEmpty ?? false);
    expect(ohne.requireValue[gehalt]?.monat, tag(2026, 11, 1));

    await einnahmestand(gehalt, tag(2026, 12, 1), 3200);
    final mit = await sobald(einnahmenabgleichProvider, (a) => a.value?.isEmpty ?? false);
    expect(mit.requireValue, isEmpty);
  });

  test('Kopfsumme, Dashboard, Szenarien und Zuschüsse zählen den Betrag vom Stichtag', () async {
    await ladeMappe(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    final gehaltId = await (db.select(db.einnahmen)
          ..where((e) => e.bezeichnung.equals('Nettogehalt Person 1')))
        .map((e) => e.id)
        .getSingle();
    final freizeitId = await (db.select(db.ausgaben)
          ..where((a) => a.bezeichnung.equals('Restaurant & Freizeit')))
        .map((a) => a.id)
        .getSingle();
    anbieter(tag(2026, 12, 3));

    double freizeit(DashboardDaten d) =>
        d.ausgaben.kategorien.singleWhere((k) => k.kategorie == 'Freizeit & Urlaub').ausgaben;
    final kopfVorher = summeAktiv(await uebersicht(Postenart.einnahme));
    final dashboardVorher = freizeit(await wert(dashboardProvider));
    final gehaltVorher = (await wert(szenarienuebersichtProvider)).rechnung.grundlagen.gehalt1;
    final nettoVorher =
        (await wert(zuschussuebersichtProvider)).pruefung.grundlagen.nettoeinkommen;

    await einnahmestand(gehaltId, tag(2026, 11, 1), 3400);
    await ausgabestand(freizeitId, tag(2026, 11, 1), 250);

    final kopf = summeAktiv((await sobald(
      postenuebersichtProvider(Postenart.einnahme),
      (l) => l.hasValue && summeAktiv(l.requireValue) > kopfVorher + 1,
    ))
        .requireValue);
    expect(kopf - kopfVorher, closeTo(150, 0.001));
    final dashboard = await sobald(
      dashboardProvider,
      (d) => d.hasValue && freizeit(d.requireValue) > dashboardVorher + 1,
    );
    expect(freizeit(dashboard.requireValue) - dashboardVorher, closeTo(50, 0.001));
    final szenarien = await sobald(
      szenarienuebersichtProvider,
      (s) => s.hasValue && s.requireValue.rechnung.grundlagen.gehalt1 > gehaltVorher + 1,
    );
    expect(szenarien.requireValue.rechnung.grundlagen.gehalt1 - gehaltVorher, closeTo(150, 0.001));
    final zuschuesse = await sobald(
      zuschussuebersichtProvider,
      (z) => z.hasValue && z.requireValue.pruefung.grundlagen.nettoeinkommen > nettoVorher + 1,
    );
    expect(zuschuesse.requireValue.pruefung.grundlagen.nettoeinkommen - nettoVorher,
        closeTo(150, 0.001));
  });

  test('eine Betragsänderung vor dem Beginn ruht und zählt nirgends – bis der Beginn zurückgeht',
      () async {
    final zinsen =
        await einnahme('Zinsen', 100, kategorie: 'Kapitalerträge', beginn: tag(2026, 6, 1));
    final miete = await ausgabe('Miete', 1000, beginn: tag(2026, 6, 1));
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(2026, 11, 28),
          beschreibung: 'Zinsen',
          kategorie: 'Kapitalerträge',
          typ: buchungstypEinnahme,
          betrag: 105,
        ));
    anbieter(tag(2026, 12, 3));

    Future<List<Object?>> werte() async {
      final e = (await uebersicht(Postenart.einnahme)).single;
      final a = (await uebersicht(Postenart.ausgabe)).single;
      final plan = await wert(jahresplanProvider);
      final abgleich = await wert(einnahmenabgleichProvider);
      return [
        einnahmenJeMonat(plan),
        [for (final m in plan.monate) m.laufendeAusgaben],
        planIn(await wert(budgetvergleichProvider(tag(2026, 3, 1))), 'Wohnen'),
        planIn(await wert(budgetvergleichProvider(tag(2026, 7, 1))), 'Wohnen'),
        (await wert(steueruebersichtFuerProvider(2026))).kapitalertraegeAusEinnahmen,
        (e.betragAmStichtag, e.monatlichAmStichtag, e.naechsterStand),
        (a.betragAmStichtag, a.monatlichAmStichtag, a.naechsterStand),
        abgleich[zinsen]?.geplant,
      ];
    }

    final ohneStand = await werte();
    // Juni bis Dezember je 100 €.
    expect(ohneStand[4], closeTo(700, 0.001));

    await einnahmestand(zinsen, tag(2026, 3, 1), 110);
    await ausgabestand(miete, tag(2026, 3, 1), 1500);
    await sobald(
      postenuebersichtProvider(Postenart.ausgabe),
      (l) => l.value?.single.staende.isNotEmpty ?? false,
    );
    await sobald(
      postenuebersichtProvider(Postenart.einnahme),
      (l) => l.value?.single.staende.isNotEmpty ?? false,
    );
    expect(await werte(), ohneStand);

    // Der Beginn geht zurück: Die Betragsänderungen zählen wieder.
    await (db.update(db.einnahmen)..where((e) => e.id.equals(zinsen)))
        .write(const EinnahmenCompanion(beginn: Value(null)));
    await (db.update(db.ausgaben)..where((a) => a.id.equals(miete)))
        .write(const AusgabenCompanion(beginn: Value(null)));
    await sobald(
      postenuebersichtProvider(Postenart.ausgabe),
      (l) => l.value?.single.posten.beginn == null,
    );
    await sobald(
      postenuebersichtProvider(Postenart.einnahme),
      (l) => l.value?.single.posten.beginn == null,
    );
    final plan = await wert(jahresplanProvider);
    expect(einnahmenJeMonat(plan), [
      closeTo(100, 0.001),
      closeTo(100, 0.001),
      for (var m = 3; m <= 12; m++) closeTo(110, 0.001),
    ]);
    expect(planIn(await wert(budgetvergleichProvider(tag(2026, 3, 1))), 'Wohnen'),
        closeTo(1500, 0.001));
    expect((await wert(steueruebersichtFuerProvider(2026))).kapitalertraegeAusEinnahmen,
        closeTo(1300, 0.001));
    final e = (await uebersicht(Postenart.einnahme)).single;
    expect(e.betragAmStichtag, 110);
    expect((await wert(einnahmenabgleichProvider))[zinsen]?.geplant, 110);
  });

  test('die Steuer nennt einen Teil des Jahreswerts nur im Jahr der Betragsänderung', () async {
    final zinsen =
        await einnahme('Tagesgeld-Zinsen', 320, kategorie: 'Kapitalerträge', intervall: 'jährlich');
    await einnahmestand(zinsen, tag(2026, 3, 1), 400);
    anbieter(tag(2026, 12, 3));
    await sobald(
      postenuebersichtProvider(Postenart.einnahme),
      (l) => l.value?.single.staende.isNotEmpty ?? false,
    );

    final im2026 = await wert(steueruebersichtFuerProvider(2026));
    expect(im2026.kapitalertraegeAusEinnahmen, closeTo(386.67, 0.005));
    expect(im2026.kapitalertraegeAnteilig, isTrue);
    // 2027 gilt das ganze Jahr der neue Betrag: Das ist sein voller Jahreswert,
    // auch wenn der Betrag am Eintrag ein anderer ist.
    final im2027 = await wert(steueruebersichtFuerProvider(2027));
    expect(im2027.kapitalertraegeAusEinnahmen, closeTo(400, 0.005));
    expect(im2027.kapitalertraegeAnteilig, isFalse);
  });

  test('zusammengeführte Einträge rechnen in Jahresplan, Budget und Steuer wie vorher',
      () async {
    final gehalt = await einnahme('Gehalt', 3000);
    final zinsen = [
      await einnahme('Tagesgeld-Zinsen', 320,
          kategorie: kategorieKapitalertraege,
          intervall: 'jährlich',
          beginn: tag(2024, 3, 15),
          ende: tag(2026, 2, 28)),
      await einnahme('Tagesgeld-Zinsen', 400,
          kategorie: kategorieKapitalertraege,
          intervall: 'jährlich',
          beginn: tag(2026, 3, 1),
          ende: tag(2026, 7, 31)),
      await einnahme('Tagesgeld-Zinsen', 380,
          kategorie: kategorieKapitalertraege, intervall: 'jährlich', beginn: tag(2026, 8, 1)),
    ];
    Future<int> glied(String name, double betrag, String intervall, DateTime beginn,
            [DateTime? ende]) =>
        db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: name,
              kategorie: 'Wohnen',
              art: 'Fix',
              betrag: betrag,
              intervall: intervall,
              beginn: Value(beginn),
              ende: Value(ende),
            ));
    final miete = [
      await glied('Warmmiete', 1050, 'monatlich', tag(2024, 1, 1), tag(2025, 6, 30)),
      await glied('Warmmiete', 1086.86, 'monatlich', tag(2025, 7, 1), tag(2026, 10, 31)),
      await glied('Warmmiete', 1127.51, 'monatlich', tag(2026, 11, 1)),
    ];
    final versicherung = [
      await glied('Gebäudeversicherung', 240, 'jährlich', tag(2024, 4, 1), tag(2026, 3, 31)),
      await glied('Gebäudeversicherung', 260, 'jährlich', tag(2026, 4, 1)),
    ];
    anbieter(tag(2026, 12, 3));

    Future<List<Object?>> werte() async {
      final plan = await wert(jahresplanProvider);
      final folgejahr = await wert(folgejahrplanProvider);
      return [
        for (final p in [plan, folgejahr])
          for (final m in p.monate) ...[m.einnahmen, m.laufendeAusgaben, m.kontostand],
        for (var jahr = 2024; jahr <= 2027; jahr++)
          for (var monat = 1; monat <= 12; monat++)
            for (final z in (await wert(budgetvergleichProvider(tag(jahr, monat, 1)))).zeilen)
              (z.kategorie, z.plan),
        for (var jahr = 2024; jahr <= 2027; jahr++) ...[
          (await wert(steueruebersichtFuerProvider(jahr))).kapitalertraegeAusEinnahmen,
          (await wert(steueruebersichtFuerProvider(jahr))).kapitalertraegeAnteilig,
        ],
      ];
    }

    Object gleich(Object? w) => switch (w) {
          final double d => closeTo(d, 1e-6),
          (final String k, final double d) => isA<(String, double)>()
              .having((z) => z.$1, 'Kategorie', k)
              .having((z) => z.$2, 'Plan', closeTo(d, 1e-6)),
          _ => equals(w),
        };
    int verwendung(String liste, String kategorie) =>
        container!.read(kategorieverwendungProvider(liste))[kategorie]?.eintraege ?? 0;

    expect((await uebersicht(Postenart.einnahme)).length, 4);
    expect((await uebersicht(Postenart.ausgabe)).length, 5);
    final vorher = await werte();
    // Die Kette der Zinsen zahlt am 15.03. jedes Jahres, auch nach den Teilungen.
    expect(vorher.sublist(vorher.length - 8),
        [closeTo(320, 1e-6), false, closeTo(320, 1e-6), false, closeTo(400, 1e-6), true,
          closeTo(380, 1e-6), false]);
    final zinsenVorher = verwendung(Listen.kategorienEinnahmen, kategorieKapitalertraege);
    final wohnenVorher = verwendung(Listen.kategorienAusgaben, 'Wohnen');
    expect((zinsenVorher, wohnenVorher), (3, 5));

    final repo = PostenRepository(db);
    expect(await repo.zusammenfuehren(Postenart.einnahme, zinsen), 2);
    expect(await repo.zusammenfuehren(Postenart.ausgabe, miete), 2);
    expect(await repo.zusammenfuehren(Postenart.ausgabe, versicherung), 1);
    await sobald(
      postenuebersichtProvider(Postenart.einnahme),
      (l) => l.value?.length == 2 && posten(l.requireValue, 'Tagesgeld-Zinsen').staende.length == 2,
    );
    await sobald(
      postenuebersichtProvider(Postenart.ausgabe),
      (l) =>
          l.value?.length == 2 &&
          posten(l.requireValue, 'Warmmiete').staende.length == 2 &&
          posten(l.requireValue, 'Gebäudeversicherung').staende.length == 1,
    );

    expect(await werte(), [for (final w in vorher) gleich(w)]);
    expect(verwendung(Listen.kategorienEinnahmen, kategorieKapitalertraege), 1);
    expect(verwendung(Listen.kategorienAusgaben, 'Wohnen'), 2);
    expect(verwendung(Listen.kategorienEinnahmen, 'Gehalt'), 1);
    expect((await uebersicht(Postenart.einnahme)).map((p) => p.posten.id),
        unorderedEquals([gehalt, zinsen.first]));
  });

  group('Laden', () {
    test('solange die Betragsänderungen laden, lädt die Übersicht', () async {
      final strom = StreamController<Map<int, List<Stand<double>>>>.broadcast();
      addTearDown(strom.close);
      await einnahme('Gehalt', 1000);
      anbieter(tag(2026, 12, 3), dazu: [
        betragsstaendeProvider(Postenart.einnahme).overrideWith((ref) => strom.stream),
      ]);
      container!.listen(postenuebersichtProvider(Postenart.einnahme), (_, _) {});
      // Die Ausgaben ohne Überschreibung kommen an, die Einnahmen nicht.
      await uebersicht(Postenart.ausgabe);
      expect(container!.read(postenuebersichtProvider(Postenart.einnahme)),
          isA<AsyncLoading<List<PostenMitStand>>>());

      final fertig = uebersicht(Postenart.einnahme);
      strom.add(const {});
      expect((await fertig).single.posten.bezeichnung, 'Gehalt');

      final gescheitert = sobald(postenuebersichtProvider(Postenart.einnahme), (u) => u.hasError);
      strom.addError(StateError('kaputt'));
      expect((await gescheitert).error, isA<StateError>());
    });

    for (final art in Postenart.values) {
      test('lädt der Strom der Betragsänderungen (${art.name}) neu, meldet die Vorlage laedtNeu',
          () async {
        final strom = StreamController<Map<int, List<Stand<double>>>>.broadcast();
        addTearDown(strom.close);
        anbieter(tag(2027, 2, 14), dazu: [
          betragsstaendeProvider(art).overrideWith((ref) => strom.stream),
        ]);
        container!.listen(abschlussvorlageProvider, (_, _) {});
        await sobald(archivjahreProvider, (a) => a.hasValue);
        expect(container!.read(abschlussvorlageProvider).hasValue, isFalse);

        final fertig = sobald(abschlussvorlageProvider, (v) => v.hasValue);
        strom.add(const {});
        expect((await fertig).requireValue.laedtNeu, isFalse);

        container!.invalidate(betragsstaendeProvider(art));
        final neu = await sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu ?? false);
        expect(neu.requireValue.abschluss.jahr, 2026);

        final wieder = sobald(abschlussvorlageProvider, (v) => v.value?.laedtNeu == false);
        strom.add(const {});
        await wieder;
      });
    }
  });

  group('Abgleich fester Ausgaben', () {
    Future<int> ausgabeId(String name) => (db.select(db.ausgaben)
          ..where((a) => a.bezeichnung.equals(name)))
        .map((a) => a.id)
        .getSingle();

    Future<void> typSetzen(String beschreibung, String typ) =>
        (db.update(db.buchungen)..where((b) => b.beschreibung.equals(beschreibung)))
            .write(BuchungenCompanion(typ: Value(typ)));

    Future<Map<int, Abbuchung>> abgleich() => wert(ausgabenabgleichProvider);

    test('die Mappe gleicht vier feste Ausgaben wie geplant ab', () async {
      await ladeMappe(db);
      anbieter(tag(2026, 12, 3));
      final ergebnis = await abgleich();
      expect(ergebnis, hasLength(4));
      expect(ergebnis.values.where((a) => a.abweichend), isEmpty);
      expect(ergebnis[await ausgabeId('Warmmiete')]!.beschreibung, 'Miete November');
      expect(container!.read(ausgabenAbweichendProvider), 0);
    });

    test('nur die Kostenart „Fix“ nimmt teil', () async {
      await ladeMappe(db);
      await (db.update(db.ausgaben)..where((a) => a.bezeichnung.equals('Warmmiete')))
          .write(const AusgabenCompanion(art: Value('Variabel')));
      anbieter(tag(2026, 12, 3));
      final ergebnis = await abgleich();
      expect(ergebnis, hasLength(3));
      expect(ergebnis.containsKey(await ausgabeId('Warmmiete')), isFalse);
    });

    for (final typ in [buchungstypErstattung, buchungstypUmbuchungAbgang, 'Lastschrift']) {
      test('eine Buchung vom Typ „$typ“ gleicht keine Ausgabe ab', () async {
        await ladeMappe(db);
        await typSetzen('Miete November', typ);
        final miete = await ausgabeId('Warmmiete');
        anbieter(tag(2026, 12, 3));
        final oktober = (await abgleich())[miete]!;
        expect(oktober.monat, tag(2026, 10, 1));
        expect(oktober.beschreibung, 'Miete Oktober');

        await typSetzen('Miete Oktober', typ);
        final ohne = await sobald(
          ausgabenabgleichProvider,
          (a) => a.hasValue && !a.requireValue.containsKey(miete),
        );
        expect(ohne.requireValue, hasLength(3));
      });
    }

    test('eine höhere Abbuchung im Dezember weicht ab', () async {
      await ladeMappe(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: tag(2026, 12, 1),
            beschreibung: 'Miete Dezember',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 1180,
          ));
      anbieter(tag(2026, 12, 3));
      final miete = (await abgleich())[await ausgabeId('Warmmiete')]!;
      expect(miete.monat, tag(2026, 12, 1));
      expect(miete.abweichend, isTrue);
      expect(container!.read(ausgabenAbweichendProvider), 1);
      expect(abbuchungText(miete),
          'Abbuchung Dezember 2026: ${euro(1180)} (${euroMitVorzeichen(30)})');
      expect(abbuchungTooltip(miete),
          'Abbuchung Dezember 2026: ${euro(1180)} (${euroMitVorzeichen(30)}) '
          '· Buchung „Miete Dezember“');
      expect(abbuchungBandText(miete),
          'Abbuchung Dezember 2026: ${euro(1180)} – ${euro(30)} mehr als geplant '
          '(Buchung „Miete Dezember“).');
    });

    test('Texte bei niedrigerer Abbuchung und ohne Beschreibung', () {
      final weniger = Abbuchung(
        monat: tag(2026, 12, 1),
        betrag: 1120,
        geplant: 1150,
        beschreibung: '  \n ',
      );
      expect(abbuchungText(weniger),
          'Abbuchung Dezember 2026: ${euro(1120)} (${euroMitVorzeichen(-30)})');
      expect(abbuchungTooltip(weniger), abbuchungText(weniger));
      expect(abbuchungBandText(weniger),
          'Abbuchung Dezember 2026: ${euro(1120)} – ${euro(30)} weniger als geplant.');
      final geplant =
          Abbuchung(monat: tag(2026, 11, 1), betrag: 63, geplant: 63, beschreibung: 'Ticket');
      expect(abbuchungText(geplant), 'Abbuchung November 2026 wie geplant');
      expect(abbuchungTooltip(geplant),
          'Abbuchung November 2026 wie geplant · Buchung „Ticket“');
    });

    test('ohne passende Posten gibt es keine Zahl', () async {
      await ausgabe('Miete', 1000);
      anbieter(tag(2026, 12, 3));
      expect(await abgleich(), isEmpty);
      expect(container!.read(ausgabenAbweichendProvider), isNull);
    });
  });

  group('postenglieder', () {
    test('je Posten je Abschnitt ein Glied, in der Reihenfolge der Posten', () {
      final finanzamt =
          ausgabeMitStand(7, beginn: tag(2027, 2, 15), staende: {tag(2027, 7, 1): 300});
      final miete = ausgabeMitStand(3,
          bezeichnung: 'Miete',
          intervall: 'monatlich',
          zahlungenProJahr: 12,
          betrag: 900,
          ende: tag(2028, 1, 31));

      final glieder = postenglieder([finanzamt, miete]);

      expect([for (final g in glieder) g.posten.id], [7, 7, 3]);
      expect([for (final g in glieder) g.glied], [
        (
          bezeichnung: 'Vorauszahlung Finanzamt',
          intervall: 'vierteljährlich',
          zahlungenProJahr: 4,
          betrag: 275.0,
          beginn: tag(2027, 2, 15),
          ende: tag(2027, 6, 30),
        ),
        (
          bezeichnung: 'Vorauszahlung Finanzamt',
          intervall: 'vierteljährlich',
          zahlungenProJahr: 4,
          betrag: 300.0,
          beginn: tag(2027, 7, 1),
          ende: null,
        ),
        (
          bezeichnung: 'Miete',
          intervall: 'monatlich',
          zahlungenProJahr: 12,
          betrag: 900.0,
          beginn: null,
          ende: tag(2028, 1, 31),
        ),
      ]);
    });

    test('ein Posten ohne Nummer bleibt außen vor', () {
      final glieder = postenglieder([ausgabeMitStand(null), ausgabeMitStand(2)]);
      expect([for (final g in glieder) g.posten.id], [2]);
      expect(postenglieder(const []), isEmpty);
    });
  });

  group('ausgabenketten', () {
    List<Ausgabenkette> ketten(List<PostenMitStand> posten, DateTime von, DateTime bis) =>
        ausgabenketten(postenglieder(posten), von: von, bis: bis);

    test('275,00 € vierteljährlich ab 15.02.2027: beide Ränder zählen mit', () {
      final posten = [ausgabeMitStand(5, beginn: tag(2027, 2, 15))];
      final kette = ketten(posten, tag(2027, 2, 15), tag(2028, 2, 15)).single;

      expect(kette.ausgaben, {5});
      expect(kette.abstandMonate, 3);
      expect(kette.zahltage, [
        (tag: tag(2027, 2, 15), betrag: 275.0, glied: 0),
        (tag: tag(2027, 5, 15), betrag: 275.0, glied: 0),
        (tag: tag(2027, 8, 15), betrag: 275.0, glied: 0),
        (tag: tag(2027, 11, 15), betrag: 275.0, glied: 0),
        (tag: tag(2028, 2, 15), betrag: 275.0, glied: 0),
      ]);
    });

    test('je Zahltag gilt der Betrag dieses Tages, der Index meint die ganze Gliederliste', () {
      final posten = [
        ausgabeMitStand(1, bezeichnung: 'Ohne Beginn'),
        ausgabeMitStand(5, beginn: tag(2027, 2, 15), staende: {tag(2027, 8, 1): 310}),
      ];
      final kette = ketten(posten, tag(2027, 5, 1), tag(2027, 8, 31)).single;

      expect(kette.ausgaben, {5});
      expect(kette.zahltage, [
        (tag: tag(2027, 5, 15), betrag: 275.0, glied: 1),
        (tag: tag(2027, 8, 15), betrag: 310.0, glied: 2),
      ]);
    });

    test('früher geteilte Einträge sind eine Kette mit den Nummern aller Glieder', () {
      final kette = ketten([
        ausgabeMitStand(4, beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30)),
        ausgabeMitStand(9, betrag: 300, beginn: tag(2027, 7, 1)),
      ], tag(2027, 1, 1), tag(2027, 12, 31)).single;

      expect(kette.ausgaben, {4, 9});
      expect([for (final z in kette.zahltage) (z.tag, z.betrag)], [
        (tag(2027, 2, 15), 275.0),
        (tag(2027, 5, 15), 275.0),
        (tag(2027, 8, 15), 300.0),
        (tag(2027, 11, 15), 300.0),
      ]);
    });

    test('zwei gleichnamige Ausgaben mit Änderung am 01.07.2027 stehen in je zwei Ketten', () {
      final ergebnis = ketten([
        for (final id in [1, 2])
          ausgabeMitStand(id, beginn: tag(2027, 2, 15), staende: {tag(2027, 7, 1): 300}),
      ], tag(2027, 1, 1), tag(2027, 12, 31));

      expect([for (final k in ergebnis) k.ausgaben], [
        {1},
        {1},
        {2},
        {2},
      ]);
      expect([for (final k in ergebnis) k.zahltage], [
        [
          (tag: tag(2027, 2, 15), betrag: 275.0, glied: 0),
          (tag: tag(2027, 5, 15), betrag: 275.0, glied: 0),
        ],
        [
          (tag: tag(2027, 7, 1), betrag: 300.0, glied: 1),
          (tag: tag(2027, 10, 1), betrag: 300.0, glied: 1),
        ],
        [
          (tag: tag(2027, 2, 15), betrag: 275.0, glied: 2),
          (tag: tag(2027, 5, 15), betrag: 275.0, glied: 2),
        ],
        [
          (tag: tag(2027, 7, 1), betrag: 300.0, glied: 3),
          (tag: tag(2027, 10, 1), betrag: 300.0, glied: 3),
        ],
      ]);
    });

    test('ohne Rhythmus oder Beginn keine Kette, mit Betrag 0 kein Zahltag', () {
      final ergebnis = ketten([
        ausgabeMitStand(1, intervall: 'monatlich', zahlungenProJahr: 12, beginn: tag(2027, 1, 1)),
        ausgabeMitStand(2, intervall: 'ab und zu', zahlungenProJahr: null, beginn: tag(2027, 1, 1)),
        ausgabeMitStand(3),
        ausgabeMitStand(4,
            bezeichnung: 'Pause',
            beginn: tag(2027, 2, 15),
            staende: {tag(2027, 5, 1): 0, tag(2027, 8, 1): 280}),
      ], tag(2027, 1, 1), tag(2027, 8, 31));

      expect(ergebnis.single.ausgaben, {4});
      expect([for (final z in ergebnis.single.zahltage) (z.tag, z.betrag)], [
        (tag(2027, 2, 15), 275.0),
        (tag(2027, 8, 15), 280.0),
      ]);
    });
  });

  group('ausgabenkettenProvider', () {
    final zeitraum = (von: tag(2026, 11, 1), bis: tag(2030, 3, 1));

    setUp(() async {
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Vorauszahlung Finanzamt',
            kategorie: 'Steuern',
            art: 'Fix',
            betrag: 275,
            intervall: 'vierteljährlich',
            beginn: Value(tag(2027, 2, 15)),
          ));
    });

    ProviderSubscription<AsyncValue<List<Ausgabenkette>>> hoere([
      List<Override> weitere = const [],
    ]) =>
        (container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            datenbankProvider.overrideWithValue(db),
            stichtagProvider.overrideWithValue(tag(2026, 12, 3)),
            ...weitere,
          ],
        ))
            .listen(ausgabenkettenProvider(zeitraum), (_, _) {}, fireImmediately: true);

    /// Wartet, bis der Stand von [abo] passt.
    Future<void> bis(
      ProviderSubscription<AsyncValue<List<Ausgabenkette>>> abo,
      bool Function(AsyncValue<List<Ausgabenkette>>) passt,
    ) async {
      final ende = DateTime.now().add(const Duration(seconds: 10));
      while (!passt(abo.read())) {
        if (DateTime.now().isAfter(ende)) fail('Vergeblich gewartet: ${abo.read()}');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('liefert die Ketten aus der Datenbank und folgt jeder Änderung', () async {
      final abo = hoere();
      expect(abo.read(), isA<AsyncLoading<List<Ausgabenkette>>>());
      await bis(abo, (w) => w.hasValue && !w.isLoading);

      final kette = abo.read().requireValue.single;
      expect(kette.ausgaben, {1});
      expect(kette.zahltage.first, (tag: tag(2027, 2, 15), betrag: 275.0, glied: 0));
      expect(kette.zahltage.last, (tag: tag(2030, 2, 15), betrag: 275.0, glied: 0));
      expect(kette.zahltage, hasLength(13));

      await PostenRepository(db)
          .standSpeichern(Postenart.ausgabe, 1, gueltigAb: tag(2028, 1, 1), betrag: 300);
      await bis(abo, (w) => w.value?.single.zahltage.last.betrag == 300);
      expect(abo.read().requireValue.single.zahltage[3].betrag, 275);
      expect(abo.read().requireValue.single.zahltage[4].betrag, 300);
    });

    test('ein Fehler der Ausgaben kommt an', () async {
      final abo = hoere([
        postenzeilenProvider(Postenart.ausgabe)
            .overrideWith((ref) => Stream.error(StateError('Ausgaben nicht lesbar'))),
      ]);
      await bis(abo, (w) => w.hasError);
      expect(abo.read().error, isA<StateError>());
      expect(abo.read().hasValue, isFalse);
    });

    test('solange eine Quelle keinen Wert hat, lädt er; ein späterer Fehler verdrängt den Wert',
        () async {
      final staende = StreamController<Map<int, List<Stand<double>>>>();
      addTearDown(() => unawaited(staende.close()));
      final abo = hoere([
        betragsstaendeProvider(Postenart.ausgabe).overrideWith((ref) => staende.stream),
      ]);
      await container!.read(intervalleProvider.future);
      await container!.read(postenzeilenProvider(Postenart.ausgabe).future);
      await container!.pump();
      expect(abo.read(), isA<AsyncLoading<List<Ausgabenkette>>>());

      staende.add(const {});
      await bis(abo, (w) => w.hasValue);
      staende.addError(StateError('Beträge nicht lesbar'));
      await bis(abo, (w) => w.hasError);
      expect(abo.read().hasValue, isFalse);
    });

    /// Ersetzt eine Quelle: erst [alt], nach dem Verwerfen der Strom [spaeter],
    /// der erst liefert, wenn der Test es sagt.
    Future<void> laedtNeu<T>({
      required StreamProvider<T> quelle,
      required Stream<T> Function() alt,
      required T neuerWert,
      required List<double> betraege,
    }) async {
      final spaeter = StreamController<T>();
      addTearDown(() => unawaited(spaeter.close()));
      var neu = false;
      final abo = hoere([
        quelle.overrideWith((ref) => neu ? spaeter.stream : alt()),
      ]);
      await bis(abo, (w) => w.hasValue && !w.isLoading);
      expect(abo.read().requireValue.single.zahltage, hasLength(13));

      neu = true;
      container!.invalidate(quelle);
      await container!.pump();
      // Die Übersicht behält ihren alten Wert, ohne dass man es ihr ansieht.
      final uebersicht = container!.read(postenuebersichtProvider(Postenart.ausgabe));
      expect(uebersicht.hasValue, isTrue);
      expect(uebersicht.isLoading, isFalse);
      expect(abo.read(), isA<AsyncLoading<List<Ausgabenkette>>>());
      expect(abo.read().hasValue, isFalse);

      spaeter.add(neuerWert);
      await bis(abo, (w) => w.hasValue && !w.isLoading);
      expect([
        for (final k in abo.read().requireValue)
          for (final z in k.zahltage) z.betrag,
      ], betraege);
    }

    test('laden die Ausgaben neu, gilt ihr alter Wert nicht weiter', () => laedtNeu(
          quelle: postenzeilenProvider(Postenart.ausgabe),
          alt: () => PostenRepository(db).beobachte(Postenart.ausgabe),
          neuerWert: const <Posten>[],
          betraege: const [],
        ));

    test('laden die Betragsänderungen neu, gilt ihr alter Wert nicht weiter', () => laedtNeu(
          quelle: betragsstaendeProvider(Postenart.ausgabe),
          alt: () => PostenRepository(db).beobachteStaende(Postenart.ausgabe),
          neuerWert: {
            1: [Stand(gueltigAb: tag(2030, 1, 1), wert: 300.0)],
          },
          betraege: [for (var i = 0; i < 12; i++) 275, 300],
        ));

    test('laden die Intervalle neu, gilt ihr alter Wert nicht weiter', () => laedtNeu(
          quelle: intervalleProvider,
          alt: () => Stream.value(const {'vierteljährlich': 4}),
          neuerWert: const {'vierteljährlich': 1},
          betraege: const [275, 275, 275, 275],
        ));
  });
}
