// Abgleich des Kontoimports mit dem Blatt „Kontoimport“ der
// Original-Finanzmappe.
import 'package:finanzplanung/core/excel/suchmuster.dart';
import 'package:finanzplanung/data/seed/stichworte.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

/// So schreibt die Mappe den Status.
const _statustext = {
  Importstatus.neuHaushaltsbuch: 'neu → Haushaltsbuch',
  Importstatus.neuZahlungen: 'neu → Zahlungen',
  Importstatus.kategorieFehlt: '⚠ Kategorie fehlt',
  Importstatus.bereitsErfasst: 'bereits erfasst',
};

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('kontoimport') as Map<String, dynamic>;
  final sollZeilen = mappe.zeilen('tblImport');
  double zahl(Object? wert) => (wert as num).toDouble();

  final import = kontoimportAus(mappe);
  final tag = DateTime.utc(2026, 12, 2);

  const lebensmittel =
      Stichwort(stichwort: 'REWE', kategorie: 'Lebensmittel', ziel: Importziel.haushaltsbuch);
  const energie =
      Stichwort(stichwort: 'Stadtwerke', kategorie: 'Energie', ziel: Importziel.zahlungen);

  /// Die Prüfung einer frei gewählten Buchung.
  Umsatzpruefung pruefe(
    String text, {
    double betrag = -50,
    String manuell = '',
    Importziel? ziel,
    List<Stichwort> stichworte = const [lebensmittel, energie],
    List<Erfasst> buchungen = const [],
    List<Erfasst> zahlungen = const [],
  }) =>
      Kontoimport.berechne(
        umsaetze: [
          Umsatz(
            buchungstag: tag,
            text: text,
            betrag: betrag,
            kategorieManuell: manuell,
            zielManuell: ziel,
          ),
        ],
        stichworte: stichworte,
        buchungen: buchungen,
        zahlungen: zahlungen,
      ).zeilen.single;

  group('tblImport', () {
    test('alle Zeilen der Mappe sind eingelesen', () {
      expect(import.zeilen, hasLength(sollZeilen.length));
      expect(sollZeilen, hasLength(11));
    });

    for (final (i, z) in sollZeilen.indexed) {
      test('${z['Verwendungszweck / Empfänger']}', () {
        final p = import.zeilen[i];
        // „⚠ zuordnen“ heißt: kein Stichwort passt und nichts ist von Hand gewählt.
        expect(p.kategorie ?? '⚠ zuordnen', z['Kategorie'], reason: 'Kategorie');
        expect(p.umsatz.einnahme ? 'Einnahme' : 'Ausgabe', z['Typ'], reason: 'Typ');
        expect(p.umsatz.betragAbsolut, closeTo(zahl(z['Betrag absolut']), 1e-9));
        expect(p.ziel.bezeichnung, z['Ziel'], reason: 'Ziel');
        expect(_statustext[p.status], z['Status'], reason: 'Status');
      });
    }
  });

  group('Import-Übersicht', () {
    test('Neue Buchungen (M30)', () {
      expect(import.neu, soll['neu']);
      expect(import.neu, 10);
    });

    test('Ohne Kategorie (M31) – auch als KI_Offen und im Dashboard', () {
      expect(import.ohneKategorie, soll['ohneKategorie']);
      expect(import.ohneKategorie, mappe.name('KI_Offen'));
      expect(import.ohneKategorie, soll['dashboard']);
      expect(import.ohneKategorie, 1);
    });

    test('Bereits erfasst (M32)', () {
      expect(import.bereitsErfasst, soll['bereitsErfasst']);
      expect(import.bereitsErfasst, 0);
    });
  });

  group('Übernahme', () {
    test('ins Haushaltsbuch gehen die Zeilen mit „neu → Haushaltsbuch“ (P5:T…)', () {
      final ist = [
        for (final p in import.zeilen)
          if (p.status == Importstatus.neuHaushaltsbuch)
            {
              'datum': p.umsatz.buchungstag,
              'beschreibung': p.umsatz.text,
              'kategorie': p.kategorie,
              'typ': p.umsatz.einnahme ? 'Einnahme' : 'Ausgabe',
              'betrag': p.umsatz.betragAbsolut,
            },
      ];
      final erwartet = [
        for (final z in (soll['haushaltsbuch'] as List).cast<Map<String, dynamic>>())
          {...z, 'datum': datumAus(z['datum']), 'betrag': zahl(z['betrag'])},
      ];
      expect(ist, erwartet);
      expect(ist, hasLength(8));
    });

    test('zu den Zahlungen gehen die Zeilen mit „neu → Zahlungen“ (V5:X…)', () {
      final ist = [
        for (final p in import.zeilen)
          if (p.status == Importstatus.neuZahlungen)
            {
              'datum': p.umsatz.buchungstag,
              'verwendungszweck': p.umsatz.text,
              'betrag': p.umsatz.betragAbsolut,
            },
      ];
      final erwartet = [
        for (final z in (soll['zahlungen'] as List).cast<Map<String, dynamic>>())
          {...z, 'datum': datumAus(z['datum']), 'betrag': zahl(z['betrag'])},
      ];
      expect(ist, erwartet);
      expect(ist, hasLength(2));
    });
  });

  group('Kategorie', () {
    test('das Stichwort steht irgendwo im Text, Groß- und Kleinschreibung sind egal', () {
      expect(pruefe('Kartenzahlung rewe sagt danke').kategorie, 'Lebensmittel');
      expect(pruefe('STADTWERKE MUSTERSTADT').kategorie, 'Energie');
    });

    test('das erste passende Stichwort zählt', () {
      const allgemein =
          Stichwort(stichwort: 'Markt', kategorie: 'Sonstiges', ziel: Importziel.haushaltsbuch);
      expect(pruefe('REWE Markt', stichworte: [lebensmittel, allgemein]).kategorie, 'Lebensmittel');
      expect(pruefe('REWE Markt', stichworte: [allgemein, lebensmittel]).kategorie, 'Sonstiges');
    });

    test('ohne passendes Stichwort fehlt die Kategorie', () {
      final p = pruefe('PayPal *Spielwaren Online');
      expect(p.kategorie, isNull);
      expect(p.stichwort, isNull);
      expect(p.status, Importstatus.kategorieFehlt);
    });

    test('eine von Hand gewählte Kategorie geht vor', () {
      expect(pruefe('REWE Blumen', manuell: 'Geschenke').kategorie, 'Geschenke');
      final p = pruefe('PayPal *Spielwaren Online', manuell: 'Kinder');
      expect(p.kategorie, 'Kinder');
      expect(p.status, Importstatus.neuHaushaltsbuch);
    });

    test('Leerzeichen im Stichwort zählen mit – „Rate “ trifft „Ratenkauf“ nicht', () {
      const rate =
          Stichwort(stichwort: 'Rate ', kategorie: 'Kreditraten', ziel: Importziel.zahlungen);
      expect(pruefe('Musterbank Rate Autokredit', stichworte: [rate]).kategorie, 'Kreditraten');
      expect(pruefe('Ratenkauf Möbelhaus', stichworte: [rate]).kategorie, isNull);
    });

    test('Platzhalter wie in Excel: * und ?', () {
      const muster =
          Stichwort(stichwort: 'Kita*Beitrag', kategorie: 'Kinder', ziel: Importziel.haushaltsbuch);
      expect(
        pruefe('Stadt Musterstadt Kita Sonnenschein Beitrag 12', stichworte: [muster]).kategorie,
        'Kinder',
      );
      expect(pruefe('Beitrag Kita', stichworte: [muster]).kategorie, isNull);
      expect(enthaeltMuster('Tankstelle 0815', 'Tank?telle'), isTrue);
      expect(enthaeltMuster('PayPal *Spielwaren', '~*Spiel'), isTrue);
      expect(enthaeltMuster('PayPal Spielwaren', '~*Spiel'), isFalse);
    });

    test('ein leeres Stichwort passt nie', () {
      const leer = Stichwort(stichwort: '', kategorie: 'Sonstiges', ziel: Importziel.haushaltsbuch);
      expect(pruefe('irgendetwas', stichworte: [leer]).kategorie, isNull);
    });
  });

  group('Ziel', () {
    test('das Ziel kommt vom Stichwort', () {
      expect(pruefe('REWE').ziel, Importziel.haushaltsbuch);
      expect(pruefe('Stadtwerke Abschlag').ziel, Importziel.zahlungen);
      expect(pruefe('Stadtwerke Abschlag').status, Importstatus.neuZahlungen);
    });

    test('auch bei von Hand gewählter Kategorie bleibt das Ziel des Stichworts', () {
      expect(pruefe('Stadtwerke Abschlag', manuell: 'Wohnen').ziel, Importziel.zahlungen);
    });

    test('ohne Stichwort gehen Kreditraten zu den Zahlungen, alles andere ins Haushaltsbuch', () {
      expect(pruefe('Dauerauftrag 4711', manuell: 'Kreditraten').ziel, Importziel.zahlungen);
      expect(pruefe('Dauerauftrag 4711', manuell: 'Wohnen').ziel, Importziel.haushaltsbuch);
      expect(pruefe('Dauerauftrag 4711').ziel, Importziel.haushaltsbuch);
    });

    test('ein von Hand gewähltes Ziel geht vor (Ergänzung der App)', () {
      final p = pruefe('Stadtwerke Erstattung', betrag: 40, ziel: Importziel.haushaltsbuch);
      expect(p.ziel, Importziel.haushaltsbuch);
      expect(p.status, Importstatus.neuHaushaltsbuch);
      expect(pruefe('REWE', ziel: Importziel.zahlungen).status, Importstatus.neuZahlungen);
    });
  });

  group('Bereits erfasst', () {
    test('gleiches Datum und gleicher Betrag im Haushaltsbuch', () {
      final p = pruefe('REWE', betrag: -84.37, buchungen: [(datum: tag, betrag: 84.37)]);
      expect(p.status, Importstatus.bereitsErfasst);
      // Die Kategorie bleibt trotzdem sichtbar.
      expect(p.kategorie, 'Lebensmittel');
    });

    test('gleiches Datum und gleicher Betrag bei den Zahlungen', () {
      final p = pruefe('Stadtwerke', betrag: -95, zahlungen: [(datum: tag, betrag: 95)]);
      expect(p.status, Importstatus.bereitsErfasst);
    });

    test('anderer Tag oder anderer Betrag ist neu', () {
      final gestern = DateTime.utc(2026, 12, 1);
      expect(
        pruefe('REWE', betrag: -84.37, buchungen: [(datum: gestern, betrag: 84.37)]).status,
        Importstatus.neuHaushaltsbuch,
      );
      expect(
        pruefe('REWE', betrag: -84.37, buchungen: [(datum: tag, betrag: 84.38)]).status,
        Importstatus.neuHaushaltsbuch,
      );
    });

    test('geht vor „Kategorie fehlt“', () {
      final p = pruefe('Unbekannt', betrag: -12, buchungen: [(datum: tag, betrag: 12)]);
      expect(p.status, Importstatus.bereitsErfasst);
    });

    test('der Schlüssel vergleicht Tag und Betrag in Cent', () {
      final schluessel = dublettenschluessel(tag, 84.37);
      expect(dublettenschluessel(tag, 84.3700001), schluessel);
      expect(dublettenschluessel(DateTime.utc(2026, 12, 1), 84.37), isNot(schluessel));
      expect(dublettenschluessel(tag, 84.38), isNot(schluessel));
      // Die Uhrzeit zählt nicht mit.
      expect(dublettenschluessel(DateTime.utc(2026, 12, 2, 18, 30), 84.37), schluessel);
    });

    test('die Übersicht zählt jede Zeile genau einmal', () {
      final rechnung = Kontoimport.berechne(
        umsaetze: [
          Umsatz(buchungstag: tag, text: 'REWE', betrag: -10),
          Umsatz(buchungstag: tag, text: 'Stadtwerke', betrag: -20),
          Umsatz(buchungstag: tag, text: 'Unbekannt', betrag: -30),
          Umsatz(buchungstag: tag, text: 'REWE', betrag: -40),
        ],
        stichworte: const [lebensmittel, energie],
        buchungen: [(datum: tag, betrag: 40)],
        zahlungen: const [],
      );
      expect((rechnung.neu, rechnung.ohneKategorie, rechnung.bereitsErfasst), (2, 1, 1));
    });
  });

  group('Erneutes Einlesen', () {
    Umsatz u(String text, double betrag, [int tagImMonat = 2]) =>
        Umsatz(buchungstag: DateTime.utc(2026, 12, tagImMonat), text: text, betrag: betrag);

    test('was schon in der Liste steht, kommt nicht doppelt hinein', () {
      final neu = neueUmsaetze(
        [u('REWE', -10), u('EDEKA', -20), u('ARAL', -30)],
        [u('REWE', -10), u('ARAL', -30)],
      );
      expect([for (final n in neu) n.text], ['EDEKA']);
    });

    test('Tag, Text und Betrag müssen übereinstimmen', () {
      final neu = neueUmsaetze(
        [u('REWE', -10), u('REWE', -10, 3), u('REWE Markt', -10), u('REWE', -11)],
        [u('REWE', -10)],
      );
      expect(neu, hasLength(3));
    });

    test('zwei gleiche Einkäufe am selben Tag bleiben zwei', () {
      final zwei = [u('Bäcker', -3.5), u('Bäcker', -3.5)];
      expect(neueUmsaetze(zwei, const []), hasLength(2));
      expect(neueUmsaetze(zwei, [u('Bäcker', -3.5)]), hasLength(1));
      expect(neueUmsaetze(zwei, [u('Bäcker', -3.5), u('Bäcker', -3.5)]), isEmpty);
    });
  });

  group('Zuordnung einer Zahlung', () {
    final ziele = zahlungszieleAus(mappe);
    String? vorschlag(String text) => zuordnungsvorschlag(text, ziele)?.name;

    test('die Zahlungen der Mappe finden ihren Vertrag und ihren Kredit', () {
      expect(vorschlag('Stadtwerke Musterstadt Abschlag Strom'), 'Strom');
      final kredit = zuordnungsvorschlag('Musterbank Rate Autokredit', ziele)!;
      expect((kredit.name, kredit.kredit), ('Autokredit', true));
    });

    test('der Name im Text genügt, Groß- und Kleinschreibung sind egal', () {
      expect(vorschlag('LASTSCHRIFT FITNESSSTUDIO BEITRAG'), 'Fitnessstudio');
    });

    test('ohne Namen entscheidet der Anbieter, wenn er eindeutig ist', () {
      expect(vorschlag('NetSpeed DSL Rechnung 12/2026'), 'Internet & Festnetz');
      // Zwei Verträge beim selben Anbieter: kein Vorschlag.
      expect(vorschlag('Sicher Versicherung AG Beitrag'), isNull);
      // Der Name entscheidet auch dann.
      expect(vorschlag('Sicher Versicherung AG Hausratversicherung'), 'Hausratversicherung');
    });

    test('kein Treffer, kein Vorschlag', () {
      expect(vorschlag('Unbekannter Empfänger'), isNull);
      expect(zuordnungsvorschlag('Strom', const []), isNull);
    });

    /// Die Ziele der Mappe, bei denen der Vertrag [name] am [ende] endet.
    List<Zahlungsziel> mitEnde(String name, DateTime ende) => [
          for (final z in ziele)
            z.name == name
                ? Zahlungsziel(
                    name: z.name,
                    anbieter: z.anbieter,
                    kredit: z.kredit,
                    endetAm: ende,
                    nummer: z.nummer,
                  )
                : z,
        ];

    test('nach seinem Ende schlägt die App einen Vertrag nicht mehr vor', () {
      final beendet = mitEnde('Strom', DateTime.utc(2026, 10, 31));
      String? am(DateTime buchungstag) => zuordnungsvorschlag(
            'Stadtwerke Musterstadt Abschlag Strom',
            beendet,
            buchungstag: buchungstag,
          )?.name;

      expect(am(DateTime.utc(2026, 10, 31)), 'Strom');
      expect(am(DateTime.utc(2026, 11, 15)), isNull);
      // Ohne Buchungstag wird nicht gefiltert.
      expect(
        zuordnungsvorschlag('Stadtwerke Musterstadt Abschlag Strom', beendet)?.name,
        'Strom',
      );
    });

    test('ist einer von zwei Verträgen desselben Anbieters beendet, gilt der andere', () {
      final beendet = mitEnde('Hausratversicherung', DateTime.utc(2026, 6, 30));
      expect(zuordnungsvorschlag('Sicher Versicherung AG Beitrag', beendet), isNull);
      expect(
        zuordnungsvorschlag(
          'Sicher Versicherung AG Beitrag',
          beendet,
          buchungstag: DateTime.utc(2026, 12, 3),
        )?.name,
        'Privathaftpflicht',
      );
    });

    test('ohne Name und Anbieter entscheidet die Vertragsnummer – sie überstimmt beide nie', () {
      expect(vorschlag('Abbuchung ST-48213'), 'Strom');
      expect(vorschlag('Fitnessstudio ST-48213'), 'Fitnessstudio');
      expect(vorschlag('NetSpeed DSL ST-48213'), 'Internet & Festnetz');
    });

    test('die Nummer trifft nur als eigenes Wort und nur mit genug Zeichen', () {
      expect(vorschlag('Lastschrift ST-48213 Dez'), 'Strom');
      expect(vorschlag('Lastschrift st-48213 Dez'), 'Strom');
      expect(vorschlag('Lastschrift XST-48213'), isNull);
      expect(vorschlag('Lastschrift ÄST-48213'), isNull);
      expect(vorschlag('Lastschrift ST-482130'), isNull);

      Zahlungsziel ziel(String name, String nummer) =>
          Zahlungsziel(name: name, kredit: false, nummer: nummer);
      String? mit(String text, List<Zahlungsziel> liste) =>
          zuordnungsvorschlag(text, liste)?.name;

      final ziffern = [ziel('Gas', '123456')];
      expect(mit('Vertrag 123456', ziffern), 'Gas');
      expect(mit('IBAN DE89123456780', ziffern), isNull);
      expect(mit('Kunde 12345', [ziel('Gas', '12345')]), isNull);
      expect(mit('Jahr 2024', [ziel('Gas', '2024')]), isNull);
      expect(mit('Beitrag SF1 Januar', [ziel('Verein', 'SF1')]), isNull);
      expect(mit('Beitrag SF-1 Januar', [ziel('Verein', 'SF-1')]), 'Verein');
      expect(mit('Beitrag SF-1 Januar', [ziel('Verein', ' SF-1 ')]), 'Verein');
      // Treffen zwei Ziele, gibt es keinen Vorschlag – gleich ob mit gleicher
      // oder verschiedener Nummer.
      expect(mit('Vertrag 123456', [ziel('Gas', '123456'), ziel('Wasser', '123456')]), isNull);
      expect(
        mit('Vertrag 123456 und AB-1234', [ziel('Gas', '123456'), ziel('Wasser', 'AB-1234')]),
        isNull,
      );
      // Kredite haben keine Nummer.
      expect([for (final z in ziele) if (z.kredit) z.nummer], everyElement(''));
      expect([for (final z in ziele) if (z.kredit) z], isNotEmpty);
    });

    test('mit den Nummern der Mappe bleibt jeder Vorschlag der Importzeilen gleich', () {
      final ohneNummer = [
        for (final z in ziele)
          Zahlungsziel(name: z.name, anbieter: z.anbieter, kredit: z.kredit, endetAm: z.endetAm),
      ];
      expect([for (final z in ziele) if (!z.kredit) z.nummer], contains('ST-48213'));
      final umsaetze = umsaetzeAus(mappe);
      expect(umsaetze, hasLength(sollZeilen.length));
      for (final u in umsaetze) {
        for (final tag in [null, u.buchungstag]) {
          expect(
            zuordnungsvorschlag(u.text, ziele, buchungstag: tag)?.name,
            zuordnungsvorschlag(u.text, ohneNummer, buchungstag: tag)?.name,
            reason: u.text,
          );
        }
      }
    });

    test('ein beendeter Vertrag kommt auch über seine Nummer nicht', () {
      final beendet = mitEnde('Strom', DateTime.utc(2026, 10, 31));
      String? am(DateTime buchungstag) =>
          zuordnungsvorschlag('Abbuchung ST-48213', beendet, buchungstag: buchungstag)?.name;

      expect(am(DateTime.utc(2026, 10, 31)), 'Strom');
      expect(am(DateTime.utc(2026, 11, 15)), isNull);
    });
  });

  group('Startliste', () {
    test('die Stichwörter der App sind die der Mappe – ohne die Beispiel-Anbieter', () {
      final ausMappe = [
        for (final s in stichworteAus(mappe))
          if (!const {'StreamFlix', 'FitPoint'}.contains(s.stichwort))
            (stichwort: s.stichwort, kategorie: s.kategorie, ziel: s.ziel.bezeichnung),
      ];
      expect(stichwortliste, ausMappe);
      expect(stichwortliste, hasLength(20));
      expect(stichworteAus(mappe), hasLength(22));
    });

    test('jedes Ziel der Startliste ist bekannt', () {
      for (final s in stichwortliste) {
        expect(Importziel.von(s.ziel), isNotNull, reason: s.stichwort);
      }
    });
  });
}
