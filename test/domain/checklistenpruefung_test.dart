import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/jahresabschluss/abrechnungsvorschlaege.dart';
import 'package:finanzplanung/domain/jahresabschluss/checklistenpruefung.dart';
import 'package:finanzplanung/domain/konten/kontensumme.dart';
import 'package:flutter_test/flutter_test.dart';

const _gas = (id: 1, name: 'Gas', istVorrat: false, abrechnungsbeginn: null);
const _wasser = (id: 2, name: 'Wasser', istVorrat: false, abrechnungsbeginn: null);
const _heizoel = (id: 3, name: 'Heizöl', istVorrat: true, abrechnungsbeginn: null);

ChecklistenZaehler _zaehler(int id, String name, {bool vorrat = false, DateTime? beginn}) =>
    (id: id, name: name, istVorrat: vorrat, abrechnungsbeginn: beginn);

AbrechnungVorlage _abrechnung(int id, String name, DateTime faellig, {bool imPlan = true}) => (
      id: id,
      name: name,
      faelligAm: faellig,
      betrag: -100,
      quelle: '',
      beruecksichtigen: imPlan,
    );

/// Wechsel 2026/2027: standardmäßig nach dem Abschluss am 05.01.2027, ohne
/// Zähler, Kredite und Vermögen – also ohne jeden Befund außer „buchungen“.
Checklistenpruefung _pruefe({
  int jahr = 2026,
  int planjahr = 2027,
  DateTime? stichtag,
  List<ChecklistenZaehler> zaehler = const [],
  List<({int zaehlerId, DateTime datum})> ablesungen = const [],
  bool etwasFestzuhalten = false,
  bool hatKredite = false,
  ({DateTime? automatischAm})? dezemberstand,
  DateTime? letzteBuchungImDezember,
  double? anfangssaldo,
  double? kontostandIst,
  List<AbrechnungVorlage> abrechnungen = const [],
  ({int anzahl, int vorlaeufig})? parameterFolgejahr,
  Anfangssaldovergleich? kontenvergleich,
  Set<int> steuerposten = const {},
}) =>
    pruefeCheckliste(
      jahr: jahr,
      planjahr: planjahr,
      stichtag: stichtag ?? DateTime.utc(2027, 1, 5),
      zaehler: zaehler,
      ablesungen: ablesungen,
      etwasFestzuhalten: etwasFestzuhalten,
      hatKredite: hatKredite,
      dezemberstand: dezemberstand,
      letzteBuchungImDezember: letzteBuchungImDezember,
      anfangssaldo: anfangssaldo,
      kontostandIst: kontostandIst,
      abrechnungen: abrechnungen,
      parameterFolgejahr: parameterFolgejahr,
      kontenvergleich: kontenvergleich,
      steuerposten: steuerposten,
    );

({bool erkannt, String text})? _befund(Checklistenpruefung p, String schluessel) {
  final b = p.befunde[schluessel];
  return b == null ? null : (erkannt: b.erkannt, text: b.text);
}

void main() {
  test('leer hat keinen Befund und blendet nichts aus', () {
    expect(Checklistenpruefung.leer.befunde, isEmpty);
    expect(Checklistenpruefung.leer.ausgeblendet, isEmpty);
  });

  test('nie erkannt und nie ausgeblendet: Zahlungen, Belege, Freistellung, Plan und Ist, '
      'Posten, Sparziele, Budgets, Plausibilität', () {
    final p = _pruefe(
      zaehler: [_gas],
      etwasFestzuhalten: true,
      hatKredite: true,
      dezemberstand: (automatischAm: null),
    );
    for (final s in [
      'zahlungen', 'steuerbelege', 'freistellungsauftrag', 'plan_ist', 'posten', 'sparziele',
      'budgets', 'plausibilitaet', 'kredite',
    ]) {
      expect(p.befunde.containsKey(s), isFalse, reason: s);
      expect(p.ausgeblendet.containsKey(s), isFalse, reason: s);
    }
  });

  group('buchungen', () {
    test('ab dem neuen Jahr mit der letzten Buchung im Dezember', () {
      final p = _pruefe(letzteBuchungImDezember: DateTime.utc(2026, 12, 15));
      expect(_befund(p, 'buchungen'),
          (erkannt: false, text: 'Letzte Buchung im Dezember: 15.12.2026'));
    });

    test('ohne Buchung im Dezember', () {
      final p = _pruefe(stichtag: DateTime.utc(2027, 1, 1));
      expect(_befund(p, 'buchungen'),
          (erkannt: false, text: 'Noch keine Buchung im Dezember 2026'));
    });

    test('vor dem neuen Jahr kein Befund, auch vor dem Abschluss nicht', () {
      final p = _pruefe(
        planjahr: 2026,
        stichtag: DateTime.utc(2026, 12, 31),
        letzteBuchungImDezember: DateTime.utc(2026, 12, 15),
      );
      expect(p.befunde.containsKey('buchungen'), isFalse);
    });
  });

  group('zaehlerstaende', () {
    test('erkannt, wenn jeder Zähler – auch ein Vorrat – im Fenster abgelesen ist', () {
      final p = _pruefe(
        zaehler: [_gas, _wasser, _heizoel],
        ablesungen: [
          (zaehlerId: 1, datum: DateTime.utc(2026, 12, 24)),
          (zaehlerId: 2, datum: DateTime.utc(2027, 1, 7)),
          (zaehlerId: 3, datum: DateTime.utc(2026, 12, 31)),
        ],
      );
      expect(_befund(p, 'zaehlerstaende'),
          (erkannt: true, text: 'Ablesung zum Jahresende bei allen 3 Zählern'));
    });

    test('mit einem Zähler in der Einzahl', () {
      final p = _pruefe(
        zaehler: [_gas],
        ablesungen: [(zaehlerId: 1, datum: DateTime.utc(2026, 12, 30))],
      );
      expect(_befund(p, 'zaehlerstaende'),
          (erkannt: true, text: 'Ablesung zum Jahresende beim Zähler'));
    });

    test('Ablesungen am 23.12. und 08.01. liegen außerhalb des Fensters', () {
      final p = _pruefe(
        zaehler: [_gas, _wasser],
        ablesungen: [
          (zaehlerId: 1, datum: DateTime.utc(2026, 12, 23)),
          (zaehlerId: 2, datum: DateTime.utc(2027, 1, 8)),
        ],
        stichtag: DateTime.utc(2027, 1, 10),
      );
      expect(_befund(p, 'zaehlerstaende'), (erkannt: false, text: 'Fehlt noch: Gas, Wasser'));
    });

    test('der Befund kommt erst ab dem 24.12.', () {
      final vorher = _pruefe(
        planjahr: 2026,
        zaehler: [_gas],
        stichtag: DateTime.utc(2026, 12, 23),
      );
      expect(vorher.befunde.containsKey('zaehlerstaende'), isFalse);

      final am24 = _pruefe(
        planjahr: 2026,
        zaehler: [_gas],
        stichtag: DateTime.utc(2026, 12, 24),
      );
      expect(_befund(am24, 'zaehlerstaende'), (erkannt: false, text: 'Fehlt noch: Gas'));
    });

    test('nennt bis zu drei fehlende Zähler alphabetisch, sonst die Zahl', () {
      final drei = _pruefe(zaehler: [
        _zaehler(1, 'Wasser'),
        _zaehler(2, 'gas'),
        _zaehler(3, 'Strom'),
      ]);
      expect(_befund(drei, 'zaehlerstaende')!.text, 'Fehlt noch: gas, Strom, Wasser');

      final sechs = _pruefe(
        zaehler: [for (var i = 1; i <= 6; i++) _zaehler(i, 'Zähler $i')],
        ablesungen: [
          (zaehlerId: 1, datum: DateTime.utc(2026, 12, 31)),
          (zaehlerId: 2, datum: DateTime.utc(2026, 12, 31)),
        ],
      );
      expect(_befund(sechs, 'zaehlerstaende')!.text, 'Fehlt noch bei 4 von 6 Zählern');
    });

    test('ein Zähler, der erst nach dem Fenster angelegt wurde, fehlt', () {
      final p = _pruefe(
        zaehler: [_gas, _zaehler(9, 'Strom')],
        ablesungen: [
          (zaehlerId: 1, datum: DateTime.utc(2026, 12, 31)),
          (zaehlerId: 9, datum: DateTime.utc(2027, 1, 20)),
        ],
        stichtag: DateTime.utc(2027, 1, 20),
      );
      expect(_befund(p, 'zaehlerstaende')!.text, 'Fehlt noch: Strom');
    });

    test('ohne Zähler ausgeblendet', () {
      expect(_pruefe().ausgeblendet['zaehlerstaende'], 'keine Zähler');
    });
  });

  group('vermoegensstaende', () {
    test('erkannt mit einem geprüften Stand zum 31.12.', () {
      final p = _pruefe(etwasFestzuhalten: true, dezemberstand: (automatischAm: null));
      expect(_befund(p, 'vermoegensstaende'),
          (erkannt: true, text: 'Stand zum 31.12.2026 festgehalten'));
    });

    test('ein automatischer Stand ist noch zu prüfen', () {
      final p = _pruefe(
        etwasFestzuhalten: true,
        dezemberstand: (automatischAm: DateTime.utc(2027, 1, 2)),
      );
      expect(_befund(p, 'vermoegensstaende'),
          (erkannt: false, text: 'Von der App am 02.01.2027 festgehalten – noch prüfen'));
    });

    test('ohne Stand: vor dem 31.12. kein Befund, ab dem 31.12. der Hinweis', () {
      final vorher = _pruefe(
        planjahr: 2026,
        etwasFestzuhalten: true,
        stichtag: DateTime.utc(2026, 12, 30),
      );
      expect(vorher.befunde.containsKey('vermoegensstaende'), isFalse);

      final am31 = _pruefe(
        planjahr: 2026,
        etwasFestzuhalten: true,
        stichtag: DateTime.utc(2026, 12, 31),
      );
      expect(_befund(am31, 'vermoegensstaende'),
          (erkannt: false, text: 'Noch kein Stand zum 31.12.2026'));
    });

    test('auch vor dem 31.12. erkannt, wenn der Stand schon da ist', () {
      final p = _pruefe(
        planjahr: 2026,
        etwasFestzuhalten: true,
        dezemberstand: (automatischAm: null),
        stichtag: DateTime.utc(2026, 12, 3),
      );
      expect(_befund(p, 'vermoegensstaende')!.erkannt, isTrue);
    });

    test('ohne etwas im Vermögen ausgeblendet', () {
      final p = _pruefe(dezemberstand: (automatischAm: null));
      expect(p.ausgeblendet['vermoegensstaende'], 'nichts im Vermögen');
      expect(p.befunde.containsKey('vermoegensstaende'), isFalse);
    });
  });

  group('anfangssaldo', () {
    test('erkannt, wenn er dem Kontostand laut Auszug gleicht (Toleranz 0,005)', () {
      final p = _pruefe(anfangssaldo: 13250.004, kontostandIst: 13250);
      expect(_befund(p, 'anfangssaldo'),
          (erkannt: true, text: 'Gleich dem Kontostand laut Auszug vom 31.12.2026'));
    });

    test('abweichend mit dem Kontostand laut Auszug', () {
      final p = _pruefe(anfangssaldo: 13250.01, kontostandIst: 2480.3);
      expect(_befund(p, 'anfangssaldo'),
          (erkannt: false, text: 'Weicht vom Kontostand laut Auszug ab (${euro(2480.3)})'));
    });

    test('ohne Zeile oder ohne Kontostand laut Auszug kein Befund', () {
      expect(_pruefe(anfangssaldo: 2000).befunde.containsKey('anfangssaldo'), isFalse);
    });
  });

  group('anfangssaldo mit der Summe der Konten', () {
    // Die Summe der Konten am 31.12.2026: 31.080, die Visa nur rechnerisch.
    const visa = [(id: 3, name: 'Visa')];
    const gleich = AnfangssaldoGleich(
      summeCent: 3108000,
      rechnerischeKonten: visa,
      beginnenSpaeter: [],
    );
    // Anfangssaldo 18.000: Die Summe liegt 13.080 darüber.
    const weichtAb = AnfangssaldoWeichtAb(
      summeCent: 3108000,
      rechnerischeKonten: visa,
      beginnenSpaeter: [],
      abweichungCent: 1308000,
    );

    test('gleich der Summe: erkannt, auch wenn der Kontostand laut Auszug anders ist', () {
      final p = _pruefe(anfangssaldo: 31080, kontostandIst: 18000, kontenvergleich: gleich);
      expect(_befund(p, 'anfangssaldo'),
          (erkannt: true, text: 'Gleich der Summe deiner Konten am 31.12.2026'));
      // Das Jahr im Satz ist das Jahr der Liste.
      final p2025 = _pruefe(
        jahr: 2025,
        planjahr: 2026,
        stichtag: DateTime.utc(2026, 1, 5),
        anfangssaldo: 31080,
        kontostandIst: 18000,
        kontenvergleich: gleich,
      );
      expect(_befund(p2025, 'anfangssaldo')!.text,
          'Gleich der Summe deiner Konten am 31.12.2025');
    });

    test('weicht ab: offen mit der Summe der Konten – nicht der Abweichung, nicht dem '
        'Kontostand laut Auszug', () {
      final p = _pruefe(anfangssaldo: 18000, kontostandIst: 18000, kontenvergleich: weichtAb);
      expect(_befund(p, 'anfangssaldo'),
          (erkannt: false, text: 'Weicht von der Summe deiner Konten ab (${euro(31080)})'));
      expect(euro(31080), startsWith('31.080,00'));
    });

    test('auch ohne Kontostand laut Auszug zählt der Vergleich mit der Summe', () {
      expect(_befund(_pruefe(anfangssaldo: 31080, kontenvergleich: gleich), 'anfangssaldo'),
          (erkannt: true, text: 'Gleich der Summe deiner Konten am 31.12.2026'));
      expect(_befund(_pruefe(anfangssaldo: 18000, kontenvergleich: weichtAb), 'anfangssaldo'),
          (erkannt: false, text: 'Weicht von der Summe deiner Konten ab (${euro(31080)})'));
    });

    test('kein Vergleich, fehlende Anfangsstände oder keiner: die Regel mit dem Kontostand '
        'laut Auszug', () {
      for (final v in <Anfangssaldovergleich?>[
        const KeinVergleich(),
        const FehlendeAnfangsstaende([(id: 4, name: 'Tagesgeld')]),
        null,
      ]) {
        expect(
          _befund(
            _pruefe(anfangssaldo: 13250.004, kontostandIst: 13250, kontenvergleich: v),
            'anfangssaldo',
          ),
          (erkannt: true, text: 'Gleich dem Kontostand laut Auszug vom 31.12.2026'),
          reason: '$v',
        );
        expect(
          _befund(
            _pruefe(anfangssaldo: 13250.01, kontostandIst: 2480.3, kontenvergleich: v),
            'anfangssaldo',
          ),
          (erkannt: false, text: 'Weicht vom Kontostand laut Auszug ab (${euro(2480.3)})'),
          reason: '$v',
        );
        expect(
          _pruefe(anfangssaldo: 2000, kontenvergleich: v).befunde.containsKey('anfangssaldo'),
          isFalse,
          reason: '$v',
        );
      }
    });

    test('vor dem Abschluss und im Dezember danach kein Befund', () {
      for (final v in <Anfangssaldovergleich>[gleich, weichtAb]) {
        for (final (planjahr, stichtag) in [
          (2026, DateTime.utc(2027, 1, 5)),
          (2027, DateTime.utc(2026, 12, 31)),
        ]) {
          final p = _pruefe(
            planjahr: planjahr,
            stichtag: stichtag,
            anfangssaldo: 31080,
            kontostandIst: 31080,
            kontenvergleich: v,
          );
          expect(p.befunde.containsKey('anfangssaldo'), isFalse, reason: '$v $planjahr');
        }
      }
    });
  });

  group('abrechnungen', () {
    final vorlagen = [
      _abrechnung(1, 'Strom', DateTime.utc(2026, 3, 15)),
      _abrechnung(2, 'Einkommensteuer 2025', DateTime.utc(2026, 6, 30)),
      _abrechnung(3, 'Kfz', DateTime.utc(2026, 10, 15), imPlan: false),
      _abrechnung(4, 'Nebenkosten', DateTime.utc(2026, 11, 14)),
    ];

    test('offen mit der Zahl der fehlenden, die im Plan zählen', () {
      final p = _pruefe(abrechnungen: [
        ...vorlagen,
        _abrechnung(5, 'strom', DateTime.utc(2027, 3, 15)),
      ]);
      expect(_befund(p, 'abrechnungen'),
          (erkannt: false, text: '2 aus 2026 noch nicht für 2027 eingetragen'));
    });

    test('erkannt, wenn alle aus dem Plan im Folgejahr stehen', () {
      final p = _pruefe(abrechnungen: [
        ...vorlagen,
        _abrechnung(5, 'Strom', DateTime.utc(2027, 3, 15)),
        _abrechnung(6, 'Einkommensteuer 2026', DateTime.utc(2027, 6, 30)),
        _abrechnung(7, 'Nebenkosten', DateTime.utc(2027, 11, 20)),
      ]);
      expect(_befund(p, 'abrechnungen'),
          (erkannt: true, text: 'Alle 3 einmaligen Posten aus 2026 für 2027 eingetragen'));
    });

    test('mit einer einzigen in der Einzahl', () {
      final p = _pruefe(abrechnungen: [
        _abrechnung(1, 'Strom', DateTime.utc(2026, 3, 15)),
        _abrechnung(2, 'Strom', DateTime.utc(2027, 3, 15)),
      ]);
      expect(_befund(p, 'abrechnungen'),
          (erkannt: true, text: 'Einmaliger Posten aus 2026 für 2027 eingetragen'));
    });

    test('ohne Vorlage im Plan weder erkannt noch Befund', () {
      final p = _pruefe(
        abrechnungen: [_abrechnung(3, 'Kfz', DateTime.utc(2026, 10, 15), imPlan: false)],
      );
      expect(p.befunde.containsKey('abrechnungen'), isFalse);
      expect(_pruefe().befunde.containsKey('abrechnungen'), isFalse);
    });

    test('nur ein Posten zu einem Steuerbescheid: kein Befund', () {
      final posten = [_abrechnung(1, 'Steuernachzahlung 2025', DateTime.utc(2026, 6, 10))];

      expect(_befund(_pruefe(abrechnungen: posten), 'abrechnungen'),
          (erkannt: false, text: '1 aus 2026 noch nicht für 2027 eingetragen'));
      final p = _pruefe(abrechnungen: posten, steuerposten: {1});
      expect(p.befunde.containsKey('abrechnungen'), isFalse);
    });

    test('ein Posten zu einem Steuerbescheid zählt neben anderen nicht mit', () {
      final steuer = _abrechnung(8, 'Steuernachzahlung 2025', DateTime.utc(2026, 6, 10));
      final offen = _pruefe(abrechnungen: [...vorlagen, steuer], steuerposten: {8});
      expect(_befund(offen, 'abrechnungen'),
          (erkannt: false, text: '3 aus 2026 noch nicht für 2027 eingetragen'));

      final erkannt = _pruefe(
        abrechnungen: [
          steuer,
          _abrechnung(1, 'Strom', DateTime.utc(2026, 3, 15)),
          _abrechnung(2, 'Strom', DateTime.utc(2027, 3, 15)),
        ],
        steuerposten: {8},
      );
      expect(_befund(erkannt, 'abrechnungen'),
          (erkannt: true, text: 'Einmaliger Posten aus 2026 für 2027 eingetragen'));
    });
  });

  group('zaehler', () {
    test('erkannt, wenn jedes Abrechnungsjahr noch läuft; ein Vorrat zählt nicht', () {
      final p = _pruefe(zaehler: [
        _zaehler(1, 'Gas', beginn: DateTime.utc(2026, 1, 6)),
        _zaehler(2, 'Strom', beginn: DateTime.utc(2026, 10, 1)),
        _heizoel,
      ]);
      expect(_befund(p, 'zaehler'),
          (erkannt: true, text: 'Abrechnungsjahr bei allen Zählern aktuell'));
    });

    test('abgelaufen oder ohne Beginn fehlt die Abrechnung', () {
      final p = _pruefe(zaehler: [
        _zaehler(1, 'Strom', beginn: DateTime.utc(2026, 1, 5)),
        _zaehler(2, 'Gas'),
        _zaehler(3, 'Wasser', beginn: DateTime.utc(2026, 10, 1)),
      ]);
      expect(_befund(p, 'zaehler'), (erkannt: false, text: 'Abrechnung fehlt: Gas, Strom'));
    });

    test('ab dem Tag nach dem Ende ist sie offen, auch wenn die Rechnung noch Zeit hat', () {
      // Das Abrechnungsjahr endet am 04.01.2027.
      final p = _pruefe(
        zaehler: [_zaehler(1, 'Strom', beginn: DateTime.utc(2026, 1, 5))],
        stichtag: DateTime.utc(2027, 1, 5),
      );
      expect(_befund(p, 'zaehler'), (erkannt: false, text: 'Abrechnung fehlt: Strom'));
    });

    test('mehr als drei fehlende: die Zahl', () {
      final p = _pruefe(zaehler: [for (var i = 1; i <= 4; i++) _zaehler(i, 'Z$i')]);
      expect(_befund(p, 'zaehler')!.text, 'Abrechnung fehlt bei 4 von 4 Zählern');
    });

    test('nur ein Vorrat: weder erkannt noch Befund', () {
      expect(_pruefe(zaehler: [_heizoel]).befunde.containsKey('zaehler'), isFalse);
    });

    test('ohne Zähler ausgeblendet', () {
      expect(_pruefe().ausgeblendet['zaehler'], 'keine Zähler');
    });
  });

  group('parameter', () {
    test('ohne bekannten Stand kein Befund', () {
      expect(_pruefe().befunde.containsKey('parameter'), isFalse);
    });

    test('ohne Werte für das Folgejahr', () {
      final p = _pruefe(parameterFolgejahr: (anzahl: 0, vorlaeufig: 0));
      expect(_befund(p, 'parameter'),
          (erkannt: false, text: 'Für 2027 sind noch keine Werte eingetragen'));
    });

    test('mit vorläufigen Werten, auch in der Einzahl', () {
      expect(_befund(_pruefe(parameterFolgejahr: (anzahl: 67, vorlaeufig: 2)), 'parameter'),
          (erkannt: false, text: 'Für 2027 sind 2 Werte vorläufig'));
      expect(_befund(_pruefe(parameterFolgejahr: (anzahl: 67, vorlaeufig: 1)), 'parameter'),
          (erkannt: false, text: 'Für 2027 ist 1 Wert vorläufig'));
    });

    test('erkannt, wenn Werte da sind und keiner vorläufig ist', () {
      final p = _pruefe(parameterFolgejahr: (anzahl: 67, vorlaeufig: 0));
      expect(_befund(p, 'parameter'),
          (erkannt: true, text: 'Werte für 2027 eingetragen, keiner vorläufig'));
    });
  });

  group('Sperre nach dem Abschluss', () {
    Checklistenpruefung allesDa({required int planjahr, required DateTime stichtag}) => _pruefe(
          planjahr: planjahr,
          stichtag: stichtag,
          zaehler: [_zaehler(1, 'Gas', beginn: DateTime.utc(2026, 10, 1))],
          anfangssaldo: 2000,
          kontostandIst: 2000,
          abrechnungen: [_abrechnung(1, 'Strom', DateTime.utc(2026, 3, 15))],
          parameterFolgejahr: (anzahl: 67, vorlaeufig: 0),
        );
    const nachAbschluss = ['anfangssaldo', 'abrechnungen', 'zaehler', 'parameter'];

    test('vor dem Abschluss (Planjahr = J) keine Befunde danach – auch im Januar', () {
      final p = allesDa(planjahr: 2026, stichtag: DateTime.utc(2027, 1, 5));
      for (final s in nachAbschluss) {
        expect(p.befunde.containsKey(s), isFalse, reason: s);
      }
    });

    test('Abschluss im Dezember: bis zum 31.12. keine Befunde danach', () {
      for (final tag in [DateTime.utc(2026, 12, 3), DateTime.utc(2026, 12, 31)]) {
        final p = allesDa(planjahr: 2027, stichtag: tag);
        for (final s in nachAbschluss) {
          expect(p.befunde.containsKey(s), isFalse, reason: '$s am $tag');
        }
      }
    });

    test('ab dem 01.01. des neuen Jahres nach dem Abschluss normal', () {
      final p = allesDa(planjahr: 2027, stichtag: DateTime.utc(2027, 1, 2));
      expect(p.befunde['anfangssaldo']!.erkannt, isTrue);
      expect(p.befunde['abrechnungen'], isNotNull);
      expect(p.befunde['zaehler']!.erkannt, isTrue);
      expect(p.befunde['parameter']!.erkannt, isTrue);
    });
  });

  test('ausgeblendet in fester Reihenfolge der Gründe', () {
    final p = _pruefe(dezemberstand: (automatischAm: null));
    expect(p.ausgeblendet.values.toList(),
        ['keine Zähler', 'keine Zähler', 'keine Kredite', 'nichts im Vermögen']);
    expect(p.ausgeblendet.keys.toList(),
        ['zaehlerstaende', 'zaehler', 'kredite', 'vermoegensstaende']);
    expect(p.ausgeblendet.values.toSet().toList(),
        ['keine Zähler', 'keine Kredite', 'nichts im Vermögen']);
  });

  test('mit Kredit, Zähler und Vermögen wird nichts ausgeblendet', () {
    final p = _pruefe(zaehler: [_gas], hatKredite: true, etwasFestzuhalten: true);
    expect(p.ausgeblendet, isEmpty);
  });
}
