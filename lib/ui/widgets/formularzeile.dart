import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Felder eines Formulars nebeneinander, gleich breit und mit 16 px Abstand
/// (Zeilen der Figma-Dialoge).
class Formularzeile extends StatelessWidget {
  const Formularzeile({super.key, required this.felder, this.unten = Mass.abstand20});

  final List<Widget> felder;

  /// Abstand zu dem, was folgt; kleiner, wenn dort ein Infozeichen über den
  /// Rahmen seines Felds ragt.
  final double unten;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: unten),
      child: Row(
        // Fehlertexte unter einem Feld sollen die Nachbarfelder nicht verschieben.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, feld) in felder.indexed) ...[
            if (i > 0) const SizedBox(width: Mass.abstand16),
            Expanded(child: feld),
          ],
        ],
      ),
    );
  }
}
