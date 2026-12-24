import 'package:finanzplanung/domain/jahresabschluss/abrechnungsvorschlaege.dart';
import 'package:flutter_test/flutter_test.dart';

AbrechnungVorlage _a(
  int id,
  String name,
  DateTime? faelligAm, {
  double betrag = -100,
  String quelle = '',
  bool beruecksichtigen = true,
}) =>
    (
      id: id,
      name: name,
      faelligAm: faelligAm,
      betrag: betrag,
      quelle: quelle,
      beruecksichtigen: beruecksichtigen,
    );

void main() {
  group('abrechnungsvorschlaege', () {
    test('schlägt jede Abrechnung des Jahres mit demselben Tag ein Jahr später vor', () {
      final v = abrechnungsvorschlaege([
        _a(1, 'Strom', DateTime.utc(2026, 3, 15), betrag: -42.5, quelle: 'Abrechnung'),
        _a(2, 'Strom', DateTime.utc(2025, 3, 15)),
        _a(3, 'Gas', DateTime.utc(2027, 1, 10)),
      ], 2026);

      expect(v, hasLength(1));
      expect(v.single.vorlage.id, 1);
      expect(v.single.neuesDatum, DateTime.utc(2027, 3, 15));
      expect(v.single.neuerName, 'Strom');
      expect(v.single.vorlage.betrag, -42.5);
      expect(v.single.vorlage.quelle, 'Abrechnung');
      expect(v.single.schonEingetragen, isFalse);
      expect(v.single.vorausgewaehlt, isTrue);
    });

    test('aus dem 29.02. wird der 28.02.', () {
      final v = abrechnungsvorschlaege([_a(1, 'Wasser', DateTime.utc(2028, 2, 29))], 2028);
      expect(v.single.neuesDatum, DateTime.utc(2029, 2, 28));
    });

    test('ohne Fälligkeit gibt es keinen Vorschlag', () {
      expect(abrechnungsvorschlaege([_a(1, 'Irgendwann', null)], 2026), isEmpty);
    });

    test('schon eingetragen ist, was im Folgejahr unter dem neuen Namen steht', () {
      final v = abrechnungsvorschlaege([
        _a(1, 'Einkommensteuer 2025', DateTime.utc(2026, 6, 30), betrag: 1045.3),
        _a(2, 'Einkommensteuer 2026', DateTime.utc(2027, 6, 30)),
        // Der alte Name im neuen Jahr zählt nicht – gesucht wird der neue.
        _a(3, 'Nebenkosten 2024/2025', DateTime.utc(2026, 11, 14)),
        _a(4, 'Nebenkosten 2024/2025', DateTime.utc(2027, 11, 14)),
      ], 2026);

      expect(v.map((x) => (x.neuerName, x.schonEingetragen)), [
        ('Einkommensteuer 2026', true),
        ('Nebenkosten 2025/2026', false),
      ]);
      expect(v.first.vorausgewaehlt, isFalse);
    });

    test('Groß- und Kleinschreibung und Leerzeichen am Rand zählen nicht', () {
      final v = abrechnungsvorschlaege([
        _a(1, 'Strom', DateTime.utc(2026, 3, 15)),
        _a(2, ' strom ', DateTime.utc(2027, 4, 2)),
      ], 2026);
      expect(v.single.schonEingetragen, isTrue);
    });

    test('von zwei gleichnamigen gilt nur so viele als eingetragen, wie im Folgejahr stehen', () {
      final v = abrechnungsvorschlaege([
        _a(1, 'Strom', DateTime.utc(2026, 9, 15)),
        _a(2, 'Strom', DateTime.utc(2026, 3, 15)),
        _a(3, 'strom ', DateTime.utc(2027, 3, 20)),
      ], 2026);

      expect(v.map((x) => (x.neuesDatum, x.schonEingetragen)), [
        (DateTime.utc(2027, 3, 15), true),
        (DateTime.utc(2027, 9, 15), false),
      ]);
    });

    test('„Im Plan: Nein“ ist nicht vorausgewählt und bleibt außerhalb des Plans', () {
      final v = abrechnungsvorschlaege([
        _a(1, 'Kfz-Steuer-Nachforderung', DateTime.utc(2026, 10, 15), beruecksichtigen: false),
      ], 2026);
      expect(v.single.vorausgewaehlt, isFalse);
      expect(v.single.vorlage.beruecksichtigen, isFalse);
    });

    test('sortiert nach neuem Datum, bei gleichem Tag nach id', () {
      final v = abrechnungsvorschlaege([
        _a(5, 'Nebenkosten', DateTime.utc(2028, 11, 14)),
        _a(4, 'Februar früh', DateTime.utc(2028, 2, 28)),
        _a(3, 'Februar spät', DateTime.utc(2028, 2, 29)),
        _a(1, 'Steuer', DateTime.utc(2028, 6, 30)),
      ], 2028);

      // Der 28. und der 29.02.2028 landen beide auf dem 28.02.2029; dann zählt die id.
      expect(v.map((x) => x.vorlage.id), [3, 4, 1, 5]);
    });

    test('„ohne“ übergeht die genannten Nummern als Vorlage, sonst nichts', () {
      final posten = [
        _a(1, 'Steuernachzahlung 2025', DateTime.utc(2026, 6, 10)),
        _a(2, 'Einkommensteuer 2025', DateTime.utc(2026, 6, 30)),
        _a(3, 'Strom', DateTime.utc(2026, 9, 15)),
      ];

      expect(abrechnungsvorschlaege(posten, 2026).map((x) => x.vorlage.id), [1, 2, 3]);
      expect(
        abrechnungsvorschlaege(posten, 2026, ohne: {1, 99})
            .map((x) => (x.vorlage.id, x.neuerName, x.schonEingetragen)),
        [(2, 'Einkommensteuer 2026', false), (3, 'Strom', false)],
      );
      expect(abrechnungsvorschlaege(posten, 2026, ohne: {1, 2, 3}), isEmpty);
    });

    test('im Folgejahr zählt auch ein Posten aus „ohne“ als schon eingetragen', () {
      final v = abrechnungsvorschlaege([
        _a(1, 'Steuernachzahlung 2025', DateTime.utc(2026, 6, 10)),
        _a(2, 'Steuernachzahlung 2026', DateTime.utc(2027, 6, 10)),
      ], 2026, ohne: {2});

      expect(v.map((x) => (x.vorlage.id, x.schonEingetragen)), [(1, true)]);
      expect(v.single.vorausgewaehlt, isFalse);
    });
  });

  group('nameFuersFolgejahr', () {
    test('rückt Jahreszahlen der letzten drei Jahre vor', () {
      expect(nameFuersFolgejahr('Einkommensteuer 2025', 2026), 'Einkommensteuer 2026');
      expect(nameFuersFolgejahr('Nebenkosten 2024/2025', 2026), 'Nebenkosten 2025/2026');
      expect(nameFuersFolgejahr('Grundsteuer 2026', 2026), 'Grundsteuer 2027');
    });

    test('lässt Namen ohne passende alleinstehende Jahreszahl unverändert', () {
      expect(nameFuersFolgejahr('Strom', 2026), 'Strom');
      expect(nameFuersFolgejahr('Kfz 1998', 2026), 'Kfz 1998');
      expect(nameFuersFolgejahr('Vertrag 20261', 2026), 'Vertrag 20261');
      expect(nameFuersFolgejahr('Rückzahlung 2023', 2026), 'Rückzahlung 2023');
      expect(nameFuersFolgejahr('Abschlag 2027', 2026), 'Abschlag 2027');
    });
  });
}
