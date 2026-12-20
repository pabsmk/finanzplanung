// Die Erklärung der Zeile „Kontostand (Prognose)“ im Jahresplan, Wort für
// Wort – mit und ohne Monate ohne Summe der Konten am Jahresanfang.
import 'package:finanzplanung/ui/jahresplan/jahresplan_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const s = 1000.0;

  /// Zwölf Summen: `null` in den ersten [ohne] Monaten, danach eine Summe.
  List<double?> summenAb(int ohne) => [for (var i = 0; i < 12; i++) i < ohne ? null : s];

  /// Im Planjahr 2027 am [stichtag].
  String? erklaerung(DateTime stichtag, List<double?> summen) =>
      prognoseerklaerung(2027, stichtag, summen);

  final imMai = DateTime(2027, 5, 20);
  final imApril = DateTime(2027, 4, 20);
  final imFebruar = DateTime(2027, 2, 10);
  final imDezember = DateTime(2027, 12, 20);
  final imFolgejahr = DateTime(2028, 1, 10);

  group('die Summe beginnt im Januar: die bisherigen Sätze', () {
    test('das Jahr läuft noch', () {
      expect(
        erklaerung(imFebruar, summenAb(0)),
        'Bis Ende Januar die Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach '
        'fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
      expect(
        erklaerung(imMai, summenAb(0)),
        'Bis Ende April die Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach '
        'fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
      // Im Dezember ist der November der letzte vorbeigegangene Monat.
      expect(
        erklaerung(imDezember, summenAb(0)),
        'Bis Ende November die Summe deiner Konten (rechnerisch, Kreditkarte als Minus), '
        'danach fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
    });

    test('das Planjahr ist vorbei', () {
      expect(
        erklaerung(imFolgejahr, summenAb(0)),
        'Je Monatsende die Summe deiner Konten (rechnerisch, Kreditkarte als Minus).',
      );
    });
  });

  group('die Summe beginnt erst nach dem Januar', () {
    test('Summe von März bis April, das Jahr läuft noch', () {
      expect(
        erklaerung(imMai, summenAb(2)),
        'Bis Ende Februar wie der Plan, vom Anfangssaldo aus gerechnet; von März bis April die '
        'Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach fortgeschrieben mit '
        'dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
    });

    test('nur ein vorbeigegangener Monat mit Summe', () {
      expect(
        erklaerung(imApril, summenAb(2)),
        'Bis Ende Februar wie der Plan, vom Anfangssaldo aus gerechnet; Ende März die Summe '
        'deiner Konten (rechnerisch, Kreditkarte als Minus), danach fortgeschrieben mit dem '
        'Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
    });

    test('das Planjahr ist vorbei', () {
      expect(
        erklaerung(imFolgejahr, summenAb(2)),
        'Bis Ende Februar wie der Plan, vom Anfangssaldo aus gerechnet; ab März je Monatsende '
        'die Summe deiner Konten (rechnerisch, Kreditkarte als Minus).',
      );
    });

    test('das Planjahr ist vorbei, nur der Dezember hat eine Summe', () {
      expect(
        erklaerung(imFolgejahr, summenAb(11)),
        'Bis Ende November wie der Plan, vom Anfangssaldo aus gerechnet; Ende Dezember die '
        'Summe deiner Konten (rechnerisch, Kreditkarte als Minus).',
      );
    });

    test('im Dezember ist der November der letzte Monat mit Summe', () {
      expect(
        erklaerung(imDezember, summenAb(2)),
        'Bis Ende Februar wie der Plan, vom Anfangssaldo aus gerechnet; von März bis November '
        'die Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach fortgeschrieben '
        'mit dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
      expect(
        erklaerung(imDezember, summenAb(10)),
        'Bis Ende Oktober wie der Plan, vom Anfangssaldo aus gerechnet; Ende November die '
        'Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach fortgeschrieben mit '
        'dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
    });

    test('nur der Januar ohne Summe', () {
      expect(
        erklaerung(imMai, summenAb(1)),
        'Bis Ende Januar wie der Plan, vom Anfangssaldo aus gerechnet; von Februar bis April '
        'die Summe deiner Konten (rechnerisch, Kreditkarte als Minus), danach fortgeschrieben '
        'mit dem Plan: Saldo plus Ausgaben auf eigene Konten.',
      );
    });
  });

  group('keine Erklärung', () {
    test('ohne Summe in einem vorbeigegangenen Monat', () {
      expect(erklaerung(imFolgejahr, List.filled(12, null)), isNull);
      // Summen erst ab dem Monat des Stichtags zählen nicht.
      expect(erklaerung(imApril, summenAb(3)), isNull);
    });

    test('in einem Planjahr, von dem noch kein Monat vorbei ist', () {
      expect(erklaerung(DateTime(2027, 1, 20), summenAb(0)), isNull);
      expect(erklaerung(DateTime(2026, 12, 20), summenAb(0)), isNull);
    });
  });
}
