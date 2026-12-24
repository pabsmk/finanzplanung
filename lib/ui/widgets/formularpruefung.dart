import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Prüft das [formular] eines Dialogs vor dem Speichern. Gibt es einen Fehler,
/// rollt der Dialog zum obersten Feld damit, samt Bezeichnung und Fehlertext: In
/// einem langen Dialog läge es sonst außerhalb des Bildes, und es sähe aus, als
/// geschähe nichts.
bool formularGueltig(GlobalKey<FormState> formular) {
  double oberkante(FormFieldState<Object?> feld) =>
      (feld.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
  final falsch = formular.currentState!.validateGranularly().toList();
  if (falsch.isEmpty) return true;
  final erstes = falsch.reduce((a, b) => oberkante(b) < oberkante(a) ? b : a);
  // Erst mit dem nächsten Bild steht der Fehlertext unter dem Feld.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!erstes.mounted) return;
    final lage = Scrollable.of(erstes.context).position;
    Scrollable.ensureVisible(
      erstes.context,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    final vorher = lage.pixels;
    Scrollable.ensureVisible(
      erstes.context,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
    // Die Bezeichnung ragt über die Oberkante des Felds hinaus.
    if (lage.pixels < vorher) {
      lage.jumpTo(max(lage.minScrollExtent, lage.pixels - Mass.abstand8));
    }
  });
  return false;
}
