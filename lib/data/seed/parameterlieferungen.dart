import 'parameter_seed.dart';
import 'steuerparameter_2026.dart';
import 'steuerparameter_2027.dart';
import 'steuerparameter_2027_lieferung3.dart';

/// Alle Parameterlieferungen, älteste zuerst. Eine ausgelieferte Lieferung
/// ändert sich nie mehr – die App erkennt eigene Werte am Vergleich mit ihr.
/// Eine Berichtigung kommt als neue Lieferung hinten dazu.
final parameterlieferungen = <Parameterlieferung>[
  // Der Stand, mit dem jede Datenbank seit der ersten Version angelegt wird.
  Parameterlieferung(nummer: 1, jahre: {
    2026: [
      for (final p in steuerparameter2026)
        GelieferterWert(p.schluessel, p.wert, p.hinweis,
            bezeichnung: p.bezeichnung, einheit: p.einheit),
    ],
  }),
  const Parameterlieferung(nummer: 2, jahre: {2027: steuerparameter2027}),
  // Bestätigt nur Werte, die vorher vorläufig waren – ohne neue Zahl.
  const Parameterlieferung(nummer: 3, jahre: {2027: steuerparameter2027Lieferung3}),
];

/// Werte, die vom Haushalt abhängen: Eine Lieferung legt für sie keinen neuen
/// Stand an, wenn der Nutzer den bisherigen Wert geändert hat.
const persoenlicheParameter = {'P_KiSt', 'P_KVZusatz'};

/// Bezeichnung und Einheit je Schlüssel – aus der jüngsten Lieferung, die sie
/// nennt.
final Map<String, ({String bezeichnung, Parametereinheit einheit})> parameterkatalog =
    _katalog();

/// Das jüngste Jahr, für das eine Lieferung Werte bringt.
final int neuestesParameterjahr = [
  for (final l in parameterlieferungen) ...l.jahre.keys,
].reduce((a, b) => a > b ? a : b);

Map<String, ({String bezeichnung, Parametereinheit einheit})> _katalog() {
  final katalog = <String, ({String bezeichnung, Parametereinheit einheit})>{};
  for (final lieferung in parameterlieferungen) {
    for (final jahr in lieferung.jahre.keys.toList()..sort()) {
      for (final w in lieferung.jahre[jahr]!) {
        final bisher = katalog[w.schluessel];
        final bezeichnung = w.bezeichnung ?? bisher?.bezeichnung;
        final einheit = w.einheit ?? bisher?.einheit;
        if (bezeichnung == null || einheit == null) continue;
        katalog[w.schluessel] = (bezeichnung: bezeichnung, einheit: einheit);
      }
    }
  }
  return katalog;
}
