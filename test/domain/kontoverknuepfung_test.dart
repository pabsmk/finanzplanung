import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:finanzplanung/domain/vermoegen/kontoverknuepfung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Positionskonto konto(
  int id,
  String art, {
  int position = 0,
  DateTime? geschlossenAm,
  Kontoanfang? anfang,
}) =>
    (id: id, art: art, position: position, geschlossenAm: geschlossenAm, anfang: anfang);

Positionsverweis position(int id, int? kontoId) => (id: id, kontoId: kontoId);

Kontoabgleich abgleich(int id, DateTime datum, double kontostand) =>
    (id: id, datum: datum, kontostand: kontostand);

List<int> ids(Iterable<Positionskonto> konten) => [for (final k in konten) k.id];

void main() {
  // Erfundener Haushalt: Giro, Tagesgeld und Visa ab 01.01.2027, ein Haushaltskonto
  // ohne Anfangsstand und ein Girokonto, das am 30.06.2026 geschlossen wurde.
  final giro = konto(1, kontoartGirokonto, anfang: (stand: 2000.00, am: tag(2027, 1, 1)));
  final tagesgeld = konto(
    2,
    kontoartTagesgeld,
    position: 1,
    anfang: (stand: 10000.00, am: tag(2027, 1, 1)),
  );
  final visa = konto(
    3,
    kontoartKreditkarte,
    position: 2,
    anfang: (stand: -300.00, am: tag(2027, 1, 1)),
  );
  final altkonto = konto(
    4,
    kontoartGirokonto,
    position: 3,
    geschlossenAm: tag(2026, 6, 30),
    anfang: (stand: 0.00, am: tag(2026, 1, 1)),
  );
  final haushalt = konto(5, kontoartGemeinschaftskonto);
  final alle = [giro, tagesgeld, visa, altkonto, haushalt];

  group('Wählbare Konten einer Position', () {
    test('offene Konten außer der Kreditkarte, nach Position und id', () {
      // Haushaltskonto (Position 0, id 5) steht vor dem Tagesgeld (Position 1, id 2).
      expect(ids(waehlbareKonten(alle, const [], null)), [1, 5, 2]);
      expect(ids(waehlbareKonten(alle.reversed, const [], null)), [1, 5, 2]);
    });

    test('die Kreditkarte ist nie wählbar, auch an der eigenen Position', () {
      expect(ids(waehlbareKonten([visa], const [], null)), isEmpty);
      expect(ids(waehlbareKonten([visa], [position(10, 3)], 10)), isEmpty);
      expect(ids(waehlbareKonten([visa, giro], const [], null)), [1]);
    });

    test('ein geschlossenes Konto ist nie wählbar, auch an der eigenen Position', () {
      expect(ids(waehlbareKonten([altkonto], const [], null)), isEmpty);
      expect(ids(waehlbareKonten([altkonto], [position(10, 4)], 10)), isEmpty);
      // Offen heißt ohne Schließtag – auch ein Schließtag in der Zukunft schließt aus.
      final spaeter = konto(6, kontoartTagesgeld, geschlossenAm: tag(2030, 12, 31));
      expect(ids(waehlbareKonten([spaeter, giro], const [], null)), [1]);
    });

    test('ein Konto an einer anderen Position ist nicht wählbar', () {
      final positionen = [position(10, 2), position(11, null), position(12, 99)];
      expect(ids(waehlbareKonten(alle, positionen, 11)), [1, 5]);
      expect(ids(waehlbareKonten(alle, positionen, null)), [1, 5]);
      expect(ids(waehlbareKonten(alle, positionen, 12)), [1, 5]);
    });

    test('das Konto der eigenen Position bleibt wählbar', () {
      final positionen = [position(10, 2), position(11, null)];
      expect(ids(waehlbareKonten(alle, positionen, 10)), [1, 5, 2]);
    });

    test('an zwei Positionen: für jede ist es an einer anderen vergeben', () {
      final positionen = [position(20, 1), position(21, 1)];
      expect(ids(waehlbareKonten(alle, positionen, 20)), [5, 2]);
      expect(ids(waehlbareKonten(alle, positionen, 21)), [5, 2]);
    });

    test('ein Konto ohne Anfangsstand ist wählbar', () {
      expect(ids(waehlbareKonten([haushalt], const [], null)), [5]);
    });
  });

  group('Sichtbarkeit des Felds „Geführtes Konto“', () {
    test('sichtbar, wenn ein wählbares Konto einen Anfangsstand hat', () {
      expect(feldSichtbar(waehlbareKonten(alle, const [], null), null), isTrue);
      expect(feldSichtbar(waehlbareKonten([haushalt, tagesgeld], const [], null), null), isTrue);
    });

    test('verborgen, wenn kein wählbares Konto einen Anfangsstand hat', () {
      expect(feldSichtbar(waehlbareKonten([haushalt], const [], null), null), isFalse);
      expect(feldSichtbar(const [], null), isFalse);
      // Kreditkarte und geschlossenes Konto haben einen Anfangsstand, sind aber
      // nicht wählbar.
      expect(
        feldSichtbar(waehlbareKonten([haushalt, visa, altkonto], const [], null), null),
        isFalse,
      );
      // Das Tagesgeld mit Anfangsstand gehört schon einer anderen Position.
      expect(
        feldSichtbar(waehlbareKonten([haushalt, tagesgeld], [position(10, 2)], 11), null),
        isFalse,
      );
    });

    test('eine verknüpfte Position zeigt das Feld immer', () {
      expect(feldSichtbar(waehlbareKonten([haushalt], const [], null), 5), isTrue);
      expect(feldSichtbar(waehlbareKonten([visa], [position(10, 3)], 10), 3), isTrue);
      expect(feldSichtbar(const [], 99), isTrue);
    });

    test('mit einem Konto mit Anfangsstand an der eigenen Position', () {
      final waehlbar = waehlbareKonten([haushalt, tagesgeld], [position(10, 2)], 10);
      expect(ids(waehlbar), [5, 2]);
      expect(feldSichtbar(waehlbar, null), isTrue);
    });
  });

  group('Kontostand neuer als die Position', () {
    final stand = (tag: tag(2027, 1, 31), stand: 2400.00);

    test('„Stand per“ leer: neuer, sobald es einen Stand laut Bank gibt', () {
      expect(kontostandNeuer(null, stand), isTrue);
      expect(kontostandNeuer(null, null), isFalse);
    });

    test('ohne Stand laut Bank nie neuer', () {
      expect(kontostandNeuer(tag(2026, 12, 31), null), isFalse);
    });

    test('gleicher Tag ist nicht neuer, auch bei anderem Betrag', () {
      expect(kontostandNeuer(tag(2027, 1, 31), stand), isFalse);
      // Eine Uhrzeit an „Stand per“ verschiebt den Tag nicht.
      expect(kontostandNeuer(DateTime.utc(2027, 1, 31, 23, 59), stand), isFalse);
    });

    test('älterer Stand laut Bank ist nicht neuer', () {
      expect(kontostandNeuer(tag(2027, 2, 1), stand), isFalse);
      expect(kontostandNeuer(tag(2027, 2, 28), stand), isFalse);
    });

    test('neuerer Stand laut Bank ist neuer, auch bei gleichem Betrag', () {
      expect(kontostandNeuer(tag(2027, 1, 30), stand), isTrue);
      expect(kontostandNeuer(DateTime.utc(2027, 1, 30, 23, 59), stand), isTrue);
      expect(kontostandNeuer(tag(2026, 12, 31), (tag: tag(2027, 1, 31), stand: 2400.00)), isTrue);
    });

    test('der Anfangsstand zählt mit dem Vortag des Anfangsdatums', () {
      final letzter = letzterStandLautBank(giro.anfang, const [], bis: tag(2027, 1, 15));
      expect(letzter, (tag: tag(2026, 12, 31), stand: 2000.00));
      expect(kontostandNeuer(tag(2026, 12, 30), letzter), isTrue);
      expect(kontostandNeuer(tag(2026, 12, 31), letzter), isFalse);
      expect(kontostandNeuer(tag(2027, 1, 1), letzter), isFalse);
    });

    test('ein Abgleich am Vortag geht dem Anfangsstand vor', () {
      final letzter = letzterStandLautBank(
        giro.anfang,
        [abgleich(7, tag(2026, 12, 31), 1990.00)],
        bis: tag(2027, 1, 15),
      );
      expect(letzter, (tag: tag(2026, 12, 31), stand: 1990.00));
      expect(kontostandNeuer(tag(2026, 12, 30), letzter), isTrue);
    });

    test('ein Stand nach dem Stichtag zählt nicht', () {
      final abgleiche = [
        abgleich(7, tag(2027, 11, 30), 2600.00),
        abgleich(8, tag(2027, 12, 31), 2500.00),
      ];
      final stichtag = tag(2027, 12, 19);
      final bisStichtag = letzterStandLautBank(giro.anfang, abgleiche, bis: stichtag);
      expect(bisStichtag, (tag: tag(2027, 11, 30), stand: 2600.00));
      // Die Position steht zum 30.11.: Erst der Abgleich zum 31.12. wäre neuer.
      expect(kontostandNeuer(tag(2027, 11, 30), bisStichtag), isFalse);
      expect(
        kontostandNeuer(tag(2027, 11, 30), letzterStandLautBank(giro.anfang, abgleiche)),
        isTrue,
      );
      // Ein Abgleich am Stichtag selbst zählt.
      final amStichtag = letzterStandLautBank(
        giro.anfang,
        [...abgleiche, abgleich(9, stichtag, 2550.00)],
        bis: stichtag,
      );
      expect(amStichtag, (tag: stichtag, stand: 2550.00));
      expect(kontostandNeuer(tag(2027, 11, 30), amStichtag), isTrue);
    });

    test('ein künftiger Anfangsstand meldet nichts, auch ohne „Stand per“', () {
      final kuenftig = (stand: 5000.00, am: tag(2028, 1, 1));
      final stichtag = tag(2027, 12, 19);
      final bisStichtag = letzterStandLautBank(kuenftig, const [], bis: stichtag);
      expect(bisStichtag, isNull);
      expect(kontostandNeuer(null, bisStichtag), isFalse);
      // Am 31.12. ist der Vortag erreicht.
      final amVortag = letzterStandLautBank(kuenftig, const [], bis: tag(2027, 12, 31));
      expect(kontostandNeuer(null, amVortag), isTrue);
    });

    test('ein Konto ohne Anfangsstand meldet nichts', () {
      final ohne = letzterStandLautBank(
        haushalt.anfang,
        [abgleich(7, tag(2027, 1, 31), 600.00)],
        bis: tag(2027, 12, 19),
      );
      expect(kontostandNeuer(null, ohne), isFalse);
    });
  });

  group('Stand laut Bank zur Übernahme anbieten', () {
    final stand = (tag: tag(2027, 1, 31), stand: 2400.00);

    bool anbieten(
      String standText,
      String standPerText,
      DateTime? standPer, [
      ({DateTime tag, double stand})? letzter,
    ]) =>
        standAnbieten(
          standText: standText,
          standPerText: standPerText,
          standPer: standPer,
          letzter: letzter ?? stand,
        );

    test('„Stand“ leer: immer, gleich was in „Stand per“ steht', () {
      // Eine neue Position steht auf dem Stichtag – am selben Tag und danach.
      expect(anbieten('', '31.01.2027', tag(2027, 1, 31)), isTrue);
      expect(anbieten('', '19.02.2027', tag(2027, 2, 19)), isTrue);
      expect(anbieten('', '30.01.2027', tag(2027, 1, 30)), isTrue);
      expect(anbieten('', '', null), isTrue);
      // Auch ein halb getipptes Datum hält das Angebot nicht auf.
      expect(anbieten('', '31.01.202', null), isTrue);
      // Nur Leerzeichen zählen als leer.
      expect(anbieten('   ', '19.02.2027', tag(2027, 2, 19)), isTrue);
    });

    test('ohne Stand laut Bank nie, auch bei leerem „Stand“', () {
      for (final (standText, standPerText, standPer) in [
        ('', '', null),
        ('', '19.02.2027', tag(2027, 2, 19)),
        ('9.500,00', '', null),
        ('9.500,00', '01.01.2027', tag(2027, 1, 1)),
      ]) {
        expect(
          standAnbieten(
            standText: standText,
            standPerText: standPerText,
            standPer: standPer,
            letzter: null,
          ),
          isFalse,
          reason: '$standText / $standPerText',
        );
      }
      // Ein künftiger Anfangsstand ergibt bis zum Stichtag keinen Stand.
      final kuenftig = letzterStandLautBank(
        (stand: 5000.00, am: tag(2028, 1, 1)),
        const [],
        bis: tag(2027, 12, 19),
      );
      expect(kuenftig, isNull);
      expect(
        standAnbieten(standText: '', standPerText: '', standPer: null, letzter: kuenftig),
        isFalse,
      );
    });

    test('„Stand“ gefüllt: nur, wenn der Stand laut Bank neuer ist', () {
      expect(anbieten('9.500,00', '31.01.2027', tag(2027, 1, 31)), isFalse);
      expect(anbieten('9.500,00', '01.02.2027', tag(2027, 2, 1)), isFalse);
      expect(anbieten('9.500,00', '30.01.2027', tag(2027, 1, 30)), isTrue);
      expect(anbieten('9.500,00', '', null), isTrue);
      expect(anbieten('9.500,00', '   ', null), isTrue);
    });

    test('„Stand“ gefüllt und „Stand per“ halb getippt: nicht', () {
      // Das Beispiel ist wirklich unlesbar, nicht nur eine Kurzform.
      for (final halb in ['31.01.202', 'abc']) {
        expect(
          datumAusText(halb, stichtag: tag(2027, 2, 19), art: Datumsart.vergangen),
          isNull,
          reason: halb,
        );
      }
      expect(anbieten('9.500,00', '31.01.202', null), isFalse);
      expect(anbieten('9.500,00', 'abc', null), isFalse);
    });

    test('ein unlesbarer Eintrag in „Stand“ ist nicht leer', () {
      expect(anbieten('abc', '31.01.2027', tag(2027, 1, 31)), isFalse);
      expect(anbieten('abc', '30.01.2027', tag(2027, 1, 30)), isTrue);
      expect(anbieten('abc', '31.01.202', null), isFalse);
    });

    test('ein negativer Stand laut Bank zählt wie jeder andere', () {
      final negativ = (tag: tag(2027, 1, 31), stand: -150.00);
      expect(anbieten('', '19.02.2027', tag(2027, 2, 19), negativ), isTrue);
      expect(anbieten('100,00', '19.02.2027', tag(2027, 2, 19), negativ), isFalse);
      expect(anbieten('100,00', '30.01.2027', tag(2027, 1, 30), negativ), isTrue);
    });
  });
}
