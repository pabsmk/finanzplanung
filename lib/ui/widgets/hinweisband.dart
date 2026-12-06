import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'status_chip.dart';

/// Figma: „Hinweis · …“ – farbiges Band mit einem Satz und einer Randnotiz
/// oder einem Textknopf.
class Hinweisband extends StatelessWidget {
  const Hinweisband({
    super.key,
    required this.typ,
    required this.text,
    this.zusatz,
    this.aktion,
    this.onAktion,
  });

  final StatusTyp typ;
  final String text;

  /// Kleiner Text am rechten Rand.
  final String? zusatz;

  /// Beschriftung eines Textknopfs; ohne [onAktion] ist er ausgegraut.
  final String? aktion;
  final VoidCallback? onAktion;

  /// Schmaler als das, etwa in einem Dialog, steht der Knopf unter dem Satz –
  /// daneben bliebe für den Satz zu wenig Platz.
  static const knopfDaneben = 640.0;

  @override
  Widget build(BuildContext context) {
    final stil = Theme.of(context).textTheme;
    final satz = Text(text, style: stil.bodyMedium?.copyWith(color: AppFarben.textPrimaer));
    final aktion = this.aktion;
    final knopf = aktion == null ? null : TextButton(onPressed: onAktion, child: Text(aktion));

    Widget zeile({required bool darunter}) => Row(
          // Steht der Knopf darunter, gehört der Punkt zur ersten Zeile des Satzes.
          crossAxisAlignment: darunter ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: darunter ? const EdgeInsets.only(top: 6) : null,
              decoration: BoxDecoration(color: typ.farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: Mass.abstand12),
            Expanded(
              child: darunter && knopf != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [satz, const SizedBox(height: Mass.abstand8), knopf],
                    )
                  : satz,
            ),
            if (zusatz != null) ...[
              const SizedBox(width: Mass.abstand12),
              Text(zusatz!, style: stil.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
            ],
            if (knopf != null && !darunter) ...[
              const SizedBox(width: Mass.abstand12),
              knopf,
            ],
          ],
        );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand16, vertical: Mass.abstand12),
      decoration: BoxDecoration(
        color: typ.hintergrund,
        borderRadius: BorderRadius.circular(Mass.radiusKarte),
      ),
      // Ohne Knopf ohne LayoutBuilder: Manche Aufrufer liegen in Dialogen,
      // die ihre Breite aus dem Inhalt messen – das kann ein LayoutBuilder nicht.
      child: knopf == null
          ? zeile(darunter: false)
          : LayoutBuilder(
              builder: (context, grenzen) =>
                  zeile(darunter: grenzen.maxWidth < knopfDaneben),
            ),
    );
  }
}
