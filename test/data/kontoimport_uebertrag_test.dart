import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/stichwortkaestchen.dart';
import 'package:finanzplanung/domain/kontoimport/uebertragswahl.dart';
import 'package:finanzplanung/domain/kontoimport/wiedererkennung.dart';
import 'package:finanzplanung/domain/kontoimport/zuordnung_konten.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late KontoimportRepository repo;
  // Das Konto aus der Umstellung legt jede neue Datenbank als erstes an.
  const giro = 1;
  late int tagesgeld;
  late int visa;
  // Der Verlauf merkt sich den Tag der Verarbeitung.
  final am = DateTime.utc(2026, 12, 1);

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = KontoimportRepository(db);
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

  // -------------------------------------------------------------------------
  // Daten anlegen
  // -------------------------------------------------------------------------

  Future<int> zeile(String text, double betrag, {int? konto = giro, DateTime? tag}) =>
      db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: tag ?? DateTime.utc(2026, 11, 16),
            verwendungszweck: text,
            betrag: betrag,
            kontoId: Value(konto),
          ));

  Future<int> buchung(
    String beschreibung, {
    String typ = buchungstypAusgabe,
    String kategorie = 'Sparen & Vorsorge',
    double betrag = 50,
    int konto = giro,
    int? gegenkonto,
    DateTime? datum,
  }) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum ?? DateTime.utc(2026, 11, 12),
            beschreibung: beschreibung,
            kategorie: kategorie,
            typ: typ,
            betrag: betrag,
            kontoId: Value(konto),
            gegenkontoId: Value(gegenkonto),
          ));

  Future<int> vertrag(String name, {int? zielkonto}) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: 'Sparen & Vorsorge',
            betrag: 100,
            intervall: 'monatlich',
            zielkontoId: Value(zielkonto),
          ));

  Future<int> zahlung(String notiz, {String vertrag = 'Bausparvertrag', int konto = giro}) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 5),
            zahlungsart: zahlungsartVertrag,
            zuordnung: vertrag,
            betrag: 100,
            notiz: Value(notiz),
            kontoId: Value(konto),
          ));

  Future<int> stichwort(String text, {int position = 1}) =>
      db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: position,
            stichwort: text,
            kategorie: 'Sonstiges',
            ziel: const Value('Haushaltsbuch'),
          ));

  // -------------------------------------------------------------------------
  // Daten lesen
  // -------------------------------------------------------------------------

  Future<List<BuchungZeile>> buchungen() =>
      (db.select(db.buchungen)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

  Future<BuchungZeile> lies(int id) =>
      (db.select(db.buchungen)..where((b) => b.id.equals(id))).getSingle();

  Future<List<ImportZeile>> zeilen() =>
      (db.select(db.importzeilen)..orderBy([(z) => OrderingTerm(expression: z.id)])).get();

  Future<List<ImportverlaufZeile>> verlauf() =>
      (db.select(db.importverlauf)..orderBy([(v) => OrderingTerm(expression: v.id)])).get();

  Future<List<StichwortZeile>> stichworte() => (db.select(db.stichworte)
        ..orderBy([
          (s) => OrderingTerm(expression: s.position),
          (s) => OrderingTerm(expression: s.id),
        ]))
      .get();

  Future<List<String>> stichworttexte() async => [for (final s in await stichworte()) s.stichwort];

  // -------------------------------------------------------------------------
  // Wahl bauen
  // -------------------------------------------------------------------------

  Uebernahme umbuchung(int importId, String text, double betrag,
          {required int konto, required int gegenkonto, bool zugang = false}) =>
      (
        importId: importId,
        zahlung: null,
        buchung: BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 16),
          beschreibung: text,
          kategorie: buchungskategorieUmbuchung,
          typ: zugang ? buchungstypUmbuchungZugang : buchungstypUmbuchungAbgang,
          betrag: betrag,
          kontoId: Value(konto),
          gegenkontoId: Value(gegenkonto),
        ),
      );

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

  Bewegungsaenderung buchen(int importId) =>
      aenderung(Knotenart.zeile, importId, Aenderungsart.zeileBuchen);

  Stichwortaenderung neuesStichwort(String text,
          {int? ersetztId,
          int? vorId,
          String kategorie = buchungskategorieUmbuchung,
          int? gegenkonto,
          bool nurText = true,
          bool keinUebertrag = false}) =>
      (
        ersetztId: ersetztId,
        vorId: vorId,
        stichwort: text,
        kategorie: kategorie,
        ziel: Importziel.haushaltsbuch,
        vertrag: null,
        gegenkontoId: gegenkonto,
        nurText: nurText,
        keinUebertrag: keinUebertrag,
        zuordnungVonId: null,
      );

  Kaestchenangebot stichwortKaestchen(Stichwortaenderung s,
          {Kaestchenart art = Kaestchenart.neuesStichwortAbgang}) =>
      Kaestchenangebot(
        art: s.ersetztId == null ? art : Kaestchenart.stichwortWirdUmbuchung,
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

  Uebertragsschritt schritt(
    List<Bewegungsaenderung> aenderungen, {
    Map<int, Uebernahme> buchen = const {},
    Kaestchenwahl kaestchen = keineKaestchen,
  }) =>
      (aenderungen: aenderungen, buchen: buchen, kaestchen: kaestchen);

  /// Lässt jedes Einfügen in die Buchungen mit dieser Beschreibung scheitern.
  Future<void> einfuegenScheitertBei(String beschreibung) => db.customStatement(
      "CREATE TRIGGER testfehler BEFORE INSERT ON buchungen WHEN NEW.beschreibung = "
      "'$beschreibung' BEGIN SELECT RAISE(ABORT, 'Testfehler'); END");

  // -------------------------------------------------------------------------
  // Fälle
  // -------------------------------------------------------------------------

  group('Stichwort speichern', () {
    test('schreibt Gegenkonto und beide Merkmale, ausgeschaltet als NULL – auch beim Ändern',
        () async {
      await repo.stichwortSpeichern(
        stichwort: 'Sparplan Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        ziel: 'Haushaltsbuch',
        gegenkontoId: tagesgeld,
        nurText: true,
      );
      final neu = (await stichworte()).single;
      expect((neu.gegenkontoId, neu.nurText, neu.keinUebertrag), (tagesgeld, true, null));

      await repo.stichwortSpeichern(
        id: neu.id,
        stichwort: 'Sparplan Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        ziel: 'Haushaltsbuch',
        keinUebertrag: true,
      );
      final geaendert = (await stichworte()).single;
      expect((geaendert.gegenkontoId, geaendert.nurText, geaendert.keinUebertrag),
          (null, null, true));

      await repo.stichwortSpeichern(
          id: neu.id, stichwort: 'Sparplan', kategorie: 'Sonstiges', ziel: 'Haushaltsbuch');
      final leer = (await stichworte()).single;
      expect((leer.gegenkontoId, leer.nurText, leer.keinUebertrag), (null, null, null));
    });
  });

  group('Zeile speichern', () {
    test('schreibt erst die Zeile, dann die Kästchen, zuletzt das gemerkte Stichwort an '
        'Position 1', () async {
      await stichwort('Miete Wohnung');
      final id = await zeile('Dauerauftrag Sparplan 4711', -300);

      await repo.zeileSpeichern(
        id,
        ImportzeilenCompanion(
          kategorieManuell: const Value(buchungskategorieUmbuchung),
          gegenkontoManuell: Value(tagesgeld),
        ),
        kaestchen: [
          stichwortKaestchen(neuesStichwort('Dauerauftrag Sparplan', gegenkonto: tagesgeld)),
        ],
        gemerkt: (
          stichwort: 'Sparplan',
          kategorie: buchungskategorieUmbuchung,
          ziel: 'Haushaltsbuch',
          zahlungsart: null,
          zuordnung: null,
          gegenkontoId: tagesgeld,
        ),
      );

      final z = (await zeilen()).single;
      expect((z.kategorieManuell, z.gegenkontoManuell), (buchungskategorieUmbuchung, tagesgeld));
      expect(await stichworttexte(), ['Sparplan', 'Dauerauftrag Sparplan', 'Miete Wohnung']);
      final gemerkt = (await stichworte()).first;
      expect(
        (gemerkt.position, gemerkt.gegenkontoId, gemerkt.nurText, gemerkt.keinUebertrag),
        (1, tagesgeld, null, null),
      );
    });

    test('ein gemerktes Stichwort mit dem Text eines neuen Kästchens entsteht nur einmal',
        () async {
      final id = await zeile('Dauerauftrag Sparplan 4711', -300);

      await repo.zeileSpeichern(
        id,
        const ImportzeilenCompanion(kategorieManuell: Value(buchungskategorieUmbuchung)),
        kaestchen: [
          stichwortKaestchen(neuesStichwort('Dauerauftrag Sparplan', gegenkonto: tagesgeld)),
        ],
        gemerkt: (
          stichwort: ' dauerauftrag SPARPLAN ',
          kategorie: buchungskategorieUmbuchung,
          ziel: 'Haushaltsbuch',
          zahlungsart: null,
          zuordnung: null,
          gegenkontoId: tagesgeld,
        ),
      );

      expect(await stichworttexte(), ['Dauerauftrag Sparplan']);
    });

    test('ein ersetztes Stichwort im Kästchen hält das gemerkte nicht auf', () async {
      final alt = await stichwort('Sparplan alt');
      final id = await zeile('Sparplan neu', -300);

      await repo.zeileSpeichern(
        id,
        const ImportzeilenCompanion(kategorieManuell: Value(buchungskategorieUmbuchung)),
        kaestchen: [
          stichwortKaestchen(neuesStichwort('Sparplan neu', ersetztId: alt, gegenkonto: tagesgeld)),
        ],
        gemerkt: (
          stichwort: 'Sparplan neu',
          kategorie: buchungskategorieUmbuchung,
          ziel: 'Haushaltsbuch',
          zahlungsart: null,
          zuordnung: null,
          gegenkontoId: tagesgeld,
        ),
      );

      expect(await stichworttexte(), ['Sparplan neu', 'Sparplan neu']);
    });

    test('ohne Zeile wirft es und schreibt weder Kästchen noch Stichwort', () async {
      await vertrag('Bausparvertrag');
      await expectLater(
        repo.zeileSpeichern(
          999,
          const ImportzeilenCompanion(kategorieManuell: Value('Sonstiges')),
          kaestchen: [
            stichwortKaestchen(neuesStichwort('Sparplan', gegenkonto: tagesgeld)),
            vertragKaestchen('Bausparvertrag', tagesgeld),
          ],
          gemerkt: (
            stichwort: 'Gemerkt',
            kategorie: 'Sonstiges',
            ziel: 'Haushaltsbuch',
            zahlungsart: null,
            zuordnung: null,
            gegenkontoId: null,
          ),
        ),
        throwsA(isA<ImportzeileFehlt>()),
      );

      expect(await stichworte(), isEmpty);
      final v = await (db.select(db.vertraege)).getSingle();
      expect(v.zielkontoId, isNull);
    });
  });

  group('Übertrag schreiben', () {
    test('zwei offene Zeilen umschichten: zwei Umbuchungen mit Gegenkonto, zweimal übernommen, '
        'die Zeilen sind fort', () async {
      final abgang = await zeile('Übertrag Tagesgeld', -300);
      final zugang = await zeile('Gutschrift Giro', 300, konto: tagesgeld);

      await repo.uebertragSchreiben(
        schritt([buchen(abgang), buchen(zugang)], buchen: {
          abgang: umbuchung(abgang, 'Übertrag Tagesgeld', 300, konto: giro, gegenkonto: tagesgeld),
          zugang: umbuchung(zugang, 'Gutschrift Giro', 300,
              konto: tagesgeld, gegenkonto: giro, zugang: true),
        }),
        verarbeitetAm: am,
      );

      final liste = await buchungen();
      expect(
        [for (final b in liste) (b.kontoId, b.typ, b.kategorie, b.gegenkontoId, b.betrag)],
        [
          (giro, buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, tagesgeld, 300.0),
          (tagesgeld, buchungstypUmbuchungZugang, buchungskategorieUmbuchung, giro, 300.0),
        ],
      );
      final v = await verlauf();
      expect([for (final e in v) (e.status, e.buchungId, e.kontoId, e.verarbeitetAm)], [
        (verlaufUebernommen, liste[0].id, giro, am),
        (verlaufUebernommen, liste[1].id, tagesgeld, am),
      ]);
      expect(await zeilen(), isEmpty);
    });

    test('Sparrate an einer gebuchten Ausgabe: nur ihr Gegenkonto ändert sich, die Zeile wird '
        'Umbuchung (Zugang)', () async {
      final ausgabe = await buchung('Sparrate Dezember');
      final zugang = await zeile('Gutschrift Sparrate', 50, konto: tagesgeld);

      await repo.uebertragSchreiben(
        schritt([
          aenderung(Knotenart.buchung, ausgabe, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld),
          buchen(zugang),
        ], buchen: {
          zugang: umbuchung(zugang, 'Gutschrift Sparrate', 50,
              konto: tagesgeld, gegenkonto: giro, zugang: true),
        }),
        verarbeitetAm: am,
      );

      final a = await lies(ausgabe);
      expect(
        (a.typ, a.kategorie, a.gegenkontoId, a.vorherTyp, a.vorherKategorie),
        (buchungstypAusgabe, 'Sparen & Vorsorge', tagesgeld, null, null),
      );
      final neu = (await buchungen()).last;
      expect(
          (neu.kontoId, neu.typ, neu.gegenkontoId), (tagesgeld, buchungstypUmbuchungZugang, giro));
      expect(await zeilen(), isEmpty);
    });

    test('Umschichten an einer gebuchten Ausgabe merkt Typ und Kategorie von vorher; ein zweites '
        'Umschichten lässt sie stehen', () async {
      final ausgabe = await buchung('Sparrate Dezember');
      final zugang = await zeile('Gutschrift Sparrate', 50, konto: tagesgeld);

      Bewegungsaenderung umstellen(int gegenkonto) => aenderung(
            Knotenart.buchung,
            ausgabe,
            Aenderungsart.umstellen,
            typ: buchungstypUmbuchungAbgang,
            kategorie: buchungskategorieUmbuchung,
            gegenkonto: gegenkonto,
            vorherSchreiben: true,
          );

      await repo.uebertragSchreiben(
        schritt([umstellen(tagesgeld), buchen(zugang)], buchen: {
          zugang: umbuchung(zugang, 'Gutschrift Sparrate', 50,
              konto: tagesgeld, gegenkonto: giro, zugang: true),
        }),
        verarbeitetAm: am,
      );
      var a = await lies(ausgabe);
      expect(
        (a.typ, a.kategorie, a.gegenkontoId, a.vorherTyp, a.vorherKategorie),
        (
          buchungstypUmbuchungAbgang,
          buchungskategorieUmbuchung,
          tagesgeld,
          buchungstypAusgabe,
          'Sparen & Vorsorge'
        ),
      );

      await repo.uebertragSchreiben(schritt([umstellen(visa)]), verarbeitetAm: am);
      a = await lies(ausgabe);
      expect(
        (a.gegenkontoId, a.vorherTyp, a.vorherKategorie),
        (visa, buchungstypAusgabe, 'Sparen & Vorsorge'),
      );
    });

    test('Umschichten an einer gebuchten Umbuchung schreibt nichts nach vorher', () async {
      final umbuchungId = await buchung('Übertrag Tagesgeld',
          typ: buchungstypUmbuchungAbgang, kategorie: buchungskategorieUmbuchung);

      await repo.uebertragSchreiben(
        schritt([
          aenderung(Knotenart.buchung, umbuchungId, Aenderungsart.umstellen,
              typ: buchungstypUmbuchungAbgang,
              kategorie: buchungskategorieUmbuchung,
              gegenkonto: tagesgeld),
        ]),
        verarbeitetAm: am,
      );

      final b = await lies(umbuchungId);
      expect((b.typ, b.gegenkontoId, b.vorherTyp, b.vorherKategorie),
          (buchungstypUmbuchungAbgang, tagesgeld, null, null));
    });

    test('Umschichten an einer gebuchten Zahlung: aus ihr wird eine Umbuchung (Abgang), der '
        'Verlauf zeigt auf die Buchung', () async {
      await vertrag('Bausparvertrag');
      final z = await zahlung('Bausparrate Dezember');
      await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
            kontoId: giro,
            buchungstag: DateTime.utc(2026, 11, 5),
            verwendungszweck: 'Bausparrate Dezember',
            betrag: -100,
            status: verlaufUebernommen,
            zahlungId: Value(z),
            verarbeitetAm: DateTime.utc(2026, 11, 20),
          ));
      final zugang = await zeile('Gutschrift Bausparen', 100, konto: tagesgeld);

      await repo.uebertragSchreiben(
        schritt([
          aenderung(Knotenart.zahlung, z, Aenderungsart.zahlungZuUmbuchung, gegenkonto: tagesgeld),
          buchen(zugang),
        ], buchen: {
          zugang: umbuchung(zugang, 'Gutschrift Bausparen', 100,
              konto: tagesgeld, gegenkonto: giro, zugang: true),
        }),
        verarbeitetAm: am,
      );

      expect(await db.select(db.zahlungen).get(), isEmpty);
      final liste = await buchungen();
      final aus = liste.firstWhere((b) => b.typ == buchungstypUmbuchungAbgang);
      expect(
        (aus.kontoId, aus.datum, aus.betrag, aus.beschreibung, aus.kategorie, aus.gegenkontoId),
        (
          giro,
          DateTime.utc(2026, 11, 5),
          100.0,
          'Bausparrate Dezember',
          buchungskategorieUmbuchung,
          tagesgeld
        ),
      );
      final alt = (await verlauf()).first;
      expect((alt.buchungId, alt.zahlungId), (aus.id, null));
    });

    test('kein Übertrag: die Zeile merkt sich nur „kein Gegenkonto“ und bleibt in der Liste',
        () async {
      final id = await zeile('Gutschrift Zinsen', 1.25, konto: tagesgeld);

      await repo.uebertragSchreiben(
        schritt([aenderung(Knotenart.zeile, id, Aenderungsart.zeileKeinUebertrag)]),
        verarbeitetAm: am,
      );

      final z = (await zeilen()).single;
      expect((z.id, z.gegenkontoManuell, z.kategorieManuell), (id, gegenkontoKeines, ''));
      expect(await buchungen(), isEmpty);
      expect(await verlauf(), isEmpty);
    });

    test('Kästchen: ersetzt, neu und Zielkonto eines Vertrags', () async {
      final alt = await stichwort('Visa Abrechnung');
      await vertrag('Bausparvertrag');
      final abgang = await zeile('Visa Abrechnung 11/2026', -120);

      await repo.uebertragSchreiben(
        schritt([buchen(abgang)], buchen: {
          abgang: umbuchung(abgang, 'Visa Abrechnung 11/2026', 120, konto: giro, gegenkonto: visa),
        }, kaestchen: [
          stichwortKaestchen(neuesStichwort('Visa Abrechnung',
              ersetztId: alt, gegenkonto: visa, nurText: false, keinUebertrag: true)),
          stichwortKaestchen(neuesStichwort('Kartenzahlung Ausgleich', gegenkonto: giro),
              art: Kaestchenart.neuesStichwortZugang),
          vertragKaestchen('Bausparvertrag', tagesgeld),
        ]),
        verarbeitetAm: am,
      );

      final liste = await stichworte();
      expect(
        [
          for (final s in liste)
            (s.stichwort, s.position, s.kategorie, s.gegenkontoId, s.nurText, s.keinUebertrag)
        ],
        [
          ('Kartenzahlung Ausgleich', 1, buchungskategorieUmbuchung, giro, true, null),
          ('Visa Abrechnung', 2, buchungskategorieUmbuchung, visa, null, true),
        ],
      );
      expect(liste[1].id, alt);
      final v = await (db.select(db.vertraege)).getSingle();
      expect(v.zielkontoId, tagesgeld);
    });

    test('Kästchen mit einem Vertrag, den es nicht gibt, wirft und schreibt nichts', () async {
      final ausgabe = await buchung('Sparrate Dezember');
      final abgang = await zeile('Übertrag Tagesgeld', -300);

      await expectLater(
        repo.uebertragSchreiben(
          schritt([
            aenderung(Knotenart.buchung, ausgabe, Aenderungsart.nurGegenkonto,
                gegenkonto: tagesgeld),
            buchen(abgang),
          ], buchen: {
            abgang: umbuchung(abgang, 'Übertrag Tagesgeld', 300,
                konto: giro, gegenkonto: tagesgeld),
          }, kaestchen: [
            stichwortKaestchen(neuesStichwort('Übertrag Tagesgeld', gegenkonto: tagesgeld)),
            vertragKaestchen('Vertrag gibt es nicht', tagesgeld),
          ]),
          verarbeitetAm: am,
        ),
        throwsA(isA<ZahlungszielFehlt>()),
      );

      expect((await lies(ausgabe)).gegenkontoId, isNull);
      expect(await buchungen(), hasLength(1));
      expect(await zeilen(), hasLength(1));
      expect(await verlauf(), isEmpty);
      expect(await stichworte(), isEmpty);
    });

    test('ein ersetztes Stichwort hinter dem, vor das es gehört, rückt direkt davor', () async {
      await stichwort('Miete Wohnung', position: 1);
      final vor = await stichwort('Visa', position: 2);
      await stichwort('Stromversorger', position: 3);
      await stichwort('Gehalt Muster', position: 4);
      final ersetzt = await stichwort('VISA Abrechnung 04', position: 5);

      await repo.uebertragSchreiben(
        schritt(const [], kaestchen: [
          stichwortKaestchen(neuesStichwort('VISA Abrechnung',
              ersetztId: ersetzt,
              vorId: vor,
              gegenkonto: visa,
              nurText: true,
              keinUebertrag: true)),
        ]),
        verarbeitetAm: am,
      );

      final liste = await stichworte();
      expect(await stichworttexte(),
          ['Miete Wohnung', 'VISA Abrechnung', 'Visa', 'Stromversorger', 'Gehalt Muster']);
      final s = liste[1];
      expect(
        (
          s.id,
          s.position,
          s.stichwort,
          s.kategorie,
          s.ziel,
          s.zahlungsart,
          s.zuordnung,
          s.gegenkontoId,
          s.nurText,
          s.keinUebertrag
        ),
        (
          ersetzt,
          2,
          'VISA Abrechnung',
          buchungskategorieUmbuchung,
          'Haushaltsbuch',
          null,
          null,
          visa,
          true,
          true
        ),
      );
      expect((liste[2].id, liste[2].position), (vor, 3));
    });

    test('zwei neue Stichwörter aus einer Wahl im Sammeldialog: das der Abgangsseite steht vorn',
        () async {
      await stichwort('Miete Wohnung');
      final abgang = await zeile('Übertrag Tagesgeld', -300);
      final zugang = await zeile('Gutschrift Giro', 300, konto: tagesgeld);

      await repo.uebertragSchreiben(
        schritt([buchen(abgang), buchen(zugang)], buchen: {
          abgang: umbuchung(abgang, 'Übertrag Tagesgeld', 300, konto: giro, gegenkonto: tagesgeld),
          zugang: umbuchung(zugang, 'Gutschrift Giro', 300,
              konto: tagesgeld, gegenkonto: giro, zugang: true),
        }, kaestchen: [
          stichwortKaestchen(neuesStichwort('Gutschrift Giro', gegenkonto: giro),
              art: Kaestchenart.neuesStichwortZugang),
          stichwortKaestchen(neuesStichwort('Übertrag Tagesgeld', gegenkonto: tagesgeld)),
        ]),
        verarbeitetAm: am,
      );

      expect(await stichworttexte(), ['Übertrag Tagesgeld', 'Gutschrift Giro', 'Miete Wohnung']);
    });

    test('vor dem ersten Schreiben: fehlende Buchung, fehlende Zeile und fehlender Eintrag zum '
        'Buchen werfen, ohne etwas zu schreiben', () async {
      final ausgabe = await buchung('Sparrate Dezember');
      final abgang = await zeile('Übertrag Tagesgeld', -300);
      final weg = await buchung('Gelöscht');
      await (db.delete(db.buchungen)..where((b) => b.id.equals(weg))).go();
      final gegenkonto =
          aenderung(Knotenart.buchung, ausgabe, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld);

      await expectLater(
        repo.uebertragSchreiben(
          schritt([
            gegenkonto,
            aenderung(Knotenart.buchung, weg, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld),
          ]),
          verarbeitetAm: am,
        ),
        throwsA(isA<BewegungFehlt>()
            .having((e) => e.knoten, 'knoten', (art: Knotenart.buchung, id: weg))),
      );
      await expectLater(
        repo.uebertragSchreiben(
          schritt([gegenkonto, aenderung(Knotenart.zeile, 999, Aenderungsart.zeileKeinUebertrag)]),
          verarbeitetAm: am,
        ),
        throwsA(isA<ImportzeileFehlt>()),
      );
      await expectLater(
        repo.uebertragSchreiben(schritt([gegenkonto, buchen(abgang)]), verarbeitetAm: am),
        throwsArgumentError,
      );

      expect((await lies(ausgabe)).gegenkontoId, isNull);
      expect(await zeilen(), hasLength(1));
      expect(await verlauf(), isEmpty);
    });

    test('scheitert ein Schritt mittendrin, bleibt nichts stehen', () async {
      await stichwort('Miete Wohnung');
      final ausgabe = await buchung('Sparrate Dezember');
      final abgang = await zeile('Übertrag Tagesgeld', -300);
      final zugang = await zeile('Gutschrift Giro', 300, konto: tagesgeld);
      await einfuegenScheitertBei('Gutschrift Giro');

      await expectLater(
        repo.uebertragSchreiben(
          schritt([
            aenderung(Knotenart.buchung, ausgabe, Aenderungsart.umstellen,
                typ: buchungstypUmbuchungAbgang,
                kategorie: buchungskategorieUmbuchung,
                gegenkonto: tagesgeld,
                vorherSchreiben: true),
            buchen(abgang),
            buchen(zugang),
          ], buchen: {
            abgang: umbuchung(abgang, 'Übertrag Tagesgeld', 300,
                konto: giro, gegenkonto: tagesgeld),
            zugang: umbuchung(zugang, 'Gutschrift Giro', 300,
                konto: tagesgeld, gegenkonto: giro, zugang: true),
          }, kaestchen: [
            stichwortKaestchen(neuesStichwort('Übertrag Tagesgeld', gegenkonto: tagesgeld)),
          ]),
          verarbeitetAm: am,
        ),
        throwsA(isA<SqliteException>()),
      );

      final a = await lies(ausgabe);
      expect((a.typ, a.gegenkontoId, a.vorherTyp), (buchungstypAusgabe, null, null));
      expect(await buchungen(), hasLength(1));
      expect(await zeilen(), hasLength(2));
      expect(await verlauf(), isEmpty);
      expect(await stichworttexte(), ['Miete Wohnung']);
    });
  });

  group('zwei neue Stichwörter im Zeilendialog', () {
    test('das der Abgangsseite steht vorn, auch wenn das der Zugangsseite zuerst kommt',
        () async {
      await stichwort('Miete Wohnung');
      final zugang = await zeile('Gutschrift Giro', 300, konto: tagesgeld);

      await repo.zeileSpeichern(
        zugang,
        ImportzeilenCompanion(
          kategorieManuell: const Value(buchungskategorieUmbuchung),
          gegenkontoManuell: const Value(giro),
        ),
        kaestchen: [
          stichwortKaestchen(neuesStichwort('Gutschrift Giro', gegenkonto: giro),
              art: Kaestchenart.neuesStichwortZugang),
          stichwortKaestchen(neuesStichwort('Übertrag Tagesgeld', gegenkonto: tagesgeld)),
        ],
      );

      expect(await stichworttexte(), ['Übertrag Tagesgeld', 'Gutschrift Giro', 'Miete Wohnung']);
    });
  });

  group('Übernehmen mit Gegenkonten', () {
    test('bucht wie Übernehmen und gibt der gebuchten anderen Seite ihr Gegenkonto; gelöschte '
        'und schon verbundene bleiben unberührt', () async {
      final zugang = await zeile('Gutschrift Sparrate', 50, konto: tagesgeld);
      final offen = await buchung('Sparrate Dezember');
      final verbunden = await buchung('Sparrate November', gegenkonto: visa);
      final weg = await buchung('Sparrate Oktober');
      await (db.delete(db.buchungen)..where((b) => b.id.equals(weg))).go();

      await repo.uebernehmenMitGegenkonten(
        [
          umbuchung(zugang, 'Gutschrift Sparrate', 50,
              konto: tagesgeld, gegenkonto: giro, zugang: true),
        ],
        [
          for (final id in [offen, verbunden, weg])
            aenderung(Knotenart.buchung, id, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld),
        ],
        verarbeitetAm: am,
      );

      expect((await lies(offen)).gegenkontoId, tagesgeld);
      expect((await lies(verbunden)).gegenkontoId, visa);
      final liste = await buchungen();
      expect(liste, hasLength(3));
      final neu = liste.last;
      expect(
          (neu.kontoId, neu.typ, neu.gegenkontoId), (tagesgeld, buchungstypUmbuchungZugang, giro));
      final v = (await verlauf()).single;
      expect((v.status, v.buchungId), (verlaufUebernommen, neu.id));
      expect(await zeilen(), isEmpty);
    });

    test('fehlt eine Zeile, schreibt es nichts', () async {
      final zugang = await zeile('Gutschrift Sparrate', 50, konto: tagesgeld);
      final offen = await buchung('Sparrate Dezember');

      await expectLater(
        repo.uebernehmenMitGegenkonten(
          [
            umbuchung(zugang, 'Gutschrift Sparrate', 50,
                konto: tagesgeld, gegenkonto: giro, zugang: true),
            umbuchung(999, 'Gibt es nicht', 50, konto: tagesgeld, gegenkonto: giro, zugang: true),
          ],
          [aenderung(Knotenart.buchung, offen, Aenderungsart.nurGegenkonto, gegenkonto: tagesgeld)],
          verarbeitetAm: am,
        ),
        throwsA(isA<ImportzeileFehlt>()),
      );

      expect((await lies(offen)).gegenkontoId, isNull);
      expect(await buchungen(), hasLength(1));
      expect(await zeilen(), hasLength(1));
      expect(await verlauf(), isEmpty);
    });
  });

  group('gleichen Umsatz umhängen', () {
    test('eine Buchung bekommt Konto und Tag der Zeile, sonst nichts; die Zeile ist erledigt',
        () async {
      final eintrag = await buchung('Wochenmarkt Musterstadt',
          kategorie: 'Lebensmittel', betrag: 25.5, konto: visa, datum: DateTime.utc(2026, 11, 3));
      final id = await zeile('Wochenmarkt Musterstadt 0311', -25.5, tag: DateTime.utc(2026, 11, 4));

      await repo.gleichenUmsatzUmhaengen(
          importId: id, eintrag: (art: Knotenart.buchung, id: eintrag), verarbeitetAm: am);

      final b = await lies(eintrag);
      expect(
        (b.kontoId, b.datum, b.beschreibung, b.kategorie, b.typ, b.betrag, b.gegenkontoId),
        (giro, DateTime.utc(2026, 11, 4), 'Wochenmarkt Musterstadt', 'Lebensmittel',
            buchungstypAusgabe, 25.5, null),
      );
      final v = (await verlauf()).single;
      expect(
        (v.status, v.buchungId, v.zahlungId, v.kontoId, v.verwendungszweck),
        (verlaufErledigt, eintrag, null, giro, 'Wochenmarkt Musterstadt 0311'),
      );
      expect(await zeilen(), isEmpty);
    });

    test('eine Zahlung bekommt Konto und Tag der Zeile', () async {
      await vertrag('Bausparvertrag');
      final eintrag = await zahlung('Bausparrate November', konto: visa);
      final id =
          await zeile('Bausparrate November', -100,
              konto: tagesgeld, tag: DateTime.utc(2026, 11, 6));

      await repo.gleichenUmsatzUmhaengen(
          importId: id, eintrag: (art: Knotenart.zahlung, id: eintrag), verarbeitetAm: am);

      final z = await (db.select(db.zahlungen)..where((z) => z.id.equals(eintrag))).getSingle();
      expect((z.kontoId, z.datum, z.notiz, z.betrag),
          (tagesgeld, DateTime.utc(2026, 11, 6), 'Bausparrate November', 100.0));
      final v = (await verlauf()).single;
      expect((v.status, v.buchungId, v.zahlungId, v.kontoId),
          (verlaufErledigt, null, eintrag, tagesgeld));
      expect(await zeilen(), isEmpty);
    });

    test('fehlt der Eintrag, wirft es und schreibt nichts; eine Zeile ist kein Eintrag', () async {
      final weg = await buchung('Gelöscht');
      await (db.delete(db.buchungen)..where((b) => b.id.equals(weg))).go();
      final id = await zeile('Wochenmarkt Musterstadt', -25.5);

      await expectLater(
        repo.gleichenUmsatzUmhaengen(
            importId: id, eintrag: (art: Knotenart.buchung, id: weg), verarbeitetAm: am),
        throwsA(isA<BewegungFehlt>()),
      );
      await expectLater(
        repo.gleichenUmsatzUmhaengen(
            importId: id, eintrag: (art: Knotenart.zahlung, id: 999), verarbeitetAm: am),
        throwsA(isA<BewegungFehlt>()),
      );
      await expectLater(
        repo.gleichenUmsatzUmhaengen(
            importId: id, eintrag: (art: Knotenart.zeile, id: id), verarbeitetAm: am),
        throwsArgumentError,
      );

      expect(await zeilen(), hasLength(1));
      expect(await verlauf(), isEmpty);
    });
  });

  test('die Meldung zum fehlenden Umsatz nennt das andere Konto', () {
    expect(const BewegungFehlt((art: Knotenart.buchung, id: 1)).toString(),
        'Ein Umsatz auf dem anderen Konto ist inzwischen geändert oder gelöscht.');
  });

  group('Steuerbeleg zu einer gebuchten Bewegung', () {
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

    test('ein Übertrag löst ihn an Zahlung und Buchung, die zur Umbuchung werden', () async {
      await vertrag('Bausparvertrag');
      final z = await zahlung('Bausparrate Dezember');
      final b = await buchung('Visa Ausgleich');
      final nurGegenkonto = await buchung('Sparrate');
      final zahlungsbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: z);
      final buchungsbeleg = await beleg(herkunft: belegherkunftBuchung, buchung: b);
      final bleibt = await beleg(herkunft: belegherkunftBuchung, buchung: nurGegenkonto);
      final vorher = await belege();

      await repo.uebertragSchreiben(
        schritt([
          aenderung(Knotenart.zahlung, z, Aenderungsart.zahlungZuUmbuchung, gegenkonto: tagesgeld),
          aenderung(Knotenart.buchung, b, Aenderungsart.umstellen,
              typ: buchungstypUmbuchungAbgang,
              kategorie: buchungskategorieUmbuchung,
              gegenkonto: visa),
          aenderung(Knotenart.buchung, nurGegenkonto, Aenderungsart.nurGegenkonto,
              gegenkonto: tagesgeld),
        ]),
        verarbeitetAm: am,
      );

      expect(await db.select(db.zahlungen).get(), isEmpty);
      expect(await belege(), {
        zahlungsbeleg: geloest(vorher[zahlungsbeleg]!),
        buchungsbeleg: geloest(vorher[buchungsbeleg]!),
        bleibt: vorher[bleibt]!,
      });
    });

    test('scheitert der Übertrag an einer offenen Zeile, bleibt er verbunden', () async {
      await vertrag('Bausparvertrag');
      final z = await zahlung('Bausparrate Dezember');
      await beleg(herkunft: belegherkunftZahlung, zahlung: z);
      final offen = await zeile('Gutschrift Zinsen', 1.25, konto: tagesgeld);
      final vorher = await belege();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON importzeilen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.uebertragSchreiben(
          schritt([
            aenderung(Knotenart.zahlung, z, Aenderungsart.zahlungZuUmbuchung,
                gegenkonto: tagesgeld),
            aenderung(Knotenart.zeile, offen, Aenderungsart.zeileKeinUebertrag),
          ]),
          verarbeitetAm: am,
        ),
        throwsA(anything),
      );

      expect((await db.select(db.zahlungen).get()).map((x) => x.id), [z]);
      expect(await belege(), vorher);
    });

    test('ein umgehängter gleicher Umsatz behält ihn unverändert', () async {
      final b = await buchung('Maler', konto: visa);
      await beleg(herkunft: belegherkunftBuchung, buchung: b);
      final vorher = await belege();
      final offen = await zeile('Maler', -50);

      await repo.gleichenUmsatzUmhaengen(
          importId: offen, eintrag: (art: Knotenart.buchung, id: b), verarbeitetAm: am);

      expect((await lies(b)).kontoId, giro);
      expect(await belege(), vorher);
    });
  });
}
