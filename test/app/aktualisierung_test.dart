import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/app/version.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../domain/aktualisierung_test.dart' show githubAntwort;

/// Update-Dienst ohne Netz: liefert [angebot] oder scheitert mit [fehler].
class _Dienst extends Aktualisierungsdienst {
  Veroeffentlichung? angebot;
  Aktualisierungsfehler? fehler;
  int suchen = 0;

  @override
  Future<Veroeffentlichung?> neueste() async {
    suchen++;
    if (fehler != null) throw fehler!;
    return angebot;
  }
}

Veroeffentlichung _version(String tag) => Veroeffentlichung.ausGithub(githubAntwort(tag: tag))!;

void main() {
  test('die Version der App steht auch in der pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final zeile = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(pubspec)!.group(1)!;
    expect(zeile.split('+').first, appVersion);
    expect(Versionsnummer.lies(appVersion), isNotNull);
  });

  test('nur Anhänge des eigenen Projekts auf GitHub gelten', () {
    bool erlaubt(String adresse) => Aktualisierungsdienst.vonGithub(Uri.parse(adresse));
    const pfad = 'pabsmk/finanzplanung/releases/download/v1.1.0/Finanzplanung-Setup-1.1.0.exe';
    expect(erlaubt('https://github.com/$pfad'), isTrue);
    expect(erlaubt('http://github.com/$pfad'), isFalse);
    expect(erlaubt('https://github.com.example.org/$pfad'), isFalse);
    expect(erlaubt('https://github.com/anderer/finanzplanung/releases/download/v1/x.exe'), isFalse);
    expect(erlaubt('https://example.org/$pfad'), isFalse);
    expect(
      '${Aktualisierungsdienst.githubAbfrage}',
      'https://api.github.com/repos/pabsmk/finanzplanung/releases/latest',
    );
  });

  group('gegen einen Server', () {
    late HttpServer server;
    late Directory ablage;
    late List<int> programm;

    /// Was der Server auf die Frage nach der neuesten Version antwortet.
    late void Function(HttpResponse antwort) neueste;

    /// Was er als Installationsprogramm ausliefert.
    late List<int> ausgeliefert;
    final kopfzeilen = <String?>[];

    Uri adresse(String pfad) => Uri.parse('http://${server.address.host}:${server.port}$pfad');

    Aktualisierungsdienst dienst({bool Function(Uri)? erlaubt}) => Aktualisierungsdienst(
          abfrage: adresse('/neueste'),
          erlaubt: erlaubt ?? (uri) => uri.port == server.port,
          ablage: () async => ablage.path,
        );

    Installerdatei installer({String? sha, int? groesse}) => Installerdatei(
          name: 'Finanzplanung-Setup-1.1.0.exe',
          adresse: adresse('/Finanzplanung-Setup-1.1.0.exe'),
          groesse: groesse ?? programm.length,
          sha256: sha,
        );

    setUp(() async {
      // Ein „Installationsprogramm“ aus 300 000 Bytes – genug für mehrere Blöcke.
      programm = List.generate(300000, (i) => (i * 31) % 251);
      ausgeliefert = programm;
      kopfzeilen.clear();
      ablage = await Directory.systemTemp.createTemp('finanzplanung-update-test');
      neueste = (antwort) => antwort
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(githubAntwort()));
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((anfrage) async {
        kopfzeilen.add(anfrage.headers.value(HttpHeaders.userAgentHeader));
        final antwort = anfrage.response;
        if (anfrage.uri.path == '/neueste') {
          neueste(antwort);
        } else if (anfrage.uri.path.endsWith('.exe')) {
          antwort.add(ausgeliefert);
        } else {
          antwort.statusCode = HttpStatus.notFound;
        }
        await antwort.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      if (ablage.existsSync()) ablage.deleteSync(recursive: true);
    });

    test('die neueste Veröffentlichung kommt an', () async {
      final v = await dienst().neueste();
      expect(v!.version, const Versionsnummer(1, 1));
      expect(v.installer!.name, 'Finanzplanung-Setup-1.1.0.exe');
      // Die Anfrage nennt nur Namen und Version der App.
      expect(kopfzeilen.single, 'Finanzplanung/$appVersion');
    });

    test('ohne Veröffentlichung gibt es nichts Neues', () async {
      neueste = (antwort) => antwort.statusCode = HttpStatus.notFound;
      expect(await dienst().neueste(), isNull);
    });

    test('Fehler des Servers werden zur Meldung für den Nutzer', () async {
      neueste = (antwort) => antwort.statusCode = HttpStatus.internalServerError;
      await expectLater(
        dienst().neueste(),
        throwsA(isA<Aktualisierungsfehler>().having((f) => f.meldung, 'meldung', contains('500'))),
      );
      neueste = (antwort) => antwort.statusCode = HttpStatus.forbidden;
      await expectLater(
        dienst().neueste(),
        throwsA(isA<Aktualisierungsfehler>()
            .having((f) => f.meldung, 'meldung', contains('später'))),
      );
      neueste = (antwort) => antwort.write('<html>kein JSON</html>');
      await expectLater(
        dienst().neueste(),
        throwsA(isA<Aktualisierungsfehler>()
            .having((f) => f.meldung, 'meldung', contains('nicht lesbar'))),
      );
    });

    test('ohne Verbindung scheitert die Suche mit einer Meldung', () async {
      final ohneServer = Aktualisierungsdienst(
        // Auf diesem Anschluss lauscht niemand mehr.
        abfrage: adresse('/neueste'),
        ablage: () async => ablage.path,
      );
      await server.close(force: true);
      await expectLater(
        ohneServer.neueste(),
        throwsA(isA<Aktualisierungsfehler>()
            .having((f) => f.meldung, 'meldung', contains('nicht erreichbar'))),
      );
    });

    test('das geprüfte Installationsprogramm liegt in der Ablage', () async {
      // Reste eines früheren Versuchs verschwinden.
      File('${ablage.path}/Finanzplanung-Setup-1.0.5.exe').writeAsStringSync('alt');
      final schritte = <int>[];
      final datei = await dienst().lade(
        installer(sha: '${sha256.convert(programm)}'.toUpperCase()),
        fortschritt: (geladen, gesamt) {
          expect(gesamt, programm.length);
          schritte.add(geladen);
        },
      );
      expect(datei.path, endsWith('Finanzplanung-Setup-1.1.0.exe'));
      expect(datei.readAsBytesSync(), programm);
      expect(schritte.last, programm.length);
      expect(schritte, orderedEquals([...schritte]..sort()));
      expect(ablage.listSync().map((e) => e.uri.pathSegments.last), [
        'Finanzplanung-Setup-1.1.0.exe',
      ]);
    });

    Future<void> scheitert(Future<File> lauf, String meldung) async {
      await expectLater(
        lauf,
        throwsA(isA<Aktualisierungsfehler>()
            .having((f) => f.meldung, 'meldung', contains(meldung))),
      );
      // Nichts Ungeprüftes bleibt liegen.
      expect(ablage.listSync(), isEmpty);
    }

    test('eine falsche Prüfsumme wird nicht gestartet', () async {
      await scheitert(dienst().lade(installer(sha: 'ab' * 32)), 'Prüfsumme');
    });

    test('eine veränderte Datei fällt auf', () async {
      final echt = '${sha256.convert(programm)}';
      ausgeliefert = [...programm]..[1000] ^= 1;
      await scheitert(dienst().lade(installer(sha: echt)), 'Prüfsumme');
      ausgeliefert = programm.sublist(0, 1000);
      await scheitert(dienst().lade(installer(sha: echt)), 'nicht so groß');
      ausgeliefert = [...programm, ...programm];
      await scheitert(dienst().lade(installer(sha: echt)), 'nicht so groß');
    });

    test('ohne Prüfsumme und von fremden Adressen lädt die App nichts', () async {
      await scheitert(dienst().lade(installer()), 'keine Prüfsumme');
      final echt = '${sha256.convert(programm)}';
      await scheitert(
        dienst(erlaubt: Aktualisierungsdienst.vonGithub).lade(installer(sha: echt)),
        'nicht aus dem Projekt',
      );
      expect(kopfzeilen, isEmpty);
    });

    test('ein fehlendes Installationsprogramm wird gemeldet', () async {
      final fehlt = Installerdatei(
        name: 'Finanzplanung-Setup-1.1.0.exe',
        adresse: adresse('/gibt-es-nicht'),
        groesse: 5,
        sha256: 'ab' * 32,
      );
      await scheitert(dienst().lade(fehlt), '404');
    });

    test('das Herunterladen lässt sich abbrechen', () async {
      final abbruch = Abbruch();
      await expectLater(
        dienst().lade(
          installer(sha: '${sha256.convert(programm)}'),
          abbruch: abbruch,
          fortschritt: (_, _) => abbruch.gewuenscht = true,
        ),
        throwsA(isA<Aktualisierungsabbruch>()),
      );
      expect(ablage.listSync(), isEmpty);
    });
  });

  group('der Merker', () {
    late Directory ordner;

    setUp(() async => ordner = await Directory.systemTemp.createTemp('finanzplanung-merker'));
    tearDown(() => ordner.deleteSync(recursive: true));

    test('steht als Datei im Standardordner', () async {
      final ablage = Dateiablage(() async => '${ordner.path}/noch/nicht/da');
      expect((await ablage.lies()).automatisch, isTrue);
      expect((await ablage.lies()).geprueft, isNull);

      await ablage.schreibe(Updatemerker(
        automatisch: false,
        geprueft: DateTime(2026, 12, 3, 8),
        gefunden: _version('v1.1.0'),
      ));
      final gelesen = await ablage.lies();
      expect(gelesen.automatisch, isFalse);
      expect(gelesen.geprueft, DateTime(2026, 12, 3, 8));
      expect(gelesen.gefunden!.version, const Versionsnummer(1, 1));
      expect(File('${ordner.path}/noch/nicht/da/${Dateiablage.dateiname}').existsSync(), isTrue);
    });

    test('eine unlesbare Datei hält die App nicht auf', () async {
      File('${ordner.path}/${Dateiablage.dateiname}').writeAsStringSync('{kaputt');
      final merker = await Dateiablage(() async => ordner.path).lies();
      expect(merker.automatisch, isTrue);
      expect(merker.gefunden, isNull);
    });
  });

  group('die Suche nach Updates', () {
    late _Dienst dienst;
    late Speicherablage ablage;
    var jetzt = DateTime(2026, 12, 3, 8);

    ProviderContainer app({String version = '1.0.0'}) {
      final container = ProviderContainer(overrides: [
        aktualisierungsdienstProvider.overrideWithValue(dienst),
        updateablageProvider.overrideWithValue(ablage),
        uhrProvider.overrideWithValue(() => jetzt),
        installierteVersionProvider.overrideWithValue(Versionsnummer.lies(version)!),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    setUp(() {
      dienst = _Dienst();
      ablage = Speicherablage();
      jetzt = DateTime(2026, 12, 3, 8);
    });

    test('beim ersten Start fragt die App nach und merkt sich das Ergebnis', () async {
      dienst.angebot = _version('v1.0.0');
      final container = app();
      expect(container.read(updatepruefungProvider).lage, Updatelage.unbekannt);
      await container.read(updatepruefungProvider.notifier).beimStart();

      final stand = container.read(updatepruefungProvider);
      expect(stand.lage, Updatelage.aktuell);
      expect(stand.neu, isNull);
      expect(stand.geprueft, jetzt);
      expect(dienst.suchen, 1);
      expect(ablage.merker.geprueft, jetzt);
    });

    test('am selben Tag fragt sie nicht noch einmal, am nächsten schon', () async {
      ablage.merker = Updatemerker(geprueft: DateTime(2026, 12, 3, 0, 5));
      await app().read(updatepruefungProvider.notifier).beimStart();
      expect(dienst.suchen, 0);

      jetzt = DateTime(2026, 12, 4, 0, 1);
      final morgen = app();
      await morgen.read(updatepruefungProvider.notifier).beimStart();
      expect(dienst.suchen, 1);
      expect(morgen.read(updatepruefungProvider).geprueft, jetzt);
    });

    test('ausgeschaltet fragt sie beim Start nie – auf Wunsch aber schon', () async {
      ablage.merker = const Updatemerker(automatisch: false);
      dienst.angebot = _version('v1.2.0');
      final container = app();
      final pruefung = container.read(updatepruefungProvider.notifier);
      await pruefung.beimStart();
      expect(dienst.suchen, 0);
      expect(container.read(updatepruefungProvider).automatisch, isFalse);
      expect(container.read(updatepruefungProvider).lage, Updatelage.unbekannt);

      await pruefung.suche();
      final stand = container.read(updatepruefungProvider);
      expect(stand.lage, Updatelage.verfuegbar);
      expect(stand.neu!.version, const Versionsnummer(1, 2));
      expect(stand.automatisch, isFalse);
      expect(ablage.merker.automatisch, isFalse);
    });

    test('eine neuere Version bleibt gemerkt, bis sie installiert ist', () async {
      ablage.merker = Updatemerker(geprueft: jetzt, gefunden: _version('v1.1.0'));
      final alt = app();
      await alt.read(updatepruefungProvider.notifier).beimStart();
      expect(alt.read(updatepruefungProvider).lage, Updatelage.verfuegbar);
      expect(alt.read(updatepruefungProvider).verfuegbar, isTrue);
      expect(dienst.suchen, 0);

      final neu = app(version: '1.1.0');
      await neu.read(updatepruefungProvider.notifier).beimStart();
      expect(neu.read(updatepruefungProvider).lage, Updatelage.aktuell);
      expect(neu.read(updatepruefungProvider).neu, isNull);
    });

    test('scheitert die Suche beim Start, bleibt der alte Stand stehen', () async {
      ablage.merker = Updatemerker(
        geprueft: DateTime(2026, 11, 30, 9),
        gefunden: _version('v1.1.0'),
      );
      dienst.fehler = const Aktualisierungsfehler('GitHub ist nicht erreichbar.');
      final container = app();
      await container.read(updatepruefungProvider.notifier).beimStart();
      final stand = container.read(updatepruefungProvider);
      expect(dienst.suchen, 1);
      expect(stand.lage, Updatelage.verfuegbar);
      expect(stand.fehler, isNull);
      expect(stand.geprueft, DateTime(2026, 11, 30, 9));
      expect(ablage.merker.geprueft, DateTime(2026, 11, 30, 9));
    });

    test('scheitert die Suche von Hand, sagt die App warum', () async {
      dienst.fehler = const Aktualisierungsfehler('GitHub ist nicht erreichbar.');
      final container = app();
      final pruefung = container.read(updatepruefungProvider.notifier);
      await pruefung.suche();
      expect(container.read(updatepruefungProvider).lage, Updatelage.fehler);
      expect(container.read(updatepruefungProvider).fehler, 'GitHub ist nicht erreichbar.');
      expect(ablage.merker.geprueft, isNull);

      dienst
        ..fehler = null
        ..angebot = null;
      await pruefung.suche();
      expect(container.read(updatepruefungProvider).lage, Updatelage.aktuell);
      expect(container.read(updatepruefungProvider).fehler, isNull);
    });

    test('der Schalter für die Suche beim Start wird gemerkt', () async {
      final container = app();
      final pruefung = container.read(updatepruefungProvider.notifier);
      await pruefung.setzeAutomatisch(false);
      expect(container.read(updatepruefungProvider).automatisch, isFalse);
      expect(ablage.merker.automatisch, isFalse);
      await pruefung.setzeAutomatisch(true);
      expect(ablage.merker.automatisch, isTrue);
    });
  });
}
