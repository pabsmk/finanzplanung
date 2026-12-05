import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stichtag der Oberflächentests – derselbe wie in der Finanzmappe.
final testStichtag = DateTime.utc(2026, 12, 3);

/// Uhrzeit der Oberflächentests: morgens am Stichtag, vor den Erinnerungen.
final testUhrzeit = DateTime(2026, 12, 3, 8);

/// Datenordner der Oberflächentests – der Standardordner aus dem Figma-Entwurf.
/// Es gibt ihn nicht; die Datenbank liegt im Arbeitsspeicher.
const testDatenordner = r'C:\Users\Markus\AppData\Roaming\de.finanzplanung\finanzplanung';

/// Startet die App in der Fenstergröße des Figma-Entwurfs mit einer
/// Datenbank im Arbeitsspeicher. [vorbereiten] legt vorab Testdaten an;
/// [ueberschreiben] ersetzt weitere Anbieter, z. B. die Dateiauswahl;
/// [speicherort] ersetzt den Dienst, der den Datenordner kennt.
Future<AppDatenbank> starteApp(
  WidgetTester tester, {
  Future<void> Function(AppDatenbank db)? vorbereiten,
  List<Override> ueberschreiben = const [],
  Speicherortdienst? speicherort,
}) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final db = AppDatenbank(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.runAsync(() async {
    // Das Planjahr richtet sich sonst nach dem Tag, an dem der Test läuft.
    await (db.update(db.einstellungen)
          ..where((e) => e.schluessel.equals(Einstellung.planjahr.schluessel)))
        .write(EinstellungenCompanion(wert: Value('${testStichtag.year}')));
    await vorbereiten?.call(db);
  });

  await tester.pumpWidget(ProviderScope(
    overrides: [
      datenbankProvider.overrideWithValue(db),
      speicherortdienstProvider.overrideWithValue(
        speicherort ??
            Speicherortdienst(standardordner: () async => testDatenordner, umgebung: const {}),
      ),
      stichtagProvider.overrideWithValue(testStichtag),
      uhrProvider.overrideWithValue(() => testUhrzeit),
      ...ueberschreiben,
    ],
    child: const FinanzplanungApp(),
  ));
  await tester.pumpAndSettle();
  return db;
}

/// Baut die App ab und lässt die Aufräum-Timer der Datenbank-Abfragen ablaufen.
Future<void> beendeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}
