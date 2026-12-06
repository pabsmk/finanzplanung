import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var jetzt = DateTime(2026, 12, 3, 8);

  /// Die Anbieter der App mit einer Uhr, die der Test stellt.
  ProviderContainer app() =>
      ProviderContainer(overrides: [uhrProvider.overrideWithValue(() => jetzt)]);

  setUp(() => jetzt = DateTime(2026, 12, 3, 8));

  group('die Zeit bis zum Tageswechsel', () {
    test('reicht bis kurz nach Mitternacht', () {
      expect(
        bisTageswechsel(DateTime(2026, 12, 3, 8)),
        const Duration(hours: 16) + stichtagNachlauf,
      );
      expect(
        bisTageswechsel(DateTime(2026, 12, 3, 23, 59, 59)),
        const Duration(seconds: 1) + stichtagNachlauf,
      );
      // Auch über das Jahresende.
      expect(
        bisTageswechsel(DateTime(2026, 12, 31, 12)),
        const Duration(hours: 12) + stichtagNachlauf,
      );
      // Um Mitternacht selbst liegt der nächste Wechsel einen ganzen Tag weit weg.
      expect(
        bisTageswechsel(DateTime(2026, 12, 4)),
        const Duration(hours: 24) + stichtagNachlauf,
      );
    });

    test('endet an jedem Tag des Jahres um Mitternacht – auch bei Zeitumstellung', () {
      for (var tag = 1; tag <= 365; tag++) {
        final frueh = DateTime(2026, 1, tag, 0, 30);
        final dauer = bisTageswechsel(frueh) - stichtagNachlauf;
        expect(frueh.add(dauer), DateTime(2026, 1, tag + 1), reason: '$frueh');
        // Ein Tag mit Zeitumstellung ist eine Stunde kürzer oder länger.
        expect(dauer.inMinutes, inInclusiveRange(22 * 60 + 30, 24 * 60 + 30), reason: '$frueh');
      }
    });

    test('rechnet bei einer Uhr in UTC mit deren Mitternacht', () {
      // Östlich von Greenwich liegt die Mitternacht der Ortszeit dann schon zurück.
      expect(
        bisTageswechsel(DateTime.utc(2026, 12, 3, 23, 59, 30)),
        const Duration(seconds: 30) + stichtagNachlauf,
      );
      expect(
        bisTageswechsel(DateTime.utc(2026, 12, 3, 0, 30)),
        const Duration(hours: 23, minutes: 30) + stichtagNachlauf,
      );
    });
  });

  group('der Stichtag', () {
    test('ist der Kalendertag der Uhr', () {
      jetzt = DateTime(2026, 12, 3, 23, 59, 59);
      final container = app();
      addTearDown(container.dispose);
      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 3));

      jetzt = DateTime(2026, 12, 4);
      container.invalidate(stichtagProvider);
      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 4));
    });

    testWidgets('erneuert sich kurz nach Mitternacht von selbst', (tester) async {
      jetzt = DateTime(2026, 12, 3, 23, 59, 30);
      final container = app();
      final tage = <DateTime>[];
      container.listen(stichtagProvider, (_, neu) => tage.add(neu), fireImmediately: true);
      expect(tage, [DateTime.utc(2026, 12, 3)]);

      // Um Mitternacht selbst geschieht noch nichts – erst nach dem Nachlauf.
      jetzt = DateTime(2026, 12, 4);
      await tester.pump(const Duration(seconds: 30));
      expect(tage, hasLength(1));

      jetzt = DateTime(2026, 12, 4, 0, 0, 1);
      await tester.pump(stichtagNachlauf);
      expect(tage, [DateTime.utc(2026, 12, 3), DateTime.utc(2026, 12, 4)]);

      // Der nächste Zeitgeber läuft bis zur folgenden Mitternacht.
      jetzt = DateTime(2026, 12, 5, 0, 0, 1);
      await tester.pump(const Duration(hours: 24));
      expect(tage.last, DateTime.utc(2026, 12, 5));

      // Ein laufender Zeitgeber ließe den Test scheitern.
      container.dispose();
    });

    testWidgets('wartet weiter, wenn die Uhr beim Wecken noch den alten Tag zeigt',
        (tester) async {
      jetzt = DateTime(2026, 12, 3, 23, 59, 30);
      final container = app();
      final tage = <DateTime>[];
      container.listen(stichtagProvider, (_, neu) => tage.add(neu), fireImmediately: true);

      // Die Uhr wurde zurückgestellt: Der Zeitgeber kommt, der Tag ist derselbe.
      jetzt = DateTime(2026, 12, 3, 23, 50);
      await tester.pump(const Duration(seconds: 31));
      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 3));
      expect(tage, [DateTime.utc(2026, 12, 3)]);

      jetzt = DateTime(2026, 12, 4, 0, 0, 1);
      await tester.pump(const Duration(minutes: 10, seconds: 1));
      expect(tage, [DateTime.utc(2026, 12, 3), DateTime.utc(2026, 12, 4)]);

      container.dispose();
    });

    testWidgets('stimmt auch ohne Zuhörer beim nächsten Lesen', (tester) async {
      jetzt = DateTime(2026, 12, 3, 23, 59, 30);
      final container = app();
      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 3));

      jetzt = DateTime(2026, 12, 4, 6);
      await tester.pump(const Duration(hours: 6, seconds: 30));
      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 4));

      container.dispose();
    });

    testWidgets('startet fest gesetzt keinen Zeitgeber', (tester) async {
      final container = ProviderContainer(
        overrides: [stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3))],
      );

      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 3));
      await tester.pump(const Duration(days: 2));
      expect(container.read(stichtagProvider), DateTime.utc(2026, 12, 3));

      // Bewusst ohne Abbau: Liefe jetzt noch ein Zeitgeber, scheiterte der Test.
    });
  });
}
