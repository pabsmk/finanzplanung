import '../../core/excel/datum.dart';
import '../posten/monatswert.dart';
import 'termine.dart';

/// Woraus der Beitragstermin eines Vertrags gerechnet ist.
enum Beitragsherkunft {
  /// Ein Intervall nach der letzten erfassten Zahlung.
  letzteZahlung,

  /// Im Rhythmus ab „Vertragsjahr beginnt am“.
  vertragsjahr,

  /// Im Rhythmus ab dem Beginn des Vertrags.
  beginn,
}

/// Nächster Zahltag eines Vertrags und woraus er gerechnet ist.
typedef Beitragstermin = ({DateTime datum, Beitragsherkunft herkunft});

/// Der nächste Tag, an dem der Beitrag eines vierteljährlich, halbjährlich
/// oder jährlich zahlenden Vertrags fällig ist; null bei anderen Intervallen,
/// wenn der Vertrag am [stichtag] nicht läuft ([laeuft]), ohne Anker oder wenn
/// der Tag nach [endetAm] läge.
///
/// Der Rhythmus geht von der letzten erfassten Zahlung aus (ein Intervall
/// danach), ohne Zahlung von [vertragsjahrAb] und sonst vom [beginn]: Wer das
/// Vertragsjahr abweichend vom Beginn einträgt, nennt damit auch den Tag des
/// Jahresbeitrags. Liegt der Tag mehr als [rueckschauTage] Tage zurück, rückt
/// er im Rhythmus weiter – eine vergessene Zahlung soll nicht auf Dauer als
/// überfällig stehen. Vor dem [beginn] liegt nie ein Termin; ein früherer
/// Rhythmustag rückt bis zum ersten Tag ab dem Beginn weiter.
///
/// Ob am Tag ein Betrag über 0 gilt, prüft der Aufrufer.
Beitragstermin? naechsterBeitragstermin({
  required int? zahlungenProJahr,
  required bool laeuft,
  DateTime? beginn,
  DateTime? vertragsjahrAb,
  DateTime? endetAm,
  DateTime? letzteZahlung,
  required DateTime stichtag,
}) {
  final abstand = rhythmusMonate(zahlungenProJahr);
  if (abstand == null || !laeuft) return null;

  final DateTime anker;
  final Beitragsherkunft herkunft;
  if (letzteZahlung != null) {
    (anker, herkunft) = (letzteZahlung, Beitragsherkunft.letzteZahlung);
  } else if (vertragsjahrAb != null) {
    (anker, herkunft) = (vertragsjahrAb, Beitragsherkunft.vertragsjahr);
  } else if (beginn != null) {
    (anker, herkunft) = (beginn, Beitragsherkunft.beginn);
  } else {
    return null;
  }

  var grenze = plusTage(stichtag, -rueckschauTage);
  if (beginn != null && nurDatum(beginn).isAfter(grenze)) grenze = nurDatum(beginn);
  final tag = zahltagImRhythmus(
    anker: anker,
    abstandMonate: abstand,
    ab: grenze,
    // Die letzte Zahlung ist schon geleistet; fällig ist erst die nächste.
    ersterSchritt: herkunft == Beitragsherkunft.letzteZahlung ? 1 : 0,
  );
  if (endetAm != null && tag.isAfter(nurDatum(endetAm))) return null;
  return (datum: tag, herkunft: herkunft);
}

/// Zahltag eines Postens; [glied] ist der Index des zahlenden Glieds in der
/// übergebenen Liste.
typedef Postenzahltermin = ({int glied, DateTime datum});

/// Je Kette aus [glieder] ([postenketten]) höchstens ein Zahltermin: der erste
/// Tag im Rhythmus ab dem Beginn des ersten Glieds, der nicht vor dem
/// [stichtag] liegt – in der Reihenfolge der Ketten.
///
/// Ein solcher Termin ist nie überfällig: Am Folgetag des Zahltags gilt schon
/// der nächste Rhythmustag. Es zahlt wie in [betraegeImJahr] das erste Glied,
/// das am Tag noch nicht beendet ist, mit seinem Betrag. Kein Termin entsteht
/// bei monatlichen oder unbekannten Intervallen, ohne Beginn, nach dem Ende des
/// letzten Glieds und bei einem Betrag von 0.
List<Postenzahltermin> postenZahltermine(
  List<Zahlungsposten> glieder, {
  required DateTime stichtag,
}) {
  final termine = <Postenzahltermin>[];
  for (final kette in postenketten(glieder)) {
    final erstes = glieder[kette.first];
    final abstand = rhythmusMonate(erstes.zahlungenProJahr);
    final anker = erstes.beginn;
    if (abstand == null || anker == null) continue;
    final tag = zahltagImRhythmus(anker: anker, abstandMonate: abstand, ab: stichtag);
    final ende = glieder[kette.last].ende;
    if (ende != null && tag.isAfter(nurDatum(ende))) continue;
    // Auf den Tag gekürzt wie beim Kettenende oben: Sonst fände ein Ende mit
    // lokaler Uhrzeit am Zahltag kein zahlendes Glied mehr.
    final glied = kette.firstWhere((g) {
      final e = glieder[g].ende;
      return e == null || !nurDatum(e).isBefore(tag);
    });
    if (glieder[glied].betrag <= 0.005) continue;
    termine.add((glied: glied, datum: tag));
  }
  return termine;
}

/// Die Indizes der Glieder aus [glieder] mit Ende, auf die kein Glied mit
/// gleicher Bezeichnung und gleichem Intervall am Folgetag folgt – aufsteigend.
///
/// Anders als [postenketten] zählt auch ein mehrdeutiger Nachfolger; die
/// Zahlung läuft dann weiter, und ein „endet“ wäre falsch.
List<int> postenOhneNachfolger(List<Zahlungsposten> glieder) => [
      for (final (i, p) in glieder.indexed)
        if (p.ende case final ende?)
          if (!glieder.indexed.any((e) {
            final (j, q) = e;
            final beginn = q.beginn;
            return j != i &&
                beginn != null &&
                q.bezeichnung == p.bezeichnung &&
                q.intervall == p.intervall &&
                nurDatum(beginn) == plusTage(ende, 1);
          }))
            i,
    ];
