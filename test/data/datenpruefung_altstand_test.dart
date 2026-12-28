import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

/// Datenbanken mit Beispieldaten, wie die App sie in früheren Ständen des
/// Schemas angelegt hat.
final _altstaende = Directory('test/fixtures/schema')
    .listSync()
    .whereType<File>()
    .where((datei) => datei.path.endsWith('.sqlite'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

/// Die Datenprüfung darf an einem Bestand, den nur die App selbst geschrieben
/// und umgestellt hat, nichts finden – sonst sähe jeder nach dem Update einen
/// Befund, an dem er nichts ändern kann.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;
  AppDatenbank? db;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-datenpruefung'));
  tearDown(() async {
    await db?.close();
    db = null;
    ordner.deleteSync(recursive: true);
  });

  test('es gibt Altstände zum Prüfen', () => expect(_altstaende, isNotEmpty));

  for (final stand in _altstaende) {
    test('${stand.uri.pathSegments.last} hat nach der Umstellung keinen Befund', () async {
      // Auf einer Kopie: Das Öffnen stellt die Datei um.
      final datei =
          stand.copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
      final repo = DatenpruefungRepository(db = AppDatenbank(NativeDatabase(datei)));

      final befunde = await repo.pruefe();

      expect(
        [for (final b in befunde) '${b.art.name} ${b.bezug}: ${b.zeilen.length} Zeile(n)'],
        isEmpty,
      );
      // Geprüft wurde ein Bestand mit Verträgen, Krediten und Zahlungen, kein leerer.
      final bestand = await repo.ladeBestand();
      expect(bestand.vertraege, isNotEmpty);
      expect(bestand.kredite, isNotEmpty);
      expect(bestand.zahlungen, isNotEmpty);
      expect(bestand.zaehler, isNotEmpty);
      if (stand.uri.pathSegments.last == 'finanzplanung-v23.sqlite') {
        // Diese Vorlage bringt mehrere Wohnungen und Abrechnungen mit.
        expect(
          [for (final w in bestand.wohnungen) w.name],
          ['Wohnung', 'Ferienhaus', 'Frühere Wohnung'],
        );
        expect({for (final z in bestand.zaehler) z.wohnung}, {1, 2});
        expect(
          {for (final a in bestand.abrechnungen) a.id: a.wohnung},
          {1: 1, 3: 2, 4: 2, 5: 1},
        );
      } else {
        // Zu der einen Wohnung, die dabei entsteht, gehört jeder Zähler.
        final wohnung = bestand.wohnungen.single.id;
        expect({for (final z in bestand.zaehler) z.wohnung}, {wohnung});
      }
    });
  }
}
