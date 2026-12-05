import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:flutter_test/flutter_test.dart';

/// Antwort von GitHub auf `/releases/latest`, auf das Nötige gekürzt.
Map<String, Object?> githubAntwort({
  String tag = 'v1.1.0',
  bool entwurf = false,
  bool vorab = false,
  List<Map<String, Object?>>? anhaenge,
}) =>
    {
      'tag_name': tag,
      'name': 'Finanzplanung 1.1.0',
      'draft': entwurf,
      'prerelease': vorab,
      'html_url': 'https://github.com/pabsmk/finanzplanung/releases/tag/$tag',
      'published_at': '2027-01-12T10:30:00Z',
      'body': '## Was ist neu\r\n\r\n- Zahlungen lassen sich **ändern** und löschen\r\n'
          '- Siehe [Hilfe](https://example.org/hilfe)\r\n\r\n\r\nDanke fürs Testen!\r\n',
      'assets': anhaenge ??
          [
            {
              'name': 'Quelltext.zip',
              'size': 1,
              'browser_download_url': 'https://github.com/pabsmk/finanzplanung/x.zip',
            },
            {
              'name': 'Finanzplanung-Setup-1.1.0.exe',
              'size': 23907532,
              'digest': 'sha256:${'AB' * 32}',
              'browser_download_url': 'https://github.com/pabsmk/finanzplanung/releases/'
                  'download/v1.1.0/Finanzplanung-Setup-1.1.0.exe',
            },
          ],
    };

void main() {
  group('Versionsnummer', () {
    test('liest die üblichen Schreibweisen', () {
      expect(Versionsnummer.lies('1.2.3'), const Versionsnummer(1, 2, 3));
      expect(Versionsnummer.lies('v1.2.3'), const Versionsnummer(1, 2, 3));
      expect(Versionsnummer.lies(' V2.0 '), const Versionsnummer(2));
      expect(Versionsnummer.lies('1.2.3+45'), const Versionsnummer(1, 2, 3));
      expect('${Versionsnummer.lies('3')}', '3.0.0');
    });

    test('lehnt Vorabversionen und anderes ab', () {
      for (final text in ['', 'neu', '1.2.3-beta', '1.2.3.4', 'v', '1..2', '-1.0.0']) {
        expect(Versionsnummer.lies(text), isNull, reason: text);
      }
    });

    test('vergleicht nach Zahlen, nicht nach Zeichen', () {
      Versionsnummer v(String text) => Versionsnummer.lies(text)!;
      expect(v('1.10.0') > v('1.9.9'), isTrue);
      expect(v('2.0.0') > v('1.99.99'), isTrue);
      expect(v('1.0.1') > v('1.0.0'), isTrue);
      expect(v('1.0.0') > v('1.0.0'), isFalse);
      expect(v('1.0') == v('1.0.0'), isTrue);
      expect([v('1.2.0'), v('1.0.5'), v('1.10.0')]..sort(), [v('1.0.5'), v('1.2.0'), v('1.10.0')]);
    });
  });

  group('Veröffentlichung von GitHub', () {
    test('Version, Seite, Tag und Installationsprogramm', () {
      final v = Veroeffentlichung.ausGithub(githubAntwort())!;
      expect(v.version, const Versionsnummer(1, 1));
      expect('${v.seite}', 'https://github.com/pabsmk/finanzplanung/releases/tag/v1.1.0');
      expect(v.veroeffentlicht!.toUtc(), DateTime.utc(2027, 1, 12, 10, 30));
      final installer = v.installer!;
      expect(installer.name, 'Finanzplanung-Setup-1.1.0.exe');
      expect(installer.groesse, 23907532);
      expect(installer.sha256, 'ab' * 32);
      expect(installer.adresse.path, endsWith('/v1.1.0/Finanzplanung-Setup-1.1.0.exe'));
    });

    test('die Hinweise werden schlichter Text', () {
      expect(
        Veroeffentlichung.ausGithub(githubAntwort())!.hinweise,
        'Was ist neu\n\n• Zahlungen lassen sich ändern und löschen\n• Siehe Hilfe\n\n'
        'Danke fürs Testen!',
      );
      expect(hinweistext(''), '');
      expect(hinweistext('  * eingerückt\n`code`'), '  • eingerückt\ncode');
    });

    test('Entwürfe, Vorabversionen und unlesbare Versionen zählen nicht', () {
      expect(Veroeffentlichung.ausGithub(githubAntwort(entwurf: true)), isNull);
      expect(Veroeffentlichung.ausGithub(githubAntwort(vorab: true)), isNull);
      expect(Veroeffentlichung.ausGithub(githubAntwort(tag: 'v1.1.0-rc1')), isNull);
      expect(Veroeffentlichung.ausGithub(const {}), isNull);
    });

    test('ohne passenden Anhang gibt es kein Installationsprogramm', () {
      expect(Veroeffentlichung.ausGithub(githubAntwort(anhaenge: const []))!.installer, isNull);
      Veroeffentlichung mit(String name) => Veroeffentlichung.ausGithub(githubAntwort(anhaenge: [
            {'name': name, 'size': 5, 'browser_download_url': 'https://github.com/x/$name'},
          ]))!;
      // Der Name wird zum Dateinamen – Pfade und fremde Programme scheiden aus.
      expect(mit(r'..\Finanzplanung-Setup-1.1.0.exe').installer, isNull);
      expect(mit('Finanzplanung-Setup-1.1.0.exe.txt').installer, isNull);
      expect(mit('Anderes-Setup.exe').installer, isNull);
      expect(mit('Finanzplanung-Setup-1.1.0.exe').installer, isNotNull);
    });

    test('ohne Prüfsumme bleibt sie leer', () {
      final v = Veroeffentlichung.ausGithub(githubAntwort(anhaenge: [
        {
          'name': 'Finanzplanung-Setup-1.1.0.exe',
          'size': 5,
          'digest': 'md5:abc',
          'browser_download_url': 'https://github.com/x/y.exe',
        },
      ]))!;
      expect(v.installer!.sha256, isNull);
    });

    test('lässt sich merken und wieder lesen', () {
      final v = Veroeffentlichung.ausGithub(githubAntwort())!;
      final gelesen = Veroeffentlichung.ausJson(v.alsJson())!;
      expect(gelesen.version, v.version);
      expect(gelesen.seite, v.seite);
      expect(gelesen.hinweise, v.hinweise);
      expect(gelesen.veroeffentlicht, v.veroeffentlicht);
      expect(gelesen.installer!.name, v.installer!.name);
      expect(gelesen.installer!.adresse, v.installer!.adresse);
      expect(gelesen.installer!.groesse, v.installer!.groesse);
      expect(gelesen.installer!.sha256, v.installer!.sha256);
      expect(Veroeffentlichung.ausJson('kaputt'), isNull);
      expect(Veroeffentlichung.ausJson(const {'version': 'x'}), isNull);
    });
  });
}
