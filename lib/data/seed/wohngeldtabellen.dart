// GENERIERT von tool/finanzmappe_export.py aus „Finanzplaner 2026.xlsx“ – nicht von Hand ändern.

/// Wohngeldtabellen der Finanzmappe (Blatt Einstellungen), Stand 2025/2026.
library;

/// Rechtsstand der Tabellen, wie ihn das Blatt Zuschüsse nennt.
const wohngeldtabellenStand = '2025/2026';

/// Mietenstufen der Gemeinden (tblMietenstufe).
const mietenstufen = <String>['I', 'II', 'III', 'IV', 'V', 'VI', 'VII'];

/// Höchstbeträge für Miete und Belastung je Mietenstufe (tblWoGHoechst, Anlage 1 WoGG):
/// Zeilen für 1 bis 5 Haushaltsmitglieder, die letzte Zeile gilt je weiteres Mitglied.
const wohngeldHoechstbetraege = <List<double>>[
  [361.0, 408.0, 456.0, 511.0, 562.0, 615.0, 677.0],
  [437.0, 493.0, 551.0, 619.0, 680.0, 745.0, 820.0],
  [521.0, 587.0, 657.0, 737.0, 809.0, 887.0, 975.0],
  [608.0, 686.0, 766.0, 858.0, 946.0, 1035.0, 1139.0],
  [694.0, 782.0, 875.0, 982.0, 1080.0, 1183.0, 1302.0],
  [82.0, 94.0, 106.0, 119.0, 129.0, 149.0, 163.0],
];

/// Rechenwerte einer Haushaltsgröße (tblWoGKoeff): `a`, `b`, `c` nach Anlage 2 WoGG,
/// Mindestwerte für Miete und Einkommen nach Anlage 3, dazu Heizkostenentlastung und
/// Klimakomponente (§ 12 Abs. 6 und 7 WoGG; nur bis 5 Haushaltsmitglieder).
typedef WohngeldwerteSeed = ({
  double a,
  double b,
  double c,
  double mMin,
  double yMin,
  double? heizkosten,
  double? klima,
});

/// Die Rechenwerte für 1 bis 12 Haushaltsmitglieder.
const wohngeldwerte = <WohngeldwerteSeed>[
  (a: 0.04, b: 0.0004797, c: 4.08e-05, mMin: 54.0, yMin: 396.0, heizkosten: 110.4, klima: 19.2),
  (a: 0.03, b: 0.0003571, c: 3.04e-05, mMin: 67.0, yMin: 679.0, heizkosten: 142.6, klima: 24.8),
  (a: 0.02, b: 0.0002917, c: 2.45e-05, mMin: 79.0, yMin: 906.0, heizkosten: 170.2, klima: 29.6),
  (a: 0.01, b: 0.0002163, c: 1.76e-05, mMin: 92.0, yMin: 1132.0, heizkosten: 197.8, klima: 34.4),
  (a: 0.0, b: 0.0001907, c: 1.72e-05, mMin: 103.0, yMin: 1358.0, heizkosten: 225.4, klima: 39.2),
  (a: -0.01, b: 0.0001722, c: 1.66e-05, mMin: 103.0, yMin: 1585.0, heizkosten: null, klima: null),
  (a: -0.02, b: 0.0001592, c: 1.65e-05, mMin: 115.0, yMin: 1811.0, heizkosten: null, klima: null),
  (a: -0.03, b: 0.0001583, c: 1.65e-05, mMin: 128.0, yMin: 2037.0, heizkosten: null, klima: null),
  (a: -0.04, b: 0.0001376, c: 1.66e-05, mMin: 140.0, yMin: 2264.0, heizkosten: null, klima: null),
  (a: -0.06, b: 0.0001249, c: 1.66e-05, mMin: 152.0, yMin: 2490.0, heizkosten: null, klima: null),
  (a: -0.09, b: 0.0001141, c: 1.96e-05, mMin: 187.0, yMin: 2717.0, heizkosten: null, klima: null),
  (a: -0.12, b: 0.0001107, c: 2.21e-05, mMin: 298.0, yMin: 2943.0, heizkosten: null, klima: null),
];
