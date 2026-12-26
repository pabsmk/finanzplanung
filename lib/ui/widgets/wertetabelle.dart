import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../termine/titelhinweis.dart';
import 'datentabelle.dart';
import 'tabellenkopf.dart';

/// Eine Wertspalte der [Wertetabelle].
class Wertespalte {
  const Wertespalte(
    this.titel, {
    required this.breite,
    this.betont = false,
    this.titelhinweis = false,
  });

  final String titel;
  final double breite;

  /// Alle Werte der Spalte in betonter Schrift, z. B. die Summe des Haushalts.
  final bool betont;

  /// Siehe [Tabellenspalte.titelhinweis].
  final bool titelhinweis;
}

/// Eine Zeile der [Wertetabelle]: Position, je Wertspalte ein Wert, Hinweis.
class Wertezeile {
  const Wertezeile(this.position, this.werte, {this.hinweis = '', this.summe = false});

  final String position;
  final List<String> werte;
  final String hinweis;

  /// Abgesetzte Zeile mit betonter Schrift (Figma: Art „Summe“).
  final bool summe;
}

/// Tabelle, die eine Rechnung zeigt: links die Position, dann rechtsbündige
/// Wertspalten und ein erläuternder Hinweis (Figma: „Tabelle · Wohngeld nach
/// § 19 WoGG“, „Tabelle/Steuerzeile“).
class Wertetabelle extends StatelessWidget {
  const Wertetabelle({
    super.key,
    required this.titel,
    required this.zusammenfassung,
    required this.spalten,
    required this.zeilen,
    this.hinweisbreite = 280,
    this.aktionen = const [],
    this.positionTitel = 'Position',
    this.leerText = 'Keine Einträge',
    this.onTap,
    this.mindestbreite = 1000,
    this.kopfUmbrechend = false,
  });

  final String titel;
  final String zusammenfassung;
  final List<Wertespalte> spalten;
  final List<Wertezeile> zeilen;
  final double hinweisbreite;

  /// Buttons im Kartenkopf: Beschriftung und Aktion; ohne Aktion ist der
  /// Button ausgegraut.
  final List<(String, VoidCallback?)> aktionen;

  /// Kopf der ersten Spalte.
  final String positionTitel;

  /// Text, wenn es keine Zeilen gibt.
  final String leerText;

  /// Macht die Zeilen antippbar, z. B. zum Bearbeiten.
  final ValueChanged<int>? onTap;

  /// Breite, unter der sich die Tabelle waagerecht verschieben lässt; 0 in
  /// einem Dialog, in dem sie so breit wird wie der Platz.
  final double mindestbreite;

  /// `true`: Der Kopf bleibt beim waagerechten Verschieben stehen, und fehlt der
  /// Platz, rücken die [aktionen] unter die Zusammenfassung und untereinander –
  /// für Köpfe, in denen Namen stehen.
  final bool kopfUmbrechend;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);

    // Auch große Beträge und lange Angaben bleiben in ihrer Spalte.
    Widget wert(String inhalt, TextStyle? stil) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(inhalt, style: stil),
        );

    final knoepfe = [
      for (final (beschriftung, aktion) in aktionen)
        TextButton(onPressed: aktion, child: Text(beschriftung)),
    ];

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 40,
      kopfFest: kopfUmbrechend,
      mindestbreite: mindestbreite,
      hervorgehoben: (i) => zeilen[i].summe,
      leerText: leerText,
      onTap: onTap,
      kopf: Tabellenkopf(
        titel,
        zusammenfassung,
        umbrechend: kopfUmbrechend,
        aktion: aktionen.isEmpty
            ? null
            : kopfUmbrechend
                ? Wrap(alignment: WrapAlignment.end, children: knoepfe)
                : Row(mainAxisSize: MainAxisSize.min, children: knoepfe),
      ),
      spalten: [
        Tabellenspalte(positionTitel),
        for (final s in spalten)
          Tabellenspalte(
            s.titel,
            breite: s.breite,
            rechts: true,
            titelhinweis: s.titelhinweis,
          ),
        Tabellenspalte('Hinweis', breite: hinweisbreite),
      ],
      zeilen: zeilen.length,
      zellen: (context, i) {
        final z = zeilen[i];
        final stil = z.summe ? betont : normal;
        return [
          Titelhinweis(
            titel: z.position,
            stil: stil,
            child: Text(z.position, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
          ),
          for (final (j, s) in spalten.indexed)
            wert(j < z.werte.length ? z.werte[j] : '', s.betont ? betont : stil),
          Titelhinweis(
            titel: z.hinweis,
            stil: klein,
            zeilen: 2,
            child: Text(z.hinweis, maxLines: 2, overflow: TextOverflow.ellipsis, style: klein),
          ),
        ];
      },
    );
  }
}
