import 'package:material_ui/material_ui.dart';

/// Der Platz für die Bezeichnung über einem umrandeten Eingabefeld: Dort steht sie
/// auf drei Viertel verkleinert, mit 16 Abstand zu beiden Rändern – 12 vom Inhalt
/// und 4 von der Lücke im Rahmen.
double platzUeberDemFeld(double breite) => (breite - 2 * 16) / 0.75;

/// Legt den ganzen [titel] als Tooltip um [child], aber nur, wenn er in der
/// Schrift [stil] nicht in [zeilen] Zeilen passt und dort mit „…“ endet. Hat er
/// weniger Platz als [child], rechnet [platz] ihn aus dessen Breite aus.
/// Vorlesehilfen bekommen den Titel schon ganz aus [child], nicht noch einmal
/// aus dem Tooltip.
class Titelhinweis extends StatelessWidget {
  const Titelhinweis({
    super.key,
    required this.titel,
    required this.stil,
    this.zeilen = 1,
    this.platz,
    required this.child,
  });

  final String titel;
  final TextStyle? stil;
  final int zeilen;
  final double Function(double breite)? platz;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, grenzen) {
        final maler = TextPainter(
          text: TextSpan(text: titel, style: DefaultTextStyle.of(context).style.merge(stil)),
          maxLines: zeilen,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: platz?.call(grenzen.maxWidth) ?? grenzen.maxWidth);
        final gekuerzt = maler.didExceedMaxLines;
        maler.dispose();
        if (!gekuerzt) return child;
        return Tooltip(
          message: titel,
          excludeFromSemantics: true,
          constraints: const BoxConstraints(maxWidth: 420),
          child: child,
        );
      });
}
