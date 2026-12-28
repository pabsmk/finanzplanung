import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/app/benachrichtigungsdienst.dart' show uhrProvider;
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/parameterlieferung_einspielen.dart';
import 'package:finanzplanung/data/seed/parameter_seed.dart' show Parameterlieferung;
import 'package:finanzplanung/data/seed/parameterlieferungen.dart';
import 'package:finanzplanung/data/steuererklaerungen_repository.dart' show Jahresrahmen;
import 'package:finanzplanung/domain/baufinanzierung/baufinanzierung.dart';
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/jahresabschluss/checklistenpruefung.dart';
import 'package:finanzplanung/domain/jahresabschluss/jahresabschluss.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/rente/rentenplanung.dart';
import 'package:finanzplanung/domain/steuer/aufteilung.dart';
import 'package:finanzplanung/domain/steuer/bescheidstand.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart' show Steuerform;
import 'package:finanzplanung/domain/steuer/erklaerungsschaetzung.dart';
import 'package:finanzplanung/domain/steuer/jahresangaben.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:finanzplanung/domain/termine/erinnerungen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/vermoegen/vermoegen.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeld.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:finanzplanung/ui/dashboard/dashboard_anbieter.dart';
import 'package:finanzplanung/ui/einstellungen/einstellungen_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/checkliste.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/jahresplan_anbieter.dart';
import 'package:finanzplanung/ui/jahresplan/prognose_anbieter.dart';
import 'package:finanzplanung/ui/steuer/erklaerungen_anbieter.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/termine/benachrichtigungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

/// Ein Haushalt, an dem sich zeigt, ob die App nach einem Umbau noch dasselbe
/// rechnet: ein Altstand und was daran geändert ist. Die Anweisungen sind rohes
/// SQL im Aufbau des Altstands, damit ein Umbau der Tabellen sie nicht
/// mitverändert.
typedef Vergleichshaushalt = ({String name, int stand, List<String> anweisungen});

/// Die Tage, an denen verglichen wird, je 10 Uhr: der Tag der Beispieldaten und
/// ein Tag im Jahr danach. Sie sind zugleich die Uhr der Datenbank.
final vergleichsstichtage = [DateTime(2026, 12, 3, 10), DateTime(2027, 3, 15, 10)];

/// Wie der [stichtag] in der Datei der Vergleichswerte heißt, etwa „2026-12-03“.
String stichtagname(DateTime stichtag) => _tagOderZeit(nurDatum(stichtag));

/// Ein kleiner Haushalt, dessen Beträge sich von Hand nachrechnen lassen. Die
/// festgehaltenen Belege passen zu den Kostenarten.
const _kleinerHaushalt = [
  '''
UPDATE nebenkosteneckdaten SET wohnflaeche = 78.5, personen = 2,
  vorauszahlung_monat = 160.0 WHERE id = 1''',
  'DELETE FROM nebenkostenpositionen',
  '''
INSERT INTO nebenkostenpositionen (id, kostenart, umlagefaehig, schluessel,
  kosten_haus, art35a, anteil35a) VALUES
  (1, 'Grundsteuer', 1, 'Wohnfläche', 3200.0, '–', 0.0),
  (2, 'Wasser und Abwasser', 1, 'Personen', 4940.0, '–', 0.0),
  (3, 'Hausreinigung', 1, 'Wohnfläche', 2560.0, 'Haushaltsnah', 1.0),
  (4, 'Schornsteinreinigung', 1, 'Einheiten', 512.35, 'Handwerker', 1.0),
  (5, 'Verwaltung', 0, 'Einheiten', 2100.0, '–', 0.0),
  (6, 'Heizung', 1, 'Direkt / Verbrauch', 911.27, '–', 0.0)''',
  'UPDATE steuerbelege SET betrag = 314.0 WHERE id = 18',
  'UPDATE steuerbelege SET betrag = 64.04 WHERE id = 19',
];

const _alsEigenheim = "UPDATE nebenkosteneckdaten SET wohnform = 'Eigenheim' WHERE id = 1";
const _ohneEckdaten = 'DELETE FROM nebenkosteneckdaten';
const _ohneFestgehalteneBelege = ['DELETE FROM steuerbelege WHERE id IN (18, 19)'];

/// 2026 ist abgeschlossen, und die Checkliste gehört noch dazu.
const _planjahr2027 = [
  "UPDATE einstellungen SET wert = '2027' WHERE schluessel = 'planjahr'",
  "UPDATE einstellungen SET wert = '2026' WHERE schluessel IN ('checkliste_jahr', 'steuerjahr')",
];

const _ohneKredite = [
  'DELETE FROM kredite',
  "DELETE FROM zahlungen WHERE zahlungsart IN ('Kreditrate', 'Sondertilgung')",
];

/// Kein Konto hat einen Stand; zu vergleichen bleibt der Kontostand laut Auszug.
const _kontenOhneStand = [
  'UPDATE konten SET anfangsstand = NULL, anfangsstand_am = NULL',
  'DELETE FROM kontoabgleiche',
];

const _ohneZaehler = [
  'DELETE FROM zaehler',
  'DELETE FROM zaehlerstaende',
  'DELETE FROM preisstaende',
  'DELETE FROM preisbestandteile',
  'DELETE FROM zaehlergutschriften',
  'DELETE FROM lieferungen',
  'DELETE FROM zaehlerabrechnungen',
];

const _ohneVermoegen = [
  'DELETE FROM vermoegenspositionen',
  'DELETE FROM vermoegensstaende',
  'DELETE FROM sparziele',
];

/// Alle Haushalte in der Reihenfolge, in der ihre Werte in der Datei stehen.
const vergleichshaushalte = <Vergleichshaushalt>[
  (name: 'Beispiel der Mappe', stand: 22, anweisungen: []),
  (name: 'derselbe, alt', stand: 14, anweisungen: []),
  (name: 'kleiner Haushalt', stand: 22, anweisungen: _kleinerHaushalt),
  (
    name: 'kleiner Haushalt, nicht festgehalten',
    stand: 22,
    anweisungen: [
      ..._kleinerHaushalt,
      ..._ohneFestgehalteneBelege,
      'UPDATE nebenkosteneckdaten SET paragraf35a_festgehalten_am = NULL WHERE id = 1',
    ],
  ),
  (
    name: 'kleiner Haushalt als Eigenheim',
    stand: 22,
    anweisungen: [..._kleinerHaushalt, _alsEigenheim],
  ),
  (
    name: 'kleiner Haushalt ohne Eckdaten',
    stand: 22,
    anweisungen: [..._kleinerHaushalt, _ohneEckdaten],
  ),
  (name: 'Eigenheim', stand: 22, anweisungen: [_alsEigenheim]),
  (name: 'ohne Eckdaten', stand: 22, anweisungen: [_ohneEckdaten]),
  (
    name: 'ohne Nebenkosten',
    stand: 22,
    anweisungen: ['DELETE FROM nebenkostenpositionen', _ohneEckdaten],
  ),
  (
    name: 'ohne Zeitraum',
    stand: 22,
    anweisungen: [
      'UPDATE nebenkosteneckdaten SET von = NULL, bis = NULL, erhalten_am = NULL WHERE id = 1',
    ],
  ),
  (
    // Die Belege mit der Nummer 2 stehen schon im Altstand.
    name: 'dritte Abrechnung',
    stand: 22,
    anweisungen: [
      'UPDATE nebenkosteneckdaten SET abrechnung_nr = 3 WHERE id = 1',
      '''
INSERT INTO steuerbelege (id, datum, beschreibung, steuerkategorie, person, betrag,
  herkunft, nebenkosten_nr, zeitraum_von, zeitraum_bis, steuerjahr) VALUES
  (21, '2025-11-12', 'Nebenkostenabrechnung – haushaltsnahe Dienstleistungen',
    'Haushaltsnahe Dienstleistungen', 'Gemeinsam', 710.0,
    'nebenkosten', 1, '2024-01-01', '2024-12-31', 2025),
  (22, '2025-11-12', 'Nebenkostenabrechnung – Handwerkerleistungen',
    'Handwerkerleistungen (Arbeitskosten)', 'Gemeinsam', 112.5,
    'nebenkosten', 1, '2024-01-01', '2024-12-31', 2025),
  (23, '2026-10-15', 'Nebenkostenabrechnung – haushaltsnahe Dienstleistungen',
    'Haushaltsnahe Dienstleistungen', 'Gemeinsam', 765.0,
    'nebenkosten', 3, '2025-01-01', '2025-12-31', 2026),
  (24, '2026-10-15', 'Nebenkostenabrechnung – Handwerkerleistungen',
    'Handwerkerleistungen (Arbeitskosten)', 'Gemeinsam', 120.0,
    'nebenkosten', 3, '2025-01-01', '2025-12-31', 2026)''',
    ],
  ),
  (
    name: 'Ende im Februar',
    stand: 22,
    anweisungen: [
      '''
UPDATE nebenkosteneckdaten SET von = '2026-03-01', bis = '2027-02-28',
  erhalten_am = NULL WHERE id = 1''',
    ],
  ),
  (
    name: 'abgehakte Einwendungsfrist',
    stand: 22,
    anweisungen: [
      '''
INSERT INTO erledigte_termine (art, kennung, anlass, erledigt_am, bezeichnung, bereich)
  VALUES ('einwendungsfrist', '', '2027-10-15', '2026-11-25',
    'Einwendungsfrist Nebenkostenabrechnung', 'Nebenkosten')''',
    ],
  ),
  (
    // Der alte Zähler endet bei 812,4 m³, der neue beginnt bei 5 m³. Als Stand
    // bei Beginn bleibt 812,4 stehen; der Verbrauch wird dadurch falsch.
    name: 'Tausch am letzten Tag',
    stand: 22,
    anweisungen: [
      'DELETE FROM zaehlerstaende WHERE id = 8',
      '''
INSERT INTO zaehlerstaende (zaehler_id, datum, stand, neuer_stand)
  VALUES (2, '2025-12-31', 812.4, 5.0)''',
      'UPDATE zaehlerstaende SET stand = 32.1 WHERE id = 9',
      'UPDATE zaehlerstaende SET stand = 59.7 WHERE id = 10',
      'UPDATE zaehlerstaende SET stand = 86.4 WHERE id = 11',
      'UPDATE zaehlerstaende SET stand = 104.2 WHERE id = 12',
    ],
  ),
  (
    // Kein Anteil geht auf ganze Cent auf, der letzte Monat ist angebrochen, und
    // die Abrechnung geht genau am letzten Tag der Frist zu. Die Kosten liegen
    // gut 12 % über dem Vergleichswert; den Schlüssel der letzten Kostenart
    // kennt die App nicht. Festgehalten ist nichts.
    name: 'krumme Größen',
    stand: 22,
    anweisungen: [
      '''
UPDATE nebenkosteneckdaten SET von = '2025-02-01', bis = '2025-10-20',
  erhalten_am = '2026-10-20', wohnflaeche = 83.7, wohnflaeche_haus = 641.3, personen = 3,
  personen_haus = 17, einheiten = 7, vorauszahlung_monat = 387.35, vergleichswert = 4.4,
  paragraf35a_festgehalten_am = NULL WHERE id = 1''',
      ..._ohneFestgehalteneBelege,
      'DELETE FROM nebenkostenpositionen',
      '''
INSERT INTO nebenkostenpositionen (id, kostenart, umlagefaehig, schluessel,
  kosten_haus, vorjahr_anteil, art35a, anteil35a) VALUES
  (1, 'Grundsteuer', 1, 'Wohnfläche', 3187.46, 401.13, '–', 0.0),
  (2, 'Wasser und Abwasser', 1, 'Personen', 4931.18, 771.29, '–', 0.0),
  (3, 'Hausreinigung', 1, 'Wohnfläche', 2543.72, NULL, 'Haushaltsnah', 0.85),
  (4, 'Schornsteinreinigung', 1, 'Einheiten', 498.35, 80.4, 'Handwerker', 1.0),
  (5, 'Verwaltung', 0, 'Einheiten', 2087.41, 290.0, '–', 0.0),
  (6, 'Müllbeseitigung', 1, 'Personen', 1893.27, 330.0, '–', 0.0),
  (7, 'Gebäudeversicherung', 1, 'Wohnfläche', 2874.09, 350.0, '–', 0.0),
  (8, 'Heizung', 1, 'Direkt / Verbrauch', 911.27, 905.5, '–', 0.0),
  (9, 'Aufzug', 1, 'nach Stockwerk', 733.19, NULL, '–', 0.0)''',
    ],
  ),
  (
    // Der Jahresabschluss übernimmt nur eine Abrechnung, die im Planjahr endet.
    // Ohne die Zeile 2026 zeigt die Jahresübersicht das laufende Jahr. Die
    // Beträge nach § 35a zählen im Jahr des Zugangs, dem Jahr nach dem Planjahr.
    name: 'Abrechnung des Planjahrs',
    stand: 22,
    anweisungen: [
      '''
UPDATE nebenkosteneckdaten SET von = '2026-01-01', bis = '2026-12-31',
  erhalten_am = '2027-02-10', abrechnung_nr = 3,
  paragraf35a_festgehalten_am = NULL WHERE id = 1''',
      'DELETE FROM jahre WHERE jahr = 2026',
    ],
  ),
  (
    // So steht eine neue Abrechnung da, bevor ihre Beträge eingetragen sind.
    name: 'Kostenarten ohne Beträge',
    stand: 22,
    anweisungen: [
      '''
UPDATE nebenkosteneckdaten SET von = '2026-01-01', bis = '2026-12-31',
  erhalten_am = NULL, abrechnung_nr = 3, paragraf35a_festgehalten_am = NULL WHERE id = 1''',
      'UPDATE nebenkostenpositionen SET kosten_haus = 0',
    ],
  ),
  (
    // Einen Tag nach Ablauf der Frist. Die festgehaltenen Belege sind gelöscht;
    // im Jahr des Zugangs gilt für Handwerker ein anderer Satz als im Planjahr.
    name: 'verspäteter Zugang',
    stand: 22,
    anweisungen: [
      "UPDATE nebenkosteneckdaten SET erhalten_am = '2027-01-01' WHERE id = 1",
      ..._ohneFestgehalteneBelege,
    ],
  ),
  (
    // Kaltwasser: Wechsel zwischen zwei Ablesungen und eine Erhöhung nach beiden
    // Stichtagen. Gas: Wechsel an einem Ablesetag, dann ein neuer Anbieter; je
    // eine Gutschrift am ersten Tag des Abrechnungsjahres und am ersten danach.
    // Strom: Erhöhung genau am zweiten Stichtag.
    name: 'Preiswechsel',
    stand: 22,
    anweisungen: [
      '''
INSERT INTO preisstaende (id, zaehler_id, gueltig_ab, anbieter, abschlag_monat) VALUES
  (5, 2, '2026-08-15', 'Wasserwerk Musterstadt', 41.5),
  (6, 2, '2027-04-01', 'Wasserwerk Musterstadt', 44.0),
  (7, 3, '2026-10-01', 'Stadtwerke Musterstadt', 118.0),
  (8, 3, '2027-03-01', 'Gasversorger Musterstadt', 121.0),
  (9, 1, '2027-03-15', 'Stadtwerke Musterstadt', 99.0)''',
      '''
INSERT INTO preisbestandteile (id, preisstand_id, position, bezeichnung, art, betrag) VALUES
  (10, 5, 0, 'Arbeitspreis', 'einheit', 4.65),
  (11, 5, 1, 'Grundpreis', 'monat', 8.9),
  (12, 6, 0, 'Arbeitspreis', 'einheit', 4.95),
  (13, 6, 1, 'Grundpreis', 'monat', 9.4),
  (14, 7, 0, 'Arbeitspreis', 'einheit', 1.23),
  (15, 7, 1, 'Grundpreis', 'jahr', 171.6),
  (16, 8, 0, 'Arbeitspreis', 'einheit', 1.31),
  (17, 8, 1, 'Grundpreis', 'jahr', 171.6),
  (18, 9, 0, 'Arbeitspreis', 'einheit', 0.335),
  (19, 9, 1, 'Grundpreis', 'monat', 12.5)''',
      '''
INSERT INTO zaehlergutschriften (id, zaehler_id, datum, bezeichnung, betrag) VALUES
  (2, 3, '2026-01-01', 'Treuebonus', 15.4),
  (3, 3, '2027-01-01', 'Treuebonus', 25.0)''',
      '''
INSERT INTO zaehlerabrechnungen (id, zaehler_id, von, bis, anfangsstand, endstand, kosten)
  VALUES (3, 2, '2026-04-01', '2026-09-30', 839.5, 893.7, 301.44)''',
    ],
  ),
  (
    // Strom: Ablesungen über das Ende des Abrechnungsjahres hinaus. Kaltwasser
    // und Gas Einliegerwohnung: die nächste Ablesung war am ersten Stichtag seit
    // 31 und seit 30 Tagen fällig. Warmwasser: eine Abrechnung über den
    // Zählertausch hinweg, eine danach. Heizöl liegt unter dem Meldebestand,
    // Pellets reichen. Fernwärme ist nie abgelesen, das Gartenwasser hat keinen
    // Beginn und ist genau ein Ableseintervall alt.
    name: 'Zähler in jedem Zustand',
    stand: 22,
    anweisungen: [
      '''
UPDATE zaehler SET abrechnungsbeginn = '2025-06-01', stand_bei_beginn = 42687.0
  WHERE id = 1''',
      'DELETE FROM zaehlerstaende WHERE id = 12',
      "UPDATE zaehlerstaende SET datum = '2026-09-28' WHERE id = 11",
      "UPDATE zaehlerstaende SET datum = '2026-09-29' WHERE id = 25",
      '''
INSERT INTO zaehlerabrechnungen (id, zaehler_id, von, bis, anfangsstand, endstand,
  kosten, abschlaege) VALUES
  (3, 5, '2025-10-01', '2026-09-30', 288.1, 10.7, 214.3, 200.0),
  (4, 5, '2026-10-01', '2026-11-30', 10.7, 17.7, NULL, NULL)''',
      '''
INSERT INTO zaehler (id, name, medium, ist_vorrat, einheit, abrechnungsbeginn,
  stand_bei_beginn, meldebestand) VALUES
  (7, 'Pellets', 'Pellets', 1, 'kg', '2026-01-01', 3000.0, 500.0),
  (8, 'Fernwärme', 'Fernwärme', 0, 'kWh', '2026-01-01', 1000.0, NULL),
  (9, 'Gartenwasser', 'Wasser', 0, 'm³', NULL, NULL, NULL)''',
      '''
INSERT INTO zaehlerstaende (id, zaehler_id, datum, stand) VALUES
  (29, 6, '2026-11-20', 700.0),
  (30, 7, '2026-11-20', 1800.0),
  (31, 9, '2026-10-29', 41.3)''',
      '''
INSERT INTO lieferungen (id, zaehler_id, datum, menge, betrag)
  VALUES (2, 7, '2026-06-10', 1000.0, 319.0)''',
    ],
  ),
  (
    // 2026 ist abgeschlossen, die Checkliste gehört noch dazu. Am zweiten
    // Stichtag endet das Abrechnungsjahr des Kaltwassers auf den Tag genau; alle
    // anderen laufen noch. Die Baufinanzierung zählt mit.
    name: 'nach dem Jahreswechsel',
    stand: 22,
    anweisungen: [
      "UPDATE einstellungen SET wert = '2027' WHERE schluessel = 'planjahr'",
      '''
UPDATE einstellungen SET wert = '2026'
  WHERE schluessel IN ('checkliste_jahr', 'steuerjahr')''',
      "UPDATE einstellungen SET wert = '7813.93' WHERE schluessel = 'anfangssaldo'",
      'UPDATE baufinanzierungen SET aktiv = 1',
      '''
UPDATE zaehler SET abrechnungsbeginn = '2026-03-15', stand_bei_beginn = 834.1
  WHERE id = 2''',
      '''
UPDATE zaehler SET abrechnungsbeginn = '2026-06-01', stand_bei_beginn = 15975.0
  WHERE id = 3''',
      '''
UPDATE zaehler SET abrechnungsbeginn = '2026-10-01', stand_bei_beginn = 2561.4
  WHERE id = 4''',
      '''
UPDATE zaehler SET abrechnungsbeginn = '2026-07-01', stand_bei_beginn = 330.9
  WHERE id = 5''',
    ],
  ),
  (
    // Die Termine, die sonst kein Haushalt hat: Ein Vorrat ohne Meldebestand geht
    // zu Ende. Ein Beitrag steigt zum Juni; kündbar ist er einen Monat vorher,
    // und der Mai hat 31 Tage. Die Steuernachzahlung steht nicht im Plan, ein
    // Bonus kommt jährlich, Nebenjob und Kita-Beitrag enden, und für das
    // Darlehen wird es Zeit, Anschlusszinsen zu vergleichen.
    // Der Flüssiggastank hat Tankmiete und keinen Beginn der Auswertung; beim
    // Brennholz gibt es nur eine Lieferung und keine Ablesung. Eine offene
    // Vorauszahlung gehört zu einer Ausgabe. Für 2025 hat Petra ihren Bescheid,
    // die Erklärung von Markus steht noch aus.
    name: 'Termine jeder Art',
    stand: 22,
    anweisungen: [
      '''
INSERT INTO zaehler (id, name, medium, ist_vorrat, einheit) VALUES
  (7, 'Flüssiggastank', 'Sonstiges', 1, 'l'),
  (8, 'Brennholz', 'Sonstiges', 1, 'rm')''',
      '''
INSERT INTO zaehlerstaende (id, zaehler_id, datum, stand) VALUES
  (29, 7, '2026-03-01', 2400.0),
  (30, 7, '2026-11-15', 1700.0)''',
      '''
INSERT INTO lieferungen (id, zaehler_id, datum, menge, betrag) VALUES
  (2, 7, '2026-06-10', 1500.0, 937.5),
  (3, 8, '2026-09-05', 6.0, 588.0)''',
      '''
INSERT INTO preisstaende (id, zaehler_id, gueltig_ab, anbieter, tarif, abschlag_monat) VALUES
  (5, 7, '2026-01-01', 'Gaslieferant', 'Miettank', 60.0),
  (6, 7, '2026-09-01', 'Gaslieferant', 'Miettank', 66.0)''',
      '''
INSERT INTO preisbestandteile (id, preisstand_id, position, bezeichnung, art, betrag) VALUES
  (10, 5, 0, 'Listenpreis', 'einheit', 0.64),
  (11, 5, 1, 'Tankmiete', 'jahr', 96.0),
  (12, 6, 0, 'Listenpreis', 'einheit', 0.68),
  (13, 6, 1, 'Tankmiete', 'jahr', 104.4),
  (14, 6, 2, 'Wartung', 'monat', 3.5)''',
      '''
INSERT INTO beitragsaenderungen (id, vertrag_id, gueltig_ab, betrag, erhoehung_durch_anbieter)
  VALUES (2, 9, '2027-06-01', 91.8, 1)''',
      'UPDATE steuererklaerungen SET abrechnung_id = NULL WHERE steuerjahr = 2026',
      'DELETE FROM abrechnungen WHERE id = 7',
      'UPDATE baufinanzierungen SET aktiv = 1, bindung_jahre = 13',
      '''
INSERT INTO einnahmen (id, bezeichnung, kategorie, betrag, intervall, beginn, ende) VALUES
  (10, 'Bonus', 'Gehalt', 1200.0, 'jährlich', '2027-04-15', NULL),
  (11, 'Nebenjob im Verein', 'Nebeneinkommen', 180.0, 'monatlich', '2026-07-01', '2027-08-31')''',
      "UPDATE ausgaben SET ende = '2027-07-31' WHERE id = 7",
      '''
INSERT INTO steuervorauszahlungen (id, steuerjahr, person, faellig_am, einkommensteuer,
  soli, kirchensteuer, ausgabe_id)
  VALUES (3, 2027, 'Person 1', '2027-06-10', 250.0, 5.0, 20.0, 16)''',
      "DELETE FROM erledigte_termine WHERE art = 'steuererklaerung'",
      '''
INSERT INTO steuererklaerungen (steuerjahr, person, abgabepflicht, abgegeben_am, bescheid_vom,
  bescheid_ergebnis) VALUES
  (2025, 'Person 1', 'pflicht', NULL, NULL, NULL),
  (2025, 'Person 2', 'pflicht', '2026-07-20', '2026-09-10', 120.5)''',
    ],
  ),
  (
    // Alles zum Jahreswechsel ist getan, nur der Anfangssaldo passt nicht zu den
    // Konten: Jeder Zähler und der Vorrat sind zwischen dem 24.12. und dem 07.01.
    // abgelesen, die Abrechnungsjahre beginnen neu, der Stand zum 31.12. ist
    // festgehalten, beide einmaligen Posten stehen auch für 2027 da, und kein
    // Wert für 2027 ist vorläufig.
    name: 'Jahreswechsel erledigt',
    stand: 22,
    anweisungen: [
      ..._planjahr2027,
      "UPDATE einstellungen SET wert = '7500' WHERE schluessel = 'anfangssaldo'",
      '''
INSERT INTO zaehlerstaende (id, zaehler_id, datum, stand) VALUES
  (29, 1, '2026-12-31', 46868.0),
  (30, 2, '2026-12-31', 918.2),
  (31, 3, '2026-12-31', 16565.0),
  (32, 4, '2027-01-07', 2794.1),
  (33, 5, '2026-12-24', 20.9),
  (34, 6, '2026-12-31', 1980.0)''',
      '''
UPDATE zaehler SET abrechnungsbeginn = '2027-01-01', stand_bei_beginn = CASE id
  WHEN 1 THEN 46868.0 WHEN 2 THEN 918.2 WHEN 3 THEN 16565.0 WHEN 4 THEN 2776.3 ELSE 21.6 END
  WHERE ist_vorrat = 0''',
      '''
INSERT INTO vermoegensstaende (monat, vermoegen, schulden, liquide, kontostand, sparziele)
  VALUES ('2026-12-31', 71900.0, 11145.2, 18620.5, 7813.93, 6550.0)''',
      '''
INSERT INTO abrechnungen (id, name, faellig_am, betrag, beruecksichtigen) VALUES
  (8, 'Vereinsbeitrag 2026', '2026-05-15', -48.0, 1),
  (9, 'Vereinsbeitrag 2027', '2027-05-15', -52.0, 1),
  (10, 'Nebenkostenabrechnung', '2027-11-14', -120.0, 1)''',
      '''
INSERT INTO buchungen (id, datum, beschreibung, kategorie, typ, betrag)
  VALUES (34, '2026-12-09', 'Tankstelle', 'Mobilität', 'Ausgabe', 71.3),
  (35, '2026-12-18', 'Wocheneinkauf', 'Lebensmittel', 'Ausgabe', 187.6)''',
      "DELETE FROM parameterwerte WHERE gueltig_ab_jahr = 2027 AND schluessel <> 'P_Km'",
    ],
  ),
  (
    // Ein einziger Zähler, zum Jahresende abgelesen; seine Abrechnung fehlt noch.
    // Keine Kredite. Den Stand zum 31.12. hat die App festgehalten. Der
    // Anfangssaldo gleicht dem Auszug, ein einmaliger Posten steht auch für 2027
    // da, und für 2027 gibt es keine Werte.
    name: 'Jahreswechsel mit einem Zähler',
    stand: 22,
    anweisungen: [
      ..._planjahr2027,
      "UPDATE einstellungen SET wert = '7813.93' WHERE schluessel = 'anfangssaldo'",
      ..._kontenOhneStand,
      ..._ohneKredite,
      'DELETE FROM zaehler WHERE id <> 2',
      'DELETE FROM zaehlerstaende WHERE zaehler_id <> 2',
      'DELETE FROM preisstaende WHERE zaehler_id <> 2',
      'DELETE FROM preisbestandteile WHERE preisstand_id <> 2',
      'DELETE FROM zaehlergutschriften',
      'DELETE FROM lieferungen',
      '''
INSERT INTO zaehlerstaende (id, zaehler_id, datum, stand)
  VALUES (29, 2, '2026-12-30', 917.9)''',
      '''
INSERT INTO vermoegensstaende (monat, vermoegen, schulden, automatisch_am)
  VALUES ('2026-12-31', 71900.0, 0.0, '2027-01-02')''',
      '''
INSERT INTO abrechnungen (id, name, faellig_am, betrag, beruecksichtigen)
  VALUES (8, 'Nebenkostenabrechnung', '2027-11-14', -120.0, 1)''',
      'DELETE FROM parameterwerte WHERE gueltig_ab_jahr = 2027',
    ],
  ),
  (
    // Kein einziger Zähler, keine Kredite, nichts im Vermögen. Der Anfangssaldo
    // weicht vom Auszug ab, und nur ein Wert für 2027 ist vorläufig. Die
    // Abrechnung für 2023 kam 2024 und ist nicht für die Steuer festgehalten: Nur
    // ihretwegen hat 2024 Daten zur Steuer.
    name: 'Jahreswechsel ohne Zähler',
    stand: 22,
    anweisungen: [
      ..._planjahr2027,
      "UPDATE einstellungen SET wert = '7500' WHERE schluessel = 'anfangssaldo'",
      ..._kontenOhneStand,
      ..._ohneKredite,
      ..._ohneZaehler,
      ..._ohneVermoegen,
      "DELETE FROM parameterwerte WHERE gueltig_ab_jahr = 2027 AND schluessel <> 'P_KiG'",
      '''
UPDATE nebenkosteneckdaten SET von = '2023-01-01', bis = '2023-12-31',
  erhalten_am = '2024-10-10', paragraf35a_festgehalten_am = NULL WHERE id = 1''',
      ..._ohneFestgehalteneBelege,
    ],
  ),
  (
    // Wie eine frisch angelegte Datenbank: Es gibt nur, was die App selbst
    // anlegt – Listen, Stichwörter, die üblichen Versicherungen, zwei Personen
    // ohne Angaben, ein Konto ohne Stand, Vorgaben und Parameterwerte.
    name: 'leerer Haushalt',
    stand: 22,
    anweisungen: [
      ..._ohneKredite,
      ..._ohneZaehler,
      ..._ohneVermoegen,
      'DELETE FROM einnahmen',
      'DELETE FROM einnahmenstaende',
      'DELETE FROM ausgaben',
      'DELETE FROM ausgabenstaende',
      'DELETE FROM vertraege',
      'DELETE FROM beitragsaenderungen',
      'DELETE FROM zahlungen',
      'DELETE FROM buchungen',
      'DELETE FROM termine',
      'DELETE FROM erledigte_termine',
      'DELETE FROM abrechnungen',
      'DELETE FROM budgets',
      'DELETE FROM budgetstaende',
      'DELETE FROM nebenkosteneckdaten',
      'DELETE FROM nebenkostenpositionen',
      'DELETE FROM baufinanzierungen',
      'DELETE FROM jahre',
      'DELETE FROM erledigte_aufgaben',
      'DELETE FROM steuerbelege',
      'DELETE FROM steuerangaben',
      'DELETE FROM steuerjahre',
      'DELETE FROM steuererklaerungen',
      'DELETE FROM steuerhaushalte',
      'DELETE FROM steuerpersonen',
      'DELETE FROM steuervorauszahlungen',
      'DELETE FROM rentenangaben',
      'DELETE FROM rentenanpassungen',
      'DELETE FROM zuschussangaben',
      'DELETE FROM szenarioangaben',
      'DELETE FROM bewilligungen',
      'DELETE FROM importzeilen',
      'DELETE FROM importlaeufe',
      'DELETE FROM importverlauf',
      'DELETE FROM kontoabgleiche',
      'DELETE FROM konten',
      '''
INSERT INTO konten (id, name, art, hauptkonto, bestand, position)
  VALUES (1, 'Girokonto', 'Girokonto', 1, 1, 1)''',
      '''
UPDATE personen SET name = person, geburtsdatum = NULL, status = 'Arbeitnehmer',
  kirchensteuer = 0, elterneigenschaft = NULL''',
      '''
DELETE FROM stichworte WHERE nur_text = 1 OR stichwort IN ('StreamFlix', 'FitPoint')''',
      'UPDATE stichworte SET gegenkonto_id = NULL, zahlungsart = NULL, zuordnung = NULL',
      // Beim Öffnen legt die App jede fehlende Einstellung mit ihrer Vorgabe an.
      '''
DELETE FROM einstellungen
  WHERE schluessel NOT IN ('parameter_lieferung', 'parameter_lieferung_gemeldet')''',
    ],
  ),
];

/// Bis zu dieser Parameterlieferung rechnen die Vergleichswerte. Eine spätere
/// änderte Steuer, Zuschüsse und Startseite, ohne dass am Umbau etwas falsch wäre.
const _letzteLieferung = 3;

final _lieferungen = <Parameterlieferung>[
  for (final l in parameterlieferungen)
    if (l.nummer <= _letzteLieferung) l,
];

/// Öffnet in [ordner] eine Kopie des Altstands, nachdem die Anweisungen im alten
/// Aufbau gelaufen sind; [stichtag] ist die Uhr der Datenbank. Die
/// Parameterwerte bleiben auf den Lieferungen, mit denen die Vergleichswerte
/// entstanden sind.
Future<AppDatenbank> oeffneHaushalt(
  Vergleichshaushalt haushalt,
  Directory ordner, {
  required DateTime stichtag,
}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final datei = File('test/fixtures/schema/finanzplanung-v${haushalt.stand}.sqlite')
      .copySync('${ordner.createTempSync('haushalt').path}/finanzplanung.sqlite');
  final marke = Einstellung.parameterLieferung.schluessel;
  // Ohne Marke gilt die erste Lieferung: Mit ihr ist jede Datenbank angelegt.
  var bisher = '1';
  final db = AppDatenbank(
    NativeDatabase(datei, setup: (roh) {
      haushalt.anweisungen.forEach(roh.execute);
      final zeilen = roh.select('SELECT wert FROM einstellungen WHERE schluessel = ?', [marke]);
      if (zeilen.isNotEmpty) bisher = zeilen.first['wert'] as String;
      // So hoch, dass das Öffnen keine Lieferung einspielt.
      roh.execute(
        'INSERT OR REPLACE INTO einstellungen (schluessel, wert) VALUES (?, ?)',
        [marke, '999'],
      );
    }),
    uhr: () => stichtag,
  );
  try {
    // Die erste Abfrage öffnet die Datei; danach steht fest, was bisher galt.
    await db.customSelect('SELECT 1').get();
    await db.setzeEinstellung(Einstellung.parameterLieferung, bisher);
    await spieleParameterlieferungenEin(db, neu: false, lieferungen: _lieferungen);
    // Das Einspielen verschweigt Fehler; hier rechnete sonst alles still falsch.
    final jetzt = await parametermarke(db);
    if (jetzt != '$_letzteLieferung') {
      throw StateError('Die Parameterlieferungen sind nicht eingespielt (Marke $jetzt).');
    }
    return db;
  } catch (_) {
    await db.close();
    rethrow;
  }
}

/// Die Nummer der zuletzt eingespielten Parameterlieferung, wie sie in [db] steht.
Future<String> parametermarke(AppDatenbank db) async => (await (db.select(db.einstellungen)
          ..where((e) => e.schluessel.equals(Einstellung.parameterLieferung.schluessel)))
        .getSingle())
    .wert;

/// So steht in den Vergleichswerten ein Bereich, dessen Anbieter einen Fehler hat.
const fehlerwert = 'Fehler';

/// Die Steuerjahre, die verglichen werden. Sie stehen fest, statt am Stichtag zu
/// hängen: 2025 und 2026 tragen Belege aus Abrechnungen, 2027 rechnet mit den
/// Werten der dritten Lieferung.
const _steuerjahre = [2025, 2026, 2027];

/// Alle Vergleichswerte am [stichtag]: Bereich → Feld → Wert, fertig für JSON.
/// Mit [nur] kommen allein diese Bereiche. [beiFehler] erfährt, warum ein
/// Bereich [fehlerwert] ist.
///
/// Die Namen der Bereiche und Felder sind fachlich und bleiben: Baut jemand die
/// Anbieter um, ändert sich nur, woher die Werte hier kommen.
Future<Map<String, Object?>> leseWerte(
  AppDatenbank db,
  DateTime stichtag, {
  Set<String>? nur,
  void Function(String bereich, Object fehler)? beiFehler,
}) async {
  final leser = _Leser(db, stichtag, beiFehler);
  // Die Vorlage gibt es schon, während die Steuer noch neu rechnet.
  final vorlage = abschlussvorlageProvider.select(
    (v) => v.value?.laedtNeu ?? false ? const AsyncLoading<Abschlussvorlage>() : v,
  );
  final bereiche = <String, Future<Object?> Function(String bereich)>{
    'Nebenkosten': (b) => leser.lies(b, nebenkostenuebersichtProvider, _nebenkosten),
    'Positionen': (b) => leser.lies(b, nebenkostenuebersichtProvider, _positionen),
    '§ 35a': (b) => leser.lies(b, paragraf35aStaendeProvider, _paragraf35a),
    '§ 35a, automatische Belege': (b) =>
        leser.lies(b, automatischeBelegeProvider, _automatischeBelege),
    'Zähler': (b) => leser.lies(b, zaehleruebersichtProvider, _zaehler),
    'Zähler, Ablesungen': (b) => leser.lies(b, zaehleruebersichtProvider, _ablesungen),
    'Zähler, Monatswerte': (b) => leser.lies(b, zaehleruebersichtProvider, _monatswerte),
    'Zähler, Abrechnungen': (b) =>
        leser.lies(b, zaehleruebersichtProvider, _zaehlerabrechnungen),
    'Zähler, Preise': (b) =>
        leser.lies(b, zaehleruebersichtProvider, (z) => _preise(z, nurDatum(stichtag))),
    'Startseite': (b) => leser.lies(b, dashboardProvider, _startseite),
    'Startseite, überfällige Posten': (b) =>
        leser.lies(b, ueberfaelligePostenProvider, _ueberfaellig),
    // Planjahr und Steuerjahr sind nirgends gewählt: Es gilt, was in den
    // Einstellungen steht, wie wenn jemand die App an diesem Tag öffnet.
    'Jahresplan': (b) => leser.lies(b, jahresplanProvider, _jahresplan),
    'Jahresplan, Folgejahr': (b) => leser.lies(b, folgejahrplanProvider, _jahresplan),
    'Jahresplan, Prognose des Kontostands': (b) =>
        leser.lies(b, kontostandprognoseProvider, (p) => p),
    'Jahresplan, Nachtrag zur Prognose': (b) => leser.lies(
          b,
          prognosenachtragProvider,
          (n) => n == null ? null : {'Monat': n.monat, 'Anzahl': n.anzahl, 'Summe': n.summe},
        ),
    'Jahresplan, einmalige Posten': (b) => leser.lies(
          b,
          postenzustaendeProvider,
          (z) => _nachNummer([for (final e in z.entries) (e.key, e.value)]),
        ),
    'Jahresabschluss': (b) => leser.lies(b, jahresabschlussProvider, _abschluss),
    'Jahresabschluss, Vorlage': (b) => leser.lies(b, vorlage, _vorlage),
    'Jahresabschluss, Zeile beim Abschließen': (b) => leser.lies(b, vorlage, _abschlusszeile),
    'Jahresabschluss, Jahresübersicht': (b) =>
        leser.lies(b, mehrjahresuebersichtProvider, _mehrjahre),
    'Jahresabschluss, Checkliste': (b) => leser.lies(
          b,
          // Hier heißt „lädt noch“: kein Stand, oder einer ohne Prüfung.
          checklistenstandProvider.select(
            (s) => s == null || !s.pruefungGeladen
                ? const AsyncLoading<Checklistenstand>()
                : AsyncData(s),
          ),
          _checkliste,
        ),
    'Jahresabschluss, Befunde der Checkliste': (b) => leser.lies(
          b,
          checklistenpruefungProvider.select(
            (p) => p == null ? const AsyncLoading<Checklistenpruefung>() : AsyncData(p),
          ),
          _befunde,
        ),
    for (final jahr in _steuerjahre) ...{
      'Steuerjahr $jahr': (b) => leser.lies(b, steueruebersichtFuerProvider(jahr), _steuerjahr),
      'Steuerjahr $jahr, Erklärungen': (b) =>
          leser.lies(b, erklaerungsjahrProvider(jahr), _erklaerungsjahr),
      'Steuerjahr $jahr, Rahmen': (b) =>
          leser.lies(b, jahresrahmenProvider(jahr), _jahresrahmen),
      'Steuerjahr $jahr, gespeicherte Erklärungen': (b) =>
          leser.lies(b, archivsteuerProvider(jahr), _archivsteuer),
      'Steuerjahr $jahr, ohne Erklärung': (b) =>
          leser.lies(b, ohneSteuererklaerungProvider(jahr).select(AsyncData.new), (w) => w),
    },
    'Steuer, Angaben der Jahre': (b) =>
        leser.lies(b, jahresangabenquellenProvider, (q) => _jahresangaben(q, stichtag.year)),
    'Steuer, Belege und ihre Quellen': (b) =>
        leser.lies(b, belegquellenProvider, _belegquellen),
    'Steuer, offene Erklärungen': (b) =>
        leser.lies(b, offeneErklaerungenProvider, _offeneErklaerungen),
    'Zuschüsse': (b) => leser.lies(b, zuschussuebersichtProvider, _zuschuesse),
    // Die Rohtermine enthalten auch, was abgehakt ist, und jedes Vorkommen.
    'Termine, roh': (b) => leser.lies(b, rohtermineProvider, _termine),
    'Termine': (b) => leser.lies(b, terminlisteProvider, _termine),
    'Termine, noch offen': (b) => leser.lies(b, erinnerungstermineProvider, _tageJeTermin),
    'Termine, zum Vormerken': (b) => leser.lies(b, vormerktermineProvider, _tageJeTermin),
    'Termine, abgehakte eigene': (b) => leser.lies(
          b,
          eigeneErledigtProvider.select(AsyncData.new),
          (tage) => _nachNummer([
            for (final MapEntry(key: id, value: abgehakt) in tage.entries)
              (id, abgehakt.toList()..sort()),
          ]),
        ),
    'Termine, Bereiche': (b) =>
        leser.lies(b, terminbereicheProvider.select(AsyncData.new), (bereiche) => bereiche),
    'Termine, fehlende Arten': (b) => leser.lies(
          b,
          fehlendeTerminartenProvider.select(AsyncData.new),
          (arten) => [for (final a in arten) a.name]..sort(),
        ),
    'Termine, Erinnerungen': (b) => leser.lies(b, erinnerungsplanProvider, _erinnerungen),
    // Nur der älteste Altstand bekommt seine Werte für 2027 erst beim Öffnen.
    if (db.umstellung?.von == 14) 'Parameter': (_) => _parameter(db),
  };
  try {
    return {
      for (final MapEntry(key: name, value: lies) in bereiche.entries)
        if (nur == null || nur.contains(name)) name: jsonWert(await lies(name)),
    };
  } finally {
    leser.schliesse();
  }
}

/// [wert] in einer Form, die JSON kennt und die beim Lesen wieder genau denselben
/// Wert ergibt. Unendliche Werte und „keine Zahl“ kennt JSON nicht; sie stehen
/// als Text da.
Object? jsonWert(Object? wert) => switch (wert) {
      null || bool() || int() || String() => wert,
      double() when wert.isNaN => 'keine Zahl',
      double() when wert.isInfinite => wert > 0 ? 'unendlich' : 'minus unendlich',
      double() => wert,
      DateTime() => _tagOderZeit(wert),
      Enum() => wert.name,
      Map() => {
          for (final MapEntry(:key, :value) in wert.entries) key as String: jsonWert(value),
        },
      Iterable() => [for (final w in wert) jsonWert(w)],
      _ => throw ArgumentError.value(wert, 'wert', 'lässt sich nicht ablegen'),
    };

/// Ein Tag als 2026-12-03, ein Zeitpunkt mit Uhrzeit dahinter.
String _tagOderZeit(DateTime wert) {
  final text = wert.toIso8601String();
  return wert == (wert.isUtc ? nurDatum(wert) : DateTime(wert.year, wert.month, wert.day))
      ? text.substring(0, 10)
      : text;
}

/// Liest Anbieter auf einer geöffneten Datenbank mit festem Stichtag. Gelesene
/// Anbieter bleiben bis zum Schluss beobachtet, damit keiner neu beginnt.
class _Leser {
  _Leser(AppDatenbank db, DateTime stichtag, this._beiFehler) {
    _container = ProviderContainer(
      overrides: [
        datenbankProvider.overrideWithValue(db),
        uhrProvider.overrideWithValue(() => stichtag),
        stichtagProvider.overrideWithValue(nurDatum(stichtag)),
        // Sonst änderte eine spätere Lieferung, was als vorläufig gilt.
        parameterlieferungenProvider.overrideWithValue(_lieferungen),
      ],
      observers: [_ladestand],
      // Ein Fehler soll ein Fehler bleiben und nicht wieder als Laden erscheinen.
      retry: (_, _) => null,
    );
  }

  final void Function(String bereich, Object fehler)? _beiFehler;
  final _ladestand = _Ladestand();
  late final ProviderContainer _container;

  void schliesse() => _container.dispose();

  /// Die [felder] des Werts, den [anbieter] liefert – oder [fehlerwert].
  Future<Object?> lies<T>(
    String bereich,
    ProviderListenable<AsyncValue<T>> anbieter,
    Object? Function(T wert) felder,
  ) async {
    final ergebnis = await _abgewartet(bereich, anbieter);
    if (ergebnis.hasError) {
      _beiFehler?.call(bereich, ergebnis.error!);
      return fehlerwert;
    }
    return felder(ergebnis.requireValue);
  }

  /// Wartet, bis [anbieter] und alles, woran er hängt, fertig geladen ist und
  /// sich nichts mehr ändert. Der erste Wert allein genügt nicht: Manche Anbieter
  /// rechnen schon, während eine Nebenquelle noch lädt.
  Future<AsyncValue<T>> _abgewartet<T>(
    String bereich,
    ProviderListenable<AsyncValue<T>> anbieter,
  ) async {
    final abo = _container.listen<AsyncValue<T>>(anbieter, (_, _) {});
    final uhr = Stopwatch()..start();
    var ruhig = 0;
    while (ruhig < 5) {
      final vorher = _ladestand.meldungen;
      await Future<void>.delayed(Duration.zero);
      final fertig = !abo.read().isLoading && _ladestand.laedt.isEmpty;
      ruhig = fertig && _ladestand.meldungen == vorher ? ruhig + 1 : 0;
      if (uhr.elapsed > const Duration(seconds: 30)) {
        throw StateError('„$bereich“ lädt noch: ${_ladestand.laedt.join(', ')}');
      }
    }
    return abo.read();
  }
}

/// Merkt sich, welche Anbieter gerade laden und wie oft sich etwas geändert hat.
final class _Ladestand extends ProviderObserver {
  final laedt = <Object>{};
  int meldungen = 0;

  void _melde(ProviderObserverContext context, Object? wert) {
    meldungen++;
    if (wert is AsyncValue && wert.isLoading) {
      laedt.add(context.provider);
    } else {
      laedt.remove(context.provider);
    }
  }

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) => _melde(context, value);

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) =>
      _melde(context, newValue);

  @override
  void didDisposeProvider(ProviderObserverContext context) => _melde(context, null);
}

// ---- Nebenkosten ----

// Jeder Haushalt hat höchstens eine Abrechnung. Ohne sie stehen hier die Werte
// einer leeren, so wie der Bereich sie dann zeigt.

Nebenkostenergebnis _ergebnis(Abrechnungsliste liste) =>
    liste.lesbare.firstOrNull?.ergebnis ??
    berechneNebenkosten(
      eckdaten: const Eckdaten(),
      positionen: const [],
      saetze: (jahr: 2026, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: const {}),
    );

// Frist und Hinweis stehen in den festgehaltenen Werten mit einem Wort, das es in der
// Rechnung nicht mehr gibt; hier entsteht es aus ihren Zahlen. Was die Oberfläche dazu
// sagt, prüft nebenkosten_bereich_test.dart.

String _frist(Nebenkostenergebnis e) {
  if (!e.eckdaten.gemietet) return 'entfaellt';
  final erhalten = e.eckdaten.erhaltenAm;
  final bis = e.zugangBis;
  if (erhalten == null || bis == null) return 'offen';
  return erhalten.isAfter(bis) ? 'verspaetet' : 'fristgerecht';
}

String _hinweis(Positionsergebnis p, Eckdaten eckdaten) {
  if (eckdaten.gemietet && !p.position.umlagefaehig) return 'nichtUmlagefaehig';
  return p.hinweise.any((h) => h is Gestiegen) ? 'starkGestiegen' : 'ok';
}

Map<String, Object?> _nebenkosten(Abrechnungsliste liste) {
  final zeile = liste.lesbare.firstOrNull?.zeile;
  final e = _ergebnis(liste);
  final daten = e.eckdaten;
  return {
    'Eckdaten eingetragen': zeile != null,
    'Nummer der Abrechnung': zeile?.abrechnungNr,
    'Wohnform': daten.wohnform,
    'Zeitraum von': daten.von,
    'Zeitraum bis': daten.bis,
    'Zugang': daten.erhaltenAm,
    'Wohnfläche': daten.wohnflaeche,
    'Wohnfläche des Hauses': daten.wohnflaecheHaus,
    'Personen': daten.personen,
    'Personen im Haus': daten.personenHaus,
    'Einheiten': daten.einheiten,
    'Vorauszahlung im Monat': daten.vorauszahlungMonat,
    'Vergleichswert': daten.vergleichswert,
    'Monate': e.monate == e.monate.truncate() ? e.monate.truncate() : e.monate,
    'Vorauszahlungen': e.vorauszahlungen,
    'Kosten des Hauses': e.kostenHaus,
    'Kosten fehlen': e.kostenFehlen,
    'Kosten gesamt': e.kostenGesamt,
    'herausgerechnet': e.herausgerechnet,
    'abrechenbar': e.abrechenbar,
    'Ergebnis': e.nachgerechnet,
    'Ergebnis ohne Herausrechnen': e.ohneHerausrechnen,
    'Vorjahr': e.vorjahrGesamt,
    'Veränderung': e.veraenderungGesamt,
    'Kosten je m² und Monat': e.kostenProQmMonat,
    'über dem Vergleichswert': e.ueberVergleichswert,
    'rechnerische Vorauszahlung': e.rechnerischeVorauszahlung,
    'Anpassung': e.anpassung,
    '§ 35a haushaltsnah': e.summe35a(Paragraf35a.haushaltsnah),
    '§ 35a Handwerker': e.summe35a(Paragraf35a.handwerker),
    'Ermäßigung nach § 35a': e.steuerermaessigung,
    'Zugang bis': e.zugangBis,
    'Einwendungen bis': e.einwendungenBis,
    'Frist': _frist(e),
  };
}

/// Die Kostenarten nach ihrer Nummer.
Map<String, Object?> _positionen(Abrechnungsliste liste) => _nachNummer([
      for (final n in liste.lesbare)
        for (final (i, zeile) in n.positionen.indexed)
          (
            zeile.id,
            () {
              final p = n.ergebnis.positionen[i];
              return {
                'Kostenart': p.position.kostenart,
                'umlagefähig': p.position.umlagefaehig,
                'Schlüssel': p.position.schluessel,
                'Kosten des Hauses': p.position.kostenHaus,
                'Vorjahr': p.position.vorjahrAnteil,
                'Art nach § 35a': p.position.art35a,
                'Anteil nach § 35a': p.position.anteil35a,
                'eigener Anteil': p.meinAnteil,
                'Veränderung': p.veraenderung,
                'Betrag nach § 35a': p.betrag35a,
                'Hinweis': _hinweis(p, n.ergebnis.eckdaten),
              };
            }(),
          ),
    ]);

Map<String, Object?> _paragraf35a(List<Paragraf35aStand> staende) {
  final s = staende.firstOrNull;
  return {
    'Beträge': {for (final b in s?.betraege ?? const <Paragraf35aBetrag>[]) b.art.name: b.betrag},
    'Zugang': s?.stichtag,
    'festgehalten': s?.festgehalten ?? false,
    'festgehalten am': s?.festgehaltenAm,
    'ohne Steuerjahr': s?.ohneJahr ?? false,
    'Belege': _nachNummer([
      for (final b in s?.belege ?? const <SteuerbelegZeile>[])
        (
          b.id,
          {
            'Kategorie': b.steuerkategorie,
            'Person': b.person,
            'Tag': b.datum,
            'Betrag': b.betrag,
            'Steuerjahr': steuerjahrVon(b),
            'Nummer der Abrechnung': b.nebenkostenNr,
            'Zeitraum von': b.zeitraumVon,
            'Zeitraum bis': b.zeitraumBis,
          },
        ),
    ]),
    'Abweichungen': {
      for (final a in s?.abweichungen ?? const <Paragraf35aAbweichung>[])
        a.art.name: {'Beleg': a.beleg, 'Abrechnung': a.abrechnung},
    },
    'ohne Beleg': {
      for (final b in s?.ohneBeleg ?? const <Paragraf35aBetrag>[]) b.art.name: b.betrag,
    },
  };
}

List<Object?> _automatischeBelege(List<Steuerbeleg> belege) => [
      for (final b in belege)
        {
          'Kategorie': b.kategorie,
          'Person': b.person.bezeichnung,
          'Tag': b.datum,
          'Betrag': b.betrag,
          'Erstattung': b.erstattung,
          'absetzbar': b.absetzbar,
          'Steuerjahr': b.steuerjahr,
        },
    ];

// ---- Zähler ----

/// Je Zähler die [felder], nach seiner Nummer.
Map<String, Object?> _jeZaehler(
  List<ZaehlerMitStand> zaehler,
  Object? Function(ZaehlerMitStand z) felder,
) =>
    _nachNummer([for (final z in zaehler) (z.zeile.id, felder(z))]);

Map<String, Object?> _zaehler(List<ZaehlerMitStand> zaehler) => _jeZaehler(zaehler, (z) {
      final s = z.stand;
      return {
        'Name': z.zeile.name,
        'Einheit': z.zeile.einheit,
        'Abrechnungseinheit': z.abrechnungseinheit,
        'letzte Ablesung': s.letzteAblesung,
        'letzter Stand': s.letzterStand,
        'Verbrauch seit Beginn': s.verbrauchSeitBeginn,
        'Tage seit Beginn': s.tageSeitBeginn,
        'Prognose Jahresverbrauch': s.prognoseJahresverbrauch,
        'Prognose Jahreskosten': s.prognoseJahreskosten,
        'Abschläge im Jahr': s.abschlaegeJahr,
        'Prognose Ergebnis': s.prognoseErgebnis,
        'Gutschriften': s.gutschriften,
        'nächste Ablesung': s.naechsteAblesung,
        'Ende des Abrechnungsjahres': s.abrechnungsende,
        'Status': s.status,
        'Vorrat': _vorrat(s.vorrat),
        'Einheitspreis': z.einheitspreis,
        'Termine aus Preisen': [
          for (final t in z.preistermine) {'Art': t.art, 'Tag': t.datum},
        ],
      };
    });

Map<String, Object?>? _vorrat(Vorratslage? v) => v == null
    ? null
    : {
        'Bestand': v.bestand,
        'reicht bis': v.reichtBis,
        'nachbestellen am': v.nachbestellenAm,
        'nachbestellen': v.nachbestellen,
      };

/// Je Zähler jede Ablesung nach ihrem Tag; an einem Tag gibt es nur eine.
Map<String, Object?> _ablesungen(List<ZaehlerMitStand> zaehler) => _jeZaehler(
      zaehler,
      (z) => {
        for (final a in z.ablesungen)
          _tagOderZeit(a.zeile.datum): {
            'Stand': a.zeile.stand,
            'Stand des neuen Zählers': a.zeile.neuerStand,
            'durchlaufender Stand': a.verbrauch.stand,
            'Verbrauch': a.verbrauch.verbrauch,
            'Tage': a.verbrauch.tage,
            'Verbrauch je Tag': a.verbrauch.proTag,
            'Verbrauchskosten': a.verbrauch.kosten,
            'feste Kosten': a.verbrauch.grundkosten,
            'Kosten gesamt': a.verbrauch.gesamtkosten,
          },
      },
    );

/// Je Zähler die zwölf Monate des Planjahrs, Januar zuerst.
Map<String, Object?> _monatswerte(List<ZaehlerMitStand> zaehler) => _jeZaehler(
      zaehler,
      (z) => {
        'Verbrauch': z.jahr.verbrauch,
        'Verbrauchskosten': z.jahr.kosten,
        'feste Kosten': z.jahr.grundkosten,
        'Summe Verbrauch': z.jahr.summeVerbrauch,
        'Summe Verbrauchskosten': z.jahr.summeKosten,
        'Summe Gesamtkosten': z.jahr.summeGesamtkosten,
      },
    );

/// Je Zähler die festgehaltenen Abrechnungen nach ihrer Nummer.
Map<String, Object?> _zaehlerabrechnungen(List<ZaehlerMitStand> zaehler) => _jeZaehler(
      zaehler,
      (z) => _nachNummer([
        for (final a in z.abrechnungen)
          (
            a.zeile.id,
            {
              'Zeitraum von': a.zeile.von,
              'Zeitraum bis': a.zeile.bis,
              'Anfangsstand': a.zeile.anfangsstand,
              'Endstand': a.zeile.endstand,
              'eingetragene Kosten': a.zeile.kosten,
              'eingetragene Abschläge': a.zeile.abschlaege,
              'Verbrauch': a.vergleich.verbrauch,
              'Tage': a.vergleich.tage,
              'Kosten laut App': a.vergleich.kostenLautApp,
              'Abschläge laut App': a.vergleich.abschlaegeLautApp,
              'Kosten laut Abrechnung': a.vergleich.kostenLautAbrechnung,
              'gezahlte Abschläge': a.vergleich.abschlaegeGezahlt,
              'Kosten': a.vergleich.kosten,
              'Abschläge': a.vergleich.abschlaege,
              'Ergebnis': a.vergleich.ergebnis,
              'Abweichung': a.vergleich.abweichung,
            },
          ),
      ]),
    );

/// Je Zähler die Preisstände, wie sie eingetragen sind, nach ihrer Nummer – mit
/// dem, was die Liste der Preise daraus rechnet –, und die Preise, mit denen die
/// App rechnet. Beim Vorrat kommen diese aus den Lieferungen.
Map<String, Object?> _preise(List<ZaehlerMitStand> zaehler, DateTime stichtag) => _jeZaehler(
      zaehler,
      (z) => {
        'eingetragen': _nachNummer([
          for (final p in z.preisstaende)
            (
              p.zeile.id,
              {
                'gültig ab': p.stand.gueltigAb,
                ..._preisstand(p.stand),
                'gilt am Stichtag': identical(z.preise.am(stichtag), p.stand),
                'abgelöst am': z.preise.abgeloestAm(p.stand),
                'Änderung': switch (z.preise.vorgaenger(p.stand)) {
                  null => null,
                  final davor => _preisaenderung(vergleichePreise(
                      davor,
                      p.stand,
                      jahresverbrauch: z.stand.prognoseJahresverbrauch,
                    )),
                },
              },
            ),
        ]),
        'zum Rechnen': _eindeutig([
          for (final s in z.rechenpreise.staende) (_tagOderZeit(s.gueltigAb), _preisstand(s)),
        ]),
      },
    );

Map<String, Object?> _preisstand(Preisstand s) => {
      'Anbieter': s.anbieter,
      'Tarif': s.tarif,
      'Preisgarantie bis': s.preisgarantieBis,
      'Abschlag im Monat': s.abschlagMonat,
      'Faktor': s.faktor,
      'je Abrechnungseinheit': s.jeAbrechnungseinheit,
      'Arbeitspreis': s.arbeitspreis,
      'Grundpreis im Jahr': s.grundpreisJahr,
      'Bestandteile': [
        for (final b in s.bestandteile)
          {'Bezeichnung': b.bezeichnung, 'Art': b.art, 'Betrag': b.betrag},
      ],
    };

Map<String, Object?> _preisaenderung(Preisaenderung a) => {
      'Arbeitspreis': a.arbeitspreis,
      'Grundpreis im Jahr': a.grundpreisJahr,
      'Mehrkosten im Jahr': a.mehrkostenJahr,
      'Erhöhung': a.erhoehung,
    };

// ---- Startseite ----

Map<String, Object?> _startseite(DashboardDaten d) {
  final k = d.kennzahlen;
  final h = d.hinweise;
  return {
    'Einnahmen im Monat': k.einnahmenMonat,
    'Ausgaben im Monat': k.ausgabenMonat,
    'Kreditraten im Monat': k.kreditratenMonat,
    'frei im Monat': k.freiMonat,
    'Sparquote': k.sparquote,
    'Kontostand am Jahresende': k.kontostandJahresende,
    'Restschuld': k.restschuld,
    'getilgt': k.getilgt,
    'Zinsen im Planjahr': k.zinsenImPlanjahr,
    'Sparziel': k.sparziel,
    'Sparziel erreicht': k.sparzielErreicht,
    'Ausgaben nach Kategorie': _eindeutig([
      for (final a in d.ausgaben.kategorien)
        (
          a.kategorie,
          {'Ausgaben': a.ausgaben, 'Verträge': a.vertraege, 'gesamt': a.gesamt},
        ),
    ]),
    'Ausgaben, Kreditraten': d.ausgaben.kreditraten,
    'Ausgaben, Summe laufend': d.ausgaben.summeAusgaben,
    'Ausgaben, Summe Verträge': d.ausgaben.summeVertraege,
    'Ausgaben, Summe gesamt': d.ausgaben.summeGesamt,
    'Kündigungsfristen': h.kuendigungsfristen,
    'Zahlungshinweise Verträge': h.zahlungenVertraege,
    'Zahlungshinweise Kredite': h.zahlungenKredite,
    'Zahlungshinweise': h.zahlungshinweise,
    'dringende Termine': h.termineDringend,
    'Warnfrist in Tagen': d.warnfristTage,
    'Ausgleich der Kredite': d.kreditAusgleich,
    'Einnahmen mit Abweichung': d.einnahmenAbweichend,
    'Ausgaben mit Abweichung': d.ausgabenAbweichend,
    'Budgets überschritten': d.budgetUeber,
    'Vermögen': _vermoegen(d.vermoegen),
    'Sparziele mit zu niedriger Rate': d.sparzieleRateZuNiedrig,
    'Zähler mit Nachzahlung': d.zaehlerNachzahlung,
    'Ergebnis der Nebenkosten': d.nebenkosten?.betrag,
    'Baufinanzierung': _baufinanzierung(d.baufinanzierung),
    'Steuer': switch (d.steuer) {
      null => null,
      final s => {
          'Steuerjahr': s.steuerjahr,
          'Ergebnis': s.ergebnis,
          'Quelle': s.quelle,
          'Bescheide': s.bescheide,
          'Erklärungen': s.erklaerungen,
        },
    },
    'Rente': _rente(d.rente),
    'Zuschüsse': d.zuschuesse,
    'Zuschüsse nur im Jahr': d.zuschuesseNurJahr,
    'Szenario': d.szenario,
    'fehlende Versicherungen': d.versicherungenFehlend,
    'Import ohne Kategorie': d.importOhneKategorie,
    'überfällige einmalige Posten': d.postenUeberfaellig,
    'Checkliste, erledigt': d.checkliste?.anzahlErledigt,
    'Checkliste, gesamt': d.checkliste?.gesamt,
    'Jahre in der Übersicht': d.mehrjahre?.jahre.length,
    'Nettozuwachs über die Jahre': d.mehrjahre?.nettoZuwachs,
    'vorläufige Jahre': _eindeutig([
      for (final v in d.vorlaeufig)
        ('${v.jahr}', {'Steuer': v.steuer, 'Nebenkosten': v.nebenkosten}),
    ]),
    'abgelaufene Fristen': [
      for (final f in d.abgelaufeneFristen)
        {'Steuerjahr': f.steuerjahr, 'Name': f.name, 'Frist': f.frist, 'möglich': f.moeglich},
    ],
    'Bescheide': _nachNummer([
      for (final MapEntry(key: jahr, value: b) in d.bescheide.entries)
        (jahr, {'eingetragen': b.da, 'erwartet': b.von}),
    ]),
    'leer': d.leer,
  };
}

Map<String, Object?>? _vermoegen(Vermoegensuebersicht? v) => v == null
    ? null
    : {
        'gesamt': v.gesamt,
        'liquide': v.liquide,
        'Verbindlichkeiten': v.verbindlichkeiten,
        'netto': v.netto,
        'Notgroschen': v.notgroschen,
        'Ziel des Notgroschens': v.notgroschenZiel,
        'Reichweite in Monaten': v.reichweiteMonate,
        'Notgroschen in Monaten': v.notgroschenMonate,
        'Notgroschen erreicht': v.notgroschenErreicht,
        'nach Art': _eindeutig([for (final a in v.nachArt) (a.art, a.stand)]),
      };

Map<String, Object?>? _baufinanzierung(Baufinanzierung? b) => b == null
    ? null
    : {
        'Rate': b.rate,
        'Ende der Zinsbindung': b.endeZinsbindung,
        'gezahlte Raten': b.gezahlteRaten,
        'Raten der Zinsbindung': b.ratenZinsbindung,
        'Restschuld heute': b.restschuldHeute,
        'Monate bis zum Ende': b.monateBisEnde,
        'Restschuld am Ende': b.restschuldEnde,
        'Zinsen der Bindung': b.zinsenBindung,
        'Status': b.status,
        'Rate bei hohem Zins': b.stressRate,
        'Mehrbelastung bei hohem Zins': b.stressMehrbelastung,
        'Rate danach': b.anschlussrate,
        'Vergleich ab': b.forwardVergleichAb,
        'letzte Rate': b.letzteRate,
        'Zinsen gesamt': b.zinsenGesamt,
      };

Map<String, Object?>? _rente(Rentenplanung? r) => r == null
    ? null
    : {
        'netto im Monat': r.renteNetto,
        'Wunscheinkommen': r.wunscheinkommen,
        'Lücke': r.luecke,
        'gedeckt': r.gedeckt,
        'Deckung': r.deckung,
        'Kapitalbedarf': r.kapitalbedarf,
        'angespart': r.angespart,
        'Sparrate': r.sparrate,
        'Aktivrente im Monat': r.aktivrenteMonat,
      };

Map<String, Object?> _ueberfaellig(List<AbrechnungZeile> posten) => _nachNummer([
      for (final p in posten) (p.id, {'fällig am': p.faelligAm, 'Betrag': p.betrag}),
    ]);

// ---- Jahresplan ----

/// Der Plan eines Jahres; die Listen haben je Monat einen Wert, Januar zuerst.
Map<String, Object?> _jahresplan(Jahresplan p) {
  List<Object?> jeMonat(Object? Function(JahresplanMonat m) wert) => [...p.monate.map(wert)];
  return {
    'Jahr': p.jahr,
    'Anfangssaldo': p.anfangssaldo,
    'Kontostand am Jahresende': p.kontostandJahresende,
    'Sparquote': p.sparquote,
    'Abweichung Einnahmen': p.abweichungEinnahmen,
    'Abweichung Ausgaben': p.abweichungAusgaben,
    'Einnahmen im Jahr': p.summe((m) => m.einnahmen),
    'Ausgaben im Jahr': p.summe((m) => m.ausgabenGesamt),
    'Saldo im Jahr': p.summe((m) => m.saldo),
    'Monat': jeMonat((m) => m.monat),
    'Einnahmen': jeMonat((m) => m.einnahmen),
    'laufende Ausgaben': jeMonat((m) => m.laufendeAusgaben),
    'Verträge': jeMonat((m) => m.vertraege),
    'Kreditraten': jeMonat((m) => m.kreditraten),
    'Ausgaben': jeMonat((m) => m.ausgabenGesamt),
    'einmalige Posten': jeMonat((m) => m.abrechnungen),
    'auf eigene Konten': jeMonat((m) => m.aufEigeneKonten),
    'Saldo': jeMonat((m) => m.saldo),
    'Kontostand': jeMonat((m) => m.kontostand),
    'Einnahmen laut Buchungen': jeMonat((m) => m.istEinnahmen),
    'Ausgaben laut Buchungen': jeMonat((m) => m.istAusgaben),
    'Saldo laut Buchungen': jeMonat((m) => m.istSaldo),
    'Abweichung Einnahmen im Monat': jeMonat((m) => m.abweichungEinnahmen),
    'Abweichung Ausgaben im Monat': jeMonat((m) => m.abweichungAusgaben),
  };
}

// ---- Jahresabschluss ----

Map<String, Object?> _abschluss(Jahresabschluss a) => {
      'Jahr': a.jahr,
      'Monate mit Buchungen': a.istMonate,
      'Buchungen vollständig': a.istVollstaendig,
      'Plan und Ist': _eindeutig([
        for (final z in a.planIst)
          (
            z.art.name,
            {
              'Plan': z.plan,
              'Ist': z.ist,
              'Abweichung': z.abweichung,
              'für die Jahresübersicht': z.fuerArchiv,
            },
          ),
      ]),
      'Vermögen': a.gesamtvermoegen,
      'liquide': a.liquide,
      'Schulden': a.schulden,
      'Nettovermögen': a.nettovermoegen,
      'Zinskosten': a.zinskosten,
      'Tilgung': a.tilgung,
      'Ergebnis der Steuer': a.steuerErgebnis,
      'Ergebnis der Nebenkosten': a.nebenkostenErgebnis,
      'Versicherungsbeiträge': a.versicherungsbeitraege,
      'in Sparzielen angespart': a.sparzieleAngespart,
    };

/// Womit der Dialog „Jahr abschließen“ aufgeht.
Map<String, Object?> _vorlage(Abschlussvorlage v) {
  final ende = v.jahresende;
  final konto = v.kontostandVorbelegung;
  final saldo = v.anfangssaldoAbweichung;
  return {
    'Jahr': v.abschluss.jahr,
    'Jahr des Plans': v.plan.jahr,
    'Monate': v.monate,
    'vorgeschlagene Quelle': v.vorgabe,
    'Werte am Jahresende': {
      'Herkunft': ende.herkunft,
      'Stand zum': ende.standZum,
      'Vermögen': ende.vermoegen,
      'Schulden': ende.schulden,
      'liquide': ende.liquide,
      'in Sparzielen angespart': ende.sparziele,
      'Kontostand': ende.kontostandIst,
      'von der App festgehalten am': ende.automatischAm,
    },
    'Stand zum Dezember festgehalten': v.dezemberstand != null,
    'Zeile in der Jahresübersicht vorhanden': v.vorhandeneZeile != null,
    'Steuer': {
      'Betrag': v.steuer.betrag,
      'Stand': v.steuer.stand,
      'Schätzung': v.steuer.schaetzung,
      'gesperrt': v.steuer.gesperrt,
      'erwartete Erklärungen': v.steuerErwartung.personen,
      'Erwartung sicher': v.steuerErwartung.sicher,
      'Erklärungen der Form': v.steuerErwartung.personenDerForm,
    },
    'Nebenkosten': {'Betrag': v.nebenkosten.betrag, 'Stand': v.nebenkosten.stand},
    'Warnungen': v.warnungen,
    'Kontostand': {
      'Herkunft': konto.herkunft,
      'Betrag': konto.wert,
      'Angebot': konto.angebot?.wert,
      'Konten mit rechnerischem Stand': [...?konto.angebot?.rechnerisch.map((k) => k.id)],
      'Konten ohne Stand': [for (final k in konto.ohneStand) k.id],
      'Konten zählen': konto.zaehlt,
    },
    'Abweichung vom Anfangssaldo': saldo == null
        ? null
        : {
            'Summe der Konten in Cent': saldo.summeCent,
            'Abweichung in Cent': saldo.abweichungCent,
            'Konten mit rechnerischem Stand': [for (final k in saldo.rechnerischeKonten) k.id],
            'Konten mit späterem Beginn': [for (final k in saldo.beginnenSpaeter) k.id],
          },
  };
}

/// Die Zeile, die „Jahr abschließen“ schreibt, wenn im Dialog nichts geändert
/// wird. Ein unveränderter Betrag geht dort ungerundet hinein.
Map<String, Object?> _abschlusszeile(Abschlussvorlage v) {
  final quelle = werteNachQuelle(v.vorgabe, v.plan);
  double? betrag(double? wert, Ergebnisstand stand) =>
      stand == Ergebnisstand.entfaellt ? null : wert;
  final z = abschlusszeile(
    v,
    Abschlusseingabe(
      quelle: v.vorgabe,
      einnahmen: quelle.einnahmen,
      ausgaben: quelle.ausgaben,
      kontostandIst: v.kontostandVorbelegung.wert,
      steuer: betrag(v.steuer.betrag, v.steuer.stand),
      steuerStand: v.steuer.stand,
      nebenkosten: betrag(v.nebenkosten.betrag, v.nebenkosten.stand),
      nebenkostenStand: v.nebenkosten.stand,
      notiz: (v.vorhandeneZeile?.notiz ?? '').trim(),
    ),
  );
  return {
    'Jahr': z.jahr.value,
    'Einnahmen': z.einnahmen.value,
    'Ausgaben': z.ausgaben.value,
    'Vermögen': z.gesamtvermoegen.value,
    'Schulden': z.schulden.value,
    'Ergebnis der Steuer': z.steuerErgebnis.value,
    'Ergebnis der Nebenkosten': z.nebenkostenErgebnis.value,
    'Zinskosten': z.zinskosten.value,
    'Notiz': z.notiz.value,
    'Einnahmen laut Plan': z.planEinnahmen.value,
    'Ausgaben laut Plan': z.planAusgaben.value,
    'einmalige Posten laut Plan': z.planAbrechnungen.value,
    'Einnahmen laut Buchungen': z.istEinnahmen.value,
    'Ausgaben laut Buchungen': z.istAusgaben.value,
    'Monate mit Buchungen': z.istMonate.value,
    'Quelle': z.quelle.value,
    'Monate aus Buchungen als Zahl': z.istMaske.value,
    'Werte von Hand': z.werteVonHand.value,
    'Tilgung': z.tilgung.value,
    'Versicherungsbeiträge': z.versicherungsbeitraege.value,
    'liquide': z.liquide.value,
    'in Sparzielen angespart': z.sparzieleAngespart.value,
    'Anfangssaldo': z.anfangssaldo.value,
    'Kontostand laut Plan': z.kontostandPlan.value,
    'Kontostand laut Auszug': z.kontostandIst.value,
    'Stand zum': z.standZum.value,
    'abgeschlossen am': z.abgeschlossenAm.value,
    'Schätzung der Steuer': z.steuerSchaetzung.value,
    'Steuer vorläufig': z.steuerVorlaeufig.value,
    'Schätzung der Nebenkosten': z.nebenkostenSchaetzung.value,
    'Nebenkosten vorläufig': z.nebenkostenVorlaeufig.value,
    'Quelle des Kontostands': z.kontostandQuelle.value,
  };
}

Map<String, Object?> _mehrjahre(Mehrjahresuebersicht m) => {
      'Jahre': _nachNummer([
        for (final z in m.jahre) (z.werte.jahr, _jahreszeile(z)),
      ]),
      'Inflation': m.inflation,
      'vergleichbar': m.vergleichbar,
      'mittlere Sparquote': m.durchschnittSparquote,
      'Wachstum der Einnahmen': m.einkommenswachstum,
      'Wachstum der Ausgaben': m.ausgabenwachstum,
      'reales Wachstum der Einnahmen': m.realesEinkommenswachstum,
      'Nettozuwachs': m.nettoZuwachs,
      'Wachstum des Nettovermögens': m.nettoWachstum,
      'bestes Jahr': m.bestesJahr,
      'Summe der Steuer': m.summeSteuer,
      'Summe der Zinskosten': m.summeZinskosten,
      'Ausgaben wachsen schneller': m.ausgabenWachsenSchneller,
    };

Map<String, Object?> _jahreszeile(Jahreszeile z) {
  final w = z.werte;
  return {
    'laufend': w.laufend,
    'Einnahmen': w.einnahmen,
    'Ausgaben': w.ausgaben,
    'Saldo': w.saldo,
    'Sparquote': w.sparquote,
    'Vermögen': w.gesamtvermoegen,
    'Schulden': w.schulden,
    'Nettovermögen': w.nettovermoegen,
    'Veränderung des Nettovermögens': z.deltaNettovermoegen,
    'Ergebnis der Steuer': w.steuerErgebnis,
    'Steuer vorläufig': w.steuerVorlaeufig,
    'Ergebnis der Nebenkosten': w.nebenkostenErgebnis,
    'Nebenkosten vorläufig': w.nebenkostenVorlaeufig,
    'Zinskosten': w.zinskosten,
  };
}

Map<String, Object?> _checkliste(Checklistenstand s) => {
      'Jahr': s.jahr,
      'Aufgaben': _eindeutig([
        for (final a in checkliste)
          (
            a.schluessel,
            {
              'von Hand abgehakt': s.vonHand(a),
              'erkannt': s.erkannt(a),
              'Befund vorhanden': s.pruefung.befunde.containsKey(a.schluessel),
              'ausgeblendet': s.pruefung.ausgeblendet.containsKey(a.schluessel),
            },
          ),
      ]),
      'gesamt': s.gesamt,
      'erledigt': s.anzahlErledigt,
      'erledigt von Hand': s.anzahlVonHand,
      'Fortschritt': s.fortschritt,
    };

/// Was die Checkliste zu ihren Aufgaben sagt und warum sie welche ausblendet.
Map<String, Object?> _befunde(Checklistenpruefung p) => {
      'Befunde': {
        for (final MapEntry(key: aufgabe, value: b) in p.befunde.entries)
          aufgabe: {'erkannt': b.erkannt, 'Text': b.text},
      },
      'ausgeblendet': p.ausgeblendet,
    };

// ---- Steuerjahr ----

Map<String, Object?> _steuerjahr(Steueruebersicht u) {
  final s = u.schaetzung;
  final angaben = u.jahresstand.angaben;
  return {
    'Form': s.form,
    'Form angenommen': u.formAngenommen,
    'Kinder': angaben.kinder,
    'Status': [angaben.status1, angaben.status2],
    'Kirchensteuer': [angaben.kirche1, angaben.kirche2],
    'Angaben festgehalten am': u.jahresstand.festgehaltenAm,
    'Person 2 benutzt': u.person2Benutzt,
    'Regelaltersrente': [u.regelaltersrente.$1, u.regelaltersrente.$2],
    'Kapitalerträge aus Einnahmen': u.kapitalertraegeAusEinnahmen,
    'Kapitalerträge anteilig': u.kapitalertraegeAnteilig,
    'eigene Kapitalerträge': u.kapitalertraegeEigene,
    'hat Einkünfte': u.hatEinkuenfte,
    'Lohn vorläufig': [u.lohnVorlaeufig.$1, u.lohnVorlaeufig.$2],
    'Lohn fehlt': [u.lohnFehlt.$1, u.lohnFehlt.$2],
    'Pflegebeitrag angenommen': u.pflegebeitragAngenommen,
    'beschlossener Grundfreibetrag': u.grundfreibetragBeschlossen,
    'Parameter, jüngster Stand': u.parameter.stand,
    'Parameter, ohne eigenen Stand': u.parameter.ohneStand,
    'Parameter, vorläufig': u.parameter.vorlaeufig,
    'Belege': _nachNummer([
      for (final b in u.belege)
        if (b.id != null) (b.id!, _beleg(b)),
    ]),
    // Belege, die die App selbst ableitet, haben keine Nummer.
    'automatische Belege': _belegfolge([
      for (final b in u.belege)
        if (b.id == null) b,
    ]).map(_beleg),
    'Summen der Belege': _eindeutig([
      for (final b in s.belege.summen)
        (b.bereich.name, {'Anzahl': b.anzahl, 'absetzbar': b.absetzbar}),
    ]),
    'fehlende Belege': s.belege.fehlendeBelege,
    'Kapitalerträge': s.kapitalertraege,
    'einbehaltene Kapitalertragsteuer': s.einbehalteneKapitalertragsteuer,
    'Sparer-Pauschbetrag': s.sparerPauschbetrag,
    'steuerpflichtige Kapitalerträge': s.steuerpflichtigeKapitalertraege,
    'Abgeltungsteuer': s.abgeltungsteuer,
    'Summe der Einkünfte': s.summeEinkuenfte,
    'Sonderausgaben': s.sonderausgaben,
    'außergewöhnliche Belastungen': s.aussergewoehnlicheBelastungen,
    'zumutbare Belastung': s.zumutbareBelastung,
    'abziehbare Belastungen': s.abziehbareBelastungen,
    'zu versteuerndes Einkommen': s.zuVersteuerndesEinkommen,
    'Einkommensteuer nach Tarif': s.einkommensteuerTarif,
    'Ermäßigung nach § 35a': s.ermaessigung35a,
    'festzusetzende Steuer': s.festzusetzendeSteuer,
    'Solidaritätszuschlag': s.solidaritaetszuschlag,
    'Kirchensteuer, Betrag': s.kirchensteuer,
    'Steuer gesamt': s.steuerGesamt,
    'Abzug vom Lohn': s.lohnabzug,
    'Vorauszahlungen': s.vorauszahlungen,
    'davon geplant': s.vorauszahlungenGeplant,
    'bereits gezahlt': s.bereitsGezahlt,
    'Ergebnis der Einkommensteuer': s.ergebnisEinkommensteuer,
    'Ergebnis der Kapitalerträge': s.ergebnisKapital,
    'Erstattung': s.erstattung,
    'durchschnittlicher Steuersatz': s.durchschnittssteuersatz,
    'vorläufig': s.vorlaeufig,
    'Person 2 übergangen': s.person2Uebergangen,
    'übergangene Belege': s.uebergangeneBelege,
    'verfallend': _verfallend(s.verfallend),
    'Personen': [_steuerperson(s.person1), _steuerperson(s.person2)],
    'Erklärungen': _eindeutig([
      for (final e in s.erklaerungen) (e.schluessel.person.name, _erklaerung(e)),
    ]),
  };
}

Map<String, Object?> _beleg(Steuerbeleg b) => {
      'Kategorie': b.kategorie,
      'Bereich': b.bereich,
      'Person': b.person,
      'Tag': b.datum,
      'Betrag': b.betrag,
      'Erstattung': b.erstattung,
      'absetzbar': b.absetzbar,
      'automatisch': b.automatisch,
      'Steuerjahr': b.steuerjahr,
    };

Map<String, Object?>? _verfallend(VerfallendeBetraege? v) => v == null
    ? null
    : {
        'Person': v.person,
        'Belege': v.belege,
        'Kapitalerträge': v.kapitalertraege,
        'Kapitalertragsteuer': v.kapitalertragsteuer,
        'Vorauszahlungen': v.vorauszahlungen,
      };

Map<String, Object?> _steuerperson(Personenergebnis p) => {
      'Bruttolohn': p.angaben.bruttolohn,
      'Regelaltersgrenze erreicht': p.regelaltersgrenzeErreicht,
      'Aktivrente': p.aktivrente,
      'steuerpflichtiger Lohn': p.steuerpflichtigerLohn,
      'Entfernungspauschale': p.entfernungspauschale,
      'Homeoffice-Pauschale': p.homeofficePauschale,
      'weitere Werbungskosten': p.weitereWerbungskosten,
      'tatsächliche Werbungskosten': p.werbungskostenTatsaechlich,
      'Werbungskosten angesetzt': p.werbungskostenAngesetzt,
      'Gewerkschaft': p.gewerkschaft,
      'Einkünfte aus Lohn': p.einkuenfteLohn,
      'Rentenmonate': p.rentenmonate,
      'gesetzliche Rente': p.gesetzlicheRente,
      'Betriebsrente': p.betriebsrente,
      'private Rente': p.privateRente,
      'Besteuerungsanteil': p.besteuerungsanteil,
      'Rentenfreibetrag': p.rentenfreibetrag,
      'steuerpflichtige gesetzliche Rente': p.steuerpflichtigeRente,
      'steuerpflichtige private Rente': p.steuerpflichtigePrivateRente,
      'Werbungskosten zur Rente': p.werbungskostenRente,
      'Einkünfte aus Renten': p.einkuenfteRente,
      'Summe der Einkünfte': p.summeEinkuenfte,
      'Altersvorsorge': p.altersvorsorge,
      'Altersvorsorge abziehbar': p.altersvorsorgeAbziehbar,
      'Grund des Pflegebeitrags': p.pflegebeitragsgrund,
      'Kranken- und Pflegeversicherung': p.basisKvPv,
      'sonstige Vorsorge': p.sonstigeVorsorge,
      'Vorsorge abziehbar': p.vorsorgeAbziehbar,
      'gezahlte Kirchensteuer': p.kirchensteuerGezahlt,
      'Kirchensteuer aus Vorauszahlungen': p.kirchensteuerAusRaten.gezahlt,
      'Kirchensteuer aus geplanten Vorauszahlungen': p.kirchensteuerAusRaten.geplant,
      'Spenden': p.spenden,
      'Kinderbetreuung': p.kinderbetreuung,
      'Schulgeld': p.schulgeld,
      'übrige Sonderausgaben': p.uebrigeSonderausgaben,
      'Sonderausgaben': p.sonderausgaben,
      'außergewöhnliche Belastungen': p.aussergewoehnlicheBelastungen,
      'bereits gezahlt': p.bereitsGezahlt,
    };

Map<String, Object?> _erklaerung(Erklaerungsschaetzung e) => {
      'zählt': e.zaehlt,
      'Kapitalerträge': e.kapitalertraege,
      'einbehaltene Kapitalertragsteuer': e.einbehalteneKapitalertragsteuer,
      'Sparer-Pauschbetrag': e.sparerPauschbetrag,
      'steuerpflichtige Kapitalerträge': e.steuerpflichtigeKapitalertraege,
      'Kosten haushaltsnah': e.kostenHaushaltsnah,
      'Kosten Handwerker': e.kostenHandwerker,
      'Anteil am Höchstbetrag nach § 35a': e.anteilHoechstbetrag35a,
      'Abgeltungsteuer': e.abgeltungsteuer,
      'Summe der Einkünfte': e.summeEinkuenfte,
      'Sonderausgaben': e.sonderausgaben,
      'außergewöhnliche Belastungen': e.aussergewoehnlicheBelastungen,
      'zumutbare Belastung': e.zumutbareBelastung,
      'abziehbare Belastungen': e.abziehbareBelastungen,
      'zu versteuerndes Einkommen': e.zuVersteuerndesEinkommen,
      'Einkommensteuer nach Tarif': e.einkommensteuerTarif,
      'Ermäßigung nach § 35a': e.ermaessigung35a,
      'festzusetzende Steuer': e.festzusetzendeSteuer,
      'Solidaritätszuschlag': e.solidaritaetszuschlag,
      'Kirchensteuer': e.kirchensteuer,
      'Steuer gesamt': e.steuerGesamt,
      'Abzug vom Lohn': e.lohnabzug,
      'Vorauszahlungen': e.vorauszahlungen.summe,
      'bereits gezahlt': e.bereitsGezahlt,
      'Ergebnis der Einkommensteuer': e.ergebnisEinkommensteuer,
      'Ergebnis der Kapitalerträge': e.ergebnisKapital,
      'Erstattung': e.erstattung,
      'durchschnittlicher Steuersatz': e.durchschnittssteuersatz,
      'vorläufig': e.vorlaeufig,
    };

/// Was für das Jahr zu erwarten ist: Stand, Pflicht und Frist je Erklärung.
Map<String, Object?> _erklaerungsjahr(Erklaerungsjahr j) => {
      'Form': j.form,
      'Form angenommen': j.formAngenommen,
      'Form gesperrt': j.formGesperrt,
      'erwartetes Ergebnis': j.erwartetesErgebnis,
      'hat ein Ergebnis': j.hatErgebnis,
      'hat ein Ergebnis ohne Abschluss': j.hatErgebnisOhneArchiv,
      'ohne Erklärung': j.ohneErklaerung,
      'vorläufig': j.vorlaeufig,
      'Bescheide': {
        'eingetragen': j.bescheide.eingetragen,
        'ohne Erklärung': j.bescheide.ohneErklaerung,
        'erwartet': j.bescheide.erwartet,
        'Summe': j.bescheide.summe,
        'vollständig': j.bescheide.vollstaendig,
        'sicher': j.bescheide.sicher,
      },
      'Erklärungen': _eindeutig([
        for (final l in j.lagen)
          (
            l.schluessel.person.name,
            {
              'Stand': l.stand,
              'Quelle des Stands': l.standquelle,
              'abgegeben am': l.abgegebenAm,
              'zählt': l.zaehlt,
              'erwartet': l.erwartet,
              'offen': l.offen,
              'Pflicht': l.pflicht.lage,
              'Gründe der Pflicht': l.pflicht.gruende,
              'zu prüfen': l.pflicht.pruefgruende,
              'Wahl der Pflicht': l.pflicht.wahl,
              'Beratung': l.beratung,
              'Beratung aus dem Vorjahr': l.beratungAusVorjahr,
              'Frist': l.frist,
              'Frist abweichend': l.fristAbweichend,
              'festgehaltenes Ergebnis': l.festgehalten?.ergebnis,
              'Vergleichsbetrag': l.vergleich?.betrag,
              'Herkunft des Vergleichs': l.vergleich?.herkunft,
              'erwartetes Ergebnis': l.erwartetesErgebnis,
              'Bekanntgabe': l.bekanntgabe,
              'Ende der Einspruchsfrist': l.einspruchsende,
              'Zahltag': l.zahltag,
              'einmaliger Posten': l.posten?.id,
              'Posten deckt den Bescheid': l.postenDeckt,
              'verfallend': _verfallend(l.verfallend),
              'Vorauszahlungen': [for (final r in l.raten) r.id]..sort(),
              'offene Vorauszahlungen': [for (final r in l.offeneRaten) r.id]..sort(),
              'Jahr ohne Angaben': l.jahrOhneAngaben,
              'Haushalt festgehalten': l.haushaltFestgehalten,
            },
          ),
      ]),
    };

Map<String, Object?> _erwartung(Steuererwartung e) => {
      'Personen': e.personen,
      'sicher': e.sicher,
      'Personen der Form': e.personenDerForm,
    };

Map<String, Object?> _angaben(Jahresangaben a) => {
      'Form': a.form,
      'Kinder': a.kinder,
      'Status': [a.status1, a.status2],
      'Kirchensteuer': [a.kirche1, a.kirche2],
    };

/// Was beim Schreiben einer Erklärung über das Jahr gilt.
Map<String, Object?> _jahresrahmen(Jahresrahmen r) => {
      'Jahr': r.jahr,
      'Erwartung': _erwartung(r.erwartung),
      'Angaben ohne festgehaltene Zeile': _angaben(r.ohneZeile),
      'Beträge nach § 35a': {
        for (final a in r.paragraf35a)
          for (final b in a.betraege) b.art.name: b.betrag,
      },
      'festgehalten würde am': r.am,
    };

/// Was die gespeicherten Erklärungen für die Jahresübersicht ergeben.
Map<String, Object?> _archivsteuer(Archivsteuer a) => {
      'Erwartung': _erwartung(a.erwartung),
      'Bescheide': {
        'eingetragen': a.bescheide.eingetragen,
        'ohne Erklärung': a.bescheide.ohneErklaerung,
        'erwartet': a.bescheide.erwartet,
        'Summe': a.bescheide.summe,
        'vollständig': a.bescheide.vollstaendig,
        'alle ohne Erklärung': a.bescheide.alleOhneErklaerung,
        'sicher': a.bescheide.sicher,
      },
      'festgehaltene Schätzungen': a.festgehalten,
      'Bescheid vom': a.bescheidVom,
      'Erklärungen': _eindeutig([
        for (final e in a.erklaerungen)
          (e.person.name, {'Name': e.name, 'hat Bescheid': e.hatBescheid}),
      ]),
      'teilweise': switch (a.teilweise) {
        null => null,
        final t => {'da': t.da, 'von': t.von},
      },
    };

/// Die Angaben je Jahr und welche Jahre sich mit neuen verschöben. Die neuen
/// Angaben sind gedacht: jede Form, zwei Kinder, eine Person im Ruhestand.
Map<String, Object?> _jahresangaben(Jahresangabenquellen q, int laufendesJahr) {
  final jahre = {
    ...q.jahreMitDaten,
    ...q.jahreMitStand,
    ...q.festgehalteneJahre,
    ..._steuerjahre,
  };
  const ruhestand = (id: 1, daten: PersonenCompanion(status: Value('Rentner')));
  Map<String, Object?> betroffen(List<BetroffenesJahr> betroffene) => _nachNummer([
        for (final b in betroffene)
          (b.jahr, {'bisher': _angaben(b.bisher), 'gesperrt': b.gesperrt}),
      ]);
  return {
    'Jahre mit Daten': q.jahreMitDaten.toList()..sort(),
    'Jahre mit Stand': q.jahreMitStand.toList()..sort(),
    'festgehaltene Jahre': q.festgehalteneJahre,
    'Jahre': _nachNummer([
      for (final jahr in jahre)
        (
          jahr,
          () {
            final s = q.stand(jahr);
            return {
              'Angaben': _angaben(s.angaben),
              'Form angenommen': s.formAngenommen,
              'Herkunft': s.herkunft,
              'festgehalten am': s.festgehaltenAm,
              'ohne festgehaltene Zeile': _angaben(q.ohneZeile(jahr)),
              'mit zwei Kindern': _angaben(q.ohneZeile(jahr, kinder: 2)),
              'Person 1 im Ruhestand': _angaben(q.ohneZeile(jahr, person: ruhestand)),
            };
          }(),
        ),
    ]),
    'betroffen': {
      for (final form in Steuerform.values)
        'Form ${form.name}': betroffen(q.betroffen(laufendesJahr: laufendesJahr, form: form)),
      'zwei Kinder': betroffen(q.betroffen(laufendesJahr: laufendesJahr, kinder: 2)),
      'zwei Kinder, ohne das laufende Jahr': betroffen(
        q.betroffen(laufendesJahr: laufendesJahr, kinder: 2, ohneJahr: laufendesJahr),
      ),
      'Person 1 im Ruhestand':
          betroffen(q.betroffen(laufendesJahr: laufendesJahr, person: ruhestand)),
    },
  };
}

/// Welcher gespeicherte Beleg zu welcher Buchung oder Zahlung gehört.
Map<String, Object?> _belegquellen(Belegquellen q) => {
      'Quelle je Beleg': _nachNummer([
        for (final MapEntry(key: beleg, value: quelle) in q.quelleZuBeleg.entries)
          (
            beleg,
            {
              'Art': switch (quelle) {
                Buchungsquelle() => 'Buchung',
                Zahlungsquelle() => 'Zahlung',
              },
              'Nummer': quelle.id,
              'Tag': quelle.datum,
              'Betrag': quelle.betrag,
            },
          ),
      ]),
      'Beleg je Buchung':
          _nachNummer([for (final e in q.belegZuBuchung.entries) (e.key, e.value.id)]),
      'Beleg je Zahlung':
          _nachNummer([for (final e in q.belegZuZahlung.entries) (e.key, e.value.id)]),
      'Belege in ihrer Folge': [for (final b in q.alle) b.id],
      'Belege': _nachNummer([for (final b in q.alle) (b.id!, _beleg(b))]),
    };

Map<String, Object?> _offeneErklaerungen(OffeneErklaerungen o) => {
      'offen': _eindeutig([
        for (final l in o.offen)
          (
            '${l.schluessel.steuerjahr} | ${l.schluessel.person.name}',
            {'Stand': l.stand, 'Pflicht': l.pflicht.lage, 'Frist': l.frist},
          ),
      ]),
      'Jahre mit Fehler': o.fehler.keys.toList()..sort(),
      'vollständig': o.vollstaendig,
    };

// ---- Zuschüsse ----

Map<String, Object?> _zuschuesse(Zuschussuebersicht u) {
  final p = u.pruefung;
  return {
    'Jahr': u.jahr,
    'nur Person 1 erklärt': u.nurPerson1Erklaert,
    'Person 2 nur im Haushalt': u.person2NurImHaushalt,
    'Bewilligungen unlesbar': u.bewilligungenUnlesbar,
    'geltendes Kindergeld': u.geltendesKindergeld,
    'Mietenstufe zu prüfen': u.wohngeldpruefung?.mietenstufe,
    'Freibetrag zu prüfen': u.wohngeldpruefung?.freibetrag,
    'Leistungen': _eindeutig([
      for (final z in p.zeilen) (z.leistung.name, _leistung(z)),
    ]),
    'zusätzlich möglich': p.zusaetzlichMoeglich,
    'entweder oder': p.entwederOder,
    'hat Einkommen': p.hatEinkommen,
    'Haushaltsmitglieder': p.haushaltsmitglieder,
    'Kinder': p.kinder,
    'Freibeträge': p.freibetraege,
    'Gesamteinkommen': p.gesamteinkommen,
    'Zinsen': p.zinsen,
    'Tilgung': p.tilgung,
    'Bewirtschaftung': p.pauschale,
    'Belastung': p.belastung,
    'Kosten der Unterkunft': p.unterkunftskosten,
    'Erwerbseinkommen': p.erwerbseinkommen,
    'Bedarf der Eltern': p.elternbedarf,
    'Kinderzuschlag': p.kinderzuschlag,
    'Mindesteinkommen erreicht': p.mindesteinkommenErreicht,
    'Bedarf der Grundsicherung': p.bedarfGrundsicherung,
    'Einkommen im Szenario': p.szenarioEinkommen,
    'Einkommen im Szenario aus Renten': p.szenarioEinkommenAusRenten,
    'Szenario rechnet mit den Renten': p.szenarioAusRenten,
    'Personen': [
      for (final e in [p.person1, p.person2])
        {
          'Bruttolohn': e.bruttolohn,
          'Werbungskosten': e.werbungskosten,
          'Renten': e.renten,
          'Werbungskosten zur Rente': e.werbungskostenRente,
          'sonstige': e.sonstige,
          'Summe': e.summe,
          'pauschaler Abzug': e.pauschalabzug,
          'Jahreseinkommen': e.jahreseinkommen,
        },
    ],
    'Wohngeld': _wohngeld(p.wohngeld),
    'Wohngeld im Szenario': _wohngeld(p.szenario),
    'vorläufiges Wohngeld': p.vorlaeufigesWohngeld?.betrag,
    'vorläufiger Pauschbetrag': p.vorlaeufigesWohngeld?.pauschbetrag,
    'Pauschbetrag weicht ab': p.pauschbetragWeichtAb,
  };
}

Map<String, Object?> _leistung(Zuschusszeile z) => {
      'Status': z.status,
      'im Monat': z.monat,
      'im Jahr': z.jahr,
      'zählt': z.zaehlt,
      'zusätzlich': z.zusaetzlich,
      'nur Jahresbetrag': z.nurJahresbetrag,
      'Hinweis': z.hinweis,
      'Hinweis ab': z.hinweisAb,
      'Bescheid': switch (z.bescheid) {
        null => null,
        final b => {
            'Stand': b.stand,
            'im Monat': b.monat,
            'Tag': b.datum,
            'Anzahl': b.anzahl,
            'vor 2027': b.vor2027,
          },
      },
      'Schätzung': switch (z.schaetzung) {
        null => null,
        final s => {'Status': s.status, 'im Monat': s.monat, 'im Jahr': s.jahr},
      },
    };

Map<String, Object?> _wohngeld(Wohngeld w) => {
      'Haushaltsmitglieder': w.haushaltsmitglieder,
      'Mietenstufe': w.mietenstufe,
      'Wohnform': w.wohnform,
      'Miete': w.miete,
      'Einkommen': w.einkommen,
      'Höchstbetrag': w.hoechstbetrag,
      'Klimakomponente': w.klimakomponente,
      'Heizkosten': w.heizkosten,
      'berücksichtigte Miete': w.m,
      'berücksichtigtes Einkommen': w.y,
      'Beiwerte': [w.a, w.b, w.c],
      'ungerundet': w.ungerundet,
      'Betrag': w.betrag,
      'Einkommensgrenze': w.einkommensgrenze,
      'Status': w.status,
    };

// ---- Termine ----

Map<String, Object?> _termine(Terminliste l) => {
      'Termine': _eindeutig([for (final t in l.termine) (_terminname(t), _termin(t))]),
      'je Dringlichkeit': {for (final d in Dringlichkeit.values) d.name: l.anzahl(d)},
      'dringend': l.dringend,
      'bald': l.bald,
      'geplant': l.geplant,
      'nächster': l.naechster == null ? null : _terminname(l.naechster!),
    };

/// Art, Kennung, Anlass und Tag statt eines Listenplatzes: Kommt ein Termin
/// dazu, bleiben die Namen der anderen.
String _terminname(Termin t) {
  final e = t.eintrag;
  return [
    e.art?.name ?? e.quelle.name,
    e.kennung ?? '',
    e.anlass ?? '',
    _tagOderZeit(t.datum),
  ].join(' | ');
}

Map<String, Object?> _termin(Termin t) => {
      'Quelle': t.eintrag.quelle,
      'Bereich': t.eintrag.bereich,
      'Steuerjahr': t.eintrag.steuerjahr,
      'eigener Termin': t.eintrag.eigenerTerminId,
      'Toleranz in Tagen': t.eintrag.toleranzTage,
      'Tage': t.tage,
      'Dringlichkeit': t.dringlichkeit,
    };

/// Nur, welche Termine in der Liste stehen und in wie vielen Tagen; ihre übrigen
/// Felder stehen schon bei den Rohterminen.
Map<String, Object?> _tageJeTermin(Terminliste l) =>
    _eindeutig([for (final t in l.termine) (_terminname(t), t.tage)]);

/// Je Zeitpunkt, was dann erinnert wird und wie viele Tage vorher.
Map<String, Object?> _erinnerungen(List<Erinnerung> plan) => _eindeutig([
      for (final e in plan)
        (
          _tagOderZeit(e.zeitpunkt),
          {
            'Nummer': e.id,
            'Termine': _eindeutig([
              for (final p in e.posten) (_terminname(p.termin), {'Tage vorher': p.tage}),
            ]),
          },
        ),
    ]);

// ---- Parameter ----

/// Je Schlüssel die Werte nach dem Jahr, ab dem sie gelten.
Future<Map<String, Object?>> _parameter(AppDatenbank db) async {
  final zeilen = await (db.select(db.parameterwerte)
        ..orderBy([
          (p) => OrderingTerm(expression: p.schluessel),
          (p) => OrderingTerm(expression: p.gueltigAbJahr),
        ]))
      .get();
  final werte = <String, Map<String, Object?>>{};
  for (final z in zeilen) {
    (werte[z.schluessel] ??= {})['${z.gueltigAbJahr}'] = z.wert;
  }
  return werte;
}

/// Einträge nach ihrer Nummer, die kleinste zuerst.
Map<String, Object?> _nachNummer(List<(int, Object?)> eintraege) => {
      for (final (nummer, felder) in eintraege.toList()..sort((a, b) => a.$1.compareTo(b.$1)))
        '$nummer': felder,
    };

/// Einträge mit eigenem Namen in der gegebenen Reihenfolge. Zwei gleiche Namen
/// verdeckten einander, deshalb sind sie ein Fehler.
Map<String, Object?> _eindeutig(List<(String, Object?)> eintraege) {
  final felder = {for (final (name, wert) in eintraege) name: wert};
  if (felder.length != eintraege.length) {
    throw StateError('Doppelte Namen: ${[for (final (name, _) in eintraege) name].join('; ')}');
  }
  return felder;
}

/// Belege ohne Nummer in einer Reihenfolge, die nicht davon abhängt, wie der
/// Anbieter sie sammelt.
List<Steuerbeleg> _belegfolge(List<Steuerbeleg> belege) {
  String rang(Steuerbeleg b) =>
      [_tagOderZeit(b.datum), b.kategorie, b.person.name, b.betrag].join(' | ');
  return belege..sort((a, b) => rang(a).compareTo(rang(b)));
}
