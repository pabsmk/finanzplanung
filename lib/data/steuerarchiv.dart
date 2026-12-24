import 'package:drift/drift.dart';

import '../core/format.dart';
import '../domain/steuer/bescheidstand.dart';
import '../domain/steuer/erklaerung.dart';
import 'db/datenbank.dart';

export '../domain/steuer/bescheidstand.dart' show Bescheidstand, Steuererwartung;

/// Was mit einem Steuerergebnis geschieht, das im Jahresabschluss von Hand
/// steht und nicht zu den Bescheiden passt.
enum Archivwahl { ersetzen, behalten }

/// Im Jahresabschluss steht ein endgültiges Steuerergebnis von Hand, das nicht
/// zu den Bescheiden passt. Erst mit einer [Archivwahl] geht es weiter.
class ArchivbetragWeichtAb implements Exception {
  const ArchivbetragWeichtAb({required this.jahr, required this.archiv, required this.summe});

  final int jahr;

  /// Der Betrag im Jahresabschluss.
  final double archiv;

  /// Was sich aus den Bescheiden ergibt; `null`, wenn es kein Ergebnis gibt
  /// oder nicht mehr alle Bescheide da sind.
  final double? summe;

  @override
  String toString() => [
        'Im Jahresabschluss $jahr steht als Steuerergebnis ${euroMitVorzeichen(archiv)}.',
        if (summe case final summe?)
          'Aus den Bescheiden ergeben sich ${euroMitVorzeichen(summe)}.',
      ].join(' ');
}

/// Person und Stand einer gespeicherten Erklärung; `null` bei einer
/// unbekannten Person – die Zeile zählt dann nicht.
Erklaerungsdaten? erklaerungsdatenAus(SteuererklaerungZeile zeile) {
  final person = personAusText(zeile.person);
  return person == null
      ? null
      : Erklaerungsdaten(
          person: person,
          abgegebenAm: zeile.abgegebenAm,
          keineErklaerungAm: zeile.keineErklaerungAm,
          bescheidVom: zeile.bescheidVom,
        );
}

/// Der Bescheidstand aus den Erklärungen eines Jahres.
Bescheidstand bescheidstand(
  Iterable<SteuererklaerungZeile> zeilen, {
  required Steuererwartung erwartung,
}) =>
    bescheidstandAus(
      [
        for (final zeile in zeilen)
          if (erklaerungsdatenAus(zeile) case final daten?)
            (daten: daten, ergebnis: zeile.bescheidErgebnis),
      ],
      erwartung: erwartung,
    );

/// Der heutige Bescheidstand von [jahr]. Ohne eigene Transaktion.
Future<Bescheidstand> liesBescheidstand(
  AppDatenbank db,
  int jahr, {
  required Steuererwartung erwartung,
}) async =>
    bescheidstand(
      await (db.select(db.steuererklaerungen)..where((e) => e.steuerjahr.equals(jahr))).get(),
      erwartung: erwartung,
    );

/// Führt das Steuerergebnis des archivierten Jahres [jahr] den Bescheiden nach,
/// wenn sich ihr Stand von [vorher] auf [nachher] geändert hat:
///
/// * Sind alle erwarteten Bescheide da, gilt ihre Summe als endgültig – ohne
///   jede Erklärung gibt es kein Ergebnis. Die Schätzung vom Abschluss bleibt.
/// * Fehlt wieder einer oder steht das nicht fest und stammte das Ergebnis aus
///   den Erklärungen, gilt im abgeschlossenen Jahr wieder die Schätzung als
///   vorläufig; im nachgetragenen gibt es kein Ergebnis mehr.
/// * Ein endgültiger Betrag, der nicht aus den Bescheiden stammt, bleibt oder
///   weicht nach [wahl]; ohne sie gibt es [ArchivbetragWeichtAb], und nichts
///   ist geschrieben. Steht nicht fest, ob ein Bescheid fehlt, bleibt er immer.
///
/// Sonst ändert sich nichts, auch nicht ohne archiviertes Jahr oder ohne
/// erwartete Erklärung. Andere Spalten schreibt dies nie. Ohne eigene
/// Transaktion.
Future<void> fuehreSteuerNach(
  AppDatenbank db,
  int jahr, {
  required Bescheidstand vorher,
  required Bescheidstand nachher,
  Archivwahl? wahl,
}) async {
  if (vorher == nachher) return;
  final zeile =
      await (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull();
  if (zeile == null) return;
  final neu = nachgefuehrteSteuer(zeile, vorher: vorher, nachher: nachher, wahl: wahl);
  if (neu == null) return;
  await (db.update(db.jahre)..where((j) => j.jahr.equals(jahr))).write(JahreCompanion(
    steuerErgebnis: Value(neu.ergebnis),
    steuerVorlaeufig: Value(neu.vorlaeufig),
  ));
}

/// Das Steuerergebnis, das [fuehreSteuerNach] in die archivierte [zeile] schreibt;
/// `null`, wenn sich nichts ändert. Wirft wie dort [ArchivbetragWeichtAb].
Archivsteuer? nachgefuehrteSteuer(
  JahrZeile zeile, {
  required Bescheidstand vorher,
  required Bescheidstand nachher,
  Archivwahl? wahl,
}) {
  if (vorher == nachher || nachher.sicher && nachher.erwartet == 0) return null;
  final bisher = zeile.steuerErgebnis;
  final endgueltig = zeile.steuerVorlaeufig != true;
  // Ein leeres Ergebnis ohne Kennzeichen ist unbekannt, nicht „keine Erklärung“.
  final ausBescheiden = bisher == null
      ? zeile.steuerVorlaeufig == false && vorher.erklaertLeeresErgebnis
      : endgueltig && vorher.gleichtSumme(bisher);
  if (!nachher.sicher && !ausBescheiden) return null;
  if (!nachher.vollstaendig && !vorher.vollstaendig && !ausBescheiden) return null;

  if (endgueltig && bisher != null && !ausBescheiden && !nachher.gleichtSumme(bisher)) {
    if (wahl == null) {
      throw ArchivbetragWeichtAb(
        jahr: zeile.jahr,
        archiv: bisher,
        summe: nachher.vollstaendig ? nachher.summe : null,
      );
    }
    if (wahl == Archivwahl.behalten) return null;
  } else if (!nachher.vollstaendig && !ausBescheiden) {
    return null;
  }

  if (nachher.vollstaendig) return (ergebnis: nachher.summe, vorlaeufig: false);
  return zeile.abgeschlossenAm != null
      ? (ergebnis: zeile.steuerSchaetzung, vorlaeufig: true)
      : (ergebnis: null, vorlaeufig: null);
}

/// Ob das Steuerergebnis des archivierten Jahres von Hand als erledigt gilt:
/// Es ist endgültig und stammt nicht aus den Bescheiden im [stand]. Ohne Betrag
/// muss das Kennzeichen ausdrücklich „nicht vorläufig“ sagen, und das darf
/// nicht nur an Erklärungen mit „keine Erklärung“ liegen.
bool archivVonHandErledigt(JahrZeile? zeile, Bescheidstand stand) {
  if (zeile == null || zeile.steuerVorlaeufig == true) return false;
  final ergebnis = zeile.steuerErgebnis;
  if (ergebnis != null) return !stand.gleichtSumme(ergebnis);
  return zeile.steuerVorlaeufig == false && !stand.erklaertLeeresErgebnis;
}
