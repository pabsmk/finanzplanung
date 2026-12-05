import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Zwei Zeilen in einer Tabellenzelle: oben betont, unten klein.
class Zweizeilig extends StatelessWidget {
  const Zweizeilig(this.oben, this.unten, {super.key, this.rechts = false});

  final String oben;
  final String unten;
  final bool rechts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          oben,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
        ),
        Text(
          unten,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      ],
    );
  }
}
