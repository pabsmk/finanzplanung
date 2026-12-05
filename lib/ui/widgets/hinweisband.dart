import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'status_chip.dart';

/// Figma: „Hinweis · …“ – farbiges Band mit einem Satz und einer Randnotiz.
class Hinweisband extends StatelessWidget {
  const Hinweisband({super.key, required this.typ, required this.text, this.zusatz});

  final StatusTyp typ;
  final String text;

  /// Kleiner Text am rechten Rand.
  final String? zusatz;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand16, vertical: Mass.abstand12),
      decoration: BoxDecoration(
        color: typ.hintergrund,
        borderRadius: BorderRadius.circular(Mass.radiusKarte),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: typ.farbe, shape: BoxShape.circle),
          ),
          const SizedBox(width: Mass.abstand12),
          Expanded(
            child: Text(text, style: stil.bodyMedium?.copyWith(color: AppFarben.textPrimaer)),
          ),
          if (zusatz != null) ...[
            const SizedBox(width: Mass.abstand12),
            Text(zusatz!, style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
          ],
        ],
      ),
    );
  }
}
