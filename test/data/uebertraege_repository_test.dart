import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart' show zahlungsartKreditrate;
import 'package:finanzplanung/data/uebertraege_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/data/zahlungen_repository.dart' show ZahlungFehlt;
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late UebertraegeRepository repo;
  // Das Konto aus der Umstellung legt jede neue Datenbank als erstes an.
  const giro = 1;
  late int tagesgeld;
  late int visa;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = UebertraegeRepository(db);
    tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
          name: 'Tagesgeld Muster',
          art: kontoartTagesgeld,
          position: const Value(2),
        ));
    visa = await db.into(db.konten).insert(KontenCompanion.insert(
          name: 'Visa Muster',
          art: kontoartKreditkarte,
          position: const Value(3),
        ));
    // Die Stichwörter der Grunddaten stören die Positionen der Tests.
    await db.delete(db.stichworte).go();
  });
  tearDown(() => db.close());

  Future<int> buchung({
    String beschreibung = 'Einkauf',
    DateTime? datum,
    String typ = buchungstypAusgabe,
    String kategorie = 'Lebensmittel',
    double betrag = 50,
    int? konto = giro,
    int? gegenkonto,
    String? vorherTyp,
    String? vorherKategorie,
  }) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum ?? DateTime.utc(2026, 5, 4),
            beschreibung: beschreibung,
            kategorie: kategorie,
            typ: typ,
            betrag: betrag,
            kontoId: Value(konto),
            gegenkontoId: Value(gegenkonto),
            vorherTyp: Value(vorherTyp),
            vorherKategorie: Value(vorherKategorie),
          ));

  Future<BuchungZeile> lies(int id) =>
      (db.select(db.buchungen)..where((b) => b.id.equals(id))).getSingle();

  Future<List<BuchungZeile>> alleBuchungen() =>
      (db.select(db.buchungen)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

  Future<List<StichwortZeile>> stichworte() => (db.select(db.stichworte)
        ..orderBy([
          (s) => OrderingTerm(expression: s.position),
          (s) => OrderingTerm(expression: s.id),
        ]))
      .get();

  Future<int> stichwort(
    String text, {
    int position = 1,
    String kategorie = 'Sonstiges',
    String ziel = 'Haushaltsbuch',
    String? zahlungsart,
    String? zuordnung,
    int? gegenkonto,
    bool? nurText,
    bool? keinUebertrag,
  }) =>
      db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: position,
            stichwort: text,
            kategorie: kategorie,
            ziel: Value(ziel),
            zahlungsart: Value(zahlungsart),
            zuordnung: Value(zuordnung),
            gegenkontoId: Value(gegenkonto),
            nurText: Value(nurText),
            keinUebertrag: Value(keinUebertrag),
          ));

  Future<int> vertrag(String name, {int? zielkonto}) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: 'Sparen & Vorsorge',
            betrag: 50,
            intervall: 'monatlich',
            zielkontoId: Value(zielkonto),
          ));

  Bewegungsaenderung aenderung(Knotenart art, int id, Aenderungsart was,
          {String? typ, String? kategorie, int? gegenkonto, bool vorherSchreiben = false}) =>
      (
        seite: (art: art, id: id),
        art: was,
        typ: typ,
        kategorie: kategorie,
        gegenkontoId: gegenkonto,
        vorherSchreiben: vorherSchreiben,
      );

  Stichwortaenderung neuesStichwort(String text,
          {int? ersetztId,
          int? vorId,
          String kategorie = buchungskategorieUmbuchung,
          Importziel ziel = Importziel.haushaltsbuch,
          String? vertrag,
          int? gegenkonto,
          bool nurText = true,
          bool keinUebertrag = false,
          int? zuordnungVon}) =>
      (
        ersetztId: ersetztId,
        vorId: vorId,
        stichwort: text,
        kategorie: kategorie,
        ziel: ziel,
        vertrag: vertrag,
        gegenkontoId: gegenkonto,
        nurText: nurText,
        keinUebertrag: keinUebertrag,
        zuordnungVonId: zuordnungVon,
      );

  Kaestchenangebot stichwortKaestchen(Stichwortaenderung s) => Kaestchenangebot(
        art: s.ersetztId == null
            ? Kaestchenart.neuesStichwortAbgang
            : Kaestchenart.stichwortWirdUmbuchung,
        vorgewaehlt: true,
        stichwort: s,
        anzeigetext: s.stichwort,
        genanntesKonto: s.gegenkontoId,
      );

  Kaestchenangebot vertragKaestchen(String name, int zielkonto) => Kaestchenangebot(
        art: Kaestchenart.vertragMerktZielkonto,
        vorgewaehlt: true,
        vertrag: (vertrag: name, zielkontoId: zielkonto),
        anzeigetext: name,
        genanntesKonto: zielkonto,
      );

  /// Lässt jedes Einfügen in die Buchungen mit dieser Beschreibung scheitern.
  Future<void> einfuegenScheitertBei(String beschreibung) => db.customStatement(
      "CREATE TRIGGER testfehler BEFORE INSERT ON buchungen WHEN NEW.beschreibung = "
      "'$beschreibung' BEGIN SELECT RAISE(ABORT, 'Testfehler'); END");

  group('Gegenbuchungen anlegen', () {
    test('Gegenbuchungen anlegen: drei Einträge mit allen Spalten, vorher-Spalten leer', () async {
      await repo.gegenbuchungenAnlegen([
        (
          kontoId: tagesgeld,
          gegenkontoId: giro,
          datum: DateTime(2026, 6, 3, 15, 30),
          beschreibung: 'Sparrate Juni',
          betrag: 300,
          typ: buchungstypUmbuchungZugang,
          kategorie: buchungskategorieUmbuchung,
        ),
        (
          kontoId: visa,
          gegenkontoId: giro,
          datum: DateTime.utc(2026, 6, 14),
          beschreibung: '',
          betrag: 120.55,
          typ: buchungstypUmbuchungAbgang,
          kategorie: buchungskategorieUmbuchung,
        ),
        (
          kontoId: tagesgeld,
          gegenkontoId: visa,
          datum: DateTime.utc(2025, 12, 31),
          beschreibung: 'Bausparen',
          betrag: 75,
          typ: buchungstypAusgabe,
          kategorie: 'Sparen & Vorsorge',
        ),
      ]);

      final liste = await alleBuchungen();
      expect(liste, hasLength(3));
      expect(
        [
          for (final b in liste)
            (b.kontoId, b.gegenkontoId, b.datum, b.beschreibung, b.betrag, b.typ, b.kategorie)
        ],
        [
          (
            tagesgeld,
            giro,
            DateTime.utc(2026, 6, 3),
            'Sparrate Juni',
            300.0,
            buchungstypUmbuchungZugang,
            buchungskategorieUmbuchung
          ),
          (
            visa,
            giro,
            DateTime.utc(2026, 6, 14),
            '',
            120.55,
            buchungstypUmbuchungAbgang,
            buchungskategorieUmbuchung
          ),
          (
            tagesgeld,
            visa,
            DateTime.utc(2025, 12, 31),
            'Bausparen',
            75.0,
            buchungstypAusgabe,
            'Sparen & Vorsorge'
          ),
        ],
      );
      expect(liste.map((b) => (b.vorherTyp, b.vorherKategorie)), everyElement((null, null)));
      expect(await db.select(db.importverlauf).get(), isEmpty);
    });

    test('Fehler im dritten Eintrag: keiner steht', () async {
      await buchung(beschreibung: 'schon da');
      await einfuegenScheitertBei('kaputt');
      NeueGegenbuchung eintrag(String text) => (
            kontoId: tagesgeld,
            gegenkontoId: giro,
            datum: DateTime.utc(2026, 6, 3),
            beschreibung: text,
            betrag: 10,
            typ: buchungstypUmbuchungZugang,
            kategorie: buchungskategorieUmbuchung,
          );

      await expectLater(
        repo.gegenbuchungenAnlegen([eintrag('erste'), eintrag('zweite'), eintrag('kaputt')]),
        throwsA(isA<SqliteException>()),
      );
      expect((await alleBuchungen()).map((b) => b.beschreibung), ['schon da']);
    });
  });

  test('Gegenkonto leeren ändert nur das Gegenkonto', () async {
    final id = await buchung(
      beschreibung: 'Rücklastschrift',
      typ: buchungstypUmbuchungAbgang,
      kategorie: buchungskategorieUmbuchung,
      konto: null,
      gegenkonto: tagesgeld,
      vorherTyp: buchungstypAusgabe,
      vorherKategorie: 'Sonstiges',
      betrag: 250,
    );
    final andere = await buchung(beschreibung: 'Andere', gegenkonto: tagesgeld);
    await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
          kontoId: giro,
          buchungstag: DateTime.utc(2026, 5, 4),
          verwendungszweck: 'Rücklastschrift',
          betrag: -250,
          status: 'übernommen',
          buchungId: Value(id),
          verarbeitetAm: DateTime.utc(2026, 5, 6),
        ));
    final verlaufVorher = await db.select(db.importverlauf).get();

    await repo.gegenkontoLeeren(id);

    final b = await lies(id);
    expect(b.gegenkontoId, isNull);
    expect(
      (b.beschreibung, b.typ, b.kategorie, b.betrag, b.datum, b.vorherTyp, b.vorherKategorie),
      (
        'Rücklastschrift',
        buchungstypUmbuchungAbgang,
        buchungskategorieUmbuchung,
        250.0,
        DateTime.utc(2026, 5, 4),
        buchungstypAusgabe,
        'Sonstiges'
      ),
    );
    // Eine alte Zeile ohne Konto gehört weiter zum Konto aus der Umstellung.
    expect(kontoVon(b.kontoId, giro), giro);
    expect((await lies(andere)).gegenkontoId, tagesgeld);
    expect(await db.select(db.importverlauf).get(), verlaufVorher);
  });

  group('Änderungen schreiben', () {
    test('verbinden: nur Gegenkonto und Umstellen mit und ohne vorhandenen vorherigen Typ',
        () async {
      final ohneGegenkonto = await buchung(beschreibung: 'Abbuchung Karte', betrag: 200);
      final mitGegenkonto = await buchung(beschreibung: 'Sparrate', gegenkonto: visa);
      final einnahme = await buchung(
          beschreibung: 'Eingang', typ: buchungstypEinnahme, kategorie: 'Sonstiges', konto: visa);
      final schonUmgestellt = await buchung(
        beschreibung: 'Erstattung Karte',
        typ: buchungstypUmbuchungZugang,
        kategorie: buchungskategorieUmbuchung,
        konto: visa,
        vorherTyp: buchungstypErstattung,
        vorherKategorie: 'Gesundheit',
      );
      final ohneVorher = await buchung(beschreibung: 'Übertrag', konto: tagesgeld);
      final unberuehrt = await buchung(beschreibung: 'Bleibt');
      final vorher = await alleBuchungen();

      await repo.verbinden([
        aenderung(Knotenart.buchung, ohneGegenkonto, Aenderungsart.nurGegenkonto,
            gegenkonto: tagesgeld),
        aenderung(Knotenart.buchung, mitGegenkonto, Aenderungsart.nurGegenkonto,
            gegenkonto: tagesgeld),
        aenderung(Knotenart.buchung, einnahme, Aenderungsart.umstellen,
            typ: buchungstypUmbuchungZugang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: giro,
            vorherSchreiben: true),
        aenderung(Knotenart.buchung, schonUmgestellt, Aenderungsart.umstellen,
            typ: buchungstypUmbuchungZugang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: tagesgeld,
            vorherSchreiben: true),
        aenderung(Knotenart.buchung, ohneVorher, Aenderungsart.umstellen,
            typ: buchungstypUmbuchungAbgang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: giro),
        // Eine Buchung, die es nicht mehr gibt, ändert nichts.
        aenderung(Knotenart.buchung, 999, Aenderungsart.umstellen,
            typ: buchungstypUmbuchungAbgang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: giro,
            vorherSchreiben: true),
      ]);

      final nachher = {for (final b in await alleBuchungen()) b.id: b};
      expect(nachher, hasLength(vorher.length));
      final alt = {for (final b in vorher) b.id: b};
      expect(nachher[ohneGegenkonto],
          alt[ohneGegenkonto]!.copyWith(gegenkontoId: Value(tagesgeld)));
      expect(nachher[mitGegenkonto], alt[mitGegenkonto]!.copyWith(gegenkontoId: Value(tagesgeld)));
      expect(
        nachher[einnahme],
        alt[einnahme]!.copyWith(
          typ: buchungstypUmbuchungZugang,
          kategorie: buchungskategorieUmbuchung,
          gegenkontoId: const Value(giro),
          vorherTyp: const Value(buchungstypEinnahme),
          vorherKategorie: const Value('Sonstiges'),
        ),
      );
      expect(nachher[schonUmgestellt],
          alt[schonUmgestellt]!.copyWith(gegenkontoId: Value(tagesgeld)));
      expect(
        nachher[ohneVorher],
        alt[ohneVorher]!.copyWith(
          typ: buchungstypUmbuchungAbgang,
          kategorie: buchungskategorieUmbuchung,
          gegenkontoId: const Value(giro),
        ),
      );
      expect(nachher[unberuehrt], alt[unberuehrt]);
    });

    test('Zahlung wird Umbuchung: neue Buchung, Verlauf umgehängt, Zahlung weg, Vertrag bleibt',
        () async {
      final vertragId = await vertrag('Bausparvertrag');
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 4, 15),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Bausparvertrag',
            betrag: 80,
            notiz: const Value('Dauerauftrag Bausparen'),
          ));
      final andereZahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 5, 15),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Bausparvertrag',
            betrag: 80,
          ));
      final zugang = await buchung(
          beschreibung: 'Eingang Bausparen',
          typ: buchungstypEinnahme,
          kategorie: 'Sonstiges',
          konto: tagesgeld,
          betrag: 80);
      ImportverlaufCompanion verlauf(int zahlungId, String text) => ImportverlaufCompanion.insert(
            kontoId: giro,
            buchungstag: DateTime.utc(2026, 4, 15),
            verwendungszweck: text,
            betrag: -80,
            status: 'übernommen',
            zahlungId: Value(zahlungId),
            verarbeitetAm: DateTime.utc(2026, 4, 20),
          );
      final umgehaengt = await db.into(db.importverlauf).insert(verlauf(zahlung, 'April'));
      final bleibt = await db.into(db.importverlauf).insert(verlauf(andereZahlung, 'Mai'));

      await repo.aenderungenSchreiben([
        aenderung(Knotenart.buchung, zugang, Aenderungsart.umstellen,
            typ: buchungstypUmbuchungZugang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: giro,
            vorherSchreiben: true),
        aenderung(Knotenart.zahlung, zahlung, Aenderungsart.zahlungZuUmbuchung,
            typ: buchungstypUmbuchungAbgang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: tagesgeld),
      ]);

      final neu = (await alleBuchungen()).singleWhere((b) => b.id != zugang);
      expect(
        (
          neu.kontoId,
          neu.typ,
          neu.kategorie,
          neu.datum,
          neu.betrag,
          neu.beschreibung,
          neu.gegenkontoId,
          neu.vorherTyp,
          neu.vorherKategorie
        ),
        (
          giro,
          buchungstypUmbuchungAbgang,
          buchungskategorieUmbuchung,
          DateTime.utc(2026, 4, 15),
          80.0,
          'Dauerauftrag Bausparen',
          tagesgeld,
          null,
          null
        ),
      );
      final eingang = await lies(zugang);
      expect((eingang.typ, eingang.gegenkontoId, eingang.vorherTyp),
          (buchungstypUmbuchungZugang, giro, buchungstypEinnahme));

      final eintraege = {for (final v in await db.select(db.importverlauf).get()) v.id: v};
      expect((eintraege[umgehaengt]!.buchungId, eintraege[umgehaengt]!.zahlungId), (neu.id, null));
      expect((eintraege[umgehaengt]!.verwendungszweck, eintraege[umgehaengt]!.betrag),
          ('April', -80.0));
      expect((eintraege[bleibt]!.buchungId, eintraege[bleibt]!.zahlungId), (null, andereZahlung));

      expect((await db.select(db.zahlungen).get()).map((z) => z.id), [andereZahlung]);
      expect((await db.select(db.vertraege).get()).map((v) => v.id), [vertragId]);
    });

    test('eine gelöschte Zahlung wirft und lässt alles stehen', () async {
      await vertrag('Bausparvertrag');
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 4, 15),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Bausparvertrag',
            betrag: 80,
          ));
      final weg = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 5, 15),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Bausparvertrag',
            betrag: 80,
          ));
      await (db.delete(db.zahlungen)..where((z) => z.id.equals(weg))).go();
      final id = await buchung(beschreibung: 'Abbuchung Karte');
      final buchungenVorher = await alleBuchungen();

      await expectLater(
        repo.aenderungenSchreiben([
          aenderung(Knotenart.buchung, id, Aenderungsart.nurGegenkonto, gegenkonto: visa),
          aenderung(Knotenart.zahlung, zahlung, Aenderungsart.zahlungZuUmbuchung,
              gegenkonto: tagesgeld),
          aenderung(Knotenart.zahlung, weg, Aenderungsart.zahlungZuUmbuchung,
              gegenkonto: tagesgeld),
        ]),
        throwsA(isA<ZahlungFehlt>()),
      );
      expect(await alleBuchungen(), buchungenVorher);
      expect((await db.select(db.zahlungen).get()).map((z) => z.id), [zahlung]);
    });

    test('Änderungen an Importzeilen lehnt das Repository ab, bevor es schreibt', () async {
      final id = await buchung();
      for (final art in [
        Aenderungsart.zeileBuchen,
        Aenderungsart.zeileAlsZahlung,
        Aenderungsart.zeileKeinUebertrag,
      ]) {
        await expectLater(
          repo.aenderungenSchreiben([
            aenderung(Knotenart.buchung, id, Aenderungsart.nurGegenkonto, gegenkonto: visa),
            aenderung(Knotenart.zeile, 1, art),
          ]),
          throwsArgumentError,
        );
      }
      expect((await lies(id)).gegenkontoId, isNull);
    });

    test('Änderungen und Kästchen gehören zur Transaktion des Aufrufers', () async {
      final id = await buchung();
      await expectLater(
        db.transaction(() async {
          await repo.aenderungenSchreiben(
              [aenderung(Knotenart.buchung, id, Aenderungsart.nurGegenkonto, gegenkonto: visa)]);
          await repo.kaestchenSchreiben(stichwortKaestchen(neuesStichwort('VISA ABRECHNUNG')));
          throw StateError('Abbruch des Aufrufers');
        }),
        throwsStateError,
      );
      expect((await lies(id)).gegenkontoId, isNull);
      expect(await stichworte(), isEmpty);
    });
  });

  group('Kästchen', () {
    late int a, s, b, c, t;

    setUp(() async {
      a = await stichwort('Miete', position: 1, kategorie: 'Wohnen');
      s = await stichwort('Visa', position: 2, nurText: true);
      b = await stichwort('Tankstelle', position: 3, kategorie: 'Mobilität');
      c = await stichwort('Bäckerei', position: 4, kategorie: 'Lebensmittel');
      t = await stichwort('VISA Abrechnung 04', position: 5);
    });

    Future<List<int>> reihenfolge() async => [for (final z in await stichworte()) z.id];
    Future<List<int>> positionen() async => [for (final z in await stichworte()) z.position];

    test(
        'Kästchen schreibt Stichwort vor das passende, an Position 1, ersetzt an Ort und Stelle, '
        'ersetzt und rückt vor das passende, Vertrag mit Zielkonto; Merkmale nie false', () async {
      // Neu vor dem passenden Stichwort, mit allen Spalten.
      await repo.kaestchenSchreiben(stichwortKaestchen(
          neuesStichwort('KARTE ABRECHNUNG *', vorId: s, gegenkonto: visa)));
      var zeilen = await stichworte();
      final neu = zeilen[1];
      expect(await reihenfolge(), [a, neu.id, s, b, c, t]);
      expect(await positionen(), [1, 2, 3, 4, 5, 6]);
      expect(
        (
          neu.stichwort,
          neu.kategorie,
          neu.ziel,
          neu.zahlungsart,
          neu.zuordnung,
          neu.gegenkontoId,
          neu.nurText,
          neu.keinUebertrag
        ),
        ('KARTE ABRECHNUNG *', 'Umbuchung', 'Haushaltsbuch', null, null, visa, true, null),
      );

      // Ohne Stichwort davor an Position 1; ebenso, wenn es das nicht mehr gibt.
      await repo.kaestchenSchreiben(stichwortKaestchen(neuesStichwort('Erstes',
          kategorie: 'Sonstiges', nurText: false, keinUebertrag: true)));
      await repo.kaestchenSchreiben(
          stichwortKaestchen(neuesStichwort('Ohne Platz', kategorie: 'Sonstiges', vorId: 999)));
      zeilen = await stichworte();
      expect(zeilen.take(2).map((z) => z.stichwort), ['Ohne Platz', 'Erstes']);
      expect((zeilen[1].nurText, zeilen[1].keinUebertrag), (null, true));
      expect(await positionen(), [1, 2, 3, 4, 5, 6, 7, 8]);

      // Ersetzen an Ort und Stelle, auch wenn das Stichwort schon vor dem
      // passenden steht.
      await repo.kaestchenSchreiben(stichwortKaestchen(neuesStichwort('Tankstelle',
          ersetztId: b, gegenkonto: tagesgeld, nurText: false)));
      await repo.kaestchenSchreiben(stichwortKaestchen(
          neuesStichwort('Miete', ersetztId: a, vorId: s, kategorie: 'Wohnen')));
      zeilen = await stichworte();
      final tankstelle = zeilen.singleWhere((z) => z.id == b);
      expect(
        (tankstelle.kategorie, tankstelle.gegenkontoId, tankstelle.nurText, tankstelle.position),
        ('Umbuchung', tagesgeld, null, 6),
      );
      expect(zeilen.singleWhere((z) => z.id == a).position, 3);

      // Steht das ersetzte hinter dem passenden, rückt es direkt davor.
      await repo.kaestchenSchreiben(stichwortKaestchen(
          neuesStichwort('VISA Abrechnung 04', ersetztId: t, vorId: s, gegenkonto: visa)));
      expect(await reihenfolge(), [zeilen[0].id, zeilen[1].id, a, neu.id, t, s, b, c]);
      expect(await positionen(), [1, 2, 3, 4, 5, 6, 7, 8]);

      // Ein Vertrag merkt sich das Zielkonto; die Stichwörter bleiben.
      final bauspar = await vertrag('Bausparvertrag');
      final anderer = await vertrag('Rentenversicherung', zielkonto: visa);
      final vorher = await stichworte();
      await repo.kaestchenSchreiben(vertragKaestchen('Bausparvertrag', tagesgeld));
      final vertraege = {for (final v in await db.select(db.vertraege).get()) v.id: v.zielkontoId};
      expect(vertraege, {bauspar: tagesgeld, anderer: visa});
      expect(await stichworte(), vorher);
    });

    test('ersetztes Stichwort auf Position 5 rückt direkt vor das passende auf Position 2',
        () async {
      await repo.kaestchenSchreiben(stichwortKaestchen(
          neuesStichwort('VISA Abrechnung 04', ersetztId: t, vorId: s, gegenkonto: visa)));
      expect(await reihenfolge(), [a, t, s, b, c]);
      expect(await positionen(), [1, 2, 3, 4, 5]);
    });

    test(
        'zwei Kästchen an Position 1: das der Abgangsseite steht danach auf 1, das der '
        'Zugangsseite auf 2', () async {
      final ab = await buchung(beschreibung: 'Abbuchung Tagesgeld');
      await repo.verbinden(
        [aenderung(Knotenart.buchung, ab, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)],
        kaestchen: [
          Kaestchenangebot(
            art: Kaestchenart.neuesStichwortZugang,
            vorgewaehlt: true,
            stichwort: neuesStichwort('Eingang vom Giro', gegenkonto: giro),
            anzeigetext: 'Eingang vom Giro',
            genanntesKonto: giro,
            kategorie: buchungskategorieUmbuchung,
          ),
          stichwortKaestchen(neuesStichwort('Abbuchung Tagesgeld', gegenkonto: tagesgeld)),
        ],
      );
      final zeilen = await stichworte();
      expect(zeilen.take(2).map((z) => z.stichwort), ['Abbuchung Tagesgeld', 'Eingang vom Giro']);
      expect(await positionen(), [1, 2, 3, 4, 5, 6, 7]);
      expect((await lies(ab)).gegenkontoId, tagesgeld);
    });

    test('Vertragskästchen mit unbekanntem Vertrag: nichts geschrieben, Buchung unverändert',
        () async {
      final id = await buchung(beschreibung: 'Sparrate');
      final vorher = await stichworte();
      await expectLater(
        repo.verbinden(
          [aenderung(Knotenart.buchung, id, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)],
          kaestchen: [
            stichwortKaestchen(neuesStichwort('Sparrate', gegenkonto: tagesgeld)),
            vertragKaestchen('Gibt es nicht', tagesgeld),
          ],
        ),
        throwsA(isA<ZahlungszielFehlt>()),
      );
      expect((await lies(id)).gegenkontoId, isNull);
      expect(await stichworte(), vorher);

      // Auch allein schreibt das Kästchen nichts, wenn der Vertrag fehlt.
      await expectLater(
        repo.kaestchenSchreiben(Kaestchenangebot(
          art: Kaestchenart.vertragMerktZielkonto,
          vorgewaehlt: true,
          stichwort: neuesStichwort('Sparrate', gegenkonto: tagesgeld),
          vertrag: (vertrag: 'Gibt es nicht', zielkontoId: tagesgeld),
          anzeigetext: 'Sparrate',
        )),
        throwsA(isA<ZahlungszielFehlt>()),
      );
      expect(await stichworte(), vorher);
    });

    test(
        'Kästchen mit Vertrag schreibt Zahlungsart Vertragszahlung, ersetztes Kreditstichwort '
        'behält seine Zahlungsart', () async {
      await vertrag('Bausparvertrag');
      final kredit = await stichwort('Autokredit Rate',
          position: 6,
          kategorie: 'Kreditraten',
          ziel: 'Zahlungen',
          zahlungsart: zahlungsartKreditrate,
          zuordnung: 'Autokredit');
      final vertragsstichwort = await stichwort('Rente',
          position: 7,
          ziel: 'Zahlungen',
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Rentenversicherung');

      await repo.kaestchenSchreiben(stichwortKaestchen(neuesStichwort('BAUSPAREN *',
          kategorie: 'Sparen & Vorsorge',
          ziel: Importziel.zahlungen,
          vertrag: 'Bausparvertrag',
          gegenkonto: tagesgeld)));
      await repo.kaestchenSchreiben(stichwortKaestchen(neuesStichwort('Autokredit Rate',
          ersetztId: kredit,
          kategorie: 'Kreditraten',
          ziel: Importziel.zahlungen,
          gegenkonto: tagesgeld)));
      await repo.kaestchenSchreiben(stichwortKaestchen(neuesStichwort('Rente',
          ersetztId: vertragsstichwort, kategorie: buchungskategorieUmbuchung, gegenkonto: visa)));

      final zeilen = {for (final z in await stichworte()) z.stichwort: z};
      final bausparen = zeilen['BAUSPAREN *']!;
      expect((bausparen.ziel, bausparen.zahlungsart, bausparen.zuordnung, bausparen.position),
          ('Zahlungen', zahlungsartVertrag, 'Bausparvertrag', 1));
      final autokredit = zeilen['Autokredit Rate']!;
      expect((autokredit.zahlungsart, autokredit.zuordnung, autokredit.gegenkontoId),
          (zahlungsartKreditrate, 'Autokredit', tagesgeld));
      final rente = zeilen['Rente']!;
      expect((rente.ziel, rente.zahlungsart, rente.zuordnung, rente.kategorie),
          ('Haushaltsbuch', null, null, buchungskategorieUmbuchung));
      expect(await positionen(), [1, 2, 3, 4, 5, 6, 7, 8]);
    });

    test('„nie als Übertrag“ an einem Kreditstichwort übernimmt Zahlungsart und Kredit', () async {
      final darlehen = await stichwort('Darlehen',
          kategorie: 'Kreditraten',
          ziel: 'Zahlungen',
          zahlungsart: zahlungsartKreditrate,
          zuordnung: 'Hauskredit');
      final gleich = await stichwort('Darlehen Sondertilgung',
          position: 2, ziel: 'Zahlungen', zahlungsart: null, zuordnung: null);

      // Neu vor dem Kreditstichwort.
      await repo.kaestchenSchreiben(Kaestchenangebot(
        art: Kaestchenart.neuesStichwortNieUebertrag,
        vorgewaehlt: true,
        stichwort: neuesStichwort('Darlehen Rate 05',
            vorId: darlehen,
            kategorie: 'Kreditraten',
            ziel: Importziel.zahlungen,
            keinUebertrag: true,
            zuordnungVon: darlehen),
        anzeigetext: 'Darlehen Rate 05',
      ));
      // Ein Stichwort mit gleichem Text wird ersetzt und bekommt die Zuordnung
      // des Kreditstichworts, nicht seine eigene.
      await repo.kaestchenSchreiben(Kaestchenangebot(
        art: Kaestchenart.neuesStichwortNieUebertrag,
        vorgewaehlt: true,
        stichwort: neuesStichwort('Darlehen Sondertilgung',
            ersetztId: gleich,
            vorId: darlehen,
            kategorie: 'Kreditraten',
            ziel: Importziel.zahlungen,
            keinUebertrag: true,
            zuordnungVon: darlehen),
        anzeigetext: 'Darlehen Sondertilgung',
      ));

      final zeilen = {for (final z in await stichworte()) z.stichwort: z};
      for (final text in ['Darlehen Rate 05', 'Darlehen Sondertilgung']) {
        final z = zeilen[text]!;
        expect((z.ziel, z.zahlungsart, z.zuordnung, z.keinUebertrag),
            ('Zahlungen', zahlungsartKreditrate, 'Hauskredit', true),
            reason: text);
      }
      expect([
        for (final z in await stichworte())
          if (z.stichwort.startsWith('Darlehen')) z.stichwort,
      ], ['Darlehen Rate 05', 'Darlehen Sondertilgung', 'Darlehen']);
    });
  });

  group('Buchung speichern', () {
    late int merkt;
    late int buchungId;

    setUp(() async {
      merkt = await stichwort('Sparplan', position: 1, gegenkonto: tagesgeld);
      buchungId = await buchung(beschreibung: 'VISA Abrechnung 05', betrag: 310.4);
      await vertrag('Bausparvertrag');
    });

    BuchungenCompanion umgestellt() => BuchungenCompanion(
          typ: const Value(buchungstypUmbuchungAbgang),
          kategorie: const Value(buchungskategorieUmbuchung),
          gegenkontoId: Value(visa),
          vorherTyp: const Value(buchungstypAusgabe),
          vorherKategorie: const Value('Lebensmittel'),
        );

    test('Buchung, Kästchen und gemerktes Konto stehen nach einem Aufruf zusammen', () async {
      await repo.buchungSpeichern(
        umgestellt(),
        id: buchungId,
        kaestchen: stichwortKaestchen(neuesStichwort('VISA Abrechnung *', gegenkonto: visa)),
        stichwortMerkt: (stichwortId: merkt, gegenkontoId: visa),
      );

      final b = await lies(buchungId);
      expect((b.typ, b.kategorie, b.gegenkontoId, b.vorherTyp, b.vorherKategorie, b.kontoId),
          (buchungstypUmbuchungAbgang, 'Umbuchung', visa, buchungstypAusgabe, 'Lebensmittel',
              giro));
      final zeilen = await stichworte();
      expect(zeilen.map((z) => (z.stichwort, z.position, z.gegenkontoId)), [
        ('VISA Abrechnung *', 1, visa),
        ('Sparplan', 2, visa),
      ]);
      expect((zeilen[1].kategorie, zeilen[1].nurText), ('Sonstiges', null));
    });

    test(
        'Buchung, Kästchen und gemerktes Konto in einer Transaktion: Fehler im Kästchen lässt '
        'die Buchung unverändert', () async {
      final vorher = await lies(buchungId);
      final stichwoerterVorher = await stichworte();

      await expectLater(
        repo.buchungSpeichern(
          umgestellt(),
          id: buchungId,
          kaestchen: vertragKaestchen('Gibt es nicht', tagesgeld),
          stichwortMerkt: (stichwortId: merkt, gegenkontoId: visa),
        ),
        throwsA(isA<ZahlungszielFehlt>()),
      );
      expect(await lies(buchungId), vorher);
      expect(await stichworte(), stichwoerterVorher);

      // Scheitert erst das gemerkte Konto, steht weder die Buchung noch das
      // Stichwort des Kästchens.
      await db.customStatement('CREATE TRIGGER testfehler BEFORE UPDATE OF gegenkonto_id '
          "ON stichworte BEGIN SELECT RAISE(ABORT, 'Testfehler'); END");
      await expectLater(
        repo.buchungSpeichern(
          umgestellt(),
          id: buchungId,
          kaestchen: stichwortKaestchen(neuesStichwort('VISA Abrechnung *', gegenkonto: visa)),
          stichwortMerkt: (stichwortId: merkt, gegenkontoId: visa),
        ),
        throwsA(isA<SqliteException>()),
      );
      expect(await lies(buchungId), vorher);
      expect(await stichworte(), stichwoerterVorher);
      expect(await alleBuchungen(), hasLength(1));
    });

    test('eine neue Buchung mit Gegenbuchung entsteht wie beim Speichern im Haushaltsbuch',
        () async {
      await repo.buchungSpeichern(
        BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 6, 1),
          beschreibung: 'Sparrate',
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: 100,
          gegenkontoId: Value(tagesgeld),
        ),
        kontoId: giro,
        gegenbuchungAnlegen: true,
      );
      final neu = (await alleBuchungen()).where((z) => z.id != buchungId).toList();
      expect(neu.map((z) => (z.kontoId, z.gegenkontoId, z.typ)), [
        (giro, tagesgeld, buchungstypUmbuchungAbgang),
        (tagesgeld, giro, buchungstypUmbuchungZugang),
      ]);
      expect((await stichworte()).single.gegenkontoId, tagesgeld);
    });
  });

  test('zur Umbuchung machen: Spalten, vorherige Werte nur wenn leer, false bei geändertem Typ',
      () async {
    final pruefung = DatenpruefungRepository(db);
    final ausgabe = await buchung(
        beschreibung: 'Blumen Wochenmarkt', kategorie: 'Sonstiges', betrag: 27.5, gegenkonto: visa);
    final einnahme = await buchung(
        typ: buchungstypEinnahme, kategorie: 'Gehalt', konto: tagesgeld, gegenkonto: giro);
    final erstattung = await buchung(
        typ: buchungstypErstattung,
        kategorie: 'Lebensmittel',
        gegenkonto: tagesgeld,
        vorherTyp: buchungstypAusgabe,
        vorherKategorie: 'Kleidung');
    final anders = await buchung(typ: buchungstypEinnahme, gegenkonto: tagesgeld);

    expect(await pruefung.zurUmbuchungMachen(ausgabe, typ: buchungstypAusgabe, gegenkontoId: visa),
        isTrue);
    final a = await lies(ausgabe);
    expect(
      (a.typ, a.kategorie, a.vorherTyp, a.vorherKategorie),
      (buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, buchungstypAusgabe, 'Sonstiges'),
    );
    // Konto, Datum, Betrag, Beschreibung und Gegenkonto bleiben.
    expect(
      (a.kontoId, a.datum, a.betrag, a.beschreibung, a.gegenkontoId),
      (giro, DateTime.utc(2026, 5, 4), 27.5, 'Blumen Wochenmarkt', visa),
    );

    expect(
        await pruefung.zurUmbuchungMachen(einnahme, typ: buchungstypEinnahme, gegenkontoId: giro),
        isTrue);
    final e = await lies(einnahme);
    expect((e.typ, e.kategorie, e.vorherTyp, e.vorherKategorie, e.kontoId, e.gegenkontoId), (
      buchungstypUmbuchungZugang,
      buchungskategorieUmbuchung,
      buchungstypEinnahme,
      'Gehalt',
      tagesgeld,
      giro,
    ));

    // Schon gemerkte vorherige Werte bleiben.
    expect(
        await pruefung.zurUmbuchungMachen(erstattung,
            typ: buchungstypErstattung, gegenkontoId: tagesgeld),
        isTrue);
    final r = await lies(erstattung);
    expect(
      (r.typ, r.kategorie, r.vorherTyp, r.vorherKategorie),
      (buchungstypUmbuchungZugang, buchungskategorieUmbuchung, buchungstypAusgabe, 'Kleidung'),
    );

    // Inzwischen anders: anderer Typ, anderes Gegenkonto, gelöschte Buchung.
    final vorher = await lies(anders);
    expect(
        await pruefung.zurUmbuchungMachen(anders,
            typ: buchungstypAusgabe, gegenkontoId: tagesgeld),
        isFalse);
    expect(
        await pruefung.zurUmbuchungMachen(anders, typ: buchungstypEinnahme, gegenkontoId: visa),
        isFalse);
    expect(await lies(anders), vorher);
    expect(
        await pruefung.zurUmbuchungMachen(9999, typ: buchungstypEinnahme, gegenkontoId: tagesgeld),
        isFalse);
  });

  group('Steuerbeleg zu einer Bewegung', () {
    /// Legt einen Beleg mit diesem Verweis an und liefert seine Nummer.
    Future<int> beleg({String? herkunft, int? buchung, int? zahlung}) =>
        db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2027, 3, 12),
              beschreibung: 'Malerarbeiten',
              steuerkategorie: 'Handwerkerleistungen',
              betrag: 480,
              herkunft: Value(herkunft),
              buchungId: Value(buchung),
              zahlungId: Value(zahlung),
            ));

    /// Alle Belege nach Nummer.
    Future<Map<int, SteuerbelegZeile>> belege() async =>
        {for (final b in await db.select(db.steuerbelege).get()) b.id: b};

    /// Der Beleg [b], wie er ohne Verbindung aussieht: sonst Feld für Feld gleich.
    SteuerbelegZeile geloest(SteuerbelegZeile b) => b.copyWith(
          herkunft: const Value(null),
          buchungId: const Value(null),
          zahlungId: const Value(null),
        );

    Future<int> zahlung() => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(2027, 3, 12),
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Bausparvertrag',
          betrag: 80,
        ));

    test('wird die Zahlung eine Umbuchung, bleibt er gelöst; die neue Buchung hat keinen',
        () async {
      final umgewandelt = await zahlung();
      final andere = await zahlung();
      final eigener = await beleg(herkunft: belegherkunftZahlung, zahlung: umgewandelt);
      final fremder = await beleg(herkunft: belegherkunftZahlung, zahlung: andere);
      final vorher = await belege();

      await repo.aenderungenSchreiben([
        aenderung(Knotenart.zahlung, umgewandelt, Aenderungsart.zahlungZuUmbuchung,
            gegenkonto: tagesgeld),
      ]);

      expect((await alleBuchungen()).single.typ, buchungstypUmbuchungAbgang);
      expect(await belege(), {eigener: geloest(vorher[eigener]!), fremder: vorher[fremder]!});
    });

    test('Umstellen löst ihn nur, wenn die Buchung eine Umbuchung wird', () async {
      for (final (art, typ, loest) in [
        (Aenderungsart.umstellen, buchungstypUmbuchungAbgang, true),
        (Aenderungsart.umstellen, buchungstypUmbuchungZugang, true),
        (Aenderungsart.umstellen, buchungstypErstattung, false),
        (Aenderungsart.umstellen, null, false),
        (Aenderungsart.nurGegenkonto, null, false),
      ]) {
        final id = await buchung();
        final eigener = await beleg(herkunft: belegherkunftBuchung, buchung: id);
        final vorher = (await belege())[eigener]!;

        await repo.aenderungenSchreiben(
            [aenderung(Knotenart.buchung, id, art, typ: typ, gegenkonto: tagesgeld)]);

        expect((await lies(id)).gegenkontoId, tagesgeld);
        expect((await belege())[eigener], loest ? geloest(vorher) : vorher, reason: '$art, $typ');
      }
    });

    test('scheitert eine spätere Änderung, bleiben alle Belege verbunden', () async {
      final umgestellt = await buchung();
      final umgewandelt = await zahlung();
      await beleg(herkunft: belegherkunftBuchung, buchung: umgestellt);
      await beleg(herkunft: belegherkunftZahlung, zahlung: umgewandelt);
      final vorher = await belege();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON buchungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.aenderungenSchreiben([
          aenderung(Knotenart.zahlung, umgewandelt, Aenderungsart.zahlungZuUmbuchung,
              gegenkonto: tagesgeld),
          aenderung(Knotenart.buchung, umgestellt, Aenderungsart.umstellen,
              typ: buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
        ]),
        throwsA(anything),
      );

      expect((await db.select(db.zahlungen).get()).map((z) => z.id), [umgewandelt]);
      expect((await alleBuchungen()).map((b) => b.id), [umgestellt]);
      expect(await belege(), vorher);
    });

    test('als Umbuchung gespeichert löst er sich auch hier', () async {
      final id = await buchung();
      final eigener = await beleg(herkunft: belegherkunftBuchung, buchung: id);
      final vorher = (await belege())[eigener]!;

      await repo.buchungSpeichern(const BuchungenCompanion(betrag: Value(12)), id: id);
      expect((await belege())[eigener], vorher);

      await repo.buchungSpeichern(
          const BuchungenCompanion(typ: Value(buchungstypUmbuchungZugang)), id: id);
      expect((await belege())[eigener], geloest(vorher));
    });

    test('zur Umbuchung machen löst ihn, aber nur, wenn es etwas ändert', () async {
      final pruefung = DatenpruefungRepository(db);
      final id = await buchung(gegenkonto: visa);
      final eigener = await beleg(herkunft: belegherkunftBuchung, buchung: id);
      final vorher = (await belege())[eigener]!;

      expect(
          await pruefung.zurUmbuchungMachen(id, typ: buchungstypEinnahme, gegenkontoId: visa),
          isFalse);
      expect(
          await pruefung.zurUmbuchungMachen(id, typ: buchungstypAusgabe, gegenkontoId: tagesgeld),
          isFalse);
      expect((await belege())[eigener], vorher);

      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON buchungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
          pruefung.zurUmbuchungMachen(id, typ: buchungstypAusgabe, gegenkontoId: visa),
          throwsA(anything));
      expect((await belege())[eigener], vorher);
      await db.customStatement('DROP TRIGGER stoerung');

      expect(await pruefung.zurUmbuchungMachen(id, typ: buchungstypAusgabe, gegenkontoId: visa),
          isTrue);
      expect((await belege())[eigener], geloest(vorher));
    });
  });
}
