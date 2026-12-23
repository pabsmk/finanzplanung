import '../../core/format.dart';
import '../../domain/termine/termine.dart';
import '../widgets/status_chip.dart';

/// Farbe und Wort der Dringlichkeit [d], wie Terminliste und Startseite sie zeigen.
(StatusTyp, String) dringlichkeitsstatus(Dringlichkeit d) => switch (d) {
      Dringlichkeit.ueberfaellig => (StatusTyp.kritisch, 'Überfällig'),
      Dringlichkeit.dringend => (StatusTyp.warnung, 'Dringend'),
      Dringlichkeit.bald => (StatusTyp.info, 'Bald'),
      Dringlichkeit.geplant => (StatusTyp.neutral, 'Geplant'),
    };

/// Chip eines Termins auf der Karte „Nächste Termine“: Überfälliges heißt
/// „Überfällig“, alles andere nennt den Abstand; der Tooltip sagt jeweils das
/// andere.
({StatusTyp typ, String text, String tooltip}) terminkartenchip(Termin t) {
  final (typ, wort) = dringlichkeitsstatus(t.dringlichkeit);
  return t.dringlichkeit == Dringlichkeit.ueberfaellig
      ? (typ: typ, text: wort, tooltip: faelligText(t.tage))
      : (typ: typ, text: faelligText(t.tage), tooltip: wort);
}
