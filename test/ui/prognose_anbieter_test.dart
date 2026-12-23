// Summe der Konten, Vergleich mit dem Anfangssaldo, Prognose und Überleitung
// über die Anbieter – mit echten Buchungen und Zahlungen in einer Datenbank im
// Arbeitsspeicher.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart' show zahlungsartKreditrate;
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/jahresplan/prognose.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/kontensumme.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/haushaltsbuch/konten_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/prognose_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    await db.setzeEinstellung(Einstellung.planjahr, '2027');
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2000');
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  /// Die Anbieter mit dem [stichtag], vorgegeben der 10.02.2027.
  ProviderContainer anbieter({DateTime? stichtag, List<Override> dazu = const []}) =>
      container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(stichtag ?? tag(2027, 2, 10)),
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

  /// Das Girokonto der neuen Datenbank (das Konto aus der Umstellung), mit
  /// [stand] am [am] als Anfangsstand.
  Future<int> giro({double? stand = 2000, DateTime? am}) async {
    final id = (await (db.select(db.konten)..where((k) => k.bestand.equals(true))).getSingle()).id;
    await (db.update(db.konten)..where((k) => k.id.equals(id))).write(KontenCompanion(
      anfangsstand: Value(stand),
      anfangsstandAm: Value(stand == null ? null : am ?? tag(2027, 1, 1)),
    ));
    return id;
  }

  Future<int> konto(String name, String art, double? stand, {DateTime? am}) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: name,
            art: art,
            anfangsstand: Value(stand),
            anfangsstandAm: Value(stand == null ? null : am ?? tag(2027, 1, 1)),
          ));

  /// Ohne [kontoId] mit leerer Kontospalte – wie eine Zeile aus der Zeit vor
  /// den Konten.
  Future<void> buchung(
    int? kontoId,
    DateTime datum,
    String typ,
    double betrag, {
    String kategorie = 'Sonstiges',
    int? gegenkonto,
  }) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum,
            beschreibung: typ,
            kategorie: typ.startsWith('Umbuchung') ? buchungskategorieUmbuchung : kategorie,
            typ: typ,
            betrag: betrag,
            kontoId: Value(kontoId),
            gegenkontoId: Value(gegenkonto),
          ));

  Future<void> zahlung(
    int? kontoId,
    DateTime datum,
    String zuordnung,
    double betrag, {
    String zahlungsart = zahlungsartVertrag,
    bool? zufluss,
  }) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsart,
            zuordnung: zuordnung,
            betrag: betrag,
            kontoId: Value(kontoId),
            zufluss: Value(zufluss),
          ));

  Future<void> vertrag(String name, double betrag, int? zielkontoId) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: 'Sparen & Vorsorge',
            betrag: betrag,
            intervall: 'monatlich',
            zielkontoId: Value(zielkontoId),
          ));

  Future<void> ausgabe(String name, String kategorie, double betrag, {int? zielkontoId}) =>
      db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: name,
            kategorie: kategorie,
            art: 'Fix',
            betrag: betrag,
            intervall: 'monatlich',
            zielkontoId: Value(zielkontoId),
          ));

  /// Der Plan des Beispiels: Gehalt 4.000, Miete 1.200, Lebensmittel 700,
  /// Sonstiges 500 – ohne die Sparrate.
  Future<void> haushalt() async {
    await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: 'Gehalt',
          kategorie: 'Gehalt',
          betrag: 4000,
          intervall: 'monatlich',
        ));
    await ausgabe('Miete', 'Wohnen', 1200);
    await ausgabe('Lebensmittel', 'Lebensmittel', 700);
    await ausgabe('Sonstiges', 'Sonstiges', 500);
  }

  /// Die vier Konten des Beispiels.
  late int g, h, v, t;

  /// Giro 2.000, Haushaltskonto 500, Visa −300 und Tagesgeld 10.000, alle am
  /// [am] (vorgegeben 01.01.2027).
  Future<void> vierKonten({DateTime? am, double giroStand = 2000}) async {
    g = await giro(stand: giroStand, am: am);
    h = await konto('Haushaltskonto', kontoartGemeinschaftskonto, 500, am: am);
    v = await konto('Visa', kontoartKreditkarte, -300, am: am);
    t = await konto('Tagesgeld', kontoartTagesgeld, 10000, am: am);
  }

  /// Ein Monat nach Plan im Haushaltsbuch: Gehalt 4.000 aufs Giro; vom Giro
  /// Miete 1.200, Haushaltsgeld 800 aufs Haushaltskonto, die Sparrate 300
  /// aufs Tagesgeld, der Visa-Ausgleich 300 und Sonstiges 200; Lebensmittel
  /// 700 vom Haushaltskonto, Sonstiges 300 mit der Visa. Mit [vertrag] ist
  /// die Sparrate eine Zahlung auf diesen Vertrag statt einer Ausgabe.
  Future<void> monatNachPlan(int jahr, int monat, {String? vertrag}) async {
    DateTime am(int t) => tag(jahr, monat, t);
    await buchung(g, am(1), buchungstypEinnahme, 4000, kategorie: 'Gehalt');
    await buchung(g, am(2), buchungstypAusgabe, 1200, kategorie: 'Wohnen');
    await buchung(g, am(3), buchungstypUmbuchungAbgang, 800, gegenkonto: h);
    await buchung(h, am(3), buchungstypUmbuchungZugang, 800, gegenkonto: g);
    if (vertrag == null) {
      await buchung(g, am(3), buchungstypAusgabe, 300,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
    } else {
      await zahlung(g, am(3), vertrag, 300);
    }
    await buchung(t, am(4), buchungstypUmbuchungZugang, 300, gegenkonto: g);
    await buchung(h, am(10), buchungstypAusgabe, 700, kategorie: 'Lebensmittel');
    await buchung(v, am(12), buchungstypAusgabe, 300);
    await buchung(g, am(15), buchungstypAusgabe, 200);
    await buchung(g, am(20), buchungstypUmbuchungAbgang, 300, gegenkonto: v);
    await buchung(v, am(20), buchungstypUmbuchungZugang, 300, gegenkonto: g);
  }

  group('Beispielhaushalt mit Sparrate aufs Tagesgeld', () {
    test('Prognose Januar 13.800 und Dezember 31.400, Anfangssaldo weicht ab', () async {
      await vierKonten();
      await haushalt();
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: t);
      await monatNachPlan(2027, 1);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.jahr, 2027);
      expect(konten.vorjahresende.lautBank, closeTo(12200, 0.005));
      expect(konten.vorjahresende.rechnerisch, closeTo(12200, 0.005));
      final januar = konten.monatsenden.first;
      expect(januar.tag, tag(2027, 1, 31));
      expect(januar.rechnerisch, closeTo(13800, 0.005));
      expect({for (final k in januar.zaehlt) k.name: k.rechnerischCent}, {
        'Girokonto': 320000,
        'Haushaltskonto': 60000,
        'Visa': -30000,
        'Tagesgeld': 1030000,
      });
      expect(konten.monatsenden.last.tag, tag(2027, 12, 31));
      // Nur die Sparrate mit Gegenkonto Tagesgeld bleibt auf einem Konto; die
      // Umbuchungen sind neutral.
      expect(konten.istAufEigeneKonten.first, closeTo(300, 0.005));
      expect(konten.istAufEigeneKonten.skip(1), everyElement(0));
      expect(konten.zuflussZahlungen, everyElement(0));

      final plan = await wert(jahresplanProvider);
      expect(plan.kontostandJahresende, closeTo(21200, 0.005));
      expect(plan.monate.first.istSaldo, closeTo(1300, 0.005));

      final prognose = (await wert(kontostandprognoseProvider))!;
      expect(prognose, hasLength(12));
      expect(prognose.first, closeTo(13800, 0.005));
      expect(prognose[1], closeTo(15400, 0.005));
      expect(prognose.last, closeTo(31400, 0.005));
      // Prognose minus Plan ist die Summe zum Jahresbeginn minus Anfangssaldo.
      expect(prognose.last - plan.kontostandJahresende, closeTo(12200 - 2000, 0.005));

      final vergleich = await wert(anfangssaldoVergleichProvider);
      expect(vergleich, isA<AnfangssaldoWeichtAb>());
      final abweichung = vergleich as AnfangssaldoWeichtAb;
      expect(abweichung.summeCent, 1220000);
      expect(abweichung.abweichungCent, 1020000);
      expect(abweichung.lautBank, isTrue);
      expect(abweichung.beginnenSpaeter, isEmpty);

      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restmonat, tag(2027, 1, 1));
      expect(ueberleitung.restCent, 0);
      // Die Abweichung vom Anfangssaldo meldet schon der Vergleich.
      expect(ueberleitung.startdifferenzCent, isNull);
      expect(ueberleitung.zeigen, isFalse);

      final amJahresende = await wert(kontensummeAmProvider(tag(2026, 12, 31)));
      expect(amJahresende.lautBankCent, 1220000);
      final amMonatsende = await wert(kontensummeAmProvider(tag(2027, 1, 31)));
      expect(amMonatsende.rechnerischCent, 1380000);
      expect(amMonatsende.lautBank, isNull);
    });

    test('nach „Summe übernehmen“: Plan Dezember gleich der Prognose 31.400', () async {
      await vierKonten();
      await haushalt();
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: t);
      await monatNachPlan(2027, 1);
      await db.setzeEinstellung(Einstellung.anfangssaldo, '12200');
      anbieter();

      final plan = await wert(jahresplanProvider);
      expect(plan.kontostandJahresende, closeTo(31400, 0.005));
      expect((await wert(kontostandprognoseProvider))!.last, closeTo(31400, 0.005));
      expect(await wert(anfangssaldoVergleichProvider), isA<AnfangssaldoGleich>());
      expect((await wert(ueberleitungProvider))!.zeigen, isFalse);
    });

    test('die Sparrate als Vertrag mit Zielkonto: Rest 0 ohne Scheinrest', () async {
      await vierKonten();
      await haushalt();
      await vertrag('Sparplan Tagesgeld', 300, t);
      await monatNachPlan(2027, 1, vertrag: 'Sparplan Tagesgeld');
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, closeTo(300, 0.005));
      expect(konten.monatsenden.first.rechnerisch, closeTo(13800, 0.005));

      final plan = await wert(jahresplanProvider);
      expect(plan.kontostandJahresende, closeTo(21200, 0.005));
      // 4.000 − (2.400 Buchungen + 300 Zahlung)
      expect(plan.monate.first.istSaldo, closeTo(1300, 0.005));

      expect((await wert(kontostandprognoseProvider))!.last, closeTo(31400, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCent, 0);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('Depot, nicht geführt: Juni 17.800, Dezember 27.400, Rest −4.000', () async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '12200');
      await vierKonten();
      await haushalt();
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: t);
      for (var monat = 1; monat <= 6; monat++) {
        await monatNachPlan(2027, monat);
      }
      // Ins Depot und zurück – ein Konto, das die App nicht führt.
      await buchung(t, tag(2027, 3, 10), buchungstypUmbuchungAbgang, 5000);
      await buchung(g, tag(2027, 6, 10), buchungstypUmbuchungZugang, 1000);
      anbieter(stichtag: tag(2027, 7, 15));

      final konten = await wert(kontenjahrProvider);
      expect(konten.monatsenden[5].rechnerisch, closeTo(17800, 0.005));
      expect(konten.istAufEigeneKonten.take(6), everyElement(closeTo(300, 0.005)));

      final plan = await wert(jahresplanProvider);
      expect(plan.monate[5].kontostand, closeTo(21800, 0.005));
      expect(plan.kontostandJahresende, closeTo(31400, 0.005));

      final prognose = (await wert(kontostandprognoseProvider))!;
      expect(prognose[5], closeTo(17800, 0.005));
      expect(prognose.last, closeTo(27400, 0.005));

      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [
        0,
        0,
        -500000,
        -500000,
        -500000,
        -400000,
        ...List.filled(6, null),
      ]);
      expect(ueberleitung.restmonat, tag(2027, 6, 1));
      expect(ueberleitung.rest, closeTo(-4000, 0.005));
      expect(ueberleitung.zeigen, isTrue);
      expect(await wert(anfangssaldoVergleichProvider), isA<AnfangssaldoGleich>());
    });

    test('Abgleich zum 31.12. weicht um 40 ab: Startdifferenz, Dezember 31.440', () async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '12200');
      // Konten ab 01.01.2026; das Giro steht rechnerisch bei 2.040, laut Bank
      // bei 2.000 – eine Gebühr über 40 fehlt im Haushaltsbuch.
      await vierKonten(am: tag(2026, 1, 1), giroStand: 2040);
      for (final (id, stand) in [(g, 2000.0), (h, 500.0), (v, -300.0), (t, 10000.0)]) {
        await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
              kontoId: id,
              datum: tag(2026, 12, 31),
              kontostand: stand,
            ));
      }
      await haushalt();
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: t);
      await monatNachPlan(2027, 1);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.vorjahresende.lautBankCent, 1220000);
      expect(konten.vorjahresende.gemischtCent, 1220000);
      expect(konten.vorjahresende.rechnerischCent, 1224000);
      expect(konten.monatsenden.first.rechnerisch, closeTo(13840, 0.005));

      expect(await wert(anfangssaldoVergleichProvider), isA<AnfangssaldoGleich>());
      expect((await wert(kontostandprognoseProvider))!.last, closeTo(31440, 0.005));
      expect((await wert(jahresplanProvider)).kontostandJahresende, closeTo(31400, 0.005));

      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCent, 0);
      expect(ueberleitung.startdifferenzCent, 4000);
      expect(ueberleitung.startdifferenzKonten, [(id: g, name: 'Girokonto')]);
      expect(ueberleitung.zeigen, isTrue);

      // Die Gebühr nachgetragen: Die Konten stimmen, die Prognose ist der Plan.
      await buchung(g, tag(2026, 12, 15), buchungstypAusgabe, 40);
      final danach = await sobald(
        kontostandprognoseProvider,
        (AsyncValue<List<double>?> p) => (p.value?.last ?? 0) < 31420,
      );
      expect(danach.requireValue!.last, closeTo(31400, 0.005));
      final ohneBand = await sobald(
        ueberleitungProvider,
        (AsyncValue<Ueberleitung?> u) => u.value?.startdifferenzCent == null,
      );
      expect(ohneBand.requireValue!.zeigen, isFalse);
    });
  });

  group('Ausgaben auf eigene Konten im Haushaltsbuch', () {
    test('das eigene Konto, „kein Gegenkonto“ oder ein unbekanntes zählen nicht', () async {
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
      await buchung(g, tag(2027, 1, 5), buchungstypAusgabe, 300, gegenkonto: g);
      await buchung(g, tag(2027, 1, 6), buchungstypAusgabe, 100,
          gegenkonto: gegenkontoKeines);
      await buchung(g, tag(2027, 1, 7), buchungstypAusgabe, 50, gegenkonto: 99);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, 0);
      // Das Geld hat die Summe verlassen, genau wie es das Ist sagt.
      expect(konten.monatsenden.first.rechnerisch, closeTo(12000 - 450, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCent, 0);
    });

    test('ein Gegenkonto zählt erst ab dem Vortag seines Anfangsdatums', () async {
      g = await giro();
      // Das Tagesgeld zählt ab dem 28.02.2027 (Anfangsstand am 01.03.).
      t = await konto('Tagesgeld', kontoartTagesgeld, 1000, am: tag(2027, 3, 1));
      await buchung(g, tag(2027, 1, 15), buchungstypAusgabe, 300, gegenkonto: t);
      await buchung(t, tag(2027, 1, 15), buchungstypUmbuchungZugang, 300, gegenkonto: g);
      await buchung(g, tag(2027, 2, 27), buchungstypAusgabe, 100, gegenkonto: t);
      await buchung(g, tag(2027, 2, 28), buchungstypAusgabe, 200, gegenkonto: t);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, 0);
      expect(konten.istAufEigeneKonten[1], closeTo(200, 0.005));
      // Im Januar gehört das Tagesgeld noch nicht zur Summe: Die Sparrate hat
      // sie verlassen, ohne Scheinrest.
      final januar = konten.monatsenden.first;
      expect(januar.beginntSpaeter.single.name, 'Tagesgeld');
      expect(januar.rechnerisch, closeTo(1700, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restmonat, tag(2027, 1, 1));
      expect(ueberleitung.restCent, 0);
    });

    test('Einnahmen, Erstattungen und Eingänge mit eigenem Konto zählen mit Minus', () async {
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
      await vertrag('Sparplan', 300, t);
      await buchung(g, tag(2027, 1, 5), buchungstypErstattung, 50, gegenkonto: t);
      await buchung(t, tag(2027, 1, 5), buchungstypUmbuchungAbgang, 50, gegenkonto: g);
      await buchung(g, tag(2027, 1, 6), buchungstypEinnahme, 10,
          kategorie: 'Gehalt', gegenkonto: t);
      await buchung(t, tag(2027, 1, 6), buchungstypUmbuchungAbgang, 10, gegenkonto: g);
      await zahlung(g, tag(2027, 1, 7), 'Sparplan', 20, zufluss: true);
      await buchung(t, tag(2027, 1, 7), buchungstypUmbuchungAbgang, 20, gegenkonto: g);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, closeTo(-80, 0.005));
      expect(konten.zuflussZahlungen.first, closeTo(20, 0.005));
      expect(konten.zuflussZahlungen.skip(1), everyElement(0));
      // Zwischen den eigenen Konten hin und her: Die Summe bleibt.
      expect(konten.monatsenden.first.rechnerisch, closeTo(12000, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCent, 0);
    });

    test('eine leere Kontospalte gehört zum Konto aus der Umstellung', () async {
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
      await vertrag('Sparplan', 200, g);
      // Gegen- bzw. Zielkonto ist das Girokonto selbst: Das Geld hat die Summe
      // verlassen.
      await buchung(null, tag(2027, 1, 5), buchungstypAusgabe, 300, gegenkonto: g);
      await zahlung(null, tag(2027, 1, 6), 'Sparplan', 200);
      // Vom Tagesgeld aufs Girokonto: Das bleibt auf den Konten.
      await buchung(t, tag(2027, 1, 7), buchungstypAusgabe, 50, gegenkonto: g);
      await buchung(null, tag(2027, 1, 7), buchungstypUmbuchungZugang, 50, gegenkonto: t);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, closeTo(50, 0.005));
      expect(konten.monatsenden.first.rechnerisch, closeTo(12000 - 500, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCent, 0);
    });

    test('nur Bewegungen im Planjahr: der 31.12. davor und der 01.01. danach nicht', () async {
      g = await giro();
      // Das Tagesgeld zählt schon am 31.12.2026.
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
      await vertrag('Sparplan', 300, t);
      for (final am in [tag(2026, 12, 31), tag(2028, 1, 1)]) {
        await buchung(g, am, buchungstypAusgabe, 300, gegenkonto: t);
        await zahlung(g, am, 'Sparplan', 300);
        await zahlung(g, am, 'Sparplan', 20, zufluss: true);
      }
      await buchung(g, tag(2027, 1, 1), buchungstypAusgabe, 100, gegenkonto: t);
      await zahlung(g, tag(2027, 12, 31), 'Sparplan', 40);
      await zahlung(g, tag(2027, 12, 31), 'Sparplan', 5, zufluss: true);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, closeTo(100, 0.005));
      expect(konten.istAufEigeneKonten.skip(1).take(10), everyElement(0));
      expect(konten.istAufEigeneKonten.last, closeTo(40 - 5, 0.005));
      expect(konten.zuflussZahlungen.take(11), everyElement(0));
      expect(konten.zuflussZahlungen.last, closeTo(5, 0.005));
    });
  });

  group('Zahlungen auf Verträge mit Zielkonto', () {
    test('ein Kredit gleichen Namens und eine Zahlung vom Zielkonto zählen nicht', () async {
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
      await vertrag('Sparplan', 300, t);
      await zahlung(g, tag(2027, 1, 3), 'Sparplan', 250, zahlungsart: zahlungsartKreditrate);
      await zahlung(t, tag(2027, 1, 4), 'Sparplan', 300);
      await zahlung(g, tag(2027, 1, 5), 'Sparplan', 100);
      await buchung(t, tag(2027, 1, 5), buchungstypUmbuchungZugang, 100, gegenkonto: g);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, closeTo(100, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCent, 0);
    });

    test('gleichnamige Verträge: nur wenn alle dasselbe Zielkonto nennen', () async {
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
      await vertrag('Bausparen', 200, t);
      await vertrag('Bausparen', 200, null);
      await vertrag('Fonds', 50, t);
      await vertrag('Fonds', 50, t);
      await zahlung(g, tag(2027, 1, 3), 'Bausparen', 200);
      await zahlung(g, tag(2027, 1, 4), 'Fonds', 50);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.first, closeTo(50, 0.005));
    });

    test('ein Zielkonto zählt erst ab dem Vortag seines Anfangsdatums', () async {
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 1000, am: tag(2027, 3, 1));
      await vertrag('Sparplan', 300, t);
      await zahlung(g, tag(2027, 2, 27), 'Sparplan', 300);
      await zahlung(g, tag(2027, 2, 28), 'Sparplan', 200);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[1], closeTo(200, 0.005));
    });

    test('ein Eingang zählt bei jeder Zahlungsart: Erstattung auf einen Kredit', () async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '1000');
      g = await giro(stand: 1000);
      await buchung(g, tag(2027, 1, 1), buchungstypEinnahme, 3000, kategorie: 'Gehalt');
      await buchung(g, tag(2027, 1, 2), buchungstypAusgabe, 2400);
      await zahlung(g, tag(2027, 1, 10), 'Ratenkredit', 300, zahlungsart: zahlungsartKreditrate);
      // Der Kreditgeber erstattet 450 – von Hand als Zahlung auf den Kredit
      // übernommen, als Eingang aufs Konto.
      await zahlung(g, tag(2027, 1, 20), 'Ratenkredit', 450,
          zahlungsart: zahlungsartKreditrate, zufluss: true);
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.zuflussZahlungen.first, closeTo(450, 0.005));
      expect(konten.zuflussZahlungen.skip(1), everyElement(0));
      expect(konten.istAufEigeneKonten, everyElement(0));
      // 1.000 + 3.000 − 2.400 − 300 + 450
      expect(konten.monatsenden.first.rechnerisch, closeTo(1750, 0.005));
      // Das Ist zählt beide Zahlungen als Ausgabe: 3.000 − 3.150.
      expect((await wert(jahresplanProvider)).monate.first.istSaldo, closeTo(-150, 0.005));
      // 750 − (−150 + 0 + 2 × 450)
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat.first, 0);
      expect(ueberleitung.zeigen, isFalse);
    });
  });

  group('ein geschlossenes Gegen- oder Zielkonto nimmt nichts mehr auf', () {
    Future<void> schliessen(int id, DateTime am) =>
        (db.update(db.konten)..where((k) => k.id.equals(id)))
            .write(KontenCompanion(geschlossenAm: Value(am)));

    /// Giro 2.000 und Tagesgeld 10.000 ab 01.01.2027; der Anfangssaldo ist
    /// ihre Summe, damit kein Hinweis zum Jahresbeginn mitspricht.
    Future<void> zweiKonten() async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '12000');
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000);
    }

    /// Das Tagesgeld mit seinem [stand] am [am] aufs Giro ausgeglichen und am
    /// selben Tag geschlossen.
    Future<void> ausgleichenUndSchliessen(double stand, DateTime am) async {
      await buchung(t, am, buchungstypUmbuchungAbgang, stand, gegenkonto: g);
      await buchung(g, am, buchungstypUmbuchungZugang, stand, gegenkonto: t);
      await schliessen(t, am);
    }

    test('Vertrag mit Zielkonto: nach dem Schließen verlässt die Rate die Summe, ohne Rest',
        () async {
      await zweiKonten();
      await vertrag('Bausparen', 100, t);
      for (var monat = 1; monat <= 11; monat++) {
        await zahlung(g, tag(2027, monat, 1), 'Bausparen', 100);
        // Gegenbuchungen auf dem Tagesgeld nur, solange es offen ist.
        if (monat <= 8) {
          await buchung(t, tag(2027, monat, 1), buchungstypUmbuchungZugang, 100, gegenkonto: g);
        }
      }
      // 10.000 + 8 × 100
      await ausgleichenUndSchliessen(10800, tag(2027, 8, 15));
      anbieter(stichtag: tag(2027, 12, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten.take(8), everyElement(closeTo(100, 0.005)));
      expect(konten.istAufEigeneKonten.skip(8), everyElement(0));
      // Bis August bleibt die Rate auf den Konten; danach geht sie vom Giro weg.
      expect(konten.summen.take(8), everyElement(closeTo(12000, 0.005)));
      expect(konten.summen[8], closeTo(11900, 0.005));
      expect(konten.summen[9], closeTo(11800, 0.005));
      expect(konten.summen[10], closeTo(11700, 0.005));
      expect((await wert(jahresplanProvider)).monate[8].istSaldo, closeTo(-100, 0.005));

      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [...List.filled(11, 0), null]);
      expect(ueberleitung.restmonat, tag(2027, 11, 1));
      expect(ueberleitung.geschlossenMitStand, isEmpty);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('Ausgabe mit dem geschlossenen Tagesgeld als Gegenkonto: kein Rest', () async {
      await zweiKonten();
      await ausgleichenUndSchliessen(10000, tag(2027, 2, 15));
      await buchung(g, tag(2027, 3, 3), buchungstypAusgabe, 300,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      anbieter(stichtag: tag(2027, 4, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten, everyElement(0));
      expect(konten.summen[2], closeTo(11700, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [0, 0, 0, ...List.filled(9, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('am Schließtag selbst nimmt das Konto noch auf: Zahlung und Buchung zählen',
        () async {
      await zweiKonten();
      await vertrag('Bausparen', 100, t);
      final schliesstag = tag(2027, 3, 15);
      await zahlung(g, schliesstag, 'Bausparen', 100);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await buchung(g, schliesstag, buchungstypAusgabe, 300,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 300, gegenkonto: g);
      // 10.000 + 100 + 300
      await ausgleichenUndSchliessen(10400, schliesstag);
      anbieter(stichtag: tag(2027, 4, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[2], closeTo(400, 0.005));
      expect([...konten.istAufEigeneKonten.take(2), ...konten.istAufEigeneKonten.skip(3)],
          everyElement(0));
      expect(konten.summen[2], closeTo(12000, 0.005));
      expect((await wert(jahresplanProvider)).monate[2].istSaldo, closeTo(-400, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [0, 0, 0, ...List.filled(9, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('einen Tag vor dem Schließtag zählt es, einen Tag danach nicht mehr', () async {
      await zweiKonten();
      await vertrag('Bausparen', 100, t);
      await zahlung(g, tag(2027, 3, 14), 'Bausparen', 100);
      await buchung(g, tag(2027, 3, 14), buchungstypAusgabe, 20,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      await buchung(t, tag(2027, 3, 14), buchungstypUmbuchungZugang, 120, gegenkonto: g);
      // 10.000 + 120
      await ausgleichenUndSchliessen(10120, tag(2027, 3, 15));
      await zahlung(g, tag(2027, 3, 16), 'Bausparen', 40);
      await buchung(g, tag(2027, 3, 16), buchungstypAusgabe, 7,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      anbieter(stichtag: tag(2027, 4, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[2], closeTo(120, 0.005));
      // 2.000 − 100 − 20 + 10.120 − 40 − 7
      expect(konten.summen[2], closeTo(11953, 0.005));
      expect((await wert(jahresplanProvider)).monate[2].istSaldo, closeTo(-167, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [0, 0, 0, ...List.filled(9, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('Gegenbuchung am Schließtag, Ausgabe zwei Tage danach: zählt, kein Rest', () async {
      await zweiKonten();
      final schliesstag = tag(2027, 6, 15);
      // Die Auszahlung enthält die 100, die am Schließtag noch ankamen.
      await ausgleichenUndSchliessen(10100, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await buchung(g, tag(2027, 6, 17), buchungstypAusgabe, 100,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[5], closeTo(100, 0.005));
      expect([...konten.istAufEigeneKonten.take(5), ...konten.istAufEigeneKonten.skip(6)],
          everyElement(0));
      // Giro 2.000 + 10.100 − 100, Tagesgeld 10.000 + 100 − 10.100
      expect(konten.summen.take(6), everyElement(closeTo(12000, 0.005)));
      expect((await wert(jahresplanProvider)).monate[5].istSaldo, closeTo(-100, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [...List.filled(6, 0), ...List.filled(6, null)]);
      expect(ueberleitung.geschlossenMitStand, isEmpty);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('weites Paar: Ausgabe 20 Tage nach dem Schließtag zählt im Folgemonat', () async {
      await zweiKonten();
      final schliesstag = tag(2027, 6, 15);
      await ausgleichenUndSchliessen(10100, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await buchung(g, tag(2027, 7, 5), buchungstypAusgabe, 100,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      anbieter(stichtag: tag(2027, 8, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[6], closeTo(100, 0.005));
      expect([...konten.istAufEigeneKonten.take(6), ...konten.istAufEigeneKonten.skip(7)],
          everyElement(0));
      // Ende Juni liegen die 100 noch auf dem Giro: 2.000 + 10.100.
      expect(konten.summen[5], closeTo(12100, 0.005));
      expect(konten.summen[6], closeTo(12000, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      // Im Juni ist die Ausgabe noch nicht gebucht; im Juli ist alles erklärt.
      expect(ueberleitung.restCentJeMonat,
          [...List.filled(5, 0), 10000, 0, ...List.filled(5, null)]);
      expect(ueberleitung.restmonat, tag(2027, 7, 1));
      expect(ueberleitung.restCent, 0);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('Vertrag mit Zielkonto: Zugang am Schließtag, Zahlung danach zählt', () async {
      await zweiKonten();
      await vertrag('Bausparen', 100, t);
      final schliesstag = tag(2027, 6, 15);
      await ausgleichenUndSchliessen(10100, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await zahlung(g, tag(2027, 6, 17), 'Bausparen', 100);
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[5], closeTo(100, 0.005));
      expect(konten.summen[5], closeTo(12000, 0.005));
      expect((await wert(jahresplanProvider)).monate[5].istSaldo, closeTo(-100, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [...List.filled(6, 0), ...List.filled(6, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('ein Zugang auf einem dritten Konto ist nicht die Gegenseite der Zahlung', () async {
      await zweiKonten();
      final drittes = await konto('Haushaltskonto', kontoartGemeinschaftskonto, 0);
      await vertrag('Bausparen', 100, t);
      await ausgleichenUndSchliessen(10000, tag(2027, 6, 15));
      // Das Geld kam auf dem Haushaltskonto an, nicht auf dem Zielkonto.
      await zahlung(g, tag(2027, 6, 17), 'Bausparen', 100);
      await buchung(drittes, tag(2027, 6, 17), buchungstypUmbuchungZugang, 100,
          gegenkonto: g);
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten, everyElement(0));
      // Giro 2.000 + 10.000 − 100, Tagesgeld 0, Haushaltskonto 100
      expect(konten.summen[5], closeTo(12000, 0.005));
      expect((await wert(jahresplanProvider)).monate[5].istSaldo, closeTo(-100, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [...List.filled(5, 0), 10000, ...List.filled(6, null)]);
      expect(ueberleitung.zeigen, isTrue);
    });

    test('Gegenbuchung nach dem Schließtag: zählt, der Stand steht nur beim Konto', () async {
      await zweiKonten();
      await ausgleichenUndSchliessen(10000, tag(2027, 6, 15));
      await buchung(g, tag(2027, 6, 17), buchungstypAusgabe, 100,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      await buchung(t, tag(2027, 6, 17), buchungstypUmbuchungZugang, 100, gegenkonto: g);
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[5], closeTo(100, 0.005));
      // Giro 2.000 + 10.000 − 100, Tagesgeld 10.000 − 10.000 + 100
      expect(konten.summen[5], closeTo(12000, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [...List.filled(6, 0), ...List.filled(6, null)]);
      expect(ueberleitung.restCent, 0);
      final geschlossen = ueberleitung.geschlossenMitStand.single;
      expect(geschlossen.id, t);
      expect(geschlossen.rechnerischCent, 10000);
      expect(ueberleitung.zeigen, isTrue);
    });

    test('Erstattung einen Tag nach dem Schließtag, Abgang am Schließtag: zählt mit Minus',
        () async {
      await zweiKonten();
      final schliesstag = tag(2027, 6, 15);
      await ausgleichenUndSchliessen(9900, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungAbgang, 100, gegenkonto: g);
      await buchung(g, tag(2027, 6, 16), buchungstypErstattung, 100, gegenkonto: t);
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[5], closeTo(-100, 0.005));
      // Giro 2.000 + 9.900 + 100, Tagesgeld 10.000 − 9.900 − 100
      expect(konten.summen[5], closeTo(12000, 0.005));
      expect((await wert(jahresplanProvider)).monate[5].istSaldo, closeTo(100, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat, [...List.filled(6, 0), ...List.filled(6, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('ohne Paar zählt es nicht: anderer Betrag oder mehr als 31 Tage entfernt', () async {
      await zweiKonten();
      final schliesstag = tag(2027, 6, 15);
      // 10.000 + 100 + 50
      await ausgleichenUndSchliessen(10150, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 50, gegenkonto: g);
      await buchung(g, tag(2027, 6, 17), buchungstypAusgabe, 90,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      // 32 Tage nach dem Zugang über 50
      await buchung(g, tag(2027, 7, 17), buchungstypAusgabe, 50,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      anbieter(stichtag: tag(2027, 8, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten, everyElement(0));
      // Giro 2.000 + 10.150 − 90 und im Juli − 50; Tagesgeld 0
      expect(konten.summen[5], closeTo(12060, 0.005));
      expect(konten.summen[6], closeTo(12010, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      // Juni 60 − (−90), Juli 10 − (−90 − 50)
      expect(ueberleitung.restCentJeMonat,
          [...List.filled(5, 0), 15000, 15000, ...List.filled(5, null)]);
    });

    test('ein Zugang ist Gegenseite nur einer Ausgabe: die zweite nach dem Schließtag nicht',
        () async {
      await zweiKonten();
      final schliesstag = tag(2027, 6, 15);
      await ausgleichenUndSchliessen(10100, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await buchung(g, tag(2027, 6, 17), buchungstypAusgabe, 100,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      await buchung(g, tag(2027, 6, 18), buchungstypAusgabe, 100,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[5], closeTo(100, 0.005));
      // Giro 2.000 + 10.100 − 200, Tagesgeld 0
      expect(konten.summen[5], closeTo(11900, 0.005));
      expect((await wert(jahresplanProvider)).monate[5].istSaldo, closeTo(-200, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      // −100 − (−200 + 100): Die zweite Ausgabe hat die Summe verlassen.
      expect(ueberleitung.restCentJeMonat, [...List.filled(6, 0), ...List.filled(6, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('Vertrag mit Zielkonto: Zahlung 25 Tage nach dem Zugang am Schließtag zählt',
        () async {
      await zweiKonten();
      await vertrag('Bausparen', 100, t);
      final schliesstag = tag(2027, 6, 15);
      await ausgleichenUndSchliessen(10100, schliesstag);
      await buchung(t, schliesstag, buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await zahlung(g, tag(2027, 7, 10), 'Bausparen', 100);
      anbieter(stichtag: tag(2027, 8, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten[6], closeTo(100, 0.005));
      expect([...konten.istAufEigeneKonten.take(6), ...konten.istAufEigeneKonten.skip(7)],
          everyElement(0));
      expect(konten.summen[5], closeTo(12100, 0.005));
      expect(konten.summen[6], closeTo(12000, 0.005));
      expect((await wert(jahresplanProvider)).monate[6].istSaldo, closeTo(-100, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      expect(ueberleitung.restCentJeMonat,
          [...List.filled(5, 0), 10000, 0, ...List.filled(5, null)]);
      expect(ueberleitung.restCent, 0);
      expect(ueberleitung.zeigen, isFalse);
    });

    test('auch mit Paar zählt ein Gegen- oder Zielkonto erst ab seinem Anfang', () async {
      // Giro 2.000 ab 01.01.2027, gleich dem Anfangssaldo.
      g = await giro();
      // Das Tagesgeld zählt ab dem 28.02.2027 (Anfangsstand am 01.03.).
      t = await konto('Tagesgeld', kontoartTagesgeld, 10000, am: tag(2027, 3, 1));
      await vertrag('Bausparen', 30, t);
      await buchung(g, tag(2027, 1, 15), buchungstypAusgabe, 100,
          kategorie: 'Sparen & Vorsorge', gegenkonto: t);
      await zahlung(g, tag(2027, 1, 15), 'Bausparen', 30);
      await buchung(t, tag(2027, 1, 17), buchungstypUmbuchungZugang, 100, gegenkonto: g);
      await buchung(t, tag(2027, 1, 17), buchungstypUmbuchungZugang, 30, gegenkonto: g);
      // Ein geschlossenes Konto, damit die Paare gerechnet werden.
      await buchung(t, tag(2027, 6, 15), buchungstypUmbuchungAbgang, 10000, gegenkonto: g);
      await buchung(g, tag(2027, 6, 15), buchungstypUmbuchungZugang, 10000, gegenkonto: t);
      await schliessen(t, tag(2027, 6, 15));
      anbieter(stichtag: tag(2027, 7, 20));

      final konten = await wert(kontenjahrProvider);
      expect(konten.istAufEigeneKonten, everyElement(0));
      // Giro 2.000 − 130; das Tagesgeld zählt im Januar noch nicht.
      expect(konten.summen.first, closeTo(1870, 0.005));
      // Ab Februar mit dem Tagesgeld: 1.870 + 10.000, im Juni ausgeglichen.
      expect(konten.summen.skip(1).take(5), everyElement(closeTo(11870, 0.005)));
      expect((await wert(jahresplanProvider)).monate.first.istSaldo, closeTo(-130, 0.005));
      final ueberleitung = (await wert(ueberleitungProvider))!;
      // Januar −130 − (−130 + 0); Februar ist Bezug, weil das Tagesgeld beginnt.
      expect(ueberleitung.restCentJeMonat, [0, null, 0, 0, 0, 0, ...List.filled(6, null)]);
      expect(ueberleitung.zeigen, isFalse);
    });
  });

  group('überfällige einmalige Posten', () {
    // Giro 2.000 ab dem 01.01.2027, Plan +1.600 im Monat, ohne Buchungen:
    // Januar und Februar stehen als Summe 2.000 fest, ab März wird mit dem
    // Plan fortgeschrieben. Der Tag „offen ab“ steht fest, damit der Zustand
    // der Posten nicht vom Tag abhängt, an dem der Test läuft.
    final stichtag = tag(2027, 3, 10);
    final ohnePosten = [2000.0, 2000.0, for (var m = 1; m <= 10; m++) 2000.0 + m * 1600];

    setUp(() async {
      await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2027-01-01');
      await haushalt();
      g = await giro();
    });

    Future<int> posten({bool beruecksichtigen = true}) =>
        db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: 'Nebenkosten 2026',
              faelligAm: Value(tag(2027, 1, 20)),
              betrag: -300,
              beruecksichtigen: Value(beruecksichtigen),
            ));

    test('ohne Posten die Prognose wie bisher und kein Nachtrag', () async {
      anbieter(stichtag: stichtag);
      expect(await wert(kontostandprognoseProvider), ohnePosten);
      expect(await wert(prognosenachtragProvider), isNull);
    });

    test('ein überfälliger Posten aus einem vergangenen Monat zählt ab dem laufenden',
        () async {
      await posten();
      anbieter(stichtag: stichtag);

      final prognose = (await wert(kontostandprognoseProvider))!;
      expect(prognose.take(2), [2000, 2000]);
      for (var i = 2; i < 12; i++) {
        expect(prognose[i], ohnePosten[i] - 300, reason: 'Monat ${i + 1}');
      }
      expect(await wert(prognosenachtragProvider),
          (monat: tag(2027, 3, 1), anzahl: 1, summe: -300.0));
    });

    test('nicht berücksichtigt: kein Nachtrag, die Prognose bleibt bitgleich', () async {
      await posten(beruecksichtigen: false);
      anbieter(stichtag: stichtag);
      expect(await wert(kontostandprognoseProvider), ohnePosten);
      expect(await wert(prognosenachtragProvider), isNull);
    });

    test('im laufenden Monat abgehakt: kein Nachtrag, der Betrag steckt im Saldo', () async {
      final id = await posten();
      await AbrechnungenRepository(db).alsBezahltAbhaken(id, bezahltAm: stichtag);
      anbieter(stichtag: stichtag);

      expect(await wert(prognosenachtragProvider), isNull);
      final plan = await wert(jahresplanProvider);
      expect(plan.monate[0].abrechnungen, 0);
      expect(plan.monate[2].abrechnungen, -300);
      final prognose = (await wert(kontostandprognoseProvider))!;
      expect(prognose.take(2), [2000, 2000]);
      for (var i = 2; i < 12; i++) {
        expect(prognose[i], ohnePosten[i] - 300, reason: 'Monat ${i + 1}');
      }
    });

    test('im Januar gibt es weder Prognose noch Nachtrag', () async {
      await posten();
      anbieter(stichtag: tag(2027, 1, 25));
      expect(await wert(kontostandprognoseProvider), isNull);
      expect(await wert(prognosenachtragProvider), isNull);
    });

    test('solange die überfälligen Posten laden oder scheitern, auch Prognose und Nachtrag',
        () async {
      await posten();
      for (final zustand in <AsyncValue<DateTime?>>[
        const AsyncLoading(),
        AsyncError(StateError('nicht lesbar'), StackTrace.empty),
      ]) {
        anbieter(stichtag: stichtag, dazu: [einmaligOffenAbProvider.overrideWithValue(zustand)]);
        container!.listen(kontostandprognoseProvider, (_, _) {});
        container!.listen(prognosenachtragProvider, (_, _) {});
        await sobald(jahresplanProvider, (AsyncValue<Object?> p) => p.hasValue);
        await sobald(kontenjahrProvider, (AsyncValue<Object?> k) => k.hasValue);
        await pumpEventQueue();
        for (final w in [
          container!.read(kontostandprognoseProvider),
          container!.read(prognosenachtragProvider),
        ]) {
          expect(w.hasValue, isFalse, reason: '$zustand');
          expect(w.isLoading, zustand.isLoading, reason: '$zustand');
          expect(w.hasError, zustand.hasError, reason: '$zustand');
        }
        container!.dispose();
        container = null;
      }
    });
  });

  group('ohne Konto mit Anfangsstand', () {
    test('keine Prognose, kein Vergleich und keine Überleitung', () async {
      await haushalt();
      g = await giro(stand: null);
      await buchung(g, tag(2027, 1, 1), buchungstypEinnahme, 4000, kategorie: 'Gehalt');
      await buchung(g, tag(2027, 1, 2), buchungstypAusgabe, 1200, kategorie: 'Wohnen');
      anbieter();

      final konten = await wert(kontenjahrProvider);
      expect(konten.vorjahresende.ohneStand.single.name, 'Girokonto');
      expect(konten.summen, List.filled(12, null));
      expect(await wert(kontostandprognoseProvider), isNull);
      expect(await wert(anfangssaldoVergleichProvider), isA<KeinVergleich>());
      expect(await wert(ueberleitungProvider), isNull);
      expect((await wert(kontensummeAmProvider(tag(2026, 12, 31)))).rechnerisch, isNull);
    });

    test('fehlt er nur einem Konto, nennt der Vergleich es, Prognose gibt es keine', () async {
      await haushalt();
      g = await giro();
      t = await konto('Tagesgeld', kontoartTagesgeld, null);
      await ausgabe('Sparrate', 'Sparen & Vorsorge', 300, zielkontoId: t);
      await buchung(g, tag(2027, 1, 1), buchungstypEinnahme, 4000, kategorie: 'Gehalt');
      anbieter();

      final vergleich = await wert(anfangssaldoVergleichProvider);
      expect(vergleich, isA<FehlendeAnfangsstaende>());
      expect((vergleich as FehlendeAnfangsstaende).konten, [(id: t, name: 'Tagesgeld')]);
      expect(await wert(kontostandprognoseProvider), isNull);
      expect(await wert(ueberleitungProvider), isNull);
    });
  });

  group('Laden und Fehler', () {
    /// Alle Anbieter dieser Datei, deren Ladezustand hier zählt.
    List<AsyncValue<Object?>> alle() => [
          container!.read(kontensummeAmProvider(tag(2026, 12, 31))),
          container!.read(kontenjahrProvider),
          container!.read(anfangssaldoVergleichProvider),
          container!.read(kontostandprognoseProvider),
          container!.read(ueberleitungProvider),
        ];

    Future<void> beobachten() async {
      for (final p in <ProviderListenable<Object?>>[
        kontensummeAmProvider(tag(2026, 12, 31)),
        kontenjahrProvider,
        anfangssaldoVergleichProvider,
        kontostandprognoseProvider,
        ueberleitungProvider,
      ]) {
        container!.listen(p, (_, _) {});
      }
      await sobald(einstellungenProvider, (e) => e.hasValue);
      await sobald(buchungenProvider, (b) => b.hasValue);
      await pumpEventQueue();
    }

    test('lädt, solange die Abgleiche noch keinen Wert haben', () async {
      await vierKonten();
      await haushalt();
      final nie = StreamController<List<KontoabgleichZeile>>.broadcast();
      addTearDown(() => unawaited(nie.close()));
      anbieter(dazu: [kontoabgleicheProvider.overrideWith((ref) => nie.stream)]);
      await beobachten();
      await sobald(kontenProvider, (k) => k.hasValue);
      await pumpEventQueue();

      for (final (i, w) in alle().indexed) {
        expect(w.isLoading, isTrue, reason: 'Anbieter $i');
        expect(w.hasValue, isFalse, reason: 'Anbieter $i');
      }

      nie.add(const []);
      // Ohne Buchungen: Januar 12.200, danach 11 × 1.600 nach Plan.
      final prognose = (await wert(kontostandprognoseProvider))!;
      expect(prognose.first, closeTo(12200, 0.005));
      expect(prognose.last, closeTo(29800, 0.005));
      for (final (i, w) in alle().indexed) {
        expect(w.hasValue, isTrue, reason: 'Anbieter $i');
      }
    });

    test('lädt, solange die Konten noch keinen Wert haben', () async {
      final nie = StreamController<List<KontoZeile>>.broadcast();
      addTearDown(() => unawaited(nie.close()));
      anbieter(dazu: [kontenProvider.overrideWith((ref) => nie.stream)]);
      await beobachten();
      await sobald(kontoabgleicheProvider, (a) => a.hasValue);
      await pumpEventQueue();

      for (final (i, w) in alle().indexed) {
        expect(w.isLoading, isTrue, reason: 'Anbieter $i');
        expect(w.hasValue, isFalse, reason: 'Anbieter $i');
      }

      nie.add(const []);
      expect(await wert(kontenjahrProvider), isA<Kontenjahr>());
      for (final (i, w) in alle().indexed) {
        expect(w.hasValue, isTrue, reason: 'Anbieter $i');
      }
    });

    // Buchungen, Zahlungen und Verträge: Solange einer noch keinen Wert hat,
    // laden die Anbieter, die von ihm abhängen; sein Fehler ist ihr Fehler.
    // Summe und Vergleich brauchen die Verträge nicht.
    final weitere = <(String, Override Function(AsyncValue<Never>), bool)>[
      ('Buchungen', (w) => buchungenProvider.overrideWith((ref) => _strom(w)), true),
      ('Zahlungen', (w) => alleZahlungenProvider.overrideWith((ref) => _strom(w)), true),
      ('Verträge', (w) => vertragsuebersichtProvider.overrideWith((ref) => w), false),
    ];
    for (final (name, ersetzt, auchSumme) in weitere) {
      Future<List<AsyncValue<Object?>>> mit(AsyncValue<Never> zustand) async {
        await vierKonten();
        await haushalt();
        anbieter(dazu: [ersetzt(zustand)]);
        for (final p in <ProviderListenable<Object?>>[
          kontensummeAmProvider(tag(2026, 12, 31)),
          kontenjahrProvider,
          anfangssaldoVergleichProvider,
          kontostandprognoseProvider,
          ueberleitungProvider,
        ]) {
          container!.listen(p, (_, _) {});
        }
        await sobald(einstellungenProvider, (e) => e.hasValue);
        await sobald(kontenProvider, (k) => k.hasValue);
        await sobald(kontoabgleicheProvider, (a) => a.hasValue);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await pumpEventQueue();
        return alle();
      }

      test('lädt, solange die $name noch keinen Wert haben', () async {
        final werte = await mit(const AsyncLoading());
        for (final (i, w) in werte.indexed) {
          final wartet = auchSumme || i == 1 || i >= 3;
          expect(w.isLoading, wartet, reason: 'Anbieter $i');
          expect(w.hasValue, !wartet, reason: 'Anbieter $i');
        }
      });

      test('ein Fehler beim Lesen der $name wird weitergereicht', () async {
        final werte = await mit(AsyncError(StateError('nicht lesbar'), StackTrace.empty));
        for (final (i, w) in werte.indexed) {
          final betroffen = auchSumme || i == 1 || i >= 3;
          expect(w.hasError, betroffen, reason: 'Anbieter $i');
          if (betroffen) expect(w.error, isA<StateError>(), reason: 'Anbieter $i');
        }
      });
    }

    test('ein Fehler beim Lesen der Abgleiche wird weitergereicht', () async {
      anbieter(dazu: [
        kontoabgleicheProvider.overrideWith((ref) => Stream.error(StateError('nicht lesbar'))),
      ]);
      await beobachten();
      await sobald(kontoabgleicheProvider, (a) => a.hasError);
      await pumpEventQueue();

      for (final (i, w) in alle().indexed) {
        expect(w.hasError, isTrue, reason: 'Anbieter $i');
        expect(w.error, isA<StateError>(), reason: 'Anbieter $i');
      }
    });
  });

  test('Summen am 31.12. des Vorjahres und an den zwölf Monatsenden des Planjahres', () async {
    await vierKonten();
    await db.setzeEinstellung(Einstellung.planjahr, '2028');
    anbieter();
    final konten = await wert(kontenjahrProvider);
    expect(konten.jahr, 2028);
    expect(konten.vorjahresende.tag, tag(2027, 12, 31));
    expect([for (final k in konten.monatsenden) k.tag], [
      for (var m = 1; m <= 12; m++) DateTime.utc(2028, m + 1, 0),
    ]);
    expect(konten.monatsenden[1].tag, tag(2028, 2, 29));
    expect([for (final k in konten.konten) k.name],
        unorderedEquals(['Girokonto', 'Haushaltskonto', 'Visa', 'Tagesgeld']));
  });
}

/// Ein Strom im [zustand]: beim Laden einer, der nie etwas liefert, sonst einer
/// mit diesem Fehler.
Stream<T> _strom<T>(AsyncValue<Never> zustand) => zustand.hasError
    ? Stream.error(zustand.error!, zustand.stackTrace)
    : Stream.fromFuture(Completer<T>().future);
