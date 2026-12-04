import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../core/l10n/gen/app_localizations.dart';
import '../../../../core/models/history_type.dart';
import '../../../../core/theme/typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/no_data.dart';
import '../../application/history_chart_data.dart';

/// web `HistoryGraph.tsx` 의 Google Charts 옵션 색상.
const historyLineColors = [
  Color(0xFF87CEEB),
  Color(0xFF0000FF),
  Color(0xFF00008B),
  Color(0xFF8A2BE2),
  Color(0xFF32CD32),
  Color(0xFFFFD700),
  Color(0xFFFFA500),
  Color(0xFFFF69B4),
  Color(0xFFFF0000),
  Color(0xFFFF1493),
];

/// Google Charts 기본값: 축 글자 `#222`, gridline `#ccc`, legend 페이지 화살표 `#0011cc` / `#ccc`.
const _chartTextColor = Color(0xFF222222);
const _gridColor = Color(0xFFCCCCCC);
const _pagerActiveColor = Color(0xFF0011CC);
const _pagerInactiveColor = Color(0xFFCCCCCC);

/// web `chartArea` (left 50, right 20, top 30) 와 그래프 영역 높이 (height 500 - top 30 - bottom 100).
const _chartLeft = 50.0;
const _chartRight = 20.0;
const _chartTop = 30.0;
const _plotHeight = 370.0;
const _xLabelHeight = 32.0;

/// 공개 버전의 아이템 순위 변화 (web `HistoryGraph.tsx`). 1위가 위에 오도록 y 축을 뒤집는다
/// (PLAN §11 Q8). 눈금은 web `vAxis.ticks` 처럼 1위~10위 고정이다.
class HistoryGraph extends StatelessWidget {
  const HistoryGraph({super.key, required this.histories});

  final List<HistoryType> histories;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final data = HistoryChartData.from(histories);
    if (data.isEmpty) return NoDataView(message: l10n.history_empty);
    final count = data.histories.length;
    final axisStyle = context.typo.label.copyWith(color: _chartTextColor);

    bool isTick(double value) =>
        value == value.roundToDouble() &&
        value <= HistoryChartData.yOfRank(1) &&
        value >= HistoryChartData.yOfRank(HistoryChartData.tickCount);

    final chart = LineChart(
      key: const Key('history.chart'),
      LineChartData(
        // web 의 x 축은 문자열(이산) 축이라 점이 칸 가운데에 놓인다.
        minX: -0.5,
        maxX: count - 0.5,
        // fl_chart 는 min/max 와 딱 같은 위치의 gridline 을 그리지 않으므로 (1위·10위 선이
        // 빠진다) 위아래를 조금 넓힌다.
        minY: data.minY - _edge,
        maxY: data.maxY + _edge,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: 1,
          checkToShowHorizontalLine: isTick,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: _gridColor, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: _chartLeft,
              interval: 1,
              getTitlesWidget: (value, meta) {
                if (!isTick(value)) return const SizedBox.shrink();
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    l10n.history_rank(HistoryChartData.rankOfY(value)),
                    style: axisStyle,
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: _xLabelHeight,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final i = value.round();
                if (value != i.toDouble() || i < 0 || i >= count) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    timeDiff(data.histories[i].createdDate, l10n),
                    style: axisStyle,
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          for (final (i, series) in data.series.indexed)
            LineChartBarData(
              spots: HistoryChartData.spotsOf(series),
              isCurved: true,
              preventCurveOverShooting: true,
              color: historyLineColors[i % historyLineColors.length],
              barWidth: 4,
              dotData: FlDotData(
                getDotPainter: (spot, _, bar, _) => FlDotCirclePainter(
                  radius: 2,
                  color: bar.color ?? _chartTextColor,
                  strokeWidth: 0,
                ),
              ),
            ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // web 은 버전마다 100px (최소 300px) 폭을 주고, 넘치면 가로로 스크롤한다.
        final minWidth = count * 100.0 < 300 ? 300.0 : count * 100.0;
        final width = constraints.maxWidth > minWidth
            ? constraints.maxWidth
            : minWidth;
        return Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                height: _chartTop + _plotHeight + _xLabelHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    _chartTop,
                    _chartRight,
                    0,
                  ),
                  child: chart,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(_chartLeft, 0, _chartRight, 0),
              child: _HistoryLegend(
                titles: [for (final s in data.series) s.title],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// web `legend: { position: 'bottom', alignment: 'center', maxLines: 1 }`. 한 줄에 다 안 들어가면
/// Google Charts 처럼 페이지로 나누고 `◀ 1/4 ▶` 로 넘긴다.
class _HistoryLegend extends StatefulWidget {
  const _HistoryLegend({required this.titles});

  final List<String> titles;

  @override
  State<_HistoryLegend> createState() => _HistoryLegendState();
}

class _HistoryLegendState extends State<_HistoryLegend> {
  /// 항목 하나의 폭 (선 표시 22 + 간격 6 + 제목). 넘치는 제목은 말줄임한다.
  static const _itemWidth = 76.0;
  static const _pagerWidth = 80.0;

  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final style = context.typo.labelSmall.copyWith(
      color: _chartTextColor,
      fontWeight: FontWeight.w400,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final total = widget.titles.length;
        final fitsAll = total * _itemWidth <= constraints.maxWidth;
        final perPage = fitsAll
            ? total
            : ((constraints.maxWidth - _pagerWidth) / _itemWidth).floor().clamp(
                1,
                total,
              );
        final pages = (total / perPage).ceil();
        final page = _page.clamp(0, pages - 1);
        final start = page * perPage;
        final end = start + perPage > total ? total : start + perPage;

        return Row(
          key: const Key('history.legend'),
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = start; i < end; i++)
              SizedBox(
                width: _itemWidth,
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 4,
                      color: historyLineColors[i % historyLineColors.length],
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.titles[i],
                        style: style,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            if (pages > 1) ...[
              _PagerArrow(
                key: const Key('history.legend.prev'),
                icon: Icons.arrow_left,
                onTap: page > 0 ? () => setState(() => _page = page - 1) : null,
              ),
              Text(
                '${page + 1}/$pages',
                style: style.copyWith(color: _pagerActiveColor),
              ),
              _PagerArrow(
                key: const Key('history.legend.next'),
                icon: Icons.arrow_right,
                onTap: page < pages - 1
                    ? () => setState(() => _page = page + 1)
                    : null,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PagerArrow extends StatelessWidget {
  const _PagerArrow({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Icon(
      icon,
      size: 20,
      color: onTap == null ? _pagerInactiveColor : _pagerActiveColor,
    ),
  );
}

const _edge = 0.01;
