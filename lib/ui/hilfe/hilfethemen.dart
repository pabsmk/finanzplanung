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
        'eine Laufzeit; die App rechnet ihn auf den Monat um. Ändert sich ein Betrag, trägst du '
        'mit „Betrag ändern ab …“ ab einem Monat eine Betragsänderung ein: Der Eintrag bleibt '
        'einer, der Betrag im Dialog gilt ab Beginn, und die Karte „Betragsverlauf“ zeigt die '
        'späteren Beträge – dort änderst oder löschst du sie. Solange es Betragsänderungen '
        'gibt, bleibt das Intervall fest. Unter „Verträge“ stehen Kündigungsfristen und der '
        'Zahlungscheck, unter „Kredite & Tilgungsplan“ Raten, Sondertilgungen und die '
        'Restschuld.\n\n'
        'Ein Vertrag mit „Endet am“ zählt im Plan bis einschließlich des Monats seines Endes, '
        'ein gekündigter ohne Enddatum zählt nicht. Beitragsänderungen eines Vertrags stehen in '
        'seiner Vertragsansicht; „Erhöhung durch den Anbieter“ kennzeichnet sie. '
        'Kündigungsfristen gehen in Monaten, Wochen oder Tagen, das Vertragsjahr kann an einem '
        'festen Tag beginnen („Vertragsjahr beginnt am“), und ein Vertrag kann „Nach der '
        'Mindestlaufzeit jederzeit kündbar“ sein. Bei vierteljährlichen, halbjährlichen und '
        'jährlichen Verträgen nennt „Vertragsjahr beginnt am“ ohne erfasste Zahlung auch den '
        'Zahltag. Mit „Frist geprüft – läuft weiter“ hältst du fest, dass ein Vertrag nach der '
        'Frist weiterlaufen soll; bei einem Vertrag ohne Verlängerung heißt der Knopf „Frist '
        'geprüft“, und die Frist mahnt danach nicht mehr – auch nicht nach ihrem Ablauf. Beides '
        'steht ab dann als erledigter Termin unter „Termine & Fristen“ (eine Prüfung aus einer '
        'älteren Version steht nur am Vertrag), und „Prüfung zurücknehmen“ nimmt es zurück. '
        'Rückt das kündbare Ende danach auf einen anderen Tag – etwa weil du die Laufzeit, '
        '„Vertragsjahr beginnt am“ oder, wenn das leer ist, den Beginn änderst –, gilt die '
        'Prüfung nicht mehr.\n\n'
        'Ein Klick auf einen Vertrag oder Kredit öffnet seine Detailansicht mit allen erfassten '
        'Zahlungen. Beim Kredit wählst du dort zwischen „Tilgungsplan“ und „Zahlungen“. Ein '
        'Klick auf eine Zahlung öffnet „Zahlung bearbeiten“: Dort änderst du Datum, Betrag, '
        'Notiz und den Vertrag bzw. Kredit – beim Kredit auch Art und Zahler – oder löschst '
        'sie. „Gezahlt von“ kommt vom Inhaber des Kontos; du kannst es in der Zahlung ändern. Die '
        'Vertragsliste findet einen Vertrag auch über seine Vertragsnummer und seine '
        'Notiz. Im Vertragsdialog hältst du eine Notiz fest, und mit „Erlaubte Abweichung“ '
        'meldet der Zahlungscheck nur Abweichungen über diesem Betrag; leer meldet er jede.\n\n'
        'Unter jeder monatlichen Einnahme und jeder festen monatlichen Ausgabe (Kostenart „Fix“) '
        'zeigt die Liste, ob der letzte Eingang bzw. die letzte Abbuchung im Haushaltsbuch zum '
        'Plan passt; der Tooltip nennt bei Ausgaben die Buchung. Weicht der Betrag um 1 € oder '
        'mehr ab, steht die Zeile in Warnfarbe, und im Dialog übernimmst du ihn mit „Betrag ändern '
        'ab …“. Bleibt ein Eingang oder eine Abbuchung aus, meldet die App nichts.\n\n'
        'Ab zwei Konten hat der Dialog einer Ausgabe wie der eines Vertrags das Feld '
        '„Zielkonto (optional)“, sobald es ein offenes Konto der Art „Tagesgeld/Sparkonto“ '
        'gibt. Wählen lässt sich ein solches Konto, wenn es einen Anfangsstand hat; in der Liste '
        'der Ausgaben steht es dann unter der Kategorie. Eine Sparrate mit Zielkonto bleibt '
        'Ausgabe in Saldo, Budget und Sparquote, senkt den geplanten Kontostand aber nicht – in '
        'jedem Monat, an dessen Ende das Zielkonto mit seinem Anfangsstand zählt. Wird es '
        'geschlossen, zählt der Monat des Schließens nur mit, wenn das am Monatsletzten geschah.',
    [Modul.posten, Modul.vertraege, Modul.kredite],
  ),
  Hilfethema(
    'Buchen: Haushaltsbuch und Kontoimport',
    'Im Haushaltsbuch stehen die tatsächlichen Buchungen – von Hand erfasst oder als '
        'CSV-Datei deiner Bank eingelesen. Der Kontoimport ordnet sie über Stichwörter einer '
        'Kategorie zu; was schon erfasst scheint, übernimmt er nur über „Trotzdem übernehmen“. '
        'Den Vertrag oder Kredit einer Zahlung schlägt er über den Namen vor, sonst über den '
        'Anbieter und bei Verträgen zuletzt über die Vertragsnummer im Verwendungszweck. Einen '
        'Vertrag, der vor dem Buchungstag geendet hat, schlägt er nicht vor. '
        'Eine Kategorie, die nur noch der Import nutzt, löschst du mit einer Ersatzkategorie; '
        'feste wie „Gehalt“ sind gesperrt.\n\n'
        'Neben Ausgabe und Einnahme gibt es zwei weitere Typen. Eine Erstattung – Rücksendung, '
        'Pfand, Kassenleistung – mindert die Ausgaben ihrer Kategorie im Monat des Datums; in der '
        'Liste steht sie mit Minus. Eine Umbuchung verschiebt Geld zwischen eigenen Konten und '
        'zählt weder als Einnahme noch als Ausgabe; mit einem Konto nennst du das andere Konto in '
        'der Beschreibung, ab zwei Konten wählst du es im Feld „Gegenkonto“. Sparraten bleiben '
        'Ausgaben unter „Sparen & Vorsorge“. Die Chips über der '
        'Liste zeigen „Alle“, nur „Einnahmen“, „Ausgaben“ oder „Umbuchungen“. Der Kontoimport '
        'macht aus einem Eingang nie von selbst eine Zahlung: Er wird eine Einnahme, eine '
        'Erstattung (unter einer Kategorie, die nur in der Liste der Ausgaben steht) oder eine '
        'Umbuchung; ein Guthaben vom Vertragspartner wird eine Einnahme „Sonstiges“. Den Typ zeigt '
        'die Spalte „Ziel“, und im Dialog der Zeile sagt ein Satz, wie sie übernommen wird. Ein '
        'Stichwort kann sich unter „Vertrag oder Kredit“ einen Vertrag oder Kredit merken; das '
        'gilt für Abbuchungen, bei Verträgen bis zum Vertragsende. Eine Wahl an der Zeile geht '
        'vor; „vom Stichwort“ zeigt die gemerkte Zuordnung, „Stichwort-Vertrag beendet“ einen '
        'Vertrag, der am Buchungstag schon geendet hat, und „Stichwort zeigt ins Leere“ einen '
        'Vertrag oder Kredit, den es nicht mehr gibt.\n\n'
        'Ab zwei Konten wählst du in jeder Buchung und Zahlung das Konto; die Liste zeigt die '
        'Spalte „Konto“, und der Kontofilter zeigt nur die Buchungen eines Kontos. Wechselst du '
        'das Konto einer Buchung, sagt der Dialog, wie sich die Stände beider Konten ändern. Mit '
        '„Gegenbuchung anlegen“ legt die App bei einer Umbuchung die Buchung auf dem Gegenkonto '
        'gleich mit an; liest du für dieses Konto Auszüge ein, kommt sie aus der Datei. Eine '
        'Zahlung, die als Eingang aufs Konto kommt, kennzeichnest du mit „Eingang aufs Konto '
        '(z. B. Erstattung)“; Restschuld und Ausgaben rechnen wie bisher.',
    [Modul.haushaltsbuch, Modul.einstellungen],
  ),
  Hilfethema(
    'Konten rückwirkend einrichten',
    'Nach dem Update stehen alle bisherigen Buchungen und Zahlungen beim Konto „Girokonto“ – dem '
        'Konto aus der Umstellung, bei dem die Buchungen aus der Zeit vor den Konten stehen. Gib '
        'ihm im Haushaltsbuch unter „Konten“ zuerst den Namen deines Kontos und trag seinen '
        'Anfangsstand ein: den Stand laut Kontoauszug am Ende des Tags vor dem Anfangsdatum. Leg '
        'dieses Konto nicht neu an – sonst stehen die bisherigen Buchungen bei einem anderen Konto '
        'als die neuen.\n\n'
        'Leg danach die weiteren Konten an, jedes mit Art, Inhaber, Kennung und Anfangsstand. An '
        'der Kennung – den letzten Stellen der IBAN – erkennt der Kontoimport, zu welchem Konto '
        'eine Datei gehört. Bei einer Kreditkarte ist der Anfangsstand der offene Betrag mit '
        'Minus, auch mit Umsätzen, die noch nicht abgerechnet sind. Die Kartenumsätze aus dem '
        'Anfangsstand zählen in keinem Jahr; das Jahr des Anfangsdatums enthält genau die '
        'Kartenumsätze ab diesem Tag.\n\n'
        'Lies dann die Auszüge jedes Kontos ein. Im Dialog „Kontoauszug einlesen“ wählst du das '
        'Konto der Datei – nennt die Datei eine IBAN, erkennt die App es selbst –, den Betrag in '
        'einer oder in zwei Spalten („Abbuchung (Soll)“ und „Gutschrift (Haben)“) und die Spalte '
        '„Status“: Zeilen mit „vorgemerkt“ werden übersprungen. Liefert die Bank Abbuchungen ohne '
        'Minus, schalte „Vorzeichen umkehren“ ein. Hat der Auszug einer Kreditkarte zwei '
        'Datumsspalten, wähle für „Buchungstag“ die Spalte mit dem Buchungsdatum. Die App merkt '
        'sich je Konto Spalten und Vorzeichen der zuletzt eingelesenen Datei. Was du übernommen, '
        'als erledigt gemerkt oder entfernt hast, kommt beim nächsten Einlesen nicht wieder – lass '
        'die Zeiträume beim Export deshalb lieber ein paar Tage überlappen als eine Lücke.\n\n'
        'Prüf danach die Überträge: Geld zwischen deinen Konten steht in zwei Auszügen. „Überträge '
        'prüfen“ in der Importliste zeigt die Paare und fragt, was sie sind. Steht im '
        'Haushaltsbuch „Gegenbuchung fehlt“, klick darauf: Dort trägst du die Gegenbuchung ein, '
        'sagst, dass das Geld vor deinem Anfangsstand ankam oder nie ankam, oder verbindest einen '
        'Umsatz, der schon auf dem anderen Konto steht. Liest du für ein Konto keine Auszüge ein, '
        'buchst du seine Umsätze von Hand. Steht die Abbuchung seiner Abrechnung ab dem '
        'Anfangsdatum noch als Ausgabe auf dem Girokonto, stell sie im Buchungsdialog auf '
        '„Umbuchung (Abgang)“ mit diesem Konto als Gegenkonto und lass „Gegenbuchung anlegen“ an '
        '– sonst zählen die Umsätze doppelt.\n\n'
        'Gleiche zum Schluss jedes Konto von vorn nach hinten ab, Auszug für Auszug. Ein Abgleich '
        'hält den Stand laut Bank an einem Tag fest; die App vergleicht ihn mit dem Stand, den sie '
        'aus Anfangsstand und Bewegungen rechnet. „abgestimmt bis“ nennt den Tag, bis zu dem alle '
        'Abgleiche eines Kontos der Reihe nach auf den Cent stimmen. Weichen alle Abgleiche um '
        'denselben Betrag ab, stimmt meist der Anfangsstand nicht. Buchungen und Zahlungen vor dem '
        'Anfangsdatum zählen weiter im Haushalt, aber nicht zum Kontostand.\n\n'
        '„Umschichten“ zählt nicht als Ausgabe. „Sparrate“ auf ein Sparkonto bleibt Ausgabe in '
        'Budget und Sparquote; auf dem Sparkonto steht der Eingang als Umbuchung. Zahlt ein '
        'Vertrag auf ein Sparkonto ein, trag es im Vertrag unter „Zielkonto (optional)“ ein.\n\n'
        '„Entfernen“ nimmt eine Zeile aus der Importliste und überspringt den Umsatz beim nächsten '
        'Einlesen; im Dialog „Kontoauszug einlesen“ nimmst du früher entfernte Umsätze wieder auf. '
        '„Bereits erfasste als erledigt merken“ nimmt Zeilen aus der Liste, deren Buchung oder '
        'Zahlung schon erfasst ist. „Zurücknehmen“ in der Tabelle „Einlesevorgänge“ nimmt die '
        'offenen Zeilen einer Datei wieder aus der Importliste; schon Übernommenes bleibt auf '
        'seinem Konto, und liest du die Datei noch einmal ein, kommen die zurückgenommenen Zeilen '
        'wieder.\n\n'
        'Hast du eine Ausgabe oder Einnahme zur Umbuchung gemacht, steht im Buchungsdialog '
        '„Umgestellt aus …“; „Wieder als … führen“ nimmt das zurück. Die Gegenbuchung und ein '
        'gemerktes Stichwort bleiben, wie sie sind.',
    [Modul.haushaltsbuch, Modul.einstellungen],
  ),
  Hilfethema(
    'Auswerten: Dashboard, Jahresplan und Budget',
    'Das Dashboard zeigt die Kennzahlen des Planjahres und Hinweise, die direkt in das '
        'passende Modul führen. Die Karte „Nächste Termine“ zeigt, was überfällig ist oder in '
        'den nächsten 30 Tagen ansteht, aufgefüllt mit den folgenden Terminen bis zu sechs '
        'Zeilen; darunter steht, wie viele weitere es gibt. Ein Klick öffnet den Termin in '
        'seinem Modul, ein eigener Termin öffnet sich zum Bearbeiten, „Alle Termine“ zeigt die '
        'ganze Liste. Abgehakt wird unter „Termine & Fristen“. Die Hinweise stehen in zwei '
        'Gruppen: Unter „Zu erledigen“ steht, was eine Frist hat oder etwas von dir braucht – '
        'etwa eine Kündigungsfrist, eine fehlende Rate oder ein überfälliger einmaliger Posten '
        '–, unter „Lage“, wie es um Rente, Versicherungen, Notgroschen und Szenarien steht; in '
        'jeder Gruppe kommt das Dringendste zuerst, die Erinnerung an den Stand zum Jahresende '
        'steht immer ganz oben. Was in Ordnung ist, fasst die Zeile „… weitere in Ordnung“ '
        'zusammen, wenn alles in Ordnung ist, die Zeile „Alle … Hinweise in Ordnung“; ein '
        'Klick klappt sie auf, und so bleibt sie, bis du die App schließt. „Bestand und '
        'Schulden“ nennt den Kontostand am 31.12. laut Plan und, sobald du Vermögen erfasst '
        'hast, dein Nettovermögen – Vermögen minus Restschuld der Kredite.\n\n'
        'Der Jahresplan stellt Plan und Ist für alle zwölf Monate gegenüber, samt einmaliger '
        'Posten und Kontostand. Im Budget legst du je Kategorie einen '
        'Monatsbetrag fest und siehst, wie viel davon verbraucht ist. Ein Vertrag zählt im '
        'Budget und im Dashboard erst ab dem Monat seines Beginns: Ein Vertrag, der am 01.04. '
        'beginnt, fehlt im Budget von Januar bis März.\n\n'
        'Über „… · Vorschau“ neben dem Planjahr siehst du das nächste Jahr, bevor du das '
        'laufende abschließt – mit den Beträgen, die dann gelten – auch mit schon erfassten '
        'Betragsänderungen – und den einmaligen Posten, die dann fällig sind. Gespeichert '
        'wird dabei nichts. Einmalige Posten, die vor dem gezeigten Jahr fällig waren, blendet '
        'der Jahresplan aus; „Frühere anzeigen“ holt sie zurück und nennt, wie viele davon '
        'überfällig sind.\n\n'
        'Einen einmaligen Posten – etwa eine Nachzahlung oder ein Guthaben aus der '
        'Nebenkostenabrechnung – hakst du ab, sobald er bezahlt oder gutgeschrieben ist: mit dem '
        'Häkchen rechts in seiner Zeile oder im Dialog unter „Bezahlt am“. Weicht der Betrag '
        'ab, trägst du ihn unter „Tatsächlicher Betrag“ ein; kam es umgekehrt, etwa ein Guthaben '
        'statt einer Nachzahlung, mit Minus. Der Plan zählt einen abgehakten Posten im Monat, in '
        'dem er bezahlt ist, mit dem tatsächlichen Betrag – auch wenn das in einem anderen Jahr '
        'ist als die Fälligkeit; die Liste zeigt Plan, Ist und Abweichung. Was im Plan zählt '
        'und nach seinem Datum nicht abgehakt ist, steht als „Überfällig“ da; was schon vor dem '
        'Update fällig war, gilt als erledigt („Vergangen“). In „Abweichung Ausgaben“ steht '
        'eine gebuchte Nachzahlung als Mehrausgabe, weil der Plan sie unter „Einmalige Posten“ '
        'führt. Schon abgeschlossene Jahre behalten ihre Werte.\n\n'
        'Mit „Budget ändern ab …“ gilt ein neues Monatsbudget ab einem Monatsersten, auch '
        'rückwirkend; frühere Monate behalten ihr Budget, und die Karte „Budgetverlauf“ zeigt die '
        'Budgetänderungen. Mit „Ganzes Jahr“ zeigt das Budget je Kategorie Budget und Ist seit '
        'Januar und den Rest fürs Jahr, vom ersten Jahr mit Buchungen oder Zahlungen bis zum '
        'Planjahr; jedes Jahr rechnet mit dem Budget seiner Monate. Erstattungen mindern das Ist, '
        'Umbuchungen zählen nicht. Der Jahresplan vergleicht in „Abweichung Einnahmen“ und '
        '„Abweichung Ausgaben“ das Ist mit dem Plan, nur in Monaten mit Buchungen. Das Dashboard '
        'meldet feste Ausgaben, deren Abbuchung vom Plan abweicht, und die Mehrjahresübersicht im '
        'Jahresabschluss zeigt die Ausgaben je Kategorie über die Jahre mit der Veränderung zum '
        'Vorjahr.',
    [Modul.dashboard, Modul.jahresplan, Modul.budget],
  ),
  Hilfethema(
    'Termine und Benachrichtigungen',
    '„Termine & Fristen“ sammelt Kündigungsfristen, Vertragsenden („Vertrag endet“), '
        'Sonderkündigungen („Sonderkündigung prüfen“), fällige Beiträge („Beitrag fällig“), '
        'fällige und endende Einnahmen und Ausgaben, Zählerablesungen, letzte Kreditraten, '
        'Sparziele, Abrechnungen, Steuerfristen und eigene Termine in einer Liste; ein Klick auf '
        'einen Termin öffnet das Modul, aus dem er kommt. Über die Glocke dort schaltest du '
        'Benachrichtigungen ein: Windows erinnert dann am Tag selbst und – wählbar – bis 60 Tage '
        'vorher, auch wenn die App geschlossen ist. Im selben Dialog wählst du je Gruppe – etwa '
        'Kündigungen, Ablesungen und Vorräte oder eigene Termine – einen eigenen Vorlauf oder '
        '„Nicht erinnern“; ohne eigene Wahl gilt „Vorab erinnern“ für alle. „Nicht erinnern“ '
        'betrifft nur Windows: Liste und Dashboard zeigen den Termin weiter wie jeden anderen. '
        'Erledigte Termine bekommen keine Erinnerung mehr. Bei wiederkehrenden Terminen '
        'erinnert Windows an jedes Vorkommen in der Vorschau der Liste, auch wenn die Liste nur '
        'das nächste zeigt. Vorgemerkt wird bis zum Ende der Vorschau, höchstens ein Jahr im '
        'Voraus; öffnest du die App länger nicht, erinnert Windows an spätere Termine nicht. '
        'Trägst du einen Termin erst ein, wenn sein Vorlauf schon begonnen hat, erinnert Windows '
        'nur noch am Tag selbst. Was Windows schon angezeigt hat, bleibt in seiner '
        'Benachrichtigungsliste stehen, bis du es dort schließt – auch wenn du den Termin '
        'inzwischen erledigt hast.\n\n'
        'Was erledigt ist, hakst du mit dem Häkchen rechts in der Zeile ab – mit Datum und, wenn '
        'du magst, einer Notiz. Der Termin verschwindet dann aus der Liste, aus der Zahl '
        '„Dringend“ und aus den Erinnerungen; unter „Erledigt“ findest du ihn wieder und kannst '
        'den Haken dort ändern oder zurücknehmen. Bei einer Kündigungsfrist wählst du „Läuft '
        'weiter“, wenn sich der Vertrag verlängert – dasselbe wie „Frist geprüft – läuft '
        'weiter“ am Vertrag –, sonst „Erledigt“. Nach „Erledigt“ steht am Vertrag „Frist '
        'geprüft“. Ist der Vertrag gekündigt, trägst du mit „Gekündigt“ das Enddatum ein. '
        'Ablesungen, Vorräte und „Beitrag fällig“ erledigen sich durch deine Eingaben von '
        'selbst; letzte Raten und Sparziele verschwinden 30 Tage nach ihrem Datum, „Vertrag '
        'endet“ sowie fällige und endende Einnahmen und Ausgaben am Tag danach. Diese Termine '
        'haben kein Häkchen. Einmalige Posten aus dem Jahresplan stehen hier als „Abrechnung: '
        '…“. Ihr Häkchen ist dasselbe wie in der Liste „Einmalige Posten“ – mit Datum und '
        'tatsächlichem Betrag statt einer Notiz –, und unter „Erledigt“ findest du sie wieder. '
        'Ohne Haken verschwinden sie 30 Tage nach ihrem Datum aus dieser Liste; im Jahresplan '
        'stehen sie weiter als „Überfällig“. Was schon vor dem Update fällig war, gilt als '
        'erledigt und steht hier nicht. Das Abhaken der Steuererklärung blättert das '
        'Steuerjahr nicht weiter.\n\n'
        'Eigene Termine können sich wiederholen: monatlich, vierteljährlich, halbjährlich, '
        'jährlich, alle 2 Jahre oder alle … Monate – etwa alle 120 Monate für den Ausweis –, auf '
        'Wunsch bis zu einem Datum. Jeder Termin der Reihe fällt auf denselben Tag wie der '
        'erste; gibt es den Tag in einem Monat nicht, gilt der Monatsletzte (aus dem 31.01. wird '
        'der 28.02., danach wieder der 31.03.). Die Liste zeigt je Reihe den nächsten Termin; '
        'verstrichene Termine der letzten 30 Tage bleiben als überfällig daneben stehen, bis du '
        'sie abhakst. Legst du eine Reihe mit einem Datum in der Vergangenheit an, nennt der '
        'Dialog solche überfälligen Termine gleich mit. Unter „Eigene Termine“ steht jede Reihe '
        'einmal mit ihrem nächsten Termin. Ändern und Löschen gelten immer für die ganze Reihe; '
        'erledigte Termine bleiben dabei im Verlauf. Eine Notiz zum Termin steht in der Liste '
        'klein unter dem Namen.\n\n'
        'Vierteljährliche, halbjährliche und jährliche Beträge stehen an ihrem Zahltag in der '
        'Liste – als „Beitrag fällig“, „Einnahme fällig“ oder „Ausgabe fällig“; „Einnahme '
        'endet“ und „Ausgabe endet“ nennen den letzten Tag eines Postens. Die App rechnet den '
        'Zahltag aus dem Beginn: Trag dort einen Tag ein, an dem schon gezahlt wurde, am besten '
        'die erste Zahlung – kein künftiges Datum. Ein Tag im laufenden Jahr nimmt die Monate '
        'davor aus dem Plan; liegt die erste Zahlung nicht vor, nimm einen Zahltag aus einem '
        'früheren Jahr. Nur ein Betrag, der wirklich erst später dazukommt, bekommt seinen '
        'ersten Zahltag als Beginn. Bei Verträgen geht die letzte erfasste Zahlung vor, danach '
        '„Vertragsjahr beginnt am“, wenn gesetzt. Ohne Beginn bleibt ein Posten übers Jahr '
        'verteilt und bekommt keinen Termin; ein Vertrag bekommt keinen, wenn ihm dazu Zahlung '
        'und „Vertragsjahr beginnt am“ fehlen. „Beitrag fällig“ heißt nach dem Zahltag noch so '
        'viele Tage „Dringend“, wie unter „Toleranz Zahlungen“ in den Einstellungen steht '
        '(Vorgabe 7 Tage), erst danach „Überfällig“ – mit derselben Toleranz wie der '
        'Zahlungscheck der Verträge.',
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
        'Zahlungen, die im Steuerjahr anfallen. Bei Miete, Heizkosten, Zinsen, Tilgung, '
        'Grundsteuer und sonstigen Einkünften in „Zuschüsse“, beim Wunscheinkommen der Rente, '
        'bei der geplanten Rate eines Sparziels und bei der Nebenkosten-Vorauszahlung schaltet '
        'ein Knopf im Feld zwischen „pro Monat“ und „pro Jahr“ um; unter dem Feld steht dann '
        'der Betrag, der gespeichert wird.\n\n'
        '„Stand festhalten“ im Vermögensverlauf hält Vermögen und Schulden zum Ende eines '
        'Monats fest, dazu – wenn du magst – die liquiden Mittel, den Kontostand der '
        'Girokonten und das in Sparzielen Angesparte. Die Schulden rechnet die App zum '
        'gewählten Monatsende, aus den Zahlungen bis zu diesem Tag.\n\n'
        'Im Dialog einer Position verknüpfst du sie unter „Geführtes Konto“ mit einem offenen '
        'Konto, das keine Kreditkarte ist – jedes Konto mit höchstens einer Position. Das Feld '
        'steht da, sobald eines der Konten, die noch frei sind, einen Anfangsstand hat, und '
        'immer bei einer Position, die schon verknüpft ist. Ist der Stand laut Bank des '
        'Kontos neuer als „Stand per“ der Position, steht in der Tabelle „Kontostand neuer“. Im '
        'Dialog bietet ein Band den Stand laut Bank an, auch wenn „Stand“ noch leer ist; „Stand '
        'übernehmen“ trägt Stand und Datum ein. Von selbst schreibt die App den Stand nie in die '
        'Position.',
    [Modul.vermoegen, Modul.baufinanzierung, Modul.zaehler, Modul.steuer, Modul.rente],
  ),
  Hilfethema(
    'Jahreswechsel und Archiv',
    'Der Jahresabschluss führt mit einer Checkliste durch den Jahreswechsel: Er hält die '
        'Werte des Jahres fest, legt eine vollständige Kopie der Datenbank als Archiv an und '
        'stellt das neue Planjahr ein. Du wählst, ob Plan, Ist oder Ist + Plan ins Archiv '
        'geht; Ist + Plan nimmt Monate mit Buchungen aus dem Ist. Beim Abschluss nimmt die App '
        'Vermögen, Schulden, liquide Mittel und Sparziele aus dem Stand zum 31.12. Fehlt er, '
        'nimmt sie die Werte von heute und rechnet die Schulden zum 31.12. Archivierte Jahre '
        'erscheinen in der Mehrjahresübersicht. „Versicherungsbeiträge im Jahr“ ist ab 1.5.0 '
        'die Summe der Monate im Planjahr; früher abgeschlossene Jahre behalten ihren Wert.\n\n'
        'Ab dem 31.12. erinnern ein Band in „Vermögen & Sparziele“ und eine Zeile ganz oben in '
        'den Hinweisen des Dashboards daran, den Stand zum 31.12. festzuhalten. Beim ersten '
        'Start im neuen Jahr hält die App ihn sonst selbst fest – mit den Werten von diesem '
        'Tag, die Schulden zum 31.12. gerechnet – und kennzeichnet ihn als „automatisch“. '
        'Prüfe ihn gegen deine Auszüge; mit „Speichern“ gilt er als geprüft. Einen Stand, den '
        'du schon festgehalten hast, überschreibt sie nie, und einen gelöschten legt sie '
        'nicht noch einmal an.\n\n'
        'Ein Klick auf ein Jahr der Mehrjahresübersicht öffnet sein Jahresblatt mit Plan, Ist, '
        'Kontostand und den Werten zum Jahresende. Steuer und Nebenkosten bleiben „vorläufig“, '
        'bis du das Ergebnis laut Bescheid oder Abrechnung im Jahresblatt einträgst – so lange '
        'erinnert das Dashboard daran. Nach dem Abschluss schlägt die App die einmaligen Posten '
        'des alten Jahres mit demselben Tag ein Jahr später vor – mit dem tatsächlichen Betrag, '
        'wenn du einen festgehalten hast; du kreuzt an, was wiederkommt. Die alten bleiben '
        'stehen; Haken werden nicht mitgenommen. Die Checkliste erkennt manches, was du schon '
        'erledigt hast, und blendet aus, was zu deinem Haushalt nicht passt – etwa Zähler oder '
        'Kredite, wenn du keine hast.\n\n'
        '„Aus dem Ist neu berechnen“ zieht Einnahmen und Ausgaben eines archivierten Jahres aus '
        'Haushaltsbuch und Zahlungen nach. Änderst oder löschst du später eine Zahlung, bleiben '
        'archivierte Jahre und festgehaltene Stände, wie sie sind – der Dialog sagt dir, was du '
        'neu festhalten oder neu berechnen kannst. Den letzten Abschluss kannst du im Jahresblatt '
        'zurücknehmen, solange das Planjahr noch auf dem Jahr danach steht und du ihn mit '
        'Version 1.4.0 oder neuer gemacht hast. Die Archivkopie bleibt liegen, die Haken der '
        'Checkliste auch.',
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
        'jetzige bleibt als „Vor Wiederherstellung“ liegen. Eine Sicherung aus einer Version vor '
        '1.7.0 kennt keine Konten: Danach stehen alle Buchungen und Zahlungen wieder bei einem '
        'Konto, und Konten, Anfangsstände, Abgleiche, gemerkte Spalten und der Importverlauf sind '
        'nicht mehr da. Eine Sicherung aus einer Version vor 1.8.0 kennt keine erledigten '
        'Termine: Danach sind Haken an Terminen, Wiederholungen und Notizen eigener Termine nicht '
        'mehr da, und die Erinnerungen gelten wieder für alle Gruppen gleich.\n\n'
        'Stellt ein Update die Datenbank um, legt die App vorher nach Möglichkeit eine Kopie an '
        'und meldet das einmal; danach sucht sie einmal nach Einträgen, die ins Leere zeigen, '
        'und meldet sich nur bei einem Fund („Einstellungen › Daten prüfen“). Früher mit '
        '„Betrag ändern ab …“ geteilte Einträge bietet „Daten prüfen“ an, zu einem Eintrag mit '
        'Betragsverlauf zusammenzuführen; dafür öffnet es sich nicht von selbst. Seit 1.6.0 meldet '
        'es auch Buchungen mit unbekanntem Typ, eine Kategorie „Umbuchung“ in deinen Listen und '
        'Stichwörter, deren gemerkter Vertrag oder Kredit fehlt, und es bietet an, Buchungen vom '
        'Typ „Einnahme“ unter einer Kategorie der Ausgaben als Erstattung zu führen. Seit 1.7.0 '
        'meldet es, wenn kein oder mehr als ein Konto als Konto aus der Umstellung gilt, wenn '
        'nicht genau ein offenes Konto Hauptkonto ist und wenn Buchungen, Zahlungen oder '
        'Importzeilen zu einem Konto gehören, das es nicht gibt. Verweise auf gelöschte Konten, '
        'Abgleiche und Einlesevorgänge ohne Konto, halb eingetragene Anfangsstände und Buchungen '
        'mit einem eigenen Konto als Gegenkonto meldet es ebenfalls; dafür öffnet es sich nicht '
        'von selbst. Seit 1.7.1 meldet es auch ein Konto, das mit mehreren '
        'Vermögenspositionen verknüpft ist; „Verknüpfung entfernen“ lässt es an der ersten. '
        'Auch dafür öffnet es sich nicht von selbst. Zurück zu einer '
        'älteren Version: Hat das Update die Datenbank nicht umgestellt – so von 1.7.0 auf '
        '1.7.1 –, öffnet die ältere Version deine Daten, wie sie sind; an der Datei ist nichts zu '
        'tun. Führ in 1.7.0 dann unter „Daten prüfen“ keine geteilten Ausgaben zusammen: Es '
        'beachtet ihre Zielkonten nicht, sie gingen verloren. Hat das Update umgestellt – so von '
        '1.7.0 oder 1.7.1 auf 1.8.0 –, öffnet die ältere Version die Datei nicht, sondern meldet, '
        'dass die Datenbank aus einer neueren Version stammt. Zurück geht es dann nur von Hand: '
        'Schließ die App, benenne finanzplanung.sqlite im Datenordner um und gib der '
        'Kopie vom Stand vor diesem Update (finanzplanung-vor-update-…) den Namen '
        'finanzplanung.sqlite. Was du seit dem Update eingegeben hast, fehlt dann. Eine ältere '
        'Kopie gehört zu einem früheren Update und enthält dessen Stand. '
        'Ein zweiter Start holt das offene Fenster nach vorn. Deinstallieren lässt die Daten '
        'liegen.\n\n'
        'Die Werte der Steuer- und Sozialparameter für ein neues Jahr bringt die App mit einem '
        'Update mit und trägt sie beim ersten Start von selbst ein. Eigene Werte – auch deinen '
        'Kirchensteuersatz und den Zusatzbeitrag deiner Krankenkasse – lässt sie stehen. Was '
        'eingetragen wurde, zeigt „Werte 2027 ansehen“ unter „Steuerparameter“; mitgelieferte '
        'Werte, die du nicht geändert hast, berichtigt ein späteres Update. Werte, deren '
        'Rechtsgrundlage beim Erscheinen der Version noch nicht beschlossen war, trägt die App '
        'als „vorläufig“ ein; ein späteres Update bestätigt oder berichtigt sie. Danach zeigt die '
        'App die Übersicht der Werte einmal von selbst – mit dem, was jetzt feststeht, berichtigt '
        'oder neu ist.',
    [Modul.einstellungen],
  ),
  Hilfethema(
    'Tastatur und schnelle Eingabe',
    'F1 öffnet diese Hilfe. Strg+N legt im sichtbaren Modul einen neuen Eintrag an – etwa eine '
        'Buchung, einen Vertrag oder einen Termin –, in der Detailansicht eines Vertrags oder '
        'Kredits eine Zahlung, Strg+F setzt die Schreibmarke ins Suchfeld; '
        'in Steuer und Einstellungen wechselt es dafür zu „Belege“ bzw. „Steuerparameter“.\n\n'
        'In einem Dialog speichert die Eingabetaste, sobald du in einem Textfeld stehst – außer '
        'beim Abschließen eines Jahres, beim Übernehmen einmaliger Posten, beim Speicherort und '
        'beim Einlesen eines Kontoauszugs; in der Notiz eines Vertrags beginnt sie eine neue '
        'Zeile, ebenso in der Notiz eines eigenen Termins, nicht aber in der Notiz beim '
        'Abhaken; in Rückfragen bestätigt sie nichts. Esc bricht einen Dialog ab, ohne zu '
        'speichern.\n\n'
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

/// Der Absatz zu den Überträgen zwischen eigenen Konten. Die Kurzanleitung hängt ihn an
/// das Thema zum Buchen, sobald es mindestens zwei Konten gibt.
const hilfeUebertraege = 'Geld zwischen deinen eigenen Konten steht in zwei Auszügen. Die App '
    'sucht das Gegenstück und fragt in „Überträge prüfen“: „Umschichten“ zählt nicht als Ausgabe, '
    '„Sparrate“ auf ein Sparkonto bleibt Ausgabe. Lies alle Konten ein, die du angelegt hast – bis '
    'dahin kann eine Abbuchung als Ausgabe stehen, die keine ist. „Gegenbuchung fehlt“ heißt: Auf '
    'dem anderen Konto fehlt das Gegenstück. Ein Stichwort unter „Umbuchung“, das das Konto der '
    'Zeile selbst nennt, bucht Eingänge und Abbuchungen, zu denen die App kein Gegenstück findet, '
    'ohne Nachfrage als Umbuchung – auch nach „Kein Übertrag“; „Gegenbuchung fehlt“ zeigt sich '
    'dafür nicht. Liegt die andere Seite auf einem Konto, für das du keine Auszüge einliest, buch '
    'sie dort von Hand – sonst stimmt dessen Kontostand nicht. Leg ein solches Stichwort nicht für '
    'Texte an, die auch von fremden Konten, als Zinsen oder als Gebühr kommen.';

/// Der Absatz zum Kontostand über alle Konten im Jahresplan. Die Kurzanleitung hängt ihn an
/// das Thema zum Auswerten, sobald ein Konto einen Anfangsstand hat.
const hilfeKontenImPlan = 'Hat ein Konto einen Anfangsstand, gilt der Kontostand des '
    'Jahresplans für alle geführten Konten zusammen, die Kreditkarte als Minus, und der '
    'Anfangssaldo steht für die Summe deiner Konten am 01.01. Weicht er davon ab, sagt es ein '
    'Band über den Kennzahlen; „Summe übernehmen …“ öffnet den Dialog „Anfangssaldo“ mit der '
    'Summe im Feld. Fehlt einem Konto noch der Anfangsstand, nennt das Band es. Ausgaben mit '
    'Zielkonto zählen im Saldo als Ausgabe, bleiben aber auf deinen Konten; was sie im Monat '
    'ausmachen, zeigt die Zeile „Auf eigene Konten“. In der Tabelle „Ist“ nimmt „Kontostand '
    '(Prognose)“ bis zum letzten vergangenen Monat die Summe deiner Konten und rechnet danach mit '
    'dem Plan weiter; die Kennzahl „Kontostand am 31.12.“ nennt die Prognose zum Jahresende. '
    'Für Monate, bevor dein erstes Konto zählt, zeigt die Prognose den Plan. '
    'Weicht die Summe deiner Konten von dem ab, was das Haushaltsbuch erwarten lässt – meist '
    'durch Umbuchungen auf oder von einem Konto, das die App nicht führt –, steht ein '
    'geschlossenes Konto rechnerisch nicht auf null oder weichen deine Konten am Jahresbeginn '
    'rechnerisch vom Stand laut Bank ab, erklärt es ein Band unter der Tabelle; ein Konto, das '
    'im Jahr dazukommt, nennt es dort mit. Einen einmaligen Posten, der im Plan zählt, dessen '
    'Tag vorbei ist und den du noch nicht abgehakt hast, rechnet die Prognose im laufenden '
    'Monat mit – eine Nachzahlung zieht sie ab, ein Guthaben zählt sie dazu. Was schon vor dem '
    'Update fällig war, gilt als erledigt. Auf dem Dashboard steht die Prognose unter „Bestand '
    'und Schulden“ als „Kontostand 31.12. (Prognose)“ unter dem Planwert, sobald ein Monat des '
    'Planjahres vorbei ist, in dem deine Konten zählen – im Januar des Planjahres also noch '
    'nicht.';

/// Der Absatz zum Kontostand über alle Konten beim Jahresabschluss. Die Kurzanleitung hängt
/// ihn an das Thema zum Jahreswechsel, sobald ein Konto einen Anfangsstand hat.
const hilfeKontenImAbschluss = 'Zählt zum 31.12. ein Konto mit seinem Anfangsstand, gilt der '
    'Kontostand in „Jahr abschließen“ für alle Konten: Steht ihre Summe zum 31.12. ganz laut '
    'Bank fest, ist „Laut Auszug“ damit vorbelegt. Sonst bietet – sobald der 31.12. vorbei ist – '
    'ein Band sie mit „Übernehmen“ an und nennt die Konten, die nur rechnerisch darin stehen; '
    'fehlt einem Konto der Anfangsstand, nennt das Band es. Rechnet „Laut Plan“ mit einem '
    'Anfangssaldo, der nicht zur Summe deiner Konten am 01.01. passt, warnt ein Band; '
    '„Anfangssaldo anpassen …“ öffnet den Dialog „Anfangssaldo“. Stammt der Kontostand aus den '
    'Konten, steht im Jahresblatt unter „Kontostand“ „Summe der geführten Konten“. „Aus dem Ist '
    'neu berechnen“ trägt einen fehlenden Kontostand aus den Konten nach, wenn ihre Summe zum '
    '31.12. ganz laut Bank feststeht. Nach dem Jahreswechsel gleicht die Checkliste den '
    'Anfangssaldo mit der Summe deiner Konten am 31.12. ab; wo ein Stand laut Bank fehlt, zählt '
    'der rechnerische.';

/// Der Text eines Themas, wie die Kurzanleitung ihn zeigt. Ab zwei Konten
/// ([mehrereKonten]) steht unter dem Thema zum Buchen zusätzlich
/// [hilfeUebertraege]. Hat ein Konto einen Anfangsstand ([kontoMitAnfangsstand]),
/// steht unter dem Thema zum Auswerten [hilfeKontenImPlan] und unter dem zum
/// Jahreswechsel [hilfeKontenImAbschluss] – erst dann rechnen Jahresplan und
/// Abschluss mit den Konten. Sonst gilt nur [Hilfethema.text].
String hilfetext(
  Hilfethema t, {
  required bool mehrereKonten,
  bool kontoMitAnfangsstand = false,
}) {
  // Die Themen stehen fest an ihren Plätzen der Kurzanleitung: Buchen an
  // dritter, Auswerten an fünfter, der Jahreswechsel an neunter Stelle.
  final zusatz = switch (t) {
    _ when identical(t, hilfethemen[2]) && mehrereKonten => hilfeUebertraege,
    _ when identical(t, hilfethemen[4]) && kontoMitAnfangsstand => hilfeKontenImPlan,
    _ when identical(t, hilfethemen[8]) && kontoMitAnfangsstand => hilfeKontenImAbschluss,
    _ => null,
  };
  return zusatz == null ? t.text : '${t.text}\n\n$zusatz';
}
