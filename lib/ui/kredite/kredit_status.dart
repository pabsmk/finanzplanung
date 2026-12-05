import '../../core/format.dart';
import '../../domain/kredite/aufteilung.dart';
import '../../domain/kredite/kreditrechner.dart';
import '../../domain/kredite/tilgungsplan.dart';
import '../widgets/status_chip.dart';
import 'kredite_anbieter.dart';

/// Chip der Spalte „Zahlungsstatus“ in der Kreditübersicht. Abbezahlte und
/// noch nicht gestartete Kredite zeigen ihren Status statt der Zahlungsprüfung.
(StatusTyp, String) zahlungsstatusChip(KreditStand stand) {
  if (stand.status == KreditStatus.abbezahlt) return (StatusTyp.neutral, 'Abbezahlt');
  if (stand.status == KreditStatus.nochNichtGestartet) {
    return (StatusTyp.info, 'Noch nicht gestartet');
  }
  return switch (stand.zahlungsstatus) {
    Zahlungsstatus.keineErfassung => (StatusTyp.neutral, 'Keine Erfassung'),
    Zahlungsstatus.ratenFehlen => (
        StatusTyp.kritisch,
        stand.fehlendeRaten == 1 ? '1 Rate fehlt' : '${stand.fehlendeRaten} Raten fehlen',
      ),
    Zahlungsstatus.plangemaess => (StatusTyp.positiv, 'Plangemäß'),
    Zahlungsstatus.plangemaessMitSondertilgung => (
        StatusTyp.positiv,
        'Plangemäß + Sondertilgung',
      ),
  };
}

/// Chip der Spalte „Ausgleich“ in der Aufteilung nach Personen.
(StatusTyp, String) ausgleichChip(Kreditaufteilung a, (String, String) namen) {
  final betrag = euroGanz(a.ausgleich1.abs());
  return switch (a.hinweis) {
    Ausgleichshinweis.keineZahlungen => (StatusTyp.neutral, 'keine Zahlungen erfasst'),
    Ausgleichshinweis.ausgeglichen => (StatusTyp.positiv, 'ausgeglichen'),
    Ausgleichshinweis.person1HatMehrGetilgt => (
        StatusTyp.info,
        '${namen.$1} hat $betrag mehr getilgt',
      ),
    Ausgleichshinweis.person2HatMehrGetilgt => (
        StatusTyp.info,
        '${namen.$2} hat $betrag mehr getilgt',
      ),
  };
}

/// Chip der Spalte „Status“ im Tilgungsplan.
(StatusTyp, String) ratenstatusChip(Ratenstatus status) => switch (status) {
      Ratenstatus.vorErfassung => (StatusTyp.neutral, 'vor Erfassung'),
      Ratenstatus.bezahlt => (StatusTyp.positiv, 'bezahlt'),
      Ratenstatus.fehlt => (StatusTyp.kritisch, 'fehlt'),
      Ratenstatus.geplant => (StatusTyp.neutral, 'geplant'),
    };

/// Zusammenfassung über allen Krediten für die Kopfzeile der Übersicht.
String krediteZusammenfassung(List<KreditMitStand> kredite) {
  if (kredite.isEmpty) return 'Noch keine Kredite erfasst';
  final laufend = kredite.where((k) => k.stand.status == KreditStatus.laeuft);
  final rate = laufend.fold<double>(0, (summe, k) => summe + k.stand.monatsrate);
  final restschuld = kredite.fold<double>(0, (summe, k) => summe + k.stand.restschuldIst);
  return [
    kredite.length == 1 ? '1 Kredit' : '${kredite.length} Kredite',
    '${euro(rate)} Rate pro Monat',
    '${euro(restschuld)} Restschuld',
  ].join(' · ');
}
