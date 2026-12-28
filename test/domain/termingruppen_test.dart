import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/termine/termingruppen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const aus = Gruppenwahl.nichtErinnern();
  Gruppenwahl vorlauf(int tage) => Gruppenwahl.vorlauf(tage);

  group('Gruppen', () {
    test('acht Gruppen in fester Reihenfolge mit Schlüssel, Titel und Hilfszeile', () {
      expect(
        [for (final g in Termingruppe.values) (g.schluessel, g.titel, g.inhalt)],
        [
          ('kuendigungen', 'Kündigungen', 'Fristen und Sonderkündigungen'),
          ('vertraege', 'Vertragsende und Beiträge', 'Vertrag endet, Beitrag fällig'),
          ('preise', 'Preise', 'Preisgarantie, Preiswechsel'),
          ('ablesungen', 'Ablesungen und Vorräte', 'Zählerstände, Nachbestellen'),
          ('kredite', 'Kredite und Baufinanzierung', 'Letzte Rate, Zinsbindung'),
          ('steuer', 'Steuer und Nebenkosten', 'Erklärung, Vorauszahlung, Bescheid'),
          (
            'einnahmen_ausgaben',
            'Einnahmen und Ausgaben',
            'Zahltage, Sparziele, Weiteranträge',
          ),
          ('eigene', 'Eigene Termine', 'Alles, was du selbst einträgst'),
        ],
      );
    });

    test('Schlüssel sind eindeutig und nur aus Kleinbuchstaben und „_“', () {
      final schluessel = [for (final g in Termingruppe.values) g.schluessel];
      expect(schluessel.toSet(), hasLength(Termingruppe.values.length));
      for (final s in schluessel) {
        expect(s, matches(RegExp(r'^[a-z_]+$')), reason: s);
      }
    });

    test('Feldnamen und Hilfszeilen passen einzeilig in ihr Feld', () {
      for (final g in Termingruppe.values) {
        expect(g.titel.length, lessThanOrEqualTo(27), reason: g.titel);
        expect(g.inhalt.length, lessThanOrEqualTo(34), reason: g.inhalt);
      }
    });
  });

  group('gruppeVon', () {
    // Jede Art steht hier einzeln, damit eine verschobene Zuordnung auffällt.
    const erwartet = {
      Terminart.kuendigungsfrist: Termingruppe.kuendigungen,
      Terminart.vertragsende: Termingruppe.vertraege,
      Terminart.sonderkuendigungVertrag: Termingruppe.kuendigungen,
      Terminart.letzteRate: Termingruppe.kredite,
      Terminart.abrechnung: Termingruppe.einnahmenAusgaben,
      Terminart.zaehlerablesung: Termingruppe.ablesungen,
      Terminart.bestandsablesung: Termingruppe.ablesungen,
      Terminart.ablesungZumPreiswechsel: Termingruppe.preise,
      Terminart.sonderkuendigungZaehler: Termingruppe.kuendigungen,
      Terminart.preisgarantie: Termingruppe.preise,
      Terminart.nachbestellen: Termingruppe.ablesungen,
      Terminart.vorratAufgebraucht: Termingruppe.ablesungen,
      Terminart.einwendungsfrist: Termingruppe.steuer,
      Terminart.endeZinsbindung: Termingruppe.kredite,
      Terminart.forwardDarlehen: Termingruppe.kredite,
      Terminart.steuererklaerung: Termingruppe.steuer,
      Terminart.sparziel: Termingruppe.einnahmenAusgaben,
      Terminart.eigener: Termingruppe.eigene,
      Terminart.beitragFaellig: Termingruppe.vertraege,
      Terminart.einnahmeFaellig: Termingruppe.einnahmenAusgaben,
      Terminart.ausgabeFaellig: Termingruppe.einnahmenAusgaben,
      Terminart.einnahmeEndet: Termingruppe.einnahmenAusgaben,
      Terminart.ausgabeEndet: Termingruppe.einnahmenAusgaben,
      Terminart.bescheidPruefen: Termingruppe.steuer,
      Terminart.steuernachzahlung: Termingruppe.steuer,
      Terminart.steuervorauszahlung: Termingruppe.steuer,
      Terminart.weiterantrag: Termingruppe.einnahmenAusgaben,
      Terminart.abrechnungszugang: Termingruppe.steuer,
      Terminart.beschlussPruefen: Termingruppe.steuer,
      Terminart.abrechnungsjahrEndet: Termingruppe.ablesungen,
      Terminart.jahresrechnungErwartet: Termingruppe.ablesungen,
    };

    test('jede Terminart gehört zu genau der erwarteten Gruppe', () {
      expect(erwartet, hasLength(Terminart.values.length));
      for (final art in Terminart.values) {
        expect(gruppeVon(art), erwartet[art], reason: art.name);
      }
    });

    test('jede Gruppe umfasst eine bis sieben Arten', () {
      final anzahl = {
        for (final g in Termingruppe.values)
          g: Terminart.values.where((a) => gruppeVon(a) == g).length,
      };
      expect(anzahl, {
        Termingruppe.kuendigungen: 3,
        Termingruppe.vertraege: 2,
        Termingruppe.preise: 2,
        Termingruppe.ablesungen: 6,
        Termingruppe.kredite: 3,
        Termingruppe.steuer: 7,
        Termingruppe.einnahmenAusgaben: 7,
        Termingruppe.eigene: 1,
      });
    });

    test('ein Eintrag ohne Art hat keine Gruppe', () {
      final eintrag = Termineintrag(
        quelle: Terminquelle.zaehler,
        datum: DateTime.utc(2026, 12, 20),
        bezeichnung: 'Zählerablesung: Strom',
      );

      expect(eintrag.gruppe, isNull);
    });

    test('die Konstruktoren liefern die Gruppe ihrer Art', () {
      final tag = DateTime.utc(2026, 12, 20);

      expect(
        Termineintrag.sonderkuendigung(zaehler: 'Gas', datum: tag).gruppe,
        Termingruppe.kuendigungen,
      );
      expect(
        Termineintrag.ablesungZumPreiswechsel(zaehler: 'Strom', datum: tag).gruppe,
        Termingruppe.preise,
      );
      expect(
        Termineintrag.eigener(id: 1, datum: tag, termin: 'TÜV', bereich: 'Mobilität').gruppe,
        Termingruppe.eigene,
      );
      expect(
        Termineintrag.beitragFaellig(vertragId: 2, vertrag: 'Hausrat', betrag: 90, datum: tag)
            .gruppe,
        Termingruppe.vertraege,
      );
      expect(
        Termineintrag.postenEndet(ausgabe: true, postenId: 3, bezeichnung: 'Miete', datum: tag)
            .gruppe,
        Termingruppe.einnahmenAusgaben,
      );
      expect(
        const Termineintrag.einwendungsfrist(null).gruppe,
        Termingruppe.steuer,
      );
    });
  });

  group('Gruppenwahl', () {
    test('gleich ist, was gleich viele Tage oder beides „nicht erinnern“ meint', () {
      expect(vorlauf(7), vorlauf(7));
      expect(vorlauf(7).hashCode, vorlauf(7).hashCode);
      expect(const Gruppenwahl.nichtErinnern(), const Gruppenwahl.nichtErinnern());
      expect(
        const Gruppenwahl.nichtErinnern().hashCode,
        const Gruppenwahl.nichtErinnern().hashCode,
      );
      expect(vorlauf(7), isNot(vorlauf(14)));
      expect(vorlauf(0), isNot(aus));
    });

    test('nur „nicht erinnern“ hat keine Tage', () {
      expect(aus.nichtErinnern, isTrue);
      expect(aus.tage, isNull);
      expect(vorlauf(0).nichtErinnern, isFalse);
      expect(vorlauf(0).tage, 0);
    });
  });

  group('lieseGruppenwahl', () {
    test('leer heißt: keine Gruppe mit eigener Wahl', () {
      expect(lieseGruppenwahl(''), isEmpty);
    });

    test('liest Vorlauf und „aus“', () {
      expect(lieseGruppenwahl('kuendigungen=60'), {Termingruppe.kuendigungen: vorlauf(60)});
      expect(lieseGruppenwahl('kuendigungen=30;ablesungen=aus;eigene=0'), {
        Termingruppe.kuendigungen: vorlauf(30),
        Termingruppe.ablesungen: aus,
        Termingruppe.eigene: vorlauf(0),
      });
      expect(
        lieseGruppenwahl('einnahmen_ausgaben=14'),
        {Termingruppe.einnahmenAusgaben: vorlauf(14)},
      );
    });

    test('übergeht Unbekanntes und Kaputtes, Leerzeichen und Großschreibung zählen nicht', () {
      expect(
        lieseGruppenwahl(
          ' Eigene = 14 ;;AbLesungen=AUS;steuer=-3;kredite=400;preise;x=7;vertraege=abc',
        ),
        {Termingruppe.eigene: vorlauf(14), Termingruppe.ablesungen: aus},
      );
    });

    test('bei doppelter Gruppe gilt die letzte gültige Angabe', () {
      expect(lieseGruppenwahl('eigene=7;eigene=aus'), {Termingruppe.eigene: aus});
      expect(lieseGruppenwahl('eigene=aus;eigene=7'), {Termingruppe.eigene: vorlauf(7)});
      expect(lieseGruppenwahl('eigene=7;eigene=zehn'), {Termingruppe.eigene: vorlauf(7)});
    });

    test('Zahlen nur dezimal, ohne Vorzeichen und höchstens 365', () {
      for (final text in [
        '=;;=7',
        'kuendigungen=7,5',
        'kuendigungen=7.5',
        'kuendigungen=0x1e',
        'kuendigungen=+7',
        'kuendigungen=-0',
        'kuendigungen=1e2',
        'kuendigungen=',
        'kuendigungen',
        'eigene=366',
        'eigene=1000',
        // Höchstens drei Ziffern, auch wenn der Wert klein ist.
        'eigene=0007',
        'eigene=7 7',
        'eigenes=7',
        'einnahmenAusgaben=7',
      ]) {
        expect(lieseGruppenwahl(text), isEmpty, reason: text);
      }
      expect(lieseGruppenwahl('kredite=007'), {Termingruppe.kredite: vorlauf(7)});
      expect(hoechsterVorlauf, 365);
      expect(lieseGruppenwahl('eigene=365'), {Termingruppe.eigene: vorlauf(365)});
      expect(lieseGruppenwahl('eigene=000'), {Termingruppe.eigene: vorlauf(0)});
    });

    test('wirft nie', () {
      for (final text in [
        ';',
        '=',
        '==',
        'eigene==7',
        'kuendigungen=0x1e;steuer=+7;preise=7,5',
        'Ä=ß;Grüße=aus',
        '\u0000=\u0000',
        ' ; ; ',
        'eigene=99999999999999999999999',
      ]) {
        expect(() => lieseGruppenwahl(text), returnsNormally, reason: text);
      }
      expect(lieseGruppenwahl('kuendigungen=0x1e;steuer=+7;preise=7,5'), isEmpty);
    });
  });

  group('schreibeGruppenwahl', () {
    test('ohne eigene Wahl entsteht ein leerer Text', () {
      expect(schreibeGruppenwahl({}), '');
    });

    test('schreibt in der Reihenfolge der Gruppen, ohne Leerzeichen', () {
      expect(
        schreibeGruppenwahl({
          Termingruppe.eigene: vorlauf(0),
          Termingruppe.kuendigungen: vorlauf(30),
          Termingruppe.ablesungen: aus,
        }),
        'kuendigungen=30;ablesungen=aus;eigene=0',
      );
      expect(
        schreibeGruppenwahl({Termingruppe.einnahmenAusgaben: vorlauf(365)}),
        'einnahmen_ausgaben=365',
      );
    });

    test('führende Nullen fallen beim Schreiben weg', () {
      expect(schreibeGruppenwahl(lieseGruppenwahl('kredite=007')), 'kredite=7');
    });

    test('Hin- und Rückweg ergeben dieselbe Wahl', () {
      final stichprobe = <Map<Termingruppe, Gruppenwahl>>[
        {},
        {Termingruppe.kuendigungen: vorlauf(60)},
        {for (final g in Termingruppe.values) g: aus},
        {
          for (final (i, g) in Termingruppe.values.indexed)
            g: vorlauf([0, 1, 3, 7, 14, 30, 60, 365][i]),
        },
        {
          Termingruppe.steuer: vorlauf(45),
          Termingruppe.preise: aus,
          Termingruppe.eigene: vorlauf(0),
        },
      ];
      for (final wahl in stichprobe) {
        expect(lieseGruppenwahl(schreibeGruppenwahl(wahl)), wahl);
      }
    });
  });
}
