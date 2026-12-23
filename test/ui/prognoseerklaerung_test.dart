// Die Erklärung der Zeile „Kontostand (Prognose)“ im Jahresplan, Wort für
// Wort – mit und ohne Monate ohne Summe der Konten am Jahresanfang, mit und
// ohne überfällige einmalige Posten im laufenden Monat.
import 'package:finanzplanung/domain/jahresplan/prognose.dart';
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

  group('mit überfälligen einmaligen Posten: ein Satz dahinter', () {
    const bisApril = 'Bis Ende April die Summe deiner Konten (rechnerisch, Kreditkarte als '
        'Minus), danach fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.';
    final mai = DateTime.utc(2027, 5);

    String? mitNachtrag(int anzahl, double summe) => prognoseerklaerung(
          2027,
          imMai,
          summenAb(0),
          nachtrag: (monat: mai, anzahl: anzahl, summe: summe),
        );

    test('ein Posten', () {
      expect(
        mitNachtrag(1, -300),
        '$bisApril Im Mai zählt außerdem ein überfälliger einmaliger Posten mit '
        '(-300,00\u00A0€).',
      );
    });

    test('mehrere Posten, mit ihrer Summe', () {
      expect(
        mitNachtrag(2, -250),
        '$bisApril Im Mai zählen außerdem 2 überfällige einmalige Posten mit '
        '(-250,00\u00A0€).',
      );
    });

    test('überwiegt ein Guthaben, steht die Summe mit Plus', () {
      expect(
        mitNachtrag(1, 50),
        '$bisApril Im Mai zählt außerdem ein überfälliger einmaliger Posten mit '
        '(+50,00\u00A0€).',
      );
    });

    test('der Monat ist der des Nachtrags', () {
      expect(
        prognoseerklaerung(
          2027,
          imDezember,
          summenAb(0),
          nachtrag: (monat: DateTime.utc(2027, 12), anzahl: 3, summe: -1234.5),
        ),
        endsWith(' Im Dezember zählen außerdem 3 überfällige einmalige Posten mit '
            '(-1.234,50\u00A0€).'),
      );
    });

    test('ohne Nachtrag bleibt der Text Wort für Wort', () {
      expect(prognoseerklaerung(2027, imMai, summenAb(0), nachtrag: null), bisApril);
    });

    test('ohne Erklärung auch kein Satz zum Nachtrag', () {
      final Prognosenachtrag nachtrag = (monat: DateTime.utc(2027, 4), anzahl: 1, summe: -300);
      expect(prognoseerklaerung(2027, imApril, summenAb(3), nachtrag: nachtrag), isNull);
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
