import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Ein Name in einer Tabellenzelle, auf Wunsch mit einer kleinen zweiten Zeile.
/// Beide enden in einer schmalen Spalte mit „…“; dann nennt ein Tooltip für die
/// ganze Zelle, was dort steht.
class Namenszelle extends StatelessWidget {
  const Namenszelle(
    this.name, {
    super.key,
    this.unten = '',
    this.fest = '',
    this.farbe = AppFarben.textPrimaer,
    this.hinweis,
  });

  final String name;
  final String unten;

  /// Das Ende der zweiten Zeile, das nie gekürzt wird, z. B. „ · Anteil ½“.
  final String fest;

  /// Farbe des Namens.
  final Color farbe;

  /// Text des Tooltips; ohne Angabe beide Zeilen.
  final String? hinweis;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final oben = text.labelLarge?.copyWith(color: farbe);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final zweite = '$unten$fest';

    Widget zeile(String inhalt, TextStyle? stil) =>
        Text(inhalt, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);

    final zelle = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        zeile(name, oben),
        if (fest.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [Flexible(child: zeile(unten, klein)), Text(fest, maxLines: 1, style: klein)],
          )
        else if (unten.isNotEmpty)
          zeile(unten, klein),
      ],
    );

    return LayoutBuilder(builder: (context, grenzen) {
      bool zuBreit(String inhalt, TextStyle? stil) {
        final maler = TextPainter(
          text: TextSpan(text: inhalt, style: DefaultTextStyle.of(context).style.merge(stil)),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final breite = maler.width;
        maler.dispose();
        return breite > grenzen.maxWidth;
      }

      if (!zuBreit(name, oben) && !zuBreit(zweite, klein)) return zelle;
      return Tooltip(
        message: hinweis ?? (zweite.isEmpty ? name : '$name\n$zweite'),
        excludeFromSemantics: true,
        constraints: const BoxConstraints(maxWidth: 420),
        child: zelle,
      );
    });
  }
}
