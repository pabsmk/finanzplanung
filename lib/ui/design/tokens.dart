import 'package:material_ui/material_ui.dart';

/// Farben aus der Figma-Datei „Finanzplanung – App-Design“
/// (Variablensammlung „Farben“, Modus „Hell“). Die Namen entsprechen den
/// Figma-Variablen, z. B. `Fläche/Karte` → [flaecheKarte].
abstract final class AppFarben {
  static const primaer = Color(0xFF006B5F);
  static const aufPrimaer = Color(0xFFFFFFFF);
  static const primaerContainer = Color(0xFFA8EFE2);
  static const aufPrimaerContainer = Color(0xFF00201C);
  static const sekundaerContainer = Color(0xFFD3E8E3);
  static const aufSekundaerContainer = Color(0xFF0B1F1C);

  static const flaecheHintergrund = Color(0xFFF4F7F6);
  static const flaecheKarte = Color(0xFFFFFFFF);
  static const flaecheAbgesetzt = Color(0xFFEAEFED);

  static const textPrimaer = Color(0xFF171D1B);
  static const textSekundaer = Color(0xFF4A5653);
  static const textTertiaer = Color(0xFF7A8683);

  static const rahmenStandard = Color(0xFFDCE3E0);
  static const rahmenStark = Color(0xFFBEC9C5);

  static const seitenleisteHintergrund = Color(0xFF0F2A27);
  static const seitenleisteText = Color(0xFFDCEBE7);
  static const seitenleisteTextGedaempft = Color(0xFF8FA8A2);
  static const seitenleisteAktiv = Color(0xFF1E4A44);
  static const seitenleisteAktivText = Color(0xFFB6F2E6);

  static const statusPositiv = Color(0xFF1B7A4C);
  static const statusPositivContainer = Color(0xFFD8F3E3);
  static const statusWarnung = Color(0xFF8A5A00);
  static const statusWarnungContainer = Color(0xFFFFEBC7);
  static const statusKritisch = Color(0xFFB3261E);
  static const statusKritischContainer = Color(0xFFFCDCD8);
  static const statusInfo = Color(0xFF2B5FA8);
  static const statusInfoContainer = Color(0xFFDCE8FF);
  static const statusNeutral = Color(0xFF4A5653);
  static const statusNeutralContainer = Color(0xFFE6EBE9);

  static const diagrammEinnahmen = Color(0xFF0E8A7B);
  static const diagrammAusgaben = Color(0xFFE0A458);
  static const diagrammSaldo = Color(0xFF171D1B);
  static const diagrammReihe4 = Color(0xFF7A5AA6);
}

/// Abstände und Radien (Figma-Variablensammlung „Maße“).
abstract final class Mass {
  static const double abstand4 = 4;
  static const double abstand8 = 8;
  static const double abstand12 = 12;
  static const double abstand16 = 16;
  static const double abstand20 = 20;
  static const double abstand24 = 24;
  static const double abstand32 = 32;

  static const double radiusFeld = 4;
  static const double radiusKlein = 8;
  static const double radiusKarte = 12;
  static const double radiusDialog = 16;

  /// Breite der Seitenleiste im Figma-Entwurf.
  static const double seitenleisteBreite = 264;
}
