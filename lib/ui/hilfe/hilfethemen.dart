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
    'Im Haushaltsbuch stehen die tatsächlichen Buchungen – von Hand erfasst oder als '
        'CSV-Datei deiner Bank eingelesen. Der Kontoimport ordnet sie über Stichwörter einer '
        'Kategorie zu; was schon erfasst scheint, übernimmt er nur über „Trotzdem übernehmen“. '
        'Eine Kategorie, die nur noch der Import nutzt, löschst du mit einer Ersatzkategorie; '
        'feste wie „Gehalt“ sind gesperrt.',
    [Modul.haushaltsbuch, Modul.einstellungen],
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
        'Verbrauch nach Tagen aufgeteilt; eine Ablesung am Wechseltag macht es genau.\n\n'
        'Fällt eine Ablesung aus dem Rahmen – etwa weil der Stand unter dem vorigen liegt, der '
        'Verbrauch ein Vielfaches des bisherigen ist oder das Datum in der Zukunft liegt –, '
        'fragt die App vor dem Speichern nach; speichern kannst du trotzdem. Heizöl, Pellets '
        'und andere Brennstoffe führst du als Vorrat mit Lieferungen und Bestand. Unter '
        '„Abrechnungen“ hältst du die Jahresabrechnung fest – das stellt den Zähler auf das '
        'nächste Abrechnungsjahr um.',
    [Modul.zaehler, Modul.termine],
  ),
  Hilfethema(
    'Vermögen, Wohnen, Steuer und Vorsorge',
    '„Vermögen & Sparziele“ führt Konten, Depot, Notgroschen und Sparziele, '
        '„Baufinanzierung“ rechnet Zinsbindung und Anschlussrate, „Zähler & Nebenkosten“ prüft '
        'Verbrauch und Abrechnung. Steuer, Rente, Zuschüsse, Versicherungscheck und Szenarien '
        'sind Schätzungen, keine Beratung. Zuschüsse zählen nur Einnahmen, die am Stichtag '
        'laufen, Szenarien nur solche Gehälter; die Steuer zählt Kapitalerträge mit den '
        'Zahlungen, die im Steuerjahr anfallen.\n\n'
        '„Stand festhalten“ im Vermögensverlauf hält Vermögen und Schulden zum Ende eines '
        'Monats fest, dazu – wenn du magst – die liquiden Mittel, den Kontostand der '
        'Girokonten und das in Sparzielen Angesparte. Die Schulden rechnet die App zum '
        'gewählten Monatsende, aus den Zahlungen bis zu diesem Tag.',
    [Modul.vermoegen, Modul.baufinanzierung, Modul.zaehler, Modul.steuer, Modul.rente],
  ),
  Hilfethema(
    'Jahreswechsel und Archiv',
    'Der Jahresabschluss führt mit einer Checkliste durch den Jahreswechsel: Er hält die '
        'Werte des Jahres fest, legt eine vollständige Kopie der Datenbank als Archiv an und '
        'stellt das neue Planjahr ein. Archivierte Jahre erscheinen in der '
        'Mehrjahresübersicht. Erledigte Abrechnungen lässt du stehen – sie gehören zum alten '
        'Jahr; für das neue trägst du nur die erwarteten ein.\n\n'
        'Ab dem 31.12. erinnern ein Band in „Vermögen & Sparziele“ und eine Zeile ganz oben in '
        'den Hinweisen des Dashboards daran, den Stand zum 31.12. festzuhalten. Beim ersten '
        'Start im neuen Jahr hält die App ihn sonst selbst fest – mit den Werten von diesem '
        'Tag, die Schulden zum 31.12. gerechnet – und kennzeichnet ihn als „automatisch“. '
        'Prüfe ihn gegen deine Auszüge; mit „Speichern“ gilt er als geprüft. Einen Stand, den '
        'du schon festgehalten hast, überschreibt sie nie, und einen gelöschten legt sie '
        'nicht noch einmal an.',
    [Modul.jahresabschluss, Modul.vermoegen],
  ),
  Hilfethema(
    'Daten, Sicherung und Updates',
    'Alle Daten liegen in einer Datei auf deinem Rechner; die App überträgt nichts davon ins '
        'Internet. Beim ersten Start des Tages sichert sie die Datei und hebt die letzten 14 '
        'Sicherungen auf. Beim ersten Start im neuen Jahr legt sie zusätzlich den Stand zum '
        'Jahresende ab; diese Datei räumt sie nie weg. Unter „Einstellungen › Sicherungen“ '
        'änderst du die Zahl, wählst einen '
        'zweiten Ordner, etwa einen USB-Stick, und holst einen früheren Stand zurück – der '
        'jetzige bleibt als „Vor Wiederherstellung“ liegen.\n\n'
        'Stellt ein Update die Datenbank um, legt die App vorher nach Möglichkeit eine Kopie an '
        'und meldet das einmal; danach sucht sie einmal nach Einträgen, die ins Leere zeigen, '
        'und meldet sich nur bei einem Fund („Einstellungen › Daten prüfen“). Ein zweiter Start '
        'holt das offene Fenster nach vorn. Deinstallieren lässt die Daten liegen.',
    [Modul.einstellungen],
  ),
  Hilfethema(
    'Tastatur und schnelle Eingabe',
    'F1 öffnet diese Hilfe. Strg+N legt im sichtbaren Modul einen neuen Eintrag an – etwa eine '
        'Buchung, einen Vertrag oder einen Termin –, Strg+F setzt die Schreibmarke ins Suchfeld; '
        'in Steuer und Einstellungen wechselt es dafür zu „Belege“ bzw. „Steuerparameter“.\n\n'
        'In einem Dialog speichert die Eingabetaste, sobald du in einem Textfeld stehst – außer '
        'beim Jahresabschluss, beim Speicherort und beim Einlesen eines Kontoauszugs; in '
        'Rückfragen bestätigt sie nichts. Esc bricht einen Dialog ab, ohne zu speichern.\n\n'
        'Ein Datum kannst du kurz schreiben: „5.12.26“ meint den 05.12.2026. Ohne Jahr denkt '
        'die App mit: Was geschehen ist – eine Buchung, eine Zahlung, eine Ablesung –, liegt '
        'nicht weit in der Zukunft; am 02.01. ist „31.12.“ also der 31. Dezember des '
        'Vorjahrs. Was ansteht – ein Termin, das Zieldatum eines Sparziels –, liegt nicht '
        'weit zurück; am 20.12. ist „15.1.“ der 15. Januar des neuen Jahres. Alle anderen '
        'Felder nehmen das laufende Jahr. Beim Verlassen des Felds steht das Datum '
        'ausgeschrieben da – so siehst du, welches Jahr gilt.',
    [Modul.haushaltsbuch, Modul.posten, Modul.termine],
  ),
];
