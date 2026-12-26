// Bewilligte Leistungen: Fristen, der wandernde Termin mit seinen Texten,
// Folgebescheide und neue Anträge.
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

const wohngeld = Bewilligungsart.wohngeld;
const kinderzuschlag = Bewilligungsart.kinderzuschlag;
const grundsicherungsgeld = Bewilligungsart.grundsicherungsgeld;
const alter = Bewilligungsart.grundsicherungAlter;

void main() {
  test('Fristen je Leistung', () {
    final faelle = <(Bewilligungsart, DateTime), Antragsfristen>{
      (wohngeld, tag(2027, 6, 30)): (
        erinnerung: tag(2027, 5, 1),
        ende: tag(2027, 6, 30),
        spaetestens: tag(2027, 7, 31),
      ),
      (wohngeld, tag(2027, 1, 31)): (
        erinnerung: tag(2026, 12, 1),
        ende: tag(2027, 1, 31),
        spaetestens: tag(2027, 2, 28),
      ),
      (wohngeld, tag(2028, 1, 31)): (
        erinnerung: tag(2027, 12, 1),
        ende: tag(2028, 1, 31),
        spaetestens: tag(2028, 2, 29),
      ),
      (wohngeld, tag(2027, 6, 15)): (
        erinnerung: tag(2027, 5, 1),
        ende: tag(2027, 6, 15),
        spaetestens: tag(2027, 7, 31),
      ),
      (kinderzuschlag, tag(2027, 8, 31)): (
        erinnerung: tag(2027, 8, 1),
        ende: tag(2027, 8, 31),
        spaetestens: tag(2027, 9, 30),
      ),
      (kinderzuschlag, tag(2027, 8, 1)): (
        erinnerung: tag(2027, 8, 1),
        ende: tag(2027, 8, 1),
        spaetestens: tag(2027, 9, 30),
      ),
      (grundsicherungsgeld, tag(2027, 3, 31)): (
        erinnerung: tag(2027, 2, 1),
        ende: tag(2027, 3, 31),
        spaetestens: tag(2027, 4, 30),
      ),
      (alter, tag(2027, 12, 31)): (
        erinnerung: tag(2027, 11, 1),
        ende: tag(2027, 12, 31),
        spaetestens: null,
      ),
    };
    faelle.forEach((fall, erwartet) {
      expect(antragsfristen(fall.$1, fall.$2), erwartet, reason: '$fall');
    });
  });

  test('ein Samstag bleibt der späteste Tag', () {
    final spaetestens = antragsfristen(wohngeld, tag(2027, 6, 30)).spaetestens!;
    expect(spaetestens.weekday, DateTime.saturday);
    expect(spaetestens, tag(2027, 7, 31));
  });

  test('am Tag einer Stufe gilt sie noch, am Folgetag die nächste', () {
    const e = Antragsstufe.erinnerung;
    const n = Antragsstufe.ende;
    const s = Antragsstufe.spaetestens;
    final faelle = <(Bewilligungsart, DateTime), List<(DateTime, DateTime, Antragsstufe)>>{
      (wohngeld, tag(2027, 6, 30)): [
        (tag(2026, 12, 3), tag(2027, 5, 1), e),
        (tag(2027, 5, 1), tag(2027, 5, 1), e),
        (tag(2027, 5, 2), tag(2027, 6, 30), n),
        (tag(2027, 6, 30), tag(2027, 6, 30), n),
        (tag(2027, 7, 1), tag(2027, 7, 31), s),
        (tag(2027, 7, 31), tag(2027, 7, 31), s),
        (tag(2027, 8, 1), tag(2027, 7, 31), s),
      ],
      (kinderzuschlag, tag(2027, 8, 31)): [
        (tag(2027, 8, 1), tag(2027, 8, 1), e),
        (tag(2027, 8, 2), tag(2027, 8, 31), n),
        (tag(2027, 9, 1), tag(2027, 9, 30), s),
      ],
      (kinderzuschlag, tag(2027, 8, 1)): [
        (tag(2027, 8, 1), tag(2027, 8, 1), e),
        (tag(2027, 8, 2), tag(2027, 9, 30), s),
      ],
      (grundsicherungsgeld, tag(2027, 3, 31)): [
        (tag(2027, 2, 1), tag(2027, 2, 1), e),
        (tag(2027, 2, 2), tag(2027, 3, 31), n),
        (tag(2027, 4, 1), tag(2027, 4, 30), s),
      ],
      (alter, tag(2027, 12, 31)): [
        (tag(2027, 11, 1), tag(2027, 11, 1), e),
        (tag(2027, 11, 2), tag(2027, 12, 31), n),
        (tag(2028, 1, 1), tag(2027, 12, 31), n),
      ],
    };
    faelle.forEach((fall, stufen) {
      for (final (stichtag, erwartet, stufe) in stufen) {
        expect(
          antragsstufeAm(antragsfristen(fall.$1, fall.$2), stichtag),
          (tag: erwartet, stufe: stufe),
          reason: '$fall am $stichtag',
        );
      }
    });
  });

  group('Texte des Termins', () {
    Weiterantrag termin(Bewilligungsart art, DateTime bis, Antragsstufe stufe) =>
        Weiterantrag(bewilligungId: 1, art: art, bis: bis, tag: bis, stufe: stufe);

    test('Titel je Leistung und Stufe', () {
      for (final stufe in [Antragsstufe.erinnerung, Antragsstufe.ende]) {
        expect(termin(wohngeld, tag(2027, 6, 30), stufe).titel,
            'Weiterantrag Wohngeld – bewilligt bis 30.06.2027');
        expect(termin(kinderzuschlag, tag(2027, 8, 31), stufe).titel,
            'Weiterantrag Kinderzuschlag – bewilligt bis 31.08.2027');
        expect(termin(grundsicherungsgeld, tag(2027, 3, 31), stufe).titel,
            'Weiterantrag Grundsicherungsgeld – bewilligt bis 31.03.2027');
        expect(termin(alter, tag(2027, 12, 31), stufe).titel,
            'Grundsicherung beim Sozialamt klären – bewilligt bis 31.12.2027');
      }
      const s = Antragsstufe.spaetestens;
      expect(termin(wohngeld, tag(2027, 6, 30), s).titel,
          'Weiterantrag Wohngeld – spätester Tag, bewilligt bis 30.06.2027');
      expect(termin(kinderzuschlag, tag(2027, 8, 31), s).titel,
          'Weiterantrag Kinderzuschlag – spätester Tag, bewilligt bis 31.08.2027');
      expect(termin(grundsicherungsgeld, tag(2027, 3, 31), s).titel,
          'Weiterantrag Grundsicherungsgeld – spätester Tag, bewilligt bis 31.03.2027');
    });

    test('Hinweis je Leistung', () {
      String hinweis(Bewilligungsart art, DateTime bis) {
        final texte = {for (final s in Antragsstufe.values) termin(art, bis, s).hinweis};
        expect(texte, hasLength(1), reason: 'in jeder Stufe derselbe');
        return texte.single;
      }

      expect(
        hinweis(wohngeld, tag(2027, 6, 30)),
        'Das Bundesbauministerium empfiehlt den neuen Antrag etwa zwei Monate vor Ablauf. Damit '
        'keine Lücke entsteht, muss er spätestens am 31.07.2027 gestellt sein; danach fehlt '
        'grundsätzlich für jeden Monat Verspätung ein Monat Wohngeld. Maßgeblich sind dein '
        'Bescheid und die Wohngeldstelle. '
        'Kommt der neue Bescheid, trag ihn in „Zuschüsse“ ein.',
      );
      expect(
        hinweis(kinderzuschlag, tag(2027, 8, 31)),
        'Für jeden Zeitraum ist ein neuer Antrag nötig, für einen Anschluss ohne Lücke spätestens '
        'am 30.09.2027. Rückwirkend wird nur in Ausnahmefällen gezahlt. Maßgeblich sind dein '
        'Bescheid und die Familienkasse. '
        'Kommt der neue Bescheid, trag ihn in „Zuschüsse“ ein.',
      );
      expect(
        hinweis(grundsicherungsgeld, tag(2027, 3, 31)),
        'Stelle den neuen Antrag vor Ablauf, damit die Zahlung nicht unterbrochen wird. Für einen '
        'Anschluss ohne Lücke muss er spätestens am 30.04.2027 gestellt sein. Maßgeblich sind '
        'dein Bescheid und das Jobcenter. '
        'Kommt der neue Bescheid, trag ihn in „Zuschüsse“ ein.',
      );
      expect(
        hinweis(alter, tag(2027, 12, 31)),
        'Kläre vor Ablauf mit dem Sozialamt, ob du einen neuen Antrag stellen musst. Maßgeblich '
        'sind dein Bescheid und das Sozialamt. '
        'Kommt der neue Bescheid, trag ihn in „Zuschüsse“ ein.',
      );
    });
  });

  // Ein Bescheid; ohne [von] beginnt er am Ersten des Jahres, in dem er endet.
  Bewilligung bescheid(int id, {DateTime? von, DateTime? bis, int? einnahme, String? art}) =>
      Bewilligung(
        id: id,
        artText: art ?? 'wohngeld',
        von: von ?? tag((bis ?? tag(2027, 12, 31)).year, 1, 1),
        bis: bis ?? tag(2027, 12, 31),
        einnahmeId: einnahme,
      );
  Bewilligung folge(int id, {DateTime? von, int? einnahme, String? art}) => bescheid(id,
      von: von ?? tag(2028, 1, 1), bis: tag(2028, 12, 31), einnahme: einnahme, art: art);
  Bewilligung antrag(int id, DateTime am, {int? einnahme, String? art}) =>
      Bewilligung(id: id, artText: art ?? 'wohngeld', beantragtAm: am, einnahmeId: einnahme);

  group('Folgebescheid', () {
    test('nur genau ab dem Folgetag und nur dieselbe bekannte Leistung', () {
      Set<int> gedeckt(List<Bewilligung> alle) => folgebescheide(alle).gedeckt;
      expect(gedeckt([bescheid(3), folge(8)]), {3});
      expect(gedeckt([bescheid(3), folge(8, von: tag(2027, 12, 31))]), isEmpty);
      expect(gedeckt([bescheid(3), folge(8, von: tag(2028, 1, 2))]), isEmpty);
      expect(gedeckt([bescheid(3), folge(8, art: 'kinderzuschlag')]), isEmpty);
      expect(gedeckt([bescheid(3, art: 'bafoeg'), folge(8, art: 'bafoeg')]), isEmpty);
      expect(
        gedeckt([bescheid(3), Bewilligung(id: 8, artText: 'wohngeld', von: tag(2028, 1, 1))]),
        isEmpty,
      );
    });

    void pruefe(
      List<Bewilligung> alle, {
      Set<int> abgehakt = const {},
      required Set<int> gedeckt,
      required Set<int> unklar,
    }) {
      // Die Reihenfolge der Zeilen darf nichts ausmachen.
      for (final reihenfolge in [alle, alle.reversed.toList()]) {
        final f = folgebescheide(reihenfolge, abgehakt: abgehakt);
        expect(f.gedeckt, gedeckt);
        expect(f.unklar, unklar);
      }
    }

    test('zwei enden am selben Tag: zuerst dieselbe Einnahme', () {
      pruefe(
        [bescheid(3, einnahme: 11), bescheid(5, einnahme: 12), folge(8, einnahme: 12)],
        gedeckt: {5},
        unklar: {},
      );
      pruefe(
        [bescheid(3, einnahme: 11), bescheid(5), folge(8)],
        gedeckt: {5},
        unklar: {},
      );
    });

    test('ohne Einnahme die kleinere Nummer, und es bleibt unklar', () {
      final zwei = [bescheid(3), bescheid(5), folge(8)];
      pruefe(zwei, gedeckt: {3}, unklar: {3, 5});
      pruefe(zwei, abgehakt: {5}, gedeckt: {5}, unklar: {3, 5});
      pruefe(zwei, abgehakt: {3, 5}, gedeckt: {3}, unklar: {3, 5});
      pruefe([...zwei, folge(9)], gedeckt: {3, 5}, unklar: {});
    });

    test('was übrig bleibt, findet sich zuletzt', () {
      // Die Einnahme passt zu keiner von beiden.
      pruefe(
        [bescheid(3, einnahme: 11), bescheid(5), folge(8, einnahme: 13)],
        gedeckt: {3},
        unklar: {3, 5},
      );
      // Um 8 konkurrieren zwei, am Ende bekommt aber jede einen.
      pruefe(
        [bescheid(3), bescheid(5), folge(8), folge(9, einnahme: 13)],
        gedeckt: {3, 5},
        unklar: {},
      );
      // Gleiche Einnahme bei beiden: auch das ist nicht zu unterscheiden.
      pruefe(
        [bescheid(3, einnahme: 11), bescheid(5, einnahme: 11), folge(8, einnahme: 11)],
        gedeckt: {3},
        unklar: {3, 5},
      );
    });

    test('verschiedene Enden stören einander nicht', () {
      pruefe(
        [
          bescheid(3, bis: tag(2027, 6, 30)),
          bescheid(5),
          folge(8),
          bescheid(9, von: tag(2027, 7, 1), bis: tag(2027, 9, 30)),
        ],
        gedeckt: {3, 5},
        unklar: {},
      );
    });
  });

  group('Termine', () {
    List<(int, DateTime, Antragsstufe)> termine(
      List<Bewilligung> alle,
      DateTime stichtag, {
      Set<int> abgehakt = const {},
    }) =>
        [
          for (final w in weiterantraege(alle, stichtag: stichtag, abgehakt: abgehakt))
            (w.bewilligungId, w.tag, w.stufe),
        ];

    test('je vollständigem Zeitraum einer, nach Nummer, auch längst abgelaufen', () {
      final alle = [
        bescheid(7, bis: tag(2027, 6, 30), einnahme: 11),
        bescheid(4, art: 'grundsicherung_alter'),
        bescheid(5, art: 'bafoeg'),
        Bewilligung(id: 6, artText: 'wohngeld', von: tag(2027, 1, 1)),
        antrag(8, tag(2027, 4, 1), art: 'kinderzuschlag'),
        bescheid(2, bis: tag(2020, 12, 31)),
      ];
      expect(termine(alle, tag(2027, 5, 1)), [
        (2, tag(2021, 1, 31), Antragsstufe.spaetestens),
        (4, tag(2027, 11, 1), Antragsstufe.erinnerung),
        (7, tag(2027, 5, 1), Antragsstufe.erinnerung),
      ]);
      final w = weiterantraege(alle, stichtag: tag(2027, 5, 1)).last;
      expect((w.art, w.bis, w.einnahmeId), (wohngeld, tag(2027, 6, 30), 11));
      expect(w.titel, 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027');
    });

    test('der gekürzte alte Eintrag hat keinen, der neue schon', () {
      expect(
        termine([
          bescheid(3, bis: tag(2027, 6, 30)),
          bescheid(5, von: tag(2027, 7, 1)),
        ], tag(2027, 5, 1)),
        [(5, tag(2027, 11, 1), Antragsstufe.erinnerung)],
      );
    });

    test('ein neuer Antrag allein beendet den Termin nicht, auch der Haken nimmt ihn hier nicht',
        () {
      final alle = [bescheid(3), antrag(8, tag(2027, 11, 10))];
      expect(termine(alle, tag(2027, 11, 20)), hasLength(1));
      expect(termine(alle, tag(2027, 11, 20), abgehakt: {3}), hasLength(1));
    });
  });

  group('Haken und Folgebescheid in beiden Reihenfolgen', () {
    final stichtag = tag(2027, 11, 15);
    final enden = {(einnahmeId: 11, ende: tag(2027, 12, 31))};

    /// Die Nummern, deren Termin offen in der Liste stünde.
    List<int> offen(List<Bewilligung> alle, Set<int> abgehakt) => [
          for (final w in weiterantraege(alle, stichtag: stichtag, abgehakt: abgehakt))
            if (!abgehakt.contains(w.bewilligungId)) w.bewilligungId,
        ];

    test('ein Bescheid mit Einnahme: erst abhaken, dann Folgebescheid', () {
      final alt = bescheid(3, einnahme: 11);
      expect(offen([alt], {}), [3]);
      expect(verdeckteEinnahmeEnden([alt]), enden);
      // Abgehakt bleibt das Ende der Einnahme verdeckt.
      expect(offen([alt], {3}), isEmpty);
      expect(verdeckteEinnahmeEnden([alt], abgehakt: {3}), enden);
      // Mit dem Folgebescheid ist es wieder zu sehen; offen ist jetzt der neue.
      final beide = [alt, folge(8, einnahme: 11)];
      expect(offen(beide, {3}), [8]);
      expect(verdeckteEinnahmeEnden(beide, abgehakt: {3}),
          {(einnahmeId: 11, ende: tag(2028, 12, 31))});
    });

    test('ein Bescheid mit Einnahme: erst Folgebescheid, dann abhaken', () {
      final beide = [bescheid(3, einnahme: 11), folge(8, einnahme: 11)];
      for (final abgehakt in [<int>{}, {3}]) {
        expect(offen(beide, abgehakt), [8]);
        expect(verdeckteEinnahmeEnden(beide, abgehakt: abgehakt),
            {(einnahmeId: 11, ende: tag(2028, 12, 31))});
      }
      // Ohne den Folgebescheid kehren Termin und verdecktes Ende zurück.
      expect(offen([beide.first], {}), [3]);
      expect(verdeckteEinnahmeEnden([beide.first]), enden);
    });

    test('zwei gleich endende ohne Einnahme: erst abhaken, dann Folgebescheid', () {
      final alte = [bescheid(3), bescheid(5)];
      expect(offen(alte, {}), [3, 5]);
      expect(offen(alte, {5}), [3]);
      // Der Folgebescheid gehört zum abgehakten, der andere bleibt stehen.
      expect(offen([...alte, folge(8)], {5}), [3, 8]);
      expect(offen([...alte, folge(8)], {3}), [5, 8]);
      expect(verdeckteEinnahmeEnden([...alte, folge(8)], abgehakt: {5}), isEmpty);
    });

    test('zwei gleich endende ohne Einnahme: erst Folgebescheid, dann abhaken', () {
      final alle = [bescheid(3), bescheid(5), folge(8)];
      expect(offen(alle, {}), [5, 8]);
      // Der Haken zieht den Folgebescheid zu sich, der andere Termin kehrt
      // zurück; erst der zweite Haken beendet beide.
      expect(offen(alle, {5}), [3, 8]);
      expect(offen(alle, {3, 5}), [8]);
      expect(folgebescheide(alle, abgehakt: {5}).unklar, {3, 5});
    });

    test('zwei gleich endende mit eigener Einnahme: verdeckt bleibt das Ende ohne Haken', () {
      final alle = [bescheid(3, einnahme: 11), bescheid(5, einnahme: 12), folge(8)];
      final ende = tag(2027, 12, 31);
      // Der Folgebescheid nennt keine Einnahme und gehört zur abgehakten
      // Bewilligung; deren Einnahme ist jetzt anzupassen, die andere wartet noch.
      for (final (haken, offene, einnahme) in [(5, 3, 11), (3, 5, 12)]) {
        expect(offen(alle, {haken}), [offene, 8], reason: 'Haken an $haken');
        expect(verdeckteEinnahmeEnden(alle, abgehakt: {haken}),
            {(einnahmeId: einnahme, ende: ende)}, reason: 'Haken an $haken');
      }
    });
  });

  group('Neuer Antrag eingetragen', () {
    final stichtag = tag(2027, 6, 20);
    Bewilligung bisJuni(int id, {int? einnahme}) => bescheid(id,
        von: tag(2026, 7, 1), bis: tag(2027, 6, 30), einnahme: einnahme);
    Map<int, DateTime> neu(List<Bewilligung> alle, {DateTime? am}) =>
        neueAntraege(alle, stichtag: am ?? stichtag);

    test('erst ab dem Tag der Erinnerung', () {
      expect(neu([bisJuni(3), antrag(8, tag(2027, 4, 30))]), isEmpty);
      expect(neu([bisJuni(3), antrag(8, tag(2027, 5, 1))]), {3: tag(2027, 5, 1)});
    });

    test('nur dieselbe Leistung; mehrere passende: der früheste', () {
      expect(neu([bisJuni(3), antrag(8, tag(2027, 6, 1), art: 'kinderzuschlag')]), isEmpty);
      expect(
        neu([bisJuni(3), antrag(8, tag(2027, 6, 10)), antrag(9, tag(2027, 6, 1))]),
        {3: tag(2027, 6, 1)},
      );
    });

    test('zwei Bewilligungen: ohne Einnahme keine, mit Einnahme die passende', () {
      final am = tag(2027, 6, 1);
      expect(neu([bisJuni(3), bisJuni(5), antrag(8, am)]), isEmpty);
      expect(neu([bisJuni(3, einnahme: 11), bisJuni(5, einnahme: 12), antrag(8, am, einnahme: 12)]),
          {5: am});
      expect(neu([bisJuni(5, einnahme: 11), bisJuni(3, einnahme: 11), antrag(8, am, einnahme: 11)]),
          {3: am});
      // Ist eine über die Einnahme vergeben, bleibt für den anderen Antrag eine.
      expect(
        neu([
          bisJuni(3, einnahme: 11),
          bisJuni(5),
          antrag(8, am, einnahme: 11),
          antrag(9, tag(2027, 6, 2)),
        ]),
        {3: am, 5: tag(2027, 6, 2)},
      );
    });

    test('ein Antrag mit einer anderen Einnahme zählt für die Bewilligung nicht', () {
      final am = tag(2027, 6, 1);
      expect(neu([bisJuni(3, einnahme: 11), antrag(8, am, einnahme: 12)]), isEmpty);
      // Die Bewilligung ohne Einnahme widerspricht nicht und bleibt als einzige übrig.
      expect(neu([bisJuni(3, einnahme: 11), bisJuni(5), antrag(8, am, einnahme: 12)]), {5: am});
      // Ein Antrag ohne Einnahme passt zu jeder; bei zweien bleibt es bei den Fristen.
      expect(neu([bisJuni(3, einnahme: 11), antrag(8, am)]), {3: am});
      expect(neu([bisJuni(3, einnahme: 11), bisJuni(5), antrag(8, am)]), isEmpty);
    });

    test('was sich nicht eindeutig zuordnen lässt, bleibt bei den Fristen', () {
      // Der zweite Antrag passt zu beiden Bewilligungen.
      expect(
        neu([
          bisJuni(3),
          bescheid(5, von: tag(2026, 9, 1), bis: tag(2027, 8, 31)),
          antrag(8, tag(2027, 5, 10)),
          antrag(9, tag(2027, 7, 10)),
        ], am: tag(2027, 7, 15)),
        {3: tag(2027, 5, 10)},
      );
      // Zwei Anträge zu derselben Einnahme: nur der früheste, bei der kleinsten Nummer.
      expect(
        neu([
          bisJuni(3, einnahme: 11),
          bisJuni(5, einnahme: 11),
          antrag(8, tag(2027, 6, 1), einnahme: 11),
          antrag(9, tag(2027, 6, 2), einnahme: 11),
        ]),
        {3: tag(2027, 6, 1)},
      );
    });

    test('erledigte Anträge, gedeckte und frühere Bewilligungen zählen nicht', () {
      // Der Folgebescheid erledigt den Antrag und deckt die Bewilligung.
      expect(neu([bisJuni(3), antrag(8, tag(2027, 6, 1)), bescheid(9, von: tag(2027, 7, 1))]),
          isEmpty);
      // Bis zum Ende der Rückschau, danach nicht mehr.
      final alle = [bisJuni(3), antrag(8, tag(2027, 6, 1))];
      expect(neu(alle, am: tag(2027, 8, 30)), {3: tag(2027, 6, 1)});
      expect(neu(alle, am: tag(2027, 8, 31)), isEmpty);
    });

    test('der Haken entscheidet mit, welche der beiden noch wartet', () {
      // Der Folgebescheid nennt einen anderen Antrag und erledigt diesen nicht.
      final alle = [
        bisJuni(3),
        bisJuni(5),
        Bewilligung(
          id: 8,
          artText: 'wohngeld',
          von: tag(2027, 7, 1),
          bis: tag(2028, 6, 30),
          beantragtAm: tag(2027, 5, 2),
        ),
        antrag(9, tag(2027, 6, 1)),
      ];
      expect(neueAntraege(alle, stichtag: stichtag), {5: tag(2027, 6, 1)});
      expect(neueAntraege(alle, stichtag: stichtag, abgehakt: {5}), {3: tag(2027, 6, 1)});
    });
  });

  group('Antrag, den der Folgebescheid ausfüllt', () {
    final stichtag = tag(2027, 6, 20);
    Bewilligung alt({int? einnahme}) =>
        bescheid(3, von: tag(2026, 7, 1), bis: tag(2027, 6, 30), einnahme: einnahme);
    int? nummer(Bewilligung zu, List<Bewilligung> dazu) =>
        offenerAntragZu([zu, ...dazu], zu, stichtag: stichtag)?.id;

    test('genau einer, sonst keiner', () {
      expect(nummer(alt(), []), isNull);
      expect(nummer(alt(), [antrag(8, tag(2027, 6, 10))]), 8);
      expect(nummer(alt(), [antrag(8, tag(2027, 6, 10)), antrag(9, tag(2027, 6, 11))]), isNull);
      expect(nummer(alt(), [antrag(8, tag(2027, 6, 10), art: 'kinderzuschlag')]), isNull);
    });

    test('nur aus einem späteren Monat als dem Beginn', () {
      expect(nummer(alt(), [antrag(8, tag(2026, 7, 31))]), isNull);
      expect(nummer(alt(), [antrag(8, tag(2026, 8, 1))]), 8);
      // Nennt die Bewilligung ihren eigenen Antrag, ist ein anderer aus dem
      // Monat des Beginns nicht schon dadurch erledigt.
      final mitAntrag = Bewilligung(
        id: 3,
        artText: 'wohngeld',
        von: tag(2026, 7, 1),
        bis: tag(2027, 6, 30),
        beantragtAm: tag(2026, 6, 5),
      );
      final imBeginnmonat = antrag(8, tag(2026, 7, 31));
      expect(erledigteAntraege([mitAntrag, imBeginnmonat], stichtag: stichtag), isEmpty);
      expect(nummer(mitAntrag, [imBeginnmonat]), isNull);
      expect(nummer(mitAntrag, [antrag(8, tag(2026, 8, 1))]), 8);
    });

    test('eine andere Einnahme widerspricht, eine fehlende nicht', () {
      expect(nummer(alt(einnahme: 11), [antrag(8, tag(2027, 6, 10), einnahme: 12)]), isNull);
      expect(nummer(alt(einnahme: 11), [antrag(8, tag(2027, 6, 10), einnahme: 11)]), 8);
      expect(nummer(alt(einnahme: 11), [antrag(8, tag(2027, 6, 10))]), 8);
      expect(nummer(alt(), [antrag(8, tag(2027, 6, 10), einnahme: 12)]), 8);
    });

    test('kein erledigter Antrag', () {
      expect(nummer(alt(), [antrag(8, tag(2027, 6, 10)), bescheid(9, von: tag(2027, 8, 1))]),
          isNull);
    });

    test('ohne Zeitraum oder bekannte Leistung keiner', () {
      expect(nummer(antrag(3, tag(2027, 1, 1)), [antrag(8, tag(2027, 6, 10))]), isNull);
      expect(
        nummer(bescheid(3, art: 'bafoeg'), [antrag(8, tag(2027, 6, 10), art: 'bafoeg')]),
        isNull,
      );
    });
  });
}
