// GENERIERT von tool/finanzmappe_export.py aus „Finanzplaner 2026.xlsx“ – nicht von Hand ändern.

/// Ein Stichwort des Kontoimports: Steht es im Text einer Buchung, gilt seine Kategorie.
typedef StichwortSeed = ({String stichwort, String kategorie, String ziel});

/// Die Stichwörter aus dem Blatt Kontoimport der Finanzmappe in der Reihenfolge, in der
/// sie geprüft werden – ohne die Anbieter der Beispielverträge.
const stichwortliste = <StichwortSeed>[
  (stichwort: 'Gehalt', kategorie: 'Gehalt', ziel: 'Haushaltsbuch'),
  (stichwort: 'Lohn', kategorie: 'Gehalt', ziel: 'Haushaltsbuch'),
  (stichwort: 'Kindergeld', kategorie: 'Kindergeld & Zuschüsse', ziel: 'Haushaltsbuch'),
  (stichwort: 'Rente', kategorie: 'Rente', ziel: 'Haushaltsbuch'),
  (stichwort: 'Miete', kategorie: 'Wohnen', ziel: 'Haushaltsbuch'),
  (stichwort: 'REWE', kategorie: 'Lebensmittel', ziel: 'Haushaltsbuch'),
  (stichwort: 'EDEKA', kategorie: 'Lebensmittel', ziel: 'Haushaltsbuch'),
  (stichwort: 'ALDI', kategorie: 'Lebensmittel', ziel: 'Haushaltsbuch'),
  (stichwort: 'LIDL', kategorie: 'Lebensmittel', ziel: 'Haushaltsbuch'),
  (stichwort: 'ARAL', kategorie: 'Mobilität', ziel: 'Haushaltsbuch'),
  (stichwort: 'Tankstelle', kategorie: 'Mobilität', ziel: 'Haushaltsbuch'),
  (stichwort: 'Deutschlandticket', kategorie: 'Mobilität', ziel: 'Haushaltsbuch'),
  (stichwort: 'dm-drogerie', kategorie: 'Gesundheit & Pflege', ziel: 'Haushaltsbuch'),
  (stichwort: 'Apotheke', kategorie: 'Gesundheit & Pflege', ziel: 'Haushaltsbuch'),
  (stichwort: 'Kita', kategorie: 'Kinder', ziel: 'Haushaltsbuch'),
  (stichwort: 'Rundfunk', kategorie: 'Kommunikation & Medien', ziel: 'Haushaltsbuch'),
  (stichwort: 'Stadtwerke', kategorie: 'Energie', ziel: 'Zahlungen'),
  (stichwort: 'Versicherung', kategorie: 'Versicherungen', ziel: 'Zahlungen'),
  (stichwort: 'Rate ', kategorie: 'Kreditraten', ziel: 'Zahlungen'),
  (stichwort: 'Tilgung', kategorie: 'Kreditraten', ziel: 'Zahlungen'),
];
