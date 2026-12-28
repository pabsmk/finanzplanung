import '../../domain/steuer/erklaerung.dart' show erklaerungAusKennung;
import '../../domain/termine/termine.dart';
import '../shell/modul.dart';

/// Modul, in dem die Quelle eines Termins gepflegt wird; `null` bei eigenen
/// Terminen, die der Termindialog öffnet.
Modul? modulFuer(Terminquelle quelle) => switch (quelle) {
      Terminquelle.vertraege => Modul.vertraege,
      Terminquelle.zaehler => Modul.zaehler,
      Terminquelle.nebenkosten => Modul.zaehler,
      Terminquelle.kredite => Modul.kredite,
      Terminquelle.sparziele => Modul.vermoegen,
      Terminquelle.abrechnungen => Modul.jahresplan,
      Terminquelle.eigene => null,
      Terminquelle.steuer => Modul.steuer,
      Terminquelle.baufinanzierung => Modul.baufinanzierung,
      Terminquelle.rente => Modul.rente,
      Terminquelle.posten => Modul.posten,
      Terminquelle.zuschuesse => Modul.zuschuesse,
    };

/// Ob der Termin [e] eine Ausgabe betrifft. Solche Termine öffnen
/// „Einnahmen & Ausgaben“ im Reiter „Ausgaben“.
bool oeffnetAusgaben(Termineintrag e) =>
    e.art == Terminart.ausgabeFaellig || e.art == Terminart.ausgabeEndet;

/// Ob der Termin [e] eine bewilligte Leistung betrifft. Solche Termine öffnen
/// „Zuschüsse“ an der Karte „Bewilligte Leistungen“.
bool oeffnetBewilligungen(Termineintrag e) => e.art == Terminart.weiterantrag;

/// Wohin „Zähler & Nebenkosten“ springt. Ohne [objektId] stehen alle Wohnungen
/// da; [nebenkosten] wählt den Bereich, ohne [abrechnungId] deren Liste.
typedef Nebenkostenziel = ({
  bool nebenkosten,
  int? objektId,
  int? abrechnungId,
  int? zaehlerId,
});

/// Das Ziel eines Termins der Zähler oder der Nebenkosten; sonst `null`.
/// [wohnungen] nennt zu jedem Zähler seine Wohnung; fehlt sie, steht „Alle“ da.
Nebenkostenziel? nebenkostenzielVon(
  Termineintrag eintrag, {
  Map<int, int?> wohnungen = const {},
}) {
  final zaehlerId = int.tryParse(eintrag.kennung ?? '');
  return switch (eintrag.quelle) {
    Terminquelle.nebenkosten => (
        nebenkosten: true,
        objektId: eintrag.wohnungId,
        abrechnungId: eintrag.abrechnungId,
        zaehlerId: null,
      ),
    Terminquelle.zaehler => (
        nebenkosten: false,
        objektId: wohnungen[zaehlerId],
        abrechnungId: null,
        zaehlerId: zaehlerId,
      ),
    _ => null,
  };
}

/// Das Steuerjahr eines Termins der Steuer aus seiner Kennung, bei einer
/// Vorauszahlung aus dem Eintrag selbst; `null` bei anderen Terminen und wenn
/// die Kennung nicht zu lesen ist. Solche Termine öffnen das Modul „Steuer“
/// mit diesem Jahr.
int? steuerjahrVon(Termineintrag eintrag) => switch (eintrag.art) {
      Terminart.steuererklaerung ||
      Terminart.bescheidPruefen ||
      Terminart.steuernachzahlung =>
        erklaerungAusKennung(eintrag.kennung ?? '')?.steuerjahr,
      Terminart.steuervorauszahlung => eintrag.steuerjahr,
      _ => null,
    };
