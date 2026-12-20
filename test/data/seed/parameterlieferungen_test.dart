import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart';
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027_lieferung3.dart';
import 'package:finanzplanung/domain/parameter/parameterlieferung.dart';
import 'package:flutter_test/flutter_test.dart';

/// Die jüngste Lieferung je Schlüssel und Jahr.
Map<int, Map<String, GelieferterWert>> _jeJahr() {
  final jeJahr = <int, Map<String, GelieferterWert>>{};
  for (final l in parameterlieferungen) {
    for (final MapEntry(key: jahr, value: werte) in l.jahre.entries) {
      for (final w in werte) {
        (jeJahr[jahr] ??= {})[w.schluessel] = w;
      }
    }
  }
  return jeJahr;
}

void main() {
  test('die Lieferungen sind lückenlos von 1 an nummeriert', () {
    expect([for (final l in parameterlieferungen) l.nummer],
        [for (var i = 1; i <= parameterlieferungen.length; i++) i]);
  });

  test('Lieferung 1 gleicht Zeile für Zeile den Parameterwerten des Altstands v14', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // Auf einer Kopie: Der Altstand selbst bleibt unberührt.
    final ordner = Directory.systemTemp.createTempSync('finanzplanung-lieferung');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final kopie = File('test/fixtures/schema/finanzplanung-v14.sqlite')
        .copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
    final alt = <(String, int, double, String, String)>[];
    final db = AppDatenbank(NativeDatabase(kopie, setup: (dynamic roh) {
      for (final z in roh.select('SELECT * FROM parameterwerte ORDER BY rowid')) {
        alt.add((
          z['schluessel'] as String,
          z['gueltig_ab_jahr'] as int,
          (z['wert'] as num).toDouble(),
          z['bezeichnung'] as String,
          z['hinweis'] as String,
        ));
      }
    }));
    await db.customSelect('SELECT 1').get();
    await db.close();

    final erste = parameterlieferungen.first;
    expect(erste.jahre.keys, [2026]);
    expect(alt, hasLength(67));
    expect(
      [
        for (final w in erste.jahre[2026]!)
          (w.schluessel, 2026, w.wert, w.bezeichnung!, w.hinweis),
      ],
      alt,
    );
  });

  test('Lieferung 2 bringt genau die Werte ab 2027, als Konstante', () {
    final zweite = parameterlieferungen[1];
    expect(zweite.nummer, 2);
    expect(zweite.jahre.keys, [2027]);
    expect(identical(zweite.jahre[2027], steuerparameter2027), isTrue);
  });

  group('Lieferung 3', () {
    final dritte = parameterlieferungen[2];
    final zweite = {for (final w in steuerparameter2027) w.schluessel: w};
    // Was seit Lieferung 2 verkündet, beschlossen oder unverändert geltendes Recht ist.
    const bestaetigt = [
      'P_AVHoechst',
      'P_FBAlleinerz',
      'P_PVKinderlos',
      'P_RBPaar',
      'P_RBSingle',
      'P_WoGFaktor',
      'P_WoGHeizMehr',
      'P_WoGKlimaMehr',
      'P_WoGMin',
    ];
    // Der Tarif und was am Entwurf zur Einkommensteuer hängt, dazu der
    // Kinderzuschlag: noch nicht beschlossen.
    const weiterVorlaeufig = {
      'P_A2', 'P_A3', 'P_ANPausch', 'P_B2', 'P_B3', 'P_C3', 'P_D4', 'P_D5', 'P_GFB',
      'P_HWMax', 'P_HWQuote', 'P_KiG', 'P_KiZMax', 'P_R4', 'P_R5', 'P_Z2', 'P_Z3', 'P_Z4',
    };

    /// Der Bestand einer Datenbank mit Lieferung 1 und 2, ohne eigenen Wert.
    List<Parameterzeile> bestand() => [
          for (final l in parameterlieferungen.take(2))
            for (final MapEntry(key: jahr, value: werte) in l.jahre.entries)
              for (final w in werte)
                (schluessel: w.schluessel, jahr: jahr, wert: w.wert, hinweis: w.hinweis),
        ];

    test('nennt genau neun Schlüssel für 2027, als Konstante', () {
      expect(dritte.nummer, 3);
      expect(dritte.jahre.keys, [2027]);
      expect(identical(dritte.jahre[2027], steuerparameter2027Lieferung3), isTrue);
      expect([for (final w in steuerparameter2027Lieferung3) w.schluessel], bestaetigt);
    });

    test('Wert und Hinweis wie in Lieferung 2, dort vorläufig, hier nicht', () {
      for (final w in steuerparameter2027Lieferung3) {
        final vorher = zweite[w.schluessel]!;
        expect(w.wert, vorher.wert, reason: w.schluessel);
        expect(w.hinweis, vorher.hinweis, reason: w.schluessel);
        expect(w.vorlaeufig, isFalse, reason: w.schluessel);
        expect(vorher.vorlaeufig, isTrue, reason: w.schluessel);
        expect((w.bezeichnung, w.einheit), (null, null), reason: w.schluessel);
      }
    });

    test('der jüngste gelieferte Wert: die neun geliefert, 18 weiter vorläufig', () {
      for (final k in bestaetigt) {
        final w = gelieferterWert(k, 2027, parameterlieferungen)!;
        expect(identical(w, steuerparameter2027Lieferung3.singleWhere((x) => x.schluessel == k)),
            isTrue,
            reason: k);
        expect(herkunft(schluessel: k, jahr: 2027, wert: w.wert, lieferungen: parameterlieferungen),
            Parameterherkunft.geliefert,
            reason: k);
      }
      // In Lieferung 2 vorläufig, ohne die neun.
      expect(
        {
          for (final w in steuerparameter2027)
            if (w.vorlaeufig && !bestaetigt.contains(w.schluessel)) w.schluessel,
        },
        weiterVorlaeufig,
      );
      for (final k in weiterVorlaeufig) {
        expect(
            herkunft(
              schluessel: k,
              jahr: 2027,
              wert: zweite[k]!.wert,
              lieferungen: parameterlieferungen,
            ),
            Parameterherkunft.vorlaeufig,
            reason: k);
      }
      // Über alle Lieferungen gerechnet; in Lieferung 2 allein waren es 27.
      expect(
        {
          for (final k in parameterkatalog.keys)
            if (gelieferterWert(k, 2027, parameterlieferungen)?.vorlaeufig ?? false) k,
        },
        weiterVorlaeufig,
      );
      expect(steuerparameter2027.where((w) => w.vorlaeufig), hasLength(27));
    });

    test('auf einem Bestand mit Lieferung 2 plant sie nichts, nur die Marke 3', () {
      final plan = planeLieferung(
        bestand: bestand(),
        lieferungen: parameterlieferungen,
        eingespielt: 2,
      );
      expect(plan.neu, isEmpty);
      expect(plan.ersetzt, isEmpty);
      expect(plan.beibehalten, isEmpty);
      expect(plan.stand, 3);
    });

    test('die Übersicht 2027 ohne eigenen Wert: 3 geändert, 18 vorläufig, 46 unverändert', () {
      final uebersicht = berechneJahresuebersicht(
        jahr: 2027,
        bestand: bestand(),
        lieferungen: parameterlieferungen,
      );
      expect(
        {for (final s in Vergleichsstatus.values) s: uebersicht.anzahl(s)},
        {
          Vergleichsstatus.vorlaeufig: 18,
          Vergleichsstatus.ohneStand: 0,
          Vergleichsstatus.beibehalten: 0,
          Vergleichsstatus.eigenerWert: 0,
          Vergleichsstatus.geaendert: 3,
          Vergleichsstatus.unveraendert: 46,
        },
      );
      expect(
        {
          for (final z in uebersicht.zeilen)
            if (z.status == Vergleichsstatus.geaendert) z.schluessel,
        },
        {'P_AVHoechst', 'P_PVKinderlos', 'P_WoGMin'},
      );
      expect(
        {
          for (final z in uebersicht.zeilen)
            if (z.status == Vergleichsstatus.vorlaeufig) z.schluessel,
        },
        weiterVorlaeufig,
      );
      expect(uebersicht.aenderungen, hasLength(21));
    });
  });

  // Eine Lieferung darf nur einzelne Werte bestätigen; deshalb zählt hier der
  // jüngste gelieferte Wert je Schlüssel über alle Lieferungen.
  test('für jedes gelieferte Jahr hat jeder Schlüssel des Katalogs einen Wert', () {
    for (final MapEntry(key: jahr, value: werte) in _jeJahr().entries) {
      expect(werte.keys.toSet(), parameterkatalog.keys.toSet(), reason: '$jahr');
    }
  });

  test('kein Schlüssel kommt in einer Lieferung und einem Jahr doppelt vor', () {
    for (final l in parameterlieferungen) {
      for (final MapEntry(key: jahr, value: werte) in l.jahre.entries) {
        final schluessel = [for (final w in werte) w.schluessel];
        expect(schluessel.toSet(), hasLength(schluessel.length),
            reason: 'Lieferung ${l.nummer}, $jahr');
      }
    }
  });

  test('Bezeichnung und Einheit: in Lieferung 1 überall, danach nur für neue Schlüssel', () {
    final bekannt = <String>{};
    for (final l in parameterlieferungen) {
      for (final werte in l.jahre.values) {
        for (final w in werte) {
          if (l.nummer == 1 || !bekannt.contains(w.schluessel)) {
            expect(w.bezeichnung, isNotNull, reason: w.schluessel);
            expect(w.einheit, isNotNull, reason: w.schluessel);
          }
        }
      }
      for (final werte in l.jahre.values) {
        bekannt.addAll([for (final w in werte) w.schluessel]);
      }
    }
  });

  test('Prozentwerte liegen zwischen 0 und 1', () {
    for (final l in parameterlieferungen) {
      for (final werte in l.jahre.values) {
        for (final w in werte) {
          if (parameterkatalog[w.schluessel]!.einheit == Parametereinheit.prozent) {
            expect(w.wert, inInclusiveRange(0, 1), reason: '${l.nummer}: ${w.schluessel}');
          }
        }
      }
    }
  });

  test('kein Hinweis spricht von „vorläufig“', () {
    for (final l in parameterlieferungen) {
      for (final werte in l.jahre.values) {
        for (final w in werte) {
          expect(w.hinweis.toLowerCase(), isNot(contains('vorläufig')), reason: w.schluessel);
        }
      }
    }
  });

  test('die persönlichen Parameter stehen im Katalog', () {
    expect(parameterkatalog.keys, containsAll(persoenlicheParameter));
  });

  test('das neueste Parameterjahr ist 2027; der Kirchensteuersatz ist der Regelsatz', () {
    expect(neuestesParameterjahr, 2027);
    final kiSt = steuerparameter2027.singleWhere((w) => w.schluessel == 'P_KiSt');
    expect(kiSt.wert, 0.09);
    expect(kiSt.vorlaeufig, isFalse);
  });
}
