import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late ZaehlerRepository repo;

  Future<int> zaehler(String name) async {
    await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: name,
      medium: 'Strom',
      objektId: Value(await ersteWohnung(db)),
    ));
    return (await repo.beobachteZaehler().first).firstWhere((z) => z.name == name).id;
  }

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
  });
  tearDown(() => db.close());

  test('Zähler: anlegen mit Vorgaben, ändern, Namen sind eindeutig', () async {
    final strom = await zaehler('Strom Haushalt');
    final wasser = await zaehler('Kaltwasser');
    final neu = (await repo.beobachteZaehler().first).first;
    expect(
      (neu.istVorrat, neu.preisInCent, neu.abrechnungseinheit, neu.abrechnungsbeginn,
          neu.standBeiBeginn, neu.meldebestand),
      (false, false, '', null, null, null),
    );

    expect(
      () => repo.speichereZaehler(ZaehlerCompanion.insert(name: 'Kaltwasser', medium: 'Wasser')),
      throwsA(isA<ZaehlernameVergeben>()),
    );
    expect(
      () => repo.speichereZaehler(const ZaehlerCompanion(name: Value('Kaltwasser')), id: strom),
      throwsA(isA<ZaehlernameVergeben>()),
    );
    // Den eigenen Namen zu behalten ist kein Konflikt.
    final id = await repo.speichereZaehler(
      const ZaehlerCompanion(name: Value('Kaltwasser'), einheit: Value('m³')),
      id: wasser,
    );
    expect(id, wasser);
    final liste = await repo.beobachteZaehler().first;
    expect(liste.map((z) => (z.name, z.einheit)), [('Strom Haushalt', ''), ('Kaltwasser', 'm³')]);
  });

  test('Ablesungen: neueste zuerst, je Zähler und Tag nur eine', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final erster = DateTime.utc(2026, 11, 1);
    await repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46312);
    await repo.speichereStand(zaehlerId: strom, datum: DateTime.utc(2026, 12, 1), stand: 46585);
    // Derselbe Tag bei einem anderen Zähler ist erlaubt.
    await repo.speichereStand(zaehlerId: gas, datum: erster, stand: 16210, notiz: 'geschätzt');

    expect(
      () => repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46400),
      throwsA(isA<AblesungVorhanden>()),
    );
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.zaehlerId, s.stand)),
        [(strom, 46585.0), (strom, 46312.0), (gas, 16210.0)]);

    // Ändern: Stand korrigieren, Datum bleibt.
    final alt = staende.firstWhere((s) => s.zaehlerId == strom && s.datum == erster);
    await repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46320, id: alt.id);
    await repo.loescheStand(staende.first.id);
    staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.stand, s.notiz)), [(46320.0, ''), (16210.0, 'geschätzt')]);
  });

  test('ein Zählerwechsel hält den Anfangsstand des neuen Zählers fest', () async {
    final strom = await zaehler('Strom');
    final tag = DateTime.utc(2026, 12, 1);
    await repo.speichereStand(zaehlerId: strom, datum: tag, stand: 46585, neuerStand: 12);
    var stand = (await repo.beobachteStaende().first).single;
    expect((stand.stand, stand.neuerStand), (46585.0, 12.0));

    // Ohne die Angabe ist es wieder eine gewöhnliche Ablesung.
    await repo.speichereStand(zaehlerId: strom, datum: tag, stand: 46585, id: stand.id);
    stand = (await repo.beobachteStaende().first).single;
    expect(stand.neuerStand, null);
  });

  Preisstand preisstand(DateTime ab, double arbeitspreis, {double abschlag = 95}) => Preisstand(
        gueltigAb: ab,
        anbieter: 'Stadtwerke',
        tarif: 'Basis',
        abschlagMonat: abschlag,
        preisgarantieBis: DateTime.utc(2027, 12, 31),
        bestandteile: [
          Preisbestandteil(
            bezeichnung: 'Arbeitspreis',
            art: Preisart.jeEinheit,
            betrag: arbeitspreis,
          ),
          const Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeJahr, betrag: 150),
        ],
      );

  test('Preisstände: mit Bestandteilen, je Zähler und Tag nur einer, frühere bleiben', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final januar = DateTime.utc(2026, 1, 1);
    final juli = DateTime.utc(2026, 7, 1);
    await repo.speicherePreisstand(zaehlerId: strom, stand: preisstand(januar, 0.32));
    await repo.speicherePreisstand(zaehlerId: strom, stand: preisstand(juli, 0.36, abschlag: 105));
    // Derselbe Tag bei einem anderen Zähler ist erlaubt.
    await repo.speicherePreisstand(zaehlerId: gas, stand: preisstand(januar, 0.12));
    expect(
      () => repo.speicherePreisstand(zaehlerId: strom, stand: preisstand(juli, 0.4)),
      throwsA(isA<PreisstandVorhanden>()),
    );

    var staende = await repo.beobachtePreisstaende().first;
    expect(staende.map((p) => (p.zaehlerId, p.gueltigAb, p.abschlagMonat)), [
      (strom, juli, 105.0),
      (strom, januar, 95.0),
      (gas, januar, 95.0),
    ]);
    expect((staende.first.anbieter, staende.first.tarif, staende.first.preisgarantieBis),
        ('Stadtwerke', 'Basis', DateTime.utc(2027, 12, 31)));
    var teile = await repo.beobachtePreisbestandteile().first;
    expect(
      teile
          .where((t) => t.preisstandId == staende.first.id)
          .map((t) => (t.bezeichnung, t.art, t.betrag)),
      [('Arbeitspreis', 'einheit', 0.36), ('Grundpreis', 'jahr', 150.0)],
    );

    // Ändern ersetzt die Bestandteile; der eigene Tag ist kein Konflikt.
    await repo.speicherePreisstand(
      zaehlerId: strom,
      stand: Preisstand(
        gueltigAb: juli,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.38),
        ],
      ),
      id: staende.first.id,
    );
    teile = await repo.beobachtePreisbestandteile().first;
    expect(teile.where((t) => t.preisstandId == staende.first.id).map((t) => t.betrag), [0.38]);
    expect(teile, hasLength(5));

    await repo.loeschePreisstand(staende.first.id);
    staende = await repo.beobachtePreisstaende().first;
    expect(staende.map((p) => p.gueltigAb), [januar, januar]);
    expect(await repo.beobachtePreisbestandteile().first, hasLength(4));
  });

  test('Gutschriften: neueste zuerst, ändern und löschen', () async {
    final strom = await zaehler('Strom');
    await repo.speichereGutschrift(
      zaehlerId: strom,
      datum: DateTime.utc(2026, 2, 1),
      bezeichnung: 'Neukundenbonus',
      betrag: 100,
    );
    await repo.speichereGutschrift(
      zaehlerId: strom,
      datum: DateTime.utc(2026, 9, 1),
      bezeichnung: 'Treuebonus',
      betrag: 25,
    );
    var liste = await repo.beobachteGutschriften().first;
    expect(liste.map((g) => g.bezeichnung), ['Treuebonus', 'Neukundenbonus']);

    await repo.speichereGutschrift(
      zaehlerId: strom,
      datum: DateTime.utc(2026, 9, 1),
      bezeichnung: 'Treuebonus',
      betrag: 30,
      id: liste.first.id,
    );
    await repo.loescheGutschrift(liste.last.id);
    liste = await repo.beobachteGutschriften().first;
    expect(liste.map((g) => (g.bezeichnung, g.betrag)), [('Treuebonus', 30.0)]);
  });

  test('Lieferungen: der Bestand danach wird zur Ablesung des Tages', () async {
    final oel = await repo.speichereZaehler(
      ZaehlerCompanion.insert(
        name: 'Heizöl',
        medium: 'Heizöl',
        istVorrat: const Value(true),
        objektId: Value(await ersteWohnung(db)),
      ),
    );
    final maerz = DateTime.utc(2026, 3, 1);
    await repo.speichereLieferung(
      zaehlerId: oel,
      datum: maerz,
      menge: 2000,
      betrag: 1800,
      notiz: 'Sammelbestellung',
      bestandDanach: 2800,
    );
    await repo.speichereLieferung(
      zaehlerId: oel,
      datum: DateTime.utc(2026, 9, 1),
      menge: 1000,
      betrag: 1200,
    );
    var lieferungen = await repo.beobachteLieferungen().first;
    expect(lieferungen.map((l) => (l.menge, l.betrag, l.notiz)),
        [(1000.0, 1200.0, ''), (2000.0, 1800.0, 'Sammelbestellung')]);
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.datum, s.stand, s.notiz)),
        [(maerz, 2800.0, ZaehlerRepository.notizLieferung)]);

    // Korrigiert: Die Ablesung des Tages folgt, es entsteht keine zweite.
    await repo.speichereLieferung(
      zaehlerId: oel,
      datum: maerz,
      menge: 2100,
      betrag: 1890,
      bestandDanach: 2900,
      id: lieferungen.last.id,
    );
    staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => s.stand), [2900.0]);

    await repo.loescheLieferung(lieferungen.first.id);
    lieferungen = await repo.beobachteLieferungen().first;
    expect(lieferungen.map((l) => l.menge), [2100.0]);
  });

  test('eine Abrechnung stellt den Zähler auf das nächste Abrechnungsjahr um', () async {
    final strom = await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Strom',
      medium: 'Strom',
      abrechnungsbeginn: Value(DateTime.utc(2025, 1, 1)),
      standBeiBeginn: const Value(1000),
      objektId: Value(await ersteWohnung(db)),
    ));
    Future<ZaehlerZeile> zeile() async => (await repo.beobachteZaehler().first).single;

    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: DateTime.utc(2025, 1, 1),
      bis: DateTime.utc(2025, 12, 31),
      anfangsstand: 1000,
      endstand: 4650,
      kosten: 1410,
      abschlaege: 1320,
    );
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2026, 1, 1));
    expect((await zeile()).standBeiBeginn, 4650);
    // Der Endstand ist zugleich eine Ablesung.
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.datum, s.stand, s.notiz)),
        [(DateTime.utc(2025, 12, 31), 4650.0, ZaehlerRepository.notizAbrechnung)]);

    // Eine ältere Abrechnung nachzutragen lässt das laufende Jahr in Ruhe.
    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: DateTime.utc(2024, 1, 1),
      bis: DateTime.utc(2024, 12, 31),
      anfangsstand: 0,
      endstand: 1000,
    );
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2026, 1, 1));
    var abrechnungen = await repo.beobachteAbrechnungen().first;
    expect(abrechnungen.map((a) => (a.bis.year, a.kosten, a.abschlaege)),
        [(2025, 1410.0, 1320.0), (2024, null, null)]);

    // Den Endstand zu korrigieren zieht Beginn und Ablesung nach.
    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: DateTime.utc(2025, 1, 1),
      bis: DateTime.utc(2025, 12, 31),
      anfangsstand: 1000,
      endstand: 4700,
      id: abrechnungen.first.id,
    );
    expect((await zeile()).standBeiBeginn, 4700);
    staende = await repo.beobachteStaende().first;
    expect(staende.firstWhere((s) => s.datum.year == 2025).stand, 4700);

    // Die ältere zu löschen ändert am laufenden Jahr nichts.
    await repo.loescheAbrechnung(abrechnungen.last.id);
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2026, 1, 1));
    // Die jüngste zu löschen: Das Abrechnungsjahr beginnt wieder mit ihrem Zeitraum.
    await repo.loescheAbrechnung(abrechnungen.first.id);
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2025, 1, 1));
    expect((await zeile()).standBeiBeginn, 1000);
    expect(await repo.beobachteAbrechnungen().first, isEmpty);
  });

  group('Abrechnung ändern und löschen:', () {
    DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
    final anfang = tag(2026, 1, 1);
    final sommer = tag(2026, 7, 1);
    final november = tag(2026, 11, 30);
    final silvester = tag(2026, 12, 31);
    const notiz = ZaehlerRepository.notizAbrechnung;
    late int strom;

    Future<int> lege(String name, {bool vorrat = false}) async =>
        repo.speichereZaehler(ZaehlerCompanion.insert(
          name: name,
          medium: 'Strom',
          istVorrat: Value(vorrat),
          abrechnungsbeginn: Value(anfang),
          standBeiBeginn: const Value(1000),
          objektId: Value(await ersteWohnung(db)),
        ));

    setUp(() async {
      strom = await lege('Strom');
      await repo.speichereStand(zaehlerId: strom, datum: sommer, stand: 2000);
    });

    /// Hält eine Abrechnung fest oder ändert die mit [id]; liefert ihre id.
    Future<int> halteFest(
      DateTime bis,
      double endstand, {
      int? id,
      DateTime? von,
      double anfangsstand = 1000,
      int? zaehler,
    }) async {
      await repo.speichereAbrechnung(
        zaehlerId: zaehler ?? strom,
        von: von ?? anfang,
        bis: bis,
        anfangsstand: anfangsstand,
        endstand: endstand,
        id: id,
      );
      return id ??
          (await db.select(db.zaehlerabrechnungen).get())
              .map((a) => a.id)
              .reduce((a, b) => a > b ? a : b);
    }

    /// Beginn und Stand, die Ablesungen und die Abrechnungen des Zählers.
    Future<
        ({
          (DateTime?, double?) beginn,
          List<(DateTime, double, double?, String)> staende,
          List<(DateTime, DateTime, double, double)> abrechnungen,
        })> alles([int? id]) async {
      final z = await (db.select(db.zaehler)..where((z) => z.id.equals(id ?? strom))).getSingle();
      final staende = await (db.select(db.zaehlerstaende)
            ..where((s) => s.zaehlerId.equals(z.id))
            ..orderBy([(s) => OrderingTerm(expression: s.datum)]))
          .get();
      final abrechnungen = await (db.select(db.zaehlerabrechnungen)
            ..where((a) => a.zaehlerId.equals(z.id))
            ..orderBy([(a) => OrderingTerm(expression: a.id)]))
          .get();
      return (
        beginn: (z.abrechnungsbeginn, z.standBeiBeginn),
        staende: [for (final s in staende) (s.datum, s.stand, s.neuerStand, s.notiz)],
        abrechnungen: [for (final a in abrechnungen) (a.von, a.bis, a.anfangsstand, a.endstand)],
      );
    }

    Future<void> pruefe({
      required (DateTime?, double?) beginn,
      required List<(DateTime, double, double?, String)> staende,
      required List<(DateTime, DateTime, double, double)> abrechnungen,
      int? zaehler,
    }) async {
      final ist = await alles(zaehler);
      expect(ist.beginn, beginn);
      expect(ist.staende, staende);
      expect(ist.abrechnungen, abrechnungen);
    }

    final imSommer = (sommer, 2000.0, null, '');

    test('ein berichtigtes Ende nimmt die eigene Ablesung mit', () async {
      final a = await halteFest(tag(2027, 12, 31), 3200);
      await pruefe(
        beginn: (tag(2028, 1, 1), 3200),
        staende: [imSommer, (tag(2027, 12, 31), 3200, null, notiz)],
        abrechnungen: [(anfang, tag(2027, 12, 31), 1000, 3200)],
      );
      await halteFest(silvester, 3200, id: a);
      await pruefe(
        beginn: (tag(2027, 1, 1), 3200),
        staende: [imSommer, (silvester, 3200, null, notiz)],
        abrechnungen: [(anfang, silvester, 1000, 3200)],
      );
      // Danach lässt sich der Zähler abschließen.
      await repo.schliesseZaehlerAb(id: strom, am: tag(2027, 2, 20), name: 'Strom');
    });

    test('Ende vor und wieder zurück: am Schluss genau eine Ablesung der Abrechnung', () async {
      final a = await halteFest(silvester, 3200);
      await halteFest(november, 3000, id: a);
      await pruefe(
        beginn: (tag(2026, 12, 1), 3000),
        staende: [imSommer, (november, 3000, null, notiz)],
        abrechnungen: [(anfang, november, 1000, 3000)],
      );
      await halteFest(silvester, 3300, id: a);
      await pruefe(
        beginn: (tag(2027, 1, 1), 3300),
        staende: [imSommer, (silvester, 3300, null, notiz)],
        abrechnungen: [(anfang, silvester, 1000, 3300)],
      );
    });

    test('ohne neues Ende folgt nur der Stand', () async {
      final a = await halteFest(silvester, 3200);
      await halteFest(silvester, 3250, id: a);
      await pruefe(
        beginn: (tag(2027, 1, 1), 3250),
        staende: [imSommer, (silvester, 3250, null, notiz)],
        abrechnungen: [(anfang, silvester, 1000, 3250)],
      );
    });

    for (final (name, stand, text) in [
      ('ein anderer Stand', 3210.0, notiz),
      ('eine andere Notiz', 3200.0, 'selbst abgelesen'),
    ]) {
      test('die von Hand geänderte Ablesung am alten Ende bleibt: $name', () async {
        final a = await halteFest(silvester, 3200);
        await (db.update(db.zaehlerstaende)..where((s) => s.datum.equalsValue(silvester)))
            .write(ZaehlerstaendeCompanion(stand: Value(stand), notiz: Value(text)));
        await halteFest(november, 3000, id: a);
        await pruefe(
          beginn: (tag(2026, 12, 1), 3000),
          staende: [imSommer, (november, 3000, null, notiz), (silvester, stand, null, text)],
          abrechnungen: [(anfang, november, 1000, 3000)],
        );
      });
    }

    test('ein Tausch am alten Ende bleibt', () async {
      final a = await halteFest(silvester, 3200);
      final ablesung = (await repo.beobachteStaende().first).first;
      await repo.speichereStand(
        zaehlerId: strom,
        datum: silvester,
        stand: 3200,
        neuerStand: 5,
        notiz: notiz,
        id: ablesung.id,
      );
      expect((await alles()).beginn, (tag(2027, 1, 1), 5.0));
      await halteFest(november, 3000, id: a);
      await pruefe(
        beginn: (tag(2026, 12, 1), 3000),
        staende: [imSommer, (november, 3000, null, notiz), (silvester, 3200, 5, notiz)],
        abrechnungen: [(anfang, november, 1000, 3000)],
      );
    });

    test('endet dort noch eine andere Abrechnung, bleibt die Ablesung', () async {
      final a = await halteFest(silvester, 3200);
      await halteFest(silvester, 3200);
      await halteFest(november, 3000, id: a);
      await pruefe(
        beginn: (tag(2027, 1, 1), 3200),
        staende: [imSommer, (november, 3000, null, notiz), (silvester, 3200, null, notiz)],
        abrechnungen: [(anfang, november, 1000, 3000), (anfang, silvester, 1000, 3200)],
      );
    });

    test('eine fremde Ablesung am neuen Ende bleibt, die am alten geht trotzdem', () async {
      await repo.speichereStand(zaehlerId: strom, datum: november, stand: 2990, notiz: 'selbst');
      final a = await halteFest(silvester, 3200);
      await halteFest(november, 3000, id: a);
      await pruefe(
        beginn: (tag(2026, 12, 1), 3000),
        staende: [imSommer, (november, 2990, null, 'selbst')],
        abrechnungen: [(anfang, november, 1000, 3000)],
      );
    });

    test('auch die Ablesung einer anderen Abrechnung am neuen Ende bleibt', () async {
      final a = await halteFest(silvester, 3200);
      await halteFest(november, 2990);
      await halteFest(november, 3000, id: a);
      expect((await alles()).staende, [imSommer, (november, 2990.0, null, notiz)]);
    });

    test('ein abgeschlossener Zähler behält den Stand vom letzten Tag', () async {
      await repo.schliesseZaehlerAb(
        id: strom,
        am: silvester,
        name: 'Strom',
        stand: 3200,
        schlussabrechnung: (quote: null),
      );
      final a = (await repo.beobachteAbrechnungen().first).single.id;
      await halteFest(tag(2026, 12, 15), 3100, id: a);
      await pruefe(
        beginn: (tag(2026, 12, 16), 3100),
        staende: [
          imSommer,
          (tag(2026, 12, 15), 3100, null, notiz),
          (silvester, 3200, null, notiz),
        ],
        abrechnungen: [(anfang, tag(2026, 12, 15), 1000, 3100)],
      );
      // Wieder geöffnet fehlen die 100 vom 15. bis 31.12. nicht.
      final vorher = await alles();
      await repo.oeffneZaehlerWieder(strom);
      expect((await alles()).beginn, vorher.beginn);
      expect((await alles()).staende, vorher.staende);
    });

    test('abgeschlossen, Ende vor und zurück: Der Stand vom letzten Tag bleibt', () async {
      await repo.schliesseZaehlerAb(
        id: strom,
        am: silvester,
        name: 'Strom',
        stand: 3200,
        schlussabrechnung: (quote: null),
      );
      final a = (await repo.beobachteAbrechnungen().first).single.id;
      await halteFest(tag(2026, 12, 15), 3100, id: a);
      await halteFest(silvester, 3250, id: a);
      await pruefe(
        beginn: (tag(2027, 1, 1), 3250),
        staende: [
          imSommer,
          (tag(2026, 12, 15), 3100, null, notiz),
          (silvester, 3200, null, notiz),
        ],
        abrechnungen: [(anfang, silvester, 1000, 3250)],
      );
    });

    test('für einen Vorrat ändert sich nichts', () async {
      final oel = await lege('Heizöl', vorrat: true);
      final a = await halteFest(silvester, 3200, zaehler: oel);
      final b = await halteFest(november, 3000, zaehler: oel, id: a);
      await pruefe(
        zaehler: oel,
        beginn: (tag(2026, 12, 1), 3000),
        staende: [(november, 3000, null, notiz), (silvester, 3200, null, notiz)],
        abrechnungen: [(anfang, november, 1000, 3000)],
      );
      await halteFest(november, 3010, zaehler: oel);
      await repo.loescheAbrechnung(b);
      expect((await alles(oel)).beginn, (anfang, 1000.0));
    });

    test('von zweien mit gleichem Ende gelöscht: Das Jahr bleibt abgerechnet', () async {
      final erste = await halteFest(silvester, 3200);
      await halteFest(silvester, 3210);
      expect((await alles()).beginn, (tag(2027, 1, 1), 3200.0));
      await repo.loescheAbrechnung(erste);
      // Der Stand kommt jetzt aus der verbliebenen.
      await pruefe(
        beginn: (tag(2027, 1, 1), 3210),
        staende: [imSommer, (silvester, 3200, null, notiz)],
        abrechnungen: [(anfang, silvester, 1000, 3210)],
      );
    });

    test('mit einem Tausch am letzten Tag bleibt der Stand des neuen Zählers', () async {
      await repo.speichereStand(
          zaehlerId: strom, datum: silvester, stand: 3200, neuerStand: 5);
      final erste = await halteFest(silvester, 3200);
      await halteFest(silvester, 3200);
      await repo.loescheAbrechnung(erste);
      await pruefe(
        beginn: (tag(2027, 1, 1), 5),
        staende: [imSommer, (silvester, 3200, 5, '')],
        abrechnungen: [(anfang, silvester, 1000, 3200)],
      );
    });

    test('endet die verbliebene früher, beginnt das Jahr am Tag nach ihr', () async {
      await halteFest(november, 3000);
      final zweite = await halteFest(silvester, 3200);
      await repo.loescheAbrechnung(zweite);
      await pruefe(
        beginn: (tag(2026, 12, 1), 3000),
        staende: [imSommer, (november, 3000, null, notiz), (silvester, 3200, null, notiz)],
        abrechnungen: [(anfang, november, 1000, 3000)],
      );
    });

    test('eine verbliebene aus dem Jahr davor bestimmt nichts', () async {
      await halteFest(tag(2025, 12, 31), 1000, von: tag(2025, 1, 1), anfangsstand: 0);
      final a = await halteFest(silvester, 3200);
      await repo.loescheAbrechnung(a);
      expect((await alles()).beginn, (anfang, 1000.0));
    });

    test('hat die gelöschte das Jahr nicht bestimmt, bleibt der Beginn', () async {
      final fruehere = await halteFest(november, 3000);
      await halteFest(silvester, 3200);
      await repo.loescheAbrechnung(fruehere);
      expect((await alles()).beginn, (tag(2027, 1, 1), 3200.0));
    });

    group('ein berichtigtes Ende, und eine andere endet später:', () {
      final ende2024 = tag(2024, 12, 31);
      final ende2025 = tag(2025, 12, 31);
      final neujahr = tag(2027, 1, 1);
      final abrechnung2025 = (tag(2025, 1, 1), ende2025, 800.0, 1000.0);
      final am2025 = (ende2025, 1000.0, null, notiz);

      Future<int> halte2025({double endstand = 1000, int? zaehler}) => halteFest(ende2025, endstand,
          von: tag(2025, 1, 1), anfangsstand: 800, zaehler: zaehler);

      Future<int> halte2024(DateTime bis, {double endstand = 800, int? id, int? zaehler}) =>
          halteFest(bis, endstand,
              von: tag(2024, 1, 1), anfangsstand: 500, id: id, zaehler: zaehler);

      /// Alle Spalten der Ablesungen von [zaehler], nach dem Tag geordnet.
      Future<List<Map<String, Object?>>> zeilen(int zaehler) async => [
            for (final z in await db
                .customSelect('SELECT * FROM zaehlerstaende WHERE zaehler_id = $zaehler '
                    'ORDER BY datum')
                .get())
              z.data,
          ];

      test('das vertippte Jahr: Der Beginn kommt wieder aus der spätesten', () async {
        // Ein anderer Zähler mit einer noch späteren Abrechnung zählt nicht mit.
        final gas = await lege('Gas');
        await halteFest(tag(2028, 12, 31), 9000, zaehler: gas);
        final gasVorher = await alles(gas);

        await halte2025();
        expect((await alles()).beginn, (anfang, 1000.0));
        final a = await halte2024(silvester);
        await pruefe(
          beginn: (neujahr, 800),
          staende: [am2025, imSommer, (silvester, 800, null, notiz)],
          abrechnungen: [abrechnung2025, (tag(2024, 1, 1), silvester, 500, 800)],
        );
        await halte2024(ende2024, id: a);
        await pruefe(
          beginn: (anfang, 1000),
          staende: [(ende2024, 800, null, notiz), am2025, imSommer],
          abrechnungen: [abrechnung2025, (tag(2024, 1, 1), ende2024, 500, 800)],
        );
        // Wer die berichtigte danach löscht, ändert am Beginn nichts mehr.
        await repo.loescheAbrechnung(a);
        await pruefe(
          beginn: (anfang, 1000),
          staende: [(ende2024, 800, null, notiz), am2025, imSommer],
          abrechnungen: [abrechnung2025],
        );
        final gasNachher = await alles(gas);
        expect(gasNachher.beginn, gasVorher.beginn);
        expect(gasNachher.staende, gasVorher.staende);
        expect(gasNachher.abrechnungen, gasVorher.abrechnungen);
      });

      test('mit einem Tausch an ihrem letzten Tag: der Stand des neuen Zählers', () async {
        await repo.speichereStand(
            zaehlerId: strom, datum: ende2025, stand: 1000, neuerStand: 5);
        await halte2025();
        final a = await halte2024(silvester);
        expect((await alles()).beginn, (neujahr, 800.0));
        await halte2024(ende2024, id: a);
        await pruefe(
          beginn: (anfang, 5),
          staende: [(ende2024, 800, null, notiz), (ende2025, 1000, 5, ''), imSommer],
          abrechnungen: [abrechnung2025, (tag(2024, 1, 1), ende2024, 500, 800)],
        );
      });

      test('von zweien mit gleichem spätestem Ende zählt die zuletzt festgehaltene', () async {
        await halte2025();
        await halte2025(endstand: 1010);
        final a = await halte2024(silvester);
        await halte2024(ende2024, id: a);
        await pruefe(
          beginn: (anfang, 1010),
          staende: [(ende2024, 800, null, notiz), am2025, imSommer],
          abrechnungen: [
            abrechnung2025,
            (tag(2025, 1, 1), ende2025, 800, 1010),
            (tag(2024, 1, 1), ende2024, 500, 800),
          ],
        );
      });

      test('endete die andere am selben Tag, bleibt der Tag, und ihr Stand gilt', () async {
        final a = await halteFest(silvester, 3200);
        await halteFest(silvester, 3210);
        expect((await alles()).beginn, (neujahr, 3200.0));
        await halteFest(november, 3000, id: a);
        await pruefe(
          beginn: (neujahr, 3210),
          staende: [imSommer, (november, 3000, null, notiz), (silvester, 3200, null, notiz)],
          abrechnungen: [(anfang, november, 1000, 3000), (anfang, silvester, 1000, 3210)],
        );
      });

      test('auch bei einem abgeschlossenen Zähler; „Wieder öffnen“ ändert nichts mehr', () async {
        await halte2025();
        await repo.schliesseZaehlerAb(id: strom, am: silvester, name: 'Strom', stand: 3200);
        const letzter = ZaehlerRepository.notizLetzterStand;
        final a = await halte2024(tag(2026, 6, 30));
        await pruefe(
          beginn: (sommer, 800),
          staende: [
            am2025,
            (tag(2026, 6, 30), 800, null, notiz),
            imSommer,
            (silvester, 3200, null, letzter),
          ],
          abrechnungen: [abrechnung2025, (tag(2024, 1, 1), tag(2026, 6, 30), 500, 800)],
        );
        await halte2024(ende2024, id: a);
        Future<void> steht() => pruefe(
              beginn: (anfang, 1000),
              staende: [
                (ende2024, 800, null, notiz),
                am2025,
                (tag(2026, 6, 30), 800, null, notiz),
                imSommer,
                (silvester, 3200, null, letzter),
              ],
              abrechnungen: [abrechnung2025, (tag(2024, 1, 1), ende2024, 500, 800)],
            );
        await steht();
        await repo.oeffneZaehlerWieder(strom);
        await steht();
      });

      test('stammt der Beginn nicht aus ihr, bleibt er', () async {
        await halte2025();
        final a = await halte2024(silvester);
        // Einen Tag daneben, von Hand gesetzt.
        await (db.update(db.zaehler)..where((z) => z.id.equals(strom))).write(ZaehlerCompanion(
          abrechnungsbeginn: Value(tag(2027, 1, 2)),
          standBeiBeginn: const Value(810),
        ));
        await halte2024(ende2024, id: a);
        await pruefe(
          beginn: (tag(2027, 1, 2), 810),
          staende: [(ende2024, 800, null, notiz), am2025, imSommer],
          abrechnungen: [abrechnung2025, (tag(2024, 1, 1), ende2024, 500, 800)],
        );
      });

      test('bleibt das Ende gleich, bleibt der Beginn; nur die Ablesung folgt', () async {
        final a = await halte2024(ende2024);
        await halte2025();
        // Von Hand auf den Tag nach der früheren gestellt.
        await (db.update(db.zaehler)..where((z) => z.id.equals(strom))).write(ZaehlerCompanion(
          abrechnungsbeginn: Value(tag(2025, 1, 1)),
          standBeiBeginn: const Value(800),
        ));
        await halte2024(ende2024, endstand: 805, id: a);
        await pruefe(
          beginn: (tag(2025, 1, 1), 800),
          staende: [(ende2024, 805, null, notiz), am2025, imSommer],
          abrechnungen: [(tag(2024, 1, 1), ende2024, 500, 805), abrechnung2025],
        );
      });

      test('hinter alle anderen verlegt, bestimmt sie selbst den Beginn', () async {
        final a = await halteFest(november, 3000);
        await halteFest(silvester, 3200);
        final januar = tag(2027, 1, 31);
        await halteFest(januar, 3300, id: a);
        await pruefe(
          beginn: (tag(2027, 2, 1), 3300),
          staende: [imSommer, (silvester, 3200, null, notiz), (januar, 3300, null, notiz)],
          abrechnungen: [(anfang, januar, 1000, 3300), (anfang, silvester, 1000, 3200)],
        );
      });

      test('ein Vorrat bleibt, wie er ist', () async {
        final oel = await lege('Heizöl', vorrat: true);
        await halte2025(zaehler: oel);
        final a = await halte2024(silvester, zaehler: oel);
        await halte2024(ende2024, id: a, zaehler: oel);
        await pruefe(
          zaehler: oel,
          beginn: (neujahr, 800),
          staende: [(ende2024, 800, null, notiz), am2025, (silvester, 800, null, notiz)],
          abrechnungen: [abrechnung2025, (tag(2024, 1, 1), ende2024, 500, 800)],
        );
      });

      test('Ende zurück und wieder vor: wie nach einmaligem Festhalten', () async {
        await halte2025();
        final a = await halteFest(silvester, 3200);
        final einmal = await alles();
        await halteFest(tag(2025, 11, 30), 900, id: a);
        expect((await alles()).beginn, (anfang, 1000.0));
        await halteFest(silvester, 3200, id: a);
        await pruefe(
          beginn: einmal.beginn,
          staende: einmal.staende,
          abrechnungen: einmal.abrechnungen,
        );
        expect(einmal.beginn, (neujahr, 3200.0));
        expect(einmal.staende, [am2025, imSommer, (silvester, 3200.0, null, notiz)]);
      });

      test('zurück und wieder vor nach dem Abschließen: „Wieder öffnen“ holt den Beginn nach',
          () async {
        await halte2025();
        final a = await halteFest(silvester, 3200);
        await repo.schliesseZaehlerAb(id: strom, am: silvester, name: 'Strom');
        final einmal = await alles();
        expect(einmal.beginn, (neujahr, 3200.0));
        await halteFest(tag(2025, 11, 30), 900, id: a);
        expect((await alles()).beginn, (anfang, 1000.0));
        // Bis zum letzten Tag beginnt an einem abgeschlossenen kein neues Jahr,
        // und seine Ablesungen fallen nicht weg.
        await halteFest(silvester, 3200, id: a);
        final staende = [(tag(2025, 11, 30), 900.0, null, notiz), ...einmal.staende];
        await pruefe(
          beginn: (anfang, 1000),
          staende: staende,
          abrechnungen: einmal.abrechnungen,
        );
        await repo.oeffneZaehlerWieder(strom);
        await pruefe(
          beginn: (neujahr, 3200),
          staende: staende,
          abrechnungen: einmal.abrechnungen,
        );
      });

      test('die mitziehende Ablesung behält Zeile und Angaben', () async {
        final a = await halteFest(silvester, 3200);
        await db.customStatement("UPDATE zaehlerstaende SET ablesart = 'versorger', stand2 = 11, "
            "neuer_stand2 = 12, stand3 = 13, neuer_stand3 = 14 WHERE datum = '2026-12-31'");
        final [vorSommer, eigene] = await zeilen(strom);
        expect(eigene['ablesart'], 'versorger');

        await halteFest(november, 3000, id: a);
        expect(await zeilen(strom), [
          vorSommer,
          {...eigene, 'datum': '2026-11-30', 'stand': 3000.0},
        ]);
        // Mit neuem Ende und gleichem Stand, und wieder zurück.
        await halteFest(tag(2026, 12, 30), 3000, id: a);
        await halteFest(silvester, 3200, id: a);
        expect(await zeilen(strom), [vorSommer, eigene]);
      });

      test('steht am neuen Ende eine fremde, bleibt deren Zeile, und die eigene geht', () async {
        await repo.speichereStand(
          zaehlerId: strom,
          datum: november,
          stand: 2990,
          notiz: 'selbst',
          ablesart: const Value('selbst'),
        );
        final a = await halteFest(silvester, 3200);
        await db.customStatement(
            "UPDATE zaehlerstaende SET ablesart = 'versorger' WHERE datum = '2026-12-31'");
        final [vorSommer, fremde, _] = await zeilen(strom);
        await halteFest(november, 3000, id: a);
        expect(await zeilen(strom), [vorSommer, fremde]);
      });
    });
  });

  test('mit dem Zähler geht alles, was zu ihm gehört', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final tag = DateTime.utc(2026, 12, 1);
    for (final id in [strom, gas]) {
      await repo.speichereStand(zaehlerId: id, datum: tag, stand: 1);
      await repo.speicherePreisstand(zaehlerId: id, stand: preisstand(tag, 0.3));
      await repo.speichereGutschrift(zaehlerId: id, datum: tag, bezeichnung: 'Bonus', betrag: 1);
      await repo.speichereLieferung(zaehlerId: id, datum: tag, menge: 1, betrag: 1);
      await repo.speichereAbrechnung(
        zaehlerId: id,
        von: DateTime.utc(2026, 1, 1),
        bis: DateTime.utc(2026, 11, 30),
        anfangsstand: 0,
        endstand: 1,
      );
    }

    await repo.loescheZaehler(strom);

    expect((await repo.beobachteZaehler().first).single.name, 'Gas');
    expect((await repo.beobachteStaende().first).map((s) => s.zaehlerId).toSet(), {gas});
    expect((await repo.beobachtePreisstaende().first).single.zaehlerId, gas);
    expect(await repo.beobachtePreisbestandteile().first, hasLength(2));
    expect((await repo.beobachteGutschriften().first).single.zaehlerId, gas);
    expect((await repo.beobachteLieferungen().first).single.zaehlerId, gas);
    expect((await repo.beobachteAbrechnungen().first).single.zaehlerId, gas);
  });

  test('eine Datenbank der Version 3 bekommt die Zählertabellen nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v3.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt
        .into(alt.sparziele)
        .insert(SparzieleCompanion.insert(name: 'Urlaub', zielbetrag: 3000));
    await alt.customStatement('DROP TABLE zaehlerstaende');
    await alt.customStatement('DROP TABLE zaehler');
    await alt.customStatement('PRAGMA user_version = 3');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = ZaehlerRepository(neu);
    await neuesRepo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Strom',
      medium: 'Strom',
      objektId: Value(await ersteWohnung(neu)),
    ));
    final id = (await neuesRepo.beobachteZaehler().first).single.id;
    await neuesRepo.speichereStand(zaehlerId: id, datum: DateTime.utc(2026, 12, 1), stand: 1);
    expect(await neuesRepo.beobachteStaende().first, hasLength(1));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.sparziele).getSingle()).name, 'Urlaub');
  });

  test('Version 14: Preise, Abschlag und Anbieter ziehen in den ersten Preisstand um', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v14.sqlite');

    // Die Zählertabellen, wie sie bis Version 14 aussahen.
    final alt = AppDatenbank(NativeDatabase(datei));
    for (final tabelle in [
      'preisbestandteile', 'preisstaende', 'zaehlergutschriften', 'lieferungen',
      'zaehlerabrechnungen', 'zaehlerstaende', 'zaehler',
    ]) {
      await alt.customStatement('DROP TABLE $tabelle');
    }
    await alt.customStatement(
      'CREATE TABLE zaehler (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL UNIQUE, medium TEXT NOT NULL, '
      "zaehlernummer TEXT NOT NULL DEFAULT '', anbieter TEXT NOT NULL DEFAULT '', "
      "einheit TEXT NOT NULL DEFAULT '', arbeitspreis REAL NOT NULL DEFAULT 0, "
      'grundpreis_monat REAL NOT NULL DEFAULT 0, abschlag_monat REAL NOT NULL DEFAULT 0, '
      'abrechnungsbeginn TEXT NULL, stand_bei_beginn REAL NULL)',
    );
    await alt.customStatement(
      'CREATE TABLE zaehlerstaende (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'zaehler_id INTEGER NOT NULL REFERENCES zaehler (id), datum TEXT NOT NULL, '
      "stand REAL NOT NULL, notiz TEXT NOT NULL DEFAULT '', UNIQUE (zaehler_id, datum))",
    );
    await alt.customStatement(
      'INSERT INTO zaehler (id, name, medium, zaehlernummer, anbieter, einheit, arbeitspreis, '
      'grundpreis_monat, abschlag_monat, abrechnungsbeginn, stand_bei_beginn) VALUES '
      "(1, 'Strom Haushalt', 'Strom', '1EBZ01', 'Stadtwerke', 'kWh', 0.32, 12.5, 95, "
      "'2026-06-01', 45210), "
      "(2, 'Kaltwasser', 'Wasser', '', '', 'm³', 4.2, 8, 35, NULL, NULL), "
      "(3, 'Gartenwasser', 'Wasser', '', '', 'm³', 0, 0, 0, NULL, NULL)",
    );
    await alt.customStatement(
      'INSERT INTO zaehlerstaende (zaehler_id, datum, stand, notiz) VALUES '
      "(1, '2026-07-01', 45418, ''), (2, '2026-05-15', 820, 'geschätzt'), "
      "(2, '2026-03-15', 815, '')",
    );
    await alt.customStatement('PRAGMA user_version = 14');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = ZaehlerRepository(neu);

    // Die Zähler bleiben; Strompreise werden künftig in Cent gezeigt.
    final zaehler = await neuesRepo.beobachteZaehler().first;
    expect(
      zaehler.map((z) => (z.name, z.zaehlernummer, z.einheit, z.preisInCent, z.istVorrat)),
      [
        ('Strom Haushalt', '1EBZ01', 'kWh', true, false),
        ('Kaltwasser', '', 'm³', false, false),
        ('Gartenwasser', '', 'm³', false, false),
      ],
    );
    expect((zaehler.first.abrechnungsbeginn, zaehler.first.standBeiBeginn),
        (DateTime.utc(2026, 6, 1), 45210.0));

    // Je Zähler mit Tarif ein Preisstand: ab dem Abrechnungsbeginn, ersatzweise
    // ab der ersten Ablesung. Ein Zähler ohne Tarif bekommt keinen.
    final staende = await neuesRepo.beobachtePreisstaende().first;
    expect(staende.map((p) => (p.zaehlerId, p.gueltigAb, p.anbieter, p.abschlagMonat, p.faktor)), [
      (1, DateTime.utc(2026, 6, 1), 'Stadtwerke', 95.0, 1.0),
      (2, DateTime.utc(2026, 3, 15), '', 35.0, 1.0),
    ]);
    final teile = await neuesRepo.beobachtePreisbestandteile().first;
    expect(teile.map((t) => (t.preisstandId, t.bezeichnung, t.art, t.betrag)), [
      (staende.first.id, 'Arbeitspreis', 'einheit', 0.32),
      (staende.first.id, 'Grundpreis', 'monat', 12.5),
      (staende.last.id, 'Arbeitspreis', 'einheit', 4.2),
      (staende.last.id, 'Grundpreis', 'monat', 8.0),
    ]);

    // Die Ablesungen bleiben und können jetzt einen Zählerwechsel tragen.
    final ablesungen = await neuesRepo.beobachteStaende().first;
    expect(ablesungen.map((s) => (s.zaehlerId, s.stand, s.notiz, s.neuerStand)), [
      (1, 45418.0, '', null),
      (2, 820.0, 'geschätzt', null),
      (2, 815.0, '', null),
    ]);
    await neuesRepo.speichereStand(
      zaehlerId: 1,
      datum: DateTime.utc(2026, 8, 1),
      stand: 45622,
      neuerStand: 0,
    );
    await neuesRepo.speichereLieferung(
      zaehlerId: 3,
      datum: DateTime.utc(2026, 8, 1),
      menge: 1,
      betrag: 1,
    );
    expect(await neuesRepo.beobachteLieferungen().first, hasLength(1));
  });
}
