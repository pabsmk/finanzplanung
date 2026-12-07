// Von Hand gepflegt, ausgeliefert als Lieferung 2. Danach bleibt jede Zeile,
// wie sie ist – Berichtigungen kommen als neue Lieferung. Über jedem Wert steht
// seine Rechtsgrundlage und Quelle.

import 'parameter_seed.dart';

/// Steuer- und Sozialparameter, gültig ab 2027 (Lieferung 2).
const steuerparameter2027 = <GelieferterWert>[
  // § 32a Abs. 1 Nr. 2 EStG i. d. F. Art. 1 Nr. 4 RegE ESt-ReformG 2027;
  // https://dserver.bundestag.de/btd/21/082/2108235.pdf (28.09.2026)
  GelieferterWert('P_A2', 952.24, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 3 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_A3', 170.74, '', vorlaeufig: true),
  // § 9a Satz 1 Nr. 1 Buchst. a EStG (Art. 1 Nr. 2 RegE);
  // https://dserver.bundestag.de/btd/21/082/2108235.pdf (28.09.2026)
  GelieferterWert('P_ANPausch', 1430.0, '§ 9a EStG', vorlaeufig: true),
  // § 10 Abs. 3 Satz 1 EStG i. V. m. SV-Rechengrößenverordnung 2027;
  // https://www.bundesregierung.de/breg-de/aktuelles/beitragsbemessungsgrenzen-2027-2454638 ;
  // https://www.bundesregierung.de/breg-de/aktuelles/rentenversicherungsbericht-2026-2461526
  // (20.11.2026 / 18.11.2026)
  GelieferterWert('P_AVHoechst', 32308.0, '2027 – bitte jährlich prüfen', vorlaeufig: true),
  // § 32d Abs. 1 Satz 1 EStG; https://www.gesetze-im-internet.de/estg/__32d.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_Abgelt', 0.25, '§ 32d EStG'),
  // § 3 Nr. 21 EStG; https://www.gesetze-im-internet.de/estg/__3.html (abgerufen 06.12.2026)
  GelieferterWert('P_Aktivrente', 24000.0, 'ab 2026, ab Regelaltersgrenze'),
  // § 32a Abs. 1 Nr. 2 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_B2', 1400.0, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 3 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_B3', 2397.0, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 3 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_C3', 993.86, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 4 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_D4', 11241.73, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 5 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_D5', 18741.7, '', vorlaeufig: true),
  // § 24b Abs. 2 EStG; https://www.gesetze-im-internet.de/estg/__24b.html (abgerufen 06.12.2026)
  GelieferterWert('P_EntlAllein', 4260.0, '+240 € je weiteres Kind'),
  // § 17 Nr. 3 WoGG; https://www.gesetze-im-internet.de/wogg/__17.html ;
  // https://dserver.bundestag.de/btd/21/082/2108284.pdf (30.09.2026). Vorläufig, weil der
  // Bundesrat im laufenden Verfahren 1 920 € fordert (BR-Drs. 474/26(B)); Stand 07.12.2026.
  GelieferterWert('P_FBAlleinerz', 1320.0, '§ 17 Nr. 3 WoGG', vorlaeufig: true),
  // § 17 Nr. 1 WoGG; https://www.gesetze-im-internet.de/wogg/__17.html ;
  // https://dserver.bundestag.de/btd/21/082/2108284.pdf (30.09.2026)
  GelieferterWert('P_FBSchwerb', 1800.0, '§ 17 Nr. 1 WoGG'),
  // § 32a Abs. 1 Nr. 1 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_GFB', 12564.0, '§ 32a EStG 2027', vorlaeufig: true),
  // § 35a Abs. 2 EStG; https://www.gesetze-im-internet.de/estg/__35a.html (abgerufen 06.12.2026)
  GelieferterWert('P_HHMax', 4000.0, ''),
  // § 35a Abs. 2 EStG; https://www.gesetze-im-internet.de/estg/__35a.html (abgerufen 06.12.2026)
  GelieferterWert('P_HHQuote', 0.2, '§ 35a EStG'),
  // § 4 Abs. 5 Satz 1 Nr. 6c EStG; https://www.gesetze-im-internet.de/estg/__4.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_HOMax', 1260.0, '210 Tage'),
  // § 4 Abs. 5 Satz 1 Nr. 6c EStG; https://www.gesetze-im-internet.de/estg/__4.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_HOTag', 6.0, '§ 4 Abs. 5 Nr. 6c EStG'),
  // § 35a Abs. 3 Satz 1 EStG (Art. 1 Nr. 5 RegE);
  // https://dserver.bundestag.de/btd/21/082/2108235.pdf (28.09.2026)
  GelieferterWert('P_HWMax', 900.0, '', vorlaeufig: true),
  // § 35a Abs. 3 Satz 1 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_HWQuote', 0.15, 'nur Arbeitskosten', vorlaeufig: true),
  // § 10 Abs. 1 Nr. 5 EStG; https://www.gesetze-im-internet.de/estg/__10.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_KBMax', 4800.0, 'ab 2025'),
  // § 10 Abs. 1 Nr. 5 EStG; https://www.gesetze-im-internet.de/estg/__10.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_KBQuote', 0.8, 'ab 2025'),
  // § 241 SGB V; https://www.gesetze-im-internet.de/sgb_5/__241.html (abgerufen 06.12.2026)
  GelieferterWert('P_KV', 0.146, 'Rentner tragen Hälfte'),
  // § 242a Abs. 2 SGB V;
  // https://www.bundesgesundheitsministerium.de/presse/pressemitteilungen/
  // zusatzbeitragssatz-gkv-2027-festgelegt
  // (30.10.2026)
  GelieferterWert('P_KVZusatz', 0.029, 'eigene Kasse prüfen'),
  // § 66 Abs. 1 EStG, § 6 Abs. 1 BKGG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_KiG', 267.0, 'ab 2027', vorlaeufig: true),
  // Kirchensteuergesetze der Länder
  GelieferterWert('P_KiSt', 0.09, 'BY/BW: 8 %'),
  // § 6a Abs. 6 BKGG; https://www.gesetze-im-internet.de/bkgg_1996/__6a.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_KiZAnr', 0.45, 'Einkommen über Elternbedarf'),
  // § 6a Abs. 2 BKGG; https://www.gesetze-im-internet.de/bkgg_1996/__6a.html ;
  // https://www.bundestag.de/presse/hib/kurzmeldungen-1233462 (16.11.2026)
  GelieferterWert('P_KiZMax', 297.0, '§ 6a BKGG, 2027', vorlaeufig: true),
  // § 6a Abs. 1 Nr. 2 BKGG; https://www.gesetze-im-internet.de/bkgg_1996/__6a.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_KiZMinAllein', 600.0, 'brutto/Monat'),
  // § 6a Abs. 1 Nr. 2 BKGG; https://www.gesetze-im-internet.de/bkgg_1996/__6a.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_KiZMinPaar', 900.0, 'brutto/Monat'),
  // § 9 Abs. 1 Satz 3 Nr. 4 EStG; https://www.gesetze-im-internet.de/estg/__9.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_Km', 0.38, 'ab 2026 ab dem 1. km'),
  // § 55 Abs. 1 SGB XI; https://dserver.bundestag.de/btd/21/088/2108869.pdf (02.11.2026)
  GelieferterWert('P_PV', 0.036, 'Rentner tragen voll'),
  // § 55 Abs. 3 SGB XI i. d. F. RegE Pflegeneuordnungsgesetz;
  // https://dserver.bundestag.de/btd/21/088/2108869.pdf (02.11.2026)
  GelieferterWert('P_PVKinderlos', 0.045, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 4 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_R4', 0.42, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 5 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_R5', 0.45, '', vorlaeufig: true),
  // § 28 SGB XII / § 20 SGB II i. V. m. Haushaltsbegleitgesetz 2027;
  // https://www.bundestag.de/presse/hib/kurzmeldungen-1233462 (16.11.2026)
  GelieferterWert('P_RBPaar', 506.0, '2027 – bitte prüfen', vorlaeufig: true),
  // § 28 SGB XII / § 20 SGB II i. V. m. Haushaltsbegleitgesetz 2027;
  // https://www.bundestag.de/presse/hib/kurzmeldungen-1233462 (16.11.2026)
  GelieferterWert('P_RBSingle', 563.0, '2027 – bitte prüfen', vorlaeufig: true),
  // § 84 EStG (Bestandsverträge); Altersvorsorgereformgesetz;
  // https://www.bundesfinanzministerium.de/Content/DE/FAQ/reform-der-privaten-altersvorsorge.html
  // ; https://www.gesetze-im-internet.de/estg/__84.html (25.11.2026)
  GelieferterWert('P_RiesterGrund', 175.0, '§ 84 EStG'),
  // § 85 EStG; Altersvorsorgereformgesetz;
  // https://www.bundesfinanzministerium.de/Content/DE/FAQ/reform-der-privaten-altersvorsorge.html
  // (25.11.2026)
  GelieferterWert('P_RiesterKind', 300.0, '§ 85 EStG'),
  // § 10c EStG; https://www.gesetze-im-internet.de/estg/__10c.html (abgerufen 06.12.2026)
  GelieferterWert('P_SAPausch', 36.0, '§ 10c EStG'),
  // § 10 Abs. 1 Nr. 9 EStG; https://www.gesetze-im-internet.de/estg/__10.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_SchulMax', 5000.0, ''),
  // § 10 Abs. 1 Nr. 9 EStG; https://www.gesetze-im-internet.de/estg/__10.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_SchulQuote', 0.3, '§ 10 Abs. 1 Nr. 9'),
  // § 3 Abs. 3 Satz 1 Nr. 2 SolzG 1995; https://www.gesetze-im-internet.de/solzg_1995/__3.html
  // (abgerufen 06.12.2026)
  GelieferterWert('P_SoliFG', 20350.0, 'Zusammenveranlagung × 2'),
  // § 4 Satz 2 SolzG 1995; https://www.gesetze-im-internet.de/solzg_1995/__4.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_SoliMild', 0.119, ''),
  // § 4 Satz 1 SolzG 1995; https://www.gesetze-im-internet.de/solzg_1995/__4.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_SoliSatz', 0.055, ''),
  // § 10 Abs. 4 Satz 2 EStG; https://www.gesetze-im-internet.de/estg/__10.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_SonstVors', 1900.0, '§ 10 Abs. 4 EStG'),
  // § 20 Abs. 9 EStG; https://www.gesetze-im-internet.de/estg/__20.html (abgerufen 06.12.2026)
  GelieferterWert('P_SparerPB', 1000.0, '§ 20 Abs. 9 EStG'),
  // § 13 Abs. 2 5. VermBG; https://www.gesetze-im-internet.de/vermbg_5/__13.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_VLBau', 0.09, ''),
  // § 13 Abs. 2 5. VermBG; https://www.gesetze-im-internet.de/vermbg_5/__13.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_VLFonds', 0.2, ''),
  // § 13 Abs. 1 5. VermBG; https://www.gesetze-im-internet.de/vermbg_5/__13.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_VLGrenze', 40000.0, 'Zusammenveranlagung × 2'),
  // § 13 Abs. 2 5. VermBG; https://www.gesetze-im-internet.de/vermbg_5/__13.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_VLMax', 470.0, '5. VermBG'),
  // § 9a Satz 1 Nr. 3 EStG; https://www.gesetze-im-internet.de/estg/__9a.html (abgerufen
  // 06.12.2026)
  GelieferterWert('P_WKRente', 102.0, '§ 9a Nr. 3 EStG'),
  // § 16 Abs. 1 WoGG; https://www.gesetze-im-internet.de/wogg/__16.html (abgerufen 06.12.2026)
  GelieferterWert('P_WoGAbzug', 0.1, '§ 16 WoGG (Steuer, KV/PV, RV)'),
  // § 13 WoGV; https://www.gesetze-im-internet.de/wogv/__13.html (abgerufen 06.12.2026)
  GelieferterWert('P_WoGBewirt', 36.0, '§ 13 WoGV (Instandhaltung + Betriebskosten)'),
  // § 19 Abs. 1 WoGG; https://www.gesetze-im-internet.de/wogg/__19.html ;
  // https://www.haufe.de/immobilien/wirtschaft-politik/
  // wohngeld-bundesregierung-denkt-ueber-erhoehungen-nach_84342_417752.html
  // (13.11.2026). Vorläufig, weil der RegE 21/8284 die Wohngeldformel ändert
  // (https://www.bundestag.de/dokumente/textarchiv/2026/kw41-de-wohngeldgesetz-1217564);
  // Stand 07.12.2026.
  GelieferterWert('P_WoGFaktor', 1.15, '§ 19 WoGG', vorlaeufig: true),
  // § 12 Abs. 6 WoGG (geltend); RegE 21/8284 Art. 1 Nr. 8 d;
  // https://www.gesetze-im-internet.de/wogg/__12.html ;
  // https://dserver.bundestag.de/btd/21/082/2108284.pdf ;
  // https://www.haufe.de/immobilien/wirtschaft-politik/
  // wohngeld-bundesregierung-denkt-ueber-erhoehungen-nach_84342_417752.html
  // (13.11.2026)
  GelieferterWert('P_WoGHeizMehr', 27.6, '§ 12 Abs. 6 WoGG', vorlaeufig: true),
  // § 12 Abs. 7 WoGG (RegE: Anlage 1); https://www.gesetze-im-internet.de/wogg/__12.html ;
  // https://dserver.bundestag.de/btd/21/082/2108284.pdf (30.09.2026). Vorläufig, weil der
  // RegE 21/8284 § 12 ändert und die Komponente in Anlage 1 aufgehen kann; Stand 07.12.2026.
  GelieferterWert('P_WoGKlimaMehr', 4.8, '§ 12 Abs. 7 WoGG', vorlaeufig: true),
  // § 21 Abs. 1 Nr. 1 WoGG (Art. 1 Nr. 12 RegE);
  // https://dserver.bundestag.de/btd/21/082/2108284.pdf (30.09.2026)
  GelieferterWert('P_WoGMin', 15.0, '§ 21 WoGG', vorlaeufig: true),
  // § 2a WoPG; https://www.gesetze-im-internet.de/wopg/__2a.html (abgerufen 06.12.2026)
  GelieferterWert('P_WoPGrenze', 35000.0, 'Zusammenveranlagung × 2'),
  // § 3 Abs. 2 WoPG; https://www.gesetze-im-internet.de/wopg/__3.html (abgerufen 06.12.2026)
  GelieferterWert('P_WoPMax', 700.0, 'WoPG'),
  // § 3 Abs. 1 WoPG; https://www.gesetze-im-internet.de/wopg/__3.html (abgerufen 06.12.2026)
  GelieferterWert('P_WoPSatz', 0.1, ''),
  // § 32a Abs. 1 Nr. 2 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_Z2', 17799.0, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 3 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_Z3', 70600.0, '', vorlaeufig: true),
  // § 32a Abs. 1 Nr. 4 EStG (RegE); https://dserver.bundestag.de/btd/21/082/2108235.pdf
  // (28.09.2026)
  GelieferterWert('P_Z4', 249999.0, '', vorlaeufig: true),
  // § 33 Abs. 3 EStG; https://www.gesetze-im-internet.de/estg/__33.html (abgerufen 06.12.2026)
  GelieferterWert('P_ZB1', 15340.0, '§ 33 Abs. 3 EStG'),
  // § 33 Abs. 3 EStG; https://www.gesetze-im-internet.de/estg/__33.html (abgerufen 06.12.2026)
  GelieferterWert('P_ZB2', 51130.0, ''),
];
