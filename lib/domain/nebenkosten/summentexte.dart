import '../../core/format.dart';
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;
import 'nebenkosten.dart';
import 'nebenkostensummen.dart';
import 'nebenkostentexte.dart' show ergebnistext;

// Wie das Ergebnis einer Abrechnung und die Summe eines Jahres heißen: in der Liste
// der Abrechnungen, auf der Startseite und im Jahresabschluss. Offene und nicht
// lesbare Abrechnungen zählen bei der Anzahl mit, nie beim Betrag.

// ---- Das Wort zum Betrag ----

/// Ob gilt, was die Abrechnung angerechnet hat. Das ist nur bei einer gemieteten
/// Wohnung so; sonst gilt das Vereinbarte.
bool angerechnetesGilt(Eckdaten e) => e.gemietet && e.vorauszahlungAngerechnet != null;

/// Ob eine Vorauszahlung oder beschlossene Vorschüsse eingetragen sind, die zählen.
bool hatVorauszahlung(Nebenkostenergebnis e) {
  final eck = e.eckdaten;
  return eck.vorauszahlungSumme != null ||
      angerechnetesGilt(eck) ||
      eck.vorauszahlungMonat != 0 && e.monate != 0;
}

/// „Nachzahlung 120,00 €“; `null` ohne Ergebnis.
String? ergebnisDerAbrechnung(Nebenkostenergebnis e) => switch (e.ergebnisAbrechnung) {
      null => null,
      final betrag => _betragMitWort(betrag, [e]),
    };

/// Das Ergebnis mehrerer Abrechnungen ohne Zusätze; `null` ohne Betrag.
String? summenergebnis(Nebenkostensumme s) => switch (s.betrag) {
      null => null,
      final betrag => _betragMitWort(betrag, _ergebnisse(s)),
    };

/// [betrag] mit seinem Wort, je nachdem, woraus er entstanden ist. „Nachschuss“ und
/// „Überdeckung“ heißt es nur, wenn alles aus dem Hausgeld kommt.
String _betragMitWort(double betrag, List<Nebenkostenergebnis> aus) => _sindKosten(betrag, aus)
    ? 'Kosten ${euro(-betrag)}'
    : ergebnistext(
        betrag,
        aus.every((e) => e.eckdaten.istHausgeld)
            ? Abrechnungsart.hausgeld
            : Abrechnungsart.beides,
      );

/// Wer im eigenen Haus keine Vorauszahlung leistet, zahlt nichts nach: Es sind einfach
/// die Kosten. Kommt nur ein Teil von [betrag] daher, entscheidet das Vorzeichen.
bool _sindKosten(double betrag, List<Nebenkostenergebnis> aus) =>
    _imMinus(betrag) &&
    aus.every((e) =>
        e.eckdaten.wohnform == Wohnform.eigenheim &&
        e.eckdaten.ergebnisLautAbrechnung == null &&
        !hatVorauszahlung(e));

/// Auf den Cent wie in [ergebnistext]: Was dort „ausgeglichen“ heißt, ist kein Minus.
bool _imMinus(double betrag) =>
    istGueltigerBetrag(betrag) ? centVon(betrag) < 0 : betrag < 0;

/// Woraus die Summe entstanden ist; offene Abrechnungen entscheiden nicht mit.
List<Nebenkostenergebnis> _ergebnisse(Nebenkostensumme s) => [
      for (final a in s.abrechnungen)
        if (a.ergebnis.ergebnisHaushalt != null) a.ergebnis,
    ];

// ---- Die Summe eines Jahres ----

extension Summenanzahl on Nebenkostensumme {
  /// Alle Abrechnungen dieser Summe, auch offene und nicht lesbare.
  int get gesamt => abrechnungen.length + unlesbar;

  int get mitErgebnis => abrechnungen.length - ohneErgebnis;
}

/// „Nebenkosten 2025: Ergebnis der Abrechnung“, ab zwei „… der Abrechnungen“.
String summentitel(Nebenkostensumme s) {
  final jahr = s.jahr == null ? '' : ' ${s.jahr}';
  return 'Nebenkosten$jahr: Ergebnis der ${s.gesamt > 1 ? 'Abrechnungen' : 'Abrechnung'}';
}

/// „Nachzahlung 180,00 € · 2 Abrechnungen“; `null` ohne Betrag und ohne nicht
/// lesbare. Hinter dem Betrag stehen höchstens zwei Zusätze, die wichtigsten.
String? summenstatus(Nebenkostensumme s) {
  final unlesbar = s.unlesbar == 0 ? null : '${s.unlesbar} nicht lesbar';
  final ergebnis = summenergebnis(s);
  if (ergebnis == null) return unlesbar;
  final offen = s.ohneErgebnis == 0 ? null : '${s.ohneErgebnis} noch offen';
  final vorlaeufig = s.ohneBeschluss == 0 ? null : 'vorläufig';
  final anzahl = s.mitErgebnis < 2 ? null : '${s.mitErgebnis} Abrechnungen';
  final gezeigt = [?unlesbar, ?offen, ?vorlaeufig, ?anzahl].take(2).toSet();
  return [
    ergebnis,
    for (final zusatz in [?anzahl, ?offen, ?unlesbar, ?vorlaeufig])
      if (gezeigt.contains(zusatz)) zusatz,
  ].join(' · ');
}

/// Ob die Summe eine Warnung ist: zu zahlen oder nicht vollständig zu lesen. Was in
/// [summenstatus] „ausgeglichen“ oder „Kosten“ heißt, warnt nicht.
bool summeWarnt(Nebenkostensumme s) {
  final betrag = s.betrag;
  if (s.unlesbar > 0 || betrag == null) return s.unlesbar > 0;
  return _imMinus(betrag) && !_sindKosten(betrag, _ergebnisse(s));
}

/// Die zählenden Abrechnungen unter [alle], auch offene und nicht lesbare; leer
/// auch dann, wenn es nur eine gibt und in ihr noch nichts steht.
List<Nebenkostenstand> erfassteAbrechnungen(Iterable<Nebenkostenstand> alle) {
  final liste = [...alle];
  final nummern = zaehlendeAbrechnungen(verweiseVon(liste));
  final zaehlend = [
    for (final s in liste)
      if (nummern.contains(s.id)) s,
  ];
  return switch (zaehlend) {
    [Nebenkostenabrechnung(leer: true)] => const [],
    _ => zaehlend,
  };
}

const _vorzeichen = 'Guthaben\u00A0(+)\u00A0/ Nachzahlung\u00A0(–)';

/// Die Zeile „Nebenkosten“ unter den Jahreswerten: Bezeichnung und Wert zur
/// [summe] aus dem Bestand [alle].
({String bezeichnung, String wert}) jahreswertzeile(
  Nebenkostensumme? summe, {
  required Iterable<Nebenkostenstand> alle,
}) {
  const kurz = 'Nebenkosten: Guthaben (+) / Nachzahlung (–)';
  final erfasst = erfassteAbrechnungen(alle);
  if (summe == null || erfasst.isEmpty) {
    return (bezeichnung: kurz, wert: 'keine Abrechnung erfasst');
  }
  final betrag = summe.betrag;
  if (betrag == null) return (bezeichnung: kurz, wert: 'offen – ${_offenGrund(summe)}');
  final wert = euroMitVorzeichen(betrag);
  if (erfasst.length == 1) return (bezeichnung: kurz, wert: wert);
  final anzahl = switch ((summe.mitErgebnis, summe.gesamt)) {
    (_, 1) => '',
    (final mit, final gesamt) when mit == gesamt => ' ($gesamt Abrechnungen)',
    (final mit, final gesamt) => ' ($mit von $gesamt Abrechnungen)',
  };
  return (
    bezeichnung: 'Nebenkosten ${summe.jahr ?? 'ohne Zeitraum'}$anzahl: $_vorzeichen',
    wert: wert,
  );
}

String _offenGrund(Nebenkostensumme s) {
  if (s.unlesbar > 0) {
    return '${s.unlesbar} ${s.unlesbar == 1 ? 'Abrechnung' : 'Abrechnungen'} nicht lesbar';
  }
  if (s.abrechnungen.length > 1) {
    return 'bei ${s.abrechnungen.length} Abrechnungen fehlt das Ergebnis';
  }
  return s.abrechnungen.any(schluesselFehltNoch)
      ? 'ein Schlüssel ist unvollständig'
      : 'Kosten der Abrechnung fehlen noch';
}

/// Ob der Abrechnung nur ein Schlüssel zum Ergebnis fehlt, nicht die Kosten.
bool schluesselFehltNoch(Nebenkostenabrechnung a) =>
    a.ergebnis.hatKosten && a.ergebnis.schluesselUnvollstaendig;
