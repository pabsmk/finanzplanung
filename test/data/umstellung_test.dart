import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart'
    show BooleanExpressionOperators, OrderingTerm, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart'
    show
        buchungskategorieUmbuchung,
        buchungstypEinnahme,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang,
        kontobewegungAusBuchung;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/konten_repository.dart' show bestandskontoIdLesen;
import 'package:finanzplanung/data/kredite_repository.dart'
    show gezahltVonGemeinsam, zahlungsartKreditrate;
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/data/zahlungen_repository.dart' show kontobewegungAusZahlung;
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/kontoimport/importformat.dart';
import 'package:finanzplanung/domain/konten/konten.dart'
    show kontoVon, kontoartGirokonto, kontoartKreditkarte, kontoartTagesgeld;
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';
import 'rueckweg_stand.dart';

/// Datenbanken mit Beispieldaten, wie die App sie im jeweiligen Stand des
/// Schemas anlegt: `finanzplanung-v14.sqlite` stammt aus Version 1.0.0,
/// `finanzplanung-v15.sqlite` aus Version 1.1.0, `finanzplanung-v16.sqlite`
/// mit liquiden Mitteln, Kontostand und Sparzielen am Monatsstand,
/// `finanzplanung-v17.sqlite` mit den neuen Spalten der archivierten Jahre –
/// mit dem Jahresblatt in `Jahre` und den Werten 2027,
/// `finanzplanung-v18.sqlite` mit Betrags- und Beitragsänderungen und den neuen
/// Angaben am Vertrag,
/// `finanzplanung-v19.sqlite` mit einer Budgetänderung und einem Stichwort mit
/// gemerktem Vertrag.
/// `finanzplanung-v20.sqlite` mit Konten, Abgleichen, Einlesevorgängen und
/// Importverlauf und allen Kontospalten.
/// `finanzplanung-v21.sqlite` mit erledigten Terminen, wiederkehrenden eigenen
/// Terminen mit Notiz und einem einmaligen Posten mit „bezahlt am“ und
/// tatsächlichem Betrag.
/// `finanzplanung-v22.sqlite` mit Steuererklärungen, Angaben je Steuerjahr und
/// Person, Vorauszahlungen, Bewilligungen und festgehaltenen § 35a-Belegen.
/// `finanzplanung-v23.sqlite` mit drei Wohnungen, vier Abrechnungen der
/// Nebenkosten – eine davon berichtigt – und einem Wert in jeder neuen Spalte.
/// Mit jedem neuen Stand kommt eine Datei dazu (siehe README, „Umstellung der
/// Datenbank“).
final _altstaende = Directory('test/fixtures/schema')
    .listSync()
    .whereType<File>()
    .where((datei) => datei.path.endsWith('.sqlite'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

typedef _Zeilen = List<Map<String, Object?>>;

/// Grunddaten, die das Öffnen hinter den Zeilen von vorher anhängt.
const _wachsenBeimOeffnen = {'einstellungen', 'parameterwerte'};

/// Uhr, mit der die Altstände geöffnet werden – damit der Tag „offen ab“ nicht
/// vom Tag abhängt, an dem der Test läuft.
final _uhrBeimOeffnen = DateTime(2027, 3, 15, 10);

/// Einstellungen, die nach dem Öffnen nicht auf ihrer Vorgabe stehen: Die
/// Lieferung der Parameter setzt ihre Marke, und den Tag „offen ab“ legt das
/// Öffnen mit dem Tag der Uhr an – es sei denn, er steht schon in den
/// Einstellungen [vorher]; dann bleibt er.
Map<String, Object?> _nachDemOeffnen(_Zeilen vorher) {
  final offenAb = Einstellung.einmaligOffenAb.schluessel;
  return {
    Einstellung.parameterLieferung.schluessel: '${parameterlieferungen.last.nummer}',
    offenAb: {for (final z in vorher) z['schluessel']: z['wert']}[offenAb] ?? '2027-03-15',
  };
}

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

String _name(File datei) => datei.uri.pathSegments.last;

File _altstand(int stand) =>
    _altstaende.singleWhere((datei) => _name(datei) == 'finanzplanung-v$stand.sqlite');

/// Stand des Schemas aus dem Dateikopf – ohne die Datei als Datenbank zu öffnen.
int _stand(File datei) {
  final kopf = datei.openSync();
  try {
    final bytes = kopf.readSync(100);
    return bytes[60] << 24 | bytes[61] << 16 | bytes[62] << 8 | bytes[63];
  } finally {
    kopf.closeSync();
  }
}

/// Was vor einer Umstellung in [ordner] entstanden ist: die Kopien – und, was
/// von einer angefangenen liegen geblieben wäre.
List<File> _kopien(Directory ordner) => ordner
    .listSync()
    .whereType<File>()
    .where((datei) => _name(datei).startsWith('finanzplanung-vor-update-'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

String _sql(String text) => text.replaceAll("'", "''");

/// Abfrage nach den Tabellen der Datenbank [schema] – ohne die von SQLite.
String _tabellen([String schema = 'main']) => 'SELECT name, sql FROM $schema.sqlite_master '
    "WHERE type = 'table' AND name NOT LIKE 'sqlite_%'";

/// Die Zeilen von [tabelle] in der Datenbank [schema] der offenen Verbindung.
Future<_Zeilen> _zeilen(AppDatenbank db, String tabelle, [String schema = 'main']) async => [
      for (final zeile
          in await db.customSelect('SELECT * FROM $schema."$tabelle" ORDER BY rowid').get())
        Map.of(zeile.data),
    ];

/// Was an der Verbindung hängt – gewöhnlich nur die Datenbank selbst. Den
/// Zwischenspeicher `temp` legt SQLite nach Bedarf selbst an; er zählt nicht.
Future<List<Object?>> _angehaengt(AppDatenbank db) async => [
      for (final zeile in await db.customSelect('PRAGMA database_list').get())
        if (zeile.data['name'] != 'temp') zeile.data['name'],
    ];

/// Überschreibt in [datei] die erste Seite von [tabelle] – wie ein Schaden auf
/// der Platte. Die Datei darf dabei nicht geöffnet sein.
Future<void> _zerstoere(File datei, String tabelle) async {
  late int seite, groesse;
  final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
    seite = roh.select("SELECT rootpage FROM sqlite_master WHERE name = '$tabelle'").single[
        'rootpage'] as int;
    groesse = roh.select('PRAGMA page_size').single['page_size'] as int;
  }));
  await db.customSelect('SELECT 1').get();
  await db.close();
  final griff = datei.openSync(mode: FileMode.append);
  try {
    griff.setPositionSync((seite - 1) * groesse);
    griff.writeFromSync(List.filled(groesse, 0));
  } finally {
    griff.closeSync();
  }
}

/// Aufbau der Datenbank: alles, was sie selbst anlegt, mit der Anweisung dazu
/// (dort stehen auch eindeutige Schlüssel, Verweise und Bedingungen), und je
/// Tabelle die Spalten mit Typ, Pflicht, Vorgabe und Schlüssel.
Future<Map<String, Object>> _aufbau(AppDatenbank db) async {
  final eintraege = await db
      .customSelect("SELECT type, name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")
      .get();
  Future<Map<String, String>> spalten(Object? tabelle) async => {
        for (final s in await db.customSelect('PRAGMA table_info("$tabelle")').get())
          '${s.data['name']}':
              '${s.data['type']} ${s.data['notnull']} ${s.data['dflt_value']} ${s.data['pk']}',
      };
  return {
    for (final e in eintraege)
      '${e.data['type']} ${e.data['name']}': {
        'Anweisung': e.data['sql'],
        if (e.data['type'] == 'table') 'Spalten': await spalten(e.data['name']),
      },
  };
}

/// Eine Datenbank, bei der rund um das Schreiben der Kopie etwas
/// dazwischenkommt – so, wie wenn die App ein zweites Mal gestartet wurde.
class _MitZweitemStart extends AppDatenbank {
  _MitZweitemStart(super.e, {this.vorher, this.nachher});

  /// Anweisung, die unmittelbar vor der Kopie läuft.
  final String? vorher;

  /// Was geschieht, sobald die Kopie geschrieben ist.
  final void Function()? nachher;

  @override
  Future<void> customStatement(String statement, [List<dynamic>? args]) async {
    final kopie = statement.startsWith('VACUUM INTO');
    if (kopie && vorher != null) await super.customStatement(vorher!);
    await super.customStatement(statement, args);
    if (kopie) nachher?.call();
  }
}

/// Die App einen Stand vor diesem: Sie öffnet mit derselben Prüfung, kennt aber
/// den neuen Stand nicht.
class _VorigerStand extends AppDatenbank {
  _VorigerStand(super.e);

  @override
  int get schemaVersion => AppDatenbank.schema - 1;
}

/// Rückrufe für das Hintergrund-Isolate. Sie stehen hier oben, weil sie
/// dorthin geschickt werden und nichts aus einem Test mitnehmen dürfen.
void _fremdeTabelleAnlegen(dynamic roh) =>
    roh.execute('CREATE TABLE preisstaende (id INTEGER NOT NULL PRIMARY KEY)');

void _fremdeTabelleEntfernen(dynamic roh) => roh.execute('DROP TABLE preisstaende');

void _neuerenStandSetzen(dynamic roh) =>
    roh.execute('PRAGMA user_version = ${AppDatenbank.schema + 1}');

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-umstellung'));
  // Zuletzt angemeldet läuft zuerst: Die Tests schließen ihre Datenbank vorher.
  tearDown(() => ordner.deleteSync(recursive: true));

  /// Legt den Altstand [stand] als Datenbank der App in den Testordner.
  File lege(int stand) =>
      _altstand(stand).copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  String ersteKopie(int stand) =>
      AppDatenbank.umstellungskopie(ordner.path, stand, DateTime.now())!;

  /// Der vorläufige Name, unter dem dieser Prozess [kopie] schreibt.
  String teil(String kopie) => '$kopie.$pid.teil';

  test('zu jedem Stand des Schemas seit Version 1.0.0 liegt ein Altstand vor', () {
    expect(_altstaende.map(_name), [
      for (var stand = 14; stand <= AppDatenbank.schema; stand++) 'finanzplanung-v$stand.sqlite',
    ]);
    for (final datei in _altstaende) {
      expect('finanzplanung-v${_stand(datei)}.sqlite', _name(datei));
      expect(AppDatenbank.standImKopf(datei.path), _stand(datei));
    }
  });

  for (final vorlage in _altstaende) {
    test('${_name(vorlage)} kommt ohne Verlust auf den heutigen Stand', () async {
      final stand = _stand(vorlage);
      final datei = lege(stand);
      final kopie = ersteKopie(stand);
      final vorher = <String, _Zeilen>{};
      final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
        for (final tabelle in roh.select(_tabellen())) {
          final name = tabelle['name'] as String;
          vorher[name] = [
            for (final zeile in roh.select('SELECT * FROM "$name" ORDER BY rowid')) Map.of(zeile),
          ];
        }
      }), uhr: () => _uhrBeimOeffnen);
      addTearDown(db.close);

      // Die Datenbank öffnet sich – und stellt sich um – mit der ersten Abfrage.
      await db.customSelect('SELECT 1').get();
      expect(vorher, isNotEmpty);
      // Ab Stand 15 hat der Altstand in jeder Tabelle Zeilen – sonst prüfte
      // der Vergleich unten für diese Tabelle nichts.
      if (stand >= 15) {
        expect([for (final e in vorher.entries) if (e.value.isEmpty) e.key], isEmpty);
      }
      final nachDemOeffnen = _nachDemOeffnen(vorher['einstellungen']!);
      // Der Altstand 22 bringt den Tag „offen ab“ mit.
      expect(
        nachDemOeffnen[Einstellung.einmaligOffenAb.schluessel],
        stand < 22 ? '2027-03-15' : '2026-01-01',
      );

      // Jede Zeile von vorher ist noch da, mit denselben Werten in allen
      // Spalten, die es vorher und nachher gibt.
      for (final tabelle in vorher.entries) {
        final nachher = await _zeilen(db, tabelle.key);
        if (_wachsenBeimOeffnen.contains(tabelle.key)) {
          // Was der Altstand noch nicht kannte, trägt die App beim Öffnen
          // nach – hinter den Zeilen von vorher.
          expect(nachher.length, greaterThanOrEqualTo(tabelle.value.length));
        } else {
          expect(nachher, hasLength(tabelle.value.length), reason: tabelle.key);
        }
        for (var i = 0; i < tabelle.value.length; i++) {
          final alt = tabelle.value[i];
          // Den Bericht der Umstellung und die Marken schreibt das Öffnen
          // selbst; um sie geht es weiter unten.
          if (tabelle.key == 'einstellungen' &&
              (alt['schluessel'] == Einstellung.umstellungsbericht.schluessel ||
                  nachDemOeffnen.containsKey(alt['schluessel']))) {
            continue;
          }
          final gemeinsam = alt.keys.where(nachher[i].containsKey);
          expect(gemeinsam, isNotEmpty, reason: tabelle.key);
          expect(
            {for (final spalte in gemeinsam) spalte: nachher[i][spalte]},
            {for (final spalte in gemeinsam) spalte: alt[spalte]},
            reason: '${tabelle.key}, Zeile ${i + 1}',
          );
        }
      }

      // Aus jedem älteren Stand entsteht genau eine Wohnung; zu ihr gehören
      // alle Zähler und die Abrechnung, zu dieser alle Kostenarten.
      if (stand < 23) {
        final wohnung = await ersteWohnung(db);
        for (final (tabelle, ziel) in [
          ('zaehler', wohnung),
          ('nebenkosteneckdaten', wohnung),
          ('nebenkostenpositionen', 1),
        ]) {
          expect(
            {for (final z in await _zeilen(db, tabelle)) z[zugeordneteSpalten[tabelle]]},
            {ziel},
            reason: tabelle,
          );
        }
      }

      // Hinter den Parameterwerten von vorher stehen genau die Werte der
      // Lieferungen, die der Altstand noch nicht hatte.
      final parameterVorher = vorher['parameterwerte']!;
      final parameterErwartet =
          _erwarteteParameterzeilen(parameterVorher, _marke(vorher['einstellungen']!));
      expect(
        {
          for (final zeile
              in (await _zeilen(db, 'parameterwerte')).skip(parameterVorher.length))
            _parameterzeile(zeile),
        },
        parameterErwartet,
      );

      // Im heutigen Stand gibt es nichts umzustellen; nachgetragen werden nur
      // Einstellungen, die nach dem Altstand dazukamen, und die Parameterwerte
      // der späteren Lieferungen – jeder einmal.
      if (stand == AppDatenbank.schema) {
        final bekannteSchluessel = {
          for (final zeile in vorher['einstellungen']!) zeile['schluessel'],
        };
        final neueEinstellungen = {
          for (final e in Einstellung.values)
            if (!bekannteSchluessel.contains(e.schluessel)) e.schluessel,
        };
        expect(neueEinstellungen, isEmpty);
        for (final tabelle in vorher.entries) {
          final dazu = switch (tabelle.key) {
            'parameterwerte' => parameterErwartet.length,
            'einstellungen' => neueEinstellungen.length,
            _ => 0,
          };
          expect(
            await _zeilen(db, tabelle.key),
            hasLength(tabelle.value.length + dazu),
            reason: tabelle.key,
          );
        }
      }

      // Dazugekommen sind genau die Einstellungen, die der Altstand noch nicht
      // kannte – mit ihrer Vorgabe, die Marken mit dem Stand nach dem Öffnen.
      // Der Bericht der Umstellung ist kein fester Wert; um ihn geht es weiter
      // unten.
      final einstellungen = await _zeilen(db, 'einstellungen');
      final bekannt = {for (final zeile in vorher['einstellungen']!) zeile['schluessel']};
      bool nachgetragen(Object? schluessel) =>
          !bekannt.contains(schluessel) && schluessel != Einstellung.umstellungsbericht.schluessel;
      expect(
        {
          for (final zeile in einstellungen)
            if (nachgetragen(zeile['schluessel'])) zeile['schluessel']: zeile['wert'],
        },
        {
          for (final e in Einstellung.values)
            if (nachgetragen(e.schluessel))
              e.schluessel: nachDemOeffnen[e.schluessel] ?? e.vorgabe,
        },
      );
      expect(
        {
          for (final zeile in einstellungen)
            if (nachDemOeffnen.containsKey(zeile['schluessel']))
              zeile['schluessel']: zeile['wert'],
        },
        nachDemOeffnen,
      );

      // Der Aufbau gleicht dem einer neu angelegten Datenbank, und die Datei
      // ist in Ordnung.
      final neu = AppDatenbank(NativeDatabase.memory());
      addTearDown(neu.close);
      expect(await _aufbau(db), await _aufbau(neu));
      expect(_stand(datei), AppDatenbank.schema);
      expect(
        (await db.customSelect('PRAGMA integrity_check').getSingle()).data.values.single,
        'ok',
      );
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);

      // Vor einer Umstellung entsteht genau eine Kopie – mit dem Inhalt von vorher.
      final kopien = _kopien(ordner);
      if (stand == AppDatenbank.schema) {
        expect(kopien, isEmpty);
        // Ohne Umstellung gibt es nichts zu berichten.
        expect(db.umstellung, isNull);
        expect(await db.umstellungsbericht(), isNull);
      } else {
        expect(kopien.map((k) => k.path), [kopie]);
        expect(_stand(kopien.single), stand);
        // Der Bericht nennt sie – an der Verbindung und, bis die App ihn
        // gemeldet hat, in der Datei. Geprüft ist noch nichts.
        for (final bericht in [db.umstellung!, (await db.umstellungsbericht())!]) {
          expect(bericht.von, stand);
          expect(bericht.nach, AppDatenbank.schema);
          expect(bericht.kopie, _name(File(kopie)));
          expect(bericht.ohneKopie, isNull);
          expect(bericht.pruefung, isNull);
        }
        await db.customStatement("ATTACH DATABASE '${_sql(kopie)}' AS kopie");
        final tabellen = await db.customSelect(_tabellen('kopie')).get();
        expect({for (final t in tabellen) t.data['name']}, vorher.keys.toSet());
        for (final tabelle in vorher.entries) {
          expect(await _zeilen(db, tabelle.key, 'kopie'), tabelle.value, reason: tabelle.key);
        }
        await db.customStatement('DETACH DATABASE kopie');

        // Die Prüfung der App kommt zum selben Schluss. Ändert ein künftiger
        // Schritt die Zahl der Einträge, ohne es in `absichtlich` zu sagen,
        // fällt es hier auf.
        final ergebnis = await Umstellungspruefung(db).pruefe(db.umstellung!, kopie: kopie);
        expect(ergebnis.dateiInOrdnung, isTrue);
        expect(ergebnis.verglichen, isTrue);
        expect(ergebnis.abweichungen, isEmpty);
        expect(ergebnis.inOrdnung, isTrue);
        expect(await _angehaengt(db), ['main']);
      }
    });
  }

  test('1.0.0: Die Preise der Zähler stehen danach im ersten Preisstand', () async {
    final db = AppDatenbank(NativeDatabase(lege(14)));
    addTearDown(db.close);
    final repo = ZaehlerRepository(db);

    final zaehler = await repo.beobachteZaehler().first;
    expect(zaehler.map((z) => (z.id, z.name, z.preisInCent)), [
      (1, 'Strom Haushalt', true),
      (2, 'Kaltwasser', false),
      (3, 'Gas Heizung', false),
    ]);
    final staende = (await repo.beobachtePreisstaende().first)
      ..sort((a, b) => a.zaehlerId.compareTo(b.zaehlerId));
    expect(staende.map((p) => (p.zaehlerId, p.gueltigAb, p.anbieter, p.abschlagMonat)), [
      (1, DateTime.utc(2026, 6, 1), 'Stadtwerke Musterstadt', 95.0),
      (2, DateTime.utc(2026, 1, 1), 'Wasserwerk Musterstadt', 35.0),
      (3, DateTime.utc(2026, 1, 1), 'Stadtwerke Musterstadt', 110.0),
    ]);
    final teile = await repo.beobachtePreisbestandteile().first;
    final jeZaehler = {
      for (final stand in staende)
        stand.zaehlerId: [
          for (final teil in teile)
            if (teil.preisstandId == stand.id) (teil.bezeichnung, teil.art, teil.betrag),
        ],
    };
    expect(jeZaehler, {
      1: [('Arbeitspreis', 'einheit', 0.32), ('Grundpreis', 'monat', 12.5)],
      2: [('Arbeitspreis', 'einheit', 4.2), ('Grundpreis', 'monat', 8.0)],
      3: [('Arbeitspreis', 'einheit', 1.15), ('Grundpreis', 'monat', 14.0)],
    });
  });

  for (final stand in [14, 15]) {
    test('Stand $stand: Die Monatsstände bleiben, die neuen Spalten stehen leer', () async {
      final db = AppDatenbank(NativeDatabase(lege(stand)));
      addTearDown(db.close);

      final staende = await db.select(db.vermoegensstaende).get();
      expect(staende, hasLength(11));
      expect(staende.last.monat, DateTime.utc(2026, 11, 30));
      expect((staende.last.vermoegen, staende.last.schulden), (71250.0, 11740.39));
      for (final s in staende) {
        expect([s.liquide, s.kontostand, s.sparziele, s.automatischAm], everyElement(isNull));
      }
      expect(await db.einstellung(Einstellung.jahresendstandJahr), '');
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
    });
  }

  test('Stand 16: Die festgehaltenen Beträge und die Kennzeichnung kommen zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(16)));
    addTearDown(db.close);

    final staende = {for (final s in await db.select(db.vermoegensstaende).get()) s.monat: s};
    final november = staende[DateTime.utc(2026, 11, 30)]!;
    expect(
      (november.liquide, november.kontostand, november.sparziele, november.automatischAm),
      (18450.25, null, 6300.0, DateTime.utc(2026, 12, 1)),
    );
    final oktober = staende[DateTime.utc(2026, 10, 31)]!;
    expect(
      (oktober.liquide, oktober.kontostand, oktober.sparziele, oktober.automatischAm),
      (17980.4, 2315.87, 6050.0, null),
    );
    expect(
      [
        for (final s in staende.values)
          if (s.monat.isBefore(DateTime.utc(2026, 10, 1))) s.liquide ?? s.automatischAm,
      ],
      everyElement(isNull),
    );
  });

  for (final stand in [14, 15, 16]) {
    test('Stand $stand: Die abgeschlossenen Jahre bleiben, die neuen Spalten stehen leer',
        () async {
      late _Zeilen vorher;
      final db = AppDatenbank(NativeDatabase(lege(stand), setup: (roh) {
        vorher = [for (final z in roh.select('SELECT * FROM jahre ORDER BY jahr')) Map.of(z)];
      }));
      addTearDown(db.close);

      final jahre = (await db.select(db.jahre).get())..sort((a, b) => a.jahr.compareTo(b.jahr));
      expect(jahre.map((j) => j.jahr), [2022, 2023, 2024, 2025]);
      final nachher = [
        for (final z in await db.customSelect('SELECT * FROM jahre ORDER BY jahr').get())
          Map.of(z.data),
      ];
      for (final (i, zeile) in jahre.indexed) {
        final alt = vorher[i];
        expect({for (final s in alt.keys) s: nachher[i][s]}, alt, reason: '${zeile.jahr}');
        expect(nachher[i].keys.where((s) => !alt.containsKey(s)), hasLength(23));
        expect(
          [
            zeile.planEinnahmen,
            zeile.planAusgaben,
            zeile.planAbrechnungen,
            zeile.istEinnahmen,
            zeile.istAusgaben,
            zeile.istMonate,
            zeile.quelle,
            zeile.istMaske,
            zeile.werteVonHand,
            zeile.tilgung,
            zeile.versicherungsbeitraege,
            zeile.liquide,
            zeile.sparzieleAngespart,
            zeile.anfangssaldo,
            zeile.kontostandPlan,
            zeile.kontostandIst,
            zeile.standZum,
            zeile.abgeschlossenAm,
            zeile.steuerSchaetzung,
            zeile.steuerVorlaeufig,
            zeile.nebenkostenSchaetzung,
            zeile.nebenkostenVorlaeufig,
            zeile.kontostandQuelle,
          ],
          everyElement(isNull),
          reason: '${zeile.jahr}',
        );
        // Ohne Wert heißt das Kennzeichen „nein“.
        expect(zeile.steuerVorlaeufig ?? false, isFalse);
      }
      expect(await db.einstellung(Einstellung.abschlussVorher), '');
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
    });
  }

  test('Stand 17: Jahresblatt und Werte 2027 kommen zurück', () async {
    late _Zeilen jahreVorher, parameterVorher;
    late Map<Object?, Object?> einstellungenVorher;
    final db = AppDatenbank(NativeDatabase(lege(17), setup: (roh) {
      jahreVorher = [for (final z in roh.select('SELECT * FROM jahre ORDER BY jahr')) Map.of(z)];
      parameterVorher = [
        for (final z in roh.select('SELECT * FROM parameterwerte ORDER BY rowid')) Map.of(z),
      ];
      einstellungenVorher = {
        for (final z in roh.select('SELECT schluessel, wert FROM einstellungen'))
          z['schluessel']: z['wert'],
      };
    }));
    addTearDown(db.close);

    final jahre = (await db.select(db.jahre).get())..sort((a, b) => a.jahr.compareTo(b.jahr));
    expect(jahre.map((j) => j.jahr), [2022, 2023, 2024, 2025]);
    final nachher = [
      for (final z in await db.customSelect('SELECT * FROM jahre ORDER BY jahr').get())
        Map.of(z.data),
    ];
    // Keine Spalte hat sich beim Öffnen verändert; dazu kam nur die leere
    // Quelle des Kontostands.
    expect(nachher, hasLength(jahreVorher.length));
    expect(
      [
        for (final (i, z) in nachher.indexed) {for (final s in jahreVorher[i].keys) s: z[s]},
      ],
      jahreVorher,
    );
    expect(
      [for (final z in nachher) z.keys.toSet()],
      everyElement({...jahreVorher.first.keys, 'kontostand_quelle'}),
    );
    expect([for (final z in nachher) z['kontostand_quelle']], everyElement(isNull));

    List<Object?> neueSpalten(JahrZeile z) => [
          z.planEinnahmen,
          z.planAusgaben,
          z.planAbrechnungen,
          z.istEinnahmen,
          z.istAusgaben,
          z.istMonate,
          z.quelle,
          z.istMaske,
          z.werteVonHand,
          z.tilgung,
          z.versicherungsbeitraege,
          z.liquide,
          z.sparzieleAngespart,
          z.anfangssaldo,
          z.kontostandPlan,
          z.kontostandIst,
          z.standZum,
          z.abgeschlossenAm,
          z.steuerSchaetzung,
          z.steuerVorlaeufig,
          z.nebenkostenSchaetzung,
          z.nebenkostenVorlaeufig,
        ];
    // Die nachgetragenen Jahre haben nichts vom Abschluss …
    for (final zeile in jahre.take(3)) {
      expect(neueSpalten(zeile), everyElement(isNull), reason: '${zeile.jahr}');
    }
    // … 2025 hat alles, was das Jahresblatt zeigt, neben seinen Summen.
    final j2025 = jahre.last;
    expect(neueSpalten(j2025), [
      81200.0,
      66900.0,
      -180.0,
      81655.4,
      67012.85,
      12,
      'ist_plus_plan',
      511,
      true,
      4820.5,
      2140.0,
      17250.0,
      5800.0,
      2100.0,
      2350.0,
      2315.87,
      DateTime.utc(2025, 12, 31),
      DateTime.utc(2026, 2, 14),
      820.0,
      true,
      -150.0,
      false,
    ]);
    expect(archivquelleAus(j2025.quelle), Archivquelle.istPlusPlan);
    expect(monateInMaske(j2025.istMaske!), 9);
    expect(
      (j2025.einnahmen, j2025.ausgaben, j2025.gesamtvermoegen, j2025.schulden),
      (80400.0, 49900.0, 63100.0, 21800.0),
    );

    // Der Merkwert gehört zum Abschluss von 2025 – so, wie die App ihn schreibt.
    final merkwert = await db.einstellung(Einstellung.abschlussVorher);
    expect(
      merkwert,
      '{"version":1,"jahr":2025,"planjahr":"2025","anfangssaldo":"2100.0",'
      '"steuerjahr":"","checklisteJahr":"","abgeschlossenAm":"2026-02-14",'
      '"zeileBisher":null}',
    );
    final abschluss = Abschlussvorher.ausJson(merkwert)!;
    expect(abschluss.jahr, 2025);
    expect(abschluss.abgeschlossenAm, j2025.abgeschlossenAm);
    expect(abschluss.zeileBisher, isNull);

    // Die Werte 2027 hat schon das Anlegen eingetragen: jeder Wert der
    // Lieferung genau einmal, die Marken auf dieser Lieferung.
    expect(einstellungenVorher[Einstellung.parameterLieferung.schluessel], '2');
    expect(einstellungenVorher[Einstellung.parameterLieferungGemeldet.schluessel], '2');
    final werte2027 = [
      for (final z in parameterVorher)
        if (z['gueltig_ab_jahr'] == 2027) (z['schluessel'], (z['wert'] as num).toDouble()),
    ];
    expect(werte2027, hasLength(steuerparameter2027.length));
    final geliefert = {for (final w in steuerparameter2027) w.schluessel: w.wert};
    for (final (schluessel, wert) in werte2027) {
      expect(_gleicherWert(wert, geliefert[schluessel]!), isTrue, reason: '$schluessel');
    }
    expect({for (final (schluessel, _) in werte2027) schluessel}, geliefert.keys.toSet());
    expect(
      await db.einstellung(Einstellung.parameterLieferung),
      '${parameterlieferungen.last.nummer}',
    );
    expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
  });

  for (final stand in [14, 15, 16, 17]) {
    test('Stand $stand: Die Verträge bleiben, die neuen Spalten und Tabellen stehen leer',
        () async {
      late _Zeilen vorher;
      final db = AppDatenbank(NativeDatabase(lege(stand), setup: (roh) {
        vorher = [for (final z in roh.select('SELECT * FROM vertraege ORDER BY id')) Map.of(z)];
        // Ein schon geteilter Posten, wie ihn „Betrag ändern ab …“ bisher
        // hinterließ: zwei Zeilen, die eine endet am Tag vor der anderen.
        roh.execute(
          'INSERT INTO einnahmen (bezeichnung, kategorie, betrag, intervall, beginn, ende, notiz) '
          "VALUES ('Altersrente', 'Rente', 1086.86, 'monatlich', '2025-06-01', '2026-06-30', ''), "
          "('Altersrente', 'Rente', 1100, 'monatlich', '2026-07-01', NULL, '')",
        );
      }));
      addTearDown(db.close);

      // Die Datenbank öffnet sich – und stellt sich um – mit der ersten Abfrage.
      await db.customSelect('SELECT 1').get();
      expect(vorher, isNotEmpty);
      final nachher = [
        for (final z in await db.customSelect('SELECT * FROM vertraege ORDER BY id').get())
          Map.of(z.data),
      ];
      expect(nachher, hasLength(vorher.length));
      for (final (i, alt) in vorher.indexed) {
        expect({for (final s in alt.keys) s: nachher[i][s]}, alt, reason: '${alt['name']}');
        final neu = {
          for (final e in nachher[i].entries)
            if (!alt.containsKey(e.key)) e.key: e.value,
        };
        expect(neu.keys, [
          'endet_am',
          'notiz',
          'jederzeit_kuendbar',
          'frist_geprueft_bis',
          'kuendigungsfrist_tage',
          'laufzeit_ab',
          'betragstoleranz',
          'zielkonto_id',
          'objekt_id',
        ]);
        expect(neu.values, everyElement(isNull), reason: '${alt['name']}');
      }
      final vertraege = await db.select(db.vertraege).get();
      expect(vertraege, hasLength(vorher.length));
      for (final v in vertraege) {
        expect(
          [
            v.endetAm,
            v.notiz,
            v.jederzeitKuendbar,
            v.fristGeprueftBis,
            v.kuendigungsfristTage,
            v.laufzeitAb,
            v.betragstoleranz,
            v.zielkontoId,
            v.objektId,
          ],
          everyElement(isNull),
          reason: v.name,
        );
      }

      expect(await db.select(db.einnahmenstaende).get(), isEmpty);
      expect(await db.select(db.ausgabenstaende).get(), isEmpty);
      expect(await db.select(db.beitragsaenderungen).get(), isEmpty);
      // Aus dem geteilten Posten wird kein Stand: Es bleiben zwei Zeilen.
      final renten = await (db.select(db.einnahmen)
            ..where((e) => e.bezeichnung.equals('Altersrente'))
            ..orderBy([(e) => OrderingTerm.asc(e.id)]))
          .get();
      expect(
        [for (final e in renten) (e.kategorie, e.betrag, e.intervall, e.beginn, e.ende, e.notiz)],
        [
          ('Rente', 1086.86, 'monatlich', DateTime.utc(2025, 6, 1), DateTime.utc(2026, 6, 30), ''),
          ('Rente', 1100.0, 'monatlich', DateTime.utc(2026, 7, 1), null, ''),
        ],
      );
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
    });
  }

  test('Stand 18: Verläufe und Vertragsangaben kommen zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(18)));
    addTearDown(db.close);

    final gehalt = await (db.select(db.einnahmen)
          ..where((e) => e.bezeichnung.equals('Nettogehalt Person 1')))
        .getSingle();
    expect(
      [
        for (final s in await db.select(db.einnahmenstaende).get())
          (s.einnahmeId, s.gueltigAb, s.betrag),
      ],
      [(gehalt.id, DateTime.utc(2026, 7, 1), 3320.0)],
    );
    final miete = await (db.select(db.ausgaben)..where((a) => a.bezeichnung.equals('Warmmiete')))
        .getSingle();
    expect(
      [
        for (final s in await db.select(db.ausgabenstaende).get())
          (s.ausgabeId, s.gueltigAb, s.betrag),
      ],
      [(miete.id, DateTime.utc(2027, 1, 1), 1190.0)],
    );
    final vertraege = {for (final v in await db.select(db.vertraege).get()) v.name: v};
    expect(
      [
        for (final b in await db.select(db.beitragsaenderungen).get())
          (b.vertragId, b.gueltigAb, b.betrag, b.erhoehungDurchAnbieter),
      ],
      [(vertraege['Strom']!.id, DateTime.utc(2027, 1, 1), 105.0, true)],
    );

    List<Object?> angaben(VertragZeile v) => [
          v.endetAm,
          v.notiz,
          v.jederzeitKuendbar,
          v.fristGeprueftBis,
          v.kuendigungsfristTage,
          v.laufzeitAb,
          v.betragstoleranz,
        ];
    final erwartet = <String, List<Object?>>{
      'Zeitschriften-Abo': [
        DateTime.utc(2026, 12, 31),
        'Kündigung bestätigt am 28.11.2026',
        null,
        null,
        null,
        null,
        null,
      ],
      'Streaming-Abo': [null, null, true, null, null, null, null],
      'Internet & Festnetz': [null, null, null, DateTime.utc(2027, 1, 31), null, null, null],
      'Strom': [null, null, null, null, 14, null, null],
      'Privathaftpflicht': [null, null, null, null, null, DateTime.utc(2024, 1, 1), null],
      'Mobilfunk Person 1': [null, null, null, null, null, null, 5.0],
    };
    expect(vertraege.keys, containsAll(erwartet.keys));
    for (final v in vertraege.values) {
      expect(
        angaben(v),
        erwartet[v.name] ?? List<Object?>.filled(7, null),
        reason: v.name,
      );
    }
    expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
  });

  for (final stand in [14, 15, 16, 17, 18]) {
    test('Stand $stand: Stichwörter bleiben, ihre neuen Spalten stehen leer, '
        'Budgetänderungen gibt es keine', () async {
      late _Zeilen vorher;
      final db = AppDatenbank(NativeDatabase(lege(stand), setup: (roh) {
        vorher = [for (final z in roh.select('SELECT * FROM stichworte ORDER BY id')) Map.of(z)];
      }));
      addTearDown(db.close);

      // Die Datenbank öffnet sich – und stellt sich um – mit der ersten Abfrage.
      await db.customSelect('SELECT 1').get();
      expect(vorher, isNotEmpty);
      final nachher = [
        for (final z in await db.customSelect('SELECT * FROM stichworte ORDER BY id').get())
          Map.of(z.data),
      ];
      expect(nachher, hasLength(vorher.length));
      for (final (i, alt) in vorher.indexed) {
        expect({for (final s in alt.keys) s: nachher[i][s]}, alt, reason: '${alt['stichwort']}');
      }
      final stichworte = await db.select(db.stichworte).get();
      expect(stichworte, hasLength(vorher.length));
      for (final s in stichworte) {
        expect(
          (s.zahlungsart, s.zuordnung, s.gegenkontoId, s.nurText, s.keinUebertrag),
          (null, null, null, null, null),
          reason: s.stichwort,
        );
      }
      expect(await db.select(db.budgetstaende).get(), isEmpty);
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
      expect(AppDatenbank.schema, 23);
    });
  }

  test('Stand 19: Budgetänderung und Zuordnung am Stichwort kommen zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(19)));
    addTearDown(db.close);

    expect(
      [
        for (final b in await db.select(db.budgetstaende).get())
          (b.kategorie, b.gueltigAb, b.betrag),
      ],
      [('Lebensmittel', DateTime.utc(2027, 1, 1), 750.0)],
    );
    final stichworte = await db.select(db.stichworte).get();
    expect(stichworte.where((s) => s.stichwort == 'Stadtwerke'), hasLength(1));
    for (final s in stichworte) {
      expect(
        (s.zahlungsart, s.zuordnung),
        s.stichwort == 'Stadtwerke' ? (zahlungsartVertrag, 'Strom') : (null, null),
        reason: s.stichwort,
      );
    }
    expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
  });

  test('nach der Umstellung schreibt das nächste Öffnen nichts', () async {
    final datei = lege(16);
    final erstes = AppDatenbank(NativeDatabase(datei));
    await erstes.customSelect('SELECT 1').get();
    expect(erstes.umstellung, isNotNull);
    await erstes.close();
    final bytes = datei.readAsBytesSync();

    final zweites = AppDatenbank(NativeDatabase(datei));
    await zweites.customSelect('SELECT 1').get();
    expect(zweites.umstellung, isNull);
    await zweites.close();

    expect(_stand(datei), AppDatenbank.schema);
    expect(datei.readAsBytesSync(), bytes);
  });

  test('bricht die Umstellung ab, bleibt die Datenbank im alten Stand', () async {
    final datei = lege(14);
    // Eine Tabelle „preisstaende“ in fremder Form lässt die Umstellung genau
    // dort scheitern, wo die alten Preisspalten des Zählers schon entfernt sind.
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: _fremdeTabelleAnlegen));
    final kopie = _name(File(ersteKopie(14)));
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), 14);
    // Auch wenn das Öffnen scheitert, weiß die Verbindung von der Kopie.
    expect(gestoert.umstellung!.von, 14);
    expect(gestoert.umstellung!.kopie, kopie);
    expect(_kopien(ordner).map(_name), [kopie]);

    // Beim nächsten Start ist alles wie vorher – die Preise stehen noch am Zähler.
    late List<String> spalten;
    late List<Object?> preise;
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      spalten = [for (final z in roh.select('PRAGMA table_info(zaehler)')) z['name'] as String];
      final zeilen = roh.select('SELECT arbeitspreis FROM zaehler ORDER BY id');
      preise = [for (final z in zeilen) z['arbeitspreis']];
      roh.execute('DROP TABLE preisstaende');
    }));
    addTearDown(db.close);
    final staende = await ZaehlerRepository(db).beobachtePreisstaende().first;
    expect(
      spalten,
      containsAll(['anbieter', 'arbeitspreis', 'grundpreis_monat', 'abschlag_monat']),
    );
    expect(preise, [0.32, 4.2, 1.15]);
    // Ohne die Störung läuft die Umstellung durch.
    expect(staende, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    // Beide Anläufe am selben Tag haben je eine Kopie im alten Stand hinterlassen.
    expect(_kopien(ordner).map(_stand), [14, 14]);
    // In der Datei steht der Bericht des Anlaufs, der gelungen ist: Der
    // gescheiterte hat seinen mit allem anderen zurückgenommen.
    final zweiteKopie = kopie.replaceFirst(RegExp(r'\.sqlite$'), '-2.sqlite');
    expect(db.umstellung!.kopie, zweiteKopie);
    expect((await db.umstellungsbericht())!.kopie, zweiteKopie);
  });

  test('im Hintergrund-Isolate – so öffnet die App – gilt dasselbe', () async {
    final datei = lege(14);
    final gestoert = AppDatenbank(
      NativeDatabase.createInBackground(datei, setup: _fremdeTabelleAnlegen),
    );
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), 14);
    // Die Schritte der Umstellung laufen bei der App, nicht im Hintergrund:
    // Der Bericht steht deshalb auch hier an der Verbindung.
    expect(gestoert.umstellung!.kopie, _kopien(ordner).map(_name).single);

    final db = AppDatenbank(
      NativeDatabase.createInBackground(datei, setup: _fremdeTabelleEntfernen),
    );
    addTearDown(db.close);
    // Die Preise haben den ersten Anlauf überstanden und stehen im Preisstand.
    final teile = await ZaehlerRepository(db).beobachtePreisbestandteile().first;
    expect(
      [for (final teil in teile) if (teil.bezeichnung == 'Arbeitspreis') teil.betrag],
      [0.32, 4.2, 1.15],
    );
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner).map(_stand), [14, 14]);
  });

  test('der neue Stand steht in der Datei, sobald die Umstellung bestätigt ist', () async {
    final datei = lege(14);
    // Das Ergänzen der Einstellungen läuft nach der Umstellung; hier scheitert
    // es. Der Bericht entsteht schon mit der Umstellung und bleibt verschont.
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute(
        'CREATE TRIGGER stoerung BEFORE INSERT ON einstellungen '
        "WHEN NEW.schluessel <> '${Einstellung.umstellungsbericht.schluessel}' "
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );
    }));
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), AppDatenbank.schema);

    // Der nächste Start stellt nicht noch einmal um – und legt keine Kopie an,
    // die den alten Stand im Namen trüge, aber schon den neuen Inhalt hätte.
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute('DROP TRIGGER stoerung');
    }));
    addTearDown(db.close);
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_kopien(ordner).map(_stand), [14]);
    // Diese Verbindung hat nichts umgestellt – der Bericht des ersten Starts
    // liegt aber vor und nennt dessen Kopie.
    expect(db.umstellung, isNull);
    expect((await db.umstellungsbericht())!.kopie, _name(_kopien(ordner).single));
  });

  test('eine von 1.1.0 nur halb umgestellte Datenbank wird fertig umgestellt', () async {
    final datei = lege(14);
    final erste = AppDatenbank(NativeDatabase(datei));
    await erste.customSelect('SELECT 1').get();
    // So bleibt die Datei zurück, wenn Version 1.1.0 abbricht, nachdem die
    // Preisspalten entfernt, die Preisstände aber noch nicht geschrieben sind.
    await erste.customStatement('DELETE FROM preisbestandteile');
    await erste.customStatement('DELETE FROM preisstaende');
    await erste.customStatement('PRAGMA user_version = 14');
    await erste.close();
    expect(_stand(datei), 14);

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    final repo = ZaehlerRepository(db);
    // Die Zähler und ihre Ablesungen sind da; die Preise sind nicht mehr zu retten.
    expect((await repo.beobachteZaehler().first).map((z) => z.name), [
      'Strom Haushalt',
      'Kaltwasser',
      'Gas Heizung',
    ]);
    expect(await repo.beobachteStaende().first, hasLength(24));
    expect(await repo.beobachtePreisstaende().first, isEmpty);
    expect(_stand(datei), AppDatenbank.schema);
  });

  test('eine Datenbank aus einer neueren Version wird weder umgestellt noch zurückgestellt',
      () async {
    final datei = lege(AppDatenbank.schema);
    final db = AppDatenbank(NativeDatabase(datei, setup: _neuerenStandSetzen));
    await expectLater(
      db.customSelect('SELECT 1').get(),
      throwsA(isA<NeuereDatenbank>()
          .having((f) => f.stand, 'stand', AppDatenbank.schema + 1)
          .having((f) => f.erwartet, 'erwartet', AppDatenbank.schema)),
    );
    await db.close();
    expect(_stand(datei), AppDatenbank.schema + 1);
    expect(_kopien(ordner), isEmpty);

    // So öffnet die App: Auch aus dem Hintergrund-Isolate kommt der Fehler an.
    final imHintergrund = AppDatenbank(
      NativeDatabase.createInBackground(datei, setup: _neuerenStandSetzen),
    );
    await expectLater(
      imHintergrund.customSelect('SELECT 1').get(),
      throwsA(predicate((f) => '$f'.contains('diese Version der App kennt nur den Stand'))),
    );
    await imHintergrund.close();
    expect(_stand(datei), AppDatenbank.schema + 1);
    expect(_kopien(ordner), isEmpty);
  });

  test('die Kopie bekommt Stand und Tag in den Namen, höchstens drei am Tag', () {
    final tag = DateTime(2027, 1, 5);
    String? naechste() {
      final pfad = AppDatenbank.umstellungskopie(ordner.path, 14, tag);
      if (pfad != null) File(pfad).writeAsStringSync('');
      return pfad?.substring(ordner.path.length + 1);
    }

    expect(naechste(), 'finanzplanung-vor-update-schema14-2027-01-05.sqlite');
    expect(naechste(), 'finanzplanung-vor-update-schema14-2027-01-05-2.sqlite');
    expect(naechste(), 'finanzplanung-vor-update-schema14-2027-01-05-3.sqlite');
    expect(naechste(), isNull);
    // Ein anderer Tag oder ein anderer Stand zählt für sich.
    expect(
      AppDatenbank.umstellungskopie(ordner.path, 14, DateTime(2027, 1, 6)),
      endsWith('finanzplanung-vor-update-schema14-2027-01-06.sqlite'),
    );
    expect(
      AppDatenbank.umstellungskopie(ordner.path, 15, tag),
      endsWith('finanzplanung-vor-update-schema15-2027-01-05.sqlite'),
    );
    // Auch ein Ordner dieses Namens gilt als vergeben.
    Directory(AppDatenbank.umstellungskopie(ordner.path, 15, tag)!).createSync();
    expect(
      AppDatenbank.umstellungskopie(ordner.path, 15, tag),
      endsWith('finanzplanung-vor-update-schema15-2027-01-05-2.sqlite'),
    );
  });

  test('scheitert die Kopie, läuft die Umstellung trotzdem', () async {
    final datei = lege(14);
    // Die Kopie entsteht unter vorläufigem Namen; ein Ordner dort versperrt ihn.
    Directory(teil(ersteKopie(14))).createSync();

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
    // Der Bericht sagt, dass es keine Kopie gibt – und warum.
    for (final bericht in [db.umstellung!, (await db.umstellungsbericht())!]) {
      expect(bericht.von, 14);
      expect(bericht.kopie, isNull);
      expect(bericht.ohneKopie, startsWith('Die Kopie ließ sich nicht schreiben: '));
    }
  });

  test('bricht das Kopieren mittendrin ab, bleibt nichts davon liegen', () async {
    final datei = lege(14);
    // Eine zerstörte Seite – die erste der Tabelle „parameterwerte“, an der die
    // Umstellung nicht vorbeikommt, wohl aber die Kopie: Sie liest alles.
    const seite = 52, groesse = 4096;
    final griff = datei.openSync(mode: FileMode.append);
    try {
      griff.setPositionSync((seite - 1) * groesse);
      griff.writeFromSync(List.filled(groesse, 0));
    } finally {
      griff.closeSync();
    }

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
    expect(db.umstellung!.kopie, isNull);
    expect(db.umstellung!.ohneKopie, startsWith('Die Kopie ließ sich nicht schreiben: '));
  });

  test('ein eigener Rest von früher stört nicht und verschwindet', () async {
    final datei = lege(14);
    final kopie = ersteKopie(14);
    File(teil(kopie)).writeAsStringSync('angefangen');
    File('${teil(kopie)}-journal').writeAsStringSync('angefangen');

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_kopien(ordner).map((k) => (k.path, _stand(k))), [(kopie, 14)]);
  });

  test('die angefangene Kopie eines anderen Starts bleibt unangetastet', () async {
    final datei = lege(14);
    final kopie = ersteKopie(14);
    // Die Nummer 0 trägt kein Prozess der App.
    final fremd = File('$kopie.0.teil')..writeAsStringSync('gehört einem anderen');

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_kopien(ordner).map((k) => k.path), [kopie, fremd.path]);
    expect(fremd.readAsStringSync(), 'gehört einem anderen');
    expect(_stand(File(kopie)), 14);
  });

  test('ist der Name der Kopie inzwischen vergeben, bekommt sie den nächsten', () async {
    final datei = lege(14);
    final kopie = ersteKopie(14);
    // Der andere Start war schneller: Seine Kopie liegt da, sobald diese fertig ist.
    final db = _MitZweitemStart(
      NativeDatabase(datei),
      nachher: () => File(kopie).writeAsStringSync('vom anderen Start'),
    );
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(File(kopie).readAsStringSync(), 'vom anderen Start');
    final zweite = kopie.replaceFirst(RegExp(r'\.sqlite$'), '-2.sqlite');
    expect(
      _kopien(ordner).where((k) => k.path != kopie).map((k) => (k.path, _stand(k))),
      [(zweite, 14)],
    );
    // Der Bericht nennt die Kopie dieses Starts, nicht die des anderen.
    expect(db.umstellung!.kopie, _name(File(zweite)));
  });

  test('eine Kopie, die schon den neuen Stand hätte, wird verworfen', () async {
    final datei = lege(14);
    // Der andere Start hat schon umgestellt – hier setzt er nur den Stand.
    final db = _MitZweitemStart(
      NativeDatabase(datei),
      vorher: 'PRAGMA user_version = ${AppDatenbank.schema}',
    );
    addTearDown(db.close);
    // Dieser Start stellt trotzdem um – seine Schritte erkennen, was schon getan ist.
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
    expect(db.umstellung!.kopie, isNull);
    expect(db.umstellung!.ohneKopie, contains('Die Kopie hat nicht den Stand 14'));
  });

  test('nach drei Kopien an einem Tag entsteht vor der Umstellung keine weitere', () async {
    final datei = lege(14);
    for (var nr = 0; nr < AppDatenbank.kopienJeTag; nr++) {
      File(ersteKopie(14)).writeAsStringSync('');
    }

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner).map((k) => k.lengthSync()), [0, 0, 0]);
    for (final bericht in [db.umstellung!, (await db.umstellungsbericht())!]) {
      expect(bericht.kopie, isNull);
      expect(bericht.ohneKopie, 'Von heute liegen schon 3 Kopien im Stand 14 vor.');
    }
  });

  test('ein Apostroph im Ordnernamen hindert die Kopie nicht', () async {
    final unter = Directory("${ordner.path}${Platform.pathSeparator}Petra's Daten")..createSync();
    final datei =
        _altstand(14).copySync('${unter.path}${Platform.pathSeparator}finanzplanung.sqlite');

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_kopien(unter).map(_stand), [14]);
  });

  test('eine neue Datenbank bekommt keine Kopie', () async {
    final datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
    expect(db.umstellung, isNull);
    expect(await db.umstellungsbericht(), isNull);
  });

  test('eine Datenbank im Arbeitsspeicher wird umgestellt, bekommt aber keine Kopie', () async {
    // Ohne Datei gäbe es keinen Ordner für die Kopie – sie landete im Arbeitsordner.
    final hier = Directory.current;
    final vorher = _kopien(hier).map(_name).toList();
    final vorlage = _altstand(14).path;
    final db = AppDatenbank(NativeDatabase.memory(setup: (roh) {
      roh.execute("ATTACH DATABASE '${_sql(vorlage)}' AS alt");
      for (final tabelle in roh.select(_tabellen('alt'))) {
        final name = tabelle['name'] as String;
        roh.execute(tabelle['sql'] as String);
        roh.execute('INSERT INTO main."$name" SELECT * FROM alt."$name"');
      }
      roh.execute('DETACH DATABASE alt');
      roh.execute('PRAGMA user_version = 14');
    }));
    addTearDown(db.close);

    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_kopien(hier).map(_name), vorher);
    // Ihr Bericht sagt es.
    for (final bericht in [db.umstellung!, (await db.umstellungsbericht())!]) {
      expect((bericht.von, bericht.nach), (14, AppDatenbank.schema));
      expect(bericht.kopie, isNull);
      expect(bericht.ohneKopie, 'Die Datenbank liegt nicht in einer Datei.');
    }
  });

  group('Bericht der Umstellung', () {
    test('übersteht Schließen und Öffnen, bis die App ihn zurücknimmt', () async {
      final datei = lege(14);
      final kopie = _name(File(ersteKopie(14)));
      final erste = AppDatenbank(NativeDatabase(datei));
      await erste.customSelect('SELECT 1').get();
      await erste.close();

      // Der nächste Start stellt nichts um, findet den Bericht aber vor.
      final zweite = AppDatenbank(NativeDatabase(datei));
      expect(zweite.umstellung, isNull);
      final bericht = (await zweite.umstellungsbericht())!;
      expect((bericht.von, bericht.nach, bericht.kopie), (14, AppDatenbank.schema, kopie));
      expect(bericht.pruefung, isNull);

      // Mit dem Ergebnis der Prüfung wird er noch einmal abgelegt.
      await zweite.merkeUmstellungsbericht(bericht.mit(
        pruefung: const Pruefergebnis(
          dateiInOrdnung: true,
          verglichen: true,
          abweichungen: ['Zahlungen: 212 Einträge statt 214'],
        ),
      ));
      await zweite.close();

      final dritte = AppDatenbank(NativeDatabase(datei));
      addTearDown(dritte.close);
      final geprueft = (await dritte.umstellungsbericht())!;
      expect(geprueft.kopie, kopie);
      expect(geprueft.pruefung!.dateiInOrdnung, isTrue);
      expect(geprueft.pruefung!.verglichen, isTrue);
      expect(geprueft.pruefung!.abweichungen, ['Zahlungen: 212 Einträge statt 214']);
      expect(geprueft.pruefung!.inOrdnung, isFalse);

      // Gemeldet: Die Zeile bleibt, ihr Wert ist wieder leer.
      await dritte.merkeUmstellungsbericht(null);
      expect(await dritte.umstellungsbericht(), isNull);
      expect(await dritte.einstellung(Einstellung.umstellungsbericht), '');
      expect(await dritte.select(dritte.einstellungen).get(), hasLength(Einstellung.values.length));
    });

    test('als Text und zurück', () {
      const bericht = Umstellungsbericht(
        von: 14,
        nach: 15,
        ohneKopie: 'Von heute liegen schon 3 Kopien im Stand 14 vor.',
        pruefung: Pruefergebnis(dateiInOrdnung: false, verglichen: false),
      );
      final gelesen = Umstellungsbericht.lies(bericht.alsText())!;
      expect((gelesen.von, gelesen.nach), (14, 15));
      expect(gelesen.kopie, isNull);
      expect(gelesen.ohneKopie, bericht.ohneKopie);
      expect(gelesen.pruefung!.dateiInOrdnung, isFalse);
      expect(gelesen.pruefung!.verglichen, isFalse);
      expect(gelesen.pruefung!.abweichungen, isEmpty);
      expect(gelesen.pruefung!.inOrdnung, isFalse);

      const ohnePruefung = Umstellungsbericht(von: 14, nach: 15, kopie: 'kopie.sqlite');
      expect(Umstellungsbericht.lies(ohnePruefung.alsText())!.pruefung, isNull);
      expect(Umstellungsbericht.lies(ohnePruefung.alsText())!.kopie, 'kopie.sqlite');
    });

    test('ein Ergebnis ist nur ohne Schaden und ohne Abweichung in Ordnung', () {
      const gut = Pruefergebnis(dateiInOrdnung: true, verglichen: true);
      const ohneVergleich = Pruefergebnis(dateiInOrdnung: true, verglichen: false);
      const beschaedigt = Pruefergebnis(dateiInOrdnung: false, verglichen: true);
      const abweichend = Pruefergebnis(
        dateiInOrdnung: true,
        verglichen: true,
        abweichungen: ['Termine: Tabelle fehlt'],
      );
      expect(gut.inOrdnung, isTrue);
      expect(ohneVergleich.inOrdnung, isTrue);
      expect(beschaedigt.inOrdnung, isFalse);
      expect(abweichend.inOrdnung, isFalse);
    });

    test('ein unlesbarer Bericht gilt als keiner', () {
      const unlesbar = ['', '   ', 'kein JSON', '[14, 15]', '"14"', '{"von": 14}', '{"nach": 15}'];
      for (final text in unlesbar) {
        expect(Umstellungsbericht.lies(text), isNull, reason: text);
      }
      // Eine Prüfung, die sich nicht lesen lässt, steht noch aus.
      final halb =
          Umstellungsbericht.lies('{"von": 14, "nach": 15, "pruefung": {"verglichen": 1}}')!;
      expect(halb.von, 14);
      expect(halb.pruefung, isNull);
    });
  });

  group('Prüfung nach der Umstellung', () {
    late String kopie;

    /// Stellt den Altstand 14 um – so, wie die App ihn beim Start vorfindet.
    Future<AppDatenbank> umgestellt() async {
      kopie = ersteKopie(14);
      final db = AppDatenbank(NativeDatabase(lege(14)));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      expect(_name(File(kopie)), db.umstellung!.kopie);
      return db;
    }

    Future<Pruefergebnis> pruefe(
      AppDatenbank db, {
      Map<int, Set<String>> ausnahmen = Umstellungspruefung.absichtlich,
    }) =>
        Umstellungspruefung(db, ausnahmen: ausnahmen).pruefe(db.umstellung!, kopie: kopie);

    test('fehlen nach der Umstellung Zeilen, nennt die Prüfung die Tabelle', () async {
      final db = await umgestellt();
      await db.customStatement('DELETE FROM zaehlerstaende WHERE rowid = 1');
      await db.customStatement("DELETE FROM personen WHERE person = 'Person 2'");
      // Auch ein Eintrag zu viel ist nicht das, was vorher da war.
      await db.customStatement(
        "INSERT INTO termine (datum, termin, bereich) VALUES ('2027-01-05', 'Neu', 'Sonstiges')",
      );

      final ergebnis = await pruefe(db);
      expect(ergebnis.abweichungen, [
        'Termine: 6 Einträge statt 5',
        'Ablesungen: 23 Einträge statt 24',
        'Personen: 1 Eintrag statt 2',
      ]);
      expect(ergebnis.dateiInOrdnung, isTrue);
      expect(ergebnis.verglichen, isTrue);
      expect(ergebnis.inOrdnung, isFalse);
      expect(await _angehaengt(db), ['main']);
    });

    test('eine fehlende Tabelle wird gemeldet', () async {
      final db = await umgestellt();
      await db.customStatement('DROP TABLE termine');

      final ergebnis = await pruefe(db);
      expect(ergebnis.abweichungen, ['Termine: Tabelle fehlt']);
      expect(ergebnis.verglichen, isTrue);
      expect(ergebnis.inOrdnung, isFalse);
    });

    test('Grunddaten dürfen wachsen, aber nicht schrumpfen', () async {
      final db = await umgestellt();
      await db.customStatement(
        "INSERT INTO listenwerte (liste, wert, position) VALUES ('zahlungsarten', 'Neu', 99)",
      );
      expect((await pruefe(db)).inOrdnung, isTrue);

      await db.customStatement("DELETE FROM intervalle WHERE intervall = 'monatlich'");
      final ergebnis = await pruefe(db);
      expect(ergebnis.abweichungen, ['Zahlungsintervalle: 3 Einträge statt 4']);
      expect(ergebnis.inOrdnung, isFalse);
    });

    test('was ein Schritt mit Absicht ändert, gilt nicht als Abweichung', () async {
      final db = await umgestellt();
      await db.customStatement('DROP TABLE termine');
      await db.customStatement('DELETE FROM zaehlerstaende WHERE rowid = 1');

      // Ein Schritt auf dem Weg von 14 zum heutigen Stand nimmt beides aus.
      const heute = AppDatenbank.schema;
      final ausgenommen = await pruefe(db, ausnahmen: {
        heute: {'termine', 'zaehlerstaende'},
      });
      expect(ausgenommen.abweichungen, isEmpty);
      expect(ausgenommen.verglichen, isTrue);

      // Schritte davor oder danach gehören nicht zu dieser Umstellung.
      final andere = await pruefe(db, ausnahmen: {
        14: {'termine'},
        heute + 1: {'zaehlerstaende'},
      });
      expect(andere.abweichungen, ['Termine: Tabelle fehlt', 'Ablesungen: 23 Einträge statt 24']);
    });

    test('ohne Kopie prüft sie nur die Datei', () async {
      final db = await umgestellt();
      await db.customStatement('DELETE FROM zaehlerstaende WHERE rowid = 1');
      final pruefung = Umstellungspruefung(db);

      final ohne = await pruefung.pruefe(db.umstellung!, kopie: null);
      expect(ohne.dateiInOrdnung, isTrue);
      expect(ohne.verglichen, isFalse);
      expect(ohne.abweichungen, isEmpty);
      expect(ohne.inOrdnung, isTrue);

      // Eine Kopie, die inzwischen fehlt, entsteht beim Prüfen nicht neu.
      File(kopie).deleteSync();
      final verschwunden = await pruefung.pruefe(db.umstellung!, kopie: kopie);
      expect(verschwunden.verglichen, isFalse);
      expect(verschwunden.inOrdnung, isTrue);
      expect(File(kopie).existsSync(), isFalse);
      expect(await _angehaengt(db), ['main']);
    });

    test('eine unlesbare Kopie zählt nicht als Abweichung', () async {
      final db = await umgestellt();
      File(kopie).writeAsStringSync('Das ist keine Datenbank. ' * 200);

      final ergebnis = await pruefe(db);
      expect(ergebnis.dateiInOrdnung, isTrue);
      expect(ergebnis.verglichen, isFalse);
      expect(ergebnis.abweichungen, isEmpty);
      expect(ergebnis.inOrdnung, isTrue);
      expect(await _angehaengt(db), ['main']);
      // Die Datenbank arbeitet danach weiter wie zuvor.
      expect(await db.einstellung(Einstellung.planjahr), isNotEmpty);
    });

    test('eine beschädigte Datei wird gemeldet', () async {
      final erste = await umgestellt();
      final bericht = erste.umstellung!;
      final pfad = (await erste.dateipfad())!;
      expect(await erste.unbeschaedigt(), isTrue);
      await erste.close();
      // Eine Tabelle, die die App zum Öffnen nicht braucht.
      await _zerstoere(File(pfad), 'termine');

      final db = AppDatenbank(NativeDatabase(File(pfad)));
      addTearDown(db.close);
      final pruefung = Umstellungspruefung(db);
      expect(await db.unbeschaedigt(), isFalse);
      final ergebnis = await pruefung.pruefe(bericht, kopie: kopie);
      expect(ergebnis.dateiInOrdnung, isFalse);
      expect(ergebnis.abweichungen.first, Umstellungspruefung.dateiBeschaedigt);
      expect(ergebnis.inOrdnung, isFalse);
      expect(await _angehaengt(db), ['main']);

      // Auch ohne Kopie steht der Schaden im Ergebnis.
      final ohne = await pruefung.pruefe(bericht, kopie: null);
      expect(ohne.abweichungen, [Umstellungspruefung.dateiBeschaedigt]);
      expect(ohne.inOrdnung, isFalse);
    });

    test('im Hintergrund-Isolate – so öffnet die App – prüft sie genauso', () async {
      kopie = ersteKopie(14);
      final db = AppDatenbank(NativeDatabase.createInBackground(lege(14)));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final gut = await pruefe(db);
      expect(gut.verglichen, isTrue);
      expect(gut.inOrdnung, isTrue);

      await db.customStatement('DELETE FROM zaehlerstaende WHERE rowid = 1');
      expect((await pruefe(db)).abweichungen, ['Ablesungen: 23 Einträge statt 24']);

      // Der Fehler einer unlesbaren Kopie kommt von dort verpackt zurück.
      File(kopie).writeAsStringSync('Das ist keine Datenbank. ' * 200);
      final ohne = await pruefe(db);
      expect(ohne.dateiInOrdnung, isTrue);
      expect(ohne.verglichen, isFalse);
      expect(ohne.inOrdnung, isTrue);
      expect(await _angehaengt(db), ['main']);
    });

    test('ein Apostroph im Ordnernamen hindert den Vergleich nicht', () async {
      final unter = Directory("${ordner.path}${Platform.pathSeparator}Petra's Daten")
        ..createSync();
      final datei =
          _altstand(14).copySync('${unter.path}${Platform.pathSeparator}finanzplanung.sqlite');
      final db = AppDatenbank(NativeDatabase(datei));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final ergebnis = await Umstellungspruefung(db)
          .pruefe(db.umstellung!, kopie: _kopien(unter).single.path);
      expect(ergebnis.verglichen, isTrue);
      expect(ergebnis.inOrdnung, isTrue);
    });

    test('jede Tabelle der Datenbank hat für Befunde einen Namen', () async {
      final db = AppDatenbank(NativeDatabase.memory());
      addTearDown(db.close);
      expect(
        Umstellungspruefung.bezeichnungen.keys,
        unorderedEquals([for (final tabelle in db.allTables) tabelle.actualTableName]),
      );
      // Was wachsen darf, sind Tabellen, die es gibt.
      expect(Umstellungspruefung.bezeichnungen.keys, containsAll(Umstellungspruefung.wachsend));
      // Kein Schritt nimmt etwas aus, ohne dass er zu einem Stand des Schemas gehört.
      expect(
        Umstellungspruefung.absichtlich.keys.where((s) => s < 2 || s > AppDatenbank.schema),
        isEmpty,
      );
    });

    test('lässt sich die Datei nicht prüfen, heißt sie nicht beschädigt – und nichts wirft',
        () async {
      final db = await umgestellt();
      final pfad = (await db.dateipfad())!;
      // Ein anderes Programm hält die Datei, während geprüft wird.
      final sperre = AppDatenbank(NativeDatabase(File(pfad)));
      addTearDown(sperre.close);
      await sperre.customStatement('PRAGMA locking_mode = EXCLUSIVE');
      await sperre.customStatement('BEGIN EXCLUSIVE');

      final mit = await pruefe(db);
      expect(mit.dateiInOrdnung, isFalse);
      expect(mit.abweichungen.first, Umstellungspruefung.dateiNichtPruefbar);
      expect(mit.abweichungen, isNot(contains(Umstellungspruefung.dateiBeschaedigt)));
      expect(mit.inOrdnung, isFalse);
      final ohne = await Umstellungspruefung(db).pruefe(db.umstellung!, kopie: null);
      expect(ohne.abweichungen, [Umstellungspruefung.dateiNichtPruefbar]);
      expect(ohne.verglichen, isFalse);

      // Im gespeicherten Bericht steht nur der Text – Felder kommen nicht dazu.
      final gelesen = Pruefergebnis.ausJson(ohne.alsJson())!;
      expect((gelesen.dateiInOrdnung, gelesen.verglichen), (false, false));
      expect(gelesen.abweichungen, [Umstellungspruefung.dateiNichtPruefbar]);

      await sperre.close();
      expect((await pruefe(db)).inOrdnung, isTrue);
    });
  });

  test('Stand 20: Konten, Abgleiche, Einlesevorgänge, Importverlauf und die Kontospalten '
      'kommen zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(20)));
    addTearDown(db.close);
    DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

    final konten = await (db.select(db.konten)
          ..orderBy([(k) => OrderingTerm(expression: k.position)]))
        .get();
    expect(
      [
        for (final k in konten)
          (
            k.name,
            k.art,
            k.inhaber,
            k.anfangsstand,
            k.anfangsstandAm,
            k.hauptkonto,
            k.bestand,
            k.geschlossenAm,
            k.position,
            k.kennung,
            k.notiz,
          ),
      ],
      [
        (
          'Girokonto',
          kontoartGirokonto,
          'Gemeinsam',
          1850.0,
          tag(2026, 1, 1),
          false,
          true,
          null,
          1,
          'DE00 0000 0000 0000 0047 11',
          'Hauptkonto bis Juli',
        ),
        (
          'Tagesgeld Beispielbank',
          kontoartTagesgeld,
          'Person 2',
          5000.0,
          tag(2026, 7, 1),
          true,
          false,
          null,
          2,
          '',
          '',
        ),
        (
          'Karte alt',
          kontoartKreditkarte,
          'Person 1',
          -312.4,
          tag(2026, 1, 1),
          false,
          false,
          tag(2026, 6, 30),
          3,
          '',
          '',
        ),
      ],
    );
    final [giro, tagesgeld, karte] = [for (final k in konten) k.id];
    expect(await bestandskontoIdLesen(db), giro);

    final buchungen = [
      for (final b in await (db.select(db.buchungen)
            ..orderBy([(b) => OrderingTerm(expression: b.id)]))
          .get())
        if (b.kontoId != null || b.gegenkontoId != null) b,
    ];
    expect(
      [
        for (final b in buchungen)
          (
            b.datum,
            b.beschreibung,
            b.typ,
            b.kategorie,
            b.betrag,
            b.kontoId,
            b.gegenkontoId,
            b.vorherTyp,
            b.vorherKategorie,
          ),
      ],
      [
        (
          tag(2026, 2, 2),
          'Ausgleich Karte alt',
          buchungstypUmbuchungAbgang,
          buchungskategorieUmbuchung,
          312.40,
          giro,
          karte,
          'Ausgabe',
          'Sonstiges',
        ),
        (
          tag(2026, 2, 2),
          'Ausgleich vom Girokonto',
          buchungstypUmbuchungZugang,
          buchungskategorieUmbuchung,
          312.40,
          karte,
          giro,
          null,
          null,
        ),
        (
          tag(2026, 7, 15),
          'Übertrag auf Tagesgeld',
          buchungstypUmbuchungAbgang,
          buchungskategorieUmbuchung,
          500.0,
          null,
          tagesgeld,
          null,
          null,
        ),
        (
          tag(2026, 7, 15),
          'Übertrag vom Girokonto',
          buchungstypUmbuchungZugang,
          buchungskategorieUmbuchung,
          500.0,
          tagesgeld,
          giro,
          null,
          null,
        ),
        (
          tag(2026, 7, 31),
          'Zinsgutschrift Beispielbank',
          buchungstypEinnahme,
          'Kapitalerträge',
          1.25,
          tagesgeld,
          null,
          null,
          null,
        ),
      ],
    );
    final zinsen = buchungen.last.id;

    final vertragszahlung = await (db.select(db.zahlungen)
          ..where((z) => z.zahlungsart.equals(zahlungsartVertrag))
          ..orderBy([(z) => OrderingTerm(expression: z.id)])
          ..limit(1))
        .getSingle();
    final kredit = await (db.select(db.kredite)
          ..orderBy([(k) => OrderingTerm(expression: k.id)])
          ..limit(1))
        .getSingle();
    final mitKonto = [
      for (final z in await (db.select(db.zahlungen)
            ..orderBy([(z) => OrderingTerm(expression: z.id)]))
          .get())
        if (z.kontoId != null || z.zufluss != null) z,
    ];
    expect(
      [
        for (final z in mitKonto)
          (z.id, z.datum, z.zahlungsart, z.zuordnung, z.betrag, z.notiz, z.gezahltVon,
              z.kontoId, z.zufluss),
      ],
      [
        (
          vertragszahlung.id,
          vertragszahlung.datum,
          zahlungsartVertrag,
          vertragszahlung.zuordnung,
          vertragszahlung.betrag,
          vertragszahlung.notiz,
          vertragszahlung.gezahltVon,
          giro,
          null,
        ),
        (
          mitKonto.last.id,
          tag(2026, 9, 15),
          zahlungsartKreditrate,
          kredit.name,
          150.0,
          'Rückzahlung zu viel gezahlter Rate',
          gezahltVonGemeinsam,
          giro,
          true,
        ),
      ],
    );

    const importformat = '{"v":1,"kopf":true,"spalten":5,'
        '"datum":{"name":"buchungstag","nr":1},"betrag":{"name":"betrag","nr":1},'
        '"soll":null,"haben":null,"empfaenger":{"name":"empfänger","nr":1},'
        '"zweck":{"name":"verwendungszweck","nr":1},"status":null,"umkehren":false}';
    final laeufe = await (db.select(db.importlaeufe)
          ..orderBy([(l) => OrderingTerm(expression: l.id)]))
        .get();
    expect(laeufe, hasLength(2));
    final [laufTagesgeld, laufGiro] = laeufe;
    expect(
      (
        laufTagesgeld.kontoId,
        laufTagesgeld.dateiname,
        laufTagesgeld.eingelesenAm,
        laufTagesgeld.von,
        laufTagesgeld.bis,
        laufTagesgeld.bankstand,
        laufTagesgeld.bankstandAm,
        laufTagesgeld.importformat,
      ),
      (
        tagesgeld,
        'umsaetze-tagesgeld-juli.csv',
        tag(2026, 8, 2),
        tag(2026, 6, 30),
        tag(2026, 7, 31),
        5501.25,
        tag(2026, 7, 31),
        importformat,
      ),
    );
    expect(
      (
        laufTagesgeld.gelesen,
        laufTagesgeld.neu,
        laufTagesgeld.uebersprungen,
        laufTagesgeld.vorgemerkt,
        laufTagesgeld.vorAnfang,
        laufTagesgeld.nachSchluss,
        laufTagesgeld.bekannt,
      ),
      (5, 2, 1, 1, 1, 1, 1),
    );
    expect(
      laufTagesgeld.gelesen,
      laufTagesgeld.neu +
          laufTagesgeld.bekannt +
          laufTagesgeld.vorAnfang +
          laufTagesgeld.nachSchluss,
    );
    final format = jsonDecode(laufTagesgeld.importformat) as Map<String, Object?>;
    expect(format['v'], 1);
    final giroEingelesen = vertragszahlung.datum.add(const Duration(days: 3));
    expect(
      (
        laufGiro.kontoId,
        laufGiro.dateiname,
        laufGiro.eingelesenAm,
        laufGiro.von,
        laufGiro.bis,
        laufGiro.gelesen,
        laufGiro.neu,
        laufGiro.uebersprungen,
        laufGiro.vorgemerkt,
        laufGiro.vorAnfang,
        laufGiro.nachSchluss,
        laufGiro.bekannt,
        laufGiro.bankstand,
        laufGiro.bankstandAm,
        laufGiro.importformat,
      ),
      (
        giro,
        'umsaetze-giro.csv',
        giroEingelesen,
        vertragszahlung.datum,
        vertragszahlung.datum,
        1,
        0,
        0,
        0,
        0,
        0,
        1,
        null,
        null,
        '',
      ),
    );

    expect(
      [
        for (final v in await (db.select(db.importverlauf)
              ..orderBy([(v) => OrderingTerm(expression: v.id)]))
            .get())
          (v.kontoId, v.importlaufId, v.buchungstag, v.verwendungszweck, v.betrag, v.status,
              v.buchungId, v.zahlungId, v.verarbeitetAm),
      ],
      [
        (
          tagesgeld,
          laufTagesgeld.id,
          tag(2026, 7, 31),
          'Zinsgutschrift Beispielbank',
          1.25,
          'übernommen',
          zinsen,
          null,
          tag(2026, 8, 2),
        ),
        (
          giro,
          laufGiro.id,
          vertragszahlung.datum,
          'Lastschrift ${vertragszahlung.zuordnung}',
          -vertragszahlung.betrag,
          'erledigt',
          null,
          vertragszahlung.id,
          giroEingelesen,
        ),
        (
          tagesgeld,
          laufTagesgeld.id,
          tag(2026, 7, 15),
          'Übertrag vom Girokonto',
          500.0,
          'entfernt',
          null,
          null,
          tag(2026, 8, 2),
        ),
      ],
    );

    final importzeilen = await (db.select(db.importzeilen)
          ..orderBy([(i) => OrderingTerm(expression: i.id)]))
        .get();
    for (final (nr, i) in importzeilen.indexed) {
      expect(
        (i.kontoId, i.gegenkontoManuell, i.importlaufId),
        nr == 0 ? (tagesgeld, giro, laufTagesgeld.id) : (null, null, null),
        reason: i.verwendungszweck,
      );
    }

    const treuebonus = 'Gutschrift Beispielwerke Treuebonus';
    final stichworte = await (db.select(db.stichworte)
          ..orderBy([(s) => OrderingTerm(expression: s.position)]))
        .get();
    final mitGegenkonto = stichworte.firstWhere((s) => s.ziel == 'Haushaltsbuch');
    final groesste = stichworte.map((s) => s.position).reduce((a, b) => a > b ? a : b);
    for (final s in stichworte) {
      final erwartet = s.id == mitGegenkonto.id
          ? (tagesgeld, null, null)
          : s.stichwort == treuebonus
              ? (null, true, true)
              : (null, null, null);
      expect((s.gegenkontoId, s.nurText, s.keinUebertrag), erwartet, reason: s.stichwort);
    }
    final neu = stichworte.singleWhere((s) => s.stichwort == treuebonus);
    expect(
      (neu.position, neu.kategorie, neu.ziel, neu.zahlungsart, neu.zuordnung),
      (groesste, 'Sonstiges', 'Haushaltsbuch', null, null),
    );
    for (final i in importzeilen) {
      expect(i.verwendungszweck.toLowerCase(), isNot(contains(treuebonus.toLowerCase())));
    }

    final positionen = await (db.select(db.vermoegenspositionen)
          ..orderBy([(v) => OrderingTerm(expression: v.id)]))
        .get();
    expect([for (final v in positionen) v.kontoId],
        [tagesgeld, for (var n = 1; n < positionen.length; n++) null]);

    final sparrate = await (db.select(db.ausgaben)
          ..where((a) => a.zielkontoId.isNotNull()))
        .getSingle();
    expect(
      (sparrate.bezeichnung, sparrate.kategorie, sparrate.art, sparrate.betrag,
          sparrate.intervall, sparrate.beginn, sparrate.zielkontoId),
      ('Sparrate Tagesgeld', 'Sparen & Vorsorge', 'Fix', 200.0, 'monatlich', tag(2026, 8, 1),
          tagesgeld),
    );
    expect(
      [
        for (final v in await (db.select(db.vertraege)..where((v) => v.zielkontoId.isNotNull()))
            .get())
          (v.name, v.zielkontoId),
      ],
      [('Privathaftpflicht', tagesgeld)],
    );

    final abgleiche = await (db.select(db.kontoabgleiche)
          ..orderBy([(a) => OrderingTerm(expression: a.id)]))
        .get();
    expect(
      [for (final a in abgleiche) (a.kontoId, a.datum, a.notiz)],
      [
        (tagesgeld, tag(2026, 7, 31), 'Auszug Juli'),
        (tagesgeld, tag(2026, 8, 31), ''),
        (giro, tag(2026, 12, 31), ''),
        (tagesgeld, tag(2026, 12, 31), ''),
      ],
    );
    for (final a in abgleiche.where((a) => a.kontoId == tagesgeld)) {
      expect(a.kontostand, closeTo(5501.25, 0.005));
    }

    final jahr = await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle();
    expect(
      (jahr.einnahmen, jahr.ausgaben, jahr.gesamtvermoegen, jahr.schulden, jahr.standZum,
          jahr.abgeschlossenAm, jahr.kontostandQuelle, jahr.notiz),
      (82400.0, 68150.0, 43800.0, 12950.0, tag(2026, 12, 31), tag(2027, 1, 15), 'konten',
          'Beispiel mit Konten'),
    );
    expect(
      [
        for (final j in await db.select(db.jahre).get())
          if (j.jahr != 2026) j.kontostandQuelle,
      ],
      everyElement(isNull),
    );
    expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
  });

  test('Stand 20: Die Summe laut Bank am 31.12.2026 ist der Kontostand der Zeile 2026',
      () async {
    final db = AppDatenbank(NativeDatabase(lege(20)));
    addTearDown(db.close);
    final jahresbeginn = DateTime.utc(2026, 1, 1);
    final jahresende = DateTime.utc(2026, 12, 31);
    bool imJahr(DateTime d) => !d.isBefore(jahresbeginn) && !d.isAfter(jahresende);

    final konten = await (db.select(db.konten)
          ..orderBy([(k) => OrderingTerm(expression: k.position)]))
        .get();
    final [giro, tagesgeld, karte] = konten;
    final bestand = (await bestandskontoIdLesen(db))!;
    expect(bestand, giro.id);
    expect(karte.geschlossenAm, isNotNull);

    final abgleiche = await (db.select(db.kontoabgleiche)
          ..where((a) => a.datum.equalsValue(jahresende)))
        .get();
    double stand(int kontoId) => abgleiche.singleWhere((a) => a.kontoId == kontoId).kontostand;
    expect(abgleiche.where((a) => a.kontoId == karte.id), isEmpty);

    // Der Abgleich des Girokontos ist sein Stand aus Anfangsstand und
    // Bewegungen des Jahres.
    var girostand = giro.anfangsstand!;
    for (final b in await db.select(db.buchungen).get()) {
      if (kontoVon(b.kontoId, bestand) == bestand && imJahr(b.datum)) {
        girostand += kontobewegungAusBuchung(b).betrag;
      }
    }
    for (final z in await db.select(db.zahlungen).get()) {
      if (kontoVon(z.kontoId, bestand) == bestand && imJahr(z.datum)) {
        girostand += kontobewegungAusZahlung(z).betrag;
      }
    }
    expect(stand(giro.id), closeTo(girostand, 0.005));
    expect(stand(tagesgeld.id), closeTo(5000.0 + 500.0 + 1.25, 0.005));

    final jahr = await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle();
    expect(jahr.kontostandIst, closeTo(stand(giro.id) + stand(tagesgeld.id) + 0, 0.005));
  });

  test('Stand 20: das gemerkte Format liest Importformat.ausJson', () async {
    final db = AppDatenbank(NativeDatabase(lege(20)));
    addTearDown(db.close);
    const importformat = '{"v":1,"kopf":true,"spalten":5,'
        '"datum":{"name":"buchungstag","nr":1},"betrag":{"name":"betrag","nr":1},'
        '"soll":null,"haben":null,"empfaenger":{"name":"empfänger","nr":1},'
        '"zweck":{"name":"verwendungszweck","nr":1},"status":null,"umkehren":false}';

    final laeufe = await (db.select(db.importlaeufe)
          ..orderBy([(l) => OrderingTerm(expression: l.id)]))
        .get();
    final [laufTagesgeld, laufGiro] = laeufe;
    expect(laufTagesgeld.importformat, importformat);
    final format = Importformat.ausJson(laufTagesgeld.importformat);
    expect(format, isNotNull);
    expect(format!.betrag, isNotNull);
    expect(format.umkehren, isFalse);
    expect(format.zuJson(), importformat);
    // Ein leeres Format heißt: nichts gemerkt.
    expect(laufGiro.importformat, '');
    expect(Importformat.ausJson(laufGiro.importformat), isNull);
  });

  test('Stand 21: erledigte Termine, Wiederholung und Notiz der Termine, bezahlt am und '
      'tatsächlicher Betrag kommen zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(21)));
    addTearDown(db.close);
    DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

    final termine = await (db.select(db.termine)
          ..orderBy([(t) => OrderingTerm(expression: t.id)]))
        .get();
    final rauchmelder = termine.singleWhere((t) => t.termin == 'Rauchmelder prüfen');
    final erledigt = await (db.select(db.erledigteTermine)
          ..orderBy([(e) => OrderingTerm(expression: e.id)]))
        .get();
    expect(
      [
        for (final e in erledigt)
          (e.art, e.kennung, e.anlass, e.erledigtAm, e.notiz, e.bezeichnung, e.bereich),
      ],
      [
        (
          'eigener',
          '${rauchmelder.id}',
          '2026-03-01',
          tag(2026, 3, 2),
          'alle vier geprüft',
          'Rauchmelder prüfen',
          'Wohnen',
        ),
        (
          'steuererklaerung',
          '2025',
          '',
          tag(2026, 7, 20),
          '',
          'Steuererklärung 2025 (Pflichtabgabe)',
          'Steuer',
        ),
      ],
    );
    expect([for (final e in erledigt) e.id], [1, 2]);

    expect(
      {
        for (final t in termine)
          if (t.wiederholenMonate != null || t.wiederholenBis != null || t.notiz != null)
            t.termin: (t.wiederholenMonate, t.wiederholenBis, t.notiz),
      },
      {
        'Hauptuntersuchung (TÜV) Auto': (24, null, 'Prüfstelle am Gewerbegebiet, ohne Termin'),
        'Rauchmelder prüfen': (12, tag(2030, 12, 31), 'Ersatzbatterien im Flurschrank'),
      },
    );
    expect(termine.length, greaterThan(2));
    expect((rauchmelder.datum, rauchmelder.bereich), (tag(2026, 3, 1), 'Wohnen'));

    final abrechnungen = await db.select(db.abrechnungen).get();
    expect(
      {
        for (final a in abrechnungen)
          if (a.bezahltAm != null || a.istBetrag != null) a.name: (a.bezahltAm, a.istBetrag),
      },
      {'Nebenkostenabrechnung': (tag(2026, 11, 20), -238.9)},
    );
    expect(abrechnungen.length, greaterThan(1));

    expect(
      await db.einstellung(Einstellung.benachrichtigungJeGruppe),
      'kuendigungen=30;ablesungen=aus;eigene=0',
    );
    expect((db.umstellung!.von, db.umstellung!.nach), (21, AppDatenbank.schema));
    expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
  });

  test('Stand 23: Wohnungen, mehrere Abrechnungen und jede neue Angabe kommen unverändert '
      'zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(23)), uhr: () => _uhrBeimOeffnen);
    addTearDown(db.close);

    // Je Tabelle und Zeile alle neuen Spalten, die nicht leer sind; bei den
    // Wohnungen jede Spalte.
    final gelesen = {
      for (final MapEntry(key: tabelle, value: spalten) in (await spaltenSeitStand22()).entries)
        tabelle: {
          for (final z in await db.customSelect('SELECT rowid AS platz, * FROM $tabelle').get())
            z.data['platz']: {
              for (final s in spalten)
                if (z.data[s] != null) s: z.data[s],
            },
        }..removeWhere((_, angaben) => angaben.isEmpty),
    };
    expect(gelesen, _angabenStand23);

    // Die Verweise zeigen auf das, wozu sie gehören.
    Future<Object?> name(String tabelle, String spalte, int id) async => (await db
            .customSelect('SELECT $spalte AS name FROM $tabelle WHERE id = $id')
            .getSingle())
        .data['name'];
    expect(await name('ausgaben', 'bezeichnung', 1), 'Warmmiete');
    expect(await name('vertraege', 'name', 1), 'Strom');
    expect(await name('einnahmen', 'bezeichnung', 6), 'Zinsen & Dividenden');
    expect(
      await name('einnahmen', 'bezeichnung', 8),
      'Altersrente Petra (netto vor Steuer)',
    );
    expect(
      {for (final z in await db.select(db.zaehler).get()) z.id: z.name},
      {
        1: 'Strom Haushalt',
        2: 'Kaltwasser',
        3: 'Gas Heizung',
        4: 'Gas Einliegerwohnung',
        5: 'Warmwasser',
        6: 'Heizöl Tank',
        7: 'Strom – Ferienhaus',
        8: 'Gas – Ferienhaus',
        9: 'Solar – Ferienhaus',
        10: 'Garten',
      },
    );
    // Die Nummern der Steuerbelege: Die umgestellte Abrechnung behält ihre.
    expect(
      {for (final a in await db.select(db.nebenkosteneckdaten).get()) a.id: a.abrechnungNr},
      {1: 2, 3: 3, 4: 4, 5: 5},
    );
    expect(
      {
        for (final e in [
          Einstellung.nebenkostenHoechsteNr,
          Einstellung.zaehlerObjekt,
          Einstellung.heizungMonatsanteile,
          Einstellung.vorschlaegeAusgeblendet,
        ])
          e: await db.einstellung(e),
      },
      {
        Einstellung.nebenkostenHoechsteNr: '5',
        Einstellung.zaehlerObjekt: '1',
        Einstellung.heizungMonatsanteile: '175;150;130;80;40;35;30;80;120;160',
        Einstellung.vorschlaegeAusgeblendet: 'nebenkosten/3',
      },
    );
    expect(db.umstellung, isNull);
    expect(await db.umstellungsbericht(), isNull);
  });

  test('zurück auf Stand 22 über die Kopie und wieder vor: Die Kopie ist der Stand von vorher, '
      'und die beiseitegelegte Datei bringt jede neue Angabe zurück', () async {
    final neue = await spaltenSeitStand22();
    final datei = lege(22);
    final vorDemUpdate = await dateiinhalt(datei, stand: 22);
    Future<List<Object?>> aufbau(File datei) => rohzugriff(
          datei,
          stand: 22,
          (db) async => [
            for (final z in await db.runSelect(
              'SELECT type, name, sql FROM sqlite_master ORDER BY type, name',
              const [],
            ))
              Map.of(z),
          ],
        );
    final aufbauVorDemUpdate = await aufbau(datei);

    Future<Umstellungsbericht?> starte() async {
      final db = AppDatenbank(NativeDatabase(datei), uhr: () => _uhrBeimOeffnen);
      try {
        await db.customSelect('SELECT 1').get();
        return db.umstellung;
      } finally {
        await db.close();
      }
    }

    // Das Update, danach alles, was der neue Stand halten kann.
    expect((await starte())?.von, 22);
    final kopie = _kopien(ordner).single;
    expect(_name(kopie), startsWith('finanzplanung-vor-update-schema22-'));
    final gefuellt = _altstand(23).copySync('${ordner.path}${Platform.pathSeparator}voll.sqlite');
    await rohzugriff(datei, (db) async {
      await db.runCustom("ATTACH DATABASE '${_sql(gefuellt.path)}' AS voll");
      for (final tabelle in neue.keys) {
        final spalten = [
          for (final s in await db.runSelect('PRAGMA voll.table_info($tabelle)', const []))
            s['name'],
        ].join(', ');
        await db.runCustom('DELETE FROM $tabelle');
        await db.runCustom(
          'INSERT INTO $tabelle ($spalten) SELECT $spalten FROM voll.$tabelle ORDER BY rowid',
        );
      }
      await db.runCustom('DETACH DATABASE voll');
    });
    final imNeuenStand = await dateiinhalt(datei);
    pruefeGefuellt(imNeuenStand, neue);
    final vorlage = await dateiinhalt(gefuellt);
    for (final tabelle in neue.keys) {
      expect(imNeuenStand[tabelle], vorlage[tabelle], reason: tabelle);
    }

    // Die ältere App erkennt den Stand im Kopf und lässt die Datei, wie sie ist.
    final bytes = datei.readAsBytesSync();
    final zuNeu = _VorigerStand(NativeDatabase(datei));
    await expectLater(
      zuNeu.customSelect('SELECT 1').get(),
      throwsA(isA<NeuereDatenbank>()
          .having((f) => (f.stand, f.erwartet), 'Stände', (23, 22))
          .having(
            (f) => '$f',
            'Text',
            contains('hat den Stand 23; diese Version der App kennt nur den Stand 22'),
          )),
    );
    await zuNeu.close();
    expect(datei.readAsBytesSync(), bytes);
    expect(_kopien(ordner), hasLength(1));

    // Zurück: Die Datei wird umbenannt, die Kopie bekommt ihren Namen.
    final beiseite = datei.renameSync('${datei.path}.neu');
    kopie.renameSync(datei.path);
    expect(_stand(datei), 22);
    expect(await dateiinhalt(datei, stand: 22), vorDemUpdate);
    expect(await aufbau(datei), aufbauVorDemUpdate);
    await rohzugriff(datei, stand: 22, (db) async {
      await db.runInsert(
        "INSERT INTO zaehler (name, medium) VALUES ('Zähler von früher', 'Wasser')",
        const [],
      );
      await db.runUpdate(
        'UPDATE nebenkostenpositionen SET kosten_haus = 3210.5 WHERE id = 1',
        const [],
      );
    });
    final dazwischen = await dateiinhalt(datei, stand: 22);
    expect(dazwischen['zaehler'], hasLength(vorDemUpdate['zaehler']!.length + 1));

    // Wieder vor: Jeder Wert von dort bleibt, und es gibt wieder eine Wohnung.
    expect((await starte())?.von, 22);
    expect(_stand(_kopien(ordner).single), 22);
    final wiederVor = await dateiinhalt(datei);
    for (final MapEntry(key: tabelle, value: zeilen) in dazwischen.entries) {
      if (_wachsenBeimOeffnen.contains(tabelle)) continue;
      expect(
        [
          for (final z in wiederVor[tabelle]!)
            {for (final s in zeilen.first.keys) s: z[s]},
        ],
        zeilen,
        reason: tabelle,
      );
    }
    expect(wiederVor['objekte'], hasLength(1));
    for (final MapEntry(key: tabelle, value: spalten) in neue.entries) {
      if (tabelle == 'objekte') continue;
      for (final s in spalten) {
        expect(
          {for (final z in wiederVor[tabelle]!) z[s]},
          {if (zugeordneteSpalten[tabelle] == s) 1 else null},
          reason: '$tabelle.$s',
        );
      }
    }

    // Die beiseitegelegte Datei öffnet sich ohne Umstellung, mit allem darin.
    datei.renameSync('${datei.path}.alt');
    beiseite.renameSync(datei.path);
    expect(await starte(), isNull);
    expect(await dateiinhalt(datei), imNeuenStand);
  });

  test('Stand 22: Erklärungen, Haushalt, Personen, Vorauszahlungen und Bewilligungen kommen '
      'unverändert zurück', () async {
    final db = AppDatenbank(NativeDatabase(lege(22)), uhr: () => _uhrBeimOeffnen);
    addTearDown(db.close);
    DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

    // Die Verweise zeigen auf den Posten, die Ausgabe, die Einnahme, die
    // Buchung und die Zahlung, zu denen sie gehören.
    final posten = await (db.select(db.abrechnungen)
          ..where((a) => a.name.equals('Steuernachzahlung 2026')))
        .getSingle();
    expect(
      (posten.faelligAm, posten.betrag, posten.quelle, posten.beruecksichtigen, posten.bezahltAm),
      (tag(2027, 9, 24), -312.45, 'Steuerbescheid vom 16.08.2027', true, null),
    );
    final ausgabe = await (db.select(db.ausgaben)
          ..where((a) => a.bezeichnung.equals('Vorauszahlung Einkommensteuer')))
        .getSingle();
    expect((ausgabe.betrag, ausgabe.intervall, ausgabe.beginn),
        (275.0, 'vierteljährlich', tag(2027, 3, 10)));
    final einnahme = await (db.select(db.einnahmen)
          ..where((e) => e.bezeichnung.equals('Wohngeld')))
        .getSingle();
    expect((einnahme.betrag, einnahme.intervall, einnahme.beginn, einnahme.ende),
        (180.0, 'monatlich', tag(2027, 1, 1), tag(2027, 12, 31)));
    final drogerie = await (db.select(db.buchungen)
          ..where((b) =>
              b.beschreibung.equals('Drogerie') & b.datum.equalsValue(tag(2026, 11, 18))))
        .getSingle();
    final beitrag = await (db.select(db.zahlungen)
          ..where((z) =>
              z.zuordnung.equals('Privathaftpflicht') & z.datum.equalsValue(tag(2026, 7, 1))))
        .getSingle();

    expect(await _zeilen(db, 'steuererklaerungen'), [
      {
        'steuerjahr': 2026,
        'person': 'Gemeinsam',
        'abgegeben_am': '2027-06-14',
        'keine_erklaerung_am': null,
        'beratung': 1,
        'abgabepflicht': 'pflicht',
        'frist_abweichend': '2027-09-30',
        'bescheid_vom': '2027-08-16',
        'zugang_am': '2027-08-24',
        'bescheid_ergebnis': -312.45,
        'bescheid_zve': 61240.0,
        'bescheid_einkommensteuer': 9876.0,
        'bescheid_soli': 12.3,
        'bescheid_kirchensteuer': 214.5,
        'zahlbar_bis': '2027-09-24',
        'abrechnung_id': posten.id,
        'schaetzung_am': '2027-06-14',
        'schaetzung_ergebnis': -280.1,
        'schaetzung_zve': 61180.0,
        'schaetzung_einkommensteuer': 9858.0,
        'schaetzung_soli': 11.9,
        'schaetzung_kirchensteuer': 213.9,
        'schaetzung_abgeltungsteuer': 48.2,
        'schaetzung_bereits_gezahlt': 9851.9,
        'schaetzung_vorlaeufig': 0,
        'notiz': 'Per ELSTER',
      },
      {
        'steuerjahr': 2022,
        'person': 'Person 2',
        'abgegeben_am': null,
        'keine_erklaerung_am': '2026-11-30',
        'beratung': null,
        'abgabepflicht': 'freiwillig',
        'frist_abweichend': null,
        'bescheid_vom': null,
        'zugang_am': null,
        'bescheid_ergebnis': null,
        'bescheid_zve': null,
        'bescheid_einkommensteuer': null,
        'bescheid_soli': null,
        'bescheid_kirchensteuer': null,
        'zahlbar_bis': null,
        'abrechnung_id': null,
        'schaetzung_am': null,
        'schaetzung_ergebnis': null,
        'schaetzung_zve': null,
        'schaetzung_einkommensteuer': null,
        'schaetzung_soli': null,
        'schaetzung_kirchensteuer': null,
        'schaetzung_abgeltungsteuer': null,
        'schaetzung_bereits_gezahlt': null,
        'schaetzung_vorlaeufig': null,
        'notiz': '',
      },
    ]);
    // Die festgehaltene Schätzung geht in sich auf.
    expect(9851.9 - (9858 + 11.9 + 213.9 + 48.2), closeTo(-280.1, 0.005));

    // Nach dem Steuerjahr geordnet, weil es hier zugleich die Zeilennummer ist.
    expect(
      [
        for (final h in await db.select(db.steuerhaushalte).get())
          (
            (h.steuerjahr, h.form, h.kinder, h.herkunft, h.festgehaltenAm),
            (h.status1, h.status2, h.kirchensteuer1, h.kirchensteuer2),
          ),
      ],
      [
        (
          (2022, 'unverheiratet', 0, 'bewusst', tag(2026, 11, 30)),
          ('Arbeitnehmer', 'Nicht erwerbstätig', true, false),
        ),
        (
          (2026, 'zusammen', 1, 'abgabe', tag(2027, 6, 14)),
          ('Arbeitnehmer', 'Rentner mit Job', true, false),
        ),
      ],
    );
    expect(await db.einstellung(Einstellung.zusammenveranlagung), 'nein');
    expect(await db.einstellung(Einstellung.haushaltsform), 'unverheiratet');

    expect(
      [
        for (final p in await db.select(db.steuerpersonen).get())
          (
            (p.steuerjahr, p.person, p.steuerklasse, p.lohnersatz),
            (p.mehrereArbeitgeber, p.freibetrag, p.kapitalertraege, p.kapitalertragsteuer),
          ),
      ],
      [
        ((2026, 'Person 1', 'IV mit Faktor', 1860.0), (false, true, 640.2, 32.01)),
        ((2026, 'Person 2', 'IV', null), (null, null, null, null)),
      ],
    );

    expect(
      [
        for (final v in await db.select(db.steuervorauszahlungen).get())
          (
            (v.steuerjahr, v.person, v.faelligAm),
            (v.einkommensteuer, v.soli, v.kirchensteuer),
            (v.bezahltAm, v.ausgabeId, v.notiz),
          ),
      ],
      [
        (
          (2027, 'Person 1', tag(2027, 3, 10)),
          (250.0, 5.0, 20.0),
          (tag(2027, 3, 9), ausgabe.id, 'laut Bescheid'),
        ),
        ((2027, 'Person 1', tag(2027, 3, 10)), (50.0, 0.0, 0.0), (null, null, '')),
      ],
    );

    expect(
      [
        for (final b in await db.select(db.bewilligungen).get())
          (
            (b.art, b.von, b.bis, b.betragMonat),
            (b.beantragtAm, b.bescheidVom, b.einnahmeId, b.notiz),
          ),
      ],
      [
        (
          ('wohngeld', tag(2027, 1, 1), tag(2027, 12, 31), 180.0),
          (tag(2026, 11, 5), tag(2026, 12, 1), einnahme.id, 'Wohngeldstelle, Zimmer 12'),
        ),
        (('kinderzuschlag', null, null, null), (tag(2026, 11, 20), null, null, '')),
      ],
    );

    // Die neuen Spalten vorhandener Tabellen: Alle übrigen Zeilen haben dort
    // nichts.
    expect(
      {
        for (final a in await db.select(db.steuerangaben).get())
          if (a.vorlaeufig != null) (a.steuerjahr, a.person): (a.bruttolohn, a.vorlaeufig),
      },
      {(2027, 'Person 1'): (42000.0, true)},
    );
    final eckdaten = await db.select(db.nebenkosteneckdaten).getSingle();
    expect((eckdaten.abrechnungNr, eckdaten.paragraf35aFestgehaltenAm), (2, tag(2026, 11, 20)));
    expect(
      {for (final p in await db.select(db.personen).get()) p.person: p.elterneigenschaft},
      {'Person 1': true, 'Person 2': null},
    );
    final belege = await (db.select(db.steuerbelege)
          ..orderBy([(b) => OrderingTerm(expression: b.id)]))
        .get();
    final zeitraum = (tag(2025, 1, 1), tag(2025, 12, 31));
    expect(
      [
        for (final b in belege)
          if (b.herkunft != null)
            (
              (b.beschreibung, b.steuerkategorie, b.person, b.datum, b.betrag),
              (b.herkunft, b.nebenkostenNr, b.steuerjahr, b.buchungId, b.zahlungId),
              (b.zeitraumVon, b.zeitraumBis),
            ),
      ],
      [
        (
          (
            'Privathaftpflicht',
            'Sonstige Vorsorge (Haftpflicht, BU, Unfall)',
            'Gemeinsam',
            tag(2026, 7, 1),
            65.0,
          ),
          ('zahlung', null, null, null, beitrag.id),
          (null, null),
        ),
        (
          (
            'Nebenkostenabrechnung – haushaltsnahe Dienstleistungen',
            'Haushaltsnahe Dienstleistungen',
            'Gemeinsam',
            tag(2026, 10, 15),
            765.0,
          ),
          ('nebenkosten', 2, 2025, null, null),
          zeitraum,
        ),
        (
          (
            'Nebenkostenabrechnung – Handwerkerleistungen',
            'Handwerkerleistungen (Arbeitskosten)',
            'Gemeinsam',
            tag(2026, 10, 15),
            120.0,
          ),
          ('nebenkosten', 2, 2025, null, null),
          zeitraum,
        ),
        (
          ('Drogerie', 'Krankheitskosten', 'Person 1', tag(2026, 11, 18), 91.15),
          ('buchung', null, null, drogerie.id, null),
          (null, null),
        ),
      ],
    );
    for (final b in belege.where((b) => b.herkunft == null)) {
      expect(
        (b.nebenkostenNr, b.zeitraumVon, b.zeitraumBis, b.steuerjahr, b.buchungId, b.zahlungId),
        (null, null, null, null, null, null),
        reason: b.beschreibung,
      );
    }

    // Der Haken für 2025 steht allein, ohne Zeile bei den Erklärungen.
    expect(
      [
        for (final e in await db.select(db.erledigteTermine).get())
          if (e.art == 'steuererklaerung') e.kennung,
      ],
      ['2025'],
    );
    expect((db.umstellung!.von, db.umstellung!.nach), (22, AppDatenbank.schema));
    expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
  });
}

/// Was `finanzplanung-v23.sqlite` in den Spalten trägt, die mit Stand 23
/// dazukamen: je Tabelle und Zeile alles, was nicht leer ist. Die Werte sind die
/// Eingaben aus `tool/altstand_test.dart`.
final _angabenStand23 = <String, Map<int, Map<String, Object>>>{
  'objekte': {
    1: {
      'id': 1,
      'name': 'Wohnung',
      'wohnform': 'Miete',
      'wohnflaeche': 85.0,
      'personen': 3,
      'hauptwohnung': 1,
      'eingezogen_am': '2020-03-01',
      'position': 1,
      'zahlung_ausgabe_id': 1,
    },
    2: {
      'id': 2,
      'name': 'Ferienhaus',
      'wohnform': 'Eigentumswohnung',
      'wohnflaeche': 54.0,
      'quote': 0.5,
      'mea_eigen': 84.0,
      'mea_gesamt': 1000.0,
      'selbst_bewohnt': 0,
      'hauptwohnung': 0,
      'position': 2,
      'zahlung_vertrag_id': 1,
    },
    3: {
      'id': 3,
      'name': 'Frühere Wohnung',
      'wohnform': 'Miete',
      'hauptwohnung': 0,
      'nebenkosten_pauschale': 1,
      'beendet_am': '2020-02-29',
      'position': 3,
    },
  },
  'nebenkosteneckdaten': {
    1: {'objekt_id': 1},
    3: {
      'objekt_id': 2,
      'art': 'hausgeld',
      'abrechnung_vom': '2025-04-15',
      'zahlungsziel': '2025-06-02',
      'beglichen_am': '2025-06-02',
      'beschluss_am': '2025-05-15',
      'faellig_laut_beschluss': '2025-06-02',
      'vorauszahlung_summe': 900.0,
      'vorauszahlung_angerechnet': 880.0,
      'vorauszahlung_ruecklage': 180.0,
      'ergebnis_laut_abrechnung': 48.0,
      'quote': 0.5,
      'mit_quote': 1,
      'mea_eigen': 84.0,
      'mea_gesamt': 1000.0,
      'paragraf35a_getragen_haushaltsnah': 84.0,
      'paragraf35a_getragen_handwerker': 60.5,
    },
    4: {
      'objekt_id': 2,
      'art': 'hausgeld',
      'berichtigt_id': 3,
      'abrechnung_vom': '2025-09-01',
      'beglichen_am': '2025-11-20',
      'beschluss_am': '2025-10-20',
      'ergebnis_laut_abrechnung': 36.5,
      'quote': 0.5,
      'mea_eigen': 84.0,
      'mea_gesamt': 1000.0,
    },
    5: {
      'objekt_id': 1,
      'art': 'beides',
      'abrechnung_vom': '2025-10-09',
      'ergebnis_laut_abrechnung': 36.67,
      'nutzung_von': '2024-02-01',
      'nutzung_bis': '2024-11-30',
      'zeitanteil_art': 'monate',
      'einwendung_am': '2025-10-20',
      'einwendung_notiz': 'Stellplatz doppelt berechnet',
      'erledigt_am': '2025-11-03',
      'erledigt_notiz': 'Berichtigung nicht nötig',
      'einsicht_verlangt_am': '2025-10-21',
      'einsicht_genommen_am': '2025-10-28',
      'verbrauchsanteil_heizung': 70.0,
      'verbrauchsanteil_warmwasser': 60.0,
      'verbrauch_geschaetzt': 0,
      'kuerzung_nicht_nach_verbrauch': 0,
      'kuerzung_nicht_fernablesbar': 1,
      'kuerzung_ohne_information': 1,
      'co2_menge_kg': 9450.0,
      'co2_kosten': 425.25,
      'co2_anteil_genannt': 1,
      'co2_stufe_genannt': 0,
      'co2_grundlagen_genannt': 1,
    },
  },
  'nebenkostenpositionen': {
    for (var id = 1; id <= 16; id++) id: {'eckdaten_id': 1},
    17: {'eckdaten_id': 3, 'katalog': 'verwaltung', 'anteil_laut_abrechnung': 672.0},
    18: {'eckdaten_id': 3, 'katalog': 'instandhaltung', 'teil': 'aus_ruecklage'},
    19: {'eckdaten_id': 5, 'katalog': 'nr4', 'zeitanteil': 'voll', 'heizkosten': 1},
    20: {
      'eckdaten_id': 5,
      'katalog': 'nr9',
      'eigener_wert': 1.0,
      'gesamtwert': 24.0,
      'mass_einheit': 'Stellplätze',
      'anteil_laut_abrechnung': 83.33,
      'zeitanteil': 'anteilig',
    },
  },
  'zaehler': {
    for (final id in [1, 2, 3, 5, 6]) id: {'objekt_id': 1},
    4: {'objekt_id': 1, 'co2_weitere_geraete': 1, 'co2_gewerblich': 0},
    7: {
      'objekt_id': 2,
      'ableseintervall_tage': 0,
      'mit_quote': 1,
      'vertrag_id': 1,
      'vertragsart': 'sondervertrag',
      'anzahl_zaehlwerke': 3,
      'zaehlwerk_name': 'Tag',
      'zaehlwerk2_name': 'Nacht',
      'zaehlwerk3_name': 'Wochenende',
      'stand_bei_beginn2': 1640.0,
      'stand_bei_beginn3': 240.0,
    },
    8: {
      'objekt_id': 2,
      'abgeschlossen_am': '2025-12-31',
      'ableseintervall_tage': 60,
      'verbrauchsprofil': 'heizung',
      'anteil_gleichmaessig': 0.18,
      'ausgabe_id': 1,
      'eichung_bis': '2029-12-31',
    },
    9: {
      'objekt_id': 2,
      'ableseintervall_tage': 0,
      'einnahme_id': 6,
      'richtung': 'einspeisung',
    },
    10: {
      'objekt_id': 1,
      'ableseintervall_tage': 0,
      'hauptzaehler_id': 2,
      'unterzaehler_art': 'abzug',
      'eichjahr': 2021,
    },
  },
  'zaehlerstaende': {
    29: {'ablesart': 'versorger', 'stand2': 2050.0, 'stand3': 310.0},
    30: {
      'ablesart': 'selbst',
      'stand2': 2168.2,
      'neuer_stand2': 1.5,
      'stand3': 341.7,
      'neuer_stand3': 0.5,
    },
  },
  'preisstaende': {
    5: {'abschlaege_jahr': 11, 'mitgeteilt_am': '2024-11-18'},
  },
  'preisbestandteile': {
    10: {'zaehlwerk': 1},
    11: {'zaehlwerk': 2},
    12: {'zaehlwerk': 3},
    13: {'ohne_abzugszaehler': 1},
  },
  'lieferungen': {
    1: {'rechnung_am': '2026-10-14', 'co2_menge_kg': 5320.0, 'co2_kosten': 319.2},
  },
  'zaehlerabrechnungen': {
    3: {
      'quote': 0.5,
      'rechnung_am': '2025-09-22',
      'erhalten_am': '2025-09-25',
      'zahlungsziel': '2025-10-15',
      'guthaben_verwendung': 'ausgezahlt',
      'co2_menge_kg': 498.2,
      'co2_kosten': 22.4,
      'anfangsstand2': 1640.0,
      'endstand2': 2050.0,
      'anfangsstand3': 240.0,
      'endstand3': 310.0,
    },
  },
  'abrechnungen': {
    8: {
      'herkunft': 'zaehler',
      'herkunft_kennung': '7/2025-08-31',
      'herkunft_betrag': 20.2,
      'herkunft_faellig_am': '2025-10-15',
    },
  },
  'rentenangaben': {
    2: {'gesetzliche_einnahme_id': 8, 'betriebs_einnahme_id': 8, 'private_einnahme_id': 8},
  },
  'vertraege': {
    1: {'objekt_id': 1},
  },
  'ausgaben': {
    1: {'objekt_id': 1},
  },
};
