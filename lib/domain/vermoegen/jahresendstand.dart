/// Der festgehaltene Stand zum Monatsende und der Stand zum 31.12. des
/// Planjahrs, den die App von selbst festhält.
library;

import '../../core/excel/datum.dart';
import 'vermoegen.dart';

/// Die Werte eines Stands, die aus Positionen und Sparzielen kommen. `null`
/// heißt: Es gibt nichts, woraus sich der Wert ergäbe.
typedef Standwerte = ({
  double vermoegen,
  double liquide,
  double? kontostand,
  double? sparziele,
});

/// Die Werte von jetzt: Summe aller [positionen], davon die liquiden, die der
/// Art [artGirokonto] als Kontostand und die [bereitsGespart] der Sparziele.
/// Ohne Girokonto bzw. ohne Sparziel bleibt der Wert leer – 0 hieße, es sei
/// nichts darauf.
Standwerte standwerte({
  required Iterable<Vermoegenswert> positionen,
  required Iterable<double> bereitsGespart,
  required String artGirokonto,
}) {
  double summe(Iterable<Vermoegenswert> auswahl) => auswahl.fold(0, (s, p) => s + p.stand);
  final girokonten = positionen.where((p) => p.art == artGirokonto);
  return (
    vermoegen: summe(positionen),
    liquide: summe(positionen.where((p) => p.liquide)),
    kontostand: girokonten.isEmpty ? null : summe(girokonten),
    sparziele: bereitsGespart.isEmpty ? null : bereitsGespart.fold<double>(0, (s, b) => s + b),
  );
}

/// Monatsende, das „Stand festhalten“ vorschlägt: am letzten Tag eines Monats
/// dieser Monat – der Tag ist dann schon das Monatsende –, sonst der Vormonat.
DateTime vorgeschlagenesMonatsende(DateTime stichtag) {
  final tag = nurDatum(stichtag);
  final ende = eomonth(tag);
  return tag == ende ? ende : eomonth(tag, -1);
}

/// Ob für [monatsende] ein Stand festgehalten werden darf: höchstens zum Ende
/// des laufenden Monats – für später gibt es noch nichts festzuhalten.
bool monatsendeZulaessig(DateTime monatsende, DateTime stichtag) =>
    !eomonth(monatsende).isAfter(eomonth(stichtag));

/// Tag, zu dem die Schulden eines Stands gerechnet werden: das Ende seines
/// Monats, höchstens der [stichtag]. Zahlungen danach kennt die App noch nicht.
DateTime schuldentag(DateTime monatsende, DateTime stichtag) {
  final ende = eomonth(monatsende);
  final tag = nurDatum(stichtag);
  return ende.isAfter(tag) ? tag : ende;
}

/// Der 31.12. des Jahres [jahr] – der Monat des Stands zum Jahresende.
DateTime jahresende(int jahr) => DateTime.utc(jahr, 12, 31);

/// Woran die App zum Jahresende erinnert.
enum Jahresendlage {
  /// Nichts – vor dem 31.12., ohne etwas festzuhalten oder mit geprüftem Stand.
  keine,

  /// Für den 31.12. des Planjahrs ist noch kein Stand festgehalten.
  festhalten,

  /// Die App hat den Stand zum 31.12. selbst festgehalten; er ist noch nicht
  /// geprüft.
  pruefen,
}

/// Was die Lage vom Stand zum 31.12. des Planjahrs wissen muss; `null` als
/// ganzes: Es gibt keinen.
typedef Dezemberstand = ({DateTime? automatischAm});

/// Die Lage zum Jahresende am [stichtag].
///
/// Erinnert wird vom 31.12. des [planjahr]s an bis zum Ende des Jahres danach
/// – mit dem Jahresabschluss rückt das Planjahr vor, und die Erinnerung endet
/// von selbst. Liegt das Planjahr weiter zurück, passen die Werte von heute
/// nicht mehr zu jenem Jahresende. Ohne Position, Kredit oder Sparziel
/// ([etwasFestzuhalten]) gibt es nichts zu erinnern. Ebenso wenig, wenn das
/// Planjahr schon abgeschlossen ist ([planjahrAbgeschlossen]) – etwa weil es
/// in den Einstellungen auf ein früheres Jahr zurückgestellt wurde: Was dann
/// festzuhalten wäre, gehört zu einem Jahr, das längst archiviert ist.
Jahresendlage jahresendlage({
  required DateTime stichtag,
  required int planjahr,
  required Dezemberstand? dezemberstand,
  required bool etwasFestzuhalten,
  required bool planjahrAbgeschlossen,
}) {
  final tag = nurDatum(stichtag);
  if (!etwasFestzuhalten || planjahrAbgeschlossen) return Jahresendlage.keine;
  if (tag.isBefore(jahresende(planjahr)) || tag.year > planjahr + 1) {
    return Jahresendlage.keine;
  }
  if (dezemberstand == null) return Jahresendlage.festhalten;
  return dezemberstand.automatischAm == null ? Jahresendlage.keine : Jahresendlage.pruefen;
}

/// Ob die App den Stand zum 31.12. des [planjahr]s jetzt von selbst festhält:
/// im Jahr direkt danach, wenn sie sich das Planjahr noch nicht gemerkt hat
/// ([gemerktesJahr], siehe [gemerktesJahrAus]) und es etwas festzuhalten gibt.
/// Am 31.12. selbst ist das Jahr noch nicht zu Ende – dann erinnert sie nur.
/// Für ein abgeschlossenes Planjahr ([planjahrAbgeschlossen]) nie: Die Werte
/// von heute gehören nicht zum Ende eines Jahres, das schon archiviert ist.
bool jahresendstandFaellig({
  required DateTime stichtag,
  required int planjahr,
  required int? gemerktesJahr,
  required bool etwasFestzuhalten,
  required bool planjahrAbgeschlossen,
}) =>
    etwasFestzuhalten &&
    !planjahrAbgeschlossen &&
    stichtag.year == planjahr + 1 &&
    gemerktesJahr != planjahr;

/// Das gemerkte Jahr aus dem Text der Einstellung; `null`, wenn keines.
int? gemerktesJahrAus(String? text) => int.tryParse(text?.trim() ?? '');
