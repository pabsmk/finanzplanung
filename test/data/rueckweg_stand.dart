// Der Stand „hin und zurück“ für die Tests zum Weg zurück: Diese Version trägt
// ein, die Vorversion ändert dieselbe Datei, und diese Version öffnet sie wieder.
import 'dart:io';

import 'package:drift/drift.dart' show OpeningDetails, QueryExecutor, QueryExecutorUser, Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/vorauszahlungen_repository.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/termine/termine.dart' show Terminart, Terminschluessel;
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Der Stichtag aller Tests; die Uhr der Datenbank zeigt denselben Tag.
final rueckwegHeute = _tag(2027, 3, 15);
DateTime rueckwegUhr() => DateTime(2027, 3, 15, 10);

/// Der Haken am Weiterantrag des Wohngelds aus der Vorlage.
const Terminschluessel wohngeldhaken =
    (art: Terminart.weiterantrag, kennung: '1', anlass: '2027-12-31');

/// Legt eine Kopie der Vorlage mit dem [stand] in den [ordner].
File vorlageIn(Directory ordner, {int stand = 23}) =>
    File('test/fixtures/schema/finanzplanung-v$stand.sqlite')
        .copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

/// Öffnet die Datei, ohne beim Öffnen etwas zu ergänzen: Was danach darin
/// steht, haben allein die Anweisungen des Tests geschrieben.
class _OhneErgaenzen implements QueryExecutorUser {
  _OhneErgaenzen(this.schemaVersion);

  @override
  final int schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

/// Führt [arbeit] an der [datei] im [stand] aus, wie sie ist, und schließt sie
/// danach.
Future<T> rohzugriff<T>(
  File datei,
  Future<T> Function(QueryExecutor db) arbeit, {
  int stand = 23,
}) async {
  expect(AppDatenbank.standImKopf(datei.path), stand);
  final db = NativeDatabase(datei);
  try {
    await db.ensureOpen(_OhneErgaenzen(stand));
    return await arbeit(db);
  } finally {
    await db.close();
  }
}

/// Jede Zeile jeder Tabelle, mit ihrem Platz in der Tabelle.
Future<Map<String, List<Map<String, Object?>>>> dateiinhalt(File datei, {int stand = 23}) =>
    rohzugriff(datei, stand: stand, (db) async {
      return {
        for (final t in await _tabellennamen(db))
          t: [
            for (final z in await db.runSelect(
              'SELECT rowid AS platz, * FROM "$t" ORDER BY rowid',
              const [],
            ))
              Map.of(z),
          ],
      };
    });

Future<List<String>> _tabellennamen(QueryExecutor db) async => [
      for (final t in await db.runSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
        'ORDER BY name',
        const [],
      ))
        t['name']! as String,
    ];

/// Die Spalten, die mit Stand 23 dazukamen, je Tabelle; bei einer neuen Tabelle
/// alle. Sie ergeben sich aus den beiden Vorlagen, damit keine vergessen wird.
Future<Map<String, List<String>>> spaltenSeitStand22() async {
  final ordner = Directory.systemTemp.createTempSync('finanzplanung-spalten');
  try {
    Future<Map<String, List<String>>> spalten(int stand) => rohzugriff(
          vorlageIn(Directory('${ordner.path}/$stand')..createSync(), stand: stand),
          stand: stand,
          (db) async => {
            for (final t in await _tabellennamen(db))
              t: [
                for (final s in await db.runSelect('PRAGMA table_info("$t")', const []))
                  s['name']! as String,
              ],
          },
        );
    final vorher = await spalten(22);
    final neu = {
      for (final MapEntry(key: tabelle, value: namen) in (await spalten(23)).entries)
        tabelle: [
          for (final s in namen)
            if (!(vorher[tabelle]?.contains(s) ?? false)) s,
        ],
    }..removeWhere((_, namen) => namen.isEmpty);
    expect(neu['objekte'], hasLength(16));
    expect(neu.values.fold(0, (summe, namen) => summe + namen.length), 16 + 102);
    return neu;
  } finally {
    ordner.deleteSync(recursive: true);
  }
}

/// Prüft, dass jede der [spalten] in den Zeilen [inhalt] ihrer Tabelle
/// wenigstens einen Wert hat – sonst prüfte ein Vergleich für sie nichts.
void pruefeGefuellt(
  Map<String, List<Map<String, Object?>>> inhalt,
  Map<String, List<String>> spalten,
) {
  expect(
    [
      for (final MapEntry(key: tabelle, value: namen) in spalten.entries)
        for (final s in namen)
          if (inhalt[tabelle]!.every((z) => z[s] == null || z[s] == '')) '$tabelle.$s',
    ],
    isEmpty,
  );
}

/// Nummern der Zeilen, die ein Test anlegt oder auf die etwas verweist.
typedef Rueckwegnummern = ({
  /// Ausgabe und Einnahme der Vorlage, auf die eine Rate bzw. Bewilligung zeigt.
  int ausgabe,
  int einnahme,

  /// Die geteilten Einträge, das bleibende Glied zuerst.
  List<int> ausgabekette,
  List<int> einnahmekette,

  /// Die Rate und die Bewilligung, die auf das zweite Glied zeigen.
  int rate,
  int bewilligung,

  /// Quellen von Belegen: zwei Buchungen und zwei Zahlungen zum Löschen, eine
  /// Buchung, die zur Umbuchung wird.
  List<int> buchungen,
  List<int> zahlungen,
  int umbuchung,

  /// Quellen von Belegen, die es weiter gibt: eine Zahlung wird zur Kreditrate,
  /// eine zum Eingang, eine Buchung zur Erstattung.
  int kreditrate,
  int eingang,
  int erstattung,

  /// Der Beleg, den die Vorversion bearbeitet.
  int beleg,
});

/// Öffnet die [datei] mit dieser Version, führt [arbeit] aus und schließt sie.
Future<T> neueVersion<T>(File datei, Future<T> Function(AppDatenbank db) arbeit) async {
  final db = AppDatenbank(NativeDatabase(datei), uhr: rueckwegUhr);
  try {
    await db.customSelect('SELECT 1').get();
    // Weder Umstellung noch Bericht noch Kopie: Beide Versionen haben
    // denselben Stand.
    expect(db.umstellung, isNull);
    expect(await db.umstellungsbericht(), isNull);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.single, 23);
    expect([for (final f in datei.parent.listSync()) f.uri.pathSegments.last],
        ['finanzplanung.sqlite']);
    return await arbeit(db);
  } finally {
    await db.close();
  }
}

/// Was die neue Version einträgt, bevor es zurück zur Vorversion geht.
Future<Rueckwegnummern> trageEin(File datei) => neueVersion(datei, (db) async {
      await db.setzeEinstellung(Einstellung.wohngeldGeprueftAb, '2027');
      await EinstellungenRepository(db)
          .speicherePerson(2, const PersonenCompanion(elterneigenschaft: Value(false)));

      final posten = PostenRepository(db);
      Future<int> lege(Postenart art, String name, double betrag, String intervall,
          DateTime beginn, DateTime? ende) async {
        await posten.speichern(Posten(
          art: art,
          bezeichnung: name,
          kategorie: art == Postenart.ausgabe ? 'Sonstiges' : 'Kindergeld & Zuschüsse',
          betrag: betrag,
          intervall: intervall,
          beginn: beginn,
          ende: ende,
        ));
        final alle = await posten.beobachte(art).first;
        return alle.singleWhere((p) => p.bezeichnung == name && p.beginn == beginn).id!;
      }

      final ausgabekette = [
        await lege(Postenart.ausgabe, 'Vorauszahlung Kirchensteuer', 30, 'vierteljährlich',
            _tag(2026, 1, 1), _tag(2026, 12, 31)),
        await lege(Postenart.ausgabe, 'Vorauszahlung Kirchensteuer', 36, 'vierteljährlich',
            _tag(2027, 1, 1), null),
      ];
      final einnahmekette = [
        await lege(Postenart.einnahme, 'Kinderzuschlag', 200, 'monatlich', _tag(2026, 7, 1),
            _tag(2026, 12, 31)),
        await lege(Postenart.einnahme, 'Kinderzuschlag', 210, 'monatlich', _tag(2027, 1, 1),
            _tag(2027, 6, 30)),
      ];

      // Je eine Betragsänderung am zweiten Glied; beim Zusammenführen zieht sie um.
      await posten.standSpeichern(Postenart.ausgabe, ausgabekette.last,
          gueltigAb: _tag(2027, 7, 1), betrag: 39);
      await posten.standSpeichern(Postenart.einnahme, einnahmekette.last,
          gueltigAb: _tag(2027, 4, 1), betrag: 220);

      final [rate] = await VorauszahlungenRepository(db).anlegen([
        (
          angaben: Ratenangaben(
            steuerjahr: 2027,
            person: Belegperson.person2,
            faelligAm: _tag(2027, 6, 10),
            betraege: (einkommensteuer: 0, soli: 0, kirchensteuer: 36),
            ausgabeId: ausgabekette.last,
            notiz: 'zweites Quartal',
          ),
          bezahltAm: null,
        ),
      ]);
      final bewilligung = await BewilligungenRepository(db).speichern(
        art: Bewilligungsart.kinderzuschlag,
        von: _tag(2027, 1, 1),
        bis: _tag(2027, 6, 30),
        betragMonat: 210,
        bescheidVom: _tag(2026, 12, 10),
        einnahmeId: einnahmekette.last,
        notiz: 'Familienkasse',
        stichtag: rueckwegHeute,
      );

      // Zu den Quellen der Vorlage je eine am Ende ihrer Tabelle: Nur daran
      // zeigt sich, ob eine frei gewordene Nummer noch einmal vergeben wird.
      final neueBuchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: _tag(2027, 2, 3),
            beschreibung: 'Apotheke',
            kategorie: 'Gesundheit & Pflege',
            typ: 'Ausgabe',
            betrag: 24.9,
          ));
      final neueZahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: _tag(2027, 1, 4),
            zahlungsart: 'Vertragszahlung',
            zuordnung: 'Hausratversicherung',
            betrag: 98,
          ));
      Future<BuchungZeile> buchung(String text) =>
          (db.select(db.buchungen)..where((b) => b.beschreibung.equals(text))).getSingle();
      final zahlungen = await db.select(db.zahlungen).get();
      ZahlungZeile zahlung(String vertrag) => zahlungen
          .singleWhere((z) => z.zuordnung == vertrag && z.id != neueZahlung);
      final geschenk = await buchung('Geburtstagsgeschenk');
      final rundfunk = await buchung('Rundfunkbeitrag');
      final hausrat = zahlung('Hausratversicherung');
      final kfz = zahlung('Kfz-Versicherung');
      final belege = SteuerRepository(db);
      SteuerbelegeCompanion beleg(DateTime datum, String text, String kategorie, double betrag) =>
          SteuerbelegeCompanion.insert(
            datum: datum,
            beschreibung: text,
            steuerkategorie: kategorie,
            betrag: betrag,
          );
      await belege.belegAusQuelleAnlegen(
        beleg(_tag(2027, 2, 3), 'Apotheke', 'Krankheitskosten', 24.9),
        buchungId: neueBuchung,
      );
      await belege.belegAusQuelleAnlegen(
        beleg(_tag(2027, 1, 4), 'Hausrat', 'Sonstige Vorsorge (Haftpflicht, BU, Unfall)', 98),
        zahlungId: neueZahlung,
      );
      await belege.belegAusQuelleAnlegen(
        beleg(geschenk.datum, 'Fachbuch', 'Fortbildung', geschenk.betrag),
        buchungId: geschenk.id,
      );
      await belege.belegAusQuelleAnlegen(
        beleg(rundfunk.datum, 'Rundfunk', 'Arbeitsmittel', rundfunk.betrag),
        buchungId: rundfunk.id,
      );
      await belege.belegAusQuelleAnlegen(
        beleg(hausrat.datum, 'Hausrat Vorjahr', 'Sonstige Vorsorge (Haftpflicht, BU, Unfall)',
            hausrat.betrag),
        zahlungId: hausrat.id,
      );
      await belege.belegAusQuelleAnlegen(
        beleg(kfz.datum, 'Kfz-Haftpflicht', 'Sonstige Vorsorge (Haftpflicht, BU, Unfall)',
            kfz.betrag),
        zahlungId: kfz.id,
      );
      await ErledigteTermineRepository(db).abhaken(
        schluessel: wohngeldhaken,
        erledigtAm: _tag(2027, 3, 14),
        notiz: 'Formular angefordert',
        bezeichnung: 'Weiterantrag Wohngeld',
        bereich: 'Zuschüsse',
      );

      final raten = await db.select(db.steuervorauszahlungen).get();
      final wohngeld = (await db.select(db.bewilligungen).get()).first;
      final alteBelege = await db.select(db.steuerbelege).get();
      final drogerie = alteBelege.singleWhere((b) => b.beschreibung == 'Drogerie');
      return (
        ausgabe: raten.first.ausgabeId!,
        einnahme: wohngeld.einnahmeId!,
        ausgabekette: ausgabekette,
        einnahmekette: einnahmekette,
        rate: rate,
        bewilligung: bewilligung,
        buchungen: [drogerie.buchungId!, neueBuchung],
        zahlungen: [
          alteBelege.singleWhere((b) => b.beschreibung == 'Privathaftpflicht').zahlungId!,
          neueZahlung,
        ],
        umbuchung: geschenk.id,
        kreditrate: hausrat.id,
        eingang: kfz.id,
        erstattung: rundfunk.id,
        beleg: drogerie.id,
      );
    });

/// Was die Vorversion an derselben Datei ändert. Spalten, Tabellen und die
/// Einstellung, die sie nicht kennt, kommen in keiner Anweisung vor.
Future<void> vorversion(File datei, Rueckwegnummern n) => rohzugriff(datei, (db) async {
      Future<void> aendere(String sql, List<Object?> werte) async =>
          expect(await db.runUpdate(sql, werte), 1, reason: sql);
      Future<void> loesche(String tabelle, int id) async =>
          expect(await db.runDelete('DELETE FROM $tabelle WHERE id = ?', [id]), 1,
              reason: '$tabelle $id');

      // Beide Personen gespeichert.
      const person = 'UPDATE personen SET name = ?, geburtsdatum = ?, status = ?, '
          'kirchensteuer = ? WHERE person = ?';
      await aendere(person, ['Markus', '1972-08-21', 'Arbeitnehmer', 1, 'Person 1']);
      await aendere(person, ['Petra', '1959-03-15', 'Rentner', 0, 'Person 2']);

      // Einen Beleg aus einer Buchung bearbeitet, einen Haken bearbeitet.
      await aendere(
        'UPDATE steuerbelege SET datum = ?, beschreibung = ?, steuerkategorie = ?, person = ?, '
        'betrag = ?, erstattung = ?, beleg_vorhanden = ?, notiz = ? WHERE id = ?',
        ['2026-11-18', 'Drogerie', 'Krankheitskosten', 'Person 1', 91.15, 0.0, 1,
            'Kassenbon', n.beleg],
      );
      await aendere(
        'UPDATE erledigte_termine SET erledigt_am = ?, notiz = ? WHERE art = ?',
        ['2027-03-13', 'Formular liegt bereit', 'weiterantrag'],
      );

      // Zahlungen, Buchungen, eine Ausgabe und eine Einnahme gelöscht.
      for (final id in n.zahlungen) {
        await loesche('zahlungen', id);
      }
      for (final id in n.buchungen) {
        await loesche('buchungen', id);
      }
      await loesche('ausgaben', n.ausgabe);
      await loesche('einnahmen', n.einnahme);

      // Eine Buchung zur Umbuchung gemacht, mit ihrer Gegenbuchung.
      await aendere(
        'UPDATE buchungen SET typ = ?, kategorie = ?, konto_id = 1, gegenkonto_id = 2, '
        'vorher_typ = typ, vorher_kategorie = kategorie WHERE id = ?',
        ['Umbuchung (Abgang)', 'Umbuchung', n.umbuchung],
      );
      await db.runInsert(
        'INSERT INTO buchungen (datum, beschreibung, kategorie, typ, betrag, konto_id, '
        'gegenkonto_id) SELECT datum, beschreibung, kategorie, ?, betrag, 2, 1 '
        'FROM buchungen WHERE id = ?',
        ['Umbuchung (Zugang)', n.umbuchung],
      );

      // Den Vertrag gelöscht, dessen neue Zahlung oben schon mit wegfiel. Die
      // ältere steht hier für eine Zahlung ohne Vertrag, wie es sie aus früheren
      // Ständen gibt: „Daten prüfen“ hat sie einem Kredit zugeordnet. Dazu eine
      // Zahlung zum Eingang und eine Buchung zur Erstattung gemacht.
      await aendere('DELETE FROM vertraege WHERE name = ?', ['Hausratversicherung']);
      await aendere('UPDATE zahlungen SET zahlungsart = ?, zuordnung = ? WHERE id = ?',
          ['Kreditrate', 'Autokredit', n.kreditrate]);
      await aendere('UPDATE zahlungen SET zufluss = 1 WHERE id = ?', [n.eingang]);
      await aendere('UPDATE buchungen SET typ = ? WHERE id = ?', ['Erstattung', n.erstattung]);

      // Die geteilten Einträge zusammengeführt: Das zweite Glied wird zur
      // Betragsänderung des ersten, seine eigene zieht mit um, und es fällt weg.
      for (final (tabelle, staende, verweis, [erstes, zweites]) in [
        ('ausgaben', 'ausgabenstaende', 'ausgabe_id', n.ausgabekette),
        ('einnahmen', 'einnahmenstaende', 'einnahme_id', n.einnahmekette),
      ]) {
        await aendere(
          'UPDATE $tabelle SET ende = (SELECT ende FROM $tabelle WHERE id = ?), notiz = ? '
          'WHERE id = ?',
          [zweites, '', erstes],
        );
        await aendere('UPDATE $staende SET $verweis = ? WHERE $verweis = ?', [erstes, zweites]);
        await db.runInsert(
          'INSERT INTO $staende ($verweis, gueltig_ab, betrag) '
          'SELECT ?, beginn, betrag FROM $tabelle WHERE id = ?',
          [erstes, zweites],
        );
        await loesche(tabelle, zweites);
      }

      // Danach Neues angelegt. Es darf keine frei gewordene Nummer bekommen,
      // sonst zeigte ein alter Verweis auf etwas Fremdes.
      final neu = {
        n.ausgabekette.last: await db.runInsert(
          'INSERT INTO ausgaben (bezeichnung, kategorie, art, betrag, intervall, notiz) '
          "VALUES ('Vereinsbeitrag', 'Sonstiges', 'Fix', 60.0, 'jährlich', '')",
          const [],
        ),
        n.einnahmekette.last: await db.runInsert(
          'INSERT INTO einnahmen (bezeichnung, kategorie, betrag, intervall, notiz) '
          "VALUES ('Flohmarkt', 'Sonstiges', 80.0, 'jährlich', '')",
          const [],
        ),
        n.buchungen.last: await db.runInsert(
          'INSERT INTO buchungen (datum, beschreibung, kategorie, typ, betrag, konto_id) '
          "VALUES ('2027-03-01', 'Praxisgebühr', 'Gesundheit & Pflege', 'Ausgabe', 12.0, 1)",
          const [],
        ),
        n.zahlungen.last: await db.runInsert(
          'INSERT INTO zahlungen (datum, zahlungsart, zuordnung, betrag, notiz, gezahlt_von, '
          "konto_id) VALUES ('2027-03-02', 'Vertragszahlung', 'Strom', 105.0, '', 'Gemeinsam', "
          '1)',
          const [],
        ),
      };
      for (final MapEntry(key: frei, value: nummer) in neu.entries) {
        expect(nummer, greaterThan(frei));
      }
    });

/// Macht aus der [datei] eine, in der nie eine der neuen Eingaben stand: keine
/// Vorauszahlung, keine Bewilligung, kein Beleg mit Quelle, keine Angabe zu
/// Kindern und keine geprüfte Mietenstufe.
Future<void> ohneNeueEingaben(File datei) => rohzugriff(datei, (db) async {
      expect(await db.runDelete('DELETE FROM steuervorauszahlungen', const []), 2);
      expect(await db.runDelete('DELETE FROM bewilligungen', const []), 2);
      expect(
        await db.runUpdate(
          'UPDATE steuerbelege SET herkunft = NULL, buchung_id = NULL, zahlung_id = NULL '
          "WHERE herkunft IN ('buchung', 'zahlung')",
          const [],
        ),
        2,
      );
      expect(
        await db.runUpdate(
          'UPDATE personen SET elterneigenschaft = NULL WHERE elterneigenschaft IS NOT NULL',
          const [],
        ),
        1,
      );
      // Die Vorlage kennt die Einstellung schon.
      expect(await loescheWohngeldpruefung(db), 1);
    });

/// Entfernt die Einstellung zum geprüften Wohngeld, als hätte die Datei sie nie
/// gekannt; ergibt die Zahl der gelöschten Zeilen.
Future<int> loescheWohngeldpruefung(QueryExecutor db) => db.runDelete(
      "DELETE FROM einstellungen WHERE schluessel = 'wohngeld_geprueft_ab'",
      const [],
    );
