/// Titel und Sätze der Stichwort- und Vertragskästchen – für den Zeilen- und
/// den Sammeldialog des Kontoimports ebenso wie für den Dialog „Gegenbuchung
/// fehlt“ und den Buchungsdialog. Jeder Wortlaut steht nur hier.
///
/// Alle Namen, Tage und Beträge kommen aus dem Kästchen und der Lage; welcher
/// Satz unter einem Kästchen steht, entscheidet `kaestchensatz`.
library;

import '../../core/format.dart';
import '../../domain/kontoimport/stichwortkaestchen.dart';
import '../../domain/kontoimport/zuordnung_konten.dart';

const _kategorieUmbuchung = 'Umbuchung';

const _vertragsarten = {Kaestchenart.vertragMerktZielkonto, Kaestchenart.vertragWechseltZielkonto};

/// Die Kästchen, unter denen der Wirkungssatz von der Kategorie des
/// Stichworts abhängt: Mit einer Kategorie der Ausgaben bleibt es Sparrate.
const _merktKonto = {
  Kaestchenart.stichwortMerktKontoAbgang,
  Kaestchenart.stichwortMerktKontoZugang,
  Kaestchenart.stichwortWechseltKonto,
};

/// Der Titel des Kästchens [k].
String kaestchenTitel(Uebertragslage lage, Kaestchenangebot k) {
  final s = k.anzeigetext;
  return switch (k.art) {
    Kaestchenart.stichwortWirdUmbuchung =>
      'Stichwort „$s“ künftig als Umbuchung auf „${_genannt(lage, k)}“ einordnen',
    Kaestchenart.stichwortMerktKontoAbgang =>
      'Stichwort „$s“ merkt sich das Konto „${_genannt(lage, k)}“',
    Kaestchenart.neuesStichwortAbgang when _kategorie(k) == _kategorieUmbuchung =>
      'Neues Stichwort „$s“: künftig Umbuchung auf „${_genannt(lage, k)}“',
    Kaestchenart.neuesStichwortAbgang =>
      'Neues Stichwort „$s“: künftig ${_kategorie(k)}, Sparrate auf „${_genannt(lage, k)}“',
    Kaestchenart.vertragMerktZielkonto =>
      'Vertrag „${k.vertrag!.vertrag}“ merkt sich das Zielkonto „${_genannt(lage, k)}“',
    Kaestchenart.neuesStichwortZugang =>
      'Neues Stichwort „$s“: künftig Geld von „${_genannt(lage, k)}“',
    Kaestchenart.stichwortMerktKontoZugang =>
      'Stichwort „$s“ merkt sich das Konto „${_genannt(lage, k)}“',
    Kaestchenart.neuesStichwortNieUebertrag =>
      'Neues Stichwort „$s“: künftig ${_kategorie(k)}, nie als Übertrag',
    Kaestchenart.stichwortWechseltKonto =>
      'Stichwort „$s“ merkt sich „${_genannt(lage, k)}“ statt „${_bisherig(lage, k)}“',
    Kaestchenart.vertragWechseltZielkonto => 'Vertrag „${k.vertrag!.vertrag}“ merkt sich das '
        'Zielkonto „${_genannt(lage, k)}“ statt „${_bisherig(lage, k)}“',
  };
}

/// Der eine Satz unter dem Kästchen [k], ob es [angehakt] ist oder nicht.
String kaestchenUntertitel(Uebertragslage lage, Kaestchenangebot k, {required bool angehakt}) {
  final s = k.anzeigetext;
  switch (kaestchensatz(k, angehakt: angehakt)) {
    case Kaestchensatz.wirkungNeuesStichwort:
      return 'Es trifft künftig nur Umsätze mit diesem Text – Datum, Monat und kurze Nummern '
          'dürfen abweichen, lange Nummern wie Karten- und Kontonummern nicht.';
    case Kaestchensatz.wirkungAenderung:
      final konto = _genannt(lage, k);
      if (_vertragsarten.contains(k.art)) {
        return 'Künftig erkennt die App Eingänge auf „$konto“ als Teil dieser Sparrate. '
            'Ab Version 1.7.1 senkt diese Sparrate dann den geplanten Kontostand nicht mehr.';
      }
      if (_merktKonto.contains(k.art) && _mitAusgabenkategorie(lage, k)) {
        return 'Künftig bucht die App Abbuchungen mit „$s“ als Sparrate auf „$konto“ '
            '(bleibt Ausgabe).';
      }
      return 'Künftig bucht die App Abbuchungen mit „$s“ als Umbuchung auf „$konto“ (zählt '
          'nicht als Ausgabe) und Eingänge mit „$s“ als Geld von einem deiner Konten.';
    case Kaestchensatz.andersGebucht:
      final grund = k.grund;
      if (grund is! GrundAndersGebucht) {
        throw ArgumentError.value(
            k.grund, 'k.grund', 'Der Satz braucht den anders gebuchten Umsatz.');
      }
      final weitere = switch (grund.weitere) {
        0 => '',
        1 => ' und 1 weiterer',
        final n => ' und ${ganzzahlText(n)} weitere',
      };
      return 'Das Kästchen ist leer, weil ein Umsatz mit fast gleichem Text anders gebucht ist: '
          '${_treffer(lage, grund.treffer)}$weitere. Ist dieser Umsatz auch ein Übertrag, setze '
          'den Haken trotzdem.';
    case Kaestchensatz.abbuchungenVomKontoSelbst:
      final grund = k.grund as GrundAbbuchungenVomKontoSelbst;
      final y = lage.konto(grund.konto)!.name;
      final abbuchungen = grund.anzahl == 1
          ? '1 Abbuchung'
          : '${ganzzahlText(grund.anzahl)} Abbuchungen';
      return 'Das Stichwort „$s“ passt auch auf $abbuchungen von „$y“ selbst, deshalb ist das '
          'Kästchen leer. Ein genaueres Stichwort legst du unter Einstellungen › Stichwörter an.';
    case Kaestchensatz.eingangAufBisherigemKonto:
      final grund = k.grund as GrundEingangAufBisherigemKonto;
      final anfang = 'Das Kästchen ist leer, weil auf „${_bisherig(lage, k)}“ erst am '
          '${_tagMonat(grund.tag)} ein Eingang mit „$s“ gebucht wurde.';
      final konto = _genannt(lage, k);
      return grund.fuerVertrag
          ? '$anfang Zahlt der Vertrag künftig auf „$konto“, setze den Haken trotzdem.'
          : '$anfang Geht das Geld künftig auf „$konto“, setze den Haken trotzdem.';
  }
}

String _tagMonat(DateTime d) => datumText(d).substring(0, 6);

/// Der Name des Kontos, das das Kästchen nennt; beim Vertrag sein Zielkonto.
String _genannt(Uebertragslage lage, Kaestchenangebot k) =>
    lage.konto(k.vertrag?.zielkontoId ?? k.genanntesKonto!)!.name;

String _kategorie(Kaestchenangebot k) => k.kategorie ?? k.stichwort!.kategorie;

/// Hat das Stichwort eine Kategorie der Ausgaben (nicht „Umbuchung“)?
bool _mitAusgabenkategorie(Uebertragslage lage, Kaestchenangebot k) {
  final kategorie = k.stichwort?.kategorie;
  return kategorie != null &&
      kategorie != _kategorieUmbuchung &&
      lage.ausgaben.contains(kategorie);
}

/// Der Name des Kontos, das sich das Stichwort bzw. der Vertrag bisher merkt.
String _bisherig(Uebertragslage lage, Kaestchenangebot k) {
  final vertrag = k.vertrag;
  final konto = vertrag != null
      ? lage.vertraege[vertrag.vertrag]!.zielkontoId
      : lage.stichworte.firstWhere((s) => s.id == k.stichwort!.ersetztId).gegenkontoId;
  return lage.konto(konto!)!.name;
}

/// Der anders gebuchte Umsatz: Konto, Tag, Betrag ohne Vorzeichen und Text.
String _treffer(Uebertragslage lage, Knoten treffer) {
  final (int konto, DateTime datum, String betrag, String text) = switch (treffer.art) {
    Knotenart.buchung => _buchung(lage, treffer.id),
    Knotenart.zahlung => _zahlung(lage, treffer.id),
    Knotenart.zeile => _zeile(lage, treffer.id),
  };
  return '${lage.konto(konto)!.name} ${_tagMonat(datum)} $betrag „$text“';
}

typedef _Umsatz = (int konto, DateTime datum, String betrag, String text);

_Umsatz _buchung(Uebertragslage lage, int id) {
  final b = lage.buchungen.firstWhere((b) => b.id == id);
  return (b.kontoId, b.datum, euro(b.cent / 100), b.text);
}

_Umsatz _zahlung(Uebertragslage lage, int id) {
  final z = lage.zahlungen.firstWhere((z) => z.id == id);
  return (z.kontoId, z.datum, euro(z.cent / 100), z.text);
}

_Umsatz _zeile(Uebertragslage lage, int id) {
  final z = lage.zeilen.firstWhere((z) => z.id == id);
  return (z.kontoId, z.datum, euro(z.betrag.abs()), z.text);
}
