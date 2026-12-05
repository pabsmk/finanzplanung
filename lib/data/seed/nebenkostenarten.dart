// GENERIERT von tool/finanzmappe_export.py aus „Finanzplaner 2026.xlsx“ – nicht von Hand ändern.

/// Eine übliche Kostenart der Nebenkostenabrechnung mit ihren Vorgaben.
class NebenkostenartSeed {
  const NebenkostenartSeed(this.kostenart, this.betrkv, this.umlagefaehig, this.schluessel,
      this.art35a, this.anteil35a);

  final String kostenart;

  /// Fundstelle in der Betriebskostenverordnung, z. B. `§ 2 Nr. 1`.
  final String betrkv;
  final bool umlagefaehig;
  final String schluessel;
  final String art35a;
  final double anteil35a;
}

/// Die Kostenarten aus dem Blatt Nebenkosten der Finanzmappe.
const nebenkostenarten = <NebenkostenartSeed>[
  NebenkostenartSeed('Grundsteuer', '§ 2 Nr. 1', true, 'Wohnfläche', '–', 0.0),
  NebenkostenartSeed('Wasser & Abwasser', '§ 2 Nr. 2/3', true, 'Personen', '–', 0.0),
  NebenkostenartSeed('Niederschlagswasser', '§ 2 Nr. 3', true, 'Wohnfläche', '–', 0.0),
  NebenkostenartSeed('Müllbeseitigung', '§ 2 Nr. 8', true, 'Personen', '–', 0.0),
  NebenkostenartSeed('Straßenreinigung', '§ 2 Nr. 8', true, 'Wohnfläche', '–', 0.0),
  NebenkostenartSeed('Hausreinigung', '§ 2 Nr. 9', true, 'Wohnfläche', 'Haushaltsnah', 1.0),
  NebenkostenartSeed('Gartenpflege', '§ 2 Nr. 10', true, 'Wohnfläche', 'Haushaltsnah', 1.0),
  NebenkostenartSeed('Allgemeinstrom', '§ 2 Nr. 11', true, 'Wohnfläche', '–', 0.0),
  NebenkostenartSeed('Schornsteinfeger', '§ 2 Nr. 12', true, 'Einheiten', 'Handwerker', 1.0),
  NebenkostenartSeed('Gebäudeversicherung', '§ 2 Nr. 13', true, 'Wohnfläche', '–', 0.0),
  NebenkostenartSeed('Hauswart', '§ 2 Nr. 14', true, 'Wohnfläche', 'Haushaltsnah', 1.0),
  NebenkostenartSeed('Kabel-TV (Sammelvertrag)', '–', false, 'Einheiten', '–', 0.0),
  NebenkostenartSeed('Verwaltungskosten', '–', false, 'Einheiten', '–', 0.0),
  NebenkostenartSeed('Heizkosten (Heizkostenabrechnung)', '§ 2 Nr. 4', true, 'Direkt / Verbrauch', '–', 0.0),
  NebenkostenartSeed('Warmwasser', '§ 2 Nr. 5', true, 'Direkt / Verbrauch', '–', 0.0),
  NebenkostenartSeed('Wartung Heizung & Messdienst', '§ 2 Nr. 4', true, 'Einheiten', 'Handwerker', 1.0),
];
