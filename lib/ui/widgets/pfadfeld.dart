import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Figma: „Pfad · …“ – abgesetztes Feld mit einer Bezeichnung und einem
/// Ordner, der nur gezeigt und nicht getippt wird.
class Pfadfeld extends StatelessWidget {
  const Pfadfeld({super.key, required this.bezeichnung, required this.ordner});

  final String bezeichnung;
  final String ordner;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand16, vertical: Mass.abstand12),
      decoration: BoxDecoration(
        color: AppFarben.flaecheAbgesetzt,
        borderRadius: BorderRadius.circular(Mass.radiusKlein),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(bezeichnung, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
          const SizedBox(height: 2),
          Text(ordner, style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
        ],
      ),
    );
  }
}
