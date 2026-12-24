// Die Termine der Steuer: Abgabefrist, Bescheid prüfen und Nachzahlung – wie
// sie heißen und woran ein Haken sie wiedererkennt.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/steuer/steuerposten.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  group('Steuererklärung', () {
    Termineintrag erklaerung(String zusatz, {String kennung = '2026', String? name}) =>
        Termineintrag.steuererklaerung(
          steuerjahr: 2026,
          kennung: kennung,
          name: name,
          frist: tag(2027, 8, 2),
          zusatz: zusatz,
        );

    test('der Zusatz steht in Klammern hinter dem Steuerjahr', () {
      for (final zusatz in [
        'Pflichtabgabe – von dir festgelegt',
        'Pflichtabgabe – getrennte Abgabe',
        'Pflichtabgabe – Renten neben dem Lohn',
        'Pflichtabgabe – Lohnersatz',
        'Pflichtabgabe – Steuerklassen',
        'Pflichtabgabe – mehrere Arbeitgeber',
        'Pflichtabgabe – Freibetrag',
        'Pflichtabgabe – Einkünfte ohne Lohn',
        'Abgabepflicht möglich',
        'freiwillig',
      ]) {
        expect(erklaerung(zusatz).bezeichnung, 'Steuererklärung 2026 ($zusatz)');
        expect(
          erklaerung(zusatz, kennung: '2026/2', name: 'Petra').bezeichnung,
          'Steuererklärung 2026 – Petra ($zusatz)',
        );
      }
    });

    test('Tag ist die Frist; die Kennung ist die übergebene, ein Anlass fehlt', () {
      final eine = erklaerung('freiwillig');
      final zweite = erklaerung('freiwillig', kennung: '2026/2', name: 'Petra');

      expect(eine.datum, tag(2027, 8, 2));
      expect(eine.bereich, 'Steuer');
      expect(eine.schluessel, (art: Terminart.steuererklaerung, kennung: '2026', anlass: ''));
      expect(zweite.schluessel, (art: Terminart.steuererklaerung, kennung: '2026/2', anlass: ''));
    });

    test('ohne Frist gibt es keinen Termin', () {
      const ohne = Termineintrag.steuererklaerung(
        steuerjahr: 2024,
        kennung: '2024',
        frist: null,
        zusatz: 'Abgabepflicht möglich',
      );

      expect(ohne.datum, isNull);
    });

    test('am Tag der Frist dringend, danach dreißig Tage überfällig', () {
      Termin? am(DateTime stichtag) => berechneTermine(
            stichtag: stichtag,
            horizontMonate: 12,
            eintraege: [erklaerung('Abgabepflicht möglich')],
          ).termine.firstOrNull;

      expect(am(tag(2027, 8, 2))!.tage, 0);
      expect(am(tag(2027, 8, 2))!.dringlichkeit, Dringlichkeit.dringend);
      expect(am(tag(2027, 8, 3))!.dringlichkeit, Dringlichkeit.ueberfaellig);
      expect(am(tag(2027, 9, 1))!.dringlichkeit, Dringlichkeit.ueberfaellig);
      expect(am(tag(2027, 9, 2)), isNull);
    });
  });

  group('Steuerbescheid prüfen', () {
    Termineintrag pruefen({String kennung = '2026', String? name, DateTime? bis}) =>
        Termineintrag.bescheidPruefen(
          steuerjahr: 2026,
          kennung: kennung,
          name: name,
          bescheidVom: tag(2027, 5, 5),
          tag: bis,
        );

    test('Bezeichnung mit und ohne Namen', () {
      expect(pruefen().bezeichnung, 'Steuerbescheid 2026 prüfen');
      expect(
        pruefen(kennung: '2026/1', name: 'Markus').bezeichnung,
        'Steuerbescheid 2026 prüfen – Markus',
      );
    });

    test('Anlass ist das Datum des Bescheids, nicht der Tag des Termins', () {
      final e = pruefen(kennung: '2026/1', name: 'Markus', bis: tag(2027, 6, 10));

      expect(e.datum, tag(2027, 6, 10));
      expect(e.bereich, 'Steuer');
      expect(
        e.schluessel,
        (art: Terminart.bescheidPruefen, kennung: '2026/1', anlass: '2027-05-05'),
      );
      expect(pruefen().datum, isNull);
    });
  });

  group('Steuernachzahlung', () {
    Termineintrag zahlen(double betrag, {String kennung = '2026', String? name}) =>
        Termineintrag.steuernachzahlung(
          steuerjahr: 2026,
          kennung: kennung,
          name: name,
          bescheidVom: tag(2027, 5, 5),
          zahltag: tag(2027, 6, 14),
          betrag: betrag,
        );

    test('Bezeichnung mit und ohne Namen, der Betrag ohne Minus', () {
      expect(zahlen(450).bezeichnung, 'Steuernachzahlung 2026 (450,00\u00a0€)');
      expect(zahlen(-450).bezeichnung, 'Steuernachzahlung 2026 (450,00\u00a0€)');
      expect(
        zahlen(-1234.5, kennung: '2026/1', name: 'Markus').bezeichnung,
        'Steuernachzahlung 2026 – Markus (${euro(1234.5)})',
      );
    });

    test('Tag ist der Zahltag, Anlass das Datum des Bescheids', () {
      final e = zahlen(450, kennung: '2026/2', name: 'Petra');

      expect(e.datum, tag(2027, 6, 14));
      expect(e.bereich, 'Steuer');
      expect(
        e.schluessel,
        (art: Terminart.steuernachzahlung, kennung: '2026/2', anlass: '2027-05-05'),
      );
    });

    test('Termin und einmaliger Posten heißen gleich', () {
      for (final name in [null, 'Petra']) {
        expect(
          zahlen(450, name: name).bezeichnung,
          '${steuerpostenname(steuerjahr: 2026, ergebnis: -450, name: name)} (${euro(450)})',
        );
      }
    });
  });
}
