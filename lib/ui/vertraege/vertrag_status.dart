import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/vertraege/vertragsfristen.dart';
import '../../domain/vertraege/zahlungscheck.dart';
import '../widgets/status_chip.dart';
import 'vertraege_anbieter.dart';

/// Chip der Spalte „Kündigungsfrist“.
(StatusTyp, String) fristChip(VertragMitStand v) {
  final tage = v.fristen.tageBisFrist;
  return switch (v.fristen.hinweis) {
    VertragsHinweis.endet => _endeChip(v),
    VertragsHinweis.gekuendigt => (StatusTyp.neutral, 'Gekündigt · Ende fehlt'),
    VertragsHinweis.jederzeitKuendbar => (StatusTyp.positiv, 'Jederzeit kündbar'),
    VertragsHinweis.verlaengert => (StatusTyp.positiv, _verlaengertText(v.fristen)),
    VertragsHinweis.fristGeprueft => (StatusTyp.neutral, 'Frist geprüft'),
    VertragsHinweis.abgelaufen => (StatusTyp.kritisch, 'Abgelaufen – prüfen'),
    VertragsHinweis.fristLaeuftBaldAb => (
        StatusTyp.warnung,
        tage == 0 ? 'Frist endet heute' : 'Frist in $tage ${tage == 1 ? 'Tag' : 'Tagen'}',
      ),
    VertragsHinweis.ok => tage == null
        ? (StatusTyp.neutral, 'Kein Beginn erfasst')
        : (StatusTyp.positiv, 'OK · $tage Tage'),
  };
}

(StatusTyp, String) _endeChip(VertragMitStand v) {
  final ende = v.vertrag.endetAm;
  if (ende == null) return (StatusTyp.neutral, 'Gekündigt · Ende fehlt');
  final wort = v.lauf.laeuftAmStichtag ? 'Endet' : 'Beendet';
  return (StatusTyp.neutral, '$wort am ${datumText(ende)}');
}

String _verlaengertText(Vertragsfristen f) {
  final bis = f.verlaengertBis;
  return bis == null ? 'Verlängert' : 'Verlängert bis ${datumText(bis)}';
}

/// Die Kündigungsfrist eines Vertrags in Worten, z. B. „Kündigungsfrist
/// 1 Monat“ oder „Kündigungsfrist 2 Wochen“. Ist die Frist in Tagen erfasst,
/// zählen die Monate nicht.
String kuendigungsfristText(VertragZeile v) {
  final tage = v.kuendigungsfristTage;
  if (tage != null) {
    if (tage <= 0) return 'ohne Kündigungsfrist';
    if (tage % 7 == 0) {
      final wochen = tage ~/ 7;
      return 'Kündigungsfrist $wochen ${wochen == 1 ? 'Woche' : 'Wochen'}';
    }
    return 'Kündigungsfrist $tage ${tage == 1 ? 'Tag' : 'Tage'}';
  }
  final monate = v.kuendigungsfristMonate;
  if (monate <= 0) return 'ohne Kündigungsfrist';
  return 'Kündigungsfrist $monate ${monate == 1 ? 'Monat' : 'Monate'}';
}

/// Ob sich die offene Frist als geprüft festhalten lässt: bei einem aktiven
/// Vertrag ohne Enddatum, dessen Kündigungsfrist noch offen ist – mit
/// Verlängerung als „Frist geprüft – läuft weiter“, ohne als „Frist geprüft“.
bool fristPruefbar(VertragMitStand v) =>
    v.statusAktiv && v.vertrag.endetAm == null && v.fristen.fristOffen;

/// Ob eine festgehaltene Prüfung der Frist gerade greift („verlängert“ oder
/// „Frist geprüft“) und sich zurücknehmen lässt.
bool pruefungRuecknehmbar(VertragMitStand v) =>
    v.fristen.hinweis == VertragsHinweis.verlaengert ||
    v.fristen.hinweis == VertragsHinweis.fristGeprueft;

/// Chip der Spalte „Zahlungscheck“.
(StatusTyp, String) zahlungChip(Zahlungscheck c) => switch (c) {
      Zahlungscheck.nichtAktiv => (StatusTyp.neutral, '–'),
      Zahlungscheck.keineZahlung => (StatusTyp.neutral, 'Keine Zahlung erfasst'),
      Zahlungscheck.ueberfaellig => (StatusTyp.kritisch, 'Zahlung überfällig'),
      Zahlungscheck.betragWeichtAb => (StatusTyp.warnung, 'Betrag weicht ab'),
      Zahlungscheck.ok => (StatusTyp.positiv, 'OK'),
    };
