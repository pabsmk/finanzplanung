import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/listen.dart' as listen;
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

typedef _Zeilen = List<Map<String, Object?>>;

typedef _Parameterzeile = (String schluessel, int jahr, double wert, String bez, String hinweis);

/// Gleich bis auf Rundung – Prozente kommen als Eingabe / 100 in die Datenbank.
bool _gleicherWert(double a, double b) =>
    (a - b).abs() <= 1e-9 * [1.0, a.abs(), b.abs()].reduce((x, y) => x > y ? x : y);

/// Die Parameterwerte, die das Öffnen an [bestand] anhängen soll: die Werte
/// aller Lieferungen nach der Marke [marke], je Schlüssel und Jahr der jüngste –
/// ohne die, die der Bestand schon hat, und ohne persönliche Werte, deren
/// Vorjahreswert der Nutzer geändert hat.
Set<_Parameterzeile> _erwarteteParameterzeilen(_Zeilen bestand, int marke) {
  final geliefert = <(String, int), GelieferterWert>{};
  final alleGeliefert = <(String, int), List<double>>{};
  for (final lieferung in parameterlieferungen) {
    for (final MapEntry(key: jahr, value: werte) in lieferung.jahre.entries) {
      for (final w in werte) {
        (alleGeliefert[(w.schluessel, jahr)] ??= []).add(w.wert);
        if (lieferung.nummer > marke) geliefert[(w.schluessel, jahr)] = w;
      }
    }
  }
  final vorhanden = {
    for (final z in bestand)
      (z['schluessel'] as String, z['gueltig_ab_jahr'] as int): (z['wert'] as num).toDouble(),
  };
  bool eigenerVorjahreswert(String schluessel, int jahr) {
    if (!persoenlicheParameter.contains(schluessel)) return false;
    final frueher = [
      for (final (k, j) in vorhanden.keys)
        if (k == schluessel && j < jahr) j,
    ];
    if (frueher.isEmpty) return false;
    final vorjahr = frueher.reduce((a, b) => a > b ? a : b);
    final wert = vorhanden[(schluessel, vorjahr)]!;
    return !(alleGeliefert[(schluessel, vorjahr)] ?? const []).any((g) => _gleicherWert(g, wert));
  }

  return {
    for (final MapEntry(key: (schluessel, jahr), value: w) in geliefert.entries)
      if (!vorhanden.containsKey((schluessel, jahr)) && !eigenerVorjahreswert(schluessel, jahr))
        (
          schluessel,
          jahr,
          w.wert,
          w.bezeichnung ?? parameterkatalog[schluessel]!.bezeichnung,
          w.hinweis,
        ),
  };
}

/// Marke der eingespielten Parameterlieferung in den Einstellungen [zeilen];
/// ohne Marke 1 – den Stand 2026 hat jede Datenbank seit dem Anlegen.
int _marke(_Zeilen zeilen) {
  for (final z in zeilen) {
    if (z['schluessel'] == Einstellung.parameterLieferung.schluessel) {
      return int.tryParse('${z['wert']}') ?? 1;
    }
  }
  return 1;
}

_Parameterzeile _parameterzeile(Map<String, Object?> z) => (
      z['schluessel'] as String,
      z['gueltig_ab_jahr'] as int,
      (z['wert'] as num).toDouble(),
      z['bezeichnung'] as String,
      z['hinweis'] as String,
    );

/// Die Tabellen der Datenbank – ohne die von SQLite.
const _tabellen =
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'";

/// Alle Zeilen aller Tabellen der offenen Verbindung, je Tabelle nach rowid.
Future<Map<String, _Zeilen>> _inhalt(AppDatenbank db) async => {
      for (final t in await db.customSelect(_tabellen).get())
        t.read<String>('name'): [
          for (final z in await db
              .customSelect('SELECT * FROM "${t.read<String>('name')}" ORDER BY rowid')
              .get())
            Map.of(z.data),
        ],
    };

/// Dasselbe, gelesen beim Öffnen, bevor die App etwas tut.
Map<String, _Zeilen> _rohinhalt(dynamic roh) => {
      for (final t in roh.select(_tabellen))
        t['name'] as String: [
          for (final z in roh.select('SELECT * FROM "${t['name']}" ORDER BY rowid')) Map.of(z),
        ],
    };

/// Listenwerte als „Liste: Wert @ Position“, nach Liste und Position.
Future<List<String>> _listenwerte(AppDatenbank db) async => [
      for (final z in await db
          .customSelect('SELECT * FROM listenwerte ORDER BY liste, position, wert')
          .get())
        '${z.data['liste']}: ${z.data['wert']} @ ${z.data['position']}',
    ];

/// Was eine neue Datenbank an Listenwerten hat – aus der Vorgabe gerechnet.
List<String> _vorgabe() {
  final inhalte = {
    Listen.kategorienEinnahmen: listen.kategorienEinnahmen,
    Listen.kategorienAusgaben: listen.kategorienAusgaben,
    ...AppDatenbank.festeListen,
  };
  return [
    for (final liste in inhalte.keys.toList()..sort())
      for (final (position, wert) in inhalte[liste]!.indexed) '$liste: $wert @ $position',
  ];
}

Future<Map<String, int>> _intervalle(AppDatenbank db) async => {
      for (final i in await db.select(db.intervalle).get()) i.intervall: i.zahlungenProJahr,
    };

Future<bool> _tabelleDa(AppDatenbank db, String name) async => (await db
        .customSelect("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = '$name'")
        .get())
    .isNotEmpty;

Future<Set<String>> _spalten(AppDatenbank db, String tabelle) async => {
      for (final s in await db.customSelect('PRAGMA table_info($tabelle)').get())
        s.read<String>('name'),
    };

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;
  late File datei;

  setUp(() {
    ordner = Directory.systemTemp.createTempSync('finanzplanung-stufenfest');
    datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
  });
  // Zuletzt angemeldet läuft zuerst: Die Tests schließen ihre Datenbank vorher.
  tearDown(() => ordner.deleteSync(recursive: true));

  /// Öffnet [datei] (mit der ersten Abfrage) und gibt die Verbindung zurück;
  /// [vorher] bekommt die Datei roh, bevor die App sie anfasst.
  Future<AppDatenbank> oeffne({void Function(dynamic roh)? vorher}) async {
    final db = AppDatenbank(NativeDatabase(datei, setup: vorher));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    return db;
  }

  /// Legt [datei] an (oder öffnet sie), ändert sie mit [anweisungen] und
  /// schließt sie wieder – erst das nächste Öffnen trägt nach.
  Future<void> aendere(List<String> anweisungen) async {
    final db = AppDatenbank(NativeDatabase(datei));
    await db.customSelect('SELECT 1').get();
    for (final a in anweisungen) {
      await db.customStatement(a);
    }
    await db.close();
  }

  group('Helfer für Schritte der Umstellung', () {
    late AppDatenbank db;

    setUp(() => db = AppDatenbank(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('eine fehlende Tabelle entsteht in ihrer heutigen Form', () async {
      final anweisung = (await db
              .customSelect("SELECT sql FROM sqlite_master WHERE name = 'budgets'")
              .getSingle())
          .read<String>('sql');
      await db.customStatement('DROP TABLE budgets');
      expect(await _tabelleDa(db, 'budgets'), isFalse);

      // Wie in der Umstellung: im einen Zug.
      await db.transaction(() => db.tabelleAnlegen(db.createMigrator(), db.budgets));

      expect(
        (await db.customSelect("SELECT sql FROM sqlite_master WHERE name = 'budgets'").getSingle())
            .read<String>('sql'),
        anweisung,
      );
    });

    test('eine vorhandene Tabelle bleibt samt Zeilen, wie sie ist', () async {
      await db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: 'Wohnen', betrag: 900));
      final vorher = await _inhalt(db);

      await db.transaction(() => db.tabelleAnlegen(db.createMigrator(), db.budgets));

      expect(await _inhalt(db), vorher);
      expect((await db.select(db.budgets).getSingle()).betrag, 900);
    });

    test('eine fehlende Spalte entsteht mit ihrer Vorgabe', () async {
      await db.into(db.rentenangaben).insert(RentenangabenCompanion.insert(person: 'Person 1'));
      await db.customStatement('ALTER TABLE rentenangaben DROP COLUMN wunscheinkommen');
      expect(await _spalten(db, 'rentenangaben'), isNot(contains('wunscheinkommen')));

      await db.transaction(() => db.spalteAnlegen(
            db.createMigrator(),
            db.rentenangaben,
            db.rentenangaben.wunscheinkommen,
          ));

      expect(await _spalten(db, 'rentenangaben'), contains('wunscheinkommen'));
      final zeile = await db.select(db.rentenangaben).getSingle();
      expect(zeile.person, 'Person 1');
      expect(zeile.wunscheinkommen, 0);
    });

    test('eine vorhandene Spalte bleibt mit ihren Werten', () async {
      await db.into(db.rentenangaben).insert(RentenangabenCompanion.insert(
            person: 'Person 1',
            wunscheinkommen: const Value(2400),
          ));
      final vorher = await _inhalt(db);

      await db.transaction(() => db.spalteAnlegen(
            db.createMigrator(),
            db.rentenangaben,
            db.rentenangaben.wunscheinkommen,
          ));

      expect(await _inhalt(db), vorher);
      expect((await db.select(db.rentenangaben).getSingle()).wunscheinkommen, 2400);
    });

    test('ein Listenwert kommt hinten dazu – nur, wenn die Liste ihn nicht führt', () async {
      final bisher = await db.listenwerteVon(Listen.kategorienEinnahmen);

      expect(await db.listenwertAnhaengen(Listen.kategorienEinnahmen, 'Vermietung'), isTrue);
      expect(await db.listenwerteVon(Listen.kategorienEinnahmen), [...bisher, 'Vermietung']);
      final zeile = await (db.select(db.listenwerte)
            ..where((l) =>
                l.liste.equals(Listen.kategorienEinnahmen) & l.wert.equals('Vermietung')))
          .getSingle();
      expect(zeile.position, bisher.length);

      // Gibt es ihn schon, ändert sich nichts – auch nicht seine Position.
      final vorher = await _listenwerte(db);
      expect(await db.listenwertAnhaengen(Listen.kategorienEinnahmen, 'Vermietung'), isFalse);
      expect(await db.listenwertAnhaengen(Listen.kategorienEinnahmen, 'Gehalt'), isFalse);
      expect(await _listenwerte(db), vorher);
    });

    test('nach der größten Position, auch wenn Lücken sind; eine leere Liste beginnt bei 0',
        () async {
      await (db.delete(db.listenwerte)
            ..where((l) => l.liste.equals(Listen.kategorienAusgaben) & l.wert.equals('Wohnen')))
          .go();
      await (db.update(db.listenwerte)
            ..where((l) => l.liste.equals(Listen.kategorienAusgaben) & l.wert.equals('Kinder')))
          .write(const ListenwerteCompanion(position: Value(40)));

      expect(await db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Haustier'), isTrue);
      expect(await db.listenwertAnhaengen('neue_liste', 'Erster'), isTrue);
      expect(await db.listenwertAnhaengen('neue_liste', 'Zweiter'), isTrue);

      final positionen = {
        for (final z in await db.select(db.listenwerte).get())
          if (z.wert == 'Haustier' || z.liste == 'neue_liste') z.wert: z.position,
      };
      expect(positionen, {'Haustier': 41, 'Erster': 0, 'Zweiter': 1});
    });
  });

  group('Grunddaten beim Öffnen', () {
    test('eine neue Datenbank hat genau die Listenwerte und Intervalle der Vorgabe', () async {
      final neu = AppDatenbank(NativeDatabase.memory());
      addTearDown(neu.close);
      expect(await _listenwerte(neu), _vorgabe());
      expect(await _intervalle(neu), listen.intervalle);

      // Auch beim nächsten Öffnen einer Datei kommt nichts doppelt dazu.
      await aendere(const []);
      final wieder = await oeffne();
      expect(await _listenwerte(wieder), _vorgabe());
      expect(await _intervalle(wieder), listen.intervalle);
    });

    test('ein fehlender fester Listenwert und ein fehlendes Intervall kommen wieder – '
        'an der Position der Vorgabe', () async {
      await aendere([
        "DELETE FROM listenwerte WHERE liste = 'zahlungsarten' AND wert = 'Sondertilgung'",
        "DELETE FROM intervalle WHERE intervall = 'halbjährlich'",
        // Vorhandene Zeilen fasst das Nachtragen nicht an.
        "UPDATE listenwerte SET position = 7 WHERE liste = 'zahlungsarten' AND wert = 'Kreditrate'",
        "UPDATE intervalle SET zahlungen_pro_jahr = 13 WHERE intervall = 'monatlich'",
      ]);

      final db = await oeffne();
      final zahlungsarten = {
        for (final z in await (db.select(db.listenwerte)
              ..where((l) => l.liste.equals(Listen.zahlungsarten)))
            .get())
          z.wert: z.position,
      };
      expect(zahlungsarten, {'Kreditrate': 7, 'Sondertilgung': 1, 'Vertragszahlung': 2});
      expect(await _intervalle(db), {...listen.intervalle, 'monatlich': 13});
    });

    test('gelöschte und umbenannte Kategorien und andere Daten des Nutzers bleiben, wie sie sind',
        () async {
      await aendere([
        "DELETE FROM listenwerte WHERE liste = 'kategorien_ausgaben' AND wert = 'Kinder'",
        "UPDATE listenwerte SET wert = 'Strom & Gas' "
            "WHERE liste = 'kategorien_ausgaben' AND wert = 'Energie'",
        "DELETE FROM listenwerte WHERE liste = 'kategorien_einnahmen' AND wert = 'Sonstiges'",
        "DELETE FROM personen WHERE person = 'Person 2'",
        "DELETE FROM parameterwerte WHERE schluessel = 'P_GFB'",
        'DELETE FROM versicherungen WHERE id = 1',
        'DELETE FROM stichworte WHERE id = 1',
        'DELETE FROM konten',
      ]);
      late Map<String, _Zeilen> vorher;

      final db = await oeffne(vorher: (roh) => vorher = _rohinhalt(roh));

      expect(await _inhalt(db), vorher);
      final ausgaben = await db.listenwerteVon(Listen.kategorienAusgaben);
      expect(ausgaben, isNot(contains('Kinder')));
      expect(ausgaben, isNot(contains('Energie')));
      expect(ausgaben, contains('Strom & Gas'));
      expect(await db.listenwerteVon(Listen.kategorienEinnahmen), isNot(contains('Sonstiges')));
    });

    test('eine vollständige Datenbank im heutigen Stand bleibt beim Öffnen unverändert',
        () async {
      File('test/fixtures/schema/finanzplanung-v${AppDatenbank.schema}.sqlite')
          .copySync(datei.path);
      // Einmal geöffnet, hat sie auch alle Einstellungen dieser Version.
      await aendere(const []);
      final bytes = datei.readAsBytesSync();
      late Map<String, _Zeilen> vorher;

      final db = AppDatenbank(NativeDatabase(datei, setup: (roh) => vorher = _rohinhalt(roh)));
      var zu = false;
      addTearDown(() async {
        if (!zu) await db.close();
      });
      await db.customSelect('SELECT 1').get();

      expect(vorher, isNotEmpty);
      expect(await _inhalt(db), vorher);
      expect(db.umstellung, isNull);
      expect(await db.umstellungsbericht(), isNull);
      await db.close();
      zu = true;
      // Nicht einmal die Datei hat sich geändert.
      expect(datei.readAsBytesSync(), bytes);
    });

    test('nach der Umstellung von Stand 14 ist nachgetragen, ohne dass Bericht und Prüfung '
        'etwas melden', () async {
      File('test/fixtures/schema/finanzplanung-v14.sqlite').copySync(datei.path);
      final kopie = AppDatenbank.umstellungskopie(ordner.path, 14, DateTime.now())!;

      final db = await oeffne(vorher: (roh) {
        // Nur beim ersten Öffnen, vor der Umstellung.
        if ((roh.select('PRAGMA user_version').single['user_version'] as int) != 14) return;
        roh.execute("DELETE FROM listenwerte WHERE liste = 'buchungstypen' AND wert = 'Einnahme'");
        roh.execute("DELETE FROM intervalle WHERE intervall = 'jährlich'");
      });

      expect(await db.listenwerteVon(Listen.buchungstypen), listen.buchungstypen);
      expect(await _intervalle(db), listen.intervalle);

      // Der Bericht nennt die Umstellung wie sonst auch.
      final bericht = (await db.umstellungsbericht())!;
      expect(bericht.von, 14);
      expect(bericht.nach, AppDatenbank.schema);
      expect(bericht.kopie, File(kopie).uri.pathSegments.last);
      expect(bericht.ohneKopie, isNull);
      expect(bericht.pruefung, isNull);

      // Die Kopie zeigt den Stand davor, die Prüfung findet nichts.
      final ergebnis = await Umstellungspruefung(db).pruefe(db.umstellung!, kopie: kopie);
      expect(ergebnis.dateiInOrdnung, isTrue);
      expect(ergebnis.verglichen, isTrue);
      expect(ergebnis.abweichungen, isEmpty);
      expect(ergebnis.inOrdnung, isTrue);
      final inKopie = await db.mitAngehaengter(
        kopie,
        (name) => db.customSelect('SELECT COUNT(*) AS n FROM $name.intervalle').getSingle(),
      );
      expect(inKopie.read<int>('n'), listen.intervalle.length - 1);
    });

    test('am Altstand 15, wie Version 1.1.0 ihn hinterlässt, ergänzt das erste Öffnen nur '
        'Einstellungen, die Parameterwerte der Lieferung, leere neue Spalten und neue '
        'Tabellen, leer bis auf das Bestandskonto und die erste Wohnung', () async {
      File('test/fixtures/schema/finanzplanung-v15.sqlite').copySync(datei.path);
      late Map<String, _Zeilen> vorher;

      final db = await oeffne(vorher: (roh) => vorher = _rohinhalt(roh));

      final nachher = await _inhalt(db);
      expect(nachher.keys, containsAll(vorher.keys));
      expect(
        {for (final t in nachher.keys) if (!vorher.containsKey(t)) t: nachher[t]!.length},
        {
          'einnahmenstaende': 0,
          'ausgabenstaende': 0,
          'beitragsaenderungen': 0,
          'budgetstaende': 0,
          'konten': 1,
          'kontoabgleiche': 0,
          'importlaeufe': 0,
          'importverlauf': 0,
          'erledigte_termine': 0,
          'steuererklaerungen': 0,
          'steuerhaushalte': 0,
          'steuerpersonen': 0,
          'steuervorauszahlungen': 0,
          'bewilligungen': 0,
          'objekte': 1,
        },
      );
      for (final tabelle
          in vorher.keys.where((t) => t != 'einstellungen' && t != 'parameterwerte')) {
        // Spalten, die eine spätere Umstellung angehängt hat, stehen leer – bis
        // auf die Zuordnung zur ersten Wohnung und zur ersten Abrechnung.
        final zuordnung = zugeordneteSpalten[tabelle];
        final alt = vorher[tabelle]!;
        expect(nachher[tabelle], hasLength(alt.length), reason: tabelle);
        for (final (i, zeile) in nachher[tabelle]!.indexed) {
          expect({for (final s in alt[i].keys) s: zeile[s]}, alt[i], reason: tabelle);
          expect(
            [
              for (final s in zeile.keys)
                if (!alt[i].containsKey(s) && s != zuordnung) zeile[s],
            ],
            everyElement(isNull),
            reason: tabelle,
          );
          if (zuordnung != null) expect(zeile[zuordnung], 1, reason: tabelle);
        }
      }
      // Die vorhandenen Parameterwerte stehen unverändert vorn, dahinter genau
      // die Werte der Lieferungen, die der Altstand noch nicht hatte.
      final parameterAlt = vorher['parameterwerte']!;
      final parameter = nachher['parameterwerte']!;
      expect(parameter.take(parameterAlt.length), parameterAlt);
      expect(
        {for (final z in parameter.skip(parameterAlt.length)) _parameterzeile(z)},
        _erwarteteParameterzeilen(parameterAlt, _marke(vorher['einstellungen']!)),
      );
      // Die vorhandenen Einstellungen stehen unverändert vorn.
      final einstellungen = nachher['einstellungen']!;
      expect(einstellungen.length, greaterThan(vorher['einstellungen']!.length));
      expect(einstellungen.take(vorher['einstellungen']!.length), vorher['einstellungen']);
    });
  });
}
