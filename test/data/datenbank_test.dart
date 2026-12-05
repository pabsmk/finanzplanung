import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:flutter_test/flutter_test.dart';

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

    test('enthält alle Steuerparameter mit Stand 2026', () async {
      final zeilen = await db.select(db.parameterwerte).get();
      expect(zeilen, hasLength(steuerparameter2026.length));
      expect((await db.parametersatz(2026)).wert('P_GFB'), 12348);
    });

    test('startet mit den Vorgaben aus dem Blatt Einstellungen', () async {
      expect(await db.einstellung(Einstellung.warnfristTage), '60');
      expect(await db.einstellung(Einstellung.planjahr), DateTime.now().year.toString());
      expect(await db.select(db.personen).get(), hasLength(2));
      expect(await db.einstellung(Einstellung.terminVorschauMonate), '24');
      expect(await db.select(db.einstellungen).get(), hasLength(Einstellung.values.length));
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

  test('ein neuer Parameterstand gilt erst ab seinem Jahr', () async {
    await db.into(db.parameterwerte).insert(ParameterwerteCompanion.insert(
          schluessel: 'P_GFB',
          gueltigAbJahr: 2028,
          wert: 13000,
          bezeichnung: 'Grundfreibetrag',
        ));
    expect((await db.parametersatz(2027)).wert('P_GFB'), 12348);
    expect((await db.parametersatz(2028)).wert('P_GFB'), 13000);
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
