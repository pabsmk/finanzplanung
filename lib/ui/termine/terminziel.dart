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
    };

/// Ob der Termin [e] eine Ausgabe betrifft. Solche Termine öffnen
/// „Einnahmen & Ausgaben“ im Reiter „Ausgaben“.
bool oeffnetAusgaben(Termineintrag e) =>
    e.art == Terminart.ausgabeFaellig || e.art == Terminart.ausgabeEndet;
