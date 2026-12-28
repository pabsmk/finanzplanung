// Beträge nach § 35a: laut Abrechnung, mit eigenem Anteil, selbst getragen, ihre
// Sätze und die Lage einer Abrechnung.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

const _haushaltsnah = Paragraf35a.haushaltsnah;
const _handwerker = Paragraf35a.handwerker;

Kostenposition _position(Paragraf35a art, double kosten, {double teil = 1, double? laut}) =>
    Kostenposition(
      kostenart: 'Gartenpflege',
      umlagefaehig: true,
      schluessel: Umlageschluessel.direkt,
      kostenHaus: kosten,
      art35a: art,
      anteil35a: teil,
      anteilLautAbrechnung: laut,
    );

Eckdaten _eigentum({double? quote, double? haushaltsnah, double? handwerker}) => Eckdaten(
      wohnform: Wohnform.eigentumswohnung,
      quote: quote,
      getragenHaushaltsnah: haushaltsnah,
      getragenHandwerker: handwerker,
    );

void main() {
  group('Beträge', () {
    test('der Anteil laut Abrechnung geht dem gerechneten vor', () {
      final e = rechne(const Eckdaten(), [_position(_haushaltsnah, 300, teil: 0.5, laut: 320.41)]);
      expect(e.betrag35a(_haushaltsnah), 160.21);
      expect(e.positionen.single.meinAnteil, 300);
    });

    test('mit Quote vorbelegt, selbst getragene unverändert', () {
      final positionen = [_position(_haushaltsnah, 301.01), _position(_handwerker, 200)];
      final vorbelegt = rechne(_eigentum(quote: 0.5), positionen);
      expect(vorbelegt.betrag35a(_haushaltsnah), 150.51);
      expect(vorbelegt.vorbelegung35a(_handwerker), 100);
      expect(vorbelegt.vorbelegtMitQuote, isTrue);
      // Weder geteilt noch auf die Summe begrenzt.
      final getragen =
          rechne(_eigentum(quote: 0.5, haushaltsnah: 280, handwerker: 0), positionen);
      expect(getragen.betrag35a(_haushaltsnah), 280);
      expect(getragen.betrag35a(_handwerker), 0);
      expect(getragen.vorbelegtMitQuote, isFalse);
      expect(paragraf35aBetraege(getragen), [(art: _haushaltsnah, betrag: 280.0)]);
      expect(rechne(_eigentum(), positionen).vorbelegtMitQuote, isFalse);
    });

    test('selbst getragen auch ohne Positionen', () {
      final e = rechne(_eigentum(haushaltsnah: 320.4), const []);
      expect(e.steuerermaessigung, 64.08);
      expect(e.ergebnisHaushalt, isNull);
    });
  });

  group('Ermäßigung', () {
    test('ohne Höchstbetrag gerechnet', () {
      final e = rechne(
        const Eckdaten(),
        [_position(_handwerker, 4500), _position(_haushaltsnah, 2500)],
      );
      expect(e.steuerermaessigung, 1400);
    });

    test('vorläufig nur, wenn ein Satz mit Betrag es ist', () {
      final nurHaushaltsnah =
          rechne(const Eckdaten(), [_position(_haushaltsnah, 320.4)], saetze: saetze2027);
      expect(nurHaushaltsnah.steuerermaessigung, 64.08);
      expect(nurHaushaltsnah.ermaessigungVorlaeufig, isFalse);
      final beide = rechne(
        const Eckdaten(),
        [_position(_haushaltsnah, 320.4), _position(_handwerker, 180)],
        saetze: saetze2027,
      );
      expect(beide.steuerermaessigung, 91.08);
      expect(beide.ermaessigungVorlaeufig, isTrue);
    });

    test('fehlt der Satz zu einem Betrag, gibt es keine Ermäßigung', () {
      const ohneHandwerker =
          (jahr: 2026, haushaltsnah: 0.2, handwerker: null, vorlaeufig: <Paragraf35a>{});
      final mit = rechne(
        const Eckdaten(),
        [_position(_haushaltsnah, 100), _position(_handwerker, 100)],
        saetze: ohneHandwerker,
      );
      expect(mit.steuerermaessigung, isNull);
      expect(mit.fehlendeSaetze, [_handwerker]);
      final ohne =
          rechne(const Eckdaten(), [_position(_haushaltsnah, 100)], saetze: ohneHandwerker);
      expect(ohne.steuerermaessigung, 20);
      expect(ohne.fehlendeSaetze, isEmpty);
    });

    test('Texte zu fehlenden Sätzen', () {
      expect(
        fehlenderSatzText([_handwerker], 2026),
        'Der Satz für Handwerkerleistungen 2026 fehlt.',
      );
      expect(
        fehlenderSatzText([_haushaltsnah], 2026),
        'Der Satz für haushaltsnahe Dienstleistungen 2026 fehlt.',
      );
      expect(
        fehlenderSatzText([_haushaltsnah, _handwerker], 2026),
        'Die Sätze nach §\u00A035a für 2026 fehlen.',
      );
    });
  });

  test('die erste zutreffende Lage gilt', () {
    Paragraf35aLage lage({
      bool festgehalten = false,
      bool zaehlt = true,
      bool selbst = true,
      bool davor = false,
      bool tag = true,
    }) =>
        paragraf35aLage(
          festgehalten: festgehalten,
          zaehlt: zaehlt,
          selbstBewohnt: selbst,
          urspruenglicheFestgehalten: davor,
          stichtag: tag ? datum(2027, 6, 15) : null,
        );
    expect(lage(), Paragraf35aLage.offen);
    expect(lage(tag: false), Paragraf35aLage.ohneStichtag);
    expect(lage(tag: false, davor: true), Paragraf35aLage.urspruenglicheFestgehalten);
    expect(
      lage(tag: false, davor: true, selbst: false),
      Paragraf35aLage.nichtSelbstBewohnt,
    );
    expect(
      lage(tag: false, davor: true, selbst: false, zaehlt: false),
      Paragraf35aLage.zaehltNicht,
    );
    expect(
      lage(tag: false, davor: true, selbst: false, zaehlt: false, festgehalten: true),
      Paragraf35aLage.festgehalten,
    );
  });

  test('verschiedene Wahl des Steuerjahrs bei Stichtagen im selben Jahr', () {
    Map<int, int> hinweise(List<(int, int)> stichtagUndSteuerjahr) => verschiedeneSteuerjahre([
          for (final (i, (stichtag, steuerjahr)) in stichtagUndSteuerjahr.indexed)
            (id: i + 1, stichtag: datum(stichtag, 6, 15), steuerjahr: steuerjahr),
        ]);
    expect(hinweise([(2027, 2027), (2027, 2027)]), isEmpty);
    expect(hinweise([(2027, 2027), (2027, 2026)]), {1: 2027, 2: 2027});
    expect(hinweise([(2027, 2026), (2027, 2026)]), isEmpty);
    expect(hinweise([(2027, 2025), (2027, 2026)]), isEmpty);
    expect(hinweise([(2026, 2026), (2027, 2026)]), isEmpty);
    expect(
      verschiedeneJahreText(2027),
      'Für Abrechnungen aus 2027 sind verschiedene Steuerjahre gewählt. '
      'Die Finanzverwaltung sieht für ein Jahr eine einheitliche Wahl vor.',
    );
  });
}
