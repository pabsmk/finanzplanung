import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;
import 'erklaerung.dart';
import 'steuerbelege.dart' show Belegperson;

/// Auf welche Erklärungen ein Steuerjahr unabhängig von ihrem Stand wartet.
/// [sicher] ist falsch, wenn sich das Jahr nicht rechnen lässt und deshalb offen
/// ist, ob noch eine zählt.
class Steuererwartung {
  const Steuererwartung({
    required this.personen,
    required this.sicher,
    this.personenDerForm = const [],
  });

  /// Wessen Erklärung in der Schätzung zählt oder wessen Abgabepflicht wirkt.
  /// Wer allein wegen Abgabe, Bescheid oder „keine Erklärung“ erwartet wird,
  /// steht hier nicht: Das ergänzt [bescheidstandAus] aus den gespeicherten
  /// Erklärungen. Sonst wartete das Jahr nach dem Zurücknehmen weiter auf ihn.
  final List<Belegperson> personen;
  final bool sicher;

  /// Zu wem es bei der Form des Jahres eine Erklärung gibt; leer, wenn die Form
  /// nicht genannt ist. Mit ihnen lässt sich auch bei unsicherer Erwartung
  /// sagen, was die vorhandenen Bescheide ergeben und ob noch einer fehlen kann.
  final List<Belegperson> personenDerForm;
}

/// Wie weit die Bescheide eines Steuerjahres sind, über alle erwarteten
/// Erklärungen.
class Bescheidstand {
  const Bescheidstand({
    required this.eingetragen,
    required this.ohneErklaerung,
    required this.erwartet,
    required this.summe,
    required this.vollstaendig,
    required this.alleOhneErklaerung,
    this.sicher = true,
  });

  /// Nichts eingetragen, nichts erwartet.
  static const leer = Bescheidstand(
    eingetragen: 0,
    ohneErklaerung: 0,
    erwartet: 0,
    summe: null,
    vollstaendig: false,
    alleOhneErklaerung: false,
  );

  /// Erklärungen mit Bescheid.
  final int eingetragen;

  /// Erklärungen, für die „keine Erklärung“ festgelegt ist.
  final int ohneErklaerung;
  final int erwartet;

  /// Summe der Bescheide auf den Cent; `null` ohne Bescheid.
  final double? summe;

  /// Jede erwartete Erklärung hat einen Bescheid oder „keine Erklärung“. Ohne
  /// erwartete Erklärung und bei unsicherer Erwartung immer falsch.
  final bool vollstaendig;

  /// Für jede erwartete Erklärung ist „keine Erklärung“ festgelegt; falsch in
  /// denselben Fällen wie [vollstaendig].
  final bool alleOhneErklaerung;

  /// Ob feststeht, welche Erklärungen erwartet werden – auch dann, wenn die
  /// Erwartung unsicher ist, aber jede Erklärung der Form schon einen Stand hat.
  final bool sicher;

  /// Ob ein leeres, endgültiges Steuerergebnis an diesen Erklärungen liegt: Es
  /// gibt „keine Erklärung“ und keinen Bescheid. Dass es für alle erwarteten
  /// gilt, ist nicht verlangt – eine zweite kann später dazugekommen sein.
  bool get erklaertLeeresErgebnis => ohneErklaerung > 0 && eingetragen == 0;

  /// Ob [ergebnis] auf den Cent die Summe der Bescheide ist; ohne Bescheid und
  /// bei einem beschädigten Betrag nie.
  bool gleichtSumme(double? ergebnis) {
    final summe = this.summe;
    return summe != null &&
        ergebnis != null &&
        istGueltigerBetrag(ergebnis) &&
        centVon(summe) == centVon(ergebnis);
  }

  @override
  bool operator ==(Object other) =>
      other is Bescheidstand &&
      other.eingetragen == eingetragen &&
      other.ohneErklaerung == ohneErklaerung &&
      other.erwartet == erwartet &&
      other.summe == summe &&
      other.vollstaendig == vollstaendig &&
      other.alleOhneErklaerung == alleOhneErklaerung &&
      other.sicher == sicher;

  @override
  int get hashCode => Object.hash(
        eingetragen,
        ohneErklaerung,
        erwartet,
        summe,
        vollstaendig,
        alleOhneErklaerung,
        sicher,
      );

  @override
  String toString() => 'Bescheidstand($eingetragen + $ohneErklaerung von $erwartet, '
      'Summe $summe, vollständig: $vollstaendig, alle ohne: $alleOhneErklaerung, '
      'sicher: $sicher)';
}

/// Ein Bescheid ohne Betrag zählt nicht als eingetragen: Seine Summe wäre
/// erfunden.
bool _hatBescheid(Erklaerungsdaten daten, double? ergebnis) =>
    daten.eigenerStand == Erklaerungsstand.bescheid && ergebnis != null;

/// Der [Bescheidstand] aus den gespeicherten Erklärungen eines Jahres und dem
/// Ergebnis ihrer Bescheide. Erwartet wird, wen die [erwartung] nennt, und wer
/// daneben schon einen Stand hat. Eine Erklärung, die nicht zur Form passt,
/// zählt nie.
///
/// Nennt eine sichere Erwartung niemanden, bleibt es dabei. Bei einer unsicheren
/// zählt trotzdem, wer nach der genannten Form einen Stand hat; haben ihn alle,
/// steht fest, dass keine Erklärung mehr fehlt, und die Erwartung ist sicher.
Bescheidstand bescheidstandAus(
  Iterable<({Erklaerungsdaten daten, double? ergebnis})> erklaerungen, {
  required Steuererwartung erwartung,
}) {
  final mitStand = {
    for (final (:daten, ergebnis: _) in erklaerungen)
      if (daten.eigenerStand != null) daten.person,
  };
  final form = erwartung.personenDerForm;
  final sicher = erwartung.sicher || form.isNotEmpty && form.every(mitStand.contains);
  final erwartet = erwartung.personen.toSet();
  if (!erwartung.sicher && form.isNotEmpty) {
    erwartet.addAll(form.where(mitStand.contains));
  } else if (erwartet.isNotEmpty) {
    final eineGemeinsame = erwartet.contains(Belegperson.gemeinsam);
    erwartet.addAll(
      mitStand.where((person) => (person == Belegperson.gemeinsam) == eineGemeinsame),
    );
  }
  final gezaehlt = [
    for (final e in erklaerungen)
      if (erwartet.contains(e.daten.person)) e,
  ];
  final bescheide = [
    for (final e in gezaehlt)
      if (_hatBescheid(e.daten, e.ergebnis)) e.ergebnis!,
  ];
  final ohne = gezaehlt
      .where((e) => e.daten.eigenerStand == Erklaerungsstand.keineErklaerung)
      .length;
  final aussagekraeftig = sicher && erwartet.isNotEmpty;
  return Bescheidstand(
    eingetragen: bescheide.length,
    ohneErklaerung: ohne,
    erwartet: erwartet.length,
    summe: bescheide.isEmpty ? null : summeAufCent(bescheide),
    vollstaendig: aussagekraeftig && bescheide.length + ohne == erwartet.length,
    alleOhneErklaerung: aussagekraeftig && ohne == erwartet.length,
    sicher: sicher,
  );
}
