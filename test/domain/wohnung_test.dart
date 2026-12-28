import 'package:finanzplanung/domain/nebenkosten/nebenkostenbegriffe.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

Wohnungseingabe _eingabe({
  String name = 'Wohnung',
  Wohnform nutzung = Wohnform.miete,
  double? flaeche,
  int? personen,
  double? quote,
  double? eigen,
  double? gesamt,
  bool selbst = true,
  bool hauptsaechlich = false,
  bool pauschale = false,
  DateTime? einzug,
}) =>
    Wohnungseingabe(
      name: name,
      nutzung: nutzung,
      wohnflaeche: flaeche,
      personen: personen,
      quote: quote,
      meaEigen: eigen,
      meaGesamt: gesamt,
      selbstBewohnt: selbst,
      hauptsaechlich: hauptsaechlich,
      pauschale: pauschale,
      eingezogenAm: einzug,
    );

Abrechnungsangaben _abrechnung({
  int id = 1,
  Wohnform nutzung = Wohnform.miete,
  double flaeche = 64,
  double flaecheHaus = 0,
  int personen = 2,
  int personenHaus = 3,
  double? quote,
  double? eigen,
  double? gesamt,
  DateTime? bis,
}) =>
    (
      id: id,
      nutzung: nutzung,
      wohnflaeche: flaeche,
      wohnflaecheHaus: flaecheHaus,
      personen: personen,
      personenHaus: personenHaus,
      quote: quote,
      meaEigen: eigen,
      meaGesamt: gesamt,
      bis: bis,
      bezeichnung: 'Heizkosten 2025',
      festgehalten35a: false,
      offene35a: false,
    );

void main() {
  const miete = Wohnform.miete;
  const haus = Wohnform.eigenheim;
  const etw = Wohnform.eigentumswohnung;

  test('das Wort für Überschriften folgt der Nutzung', () {
    expect(
      [for (final n in Wohnform.values) Wohnung(id: 1, name: 'x', nutzung: n).gattung],
      ['Wohnung', 'Haus', 'Wohnung'],
    );
    expect([for (final n in Wohnform.values) Wohnung(id: 1, name: 'x', nutzung: n).istGemietet],
        [true, false, false]);
  });

  test('ein Anteil zählt nur bei Eigentum und nur zwischen 0 und dem Ganzen', () {
    double? wirksam(Wohnform nutzung, double? quote) =>
        Wohnung(id: 1, name: 'x', nutzung: nutzung, quote: quote).wirksameQuote;
    expect(wirksam(haus, 0.5), 0.5);
    expect(wirksam(etw, 1 / 3), 1 / 3);
    expect(wirksam(miete, 0.5), null);
    for (final q in [null, 0.0, -0.5, 1.0, 1.5, double.nan]) {
      expect(wirksam(haus, q), null, reason: '$q');
    }
  });

  test('am letzten Tag läuft eine Wohnung noch, gilt aber schon als beendet', () {
    final beendet = Wohnung(id: 1, name: 'x', beendetAm: _tag(2026, 12, 31));
    expect(beendet.istBeendet, true);
    expect(beendet.laeuftAm(_tag(2026, 12, 30)), true);
    expect(beendet.laeuftAm(_tag(2026, 12, 31)), true);
    expect(beendet.laeuftAm(_tag(2027, 1, 1)), false);
    const laeuft = Wohnung(id: 1, name: 'x');
    expect((laeuft.istBeendet, laeuft.laeuftAm(_tag(2050, 1, 1))), (false, true));
  });

  test('leer wird, was zur Nutzung nicht passt', () {
    (bool, double?, double?, double?) felder(Wohnform nutzung) {
      final b = _eingabe(nutzung: nutzung, quote: 0.5, eigen: 87, gesamt: 1000, pauschale: true)
          .bereinigt();
      return (b.pauschale, b.quote, b.meaEigen, b.meaGesamt);
    }

    expect(felder(miete), (true, null, null, null));
    expect(felder(haus), (false, 0.5, null, null));
    expect(felder(etw), (false, 0.5, 87.0, 1000.0));
  });

  test('Name ohne Rand, Einzug ohne Uhrzeit, das Ganze ist leer', () {
    final b = _eingabe(
      name: '  Ferienhaus ',
      nutzung: haus,
      quote: 1 - 1e-10,
      selbst: false,
      hauptsaechlich: true,
      einzug: DateTime(2026, 5, 1, 14, 30),
    ).bereinigt();
    expect((b.name, b.quote, b.eingezogenAm), ('Ferienhaus', null, _tag(2026, 5, 1)));
    expect(b.hauptsaechlich, false, reason: 'dort wohnt der Haushalt nicht selbst');
    expect(_eingabe(hauptsaechlich: true).bereinigt().hauptsaechlich, true);
  });

  test('jeder Fehler hat seinen Text, der erste gilt', () {
    expect(wohnungsfehler(_eingabe()), null);
    expect(wohnungsfehler(_eingabe(name: '  ', flaeche: 0)), 'Der Name fehlt.');
    for (final f in [0.0, -1.0, double.nan, double.infinity]) {
      expect(wohnungsfehler(_eingabe(flaeche: f, personen: 0)),
          'Die Wohnfläche muss größer als 0 sein.');
    }
    expect(wohnungsfehler(_eingabe(personen: 0)), 'Personen im Haushalt: ganze Zahl ab 1.');
    for (final q in [0.0, 1.1, double.nan]) {
      expect(wohnungsfehler(_eingabe(nutzung: haus, quote: q)),
          'Der Anteil muss größer als 0 und höchstens das Ganze sein.');
    }
    const anteile = 'Zu den Miteigentumsanteilen gehören zwei Werte über 0, der eigene höchstens '
        'so groß wie der gesamte.';
    for (final (eigen, gesamt) in [(87.0, null), (null, 1000.0), (0.0, 1000.0), (2.0, 1.0)]) {
      expect(wohnungsfehler(_eingabe(nutzung: etw, eigen: eigen, gesamt: gesamt)), anteile);
    }
    expect(wohnungsfehler(_eingabe(nutzung: etw, quote: 1, eigen: 1, gesamt: 1)), null);

    final einzug = _eingabe(einzug: _tag(2026, 5, 2));
    expect(wohnungsfehler(einzug), null);
    expect(wohnungsfehler(einzug, beendetAm: _tag(2026, 5, 2)), null);
    expect(wohnungsfehler(einzug, beendetAm: _tag(2026, 5, 1)),
        'Der Einzug liegt nach dem letzten Tag.');
  });

  test('Namen sind ohne Rand und Schreibweise eindeutig, auch gegen beendete', () {
    final alle = [
      const Wohnung(id: 1, name: 'Wohnung'),
      Wohnung(id: 2, name: 'Ferienhaus', beendetAm: _tag(2026, 1, 1)),
    ];
    expect(nameVergeben(' wohnung ', alle)?.id, 1);
    expect(nameVergeben('FERIENHAUS', alle)?.id, 2);
    expect(nameVergeben('Wohnung', alle, ausser: 1), null);
    expect(nameVergeben('Haus', alle), null);
  });

  test('der Vorschlag folgt der Nutzung und nimmt die nächste freie Zahl', () {
    expect(namensvorschlag(haus, []), 'Haus');
    expect(namensvorschlag(etw, []), 'Wohnung');
    expect(namensvorschlag(miete, ['Wohnung', 'wohnung 2']), 'Wohnung 3');
    expect(namensvorschlag(haus, ['Wohnung']), 'Haus');
  });

  test('geordnet wird nach Position, dann nach id', () {
    final geordnet = wohnungenGeordnet(const [
      Wohnung(id: 3, name: 'c', position: 1),
      Wohnung(id: 1, name: 'a', position: 2),
      Wohnung(id: 2, name: 'b', position: 1),
    ]);
    expect(geordnet.map((w) => w.id), [2, 3, 1]);
  });

  test('hauptsächlich bewohnt ist die erste laufende, selbst bewohnte mit dem Merkmal', () {
    Wohnung w(int id, {bool merkmal = true, bool selbst = true, DateTime? ende}) => Wohnung(
          id: id,
          name: '$id',
          position: 10 - id,
          hauptsaechlich: merkmal,
          selbstBewohnt: selbst,
          beendetAm: ende,
        );
    expect(hauptsaechlicheWohnung([]), null);
    expect(hauptsaechlicheWohnung([w(1, merkmal: false)]), null);
    expect(hauptsaechlicheWohnung([w(1), w(2)])?.id, 2);
    expect(hauptsaechlicheWohnung([w(1), w(2, ende: _tag(2026, 1, 1))])?.id, 1);
    expect(hauptsaechlicheWohnung([w(1), w(2, selbst: false)])?.id, 1);
  });

  test('die Zeile nennt, was angegeben ist', () {
    expect(wohnungszeile(const Wohnung(id: 1, name: 'x')), 'Gemietet');
    expect(
      wohnungszeile(const Wohnung(id: 1, name: 'x', wohnflaeche: 78.5, personen: 2)),
      'Gemietet · 78,5 m² · 2 Personen',
    );
    expect(
      wohnungszeile(
          const Wohnung(id: 1, name: 'x', nutzung: etw, wohnflaeche: 64, quote: 0.5)),
      'Eigentumswohnung · ½ · 64 m²',
    );
    expect(wohnungszeile(const Wohnung(id: 1, name: 'x', nutzung: haus, personen: 1)),
        'Eigenes Haus · 1 Person');
  });

  group('was sich für Abrechnungen ändert', () {
    const alt = Wohnung(
      id: 1,
      name: 'Wohnung',
      nutzung: etw,
      wohnflaeche: 64,
      personen: 2,
      quote: 0.5,
      meaEigen: 87,
      meaGesamt: 1000,
    );
    Wohnungsaenderung nach({
      String name = 'Wohnung',
      Wohnform nutzung = etw,
      double? flaeche = 64,
      int? personen = 2,
      double? quote = 0.5,
      double? eigen = 87,
      double? gesamt = 1000,
    }) =>
        wohnungsaenderung(
          alt,
          _eingabe(
            name: name,
            nutzung: nutzung,
            flaeche: flaeche,
            personen: personen,
            quote: quote,
            eigen: eigen,
            gesamt: gesamt,
          ),
        );

    test('nur der Name oder ein geleertes Feld ist keine Änderung', () {
      expect(nach(name: 'Ferienhaus').leer, true);
      expect(nach(flaeche: null, personen: null, eigen: null, gesamt: null).leer, true);
      expect(nach(quote: 0.5 + 1e-12).leer, true);
    });

    test('jede geänderte Angabe steht für sich', () {
      expect(nach(flaeche: 65).wohnflaeche, 65);
      expect(nach(personen: 3).personen, 3);
      expect(nach(eigen: 90).anteile, (eigen: 90.0, gesamt: 1000.0));
      expect(nach(quote: 1 / 3).quote, (wert: 1 / 3));
      final ganz = nach(quote: null);
      expect((ganz.quote, ganz.leer), ((wert: null), false));
      expect(nach(nutzung: miete).nutzung, miete);
    });

    test('eine Abrechnung mit denselben Angaben ändert sich nicht', () {
      const neu = Wohnungsaenderung(wohnflaeche: 65, personen: 3);
      expect(neu.aendert(_abrechnung()), true);
      expect(neu.aendert(_abrechnung(flaeche: 65, personen: 3)), false);
      const anteile = Wohnungsaenderung(anteile: (eigen: 90, gesamt: 1000));
      expect(anteile.aendert(_abrechnung(eigen: 90, gesamt: 1000)), false);
      expect(anteile.aendert(_abrechnung()), true);
      expect(const Wohnungsaenderung().aendert(_abrechnung()), false);
    });

    test('ein Anteil ändert eine gemietete Abrechnung nicht, außer sie wird Eigentum', () {
      const halb = Wohnungsaenderung(quote: (wert: 0.5));
      expect(halb.aendert(_abrechnung()), false);
      expect(halb.aendert(_abrechnung(nutzung: etw)), true);
      expect(halb.aendert(_abrechnung(nutzung: etw, quote: 0.5)), false);
      const beides = Wohnungsaenderung(nutzung: etw, quote: (wert: 0.5));
      expect(beides.aendert(_abrechnung()), true);
      const ganz = Wohnungsaenderung(quote: (wert: null));
      expect(ganz.aendert(_abrechnung(nutzung: etw, quote: 0.5)), true);
    });
  });

  test('eine Abrechnung übernimmt nur, was zum ganzen Haus passt', () {
    const vier = Wohnungsaenderung(personen: 4);
    const text = 'In der Abrechnung stehen 3 Personen im Haus. Ändere zuerst dort die Angaben.';
    expect(uebernahmehindernis(_abrechnung(), vier), text);
    expect(uebernahmehindernis(_abrechnung(), vier, mitName: true),
        'In „Heizkosten 2025“ stehen 3 Personen im Haus. Ändere zuerst dort die Angaben.');
    expect(uebernahmehindernis(_abrechnung(personenHaus: 1), vier),
        'In der Abrechnung steht 1 Person im Haus. Ändere zuerst dort die Angaben.');
    expect(uebernahmehindernis(_abrechnung(), const Wohnungsaenderung(personen: 3)), null);

    const gross = Wohnungsaenderung(wohnflaeche: 78.5);
    expect(uebernahmehindernis(_abrechnung(flaecheHaus: 60), gross),
        'In der Abrechnung stehen 60 m² für das ganze Haus. Ändere zuerst dort die Angaben.');
    expect(uebernahmehindernis(_abrechnung(), gross), null);
    expect(uebernahmehindernis(_abrechnung(flaecheHaus: 78.5), gross), null);
    expect(
      uebernahmehindernis(
          _abrechnung(flaecheHaus: 60), const Wohnungsaenderung(personen: 4, wohnflaeche: 78.5)),
      text,
      reason: 'Personen kommen zuerst',
    );
  });

  test('ein eigenes Haus prüft nichts, der Wechsel weg davon alles', () {
    const vier = Wohnungsaenderung(personen: 4);
    expect(uebernahmehindernis(_abrechnung(nutzung: haus), vier), null);
    expect(
      uebernahmehindernis(
          _abrechnung(), const Wohnungsaenderung(nutzung: haus, personen: 4)),
      null,
    );
    // Vier von einer Person: Das fiel beim eigenen Haus nie auf.
    expect(
      uebernahmehindernis(
        _abrechnung(nutzung: haus, personen: 4, personenHaus: 1),
        const Wohnungsaenderung(nutzung: miete),
      ),
      'In der Abrechnung steht 1 Person im Haus. Ändere zuerst dort die Angaben.',
    );
    // Schon vorher unstimmig, aber die Änderung hat damit nichts zu tun.
    expect(
      uebernahmehindernis(
        _abrechnung(nutzung: etw, personen: 4),
        const Wohnungsaenderung(quote: (wert: 0.5)),
      ),
      null,
    );
  });

  test('jüngste Abrechnung: alle mit dem spätesten Ende, ohne Ende die letzte', () {
    List<int> ids(List<Abrechnungsangaben> a) => [for (final x in juengsteAbrechnungen(a)) x.id];
    final ende24 = _tag(2024, 12, 31);
    final ende25 = _tag(2025, 12, 31);
    expect(ids([]), isEmpty);
    expect(ids([_abrechnung()]), [1]);
    expect(ids([_abrechnung(id: 5, bis: ende24), _abrechnung(id: 2, bis: ende25)]), [2]);
    expect(
      ids([
        _abrechnung(bis: ende25),
        _abrechnung(id: 2, bis: ende25),
        _abrechnung(id: 3, bis: ende24),
        _abrechnung(id: 4),
      ]),
      [1, 2],
    );
    expect(ids([_abrechnung(id: 7), _abrechnung(id: 4)]), [7]);
  });
}
