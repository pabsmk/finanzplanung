// Welche Termine die Karte „Nächste Termine“ auf der Startseite zeigt und was
// ihre Fußzeile über die übrigen sagt.
import 'package:finanzplanung/domain/dashboard/terminauswahl.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

final stichtag = DateTime.utc(2026, 12, 3);

/// Der Tag [n] Tage nach dem Stichtag (negativ: davor).
DateTime am(int n) => DateTime.utc(2026, 12, 3 + n);

var _naechsteId = 0;

Termineintrag eigener(int tage, [String? termin]) {
  final id = ++_naechsteId;
  return Termineintrag.eigener(
    id: id,
    datum: am(tage),
    termin: termin ?? 'Termin $id',
    bereich: 'Sonstiges',
  );
}

Terminliste liste(Iterable<Termineintrag> eintraege) =>
    berechneTermine(stichtag: stichtag, horizontMonate: 24, eintraege: eintraege);

/// Eine Liste mit je einem eigenen Termin an den Abständen [tage].
Terminliste listeMit(Iterable<int> tage) => liste([for (final t in tage) eigener(t)]);

List<int> tageDer(Iterable<Termin> termine) => [for (final t in termine) t.tage];

void main() {
  test('die Karte zeigt höchstens 6 Zeilen', () {
    expect(terminkarteZeilen, 6);
  });

  group('waehleTermine', () {
    test('leere Liste: keine Zeilen, keine Fußzeile, kein Satz über den Zeilen', () {
      final a = waehleTermine(liste(const []));

      expect(a.zeilen, isEmpty);
      expect((a.weitere, a.weitereDringend, a.dringend), (0, 0, 0));
      expect(a.nichtsDringendes, isFalse);
      expect(weitereText(a), isNull);
    });

    test('weniger als 6 dringende ohne weitere Termine: alle, keine Fußzeile', () {
      final l = listeMit([3, 1, 2]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [1, 2, 3]);
      expect((a.weitere, a.weitereDringend, a.dringend), (0, 0, 3));
      expect(a.nichtsDringendes, isFalse);
      expect(weitereText(a), isNull);
    });

    test('genau 6 dringende: 6 Zeilen, keine Fußzeile', () {
      final l = listeMit([1, 2, 3, 4, 5, 6]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [1, 2, 3, 4, 5, 6]);
      expect(a.zeilen, l.termine.take(6));
      expect((a.weitere, a.weitereDringend, a.dringend), (0, 0, 6));
      expect(weitereText(a), isNull);
    });

    test('7 dringende: 6 Zeilen, ein weiterer dringender', () {
      final l = listeMit([1, 2, 3, 4, 5, 6, 7]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [1, 2, 3, 4, 5, 6]);
      expect(a.zeilen, l.termine.take(6));
      expect((a.weitere, a.weitereDringend, a.dringend), (1, 1, 7));
      expect(weitereText(a), '+ 1 weiterer dringender Termin');
    });

    test('8 dringende: zwei weitere dringende', () {
      final l = listeMit([1, 2, 3, 4, 5, 6, 7, 8]);
      final a = waehleTermine(l);

      expect(a.zeilen, l.termine.take(6));
      expect((a.weitere, a.weitereDringend, a.dringend), (2, 2, 8));
      expect(weitereText(a), '+ 2 weitere dringende Termine');
    });

    test('9 dringende und 3 baldige: 6 weitere, davon 3 dringend', () {
      final l = listeMit([1, 2, 3, 4, 5, 6, 7, 8, 9, 40, 50, 60]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [1, 2, 3, 4, 5, 6]);
      expect(a.zeilen, l.termine.take(6));
      expect((a.weitere, a.weitereDringend, a.dringend), (6, 3, 9));
      expect(weitereText(a), '+ 6 weitere Termine, davon 3 dringend');
    });

    test('2 dringende und 10 spätere: aufgefüllt mit den nächsten in der Reihenfolge der Liste',
        () {
      final l = listeMit([200, 5, 40, 60, 31, 100, 300, 12, 45, 400, 500, 600]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [5, 12, 31, 40, 45, 60]);
      expect(a.zeilen, l.termine.take(6));
      expect((a.weitere, a.weitereDringend, a.dringend), (6, 0, 2));
      expect(a.nichtsDringendes, isFalse);
      expect(weitereText(a), '+ 6 weitere Termine');
    });

    test('ein weiterer, nicht dringender Termin', () {
      final l = listeMit([10, 40, 50, 60, 70, 80, 90]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [10, 40, 50, 60, 70, 80]);
      expect(a.zeilen, l.termine.take(6));
      expect((a.weitere, a.weitereDringend, a.dringend), (1, 0, 1));
      expect(weitereText(a), '+ 1 weiterer Termin');
    });

    test('Grenzen: heute und in 30 Tagen dringend, in 31 Tagen nicht', () {
      final l = listeMit([31, 30, 0]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [0, 30, 31]);
      expect([for (final t in a.zeilen) istDringend(t)], [true, true, false]);
      expect(a.dringend, 2);
      expect(a.zeilen, l.termine.take(6));
      expect(a.nichtsDringendes, isFalse);
    });

    test('nur ferne Termine: nichts Dringendes, die Zeilen stehen trotzdem da', () {
      final in31 = waehleTermine(listeMit([31]));
      expect(tageDer(in31.zeilen), [31]);
      expect(in31.dringend, 0);
      expect(in31.nichtsDringendes, isTrue);

      final in200 = waehleTermine(listeMit([200]));
      expect(tageDer(in200.zeilen), [200]);
      expect(in200.weitere, 0);
      expect(in200.nichtsDringendes, isTrue);
      expect(weitereText(in200), isNull);
    });

    test('7 überfällige und 2 künftige: die 6 ältesten überfälligen zuerst', () {
      final l = listeMit([40, -1, -2, -3, 200, -4, -5, -6, -7]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [-7, -6, -5, -4, -3, -2]);
      expect(a.zeilen, l.termine.take(6));
      expect(a.zeilen.every((t) => t.dringlichkeit == Dringlichkeit.ueberfaellig), isTrue);
      expect((a.weitere, a.weitereDringend, a.dringend), (3, 1, 7));
      expect(weitereText(a), '+ 3 weitere Termine, davon 1 dringend');
    });

    test('am selben Tag bleibt die Reihenfolge der Quellen', () {
      final l = liste([
        eigener(5, 'Rauchmelder prüfen'),
        Termineintrag.kuendigungsfrist(
          vertrag: 'Strom',
          aktiv: true,
          kuendigenBis: am(5),
          vertragId: 3,
          kuendbaresEnde: am(36),
        ),
      ]);
      final a = waehleTermine(l);

      expect([for (final t in a.zeilen) t.eintrag.bezeichnung],
          ['Kündigungsfrist: Strom', 'Rauchmelder prüfen']);
    });

    test('„Beitrag fällig“ in der Toleranz zählt als dringend und steht nach Datum', () {
      final l = liste([
        eigener(2, 'Zählerstand melden'),
        Termineintrag.beitragFaellig(
          vertragId: 1,
          vertrag: 'Kfz',
          betrag: 540,
          datum: am(-3),
          toleranzTage: 7,
        ),
        eigener(-5, 'Rauchmelder prüfen'),
      ]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [-5, -3, 2]);
      expect(a.zeilen[1].eintrag.art, Terminart.beitragFaellig);
      expect(a.zeilen[1].dringlichkeit, Dringlichkeit.dringend);
      expect(istDringend(a.zeilen[1]), isTrue);
      expect(a.dringend, 3);
      expect(a.dringend, l.dringend);
    });

    test('mit hoechstens 2: zwei Zeilen von fünf dringenden, drei weitere dringende', () {
      final l = listeMit([1, 2, 3, 4, 5]);
      final a = waehleTermine(l, hoechstens: 2);

      expect(tageDer(a.zeilen), [1, 2]);
      expect((a.weitere, a.weitereDringend, a.dringend), (3, 3, 5));
      expect(weitereText(a), '+ 3 weitere dringende Termine');
    });

    test('auch in einer unsortierten Liste stehen die dringenden vor den übrigen', () {
      Termin roh(int tage) => Termin(eintrag: eigener(tage), datum: am(tage), tage: tage);
      final l = Terminliste([roh(200), roh(1), roh(2), roh(3), roh(4), roh(5), roh(6)]);
      final a = waehleTermine(l);

      expect(tageDer(a.zeilen), [1, 2, 3, 4, 5, 6]);
      expect((a.weitere, a.weitereDringend, a.dringend), (1, 0, 6));
      expect(weitereText(a), '+ 1 weiterer Termin');

      final zwei = waehleTermine(
          Terminliste([roh(200), roh(40), roh(-2), roh(10)]),
          hoechstens: 3);
      expect(tageDer(zwei.zeilen), [-2, 10, 200]);
      expect((zwei.weitere, zwei.weitereDringend, zwei.dringend), (1, 0, 2));
    });

    test('mit hoechstens 0: keine Zeilen, alle Termine weitere', () {
      final a = waehleTermine(listeMit([1, 40]), hoechstens: 0);

      expect(a.zeilen, isEmpty);
      expect((a.weitere, a.weitereDringend, a.dringend), (2, 1, 1));
      expect(weitereText(a), '+ 2 weitere Termine, davon 1 dringend');
    });

    test('eine negative Zahl von Zeilen ist ein Fehler', () {
      expect(() => waehleTermine(listeMit([1]), hoechstens: -1), throwsA(isA<AssertionError>()));
    });

    test('dringend ist immer die Zahl der Liste', () {
      for (final tage in [
        <int>[],
        [1, 2, 3],
        [-10, 31, 91, 400],
        [-1, -2, -3, -4, -5, -6, -7, 0, 30],
      ]) {
        final l = listeMit(tage);
        expect(waehleTermine(l).dringend, l.dringend, reason: '$tage');
      }
    });
  });

  group('istDringend', () {
    test('überfällig und dringend ja, bald und geplant nein', () {
      final l = listeMit([-1, 0, 30, 31, 90, 91]);

      expect(
        {for (final t in l.termine) t.tage: istDringend(t)},
        {-1: true, 0: true, 30: true, 31: false, 90: false, 91: false},
      );
    });
  });

  group('weitereText', () {
    String? text(int weitere, int weitereDringend) => weitereText(Terminauswahl(
          zeilen: const [],
          weitere: weitere,
          weitereDringend: weitereDringend,
          dringend: weitereDringend,
        ));

    test('ohne weitere Termine keine Fußzeile', () {
      expect(text(0, 0), isNull);
    });

    test('keiner der weiteren dringend: Einzahl und Mehrzahl', () {
      expect(text(1, 0), '+ 1 weiterer Termin');
      expect(text(2, 0), '+ 2 weitere Termine');
      expect(text(25, 0), '+ 25 weitere Termine');
    });

    test('alle weiteren dringend: Einzahl und Mehrzahl', () {
      expect(text(1, 1), '+ 1 weiterer dringender Termin');
      expect(text(2, 2), '+ 2 weitere dringende Termine');
    });

    test('einige der weiteren dringend: Gesamtzahl und davon die dringenden', () {
      expect(text(9, 3), '+ 9 weitere Termine, davon 3 dringend');
      expect(text(2, 1), '+ 2 weitere Termine, davon 1 dringend');
      expect(text(25, 24), '+ 25 weitere Termine, davon 24 dringend');
    });
  });

  group('nichtsDringendes', () {
    test('nur mit Zeilen und ohne dringenden Termin', () {
      Terminauswahl auswahl(int zeilen, int dringend) => Terminauswahl(
            zeilen: [...listeMit([for (var i = 0; i < zeilen; i++) 100 + i]).termine],
            weitere: 0,
            weitereDringend: 0,
            dringend: dringend,
          );

      expect(auswahl(1, 0).nichtsDringendes, isTrue);
      expect(auswahl(1, 1).nichtsDringendes, isFalse);
      expect(auswahl(0, 0).nichtsDringendes, isFalse);
    });
  });
}
