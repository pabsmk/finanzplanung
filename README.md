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
Daten (Datenbank und Jahresarchive, siehe „Speicherort der Daten“) bleiben
liegen; wer sie nicht mehr braucht, löscht den Ordner von Hand.

## Stand

Alle Module der Spezifikation haben ihren Screen: die acht Module des MVP, die
Ausbaustufe 2 (Budget, Vermögen & Sparziele, Zähler & Nebenkosten,
Baufinanzierung, Jahresabschluss) und die Ausbaustufe 3 (Steuer, Rente,
Zuschüsse, Szenarien, Versicherungscheck), dazu der Kontoimport per CSV im
Haushaltsbuch und Windows-Benachrichtigungen zu Terminen. Die Seitenleiste
ordnet die Module nach Thema – Übersicht, Haushalt, Vermögen & Wohnen, Steuer &
Vorsorge –, nicht nach Ausbaustufe. Damit ist die Spezifikation umgesetzt:

- **Dashboard** – Kennzahlen des Planjahres, Cashflow je Monat, Kontostand und
  Schulden, monatliche Ausgaben nach Kategorie und Hinweise, die in das
  jeweilige Modul führen (ab November auch der Stand der Checkliste zum
  Jahreswechsel, mit archivierten Jahren das Wachstum des Nettovermögens, mit
  Lohn oder Renten das Ergebnis der Steuerschätzung und was an Zuschüssen
  zusätzlich möglich ist, mit einem Wunscheinkommen die Versorgungslücke im
  Alter, mit einem Plan der monatliche Saldo im schwächsten Szenario, mit
  Verträgen die Zahl der fehlenden wichtigen Versicherungen, mit eingelesenen
  Kontoumsätzen die Zahl der Buchungen ohne Kategorie, mit gebuchten Einnahmen
  die Zahl der Einnahmen, deren Eingang vom Plan abweicht)
- **Termine & Fristen** – Kündigungsfristen, Zählerablesungen, letzte
  Kreditraten, Sparziele, Abrechnungen, Einwendungsfrist, Ende der Zinsbindung,
  Abgabefrist der Steuererklärung und eigene Termine in einer Liste nach Datum
  mit Dringlichkeit; Vorschau in Monaten wählbar, eigene Termine anlegen,
  bearbeiten, löschen. **Benachrichtigungen**: Windows erinnert an jeden Termin
  der Liste am Tag selbst und – wählbar – 1 bis 30 Tage vorher, zur gewählten
  vollen Stunde (Vorgabe: 7 Tage vorher, 9 Uhr); Termine desselben Tages stehen
  in einer Benachrichtigung (bei mehr als zwei der erste und „und n weitere“ –
  unter dem Titel ist Platz für zwei Zeilen). Die Erinnerungen werden für ein
  Jahr im Voraus bei Windows vorgemerkt und erscheinen deshalb auch, wenn die
  App geschlossen ist – der Rechner muss zu der Uhrzeit aber laufen, Windows
  reicht Verpasstes nicht nach (über Fälliges und Überfälliges unterrichtet das
  Dashboard). Ein Klick auf die Benachrichtigung öffnet die Terminliste. Ein-
  und Ausschalten, Vorlauf, Uhrzeit und „Probe senden“ über die Glocke im Modul
  oder in den Einstellungen
- **Jahresplan** – Plan je Monat (Einnahmen, laufende Ausgaben, Verträge,
  Kreditraten, Abrechnungen, Saldo, Kontostand) und Ist aus Haushaltsbuch und
  Zahlungen mit Abweichung; einmalige Abrechnungen und Anfangssaldo pflegen
- **Einnahmen & Ausgaben** – wiederkehrende Posten mit Intervall, Monatswert
  und Laufzeit; Suche, Filter, Anlegen, Bearbeiten, Löschen. **Betrag ändern
  ab …** gibt einem Posten ab einem Monat einen neuen Betrag: Der bisherige
  Eintrag endet am Tag davor, ein neuer mit dem neuen Betrag schließt an –
  immer zum Monatsersten, damit kein Monat doppelt zählt oder fehlt.
  **Abgleich der Einnahmen**: Monatliche Einnahmen, die am Stichtag laufen,
  vergleicht die App mit den Einnahme-Buchungen derselben Kategorie im
  Haushaltsbuch (Monat des Stichtags und die zwei davor; es zählt der jüngste
  Monat mit Buchung). Der Eingang steht unter der Einnahme, ab 1 € Unterschied
  in Warnfarbe, dazu im Dialog und als Hinweis im Dashboard; „Betrag ändern“
  ist dann mit dem eingegangenen Betrag und seinem Monat vorbelegt. Buchungen,
  die mehr als 25 % vom Plan abweichen, gelten als Sonderzahlung und zählen
  nicht; ein fehlender Eingang ist kein Befund
- **Verträge** – Liste mit Kündigungsfrist und Zahlungscheck, Suche, Filter,
  Anlegen, Bearbeiten, Löschen, Zahlungen erfassen
- **Kredite & Tilgungsplan** – Übersicht mit Zahlungsstatus, Aufteilung nach
  Personen, Detailansicht mit Kennzahlen, Restschuld-Diagramm und
  Tilgungsplan (Plan und Ist), Raten und Sondertilgungen erfassen
- **Haushaltsbuch** – Ist-Buchungen je Monat oder Jahr mit Summen, Filter,
  Suche, Anlegen, Bearbeiten, Löschen. **Kontoimport** wie im Blatt
  „Kontoimport“ der Mappe: CSV-Datei der Bank wählen (sie wird nur auf diesem
  Rechner gelesen), Spalten für Buchungstag, Betrag, Empfänger und
  Verwendungszweck prüfen und einlesen. Erkannt werden Trennzeichen (Semikolon,
  Komma, Tabulator), Zeichensatz (UTF-8, Windows-1252), Vorspann vor der
  Kopfzeile, deutsche und englische Zahlen und getrennte Spalten für Soll und
  Haben. Jede Buchung bekommt die Kategorie des ersten Stichworts, das in ihrem
  Text steht (Groß-/Kleinschreibung egal, `*` und `?` wie in Excel), sonst
  „zuordnen“; das Ziel ist das Haushaltsbuch oder – über das Stichwort oder die
  Kategorie „Kreditraten“ – die Zahlungen auf Verträge und Kredite. Als
  „bereits erfasst“ gilt, was mit gleichem Datum und gleichem Betrag schon im
  Haushaltsbuch oder bei den Zahlungen steht. Kategorie, Ziel und der Vertrag
  oder Kredit einer Zahlung lassen sich je Buchung von Hand wählen (der Vertrag
  oder Kredit wird vorgeschlagen, wenn sein Name im Text steht), ein Stichwort
  lässt sich dabei gleich merken. „Übernehmen“ schreibt alles Zugeordnete ins
  Haushaltsbuch und zu den Zahlungen; der Rest bleibt in der Importliste.
  Dieselbe Datei ein zweites Mal einzulesen nimmt nichts doppelt auf. Die
  Stichwortliste startet mit der Liste der Mappe (ohne deren Beispiel-Anbieter)
  und lässt sich ändern, ergänzen und umsortieren – das erste passende
  Stichwort zählt
- **Einstellungen** – Planjahr, Anfangssaldo, Sparziel, Warnfrist, Toleranz,
  Vorschau, angenommene Inflation und Benachrichtigungen; Personen; Kategorien
  für Einnahmen und Ausgaben (Umbenennen zieht alle Einträge mit); Steuer- und
  Sozialparameter mit Stand je Jahr. **Speicherort der Daten**: Der Ordner der
  Datenbank ist wählbar; die App kopiert Datenbank und Jahresarchive dorthin
  und arbeitet sofort dort weiter (siehe „Speicherort der Daten“ unten)
- **Hilfe** (auch über F1) – Version und Updates: nach Updates suchen, „Was ist
  neu“, das Update laden und einrichten, die Suche beim Start ein- und
  ausschalten; eine Kurzanleitung in acht Themen mit Sprung in das jeweilige
  Modul; „Über die App“ mit Lizenz, Quelltext und „Fehler melden“; der
  Speicherort der Daten mit „Ordner öffnen“. Gibt es eine neue Version, trägt
  der Eintrag in der Seitenleiste einen Punkt
- **Budget** – Monatsbudget je Kategorie gegen die Ist-Ausgaben aus
  Haushaltsbuch und Zahlungen (Rest, Anteil, Status), Monat wählbar; dazu die
  Ist-Ausgaben je Kategorie und Monat des Planjahres
- **Vermögen & Sparziele** – Konten, Depots und Sachwerte mit Gesamt- und
  Nettovermögen, Notgroschen, Vermögen nach Art und festgehaltenen
  Monatsständen; Sparziele mit nötiger Rate, Fortschritt und Sparplan-Check
- **Zähler & Nebenkosten** – Zähler für Strom, Wasser, Gas, Fern- und Nahwärme
  mit Ablesungen, hochgerechnetem Jahresverbrauch, Kosten und erwartetem
  Ergebnis der Jahresabrechnung; Verbrauch je Monat. Preisverlauf je Zähler:
  Preisstände mit „Gültig ab“ für Anbieter, Tarif, Abschlag und beliebige
  Preisbestandteile (je Einheit, pro Monat oder pro Jahr – Arbeitspreis in Cent
  oder Euro, Gas mit Umrechnung von m³ in kWh); bei einem Preiswechsel zwischen
  zwei Ablesungen wird nach Tagen aufgeteilt. Boni und Gutschriften,
  Zählerwechsel, festgehaltene Jahresabrechnungen mit Vergleich zur Rechnung der
  App, Termine zu Preiswechsel, Sonderkündigung und Preisgarantie. Heizöl,
  Flüssiggas, Pellets, Holz und Kohle als Vorrat mit Lieferungen, Bestand,
  Durchschnittspreis, Reichweite und Meldebestand. Nebenkostenabrechnung prüfen: Kostenarten nach BetrKV mit
  Umlageschlüssel, eigener Anteil, Vergleich zum Vorjahr und Prüfhinweis,
  Abrechnungs- und Einwendungsfrist, Ergebnis gegen die Vorauszahlungen,
  empfohlene Vorauszahlung und § 35a-Anteile
- **Baufinanzierung** – ein Annuitätendarlehen mit Zinsbindung und
  Sondertilgung: Restschuld heute und am Ende der Zinsbindung, Hinweis zur
  Anschlussfinanzierung, Anschlussrate je Zinssatz (Mehrbelastung, Rate bei
  gleicher Tilgung, Laufzeit bei heutiger Rate, Zinskosten), Rate im
  Stressfall und Tilgungsverlauf je Darlehensjahr mit Diagramm
- **Jahresabschluss** – Plan und Ist des Planjahres mit dem Wert für das
  Archiv (ab zwölf Monaten mit Ist-Daten zählt das Ist, sonst der Plan),
  Vermögen und Schulden zum Jahresende, Zinsen und Tilgung; Checkliste zum
  Jahreswechsel mit Sprung in das passende Modul; Mehrjahresübersicht mit
  Diagrammen, Tabelle der Jahre (frühere Jahre nachtragen, ändern, löschen) und
  Kennzahlen wie Sparquote, Einkommens- und Ausgabenwachstum, reales
  Einkommenswachstum und Wachstum des Nettovermögens. „Jahr abschließen“
  schreibt die Jahreswerte in die Mehrjahresübersicht, legt eine Archivkopie
  der Datenbank ab und stellt das Planjahr mit neuem Anfangssaldo eins weiter –
  gelöscht wird dabei nichts. Das Steuer-Ergebnis des Planjahres kommt aus der
  Steuerschätzung
- **Steuer** – grobe Schätzung der Einkommensteuer eines Steuerjahres wie im
  Blatt „Steuer“ der Mappe, ersetzt keine Steuerberatung: Arbeitslohn aus der
  Lohnsteuerbescheinigung mit Aktivrente und Werbungskosten (Entfernungs- und
  Homeoffice-Pauschale, Belege), Renten mit Besteuerungsanteil und
  Rentenfreibetrag, Kapitalerträge mit Sparer-Pauschbetrag, Vorsorgeaufwand,
  weitere Sonderausgaben, außergewöhnliche Belastungen, Tarif (Grund- oder
  Splittingtarif), Ermäßigung nach § 35a, Solidaritätszuschlag, Kirchensteuer,
  voraussichtliche Erstattung oder Nachzahlung und Abgabepflicht mit Frist.
  Belegsammlung mit Steuerkategorie, Person, Erstattung und Nachweis, Summen je
  Bereich, Filter und Suche; die § 35a-Anteile der Nebenkostenabrechnung
  erscheinen von selbst als Belege. Lohnangaben gelten je Steuerjahr und
  Person, Renten je Person, Kapitalerträge je Steuerjahr; Veranlagung und
  Kinderzahl für alle Jahre. **Rentenanpassungen** (Karte unter „Renten &
  Kapital“) halten die neuen Monatsrenten einer Person ab einem Monat fest; die
  Renten selbst bleiben der Stand ab Rentenbeginn. Die Schätzung rechnet jeden
  Rentenmonat mit dem Betrag, der in ihm gilt (z. B. 6 × 1.240,00 € +
  6 × 1.286,38 €), auch bei Kranken- und Pflegeversicherung der Rentner. Der
  geschätzte Rentenfreibetrag bleibt auf dem Stand des Jahres nach
  Rentenbeginn; spätere Anpassungen ändern ihn nicht und sind voll
  steuerpflichtig. Das Steuerjahr folgt dem Planjahr, bis ein anderes
  gewählt wird; nach dem Jahresabschluss bleibt es beim abgeschlossenen Jahr,
  bis man im Modul weiterblättert
- **Rente** – Rentenplanung je Person zum Stichtag wie im Blatt „Rente“ der
  Mappe: Regelaltersgrenze und Beginn der Regelaltersrente aus dem
  Geburtsdatum, abweichender Rentenbeginn, Jahre und Monate bis dahin,
  Aktivrente (genutzt, möglich oder ab wann); Rentenhöhe aus gesetzlicher,
  Betriebs- und privater Rente abzüglich Kranken- und Pflegeversicherung der
  Rentner (Beitragssätze des Planjahres), Besteuerungsanteil und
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
  Szenarios aus dem Modul Rente, Kindergeld und Nettoeinkommen aus den
  Einnahmen, Zinsen und Tilgung aus laufenden Krediten (außer Konsum) – sonst
  von Hand. Einzutragen sind Haushalt, Wohnung und Szenario; die Kinderzahl
  gilt wie in der Steuer. Höchstbeträge und Rechenwerte des Wohngelds (Stand
  2025/2026) sind fest hinterlegt, alle übrigen Sätze stehen bei den Parametern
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
  einer Person zählen Einnahmen der Kategorie „Gehalt“, deren Bezeichnung
  „Person 1“ bzw. „Person 2“ oder den Namen der Person enthält. Einzutragen
  sind die Annahmen (Sätze des Arbeitslosengelds, Rentenabschlag, frühester
  Rentenbeginn), Mehr- oder Minderausgaben je Szenario und das eigene Szenario
- **Versicherungscheck** – Bedarfsliste gegen die Verträge geprüft wie im Blatt
  „Versicherungscheck“ der Mappe: Was fehlt, was ist doppelt, was eher
  unnötig? Ein Vertrag gehört zu einer Versicherung, wenn sein Name den
  Suchbegriff enthält (Groß-/Kleinschreibung egal, `*` und `?` wie in Excel);
  gekündigte Verträge zählen nicht. Je Versicherung Priorität, Relevanz,
  gefundene Verträge, Jahresbeitrag und Status (fehlt, doppelt? prüfen, evtl.
  kündbar, evtl. nicht nötig, vorhanden, bei Bedarf prüfen), dazu die
  Versicherungsbeiträge aller aktiven Verträge der Kategorie „Versicherungen“
  pro Jahr – auch im Jahresabschluss – und ihr Anteil an den geplanten
  Einnahmen. Die Liste startet mit den 14 Versicherungen der Mappe und lässt
  sich ändern und ergänzen. „Relevant“ ist fest Ja oder Nein oder ergibt sich
  wie in der Mappe aus den übrigen Daten: Kfz bei Ausgaben mit „Kfz“ oder
  „Tanken…“, Wohngebäude und Elementar bei Wohnform Eigenheim (Modul
  Zuschüsse), Berufsunfähigkeit bei Arbeitnehmern, Risikoleben bei Kindern,
  Krediten über 50.000 € oder aktiver Baufinanzierung. Versicherungen ohne
  Vertrag in der App (z. B. über den Arbeitgeber) als „ohne Vertrag
  vorhanden“ markieren

Aufbau des Codes:

- `lib/core/excel` – Excel-Funktionen (PMT, FV, PV, NPER, CUMIPMT, CUMPRINC,
  EDATE, EOMONTH, DATEDIF, YEARFRAC, ROUND, ROUNDUP, Suchmuster wie in
  ZÄHLENWENNS) mit Excel-gleichem Ergebnis
- `lib/domain` – Fachlogik: Einkommensteuer-Tarif, Parameter je Jahr,
  Monatswerte, Kündigungsfristen, Zahlungscheck, Kreditrechnung, Tilgungsplan,
  Aufteilung nach Personen, Ist-Summen, Jahresplan, Terminliste,
  Dashboard-Kennzahlen, Budgetvergleich, Vermögen und Sparziele, Zähler,
  Nebenkostenabrechnung, Baufinanzierung, Jahresabschluss,
  Mehrjahresübersicht, Steuerschätzung mit Belegauswertung,
  Rentenplanung, Wohngeld und Zuschussprüfung, Szenarien, Versicherungscheck,
  Kontoimport (CSV lesen, Stichwörter, Dubletten), Erinnerungen an Termine,
  Betragsänderung ab einem Monat, Abgleich der Einnahmen mit dem Haushaltsbuch,
  Rentenverlauf mit Anpassungen, Versionsnummern und Veröffentlichungen für die
  Suche nach Updates
- `lib/data` – SQLite-Datenbank (drift) für die Tabellen der Module, Grunddaten,
  Datenzugriff je Modul
- `lib/ui` – Thema, Seitenleiste und Modul-Screens nach dem Figma-Entwurf
- `lib/app` – App-Rahmen, gemeinsame Anbieter, der Dienst für
  Windows-Benachrichtigungen (Paket `flutter_local_notifications`), der
  Dienst für den Speicherort der Daten (`speicherort.dart`), die Suche nach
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

- **Leerer Ordner** – die App kopiert die Datenbank und die Jahresarchive
  hinein und arbeitet sofort dort weiter. Am alten Ort wird nichts gelöscht.
- **Ordner mit vorhandener Datenbank** – entweder mit dieser weiterarbeiten
  (etwa auf einem zweiten Rechner) oder sie durch die jetzigen Daten ersetzen;
  die vorhandene Datei wird dabei nicht gelöscht, sondern in
  `finanzplanung-ersetzt-<Datum>.sqlite` umbenannt.
- Eine Datei, die keine Datenbank der App ist, eine Datenbank aus einer
  neueren Version und ein Ordner ohne Schreibrecht werden abgelehnt.

Den gewählten Ordner merkt sich die App in `speicherort.txt` im
Standardordner. Fehlt die Datenbank beim Start im gewählten Ordner (Laufwerk
oder Cloud-Ordner nicht verbunden), legt die App dort keine neue, leere
Datenbank an, sondern fragt: erneut versuchen, anderen Ordner wählen oder
zurück zum Standardordner. In einem Cloud- oder Netzordner darf die App immer
nur auf einem Gerät gleichzeitig geöffnet sein.

Zum Ausprobieren mit anderen Daten lässt sich der Ordner über die
Umgebungsvariable `FINANZPLANUNG_DATEN` vorgeben; sie geht dem gewählten
Ordner vor, und der Speicherort ist dann in der App nicht änderbar. Die App
legt dort eine eigene Datenbank an und rührt die eigentlichen Daten nicht an.
Achtung: Auch die bei Windows vorgemerkten Erinnerungen stammen dann aus
diesen Daten – bis zum nächsten Start ohne die Variable.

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
bis zu ein Jahr lang stehen und erscheint weiter; die beiden Einträge in der
Registrierung bleiben dann liegen.

### Umstellung der Datenbank

Bringt eine neue Version ein neues Schema mit, stellt die App die Datenbank
beim ersten Start um. Vorher legt sie im Datenordner eine vollständige Kopie
im alten Stand an, `finanzplanung-vor-update-schema<Stand>-<Datum>.sqlite`
(an einem Tag höchstens drei je Stand). Gelingt die Kopie nicht – etwa weil
der Ordner voll ist –, stellt die App trotzdem um. Die Umstellung selbst
geschieht in einem Zug, den neuen Stand eingeschlossen: Bricht sie ab, bleibt
die Datei, wie sie war, und der nächste Start versucht es erneut. Die Kopien
räumt die App nicht weg; wer sie nicht mehr braucht, löscht sie von Hand. Beim
Wechsel des Datenordners bleiben sie am alten Ort.

Unter `test/fixtures/schema` liegt zu jedem Stand des Schemas seit Version
1.0.0 eine Datenbank mit Beispieldaten (`finanzplanung-v<Stand>.sqlite`) – die
der Finanzmappe, ab Stand 15 ergänzt um Zeilen für jede weitere Tabelle.
`test/data/umstellung_test.dart` stellt jede davon um und prüft, dass keine
Zeile und kein Wert verloren geht, dass der Aufbau danach dem einer neu
angelegten Datenbank gleicht und dass die Kopie den Stand von vorher enthält.
Mit einem neuen Stand kommt eine Datei dazu; die vorhandenen bleiben, wie sie
sind. Neue Tabellen bekommen dafür in `tool/altstand_test.dart` Beispielzeilen:

```powershell
$env:ALTSTAND_ZIEL = "test\fixtures\schema\finanzplanung-v16.sqlite"; flutter test tool\altstand_test.dart
```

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
