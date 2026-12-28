// Art, Kennung und Anlass der Termine: daran erkennt die App einen abgehakten
// Termin wieder, auch wenn er umbenannt wird oder sein Datum wandert.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

/// Je Art ein Eintrag aus ihrem Konstruktor, mit Nummer der Quelle und Datum.
final jeArt = <Terminart, Termineintrag>{
  Terminart.kuendigungsfrist: Termineintrag.kuendigungsfrist(
    vertrag: 'Strom',
    aktiv: true,
    kuendigenBis: tag(2027, 4, 30),
    vertragId: 3,
    kuendbaresEnde: tag(2027, 5, 31),
  ),
  Terminart.vertragsende:
      Termineintrag.vertragsende(vertrag: 'Zeitschrift', datum: tag(2027, 2, 28), vertragId: 4),
  Terminart.sonderkuendigungVertrag: Termineintrag.sonderkuendigungVertrag(
    vertrag: 'Kfz-Versicherung',
    datum: tag(2027, 2, 1),
    vertragId: 5,
    erhoehungAb: tag(2027, 3, 1),
  ),
  Terminart.letzteRate: Termineintrag.letzteRate(
    kredit: 'Autokredit',
    laeuft: true,
    voraussichtlichesEnde: tag(2027, 6, 30),
    kreditId: 6,
  ),
  Terminart.abrechnung: Termineintrag.abrechnung(
    name: 'Nebenkostenabrechnung',
    beruecksichtigen: true,
    faelligAm: tag(2027, 4, 15),
    abrechnungId: 7,
  ),
  Terminart.zaehlerablesung:
      Termineintrag.zaehlerablesung(zaehler: 'Strom', naechste: tag(2027, 1, 10), zaehlerId: 8),
  Terminart.bestandsablesung:
      Termineintrag.bestandsablesung(vorrat: 'Heizöl', naechste: tag(2027, 1, 10), zaehlerId: 9),
  Terminart.ablesungZumPreiswechsel: Termineintrag.ablesungZumPreiswechsel(
    zaehler: 'Gas',
    datum: tag(2027, 1, 1),
    zaehlerId: 10,
  ),
  Terminart.sonderkuendigungZaehler:
      Termineintrag.sonderkuendigung(zaehler: 'Gas', datum: tag(2026, 12, 31), zaehlerId: 10),
  Terminart.preisgarantie:
      Termineintrag.preisgarantie(zaehler: 'Gas', datum: tag(2027, 9, 30), zaehlerId: 10),
  Terminart.nachbestellen:
      Termineintrag.nachbestellen(vorrat: 'Heizöl', datum: tag(2027, 3, 1), zaehlerId: 9),
  Terminart.vorratAufgebraucht:
      Termineintrag.vorratAufgebraucht(vorrat: 'Pellets', datum: tag(2027, 3, 1), zaehlerId: 11),
  Terminart.einwendungsfrist: Termineintrag.einwendungsfrist(tag(2027, 8, 14)),
  Terminart.endeZinsbindung: Termineintrag.endeZinsbindung(aktiv: true, ende: tag(2031, 6, 30)),
  Terminart.forwardDarlehen: Termineintrag.forwardDarlehen(
    aktiv: true,
    vergleichAb: tag(2028, 6, 30),
    endeZinsbindung: tag(2031, 6, 30),
  ),
  Terminart.steuererklaerung: Termineintrag.steuererklaerung(
    steuerjahr: 2026,
    kennung: '2026',
    frist: tag(2027, 8, 2),
    zusatz: 'Pflichtabgabe – Renten neben dem Lohn',
  ),
  Terminart.sparziel:
      Termineintrag.sparziel(name: 'Notgroschen', zieldatum: tag(2027, 12, 31), sparzielId: 12),
  Terminart.eigener: Termineintrag.eigener(
    id: 13,
    datum: tag(2026, 12, 31),
    termin: 'Freistellungsauftrag prüfen',
    bereich: 'Steuer',
  ),
  Terminart.beitragFaellig: Termineintrag.beitragFaellig(
    vertragId: 5,
    vertrag: 'Kfz-Versicherung',
    betrag: 540,
    datum: tag(2027, 1, 2),
  ),
  Terminart.einnahmeFaellig: Termineintrag.postenFaellig(
    ausgabe: false,
    postenId: 14,
    bezeichnung: 'Weihnachtsgeld',
    betrag: 1250.5,
    datum: tag(2027, 11, 30),
  ),
  Terminart.ausgabeFaellig: Termineintrag.postenFaellig(
    ausgabe: true,
    postenId: 15,
    bezeichnung: 'Kfz-Steuer',
    betrag: 180,
    datum: tag(2027, 3, 15),
  ),
  Terminart.einnahmeEndet: Termineintrag.postenEndet(
    ausgabe: false,
    postenId: 16,
    bezeichnung: 'Nebenjob',
    datum: tag(2027, 6, 30),
  ),
  Terminart.ausgabeEndet: Termineintrag.postenEndet(
    ausgabe: true,
    postenId: 17,
    bezeichnung: 'Ratenkauf',
    datum: tag(2027, 6, 30),
  ),
  Terminart.bescheidPruefen: Termineintrag.bescheidPruefen(
    steuerjahr: 2026,
    kennung: '2026/1',
    name: 'Markus',
    bescheidVom: tag(2027, 5, 5),
    tag: tag(2027, 6, 10),
  ),
  Terminart.steuernachzahlung: Termineintrag.steuernachzahlung(
    steuerjahr: 2026,
    kennung: '2026/2',
    name: 'Petra',
    bescheidVom: tag(2027, 5, 5),
    zahltag: tag(2027, 6, 14),
    betrag: 450,
  ),
  Terminart.steuervorauszahlung: Termineintrag.steuervorauszahlung(
    vorauszahlungId: 12,
    steuerjahr: 2027,
    bezeichnung: 'Steuervorauszahlung 2027 (275,00 €)',
    tag: tag(2027, 3, 10),
  ),
  Terminart.weiterantrag: Termineintrag.weiterantrag(
    bewilligungId: 3,
    bezeichnung: 'Weiterantrag Wohngeld – bewilligt bis 31.05.2027',
    tag: tag(2027, 4, 1),
    bewilligtBis: tag(2027, 5, 31),
  ),
  Terminart.abrechnungszugang: Termineintrag.abrechnungszugang(
    bezeichnung: 'Nebenkostenabrechnung 2026 muss zugehen bis',
    frist: tag(2027, 12, 31),
    kennung: '1/beides',
  ),
  Terminart.beschlussPruefen: Termineintrag.beschlussPruefen(
    bezeichnung: 'Beschluss zur Jahresabrechnung prüfen',
    klageBis: tag(2027, 6, 21),
    beschlussAm: tag(2027, 5, 20),
    abrechnungId: 2,
  ),
  Terminart.abrechnungsjahrEndet: Termineintrag.abrechnungsjahrEndet(
    zaehler: 'Strom',
    ende: tag(2026, 12, 31),
    zaehlerId: 8,
  ),
  Terminart.jahresrechnungErwartet: Termineintrag.jahresrechnungErwartet(
    zaehler: 'Strom',
    erwartetBis: tag(2027, 2, 11),
    ende: tag(2026, 12, 31),
    zaehlerId: 8,
  ),
};

void main() {
  group('Terminart', () {
    test('die Namen stehen fest, weil sie in der Datenbank stehen', () {
      expect([for (final a in Terminart.values) a.name], [
        'kuendigungsfrist',
        'vertragsende',
        'sonderkuendigungVertrag',
        'letzteRate',
        'abrechnung',
        'zaehlerablesung',
        'bestandsablesung',
        'ablesungZumPreiswechsel',
        'sonderkuendigungZaehler',
        'preisgarantie',
        'nachbestellen',
        'vorratAufgebraucht',
        'einwendungsfrist',
        'endeZinsbindung',
        'forwardDarlehen',
        'steuererklaerung',
        'sparziel',
        'eigener',
        'beitragFaellig',
        'einnahmeFaellig',
        'ausgabeFaellig',
        'einnahmeEndet',
        'ausgabeEndet',
        'bescheidPruefen',
        'steuernachzahlung',
        'steuervorauszahlung',
        'weiterantrag',
        'abrechnungszugang',
        'beschlussPruefen',
        'abrechnungsjahrEndet',
        'jahresrechnungErwartet',
      ]);
    });

    test('abhakbar sind genau die Termine, die sich nicht von selbst erledigen', () {
      expect(
        {for (final a in Terminart.values) if (a.abhakbar) a},
        {
          Terminart.kuendigungsfrist,
          Terminart.sonderkuendigungVertrag,
          Terminart.abrechnung,
          Terminart.sonderkuendigungZaehler,
          Terminart.preisgarantie,
          Terminart.einwendungsfrist,
          Terminart.endeZinsbindung,
          Terminart.forwardDarlehen,
          Terminart.steuererklaerung,
          Terminart.eigener,
          Terminart.bescheidPruefen,
          Terminart.steuernachzahlung,
          Terminart.steuervorauszahlung,
          Terminart.weiterantrag,
          Terminart.abrechnungszugang,
          Terminart.beschlussPruefen,
        },
      );
    });

    test('jeder Konstruktor setzt seine Art, und die Art hat seine Quelle', () {
      expect(jeArt.keys.toSet(), Terminart.values.toSet());
      for (final MapEntry(key: art, value: e) in jeArt.entries) {
        expect(e.art, art, reason: e.bezeichnung);
        expect(art.quelle, e.quelle, reason: e.bezeichnung);
      }
    });

    test('die Quellen „Einnahmen & Ausgaben“ und „Zuschüsse“ stehen in dieser Reihenfolge hinten',
        () {
      expect(Terminquelle.values.last, Terminquelle.zuschuesse);
      expect(Terminquelle.zuschuesse.index, 11);
      expect(Terminquelle.zuschuesse.bereich, 'Zuschüsse');
      expect(Terminquelle.posten.index, 10);
      expect(Terminquelle.posten.bereich, 'Einnahmen & Ausgaben');
    });
  });

  group('Kennung und Anlass', () {
    test('je Konstruktor: Nummer der Quelle und Tag des Anlasses', () {
      expect({for (final MapEntry(key: art, value: e) in jeArt.entries) art: e.schluessel}, {
        Terminart.kuendigungsfrist: (
          art: Terminart.kuendigungsfrist,
          kennung: '3',
          anlass: '2027-05-31',
        ),
        Terminart.vertragsende: (art: Terminart.vertragsende, kennung: '4', anlass: '2027-02-28'),
        Terminart.sonderkuendigungVertrag: (
          art: Terminart.sonderkuendigungVertrag,
          kennung: '5',
          anlass: '2027-03-01',
        ),
        Terminart.letzteRate: (art: Terminart.letzteRate, kennung: '6', anlass: ''),
        Terminart.abrechnung: (art: Terminart.abrechnung, kennung: '7', anlass: '2027-04-15'),
        Terminart.zaehlerablesung: (art: Terminart.zaehlerablesung, kennung: '8', anlass: ''),
        Terminart.bestandsablesung: (art: Terminart.bestandsablesung, kennung: '9', anlass: ''),
        Terminart.ablesungZumPreiswechsel: (
          art: Terminart.ablesungZumPreiswechsel,
          kennung: '10',
          anlass: '2027-01-01',
        ),
        Terminart.sonderkuendigungZaehler: (
          art: Terminart.sonderkuendigungZaehler,
          kennung: '10',
          anlass: '2026-12-31',
        ),
        Terminart.preisgarantie: (
          art: Terminart.preisgarantie,
          kennung: '10',
          anlass: '2027-09-30',
        ),
        Terminart.nachbestellen: (art: Terminart.nachbestellen, kennung: '9', anlass: ''),
        Terminart.vorratAufgebraucht: (
          art: Terminart.vorratAufgebraucht,
          kennung: '11',
          anlass: '',
        ),
        Terminart.einwendungsfrist: (
          art: Terminart.einwendungsfrist,
          kennung: '',
          anlass: '2027-08-14',
        ),
        Terminart.endeZinsbindung: (
          art: Terminart.endeZinsbindung,
          kennung: '',
          anlass: '2031-06-30',
        ),
        Terminart.forwardDarlehen: (
          art: Terminart.forwardDarlehen,
          kennung: '',
          anlass: '2031-06-30',
        ),
        Terminart.steuererklaerung: (art: Terminart.steuererklaerung, kennung: '2026', anlass: ''),
        Terminart.sparziel: (art: Terminart.sparziel, kennung: '12', anlass: ''),
        Terminart.eigener: (art: Terminart.eigener, kennung: '13', anlass: '2026-12-31'),
        Terminart.beitragFaellig: (
          art: Terminart.beitragFaellig,
          kennung: '5',
          anlass: '2027-01-02',
        ),
        Terminart.einnahmeFaellig: (
          art: Terminart.einnahmeFaellig,
          kennung: '14',
          anlass: '2027-11-30',
        ),
        Terminart.ausgabeFaellig: (
          art: Terminart.ausgabeFaellig,
          kennung: '15',
          anlass: '2027-03-15',
        ),
        Terminart.einnahmeEndet: (
          art: Terminart.einnahmeEndet,
          kennung: '16',
          anlass: '2027-06-30',
        ),
        Terminart.ausgabeEndet: (art: Terminart.ausgabeEndet, kennung: '17', anlass: '2027-06-30'),
        Terminart.bescheidPruefen: (
          art: Terminart.bescheidPruefen,
          kennung: '2026/1',
          anlass: '2027-05-05',
        ),
        Terminart.steuernachzahlung: (
          art: Terminart.steuernachzahlung,
          kennung: '2026/2',
          anlass: '2027-05-05',
        ),
        Terminart.steuervorauszahlung: (
          art: Terminart.steuervorauszahlung,
          kennung: '12',
          anlass: '',
        ),
        Terminart.weiterantrag: (
          art: Terminart.weiterantrag,
          kennung: '3',
          anlass: '2027-05-31',
        ),
        Terminart.abrechnungszugang: (
          art: Terminart.abrechnungszugang,
          kennung: '1/beides',
          anlass: '2027-12-31',
        ),
        Terminart.beschlussPruefen: (
          art: Terminart.beschlussPruefen,
          kennung: '2',
          anlass: '2027-05-20',
        ),
        Terminart.abrechnungsjahrEndet: (
          art: Terminart.abrechnungsjahrEndet,
          kennung: '8',
          anlass: '2026-12-31',
        ),
        Terminart.jahresrechnungErwartet: (
          art: Terminart.jahresrechnungErwartet,
          kennung: '8',
          anlass: '2026-12-31',
        ),
      });
    });

    test('Vorauszahlung: fertiger Text, Steuerjahr am Eintrag, Bereich „Steuer“', () {
      final e = Termineintrag.steuervorauszahlung(
        vorauszahlungId: 2030,
        steuerjahr: 2027,
        bezeichnung: 'Steuervorauszahlung 2027 – Petra (275,00 €)',
        tag: tag(2028, 4, 18),
      );

      expect(e.bezeichnung, 'Steuervorauszahlung 2027 – Petra (275,00 €)');
      expect(e.steuerjahr, 2027);
      expect(e.kennung, '2030');
      expect(e.anlasstag, isNull);
      expect(e.datum, tag(2028, 4, 18));
      expect(e.bereich, 'Steuer');
      expect(e.hinweis, isNull);
      expect(e.toleranzTage, 0);
    });

    test('Weiterantrag: fertiger Text, Hinweis am Eintrag, Bereich „Zuschüsse“', () {
      final e = Termineintrag.weiterantrag(
        bewilligungId: 3,
        bezeichnung: 'Grundsicherung beim Sozialamt klären – bewilligt bis 31.12.2027',
        tag: tag(2027, 11, 1),
        bewilligtBis: tag(2027, 12, 31),
        hinweis: 'Im Zweifel gilt der Bescheid.',
      );

      expect(e.bezeichnung, 'Grundsicherung beim Sozialamt klären – bewilligt bis 31.12.2027');
      expect(e.hinweis, 'Im Zweifel gilt der Bescheid.');
      expect(e.steuerjahr, isNull);
      expect(e.datum, tag(2027, 11, 1));
      expect(e.anlasstag, tag(2027, 12, 31));
      expect(e.bereich, 'Zuschüsse');
      expect(jeArt[Terminart.weiterantrag]!.hinweis, isNull);
    });

    test('Steuerjahr und Hinweis trägt sonst kein Eintrag', () {
      for (final MapEntry(key: art, value: e) in jeArt.entries) {
        expect(e.steuerjahr, art == Terminart.steuervorauszahlung ? 2027 : isNull,
            reason: art.name);
        expect(e.hinweis, isNull, reason: art.name);
      }
    });

    test('ohne Nummer ist die Kennung leer, der Eintrag sonst wie bisher', () {
      final ohne = Termineintrag.kuendigungsfrist(
        vertrag: 'Strom',
        aktiv: true,
        kuendigenBis: tag(2027, 4, 30),
      );

      expect(ohne.kennung, isNull);
      expect(ohne.anlass, isNull);
      expect(ohne.schluessel, (art: Terminart.kuendigungsfrist, kennung: '', anlass: ''));
      expect(ohne.bezeichnung, 'Kündigungsfrist: Strom');
      expect(ohne.bereich, 'Verträge');
      expect(ohne.datum, tag(2027, 4, 30));
    });

    test('der allgemeine Konstruktor hat keine Art und keinen Schlüssel', () {
      final e = Termineintrag(
        quelle: Terminquelle.eigene,
        datum: tag(2026, 12, 31),
        bezeichnung: 'Test',
        eigenerTerminId: 1,
      );

      expect(e.art, isNull);
      expect(e.kennung, isNull);
      expect(e.anlasstag, isNull);
      expect(e.anlass, isNull);
      expect(e.schluessel, isNull);
    });

    test('die vorhandenen Konstruktoren bleiben ohne die neuen Angaben const', () {
      const eintraege = [
        Termineintrag.kuendigungsfrist(vertrag: 'A', aktiv: true, kuendigenBis: null),
        Termineintrag.vertragsende(vertrag: 'A', datum: null),
        Termineintrag.sonderkuendigungVertrag(vertrag: 'A', datum: null),
        Termineintrag.letzteRate(kredit: 'K', laeuft: true, voraussichtlichesEnde: null),
        Termineintrag.abrechnung(name: 'N', beruecksichtigen: true, faelligAm: null),
        Termineintrag.zaehlerablesung(zaehler: 'Z', naechste: null),
        Termineintrag.bestandsablesung(vorrat: 'V', naechste: null),
        Termineintrag.nachbestellen(vorrat: 'V', datum: null),
        Termineintrag.vorratAufgebraucht(vorrat: 'V', datum: null),
        Termineintrag.einwendungsfrist(null),
        Termineintrag.endeZinsbindung(aktiv: true, ende: null),
        Termineintrag.forwardDarlehen(aktiv: true, vergleichAb: null),
        Termineintrag.sparziel(name: 'S', zieldatum: null),
      ];

      expect([for (final e in eintraege) e.datum], everyElement(isNull));
      expect([for (final e in eintraege) e.schluessel?.kennung], everyElement(''));
    });

    test('die neuen Termine nennen den Betrag und den Bereich ihrer Quelle', () {
      final beitrag = jeArt[Terminart.beitragFaellig]!;
      final einnahme = jeArt[Terminart.einnahmeFaellig]!;
      final ausgabe = jeArt[Terminart.ausgabeFaellig]!;

      expect(beitrag.bezeichnung, 'Beitrag fällig: Kfz-Versicherung (${euro(540)})');
      expect(beitrag.bezeichnung, 'Beitrag fällig: Kfz-Versicherung (540,00\u00a0€)');
      expect(beitrag.bereich, 'Verträge');
      expect(einnahme.bezeichnung, 'Einnahme fällig: Weihnachtsgeld (${euro(1250.5)})');
      expect(ausgabe.bezeichnung, 'Ausgabe fällig: Kfz-Steuer (${euro(180)})');
      expect(jeArt[Terminart.einnahmeEndet]!.bezeichnung, 'Einnahme endet: Nebenjob');
      expect(jeArt[Terminart.ausgabeEndet]!.bezeichnung, 'Ausgabe endet: Ratenkauf');
      for (final e in [einnahme, ausgabe, jeArt[Terminart.ausgabeEndet]!]) {
        expect(e.bereich, 'Einnahmen & Ausgaben', reason: e.bezeichnung);
        expect(e.datum, e.anlasstag, reason: e.bezeichnung);
        expect(e.eigenerTerminId, isNull, reason: e.bezeichnung);
      }
    });
  });

  group('Gleicher Schlüssel – derselbe Termin', () {
    test('Kündigungsfrist: Anlass ist das kündbare Ende, nicht der Name', () {
      Vertragsfristen fristen(DateTime am, {int verlaengerung = 12}) => berechneVertragsfristen(
            beginn: tag(2025, 6, 1),
            mindestlaufzeitMonate: 24,
            verlaengerungMonate: verlaengerung,
            kuendigungsfristMonate: 1,
            aktiv: true,
            stichtag: am,
            warnfristTage: 30,
          );
      Termineintrag frist(String name, DateTime am, {int verlaengerung = 12}) {
        final f = fristen(am, verlaengerung: verlaengerung);
        return Termineintrag.kuendigungsfrist(
          vertrag: name,
          aktiv: true,
          kuendigenBis: f.kuendigenBis,
          vertragId: 3,
          kuendbaresEnde: f.naechstesKuendbaresEnde,
        );
      }

      expect(frist('Strom', tag(2026, 12, 3)).anlass, '2027-05-31');
      expect(frist('Strom', tag(2027, 4, 30)).anlass, '2027-05-31');
      expect(frist('Strom', tag(2027, 5, 1)).anlass, '2028-05-31');
      expect(
        frist('Strom neu', tag(2027, 4, 30)).schluessel,
        frist('Strom', tag(2026, 12, 3)).schluessel,
      );
      expect(frist('Strom', tag(2027, 5, 15), verlaengerung: 0).anlass, '2027-05-31');
    });

    test('Sonderkündigung beim Vertrag: das Datum wandert, die Erhöhung bleibt', () {
      Termineintrag sonder(String name, DateTime am, DateTime gueltigAb) =>
          Termineintrag.sonderkuendigungVertrag(
            vertrag: name,
            datum: sonderkuendigungstag(gueltigAb: gueltigAb, stichtag: am),
            vertragId: 5,
            erhoehungAb: gueltigAb,
          );

      final vorher = sonder('Kfz-Versicherung', tag(2026, 12, 3), tag(2027, 3, 1));
      final spaeter = sonder('Kfz', tag(2027, 2, 15), tag(2027, 3, 1));

      expect(vorher.datum, tag(2027, 2, 1));
      expect(spaeter.datum, tag(2027, 2, 28));
      expect(spaeter.schluessel, vorher.schluessel);
      expect(
        sonder('Kfz-Versicherung', tag(2026, 12, 3), tag(2028, 3, 1)).schluessel,
        isNot(vorher.schluessel),
      );
    });

    test('Zähler: anderer Name gleich, anderes Datum ein neuer Termin', () {
      for (final bau in <Termineintrag Function(String, DateTime)>[
        (name, datum) => Termineintrag.sonderkuendigung(zaehler: name, datum: datum, zaehlerId: 10),
        (name, datum) => Termineintrag.preisgarantie(zaehler: name, datum: datum, zaehlerId: 10),
      ]) {
        final alt = bau('Gas', tag(2027, 9, 30));
        expect(bau('Gas Keller', tag(2027, 9, 30)).schluessel, alt.schluessel);
        expect(bau('Gas', tag(2028, 9, 30)).schluessel, isNot(alt.schluessel));
      }
    });

    test('Einwendungsfrist: ohne Kennung, der Anlass ist die Frist', () {
      final e = Termineintrag.einwendungsfrist(tag(2027, 8, 14));

      expect(e.schluessel, (art: Terminart.einwendungsfrist, kennung: '', anlass: '2027-08-14'));
      expect(
        Termineintrag.einwendungsfrist(tag(2028, 8, 14)).schluessel,
        isNot(e.schluessel),
      );
    });

    test('Zinsbindung und Forward-Darlehen: gleicher Anlass, verschiedene Art', () {
      final ende = Termineintrag.endeZinsbindung(aktiv: true, ende: tag(2031, 6, 30));
      final forward = Termineintrag.forwardDarlehen(
        aktiv: true,
        vergleichAb: tag(2028, 6, 30),
        endeZinsbindung: tag(2031, 6, 30),
      );

      expect(forward.anlass, ende.anlass);
      expect(forward.datum, tag(2028, 6, 30));
      expect(forward.schluessel, isNot(ende.schluessel));
    });

    test('Steuererklärung: Pflicht oder freiwillig ändert nichts, das Steuerjahr schon', () {
      final pflicht = Termineintrag.steuererklaerung(
        steuerjahr: 2026,
        kennung: '2026',
        frist: tag(2027, 8, 2),
        zusatz: 'Pflichtabgabe – Lohnersatz',
      );
      final freiwillig = Termineintrag.steuererklaerung(
        steuerjahr: 2026,
        kennung: '2026',
        frist: tag(2030, 12, 31),
        zusatz: 'freiwillig',
      );
      final naechstes = Termineintrag.steuererklaerung(
        steuerjahr: 2027,
        kennung: '2027',
        frist: tag(2028, 7, 31),
        zusatz: 'Pflichtabgabe – Lohnersatz',
      );

      expect(freiwillig.schluessel, pflicht.schluessel);
      expect(naechstes.schluessel, isNot(pflicht.schluessel));
    });

    test('Steuerbescheid: ein neues Bescheiddatum ist neu, Tag und Betrag ändern nichts', () {
      Termineintrag pruefen(DateTime vom, DateTime? bis, {String kennung = '2026'}) =>
          Termineintrag.bescheidPruefen(
            steuerjahr: 2026,
            kennung: kennung,
            bescheidVom: vom,
            tag: bis,
          );
      Termineintrag zahlen(DateTime vom, DateTime bis, double betrag) =>
          Termineintrag.steuernachzahlung(
            steuerjahr: 2026,
            kennung: '2026',
            bescheidVom: vom,
            zahltag: bis,
            betrag: betrag,
          );

      final pruefung = pruefen(tag(2027, 5, 5), tag(2027, 6, 10));
      final zahlung = zahlen(tag(2027, 5, 5), tag(2027, 6, 10), 450);

      expect(pruefen(tag(2027, 5, 5), tag(2027, 6, 21)).schluessel, pruefung.schluessel);
      expect(pruefen(tag(2027, 5, 5), null).schluessel, pruefung.schluessel);
      expect(pruefen(tag(2027, 5, 6), tag(2027, 6, 10)).schluessel, isNot(pruefung.schluessel));
      expect(
        pruefen(tag(2027, 5, 5), tag(2027, 6, 10), kennung: '2026/1').schluessel,
        isNot(pruefung.schluessel),
      );
      expect(zahlen(tag(2027, 5, 5), tag(2027, 6, 14), 900).schluessel, zahlung.schluessel);
      expect(zahlen(tag(2027, 5, 6), tag(2027, 6, 10), 450).schluessel, isNot(zahlung.schluessel));
      expect(zahlung.schluessel, isNot(pruefung.schluessel));
    });

    test('Vorauszahlung: Tag und Text ändern nichts, jede Rate ist ein eigener Termin', () {
      Termineintrag rate(int id, DateTime datum, String text) => Termineintrag.steuervorauszahlung(
          vorauszahlungId: id, steuerjahr: 2027, bezeichnung: text, tag: datum);

      final alt = rate(12, tag(2027, 3, 10), 'Steuervorauszahlung 2027 (275,00 €)');

      expect(
        rate(12, tag(2027, 6, 10), 'Steuervorauszahlung 2027 (300,00 €)').schluessel,
        alt.schluessel,
      );
      expect(
        rate(13, tag(2027, 3, 10), 'Steuervorauszahlung 2027 (275,00 €)').schluessel,
        isNot(alt.schluessel),
      );
    });

    test('Weiterantrag: derselbe Schlüssel an jedem Tag, ein anderes Ende ist neu', () {
      Termineintrag antrag(DateTime datum, DateTime bis) => Termineintrag.weiterantrag(
          bewilligungId: 3, bezeichnung: 'Weiterantrag Wohngeld', tag: datum, bewilligtBis: bis);

      for (final datum in [tag(2027, 5, 1), tag(2027, 6, 30), tag(2027, 7, 31)]) {
        expect(
          antrag(datum, tag(2027, 6, 30)).schluessel,
          (art: Terminart.weiterantrag, kennung: '3', anlass: '2027-06-30'),
        );
      }
      expect(antrag(tag(2027, 5, 1), tag(2027, 7, 31)).anlass, '2027-07-31');
    });

    test('eigener Termin: anderer Text und Bereich gleich, anderes Datum neu', () {
      Termineintrag eigener(DateTime datum, String termin, String bereich) =>
          Termineintrag.eigener(id: 13, datum: datum, termin: termin, bereich: bereich);

      final alt = eigener(tag(2026, 12, 31), 'Freistellungsauftrag prüfen', 'Steuer');

      expect(eigener(tag(2026, 12, 31), 'Pauschbetrag prüfen', 'Bank').schluessel, alt.schluessel);
      expect(
        eigener(tag(2027, 1, 31), 'Freistellungsauftrag prüfen', 'Steuer').schluessel,
        isNot(alt.schluessel),
      );
    });

    test('Schlüssel vergleichen nach Wert und taugen für eine Menge', () {
      final erledigt = {
        schluesselAus(art: 'eigener', kennung: '13', anlass: '2026-12-31')!,
      };

      expect(erledigt.contains(jeArt[Terminart.eigener]!.schluessel), isTrue);
      expect(erledigt.contains(jeArt[Terminart.kuendigungsfrist]!.schluessel), isFalse);
    });
  });

  group('Anlass als Text', () {
    test('JJJJ-MM-TT mit führenden Nullen', () {
      expect(anlassText(DateTime.utc(2027, 3, 1)), '2027-03-01');
      expect(anlassText(DateTime.utc(2026, 12, 31)), '2026-12-31');
      expect(anlassText(DateTime.utc(999, 1, 9)), '0999-01-09');
    });

    test('eine Uhrzeit am Tag ändert den Anlass nicht', () {
      expect(anlassText(DateTime.utc(2027, 3, 1, 23, 59)), '2027-03-01');
      final eigener = Termineintrag.eigener(
        id: 4,
        datum: DateTime.utc(2027, 3, 1, 23, 59),
        termin: 'Zählerstand melden',
        bereich: 'Wohnen',
      );
      expect(eigener.anlass, '2027-03-01');
    });

    test('der Weg zurück liefert den Tag oder null', () {
      expect(anlassTag('2027-03-01'), DateTime.utc(2027, 3, 1));
      expect(anlassTag('2024-02-29'), DateTime.utc(2024, 2, 29));
      for (final kaputt in [
        '',
        '2027-02-30',
        '2027-13-45',
        '2027-3-1',
        ' 2027-03-01',
        '2027-03-01T00:00',
        '01.03.2027',
      ]) {
        expect(anlassTag(kaputt), isNull, reason: kaputt);
      }
    });

    test('Text und Tag passen in beide Richtungen', () {
      for (final e in jeArt.values) {
        if (e.anlass case final anlass?) {
          expect(anlassTag(anlass), e.anlasstag, reason: e.bezeichnung);
        }
      }
    });

    test('der Prüftermin einer Abrechnung ergibt den Schlüssel seines Hakens', () {
      Terminschluessel von(int id, Eckdaten eckdaten) =>
          terminschluessel(prueftermin(id: id, eckdaten: eckdaten)!);
      final gemietet = Eckdaten(erhaltenAm: tag(2026, 10, 15));

      // Die erste Abrechnung trägt den Schlüssel, den die Terminliste schon kennt.
      expect(von(1, gemietet), Termineintrag.einwendungsfrist(tag(2027, 10, 15)).schluessel);
      expect(
        von(2, gemietet),
        (art: Terminart.einwendungsfrist, kennung: '2', anlass: '2027-10-15'),
      );
      expect(
        von(1, Eckdaten(wohnform: Wohnform.eigentumswohnung, beschlussAm: tag(2027, 5, 20))),
        (art: Terminart.beschlussPruefen, kennung: '1', anlass: '2027-05-20'),
      );
    });

    test('schluesselAus kennt nur die Arten der App', () {
      expect(
        schluesselAus(art: 'kuendigungsfrist', kennung: '3', anlass: '2027-05-31'),
        (art: Terminart.kuendigungsfrist, kennung: '3', anlass: '2027-05-31'),
      );
      expect(schluesselAus(art: 'gibtEsNicht', kennung: '3', anlass: '2027-05-31'), isNull);
      expect(schluesselAus(art: 'Kuendigungsfrist', kennung: '3', anlass: ''), isNull);
    });
  });

  group('Zum Termin', () {
    test('jede Art mit Anlass', () {
      String zum(Terminart art) =>
          zumTermin((art: art, kennung: '2026', anlass: '2027-05-31'));

      expect({for (final a in Terminart.values) a: zum(a)}, {
        Terminart.kuendigungsfrist: 'zum 31.05.2027',
        Terminart.vertragsende: '–',
        Terminart.sonderkuendigungVertrag: 'Erhöhung ab 31.05.2027',
        Terminart.letzteRate: '–',
        Terminart.abrechnung: '–',
        Terminart.zaehlerablesung: '–',
        Terminart.bestandsablesung: '–',
        Terminart.ablesungZumPreiswechsel: '–',
        Terminart.sonderkuendigungZaehler: '31.05.2027',
        Terminart.preisgarantie: '31.05.2027',
        Terminart.nachbestellen: '–',
        Terminart.vorratAufgebraucht: '–',
        Terminart.einwendungsfrist: '31.05.2027',
        Terminart.endeZinsbindung: '31.05.2027',
        Terminart.forwardDarlehen: 'Zinsbindung bis 31.05.2027',
        Terminart.steuererklaerung: 'Steuerjahr 2026',
        Terminart.sparziel: '–',
        Terminart.eigener: '31.05.2027',
        Terminart.beitragFaellig: '–',
        Terminart.einnahmeFaellig: '–',
        Terminart.ausgabeFaellig: '–',
        Terminart.einnahmeEndet: '–',
        Terminart.ausgabeEndet: '–',
        Terminart.bescheidPruefen: 'Steuerjahr 2026',
        Terminart.steuernachzahlung: 'Steuerjahr 2026',
        Terminart.steuervorauszahlung: '–',
        Terminart.weiterantrag: 'bewilligt bis 31.05.2027',
        Terminart.abrechnungszugang: '31.05.2027',
        Terminart.beschlussPruefen: 'Beschluss vom 31.05.2027',
        Terminart.abrechnungsjahrEndet: '–',
        Terminart.jahresrechnungErwartet: '–',
      });
    });

    test('nicht abhakbare Arten zeigen auch mit Anlass einen Strich', () {
      for (final a in Terminart.values.where((a) => !a.abhakbar)) {
        expect(zumTermin((art: a, kennung: '7', anlass: '2027-05-31')), '–', reason: a.name);
      }
      expect(zumTermin(jeArt[Terminart.vertragsende]!.schluessel!), '–');
      expect(zumTermin(jeArt[Terminart.abrechnung]!.schluessel!), '–');
    });

    test('ohne lesbaren Anlass ein Strich, die Steuer aus der Kennung', () {
      const steuer = {
        Terminart.steuererklaerung,
        Terminart.bescheidPruefen,
        Terminart.steuernachzahlung,
      };
      for (final a in Terminart.values) {
        final leer = zumTermin((art: a, kennung: '2026', anlass: ''));
        final kaputt = zumTermin((art: a, kennung: '2026', anlass: '2027-02-30'));
        final soll = steuer.contains(a) ? 'Steuerjahr 2026' : '–';
        expect(leer, soll, reason: a.name);
        expect(kaputt, soll, reason: a.name);
      }
      for (final a in steuer) {
        String zum(String kennung) => zumTermin((art: a, kennung: kennung, anlass: '2027-05-05'));

        expect(zum('2026/1'), 'Steuerjahr 2026', reason: a.name);
        expect(zum('2026/2'), 'Steuerjahr 2026', reason: a.name);
        for (final kaputt in [
          '', '2026/3', '2026/0', '2026/', '2026/12', '2026/1/2', '/1', '26', '20260', ' 2026',
          'abc',
        ]) {
          expect(zum(kaputt), '–', reason: '${a.name} $kaputt');
        }
      }
    });

    test('aus den Schlüsseln der Konstruktoren', () {
      expect(zumTermin(jeArt[Terminart.kuendigungsfrist]!.schluessel!), 'zum 31.05.2027');
      expect(
        zumTermin(jeArt[Terminart.sonderkuendigungVertrag]!.schluessel!),
        'Erhöhung ab 01.03.2027',
      );
      expect(
        zumTermin(jeArt[Terminart.forwardDarlehen]!.schluessel!),
        'Zinsbindung bis 30.06.2031',
      );
      expect(zumTermin(jeArt[Terminart.steuererklaerung]!.schluessel!), 'Steuerjahr 2026');
      expect(zumTermin(jeArt[Terminart.bescheidPruefen]!.schluessel!), 'Steuerjahr 2026');
      expect(zumTermin(jeArt[Terminart.steuernachzahlung]!.schluessel!), 'Steuerjahr 2026');
      expect(zumTermin(jeArt[Terminart.eigener]!.schluessel!), '31.12.2026');
      expect(zumTermin(jeArt[Terminart.steuervorauszahlung]!.schluessel!), '–');
      expect(zumTermin(jeArt[Terminart.weiterantrag]!.schluessel!), 'bewilligt bis 31.05.2027');
      expect(zumTermin(jeArt[Terminart.letzteRate]!.schluessel!), '–');
    });
  });
}
