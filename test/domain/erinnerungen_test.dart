import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Stichtag der Finanzmappe, morgens vor der Uhrzeit der Erinnerung.
  final stichtag = DateTime.utc(2026, 12, 3);
  final jetzt = DateTime(2026, 12, 3, 8);

  Terminliste liste(List<Termineintrag> eintraege) =>
      berechneTermine(stichtag: stichtag, horizontMonate: 24, eintraege: eintraege);

  Termineintrag eigener(int tag, String name, {int monat = 12, int jahr = 2026}) =>
      Termineintrag.eigener(
        id: tag,
        datum: DateTime.utc(jahr, monat, tag),
        termin: name,
        bereich: 'Mobilität',
      );

  List<Erinnerung> plan(
    List<Termineintrag> eintraege, {
    int vorlauf = 7,
    int stunde = 9,
    DateTime? um,
  }) =>
      planeErinnerungen(
        termine: liste(eintraege).termine,
        jetzt: um ?? jetzt,
        vorlaufTage: vorlauf,
        stunde: stunde,
      );

  group('planeErinnerungen', () {
    test('ein Termin bekommt eine Erinnerung vorab und eine am Tag selbst', () {
      final erinnerungen = plan([eigener(20, 'Hauptuntersuchung (TÜV) Auto')]);

      expect(
        [for (final e in erinnerungen) e.zeitpunkt],
        [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 20, 9)],
      );
      expect(erinnerungen[0].titel, 'Hauptuntersuchung (TÜV) Auto');
      expect(erinnerungen[0].text, 'In 7 Tagen fällig (20.12.2026) · Mobilität');
      expect(erinnerungen[1].titel, 'Hauptuntersuchung (TÜV) Auto');
      expect(erinnerungen[1].text, 'Heute fällig · Mobilität');
    });

    test('ohne Vorlauf erinnert die App nur am Tag selbst', () {
      final erinnerungen = plan([eigener(20, 'TÜV')], vorlauf: 0);

      expect([for (final e in erinnerungen) e.zeitpunkt], [DateTime(2026, 12, 20, 9)]);
    });

    test('ein Tag Vorlauf heißt „morgen“', () {
      final erinnerungen = plan([eigener(20, 'TÜV')], vorlauf: 1);

      expect(erinnerungen.first.zeitpunkt, DateTime(2026, 12, 19, 9));
      expect(erinnerungen.first.text, 'Morgen fällig (20.12.2026) · Mobilität');
    });

    test('die Uhrzeit gilt für beide Erinnerungen', () {
      final erinnerungen = plan([eigener(20, 'TÜV')], stunde: 19);

      expect(
        [for (final e in erinnerungen) e.zeitpunkt],
        [DateTime(2026, 12, 13, 19), DateTime(2026, 12, 20, 19)],
      );
    });

    test('was nicht mehr in der Zukunft liegt, entfällt', () {
      final eintraege = [
        eigener(14, 'Nebenkosten', monat: 11), // überfällig
        eigener(3, 'Heute fällig'),
        eigener(8, 'In fünf Tagen'), // der Vorlauf hat schon begonnen
      ];

      // Um 8 Uhr steht die Erinnerung für heute noch aus …
      expect(
        [for (final e in plan(eintraege)) (e.zeitpunkt, e.titel)],
        [(DateTime(2026, 12, 3, 9), 'Heute fällig'), (DateTime(2026, 12, 8, 9), 'In fünf Tagen')],
      );
      // … um 9 Uhr ist ihre Zeit erreicht, danach entfällt sie.
      for (final um in [DateTime(2026, 12, 3, 9), DateTime(2026, 12, 3, 10)]) {
        expect(
          [for (final e in plan(eintraege, um: um)) e.titel],
          ['In fünf Tagen'],
        );
      }
    });

    test('Termine am selben Tag stehen in einer Erinnerung', () {
      final erinnerungen = plan([
        const Termineintrag.kuendigungsfrist(
          vertrag: 'Internet & Festnetz',
          aktiv: true,
          kuendigenBis: null,
        ),
        Termineintrag.kuendigungsfrist(
          vertrag: 'Internet & Festnetz',
          aktiv: true,
          kuendigenBis: DateTime.utc(2026, 12, 31),
        ),
        Termineintrag.kuendigungsfrist(
          vertrag: 'Streaming-Abo',
          aktiv: true,
          kuendigenBis: DateTime.utc(2026, 12, 31),
        ),
        eigener(31, 'Zählerstände zum Jahresende ablesen'),
      ]);

      expect(erinnerungen, hasLength(2));
      expect(erinnerungen[0].zeitpunkt, DateTime(2026, 12, 24, 9));
      expect(erinnerungen[0].titel, '3 Termine in 7 Tagen fällig');
      // Unter dem Titel ist Platz für zwei Zeilen.
      expect(erinnerungen[0].zeilen, ['Kündigungsfrist: Internet & Festnetz', 'und 2 weitere']);
      expect(erinnerungen[1].titel, '3 Termine heute fällig');
    });

    test('fällt Vorlauf auf Fälligkeit, steht das Fällige zuerst', () {
      final erinnerungen = plan([
        eigener(27, 'Sparplan prüfen'),
        eigener(20, 'TÜV'),
      ]);

      final gemischt = erinnerungen.firstWhere((e) => e.zeitpunkt == DateTime(2026, 12, 20, 9));
      expect(gemischt.titel, '2 Termine stehen an');
      expect(gemischt.zeilen, ['Heute: TÜV', 'In 7 Tagen: Sparplan prüfen']);
    });

    test('zwei Termine stehen beide da, mehr werden zusammengefasst', () {
      List<Erinnerung> mit(int anzahl) => plan(
            [for (var i = 1; i <= anzahl; i++) eigener(20, 'Termin $i')],
            vorlauf: 0,
          );

      expect(mit(2).single.titel, '2 Termine heute fällig');
      expect(mit(2).single.zeilen, ['Termin 1', 'Termin 2']);
      expect(mit(5).single.titel, '5 Termine heute fällig');
      expect(mit(5).single.zeilen, ['Termin 1', 'und 4 weitere']);
      expect(mit(5).single.text, 'Termin 1\nund 4 weitere');
    });

    test('geplant wird ein Jahr im Voraus', () {
      final erinnerungen = plan([
        eigener(4, 'In einem Jahr', jahr: 2027), // 366 Tage nach dem Stichtag
        eigener(5, 'Später', jahr: 2027),
      ]);

      expect(
        [for (final e in erinnerungen) (e.zeitpunkt, e.titel)],
        [
          (DateTime(2027, 11, 27, 9), 'In einem Jahr'),
          (DateTime(2027, 11, 28, 9), 'Später'),
        ],
      );
    });

    test('jeder Tag hat eine eigene Kennung oberhalb der Probe', () {
      final erinnerungen = plan([eigener(20, 'TÜV'), eigener(21, 'Werkstatt')]);

      final kennungen = {for (final e in erinnerungen) e.id};
      expect(kennungen, hasLength(4));
      expect(kennungen.every((k) => k >= 1000), isTrue);
      // Dieselbe Erinnerung behält ihre Kennung, auch wenn später geplant wird.
      final spaeter = plan([eigener(20, 'TÜV')], um: DateTime(2026, 12, 10, 15));
      expect(spaeter.first.id, erinnerungen.first.id);
    });
  });

  test('Vorlauf und Uhrzeit als Text', () {
    expect([for (final t in vorlaufAuswahl) vorlaufText(t)], [
      'nicht',
      '1 Tag vorher',
      '3 Tage vorher',
      '7 Tage vorher',
      '14 Tage vorher',
      '30 Tage vorher',
    ]);
    expect(uhrzeitText(9), '09:00 Uhr');
    expect(uhrzeitText(19), '19:00 Uhr');
  });
}
