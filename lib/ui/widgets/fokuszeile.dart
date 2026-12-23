import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'ohne_tastenwiederholung.dart';

/// Eine Zeile einer Karte, die man anklickt: mindestens [hoehe] hoch, mit
/// einer Linie darunter. Überfahren hinterlegt die ganze Zeile grau, der Fokus
/// umrandet sie in der Hauptfarbe – so sieht, wer mit der Tastatur arbeitet,
/// wo er steht, auch wenn die Maus über einer anderen Zeile liegt. Eingabe-
/// und Leertaste lösen die Zeile aus, gehalten nur einmal: Sonst klappte eine
/// Zeile fortlaufend auf und zu, und die Taste, die einen Dialog speichert,
/// öffnete ihn gleich wieder.
///
/// Mindestens, nicht genau: Bei großer Systemschrift wächst die Zeile mit,
/// statt unten abzuschneiden.
class Fokuszeile extends StatefulWidget {
  const Fokuszeile({super.key, required this.onTap, required this.child});

  /// Mindesthöhe der Zeile – wie die Zeilen der Tabellen.
  static const double hoehe = 48;

  /// Seitlicher Abstand des Fokusrahmens von der Zeile.
  static const double fokusAbstand = 6;

  final VoidCallback onTap;
  final Widget child;

  @override
  State<Fokuszeile> createState() => _FokuszeileState();
}

class _FokuszeileState extends State<Fokuszeile> {
  var _fokus = false;

  @override
  Widget build(BuildContext context) {
    return OhneTastenwiederholung(
      child: InkWell(
        onTap: widget.onTap,
        // Den Fokus zeigt die Umrandung, nicht dieselbe Fläche wie beim Überfahren.
        focusColor: Colors.transparent,
        onFocusChange: (fokus) {
          if (mounted) setState(() => _fokus = fokus);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: Fokuszeile.hoehe),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              widget.child,
              // Der Rahmen steht ein Stück neben der Zeile, damit er Text und
              // Symbol nicht berührt; der Innenrand der Karte hat Platz dafür.
              if (_fokus)
                Positioned(
                  left: -Fokuszeile.fokusAbstand,
                  right: -Fokuszeile.fokusAbstand,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: AppFarben.primaer, width: 2),
                        borderRadius: BorderRadius.circular(Mass.radiusKlein / 2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
