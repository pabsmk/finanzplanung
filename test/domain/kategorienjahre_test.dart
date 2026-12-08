import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/jahresabschluss/kategorienjahre.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Kategorieausgabe ausgabe(int jahr, int monat, String? kategorie, double betrag) =>
      (datum: datum(jahr, monat, 15), kategorie: kategorie, betrag: betrag);

  Kategorienjahre rechne(
    List<Kategorieausgabe> ausgaben, {
    List<DateTime>? buchungstage,
    List<String> liste = const ['Wohnen', 'Lebensmittel'],
    int? erstesJahr = 2025,
    int planjahr = 2026,
    bool archiviert = false,
  }) =>
      berechneKategorienjahre(
        ausgaben: ausgaben,
        buchungstage: buchungstage ?? [for (final a in ausgaben) a.datum],
        kategorienliste: liste,
        erstesJahr: erstesJahr,
        planjahr: planjahr,
        planjahrArchiviert: archiviert,
      );

  Kategoriezeile zeile(Kategorienjahre k, String name) =>
      k.zeilen.singleWhere((z) => z.name == name);

  group('Spalten', () {
    test('das Planjahr ist „laufend“, solange es nicht archiviert ist', () {
      final k = rechne([ausgabe(2026, 3, 'Wohnen', 100)], erstesJahr: 2026);
      expect(k.jahre, [(jahr: 2026, untertitel: 'laufend')]);
    });

    test('ein archiviertes Planjahr mit zwölf Monaten hat keinen Untertitel', () {
      final k = rechne(
        [for (var m = 1; m <= 12; m++) ausgabe(2026, m, 'Wohnen', 100)],
        erstesJahr: 2026,
        archiviert: true,
      );
      expect(k.jahre, [(jahr: 2026, untertitel: null)]);
    });

    test('Monate mit Buchungen bestimmen den Untertitel früherer Jahre', () {
      final k = rechne(
        [
          for (var m = 3; m <= 12; m++) ausgabe(2023, m, 'Wohnen', 100),
          ausgabe(2024, 5, 'Wohnen', 100),
          ausgabe(2024, 5, 'Lebensmittel', 30),
        ],
        buchungstage: [
          for (var m = 3; m <= 12; m++) datum(2023, m, 2),
          datum(2024, 5, 2),
          datum(2024, 5, 20),
        ],
        erstesJahr: 2023,
      );
      expect(k.jahre, [
        (jahr: 2023, untertitel: 'nur 10 Monate'),
        (jahr: 2024, untertitel: 'nur 1 Monat'),
        (jahr: 2025, untertitel: 'ohne Buchungen'),
        (jahr: 2026, untertitel: 'laufend'),
      ]);
    });

    test('Zahlungen zählen für die Zahl der Monate nicht', () {
      final k = rechne(
        [ausgabe(2025, 4, kategorieKreditraten, 500), ausgabe(2025, 5, null, 1000)],
        buchungstage: const [],
      );
      expect(k.jahre.first, (jahr: 2025, untertitel: 'ohne Buchungen'));
    });

    test('ein Jahr ohne Daten in der Mitte bekommt eine Spalte', () {
      final k = rechne(
        [ausgabe(2024, 1, 'Wohnen', 100), ausgabe(2026, 1, 'Wohnen', 300)],
        erstesJahr: 2024,
      );
      expect([for (final j in k.jahre) j.jahr], [2024, 2025, 2026]);
      expect(zeile(k, 'Wohnen').werte, [100, 0, 300]);
    });

    test('ohne erstes Jahr gibt es weder Spalten noch Zeilen', () {
      final k = rechne(const [], erstesJahr: null);
      expect(k.jahre, isEmpty);
      expect(k.zeilen, isEmpty);
    });

    test('liegt das erste Jahr nach dem Planjahr, gibt es keine Spalte', () {
      final k = rechne([ausgabe(2027, 1, 'Wohnen', 100)], erstesJahr: 2027);
      expect(k.jahre, isEmpty);
      expect(k.zeilen, isEmpty);
    });

    test('Einträge nach dem Planjahr zählen nicht', () {
      final k = rechne([
        ausgabe(2026, 12, 'Wohnen', 100),
        ausgabe(2027, 1, 'Wohnen', 900),
        ausgabe(2027, 1, 'Reisen', 50),
      ]);
      expect(zeile(k, 'Wohnen').werte, [0, 100]);
      expect(k.zeilen.where((z) => z.name == 'Reisen'), isEmpty);
    });
  });

  group('Zeilen', () {
    test('Liste ohne „Kreditraten“, weitere sortiert, dann die festen Zeilen', () {
      final k = rechne(
        [
          ausgabe(2026, 1, 'Zoo', 10),
          ausgabe(2026, 1, 'bücher2', 10),
          ausgabe(2026, 1, 'Bücher', 10),
          ausgabe(2026, 1, 'Ärzte', 10),
          ausgabe(2026, 1, kategorieKreditraten, 10),
        ],
        liste: const ['Wohnen', kategorieKreditraten, 'Lebensmittel'],
      );
      expect([for (final z in k.zeilen) z.name], [
        'Wohnen',
        'Lebensmittel',
        'Ärzte',
        'Bücher',
        'bücher2',
        'Zoo',
        kategorieKreditraten,
        zeileOhneZuordnung,
        'Summe',
      ]);
      expect([for (final z in k.zeilen) z.art], [
        Kategoriezeilenart.liste,
        Kategoriezeilenart.liste,
        Kategoriezeilenart.weitere,
        Kategoriezeilenart.weitere,
        Kategoriezeilenart.weitere,
        Kategoriezeilenart.weitere,
        Kategoriezeilenart.kreditraten,
        Kategoriezeilenart.ohneZuordnung,
        Kategoriezeilenart.summe,
      ]);
    });

    test('bei gleichem Schlüssel entscheidet der Name', () {
      final k = rechne([ausgabe(2026, 1, 'bar', 1), ausgabe(2026, 1, 'Bar', 1)], liste: const []);
      expect([for (final z in k.zeilen.take(2)) z.name], ['Bar', 'bar']);
    });

    test('eine Kategorie der Liste ohne Daten erscheint mit 0', () {
      final k = rechne([ausgabe(2026, 1, 'Wohnen', 100)]);
      expect(zeile(k, 'Lebensmittel').werte, [0, 0]);
    });

    test('eine weitere Kategorie erscheint nur mit einem Eintrag in einem gezeigten Jahr', () {
      final k = rechne(
        [ausgabe(2023, 1, 'Haustier', 100), ausgabe(2026, 1, 'Wohnen', 100)],
        erstesJahr: 2025,
      );
      expect(k.zeilen.where((z) => z.name == 'Haustier'), isEmpty);
    });

    test('eine weitere Kategorie, deren Beträge sich aufheben, erscheint', () {
      final k = rechne([ausgabe(2026, 1, 'Haustier', 50), ausgabe(2026, 2, 'Haustier', -50)]);
      expect(zeile(k, 'Haustier').art, Kategoriezeilenart.weitere);
      expect(zeile(k, 'Haustier').werte, [0, 0]);
    });
  });

  group('Werte', () {
    test('eine Erstattung mindert, ein negativer Jahreswert bleibt negativ', () {
      final k = rechne([
        ausgabe(2025, 1, 'Lebensmittel', 300),
        ausgabe(2025, 2, 'Lebensmittel', -60),
        ausgabe(2026, 1, 'Wohnen', 50),
        ausgabe(2026, 2, 'Wohnen', -170),
      ]);
      expect(zeile(k, 'Lebensmittel').werte, [closeTo(240, 0.001), 0]);
      expect(zeile(k, 'Wohnen').werte, [0, closeTo(-120, 0.001)]);
    });

    test('die Summe enthält die Sammelzeile ohne Zuordnung', () {
      final k = rechne([
        ausgabe(2026, 1, 'Wohnen', 1000.4),
        ausgabe(2026, 1, kategorieKreditraten, 300),
        ausgabe(2026, 1, null, 5000),
      ]);
      expect(zeile(k, zeileOhneZuordnung).werte, [0, 5000]);
      expect(zeile(k, 'Summe').werte, [0, closeTo(6300.4, 0.001)]);
    });

    test('nullGerundet folgt der gerundeten Anzeige', () {
      expect(nullGerundet(0.49), isTrue);
      expect(nullGerundet(-0.5), isFalse);
      expect(nullGerundet(-0.4), isTrue);
      expect(nullGerundet(0.5), isFalse);
    });

    test('monatsuntertitel', () {
      expect(monatsuntertitel(12), isNull);
      expect(monatsuntertitel(11), 'nur 11 Monate');
      expect(monatsuntertitel(2), 'nur 2 Monate');
      expect(monatsuntertitel(1), 'nur 1 Monat');
      expect(monatsuntertitel(0), 'ohne Buchungen');
    });
  });

  group('Linien', () {
    test('Rang nach Summe, bei Gleichstand nach Tabellenfolge, Farben 0 bis 4', () {
      final k = rechne([
        ausgabe(2026, 1, 'Wohnen', 100),
        ausgabe(2026, 1, 'Lebensmittel', 100),
        ausgabe(2025, 1, kategorieKreditraten, 400),
        ausgabe(2026, 1, null, 9000),
      ]);
      final linien = kategorielinien(k);
      expect([for (final l in linien) l.name], [kategorieKreditraten, 'Wohnen', 'Lebensmittel']);
      expect([for (final l in linien) l.farbindex], [0, 1, 2]);
      expect(linien.first.werte, [400, 0]);
    });

    test('„Übrige“ erst bei mehr als fünf Kandidaten, ohne die Sammelzeile', () {
      final fuenf = rechne([
        for (final (i, k) in ['A', 'B', 'C', 'D', 'E'].indexed) ausgabe(2026, 1, k, 100.0 - i),
        ausgabe(2026, 1, null, 50),
      ], liste: const []);
      expect(kategorielinien(fuenf).length, 5);

      final sieben = rechne([
        for (final (i, k) in ['A', 'B', 'C', 'D', 'E', 'F', 'G'].indexed)
          ausgabe(2026, 1, k, 100.0 - i),
        ausgabe(2025, 1, 'G', 0.5),
        ausgabe(2026, 1, null, 5000),
      ], liste: const []);
      final linien = kategorielinien(sieben);
      expect([for (final l in linien) l.name], ['A', 'B', 'C', 'D', 'E', 'Übrige']);
      expect(linien.last.farbindex, isNull);
      expect(linien.last.werte, [closeTo(0.5, 0.001), closeTo(95 + 94, 0.001)]);
    });

    test('ein Kandidat mit Werten, die angezeigt 0 sind, fällt weg', () {
      final k = rechne([
        ausgabe(2025, 1, 'Wohnen', 0.4),
        ausgabe(2026, 1, 'Wohnen', -0.3),
        ausgabe(2026, 1, 'Lebensmittel', 0.6),
      ]);
      expect([for (final l in kategorielinien(k)) l.name], ['Lebensmittel']);
    });

    test('ohne Spalten gibt es keine Linie', () {
      expect(kategorielinien(rechne(const [], erstesJahr: null)), isEmpty);
    });
  });

  test('für das Planjahr stimmen die Kategorien mit dem Ist des Budgets überein', () {
    final daten = <Kategorieausgabe>[
      ausgabe(2026, 1, 'Wohnen', 1150),
      ausgabe(2026, 2, 'Wohnen', 1150),
      ausgabe(2026, 3, 'Lebensmittel', 412.35),
      ausgabe(2026, 4, 'Lebensmittel', -19.99),
      ausgabe(2026, 5, 'Haustier', 80),
      ausgabe(2026, 6, kategorieKreditraten, 650),
      ausgabe(2025, 6, 'Wohnen', 1100),
      ausgabe(2026, 7, null, 2000),
    ];
    final k = rechne(daten);
    final budget = berechneIstJeMonat(
      jahr: 2026,
      kategorien: const ['Wohnen', 'Lebensmittel'],
      istAusgaben: [
        for (final a in daten)
          if (a.kategorie case final kategorie?)
            (datum: a.datum, kategorie: kategorie, betrag: a.betrag),
      ],
      buchungstage: [for (final a in daten) a.datum],
    );
    for (final z in budget.zeilen) {
      final jahressumme = z.monate.fold<double>(0, (s, m) => s + m);
      expect(zeile(k, z.kategorie).werte.last, closeTo(jahressumme, 0.001), reason: z.kategorie);
    }
    final budgetsumme = budget.zeilen
        .expand((z) => z.monate)
        .fold<double>(0, (s, m) => s + m);
    expect(
      k.zeilen
          .where((z) => z.art.index <= Kategoriezeilenart.kreditraten.index)
          .fold<double>(0, (s, z) => s + z.werte.last),
      closeTo(budgetsumme, 0.001),
    );
  });
}
