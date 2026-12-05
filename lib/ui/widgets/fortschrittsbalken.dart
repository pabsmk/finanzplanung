import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Waagerechter Balken auf einer hellen Spur; [anteil] von 0 bis 1.
class Fortschrittsbalken extends StatelessWidget {
  const Fortschrittsbalken({
    super.key,
    required this.anteil,
    this.farbe = AppFarben.diagrammAusgaben,
  });

  final double anteil;
  final Color farbe;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(4));
    return Container(
      height: 8,
      decoration: const BoxDecoration(color: AppFarben.flaecheAbgesetzt, borderRadius: radius),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        // Auch der kleinste Wert bleibt als Punkt sichtbar; null bleibt leer.
        widthFactor: anteil <= 0 ? 0 : anteil.clamp(0.02, 1).toDouble(),
        child: DecoratedBox(decoration: BoxDecoration(color: farbe, borderRadius: radius)),
      ),
    );
  }
}
