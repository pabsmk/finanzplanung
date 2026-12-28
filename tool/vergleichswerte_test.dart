// Schreibt, was die App für die Vergleichshaushalte rechnet – mit dem
// Quelltext, aus dem der Aufruf läuft. Die Werte in
// test/fixtures/vergleichswerte.json stammen vom Stand vor Schema 23 und
// werden nicht neu geschrieben; verglichen wird in
// test/ui/vergleichswerte_test.dart. Aufruf aus dem Projektordner:
//
//   $env:VERGLEICH_ZIEL = "vergleichswerte.json"
//   flutter test tool\vergleichswerte_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../test/ui/vergleichshaushalte.dart';

void main() {
  final ziel = Platform.environment['VERGLEICH_ZIEL'];

  test(
    'Vergleichswerte schreiben',
    skip: ziel == null ? 'VERGLEICH_ZIEL ist nicht gesetzt' : null,
    timeout: const Timeout(Duration(minutes: 8)),
    () async {
      final datei = File(ziel!);
      // Vorhandene Werte bleiben, wie sie sind.
      expect(datei.existsSync(), isFalse, reason: '${datei.path} gibt es schon');
      final ordner = Directory.systemTemp.createTempSync('finanzplanung_vergleich');
      addTearDown(() => ordner.deleteSync(recursive: true));

      final werte = <String, Object?>{};
      for (final haushalt in vergleichshaushalte) {
        final jeStichtag = <String, Object?>{};
        for (final stichtag in vergleichsstichtage) {
          final tag = stichtagname(stichtag);
          final db = await oeffneHaushalt(haushalt, ordner, stichtag: stichtag);
          try {
            jeStichtag[tag] = await leseWerte(
              db,
              stichtag,
              // ignore: avoid_print
              beiFehler: (bereich, f) => print('Fehler: ${haushalt.name}, $tag, $bereich: $f'),
            );
          } finally {
            await db.close();
          }
        }
        werte[haushalt.name] = jeStichtag;
      }
      datei.writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(werte)}\n');
      // ignore: avoid_print
      print('geschrieben: ${datei.path}, ${datei.lengthSync()} Bytes');
    },
  );
}
