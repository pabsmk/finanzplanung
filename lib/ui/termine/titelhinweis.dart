import 'package:material_ui/material_ui.dart';

/// Legt den ganzen [titel] als Tooltip um [child], aber nur, wenn er in der
/// Schrift [stil] nicht in [zeilen] Zeilen passt und dort mit „…“ endet. Hat er
/// weniger Platz als [child], rechnet [platz] ihn aus dessen Breite aus.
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
          constraints: const BoxConstraints(maxWidth: 420),
          child: child,
        );
      });
}
