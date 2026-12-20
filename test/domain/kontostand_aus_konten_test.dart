// Ob ein Kontostand laut Auszug die Summe der Konten ist: beim Neuberechnen
// eines archivierten Jahres, beim Abschluss (Quelle und Hilfetext) und an einer
// gespeicherten Zeile der Mehrjahresübersicht.
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('kontostandNachtrag', () {
    // Die Summe der Konten zum 31.12. steht ganz laut Bank bei 31.100 fest.
    const lautBank = Kontostandvorbelegung(
      herkunft: Kontostandherkunft.konten,
      wert: 31100.00,
      zaehlt: true,
    );

    test('fehlt der Kontostand, kommt die Summe ganz laut Bank', () {
      expect(kontostandNachtrag(bisher: null, vorbelegung: lautBank), 31100.00);
    });

    test('ein vorhandener Kontostand bleibt – auch 0 und ein negativer', () {
      for (final bisher in [2500.00, 0.0, -120.50, 31100.00]) {
        expect(
          kontostandNachtrag(bisher: bisher, vorbelegung: lautBank),
          isNull,
          reason: '$bisher',
        );
      }
    });

    test('ohne Vorbelegung nichts', () {
      expect(kontostandNachtrag(bisher: null, vorbelegung: null), isNull);
    });

    test('gehört zum 31.12. kein Konto zur Summe, nichts', () {
      const v = Kontostandvorbelegung(herkunft: Kontostandherkunft.konten, wert: 31100.00);
      expect(kontostandNachtrag(bisher: null, vorbelegung: v), isNull);
    });

    test('stammt die Vorbelegung aus dem Vermögen, nichts – auch mit Angebot', () {
      for (final v in [
        const Kontostandvorbelegung(
          herkunft: Kontostandherkunft.vermoegen,
          wert: 18000.00,
          zaehlt: true,
        ),
        const Kontostandvorbelegung(
          herkunft: Kontostandherkunft.vermoegen,
          wert: 18000.00,
          angebot: (wert: 31080.00, rechnerisch: [(id: 3, name: 'Visa')]),
          zaehlt: true,
        ),
      ]) {
        expect(kontostandNachtrag(bisher: null, vorbelegung: v), isNull);
      }
    });

    test('hat die Vorbelegung aus den Konten keinen Wert, nichts', () {
      const v = Kontostandvorbelegung(herkunft: Kontostandherkunft.konten, zaehlt: true);
      expect(kontostandNachtrag(bisher: null, vorbelegung: v), isNull);
    });

    test('auch eine negative Summe ganz laut Bank kommt', () {
      const v = Kontostandvorbelegung(
        herkunft: Kontostandherkunft.konten,
        wert: -250.75,
        zaehlt: true,
      );
      expect(kontostandNachtrag(bisher: null, vorbelegung: v), -250.75);
    });
  });

  group('kontensummenart', () {
    // Ganz laut Bank: 31.100 aus den Konten.
    const lautBank = Kontostandvorbelegung(
      herkunft: Kontostandherkunft.konten,
      wert: 31100.00,
      zaehlt: true,
    );
    // Nicht ganz laut Bank: 18.000 aus dem Vermögen, angeboten 31.080.
    const angebot = Kontostandvorbelegung(
      herkunft: Kontostandherkunft.vermoegen,
      wert: 18000.00,
      angebot: (wert: 31080.00, rechnerisch: [(id: 3, name: 'Visa')]),
      zaehlt: true,
    );

    test('die Vorbelegung ganz laut Bank, auf den Cent', () {
      expect(kontensummenart(31100.00, lautBank), Kontensummenart.lautBank);
      expect(kontensummenart(31100.004, lautBank), Kontensummenart.lautBank);
      expect(kontensummenart(31099.996, lautBank), Kontensummenart.lautBank);
    });

    test('einen Cent daneben oder leer ist keine Summe der Konten', () {
      for (final betrag in [31100.01, 31099.99, -31100.00, null]) {
        expect(kontensummenart(betrag, lautBank), Kontensummenart.keine, reason: '$betrag');
      }
    });

    test('das Angebot, auf den Cent', () {
      expect(kontensummenart(31080.00, angebot), Kontensummenart.angebot);
      expect(kontensummenart(31079.996, angebot), Kontensummenart.angebot);
    });

    test('der Stand aus dem Vermögen und alles andere neben dem Angebot sind keine', () {
      for (final betrag in [18000.00, 31080.01, 31079.99, 31100.00, null]) {
        expect(kontensummenart(betrag, angebot), Kontensummenart.keine, reason: '$betrag');
      }
    });

    test('der Stand aus dem Vermögen ist keine, auch ohne Angebot', () {
      const v = Kontostandvorbelegung(
        herkunft: Kontostandherkunft.vermoegen,
        wert: 31100.00,
        zaehlt: true,
      );
      expect(kontensummenart(31100.00, v), Kontensummenart.keine);
    });

    test('gleicht der Stand im Vermögen dem Angebot, ist er das Angebot', () {
      const v = Kontostandvorbelegung(
        herkunft: Kontostandherkunft.vermoegen,
        wert: 31080.00,
        angebot: (wert: 31080.00, rechnerisch: [(id: 3, name: 'Visa')]),
        zaehlt: true,
      );
      expect(kontensummenart(31080.00, v), Kontensummenart.angebot);
      expect(kontensummenart(31080.01, v), Kontensummenart.keine);
    });

    test('ohne Wert aus den Konten ist kein Betrag die Summe', () {
      const v = Kontostandvorbelegung(herkunft: Kontostandherkunft.konten, zaehlt: true);
      for (final betrag in [0.0, 31100.00, null]) {
        expect(kontensummenart(betrag, v), Kontensummenart.keine, reason: '$betrag');
      }
    });

    test('ein negatives Angebot mit Vorzeichen', () {
      const v = Kontostandvorbelegung(
        herkunft: Kontostandherkunft.vermoegen,
        angebot: (wert: -120.50, rechnerisch: [(id: 3, name: 'Visa')]),
        zaehlt: true,
      );
      expect(kontensummenart(-120.50, v), Kontensummenart.angebot);
      expect(kontensummenart(120.50, v), Kontensummenart.keine);
    });
  });

  group('kontostandStammtAusKonten', () {
    test('Quelle der Konten mit Kontostand: ja – auch 0 und ein negativer', () {
      for (final kontostand in [31100.00, 0.0, -250.75]) {
        expect(
          kontostandStammtAusKonten(quelle: kontostandQuelleKonten, kontostand: kontostand),
          isTrue,
          reason: '$kontostand',
        );
      }
    });

    test('Quelle der Konten ohne Kontostand: nein', () {
      expect(kontostandStammtAusKonten(quelle: kontostandQuelleKonten, kontostand: null), isFalse);
    });

    test('eine andere Quelle oder keine: nein', () {
      for (final quelle in ['vermoegen', 'Konten', '', null]) {
        expect(
          kontostandStammtAusKonten(quelle: quelle, kontostand: 31100.00),
          isFalse,
          reason: '$quelle',
        );
        expect(kontostandStammtAusKonten(quelle: quelle, kontostand: null), isFalse);
      }
    });
  });
}
