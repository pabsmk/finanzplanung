import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuerarchiv.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:flutter_test/flutter_test.dart';

import 'steuererwartung_daten.dart';

const _p1 = Belegperson.person1;
const _p2 = Belegperson.person2;
const _beide = Steuererwartung(personen: [_p1, _p2], sicher: true);
const _nurEine = Steuererwartung(personen: [_p1], sicher: true);

SteuererklaerungZeile _zeile(
  Belegperson person, {
  bool abgegeben = false,
  bool keine = false,
  double? bescheid,
}) =>
    SteuererklaerungZeile(
      steuerjahr: 2026,
      person: person.bezeichnung,
      abgegebenAm: abgegeben ? DateTime.utc(2027, 3, 1) : null,
      keineErklaerungAm: keine ? DateTime.utc(2027, 3, 2) : null,
      bescheidVom: bescheid == null ? null : DateTime.utc(2027, 5, 5),
      bescheidErgebnis: bescheid,
      notiz: '',
    );

/// Beide erwartet, mit den genannten Bescheiden.
Bescheidstand _stand([double? eins, double? zwei]) => bescheidstand(
      [_zeile(_p1, bescheid: eins), _zeile(_p2, bescheid: zwei)],
      erwartung: _beide,
    );

final _alleOhne =
    bescheidstand([_zeile(_p1, keine: true), _zeile(_p2, keine: true)], erwartung: _beide);

void main() {
  group('bescheidstand', () {
    test('zwei Bescheide ergeben ihre Summe auf den Cent', () {
      final s = _stand(500.1, -120.05);
      expect((s.eingetragen, s.ohneErklaerung, s.erwartet), (2, 0, 2));
      expect((s.summe, s.vollstaendig, s.alleOhneErklaerung), (380.05, true, false));
    });

    test('„keine Erklärung“ zählt als erledigt', () {
      expect((_alleOhne.summe, _alleOhne.vollstaendig, _alleOhne.alleOhneErklaerung),
          (null, true, true));
      final gemischt = bescheidstand(
        [_zeile(_p1, bescheid: 500.1), _zeile(_p2, keine: true)],
        erwartung: _beide,
      );
      expect((gemischt.eingetragen, gemischt.ohneErklaerung), (1, 1));
      expect((gemischt.summe, gemischt.vollstaendig, gemischt.alleOhneErklaerung),
          (500.1, true, false));
    });

    test('einer von zweien ist nicht vollständig', () {
      expect((_stand(500.1).summe, _stand(500.1).vollstaendig), (500.1, false));
      final abgegeben = bescheidstand(
        [_zeile(_p1, bescheid: 500.1), _zeile(_p2, abgegeben: true)],
        erwartung: _beide,
      );
      expect((abgegeben.eingetragen, abgegeben.vollstaendig), (1, false));
    });

    test('ein Bescheid ohne Betrag zählt nicht als eingetragen', () {
      // Nur bei einer beschädigten Zeile: Ein Bescheid wird immer mit Betrag gespeichert.
      final ohneBetrag = _zeile(_p2).copyWith(bescheidVom: Value(DateTime.utc(2027, 5, 5)));
      final s = bescheidstand([_zeile(_p1, bescheid: 300), ohneBetrag], erwartung: _beide);
      expect((s.eingetragen, s.erwartet, s.summe, s.vollstaendig), (1, 2, 300, false));
      final allein = bescheidstand([ohneBetrag], erwartung: _beide);
      expect((allein.eingetragen, allein.summe), (0, null));
    });

    test('ein Bescheid geht „keine Erklärung“ vor', () {
      final s = bescheidstand([_zeile(_p1, keine: true, bescheid: 10)], erwartung: _nurEine);
      expect((s.eingetragen, s.ohneErklaerung, s.summe), (1, 0, 10));
    });

    test('wer einen Stand hat, wird auch ohne Erwartung erwartet', () {
      Bescheidstand mit(SteuererklaerungZeile zwei) =>
          bescheidstand([_zeile(_p1, bescheid: 500.1), zwei], erwartung: _nurEine);
      (int, int, double?, bool) werte(Bescheidstand s) =>
          (s.eingetragen, s.erwartet, s.summe, s.vollstaendig);

      expect(werte(mit(_zeile(_p2, bescheid: -120.05))), (2, 2, 380.05, true));
      expect(werte(mit(_zeile(_p2, keine: true))), (1, 2, 500.1, true));
      expect(werte(mit(_zeile(_p2, abgegeben: true))), (1, 2, 500.1, false));
      // Nur Beiwerk ist kein Stand.
      expect(werte(mit(_zeile(_p2).copyWith(beratung: const Value(true)))), (1, 1, 500.1, true));
    });

    test('eine unbekannte Person und eine Erklärung der anderen Form zählen nie', () {
      final fremd = bescheidstand(
        [_zeile(_p1, bescheid: 5).copyWith(person: 'Person 3')],
        erwartung: _nurEine,
      );
      expect((fremd.eingetragen, fremd.erwartet, fremd.summe), (0, 1, null));
      final getrennt = bescheidstand(
        [_zeile(_p1, bescheid: 5), _zeile(Belegperson.gemeinsam, bescheid: 7)],
        erwartung: _nurEine,
      );
      expect((getrennt.erwartet, getrennt.summe), (1, 5));
      final gemeinsam = bescheidstand(
        [_zeile(_p1, bescheid: 5), _zeile(Belegperson.gemeinsam, bescheid: 7)],
        erwartung: const Steuererwartung(personen: [Belegperson.gemeinsam], sicher: true),
      );
      expect((gemeinsam.erwartet, gemeinsam.summe), (1, 7));
    });

    test('ohne erwartete Erklärung und bei unsicherer Erwartung nie vollständig', () {
      final keine = bescheidstand([_zeile(_p1, bescheid: 1)], erwartung: keineErwartung);
      expect(keine, Bescheidstand.leer);
      expect((keine.vollstaendig, keine.alleOhneErklaerung), (false, false));
      final unsicher = bescheidstand(
        [_zeile(_p1, bescheid: 1)],
        erwartung: const Steuererwartung(personen: [_p1], sicher: false),
      );
      expect((unsicher.vollstaendig, unsicher.summe), (false, 1));
    });

    group('bei unsicherer Erwartung mit genannter Form', () {
      Bescheidstand unsicher(
        List<SteuererklaerungZeile> zeilen, {
        List<Belegperson> personen = const [],
        List<Belegperson> form = const [_p1, _p2],
      }) =>
          bescheidstand(
            zeilen,
            erwartung: Steuererwartung(personen: personen, sicher: false, personenDerForm: form),
          );

      test('haben alle einen Stand, ist sie so gut wie eine sichere mit allen', () {
        for (final zeilen in [
          [_zeile(_p1, bescheid: 500.1), _zeile(_p2, bescheid: -120.05)],
          [_zeile(_p1, bescheid: 500.1), _zeile(_p2, keine: true)],
          [_zeile(_p1, keine: true), _zeile(_p2, keine: true)],
          [_zeile(_p1, bescheid: 500.1), _zeile(_p2, abgegeben: true)],
          [_zeile(_p1, abgegeben: true), _zeile(_p2, keine: true)],
        ]) {
          final stand = unsicher(zeilen);
          expect(stand, bescheidstand(zeilen, erwartung: _beide));
          expect(stand.sicher, isTrue);
          expect(unsicher(zeilen, personen: [_p1]), stand);
        }
        expect(
          unsicher(
            [_zeile(Belegperson.gemeinsam, bescheid: 7)],
            personen: [Belegperson.gemeinsam],
            form: [Belegperson.gemeinsam],
          ),
          const Bescheidstand(
            eingetragen: 1,
            ohneErklaerung: 0,
            erwartet: 1,
            summe: 7,
            vollstaendig: true,
            alleOhneErklaerung: false,
          ),
        );
      });

      test('sonst zählt, wer einen Stand hat, aber nichts ist vollständig', () {
        (int, int, int, double?) werte(Bescheidstand s) {
          expect((s.vollstaendig, s.alleOhneErklaerung, s.sicher), (false, false, false));
          return (s.eingetragen, s.ohneErklaerung, s.erwartet, s.summe);
        }

        expect(werte(unsicher([])), (0, 0, 0, null));
        expect(werte(unsicher([_zeile(_p1, bescheid: 500.1)])), (1, 0, 1, 500.1));
        expect(werte(unsicher([_zeile(_p2, keine: true)])), (0, 1, 1, null));
        expect(werte(unsicher([_zeile(_p2, abgegeben: true)])), (0, 0, 1, null));
        // Genannt oder mit Stand; Beiwerk ist keiner.
        expect(werte(unsicher([_zeile(_p1, bescheid: 5), _zeile(_p2)], personen: [_p2])),
            (1, 0, 2, 5));
        expect(werte(unsicher([_zeile(_p2).copyWith(beratung: const Value(true))])),
            (0, 0, 0, null));
      });

      test('was nicht zur Form passt, zählt nie', () {
        final getrennt = unsicher(
            [_zeile(_p1, bescheid: 5), _zeile(Belegperson.gemeinsam, bescheid: 7)]);
        expect((getrennt.erwartet, getrennt.summe, getrennt.sicher), (1, 5, false));
        final gemeinsam = unsicher(
          [_zeile(_p1, bescheid: 5), _zeile(_p2, bescheid: 7)],
          form: [Belegperson.gemeinsam],
        );
        expect((gemeinsam.erwartet, gemeinsam.summe, gemeinsam.sicher), (0, null, false));
      });

      test('ohne genannte Form zählt weiter nur, wen die Erwartung nennt', () {
        final stand = unsicher(
            [_zeile(_p1, bescheid: 5), _zeile(_p2, bescheid: 7)], form: const []);
        expect((stand.erwartet, stand.summe, stand.sicher), (0, null, false));
      });

      test('an einer sicheren Erwartung ändert die Form nichts', () {
        final zeilen = [_zeile(_p2, bescheid: 7)];
        for (final personen in [
          <Belegperson>[],
          [_p1],
          [_p1, _p2],
        ]) {
          expect(
            bescheidstand(
              zeilen,
              erwartung: Steuererwartung(
                  personen: personen, sicher: true, personenDerForm: const [_p1, _p2]),
            ),
            bescheidstand(zeilen, erwartung: Steuererwartung(personen: personen, sicher: true)),
          );
        }
      });
    });
  });

  group('fuehreSteuerNach', () {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    late AppDatenbank db;
    setUp(() => db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 6, 1)));
    tearDown(() => db.close());

    Future<JahrZeile> archiviere(
      double? ergebnis, {
      bool? vorlaeufig = false,
      double? schaetzung = 820,
      bool nachgetragen = false,
    }) async {
      await db.into(db.jahre).insert(
            JahreCompanion.insert(
              jahr: const Value(2026),
              einnahmen: 70000,
              ausgaben: 45000,
              gesamtvermoegen: 40000,
              schulden: 5000,
              nebenkostenErgebnis: const Value(-150),
              nebenkostenVorlaeufig: const Value(true),
              notiz: const Value('Umzug'),
              steuerErgebnis: Value(ergebnis),
              steuerVorlaeufig: Value(vorlaeufig),
              steuerSchaetzung: Value(schaetzung),
              abgeschlossenAm: Value(nachgetragen ? null : DateTime.utc(2027, 1, 10)),
            ),
            mode: InsertMode.insertOrReplace,
          );
      return db.select(db.jahre).getSingle();
    }

    Future<(double?, bool?)> nach(
      Bescheidstand vorher,
      Bescheidstand nachher, [
      Archivwahl? wahl,
    ]) async {
      final alt = await db.select(db.jahre).getSingle();
      await fuehreSteuerNach(db, 2026, vorher: vorher, nachher: nachher, wahl: wahl);
      final neu = await db.select(db.jahre).getSingle();
      // Nur Ergebnis und Kennzeichen der Steuer dürfen sich ändern.
      expect(
        neu.copyWith(
          steuerErgebnis: Value(alt.steuerErgebnis),
          steuerVorlaeufig: Value(alt.steuerVorlaeufig),
        ),
        alt,
      );
      return (neu.steuerErgebnis, neu.steuerVorlaeufig);
    }

    test('der letzte Bescheid ersetzt die Schätzung ohne Rückfrage', () async {
      await archiviere(820, vorlaeufig: true);
      expect(await nach(_stand(500.1), _stand(500.1, -120.05)), (380.05, false));
      await archiviere(820, vorlaeufig: true);
      expect(await nach(_stand(), _alleOhne), (null, false));
      await archiviere(null, vorlaeufig: null, nachgetragen: true);
      expect(await nach(_stand(500.1), _stand(500.1, -120.05)), (380.05, false));
    });

    test('der erste von zweien ändert nichts', () async {
      await archiviere(820, vorlaeufig: true);
      expect(await nach(_stand(), _stand(500.1)), (820, true));
      await archiviere(500);
      expect(await nach(_stand(), _stand(500.1)), (500, false));
    });

    test('fehlt wieder ein Bescheid, gilt die Schätzung', () async {
      final alle = _stand(500.1, -120.05);
      await archiviere(380.05);
      expect(await nach(alle, _stand(500.1)), (820, true));
      await archiviere(380.05, schaetzung: null);
      expect(await nach(alle, _stand(500.1)), (null, true));
      await archiviere(380.05, nachgetragen: true);
      expect(await nach(alle, _stand(500.1)), (null, null));
      await archiviere(null);
      expect(await nach(_alleOhne, _stand()), (820, true));
    });

    test('ein vorläufiger Betrag bleibt stehen, auch wenn er den Bescheiden gleicht', () async {
      for (final nachgetragen in [false, true]) {
        await archiviere(500.1, vorlaeufig: true, nachgetragen: nachgetragen);
        expect(await nach(_stand(500.1), _stand()), (500.1, true));
        await archiviere(380.05, vorlaeufig: true, nachgetragen: nachgetragen);
        expect(await nach(_stand(500.1, -120.05), _stand(500.1)), (380.05, true));
      }
    });

    test('ein leeres Ergebnis ohne Kennzeichen stammt nicht aus „keine Erklärung“', () async {
      await archiviere(null, vorlaeufig: null);
      expect(await nach(_stand(), _stand(500.1)), (null, null));
      expect(await nach(_alleOhne, _stand()), (null, null));
      final eine = bescheidstand([_zeile(_p1, keine: true)], erwartung: _beide);
      expect(await nach(eine, _stand(500.1)), (null, null));
    });

    test('ein geänderter Bescheid zählt sofort', () async {
      await archiviere(380.05);
      expect(await nach(_stand(500.1, -120.05), _stand(520.15, -120.05)), (400.1, false));
    });

    test('wird später eine zweite Erklärung erwartet, ist das Jahr wieder vorläufig', () async {
      final eine = bescheidstand([_zeile(_p1, bescheid: 500.1)], erwartung: _nurEine);
      await archiviere(500.1);
      expect(await nach(eine, _stand(500.1)), (820, true));
    });

    test('auch ein leeres Ergebnis aus „keine Erklärung“ ist dann wieder vorläufig', () async {
      final eine = bescheidstand([_zeile(_p1, keine: true)], erwartung: _beide);
      await archiviere(null);
      expect(await nach(eine, _stand()), (820, true));
      await archiviere(null, nachgetragen: true);
      expect(await nach(eine, _stand()), (null, null));
      // Neben einem Bescheid stammt „leer“ nicht aus den Erklärungen.
      final gemischt = bescheidstand(
        [_zeile(_p1, keine: true), _zeile(_p2, bescheid: 5)],
        erwartung: _beide,
      );
      await archiviere(null);
      expect(await nach(gemischt, _stand(null, 5)), (null, false));
    });

    test('ein Cent neben der Summe ist schon ein Betrag von Hand', () async {
      await archiviere(380.06);
      await expectLater(
        fuehreSteuerNach(db, 2026, vorher: _stand(500.1), nachher: _stand(500.1, -120.05)),
        throwsA(isA<ArchivbetragWeichtAb>()),
      );
    });

    test('was erst in der dritten Nachkommastelle abweicht, ist die Summe der Bescheide', () async {
      await archiviere(820.004);
      expect(archivVonHandErledigt(await db.select(db.jahre).getSingle(), _stand(820)), isFalse);
      expect(await nach(_stand(), _stand(820, 0)), (820, false));
      // Er gilt als Ergebnis aus den Bescheiden und weicht mit ihnen.
      await archiviere(820.004, schaetzung: 700);
      expect(await nach(_stand(820, 0), _stand(820)), (700, true));
    });

    test('ein Betrag von Hand weicht oder bleibt nur auf Wunsch', () async {
      final alle = _stand(500.1, -120.05);
      final alt = await archiviere(500);
      await expectLater(
        fuehreSteuerNach(db, 2026, vorher: _stand(500.1), nachher: alle),
        throwsA(isA<ArchivbetragWeichtAb>()
            .having((f) => (f.jahr, f.archiv, f.summe), 'Werte', (2026, 500, 380.05))
            .having(
              (f) => '$f',
              'Text',
              'Im Jahresabschluss 2026 steht als Steuerergebnis +500,00\u00A0€. '
                  'Aus den Bescheiden ergeben sich +380,05\u00A0€.',
            )),
      );
      expect(await db.select(db.jahre).getSingle(), alt);
      expect(await nach(_stand(500.1), alle, Archivwahl.behalten), (500, false));
      expect(await nach(_stand(500.1), alle, Archivwahl.ersetzen), (380.05, false));
    });

    test('auch ohne neue Summe fragt es nach dem Betrag von Hand', () async {
      Matcher ohneSumme() => throwsA(isA<ArchivbetragWeichtAb>()
          .having((f) => f.summe, 'summe', isNull)
          .having((f) => '$f', 'Text',
              'Im Jahresabschluss 2026 steht als Steuerergebnis +500,00\u00A0€.'));

      final alle = _stand(500.1, -120.05);
      await archiviere(500);
      for (final (vorher, nachher) in [(_stand(), _alleOhne), (alle, _stand(500.1))]) {
        await expectLater(
            fuehreSteuerNach(db, 2026, vorher: vorher, nachher: nachher), ohneSumme());
        expect(await nach(vorher, nachher, Archivwahl.behalten), (500, false));
      }
      expect(await nach(alle, _stand(500.1), Archivwahl.ersetzen), (820, true));
      await archiviere(500);
      expect(await nach(_stand(), _alleOhne, Archivwahl.ersetzen), (null, false));
    });

    test('steht die Summe schon von Hand da, gibt es keine Rückfrage', () async {
      await archiviere(380.05, vorlaeufig: null);
      expect(await nach(_stand(500.1), _stand(500.1, -120.05)), (380.05, false));
    });

    test('ohne Änderung, ohne Erwartung und bei unsicherer Erwartung bleibt alles', () async {
      await archiviere(500);
      final alle = _stand(500.1, -120.05);
      expect(await nach(alle, _stand(500.1, -120.05)), (500, false));
      expect(await nach(alle, Bescheidstand.leer), (500, false));
      final unsicher = bescheidstand(
        [_zeile(_p1, bescheid: 1), _zeile(_p2, bescheid: 1)],
        erwartung: const Steuererwartung(personen: [_p1, _p2], sicher: false),
      );
      expect(await nach(alle, unsicher), (500, false));
    });

    test('steht nicht fest, ob einer fehlt, wird nur ein Ergebnis aus Bescheiden zurückgestellt',
        () async {
      Bescheidstand unsicher([double? eins, double? zwei]) => bescheidstand(
            [
              if (eins != null) _zeile(_p1, bescheid: eins),
              if (zwei != null) _zeile(_p2, bescheid: zwei),
            ],
            erwartung: const Steuererwartung(
                personen: [], sicher: false, personenDerForm: [_p1, _p2]),
          );
      final alle = unsicher(500.1, -120.05);
      expect(alle, _stand(500.1, -120.05));

      for (final nachher in [unsicher(500.1), unsicher(null, 7), unsicher()]) {
        await archiviere(380.05);
        expect(await nach(alle, nachher), (820, true));
        await archiviere(380.05, schaetzung: null);
        expect(await nach(alle, nachher), (null, true));
        await archiviere(380.05, nachgetragen: true);
        expect(await nach(alle, nachher), (null, null));
        await archiviere(null);
        expect(await nach(_alleOhne, nachher), (820, true));
        // Von Hand bleibt es, ohne Frage und auch gegen eine Wahl.
        await archiviere(500);
        for (final wahl in [null, ...Archivwahl.values]) {
          expect(await nach(alle, nachher, wahl), (500, false));
        }
        await archiviere(700, vorlaeufig: true);
        expect(await nach(alle, nachher), (700, true));
      }
      // Die Summe eines einzelnen Bescheids gilt nie als Ergebnis.
      await archiviere(820, vorlaeufig: true);
      expect(await nach(unsicher(), unsicher(500.1)), (820, true));
      // Ein unveränderter Stand ändert nichts.
      await archiviere(500.1);
      expect(await nach(unsicher(500.1), unsicher(500.1)), (500.1, false));
    });

    test('ohne archiviertes Jahr geschieht nichts', () async {
      await fuehreSteuerNach(db, 2026, vorher: _stand(), nachher: _stand(1, 2));
      expect(await db.select(db.jahre).get(), isEmpty);
    });

    test('liesBescheidstand liest nur das eine Jahr', () async {
      await db.into(db.steuererklaerungen).insert(_zeile(_p1, bescheid: 500.1));
      await db.into(db.steuererklaerungen).insert(_zeile(_p2, bescheid: -120.05));
      await db
          .into(db.steuererklaerungen)
          .insert(_zeile(_p1, bescheid: 7).copyWith(steuerjahr: 2025));
      expect(await liesBescheidstand(db, 2026, erwartung: _beide), _stand(500.1, -120.05));
      expect((await liesBescheidstand(db, 2025, erwartung: _nurEine)).summe, 7);
    });

    test('archivVonHandErledigt', () async {
      final alle = _stand(500.1, -120.05);
      expect(archivVonHandErledigt(null, alle), isFalse);
      // Vorläufig ist nichts erledigt.
      expect(archivVonHandErledigt(await archiviere(820, vorlaeufig: true), _stand()), isFalse);
      // Aus den Bescheiden, dann von Hand.
      expect(archivVonHandErledigt(await archiviere(380.05), alle), isFalse);
      expect(archivVonHandErledigt(await archiviere(1015.5), alle), isTrue);
      // Ein beschädigter Betrag gleicht keiner Summe – und bricht nichts ab.
      expect(archivVonHandErledigt(await archiviere(double.infinity), alle), isTrue);
      expect(archivVonHandErledigt(await archiviere(1015.5), _stand()), isTrue);
      expect(archivVonHandErledigt(await archiviere(-410, vorlaeufig: null), _stand()), isTrue);
      // Ohne Betrag nur, wenn es ausdrücklich endgültig ist.
      expect(archivVonHandErledigt(await archiviere(null), _stand()), isTrue);
      expect(archivVonHandErledigt(await archiviere(null, vorlaeufig: null), _stand()), isFalse);
      expect(archivVonHandErledigt(await archiviere(null), _alleOhne), isFalse);
      // Schon ein „keine Erklärung“ erklärt das leere Ergebnis; für die andere
      // Person ist damit nichts entschieden.
      final eineOhne = bescheidstand([_zeile(_p1, keine: true)], erwartung: _beide);
      expect(archivVonHandErledigt(await archiviere(null), eineOhne), isFalse);
      // Neben dem Bescheid einer Person bleibt ein anderer Betrag von Hand.
      expect(archivVonHandErledigt(await archiviere(500), _stand(300)), isTrue);
      // Eine Zeile, die nur die Beratung nennt, ist kein Stand.
      final nurBeratung = bescheidstand(
        [_zeile(_p1).copyWith(beratung: const Value(true))],
        erwartung: _nurEine,
      );
      expect(archivVonHandErledigt(await archiviere(null), nurBeratung), isTrue);
    });
  });
}
