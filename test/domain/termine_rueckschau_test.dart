// Wie lange ein vergangener Termin in der Liste steht.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

final _stichtag = datum(2026, 12, 26);

List<Termin> _liste(Terminart art, DateTime tag, {int horizont = 12}) => berechneTermine(
      stichtag: _stichtag,
      horizontMonate: horizont,
      eintraege: [
        Termineintrag(quelle: art.quelle, datum: tag, bezeichnung: art.name, art: art),
      ],
    ).termine;

void main() {
  for (final art in Terminart.values) {
    final bleibt = art == Terminart.abrechnungszugang;
    test('${art.name}: nach 31 Tagen ${bleibt ? 'noch da' : 'weg'}', () {
      expect(art.ohneRueckschau, bleibt);
      expect(_liste(art, plusTage(_stichtag, -30)), hasLength(1));
      expect(_liste(art, plusTage(_stichtag, -31)), hasLength(bleibt ? 1 : 0));
      expect(_liste(art, plusTage(_stichtag, -360)), hasLength(bleibt ? 1 : 0));
    });

    test('${art.name}: hinter der Vorschau steht nichts', () {
      expect(_liste(art, datum(2027, 12, 26)), hasLength(1));
      expect(_liste(art, datum(2027, 12, 27)), isEmpty);
    });
  }

  test('ein überfälliger Zugang ist nicht vergangen, jeder andere Termin schon', () {
    // Mi, 31.12.2025: 360 Tage vor dem Stichtag.
    final t = _liste(Terminart.abrechnungszugang, datum(2025, 12, 31)).single;
    expect((t.tage, t.dringlichkeit), (-360, Dringlichkeit.ueberfaellig));
    expect(istVergangen(t), isFalse);

    Termin am(int tage) {
      final tag = plusTage(_stichtag, tage);
      return Termin(
        eintrag: Termineintrag.einwendungsfrist(tag),
        datum: tag,
        tage: tage,
      );
    }

    expect(istVergangen(am(-30)), isFalse);
    expect(istVergangen(am(-31)), isTrue);
  });
}
