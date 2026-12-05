import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Die Tests öffnen bewusst mehrere Datenbanken nebeneinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory wurzel;
  late String standard;
  late String ziel;

  String pfad(String ordner, String name) => '$ordner${Platform.pathSeparator}$name';

  Speicherortdienst dienst({Map<String, String> umgebung = const {}}) => Speicherortdienst(
        standardordner: () async => standard,
        umgebung: umgebung,
        uhr: () => DateTime(2026, 12, 3, 9, 30),
      );

  /// Legt in [ordner] eine Datenbank der App mit dem Planjahr [planjahr] an.
  Future<void> legeDatenbankAn(String ordner, String planjahr) async {
    Directory(ordner).createSync(recursive: true);
    final db = AppDatenbank(NativeDatabase(File(pfad(ordner, datenbankdatei))));
    await db.setzeEinstellung(Einstellung.planjahr, planjahr);
    await db.close();
  }

  Future<String> planjahrIn(String datei) async {
    final db = AppDatenbank(NativeDatabase(File(datei)));
    try {
      return await db.einstellung(Einstellung.planjahr);
    } finally {
      await db.close();
    }
  }

  setUp(() {
    wurzel = Directory.systemTemp.createTempSync('finanzplanung_speicherort');
    standard = pfad(wurzel.path, 'standard');
    ziel = pfad(wurzel.path, 'ziel');
    Directory(standard).createSync();
  });
  tearDown(() async {
    // Eine im Hintergrund geöffnete Datenbank gibt ihre Datei erst frei, wenn
    // sie geschlossen ist.
    for (var versuch = 0;; versuch++) {
      try {
        wurzel.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (versuch == 60) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  group('Datenordner', () {
    test('ohne Vorgabe gilt der Standardordner', () async {
      final ort = await dienst().aktuell();
      expect(ort.ordner, standard);
      expect(ort.quelle, Speicherortquelle.standard);
      expect(ort.fehlt, isFalse);
    });

    test('ein gemerkter Ordner gilt, solange dort die Datenbank liegt', () async {
      await legeDatenbankAn(ziel, '2026');
      await dienst().merke(ziel);
      expect(File(pfad(standard, merkdatei)).readAsStringSync(), ziel);

      var ort = await dienst().aktuell();
      expect(ort.ordner, ziel);
      expect(ort.quelle, Speicherortquelle.gewaehlt);
      expect(ort.fehlt, isFalse);

      // Laufwerk nicht verbunden: Der Ordner bleibt gewählt, die Datenbank fehlt.
      Directory(ziel).deleteSync(recursive: true);
      ort = await dienst().aktuell();
      expect(ort.ordner, ziel);
      expect(ort.fehlt, isTrue);
    });

    test('der Standardordner wird nicht eigens gemerkt', () async {
      await dienst().merke(ziel);
      await dienst().merke(standard.toUpperCase());
      expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);

      await dienst().merke(ziel);
      await dienst().merke(null);
      expect(File(pfad(standard, merkdatei)).existsSync(), isFalse);
      expect((await dienst().aktuell()).quelle, Speicherortquelle.standard);
    });

    test('die Umgebungsvariable geht dem gemerkten Ordner vor', () async {
      await dienst().merke(ziel);
      final fest = pfad(wurzel.path, 'probe');
      final ort = await dienst(umgebung: {datenordnerVariable: ' $fest '}).aktuell();
      expect(ort.ordner, fest);
      expect(ort.quelle, Speicherortquelle.umgebung);
      expect(ort.fehlt, isFalse);
    });
  });

  group('Zielordner prüfen', () {
    test('der aktuelle Ordner, ein leerer und einer mit Datenbank', () async {
      expect((await dienst().pruefe('$standard${Platform.pathSeparator}')).zustand,
          Zielzustand.aktuell);

      // Ein leerer Ordner – auch einer, den es noch nicht gibt.
      expect((await dienst().pruefe(ziel)).zustand, Zielzustand.leer);
      expect(Directory(ziel).listSync(), isEmpty);
      File(pfad(ziel, datenbankdatei)).writeAsBytesSync(const []);
      expect((await dienst().pruefe(ziel)).zustand, Zielzustand.leer);

      File(pfad(ziel, datenbankdatei)).deleteSync();
      await legeDatenbankAn(ziel, '2026');
      final vorhanden = await dienst().pruefe(ziel);
      expect(vorhanden.zustand, Zielzustand.vorhanden);
      expect(vorhanden.geaendert, File(pfad(ziel, datenbankdatei)).lastModifiedSync());
    });

    test('fremde Dateien und Datenbanken einer neueren Version werden erkannt', () async {
      Directory(ziel).createSync();
      final datei = File(pfad(ziel, datenbankdatei));
      datei.writeAsStringSync('Das ist keine Datenbank. ' * 8);
      expect((await dienst().pruefe(ziel)).zustand, Zielzustand.fremd);
      datei.writeAsStringSync('kurz');
      expect((await dienst().pruefe(ziel)).zustand, Zielzustand.fremd);

      datei.deleteSync();
      await legeDatenbankAn(ziel, '2026');
      // Die Schemaversion steht im Dateikopf ab Byte 60.
      final bytes = datei.readAsBytesSync();
      bytes.setRange(60, 64, [0, 0, 0, AppDatenbank.schema + 1]);
      datei.writeAsBytesSync(bytes);
      expect((await dienst().pruefe(ziel)).zustand, Zielzustand.zuNeu);
    });

    test('ein Ordner, in den sich nicht schreiben lässt, ist gesperrt', () async {
      final datei = File(pfad(wurzel.path, 'datei.txt'))..writeAsStringSync('x');
      expect((await dienst().pruefe(pfad(datei.path, 'unterordner'))).zustand,
          Zielzustand.gesperrt);
    });
  });

  group('Umzug', () {
    late AppDatenbank db;

    setUp(() async {
      db = AppDatenbank(NativeDatabase(File(pfad(standard, datenbankdatei))));
      await db.setzeEinstellung(Einstellung.planjahr, '2031');
    });
    tearDown(() => db.close());

    test('kopiert Datenbank und Jahresarchive und lässt die alten Dateien liegen', () async {
      File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).writeAsStringSync('Archiv 2025');
      File(pfad(standard, 'finanzplanung-archiv-2026.sqlite')).writeAsStringSync('Archiv 2026');
      File(pfad(standard, 'notizen.txt')).writeAsStringSync('gehört nicht dazu');
      Directory(ziel).createSync();
      File(pfad(ziel, 'finanzplanung-archiv-2026.sqlite')).writeAsStringSync('schon da');
      expect(await dienst().archivanzahl(), 2);

      await dienst().umziehen(db, ziel, Umzugsart.kopieren);

      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2031');
      expect(File(pfad(ziel, 'finanzplanung-archiv-2025.sqlite')).readAsStringSync(),
          'Archiv 2025');
      // Ein gleichnamiges Archiv im Ziel wird nicht überschrieben.
      expect(File(pfad(ziel, 'finanzplanung-archiv-2026.sqlite')).readAsStringSync(), 'schon da');
      expect(File(pfad(ziel, 'notizen.txt')).existsSync(), isFalse);
      expect(File(pfad(standard, datenbankdatei)).existsSync(), isTrue);
      expect(File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).existsSync(), isTrue);

      final ort = await dienst().aktuell();
      expect(ort.ordner, ziel);
      expect(ort.quelle, Speicherortquelle.gewaehlt);
      expect(ort.fehlt, isFalse);
    });

    test('kopiert nicht über eine vorhandene Datenbank', () async {
      await legeDatenbankAn(ziel, '2020');
      await expectLater(dienst().umziehen(db, ziel, Umzugsart.kopieren), throwsStateError);
      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2020');
      expect((await dienst().aktuell()).quelle, Speicherortquelle.standard);
    });

    test('„verwenden“ merkt sich nur den Ordner', () async {
      await legeDatenbankAn(ziel, '2020');
      await dienst().umziehen(db, ziel, Umzugsart.verwenden);

      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2020');
      expect(Directory(ziel).listSync(), hasLength(1));
      expect((await dienst().aktuell()).ordner, ziel);
    });

    test('„ersetzen“ benennt die vorhandene Datenbank um, statt sie zu löschen', () async {
      await legeDatenbankAn(ziel, '2020');
      File(pfad(ziel, '$datenbankdatei-journal')).writeAsStringSync('Journal');
      expect(dienst().ersetztName(ziel), 'finanzplanung-ersetzt-2026-12-03.sqlite');

      await dienst().umziehen(db, ziel, Umzugsart.ersetzen);

      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2031');
      final ersetzt = pfad(ziel, 'finanzplanung-ersetzt-2026-12-03.sqlite');
      expect(File('$ersetzt-journal').readAsStringSync(), 'Journal');
      expect(File(pfad(ziel, '$datenbankdatei-journal')).existsSync(), isFalse);
      File('$ersetzt-journal').deleteSync();
      expect(await planjahrIn(ersetzt), '2020');
      // Am selben Tag ein zweites Mal: Der erste Stand bleibt erhalten.
      expect(dienst().ersetztName(ziel), 'finanzplanung-ersetzt-2026-12-03-2.sqlite');
    });
  });

  group('die App', () {
    // Die Datenbank fragt beim Öffnen nach dem Ordner für temporäre Dateien.
    const kanal = MethodChannel('plugins.flutter.io/path_provider');
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kanal, (_) async => Directory.systemTemp.path);
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, null));

    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [speicherortdienstProvider.overrideWithValue(dienst())],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('arbeitet nach dem Umzug mit der Datenbank im neuen Ordner', () async {
      final c = container();
      final alt = c.read(datenbankProvider);
      await alt.setzeEinstellung(Einstellung.planjahr, '2031');
      expect(File(pfad(standard, datenbankdatei)).existsSync(), isTrue);

      await c.read(speicherortdienstProvider).umziehen(alt, ziel, Umzugsart.kopieren);
      c.invalidate(speicherortProvider);
      c.invalidate(datenbankProvider);

      final neu = c.read(datenbankProvider);
      expect(neu, isNot(same(alt)));
      expect(await neu.einstellung(Einstellung.planjahr), '2031');
      await neu.setzeEinstellung(Einstellung.planjahr, '2032');
      expect((await c.read(speicherortProvider.future)).ordner, ziel);

      // Geschrieben wird nur noch im neuen Ordner.
      c.dispose();
      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2032');
      expect(await planjahrIn(pfad(standard, datenbankdatei)), '2031');
    });

    test('legt im gewählten Ordner keine leere Datenbank an, wenn sie dort fehlt', () async {
      await dienst().merke(ziel);
      final c = container();
      expect((await c.read(speicherortProvider.future)).fehlt, isTrue);

      // Das Öffnen scheitert; der Fehler erreicht auch wartende Abfragen.
      final fehler = <Object>[];
      await runZonedGuarded(() async {
        final db = c.read(datenbankProvider);
        await expectLater(db.einstellung(Einstellung.planjahr), throwsStateError);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }, (e, _) => fehler.add(e));
      expect(fehler, everyElement(isStateError));
      expect(Directory(ziel).existsSync(), isFalse);
    });
  });
}
