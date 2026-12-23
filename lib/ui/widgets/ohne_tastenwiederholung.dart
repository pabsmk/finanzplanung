import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lässt einen Knopf nur auf einen neuen Tastendruck wirken, nicht auf die
/// Wiederholungen einer gehaltenen Eingabe- oder Leertaste.
///
/// Für Knöpfe, deren Platz nach dem Auslösen ein anderer einnimmt: Schließt
/// die Eingabetaste einen Dialog, liegt der Fokus wieder in der Zeile, und
/// aus „Abhaken“ ist dort „Zurücknehmen“ geworden. Ohne diese Hülle nähme die
/// noch gedrückte Taste den eben gesetzten Haken gleich wieder zurück.
///
/// Ebenso für anklickbare Zeilen und die Einträge der Seitenleiste: Dorthin
/// fällt der Fokus, wenn die Zeile verschwindet, auf der die Taste gedrückt
/// wurde. Nur um Flächen ohne Eingabefeld legen – in einem Textfeld soll eine
/// gehaltene Leertaste weiter schreiben.
class OhneTastenwiederholung extends StatelessWidget {
  const OhneTastenwiederholung({super.key, required this.child});

  final Widget child;

  static final _tasten = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
  };

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, ereignis) =>
            ereignis is KeyRepeatEvent && _tasten.contains(ereignis.logicalKey)
                ? KeyEventResult.handled
                : KeyEventResult.ignored,
        child: child,
      );
}
