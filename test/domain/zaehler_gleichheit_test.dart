// Ohne die neuen Angaben (Zahl der Abschläge, Mitteilung, Zählwerk, kein
// Ableseintervall) rechnet jeder Zähler Bit für Bit wie zuvor. Die Rechenwege
// darunter sind Abschriften der früheren Fassung; verglichen werden vollständige
// Zahlentexte über viele krumme Eingaben.
import 'dart:math' as math;

import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

double alteAbschlaege(Preisverlauf preise, DateTime von, DateTime bis) {
  // Gleiche Abschläge werden gezählt und einmal multipliziert – zwölf
  // gleiche ergeben so genau das Zwölffache.
  final anzahl = <Preisstand, int>{};
  for (var i = 0; edate(von, i).isBefore(bis); i++) {
    final stand = preise.am(edate(von, i));
    if (stand != null) anzahl[stand] = (anzahl[stand] ?? 0) + 1;
  }
  var summe = 0.0;
  anzahl.forEach((stand, n) => summe += stand.abschlagMonat * n);
  return summe;
}

Preisverlauf alteEinheitspreise(
  Preisverlauf verlauf,
  List<({DateTime ab, double preis})> einheitspreise,
) {
  if (einheitspreise.isEmpty) return verlauf;
  final preise = [...einheitspreise]..sort((a, b) => a.ab.compareTo(b.ab));
  double preisAm(DateTime tag) {
    var treffer = preise.first.preis;
    for (final p in preise) {
      if (p.ab.isAfter(tag)) break;
      treffer = p.preis;
    }
    return treffer;
  }

  final tage = <DateTime>{
    for (final p in preise) p.ab,
    for (final s in verlauf.staende) s.gueltigAb,
  };
  return Preisverlauf([
    for (final tag in tage)
      () {
        final fest = verlauf.am(tag);
        return Preisstand(
          gueltigAb: tag,
          abschlagMonat: fest?.abschlagMonat ?? 0,
          anbieter: fest?.anbieter ?? '',
          tarif: fest?.tarif ?? '',
          bestandteile: [
            Preisbestandteil(
              bezeichnung: 'Vorrat',
              art: Preisart.jeEinheit,
              betrag: preisAm(tag),
            ),
            if (fest != null)
              for (final b in fest.bestandteile)
                if (b.art != Preisart.jeEinheit) b,
          ],
        );
      }(),
  ]);
}

ZaehlerStand alterZaehler({
  required Preisverlauf preise,
  required DateTime? abrechnungsbeginn,
  required double? standBeiBeginn,
  required Iterable<Ablesung> ablesungen,
  required DateTime stichtag,
  required int ableseintervallTage,
  Iterable<Gutschrift> gutschriften = const [],
  Vorratsangaben? vorrat,
}) {
  final sortiert = ablesungen.toList()..sort((a, b) => a.datum.compareTo(b.datum));
  final letzte = sortiert.lastOrNull;
  final ende = abrechnungsbeginn == null ? null : edate(abrechnungsbeginn, 12);
  final abschlaege = abrechnungsbeginn == null
      ? (preise.am(stichtag)?.abschlagMonat ?? 0) * 12
      : alteAbschlaege(preise, abrechnungsbeginn, ende!);
  final boni = abrechnungsbeginn == null
      ? 0.0
      : gutschriftenImZeitraum(gutschriften, abrechnungsbeginn, ende!);

  double? verbrauch;
  int? tage;
  double? jahresverbrauch;
  double? jahreskosten;
  if (letzte != null && abrechnungsbeginn != null && standBeiBeginn != null) {
    verbrauch = letzte.stand - standBeiBeginn;
    tage = tageZwischen(abrechnungsbeginn, letzte.datum);
    if (tage > 0) {
      final jahrestage = tageZwischen(abrechnungsbeginn, ende!);
      jahresverbrauch = verbrauch / tage * jahrestage;

      // Bisher: jede Strecke zwischen zwei Ablesungen zu den Preisen ihrer Tage.
      var bisher = 0.0;
      Ablesung vorher = (datum: abrechnungsbeginn, stand: standBeiBeginn);
      for (final a in sortiert) {
        if (!a.datum.isAfter(abrechnungsbeginn)) continue;
        bisher += preise.verbrauchskosten(vorher.datum, a.datum, a.stand - vorher.stand);
        vorher = a;
      }
      final double verbrauchskosten;
      if (letzte.datum.isBefore(ende)) {
        // Rest des Jahres: der Tagesverbrauch zu den dann gültigen Preisen.
        final rest = verbrauch / tage * tageZwischen(letzte.datum, ende);
        verbrauchskosten = bisher + preise.verbrauchskosten(letzte.datum, ende, rest);
      } else {
        // Das Abrechnungsjahr ist schon vorbei: auf ein Jahr zurückgerechnet.
        verbrauchskosten = bisher / tage * jahrestage;
      }
      jahreskosten = verbrauchskosten + preise.grundkosten(abrechnungsbeginn, ende) - boni;
    }
  }

  Vorratslage? lage;
  if (vorrat != null && letzte != null) {
    final tagesverbrauch = verbrauch == null || (tage ?? 0) <= 0 ? null : verbrauch / tage!;
    final seither = math.max(0, tageZwischen(letzte.datum, stichtag));
    final bestand =
        vorrat.letzterBestand + vorrat.seitherGeliefert - (tagesverbrauch ?? 0) * seither;
    final melde = vorrat.meldebestand;
    DateTime? inTagen(double menge) => tagesverbrauch == null || tagesverbrauch <= 0
        ? null
        : plusTage(stichtag, (math.max(0, menge) / tagesverbrauch).floor());
    lage = Vorratslage(
      bestand: bestand,
      reichtBis: inTagen(bestand),
      nachbestellenAm: melde == null ? null : inTagen(bestand - melde),
      nachbestellen: melde != null && bestand <= melde,
    );
  }

  final faellig = letzte != null && tageZwischen(letzte.datum, stichtag) > ableseintervallTage;
  final Zaehlerstatus status;
  if (letzte == null) {
    status = Zaehlerstatus.keineAblesung;
  } else if (vorrat != null) {
    status = lage!.nachbestellen
        ? Zaehlerstatus.nachbestellen
        : faellig
            ? Zaehlerstatus.ablesungFaellig
            : jahreskosten == null
                ? Zaehlerstatus.ohnePrognose
                : Zaehlerstatus.vorratReicht;
  } else if (faellig) {
    status = Zaehlerstatus.ablesungFaellig;
  } else if (jahreskosten == null) {
    status = Zaehlerstatus.ohnePrognose;
  } else {
    status = abschlaege - jahreskosten < 0 ? Zaehlerstatus.nachzahlung : Zaehlerstatus.guthaben;
  }

  return ZaehlerStand(
    letzteAblesung: letzte?.datum,
    letzterStand: letzte?.stand,
    verbrauchSeitBeginn: verbrauch,
    tageSeitBeginn: tage,
    prognoseJahresverbrauch: jahresverbrauch,
    prognoseJahreskosten: jahreskosten,
    abschlaegeJahr: abschlaege,
    naechsteAblesung: letzte == null ? null : plusTage(letzte.datum, ableseintervallTage),
    status: status,
    abrechnungsende: ende,
    gutschriften: boni,
    vorrat: lage,
  );
}

/// Jede Zahl eines Zählers als vollständiger Text; [ergebnis] eigens, weil es
/// sich in beiden Fassungen anders ergibt.
String zaehlertext(ZaehlerStand s, double? ergebnis) => [
      s.letzteAblesung, s.letzterStand, s.verbrauchSeitBeginn, s.tageSeitBeginn,
      s.prognoseJahresverbrauch, s.prognoseJahreskosten, s.abschlaegeJahr, s.naechsteAblesung,
      s.status, s.abrechnungsende, s.gutschriften, ergebnis, s.ohneAbschlag,
      s.vorrat?.bestand, s.vorrat?.reichtBis, s.vorrat?.nachbestellenAm, s.vorrat?.nachbestellen,
    ].join(' | ');

/// So ergab sich das Ergebnis früher.
double? altesErgebnis(ZaehlerStand s) => s.prognoseJahreskosten == null || s.vorrat != null
    ? null
    : s.abschlaegeJahr - s.prognoseJahreskosten!;

String verlaufstext(Preisverlauf v) => [
      for (final s in v.staende)
        [
          s.gueltigAb, s.abschlagMonat, s.faktor, s.anbieter, s.tarif, s.preisgarantieBis, s.notiz,
          s.abschlaegeJahr, s.mitgeteiltAm,
          for (final b in s.bestandteile)
            [b.bezeichnung, b.art, b.betrag, b.zaehlwerk, b.ohneAbzugszaehler],
        ],
    ].join('\n');

void main() {
  // Fester Anfang: Jeder Lauf prüft dieselben Eingaben.
  late math.Random zufall;
  setUp(() => zufall = math.Random(20261));

  /// Eine krumme Zahl, mal mit zwei, mal mit allen Nachkommastellen.
  double krumm(double bis) {
    final wert = zufall.nextDouble() * bis;
    return zufall.nextBool() ? wert : (wert * 100).round() / 100;
  }

  DateTime tag(int spanne) => plusTage(datum(2025, 1, 1), zufall.nextInt(spanne));

  /// Null bis vier Preisstände an verschiedenen Tagen; [zwoelf]: mit der
  /// ausdrücklichen Zahl 12 statt der leeren.
  ({Preisverlauf leer, Preisverlauf zwoelf}) verlaeufe() {
    final tage = {for (var i = zufall.nextInt(5); i > 0; i--) tag(900)};
    final angaben = [
      for (final ab in tage)
        (
          ab: ab,
          abschlag: krumm(250),
          faktor: zufall.nextBool() ? 1.0 : 9 + krumm(3),
          teile: [
            Preisbestandteil(
              bezeichnung: 'Arbeitspreis',
              art: Preisart.jeEinheit,
              betrag: krumm(0.6),
            ),
            Preisbestandteil(bezeichnung: 'Umlage', art: Preisart.jeEinheit, betrag: krumm(0.1)),
            Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeMonat, betrag: krumm(20)),
            Preisbestandteil(bezeichnung: 'Messpreis', art: Preisart.jeJahr, betrag: krumm(90)),
          ],
        ),
    ];
    Preisverlauf mit(int? anzahl) => Preisverlauf([
          for (final a in angaben)
            Preisstand(
              gueltigAb: a.ab,
              abschlagMonat: a.abschlag,
              abschlaegeJahr: anzahl,
              faktor: a.faktor,
              anbieter: 'Stadtwerke',
              tarif: 'Fix',
              bestandteile: a.teile,
            ),
        ]);
    return (leer: mit(null), zwoelf: mit(12));
  }

  test('Abschläge eines Preisstands: 1.000 krumme Beträge, leer und zwölf', () {
    for (var i = 0; i < 1000; i++) {
      final betrag = krumm(400);
      for (var monate = 0; monate <= 14; monate++) {
        for (final anzahl in [null, 12]) {
          final stand = Preisstand(
            gueltigAb: datum(2026, 1, 1),
            abschlagMonat: betrag,
            abschlaegeJahr: anzahl,
          );
          expect('${stand.abschlaegeFuer(monate)}', '${betrag * monate}');
        }
      }
    }
  });

  test('Abschläge eines Zeitraums', () {
    for (var i = 0; i < 1000; i++) {
      final v = verlaeufe();
      final von = tag(700);
      final bis = plusTage(von, zufall.nextInt(500));
      final alt = '${alteAbschlaege(v.leer, von, bis)}';
      expect('${v.leer.abschlaege(von, bis)}', alt);
      expect('${v.zwoelf.abschlaege(von, bis)}', alt);
      expect(v.leer.ohneAbschlag(von, bis), isFalse);
    }
  });

  test('eigene Preise je Einheit beim Vorrat', () {
    for (var i = 0; i < 500; i++) {
      final v = verlaeufe().leer;
      final preise = [
        for (var n = zufall.nextInt(4); n > 0; n--) (ab: tag(900), preis: krumm(1.4)),
      ];
      expect(
        verlaufstext(v.mitEinheitspreisen(preise)),
        verlaufstext(alteEinheitspreise(v, preise)),
      );
    }
  });

  test('Zähler und Vorräte mit allen Feldern', () {
    final gesehen = <Zaehlerstatus>{};
    for (var i = 0; i < 4000; i++) {
      final v = verlaeufe();
      final beginn = zufall.nextInt(8) == 0 ? null : tag(500);
      final stichtag = tag(1100);
      var stand = krumm(5000);
      final anfang = zufall.nextInt(8) == 0 ? null : stand;
      final ablesungen = [
        for (final t in {for (var n = zufall.nextInt(6); n > 0; n--) tag(1000)}.toList()..sort())
          (datum: t, stand: stand += krumm(900)),
      ];
      final gutschriften = [
        for (var n = zufall.nextInt(3); n > 0; n--) (datum: tag(900), betrag: krumm(120)),
      ];
      // 0 kann aus der Einstellung kommen und ist ein Intervall wie jedes andere.
      final intervall = const [0, 1, 35, 60, 366, 2000][zufall.nextInt(6)];
      final Vorratsangaben? vorrat = zufall.nextInt(3) > 0
          ? null
          : (
              letzterBestand: krumm(3000),
              seitherGeliefert: krumm(2000),
              meldebestand: zufall.nextBool() ? null : krumm(1500),
            );
      final alt = alterZaehler(
        preise: v.leer,
        abrechnungsbeginn: beginn,
        standBeiBeginn: anfang,
        ablesungen: ablesungen,
        stichtag: stichtag,
        ableseintervallTage: intervall,
        gutschriften: gutschriften,
        vorrat: vorrat,
      );
      gesehen.add(alt.status);
      for (final preise in [v.leer, v.zwoelf]) {
        final neu = berechneZaehler(
          preise: preise,
          abrechnungsbeginn: beginn,
          standBeiBeginn: anfang,
          ablesungen: ablesungen,
          stichtag: stichtag,
          ableseintervallTage: intervall,
          gutschriften: gutschriften,
          vorrat: vorrat,
        );
        expect(
          zaehlertext(neu, neu.prognoseErgebnis),
          zaehlertext(alt, altesErgebnis(alt)),
          reason: 'Eingabe $i',
        );
      }
    }
    // Das Raster trifft jeden früheren Status, also auch jeden Zweig.
    expect(gesehen, {...Zaehlerstatus.values}..remove(Zaehlerstatus.ohneAbschlag));
  });

  test('festgehaltene Abrechnungen', () {
    for (var i = 0; i < 1000; i++) {
      final v = verlaeufe();
      final von = tag(500);
      final bis = plusTage(von, 1 + zufall.nextInt(500));
      final anfang = krumm(5000);
      final ende = anfang + krumm(4000);
      final zwischen = [(datum: plusTage(von, 40), stand: anfang + krumm(300))];
      for (final preise in [v.leer, v.zwoelf]) {
        final neu = berechneAbrechnung(
          von: von,
          bis: bis,
          anfangsstand: anfang,
          endstand: ende,
          ablesungen: zwischen,
          preise: preise,
        );
        final abschlaege = alteAbschlaege(v.leer, von, plusTage(bis, 1));
        expect('${neu.abschlaegeLautApp}', '$abschlaege');
        expect('${neu.ergebnis}', '${abschlaege - neu.kostenLautApp}');
      }
    }
  });
}
