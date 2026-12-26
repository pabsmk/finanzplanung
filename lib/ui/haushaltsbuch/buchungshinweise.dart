import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/buchungen_repository.dart' show kontovorzeichen;
import '../../data/db/datenbank.dart';
import '../../domain/konten/kontostand.dart';
import '../zahlungen/zahlungshinweise.dart' show Festgehalten, betragAnders, festhaltetext;
import 'konten_anbieter.dart' show Kontostandinfo;

bool _tagAnders(DateTime a, DateTime b) =>
    a.year != b.year || a.month != b.month || a.day != b.day;

/// Der Text des Warnbands „abgeschlossenes Jahr“ im Buchungsdialog; `null`, wenn keins nötig ist.
///
/// [bisher] ist die gespeicherte Buchung (`null` bei „Neue Buchung“). [datum] und
/// [betrag] kommen aus den Feldern; `null` heißt leer oder unlesbar. [typ] ist der
/// gewählte Typ. [festgehalten] liefert `festgehaltenProvider`.
///
/// Beim Bearbeiten warnt das Band erst, wenn sich etwas ändert, das in die
/// archivierten Summen eingeht: Kalendertag, Cent-Betrag oder Typ.
/// Beschreibung und Kategorie zählen nicht. Ein unlesbares Feld zählt mit dem
/// gespeicherten Wert.
String? buchungsarchivtext({
  required BuchungZeile? bisher,
  required DateTime? datum,
  required double? betrag,
  required String typ,
  required Festgehalten festgehalten,
}) {
  if (bisher == null) {
    if (datum == null) return null;
    return festhaltetext(daten: [datum], restschuld: false, festgehalten: festgehalten);
  }
  final neuDatum = datum ?? bisher.datum;
  final neuBetrag = betrag ?? bisher.betrag;
  final anders = _tagAnders(bisher.datum, neuDatum) ||
      betragAnders(bisher.betrag, neuBetrag) ||
      typ != bisher.typ;
  if (!anders) return null;
  return festhaltetext(
    daten: [bisher.datum, neuDatum],
    restschuld: false,
    festgehalten: festgehalten,
  );
}

/// Eine Seite einer Änderung: Konto, Tag und Betrag mit Kontovorzeichen.
typedef Kontoseite = ({int kontoId, DateTime datum, double betrag});

/// Die Konten mit stimmendem Abgleich unter [kontoIds], nach (position, id),
/// jeweils mit ihrem abgestimmten Zeitraum. Ein Konto ohne Anfangsstand oder
/// ohne stimmenden Abgleich hat keinen.
List<({Kontostandinfo info, DateTime am, DateTime bis})> _abgestimmte(
  Iterable<int> kontoIds,
  Map<int, Kontostandinfo> staende,
) {
  final ergebnis = [
    for (final id in {...kontoIds})
      if (staende[id] case final info?
          when info.anfang != null && info.abgestimmtBis != null && !info.abgestimmtBisAnfang)
        (info: info, am: nurDatum(info.anfang!.am), bis: nurDatum(info.abgestimmtBis!)),
  ]..sort((a, b) {
      final p = a.info.konto.position.compareTo(b.info.konto.position);
      return p != 0 ? p : a.info.konto.id.compareTo(b.info.konto.id);
    });
  return ergebnis;
}

bool _zwischen(DateTime tag, DateTime von, DateTime bis) {
  final d = nurDatum(tag);
  return !d.isBefore(von) && !d.isAfter(bis);
}

int _summeCent(Iterable<Kontoseite> seiten) =>
    seiten.fold(0, (n, s) => n + centVon(s.betrag));

/// Die Seiten nach (Tag, Cent) sortiert – zum Vergleich, ob sich etwas ändert.
List<(DateTime, int)> _schluessel(Iterable<Kontoseite> seiten) =>
    [for (final s in seiten) (nurDatum(s.datum), centVon(s.betrag))]..sort((a, b) {
        final tag = a.$1.compareTo(b.$1);
        return tag != 0 ? tag : a.$2.compareTo(b.$2);
      });

bool _gleich(List<(DateTime, int)> a, List<(DateTime, int)> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Der Hinweis, dass eine Änderung den abgestimmten Zeitraum eines Kontos
/// berührt; `null`, wenn sie das nicht tut.
///
/// [vorher] und [nachher] sind die Seiten der gespeicherten und der
/// eingegebenen Buchung oder Zahlung (leer bei neu bzw. beim Löschen). Jede
/// Seite zählt nur für ihr eigenes Konto; zwei Konten gibt es nur beim
/// Kontowechsel, dann steht je Konto ein Satz, nach der Reihenfolge der
/// Konten. Verschiebt die Änderung den Stand bis zum abgestimmten Tag nicht,
/// weil sich nur der Tag ändert, meldet der Text nur die Abgleiche, die
/// zwischen altem und neuem Tag liegen. Mit einem beschädigten Betrag lässt sich
/// nichts rechnen; dann gibt es keinen Satz.
String? abgleichtext({
  required List<Kontoseite> vorher,
  required List<Kontoseite> nachher,
  required Map<int, Kontostandinfo> staende,
}) {
  final saetze = <String>[];
  for (final (:info, :am, :bis) in _abgestimmte(
    [for (final s in [...vorher, ...nachher]) s.kontoId],
    staende,
  )) {
    final id = info.konto.id;
    final v = [
      for (final s in vorher)
        if (s.kontoId == id) s,
    ];
    final n = [
      for (final s in nachher)
        if (s.kontoId == id) s,
    ];
    if (![...v, ...n].every((s) => istGueltigerBetrag(s.betrag))) continue;
    final imZeitraum = [
      for (final s in [...v, ...n])
        if (_zwischen(s.datum, am, bis)) nurDatum(s.datum),
    ]..sort();
    if (imZeitraum.isEmpty || _gleich(_schluessel(v), _schluessel(n))) continue;

    final kopf = 'Das Konto „${info.konto.name}“ ist bis ${datumText(bis)} abgestimmt.';
    final x = _summeCent(n.where((s) => _zwischen(s.datum, am, bis))) -
        _summeCent(v.where((s) => _zwischen(s.datum, am, bis)));
    if (x != 0) {
      saetze.add('$kopf Diese Änderung verschiebt seinen Stand ab dem '
          '${datumText(imZeitraum.first)} um ${euroMitVorzeichen(x / 100)}; '
          'die Abgleiche danach weichen dann ab.');
      continue;
    }

    // Nur der Tag ändert sich: Betroffen sind die Abgleiche, bis zu deren
    // Tag sich die Summe der Seiten verschiebt.
    final betroffen = <(DateTime, int)>[];
    for (final a in info.abgleiche) {
      final tag = nurDatum(a.datum);
      if (!_zwischen(tag, am, bis)) continue;
      final delta = _summeCent(n.where((s) => _zwischen(s.datum, am, tag))) -
          _summeCent(v.where((s) => _zwischen(s.datum, am, tag)));
      if (delta != 0) betroffen.add((tag, delta));
    }
    if (betroffen.isEmpty) continue;
    betroffen.sort((a, b) => a.$1.compareTo(b.$1));
    final (erster, delta) = betroffen.first;
    final betrag = euro(delta.abs() / 100);
    saetze.add(betroffen.length == 1
        ? '$kopf Mit dem neuen Datum weicht der Abgleich vom ${datumText(erster)} '
            'um $betrag ab.'
        : '$kopf Mit dem neuen Datum weichen ${ganzzahlText(betroffen.length)} Abgleiche '
            'um $betrag ab, der erste am ${datumText(erster)}.');
  }
  return saetze.isEmpty ? null : saetze.join(' ');
}

/// Der Hinweis, dass übernommene Importzeilen im abgestimmten Zeitraum eines
/// Kontos liegen; je Konto ein Satz, nach der Reihenfolge der Konten. `null`,
/// wenn keine Zeile in einem abgestimmten Zeitraum liegt.
String? abgleichtextUebernahme({
  required List<Kontoseite> uebernommen,
  required Map<int, Kontostandinfo> staende,
}) {
  final konten = _abgestimmte([for (final s in uebernommen) s.kontoId], staende);
  final saetze = <String>[
    for (final (:info, :am, :bis) in konten)
      if (uebernommen
              .where((s) => s.kontoId == info.konto.id && _zwischen(s.datum, am, bis))
              .length
          case final k when k > 0)
        k == 1
            ? '1 übernommener Umsatz liegt im abgestimmten Zeitraum von '
                '„${info.konto.name}“ (bis ${datumText(bis)}).'
            : '${ganzzahlText(k)} übernommene Umsätze liegen im abgestimmten Zeitraum von '
                '„${info.konto.name}“ (bis ${datumText(bis)}).',
  ];
  return saetze.isEmpty ? null : saetze.join(' ');
}

/// Der Text des Info-Bands beim Kontowechsel einer Buchung oder Zahlung.
///
/// [alt] und [neu] sind die Namen beider Konten, [altAnfang] und [neuAnfang]
/// ihre Anfangsdaten – nur, wenn auch ein Anfangsstand gesetzt ist, sonst
/// `null`. [datum] und [betrag] sind die der Buchung, [vorzeichen] ihr
/// Kontovorzeichen. Die übrigen Angaben hängen je einen Satz an: [ausAuszug]
/// (mit [eingelesenAm]), wenn sie aus einem eingelesenen Auszug stammt;
/// [gezahltVonBleibt], wenn „Gezahlt von“ nicht dem neuen Konto folgt;
/// [gegenkontoEntfernt], wenn das Gegenkonto jetzt das Konto selbst ist;
/// [gegenbuchungBleibt], wenn die Gegenbuchung auf dem neuen Konto steht.
String kontowechseltext({
  required String alt,
  required DateTime? altAnfang,
  required String neu,
  required DateTime? neuAnfang,
  required DateTime datum,
  required double betrag,
  required int vorzeichen,
  bool zahlung = false,
  bool ausAuszug = false,
  DateTime? eingelesenAm,
  String? gezahltVonBleibt,
  bool gegenkontoEntfernt = false,
  ({String konto, DateTime datum})? gegenbuchungBleibt,
}) {
  final tag = nurDatum(datum);
  // Eine Seite zählt nur ab dem Anfangsstand ihres Kontos zum Kontostand.
  bool zaehlt(DateTime? anfang) => anfang != null && !tag.isBefore(nurDatum(anfang));
  final x = euro(betrag.abs());
  final t = datumText(tag);
  // Verlässt eine Abbuchung das alte Konto, steigt dort der Stand.
  final altRichtung = vorzeichen == -1 ? 'steigt' : 'sinkt';
  final neuRichtung = vorzeichen == -1 ? 'sinkt' : 'steigt';
  final saetze = <String>[
    switch ((zaehlt(altAnfang), zaehlt(neuAnfang))) {
      (true, true) => 'Wechselt das Konto: Der Kontostand von „$alt“ $altRichtung ab dem $t '
          'um $x, der von „$neu“ $neuRichtung um $x.',
      (true, false) => 'Wechselt das Konto: Der Kontostand von „$alt“ $altRichtung ab dem $t '
          'um $x.',
      (false, true) => 'Wechselt das Konto: Der Kontostand von „$neu“ $neuRichtung ab dem $t '
          'um $x.',
      (false, false) => 'Wechselt das Konto von „$alt“ zu „$neu“.',
    },
    if (neuAnfang != null && tag.isBefore(nurDatum(neuAnfang)))
      'Die ${zahlung ? 'Zahlung' : 'Buchung'} liegt vor dem Anfangsstand von „$neu“ '
          '(${datumText(neuAnfang)}) und zählt dort nicht zum Kontostand.',
    if (ausAuszug)
      eingelesenAm == null
          ? 'Sie steht im Auszug von „$alt“. Gehört sie wirklich zu einem anderen Konto?'
          : 'Sie steht im Auszug von „$alt“ (eingelesen am ${datumText(eingelesenAm)}). '
              'Gehört sie wirklich zu einem anderen Konto?',
    if (gezahltVonBleibt != null)
      '„Gezahlt von“ bleibt „$gezahltVonBleibt“ – ändere es bei Bedarf selbst.',
    if (gegenkontoEntfernt)
      'Das Gegenkonto „$neu“ wird entfernt, weil es jetzt das Konto selbst ist.',
    if (gegenbuchungBleibt != null)
      'Die Gegenbuchung auf „${gegenbuchungBleibt.konto}“ vom '
          '${datumText(gegenbuchungBleibt.datum)} bleibt, wie sie ist.',
  ];
  return saetze.join(' ');
}

/// Der Satz des Bands „Umgestellt …“ über einer Buchung, die zur Umbuchung
/// umgestellt wurde: woraus sie umgestellt wurde und, mit [gegenkonto],
/// auf welches Konto (bei einem [zugang]: von welchem Konto) sie jetzt umbucht.
String umgestellttext({
  required String vorherTyp,
  String? vorherKategorie,
  String? gegenkonto,
  bool zugang = false,
}) {
  final unter =
      vorherKategorie == null || vorherKategorie.isEmpty ? '' : ' unter „$vorherKategorie“';
  final gegen = gegenkonto == null ? '' : ' ${zugang ? 'von' : 'auf'} „$gegenkonto“';
  return 'Umgestellt aus „$vorherTyp“$unter – jetzt Umbuchung$gegen.';
}

/// Der Zusatzsatz des Bands „Umgestellt …“: Was die Rücknahme nicht
/// anfasst. `null`, wenn es weder Gegenbuchung noch Stichwort gibt.
String? umgestelltZusatz({String? gegenbuchungKonto, String? stichwort}) =>
    switch ((gegenbuchungKonto, stichwort)) {
      (final k?, final s?) => 'Die Gegenbuchung auf „$k“ und das Stichwort „$s“ bleiben, '
          'wie sie sind.',
      (final k?, null) => 'Die Gegenbuchung auf „$k“ bleibt, wie sie ist.',
      (null, final s?) => 'Das Stichwort „$s“ bleibt, wie es ist.',
      (null, null) => null,
    };

/// Der Tooltip des Kennzeichens „umgestellt“ in der Liste.
String umgestelltTooltip({required String vorherTyp, String? vorherKategorie}) {
  final unter =
      vorherKategorie == null || vorherKategorie.isEmpty ? '' : ' unter „$vorherKategorie“';
  return 'Umgestellt aus „$vorherTyp“$unter. Öffne die Buchung, um das rückgängig zu machen.';
}

/// Die zweite Zeile der Kontozelle: „an …“ bzw. „von …“ mit dem Kontonamen, nach
/// dem Kontovorzeichen von [typ]. `null` ohne Gegenkonto ([gegenkontoId]
/// leer oder 0); ein unbekanntes Konto heißt „unbekanntes Konto“.
String? gegenkontozeile({
  required String typ,
  required int? gegenkontoId,
  required Iterable<KontoZeile> konten,
}) {
  if (gegenkontoId == null || gegenkontoId == 0) return null;
  final ab = kontovorzeichen(typ) == -1;
  for (final k in konten) {
    if (k.id == gegenkontoId) return ab ? 'an ${k.name}' : 'von ${k.name}';
  }
  return ab ? 'an unbekanntes Konto' : 'von unbekanntem Konto';
}

/// Der Text des Info-Bands, wenn Datum oder Betrag einer Buchung mit
/// Gegenbuchung geändert werden: Die Gegenbuchung ändert sich nicht mit.
String gegenbuchungBleibtText({
  required String konto,
  required DateTime datum,
  required double betrag,
}) =>
    'Die Gegenbuchung auf „$konto“ vom ${datumText(datum)} über ${euro(betrag.abs())} '
    'bleibt, wie sie ist – ändere sie bei Bedarf selbst.';

/// Die Sätze aus [abgleichtext] je betroffenem Konto, einzeln und in der
/// Reihenfolge von [konten]; Konten ohne Seite und ohne Satz fehlen.
List<String> abgleichsaetze({
  required List<KontoZeile> konten,
  required Map<int, Kontostandinfo> staende,
  required List<Kontoseite> vorher,
  required List<Kontoseite> nachher,
}) {
  final saetze = <String>[];
  for (final k in konten) {
    bool hier(Kontoseite s) => s.kontoId == k.id;
    if (!vorher.any(hier) && !nachher.any(hier)) continue;
    final satz = abgleichtext(
      vorher: vorher.where(hier).toList(),
      nachher: nachher.where(hier).toList(),
      staende: staende,
    );
    if (satz != null) saetze.add(satz);
  }
  return saetze;
}
