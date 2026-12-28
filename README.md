# Finanzplanung

Desktop-App (Flutter, Windows) für die private Finanzplanung: Jahresplan,
Haushaltsbuch, Verträge, Schulden, Vermögen, Nebenkosten, Steuer, Rente und
mehr – alle Daten bleiben lokal auf dem eigenen Rechner. Die App löst eine
Excel-Mappe („Finanzplaner 2026.xlsx“) ab; die Mappe und ihre Spezifikation
liegen dem Quelltext nicht bei, die Tests arbeiten mit einem Export ihrer
Beispieldaten (`test/fixtures/finanzmappe.json`).

Freie Software unter der [GNU General Public License, Version 3 oder
später](LICENSE) – siehe [Lizenz](#lizenz).

## Installieren

Unter [Releases](https://github.com/pabsmk/finanzplanung/releases) liegt das
Installationsprogramm `Finanzplanung-Setup-<Version>.exe` (Windows 10 oder 11,
64 Bit). Es richtet die App für den angemeldeten Benutzer ein – ohne
Administratorrechte, nach `%LOCALAPPDATA%\Programs\Finanzplanung` –, legt eine
Verknüpfung im Startmenü und auf Wunsch auf dem Desktop an und trägt die App
bei Windows unter „Installierte Apps“ ein. Das Installationsprogramm ist nicht
signiert: Windows meldet beim ersten Start „Der Computer wurde durch Windows
geschützt“ – über „Weitere Informationen › Trotzdem ausführen“ geht es weiter.

**Updates:** Die App fragt beim Start höchstens einmal am Tag bei GitHub nach
einer neuen Version (abschaltbar unter „Hilfe“) und überträgt dabei nichts
außer der Anfrage selbst. „Hilfe › Jetzt aktualisieren“ lädt das neue
Installationsprogramm, prüft Größe und Prüfsumme, richtet es über die
vorhandene Installation ein und startet die App neu. Die eigenen Daten bleiben,
wo sie sind.

**Deinstallieren:** in Windows unter „Einstellungen › Apps › Installierte
Apps“. Entfernt werden das Programm, die Verknüpfungen, die bei Windows
vorgemerkten Erinnerungen und die Einträge in der Registrierung. Die eigenen
Daten (Datenbank, Sicherungen und Jahresarchive, siehe „Speicherort der
Daten“) bleiben liegen; wer sie nicht mehr braucht, löscht den Ordner von Hand
– und einen zweiten Ordner für Sicherungen, falls einer gewählt ist.

## Stand

Alle Module der Spezifikation haben ihren Screen: die acht Module des MVP, die
Ausbaustufe 2 (Budget, Vermögen & Sparziele, Zähler & Nebenkosten,
Baufinanzierung, Jahresabschluss) und die Ausbaustufe 3 (Steuer, Rente,
Zuschüsse, Szenarien, Versicherungscheck), dazu der Kontoimport per CSV im
Haushaltsbuch und Windows-Benachrichtigungen zu Terminen. Die Seitenleiste
ordnet die Module nach Thema – Übersicht, Haushalt, Vermögen & Wohnen, Steuer &
Vorsorge –, nicht nach Ausbaustufe. Damit ist die Spezifikation umgesetzt:

- **Dashboard** – Kennzahlen des Planjahres, Cashflow je Monat, Kontostand am
  31.12. laut Plan (mit einem Konto mit Anfangsstand auch als Prognose),
  Nettovermögen und Schulden, monatliche Ausgaben nach Kategorie, die Karte
  „Nächste Termine“ (Überfälliges und die nächsten 30 Tage, aufgefüllt bis zu
  sechs Zeilen, darunter „+ n weitere“; ein Klick öffnet den Termin in seinem
  Modul; auch auf einer sonst leeren Startseite, sobald es Termine gibt) und
  Hinweise in den Gruppen „Zu erledigen“ und „Lage“, die in das jeweilige Modul
  führen – was in Ordnung ist, steht eingeklappt unter „… weitere in Ordnung“
  (ab November auch der Stand der Checkliste zum Jahreswechsel, ab dem 31.12.
  ganz oben die Erinnerung, den Stand zum Jahresende festzuhalten oder zu
  prüfen, mit archivierten Jahren das Wachstum des Nettovermögens und die
  Erinnerung an Steuer und Nebenkosten, die noch „vorläufig“ sind, mit Lohn oder
  Renten das Ergebnis der Steuer (laut Bescheid, vom Tag der Abgabe oder aus
  der laufenden Schätzung) und was an Zuschüssen zusätzlich möglich ist, mit
  einem Wunscheinkommen die Versorgungslücke im Alter, mit einem Plan der
  monatliche Saldo im schwächsten Szenario, mit Verträgen die Zahl der
  fehlenden wichtigen Versicherungen, mit eingelesenen Kontoumsätzen die Zahl
  der Buchungen ohne Kategorie, mit gebuchten Einnahmen die Zahl der Einnahmen,
  deren Eingang vom Plan abweicht, mit festen monatlichen Ausgaben die Zahl der
  Ausgaben, deren Abbuchung vom Plan abweicht, mit einem zweiten Ordner für
  Sicherungen das Alter der jüngsten Sicherung dort – ab 15 Tagen oder ohne
  Sicherung als Warnung –, bei Schäden an der Datenbank ein Hinweis mit Weg zu
  den Sicherungen, mit überfälligen einmaligen Posten deren Zahl, je
  Steuererklärung ab 2026 mit bestehender oder möglicher Abgabepflicht eine
  abgelaufene Frist, mit Zählern die Zahl fehlender Jahresabrechnungen)
- **Termine & Fristen** – Kündigungsfristen, Vertragsenden („Vertrag endet“),
  Sonderkündigungen („Sonderkündigung prüfen“), fällige Beiträge
  vierteljährlicher bis jährlicher Verträge („Beitrag fällig“, aus der letzten
  Zahlung, sonst aus „Vertragsjahr beginnt am“ oder dem Beginn), fällige
  Einnahmen und Ausgaben mit Beginn („Einnahme fällig“, „Ausgabe fällig“, am
  Folgetag der nächste Zahltag), endende Einnahmen und Ausgaben („Einnahme
  endet“, „Ausgabe endet“), Zählerablesungen, letzte Kreditraten, Sparziele,
  einmalige Posten des Jahresplans („Abrechnung: …“), Zugang und
  Einwendungsfrist der Nebenkostenabrechnung, Beschluss zur Jahresabrechnung
  beim Hausgeld, Ende des Abrechnungsjahres und erwartete Jahresrechnung der
  Zähler, Ende der Zinsbindung, Abgabefristen offener Steuererklärungen,
  Steuerbescheid und Steuernachzahlung, offene Vorauszahlungen ans Finanzamt
  („Steuervorauszahlung …“), das Ende bewilligter Leistungen („Weiterantrag …“,
  bei der Grundsicherung im Alter oder bei Erwerbsminderung das Klären mit dem
  Sozialamt) und eigene Termine in einer Liste nach Datum mit Dringlichkeit;
  „Beitrag fällig“ gilt nach dem Zahltag so viele Tage als „Dringend“, wie
  „Toleranz Zahlungen“ in den Einstellungen erlaubt (Vorgabe 7), erst danach
  als „Überfällig“ – mit derselben Toleranz wie der Zahlungscheck; ein Klick
  auf einen Termin öffnet sein Modul; Vorschau in Monaten wählbar, eigene
  Termine anlegen, bearbeiten, löschen – einmalig oder wiederkehrend in ganzen
  Monaten (monatlich bis alle 240 Monate, jedes Vorkommen vom ersten Datum aus,
  am Monatsende der Monatsletzte), auf Wunsch mit Enddatum „Bis“ und
  mehrzeiliger Notiz; Ändern und Löschen gelten für die ganze Reihe; die Liste
  zeigt je Reihe das nächste Vorkommen und die verstrichenen, solange sie nicht
  abgehakt und höchstens 30 Tage alt sind. **Abhaken**: Kündigungsfristen,
  Sonderkündigungen (Vertrag und Zähler), Ende der Preisgarantie,
  Einwendungsfrist, Zugang der Nebenkostenabrechnung, Beschluss zur
  Jahresabrechnung, Ende der Zinsbindung, Forward-Darlehen, Steuererklärung,
  Prüfung des Steuerbescheids, Steuernachzahlung, Steuervorauszahlung, das Ende
  einer bewilligten Leistung und eigene Termine lassen sich mit Datum und Notiz
  als erledigt abhaken; sie verschwinden dann aus Liste, Dashboard und
  Erinnerungen. Der Haken an der Steuererklärung ist dieselbe Angabe wie
  „Abgegeben am“ im Modul Steuer. Der Haken an einer Vorauszahlung ist dieselbe
  Angabe wie „bezahlt am“ an der Rate, ohne Notiz. Eine Rate mit zugeordneter
  Ausgabe ersetzt höchstens einen Termin „Ausgabe fällig“ – den nächstgelegenen
  Zahltag, höchstens 45 Tage und höchstens die halbe Zeit zwischen zwei
  Zahltagen entfernt, und nur, solange die Rate selbst in der Liste steht oder
  bezahlt ist. Raten, die erst nach dem Steuerjahr fällig sind, ersetzen
  keinen. Der Termin zu einer bewilligten Leistung wandert von der Erinnerung
  über das Ende der Bewilligung zum spätesten Tag, wo es einen gibt; ein Haken
  gilt für alle Stufen. „Einnahme endet“ entfällt, wenn die verknüpfte Einnahme
  am selben Tag endet. Fristen entstehen für jede offene Erklärung ab dem
  Steuerjahr 2026, dazu „Steuerbescheid … prüfen“ bis zum geschätzten Ende der
  Einspruchsfrist und „Steuernachzahlung …“, wenn kein einmaliger Posten mit
  passendem Betrag und Tag dazu eingetragen ist. Den Termin „Abrechnung: …“
  eines einmaligen Postens hakt man ab wie den Posten in der Liste des
  Jahresplans – mit „Bezahlt am“ und, wenn es anders kam, dem tatsächlichen
  Betrag; ein Posten, der schon vor dem Update fällig war, steht nicht mehr als
  Termin da. Der Filter „Erledigt“ zeigt den Verlauf, auch für gelöschte
  Verträge, Zähler, Termine und Bewilligungen und mit den abgehakten einmaligen
  Posten und bezahlten Vorauszahlungen; dort lässt sich ein Haken ändern oder
  zurücknehmen. Bei Verträgen mit Verlängerung ist der Haken an der
  Kündigungsfrist dasselbe wie „Frist geprüft – läuft weiter“, ohne
  Verlängerung steht danach am Vertrag „Frist geprüft“; beide Stellen nehmen
  ihn gemeinsam zurück. „Gekündigt – Enddatum eintragen …“ öffnet „Vertrag
  bearbeiten“, um „Endet am“ einzutragen. Ohne Haken rechnet die Liste weiter
  nach den Regeln der Mappe (30 Tage Rückschau, Grenzen 30 und 90 Tage); nur
  der Termin, bis zu dem eine Abrechnung zugehen muss, bleibt länger stehen.
  **Benachrichtigungen**: Windows erinnert an jeden nicht abgehakten Termin der
  Liste und bei wiederkehrenden Terminen an jedes Vorkommen in der Vorschau, am
  Tag selbst und – wählbar – 1 bis 60 Tage vorher, zur gewählten vollen Stunde
  (Vorgabe: 7 Tage vorher, 9 Uhr); je Gruppe (Kündigungen, Vertragsende und
  Beiträge, Preise, Ablesungen und Vorräte, Kredite und Baufinanzierung, Steuer
  und Nebenkosten, Einnahmen und Ausgaben, eigene Termine) lässt sich ein
  eigener Vorlauf oder „Nicht erinnern“ wählen – das betrifft nur Windows,
  Liste und Dashboard zeigen den Termin weiter. Vorauszahlungen gehören zur
  Gruppe Steuer und Nebenkosten, Termine zu bewilligten Leistungen zu Einnahmen
  und Ausgaben. Eine Vorab-Erinnerung, deren Tag beim Eintragen schon vorbei
  ist, wird nicht nachgeholt. Termine desselben Tages stehen in einer
  Benachrichtigung (bei mehr als zwei der erste und „und n weitere“ – unter dem
  Titel ist Platz für zwei Zeilen). Die Erinnerungen werden bei Windows
  vorgemerkt und erscheinen deshalb auch, wenn die App geschlossen ist – der
  Rechner muss zu der Uhrzeit aber laufen, Windows reicht Verpasstes nicht nach
  (über Fälliges und Überfälliges unterrichtet das Dashboard). Vorgemerkt wird
  bis zum Ende der Vorschau, höchstens ein Jahr im Voraus; wer die App länger
  nicht öffnet, wird an spätere Termine nicht erinnert. Ein Klick auf die
  Benachrichtigung öffnet die Terminliste. Was Windows schon angezeigt hat,
  bleibt in seiner Benachrichtigungsliste, auch wenn der Termin danach erledigt
  oder seine Gruppe stumm geschaltet wird; die App nimmt nur Vorgemerktes
  zurück. Ein- und Ausschalten, Vorlauf, Uhrzeit, Wahl je Gruppe und „Probe
  senden“ über die Glocke im Modul oder in den Einstellungen
- **Jahresplan** – Plan je Monat (Einnahmen, laufende Ausgaben, Verträge,
  Kreditraten, einmalige Posten, Saldo, Kontostand) und Ist aus Haushaltsbuch
  und Zahlungen mit Abweichung der Einnahmen und der Ausgaben; einmalige Posten
  (Nachzahlungen, Guthaben) und Anfangssaldo pflegen. Einmalige Posten hakt man
  ab, sobald sie bezahlt oder gutgeschrieben sind („Bezahlt am“ und
  tatsächlicher Betrag); der Plan zählt sie dann im Monat der Zahlung mit dem
  tatsächlichen Betrag, und die Liste zeigt Plan, Ist, Abweichung und den Status
  („Offen“, „Überfällig“, „Bezahlt“, „Vergangen“). Posten, die vor dem gezeigten
  Jahr fällig waren, sind ausgeblendet („Frühere anzeigen“, mit der Zahl der
  überfälligen darunter). Bis das Planjahr abgeschlossen ist, zeigt eine
  Vorschau das nächste Jahr mit den Beträgen, die dann gelten – auch mit schon
  erfassten Betragsänderungen –, ohne etwas zu speichern. Hat ein Konto einen
  Anfangsstand, gilt der Kontostand für alle geführten Konten zusammen (die
  Kreditkarte als Minus): Ein Band vergleicht den Anfangssaldo mit der Summe der
  Konten am 01.01. („Summe übernehmen …“) und nennt Konten ohne Anfangsstand,
  die Zeile „Auf eigene Konten“ zeigt Ausgaben mit Zielkonto, „Kontostand
  (Prognose)“ im Ist nimmt bis zum letzten vergangenen Monat die Summe der
  Konten und rechnet danach mit dem Plan weiter, die Kennzahl „Kontostand am
  31.12.“ nennt diese Prognose neben dem Planwert, und ein Band unter dem Ist
  erklärt, warum die Summe der Konten von dem abweicht, was das Haushaltsbuch
  erwarten lässt. Für vorbeigegangene Monate, bevor das erste Konto zählt, zeigt
  die Prognose den Plan (die Erklärung der Zeile sagt es); was nach dem
  Schließen eines Kontos noch mit ihm als Ziel- oder Gegenkonto gebucht wird,
  zählt nicht mehr als auf den eigenen Konten geblieben – außer die Gegenbuchung
  dazu steht im Haushaltsbuch
- **Einnahmen & Ausgaben** – wiederkehrende Posten mit Intervall, Monatswert
  und Laufzeit; Suche, Filter, Anlegen, Bearbeiten, Löschen. **Betrag ändern
  ab …** gibt einem Posten ab einem Monatsersten einen neuen Betrag: Der Posten
  bleibt ein Eintrag, der Betrag im Dialog gilt ab Beginn, spätere Beträge
  stehen als Betragsänderungen in der Karte „Betragsverlauf“ und lassen sich
  dort ändern oder löschen; solange es Betragsänderungen gibt, bleibt das
  Intervall fest. Die Liste zeigt den Betrag am Stichtag und darunter die
  nächste Betragsänderung. Betragsänderungen am oder vor dem Beginn oder nach
  dem Ende bleiben gespeichert, zählen aber nicht, solange Beginn und Ende so
  bleiben. **Abgleich der Einnahmen**: Monatliche Einnahmen, die am Stichtag
  laufen, vergleicht die App mit den Einnahme-Buchungen derselben Kategorie im
  Haushaltsbuch (Monat des Stichtags und die zwei davor; es zählt der jüngste
  Monat mit Buchung). Der Eingang steht unter der Einnahme, ab 1 € Unterschied
  in Warnfarbe, dazu im Dialog und als Hinweis im Dashboard; „Betrag ändern“
  ist dann mit dem eingegangenen Betrag und seinem Monat vorbelegt. Buchungen,
  die mehr als 25 % vom Plan abweichen, gelten als Sonderzahlung und zählen
  nicht; ein fehlender Eingang ist kein Befund. **Abgleich fester Ausgaben**:
  Monatliche Ausgaben der Kostenart „Fix“ vergleicht die App nach denselben
  Regeln mit den Ausgabe-Buchungen derselben Kategorie; unter der Ausgabe
  steht „Abbuchung \<Monat Jahr> wie geplant“ oder der abweichende Betrag, der
  Tooltip nennt die Buchung, das Dashboard zählt die abweichenden Ausgaben.
  Erstattungen und Umbuchungen zählen dabei nicht; eine fehlende Abbuchung ist
  kein Befund. Ab zwei Konten nennt eine Ausgabe wie ein Vertrag auf Wunsch
  ein Sparkonto mit Anfangsstand als „Zielkonto (optional)“: Die Sparrate
  bleibt Ausgabe in Budget und Sparquote, senkt den geplanten Kontostand aber
  nicht
- **Verträge** – Liste mit Kündigungsfrist und Zahlungscheck, Ende
  („Endet am“), Beitragsverlauf in der Vertragsansicht, Kündigungsfristen in
  Monaten, Wochen oder Tagen, „Vertragsjahr beginnt am“, „jederzeit kündbar“
  und „Frist geprüft – läuft weiter“ (ohne Verlängerung „Frist geprüft“, mit
  „Prüfung zurücknehmen“), Suche (auch nach Vertragsnummer und
  Notiz), Filter, Anlegen, Bearbeiten, Löschen, Zahlungen erfassen. Bei
  nicht monatlichem Beitrag nennt die Liste unter dem Intervall die nächste
  Fälligkeit, sobald sie sich rechnen lässt – nach einer erfassten Zahlung
  die des Zahlungschecks, sonst den Tag von „Beitrag fällig“ –, der Tooltip
  dazu den Betrag. Ein
  Klick auf einen Vertrag öffnet seine Vertragsansicht mit letzter Zahlung,
  gezahlt im Planjahr gegen Soll, nächster Fälligkeit, Beitragsverlauf, Notiz und allen
  Zahlungen; jede Zahlung lässt sich dort ändern oder löschen. Je Vertrag eine
  Notiz und eine „Erlaubte Abweichung“, bis zu der der Zahlungscheck nichts
  meldet
- **Kredite & Tilgungsplan** – Übersicht mit Zahlungsstatus, Aufteilung nach
  Personen, Detailansicht mit Kennzahlen, Restschuld-Diagramm und wahlweise
  Tilgungsplan (Plan und Ist) oder allen Zahlungen; Raten und Sondertilgungen
  erfassen, ändern und löschen
- **Haushaltsbuch** – Ist-Buchungen je Monat oder Jahr mit Summen, Filter nach
  Typ („Alle“, „Einnahmen“, „Ausgaben“, „Umbuchungen“), Suche, Anlegen,
  Bearbeiten, Löschen. Neben „Ausgabe“ und „Einnahme“ gibt es die Typen
  „Erstattung“ – sie mindert die Ausgaben ihrer Kategorie im Monat des Datums
  und steht in der Liste mit Minus – und „Umbuchung (Abgang)“ bzw. „Umbuchung
  (Zugang)“ für Geld zwischen eigenen Konten unter der Kategorie „Umbuchung“;
  Umbuchungen zählen weder als Einnahme noch als Ausgabe. Ein unbekannter Typ
  zählt wie eine Ausgabe, steht in der Liste mit Warnung und wird in „Daten
  prüfen“ gemeldet. Unteransicht „Konten“ mit Art, Inhaber, Kennung,
  Anfangsstand, Abgleichen und „abgestimmt bis“; ab zwei Konten Kontofilter,
  Spalte „Konto“ und Gegenkonto der Umbuchung. Die angezeigten Buchungen lassen
  sich als CSV speichern oder kopieren. **Kontoimport** wie im Blatt
  „Kontoimport“ der Mappe: CSV-Datei der Bank wählen (sie wird nur auf diesem
  Rechner gelesen), Spalten für Buchungstag, Betrag, Empfänger und
  Verwendungszweck prüfen und einlesen. Erkannt werden Trennzeichen (Semikolon,
  Komma, Tabulator), Zeichensatz (UTF-8, Windows-1252), Vorspann vor der
  Kopfzeile, deutsche und englische Zahlen und getrennte Spalten für Soll und
  Haben. Jede Buchung bekommt die Kategorie des ersten Stichworts, das in ihrem
  Text steht (Groß-/Kleinschreibung egal, `*` und `?` wie in Excel), sonst
  „zuordnen“; Abbuchungen gehen ins Haushaltsbuch oder – über das Stichwort oder
  die Kategorie „Kreditraten“ – zu den Zahlungen auf Verträge und Kredite. Ein
  Eingang geht von selbst immer ins Haushaltsbuch: als Einnahme, als
  Erstattung (bei einer Kategorie, die nur in der Liste der Ausgaben steht)
  oder als Umbuchung; ein Eingang zu einem Stichwort mit Ziel „Zahlungen“ wird
  eine Einnahme unter „Sonstiges“, einer zu einem Stichwort mit „Kreditraten“
  bekommt keine Kategorie, und zur Zahlung wird ein Eingang nur, wenn an der
  Zeile von Hand das Ziel „Zahlungen“ gewählt ist. Als „bereits erfasst“ gilt,
  was mit gleichem Datum und gleichem Betrag schon im Haushaltsbuch oder bei den
  Zahlungen steht – ab zwei Konten nur auf demselben Konto; ein Eintrag, zu dem
  schon ein eingelesener Umsatz übernommen oder als erledigt gemerkt wurde,
  zählt dafür nicht mehr. Der Dialog der Zeile nennt diese Einträge, und ist es
  doch eine andere Buchung, bucht „Trotzdem übernehmen“ sie sofort und nimmt sie
  aus der Importliste. Kategorie, Ziel und der Vertrag oder Kredit einer
  Zahlung lassen sich je Buchung von Hand wählen (der Vertrag oder Kredit wird
  vorgeschlagen, wenn sein Name, sonst sein Anbieter, sonst – bei Verträgen –
  seine Vertragsnummer eindeutig im Text steht (als eigenes Wort; reine
  Ziffernfolgen ab sechs Zeichen, andere ab vier); ein Vertrag, der vor dem
  Buchungstag geendet hat, wird nicht vorgeschlagen), ein Stichwort lässt sich
  dabei gleich merken. Ein Stichwort kann sich für Abbuchungen einen Vertrag
  oder Kredit merken; es gilt die Wahl an der Zeile, dann das Stichwort, dann
  der Vorschlag, bei Verträgen nur bis zum Vertragsende. Wird der Vertrag oder
  Kredit umbenannt, zieht das Stichwort mit; wird er gelöscht, verliert das
  Stichwort die Zuordnung. „Übernehmen“ schreibt alles Zugeordnete ins
  Haushaltsbuch und zu den Zahlungen; vermutete Überträge und Umsätze, die einem
  Eintrag auf einem anderen Konto gleichen, übergeht es – sie klärst du in der
  Zeile oder in „Überträge prüfen“. Mit übernommen werden Zeilen, zu denen die
  App kein Gegenstück findet und deren Stichwort unter „Umbuchung“ das Konto
  der Zeile selbst nennt: Eingänge wie Abbuchungen werden ohne Nachfrage
  Umbuchungen ohne Gegenkonto, auch nach „Kein Übertrag“ (findet die App das
  Gegenstück, ordnet sie die Zeile wie jeden anderen Übertrag ein); an einer
  Zeile mit gespeichertem „Kein Übertrag“ sagt das die zweite Zeile der Spalte
  „Kategorie“ („trotz „Kein Übertrag“: Stichwort …“). Liegt die andere Seite
  auf einem Konto, für das keine Auszüge eingelesen werden, bucht man sie dort
  von Hand, sonst stimmt dessen Kontostand nicht; ein solches Stichwort gehört
  deshalb nicht zu Texten, die auch von fremden Konten, als Zinsen oder als
  Gebühr kommen. Der Rest bleibt in der Importliste. Trägt eine Zeile das
  eigene Konto als Gegenkonto, zählt das wie „kein Gegenkonto“; unter einer von
  Hand gewählten Kategorie bleibt ein Sparkonto nur Gegenkonto, wenn die
  Kategorie zu den Ausgaben gehört, und das Konto eines Stichworts, dessen
  Kategorie weder „Umbuchung“ ist noch zu den Ausgaben gehört, erklärt keinen
  Übertrag. Dieselbe Datei ein zweites Mal einzulesen nimmt nichts doppelt auf.
  Die Stichwortliste startet mit der Liste der Mappe (ohne deren
  Beispiel-Anbieter) und lässt sich ändern, ergänzen und umsortieren – das
  erste passende Stichwort zählt
- **Einstellungen** – Planjahr, Anfangssaldo, Konten (führt in die Unteransicht
  „Konten“ des Haushaltsbuchs), Sparziel, Warnfrist, Toleranz, Vorschau,
  angenommene Inflation und Benachrichtigungen; Personen; Kategorien für
  Einnahmen und Ausgaben (Umbenennen zieht alle Einträge, die Stichwörter und
  die Handwahl offener Importzeilen mit; eine Kategorie, die nur noch der
  Kontoimport verwendet, lässt sich löschen, wenn man eine Ersatzkategorie
  wählt; die festen Kategorien Gehalt, Nebeneinkommen, Rente, Kapitalerträge,
  Kindergeld & Zuschüsse und Versicherungen lassen sich weder umbenennen noch
  löschen, weil Szenarien, Zuschüsse, Steuer und Versicherungscheck sie am Namen
  erkennen); Steuer- und Sozialparameter mit Stand je Jahr (der früheste Stand
  lässt sich nicht löschen); neue Jahreswerte kommen als Lieferung mit einem
  Update (`lib/data/seed/parameterlieferungen.dart`).
  **Speicherort der Daten**: Der Ordner der Datenbank ist wählbar; die App
  kopiert Datenbank, Sicherungen und die übrigen Kopien dorthin und arbeitet
  sofort dort weiter. **Sicherungen**: täglich von selbst, von Hand, zweiter
  Ordner, Wiederherstellen (siehe „Speicherort der Daten“ unten). **Daten
  prüfen** sucht nach Einträgen, die ins Leere zeigen – Zahlungen ohne Vertrag
  oder Kredit, Kategorien, die es nicht mehr gibt, doppelte Namen, Zeilen ohne
  Haupteintrag, Buchungen mit einem unbekannten Typ, eine Kategorie
  „Umbuchung“ in einer Liste, Stichwörter, deren Vertrag oder Kredit es nicht
  mehr gibt, ein Konto an mehreren Vermögenspositionen, Zähler, Abrechnungen
  und Kostenarten ohne Zugehörigkeit, mehrere hauptsächlich bewohnte Wohnungen,
  ungültige Berichtigungen, Abrechnungen mit gemeinsamen Steuerbelegen, der
  Stand des alten Zählers nach einem Tausch – und bietet, wo es geht, eine
  Abhilfe an (zuordnen, löschen, wieder anlegen, ersetzen, Handwahl verwerfen,
  Zuordnung verwerfen, Verknüpfung entfernen, festlegen, trennen, Stand
  berichtigen); früher mit „Betrag ändern ab …“ geteilte Einträge zeigt es
  unter „Geteilte Einträge“ und führt sie auf Wunsch zu einem Eintrag mit
  Betragsverlauf zusammen; Buchungen vom Typ „Einnahme“ unter einer Kategorie,
  die nur in der Liste der Ausgaben steht, führt es auf Wunsch mit „Als
  Erstattung führen“ als Erstattung; „Umbuchung“ ist als Name einer Kategorie
  reserviert; meldet SQLite einen Schaden an der Datei, rät der Dialog, eine
  ältere Kopie zurückzuholen. Lassen sich die Daten gerade nicht lesen, sagt er
  das, ohne einen Schaden zu behaupten
- **Hilfe** (auch über F1) – Version und Updates: nach Updates suchen, „Was ist
  neu“, das Update laden und einrichten, die Suche beim Start ein- und
  ausschalten; eine Kurzanleitung in 15 Themen mit Sprung in das jeweilige
  Modul; „Über die App“ mit Lizenz, Quelltext und „Fehler melden“; der
  Speicherort der Daten mit „Ordner öffnen“, „Speicherort ändern“ und
  „Sicherungen“. Gibt es eine neue Version, trägt der Eintrag in der
  Seitenleiste einen Punkt
- **Budget** – Monatsbudget je Kategorie mit Verlauf („Budget ändern ab …“,
  auch rückwirkend) gegen die Ist-Ausgaben aus Haushaltsbuch und Zahlungen
  (Rest, Anteil, Status), Monat wählbar; mit „Ganzes Jahr“ Budget und Ist seit
  Januar und Rest fürs Jahr je Kategorie, vom ersten Jahr mit Daten bis zum
  Planjahr; dazu die Ist-Ausgaben je Kategorie und Monat. Erstattungen mindern
  das Ist, Umbuchungen zählen nicht. Ein Vertrag zählt im Budget und im
  Dashboard erst ab dem Monat seines Beginns: Ein Vertrag, der am 01.04.
  beginnt, fehlt im Budget von Januar bis März
- **Vermögen & Sparziele** – Konten, Depots und Sachwerte mit Gesamt- und
  Nettovermögen, Notgroschen, Vermögen nach Art und festgehaltenen
  Monatsständen – Vermögen und Schulden zum Monatsende (die Schulden gerechnet
  aus den Zahlungen bis zu diesem Tag), dazu liquide Mittel, Kontostand der
  Girokonten und das in Sparzielen Angesparte. Den Stand zum 31.12. hält die
  App beim ersten Start im neuen Jahr selbst fest – mit den Werten von diesem
  Tag, nur die Schulden zum 31.12. gerechnet –, kennzeichnet ihn als
  „automatisch“ und erinnert, bis er geprüft ist; einen vorhandenen
  überschreibt sie nie. Eine Position lässt sich unter „Geführtes Konto“ mit
  einem offenen Konto verknüpfen, das keine Kreditkarte ist (jedes Konto mit
  höchstens einer Position); ist dessen Stand laut Bank neuer als der Stand
  der Position, zeigt die Tabelle „Kontostand neuer“, und „Stand übernehmen“ im
  Dialog trägt ihn ein – von selbst schreibt die App ihn nie. Sparziele mit
  nötiger Rate, Fortschritt und Sparplan-Check
- **Zähler & Nebenkosten** – beliebig viele Wohnungen und Häuser, gemietet, als
  eigenes Haus oder als Eigentumswohnung, auf Wunsch mit dem eigenen Anteil; ab
  der zweiten steht oben eine Auswahl. Beendete bleiben mit allen Einträgen
  erhalten; löschen lässt sich nur eine leere. Geänderte Angaben gelten für
  neue Abrechnungen, auf Wunsch auch für die jüngste. Zähler für Strom, Wasser,
  Gas, Fern- und Nahwärme mit Ablesungen, hochgerechnetem Jahresverbrauch,
  Kosten und erwartetem Ergebnis der Jahresabrechnung; Verbrauch je Monat.
  Preisverlauf je Zähler: Preisstände mit „Gültig ab“ für Anbieter, Tarif,
  Abschlag und beliebige Preisbestandteile (je Einheit, pro Monat oder pro Jahr
  – Arbeitspreis in Cent oder Euro, Gas mit Umrechnung von m³ in kWh); bei
  einem Preiswechsel zwischen zwei Ablesungen wird nach Tagen aufgeteilt. Boni
  und Gutschriften, Zählerwechsel, festgehaltene Jahresabrechnungen mit
  Vergleich zur Rechnung der App, Termine zu Preiswechsel, Sonderkündigung und
  Preisgarantie. Eine auffällige Ablesung – Stand unter dem vorigen oder über
  dem nächsten, Verbrauch mindestens das Fünffache des bisherigen Schnitts je
  Tag (kürzere Abstände zählen wie sieben Tage) oder Datum nach dem Stichtag –
  fragt vor dem Speichern nach („Trotzdem speichern“). Je Zähler lassen sich
  Wohnung, eigenes Ableseintervall oder keine Erinnerung, Zahl der Abschläge im
  Jahr (auch „Ohne Abschlag“) und die Art der Ablesung angeben, bei geteiltem
  Eigentum auf Wunsch der eigene Anteil. Der „Anhalt für den Abschlag“ kommt
  aus dem letzten Jahresverbrauch. Die Jahresrechnung gilt bei Strom und Gas 42
  Tage nach dem Ende als erwartet, bei den übrigen nach 90 Tagen, einer
  Erinnerung der App; nach dem Ende des Abrechnungsjahres steht „Rechnung
  erwartet“, später „Abrechnung fehlt“ da. Ein abgeschlossener Zähler oder
  Vorrat zählt nicht mehr mit und bleibt lesbar. Heizöl, Flüssiggas, Pellets,
  Holz und Kohle als Vorrat mit Lieferungen, Bestand, Durchschnittspreis,
  Reichweite und Meldebestand. Nebenkosten: eine Abrechnung je Zeitraum und Art
  – Betriebskosten, Heizkosten, beides zusammen, Hausgeld oder eine Übersicht
  der eigenen Hauskosten –, Kostenarten nach BetrKV mit Umlageschlüssel, auch
  nach Miteigentumsanteilen oder eigenem Schlüssel, Ein- und Auszug nach Tagen
  oder Monaten, Vergleich zum Vorjahr, das Ergebnis laut Abrechnung neben dem
  nachgerechneten, rechnerische Vorauszahlung, berichtigte Abrechnungen, der
  Stand der eigenen Prüfung sowie Fristen für Zugang und Einwendungen
  (gemietet) oder Klage und Begründung (Hausgeld), alle rechnerisch ermittelt
  und ohne Gewähr. § 35a-Anteile lassen sich je Abrechnung für ein Steuerjahr
  als Belege festhalten – fehlt das Datum des Zugangs oder des Beschlusses,
  wählt man ohne Vorgabe ein Jahr des Zeitraums oder, sobald es begonnen hat,
  das Jahr danach
- **Baufinanzierung** – ein Annuitätendarlehen mit Zinsbindung und
  Sondertilgung: Restschuld heute und am Ende der Zinsbindung, Hinweis zur
  Anschlussfinanzierung, Anschlussrate je Zinssatz (Mehrbelastung, Rate bei
  gleicher Tilgung, Laufzeit bei heutiger Rate, Zinskosten), Rate im
  Stressfall und Tilgungsverlauf je Darlehensjahr mit Diagramm
- **Jahresabschluss** – Plan und Ist des Planjahres mit dem Vorschlag für das
  Archiv (ab zwölf Monaten mit Ist-Daten das Ist, sonst der Plan), Vermögen und
  Schulden heute, Zinsen und Tilgung; Checkliste zum Jahreswechsel mit Sprung
  in das passende Modul – sie erkennt manches, was schon erledigt ist, und
  blendet aus, was zum Haushalt nicht passt (etwa Zähler oder Kredite, wenn es
  keine gibt); Mehrjahresübersicht mit Diagrammen, Tabelle der Jahre (frühere
  Jahre nachtragen, ein Klick öffnet das Jahresblatt) und Kennzahlen wie
  Sparquote, Einkommens- und Ausgabenwachstum, reales Einkommenswachstum und
  Wachstum des Nettovermögens. Dazu kommen das Diagramm „Ausgaben je
  Kategorie“ (die fünf größten Kategorien und „Übrige“) und die Tabelle
  „Ausgaben je Kategorie und Jahr“ aus Haushaltsbuch und Zahlungen mit der
  Veränderung zum Vorjahr, vom ersten Jahr mit Daten bis zum Planjahr. „Jahr
  abschließen“ schreibt die Jahreswerte in die Mehrjahresübersicht, legt eine
  Archivkopie der Datenbank ab und stellt das Planjahr mit neuem Anfangssaldo
  eins weiter – gelöscht wird dabei nichts. Im Dialog stehen die Wahl der
  Quelle (Plan, Ist oder Ist + Plan; eine Monatsleiste zeigt, welche Monate
  Buchungen haben), Kontostand laut Auszug, Steuer (vorläufig, laut Bescheid
  oder keine), Nebenkosten (Summe der Abrechnungen, die im Jahr enden;
  vorläufig, laut Abrechnung oder keine) und der Anfangssaldo des neuen Jahres;
  Vermögen, Schulden, liquide Mittel und Sparziele kommen aus dem Stand zum
  31.12., fehlt er, von heute (die Schulden dann zum 31.12. gerechnet). Danach
  schlägt die App die einmaligen Posten des alten Jahres mit demselben Tag ein
  Jahr später und, wenn festgehalten, mit dem tatsächlichen Betrag zum
  Übernehmen vor. Das Jahresblatt eines archivierten Jahres zeigt Plan, Ist,
  Kontostand und die Werte zum Jahresende; dort trägt man das Ergebnis der
  Nebenkostenabrechnung und die Steuerbescheide ein, wenn sie nicht schon im
  Modul Steuer stehen, bearbeitet das Jahr (auch Löschen), rechnet es aus dem
  Ist neu oder nimmt den letzten Abschluss zurück, solange das Planjahr auf dem
  Jahr danach steht und der Abschluss mit 1.4.0 oder neuer gemacht wurde (die
  Archivkopie und die Haken der Checkliste bleiben). Das Steuerergebnis des
  Archivjahres kommt aus den Bescheiden, sobald für jede erwartete Erklärung
  ein Bescheid eingetragen oder „keine Erklärung“ festgelegt ist; steht dort
  schon ein anderes endgültiges Ergebnis, das nicht aus den Bescheiden stammt,
  fragt die App vorher, ob sie es ersetzen soll. Zählt zum 31.12. ein Konto mit
  seinem Anfangsstand, gilt der Kontostand für alle Konten (Abschnitt
  „Kontostand 31.12.\<Jahr> – alle Konten“): „Laut Auszug“ ist mit der Summe
  der Konten laut Bank zum 31.12. vorbelegt, wenn sie ganz laut Bank feststeht
  – sonst bietet nach dem 31.12. ein Band sie zum Übernehmen an –, ein Band
  warnt, wenn der Anfangssaldo nicht zur Summe der Konten am 01.01. passt
  („Anfangssaldo anpassen …“), das Jahresblatt nennt dann „Summe der geführten
  Konten“, und „Aus dem Ist neu berechnen“ trägt einen fehlenden Kontostand aus
  den Konten nach, wenn ihre Summe zum 31.12. ganz laut Bank feststeht. Nach
  dem Jahreswechsel gleicht die Checkliste den Anfangssaldo mit der Summe der
  Konten am 31.12. ab (wo ein Stand laut Bank fehlt, mit dem rechnerischen;
  fehlt einem Konto der Anfangsstand, wie bisher mit dem Kontostand laut
  Auszug), und „Jahr bearbeiten“ nennt einen Kontostand aus den Konten unter
  „Kontostand 31.12. laut Auszug“ „Summe der geführten Konten“
- **Steuer** – grobe Schätzung der Einkommensteuer eines Steuerjahres wie im
  Blatt „Steuer“ der Mappe, ersetzt keine Steuerberatung: Arbeitslohn aus der
  Lohnsteuerbescheinigung mit Aktivrente und Werbungskosten (Entfernungs- und
  Homeoffice-Pauschale, Belege), Renten mit Besteuerungsanteil und
  Rentenfreibetrag, Kapitalerträge mit Sparer-Pauschbetrag, Vorsorgeaufwand,
  weitere Sonderausgaben, außergewöhnliche Belastungen, Tarif (Grund- oder
  Splittingtarif), Ermäßigung nach § 35a, Solidaritätszuschlag, Kirchensteuer,
  voraussichtliche Erstattung oder Nachzahlung und Abgabepflicht mit Gründen
  und Frist. Verheiratete oder Verpartnerte geben eine gemeinsame oder je eine
  eigene Erklärung ab, nicht Verheiratete je eine eigene. Bei zwei Erklärungen
  rechnet die App jede Person für sich: Grundtarif, Pauschbeträge, zumutbare
  Belastung, Solidaritätszuschlag, Kirchensteuer und die halben Höchstbeträge
  nach § 35a, für Kinderbetreuung und Schulgeld. Gemeinsame Belege werden je
  Bereich auf den Cent geteilt, Person 1 bekommt den Restcent; die Hälfte ist
  eine Annahme. Lebt nur eine Person im Haushalt, zählen gemeinsame Belege
  ganz. Je Erklärung stehen Abgabe, „keine Erklärung“ und Bescheid mit
  Vergleich zur Schätzung vom Tag der Abgabe. Vorauszahlungen ans Finanzamt
  stehen je Steuerjahr mit Termin, Steuerart und Zahlungstag in einer eigenen
  Karte. Offene Raten zählen bis zum 31.12. des Steuerjahres als geplant,
  danach nur bezahlte; die Kirchensteuer einer Rate ist Sonderausgabe im Jahr
  der Zahlung. Gemeinsame Raten teilt die App bei zwei Erklärungen je
  Steuerart: zuerst bis zur offenen Steuer jeder Person, den Überschuss je zur
  Hälfte – eine vereinfachte Aufteilung. Erstattete Kirchensteuer zieht sie
  nicht ab. Die Abgabepflicht kennt drei Ergebnisse – Pflicht, möglich, kein
  Grund erkannt – und lässt sich von Hand festlegen. Anders als die Mappe
  vergleicht die App ohne Lohn die Summe der Einkünfte mit dem Grundfreibetrag
  und verschiebt Fristen vom Wochenende und von bundesweiten Feiertagen auf den
  nächsten Werktag: für 2026 ist es der 02.08.2027 statt des 31.07.2027. Fehlt
  die Lohnsteuerbescheinigung noch, lässt sich der Lohn aus dem Vorjahr
  vorläufig übernehmen. Belegsammlung mit Steuerkategorie, Person, Erstattung
  und Nachweis, Summen je Bereich, Filter und Suche; die § 35a-Beträge der
  Abrechnungen aller selbst bewohnten Wohnungen erscheinen von selbst als
  Belege und lassen sich je Abrechnung für ein Steuerjahr festhalten. Aus einer
  Ausgabe oder einer Vertragszahlung wird mit „Als Steuerbeleg …“ ein Beleg,
  höchstens einer je Zahlung; die Belege eines Steuerjahres lassen sich als CSV
  speichern oder kopieren. Lohnangaben gelten je Steuerjahr und Person, Renten
  je Person, Kapitalerträge je Steuerjahr und auf Wunsch je Person; Art der
  Erklärung, Kinderzahl, Status und Kirchensteuer gelten für alle Jahre, für
  die sie nicht festgehalten sind – mit Abgabe, Bescheid oder „keine Erklärung“
  oder von Hand. Ob eine Person Kinder hat oder hatte, gilt dagegen für alle
  Jahre und zählt nur für den Pflegebeitrag auf die gesetzliche Rente. Dazu
  kommen die Einnahmen der Kategorie „Kapitalerträge“ mit dem Teil, der im
  Steuerjahr anfällt: monatliche und solche ohne Beginn je Monat, in dem sie
  laufen, seltenere mit ihren ganzen Zahlungen – bei einem Betragsverlauf und
  bei früher geteilten Einträgen im Rhythmus ab dem ersten Beginn. Die Mappe
  rechnet jede Zeile mal zwölf (Steuer!E49). **Rentenanpassungen** (Karte unter
  „Renten & Kapital“) halten die neuen Monatsrenten einer Person ab einem Monat
  fest; die Renten selbst bleiben der Stand ab Rentenbeginn. Die Schätzung
  rechnet jeden Rentenmonat mit dem Betrag, der in ihm gilt (z. B. 6 × 1.240,00
  € + 6 × 1.286,38 €), auch bei Kranken- und Pflegeversicherung der Rentner.
  Der geschätzte Rentenfreibetrag bleibt auf dem Stand des Jahres nach
  Rentenbeginn; spätere Anpassungen ändern ihn nicht und sind voll
  steuerpflichtig. Das Steuerjahr folgt dem Planjahr, bis ein anderes gewählt
  wird; nach dem Jahresabschluss bleibt es beim abgeschlossenen Jahr, bis man
  im Modul weiterblättert
- **Rente** – Rentenplanung je Person zum Stichtag wie im Blatt „Rente“ der
  Mappe: Regelaltersgrenze und Beginn der Regelaltersrente aus dem
  Geburtsdatum, abweichender Rentenbeginn, Jahre und Monate bis dahin,
  Aktivrente (genutzt, möglich oder ab wann); Rentenhöhe aus gesetzlicher,
  Betriebs- und privater Rente abzüglich Kranken- und Pflegeversicherung der
  Rentner (Beitragssätze des Planjahres; den Zuschlag für Kinderlose je Person
  nach der Angabe „Hat oder hatte Kinder“, ohne sie nach den Kindern im
  Haushalt, für vor 1940 Geborene nie), Besteuerungsanteil und
  Rentenfreibetrag; Versorgungslücke gegen das gewünschte Einkommen mit
  Kapitalbedarf zum Rentenbeginn (Barwert über Rentendauer und Rendite) und
  nötiger Sparrate. Die Renten sind dieselben wie im Modul Steuer – nach einer
  Rentenanpassung der Stand am Stichtag; Wunscheinkommen, Rentendauer, Rendite
  und Erspartes gelten je Person
- **Zuschüsse** – Orientierung wie im Blatt „Zuschüsse“ der Mappe, ersetzt
  keinen Bescheid: Check-Liste von 14 Leistungen (Wohngeld, Kindergeld,
  Kinderzuschlag, Bildung & Teilhabe, Riester, Arbeitnehmersparzulage,
  Wohnungsbauprämie und weitere) mit Status, Betrag und dem, was zusätzlich
  möglich ist; Wohngeld bzw. Lastenzuschuss nach § 19 WoGG für heute und für
  ein Szenario (z. B. beide in Rente) mit Höchstbetrag, Klimakomponente,
  Heizkostenentlastung und Einkommensgrenze; Einkommen nach Wohngeldgesetz je
  Person und eine grobe Hilfsrechnung zu Kinderzuschlag und Grundsicherung.
  Lohn und Renten kommen aus der Steuerschätzung des Planjahres, die Renten des
  Szenarios aus dem Modul Rente, Kindergeld (an Kategorie und Bezeichnung
  erkannt) und Nettoeinkommen aus den Einnahmen, die am Stichtag laufen (die
  Mappe zählt jede Zeile, Zuschüsse!C82), Zinsen und Tilgung aus laufenden
  Krediten (außer Konsum) – sonst von Hand. Einzutragen sind Haushalt, Wohnung
  und Szenario; die Kinderzahl gilt wie in der Steuer des Planjahres.
  Höchstbeträge und Rechenwerte des Wohngelds (Stand 2025 bis 2027) sind fest
  hinterlegt, alle übrigen Sätze stehen bei den Parametern. Die
  Arbeitnehmersparzulage rechnet die App mit 20 % von höchstens 400 € für Fonds
  und 9 % von höchstens 470 € fürs Bausparen, je Vertrag auf volle Euro
  aufgerundet – zusammen 123 € im Jahr je Arbeitnehmer; die Mappe rechnet
  136,30 €. Sie steht nur als Jahresbetrag da und zählt nicht zum Monatsbetrag,
  weil sie meist erst nach der Sperrfrist ausgezahlt wird. Die
  Einkommensgrenzen von Arbeitnehmersparzulage und Wohnungsbauprämie gelten je
  Steuererklärung. Ab dem Planjahr 2027 gelten beim Wohngeld die neuen Regeln:
  nur Pauschbeträge statt höherer Werbungskosten und höchstens die
  berücksichtigte Miete samt Entlastungen. Gerechnet wird mit dem geltenden
  Pauschbetrag von 1.230 €; der für 2027 geplante (1.430 €) ist noch nicht
  beschlossen. Weicht das Wohngeld damit ab, steht dieser Betrag zusätzlich im
  Bereich „Wohngeld“, als „vorläufig“ gekennzeichnet; weitergerechnet wird
  damit nicht. Die Steuerschätzung rechnet schon mit dem geplanten Pauschbetrag
  oder mit höheren tatsächlichen Werbungskosten. Bewilligte Leistungen stehen
  mit dem Betrag laut Bescheid in der Check-Liste und zählen nicht als
  zusätzlich möglich; von Wohngeld und Grundsicherung zählt nur eine. Riester
  ohne älteren Vertrag steht ab 2027 nur als Höchstbetrag im Jahr da.
  **Bewilligte Leistungen**: Anträge und Bescheide zu Wohngeld, Kinderzuschlag,
  Grundsicherungsgeld (früher Bürgergeld) und Grundsicherung im Alter oder bei
  Erwerbsminderung mit Zeitraum, Betrag, Notiz und verknüpfter Einnahme. Der
  Termin „Weiterantrag“ wandert von der Erinnerung über das Ende zum spätesten
  Tag; ein Folgebescheid ab dem Folgetag oder der Haken beendet ihn. Enden zwei
  Bescheide derselben Leistung am selben Tag, ordnet die App den Folgebescheid
  über die verknüpfte Einnahme zu. Fristen werden nicht auf Werktage
  verschoben. Die App rechnet Bescheide nicht nach und ändert keine Einnahme
- **Szenarien** – Szenario- und Krisenrechner wie im Blatt „Szenarien“ der
  Mappe: Was wird aus dem monatlichen Saldo bei Jobverlust von Person 1 oder
  Person 2 (Arbeitslosengeld I statt Gehalt), bei Rente mit 63 (Netto-Rente
  abzüglich Abschlag), bei einem Zinsanstieg der Baufinanzierung und in einem
  frei wählbaren Szenario – und wie lange reichen die liquiden Reserven?
  Vergleich aller Szenarien mit dem Stand von heute, Reichweite und Monat, in
  dem die Reserven aufgebraucht wären, und einer Bewertung (tragbar, knapp,
  Defizit, kritisch). Einnahmen und Ausgaben sind der Durchschnitt des
  Jahresplans, die Reserven das liquide Vermögen, die Rente kommt aus dem
  Modul Rente, die Mehrbelastung aus der aktiven Baufinanzierung. Als Gehalt
  einer Person zählen Einnahmen der Kategorie „Gehalt“, die am Stichtag laufen
  und deren Bezeichnung „Person 1“ bzw. „Person 2“ oder den Namen der Person
  enthält (die Mappe zählt jede Zeile). Einzutragen sind die Annahmen (Sätze
  des Arbeitslosengelds, Rentenabschlag, frühester Rentenbeginn), Mehr- oder
  Minderausgaben je Szenario und das eigene Szenario
- **Versicherungscheck** – Bedarfsliste gegen die Verträge geprüft wie im Blatt
  „Versicherungscheck“ der Mappe: Was fehlt, was ist doppelt, was eher
  unnötig? Ein Vertrag gehört zu einer Versicherung, wenn sein Name den
  Suchbegriff enthält (Groß-/Kleinschreibung egal, `*` und `?` wie in Excel);
  gekündigte Verträge zählen bis zu ihrem Enddatum. Je Versicherung Priorität,
  Relevanz, gefundene Verträge, Jahresbeitrag und Status (fehlt, doppelt?
  prüfen, evtl. kündbar, evtl. nicht nötig, vorhanden, bei Bedarf prüfen), dazu
  die Versicherungsbeiträge aller Verträge der Kategorie „Versicherungen“, die
  am Stichtag nicht beendet sind, pro Jahr – im Jahresabschluss als
  „Versicherungsbeiträge im Jahr“ die Summe der Monate im Planjahr – und ihr
  Anteil an den geplanten Einnahmen. Die Liste startet mit den 14
  Versicherungen der Mappe und lässt sich ändern und ergänzen. „Relevant“ ist
  fest Ja oder Nein oder ergibt sich wie in der Mappe aus den übrigen Daten:
  Kfz bei Ausgaben mit „Kfz“ oder „Tanken…“, Wohngebäude und Elementar bei
  Wohnform Eigenheim (Modul Zuschüsse), Berufsunfähigkeit bei Arbeitnehmern,
  Risikoleben bei Kindern, Krediten über 50.000 € oder aktiver
  Baufinanzierung. Versicherungen ohne Vertrag in der App (z. B. über den
  Arbeitgeber) als „ohne Vertrag vorhanden“ markieren

**Jahreswechsel 2026/2027.** „Jahr abschließen“ nimmt Vermögen, Schulden,
liquide Mittel und Sparziele aus dem Stand zum 31.12.; ob Plan, Ist oder Ist +
Plan ins Archiv geht, wählt man selbst, und Kontostand laut Auszug und
Anfangssaldo des neuen Jahres stehen im selben Dialog. Steuer und Nebenkosten
können vorläufig bleiben, bis Bescheid oder Abrechnung da sind – das Dashboard
erinnert daran. Den letzten Abschluss kann man zurücknehmen, wenn er mit 1.4.0
oder neuer gemacht wurde; die Archivkopie bleibt liegen. Jedes archivierte Jahr
hat ein Jahresblatt mit Plan, Ist, Kontostand und Werten zum Jahresende. Die
Steuer- und Sozialparameter 2027 kommen mit dem Update und werden beim ersten
Start einmal eingetragen; eigene Werte bleiben stehen, darunter Kirchensteuer
und Zusatzbeitrag. Noch nicht beschlossene Werte sind als „vorläufig“ markiert,
und eine Übersicht zeigt nach dem Update, was eingetragen wurde. Die Datenbank
hat Stand 17 (22 neue Spalten in `Jahre`, drei neue Einstellungen).

**Neu in 1.5.0.** Einnahmen und Ausgaben haben einen Betragsverlauf: Mit
„Betrag ändern ab …“ trägst du eine Betragsänderung ein, der Eintrag bleibt
einer, und die Karte „Betragsverlauf“ zeigt seine Beträge. Verträge haben ein
Ende („Endet am“) und einen Beitragsverlauf; ein Klick auf einen Vertrag
öffnet seine Vertragsansicht mit allen Zahlungen. Kündigungsfristen gehen auch
in Wochen oder Tagen. Neu sind außerdem „Vertragsjahr beginnt am“, „Nach der
Mindestlaufzeit jederzeit kündbar“ und „Frist geprüft – läuft weiter“, dazu die
Termine „Vertrag endet“ und „Sonderkündigung prüfen“. Erfasste Zahlungen
lassen sich ändern und löschen; archivierte Jahre und festgehaltene Stände
bleiben dabei, wie sie sind. Jeder Vertrag hat eine „Notiz“ und eine
„Erlaubte Abweichung“, und der Kontoimport erkennt einen Vertrag auch an seiner
Vertragsnummer. Bei einigen Beträgen – Zuschüsse, Wunscheinkommen, geplante
Rate eines Sparziels, Nebenkosten-Vorauszahlung – schaltet ein Knopf im Feld
zwischen „pro Monat“ und „pro Jahr“ um. Zwei Zahlen ändern sich gewollt.
Budget und Dashboard zählen einen Vertrag erst ab dem Monat seines Beginns: Ein
Vertrag, der am 01.04. beginnt, fehlt im Budget von Januar bis März.
„Versicherungsbeiträge im Jahr“ ist ab 1.5.0 die Summe der Monate im Planjahr;
früher abgeschlossene Jahre behalten ihren Wert. Die Datenbank hat Stand 18
(drei neue Tabellen für Betrags- und Beitragsänderungen, sieben neue Spalten in
`Vertraege`).

**Neu in 1.6.0.** Das Haushaltsbuch kennt neben Ausgabe und Einnahme die Typen
„Erstattung“ und „Umbuchung“: Eine Erstattung mindert die Ausgaben ihrer
Kategorie im Monat des Datums, eine Umbuchung zwischen eigenen Konten zählt
weder als Einnahme noch als Ausgabe. Der Kontoimport macht aus einem Eingang
eine Einnahme, eine Erstattung oder eine Umbuchung und nie mehr von selbst
eine Zahlung; ein Stichwort kann sich einen Vertrag oder Kredit merken. Bisher
konnte ein Eingang als Zahlung übernommen werden; das senkte die Restschuld
eines Kredits und konnte im Zahlungscheck eine ausgebliebene Zahlung
verdecken. Solche vorhandenen Zahlungen bleiben; neue entstehen nicht mehr von
selbst. Für Zeilen, die noch in der Importliste stehen, gilt ab jetzt: Ein
Eingang auf ein Stichwort mit Ziel „Zahlungen“ wird eine Einnahme „Sonstiges“;
einer auf ein Stichwort mit „Kreditraten“ oder mit der von Hand gewählten
Kategorie „Kreditraten“ braucht eine Kategorie, deshalb kann die Zahl der
Buchungen ohne Kategorie im Dashboard steigen; ein Eingang mit von Hand
gewählter Kategorie, aber ohne von Hand gewähltes Ziel wird keine Zahlung
mehr, auch wenn sein Stichwort zu den Zahlungen führt; führt ein Stichwort
oder die Zeile die Kategorie „Umbuchung“, werden Abbuchungen Umbuchungen
(Abgang) und Eingänge Umbuchungen (Zugang); ein an der Zeile gespeichertes
Ziel „Zahlungen“ bleibt. Das Budget hat mit „Budget ändern ab …“ einen
Budgetverlauf und die Ansicht „Ganzes Jahr“. Unter jeder festen monatlichen
Ausgabe steht, ob die letzte Abbuchung zum Plan passt; der Jahresplan zeigt
die Zeile „Abweichung Einnahmen“, und die Mehrjahresübersicht zeigt die
Ausgaben je Kategorie über die Jahre. „Daten prüfen“ bietet an, frühere
Einnahme-Buchungen unter einer Kategorie, die nur in der Liste der Ausgaben
steht, als Erstattung zu führen. Die Datenbank hat Stand 19 (eine neue Tabelle
für Budgetänderungen, zwei neue Spalten in `Stichworte`).

**Neu in 1.7.0.** Das Haushaltsbuch hat die Unteransicht „Konten“. Nach dem
Update stehen alle Buchungen und Zahlungen beim Konto „Girokonto“, dem Konto aus
der Umstellung; ohne neue Eingabe rechnet die App wie bisher. Jedes Konto hat
Art, Inhaber, Kennung und einen Anfangsstand; Abgleiche mit dem Stand laut Bank
zeigen, bis wann ein Konto abgestimmt ist, und eine Änderung im abgestimmten
Zeitraum sagt, welcher Abgleich danach abweicht. Ab zwei Konten tragen Buchungen
und Zahlungen ein Konto, das Haushaltsbuch zeigt die Spalte „Konto“ und einen
Kontofilter, eine Umbuchung nennt ihr Gegenkonto, und der Kontoimport liest jede
Datei für ein Konto ein. Geld zwischen eigenen Konten erkennt die App beim
Einlesen als Übertrag: Sie sucht das Gegenstück auf dem anderen Konto, hält
unklare Umsätze zurück und fragt in „Überträge prüfen“, ob es „Umschichten“
(keine Ausgabe) oder eine „Sparrate“ (bleibt Ausgabe) ist. Fehlt auf dem anderen
Konto das Gegenstück, zeigt das Haushaltsbuch „Gegenbuchung fehlt“; dort trägst
du es nach, verbindest einen vorhandenen Umsatz oder sagst, dass das Geld vor
deinem Anfangsstand ankam oder nie ankam.
Ein Stichwort merkt sich das Gegenkonto, ein Vertrag sein Zielkonto, und „Daten
prüfen“ macht eine Ausgabe an ein eigenes Konto auf Wunsch zur Umbuchung. Was
übernommen, als erledigt gemerkt oder entfernt wurde, kommt beim nächsten
Einlesen nicht wieder; die Tabelle „Einlesevorgänge“ zeigt jede eingelesene
Datei. „Budget ändern ab …“ schlägt im Januar den 01.01. vor, das Fenster lässt
sich nicht kleiner als 1100 × 700 ziehen, und ein unlesbares Planjahr meldet
sich in Verträgen und Krediten mit einem Hinweis. „Daten prüfen“ meldet auch
Unstimmigkeiten an den Konten. Jahresplan, Prognose, Jahresabschluss und
Vermögen rechnen in 1.7.0 noch wie bisher; die Kontostände fließen dort mit
1.7.1 ein. Die Datenbank hat Stand 20 (vier neue Tabellen für Konten,
Abgleiche, Einlesevorgänge und den Importverlauf, 16 neue Spalten, darunter am
Stichwort ein Gegenkonto und zwei Merkmale für Überträge und am Vertrag ein
Zielkonto).

**Neu in 1.7.1.** Die Konten fließen in die Planung ein, sobald ein Konto einen
Anfangsstand hat; ohne einen rechnet die App wie bisher. Der Kontostand im
Jahresplan gilt dann für alle geführten Konten zusammen, und der Anfangssaldo –
in den Einstellungen jetzt „Anfangssaldo“ – steht für ihre Summe am 01.01.;
weicht er davon ab, sagt es ein Band, und „Summe übernehmen …“ öffnet den Dialog
„Anfangssaldo“ mit der Summe im Feld. Von selbst ändert die App den Anfangssaldo
nie. Ausgaben und Verträge können ein Sparkonto mit Anfangsstand als
„Zielkonto (optional)“ nennen: Die Sparrate bleibt Ausgabe in Saldo, Budget und
Sparquote, senkt den geplanten Kontostand aber nicht; was das im Monat
ausmacht, zeigt die Zeile „Auf eigene Konten“. **Hinweis:** Ein Zielkonto, das
ein Vertrag schon seit 1.7.0 trägt, wirkt jetzt sofort im Plan – hat das
Zielkonto einen Anfangsstand, steigt der geplante Kontostand um diese Raten. In
der Tabelle „Ist“ nimmt „Kontostand (Prognose)“ bis zum letzten vergangenen
Monat die Summe der Konten und rechnet danach mit dem Plan weiter, die Kennzahl
„Kontostand am 31.12.“ nennt diese Prognose neben dem Planwert, und ein Band
unter der Tabelle erklärt, wo die Summe der Konten von dem abweicht, was das
Haushaltsbuch erwarten lässt. Für vorbeigegangene Monate, bevor das erste Konto
zählt, zeigt die Prognose den Plan; was nach dem Schließen eines Kontos noch mit
ihm als Ziel- oder Gegenkonto gebucht wird, zählt nicht mehr als auf den
eigenen Konten geblieben, außer die Gegenbuchung dazu steht im Haushaltsbuch.
„Jahr abschließen“ rechnet im Abschnitt
„Kontostand 31.12.\<Jahr> – alle Konten“ mit der Summe der Konten: Steht sie
ganz laut Bank fest, ist „Laut Auszug“ damit vorbelegt, sonst bietet nach dem
31.12. ein Band sie zum Übernehmen an, und ein weiteres warnt, wenn der
Anfangssaldo nicht zur Summe der Konten am 01.01. passt. Das Jahresblatt nennt
dann „Summe der geführten Konten“, und „Aus dem Ist neu berechnen“ trägt einen
fehlenden Kontostand aus den Konten nach, wenn ihre Summe ganz laut Bank
feststeht. Nach dem Jahreswechsel gleicht die Checkliste den Anfangssaldo mit
der Summe der Konten am 31.12. ab, und „Jahr bearbeiten“ nennt einen Kontostand
aus den Konten „Summe der geführten Konten“. Eine Vermögensposition lässt sich
unter „Geführtes Konto“ mit einem Konto verknüpfen; „Kontostand neuer“ in der
Tabelle zeigt, wenn dessen Stand laut Bank neuer ist, und „Stand übernehmen“ im
Dialog trägt ihn ein – von selbst schreibt die App ihn nie. „Daten prüfen“
meldet ein Konto an mehreren Positionen und bietet „Verknüpfung entfernen“ an,
ohne sich dafür von selbst zu öffnen. Beim Einlesen von Kontoauszügen ändert
sich viererlei: Ein Stichwort unter „Umbuchung“, das das Konto der Zeile selbst
nennt, bucht Eingänge und Abbuchungen, zu denen die App kein Gegenstück findet,
ohne Nachfrage als Umbuchung (Zeilen mit Gegenstück ordnet sie wie jeden
anderen Übertrag ein) – liegt die andere Seite auf einem Konto, für das du
keine Auszüge einliest, buch sie dort von Hand, sonst stimmt dessen Kontostand
nicht, und leg ein solches Stichwort nicht für Texte an, die auch von fremden
Konten, als Zinsen oder als Gebühr kommen; trägt eine Zeile das eigene Konto
als Gegenkonto, zählt das wie „kein Gegenkonto“; unter einer von Hand gewählten
Kategorie bleibt ein Sparkonto nur Gegenkonto, wenn die Kategorie zu den
Ausgaben gehört; und das Konto eines Stichworts, dessen Kategorie weder
„Umbuchung“ ist noch zu den Ausgaben gehört, erklärt keinen Übertrag mehr. Bucht
eine Zeile mit gespeichertem „Kein Übertrag“ ihr Stichwort trotzdem als
Umbuchung, sagt das die Spalte „Kategorie“ der Importliste („trotz „Kein
Übertrag“: Stichwort …“). Steht bei „Gegenbuchung fehlt“ die Gegenseite schon
als Umbuchung ohne Gegenkonto auf dem anderen Konto, wählt der Dialog den Weg,
der einen vorhandenen Umsatz verbindet, mit dieser Umbuchung vor. In „Überträge
prüfen“ sagt das Band nach „Übernehmen“ jetzt, dass ein früherer Schritt die
Einträge verändert hat, die nicht übernommen wurden, und dass du sie prüfen und
dann übernehmen sollst. Neun Steuer- und Sozialwerte für 2027 stehen jetzt fest
und gelten nicht mehr als „vorläufig“, ohne dass sich eine Zahl ändert; die
übrigen 18 vorläufigen Werte bleiben es, bis ein späteres Update sie bestätigt
oder berichtigt. Deine eigenen Werte bleiben stehen, und nach dem Update zeigt
die App einmal von selbst die Übersicht „Werte 2027 aktualisiert“. Die Datenbank
bleibt bei Stand 20; wie es zurück zu 1.7.0 geht, steht unter „Umstellung der
Datenbank“.

**Neu in 1.8.0.** Termine lassen sich abhaken: Das Häkchen rechts in der Zeile
öffnet einen Dialog mit Datum und Notiz, die Meldung danach bietet
„Rückgängig“, und der Filter „Erledigt“ zeigt den Verlauf, in dem sich ein
Haken ändern oder zurücknehmen lässt. Abgehakte Termine mahnen nirgends mehr –
weder in der Liste noch auf dem Dashboard noch bei Windows. Bei
Kündigungsfristen stehen „Läuft weiter …“ (mit Verlängerung) bzw. „Erledigt …“
und „Gekündigt – Enddatum eintragen …“ zur Wahl; ein Vertrag ohne Verlängerung
kennt jetzt „Frist geprüft“, danach mahnt die Frist auch nach ihrem Ablauf
nicht mehr. Eigene Termine können sich in ganzen Monaten wiederholen, auf
Wunsch bis zu einem Datum, und haben eine Notiz; Ändern und Löschen gelten für
die ganze Reihe, vorhandene Termine bleiben einmalig. Neu in der Liste sind
„Beitrag fällig“ für Verträge mit vierteljährlichem, halbjährlichem oder
jährlichem Beitrag – aus der letzten Zahlung, sonst aus „Vertragsjahr beginnt
am“ oder dem Beginn –, „Einnahme fällig“ und „Ausgabe fällig“ für nicht
monatliche Posten mit Beginn sowie „Einnahme endet“ und „Ausgabe endet“.
Damit ein solcher Posten seinen Zahltag bekommt, trägt man als Beginn einen Tag
ein, an dem schon gezahlt wurde. Die Vertragsliste nennt unter dem Intervall
die nächste Fälligkeit: nach einer erfassten Zahlung die des Zahlungschecks
(letzte Zahlung plus ein Intervall), sonst den Tag von „Beitrag fällig“; ohne
erfasste Zahlung sagt die Vertragsansicht unter „Nächste Fälligkeit“, ob der
Tag aus dem Vertragsjahr oder dem Beginn gerechnet ist. Bleibt eine Zahlung
länger als 30 Tage aus, steht „Beitrag fällig“ in der Terminliste schon auf
dem nächsten Tag im Rhythmus, und vor dem Beginn eines Vertrags steht dort
keiner; der Zahlungscheck rechnet davon unberührt weiter aus der letzten
Zahlung. Erinnerungen je Gruppe: Im Dialog
„Benachrichtigungen“ bekommt jede der acht Gruppen von Terminen einen eigenen
Vorlauf (bis 60 Tage) oder „Nicht erinnern“; ohne eigene Wahl bleibt alles wie
bisher, und „Vorab erinnern“ für alle geht jetzt ebenfalls bis 60 Tage. Ohne
Haken und Wiederholungen zeigt und rechnet die App wie bisher; gewollt anders
ist, dass die neuen Termine „Beitrag fällig“, „Einnahme fällig“, „Ausgabe
fällig“, „Einnahme endet“ und „Ausgabe endet“ von selbst aus vorhandenen
Verträgen und Posten entstehen und in der Liste, in der Zahl der
dringenden Termine auf dem Dashboard und in den Erinnerungen mitzählen.
Die Datenbank hat Stand 21 (eine neue Tabelle für erledigte Termine, drei neue
Spalten in `Termine`, zwei noch ungenutzte in `Abrechnungen` und eine neue
Einstellung); wie es zurück zu 1.7.x geht, steht unter „Umstellung der
Datenbank“.

**Neu in 1.8.1.** Einmalige Posten lassen sich abhaken: Im Jahresplan und am
Termin „Abrechnung: …“ hakt man einen Posten mit „Bezahlt am“ und, wenn es
anders kam, dem tatsächlichen Betrag ab. Die Liste zeigt Plan, Ist und
Abweichung, der Termin verschwindet, und unter „Erledigt“ in der Terminliste
steht er wieder. In der Oberfläche heißen die bisherigen „Abrechnungen“ des
Jahresplans jetzt „Einmalige Posten“; Termin und Bereich in der Terminliste
heißen weiter „Abrechnung: …“ und „Abrechnungen“. Ein abgehakter Posten zählt im
Jahresplan im Monat der Zahlung und mit dem tatsächlichen Betrag – auch über den
Jahreswechsel; schon abgeschlossene Jahre behalten ihre Werte. Die Prognose des
Kontostands rechnet einen überfälligen, nicht abgehakten Posten im laufenden
Monat mit. Was vor dem Update fällig war, gilt als erledigt („Vergangen“) und
steht nicht mehr als Termin da. Beim Übernehmen ins nächste Jahr ist der Betrag
mit dem tatsächlichen vorbelegt, wenn einer festgehalten ist. Die Startseite
zeigt in der neuen Karte „Nächste Termine“ statt einer bloßen Zahl die Termine
selbst: Überfälliges und die nächsten 30 Tage, aufgefüllt mit den folgenden
Terminen bis zu sechs Zeilen, darunter „+ n weitere“. Ein Klick öffnet den
Termin in seinem Modul, ein eigener Termin öffnet sich zum Bearbeiten; die Karte
steht auch auf einer sonst leeren Startseite, sobald es Termine gibt. „Beitrag
fällig“ heißt innerhalb der „Toleranz Zahlungen“ (Vorgabe 7 Tage) nach dem
Zahltag „Dringend“ und erst danach „Überfällig“, mit derselben Toleranz wie der
Zahlungscheck; die Zahl der dringenden Termine ändert sich dadurch nicht. Die
Beschreibung der Einstellung sagt jetzt richtig „nach mehr als so vielen Tagen“.
Die Hinweise sind jetzt geordnet: oben „Zu erledigen“ mit allem, was eine Frist
hat oder etwas von dir braucht, darunter „Lage“; in jeder Gruppe Rot vor Gelb
vor Info, die Erinnerung zum Jahresende bleibt ganz oben. Was in Ordnung ist,
fasst die Zeile „… weitere in Ordnung“ zusammen, wenn alles in Ordnung ist, die
Zeile „Alle … Hinweise in Ordnung“; sie lässt sich aufklappen und bleibt
aufgeklappt, bis du die App schließt. Die Zeile „Termine: überfällig oder in den
nächsten 30 Tagen“ entfällt, an ihre Stelle tritt die Karte „Nächste Termine“;
neu ist der Hinweis „Einmalige Posten: überfällig“. „Bestand und Schulden“ zeigt
zusätzlich das Nettovermögen, sobald Vermögen erfasst ist, und – mit einem Konto
mit Anfangsstand, sobald ein Monat des Planjahres vorbei ist – „Kontostand
31.12. (Prognose)“, dieselbe Zahl wie im Jahresplan; das Cashflow-Diagramm
daneben wächst mit, damit beide Karten gleich hoch bleiben. Im schmalen Fenster
stehen „Nächste Termine“ und „Hinweise“ direkt unter den Kennzahlen. Die
Datenbank bleibt bei Stand 21 (neu ist nur die Einstellung `einmalig_offen_ab`,
der Tag, an dem die App das Abhaken zum ersten Mal kannte); wie es zurück zu
1.8.0 geht, steht unter „Umstellung der Datenbank“.

**Neu in 1.9.0.** Das Modul Steuer führt jede Steuererklärung einzeln: Abgabe,
„keine Erklärung“ und Bescheid mit Vergleich zur Schätzung vom Tag der Abgabe.
Verheiratete geben eine gemeinsame oder je eine eigene Erklärung ab, nicht
Verheiratete je eine eigene. Neu sind Steuerklasse und Lohnersatz je Person,
die Gründe der Abgabepflicht, ein vorläufiger Lohn aus dem Vorjahr und Termine
für Abgabe, Einspruch und Nachzahlung. Haben bei einer gemeinsamen Erklärung
beide Arbeitslohn, fragt die App nach den Steuerklassen. **Ohne gemeinsame
Veranlagung ändern sich Zahlen, ohne dass du etwas eingibst:** Bis 1.8.1 legte
die App Sparer-Pauschbetrag, zumutbare Belastung, § 35a, Solidaritätszuschlag,
Kirchensteuer und Abgabepflicht zweier Personen zusammen, obwohl es zwei
Erklärungen sind. Jetzt rechnet sie jede Person für sich. Ist für eine der
beiden Personen selbst nichts eingetragen, zählt ihre Hälfte gemeinsamer Belege
und Kapitalerträge nicht mit; die App sagt es. Lebst du allein, zählen
gemeinsam erfasste Belege jetzt ganz bei dir; bisher ging bei manchen Abzügen
die Hälfte verloren. Bei gemeinsamer Veranlagung bleiben alle Beträge der
Schätzung gleich; Abgabepflicht und Frist können anders ausfallen, weil die App
mehr Gründe prüft. Fällt eine Abgabefrist auf ein Wochenende oder einen
bundesweiten Feiertag, nennt die App den nächsten Werktag – für 2026 den
02.08.2027 statt des 31.07.2027. Die Arbeitnehmersparzulage in den Zuschüssen
ist berichtigt: höchstens 123 € statt 136,30 € im Jahr je Arbeitnehmer. Sie
steht nur noch als Jahresbetrag da, weil sie nicht monatlich gezahlt wird;
„Zusätzlich möglich pro Monat“ fällt deshalb kleiner aus. Bei zwei Erklärungen
prüft die App Sparzulage und Wohnungsbauprämie je Person. Art der Erklärung,
Kinderzahl, Status und Kirchensteuer hält die App mit Abgabe, Bescheid oder
„keine Erklärung“ für das Jahr fest; ändern sie sich später, fragt sie, welche
früheren Jahre die bisherigen Angaben behalten. Die § 35a-Beträge der
Nebenkostenabrechnung lassen sich für ein Steuerjahr festhalten und gehen mit
der nächsten Abrechnung nicht mehr verloren. Die Startseite nennt, woher das
Ergebnis der Steuer stammt, meldet eine abgelaufene Abgabefrist und führt bei
fehlendem Bescheid ins Modul Steuer. Die Datenbank hat Stand 22 (fünf neue
Tabellen, elf neue Spalten in `Steuerbelege`, `Steuerangaben`,
`Nebenkosteneckdaten` und `Personen` und eine neue Einstellung; zwei der
Tabellen und drei der Spalten sind noch ungenutzt); wie es zurück zu 1.8.x
geht, steht unter „Umstellung der Datenbank“.

**Neu in 1.9.1.** Das Modul Steuer führt Vorauszahlungen ans Finanzamt: vier
übliche Termine auf einmal oder einzelne Raten, mit Haken für die Zahlung,
Termin und Anrechnung in der Schätzung. Solange du keine Rate einträgst, ändert
sich dadurch keine Zahl. Offene Raten zählen bis zum 31.12. des Steuerjahres
als geplant, danach nur bezahlte. Die Kirchensteuer der Raten wirkt über das zu
versteuernde Einkommen auch auf Grenzen im Modul Zuschüsse. Aus einer Ausgabe
oder einer Vertragszahlung machst du mit „Als Steuerbeleg …“ einen Beleg mit
Datum, Betrag und Beschreibung. Löschst du die Zahlung, bleibt der Beleg, außer
du löschst ihn mit. Steuerbelege eines Jahres und die angezeigten Buchungen im
Haushaltsbuch speicherst du als CSV oder kopierst sie, zum Beispiel für Excel.
Das Modul Zuschüsse führt bewilligte Leistungen: Bescheide zu Wohngeld,
Kinderzuschlag, Grundsicherungsgeld und Grundsicherung im Alter oder bei
Erwerbsminderung mit Zeitraum und Betrag. Vor dem Ende steht „Weiterantrag“ in
den Terminen, und die App sagt, wenn die verknüpfte Einnahme nicht zum Bescheid
passt. Die Zuschüsse rechnen das Wohngeld ab dem Planjahr 2027 nach den neuen
Regeln, bitten einmal, Mietenstufe und Freibetrag zu prüfen, berücksichtigen
bewilligte Leistungen, zählen Wohngeld und Grundsicherung nicht mehr zusammen,
erkennen Kindergeld an der Bezeichnung und nennen die Riester-Förderung ab
2027. Unter „Einstellungen › Personen“ steht je Person „Hat oder hatte Kinder“.
Davon hängt der Pflegebeitrag auf die gesetzliche Rente ab, im Modul Rente und
in der Steuerschätzung, für alle Jahre. Ohne Angabe richtet sich die App wie
bisher nach den Kindern im Haushalt; rechnet sie dabei mit dem höheren Beitrag
für Kinderlose, sagt sie es. Hat die App bisher den Zuschlag gerechnet, sinkt
mit „Ja“ der Pflegebeitrag; weil er abziehbar ist, kann die geschätzte Steuer
dadurch etwas steigen. Den Abschlag für mehrere Kinder unter 25 Jahren und den
Beginn des Zuschlags nach dem 23. Geburtstag rechnet sie nicht. **Einige Zahlen
ändern sich, ohne dass du etwas eingibst:** Sind Wohngeld und Grundsicherung im
Alter beide möglich, zählt auch 2026 nur der höhere Betrag, bei 240 € und 180 €
also 240 € statt 420 € im Monat. Läuft in der Kategorie „Kindergeld &
Zuschüsse“ nur eine Einnahme ohne „Kindergeld“ im Namen, etwa Wohngeld, gilt
Kindergeld auch 2026 als nicht erfasst, und als zusätzlich möglich zählen 259 €
je Kind und Monat (2027: vorläufig 267 €) statt bisher 0 €. Bei Riester sinkt
„Zusätzlich möglich“ ab dem Planjahr 2027 ohne Beleg um 14,58 € im Monat je
Arbeitnehmer und 25,00 € je Kind; dafür steht ein Höchstbetrag im Jahr da (ein
Arbeitnehmer, ein Kind: 840 € statt 475 €). Gibt es nur Belege ab 2027, steht
statt eines Betrags „–“; die Summe ändert sich dort nicht. Beispiel Wohngeld
2027: allein, 18.000 € Lohn, 3.000 € Werbungskosten, Mietenstufe IV, 550 €
Miete – 301 € statt 351 € im Monat. Ohne höhere Werbungskosten sind es 301 €
statt 307 €, weil das Wohngeld jetzt mit dem geltenden Pauschbetrag von 1.230 €
rechnet; das Ergebnis mit den geplanten 1.430 € steht zusätzlich als
„vorläufig“ da. Zwei Personen mit 18.000 € und 12.000 € Lohn, Mietenstufe IV,
700 € Miete: 240 € statt 251 €. Nahe der Einkommensgrenze kann das Wohngeld
ganz entfallen, allein mit 27.500 € Lohn 0 € statt 21 €; Bildung & Teilhabe und
Sozialtarife können sich mit ändern. Ab elf Personen mit sehr niedriger Miete
begrenzt die Miete samt Entlastungen das Wohngeld, im Beispiel auf 392 € statt
426 €. Bei Renten unter 102 € im Jahr geht nur noch die Rente selbst ab. Der
Bereich „Einkommen“ und die Kennzahl „Gesamteinkommen nach WoGG“ folgen ab 2027
dem geltenden Pauschbetrag, im Beispiel mit 978,25 € statt 875,00 € (ohne
höhere Werbungskosten statt 966,58 €). „Zuschüsse: zusätzlich möglich pro
Monat“ auf der Startseite zeigt dieselben geänderten Summen; statt „nichts“
kann dort „nur als Jahresbetrag“ stehen. Für vor dem 01.01.1940 Geborene
rechnet die App den Zuschlag für Kinderlose nicht mehr mit: Bei 1.500 €
gesetzlicher Rente sind es 2026 im Monat 54 € statt 63 €, 2027 54 € statt
67,50 €. Betroffen ist nur, wer kein Kind im Haushalt eingetragen hat. Die
Rente netto steigt dadurch, Versorgungslücke und Kapitalbedarf können sinken,
und das Szenario mit der Rente von Person 1 ändert sich mit; in den Zuschüssen
kann die Grundsicherung im Alter etwas kleiner ausfallen oder „Bedarf gedeckt“
heißen, und damit auch „Zusätzlich möglich“, der Rundfunkbeitrag und die
Sozialtarife. Weil weniger abziehbar ist, kann die geschätzte Steuer etwas
steigen. Alle anderen Beträge für 2026 bleiben gleich, abgesehen von den
genannten Änderungen in Zuschüssen, Rente, Szenarien und Steuer. Festgehaltene
Schätzungen und archivierte Jahre bleiben, wie sie sind. Kleinere
Verbesserungen: Scheitert das Speichern von Renten, Rentenanpassungen, Annahmen
zur Versorgungslücke, Angaben in den Zuschüssen, Kostenpositionen oder das
Löschen eines einmaligen Postens, bleibt der Dialog offen und nennt den Grund.
„Jahr abschließen“ nennt bei einem Fehler die richtige Ursache. In „Jahr
abschließen“, „Jahr bearbeiten“, „Einmalige Posten übernehmen“ und einigen
weiteren Dialogen rollt die App zum Feld, das noch fehlt. Die Steuerklasse des
Vorjahres wird auch dann vorgeschlagen, wenn sich dessen Schätzung nicht
rechnen lässt. Lange Namen und Hinweise sind in „Rente“ und „Jahr abschließen“
ganz zu lesen, ebenso der Fehlertext unter „Erstattung“ im Beleg. Die Datenbank
bleibt bei Stand 22 (neu ist nur die Einstellung `wohngeld_geprueft_ab`); wie
es zurück zu 1.9.0 geht, steht unter „Umstellung der Datenbank“.

**Neu in 1.10.0.** Das ändert sich am meisten: „Zähler & Nebenkosten“ führt
mehrere Wohnungen und Häuser, und jede Abrechnung der Nebenkosten bleibt als
eigene stehen. Neben dem nachgerechneten Ergebnis steht der Betrag laut
Abrechnung; ist er eingetragen, zählt er. Neue Termine erscheinen von selbst,
zum Zugang der Nebenkostenabrechnung und zur Jahresrechnung der Zähler, und
Windows erinnert auch an sie. An Zählern ohne festgehaltene Jahresabrechnung
steht nach einer Weile „Abrechnung fehlt“. Die Datenbank wird umgestellt;
zurück zu 1.9.x geht es nur mit der Kopie von vorher.

Eine Wohnung ist gemietet, ein eigenes Haus oder eine Eigentumswohnung, auf
Wunsch mit dem eigenen Anteil. Mit einer Wohnung bleibt fast alles, wie es war;
eine Auswahl erscheint erst ab der zweiten. Zu den Nebenkosten kommen getrennte
Heizkostenabrechnungen, Hausgeld mit Beschluss, Rücklage und Klagefrist, die
Pauschale, berichtigte Abrechnungen, Ein- und Auszug im Zeitraum, die Schlüssel
„Miteigentumsanteile“ und „Eigener Schlüssel“ und ein Stand der eigenen Prüfung
mit Einwendung und Belegeinsicht. Für § 35a trägst du ein, was du selbst
getragen hast, und hältst es je Abrechnung fest. Zähler lassen sich
abschließen, mit eigenem Ableseintervall führen und mit elf oder null
Abschlägen im Jahr; Ablesungen nennen auf Wunsch, wer abgelesen hat. „Jahr
abrechnen …“ führt durch alle Zähler, denen die Jahresabrechnung fehlt. Wird
ein Zähler am letzten Tag des Abrechnungsjahres getauscht, beginnt das neue
Jahr jetzt mit dem Stand des neuen. Berichtigst du das Ende einer
festgehaltenen Jahresabrechnung, zieht die mit ihr entstandene Ablesung mit;
danach und nach dem Löschen einer von mehreren bestimmt die späteste
Abrechnung, wann das Abrechnungsjahr beginnt. Fristen sind rechnerisch
ermittelt, ohne Gewähr.

**Einige Zahlen und Tage ändern sich, ohne dass du etwas eingibst:** Endet ein
Zeitraum am 28.02. vor einem Schaltjahr, ist der letzte Tag für den Zugang der
29.02.: beim Ende 28.02.2027 der 29.02.2028 statt des 28.02.2028. Haben zwei
Posten denselben Namen und dasselbe Intervall, das nicht monatlich ist, und
bekommt einer einen neuen Betrag, stimmen die Zahltage jetzt auch dann, wenn am
selben Tag auch beim anderen ein neuer Betrag beginnt, wenn der andere an
diesem Tag beginnt oder am Tag davor endet: Ein halbjährlicher Posten mit
Zahltagen am 01.02. und 01.08. bleibt dabei, statt auf den 01.07. und 01.01. zu
springen; ein doppelt genannter Zahltag entfällt dadurch. Solche Einnahmen und
Ausgaben ohne Beginn haben gar keinen Termin „fällig“ mehr, statt ab dem Tag
der Betragsänderung einen zu bekommen. Gehört eine von solchen Einnahmen, auch
monatlichen, zu einer bewilligten Leistung, steht an deren Ende nur noch
„Weiterantrag“ und nicht mehr zusätzlich „Einnahme endet“. Von den Zahltagen
hängen die Termine „fällig“, die Zuordnung zu Vorauszahlungen und bei solchen
Kapitalerträgen der Betrag im Steuerjahr ab. „Ø pro Tag“ zeigt kleine Werte,
etwa 0,034 m³ statt 0, und „–“ statt „∞“. In „Ablesungen“ und „Verbrauch je
Monat“ steht der Verbrauch bis zur ersten Ablesung mit seinen Kosten auch,
nachdem das Jahr abgerechnet ist; bisher fehlte er dort nach der ersten
Jahresabrechnung. Fehlt für ein Jahr der Satz nach § 35a, steht in „Zähler &
Nebenkosten“ ein Hinweis statt eines Betrags mit 20 %.

**Neue Termine und Hinweise erscheinen ohne neue Eingabe:**
„Nebenkostenabrechnung 2026 muss zugehen bis“ auch für bis zu zwei Zeiträume,
die du noch nicht angelegt hast. Der Termin bleibt länger als 30 Tage
überfällig stehen, ohne eingetragene Abrechnung bis zu zwölf Monate. Dazu
kommen „Abrechnungsjahr endet“ und danach „Jahresrechnung erwartet“, für Strom
bei einem Jahresende am 31.12.2026 am 11.02.2027. Sie zählen in der
Terminliste, auf der Startseite und in den Erinnerungen mit. Fällt die
Einwendungsfrist auf ein Wochenende oder einen Feiertag, steht der nächste
Werktag dabei, und „Überfällig“ heißt es erst danach. Die Startseite nennt
Zähler, deren Jahresabrechnung fehlt, und sagt bei genau 0 € „ausgeglichen“
statt „Guthaben“, ebenso die Liste der Zählerabrechnungen. Am Zähler stehen
„Rechnung erwartet“ und „Abrechnung fehlt“, auch wenn du für ihn noch nie eine
Jahresabrechnung festgehalten hast; hältst du keine fest, kannst du beim Zähler
den Abrechnungsbeginn auf das laufende Jahr stellen. Bei Stromzählern mit
Preisstand steht bis Ende 2027 ein Hinweis zum Jahreswechsel, solange kein
Preisstand für 2027 eingetragen ist. Ist ein Zeitraum länger als zwölf Monate,
steht ein Hinweis dabei, ebenso bei einem Zugang nach dem letzten Tag, wenn
mehr verlangt wird als vereinbart. „Daten prüfen“ kann einen Zählertausch
melden, nach dem noch der alte Stand gilt, und öffnet sich dafür nach dem
Update von selbst; geändert wird der Stand erst mit deinem Klick: Beginnt das
Jahr mit 1.600 statt 5 kWh, zeigt der Zähler bis dahin einen Verbrauch von
−1.195 statt 400 kWh.

**Einiges heißt anders, die Zahlen bleiben:** „laut Vermieter“ heißt „Ohne
Herausrechnen“, „laut App“ „nachgerechnet“, „Empfohlene Vorauszahlung“
„Rechnerische Vorauszahlung“, „Einwendungen möglich bis“ „Einwendungen beim
Vermieter bis“, „Steuerermäßigung daraus (ca.)“ „Rechnerische Ermäßigung, ohne
Höchstbetrag“, für 2027 bei Handwerkerleistungen mit „vorläufig“, und
„Prüftipps“ mit neuem Inhalt „Gut zu wissen“; nicht mitgezählte Positionen
heißen „herausgerechnet“ und sind gelb statt rot. Ob der Zugang innerhalb der
gerechneten Frist lag, steht mit neuen Worten da, bei einem Guthaben nur noch
das Datum. „Wohnsituation“ heißt „Nutzung“ mit „Gemietet“ und „Eigenes Haus“;
„Zuschüsse“ und Versicherungscheck behalten ihre Wörter. „In Ordnung“ heißt
„Kein Hinweis“, „Einheiten“ „Wohneinheiten“, „Direkt / Verbrauch“ „Verbrauch
oder fester Betrag“, „Kostenposition“ „Kostenart“, „Kosten gesamt (mein
Anteil)“ „Kosten (dein Anteil)“, „§ 35a festgehalten“ „Festgehalten“ und beim
Preisstand „Abschlag pro Monat“ „Abschlag“, mit „Zahlungen im Jahr“ daneben.
Beträge stehen mit Worten da, etwa „Nachzahlung 242,25 €“ statt „-242,25 €“,
und ein Betrag, der sich nicht rechnen lässt, heißt „nicht lesbar“. Ohne
eingetragene Kosten steht „–“ statt 0,00 €, beim „Ergebnis“ mit „noch kein
Ergebnis“ statt der Vorauszahlung als Guthaben. Unter „Rechnerische
Vorauszahlung“ steht nicht mehr der Unterschied zur bisherigen, sondern „pro
Monat, auf 5 € aufgerundet“. Beim eigenen Haus ohne Vorauszahlung heißt das
„Ergebnis“ „Kosten 3.000,00 €“ statt „Nachzahlung“, auch auf der Startseite;
dort steht die Zeile dann ohne Warnfarbe unter „… weitere in Ordnung“ statt
unter „Lage“. Die Zeile im Jahresabschluss bleibt. Ohne eingetragene
Vorauszahlung steht unter „Vorauszahlungen“ bei jeder Nutzung (bei der
Eigentumswohnung unter „Vorschüsse“) „–“ mit „keine eingetragen“ statt 0,00 €.
Ist eine monatliche eingetragen und fehlt der Zeitraum, steht dort „–“ über
„0 Monate × 160,00 €“ statt 0,00 €; auch „Rechnerische Vorauszahlung“ zeigt dann
„–“ statt 0,00 €. Sind die Nebenkosten eines abgeschlossenen Jahres noch
vorläufig und liegt das Ergebnis der Abrechnung schon vor, steht auf der
Startseite „Ergebnis übernehmen“ statt „Abrechnung fehlt“ und in der Kurzinfo
der Mehrjahresübersicht „Nebenkosten: Ergebnis noch nicht übernommen“. Eine
Ablesung ohne Notiz zeigt „–“. Unter einer Jahresabrechnung beginnt die Rechnung
der App mit „Nachgerechnet“ statt „Laut App“ und nennt mit „Danach“, was dabei
herauskommt.

**Im Bereich „Nebenkosten“** heißt der Knopf oben „Neue Abrechnung“, ebenso
Strg+N; „Neue Kostenart“ steht an der Tabelle. Dazu kommen eine Zeile zur
Wohnung, die Karten „Prüfung“ und „§ 35a“, diese mit dem Steuerjahr, die Zeilen
„Muss zugehen bis“ und „Davon mitgezählt“ und, sobald eingetragen, „Laut
Abrechnung“; ohne Abrechnung gibt es keine Kennzahlen. Der Dialog der Eckdaten
ist in Abschnitte gegliedert, und ohne Zeitraum sagt ein Band über der
Abrechnung „Zeitraum und Vorauszahlung fehlen noch.“ oder „Zeitraum fehlt
noch.“ Neue Kostenarten mit § 35a beginnen mit 0 % statt 100 % Arbeitskosten;
vorhandene bleiben. Nach einem geänderten Zugang fragt die App nicht mehr, ob
es eine neue Abrechnung ist, nur noch nach geänderten Tagen des Zeitraums; ein
eingetragener Zeitraum lässt sich ändern, aber nicht mehr leeren. Ein Klick auf
einen Termin öffnet den Zähler oder die Abrechnung, und der Haken an der
Einwendungsfrist schließt die Prüfung ab. „Nebenkosten: Ergebnis laut
Abrechnung eintragen …“ im Jahresblatt schlägt die Summe der Abrechnungen mit
einem Knopf vor, das Feld bleibt vorbelegt wie bisher. Im Dialog der Ablesung
steht neu, dass ein hier eingetragener Stand die Meldung an den Versorger nicht
ersetzt. Scheitert das Speichern in einem Dialog der Zähler, bleibt er mit den
Eingaben offen und nennt den Grund. „Daten prüfen“ hat eine neue Einleitung,
„Sicherung wiederherstellen“ sagt bei älteren Sicherungen, was danach fehlt,
die Liste der Sicherungen nennt „Stand 22“, und der Bericht nach dem Update
nennt „Abrechnungen der Nebenkosten“ statt „Eckdaten der Nebenkosten“. Die
Beschreibung des Moduls ist neu, und die Kurzanleitung hat ein Thema mehr.
Unverändert sind das Ergebnis der Nebenkosten, § 35a-Beträge, Hochrechnungen,
Checkliste, Jahresplan, archivierte Jahre und Zuschüsse, die Steuer bis auf die
genannten Kapitalerträge. Die Datenbank hat Stand 23 (eine neue Tabelle und
neue Spalten an zwölf vorhandenen; ein Teil der Spalten ist noch ungenutzt);
wie es zurück zu 1.9.x geht, steht unter „Umstellung der Datenbank“.

Tastatur: F1 öffnet die Hilfe, Strg+N legt im sichtbaren Modul einen neuen
Eintrag an (in der Detailansicht eines Vertrags oder Kredits erfasst es eine
Zahlung), Strg+F setzt die Schreibmarke ins Suchfeld (in Steuer und
Einstellungen über den Bereich „Belege“ bzw. „Steuerparameter“). In Dialogen
speichert die Eingabetaste aus einem Textfeld heraus – außer beim Abschließen
eines Jahres, beim Beenden einer Wohnung, beim Übernehmen einmaliger Posten,
beim Speicherort und beim Einlesen eines Kontoauszugs; in der Notiz eines
Vertrags, eines eigenen Termins oder zur Prüfung einer Abrechnung beginnt sie
eine neue Zeile, nicht aber in der Notiz beim Abhaken –, Esc bricht ab;
Rückfragen bestätigt sie nicht. Ein Datum lässt sich kurz schreiben
(„5.12.26“). Ohne Jahr liegt ein Datum, wo etwas geschehen ist (Buchungen,
Zahlungen, Belege, Ablesungen, Lieferungen, Gutschriften, der Eingang einer
Nebenkostenabrechnung, Stände im Vermögen), höchstens 31 Tage nach heute, sonst
im Vorjahr – „31.12.“ meint im Januar den Dezember davor; wo etwas ansteht
(Termine, das Zieldatum eines Sparziels), liegt es höchstens 31 Tage vor heute,
sonst im Folgejahr – „15.1.“ meint im Dezember den Januar danach. Die übrigen
Felder nehmen das laufende Jahr. Nach dem Verlassen des Felds steht das Datum
ausgeschrieben da. Bei Miete, Heizkosten, Zinsen, Tilgung, Grundsteuer und
sonstigen Einkünften in „Zuschüsse“, beim Wunscheinkommen der Rente, bei der
geplanten Rate eines Sparziels und bei der Nebenkosten-Vorauszahlung schaltet
ein Knopf im Feld zwischen „pro Monat“ und „pro Jahr“ um; unter dem Feld steht
dann der Betrag, der gespeichert wird.

Aufbau des Codes:

- `lib/core/excel` – Excel-Funktionen (PMT, FV, PV, NPER, CUMIPMT, CUMPRINC,
  EDATE, EOMONTH, DATEDIF, YEARFRAC, ROUND, ROUNDUP, Suchmuster wie in
  ZÄHLENWENNS) mit Excel-gleichem Ergebnis
- `lib/domain` – Fachlogik: Einkommensteuer-Tarif, Parameter je Jahr,
  Monatswerte, Kündigungsfristen, Zahlungscheck, Kreditrechnung, Tilgungsplan,
  Aufteilung nach Personen, Ist-Summen, erstes Jahr mit Daten, Jahresplan mit
  Abweichung der Einnahmen und Ausgaben, Terminliste, Dashboard-Kennzahlen,
  Budgetvergleich mit Budgetverlauf und Jahresansicht, Vermögen und Sparziele,
  Zähler, Nebenkostenabrechnung, Wohnungen, Hausgeld und Fristen der
  Abrechnung, Baufinanzierung, Jahresabschluss, Mehrjahresübersicht, Ausgaben
  je Kategorie und Jahr, Steuerschätzung mit Belegauswertung, Steuererklärungen
  mit Abgabepflicht und Fristen, Vorauszahlungen ans Finanzamt mit Anrechnung
  und Deckung von Zahltagen, Rentenplanung, Wohngeld mit den Regeln je Planjahr
  und Zuschussprüfung, bewilligte Leistungen mit Fristen und Folgebescheiden,
  Szenarien, Versicherungscheck, Kontoimport (CSV lesen, Stichwörter,
  Dubletten), Tabellenausgabe (CSV schreiben, Zwischenablage), Erinnerungen an
  Termine (auch je Gruppe), wiederkehrende eigene Termine, Zahltage von
  Beiträgen und Posten, erledigte Termine in der Terminliste, Betragsänderung
  ab einem Monat, Betrags- und Beitragsverlauf, Laufzeit eines Vertrags bis zu
  seinem Ende, Zusammenführen geteilter Einträge, Abgleich der Einnahmen und
  der festen Ausgaben mit dem Haushaltsbuch, Rentenverlauf mit Anpassungen,
  Versionsnummern und Veröffentlichungen für die Suche nach Updates, Hinweis
  zum Alter der Sicherung im zweiten Ordner, Prüfung der Daten auf Einträge
  ohne Ziel, Konten (Konto aus der Umstellung, Hauptkonto, Kontostände und
  Abgleiche), gemerkte Spalten des Kontoimports und Wiedererkennung
  eingelesener Umsätze
- `lib/data` – SQLite-Datenbank (drift) für die Tabellen der Module, Grunddaten,
  Datenzugriff je Modul
- `lib/ui` – Thema, Seitenleiste und Modul-Screens nach dem Figma-Entwurf
- `lib/app` – App-Rahmen, gemeinsame Anbieter, der Dienst für
  Windows-Benachrichtigungen (Paket `flutter_local_notifications`), der
  Dienst für den Speicherort der Daten (`speicherort.dart`), Start der
  Datenbank, Sicherungen und die Dateien im Datenordner (`datenbankstart.dart`,
  `sicherung.dart`, `sicherungslauf.dart`, `datendateien.dart`), die Suche nach
  Updates (`aktualisierungsdienst.dart`, `updatepruefung.dart`) und Name,
  Version und Adressen der App (`version.dart`)
- `tool/installer` – Skript des Installationsprogramms (Inno Setup) und das
  Skript, das es baut

Design: Die Screens sind in einer Figma-Datei („Finanzplanung – App-Design“)
entworfen. Farben und Maße stehen dort als Variablen und in
`lib/ui/design/tokens.dart` unter denselben Namen.

## Arbeiten

```powershell
flutter test                 # alle Tests
flutter run -d windows       # App starten
dart run build_runner build  # nach Änderungen an lib/data/db/datenbank.dart
python tool/app_symbol.py    # App-Symbol neu erzeugen (braucht Pillow)
flutter build windows --release   # Release-Build für den täglichen Gebrauch
```

Der Release-Build liegt danach unter
`build\windows\x64\runner\Release\finanzplanung.exe`. Der Ordner gehört
zusammen (Programmdatei, DLLs und `data`), ist rund 35 MB groß und lässt sich
als Ganzes an einen anderen Ort kopieren. Nach dem Verschieben die App einmal
starten: Sie trägt ihren Ort für die Benachrichtigungen bei jedem Start neu
ein. `flutter clean` löscht den Ordner; ein neuer Build ersetzt ihn.

Eine Verknüpfung „Finanzplanung“ im Startmenü legt `tool\startmenue.ps1` an –
ohne Angabe auf den Release-Build im Projektordner, mit `-Exe <Pfad>` auf eine
Kopie an anderem Ort, mit `-Entfernen` wieder weg:

```powershell
powershell -NoProfile -File tool\startmenue.ps1
```

Das Skript in einem gewöhnlichen Terminal aufrufen, nicht aus einem verpackten
Programm heraus (siehe unten) – sonst sieht das Startmenü die Verknüpfung nicht.
Das Installationsprogramm legt eine Verknüpfung gleichen Namens an; sie ersetzt
die des Skripts.

### Installationsprogramm und Veröffentlichung

`tool\installer\bauen.ps1` erstellt den Release-Build und verpackt ihn mit
[Inno Setup](https://jrsoftware.org/isinfo.php) (6.3 oder neuer) zu
`dist\Finanzplanung-Setup-<Version>.exe`; die Laufzeit von Visual C++ liegt
bei. Mit `-OhneBuild` verpackt das Skript den vorhandenen Release-Build, mit
`-Ziel <Ordner>` kopiert es das Ergebnis zusätzlich dorthin. Was das
Installationsprogramm tut, steht in `tool\installer\finanzplanung.iss`.

```powershell
powershell -NoProfile -File tool\installer\bauen.ps1
```

Eine neue Version veröffentlichen:

1. Die Version in `pubspec.yaml` (`version:`) und in `lib/app/version.dart`
   (`appVersion`) erhöhen – ein Test prüft, dass beide übereinstimmen.
2. Ändert die Version das Schema der Datenbank (`AppDatenbank.schema`), eine
   Datenbank im neuen Stand zu den Altständen legen – siehe „Umstellung der
   Datenbank“.
3. `flutter test`, dann `tool\installer\bauen.ps1`.
4. Committen und pushen, dann die Veröffentlichung anlegen. Das Tag heißt
   `v<Version>`, der Anhang `Finanzplanung-Setup-<Version>.exe`; der Text
   erscheint in der App unter „Was ist neu“:

```powershell
gh release create v1.0.1 dist\Finanzplanung-Setup-1.0.1.exe --title "Finanzplanung 1.0.1" --notes "- Was sich geändert hat"
```

Die App liest `releases/latest` des Projekts auf GitHub (Entwürfe und
Vorabversionen zählen nicht) und vergleicht das Tag mit ihrer eigenen Version.
Sie lädt nur einen Anhang dieses Projekts mit dem genannten Namen, und nur,
wenn GitHub dazu eine Prüfsumme (SHA-256) ausweist; nach dem Laden müssen Größe
und Prüfsumme stimmen. Sonst richtet sie nichts ein und verweist auf den
Browser. Die geladene Datei liegt unter `%TEMP%\finanzplanung-update`. Ist die
App installiert, startet sie das Installationsprogramm mit
`/SILENT /NEUSTART` und beendet sich – es wartet auf ihr Ende, richtet die neue
Version ein und öffnet die App wieder. Eine nur kopierte App (ohne
Deinstallationsprogramm im Ordner) öffnet das Installationsprogramm mit seinen
Fragen. Wann zuletzt gesucht wurde und ob die Suche beim Start läuft, steht je
Rechner in `aktualisierung.json` im Standardordner (siehe unten).

Zum Ausprobieren, ohne eine vorhandene Verknüpfung, die Anmeldung oder die
Installation der echten App anzufassen, lassen sich die Namen und Kennungen
beim Bauen überschreiben (`ISCC /DAppVersion=1.0.0
/DVerknuepfung="Finanzplanung (Probe)" /DAppKennung=… /DKlickKennung=…
/DInstallationskennung=… tool\installer\finanzplanung.iss`) und das Ziel beim
Einrichten vorgeben (`/DIR=<Ordner>`). Mit eigener Installationskennung findet
ein späteres Probe-Update nur die Probe wieder, nie die echte Installation.

Das App-Symbol (Figma: „Bausteine / App-Symbol“) ist das Zeichen aus der
Seitenleiste: eine Kachel in Primär-Container mit drei Balken.
`tool/app_symbol.py` zeichnet es in neun Größen von 16 bis 256 Pixeln nach
`windows/runner/resources/app_icon.ico` (Programmdatei, Fenster, Taskleiste)
und nach `assets/symbol.png` (Windows-Benachrichtigungen); die Farben stehen
oben im Skript.

Die Tests vergleichen die Dart-Logik zeilenweise mit den Werten, die Excel in
der Original-Mappe berechnet hat. Nach Änderungen an der Mappe die Vergleichs-
daten und Grunddaten (auch die Wohngeldtabellen in
`lib/data/seed/wohngeldtabellen.dart`, die Bedarfsliste der Versicherungen in
`lib/data/seed/versicherungen.dart` und die Stichwörter des Kontoimports in
`lib/data/seed/stichworte.dart`) neu erzeugen:

```powershell
python tool/finanzmappe_export.py "Finanzplaner 2026.xlsx"
```

Die Mappe selbst gehört nicht zum Repository (siehe `.gitignore`); ohne sie
laufen alle Tests, nur der Export lässt sich nicht neu erzeugen.

### Speicherort der Daten

Die App speichert ihre Daten lokal in der Datei `finanzplanung.sqlite`, ohne
weitere Einstellung unter `%APPDATA%\de.finanzplanung\finanzplanung`
(Standardordner). Beim Jahresabschluss entsteht im selben Ordner eine
vollständige Kopie mit dem Stand vor dem Jahreswechsel,
`finanzplanung-archiv-<Jahr>.sqlite`.

Unter „Einstellungen › Allgemein › Speicherort der Daten“ lässt sich ein
anderer Ordner wählen:

- **Leerer Ordner** – die App kopiert die Datenbank samt Jahresarchiven,
  Ständen zum Jahresende, Sicherungen, Kopien vor Updates und Ständen vor einer
  Wiederherstellung hinein und arbeitet sofort dort weiter. Am alten Ort wird
  nichts gelöscht.
- **Ordner mit vorhandener Datenbank** – entweder mit dieser weiterarbeiten
  (etwa auf einem zweiten Rechner) oder sie durch die jetzigen Daten samt den
  genannten Kopien ersetzen; die vorhandene Datei wird dabei nicht gelöscht,
  sondern in `finanzplanung-ersetzt-<Datum>.sqlite` umbenannt.
- Eine Datei, die keine Datenbank der App ist, eine Datenbank aus einer
  neueren Version und ein Ordner ohne Schreibrecht werden abgelehnt.

Den gewählten Ordner merkt sich die App in `speicherort.txt` im
Standardordner. Fehlt die Datenbank beim Start im gewählten Ordner (Laufwerk
oder Cloud-Ordner nicht verbunden), legt die App dort keine neue, leere
Datenbank an, sondern fragt: erneut versuchen, eine Sicherung zurückholen
(falls dort welche liegen), anderen Ordner wählen oder zurück zum
Standardordner. Fehlt sie im Standardordner, während dort Sicherungen, Kopien
vor Updates oder Stände vor einer Wiederherstellung liegen, legt die App
ebenfalls keine leere an, sondern bietet an, eine Sicherung zurückzuholen, es
erneut zu versuchen oder bewusst leer zu beginnen. In einem Cloud- oder
Netzordner darf die App immer nur auf einem Gerät gleichzeitig geöffnet sein.

**Sicherungen.** Rund fünf Sekunden nach dem Start und danach stündlich prüft
die App, ob es von heute schon eine Sicherung gibt; wenn nicht, legt sie im
Datenordner `finanzplanung-sicherung-<JJJJ-MM-TT-HHMMSS>.sqlite` an. Vorher
prüft sie die Datei immer gründlich (`integrity_check`). Meldet SQLite einen
Schaden, entsteht keine Sicherung und nichts wird weggeräumt; ein Hinweis führt
zu den Sicherungen. Lässt sich die Datei nur gerade nicht prüfen – etwa weil
ein anderes Programm sie sperrt –, gilt das nicht als Schaden: Der Dialog
„Sicherungen“ sagt, dass die Sicherung nachgeholt wird, und der nächste Lauf
versucht es erneut. Es bleiben die neuesten 14 Sicherungen (wählbar 7, 14, 30
oder 60; auch die von Hand angelegten zählen), dazu die letzten drei Stände vor
einer Wiederherstellung (`finanzplanung-vor-wiederherstellung-…`); den Stand,
den ein Wiederherstellen gerade beiseitegelegt hat, räumt die App bis zum
Beenden nicht weg. Jahresarchive, Stände zum Jahresende und ersetzte
Datenbanken räumt sie nie weg. Beim ersten Start im neuen Jahr kopiert sie
zusätzlich die erste Sicherung des Jahres als
`finanzplanung-jahresende-<JJJJ>.sqlite` (Stand zum 31.12. des Vorjahrs),
sofern noch eine Sicherung aus dem alten Jahr daliegt; ein gewählter zweiter
Ordner bekommt sie ebenfalls und behält sie. Ein zweiter Ordner, etwa auf einem
USB-Stick, bekommt bei jedem Lauf die jüngste Sicherung, falls sie ihm fehlt,
und behält ebenso viele; ist seine jüngste älter als 14 Tage, weisen der
Dialog, das Dashboard und ein Punkt an „Einstellungen“ darauf hin. Beim
Wiederherstellen legt die App den jetzigen Stand als „Vor Wiederherstellung“
beiseite; eine Sicherung aus einer älteren Version stellt sie um, eine aus
einer neueren lehnt sie ab. Eine Sicherung aus einer Version vor 1.8.0 bringt
keine Haken an Terminen, keine Wiederholungen und keine Notizen eigener
Termine mit; die Erinnerungen gelten danach wieder für alle Gruppen gleich.
Eine Sicherung aus einer Version vor 1.9.0 bringt keine Abgaben, Fristen und
Bescheide der Steuererklärungen, keine festgehaltenen Angaben je Steuerjahr zu
Haushalt und Personen und keine festgehaltenen § 35a-Beträge mit; auch die
Wahl, ob jede Person eine eigene Erklärung abgibt, ist danach zu prüfen. Ein
Haken am Termin „Steuererklärung“ gilt weiter als abgegeben. Auch
Vorauszahlungen, bewilligte Leistungen, Verknüpfungen von Belegen mit Zahlungen
und Buchungen und die Angabe, ob jemand Kinder hat oder hatte, fehlen danach.
Eine Sicherung aus einer Version vor 1.10.0 bringt eine Wohnung und höchstens
eine Abrechnung der Nebenkosten mit; weitere Wohnungen und Abrechnungen,
Beträge laut Abrechnung, der Stand der Prüfung und abgeschlossene Zähler fehlen
danach. Ist ein zweiter Ordner gewählt, bleiben Anzahl und Ordner danach, wie
sie waren. Über „Aus Datei wiederherstellen …“ lässt sich auch eine Datei von
anderswo zurückholen, und ein Start, bei dem sich die Datenbank nicht öffnen
lässt, bietet das ebenfalls an.

**Nur ein Fenster.** Läuft die App schon, holt ein zweiter Start ihr Fenster
nach vorn und endet – zwei Fenster arbeiteten sonst auf derselben Datenbank.
Das gilt auch zwischen installierter App und Release-Build; heißt die
Programmdatei anders, endet der zweite Start ebenso, nur ohne das Fenster nach
vorn zu holen. Ausgenommen sind `--abmelden` und Starts mit
gesetzter Variable `FINANZPLANUNG_DATEN` (siehe unten): Sie laufen neben einer
offenen App. Umgekehrt startet die App ohne Variable nicht, solange eine mit
Variable offen ist; deren Fenster kommt dann nach vorn. Auch `flutter run`
endet deshalb sofort, wenn die App schon offen ist, außer mit gesetzter
Variable. Hängt ein Prozess ohne Fenster, scheint die App nicht zu starten,
bis er beendet ist.

Zum Ausprobieren mit anderen Daten lässt sich der Ordner über die
Umgebungsvariable `FINANZPLANUNG_DATEN` vorgeben; sie geht dem gewählten
Ordner vor, und der Speicherort ist dann in der App nicht änderbar. Die App
legt dort eine eigene Datenbank an und rührt die eigentlichen Daten nicht an.
Einen zweiten Ordner für Sicherungen benutzt sie dabei nicht, auch wenn einer
gewählt ist: Wer mit einer Kopie der echten Datenbank probiert, schriebe sonst
in denselben Ordner wie die echte App und räumte dort auf. Achtung: Auch die
bei Windows vorgemerkten Erinnerungen stammen dann aus diesen Daten – bis zum
nächsten Start ohne die Variable.

```powershell
$env:FINANZPLANUNG_DATEN = "C:\Temp\finanzplanung-probe"; flutter run -d windows
```

Wird die App aus einem verpackten Programm heraus gestartet (MSIX, z. B. aus
dem Terminal von Claude Desktop), leitet Windows `%APPDATA%` und
`HKCU\Software` in einen privaten Bereich dieses Programms um: Die App arbeitet
dann mit einer eigenen Datenbank, und ihre Anmeldung für die Benachrichtigungen
(siehe unten) kommt bei Windows nicht an – kein Banner, kein Start per Klick.
Für echte Prüfungen die App über den Explorer starten.

Für die Benachrichtigungen meldet sich die App beim Start bei Windows an. Dazu
schreibt sie in die Registrierung des angemeldeten Benutzers: Name, Symbol und
Klick-Kennung unter `HKCU\Software\Classes\AppUserModelId\de.finanzplanung.Finanzplanung`
und den Pfad der Programmdatei unter
`HKCU\Software\Classes\CLSID\{6f1d2c4e-8a3b-4d57-9c21-5e7fa0b4d913}\LocalServer32`
– damit ein Klick auf eine Benachrichtigung die App auch dann öffnet, wenn sie
geschlossen ist. Ob und wie Windows die Benachrichtigungen zeigt, lässt sich
dort unter „System › Benachrichtigungen“ je App einstellen.

Die Deinstallation (siehe „Installieren“) nimmt beides zurück: Sie ruft
`finanzplanung.exe --abmelden` – die App entfernt dabei ohne Fenster alles, was
bei Windows vorgemerkt ist – und löscht die beiden Einträge in der
Registrierung. Wer stattdessen nur einen kopierten Release-Ordner löscht, ruft
vorher `finanzplanung.exe --abmelden` selbst auf oder schaltet die
Benachrichtigungen im Dialog aus: Was bei Windows vorgemerkt ist, bleibt sonst
stehen – bis zum Ende der Vorschau, höchstens ein Jahr lang – und erscheint
weiter; die beiden Einträge in der Registrierung bleiben dann liegen.

### Umstellung der Datenbank

Bringt eine neue Version ein neues Schema mit, stellt die App die Datenbank
beim ersten Start um; solange steht „Die Datenbank wird auf den Stand dieser
Version gebracht …“ da. Vorher legt sie im Datenordner eine vollständige Kopie
im alten Stand an, `finanzplanung-vor-update-schema<Stand>-<Datum>.sqlite`
(an einem Tag höchstens drei je Stand). Gelingt die Kopie nicht – etwa weil
der Ordner voll ist –, stellt die App trotzdem um und sagt es danach. Die
Umstellung selbst geschieht in einem Zug, den neuen Stand eingeschlossen:
Bricht sie ab, bleibt die Datei, wie sie war, und der nächste Start versucht es
erneut („Die Datenbank ließ sich nicht umstellen“).

Danach prüft die App die Datei und vergleicht je Tabelle, die es vorher gab,
die Zahl der Einträge; Grunddaten dürfen dazukommen. Das Ergebnis zeigt ein
Dialog, der bis „OK“ gespeichert bleibt und beim nächsten Start wieder
erscheint, falls die App vorher endet. Findet die Prüfung etwas oder lässt
sich die Datei nicht prüfen, legt die App in dieser Sitzung keine Sicherung von
selbst an und räumt nichts weg. Sonst behält sie beim Start die letzten drei
Kopien vor Updates. Beim Wechsel des Datenordners ziehen die Kopien mit.
Einmal je Stand des Schemas sucht die App außerdem nach Einträgen, die ins
Leere zeigen, und öffnet „Daten prüfen“ nur bei einem Fund. Früher mit „Betrag
ändern ab …“ geteilte Einträge bietet „Daten prüfen“ an, zu einem Eintrag mit
Betragsverlauf zusammenzuführen, und Buchungen vom Typ „Einnahme“ unter einer
Kategorie, die nur in der Liste der Ausgaben steht, als Erstattung zu führen;
dafür öffnet es sich nicht von selbst, ebenso wenig für eine Handwahl oder ein
Stichwort, deren Vertrag oder Kredit es nicht mehr gibt. Nach dem Update auf
1.6.0 öffnet es sich von selbst, wenn Buchungen einen unbekannten Typ tragen
oder eine Liste eine Kategorie „Umbuchung“ führt. Nach dem Update auf 1.7.0
öffnet es sich von selbst, wenn kein oder mehr als ein Konto als Konto aus der
Umstellung gilt, wenn nicht genau ein offenes Konto Hauptkonto ist oder wenn
Buchungen, Zahlungen oder Importzeilen zu einem Konto gehören, das es nicht
gibt; Verweise auf gelöschte Konten, Abgleiche und Einlesevorgänge ohne Konto,
halb eingetragene Anfangsstände und Buchungen mit einem eigenen Konto als
Gegenkonto meldet es, ohne sich dafür von selbst zu öffnen. Seit 1.7.1 meldet
es auch ein Konto, das mit mehreren Vermögenspositionen verknüpft ist – ebenfalls
ohne sich dafür von selbst zu öffnen. Das Update auf 1.8.0 bringt keine neue
Meldung: Erledigte Termine, deren Vertrag, Zähler oder eigener Termin gelöscht
ist, bleiben als Verlauf stehen und gelten nicht als Eintrag, der ins Leere
zeigt. Die Wahl je Gruppe der Erinnerungen steht seit 1.8.0 in der Einstellung
`benachrichtigung_je_gruppe` als Text, z. B. `kuendigungen=30;eigene=aus`; leer
heißt: jede Gruppe wie der Vorlauf für alle. Unbekannte oder kaputte Angaben
gelten als ohne eigene Wahl. 1.8.1 bleibt bei Stand 21 und bringt keine neue
Meldung. Neu ist nur die Einstellung `einmalig_offen_ab`: Beim ersten Start
mit 1.8.1 trägt die App den Tag ein und schreibt ihn danach nie wieder;
einmalige Posten, die vorher fällig waren, gelten ohne Haken als erledigt.
Ist der Wert leer oder unlesbar, ist kein Posten überfällig. Eine Sicherung,
die den Wert nicht kennt, bekommt beim Wiederherstellen den Tag des
Wiederherstellens. Das Update auf 1.9.0 stellt auf Stand 22 um. Neu sind die
Tabellen `steuererklaerungen`, `steuerhaushalte`, `steuerpersonen`,
`steuervorauszahlungen` und `bewilligungen` sowie elf Spalten an
`steuerangaben`, `steuerbelege`, `nebenkosteneckdaten` und `personen`; sie sind
nach der Umstellung leer, und keine vorhandene Zeile ändert sich. Haken an der
Steuererklärung bleiben, wo sie sind, und gelten als abgegeben, bis du das Jahr
änderst. `steuervorauszahlungen`, `bewilligungen` und drei der Spalten
(`buchung_id`, `zahlung_id`, `elterneigenschaft`) benutzt 1.9.0 noch nicht,
erst 1.9.1. Ein Steuerbeleg zählt im Jahr seines Datums, außer `steuerjahr`
nennt ein anderes. Neu ist auch die Einstellung `haushaltsform` (`allein`,
`unverheiratet` oder `einzeln`); leer oder unbekannt heißt: Die App leitet die
Form aus den Angaben ab. Sie zählt nur ohne Zusammenveranlagung. „Daten prüfen“
bekommt keine neue Meldung. 1.9.1 bleibt bei Stand 22 und stellt nichts um.
Leer heißt bei `elterneigenschaft`: nicht angegeben. Zeigt ein Verweis eines
Belegs, einer Vorauszahlung oder einer bewilligten Leistung auf etwas, das es
nicht mehr gibt, gilt er als nicht verknüpft; „Daten prüfen“ meldet das nicht.
Neu ist nur die Einstellung `wohngeld_geprueft_ab`: das Planjahr, ab dem
Mietenstufe und Freibetrag des Wohngelds bestätigt sind; leer heißt noch nie.

Das Update auf 1.10.0 stellt auf Stand 23 um. Neu ist die Tabelle `objekte` mit
den Wohnungen und Häusern; `nebenkosteneckdaten` führt ab jetzt eine Zeile je
Abrechnung. Die Umstellung legt eine erste Wohnung an – sie heißt „Haus“, wenn
in den Nebenkosten „Eigenheim“ stand, sonst „Wohnung“, mit Nutzung, Fläche und
Personen aus der vorhandenen Abrechnung – und ordnet ihr alle Zähler, Vorräte
und die Abrechnung zu, die Kostenarten der Abrechnung. Gefüllt werden dafür
genau drei neue Spalten: `zaehler.objekt_id`, `nebenkosteneckdaten.objekt_id`
und `nebenkostenpositionen.eckdaten_id`. Alle anderen neuen Spalten sind danach
leer, und kein vorhandener Wert ändert sich. Wer noch keine Abrechnung hat,
bekommt nur die Wohnung. Ein Teil der Spalten ist noch ungenutzt; 1.10.0 zeigt
sie nicht und rechnet nicht damit. Neu sind auch die Einstellungen
`nebenkosten_hoechste_nr` (die höchste vergebene Nummer einer Abrechnung) und
`zaehler_objekt` (die zuletzt gewählte Wohnung); `heizung_monatsanteile` und
`vorschlaege_ausgeblendet` legt das Update ebenfalls an, 1.10.0 benutzt sie
noch nicht. „Daten prüfen“ meldet neu Zähler und Abrechnungen ohne Wohnung,
Kostenarten ohne Abrechnung, mehrere hauptsächlich bewohnte Wohnungen,
ungültige Berichtigungen, Abrechnungen mit gemeinsamen Steuerbelegen und den
Stand des alten Zählers nach einem Tausch; nur das Letzte kann nach dieser
Umstellung vorkommen. Es öffnet sich dafür von selbst.

**Zurück zu einer älteren Version.** Hat ein Update die Datenbank nicht
umgestellt – so von 1.7.0 auf 1.7.1, beide mit Stand 20 –, öffnet die ältere
Version die Datei, wie sie ist; an ihr ist nichts zu tun, und eine Kopie vor
dem Update legt die App dabei gar nicht an. Hat es umgestellt, geht es nur von
Hand: App schließen, `finanzplanung.sqlite` im Datenordner umbenennen und der
Kopie vor genau diesem Update – ihr Name nennt den Stand der älteren Version –
den Namen `finanzplanung.sqlite` geben; was seit dem Update eingegeben wurde,
fehlt dann. Eine ältere Kopie gehört zu einem früheren Update und enthält
dessen Stand. Von 1.8.0 zurück zu 1.7.0 oder 1.7.1 geht es nur so: 1.8.0 stellt
die Datei auf Stand 21 um, und die ältere Version öffnet sie danach nicht mehr
(„Die Datenbank stammt aus einer neueren Version“). Die passende Kopie heißt
`finanzplanung-vor-update-schema20-<Datum>.sqlite`; Haken, Wiederholungen und
Notizen an Terminen fehlen danach. Eine Sicherung aus 1.8.0 lässt sich in 1.7.x
ebenso wenig wiederherstellen. Zurück zu 1.7.0 gelten zwei Grenzen: „Daten
prüfen › Zusammenführen“ beachtet dort die Zielkonten geteilter Ausgaben
nicht – sie gehen verloren oder gelten danach für den ganzen Verlauf –, und ein dort von
Hand geänderter Kontostand eines archivierten Jahres heißt in 1.7.1 weiter
„Summe der geführten Konten“, bis er in 1.7.1 mit einem anderen Betrag
gespeichert wird.

Von 1.8.1 zurück zu 1.8.0 geht ohne Kopie, beide haben Stand 21. Haken an
einmaligen Posten bleiben gespeichert, 1.8.0 zeigt und rechnet sie aber nicht:
Jeder Posten zählt dort wieder mit dem geplanten Betrag im Monat seiner
Fälligkeit, und abgehakte oder vor dem Update fällige Posten stehen wieder als
Termin „Abrechnung: …“ in der Liste, solange ihr Datum höchstens 30 Tage
zurückliegt. Zurück in 1.8.1 gilt alles wieder wie abgehakt. Die Startseite
zeigt in 1.8.0 wieder die Hinweiszeile „Termine“ und keine Gruppen; die
Einstellung `einmalig_offen_ab` bleibt dabei stehen, und ein späterer Start
mit 1.8.1 nimmt den ersten Tag.

Von 1.9.1 zurück zu 1.9.0 geht ohne Kopie, beide haben Stand 22.
Vorauszahlungen, bewilligte Leistungen und die Angabe zu Kindern bleiben
gespeichert, 1.9.0 zeigt und rechnet sie aber nicht: Die Termine und
Erinnerungen dazu fehlen, „Ausgabe fällig“ und „Einnahme endet“ stehen wieder
da, und ein Haken am Weiterantrag steht im Verlauf mit „–“. Der Pflegebeitrag
richtet sich dort allein nach den Kindern im Haushalt, auch bei vor 1940
Geborenen. Die Zuschüsse rechnen wieder nach den alten Regeln, auch für 2026,
und zählen Bewilligtes als zusätzlich möglich. Die Schätzung der Steuer kennt
keine Vorauszahlungen; trägst du in 1.9.0 eine Abgabe ein oder schließt du dort
ein Jahr ab, hält es die Schätzung ohne sie fest, und 1.9.1 ändert sie danach
nicht. Löschst du dort eine Zahlung, Buchung, Ausgabe oder Einnahme, ist sie in
1.9.1 nicht mehr verknüpft, ebenso ein Steuerbeleg, dessen Buchung du dort zur
Umbuchung machst oder dessen Zahlung du einem Kredit zuordnest. Führst du dort
geteilte Einträge zusammen, kann die Zuordnung einer Vorauszahlung oder
Bewilligung verloren gehen; wähle sie danach in 1.9.1 neu. Sonst gilt in 1.9.1
alles wieder wie vorher.

Von 1.9.0 oder 1.9.1 zurück zu 1.8.0 oder 1.8.1 geht es nur über die Kopie:
1.9.0 stellt die Datei auf Stand 22 um, und die ältere Version öffnet sie
danach nicht mehr. Die passende Kopie heißt
`finanzplanung-vor-update-schema21-<Datum>.sqlite`; was seit dem Update
eingegeben wurde, fehlt danach, auch Abgaben, Bescheide und festgehaltene
Angaben. Eine Sicherung aus 1.9.0 oder 1.9.1 lässt sich in 1.8.x ebenso wenig
wiederherstellen.

Von 1.10.0 zurück zu 1.9.0 oder 1.9.1 geht es nur über die Kopie: 1.10.0 stellt
die Datei auf Stand 23 um, und die ältere Version öffnet sie danach nicht mehr.
Die passende Kopie heißt `finanzplanung-vor-update-schema22-<Datum>.sqlite`;
was seit dem Update eingegeben wurde, fehlt danach, auch weitere Wohnungen und
Abrechnungen. Eine Sicherung aus 1.10.0 lässt sich in 1.9.x ebenso wenig
wiederherstellen. Umgekehrt geht es: Eine Sicherung aus 1.9.x stellt 1.10.0
beim Zurückholen um wie beim Update.

Unter `test/fixtures/schema` liegt zu jedem Stand des Schemas seit Version
1.0.0 eine Datenbank mit Beispieldaten (`finanzplanung-v<Stand>.sqlite`) – die
der Finanzmappe, ab Stand 15 ergänzt um Zeilen für jede weitere Tabelle.
`test/data/umstellung_test.dart` stellt jede davon um und prüft, dass keine
Zeile und kein Wert verloren geht, dass der Aufbau danach dem einer neu
angelegten Datenbank gleicht und dass die Kopie den Stand von vorher enthält.
Mit einem neuen Stand kommt eine Datei dazu; die vorhandenen bleiben, wie sie
sind. Neue Tabellen bekommen dafür in `tool/altstand_test.dart` Beispielzeilen:

```powershell
$env:ALTSTAND_ZIEL = "test\fixtures\schema\finanzplanung-v23.sqlite"; flutter test tool\altstand_test.dart
```

`test/ui/vergleichswerte_test.dart` rechnet Kopien von Altständen durch und
vergleicht mit den Werten in `test/fixtures/vergleichswerte.json`. Die Datei
stammt aus der Version vor Stand 23 und wird nicht neu geschrieben; eine
gewollte Abweichung steht einzeln im Test.

**Regeln für einen neuen Stand.** Schritte in `onUpgrade`
(`lib/data/db/datenbank.dart`) legen Tabellen und Spalten nur über
`tabelleAnlegen` und `spalteAnlegen` an. Neue Werte fester Auswahllisten und
Intervalle stehen nur in der Vorgabe (die App trägt sie beim Öffnen nach), eine
neue Vorgabe-Kategorie kommt als Schritt über `listenwertAnhaengen`.
`parameterwerte` wachsen beim Öffnen nur über die Lieferungen, jede genau
einmal. Neue Spalten an vorhandenen Tabellen haben keine Vorgabe;
`stufenfest_test.dart` verlangt, dass sie in alten Zeilen leer stehen. Davon
gibt es genau drei Ausnahmen, alle aus Schritt 23: `zaehler.objekt_id`,
`nebenkosteneckdaten.objekt_id` und `nebenkostenpositionen.eckdaten_id` füllt
die Umstellung, weil jeder Zähler zu einer Wohnung und jede Kostenart zu einer
Abrechnung gehört. Eine Vorgabe haben auch sie nicht: Sie würde einen
vergessenen Verweis verdecken. Eine neue Spalte an `zaehler` gehört außerdem in
die Liste, mit der der Schritt auf Stand 15 die Tabelle neu baut; ein Test
vergleicht sie. Neue Tabellen dürfen Vorgaben haben – sie haben keine alten
Zeilen. Ein Schritt darf Zeilen nur in eine Tabelle einfügen, die er selbst
anlegt – so die Schritte 12, 13, 15, 20 (das Konto aus der Umstellung) und 23
(die erste Wohnung); bricht der Zug ab, gibt es weder Tabelle noch Zeile, und
der nächste Start legt beides an. Zu jedem Stand gehört ein Altstand für
`test/data/umstellung_test.dart`. Die Auswahlliste `buchungstypen` führt nur
die Typen der Mappe (Einnahme, Ausgabe); Erstattung und Umbuchung stehen als
Konstanten in `lib/data/buchungen_repository.dart` und nicht in `festeListen`.

## Lizenz

Copyright (C) 2026 pabsmk

Finanzplanung ist freie Software: Du darfst sie unter den Bedingungen der GNU
General Public License, wie von der Free Software Foundation veröffentlicht,
weitergeben und/oder ändern – entweder nach Version 3 der Lizenz oder (nach
deiner Wahl) nach jeder späteren Version. Wer die App oder eine geänderte
Fassung weitergibt, muss den Quelltext dazu unter derselben Lizenz zur
Verfügung stellen; Änderungen bleiben so für alle frei.

Die App wird in der Hoffnung verbreitet, dass sie nützlich ist, aber OHNE JEDE
GEWÄHRLEISTUNG – auch ohne die stillschweigende Gewährleistung der
MARKTGÄNGIGKEIT oder der EIGNUNG FÜR EINEN BESTIMMTEN ZWECK. Die Berechnungen
(Steuer, Rente, Zuschüsse) sind Schätzungen und ersetzen keine Beratung.
Einzelheiten stehen in der Datei [LICENSE](LICENSE).

Die mitgelieferten Schriften (Roboto) stehen unter der Apache-Lizenz 2.0; die
Lizenzen der verwendeten Pakete zeigt die App unter „Hilfe › Über die App“.
