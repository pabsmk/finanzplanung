import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/abrechnungszeitraum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('andere Tage', () {
    final von = datum(2025, 1, 1);
    final bis = datum(2025, 12, 31);
    bool andere(DateTime? neuVon, DateTime? neuBis) =>
        andereTage(von: von, bis: bis, neuVon: neuVon, neuBis: neuBis);

    test('derselbe Zeitraum ist es nicht, auch mit Uhrzeit', () {
      expect(andere(von, bis), isFalse);
      expect(andere(von, bis.add(const Duration(hours: 9))), isFalse);
    });

    test('schon ein geänderter Tag genügt', () {
      expect(andere(datum(2025, 2, 1), bis), isTrue);
      expect(andere(von, datum(2025, 11, 30)), isTrue);
      expect(andere(datum(2026, 1, 1), datum(2026, 12, 31)), isTrue);
    });

    test('ein Tag, der vorher fehlte oder jetzt fehlt, zählt nicht', () {
      expect(andere(null, bis), isFalse);
      expect(andere(von, null), isFalse);
      expect(andereTage(von: null, bis: null, neuVon: von, neuBis: bis), isFalse);
      expect(
        andereTage(von: null, bis: bis, neuVon: von, neuBis: datum(2026, 12, 31)),
        isTrue,
      );
    });
  });

  test('der erste Vorschlag ist das Kalenderjahr vor dem Stichtag', () {
    for (final (einzug, von, bis) in [
      (null, datum(2025, 1, 1), datum(2025, 12, 31)),
      (datum(2019, 5, 1), datum(2025, 1, 1), datum(2025, 12, 31)),
      (datum(2025, 1, 1), datum(2025, 1, 1), datum(2025, 12, 31)),
      (datum(2025, 4, 15), datum(2025, 4, 15), datum(2025, 12, 31)),
      (datum(2026, 9, 15), datum(2026, 9, 15), datum(2026, 12, 31)),
      (datum(2027, 2, 1), datum(2027, 2, 1), datum(2027, 12, 31)),
    ]) {
      expect(
        ersterVorschlag(stichtag: datum(2026, 12, 26), eingezogenAm: einzug),
        (von: von, bis: bis),
        reason: '$einzug',
      );
    }
  });

  test('der Folgezeitraum schließt an und bleibt am Monatsletzten', () {
    for (final (ende, von, bis) in [
      (datum(2025, 12, 31), datum(2026, 1, 1), datum(2026, 12, 31)),
      (datum(2025, 6, 30), datum(2025, 7, 1), datum(2026, 6, 30)),
      (datum(2027, 2, 28), datum(2027, 3, 1), datum(2028, 2, 29)),
    ]) {
      expect(folgezeitraum(ende), (von: von, bis: bis));
    }
  });
}
