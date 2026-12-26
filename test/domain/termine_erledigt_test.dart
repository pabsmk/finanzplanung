// Abgehakte Termine und Reihen: was aus der Liste und den Erinnerungen
// herausfällt und was stehen bleibt.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  final stichtag = tag(2026, 12, 3);
  final jetzt = DateTime(2026, 12, 3, 8);

  Terminliste liste(List<Termineintrag> eintraege) =>
      berechneTermine(stichtag: stichtag, horizontMonate: 24, eintraege: eintraege);

  Termineintrag eigener(int id, DateTime datum, [String termin = 'Termin']) =>
      Termineintrag.eigener(id: id, datum: datum, termin: termin, bereich: 'Sonstiges');

  Terminschluessel haken(int id, DateTime datum) =>
      (art: Terminart.eigener, kennung: '$id', anlass: anlassText(datum));

  List<String> zeilen(Terminliste l) =>
      [for (final t in l.termine) '${datumText(t.datum)} ${t.eintrag.bezeichnung}'];

  /// Eine gemischte Liste wie aus dem Anbieter: Verträge, Zähler, eigene
  /// Termine und ein Eintrag ohne Art.
  final eintraege = [
    Termineintrag.kuendigungsfrist(
      vertrag: 'Strom',
      aktiv: true,
      kuendigenBis: tag(2027, 4, 30),
      vertragId: 3,
      kuendbaresEnde: tag(2027, 5, 31),
    ),
    Termineintrag.zaehlerablesung(zaehler: 'Wasser', naechste: tag(2026, 12, 20), zaehlerId: 8),
    Termineintrag.preisgarantie(zaehler: 'Gas', datum: tag(2027, 1, 31), zaehlerId: 10),
    eigener(1, tag(2026, 11, 14), 'Nebenkosten nachrechnen'),
    eigener(2, tag(2026, 12, 31), 'Freistellungsauftrag prüfen'),
    eigener(3, tag(2027, 3, 15), 'Hauptuntersuchung'),
    Termineintrag(
      quelle: Terminquelle.steuer,
      datum: tag(2027, 7, 31),
      bezeichnung: 'Steuererklärung 2026 (Pflichtabgabe)',
    ),
  ];

  group('ohneErledigte', () {
    final alle = liste(eintraege);

    test('ohne Haken bleibt alles wie es ist', () {
      final gefiltert = ohneErledigte(alle, const {});

      expect(gefiltert.termine, alle.termine);
      expect(gefiltert.dringend, alle.dringend);
      expect(gefiltert.bald, alle.bald);
      expect(gefiltert.geplant, alle.geplant);
      expect(gefiltert.naechster, alle.naechster);
    });

    test('ein Haken nimmt genau seinen Termin heraus, die Reihenfolge bleibt', () {
      final gefiltert = ohneErledigte(alle, {haken(2, tag(2026, 12, 31))});

      expect(zeilen(gefiltert), [
        for (final z in zeilen(alle))
          if (!z.endsWith('Freistellungsauftrag prüfen')) z,
      ]);
      expect(gefiltert.termine, hasLength(alle.termine.length - 1));
    });

    test('ein Haken am überfälligen Termin senkt „Dringend“ und „überfällig“', () {
      final gefiltert = ohneErledigte(alle, {haken(1, tag(2026, 11, 14))});

      expect(alle.anzahl(Dringlichkeit.ueberfaellig), 1);
      expect(gefiltert.anzahl(Dringlichkeit.ueberfaellig), 0);
      expect(gefiltert.dringend, alle.dringend - 1);
    });

    test('dieselbe Kennung mit anderem Anlass filtert nichts', () {
      final gefiltert = ohneErledigte(alle, {
        haken(2, tag(2025, 12, 31)),
        (art: Terminart.kuendigungsfrist, kennung: '3', anlass: '2026-05-31'),
        (art: Terminart.preisgarantie, kennung: '10', anlass: ''),
      });

      expect(gefiltert.termine, alle.termine);
    });

    test('eine Kündigungsfrist bleibt trotz passendem Haken – über sie urteilt der Vertrag', () {
      final frist = (art: Terminart.kuendigungsfrist, kennung: '3', anlass: '2027-05-31');
      expect(alle.termine.map((t) => t.eintrag.schluessel), contains(frist));

      final gefiltert = ohneErledigte(alle, {frist, haken(2, tag(2026, 12, 31))});

      expect(zeilen(gefiltert), contains('30.04.2027 Kündigungsfrist: Strom'));
      expect(gefiltert.termine, hasLength(alle.termine.length - 1));
    });

    test('jede abhakbare Art außer der Kündigungsfrist fällt mit ihrem Haken heraus', () {
      for (final art in Terminart.values.where((a) => a.abhakbar)) {
        final eintrag = Termineintrag(
          quelle: art.quelle,
          datum: tag(2027, 2, 15),
          bezeichnung: 'Termin der Art ${art.name}',
          art: art,
          kennung: '5',
          anlasstag: tag(2027, 2, 15),
        );
        final eine = liste([eintrag]);
        final haken = (art: art, kennung: '5', anlass: '2027-02-15');
        expect(eintrag.schluessel, haken, reason: art.name);

        final gefiltert = ohneErledigte(eine, {haken});

        expect(
          gefiltert.termine,
          art == Terminart.kuendigungsfrist ? eine.termine : isEmpty,
          reason: art.name,
        );
      }
    });

    test('der Haken am Weiterantrag gilt an jedem Tag des Termins, bis sich das Ende ändert', () {
      Terminliste antrag(DateTime am, DateTime bis) => liste([
            Termineintrag.weiterantrag(
              bewilligungId: 3,
              bezeichnung: 'Weiterantrag Wohngeld',
              tag: am,
              bewilligtBis: bis,
            ),
          ]);
      const erledigt = {(art: Terminart.weiterantrag, kennung: '3', anlass: '2027-06-30')};

      for (final am in [tag(2027, 5, 1), tag(2027, 6, 30), tag(2027, 7, 31)]) {
        final offen = antrag(am, tag(2027, 6, 30));
        expect(offen.termine, hasLength(1));
        expect(ohneErledigte(offen, erledigt).termine, isEmpty, reason: '$am');
      }
      final geaendert = antrag(tag(2027, 5, 1), tag(2027, 5, 31));
      expect(ohneErledigte(geaendert, erledigt).termine, hasLength(1));
    });

    test('Haken am Steuerbescheid und an der Nachzahlung gelten je Erklärung und Bescheid', () {
      List<String> offen(DateTime bescheidVom, Set<Terminschluessel> erledigt) => zeilen(
            ohneErledigte(
              liste([
                for (final (kennung, name) in [('2026/1', 'Markus'), ('2026/2', 'Petra')]) ...[
                  Termineintrag.bescheidPruefen(
                    steuerjahr: 2026,
                    kennung: kennung,
                    name: name,
                    bescheidVom: bescheidVom,
                    tag: tag(2027, 6, 10),
                  ),
                  Termineintrag.steuernachzahlung(
                    steuerjahr: 2026,
                    kennung: kennung,
                    name: name,
                    bescheidVom: bescheidVom,
                    zahltag: tag(2027, 6, 14),
                    betrag: 450,
                  ),
                ],
              ]),
              erledigt,
            ),
          );
      const pruefenMarkus = '10.06.2027 Steuerbescheid 2026 prüfen – Markus';
      const pruefenPetra = '10.06.2027 Steuerbescheid 2026 prüfen – Petra';
      final zahlenMarkus = '14.06.2027 Steuernachzahlung 2026 – Markus (${euro(450)})';
      final zahlenPetra = '14.06.2027 Steuernachzahlung 2026 – Petra (${euro(450)})';
      const hakenPruefen =
          (art: Terminart.bescheidPruefen, kennung: '2026/1', anlass: '2027-05-05');
      const hakenZahlen =
          (art: Terminart.steuernachzahlung, kennung: '2026/2', anlass: '2027-05-05');
      final alle = [pruefenMarkus, pruefenPetra, zahlenMarkus, zahlenPetra];

      expect(offen(tag(2027, 5, 5), const {}), alle);
      expect(
        offen(tag(2027, 5, 5), {hakenPruefen}),
        [pruefenPetra, zahlenMarkus, zahlenPetra],
      );
      expect(
        offen(tag(2027, 5, 5), {hakenZahlen}),
        [pruefenMarkus, pruefenPetra, zahlenMarkus],
      );
      // Ein neues Bescheiddatum bringt beide Termine zurück.
      expect(offen(tag(2027, 5, 6), {hakenPruefen, hakenZahlen}), alle);
    });

    test('dieselbe Kennung bei einer anderen Art filtert nichts', () {
      final gefiltert = ohneErledigte(alle, {
        (art: Terminart.sonderkuendigungZaehler, kennung: '10', anlass: '2027-01-31'),
      });

      expect(gefiltert.termine, alle.termine);
    });

    test('ein Haken einer unbekannten Art passt auf nichts', () {
      final erledigt = {
        ?schluesselAus(art: 'gibtEsNicht', kennung: '2', anlass: '2026-12-31'),
      };

      expect(erledigt, isEmpty);
      expect(ohneErledigte(alle, erledigt).termine, alle.termine);
    });

    test('ein Eintrag ohne Art ist nie erledigt', () {
      final gefiltert = ohneErledigte(alle, {
        for (final a in Terminart.values)
          for (final kennung in ['', '2026'])
            (art: a, kennung: kennung, anlass: ''),
        for (final a in Terminart.values) (art: a, kennung: '', anlass: '2027-07-31'),
      });

      expect(
        zeilen(gefiltert),
        contains('31.07.2027 Steuererklärung 2026 (Pflichtabgabe)'),
      );
    });

    test('ein künftiger Termin mit Haken bekommt keine Erinnerung mehr', () {
      List<String> erinnerungen(Terminliste l) => [
            for (final e in planeErinnerungen(
              termine: l.termine,
              jetzt: jetzt,
              vorlaufTage: 7,
              stunde: 9,
            ))
              '${datumText(e.zeitpunkt)} ${e.titel}',
          ];
      final vorher = erinnerungen(alle);
      final nachher = erinnerungen(ohneErledigte(alle, {haken(2, tag(2026, 12, 31))}));

      expect(
        vorher,
        containsAll([
          '24.12.2026 Freistellungsauftrag prüfen',
          '31.12.2026 Freistellungsauftrag prüfen',
        ]),
      );
      expect(nachher.where((z) => z.contains('Freistellungsauftrag')), isEmpty);
      expect(nachher, hasLength(vorher.length - 2));
    });
  });

  group('naechsteJeReihe', () {
    /// Monatliche Vorkommen eines eigenen Termins (Nummer 7).
    final reihe = [
      for (final datum in [tag(2026, 11, 15), tag(2026, 12, 15), tag(2027, 1, 15)])
        eigener(7, datum, 'Tabletten holen'),
    ];

    List<DateTime> tage(Terminliste l) => [for (final t in l.termine) t.datum];

    test('je Reihe das Überfällige und das nächste Vorkommen', () {
      final gezeigt = naechsteJeReihe(liste(reihe));

      expect(tage(gezeigt), [tag(2026, 11, 15), tag(2026, 12, 15)]);
      expect(gezeigt.dringend, 2);
      expect(gezeigt.anzahl(Dringlichkeit.ueberfaellig), 1);
    });

    test('abgehakte Vorkommen machen dem nächsten Platz', () {
      final roh = liste(reihe);

      expect(
        tage(naechsteJeReihe(ohneErledigte(roh, {haken(7, tag(2026, 11, 15))}))),
        [tag(2026, 12, 15)],
      );
      expect(
        tage(naechsteJeReihe(ohneErledigte(roh, {
          haken(7, tag(2026, 11, 15)),
          haken(7, tag(2026, 12, 15)),
        }))),
        [tag(2027, 1, 15)],
      );
    });

    test('ein Vorkommen am Stichtag zählt als das nächste', () {
      final gezeigt = naechsteJeReihe(liste([
        for (final datum in [tag(2026, 11, 3), tag(2026, 12, 3), tag(2027, 1, 3)])
          eigener(7, datum),
      ]));

      expect([for (final t in gezeigt.termine) t.tage], [-30, 0]);
    });

    test('mehrere Reihen und einmalige Termine stehen nebeneinander', () {
      final gezeigt = naechsteJeReihe(liste([
        ...reihe,
        for (final datum in [tag(2026, 12, 10), tag(2027, 3, 10), tag(2027, 6, 10)])
          eigener(8, datum, 'Rauchmelder prüfen'),
        eigener(9, tag(2027, 2, 1), 'Einmalig'),
      ]));

      expect(zeilen(gezeigt), [
        '15.11.2026 Tabletten holen',
        '10.12.2026 Rauchmelder prüfen',
        '15.12.2026 Tabletten holen',
        '01.02.2027 Einmalig',
      ]);
    });

    test('andere Arten bleiben unberührt, auch zwei Preiswechsel desselben Zählers', () {
      final fremde = [
        for (final datum in [tag(2027, 1, 1), tag(2027, 4, 1)]) ...[
          Termineintrag.ablesungZumPreiswechsel(zaehler: 'Gas', datum: datum, zaehlerId: 10),
          Termineintrag.sonderkuendigung(zaehler: 'Gas', datum: plusTage(datum, -1), zaehlerId: 10),
        ],
        Termineintrag.zaehlerablesung(zaehler: 'Wasser', naechste: tag(2026, 11, 20)),
        Termineintrag.zaehlerablesung(zaehler: 'Wasser', naechste: tag(2027, 2, 20)),
      ];
      final roh = liste(fremde);

      expect(naechsteJeReihe(roh).termine, roh.termine);
    });

    test('ohne Reihen liefert sie dieselbe Liste', () {
      final roh = liste(eintraege);
      final gezeigt = naechsteJeReihe(roh);

      expect(gezeigt.termine, roh.termine);
      expect(gezeigt.dringend, roh.dringend);
      expect(gezeigt.bald, roh.bald);
      expect(gezeigt.geplant, roh.geplant);
    });

    test('die Erinnerungen rechnen mit allen offenen Vorkommen, nicht nur dem gezeigten', () {
      final offen = ohneErledigte(liste(reihe), {haken(7, tag(2026, 11, 15))});
      List<DateTime> amTag(Terminliste l) => [
            for (final e in planeErinnerungen(
              termine: l.termine,
              jetzt: jetzt,
              vorlaufTage: 0,
              stunde: 9,
            ))
              e.zeitpunkt,
          ];

      expect(amTag(offen), [DateTime(2026, 12, 15, 9), DateTime(2027, 1, 15, 9)]);
      expect(amTag(naechsteJeReihe(offen)), [DateTime(2026, 12, 15, 9)]);
    });
  });
}
