// Hinweise zu einer Kostenposition: Reihenfolge, Grenzen, Texte und die Zeile,
// die den Anteil vorrechnet.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/kostenkatalog.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

const _nb = '\u00A0';

Kostenposition _position({
  double kosten = 100,
  Umlageschluessel schluessel = Umlageschluessel.direkt,
  Katalogwert? katalog,
  bool mitzaehlen = true,
  double? laut,
  double? vorjahr,
  double? eigen,
  double? gesamt,
  String? einheit,
}) =>
    Kostenposition(
      kostenart: 'Kosten',
      umlagefaehig: mitzaehlen,
      schluessel: schluessel,
      kostenHaus: kosten,
      katalog: katalog,
      anteilLautAbrechnung: laut,
      vorjahrAnteil: vorjahr,
      eigenerWert: eigen,
      gesamtwert: gesamt,
      massEinheit: einheit,
    );

void main() {
  final jahr2026 = Eckdaten(von: datum(2026, 1, 1), bis: datum(2026, 12, 31));

  List<String> texte(Kostenposition p, [Eckdaten? e]) => [
        for (final h in rechne(e ?? jahr2026, [p]).positionen.single.hinweise) //
          positionshinweisText(h),
      ];

  test('feste Reihenfolge, Katalog und herausgerechnet in einem Kennzeichen', () {
    expect(
      texte(_position(
        katalog: Katalogwert.verwaltung,
        mitzaehlen: false,
        laut: 112.4,
        vorjahr: 88,
      )),
      [
        'Steht nicht im Katalog · herausgerechnet',
        'Weicht ab: 12,40$_nb€ mehr',
        '+14 % ggü. Vorjahr',
      ],
    );
  });

  test('ein unvollständiger Schlüssel steht vorn, Vergleiche entfallen', () {
    expect(
      texte(_position(
        schluessel: Umlageschluessel.miteigentumsanteile,
        katalog: Katalogwert.verwaltung,
        mitzaehlen: false,
        laut: 112.4,
        vorjahr: 1,
      )),
      ['Schlüssel unvollständig', 'Steht nicht im Katalog · herausgerechnet'],
    );
  });

  test('Abweichung ab einem Euro, mehr und weniger, nur mit Kosten', () {
    expect(texte(_position(laut: 100.99)), isEmpty);
    expect(texte(_position(laut: 101)), ['Weicht ab: 1,00$_nb€ mehr']);
    expect(texte(_position(laut: 99.01)), isEmpty);
    expect(texte(_position(laut: 87.6)), ['Weicht ab: 12,40$_nb€ weniger']);
    expect(texte(_position(kosten: 0, laut: 50)), isEmpty);
  });

  test('gestiegen erst über 10 Prozent', () {
    expect(texte(_position(kosten: 109.9, vorjahr: 100)), isEmpty);
    expect(texte(_position(kosten: 110.1, vorjahr: 100)), ['+10 % ggü. Vorjahr']);
    expect(texte(_position(kosten: 110, vorjahr: 0)), isEmpty);
  });

  test('auch genau an der Grenze steht „ggü. Vorjahr“ wie der bisherige Hinweis', () {
    var gestiegen = 0;
    var nicht = 0;
    for (var zehner = 1; zehner <= 2000; zehner++) {
      // Auf den Cent genau 10 Prozent mehr; die Kommazahl liegt mal darüber, mal nicht.
      final p = _position(kosten: zehner * 11 / 100, vorjahr: zehner * 10 / 100);
      final ergebnis = rechne(jahr2026, [p]).positionen.single;
      final bisher = p.kostenHaus / p.vorjahrAnteil! - 1 > 0.1;
      expect(ergebnis.hinweise.whereType<Gestiegen>().isNotEmpty, bisher, reason: '$zehner');
      bisher ? gestiegen++ : nicht++;
    }
    expect(gestiegen, greaterThan(0));
    expect(nicht, greaterThan(0));
  });

  test('ohne Zuordnung zum Katalog steht nur „Herausgerechnet“', () {
    expect(texte(_position(mitzaehlen: false)), ['Herausgerechnet']);
    expect(
      texte(_position(mitzaehlen: false), const Eckdaten(wohnform: Wohnform.eigentumswohnung)),
      isEmpty,
    );
    expect(texte(_position()), isEmpty);
    expect(textKeinHinweis, 'Kein Hinweis');
  });

  test('die drei Hinweise zum Katalog', () {
    expect(texte(_position(katalog: Katalogwert.instandhaltung)), ['Steht nicht im Katalog']);
    expect(
      texte(_position(katalog: Katalogwert.kabelGrundgebuehr)),
      ['Kabel: nicht mehr im Katalog'],
    );
    // Der Anteil laut Abrechnung geht vor.
    expect(texte(_position(kosten: 60, katalog: Katalogwert.glasfaser)), isEmpty);
    expect(
      texte(_position(kosten: 60, katalog: Katalogwert.glasfaser, laut: 60.01)),
      ['Glasfaser: über 60$_nb€'],
    );
  });

  test('Herkunft des Vergleichswerts', () {
    expect(vorjahrHerkunft((betrag: 1, jahr: null, umgerechnetAufTage: null)), isNull);
    expect(
      vorjahrHerkunft((betrag: 1, jahr: 2025, umgerechnetAufTage: null)),
      'aus der Abrechnung 2025',
    );
    expect(
      vorjahrHerkunft((betrag: 1, jahr: 2025, umgerechnetAufTage: 365)),
      'aus der Abrechnung 2025, umgerechnet auf 365 Tage',
    );
  });

  test('Rechenzeilen', () {
    String? zeile(Kostenposition p, Eckdaten e) => rechenzeile(rechne(e, [p]).positionen.single, e);
    Eckdaten eckdaten({
      Wohnform wohnform = Wohnform.miete,
      DateTime? auszug,
      bool nachMonaten = false,
    }) =>
        Eckdaten(
          wohnform: wohnform,
          von: datum(2026, 1, 1),
          bis: datum(2026, 12, 31),
          wohnflaeche: 78.5,
          wohnflaecheHaus: 640,
          personen: 2,
          personenHaus: 19,
          einheiten: 8,
          meaEigen: 87,
          meaGesamt: 1000,
          nutzungBis: auszug,
          nachMonaten: nachMonaten,
        );
    final auszug = datum(2026, 9, 30);
    for (final (p, e, erwartet) in <(Kostenposition, Eckdaten, String?)>[
      (
        _position(kosten: 3200, schluessel: Umlageschluessel.wohnflaeche),
        eckdaten(),
        '392,50$_nb€ = 3.200,00$_nb€ × 78,5${_nb}m² / 640${_nb}m²',
      ),
      (
        _position(kosten: 4940, schluessel: Umlageschluessel.personen),
        eckdaten(),
        '520,00$_nb€ = 4.940,00$_nb€ × 2 / 19 Personen',
      ),
      (
        _position(kosten: 512.35, schluessel: Umlageschluessel.einheiten),
        eckdaten(),
        '64,04$_nb€ = 512,35$_nb€ / 8 Wohneinheiten',
      ),
      (
        _position(kosten: 10000, schluessel: Umlageschluessel.miteigentumsanteile),
        eckdaten(),
        '870,00$_nb€ = 10.000,00$_nb€ × 87 / 1.000',
      ),
      (
        _position(kosten: 960, schluessel: Umlageschluessel.eigener, eigen: 12, gesamt: 96),
        eckdaten(),
        '120,00$_nb€ = 960,00$_nb€ × 12 / 96',
      ),
      (
        _position(kosten: 3200, schluessel: Umlageschluessel.wohnflaeche),
        eckdaten(auszug: auszug),
        '293,57$_nb€ = 3.200,00$_nb€ × 78,5${_nb}m² / 640${_nb}m² × 273 / 365 Tage',
      ),
      (
        _position(kosten: 500),
        eckdaten(wohnform: Wohnform.eigenheim, auszug: auszug, nachMonaten: true),
        '375,00$_nb€ = 500,00$_nb€ × 9 / 12 Monate',
      ),
      (_position(kosten: 500), eckdaten(), null),
      (_position(kosten: 500), eckdaten(auszug: auszug), null),
      (_position(kosten: 500, schluessel: Umlageschluessel.eigener), eckdaten(), null),
      (_position(kosten: 500), eckdaten(wohnform: Wohnform.eigenheim), null),
    ]) {
      expect(zeile(p, e), erwartet);
    }
  });

  test('Text zum Schlüssel', () {
    const mea = Umlageschluessel.miteigentumsanteile;
    const eigener = Umlageschluessel.eigener;
    final auszug = datum(2026, 9, 30);
    Eckdaten wohnung({double? eigen = 87, DateTime? auszug}) => Eckdaten(
          wohnform: Wohnform.eigentumswohnung,
          von: datum(2026, 1, 1),
          bis: datum(2026, 12, 31),
          meaEigen: eigen,
          meaGesamt: 1000,
          nutzungBis: auszug,
        );
    for (final (p, e, erwartet) in <(Kostenposition, Eckdaten, String?)>[
      (_position(schluessel: mea), wohnung(), '87 von 1.000 Anteilen'),
      (_position(schluessel: mea), wohnung(auszug: auszug), '87 von 1.000 Anteilen · anteilig'),
      (_position(schluessel: mea), wohnung(eigen: null), 'Miteigentumsanteile fehlen'),
      (
        _position(schluessel: mea),
        wohnung(eigen: null, auszug: auszug),
        'Miteigentumsanteile fehlen',
      ),
      (
        _position(schluessel: eigener, eigen: 12, gesamt: 96, einheit: 'Stellplätze'),
        wohnung(),
        '12 von 96 Stellplätze',
      ),
      (_position(schluessel: eigener, eigen: 12, gesamt: 96), wohnung(), '12 von 96'),
      (_position(schluessel: eigener), wohnung(), 'Eigener Schlüssel ohne Werte'),
      (_position(schluessel: Umlageschluessel.einheiten), jahr2026, 'Wohneinheiten'),
      (_position(), jahr2026, 'Verbrauch oder fester Betrag'),
      (_position(schluessel: mea), const Eckdaten(wohnform: Wohnform.eigenheim), null),
      (position(100, schluessel: null), jahr2026, null),
    ]) {
      expect(schluesseltext(p, e), erwartet);
    }
  });
}
