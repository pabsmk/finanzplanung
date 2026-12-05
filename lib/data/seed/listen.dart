// GENERIERT von tool/finanzmappe_export.py aus „Finanzplaner 2026.xlsx“ – nicht von Hand ändern.

/// Auswahllisten aus dem Blatt Einstellungen der Finanzmappe.
library;

/// Intervall → Zahlungen pro Jahr (tblIntervalle).
const intervalle = <String, int>{
  'monatlich': 12,
  'vierteljährlich': 4,
  'halbjährlich': 2,
  'jährlich': 1,
};

/// tblKatEinnahmen.
const kategorienEinnahmen = <String>[
  'Gehalt',
  'Nebeneinkommen',
  'Kindergeld & Zuschüsse',
  'Kapitalerträge',
  'Sonstiges',
  'Rente',
];

/// tblKatAusgaben.
const kategorienAusgaben = <String>[
  'Wohnen',
  'Energie',
  'Mobilität',
  'Lebensmittel',
  'Versicherungen',
  'Kommunikation & Medien',
  'Freizeit & Urlaub',
  'Gesundheit & Pflege',
  'Kinder',
  'Sparen & Vorsorge',
  'Sonstiges',
];

/// tblStatus.
const vertragsstatus = <String>[
  'Aktiv',
  'Gekündigt',
];

/// tblArt.
const kostenarten = <String>[
  'Fix',
  'Variabel',
];

/// tblTyp.
const buchungstypen = <String>[
  'Einnahme',
  'Ausgabe',
];

/// tblZahlungsart.
const zahlungsarten = <String>[
  'Kreditrate',
  'Sondertilgung',
  'Vertragszahlung',
];

/// tblPersonStatus.
const personenstatus = <String>[
  'Arbeitnehmer',
  'Rentner',
  'Rentner mit Job',
  'Nicht erwerbstätig',
];

/// tblKreditVerwendung.
const kreditverwendungen = <String>[
  'Konsum',
  'Baufinanzierung',
  'Modernisierung',
];

/// tblArtVermoegen.
const vermoegensarten = <String>[
  'Girokonto',
  'Tagesgeld',
  'Festgeld',
  'Depot / ETF',
  'Bausparen',
  'Altersvorsorge',
  'Sachwerte',
  'Sonstiges',
];

/// tblPrioritaet.
const prioritaeten = <String>[
  'Hoch',
  'Mittel',
  'Niedrig',
];

/// tblMedium.
const medien = <String>[
  'Strom',
  'Wasser',
  'Gas',
  'Heizung / Wärme',
  'Sonstiges',
];
