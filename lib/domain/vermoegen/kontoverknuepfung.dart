/// Vermögenspositionen, die mit einem geführten Konto verknüpft sind.
///
/// Eine Position kann ein Konto nennen. Die App schreibt daraus nichts fort;
/// sie bietet nur an, den Stand laut Bank zu übernehmen, und markiert eine
/// Position, deren Konto einen neueren Stand kennt. Die Datei hängt weder von
/// drift noch von der Datenbank ab.
library;

import '../../core/excel/datum.dart';
import '../konten/konten.dart' show kontoartKreditkarte;
import '../konten/kontostand.dart';

/// Was die Verknüpfung von einem Konto braucht: [art] ist ein Wert aus
/// `kontoarten`; [anfang] ist `null`, solange Anfangsstand oder Anfangsdatum
/// fehlen; [geschlossenAm] ist `null` bei einem offenen Konto.
typedef Positionskonto = ({
  int id,
  String art,
  int position,
  DateTime? geschlossenAm,
  Kontoanfang? anfang,
});

/// Eine Vermögensposition mit dem Konto, das sie nennt; [kontoId] ist `null`
/// ohne Verknüpfung.
typedef Positionsverweis = ({int id, int? kontoId});

/// Die Konten, die die Position [eigenePositionId] nennen kann, geordnet nach
/// (position, id) wie in der Kontenliste; bei einer neuen Position ist
/// [eigenePositionId] `null`.
///
/// Wählbar ist ein offenes Konto, das keine Kreditkarte ist und mit keiner
/// anderen der [positionen] verknüpft ist. Ein Konto gehört zu genau einer
/// Position, sonst stünde sein Stand doppelt im Vermögen. Eine Kreditkarte
/// steht meist im Minus, und negative Stände kennt das Vermögen nicht. Ob das
/// Konto einen Anfangsstand hat, spielt für die Wahl keine Rolle.
List<Positionskonto> waehlbareKonten(
  Iterable<Positionskonto> konten,
  Iterable<Positionsverweis> positionen,
  int? eigenePositionId,
) {
  final vergeben = {
    for (final p in positionen)
      if (p.id != eigenePositionId && p.kontoId != null) p.kontoId!,
  };
  return [
    for (final k in konten)
      if (k.geschlossenAm == null && k.art != kontoartKreditkarte && !vergeben.contains(k.id))
        k,
  ]..sort((a, b) {
      final p = a.position.compareTo(b.position);
      return p != 0 ? p : a.id.compareTo(b.id);
    });
}

/// Ob der Positionsdialog das Feld „Geführtes Konto“ zeigt: wenn eines der
/// [waehlbar]en Konten (aus [waehlbareKonten]) einen Anfangsstand mit Betrag
/// und Datum hat oder die Position schon ein Konto nennt ([kontoId]).
///
/// Ohne Anfangsstand kennt die App keinen Stand, den die Position übernehmen
/// könnte; das Feld bliebe ohne Nutzen. Eine bestehende Verknüpfung bleibt
/// dagegen immer sichtbar, damit sie sich lösen lässt.
bool feldSichtbar(Iterable<Positionskonto> waehlbar, int? kontoId) =>
    kontoId != null || waehlbar.any((k) => k.anfang != null);

/// Ob der Stand laut Bank des verknüpften Kontos neuer ist als der Stand der
/// Position: wenn es einen gibt ([letzter]) und „Stand per“ ([standPer]) leer
/// ist oder vor seinem Tag liegt. Am selben Tag ist er nicht neuer, auch wenn
/// der Betrag abweicht; bei neuerem Tag ist er es, auch bei gleichem Betrag.
///
/// [letzter] ist das Ergebnis von [letzterStandLautBank] mit dem Stichtag als
/// `bis`: Ein Stand nach dem Stichtag – ein künftiger Anfangsstand oder ein im
/// Voraus eingetragener Abgleich – darf nichts als neuer melden.
bool kontostandNeuer(DateTime? standPer, ({DateTime tag, double stand})? letzter) {
  if (letzter == null) return false;
  return standPer == null || nurDatum(letzter.tag).isAfter(nurDatum(standPer));
}

/// Ob der Positionsdialog den Stand laut Bank des gewählten Kontos zur
/// Übernahme anbietet. [standText] und [standPerText] sind die Einträge der
/// Felder „Stand“ und „Stand per“, [standPer] das daraus gelesene Datum
/// (`null`, wenn das Feld leer oder unlesbar ist), [letzter] der Stand laut
/// Bank wie bei [kontostandNeuer].
///
/// Ohne Stand laut Bank gibt es nichts anzubieten. Ist „Stand“ leer – nur
/// Leerzeichen zählen als leer, ein unlesbarer Eintrag nicht –, bietet der
/// Dialog den Stand immer an, gleich was in „Stand per“ steht: Eine neue
/// Position steht dort schon auf dem Stichtag, und ein Stand laut Bank bis
/// zum Stichtag wäre sonst nie neuer – gerade dann, wenn ein Konto erst als
/// Position angelegt wird. Mit einem Eintrag in „Stand“ zählt dagegen nur ein
/// neuerer Stand nach [kontostandNeuer]; ein halb getipptes Datum in „Stand
/// per“ zeigt dann nichts. Ein negativer Stand gilt auch als angeboten – der
/// Dialog nennt dann nur den Grund, warum er sich nicht übernehmen lässt.
bool standAnbieten({
  required String standText,
  required String standPerText,
  required DateTime? standPer,
  required ({DateTime tag, double stand})? letzter,
}) {
  if (letzter == null) return false;
  if (standText.trim().isEmpty) return true;
  if (standPerText.trim().isNotEmpty && standPer == null) return false;
  return kontostandNeuer(standPer, letzter);
}
