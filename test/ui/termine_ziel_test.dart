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
    };
    // Kommt eine Quelle dazu, muss sie hier ihr Ziel bekommen.
    expect(Terminquelle.values.length, 11);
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
}
