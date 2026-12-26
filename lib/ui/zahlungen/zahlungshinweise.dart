import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart' show zahlungsartSondertilgung;
import '../../domain/konten/konten.dart' show kontoVon;
import '../../domain/konten/kontostand.dart' show centVon, istGueltigerBetrag;
import '../widgets/archivhinweis.dart';
import '../widgets/status_chip.dart' show StatusTyp;

/// Was eine geänderte Zahlung nicht von selbst nachzieht: die archivierten
/// Jahre (Spalte `jahr` der Tabelle `jahre`) und die festgehaltenen
/// Monatsstände (`vermoegensstaende.monat`, Monatsenden), beide aufsteigend.
typedef Festgehalten = ({List<int> jahre, List<DateTime> staende});

/// Ein Hinweisband im Dialog „Zahlung bearbeiten“.
typedef Zahlungsband = ({StatusTyp typ, String text});

/// Der Stand einer Zahlung, wie er gespeichert ist oder im Dialog steht.
/// [kredit] ist bei Vertragszahlungen und bei einem fehlenden Kredit `null`.
typedef Zahlungswerte = ({DateTime datum, double betrag, String zahlungsart, KreditZeile? kredit});

const importsatzAendern = 'Liest du den Kontoauszug mit dieser Zahlung noch einmal ein, erscheint '
    'die ursprüngliche Buchung wieder als neu – Datum oder Betrag stimmen dann nicht mehr überein.';
const importsatzLoeschen = 'Liest du einen Kontoauszug mit dieser Zahlung noch einmal ein, '
    'erscheint die Buchung wieder als neu.';

const _abhilfe =
    'Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu berechnen“.';
const _abhilfeSchulden = '$_abhilfe Für die Schulden halte vorher den Stand zum 31.12. unter '
    '„Vermögen & Sparziele“ neu fest und setze beim Neuberechnen den Haken „Vermögen und '
    'Schulden aus dem Stand …“.';

String _standsatz(DateTime monat) => 'Festgehaltene Monatsstände ab dem ${datumText(monat)} '
    'ändern sich dadurch nicht – halte sie unter „Vermögen & Sparziele“ neu fest, wenn ihre '
    'Schulden die Korrektur enthalten sollen.';

bool _tagAnders(DateTime a, DateTime b) =>
    a.year != b.year || a.month != b.month || a.day != b.day;

/// Ob [neu] aus dem Betragsfeld vom Betrag [gespeichert] abweicht. Verglichen
/// wird in ganzen Cent: Mehr Stellen zeigt das Feld nicht. Unverändert ist auch,
/// womit das Feld vorbelegt war – die Anzeige rundet einen halben Cent mitunter
/// anders als [centVon]. Ein beschädigter Betrag weicht immer ab.
bool betragAnders(double gespeichert, double neu) =>
    !istGueltigerBetrag(gespeichert) ||
    !istGueltigerBetrag(neu) ||
    (centVon(neu) != centVon(gespeichert) && neu != zahlAusText(zahlText(gespeichert)));

/// Ein anderer Kalendertag (die Uhrzeit zählt nicht) oder ein anderer
/// Cent-Betrag: Ein erneut eingelesener Kontoauszug erkennt die Buchung dann
/// nicht mehr als erfasst.
bool importAnders(Zahlungswerte alt, Zahlungswerte neu) =>
    _tagAnders(alt.datum, neu.datum) || betragAnders(alt.betrag, neu.betrag);

/// Zählt die Zahlung in der Restschuld des Kredits? Nie bei gelöschtem Kredit
/// oder einem Datum nach [stichtag]. Ohne „Zahlungen erfasst ab“ zählen nur
/// Sondertilgungen, mit ihm jede Zahlung ab diesem Tag – wie in der
/// Kreditrechnung.
bool zaehltFuerRestschuld(
    KreditZeile? kredit, String zahlungsart, DateTime datum, DateTime stichtag) {
  if (kredit == null) return false;
  final tag = nurDatum(datum);
  if (tag.isAfter(nurDatum(stichtag))) return false;
  final erfasstAb = kredit.erfasstAb;
  if (erfasstAb == null) return zahlungsart == zahlungsartSondertilgung;
  return !tag.isBefore(nurDatum(erfasstAb));
}

/// Ändert der Übergang von [alt] zu [neu] eine Restschuld? Ja, wenn die
/// Zahlung nur auf einer Seite zählt, oder wenn sie auf beiden zählt und
/// Kredit, Tag oder Cent-Betrag wechseln.
bool wirktAufRestschuld(Zahlungswerte alt, Zahlungswerte neu, DateTime stichtag) {
  final zaehltAlt = zaehltFuerRestschuld(alt.kredit, alt.zahlungsart, alt.datum, stichtag);
  final zaehltNeu = zaehltFuerRestschuld(neu.kredit, neu.zahlungsart, neu.datum, stichtag);
  if (zaehltAlt != zaehltNeu) return true;
  return zaehltAlt &&
      (alt.kredit!.id != neu.kredit!.id ||
          _tagAnders(alt.datum, neu.datum) ||
          betragAnders(alt.betrag, neu.betrag));
}

/// Die Hinweisbänder für „Zahlung bearbeiten“, in dieser Reihenfolge: erneuter
/// Kontoimport (Info), Festgehaltenes (Warnung), Wirkung der Art (Info, nur
/// beim Kredit).
///
/// [alt] kommt aus der gespeicherten Zahlung, ihr Kredit ist der gleichen
/// Namens oder `null`. [neu] kommt aus dem Formular; ein unlesbares Datum oder
/// ein unlesbarer Betrag steht dort mit dem Wert von [alt].
///
/// Festgehaltenes nennt das Band nur, wenn die Änderung eine Rechnung
/// betrifft: beim Vertrag ein anderer Tag oder Cent-Betrag, beim Kredit dazu
/// jede Wirkung auf die Restschuld.
///
/// [imVerlauf]: Die Zahlung steht im Importverlauf. Ein erneut eingelesener
/// Auszug erkennt sie dann auch mit anderem Tag oder Betrag, das Band zum
/// erneuten Kontoimport entfällt.
List<Zahlungsband> zahlungsbaender({
  required bool kredit,
  required Zahlungswerte alt,
  required Zahlungswerte neu,
  required Festgehalten festgehalten,
  required DateTime stichtag,
  bool imVerlauf = false,
}) {
  final anders = importAnders(alt, neu);
  final wirkt = kredit && wirktAufRestschuld(alt, neu, stichtag);
  final festgehaltenText = anders || wirkt
      ? festhaltetext(
          daten: [alt.datum, neu.datum], restschuld: wirkt, festgehalten: festgehalten)
      : null;
  final art = kredit ? artsatz(bisherArt: alt.zahlungsart, neu: neu, stichtag: stichtag) : null;
  return [
    if (anders && !imVerlauf) (typ: StatusTyp.info, text: importsatzAendern),
    if (festgehaltenText != null) (typ: StatusTyp.warnung, text: festgehaltenText),
    if (art != null) (typ: StatusTyp.info, text: art),
  ];
}

/// Der Satz zur Wirkung der Art einer Kreditzahlung; `null`, wenn die Art
/// gleich bleibt oder kein Kredit gewählt ist. Vorrang hat ein Datum vor
/// „Zahlungen erfasst ab“, dann eines nach dem heutigen Tag.
String? artsatz({
  required String bisherArt,
  required Zahlungswerte neu,
  required DateTime stichtag,
}) {
  final kredit = neu.kredit;
  if (neu.zahlungsart == bisherArt || kredit == null) return null;
  final erfasstAb = kredit.erfasstAb;
  final tag = nurDatum(neu.datum);
  final sondertilgung = neu.zahlungsart == zahlungsartSondertilgung;
  if (erfasstAb != null && tag.isBefore(nurDatum(erfasstAb))) {
    return 'Die Zahlung liegt vor „Zahlungen erfasst ab“ (${datumText(erfasstAb)}): Sie zählt '
        'weder für die Raten noch für die Restschuld. Die Art bestimmt nur, ob sie im Budget '
        'unter „Kreditraten“ steht.';
  }
  if (tag.isAfter(nurDatum(stichtag))) {
    return 'Die Zahlung liegt nach dem heutigen Tag: Für Raten und Restschuld zählt sie erst ab '
        'ihrem Datum. Die Art bestimmt, ob sie im Budget unter „Kreditraten“ steht.';
  }
  if (erfasstAb == null) {
    return sondertilgung
        ? 'Als Sondertilgung senkt die Zahlung ab ihrem Datum die Restschuld zusätzlich zu den '
            'geplanten Raten und zählt im Budget nicht mehr.'
        : 'Als Rate senkt die Zahlung die Restschuld nicht mehr – ohne „Zahlungen erfasst ab“ '
            'rechnet der Kredit die Raten nach Plan –, und im Budget steht sie unter '
            '„Kreditraten“.';
  }
  return sondertilgung
      ? 'Als Sondertilgung zählt die Zahlung nicht mehr als Rate – der Kredit kann dann eine '
          'fehlende Rate melden –, und im Budget zählt sie nicht mehr. Die Restschuld bleibt '
          'gleich.'
      : 'Als Rate zählt die Zahlung für die Raten statt als Sondertilgung, und im Budget steht '
          'sie unter „Kreditraten“. Die Restschuld bleibt gleich.';
}

/// Was eine Änderung an Zahlungen mit den [daten] nicht nachzieht, mit
/// Leerzeichen verbunden; `null`, wenn nichts davon zutrifft. Einzige Quelle
/// für das Warnband im Dialog „Zahlung bearbeiten“ und in der Rückfrage
/// „Zahlung löschen?“.
///
/// Mit [restschuld] nennt der Text festgehaltene Monatsstände ab dem
/// frühesten der [daten], und die Abhilfe für abgeschlossene Jahre erklärt
/// auch die Schulden. Als abgeschlossen zählen nur die Jahre der [daten]
/// selbst, nicht die dazwischen.
String? festhaltetext({
  required List<DateTime> daten,
  required bool restschuld,
  required Festgehalten festgehalten,
}) {
  final teile = <String>[];
  if (restschuld && daten.isNotEmpty) {
    final frueheste = daten.map(nurDatum).reduce((a, b) => a.isBefore(b) ? a : b);
    final betroffen = [
      for (final monat in festgehalten.staende)
        if (!nurDatum(monat).isBefore(frueheste)) nurDatum(monat),
    ];
    if (betroffen.isNotEmpty) {
      teile.add(_standsatz(betroffen.reduce((a, b) => a.isBefore(b) ? a : b)));
    }
  }
  final jahre = {
    for (final datum in daten)
      if (festgehalten.jahre.contains(datum.year)) datum.year,
  }.toList()
    ..sort();
  final jahrsatz = archivsatz(jahre);
  if (jahrsatz != null) {
    teile.add('$jahrsatz ${restschuld ? _abhilfeSchulden : _abhilfe}');
  }
  return teile.isEmpty ? null : teile.join(' ');
}

/// Text der Rückfrage „Zahlung löschen?“: welche Zahlung gelöscht wird und
/// was ein erneuter Kontoimport dann tut – ohne Absätze.
String loeschtext(ZahlungZeile bisher) =>
    'Die Zahlung vom ${datumText(bisher.datum)} über ${euro(bisher.betrag)} auf '
    '„${bisher.zuordnung}“ wird gelöscht. $importsatzLoeschen';

/// Die Sätze zu den Konten beim Löschen eines Vertrags oder Kredits: je Konto
/// mit Anfangsstand, wie viele der [zahlungen] aus seinem Kontostand
/// verschwinden; `null`, wenn keine. [zahlungen] sind genau die Zahlungen,
/// die das Löschen mitnimmt, [bestand] das Konto aus der Umstellung. Eine
/// Zahlung vor dem Anfangsdatum zählt nicht zum Kontostand und fehlt hier.
String? kontosatzLoeschen({
  required List<ZahlungZeile> zahlungen,
  required List<KontoZeile> konten,
  required int? bestand,
}) {
  final saetze = <String>[];
  for (final k in konten) {
    final am = k.anfangsstandAm;
    if (k.anfangsstand == null || am == null) continue;
    final anfang = nurDatum(am);
    final n = zahlungen.where((z) {
      final konto = bestand == null ? z.kontoId : kontoVon(z.kontoId, bestand);
      return konto == k.id && !nurDatum(z.datum).isBefore(anfang);
    }).length;
    if (n == 0) continue;
    saetze.add(n == 1
        ? 'Seine Zahlung verschwindet auch aus dem Kontostand von „${k.name}“.'
        : 'Seine ${ganzzahlText(n)} Zahlungen verschwinden auch aus dem Kontostand von '
            '„${k.name}“.');
  }
  return saetze.isEmpty ? null : saetze.join(' ');
}
