import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

final stichtag = tag(2026, 12, 3);

Vertragsfristen fristen({
  DateTime? beginn,
  int mindestlaufzeit = 12,
  int verlaengerung = 12,
  int frist = 1,
  bool aktiv = true,
  DateTime? am,
  int warnfrist = 30,
  DateTime? endetAm,
  bool jederzeitKuendbar = false,
  DateTime? fristGeprueftBis,
  int? fristTage,
  DateTime? laufzeitAb,
}) =>
    berechneVertragsfristen(
      beginn: beginn,
      mindestlaufzeitMonate: mindestlaufzeit,
      verlaengerungMonate: verlaengerung,
      kuendigungsfristMonate: frist,
      aktiv: aktiv,
      stichtag: am ?? stichtag,
      warnfristTage: warnfrist,
      endetAm: endetAm,
      jederzeitKuendbar: jederzeitKuendbar,
      fristGeprueftBis: fristGeprueftBis,
      kuendigungsfristTage: fristTage,
      laufzeitAb: laufzeitAb,
    );

/// Internet & Festnetz der Finanzmappe: Beginn 01.02.2025, 24 Monate
/// Mindestlaufzeit, danach monatlich verlängert, ein Monat Frist.
Vertragsfristen internet({
  DateTime? am,
  bool aktiv = true,
  DateTime? endetAm,
  bool jederzeitKuendbar = false,
  DateTime? fristGeprueftBis,
}) =>
    fristen(
      beginn: tag(2025, 2, 1),
      mindestlaufzeit: 24,
      verlaengerung: 1,
      frist: 1,
      am: am,
      aktiv: aktiv,
      endetAm: endetAm,
      jederzeitKuendbar: jederzeitKuendbar,
      fristGeprueftBis: fristGeprueftBis,
    );

/// Strom: Beginn 01.06.2025, 12 Monate, Verlängerung 12, ein Monat Frist.
Vertragsfristen strom({DateTime? am, DateTime? fristGeprueftBis, int verlaengerung = 12}) =>
    fristen(
      beginn: tag(2025, 6, 1),
      verlaengerung: verlaengerung,
      am: am,
      fristGeprueftBis: fristGeprueftBis,
    );

void main() {
  group('Reihenfolge der Hinweise', () {
    test('ein Enddatum gewinnt vor allen anderen Hinweisen', () {
      final ende = tag(2027, 1, 31);
      expect(internet(endetAm: ende).hinweis, VertragsHinweis.endet);
      expect(internet(endetAm: ende, aktiv: false).hinweis, VertragsHinweis.endet);
      expect(
        internet(endetAm: ende, jederzeitKuendbar: true, am: tag(2027, 1, 5)).hinweis,
        VertragsHinweis.endet,
      );
      expect(
        strom(fristGeprueftBis: tag(2027, 5, 31)).hinweis,
        VertragsHinweis.verlaengert,
      );
      expect(
        fristen(
          beginn: tag(2025, 6, 1),
          fristGeprueftBis: tag(2027, 5, 31),
          endetAm: tag(2027, 5, 31),
        ).hinweis,
        VertragsHinweis.endet,
      );
    });

    test('ein nicht aktiver Vertrag gilt als gekündigt vor „jederzeit“ und „geprüft“', () {
      expect(
        internet(aktiv: false, jederzeitKuendbar: true, am: tag(2027, 1, 5)).hinweis,
        VertragsHinweis.gekuendigt,
      );
      expect(
        fristen(beginn: tag(2025, 6, 1), aktiv: false, fristGeprueftBis: tag(2027, 5, 31)).hinweis,
        VertragsHinweis.gekuendigt,
      );
    });

    test('„jederzeit kündbar“ gewinnt vor einer geprüften Frist', () {
      final f = fristen(
        beginn: tag(2025, 6, 1),
        jederzeitKuendbar: true,
        fristGeprueftBis: tag(2027, 5, 31),
      );
      expect(f.hinweis, VertragsHinweis.jederzeitKuendbar);
      expect(f.verlaengertBis, isNull);
    });

    test('ohne Beginn und ohne Vertragsjahr sind alle Daten leer', () {
      for (final (f, hinweis) in [
        (fristen(endetAm: tag(2027, 3, 31)), VertragsHinweis.endet),
        (fristen(endetAm: tag(2027, 3, 31), aktiv: false), VertragsHinweis.endet),
        (fristen(aktiv: false), VertragsHinweis.gekuendigt),
        (fristen(), VertragsHinweis.ok),
        (fristen(jederzeitKuendbar: true, fristGeprueftBis: tag(2027, 5, 31)), VertragsHinweis.ok),
      ]) {
        expect(f.hinweis, hinweis);
        expect(f.endeMindestlaufzeit, isNull);
        expect(f.naechstesKuendbaresEnde, isNull);
        expect(f.kuendigenBis, isNull);
        expect(f.tageBisFrist, isNull);
        expect(f.verlaengertBis, isNull);
      }
    });

    test('mit Enddatum bleiben die Daten für die Vorschau stehen', () {
      final f = internet(endetAm: tag(2027, 1, 31));
      expect(f.naechstesKuendbaresEnde, tag(2027, 1, 31));
      expect(f.kuendigenBis, tag(2026, 12, 31));
      expect(f.tageBisFrist, 28);
    });
  });

  group('offene Kündigungsfrist', () {
    test('ist nur bei „ok“, „läuft bald ab“ und „abgelaufen“ mit Kündigungstermin offen', () {
      final ok = fristen(beginn: tag(2025, 6, 1));
      expect(ok.hinweis, VertragsHinweis.ok);
      expect(ok.fristOffen, isTrue);

      final bald = internet();
      expect(bald.hinweis, VertragsHinweis.fristLaeuftBaldAb);
      expect(bald.fristOffen, isTrue);

      // Mindestlaufzeit ohne Verlängerung, Termin schon vorbei.
      final abgelaufen = fristen(beginn: tag(2025, 1, 1), verlaengerung: 0);
      expect(abgelaufen.hinweis, VertragsHinweis.abgelaufen);
      expect(abgelaufen.fristOffen, isTrue);

      expect(internet(endetAm: tag(2027, 1, 31)).fristOffen, isFalse);
      expect(internet(aktiv: false).fristOffen, isFalse);
      expect(internet(jederzeitKuendbar: true, am: tag(2027, 1, 5)).fristOffen, isFalse);
      expect(strom(fristGeprueftBis: tag(2027, 5, 31)).fristOffen, isFalse);
    });

    test('ohne Beginn ist bei „ok“ keine Frist offen', () {
      final f = fristen();
      expect(f.hinweis, VertragsHinweis.ok);
      expect(f.fristOffen, isFalse);
    });
  });

  group('jederzeit kündbar', () {
    test('bis die Frist zum Ende der Mindestlaufzeit verstreicht, wird wie bisher gewarnt', () {
      final f = internet(jederzeitKuendbar: true);
      expect(f.hinweis, VertragsHinweis.fristLaeuftBaldAb);
      expect(f.naechstesKuendbaresEnde, tag(2027, 1, 31));
      expect(f.kuendigenBis, tag(2026, 12, 31));
      expect(f.tageBisFrist, 28);
    });

    test('danach endet der Vertrag frühestens nach der Frist ab heute', () {
      final f = internet(jederzeitKuendbar: true, am: tag(2027, 1, 5));
      expect(f.hinweis, VertragsHinweis.jederzeitKuendbar);
      expect(f.naechstesKuendbaresEnde, tag(2027, 2, 5));
      expect(f.kuendigenBis, isNull);
      expect(f.tageBisFrist, isNull);
      expect(f.fristOffen, isFalse);
    });

    test('ohne Kennzeichen verlängert sich derselbe Vertrag wie bisher', () {
      final f = internet(am: tag(2027, 1, 5));
      expect(f.hinweis, VertragsHinweis.fristLaeuftBaldAb);
      expect(f.naechstesKuendbaresEnde, tag(2027, 2, 28));
      expect(f.kuendigenBis, tag(2027, 1, 31));
    });

    test('ein Beginn in der Zukunft macht eine Mindestlaufzeit von 0 nicht sofort kündbar', () {
      final f = fristen(
        beginn: tag(2027, 3, 1),
        mindestlaufzeit: 0,
        verlaengerung: 1,
        frist: 1,
        jederzeitKuendbar: true,
      );
      expect(f.hinweis, isNot(VertragsHinweis.jederzeitKuendbar));
      expect(f.naechstesKuendbaresEnde, tag(2027, 2, 28));
      expect(f.kuendigenBis, tag(2027, 1, 31));

      // Erst wenn das früheste Ende nach dem 28.02.2027 liegt.
      final spaeter = fristen(
        beginn: tag(2027, 3, 1),
        mindestlaufzeit: 0,
        verlaengerung: 1,
        frist: 1,
        jederzeitKuendbar: true,
        am: tag(2027, 2, 1),
      );
      expect(spaeter.hinweis, VertragsHinweis.jederzeitKuendbar);
      expect(spaeter.naechstesKuendbaresEnde, tag(2027, 3, 1));
    });

    test('ein Abo ohne Kündigungsfrist ist jederzeit kündbar', () {
      final f = fristen(
        beginn: tag(2024, 1, 1),
        mindestlaufzeit: 1,
        verlaengerung: 1,
        frist: 0,
        jederzeitKuendbar: true,
      );
      expect(f.hinweis, VertragsHinweis.jederzeitKuendbar);
      expect(f.naechstesKuendbaresEnde, stichtag);
      expect(f.kuendigenBis, isNull);
    });

    test('mit Enddatum oder gekündigt gelten dieselben Daten wie bei „jederzeit“', () {
      for (final f in [
        internet(jederzeitKuendbar: true, endetAm: tag(2027, 3, 31), am: tag(2027, 1, 5)),
        internet(jederzeitKuendbar: true, aktiv: false, am: tag(2027, 1, 5)),
      ]) {
        expect(f.naechstesKuendbaresEnde, tag(2027, 2, 5));
        expect(f.kuendigenBis, isNull);
        expect(f.tageBisFrist, isNull);
        expect(f.fristOffen, isFalse);
        expect(f.verlaengertBis, isNull);
      }
      expect(
        internet(jederzeitKuendbar: true, endetAm: tag(2027, 3, 31), am: tag(2027, 1, 5)).hinweis,
        VertragsHinweis.endet,
      );
      expect(
        internet(jederzeitKuendbar: true, aktiv: false, am: tag(2027, 1, 5)).hinweis,
        VertragsHinweis.gekuendigt,
      );

      // Solange die Frist zum Ende der Mindestlaufzeit läuft, bleibt sie stehen.
      final vorher = internet(jederzeitKuendbar: true, endetAm: tag(2027, 3, 31));
      expect(vorher.hinweis, VertragsHinweis.endet);
      expect(vorher.kuendigenBis, tag(2026, 12, 31));
    });
  });

  group('Frist geprüft – läuft weiter', () {
    test('deckt die Prüfung das nächste kündbare Ende, läuft der Vertrag eine Verlängerung', () {
      final ohne = strom();
      expect(ohne.naechstesKuendbaresEnde, tag(2027, 5, 31));
      expect(ohne.kuendigenBis, tag(2027, 4, 30));
      expect(ohne.verlaengertBis, isNull);

      final f = strom(fristGeprueftBis: tag(2027, 5, 31));
      expect(f.hinweis, VertragsHinweis.verlaengert);
      expect(f.verlaengertBis, tag(2028, 5, 31));
      expect(f.naechstesKuendbaresEnde, tag(2027, 5, 31));
    });

    test('nach Ablauf der geprüften Frist gilt wieder die gewöhnliche Warnung', () {
      final f = strom(fristGeprueftBis: tag(2027, 5, 31), am: tag(2027, 5, 1));
      expect(f.naechstesKuendbaresEnde, tag(2028, 5, 31));
      expect(f.hinweis, VertragsHinweis.ok);
      expect(f.kuendigenBis, tag(2028, 4, 30));
      expect(f.verlaengertBis, isNull);
      expect(f.fristOffen, isTrue);
    });

    test('ohne Verlängerung entsteht nie „verlängert“', () {
      final f = strom(verlaengerung: 0, fristGeprueftBis: tag(2027, 5, 31));
      expect(f.hinweis, isNot(VertragsHinweis.verlaengert));
      expect(f.verlaengertBis, isNull);
    });

    test('rückt eine Korrektur das kündbare Ende vor, gilt die Prüfung nicht mehr', () {
      // Geprüft wurde das Ende 31.05.2027; mit dem Vertragsjahr ab 01.01.2025
      // ist das nächste kündbare Ende schon der 31.12.2026.
      final vorher = fristen(
        beginn: tag(2025, 6, 1),
        am: tag(2026, 11, 7),
        fristGeprueftBis: tag(2027, 5, 31),
      );
      expect(vorher.hinweis, VertragsHinweis.verlaengert);
      expect(vorher.verlaengertBis, tag(2028, 5, 31));

      final f = fristen(
        beginn: tag(2025, 6, 1),
        laufzeitAb: tag(2025, 1, 1),
        am: tag(2026, 11, 7),
        fristGeprueftBis: tag(2027, 5, 31),
      );
      expect(f.naechstesKuendbaresEnde, tag(2026, 12, 31));
      expect(f.kuendigenBis, tag(2026, 11, 30));
      expect(f.tageBisFrist, 23);
      expect(f.hinweis, VertragsHinweis.fristLaeuftBaldAb);
      expect(f.fristOffen, isTrue);
      expect(f.verlaengertBis, isNull);
    });

    test('dasselbe mit einer Frist in Tagen', () {
      final f = fristen(
        beginn: tag(2025, 6, 1),
        laufzeitAb: tag(2025, 1, 1),
        fristTage: 14,
        fristGeprueftBis: tag(2027, 5, 31),
      );
      expect(f.naechstesKuendbaresEnde, tag(2026, 12, 31));
      expect(f.kuendigenBis, tag(2026, 12, 17));
      expect(f.tageBisFrist, 14);
      expect(f.hinweis, VertragsHinweis.fristLaeuftBaldAb);
      expect(f.fristOffen, isTrue);
      expect(f.verlaengertBis, isNull);
    });

    test('Ende einer Verlängerung: am Monatsende, um einen und um zwölf Monate', () {
      expect(verlaengerungsende(tag(2027, 5, 31), 12), tag(2028, 5, 31));
      expect(verlaengerungsende(tag(2027, 5, 31), 1), tag(2027, 6, 30));
      expect(verlaengerungsende(tag(2027, 1, 31), 1), tag(2027, 2, 28));
      expect(verlaengerungsende(tag(2028, 1, 31), 1), tag(2028, 2, 29));
      expect(verlaengerungsende(tag(2027, 2, 28), 1), tag(2027, 3, 31));
      expect(verlaengerungsende(tag(2027, 2, 28), 12), tag(2028, 2, 29));
      expect(verlaengerungsende(tag(2027, 12, 14), 1), tag(2028, 1, 14));
      expect(verlaengerungsende(tag(2027, 12, 14), 24), tag(2029, 12, 14));

      // Die Vertragsansicht nennt nach der Prüfung genau dieses Ende.
      for (final (am, monate, ende, bis) in [
        (stichtag, 12, tag(2027, 5, 31), tag(2028, 5, 31)),
        (stichtag, 1, tag(2027, 1, 31), tag(2027, 2, 28)),
        (tag(2027, 1, 15), 1, tag(2027, 2, 28), tag(2027, 3, 31)),
      ]) {
        final f = strom(am: am, verlaengerung: monate, fristGeprueftBis: ende);
        expect(f.naechstesKuendbaresEnde, ende, reason: '$am $monate');
        expect(f.hinweis, VertragsHinweis.verlaengert, reason: '$am $monate');
        expect(f.verlaengertBis, bis, reason: '$am $monate');
        expect(verlaengerungsende(ende, monate), bis, reason: '$am $monate');
      }
    });
  });

  group('Frist geprüft ohne Verlängerung', () {
    /// Beginn 01.01.2025, 24 Monate Mindestlaufzeit ohne Verlängerung, ein
    /// Monat Frist: kündbar zum 31.12.2026, kündigen bis 30.11.2026.
    Vertragsfristen festlaufzeit({
      DateTime? am,
      int mindestlaufzeit = 24,
      bool aktiv = true,
      DateTime? endetAm,
      bool jederzeitKuendbar = false,
      DateTime? fristGeprueftBis,
    }) =>
        fristen(
          beginn: tag(2025, 1, 1),
          mindestlaufzeit: mindestlaufzeit,
          verlaengerung: 0,
          am: am,
          aktiv: aktiv,
          endetAm: endetAm,
          jederzeitKuendbar: jederzeitKuendbar,
          fristGeprueftBis: fristGeprueftBis,
        );

    test('die geprüfte Frist hält vor und nach „Kündigen bis“ und nach der Mindestlaufzeit', () {
      for (final (am, ohnePruefung) in [
        (tag(2026, 10, 1), VertragsHinweis.ok),
        (tag(2026, 11, 30), VertragsHinweis.fristLaeuftBaldAb),
        (tag(2026, 12, 1), VertragsHinweis.abgelaufen),
        (stichtag, VertragsHinweis.abgelaufen),
        (tag(2027, 3, 1), VertragsHinweis.abgelaufen),
      ]) {
        final offen = festlaufzeit(am: am);
        expect(offen.hinweis, ohnePruefung, reason: '$am');
        expect(offen.fristOffen, isTrue);

        final f = festlaufzeit(am: am, fristGeprueftBis: tag(2026, 12, 31));
        expect(f.hinweis, VertragsHinweis.fristGeprueft, reason: '$am');
        expect(f.fristOffen, isFalse);
        expect(f.verlaengertBis, isNull);
        // Die Daten bleiben, wie sie ohne Prüfung wären.
        expect(f.endeMindestlaufzeit, offen.endeMindestlaufzeit);
        expect(f.naechstesKuendbaresEnde, tag(2026, 12, 31));
        expect(f.kuendigenBis, tag(2026, 11, 30));
        expect(f.tageBisFrist, offen.tageBisFrist);
      }
    });

    test('auf ein anderes Ende gilt die Prüfung nicht', () {
      final anderesEnde = festlaufzeit(fristGeprueftBis: tag(2027, 12, 31));
      expect(anderesEnde.hinweis, VertragsHinweis.abgelaufen);
      expect(anderesEnde.fristOffen, isTrue);

      // Eine kürzere Laufzeit rückt das Ende auf den 31.12.2025 vor.
      final korrigiert = festlaufzeit(mindestlaufzeit: 12, fristGeprueftBis: tag(2026, 12, 31));
      expect(korrigiert.naechstesKuendbaresEnde, tag(2025, 12, 31));
      expect(korrigiert.hinweis, VertragsHinweis.abgelaufen);
      expect(korrigiert.fristOffen, isTrue);
      expect(korrigiert.verlaengertBis, isNull);
    });

    test('mit Verlängerung bleibt es bei „verlängert“ und danach bei der Warnung', () {
      expect(strom(fristGeprueftBis: tag(2027, 5, 31)).hinweis, VertragsHinweis.verlaengert);
      final danach = strom(fristGeprueftBis: tag(2027, 5, 31), am: tag(2027, 5, 1));
      expect(danach.hinweis, VertragsHinweis.ok);
      expect(danach.fristOffen, isTrue);
    });

    test('„jederzeit kündbar“ geht vor', () {
      // Am 01.02.2027 endet der Vertrag frühestens am 01.03.2027.
      for (final geprueft in [tag(2026, 12, 31), tag(2027, 3, 1)]) {
        final f = festlaufzeit(
          am: tag(2027, 2, 1),
          jederzeitKuendbar: true,
          fristGeprueftBis: geprueft,
        );
        expect(f.hinweis, VertragsHinweis.jederzeitKuendbar);
        expect(f.naechstesKuendbaresEnde, tag(2027, 3, 1));
        expect(f.fristOffen, isFalse);
      }
    });

    test('solange „jederzeit kündbar“ noch nicht greift, gilt die Prüfung', () {
      final f = festlaufzeit(
        am: tag(2026, 10, 1),
        jederzeitKuendbar: true,
        fristGeprueftBis: tag(2026, 12, 31),
      );
      expect(f.hinweis, VertragsHinweis.fristGeprueft);
      expect(f.naechstesKuendbaresEnde, tag(2026, 12, 31));
      expect(f.fristOffen, isFalse);
    });

    test('mit einer Frist in Tagen bleiben „Kündigen bis“ und die Tage wie ohne Prüfung', () {
      Vertragsfristen mitTagen({DateTime? fristGeprueftBis}) => fristen(
            beginn: tag(2025, 1, 1),
            mindestlaufzeit: 24,
            verlaengerung: 0,
            fristTage: 14,
            am: tag(2026, 12, 20),
            fristGeprueftBis: fristGeprueftBis,
          );

      final offen = mitTagen();
      expect(offen.hinweis, VertragsHinweis.abgelaufen);
      expect(offen.tageBisFrist, -3);

      final f = mitTagen(fristGeprueftBis: tag(2026, 12, 31));
      expect(f.hinweis, VertragsHinweis.fristGeprueft);
      expect(f.fristOffen, isFalse);
      expect(f.kuendigenBis, tag(2026, 12, 17));
      expect(f.tageBisFrist, -3);
    });

    test('gekündigt oder mit Enddatum geht vor', () {
      final geprueft = tag(2026, 12, 31);
      final gekuendigt = festlaufzeit(aktiv: false, fristGeprueftBis: geprueft);
      expect(gekuendigt.hinweis, VertragsHinweis.gekuendigt);
      final endet = festlaufzeit(endetAm: tag(2026, 12, 31), fristGeprueftBis: geprueft);
      expect(endet.hinweis, VertragsHinweis.endet);
      for (final f in [gekuendigt, endet]) {
        expect(f.fristOffen, isFalse);
        expect(f.verlaengertBis, isNull);
      }
    });
  });

  group('Kombinationen der Fristangaben', () {
    test('jederzeit kündbar mit einer Frist in Tagen', () {
      Vertragsfristen am(DateTime d) => fristen(
            beginn: tag(2025, 2, 1),
            mindestlaufzeit: 24,
            verlaengerung: 1,
            fristTage: 30,
            jederzeitKuendbar: true,
            am: d,
          );

      final f = am(stichtag);
      expect(f.naechstesKuendbaresEnde, tag(2027, 1, 31));
      expect(f.kuendigenBis, tag(2027, 1, 1));
      expect(f.tageBisFrist, 29);
      expect(f.hinweis, VertragsHinweis.fristLaeuftBaldAb);

      final letzterTag = am(tag(2027, 1, 1));
      expect(letzterTag.naechstesKuendbaresEnde, tag(2027, 1, 31));
      expect(letzterTag.tageBisFrist, 0);
      expect(letzterTag.hinweis, VertragsHinweis.fristLaeuftBaldAb);

      final danach = am(tag(2027, 1, 2));
      expect(danach.hinweis, VertragsHinweis.jederzeitKuendbar);
      expect(danach.naechstesKuendbaresEnde, tag(2027, 2, 1));
      expect(danach.kuendigenBis, isNull);
      expect(danach.tageBisFrist, isNull);
    });

    test('geprüfte Frist mit einer Frist in Tagen', () {
      Vertragsfristen am(DateTime d) => fristen(
            beginn: tag(2025, 6, 1),
            fristTage: 14,
            fristGeprueftBis: tag(2027, 5, 31),
            am: d,
          );

      final f = am(stichtag);
      expect(f.naechstesKuendbaresEnde, tag(2027, 5, 31));
      expect(f.kuendigenBis, tag(2027, 5, 17));
      expect(f.tageBisFrist, 165);
      expect(f.hinweis, VertragsHinweis.verlaengert);
      expect(f.verlaengertBis, tag(2028, 5, 31));

      final letzterTag = am(tag(2027, 5, 17));
      expect(letzterTag.naechstesKuendbaresEnde, tag(2027, 5, 31));
      expect(letzterTag.hinweis, VertragsHinweis.verlaengert);

      final danach = am(tag(2027, 5, 18));
      expect(danach.naechstesKuendbaresEnde, tag(2028, 5, 31));
      expect(danach.kuendigenBis, tag(2028, 5, 17));
      expect(danach.tageBisFrist, 365);
      expect(danach.hinweis, VertragsHinweis.ok);
      expect(danach.verlaengertBis, isNull);
    });

    test('festes Vertragsjahr und jederzeit kündbar', () {
      final f = fristen(
        laufzeitAb: tag(2020, 1, 1),
        frist: 3,
        jederzeitKuendbar: true,
      );
      expect(f.hinweis, VertragsHinweis.jederzeitKuendbar);
      expect(f.naechstesKuendbaresEnde, tag(2027, 3, 3));
      expect(f.kuendigenBis, isNull);
    });

    test('festes Vertragsjahr und geprüfte Frist', () {
      Vertragsfristen am(DateTime d) => fristen(
            laufzeitAb: tag(2020, 1, 1),
            frist: 3,
            fristGeprueftBis: tag(2027, 12, 31),
            am: d,
          );

      final f = am(stichtag);
      expect(f.naechstesKuendbaresEnde, tag(2027, 12, 31));
      expect(f.kuendigenBis, tag(2027, 9, 30));
      expect(f.hinweis, VertragsHinweis.verlaengert);
      expect(f.verlaengertBis, tag(2028, 12, 31));

      final letzterTag = am(tag(2027, 9, 30));
      expect(letzterTag.naechstesKuendbaresEnde, tag(2027, 12, 31));
      expect(letzterTag.hinweis, VertragsHinweis.verlaengert);

      final danach = am(tag(2027, 10, 1));
      expect(danach.naechstesKuendbaresEnde, tag(2028, 12, 31));
      expect(danach.kuendigenBis, tag(2028, 9, 30));
      expect(danach.tageBisFrist, 365);
      expect(danach.hinweis, VertragsHinweis.ok);
      expect(danach.verlaengertBis, isNull);
    });
  });

  test('eine Kündigungsfrist in Tagen ersetzt die Monate', () {
    final f = fristen(
      beginn: tag(2024, 1, 1),
      mindestlaufzeit: 1,
      verlaengerung: 1,
      frist: 3,
      fristTage: 14,
    );
    expect(f.naechstesKuendbaresEnde, tag(2026, 12, 31));
    expect(f.kuendigenBis, tag(2026, 12, 17));
    expect(f.tageBisFrist, 14);
    expect(f.hinweis, VertragsHinweis.fristLaeuftBaldAb);
  });

  test('ein festes Vertragsjahr rechnet die Laufzeit auch ohne Beginn', () {
    final f =
        fristen(laufzeitAb: tag(2020, 1, 1), mindestlaufzeit: 12, verlaengerung: 12, frist: 3);
    expect(f.endeMindestlaufzeit, tag(2020, 12, 31));
    expect(f.naechstesKuendbaresEnde, tag(2027, 12, 31));
    expect(f.kuendigenBis, tag(2027, 9, 30));
    expect(f.hinweis, VertragsHinweis.ok);

    // Mit Beginn zählt trotzdem das Vertragsjahr.
    final mitBeginn = fristen(
      beginn: tag(2019, 7, 15),
      laufzeitAb: tag(2020, 1, 1),
      mindestlaufzeit: 12,
      verlaengerung: 12,
      frist: 3,
    );
    expect(mitBeginn.naechstesKuendbaresEnde, tag(2027, 12, 31));
  });
}
