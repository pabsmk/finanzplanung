import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'kennzahlen.dart';

/// Karte mit Titel und Zeilen aus Bezeichnung und Wert (Figma: z. B. die
/// Karten „Abrechnung & Eckdaten“ und „Darlehen“).
class Kennzahlkarte extends StatelessWidget {
  const Kennzahlkarte({
    super.key,
    required this.titel,
    required this.zeilen,
    this.aktion,
    this.umbrechen = false,
  });

  final String titel;
  final List<(String, String)> zeilen;

  /// Button rechts neben dem Titel.
  final Widget? aktion;

  /// Lange Zeilen brechen um, siehe [Kennzahlzeile.umbrechen].
  final bool umbrechen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kopf = Row(
      children: [
        Expanded(
          child: Text(titel, style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
        ),
        ?aktion,
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Mit Button ist der Kopf so hoch wie der Button.
            if (aktion == null) kopf else SizedBox(height: 40, child: kopf),
            for (final (bezeichnung, wert) in zeilen) ...[
              const SizedBox(height: Mass.abstand4),
              Kennzahlzeile(bezeichnung: bezeichnung, wert: wert, umbrechen: umbrechen),
            ],
          ],
        ),
      ),
    );
  }
}
