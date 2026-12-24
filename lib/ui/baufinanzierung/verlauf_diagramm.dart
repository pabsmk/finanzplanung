import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/baufinanzierung/baufinanzierung.dart';
import '../design/tokens.dart';

/// Glatter Höchstwert der Betragsachse, z. B. 300.000 für 280.000.
double achsenmaximum(double wert) {
  if (wert <= 0) return 1;
  // Als Kommazahl: Mit ganzen Zahlen liefe die Potenz ab 19 Stellen über.
  final stufe = math.pow(10.0, (math.log(wert) / math.ln10).floor()).toDouble();
  for (final faktor in const [1.0, 1.5, 2.0, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0]) {
    if (faktor * stufe >= wert) return faktor * stufe;
  }
  return 10 * stufe;
}

/// Restschuld am Ende jedes Darlehensjahres als Balken – in der Zinsbindung
/// und im Anschluss in verschiedenen Farben (Diagramm im Blatt Baufinanzierung).
class VerlaufDiagramm extends StatelessWidget {
  const VerlaufDiagramm({super.key, required this.darlehen, required this.verlauf});

  static const farbeZinsbindung = AppFarben.primaer;
  static const farbeAnschluss = AppFarben.diagrammSaldo;

  final double darlehen;
  final List<Verlaufsjahr> verlauf;

  @override
  Widget build(BuildContext context) {
    final achse = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textTertiaer);
    final maxY = achsenmaximum(
      verlauf.fold(darlehen, (hoechst, j) => math.max(hoechst, j.restschuld)),
    );
    // Etwa fünf Jahre sind beschriftet, das erste immer.
    final schritt = math.max(1, ((verlauf.length - 1) / 4).round());
    const ohne = AxisTitles(sideTitles: SideTitles());

    return LayoutBuilder(
      builder: (context, grenzen) => BarChart(
        BarChartData(
          minY: 0,
          maxY: maxY,
          alignment: BarChartAlignment.spaceAround,
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: maxY / 2,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: AppFarben.rahmenStandard, strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles: ohne,
            rightTitles: ohne,
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 76,
                interval: maxY / 2,
                getTitlesWidget: (wert, meta) =>
                    SideTitleWidget(meta: meta, child: Text(euroGanz(wert), style: achse)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                getTitlesWidget: (x, meta) {
                  final i = x.round();
                  return i % schritt != 0 || i >= verlauf.length
                      ? const SizedBox.shrink()
                      : SideTitleWidget(
                          meta: meta,
                          child: Text('${verlauf[i].jahr}', style: achse),
                        );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => AppFarben.textPrimaer,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (gruppe, _, balken, _) => BarTooltipItem(
                '${verlauf[gruppe.x].jahr}: ${euro(balken.toY)}',
                Theme.of(context).textTheme.bodySmall!.copyWith(color: AppFarben.flaecheKarte),
              ),
            ),
          ),
          barGroups: [
            for (final (i, jahr) in verlauf.indexed)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: jahr.restschuld,
                    color: jahr.inZinsbindung ? farbeZinsbindung : farbeAnschluss,
                    // Auch vierzig Jahre passen nebeneinander.
                    width: math.min(24, (grenzen.maxWidth - 76) / verlauf.length * 0.6),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
