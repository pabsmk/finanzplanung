import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../../domain/jahresabschluss/kategorienjahre.dart';
import '../baufinanzierung/verlauf_diagramm.dart' show achsenmaximum;
import '../design/tokens.dart';

const _ohne = AxisTitles(sideTitles: SideTitles());
const double _achsenbreite = 76;
const double _saeulenabstand = 4;

TextStyle? _achsenstil(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textTertiaer);

FlGridData _gitter(double abstand) => FlGridData(
      drawVerticalLine: false,
      horizontalInterval: abstand,
      getDrawingHorizontalLine: (_) =>
          const FlLine(color: AppFarben.rahmenStandard, strokeWidth: 1),
    );

AxisTitles _betragsachse(BuildContext context, double abstand) => AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: _achsenbreite,
        interval: abstand,
        getTitlesWidget: (wert, meta) => SideTitleWidget(
          meta: meta,
          child: Text(euroGanz(wert), style: _achsenstil(context)),
        ),
      ),
    );

AxisTitles _jahresachse(BuildContext context, List<int> jahre) => AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        interval: 1,
        getTitlesWidget: (x, meta) {
          final i = x.round();
          // Nur ganze Stellen tragen ein Jahr.
          return i != x || i < 0 || i >= jahre.length
              ? const SizedBox.shrink()
              : SideTitleWidget(
                  meta: meta,
                  child: Text('${jahre[i]}', style: _achsenstil(context)),
                );
        },
      ),
    );

/// Einnahmen und Ausgaben je Jahr als Säulenpaar, darüber die Sparquote
/// (Diagramm „Einnahmen, Ausgaben & Sparquote“ der Mehrjahresübersicht).
class EinnahmenAusgabenDiagramm extends StatelessWidget {
  const EinnahmenAusgabenDiagramm({super.key, required this.jahre});

  static const farbeEinnahmen = AppFarben.diagrammEinnahmen;
  static const farbeAusgaben = AppFarben.diagrammAusgaben;

  final List<Jahreszeile> jahre;

  @override
  Widget build(BuildContext context) {
    final hoechst = jahre.fold<double>(
      0,
      (h, j) => math.max(h, math.max(j.werte.einnahmen, j.werte.ausgaben)),
    );
    final maxY = achsenmaximum(hoechst);
    final beschriftung = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: AppFarben.textSekundaer, fontWeight: FontWeight.w500);

    return LayoutBuilder(
      builder: (context, grenzen) {
        // Auch viele Jahre passen nebeneinander.
        final breite = math.min(22.0, (grenzen.maxWidth - _achsenbreite) / jahre.length * 0.3);
        BarChartRodData saeule(double wert, Color farbe) => BarChartRodData(
              toY: math.max(0, wert),
              color: farbe,
              width: breite,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
            );

        return BarChart(
          BarChartData(
            minY: 0,
            maxY: maxY,
            alignment: BarChartAlignment.spaceAround,
            borderData: FlBorderData(show: false),
            gridData: _gitter(maxY / 2),
            titlesData: FlTitlesData(
              topTitles: _ohne,
              rightTitles: _ohne,
              leftTitles: _betragsachse(context, maxY / 2),
              bottomTitles: _jahresachse(context, [for (final j in jahre) j.werte.jahr]),
            ),
            // Die „Tooltips“ stehen dauerhaft über den Säulen und tragen die Sparquote.
            barTouchData: BarTouchData(
              enabled: false,
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => const Color(0x00000000),
                tooltipPadding: EdgeInsets.zero,
                tooltipMargin: 2,
                // Mittig über dem Säulenpaar statt über der ersten Säule.
                tooltipHorizontalOffset: (breite + _saeulenabstand) / 2,
                // Beim Überblenden nach dem Löschen eines Jahres zeichnet das Diagramm
                // kurz noch eine Säule, zu der es kein Jahr mehr gibt.
                getTooltipItem: (gruppe, _, _, _) => gruppe.x >= jahre.length
                    ? null
                    : BarTooltipItem(
                        prozent(jahre[gruppe.x].werte.sparquote, nachkommastellen: 1),
                        beschriftung ?? const TextStyle(),
                      ),
              ),
            ),
            barGroups: [
              for (final (i, j) in jahre.indexed)
                BarChartGroupData(
                  x: i,
                  barsSpace: _saeulenabstand,
                  showingTooltipIndicators: const [0],
                  barRods: [
                    saeule(j.werte.einnahmen, farbeEinnahmen),
                    saeule(j.werte.ausgaben, farbeAusgaben),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Gesamtvermögen, Nettovermögen und Schulden je Jahr als Linien (Diagramm
/// „Vermögensentwicklung“ der Mehrjahresübersicht).
class VermoegenDiagramm extends StatelessWidget {
  const VermoegenDiagramm({super.key, required this.jahre});

  static const farbeGesamt = AppFarben.diagrammEinnahmen;
  static const farbeNetto = AppFarben.diagrammSaldo;
  static const farbeSchulden = AppFarben.diagrammAusgaben;

  final List<Jahreszeile> jahre;

  @override
  Widget build(BuildContext context) {
    final linien = <(String, Color, double Function(Jahreswerte))>[
      ('Gesamtvermögen', farbeGesamt, (j) => j.gesamtvermoegen),
      ('Schulden', farbeSchulden, (j) => j.schulden),
      ('Nettovermögen', farbeNetto, (j) => j.nettovermoegen),
    ];
    var hoechst = 0.0, tiefst = 0.0;
    for (final j in jahre) {
      for (final (_, _, wert) in linien) {
        hoechst = math.max(hoechst, wert(j.werte));
        tiefst = math.min(tiefst, wert(j.werte));
      }
    }
    final maxY = achsenmaximum(hoechst);
    // Ein negatives Nettovermögen braucht Platz unter der Nulllinie.
    final minY = tiefst < 0 ? -achsenmaximum(-tiefst) : 0.0;
    final abstand = maxY / 2;

    return LineChart(
      LineChartData(
        minX: -0.5,
        maxX: jahre.length - 0.5,
        minY: minY,
        maxY: maxY,
        borderData: FlBorderData(show: false),
        gridData: _gitter(abstand),
        titlesData: FlTitlesData(
          topTitles: _ohne,
          rightTitles: _ohne,
          leftTitles: _betragsachse(context, abstand),
          bottomTitles: _jahresachse(context, [for (final j in jahre) j.werte.jahr]),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppFarben.textPrimaer,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            maxContentWidth: 220,
            getTooltipItems: (punkte) => [
              for (final p in punkte)
                p.spotIndex >= jahre.length
                    ? null
                    : LineTooltipItem(
                        '${linien[p.barIndex].$1} ${jahre[p.spotIndex].werte.jahr}: ${euro(p.y)}',
                        Theme.of(context)
                            .textTheme
                            .bodySmall!
                            .copyWith(color: AppFarben.flaecheKarte),
                      ),
            ],
          ),
        ),
        lineBarsData: [
          for (final (_, farbe, wert) in linien)
            LineChartBarData(
              spots: [
                for (final (i, j) in jahre.indexed) FlSpot(i.toDouble(), wert(j.werte)),
              ],
              color: farbe,
              barWidth: 2,
              dotData: FlDotData(
                getDotPainter: (_, _, _, _) =>
                    FlDotCirclePainter(radius: 3.5, color: farbe, strokeWidth: 0),
              ),
            ),
        ],
      ),
    );
  }
}

/// Ausgaben je Kategorie als Linien (Diagramm „Ausgaben je Kategorie“ der
/// Mehrjahresübersicht): die fünf größten Kategorien und gestrichelt die
/// übrigen zusammen.
class KategorienDiagramm extends StatelessWidget {
  const KategorienDiagramm({super.key, required this.jahre, required this.linien});

  /// Farben der Linien nach ihrem Rang.
  static const farben = [
    AppFarben.diagrammEinnahmen,
    AppFarben.diagrammAusgaben,
    AppFarben.statusInfo,
    AppFarben.diagrammReihe4,
    AppFarben.diagrammSaldo,
  ];
  static const farbeUebrige = AppFarben.textTertiaer;

  final List<int> jahre;
  final List<Kategorielinie> linien;

  static Color farbe(Kategorielinie linie) =>
      linie.farbindex == null ? farbeUebrige : farben[linie.farbindex!];

  @override
  Widget build(BuildContext context) {
    var hoechst = 0.0, tiefst = 0.0;
    for (final l in linien) {
      for (final w in l.werte) {
        hoechst = math.max(hoechst, w);
        tiefst = math.min(tiefst, w);
      }
    }
    // Liegt alles unter null, ist null die Obergrenze; eine Erstattung kann
    // einen Jahreswert negativ machen.
    final maxY = hoechst > 0 ? achsenmaximum(hoechst) : 0.0;
    final minY = tiefst < 0 ? -achsenmaximum(-tiefst) : 0.0;
    final spanne = math.max(maxY, -minY) / 2;
    final abstand = spanne > 0 ? spanne : 1.0;
    final tooltipstil =
        Theme.of(context).textTheme.bodySmall!.copyWith(color: AppFarben.flaecheKarte);

    return LineChart(
      LineChartData(
        minX: -0.5,
        maxX: jahre.length - 0.5,
        minY: minY,
        maxY: maxY,
        borderData: FlBorderData(show: false),
        gridData: _gitter(abstand),
        titlesData: FlTitlesData(
          topTitles: _ohne,
          rightTitles: _ohne,
          leftTitles: _betragsachse(context, abstand),
          bottomTitles: _jahresachse(context, jahre),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppFarben.textPrimaer,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            maxContentWidth: 220,
            // Das Diagramm liefert die berührten Punkte nicht in der Folge der
            // Legende.
            getTooltipItems: (punkte) => [
              for (final p in [...punkte]..sort((a, b) => a.barIndex.compareTo(b.barIndex)))
                p.spotIndex >= jahre.length || p.barIndex >= linien.length
                    ? null
                    : LineTooltipItem(
                        '${linien[p.barIndex].name} ${jahre[p.spotIndex]}: ${euro(p.y)}',
                        tooltipstil,
                      ),
            ],
          ),
        ),
        lineBarsData: [
          for (final l in linien)
            l.farbindex == null
                ? LineChartBarData(
                    spots: [for (final (i, w) in l.werte.indexed) FlSpot(i.toDouble(), w)],
                    color: farbeUebrige,
                    barWidth: 1.5,
                    dashArray: [6, 5],
                    dotData: const FlDotData(show: false),
                  )
                : LineChartBarData(
                    spots: [for (final (i, w) in l.werte.indexed) FlSpot(i.toDouble(), w)],
                    color: farbe(l),
                    barWidth: 2,
                    dotData: FlDotData(
                      getDotPainter: (_, _, _, _) =>
                          FlDotCirclePainter(radius: 3.5, color: farbe(l), strokeWidth: 0),
                    ),
                  ),
        ],
      ),
    );
  }
}
