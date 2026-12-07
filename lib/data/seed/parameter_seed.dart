/// Wie der Wert eines Parameters angezeigt und eingegeben wird.
enum Parametereinheit {
  /// Betrag in Euro.
  euro,

  /// Anteil; gespeichert als Bruchteil (0,25 für 25 %).
  prozent,

  /// Reine Zahl, z. B. ein Faktor des Steuertarifs.
  zahl,
}

/// Ein Steuer- oder Sozialparameter aus der Finanzmappe.
class ParameterSeed {
  const ParameterSeed(
    this.schluessel,
    this.wert,
    this.bezeichnung,
    this.hinweis, [
    this.einheit = Parametereinheit.zahl,
  ]);

  /// Name des Excel-Bereichs, z. B. `P_GFB` – unter diesem Namen stehen die
  /// Parameter auch in den Excel-Formeln der Spezifikation.
  final String schluessel;
  final double wert;
  final String bezeichnung;
  final String hinweis;
  final Parametereinheit einheit;
}

/// Ein Wert, wie ihn eine Lieferung für ein Jahr bringt.
class GelieferterWert {
  const GelieferterWert(
    this.schluessel,
    this.wert,
    this.hinweis, {
    this.vorlaeufig = false,
    this.bezeichnung,
    this.einheit,
  });

  final String schluessel;

  /// Prozente als Bruchteil, wie in der Datenbank.
  final double wert;

  /// Rechtsgrundlage oder Erläuterung – nie „vorläufig“: Der Text bliebe
  /// stehen, wenn der Nutzer den Wert ändert.
  final String hinweis;

  /// Der Wert war bei Redaktionsschluss noch nicht beschlossen.
  final bool vorlaeufig;

  /// Nur für einen Schlüssel, den keine frühere Lieferung kennt.
  final String? bezeichnung;

  /// Wie [bezeichnung].
  final Parametereinheit? einheit;
}

/// Eine Lieferung: einmal ausgeliefert, bleibt sie, wie sie ist.
class Parameterlieferung {
  const Parameterlieferung({required this.nummer, required this.jahre});

  /// 1, 2, 3 … lückenlos.
  final int nummer;

  /// Jahr → Werte, die ab diesem Jahr gelten.
  final Map<int, List<GelieferterWert>> jahre;
}
