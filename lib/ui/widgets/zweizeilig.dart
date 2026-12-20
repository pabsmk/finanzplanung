import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Zwei Zeilen in einer Tabellenzelle: oben betont, unten klein.
class Zweizeilig extends StatelessWidget {
  const Zweizeilig(
    this.oben,
    this.unten, {
    super.key,
    this.rechts = false,
    this.ganz = false,
    this.obenFarbe = AppFarben.textPrimaer,
    this.untenFarbe = AppFarben.textSekundaer,
    this.obenNormal = false,
  });

  final String oben;
  final String unten;
  final bool rechts;

  /// Beide Zeilen werden in einer zu schmalen Zelle kleiner, statt mit „…“ zu
  /// enden – für Beträge, die ganz zu lesen sein müssen.
  final bool ganz;

  /// Farbe der oberen Zeile; ohne Angabe wie bisher die Hauptfarbe.
  final Color obenFarbe;

  /// Farbe der unteren Zeile; ohne Angabe wie bisher die Nebenfarbe.
  final Color untenFarbe;

  /// Die obere Zeile in normaler Schrift statt betont – wie eine einzeilige
  /// Textzelle, unter die eine kleine Zeile kommt; ohne Angabe betont.
  final bool obenNormal;

  Widget _zeile(String inhalt, TextStyle? stil) {
    if (!ganz) return Text(inhalt, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: rechts ? Alignment.centerRight : Alignment.centerLeft,
      child: Text(inhalt, maxLines: 1, style: stil),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final obenSchrift = obenNormal ? text.bodyMedium : text.labelLarge;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        _zeile(oben, obenSchrift?.copyWith(color: obenFarbe)),
        _zeile(unten, text.bodySmall?.copyWith(color: untenFarbe)),
      ],
    );
  }
}
