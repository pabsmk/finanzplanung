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
