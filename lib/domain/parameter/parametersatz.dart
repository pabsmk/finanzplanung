import '../../data/seed/parameter_seed.dart';

/// Ein Parameterwert mit dem Jahr, ab dem er gilt.
typedef ParameterVersion = ({String schluessel, int gueltigAbJahr, double wert});

/// Je Schlüssel der Stand, der für [jahr] gilt: der jüngste nicht nach [jahr];
/// gibt es keinen, der früheste spätere – so lässt sich auch ein Jahr vor dem
/// ersten Stand rechnen.
Map<String, T> staendeFuerJahr<T>(
  int jahr,
  Iterable<T> staende, {
  required String Function(T) schluessel,
  required int Function(T) ab,
}) {
  final gewaehlt = <String, T>{};
  for (final s in staende) {
    final k = schluessel(s);
    final bisher = gewaehlt[k];
    if (bisher == null) {
      gewaehlt[k] = s;
      continue;
    }
    final a = ab(s), b = ab(bisher);
    final besser = a <= jahr ? b > jahr || a > b : b > jahr && a < b;
    if (besser) gewaehlt[k] = s;
  }
  return gewaehlt;
}

/// Alle Steuer- und Sozialparameter, wie sie für ein bestimmtes Jahr gelten.
///
/// Parameter sind versioniert: Für jedes Jahr gilt je Schlüssel der Wert mit
/// dem jüngsten `gueltigAbJahr`, das nicht nach diesem Jahr liegt. Ändert der
/// Gesetzgeber z. B. den Grundfreibetrag, kommt ein Eintrag mit neuem Jahr
/// dazu; ältere Jahre rechnen weiter mit ihrem Stand.
class Parametersatz {
  const Parametersatz(this.jahr, this._werte);

  factory Parametersatz.ausSeed(int jahr, Iterable<ParameterSeed> seed) =>
      Parametersatz(jahr, {for (final p in seed) p.schluessel: p.wert});

  /// Wählt aus allen Versionen die für [jahr] gültigen Werte aus.
  factory Parametersatz.fuerJahr(int jahr, Iterable<ParameterVersion> versionen) {
    final gewaehlt = <String, ParameterVersion>{};
    for (final v in versionen) {
      if (v.gueltigAbJahr > jahr) continue;
      final bisher = gewaehlt[v.schluessel];
      if (bisher == null || v.gueltigAbJahr > bisher.gueltigAbJahr) {
        gewaehlt[v.schluessel] = v;
      }
    }
    return Parametersatz(jahr, {for (final e in gewaehlt.entries) e.key: e.value.wert});
  }

  final int jahr;
  final Map<String, double> _werte;

  bool enthaelt(String schluessel) => _werte.containsKey(schluessel);

  /// Wert des Parameters, z. B. `wert('P_GFB')`.
  double wert(String schluessel) {
    final w = _werte[schluessel];
    if (w == null) {
      throw StateError('Parameter $schluessel ist für $jahr nicht hinterlegt');
    }
    return w;
  }
}
