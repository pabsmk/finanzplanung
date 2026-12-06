import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// Rückrufe für das Öffnen: Eine Tabelle „preisstaende“ in fremder Form lässt
/// die Umstellung vom Stand 14 scheitern, nachdem sie schon begonnen hat.
void _fremdeTabelleAnlegen(dynamic roh) =>
    roh.execute('CREATE TABLE preisstaende (id INTEGER NOT NULL PRIMARY KEY)');

void _fremdeTabelleEntfernen(dynamic roh) => roh.execute('DROP TABLE preisstaende');

/// Zählt, wie oft die App nach dem Datenordner fragt.
class _ZaehlenderDienst extends Speicherortdienst {
  _ZaehlenderDienst({super.standardordner, super.umgebung});

  int abfragen = 0;

  @override
  Future<Speicherort> aktuell() {
    abfragen++;
    return super.aktuell();
  }
}

/// Ein Dienst, dem das Aufräumen misslingt.
class _RaeumtNicht extends Speicherortdienst {
  _RaeumtNicht({super.standardordner, super.umgebung});

  int versuche = 0;

  @override
  void raeumeAuf(String ordner, {Set<String> behalte = const {}}) {
    versuche++;
    throw const FileSystemException('Zugriff verweigert');
  }
}

/// Eine Datenbank, die sich öffnen und umstellen lässt – danach scheitert das
/// Lesen des Berichts.
class _NachUmstellungGestoert extends AppDatenbank {
  _NachUmstellungGestoert(super.e);

  @override
  Future<Umstellungsbericht?> umstellungsbericht() =>
      Future.error(const FormatException('gestört'));
}

/// Eine Datenbank, deren Datei ein anderes Programm hält, solange SQLite sie
/// prüft – davor und danach lässt sie sich lesen und schreiben.
class _GesperrtBeimPruefen extends AppDatenbank {
  _GesperrtBeimPruefen(this.datei) : super(NativeDatabase(datei));

  final File datei;

  @override
  Future<List<String>> dateifehler({bool gruendlich = true, String datenbank = 'main'}) async {
    final sperre = AppDatenbank(NativeDatabase(datei));
    try {
      await sperre.customStatement('PRAGMA locking_mode = EXCLUSIVE');
      await sperre.customStatement('BEGIN EXCLUSIVE');
      return await super.dateifehler(gruendlich: gruendlich, datenbank: datenbank);
    } finally {
      await sperre.close();
    }
  }
}

void main() {
  // Die Tests öffnen dieselbe Datei nacheinander mit mehreren Datenbanken.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory wurzel;
  late String standard;
  late String ziel;

  /// Die Uhr des Dienstes – nach ihr richtet sich, was als liegen geblieben gilt.
  /// Die Kopie vor einer Umstellung trägt den Tag der echten Uhr; damit sie
  /// beim Aufräumen nicht als Kopie „aus der Zukunft“ gilt, geht diese Uhr
  /// einen Tag vor.
  final jetzt = DateTime.now().add(const Duration(days: 1));

  String pfad(String ordner, String name) => '$ordner${Platform.pathSeparator}$name';

  Speicherortdienst dienst() => Speicherortdienst(
        standardordner: () async => standard,
        umgebung: const {},
        uhr: () => jetzt,
      );

  File hauptdatei() => File(pfad(standard, datenbankdatei));

  /// Legt die Datenbank der App im Stand [stand] in den Standardordner – mit
  /// den Beispieldaten, die es zu jedem Stand gibt.
  File lege(int stand) =>
      File('test/fixtures/schema/finanzplanung-v$stand.sqlite').copySync(hauptdatei().path);

  /// Schreibt [stand] als Stand des Schemas in den Kopf der Datenbank.
  void setzeStand(int stand) {
    final bytes = hauptdatei().readAsBytesSync();
    bytes.setRange(60, 64, [0, 0, 0, stand]);
    hauptdatei().writeAsBytesSync(bytes);
  }

  String kopie(int stand, String tag, [int? nr]) =>
      'finanzplanung-vor-update-schema$stand-$tag${nr == null ? '' : '-$nr'}.sqlite';

  List<String> imStandard() =>
      [for (final eintrag in Directory(standard).listSync()) eintrag.uri.pathSegments.last]
        ..sort();

  /// Was die Umstellung von heute im Standardordner hinterlassen hat.
  List<String> kopienVonHeute() {
    final heute = DateTime.now();
    String zwei(int n) => n.toString().padLeft(2, '0');
    final tag = '${heute.year}-${zwei(heute.month)}-${zwei(heute.day)}';
    return [
      for (final name in imStandard())
        if (name.startsWith('finanzplanung-vor-update-') && name.contains('-$tag')) name,
    ];
  }

  ProviderContainer container({List<Override> weitere = const []}) {
    final c = ProviderContainer(
      overrides: [speicherortdienstProvider.overrideWithValue(dienst()), ...weitere],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Ersetzt die Datenbank der App durch die, die [oeffne] liefert – bei jedem
  /// Anlauf eine neue.
  Override datenbank(AppDatenbank Function() oeffne) => datenbankProvider.overrideWith((ref) {
        final db = oeffne();
        ref.onDispose(db.close);
        return db;
      });

  /// Wartet den Start ab und gibt zurück, was er ergeben hat.
  Future<AsyncValue<Startergebnis>> starte(ProviderContainer c) async {
    final abo = c.listen(datenbankstartProvider, (_, _) {});
    addTearDown(abo.close);
    while (abo.read().isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return abo.read();
  }

  Future<Startfehler> scheitere(ProviderContainer c) async {
    final start = await starte(c);
    expect(start.hasError, isTrue);
    expect(start.error, isA<Startfehler>());
    return start.error! as Startfehler;
  }

  // Die Datenbank fragt beim Öffnen nach dem Ordner für temporäre Dateien.
  const kanal = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, (_) async => Directory.systemTemp.path);
    wurzel = Directory.systemTemp.createTempSync('finanzplanung_start');
    standard = pfad(wurzel.path, 'standard');
    ziel = pfad(wurzel.path, 'ziel');
    Directory(standard).createSync();
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, null);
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

  group('Start ohne Umstellung', () {
    test('eine Datenbank im heutigen Stand startet ohne Bericht', () async {
      lege(AppDatenbank.schema);
      final c = container();
      final start = await starte(c);

      expect(start.hasError, isFalse);
      final ergebnis = start.requireValue;
      expect(FileSystemEntity.identicalSync(ergebnis.ordner!, standard), isTrue);
      expect(ergebnis.bericht, isNull);
      expect(ergebnis.kopie, isNull);
      expect(ergebnis.befund, isFalse);
      expect(imStandard(), [datenbankdatei]);
      // Die Datenbank ist offen und gehört der App.
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), isNotEmpty);
    });

    test('ohne Datei entsteht im Standardordner eine neue Datenbank', () async {
      final start = await starte(container());
      expect(start.requireValue.bericht, isNull);
      expect(AppDatenbank.standImKopf(hauptdatei().path), AppDatenbank.schema);
    });

    test('eine Datenbank im Arbeitsspeicher hat keinen Ordner', () async {
      // Die leere Datei hält den Ordner für den Start offen: Ohne sie und mit
      // einer Kopie vor einem Update gälte die Datenbank als verschwunden.
      hauptdatei().createSync();
      File(pfad(standard, kopie(12, '2025-01-01'))).writeAsStringSync('alt');
      final c = container(weitere: [datenbank(() => AppDatenbank(NativeDatabase.memory()))]);
      final ergebnis = (await starte(c)).requireValue;
      expect(ergebnis.ordner, isNull);
      expect(ergebnis.bericht, isNull);
      // Im Datenordner, den sie nicht benutzt, fasst der Start nichts an.
      expect(imStandard(), unorderedEquals([datenbankdatei, kopie(12, '2025-01-01')]));
      expect(hauptdatei().lengthSync(), 0);
    });
  });

  group('Start mit Umstellung', () {
    test('der Start nennt die Kopie und das Ergebnis der Prüfung', () async {
      lege(14);
      final c = container();
      final ergebnis = (await starte(c)).requireValue;

      final bericht = ergebnis.bericht!;
      expect(bericht.von, 14);
      expect(bericht.nach, AppDatenbank.schema);
      expect(bericht.ohneKopie, isNull);
      expect(kopienVonHeute(), [bericht.kopie]);
      expect(ergebnis.kopie, pfad(ergebnis.ordner!, bericht.kopie!));
      expect(AppDatenbank.standImKopf(ergebnis.kopie!), 14);
      expect(AppDatenbank.standImKopf(hauptdatei().path), AppDatenbank.schema);

      final pruefung = bericht.pruefung!;
      expect(pruefung.dateiInOrdnung, isTrue);
      expect(pruefung.verglichen, isTrue);
      expect(pruefung.abweichungen, isEmpty);
      expect(ergebnis.befund, isFalse);

      // Der Bericht in der Datei trägt die Prüfung – bis die App ihn gemeldet hat.
      final db = c.read(datenbankProvider);
      final gemerkt = (await db.umstellungsbericht())!;
      expect(gemerkt.kopie, bericht.kopie);
      expect(gemerkt.pruefung!.inOrdnung, isTrue);
      expect(gemerkt.pruefung!.verglichen, isTrue);
      // Die Kopie hängt nach dem Vergleich nicht mehr an der Verbindung.
      expect(
        [for (final z in await db.customSelect('PRAGMA database_list').get()) z.data['name']],
        isNot(contains('angehaengt')),
      );
    });

    test('eine ausstehende Prüfung holt der nächste Start nach', () async {
      // Die App endet nach der Umstellung, bevor sie geprüft hat.
      final erste = AppDatenbank(NativeDatabase(lege(14)));
      expect((await erste.umstellungsbericht())!.pruefung, isNull);
      await erste.close();

      final c = container();
      final ergebnis = (await starte(c)).requireValue;
      expect(ergebnis.bericht!.von, 14);
      expect(ergebnis.bericht!.kopie, kopienVonHeute().single);
      expect(ergebnis.bericht!.pruefung!.verglichen, isTrue);
      expect(ergebnis.befund, isFalse);
      final db = c.read(datenbankProvider);
      // Diesmal war nichts umzustellen – der Bericht stammt aus der Datei.
      expect(db.umstellung, isNull);
      expect((await db.umstellungsbericht())!.pruefung!.inOrdnung, isTrue);
    });

    test('ein geprüfter Bericht bleibt, wie er ist, bis die App ihn gemeldet hat', () async {
      const bericht = Umstellungsbericht(
        von: 14,
        nach: AppDatenbank.schema,
        kopie: 'finanzplanung-vor-update-schema14-2026-11-30.sqlite',
        pruefung: Pruefergebnis(
          dateiInOrdnung: true,
          verglichen: true,
          abweichungen: ['Zahlungen: 212 Einträge statt 214'],
        ),
      );
      final erste = AppDatenbank(NativeDatabase(lege(AppDatenbank.schema)));
      await erste.merkeUmstellungsbericht(bericht);
      await erste.close();

      for (var anlauf = 0; anlauf < 2; anlauf++) {
        final c = container();
        final ergebnis = (await starte(c)).requireValue;
        expect(ergebnis.bericht!.pruefung!.abweichungen, bericht.pruefung!.abweichungen);
        expect(ergebnis.befund, isTrue);
        c.dispose();
      }

      // Zurückgenommen, kommt er nicht wieder.
      final c = container();
      await c.read(datenbankProvider).merkeUmstellungsbericht(null);
      c.invalidate(datenbankstartProvider);
      expect((await starte(c)).requireValue.bericht, isNull);
    });

    test('ohne lesbare Kopie prüft der Start nur die Datei', () async {
      final erste = AppDatenbank(NativeDatabase(lege(14)));
      await erste.customSelect('SELECT 1').get();
      await erste.close();
      File(pfad(standard, kopienVonHeute().single)).deleteSync();

      final ergebnis = (await starte(container())).requireValue;
      expect(ergebnis.bericht!.kopie, isNotNull);
      expect(ergebnis.bericht!.pruefung!.dateiInOrdnung, isTrue);
      expect(ergebnis.bericht!.pruefung!.verglichen, isFalse);
      expect(ergebnis.befund, isFalse);
      // Die fehlende Kopie ist beim Vergleich nicht leer neu entstanden.
      expect(kopienVonHeute(), isEmpty);
    });

    test('lässt sich die Datei beim Prüfen nicht lesen, startet die App trotzdem – und nennt '
        'sie nicht beschädigt', () async {
      lege(14);
      final c = container(weitere: [datenbank(() => _GesperrtBeimPruefen(hauptdatei()))]);

      final start = await starte(c);
      expect(start.hasError, isFalse);
      final ergebnis = start.requireValue;
      final pruefung = ergebnis.bericht!.pruefung!;
      expect(pruefung.dateiInOrdnung, isFalse);
      expect(pruefung.abweichungen, [Umstellungspruefung.dateiNichtPruefbar]);
      // Verglichen wurde trotzdem: Die Sperre galt nur der Prüfung der Datei.
      expect(pruefung.verglichen, isTrue);
      // Ungeprüft ist sie nicht als in Ordnung erwiesen – die App warnt.
      expect(ergebnis.befund, isTrue);
      final gemerkt = (await c.read(datenbankProvider).umstellungsbericht())!;
      expect(gemerkt.pruefung!.abweichungen, [Umstellungspruefung.dateiNichtPruefbar]);
    });
  });

  group('Aufräumen beim Start', () {
    final alte = [
      kopie(12, '2025-03-01'),
      kopie(13, '2025-06-01'),
      kopie(13, '2025-06-01', 2),
      kopie(14, '2025-09-01'),
    ];

    /// Legt in den Standardordner, was sich über die Zeit ansammelt.
    void fuelle() {
      for (final name in alte) {
        File(pfad(standard, name)).writeAsStringSync(name);
      }
      File rest(String name, Duration alter) => File(pfad(standard, name))
        ..writeAsStringSync('angefangen')
        ..setLastModifiedSync(jetzt.subtract(alter));
      rest('${alte[0]}.4711.teil', const Duration(days: 2));
      rest('${alte[0]}.4711.teil-journal', const Duration(days: 2));
      rest('${alte[1]}.4712.teil', const Duration(hours: 1));
      File(pfad(standard, 'finanzplanung-archiv-2024.sqlite')).writeAsStringSync('Archiv');
      File(pfad(standard, 'notizen.txt')).writeAsStringSync('gehört nicht dazu');
    }

    const bleibtImmer = ['finanzplanung-archiv-2024.sqlite', 'notizen.txt'];

    test('von den Kopien vor Updates bleiben drei, alte Reste verschwinden', () async {
      lege(AppDatenbank.schema);
      fuelle();
      await starte(container());

      expect(
        imStandard(),
        [...alte.skip(1), '${alte[1]}.4712.teil', ...bleibtImmer, datenbankdatei]..sort(),
      );
    });

    test('die Kopie der Umstellung von eben zählt mit und bleibt', () async {
      lege(14);
      fuelle();
      final ergebnis = (await starte(container())).requireValue;

      final neu = ergebnis.bericht!.kopie!;
      expect(
        imStandard(),
        [neu, ...alte.skip(2), '${alte[1]}.4712.teil', ...bleibtImmer, datenbankdatei]..sort(),
      );
    });

    test('die Kopie aus einem noch nicht gemeldeten Bericht bleibt in jedem Fall', () async {
      final erste = AppDatenbank(NativeDatabase(lege(AppDatenbank.schema)));
      await erste.merkeUmstellungsbericht(Umstellungsbericht(
        von: 12,
        nach: AppDatenbank.schema,
        kopie: alte[0],
        pruefung: const Pruefergebnis(dateiInOrdnung: true, verglichen: true),
      ));
      await erste.close();
      fuelle();
      await starte(container());

      expect(
        imStandard(),
        [...alte, '${alte[1]}.4712.teil', ...bleibtImmer, datenbankdatei]..sort(),
      );
    });

    test('hat die Prüfung etwas gefunden, räumt der Start nichts weg', () async {
      final erste = AppDatenbank(NativeDatabase(lege(AppDatenbank.schema)));
      await erste.merkeUmstellungsbericht(const Umstellungsbericht(
        von: 14,
        nach: AppDatenbank.schema,
        pruefung: Pruefergebnis(
          dateiInOrdnung: true,
          verglichen: true,
          abweichungen: ['Zahlungen: 212 Einträge statt 214'],
        ),
      ));
      await erste.close();
      fuelle();
      final vorher = imStandard();

      final c = container();
      expect((await starte(c)).requireValue.befund, isTrue);
      expect(imStandard(), vorher);

      // Hat der Nutzer den Bericht bestätigt, ist noch nichts geklärt: Öffnet
      // die App die Datenbank in dieser Sitzung noch einmal, bleibt alles da.
      await c.read(datenbankProvider).merkeUmstellungsbericht(null);
      c.invalidate(datenbankProvider);
      final zweiter = (await starte(c)).requireValue;
      expect(zweiter.bericht, isNull);
      expect(zweiter.befund, isFalse);
      expect(imStandard(), vorher);

      // Erst die nächste Sitzung räumt wieder auf.
      c.dispose();
      await starte(container());
      expect(
        imStandard(),
        [...alte.skip(1), '${alte[1]}.4712.teil', ...bleibtImmer, datenbankdatei]..sort(),
      );
    });

    test('misslingt das Aufräumen, startet die App trotzdem', () async {
      lege(AppDatenbank.schema);
      fuelle();
      final vorher = imStandard();
      final dienst = _RaeumtNicht(standardordner: () async => standard, umgebung: const {});
      final c = ProviderContainer(
        overrides: [speicherortdienstProvider.overrideWithValue(dienst)],
      );
      addTearDown(c.dispose);

      final start = await starte(c);
      expect(start.hasError, isFalse);
      expect(dienst.versuche, 1);
      expect(imStandard(), vorher);
      // Die Datenbank ist offen geblieben.
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), isNotEmpty);
    });

    test('scheitert der Start, räumt er nichts weg', () async {
      lege(14);
      fuelle();
      final vorher = imStandard();
      final c = container(weitere: [
        datenbank(() => AppDatenbank(NativeDatabase(hauptdatei(), setup: _fremdeTabelleAnlegen))),
      ]);
      await scheitere(c);
      expect(imStandard(), [...vorher, ...kopienVonHeute()]..sort());
    });
  });

  group('Start scheitert', () {
    test('an der Umstellung: Der Fehler nennt die Kopie, und die Datei ist wieder frei',
        () async {
      final datei = lege(14);
      final c = container(weitere: [
        datenbank(() => AppDatenbank(NativeDatabase(datei, setup: _fremdeTabelleAnlegen))),
      ]);
      final fehler = await scheitere(c);

      expect(fehler.umstellung!.von, 14);
      expect(fehler.umstellung!.nach, AppDatenbank.schema);
      expect(fehler.umstellung!.kopie, kopienVonHeute().single);
      expect(fehler.kopie, pfad(standard, kopienVonHeute().single));
      expect(AppDatenbank.standImKopf(fehler.kopie!), 14);
      // Die Datei steht wieder im Stand von vorher.
      expect(fehler.ort.stand, 14);
      expect(fehler.unveraendert, isTrue);
      expect(fehler.zuNeu, isFalse);
      expect(fehler.datei, datei.path);
      expect(fehler.meldung, contains('preisstaende'));
      expect('$fehler', fehler.meldung);

      // Geschlossen hält die App sie nicht mehr fest.
      final beiseite = datei.renameSync(pfad(standard, 'beiseite.sqlite'));
      beiseite.renameSync(datei.path);
    });

    test('ein neuer Anlauf gelingt, sobald die Ursache behoben ist', () async {
      final datei = lege(14);
      var anlaeufe = 0;
      final c = container(weitere: [
        datenbank(() => AppDatenbank(NativeDatabase(
              datei,
              setup: anlaeufe++ == 0 ? _fremdeTabelleAnlegen : _fremdeTabelleEntfernen,
            ))),
      ]);
      final fehler = await scheitere(c);
      final erste = fehler.umstellung!.kopie!;

      // So versucht es die App auf Knopfdruck noch einmal.
      c.invalidate(datenbankProvider);
      c.invalidate(datenbankstartProvider);
      final ergebnis = (await starte(c)).requireValue;
      expect(anlaeufe, 2);
      // Jeder Anlauf hat seine Kopie hinterlassen; der Bericht nennt die zweite.
      expect(kopienVonHeute(), hasLength(2));
      expect(ergebnis.bericht!.kopie, isNot(erste));
      expect(kopienVonHeute(), contains(ergebnis.bericht!.kopie));
      expect(ergebnis.bericht!.pruefung!.inOrdnung, isTrue);
      expect(AppDatenbank.standImKopf(datei.path), AppDatenbank.schema);
    });

    test('nach der Umstellung: Der Fehler sagt, dass die Datei schon umgestellt ist', () async {
      final datei = lege(14);
      final c = container(weitere: [
        datenbank(() => _NachUmstellungGestoert(NativeDatabase(datei))),
      ]);
      final fehler = await scheitere(c);

      expect(fehler.umstellung!.von, 14);
      expect(fehler.ort.stand, AppDatenbank.schema);
      expect(fehler.unveraendert, isFalse);
      expect(File(fehler.kopie!).existsSync(), isTrue);
      expect(fehler.meldung, contains('gestört'));
    });

    test('an einer Datei, die keine Datenbank ist: Startfehler ohne Umstellung', () async {
      final inhalt = 'Das ist keine Datenbank. ' * 8;
      hauptdatei().writeAsStringSync(inhalt);
      final fehler = await scheitere(container());

      expect(fehler.umstellung, isNull);
      expect(fehler.kopie, isNull);
      expect(fehler.unveraendert, isFalse);
      expect(fehler.zuNeu, isFalse);
      expect(fehler.ort.stand, isNull);
      expect(fehler.ort.fehlt, isFalse);
      expect(fehler.datei, hauptdatei().path);
      expect(fehler.meldung, isNotEmpty);
      // An der Datei hat die App nichts verändert.
      expect(hauptdatei().readAsStringSync(), inhalt);
      expect(imStandard(), [datenbankdatei]);
    });

    test('die Datenbank der App öffnet sich nach einem Fehler beim neuen Anlauf', () async {
      // Ohne Ersatz für die Datenbank: so, wie die App sie öffnet – im
      // Hintergrund und über den Datenordner.
      hauptdatei().writeAsStringSync('Das ist keine Datenbank. ' * 8);
      final streunend = <Object>[];
      await runZonedGuarded(() async {
        final c = container();
        await scheitere(c);

        // Die Datei ist frei und lässt sich ersetzen – etwa durch eine
        // Sicherung. Danach gelingt der Anlauf auf Knopfdruck.
        lege(AppDatenbank.schema);
        c.invalidate(datenbankProvider);
        c.invalidate(datenbankstartProvider);
        final start = await starte(c);
        expect(start.hasError, isFalse);
        expect(start.requireValue.bericht, isNull);
        expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }, (fehler, _) => streunend.add(fehler));
      // Die gescheiterte Datenbank wurde zweimal geschlossen – ohne Folgen.
      expect(streunend, isEmpty);
    });

    test('an einer Datenbank aus einer neueren Version: Der Fehler erkennt sie', () async {
      lege(AppDatenbank.schema);
      setzeStand(AppDatenbank.schema + 1);
      final streunend = <Object>[];
      await runZonedGuarded(() async {
        final fehler = await scheitere(container());
        expect(fehler.zuNeu, isTrue);
        expect(fehler.umstellung, isNull);
        expect(fehler.ort.stand, AppDatenbank.schema + 1);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }, (fehler, _) => streunend.add(fehler));
      // Die Absage kommt nur dort an, wo jemand auf sie wartet.
      expect(streunend, isEmpty);
      expect(AppDatenbank.standImKopf(hauptdatei().path), AppDatenbank.schema + 1);
      expect(imStandard(), [datenbankdatei]);
    });

    test('an einem gewählten Ordner ohne Datenbank: Der Fehler sagt, dass sie fehlt', () async {
      await dienst().merke(ziel);
      final streunend = <Object>[];
      await runZonedGuarded(() async {
        final fehler = await scheitere(container());
        expect(fehler.ort.fehlt, isTrue);
        expect(fehler.ort.ordner, ziel);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }, (fehler, _) => streunend.add(fehler));
      // Die Absage kommt nur dort an, wo jemand auf sie wartet.
      expect(streunend, isEmpty);
      // Dort ist keine leere Datenbank entstanden.
      expect(Directory(ziel).existsSync(), isFalse);
    });

    test('der Start wird nicht von selbst wiederholt', () async {
      hauptdatei().writeAsStringSync('Das ist keine Datenbank. ' * 8);
      final zaehler = _ZaehlenderDienst(standardordner: () async => standard, umgebung: const {});
      final c = ProviderContainer(overrides: [
        speicherortdienstProvider.overrideWithValue(zaehler),
        datenbank(() => AppDatenbank(NativeDatabase(hauptdatei()))),
      ]);
      addTearDown(c.dispose);
      await scheitere(c);
      // Ein Anlauf fragt zweimal: vor dem Öffnen und nach dem Fehler.
      expect(zaehler.abfragen, 2);

      // Von selbst wiederholte ein Anbieter nach Sekundenbruchteilen.
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(zaehler.abfragen, 2);
      expect(c.read(datenbankstartProvider).hasError, isTrue);
    });
  });
}
