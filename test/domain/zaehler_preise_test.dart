// Preisverlauf, Preiswechsel, Zählerwechsel, Vorräte und Jahresabrechnungen –
// alles, was über den einen Tarif der Finanzmappe hinausgeht.
import 'package:finanzplanung/domain/zaehler/medien.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

Preisstand stand(
  DateTime ab,
  double arbeitspreis, {
  double grundpreisMonat = 0,
  double abschlag = 0,
  String anbieter = 'Stadtwerke',
  DateTime? garantie,
}) =>
    Preisstand(
      gueltigAb: ab,
      abschlagMonat: abschlag,
      anbieter: anbieter,
      preisgarantieBis: garantie,
      bestandteile: [
        Preisbestandteil(
          bezeichnung: 'Arbeitspreis',
          art: Preisart.jeEinheit,
          betrag: arbeitspreis,
        ),
        Preisbestandteil(
          bezeichnung: 'Grundpreis',
          art: Preisart.jeMonat,
          betrag: grundpreisMonat,
        ),
      ],
    );

void main() {
  group('Preisverlauf', () {
    final alt = stand(tag(2026, 1, 1), 0.30, grundpreisMonat: 10, abschlag: 50);
    final neu = stand(tag(2026, 7, 1), 0.40, grundpreisMonat: 12, abschlag: 60);
    // Die Reihenfolge der Eingabe spielt keine Rolle.
    final preise = Preisverlauf([neu, alt]);

    test('jeder Tag hat seinen Preisstand; vor dem ersten gilt der erste', () {
      expect(preise.staende, [alt, neu]);
      expect(preise.am(tag(2025, 3, 1)), alt);
      expect(preise.am(tag(2026, 6, 30)), alt);
      expect(preise.am(tag(2026, 7, 1)), neu);
      expect(preise.am(tag(2030, 1, 1)), neu);
      expect(Preisverlauf(const []).am(tag(2026, 1, 1)), isNull);
      expect((preise.vorgaenger(alt), preise.vorgaenger(neu)), (null, alt));
      expect((preise.abgeloestAm(alt), preise.abgeloestAm(neu)), (tag(2026, 7, 1), null));
    });

    test('ein Preiswechsel zwischen zwei Ablesungen wird nach Tagen aufgeteilt', () {
      // 01.06. bis 01.08.: 30 Tage zum alten, 31 zum neuen Preis.
      final kosten = preise.verbrauchskosten(tag(2026, 6, 1), tag(2026, 8, 1), 610);
      expect(kosten, closeTo(300 * 0.30 + 310 * 0.40, 1e-9));
      // Ganz vor oder nach dem Wechsel gilt ein Preis.
      expect(preise.verbrauchskosten(tag(2026, 5, 1), tag(2026, 6, 1), 100), closeTo(30, 1e-9));
      expect(preise.verbrauchskosten(tag(2026, 7, 1), tag(2026, 8, 1), 100), closeTo(40, 1e-9));
      // Zwei Ablesungen am selben Tag: der Preis dieses Tages.
      expect(preise.verbrauchskosten(tag(2026, 7, 1), tag(2026, 7, 1), 10), closeTo(4, 1e-9));
    });

    test('mit einer Ablesung am Wechseltag wird es genau', () {
      // 200 im Juni, 410 im Juli statt gleichmäßig verteilt.
      final genau = preise.verbrauchskosten(tag(2026, 6, 1), tag(2026, 7, 1), 200) +
          preise.verbrauchskosten(tag(2026, 7, 1), tag(2026, 8, 1), 410);
      expect(genau, closeTo(200 * 0.30 + 410 * 0.40, 1e-9));
    });

    test('feste Kosten taggenau, pro Monat oder pro Jahr eingegeben', () {
      // Ein ganzes Jahr zum alten Preis kostet genau zwölf Monatsbeträge.
      final nurAlt = Preisverlauf([alt]);
      expect(nurAlt.grundkosten(tag(2026, 1, 1), tag(2027, 1, 1)), closeTo(120, 1e-9));
      // Auch im Schaltjahr und über den Jahreswechsel.
      expect(nurAlt.grundkosten(tag(2028, 1, 1), tag(2029, 1, 1)), closeTo(120, 1e-9));
      expect(nurAlt.grundkosten(tag(2026, 6, 1), tag(2027, 6, 1)), closeTo(120, 1e-9));
      expect(nurAlt.grundkosten(tag(2026, 1, 1), tag(2026, 2, 1)), closeTo(120 * 31 / 365, 1e-9));
      // Mit Wechsel: 181 Tage zu 120 €, 184 Tage zu 144 € im Jahr.
      expect(
        preise.grundkosten(tag(2026, 1, 1), tag(2027, 1, 1)),
        closeTo(120 * 181 / 365 + 144 * 184 / 365, 1e-9),
      );

      final jahrespreise = Preisstand(
        gueltigAb: tag(2026, 1, 1),
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeJahr, betrag: 150),
          Preisbestandteil(bezeichnung: 'Messpreis', art: Preisart.jeJahr, betrag: 30),
          Preisbestandteil(bezeichnung: 'Zählermiete', art: Preisart.jeMonat, betrag: 2),
        ],
      );
      expect(jahrespreise.grundpreisJahr, 204);
      expect(jahrespreise.arbeitspreis, 0);
    });

    test('Abschläge: je Monat der am Monatstag gültige', () {
      // Abrechnungsjahr ab 01.03.: vier Abschläge zu 50, acht zu 60.
      expect(preise.abschlaege(tag(2026, 3, 1), tag(2027, 3, 1)), 4 * 50 + 8 * 60);
      expect(Preisverlauf([alt]).abschlaege(tag(2026, 1, 1), tag(2027, 1, 1)), 600);
      expect(preise.abschlaege(tag(2026, 1, 1), tag(2026, 1, 1)), 0);
    });

    test('mehrere Bestandteile je Einheit und die Umrechnung beim Gas', () {
      final wasser = Preisstand(
        gueltigAb: tag(2026, 1, 1),
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Trinkwasser', art: Preisart.jeEinheit, betrag: 2.1),
          Preisbestandteil(bezeichnung: 'Abwasser', art: Preisart.jeEinheit, betrag: 2.4),
        ],
      );
      expect(wasser.arbeitspreis, closeTo(4.5, 1e-9));
      expect(wasser.anzahlJeEinheit, 2);

      // 12 ct je kWh bei 10,5 kWh je m³: 1,26 € je m³ am Zähler.
      final gas = Preisstand(
        gueltigAb: tag(2026, 1, 1),
        faktor: 10.5,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.12),
        ],
      );
      expect(gas.jeAbrechnungseinheit, 0.12);
      expect(gas.arbeitspreis, closeTo(1.26, 1e-9));
      expect(
        Preisverlauf([gas]).verbrauchskosten(tag(2026, 1, 1), tag(2026, 2, 1), 100),
        closeTo(126, 1e-9),
      );
    });

    test('was eine Preisänderung im Jahr ausmacht', () {
      final a = vergleichePreise(alt, neu, jahresverbrauch: 2000);
      expect(a.arbeitspreis, closeTo(1 / 3, 1e-9));
      expect(a.grundpreisJahr, closeTo(0.2, 1e-9));
      expect(a.mehrkostenJahr, closeTo(0.10 * 2000 + 24, 1e-9));
      expect(a.erhoehung, isTrue);
      final senkung = vergleichePreise(neu, alt);
      expect(senkung.erhoehung, isFalse);
      expect(senkung.mehrkostenJahr, isNull);
      // Ohne alten Preis gibt es keine Veränderung in Prozent.
      expect(vergleichePreise(stand(tag(2025, 1, 1), 0), alt).arbeitspreis, isNull);
    });

    test('Gutschriften zählen im Zeitraum, das Ende nicht mehr', () {
      final boni = [
        (datum: tag(2026, 1, 1), betrag: 100.0),
        (datum: tag(2026, 12, 31), betrag: 20.0),
        (datum: tag(2027, 1, 1), betrag: 5.0),
      ];
      expect(gutschriftenImZeitraum(boni, tag(2026, 1, 1), tag(2027, 1, 1)), 120);
    });
  });

  group('Termine aus dem Preisverlauf', () {
    final alt = stand(tag(2026, 1, 1), 0.30, garantie: tag(2026, 12, 31));
    final stichtag = tag(2026, 12, 3);

    test('Ablesung zum Preiswechsel, Sonderkündigung und Preisgarantie', () {
      final neu = stand(tag(2027, 1, 1), 0.36, garantie: tag(2027, 12, 31));
      final termine = berechnePreistermine(
        Preisverlauf([alt, neu]),
        stichtag: stichtag,
        ablesetage: {tag(2026, 12, 1)},
      );
      expect(termine, [
        (art: Preisterminart.ablesungZumPreiswechsel, datum: tag(2027, 1, 1)),
        // Kündigen lässt sich bis zum Tag vor der Erhöhung.
        (art: Preisterminart.sonderkuendigung, datum: tag(2026, 12, 31)),
        // Es zählt die Garantie des neuesten Preisstands.
        (art: Preisterminart.preisgarantie, datum: tag(2027, 12, 31)),
      ]);
    });

    test('mit Ablesung am Wechseltag, bei Senkung oder Anbieterwechsel entfällt der Hinweis', () {
      final gesenkt = stand(tag(2027, 1, 1), 0.28);
      expect(
        berechnePreistermine(
          Preisverlauf([alt, gesenkt]),
          stichtag: stichtag,
          ablesetage: {tag(2027, 1, 1)},
        ),
        isEmpty,
      );
      final andererAnbieter = stand(tag(2027, 1, 1), 0.36, anbieter: 'Ökostrom AG');
      expect(
        berechnePreistermine(
          Preisverlauf([alt, andererAnbieter]),
          stichtag: stichtag,
          ablesetage: {tag(2027, 1, 1)},
        ),
        isEmpty,
      );
      // Eine Erhöhung, die schon gilt, lässt sich nicht mehr abwenden.
      final laengstErhoeht = stand(tag(2026, 7, 1), 0.36);
      expect(
        berechnePreistermine(
          Preisverlauf([alt, laengstErhoeht]),
          stichtag: stichtag,
          ablesetage: {tag(2026, 7, 1)},
        ),
        isEmpty,
      );
    });
  });

  group('Zähler mit Preisverlauf', () {
    final preise = Preisverlauf([
      stand(tag(2026, 1, 1), 0.30, grundpreisMonat: 10, abschlag: 50),
      stand(tag(2026, 7, 1), 0.40, grundpreisMonat: 10, abschlag: 60),
    ]);
    // 905 kWh in 181 Tagen: 5 am Tag.
    final ablesungen = [(datum: tag(2026, 7, 1), stand: 1905.0)];

    ZaehlerStand rechne({List<Gutschrift> gutschriften = const []}) => berechneZaehler(
          preise: preise,
          abrechnungsbeginn: tag(2026, 1, 1),
          standBeiBeginn: 1000,
          ablesungen: ablesungen,
          stichtag: tag(2026, 7, 3),
          ableseintervallTage: 35,
          gutschriften: gutschriften,
        );

    test('Prognose: bisher zum alten, der Rest des Jahres zum neuen Preis', () {
      final s = rechne();
      expect(s.prognoseJahresverbrauch, closeTo(1825, 1e-9));
      // 905 × 0,30 bisher, 184 Tage × 5 × 0,40 danach, 120 € Grundpreis.
      expect(s.prognoseJahreskosten, closeTo(271.5 + 368 + 120, 1e-9));
      expect(s.abschlaegeJahr, 6 * 50 + 6 * 60);
      expect(s.prognoseErgebnis, closeTo(-99.5, 1e-9));
      expect(s.status, Zaehlerstatus.nachzahlung);
      expect(s.abrechnungsende, tag(2027, 1, 1));
    });

    test('ein Bonus im Abrechnungsjahr mindert die Kosten', () {
      final s = rechne(gutschriften: [
        (datum: tag(2026, 3, 1), betrag: 100.0),
        // Außerhalb des Abrechnungsjahres: zählt nicht.
        (datum: tag(2027, 1, 1), betrag: 500.0),
      ]);
      expect(s.gutschriften, 100);
      expect(s.prognoseErgebnis, closeTo(0.5, 1e-9));
      expect(s.status, Zaehlerstatus.guthaben);
    });

    test('Ablesungen: Kosten zu den Preisen ihrer Tage, dazu der feste Anteil', () {
      final liste = berechneAblesungen(
        [
          (datum: tag(2026, 6, 1), stand: 1000),
          (datum: tag(2026, 8, 1), stand: 1610),
        ],
        preise: preise,
      );
      expect(liste.last.kosten, closeTo(300 * 0.30 + 310 * 0.40, 1e-9));
      expect(liste.last.grundkosten, closeTo(120 * 61 / 365, 1e-9));
      expect(liste.last.gesamtkosten, closeTo(214 + 120 * 61 / 365, 1e-9));
      expect(liste.first.gesamtkosten, isNull);
      final jahr = berechneJahresverbrauch(liste, 2026);
      expect(jahr.summeKosten, closeTo(214, 1e-9));
      expect(jahr.summeGesamtkosten, closeTo(214 + 120 * 61 / 365, 1e-9));
    });

    test('ist das Abrechnungsjahr vorbei, wird auf ein Jahr zurückgerechnet', () {
      final s = berechneZaehler(
        preise: Preisverlauf([stand(tag(2025, 1, 1), 0.30)]),
        abrechnungsbeginn: tag(2025, 1, 1),
        standBeiBeginn: 0,
        // 730 Tage, 7.300 kWh: 3.650 im Jahr.
        ablesungen: [(datum: tag(2027, 1, 1), stand: 7300.0)],
        stichtag: tag(2027, 1, 2),
        ableseintervallTage: 35,
      );
      expect(s.prognoseJahresverbrauch, closeTo(3650, 1e-9));
      expect(s.prognoseJahreskosten, closeTo(3650 * 0.30, 1e-9));
    });
  });

  group('Zählerwechsel', () {
    final reihe = Standreihe([
      (datum: tag(2026, 3, 1), stand: 120.0, neuerStand: null),
      (datum: tag(2026, 1, 1), stand: 9000.0, neuerStand: null),
      // Am 01.02. getauscht: alter Zähler 9.100, neuer beginnt bei 0.
      (datum: tag(2026, 2, 1), stand: 9100.0, neuerStand: 0.0),
    ]);

    test('die Stände laufen über den Wechsel hinweg durch', () {
      expect(reihe.ablesungen, [
        (datum: tag(2026, 1, 1), stand: 9000.0),
        (datum: tag(2026, 2, 1), stand: 9100.0),
        (datum: tag(2026, 3, 1), stand: 9220.0),
      ]);
      // Am Tag des Wechsels zählt noch der alte Zähler.
      expect(reihe.durchlaufend(tag(2026, 2, 1), 9100), 9100);
      expect(reihe.durchlaufend(tag(2026, 2, 2), 3), 9103);
    });

    test('der Verbrauch nach dem Wechsel stimmt', () {
      final liste = berechneAblesungen(
        reihe.ablesungen,
        preise: Preisverlauf([stand(tag(2026, 1, 1), 0.5)]),
      );
      expect(liste.map((a) => a.verbrauch), [null, 100, 120]);
      expect(liste.last.kosten, closeTo(60, 1e-9));
    });

    test('auch ein neuer Zähler mit höherem Anfangsstand rechnet richtig', () {
      final hoeher = Standreihe([
        (datum: tag(2026, 1, 1), stand: 500.0, neuerStand: 20000.0),
        (datum: tag(2026, 2, 1), stand: 20050.0, neuerStand: null),
      ]);
      expect(hoeher.ablesungen.last.stand, 550);
    });
  });

  group('Vorrat', () {
    // 1.000 l zu Beginn; 2.000 l für 1.800 € am 01.03., 1.000 l für 1.200 € am 01.09.
    final rechnung = Vorratsrechnung(
      bestaende: [
        (datum: tag(2026, 1, 1), stand: 1000),
        // Am Tag der Lieferung abgelesen: der Bestand danach.
        (datum: tag(2026, 3, 1), stand: 2800),
        (datum: tag(2026, 6, 1), stand: 2245),
      ],
      lieferungen: [
        (datum: tag(2026, 9, 1), menge: 1000, betrag: 1200),
        (datum: tag(2026, 3, 1), menge: 2000, betrag: 1800),
      ],
    );

    test('aus Lieferungen und Bestand wird ein gedachter Zähler', () {
      expect(rechnung.geliefertBis(tag(2026, 2, 28)), 0);
      expect(rechnung.geliefertBis(tag(2026, 3, 1)), 2000);
      final zaehler = rechnung.alsZaehler;
      // 200 l im Januar und Februar, 555 l von März bis Mai.
      expect(zaehler[1].stand - zaehler[0].stand, 200);
      expect(zaehler[2].stand - zaehler[1].stand, 555);
    });

    test('der Verbrauch kostet den Durchschnittspreis des Lagers', () {
      final preise = rechnung.einheitspreise;
      // Der Anfangsbestand zählt zum Preis der ersten Lieferung: 0,90 €.
      expect(preise[0].ab, tag(2026, 1, 1));
      expect(preise[0].preis, closeTo(0.9, 1e-9));
      expect(preise[1].preis, closeTo(0.9, 1e-9));
      // Ab Juni mischt sich die teurere Lieferung dazu:
      // (2.245 × 0,90 + 1.200) / 3.245.
      expect(preise[2].ab, tag(2026, 6, 1));
      expect(preise[2].preis, closeTo((2245 * 0.9 + 1200) / 3245, 1e-9));

      // Ohne Bestandsablesung gilt der Preis der ersten Lieferung.
      final ohne = Vorratsrechnung(bestaende: const [], lieferungen: rechnung.lieferungen);
      expect(ohne.einheitspreise.single.preis, closeTo(0.9, 1e-9));
      expect(Vorratsrechnung(bestaende: const [], lieferungen: const []).einheitspreise, isEmpty);
    });

    ZaehlerStand rechne({required DateTime stichtag, double? meldebestand, int intervall = 200}) {
      // Feste Kosten kommen aus dem Preisstand, der Preis je Liter aus den Lieferungen.
      final tankmiete = Preisstand(
        gueltigAb: tag(2026, 1, 1),
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Tankmiete', art: Preisart.jeJahr, betrag: 120),
        ],
      );
      final bestaende = rechnung.bestaende.skip(1).toList();
      return berechneZaehler(
        preise: Preisverlauf([tankmiete]).mitEinheitspreisen(rechnung.einheitspreise),
        abrechnungsbeginn: tag(2026, 1, 1),
        standBeiBeginn: rechnung.alsZaehlerstand(tag(2026, 1, 1), 1000),
        ablesungen: [
          for (final b in bestaende)
            (datum: b.datum, stand: rechnung.alsZaehlerstand(b.datum, b.stand)),
        ],
        stichtag: stichtag,
        ableseintervallTage: intervall,
        vorrat: (
          letzterBestand: bestaende.last.stand,
          seitherGeliefert:
              rechnung.geliefertBis(stichtag) - rechnung.geliefertBis(bestaende.last.datum),
          meldebestand: meldebestand,
        ),
      );
    }

    test('Verbrauch, Kosten und Reichweite', () {
      // 755 l in 151 Tagen: 5 l am Tag.
      final s = rechne(stichtag: tag(2026, 10, 1), meldebestand: 635);
      expect(s.verbrauchSeitBeginn, 755);
      expect(s.prognoseJahresverbrauch, closeTo(1825, 1e-9));
      final spaeter = (2245 * 0.9 + 1200) / 3245;
      expect(
        s.prognoseJahreskosten,
        closeTo(755 * 0.9 + 214 * 5 * spaeter + 120, 1e-9),
      );
      // Ein Vorrat hat keine Abschläge und kein Ergebnis.
      expect(s.abschlaegeJahr, 0);
      expect(s.prognoseErgebnis, isNull);

      // 2.245 l am 01.06., 1.000 l geliefert, 122 Tage zu 5 l verbraucht.
      final lage = s.vorrat!;
      expect(lage.bestand, closeTo(2635, 1e-9));
      expect(lage.reichtBis, tag(2026, 10, 1).add(const Duration(days: 527)));
      expect(lage.nachbestellenAm, tag(2026, 10, 1).add(const Duration(days: 400)));
      expect(lage.nachbestellen, isFalse);
      expect(s.status, Zaehlerstatus.vorratReicht);
    });

    test('unter dem Meldebestand heißt es nachbestellen – das geht vor', () {
      final s = rechne(stichtag: tag(2026, 8, 1), meldebestand: 2000, intervall: 35);
      // 2.245 l minus 61 Tage zu 5 l: 1.940 l.
      expect(s.vorrat!.bestand, closeTo(1940, 1e-9));
      expect(s.vorrat!.nachbestellen, isTrue);
      expect(s.vorrat!.nachbestellenAm, tag(2026, 8, 1));
      expect(s.status, Zaehlerstatus.nachbestellen);
      // Ohne Meldebestand ist nur die Ablesung überfällig.
      expect(rechne(stichtag: tag(2026, 8, 1), intervall: 35).status,
          Zaehlerstatus.ablesungFaellig);
    });
  });

  group('Jahresabrechnung', () {
    final preise = Preisverlauf([
      Preisstand(
        gueltigAb: tag(2025, 1, 1),
        abschlagMonat: 100,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.30),
          Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeJahr, betrag: 120),
        ],
      ),
      Preisstand(
        gueltigAb: tag(2025, 7, 1),
        abschlagMonat: 120,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.40),
          Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeJahr, betrag: 120),
        ],
      ),
    ]);

    Abrechnungsvergleich rechne({
      List<Ablesung> ablesungen = const [],
      double? kosten,
      double? abschlaege,
      List<Gutschrift> gutschriften = const [],
    }) =>
        berechneAbrechnung(
          von: tag(2025, 1, 1),
          bis: tag(2025, 12, 31),
          anfangsstand: 1000,
          endstand: 4650,
          ablesungen: ablesungen,
          preise: preise,
          gutschriften: gutschriften,
          kosten: kosten,
          abschlaege: abschlaege,
        );

    test('ohne Zwischenablesung nach Tagen aufgeteilt', () {
      final v = rechne();
      expect((v.verbrauch, v.tage), (3650.0, 365));
      // 181 Tage zu 0,30 €, 184 Tage zu 0,40 €, dazu 120 € Grundpreis.
      expect(v.kostenLautApp, closeTo(1810 * 0.30 + 1840 * 0.40 + 120, 1e-9));
      expect(v.abschlaegeLautApp, 6 * 100 + 6 * 120);
      // Solange nichts eingetragen ist, zählt die Rechnung der App.
      expect(v.ergebnis, closeTo(1320 - 1399, 1e-9));
      expect(v.abweichung, isNull);
    });

    test('mit Ablesung am Wechseltag und den Beträgen der Abrechnung', () {
      final v = rechne(
        ablesungen: [
          (datum: tag(2025, 7, 1), stand: 3000),
          // Außerhalb des Zeitraums: zählt nicht.
          (datum: tag(2026, 2, 1), stand: 5000),
        ],
        kosten: 1410,
        abschlaege: 1300,
        gutschriften: [(datum: tag(2025, 2, 1), betrag: 50)],
      );
      expect(v.kostenLautApp, closeTo(2000 * 0.30 + 1650 * 0.40 + 120 - 50, 1e-9));
      expect(v.abweichung, closeTo(1410 - 1330, 1e-9));
      expect((v.kosten, v.abschlaege, v.ergebnis), (1410.0, 1300.0, -110.0));
    });
  });

  group('Medien', () {
    test('Vorgaben je Medium: Einheit, Preiseingabe und Art', () {
      expect(vorgabeFuer('Strom').preisInCent, isTrue);
      expect((vorgabeFuer('Gas').einheit, vorgabeFuer('Gas').abrechnungseinheit), ('m³', 'kWh'));
      expect(vorgabeFuer('Fernwärme').bestandteile.map((b) => b.$1),
          ['Arbeitspreis', 'Grundpreis', 'Leistungspreis', 'Messpreis']);
      const brennstoffe = ['Heizöl', 'Flüssiggas', 'Pellets', 'Brennholz', 'Kohle / Briketts'];
      for (final brennstoff in brennstoffe) {
        expect(vorgabeFuer(brennstoff).istVorrat, isTrue, reason: brennstoff);
      }
      // Die Medien der Finanzmappe gibt es weiter; ein unbekanntes ist ein Zähler.
      expect(medienvorgaben.keys,
          containsAll(['Strom', 'Wasser', 'Gas', 'Heizung / Wärme', 'Sonstiges']));
      expect(vorgabeFuer('Regenwasser').istVorrat, isFalse);
    });
  });
}
