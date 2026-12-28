import 'excel/datum.dart';

/// Ostersonntag nach der gregorianischen Osterformel.
DateTime ostersonntag(int jahr) {
  final a = jahr % 19;
  final b = jahr ~/ 100;
  final c = jahr % 100;
  final d = b ~/ 4;
  final e = b % 4;
  final f = (b + 8) ~/ 25;
  final g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4;
  final k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;
  return datum(jahr, n ~/ 31, n % 31 + 1);
}

/// Die neun Feiertage, die in ganz Deutschland gelten. Regionale kennt die App
/// nicht; 24.12. und 31.12. sind keine Feiertage.
Set<DateTime> bundesweiteFeiertage(int jahr) {
  final ostern = ostersonntag(jahr);
  return {
    datum(jahr, 1, 1), // Neujahr
    plusTage(ostern, -2), // Karfreitag
    plusTage(ostern, 1), // Ostermontag
    datum(jahr, 5, 1), // 1. Mai
    plusTage(ostern, 39), // Christi Himmelfahrt
    plusTage(ostern, 50), // Pfingstmontag
    datum(jahr, 10, 3), // 3. Oktober
    datum(jahr, 12, 25), // 1. Weihnachtstag
    datum(jahr, 12, 26), // 2. Weihnachtstag
  };
}

/// Der [tag] selbst oder, wenn er auf ein Wochenende oder einen Feiertag fällt,
/// der nächste Werktag.
DateTime naechsterWerktag(DateTime tag) {
  var t = nurDatum(tag);
  while (t.weekday >= DateTime.saturday || bundesweiteFeiertage(t.year).contains(t)) {
    t = plusTage(t, 1);
  }
  return t;
}
