// Angaben eines Steuerjahres und die Jahre, die eine Änderung betrifft.
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:flutter_test/flutter_test.dart';

Jahresangaben _angaben({
  Steuerform form = Steuerform.zusammen,
  int kinder = 1,
  String status1 = 'Arbeitnehmer',
  String status2 = 'Rentner',
  bool kirche1 = true,
  bool kirche2 = false,
}) =>
    Jahresangaben(
      form: form,
      kinder: kinder,
      status1: status1,
      status2: status2,
      kirche1: kirche1,
      kirche2: kirche2,
    );

void main() {
  group('gleiche Werte', () {
    test('jeder der sechs Werte zählt', () {
      final a = _angaben();
      expect(a.gleicheWerte(_angaben()), isTrue);
      for (final b in [
        _angaben(form: Steuerform.einzeln),
        _angaben(kinder: 2),
        _angaben(status1: 'Rentner'),
        _angaben(status2: 'Arbeitnehmer'),
        _angaben(kirche1: false),
        _angaben(kirche2: true),
      ]) {
        expect(a.gleicheWerte(b), isFalse);
        expect(b.gleicheWerte(a), isFalse);
      }
    });

    test('bei einer Person zählt Person 2 nicht mit', () {
      final a = _angaben(form: Steuerform.allein);
      expect(
        a.gleicheWerte(_angaben(form: Steuerform.allein, status2: 'Beamter', kirche2: true)),
        isTrue,
      );
      expect(a.gleicheWerte(_angaben(form: Steuerform.allein, status1: 'Beamter')), isFalse);
      expect(a.gleicheWerte(_angaben(form: Steuerform.allein, kirche1: false)), isFalse);
      expect(a.gleicheWerte(_angaben(form: Steuerform.allein, kinder: 0)), isFalse);
      expect(a.gleicheWerte(_angaben(form: Steuerform.unverheiratet)), isFalse);
    });
  });

  group('betroffene Jahre', () {
    final bisher = _angaben();
    final neu = _angaben(kinder: 2);

    List<(int, bool)> betroffen({
      Iterable<int> daten = const [],
      Set<int> stand = const {},
      Set<int> zeile = const {},
      Jahresangaben Function(int jahr)? vorher,
      Jahresangaben Function(int jahr)? nachher,
      int laufend = 2026,
      int? ohne,
    }) =>
        [
          for (final b in betroffeneJahre(
            jahreMitDaten: daten,
            jahreMitStand: stand,
            jahreMitZeile: zeile,
            vorher: vorher ?? (_) => bisher,
            nachher: nachher ?? (_) => neu,
            laufendesJahr: laufend,
            ohneJahr: ohne,
          ))
            (b.jahr, b.gesperrt),
        ];

    test('ohne Daten keine, sonst alle bis zum laufenden Jahr', () {
      expect(betroffen(), isEmpty);
      expect(betroffen(daten: [2026]), [(2026, false)]);
      expect(
        betroffen(daten: [2026, 2024, 2025, 2024]),
        [(2024, false), (2025, false), (2026, false)],
      );
      expect(betroffen(daten: [2026, 2027]), [(2026, false)]);
      expect(betroffen(daten: [2026, 2027], laufend: 2027), [(2026, false), (2027, false)]);
    });

    test('ein festgehaltenes und das bearbeitete Jahr bleiben draußen', () {
      expect(betroffen(daten: [2024, 2025, 2026], zeile: {2025}), [(2024, false), (2026, false)]);
      expect(betroffen(daten: [2024, 2025, 2026], ohne: 2024), [(2025, false), (2026, false)]);
    });

    test('unveränderte Angaben betreffen kein Jahr', () {
      expect(betroffen(daten: [2025, 2026], nachher: (_) => _angaben()), isEmpty);
      // Verglichen wird je Jahr.
      expect(
        betroffen(daten: [2025, 2026], nachher: (jahr) => jahr == 2025 ? neu : _angaben()),
        [(2025, false)],
      );
    });

    test('ein Jahr mit einem Stand ist auch ohne Daten dabei und gesperrt', () {
      expect(betroffen(daten: [2025, 2026], stand: {2025}), [(2025, true), (2026, false)]);
      expect(betroffen(stand: {2024}), [(2024, true)]);
      expect(betroffen(stand: {2024}, zeile: {2024}), isEmpty);
    });

    test('die bisherigen Angaben kommen mit', () {
      final jahre = betroffeneJahre(
        jahreMitDaten: [2024, 2025],
        jahreMitStand: {},
        jahreMitZeile: {},
        vorher: (jahr) => _angaben(kinder: jahr == 2024 ? 0 : 1),
        nachher: (_) => neu,
        laufendesJahr: 2026,
      );
      expect([for (final b in jahre) b.bisher.kinder], [0, 1]);
    });

    test('ein Geburtsdatum von Person 2 lässt die angenommene Form kippen', () {
      Jahresangaben angaben(DateTime? geburtsdatum) => _angaben(
            form: steuerformFuer(
              festgehalten: null,
              zusammenveranlagung: false,
              haushaltsform: '',
              person2Benutzt: person2Benutzt(
                name: 'Person 2',
                geburtsdatum: geburtsdatum,
                hatIrgendeineAngabe: false,
              ),
            ).form,
          );
      expect(angaben(null).form, Steuerform.allein);
      expect(
        betroffen(
          daten: [2025],
          vorher: (_) => angaben(null),
          nachher: (_) => angaben(DateTime.utc(1970, 5, 1)),
        ),
        [(2025, false)],
      );
    });

    test('bei einer Person löst ein anderer Status von Person 2 nichts aus', () {
      expect(
        betroffen(
          daten: [2025],
          vorher: (_) => _angaben(form: Steuerform.allein),
          nachher: (_) => _angaben(form: Steuerform.allein, status2: 'Arbeitnehmer'),
        ),
        isEmpty,
      );
    });
  });

  test('Angaben als Text für alle Formen und Kinderzahlen', () {
    const namen = ('Markus', 'Petra');
    const personen = 'Markus: Arbeitnehmer, Kirchensteuer · Petra: Rentner, keine Kirchensteuer';
    expect(angabenText(_angaben(), namen), 'bisher: gemeinsame Erklärung · 1 Kind · $personen');
    expect(
      angabenText(_angaben(form: Steuerform.einzeln, kinder: 0), namen),
      'bisher: verheiratet, zwei Erklärungen · keine Kinder · $personen',
    );
    expect(
      angabenText(_angaben(form: Steuerform.unverheiratet, kinder: 2), namen),
      'bisher: nicht verheiratet, zwei Erklärungen · 2 Kinder · $personen',
    );
    expect(
      angabenText(_angaben(form: Steuerform.allein, kinder: 0, kirche1: false), namen),
      'bisher: eine Person · keine Kinder · Markus: Arbeitnehmer, keine Kirchensteuer',
    );
  });
}
