import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/termine/terminziel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('jede Quelle führt in das Modul, in dem sie gepflegt wird', () {
    const ziele = {
      Terminquelle.vertraege: Modul.vertraege,
      Terminquelle.zaehler: Modul.zaehler,
      Terminquelle.nebenkosten: Modul.zaehler,
      Terminquelle.kredite: Modul.kredite,
      Terminquelle.sparziele: Modul.vermoegen,
      Terminquelle.abrechnungen: Modul.jahresplan,
      Terminquelle.eigene: null,
      Terminquelle.steuer: Modul.steuer,
      Terminquelle.baufinanzierung: Modul.baufinanzierung,
      Terminquelle.rente: Modul.rente,
      Terminquelle.posten: Modul.posten,
      Terminquelle.zuschuesse: Modul.zuschuesse,
    };
    // Kommt eine Quelle dazu, muss sie hier ihr Ziel bekommen.
    expect(Terminquelle.values.length, 12);
    for (final quelle in Terminquelle.values) {
      expect(ziele.containsKey(quelle), isTrue, reason: quelle.name);
      expect(modulFuer(quelle), ziele[quelle], reason: quelle.name);
    }
  });

  test('nur fällige und endende Ausgaben öffnen den Reiter „Ausgaben“', () {
    final tag = DateTime.utc(2027, 3, 10);
    Termineintrag posten(Terminart art) => Termineintrag(
          quelle: Terminquelle.posten,
          datum: tag,
          bezeichnung: art.name,
          art: art,
          kennung: '1',
          anlasstag: tag,
        );
    for (final art in Terminart.values) {
      expect(
        oeffnetAusgaben(posten(art)),
        art == Terminart.ausgabeFaellig || art == Terminart.ausgabeEndet,
        reason: art.name,
      );
    }
    expect(
      oeffnetAusgaben(Termineintrag.postenFaellig(
        ausgabe: true,
        postenId: 1,
        bezeichnung: 'Kfz-Steuer',
        betrag: 168,
        datum: tag,
      )),
      isTrue,
    );
    expect(
      oeffnetAusgaben(Termineintrag.postenEndet(
        ausgabe: false,
        postenId: 1,
        bezeichnung: 'Gehalt',
        datum: tag,
      )),
      isFalse,
    );
    // Ein Eintrag ohne Art öffnet nichts Besonderes.
    expect(
      oeffnetAusgaben(Termineintrag(
        quelle: Terminquelle.posten,
        datum: tag,
        bezeichnung: 'ohne Art',
      )),
      isFalse,
    );
  });

  test('ein Termin der Steuer nennt sein Steuerjahr, jeder andere keines', () {
    final tag = DateTime.utc(2027, 6, 10);
    Termineintrag mit(Terminart? art, String? kennung) => Termineintrag(
          quelle: Terminquelle.steuer,
          datum: tag,
          bezeichnung: 'Termin',
          art: art,
          kennung: kennung,
          anlasstag: tag,
        );
    const steuer = {
      Terminart.steuererklaerung,
      Terminart.bescheidPruefen,
      Terminart.steuernachzahlung,
    };
    for (final art in Terminart.values) {
      for (final kennung in ['2026', '2026/1', '2026/2']) {
        expect(
          steuerjahrVon(mit(art, kennung)),
          steuer.contains(art) ? 2026 : null,
          reason: '${art.name} $kennung',
        );
      }
    }
    for (final kennung in ['', '26', '2026/3', '2026/', ' 2026', 'Steuer', null]) {
      expect(steuerjahrVon(mit(Terminart.steuererklaerung, kennung)), isNull, reason: '$kennung');
    }
    expect(steuerjahrVon(mit(null, '2026')), isNull);
  });

  test('eine Vorauszahlung nennt ihr Steuerjahr selbst, nie ihre Nummer oder ihren Zahltag', () {
    final rate = Termineintrag.steuervorauszahlung(
      vorauszahlungId: 2030,
      steuerjahr: 2027,
      bezeichnung: 'Steuervorauszahlung 2027 (275,00 €)',
      tag: DateTime.utc(2028, 4, 18),
    );
    expect(steuerjahrVon(rate), 2027);
    expect(modulFuer(rate.quelle), Modul.steuer);
    expect(oeffnetAusgaben(rate), isFalse);
  });

  test('ein Weiterantrag öffnet die Zuschüsse ohne Steuerjahr', () {
    final antrag = Termineintrag.weiterantrag(
      bewilligungId: 2027,
      bezeichnung: 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027',
      tag: DateTime.utc(2027, 5, 1),
      bewilligtBis: DateTime.utc(2027, 6, 30),
    );
    expect(steuerjahrVon(antrag), isNull);
    expect(modulFuer(antrag.quelle), Modul.zuschuesse);
    expect(oeffnetAusgaben(antrag), isFalse);
    expect(oeffnetBewilligungen(antrag), isTrue);
  });

  test('nur ein Weiterantrag öffnet die Karte der bewilligten Leistungen', () {
    final tag = DateTime.utc(2027, 5, 1);
    Termineintrag mit(Terminart? art) => Termineintrag(
          quelle: Terminquelle.zuschuesse,
          datum: tag,
          bezeichnung: 'Termin',
          art: art,
          kennung: '1',
          anlasstag: tag,
        );
    for (final art in Terminart.values) {
      expect(
        oeffnetBewilligungen(mit(art)),
        art == Terminart.weiterantrag,
        reason: art.name,
      );
    }
    // Ein anderer Termin der Zuschüsse öffnet das Modul am Anfang.
    expect(oeffnetBewilligungen(mit(null)), isFalse);
  });

  group('Zähler & Nebenkosten', () {
    final tag = DateTime.utc(2027, 12, 31);
    Nebenkostenziel ziel({int? objekt, int? abrechnung, int? zaehler}) => (
          nebenkosten: zaehler == null,
          objektId: objekt,
          abrechnungId: abrechnung,
          zaehlerId: zaehler,
        );

    test('jeder Termin nennt seine Abrechnung, seine Wohnung oder seinen Zähler', () {
      final abrechnungsjahr =
          Termineintrag.abrechnungsjahrEndet(zaehler: 'Gas', ende: tag, zaehlerId: 7);
      for (final (eintrag, erwartet) in [
        (Termineintrag.einwendungsfrist(tag, abrechnungId: 3, wohnungId: 2),
            ziel(objekt: 2, abrechnung: 3)),
        (
          Termineintrag.beschlussPruefen(
            bezeichnung: 'Beschluss prüfen',
            klageBis: tag,
            beschlussAm: DateTime.utc(2027, 12, 1),
            abrechnungId: 4,
            wohnungId: 2,
          ),
          ziel(objekt: 2, abrechnung: 4)
        ),
        (
          Termineintrag.abrechnungszugang(
            bezeichnung: 'muss zugehen bis',
            frist: tag,
            kennung: '2/beides',
            wohnungId: 2,
          ),
          ziel(objekt: 2)
        ),
        (abrechnungsjahr, ziel(objekt: 5, zaehler: 7)),
        (
          Termineintrag.jahresrechnungErwartet(
            zaehler: 'Gas', erwartetBis: tag, ende: DateTime.utc(2027, 11, 19), zaehlerId: 7,
          ),
          ziel(objekt: 5, zaehler: 7)
        ),
      ]) {
        expect(nebenkostenzielVon(eintrag, wohnungen: const {7: 5}), erwartet,
            reason: eintrag.bezeichnung);
      }
      // Ist die Wohnung des Zählers noch nicht bekannt, stehen alle da.
      expect(nebenkostenzielVon(abrechnungsjahr), ziel(zaehler: 7));
    });

    test('ein eigener Termin hat dort kein Ziel', () {
      final eintrag = Termineintrag.eigener(
        id: 1, datum: tag, termin: 'Zählerstand notieren', bereich: 'Zähler',
      );
      expect(nebenkostenzielVon(eintrag), isNull);
    });
  });
}
