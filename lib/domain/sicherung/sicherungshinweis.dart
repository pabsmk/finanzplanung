import '../../core/excel/datum.dart';

/// Ist die jüngste Sicherung im zweiten Ordner älter als so viele Tage, weist
/// die App darauf hin.
const zweitordnerWarnfristTage = 14;

/// Wie es um die Sicherung im zweiten Ordner steht.
class Zweitordnerstand {
  const Zweitordnerstand({required this.ordner, this.zuletzt, this.tage});

  final String ordner;

  /// Zeitpunkt der jüngsten Sicherung, die dort liegt; `null`: noch nie.
  final DateTime? zuletzt;

  /// So viele Tage liegt sie zurück; `null`: noch nie gesichert.
  final int? tage;

  bool get ueberfaellig => tage == null || tage! > zweitordnerWarnfristTage;
}

/// Stand der Sicherung im zweiten Ordner am [stichtag] – aus den beiden
/// Einstellungen [ordner] und [zuletzt]. `null`, wenn kein zweiter Ordner
/// gewählt ist.
Zweitordnerstand? zweitordnerstand({
  required String ordner,
  required String zuletzt,
  required DateTime stichtag,
}) {
  if (ordner.trim().isEmpty) return null;
  final zeitpunkt = DateTime.tryParse(zuletzt.trim());
  return Zweitordnerstand(
    ordner: ordner,
    zuletzt: zeitpunkt,
    tage: zeitpunkt == null ? null : tageZwischen(zeitpunkt, stichtag),
  );
}

/// Alter einer Sicherung in Worten: „heute“, „gestern“, „vor 16 Tagen“, „noch
/// nie“.
String alterText(int? tage) => switch (tage) {
      null => 'noch nie',
      // Eine Sicherung mit einem Datum nach dem Stichtag – die Uhr des
      // Rechners wurde zurückgestellt – gilt als von heute.
      <= 0 => 'heute',
      1 => 'gestern',
      _ => 'vor $tage Tagen',
    };
