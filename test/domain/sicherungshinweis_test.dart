import 'package:finanzplanung/domain/sicherung/sicherungshinweis.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Stichtag der Finanzmappe.
  final stichtag = DateTime.utc(2026, 12, 3);

  Zweitordnerstand? stand(String zuletzt, {String ordner = r'E:\Sicherung'}) =>
      zweitordnerstand(ordner: ordner, zuletzt: zuletzt, stichtag: stichtag);

  group('zweitordnerstand', () {
    test('ohne zweiten Ordner gibt es keinen Stand', () {
      expect(stand('2026-12-01T08:12:00.000', ordner: ''), isNull);
      expect(stand('', ordner: '  '), isNull);
    });

    test('nennt Ordner, Zeitpunkt und Alter der jüngsten Sicherung', () {
      final heute = stand('2026-12-03T08:12:00.000')!;
      expect(heute.ordner, r'E:\Sicherung');
      expect(heute.zuletzt, DateTime(2026, 12, 3, 8, 12));
      expect(heute.tage, 0);
      expect(heute.ueberfaellig, isFalse);

      // Es zählen Kalendertage, nicht Stunden.
      expect(stand('2026-12-02T23:59:00.000')!.tage, 1);
      expect(stand('2026-11-30T00:00:01.000')!.tage, 3);
    });

    test('nach 14 Tagen ist die Sicherung noch nicht überfällig, nach 15 schon', () {
      final vierzehn = stand('2026-11-19T19:40:00.000')!;
      expect(vierzehn.tage, zweitordnerWarnfristTage);
      expect(vierzehn.ueberfaellig, isFalse);

      final fuenfzehn = stand('2026-11-18T19:40:00.000')!;
      expect(fuenfzehn.tage, 15);
      expect(fuenfzehn.ueberfaellig, isTrue);
    });

    test('wurde noch nie dorthin gesichert, ist sie überfällig', () {
      for (final wert in ['', '  ', 'gestern']) {
        final nie = stand(wert)!;
        expect(nie.zuletzt, isNull, reason: wert);
        expect(nie.tage, isNull, reason: wert);
        expect(nie.ueberfaellig, isTrue, reason: wert);
      }
    });
  });

  test('das Alter einer Sicherung in Worten', () {
    expect(alterText(null), 'noch nie');
    expect(alterText(0), 'heute');
    expect(alterText(1), 'gestern');
    expect(alterText(3), 'vor 3 Tagen');
    expect(alterText(16), 'vor 16 Tagen');
    // Die Uhr des Rechners wurde zurückgestellt.
    expect(alterText(-2), 'heute');
  });
}
