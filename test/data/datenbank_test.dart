import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rueckweg_stand.dart' show loescheWohngeldpruefung, rohzugriff;

void main() {
  // Die Tests zur Migration öffnen bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('Neue Datenbank', () {
    test('enthält Intervalle und Auswahllisten der Finanzmappe', () async {
      final intervalle = await db.select(db.intervalle).get();
      expect({for (final i in intervalle) i.intervall: i.zahlungenProJahr},
          {'monatlich': 12, 'vierteljährlich': 4, 'halbjährlich': 2, 'jährlich': 1});

      expect(await db.listenwerteVon(Listen.vertragsstatus), ['Aktiv', 'Gekündigt']);
      final kategorien = await db.listenwerteVon(Listen.kategorienAusgaben);
      expect(kategorien.first, 'Wohnen');
      expect(kategorien, hasLength(11));
    });

    test('enthält alle Steuerparameter mit Stand 2026 und den gelieferten Stand 2027', () async {
      final zeilen = await db.select(db.parameterwerte).get();
      final zweite = parameterlieferungen[1];
      final geliefert = [for (final werte in zweite.jahre.values) ...werte];
      expect(zeilen, hasLength(steuerparameter2026.length + geliefert.length));
      expect(
        {
          for (final z in zeilen)
            if (z.gueltigAbJahr == 2026) (z.schluessel, z.wert, z.bezeichnung, z.hinweis),
        },
        {for (final p in steuerparameter2026) (p.schluessel, p.wert, p.bezeichnung, p.hinweis)},
      );
      for (final MapEntry(key: jahr, value: werte) in zweite.jahre.entries) {
        expect(
          {
            for (final z in zeilen)
              if (z.gueltigAbJahr == jahr) (z.schluessel, z.wert, z.hinweis),
          },
          {for (final w in werte) (w.schluessel, w.wert, w.hinweis)},
        );
      }
      expect((await db.parametersatz(2026)).wert('P_GFB'), 12348);
      // Eine neue Datenbank hat nichts nachzumelden – auch nicht die jüngste
      // Lieferung, die nur Werte der zweiten bestätigt.
      final letzte = parameterlieferungen.last.nummer;
      expect(await db.einstellung(Einstellung.parameterLieferung), '$letzte');
      expect(await db.einstellung(Einstellung.parameterLieferungGemeldet), '$letzte');
    });

    test('startet mit den Vorgaben aus dem Blatt Einstellungen', () async {
      expect(await db.einstellung(Einstellung.warnfristTage), '60');
      expect(await db.einstellung(Einstellung.planjahr), DateTime.now().year.toString());
      expect(await db.select(db.personen).get(), hasLength(2));
      expect(await db.einstellung(Einstellung.terminVorschauMonate), '24');
      expect(await db.select(db.einstellungen).get(), hasLength(Einstellung.values.length));
    });

    test('nennt die Form des Haushalts noch nicht', () async {
      final zeilen = await db.select(db.einstellungen).get();
      expect(
        [for (final z in zeilen) if (z.schluessel == 'haushaltsform') z.wert],
        [''],
      );
      expect(await db.einstellung(Einstellung.haushaltsform), '');
    });
  });

  test('eine ältere Datenbank bekommt fehlende Einstellungen beim Öffnen nachgetragen', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/alt.sqlite');

    // Stand vor dem Modul Termine: ohne Vorschau, mit geänderter Warnfrist.
    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.setzeEinstellung(Einstellung.warnfristTage, '45');
    await (alt.delete(alt.einstellungen)
          ..where((e) => e.schluessel.equals(Einstellung.terminVorschauMonate.schluessel)))
        .go();
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    expect(await neu.einstellung(Einstellung.terminVorschauMonate), '24');
    expect(await neu.einstellung(Einstellung.warnfristTage), '45');
  });

  test('das bestätigte Planjahr des Wohngelds kommt leer dazu, ohne Umstellung und ohne Kopie; '
      'ein gesetzter Wert bleibt', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('test/fixtures/schema/finanzplanung-v23.sqlite')
        .copySync('${ordner.path}/finanzplanung.sqlite');
    // Die Vorlage kennt die Einstellung schon; hier soll sie noch fehlen.
    expect(await rohzugriff(datei, loescheWohngeldpruefung), 1);
    var kannteSie = true;

    Future<String> oeffneUndLies({String? setze}) async {
      final offen = AppDatenbank(
        NativeDatabase(datei, setup: (roh) {
          kannteSie = roh.select("SELECT 1 FROM einstellungen WHERE schluessel = "
              "'wohngeld_geprueft_ab'").isNotEmpty;
        }),
        uhr: () => DateTime(2027, 1, 10, 7),
      );
      try {
        final wert = await offen.einstellung(Einstellung.wohngeldGeprueftAb);
        expect(offen.umstellung, isNull);
        if (setze != null) await offen.setzeEinstellung(Einstellung.wohngeldGeprueftAb, setze);
        return wert;
      } finally {
        await offen.close();
      }
    }

    expect(await oeffneUndLies(setze: '2027'), '');
    expect(kannteSie, isFalse);
    expect(await oeffneUndLies(), '2027');
    expect(kannteSie, isTrue);
    expect(AppDatenbank.schema, 23);
    expect(AppDatenbank.standImKopf(datei.path), 23);
    expect([for (final e in ordner.listSync()) e.uri.pathSegments.last], ['finanzplanung.sqlite']);
  });

  test('ein neuer Parameterstand gilt erst ab seinem Jahr', () async {
    final jahr = neuestesParameterjahr + 1;
    await db.into(db.parameterwerte).insert(ParameterwerteCompanion.insert(
          schluessel: 'P_GFB',
          gueltigAbJahr: jahr,
          wert: 13000,
          bezeichnung: 'Grundfreibetrag',
        ));
    // Die jüngste Lieferung nennt nicht jeden Schlüssel – maßgeblich ist der
    // jüngste gelieferte Wert.
    final geliefert = gelieferterWert('P_GFB', neuestesParameterjahr, parameterlieferungen)!;
    expect((await db.parametersatz(jahr - 1)).wert('P_GFB'), geliefert.wert);
    expect((await db.parametersatz(jahr)).wert('P_GFB'), 13000);
  });

  test('Kalendertage bleiben beim Speichern unverändert', () async {
    final beginn = DateTime.utc(2025, 6, 1);
    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Strom',
          kategorie: 'Energie',
          betrag: 95,
          intervall: 'monatlich',
          beginn: Value(beginn),
          mindestlaufzeitMonate: const Value(12),
        ));
    final vertrag = await db.select(db.vertraege).getSingle();
    expect(vertrag.beginn, beginn);
    expect(vertrag.status, 'Aktiv');

    final roh = await db.customSelect('SELECT beginn FROM vertraege').getSingle();
    expect(roh.read<String>('beginn'), '2025-06-01');
  });
}
