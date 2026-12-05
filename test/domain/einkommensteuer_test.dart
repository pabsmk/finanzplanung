import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/einkommensteuer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final p = Parametersatz.ausSeed(2026, steuerparameter2026);

  group('Einkommensteuer-Tarif 2026 (§ 32a EStG)', () {
    test('Testfälle 1–3 der Spezifikation (Grundtarif)', () {
      expect(einkommensteuerGrundtarif(15000, p), 435);
      expect(einkommensteuerGrundtarif(40000, p), 7209);
      expect(einkommensteuerGrundtarif(100000, p), 30864);
    });

    test('bis zum Grundfreibetrag fällt keine Steuer an', () {
      expect(einkommensteuerGrundtarif(0, p), 0);
      expect(einkommensteuerGrundtarif(-500, p), 0);
      expect(einkommensteuerGrundtarif(12348, p), 0);
    });

    test('der Tarif springt an den Zonengrenzen nicht', () {
      for (final grenze in ['P_GFB', 'P_Z2', 'P_Z3', 'P_Z4']) {
        final x = p.wert(grenze);
        final sprung = einkommensteuerGrundtarif(x + 1, p) - einkommensteuerGrundtarif(x, p);
        expect(sprung, inInclusiveRange(0, 1), reason: 'Grenze $grenze');
      }
    });

    test('Splittingtarif: Beispiel der Finanzmappe (Steuer!E75)', () {
      expect(einkommensteuer(48609.20, p, zusammenveranlagung: true), 5334);
      expect(einkommensteuer(41385.20, p, zusammenveranlagung: false), 7651);
    });
  });

  group('Parameter je Jahr', () {
    const versionen = <ParameterVersion>[
      (schluessel: 'P_GFB', gueltigAbJahr: 2026, wert: 12348),
      (schluessel: 'P_GFB', gueltigAbJahr: 2028, wert: 13000),
      (schluessel: 'P_KiG', gueltigAbJahr: 2026, wert: 259),
    ];

    test('es gilt der jüngste Stand, der nicht nach dem Jahr liegt', () {
      expect(Parametersatz.fuerJahr(2026, versionen).wert('P_GFB'), 12348);
      expect(Parametersatz.fuerJahr(2027, versionen).wert('P_GFB'), 12348);
      expect(Parametersatz.fuerJahr(2028, versionen).wert('P_GFB'), 13000);
      expect(Parametersatz.fuerJahr(2030, versionen).wert('P_KiG'), 259);
    });

    test('für Jahre vor dem ersten Stand fehlt der Parameter', () {
      final satz = Parametersatz.fuerJahr(2025, versionen);
      expect(satz.enthaelt('P_GFB'), isFalse);
      expect(() => satz.wert('P_GFB'), throwsStateError);
    });
  });
}
