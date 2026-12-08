// Zwei Regeln stehen je zweimal im Code: wann ein am Stichwort gemerkter
// Vertrag oder Kredit ins Leere zeigt („Daten prüfen“ und Kontoimport) und
// wann ein Eingang unter einer Kategorie, die nur in der Liste der Ausgaben
// steht, zu den Ausgaben zählt (Importregel und Kategoriepflege). Dieser Test
// prüft beide Stellen an denselben Fällen, damit sie nicht auseinanderlaufen –
// dazu „Zuordnung verwerfen“, das die Stichwortregel ein drittes Mal anwendet,
// den Befund „Einnahme unter einer Kategorie der Ausgaben“, der „Als Erstattung
// führen“ anbietet, und den Weg über die Kategorie eines Stichworts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/ui/haushaltsbuch/importregel.dart';
import 'package:flutter_test/flutter_test.dart';

/// Was „Daten prüfen“ zu einem Stichwort meldet: `null` heißt kein Befund.
typedef _Meldung = ({String bezug, bool? kredit});

/// Ein Fall der ersten Gruppe mit den Erwartungen beider Seiten.
typedef _Stichwortfall = ({
  int nummer,
  String name,
  String? zahlungsart,
  String? zuordnung,
  _Meldung? meldung,
  Stichwortmangel? mangel,
  ({String zahlungsart, String name})? ergebnis,
  ({bool kredit, String name})? gezaehlt,
});

/// Ein Fall der zweiten Gruppe.
typedef _Eingangsfall = ({
  double betrag,
  String kategorie,
  bool mitFesten,
  String? typ,
  bool ausgaben,
  bool einnahmen,
});

void main() {
  group('Stichwort zeigt ins Leere', () {
    late AppDatenbank db;

    setUp(() => db = AppDatenbank(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> vertrag(String name, {DateTime? endetAm}) =>
        db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: name,
              kategorie: 'Energie',
              betrag: 49,
              intervall: 'monatlich',
              endetAm: Value(endetAm),
            ));

    Future<void> kredit(String name) => db.into(db.kredite).insert(KrediteCompanion.insert(
          name: name,
          kreditsumme: 18000,
          zinssatz: 0.049,
          laufzeitMonate: 60,
          ersteRate: DateTime.utc(2024, 4, 15),
        ));

    const faelle = <_Stichwortfall>[
      (
        nummer: 1,
        name: 'ohne Art und ohne Zuordnung ist nichts gemerkt',
        zahlungsart: null,
        zuordnung: null,
        meldung: null,
        mangel: null,
        ergebnis: null,
        gezaehlt: null,
      ),
      (
        nummer: 2,
        name: 'Vertrag mit leerer Zuordnung heißt automatisch',
        zahlungsart: zahlungsartVertrag,
        zuordnung: '',
        meldung: null,
        mangel: null,
        ergebnis: null,
        gezaehlt: null,
      ),
      (
        nummer: 3,
        name: 'Vertrag auf einen laufenden Vertrag gilt',
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'X',
        meldung: null,
        mangel: null,
        ergebnis: (zahlungsart: zahlungsartVertrag, name: 'X'),
        gezaehlt: (kredit: false, name: 'X'),
      ),
      (
        nummer: 4,
        name: 'Kreditrate auf einen bestehenden Kredit gilt',
        zahlungsart: zahlungsartKreditrate,
        zuordnung: 'X',
        meldung: null,
        mangel: null,
        ergebnis: (zahlungsart: zahlungsartKreditrate, name: 'X'),
        gezaehlt: (kredit: true, name: 'X'),
      ),
      (
        nummer: 5,
        name: 'Vertrag auf einen Namen, den nur ein Kredit trägt',
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Y',
        meldung: (bezug: 'Y', kredit: false),
        mangel: Stichwortmangel.fehlt,
        ergebnis: null,
        gezaehlt: (kredit: false, name: 'Y'),
      ),
      (
        nummer: 6,
        name: 'Kreditrate auf einen Namen, den nur ein beendeter Vertrag trägt',
        zahlungsart: zahlungsartKreditrate,
        zuordnung: 'Alt',
        meldung: (bezug: 'Alt', kredit: true),
        mangel: Stichwortmangel.fehlt,
        ergebnis: null,
        gezaehlt: (kredit: true, name: 'Alt'),
      ),
      (
        nummer: 7,
        name: 'Zuordnung ohne Art zeigt ins Leere',
        zahlungsart: null,
        zuordnung: 'X',
        meldung: (bezug: 'X', kredit: null),
        mangel: Stichwortmangel.fehlt,
        ergebnis: null,
        gezaehlt: null,
      ),
      (
        nummer: 8,
        name: 'Sondertilgung am Stichwort zeigt ins Leere',
        zahlungsart: zahlungsartSondertilgung,
        zuordnung: 'X',
        meldung: (bezug: 'X', kredit: null),
        mangel: Stichwortmangel.fehlt,
        ergebnis: null,
        gezaehlt: null,
      ),
      (
        nummer: 9,
        name: 'Vertrag auf einen beendeten Vertrag ist kein Befund, gilt aber nicht',
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Alt',
        meldung: null,
        mangel: Stichwortmangel.beendet,
        ergebnis: null,
        gezaehlt: (kredit: false, name: 'Alt'),
      ),
    ];

    for (final f in faelle) {
      test('Fall ${f.nummer}: ${f.name}', () async {
        await vertrag('X');
        await vertrag('Alt', endetAm: DateTime.utc(2026, 9, 30));
        await kredit('X');
        await kredit('Y');
        final stichwort = 'Nahtfall${f.nummer}';
        final id = await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 100,
              stichwort: stichwort,
              kategorie: 'Sonstiges',
              ziel: const Value('Zahlungen'),
              zahlungsart: Value(f.zahlungsart),
              zuordnung: Value(f.zuordnung),
            ));

        // Seite „Daten prüfen“: nur Befunde dieser Art zählen.
        final befunde = [
          for (final b in await DatenpruefungRepository(db).pruefe())
            if (b.art == Befundart.stichwortOhneZiel) b,
        ];
        if (f.meldung case final m?) {
          expect(befunde, hasLength(1));
          final befund = befunde.single;
          expect((befund.bezug, befund.kredit), (m.bezug, m.kredit));
          expect(
            [for (final z in befund.zeilen) (z.tabelle, z.kennung)],
            [(Prueftabelle.stichworte, '$id')],
          );
        } else {
          expect(befunde, isEmpty);
        }

        // Seite Kontoimport: dieselbe Zeile, wie sie der Import liest.
        final stichworte = await (db.select(db.stichworte)
              ..orderBy([
                (s) => OrderingTerm(expression: s.position),
                (s) => OrderingTerm(expression: s.id),
              ]))
            .get();
        final umsatz = Umsatz(
          buchungstag: DateTime.utc(2026, 12, 1),
          text: 'Lastschrift $stichwort',
          betrag: -49,
        );
        final passend = passendesStichwort(umsatz.text, stichworte);
        expect(passend?.id, id);
        final ziele = [
          for (final v in await db.select(db.vertraege).get())
            Zahlungsziel(
              name: v.name,
              anbieter: v.anbieter,
              kredit: false,
              endetAm: v.endetAm,
              nummer: v.vertragsnummer,
            ),
          for (final k in await db.select(db.kredite).get())
            Zahlungsziel(name: k.name, anbieter: k.bank, kredit: true),
        ];
        final ergebnis = zahlungszuordnung(
          umsatz: umsatz,
          stichwort: passend,
          ziel: Importziel.zahlungen,
          handwahlZahlungsart: '',
          handwahlName: '',
          ziele: ziele,
        );
        expect(ergebnis.mangel, f.mangel);
        expect(ergebnis.zuordnung, f.ergebnis);
        expect(
          ergebnis.herkunft,
          f.ergebnis == null ? null : Zuordnungsherkunft.stichwort,
        );

        final repo = KontoimportRepository(db);
        for (final kredit in [false, true]) {
          for (final name in ['X', 'Y', 'Alt']) {
            final erwartet = f.gezaehlt == (kredit: kredit, name: name) ? 1 : 0;
            expect(
              await repo.stichwoerterAuf(kredit: kredit, name: name),
              erwartet,
              reason: 'kredit: $kredit, name: $name',
            );
          }
        }
      });
    }

    for (final f in faelle) {
      test('Fall ${f.nummer}: „Zuordnung verwerfen“ leert genau, was „Daten prüfen“ meldet',
          () async {
        await vertrag('X');
        await vertrag('Alt', endetAm: DateTime.utc(2026, 9, 30));
        await kredit('X');
        await kredit('Y');
        final id = await db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 100,
              stichwort: 'Nahtfall${f.nummer}',
              kategorie: 'Sonstiges',
              ziel: const Value('Zahlungen'),
              zahlungsart: Value(f.zahlungsart),
              zuordnung: Value(f.zuordnung),
            ));

        final geleert = await DatenpruefungRepository(db).stichwortzuordnungVerwerfen([id]);
        final zeile =
            await (db.select(db.stichworte)..where((s) => s.id.equals(id))).getSingle();
        if (f.meldung != null) {
          expect(geleert, 1);
          expect((zeile.zahlungsart, zeile.zuordnung), (null, null));
        } else {
          expect(geleert, 0);
          expect((zeile.zahlungsart, zeile.zuordnung), (f.zahlungsart, f.zuordnung));
        }
      });
    }
  });

  group('Eingang unter einer Kategorie der Ausgaben', () {
    const einnahmen = ['Gehalt', 'Sonstiges'];
    const ausgaben = ['Lebensmittel', 'Sonstiges'];
    const ausgabenMitFesten = [
      'Lebensmittel',
      'Sonstiges',
      buchungskategorieKreditraten,
      buchungskategorieUmbuchung,
    ];

    const faelle = <_Eingangsfall>[
      (
        betrag: -30,
        kategorie: 'Lebensmittel',
        mitFesten: false,
        typ: buchungstypAusgabe,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: -30,
        kategorie: 'Gehalt',
        mitFesten: false,
        typ: buchungstypAusgabe,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: -30,
        kategorie: 'Sonstiges',
        mitFesten: false,
        typ: buchungstypAusgabe,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: -30,
        kategorie: 'Nirgends',
        mitFesten: false,
        typ: buchungstypAusgabe,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: -30,
        kategorie: buchungskategorieKreditraten,
        mitFesten: false,
        typ: buchungstypAusgabe,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: -30,
        kategorie: buchungskategorieUmbuchung,
        mitFesten: false,
        typ: buchungstypUmbuchungAbgang,
        ausgaben: false,
        einnahmen: false,
      ),
      (
        betrag: 30,
        kategorie: 'Lebensmittel',
        mitFesten: false,
        typ: buchungstypErstattung,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: 30,
        kategorie: 'Gehalt',
        mitFesten: false,
        typ: buchungstypEinnahme,
        ausgaben: false,
        einnahmen: true,
      ),
      (
        betrag: 30,
        kategorie: 'Sonstiges',
        mitFesten: false,
        typ: buchungstypEinnahme,
        ausgaben: false,
        einnahmen: true,
      ),
      (
        betrag: 30,
        kategorie: 'Nirgends',
        mitFesten: false,
        typ: buchungstypEinnahme,
        ausgaben: false,
        einnahmen: true,
      ),
      (
        betrag: 30,
        kategorie: buchungskategorieKreditraten,
        mitFesten: false,
        typ: null,
        ausgaben: false,
        einnahmen: true,
      ),
      (
        betrag: 30,
        kategorie: buchungskategorieUmbuchung,
        mitFesten: false,
        typ: buchungstypUmbuchungZugang,
        ausgaben: false,
        einnahmen: false,
      ),
      (
        betrag: -30,
        kategorie: buchungskategorieKreditraten,
        mitFesten: true,
        typ: buchungstypAusgabe,
        ausgaben: true,
        einnahmen: false,
      ),
      (
        betrag: 30,
        kategorie: buchungskategorieKreditraten,
        mitFesten: true,
        typ: null,
        ausgaben: false,
        einnahmen: true,
      ),
      (
        betrag: -30,
        kategorie: buchungskategorieUmbuchung,
        mitFesten: true,
        typ: buchungstypUmbuchungAbgang,
        ausgaben: false,
        einnahmen: false,
      ),
      (
        betrag: 30,
        kategorie: buchungskategorieUmbuchung,
        mitFesten: true,
        typ: buchungstypUmbuchungZugang,
        ausgaben: false,
        einnahmen: false,
      ),
    ];

    for (final f in faelle) {
      final betrag = f.betrag > 0 ? '+30,00' : '-30,00';
      final listen = f.mitFesten ? ' (feste Kategorien in den Ausgaben)' : '';
      test('$betrag unter „${f.kategorie}“$listen', () {
        final liste = f.mitFesten ? ausgabenMitFesten : ausgaben;
        final regel = importregel(
          umsatz: Umsatz(
            buchungstag: DateTime.utc(2026, 12, 1),
            text: 'Nahtzeile',
            betrag: f.betrag,
            kategorieManuell: f.kategorie,
            zielManuell: Importziel.haushaltsbuch,
          ),
          stichwort: null,
          bereitsErfasst: false,
          einnahmen: einnahmen,
          ausgaben: liste,
        );
        bool zaehltZu(String l) => EinstellungenRepository.importzeileZaehltZu(
              l,
              betrag: f.betrag,
              kategorie: f.kategorie,
              einnahmen: einnahmen,
              ausgaben: liste,
            );
        final zuAusgaben = zaehltZu(Listen.kategorienAusgaben);
        final zuEinnahmen = zaehltZu(Listen.kategorienEinnahmen);

        expect(regel.typ, f.typ);
        expect((zuAusgaben, zuEinnahmen), (f.ausgaben, f.einnahmen));
        if (f.typ == null) {
          expect(
            (regel.kategorie, regel.grund, regel.status),
            (null, Kategoriegrund.kreditratenHandwahl, Importstatus.kategorieFehlt),
          );
        } else {
          // Beide Seiten sagen dasselbe: Die Wirkung des Typs bestimmt die Liste.
          final (ausgabenseite, einnahmenseite) = switch (buchungswirkung(regel.typ!)) {
            Buchungswirkung.ausgabe || Buchungswirkung.erstattung => (true, false),
            Buchungswirkung.einnahme => (false, true),
            Buchungswirkung.neutral || Buchungswirkung.unbekannt => (false, false),
          };
          expect((zuAusgaben, zuEinnahmen), (ausgabenseite, einnahmenseite));
        }
      });
    }

    for (final f in faelle.where((f) => f.betrag > 0)) {
      final listen = f.mitFesten ? ' (feste Kategorien in den Ausgaben)' : '';
      test('eine Einnahme unter „${f.kategorie}“$listen meldet „Daten prüfen“ genau dann, '
          'wenn der Import eine Erstattung bucht', () async {
        final liste = f.mitFesten ? ausgabenMitFesten : ausgaben;
        final regel = importregel(
          umsatz: Umsatz(
            buchungstag: DateTime.utc(2026, 12, 1),
            text: 'Nahtzeile',
            betrag: f.betrag,
            kategorieManuell: f.kategorie,
            zielManuell: Importziel.haushaltsbuch,
          ),
          stichwort: null,
          bereitsErfasst: false,
          einnahmen: einnahmen,
          ausgaben: liste,
        );

        final db = AppDatenbank(NativeDatabase.memory());
        addTearDown(db.close);
        await (db.delete(db.listenwerte)
              ..where((l) =>
                  l.liste.isIn([Listen.kategorienEinnahmen, Listen.kategorienAusgaben])))
            .go();
        for (final (name, werte) in [
          (Listen.kategorienEinnahmen, einnahmen),
          (Listen.kategorienAusgaben, liste),
        ]) {
          for (final (i, wert) in werte.indexed) {
            await db.into(db.listenwerte).insert(
                  ListenwerteCompanion.insert(liste: name, wert: wert, position: i),
                );
          }
        }
        // Eine Einnahme, wie sie ein früherer Import oder eine Hand gebucht hat.
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 12, 1),
              beschreibung: 'Nahtzeile',
              kategorie: f.kategorie,
              typ: buchungstypEinnahme,
              betrag: f.betrag,
            ));
        final befunde = [
          for (final b in await DatenpruefungRepository(db).pruefe())
            if (b.art == Befundart.einnahmeUnterAusgaben) b,
        ];

        if (regel.typ == buchungstypErstattung) {
          expect([for (final b in befunde) b.bezug], [f.kategorie]);
          expect(befunde.single.abhilfen, {Abhilfe.alsErstattung});
        } else {
          expect(befunde, isEmpty);
        }
      });
    }

    for (final f in faelle) {
      final betrag = f.betrag > 0 ? '+30,00' : '-30,00';
      final listen = f.mitFesten ? ' (feste Kategorien in den Ausgaben)' : '';
      test('$betrag über ein Stichwort mit „${f.kategorie}“$listen wie von Hand gewählt', () {
        final liste = f.mitFesten ? ausgabenMitFesten : ausgaben;
        Importregel regel({required String vonHand, StichwortZeile? stichwort}) => importregel(
              umsatz: Umsatz(
                buchungstag: DateTime.utc(2026, 12, 1),
                text: 'Nahtzeile',
                betrag: f.betrag,
                kategorieManuell: vonHand,
                // Dasselbe Ziel, das das Stichwort mitbringt.
                zielManuell: stichwort == null ? Importziel.haushaltsbuch : null,
              ),
              stichwort: stichwort,
              bereitsErfasst: false,
              einnahmen: einnahmen,
              ausgaben: liste,
            );
        final handwahl = regel(vonHand: f.kategorie);
        final ueberStichwort = regel(
          vonHand: '',
          stichwort: StichwortZeile(
            id: 1,
            position: 1,
            stichwort: 'Nahtzeile',
            kategorie: f.kategorie,
            ziel: 'Haushaltsbuch',
          ),
        );
        expect(ueberStichwort.typ, handwahl.typ);
        expect(ueberStichwort.typ, f.typ);
        expect(ueberStichwort.ziel, Importziel.haushaltsbuch);
        expect(ueberStichwort.kategorie, handwahl.kategorie);

        // Die Kategoriepflege zählt das Stichwort zu der Liste, unter der der
        // Import einen Eingang über dieses Stichwort bucht. Führen beide Listen
        // den Namen oder keine, zählt es zu den Ausgaben: Ein Stichwort gilt
        // auch für Abbuchungen. „Umbuchung“ zählt nie zu einer Liste.
        if (f.betrag > 0 && f.typ != null) {
          final mehrdeutig = f.kategorie != buchungskategorieUmbuchung &&
              einnahmen.contains(f.kategorie) == liste.contains(f.kategorie);
          bool zaehltZu(String l) => EinstellungenRepository.stichworteZaehlenZu(
                l,
                f.kategorie,
                einnahmen: einnahmen,
                ausgaben: liste,
              );
          final (ausgabenseite, einnahmenseite) = mehrdeutig
              ? (true, false)
              : switch (buchungswirkung(f.typ!)) {
                  Buchungswirkung.ausgabe || Buchungswirkung.erstattung => (true, false),
                  Buchungswirkung.einnahme => (false, true),
                  Buchungswirkung.neutral || Buchungswirkung.unbekannt => (false, false),
                };
          expect(
            (zaehltZu(Listen.kategorienAusgaben), zaehltZu(Listen.kategorienEinnahmen)),
            (ausgabenseite, einnahmenseite),
          );
        }
      });
    }
  });
}
