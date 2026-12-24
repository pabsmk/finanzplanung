import '../shell/modul.dart';

/// Eine Aufgabe der Checkliste zum Jahreswechsel.
class Checklistenaufgabe {
  const Checklistenaufgabe(
    this.schluessel,
    this.aufgabe,
    this.hinweis, {
    this.modul,
    this.nachAbschluss = false,
  });

  /// Unter diesem Namen merkt sich die Datenbank den Haken.
  final String schluessel;
  final String aufgabe;
  final String hinweis;

  /// Das Modul, in dem die Aufgabe erledigt wird.
  final Modul? modul;

  /// `false`: vor dem Klick auf „Jahr abschließen“ zu erledigen, `true`: danach.
  final bool nachAbschluss;
}

/// Die Aufgaben rund um den Jahreswechsel. Sie ersetzen die Checkliste des
/// Blatts Jahresabschluss und die Schritte des Blatts Jahreswechsel; was dort
/// von Hand geschieht (Werte einfrieren, Mappe kopieren, Planjahr erhöhen),
/// erledigt in der App der Button „Jahr abschließen“.
const checkliste = [
  Checklistenaufgabe(
    'buchungen',
    'Alle Kontobewegungen bis 31.12. erfassen',
    'Buchungen im Haushaltsbuch vervollständigen',
    modul: Modul.haushaltsbuch,
  ),
  Checklistenaufgabe(
    'zahlungen',
    'Kredit- und Vertragszahlungen vollständig erfassen',
    'Die Zahlungshinweise im Dashboard sollten verschwunden sein',
    modul: Modul.vertraege,
  ),
  Checklistenaufgabe(
    'zaehlerstaende',
    'Zählerstände zum 31.12. ablesen und eintragen',
    'Ablesung zum Jahresende für alle Zähler',
    modul: Modul.zaehler,
  ),
  Checklistenaufgabe(
    'vermoegensstaende',
    'Vermögensstände zum 31.12. eintragen',
    'Kontoauszüge und Depotauszug zum Jahresende – danach unter „Vermögen & Sparziele“ den '
        'Stand zum 31.12. festhalten',
    modul: Modul.vermoegen,
  ),
  Checklistenaufgabe(
    'steuerbelege',
    'Steuerbelege vervollständigen, fehlende Belege anfordern',
    'Bescheinigungen von Bank, Versicherung und Arbeitgeber',
    modul: Modul.steuer,
  ),
  Checklistenaufgabe(
    'freistellungsauftrag',
    'Freistellungsauftrag prüfen',
    'Sparer-Pauschbetrag 1.000 € / 2.000 €',
  ),
  Checklistenaufgabe(
    'plan_ist',
    'Plan und Ist prüfen',
    'Auffällige Abweichungen klären, bevor das Jahr abgeschlossen wird',
    modul: Modul.jahresplan,
  ),
  Checklistenaufgabe(
    'anfangssaldo',
    'Anfangssaldo mit dem Kontoauszug abgleichen',
    'Summe deiner Konten laut Auszug vom 31.12. verwenden',
    modul: Modul.einstellungen,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'abrechnungen',
    'Einmalige Posten: erwartete fürs neue Jahr eintragen',
    'z. B. Nebenkosten oder Strom. Eine Steuererstattung oder -nachzahlung legst du mit dem '
        'Bescheid im Modul Steuer an. Die alten Posten stehen lassen, sie gehören zum alten Jahr.',
    modul: Modul.jahresplan,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'posten',
    'Einnahmen, Ausgaben und Verträge aktualisieren',
    'Gehaltserhöhung, Preisänderungen, neue Abschläge, Kündigungen',
    modul: Modul.posten,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'kredite',
    'Kredite prüfen',
    'Restschuld mit dem Jahreskontoauszug vergleichen',
    modul: Modul.kredite,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'zaehler',
    'Zähler: Jahresabrechnung festhalten',
    'Im Bereich „Abrechnungen“ – das stellt Abrechnungsbeginn und Stand bei Beginn um; neue '
        'Preise oder Abschläge als Preisstand eintragen',
    modul: Modul.zaehler,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'sparziele',
    'Sparziele und Notgroschen überprüfen',
    'Bereits Gespartes aktualisieren, neue Ziele anlegen',
    modul: Modul.vermoegen,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'parameter',
    'Steuer- und Sozialparameter für das neue Jahr prüfen',
    'Die Werte kommen mit dem Update – vorläufige und eigene Werte prüfen',
    modul: Modul.einstellungen,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'budgets',
    'Budgets für das neue Jahr festlegen',
    'Neue Budgets mit „Budget ändern ab …“ zum 01.01. eintragen – '
        'das alte Jahr behält seine Budgets',
    modul: Modul.budget,
    nachAbschluss: true,
  ),
  Checklistenaufgabe(
    'plausibilitaet',
    'Dashboard und Termine auf Plausibilität prüfen',
    'Kontostand, Vermögen und Fristen stimmen',
    modul: Modul.dashboard,
    nachAbschluss: true,
  ),
];
