// Welche früher geteilten Einträge sich zu einem Eintrag mit Betragsverlauf
// zusammenführen lassen – ohne Datenbank.
import 'package:finanzplanung/domain/posten/zusammenfuehren.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Pruefposten posten(
    int id, {
    String bezeichnung = 'Warmmiete',
    String kategorie = 'Wohnen',
    String? kostenart = 'Fix',
    String intervall = 'monatlich',
    double betrag = 1050,
    DateTime? beginn,
    DateTime? ende,
    int staende = 0,
    bool ruhend = false,
  }) =>
      (
        tabelle: 'ausgaben',
        id: id,
        bezeichnung: bezeichnung,
        kategorie: kategorie,
        kostenart: kostenart,
        intervall: intervall,
        betrag: betrag,
        beginn: beginn,
        ende: ende,
        staende: staende,
        ruhend: ruhend,
      );

  /// Die Warmmiete, zweimal mit „Betrag ändern ab …“ geteilt.
  List<Pruefposten> warmmiete({
    Pruefposten Function(Pruefposten p)? zweites,
    Pruefposten Function(Pruefposten p)? drittes,
  }) {
    final b = posten(2,
        betrag: 1086.86, beginn: DateTime.utc(2025, 7), ende: DateTime.utc(2026, 10, 31));
    final c = posten(3, betrag: 1127.51, beginn: DateTime.utc(2026, 11));
    return [
      posten(1, beginn: DateTime.utc(2024), ende: DateTime.utc(2025, 6, 30)),
      zweites == null ? b : zweites(b),
      drittes == null ? c : drittes(c),
    ];
  }

  Pruefposten mit(
    Pruefposten p, {
    String? kategorie,
    String? kostenart,
    DateTime? beginn,
    DateTime? ende,
    bool? ruhend,
    int? staende,
  }) =>
      posten(
        p.id,
        bezeichnung: p.bezeichnung,
        kategorie: kategorie ?? p.kategorie,
        kostenart: kostenart ?? p.kostenart,
        intervall: p.intervall,
        betrag: p.betrag,
        beginn: beginn ?? p.beginn,
        ende: ende ?? p.ende,
        staende: staende ?? p.staende,
        ruhend: ruhend ?? p.ruhend,
      );

  List<List<int>> ids(List<List<Pruefposten>> ketten) => [
        for (final k in ketten) [for (final p in k) p.id],
      ];

  test('eine Kette aus drei Gliedern lässt sich zusammenführen, in Kettenreihenfolge', () {
    final [a, b, c] = warmmiete();

    expect(ids(zusammenfuehrbareKetten([c, a, b])), [
      [1, 2, 3],
    ]);
  });

  test('eigene Betragsänderungen der Glieder hindern nicht, solange sie zählen', () {
    final ketten = zusammenfuehrbareKetten(warmmiete(
      zweites: (p) => mit(p, staende: 1),
      drittes: (p) => mit(p, staende: 2),
    ));

    expect(ids(ketten), [
      [1, 2, 3],
    ]);
    expect(ketten.single.map((p) => p.staende), [0, 1, 2]);
  });

  test('ein Glied mit anderer Kategorie verhindert das Zusammenführen', () {
    expect(
      zusammenfuehrbareKetten(warmmiete(drittes: (p) => mit(p, kategorie: 'Wohnung'))),
      isEmpty,
    );
  });

  test('ein Glied mit anderer Kostenart verhindert das Zusammenführen', () {
    expect(
      zusammenfuehrbareKetten(warmmiete(zweites: (p) => mit(p, kostenart: 'Variabel'))),
      isEmpty,
    );
  });

  test('ein späteres Glied, das nicht am Monatsersten beginnt, verhindert das Zusammenführen',
      () {
    final kette = [
      posten(1, beginn: DateTime.utc(2024), ende: DateTime.utc(2025, 7, 14)),
      posten(2, betrag: 1086.86, beginn: DateTime.utc(2025, 7, 15)),
    ];

    expect(zusammenfuehrbareKetten(kette), isEmpty);
    // Ein erstes Glied darf an jedem Tag beginnen.
    final [a, b, c] = warmmiete();
    expect(ids(zusammenfuehrbareKetten([mit(a, beginn: DateTime.utc(2024, 1, 15)), b, c])), [
      [1, 2, 3],
    ]);
  });

  test('ein Glied, das vor seinem Beginn endet, verhindert das Zusammenführen', () {
    final kette = [
      posten(1, beginn: DateTime.utc(2024), ende: DateTime.utc(2025, 6, 30)),
      posten(2,
          betrag: 1086.86, beginn: DateTime.utc(2025, 7), ende: DateTime.utc(2025, 3, 31)),
    ];

    expect(zusammenfuehrbareKetten(kette), isEmpty);
  });

  test('ein Glied mit einer Betragsänderung, die nicht zählt, verhindert das Zusammenführen',
      () {
    expect(
      zusammenfuehrbareKetten(warmmiete(zweites: (p) => mit(p, staende: 1, ruhend: true))),
      isEmpty,
    );
  });

  test('ein einzelner Eintrag ist keine Kette', () {
    expect(zusammenfuehrbareKetten([posten(1, beginn: DateTime.utc(2024))]), isEmpty);
    expect(zusammenfuehrbareKetten(const []), isEmpty);
  });

  test('nur die zusammenführbaren Ketten kommen, jede für sich', () {
    final strom = [
      posten(11,
          bezeichnung: 'Strom',
          kategorie: 'Energie',
          betrag: 80,
          beginn: DateTime.utc(2025),
          ende: DateTime.utc(2025, 12, 31)),
      posten(12,
          bezeichnung: 'Strom', kategorie: 'Energie', betrag: 95, beginn: DateTime.utc(2026)),
    ];
    final gas = [
      posten(21, bezeichnung: 'Gas', kategorie: 'Energie', ende: DateTime.utc(2025, 12, 31)),
      posten(22, bezeichnung: 'Gas', kategorie: 'Energie', kostenart: 'Variabel',
          beginn: DateTime.utc(2026)),
    ];

    expect(ids(zusammenfuehrbareKetten([...warmmiete(), ...gas, ...strom])), [
      [1, 2, 3],
      [11, 12],
    ]);
  });
}
