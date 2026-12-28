import 'dart:math';

import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

/// Der Tag, an dem sich in den Beispielen der Betrag ändert, und der davor.
final neuAb = tag(2027, 7, 1);
final bisher = tag(2027, 6, 30);

Zahlungsposten glied(
  int? posten, {
  String bezeichnung = 'Beitrag',
  String intervall = 'vierteljährlich',
  DateTime? beginn,
  DateTime? ende,
}) =>
    (
      posten: posten,
      bezeichnung: bezeichnung,
      intervall: intervall,
      zahlungenProJahr: 4,
      betrag: 100,
      beginn: beginn,
      ende: ende,
    );

/// Ein Glied, das am Tag vor der Änderung endet.
Zahlungsposten alt(int? posten) => glied(posten, beginn: tag(2027, 2, 15), ende: bisher);

/// Ein Glied, das am Tag der Änderung beginnt.
Zahlungsposten neu(int? posten) => glied(posten, beginn: neuAb);

/// Dieselben Glieder ohne Nummern.
List<Zahlungsposten> ohneNummern(List<Zahlungsposten> posten) => [
      for (final p in posten)
        (
          posten: null,
          bezeichnung: p.bezeichnung,
          intervall: p.intervall,
          zahlungenProJahr: p.zahlungenProJahr,
          betrag: p.betrag,
          beginn: p.beginn,
          ende: p.ende,
        ),
    ];

/// Zum Vergleich: die Ketten, wenn nur Bezeichnung, Intervall und Folgetag
/// zählen und die Nummer gar nicht.
List<List<int>> kettenNurNachNamen(List<Zahlungsposten> posten) {
  bool folgt(int i, int j) {
    final ende = posten[i].ende;
    final beginn = posten[j].beginn;
    return i != j &&
        ende != null &&
        beginn != null &&
        posten[i].bezeichnung == posten[j].bezeichnung &&
        posten[i].intervall == posten[j].intervall &&
        nurDatum(beginn) == plusTage(ende, 1);
  }

  final alle = [for (var i = 0; i < posten.length; i++) i];
  int? weiter(int i) {
    final nach = alle.where((j) => folgt(i, j)).toList();
    if (nach.length != 1) return null;
    return alle.where((k) => folgt(k, nach.single)).length == 1 ? nach.single : null;
  }

  final ketten = <List<int>>[];
  final erfasst = <int>{};
  for (final i in alle) {
    if (alle.any((k) => weiter(k) == i)) continue;
    final kette = [i];
    for (var n = weiter(i); n != null && !kette.contains(n); n = weiter(n)) {
      kette.add(n);
    }
    ketten.add(kette);
    erfasst.addAll(kette);
  }
  return [
    ...ketten,
    for (final i in alle)
      if (!erfasst.contains(i)) [i],
  ];
}

/// Die unmittelbaren Verbindungen in [ketten].
Set<(int, int)> verbindungen(List<List<int>> ketten) => {
      for (final k in ketten)
        for (var i = 1; i < k.length; i++) (k[i - 1], k[i]),
    };

void main() {
  group('eigene Nachbarn gehen vor', () {
    test('zwei gleichnamige mit Änderung am selben Tag bilden je eine Kette', () {
      expect(postenketten([alt(1), neu(1), alt(2), neu(2)]), [
        [0, 1],
        [2, 3],
      ]);
      // Die Reihenfolge der Liste entscheidet nicht, wer zusammengehört.
      expect(postenketten([neu(2), alt(1), alt(2), neu(1)]), [
        [1, 3],
        [2, 0],
      ]);
    });

    test('eine Uhrzeit an Beginn oder Ende zählt nicht', () {
      expect(
        postenketten([
          for (final nummer in [1, 2]) ...[
            glied(nummer, beginn: tag(2027, 2, 15), ende: DateTime(2027, 6, 30, 18)),
            glied(nummer, beginn: DateTime(2027, 7, 1, 9)),
          ],
        ]),
        [
          [0, 1],
          [2, 3],
        ],
      );
    });

    test('ein fremder, der am Vortag endet, stört nicht', () {
      expect(postenketten([alt(1), neu(1), alt(2)]), [
        [0, 1],
        [2],
      ]);
    });

    test('ein fremder, der am Tag der Änderung beginnt, stört nicht', () {
      expect(postenketten([neu(2), alt(1), neu(1)]), [
        [0],
        [1, 2],
      ]);
    });

    test('auch einer ohne Nummer stört nicht', () {
      expect(postenketten([alt(null), alt(1), neu(1), neu(null)]), [
        [0, 3],
        [1, 2],
      ]);
    });

    test('drei gleichnamige mit Änderung am selben Tag', () {
      expect(postenketten([alt(1), alt(2), alt(3), neu(1), neu(2), neu(3)]), [
        [0, 3],
        [1, 4],
        [2, 5],
      ]);
    });

    test('ein früher geteilter Eintrag neben einem geänderten: beide Ketten halten', () {
      expect(postenketten([alt(1), neu(2), alt(3), neu(3)]), [
        [0, 1],
        [2, 3],
      ]);
    });

    test('über mehrere Änderungen und in einen früher geteilten Eintrag hinein', () {
      final posten = [
        glied(1, beginn: tag(2026, 2, 15), ende: tag(2026, 12, 31)),
        glied(1, beginn: tag(2027, 1, 1), ende: bisher),
        neu(2),
        glied(3, beginn: tag(2026, 2, 15), ende: tag(2026, 12, 31)),
        glied(3, beginn: tag(2027, 1, 1)),
      ];
      expect(postenketten(posten), [
        [0, 1, 2],
        [3, 4],
      ]);
    });
  });

  group('sonst zählt der Name, und zwei Kandidaten reißen die Kette', () {
    test('verschiedene Nummern ohne dritten Kandidaten verbinden sich', () {
      expect(postenketten([alt(1), neu(2)]), [
        [0, 1],
      ]);
      expect(postenketten([alt(1), neu(null)]), [
        [0, 1],
      ]);
    });

    test('zwei fremde Nachfolger oder zwei fremde Vorgänger', () {
      expect(postenketten([alt(1), neu(2), neu(3)]), [
        [0],
        [1],
        [2],
      ]);
      expect(postenketten([alt(1), alt(2), neu(3)]), [
        [0],
        [1],
        [2],
      ]);
    });

    test('zwei früher geteilte Einträge mit vier Nummern', () {
      expect(postenketten([alt(1), neu(2), alt(3), neu(4)]), [
        [0],
        [1],
        [2],
        [3],
      ]);
    });

    test('leere Nummern gelten nicht als dieselbe', () {
      expect(postenketten([alt(null), neu(null), alt(null), neu(null)]), [
        [0],
        [1],
        [2],
        [3],
      ]);
      // Sonst ginge das zweite Glied dem mit der Nummer 2 vor.
      expect(postenketten([alt(null), neu(null), neu(2)]), [
        [0],
        [1],
        [2],
      ]);
    });

    test('auch zwei Kandidaten mit der eigenen Nummer', () {
      expect(postenketten([alt(1), neu(1), neu(1)]), [
        [0],
        [1],
        [2],
      ]);
    });
  });

  test('dieselbe Nummer allein verbindet nicht', () {
    final anfang = alt(1);
    for (final (was, zweites) in [
      ('andere Bezeichnung', glied(1, bezeichnung: 'Anderes', beginn: neuAb)),
      ('anderes Intervall', glied(1, intervall: 'jährlich', beginn: neuAb)),
      ('ein Tag Lücke', glied(1, beginn: tag(2027, 7, 2))),
      ('ein Tag Überlappung', glied(1, beginn: bisher)),
      ('ohne Beginn', glied(1)),
    ]) {
      expect(postenketten([anfang, zweites]), [
        [0],
        [1],
      ], reason: was);
      // Es ist dann auch kein eigener Nachfolger, der einen fremden verdrängt.
      expect(postenketten([anfang, zweites, neu(2)]), [
        [0, 2],
        [1],
      ], reason: was);
    }
  });

  group('gegen die Ketten nur nach Namen, mit zufälligen Listen', () {
    /// Lückenlose Abschnitte ab einem Monatsersten; der letzte endet offen oder
    /// am Vortag eines Monatsersten.
    List<({DateTime beginn, DateTime? ende})> abschnitte(Random zufall, int anzahl) {
      var beginn = tag(2025, 1 + zufall.nextInt(12), 1);
      return [
        for (var i = 0; i < anzahl; i++)
          () {
            final naechster = edate(beginn, 1 + zufall.nextInt(9));
            final offen = i == anzahl - 1 && zufall.nextBool();
            final a = (beginn: beginn, ende: offen ? null : plusTage(naechster, -1));
            beginn = naechster;
            return a;
          }(),
      ];
    }

    test('ohne gleichnamigen Zweiten ist alles gleich', () {
      final zufall = Random(20270701);
      var eigene = 0, geteilte = 0;
      for (var lauf = 0; lauf < 500; lauf++) {
        final posten = <Zahlungsposten>[];
        var nummer = 0;
        for (var name = 0; name < 1 + zufall.nextInt(5); name++) {
          nummer++;
          for (final (i, a) in abschnitte(zufall, 1 + zufall.nextInt(4)).indexed) {
            // Manchmal ist es kein Abschnitt, sondern ein früher geteilter
            // Eintrag mit eigener Nummer.
            if (i > 0 && zufall.nextInt(3) == 0) {
              nummer++;
              geteilte++;
            } else if (i > 0) {
              eigene++;
            }
            posten.add(glied(nummer, bezeichnung: 'Name $name', beginn: a.beginn, ende: a.ende));
          }
        }
        posten.shuffle(zufall);
        final ketten = postenketten(posten);
        expect(ketten, kettenNurNachNamen(posten), reason: 'Lauf $lauf');
        expect(ketten, postenketten(ohneNummern(posten)), reason: 'Lauf $lauf');
      }
      expect(eigene, greaterThan(100));
      expect(geteilte, greaterThan(100));
    });

    /// Beliebige Glieder mit wenigen Namen, Nummern und Tagen, damit sich viele
    /// ins Gehege kommen.
    List<Zahlungsposten> beliebig(Random zufall, {required bool auchVerdreht}) => [
          for (var i = 0; i < 4 + zufall.nextInt(9); i++)
            () {
              final beginn = tag(2027, 1 + zufall.nextInt(5), 1);
              final monate = zufall.nextInt(4) + (auchVerdreht ? -2 : 1);
              return glied(
                zufall.nextInt(4) == 0 ? null : 1 + zufall.nextInt(3),
                bezeichnung: 'Name ${zufall.nextInt(2)}',
                beginn: zufall.nextInt(6) == 0 ? null : beginn,
                ende: zufall.nextInt(6) == 0 ? null : plusTage(edate(beginn, monate), -1),
              );
            }(),
        ];

    test('ohne Nummern ist alles gleich, auch bei Enden vor dem Beginn', () {
      final zufall = Random(20270702);
      var verbunden = 0;
      for (var lauf = 0; lauf < 2000; lauf++) {
        final posten = ohneNummern(beliebig(zufall, auchVerdreht: true));
        final ketten = postenketten(posten);
        expect(ketten, kettenNurNachNamen(posten), reason: 'Lauf $lauf');
        verbunden += verbindungen(ketten).length;
      }
      expect(verbunden, greaterThan(100));
    });

    // Ohne Enden vor dem Beginn: Mit ihnen könnte eine eigene Verbindung einen
    // Ring schließen, und dessen Glieder stehen je für sich.
    test('eine eindeutige Verbindung geht durch Nummern nie verloren', () {
      final zufall = Random(20270703);
      var geblieben = 0, eigeneNeu = 0;
      for (var lauf = 0; lauf < 2000; lauf++) {
        final posten = beliebig(zufall, auchVerdreht: false);
        final ketten = postenketten(posten);
        // Jedes Glied steht in genau einer Kette.
        expect([for (final k in ketten) ...k]..sort(), [for (var i = 0; i < posten.length; i++) i]);
        final vorher = verbindungen(kettenNurNachNamen(posten));
        final jetzt = verbindungen(ketten);
        expect(jetzt, containsAll(vorher), reason: 'Lauf $lauf');
        geblieben += vorher.length;
        for (final (i, j) in jetzt.difference(vorher)) {
          if (posten[i].posten != null && posten[i].posten == posten[j].posten) eigeneNeu++;
        }
      }
      expect(geblieben, greaterThan(100));
      expect(eigeneNeu, greaterThan(100));
    });
  });
}
