import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Quelle eines archivierten Jahres', () {
    test('jede Quelle kommt aus ihrem gespeicherten Schlüssel zurück', () {
      expect({for (final q in Archivquelle.values) q.schluessel: archivquelleAus(q.schluessel)}, {
        'plan': Archivquelle.plan,
        'ist': Archivquelle.ist,
        'ist_plus_plan': Archivquelle.istPlusPlan,
      });
    });

    test('heißt in der Oberfläche „Plan“, „Ist“ und „Ist + Plan“', () {
      expect([for (final q in Archivquelle.values) q.bezeichnung], ['Plan', 'Ist', 'Ist + Plan']);
    });

    test('ohne Wert oder mit unbekanntem Text gibt es keine Quelle', () {
      for (final text in [null, '', 'Plan', 'gemischt', 'ist plus plan', ' ist']) {
        expect(archivquelleAus(text), isNull, reason: '$text');
      }
    });
  });

  group('Monate in der Maske', () {
    test('zählt die gesetzten Bits Januar bis Dezember', () {
      expect(monateInMaske(0), 0);
      expect(monateInMaske(1), 1);
      expect(monateInMaske(511), 9);
      expect(monateInMaske(4095), 12);
      // Januar, März und Dezember.
      expect(monateInMaske(1 | 4 | 2048), 3);
    });

    test('Bits jenseits des Dezembers zählen nicht', () {
      expect(monateInMaske(4096), 0);
      expect(monateInMaske(4095 | 4096 | 8192), 12);
    });
  });
}
