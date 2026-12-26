import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Suchfeld über einer Tabelle (Figma: „Suchfeld“).
class Suchfeld extends StatelessWidget {
  const Suchfeld({
    super.key,
    required this.controller,
    required this.hinweis,
    required this.onChanged,
    this.focusNode,
    this.breite = 320,
  });

  final TextEditingController controller;

  /// Fokus des Eingabefelds – damit Strg+F die Schreibmarke hineinsetzen kann.
  final FocusNode? focusNode;

  /// Platzhalter, der sagt, wonach gesucht wird.
  final String hinweis;
  final ValueChanged<String> onChanged;
  final double breite;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      width: breite,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand16),
      decoration: BoxDecoration(
        color: AppFarben.flaecheKarte,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppFarben.rahmenStandard),
      ),
      child: Row(
        children: [
          const Icon(Icons.search, size: 20, color: AppFarben.textTertiaer),
          const SizedBox(width: Mass.abstand8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
              decoration: InputDecoration.collapsed(
                hintText: hinweis,
                hintStyle: text.bodyMedium?.copyWith(color: AppFarben.textTertiaer),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma-Baustein „Filter-Chip“: wählt einen Filter oder Reiter aus.
class AuswahlChip extends StatelessWidget {
  const AuswahlChip({
    super.key,
    required this.text,
    required this.ausgewaehlt,
    required this.onTap,
  });

  final String text;
  final bool ausgewaehlt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final form = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Mass.radiusKlein),
      side: ausgewaehlt ? BorderSide.none : const BorderSide(color: AppFarben.rahmenStark),
    );
    return Material(
      color: ausgewaehlt ? AppFarben.sekundaerContainer : Colors.transparent,
      shape: form,
      child: InkWell(
        onTap: onTap,
        customBorder: form,
        child: SizedBox(
          height: 32,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Mass.abstand16),
            // widthFactor hält den Chip so breit wie seinen Text – auch dort,
            // wo ihm die Umgebung die ganze Zeile anbietet.
            child: Center(
              widthFactor: 1,
              child: Text(
                text,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color:
                          ausgewaehlt ? AppFarben.aufSekundaerContainer : AppFarben.textSekundaer,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
