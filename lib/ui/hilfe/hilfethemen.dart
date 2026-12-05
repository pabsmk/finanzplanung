import '../shell/modul.dart';

/// Ein Thema der Kurzanleitung mit den Modulen, zu denen es führt.
class Hilfethema {
  const Hilfethema(this.titel, this.text, [this.module = const []]);

  final String titel;
  final String text;
  final List<Modul> module;
}

/// Die Kurzanleitung der Hilfe (Figma: „Hilfe“, Karte „Kurzanleitung“).
const hilfethemen = [
  Hilfethema(
    'Erste Schritte',
    'Lege zuerst unter „Einstellungen“ das Planjahr, den Anfangssaldo des Girokontos und die '
        'Personen des Haushalts fest. Trage danach unter „Einnahmen & Ausgaben“ ein, was '
        'regelmäßig kommt und geht – Gehalt, Miete, Versicherungen. Dashboard und Jahresplan '
        'rechnen daraus sofort den Verlauf des Jahres.',
    [Modul.einstellungen, Modul.posten, Modul.dashboard],
  ),
  Hilfethema(
    'Planen: Einnahmen, Ausgaben, Verträge und Kredite',
    'Jeder Posten hat einen Betrag, ein Intervall (monatlich, vierteljährlich, jährlich …) und '
        'eine Laufzeit; die App rechnet ihn auf den Monat um. Ändert sich ein Betrag im Lauf '
        'des Jahres, trägst du die Änderung ab einem Monat ein. Unter „Verträge“ stehen '
        'Kündigungsfristen und der Zahlungscheck, unter „Kredite & Tilgungsplan“ Raten, '
        'Sondertilgungen und die Restschuld.',
    [Modul.posten, Modul.vertraege, Modul.kredite],
  ),
  Hilfethema(
    'Buchen: Haushaltsbuch und Kontoimport',
    'Im Haushaltsbuch stehen die tatsächlichen Buchungen – von Hand erfasst oder aus dem '
        'Kontoauszug deiner Bank als CSV-Datei eingelesen. Der Kontoimport ordnet die Umsätze '
        'über Stichwörter einer Kategorie zu und erkennt Dubletten; was er nicht zuordnen '
        'kann, markiert er.',
    [Modul.haushaltsbuch],
  ),
  Hilfethema(
    'Auswerten: Dashboard, Jahresplan und Budget',
    'Das Dashboard zeigt die Kennzahlen des Planjahres und Hinweise, die direkt in das '
        'passende Modul führen. Der Jahresplan stellt Plan und Ist für alle zwölf Monate '
        'gegenüber, samt Abrechnungen und Kontostand. Im Budget legst du je Kategorie einen '
        'Monatsbetrag fest und siehst, wie viel davon verbraucht ist.',
    [Modul.dashboard, Modul.jahresplan, Modul.budget],
  ),
  Hilfethema(
    'Termine und Benachrichtigungen',
    '„Termine & Fristen“ sammelt Kündigungsfristen, Zählerablesungen, letzte Kreditraten, '
        'Abrechnungen, Steuerfristen und eigene Termine in einer Liste. Über die Glocke dort '
        'schaltest du Benachrichtigungen ein: Windows erinnert dann am Tag selbst und – '
        'wählbar – einige Tage vorher, auch wenn die App geschlossen ist.',
    [Modul.termine],
  ),
  Hilfethema(
    'Zähler, Preise und Vorräte',
    'Jeder Zähler hat einen Preisverlauf: Ändert der Anbieter Arbeitspreis, Grundpreis oder '
        'Abschlag, legst du im Bereich „Preise“ einen neuen Preisstand mit „Gültig ab“ an – '
        'die früheren bleiben stehen, so lässt sich nachlesen, wann welcher Preis galt. Der '
        'Grundpreis geht pro Monat oder pro Jahr, weitere Bestandteile wie Abwasser, Leistungs- '
        'oder Messpreis kommen dazu. Liegt ein Preiswechsel zwischen zwei Ablesungen, wird der '
        'Verbrauch nach Tagen aufgeteilt; eine Ablesung am Wechseltag macht es genau. Heizöl, '
        'Pellets und andere Brennstoffe führst du als Vorrat mit Lieferungen und Bestand. Unter '
        '„Abrechnungen“ hältst du die Jahresabrechnung fest – das stellt den Zähler auf das '
        'nächste Abrechnungsjahr um.',
    [Modul.zaehler, Modul.termine],
  ),
  Hilfethema(
    'Vermögen, Wohnen, Steuer und Vorsorge',
    '„Vermögen & Sparziele“ führt Konten, Depot, Notgroschen und Sparziele, '
        '„Baufinanzierung“ rechnet Zinsbindung und Anschlussrate, „Zähler & Nebenkosten“ prüft '
        'Verbrauch und Abrechnung. Steuer, Rente, Zuschüsse, Versicherungscheck und Szenarien '
        'schätzen auf der Grundlage deiner Angaben – sie ersetzen keine Beratung.',
    [Modul.vermoegen, Modul.baufinanzierung, Modul.zaehler, Modul.steuer, Modul.rente],
  ),
  Hilfethema(
    'Jahreswechsel und Archiv',
    'Der Jahresabschluss führt mit einer Checkliste durch den Jahreswechsel: Er hält die '
        'Werte des Jahres fest, legt eine vollständige Kopie der Datenbank als Archiv an und '
        'stellt das neue Planjahr ein. Archivierte Jahre erscheinen in der '
        'Mehrjahresübersicht.',
    [Modul.jahresabschluss],
  ),
  Hilfethema(
    'Daten, Sicherung und Updates',
    'Alle Daten liegen in einer Datei auf deinem Rechner (finanzplanung.sqlite); die App '
        'überträgt nichts davon ins Internet. Den Ordner wählst du unter „Einstellungen › '
        'Speicherort der Daten“ – zum Sichern genügt eine Kopie des Ordners, am besten bei '
        'geschlossener App. Neue Versionen stehen oben auf dieser Seite. Stellt ein Update die '
        'Datenbank um, legt die App vorher nach Möglichkeit eine Kopie in denselben Ordner '
        '(finanzplanung-vor-update-…). Das Deinstallieren über die Einstellungen von Windows '
        'lässt deine Daten liegen.',
    [Modul.einstellungen],
  ),
];
