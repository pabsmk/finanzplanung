import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Material-3-Thema der App. Typografie ist die M3-Skala in Roboto, wie sie
/// die Figma-Datei über die Textstile des Material 3 Design Kit verwendet.
ThemeData appThema() {
  const schema = ColorScheme(
    brightness: Brightness.light,
    primary: AppFarben.primaer,
    onPrimary: AppFarben.aufPrimaer,
    primaryContainer: AppFarben.primaerContainer,
    onPrimaryContainer: AppFarben.aufPrimaerContainer,
    secondary: AppFarben.primaer,
    onSecondary: AppFarben.aufPrimaer,
    secondaryContainer: AppFarben.sekundaerContainer,
    onSecondaryContainer: AppFarben.aufSekundaerContainer,
    error: AppFarben.statusKritisch,
    onError: AppFarben.aufPrimaer,
    errorContainer: AppFarben.statusKritischContainer,
    onErrorContainer: AppFarben.statusKritisch,
    surface: AppFarben.flaecheHintergrund,
    onSurface: AppFarben.textPrimaer,
    onSurfaceVariant: AppFarben.textSekundaer,
    surfaceContainerLowest: AppFarben.flaecheKarte,
    surfaceContainer: AppFarben.flaecheAbgesetzt,
    outline: AppFarben.rahmenStark,
    outlineVariant: AppFarben.rahmenStandard,
  );

  return ThemeData(
    colorScheme: schema,
    fontFamily: 'Roboto',
    // Flutter zeichnet auf dem Desktop sonst kompakter (Buttons 32 statt 40 px,
    // Felder 48 statt 56 px) als der Figma-Entwurf.
    visualDensity: VisualDensity.standard,
    scaffoldBackgroundColor: AppFarben.flaecheHintergrund,
    cardTheme: const CardThemeData(
      color: AppFarben.flaecheKarte,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Mass.radiusKarte)),
        side: BorderSide(color: AppFarben.rahmenStandard),
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppFarben.rahmenStandard, thickness: 1, space: 1),
    // Figma-Baustein „Eingabefeld“: umrandet, Beschriftung schwebt auf dem Rahmen.
    inputDecorationTheme: const InputDecorationThemeData(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(Mass.radiusFeld)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppFarben.flaecheKarte,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Mass.radiusDialog)),
      ),
    ),
  );
}
