import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Kopf einer Tabellenkarte: Titel links, Zusammenfassung rechts und daneben
/// bei Bedarf ein Button.
class Tabellenkopf extends StatelessWidget {
  const Tabellenkopf(this.titel, this.zusammenfassung, {super.key, this.aktion});

  final String titel;
  final String zusammenfassung;
  final Widget? aktion;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: Mass.abstand20,
        // Mit Button bleibt der Kopf so hoch wie in Figma (8 + 40 + 8).
        vertical: aktion == null ? Mass.abstand16 : Mass.abstand8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(titel, style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
          ),
          Text(zusammenfassung, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
          if (aktion != null) ...[const SizedBox(width: Mass.abstand16), aktion!],
        ],
      ),
    );
  }
}
