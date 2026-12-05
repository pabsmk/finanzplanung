import '../../core/format.dart';
import '../../domain/baufinanzierung/baufinanzierung.dart';
import '../widgets/status_chip.dart';

/// Wann die Zinsbindung endet, in Worten: „in 4 Monaten“.
String zinsbindungEndetText(Baufinanzierung b) => switch (b.monateBisEnde) {
      _ when b.status == Bindungsstatus.abgelaufen => 'abgelaufen',
      0 => 'in weniger als einem Monat',
      1 => 'in 1 Monat',
      <= 24 => 'in ${b.monateBisEnde} Monaten',
      _ => 'in ${zahlKurz(b.jahreBisEnde)} Jahren',
    };

/// Wie dringend die Anschlussfinanzierung ist (Blatt Baufinanzierung, C20):
/// abgelaufen, in den letzten fünf Jahren der Zinsbindung oder noch entfernt.
StatusTyp zinsbindungTyp(Baufinanzierung b) {
  if (b.restschuldEnde == 0) return StatusTyp.positiv;
  return switch (b.status) {
    Bindungsstatus.abgelaufen => StatusTyp.kritisch,
    Bindungsstatus.anschlussVergleichen => StatusTyp.warnung,
    Bindungsstatus.laeuft => StatusTyp.positiv,
  };
}
