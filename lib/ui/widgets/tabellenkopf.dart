import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Kopf einer Tabellenkarte: Titel links, Zusammenfassung rechts und daneben
/// bei Bedarf ein Button.
class Tabellenkopf extends StatelessWidget {
  const Tabellenkopf(
    this.titel,
    this.zusammenfassung, {
    super.key,
    this.aktion,
    this.umbrechend = false,
  });

  final String titel;
  final String zusammenfassung;
  final Widget? aktion;

  /// `true`: Passen Zusammenfassung und [aktion] nicht neben den Titel, rückt
  /// [aktion] unter die Zusammenfassung, statt den Titel zu stauchen. Dafür
  /// muss der Kopf in der sichtbaren Breite der Karte stehen (`kopfFest` der
  /// Datentabelle).
  final bool umbrechend;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final titelstil = text.titleMedium?.copyWith(color: AppFarben.textPrimaer);
    final zusatzstil = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final aktion = this.aktion;
    if (umbrechend && aktion != null) {
      // So hoch wie ein Button samt seiner Tippfläche, damit der Titel auf
      // der Höhe von Zusammenfassung und Button steht.
      final zeile = switch (Theme.of(context).materialTapTargetSize) {
        MaterialTapTargetSize.padded => 48.0,
        MaterialTapTargetSize.shrinkWrap => 40.0,
      };
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: zeile,
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Text(titel, softWrap: false, style: titelstil),
              ),
            ),
            const SizedBox(width: Mass.abstand16),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Mass.abstand16,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(minHeight: zeile),
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(zusammenfassung, textAlign: TextAlign.right, style: zusatzstil),
                    ),
                  ),
                  aktion,
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: Mass.abstand20,
        // Mit Button bleibt der Kopf so hoch wie in Figma (8 + 40 + 8).
        vertical: aktion == null ? Mass.abstand16 : Mass.abstand8,
      ),
      child: Row(
        children: [
          Expanded(child: Text(titel, style: titelstil)),
          Text(zusammenfassung, style: zusatzstil),
          if (aktion != null) ...[const SizedBox(width: Mass.abstand16), aktion],
        ],
      ),
    );
  }
}
