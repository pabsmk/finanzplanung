import 'package:material_ui/material_ui.dart';

import 'wertetabelle.dart';

/// Eine Zeile der [Personentabelle] (Figma-Baustein „Tabelle/Steuerzeile“).
class Personenzeile {
  const Personenzeile(
    this.position, {
    this.person1 = '',
    this.person2 = '',
    this.haushalt = '',
    this.hinweis = '',
    this.summe = false,
  });

  final String position;
  final String person1;
  final String person2;
  final String haushalt;
  final String hinweis;

  /// Abgesetzte Zeile mit betonter Schrift (Art „Summe“).
  final bool summe;
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Steuerzeile“: je Position die
/// Werte beider Personen, die des Haushalts und ein Hinweis. Die Module
/// Steuer, Rente und Zuschüsse zeigen damit ihre Rechnung.
class Personentabelle extends StatelessWidget {
  const Personentabelle({
    super.key,
    required this.titel,
    required this.zusammenfassung,
    required this.namen,
    required this.zeilen,
    this.aktionen = const [],
  });

  final String titel;
  final String zusammenfassung;

  /// Anzeigenamen von Person 1 und Person 2.
  final (String, String) namen;
  final List<Personenzeile> zeilen;

  /// Buttons im Kartenkopf: Beschriftung und Aktion.
  final List<(String, VoidCallback)> aktionen;

  @override
  Widget build(BuildContext context) => Wertetabelle(
        titel: titel,
        zusammenfassung: zusammenfassung,
        aktionen: aktionen,
        spalten: [
          Wertespalte(namen.$1, breite: 116),
          Wertespalte(namen.$2, breite: 116),
          const Wertespalte('Haushalt', breite: 124, betont: true),
        ],
        zeilen: [
          for (final z in zeilen)
            Wertezeile(
              z.position,
              [z.person1, z.person2, z.haushalt],
              hinweis: z.hinweis,
              summe: z.summe,
            ),
        ],
      );
}
