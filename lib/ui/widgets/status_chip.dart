import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Typen des Figma-Bausteins „Status-Chip“.
enum StatusTyp {
  positiv(AppFarben.statusPositiv, AppFarben.statusPositivContainer),
  warnung(AppFarben.statusWarnung, AppFarben.statusWarnungContainer),
  kritisch(AppFarben.statusKritisch, AppFarben.statusKritischContainer),
  info(AppFarben.statusInfo, AppFarben.statusInfoContainer),
  neutral(AppFarben.statusNeutral, AppFarben.statusNeutralContainer);

  const StatusTyp(this.farbe, this.hintergrund);
  final Color farbe;
  final Color hintergrund;
}

/// Kurzer Status-Hinweis mit farbigem Punkt, z. B. „Frist in 28 Tagen“.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.typ, required this.text});

  final StatusTyp typ;
  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: typ.hintergrund,
        borderRadius: BorderRadius.circular(Mass.radiusKlein),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: Mass.abstand4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: typ.farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            // In einer schmalen Tabellenspalte wird ein langer Text gekürzt statt abgeschnitten.
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(color: typ.farbe),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
