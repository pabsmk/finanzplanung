import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/datenbankstart.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/sicherungslauf.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../data/erste_wohnung.dart';
import '../data/rueckweg_stand.dart' show pruefeGefuellt, spaltenSeitStand22;

/// Ein Dienst, bei dem das Anlegen der Sicherung scheitert, solange [gestoert].
class _SichertNicht extends Sicherungsdienst {
  _SichertNicht({required super.uhr});

  bool gestoert = true;

  @override
  Future<Sicherung?> sichere(AppDatenbank db) => gestoert
      ? Future.error(const Sicherungsfehler('Die Sicherung ließ sich nicht anlegen. (voll)'))
      : super.sichere(db);
}

/// Ein Dienst, bei dem das Umstellen einer Sicherung scheitert, sobald es die
/// Zähler der ersten Wohnung zuordnet.
class _ScheitertBeimZuordnen extends Sicherungsdienst {
  _ScheitertBeimZuordnen({required super.uhr});

  @override
  AppDatenbank oeffne(File datei) => AppDatenbank(NativeDatabase(datei, setup: (roh) {
        roh.execute('CREATE TRIGGER stoerung BEFORE UPDATE ON zaehler '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      }));
}

/// Ein Dienst, dessen Prüfung findet, was der Test vorgibt, und mitschreibt,
/// wie gründlich sie war.
class _FindetSchaeden extends Sicherungsdienst {
  _FindetSchaeden({required super.uhr});

  bool heil = false;
  final gruendlich = <bool>[];

  @override
  Future<bool> unbeschaedigt(AppDatenbank db, {bool gruendlich = false}) async {
    this.gruendlich.add(gruendlich);
    return heil;
  }
}

/// Ein Dienst, bei dem ein anderes Programm die Datenbankdatei hält, solange
/// [gesperrt] – und nur, während sie geprüft wird: Davor und danach liest die
/// App sie wie immer. Ohne Sperre findet die Prüfung mit [schaden] Schäden.
/// Er schreibt mit, wie gründlich sie war.
class _GesperrtBeimPruefen extends Sicherungsdienst {
  _GesperrtBeimPruefen({required super.uhr});

  bool gesperrt = true;
  bool schaden = false;
  final gruendlich = <bool>[];

  @override
  Future<bool> unbeschaedigt(AppDatenbank db, {bool gruendlich = false}) async {
    this.gruendlich.add(gruendlich);
    if (!gesperrt) return !schaden && await super.unbeschaedigt(db, gruendlich: gruendlich);
    final sperre = AppDatenbank(NativeDatabase(File((await db.dateipfad())!)));
    try {
      await sperre.customStatement('PRAGMA locking_mode = EXCLUSIVE');
      await sperre.customStatement('BEGIN EXCLUSIVE');
      return await super.unbeschaedigt(db, gruendlich: gruendlich);
    } finally {
      await sperre.close();
    }
  }
}

/// Ein Tausch, bei dem nichts mehr den Namen der Datenbank bekommt – so, als
/// hielte ein anderes Programm ihn fest: mit [vonAnfangAn] schon die
/// vorbereitete Kopie nicht, sonst erst die bisherige Datei beim Zurücknehmen.
/// Dann lässt sich außerdem nicht öffnen, was nach dem Tausch an der Stelle
/// der Datenbank liegt.
class _GesperrterTausch extends Tausch {
  _GesperrterTausch(Tausch vorbereitet, {required bool vonAnfangAn})
      : _gesperrt = vonAnfangAn,
        super(
          hauptdatei: vorbereitet.hauptdatei,
          teil: vorbereitet.teil,
          uhr: vorbereitet.uhr,
          geduld: Duration.zero,
        );

  bool _gesperrt;

  @override
  void tauschen() {
    super.tauschen();
    File(hauptdatei).writeAsStringSync('Das ist keine Datenbank.');
    _gesperrt = true;
  }

  @override
  void benenneUm(String von, String nach) {
    if (_gesperrt && nach == hauptdatei) throw FileSystemException('Zugriff verweigert', nach);
    super.benenneUm(von, nach);
  }
}

class _SperrtDenNamen extends Sicherungsdienst {
  _SperrtDenNamen({required super.uhr, required this.vonAnfangAn});

  final bool vonAnfangAn;

  @override
  Future<Tausch> bereiteVor(
    Sicherung s, {
    required String hauptdatei,
    Map<Einstellung, String> einstellungen = const {},
  }) async {
    final tausch = await super.bereiteVor(s, hauptdatei: hauptdatei, einstellungen: einstellungen);
    return _GesperrterTausch(tausch, vonAnfangAn: vonAnfangAn);
  }
}

/// Ein Tausch, nach dem an der Stelle der Datenbank etwas liegt, das sich
/// nicht öffnen lässt.
class _VerdorbenerTausch extends Tausch {
  _VerdorbenerTausch({required super.hauptdatei, required super.teil, required super.uhr});

  @override
  void tauschen() {
    super.tauschen();
    File(hauptdatei).writeAsStringSync('Das ist keine Datenbank.');
  }
}

class _VerdirbtBeimTausch extends Sicherungsdienst {
  _VerdirbtBeimTausch({required super.uhr});

  @override
  Future<Tausch> bereiteVor(
    Sicherung s, {
    required String hauptdatei,
    Map<Einstellung, String> einstellungen = const {},
  }) async {
    final tausch = await super.bereiteVor(s, hauptdatei: hauptdatei, einstellungen: einstellungen);
    return _VerdorbenerTausch(hauptdatei: tausch.hauptdatei, teil: tausch.teil, uhr: tausch.uhr);
  }
}

void main() {
  // Die Tests öffnen dieselbe Datei nacheinander mit mehreren Datenbanken.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory wurzel;
  late String standard;
  late String zweit;

  /// Die Uhr der App: Nach ihr heißen die Sicherungen, und nach ihr richtet
  /// sich, ob heute schon gesichert ist.
  var jetzt = DateTime(2026, 12, 5, 9, 30);

  String pfad(String ordner, String name) => '$ordner${Platform.pathSeparator}$name';

  String hauptdatei() => pfad(standard, datenbankdatei);

  String sicherung(String zeit, [int? nr]) =>
      'finanzplanung-sicherung-$zeit${nr == null ? '' : '-$nr'}.sqlite';

  String beiseite(String zeit, [int? nr]) =>
      'finanzplanung-vor-wiederherstellung-$zeit${nr == null ? '' : '-$nr'}.sqlite';

  /// Sicherungen der Tage [von] bis [bis] im November 2026.
  List<String> tage(int von, int bis) =>
      [for (var tag = von; tag <= bis; tag++) sicherung('2026-11-$tag-081200')];

  /// Was in [ordner] liegt, nach Namen geordnet.
  List<String> inhalt(String ordner) =>
      [for (final eintrag in Directory(ordner).listSync()) Datendateien.nameVon(eintrag.path)]
        ..sort();

  /// Was in [ordner] mit [anfang] beginnt.
  List<String> mit(String ordner, String anfang) => [
        for (final name in inhalt(ordner))
          if (name.startsWith(anfang)) name,
      ];

  List<String> sicherungen(String ordner) => mit(ordner, 'finanzplanung-sicherung-');

  File lege(String ordner, String name) => File(pfad(ordner, name))..writeAsStringSync(name);

  /// Legt im Standardordner eine leere Datenbankdatei an – wie eine frühere
  /// Sitzung. Ohne sie gälte die Datenbank neben den Sicherungen als
  /// verschwunden, und der Start legte keine neue an.
  void datenbankDa() => File(hauptdatei()).createSync();

  /// Mit [umgebung] gilt eine Vorgabe des Datenordners wie über
  /// [datenordnerVariable].
  ProviderContainer container({
    Sicherungsdienst? dienst,
    List<Override> weitere = const [],
    Map<String, String> umgebung = const {},
  }) {
    final c = ProviderContainer(
      overrides: [
        speicherortdienstProvider.overrideWithValue(Speicherortdienst(
          standardordner: () async => standard,
          umgebung: umgebung,
          uhr: () => jetzt,
        )),
        uhrProvider.overrideWithValue(() => jetzt),
        if (dienst != null) sicherungsdienstProvider.overrideWithValue(dienst),
        ...weitere,
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Sicherungslauf lauf(ProviderContainer c) => c.read(sicherungslaufProvider.notifier);

  Sicherungsstand stand(ProviderContainer c) => c.read(sicherungslaufProvider);

  /// Wartet, bis [erfuellt] zutrifft.
  Future<void> bis(bool Function() erfuellt) async {
    final uhr = Stopwatch()..start();
    while (!erfuellt()) {
      if (uhr.elapsed >= const Duration(seconds: 20)) {
        fail('Darauf hat der Test vergeblich gewartet.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// Wartet den Start ab und gibt zurück, was er ergeben hat.
  Future<AsyncValue<Startergebnis>> starte(ProviderContainer c) async {
    final abo = c.listen(datenbankstartProvider, (_, _) {});
    addTearDown(abo.close);
    await bis(() => !abo.read().isLoading);
    return abo.read();
  }

  /// Legt die Datenbank der App mit [planjahr] in den Standardordner und gibt
  /// sie geöffnet zurück – so, wie eine frühere Sitzung sie hinterlassen hat.
  Future<AppDatenbank> direkt({String planjahr = '2031'}) async {
    final db = AppDatenbank(NativeDatabase(File(hauptdatei())));
    addTearDown(db.close);
    await db.setzeEinstellung(Einstellung.planjahr, planjahr);
    return db;
  }

  Future<String> einstellungIn(String datei, Einstellung einstellung) async {
    final db = AppDatenbank(NativeDatabase(File(datei)));
    try {
      return await db.einstellung(einstellung);
    } finally {
      await db.close();
    }
  }

  /// Überschreibt in [datei] die erste Seite von [tabelle] – wie ein Schaden
  /// auf der Platte. Die Datei darf dabei nicht geöffnet sein.
  Future<void> zerstoere(String datei, String tabelle) async {
    late int seite, groesse;
    final db = AppDatenbank(NativeDatabase(File(datei), setup: (roh) {
      seite = roh.select("SELECT rootpage FROM sqlite_master WHERE name = '$tabelle'").single[
          'rootpage'] as int;
      groesse = roh.select('PRAGMA page_size').single['page_size'] as int;
    }));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final griff = File(datei).openSync(mode: FileMode.append);
    try {
      griff.setPositionSync((seite - 1) * groesse);
      griff.writeFromSync(List.filled(groesse, 0));
    } finally {
      griff.closeSync();
    }
  }

  Matcher scheitertMit(Object meldung) =>
      throwsA(isA<Sicherungsfehler>().having((f) => f.meldung, 'meldung', meldung));

  // Die Datenbank fragt beim Öffnen nach dem Ordner für temporäre Dateien.
  const kanal = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kanal, (_) async => Directory.systemTemp.path);
    jetzt = DateTime(2026, 12, 5, 9, 30);
    wurzel = Directory.systemTemp.createTempSync('finanzplanung_sicherungslauf');
    standard = pfad(wurzel.path, 'standard');
    zweit = pfad(wurzel.path, 'zweit');
    Directory(standard).createSync();
    Directory(zweit).createSync();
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

  group('täglicher Lauf', () {
    test('der erste Lauf des Tages sichert, ein weiterer nicht – am nächsten Tag wieder',
        () async {
      final c = container();
      await lauf(c).beimStart();

      final erste = sicherung('2026-12-05-093000');
      expect(inhalt(standard), [erste, datenbankdatei]);
      expect(AppDatenbank.standImKopf(pfad(standard, erste)), AppDatenbank.schema);
      var s = stand(c);
      expect(
        (s.laeuft, s.beschaedigt, s.zweit, s.fehler, s.lauf),
        (false, false, Zweitkopie.keinOrdner, null, 1),
      );

      jetzt = DateTime(2026, 12, 5, 23, 59, 59);
      await lauf(c).beimStart();
      expect(sicherungen(standard), [erste]);
      expect(stand(c).lauf, 1);

      jetzt = DateTime(2026, 12, 6, 0, 0, 1);
      await lauf(c).beimStart();
      expect(sicherungen(standard), [erste, sicherung('2026-12-06-000001')]);
      s = stand(c);
      expect((s.laeuft, s.fehler, s.lauf), (false, null, 2));
    });

    test('eine Sicherung von heute aus einer früheren Sitzung genügt', () async {
      final frueh = lege(standard, sicherung('2026-12-05-070000'));
      datenbankDa();
      final c = container();

      await lauf(c).beimStart();

      expect(sicherungen(standard), [Datendateien.nameVon(frueh.path)]);
      expect(stand(c).lauf, 0);
    });

    test('mit vierzehn vorhandenen bleibt es bei vierzehn', () async {
      final alte = tage(10, 23);
      for (final name in alte) {
        lege(standard, name);
      }
      datenbankDa();
      final c = container();
      // Mit einer Einstellung, die keine Zahl ist, gilt die Vorgabe.
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.sicherungenAnzahl, 'viele');

      await lauf(c).beimStart();

      expect(sicherungen(standard), [...alte.skip(1), sicherung('2026-12-05-093000')]);
    });

    test('es bleiben so viele, wie eingestellt sind', () async {
      final alte = tage(10, 23);
      for (final name in alte) {
        lege(standard, name);
      }
      datenbankDa();
      final c = container();
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.sicherungenAnzahl, '3');

      await lauf(c).beimStart();

      expect(sicherungen(standard), [alte[12], alte[13], sicherung('2026-12-05-093000')]);
    });

    test('die Sicherung kommt auch in den zweiten Ordner, und dort wird ebenso aufgeräumt',
        () async {
      final alte = tage(10, 23);
      for (final name in alte) {
        lege(zweit, name);
      }
      lege(zweit, 'Urlaub.jpg');
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);

      await lauf(c).beimStart();

      final neu = sicherung('2026-12-05-093000');
      expect(inhalt(zweit), ['Urlaub.jpg', ...alte.skip(1), neu]..sort());
      expect(File(pfad(zweit, neu)).lengthSync(), File(pfad(standard, neu)).lengthSync());
      expect(
        await db.einstellung(Einstellung.sicherungZweitordnerZuletzt),
        jetzt.toIso8601String(),
      );
      final s = stand(c);
      expect((s.zweit, s.fehler, s.lauf), (Zweitkopie.kopiert, null, 1));
    });

    test('fehlt der zweite Ordner, wird trotzdem gesichert – und später nachgeholt', () async {
      final stick = pfad(wurzel.path, 'Stick');
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, stick);

      await lauf(c).beimStart();

      final neu = sicherung('2026-12-05-093000');
      expect(sicherungen(standard), [neu]);
      // Angelegt wird der Ordner nicht: Fehlt er, ist das Laufwerk nicht da.
      expect(Directory(stick).existsSync(), isFalse);
      expect(await db.einstellung(Einstellung.sicherungZweitordnerZuletzt), '');
      var s = stand(c);
      expect((s.zweit, s.fehler, s.lauf), (Zweitkopie.nichtErreichbar, null, 1));

      // Später am Tag ist das Laufwerk wieder da.
      Directory(stick).createSync();
      jetzt = DateTime(2026, 12, 5, 15);
      await lauf(c).beimStart();

      expect(sicherungen(standard), [neu]);
      expect(inhalt(stick), [neu]);
      // Gemerkt ist, von wann die Sicherung ist – nicht, wann sie kopiert wurde.
      expect(
        await db.einstellung(Einstellung.sicherungZweitordnerZuletzt),
        DateTime(2026, 12, 5, 9, 30).toIso8601String(),
      );
      s = stand(c);
      expect((s.zweit, s.lauf), (Zweitkopie.kopiert, 2));

      // Ein weiterer Lauf schreibt nichts in die Einstellungen: Sonst rechnete
      // jedes Mal alles neu, was an ihnen hängt.
      var geschrieben = 0;
      final abo = db
          .tableUpdates(TableUpdateQuery.onTable(db.einstellungen))
          .listen((_) => geschrieben++);
      addTearDown(abo.cancel);
      await lauf(c).beimStart();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      s = stand(c);
      expect((s.zweit, s.lauf), (Zweitkopie.schonDa, 2));
      expect(inhalt(stick), [neu]);
      expect(geschrieben, 0);
      await db.setzeEinstellung(Einstellung.planjahr, '2040');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(geschrieben, 1);
    });

    test('eine unvollständige Sicherung im zweiten Ordner weicht der ganzen', () async {
      final name = sicherung('2026-12-05-070000');
      final heute = lege(standard, name);
      final kopie = File(pfad(zweit, name))..writeAsStringSync('abgebrochen');
      datenbankDa();
      final c = container();
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.sicherungZweitordner, zweit);

      await lauf(c).beimStart();

      expect(kopie.readAsBytesSync(), heute.readAsBytesSync());
      expect(stand(c).zweit, Zweitkopie.kopiert);
    });

    test('eine beschädigte Datenbank wird nicht gesichert, und nichts wird weggeräumt',
        () async {
      final vorab = await direkt();
      await vorab.setzeEinstellung(Einstellung.sicherungenAnzahl, '2');
      await vorab.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      await vorab.close();
      // Eine Tabelle, die die App zum Öffnen nicht braucht.
      await zerstoere(hauptdatei(), 'termine');
      for (final name in tage(10, 13)) {
        lege(standard, name);
      }
      final vorher = inhalt(standard);
      final c = container();

      await lauf(c).beimStart();

      expect(inhalt(standard), vorher);
      expect(inhalt(zweit), isEmpty);
      var s = stand(c);
      expect((s.laeuft, s.beschaedigt, s.zweit, s.fehler, s.lauf), (false, true, null, null, 0));

      // Auch von Hand entsteht keine – sie verdrängte sonst eine gute.
      expect(await lauf(c).jetzt(), isNull);
      // Und eine kleinere Zahl räumt jetzt nichts weg.
      await lauf(c).setzeAnzahl(1);
      expect(inhalt(standard), vorher);
      expect(inhalt(zweit), isEmpty);
      s = stand(c);
      expect((s.beschaedigt, s.lauf), (true, 0));
      expect(await c.read(datenbankProvider).einstellung(Einstellung.sicherungenAnzahl), '1');
    });

    test('sind Schäden gemeldet, bleibt auch der zweite Ordner, wie er ist', () async {
      final vorab = await direkt();
      await vorab.setzeEinstellung(Einstellung.sicherungenAnzahl, '2');
      await vorab.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      await vorab.close();
      await zerstoere(hauptdatei(), 'termine');
      // Von heute liegt schon eine Sicherung da – nur im zweiten Ordner fehlt
      // sie noch, und dort liegen mehr, als bleiben sollen.
      final heute = lege(standard, sicherung('2026-12-05-070000'));
      final alte = tage(10, 13);
      for (final name in alte) {
        lege(zweit, name);
      }
      final vorher = inhalt(standard);
      final c = container();

      // Der tägliche Lauf hätte heute nichts zu prüfen; die Schäden findet das
      // Sichern von Hand.
      expect(await lauf(c).jetzt(), isNull);
      expect(stand(c).beschaedigt, isTrue);

      // Danach holt kein Lauf im zweiten Ordner etwas nach, und keiner räumt
      // dort weg: Eine neue Kopie verdrängte sonst eine gute.
      await lauf(c).beimStart();
      expect(inhalt(zweit), alte);
      expect(inhalt(standard), vorher);
      final s = stand(c);
      expect((s.laeuft, s.beschaedigt, s.zweit, s.fehler, s.lauf), (false, true, null, null, 0));

      // Ein neu gewählter zweiter Ordner bekommt die jüngste Sicherung –
      // weggeräumt wird auch dort nichts.
      final dritter = Directory(pfad(wurzel.path, 'dritter'))..createSync();
      for (final name in alte) {
        lege(dritter.path, name);
      }
      expect(await lauf(c).setzeZweitordner(dritter.path), isNull);
      expect(inhalt(dritter.path), [...alte, Datendateien.nameVon(heute.path)]);
      expect(inhalt(zweit), alte);
      expect(stand(c).beschaedigt, isTrue);
    });

    test('nach gemeldeten Schäden prüft jeder Lauf wieder – besteht die Datenbank, ist die '
        'Meldung erledigt', () async {
      final dienst = _FindetSchaeden(uhr: () => jetzt);
      final c = container(dienst: dienst);

      await lauf(c).beimStart();
      expect(dienst.gruendlich, [true]);
      expect(stand(c).beschaedigt, isTrue);

      await lauf(c).beimStart();
      expect(dienst.gruendlich, [true, true]);
      expect(stand(c).beschaedigt, isTrue);
      expect(sicherungen(standard), isEmpty);

      // Jetzt besteht sie – etwa weil die App inzwischen mit einer anderen
      // Datenbank arbeitet.
      dienst.heil = true;
      await lauf(c).beimStart();
      expect(dienst.gruendlich, [true, true, true]);
      final erste = sicherung('2026-12-05-093000');
      expect(sicherungen(standard), [erste]);
      var s = stand(c);
      expect((s.beschaedigt, s.fehler, s.lauf), (false, null, 1));

      // Ohne Meldung und mit der Sicherung von heute gibt es nichts zu prüfen.
      await lauf(c).beimStart();
      expect(dienst.gruendlich, hasLength(3));

      // Auch mit einer Sicherung von heute bleibt es nach einer Meldung beim
      // Prüfen – gesichert wird dann aber kein zweites Mal.
      dienst.heil = false;
      expect(await lauf(c).jetzt(), isNull);
      expect(stand(c).beschaedigt, isTrue);
      dienst.heil = true;
      await lauf(c).beimStart();
      expect(dienst.gruendlich, [true, true, true, true, true]);
      expect(sicherungen(standard), [erste]);
      s = stand(c);
      expect((s.beschaedigt, s.fehler, s.lauf), (false, null, 1));
    });

    test('auch wenn die Uhr hinter den vorhandenen Sicherungen steht, bleibt die neue liegen',
        () async {
      // Etwa nach einer verstellten Uhr: Dem Namen nach ist die neue die älteste.
      final spaetere = [for (var tag = 10; tag <= 12; tag++) sicherung('2026-12-$tag-081200')];
      for (final name in spaetere) {
        lege(standard, name);
        lege(zweit, name);
      }
      datenbankDa();
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '3');
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);

      await lauf(c).beimStart();

      final neu = sicherung('2026-12-05-093000');
      expect(sicherungen(standard), [neu, ...spaetere]);
      expect(inhalt(zweit), [neu, ...spaetere]);
      expect(AppDatenbank.standImKopf(pfad(zweit, neu)), AppDatenbank.schema);
      expect(
        await db.einstellung(Einstellung.sicherungZweitordnerZuletzt),
        jetzt.toIso8601String(),
      );
    });

    test('hat die Prüfung nach einem Update etwas gefunden, sichert die App nicht von selbst',
        () async {
      final alte = tage(10, 13);
      for (final name in alte) {
        lege(standard, name);
        lege(zweit, name);
      }
      datenbankDa();
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '2');
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      await starte(c);
      c.read(sitzungsbefundProvider).gefunden = true;

      await lauf(c).beimStart();
      expect(sicherungen(standard), alte);
      expect(inhalt(zweit), alte);
      expect(stand(c).lauf, 0);

      // Von Hand geht es – weggeräumt wird dabei nichts, auch im zweiten
      // Ordner nicht: Eine ältere Kopie kann noch gebraucht werden.
      final neu = (await lauf(c).jetzt())!;
      expect(neu.name, sicherung('2026-12-05-093000'));
      expect(sicherungen(standard), [...alte, neu.name]);
      expect(inhalt(zweit), [...alte, neu.name]);
      expect(stand(c).zweit, Zweitkopie.kopiert);
      await lauf(c).setzeAnzahl(1);
      expect(sicherungen(standard), [...alte, neu.name]);
      expect(inhalt(zweit), [...alte, neu.name]);
      expect(await db.einstellung(Einstellung.sicherungenAnzahl), '1');

      // Auch ein neu gewählter zweiter Ordner bekommt nur die Kopie dazu.
      final dritter = Directory(pfad(wurzel.path, 'dritter'))..createSync();
      for (final name in alte) {
        lege(dritter.path, name);
      }
      expect(await lauf(c).setzeZweitordner(dritter.path), isNull);
      expect(inhalt(dritter.path), [...alte, neu.name]);
    });

    test('eine Datenbank im Arbeitsspeicher hat nichts zu sichern', () async {
      final c = container(weitere: [
        datenbankProvider.overrideWith((ref) {
          final db = AppDatenbank(NativeDatabase.memory());
          ref.onDispose(db.close);
          return db;
        }),
      ]);

      await lauf(c).beimStart();
      expect(await lauf(c).jetzt(), isNull);
      await lauf(c).setzeAnzahl(5);
      expect(await lauf(c).setzeZweitordner(zweit), isNull);

      expect(inhalt(standard), isEmpty);
      expect(inhalt(zweit), isEmpty);
      final s = stand(c);
      expect((s.laeuft, s.beschaedigt, s.fehler, s.lauf), (false, false, null, 0));
      // Die Einstellungen selbst stehen in der Datenbank.
      final db = c.read(datenbankProvider);
      expect(await db.einstellung(Einstellung.sicherungenAnzahl), '5');
      expect(await db.einstellung(Einstellung.sicherungZweitordner), zweit);

      final irgendeine = Sicherung(
        pfad: pfad(zweit, sicherung('2026-12-01-081200')),
        art: Dateiart.sicherung,
        zeitpunkt: DateTime(2026, 12, 1, 8, 12),
        groesse: 4096,
        stand: AppDatenbank.schema,
      );
      await expectLater(
        lauf(c).stelleWiederHer(irgendeine),
        scheitertMit(contains('liegt nicht in einer Datei')),
      );
      expect(identical(c.read(datenbankProvider), db), isTrue);
    });

    test('lässt sich die Datenbank nicht öffnen, geschieht nichts', () async {
      File(hauptdatei()).writeAsStringSync('Das ist keine Datenbank.');
      final c = container();

      await lauf(c).beimStart();
      expect(await lauf(c).jetzt(), isNull);

      expect(inhalt(standard), [datenbankdatei]);
      final s = stand(c);
      expect((s.laeuft, s.beschaedigt, s.fehler, s.lauf), (false, false, null, 0));
    });

    test('„Jetzt sichern“ legt immer eine neue Sicherung an', () async {
      final c = container();

      final erste = (await lauf(c).jetzt())!;
      final zweite = (await lauf(c).jetzt())!;
      jetzt = DateTime(2026, 12, 5, 9, 31);
      final dritte = (await lauf(c).jetzt())!;

      expect(
        [erste.name, zweite.name, dritte.name],
        [
          sicherung('2026-12-05-093000'),
          sicherung('2026-12-05-093000', 2),
          sicherung('2026-12-05-093100'),
        ],
      );
      expect(erste.eignung, Eignung.passend);
      expect(stand(c).lauf, 3);
      // Der tägliche Lauf hat danach nichts mehr zu tun.
      await lauf(c).beimStart();
      expect(sicherungen(standard), hasLength(3));
      expect(stand(c).lauf, 3);
    });

    test('ein Fehler beim Sichern steht im Zustand und geht nicht nach außen', () async {
      final dienst = _SichertNicht(uhr: () => jetzt);
      final c = container(dienst: dienst);

      await lauf(c).beimStart();
      var s = stand(c);
      expect(
        (s.laeuft, s.fehler, s.lauf),
        (false, 'Die Sicherung ließ sich nicht anlegen. (voll)', 0),
      );
      expect(await lauf(c).jetzt(), isNull);
      expect(sicherungen(standard), isEmpty);

      // Der nächste Lauf, der gelingt, nimmt die Meldung zurück.
      dienst.gestoert = false;
      await lauf(c).beimStart();
      s = stand(c);
      expect((s.fehler, s.lauf), (null, 1));
      expect(sicherungen(standard), hasLength(1));
    });

    test('was dieselben Dateien anfasst, läuft nacheinander', () async {
      final c = container();
      final zustaende = <bool>[];
      c.listen(sicherungslaufProvider, (_, s) => zustaende.add(s.laeuft));

      final erste = lauf(c).jetzt();
      expect(stand(c).laeuft, isTrue);
      // Der tägliche Lauf stellt sich nicht an – sein nächster Anlass kommt.
      await lauf(c).beimStart();
      expect(stand(c).laeuft, isTrue);
      final zweite = lauf(c).jetzt();

      expect(
        [(await erste)!.name, (await zweite)!.name],
        [sicherung('2026-12-05-093000'), sicherung('2026-12-05-093000', 2)],
      );
      expect(sicherungen(standard), hasLength(2));
      expect(stand(c).laeuft, isFalse);
      expect(zustaende.first, isTrue);
      expect(zustaende.last, isFalse);
    });

    test('lässt sich die Datenbank gerade nicht prüfen, ist sie nicht beschädigt – es entsteht '
        'keine Sicherung, nichts wird weggeräumt, und der nächste Lauf holt sie nach', () async {
      final alte = tage(10, 13);
      for (final name in alte) {
        lege(standard, name);
        lege(zweit, name);
      }
      datenbankDa();
      final dienst = _GesperrtBeimPruefen(uhr: () => jetzt);
      final c = container(dienst: dienst);
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '2');
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      final vorher = inhalt(standard);

      await lauf(c).beimStart();

      expect(inhalt(standard), vorher);
      expect(inhalt(zweit), alte);
      var s = stand(c);
      expect((s.laeuft, s.beschaedigt, s.zweit, s.lauf), (false, false, null, 0));
      expect(
        s.fehler,
        allOf(startsWith('${Sicherungslauf.nichtPruefbar} ('), endsWith(')')),
      );
      expect(s.fehler, isNot(contains('beschädigt')));
      expect(dienst.gruendlich, [true]);

      // Die Sicherung des Tages gilt nicht als erledigt: Der nächste Takt
      // prüft wieder und sichert, sobald die Sperre fort ist.
      dienst.gesperrt = false;
      jetzt = DateTime(2026, 12, 5, 10, 30);
      await lauf(c).beimStart();

      final neu = sicherung('2026-12-05-103000');
      expect(sicherungen(standard), [alte.last, neu]);
      expect(inhalt(zweit), [alte.last, neu]);
      s = stand(c);
      expect((s.beschaedigt, s.zweit, s.fehler, s.lauf), (false, Zweitkopie.kopiert, null, 1));
      expect(dienst.gruendlich, [true, true]);
    });

    test('ein gemeldeter Schaden bleibt gemeldet, wenn sich die Datenbank danach nicht prüfen '
        'lässt – auch „Jetzt sichern“ legt dann keine Sicherung an', () async {
      final dienst = _GesperrtBeimPruefen(uhr: () => jetzt)
        ..gesperrt = false
        ..schaden = true;
      final c = container(dienst: dienst);

      await lauf(c).beimStart();
      expect(stand(c).beschaedigt, isTrue);

      dienst.gesperrt = true;
      await lauf(c).beimStart();
      var s = stand(c);
      expect((s.beschaedigt, s.lauf), (true, 0));
      expect(s.fehler, startsWith('${Sicherungslauf.nichtPruefbar} ('));

      expect(await lauf(c).jetzt(), isNull);
      s = stand(c);
      expect((s.beschaedigt, s.lauf), (true, 0));
      expect(s.fehler, startsWith('${Sicherungslauf.nichtPruefbarVonHand} ('));
      expect(sicherungen(standard), isEmpty);
      expect(dienst.gruendlich, [true, true, true]);

      // Besteht sie wieder, ist alles erledigt.
      dienst
        ..gesperrt = false
        ..schaden = false;
      await lauf(c).beimStart();
      s = stand(c);
      expect((s.beschaedigt, s.fehler, s.lauf), (false, null, 1));
      expect(sicherungen(standard), [sicherung('2026-12-05-093000')]);
    });

    test('eine Sicherung aus der Zukunft gilt im zweiten Ordner nicht als die jüngste',
        () async {
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      Future<String> zuletzt() => db.einstellung(Einstellung.sicherungZweitordnerZuletzt);

      // Einmal lief die Uhr vor.
      jetzt = DateTime(2027, 1, 15, 8);
      await lauf(c).beimStart();
      expect(await zuletzt(), '2027-01-15T08:00:00.000');

      jetzt = DateTime(2026, 12, 6, 8);
      await lauf(c).beimStart();
      expect(await zuletzt(), '2026-12-06T08:00:00.000');
      jetzt = DateTime(2026, 12, 6, 9);
      await lauf(c).beimStart();
      expect(await zuletzt(), '2026-12-06T08:00:00.000');
      expect(stand(c).zweit, Zweitkopie.schonDa);

      // Ein neu gewählter Ordner bekommt ebenso die von heute.
      final dritter = Directory(pfad(wurzel.path, 'dritter'))..createSync();
      expect(await lauf(c).setzeZweitordner(dritter.path), isNull);
      expect(inhalt(dritter.path), [sicherung('2026-12-06-080000')]);
      expect(await zuletzt(), '2026-12-06T08:00:00.000');
    });

    test('ist der Datenordner fest vorgegeben, bleibt der zweite Ordner unberührt', () async {
      final alte = tage(10, 12);
      for (final name in [...alte, 'Urlaub.jpg']) {
        lege(zweit, name);
      }
      Map<String, List<int>> abbild(String ordner) => {
            for (final name in inhalt(ordner)) name: File(pfad(ordner, name)).readAsBytesSync(),
          };
      final vorher = abbild(zweit);
      datenbankDa();
      final c = container(umgebung: {datenordnerVariable: standard});
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '2');
      expect((await starte(c)).hasError, isFalse);

      await lauf(c).beimStart();
      expect(sicherungen(standard), [sicherung('2026-12-05-093000')]);
      var s = stand(c);
      expect((s.zweit, s.fehler, s.lauf), (Zweitkopie.ausgesetzt, null, 1));

      jetzt = DateTime(2026, 12, 5, 10);
      final neu = (await lauf(c).jetzt())!;
      expect(stand(c).zweit, Zweitkopie.ausgesetzt);
      await lauf(c).setzeAnzahl(1);
      expect(sicherungen(standard), [neu.name]);

      expect(abbild(zweit), vorher);
      // Gewählt bleibt er, nur „zuletzt“ schreibt die App nicht fort.
      expect(await db.einstellung(Einstellung.sicherungZweitordner), zweit);
      expect(await db.einstellung(Einstellung.sicherungZweitordnerZuletzt), '');

      // Auch ein neu gewählter Ordner wird nur gemerkt – nicht einmal angelegt.
      final stick = pfad(wurzel.path, 'Stick');
      expect(await lauf(c).setzeZweitordner(stick), isNull);
      expect(await db.einstellung(Einstellung.sicherungZweitordner), stick);
      expect(Directory(stick).existsSync(), isFalse);
      expect(await lauf(c).setzeZweitordner(standard), Sicherungsdienst.istDatenordner);
      s = stand(c);
      expect((s.zweit, s.fehler), (Zweitkopie.ausgesetzt, null));
    });

    test('Sicherungen aus der Zukunft verdrängen die der letzten Tage nicht – in beiden Ordnern',
        () async {
      // Einmal lief die Uhr vor; danach wurde sie zurückgestellt.
      final spaetere = [for (var tag = 10; tag <= 12; tag++) sicherung('2027-01-$tag-080000')];
      for (final name in spaetere) {
        lege(standard, name);
        lege(zweit, name);
      }
      datenbankDa();
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '3');
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);

      for (var tag = 6; tag <= 9; tag++) {
        jetzt = DateTime(2026, 12, tag, 8);
        await lauf(c).beimStart();
      }

      final letzte = [for (var tag = 7; tag <= 9; tag++) sicherung('2026-12-0$tag-080000')];
      expect(sicherungen(standard), [...letzte, ...spaetere]);
      expect(inhalt(zweit), [...letzte, ...spaetere]);
      expect(stand(c).lauf, 4);
    });
  });

  group('Stand zum Jahresende', () {
    final ende2026 = Datendateien.jahresendname(2026);

    List<int> bytes(String ordner, String name) => File(pfad(ordner, name)).readAsBytesSync();

    test('beim ersten Start im neuen Jahr wird die erste Sicherung des Jahres zum Stand zum '
        'Jahresende – einmal', () async {
      lege(standard, sicherung('2026-12-29-081200'));
      lege(standard, sicherung('2026-12-30-081200'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container();

      await lauf(c).beimStart();

      final erste = sicherung('2027-01-02-080500');
      expect(inhalt(standard), [
        datenbankdatei,
        ende2026,
        sicherung('2026-12-29-081200'),
        sicherung('2026-12-30-081200'),
        erste,
      ]..sort());
      final quelle = bytes(standard, erste);
      expect(bytes(standard, ende2026), quelle);
      var s = stand(c);
      expect((s.fehler, s.lauf), (null, 1));

      // Am Tag danach bleibt es bei dieser einen; auch das Aufräumen lässt sie
      // liegen.
      jetzt = DateTime(2027, 1, 3, 8);
      await lauf(c).beimStart();
      await lauf(c).setzeAnzahl(1);
      await lauf(c).beimStart();
      expect(inhalt(standard), [datenbankdatei, ende2026, sicherung('2027-01-03-080000')]..sort());
      expect(bytes(standard, ende2026), quelle);
      s = stand(c);
      expect(s.fehler, isNull);
    });

    test('was einmal Stand zum Jahresende ist, bleibt es', () async {
      lege(standard, sicherung('2026-12-30-081200'));
      lege(standard, ende2026);
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container();

      await lauf(c).beimStart();

      expect(mit(standard, 'finanzplanung-jahresende-'), [ende2026]);
      expect(File(pfad(standard, ende2026)).readAsStringSync(), ende2026);
    });

    test('ohne Sicherung aus dem alten Jahr entsteht keiner – etwa nach einer neuen '
        'Installation im Januar', () async {
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container();

      await lauf(c).beimStart();

      expect(inhalt(standard), [datenbankdatei, sicherung('2027-01-02-080500')]..sort());
    });

    test('sind die Sicherungen des alten Jahres schon weggeräumt, entsteht keiner', () async {
      lege(standard, sicherung('2027-01-02-080500'));
      lege(standard, sicherung('2027-01-03-080000'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 4, 8);
      final c = container();

      await lauf(c).beimStart();

      expect(mit(standard, 'finanzplanung-jahresende-'), isEmpty);
      expect(sicherungen(standard), hasLength(3));
    });

    test('kommt die App erst mitten im Januar dazu, gilt die älteste Sicherung des Jahres',
        () async {
      for (final name in [
        sicherung('2026-12-30-081200'),
        sicherung('2027-01-02-080500'),
        sicherung('2027-01-03-080000'),
        sicherung('2027-01-04-080000'),
      ]) {
        lege(standard, name);
      }
      datenbankDa();
      jetzt = DateTime(2027, 1, 10, 8);
      final c = container();

      await lauf(c).beimStart();

      expect(
        File(pfad(standard, ende2026)).readAsStringSync(),
        sicherung('2027-01-02-080500'),
      );
    });

    test('die Datei kommt auch in den zweiten Ordner und bleibt dort beim Aufräumen liegen',
        () async {
      lege(standard, sicherung('2026-12-30-081200'));
      lege(zweit, sicherung('2026-12-30-081200'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      await db.setzeEinstellung(Einstellung.sicherungenAnzahl, '1');

      await lauf(c).beimStart();

      final erste = sicherung('2027-01-02-080500');
      expect(inhalt(zweit), [ende2026, erste]);
      expect(bytes(zweit, ende2026), bytes(standard, ende2026));
      // „Zuletzt“ nennt weiter die jüngste Sicherung.
      expect(
        await db.einstellung(Einstellung.sicherungZweitordnerZuletzt),
        DateTime(2027, 1, 2, 8, 5).toIso8601String(),
      );
      expect(stand(c).zweit, Zweitkopie.kopiert);

      jetzt = DateTime(2027, 1, 3, 8);
      await lauf(c).beimStart();
      expect(inhalt(zweit), [ende2026, sicherung('2027-01-03-080000')]);
      expect(inhalt(standard), [datenbankdatei, ende2026, sicherung('2027-01-03-080000')]..sort());
    });

    test('war der zweite Ordner nicht erreichbar, holt ein späterer Lauf die Datei nach',
        () async {
      final stick = pfad(wurzel.path, 'Stick');
      lege(standard, sicherung('2026-12-30-081200'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container();
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.sicherungZweitordner, stick);

      await lauf(c).beimStart();
      expect(stand(c).zweit, Zweitkopie.nichtErreichbar);
      expect(mit(standard, 'finanzplanung-jahresende-'), [ende2026]);

      Directory(stick).createSync();
      jetzt = DateTime(2027, 1, 2, 15);
      await lauf(c).beimStart();
      expect(inhalt(stick), [ende2026, sicherung('2027-01-02-080500')]);
    });

    for (final (wie, abweichend) in [('leer', ''), ('verändert', 'von außen verändert')]) {
      test('ist die Datei im Datenordner $wie, bleibt die im zweiten Ordner, wie sie ist',
          () async {
        lege(standard, sicherung('2026-12-30-081200'));
        File(pfad(standard, ende2026)).writeAsStringSync(abweichend);
        final gute = File(pfad(zweit, ende2026))..writeAsStringSync('der gute Stand');
        final vorher = gute.readAsBytesSync();
        datenbankDa();
        jetzt = DateTime(2027, 1, 20, 8);
        final c = container();
        await c.read(datenbankProvider).setzeEinstellung(Einstellung.sicherungZweitordner, zweit);

        await lauf(c).beimStart();
        jetzt = DateTime(2027, 1, 20, 15);
        await lauf(c).beimStart();

        expect(bytes(zweit, ende2026), vorher);
        expect(File(pfad(standard, ende2026)).readAsStringSync(), abweichend);
        expect(mit(standard, 'finanzplanung-jahresende-'), [ende2026]);
        expect(mit(zweit, 'finanzplanung-jahresende-'), [ende2026]);
        expect(stand(c).fehler, isNull);
      });
    }

    test('ist der Datenordner fest vorgegeben, bleibt der zweite Ordner auch dabei unberührt',
        () async {
      lege(standard, sicherung('2026-12-30-081200'));
      lege(zweit, 'Urlaub.jpg');
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container(umgebung: {datenordnerVariable: standard});
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      expect((await starte(c)).hasError, isFalse);

      await lauf(c).beimStart();

      expect(mit(standard, 'finanzplanung-jahresende-'), [ende2026]);
      expect(inhalt(zweit), ['Urlaub.jpg']);
    });

    test('scheitert das Kopieren, endet der Lauf wie sonst – und ein späterer holt es nach',
        () async {
      lege(standard, sicherung('2026-12-30-081200'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      // Die Kopie entsteht unter vorläufigem Namen; ein Ordner dort versperrt
      // ihn.
      final sperre = Directory(pfad(standard, '$ende2026.$pid.teil'))..createSync();
      final c = container();

      await lauf(c).beimStart();

      final erste = sicherung('2027-01-02-080500');
      expect(inhalt(standard), [
        datenbankdatei,
        Datendateien.nameVon(sperre.path),
        sicherung('2026-12-30-081200'),
        erste,
      ]..sort());
      expect(sperre.listSync(), isEmpty);
      var s = stand(c);
      expect((s.fehler, s.lauf), (null, 1));

      sperre.deleteSync();
      jetzt = DateTime(2027, 1, 2, 9);
      await lauf(c).beimStart();
      expect(bytes(standard, ende2026), bytes(standard, erste));
      s = stand(c);
      expect((s.fehler, s.lauf), (null, 2));
    });

    test('hat die Prüfung nach einem Update etwas gefunden, legt die App ihn nicht ab',
        () async {
      lege(standard, sicherung('2026-12-30-081200'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container();
      await starte(c);
      c.read(sitzungsbefundProvider).gefunden = true;

      await lauf(c).beimStart();
      expect(await lauf(c).jetzt(), isNotNull);

      expect(mit(standard, 'finanzplanung-jahresende-'), isEmpty);
    });

    test('ist die Datenbank beschädigt, entsteht keiner', () async {
      lege(standard, sicherung('2026-12-30-081200'));
      datenbankDa();
      jetzt = DateTime(2027, 1, 2, 8, 5);
      final c = container(dienst: _FindetSchaeden(uhr: () => jetzt));

      await lauf(c).beimStart();

      expect(stand(c).beschaedigt, isTrue);
      expect(inhalt(standard), [datenbankdatei, sicherung('2026-12-30-081200')]..sort());
    });
  });

  group('Einstellungen', () {
    test('eine kleinere Zahl räumt sofort auf – in beiden Ordnern', () async {
      final alte = tage(10, 14);
      for (final name in alte) {
        lege(standard, name);
        lege(zweit, name);
      }
      lege(zweit, 'Urlaub.jpg');
      datenbankDa();
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.sicherungZweitordner, zweit);
      await starte(c);

      await lauf(c).setzeAnzahl(2);

      expect(sicherungen(standard), [alte[3], alte[4]]);
      expect(inhalt(zweit), ['Urlaub.jpg', alte[3], alte[4]]);
      expect(await db.einstellung(Einstellung.sicherungenAnzahl), '2');
      expect(stand(c).lauf, 1);

      // Weniger als eine bleibt nie.
      await lauf(c).setzeAnzahl(0);
      expect(await db.einstellung(Einstellung.sicherungenAnzahl), '1');
      expect(sicherungen(standard), [alte[4]]);
      expect(inhalt(zweit), ['Urlaub.jpg', alte[4]]);
    });

    test('der zweite Ordner bekommt gleich die jüngste Sicherung', () async {
      final c = container();
      final db = c.read(datenbankProvider);
      Future<(String, String)> gemerkt() async => (
            await db.einstellung(Einstellung.sicherungZweitordner),
            await db.einstellung(Einstellung.sicherungZweitordnerZuletzt),
          );

      // Solange es keine Sicherung gibt, ist nichts zu kopieren.
      expect(await lauf(c).setzeZweitordner(zweit), isNull);
      expect(await gemerkt(), (zweit, ''));
      expect(inhalt(zweit), isEmpty);
      expect(stand(c).zweit, isNull);
      expect(await lauf(c).setzeZweitordner(''), isNull);
      expect(await gemerkt(), ('', ''));

      final erste = (await lauf(c).jetzt())!;
      expect(stand(c).zweit, Zweitkopie.keinOrdner);

      // Der Datenordner selbst und ein Ort, an den sich nicht schreiben lässt,
      // taugen nicht – dann ändert sich nichts.
      expect(await lauf(c).setzeZweitordner(standard), Sicherungsdienst.istDatenordner);
      final datei = File(pfad(wurzel.path, 'datei.txt'))..writeAsStringSync('x');
      expect(
        await lauf(c).setzeZweitordner(pfad(datei.path, 'unterordner')),
        Sicherungsdienst.nichtBeschreibbar,
      );
      expect(await gemerkt(), ('', ''));

      expect(await lauf(c).setzeZweitordner(' $zweit '), isNull);
      expect(await gemerkt(), (zweit, erste.zeitpunkt.toIso8601String()));
      expect(inhalt(zweit), [erste.name]);
      var s = stand(c);
      expect((s.zweit, s.fehler, s.lauf), (Zweitkopie.kopiert, null, 2));

      // Ein anderer Ordner beginnt von vorn.
      final dritter = Directory(pfad(wurzel.path, 'dritter'))..createSync();
      expect(await lauf(c).setzeZweitordner(dritter.path), isNull);
      expect(await gemerkt(), (dritter.path, erste.zeitpunkt.toIso8601String()));
      expect(inhalt(dritter.path), [erste.name]);

      // Ohne zweiten Ordner bleibt liegen, was dort schon liegt.
      expect(await lauf(c).setzeZweitordner(null), isNull);
      expect(await gemerkt(), ('', ''));
      expect(inhalt(zweit), [erste.name]);
      expect(inhalt(dritter.path), [erste.name]);
      s = stand(c);
      expect((s.zweit, s.fehler), (null, null));
    });
  });

  group('wiederherstellen', () {
    final planjahr = Einstellung.planjahr.schluessel;

    // Die Tabellen und Spalten, die mit Stand 22 dazukamen.
    const steuertabellen = [
      'steuererklaerungen',
      'steuerhaushalte',
      'steuerpersonen',
      'steuervorauszahlungen',
      'bewilligungen',
    ];
    const steuerspalten = {
      'steuerangaben': ['vorlaeufig'],
      'steuerbelege': [
        'herkunft',
        'nebenkosten_nr',
        'zeitraum_von',
        'zeitraum_bis',
        'steuerjahr',
        'buchung_id',
        'zahlung_id',
      ],
      'nebenkosteneckdaten': ['abrechnung_nr', 'paragraf35a_festgehalten_am'],
      'personen': ['elterneigenschaft'],
    };

    /// Alle Zeilen dieser Tabellen, so wie sie in der Datei stehen.
    Future<Map<String, List<Map<String, Object?>>>> steuerzeilen(AppDatenbank db) async => {
          for (final tabelle in [...steuertabellen, ...steuerspalten.keys])
            tabelle: [
              for (final z
                  in await db.customSelect('SELECT * FROM $tabelle ORDER BY rowid').get())
                z.data,
            ],
        };

    // Die Tabellen, die mit Stand 23 dazukamen oder neue Spalten bekamen.
    const wohnungstabellen = [
      'objekte',
      'nebenkosteneckdaten',
      'nebenkostenpositionen',
      'zaehler',
      'zaehlerstaende',
      'preisstaende',
      'preisbestandteile',
      'lieferungen',
      'zaehlerabrechnungen',
      'abrechnungen',
      'rentenangaben',
      'ausgaben',
      'vertraege',
    ];

    /// Alle Zeilen dieser Tabellen, so wie sie in der Datei stehen.
    Future<Map<String, List<Map<String, Object?>>>> wohnungszeilen(AppDatenbank db) async => {
          for (final tabelle in wohnungstabellen)
            tabelle: [
              for (final z
                  in await db.customSelect('SELECT * FROM $tabelle ORDER BY rowid').get())
                z.data,
            ],
        };

    /// Prüft, dass in [db] nach dem Umstellen genau eine Wohnung steht, dass
    /// Zähler, Abrechnung und Kostenarten zugeordnet sind und jede andere
    /// Spalte aus Stand 23 leer ist.
    Future<void> pruefeEineWohnung(AppDatenbank db) async {
      final wohnung = await db.select(db.objekte).getSingle();
      expect(
        (wohnung.name, wohnung.wohnform, wohnung.wohnflaeche, wohnung.personen),
        ('Wohnung', 'Miete', 85.0, 3),
      );
      expect((wohnung.hauptwohnung, wohnung.position), (true, 1));
      final zeilen = await wohnungszeilen(db);
      expect([for (final z in zeilen['nebenkosteneckdaten']!) z['id']], [1]);
      final zugeordnet = {
        'zaehler': wohnung.id,
        'nebenkosteneckdaten': wohnung.id,
        'nebenkostenpositionen': 1,
      };
      for (final MapEntry(key: tabelle, value: spalten) in (await spaltenSeitStand22()).entries) {
        if (tabelle == 'objekte') continue;
        for (final spalte in spalten) {
          final werte = {for (final z in zeilen[tabelle]!) z[spalte]};
          if (spalte == zugeordneteSpalten[tabelle]) {
            expect(werte, {zugeordnet[tabelle]}, reason: '$tabelle.$spalte');
          } else {
            expect(werte.nonNulls, isEmpty, reason: '$tabelle.$spalte');
          }
        }
      }
    }

    test('die App arbeitet danach mit dem Stand der Sicherung weiter', () async {
      final c = container();
      final alt = c.read(datenbankProvider);
      await alt.setzeEinstellung(Einstellung.planjahr, '2030');
      final gesichert = (await lauf(c).jetzt())!;
      await alt.setzeEinstellung(Einstellung.planjahr, '2031');
      final abo = c.listen(einstellungenProvider, (_, _) {});
      addTearDown(abo.close);
      await bis(() => abo.read().value?[planjahr] == '2031');

      jetzt = DateTime(2026, 12, 5, 18, 0, 7);
      final vorher = (await lauf(c).stelleWiederHer(gesichert))!;

      // Die App hat die Datenbank neu geöffnet, und was aus ihr stammt, lädt neu.
      final neu = c.read(datenbankProvider);
      expect(identical(neu, alt), isFalse);
      expect(await neu.einstellung(Einstellung.planjahr), '2030');
      await bis(() => abo.read().value?[planjahr] == '2030');
      final start = c.read(datenbankstartProvider);
      expect(start.hasError, isFalse);
      expect(start.requireValue.bericht, isNull);
      // Der Stand von eben liegt daneben.
      expect(vorher.name, beiseite('2026-12-05-180007'));
      expect(vorher.art, Dateiart.vorWiederherstellung);
      expect(vorher.eignung, Eignung.passend);
      expect(inhalt(standard), [gesichert.name, vorher.name, datenbankdatei]);
      final s = stand(c);
      expect((s.laeuft, s.beschaedigt, s.fehler, s.lauf), (false, false, null, 2));

      // Was die App jetzt schreibt, landet in der zurückgeholten Datei.
      await neu.setzeEinstellung(Einstellung.planjahr, '2040');
      c.dispose();
      expect(await einstellungIn(hauptdatei(), Einstellung.planjahr), '2040');
      expect(await einstellungIn(vorher.pfad, Einstellung.planjahr), '2031');
      expect(await einstellungIn(gesichert.pfad, Einstellung.planjahr), '2030');
    });

    test('eine Sicherung im heutigen Stand bringt erledigte Termine, die Erinnerungen je '
        'Gruppe, Steuererklärungen und die Form des Haushalts mit', () async {
      final c = container();
      final alt = c.read(datenbankProvider);
      await alt.into(alt.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: 'steuererklaerung',
            kennung: const Value('2025'),
            erledigtAm: DateTime.utc(2026, 7, 20),
            notiz: const Value('abgegeben'),
            bezeichnung: 'Steuererklärung 2025 (Pflichtabgabe)',
            bereich: 'Steuer',
          ));
      const wahl = 'kuendigungen=30;ablesungen=aus;eigene=0';
      await alt.setzeEinstellung(Einstellung.benachrichtigungJeGruppe, wahl);
      await alt.into(alt.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: 2026,
            person: 'Person 1',
            abgegebenAm: Value(DateTime.utc(2027, 6, 14)),
            beratung: const Value(true),
            schaetzungErgebnis: const Value(-280.1),
            notiz: const Value('Per ELSTER'),
          ));
      await alt.into(alt.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
            steuerjahr: const Value(2026),
            form: 'einzeln',
            kinder: 1,
            status1: 'Arbeitnehmer',
            status2: 'Rentner',
            kirchensteuer1: true,
            kirchensteuer2: false,
            herkunft: 'abgabe',
            festgehaltenAm: DateTime.utc(2027, 6, 14),
          ));
      await alt.setzeEinstellung(Einstellung.haushaltsform, 'einzeln');
      final erklaerung = await alt.select(alt.steuererklaerungen).getSingle();
      final haushalt = await alt.select(alt.steuerhaushalte).getSingle();
      final gesichert = (await lauf(c).jetzt())!;
      expect(gesichert.eignung, Eignung.passend);
      await alt.delete(alt.erledigteTermine).go();
      await alt.setzeEinstellung(Einstellung.benachrichtigungJeGruppe, '');
      await alt.delete(alt.steuererklaerungen).go();
      await alt.delete(alt.steuerhaushalte).go();
      await alt.setzeEinstellung(Einstellung.haushaltsform, '');

      await lauf(c).stelleWiederHer(gesichert);

      final db = c.read(datenbankProvider);
      final haken = await db.select(db.erledigteTermine).get();
      expect(
        [for (final h in haken) (h.art, h.kennung, h.anlass, h.erledigtAm, h.notiz)],
        [('steuererklaerung', '2025', '', DateTime.utc(2026, 7, 20), 'abgegeben')],
      );
      expect(await db.einstellung(Einstellung.benachrichtigungJeGruppe), wahl);
      expect(await db.select(db.steuererklaerungen).get(), [erklaerung]);
      expect(await db.select(db.steuerhaushalte).get(), [haushalt]);
      expect(await db.einstellung(Einstellung.haushaltsform), 'einzeln');
      expect(c.read(datenbankstartProvider).requireValue.bericht, isNull);
    });

    test('eine Sicherung im heutigen Stand mit gefüllten Zeilen in allen fünf Tabellen der '
        'Steuererklärungen und Bewilligungen und mit Wohnungen und Abrechnungen kommt '
        'vollständig zurück', () async {
      File('test/fixtures/schema/finanzplanung-v23.sqlite').copySync(hauptdatei());
      final c = container();
      await starte(c);
      final alt = c.read(datenbankProvider);
      // Die Vorlage hat in jeder Spalte, die mit Stand 23 dazukam, einen Wert.
      final neueSpalten = await spaltenSeitStand22();
      expect(neueSpalten.keys, unorderedEquals(wohnungstabellen));
      // Auch die fünf älteren Spalten, die in der Vorlage ganz leer sind.
      await alt.customStatement("UPDATE rentenangaben SET rentenbeginn = '2041-07-01', "
          "rentenfreibetrag = 1234.5 WHERE person = 'Person 1'");
      await alt.customStatement(
          "UPDATE ausgaben SET ende = '2029-12-31', notiz = 'bis zum Umzug' WHERE id = 1");
      await alt.customStatement("UPDATE vertraege SET vertragsnummer = 'V-4711' WHERE id = 1");
      final vorher = await steuerzeilen(alt);
      for (final tabelle in steuertabellen) {
        final zeilen = vorher[tabelle]!;
        expect(zeilen, hasLength(2), reason: tabelle);
        // Jede Spalte hat in wenigstens einer Zeile einen Wert.
        for (final spalte in zeilen.first.keys) {
          expect([for (final z in zeilen) z[spalte]], contains(isNotNull),
              reason: '$tabelle.$spalte');
        }
      }
      final wohnungen = await wohnungszeilen(alt);
      pruefeGefuellt(wohnungen, neueSpalten);
      pruefeGefuellt(wohnungen, {
        for (final MapEntry(key: tabelle, value: zeilen) in wohnungen.entries)
          tabelle: [...zeilen.first.keys],
      });
      expect([for (final z in wohnungen['objekte']!) z['id']], [1, 2, 3]);
      expect(
        [
          for (final z in wohnungen['nebenkosteneckdaten']!)
            (z['id'], z['objekt_id'], z['berichtigt_id']),
        ],
        [(1, 1, null), (3, 2, null), (4, 2, 3), (5, 1, null)],
      );
      expect(
        {
          for (final MapEntry(key: tabelle, value: spalte) in zugeordneteSpalten.entries)
            tabelle: {for (final z in wohnungen[tabelle]!) z[spalte]},
        },
        {
          'zaehler': {1, 2},
          'nebenkosteneckdaten': {1, 2},
          'nebenkostenpositionen': {1, 3, 5},
        },
      );
      const einstellungen = {
        Einstellung.nebenkostenHoechsteNr: '5',
        Einstellung.zaehlerObjekt: '1',
        Einstellung.heizungMonatsanteile: '175;150;130;80;40;35;30;80;120;160',
        Einstellung.vorschlaegeAusgeblendet: 'nebenkosten/3',
      };
      final gesichert = (await lauf(c).jetzt())!;
      expect((gesichert.stand, gesichert.eignung), (AppDatenbank.schema, Eignung.passend));
      // Danach leert und ändert sich alles – zurück kommt der Stand der
      // Sicherung.
      await alt.transaction(() async {
        for (final tabelle in steuertabellen) {
          await alt.customStatement('DELETE FROM $tabelle');
        }
        for (final MapEntry(key: tabelle, value: spalten) in steuerspalten.entries) {
          await alt.customStatement(
              'UPDATE $tabelle SET ${[for (final s in spalten) '$s = NULL'].join(', ')}');
        }
        await alt.customStatement('DELETE FROM objekte');
        await alt.customStatement(
            'UPDATE rentenangaben SET rentenbeginn = NULL, rentenfreibetrag = NULL');
        await alt.customStatement("UPDATE ausgaben SET ende = NULL, notiz = ''");
        await alt.customStatement("UPDATE vertraege SET vertragsnummer = ''");
        for (final MapEntry(key: tabelle, value: spalten) in neueSpalten.entries) {
          await alt.customStatement(
              'UPDATE $tabelle SET ${[for (final s in spalten) '$s = NULL'].join(', ')}');
        }
        for (final e in einstellungen.keys) {
          await alt.setzeEinstellung(e, '');
        }
      });
      expect(await wohnungszeilen(alt), isNot(wohnungen));

      await lauf(c).stelleWiederHer(gesichert);

      final db = c.read(datenbankProvider);
      expect(identical(db, alt), isFalse);
      expect(await steuerzeilen(db), vorher);
      expect(await wohnungszeilen(db), wohnungen);
      expect({for (final e in einstellungen.keys) e: await db.einstellung(e)}, einstellungen);
      expect(await db.einstellung(Einstellung.haushaltsform), 'unverheiratet');
      expect(c.read(datenbankstartProvider).requireValue.bericht, isNull);
    });

    test('nach einer Sicherung im Stand 21 sind Erklärungen und Angaben je Steuerjahr weg, der '
        'Haken an der Steuererklärung und eine Wohnung sind da', () async {
      File('test/fixtures/schema/finanzplanung-v23.sqlite').copySync(hauptdatei());
      final gesichertAlt = File('test/fixtures/schema/finanzplanung-v21.sqlite')
          .copySync(pfad(standard, 'finanzplanung-vor-update-schema21-2026-11-30.sqlite'));
      final c = container();
      await starte(c);
      final alt = c.read(datenbankProvider);
      await alt.setzeEinstellung(Einstellung.haushaltsform, 'einzeln');
      expect(await alt.select(alt.steuererklaerungen).get(), isNotEmpty);
      final gesichert = c.read(sicherungsdienstProvider).beschreibe(gesichertAlt.path)!;
      expect(gesichert.eignung, Eignung.aelter);

      await lauf(c).stelleWiederHer(gesichert);

      expect(AppDatenbank.standImKopf(hauptdatei()), AppDatenbank.schema);
      final db = c.read(datenbankProvider);
      final nachher = await steuerzeilen(db);
      for (final tabelle in steuertabellen) {
        expect(nachher[tabelle], isEmpty, reason: tabelle);
      }
      for (final MapEntry(key: tabelle, value: spalten) in steuerspalten.entries) {
        expect(nachher[tabelle], isNotEmpty, reason: tabelle);
        for (final zeile in nachher[tabelle]!) {
          expect({for (final s in spalten) s: zeile[s]}, {for (final s in spalten) s: null},
              reason: tabelle);
        }
      }
      expect(await db.einstellung(Einstellung.haushaltsform), '');
      await pruefeEineWohnung(db);
      expect(
        [
          for (final h in await db.select(db.erledigteTermine).get())
            if (h.art == 'steuererklaerung') (h.kennung, h.erledigtAm),
        ],
        [('2025', DateTime.utc(2026, 7, 20))],
      );
      final bericht = c.read(datenbankstartProvider).requireValue.bericht!;
      expect((bericht.von, bericht.nach), (21, AppDatenbank.schema));
    });

    test('nach einer Sicherung im Stand 22 gibt es genau eine Wohnung, zu der alle Zähler und '
        'die Abrechnung gehören', () async {
      File('test/fixtures/schema/finanzplanung-v23.sqlite').copySync(hauptdatei());
      final gesichertAlt = File('test/fixtures/schema/finanzplanung-v22.sqlite')
          .copySync(pfad(standard, 'finanzplanung-vor-update-schema22-2026-11-30.sqlite'));
      final c = container();
      await starte(c);
      final alt = c.read(datenbankProvider);
      await alt.into(alt.objekte).insert(ObjekteCompanion.insert(name: 'Ferienhaus'));
      final gesichert = c.read(sicherungsdienstProvider).beschreibe(gesichertAlt.path)!;
      expect((gesichert.stand, gesichert.eignung), (22, Eignung.aelter));

      await lauf(c).stelleWiederHer(gesichert);

      expect(AppDatenbank.standImKopf(hauptdatei()), 23);
      final db = c.read(datenbankProvider);
      await pruefeEineWohnung(db);
      final zeilen = await wohnungszeilen(db);
      expect(zeilen['nebenkostenpositionen'], hasLength(16));
      final bericht = c.read(datenbankstartProvider).requireValue.bericht!;
      expect((bericht.von, bericht.nach), (22, 23));
      expect(bericht.pruefung!.inOrdnung, isTrue);
      // „Daten prüfen“ kam in diesem Stand noch nicht dran.
      final geprueft = await db.einstellung(Einstellung.datenGeprueftStand);
      expect(int.parse(geprueft), lessThan(23));
      // Die Sicherung selbst bleibt im alten Stand.
      expect(AppDatenbank.standImKopf(gesichertAlt.path), 22);
    });

    test('eine Sicherung aus der nächsten Version lehnt die App ab; erkannt wird sie allein am '
        'Stand im Kopf der Datei', () async {
      final c = container();
      await starte(c);
      final db = c.read(datenbankProvider);
      final sicherung = File('test/fixtures/schema/finanzplanung-v23.sqlite')
          .copySync(pfad(standard, 'finanzplanung-sicherung-2026-11-30-120000.sqlite'));
      final dienst = c.read(sicherungsdienstProvider);
      expect(dienst.beschreibe(sicherung.path)!.eignung, Eignung.passend);
      // Vier Bytes ab Stelle 60 halten den Stand; sonst bleibt die Datei gleich.
      final griff = sicherung.openSync(mode: FileMode.append);
      griff
        ..setPositionSync(60)
        ..writeFromSync([0, 0, 0, AppDatenbank.schema + 1])
        ..closeSync();
      final zuNeu = dienst.beschreibe(sicherung.path)!;
      expect((zuNeu.stand, zuNeu.eignung), (AppDatenbank.schema + 1, Eignung.zuNeu));
      final bytes = File(hauptdatei()).readAsBytesSync();
      final vorher = inhalt(standard);

      await expectLater(
        lauf(c).stelleWiederHer(zuNeu),
        scheitertMit(
          'Diese Sicherung stammt aus einer neueren Version der App und lässt sich mit dieser '
          'Version nicht wiederherstellen.',
        ),
      );

      expect(File(hauptdatei()).readAsBytesSync(), bytes);
      expect(inhalt(standard), vorher);
      expect(identical(c.read(datenbankProvider), db), isTrue);
    });

    test('scheitert das Umstellen einer Sicherung im Stand 22, bleibt die Datenbank Byte für '
        'Byte, wie sie ist', () async {
      File('test/fixtures/schema/finanzplanung-v23.sqlite').copySync(hauptdatei());
      final gesichertAlt = File('test/fixtures/schema/finanzplanung-v22.sqlite')
          .copySync(pfad(standard, 'finanzplanung-vor-update-schema22-2026-11-30.sqlite'));
      final c = container(dienst: _ScheitertBeimZuordnen(uhr: () => jetzt));
      await starte(c);
      final db = c.read(datenbankProvider);
      final gesichert = c.read(sicherungsdienstProvider).beschreibe(gesichertAlt.path)!;
      final bytes = File(hauptdatei()).readAsBytesSync();
      final sicherungsbytes = gesichertAlt.readAsBytesSync();
      final vorher = inhalt(standard);

      await expectLater(
        lauf(c).stelleWiederHer(gesichert),
        scheitertMit(allOf(
          startsWith('Die Sicherung ließ sich nicht auf den Stand dieser Version bringen.'),
          contains('gestört'),
        )),
      );

      expect(File(hauptdatei()).readAsBytesSync(), bytes);
      expect(gesichertAlt.readAsBytesSync(), sicherungsbytes);
      expect(inhalt(standard), vorher);
      expect(identical(c.read(datenbankProvider), db), isTrue);
      expect(await db.select(db.objekte).get(), hasLength(3));
      expect(stand(c).laeuft, isFalse);
    });

    test('ist ein zweiter Ordner gewählt, bleiben er und die Zahl die von heute', () async {
      final c = container();
      final gesichert = (await lauf(c).jetzt())!;
      expect(await lauf(c).setzeZweitordner(zweit), isNull);
      await lauf(c).setzeAnzahl(30);
      final zuletzt =
          await c.read(datenbankProvider).einstellung(Einstellung.sicherungZweitordnerZuletzt);
      expect(zuletzt, isNotEmpty);

      await lauf(c).stelleWiederHer(gesichert);

      final db = c.read(datenbankProvider);
      expect(await db.einstellung(Einstellung.sicherungZweitordner), zweit);
      expect(await db.einstellung(Einstellung.sicherungenAnzahl), '30');
      expect(await db.einstellung(Einstellung.sicherungZweitordnerZuletzt), zuletzt);
      // In der Sicherung selbst steht weiter, was damals galt.
      expect(await einstellungIn(gesichert.pfad, Einstellung.sicherungZweitordner), '');
    });

    test('ohne zweiten Ordner gelten die Einstellungen aus der Sicherung', () async {
      final c = container();
      expect(await lauf(c).setzeZweitordner(zweit), isNull);
      await lauf(c).setzeAnzahl(5);
      final gesichert = (await lauf(c).jetzt())!;
      expect(await lauf(c).setzeZweitordner(null), isNull);
      await lauf(c).setzeAnzahl(20);

      await lauf(c).stelleWiederHer(gesichert);

      final db = c.read(datenbankProvider);
      expect(await db.einstellung(Einstellung.sicherungZweitordner), zweit);
      expect(await db.einstellung(Einstellung.sicherungenAnzahl), '5');
    });

    test('eine ältere Sicherung wird umgestellt, und der Start meldet es', () async {
      final alt = File('test/fixtures/schema/finanzplanung-v14.sqlite')
          .copySync(pfad(standard, 'finanzplanung-vor-update-schema14-2026-11-30.sqlite'));
      datenbankDa();
      final c = container();
      await starte(c);
      final gesichert = c.read(sicherungsdienstProvider).beschreibe(alt.path)!;
      expect(gesichert.eignung, Eignung.aelter);

      await lauf(c).stelleWiederHer(gesichert);

      final ergebnis = c.read(datenbankstartProvider).requireValue;
      final bericht = ergebnis.bericht!;
      expect((bericht.von, bericht.nach), (14, AppDatenbank.schema));
      // Geprüft hat der Start wie nach jedem Update – gegen die Kopie von
      // vorher.
      expect(bericht.pruefung!.verglichen, isTrue);
      expect(bericht.pruefung!.inOrdnung, isTrue);
      expect(c.read(sitzungsbefundProvider).gefunden, isFalse);
      expect(AppDatenbank.standImKopf(ergebnis.kopie!), 14);
      expect(ergebnis.kopie, isNot(alt.path));
      expect(AppDatenbank.standImKopf(hauptdatei()), AppDatenbank.schema);
      // Die Sicherung selbst bleibt im alten Stand.
      expect(AppDatenbank.standImKopf(alt.path), 14);
      final db = c.read(datenbankProvider);
      expect(await db.select(db.zaehler).get(), isNotEmpty);
      expect(mit(standard, 'finanzplanung-vor-wiederherstellung-'), hasLength(1));
    });

    // Eine Sicherung aus der Zeit vor den Konten bekommt beim Umstellen genau
    // das eine Konto; alles, was erst mit den Konten kam, steht leer.
    for (final stand in [14, 19]) {
      test('eine Sicherung mit Stand $stand steht danach bei genau einem Konto, ohne Konto an '
          'den Zeilen, und bei einer Wohnung', () async {
        final alt = File('test/fixtures/schema/finanzplanung-v$stand.sqlite').copySync(
            pfad(standard, 'finanzplanung-vor-update-schema$stand-2026-11-30.sqlite'));
        datenbankDa();
        final c = container();
        await starte(c);
        final gesichert = c.read(sicherungsdienstProvider).beschreibe(alt.path)!;
        expect(gesichert.eignung, Eignung.aelter);

        await lauf(c).stelleWiederHer(gesichert);

        expect(AppDatenbank.standImKopf(hauptdatei()), AppDatenbank.schema);
        final db = c.read(datenbankProvider);
        final konten = await db.select(db.konten).get();
        expect(konten, hasLength(1));
        final konto = konten.single;
        expect(
          (konto.name, konto.art, konto.inhaber, konto.bestand, konto.hauptkonto),
          ('Girokonto', 'Girokonto', 'Gemeinsam', true, true),
        );
        expect((konto.anfangsstand, konto.anfangsstandAm, konto.geschlossenAm),
            (null, null, null));
        expect(await db.select(db.zahlungen).get(), isNotEmpty);
        const neueSpalten = {
          ...steuerspalten,
          'ausgaben': ['zielkonto_id'],
          'vertraege': ['zielkonto_id'],
          'zahlungen': ['konto_id', 'zufluss'],
          'buchungen': ['konto_id', 'gegenkonto_id', 'vorher_typ', 'vorher_kategorie'],
          'vermoegenspositionen': ['konto_id'],
          'jahre': ['kontostand_quelle'],
          'stichworte': ['gegenkonto_id', 'nur_text', 'kein_uebertrag'],
          'importzeilen': ['konto_id', 'gegenkonto_manuell', 'importlauf_id'],
          'termine': ['wiederholen_monate', 'wiederholen_bis', 'notiz'],
          'abrechnungen': ['bezahlt_am', 'ist_betrag'],
        };
        for (final MapEntry(key: tabelle, value: spalten) in neueSpalten.entries) {
          for (final spalte in spalten) {
            final gesetzt = await db
                .customSelect('SELECT COUNT(*) AS n FROM $tabelle WHERE $spalte IS NOT NULL')
                .getSingle();
            expect(gesetzt.read<int>('n'), 0, reason: '$tabelle.$spalte');
          }
        }
        for (final tabelle in [
          'kontoabgleiche',
          'importlaeufe',
          'importverlauf',
          'erledigte_termine',
          ...steuertabellen,
        ]) {
          final zeilen =
              await db.customSelect('SELECT COUNT(*) AS n FROM $tabelle').getSingle();
          expect(zeilen.read<int>('n'), 0, reason: tabelle);
        }
        await pruefeEineWohnung(db);
      });
    }

    test('ein Bericht, der in der Sicherung noch offen stand, wird nicht noch einmal gemeldet',
        () async {
      final vorab = await direkt(planjahr: '2030');
      await vorab.merkeUmstellungsbericht(const Umstellungsbericht(
        von: 14,
        nach: AppDatenbank.schema,
        kopie: 'finanzplanung-vor-update-schema14-2026-12-01.sqlite',
        pruefung: Pruefergebnis(dateiInOrdnung: true, verglichen: true, abweichungen: []),
      ));
      await vorab.close();
      final c = container();
      expect((await starte(c)).requireValue.bericht, isNotNull);
      final gesichert = (await lauf(c).jetzt())!;
      // Inzwischen hat der Nutzer den Bericht gelesen.
      await c.read(datenbankProvider).merkeUmstellungsbericht(null);

      await lauf(c).stelleWiederHer(gesichert);

      expect(c.read(datenbankstartProvider).requireValue.bericht, isNull);
      expect(await c.read(datenbankProvider).umstellungsbericht(), isNull);
    });

    test('von den beiseitegelegten Ständen bleiben die letzten drei', () async {
      final alte = [for (var tag = 1; tag <= 3; tag++) beiseite('2026-12-0$tag-120000')];
      for (final name in alte) {
        lege(standard, name);
      }
      datenbankDa();
      final c = container();
      final gesichert = (await lauf(c).jetzt())!;

      final vorher = (await lauf(c).stelleWiederHer(gesichert))!;

      expect(
        mit(standard, 'finanzplanung-vor-wiederherstellung-'),
        [alte[1], alte[2], vorher.name],
      );
      expect(sicherungen(standard), [gesichert.name]);
    });

    test('eine unbrauchbare Sicherung lässt die App unberührt', () async {
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.planjahr, '2031');
      await starte(c);
      final text = lege(zweit, 'notizen.sqlite');
      final vorher = inhalt(standard);

      await expectLater(
        lauf(c).stelleWiederHer(c.read(sicherungsdienstProvider).beschreibe(text.path)!),
        scheitertMit('Die Datei ist keine Datenbank der App.'),
      );

      // Dieselbe Datenbank, weiter offen.
      expect(identical(c.read(datenbankProvider), db), isTrue);
      expect(await db.einstellung(Einstellung.planjahr), '2031');
      expect(inhalt(standard), vorher);
      final s = stand(c);
      expect((s.laeuft, s.lauf), (false, 0));
      // Danach geht alles weiter wie zuvor.
      expect(await lauf(c).jetzt(), isNotNull);
    });

    test('lässt sich die Datei nicht tauschen, öffnet die App die bisherige wieder', () async {
      final c = container(
        dienst: Sicherungsdienst(uhr: () => jetzt, geduld: const Duration(milliseconds: 250)),
      );
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.planjahr, '2030');
      final gesichert = (await lauf(c).jetzt())!;
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.planjahr, '2031');
      final vorher = inhalt(standard);

      // Eine geöffnete Datei gibt Windows nicht zum Umbenennen frei – so, als
      // liefe die App ein zweites Mal.
      final griff = File(hauptdatei()).openSync();
      try {
        await expectLater(
          lauf(c).stelleWiederHer(gesichert),
          scheitertMit(allOf(
            startsWith('Das Wiederherstellen ist nicht gelungen – die App arbeitet mit den '
                'bisherigen Daten weiter.'),
            contains('ein zweites Mal geöffnet'),
          )),
        );
      } finally {
        griff.closeSync();
      }

      expect(c.read(datenbankstartProvider).hasError, isFalse);
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), '2031');
      expect(inhalt(standard), vorher);
      expect(stand(c).laeuft, isFalse);
    }, testOn: 'windows');

    test('scheitert das Öffnen nach dem Tausch, liegt der Stand von vorher wieder da',
        () async {
      final c = container(dienst: _VerdirbtBeimTausch(uhr: () => jetzt));
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.planjahr, '2030');
      final gesichert = (await lauf(c).jetzt())!;
      await c.read(datenbankProvider).setzeEinstellung(Einstellung.planjahr, '2031');
      final vorher = inhalt(standard);

      await expectLater(
        lauf(c).stelleWiederHer(gesichert),
        scheitertMit(allOf(
          startsWith('Das Wiederherstellen ist nicht gelungen – die App arbeitet mit den '
              'bisherigen Daten weiter.'),
          // Genannt ist der Fehler selbst, nicht seine Verpackung.
          isNot(contains('ProviderException')),
        )),
      );

      expect(c.read(datenbankstartProvider).hasError, isFalse);
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), '2031');
      expect(inhalt(standard), vorher);
      final s = stand(c);
      expect((s.laeuft, s.lauf), (false, 1));
      // Die Sicherung ist noch da und unverändert.
      expect(await einstellungIn(gesichert.pfad, Einstellung.planjahr), '2030');
    });

    for (final (wann, vonAnfangAn) in [('beim Tausch', true), ('beim Zurücknehmen', false)]) {
      test('kommt $wann auch die bisherige Datenbank nicht an ihren Platz zurück, nennt der '
          'Fehler, wo sie liegt', () async {
        final c = container(
          dienst: _SperrtDenNamen(uhr: () => jetzt, vonAnfangAn: vonAnfangAn),
        );
        await c.read(datenbankProvider).setzeEinstellung(Einstellung.planjahr, '2030');
        final gesichert = (await lauf(c).jetzt())!;
        await c.read(datenbankProvider).setzeEinstellung(Einstellung.planjahr, '2031');
        jetzt = DateTime(2026, 12, 5, 18, 0, 7);
        final name = beiseite('2026-12-05-180007');

        await expectLater(
          lauf(c).stelleWiederHer(gesichert),
          scheitertMit(allOf(
            startsWith('Das Wiederherstellen ist nicht gelungen, und der Stand von vorher ließ '
                'sich nicht zurücklegen. Er liegt im Datenordner als $name.'),
            contains('Zugriff verweigert'),
          )),
        );

        // Verloren ist nichts: Der Stand von eben liegt unter dem genannten
        // Namen, und die Sicherung ist unberührt.
        expect(await einstellungIn(pfad(standard, name), Einstellung.planjahr), '2031');
        expect(await einstellungIn(gesichert.pfad, Einstellung.planjahr), '2030');
        final s = stand(c);
        // Wer die Sicherungen auflistet, lädt neu und findet ihn dort.
        expect((s.laeuft, s.lauf), (false, 2));
        final liste = await c.read(sicherungsdienstProvider).liste(standard);
        expect(liste.first.name, name);
        expect(liste.first.art, Dateiart.vorWiederherstellung);
        expect(liste.first.eignung, Eignung.passend);
        // Die App legt an der leeren Stelle keine neue Datenbank an: Der
        // Start zeigt, dass sie fehlt, und bietet die Sicherungen an.
        final start = await starte(c);
        expect(start.hasError, isTrue);
        final ort = (start.error! as Startfehler).ort;
        expect((ort.fehlt, ort.sicherungen), (true, true));
        expect(File(hauptdatei()).existsSync(), isFalse);
      });
    }

    test('fehlt die Datenbank neben den Sicherungen, holt die App sie ohne geöffnete Datenbank '
        'zurück', () async {
      final vorab = await direkt(planjahr: '2030');
      final gesichert = (await Sicherungsdienst(uhr: () => jetzt).sichere(vorab))!;
      await vorab.close();
      File(hauptdatei()).deleteSync();
      final c = container();

      final start = await starte(c);
      expect(start.hasError, isTrue);
      expect((start.error! as Startfehler).ort.fehlt, isTrue);
      // Es ist keine leere Datenbank entstanden.
      expect(inhalt(standard), [gesichert.name]);

      final vorher = await lauf(c).stelleWiederHer(gesichert);

      expect(vorher, isNull);
      expect(c.read(datenbankstartProvider).hasError, isFalse);
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), '2030');
      expect(inhalt(standard), [gesichert.name, datenbankdatei]);
    });

    test('ist der Platz der vorbereiteten Kopie versperrt, arbeitet die App mit den bisherigen '
        'Daten weiter', () async {
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.planjahr, '2030');
      final gesichert = (await lauf(c).jetzt())!;
      await db.setzeEinstellung(Einstellung.planjahr, '2031');
      // Ein Ordner dort, wo die Kopie der Sicherung entstehen soll.
      final sperre = Directory('${hauptdatei()}.$pid.teil')..createSync();
      final vorher = inhalt(standard);

      await expectLater(
        lauf(c).stelleWiederHer(gesichert),
        scheitertMit(startsWith('Die Sicherung ließ sich nicht lesen')),
      );

      // Dieselbe Datenbank, weiter offen.
      expect(identical(c.read(datenbankProvider), db), isTrue);
      expect(await db.einstellung(Einstellung.planjahr), '2031');
      expect(inhalt(standard), vorher);
      expect(stand(c).laeuft, isFalse);

      // Ist der Platz wieder frei, gelingt es.
      sperre.deleteSync();
      await lauf(c).stelleWiederHer(gesichert);
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), '2030');
    });

    test('auch ein unerwarteter Fehler kommt als Fehler für den Nutzer an', () async {
      final c = container();
      final gesichert = (await lauf(c).jetzt())!;
      final vorher = inhalt(standard);
      // Die Datenbank ist zu, ohne dass die App davon weiß.
      await c.read(datenbankProvider).close();

      await expectLater(
        lauf(c).stelleWiederHer(gesichert),
        scheitertMit(startsWith('Das Wiederherstellen ist nicht gelungen – an den Daten hat sich '
            'nichts geändert.')),
      );

      expect(inhalt(standard), vorher);
      expect(stand(c).laeuft, isFalse);
    });

    test('auch ohne geöffnete Datenbank lässt sich ein Stand zurückholen', () async {
      final vorab = await direkt(planjahr: '2030');
      final gesichert = (await Sicherungsdienst(uhr: () => jetzt).sichere(vorab))!;
      await vorab.close();
      File(hauptdatei()).writeAsStringSync('Das ist keine Datenbank.');
      final c = container();
      expect((await starte(c)).hasError, isTrue);

      // Auflisten geht ohne Datenbank.
      final liste = await c.read(sicherungsdienstProvider).liste(standard);
      expect([for (final s in liste) s.name], [gesichert.name]);
      // Was sich nicht zurückholen lässt, ändert nichts.
      final text = lege(zweit, 'notizen.sqlite');
      await expectLater(
        lauf(c).stelleWiederHer(c.read(sicherungsdienstProvider).beschreibe(text.path)!),
        scheitertMit('Die Datei ist keine Datenbank der App.'),
      );
      expect(inhalt(standard), [gesichert.name, datenbankdatei]);
      expect(c.read(datenbankstartProvider).hasError, isTrue);

      jetzt = DateTime(2026, 12, 5, 18, 0, 7);
      final vorher = (await lauf(c).stelleWiederHer(liste.single))!;

      final start = c.read(datenbankstartProvider);
      expect(start.hasError, isFalse);
      expect(start.requireValue.bericht, isNull);
      expect(await c.read(datenbankProvider).einstellung(Einstellung.planjahr), '2030');
      // Auch die Datei, die sich nicht öffnen ließ, ist nicht gelöscht.
      expect(vorher.name, beiseite('2026-12-05-180007'));
      expect(vorher.eignung, Eignung.unlesbar);
      expect(File(vorher.pfad).readAsStringSync(), 'Das ist keine Datenbank.');
      expect(inhalt(standard), [gesichert.name, vorher.name, datenbankdatei]);
    });

    test('eine beschädigte Datenbank ersetzt der Stand aus einer Sicherung', () async {
      final vorab = await direkt(planjahr: '2030');
      final gesichert = (await Sicherungsdienst(uhr: () => jetzt).sichere(vorab))!;
      await vorab.close();
      await zerstoere(hauptdatei(), 'termine');
      jetzt = DateTime(2026, 12, 6, 8);
      final c = container();
      await lauf(c).beimStart();
      expect(stand(c).beschaedigt, isTrue);
      expect(sicherungen(standard), [gesichert.name]);

      final vorher = (await lauf(c).stelleWiederHer(gesichert))!;

      expect(stand(c).beschaedigt, isFalse);
      final db = c.read(datenbankProvider);
      expect(await db.unbeschaedigt(), isTrue);
      expect(await db.einstellung(Einstellung.planjahr), '2030');
      // Der beschädigte Stand liegt weiter da.
      expect(vorher.name, beiseite('2026-12-06-080000'));
      // Und der tägliche Lauf sichert wieder.
      await lauf(c).beimStart();
      expect(sicherungen(standard), [gesichert.name, sicherung('2026-12-06-080000')]);
    });

    test('auch wenn die Uhr hinter älteren Ständen steht, bleibt der Stand von eben liegen',
        () async {
      // Dem Namen nach ist der Stand von eben der älteste der vier.
      final spaetere = [for (var tag = 10; tag <= 12; tag++) beiseite('2026-12-$tag-120000')];
      for (final name in spaetere) {
        lege(standard, name);
      }
      datenbankDa();
      final c = container();
      final db = c.read(datenbankProvider);
      await db.setzeEinstellung(Einstellung.planjahr, '2030');
      final gesichert = (await lauf(c).jetzt())!;
      await db.setzeEinstellung(Einstellung.planjahr, '2031');
      jetzt = DateTime(2026, 12, 5, 18, 0, 7);

      final vorher = await lauf(c).stelleWiederHer(gesichert);

      expect(vorher?.name, beiseite('2026-12-05-180007'));
      expect(
        mit(standard, 'finanzplanung-vor-wiederherstellung-'),
        [vorher!.name, ...spaetere],
      );
      expect(await einstellungIn(vorher.pfad, Einstellung.planjahr), '2031');

      // Auch der nächste Tageslauf, eine kleinere Zahl und ein weiterer Start
      // in derselben Sitzung lassen ihn liegen.
      jetzt = DateTime(2026, 12, 6, 8);
      await lauf(c).beimStart();
      expect(sicherungen(standard), [gesichert.name, sicherung('2026-12-06-080000')]);
      await lauf(c).setzeAnzahl(1);
      c
        ..invalidate(datenbankProvider)
        ..invalidate(datenbankstartProvider);
      expect((await starte(c)).hasError, isFalse);
      expect(
        mit(standard, 'finanzplanung-vor-wiederherstellung-'),
        [vorher.name, ...spaetere],
      );
      expect(await einstellungIn(vorher.pfad, Einstellung.planjahr), '2031');
    });
  });
}
