// Wann das Abrechnungsjahr eines Zählers endet, bis wann die Rechnung erwartet
// wird und ab wann die Abrechnung fehlt.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/jahresrechnung.dart';
import 'package:finanzplanung/domain/zaehler/medien.dart';
import 'package:flutter_test/flutter_test.dart';

Jahresrechnungslage? lage(
  String medium,
  DateTime? beginn,
  DateTime stichtag, {
  bool istVorrat = false,
  DateTime? abgeschlossenAm,
}) =>
    jahresrechnungslage(
      medium: medium,
      istVorrat: istVorrat,
      abrechnungsbeginn: beginn,
      abgeschlossenAm: abgeschlossenAm,
      stichtag: stichtag,
    );

void main() {
  const wochentage = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  String text(DateTime d) => '${wochentage[d.weekday - 1]}, ${d.day}.${d.month}.${d.year}';

  // Beginn, Medium, letzter Tag, erwartet bis, erster Tag „erwartet“, erster
  // Tag „fehlt“.
  final faelle = [
    (
      datum(2026, 1, 1), 'Strom', //
      'Do, 31.12.2026', 'Do, 11.2.2027', 'Fr, 1.1.2027', 'Fr, 12.2.2027',
    ),
    (
      datum(2025, 7, 1), 'Gas', //
      'Di, 30.6.2026', 'Di, 11.8.2026', 'Mi, 1.7.2026', 'Mi, 12.8.2026',
    ),
    (
      datum(2026, 1, 1), 'Wasser', //
      'Do, 31.12.2026', 'Mi, 31.3.2027', 'Fr, 1.1.2027', 'Do, 1.4.2027',
    ),
    (
      datum(2025, 7, 1), 'Fernwärme', //
      'Di, 30.6.2026', 'Mo, 28.9.2026', 'Mi, 1.7.2026', 'Di, 29.9.2026',
    ),
    // Beginn am Schalttag: Der 29.02. fehlt im Folgejahr.
    (
      datum(2028, 2, 29), 'Strom', //
      'Di, 27.2.2029', 'Di, 10.4.2029', 'Mi, 28.2.2029', 'Mi, 11.4.2029',
    ),
    // Beide Tage sind Sonntage; verschoben wird nichts.
    (
      datum(2026, 3, 1), 'Strom', //
      'So, 28.2.2027', 'So, 11.4.2027', 'Mo, 1.3.2027', 'Mo, 12.4.2027',
    ),
  ];

  for (final (beginn, medium, ende, erwartet, abErwartet, abFehlt) in faelle) {
    test('$medium ab ${text(beginn)}: Tage und Stufen', () {
      final l = lage(medium, beginn, beginn)!;
      expect((text(l.letzterTag), text(l.erwartetBis)), (ende, erwartet));
      expect(l.gesetzlich, medium == 'Strom' || medium == 'Gas');

      // Tag für Tag von vor dem Beginn bis lange danach: Jede Stufe beginnt
      // genau einmal.
      final wechsel = <(Jahresrechnungsstufe, String)>[];
      for (var tag = plusTage(beginn, -30); tag.isBefore(plusTage(beginn, 800));) {
        final stufe = lage(medium, beginn, tag)!.stufe;
        if (wechsel.isEmpty || wechsel.last.$1 != stufe) wechsel.add((stufe, text(tag)));
        tag = plusTage(tag, 1);
      }
      expect(wechsel, [
        (Jahresrechnungsstufe.laeuft, text(plusTage(beginn, -30))),
        (Jahresrechnungsstufe.erwartet, abErwartet),
        (Jahresrechnungsstufe.fehlt, abFehlt),
      ]);
    });
  }

  test('am letzten Tag läuft das Jahr noch, am erwarteten Tag fehlt noch nichts', () {
    final beginn = datum(2026, 1, 1);
    Jahresrechnungsstufe stufe(DateTime tag) => lage('Strom', beginn, tag)!.stufe;
    expect(stufe(datum(2026, 12, 31)), Jahresrechnungsstufe.laeuft);
    expect(stufe(datum(2027, 1, 1)), Jahresrechnungsstufe.erwartet);
    expect(stufe(datum(2027, 2, 11)), Jahresrechnungsstufe.erwartet);
    expect(stufe(datum(2027, 2, 12)), Jahresrechnungsstufe.fehlt);
  });

  test('ein nie abgerechneter Zähler zeigt „fehlt“, solange der Beginn stehen bleibt', () {
    expect(lage('Strom', datum(2019, 5, 1), datum(2026, 12, 3))!.stufe, Jahresrechnungsstufe.fehlt);
  });

  test('ein Jahr, das erst beginnt, läuft', () {
    final l = lage('Gas', datum(2027, 6, 1), datum(2026, 12, 3))!;
    expect(l.stufe, Jahresrechnungsstufe.laeuft);
    expect(l.letzterTag, datum(2028, 5, 31));
  });

  test('Vorrat, abgeschlossener Zähler und fehlender Beginn haben keine Lage', () {
    final beginn = datum(2025, 1, 1);
    final heute = datum(2026, 12, 3);
    expect(lage('Strom', beginn, heute), isNotNull);
    expect(lage('Strom', beginn, heute, istVorrat: true), isNull);
    expect(lage('Strom', null, heute), isNull);
    // „Abgeschlossen“ heißt: Ein Tag ist eingetragen – auch wenn es heute ist.
    expect(lage('Strom', beginn, heute, abgeschlossenAm: datum(2026, 11, 30)), isNull);
    expect(lage('Strom', beginn, heute, abgeschlossenAm: heute), isNull);
  });

  test('nur genau „Strom“ und „Gas“ zählen als Strom oder Gas', () {
    expect([for (final m in medienvorgaben.keys) if (istStromOderGas(m)) m], ['Strom', 'Gas']);
    for (final medium in ['Flüssiggas', 'strom', 'gas', 'Regenwasser', 'Strom ', '']) {
      expect(istStromOderGas(medium), isFalse, reason: medium);
      final l = lage(medium, datum(2026, 1, 1), datum(2027, 1, 1))!;
      expect((l.gesetzlich, l.erwartetBis), (false, datum(2027, 3, 31)), reason: medium);
    }
  });

  test('42 und 90 Tage', () {
    expect((tageBisRechnungStromGas, tageBisRechnungUebrige), (42, 90));
  });
}
