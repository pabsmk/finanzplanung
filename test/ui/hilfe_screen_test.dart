import 'dart:io' show File;

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/aktualisierungsdienst.dart';
import 'package:finanzplanung/app/system.dart';
import 'package:finanzplanung/app/updatepruefung.dart';
import 'package:finanzplanung/app/version.dart';
import 'package:finanzplanung/data/db/datenbank.dart' show AppDatenbank, KontenCompanion;
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/domain/aktualisierung/aktualisierung.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/termine/termine.dart' show inVorschau, rueckschauTage;
import 'package:finanzplanung/domain/zaehler/jahresrechnung.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeldregeln.dart';
import 'package:finanzplanung/ui/hilfe/hilfethemen.dart';
import 'package:finanzplanung/ui/shell/app_shell.dart';
import 'package:finanzplanung/ui/shell/modul.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/widgets/fortschrittsbalken.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_hilfen.dart' show standhinweisText;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/aktualisierung_test.dart' show githubAntwort;
import 'beispielhaushalt.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Finder _navEintrag(String titel) =>
    find.descendant(of: find.byType(Seitenleiste), matching: find.text(titel));

Future<void> _oeffneHilfe(WidgetTester tester) => _tippe(tester, _navEintrag('Hilfe'));

/// Das gezeigte Modul.
Modul _modul(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AppShell)))
        .read(ausgewaehltesModulProvider);

/// Der Status neben der Version.
String _chip(WidgetTester tester) => tester.widget<StatusChip>(find.byType(StatusChip)).text;

/// Version 1.1.0, wie GitHub sie meldet.
Veroeffentlichung _neu({bool mitInstaller = true}) => Veroeffentlichung.ausGithub(
      githubAntwort(anhaenge: mitInstaller ? null : const []),
    )!;

/// Die laufende App gilt als 1.0.0 – so bleibt 1.1.0 ein Update, gleich welche
/// Version das Projekt inzwischen trägt.
final Override _laufend =
    installierteVersionProvider.overrideWithValue(const Versionsnummer(1, 0, 0));

/// Merkt sich, was die App außerhalb ihres Fensters anstößt.
class _System {
  final adressen = <String>[];
  final ordner = <String>[];
  var beendet = 0;
  bool installiert = true;

  List<Override> get anbieter => [
        adresseOeffnenProvider.overrideWithValue((adresse) async => adressen.add(adresse)),
        ordnerOeffnenProvider.overrideWithValue((pfad) async => ordner.add(pfad)),
        beendenProvider.overrideWithValue(() async => beendet++),
        installiertProvider.overrideWithValue(installiert),
      ];
}

// Die Wortlaute der Kurzanleitung zu den Konten stehen hier fest – nicht aus hilfethemen
// gelesen, sonst prüften die Tests nichts.

const _absatz1 = 'Nach dem Update stehen alle bisherigen Buchungen und Zahlungen beim Konto '
    '„Girokonto“ – dem Konto aus der Umstellung, bei dem die Buchungen aus der Zeit vor den Konten '
    'stehen. Gib ihm im Haushaltsbuch unter „Konten“ zuerst den Namen deines Kontos und trag '
    'seinen Anfangsstand ein: den Stand laut Kontoauszug am Ende des Tags vor dem Anfangsdatum. '
    'Leg dieses Konto nicht neu an – sonst stehen die bisherigen Buchungen bei einem anderen Konto '
    'als die neuen.';

const _absatz2 = 'Leg danach die weiteren Konten an, jedes mit Art, Inhaber, Kennung und '
    'Anfangsstand. An der Kennung – den letzten Stellen der IBAN – erkennt der Kontoimport, zu '
    'welchem Konto eine Datei gehört. Bei einer Kreditkarte ist der Anfangsstand der offene Betrag '
    'mit Minus, auch mit Umsätzen, die noch nicht abgerechnet sind. Die Kartenumsätze aus dem '
    'Anfangsstand zählen in keinem Jahr; das Jahr des Anfangsdatums enthält genau die '
    'Kartenumsätze ab diesem Tag.';

const _absatz3 = 'Lies dann die Auszüge jedes Kontos ein. Im Dialog „Kontoauszug einlesen“ wählst '
    'du das Konto der Datei – nennt die Datei eine IBAN, erkennt die App es selbst –, den Betrag '
    'in einer oder in zwei Spalten („Abbuchung (Soll)“ und „Gutschrift (Haben)“) und die Spalte '
    '„Status“: Zeilen mit „vorgemerkt“ werden übersprungen. Liefert die Bank Abbuchungen ohne '
    'Minus, schalte „Vorzeichen umkehren“ ein. Hat der Auszug einer Kreditkarte zwei '
    'Datumsspalten, wähle für „Buchungstag“ die Spalte mit dem Buchungsdatum. Die App merkt sich '
    'je Konto Spalten und Vorzeichen der zuletzt eingelesenen Datei. Was du übernommen, als '
    'erledigt gemerkt oder entfernt hast, kommt beim nächsten Einlesen nicht wieder – lass die '
    'Zeiträume beim Export deshalb lieber ein paar Tage überlappen als eine Lücke.';

const _absatz4 = 'Prüf danach die Überträge: Geld zwischen deinen Konten steht in zwei Auszügen. '
    '„Überträge prüfen“ in der Importliste zeigt die Paare und fragt, was sie sind. Steht im '
    'Haushaltsbuch „Gegenbuchung fehlt“, klick darauf: Dort trägst du die Gegenbuchung ein, sagst, '
    'dass das Geld vor deinem Anfangsstand ankam oder nie ankam, oder verbindest einen Umsatz, der '
    'schon auf dem anderen Konto steht. Liest du für ein Konto keine Auszüge ein, buchst du '
    'seine Umsätze von Hand. Steht die Abbuchung seiner Abrechnung ab dem Anfangsdatum noch als '
    'Ausgabe auf dem Girokonto, stell sie im Buchungsdialog auf „Umbuchung (Abgang)“ mit diesem '
    'Konto als Gegenkonto und lass „Gegenbuchung anlegen“ an – sonst zählen die Umsätze '
    'doppelt.';

const _absatz5 = 'Gleiche zum Schluss jedes Konto von vorn nach hinten ab, Auszug für Auszug. Ein '
    'Abgleich hält den Stand laut Bank an einem Tag fest; die App vergleicht ihn mit dem Stand, '
    'den sie aus Anfangsstand und Bewegungen rechnet. „abgestimmt bis“ nennt den Tag, bis zu dem '
    'alle Abgleiche eines Kontos der Reihe nach auf den Cent stimmen. Weichen alle Abgleiche um '
    'denselben Betrag ab, stimmt meist der Anfangsstand nicht. Buchungen und Zahlungen vor dem '
    'Anfangsdatum zählen weiter im Haushalt, aber nicht zum Kontostand.';

const _absatz6 = '„Umschichten“ zählt nicht als Ausgabe. „Sparrate“ auf ein Sparkonto bleibt '
    'Ausgabe in Budget und Sparquote; auf dem Sparkonto steht der Eingang als Umbuchung. Zahlt ein '
    'Vertrag auf ein Sparkonto ein, trag es im Vertrag unter „Zielkonto (optional)“ ein.';

const _absatz7 = '„Entfernen“ nimmt eine Zeile aus der Importliste und überspringt den Umsatz beim '
    'nächsten Einlesen; im Dialog „Kontoauszug einlesen“ nimmst du früher entfernte Umsätze wieder '
    'auf. „Bereits erfasste als erledigt merken“ nimmt Zeilen aus der Liste, deren Buchung oder '
    'Zahlung schon erfasst ist. „Zurücknehmen“ in der Tabelle „Einlesevorgänge“ nimmt die offenen '
    'Zeilen einer Datei wieder aus der Importliste; schon Übernommenes bleibt auf seinem Konto, '
    'und liest du die Datei noch einmal ein, kommen die zurückgenommenen Zeilen wieder.';

const _absatz8 = 'Hast du eine Ausgabe oder Einnahme zur Umbuchung gemacht, steht im '
    'Buchungsdialog „Umgestellt aus …“; „Wieder als … führen“ nimmt das zurück. Die Gegenbuchung '
    'und ein gemerktes Stichwort bleiben, wie sie sind.';

const _kreditkartensatz = 'Die Kartenumsätze aus dem Anfangsstand zählen in keinem Jahr; das '
    'Jahr des Anfangsdatums enthält genau die Kartenumsätze ab diesem Tag.';

const _uebertraege = 'Geld zwischen deinen eigenen Konten steht in zwei Auszügen. Die App sucht '
    'das Gegenstück und fragt in „Überträge prüfen“: „Umschichten“ zählt nicht als Ausgabe, '
    '„Sparrate“ auf ein Sparkonto bleibt Ausgabe. Lies alle Konten ein, die du angelegt hast – bis '
    'dahin kann eine Abbuchung als Ausgabe stehen, die keine ist. „Gegenbuchung fehlt“ heißt: Auf '
    'dem anderen Konto fehlt das Gegenstück.';

// Mit den Regeln für Umbuchungs-Stichwörter kommen Sätze an den Absatz zu den
// Überträgen; die Sätze davor bleiben Zeichen für Zeichen. Still gebucht werden nur
// Zeilen ohne Gegenstück – Zeilen mit Gegenstück ordnet die App wie jeden anderen Übertrag
// ein.
const _umbuchungsstichwort = 'Ein Stichwort unter „Umbuchung“, das das Konto der Zeile selbst '
    'nennt, bucht Eingänge und Abbuchungen, zu denen die App kein Gegenstück findet, ohne '
    'Nachfrage als Umbuchung – auch nach „Kein Übertrag“; „Gegenbuchung fehlt“ zeigt sich dafür '
    'nicht. $_kontoOhneAuszuege Leg ein solches Stichwort nicht für Texte an, die auch von fremden '
    'Konten, als Zinsen oder als Gebühr kommen.';

// Ein Konto, für das keine Auszüge eingelesen werden, erfährt von einer still gebuchten
// Umbuchung nichts.
const _kontoOhneAuszuege = 'Liegt die andere Seite auf einem Konto, für das du keine Auszüge '
    'einliest, buch sie dort von Hand – sonst stimmt dessen Kontostand nicht.';

const _umbuchungAlt = 'Eine Umbuchung verschiebt Geld zwischen eigenen Konten und zählt weder als '
    'Einnahme noch als Ausgabe; das andere Konto schreibst du in die Beschreibung.';

const _umbuchungNeu = 'Eine Umbuchung verschiebt Geld zwischen eigenen Konten und zählt weder als '
    'Einnahme noch als Ausgabe; mit einem Konto nennst du das andere Konto in der Beschreibung, ab '
    'zwei Konten wählst du es im Feld „Gegenkonto“.';

const _abZweiKonten = 'Ab zwei Konten wählst du in jeder Buchung und Zahlung das Konto; die Liste '
    'zeigt die Spalte „Konto“, und der Kontofilter zeigt nur die Buchungen eines Kontos. Wechselst '
    'du das Konto einer Buchung, sagt der Dialog, wie sich die Stände beider Konten ändern. Mit '
    '„Gegenbuchung anlegen“ legt die App bei einer Umbuchung die Buchung auf dem Gegenkonto gleich '
    'mit an; liest du für dieses Konto Auszüge ein, kommt sie aus der Datei. Eine Zahlung, die als '
    'Eingang aufs Konto kommt, kennzeichnest du mit „Eingang aufs Konto (z. B. Erstattung)“; '
    'Restschuld und Ausgaben rechnen wie bisher.';

const _gezahltVon = '„Gezahlt von“ kommt vom Inhaber des Kontos; du kannst es in der Zahlung '
    'ändern.';

const _sicherungVorKonten = 'Eine Sicherung aus einer Version vor 1.7.0 kennt keine Konten: Danach '
    'stehen alle Buchungen und Zahlungen wieder bei einem Konto, und Konten, Anfangsstände, '
    'Abgleiche, gemerkte Spalten und der Importverlauf sind nicht mehr da.';

const _sicherungVorTerminen = 'Eine Sicherung aus einer Version vor 1.8.0 kennt keine erledigten '
    'Termine: Danach sind Haken an Terminen, Wiederholungen und Notizen eigener Termine nicht mehr '
    'da, und die Erinnerungen gelten wieder für alle Gruppen gleich.';

const _sicherungVorErklaerungen = 'Eine Sicherung aus einer Version vor 1.9.0 kennt keine Abgaben '
    'und Bescheide deiner Steuererklärungen: Danach sind sie, die Fristen, die je Steuerjahr '
    'festgehaltenen Angaben zu Haushalt und Personen und das Festhalten der §\u00A035a-Beträge '
    'nicht mehr da; ein Haken am Termin „Steuererklärung“ aus der Zeit davor gilt weiter als '
    'abgegeben. Auch Vorauszahlungen, bewilligte Leistungen, die Verknüpfung von Belegen mit '
    'Zahlungen und Buchungen und die Angabe, ob jemand Kinder hat oder hatte, fehlen dann. Prüfe '
    'danach im Modul Steuer, ob die Angabe zu gemeinsamer oder eigener Erklärung noch stimmt.';

const _sicherungVorWohnungen = 'Eine Sicherung aus einer Version vor 1.10.0 kennt eine Wohnung '
    'und höchstens eine Abrechnung der Nebenkosten: Weitere Wohnungen und Abrechnungen, Beträge '
    'laut Abrechnung, der Stand deiner Prüfung und abgeschlossene Zähler sind danach nicht mehr '
    'da.';

const _verknuepfungen = 'Seit 1.7.1 meldet es auch ein Konto, das mit mehreren '
    'Vermögenspositionen verknüpft ist; „Verknüpfung entfernen“ lässt es an der ersten. Auch '
    'dafür öffnet es sich nicht von selbst.';

const _meldungenWohnungen = 'Seit 1.10.0 meldet es auch Zähler und Abrechnungen ohne Wohnung, '
    'Kostenarten ohne Abrechnung, mehrere hauptsächlich bewohnte Wohnungen, ungültige '
    'Berichtigungen und Abrechnungen, die sich ihre Steuerbelege teilen. Wurde ein Zähler am '
    'letzten Tag des Abrechnungsjahres getauscht und beginnt das neue Jahr mit dem Stand des '
    'alten, bietet es den Stand des neuen Zählers an; geändert wird er erst mit deinem Klick. '
    'Dafür öffnet es sich von selbst.';

// Der Weg zurück hängt daran, ob das Update die Datenbank umgestellt hat: Nur dann gibt es
// eine Kopie vor dem Update, und nur die dieses Updates passt.
const _wegZurueck = 'Zurück zu einer älteren Version: Hat das Update die Datenbank nicht '
    'umgestellt – so von 1.7.0 auf 1.7.1 –, öffnet die ältere Version deine Daten, wie sie sind; '
    'an der Datei ist nichts zu tun. Was die ältere Version noch nicht kennt, zeigt sie nicht und '
    'rechnet auch nicht damit. Kennt sie schon Steuererklärungen, aber keine Vorauszahlungen, und '
    'trägst du dort eine Abgabe ein, hält sie die Schätzung ohne Vorauszahlungen fest; das ändert '
    'sich später nicht von selbst. Führ in 1.7.0 dann unter „Daten prüfen“ keine geteilten '
    'Ausgaben zusammen: Es beachtet ihre Zielkonten nicht, sie gingen verloren. Hat das Update '
    'umgestellt – so von 1.9.0 oder 1.9.1 auf 1.10.0 –, öffnet die ältere Version die Datei '
    'nicht, sondern meldet, dass die Datenbank aus einer neueren Version stammt. Zurück geht es '
    'dann nur von Hand: Schließ die App, benenne finanzplanung.sqlite im Datenordner um und gib '
    'der Kopie vom Stand vor diesem Update (finanzplanung-vor-update-…) den Namen '
    'finanzplanung.sqlite. Was du seit dem Update eingegeben hast, fehlt dann. Eine ältere Kopie '
    'gehört zu einem früheren Update und enthält dessen Stand.';

const _neueMeldungen = 'Seit 1.6.0 meldet es auch Buchungen mit unbekanntem Typ, eine Kategorie '
    '„Umbuchung“ in deinen Listen und Stichwörter, deren gemerkter Vertrag oder Kredit fehlt, und '
    'es bietet an, Buchungen vom Typ „Einnahme“ unter einer Kategorie der Ausgaben als Erstattung '
    'zu führen. Seit 1.7.0 meldet es, wenn kein oder mehr als ein Konto als Konto aus der '
    'Umstellung gilt, wenn nicht genau ein offenes Konto Hauptkonto ist und wenn Buchungen, '
    'Zahlungen oder Importzeilen zu einem Konto gehören, das es nicht gibt. Verweise auf gelöschte '
    'Konten, Abgleiche und Einlesevorgänge ohne Konto, halb eingetragene Anfangsstände und '
    'Buchungen mit einem eigenen Konto als Gegenkonto meldet es ebenfalls; dafür öffnet es sich '
    'nicht von selbst.';

// Was die Kurzanleitung erst mit einem Konto mit Anfangsstand sagt.

const _kontenImPlan = 'Hat ein Konto einen Anfangsstand, gilt der Kontostand des Jahresplans '
    'für alle geführten Konten zusammen, die Kreditkarte als Minus, und der Anfangssaldo steht '
    'für die Summe deiner Konten am 01.01. Weicht er davon ab, sagt es ein Band über den '
    'Kennzahlen; „Summe übernehmen …“ öffnet den Dialog „Anfangssaldo“ mit der Summe im Feld. '
    'Fehlt einem Konto noch der Anfangsstand, nennt das Band es. Ausgaben mit Zielkonto zählen '
    'im Saldo als Ausgabe, bleiben aber auf deinen Konten; was sie im Monat ausmachen, zeigt die '
    'Zeile „Auf eigene Konten“. In der Tabelle „Ist“ nimmt „Kontostand (Prognose)“ bis zum '
    'letzten vergangenen Monat die Summe deiner Konten und rechnet danach mit dem Plan weiter; '
    'die Kennzahl „Kontostand am 31.12.“ nennt die Prognose zum Jahresende. $_prognoseVorKonto '
    'Weicht die Summe '
    'deiner Konten von dem ab, was das Haushaltsbuch erwarten lässt – meist durch Umbuchungen '
    'auf oder von einem Konto, das die App nicht führt –, steht ein geschlossenes Konto '
    'rechnerisch nicht auf null oder weichen deine Konten am Jahresbeginn rechnerisch vom Stand '
    'laut Bank ab, erklärt es ein Band unter der Tabelle; ein Konto, das im Jahr dazukommt, '
    'nennt es dort mit. $_postenInPrognose $_prognoseAufDashboard';

// Ein überfälliger einmaliger Posten steckt nicht in der Summe der Konten, weil er noch nicht
// bezahlt ist; die Prognose rechnet ihn deshalb im laufenden Monat nach.
const _postenInPrognose = 'Einen einmaligen Posten, der im Plan zählt, dessen Tag vorbei ist '
    'und den du noch nicht abgehakt hast, rechnet die Prognose im laufenden Monat mit – eine '
    'Nachzahlung zieht sie ab, ein Guthaben zählt sie dazu. Was schon vor dem Update fällig war, '
    'gilt als erledigt.';

// Die Startseite zeigt dieselbe Prognose; im Januar gibt es noch keinen vergangenen Monat.
const _prognoseAufDashboard = 'Auf dem Dashboard steht die Prognose unter „Bestand und '
    'Schulden“ als „Kontostand 31.12. (Prognose)“ unter dem Planwert, sobald ein Monat des '
    'Planjahres vorbei ist, in dem deine Konten zählen – im Januar des Planjahres also noch '
    'nicht.';

const _kontenImAbschluss = 'Zählt zum 31.12. ein Konto mit seinem Anfangsstand, gilt der '
    'Kontostand in „Jahr abschließen“ für alle Konten: Steht ihre Summe zum 31.12. ganz laut '
    'Bank fest, ist „Laut Auszug“ damit vorbelegt. Sonst bietet – sobald der 31.12. vorbei ist – '
    'ein Band sie mit „Übernehmen“ an und nennt die Konten, die nur rechnerisch darin stehen; '
    'fehlt einem Konto der Anfangsstand, nennt das Band es. Rechnet „Laut Plan“ mit einem '
    'Anfangssaldo, der nicht zur Summe deiner Konten am 01.01. passt, warnt ein Band; '
    '„Anfangssaldo anpassen …“ öffnet den Dialog „Anfangssaldo“. Stammt der Kontostand aus den '
    'Konten, steht im Jahresblatt unter „Kontostand“ „Summe der geführten Konten“. „Aus dem Ist '
    'neu berechnen“ trägt einen fehlenden Kontostand aus den Konten nach, wenn ihre Summe zum '
    '31.12. ganz laut Bank feststeht. $_checkliste';

// Vor dem ersten zählenden Konto gibt es keine Summe; dort zeigt die Prognose den Plan.
const _prognoseVorKonto = 'Für Monate, bevor dein erstes Konto zählt, zeigt die Prognose den '
    'Plan.';

// Die Checkliste vergleicht wie das Band im Jahresplan mit der Summe der Konten – auch wenn
// darin Konten nur rechnerisch stehen.
const _checkliste = 'Nach dem Jahreswechsel gleicht die Checkliste den Anfangssaldo mit der '
    'Summe deiner Konten am 31.12. ab; wo ein Stand laut Bank fehlt, zählt der rechnerische.';

// Was die Kurzanleitung in jedem Haushalt sagt.

const _zielkontoPlanen = 'Ab zwei Konten hat der Dialog einer Ausgabe wie der eines Vertrags '
    'das Feld „Zielkonto (optional)“, sobald es ein offenes Konto der Art „Tagesgeld/Sparkonto“ '
    'gibt. Wählen lässt sich ein solches Konto, wenn es einen Anfangsstand hat; in der Liste der '
    'Ausgaben steht es dann unter der Kategorie. Eine Sparrate mit Zielkonto bleibt Ausgabe in '
    'Saldo, Budget und Sparquote, senkt den geplanten Kontostand aber nicht – in jedem Monat, an '
    'dessen Ende das Zielkonto mit seinem Anfangsstand zählt. Wird es geschlossen, zählt der '
    'Monat des Schließens nur mit, wenn das am Monatsletzten geschah.';

const _gefuehrtesKonto = 'Im Dialog einer Position verknüpfst du sie unter „Geführtes Konto“ '
    'mit einem offenen Konto, das keine Kreditkarte ist – jedes Konto mit höchstens einer '
    'Position. Das Feld steht da, sobald eines der Konten, die noch frei sind, einen '
    'Anfangsstand hat, und immer bei einer Position, die schon verknüpft ist. Ist der Stand laut '
    'Bank '
    'des Kontos neuer als „Stand per“ der Position, steht in der Tabelle „Kontostand neuer“. Im '
    'Dialog bietet ein Band den Stand laut Bank an, auch wenn „Stand“ noch leer ist; „Stand '
    'übernehmen“ trägt Stand und Datum ein. Von selbst schreibt die App den Stand nie in die '
    'Position.';

const _vorlaeufigeWerte = 'Werte, deren Rechtsgrundlage beim Erscheinen der Version noch nicht '
    'beschlossen war, trägt die App als „vorläufig“ ein; ein späteres Update bestätigt oder '
    'berichtigt sie. Danach zeigt die App die Übersicht der Werte einmal von selbst – mit dem, was '
    'jetzt feststeht, berichtigt oder neu ist.';

// Das Thema zur Steuererklärung, Absatz für Absatz, und die Sätze dazu in anderen Themen.

const _erklaerungKarte = 'Das Modul „Steuer“ schätzt grob, was bei der Steuererklärung '
    'herauskommt; maßgeblich ist der Bescheid. Die Karte „Steuererklärung“ zeigt für jedes Jahr, '
    'wie weit du bist: offen, abgegeben, Bescheid da oder keine Erklärung – bei zwei Erklärungen '
    'für jede Person einzeln.';

const _erklaerungArt = 'Unter „Haushalt ändern“ wählst du die Art der Erklärung: verheiratet oder '
    'verpartnert mit einer gemeinsamen Erklärung, verheiratet oder verpartnert mit je einer '
    'eigenen, nicht verheiratet mit je einer eigenen oder nur eine Person. Solange du nichts '
    'wählst, rechnet die App mit einer gemeinsamen Erklärung wie bei Verheirateten. Ist die '
    'Zusammenveranlagung von früher ausgeschaltet, nimmt sie die Art aus deinen Angaben an und '
    'sagt das. Die Wahl der Veranlagung selbst triffst du in der Erklärung; die App sagt nicht, '
    'was günstiger ist.';

const _erklaerungHaelfte = 'Bei zwei Erklärungen rechnet die App jede Person für sich: Tarif, '
    'Pauschbeträge und Grenzen gelten je Person. Gemeinsam erfasste Belege zählen je zur Hälfte, '
    'ebenso Kapitalerträge und einbehaltene Steuer, solange du sie nicht je Person einträgst. Das '
    'ist eine Annahme: Beim Finanzamt zählt, wer die Kosten schuldet und getragen hat. Willst du '
    'es genauer, ordne den Beleg einer Person zu. Ist für eine Person selbst nichts eingetragen, '
    'zählt ihre Erklärung nicht; die App nennt dann, welcher Teil gemeinsamer Belege, '
    'Kapitalerträge und Vorauszahlungen nicht eingerechnet ist. Lebst du allein, zählen gemeinsam '
    'erfasste Belege ganz.';

const _erklaerungAbgabe = 'Mit „Abgabe eintragen“ hält die App die Schätzung dieses Tages fest. '
    'Raten, die dann nicht als bezahlt eingetragen sind, fehlen darin; trägst du sie später ein, '
    'bleibt die festgehaltene Schätzung, wie sie war. Trägst du später den Bescheid ein, '
    'vergleicht sie beides. Gibst du für ein Jahr nichts ab, wähl „Keine Erklärung“.';

const _erklaerungBescheid = 'Vom Bescheid brauchst du nur Datum und Ergebnis, alles andere kannst '
    'du weglassen. Das Ende der Einspruchsfrist schätzt die App aus dem Datum. Maßgeblich ist die '
    'Rechtsbehelfsbelehrung deines Bescheids, und der Einspruch muss an diesem Tag beim Finanzamt '
    'sein. Auch wenn du Einspruch einlegst, musst du eine Nachzahlung zunächst zahlen, außer das '
    'Finanzamt setzt die Zahlung auf Antrag aus. Mit ELSTER-Konto kommt der Bescheid ab 2027 meist '
    'elektronisch: Dann zählt der Tag, an dem er bereitgestellt wurde, auch wenn du ihn später '
    'öffnest. Für Steuerjahre vor 2026 kannst du einen Bescheid nachtragen; „Abgabe eintragen“, '
    '„Keine Erklärung“, Fristen und Termine gibt es dafür nicht.';

const _erklaerungPflicht = 'Ob du abgeben musst, prüft die App nur mit den Angaben, die sie kennt. '
    'Findet sie keinen Grund, kann trotzdem eine Abgabepflicht bestehen, zum Beispiel weil das '
    'Finanzamt dich zur Abgabe auffordert. Gebt ihr als Ehegatten oder Lebenspartner getrennt ab, '
    'nimmt sie vorsichtshalber für beide eine Pflicht an. Die Steuerklasse V, VI oder IV mit '
    'Faktor zählt schon, wenn sie nur einen Monat galt. Betriebsrenten mit Lohnsteuerabzug und '
    'Pensionen unterscheidet die App nicht von anderen Renten. Unter „Frist und Abgabepflicht“ '
    'steht, was sie nicht prüft; dort legst du auch selbst fest, ob die Abgabe Pflicht oder '
    'freiwillig ist – etwa bei einer Betriebsrente, von der Lohnsteuer abgeht. Im Zweifel gilt, '
    'was das Finanzamt schreibt.';

const _erklaerungFrist = 'Fällt eine Frist auf ein Wochenende oder einen bundesweiten Feiertag, '
    'nennt die App den nächsten Werktag. Regionale Feiertage kennt sie nicht; sie können die Frist '
    'noch einen Werktag verschieben. Die längere Frist mit Beratung gilt nur, wenn du die Beratung '
    'wirklich beauftragt hast. Nennt dir das Finanzamt ein anderes Datum, trag es unter „Frist und '
    'Abgabepflicht“ ein; es ersetzt die Frist der App. Eine Verlängerung gilt erst, wenn das '
    'Finanzamt sie bewilligt hat. Bei verspäteter Abgabe kann das Finanzamt einen Zuschlag '
    'festsetzen, bei später Abgabe können Zinsen dazukommen; beides rechnet die App nicht.';

const _erklaerungLohn = 'Fehlt die Lohnsteuerbescheinigung noch, übernimmst du im Lohn-Dialog die '
    'Werte des Vorjahres. Ist sie da, trägst du ihre Werte ein und nimmst das Häkchen „Vorläufig, '
    'bis die Lohnsteuerbescheinigung da ist“ weg; bis dahin steht „vorläufiger Lohn“ an der '
    'Schätzung. Lohnersatz wie Elterngeld oder Krankengeld ist steuerfrei, erhöht aber den '
    'Steuersatz auf das übrige Einkommen. Die Schätzung enthält diesen Effekt nicht; deine '
    'tatsächliche Steuer fällt damit meist höher aus. Auch Kinderfreibeträge und den '
    'Altersentlastungsbetrag rechnet die App nicht.';

const _erklaerungHoechstbetraege = 'Bei zwei Erklärungen rechnet die App §\u00A035a, '
    'Kinderbetreuung und Schulgeld je Person mit höchstens dem halben Höchstbetrag. Auch das ist '
    'eine Annahme. Nicht verheiratete Paare können dem Finanzamt beim Höchstbetrag nach §\u00A035a '
    'gemeinsam eine andere Aufteilung anzeigen; bei Einzug oder Auszug im Laufe des Jahres können '
    'andere Höchstbeträge gelten. Für Ehegatten mit getrennten Erklärungen ist die Hälfte eine '
    'vorsichtige Annahme. Bar bezahlte Rechnungen zählen nicht. §\u00A035a und die Förderung einer '
    'energetischen Sanierung (§\u00A035c) schließen sich für dieselbe Maßnahme aus.';

const _erklaerungNebenkosten = 'Die §\u00A035a-Beträge jeder Abrechnung aus „Zähler & Nebenkosten“ '
    'erscheinen von selbst als Belege: bei einer gemieteten Wohnung in dem Jahr, in dem du die '
    'Abrechnung bekommen hast, beim Hausgeld im Jahr des Beschlusses, beim eigenen Haus im Jahr '
    'des eingetragenen Datums. Ohne diesen Tag zählen sie in keinem Jahr. Hast du eingetragen, was '
    'ihr selbst getragen habt, zählt genau dieser Betrag. Neue Kostenarten beginnen mit 0 % '
    'Arbeitskosten; trag den Anteil aus deiner Abrechnung ein. Bei Miete und Hausgeld wählst du, '
    'ob laufende Leistungen im Jahr der Vorauszahlung oder zusammen mit der Abrechnung zählen; '
    'dieselben Kosten stehen nur in einem Jahr. Einmalige Leistungen rechnet die App bei Mietern '
    'im Jahr des Zugangs. Beim Hausgeld gilt: Einmalige Leistungen zählen im Jahr des Beschlusses. '
    'Das Steuerjahr gilt für alle Beträge einer Abrechnung; ändere es bei Bedarf am einzelnen '
    'Beleg. Festgehalten werden die Beträge je Abrechnung mit „§ 35a für … festhalten“; mit der '
    'Abgabe oder dem Bescheid für dieses Jahr geschieht das von selbst. Fehlt der Tag, heißt der '
    'Knopf „§ 35a festhalten“, und du wählst das Steuerjahr selbst: ein Jahr des '
    'Abrechnungszeitraums oder, sobald es begonnen hat, das Jahr danach. Eine Vorgabe gibt es dann '
    'nicht. Angesetzt wird, was du selbst für einen Haushalt getragen hast, den du dort führst. '
    'Hast du von Miteigentümern Geld zurückbekommen, ist rechtlich offen, ob das den Betrag '
    'mindert. Für eine Wohnung, in der ihr nicht selbst wohnt, hält die App nichts fest. Die '
    'Höchstbeträge gelten einmal je Haushalt für alle selbst genutzten Wohnungen zusammen. Ob das '
    'Finanzamt die Kosten anerkennt, hängt von Nachweis und Einzelfall ab. Festgehaltene Belege '
    'kannst du ändern, einer Person zuordnen oder löschen; ein gelöschter Betrag zählt in keinem '
    'Jahr mehr, und die App legt ihn nicht wieder an. „Festhalten lösen“ löscht die festgehaltenen '
    'Belege; danach zählen wieder die Beträge der Abrechnung.';

const _belegAnlegen = 'Aus einer Ausgabe im Haushaltsbuch oder einer Zahlung auf einen Vertrag '
    'machst du mit „Als Steuerbeleg …“ einen Beleg: Öffne die Buchung oder Zahlung und wähle die '
    'Steuerkategorie. Datum, Betrag und Beschreibung sind schon eingetragen; die Person kommt vom '
    'Inhaber des Kontos. Zählt nur ein Teil, trag nur den Teil ein. Je Buchung oder Zahlung gibt '
    'es einen Beleg. Danach heißt der Knopf „Steuerbeleg öffnen“. Nebenkosten an den Vermieter '
    'erfasst du nicht als Beleg: Ihre §\u00A035a-Beträge kommen aus der Nebenkostenabrechnung.';

const _belegKopie = 'Der Beleg ist eine eigene Kopie: Änderst du die Buchung oder Zahlung, bleibt '
    'er, wie er ist. Löschst du sie, bleibt er ebenfalls und zählt weiter, außer du setzt den '
    'Haken bei „mit löschen“. Ein neuer Beleg bekommt das Datum der Zahlung und zählt für dessen '
    'Jahr. Verbindest du stattdessen einen vorhandenen Beleg, behält er sein Datum und sein '
    'Steuerjahr; passt das nicht zur Zahlung, sagt es die App.';

const _belegListe = 'Unter „Belege“ speicherst du mit „Als CSV speichern“ alle Belege des '
    'Steuerjahres als Datei, zum Beispiel für Excel; „Kopieren“ legt dieselbe Liste in die '
    'Zwischenablage. Ein Filter ändert daran nichts, und gemeinsame Belege stehen mit dem ganzen '
    'Betrag da. Die Datei ist nicht verschlüsselt. Beginnt ein Text mit einem Zeichen wie „=“, '
    'setzt die App einen Apostroph davor, damit das Tabellenprogramm ihn nicht als Formel liest.';

const _erklaerungHaushalt = 'Abgabe, Bescheid oder „Keine Erklärung“ halten die Angaben des Jahres '
    'fest: Art der Erklärung, Kinderzahl, Status und Kirchensteuer. Änderst du sie später in den '
    'Einstellungen oder unter „Haushalt ändern“ mit „Ab jetzt“, bleibt dieses Jahr, wie es war – '
    'auch wenn du die Abgabe zurücknimmst. Ob es eine oder zwei Erklärungen sind, änderst du für '
    'dieses Jahr erst wieder, wenn du den Eintrag in der Karte zurückgenommen hast. Für andere '
    'frühere Jahre fragt die App, welche die bisherigen Angaben behalten sollen. Ob jemand Kinder '
    'hat oder hatte, hält die App nicht je Jahr fest; diese Angabe gilt für alle Jahre. Rente und '
    'Versicherungscheck rechnen immer mit den Angaben von heute.';

const _erklaerungTermine = 'Offene Erklärungen stehen ab dem Steuerjahr 2026 mit ihrer Frist '
    'unter „Termine & Fristen“, sobald sie in die gewählte Vorschau fällt und bis 30 Tage danach. '
    'Nach dem Bescheid kommen „Steuerbescheid … prüfen“ und eine Nachzahlung dazu. Auf Wunsch '
    'übernimmt die App das Ergebnis des Bescheids als einmaligen Posten in den Jahresplan; der '
    'eigene Termin zur Nachzahlung entfällt dann. Ein archiviertes Jahr übernimmt das Ergebnis, '
    'sobald für jede erwartete Erklärung ein Bescheid eingetragen oder „Keine Erklärung“ gewählt '
    'ist. Steht dort schon ein anderes endgültiges Ergebnis, das nicht aus den Bescheiden stammt, '
    'fragt die App vorher, ob sie es ersetzen soll; mit „So lassen“ bleibt es stehen.';

const _fristenDerErklaerung = 'Fristen der Steuererklärung stehen ab dem Steuerjahr 2026 für jedes '
    'Jahr in der Liste, für das noch eine Erklärung offen ist, sobald sie in die gewählte '
    'Vorschau fallen – auch wenn im Modul „Steuer“ ein anderes Jahr gewählt ist. Ihr Häkchen '
    'trägt den Tag als „Abgegeben am“ im Modul „Steuer“ ein. Zurücknehmen lässt sich das, solange '
    'kein Bescheid eingetragen ist. Ohne Haken verschwindet die Frist 30 Tage nach ihrem Datum '
    'aus dieser Liste; im Modul „Steuer“ bleibt die Erklärung offen. Mit dem Bescheid kommt '
    '„Steuerbescheid … prüfen“ dazu, bei einer Nachzahlung auch „Steuernachzahlung …“, solange '
    'kein einmaliger Posten mit passendem Betrag und Tag dafür eingetragen ist. „Steuerbescheid … '
    'prüfen“ verschwindet am Tag nach dem Ende der geschätzten Einspruchsfrist. Die Tage sind '
    'geschätzt: Maßgeblich sind der Bescheid und seine Rechtsbehelfsbelehrung. Berücksichtigt '
    'sind Wochenenden und die bundesweiten Feiertage. Gilt bei dir an diesem Tag ein regionaler '
    'Feiertag, kann die Frist einen Werktag später enden.';

const _sparzulage = 'Die Arbeitnehmersparzulage nennt „Zuschüsse“ nur als Höchstbetrag im Jahr, '
    'zusammen für alle Arbeitnehmer; steht dort „möglich für eine Person“, ist es der Betrag für '
    'diese Person. Es gibt sie auf Antrag beim Finanzamt, ausgezahlt meist erst nach der '
    'Sperrfrist. Der Parameter mit 470 € gilt fürs Bausparen, für Fonds sind es höchstens 400 €. '
    'Vermögenswirksame Leistungen, für die es Sparzulage gibt, zählen bei der Wohnungsbauprämie '
    'nicht mit.';

const _vorlaeufigBis = 'Die Steuer bleibt „vorläufig“, bis im Modul „Steuer“ oder im Jahresblatt '
    'jeder erwartete Bescheid eingetragen ist, die Nebenkosten, bis du im Jahresblatt das '
    'Ergebnis laut Abrechnung einträgst – so lange erinnert das Dashboard daran. Enden mehrere '
    'Abrechnungen im selben Jahr, zählt ihre Summe. Im Jahresblatt schlägt die App sie dir mit '
    'einem Knopf vor; eingetragen wird sie erst, wenn du sie übernimmst und speicherst.';

const _erklaerung = [
  _erklaerungKarte,
  _erklaerungArt,
  _erklaerungHaelfte,
  _erklaerungAbgabe,
  _erklaerungBescheid,
  _erklaerungPflicht,
  _erklaerungFrist,
  _erklaerungLohn,
  _erklaerungHoechstbetraege,
  _erklaerungNebenkosten,
  _belegAnlegen,
  _belegKopie,
  _belegListe,
  _erklaerungHaushalt,
  _erklaerungTermine,
];

// Die Themen zu Vorauszahlungen und Zuschüssen, Absatz für Absatz, und was die übrigen
// Themen dazu sagen.

const _belegInZahlung = 'Bei einer Vertragszahlung legst du dort mit „Als Steuerbeleg …“ auch '
    'einen Beleg für die Steuer an.';

const _buchungenAlsListe = '„Als CSV speichern“ und „Kopieren“ nehmen genau die Buchungen, die du '
    'gerade siehst – mit Zeitraum, Typ, Konto und Suche. Zahlungen auf Verträge und Kredite sind '
    'nicht dabei. Die Datei ist zum Ansehen und Rechnen gedacht, nicht zum Einlesen über den '
    'Kontoimport: Dort können Buchungen doppelt entstehen. „Steuerbeleg“ unter einer Buchung '
    'heißt, dass es dazu einen Beleg im Modul Steuer gibt.';

const _termineVorauszahlungen = 'Offene Vorauszahlungen ans Finanzamt stehen als '
    '„Steuervorauszahlung …“ in der Liste, auch für frühere Steuerjahre. Ihr Häkchen trägt den Tag '
    'der Zahlung an der Rate im Modul „Steuer“ ein; unter „Erledigt“ findest du bezahlte Raten '
    'wieder. Ist der Rate eine Ausgabe zugeordnet, ersetzt sie den nächstgelegenen Termin „Ausgabe '
    'fällig“ – auch wenn er an einem anderen Tag liegt. Zahltage ohne passende Rate bleiben '
    'stehen. Ohne Haken verschwindet die Rate 30 Tage nach ihrem Datum aus dieser Liste; im Modul '
    '„Steuer“ bleibt sie offen.';

const _termineBewilligungen = 'Vor dem Ende einer bewilligten Leistung steht hier „Weiterantrag '
    '…“: beim Wohngeld und beim Grundsicherungsgeld für den Ersten des Monats vor dem Ablaufmonat, '
    'beim Kinderzuschlag für den Ersten des Ablaufmonats. Danach rückt der Termin auf das Ende der '
    'Bewilligung und zuletzt auf den spätesten Tag für einen Anschluss ohne Lücke, den letzten Tag '
    'des Folgemonats. Er kann dadurch für einige Wochen weniger dringend wirken. Windows erinnert '
    'immer nur an den Tag, der gerade in der Liste steht; den nächsten merkt die App erst vor, '
    'wenn sie danach wieder läuft. Ein Haken gilt für alle diese Tage. Änderst du später '
    '„Bewilligt bis“, steht der Termin wieder offen da. Bei der Grundsicherung im Alter oder bei '
    'Erwerbsminderung nennt der Termin keinen Antrag, sondern das Klären mit dem Sozialamt, und '
    'hat keinen spätesten Tag. Beim Wohngeld rät das Bundesbauministerium zu etwa zwei Monaten '
    'Vorlauf, bei den übrigen Leistungen ist er ein Vorschlag der App; maßgeblich sind Bescheid '
    'und Behörde. Wurde eine andere Leistung abgelehnt, kann Wohngeld ausnahmsweise auch '
    'rückwirkend möglich sein. Endet die verknüpfte Einnahme am selben Tag, entfällt „Einnahme '
    'endet“. Ist ein Folgebescheid eingetragen, steht „Einnahme endet“ wieder da, damit du die '
    'Einnahme anpassen kannst.';

const _termineNebenkosten = 'Zu den Nebenkosten stehen hier bei einer gemieteten Wohnung '
    '„Nebenkostenabrechnung … muss zugehen bis“ und nach dem Zugang die Einwendungsfrist, bei '
    'einer Eigentumswohnung „Beschluss zur Jahresabrechnung prüfen“. Der erste Termin erscheint '
    'auch für einen Zeitraum, zu dem du noch keine Abrechnung angelegt hast, und bleibt '
    'überfällig stehen, bis du Zugang, Ergebnis oder Kosten einträgst oder ihn abhakst; für einen '
    'Zeitraum ohne Abrechnung längstens zwölf Monate. Alle drei haben ein Häkchen. Hakst du die '
    'Einwendungsfrist oder „Beschluss zur Jahresabrechnung prüfen“ ab, ist damit auch die Prüfung '
    'an der Abrechnung abgeschlossen; nimmst du den Haken zurück, ist sie wieder offen. '
    '„Abrechnungsjahr endet: …“ nennt den letzten Tag im Abrechnungsjahr eines Zählers. Danach '
    'steht „Jahresrechnung erwartet: …“ da, bei Strom und Gas mit dem Tag 42 Tage nach dem Ende: '
    'Bis zu diesem Tag soll dir der Versorger die Rechnung zur Verfügung stellen. Bei den übrigen '
    'Zählern sind es 90 Tage: Das ist eine Erinnerung der App, keine gesetzliche Frist. Diese '
    'beiden haben kein Häkchen; hältst du die Jahresabrechnung fest, erledigt sich die erwartete '
    'Rechnung, sonst verlässt sie die Liste 30 Tage nach ihrem Tag. Die Fristen sind rechnerisch '
    'ermittelt, ohne Gewähr. Fällt der letzte Tag für Zugang oder Einwendungen auf ein Wochenende '
    'oder einen Feiertag, nennt der Termin den nächsten Werktag dazu; regionale Feiertage kennt '
    'die App nicht.';

const _pflegebeitrag = 'Auf die gesetzliche Rente zahlst du einen Pflegebeitrag, ohne Kinder mit '
    'einem Zuschlag. Unter „Einstellungen › Personen“ gibst du je Person mit „Hat oder hatte '
    'Kinder“ an, ob der Zuschlag entfällt; die Angabe gilt für alle Jahre. Auch erwachsene oder '
    'verstorbene Kinder zählen. Bei Adoptiv- und Stiefkindern gibt es Ausnahmen, wenn das Kind bei '
    'Adoption oder Heirat schon erwachsen war. Ohne Angabe richtet sich die App nach den Kindern '
    'im Haushalt: Ist eines eingetragen, rechnet sie ohne Zuschlag, sonst mit. Wer vor dem '
    '01.01.1940 geboren ist, zahlt ihn nie. Der Zuschlag beginnt erst nach dem 23. Geburtstag, und '
    'mit zwei oder mehr Kindern unter 25 Jahren ist der Beitrag etwas niedriger; beides rechnet '
    'die App nicht. Der Pflegekasse muss bekannt sein, dass du Kinder hast oder hattest. Das alles '
    'gilt nur für gesetzlich Pflegeversicherte. Hat die App bisher den Zuschlag gerechnet, sinkt '
    'mit „Ja“ der Pflegebeitrag auf die Rente. Weil er abziehbar ist, kann die geschätzte Steuer '
    'dadurch etwas steigen, auch für frühere Jahre. Eine mit der Abgabe festgehaltene Schätzung '
    'bleibt, wie sie ist. Über die Nettorente wirkt die Angabe auch auf die Grundsicherung im '
    'Alter in „Zuschüsse“.';

const _vzEintragen = 'Hat das Finanzamt Vorauszahlungen festgesetzt, trägst du sie in der Karte '
    '„Vorauszahlungen ans Finanzamt“ ein. Übernimm Beträge und Termine aus deinem Bescheid; üblich '
    'sind der 10. März, Juni, September und Dezember. Für die Kirchensteuer gelten Landesregeln. '
    'Fällt ein Termin auf ein Wochenende oder einen bundesweiten Feiertag, nennt die App den '
    'nächsten Werktag. Bei einer Überweisung zählt der Tag, an dem das Geld beim Finanzamt '
    'gutgeschrieben wird.';

const _vzAnrechnung = 'Noch nicht gezahlte Raten sind bis zum Ende des Steuerjahres in der '
    'Schätzung als geplant enthalten; danach zählen nur Raten, die du als bezahlt eingetragen '
    'hast. Angerechnet wird am Ende nur, was du wirklich gezahlt hast. Die Kirchensteuer einer '
    'Rate zählt als Sonderausgabe in dem Jahr, in dem du sie zahlst: Eine im Januar gezahlte Rate '
    'vom Dezember zählt im neuen Jahr. Noch offene Kirchensteuer des laufenden Jahres rechnet die '
    'App schon ein; das ist eine Annahme. Bekommst du Kirchensteuer zurück, mindert das den Abzug '
    'in dem Jahr, in dem das Geld kommt; das rechnet die App nicht.';

const _vzZweiErklaerungen = 'Gebt ihr zwei Erklärungen ab, zählt eine eigene Rate bei der Person, '
    'für die sie eingetragen ist. Gemeinsame Raten teilt die App vereinfacht auf: zuerst bis zur '
    'geschätzten Steuer, die für jede Person noch offen ist, den Rest je zur Hälfte. War dem '
    'Finanzamt bei der Zahlung schon bekannt, dass ihr dauernd getrennt lebt, zählt die Zahlung '
    'allein für die Person, die gezahlt hat. Hat eine Person nur eine eigene Rate, zählt ihre '
    'Erklärung mit: Die App wartet dann auch auf ihren Bescheid.';

const _vzJahresplan = 'Im Jahresplan zählt weiter nur die Ausgabe, mit der du die Vorauszahlungen '
    'planst. Ordnest du sie den Raten zu, erinnert die App nicht doppelt. Ein einmaliger Posten '
    'lässt sich nicht zuordnen. Löschst du die Ausgabe, bleiben die Raten stehen. Eine Buchung im '
    'Haushaltsbuch hakt die Rate nicht ab.';

const _vzAnpassen = 'Ändern sich deine Einkünfte, kannst du beim Finanzamt beantragen, die '
    'Vorauszahlungen anzupassen; das geht bis zum Ablauf des 15. Monats nach dem Steuerjahr. Ob '
    'und wie es sie ändert, entscheidet das Finanzamt.';

const _vorauszahlungen = [
  _vzEintragen,
  _vzAnrechnung,
  _vzZweiErklaerungen,
  _vzJahresplan,
  _vzAnpassen,
];

const _zuBescheid = 'Unter „Zuschüsse › Check“ trägst du in „Bewilligte Leistungen“ Anträge und '
    'Bescheide zu Wohngeld, Kinderzuschlag, Grundsicherungsgeld und Grundsicherung im Alter oder '
    'bei Erwerbsminderung ein. Übernimm Beginn, Ende und Betrag aus dem Bescheid; die App rechnet '
    'ihn nicht nach und errechnet kein Ende. Ist nur der Antrag gestellt, reicht das Antragsdatum; '
    'kommt der Bescheid, trägst du ihn mit „Bearbeiten“ in denselben Eintrag ein. Wurde abgelehnt, '
    'lässt du den Zeitraum leer und schreibst es in die Notiz. Für wen ein Bescheid gilt, steht '
    'ebenfalls in der Notiz.';

const _zuFolgebescheid = 'Einen neuen Bescheid, der direkt anschließt, trägst du mit '
    '„Folgebescheid eintragen“ ein; die Erinnerung zum vorigen entfällt dann. Ändert ein Bescheid '
    'den Betrag mitten im Zeitraum, lass den alten Eintrag am Tag davor enden und trag den neuen '
    'als Folgebescheid ein – sonst zählt die App beide Beträge zusammen. Gilt der neue Betrag für '
    'den ganzen Zeitraum, änderst du den vorhandenen Eintrag. Verknüpfst du die Einnahme aus dem '
    'Jahresplan, sagt die Karte, wenn Betrag oder Zeitraum nicht zum Bescheid passen; die Einnahme '
    'änderst du selbst. Anträge, zu denen der Bescheid eingetragen ist oder die älter als zwölf '
    'Monate sind, und länger abgelaufene Bewilligungen stehen hinter „Frühere anzeigen“.';

const _zuWohngeld = 'Wohngeld rechnet die App ab dem Planjahr 2027 nach den neuen Regeln: Vom Lohn '
    'geht nur noch der Pauschbetrag ab, auch wenn deine Werbungskosten höher sind, und das '
    'Wohngeld ist nie höher als Miete und Entlastungen zusammen; die App begrenzt zuerst und '
    'rundet dann. Gerechnet wird mit dem Pauschbetrag, der heute gilt. Für 2027 ist ein höherer '
    'geplant, aber noch nicht beschlossen; ihn benutzt nur die Steuerschätzung, wenn deine '
    'Werbungskosten nicht höher sind. Ändert er dein Wohngeld, steht im Bereich „Wohngeld“ '
    'zusätzlich, wie viel es damit wäre – als „vorläufig“ gekennzeichnet. In Check-Liste, '
    'Kennzahlen und Startseite zählt dieser Betrag nicht. Wird das Gesetz beschlossen, rechnet die '
    'App nach einer Aktualisierung der Werte auch hier damit. Lohn aus einem Minijob zählt ohne '
    'Abzug. Bei mehr als zwölf Personen im Haushalt weicht die Schätzung vom Gesetz ab. '
    'Verbindlich rechnet nur die Wohngeldbehörde.';

const _zuMietenstufe = 'Die Mietenstufen wurden zum 01.01.2027 neu festgelegt. Bitte prüfe die '
    'Stufe deiner Gemeinde. „Stimmt so“ blendet den Hinweis für immer aus, ebenso das Speichern '
    'unter „Wohnung ändern“, wenn kein Freibetrag für schwerbehinderte Haushaltsmitglieder '
    'eingetragen ist. Die Stufe gilt in der App für alle Jahre – auch wenn du auf 2026 '
    'zurückstellst.';

const _zuCheckliste = 'Ist eine Leistung bewilligt, zeigt die Check-Liste den Betrag aus deinem '
    'Bescheid statt der Schätzung und zählt ihn nicht als zusätzlich möglich. Ist der Bescheid '
    'abgelaufen, endet er vor dem Planjahr oder fehlt der Zeitraum, gilt die Schätzung. Ein '
    'Bescheid von vor 2027 gilt grundsätzlich weiter. Bei Änderungen im laufenden Zeitraum können '
    'schon die neuen Regeln gelten.';

const _zuAusschluss = 'Wohngeld und Grundsicherung schließen sich in der Regel aus. Läuft eine der '
    'beiden, zählt die App die andere nicht; sind beide nur möglich, zählt sie den höheren Betrag. '
    'Vermögen prüft sie nicht: Ab 2027 entfällt Wohngeld meist bei mehr als 60.000\u00A0€ für die '
    'erste und 30.000\u00A0€ für jede weitere Person, höchstens 120.000\u00A0€. Wohngeld und '
    'Kinderzuschlag gibt es nebeneinander. Voraussetzung für den Kinderzuschlag ist grundsätzlich, '
    'dass die Familie damit und mit Wohngeld ohne Grundsicherungsgeld (früher Bürgergeld) '
    'auskommt. Das prüft die App nicht; nutze den KiZ-Lotsen. Maßgeblich ist dein '
    'Durchschnittseinkommen der sechs Monate vorher, die App rechnet mit dem aktuellen.';

const _zuKindergeld = 'Kindergeld gilt als erfasst, wenn am Stichtag eine Einnahme der Kategorie '
    '„Kindergeld & Zuschüsse“ läuft, in deren Bezeichnung „Kindergeld“ steht. Die App erkennt das '
    'nur an deinen Einträgen, nicht am Bescheid der Familienkasse. Kindergeld wird höchstens sechs '
    'Monate rückwirkend gezahlt. Bei Neugeborenen kann der Antrag ab 2027 entfallen; frage im '
    'Zweifel bei der Familienkasse nach. Für 2027 rechnet die App mit den geplanten 267\u00A0€. '
    'Beschlossen ist das nicht; zunächst werden 259\u00A0€ gezahlt.';

const _zuRiester = 'Bei Riester zeigt die App Höchstbeträge. Bei Verträgen von vor 2027 gibt es '
    'die volle Zulage nur mit 4\u00A0% Eigenbeitrag (abzüglich Zulagen); für Kinder, die vor 2008 '
    'geboren sind, gibt es 185\u00A0€ statt 300\u00A0€. Bei Verträgen ab 2027 hängt die Höhe von '
    'deinem Eigenbeitrag ab, mindestens 120\u00A0€ im Jahr. Für Ehegatten ohne eigenen Anspruch '
    'und bei mehr als zwei neuen Verträgen gelten Sonderregeln. Ein neuer Vertrag ab 2027 stellt '
    'auch bestehende Riester-Verträge auf die neue Förderung um. Die Erklärung zum Wechsel ist '
    'unwiderruflich. Ob du einen älteren Vertrag hast, erkennt die App an deinen Steuerbelegen '
    '„Riester-Beiträge“ aus den Jahren vor 2027.';

const _zuschuesse = [
  _zuBescheid,
  _zuFolgebescheid,
  _zuWohngeld,
  _zuMietenstufe,
  _zuCheckliste,
  _zuAusschluss,
  _zuKindergeld,
  _zuRiester,
];

const _woZuordnung = 'Unter „Zähler & Nebenkosten“ gehört jeder Zähler, jeder Vorrat und jede '
    'Abrechnung zu einer Wohnung oder einem Haus. Die erste Wohnung legt die App selbst an; nach '
    'dem Update gehören deine Zähler und deine Abrechnung zu ihr. Solange es bei einer bleibt, '
    'siehst du davon nur eine Zeile im Bereich „Nebenkosten“: Mit „Ändern“ – solange Wohnfläche '
    'und Personen fehlen, heißt es „Angaben ergänzen“ – trägst du Name, Wohnfläche, Personen und '
    'Einzug ein; über „Weitere Wohnung oder Haus“ im Menü daneben kommt eine zweite dazu. Ab zwei '
    'wählst du oben „Alle“ oder eine Wohnung, und die App merkt sich die Wahl; „Verwalten …“ '
    'zeigt auch die beendeten. Eine Wohnung, zu der noch Zähler, Vorräte oder Abrechnungen '
    'gehören, lässt sich nicht löschen, aber beenden: Nach einem Auszug oder Verkauf wählst du '
    '„Beenden …“ und den letzten Tag. Alles Eingetragene bleibt, und du kannst sie wieder öffnen. '
    'Zähler und Vorräte, die du dabei mit abgeschlossen hast, öffnest du dann einzeln.';

const _woNutzung = '„Nutzung“ sagt, ob ihr mietet oder ob euch die Wohnung gehört: „Gemietet“, '
    '„Eigenes Haus“ oder „Eigentumswohnung“. Eine gemietete Eigentumswohnung ist „Gemietet“. '
    'Danach richten sich Felder, Fristen und Hinweise einer Abrechnung. Änderst du die Angaben '
    'der Wohnung, bleiben vorhandene Abrechnungen, wie sie sind; nur für die jüngste fragt die '
    'App, ob sie das übernehmen soll. „Hier wohnen wir hauptsächlich“ gilt für höchstens eine '
    'Wohnung; beendest du sie, wählt die App keine andere von selbst. Wohngeld knüpft an deinen '
    'Lebensmittelpunkt an, das Melderecht an die vorwiegend benutzte Wohnung. Die Angaben hier '
    'sind nur Bezeichnungen in der App und ändern weder Meldung noch Bescheid.';

const _woAnteil = 'Gehört euch nur ein Teil, trägst du euren Anteil als Bruch ein, etwa 1 von 2. '
    'Gerechnet wird mit eurem Anteil, und zwar nur im Verhältnis unter euch Eigentümern. Habt ihr '
    'etwas anderes vereinbart, trag die vereinbarte Quote ein. Bei Zählern wirkt der Anteil nur '
    'mit dem Schalter „Mit unserem Anteil rechnen“. Miteigentumsanteile sind etwas anderes: Nach '
    'ihnen werden die Kosten im Haus verteilt, etwa 87 von 1.000. Ohne andere Regelung gelten die '
    'Miteigentumsanteile laut Grundbuch; Teilungserklärung oder Beschluss können etwas anderes '
    'bestimmen. Für §\u00A035a rechnet die App zunächst mit beidem, bis du einträgst, was ihr '
    'selbst bezahlt habt; dann zählt genau dieser Betrag.';

const _woAbrechnung = 'Mit „Neue Abrechnung“ legst du für jeden Zeitraum eine eigene an; die '
    'früheren bleiben stehen. Vorgeschlagen werden die zwölf Monate nach der letzten derselben '
    'Art. Kostenarten übernimmt die App auf Wunsch von der letzten, die Kosten trägst du neu ein. '
    'Der Zeitraum umfasst in der Regel höchstens zwölf Monate. Eine einmalige Verlängerung zur '
    'Umstellung kann vereinbart sein. Rechnet dein Vermieter alles zusammen ab, zählt dieser '
    'Zeitraum auch für die Heizkosten. Bekommst du zwei getrennte Abrechnungen, leg sie einzeln '
    'an. Eine Abrechnung zählt in dem Jahr, in dem ihr Zeitraum endet; Startseite und '
    'Jahresabschluss nennen die Summe. Trägst du an einer vorhandenen andere Tage ein, fragt die '
    'App, ob das eine weitere ist oder ob du nur die Tage änderst.';

const _woNachtragen = 'Ältere Abrechnungen trägst du ebenso nach. Wähle „keine – nur das '
    'Ergebnis“, wenn dir Zeitraum, Vorauszahlungen und der Betrag aus dem Schreiben genügen. '
    'Findet die App Steuerbelege aus diesem Zeitraum, fragt sie, ob sie dazugehören; so zählt '
    'nichts doppelt. „Alle anzeigen“ listet die Abrechnungen nach Jahren. Löschst du eine, '
    'entscheidet in der Rückfrage der Haken zum Mitlöschen über ihre festgehaltenen Steuerbelege: '
    'Ohne ihn bleiben sie und zählen weiter. Zählten dieselben Beträge sonst doppelt, etwa neben '
    'einer berichtigten Abrechnung, ist er schon gesetzt.';

const _woErgebnis = '„Laut Abrechnung“ ist der Betrag aus dem Schreiben, „Nachgerechnet“ das, was '
    'die App aus den Kostenarten und deinen Angaben rechnet. Ist beides da, zählt der Betrag laut '
    'Abrechnung, und der Unterschied steht daneben. Ein Unterschied sagt nicht, wer sich '
    'verrechnet hat. „Ohne Herausrechnen“ zeigt das nachgerechnete Ergebnis mit allen '
    'Kostenarten. „Laut Abrechnung angerechnet“ füllst du nur aus, wenn die Abrechnung andere '
    'Vorauszahlungen nennt als vereinbart. Einen Rückstand bei den Vorauszahlungen zeigt die App '
    'getrennt; im Ergebnis steckt er nicht.';

const _woFristen = 'Bei einer gemieteten Wohnung rechnet die App zwei Fristen. Zwölf Monate nach '
    'dem Ende des Zeitraums liegt der letzte Tag für den Zugang: Bis zu diesem Tag muss dir die '
    'Abrechnung nach dem Gesetz zugegangen sein. Ob sie rechtzeitig war, hängt vom tatsächlichen '
    'Zugang ab, nicht vom Datum im Briefkopf. Zwölf Monate nach dem Zugang liegt der letzte Tag '
    'für Einwendungen: Bis zu diesem vorsichtig gerechneten Tag müssen Einwendungen beim '
    'Vermieter sein. Ausnahmen gibt es etwa bei formellen Mängeln oder wenn du eine Verspätung '
    'nicht zu vertreten hast. Beide Tage sind rechnerisch ermittelt, ohne Gewähr. Auf der Karte '
    '„Prüfung“ hältst du eine Einwendung fest und schließt die Prüfung mit „Prüfung abschließen '
    '…“ ab; das ändert keine Frist, erledigt aber den Termin. „Wieder öffnen“ holt ihn zurück. Du '
    'kannst die Belege zur Abrechnung einsehen; der Vermieter darf sie auch elektronisch '
    'bereitstellen.';

const _woHausgeld = 'Beim Hausgeld rechnet die App Kostenanteil und Beitrag zur '
    'Erhaltungsrücklage gegen die beschlossenen Vorschüsse; heraus kommt ein Nachschuss oder eine '
    'Überdeckung. Maßgeblich ist der Beschluss der Eigentümerversammlung, nicht die Abrechnung '
    'allein. Rückständige Vorschüsse trägst du getrennt ein. Bis der Beschluss eingetragen ist, '
    'steht das Ergebnis als „vorläufig“ da. Den Zahlungstermin legen die Eigentümer im Beschluss '
    'fest. Steht dort kein Datum, trag den Termin ein, den die Verwaltung nennt. Ab dem Beschluss '
    'nennt die App den letzten Tag für eine Klage und für die Begründung, rechnerisch ermittelt, '
    'ohne Gewähr; gemeint ist der Eingang bei Gericht. Ob eine Klage die Frist wahrt, beurteilt '
    'die App nicht. Das Gesetz nennt keinen letzten Tag für die Jahresabrechnung.';

const _woPauschale = 'Zahlst du eine Pauschale, wähle das an der Wohnung. Bei einer Pauschale '
    'gibt es keine jährliche Abrechnung. Eine Erhöhung setzt eine Vereinbarung im Mietvertrag und '
    'eine begründete Erklärung in Textform voraus. Abrechnungen aus der Zeit davor behalten ihre '
    'Fristen.';

const _woBerichtigung = 'Bekommst du eine berichtigte Abrechnung, setz in „Neue Abrechnung“ den '
    'Haken bei „Berichtigt eine vorhandene Abrechnung“. Sie übernimmt Zeitraum, Vorauszahlungen '
    'und Kosten; danach zählt nur noch sie, die ursprüngliche bleibt lesbar. Die Fristen der '
    'ursprünglichen bleiben daneben stehen. Sind deren §\u00A035a-Beträge schon festgehalten, '
    'tauschst du sie mit „Ersetzen …“ aus.';

const _woUmzug = 'Bist du im Zeitraum ein- oder ausgezogen, trägst du in den Eckdaten unter '
    '„Genutzt von“ und „Genutzt bis“ deine Tage ein, und die App teilt die Kosten nach Tagen oder '
    'nach Monaten. Kosten nach Verbrauch und mit eigenem Schlüssel zählen voll, solange du an der '
    'Kostenart nichts anderes wählst; beim eigenen Haus wird dann alles aufgeteilt. Die Aufteilung '
    'ist ein Rechenanhalt der App. Nennt die Abrechnung einen Betrag, geht er vor. Bei Ein- oder '
    'Auszug werden Verbrauchskosten nach der Zwischenablesung und Grundkosten nach Gradtagszahlen '
    'oder Zeit verteilt. Dein Vertrag kann etwas anderes vorsehen.';

const _woKatalog = 'Bei einer gemieteten Wohnung folgt die Liste der Kostenarten der '
    'Betriebskostenverordnung. Eine Kostenart trägst du nur, wenn sie vereinbart ist, sonstige '
    'Betriebskosten nur bei Vereinbarung der einzelnen Art. Grundgebühren für den Kabelanschluss '
    'stehen für Zeiten ab dem 1. Juli 2024 nicht mehr im Katalog. Betriebsstrom und eigene '
    'Verträge sind davon nicht erfasst. „Herausgerechnet“ heißt: Diese Position zählt beim '
    'Nachrechnen nicht mit. Was in der Tabelle neben einer Kostenart steht, ist ein Hinweis zum '
    'Nachsehen, kein Urteil über die Abrechnung.';

const _wohnungen = [
  _woZuordnung,
  _woNutzung,
  _woAnteil,
  _woAbrechnung,
  _woNachtragen,
  _woErgebnis,
  _woFristen,
  _woHausgeld,
  _woPauschale,
  _woBerichtigung,
  _woUmzug,
  _woKatalog,
];

const _zaAbrechnung = 'Unter „Abrechnungen“ hältst du die Jahresabrechnung fest – das stellt den '
    'Zähler auf das nächste Abrechnungsjahr um. Nach dem Ende des Abrechnungsjahres steht am '
    'Zähler „Rechnung erwartet“, später „Abrechnung fehlt“; „Jahr abrechnen …“ führt dich dann '
    'durch alle Zähler, denen sie fehlt. Beim Abschlag trägst du unter „Zahlungen im Jahr“ ein, '
    'wie viele es sind, etwa 11, oder wählst „Ohne Abschlag“. Darunter steht „Anhalt für den '
    'Abschlag“, ein Anhalt aus deinem letzten Verbrauch und deinen Preisen. Den Abschlag legt der '
    'Versorger fest. Der Anhalt wird auf 5\u00A0€ aufgerundet. Umfasst die letzte Abrechnung '
    'weniger als 350 oder mehr als 380 Tage, nimmt er die Hochrechnung; bei Wasser und den übrigen '
    'Medien ist dieser Rechenweg eine Annahme der App. Für 2027 gilt ein niedrigerer '
    'Stromsteuersatz, befristet auf dieses Jahr. Andere Preisbestandteile können sich gleichzeitig '
    'ändern, deshalb trägst du den neuen Arbeitspreis selbst ein.';

const _zaTausch = 'Wird ein Zähler getauscht, trägst du an diesem Tag eine Ablesung mit beiden '
    'Ständen ein: dem letzten des alten und dem ersten des neuen Zählers. Fällt der Tausch auf '
    'den letzten Tag des Abrechnungsjahres, beginnt das neue Jahr mit dem Stand des neuen '
    'Zählers. An einer Ablesung kannst du festhalten, ob du selbst abgelesen hast, der Stand vom '
    'Versorger kommt oder geschätzt ist; an den Zahlen ändert das nichts. Beim Zähler stellst du '
    'mit „Ablesen alle … Tage“ auch ein, wie oft du ablesen willst, oder mit „nicht erinnern“, '
    'dass kein Ablesetermin kommt; ohne eigene Angabe gilt „Ableseintervall“ aus den '
    'Einstellungen. Ein hier eingetragener Stand ersetzt nicht die Meldung an den Versorger. Ohne '
    'Zählerstand zum Stichtag verteilt oder schätzt die App den Verbrauch rechnerisch; dein '
    'Versorger kann andere Erfahrungswerte verwenden. Brauchst du einen Zähler oder Vorrat nicht '
    'mehr, etwa nach einem Umzug, wähle „Abschließen …“: Er zählt danach nicht mehr mit und hat '
    'keine Termine, alles Erfasste bleibt lesbar, und mit „Wieder öffnen“ läuft er weiter. Fehlt '
    'an einem abgeschlossenen Zähler noch der letzte Stand oder die Schlussabrechnung, trägst du '
    'sie dort nach. Bei einem neuen Anbieter genügt ein neuer Preisstand.';

/// Gibt dem einzigen Konto einer neuen Datenbank einen Anfangsstand.
Future<void> _mitAnfangsstand(AppDatenbank db) => db.update(db.konten).write(KontenCompanion(
      anfangsstand: const Value(1000),
      anfangsstandAm: Value(DateTime.utc(2026, 1, 1)),
    ));

void main() {
  testWidgets('die Hilfe steht unter den Einstellungen in der Seitenleiste', (tester) async {
    await starteApp(tester);
    expect(Modul.values.last, Modul.hilfe);
    expect(
      tester.getTopLeft(_navEintrag('Hilfe')).dy,
      greaterThan(tester.getTopLeft(_navEintrag('Einstellungen')).dy),
    );
    await _oeffneHilfe(tester);
    expect(_modul(tester), Modul.hilfe);
    expect(find.text('$appName $appVersion'), findsOneWidget);
    expect(find.text('Kurzanleitung'), findsOneWidget);
    expect(find.text('Über die App'), findsOneWidget);
    expect(find.text('Deine Daten'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('F1 öffnet die Hilfe – außer über einem Dialog', (tester) async {
    await starteApp(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(_modul(tester), Modul.hilfe);

    await _tippe(tester, _navEintrag('Einstellungen'));
    await _tippe(tester, find.text('Planjahr'));
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));
    expect(_modul(tester), Modul.einstellungen);
    await beendeApp(tester);
  });

  group('Version & Updates', () {
    testWidgets('ohne Suche steht da, dass noch nicht geprüft wurde', (tester) async {
      final dienst = TestAktualisierung();
      await starteApp(tester, aktualisierung: dienst);
      await _oeffneHilfe(tester);
      expect(dienst.suchen, 0);
      expect(_chip(tester), 'Noch nicht geprüft');
      expect(find.text('Noch nicht nach Updates gesucht'), findsOneWidget);
      expect(find.text('Jetzt aktualisieren'), findsNothing);
      expect(find.byKey(const ValueKey('hinweispunkt')), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Suche von Hand meldet die aktuelle Version', (tester) async {
      final dienst = TestAktualisierung(
        angebot: Veroeffentlichung.ausGithub(githubAntwort(tag: 'v$appVersion')),
      );
      await starteApp(tester, aktualisierung: dienst);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(dienst.suchen, 1);
      expect(_chip(tester), 'Aktuell');
      expect(find.text('Zuletzt geprüft am 03.12.2026 um 08:00 Uhr'), findsOneWidget);
      expect(find.text('Jetzt aktualisieren'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine neue Version zeigt sich mit Hinweisen und Punkt', (tester) async {
      final system = _System();
      await starteApp(
        tester,
        aktualisierung: TestAktualisierung(angebot: _neu()),
        ueberschreiben: [...system.anbieter, _laufend],
      );
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));

      expect(_chip(tester), 'Update verfügbar');
      expect(find.text('Version 1.1.0 ist da – veröffentlicht am 12.01.2027'), findsOneWidget);
      expect(find.text('Was ist neu in 1.1.0'), findsOneWidget);
      expect(find.textContaining('• Zahlungen lassen sich ändern und löschen'), findsOneWidget);
      expect(find.byKey(const ValueKey('hinweispunkt')), findsOneWidget);

      await _tippe(tester, find.text('Im Browser ansehen'));
      expect(system.adressen, ['https://github.com/pabsmk/finanzplanung/releases/tag/v1.1.0']);
      await beendeApp(tester);
    });

    testWidgets('ohne Installationsprogramm bleibt nur der Weg in den Browser', (tester) async {
      await starteApp(
        tester,
        aktualisierung: TestAktualisierung(angebot: _neu(mitInstaller: false)),
        ueberschreiben: [_laufend],
      );
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(_chip(tester), 'Update verfügbar');
      expect(find.text('Jetzt aktualisieren'), findsNothing);
      expect(find.text('Im Browser ansehen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine gescheiterte Suche sagt warum', (tester) async {
      final dienst = TestAktualisierung(
        fehler: const Aktualisierungsfehler('GitHub ist nicht erreichbar. Bitte prüfe die '
            'Internetverbindung.'),
      );
      await starteApp(tester, aktualisierung: dienst);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(_chip(tester), 'Suche gescheitert');
      expect(find.textContaining('GitHub ist nicht erreichbar'), findsOneWidget);

      dienst.fehler = null;
      await _tippe(tester, find.text('Nach Updates suchen'));
      expect(_chip(tester), 'Aktuell');
      expect(find.textContaining('GitHub ist nicht erreichbar'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('der Schalter für die Suche beim Start wird gemerkt', (tester) async {
      final ablage = Speicherablage(const Updatemerker(automatisch: false));
      await starteApp(tester, updateablage: ablage);
      await _oeffneHilfe(tester);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await _tippe(tester, find.byType(Switch));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(ablage.merker.automatisch, isTrue);
      await beendeApp(tester);
    });

    testWidgets('beim Start gefunden: Hinweis mit Sprung in die Hilfe', (tester) async {
      final dienst = TestAktualisierung(angebot: _neu());
      await starteApp(
        tester,
        aktualisierung: dienst,
        updateablage: Speicherablage(),
        ueberschreiben: [_laufend],
      );
      expect(dienst.suchen, 1);
      expect(_modul(tester), Modul.dashboard);
      expect(find.text('Version 1.1.0 der App ist verfügbar.'), findsOneWidget);
      expect(find.byKey(const ValueKey('hinweispunkt')), findsOneWidget);

      await tester.tap(find.text('Anzeigen'));
      await tester.pumpAndSettle();
      expect(_modul(tester), Modul.hilfe);
      expect(_chip(tester), 'Update verfügbar');
      await beendeApp(tester);
    });

    testWidgets('heute schon gesucht: kein zweites Mal, kein Hinweis ohne Neues', (tester) async {
      final dienst = TestAktualisierung(angebot: _neu());
      await starteApp(
        tester,
        aktualisierung: dienst,
        updateablage: Speicherablage(Updatemerker(geprueft: DateTime(2026, 12, 3, 7))),
        ueberschreiben: [_laufend],
      );
      expect(dienst.suchen, 0);
      expect(find.byType(SnackBar), findsNothing);
      await _oeffneHilfe(tester);
      expect(_chip(tester), 'Aktuell');
      expect(find.text('Zuletzt geprüft am 03.12.2026 um 07:00 Uhr'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Update einspielen', () {
    Future<(TestAktualisierung, _System)> bisZumDialog(
      WidgetTester tester, {
      bool installiert = true,
      Aktualisierungsfehler? fehler,
    }) async {
      final dienst = TestAktualisierung(angebot: _neu());
      final system = _System()..installiert = installiert;
      await starteApp(
        tester,
        aktualisierung: dienst,
        ueberschreiben: [...system.anbieter, _laufend],
      );
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Nach Updates suchen'));
      dienst.fehler = fehler;
      await _tippe(tester, find.text('Jetzt aktualisieren'));
      expect(find.text('Update auf Version 1.1.0'), findsOneWidget);
      return (dienst, system);
    }

    testWidgets('laden, prüfen, starten, App beenden', (tester) async {
      final (dienst, system) = await bisZumDialog(tester);
      expect(find.textContaining('Installationsprogramm (22,8 MB) von GitHub'), findsOneWidget);
      expect(find.textContaining('öffnet sich wieder'), findsOneWidget);
      expect(find.byType(Fortschrittsbalken), findsNothing);

      await _tippe(tester, find.text('Installieren'));
      // Das Herunterladen hängt, bis der Test es freigibt.
      expect(find.text('Wird heruntergeladen …'), findsOneWidget);
      expect(find.text('11,4 von 22,8 MB'), findsOneWidget);
      expect(tester.widget<Fortschrittsbalken>(find.byType(Fortschrittsbalken)).anteil, 0.5);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Installieren')).onPressed,
        isNull,
      );
      expect(dienst.gestartet, isEmpty);

      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet, [(datei: 'Finanzplanung-Setup-1.1.0.exe', still: true)]);
      expect(system.beendet, 1);
      await beendeApp(tester);
    });

    testWidgets('ohne Installation läuft das Installationsprogramm mit Rückfragen', (tester) async {
      final (dienst, system) = await bisZumDialog(tester, installiert: false);
      expect(find.textContaining('ohne Installationsprogramm eingerichtet'), findsOneWidget);
      await _tippe(tester, find.text('Installieren'));
      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet.single.still, isFalse);
      expect(system.beendet, 1);
      await beendeApp(tester);
    });

    testWidgets('Abbrechen beendet das Herunterladen, nichts wird gestartet', (tester) async {
      final (dienst, system) = await bisZumDialog(tester);
      await _tippe(tester, find.text('Installieren'));
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Update auf Version 1.1.0'), findsNothing);
      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet, isEmpty);
      expect(system.beendet, 0);
      expect(_modul(tester), Modul.hilfe);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Herunterladen, bleibt die App offen', (tester) async {
      final (dienst, system) = await bisZumDialog(
        tester,
        fehler: const Aktualisierungsfehler('Die Prüfsumme der geladenen Datei stimmt nicht – '
            'sie wird nicht gestartet.'),
      );
      await _tippe(tester, find.text('Installieren'));
      expect(find.textContaining('Die Prüfsumme der geladenen Datei stimmt nicht'), findsOneWidget);
      expect(find.byType(Fortschrittsbalken), findsNothing);
      expect(dienst.gestartet, isEmpty);
      expect(system.beendet, 0);

      await _tippe(tester, find.text('Im Browser laden'));
      expect(system.adressen, ['https://github.com/pabsmk/finanzplanung/releases/tag/v1.1.0']);

      // Der zweite Versuch gelingt.
      dienst
        ..fehler = null
        ..inhalt = null;
      await _tippe(tester, find.text('Erneut versuchen'));
      dienst.freigeben();
      await tester.pumpAndSettle();
      expect(dienst.gestartet, hasLength(1));
      expect(system.beendet, 1);
      await beendeApp(tester);
    });
  });

  group('Kurzanleitung', () {
    testWidgets('ein Thema ist offen, ein Klick wechselt es', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      for (final thema in hilfethemen) {
        expect(find.text(thema.titel), findsOneWidget);
      }
      expect(find.text(hilfethemen[0].text), findsOneWidget);
      expect(find.text(hilfethemen[2].text), findsNothing);

      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(find.text(hilfethemen[0].text), findsNothing);
      expect(find.text(hilfethemen[2].text), findsOneWidget);

      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(find.text(hilfethemen[2].text), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('jedes Thema passt in die Karte und führt in seine Module', (tester) async {
      await starteApp(tester);
      for (final thema in hilfethemen) {
        await _oeffneHilfe(tester);
        if (find.text(thema.text).evaluate().isEmpty) {
          await _tippe(tester, find.text(thema.titel));
        }
        expect(tester.takeException(), isNull, reason: thema.titel);
        expect(thema.module, isNotEmpty, reason: thema.titel);
        final ziel = thema.module.last;
        await _tippe(tester, find.widgetWithText(TextButton, ziel.titel));
        expect(_modul(tester), ziel, reason: thema.titel);
      }
      await beendeApp(tester);
    });

    test('die Kurzanleitung nennt die Tastenkürzel im letzten Thema', () {
      expect(
        hilfethemen.where(
          (t) => t.text.contains('F1') && t.text.contains('Strg+N') && t.text.contains('Strg+F'),
        ),
        [hilfethemen.last],
      );
    });

    test('die Eingabetaste: genau die Dialoge, in denen sie aus einem Textfeld nicht speichert',
        () {
      final tastatur = hilfethemen.singleWhere((t) => t.titel == 'Tastatur und schnelle Eingabe');
      expect(
        tastatur.text.replaceAll('\n', ' '),
        contains('außer beim Abschließen eines Jahres, beim Beenden einer Wohnung, beim Übernehmen '
            'einmaliger Posten, beim Speicherort und beim Einlesen eines Kontoauszugs;'),
      );
      expect(tastatur.text, isNot(contains('Übernehmen von Abrechnungen')));
    });

    test('mitgelieferte Werte, die du nicht geändert hast, berichtigt ein späteres Update', () {
      final daten = hilfethemen.singleWhere((t) => t.text.contains('Werte 2027 ansehen'));
      expect(
        daten.text,
        contains('mitgelieferte Werte, die du nicht geändert hast, berichtigt ein späteres '
            'Update.'),
      );
      expect(daten.text, isNot(contains('vorläufige Werte ersetzt ein späteres Update')));
    });

    test('die Kurzanleitung nennt die Begriffe der Verträge', () {
      final text = hilfethemen.map((t) => t.text).join('\n\n');
      for (final begriff in [
        'Endet am',
        'Erhöhung durch den Anbieter',
        'Vertragsjahr beginnt am',
        'jederzeit kündbar',
        'Frist geprüft – läuft weiter',
        'Vertrag endet',
        'Sonderkündigung prüfen',
        'Beitrag fällig',
        '01.04.',
        'Versicherungsbeiträge im Jahr',
      ]) {
        expect(text, contains(begriff));
      }
    });

    test('das Thema zu Terminen: Liste, Glocke, Gruppen, Abhaken, Wiederholung, Zahltag', () {
      final termine =
          hilfethemen.singleWhere((t) => t.titel == 'Termine und Benachrichtigungen');
      expect(termine.module, [Modul.termine]);
      final absaetze = termine.text.split('\n\n');
      expect(absaetze, hasLength(7));
      // Die Sätze stehen in dieser Reihenfolge: was die Liste sammelt, die Glocke, die
      // Gruppen, das Abhaken, die Wiederholung, der Zahltag.
      final folge = [
        'fällige Beiträge („Beitrag fällig“), fällige und endende Einnahmen und Ausgaben,',
        'Abrechnungen, Fristen der Nebenkosten, erwartete Jahresrechnungen, Steuerfristen, '
            'Vorauszahlungen ans Finanzamt, das Ende bewilligter Leistungen und eigene Termine '
            'in einer Liste;',
        'ein Klick auf einen Termin öffnet das Modul, aus dem er kommt.',
        'Windows erinnert dann am Tag selbst und – wählbar – bis 60 Tage vorher, auch wenn die '
            'App geschlossen ist.',
        'einen eigenen Vorlauf oder „Nicht erinnern“; ohne eigene Wahl gilt „Vorab erinnern“ '
            'für alle.',
        '„Nicht erinnern“ betrifft nur Windows: Liste und Dashboard zeigen den Termin weiter wie '
            'jeden anderen.',
        'Erledigte Termine bekommen keine Erinnerung mehr.',
        'Bei wiederkehrenden Terminen erinnert Windows an jedes Vorkommen in der Vorschau der '
            'Liste, auch wenn die Liste nur das nächste zeigt.',
        'Vorgemerkt wird bis zum Ende der Vorschau, höchstens ein Jahr im Voraus; öffnest du die '
            'App länger nicht, erinnert Windows an spätere Termine nicht.',
        'erinnert Windows nur noch am Tag selbst.',
        'bleibt in seiner Benachrichtigungsliste stehen, bis du es dort schließt',
        'hakst du mit dem Häkchen rechts in der Zeile ab – mit Datum und, wenn du magst, einer '
            'Notiz.',
        'Der Termin verschwindet dann aus der Liste, aus der Zahl „Dringend“ und aus den '
            'Erinnerungen;',
        'unter „Erledigt“ findest du ihn wieder',
        'wählst du „Läuft weiter“, wenn sich der Vertrag verlängert – dasselbe wie „Frist '
            'geprüft – läuft weiter“ am Vertrag –, sonst „Erledigt“.',
        'Nach „Erledigt“ steht am Vertrag „Frist geprüft“.',
        'trägst du mit „Gekündigt“ das Enddatum ein.',
        'Ablesungen, Vorräte, „Jahresrechnung erwartet“ und „Beitrag fällig“ erledigen sich '
            'durch deine Eingaben von selbst;',
        'letzte Raten und Sparziele verschwinden 30 Tage nach ihrem Datum, „Vertrag endet“, '
            '„Abrechnungsjahr endet“ sowie fällige und endende Einnahmen und Ausgaben am Tag '
            'danach.',
        'Diese Termine haben kein Häkchen.',
        'Einmalige Posten aus dem Jahresplan stehen hier als „Abrechnung: …“.',
        'Ihr Häkchen ist dasselbe wie in der Liste „Einmalige Posten“',
        '– mit Datum und tatsächlichem Betrag statt einer Notiz –',
        'Ohne Haken verschwinden sie 30 Tage nach ihrem Datum aus dieser Liste;',
        'im Jahresplan stehen sie weiter als „Überfällig“.',
        'Was schon vor dem Update fällig war, gilt als erledigt und steht hier nicht.',
        '$_fristenDerErklaerung\n\n',
        'monatlich, vierteljährlich, halbjährlich, jährlich, alle 2 Jahre oder alle … Monate',
        'gilt der Monatsletzte (aus dem 31.01. wird der 28.02., danach wieder der 31.03.)',
        'Die Liste zeigt je Reihe den nächsten Termin; verstrichene Termine der letzten 30 Tage '
            'bleiben als überfällig daneben stehen, bis du sie abhakst.',
        'Legst du eine Reihe mit einem Datum in der Vergangenheit an, nennt der Dialog solche '
            'überfälligen Termine gleich mit.',
        'Unter „Eigene Termine“ steht jede Reihe einmal mit ihrem nächsten Termin.',
        'Ändern und Löschen gelten immer für die ganze Reihe; erledigte Termine bleiben dabei im '
            'Verlauf.',
        'Eine Notiz zum Termin steht in der Liste klein unter dem Namen.',
        'als „Beitrag fällig“, „Einnahme fällig“ oder „Ausgabe fällig“; „Einnahme endet“ und '
            '„Ausgabe endet“',
        'kein künftiges Datum.',
        'Ein Tag im laufenden Jahr nimmt die Monate davor aus dem Plan; liegt die erste Zahlung '
            'nicht vor, nimm einen Zahltag aus einem früheren Jahr.',
        'Bei Verträgen geht die letzte erfasste Zahlung vor, danach „Vertragsjahr beginnt am“, '
            'wenn gesetzt.',
        'Ohne Beginn bleibt ein Posten übers Jahr verteilt und bekommt keinen Termin; ein '
            'Vertrag bekommt keinen, wenn ihm dazu Zahlung und „Vertragsjahr beginnt am“ fehlen.',
        '„Beitrag fällig“ heißt nach dem Zahltag noch so viele Tage „Dringend“, wie unter '
            '„Toleranz Zahlungen“ in den Einstellungen steht',
        '(Vorgabe 7 Tage), erst danach „Überfällig“ – mit derselben Toleranz wie der '
            'Zahlungscheck der Verträge.',
      ];
      var ab = 0;
      for (final teil in folge) {
        final stelle = termine.text.indexOf(teil, ab);
        expect(stelle, greaterThanOrEqualTo(0), reason: teil);
        ab = stelle + teil.length;
      }
      expect(absaetze[0], startsWith('„Termine & Fristen“ sammelt'));
      expect(absaetze[1], startsWith('Was erledigt ist, hakst du'));
      expect(absaetze[2], startsWith('Eigene Termine können sich wiederholen'));
      expect(absaetze[3], startsWith('Vierteljährliche, halbjährliche und jährliche Beträge'));
      expect(termine.text, isNot(contains('einige Tage vorher')));
      expect(termine.text, isNot(contains('Info-Center')));
      // Mit Verlängerung steht am Vertrag „Verlängert bis …“, nicht „Frist geprüft“.
      expect(termine.text, isNot(contains('„Erledigt“; am Vertrag steht danach')));
      // Ein Vertrag bekommt seinen Termin auch ohne Beginn aus Zahlung oder Vertragsjahr.
      expect(termine.text, isNot(contains('Ohne Beginn bleibt ein Betrag')));
      // Hinter dem Häkchen steht bei Terminen aus einem Modul noch der Pfeil.
      expect(termine.text, isNot(contains('am Ende der Zeile')));
      // „Vertrag endet“ verschwindet am Folgetag, ohne dass du etwas einträgst.
      expect(termine.text, isNot(contains('„Vertrag endet“ und „Beitrag fällig“ erledigen')));
      // Eine monatliche Reihe kann zwei verstrichene Termine in der Rückschau haben.
      expect(termine.text, isNot(contains('ein verstrichener bleibt')));
      // Erinnert wird nur, was in der Vorschau liegt – nicht an jedes Vorkommen ohne Grenze.
      expect(termine.text, isNot(contains('an jedes Vorkommen, auch wenn')));
      // Die Startseite zeigt die Termine selbst; „Nicht erinnern“ ändert daran nichts.
      expect(termine.text, isNot(contains('Der Termin bleibt in der Liste und auf dem Dashboard')));
      // Einmalige Posten haben ein Häkchen und verschwinden nicht mehr wie die übrigen.
      expect(termine.text, isNot(contains('Sparziele und Abrechnungen verschwinden')));
      // Der Termin heißt bis zur Toleranz „Dringend“, nicht vom ersten Tag an „Überfällig“.
      expect(absaetze[3], endsWith('Zahlungscheck der Verträge.'));
      expect(absaetze[4], _termineVorauszahlungen);
      expect(absaetze[5], _termineBewilligungen);
      expect(absaetze[6], _termineNebenkosten);
    });

    test('Planen nennt den Zahltag aus dem Vertragsjahr und „Frist geprüft“ ohne Verlängerung',
        () {
      final planen = hilfethemen
          .singleWhere((t) => t.titel == 'Planen: Einnahmen, Ausgaben, Verträge und Kredite')
          .text;
      expect(planen, contains('Bei vierteljährlichen, halbjährlichen und jährlichen Verträgen '
          'nennt „Vertragsjahr beginnt am“ ohne erfasste Zahlung auch den Zahltag.'));
      expect(planen, contains('bei einem Vertrag ohne Verlängerung heißt der Knopf „Frist '
          'geprüft“, und die Frist mahnt danach nicht mehr – auch nicht nach ihrem Ablauf.'));
      // Die Umstellung trägt eine schon vorhandene Prüfung nicht in den Verlauf ein.
      expect(planen, contains('Beides steht ab dann als erledigter Termin unter „Termine & '
          'Fristen“ (eine Prüfung aus einer älteren Version steht nur am Vertrag), und „Prüfung '
          'zurücknehmen“ nimmt es zurück.'));
      // Maßgeblich ist das kündbare Ende; der Beginn zählt nur ohne „Vertragsjahr beginnt am“.
      expect(planen, contains('Rückt das kündbare Ende danach auf einen anderen Tag – etwa weil du '
          'die Laufzeit, „Vertragsjahr beginnt am“ oder, wenn das leer ist, den Beginn änderst –, '
          'gilt die Prüfung nicht mehr.'));
      expect(planen, isNot(contains('Änderst du danach Beginn oder Laufzeit')));
    });

    test('die Eingabetaste macht in der Notiz eines eigenen Termins eine neue Zeile, '
        'beim Abhaken nicht', () {
      final tastatur = hilfethemen.last.text.replaceAll('\n', ' ');
      expect(tastatur, contains('in der Notiz eines Vertrags beginnt sie eine neue Zeile, ebenso '
          'in der Notiz eines eigenen Termins und zur Prüfung einer Abrechnung, nicht aber '
          'in der Notiz beim Abhaken; in '
          'Rückfragen bestätigt sie nichts.'));
    });

    test('die Kurzanleitung beschreibt Betragsverlauf, Umschalter und Zahlungen', () {
      final text = hilfethemen.map((t) => t.text).join('\n\n');
      for (final teil in [
        '„Betrag ändern ab …“',
        'Karte „Betragsverlauf“',
        'Solange es Betragsänderungen gibt, bleibt das Intervall fest.',
        '„pro Monat“',
        'unter dem Feld steht dann der Betrag, der gespeichert wird',
        'zusammenzuführen',
        '„Tilgungsplan“',
        '„Zahlung bearbeiten“',
        '„Erlaubte Abweichung“',
        'über die Vertragsnummer im Verwendungszweck',
        'der vor dem Buchungstag geendet hat',
        'in der Detailansicht eines Vertrags oder Kredits eine Zahlung,',
        'in der Notiz eines Vertrags beginnt sie eine neue Zeile',
        'ebenso in der Notiz eines eigenen Termins',
        'Ändern und Löschen gelten immer für die ganze Reihe',
      ]) {
        expect(text, contains(teil));
      }
      expect(text, isNot(contains('mit den Beträgen von heute')));
      expect(text, isNot(contains('trägst du die Änderung ab einem Monat ein')));
    });

    test('die Kurzanleitung beschreibt Typen, Stichwörter, Budgetverlauf und Abgleiche', () {
      Hilfethema thema(String titel) => hilfethemen.singleWhere((t) => t.titel == titel);
      final planen = thema('Planen: Einnahmen, Ausgaben, Verträge und Kredite');
      final buchen = thema('Buchen: Haushaltsbuch und Kontoimport');
      final auswerten = thema('Auswerten: Dashboard, Jahresplan und Budget');

      for (final teil in ['Abbuchung', 'Kostenart „Fix“']) {
        expect(planen.text, contains(teil));
      }
      for (final teil in [
        'Erstattung',
        'Umbuchung',
        'vom Stichwort',
        'Stichwort zeigt ins Leere',
      ]) {
        expect(buchen.text, contains(teil));
      }
      for (final teil in ['Ganzes Jahr', 'Budget ändern ab …', 'Abweichung Einnahmen']) {
        expect(auswerten.text, contains(teil));
      }
      for (final text in hilfethemen.map((t) => t.text)) {
        for (final falsch in ['Ganz Jahr', 'Budgetstand', 'Geldeingang']) {
          expect(text, isNot(contains(falsch)));
        }
      }

      expect(
        hilfethemen.singleWhere((t) => t.titel.startsWith('Auswerten')).module,
        [Modul.dashboard, Modul.jahresplan, Modul.budget],
      );
    });

    test('Auswerten: Karte „Nächste Termine“, Gruppen der Hinweise, Bestand und das Abhaken '
        'einmaliger Posten', () {
      final auswerten =
          hilfethemen.singleWhere((t) => t.titel == 'Auswerten: Dashboard, Jahresplan und Budget');
      final absaetze = auswerten.text.split('\n\n');
      expect(absaetze, hasLength(5));
      // Nach dem ersten Satz kommen Karte, Hinweise und Bestand in der Reihenfolge der
      // Startseite; der Jahresplan beginnt einen eigenen Absatz.
      final folge = [
        'Das Dashboard zeigt die Kennzahlen des Planjahres und Hinweise, die direkt in das '
            'passende Modul führen.',
        'Die Karte „Nächste Termine“ zeigt, was überfällig ist oder in den nächsten 30 Tagen '
            'ansteht, aufgefüllt mit den folgenden Terminen bis zu sechs Zeilen; darunter steht, '
            'wie viele weitere es gibt.',
        'Ein Klick öffnet den Termin in seinem Modul, ein eigener Termin öffnet sich zum '
            'Bearbeiten, „Alle Termine“ zeigt die ganze Liste.',
        'Abgehakt wird unter „Termine & Fristen“.',
        'Die Hinweise stehen in zwei Gruppen: Unter „Zu erledigen“ steht, was eine Frist hat oder '
            'etwas von dir braucht – etwa eine Kündigungsfrist, eine fehlende Rate, ein '
            'überfälliger einmaliger Posten oder eine fehlende Jahresabrechnung eines Zählers –, '
            'unter „Lage“, wie es um Rente, Versicherungen, '
            'Notgroschen und Szenarien steht;',
        'in jeder Gruppe kommt das Dringendste zuerst, die Erinnerung an den Stand zum Jahresende '
            'steht immer ganz oben.',
        // Die Sammelzeile heißt je nach Lage anders; beide Fassungen stehen da.
        'Was in Ordnung ist, fasst die Zeile „… weitere in Ordnung“ zusammen, wenn alles in '
            'Ordnung ist, die Zeile „Alle … Hinweise in Ordnung“; ein Klick klappt sie auf, und so '
            'bleibt sie, bis du die App schließt.',
        '„Bestand und Schulden“ nennt den Kontostand am 31.12. laut Plan und, sobald du Vermögen '
            'erfasst hast, dein Nettovermögen – Vermögen minus Restschuld der Kredite.',
        'Der Jahresplan stellt Plan und Ist für alle zwölf Monate gegenüber, samt einmaliger '
            'Posten und Kontostand.',
        'und den einmaligen Posten, die dann fällig sind.',
        'Einmalige Posten, die vor dem gezeigten Jahr fällig waren, blendet der Jahresplan aus; '
            '„Frühere anzeigen“ holt sie zurück und nennt, wie viele davon überfällig sind.',
      ];
      var ab = 0;
      for (final teil in folge) {
        final stelle = auswerten.text.indexOf(teil, ab);
        expect(stelle, greaterThanOrEqualTo(0), reason: teil);
        ab = stelle + teil.length;
      }
      expect(absaetze[0], startsWith('Das Dashboard zeigt'));
      expect(absaetze[0], endsWith('Vermögen minus Restschuld der Kredite.'));
      expect(absaetze[1], startsWith('Der Jahresplan stellt Plan und Ist'));
      expect(absaetze[1], endsWith('fehlt im Budget von Januar bis März.'));
      expect(absaetze[2], startsWith('Über „… · Vorschau“'));
      // Der Absatz zum Abhaken steht vor dem zum Budgetverlauf und endet mit den
      // abgeschlossenen Jahren.
      expect(
        absaetze[3],
        'Einen einmaligen Posten – etwa eine Nachzahlung oder ein Guthaben aus der '
        'Nebenkostenabrechnung – hakst du ab, sobald er bezahlt oder gutgeschrieben ist: mit dem '
        'Häkchen rechts in seiner Zeile oder im Dialog unter „Bezahlt am“. Weicht der Betrag ab, '
        'trägst du ihn unter „Tatsächlicher Betrag“ ein; kam es umgekehrt, etwa ein Guthaben statt '
        'einer Nachzahlung, mit Minus. Der Plan zählt einen abgehakten Posten im Monat, in dem er '
        'bezahlt ist, mit dem tatsächlichen Betrag – auch wenn das in einem anderen Jahr ist als '
        'die Fälligkeit; die Liste zeigt Plan, Ist und Abweichung. Was im Plan zählt und nach '
        'seinem Datum nicht abgehakt ist, steht als „Überfällig“ da; was schon vor dem Update '
        'fällig war, gilt als erledigt („Vergangen“). In „Abweichung Ausgaben“ steht eine '
        'gebuchte Nachzahlung als Mehrausgabe, weil der Plan sie unter „Einmalige Posten“ führt. '
        'Schon abgeschlossene Jahre behalten ihre Werte.',
      );
      expect(absaetze[4], startsWith('Mit „Budget ändern ab …“'));
      for (final teil in [
        '„Zu erledigen“',
        '„Lage“',
        '„… weitere in Ordnung“',
        '„Alle … Hinweise in Ordnung“',
        'Nettovermögen',
        'überfälliger einmaliger Posten',
        'Bezahlt am',
        'Tatsächlicher Betrag',
        'Einmalige Posten',
      ]) {
        expect(auswerten.text, contains(teil));
      }
      // Das Feld heißt „Bezahlt am“, nicht „Erledigt am“; die Startseite hat keine
      // Hinweiszeile „Termine“ mehr.
      for (final falsch in [
        'Erledigt am',
        'samt Abrechnungen',
        'den Abrechnungen, die dann fällig sind',
        'Abrechnungen, die vor dem gezeigten Jahr',
        'Termine: überfällig',
        'Zahl der dringenden Termine',
      ]) {
        expect(auswerten.text, isNot(contains(falsch)));
      }
    });

    test('Jahreswechsel: die Übernahme schlägt den tatsächlichen Betrag vor, ohne Haken', () {
      final jahreswechsel = hilfethemen.singleWhere((t) => t.titel == 'Jahreswechsel und Archiv');
      expect(jahreswechsel.text, contains('Nach dem Abschluss schlägt die App die einmaligen '
          'Posten des alten Jahres mit demselben Tag ein Jahr später vor – mit dem tatsächlichen '
          'Betrag, wenn du einen festgehalten hast; du kreuzt an, was wiederkommt. Die alten '
          'bleiben stehen; Haken werden nicht mitgenommen.'));
      expect(jahreswechsel.text, isNot(contains('die Abrechnungen des alten Jahres')));
    });

    test('kein Text nennt die alten Namen der einmaligen Posten oder die Zahl der Termine auf '
        'dem Dashboard', () {
      final alle = [...hilfethemen.map((t) => t.text), hilfeUebertraege, hilfeKontenImPlan,
          hilfeKontenImAbschluss].join('\n\n');
      for (final falsch in [
        'Einmalige Abrechnungen',
        'einmalige Abrechnungen',
        'Abrechnung bearbeiten',
        'Abrechnungen zählen im Monat',
        'bevor es das Abhaken gab',
        'Dashboard-Zahl',
        'Termine: überfällig oder in den nächsten 30 Tagen',
        // „Erledigt am“ heißen Feld und Spalte der Terminliste weiter; nur am einmaligen
        // Posten heißt das Feld „Bezahlt am“.
        'im Dialog unter „Erledigt am“',
      ]) {
        expect(alle, isNot(contains(falsch)), reason: falsch);
      }
      expect(hilfeKontenImPlan, isNot(contains('Erledigt am')));
      // „Neue Abrechnung“ heißt nur der Knopf im Bereich „Nebenkosten“.
      expect(
        [for (final t in hilfethemen) if (t.text.contains('Neue Abrechnung')) t.titel],
        ['Wohnungen und Abrechnungen'],
      );
    });

    test('das Thema zum rückwirkenden Einrichten steht hinter Buchen und hat acht Absätze', () {
      final thema = hilfethemen[3];
      expect(thema.titel, 'Konten rückwirkend einrichten');
      expect(thema.module, [Modul.haushaltsbuch, Modul.einstellungen]);
      final absaetze = thema.text.split('\n\n');
      expect(absaetze, hasLength(8));
      expect(absaetze[0], _absatz1);
      expect(absaetze[1], _absatz2);
      expect(absaetze[1], endsWith(' $_kreditkartensatz'));
      expect(absaetze[2], _absatz3);
      expect(absaetze[4], _absatz5);
      expect(absaetze[6], _absatz7);
      expect(hilfethemen[2].titel, 'Buchen: Haushaltsbuch und Kontoimport');
      expect(hilfethemen[4].titel, 'Auswerten: Dashboard, Jahresplan und Budget');
    });

    test('Buchen nennt für alle Haushalte Gegenkonto, Gegenbuchung und Eingang aufs Konto', () {
      final buchen = hilfethemen[2].text;
      expect(buchen, contains(_umbuchungNeu));
      expect(buchen, endsWith('\n\n$_abZweiKonten\n\n$_buchungenAlsListe'));
      expect(buchen, isNot(contains(_umbuchungAlt)));
      expect(buchen, isNot(contains('das andere Konto schreibst du in die Beschreibung')));
      expect(buchen, isNot(contains(hilfeUebertraege)));
    });

    testWidgets('mit einem Konto steht der Absatz zu Überträgen nicht im Thema Buchen',
        (tester) async {
      await starteApp(tester);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(tester.takeException(), isNull);
      expect(find.text(hilfethemen[2].text), findsOneWidget);
      expect(find.textContaining('Geld zwischen deinen eigenen Konten'), findsNothing);
      expect(hilfetext(hilfethemen[2], mehrereKonten: false), hilfethemen[2].text);
      await beendeApp(tester);
    });

    testWidgets(
        'Hilfe zu Überträgen ab zwei Konten und Absätze zum rückwirkenden Einrichten wörtlich',
        (tester) async {
      await starteBeispielhaushalt(tester);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(tester.takeException(), isNull);
      expect(find.text('${hilfethemen[2].text}\n\n$hilfeUebertraege'), findsOneWidget);
      expect(find.text(hilfethemen[2].text), findsNothing);
      expect(hilfeUebertraege, '$_uebertraege $_umbuchungsstichwort');
      expect(hilfetext(hilfethemen[2], mehrereKonten: true),
          '${hilfethemen[2].text}\n\n$_uebertraege $_umbuchungsstichwort');
      for (final thema in hilfethemen.where((t) => !identical(t, hilfethemen[2]))) {
        expect(hilfetext(thema, mehrereKonten: true), thema.text, reason: thema.titel);
      }
      final absaetze = hilfethemen[3].text.split('\n\n');
      expect(absaetze[3], _absatz4);
      expect(absaetze[5], _absatz6);
      expect(absaetze[7], _absatz8);
      await beendeApp(tester);
    });

    test('Planen und Daten nennen Gezahlt von, Sicherungen ohne Konten und die neuen Meldungen',
        () {
      Hilfethema thema(String titel) => hilfethemen.singleWhere((t) => t.titel == titel);
      expect(
        thema('Planen: Einnahmen, Ausgaben, Verträge und Kredite').text,
        contains('oder löschst sie. $_belegInZahlung $_gezahltVon Die Vertragsliste'),
      );
      final daten = thema('Daten, Sicherung und Updates').text;
      expect(daten, contains('liegen. $_sicherungVorKonten $_sicherungVorTerminen '
          '$_sicherungVorErklaerungen $_sicherungVorWohnungen\n\n'));
      // Die Meldungen zu verknüpften Konten und zu Wohnungen stehen zwischen den
      // übrigen Meldungen und dem Weg zurück zu einer älteren Version.
      expect(daten, contains('nicht von selbst. $_neueMeldungen $_verknuepfungen '
          '$_meldungenWohnungen Zurück zu einer'));
      // Der Weg zurück steht an derselben Stelle, vor dem Satz zum zweiten Start.
      expect(daten, contains('$_meldungenWohnungen $_wegZurueck Ein zweiter Start holt'));
    });

    test('der Weg zurück hängt daran, ob das Update die Datenbank umgestellt hat', () {
      final daten = hilfethemen.singleWhere((t) => t.titel == 'Daten, Sicherung und Updates').text;
      expect(daten, contains('Zurück zu einer älteren Version: Hat das Update die Datenbank nicht '
          'umgestellt'));
      expect(daten, contains('an der Datei ist nichts zu tun.'));
      expect(daten, contains('Hat das Update umgestellt – so von 1.9.0 oder 1.9.1 auf 1.10.0 –, '
          'öffnet die ältere Version die Datei nicht'));
      expect(daten, contains('Zurück geht es dann nur von Hand:'));
      expect(daten, contains('Kopie vom Stand vor diesem Update (finanzplanung-vor-update-…)'));
      expect(daten, contains(' Eine ältere Kopie gehört zu einem früheren Update und enthält '
          'dessen Stand. Ein zweiter Start'));
      expect(daten, contains('keine geteilten Ausgaben zusammen: Es beachtet ihre Zielkonten '
          'nicht, sie gingen verloren.'));
      // Der bisherige Satz ohne Bedingung ist fort.
      expect(daten, isNot(contains('Zurück zu einer älteren Version geht nur von Hand')));
      expect(daten, isNot(contains('Kopie vom Stand vor dem Update')));
      expect(daten, isNot(contains('Hat das Update umgestellt, geht es nur von Hand')));
    });

    test('Überträge: still gebucht wird nur ohne Gegenstück, Konten ohne Auszüge von Hand', () {
      expect(hilfeUebertraege, contains('bucht Eingänge und Abbuchungen, zu denen die App kein '
          'Gegenstück findet, ohne Nachfrage als Umbuchung – auch nach „Kein Übertrag“;'));
      expect(hilfeUebertraege, contains('zeigt sich dafür nicht. $_kontoOhneAuszuege Leg ein'));
      expect(hilfeUebertraege, isNot(contains('auch wenn die Gegenbuchung fehlt')));
      expect(hilfeUebertraege, endsWith('als Zinsen oder als Gebühr kommen.'));
    });

    test('Prognose vor dem ersten Konto und Checkliste mit der Summe der Konten', () {
      expect(hilfeKontenImPlan, contains('nennt die Prognose zum Jahresende. $_prognoseVorKonto '
          'Weicht die Summe'));
      expect(hilfeKontenImAbschluss, endsWith('ganz laut Bank feststeht. $_checkliste'));
      // Die Sätze stehen nur in den Absätzen zu den Konten, nicht in den Themen selbst.
      for (final thema in hilfethemen) {
        expect(thema.text, isNot(contains(_prognoseVorKonto)), reason: thema.titel);
        expect(thema.text, isNot(contains(_checkliste)), reason: thema.titel);
      }
    });

    test('die Plätze der Themen bleiben, und kein Thema spricht von Kennzeichen oder vom '
        'Bestandskonto', () {
      expect(hilfethemen[0].titel, 'Erste Schritte');
      expect(hilfethemen[0].text, contains('Anfangssaldo des Girokontos'));
      expect(hilfethemen[2].titel, 'Buchen: Haushaltsbuch und Kontoimport');
      expect(hilfethemen.last.titel, 'Tastatur und schnelle Eingabe');
      for (final text in [...hilfethemen.map((t) => t.text), hilfeUebertraege]) {
        for (final wort in ['Kennzeichen', 'Bestandskonto']) {
          expect(text.toLowerCase(), isNot(contains(wort.toLowerCase())));
        }
      }
    });

    test('Planen, Vermögen und Daten nennen Zielkonto, geführtes Konto und vorläufige Werte', () {
      Hilfethema thema(String titel) => hilfethemen.singleWhere((t) => t.titel == titel);
      expect(
        thema('Planen: Einnahmen, Ausgaben, Verträge und Kredite').text,
        endsWith('meldet die App nichts.\n\n$_zielkontoPlanen'),
      );
      expect(
        thema('Vermögen, Wohnen, Steuer und Vorsorge').text,
        endsWith('bis zu diesem Tag.\n\n$_gefuehrtesKonto'),
      );
      expect(
        thema('Daten, Sicherung und Updates').text,
        endsWith('berichtigt ein späteres Update. $_vorlaeufigeWerte'),
      );
      // Eine Versionsnummer nennt die Kurzanleitung neu nur bei den Meldungen und beim
      // Weg zurück zu einer älteren Version.
      final alle = [...hilfethemen.map((t) => t.text), hilfeUebertraege, hilfeKontenImPlan,
          hilfeKontenImAbschluss].join('\n\n');
      expect('1.7.1'.allMatches(alle), hasLength(2));
      expect(alle, contains('Seit 1.7.1 meldet es auch'));
      expect(alle, contains('so von 1.7.0 auf 1.7.1 –,'));
      expect('1.8.0'.allMatches(alle), hasLength(1));
      expect(alle, contains('Sicherung aus einer Version vor 1.8.0 kennt'));
      expect(alle, isNot(contains('1.8.1')));
      expect('1.9.1'.allMatches(alle), hasLength(1));
      expect('1.9.0'.allMatches(alle), hasLength(2));
      expect(alle, contains('Sicherung aus einer Version vor 1.9.0 kennt'));
      expect(alle, contains('so von 1.9.0 oder 1.9.1 auf 1.10.0 –,'));
      expect('1.10.0'.allMatches(alle), hasLength(4));
      expect(alle, contains('Sicherung aus einer Version vor 1.10.0 kennt'));
      expect(alle, contains('Seit 1.10.0 meldet es auch'));
      expect(alle, contains('Mit 1.10.0 ändern sich einige Angaben'));
      expect(
        alle,
        contains('steht statt eines Betrags ein Hinweis. In „Ablesungen“ und „Verbrauch je '
            'Monat“ steht der Verbrauch bis zur ersten Ablesung auch, nachdem das Jahr '
            'abgerechnet ist. Neue Termine zu Nebenkosten und Zählern kommen dazu,'),
      );
    });

    test('README: Zahl der Themen und die Sätze, die von der App abhängen', () {
      final liesmich = File('README.md').readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
      expect(liesmich, contains('eine Kurzanleitung in ${hilfethemen.length} Themen mit Sprung'));
      // Die Umstellung der Datenbank, ihre Kopie und wer keine Jahresabrechnung festhält.
      for (final satz in [
        '**Neu in $appVersion.**',
        'Die Datenbank hat Stand ${AppDatenbank.schema} (eine neue Tabelle und neue Spalten an '
            'zwölf vorhandenen;',
        'Das Update auf 1.10.0 stellt auf Stand 23 um.',
        'Von 1.10.0 zurück zu 1.9.0 oder 1.9.1 geht es nur über die Kopie:',
        '`finanzplanung-vor-update-schema22-<Datum>.sqlite`',
        'hältst du keine fest, kannst du beim Zähler den Abrechnungsbeginn auf das laufende '
            'Jahr stellen.',
        // Was sich ohne neue Eingabe ändert, unter den Namen der App.
        '„Kosten gesamt (mein Anteil)“ „Kosten (dein Anteil)“',
        '„Wohnsituation“ heißt „Nutzung“ mit „Gemietet“ und „Eigenes Haus“;',
        'für 2027 bei Handwerkerleistungen mit „vorläufig“',
        'Der Dialog der Eckdaten ist in Abschnitte gegliedert, und ohne Zeitraum sagt ein Band '
            'über der Abrechnung „Zeitraum und Vorauszahlung fehlen noch.“ oder „Zeitraum fehlt '
            'noch.“',
        'und, sobald eingetragen, „Laut Abrechnung“;',
        '„Nebenkosten: Ergebnis laut Abrechnung eintragen …“ im Jahresblatt',
        'Im Dialog der Ablesung steht neu, dass ein hier eingetragener Stand die Meldung an den '
            'Versorger nicht ersetzt.',
        'Berichtigst du das Ende einer festgehaltenen Jahresabrechnung, zieht die mit ihr '
            'entstandene Ablesung mit; danach und nach dem Löschen einer von mehreren bestimmt '
            'die späteste Abrechnung, wann das Abrechnungsjahr beginnt.',
        'solange kein Preisstand für 2027 eingetragen ist.',
        'wenn am selben Tag auch beim anderen ein neuer Betrag beginnt, wenn der andere an '
            'diesem Tag beginnt oder am Tag davor endet:',
        'Solche Einnahmen und Ausgaben ohne Beginn haben gar keinen Termin „fällig“ mehr,',
        'steht an deren Ende nur noch „Weiterantrag“ und nicht mehr zusätzlich „Einnahme endet“.',
        'In „Ablesungen“ und „Verbrauch je Monat“ steht der Verbrauch bis zur ersten Ablesung '
            'mit seinen Kosten auch, nachdem das Jahr abgerechnet ist; bisher fehlte er dort '
            'nach der ersten Jahresabrechnung.',
        'und öffnet sich dafür nach dem Update von selbst;',
        'beim „Ergebnis“ mit „noch kein Ergebnis“ statt der Vorauszahlung als Guthaben.',
        'Unter „Rechnerische Vorauszahlung“ steht nicht mehr der Unterschied zur bisherigen, '
            'sondern „pro Monat, auf 5 € aufgerundet“.',
        'Beim eigenen Haus ohne Vorauszahlung heißt das „Ergebnis“ „Kosten 3.000,00 €“ statt '
            '„Nachzahlung“,',
        'auch auf der Startseite; dort steht die Zeile dann ohne Warnfarbe unter „… weitere in '
            'Ordnung“ statt unter „Lage“. Die Zeile im Jahresabschluss bleibt.',
        'Ohne eingetragene Vorauszahlung steht unter „Vorauszahlungen“ bei jeder Nutzung (bei der '
            'Eigentumswohnung unter „Vorschüsse“) „–“ mit „keine eingetragen“ statt 0,00 €.',
        'Ist eine monatliche eingetragen und fehlt der Zeitraum, steht dort „–“ über „0 Monate × '
            '160,00 €“ statt 0,00 €; auch „Rechnerische Vorauszahlung“ zeigt dann „–“ statt '
            '0,00 €.',
        'Sind die Nebenkosten eines abgeschlossenen Jahres noch vorläufig und liegt das Ergebnis '
            'der Abrechnung schon vor, steht auf der Startseite „Ergebnis übernehmen“ statt '
            '„Abrechnung fehlt“ und in der Kurzinfo der Mehrjahresübersicht „Nebenkosten: '
            'Ergebnis noch nicht übernommen“.',
      ]) {
        expect(liesmich, contains(satz), reason: satz);
      }
      // Ein Haken an einer Rate trägt nur den Tag der Zahlung ein.
      expect(liesmich, contains('dieselbe Angabe wie „bezahlt am“ an der Rate, ohne Notiz.'));
      // Was sich nach dem Eintragen von selbst ändert.
      expect(
        liesmich,
        contains('ändert sich dadurch keine Zahl. Offene Raten zählen bis zum 31.12. des '
            'Steuerjahres als geplant, danach nur bezahlte.'),
      );
      expect(
        liesmich,
        contains('sinkt mit „Ja“ der Pflegebeitrag; weil er abziehbar ist, kann die geschätzte '
            'Steuer dadurch etwas steigen.'),
      );
      // Ohne den Zuschlag für Kinderlose ändert sich mehr als die Rente netto.
      expect(
        liesmich,
        contains('Die Rente netto steigt dadurch, Versorgungslücke und Kapitalbedarf können '
            'sinken, und das Szenario mit der Rente von Person 1 ändert sich mit;'),
      );
      expect(
        liesmich,
        contains('Alle anderen Beträge für 2026 bleiben gleich, abgesehen von den genannten '
            'Änderungen in Zuschüssen, Rente, Szenarien und Steuer. Festgehaltene Schätzungen '
            'und archivierte Jahre bleiben, wie sie sind.'),
      );
      // Das Kindergeld für 2027 ist nicht beschlossen.
      expect(liesmich, contains('259 € je Kind und Monat (2027: vorläufig 267 €)'));
      // Die Vorversion hält eine Schätzung mit der Abgabe und mit dem Jahresabschluss fest.
      expect(
        liesmich,
        contains('Die Schätzung der Steuer kennt keine Vorauszahlungen; trägst du in 1.9.0 eine '
            'Abgabe ein oder schließt du dort ein Jahr ab, hält es die Schätzung ohne sie fest, '
            'und 1.9.1 ändert sie danach nicht.'),
      );
      // Auch ohne Löschen verliert ein Beleg in der Vorversion seine Quelle.
      expect(
        liesmich,
        contains('ebenso ein Steuerbeleg, dessen Buchung du dort zur Umbuchung machst oder '
            'dessen Zahlung du einem Kredit zuordnest.'),
      );
    });

    test('das Thema zur Steuererklärung steht hinter dem Jahreswechsel, mit seinen Modulen', () {
      expect(hilfethemen, hasLength(15));
      expect(hilfethemen[6].titel, 'Zähler, Preise und Vorräte');
      expect(hilfethemen[7].titel, 'Wohnungen und Abrechnungen');
      expect(hilfethemen[7].module, [Modul.zaehler, Modul.termine]);
      expect(hilfethemen[9].titel, 'Jahreswechsel und Archiv');
      expect(hilfethemen[10].titel, 'Steuererklärung');
      expect(hilfethemen[10].module, [Modul.steuer, Modul.termine, Modul.zaehler]);
      expect(hilfethemen[11].titel, 'Vorauszahlungen ans Finanzamt');
      expect(hilfethemen[11].module, [Modul.steuer, Modul.termine, Modul.posten]);
      expect(hilfethemen[12].titel, 'Zuschüsse und bewilligte Leistungen');
      expect(hilfethemen[12].module, [Modul.zuschuesse, Modul.termine]);
      expect(hilfethemen[13].titel, 'Daten, Sicherung und Updates');
    });

    test('Vorauszahlungen und Zuschüsse haben alle Absätze in ihrer Reihenfolge', () {
      expect(hilfethemen[11].text.split('\n\n'), _vorauszahlungen);
      expect(hilfethemen[12].text.split('\n\n'), _zuschuesse);
    });

    test('was die Hilfe zu Zuschüssen und bewilligten Leistungen sagt, tut die App auch', () {
      final p2026 = {for (final p in steuerparameter2026) p.schluessel: p.wert};
      final p2027 = {for (final p in steuerparameter2027) p.schluessel: p.wert};
      String euro(double betrag) => '${betrag.round()}\u00A0€';

      // Kindergeld: gerechnet wird mit dem geplanten Betrag, gezahlt zunächst der geltende.
      expect(_zuKindergeld, contains('mit den geplanten ${euro(p2027['P_KiG']!)}.'));
      expect(_zuKindergeld, contains('zunächst werden ${euro(p2026['P_KiG']!)} gezahlt'));
      expect(_zuRiester, contains('statt ${euro(p2027['P_RiesterKind']!)}.'));

      // Wohngeld: ab 2027 der geltende Pauschbetrag, der geplante nur daneben.
      final regeln = Wohngeldregeln.fuer(Parametersatz(2027, p2027),
          zuletztBeschlossenerPauschbetrag: p2026['P_ANPausch']);
      expect(regeln.pauschbetrag, p2026['P_ANPausch']);
      expect(regeln.vorlaeufigerPauschbetrag, p2027['P_ANPausch']!);
      expect(regeln.vorlaeufigerPauschbetrag, greaterThan(p2026['P_ANPausch']!));
      expect(_zuWohngeld, contains('ab dem Planjahr $wohngeldNeuregelungAb nach den neuen'));
      expect(_zuWohngeld, contains('als „vorläufig“ gekennzeichnet'));

      // Der Termin zum Ende einer Bewilligung: Erinnerung, Ende, spätester Tag.
      final ende = DateTime.utc(2027, 6, 30);
      for (final art in [Bewilligungsart.wohngeld, Bewilligungsart.grundsicherungsgeld]) {
        expect(antragsfristen(art, ende).erinnerung, DateTime.utc(2027, 5), reason: art.name);
        expect(antragsfristen(art, ende).spaetestens, DateTime.utc(2027, 7, 31),
            reason: art.name);
      }
      expect(antragsfristen(Bewilligungsart.kinderzuschlag, ende).erinnerung,
          DateTime.utc(2027, 6));
      expect(antragsfristen(Bewilligungsart.grundsicherungAlter, ende).spaetestens, isNull);
    });

    test('kein Text der Hilfe enthält eine Lücke zum Ausfüllen', () {
      for (final text in [...hilfethemen.map((t) => '${t.titel}\n${t.text}'), hilfeUebertraege,
          hilfeKontenImPlan, hilfeKontenImAbschluss]) {
        for (final rest in ['[', ']', 'Platzhalter', 'TODO', '  ']) {
          expect(text, isNot(contains(rest)));
        }
      }
    });

    test('das Thema zur Steuererklärung hat alle Absätze in ihrer Reihenfolge', () {
      expect(hilfethemen[10].text.split('\n\n'), _erklaerung);
    });

    test('unter „Steuererklärung“ stehen Bescheid, Abgabe und § 35a mit ihren Vorbehalten', () {
      final text = hilfethemen[10].text;
      for (final begriff in [
        'Bescheid',
        'Abgabe',
        '§\u00A035a',
        'maßgeblich ist der Bescheid',
        'Maßgeblich ist die Rechtsbehelfsbelehrung',
        'die App sagt nicht, was günstiger ist',
        'kann trotzdem eine Abgabepflicht bestehen',
        'Das ist eine Annahme',
        'Regionale Feiertage kennt sie nicht',
      ]) {
        expect(text, contains(begriff));
      }
    });

    test('was die Hilfe zu Art, Vorschau und Nebenkosten sagt, tut die App auch', () {
      final text = hilfethemen[10].text;

      // Ohne jede Wahl gilt eine gemeinsame Erklärung, und zwar nicht als Annahme.
      Formergebnis form({required bool zusammen}) => steuerformFuer(
            festgehalten: null,
            zusammenveranlagung: zusammen,
            haushaltsform: '',
            person2Benutzt: true,
          );
      expect(form(zusammen: true), (form: Steuerform.zusammen, angenommen: false));
      expect(form(zusammen: false).angenommen, isTrue);
      expect(text, contains('Solange du nichts wählst, rechnet die App mit einer gemeinsamen'));

      // Eine offene Frist verlässt die Liste, die Erklärung bleibt offen.
      final frist = DateTime.utc(2027, 8, 2);
      bool inListe(DateTime stichtag) =>
          inVorschau(frist, stichtag: stichtag, horizontMonate: 12);
      expect(inListe(DateTime.utc(2027, 9, 1)), isTrue);
      expect(inListe(DateTime.utc(2027, 9, 2)), isFalse);
      expect(text, contains('und bis $rueckschauTage Tage danach'));

      // Ohne Zugang steht das Jahr nach dem Zeitraum erst zur Wahl, wenn es begonnen hat.
      List<int> jahre(int stichtagjahr) => steuerjahreZurWahl(
            von: DateTime.utc(2025),
            bis: DateTime.utc(2025, 12, 31),
            stichtagjahr: stichtagjahr,
          );
      expect(jahre(2025), [2025]);
      expect(jahre(2026), [2025, 2026]);
      expect(text, contains('oder, sobald es begonnen hat, das Jahr danach'));
    });

    test('kein Thema verneint die Pflicht zur Abgabe oder rät zu einer Art der Erklärung', () {
      for (final thema in hilfethemen) {
        final text = thema.text.toLowerCase();
        for (final falsch in ['keine pflicht', 'keine abgabepflicht', 'nicht abgeben musst',
            'lohnt sich', 'empfehl', 'besser gemeinsam', 'besser getrennt', 'hast anspruch',
            'senkt die schätzung', 'objekt', 'hauptwohnung', 'nicht umlagefähig',
            'fristgerecht', 'du musst', 'unzulässig']) {
          expect(text, isNot(contains(falsch)), reason: '${thema.titel}: $falsch');
        }
      }
    });

    test('zu Terminen, Zählern und Wohnungen heißt nichts „verspätet“', () {
      for (final thema in hilfethemen.sublist(5, 8)) {
        expect(thema.text.toLowerCase(), isNot(contains('verspätet')), reason: thema.titel);
      }
    });

    test('das Thema zu Wohnungen und Abrechnungen hat alle Absätze in ihrer Reihenfolge', () {
      expect(hilfethemen[7].text.split('\n\n'), _wohnungen);
      final zaehler = hilfethemen[6].text.split('\n\n');
      expect(zaehler, hasLength(4));
      expect(zaehler[1], endsWith('führst du als Vorrat mit Lieferungen und Bestand.'));
      expect(zaehler.sublist(2), [_zaAbrechnung, _zaTausch]);
    });

    test('die Rechtssätze der Hilfe gleichen denen im Modul', () {
      String ohneZwang(String text) => text.replaceAll('\u00A0', ' ');
      /// Der Text bis zum Ende des [n]-ten Satzes.
      String saetze(String text, int n) =>
          RegExp(r'[^.]+\.').allMatches(text).take(n).map((m) => m[0]!).join();
      final wohnungen = ohneZwang(hilfethemen[7].text);
      for (final satz in [
        textZugangsfrist,
        textEinwendungsfrist,
        saetze(textEinsicht, 1),
        textZeitraumZuLang,
        textArtZusammen,
        textQuote,
        saetze(textVerteilung, 1),
        textPauschale,
        textEinAuszug,
        textKabel,
        textBeschluss,
        textFaelligkeitHausgeld,
        saetze(textMerktermin, 1),
        'Ob eine Klage die Frist wahrt, beurteilt die App nicht.',
        'gemeint ist der Eingang bei Gericht',
      ]) {
        expect(wohnungen, contains(ohneZwang(satz)));
      }
      expect(wohnungen, contains('Beide Tage sind rechnerisch ermittelt, ohne Gewähr.'));
      expect(
        klagefristText(DateTime.utc(2027, 5, 20), stichtag: DateTime.utc(2027, 5, 21)),
        allOf(
          contains('gemeint ist der Eingang bei Gericht'),
          contains('Ob eine Klage die Frist wahrt, beurteilt die App nicht.'),
        ),
      );
      final steuer = ohneZwang(hilfethemen[10].text);
      expect(steuer, contains(ohneZwang(text35aHoechstbetrag)));
      expect(steuer, contains(ohneZwang(text35aGetragen)));
      for (final nutzung in [Wohnform.miete, Wohnform.eigentumswohnung]) {
        final text = steuerjahrText(nutzung);
        expect(steuer, contains(ohneZwang(text.substring(text.indexOf('Einmalige')))));
      }
      expect(hilfethemen[6].text, contains(standhinweisText));
    });

    test('„§“ und seine Zahl trennt kein Zeilenende, nur Knöpfe heißen wie im Modul', () {
      for (final thema in hilfethemen) {
        final ohneKnoepfe = thema.text
            .replaceAll('„§ 35a für … festhalten“', '')
            .replaceAll('„§ 35a festhalten“', '');
        expect(ohneKnoepfe, isNot(contains('§ ')), reason: thema.titel);
      }
    });

    test('was die Hilfe zu Anteil, § 35a und Einzug sagt, tut die App auch', () {
      Nebenkostenergebnis rechne(
        Wohnform nutzung,
        Umlageschluessel schluessel, {
        DateTime? nutzungVon,
        double? getragen,
      }) =>
          berechneNebenkosten(
            eckdaten: Eckdaten(
              wohnform: nutzung,
              von: DateTime.utc(2026),
              bis: DateTime.utc(2026, 12, 31),
              meaEigen: 87,
              meaGesamt: 1000,
              quote: 0.5,
              nutzungVon: nutzungVon,
              getragenHandwerker: getragen,
            ),
            positionen: [
              Kostenposition(
                kostenart: 'Wartung',
                umlagefaehig: true,
                schluessel: schluessel,
                kostenHaus: 10000,
                art35a: Paragraf35a.handwerker,
                anteil35a: 1,
              ),
            ],
            saetze: (jahr: 2027, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: const {}),
          );

      // 10.000 € × 87/1.000 × ½, bis ein selbst getragener Betrag dasteht.
      double betrag({double? getragen}) => rechne(
            Wohnform.eigentumswohnung,
            Umlageschluessel.miteigentumsanteile,
            getragen: getragen,
          ).betrag35a(Paragraf35a.handwerker);
      expect(betrag(), 435);
      expect(betrag(getragen: 100), 100);
      expect(_woAnteil, contains('rechnet die App zunächst mit beidem'));

      // Nach Verbrauch zählt voll, nur beim eigenen Haus wird nach der Zeit geteilt.
      double anteil(Wohnform nutzung) =>
          rechne(nutzung, Umlageschluessel.direkt, nutzungVon: DateTime.utc(2026, 7))
              .positionen
              .single
              .meinAnteil;
      expect(anteil(Wohnform.miete), 10000);
      expect(anteil(Wohnform.eigentumswohnung), 10000);
      expect(anteil(Wohnform.eigenheim), closeTo(10000 * 184 / 365, 0.005));
      expect(_woUmzug, contains('beim eigenen Haus wird dann alles aufgeteilt.'));
    });

    test('was die Hilfe zu Fristen und Rechnungen sagt, tut die App auch', () {
      DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
      final wohnungen = hilfethemen[7].text;
      final zugang = zugangsfrist(tag(2026, 12, 31));
      expect(zugang, (tag: tag(2027, 12, 31), werktag: null));
      expect(zugangsfrist(tag(2027, 2, 28)).tag, tag(2028, 2, 29));
      expect(wohnungen, contains('Zwölf Monate nach dem Ende des Zeitraums liegt der letzte Tag '
          'für den Zugang'));
      final einwendung = einwendungsfrist(tag(2027, 6, 15));
      expect(einwendung, (tag: tag(2028, 6, 15), werktag: null));
      expect(wohnungen, contains('Zwölf Monate nach dem Zugang liegt der letzte Tag für '
          'Einwendungen'));
      final klage = klagefristen(tag(2027, 5, 20));
      expect(klage, (klage: tag(2027, 6, 21), begruendung: tag(2027, 7, 20)));

      final strom = jahresrechnungslage(
        medium: 'Strom',
        istVorrat: false,
        abrechnungsbeginn: tag(2026, 1, 1),
        abgeschlossenAm: null,
        stichtag: tag(2027, 1, 15),
      )!;
      expect(strom.letzterTag, tag(2026, 12, 31));
      expect(strom.erwartetBis, tag(2027, 2, 11));
      expect(_termineNebenkosten, contains('mit dem Tag $tageBisRechnungStromGas Tage nach dem'));
      expect(_termineNebenkosten, contains('sind es $tageBisRechnungUebrige Tage'));
    });

    test('Termine, Zuschüsse und Jahreswechsel: die Sätze zu Erklärung und Bescheid', () {
      Hilfethema thema(String titel) => hilfethemen.singleWhere((t) => t.titel == titel);
      final termine = thema('Termine und Benachrichtigungen').text;
      expect(termine, contains(' $_fristenDerErklaerung\n\nEigene Termine können sich'));
      expect(termine.split('\n\n'), hasLength(7));
      expect(termine, isNot(contains('blättert')));
      expect(
        thema('Vermögen, Wohnen, Steuer und Vorsorge').text,
        contains('der Betrag, der gespeichert wird. $_sparzulage\n\n$_pflegebeitrag\n\n'
            '„Stand festhalten“'),
      );
      final jahreswechsel = thema('Jahreswechsel und Archiv').text;
      expect(jahreswechsel, contains('Werten zum Jahresende. $_vorlaeufigBis Nach dem Abschluss'));
      expect(jahreswechsel, isNot(contains('Steuer und Nebenkosten bleiben')));
      expect(jahreswechsel, isNot(contains('laut Bescheid oder Abrechnung')));
      expect(jahreswechsel, contains('Haken werden nicht mitgenommen. Posten aus einem '
          'Steuerbescheid schlägt sie nicht vor. Die Checkliste'));
    });

    testWidgets('das Thema zur Steuererklärung passt in 1100 × 700 und führt ins Modul Steuer',
        (tester) async {
      await starteApp(tester);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Steuererklärung'));
      expect(tester.takeException(), isNull);
      expect(find.text(hilfethemen[10].text), findsOneWidget);
      await _tippe(tester, find.widgetWithText(TextButton, Modul.steuer.titel));
      expect(_modul(tester), Modul.steuer);
      await beendeApp(tester);
    });

    for (final (index, ziel) in [(11, Modul.steuer), (12, Modul.zuschuesse)]) {
      testWidgets('„${hilfethemen[index].titel}“ passt in 1100 × 700 und führt ins Modul '
          '${ziel.titel}', (tester) async {
        await starteApp(tester);
        tester.view.physicalSize = const Size(1100, 700);
        await tester.pumpAndSettle();
        await _oeffneHilfe(tester);
        await _tippe(tester, find.text(hilfethemen[index].titel));
        expect(tester.takeException(), isNull);
        expect(find.text(hilfethemen[index].text), findsOneWidget);
        await _tippe(tester, find.widgetWithText(TextButton, ziel.titel));
        expect(_modul(tester), ziel);
        await beendeApp(tester);
      });
    }

    test('mit Anfangsstand kommen zu Auswerten und Jahreswechsel je ein Absatz', () {
      final auswerten = hilfethemen[4];
      final jahreswechsel = hilfethemen[9];
      expect(jahreswechsel.titel, 'Jahreswechsel und Archiv');
      expect(hilfeKontenImPlan, _kontenImPlan);
      expect(hilfeKontenImAbschluss, _kontenImAbschluss);
      for (final mehrere in [false, true]) {
        expect(hilfetext(auswerten, mehrereKonten: mehrere, kontoMitAnfangsstand: true),
            '${auswerten.text}\n\n$_kontenImPlan');
        expect(hilfetext(jahreswechsel, mehrereKonten: mehrere, kontoMitAnfangsstand: true),
            '${jahreswechsel.text}\n\n$_kontenImAbschluss');
        // Ohne Anfangsstand bleiben beide, wie sie waren.
        expect(hilfetext(auswerten, mehrereKonten: mehrere), auswerten.text);
        expect(hilfetext(jahreswechsel, mehrereKonten: mehrere, kontoMitAnfangsstand: false),
            jahreswechsel.text);
      }
      // Die übrigen Themen kümmert der Anfangsstand nicht; Buchen folgt nur der Zahl der Konten.
      for (final thema in hilfethemen.where(
          (t) => !identical(t, auswerten) && !identical(t, jahreswechsel))) {
        expect(
          hilfetext(thema, mehrereKonten: false, kontoMitAnfangsstand: true),
          thema.text,
          reason: thema.titel,
        );
      }
      expect(hilfetext(hilfethemen[2], mehrereKonten: true, kontoMitAnfangsstand: true),
          '${hilfethemen[2].text}\n\n$hilfeUebertraege');
      // Die Absätze der Konten stehen nicht schon in den Themen selbst.
      expect(auswerten.text, isNot(contains('Summe übernehmen …')));
      expect(jahreswechsel.text, isNot(contains('Summe der geführten Konten')));
    });

    testWidgets('ein Konto mit Anfangsstand: Auswerten und Jahreswechsel mit Absatz, in 1100 × 700',
        (tester) async {
      await starteApp(tester, vorbereiten: _mitAnfangsstand);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneHilfe(tester);

      await _tippe(tester, find.text(hilfethemen[4].titel));
      expect(tester.takeException(), isNull);
      expect(find.text('${hilfethemen[4].text}\n\n$_kontenImPlan'), findsOneWidget);
      expect(find.textContaining('„Summe übernehmen …“ öffnet den Dialog'), findsOneWidget);

      await _tippe(tester, find.text(hilfethemen[9].titel));
      expect(tester.takeException(), isNull);
      expect(find.text('${hilfethemen[9].text}\n\n$_kontenImAbschluss'), findsOneWidget);
      expect(find.textContaining('„Summe der geführten Konten“'), findsOneWidget);

      // Mit einem Konto bleibt das Thema zum Buchen ohne den Absatz zu Überträgen.
      await _tippe(tester, find.text(hilfethemen[2].titel));
      expect(find.text(hilfethemen[2].text), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Anfangsstand: Auswerten und Jahreswechsel wie bisher', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text(hilfethemen[4].titel));
      expect(find.text(hilfethemen[4].text), findsOneWidget);
      expect(find.textContaining('Summe übernehmen'), findsNothing);
      expect(find.textContaining('Kontostand (Prognose)'), findsNothing);

      await _tippe(tester, find.text(hilfethemen[9].titel));
      expect(find.text(hilfethemen[9].text), findsOneWidget);
      expect(find.textContaining('Summe der geführten Konten'), findsNothing);
      expect(find.textContaining('Anfangssaldo anpassen'), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Über die App und Daten', () {
    testWidgets('die Verweise führen ins Projekt auf GitHub', (tester) async {
      final system = _System();
      await starteApp(tester, ueberschreiben: system.anbieter);
      await _oeffneHilfe(tester);
      expect(find.textContaining('GNU General Public License (GPL), Version 3'), findsOneWidget);
      await _tippe(tester, find.text('Quelltext auf GitHub'));
      await _tippe(tester, find.text('Fehler melden oder Idee vorschlagen'));
      expect(system.adressen, [
        'https://github.com/pabsmk/finanzplanung',
        'https://github.com/pabsmk/finanzplanung/issues',
      ]);
      await beendeApp(tester);
    });

    testWidgets('der Lizenztext liegt der App bei', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      await _tippe(tester, find.text('Lizenztext (GPL 3.0)'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text('GNU General Public License, Version 3'), findsOneWidget);
      final text = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(text, contains('GNU GENERAL PUBLIC LICENSE'));
      expect(text, contains('Version 3, 29 June 2007'));
      await _tippe(tester, find.text('Schließen'));
      expect(find.byType(SelectableText), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Lizenzen der Pakete öffnen sich', (tester) async {
      await starteApp(tester);
      await _oeffneHilfe(tester);
      // Die Seite lädt die Lizenzen nach und dreht dabei einen Kreis – nicht abwarten.
      await tester.tap(find.text('Lizenzen der verwendeten Pakete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LicensePage), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der Ordner der Daten lässt sich öffnen und ändern', (tester) async {
      final system = _System();
      await starteApp(tester, ueberschreiben: system.anbieter);
      await _oeffneHilfe(tester);
      expect(find.text(testDatenordner), findsOneWidget);
      await _tippe(tester, find.text('Ordner öffnen'));
      expect(system.ordner, [testDatenordner]);

      await _tippe(tester, find.text('Speicherort ändern'));
      expect(find.text('Speicherort der Daten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(_modul(tester), Modul.hilfe);
      await beendeApp(tester);
    });
  });
}
