// Aus den Terminen der Nebenkosten werden Einträge der Terminliste.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/domain/termine/abrechnungstermine.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

Nebenkostenabrechnung _miete(int id, int jahr, {DateTime? zugang}) => abrechnung(
      id,
      Eckdaten(von: datum(jahr, 1, 1), bis: datum(jahr, 12, 31), erhaltenAm: zugang),
    );

List<Nebenkostentermin> _termine(
  List<Nebenkostenstand> alle, {
  DateTime? stichtag,
  List<Wohnungsangaben>? wohnungen,
}) =>
    nebenkostentermine(
      alle: alle,
      wohnungen: wohnungen ?? [wohnung(1, 'Wohnung')],
      stichtag: stichtag ?? datum(2027, 1, 5),
    );

void main() {
  test('jedes Feld kommt an', () {
    final zwei = [wohnung(1, 'Wohnung'), wohnung(2, 'Ferienhaus')];
    final termine = _termine(
      [
        _miete(1, 2025, zugang: datum(2026, 10, 15)),
        _miete(2, 2026),
        abrechnung(
          3,
          Eckdaten(
            wohnform: Wohnform.eigentumswohnung,
            von: datum(2025, 1, 1),
            bis: datum(2025, 12, 31),
            beschlussAm: datum(2027, 1, 4),
          ),
          wohnung: 2,
        ),
      ],
      wohnungen: zwei,
    );
    final eintraege = eintraegeAusNebenkosten(termine);
    expect([for (final t in termine) t.art], [
      Nebenkostenterminart.einwendungsfrist,
      Nebenkostenterminart.beschlussPruefen,
      Nebenkostenterminart.abrechnungszugang,
    ]);
    for (final (i, t) in termine.indexed) {
      final e = eintraege[i];
      expect(e.quelle, Terminquelle.nebenkosten);
      expect(e.bereich, 'Nebenkosten');
      expect(e.art, terminartVon(t.art));
      expect(
        (e.datum, e.bezeichnung, e.kennung ?? '', e.anlass),
        (t.tag, t.bezeichnung, t.kennung, anlassText(t.anlass)),
      );
      expect((e.toleranzTage, e.zusatz), (t.toleranzTage, t.zusatz));
      expect((e.abrechnungId, e.wohnungId), (t.abrechnungId, t.wohnungId));
      expect(e.hinweis, t.hinweise.join('\n\n'));
      expect(e.art!.ohneRueckschau, t.bleibtUeberfaellig, reason: '${t.art}');
      expect(e.art!.abhakbar, isTrue);
    }
    expect(eintraege.last.nachDemHaken, textNachHakenZugang);
    expect(eintraege.first.hinweis, endsWith(textOhneGewaehr));
  });

  test('die erste Abrechnung hat keine Kennung, jede andere ihre Nummer', () {
    final eintraege = eintraegeAusNebenkosten(_termine([
      _miete(1, 2025, zugang: datum(2026, 10, 15)),
      _miete(2, 2024, zugang: datum(2026, 11, 20)),
    ]));
    expect(eintraege.first.kennung, isNull);
    expect(eintraege[1].kennung, '2');
    expect(
      [for (final e in eintraege) if (e.art == Terminart.abrechnungszugang) e.kennung],
      ['1/beides'],
    );
    expect(eintraege.first.schluessel, terminschluessel((
      art: Nebenkostenterminart.einwendungsfrist,
      kennung: '',
      tag: datum(2027, 10, 15),
      anlass: datum(2027, 10, 15),
    )));
  });

  test('der Schlüssel eines Beschlusses trägt immer die Nummer und den Beschlusstag', () {
    final e = eintraegeAusNebenkosten(_termine([
      abrechnung(
        1,
        Eckdaten(
          wohnform: Wohnform.eigentumswohnung,
          von: datum(2025, 1, 1),
          bis: datum(2025, 12, 31),
          beschlussAm: datum(2026, 12, 21),
        ),
      ),
    ])).firstWhere((e) => e.art == Terminart.beschlussPruefen);
    expect(e.schluessel, (
      art: Terminart.beschlussPruefen,
      kennung: '1',
      anlass: '2026-12-21',
    ));
    expect(e.toleranzTage, 0);
  });

  test('Toleranz bis zum nächsten Werktag', () {
    int frist(DateTime zugang) => eintraegeAusNebenkosten(
          _termine([_miete(1, 2025, zugang: zugang)]),
        ).first.toleranzTage;
    // Fr, 15.10.2027.
    expect(frist(datum(2026, 10, 15)), 0);
    // Sa, 25.12.2027, dann Mo, 27.12.2027.
    expect(frist(datum(2026, 12, 25)), 2);
    // So, 31.12.2028 und Neujahr, dann Di, 02.01.2029.
    final zugang = eintraegeAusNebenkosten(
      _termine([_miete(1, 2027)], stichtag: datum(2028, 6, 1)),
    ).singleWhere((e) => e.art == Terminart.abrechnungszugang);
    expect((zugang.datum, zugang.toleranzTage), (datum(2028, 12, 31), 2));
  });
}
