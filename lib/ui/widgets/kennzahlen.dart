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
    this.umbrechen = false,
    this.zusatzEinzeilig = false,
  });

  final String bezeichnung;
  final String wert;
  final String zusatz;

  /// Farbe des Zusatzes; ohne Angabe wie bisher gedämpft.
  final Color zusatzFarbe;

  /// Bezeichnung und Zusatz brechen um, statt gekürzt zu werden; die Karte wird
  /// dann höher. Ein zu breiter Wert wird kleiner, seine Zeile bleibt gleich hoch.
  final bool umbrechen;

  /// Der Zusatz endet auch mit [umbrechen] nach einer Zeile mit „…“ – für einen
  /// Namen; den ganzen nennt der Aufrufer in einem Tooltip.
  final bool zusatzEinzeilig;

  static double _zeilenhoehe(BuildContext context, TextStyle? stil) =>
      MediaQuery.textScalerOf(context).scale(stil?.fontSize ?? 0) * (stil?.height ?? 1);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final zeilen = umbrechen ? null : 1;
    final ueberlauf = umbrechen ? null : TextOverflow.ellipsis;
    final wertstil = text.headlineSmall?.copyWith(color: AppFarben.textPrimaer);
    final wertzeile = Text(
      wert,
      maxLines: 1,
      overflow: umbrechen ? null : TextOverflow.ellipsis,
      style: wertstil,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bezeichnung,
              maxLines: zeilen,
              overflow: ueberlauf,
              style: text.labelLarge?.copyWith(color: AppFarben.textSekundaer),
            ),
            const SizedBox(height: Mass.abstand4),
            if (umbrechen)
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: _zeilenhoehe(context, wertstil)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: wertzeile,
                ),
              )
            else
              wertzeile,
            const SizedBox(height: Mass.abstand4),
            Text(
              zusatz,
              maxLines: zusatzEinzeilig ? 1 : zeilen,
              overflow: zusatzEinzeilig ? TextOverflow.ellipsis : ueberlauf,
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
    this.umbrechen = false,
  });

  final String bezeichnung;
  final String wert;

  /// Farbe des Werts; ohne Angabe wie bisher die Hauptfarbe.
  final Color wertFarbe;

  /// Bezeichnung und Wert brechen um, statt die Bezeichnung zu kürzen; die
  /// Zeile wird dann höher. Der Wert nimmt höchstens drei Fünftel der Breite.
  final bool umbrechen;

  /// Höhe einer Zeile; das Cashflow-Diagramm neben „Bestand und Schulden“ richtet sich danach.
  static const double hoehe = 40;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final wertstil = text.labelLarge?.copyWith(color: wertFarbe);
    const linie = BoxDecoration(
      border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
    );
    if (umbrechen) {
      return Container(
        constraints: const BoxConstraints(minHeight: hoehe),
        padding: const EdgeInsets.symmetric(vertical: Mass.abstand4),
        decoration: linie,
        child: LayoutBuilder(
          builder: (context, grenzen) => Row(
            children: [
              Expanded(
                child: Text(
                  bezeichnung,
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ),
              const SizedBox(width: Mass.abstand12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: grenzen.maxWidth * 0.6),
                child: Text(wert, textAlign: TextAlign.end, style: wertstil),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      height: hoehe,
      decoration: linie,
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
          Text(wert, style: wertstil),
        ],
      ),
    );
  }
}
