import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/vorauszahlungen_repository.dart';
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rueckweg_stand.dart';

typedef _Zeile = Map<String, Object?>;

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Jede Zeile jeder Tabelle, mit ihrem Platz in der Tabelle.
Future<Map<String, List<_Zeile>>> _inhalt(File datei) => rohzugriff(datei, (db) async {
      final tabellen = await db.runSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
        'ORDER BY name',
        const [],
      );
      return {
        for (final t in tabellen)
          t['name']! as String: [
            for (final z in await db.runSelect(
              'SELECT rowid AS platz, * FROM "${t['name']}" ORDER BY rowid',
              const [],
            ))
              Map.of(z),
          ],
      };
    });

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;
  late File datei;

  setUp(() {
    ordner = Directory.systemTemp.createTempSync('finanzplanung-rueckweg');
    datei = vorlageIn(ordner);
  });
  tearDown(() => ordner.deleteSync(recursive: true));

  test('eine Datei, die die Einstellung nie hatte: geöffnet ohne Umstellung und ohne Kopie, neu '
      'ist nur die leere Einstellung', () async {
    final vorher = await _inhalt(datei);
    bool istSie(_Zeile z) => z['schluessel'] == 'wohngeld_geprueft_ab';
    expect(vorher['einstellungen']!.where(istSie), isEmpty);
    for (final t in ['steuervorauszahlungen', 'bewilligungen', 'steuerbelege', 'personen']) {
      expect(vorher[t], isNotEmpty, reason: t);
    }

    await neueVersion(datei, (db) async {
      expect(await db.einstellung(Einstellung.wohngeldGeprueftAb), '');
    });

    final nachher = await _inhalt(datei);
    expect([for (final z in nachher['einstellungen']!.where(istSie)) z['wert']], ['']);
    nachher['einstellungen']!.removeWhere(istSie);
    expect(nachher.keys, vorher.keys);
    for (final t in vorher.keys) {
      expect(nachher[t], vorher[t], reason: t);
    }
  });

  group('hin und zurück', () {
    test('was die Vorversion nicht kennt, steht danach unverändert da, und das erneute Öffnen '
        'schreibt nichts', () async {
      final n = await trageEin(datei);
      final vorher = await _inhalt(datei);
      await vorversion(datei, n);
      final bytes = datei.readAsBytesSync();

      await neueVersion(datei, (db) async {
        expect(await db.einstellung(Einstellung.wohngeldGeprueftAb), '2027');
        expect(
          {for (final p in await db.select(db.personen).get()) p.person: p.elterneigenschaft},
          {'Person 1': true, 'Person 2': false},
        );
        expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      });
      expect(datei.readAsBytesSync(), bytes);

      final nachher = await _inhalt(datei);
      for (final t in [
        'steuervorauszahlungen',
        'bewilligungen',
        'steuererklaerungen',
        'steuerhaushalte',
        'steuerpersonen',
        'einstellungen',
      ]) {
        expect(vorher[t], isNotEmpty, reason: t);
        expect(nachher[t], vorher[t], reason: t);
      }
      // An den Belegen und Haken nur, was die Vorversion selbst bearbeitet hat.
      expect(nachher['steuerbelege'], [
        for (final z in vorher['steuerbelege']!)
          {...z, if (z['id'] == n.beleg) 'notiz': 'Kassenbon'},
      ]);
      expect(nachher['erledigte_termine'], [
        for (final z in vorher['erledigte_termine']!)
          {
            ...z,
            if (z['art'] == 'weiterantrag') ...{
              'erledigt_am': '2027-03-13',
              'notiz': 'Formular liegt bereit',
            },
          },
      ]);

      // Die Verweise gehen wirklich ins Leere.
      Set<Object?> nummern(String tabelle) => {for (final z in nachher[tabelle]!) z['id']};
      Set<Object?> verweise(String tabelle, String spalte) =>
          {for (final z in nachher[tabelle]!) ?z[spalte]};
      expect(verweise('steuervorauszahlungen', 'ausgabe_id'), {n.ausgabe, n.ausgabekette.last});
      expect(verweise('bewilligungen', 'einnahme_id'), {n.einnahme, n.einnahmekette.last});
      expect(verweise('steuerbelege', 'buchung_id'),
          {...n.buchungen, n.umbuchung, n.erstattung});
      expect(verweise('steuerbelege', 'zahlung_id'),
          {...n.zahlungen, n.kreditrate, n.eingang});
      expect(nummern('ausgaben').intersection({n.ausgabe, n.ausgabekette.last}), isEmpty);
      expect(nummern('einnahmen').intersection({n.einnahme, n.einnahmekette.last}), isEmpty);
      expect(nummern('buchungen').intersection(n.buchungen.toSet()), isEmpty);
      expect(nummern('zahlungen').intersection(n.zahlungen.toSet()), isEmpty);
    });

    test('„Daten prüfen“ bietet vorher das Zusammenführen an und nennt danach keinen Verweis ins '
        'Leere', () async {
      final n = await trageEin(datei);
      // Genau diese Ketten hätte auch die Vorversion angeboten.
      final angebote = await neueVersion(datei, (db) => DatenpruefungRepository(db).pruefe());
      expect(
        [
          for (final b in angebote)
            '${b.art.name} ${[for (final z in b.zeilen) '${z.tabelle} ${z.kennung}']}',
        ],
        unorderedEquals([
          for (final (tabelle, kette) in [
            ('einnahmen', n.einnahmekette),
            ('ausgaben', n.ausgabekette),
          ])
            '${Befundart.postenGeteilt.name} ${[for (final id in kette) '$tabelle $id']}',
        ]),
      );

      await vorversion(datei, n);
      final befunde = await neueVersion(datei, (db) => DatenpruefungRepository(db).pruefe());
      expect([for (final b in befunde) (b.art, b.bezug)], isEmpty);
    });

    test('Raten und bewilligte Leistungen mit einem Verweis ins Leere lassen sich lesen, ändern '
        'und neu zuordnen', () async {
      final n = await trageEin(datei);
      await vorversion(datei, n);

      await neueVersion(datei, (db) async {
        final posten = PostenRepository(db);
        expect(await posten.anzahlVerweise(Postenart.ausgabe, n.ausgabekette.first), 0);
        expect(await posten.anzahlVerweise(Postenart.einnahme, n.einnahmekette.first), 0);

        final raten = VorauszahlungenRepository(db);
        Future<Map<int, SteuervorauszahlungZeile>> jeNummer() async =>
            {for (final r in await raten.beobachte().first) r.id: r};
        final gelesen = [for (final z in (await jeNummer()).values) vorauszahlungAus(z)];
        expect([for (final r in gelesen) r?.ausgabeId], [n.ausgabe, null, n.ausgabekette.last]);
        await raten.aendern(
          n.rate,
          Ratenangaben(
            steuerjahr: 2027,
            person: Belegperson.person2,
            faelligAm: _tag(2027, 6, 10),
            betraege: (einkommensteuer: 0, soli: 0, kirchensteuer: 40),
            ausgabeId: n.ausgabekette.last,
          ),
        );
        await raten.bezahltSetzen(n.rate, rueckwegHeute);
        final geaendert = (await jeNummer())[n.rate]!;
        expect(
          (geaendert.kirchensteuer, geaendert.bezahltAm, geaendert.ausgabeId),
          (40.0, rueckwegHeute, n.ausgabekette.last),
        );
        await raten.ausgabeZuordnen([n.rate], n.ausgabekette.first);
        expect((await jeNummer())[n.rate]!.ausgabeId, n.ausgabekette.first);
        await expectLater(
          raten.ausgabeZuordnen([n.rate], n.ausgabekette.last),
          throwsA(isA<AusgabeFehlt>()),
        );

        final bewilligungen = BewilligungenRepository(db);
        Future<Bewilligung> bewilligung() async =>
            (await bewilligungen.beobachte().first).singleWhere((b) => b.id == n.bewilligung);
        expect(await bewilligungen.beobachte().first, hasLength(3));
        Future<void> speichere(int? einnahme) => bewilligungen.speichern(
              id: n.bewilligung,
              art: Bewilligungsart.kinderzuschlag,
              von: _tag(2027, 1, 1),
              bis: _tag(2027, 6, 30),
              betragMonat: 215,
              bescheidVom: _tag(2026, 12, 10),
              einnahmeId: einnahme,
              stichtag: rueckwegHeute,
            );
        await speichere(n.einnahmekette.last);
        var stand = await bewilligung();
        expect((stand.betragMonat, stand.einnahmeId), (215.0, n.einnahmekette.last));
        await speichere(n.einnahmekette.first);
        stand = await bewilligung();
        expect(stand.einnahmeId, n.einnahmekette.first);
        await expectLater(speichere(n.einnahmekette.last), throwsA(isA<EinnahmeFehlt>()));

        // Den Haken der neuen Version findet sie wieder, mit der Notiz von dort.
        final haken = await ErledigteTermineRepository(db).finde(wohngeldhaken);
        expect((haken?.erledigtAm, haken?.notiz), (_tag(2027, 3, 13), 'Formular liegt bereit'));
      });
    });

    test('Belege, deren Buchung oder Zahlung fehlt, Umbuchung oder Kreditrate ist, sind wieder '
        'frei; an Eingang und Erstattung bleiben sie verbunden', () async {
      final n = await trageEin(datei);
      await vorversion(datei, n);

      await neueVersion(datei, (db) async {
        final belege = SteuerRepository(db);
        final alle = await belege.beobachteBelege().first;
        final waisen = [
          for (final b in alle)
            if (n.buchungen.contains(b.buchungId) ||
                b.buchungId == n.umbuchung ||
                b.zahlungId == n.kreditrate ||
                n.zahlungen.contains(b.zahlungId))
              b,
        ];
        expect(waisen, hasLength(6));
        final verbunden = [
          for (final b in alle)
            if (b.buchungId == n.erstattung || b.zahlungId == n.eingang) b,
        ];
        expect(verbunden, hasLength(2));

        // Bearbeiten lässt den Verweis stehen, verbinden ersetzt ihn.
        await belege.speichereBeleg(const SteuerbelegeCompanion(notiz: Value('geprüft')),
            id: waisen.first.id);
        final frei = await (db.select(db.buchungen)
              ..where((b) => b.typ.equals('Ausgabe'))
              ..limit(waisen.length))
            .get();
        expect(frei, hasLength(waisen.length));
        for (final b in verbunden) {
          await expectLater(belege.belegVerbinden(b.id, buchungId: frei.first.id),
              throwsA(isA<BelegAnderweitigVerbunden>()));
        }
        for (final (i, b) in waisen.indexed) {
          await belege.belegVerbinden(b.id, buchungId: frei[i].id);
        }
        final nachher = {for (final b in await belege.beobachteBelege().first) b.id: b};
        for (final b in verbunden) {
          expect(nachher[b.id], b);
        }
        for (final (i, b) in waisen.indexed) {
          expect(
            nachher[b.id],
            b.copyWith(
              notiz: i == 0 ? 'geprüft' : null,
              herkunft: const Value('buchung'),
              buchungId: Value(frei[i].id),
              zahlungId: const Value(null),
            ),
          );
        }
      });
    });
  });
}
