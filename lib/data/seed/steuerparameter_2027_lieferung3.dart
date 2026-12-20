// Von Hand gepflegt, ausgeliefert als Lieferung 3: Werte ab 2027, die seit der
// vorigen Lieferung feststehen. Die Zahlen und Hinweise sind dieselben wie dort –
// die Werte gelten nur nicht mehr als vorläufig. Die Lieferung führt, was
// verkündet, beschlossen (Bundestag und Bundesrat sind durch, auch wenn die
// Verkündung noch aussteht) oder unverändert geltendes Recht ist; was noch nicht
// beschlossen ist, bleibt vorläufig. Danach bleibt jede Zeile, wie sie ist; wer
// später noch etwas berichtigt, liefert es als weitere Lieferung.
// Über jedem Wert steht seine Rechtsgrundlage und Quelle.

import 'parameter_seed.dart';

/// Steuer- und Sozialparameter ab 2027, die seit der vorigen Lieferung
/// feststehen (Lieferung 3).
const steuerparameter2027Lieferung3 = <GelieferterWert>[
  // § 10 Abs. 3 Satz 1 EStG i. V. m. § 5 Abs. 1 Nr. 2 SVRechGrV 2027 (BGBl. 2026 I Nr. 387) und
  // der Bekanntmachung der Beitragssätze 2027 (BGBl. 2026 I Nr. 375): 130 800 € × 24,7 %
  // = 32 307,60 €, aufgerundet auf volle Euro. Beide verkündet;
  // https://www.recht.bund.de/bgbl/1/2026/387/regelungstext.pdf?__blob=publicationFile&v=1 ;
  // https://www.recht.bund.de/bgbl/1/2026/375/VO.html ;
  // https://www.gesetze-im-internet.de/rvbeitrsbek_2027/BJNR1770A0026.html ;
  // https://www.gesetze-im-internet.de/estg/__10.html (Stand 19.12.2026)
  GelieferterWert('P_AVHoechst', 32308.0, '2027 – bitte jährlich prüfen'),
  // § 17 Nr. 3 WoGG, geltendes Recht unverändert: Der Gesetzesbeschluss zum Wohngeld
  // (BR-Drs. 738/26) ersetzt in § 17 nur Nr. 1;
  // https://www.gesetze-im-internet.de/wogg/__17.html ;
  // https://dserver.bundestag.de/btd/21/096/2109694.pdf ;
  // https://dserver.bundestag.de/brd/2026/0738-26.pdf ;
  // https://dserver.bundestag.de/brd/2026/0738-26B.pdf (Stand 19.12.2026)
  GelieferterWert('P_FBAlleinerz', 1320.0, '§ 17 Nr. 3 WoGG'),
  // § 55 Abs. 1 Satz 1 und Abs. 3 Satz 1 SGB XI i. d. F. Art. 1 Nr. 47 Pflegeneuordnungsgesetz
  // (BR-Drs. 727/26): 3,6 % + 0,9 Punkte für Kinderlose = 4,5 %, in Kraft am 01.01.2027.
  // Beschlossen (Bundestag am 11.12.2026, Bundesrat am 18.12.2026); im Bundesgesetzblatt am
  // 19.12.2026 noch nicht verkündet;
  // https://www.bundesrat.de/SharedDocs/drucksachen/2026/0701-0800/
  // 727-26.pdf?__blob=publicationFile&v=1 ;
  // https://www.bundesrat.de/SharedDocs/beratungsvorgaenge/2026/0701-0800/0727-26.html
  // (Stand 19.12.2026)
  GelieferterWert('P_PVKinderlos', 0.045, ''),
  // § 134 Abs. 1 SGB XII i. d. F. Art. 10 Nr. 6 Haushaltsbegleitgesetz 2027 (BR-Drs. 688/26)
  // i. V. m. der Anlage zu § 28 SGB XII: Die Regelbedarfsstufe 2 vom 31.12.2026 (506 €) gilt
  // 2027 weiter; § 20 SGB II übernimmt sie. Die Änderung tritt am Tag nach der Verkündung in
  // Kraft. Beschlossen (Bundestag am 27.11.2026, Bundesrat am 18.12.2026); im
  // Bundesgesetzblatt am 19.12.2026 noch nicht verkündet;
  // https://dserver.bundestag.de/btd/21/094/2109408.pdf ;
  // https://dserver.bundestag.de/brd/2026/0688-26.pdf ;
  // https://www.gesetze-im-internet.de/sgb_12/anlage.html ;
  // https://www.bundesrat.de/DE/plenum/bundesrat-kompakt/26/1071/01b.html (Stand 19.12.2026)
  GelieferterWert('P_RBPaar', 506.0, '2027 – bitte prüfen'),
  // § 134 Abs. 1 SGB XII i. d. F. Art. 10 Nr. 6 Haushaltsbegleitgesetz 2027 (BR-Drs. 688/26)
  // i. V. m. der Anlage zu § 28 SGB XII: Die Regelbedarfsstufe 1 vom 31.12.2026 (563 €) gilt
  // 2027 weiter; § 20 SGB II übernimmt sie. Die Änderung tritt am Tag nach der Verkündung in
  // Kraft. Beschlossen (Bundestag am 27.11.2026, Bundesrat am 18.12.2026); im
  // Bundesgesetzblatt am 19.12.2026 noch nicht verkündet;
  // https://dserver.bundestag.de/btd/21/094/2109408.pdf ;
  // https://dserver.bundestag.de/brd/2026/0688-26.pdf ;
  // https://www.gesetze-im-internet.de/sgb_12/anlage.html ;
  // https://www.bundesrat.de/DE/plenum/bundesrat-kompakt/26/1071/01b.html (Stand 19.12.2026)
  GelieferterWert('P_RBSingle', 563.0, '2027 – bitte prüfen'),
  // § 19 Abs. 1 WoGG, geltendes Recht unverändert: Der Gesetzesbeschluss zum Wohngeld
  // (BR-Drs. 738/26) ändert in § 19 nur Abs. 3 und 4, Anlage 2 bleibt;
  // https://www.gesetze-im-internet.de/wogg/__19.html ;
  // https://dserver.bundestag.de/btd/21/096/2109694.pdf (Stand 19.12.2026)
  GelieferterWert('P_WoGFaktor', 1.15, '§ 19 WoGG'),
  // § 12 Abs. 6 WoGG, geltendes Recht unverändert: Der Gesetzesbeschluss zum Wohngeld
  // (BR-Drs. 738/26) lässt Abs. 6 unberührt (3,60 € + 24 € je weiteres Mitglied);
  // https://www.gesetze-im-internet.de/wogg/__12.html ;
  // https://dserver.bundestag.de/btd/21/096/2109694.pdf (Stand 19.12.2026)
  GelieferterWert('P_WoGHeizMehr', 27.6, '§ 12 Abs. 6 WoGG'),
  // § 12 Abs. 1 WoGG mit Anlage 1 i. d. F. Art. 1 Nr. 8 und Nr. 26 des Gesetzesbeschlusses zum
  // Wohngeld (BR-Drs. 738/26): Der Betrag bleibt 4,80 € je weiteres Mitglied, steht ab 2027
  // aber in Anlage 1 statt in § 12 Abs. 7. Beschlossen (Bundestag am 11.12.2026, Bundesrat am
  // 18.12.2026); im Bundesgesetzblatt am 19.12.2026 noch nicht verkündet;
  // https://dserver.bundestag.de/btd/21/096/2109694.pdf ;
  // https://dserver.bundestag.de/brd/2026/0738-26.pdf ;
  // https://dserver.bundestag.de/brd/2026/0738-26B.pdf ;
  // https://www.gesetze-im-internet.de/wogg/__12.html (Stand 19.12.2026)
  GelieferterWert('P_WoGKlimaMehr', 4.8, '§ 12 Abs. 7 WoGG'),
  // § 21 Abs. 1 Nr. 1 WoGG i. d. F. Art. 1 Nr. 12 des Gesetzesbeschlusses zum Wohngeld
  // (BR-Drs. 738/26): kein Wohngeld, wenn es weniger als 15 € monatlich betrüge (bisher 10 €).
  // Beschlossen (Bundestag am 11.12.2026, Bundesrat am 18.12.2026); im Bundesgesetzblatt am
  // 19.12.2026 noch nicht verkündet;
  // https://dserver.bundestag.de/btd/21/096/2109694.pdf ;
  // https://dserver.bundestag.de/brd/2026/0738-26.pdf ;
  // https://dserver.bundestag.de/brd/2026/0738-26B.pdf ;
  // https://www.gesetze-im-internet.de/wogg/__21.html (Stand 19.12.2026)
  GelieferterWert('P_WoGMin', 15.0, '§ 21 WoGG'),
];
