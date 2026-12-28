import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../domain/konten/konten.dart' show bestandskontoName, kontoartGirokonto;
import '../../domain/parameter/parametersatz.dart';
import '../parameterlieferung_einspielen.dart';
import '../seed/listen.dart' as listen;
import '../seed/parameterlieferungen.dart';
import '../seed/steuerparameter_2026.dart';
import '../seed/stichworte.dart';
import '../seed/versicherungen.dart';
import 'umstellungsbericht.dart';

part 'datenbank.g.dart';

/// Speichert Kalendertage als Text `JJJJ-MM-TT` und liest sie als
/// `DateTime.utc` – ohne Uhrzeit und unabhängig von der Zeitzone.
class DatumConverter extends TypeConverter<DateTime, String> {
  const DatumConverter();

  @override
  DateTime fromSql(String fromDb) {
    final teile = fromDb.split('-');
    return DateTime.utc(int.parse(teile[0]), int.parse(teile[1]), int.parse(teile[2]));
  }

  @override
  String toSql(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

// Die Tabellen entsprechen den Excel-Tabellen der Finanzmappe (Blatt
// „Datenmodell“ der Spezifikation). Gespeichert werden nur Eingabespalten;
// berechnete Spalten ermittelt die Fachlogik unter lib/domain.

/// tblEinnahmen – wiederkehrende Einnahmen.
@DataClassName('EinnahmeZeile')
class Einnahmen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bezeichnung => text()();
  TextColumn get kategorie => text()();
  RealColumn get betrag => real()();
  TextColumn get intervall => text()();
  TextColumn get beginn => text().map(const DatumConverter()).nullable()();
  TextColumn get ende => text().map(const DatumConverter()).nullable()();
  TextColumn get notiz => text().withDefault(const Constant(''))();
}

/// tblAusgaben – wiederkehrende Ausgaben.
@DataClassName('AusgabeZeile')
class Ausgaben extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bezeichnung => text()();
  TextColumn get kategorie => text()();

  /// „Fix“ oder „Variabel“.
  TextColumn get art => text()();
  RealColumn get betrag => real()();
  TextColumn get intervall => text()();
  TextColumn get beginn => text().map(const DatumConverter()).nullable()();
  TextColumn get ende => text().map(const DatumConverter()).nullable()();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalte ab hier kam mit Stand 20 dazu; in alten Zeilen steht sie leer.

  /// Konto, auf das die Ausgabe spart; `NULL` heißt „kein Zielkonto“.
  IntColumn get zielkontoId => integer().nullable()();

  // Die Spalte ab hier kam mit Stand 23 dazu; in alten Zeilen steht sie leer.

  /// Wohnung in [Objekte], ohne `references`; `NULL` heißt „keiner
  /// zugeordnet“. Nur Anzeige.
  IntColumn get objektId => integer().nullable()();
}

/// tblVertraege – Verträge mit Laufzeit und Kündigungsfrist.
@DataClassName('VertragZeile')
class Vertraege extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get anbieter => text().withDefault(const Constant(''))();
  TextColumn get kategorie => text()();
  TextColumn get vertragsnummer => text().withDefault(const Constant(''))();
  RealColumn get betrag => real()();
  TextColumn get intervall => text()();

  /// „Aktiv“ oder „Gekündigt“.
  TextColumn get status => text().withDefault(const Constant('Aktiv'))();
  TextColumn get beginn => text().map(const DatumConverter()).nullable()();
  IntColumn get mindestlaufzeitMonate => integer().withDefault(const Constant(0))();
  IntColumn get verlaengerungMonate => integer().withDefault(const Constant(0))();
  IntColumn get kuendigungsfristMonate => integer().withDefault(const Constant(0))();

  // Die Spalten ab hier kamen mit Stand 18 dazu. `NULL` heißt „nicht
  // angegeben“, beim Kennzeichen „nein“, bei der Notiz „leer“.

  /// Letzter Tag, an dem der Vertrag läuft; unabhängig vom Status.
  TextColumn get endetAm => text().map(const DatumConverter()).nullable()();

  /// Freitext zum Vertrag.
  TextColumn get notiz => text().nullable()();

  /// Nach der Mindestlaufzeit jederzeit kündbar.
  BoolColumn get jederzeitKuendbar => boolean().nullable()();

  /// Kündbares Ende, für das die Kündigungsfrist geprüft ist: Der Vertrag läuft
  /// darüber hinaus weiter oder endet dort, weil er sich nicht verlängert.
  TextColumn get fristGeprueftBis => text().map(const DatumConverter()).nullable()();

  /// Kündigungsfrist in Tagen (Wochen werden als Tage × 7 gespeichert). Ist
  /// sie gesetzt, zählt sie statt [kuendigungsfristMonate]; die Monate bleiben
  /// gespeichert.
  IntColumn get kuendigungsfristTage => integer().nullable()();

  /// Erster Tag des Vertragsjahrs, ab dem Mindestlaufzeit und Verlängerung
  /// zählen, wenn das nicht der Beginn ist.
  TextColumn get laufzeitAb => text().map(const DatumConverter()).nullable()();

  /// Erlaubte Abweichung des gezahlten Betrags in Euro; „Betrag weicht ab“
  /// erst darüber. Ohne Angabe gilt die feste Schwelle des Zahlungschecks.
  RealColumn get betragstoleranz => real().nullable()();

  // Die Spalte ab hier kam mit Stand 20 dazu; in alten Zeilen steht sie leer.

  /// Konto, auf das der Vertrag einzahlt; `NULL` heißt „kein Zielkonto“.
  IntColumn get zielkontoId => integer().nullable()();

  // Die Spalte ab hier kam mit Stand 23 dazu; in alten Zeilen steht sie leer.

  /// Wohnung in [Objekte], ohne `references`; `NULL` heißt „keiner
  /// zugeordnet“. Nur Anzeige.
  IntColumn get objektId => integer().nullable()();
}

/// Betragsverlauf einer Einnahme: der Betrag je Zahlung ab einem Monatsersten.
/// Bis zur ersten Zeile gilt [Einnahmen.betrag].
@DataClassName('EinnahmenstandZeile')
class Einnahmenstaende extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get einnahmeId => integer().references(Einnahmen, #id)();

  /// Monatserster, ab dem [betrag] gilt.
  TextColumn get gueltigAb => text().map(const DatumConverter())();

  /// Betrag je Zahlung im Intervall der Einnahme.
  RealColumn get betrag => real()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {einnahmeId, gueltigAb},
      ];
}

/// Betragsverlauf einer Ausgabe; wie [Einnahmenstaende].
@DataClassName('AusgabenstandZeile')
class Ausgabenstaende extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get ausgabeId => integer().references(Ausgaben, #id)();
  TextColumn get gueltigAb => text().map(const DatumConverter())();
  RealColumn get betrag => real()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {ausgabeId, gueltigAb},
      ];
}

/// Beitragsverlauf eines Vertrags: der Beitrag je Zahlung ab einem
/// Monatsersten. Bis zur ersten Zeile gilt [Vertraege.betrag].
@DataClassName('BeitragsaenderungZeile')
class Beitragsaenderungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get vertragId => integer().references(Vertraege, #id)();
  TextColumn get gueltigAb => text().map(const DatumConverter())();
  RealColumn get betrag => real()();

  /// Der Anbieter hat erhöht – nur dann gibt es den Termin
  /// „Sonderkündigung prüfen“.
  BoolColumn get erhoehungDurchAnbieter => boolean().withDefault(const Constant(false))();

  @override
  List<Set<Column>> get uniqueKeys => [
        {vertragId, gueltigAb},
      ];
}

/// tblKredite – Ratenkredite.
@DataClassName('KreditZeile')
class Kredite extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get bank => text().withDefault(const Constant(''))();
  RealColumn get kreditsumme => real()();

  /// Sollzins pro Jahr als Anteil (0.049 = 4,9 %).
  RealColumn get zinssatz => real()();
  IntColumn get laufzeitMonate => integer()();
  TextColumn get ersteRate => text().map(const DatumConverter())();
  TextColumn get erfasstAb => text().map(const DatumConverter()).nullable()();

  /// Anteil von Person 1 an der Rate (0..1); Person 2 trägt den Rest.
  RealColumn get anteilPerson1 => real().withDefault(const Constant(1))();
  TextColumn get verwendung => text().withDefault(const Constant('Konsum'))();
}

/// tblZahlungen – tatsächliche Zahlungen auf Verträge und Kredite.
@DataClassName('ZahlungZeile')
class Zahlungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get datum => text().map(const DatumConverter())();

  /// „Kreditrate“, „Sondertilgung“ oder „Vertragszahlung“.
  TextColumn get zahlungsart => text()();

  /// Name des Vertrags bzw. Kredits.
  TextColumn get zuordnung => text()();
  RealColumn get betrag => real()();
  TextColumn get notiz => text().withDefault(const Constant(''))();
  TextColumn get gezahltVon => text().withDefault(const Constant('Gemeinsam'))();

  // Die Spalten ab hier kamen mit Stand 20 dazu; in alten Zeilen stehen sie
  // leer.

  /// Konto der Zahlung; `NULL` heißt „das Konto aus der Umstellung“.
  IntColumn get kontoId => integer().nullable()();

  /// Eingang aufs Konto; nur `true` ist ein Eingang, `NULL` und `false` ein
  /// Abgang.
  BoolColumn get zufluss => boolean().nullable()();
}

/// tblBuchungen – Haushaltsbuch.
@DataClassName('BuchungZeile')
class Buchungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get datum => text().map(const DatumConverter())();
  TextColumn get beschreibung => text()();
  TextColumn get kategorie => text()();

  /// Einer der Texte aus `bekannteBuchungstypen`
  /// (lib/data/buchungen_repository.dart); ein anderer Text zählt als Ausgabe.
  TextColumn get typ => text()();
  RealColumn get betrag => real()();

  // Die Spalten ab hier kamen mit Stand 20 dazu; in alten Zeilen stehen sie
  // leer.

  /// Konto der Buchung; `NULL` heißt „das Konto aus der Umstellung“.
  IntColumn get kontoId => integer().nullable()();

  /// Geführtes Konto auf der anderen Seite; `NULL` heißt „kein geführtes
  /// Gegenkonto“.
  IntColumn get gegenkontoId => integer().nullable()();

  /// Typ vor dem Umstellen zur Umbuchung; `NULL` heißt „nie umgestellt“.
  TextColumn get vorherTyp => text().nullable()();

  /// Kategorie vor dem Umstellen zur Umbuchung; `NULL` heißt „nie umgestellt“.
  TextColumn get vorherKategorie => text().nullable()();
}

/// tblTermine – eigene Termine und Fristen.
@DataClassName('TerminZeile')
class Termine extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get datum => text().map(const DatumConverter())();
  TextColumn get termin => text()();
  TextColumn get bereich => text().withDefault(const Constant('Sonstiges'))();

  // Die Spalten ab hier kamen mit Stand 21 dazu; in alten Zeilen stehen sie
  // leer.

  /// Abstand der Wiederholung in ganzen Monaten, gerechnet vom [datum] aus;
  /// `NULL` heißt „einmalig“.
  IntColumn get wiederholenMonate => integer().nullable()();

  /// Letzter Tag, an dem die Reihe noch ein Vorkommen haben kann; `NULL` heißt
  /// „ohne Ende“. Ohne [wiederholenMonate] immer `NULL`.
  TextColumn get wiederholenBis => text().map(const DatumConverter()).nullable()();

  /// Freitext zum Termin; `NULL` heißt „keine Notiz“.
  TextColumn get notiz => text().nullable()();
}

/// tblAbrechnungen – einmalige Guthaben (+) und Nachzahlungen (–) im Jahresplan.
@DataClassName('AbrechnungZeile')
class Abrechnungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get faelligAm => text().map(const DatumConverter()).nullable()();
  RealColumn get betrag => real()();
  TextColumn get quelle => text().withDefault(const Constant(''))();
  BoolColumn get beruecksichtigen => boolean().withDefault(const Constant(true))();

  // Die Spalten ab hier kamen mit Stand 21 dazu; in alten Zeilen stehen sie
  // leer.

  /// Tag, an dem tatsächlich gezahlt wurde oder das Geld einging; `NULL` heißt
  /// „nicht festgehalten“.
  TextColumn get bezahltAm => text().map(const DatumConverter()).nullable()();

  /// Tatsächlicher Betrag: Guthaben +, Nachzahlung −, wie das Geld wirklich
  /// floss – die Art darf von [betrag] abweichen; `NULL` heißt „wie geplant“.
  /// Zählt nur zusammen mit [bezahltAm].
  RealColumn get istBetrag => real().nullable()();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// „nebenkosten“, „zaehler“ oder „steuer“; `NULL` heißt „von Hand
  /// angelegt“.
  TextColumn get herkunft => text().nullable()();

  /// Woraus der Posten entstand, je Herkunft; `NULL` heißt „keine“.
  TextColumn get herkunftKennung => text().nullable()();

  /// Zuletzt übernommener Betrag und Tag – daran ist eine eigene Änderung zu
  /// erkennen; `NULL` heißt „nichts übernommen“.
  RealColumn get herkunftBetrag => real().nullable()();
  TextColumn get herkunftFaelligAm => text().map(const DatumConverter()).nullable()();
}

/// Monatsbudget je Ausgabenkategorie (Blatt Budget, Spalte „Budget“).
@DataClassName('BudgetZeile')
class Budgets extends Table {
  /// Kategorie der Ausgaben oder „Kreditraten“.
  TextColumn get kategorie => text()();
  RealColumn get betrag => real()();

  @override
  Set<Column> get primaryKey => {kategorie};
}

/// Budgetverlauf einer Kategorie: das Monatsbudget ab einem Monatsersten.
/// Bis zur ersten Zeile gilt [Budgets.betrag], fehlt die Zeile: 0.
@DataClassName('BudgetstandZeile')
class Budgetstaende extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Name der Kategorie wie in [Budgets.kategorie]; ohne `references`.
  TextColumn get kategorie => text()();

  /// Monatserster, ab dem [betrag] gilt.
  TextColumn get gueltigAb => text().map(const DatumConverter())();

  /// Monatsbudget ab [gueltigAb]; 0 heißt: ab dann kein Budget.
  RealColumn get betrag => real()();

  @override
  List<Set<Column>> get uniqueKeys => [{kategorie, gueltigAb}];
}

/// tblVermoegen – Konten, Depots und Sachwerte mit ihrem aktuellen Stand.
@DataClassName('VermoegenZeile')
class Vermoegenspositionen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bezeichnung => text()();

  /// Vermögensart, z. B. „Tagesgeld“ – sie zählt als Notgroschen.
  TextColumn get art => text()();
  TextColumn get institut => text().withDefault(const Constant(''))();
  RealColumn get stand => real()();
  TextColumn get standPer => text().map(const DatumConverter()).nullable()();

  /// Kurzfristig verfügbar.
  BoolColumn get liquide => boolean().withDefault(const Constant(false))();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalte ab hier kam mit Stand 20 dazu; in alten Zeilen steht sie leer.

  /// Verknüpftes Konto; `NULL` heißt „keine Verknüpfung“.
  IntColumn get kontoId => integer().nullable()();
}

/// tblSparziele – Ziele mit Zielbetrag, Zieldatum und geplanter Monatsrate.
@DataClassName('SparzielZeile')
class Sparziele extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get prioritaet => text().withDefault(const Constant('Mittel'))();
  RealColumn get zielbetrag => real()();
  TextColumn get zieldatum => text().map(const DatumConverter()).nullable()();
  RealColumn get bereitsGespart => real().withDefault(const Constant(0))();
  RealColumn get geplanteRate => real().withDefault(const Constant(0))();
}

/// tblVermoegensverlauf – festgehaltener Stand am Ende eines Monats.
@DataClassName('VermoegensstandZeile')
class Vermoegensstaende extends Table {
  /// Letzter Tag des Monats.
  TextColumn get monat => text().map(const DatumConverter())();
  RealColumn get vermoegen => real()();
  RealColumn get schulden => real()();

  // Die drei Beträge kamen später dazu: `NULL` heißt „nicht festgehalten“ –
  // so bleiben die älteren Stände von einem Betrag 0 zu unterscheiden.

  /// Davon kurzfristig verfügbar.
  RealColumn get liquide => real().nullable()();

  /// Summe der Positionen der Art „Girokonto“.
  RealColumn get kontostand => real().nullable()();

  /// Summe „bereits gespart“ aller Sparziele.
  RealColumn get sparziele => real().nullable()();

  /// Tag, an dem die App den Stand selbst festgehalten hat – bis jemand ihn
  /// prüft und speichert. `NULL`: von Hand festgehalten oder geprüft.
  TextColumn get automatischAm => text().map(const DatumConverter()).nullable()();

  @override
  Set<Column> get primaryKey => {monat};
}

/// tblZaehler – Zähler für Strom, Wasser, Gas, Wärme … und Vorräte wie Heizöl
/// oder Pellets. Preise, Abschlag und Anbieter stehen mit ihrem Verlauf in
/// [Preisstaende].
@DataClassName('ZaehlerZeile')
class Zaehler extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  TextColumn get medium => text()();
  TextColumn get zaehlernummer => text().withDefault(const Constant(''))();

  /// Ein Vorrat hat statt eines steigenden Zählerstands einen Bestand, der
  /// sinkt und durch [Lieferungen] wieder steigt.
  BoolColumn get istVorrat => boolean().withDefault(const Constant(false))();

  /// Einheit des Zählerstands, z. B. „kWh“ oder „m³“.
  TextColumn get einheit => text().withDefault(const Constant(''))();

  /// Einheit, in der abgerechnet wird, wenn sie von der des Zählers abweicht
  /// – beim Gas „kWh“. Leer: wie [einheit].
  TextColumn get abrechnungseinheit => text().withDefault(const Constant(''))();

  /// Ob Preise je Einheit in Cent eingegeben und gezeigt werden.
  BoolColumn get preisInCent => boolean().withDefault(const Constant(false))();
  TextColumn get abrechnungsbeginn => text().map(const DatumConverter()).nullable()();
  RealColumn get standBeiBeginn => real().nullable()();

  /// Vorrat: Bestand, unter dem nachbestellt werden soll.
  RealColumn get meldebestand => real().nullable()();

  // Die Spalten ab hier kamen mit Stand 23 dazu, ohne Vorgabe und ohne
  // `references`. In alten Zeilen stehen sie leer – bis auf [objektId], die
  // die Umstellung füllt. Eine neue Spalte gehört auch in
  // [AppDatenbank.zaehlerspaltenAusStand23] oder eine Liste wie diese.

  /// Wohnung in [Objekte]. `NULL` ist ein Fehler, den „Daten prüfen“ meldet.
  IntColumn get objektId => integer().nullable()();

  /// Letzter Tag des Zählers; `NULL` heißt „läuft“.
  TextColumn get abgeschlossenAm => text().map(const DatumConverter()).nullable()();

  /// Tage zwischen zwei Ablesungen, 0 heißt „nie erinnern“; `NULL` heißt
  /// „wie in den Einstellungen“.
  IntColumn get ableseintervallTage => integer().nullable()();

  /// Ob der Anteil des Haushalts am Eigentum gilt. `NULL` heißt hier „nein“,
  /// der Zähler zählt voll – an der Abrechnung der Nebenkosten heißt es „ja“
  /// (siehe [Nebenkosteneckdaten.mitQuote]).
  BoolColumn get mitQuote => boolean().nullable()();

  /// „heizung“; `NULL` heißt „gleichmäßig über das Jahr“.
  TextColumn get verbrauchsprofil => text().nullable()();

  /// Bei „heizung“: gleichmäßig verbrauchter Teil, 0 bis 1; `NULL` heißt 0.
  RealColumn get anteilGleichmaessig => real().nullable()();

  /// Verbundener Vertrag oder verbundene Ausgabe; `NULL` heißt „nicht
  /// verbunden“. Von diesen beiden und [einnahmeId] ist höchstens eines
  /// gesetzt.
  IntColumn get vertragId => integer().nullable()();
  IntColumn get ausgabeId => integer().nullable()();

  /// „grundversorgung“ oder „sondervertrag“; `NULL` heißt „nicht angegeben“.
  TextColumn get vertragsart => text().nullable()();

  /// Weitere Geräte am selben Anschluss; `NULL` heißt „nein“.
  BoolColumn get co2WeitereGeraete => boolean().nullable()();

  /// Auch gewerblich genutzt; `NULL` heißt „nein“.
  BoolColumn get co2Gewerblich => boolean().nullable()();

  /// Verbundene Einnahme, nur bei „einspeisung“; `NULL` heißt „nicht
  /// verbunden“.
  IntColumn get einnahmeId => integer().nullable()();

  /// „einspeisung“; `NULL` heißt „Bezug“.
  TextColumn get richtung => text().nullable()();

  /// 2 oder 3; `NULL` heißt „ein Zählwerk“.
  IntColumn get anzahlZaehlwerke => integer().nullable()();

  /// Namen der Zählwerke; `NULL` heißt „Tag“, „Nacht“ und „Stufe 3“.
  TextColumn get zaehlwerkName => text().nullable()();
  TextColumn get zaehlwerk2Name => text().nullable()();
  TextColumn get zaehlwerk3Name => text().nullable()();

  /// Stand des zweiten und dritten Zählwerks bei Beginn; `NULL` heißt „nicht
  /// bekannt“.
  RealColumn get standBeiBeginn2 => real().nullable()();
  RealColumn get standBeiBeginn3 => real().nullable()();

  /// Zähler, hinter dem dieser hängt; `NULL` heißt „eigenständig“.
  IntColumn get hauptzaehlerId => integer().nullable()();

  /// „abzug“; `NULL` heißt „nur zeigen“.
  TextColumn get unterzaehlerArt => text().nullable()();

  /// Jahr der Eichung; `NULL` heißt „nicht eingetragen“.
  IntColumn get eichjahr => integer().nullable()();

  /// Letzter Tag der Eichung; `NULL` heißt „nicht eingetragen“.
  TextColumn get eichungBis => text().map(const DatumConverter()).nullable()();
}

/// tblZaehlerstaende – die Ablesungen; je Zähler und Tag höchstens eine. Bei
/// einem Vorrat ist der Stand der Bestand.
@DataClassName('ZaehlerstandZeile')
class Zaehlerstaende extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get zaehlerId => integer().references(Zaehler, #id)();
  TextColumn get datum => text().map(const DatumConverter())();
  RealColumn get stand => real()();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  /// Zählerwechsel an diesem Tag: [stand] ist der Endstand des alten, dies
  /// der Anfangsstand des neuen Zählers.
  RealColumn get neuerStand => real().nullable()();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// „selbst“, „versorger“ oder „geschaetzt“; `NULL` heißt „nicht
  /// angegeben“. Ändert keine Zahl.
  TextColumn get ablesart => text().nullable()();

  /// Zweites und drittes Zählwerk: Stand und Anfangsstand nach einem
  /// Wechsel; `NULL` heißt „nicht abgelesen“ und „nicht gewechselt“.
  RealColumn get stand2 => real().nullable()();
  RealColumn get neuerStand2 => real().nullable()();
  RealColumn get stand3 => real().nullable()();
  RealColumn get neuerStand3 => real().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {zaehlerId, datum},
      ];
}

/// Was ab einem Tag für einen Zähler gilt: Anbieter, Tarif, Abschlag und –
/// in [Preisbestandteile] – die Preise. Frühere Stände bleiben stehen; so
/// lässt sich nachlesen, wann welcher Preis galt.
@DataClassName('PreisstandZeile')
class Preisstaende extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get zaehlerId => integer().references(Zaehler, #id)();
  TextColumn get gueltigAb => text().map(const DatumConverter())();
  TextColumn get anbieter => text().withDefault(const Constant(''))();
  TextColumn get tarif => text().withDefault(const Constant(''))();
  TextColumn get preisgarantieBis => text().map(const DatumConverter()).nullable()();

  /// Betrag je Abschlag; wie viele es im Jahr sind, sagt [abschlaegeJahr].
  RealColumn get abschlagMonat => real().withDefault(const Constant(0))();

  /// Abrechnungseinheiten je Einheit des Zählers (Gas: kWh je m³).
  RealColumn get faktor => real().withDefault(const Constant(1))();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// Zahl der Abschläge im Jahr, 0 bis 12; `NULL` heißt 12, 0 „ohne
  /// Abschlag“.
  IntColumn get abschlaegeJahr => integer().nullable()();

  /// Tag, an dem der Preis mitgeteilt wurde; `NULL` heißt „nicht
  /// eingetragen“.
  TextColumn get mitgeteiltAm => text().map(const DatumConverter()).nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {zaehlerId, gueltigAb},
      ];
}

/// Die Preise eines Preisstands: Arbeitspreis, Grundpreis, Abwasser,
/// Leistungspreis …
@DataClassName('PreisbestandteilZeile')
class Preisbestandteile extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get preisstandId => integer().references(Preisstaende, #id)();

  /// Reihenfolge innerhalb des Preisstands.
  IntColumn get position => integer()();
  TextColumn get bezeichnung => text()();

  /// „einheit“, „monat“ oder „jahr“ (siehe `Preisart`).
  TextColumn get art => text()();

  /// Euro je Abrechnungseinheit, je Monat oder je Jahr.
  RealColumn get betrag => real()();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// Zählwerk 1 bis 3, für das der Preis gilt; `NULL` heißt „ganzer
  /// Verbrauch“.
  IntColumn get zaehlwerk => integer().nullable()();

  /// Ob die Menge der Abzugszähler hier nicht zählt; `NULL` heißt „nein“.
  BoolColumn get ohneAbzugszaehler => boolean().nullable()();
}

/// Boni und Gutschriften eines Zählers; sie mindern die Kosten des
/// Abrechnungsjahres, in das sie fallen.
@DataClassName('GutschriftZeile')
class Zaehlergutschriften extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get zaehlerId => integer().references(Zaehler, #id)();
  TextColumn get datum => text().map(const DatumConverter())();
  TextColumn get bezeichnung => text()();
  RealColumn get betrag => real()();
}

/// Lieferungen für einen Vorrat (Heizöl, Pellets …).
@DataClassName('LieferungZeile')
class Lieferungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get zaehlerId => integer().references(Zaehler, #id)();
  TextColumn get datum => text().map(const DatumConverter())();
  RealColumn get menge => real()();

  /// Bezahlter Betrag der ganzen Lieferung.
  RealColumn get betrag => real()();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// Datum der Rechnung; `NULL` heißt „nicht eingetragen“.
  TextColumn get rechnungAm => text().map(const DatumConverter()).nullable()();

  /// CO₂-Menge und CO₂-Kosten laut Rechnung; `NULL` heißt „nicht
  /// eingetragen“.
  RealColumn get co2MengeKg => real().nullable()();
  RealColumn get co2Kosten => real().nullable()();
}

/// Festgehaltene Jahresabrechnungen der Zähler.
@DataClassName('ZaehlerabrechnungZeile')
class Zaehlerabrechnungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get zaehlerId => integer().references(Zaehler, #id)();
  TextColumn get von => text().map(const DatumConverter())();

  /// Letzter Tag des Zeitraums.
  TextColumn get bis => text().map(const DatumConverter())();
  RealColumn get anfangsstand => real()();
  RealColumn get endstand => real()();

  /// Kosten und gezahlte Abschläge laut Abrechnung; `null`, solange sie
  /// nicht eingetragen sind.
  RealColumn get kosten => real().nullable()();
  RealColumn get abschlaege => real().nullable()();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// Anteil des Haushalts beim Festhalten; `NULL` heißt 1.
  RealColumn get quote => real().nullable()();

  /// Datum und Zugang der Rechnung, zahlbar bis; `NULL` heißt „nicht
  /// eingetragen“.
  TextColumn get rechnungAm => text().map(const DatumConverter()).nullable()();
  TextColumn get erhaltenAm => text().map(const DatumConverter()).nullable()();
  TextColumn get zahlungsziel => text().map(const DatumConverter()).nullable()();

  /// „verrechnet“ oder „ausgezahlt“; `NULL` heißt „nicht gewählt“.
  TextColumn get guthabenVerwendung => text().nullable()();

  /// CO₂-Menge und CO₂-Kosten laut Rechnung; `NULL` heißt „nicht
  /// eingetragen“.
  RealColumn get co2MengeKg => real().nullable()();
  RealColumn get co2Kosten => real().nullable()();

  /// Zweites und drittes Zählwerk; `NULL` heißt „gibt es nicht“.
  RealColumn get anfangsstand2 => real().nullable()();
  RealColumn get endstand2 => real().nullable()();
  RealColumn get anfangsstand3 => real().nullable()();
  RealColumn get endstand3 => real().nullable()();
}

/// Die Abrechnungen der Nebenkosten: je Abrechnung eine Zeile mit den
/// Angaben, die für sie gelten. Ändert sich die Wohnung, bleibt jede
/// Abrechnung, wie sie ist. Die id vergibt das Repository; eine gelöschte
/// kommt nicht wieder.
@DataClassName('NebenkosteneckdatenZeile')
class Nebenkosteneckdaten extends Table {
  IntColumn get id => integer()();

  /// „Miete“, „Eigenheim“ oder „Eigentumswohnung“.
  TextColumn get wohnform => text().withDefault(const Constant('Miete'))();
  TextColumn get von => text().map(const DatumConverter()).nullable()();
  TextColumn get bis => text().map(const DatumConverter()).nullable()();
  TextColumn get erhaltenAm => text().map(const DatumConverter()).nullable()();
  RealColumn get wohnflaeche => real().withDefault(const Constant(0))();
  RealColumn get wohnflaecheHaus => real().withDefault(const Constant(0))();
  IntColumn get personen => integer().withDefault(const Constant(1))();
  IntColumn get personenHaus => integer().withDefault(const Constant(1))();
  IntColumn get einheiten => integer().withDefault(const Constant(1))();

  /// Gilt, solange [vorauszahlungSumme] leer ist.
  RealColumn get vorauszahlungMonat => real().withDefault(const Constant(0))();

  /// Eigener Richtwert in Euro pro m² und Monat.
  RealColumn get vergleichswert => real().withDefault(const Constant(0))();

  // Die Spalten ab hier kamen mit Stand 22 dazu; in alten Zeilen stehen sie
  // leer.

  /// Nummer, unter der die Steuerbelege nach § 35a stehen; `NULL` heißt 1.
  /// Nicht dasselbe wie [id].
  IntColumn get abrechnungNr => integer().nullable()();

  /// Tag, an dem die Beträge nach § 35a als Steuerbelege festgehalten wurden;
  /// `NULL` heißt „nicht festgehalten“.
  TextColumn get paragraf35aFestgehaltenAm => text().map(const DatumConverter()).nullable()();

  // Die Spalten ab hier kamen mit Stand 23 dazu, ohne Vorgabe und ohne
  // `references`. In alten Zeilen stehen sie leer – bis auf [objektId], die
  // die Umstellung füllt.

  /// Wohnung in [Objekte]. `NULL` ist ein Fehler, den „Daten prüfen“ meldet.
  IntColumn get objektId => integer().nullable()();

  /// „betriebskosten“, „heizkosten“, „beides“, „hausgeld“ oder
  /// „hauskosten“; `NULL` oder etwas, das nicht zur [wohnform] passt: nach
  /// der Wohnform – Miete „beides“, Eigenheim „hauskosten“,
  /// Eigentumswohnung „hausgeld“.
  TextColumn get art => text().nullable()();

  /// Abrechnung, die diese berichtigt; `NULL` heißt „keine Berichtigung“,
  /// ebenso, wenn es die andere nicht mehr gibt.
  IntColumn get berichtigtId => integer().nullable()();

  /// Datum der Abrechnung; `NULL` heißt „nicht eingetragen“.
  TextColumn get abrechnungVom => text().map(const DatumConverter()).nullable()();

  /// Zahlbar bis; `NULL` heißt „keines eingetragen“.
  TextColumn get zahlungsziel => text().map(const DatumConverter()).nullable()();

  /// Bezahlt oder gutgeschrieben am; `NULL` heißt „noch offen“.
  TextColumn get beglichenAm => text().map(const DatumConverter()).nullable()();

  /// Hausgeld: Tag des Beschlusses; `NULL` heißt „nicht eingetragen“ – das
  /// Ergebnis ist dann vorläufig, eine Klagefrist gibt es nicht.
  TextColumn get beschlussAm => text().map(const DatumConverter()).nullable()();

  /// Hausgeld: Fälligkeit laut Beschluss; `NULL` heißt „nennt keinen Tag“.
  TextColumn get faelligLautBeschluss => text().map(const DatumConverter()).nullable()();

  /// Vereinbarte oder beschlossene Vorauszahlungen des Zeitraums; `NULL`
  /// heißt „[vorauszahlungMonat] × Monate“, 0 „nichts vereinbart“.
  RealColumn get vorauszahlungSumme => real().nullable()();

  /// Laut Abrechnung angerechnet oder gezahlt; `NULL` heißt „wie
  /// vereinbart“, 0 „nichts“.
  RealColumn get vorauszahlungAngerechnet => real().nullable()();

  /// Hausgeld: Teil der Vorschüsse für die Rücklage; `NULL` heißt „nicht
  /// bekannt“.
  RealColumn get vorauszahlungRuecklage => real().nullable()();

  /// Ergebnis laut Abrechnung: Guthaben +, Nachzahlung −; 0 heißt
  /// „ausgeglichen“, `NULL` „nicht eingetragen“.
  RealColumn get ergebnisLautAbrechnung => real().nullable()();

  /// Anteil des Haushalts am Eigentum für diese Abrechnung; `NULL` heißt 1.
  RealColumn get quote => real().nullable()();

  /// Ob [quote] gilt. `NULL` heißt hier „ja“ – am Zähler heißt es „nein“
  /// (siehe [Zaehler.mitQuote]).
  BoolColumn get mitQuote => boolean().nullable()();

  /// Eigene und gesamte Miteigentumsanteile; `NULL` heißt „nicht
  /// eingetragen“.
  RealColumn get meaEigen => real().nullable()();
  RealColumn get meaGesamt => real().nullable()();

  /// Eigene Nutzung innerhalb des Zeitraums, beide Tage eingeschlossen;
  /// `NULL` heißt „bis an den Rand des Zeitraums“.
  TextColumn get nutzungVon => text().map(const DatumConverter()).nullable()();
  TextColumn get nutzungBis => text().map(const DatumConverter()).nullable()();

  /// „monate“; `NULL` heißt „nach Tagen“.
  TextColumn get zeitanteilArt => text().nullable()();

  /// Selbst getragene Beträge nach § 35a; `NULL` heißt „aus den Positionen
  /// vorbelegt“, 0 „ausdrücklich nichts“.
  RealColumn get paragraf35aGetragenHaushaltsnah => real().nullable()();
  RealColumn get paragraf35aGetragenHandwerker => real().nullable()();

  /// Einwendung erhoben am; `NULL` heißt „keine“.
  TextColumn get einwendungAm => text().map(const DatumConverter()).nullable()();
  TextColumn get einwendungNotiz => text().nullable()();

  /// Prüfung abgeschlossen am; `NULL` heißt „noch nicht“.
  TextColumn get erledigtAm => text().map(const DatumConverter()).nullable()();
  TextColumn get erledigtNotiz => text().nullable()();

  /// Einsicht in die Belege; `NULL` heißt „nicht eingetragen“.
  TextColumn get einsichtVerlangtAm => text().map(const DatumConverter()).nullable()();
  TextColumn get einsichtGenommenAm => text().map(const DatumConverter()).nullable()();

  /// Nach Verbrauch verteilter Teil in Prozent, 0 bis 100; `NULL` heißt
  /// „nicht eingetragen“.
  RealColumn get verbrauchsanteilHeizung => real().nullable()();
  RealColumn get verbrauchsanteilWarmwasser => real().nullable()();

  /// Verbrauch geschätzt; `NULL` heißt „nicht angegeben“.
  BoolColumn get verbrauchGeschaetzt => boolean().nullable()();

  /// Fälle nach § 12 HeizkostenV; `NULL` heißt „nicht angekreuzt“.
  BoolColumn get kuerzungNichtNachVerbrauch => boolean().nullable()();
  BoolColumn get kuerzungNichtFernablesbar => boolean().nullable()();
  BoolColumn get kuerzungOhneInformation => boolean().nullable()();

  /// CO₂-Menge und CO₂-Kosten des ganzen Hauses; `NULL` heißt „nicht
  /// eingetragen“.
  RealColumn get co2MengeKg => real().nullable()();
  RealColumn get co2Kosten => real().nullable()();

  /// Ob die Abrechnung Anteil, Stufe und Grundlagen nennt; `NULL` heißt
  /// „nicht angegeben“ und ist etwas anderes als „nein“.
  BoolColumn get co2AnteilGenannt => boolean().nullable()();
  BoolColumn get co2StufeGenannt => boolean().nullable()();
  BoolColumn get co2GrundlagenGenannt => boolean().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// tblNebenkosten – die Kostenpositionen der Abrechnung.
@DataClassName('NebenkostenpositionZeile')
class Nebenkostenpositionen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kostenart => text()();

  /// Fundstelle in der Betriebskostenverordnung, z. B. „§ 2 Nr. 1“.
  TextColumn get betrkv => text().withDefault(const Constant(''))();

  /// Ob die Position beim Nachrechnen mitzählt.
  BoolColumn get umlagefaehig => boolean().withDefault(const Constant(true))();

  /// Umlageschlüssel: „Wohnfläche“, „Personen“, „Einheiten“, „Direkt /
  /// Verbrauch“, „Miteigentumsanteile“ oder „Eigener Schlüssel“.
  TextColumn get schluessel => text()();
  RealColumn get kostenHaus => real().withDefault(const Constant(0))();
  RealColumn get vorjahrAnteil => real().nullable()();

  /// „–“, „Haushaltsnah“ oder „Handwerker“.
  TextColumn get art35a => text().withDefault(const Constant('–'))();
  RealColumn get anteil35a => real().withDefault(const Constant(0))();

  // Die Spalten ab hier kamen mit Stand 23 dazu, ohne Vorgabe und ohne
  // `references`. In alten Zeilen stehen sie leer – bis auf [eckdatenId],
  // die die Umstellung füllt.

  /// Abrechnung in [Nebenkosteneckdaten]. `NULL` ist ein Fehler, den „Daten
  /// prüfen“ meldet.
  IntColumn get eckdatenId => integer().nullable()();

  /// Kostenart im Katalog, z. B. „nr1“ oder „verwaltung“; `NULL` heißt
  /// „nicht zugeordnet“.
  TextColumn get katalog => text().nullable()();

  /// Eigener und gesamter Wert zum Schlüssel „Eigener Schlüssel“; fehlt
  /// einer, ist der Anteil 0.
  RealColumn get eigenerWert => real().nullable()();
  RealColumn get gesamtwert => real().nullable()();

  /// Einheit der beiden Werte; `NULL` heißt „ohne Einheit“.
  TextColumn get massEinheit => text().nullable()();

  /// Eigener Anteil, wie ihn die Abrechnung nennt; `NULL` heißt „nicht
  /// eingetragen“.
  RealColumn get anteilLautAbrechnung => real().nullable()();

  /// „aus_ruecklage“; `NULL` heißt „gewöhnliche Kosten“.
  TextColumn get teil => text().nullable()();

  /// „anteilig“, „voll“ oder „monatsanteile“; `NULL` heißt „nach dem
  /// Schlüssel“.
  TextColumn get zeitanteil => text().nullable()();

  /// Ob die Position zu den Heizkosten gehört; `NULL` heißt „nicht
  /// gekennzeichnet“.
  BoolColumn get heizkosten => boolean().nullable()();
}

/// Das Annuitätendarlehen der Baufinanzierung mit den Annahmen für den
/// Anschluss (Blatt Baufinanzierung, Abschnitte 1 und 2) – genau eine Zeile
/// mit der id 1.
@DataClassName('BaufinanzierungZeile')
class Baufinanzierungen extends Table {
  IntColumn get id => integer()();

  /// Ob das Darlehen in Termine und Dashboard einfließt (`BF_Aktiv`).
  BoolColumn get aktiv => boolean().withDefault(const Constant(false))();
  RealColumn get darlehen => real()();

  /// Sollzins und anfängliche Tilgung pro Jahr als Anteil (0,034 = 3,4 %).
  RealColumn get sollzins => real()();
  RealColumn get tilgung => real()();
  TextColumn get ersteRate => text().map(const DatumConverter())();
  IntColumn get bindungJahre => integer()();
  RealColumn get sondertilgung => real().withDefault(const Constant(0))();

  /// Gewünschte Restlaufzeit nach der Zinsbindung in Jahren.
  IntColumn get restlaufzeitJahre => integer().withDefault(const Constant(15))();
  RealColumn get stressZins => real().withDefault(const Constant(0.05))();
  RealColumn get anschlussZins => real().withDefault(const Constant(0.04))();

  @override
  Set<Column> get primaryKey => {id};
}

/// tblJahre – die archivierten Jahre der Mehrjahresübersicht. Das laufende
/// Planjahr steht nicht hier, es wird live gerechnet.
@DataClassName('JahrZeile')
class Jahre extends Table {
  IntColumn get jahr => integer()();
  RealColumn get einnahmen => real()();
  RealColumn get ausgaben => real()();
  RealColumn get gesamtvermoegen => real()();
  RealColumn get schulden => real()();

  /// Erstattung (+) oder Nachzahlung (–); leer, wenn unbekannt.
  RealColumn get steuerErgebnis => real().nullable()();

  /// Guthaben (+) oder Nachzahlung (–); leer, wenn es keine Abrechnung gab.
  RealColumn get nebenkostenErgebnis => real().nullable()();
  RealColumn get zinskosten => real().withDefault(const Constant(0))();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalten ab hier kamen später dazu: `NULL` heißt „nicht festgehalten“ –
  // das Jahr wurde nachgetragen oder vor dieser Version abgeschlossen. Bei den
  // Kennzeichen heißt `NULL` „nein“.

  /// Plan-Einnahmen des Jahres ohne Abrechnungen.
  RealColumn get planEinnahmen => real().nullable()();

  /// Plan-Ausgaben: laufende Ausgaben, Verträge und Kreditraten.
  RealColumn get planAusgaben => real().nullable()();

  /// Summe der berücksichtigten Abrechnungen laut Plan (Guthaben +,
  /// Nachzahlung –).
  RealColumn get planAbrechnungen => real().nullable()();

  /// Ist-Einnahmen aller zwölf Monate; leer auch, wenn kein Monat Ist-Daten hat.
  RealColumn get istEinnahmen => real().nullable()();

  /// Ist-Ausgaben (Buchungen und Zahlungen) aller zwölf Monate.
  RealColumn get istAusgaben => real().nullable()();

  /// Monate mit Ist-Daten (Ist-Einnahmen + Ist-Ausgaben > 0), 0 bis 12.
  IntColumn get istMonate => integer().nullable()();

  /// Woraus Einnahmen und Ausgaben stammen: `plan`, `ist` oder
  /// `ist_plus_plan`. Text statt Enum, damit ein unbekannter Wert beim Lesen
  /// leer wird, statt zu werfen.
  TextColumn get quelle => text().nullable()();

  /// Monate, deren Werte aus dem Ist kommen: Bit 0 = Januar … Bit 11 =
  /// Dezember.
  IntColumn get istMaske => integer().nullable()();

  /// Einnahmen oder Ausgaben weichen von der gewählten Quelle ab.
  BoolColumn get werteVonHand => boolean().nullable()();

  /// Tilgung der Kredite im Jahr laut Plan.
  RealColumn get tilgung => real().nullable()();

  /// Jahresbeiträge laut Versicherungscheck am Tag des Abschlusses.
  RealColumn get versicherungsbeitraege => real().nullable()();

  /// Davon liquide Mittel zum Tag [standZum].
  RealColumn get liquide => real().nullable()();

  /// Angespart für Sparziele zum Tag [standZum].
  RealColumn get sparzieleAngespart => real().nullable()();

  /// Anfangssaldo des Girokontos am 1. Januar des Jahres.
  RealColumn get anfangssaldo => real().nullable()();

  /// Kontostand am 31.12. laut Plan.
  RealColumn get kontostandPlan => real().nullable()();

  /// Kontostand am 31.12. laut Auszug.
  RealColumn get kontostandIst => real().nullable()();

  /// Tag, zu dem Gesamtvermögen, liquide Mittel und Sparziele gelten: der
  /// 31.12. (Stand zum Jahresende) oder der Tag des Abschlusses.
  TextColumn get standZum => text().map(const DatumConverter()).nullable()();

  /// Tag des Abschlusses; leer bei einem nachgetragenen Jahr.
  TextColumn get abgeschlossenAm => text().map(const DatumConverter()).nullable()();

  /// Steuerergebnis beim Abschluss, wenn es dort vorläufig war.
  RealColumn get steuerSchaetzung => real().nullable()();

  /// Der Steuerbescheid steht aus.
  BoolColumn get steuerVorlaeufig => boolean().nullable()();

  /// Nebenkostenergebnis beim Abschluss, wenn es dort vorläufig war.
  RealColumn get nebenkostenSchaetzung => real().nullable()();

  /// Die Nebenkostenabrechnung steht aus.
  BoolColumn get nebenkostenVorlaeufig => boolean().nullable()();

  // Die Spalte ab hier kam mit Stand 20 dazu; in alten Zeilen steht sie leer.

  /// Woher der Kontostand des Abschlusses kommt; `NULL` heißt „Kontostand in
  /// der alten Bedeutung“.
  TextColumn get kontostandQuelle => text().nullable()();

  @override
  Set<Column> get primaryKey => {jahr};
}

/// Die abgehakten Aufgaben der Checkliste zum Jahreswechsel. Die Aufgaben
/// selbst stehen im Code; gespeichert ist nur, welche erledigt sind.
@DataClassName('ErledigteAufgabeZeile')
class ErledigteAufgaben extends Table {
  TextColumn get schluessel => text()();

  @override
  Set<Column> get primaryKey => {schluessel};
}

/// tblSteuerbelege – steuerlich relevante Ausgaben mit Beleg. Bereich und
/// Anlage ergeben sich aus der Steuerkategorie, das Steuerjahr aus
/// [steuerjahr], sonst aus dem Datum.
@DataClassName('SteuerbelegZeile')
class Steuerbelege extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get datum => text().map(const DatumConverter())();
  TextColumn get beschreibung => text()();
  TextColumn get steuerkategorie => text()();

  /// „Person 1“, „Person 2“ oder „Gemeinsam“.
  TextColumn get person => text().withDefault(const Constant('Gemeinsam'))();
  RealColumn get betrag => real()();

  /// Was z. B. die Krankenkasse erstattet hat.
  RealColumn get erstattung => real().withDefault(const Constant(0))();
  BoolColumn get belegVorhanden => boolean().withDefault(const Constant(true))();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  // Die Spalten ab hier kamen mit Stand 22 dazu; in alten Zeilen stehen sie
  // leer.

  /// Woraus der Beleg entstanden ist: „nebenkosten“, „buchung“ oder „zahlung“;
  /// `NULL` und Unbekanntes heißen „von Hand erfasst“.
  TextColumn get herkunft => text().nullable()();

  /// Nummer der Nebenkostenabrechnung, siehe [Nebenkosteneckdaten.abrechnungNr];
  /// `NULL` heißt „nicht aus einer Nebenkostenabrechnung“.
  IntColumn get nebenkostenNr => integer().nullable()();

  /// Zeitraum der Nebenkostenabrechnung; `NULL` heißt „keiner angegeben“.
  TextColumn get zeitraumVon => text().map(const DatumConverter()).nullable()();
  TextColumn get zeitraumBis => text().map(const DatumConverter()).nullable()();

  /// Gewähltes Steuerjahr; `NULL` heißt „das Jahr des Datums“.
  IntColumn get steuerjahr => integer().nullable()();

  /// Buchung, aus der der Beleg stammt, ohne `references`; `NULL` heißt
  /// „keine“.
  IntColumn get buchungId => integer().nullable()();

  /// Zahlung, aus der der Beleg stammt, ohne `references`; `NULL` heißt
  /// „keine“.
  IntColumn get zahlungId => integer().nullable()();
}

/// Werte der Lohnsteuerbescheinigung und Wege zur Arbeit je Steuerjahr und
/// Person (Blatt Steuer, Abschnitt 2).
@DataClassName('SteuerangabenZeile')
class Steuerangaben extends Table {
  IntColumn get steuerjahr => integer()();

  /// „Person 1“ oder „Person 2“.
  TextColumn get person => text()();
  RealColumn get bruttolohn => real().withDefault(const Constant(0))();
  RealColumn get lohnsteuer => real().withDefault(const Constant(0))();
  RealColumn get solidaritaetszuschlag => real().withDefault(const Constant(0))();
  RealColumn get kirchensteuer => real().withDefault(const Constant(0))();
  RealColumn get rvArbeitnehmer => real().withDefault(const Constant(0))();
  RealColumn get rvArbeitgeber => real().withDefault(const Constant(0))();
  RealColumn get krankenversicherung => real().withDefault(const Constant(0))();
  RealColumn get pflegeversicherung => real().withDefault(const Constant(0))();
  RealColumn get arbeitslosenversicherung => real().withDefault(const Constant(0))();

  /// Einfache Entfernung zur ersten Tätigkeitsstätte.
  RealColumn get entfernungKm => real().withDefault(const Constant(0))();
  IntColumn get arbeitstage => integer().withDefault(const Constant(0))();
  IntColumn get homeofficeTage => integer().withDefault(const Constant(0))();

  // Die Spalten ab hier kamen mit Stand 22 dazu; in alten Zeilen stehen sie
  // leer.

  /// Die Werte sind vorläufig, etwa aus dem Vorjahr übernommen; `NULL` heißt
  /// „nein“.
  BoolColumn get vorlaeufig => boolean().nullable()();

  @override
  Set<Column> get primaryKey => {steuerjahr, person};
}

/// Angaben des Haushalts je Steuerjahr (Blatt Steuer, Abschnitt 4).
@DataClassName('SteuerjahrZeile')
class Steuerjahre extends Table {
  IntColumn get steuerjahr => integer()();

  /// Kapitalerträge laut Jahressteuerbescheinigung; leer: aus den Einnahmen
  /// der Kategorie „Kapitalerträge“.
  RealColumn get kapitalertraege => real().nullable()();

  /// Schon einbehaltene Kapitalertragsteuer.
  RealColumn get kapitalertragsteuer => real().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {steuerjahr};
}

/// Renten je Person und die Annahmen zur Versorgungslücke (Blatt Rente,
/// Eingaben). Die Renten gelten ab dem Rentenbeginn – bis zur ersten Zeile in
/// [Rentenanpassungen].
@DataClassName('RentenangabenZeile')
class Rentenangaben extends Table {
  /// „Person 1“ oder „Person 2“.
  TextColumn get person => text()();

  /// Abweichender Rentenbeginn; leer: Beginn der Regelaltersrente.
  TextColumn get rentenbeginn => text().map(const DatumConverter()).nullable()();

  /// Monatsrenten, brutto.
  RealColumn get gesetzlicheRente => real().withDefault(const Constant(0))();
  RealColumn get betriebsrente => real().withDefault(const Constant(0))();
  RealColumn get privateRente => real().withDefault(const Constant(0))();

  /// Rentenfreibetrag laut Steuerbescheid; leer: aus dem Besteuerungsanteil.
  RealColumn get rentenfreibetrag => real().nullable()();

  /// Ertragsanteil der privaten Rente (0,18 = 18 %).
  RealColumn get ertragsanteil => real().withDefault(const Constant(0))();

  /// Gewünschtes Einkommen im Alter pro Monat.
  RealColumn get wunscheinkommen => real().withDefault(const Constant(0))();

  /// Planungshorizont der Rente in Jahren.
  IntColumn get rentendauerJahre => integer().withDefault(const Constant(25))();

  /// Rendite pro Jahr in der Anspar- und Entnahmephase (0,03 = 3 %).
  RealColumn get rendite => real().withDefault(const Constant(0.03))();

  /// Bereits für die Rente angespart, Wert heute.
  RealColumn get angespart => real().withDefault(const Constant(0))();

  // Die Spalten ab hier kamen mit Stand 23 dazu; in alten Zeilen stehen sie
  // leer.

  /// Verbundene Einnahmen der drei Renten; `NULL` heißt „nicht verbunden“.
  /// Mehrere dürfen dieselbe nennen.
  IntColumn get gesetzlicheEinnahmeId => integer().nullable()();
  IntColumn get betriebsEinnahmeId => integer().nullable()();
  IntColumn get privateEinnahmeId => integer().nullable()();

  @override
  Set<Column> get primaryKey => {person};
}

/// Rentenanpassungen: die Monatsrenten einer Person ab einem Monat, etwa nach
/// der jährlichen Anpassung zum 1. Juli. Bis zur ersten Zeile gelten die Werte
/// aus [Rentenangaben].
@DataClassName('RentenanpassungZeile')
class Rentenanpassungen extends Table {
  /// „Person 1“ oder „Person 2“.
  TextColumn get person => text()();

  /// Monatserster, ab dem die Beträge gelten.
  TextColumn get gueltigAb => text().map(const DatumConverter())();

  /// Monatsrenten ab dann, brutto.
  RealColumn get gesetzlicheRente => real().withDefault(const Constant(0))();
  RealColumn get betriebsrente => real().withDefault(const Constant(0))();
  RealColumn get privateRente => real().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {person, gueltigAb};
}

/// Eingaben des Blatts Zuschüsse: Haushalt, Wohnung und das Szenario – genau
/// eine Zeile mit der id 1.
@DataClassName('ZuschussangabenZeile')
class Zuschussangaben extends Table {
  IntColumn get id => integer()();

  /// Mietenstufe des Wohnorts, „I“ bis „VII“.
  TextColumn get mietenstufe => text().withDefault(const Constant('I'))();
  IntColumn get erwachsene => integer().withDefault(const Constant(2))();

  /// Bruttokaltmiete sowie Heiz- und Warmwasserkosten pro Monat.
  RealColumn get bruttokaltmiete => real().withDefault(const Constant(0))();
  RealColumn get heizkosten => real().withDefault(const Constant(0))();
  BoolColumn get alleinerziehend => boolean().withDefault(const Constant(false))();
  IntColumn get schwerbehinderte => integer().withDefault(const Constant(0))();

  /// Gezahlter Unterhalt und Freibetrag für Grundrentenzeiten pro Jahr.
  RealColumn get unterhalt => real().withDefault(const Constant(0))();
  RealColumn get freibetragGrundrente => real().withDefault(const Constant(0))();

  /// „Miete“ oder „Eigenheim“.
  TextColumn get wohnform => text().withDefault(const Constant('Miete'))();

  /// Eigenheim: Wohnfläche in m², Zinsen und Tilgung pro Monat von Hand,
  /// Grundsteuer pro Jahr, Verwaltungs- und kalte Nebenkosten pro Monat.
  RealColumn get wohnflaeche => real().withDefault(const Constant(0))();
  RealColumn get zinsen => real().withDefault(const Constant(0))();
  RealColumn get tilgung => real().withDefault(const Constant(0))();
  RealColumn get grundsteuer => real().withDefault(const Constant(0))();
  RealColumn get verwaltungskosten => real().withDefault(const Constant(0))();
  RealColumn get kalteNebenkosten => real().withDefault(const Constant(0))();

  /// Sonstige Einkünfte je Person pro Jahr.
  RealColumn get sonstigeEinkuenfte1 => real().withDefault(const Constant(0))();
  RealColumn get sonstigeEinkuenfte2 => real().withDefault(const Constant(0))();

  /// Szenario: Haushaltsgröße, Wohnsituation und – wenn gesetzt – das
  /// monatliche Gesamteinkommen; leer: aus den Renten gerechnet.
  IntColumn get szenarioMitglieder => integer().withDefault(const Constant(2))();
  TextColumn get szenarioWohnform => text().withDefault(const Constant('Miete'))();
  RealColumn get szenarioEinkommen => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Eingaben des Blatts Szenarien: die Annahmen, die Mehr- oder Minderausgaben
/// der vorgegebenen Szenarien und das eigene Szenario – genau eine Zeile mit
/// der id 1.
@DataClassName('SzenarioangabenZeile')
class Szenarioangaben extends Table {
  IntColumn get id => integer()();

  /// Arbeitslosengeld I als Anteil am Netto, ohne und mit Kind.
  RealColumn get algOhneKind => real().withDefault(const Constant(0.6))();
  RealColumn get algMitKind => real().withDefault(const Constant(0.67))();

  /// Rentenabschlag je Monat vor der Regelaltersgrenze als Anteil und der
  /// früheste Rentenbeginn als Alter in Jahren.
  RealColumn get abschlagJeMonat => real().withDefault(const Constant(0.003))();
  IntColumn get fruehesterRentenbeginn => integer().withDefault(const Constant(63))();

  /// Mehr- (positiv) oder Minderausgaben (negativ) pro Monat je Szenario.
  RealColumn get mehrausgabenJobverlust1 => real().withDefault(const Constant(0))();
  RealColumn get mehrausgabenJobverlust2 => real().withDefault(const Constant(0))();
  RealColumn get mehrausgabenRente63 => real().withDefault(const Constant(0))();

  /// Das eigene Szenario: Beträge pro Monat.
  RealColumn get eigenesWegfall => real().withDefault(const Constant(0))();
  RealColumn get eigenesErsatz => real().withDefault(const Constant(0))();
  RealColumn get eigenesMehrausgaben => real().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// tblVersicherungen – die Bedarfsliste des Versicherungschecks.
@DataClassName('VersicherungZeile')
class Versicherungen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bezeichnung => text()();

  /// Eine der Prioritäten aus tblVersPrio, z. B. „Muss“.
  TextColumn get prioritaet => text().withDefault(const Constant('Sinnvoll'))();

  /// Text, der im Namen eines Vertrags vorkommen muss.
  TextColumn get suchbegriff => text().withDefault(const Constant(''))();

  /// Name der Regel für „Relevant“: `ja`, `nein` oder eine abgeleitete Regel.
  TextColumn get relevanz => text().withDefault(const Constant('ja'))();

  /// Vorhanden, ohne dass es einen Vertrag in der App gibt.
  BoolColumn get manuellVorhanden => boolean().withDefault(const Constant(false))();
  TextColumn get empfehlung => text().withDefault(const Constant(''))();
}

/// tblStichworte – die Stichwörter des Kontoimports.
@DataClassName('StichwortZeile')
class Stichworte extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Reihenfolge der Prüfung ab 1: Das erste passende Stichwort zählt.
  IntColumn get position => integer()();

  /// Text, der im Verwendungszweck einer Buchung vorkommen muss.
  TextColumn get stichwort => text()();
  TextColumn get kategorie => text()();

  /// „Haushaltsbuch“ oder „Zahlungen“.
  TextColumn get ziel => text().withDefault(const Constant('Haushaltsbuch'))();

  /// [zahlungsartVertrag] oder [zahlungsartKreditrate]; mit [zuordnung] immer
  /// gemeinsam geschrieben. Gebrauch: Kontoimport.
  TextColumn get zahlungsart => text().nullable()();

  /// Name des gemerkten Vertrags bzw. Kredits; leer (`null` oder '') heißt
  /// „automatisch“. Ohne `references`: Bezug über den Namen wie bei
  /// [Zahlungen.zuordnung].
  TextColumn get zuordnung => text().nullable()();

  // Die Spalten ab hier kamen mit Stand 20 dazu; in alten Zeilen stehen sie
  // leer. Bei den beiden Merkmalen heißt „aus“ immer `NULL`, nie `false`.

  /// Gegenkonto des Stichworts; `NULL` heißt „kein Gegenkonto“.
  IntColumn get gegenkontoId => integer().nullable()();

  /// `NULL` heißt: Das Stichwort wirkt wie bisher.
  BoolColumn get nurText => boolean().nullable()();

  /// `NULL` heißt: Ein Übertrag ist erlaubt.
  BoolColumn get keinUebertrag => boolean().nullable()();
}

/// tblImport – eingelesene Buchungen des Kontos, die noch nicht ins
/// Haushaltsbuch oder zu den Zahlungen übernommen sind.
@DataClassName('ImportZeile')
class Importzeilen extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get buchungstag => text().map(const DatumConverter())();

  /// Verwendungszweck / Empfänger.
  TextColumn get verwendungszweck => text()();

  /// Betrag mit Vorzeichen: positiv ist eine Einnahme, negativ eine Ausgabe.
  RealColumn get betrag => real()();

  /// Von Hand gewählte Kategorie; leer heißt „über die Stichwörter“.
  TextColumn get kategorieManuell => text().withDefault(const Constant(''))();

  /// Von Hand gewähltes Ziel („Haushaltsbuch“ oder „Zahlungen“); leer heißt
  /// „wie in der Mappe aus Stichwort und Kategorie“.
  TextColumn get zielManuell => text().withDefault(const Constant(''))();

  /// Für das Ziel „Zahlungen“ von Hand gewählt: die Zahlungsart und der Name
  /// des Vertrags oder Kredits. Leer heißt „nach Vorschlag“.
  TextColumn get zahlungsart => text().withDefault(const Constant(''))();
  TextColumn get zuordnung => text().withDefault(const Constant(''))();

  // Die Spalten ab hier kamen mit Stand 20 dazu; in alten Zeilen stehen sie
  // leer.

  /// Konto der eingelesenen Zeile; `NULL` heißt „das Konto aus der Umstellung“.
  IntColumn get kontoId => integer().nullable()();

  /// Von Hand gewähltes Gegenkonto; `NULL` heißt „nach Vorschlag“,
  /// `0` „ausdrücklich keines“.
  IntColumn get gegenkontoManuell => integer().nullable()();

  /// Einlesevorgang der Zeile; `NULL` heißt „vor den Einlesevorgängen
  /// eingelesen“.
  IntColumn get importlaufId => integer().nullable()();
}

/// tblPersonen – die bis zu zwei Personen des Haushalts.
@DataClassName('PersonZeile')
class Personen extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Feste Rolle „Person 1“ oder „Person 2“.
  TextColumn get person => text().unique()();
  TextColumn get name => text()();
  TextColumn get geburtsdatum => text().map(const DatumConverter()).nullable()();
  TextColumn get status => text().withDefault(const Constant('Arbeitnehmer'))();
  BoolColumn get kirchensteuer => boolean().withDefault(const Constant(false))();

  // Die Spalten ab hier kamen mit Stand 22 dazu; in alten Zeilen stehen sie
  // leer.

  /// Elterneigenschaft für die Pflegeversicherung; `NULL` heißt „nicht
  /// angegeben“ – dann gilt die Zahl der Kinder.
  BoolColumn get elterneigenschaft => boolean().nullable()();
}

/// tblIntervalle – Zahlungsintervall und Zahlungen pro Jahr.
@DataClassName('IntervallZeile')
class Intervalle extends Table {
  TextColumn get intervall => text()();
  IntColumn get zahlungenProJahr => integer()();

  @override
  Set<Column> get primaryKey => {intervall};
}

/// Auswahllisten (Kategorien, Status …) aus dem Blatt Einstellungen.
@DataClassName('ListenwertZeile')
class Listenwerte extends Table {
  /// Name der Liste, siehe [Listen].
  TextColumn get liste => text()();
  TextColumn get wert => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {liste, wert};
}

/// Allgemeine Einstellungen als Schlüssel/Wert, siehe [Einstellung].
@DataClassName('EinstellungZeile')
class Einstellungen extends Table {
  TextColumn get schluessel => text()();
  TextColumn get wert => text()();

  @override
  Set<Column> get primaryKey => {schluessel};
}

/// Steuer- und Sozialparameter, versioniert nach dem Jahr, ab dem sie gelten.
@DataClassName('ParameterwertZeile')
class Parameterwerte extends Table {
  TextColumn get schluessel => text()();
  IntColumn get gueltigAbJahr => integer()();
  RealColumn get wert => real()();
  TextColumn get bezeichnung => text()();
  TextColumn get hinweis => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {schluessel, gueltigAbJahr};
}

/// Ein vom Haushalt geführtes Bankkonto.
@DataClassName('KontoZeile')
class Konten extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Anzeigename, eindeutig. Die Umstellung legt [bestandskontoName] an.
  TextColumn get name => text().unique()();

  /// Ein Wert aus `kontoarten` (lib/domain/konten/konten.dart). Ändert keine
  /// Zahl.
  TextColumn get art => text()();

  /// 'Gemeinsam', 'Person 1' oder 'Person 2' (wie `gezahltVon` an den Zahlungen).
  TextColumn get inhaber => text().withDefault(const Constant('Gemeinsam'))();

  /// Stand laut Bank zu Beginn des Tags [anfangsstandAm]; beide gesetzt oder
  /// beide leer.
  RealColumn get anfangsstand => real().nullable()();
  TextColumn get anfangsstandAm => text().map(const DatumConverter()).nullable()();

  /// Vorgabe für neue Eingaben; genau eines, offen.
  BoolColumn get hauptkonto => boolean().withDefault(const Constant(false))();

  /// Konto aus der Umstellung: Zeilen mit leerer Kontospalte gehören zu ihm.
  BoolColumn get bestand => boolean().withDefault(const Constant(false))();

  /// Tag der Schließung; `NULL` heißt „offen“.
  TextColumn get geschlossenAm => text().map(const DatumConverter()).nullable()();

  /// Reihenfolge in Kontenliste und Auswahl, geordnet nach (position, id).
  IntColumn get position => integer().withDefault(const Constant(0))();

  /// Freie Kennung, etwa die IBAN. Sie dient nur dem Abgleich mit der Kennung
  /// im Kopf einer eingelesenen Datei; keine Rechnung hängt von ihr ab.
  TextColumn get kennung => text().withDefault(const Constant(''))();
  TextColumn get notiz => text().withDefault(const Constant(''))();
}

/// Ein Stand laut Bank zum Tagesende eines Tags.
@DataClassName('KontoabgleichZeile')
class Kontoabgleiche extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Kennung in [Konten]; ohne `references`, wie alle Verweise auf Konten.
  IntColumn get kontoId => integer()();
  TextColumn get datum => text().map(const DatumConverter())();

  /// Stand laut Bank, negativ erlaubt.
  RealColumn get kontostand => real()();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  @override
  List<Set<Column>> get uniqueKeys => [
        {kontoId, datum},
      ];
}

/// Ein Einlesen einer Datei für ein Konto.
@DataClassName('ImportlaufZeile')
class Importlaeufe extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get kontoId => integer()();
  TextColumn get dateiname => text().withDefault(const Constant(''))();

  /// Stichtag beim Einlesen.
  TextColumn get eingelesenAm => text().map(const DatumConverter())();

  /// Frühester und spätester Buchungstag der lesbaren Umsätze der Datei ohne
  /// die vorgemerkten; die Grenzen des Kontos bleiben außer Acht.
  TextColumn get von => text().map(const DatumConverter())();
  TextColumn get bis => text().map(const DatumConverter())();
  IntColumn get gelesen => integer().withDefault(const Constant(0))();
  IntColumn get neu => integer().withDefault(const Constant(0))();

  /// Die unlesbaren Zeilen der Datei.
  IntColumn get uebersprungen => integer().withDefault(const Constant(0))();
  IntColumn get vorgemerkt => integer().withDefault(const Constant(0))();
  IntColumn get vorAnfang => integer().withDefault(const Constant(0))();
  IntColumn get nachSchluss => integer().withDefault(const Constant(0))();
  IntColumn get bekannt => integer().withDefault(const Constant(0))();

  /// Bankstand aus der Datei, wenn sie einen nennt.
  RealColumn get bankstand => real().nullable()();
  TextColumn get bankstandAm => text().map(const DatumConverter()).nullable()();

  /// Gemerkte Spaltenwahl der Datei als JSON; '' heißt „nichts gemerkt“.
  TextColumn get importformat => text().withDefault(const Constant(''))();
}

/// Gedächtnis des Kontoimports je Konto.
@DataClassName('ImportverlaufZeile')
class Importverlauf extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get kontoId => integer()();

  /// Einlesevorgang, aus dem die Zeile kam; ohne `references`.
  IntColumn get importlaufId => integer().nullable()();
  TextColumn get buchungstag => text().map(const DatumConverter())();
  TextColumn get verwendungszweck => text()();

  /// Wie [Importzeilen.betrag] nach „Vorzeichen umkehren“: positiv = Eingang.
  RealColumn get betrag => real()();

  /// 'übernommen', 'erledigt' oder 'entfernt'.
  TextColumn get status => text()();

  /// Angelegte bzw. verknüpfte Buchung oder Zahlung; ohne `references`.
  IntColumn get buchungId => integer().nullable()();
  IntColumn get zahlungId => integer().nullable()();

  /// Stichtag der Verarbeitung.
  TextColumn get verarbeitetAm => text().map(const DatumConverter())();
}

/// Der Verlauf der abgehakten Termine. Ein Termin ist an (Art, Kennung,
/// Anlass) zu erkennen; je Schlüssel gibt es höchstens einen Eintrag.
/// Bezeichnung und Bereich sind Abschriften vom Abhaken: Der Eintrag bleibt
/// lesbar, auch wenn Vertrag, Zähler oder eigener Termin später gelöscht
/// werden. Ohne `references`, weil die Kennung auf verschiedene Tabellen
/// zeigt.
@DataClassName('ErledigterTerminZeile')
class ErledigteTermine extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Name des Werts von `Terminart`; ein gespeicherter Name wird nie
  /// umbenannt.
  TextColumn get art => text()();

  /// Nummer der Quelle als Text, bei der Steuer das Steuerjahr; '' heißt
  /// „keine“. Nie `NULL`: Im eindeutigen Schlüssel wären zwei `NULL` nie
  /// gleich.
  TextColumn get kennung => text().withDefault(const Constant(''))();

  /// Fester Bezug des Termins als Tag `JJJJ-MM-TT`; '' heißt „keiner“.
  TextColumn get anlass => text().withDefault(const Constant(''))();

  /// Tag, an dem der Termin erledigt wurde.
  TextColumn get erledigtAm => text().map(const DatumConverter())();
  TextColumn get notiz => text().withDefault(const Constant(''))();

  /// Bezeichnung und Bereich des Termins beim Abhaken.
  TextColumn get bezeichnung => text()();
  TextColumn get bereich => text()();

  @override
  List<Set<Column>> get uniqueKeys => [
        {art, kennung, anlass},
      ];
}

/// Je Steuerjahr und Erklärung eine Zeile: Abgabe, Frist, Bescheid und die bei
/// der Abgabe festgehaltene Schätzung. Sind [abgegebenAm], [keineErklaerungAm]
/// und [bescheidVom] leer, hat die Erklärung hier keinen Stand.
@DataClassName('SteuererklaerungZeile')
class Steuererklaerungen extends Table {
  IntColumn get steuerjahr => integer()();

  /// „Gemeinsam“ bei einer Erklärung für den ganzen Haushalt, sonst
  /// „Person 1“ oder „Person 2“. Unbekanntes zählt wie keine Zeile.
  TextColumn get person => text()();

  /// `NULL` heißt „nicht abgegeben“. Haken an der Steuererklärung in
  /// [ErledigteTermine] zählen daneben.
  TextColumn get abgegebenAm => text().map(const DatumConverter()).nullable()();

  /// Tag, an dem „keine Erklärung“ gewählt wurde; `NULL` heißt „nicht
  /// gewählt“. Nie zugleich mit [abgegebenAm] gefüllt.
  TextColumn get keineErklaerungAm => text().map(const DatumConverter()).nullable()();

  /// Mit steuerlicher Beratung erstellt; `NULL` heißt „wie im Vorjahr, sonst
  /// selbst“.
  BoolColumn get beratung => boolean().nullable()();

  /// Von Hand gewählt: „pflicht“ oder „freiwillig“; `NULL` und Unbekanntes
  /// heißen „wie berechnet“.
  TextColumn get abgabepflicht => text().nullable()();

  /// Frist, die statt der berechneten gilt; `NULL` heißt „wie berechnet“.
  TextColumn get fristAbweichend => text().map(const DatumConverter()).nullable()();

  /// Datum des Steuerbescheids; `NULL` heißt „noch kein Bescheid“.
  TextColumn get bescheidVom => text().map(const DatumConverter()).nullable()();

  /// Tag, an dem der Bescheid ankam; `NULL` heißt „wie berechnet“.
  TextColumn get zugangAm => text().map(const DatumConverter()).nullable()();

  /// Erstattung positiv, Nachzahlung negativ; `NULL` heißt „noch kein
  /// Bescheid“. Gefüllt, sobald [bescheidVom] gefüllt ist.
  RealColumn get bescheidErgebnis => real().nullable()();

  /// Zu versteuerndes Einkommen laut Bescheid; `NULL` heißt „nicht
  /// eingetragen“.
  RealColumn get bescheidZve => real().nullable()();

  /// Einkommensteuer laut Bescheid; `NULL` heißt „nicht eingetragen“.
  RealColumn get bescheidEinkommensteuer => real().nullable()();

  /// Solidaritätszuschlag laut Bescheid; `NULL` heißt „nicht eingetragen“.
  RealColumn get bescheidSoli => real().nullable()();

  /// Kirchensteuer laut Bescheid; `NULL` heißt „nicht eingetragen“.
  RealColumn get bescheidKirchensteuer => real().nullable()();

  /// Zahltag der Nachzahlung laut Bescheid; `NULL` heißt „nach der Regel
  /// gerechnet“.
  TextColumn get zahlbarBis => text().map(const DatumConverter()).nullable()();

  /// Einmaliger Posten zum Bescheid, ohne `references`; `NULL` heißt „keiner
  /// angelegt“. Eine Nummer, zu der es keinen Posten gibt, zählt ebenso.
  IntColumn get abrechnungId => integer().nullable()();

  /// Tag, an dem die Schätzung festgehalten wurde; `NULL` heißt „keine
  /// Schätzung festgehalten“.
  TextColumn get schaetzungAm => text().map(const DatumConverter()).nullable()();

  /// Geschätzte Erstattung (positiv) oder Nachzahlung (negativ); `NULL` heißt
  /// „nicht festgehalten“.
  RealColumn get schaetzungErgebnis => real().nullable()();

  /// Geschätztes zu versteuerndes Einkommen; `NULL` heißt „nicht
  /// festgehalten“.
  RealColumn get schaetzungZve => real().nullable()();

  /// Geschätzte Einkommensteuer; `NULL` heißt „nicht festgehalten“.
  RealColumn get schaetzungEinkommensteuer => real().nullable()();

  /// Geschätzter Solidaritätszuschlag; `NULL` heißt „nicht festgehalten“.
  RealColumn get schaetzungSoli => real().nullable()();

  /// Geschätzte Kirchensteuer; `NULL` heißt „nicht festgehalten“.
  RealColumn get schaetzungKirchensteuer => real().nullable()();

  /// Geschätzte Abgeltungsteuer; `NULL` heißt „nicht festgehalten“.
  RealColumn get schaetzungAbgeltungsteuer => real().nullable()();

  /// Was bei der Schätzung schon gezahlt war; `NULL` heißt „nicht
  /// festgehalten“.
  RealColumn get schaetzungBereitsGezahlt => real().nullable()();

  /// Die Schätzung beruhte auf vorläufigem Lohn; `NULL` heißt „nein“ oder
  /// „keine Schätzung“. Ob Steuerwerte vorläufig waren, steht hier nicht.
  BoolColumn get schaetzungVorlaeufig => boolean().nullable()();

  /// '' heißt „keine Notiz“.
  TextColumn get notiz => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {steuerjahr, person};
}

/// Für ein Steuerjahr festgehaltene Angaben des Haushalts. Keine Zeile heißt:
/// Es gelten die Einstellungen und die Personen von heute. Eine Zeile ist
/// immer vollständig: Keine Spalte darf leer sein, keine hat eine Vorgabe.
@DataClassName('SteuerhaushaltZeile')
class Steuerhaushalte extends Table {
  /// Als einzige ganzzahlige Schlüsselspalte zugleich die Zeilennummer: Fehlt
  /// das Jahr beim Einfügen, meldet SQLite nichts, sondern vergibt selbst eine
  /// Zahl. Wer hier schreibt, muss es deshalb immer nennen.
  IntColumn get steuerjahr => integer()();

  /// „zusammen“, „einzeln“, „unverheiratet“ oder „allein“. Unbekanntes zählt
  /// wie keine Zeile.
  TextColumn get form => text()();

  /// Kinder mit Kindergeld; 0 heißt „keine“.
  IntColumn get kinder => integer()();

  /// Status der beiden Personen wie in [Personen]; auch bei „allein“ stehen
  /// beide da.
  TextColumn get status1 => text()();
  TextColumn get status2 => text()();

  /// Kirchensteuerpflicht der beiden Personen; auch bei „allein“ stehen beide
  /// da.
  BoolColumn get kirchensteuer1 => boolean()();
  BoolColumn get kirchensteuer2 => boolean()();

  /// „abgabe“: mit dem ersten Stand einer Erklärung des Jahres entstanden;
  /// „bewusst“: vom Nutzer festgehalten. Unbekanntes zählt wie „bewusst“,
  /// damit das Zurücknehmen nichts löscht.
  TextColumn get herkunft => text()();
  TextColumn get festgehaltenAm => text().map(const DatumConverter())();

  @override
  Set<Column> get primaryKey => {steuerjahr};
}

/// Weitere Angaben je Steuerjahr und Person neben den Lohnwerten in
/// [Steuerangaben]: Steuerklasse, Lohnersatz, mehrere Arbeitgeber, Freibetrag
/// und eigene Kapitalbeträge.
@DataClassName('SteuerpersonZeile')
class Steuerpersonen extends Table {
  IntColumn get steuerjahr => integer()();

  /// „Person 1“ oder „Person 2“. Unbekanntes zählt wie keine Zeile.
  TextColumn get person => text()();

  /// „I“, „II“, „III“, „IV“, „IV mit Faktor“, „V“ oder „VI“; `NULL` und
  /// Unbekanntes heißen „nicht angegeben“.
  TextColumn get steuerklasse => text().nullable()();

  /// `NULL` heißt „nicht angegeben“, 0 „ausdrücklich keiner“.
  RealColumn get lohnersatz => real().nullable()();

  /// Mehrere Arbeitgeber gleichzeitig; `NULL` heißt „nicht angegeben“ und
  /// zählt wie nein.
  BoolColumn get mehrereArbeitgeber => boolean().nullable()();

  /// Freibetrag beim Lohnsteuerabzug; `NULL` heißt „nicht angegeben“ und zählt
  /// wie nein.
  BoolColumn get freibetrag => boolean().nullable()();

  /// Eigene Kapitalerträge; `NULL` heißt „nicht angegeben“ – dann zählt der
  /// Anteil am Betrag des Haushalts, und zwar der Rest, wenn nur die andere
  /// Person einen eigenen Betrag hat.
  RealColumn get kapitalertraege => real().nullable()();

  /// Eigene einbehaltene Kapitalertragsteuer; `NULL` zählt wie bei
  /// [kapitalertraege], aber unabhängig davon.
  RealColumn get kapitalertragsteuer => real().nullable()();

  @override
  Set<Column> get primaryKey => {steuerjahr, person};
}

/// Vorauszahlungen ans Finanzamt. Bewusst ohne eindeutigen Schlüssel über
/// Jahr, Person und Fälligkeit: Eine nachträgliche Festsetzung kann auf
/// denselben Tag fallen.
@DataClassName('SteuervorauszahlungZeile')
class Steuervorauszahlungen extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Jahr, für das gezahlt wird; [faelligAm] darf danach liegen.
  IntColumn get steuerjahr => integer()();

  /// „Gemeinsam“, „Person 1“ oder „Person 2“. Unbekanntes zählt wie keine
  /// Zeile.
  TextColumn get person => text()();
  TextColumn get faelligAm => text().map(const DatumConverter())();
  RealColumn get einkommensteuer => real().withDefault(const Constant(0))();
  RealColumn get soli => real().withDefault(const Constant(0))();
  RealColumn get kirchensteuer => real().withDefault(const Constant(0))();

  /// `NULL` heißt „nicht abgehakt“.
  TextColumn get bezahltAm => text().map(const DatumConverter()).nullable()();

  /// Zugeordnete wiederkehrende Ausgabe, ohne `references`; `NULL` heißt
  /// „keine“.
  IntColumn get ausgabeId => integer().nullable()();

  /// '' heißt „keine Notiz“.
  TextColumn get notiz => text().withDefault(const Constant(''))();
}

/// Beantragte und bewilligte Sozialleistungen.
@DataClassName('BewilligungZeile')
class Bewilligungen extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// „wohngeld“, „kinderzuschlag“, „grundsicherungsgeld“ oder
  /// „grundsicherung_alter“.
  TextColumn get art => text()();

  /// Bewilligter Zeitraum; beide `NULL` heißt „kein bewilligter Zeitraum“.
  TextColumn get von => text().map(const DatumConverter()).nullable()();
  TextColumn get bis => text().map(const DatumConverter()).nullable()();

  /// Bewilligter Betrag im Monat; `NULL` heißt „nicht eingetragen“.
  RealColumn get betragMonat => real().nullable()();

  /// `NULL` heißt „kein Antrag eingetragen“.
  TextColumn get beantragtAm => text().map(const DatumConverter()).nullable()();

  /// `NULL` heißt „noch kein Bescheid“.
  TextColumn get bescheidVom => text().map(const DatumConverter()).nullable()();

  /// Zugeordnete wiederkehrende Einnahme, ohne `references`; `NULL` heißt
  /// „keine“.
  IntColumn get einnahmeId => integer().nullable()();

  /// '' heißt „keine Notiz“.
  TextColumn get notiz => text().withDefault(const Constant(''))();
}

/// Die Wohnungen und Häuser des Haushalts. Zähler und Abrechnungen der
/// Nebenkosten gehören zu genau einer Zeile. Die Umstellung legt die erste an
/// (siehe [AppDatenbank.ersteWohnungAnlegen]).
@DataClassName('ObjektZeile')
class Objekte extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Anzeigename. Ob es ihn schon gibt, prüft der Dialog.
  TextColumn get name => text()();

  /// „Miete“, „Eigenheim“ oder „Eigentumswohnung“. Unbekanntes zählt als
  /// Miete.
  TextColumn get wohnform => text().withDefault(const Constant('Miete'))();

  /// Quadratmeter; `NULL` heißt „nicht angegeben“.
  RealColumn get wohnflaeche => real().nullable()();

  /// Alle Personen in der Wohnung; `NULL` heißt „nicht angegeben“.
  IntColumn get personen => integer().nullable()();

  /// Anteil des Haushalts am Eigentum, über 0 bis 1; `NULL` heißt „gehört
  /// ganz dem Haushalt“. Nur bei Eigentum.
  RealColumn get quote => real().nullable()();

  /// Eigene und gesamte Miteigentumsanteile; `NULL` heißt „nicht
  /// hinterlegt“. Vorgabe für neue Abrechnungen.
  RealColumn get meaEigen => real().nullable()();
  RealColumn get meaGesamt => real().nullable()();

  /// Ob der Haushalt selbst darin wohnt; `NULL` heißt „ja“.
  BoolColumn get selbstBewohnt => boolean().nullable()();

  /// Die hauptsächlich bewohnte Wohnung; höchstens eine Zeile trägt „ja“.
  BoolColumn get hauptwohnung => boolean().withDefault(const Constant(false))();

  /// Miete mit Pauschale; `NULL` heißt „Vorauszahlung mit Abrechnung“.
  BoolColumn get nebenkostenPauschale => boolean().nullable()();

  /// Erster Tag; `NULL` heißt „nicht eingetragen“.
  TextColumn get eingezogenAm => text().map(const DatumConverter()).nullable()();

  /// Letzter Tag (Auszug, Verkauf); `NULL` heißt „läuft“.
  TextColumn get beendetAm => text().map(const DatumConverter()).nullable()();

  /// Reihenfolge, geordnet nach (position, id).
  IntColumn get position => integer().withDefault(const Constant(0))();

  // Verweise ohne `references`: Gibt es den Eintrag nicht mehr, gilt die
  // Zahlung als nicht verbunden. Höchstens einer der beiden ist gesetzt.

  /// Vertrag, der Miete oder Hausgeld trägt; `NULL` heißt „nicht verbunden“.
  IntColumn get zahlungVertragId => integer().nullable()();

  /// Ausgabe, die Miete oder Hausgeld trägt; `NULL` heißt „nicht verbunden“.
  IntColumn get zahlungAusgabeId => integer().nullable()();
}

/// Namen der Auswahllisten in [Listenwerte].
abstract final class Listen {
  static const kategorienEinnahmen = 'kategorien_einnahmen';
  static const kategorienAusgaben = 'kategorien_ausgaben';
  static const vertragsstatus = 'vertragsstatus';
  static const kostenarten = 'kostenarten';
  static const buchungstypen = 'buchungstypen';
  static const zahlungsarten = 'zahlungsarten';
  static const personenstatus = 'personenstatus';
  static const kreditverwendungen = 'kreditverwendungen';
}

/// Schlüssel in [Einstellungen] mit ihren Vorgabewerten (Blatt Einstellungen).
enum Einstellung {
  planjahr('planjahr', null),
  anfangssaldo('anfangssaldo', '0'),
  warnfristTage('warnfrist_tage', '60'),
  sparzielMonat('sparziel_monat', '0'),
  ableseintervallTage('ableseintervall_tage', '35'),
  notgroschenMonate('notgroschen_monate', '3'),
  toleranzZahlungTage('toleranz_zahlung_tage', '7'),

  /// Wie viele Monate die Terminliste vorausschaut (Blatt Termine & Fristen).
  terminVorschauMonate('termin_vorschau_monate', '24'),

  /// Angenommene Inflation pro Jahr in Prozent (Blatt Mehrjahresübersicht).
  inflationProzent('inflation_prozent', '2.2'),

  /// Jahr, zu dessen Wechsel die Checkliste gehört; leer: das Planjahr.
  /// Gesetzt wird es beim Jahresabschluss, damit die Liste nach dem Wechsel
  /// des Planjahres beim abgeschlossenen Jahr bleibt.
  checklisteJahr('checkliste_jahr', ''),

  /// Jahr der Steuerschätzung; leer: das Planjahr. So bleibt das alte Jahr
  /// nach dem Jahreswechsel wählbar, bis seine Erklärung abgegeben ist.
  steuerjahr('steuerjahr', ''),

  /// Ob Windows an Termine und Fristen erinnert: „ja“ oder „nein“.
  benachrichtigungen('benachrichtigungen', 'ja'),

  /// So viele Tage vor einem Termin kommt die erste Erinnerung; 0: nur am
  /// Tag selbst.
  benachrichtigungVorlaufTage('benachrichtigung_vorlauf_tage', '7'),

  /// Volle Stunde (0–23), zu der Windows erinnert.
  benachrichtigungStunde('benachrichtigung_stunde', '9'),

  /// Kinder mit Kindergeld (`AnzahlKinder`).
  anzahlKinder('anzahl_kinder', '0'),

  /// Zusammenveranlagung von Ehe- oder Lebenspartnern (`Zusammen`): „ja“
  /// oder „nein“.
  zusammenveranlagung('zusammenveranlagung', 'ja'),

  /// Wie der Haushalt ohne Zusammenveranlagung abgibt: „allein“,
  /// „unverheiratet“ oder „einzeln“; leer: abgeleitet.
  haushaltsform('haushaltsform', ''),

  /// So viele Sicherungen bleiben je Ordner liegen.
  sicherungenAnzahl('sicherungen_anzahl', '14'),

  /// Zweiter Ordner für die Sicherungen; leer: keiner.
  sicherungZweitordner('sicherung_zweitordner', ''),

  /// Zeitpunkt der jüngsten Sicherung, die im zweiten Ordner liegt
  /// (`toIso8601String`, Ortszeit); leer: noch nie.
  sicherungZweitordnerZuletzt('sicherung_zweitordner_zuletzt', ''),

  /// Bericht der letzten Umstellung als JSON, bis die App ihn gemeldet hat;
  /// leer: nichts zu melden.
  umstellungsbericht('umstellungsbericht', ''),

  /// Schemastand, für den „Daten prüfen“ zuletzt von selbst gelaufen ist;
  /// kleiner als der heutige heißt: seit dem Update noch nicht geprüft.
  datenGeprueftStand('daten_geprueft_stand', '0'),

  /// Jahr, dessen Stand zum 31.12. die App schon von selbst festgehalten oder
  /// vorgefunden hat; leer: noch keines. So kommt ein Stand, den jemand danach
  /// gelöscht hat, nicht beim nächsten Start wieder.
  jahresendstandJahr('jahresendstand_jahr', ''),

  /// Der Stand vor dem letzten Jahresabschluss als JSON, damit er sich
  /// zurücknehmen lässt; leer: nichts zurückzunehmen.
  abschlussVorher('abschluss_vorher', ''),

  /// Höchste Nummer der Parameterlieferung, die eingespielt ist. Was eine
  /// Lieferung bis zu dieser Nummer brachte, kommt nie wieder – auch nicht,
  /// wenn der Nutzer es gelöscht hat. 1: der Stand 2026 aus dem Anlegen.
  parameterLieferung('parameter_lieferung', '1'),

  /// Höchste Parameterlieferung, deren Übersicht der Nutzer gesehen hat.
  parameterLieferungGemeldet('parameter_lieferung_gemeldet', '1'),

  /// Wahl der Vorab-Erinnerung je Gruppe von Terminen; leer: jede Gruppe wie
  /// [benachrichtigungVorlaufTage]. Den Text liest und schreibt nur die
  /// Planung der Erinnerungen.
  benachrichtigungJeGruppe('benachrichtigung_je_gruppe', ''),

  /// Höchste Nummer, die je an eine Abrechnung der Nebenkosten ging. Eine
  /// gelöschte Nummer kommt nicht wieder.
  nebenkostenHoechsteNr('nebenkosten_hoechste_nr', '0'),

  /// Auswahl in „Zähler & Nebenkosten“. Leer: Vorauswahl (die hauptsächlich
  /// bewohnte, sonst die erste laufende); `alle`: alle; sonst `Objekte.id`.
  zaehlerObjekt('zaehler_objekt', ''),

  /// Anteile der zehn Heizmonate in Tausendsteln, mit Strichpunkt; leer: die
  /// Werte der App.
  heizungMonatsanteile('heizung_monatsanteile', ''),

  /// Kennungen der ausgeblendeten Vorschläge; leer: keine.
  vorschlaegeAusgeblendet('vorschlaege_ausgeblendet', ''),

  /// Planjahr, ab dem Mietenstufe und Freibetrag des Wohngelds bestätigt sind;
  /// leer: noch nie bestätigt.
  wohngeldGeprueftAb('wohngeld_geprueft_ab', ''),

  /// Tag `JJJJ-MM-TT`, ab dem ein nicht abgehakter einmaliger Posten nach
  /// seiner Fälligkeit als überfällig gilt; was davor fällig war, gilt als
  /// erledigt. Angelegt mit dem Tag, an dem die App die Datenbank öffnet und
  /// den Wert noch nicht findet; danach ändert ihn die App nicht mehr.
  einmaligOffenAb('einmalig_offen_ab', null);

  const Einstellung(this.schluessel, this.vorgabe);

  final String schluessel;

  /// `null`: Die Vorgabe hängt vom Tag ab, an dem der Wert angelegt wird –
  /// beim Planjahr dessen Jahr, beim Tag „offen ab“ der Tag selbst (siehe
  /// [AppDatenbank.vorgabeAmTag]).
  final String? vorgabe;
}

/// Die Datenbank stammt aus einer neueren Version der App und wird nicht
/// geöffnet.
class NeuereDatenbank implements Exception {
  const NeuereDatenbank(this.stand, this.erwartet);

  /// Stand des Schemas in der Datei.
  final int stand;

  /// Stand, den diese Version der App kennt.
  final int erwartet;

  @override
  String toString() => 'Die Datenbank hat den Stand $stand; diese Version der App kennt nur '
      'den Stand $erwartet.';
}

@DriftDatabase(tables: [
  Einnahmen,
  Ausgaben,
  Vertraege,
  Einnahmenstaende,
  Ausgabenstaende,
  Beitragsaenderungen,
  Kredite,
  Zahlungen,
  Buchungen,
  Termine,
  Abrechnungen,
  Budgets,
  Budgetstaende,
  Vermoegenspositionen,
  Sparziele,
  Vermoegensstaende,
  Zaehler,
  Zaehlerstaende,
  Preisstaende,
  Preisbestandteile,
  Zaehlergutschriften,
  Lieferungen,
  Zaehlerabrechnungen,
  Nebenkosteneckdaten,
  Nebenkostenpositionen,
  Baufinanzierungen,
  Jahre,
  ErledigteAufgaben,
  Steuerbelege,
  Steuerangaben,
  Steuerjahre,
  Rentenangaben,
  Rentenanpassungen,
  Zuschussangaben,
  Szenarioangaben,
  Versicherungen,
  Stichworte,
  Importzeilen,
  Personen,
  Intervalle,
  Listenwerte,
  Einstellungen,
  Parameterwerte,
  Konten,
  Kontoabgleiche,
  Importlaeufe,
  Importverlauf,
  ErledigteTermine,
  Steuererklaerungen,
  Steuerhaushalte,
  Steuerpersonen,
  Steuervorauszahlungen,
  Bewilligungen,
  Objekte,
])
class AppDatenbank extends _$AppDatenbank {
  AppDatenbank(super.e, {DateTime Function()? uhr}) : _uhr = uhr ?? DateTime.now;

  /// Die Datei `finanzplanung.sqlite` im Datenordner, den [ordner] beim
  /// Öffnen nennt (siehe `Speicherortdienst`). Gefragt wird erst mit der
  /// ersten Abfrage, und eine Absage kommt nur bei ihr an – sonst fragte
  /// schon das Anlegen der Verbindung, und die Absage bliebe als Fehler
  /// liegen, den niemand abwartet.
  AppDatenbank.standard({required Future<String> Function() ordner, DateTime Function()? uhr})
      : _uhr = uhr ?? DateTime.now,
        super(LazyDatabase(() async {
          final verzeichnis = await ordner();
          return driftDatabase(
            name: 'finanzplanung',
            native: DriftNativeOptions(databaseDirectory: () async => verzeichnis),
          );
        }));

  /// Woher das Öffnen den heutigen Tag nimmt – für Einstellungen, deren
  /// Vorgabe vom Tag abhängt. Tests setzen eine feste Uhr.
  final DateTime Function() _uhr;

  /// Stand des Schemas; SQLite führt ihn in der Datei als `user_version`.
  static const schema = 23;

  @override
  int get schemaVersion => schema;

  Umstellungsbericht? _umstellung;

  /// Die Umstellung, die diese Verbindung beim Öffnen begonnen hat – auch eine
  /// gescheiterte. `null`, wenn nichts umzustellen war.
  Umstellungsbericht? get umstellung => _umstellung;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          // In einem Zug: Einzeln bestätigt braucht jede Tabelle ihren eigenen
          // Schreibvorgang auf der Platte – der erste Start dauerte so Minuten.
          await transaction(() async {
            await m.createAll();
            await _grunddatenAnlegen();
          });
        },
        // Regeln für jeden neuen Schritt (die Schritte bis Stand 22 sind
        // veröffentlicht und bleiben, wie sie sind):
        // - Tabellen und Spalten nur über [tabelleAnlegen] und [spalteAnlegen],
        //   nie direkt über `m.createTable` / `m.addColumn`. Dann ist gleich,
        //   von welchem Stand jemand kommt, und Sonderfälle wie `von == 8`
        //   entfallen.
        // - Jeder Schritt steht in `if (von < N)`. Alle laufen im einen Zug
        //   unten, der neue Stand wird am Ende desselben Zugs geschrieben.
        // - Daten umziehen muss wiederholbar sein: erst nachsehen, ob es schon
        //   geschehen ist (wie in [_zaehlerAufPreisverlauf]).
        // - Ein neuer Wert einer festen Liste ([festeListen]) oder ein neues
        //   Intervall gehört nur in die Vorgabe; die App trägt ihn beim Öffnen
        //   nach. Eine neue Vorgabe-Kategorie kommt als Schritt über
        //   [listenwertAnhaengen] – beim Öffnen nie, sonst käme eine gelöschte
        //   Kategorie bei jedem Start zurück.
        // - Die feste Liste `buchungstypen` führt nur die Typen der Mappe
        //   („Einnahme“, „Ausgabe“). Die Typen, die die App zusätzlich kennt
        //   (Erstattung, Umbuchung), stehen als Konstanten in
        //   `lib/data/buchungen_repository.dart` und nie in [festeListen].
        // - Neue Werte von Steuer- und Sozialparametern sind kein Schritt: Sie
        //   kommen als neue Lieferung in `lib/data/seed/parameterlieferungen.dart`.
        // - Zu jedem neuen Stand gehört ein Altstand unter
        //   `test/fixtures/schema` (siehe README).
        // - Eine neue Spalte an [zaehler] gehört auch in
        //   [neueZaehlerspaltenBeimNeubau]. Nur diese Stelle eines alten
        //   Schritts wächst mit, weil sie die Tabelle in heutiger Form baut.
        // - Neue Spalten stehen in alten Zeilen leer. Ausnahmen sind nur die
        //   Zuordnungen zur ersten Wohnung und zur ersten Abrechnung.
        onUpgrade: (m, von, nach) async {
          // drift ruft auch bei einem höheren Stand hierher. Kein Schritt
          // griffe, und der Stand würde zurückgesetzt – die Datei hätte
          // danach einen Aufbau, den diese Version nicht kennt.
          if (von > nach) throw NeuereDatenbank(von, nach);
          // Erst die Kopie, dann alle Schritte in einem Zug: Bricht die
          // Umstellung ab, bleibt die Datei so, wie sie vorher war.
          final kopie = await _kopiereVorUmstellung(von);
          final bericht = _umstellung = Umstellungsbericht(
            von: von,
            nach: nach,
            kopie: kopie.name,
            ohneKopie: kopie.grund,
          );
          // Die Prüfung der Fremdschlüssel ist aus und muss es während der
          // Umstellung bleiben: In einer Transaktion ließe sie sich für
          // `alterTable` nicht abschalten.
          await transaction(() async {
            // Version 2: Monatsbudgets (Modul Budget).
            if (von < 2) await m.createTable(budgets);
            // Version 3: Vermögen, Sparziele und Vermögensverlauf.
            if (von < 3) {
              await m.createTable(vermoegenspositionen);
              await m.createTable(sparziele);
              await m.createTable(vermoegensstaende);
            }
            // Version 4: Zähler und Ablesungen.
            if (von < 4) {
              await m.createTable(zaehler);
              await m.createTable(zaehlerstaende);
            }
            // Version 5: Nebenkostenabrechnung.
            if (von < 5) {
              await m.createTable(nebenkosteneckdaten);
              await m.createTable(nebenkostenpositionen);
            }
            // Version 6: Baufinanzierung.
            if (von < 6) await m.createTable(baufinanzierungen);
            // Version 7: Jahresabschluss – Mehrjahresübersicht und Checkliste.
            if (von < 7) {
              await m.createTable(jahre);
              await m.createTable(erledigteAufgaben);
            }
            // Version 8: Steuer – Belege, Lohnangaben, Kapitalerträge und Renten.
            if (von < 8) {
              await m.createTable(steuerbelege);
              await m.createTable(steuerangaben);
              await m.createTable(steuerjahre);
              await m.createTable(rentenangaben);
            }
            // Version 9: Rente – Wunscheinkommen und Annahmen zur Versorgungslücke.
            // Wer von einer älteren Version kommt, hat die Tabelle eben vollständig angelegt.
            if (von == 8) {
              await m.addColumn(rentenangaben, rentenangaben.wunscheinkommen);
              await m.addColumn(rentenangaben, rentenangaben.rentendauerJahre);
              await m.addColumn(rentenangaben, rentenangaben.rendite);
              await m.addColumn(rentenangaben, rentenangaben.angespart);
            }
            // Version 10: Zuschüsse – Haushalt, Wohnung und Szenario.
            if (von < 10) await m.createTable(zuschussangaben);
            // Version 11: Szenarien – Annahmen, Mehr-/Minderausgaben und eigenes Szenario.
            if (von < 11) await m.createTable(szenarioangaben);
            // Version 12: Versicherungscheck – Bedarfsliste mit den üblichen Versicherungen.
            if (von < 12) {
              await m.createTable(versicherungen);
              await bedarfslisteAnlegen();
            }
            // Version 13: Kontoimport – Stichwörter und eingelesene Buchungen.
            if (von < 13) {
              await m.createTable(stichworte);
              await m.createTable(importzeilen);
              await stichwortlisteAnlegen();
            }
            // Version 14: Rentenanpassungen – Monatsrenten ab einem Monat.
            if (von < 14) await m.createTable(rentenanpassungen);
            // Version 15: Preisverlauf, Vorräte mit Lieferungen, Gutschriften,
            // Abrechnungen und Zählerwechsel.
            if (von < 15) await _zaehlerAufPreisverlauf(m);
            // Version 16: Liquide Mittel, Kontostand, Sparziele und die Kennzeichnung
            // „automatisch“ am festgehaltenen Monatsstand.
            if (von < 16) {
              final t = vermoegensstaende;
              await spalteAnlegen(m, t, t.liquide);
              await spalteAnlegen(m, t, t.kontostand);
              await spalteAnlegen(m, t, t.sparziele);
              await spalteAnlegen(m, t, t.automatischAm);
            }
            // Version 17: Jahresblatt – Plan, Ist und Quelle, Kontostand, Stand zum
            // 31.12. und vorläufige Ergebnisse je abgeschlossenem Jahr.
            if (von < 17) {
              final t = jahre;
              await spalteAnlegen(m, t, t.planEinnahmen);
              await spalteAnlegen(m, t, t.planAusgaben);
              await spalteAnlegen(m, t, t.planAbrechnungen);
              await spalteAnlegen(m, t, t.istEinnahmen);
              await spalteAnlegen(m, t, t.istAusgaben);
              await spalteAnlegen(m, t, t.istMonate);
              await spalteAnlegen(m, t, t.quelle);
              await spalteAnlegen(m, t, t.istMaske);
              await spalteAnlegen(m, t, t.werteVonHand);
              await spalteAnlegen(m, t, t.tilgung);
              await spalteAnlegen(m, t, t.versicherungsbeitraege);
              await spalteAnlegen(m, t, t.liquide);
              await spalteAnlegen(m, t, t.sparzieleAngespart);
              await spalteAnlegen(m, t, t.anfangssaldo);
              await spalteAnlegen(m, t, t.kontostandPlan);
              await spalteAnlegen(m, t, t.kontostandIst);
              await spalteAnlegen(m, t, t.standZum);
              await spalteAnlegen(m, t, t.abgeschlossenAm);
              await spalteAnlegen(m, t, t.steuerSchaetzung);
              await spalteAnlegen(m, t, t.steuerVorlaeufig);
              await spalteAnlegen(m, t, t.nebenkostenSchaetzung);
              await spalteAnlegen(m, t, t.nebenkostenVorlaeufig);
            }
            // Version 18: Betragsverlauf der Einnahmen und Ausgaben, Beitragsverlauf
            // der Verträge; am Vertrag Ende, Notiz, „jederzeit kündbar“, „Frist
            // geprüft bis“, Kündigungsfrist in Tagen, Beginn des Vertragsjahrs und
            // erlaubte Abweichung beim Betrag.
            if (von < 18) {
              await tabelleAnlegen(m, einnahmenstaende);
              await tabelleAnlegen(m, ausgabenstaende);
              await tabelleAnlegen(m, beitragsaenderungen);
              final t = vertraege;
              await spalteAnlegen(m, t, t.endetAm);
              await spalteAnlegen(m, t, t.notiz);
              await spalteAnlegen(m, t, t.jederzeitKuendbar);
              await spalteAnlegen(m, t, t.fristGeprueftBis);
              await spalteAnlegen(m, t, t.kuendigungsfristTage);
              await spalteAnlegen(m, t, t.laufzeitAb);
              await spalteAnlegen(m, t, t.betragstoleranz);
            }
            // Version 19: Budgetverlauf (Budgetänderungen je Kategorie) und am
            // Stichwort gemerkter Vertrag oder Kredit.
            if (von < 19) {
              await tabelleAnlegen(m, budgetstaende);
              final t = stichworte;
              await spalteAnlegen(m, t, t.zahlungsart);
              await spalteAnlegen(m, t, t.zuordnung);
            }
            // Version 20: Mehrere Konten – Konten, Abgleiche, Einlesevorgänge und
            // Importverlauf; Konto, Gegenkonto, Zielkonto, Eingang, Typ und
            // Kategorie vor dem Umstellen, Quelle des Kontostands und die Merkmale
            // am Stichwort als leere Spalten. Einzige neue Zeile: das Konto aus der
            // Umstellung, in der eigenen neuen Tabelle (wie die Schritte 12, 13, 15).
            if (von < 20) {
              await tabelleAnlegen(m, konten);
              await tabelleAnlegen(m, kontoabgleiche);
              await tabelleAnlegen(m, importlaeufe);
              await tabelleAnlegen(m, importverlauf);
              await spalteAnlegen(m, ausgaben, ausgaben.zielkontoId);
              await spalteAnlegen(m, vertraege, vertraege.zielkontoId);
              final z = zahlungen;
              await spalteAnlegen(m, z, z.kontoId);
              await spalteAnlegen(m, z, z.zufluss);
              final b = buchungen;
              await spalteAnlegen(m, b, b.kontoId);
              await spalteAnlegen(m, b, b.gegenkontoId);
              await spalteAnlegen(m, b, b.vorherTyp);
              await spalteAnlegen(m, b, b.vorherKategorie);
              await spalteAnlegen(m, vermoegenspositionen, vermoegenspositionen.kontoId);
              await spalteAnlegen(m, jahre, jahre.kontostandQuelle);
              final s = stichworte;
              await spalteAnlegen(m, s, s.gegenkontoId);
              await spalteAnlegen(m, s, s.nurText);
              await spalteAnlegen(m, s, s.keinUebertrag);
              final i = importzeilen;
              await spalteAnlegen(m, i, i.kontoId);
              await spalteAnlegen(m, i, i.gegenkontoManuell);
              await spalteAnlegen(m, i, i.importlaufId);
              await bestandskontoAnlegen();
            }
            // Stand 21: Termine – der Verlauf der erledigten Termine; an den
            // eigenen Terminen Wiederholung (Monate, bis) und Notiz, an den
            // einmaligen Posten „bezahlt am“ und der tatsächliche Betrag, alle
            // als leere Spalten. Keine neue Zeile.
            if (von < 21) {
              await tabelleAnlegen(m, erledigteTermine);
              final t = termine;
              await spalteAnlegen(m, t, t.wiederholenMonate);
              await spalteAnlegen(m, t, t.wiederholenBis);
              await spalteAnlegen(m, t, t.notiz);
              final a = abrechnungen;
              await spalteAnlegen(m, a, a.bezahltAm);
              await spalteAnlegen(m, a, a.istBetrag);
            }
            // Stand 22: Steuererklärungen mit Abgabe und Bescheid, Angaben des
            // Haushalts und der Personen je Steuerjahr, Vorauszahlungen ans
            // Finanzamt und Bewilligungen; dazu leere Spalten an Lohnangaben,
            // Steuerbelegen, Eckdaten der Nebenkosten und Personen. Keine neue
            // Zeile; Haken an der Steuererklärung bleiben, wo sie sind.
            if (von < 22) {
              await tabelleAnlegen(m, steuererklaerungen);
              await tabelleAnlegen(m, steuerhaushalte);
              await tabelleAnlegen(m, steuerpersonen);
              await tabelleAnlegen(m, steuervorauszahlungen);
              await tabelleAnlegen(m, bewilligungen);
              await spalteAnlegen(m, steuerangaben, steuerangaben.vorlaeufig);
              final b = steuerbelege;
              await spalteAnlegen(m, b, b.herkunft);
              await spalteAnlegen(m, b, b.nebenkostenNr);
              await spalteAnlegen(m, b, b.zeitraumVon);
              await spalteAnlegen(m, b, b.zeitraumBis);
              await spalteAnlegen(m, b, b.steuerjahr);
              await spalteAnlegen(m, b, b.buchungId);
              await spalteAnlegen(m, b, b.zahlungId);
              final n = nebenkosteneckdaten;
              await spalteAnlegen(m, n, n.abrechnungNr);
              await spalteAnlegen(m, n, n.paragraf35aFestgehaltenAm);
              await spalteAnlegen(m, personen, personen.elterneigenschaft);
            }
            // Stand 23: Wohnungen und Häuser. Zähler und Abrechnungen der
            // Nebenkosten gehören zu einer Wohnung, Kostenpositionen zu einer
            // Abrechnung; dazu leere Spalten. Alles Vorhandene kommt zur
            // ersten Wohnung und zur ersten Abrechnung.
            if (von < 23) {
              await tabelleAnlegen(m, objekte);
              final n = nebenkosteneckdaten;
              final p = nebenkostenpositionen;
              final r = zaehlerabrechnungen;
              final neueSpalten = <(TableInfo, List<GeneratedColumn>)>[
                (n, [
                  n.objektId,
                  n.art,
                  n.berichtigtId,
                  n.abrechnungVom,
                  n.zahlungsziel,
                  n.beglichenAm,
                  n.beschlussAm,
                  n.faelligLautBeschluss,
                  n.vorauszahlungSumme,
                  n.vorauszahlungAngerechnet,
                  n.vorauszahlungRuecklage,
                  n.ergebnisLautAbrechnung,
                  n.quote,
                  n.mitQuote,
                  n.meaEigen,
                  n.meaGesamt,
                  n.nutzungVon,
                  n.nutzungBis,
                  n.zeitanteilArt,
                  n.paragraf35aGetragenHaushaltsnah,
                  n.paragraf35aGetragenHandwerker,
                  n.einwendungAm,
                  n.einwendungNotiz,
                  n.erledigtAm,
                  n.erledigtNotiz,
                  n.einsichtVerlangtAm,
                  n.einsichtGenommenAm,
                  n.verbrauchsanteilHeizung,
                  n.verbrauchsanteilWarmwasser,
                  n.verbrauchGeschaetzt,
                  n.kuerzungNichtNachVerbrauch,
                  n.kuerzungNichtFernablesbar,
                  n.kuerzungOhneInformation,
                  n.co2MengeKg,
                  n.co2Kosten,
                  n.co2AnteilGenannt,
                  n.co2StufeGenannt,
                  n.co2GrundlagenGenannt,
                ]),
                (p, [
                  p.eckdatenId,
                  p.katalog,
                  p.eigenerWert,
                  p.gesamtwert,
                  p.massEinheit,
                  p.anteilLautAbrechnung,
                  p.teil,
                  p.zeitanteil,
                  p.heizkosten,
                ]),
                (zaehler, zaehlerspaltenAusStand23),
                (zaehlerstaende, [
                  zaehlerstaende.ablesart,
                  zaehlerstaende.stand2,
                  zaehlerstaende.neuerStand2,
                  zaehlerstaende.stand3,
                  zaehlerstaende.neuerStand3,
                ]),
                (preisstaende, [
                  preisstaende.abschlaegeJahr,
                  preisstaende.mitgeteiltAm,
                ]),
                (preisbestandteile, [
                  preisbestandteile.zaehlwerk,
                  preisbestandteile.ohneAbzugszaehler,
                ]),
                (r, [
                  r.quote,
                  r.rechnungAm,
                  r.erhaltenAm,
                  r.zahlungsziel,
                  r.guthabenVerwendung,
                  r.co2MengeKg,
                  r.co2Kosten,
                  r.anfangsstand2,
                  r.endstand2,
                  r.anfangsstand3,
                  r.endstand3,
                ]),
                (lieferungen, [
                  lieferungen.rechnungAm,
                  lieferungen.co2MengeKg,
                  lieferungen.co2Kosten,
                ]),
                (abrechnungen, [
                  abrechnungen.herkunft,
                  abrechnungen.herkunftKennung,
                  abrechnungen.herkunftBetrag,
                  abrechnungen.herkunftFaelligAm,
                ]),
                (rentenangaben, [
                  rentenangaben.gesetzlicheEinnahmeId,
                  rentenangaben.betriebsEinnahmeId,
                  rentenangaben.privateEinnahmeId,
                ]),
                (vertraege, [vertraege.objektId]),
                (ausgaben, [ausgaben.objektId]),
              ];
              for (final (tabelle, spalten) in neueSpalten) {
                for (final spalte in spalten) {
                  await spalteAnlegen(m, tabelle, spalte);
                }
              }
              await ersteWohnungAnlegen();
              for (final tabelle in ['zaehler', 'nebenkosteneckdaten']) {
                await customStatement(
                  'UPDATE $tabelle SET objekt_id = (SELECT MIN(id) FROM objekte) '
                  'WHERE objekt_id IS NULL',
                );
              }
              await customStatement(
                'UPDATE nebenkostenpositionen SET eckdaten_id = 1 WHERE eckdaten_id IS NULL',
              );
            }
            // Mit im selben Zug: Umgestellt heißt, der Bericht liegt vor.
            await merkeUmstellungsbericht(bericht);
            // Der Stand gehört zum selben Zug. drift schreibt ihn erst nach
            // `beforeOpen` – endete die App dazwischen, liefe alles noch einmal.
            await customStatement('PRAGMA user_version = $nach');
          });
        },
        // Bei jedem Öffnen, auch nach `onCreate` und nach einer Umstellung. An
        // einer vollständigen Datenbank ändert das nichts. Die Parameter zuletzt:
        // Sie lesen die Marke, die `_einstellungenErgaenzen` erst anlegt.
        beforeOpen: (details) async {
          await batch((b) {
            _einstellungenErgaenzen(b);
            _grunddatenErgaenzen(b);
          });
          await spieleParameterlieferungenEin(this, neu: details.wasCreated);
        },
      );

  /// So viele Kopien entstehen höchstens an einem Tag vor derselben
  /// Umstellung – sonst wüchse ihre Zahl mit jedem Start, an dem sie scheitert.
  static const kopienJeTag = 3;

  /// Pfad der Kopie, die vor der Umstellung vom Stand [von] in [ordner]
  /// entsteht: mit Stand und Tag im Namen. `null`, wenn es von diesem Tag
  /// schon [kopienJeTag] gibt.
  static String? umstellungskopie(String ordner, int von, DateTime tag) {
    String zwei(int n) => n.toString().padLeft(2, '0');
    final stamm = 'finanzplanung-vor-update-schema$von-'
        '${tag.year}-${zwei(tag.month)}-${zwei(tag.day)}';
    for (var nr = 1; nr <= kopienJeTag; nr++) {
      final name = nr == 1 ? '$stamm.sqlite' : '$stamm-$nr.sqlite';
      final pfad = '$ordner${Platform.pathSeparator}$name';
      if (FileSystemEntity.typeSync(pfad) == FileSystemEntityType.notFound) return pfad;
    }
    return null;
  }

  /// Pfad der Datei, in der die Datenbank liegt; `null` bei einer Datenbank
  /// im Arbeitsspeicher.
  Future<String?> dateipfad() async {
    final datei = (await customSelect('PRAGMA database_list').get())
        .where((z) => z.read<String>('name') == 'main')
        .map((z) => z.readNullable<String>('file') ?? '')
        .firstOrNull;
    return datei == null || datei.isEmpty ? null : datei;
  }

  /// Was SQLite an der Datei der Datenbank bemängelt, eine Meldung je Zeile
  /// der Prüfung; leer, wenn sie in Ordnung ist. Scheitert schon die Prüfung,
  /// geht der Fehler an den Aufrufer – ob er einen Schaden meldet oder nur,
  /// dass die Datei gerade nicht zu lesen ist, sagt [meldetSchaden].
  /// [gruendlich] und [datenbank] wie bei [unbeschaedigt].
  Future<List<String>> dateifehler({bool gruendlich = true, String datenbank = 'main'}) async {
    final pruefung = gruendlich ? 'integrity_check' : 'quick_check';
    final zeilen = await customSelect('PRAGMA $datenbank.$pruefung').get();
    final meldungen = [for (final z in zeilen) '${z.data.values.single}'];
    // In Ordnung ist die Datei nur mit genau dieser einen Antwort.
    if (meldungen.length == 1 && meldungen.single == 'ok') return const [];
    return meldungen.isEmpty ? ['Die Prüfung hat nichts geantwortet.'] : meldungen;
  }

  /// Ob SQLite an der Datei der Datenbank nichts auszusetzen hat. [gruendlich]
  /// sieht auch nach, ob Tabellen und ihre Suchverzeichnisse zusammenpassen;
  /// ohne das geht es bei einer großen Datenbank schneller. [datenbank] nennt
  /// statt der eigenen Datei eine angehängte, siehe [mitAngehaengter].
  ///
  /// `false` heißt: Die Datei ist beschädigt – die Prüfung hat Fehler
  /// gemeldet, oder SQLite hat die Datei mit einem Schaden abgewiesen
  /// ([meldetSchaden]). Lässt sich die Prüfung aus einem anderen Grund nicht
  /// ausführen, etwa weil ein anderes Programm die Datei gerade sperrt, geht
  /// der Fehler unverändert an den Aufrufer: Über den Zustand der Datei sagt
  /// er nichts, und wer „beschädigt“ meldet, verleitet zum Zurückholen einer
  /// Sicherung.
  Future<bool> unbeschaedigt({bool gruendlich = true, String datenbank = 'main'}) async {
    try {
      return (await dateifehler(gruendlich: gruendlich, datenbank: datenbank)).isEmpty;
    } catch (fehler) {
      if (meldetSchaden(fehler)) return false;
      rethrow;
    }
  }

  /// Ob [fehler] die Meldung von SQLite ist, dass die Datei beschädigt
  /// (SQLITE_CORRUPT) oder gar keine Datenbank (SQLITE_NOTADB) ist. So
  /// scheitert schon das Öffnen, wenn eine Seite zerstört ist, die die App
  /// beim Start liest. `false` heißt nur, dass [fehler] keinen Schaden meldet –
  /// etwa eine gesperrte Datei; heil ist sie damit nicht erwiesen. Die
  /// Ausnahme kann verpackt ankommen (aus der Verbindung im Hintergrund) –
  /// geprüft wird deshalb der Code in ihrem Text.
  static bool meldetSchaden(Object fehler) {
    for (final treffer in RegExp(r'SqliteException\((\d+)\)').allMatches('$fehler')) {
      // Die erweiterten Codes tragen den Grundcode in den unteren acht Bits.
      final code = int.parse(treffer.group(1)!) & 0xff;
      if (code == _sqliteCorrupt || code == _sqliteNotadb) return true;
    }
    return false;
  }

  static const _sqliteCorrupt = 11;
  static const _sqliteNotadb = 26;

  /// Hängt die Datenbankdatei [pfad] für die Dauer von [arbeit] an diese
  /// Verbindung und nimmt sie danach wieder ab – auch wenn [arbeit] scheitert.
  /// [arbeit] bekommt den Namen, unter dem die Tabellen der Datei zu erreichen
  /// sind (`name.tabelle`). Nicht in einer Transaktion und nicht ineinander
  /// aufrufen.
  Future<T> mitAngehaengter<T>(String pfad, Future<T> Function(String name) arbeit) async {
    const name = 'angehaengt';
    // Eine Datei, die es nicht gibt, legte SQLite beim Anhängen leer an.
    if (!File(pfad).existsSync()) throw FileSystemException('Die Datei gibt es nicht', pfad);
    await customStatement("ATTACH DATABASE '${pfad.replaceAll("'", "''")}' AS $name");
    try {
      return await arbeit(name);
    } finally {
      try {
        await customStatement('DETACH DATABASE $name');
      } on Exception {
        // Dann bleibt sie hängen, bis die Verbindung endet.
      }
    }
  }

  /// Schreibt eine vollständige Kopie der Datenbank und gibt ihren Pfad
  /// zurück. [ziel] nennt den Pfad, den sie bekommen soll, oder `null`, wenn
  /// keiner frei ist; im Kopf der Kopie muss der Stand [stand] stehen. Eine
  /// vorhandene Datei wird nie ersetzt. Scheitert etwas, bleibt nichts liegen,
  /// und der Fehler geht an den Aufrufer.
  ///
  /// Die Kopie entsteht unter einem vorläufigen Namen und bekommt ihren erst,
  /// wenn sie vollständig ist – eine angefangene sähe sonst wie eine fertige
  /// aus. Der vorläufige Name gehört diesem Prozess allein: Startet die App
  /// zweimal zugleich, kommt keiner der Kopie des anderen in die Quere.
  Future<String> schreibeKopie(String? Function() ziel, {int stand = schema}) async {
    final zuerst = ziel();
    if (zuerst == null) throw const FileSystemException('Kein Name für die Kopie frei');
    final teil = '$zuerst.$pid.teil';
    try {
      _loescheTeil(teil);
      await customStatement("VACUUM INTO '${teil.replaceAll("'", "''")}'");
      // Sonst ist es nicht die Kopie, die gemeint war – etwa weil inzwischen
      // ein anderer Start umgestellt hat.
      if (standImKopf(teil) != stand) {
        throw FileSystemException('Die Kopie hat nicht den Stand $stand', teil);
      }
      // Der Name von eben kann inzwischen vergeben sein, und Umbenennen
      // ersetzte die Datei, die ihn trägt.
      final frei = ziel();
      if (frei == null || FileSystemEntity.typeSync(frei) != FileSystemEntityType.notFound) {
        throw FileSystemException('Kein Name für die Kopie frei', teil);
      }
      File(teil).renameSync(frei);
      return frei;
    } catch (_) {
      _loescheTeil(teil);
      rethrow;
    }
  }

  /// Legt vor einer Umstellung eine Kopie der Datenbank im Stand [von] neben
  /// die Datei und nennt ihren Dateinamen – oder den Grund, aus dem es keine
  /// gibt. Eine Datenbank im Arbeitsspeicher hat keine Datei. Scheitert die
  /// Kopie, läuft die Umstellung trotzdem: Sie geschieht in einem Zug und
  /// lässt die Datei bei einem Abbruch unverändert.
  Future<({String? name, String? grund})> _kopiereVorUmstellung(int von) async {
    try {
      final datei = await dateipfad();
      if (datei == null) {
        return (name: null, grund: 'Die Datenbank liegt nicht in einer Datei.');
      }
      final ordner = File(datei).parent.path;
      String? frei() => umstellungskopie(ordner, von, DateTime.now());
      if (frei() == null) {
        return (
          name: null,
          grund: 'Von heute liegen schon $kopienJeTag Kopien im Stand $von vor.',
        );
      }
      final kopie = await schreibeKopie(frei, stand: von);
      return (name: File(kopie).uri.pathSegments.last, grund: null);
    } on Exception catch (fehler) {
      // Ohne Kopie weiter – siehe oben.
      return (name: null, grund: 'Die Kopie ließ sich nicht schreiben: $fehler');
    }
  }

  /// Der Bericht der letzten Umstellung, solange die App ihn noch nicht
  /// gemeldet hat.
  Future<Umstellungsbericht?> umstellungsbericht() async {
    final abfrage = select(einstellungen)
      ..where((x) => x.schluessel.equals(Einstellung.umstellungsbericht.schluessel));
    final zeile = await abfrage.getSingleOrNull();
    return zeile == null ? null : Umstellungsbericht.lies(zeile.wert);
  }

  /// Hält [bericht] fest, bis die App ihn gemeldet hat; `null` nimmt ihn
  /// zurück. Die Zeile entsteht hier, wenn es sie noch nicht gibt: Während der
  /// Umstellung sind die Einstellungen eines älteren Stands noch nicht ergänzt.
  Future<void> merkeUmstellungsbericht(Umstellungsbericht? bericht) =>
      into(einstellungen).insertOnConflictUpdate(EinstellungenCompanion.insert(
        schluessel: Einstellung.umstellungsbericht.schluessel,
        wert: bericht?.alsText() ?? '',
      ));

  /// Stand des Schemas, wie er im Kopf der Datei [pfad] steht – gelesen, ohne
  /// sie als Datenbank zu öffnen. `null`, wenn es die Datei nicht gibt, sie
  /// sich nicht lesen lässt oder keine SQLite-Datenbank ist.
  static int? standImKopf(String pfad) {
    const kennung = 'SQLite format 3';
    try {
      final datei = File(pfad).openSync();
      try {
        final kopf = datei.readSync(100);
        if (kopf.length < 100 || String.fromCharCodes(kopf.take(kennung.length)) != kennung) {
          return null;
        }
        return kopf[60] << 24 | kopf[61] << 16 | kopf[62] << 8 | kopf[63];
      } finally {
        datei.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  /// Entfernt eine angefangene Kopie samt ihrem Journal. Was sich nicht
  /// löschen lässt, bleibt liegen.
  static void _loescheTeil(String teil) {
    for (final pfad in [teil, '$teil-journal']) {
      try {
        final datei = File(pfad);
        if (datei.existsSync()) datei.deleteSync();
      } on FileSystemException {
        // Bleibt liegen.
      }
    }
  }

  Future<Set<String>> _spalten(String tabelle) async => {
        for (final zeile in await customSelect('PRAGMA table_info($tabelle)').get())
          zeile.read<String>('name'),
      };

  /// Legt [tabelle] in ihrer heutigen Form an – nur, wenn es sie noch nicht
  /// gibt. Für Schritte der Umstellung: Wer von einem älteren Stand kommt,
  /// hat die Tabelle vielleicht schon in einem früheren Schritt vollständig
  /// bekommen.
  Future<void> tabelleAnlegen(Migrator m, TableInfo tabelle) async {
    final da = await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(tabelle.actualTableName)],
    ).get();
    if (da.isEmpty) await m.createTable(tabelle);
  }

  /// Fügt [tabelle] die Spalte [spalte] hinzu – nur, wenn sie ihr noch fehlt.
  /// Für Schritte der Umstellung, siehe [tabelleAnlegen].
  Future<void> spalteAnlegen(Migrator m, TableInfo tabelle, GeneratedColumn spalte) async {
    if (!(await _spalten(tabelle.actualTableName)).contains(spalte.name)) {
      await m.addColumn(tabelle, spalte);
    }
  }

  /// Hängt [wert] hinten an die Auswahlliste [liste] an (Position = größte
  /// + 1, in einer leeren Liste 0) – nur, wenn die Liste ihn noch nicht
  /// führt. Gibt an, ob er dazugekommen ist. In einem Zug, damit kein
  /// zweiter Aufruf dazwischen dieselbe Position bekommt.
  Future<bool> listenwertAnhaengen(String liste, String wert) async {
    final neu = await customUpdate(
      'INSERT OR IGNORE INTO listenwerte (liste, wert, position) '
      'SELECT ?1, ?2, COALESCE(MAX(position), -1) + 1 FROM listenwerte WHERE liste = ?1',
      variables: [Variable.withString(liste), Variable.withString(wert)],
      updates: {listenwerte},
      updateKind: UpdateKind.insert,
    );
    return neu > 0;
  }

  /// Die Zählerspalten, die mit Stand 23 dazukamen, in der Reihenfolge der
  /// Tabelle. Der Neubau der Tabelle für die Preisstände braucht dieselbe
  /// Liste: Dort fehlt jede Spalte, die es in der alten Tabelle nicht gibt.
  @visibleForTesting
  List<GeneratedColumn> get zaehlerspaltenAusStand23 => [
        zaehler.objektId,
        zaehler.abgeschlossenAm,
        zaehler.ableseintervallTage,
        zaehler.mitQuote,
        zaehler.verbrauchsprofil,
        zaehler.anteilGleichmaessig,
        zaehler.vertragId,
        zaehler.ausgabeId,
        zaehler.vertragsart,
        zaehler.co2WeitereGeraete,
        zaehler.co2Gewerblich,
        zaehler.einnahmeId,
        zaehler.richtung,
        zaehler.anzahlZaehlwerke,
        zaehler.zaehlwerkName,
        zaehler.zaehlwerk2Name,
        zaehler.zaehlwerk3Name,
        zaehler.standBeiBeginn2,
        zaehler.standBeiBeginn3,
        zaehler.hauptzaehlerId,
        zaehler.unterzaehlerArt,
        zaehler.eichjahr,
        zaehler.eichungBis,
      ];

  /// Alle Zählerspalten, die der Neubau in [_zaehlerAufPreisverlauf] neu
  /// anlegt.
  @visibleForTesting
  List<GeneratedColumn> get neueZaehlerspaltenBeimNeubau => [
        zaehler.istVorrat,
        zaehler.abrechnungseinheit,
        zaehler.preisInCent,
        zaehler.meldebestand,
        ...zaehlerspaltenAusStand23,
      ];

  /// Version 15: Arbeitspreis, Grundpreis, Abschlag und Anbieter ziehen vom
  /// Zähler in seinen ersten Preisstand um – er gilt ab dem Abrechnungsbeginn,
  /// ersatzweise ab der ersten Ablesung.
  Future<void> _zaehlerAufPreisverlauf(Migrator m) async {
    await m.createTable(preisstaende);
    await m.createTable(preisbestandteile);
    await m.createTable(zaehlergutschriften);
    await m.createTable(lieferungen);
    await m.createTable(zaehlerabrechnungen);
    if (!(await _spalten('zaehlerstaende')).contains('neuer_stand')) {
      await m.addColumn(zaehlerstaende, zaehlerstaende.neuerStand);
    }
    // Eine eben erst angelegte Zählertabelle hat schon die neue Form.
    if (!(await _spalten('zaehler')).contains('arbeitspreis')) return;

    final alt = await customSelect(
      'SELECT z.id, z.anbieter, z.arbeitspreis, z.grundpreis_monat, z.abschlag_monat, '
      'COALESCE(z.abrechnungsbeginn, (SELECT MIN(s.datum) FROM zaehlerstaende s '
      'WHERE s.zaehler_id = z.id)) AS ab FROM zaehler z',
    ).get();
    await m.alterTable(TableMigration(
      zaehler,
      newColumns: neueZaehlerspaltenBeimNeubau,
    ));
    // Strompreise nennt man in Cent je kWh; alles andere bleibt in Euro.
    await customStatement("UPDATE zaehler SET preis_in_cent = 1 WHERE medium = 'Strom'");
    for (final z in alt) {
      final arbeitspreis = z.read<double>('arbeitspreis');
      final grundpreis = z.read<double>('grundpreis_monat');
      final abschlag = z.read<double>('abschlag_monat');
      final anbieter = z.read<String>('anbieter');
      if (arbeitspreis == 0 && grundpreis == 0 && abschlag == 0 && anbieter.isEmpty) continue;
      final ab = z.readNullable<String>('ab');
      final stand = await into(preisstaende).insert(PreisstaendeCompanion.insert(
        zaehlerId: z.read<int>('id'),
        gueltigAb: ab == null
            ? DateTime.utc(DateTime.now().year)
            : const DatumConverter().fromSql(ab),
        anbieter: Value(anbieter),
        abschlagMonat: Value(abschlag),
      ));
      await batch((b) {
        b.insertAll(preisbestandteile, [
          PreisbestandteileCompanion.insert(
            preisstandId: stand,
            position: 0,
            bezeichnung: 'Arbeitspreis',
            art: 'einheit',
            betrag: arbeitspreis,
          ),
          PreisbestandteileCompanion.insert(
            preisstandId: stand,
            position: 1,
            bezeichnung: 'Grundpreis',
            art: 'monat',
            betrag: grundpreis,
          ),
        ]);
      });
    }
  }

  /// Legt jede Einstellung, die es noch nicht gibt, mit ihrer Vorgabe an. So
  /// lernt auch eine ältere Datenbank neue Einstellungen kennen. Ein
  /// vorhandener Wert bleibt, wie er ist – auch ein leerer oder unlesbarer.
  void _einstellungenErgaenzen(Batch b) {
    // Einmal gelesen: Alle Einstellungen eines Öffnens entstehen am selben Tag.
    final jetzt = _uhr();
    b.insertAll(
      einstellungen,
      [
        for (final e in Einstellung.values)
          EinstellungenCompanion.insert(
            schluessel: e.schluessel,
            wert: e.vorgabe ?? vorgabeAmTag(e, jetzt),
          ),
      ],
      mode: InsertMode.insertOrIgnore,
    );
  }

  /// Die Vorgabe einer Einstellung ohne feste Vorgabe am Tag [jetzt]: beim
  /// Planjahr das Jahr, beim Tag „offen ab“ der Kalendertag selbst – auch
  /// spät am Abend. Eine Einstellung ohne eigenen Fall fällt so beim Öffnen
  /// sofort auf, statt still einen falschen Wert zu bekommen.
  @visibleForTesting
  static String vorgabeAmTag(Einstellung e, DateTime jetzt) => switch (e) {
        Einstellung.planjahr => '${jetzt.year}',
        Einstellung.einmaligOffenAb => const DatumConverter().toSql(jetzt),
        _ => throw StateError('Für ${e.schluessel} gibt es keine Vorgabe am Tag.'),
      };

  /// Auswahllisten, die nur die App schreibt – in der App lassen sie sich
  /// nicht bearbeiten. Ihre Werte trägt die App beim Öffnen nach.
  static const festeListen = <String, List<String>>{
    Listen.vertragsstatus: listen.vertragsstatus,
    Listen.kostenarten: listen.kostenarten,
    Listen.buchungstypen: listen.buchungstypen,
    Listen.zahlungsarten: listen.zahlungsarten,
    Listen.personenstatus: listen.personenstatus,
    Listen.kreditverwendungen: listen.kreditverwendungen,
  };

  /// Die Kategorien pflegt der Nutzer; die Vorgabe gilt nur für eine neue
  /// Datenbank.
  static const _kategorienlisten = <String, List<String>>{
    Listen.kategorienEinnahmen: listen.kategorienEinnahmen,
    Listen.kategorienAusgaben: listen.kategorienAusgaben,
  };

  static List<IntervalleCompanion> get _vorgabeIntervalle => [
        for (final e in listen.intervalle.entries)
          IntervalleCompanion.insert(intervall: e.key, zahlungenProJahr: e.value),
      ];

  /// Die Werte von [inhalte], jeder an seiner Stelle in der Vorgabe.
  static List<ListenwerteCompanion> _vorgabeListenwerte(Map<String, List<String>> inhalte) => [
        for (final liste in inhalte.entries)
          for (final (position, wert) in liste.value.indexed)
            ListenwerteCompanion.insert(liste: liste.key, wert: wert, position: position),
      ];

  /// Trägt Intervalle und Werte der [festeListen] nach, die der Datenbank
  /// fehlen – an der Position der Vorgabe, ohne vorhandene Zeilen anzufassen.
  /// So bekommt auch eine ältere Datenbank einen neuen Wert, ohne eigenen
  /// Schritt der Umstellung.
  ///
  /// Nie nachgetragen werden die Kategorien (eine gelöschte käme sonst bei
  /// jedem Start zurück), Personen, Bedarfsliste und Stichwörter: Das sind
  /// Daten oder eigene Regeln des Nutzers. Parameterwerte kommen nur über die
  /// Lieferungen ([spieleParameterlieferungenEin]), jede genau einmal.
  void _grunddatenErgaenzen(Batch b) {
    b.insertAll(intervalle, _vorgabeIntervalle, mode: InsertMode.insertOrIgnore);
    b.insertAll(listenwerte, _vorgabeListenwerte(festeListen), mode: InsertMode.insertOrIgnore);
  }

  /// Legt die üblichen Versicherungen der Finanzmappe als Bedarfsliste an.
  Future<void> bedarfslisteAnlegen() => batch((b) {
        b.insertAll(versicherungen, [
          for (final v in bedarfsliste)
            VersicherungenCompanion.insert(
              bezeichnung: v.bezeichnung,
              prioritaet: Value(v.prioritaet),
              suchbegriff: Value(v.suchbegriff),
              relevanz: Value(v.relevanz),
              manuellVorhanden: Value(v.manuellVorhanden),
              empfehlung: Value(v.empfehlung),
            ),
        ]);
      });

  /// Legt die Stichwörter der Finanzmappe für den Kontoimport an – hinter
  /// denen, die schon in der Liste stehen. Vertrag oder Kredit merkt sich ein
  /// Stichwort ab Werk nicht; `zahlungsart` und `zuordnung` bleiben leer.
  Future<void> stichwortlisteAnlegen() async {
    final bisher = await (selectOnly(stichworte)..addColumns([stichworte.position.max()]))
        .map((z) => z.read(stichworte.position.max()))
        .getSingle();
    await batch((b) {
      b.insertAll(stichworte, [
        for (final (i, s) in stichwortliste.indexed)
          StichworteCompanion.insert(
            position: (bisher ?? 0) + i + 1,
            stichwort: s.stichwort,
            kategorie: s.kategorie,
            ziel: Value(s.ziel),
          ),
      ]);
    });
  }

  /// Legt das Konto aus der Umstellung an – nur, wenn es noch gar kein Konto
  /// gibt. Aufrufer sind der Umstellungsschritt auf Stand 20,
  /// [_grunddatenAnlegen] und die Abhilfe in „Daten prüfen“, wenn das Konto
  /// aus der Umstellung fehlt. Nie beim Öffnen: Wer alle Konten gelöscht hat,
  /// bekommt sie nicht von selbst zurück.
  Future<void> bestandskontoAnlegen() async {
    final anzahl = konten.id.count();
    final vorhanden =
        (await (selectOnly(konten)..addColumns([anzahl])).getSingle()).read(anzahl)!;
    if (vorhanden > 0) return;
    await into(konten).insert(KontenCompanion.insert(
      name: bestandskontoName,
      art: kontoartGirokonto,
      hauptkonto: const Value(true),
      bestand: const Value(true),
      position: const Value(1),
    ));
  }

  /// Legt die erste Wohnung an – nur, wenn es noch keine gibt. Aufrufer sind
  /// die Umstellung und [_grunddatenAnlegen], nie das gewöhnliche Öffnen.
  /// Gibt es Eckdaten der Nebenkosten, kommen Wohnform, Wohnfläche und
  /// Personen daraus. Als reines SQL, damit der Schritt nicht vom späteren
  /// Aufbau der Klassen abhängt.
  Future<void> ersteWohnungAnlegen() => customStatement(
        'INSERT INTO objekte (name, wohnform, wohnflaeche, personen, hauptwohnung, position) '
        "SELECT CASE WHEN e.wohnform = 'Eigenheim' THEN 'Haus' ELSE 'Wohnung' END, "
        "COALESCE(e.wohnform, 'Miete'), NULLIF(e.wohnflaeche, 0), e.personen, 1, 1 "
        'FROM (SELECT 1) LEFT JOIN nebenkosteneckdaten e ON e.id = 1 '
        'WHERE NOT EXISTS (SELECT 1 FROM objekte)',
      );

  /// Listen, Vorgaben und Parameter, mit denen eine neue Datenbank startet.
  Future<void> _grunddatenAnlegen() async {
    await bedarfslisteAnlegen();
    await stichwortlisteAnlegen();
    await batch((b) {
      b.insertAll(intervalle, _vorgabeIntervalle);
      b.insertAll(
        listenwerte,
        _vorgabeListenwerte({..._kategorienlisten, ...festeListen}),
      );
      b.insertAll(personen, [
        PersonenCompanion.insert(person: 'Person 1', name: 'Person 1'),
        PersonenCompanion.insert(person: 'Person 2', name: 'Person 2'),
      ]);
      // Wer die Datenbank anlegt, hat keinen Stand davor, der sich vergleichen
      // ließe – auch nicht, wenn das erste Einspielen scheitert und erst ein
      // späterer Start es nachholt.
      b.insert(
        einstellungen,
        EinstellungenCompanion.insert(
          schluessel: Einstellung.parameterLieferungGemeldet.schluessel,
          wert: '${parameterlieferungen.fold(1, (h, l) => l.nummer > h ? l.nummer : h)}',
        ),
      );
      b.insertAll(parameterwerte, [
        for (final p in steuerparameter2026)
          ParameterwerteCompanion.insert(
            schluessel: p.schluessel,
            gueltigAbJahr: 2026,
            wert: p.wert,
            bezeichnung: p.bezeichnung,
            hinweis: Value(p.hinweis),
          ),
      ]);
    });
    await bestandskontoAnlegen();
    await ersteWohnungAnlegen();
  }

  /// Die für [jahr] gültigen Steuer- und Sozialparameter.
  Future<Parametersatz> parametersatz(int jahr) async {
    final zeilen = await select(parameterwerte).get();
    return Parametersatz.fuerJahr(jahr, [
      for (final z in zeilen)
        (schluessel: z.schluessel, gueltigAbJahr: z.gueltigAbJahr, wert: z.wert),
    ]);
  }

  /// Werte einer Auswahlliste in der hinterlegten Reihenfolge.
  Future<List<String>> listenwerteVon(String liste) async {
    final abfrage = select(listenwerte)
      ..where((l) => l.liste.equals(liste))
      ..orderBy([(l) => OrderingTerm(expression: l.position)]);
    return [for (final z in await abfrage.get()) z.wert];
  }

  /// Ändert den Wert einer Einstellung.
  Future<void> setzeEinstellung(Einstellung e, String wert) =>
      (update(einstellungen)..where((x) => x.schluessel.equals(e.schluessel)))
          .write(EinstellungenCompanion(wert: Value(wert)));

  /// Wert einer Einstellung als Text.
  Future<String> einstellung(Einstellung e) async {
    final zeile = await (select(einstellungen)..where((x) => x.schluessel.equals(e.schluessel)))
        .getSingle();
    return zeile.wert;
  }
}
