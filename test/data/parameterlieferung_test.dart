import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/parameterlieferung_einspielen.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Zeile = (String schluessel, int jahr, double wert, String bezeichnung, String hinweis);

/// Die zweite Lieferung und ihr (einziges) Jahr – Werte und Jahr kommen aus
/// dem Code, damit ein Tausch der Werte die Tests nicht bricht.
final _zweite = parameterlieferungen[1];
final _jahr2 = _zweite.jahre.keys.single;
final _werte2 = _zweite.jahre[_jahr2]!;

Future<List<_Zeile>> _zeilen(AppDatenbank db) async => [
      for (final z in await db.customSelect('SELECT * FROM parameterwerte ORDER BY rowid').get())
        (
          z.read<String>('schluessel'),
          z.read<int>('gueltig_ab_jahr'),
          z.read<double>('wert'),
          z.read<String>('bezeichnung'),
          z.read<String>('hinweis'),
        ),
    ];

Set<_Zeile> _erwartet(Iterable<GelieferterWert> werte, int jahr) => {
      for (final w in werte)
        (w.schluessel, jahr, w.wert, parameterkatalog[w.schluessel]!.bezeichnung, w.hinweis),
    };

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;
  late File datei;

  setUp(() {
    ordner = Directory.systemTemp.createTempSync('finanzplanung-lieferung');
    datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
  });
  tearDown(() => ordner.deleteSync(recursive: true));

  Future<AppDatenbank> oeffne({bool imHintergrund = false}) async {
    final db = AppDatenbank(
      imHintergrund ? NativeDatabase.createInBackground(datei) : NativeDatabase(datei),
    );
    await db.customSelect('SELECT 1').get();
    return db;
  }

  /// Öffnet [datei], führt [anweisungen] aus und schließt sie wieder; gibt
  /// die Parameterwerte zurück, wie sie danach in der Datei stehen.
  Future<List<_Zeile>> aendere(List<String> anweisungen) async {
    final db = await oeffne();
    for (final a in anweisungen) {
      await db.customStatement(a);
    }
    final zeilen = await _zeilen(db);
    await db.close();
    return zeilen;
  }

  /// Der Stand einer Datenbank aus der Version vor der Lieferung: Marken 1,
  /// nur der Stand 2026, der Kirchensteuersatz vom Nutzer auf 8 % gesetzt.
  Future<List<_Zeile>> vorDemUpdate() => aendere([
        "UPDATE einstellungen SET wert = '1' WHERE schluessel IN "
            "('${Einstellung.parameterLieferung.schluessel}', "
            "'${Einstellung.parameterLieferungGemeldet.schluessel}')",
        'DELETE FROM parameterwerte WHERE gueltig_ab_jahr <> 2026',
        "UPDATE parameterwerte SET wert = 0.08 WHERE schluessel = 'P_KiSt'",
      ]);

  Future<(String, String)> marken(AppDatenbank db) async => (
        await db.einstellung(Einstellung.parameterLieferung),
        await db.einstellung(Einstellung.parameterLieferungGemeldet),
      );

  test('eine neue Datenbank hat den Stand 2026 und die Lieferung 2, beide Marken auf 2', () async {
    final db = await oeffne();
    addTearDown(db.close);
    final zeilen = await _zeilen(db);
    expect(
      {for (final z in zeilen) if (z.$2 == 2026) z},
      {for (final p in steuerparameter2026) (p.schluessel, 2026, p.wert, p.bezeichnung, p.hinweis)},
    );
    expect({for (final z in zeilen) if (z.$2 == _jahr2) z}, _erwartet(_werte2, _jahr2));
    expect(zeilen, hasLength(steuerparameter2026.length + _werte2.length));
    expect(await marken(db), ('${_zweite.nummer}', '${_zweite.nummer}'));
  });

  test('scheitert das erste Einspielen einer neuen Datenbank, kommt danach keine Übersicht',
      () async {
    // Die Tabelle der Einstellungen so, wie die App sie anlegt – aus einer
    // anderen, neuen Datei.
    final vorlage = AppDatenbank(
      NativeDatabase(File('${ordner.path}${Platform.pathSeparator}vorlage.sqlite')),
    );
    final tabelle = (await vorlage
            .customSelect("SELECT sql FROM sqlite_master WHERE name = 'einstellungen'")
            .getSingle())
        .read<String>('sql');
    await vorlage.close();

    // Die Datei ist neu (Stand 0); nur die Tabelle steht schon da, mit einer
    // Sperre auf der Marke der eingespielten Lieferung.
    final erst = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute(tabelle);
      roh.execute('CREATE TRIGGER sperre BEFORE UPDATE ON einstellungen '
          "WHEN NEW.schluessel = '${Einstellung.parameterLieferung.schluessel}' "
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
    }));
    await erst.customSelect('SELECT 1').get();
    expect((await marken(erst)).$1, '1');
    expect((await _zeilen(erst)).where((z) => z.$2 == _jahr2), isEmpty);
    await erst.customStatement('DROP TRIGGER sperre');
    await erst.close();

    // Der nächste Start holt die Lieferung nach – als wäre die Datenbank neu.
    final db = await oeffne();
    addTearDown(db.close);
    expect(await marken(db), ('${_zweite.nummer}', '${_zweite.nummer}'));
    expect(await EinstellungenRepository(db).offeneParameteruebersicht(), isNull);
  });

  for (final imHintergrund in [false, true]) {
    test(
        'nach dem Update kommen alle Werte der Lieferung dazu, außer dem eigenen '
        'Kirchensteuersatz${imHintergrund ? ' (Datenbank im Hintergrund)' : ''}', () async {
      final vorher = await vorDemUpdate();

      final db = await oeffne(imHintergrund: imHintergrund);
      final zeilen = await _zeilen(db);
      // Die Zeilen 2026 bleiben vorn, wie sie waren.
      expect(zeilen.take(vorher.length), vorher);
      expect(zeilen.skip(vorher.length).toSet(),
          _erwartet(_werte2.where((w) => w.schluessel != 'P_KiSt'), _jahr2));
      expect(await marken(db), ('${_zweite.nummer}', '1'));
      await db.close();
    });
  }

  test('ein gelöschter Stand bleibt weg, ein eigener Stand bleibt, das nächste Öffnen schreibt '
      'nichts', () async {
    await vorDemUpdate();
    await aendere([
      "DELETE FROM parameterwerte WHERE schluessel = 'P_GFB' AND gueltig_ab_jahr = $_jahr2",
      "UPDATE parameterwerte SET wert = 1500 WHERE schluessel = 'P_ANPausch' "
          'AND gueltig_ab_jahr = $_jahr2',
    ]);
    // Das Öffnen in `aendere` hat schon eingespielt – die Änderungen danach
    // gelten als die des Nutzers.
    final db = await oeffne();
    final zeilen = await _zeilen(db);
    expect(zeilen.where((z) => z.$1 == 'P_GFB' && z.$2 == _jahr2), isEmpty);
    expect(zeilen.singleWhere((z) => z.$1 == 'P_ANPausch' && z.$2 == _jahr2).$3, 1500);
    await db.close();

    final bytes = datei.readAsBytesSync();
    await (await oeffne()).close();
    expect(datei.readAsBytesSync(), bytes);
  });

  test('eine Berichtigung ersetzt nur unveränderte Werte, setzt die Marke und läuft nur einmal',
      () async {
    final sachlich = [
      for (final w in _werte2)
        if (!persoenlicheParameter.contains(w.schluessel)) w,
    ];
    final (unveraendert, geaendert, geloescht) = (sachlich[0], sachlich[1], sachlich[2]);
    final dritte = Parameterlieferung(nummer: _zweite.nummer + 1, jahre: {
      _jahr2: [
        for (final w in [unveraendert, geaendert, geloescht])
          GelieferterWert(w.schluessel, w.wert + 1, 'berichtigt'),
      ],
    });
    final lieferungen = [...parameterlieferungen, dritte];

    final db = await oeffne();
    await db.customStatement('UPDATE parameterwerte SET wert = wert + 7 '
        "WHERE schluessel = '${geaendert.schluessel}' AND gueltig_ab_jahr = $_jahr2");
    await db.customStatement('DELETE FROM parameterwerte '
        "WHERE schluessel = '${geloescht.schluessel}' AND gueltig_ab_jahr = $_jahr2");
    final vorher = await _zeilen(db);

    await spieleParameterlieferungenEin(db, neu: false, lieferungen: lieferungen);

    final nachher = await _zeilen(db);
    final k = unveraendert.schluessel;
    expect(nachher, [
      for (final z in vorher)
        z.$1 == k && z.$2 == _jahr2 ? (k, _jahr2, unveraendert.wert + 1, z.$4, 'berichtigt') : z,
    ]);
    expect(await marken(db), ('${dritte.nummer}', '${_zweite.nummer}'));

    // Ein zweiter Lauf findet nichts mehr zu tun.
    await spieleParameterlieferungenEin(db, neu: false, lieferungen: lieferungen);
    expect(await _zeilen(db), nachher);
    await db.close();

    final bytes = datei.readAsBytesSync();
    await (await oeffne()).close();
    expect(datei.readAsBytesSync(), bytes);
  });

  test('eine fehlerhafte Lieferung (Schlüssel doppelt) ändert nichts, das Öffnen geht weiter',
      () async {
    await vorDemUpdate();
    final kaputt = Parameterlieferung(nummer: 2, jahre: {
      _jahr2: [..._werte2, _werte2.first],
    });
    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    // Das Öffnen selbst spielt die echte Lieferung ein; danach den Stand vor
    // dem Update noch einmal herstellen.
    await db.customSelect('SELECT 1').get();
    await db.customStatement('DELETE FROM parameterwerte WHERE gueltig_ab_jahr <> 2026');
    await db.setzeEinstellung(Einstellung.parameterLieferung, '1');
    final vorher = await _zeilen(db);

    await spieleParameterlieferungenEin(
      db,
      neu: false,
      lieferungen: [parameterlieferungen.first, kaputt],
    );

    expect(await _zeilen(db), vorher);
    expect(await marken(db), ('1', '1'));
  });

  test('scheitert das Einfügen mittendrin, bleiben Werte und Marke, wie sie waren', () async {
    await vorDemUpdate();
    final letzter = _werte2.last.schluessel;
    // Das Öffnen in `vorDemUpdate` hat schon eingespielt; noch einmal zurück.
    final vorher = await aendere([
      'DELETE FROM parameterwerte WHERE gueltig_ab_jahr <> 2026',
      "UPDATE einstellungen SET wert = '1' "
          "WHERE schluessel = '${Einstellung.parameterLieferung.schluessel}'",
      'CREATE TRIGGER sperre BEFORE INSERT ON parameterwerte '
          "WHEN NEW.schluessel = '$letzter' BEGIN SELECT RAISE(ABORT, 'gesperrt'); END",
    ]);

    final db = await oeffne();
    expect(await _zeilen(db), vorher);
    expect(await marken(db), ('1', '1'));
    await db.customStatement('DROP TRIGGER sperre');
    await db.close();

    // Der nächste Start versucht es wieder.
    final wieder = await oeffne();
    expect(await marken(wieder), ('${_zweite.nummer}', '1'));
    expect((await _zeilen(wieder)).where((z) => z.$2 == _jahr2), isNotEmpty);
    await wieder.close();
  });
}
