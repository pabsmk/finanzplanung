/// Die Texte der Konten-Ansichten und ihrer Dialoge, jeder an genau einer
/// Stelle. Anzahlen stehen mit Tausenderpunkt, Beträge und Tage über die
/// Formatierer der App.
library;

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/konten_repository.dart';
import '../../domain/konten/kontostand.dart';

/// Bewegungen vor dem Anfangsdatum: Sie zählen im Haushalt, nicht im Stand.
String davorText(int n, DateTime am) => n == 1
    ? 'Eine Buchung oder Zahlung dieses Kontos liegt vor dem ${datumText(am)}. '
        'Sie zählt weiter im Haushalt, aber nicht zum Kontostand.'
    : '${ganzzahlText(n)} Buchungen und Zahlungen dieses Kontos liegen vor dem '
        '${datumText(am)}. Sie zählen weiter im Haushalt, aber nicht zum Kontostand.';

/// Das Band zum Konto aus der Umstellung, solange es keinen Anfangsstand hat:
/// Es soll zum eigenen Konto werden – ein zweites für dasselbe Bankkonto
/// brächte den Kontoimport durcheinander.
String umstellungskontoText(String name) =>
    'Deine bisherigen Buchungen und Zahlungen stehen beim Konto „$name“. Gib ihm den Namen '
    'deines Kontos und trag seinen Anfangsstand ein – leg dasselbe Konto nicht neu an, sonst '
    'erkennt der Kontoimport bereits erfasste Umsätze nicht wieder.';

/// Bewegungen nach dem Tag der Schließung zählen weiter zum Stand.
String nachSchliessungText(int k, DateTime geschlossenAm) => k == 1
    ? 'Eine Bewegung nach der Schließung am ${datumText(geschlossenAm)} zählt weiter zum '
        'Kontostand.'
    : '${ganzzahlText(k)} Bewegungen nach der Schließung am ${datumText(geschlossenAm)} '
        'zählen weiter zum Kontostand.';

String _tagMonat(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.';

/// Der Chip unter „abgestimmt bis“: der früheste abweichende Abgleich, dazu
/// die Zahl der übrigen. [abweichungen] darf nicht leer sein.
String abweichungChip(List<({DateTime datum, int cent})> abweichungen) {
  final sortiert = [...abweichungen]..sort((a, b) => a.datum.compareTo(b.datum));
  final erster = sortiert.first;
  final weitere = sortiert.length - 1;
  final text =
      'Abgleich ${_tagMonat(erster.datum)} weicht ab (${euroMitVorzeichen(erster.cent / 100)})';
  return switch (weitere) {
    0 => text,
    1 => '$text + 1 weiterer',
    _ => '$text + ${ganzzahlText(weitere)} weitere',
  };
}

/// Alle Abgleiche weichen um denselben Betrag ab – ein Rat, wo der Fehler
/// steckt.
String gleicheAbweichungText(int n, int cent, DateTime ersterAbgleich) =>
    'Alle ${ganzzahlText(n)} Abgleiche weichen um ${euroMitVorzeichen(cent / 100)} ab. '
    'Entweder stimmt der Anfangsstand nicht, oder vor dem ${datumText(ersterAbgleich)} '
    '(erster Abgleich) fehlt eine Bewegung oder steht doppelt.';

/// Der Zusatz zu [gleicheAbweichungText], wenn bis zum ersten Abgleich noch
/// eingelesene Umsätze offen sind; `null` ohne solche.
String? gleicheAbweichungZusatz(int k) => switch (k) {
      <= 0 => null,
      1 => 'Dazu steht 1 eingelesener Umsatz bis zum ersten Abgleich noch in der Importliste.',
      _ => 'Dazu stehen ${ganzzahlText(k)} eingelesene Umsätze bis zum ersten Abgleich noch in '
          'der Importliste.',
    };

/// Das Warnband im Abgleich: eingelesene Umsätze bis zum gewählten Tag, die
/// noch nicht übernommen sind.
String offeneImportzeilenText(int k) => k == 1
    ? '1 eingelesener Umsatz bis zu diesem Tag ist noch nicht übernommen – die Abweichung '
        'kann daher kommen.'
    : '${ganzzahlText(k)} eingelesene Umsätze bis zu diesem Tag sind noch nicht übernommen – '
        'die Abweichung kann daher kommen.';

/// Was eine Änderung von Anfangsstand oder Anfangsdatum bewirkt. Ohne
/// Abgleich steht nur der erste Satz.
String anfangsstandFolgeText(Anfangsstandfolge f) {
  final erster = 'Der rechnerische Stand ändert sich ab ${datumText(f.ab)} um '
      '${euroMitVorzeichen(f.aenderungCent / 100)}.';
  final b = f.vorAnfang;
  if (f.vergleichbar + b == 0) return erster;
  if (f.vergleichbar == 0) {
    return b == 1
        ? '$erster Danach zählt kein Abgleich mehr: 1 liegt vor dem Anfangsstand.'
        : '$erster Danach zählt kein Abgleich mehr: ${ganzzahlText(b)} liegen vor dem '
            'Anfangsstand.';
  }
  final von = f.vergleichbar == 1
      ? 'von 1 Abgleich'
      : 'von ${ganzzahlText(f.vergleichbar)} Abgleichen';
  final vor = b == 1
      ? '1 liegt vor dem Anfangsstand und zählt nicht mehr.'
      : '${ganzzahlText(b)} liegen vor dem Anfangsstand und zählen nicht mehr.';
  return '$erster Danach stimmen ${ganzzahlText(f.stimmen)} $von; $vor';
}

/// Die Abweichung des Bankstands vom rechnerischen Stand im Abgleichdialog.
String abweichungText(int cent) {
  if (cent == 0) return 'stimmt';
  final betrag = euro(cent.abs() / 100);
  return cent > 0
      ? 'Laut Bank $betrag mehr als gerechnet'
      : 'Laut Bank $betrag weniger als gerechnet';
}

String _anzahl(int n, String einzahl, String mehrzahl) =>
    n == 1 ? '1 $einzahl' : '${ganzzahlText(n)} $mehrzahl';

String _aufzaehlung(List<String> teile) => switch (teile) {
      [] => '',
      [final einziger] => einziger,
      [...final vordere, final letzter] => '${vordere.join(', ')} und $letzter',
    };

/// Warum sich ein Konto nicht löschen lässt. Das Hauptkonto hat seinen
/// eigenen Satz; sonst die Gruppen, die darauf stehen, und die Verknüpfungen.
/// Ein offenes Konto lässt sich stattdessen schließen.
String loeschsperreText(KontoZeile konto, Kontoverweise v) {
  final name = '„${konto.name}“';
  if (v.hauptkonto) {
    return '$name ist dein Hauptkonto. Mach zuerst ein anderes Konto zum Hauptkonto.';
  }
  final gruppen = [
    if (v.buchungen > 0) _anzahl(v.buchungen, 'Buchung', 'Buchungen'),
    if (v.zahlungen > 0) _anzahl(v.zahlungen, 'Zahlung', 'Zahlungen'),
    if (v.abgleiche > 0) _anzahl(v.abgleiche, 'Abgleich', 'Abgleiche'),
    if (v.einlesevorgaenge > 0)
      _anzahl(v.einlesevorgaenge, 'Einlesevorgang', 'Einlesevorgänge'),
    if (v.offeneImportzeilen > 0)
      _anzahl(v.offeneImportzeilen, 'offene Importzeile', 'offene Importzeilen'),
  ];
  final ziel = _aufzaehlung([
    if (v.zielAusgaben > 0) _anzahl(v.zielAusgaben, 'Ausgabe', 'Ausgaben'),
    // Nach „Zielkonto von“ steht der Dativ.
    if (v.zielVertraege > 0) _anzahl(v.zielVertraege, 'Vertrag', 'Verträgen'),
  ]);
  final verknuepft = v.vermoegenspositionen > 0
      ? _anzahl(v.vermoegenspositionen, 'Vermögensposition', 'Vermögenspositionen')
      : '';

  final String satz;
  if (gruppen.isNotEmpty) {
    final ausserdem = switch ((ziel.isEmpty, verknuepft.isEmpty)) {
      (true, true) => '',
      (false, true) => ' Außerdem ist es Zielkonto von $ziel.',
      (true, false) => ' Außerdem ist es mit $verknuepft verknüpft.',
      (false, false) => ' Außerdem ist es Zielkonto von $ziel und mit $verknuepft verknüpft.',
    };
    satz = '$name lässt sich nicht löschen, weil noch etwas darauf steht: '
        '${gruppen.join(', ')}.$ausserdem';
  } else if (ziel.isNotEmpty) {
    satz = '$name lässt sich nicht löschen, weil es Zielkonto von $ziel ist.'
        '${verknuepft.isEmpty ? '' : ' Außerdem ist es mit $verknuepft verknüpft.'}';
  } else if (verknuepft.isNotEmpty) {
    satz = '$name lässt sich nicht löschen, weil es mit $verknuepft verknüpft ist.';
  } else {
    // Nur das Konto aus der Umstellung ohne alles darauf; die Liste bietet
    // „Löschen …“ dort gar nicht an.
    satz = '$name lässt sich nicht löschen.';
  }
  return konto.geschlossenAm == null ? '$satz Du kannst es stattdessen schließen.' : satz;
}

/// Der Text der Rückfrage „Konto löschen?“: was als Gegenkonto wegfällt und
/// wie viel Importverlauf mitgeht.
String loeschenText(KontoZeile konto, Kontoverweise v) {
  final gegen = [
    if (v.gegenkontoBuchungen > 0) _anzahl(v.gegenkontoBuchungen, 'Buchung', 'Buchungen'),
    if (v.gegenkontoStichworte > 0)
      _anzahl(v.gegenkontoStichworte, 'Stichwort', 'Stichwörter'),
    if (v.gegenkontoImportzeilen > 0)
      _anzahl(v.gegenkontoImportzeilen, 'offene Importzeile', 'offene Importzeilen'),
  ];
  final eintraege = v.gegenkontoBuchungen + v.gegenkontoStichworte + v.gegenkontoImportzeilen;
  return [
    '„${konto.name}“ wird gelöscht.',
    if (gegen.isNotEmpty)
      '${_aufzaehlung(gegen)} ${eintraege == 1 ? 'nennt' : 'nennen'} es als Gegenkonto – '
          'dort fällt das Gegenkonto weg.',
    if (v.importverlauf == 1) '1 Eintrag im Importverlauf wird mitgelöscht.',
    if (v.importverlauf > 1)
      '${ganzzahlText(v.importverlauf)} Einträge im Importverlauf werden mitgelöscht.',
  ].join(' ');
}

/// Das Warnband in „Konto schließen?“, wenn der Stand am Schließtag nicht 0 ist.
String schliessenWarnung(DateTime tag, double stand) =>
    'Der Stand am ${datumText(tag)} ist ${euro(stand)} – ein späterer Ausgleich wird nach '
    'dem Schließen nicht mehr eingelesen.';
