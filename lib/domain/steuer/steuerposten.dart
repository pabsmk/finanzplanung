import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../jahresplan/einmalige_posten.dart';
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;

/// Name des einmaligen Postens zu einem Steuerbescheid. Das [ergebnis] trägt
/// das Vorzeichen des Bescheids: Erstattung +, Nachzahlung −. [name] steht nur
/// bei zwei Erklärungen dabei.
String steuerpostenname({
  required int steuerjahr,
  required double ergebnis,
  String? name,
}) =>
    '${ergebnis < 0 ? 'Steuernachzahlung' : 'Steuererstattung'} $steuerjahr'
    '${name == null ? '' : ' – $name'}';

/// „Erstattung 812,40 €“, „Nachzahlung 120,00 €“ oder bei 0 €, dass es keines von
/// beiden ist.
String ergebnistext(double ergebnis) => switch (centVon(ergebnis).sign) {
      0 => 'weder Erstattung noch Nachzahlung',
      1 => 'Erstattung ${euro(ergebnis)}',
      _ => 'Nachzahlung ${euro(ergebnis.abs())}',
    };

/// So beginnt die Quelle jedes Postens, den die App zu einem Bescheid anlegt.
const _quellenanfang = 'Steuerbescheid vom ';

/// Quelle des einmaligen Postens zu einem Steuerbescheid.
String steuerpostenquelle(DateTime bescheidVom) => '$_quellenanfang${datumText(bescheidVom)}';

/// Ob die App den Posten mit dieser [quelle] zu einem Bescheid angelegt hat.
/// Ein Posten, den der Nutzer selbst angelegt und nur verknüpft hat, trägt
/// eine andere oder keine.
bool vomBescheidAngelegt(String? quelle) => quelle != null && quelle.startsWith(_quellenanfang);

/// Ob ein vorhandener einmaliger Posten vermutlich schon das [ergebnis] des
/// Bescheids meint, damit der Betrag nicht doppelt im Plan steht.
///
/// Das Vorzeichen muss stimmen. Dazu passt entweder der Betrag auf den Cent bei
/// einer Fälligkeit ab dem Jahr des Bescheids, oder der Name enthält „steuer“
/// und das Steuerjahr. Ein Posten mit beschädigtem Betrag passt zu keinem Ergebnis.
bool aehnlicherSteuerposten({
  required int steuerjahr,
  required DateTime bescheidVom,
  required double ergebnis,
  required String postenname,
  required double betrag,
  required DateTime? faelligAm,
}) {
  if (!istGueltigerBetrag(betrag)) return false;
  final soll = centVon(ergebnis);
  final ist = centVon(betrag);
  if (soll == 0 || soll.sign != ist.sign) return false;
  if (soll == ist && faelligAm != null && faelligAm.year >= bescheidVom.year) return true;
  final name = postenname.toLowerCase();
  return name.contains('steuer') && name.contains('$steuerjahr');
}

/// Ob der einmalige Posten die Nachzahlung laut Bescheid abdeckt; dann braucht
/// sie keinen eigenen Termin.
///
/// Bezahlt deckt er sie, wenn mindestens so viel gezahlt ist. Unbezahlt muss er
/// im Plan berücksichtigt sein, denselben Betrag tragen und spätestens am
/// [zahltag] fällig sein: Ein zu später oder zu kleiner Posten darf die
/// Zahlungsfrist nicht verdecken. [frueher] heißt, dass der Posten ohne Haken
/// als erledigt gilt ([Postenzustand.frueher]). Ohne Nachzahlung gibt es nichts
/// zu decken, und ein beschädigter Betrag deckt nichts.
bool postenDecktNachzahlung({
  required double ergebnis,
  required DateTime zahltag,
  required double betrag,
  required double? istBetrag,
  required DateTime? bezahltAm,
  required DateTime? faelligAm,
  required bool beruecksichtigen,
  required bool frueher,
}) {
  final soll = centVon(ergebnis);
  if (soll >= 0) return false;
  if (bezahltAm != null) {
    // Beide Beträge sind negativ: Mehr gezahlt heißt kleiner.
    final gezahlt = wirksamerBetrag(betrag: betrag, bezahltAm: bezahltAm, istBetrag: istBetrag);
    return istGueltigerBetrag(gezahlt) && centVon(gezahlt) <= soll;
  }
  return beruecksichtigen &&
      !frueher &&
      istGueltigerBetrag(betrag) &&
      centVon(betrag) == soll &&
      faelligAm != null &&
      !nurDatum(faelligAm).isAfter(nurDatum(zahltag));
}
