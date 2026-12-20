// Vorbelegung des Kontostands laut Auszug beim Jahresabschluss: aus den
// geführten Konten, aus dem Vermögen oder als Angebot.
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/konten/kontensumme.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Summenkonto konto(int id, String name, {Kontoanfang? anfang}) =>
    (id: id, name: name, anfang: anfang, geschlossenAm: null);

Kontoanfang anfang(double stand, DateTime am) => (stand: stand, am: am);

Kontobewegung buchung(int id, DateTime datum, double betrag) =>
    (id: id, zahlung: false, datum: datum, betrag: betrag);

Kontoabgleich abgleich(int id, DateTime datum, double kontostand) =>
    (id: id, datum: datum, kontostand: kontostand);

List<String> namen(Iterable<Kontoname> konten) => [for (final k in konten) k.name];

void main() {
  // Der Beispielhaushalt: vier Konten ab dem 01.01.2027, abgeschlossen wird
  // 2027. Im Vermögen stehen zum 31.12. Girokonten über 18.000 €.
  final ab2027 = tag(2027, 1, 1);
  final ende = tag(2027, 12, 31);
  const dezember = 18000.00;
  final haushalt = [
    konto(1, 'Giro', anfang: anfang(2000.00, ab2027)),
    konto(2, 'Haushaltskonto', anfang: anfang(500.00, ab2027)),
    konto(3, 'Visa', anfang: anfang(-300.00, ab2027)),
    konto(4, 'Tagesgeld', anfang: anfang(10000.00, ab2027)),
  ];
  final bewegungen = {
    1: [buchung(1, tag(2027, 4, 1), 15250.00)],
    2: [buchung(2, tag(2027, 4, 1), 100.00)],
    3: [buchung(3, tag(2027, 4, 1), -50.00)],
    4: [buchung(4, tag(2027, 4, 1), 3600.00)],
  };
  final abgleiche = {
    1: [abgleich(1, ende, 17250.00)],
    2: [abgleich(2, ende, 600.00)],
    3: [abgleich(3, ende, -350.00)],
    4: [abgleich(4, ende, 13600.00)],
  };
  // Die Variante: Die Visa hat zum 31.12. keinen Abgleich und steht
  // rechnerisch bei −370, das Giro rechnerisch bei 17.290 (laut Bank 17.250).
  final varianteBewegungen = {
    ...bewegungen,
    1: [buchung(1, tag(2027, 4, 1), 15290.00)],
    3: [buchung(3, tag(2027, 4, 1), -70.00)],
  };
  final varianteAbgleiche = {...abgleiche, 3: <Kontoabgleich>[]};

  Kontostandvorbelegung vorbelegung(
    Kontensumme k, {
    DateTime? stichtag,
    double? dezemberKontostand = dezember,
  }) =>
      kontostandVorbelegung(
        jahr: 2027,
        stichtag: stichtag ?? tag(2028, 1, 8),
        k: k,
        dezemberKontostand: dezemberKontostand,
      );

  test('der Wert der Quelle für Kontostände aus den Konten', () {
    expect(kontostandQuelleKonten, 'konten');
  });

  group('kein Konto zählt', () {
    test('ein Konto ohne Anfangsstand: der Stand aus dem Vermögen wie bisher', () {
      final k = kontensummeAm(ende, [konto(1, 'Girokonto')], {}, {});
      final v = vorbelegung(k);
      expect(v.herkunft, Kontostandherkunft.vermoegen);
      expect(v.wert, dezember);
      expect(v.angebot, isNull);
      expect(v.ohneStand, isEmpty);
      expect(v.zaehlt, isFalse);
    });

    test('ohne Konten und ohne Stand zum 31.12. bleibt das Feld leer', () {
      final v = vorbelegung(kontensummeAm(ende, const [], {}, {}), dezemberKontostand: null);
      expect(v.herkunft, Kontostandherkunft.vermoegen);
      expect(v.wert, isNull);
      expect(v.angebot, isNull);
      expect(v.zaehlt, isFalse);
    });
  });

  group('Summe laut Bank vollständig', () {
    test('Abgleiche aller Konten zum 31.12.: 31.100 aus den Konten', () {
      final k = kontensummeAm(ende, haushalt, bewegungen, abgleiche);
      final v = vorbelegung(k);
      expect(v.herkunft, Kontostandherkunft.konten);
      expect(v.wert, closeTo(31100.00, 1e-9));
      expect(v.angebot, isNull);
      expect(v.ohneStand, isEmpty);
      expect(v.zaehlt, isTrue);
    });

    test('ohne Stand zum 31.12. im Vermögen gilt trotzdem die Summe der Konten', () {
      final k = kontensummeAm(ende, haushalt, bewegungen, abgleiche);
      final v = vorbelegung(k, dezemberKontostand: null);
      expect(v.herkunft, Kontostandherkunft.konten);
      expect(v.wert, closeTo(31100.00, 1e-9));
    });
  });

  group('Summe nicht ganz laut Bank', () {
    test('die Visa ohne Abgleich: 18.000 aus dem Vermögen, angeboten 31.080', () {
      final k = kontensummeAm(ende, haushalt, varianteBewegungen, varianteAbgleiche);
      expect(k.rechnerischCent, 3112000);
      final v = vorbelegung(k);
      expect(v.herkunft, Kontostandherkunft.vermoegen);
      expect(v.wert, dezember);
      expect(v.angebot, isNotNull);
      expect(v.angebot!.wert, closeTo(31080.00, 1e-9));
      expect(namen(v.angebot!.rechnerisch), ['Visa']);
      expect(v.angebot!.rechnerisch.single.id, 3);
      expect(v.ohneStand, isEmpty);
      expect(v.zaehlt, isTrue);
    });

    test('Abschluss am 20.12. oder am 31.12.: kein Angebot, ab dem 01.01. schon', () {
      final k = kontensummeAm(ende, haushalt, varianteBewegungen, varianteAbgleiche);
      for (final stichtag in [tag(2027, 12, 20), ende, DateTime.utc(2027, 12, 31, 18)]) {
        final v = vorbelegung(k, stichtag: stichtag);
        expect(v.herkunft, Kontostandherkunft.vermoegen, reason: '$stichtag');
        expect(v.wert, dezember, reason: '$stichtag');
        expect(v.angebot, isNull, reason: '$stichtag');
        expect(v.zaehlt, isTrue, reason: '$stichtag');
      }
      final danach = vorbelegung(k, stichtag: tag(2028, 1, 1));
      expect(danach.angebot!.wert, closeTo(31080.00, 1e-9));
    });

    test('ohne Stand zum 31.12. im Vermögen bleibt das Feld leer, das Angebot steht', () {
      final k = kontensummeAm(ende, haushalt, varianteBewegungen, varianteAbgleiche);
      final v = vorbelegung(k, dezemberKontostand: null);
      expect(v.herkunft, Kontostandherkunft.vermoegen);
      expect(v.wert, isNull);
      expect(v.angebot!.wert, closeTo(31080.00, 1e-9));
    });
  });

  group('Konten ohne Anfangsstand und später beginnende Konten', () {
    test('ein Konto ohne Anfangsstand: kein Angebot, das Konto wird genannt', () {
      final k = kontensummeAm(
        ende,
        [...haushalt, konto(5, 'Bausparkonto')],
        bewegungen,
        abgleiche,
      );
      for (final stichtag in [tag(2027, 12, 20), tag(2028, 1, 8)]) {
        final v = vorbelegung(k, stichtag: stichtag);
        expect(v.herkunft, Kontostandherkunft.vermoegen, reason: '$stichtag');
        expect(v.wert, dezember, reason: '$stichtag');
        expect(v.angebot, isNull, reason: '$stichtag');
        expect(namen(v.ohneStand), ['Bausparkonto'], reason: '$stichtag');
        expect(v.ohneStand.single.id, 5, reason: '$stichtag');
        expect(v.zaehlt, isTrue, reason: '$stichtag');
      }
    });

    test('ein Konto ab dem 02.01. des Folgejahres gehört nicht zur Summe', () {
      final k = kontensummeAm(
        ende,
        [...haushalt, konto(5, 'Gemeinschaftskonto', anfang: anfang(800.00, tag(2028, 1, 2)))],
        bewegungen,
        abgleiche,
      );
      final v = vorbelegung(k);
      expect(v.herkunft, Kontostandherkunft.konten);
      expect(v.wert, closeTo(31100.00, 1e-9));
      expect(v.ohneStand, isEmpty);
    });

    test('ein Konto ab dem 01.01. des Folgejahres zählt mit seinem Anfangsstand', () {
      final k = kontensummeAm(
        ende,
        [...haushalt, konto(5, 'Gemeinschaftskonto', anfang: anfang(800.00, tag(2028, 1, 1)))],
        bewegungen,
        abgleiche,
      );
      final v = vorbelegung(k);
      expect(v.herkunft, Kontostandherkunft.konten);
      expect(v.wert, closeTo(31900.00, 1e-9));
    });

    test('beginnt das einzige Konto erst später, bleibt es beim Vermögen', () {
      final k = kontensummeAm(
        ende,
        [konto(5, 'Gemeinschaftskonto', anfang: anfang(800.00, tag(2028, 1, 2)))],
        {},
        {},
      );
      final v = vorbelegung(k);
      expect(v.herkunft, Kontostandherkunft.vermoegen);
      expect(v.wert, dezember);
      expect(v.angebot, isNull);
      expect(v.zaehlt, isFalse);
    });
  });

  test('eine Summe zu einem anderen Tag als dem 31.12. des Jahres wird abgelehnt', () {
    final k = kontensummeAm(tag(2027, 12, 30), haushalt, bewegungen, abgleiche);
    expect(() => vorbelegung(k), throwsArgumentError);
    final vorjahr = kontensummeAm(tag(2026, 12, 31), haushalt, bewegungen, abgleiche);
    expect(() => vorbelegung(vorjahr), throwsArgumentError);
  });
}
