import 'package:finanzplanung/app/anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fehler = StateError('nicht lesbar');
  final stapel = StackTrace.current;
  final AsyncValue<Object?> laedt = const AsyncLoading<int>();
  final AsyncValue<Object?> kaputt = AsyncError<int>(fehler, stapel);

  test('haben alle Quellen einen Wert, ist nichts offen', () {
    expect(nochNicht<String>([const AsyncData(1), const AsyncData('a')]), isNull);
  });

  test('lädt die erste offene Quelle, lädt das Ergebnis – auch wenn eine spätere einen Fehler '
      'hat', () {
    expect(nochNicht<String>([const AsyncData(1), laedt, kaputt]), isA<AsyncLoading<String>>());
  });

  test('hat die erste offene Quelle einen Fehler, kommt dieser Fehler – auch wenn eine spätere '
      'lädt', () {
    final ergebnis = nochNicht<String>([kaputt, laedt]);
    expect(ergebnis, isA<AsyncError<String>>());
    expect(ergebnis!.error, same(fehler));
    expect(ergebnis.stackTrace, same(stapel));
  });

  test('ein Fehler nach einem Wert kommt durch', () {
    final ergebnis = nochNicht<String>([const AsyncData(1), kaputt]);
    expect(ergebnis, isA<AsyncError<String>>());
    expect(ergebnis!.error, same(fehler));
  });

  test('ohne Quellen ist nichts offen', () {
    expect(nochNicht<String>(const []), isNull);
  });
}
