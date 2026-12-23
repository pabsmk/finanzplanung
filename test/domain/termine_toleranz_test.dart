// „Beitrag fällig“ mit der Toleranz der Zahlungen: Bis so viele Tage nach dem
// Zahltag heißt der Termin „Dringend“, erst danach „Überfällig“ – taggenau
// dieselbe Grenze wie im Zahlungscheck.
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'terminkennung_test.dart' show jeArt;

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  final stichtag = tag(2026, 12, 3);

  Terminliste liste(List<Termineintrag> eintraege, {DateTime? am}) =>
      berechneTermine(stichtag: am ?? stichtag, horizontMonate: 24, eintraege: eintraege);

  Termineintrag beitrag(DateTime datum, {int? toleranzTage}) => toleranzTage == null
      ? Termineintrag.beitragFaellig(vertragId: 1, vertrag: 'Kfz', betrag: 540, datum: datum)
      : Termineintrag.beitragFaellig(
          vertragId: 1,
          vertrag: 'Kfz',
          betrag: 540,
          datum: datum,
          toleranzTage: toleranzTage,
        );

  group('dringlichkeitFuer mit Toleranz', () {
    test('Toleranz 7: vom Zahltag bis 7 Tage danach dringend, ab dem 8. überfällig', () {
      expect(dringlichkeitFuer(0, toleranzTage: 7), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(-1, toleranzTage: 7), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(-3, toleranzTage: 7), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(-7, toleranzTage: 7), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(-8, toleranzTage: 7), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(-30, toleranzTage: 7), Dringlichkeit.ueberfaellig);
    });

    test('ohne Toleranz ist schon der Vortag überfällig', () {
      expect(dringlichkeitFuer(-1, toleranzTage: 0), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(-1), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(0), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(0, toleranzTage: 0), Dringlichkeit.dringend);
    });

    test('eine negative Toleranz zählt wie keine', () {
      expect(dringlichkeitFuer(-1, toleranzTage: -3), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(-3, toleranzTage: -3), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(3, toleranzTage: -3), Dringlichkeit.dringend);
    });

    test('die Toleranz reicht genau bis zu ihrer Grenze, auch bei 30 Tagen', () {
      expect(dringlichkeitFuer(-30, toleranzTage: 30), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(-31, toleranzTage: 30), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(-1, toleranzTage: 1), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(-2, toleranzTage: 1), Dringlichkeit.ueberfaellig);
    });

    test('künftige Tage rechnen mit jeder Toleranz wie bisher', () {
      for (final toleranz in [0, 7, 30, 90, -3]) {
        expect(dringlichkeitFuer(30, toleranzTage: toleranz), Dringlichkeit.dringend,
            reason: '$toleranz');
        expect(dringlichkeitFuer(31, toleranzTage: toleranz), Dringlichkeit.bald,
            reason: '$toleranz');
        expect(dringlichkeitFuer(90, toleranzTage: toleranz), Dringlichkeit.bald,
            reason: '$toleranz');
        expect(dringlichkeitFuer(91, toleranzTage: toleranz), Dringlichkeit.geplant,
            reason: '$toleranz');
      }
      expect(dringlichkeitFuer(31), Dringlichkeit.bald);
      expect(dringlichkeitFuer(91), Dringlichkeit.geplant);
    });
  });

  group('„Beitrag fällig“ in der Terminliste', () {
    test('7 Tage nach dem Zahltag dringend, die Zahl „Dringend“ zählt ihn', () {
      final l = liste([beitrag(tag(2026, 11, 26), toleranzTage: 7)]);
      final t = l.termine.single;

      expect(t.tage, -7);
      expect(t.dringlichkeit, Dringlichkeit.dringend);
      expect(l.dringend, 1);
      expect(l.anzahl(Dringlichkeit.ueberfaellig), 0);
      expect(l.anzahl(Dringlichkeit.dringend), 1);
    });

    test('8 Tage nach dem Zahltag überfällig, die Zahl „Dringend“ bleibt', () {
      final l = liste([beitrag(tag(2026, 11, 25), toleranzTage: 7)]);
      final t = l.termine.single;

      expect(t.tage, -8);
      expect(t.dringlichkeit, Dringlichkeit.ueberfaellig);
      expect(l.dringend, 1);
      expect(l.anzahl(Dringlichkeit.ueberfaellig), 1);
    });

    test('die Toleranz gilt nur für „Beitrag fällig“, nicht für einen eigenen Termin', () {
      final l = liste([
        beitrag(tag(2026, 11, 26), toleranzTage: 7),
        Termineintrag.eigener(
          id: 1,
          datum: tag(2026, 11, 26),
          termin: 'Rauchmelder prüfen',
          bereich: 'Wohnen',
        ),
      ]);

      expect(
        {for (final t in l.termine) t.eintrag.art: (t.tage, t.dringlichkeit)},
        {
          Terminart.beitragFaellig: (-7, Dringlichkeit.dringend),
          Terminart.eigener: (-7, Dringlichkeit.ueberfaellig),
        },
      );
      expect(l.dringend, 2);
      expect(l.anzahl(Dringlichkeit.ueberfaellig), 1);
    });

    test('ohne Toleranz heißt der Beitrag schon am Folgetag überfällig', () {
      final l = liste([beitrag(tag(2026, 12, 2))]);

      expect(l.termine.single.tage, -1);
      expect(l.termine.single.dringlichkeit, Dringlichkeit.ueberfaellig);
    });

    test('Jahreswechsel: Zahltag 31.12., am 07.01. dringend, am 08.01. überfällig', () {
      final eintraege = [beitrag(tag(2026, 12, 31), toleranzTage: 7)];

      final am7 = liste(eintraege, am: tag(2027, 1, 7)).termine.single;
      final am8 = liste(eintraege, am: tag(2027, 1, 8)).termine.single;

      expect((am7.tage, am7.dringlichkeit), (-7, Dringlichkeit.dringend));
      expect((am8.tage, am8.dringlichkeit), (-8, Dringlichkeit.ueberfaellig));
    });

    test('„Dringend“ zählt mit und ohne Toleranz gleich, nur „davon überfällig“ wechselt', () {
      List<Termineintrag> eintraege(int toleranz) => [
            beitrag(tag(2026, 11, 28), toleranzTage: toleranz),
            beitrag(tag(2026, 11, 20), toleranzTage: toleranz),
            Termineintrag.eigener(
              id: 2,
              datum: tag(2026, 11, 30),
              termin: 'Zählerstand melden',
              bereich: 'Wohnen',
            ),
            Termineintrag.eigener(
              id: 3,
              datum: tag(2026, 12, 20),
              termin: 'Freistellungsauftrag prüfen',
              bereich: 'Steuer',
            ),
            Termineintrag.eigener(
              id: 4,
              datum: tag(2027, 2, 1),
              termin: 'Hauptuntersuchung',
              bereich: 'Auto',
            ),
          ];

      final ohne = liste(eintraege(0));
      final mit = liste(eintraege(7));

      expect(mit.dringend, ohne.dringend);
      expect(mit.dringend, 4);
      expect(mit.bald, ohne.bald);
      expect(mit.geplant, ohne.geplant);
      expect(ohne.anzahl(Dringlichkeit.ueberfaellig), 3);
      expect(mit.anzahl(Dringlichkeit.ueberfaellig), 2);
      expect(mit.anzahl(Dringlichkeit.dringend), ohne.anzahl(Dringlichkeit.dringend) + 1);
      // Die Reihenfolge bleibt nach Datum.
      expect([for (final t in mit.termine) t.tage], [for (final t in ohne.termine) t.tage]);
    });
  });

  group('Toleranz am Eintrag', () {
    test('beitragFaellig trägt die übergebene Toleranz', () {
      expect(beitrag(tag(2027, 1, 2), toleranzTage: 7).toleranzTage, 7);
      expect(beitrag(tag(2027, 1, 2), toleranzTage: 0).toleranzTage, 0);
    });

    test('ohne Angabe hat jeder Eintrag die Toleranz 0', () {
      expect(beitrag(tag(2027, 1, 2)).toleranzTage, 0);
      expect(jeArt.keys.toSet(), Terminart.values.toSet());
      for (final MapEntry(key: art, value: e) in jeArt.entries) {
        expect(e.toleranzTage, 0, reason: art.name);
      }
      expect(
        const Termineintrag(quelle: Terminquelle.eigene, datum: null, bezeichnung: 'Test')
            .toleranzTage,
        0,
      );
    });

    test('der Termin der Liste rechnet mit der Toleranz seines Eintrags', () {
      final eintrag = beitrag(tag(2026, 11, 30), toleranzTage: 3);
      final t = liste([eintrag]).termine.single;

      expect(identical(t.eintrag, eintrag), isTrue);
      expect(t.tage, -3);
      expect(t.dringlichkeit, Dringlichkeit.dringend);
      expect(
        liste([beitrag(tag(2026, 11, 29), toleranzTage: 3)]).termine.single.dringlichkeit,
        Dringlichkeit.ueberfaellig,
      );
    });
  });
}
