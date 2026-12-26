// Zu welcher Buchung oder Zahlung ein Steuerbeleg heute gehört.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final datum = DateTime.utc(2027, 3, 12);

  SteuerbelegZeile beleg(String? herkunft) => SteuerbelegZeile(
        id: 1,
        datum: datum,
        beschreibung: 'Malerarbeiten Flur',
        steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
        person: 'Gemeinsam',
        betrag: 480,
        erstattung: 0,
        belegVorhanden: true,
        notiz: '',
        herkunft: herkunft,
        buchungId: 7,
        zahlungId: 9,
      );

  BuchungZeile? buchung(String? typ) => typ == null
      ? null
      : BuchungZeile(
          id: 7,
          datum: datum,
          beschreibung: 'Malerarbeiten Flur',
          kategorie: 'Wohnen',
          typ: typ,
          betrag: 480,
        );

  ZahlungZeile? zahlung(String? art, {bool? zufluss}) => art == null
      ? null
      : ZahlungZeile(
          id: 9,
          datum: datum,
          zahlungsart: art,
          zuordnung: 'Hausreinigung',
          betrag: 85,
          notiz: '',
          gezahltVon: 'Gemeinsam',
          zufluss: zufluss,
        );

  // Ein unbekannter Typ zählt überall als Ausgabe, auch hier.
  const lebendeTypen = [
    buchungstypAusgabe,
    buchungstypEinnahme,
    buchungstypErstattung,
    'Unbekannt',
  ];
  const toteTypen = [null, buchungstypUmbuchungAbgang, buchungstypUmbuchungZugang];
  const toteArten = [null, zahlungsartKreditrate, zahlungsartSondertilgung];
  // Die Spalte entscheidet nicht, auch nicht, wenn sie die andere Quelle nennt.
  const herkuenfte = [null, belegherkunftBuchung, belegherkunftZahlung, 'anderes'];

  String? lebend(String? herkunft, String? typ, String? art, {bool? zufluss}) =>
      lebendeBelegherkunft(
        beleg(herkunft),
        buchung: buchung(typ),
        zahlung: zahlung(art, zufluss: zufluss),
      );

  test('eine Buchung, die keine Umbuchung ist, gewinnt vor jeder Zahlung', () {
    for (final herkunft in herkuenfte) {
      for (final typ in lebendeTypen) {
        for (final art in [zahlungsartVertrag, ...toteArten]) {
          expect(lebend(herkunft, typ, art), belegherkunftBuchung,
              reason: '$herkunft, $typ, $art');
        }
      }
    }
  });

  test('ohne Buchung oder mit einer Umbuchung zählt die Vertragszahlung', () {
    for (final herkunft in herkuenfte) {
      for (final typ in toteTypen) {
        expect(lebend(herkunft, typ, zahlungsartVertrag), belegherkunftZahlung,
            reason: '$herkunft, $typ');
        // Auch ein Eingang aufs Konto bleibt eine Vertragszahlung.
        expect(lebend(herkunft, typ, zahlungsartVertrag, zufluss: true), belegherkunftZahlung);
        for (final art in toteArten) {
          expect(lebend(herkunft, typ, art), isNull, reason: '$herkunft, $typ, $art');
        }
      }
    }
  });

  test('ein Beleg aus der Nebenkostenabrechnung gehört nie zu einer Quelle', () {
    for (final typ in [...lebendeTypen, ...toteTypen]) {
      for (final art in [zahlungsartVertrag, ...toteArten]) {
        expect(lebend(belegherkunftNebenkosten, typ, art), isNull, reason: '$typ, $art');
      }
    }
  });

  group('Beim Anlegen und Verbinden stört eine unlesbare Zeile nicht, die nichts entscheidet', () {
    late AppDatenbank db;
    late SteuerRepository repo;

    setUp(() {
      db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 3, 12, 8));
      repo = SteuerRepository(db);
    });
    tearDown(() => db.close());

    Future<int> buchungAnlegen() => db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: 'Malerarbeiten Flur',
          kategorie: 'Wohnen',
          typ: buchungstypAusgabe,
          betrag: 480,
        ));

    Future<int> zahlungAnlegen() => db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: datum,
          zahlungsart: zahlungsartVertrag,
          zuordnung: 'Hausreinigung',
          betrag: 85,
        ));

    final neu = SteuerbelegeCompanion.insert(
      datum: datum,
      beschreibung: 'Malerarbeiten Flur',
      steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
      betrag: 480,
    );

    Future<int> belegAnlegen(String herkunft, {int? buchungId, int? zahlungId}) =>
        db.into(db.steuerbelege).insert(neu.copyWith(
              herkunft: Value(herkunft),
              buchungId: Value(buchungId),
              zahlungId: Value(zahlungId),
            ));

    Future<void> verdirbDatum(String tabelle, int id) =>
        db.customStatement("update $tabelle set datum = 'kaputt' where id = ?", [id]);

    test('die Zahlung neben einer Buchung, die zählt', () async {
      final b = await buchungAnlegen();
      final andere = await buchungAnlegen();
      final z = await zahlungAnlegen();
      final id = await belegAnlegen(belegherkunftBuchung, buchungId: b, zahlungId: z);
      await verdirbDatum('zahlungen', z);
      await expectLater(db.select(db.zahlungen).get(), throwsA(isA<FormatException>()));

      await expectLater(
          repo.belegAusQuelleAnlegen(neu, buchungId: b), throwsA(isA<BelegSchonVorhanden>()));
      await expectLater(repo.belegVerbinden(id, buchungId: andere),
          throwsA(isA<BelegAnderweitigVerbunden>()));
    });

    test('die Buchung an einem Beleg aus der Nebenkostenabrechnung', () async {
      final b = await buchungAnlegen();
      final z = await zahlungAnlegen();
      await belegAnlegen(belegherkunftNebenkosten, buchungId: b, zahlungId: z);
      await verdirbDatum('buchungen', b);

      final id = await repo.belegAusQuelleAnlegen(neu, zahlungId: z);
      final beleg = await (db.select(db.steuerbelege)..where((x) => x.id.equals(id))).getSingle();
      expect((beleg.herkunft, beleg.zahlungId), (belegherkunftZahlung, z));
    });
  });
}
