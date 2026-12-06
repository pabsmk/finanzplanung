import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/app/datendateien.dart';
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

  /// Schreibt [stand] als Stand des Schemas in den Kopf der Datenbank in
  /// [ordner] – er steht dort ab Byte 60.
  void setzeStand(String ordner, int stand) {
    final datei = File(pfad(ordner, datenbankdatei));
    final bytes = datei.readAsBytesSync();
    bytes.setRange(60, 64, [0, 0, 0, stand]);
    datei.writeAsBytesSync(bytes);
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

    test('der Stand der Datenbank steht im Speicherort – in jedem der drei Ordner', () async {
      final fest = pfad(wurzel.path, 'probe');
      for (final ordner in [standard, ziel, fest]) {
        await legeDatenbankAn(ordner, '2026');
      }

      final imStandard = await dienst().aktuell();
      expect(imStandard.quelle, Speicherortquelle.standard);
      expect(imStandard.stand, AppDatenbank.schema);
      expect(imStandard.zuNeu, isFalse);
      expect(imStandard.wirdUmgestellt, isFalse);

      await dienst().merke(ziel);
      final imGewaehlten = await dienst().aktuell();
      expect(imGewaehlten.quelle, Speicherortquelle.gewaehlt);
      expect(imGewaehlten.stand, AppDatenbank.schema);
      expect(imGewaehlten.zuNeu, isFalse);

      final imVorgegebenen = await dienst(umgebung: {datenordnerVariable: fest}).aktuell();
      expect(imVorgegebenen.quelle, Speicherortquelle.umgebung);
      expect(imVorgegebenen.stand, AppDatenbank.schema);
      expect(imVorgegebenen.zuNeu, isFalse);
    });

    test('eine Datenbank aus einer neueren Version wird beim Start erkannt', () async {
      final fest = pfad(wurzel.path, 'probe');
      for (final ordner in [standard, ziel, fest]) {
        await legeDatenbankAn(ordner, '2026');
        setzeStand(ordner, AppDatenbank.schema + 1);
      }

      final imStandard = await dienst().aktuell();
      expect(imStandard.stand, AppDatenbank.schema + 1);
      expect(imStandard.zuNeu, isTrue);
      expect(imStandard.wirdUmgestellt, isFalse);

      await dienst().merke(ziel);
      final imGewaehlten = await dienst().aktuell();
      expect(imGewaehlten.ordner, ziel);
      expect(imGewaehlten.zuNeu, isTrue);
      expect(imGewaehlten.fehlt, isFalse);

      final imVorgegebenen = await dienst(umgebung: {datenordnerVariable: fest}).aktuell();
      expect(imVorgegebenen.ordner, fest);
      expect(imVorgegebenen.zuNeu, isTrue);
    });

    test('eine Datenbank aus einer älteren Version wird als umzustellen erkannt', () async {
      await legeDatenbankAn(standard, '2026');
      setzeStand(standard, AppDatenbank.schema - 1);
      final ort = await dienst().aktuell();
      expect(ort.stand, AppDatenbank.schema - 1);
      expect(ort.wirdUmgestellt, isTrue);
      expect(ort.zuNeu, isFalse);
    });

    test('ohne Datei, bei leerer und bei fremder Datei ist kein Stand bekannt', () async {
      Future<Speicherort> ort() => dienst().aktuell();
      expect((await ort()).stand, isNull);
      expect((await ort()).zuNeu, isFalse);
      expect((await ort()).wirdUmgestellt, isFalse);

      final datei = File(pfad(standard, datenbankdatei))..writeAsBytesSync(const []);
      expect((await ort()).stand, isNull);
      datei.writeAsStringSync('Das ist keine Datenbank. ' * 8);
      expect((await ort()).stand, isNull);
      datei.writeAsStringSync('kurz');
      expect((await ort()).stand, isNull);
      expect((await ort()).zuNeu, isFalse);

      // Auch der gewählte Ordner, in dem die Datenbank fehlt, hat keinen.
      await dienst().merke(ziel);
      expect((await ort()).fehlt, isTrue);
      expect((await ort()).stand, isNull);
    });
  });

  group('keine leere Datenbank, solange Sicherungen da sind', () {
    const gesichert = 'finanzplanung-sicherung-2026-12-02-081200.sqlite';
    const beiseite = 'finanzplanung-vor-wiederherstellung-2026-12-02-190000.sqlite';
    const vorUpdate = 'finanzplanung-vor-update-schema14-2026-12-01.sqlite';

    void lege(String ordner, String name) {
      Directory(ordner).createSync(recursive: true);
      File(pfad(ordner, name)).writeAsStringSync(name);
    }

    test('im leeren Standardordner entsteht die Datenbank wie bisher', () async {
      final ort = await dienst().aktuell();
      expect((ort.fehlt, ort.sicherungen), (false, false));
    });

    test('liegt im Standardordner nur eine Sicherung, fehlt die Datenbank', () async {
      lege(standard, gesichert);
      final ort = await dienst().aktuell();
      expect(ort.quelle, Speicherortquelle.standard);
      expect((ort.fehlt, ort.sicherungen), (true, true));
    });

    for (final name in [beiseite, vorUpdate]) {
      test('auch $name zählt als Stand zum Zurückholen', () async {
        lege(standard, name);
        final ort = await dienst().aktuell();
        expect((ort.fehlt, ort.sicherungen), (true, true));
      });
    }

    test('Jahresarchive, ersetzte Datenbanken und Angefangenes zählen nicht', () async {
      lege(standard, 'finanzplanung-archiv-2025.sqlite');
      lege(standard, 'finanzplanung-ersetzt-2026-11-30.sqlite');
      lege(standard, '$gesichert.4711.teil');
      lege(standard, 'notizen.txt');
      final ort = await dienst().aktuell();
      expect((ort.fehlt, ort.sicherungen), (false, false));
    });

    test('liegt die Datenbank da, gelten die Sicherungen daneben nicht', () async {
      lege(standard, gesichert);
      await legeDatenbankAn(standard, '2026');
      final ort = await dienst().aktuell();
      expect((ort.fehlt, ort.sicherungen), (false, false));
    });

    test('im gewählten Ordner fehlt die Datenbank mit und ohne Sicherungen', () async {
      Directory(ziel).createSync();
      await dienst().merke(ziel);
      var ort = await dienst().aktuell();
      expect((ort.quelle, ort.fehlt, ort.sicherungen), (Speicherortquelle.gewaehlt, true, false));

      lege(ziel, gesichert);
      ort = await dienst().aktuell();
      expect((ort.fehlt, ort.sicherungen), (true, true));
    });

    test('auch im vorgegebenen Ordner', () async {
      final fest = pfad(wurzel.path, 'probe');
      Future<Speicherort> ort() => dienst(umgebung: {datenordnerVariable: fest}).aktuell();
      expect(((await ort()).fehlt, (await ort()).sicherungen), (false, false));

      lege(fest, gesichert);
      final mit = await ort();
      expect((mit.quelle, mit.fehlt, mit.sicherungen), (Speicherortquelle.umgebung, true, true));
    });

    test('„Leere Datenbank anlegen“ legt eine leere Datei an, die die App öffnet', () async {
      lege(standard, gesichert);
      await dienst().leereDatenbankAnlegen();

      final datei = File(pfad(standard, datenbankdatei));
      expect(datei.lengthSync(), 0);
      final ort = await dienst().aktuell();
      expect((ort.fehlt, ort.sicherungen), (false, false));
      final db = AppDatenbank(NativeDatabase(datei));
      await db.setzeEinstellung(Einstellung.planjahr, '2027');
      await db.close();
      expect(await planjahrIn(datei.path), '2027');

      // Eine vorhandene Datenbank bleibt, wie sie ist.
      await dienst().leereDatenbankAnlegen();
      expect(await planjahrIn(datei.path), '2027');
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

    test('kopiert Datenbank, Jahresarchive, Stände zum Jahresende, Sicherungen und Kopien vor '
        'Updates und lässt die alten Dateien liegen', () async {
      const kopie = 'finanzplanung-vor-update-schema14-2026-12-01.sqlite';
      const zweite = 'finanzplanung-vor-update-schema14-2026-12-02.sqlite';
      const gesichert = 'finanzplanung-sicherung-2026-12-02-081200.sqlite';
      const beiseite = 'finanzplanung-vor-wiederherstellung-2026-12-02-190000.sqlite';
      File(pfad(standard, gesichert)).writeAsStringSync('Sicherung');
      File(pfad(standard, beiseite)).writeAsStringSync('Stand von eben');
      File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).writeAsStringSync('Archiv 2025');
      File(pfad(standard, 'finanzplanung-archiv-2026.sqlite')).writeAsStringSync('Archiv 2026');
      File(pfad(standard, Datendateien.jahresendname(2026))).writeAsStringSync('Jahresende');
      File(pfad(standard, kopie)).writeAsStringSync('Stand 14');
      File(pfad(standard, zweite)).writeAsStringSync('Stand 14, zweiter Tag');
      File(pfad(standard, '$kopie.4711.teil')).writeAsStringSync('angefangen');
      File(pfad(standard, 'finanzplanung-ersetzt-2026-11-30.sqlite')).writeAsStringSync('ersetzt');
      File(pfad(standard, 'notizen.txt')).writeAsStringSync('gehört nicht dazu');
      Directory(ziel).createSync();
      File(pfad(ziel, 'finanzplanung-archiv-2026.sqlite')).writeAsStringSync('schon da');
      File(pfad(ziel, zweite)).writeAsStringSync('auch schon da');
      expect(await dienst().archivanzahl(), 2);
      expect(await dienst().kopienanzahl(), 2);
      expect(await dienst().anzahl(Dateiart.sicherung), 1);
      expect(await dienst().anzahl(Dateiart.vorWiederherstellung), 1);
      expect(await dienst().anzahl(Dateiart.ersetzt), 1);
      expect(await dienst().anzahl(Dateiart.jahresende), 1);

      await dienst().umziehen(db, ziel, Umzugsart.kopieren);

      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2031');
      expect(File(pfad(ziel, 'finanzplanung-archiv-2025.sqlite')).readAsStringSync(),
          'Archiv 2025');
      expect(File(pfad(ziel, kopie)).readAsStringSync(), 'Stand 14');
      expect(File(pfad(ziel, gesichert)).readAsStringSync(), 'Sicherung');
      expect(File(pfad(ziel, beiseite)).readAsStringSync(), 'Stand von eben');
      expect(
        File(pfad(ziel, Datendateien.jahresendname(2026))).readAsStringSync(),
        'Jahresende',
      );
      // Was im Ziel schon so heißt, wird nicht überschrieben.
      expect(File(pfad(ziel, 'finanzplanung-archiv-2026.sqlite')).readAsStringSync(), 'schon da');
      expect(File(pfad(ziel, zweite)).readAsStringSync(), 'auch schon da');
      // Angefangene Kopien, ersetzte Datenbanken und Fremdes ziehen nicht mit.
      expect(
        [for (final eintrag in Directory(ziel).listSync()) eintrag.uri.pathSegments.last]..sort(),
        [
          'finanzplanung-archiv-2025.sqlite',
          'finanzplanung-archiv-2026.sqlite',
          Datendateien.jahresendname(2026),
          gesichert,
          kopie,
          zweite,
          beiseite,
          datenbankdatei,
        ],
      );
      expect(File(pfad(standard, datenbankdatei)).existsSync(), isTrue);
      expect(File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).existsSync(), isTrue);
      expect(File(pfad(standard, kopie)).readAsStringSync(), 'Stand 14');
      expect(File(pfad(standard, '$kopie.4711.teil')).existsSync(), isTrue);
      expect(File(pfad(standard, gesichert)).existsSync(), isTrue);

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

    test('eine leere Datei im Ziel macht der Kopie Platz, und nichts Vorläufiges bleibt liegen',
        () async {
      Directory(ziel).createSync();
      File(pfad(ziel, datenbankdatei)).writeAsBytesSync(const []);
      expect((await dienst().pruefe(ziel)).zustand, Zielzustand.leer);

      await dienst().umziehen(db, ziel, Umzugsart.kopieren);

      expect(
        [for (final eintrag in Directory(ziel).listSync()) eintrag.uri.pathSegments.last],
        [datenbankdatei],
      );
      expect(AppDatenbank.standImKopf(pfad(ziel, datenbankdatei)), AppDatenbank.schema);
      expect(await planjahrIn(pfad(ziel, datenbankdatei)), '2031');
      expect((await dienst().aktuell()).ordner, ziel);
    });

    test('scheitert das Kopieren, bleibt der bisherige Ordner der Datenordner', () async {
      Directory(ziel).createSync();
      // Die Kopie entsteht unter vorläufigem Namen; ein Ordner dort versperrt ihn.
      Directory('${pfad(ziel, datenbankdatei)}.$pid.teil').createSync();

      await expectLater(
        dienst().umziehen(db, ziel, Umzugsart.kopieren),
        throwsA(isA<Exception>()),
      );
      expect(File(pfad(ziel, datenbankdatei)).existsSync(), isFalse);
      expect((await dienst().aktuell()).ordner, standard);
      expect(await db.einstellung(Einstellung.planjahr), '2031');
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

  group('Aufräumen', () {
    // Alle vor der Uhr des Dienstes: Eine Kopie „aus der Zukunft“ bliebe
    // beim Aufräumen liegen.
    String kopie(int tag, [int stand = 14]) =>
        'finanzplanung-vor-update-schema$stand-2026-11-0$tag.sqlite';

    List<String> imStandard() =>
        [for (final eintrag in Directory(standard).listSync()) eintrag.uri.pathSegments.last]
          ..sort();

    test('von den Kopien vor Updates bleiben die letzten drei', () {
      for (final name in [kopie(1), kopie(2), kopie(2, 13), kopie(3), kopie(3, 15)]) {
        File(pfad(standard, name)).writeAsStringSync(name);
      }
      File(pfad(standard, 'finanzplanung-archiv-2025.sqlite')).writeAsStringSync('Archiv');

      dienst().raeumeAuf(standard);
      expect(imStandard(), ['finanzplanung-archiv-2025.sqlite', kopie(2), kopie(3), kopie(3, 15)]);
    });

    test('die Kopie aus dem Bericht bleibt in jedem Fall', () {
      for (var tag = 1; tag <= 5; tag++) {
        File(pfad(standard, kopie(tag))).writeAsStringSync('Kopie $tag');
      }

      dienst().raeumeAuf(standard, behalte: {kopie(1)});
      expect(imStandard(), [kopie(1), kopie(3), kopie(4), kopie(5)]);
    });

    test('liegen gebliebene Teil-Dateien verschwinden, frische bleiben', () {
      // Die Uhr des Dienstes steht auf dem 03.12.2026, 09:30 Uhr.
      final jetzt = DateTime(2026, 12, 3, 9, 30);
      File teil(String name, Duration alter) => File(pfad(standard, name))
        ..writeAsStringSync('angefangen')
        ..setLastModifiedSync(jetzt.subtract(alter));
      teil('${kopie(1)}.4711.teil', const Duration(days: 2));
      teil('${kopie(1)}.4711.teil-journal', const Duration(days: 2));
      teil('${kopie(2)}.4712.teil', const Duration(minutes: 10));
      teil('${kopie(2)}.4712.teil-journal', const Duration(minutes: 10));

      dienst().raeumeAuf(standard);
      expect(imStandard(), ['${kopie(2)}.4712.teil', '${kopie(2)}.4712.teil-journal']);
    });

    test('ein Ordner, den es nicht gibt, stört nicht', () {
      dienst().raeumeAuf(ziel, behalte: {kopie(1)});
      expect(Directory(ziel).existsSync(), isFalse);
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

    test('öffnet eine Datenbank aus einer neueren Version nicht', () async {
      await legeDatenbankAn(standard, '2026');
      setzeStand(standard, AppDatenbank.schema + 1);
      final c = container();
      expect((await c.read(speicherortProvider.future)).zuNeu, isTrue);

      final fehler = <Object>[];
      await runZonedGuarded(() async {
        final db = c.read(datenbankProvider);
        await expectLater(db.einstellung(Einstellung.planjahr), throwsStateError);
        // Auch das Schließen vor dem Beenden der App scheitert daran – mit
        // einem Fehler, der keine Exception ist.
        await expectLater(db.close(), throwsStateError);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }, (e, _) => fehler.add(e));
      expect(fehler, everyElement(isStateError));

      // Die Datei ist unberührt: derselbe Stand, und keine Kopie daneben.
      expect(AppDatenbank.standImKopf(pfad(standard, datenbankdatei)), AppDatenbank.schema + 1);
      expect(
        [for (final eintrag in Directory(standard).listSync()) eintrag.uri.pathSegments.last],
        [datenbankdatei],
      );
    });

    test('der Dienst der App geht nach der Uhr der App', () {
      var jetzt = DateTime(2026, 12, 31, 23, 59);
      final c = ProviderContainer(overrides: [uhrProvider.overrideWithValue(() => jetzt)]);
      addTearDown(c.dispose);
      final dienst = c.read(speicherortdienstProvider);
      expect(dienst.ersetztName(ziel), 'finanzplanung-ersetzt-2026-12-31.sqlite');

      // Über Silvester: derselbe Dienst sieht den neuen Tag.
      jetzt = DateTime(2027, 1, 1, 0, 1);
      expect(dienst.ersetztName(ziel), 'finanzplanung-ersetzt-2027-01-01.sqlite');
    });
  });
}
