// Bewilligte Leistungen: Arten, Lage am Stichtag, Betrag, erledigte Anträge und
// die Lage je Leistung.
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

Bewilligung b(
  int id, {
  String art = 'wohngeld',
  DateTime? von,
  DateTime? bis,
  double? betrag,
  DateTime? antrag,
  DateTime? bescheid,
  int? einnahme,
}) =>
    Bewilligung(
      id: id,
      artText: art,
      von: von,
      bis: bis,
      betragMonat: betrag,
      beantragtAm: antrag,
      bescheidVom: bescheid,
      einnahmeId: einnahme,
    );

void main() {
  const wohngeld = Bewilligungsart.wohngeld;

  group('Arten', () {
    test('vier Texte hin und zurück mit ihren Namen', () {
      expect([for (final a in Bewilligungsart.values) (a.text, a.bezeichnung, a.kurz)], [
        ('wohngeld', 'Wohngeld / Lastenzuschuss', 'Wohngeld'),
        ('kinderzuschlag', 'Kinderzuschlag', 'Kinderzuschlag'),
        (
          'grundsicherungsgeld',
          'Grundsicherungsgeld (früher Bürgergeld)',
          'Grundsicherungsgeld',
        ),
        (
          'grundsicherung_alter',
          'Grundsicherung im Alter oder bei Erwerbsminderung',
          'Grundsicherung',
        ),
      ]);
      for (final a in Bewilligungsart.values) {
        expect(Bewilligungsart.aus(a.text), a);
        expect(b(1, art: a.text).art, a);
      }
    });

    test('jede andere Schreibweise ist unbekannt', () {
      for (final text in ['Wohngeld', 'wohngeld ', '', 'bafoeg', 'grundsicherungAlter']) {
        expect(Bewilligungsart.aus(text), isNull, reason: '„$text“');
      }
    });
  });

  group('Lage', () {
    final jahr2027 = b(1, von: tag(2027, 1, 1), bis: tag(2027, 12, 31));

    test('beide Grenztage gehören zum Zeitraum', () {
      expect(jahr2027.lageAm(tag(2026, 12, 31)), Bewilligungslage.kuenftig);
      expect(jahr2027.lageAm(tag(2027, 1, 1)), Bewilligungslage.laeuft);
      expect(jahr2027.lageAm(tag(2027, 12, 31)), Bewilligungslage.laeuft);
      expect(jahr2027.lageAm(tag(2028, 1, 1)), Bewilligungslage.abgelaufen);
    });

    test('Uhrzeit und Zeitzone des Stichtags spielen keine Rolle', () {
      expect(jahr2027.lageAm(DateTime(2027, 12, 31, 23, 59)), Bewilligungslage.laeuft);
    });

    test('ein einziger Tag ist ein vollständiger Zeitraum', () {
      final eintag = b(1, von: tag(2027, 7, 1), bis: tag(2027, 7, 1));
      expect(eintag.zeitraum, (von: tag(2027, 7, 1), bis: tag(2027, 7, 1)));
      expect(eintag.unvollstaendig, isFalse);
      expect(eintag.lageAm(tag(2027, 7, 1)), Bewilligungslage.laeuft);
    });

    test('mit halbem oder verkehrtem Zeitraum unvollständig, auch mit Antrag und Bescheid', () {
      for (final halb in [
        b(1, von: tag(2027, 7, 1)),
        b(1, bis: tag(2027, 7, 1), antrag: tag(2027, 6, 1)),
        b(1, von: tag(2027, 7, 2), bis: tag(2027, 7, 1), bescheid: tag(2027, 6, 1)),
      ]) {
        expect(halb.zeitraum, isNull);
        expect(halb.unvollstaendig, isTrue);
        expect(halb.lageAm(tag(2027, 7, 1)), Bewilligungslage.ohneZeitraum);
      }
    });

    test('ohne Zeitraum entscheiden Bescheid und Antrag', () {
      Bewilligungslage lage(Bewilligung x) {
        expect(x.unvollstaendig, isFalse);
        return x.lageAm(tag(2027, 7, 1));
      }

      expect(lage(b(1, antrag: tag(2027, 6, 1))), Bewilligungslage.beantragt);
      expect(lage(b(1, bescheid: tag(2027, 6, 1))), Bewilligungslage.ohneZeitraum);
      expect(
        lage(b(1, antrag: tag(2027, 5, 1), bescheid: tag(2027, 6, 1))),
        Bewilligungslage.ohneZeitraum,
      );
      expect(lage(b(1)), Bewilligungslage.ohneZeitraum);
    });

    test('Antrag und Bescheid ändern an einem vollständigen Zeitraum nichts', () {
      final x = b(1,
          von: tag(2027, 1, 1),
          bis: tag(2027, 12, 31),
          antrag: tag(2026, 11, 5),
          bescheid: tag(2026, 12, 1));
      expect(x.lageAm(tag(2027, 6, 1)), Bewilligungslage.laeuft);
    });
  });

  test('gültig ist nur ein endlicher Betrag ab 0', () {
    double? gueltig(double? betrag) => b(1, betrag: betrag).gueltigerBetrag;
    expect(gueltig(null), isNull);
    expect(gueltig(0), 0);
    expect(gueltig(180.5), 180.5);
    expect(gueltig(-0.01), isNull);
    expect(gueltig(double.infinity), isNull);
    expect(gueltig(double.maxFinite), isNull);
    expect(gueltig(double.nan), isNull);
  });

  group('Erledigte Anträge', () {
    Set<int> erledigt(List<Bewilligung> alle, {DateTime? stichtag}) =>
        erledigteAntraege(alle, stichtag: stichtag ?? tag(2027, 6, 20));
    Bewilligung bescheid(int id, DateTime von, {DateTime? antrag, int? einnahme, String? art}) =>
        b(id,
            art: art ?? 'wohngeld',
            von: von,
            bis: tag(2028, 12, 31),
            antrag: antrag,
            einnahme: einnahme);

    test('der Bescheid beginnt im Monat des Antrags oder später', () {
      expect(erledigt([b(1, antrag: tag(2027, 6, 10)), bescheid(2, tag(2027, 7, 1))]), {1});
      expect(erledigt([b(1, antrag: tag(2027, 1, 10)), bescheid(2, tag(2027, 1, 1))]), {1});
      expect(erledigt([b(1, antrag: tag(2027, 6, 10)), bescheid(2, tag(2027, 5, 31))]), isEmpty);
      expect(erledigt([b(1, antrag: tag(2027, 6, 10)), bescheid(2, tag(2026, 7, 1))]), isEmpty);
    });

    test('ein Bescheid mit anderem Antragsdatum gehört zu einem anderen Antrag', () {
      final antrag = b(1, antrag: tag(2027, 6, 10));
      expect(erledigt([antrag, bescheid(2, tag(2027, 7, 1), antrag: tag(2027, 6, 2))]), isEmpty);
      expect(erledigt([antrag, bescheid(2, tag(2027, 7, 1), antrag: tag(2027, 6, 10))]), {1});
    });

    test('andere und unbekannte Leistungen und halbe Zeiträume erledigen nichts', () {
      final antrag = b(1, antrag: tag(2027, 6, 10));
      expect(erledigt([antrag, bescheid(2, tag(2027, 7, 1), art: 'kinderzuschlag')]), isEmpty);
      expect(erledigt([antrag, b(2, von: tag(2027, 7, 1))]), isEmpty);
      expect(
        erledigt([
          b(1, art: 'bafoeg', antrag: tag(2027, 6, 10)),
          bescheid(2, tag(2027, 7, 1), art: 'bafoeg'),
        ]),
        isEmpty,
      );
    });

    test('ein Bescheid erledigt nur einen Antrag, den frühesten', () {
      final alle = [
        b(1, antrag: tag(2027, 6, 10)),
        b(2, antrag: tag(2027, 6, 5)),
        bescheid(3, tag(2027, 7, 1)),
      ];
      expect(erledigt(alle), {2});
      expect(erledigt([...alle, bescheid(4, tag(2027, 8, 1))]), {1, 2});
      // Am selben Tag die kleinere Nummer.
      expect(
        erledigt([
          b(6, antrag: tag(2027, 6, 5)),
          b(5, antrag: tag(2027, 6, 5)),
          bescheid(7, tag(2027, 7, 1)),
        ]),
        {5},
      );
    });

    test('zuerst der Bescheid mit demselben Antragstag, dann derselben Einnahme', () {
      // Nähme der frühere Antrag den Bescheid mit dem frühesten Beginn, bliebe
      // für den späteren keiner übrig.
      expect(
        erledigt([
          b(1, antrag: tag(2027, 6, 5)),
          b(2, antrag: tag(2027, 6, 10)),
          bescheid(3, tag(2027, 7, 1)),
          bescheid(4, tag(2027, 8, 1), antrag: tag(2027, 6, 5)),
        ]),
        {1, 2},
      );
      expect(
        erledigt([
          b(1, antrag: tag(2027, 6, 5), einnahme: 11),
          b(2, antrag: tag(2027, 7, 10)),
          bescheid(3, tag(2027, 6, 1)),
          bescheid(4, tag(2027, 8, 1), einnahme: 11),
        ]),
        // Bescheid 3 beginnt vor dem zweiten Antrag und passt nicht zu ihm.
        {1},
      );
      // Ohne Einnahme zählt der früheste Beginn, nicht „beide ohne“.
      expect(
        erledigt([
          b(1, antrag: tag(2027, 6, 5)),
          b(2, antrag: tag(2027, 7, 10)),
          bescheid(3, tag(2027, 7, 1)),
          bescheid(4, tag(2027, 6, 1), einnahme: 11),
        ]),
        {1, 2},
      );
    });

    test('nach zwölf Monaten gilt ein Antrag als erledigt und nimmt keinen Bescheid', () {
      final stichtag = tag(2027, 3, 15);
      expect(erledigt([b(1, antrag: tag(2026, 3, 14))], stichtag: stichtag), {1});
      expect(erledigt([b(1, antrag: tag(2026, 3, 15))], stichtag: stichtag), isEmpty);
      expect(
        erledigt([
          b(1, antrag: tag(2026, 3, 14)),
          b(2, antrag: tag(2026, 12, 1)),
          bescheid(3, tag(2027, 1, 1)),
        ], stichtag: stichtag),
        {1, 2},
      );
    });
  });

  group('Lage je Leistung', () {
    final stichtag = tag(2027, 6, 15);
    final laeuft = b(1, von: tag(2027, 1, 1), bis: tag(2027, 12, 31), betrag: 180);
    final kuenftig = b(2, von: tag(2028, 1, 1), bis: tag(2028, 12, 31), betrag: 210);
    // Älter als der laufende Bescheid wäre er erledigt.
    final beantragt = b(3, antrag: tag(2027, 6, 10));
    final abgelaufen = b(4, von: tag(2026, 1, 1), bis: tag(2026, 12, 31), betrag: 150);
    final ohne = b(5, bescheid: tag(2027, 6, 1), betrag: 50);

    Leistungslage? lage(List<Bewilligung> alle, {DateTime? am, Set<int> ohne = const {}}) =>
        leistungslage(alle, wohngeld, stichtag: am ?? stichtag, ohne: ohne);
    List<int> nummern(Leistungslage? l) => [for (final x in l!.bescheide) x.id];

    test('ohne Bewilligung dieser Art keine Lage', () {
      expect(lage([]), isNull);
      expect(lage([b(1, art: 'kinderzuschlag', antrag: tag(2027, 6, 1))]), isNull);
      expect(lage([b(1, art: 'bafoeg', antrag: tag(2027, 6, 1))]), isNull);
    });

    test('jede Lage geht der nächsten vor', () {
      expect(lage([ohne, abgelaufen, beantragt, kuenftig, laeuft])!.lage, Bewilligungslage.laeuft);
      // Der künftige Bescheid nennt einen eigenen Antrag und erledigt diesen nicht.
      final eigener = b(2,
          von: tag(2028, 1, 1), bis: tag(2028, 12, 31), betrag: 210, antrag: tag(2027, 6, 1));
      expect(lage([ohne, abgelaufen, beantragt, eigener])!.lage, Bewilligungslage.kuenftig);
      expect(lage([ohne, abgelaufen, beantragt])!.lage, Bewilligungslage.beantragt);
      expect(lage([ohne, abgelaufen])!.lage, Bewilligungslage.abgelaufen);
      expect(lage([ohne])!.lage, Bewilligungslage.ohneZeitraum);
    });

    test('der laufende Bescheid gilt bis zu seinem letzten Tag', () {
      final l = lage([laeuft, kuenftig], am: tag(2027, 12, 15))!;
      expect((l.lage, l.tag, l.betrag), (Bewilligungslage.laeuft, tag(2027, 12, 31), 180));
    });

    test('zwei laufende: Summe und frühestes Ende', () {
      final zweiter = b(6, von: tag(2027, 1, 1), bis: tag(2027, 6, 30), betrag: 90);
      final l = lage([zweiter, laeuft])!;
      expect((l.betrag, l.tag, l.anzahl), (270, tag(2027, 6, 30), 2));
      expect(nummern(l), [1, 6]);

      final ohneBetrag = lage([laeuft, b(6, von: tag(2027, 1, 1), bis: tag(2027, 6, 30))])!;
      expect((ohneBetrag.betrag, ohneBetrag.tag), (null, tag(2027, 6, 30)));
    });

    test('künftig zählt nur der früheste Beginn', () {
      final spaeter = b(6, von: tag(2028, 7, 1), bis: tag(2028, 12, 31), betrag: 200);
      final l = lage([spaeter, kuenftig])!;
      expect((l.betrag, l.tag, l.anzahl), (210, tag(2028, 1, 1), 1));
      expect(nummern(l), [2]);

      final gleich = b(7, von: tag(2028, 1, 1), bis: tag(2028, 3, 31), betrag: 40);
      final zwei = lage([spaeter, kuenftig, gleich])!;
      expect((zwei.betrag, zwei.anzahl), (250, 2));
      final leer = b(7, von: tag(2028, 1, 1), bis: tag(2028, 3, 31));
      expect(lage([kuenftig, leer])!.betrag, isNull);
    });

    test('übrige Lagen: ihr Tag, kein Betrag', () {
      final antraege = lage([beantragt, b(6, antrag: tag(2027, 6, 12), betrag: 5)])!;
      expect((antraege.tag, antraege.betrag, antraege.anzahl), (tag(2027, 6, 12), null, 2));
      final alte = lage([abgelaufen, b(6, von: tag(2025, 1, 1), bis: tag(2025, 12, 31))])!;
      expect((alte.tag, alte.betrag), (tag(2026, 12, 31), null));
      final abgelehnt = lage([ohne, b(6, bescheid: tag(2027, 5, 1)), b(7, von: tag(2027, 1, 1))])!;
      expect((abgelehnt.tag, abgelehnt.betrag), (tag(2027, 6, 1), null));
      expect(lage([b(7, von: tag(2027, 1, 1))])!.tag, isNull);
    });

    test('ein erledigter Antrag überstimmt „abgelaufen“ nicht', () {
      final l = lage([
        b(1, antrag: tag(2026, 11, 10)),
        b(2, von: tag(2027, 1, 1), bis: tag(2027, 12, 31)),
      ], am: tag(2029, 3, 15))!;
      expect((l.lage, l.tag), (Bewilligungslage.abgelaufen, tag(2027, 12, 31)));
      expect(lage([b(1, antrag: tag(2026, 6, 14))]), isNull);
    });

    test('Bescheid herausgefiltert, Antrag bleibt erledigt', () {
      final alle = [
        b(1, antrag: tag(2025, 12, 5)),
        b(2, von: tag(2026, 1, 1), bis: tag(2026, 12, 31), betrag: 180),
      ];
      final am = tag(2026, 11, 20);
      expect(lage(alle, am: am)!.lage, Bewilligungslage.laeuft);
      expect(lage(alle, am: am, ohne: {2}), isNull);
      // Ohne den Bescheid im Bestand wäre der Antrag offen.
      expect(lage([alle.first], am: am)!.lage, Bewilligungslage.beantragt);
    });

    test('beiseitegelegt zählen weder Betrag noch Tag', () {
      final zweiter = b(6, von: tag(2027, 1, 1), bis: tag(2027, 6, 30), betrag: 90);
      final l = lage([laeuft, zweiter, kuenftig], ohne: {6})!;
      expect((l.betrag, l.tag, l.anzahl), (180, tag(2027, 12, 31), 1));
      expect(lage([laeuft, zweiter, kuenftig], ohne: {1, 6})!.lage, Bewilligungslage.kuenftig);
    });

    test('Änderungsbescheid: gekürzt nie doppelt, ungekürzt die Summe', () {
      final neu = b(2, von: tag(2027, 7, 1), bis: tag(2027, 12, 31), betrag: 210);
      final gekuerzt = b(1, von: tag(2027, 1, 1), bis: tag(2027, 6, 30), betrag: 180);
      expect(lage([gekuerzt, neu], am: tag(2027, 6, 30))!.betrag, 180);
      expect(lage([gekuerzt, neu], am: tag(2027, 7, 1))!.betrag, 210);
      expect(lage([laeuft, neu], am: tag(2027, 7, 1))!.betrag, 390);
    });
  });

  test('ohne Bewilligung gibt es keine Summe', () {
    expect(bewilligteSumme(const []), isNull);
    expect(bewilligteSumme([b(1, betrag: 0)]), 0);
  });
}
