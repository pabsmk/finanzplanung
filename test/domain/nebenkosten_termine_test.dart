// Die Termine der Abrechnungen: wann es sie gibt, wie sie heißen und was
// daneben steht.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

final _stichtag = datum(2027, 1, 5);

/// Eine gemietete Abrechnung über das ganze [jahr].
Nebenkostenabrechnung _miete(
  int id,
  int jahr, {
  DateTime? zugang,
  double? laut,
  String? art,
  int? berichtigt,
  int? wohnung = 1,
  DateTime? einwendung,
  DateTime? erledigt,
  DateTime? von,
  DateTime? bis,
  List<Kostenposition> positionen = const [],
}) =>
    abrechnung(
      id,
      Eckdaten(
        von: von ?? datum(jahr, 1, 1),
        bis: bis ?? datum(jahr, 12, 31),
        erhaltenAm: zugang,
        ergebnisLautAbrechnung: laut,
        art: art,
        einwendungAm: einwendung,
        erledigtAm: erledigt,
      ),
      positionen: positionen,
      wohnung: wohnung,
      berichtigt: berichtigt,
    );

Nebenkostenabrechnung _hausgeld(int id, int jahr, DateTime? beschluss, {int? berichtigt}) =>
    abrechnung(
      id,
      Eckdaten(
        wohnform: Wohnform.eigentumswohnung,
        von: datum(jahr, 1, 1),
        bis: datum(jahr, 12, 31),
        beschlussAm: beschluss,
      ),
      berichtigt: berichtigt,
    );

final _eine = [wohnung(1, 'Wohnung')];
final _zwei = [wohnung(1, 'Wohnung'), wohnung(2, 'Ferienhaus')];

List<Nebenkostentermin> _termine(
  List<Nebenkostenstand> alle, {
  List<Wohnungsangaben>? wohnungen,
  DateTime? stichtag,
}) =>
    nebenkostentermine(alle: alle, wohnungen: wohnungen ?? _eine, stichtag: stichtag ?? _stichtag);

List<Nebenkostentermin> _pruefungen(
  List<Nebenkostenstand> alle, {
  List<Wohnungsangaben>? wohnungen,
}) =>
    [
      for (final t in _termine(alle, wohnungen: wohnungen))
        if (t.art != Nebenkostenterminart.abrechnungszugang) t,
    ];

List<Nebenkostentermin> _zugaenge(
  List<Nebenkostenstand> alle, {
  List<Wohnungsangaben>? wohnungen,
  DateTime? stichtag,
}) =>
    [
      for (final t in _termine(alle, wohnungen: wohnungen, stichtag: stichtag))
        if (t.art == Nebenkostenterminart.abrechnungszugang) t,
    ];

void main() {
  group('Einwendungsfrist', () {
    test('eine Abrechnung: kurzer Titel, leere Kennung', () {
      final t = _pruefungen([_miete(1, 2025, zugang: datum(2026, 10, 15))]).single;
      expect(t.art, Nebenkostenterminart.einwendungsfrist);
      expect(t.bezeichnung, 'Einwendungsfrist Nebenkostenabrechnung');
      expect((t.abrechnungId, t.wohnungId), (1, 1));
      expect((t.tag, t.anlass), (datum(2027, 10, 15), datum(2027, 10, 15)));
      expect((t.kennung, t.toleranzTage, t.zusatz), ('', 0, null));
      expect(t.bleibtUeberfaellig, isFalse);
      expect(t.hinweise, [textEinwendungsfrist, textOhneGewaehr]);
      expect(t.nachDemHaken, textNachHakenPruefung);
    });

    test('am Wochenende mit Zusatz, Toleranz und weiterem Absatz', () {
      final t = _pruefungen([_miete(1, 2025, zugang: datum(2026, 12, 25))]).single;
      expect(t.tag, datum(2027, 12, 25));
      expect(t.toleranzTage, 2);
      expect(t.zusatz, 'Kann sich auf Montag, 27.12.2027 verschieben');
      expect(t.hinweise, [textEinwendungsfrist, textWochenende, textOhneGewaehr]);
      final erhoben = _miete(
        1,
        2025,
        zugang: datum(2026, 12, 25),
        einwendung: datum(2027, 1, 2),
      );
      expect(
        _pruefungen([erhoben]).single.zusatz,
        'Einwendung erhoben · kann sich auf Montag, 27.12.2027 verschieben',
      );
      // Nach dem nächsten Werktag gibt es nichts mehr zu verschieben.
      String? zusatz(DateTime stichtag) => _termine([erhoben], stichtag: stichtag).first.zusatz;
      expect(zusatz(datum(2027, 12, 27)), contains('verschieben'));
      expect(zusatz(datum(2027, 12, 28)), 'Einwendung erhoben');
    });

    test('ab zwei Abrechnungen mit Art und Jahr, ab zwei Wohnungen mit Namen', () {
      final alle = [
        _miete(1, 2025, zugang: datum(2026, 10, 15), wohnung: 2),
        _miete(2, 2025, zugang: datum(2026, 11, 2), art: 'heizkosten'),
        abrechnung(3, Eckdaten(erhaltenAm: datum(2026, 11, 3), art: 'betriebskosten')),
      ];
      expect([for (final t in _pruefungen(alle)) t.bezeichnung], [
        'Einwendungsfrist Heizkostenabrechnung 2025',
        'Einwendungsfrist Betriebskostenabrechnung ohne Zeitraum',
        'Einwendungsfrist Nebenkostenabrechnung 2025',
      ]);
      final mitNamen = _pruefungen(alle, wohnungen: _zwei);
      expect([for (final t in mitNamen) t.bezeichnung], [
        'Einwendungsfrist Heizkostenabrechnung 2025 – Wohnung',
        'Einwendungsfrist Betriebskostenabrechnung ohne Zeitraum – Wohnung',
        'Einwendungsfrist Nebenkostenabrechnung 2025 – Ferienhaus',
      ]);
      expect([for (final t in mitNamen) t.zusatz], ['Wohnung', 'Wohnung', 'Ferienhaus']);
      expect([for (final t in mitNamen) t.kennung], ['2', '3', '']);
    });

    test('auch eine unlesbare Abrechnung macht den Titel genauer', () {
      final alle = [_miete(1, 2025, zugang: datum(2026, 10, 15)), unlesbar(2)];
      expect(
        _pruefungen(alle).single.bezeichnung,
        'Einwendungsfrist Nebenkostenabrechnung 2025',
      );
    });

    test('gleiche Art und gleiches Jahr ohne Verweis: Zeitraum statt Jahr', () {
      final alle = [
        _miete(1, 2026,
            zugang: datum(2026, 10, 15), art: 'heizkosten', bis: datum(2026, 6, 30)),
        _miete(2, 2026,
            zugang: datum(2026, 11, 2), art: 'heizkosten', von: datum(2026, 7, 1)),
      ];
      expect([for (final t in _pruefungen(alle)) t.bezeichnung], [
        'Einwendungsfrist Heizkostenabrechnung 01.01.2026–30.06.2026',
        'Einwendungsfrist Heizkostenabrechnung 01.07.2026–31.12.2026',
      ]);
    });

    test('nach einer Berichtigung bleiben beide Termine', () {
      final zwei = [
        _miete(1, 2026, zugang: datum(2027, 6, 15)),
        _miete(2, 2026, zugang: datum(2027, 11, 20), berichtigt: 1),
      ];
      final termine = _pruefungen(zwei);
      expect([for (final t in termine) t.tag], [datum(2028, 6, 15), datum(2028, 11, 20)]);
      expect([for (final t in termine) t.bezeichnung], [
        'Einwendungsfrist Nebenkostenabrechnung 2026 (ursprüngliche Abrechnung)',
        'Einwendungsfrist Nebenkostenabrechnung 2026 (berichtigte Abrechnung)',
      ]);
      expect([for (final t in termine) t.zusatz], [
        'Ursprüngliche Abrechnung',
        'Berichtigte Abrechnung',
      ]);
      final drei = _pruefungen([
        ...zwei,
        _miete(3, 2026, zugang: datum(2027, 12, 1), berichtigt: 2),
      ]);
      expect([for (final t in drei) t.bezeichnung], [
        'Einwendungsfrist Nebenkostenabrechnung 2026 (ursprüngliche Abrechnung)',
        'Einwendungsfrist Nebenkostenabrechnung 2026 (berichtigte Abrechnung vom 20.11.2027)',
        'Einwendungsfrist Nebenkostenabrechnung 2026 (berichtigte Abrechnung vom 01.12.2027)',
      ]);
    });

    test('erledigt gibt es keinen Termin, der Titel bleibt abrufbar', () {
      final alle = [
        _miete(1, 2025, zugang: datum(2026, 10, 15), erledigt: datum(2026, 12, 1)),
        _miete(2, 2024),
        unlesbar(3),
      ];
      expect(_pruefungen(alle), isEmpty);
      expect(
        prueftitel(1, alle: alle, wohnungen: _eine),
        'Einwendungsfrist Nebenkostenabrechnung 2025',
      );
      for (final id in [2, 3, 9]) {
        expect(prueftitel(id, alle: alle, wohnungen: _eine), isNull);
      }
    });

    test('Titel in der Liste und einzeln stimmen überein', () {
      final alle = [
        _miete(1, 2025, zugang: datum(2026, 10, 15), wohnung: 2),
        _miete(2, 2025, zugang: datum(2026, 11, 2), berichtigt: 1, wohnung: 2),
        _hausgeld(3, 2025, datum(2026, 12, 3)),
      ];
      final termine = _pruefungen(alle, wohnungen: _zwei);
      expect(termine, hasLength(3));
      for (final t in termine) {
        expect(prueftitel(t.abrechnungId!, alle: alle, wohnungen: _zwei), t.bezeichnung);
      }
    });
  });

  group('Beschluss', () {
    test('eine Abrechnung', () {
      final t = _termine([_hausgeld(1, 2026, datum(2027, 5, 20))]).single;
      expect(t.art, Nebenkostenterminart.beschlussPruefen);
      expect(t.bezeichnung, 'Beschluss zur Jahresabrechnung prüfen');
      expect((t.tag, t.anlass), (datum(2027, 6, 21), datum(2027, 5, 20)));
      expect((t.kennung, t.toleranzTage), ('1', 0));
      expect(t.bleibtUeberfaellig, isFalse);
      expect(t.zusatz, 'Klage bis 21.06.2027, Begründung bis 20.07.2027');
      expect(t.hinweise, [
        klagefristText(datum(2027, 5, 20), stichtag: _stichtag),
        textOhneGewaehr,
      ]);
      expect(t.nachDemHaken, textNachHakenPruefung);
    });

    test('ab zwei mit Jahr, Fassung und Wohnung; ohne Beschluss keiner', () {
      final alle = [
        _hausgeld(1, 2026, datum(2027, 5, 20)),
        _hausgeld(2, 2026, datum(2027, 9, 2), berichtigt: 1),
        _hausgeld(3, 2027, null),
      ];
      final termine = _termine(alle, wohnungen: _zwei);
      expect([for (final t in termine) t.bezeichnung], [
        'Beschluss zur Jahresabrechnung 2026 prüfen (ursprüngliche Abrechnung) – Wohnung',
        'Beschluss zur Jahresabrechnung 2026 prüfen (berichtigte Abrechnung) – Wohnung',
      ]);
      expect(
        termine.last.zusatz,
        'Wohnung · berichtigte Abrechnung · Klage bis 04.10.2027, Begründung bis 02.11.2027',
      );
    });
  });

  group('muss zugehen bis', () {
    test('erwarteter Zeitraum', () {
      final alle = [_miete(1, 2025, laut: 10)];
      final t = _zugaenge(alle).single;
      expect(t.bezeichnung, 'Nebenkostenabrechnung 2026 muss zugehen bis');
      expect((t.abrechnungId, t.wohnungId), (null, 1));
      expect((t.tag, t.anlass), (datum(2027, 12, 31), datum(2027, 12, 31)));
      expect((t.kennung, t.toleranzTage, t.zusatz), ('1/beides', 0, null));
      expect(t.bleibtUeberfaellig, isTrue);
      expect(t.hinweise, [textZugangsfrist, textOhneGewaehr]);
      expect(t.nachDemHaken, textNachHakenZugang);
      final mitNamen = _zugaenge(alle, wohnungen: _zwei).single;
      expect(mitNamen.bezeichnung, 'Nebenkostenabrechnung 2026 (Wohnung) muss zugehen bis');
      expect(mitNamen.zusatz, 'Wohnung');
    });

    test('verschoben und überfällig', () {
      final alle = [_miete(1, 2026, laut: 10)];
      final vorher = _zugaenge(alle, stichtag: datum(2029, 1, 2)).first;
      expect(vorher.tag, datum(2028, 12, 31));
      expect(vorher.toleranzTage, 2);
      expect(vorher.zusatz, 'Kann sich auf Dienstag, 02.01.2029 verschieben');
      expect(vorher.hinweise, [textZugangsfrist, textWochenende, textOhneGewaehr]);
      final danach = _zugaenge(alle, stichtag: datum(2029, 1, 3)).first;
      expect(danach.zusatz, 'Keine Abrechnung eingetragen');
      expect(danach.hinweise, [
        'Für diesen Zeitraum ist keine Abrechnung eingetragen, obwohl die Frist nach dieser '
            'Rechnung abgelaufen ist. Welche Rechte daraus folgen, hängt unter anderem davon '
            'ab, ob das Mietverhältnis noch läuft.',
        textWochenende,
        textOhneGewaehr,
      ]);
    });

    test('ab dem Einzug angenommen', () {
      final wohnungen = [wohnung(1, 'Wohnung', einzug: datum(2026, 9, 15))];
      final t = _zugaenge(const [], wohnungen: wohnungen).single;
      expect(t.zusatz, 'Zeitraum angenommen: 15.09.2026–31.12.2026');
      expect(t.hinweise, [textZugangsfrist, textZeitraumAngenommen, textOhneGewaehr]);
      final spaeter = _zugaenge(const [], wohnungen: wohnungen, stichtag: datum(2028, 1, 1));
      expect([for (final t in spaeter) t.zusatz], [
        'Keine Abrechnung eingetragen · Zeitraum angenommen: 15.09.2026–31.12.2026',
        'Zeitraum angenommen: 01.01.2027–31.12.2027 · '
            'kann sich auf Dienstag, 02.01.2029 verschieben',
      ]);
    });

    test('eine angelegte geht dem erwarteten Zeitraum vor, ohne Ablauf', () {
      final alle = [_miete(1, 2025, laut: 10), _miete(2, 2026)];
      final t = _zugaenge(alle).single;
      expect((t.abrechnungId, t.kennung, t.anlass), (2, '1/beides', datum(2027, 12, 31)));
      final spaet = _zugaenge(alle, stichtag: datum(2029, 3, 1));
      expect(spaet.first.abrechnungId, 2);
      expect(spaet.first.zusatz, 'Abrechnung ohne Zugang eingetragen');
      expect(
        spaet.first.hinweise.first,
        'Die Frist ist nach dieser Rechnung abgelaufen. '
        'Trag ein, wann du die Abrechnung bekommen hast.',
      );
      expect({for (final t in spaet) (t.kennung, t.anlass)}, hasLength(spaet.length));
    });

    test('liegt die Abrechnung vor, gibt es keinen Termin', () {
      for (final alle in [
        [_miete(1, 2026, zugang: datum(2027, 1, 3))],
        [_miete(1, 2026, laut: 0)],
        [
          _miete(1, 2026, positionen: [position(100)]),
        ],
        [
          _miete(
            1,
            2026,
            positionen: [position(100, schluessel: Umlageschluessel.miteigentumsanteile)],
          ),
        ],
        [_miete(1, 2026, laut: 5), _miete(2, 2026, berichtigt: 1)],
        [_hausgeld(1, 2026, null)],
      ]) {
        expect(_zugaenge(alle), isEmpty);
      }
      expect(_zugaenge([_miete(1, 2026, positionen: [position(0)])]), hasLength(1));
      expect(_zugaenge([_miete(1, 2026, erledigt: datum(2027, 1, 2))]), hasLength(1));
    });

    test('bei einer Pauschale bleibt nur, was angelegt ist', () {
      final wohnungen = [wohnung(1, 'Wohnung', pauschale: true)];
      final alle = [_miete(1, 2025, zugang: datum(2026, 10, 15), laut: 5)];
      expect(
        [for (final t in _termine(alle, wohnungen: wohnungen)) t.art],
        [Nebenkostenterminart.einwendungsfrist],
      );
    });

    test('nach einem Auszug: Frist davor oder danach', () {
      for (final (auszug, wort) in [
        (datum(2026, 12, 31), 'vor'),
        (datum(2026, 12, 30), 'nach'),
        (datum(2027, 1, 2), 'vor'),
      ]) {
        final t = _zugaenge(
          [_miete(1, 2024, laut: 5)],
          wohnungen: [wohnung(1, 'Wohnung', auszug: auszug)],
        ).firstWhere((t) => t.tag == datum(2026, 12, 31));
        expect(t.hinweise.first, contains('Die Frist endete $wort deinem Auszug;'));
      }
    });

    test('ohne Wohnung steht 0 in der Kennung', () {
      final t = _zugaenge([_miete(1, 2026, wohnung: null)]).single;
      expect(t.kennung, '0/beides');
      expect(t.wohnungId, isNull);
    });
  });

  test('Reihenfolge: Einwendungen, Beschlüsse, Zugang; Wohnungen, dann Nummern', () {
    final alle = [
      _miete(1, 2025, zugang: datum(2026, 11, 2), wohnung: null),
      _miete(2, 2025, zugang: datum(2026, 11, 2), wohnung: 2),
      _hausgeld(3, 2025, datum(2026, 12, 3)),
      _miete(4, 2025, zugang: datum(2026, 11, 2)),
      _miete(5, 2026, art: 'heizkosten'),
    ];
    final wohnungen = [wohnung(2, 'Ferienhaus'), wohnung(1, 'Wohnung')];
    expect([for (final t in _termine(alle, wohnungen: wohnungen)) (t.art.name, t.abrechnungId)], [
      ('einwendungsfrist', 2),
      ('einwendungsfrist', 4),
      ('einwendungsfrist', 1),
      ('beschlussPruefen', 3),
      ('abrechnungszugang', 5),
      ('abrechnungszugang', null),
      ('abrechnungszugang', null),
    ]);
  });
}
