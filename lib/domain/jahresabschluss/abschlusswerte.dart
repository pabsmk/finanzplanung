/// Was der Jahresabschluss zum Jahresende festhält: Vermögen und Schulden,
/// Steuer und Nebenkosten, die Warnungen davor und ob er sich zurücknehmen
/// lässt.
library;

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../vermoegen/jahresendstand.dart';
import 'archivquelle.dart';

/// Wie ein Ergebnis beim Abschluss oder später festgehalten wird.
enum Ergebnisstand {
  /// Der Bescheid bzw. die Abrechnung steht aus; der Betrag ist eine
  /// Schätzung oder fehlt noch.
  vorlaeufig,

  /// Laut Bescheid bzw. laut Abrechnung.
  endgueltig,

  /// Keine Erklärung bzw. keine Abrechnung – es gibt kein Ergebnis.
  entfaellt,
}

/// Was in die Spalten `…Ergebnis`, `…Schaetzung` und `…Vorlaeufig` geht.
typedef Ergebniswerte = ({double? ergebnis, double? schaetzung, bool vorlaeufig});

/// Die Spalten eines Ergebnisses aus dem [stand] der Auswahl und dem Betrag
/// [wert] des Felds. Vorläufig wird der Betrag zugleich als Schätzung
/// festgehalten – mit ihr vergleicht das Jahresblatt später den Bescheid.
Ergebniswerte ergebniswerte(Ergebnisstand stand, double? wert) => switch (stand) {
      Ergebnisstand.vorlaeufig => (ergebnis: wert, schaetzung: wert, vorlaeufig: true),
      Ergebnisstand.endgueltig => (ergebnis: wert, schaetzung: null, vorlaeufig: false),
      Ergebnisstand.entfaellt => (ergebnis: null, schaetzung: null, vorlaeufig: false),
    };

/// Betrag, Auswahl und Hilfetext des Nebenkostenfelds im Abschlussdialog.
typedef NebenkostenVorbelegung = ({double? betrag, Ergebnisstand stand, String hilfe});

/// Vorbelegung des Nebenkostenfelds beim Abschluss des Jahres [jahr] aus der
/// erfassten Abrechnung (Zeitraum [von] bis [bis], [ergebnis]). Sie zählt nur,
/// wenn ihr Zeitraum im Jahr endet – die Abrechnung des Vorjahrs ist nicht
/// das Ergebnis dieses Jahres. Nur hier wird so gefiltert: Die laufende Zeile
/// der Mehrjahresübersicht zeigt weiter, was erfasst ist.
NebenkostenVorbelegung nebenkostenVorbelegung({
  required int jahr,
  required DateTime? von,
  required DateTime? bis,
  required bool hatPositionen,
  required double? ergebnis,
}) {
  if (!hatPositionen) {
    return (
      betrag: null,
      stand: Ergebnisstand.entfaellt,
      hilfe: 'Keine Nebenkostenabrechnung erfasst',
    );
  }
  final spaeter = 'das Ergebnis für $jahr trägst du später im Jahresblatt ein.';
  if (bis == null) {
    return (
      betrag: null,
      stand: Ergebnisstand.vorlaeufig,
      hilfe: 'Die erfasste Abrechnung hat keinen Zeitraum – $spaeter',
    );
  }
  final zeitraum = von == null ? 'bis ${datumText(bis)}' : '${datumText(von)}–${datumText(bis)}';
  if (bis.year != jahr) {
    return (
      betrag: null,
      stand: Ergebnisstand.vorlaeufig,
      hilfe: 'Die erfasste Abrechnung gilt für $zeitraum – $spaeter',
    );
  }
  return (
    betrag: ergebnis,
    stand: Ergebnisstand.endgueltig,
    hilfe: 'Abrechnung $zeitraum aus „Nebenkosten“',
  );
}

/// Woher Vermögen, liquide Mittel, Sparziele und Kontostand des Abschlusses
/// kommen.
enum Jahresendherkunft {
  /// Stand zum 31.12., von Hand festgehalten oder geprüft.
  stand,

  /// Stand zum 31.12., von der App festgehalten und noch nicht geprüft.
  standAutomatisch,

  /// Kein Stand zum 31.12.: die Werte von heute.
  heute,
}

/// Was der Abschluss vom Stand zum 31.12. braucht.
typedef Dezemberwerte = ({
  double vermoegen,
  double schulden,
  double? liquide,
  double? kontostand,
  double? sparziele,
  DateTime? automatischAm,
});

/// Vermögen, Schulden und Kontostand, die der Abschluss festhält.
class Jahresendwerte {
  const Jahresendwerte({
    required this.herkunft,
    required this.standZum,
    required this.vermoegen,
    required this.schulden,
    this.liquide,
    this.sparziele,
    this.kontostandIst,
    this.automatischAm,
  });

  final Jahresendherkunft herkunft;

  /// Tag, zu dem Vermögen, liquide Mittel und Sparziele gelten: der 31.12.
  /// oder der Tag des Abschlusses.
  final DateTime standZum;
  final double vermoegen;

  /// Restschuld zum 31.12., höchstens zum Tag des Abschlusses.
  final double schulden;

  /// `null`, wenn der Stand zum 31.12. den Wert nicht hat.
  final double? liquide;
  final double? sparziele;

  /// Vorbelegung für den Kontostand laut Auszug; `null` ohne Stand zum 31.12.
  /// – ein Kontostand von heute wäre einer von einem anderen Tag.
  final double? kontostandIst;

  /// Tag, an dem die App den Stand zum 31.12. selbst festgehalten hat.
  final DateTime? automatischAm;
}

/// Die Werte zum Ende des Jahres [jahr], abgeschlossen am [stichtag]: aus dem
/// Stand zum 31.12. ([dezember]), sonst von [heute]. Ohne Stand gelten die
/// [schuldenZumJahresende] – die Restschuld lässt sich zum 31.12. nachrechnen,
/// das Vermögen nicht. Fehlende Werte des Stands werden nicht mit denen von
/// heute ergänzt, sonst stünden Werte zweier Tage nebeneinander.
Jahresendwerte jahresendwerte({
  required int jahr,
  required DateTime stichtag,
  Dezemberwerte? dezember,
  required Standwerte heute,
  required double schuldenZumJahresende,
}) {
  if (dezember == null) {
    return Jahresendwerte(
      herkunft: Jahresendherkunft.heute,
      standZum: nurDatum(stichtag),
      vermoegen: heute.vermoegen,
      schulden: schuldenZumJahresende,
      liquide: heute.liquide,
      sparziele: heute.sparziele,
    );
  }
  return Jahresendwerte(
    herkunft: dezember.automatischAm == null
        ? Jahresendherkunft.stand
        : Jahresendherkunft.standAutomatisch,
    standZum: jahresende(jahr),
    vermoegen: dezember.vermoegen,
    schulden: dezember.schulden,
    liquide: dezember.liquide,
    sparziele: dezember.sparziele,
    kontostandIst: dezember.kontostand,
    automatischAm: dezember.automatischAm,
  );
}

/// Worauf der Abschlussdialog hinweist; keine Warnung sperrt den Abschluss.
enum Abschlusswarnung {
  /// Das Jahr ist noch nicht zu Ende.
  vorJahresende,

  /// Den Stand zum 31.12. hat die App selbst festgehalten.
  standUngeprueft,

  /// Für den 31.12. ist kein Stand festgehalten.
  keinStand,

  /// Für das Jahr gibt es schon eine Zeile in der Mehrjahresübersicht.
  zeileVorhanden,

  /// Monate mit Zahlungen, aber ohne Buchungen.
  nurZahlungen,
}

/// Die Warnungen zum Abschluss des Jahres [jahr] am [stichtag], in der
/// Reihenfolge von [Abschlusswarnung]. Der 31.12. zählt noch als vor dem
/// Jahresende. An einen fehlenden Stand erinnert nur, wer etwas festzuhalten
/// hat ([etwasFestzuhalten]: eine Position, ein Kredit oder ein Sparziel).
List<Abschlusswarnung> abschlusswarnungen({
  required int jahr,
  required DateTime stichtag,
  required Jahresendherkunft herkunft,
  required bool etwasFestzuhalten,
  required bool zeileVorhanden,
  required List<Monatsdaten> monate,
}) =>
    [
      if (stichtag.year <= jahr) Abschlusswarnung.vorJahresende,
      if (herkunft == Jahresendherkunft.standAutomatisch) Abschlusswarnung.standUngeprueft,
      if (herkunft == Jahresendherkunft.heute && stichtag.year > jahr && etwasFestzuhalten)
        Abschlusswarnung.keinStand,
      if (zeileVorhanden) Abschlusswarnung.zeileVorhanden,
      if (monate.contains(Monatsdaten.nurZahlungen)) Abschlusswarnung.nurZahlungen,
    ];

/// Ob sich der gemerkte Abschluss von [jahr] (am [abgeschlossenAm])
/// zurücknehmen lässt: Das Planjahr steht noch auf dem Jahr danach, kein
/// späteres Jahr ist archiviert, und die Zeile des Jahres ist die dieses
/// Abschlusses. [archivjahre] nennt je archiviertem Jahr den Tag seines
/// Abschlusses.
///
/// In einer zurückgeholten Archivkopie steht das Planjahr noch auf [jahr] –
/// dort lässt sich nichts zurücknehmen.
bool ruecknehmbar({
  required int jahr,
  required DateTime abgeschlossenAm,
  required int? planjahr,
  required Map<int, DateTime?> archivjahre,
}) =>
    planjahr == jahr + 1 &&
    archivjahre.keys.every((j) => j <= jahr) &&
    archivjahre.containsKey(jahr) &&
    archivjahre[jahr] == abgeschlossenAm;
