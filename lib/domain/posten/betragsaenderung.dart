import '../../core/excel/datum.dart';

/// Warum ein wiederkehrender Posten ab einem Monat keinen neuen Betrag
/// bekommen kann.
enum Aenderungshindernis {
  /// Der Monat liegt nicht nach dem Beginn des Postens – dann genügt es, den
  /// Betrag zu bearbeiten.
  nichtNachBeginn,

  /// Der Posten endet schon vor dem Monat.
  nachEnde,
}

/// Die Teilung, die ältere Versionen beim Ändern eines Betrags gespeichert
/// haben: Der bisherige Eintrag endet am Tag vor [beginnNeu], der neue
/// übernimmt ein späteres Ende. Die App teilt heute nicht mehr; die Teilung
/// bleibt als Maßstab für früher so geteilte Einträge.
typedef Betragsaenderung = ({DateTime endeBisher, DateTime beginnNeu, DateTime? endeNeu});

/// Der Tag, ab dem ein neuer Betrag gilt: der Erste des Monats von [tag]. Der
/// Jahresplan zählt einen Posten je Monat ganz – eine Änderung mitten im Monat
/// zählte den alten und den neuen Betrag doppelt.
DateTime aenderungstag(DateTime tag) => monatsanfang(tag);

/// Vorgabe für das Datum einer Betragsänderung: der Erste des Folgemonats.
DateTime naechsterAenderungstag(DateTime stichtag) => plusTage(eomonth(stichtag), 1);

/// Prüft, ob ein Posten mit [beginn] und [ende] ab dem Monat von [ab] einen
/// neuen Betrag bekommen kann; `null`, wenn nichts dagegen spricht.
Aenderungshindernis? pruefeBetragsaenderung({
  DateTime? beginn,
  DateTime? ende,
  required DateTime ab,
}) {
  final tag = aenderungstag(ab);
  if (beginn != null && !tag.isAfter(beginn)) return Aenderungshindernis.nichtNachBeginn;
  if (ende != null && tag.isAfter(ende)) return Aenderungshindernis.nachEnde;
  return null;
}

/// Teilt den Zeitraum eines Postens am Monat von [ab] so, wie ältere Versionen
/// es gespeichert haben.
Betragsaenderung teileZeitraum({DateTime? ende, required DateTime ab}) {
  final tag = aenderungstag(ab);
  return (endeBisher: plusTage(tag, -1), beginnNeu: tag, endeNeu: ende);
}
