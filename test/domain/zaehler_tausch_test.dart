// Zählertausch am letzten Tag des Abrechnungsjahres: womit das neue Jahr
// beginnt, wann ein nachgetragener Tausch den Beginn mitzieht und welche
// vorhandenen Stände noch vom alten Zähler stammen.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/tausch.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verbrauch vom Beginn des neuen Jahres bis zur Ablesung 405 im März, wenn der
/// Zähler am 31.12.2026 bei [alt] gegen einen mit 5 getauscht wurde.
double verbrauch({required double alt, required double standBeiBeginn}) {
  final reihe = Standreihe([
    (datum: datum(2026, 12, 31), stand: alt, neuerStand: 5),
    (datum: datum(2027, 3, 1), stand: 405, neuerStand: null),
  ]);
  return reihe.ablesungen.last.stand - reihe.durchlaufend(datum(2027, 1, 1), standBeiBeginn);
}

void main() {
  group('Verbrauch über einen Tausch', () {
    test('mitten im Jahr: beide Zähler zusammen', () {
      final reihe = Standreihe([
        (datum: datum(2026, 1, 1), stand: 1000, neuerStand: null),
        (datum: datum(2026, 6, 1), stand: 1600, neuerStand: 5),
        (datum: datum(2026, 12, 1), stand: 405, neuerStand: null),
      ]);
      expect(reihe.ablesungen.last.stand - reihe.ablesungen.first.stand, 600 + 400);
    });

    test('am letzten Tag des Jahres: mit dem Stand des neuen Zählers stimmt es', () {
      // So rechnet ein vorhandener Haushalt, bis der Stand berichtigt ist.
      expect(verbrauch(alt: 1600, standBeiBeginn: 1600), -1195);
      final richtig = wirksamerStand((stand: 1600, neuerStand: 5), 1600)!;
      expect(verbrauch(alt: 1600, standBeiBeginn: richtig), 400);
    });

    test('auch wenn Ablesung und Endstand der Abrechnung abweichen', () {
      expect(verbrauch(alt: 1590, standBeiBeginn: 1600), -1195);
      final richtig = mitgezogenerBeginn(
        standBeiBeginn: 1600,
        vorher: (stand: 1590, neuerStand: null),
        nachher: (stand: 1590, neuerStand: 5),
        endstand: 1600,
      )!;
      expect(verbrauch(alt: 1590, standBeiBeginn: richtig), 400);
    });
  });

  test('wirksamer Stand: neuer Zähler, dann Endstand, dann Ablesung, sonst keiner', () {
    expect(wirksamerStand((stand: 1590, neuerStand: 5), 1600), 5);
    expect(wirksamerStand((stand: 1590, neuerStand: 0), 1600), 0);
    expect(wirksamerStand((stand: 1590, neuerStand: null), 1600), 1600);
    expect(wirksamerStand(null, 1600), 1600);
    expect(wirksamerStand((stand: 1590, neuerStand: null), null), 1590);
    expect(wirksamerStand(null, null), isNull);
  });

  group('Der Beginn zieht mit', () {
    const Vortagsablesung ohne = (stand: 1600, neuerStand: null);
    const Vortagsablesung mitTausch = (stand: 1600, neuerStand: 5);

    // Name, Beginn, Ablesung davor, danach, Endstand der Abrechnung, erwartet.
    final faelle = <(String, double?, Vortagsablesung?, Vortagsablesung?, double?, double?)>[
      ('Tausch an vorhandener Ablesung nachgetragen', 1600, ohne, mitTausch, null, 5),
      ('ebenso mit Abrechnung', 1600, ohne, mitTausch, 1600, 5),
      ('Einbaustand berichtigt', 5, mitTausch, (stand: 1600, neuerStand: 7), 1600, 7),
      ('Ablesung mit Tausch gelöscht, mit Abrechnung', 5, mitTausch, null, 1600, 1600),
      ('Ablesung mit Tausch gelöscht, ohne Abrechnung', 5, mitTausch, null, null, null),
      ('nur der Tausch entfernt, ohne Abrechnung', 5, mitTausch, ohne, null, 1600),
      ('Beginn von Hand gesetzt', 3, ohne, mitTausch, 1600, null),
      (
        'Ablesung weicht vom Endstand ab, Beginn vom Endstand',
        1600,
        (stand: 1590, neuerStand: null),
        (stand: 1590, neuerStand: 5),
        1600,
        5,
      ),
      (
        'Ablesung weicht vom Endstand ab, Beginn von der Ablesung',
        1590,
        (stand: 1590, neuerStand: null),
        (stand: 1590, neuerStand: 5),
        1600,
        5,
      ),
      ('neue Ablesung mit Tausch, davor nichts', 1600, null, mitTausch, null, 5),
      (
        'Ablesung berichtigt, mit Abrechnung',
        1600,
        ohne,
        (stand: 1610, neuerStand: null),
        1600,
        null,
      ),
      (
        'Ablesung berichtigt, ohne Abrechnung',
        1600,
        ohne,
        (stand: 1610, neuerStand: null),
        null,
        1610,
      ),
      // Der Beginn stammt noch vom alten Zähler, geändert ist nur die Notiz.
      ('Stände unverändert', 1600, mitTausch, mitTausch, 1600, null),
      ('Beginn noch vom alten Zähler, Einbaustand berichtigt', 1600, mitTausch,
          (stand: 1600, neuerStand: 7), 1600, 7),
      ('Tausch samt Stand berichtigt, Beginn vom bisherigen Stand', 1600, ohne,
          (stand: 1605, neuerStand: 5), 1580, 5),
      ('ohne Tausch genügt der abgelesene Stand nicht', 1600, null, ohne, 1580, null),
      ('Beginn steht schon richtig', 5, ohne, mitTausch, 1600, null),
      ('kein Stand bei Beginn', null, ohne, mitTausch, 1600, null),
      ('nirgends eine Ablesung', 1600, null, null, 1600, null),
    ];

    for (final (name, beginn, vorher, nachher, endstand, erwartet) in faelle) {
      test(name, () {
        expect(
          mitgezogenerBeginn(
            standBeiBeginn: beginn,
            vorher: vorher,
            nachher: nachher,
            endstand: endstand,
          ),
          erwartet,
        );
      });
    }

    test('verglichen wird mit einem Spielraum nur für Rechenreste', () {
      double? bei(double beginn) => mitgezogenerBeginn(
            standBeiBeginn: beginn,
            vorher: const (stand: 0.3, neuerStand: null),
            nachher: const (stand: 0.3, neuerStand: 5),
            endstand: null,
          );
      expect(0.1 + 0.2 == 0.3, isFalse);
      expect(bei(0.1 + 0.2), 5);
      expect(bei(0.300001), isNull);
    });
  });

  group('Beginnt mit der Abrechnung ein neues Jahr?', () {
    bool neu({
      DateTime? bis,
      DateTime? bisherBis,
      DateTime? beginn,
      DateTime? abgeschlossenAm,
      List<DateTime> andere = const [],
    }) =>
        beginntNeuesJahr(
          bis: bis ?? datum(2026, 12, 31),
          bisherBis: bisherBis,
          abrechnungsbeginn: beginn,
          abgeschlossenAm: abgeschlossenAm,
          andereEnden: andere,
        );

    test('laufender Zähler: Beginn leer oder nicht nach dem Ende', () {
      expect(neu(), isTrue);
      expect(neu(beginn: datum(2026, 1, 1)), isTrue);
      expect(neu(beginn: datum(2026, 12, 31)), isTrue);
      expect(neu(beginn: datum(2027, 1, 1)), isFalse);
    });

    test('nicht, wenn eine andere später endet', () {
      final beginn = datum(2026, 1, 1);
      expect(neu(beginn: beginn, andere: [datum(2025, 12, 31)]), isTrue);
      expect(neu(beginn: beginn, andere: [datum(2026, 12, 31)]), isTrue);
      expect(neu(beginn: beginn, andere: [datum(2027, 1, 1)]), isFalse);
      // Auch dann nicht, wenn der Beginn aus dieser stammt.
      expect(
        neu(
          bisherBis: datum(2026, 12, 31),
          beginn: datum(2027, 1, 1),
          andere: [datum(2027, 12, 31)],
        ),
        isFalse,
      );
    });

    test('abgeschlossener Zähler: nur, wenn er danach noch läuft', () {
      final letzter = datum(2026, 12, 31);
      bool bei(DateTime bis) =>
          neu(bis: bis, beginn: datum(2026, 1, 1), abgeschlossenAm: letzter);
      expect(bei(datum(2026, 12, 30)), isTrue);
      expect(bei(datum(2026, 12, 31)), isFalse);
      expect(bei(datum(2027, 1, 1)), isFalse);
    });

    test('stammt der Beginn aus dieser Abrechnung, zieht er immer mit', () {
      for (final bis in [datum(2026, 12, 15), datum(2026, 12, 31), datum(2027, 1, 5)]) {
        expect(
          neu(
            bis: bis,
            bisherBis: datum(2026, 12, 31),
            beginn: datum(2027, 1, 1),
            abgeschlossenAm: datum(2026, 12, 31),
          ),
          isTrue,
        );
      }
      // Einen Tag daneben stammt er nicht aus ihr.
      expect(
        neu(
          bisherBis: datum(2026, 12, 30),
          beginn: datum(2027, 1, 1),
          abgeschlossenAm: datum(2026, 12, 31),
        ),
        isFalse,
      );
    });

    test('ohne letzten Tag gilt die bisherige Bedingung', () {
      final tage = [for (var i = 0; i < 8; i++) plusTage(datum(2026, 12, 28), i)];
      for (final bis in tage) {
        for (final bisherBis in [null, ...tage]) {
          for (final beginn in [null, ...tage]) {
            for (final andere in tage) {
              final ausDieser = bisherBis != null && beginn == plusTage(bisherBis, 1);
              final bisher = !andere.isAfter(bis) &&
                  (ausDieser || beginn == null || !beginn.isAfter(bis));
              expect(
                neu(bis: bis, bisherBis: bisherBis, beginn: beginn, andere: [andere]),
                bisher,
                reason: '$bis · $bisherBis · $beginn · $andere',
              );
            }
          }
        }
      }
    });
  });

  group('Stände, die noch vom alten Zähler stammen', () {
    final silvester = datum(2026, 12, 31);
    final neujahr = datum(2027, 1, 1);

    List<Tauschbefund> pruefe({
      double? beginnstand = 1600,
      bool istVorrat = false,
      DateTime? beginn,
      double abgelesen = 1600,
      double? neuerStand = 5,
      List<({int id, int zaehlerId, DateTime von, DateTime bis, double anfangsstand,
              double endstand})>
          abrechnungen = const [],
    }) =>
        pruefeTausch(
          zaehler: [
            (id: 7, istVorrat: istVorrat, beginn: beginn ?? neujahr, standBeiBeginn: beginnstand),
          ],
          staende: [
            (zaehlerId: 7, datum: silvester, stand: abgelesen, neuerStand: neuerStand),
            // Ein anderer Zähler am selben Tag geht niemanden etwas an.
            (zaehlerId: 8, datum: silvester, stand: 1600, neuerStand: 99),
          ],
          abrechnungen: abrechnungen,
        );

    final befund = (
      zaehlerId: 7,
      abrechnungId: null,
      tauschtag: silvester,
      bisher: 1600.0,
      richtig: 5.0,
    );
    final jahr2026 = (
      id: 1,
      zaehlerId: 7,
      von: datum(2026, 1, 1),
      bis: silvester,
      anfangsstand: 1000.0,
      endstand: 1600.0,
    );
    final jahr2027 = (
      id: 2,
      zaehlerId: 7,
      von: neujahr,
      bis: datum(2027, 12, 31),
      anfangsstand: 1600.0,
      endstand: 405.0,
    );

    test('Stand bei Beginn gleich der Ablesung am Tauschtag', () {
      expect(pruefe(), [befund]);
    });

    test('Stand bei Beginn gleich dem Endstand der Abrechnung', () {
      expect(pruefe(abgelesen: 1590, abrechnungen: [jahr2026]), [befund]);
      // Ohne diese Abrechnung ist 1.600 ein von Hand gesetzter Stand.
      expect(pruefe(abgelesen: 1590), isEmpty);
    });

    test('nur eine Abrechnung bis genau zum Tauschtag und dieses Zählers zählt', () {
      final frueher = (
        id: 3,
        zaehlerId: 7,
        von: datum(2026, 1, 1),
        bis: datum(2026, 12, 30),
        anfangsstand: 1000.0,
        endstand: 1600.0,
      );
      final fremd = (
        id: 4,
        zaehlerId: 8,
        von: datum(2026, 1, 1),
        bis: silvester,
        anfangsstand: 1000.0,
        endstand: 1600.0,
      );
      expect(pruefe(abgelesen: 1590, abrechnungen: [frueher, fremd]), isEmpty);
    });

    test('Anfangsstand der Folgeabrechnung, nach Ablesung oder Endstand', () {
      final folge = (
        zaehlerId: 7,
        abrechnungId: 2,
        tauschtag: silvester,
        bisher: 1600.0,
        richtig: 5.0,
      );
      final spaeter = datum(2028, 1, 1);
      expect(pruefe(beginn: spaeter, beginnstand: 405, abrechnungen: [jahr2027]), [folge]);
      expect(
        pruefe(
          beginn: spaeter,
          beginnstand: 405,
          abgelesen: 1590,
          abrechnungen: [jahr2026, jahr2027],
        ),
        [folge],
      );
      // Beide Lagen zugleich: erst der Zähler, dann die Abrechnung.
      expect(pruefe(abrechnungen: [jahr2026, jahr2027]), [befund, folge]);
    });

    test('kein Befund: richtiger Stand, von Hand gesetzt, kein Tausch, Vorrat', () {
      expect(pruefe(beginnstand: 5), isEmpty);
      expect(pruefe(beginnstand: 3), isEmpty);
      expect(pruefe(beginnstand: null), isEmpty);
      expect(pruefe(neuerStand: null), isEmpty);
      expect(pruefe(istVorrat: true, abrechnungen: [jahr2026, jahr2027]), isEmpty);
      // Der neue Zähler beginnt zufällig beim Stand des alten.
      expect(pruefe(neuerStand: 1600), isEmpty);
    });

    test('kein Befund, wenn der Beginn nicht am Tag nach dem Tausch liegt', () {
      expect(pruefe(beginn: silvester), isEmpty);
      expect(pruefe(beginn: datum(2027, 1, 2)), isEmpty);
    });

    test('ohne Beginn bleibt nur die Folgeabrechnung', () {
      final befunde = pruefeTausch(
        zaehler: const [(id: 7, istVorrat: false, beginn: null, standBeiBeginn: 1600)],
        staende: [(zaehlerId: 7, datum: silvester, stand: 1600, neuerStand: 5)],
        abrechnungen: [jahr2027],
      );
      expect(befunde.single.abrechnungId, 2);
    });
  });

  group('Die Ablesungen nach dem Speichern einer Abrechnung', () {
    final silvester = datum(2026, 12, 31);
    final november = datum(2026, 11, 30);
    final Zaehlerablesung sommer =
        (id: 1, datum: datum(2026, 7, 1), stand: 2000, neuerStand: null, notiz: '');

    Zaehlerablesung eigene({
      DateTime? am,
      double stand = 3200,
      double? neuerStand,
      String notiz = notizJahresabrechnung,
    }) =>
        (id: 2, datum: am ?? silvester, stand: stand, neuerStand: neuerStand, notiz: notiz);

    Ablesungsfolge folge(
      List<Zaehlerablesung> vorher, {
      DateTime? bis,
      double endstand = 3200,
      DateTime? bisherBis,
      double bisherEndstand = 3200,
      DateTime? abgeschlossenAm,
      bool istVorrat = false,
      List<DateTime> andereEnden = const [],
    }) =>
        ablesungenNachAbrechnung(
          vorher: vorher,
          bis: bis ?? silvester,
          endstand: endstand,
          bisher: bisherBis == null ? null : (bis: bisherBis, endstand: bisherEndstand),
          abgeschlossenAm: abgeschlossenAm,
          istVorrat: istVorrat,
          andereEnden: andereEnden,
        );

    List<(DateTime, double, double?)> danach(Ablesungsfolge f) =>
        [for (final a in f.danach) (a.datum, a.stand, a.neuerStand)];

    test('neue Abrechnung: Am letzten Tag entsteht eine, eine vorhandene bleibt', () {
      final leer = folge([sommer]);
      expect((leer.entsteht, leer.folgt, leer.entfaellt), (true, null, null));
      expect(danach(leer), [(sommer.datum, 2000.0, null), (silvester, 3200.0, null)]);

      // Auch die einer anderen Abrechnung: Sie gehört nicht zu dieser.
      for (final notiz in ['', notizJahresabrechnung]) {
        final belegt = folge([sommer, eigene(stand: 3100, notiz: notiz)]);
        expect((belegt.entsteht, belegt.folgt, belegt.entfaellt), (false, null, null));
        expect(danach(belegt), [(sommer.datum, 2000.0, null), (silvester, 3100.0, null)]);
      }
    });

    test('gleiches Ende: Die eigene folgt dem Endstand, eine fremde bleibt', () {
      final f = folge([sommer, eigene()], endstand: 3300, bisherBis: silvester);
      expect((f.entsteht, f.folgt, f.entfaellt), (false, 2, null));
      expect(danach(f), [(sommer.datum, 2000.0, null), (silvester, 3300.0, null)]);

      final tausch =
          folge([eigene(neuerStand: 5)], endstand: 3300, bisherBis: silvester);
      expect(danach(tausch), [(silvester, 3300.0, 5.0)]);

      final fremd = folge([eigene(notiz: 'selbst')], endstand: 3300, bisherBis: silvester);
      expect((fremd.entsteht, fremd.folgt, fremd.entfaellt), (false, null, null));
      expect(danach(fremd), [(silvester, 3200.0, null)]);
    });

    test('anderes Ende: Die eigene am bisherigen Tag fällt weg', () {
      final f = folge([sommer, eigene()], bis: november, endstand: 3000, bisherBis: silvester);
      expect((f.entsteht, f.folgt, f.entfaellt), (true, null, 2));
      expect(danach(f), [(sommer.datum, 2000.0, null), (november, 3000.0, null)]);

      // Rechenreste zählen nicht als geändert.
      expect(folge([eigene(stand: 3200 + 1e-10)], bis: november, bisherBis: silvester).entfaellt,
          2);
    });

    test('am neuen Ende steht schon eine: Sie bleibt, die am bisherigen fällt weg', () {
      for (final notiz in ['', notizJahresabrechnung]) {
        final Zaehlerablesung dort =
            (id: 3, datum: november, stand: 2990, neuerStand: null, notiz: notiz);
        final f = folge([dort, eigene()], bis: november, endstand: 3000, bisherBis: silvester);
        expect((f.entsteht, f.folgt, f.entfaellt), (false, null, 2));
        expect(danach(f), [(november, 2990.0, null)]);
      }
    });

    test('die am bisherigen Ende bleibt in jedem dieser Fälle', () {
      final f = {
        'andere Notiz': folge([eigene(notiz: 'Jahresabrechnung geprüft')],
            bis: november, bisherBis: silvester),
        'anderer Stand': folge([eigene(stand: 3201)], bis: november, bisherBis: silvester),
        'Tausch': folge([eigene(neuerStand: 5)], bis: november, bisherBis: silvester),
        'andere Abrechnung endet dort': folge([eigene()],
            bis: november, bisherBis: silvester, andereEnden: [datum(2025, 12, 31), silvester]),
        'abgeschlossen':
            folge([eigene()], bis: november, bisherBis: silvester, abgeschlossenAm: silvester),
        'Vorrat': folge([eigene()], bis: november, bisherBis: silvester, istVorrat: true),
        'neue Abrechnung': folge([eigene()], bis: november),
      };
      f.forEach((grund, folge) {
        expect((folge.entsteht, folge.entfaellt), (true, null), reason: grund);
        expect(folge.danach.map((a) => a.datum), [silvester, november], reason: grund);
      });
      // Endet eine andere an einem anderen Tag, schützt das nicht.
      expect(
        folge([eigene()], bis: november, bisherBis: silvester, andereEnden: [november]).entfaellt,
        2,
      );
    });
  });

  group('Womit das Jahr nach dem Speichern einer Abrechnung beginnt', () {
    final ende2024 = datum(2024, 12, 31);
    final ende2025 = datum(2025, 12, 31);
    final silvester = datum(2026, 12, 31);
    final neujahr = datum(2027, 1, 1);
    final Zaehlerabschnitt jahr2025 = (id: 1, bis: ende2025, endstand: 1000);

    /// Ohne Angabe: die Abrechnung für 2024 mit 800, deren Ende vom 31.12.2026
    /// berichtigt wird und aus der der Beginn stammt.
    ({DateTime beginn, double stand})? danach({
      DateTime? bis,
      double endstand = 800,
      DateTime? bisherBis,
      bool neu = false,
      DateTime? beginn,
      bool ohneBeginn = false,
      DateTime? abgeschlossenAm,
      bool istVorrat = false,
      List<Zaehlerabschnitt>? andere,
      List<Rohablesung> ablesungen = const [],
    }) =>
        beginnNachAbrechnung(
          bis: bis ?? ende2024,
          endstand: endstand,
          bisherBis: neu ? null : bisherBis ?? silvester,
          abrechnungsbeginn: ohneBeginn ? null : beginn ?? neujahr,
          abgeschlossenAm: abgeschlossenAm,
          istVorrat: istVorrat,
          andere: andere ?? [jahr2025],
          ablesungen: ablesungen,
        );

    final nach2025 = (beginn: datum(2026, 1, 1), stand: 1000.0);

    test('endet eine andere später, geht es nach der spätesten weiter', () {
      expect(danach(), nach2025);
      expect(danach(andere: [jahr2025, (id: 5, bis: ende2024, endstand: 801)]), nach2025);
      expect(danach(andere: [(id: 5, bis: datum(2025, 6, 30), endstand: 900), jahr2025]),
          nach2025);
      // Ein Tag Unterschied reicht; am selben Tag bestimmt sie selbst.
      expect(danach(bis: datum(2025, 12, 30)), nach2025);
      expect(danach(bis: ende2025), (beginn: datum(2026, 1, 1), stand: 800.0));
    });

    test('bei gleichem spätestem Ende die zuletzt festgehaltene, in jeder Reihenfolge', () {
      final zwei = <Zaehlerabschnitt>[
        (id: 4, bis: ende2025, endstand: 1010),
        (id: 7, bis: ende2025, endstand: 1020),
      ];
      expect(danach(andere: zwei)?.stand, 1020);
      expect(danach(andere: zwei.reversed.toList())?.stand, 1020);
    });

    test('ein Tausch am letzten Tag der spätesten zählt, sonst ihr Endstand', () {
      expect(danach(ablesungen: [(datum: ende2025, stand: 990, neuerStand: 5)]),
          (beginn: datum(2026, 1, 1), stand: 5.0));
      expect(danach(ablesungen: [(datum: ende2025, stand: 990, neuerStand: 0)])?.stand, 0);
      expect(danach(ablesungen: [(datum: ende2025, stand: 990, neuerStand: null)])?.stand, 1000);
      expect(
        danach(ablesungen: [
          (datum: ende2024, stand: 800, neuerStand: 5),
          (datum: silvester, stand: 800, neuerStand: 6),
        ])?.stand,
        1000,
      );
    });

    test('auch nach dem Abschließen, vor und nach dem letzten Tag', () {
      expect(danach(abgeschlossenAm: silvester), nach2025);
      expect(danach(abgeschlossenAm: datum(2025, 6, 30)), nach2025);
    });

    test('der Beginn bleibt, wenn er nicht aus ihr stammt', () {
      expect(danach(beginn: datum(2027, 1, 2)), isNull);
      expect(danach(beginn: silvester), isNull);
      expect(danach(ohneBeginn: true), isNull);
      expect(danach(neu: true), isNull);
    });

    test('der Beginn bleibt bei unverändertem Ende und bei einem Vorrat', () {
      expect(danach(bis: ende2024, bisherBis: ende2024, beginn: datum(2025, 1, 1)), isNull);
      expect(danach(istVorrat: true), isNull);
    });

    test('stellt sie selbst um, geht es nach ihr weiter', () {
      final tausch = <Rohablesung>[(datum: silvester, stand: 3190, neuerStand: 5)];
      ({DateTime beginn, double stand})? selbst({
        List<Rohablesung> ablesungen = const [],
        bool istVorrat = false,
      }) =>
          danach(
            bis: silvester,
            endstand: 3200,
            neu: true,
            beginn: datum(2026, 1, 1),
            istVorrat: istVorrat,
            ablesungen: ablesungen,
          );
      expect(selbst(), (beginn: neujahr, stand: 3200.0));
      expect(selbst(ablesungen: tausch), (beginn: neujahr, stand: 5.0));
      // Ein Vorrat kennt keinen Tausch.
      expect(selbst(ablesungen: tausch, istVorrat: true), (beginn: neujahr, stand: 3200.0));
      // Mit gleichem Ende folgt der Stand, und hinter alle anderen verlegt der Tag.
      expect(danach(bis: silvester, endstand: 3250), (beginn: neujahr, stand: 3250.0));
      expect(danach(bis: datum(2027, 1, 31), endstand: 3300),
          (beginn: datum(2027, 2, 1), stand: 3300.0));
    });

    test('ob sie selbst umstellt, sagt genau beginntNeuesJahr', () {
      final tage = [for (var i = 0; i < 6; i++) plusTage(datum(2026, 12, 28), i)];
      for (final bis in tage) {
        for (final bisherBis in [null, ...tage]) {
          for (final beginn in [null, ...tage]) {
            for (final andere in tage) {
              for (final letzter in [null, tage[2]]) {
                final selbst = beginntNeuesJahr(
                  bis: bis,
                  bisherBis: bisherBis,
                  abrechnungsbeginn: beginn,
                  abgeschlossenAm: letzter,
                  andereEnden: [andere],
                );
                final berichtigt = bisherBis != null &&
                    bisherBis != bis &&
                    beginn == plusTage(bisherBis, 1) &&
                    andere.isAfter(bis);
                expect(
                  beginnNachAbrechnung(
                    bis: bis,
                    endstand: 1,
                    bisherBis: bisherBis,
                    abrechnungsbeginn: beginn,
                    abgeschlossenAm: letzter,
                    istVorrat: false,
                    andere: [(id: 1, bis: andere, endstand: 2)],
                    ablesungen: const [],
                  ),
                  selbst
                      ? (beginn: plusTage(bis, 1), stand: 1.0)
                      : berichtigt
                          ? (beginn: plusTage(andere, 1), stand: 2.0)
                          : null,
                  reason: '$bis · $bisherBis · $beginn · $andere · $letzter',
                );
              }
            }
          }
        }
      }
    });
  });

  group('Womit das Jahr nach dem Löschen einer Abrechnung beginnt', () {
    final von = datum(2026, 1, 1);
    final bis = datum(2026, 12, 31);
    final neujahr = datum(2027, 1, 1);

    ({DateTime beginn, double? stand})? danach(
      List<({int id, DateTime bis, double endstand})> andere, {
      DateTime? beginn,
      bool ohneBeginn = false,
      bool istVorrat = false,
      List<Rohablesung> ablesungen = const [],
    }) =>
        beginnNachLoeschen(
          von: von,
          bis: bis,
          anfangsstand: 1000,
          abrechnungsbeginn: ohneBeginn ? null : beginn ?? neujahr,
          istVorrat: istVorrat,
          andere: andere,
          ablesungen: ablesungen,
        );

    test('hat sie das Jahr nicht bestimmt, bleibt der Beginn', () {
      final gleiche = [(id: 1, bis: bis, endstand: 3200.0)];
      expect(danach(gleiche, beginn: von), isNull);
      expect(danach(gleiche, beginn: datum(2027, 1, 2)), isNull);
      expect(danach(gleiche, ohneBeginn: true), isNull);
    });

    test('ohne andere, oder endet sie vor dem Zeitraum: wieder mit dem Zeitraum', () {
      expect(danach([]), (beginn: von, stand: 1000.0));
      expect(
        danach([(id: 1, bis: datum(2025, 12, 31), endstand: 990)]),
        (beginn: von, stand: 1000.0),
      );
    });

    test('die späteste verbliebene bestimmt den Beginn', () {
      expect(danach([(id: 1, bis: bis, endstand: 3210)]), (beginn: neujahr, stand: 3210.0));
      expect(
        danach([
          (id: 3, bis: datum(2026, 6, 30), endstand: 2000),
          (id: 1, bis: datum(2026, 11, 30), endstand: 3000),
        ]),
        (beginn: datum(2026, 12, 1), stand: 3000.0),
      );
      // Am ersten Tag des Zeitraums reicht es gerade noch.
      expect(danach([(id: 1, bis: von, endstand: 1005)]),
          (beginn: datum(2026, 1, 2), stand: 1005.0));
    });

    test('bei gleichem Ende die zuletzt festgehaltene, in jeder Reihenfolge', () {
      final zwei = [(id: 4, bis: bis, endstand: 3210.0), (id: 7, bis: bis, endstand: 3220.0)];
      expect(danach(zwei)?.stand, 3220);
      expect(danach(zwei.reversed.toList())?.stand, 3220);
    });

    test('nach einem Tausch am letzten Tag zählt der Stand des neuen Zählers', () {
      final gleiche = [(id: 1, bis: bis, endstand: 3200.0)];
      expect(
        danach(gleiche, ablesungen: [(datum: bis, stand: 3190, neuerStand: 5)])?.stand,
        5,
      );
      // Ohne Tausch geht der Endstand der Ablesung vor.
      expect(
        danach(gleiche, ablesungen: [(datum: bis, stand: 3190, neuerStand: null)])?.stand,
        3200,
      );
      // Ein Tausch an einem anderen Tag zählt nicht.
      expect(
        danach(gleiche, ablesungen: [(datum: von, stand: 1000, neuerStand: 5)])?.stand,
        3200,
      );
    });

    test('ein Vorrat beginnt immer wieder mit dem Zeitraum', () {
      expect(danach([(id: 1, bis: bis, endstand: 3200)], istVorrat: true),
          (beginn: von, stand: 1000.0));
    });
  });
}
