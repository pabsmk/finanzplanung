import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// Figma-Baustein „KPI-Karte“: Bezeichnung, großer Wert, erläuternder Zusatz.
class KpiKarte extends StatelessWidget {
  const KpiKarte({
    super.key,
    required this.bezeichnung,
    required this.wert,
    required this.zusatz,
    this.zusatzFarbe = AppFarben.textTertiaer,
  });

  final String bezeichnung;
  final String wert;
  final String zusatz;

  /// Farbe des Zusatzes; ohne Angabe wie bisher gedämpft.
  final Color zusatzFarbe;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bezeichnung,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelLarge?.copyWith(color: AppFarben.textSekundaer),
            ),
            const SizedBox(height: Mass.abstand4),
            Text(
              wert,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
            ),
            const SizedBox(height: Mass.abstand4),
            Text(
              zusatz,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: zusatzFarbe),
            ),
          ],
        ),
      ),
    );
  }
}

/// Figma-Baustein „Dashboard/Kennzahlzeile“: Bezeichnung links, Wert rechts,
/// darunter eine Trennlinie.
class Kennzahlzeile extends StatelessWidget {
  const Kennzahlzeile({
    super.key,
    required this.bezeichnung,
    required this.wert,
    this.wertFarbe = AppFarben.textPrimaer,
  });

  final String bezeichnung;
  final String wert;

  /// Farbe des Werts; ohne Angabe wie bisher die Hauptfarbe.
  final Color wertFarbe;

  /// Höhe einer Zeile; das Cashflow-Diagramm neben „Bestand und Schulden“ richtet sich danach.
  static const double hoehe = 40;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      height: hoehe,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              bezeichnung,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
          const SizedBox(width: Mass.abstand12),
          Text(wert, style: text.labelLarge?.copyWith(color: wertFarbe)),
        ],
      ),
    );
  }
}
