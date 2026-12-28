// Nutzung, Schlüssel und Art einer Abrechnung: gespeicherte Texte, Anzeige und
// was bei leeren oder unbekannten Angaben gilt.
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Nutzung: gespeicherter Text und Anzeige, Unbekanntes ist gemietet', () {
    expect([for (final w in Wohnform.values) w.bezeichnung], [
      'Miete',
      'Eigenheim',
      'Eigentumswohnung',
    ]);
    expect([for (final w in Wohnform.values) w.nutzung], [
      'Gemietet',
      'Eigenes Haus',
      'Eigentumswohnung',
    ]);
    for (final w in Wohnform.values) {
      expect(Wohnform.von(w.bezeichnung), w);
    }
    expect(Wohnform.von('Boot'), Wohnform.miete);
    expect(Wohnform.von(''), Wohnform.miete);
    expect([for (final w in Wohnform.values) w.istEigentum], [false, true, true]);
  });

  test('Schlüssel: gespeicherter Text und Anzeige, Unbekanntes ist leer', () {
    expect([for (final s in Umlageschluessel.values) s.bezeichnung], [
      'Wohnfläche',
      'Personen',
      'Einheiten',
      'Direkt / Verbrauch',
      'Miteigentumsanteile',
      'Eigener Schlüssel',
    ]);
    expect([for (final s in Umlageschluessel.values) s.anzeige], [
      'Wohnfläche',
      'Personen',
      'Wohneinheiten',
      'Verbrauch oder fester Betrag',
      'Miteigentumsanteile',
      'Eigener Schlüssel',
    ]);
    for (final s in Umlageschluessel.values) {
      expect(Umlageschluessel.von(s.bezeichnung), s);
    }
    expect(Umlageschluessel.von('Wohneinheiten'), isNull);
  });

  test('wirksame Art: nur Passendes gilt, sonst die Vorgabe der Nutzung', () {
    const passend = {
      Wohnform.miete: [
        Abrechnungsart.beides,
        Abrechnungsart.betriebskosten,
        Abrechnungsart.heizkosten,
      ],
      Wohnform.eigenheim: [Abrechnungsart.hauskosten],
      Wohnform.eigentumswohnung: [Abrechnungsart.hausgeld],
    };
    for (final nutzung in Wohnform.values) {
      expect(Abrechnungsart.fuer(nutzung), passend[nutzung]);
      for (final gespeichert in [null, '', 'monate', ...Abrechnungsart.values.map((a) => a.wert)]) {
        final arten = passend[nutzung]!;
        final gleich = arten.where((a) => a.wert == gespeichert).firstOrNull;
        expect(Abrechnungsart.wirksam(gespeichert, nutzung), gleich ?? arten.first,
            reason: '$nutzung, $gespeichert');
      }
    }
    expect(Abrechnungsart.wirksam(null, Wohnform.miete), Abrechnungsart.beides);
    expect(Abrechnungsart.wirksam('hausgeld', Wohnform.miete), Abrechnungsart.beides);
    expect(
      Abrechnungsart.wirksam('heizkosten', Wohnform.eigentumswohnung),
      Abrechnungsart.hausgeld,
    );
    expect(const Eckdaten(art: 'heizkosten').wirksameArt, Abrechnungsart.heizkosten);
  });

  test('„beides“ und die Einzelarten erfüllen einander, die Einzelarten nicht', () {
    const beides = Abrechnungsart.beides;
    const betrieb = Abrechnungsart.betriebskosten;
    const heizung = Abrechnungsart.heizkosten;
    for (final (a, b, erfuellt) in [
      (beides, betrieb, true),
      (betrieb, beides, true),
      (beides, heizung, true),
      (heizung, beides, true),
      (betrieb, heizung, false),
      (heizung, betrieb, false),
      (beides, Abrechnungsart.hausgeld, false),
      (Abrechnungsart.hausgeld, beides, false),
      (beides, Abrechnungsart.hauskosten, false),
    ]) {
      expect(a.erfuellt(b), erfuellt, reason: '$a, $b');
    }
    for (final a in Abrechnungsart.values) {
      expect(a.erfuellt(a), isTrue);
    }
  });

  test('Zeitanteil: Leeres und Unbekanntes ist leer', () {
    expect(Zeitanteil.von('anteilig'), Zeitanteil.anteilig);
    expect(Zeitanteil.von('voll'), Zeitanteil.voll);
    for (final text in [null, '', 'monatsanteile']) {
      expect(Zeitanteil.von(text), isNull);
    }
  });
}
