import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../domain/kredite/tilgungsplan.dart';
import '../design/tokens.dart';

/// Verlauf der Restschuld: tatsächlicher bzw. prognostizierter Verlauf gegen
/// den Ursprungsplan des Vertrags (Diagramm im Blatt Tilgungsplan).
class RestschuldDiagramm extends StatelessWidget {
  const RestschuldDiagramm({
    super.key,
    required this.kreditsumme,
    required this.ersteRate,
    required this.plan,
  });

  final double kreditsumme;
  final DateTime ersteRate;
  final Tilgungsplan plan;

  /// Abstand der Beschriftungen auf der Zeitachse, sodass etwa vier bis
  /// sechs Monate beschriftet sind.
  static double _zeitraster(double monate) {
    if (monate <= 24) return 6;
    if (monate <= 72) return 12;
    if (monate <= 144) return 24;
    return 60;
  }

  @override
  Widget build(BuildContext context) {
    final achse = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textTertiaer);

    // x = Anzahl gezahlter Raten; 0 ist der Auszahlungsstand vor der ersten Rate.
    final verlauf = [
      FlSpot(0, kreditsumme),
      for (final z in plan.zeilen) FlSpot(z.nr.toDouble(), z.restschuld),
    ];
    final ursprung = [
      FlSpot(0, kreditsumme),
      for (final (i, rest) in plan.ursprungsplan.indexed) FlSpot(i + 1, rest),
    ];
    final maxX = math.max(verlauf.last.x, ursprung.last.x);
    // Bei fehlenden Raten kann die Restschuld über die Kreditsumme steigen.
    final maxY = verlauf.fold(kreditsumme, (hoechst, p) => math.max(hoechst, p.y));
    const ohne = AxisTitles(sideTitles: SideTitles());

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: 0,
        maxY: maxY,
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
              interval: _zeitraster(maxX),
              maxIncluded: false,
              getTitlesWidget: (rate, meta) => SideTitleWidget(
                meta: meta,
                child: Text(monatText(edate(ersteRate, rate.round() - 1)), style: achse),
              ),
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppFarben.textPrimaer,
            fitInsideHorizontally: true,
            getTooltipItems: (punkte) => [
              for (final p in punkte)
                LineTooltipItem(
                  '${p.barIndex == 0 ? 'Ursprungsplan' : 'Ist / Prognose'}: ${euro(p.y)}',
                  Theme.of(context).textTheme.bodySmall!.copyWith(color: AppFarben.flaecheKarte),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: ursprung,
            color: AppFarben.textTertiaer,
            barWidth: 1.5,
            dashArray: [6, 5],
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: verlauf,
            color: AppFarben.diagrammEinnahmen,
            barWidth: 2,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}
