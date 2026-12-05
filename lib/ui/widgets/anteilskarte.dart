import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../design/tokens.dart';
import 'fortschrittsbalken.dart';

/// Karte, die Beträge als Balken vergleicht – größter zuerst, mit Anteil an
/// der Summe (Figma: „Karte · Ausgaben nach Kategorie“).
class Anteilskarte extends StatelessWidget {
  const Anteilskarte({
    super.key,
    required this.titel,
    required this.zeilen,
    required this.leerText,
  });

  final String titel;

  /// Zeilen ohne Betrag werden nicht gezeigt.
  final List<({String name, double betrag})> zeilen;

  /// Text, wenn keine Zeile einen Betrag hat.
  final String leerText;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sichtbar = zeilen.where((z) => z.betrag > 0).toList()
      ..sort((a, b) => b.betrag.compareTo(a.betrag));
    final summe = sichtbar.fold<double>(0, (s, z) => s + z.betrag);
    final groesster = sichtbar.isEmpty ? 0.0 : sichtbar.first.betrag;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    titel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                Text(
                  'Summe ${euro(summe)}',
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand4),
            if (sichtbar.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Mass.abstand12),
                child: Text(
                  leerText,
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ),
            for (final (i, z) in sichtbar.indexed) ...[
              if (i > 0) const SizedBox(height: Mass.abstand4),
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    SizedBox(
                      width: 170,
                      child: Text(
                        z.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    Expanded(child: Fortschrittsbalken(anteil: z.betrag / groesster)),
                    const SizedBox(width: Mass.abstand12),
                    SizedBox(
                      width: 92,
                      child: Text(
                        euro(z.betrag),
                        textAlign: TextAlign.right,
                        style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
                      ),
                    ),
                    const SizedBox(width: Mass.abstand12),
                    SizedBox(
                      width: 44,
                      child: Text(
                        prozent(z.betrag / summe),
                        textAlign: TextAlign.right,
                        style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
