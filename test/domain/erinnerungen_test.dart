import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/termine/termingruppen.dart';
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

    test('am letzten Tag der Planung zählt eine Stunde vor der Uhrzeit von jetzt noch', () {
      // jetzt 08:00, das Ende der Planung also am 04.12.2027 um 08:00: Um 06:00
      // liegt die Erinnerung an diesem Tag noch davor, am Tag danach nicht mehr.
      final erinnerungen = plan(
        [eigener(4, 'Letzter Tag', jahr: 2027), eigener(5, 'Danach', jahr: 2027)],
        vorlauf: 0,
        stunde: 6,
      );

      expect(
        [for (final e in erinnerungen) (e.zeitpunkt, e.titel)],
        [(DateTime(2027, 12, 4, 6), 'Letzter Tag')],
      );
    });

    test('der Plan stimmt mit der Rechnung Termin für Termin überein, auch mit jetzt in UTC', () {
      // Ein Termin an jedem Tag über gut zwei Jahre; jetzt an Rändern des Tages,
      // in den Nächten der Zeitumstellung und kurz vor und nach der Stunde.
      final termine = <Termin>[
        for (var tag = 0; tag < 800; tag++)
          for (final datum in [DateTime.utc(2026, 11, 25 + tag)])
            Termin(
              eintrag: Termineintrag.eigener(
                id: tag,
                datum: datum,
                termin: 'Tag $tag',
                bereich: 'Haus',
              ),
              datum: datum,
              tage: tageZwischen(stichtag, datum),
            ),
      ];
      final zeitpunkte = [
        jetzt,
        DateTime(2026, 12, 20, 23, 30),
        DateTime(2026, 12, 31, 23, 59, 59, 999),
        DateTime(2027, 1, 1),
        DateTime(2027, 1, 1, 0, 30),
        DateTime(2027, 3, 27, 23, 59),
        DateTime(2027, 3, 28),
        DateTime(2027, 3, 28, 1, 59),
        DateTime(2027, 3, 28, 3),
        DateTime(2027, 10, 30, 23, 59),
        DateTime(2027, 10, 31, 2, 30),
        DateTime(2027, 10, 31, 3),
        DateTime(2027, 6, 15, 5, 59),
        DateTime(2027, 6, 15, 6),
        DateTime(2027, 6, 15, 6, 0, 0, 1),
      ];

      var verglichen = 0;
      for (final ort in zeitpunkte) {
        // Derselbe Augenblick als Ortszeit und als UTC-Zeit.
        for (final um in [ort, ort.toUtc()]) {
          final ende = um.add(const Duration(days: erinnerungsPlanungstage));
          for (final stunde in [0, 1, 6, 9, 23]) {
            for (final vorlauf in [0, 7]) {
              final erwartet = <DateTime, List<(String, int)>>{};
              for (final t in termine) {
                final d = t.datum;
                for (final tage in {0, vorlauf}) {
                  final zeitpunkt = DateTime(d.year, d.month, d.day - tage, stunde);
                  if (zeitpunkt.isAfter(um) && !zeitpunkt.isAfter(ende)) {
                    (erwartet[zeitpunkt] ??= []).add((t.eintrag.bezeichnung, tage));
                  }
                }
              }
              final plan = planeErinnerungen(
                termine: termine,
                jetzt: um,
                vorlaufTage: vorlauf,
                stunde: stunde,
              );
              final ist = {
                for (final e in plan)
                  e.zeitpunkt: {for (final p in e.posten) (p.termin.eintrag.bezeichnung, p.tage)},
              };
              expect(
                ist,
                {for (final e in erwartet.entries) e.key: e.value.toSet()},
                reason: 'jetzt $um, Stunde $stunde, Vorlauf $vorlauf',
              );
              verglichen++;
            }
          }
        }
      }
      expect(verglichen, 300);
    });

    test('viele Reihen über zwei Jahre: geplant wird nur das erste Jahr, und das rasch', () {
      // 200 monatliche Reihen über 24 Monate an wechselnden Tagen: 4800
      // Vorkommen, die Hälfte davon hinter der Grenze der Planung.
      final termine = <Termin>[
        for (var reihe = 0; reihe < 200; reihe++)
          for (var monat = 0; monat < 24; monat++)
            for (final datum in [DateTime.utc(2026, 12 + monat, 4 + reihe % 28)])
              Termin(
                eintrag: Termineintrag.eigener(
                  id: reihe,
                  datum: datum,
                  termin: 'Reihe $reihe',
                  bereich: 'Haus',
                ),
                datum: datum,
                tage: tageZwischen(stichtag, datum),
              ),
      ];
      List<Erinnerung> planen() => planeErinnerungen(
            termine: termine,
            jetzt: jetzt,
            vorlaufTage: 7,
            stunde: 9,
          );

      // Unabhängig nachgerechnet: jedes Vorkommen am Tag selbst und 7 Tage
      // vorher, soweit nach jetzt und höchstens 366 Tage voraus.
      final ende = jetzt.add(const Duration(days: 366));
      final erwartet = <DateTime, int>{};
      for (final t in termine) {
        final d = t.datum;
        for (final tage in [0, 7]) {
          final zeitpunkt = DateTime(d.year, d.month, d.day - tage, 9);
          if (zeitpunkt.isAfter(jetzt) && !zeitpunkt.isAfter(ende)) {
            erwartet[zeitpunkt] = (erwartet[zeitpunkt] ?? 0) + 1;
          }
        }
      }
      final plan = planen();
      expect({for (final e in plan) e.zeitpunkt: e.posten.length}, erwartet);
      expect(plan, hasLength(366));
      expect(plan.last.zeitpunkt, DateTime(2027, 12, 3, 9));

      // Der Plan wird nach jeder Änderung und in jedem Aufbau des Dialogs
      // „Benachrichtigungen“ neu gerechnet; er darf die Oberfläche nicht
      // spürbar aufhalten. Gemessen wird der schnellste von drei Läufen.
      var schnellster = 1 << 30;
      for (var lauf = 0; lauf < 3; lauf++) {
        final uhr = Stopwatch()..start();
        planen();
        uhr.stop();
        if (uhr.elapsedMicroseconds < schnellster) schnellster = uhr.elapsedMicroseconds;
      }
      expect(schnellster, lessThan(100000));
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
      '60 Tage vorher',
    ]);
    expect(uhrzeitText(9), '09:00 Uhr');
    expect(uhrzeitText(19), '19:00 Uhr');
  });

  group('Erinnerungen je Gruppe', () {
    const aus = Gruppenwahl.nichtErinnern();
    Gruppenwahl vorlauf(int tage) => Gruppenwahl.vorlauf(tage);

    List<Erinnerung> planJe(
      List<Termineintrag> eintraege, {
      Map<Termingruppe, Gruppenwahl>? jeGruppe,
      int vorlauf = 7,
      DateTime? um,
    }) {
      final termine = liste(eintraege).termine;
      // Ohne Wahl genau der Aufruf von bisher, ohne den neuen Parameter.
      return jeGruppe == null
          ? planeErinnerungen(
              termine: termine,
              jetzt: um ?? jetzt,
              vorlaufTage: vorlauf,
              stunde: 9,
            )
          : planeErinnerungen(
              termine: termine,
              jetzt: um ?? jetzt,
              vorlaufTage: vorlauf,
              stunde: 9,
              jeGruppe: jeGruppe,
            );
    }

    // Alles, was Windows von einer Erinnerung zu sehen bekommt.
    List<(DateTime, String, String, int)> inhalt(List<Erinnerung> plan) =>
        [for (final e in plan) (e.zeitpunkt, e.titel, e.text, e.id)];

    Termineintrag kuendigung(DateTime kuendigenBis, {String vertrag = 'Internet & Festnetz'}) =>
        Termineintrag.kuendigungsfrist(
          vertrag: vertrag,
          aktiv: true,
          kuendigenBis: kuendigenBis,
        );

    final alleStumm = {for (final g in Termingruppe.values) g: aus};

    test('ohne eigene Wahl plant die App wie bisher', () {
      final eintraege = [
        eigener(20, 'TÜV'),
        kuendigung(DateTime.utc(2026, 12, 31)),
        Termineintrag.zaehlerablesung(zaehler: 'Strom', naechste: DateTime.utc(2027, 1, 15)),
        const Termineintrag.einwendungsfrist(null),
      ];
      final bisher = inhalt(planJe(eintraege));

      expect(bisher, hasLength(6));
      expect(inhalt(planJe(eintraege, jeGruppe: {})), bisher);
      // Eigene Wahl nur für Gruppen ohne Termin.
      expect(
        inhalt(planJe(eintraege, jeGruppe: {
          Termingruppe.steuer: aus,
          Termingruppe.kredite: vorlauf(60),
        })),
        bisher,
      );
      // Eine eigene Wahl gleich dem Vorlauf für alle ändert nichts.
      expect(
        inhalt(planJe(eintraege, jeGruppe: {
          Termingruppe.eigene: vorlauf(7),
          Termingruppe.kuendigungen: vorlauf(7),
        })),
        bisher,
      );
    });

    test('eine Gruppe ohne Erinnerung fällt ganz heraus', () {
      final erinnerungen = planJe(
        [eigener(20, 'TÜV'), kuendigung(DateTime.utc(2026, 12, 31))],
        jeGruppe: {Termingruppe.eigene: aus},
      );

      expect(
        [for (final e in erinnerungen) (e.zeitpunkt, e.titel)],
        [
          (DateTime(2026, 12, 24, 9), 'Kündigungsfrist: Internet & Festnetz'),
          (DateTime(2026, 12, 31, 9), 'Kündigungsfrist: Internet & Festnetz'),
        ],
      );
    });

    test('verschiedene Vorläufe am selben Tag stehen in einer Erinnerung', () {
      final erinnerungen = planJe(
        [eigener(20, 'TÜV'), kuendigung(DateTime.utc(2026, 12, 27))],
        jeGruppe: {Termingruppe.kuendigungen: vorlauf(14)},
      );

      expect(
        [for (final e in erinnerungen) e.zeitpunkt],
        [DateTime(2026, 12, 13, 9), DateTime(2026, 12, 20, 9), DateTime(2026, 12, 27, 9)],
      );
      final gemeinsam = erinnerungen.first;
      expect(gemeinsam.titel, '2 Termine stehen an');
      expect(
        gemeinsam.zeilen,
        ['In 7 Tagen: TÜV', 'In 14 Tagen: Kündigungsfrist: Internet & Festnetz'],
      );
      // Die Kennung hängt nur am Tag, nicht an der Wahl der Gruppen.
      expect(gemeinsam.id, planJe([eigener(20, 'TÜV')]).first.id);
    });

    test('Vorlauf 0 einer Gruppe heißt nur am Tag selbst', () {
      expect(
        [
          for (final e in planJe(
            [eigener(20, 'TÜV')],
            jeGruppe: {Termingruppe.eigene: vorlauf(0)},
          ))
            e.zeitpunkt,
        ],
        [DateTime(2026, 12, 20, 9)],
      );
      // Umgekehrt bekommt eine Gruppe ihren Vorlauf, auch wenn alle anderen keinen haben.
      expect(
        [
          for (final e in planJe(
            [eigener(20, 'TÜV'), kuendigung(DateTime.utc(2026, 12, 31))],
            vorlauf: 0,
            jeGruppe: {Termingruppe.kuendigungen: vorlauf(14)},
          ))
            (e.zeitpunkt, e.titel),
        ],
        [
          (DateTime(2026, 12, 17, 9), 'Kündigungsfrist: Internet & Festnetz'),
          (DateTime(2026, 12, 20, 9), 'TÜV'),
          (DateTime(2026, 12, 31, 9), 'Kündigungsfrist: Internet & Festnetz'),
        ],
      );
    });

    test('60 Tage vorher rechnet über den Monatswechsel', () {
      final eintraege = [
        eigener(31, 'Ende Januar', monat: 1, jahr: 2027),
        eigener(1, 'Anfang März', monat: 3, jahr: 2027),
      ];
      final erwartet = [
        // Die Vorab-Erinnerung zum 31.01. wäre am 02.12. gewesen – vor jetzt.
        (DateTime(2026, 12, 31, 9), 'Anfang März', 'In 60 Tagen fällig (01.03.2027) · Mobilität'),
        (DateTime(2027, 1, 31, 9), 'Ende Januar', 'Heute fällig · Mobilität'),
        (DateTime(2027, 3, 1, 9), 'Anfang März', 'Heute fällig · Mobilität'),
      ];

      for (final erinnerungen in [
        planJe(eintraege, vorlauf: 60),
        planJe(eintraege, jeGruppe: {Termingruppe.eigene: vorlauf(60)}),
      ]) {
        expect([for (final e in erinnerungen) (e.zeitpunkt, e.titel, e.text)], erwartet);
      }
    });

    test('eine verpasste Vorab-Erinnerung wird nicht nachgeholt', () {
      // Die Frist in 40 Tagen kommt neu hinzu, der Vorlauf von 60 Tagen hat
      // schon begonnen: Es bleibt die Erinnerung am Tag selbst – auch an den
      // folgenden Tagen.
      for (final um in [jetzt, DateTime(2026, 12, 4, 8), DateTime(2026, 12, 20, 15)]) {
        final erinnerungen = planJe(
          [kuendigung(DateTime.utc(2027, 1, 12))],
          jeGruppe: {Termingruppe.kuendigungen: vorlauf(60)},
          um: um,
        );

        expect(erinnerungen, hasLength(1), reason: '$um');
        expect(erinnerungen.single.zeitpunkt, DateTime(2027, 1, 12, 9));
        expect(erinnerungen.single.posten.single.tage, 0);
      }
    });

    test('ein Eintrag ohne Art folgt immer dem Vorlauf für alle', () {
      final erinnerungen = planJe(
        [
          Termineintrag(
            quelle: Terminquelle.eigene,
            datum: DateTime.utc(2026, 12, 20),
            bezeichnung: 'Ohne Art',
          ),
          eigener(21, 'Stumm'),
        ],
        jeGruppe: alleStumm,
      );

      expect(
        [for (final e in erinnerungen) (e.zeitpunkt, e.titel)],
        [(DateTime(2026, 12, 13, 9), 'Ohne Art'), (DateTime(2026, 12, 20, 9), 'Ohne Art')],
      );
    });

    test('erinnerungsplanFuer ist leer, wenn die Benachrichtigungen aus sind', () {
      final termine = liste([eigener(20, 'TÜV'), kuendigung(DateTime.utc(2026, 12, 27))]).termine;
      final jeGruppe = {Termingruppe.kuendigungen: vorlauf(14), Termingruppe.eigene: aus};

      expect(
        erinnerungsplanFuer(
          termine: termine,
          einstellungen: Erinnerungseinstellungen(
            aktiv: false,
            vorlaufTage: 7,
            stunde: 9,
            jeGruppe: jeGruppe,
          ),
          jetzt: jetzt,
        ),
        isEmpty,
      );
      final plan = erinnerungsplanFuer(
        termine: termine,
        einstellungen: Erinnerungseinstellungen(
          aktiv: true,
          vorlaufTage: 3,
          stunde: 18,
          jeGruppe: jeGruppe,
        ),
        jetzt: jetzt,
      );
      expect(plan, isNotEmpty);
      expect(
        inhalt(plan),
        inhalt(planeErinnerungen(
          termine: termine,
          jetzt: jetzt,
          vorlaufTage: 3,
          stunde: 18,
          jeGruppe: jeGruppe,
        )),
      );
      expect(
        [for (final e in plan) e.zeitpunkt],
        [DateTime(2026, 12, 13, 18), DateTime(2026, 12, 27, 18)],
      );
    });

    test('höchstens eine Erinnerung je Tag, über alle Gruppen hinweg', () {
      final vorlaeufe = {
        Termingruppe.kuendigungen: 1,
        Termingruppe.ablesungen: 60,
        Termingruppe.eigene: 7,
      };
      // 40 Termine an 20 Tagen, je Tag zwei aus wechselnden Gruppen.
      final eintraege = <Termineintrag>[];
      for (var k = 0; k < 20; k++) {
        final tag = DateTime.utc(2026, 12, 10 + 3 * k);
        for (final art in [k % 3, (k + 1) % 3]) {
          eintraege.add(switch (art) {
            0 => kuendigung(tag, vertrag: 'Vertrag $k'),
            1 => Termineintrag.zaehlerablesung(zaehler: 'Zähler $k', naechste: tag),
            _ => Termineintrag.eigener(id: k, datum: tag, termin: 'Termin $k', bereich: 'Haus'),
          });
        }
      }
      expect(eintraege, hasLength(40));

      final erinnerungen = planJe(
        eintraege,
        jeGruppe: {
          Termingruppe.kuendigungen: vorlauf(1),
          Termingruppe.ablesungen: vorlauf(60),
        },
      );

      // Unabhängig nachgerechnet: jeder Termin am Tag selbst und einmal vorab.
      final erwartet = <(DateTime, int)>[];
      for (final e in eintraege) {
        final d = e.datum!;
        for (final tage in [0, vorlaeufe[e.gruppe]!]) {
          final zeitpunkt = DateTime(d.year, d.month, d.day - tage, 9);
          if (zeitpunkt.isAfter(jetzt)) erwartet.add((zeitpunkt, tage));
        }
      }
      final tage = {for (final (zeitpunkt, _) in erwartet) zeitpunkt};

      expect({for (final e in erinnerungen) e.zeitpunkt}, tage);
      expect(erinnerungen, hasLength(tage.length));
      expect({for (final e in erinnerungen) e.id}, hasLength(erinnerungen.length));
      expect(
        [for (final e in erinnerungen) ...e.posten].length,
        erwartet.length,
      );
      // Am 09.12. treffen die Kündigung vom 10.12. (1 Tag vorher) und der
      // eigene Termin vom 16.12. (7 Tage vorher) zusammen.
      final gemeinsam = erinnerungen.singleWhere((e) => e.zeitpunkt == DateTime(2026, 12, 9, 9));
      expect(gemeinsam.titel, '2 Termine stehen an');
      expect(gemeinsam.zeilen, ['Morgen: Kündigungsfrist: Vertrag 0', 'In 7 Tagen: Termin 2']);
    });

    test('dieselbe Reihe kann zweimal in einer Erinnerung stehen', () {
      Termineintrag vorkommen(int monat) => Termineintrag.eigener(
            id: 5,
            datum: DateTime.utc(2027, monat, 15),
            termin: 'Tabletten holen',
            bereich: 'Gesundheit',
          );

      final erinnerungen = planJe(
        [vorkommen(4), vorkommen(5)],
        jeGruppe: {Termingruppe.eigene: vorlauf(30)},
      );

      final gemeinsam = erinnerungen.singleWhere((e) => e.zeitpunkt == DateTime(2027, 4, 15, 9));
      expect(gemeinsam.titel, '2 Termine stehen an');
      expect(gemeinsam.zeilen, ['Heute: Tabletten holen', 'In 30 Tagen: Tabletten holen']);
    });

    test('Zusammenfassung für die Einstellungen', () {
      String? fuer(Map<Termingruppe, Gruppenwahl> jeGruppe, {bool aktiv = true}) =>
          gruppenzusammenfassung(Erinnerungseinstellungen(
            aktiv: aktiv,
            vorlaufTage: 7,
            stunde: 9,
            jeGruppe: jeGruppe,
          ));

      expect(fuer({}), isNull);
      expect(fuer({Termingruppe.eigene: vorlauf(7)}), isNull);
      expect(fuer({Termingruppe.eigene: vorlauf(0)}), '1 Gruppe mit eigenem Vorlauf');
      expect(
        fuer({
          Termingruppe.eigene: vorlauf(14),
          Termingruppe.kuendigungen: vorlauf(60),
          Termingruppe.preise: vorlauf(1),
          Termingruppe.steuer: vorlauf(7),
        }),
        '3 Gruppen mit eigenem Vorlauf',
      );
      expect(fuer({Termingruppe.ablesungen: aus}), '1 Gruppe ohne Erinnerung');
      expect(
        fuer({Termingruppe.ablesungen: aus, Termingruppe.kredite: aus}),
        '2 Gruppen ohne Erinnerung',
      );
      expect(
        fuer({
          Termingruppe.kuendigungen: vorlauf(60),
          Termingruppe.ablesungen: aus,
          Termingruppe.kredite: aus,
        }),
        '1 Gruppe mit eigenem Vorlauf, 2 ohne Erinnerung',
      );
      expect(
        fuer({
          Termingruppe.kuendigungen: vorlauf(60),
          Termingruppe.vertraege: vorlauf(30),
          Termingruppe.eigene: vorlauf(0),
          Termingruppe.ablesungen: aus,
        }),
        '3 Gruppen mit eigenem Vorlauf, 1 ohne Erinnerung',
      );
      expect(fuer(alleStumm), 'Alle Gruppen ohne Erinnerung');
      // Sieben stumme Gruppen sind noch nicht alle.
      expect(
        fuer({...alleStumm}..remove(Termingruppe.eigene)),
        '7 Gruppen ohne Erinnerung',
      );
      // Ausgeschaltet zählt keine Gruppe.
      expect(fuer(alleStumm, aktiv: false), isNull);
      expect(fuer({Termingruppe.eigene: vorlauf(60)}, aktiv: false), isNull);
    });

    test('Texte der Auswahl einer Gruppe', () {
      expect(gruppenwahlText(null), 'Wie oben');
      expect(gruppenwahlText(vorlauf(0)), 'nur am Tag selbst');
      expect(gruppenwahlText(vorlauf(1)), '1 Tag vorher');
      expect(gruppenwahlText(vorlauf(45)), '45 Tage vorher');
      expect(gruppenwahlText(vorlauf(60)), '60 Tage vorher');
      expect(gruppenwahlText(aus), 'Nicht erinnern');
    });
  });

  group('Abrechnungen und Zähler', () {
    test('jede Art folgt der Wahl ihrer Gruppe', () {
      final tag = DateTime.utc(2026, 12, 28);
      final eintraege = [
        Termineintrag.abrechnungsjahrEndet(zaehler: 'Strom', ende: tag, zaehlerId: 1),
        Termineintrag.jahresrechnungErwartet(
          zaehler: 'Gas',
          erwartetBis: tag,
          ende: DateTime.utc(2026, 11, 16),
          zaehlerId: 2,
        ),
        Termineintrag.abrechnungszugang(
          bezeichnung: 'Nebenkostenabrechnung 2025 muss zugehen bis',
          frist: tag,
          kennung: '1/beides',
          wohnungId: 1,
        ),
        Termineintrag.beschlussPruefen(
          bezeichnung: 'Beschluss prüfen',
          klageBis: tag,
          beschlussAm: DateTime.utc(2026, 11, 28),
          abrechnungId: 4,
        ),
      ];
      List<Terminart?> erinnert(Termingruppe stumm) => [
            for (final e in planeErinnerungen(
              termine: liste(eintraege).termine,
              jetzt: jetzt,
              vorlaufTage: 0,
              stunde: 9,
              jeGruppe: {stumm: const Gruppenwahl.nichtErinnern()},
            ))
              for (final p in e.posten) p.termin.eintrag.art,
          ];
      expect(erinnert(Termingruppe.eigene), hasLength(4));
      for (final e in eintraege) {
        expect(erinnert(e.gruppe!), isNot(contains(e.art)), reason: e.art!.name);
      }
    });

    test('an einen überfälligen Zugang erinnert die App nicht', () {
      final zugang = Termineintrag.abrechnungszugang(
        bezeichnung: 'Nebenkostenabrechnung 2024 muss zugehen bis',
        frist: DateTime.utc(2025, 12, 31),
        kennung: '1/beides',
        wohnungId: 1,
      );
      expect(liste([zugang]).termine, hasLength(1));
      expect(plan([zugang]), isEmpty);
    });
  });
}
