/// Wörter und Sätze, die Einnahmen, Ausgaben und Verträge über ihren Verlauf
/// gleich sagen. [wort] ist jeweils „Betrag“ oder „Beitrag“.
library;

import '../../core/format.dart';
import '../../domain/verlauf/verlauf.dart';

/// Steht, solange Änderungen an einem Eintrag noch nicht gespeichert sind,
/// an der Stelle einer Aktion, die mit den gespeicherten Werten rechnet.
const String erstSpeichernText = 'Speichere zuerst deine Änderungen.';

/// „Betrag ändern ab …“ bzw. „Beitrag ändern ab …“.
String aenderungAktion(String wort) => '$wort ändern ab …';

/// „Betragsänderung“ bzw. „Beitragsänderungen“.
String aenderungWort(String wort, {bool mehrzahl = false}) =>
    mehrzahl ? '${wort}sänderungen' : '${wort}sänderung';

/// Warum sich das Intervall nicht ändern lässt.
String intervallSperre(String wort) =>
    'Solange es ${aenderungWort(wort, mehrzahl: true)} gibt, bleibt das Intervall fest.';

/// Zweite Zeile unter dem Betrag in den Listen: „ab 02/2027: 255,00 €“.
String naechsteAenderungText(Stand<double> stand) =>
    'ab ${monatText(stand.gueltigAb)}: ${euro(stand.wert)}';

/// Gründe für die Rückfrage, wenn ein neuer Beginn oder ein neues Ende
/// Änderungen aus der Laufzeit schiebt ([neuRuhend]) oder wieder hineinholt
/// ([wiederWirksam]); je ein Absatz, leer, wenn beide 0 sind.
List<String> ruhendGruende(String wort, {required int neuRuhend, required int wiederWirksam}) => [
      if (neuRuhend == 1)
        '1 ${aenderungWort(wort)} liegt dann am oder vor dem Beginn oder nach dem Ende. Sie '
            'bleibt gespeichert, zählt aber nicht, solange Beginn und Ende so bleiben.'
      else if (neuRuhend > 1)
        '$neuRuhend ${aenderungWort(wort, mehrzahl: true)} liegen dann am oder vor dem Beginn '
            'oder nach dem Ende. Sie bleiben gespeichert, zählen aber nicht, solange Beginn und '
            'Ende so bleiben.',
      if (wiederWirksam == 1)
        '1 ${aenderungWort(wort)}, die bisher nicht zählte, zählt dann wieder.'
      else if (wiederWirksam > 1)
        '$wiederWirksam ${aenderungWort(wort, mehrzahl: true)}, die bisher nicht zählten, '
            'zählen dann wieder.',
    ];
