import 'package:dunes_app/features/lighthouse/lighthouse_forecast.dart';
import 'package:dunes_app/features/lighthouse/lighthouse_forecast_strip.dart';
import 'package:dunes_app/features/lighthouse/lighthouse_intraday_hero.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 分时 / 近7天大数卡（原型 docs/lighthouse_7day_trend_prototype.html）。
void main() {
  final today = DateTime(2026, 11, 23);
  final values = [
    128000.0,
    142000.0,
    116000.0,
    168000.0,
    139000.0,
    156500.0,
    73500.0,
  ];
  final days = [
    for (var k = -6; k <= 0; k++)
      LhIntradayDay(
        date: today.add(Duration(days: k)),
        offset: k,
        value: values[k + 6],
      ),
  ];
  final data = LhIntradayData.fromJson({
    'available': true,
    'date': '2026-11-23',
    'today': [
      {'at': '09:00', 'minute': 540, 'profit': 20000, 'verifiedSales': 900000},
      {'at': '15:12', 'minute': 912, 'profit': 73500, 'verifiedSales': 2600000},
    ],
    'prev': [
      {'at': '09:00', 'minute': 540, 'profit': 18000, 'verifiedSales': 800000},
      {'at': '15:00', 'minute': 900, 'profit': 61500, 'verifiedSales': 2300000},
      {
        'at': '23:50',
        'minute': 1430,
        'profit': 156500,
        'verifiedSales': 5100000,
      },
    ],
  });

  Future<List<String>> pump(
    WidgetTester tester, {
    String metric = 'profit',
    String label = '利润',
    bool isRate = false,
    int selected = 0,
    int committed = 0,
    String view = 'min',
    double value = 73500,
    LhIntradayData? customData,
    int? clockMinute,
    List<int>? taps,
    List<int>? commits,
    List<String>? views,
    bool monthly = false,
    Widget? forecastPanel,
    Future<LhIntradayBreakdown> Function(String date, int start, int end)? fetchBreakdown,
  }) async {
    final log = <String>[];
    final effectiveData = customData ?? data;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 380,
              child: LighthouseIntradayHero(
                metricKey: metric,
                metricLabel: label,
                isRate: isRate,
                days: monthly
                    ? [
                        for (var k = -6; k <= 0; k++)
                          LhIntradayDay(
                            date: DateTime(today.year, today.month + k),
                            offset: k,
                            value: values[k + 6],
                          ),
                      ]
                    : days,
                selectedOffset: selected,
                committedOffset: committed,
                value: value,
                data: effectiveData,
                todayData: effectiveData,
                view: view,
                monthly: monthly,
                monthAsOf: monthly ? today : null,
                forecastPanel: forecastPanel,
                asOfMinute: 912,
                clockMinute: clockMinute,
                onViewChanged: (v) => views?.add(v),
                onDayTap: (o) => taps?.add(o),
                onDayCommit: (o) => commits?.add(o),
                fetchBreakdown: fetchBreakdown,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return log;
  }

  testWidgets('今天：今日盈利、截至时间、比昨日同一时刻', (tester) async {
    await pump(tester);
    expect(find.text('今日盈利'), findsOneWidget);
    expect(find.text('截至 15:12 · 进行中'), findsOneWidget);
    // 73500 vs 昨天 15:00 的 61500：+1.20万 +19.5%
    expect(find.textContaining('较昨日同时 +1.20万'), findsOneWidget);
    expect(find.textContaining('+19.5%'), findsOneWidget);
    expect(find.text('选择日期查看分时'), findsOneWidget);
  });

  testWidgets('单击日期 = 预览，同一天连点两下 = 整页切换', (tester) async {
    final taps = <int>[];
    final commits = <int>[];
    await pump(tester, taps: taps, commits: commits);
    await tester.tap(find.text('22'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(taps, [-1]);
    expect(commits, isEmpty);
    await tester.tap(find.text('22'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(commits, [-1]);
    // 隔一会儿再点 = 又是单击。
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('21'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(taps, [-1, -2]);
  });

  testWidgets('预览昨天：标题换成昨日盈利，比的是前一日全天', (tester) async {
    await pump(tester, selected: -1, value: 156500);
    expect(find.text('昨日盈利'), findsOneWidget);
    expect(find.textContaining('全天'), findsWidgets);
    expect(find.text('双击日期看这天明细'), findsOneWidget);
  });

  testWidgets('近7天：日均、最高、今天不计入日均', (tester) async {
    final views = <String>[];
    await pump(tester, view: 'week', views: views);
    expect(find.text('近7天 · 每日盈利'), findsOneWidget);
    expect(find.text('日均盈利'), findsOneWidget);
    expect(find.text('最高 · 11/20'), findsOneWidget);
    expect(find.text('今天不计入日均'), findsOneWidget);
    await tester.tap(find.text('分时'));
    expect(views, ['min']);
  });

  testWidgets(
    'Windows 趋势图双击切换日期时无障碍节点保持稳定',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final commits = <int>[];
        await pump(tester, view: 'week', commits: commits);

        final chart = find.bySemanticsLabel('近7天趋势图');
        final chartNodeId = tester.getSemantics(chart).id;
        final rect = tester.getRect(chart);
        final point = Offset(rect.center.dx, rect.bottom - 20);
        await tester.tapAt(point);
        await tester.pump();
        expect(find.text('看当天分时 →'), findsOneWidget);
        expect(find.bySemanticsLabel('看当天分时 →'), findsNothing);
        expect(tester.getSemantics(chart).id, chartNodeId);
        expect(commits, isEmpty);

        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(commits, [-3]);
        expect(find.text('看当天分时 →'), findsNothing);
        expect(tester.getSemantics(chart).id, chartNodeId);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
    variant: TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('换成核销额：标题、分时都跟着指标走', (tester) async {
    await pump(tester, metric: 'verifiedSales', label: '核销额', value: 2600000);
    expect(find.text('今日核销额'), findsOneWidget);
    expect(find.text('今日累计核销额'), findsOneWidget);
  });

  testWidgets('比率指标没有分时累计', (tester) async {
    await pump(tester, metric: 'rate', label: '净利率', isRate: true, value: 1.46);
    expect(find.textContaining('是比率，没有分时累计'), findsOneWidget);
  });

  testWidgets('月末预测在主数右侧，窄屏换行后报告仍可点', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var opened = 0;
    final forecast = LighthouseForecastCard(
      forecast: LighthousePaceForecast(
        actual: 5076200,
        forecast: 6310000,
        elapsedDays: 23,
        totalDays: 30,
        yearTotal: 53277000,
        beatPrevProb: .01,
        future: [
          LighthouseFutureMonth(month: DateTime(2026, 12), forecast: 6000000),
        ],
      ),
      money: (value) => '${(value / 10000).toStringAsFixed(1)}万',
      onOpenReport: () => opened++,
    );
    final panel = find.byType(LighthouseForecastCard);
    final title = find.text('本月盈利');
    for (final width in [380.0, 275.0]) {
      tester.view.physicalSize = Size(width, 950);
      await pump(
        tester,
        monthly: true,
        value: 5076200,
        forecastPanel: forecast,
      );
      expect(find.text('631.0万'), findsOneWidget);
      expect(find.text('年末 5327.7万 · 超上月 1%'), findsOneWidget);
      if (width == 380) {
        expect(
          tester.getTopLeft(panel).dx,
          greaterThan(tester.getTopRight(title).dx),
        );
      } else {
        expect(
          tester.getTopLeft(panel).dy,
          greaterThan(tester.getBottomLeft(title).dy),
        );
      }
      await tester.tap(find.text('报告'));
      expect(tester.takeException(), isNull);
    }
    expect(opened, 2);
  });

  // 2026-12-01 · 近7天趋势图每一天都写环比（vs 上月同日）。
  test('lhMomText 环比短写', () {
    expect(lhMomText(12.34), '▲12%');
    expect(lhMomText(-5.26), '▼5.3%');
    expect(lhMomText(0), '▲0.0%');
    expect(lhMomText(1234), '▲>999%');
    expect(lhMomText(-1.26, pp: true), '▼1.3pp');
    expect(lhMomText(-18.8, digits: 1), '▼18.8%');

    // 2026-12-15 · 对照 ≤0 / 正负翻转不写百分比。
    expect(lhDayMom(12000, 10000).pct, closeTo(20, 1e-9));
    expect(lhDayMom(-12500, 16400).tag, '转亏');
    expect(lhDayMom(5000, -3000).tag, '转盈');
    expect(lhDayMom(-34200, -7700).tag, '多亏');
    expect(lhDayMom(-5000, -29100).tag, '少亏');
    expect(lhDayMom(5000, 500, minBase: 1000), (pct: null, tag: null));
    expect(lhDayMom(5.2, 3.0, isRate: true).pct, closeTo(2.2, 1e-9));
  });
  test('最低点靠近横轴时数值放到点上方', () {
    expect(lhWeekValueLabelTop(pointY: 196, labelHeight: 12, plotBottom: 200, isMin: true), 175);
    expect(lhWeekValueLabelTop(pointY: 150, labelHeight: 12, plotBottom: 200, isMin: true), 156);
  });

  test('半小时增量柱：无快照时段留空(null)，有快照按桶末减上次累计，跨长断档标记 gapCarry', () {
    final pts = [
      const LhIntradayPoint('09:10', 550, {'profit': 10000}),
      const LhIntradayPoint('09:25', 565, {'profit': 15000}),
      const LhIntradayPoint('10:05', 605, {'profit': 12000}), // 负增量，距上次 40 分钟（正常跨桶）
      const LhIntradayPoint('12:15', 735, {'profit': 30000}), // 停更 2 小时后恢复
    ];
    final buckets = lhHalfHourIncrements(pts, 'profit');
    expect(buckets.length, 48);
    expect(buckets[17].delta, isNull); // 08:30-09:00 无快照
    expect(buckets[18].delta, 15000); // 09:00-09:30: 15000 - 0
    expect(buckets[18].gapCarry, isTrue); // 当天首点 09:10，不压扁后续正常半小时柱
    expect(buckets[19].delta, isNull); // 09:30-10:00 无快照，留空不画 0
    expect(buckets[20].delta, -3000); // 10:00-10:30: 12000 - 15000
    expect(buckets[20].gapCarry, isFalse);
    expect(buckets[24].delta, 18000); // 12:00-12:30: 30000 - 12000
    expect(buckets[24].gapCarry, isTrue); // 跨 130 分钟断档
  });

  test('分时点选命中：返回最近快照下标，超距返回 null', () {
    final pts = [
      const LhIntradayPoint('09:00', 540, {'profit': 10000}),
      const LhIntradayPoint('12:00', 720, {'profit': 40000}),
      const LhIntradayPoint('15:00', 900, {'profit': 70000}),
    ];
    // plotLeft=36, plotRight=396 (span=360) -> 09:00=171, 12:00=216, 15:00=261
    expect(lhNearestIntradayIndex(pts, dx: 214, plotLeft: 36, plotRight: 396), 1);
    expect(lhNearestIntradayIndex(pts, dx: 263, plotLeft: 36, plotRight: 396), 2);
    expect(lhNearestIntradayIndex(pts, dx: 360, plotLeft: 36, plotRight: 396), isNull);
  });

  test('时间窗口：最近一段对齐柱宽、往前翻、刻度', () {
    LhIntradayWindow w(String label) => kLhIntradayWindows.firstWhere((e) => e.label == label);
    expect(kLhIntradayWindows.map((e) => e.label).toList(), ['30分钟', '1小时', '3小时', '6小时', '12小时', '24小时']);
    expect(kLhIntradayWindows[kLhIntradayDefaultWindow].label, '24小时');
    // 最新快照 13:40：30 分钟 = 13:20–13:50，3 小时 = 11:00–14:00，12 小时 = 02:00–14:00
    expect(lhIntradayWindowRange(w('30分钟'), latest: 820), (start: 800, end: 830));
    expect(lhIntradayWindowRange(w('1小时'), latest: 820), (start: 770, end: 830));
    expect(lhIntradayWindowRange(w('3小时'), latest: 820), (start: 660, end: 840));
    expect(lhIntradayWindowRange(w('12小时'), latest: 820), (start: 120, end: 840));
    expect(lhIntradayWindowRange(w('24小时'), latest: 820), (start: 0, end: 1440));
    // 往前翻一段；翻到头停在 00:00
    expect(lhIntradayWindowRange(w('3小时'), latest: 820, page: -1), (start: 480, end: 660));
    expect(lhIntradayWindowRange(w('3小时'), latest: 820, page: -9), (start: 0, end: 180));
    // 往前的日子：最近一段是一天的最后
    expect(lhIntradayWindowRange(w('30分钟'), latest: 1439), (start: 1410, end: 1440));
    expect(lhIntradayWindowTicks(800, 830, 10), [800, 810, 820, 830]);
    expect(lhIntradayWindowTicks(770, 830, 20), [780, 800, 820]);
    expect(lhIntradayWindowTicks(0, 1440, 240), [0, 240, 480, 720, 960, 1200, 1440]);
    expect(lhIntradayBarLabel(10), '10分钟');
    expect(lhIntradayBarLabel(60), '小时');
    final pts = [
      const LhIntradayPoint('09:10', 550, {'profit': 10000}),
      const LhIntradayPoint('18:20', 1100, {'profit': 40000}),
      const LhIntradayPoint('18:50', 1130, {'profit': 51300}),
    ];
    final hours = lhHalfHourIncrements(pts, 'profit', bucketMinutes: 60);
    expect(hours.length, 24);
    expect(hours[18].delta, 41300); // 18:00-19:00: 51300 - 10000
    final tens = lhHalfHourIncrements(pts, 'profit', bucketMinutes: 10);
    expect(tens.length, 144);
    expect(tens[113].delta, 11300); // 18:50-19:00: 51300 - 40000
 
    // 10 分钟一根：快照隔 25 分钟不算断档（门槛至少 60 分钟），隔 70 分钟才算
    final gaps = lhHalfHourIncrements(const [
      LhIntradayPoint('13:00', 780, {'profit': 1000}),
      LhIntradayPoint('13:25', 805, {'profit': 3000}),
      LhIntradayPoint('14:35', 875, {'profit': 9000}),
    ], 'profit', bucketMinutes: 10);
    expect(gaps[80].delta, 2000);
    expect(gaps[80].gapCarry, isFalse);
    expect(gaps[87].delta, 6000);
    expect(gaps[87].gapCarry, isTrue);
  });

  test('时段利润构成：解析条目、其他、失败兜底', () {
    final bd = LhIntradayBreakdown.fromJson({
      'available': true,
      'start': 1080,
      'end': 1140,
      'startAt': '17:58',
      'endAt': '18:58',
      'total': 41300,
      'items': [
        {'product': '中石油特惠现金券', 'project': '特惠二', 'province': '重庆', 'channel': '渠道A', 'profit': 31500, 'share': 0.76},
        {'product': '平安亿力-优惠买单', 'project': '(无项目名称)', 'province': '湖北', 'channel': '渠道B', 'profit': 9800, 'share': 0.24},
      ],
      'other': {'profit': 120, 'share': 0.003, 'count': 4},
    });
    expect(bd.available, isTrue);
    expect(bd.items.length, 2);
    expect(bd.items.first.meta, '特惠二 · 重庆 · 渠道A');
    expect(bd.items.last.meta, '无子项目 · 湖北 · 渠道B');
    expect(bd.other?.count, 4);
    final failed = LhIntradayBreakdown.failed(start: 0, end: 60);
    expect(failed.failed, isTrue);
    expect(failed.items, isEmpty);
  });

  LhIntradayBreakdown sampleBreakdown(int start, int end) => LhIntradayBreakdown.fromJson({
    'available': true,
    'start': start,
    'end': end,
    'endAt': '15:12',
    'items': [
      {'product': '中石油特惠现金券', 'project': '特惠二', 'province': '重庆', 'channel': '渠道A', 'profit': 40660, 'share': 0.76},
      {'product': '平安亿力-优惠买单', 'project': '(无项目名称)', 'province': '湖北', 'channel': '渠道B', 'profit': 12840, 'share': 0.24},
    ],
  });

  const panelKey = ValueKey('lh-intraday-bucket-panel');

  testWidgets('点增量柱：图下展开时段解读（一句话 + 三行对比），换柱切换、再点或 × 收起', (tester) async {
    await pump(tester, clockMinute: 925);
    final chart = find.byKey(const ValueKey('lh-intraday-minute-chart'));
    final box = tester.getRect(chart);
    double xOf(int minute) => box.left + 36 + (box.width - 44) * (minute / 1440);
    expect(find.byKey(panelKey), findsNothing);
    expect(find.text('每小时增量'), findsOneWidget);
    // 默认全天、1 小时一根：点 09:00–10:00
    await tester.tapAt(Offset(xOf(570), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.byKey(panelKey), findsOneWidget);
    expect(find.text('09:00–10:00'), findsOneWidget);
    expect(find.textContaining('这 1 小时赚了 2.00万，比昨天同一时段多 0.20万'), findsOneWidget);
    expect(find.textContaining('截至 09:00 累计 2.00万，比昨天同一时刻多 0.20万（▲11%）'), findsOneWidget);
    // 上一时段（08:00–09:00）没有快照就不比
    expect(find.text('较上一时段'), findsNothing);
    expect(find.text('较昨日同时段'), findsOneWidget);
    expect(find.text('昨日 09:00–10:00 +1.80万'), findsOneWidget);
    expect(find.text('累计较昨日同刻'), findsOneWidget);
    expect(find.text('昨日 09:00 累计 1.80万'), findsOneWidget);
    expect(find.text('+0.20万 ▲11%'), findsNWidgets(2));
    // 解读展开时信息条收起
    expect(find.textContaining('今日暂领先昨日同期'), findsNothing);
    // 换到 15:00–16:00（还没走完：标「截至」，昨日只比到同一时刻）
    await tester.tapAt(Offset(xOf(930), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.text('15:00–16:00'), findsOneWidget);
    expect(find.text('截至 15:12'), findsOneWidget);
    expect(find.text('昨日 15:00–15:12 +4.35万'), findsOneWidget);
    expect(find.text('+1.00万 ▲23%'), findsOneWidget);
    expect(find.text('昨日 15:00 累计 6.15万'), findsOneWidget);
    expect(find.text('+1.20万 ▲20%'), findsOneWidget);
    // 再点同一根收起
    await tester.tapAt(Offset(xOf(930), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.byKey(panelKey), findsNothing);
    expect(find.textContaining('今日暂领先昨日同期'), findsOneWidget);
    // × 收起
    await tester.tapAt(Offset(xOf(570), box.top + 80));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(panelKey), findsNothing);
    // 尚未发生的时段点不出
    await tester.tapAt(Offset(xOf(1300), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.byKey(panelKey), findsNothing);
  });

  testWidgets('往前某一天：解读里三种对比（较上一时段 / 较前一日同时段 / 累计较前一日同刻）', (tester) async {
    final past = LhIntradayData.fromJson({
      'available': true,
      'date': '2026-11-22',
      'today': [
        {'at': '09:50', 'minute': 590, 'profit': 4000},
        {'at': '10:30', 'minute': 630, 'profit': 10000},
        {'at': '11:30', 'minute': 690, 'profit': 25000},
        {'at': '23:50', 'minute': 1430, 'profit': 60000},
      ],
      'prev': [
        {'at': '09:50', 'minute': 590, 'profit': 3000},
        {'at': '10:30', 'minute': 630, 'profit': 10000},
        {'at': '11:40', 'minute': 700, 'profit': 20000},
        {'at': '23:50', 'minute': 1430, 'profit': 50000},
      ],
    });
    await pump(tester, selected: -1, value: 60000, customData: past);
    final box = tester.getRect(find.byKey(const ValueKey('lh-intraday-minute-chart')));
    await tester.tapAt(Offset(box.left + 36 + (box.width - 44) * (700 / 1440), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.text('11:00–12:00'), findsOneWidget);
    expect(find.textContaining('这 1 小时赚了 1.50万，比上一时段多 0.90万，比前一天同一时段多 0.50万'), findsOneWidget);
    // ① 较上一时段：本段 15000 vs 10:00–11:00 的 6000
    expect(find.text('较上一时段'), findsOneWidget);
    expect(find.text('10:00–11:00 +0.60万'), findsOneWidget);
    expect(find.text('+0.90万 ▲150%'), findsOneWidget);
    // ② 较前一日同时段：15000 vs 前一日 11:00–12:00 的 10000
    expect(find.text('较前一日同时段'), findsOneWidget);
    expect(find.text('11/21 11:00–12:00 +1.00万'), findsOneWidget);
    expect(find.text('+0.50万 ▲50%'), findsOneWidget);
    // ③ 累计较前一日同刻：11:30 的 25000 vs 前一日 11:30 前最后一次（10:30 的 10000）
    expect(find.text('累计较前一日同刻'), findsOneWidget);
    expect(find.text('11/21 10:30 累计 1.00万'), findsOneWidget);
    expect(find.text('+1.50万 ▲150%'), findsOneWidget);
  });

  testWidgets('切时间窗口：只画最近那一段，‹ 往前翻，无快照的柱写明算不出', (tester) async {
    await pump(tester, clockMinute: 925);
    expect(find.byKey(const ValueKey('lh-intraday-window-nav')), findsNothing);
    await tester.tap(find.text('3小时'));
    await tester.pumpAndSettle();
    // 最新快照 15:12 → 最近 3 小时 = 12:30–15:30，30 分钟一根
    expect(find.text('今日 12:30–15:30'), findsOneWidget);
    expect(find.text('最近3小时'), findsOneWidget);
    expect(find.text('每30分钟增量'), findsOneWidget);
    final box = tester.getRect(find.byKey(const ValueKey('lh-intraday-minute-chart')));
    double xIn(int minute, int start, int span) => box.left + 36 + (box.width - 44) * ((minute - start) / span);
    // 点 15:00–15:30：上一根 14:30–15:00 没有快照，不出「较上一时段」
    await tester.tapAt(Offset(xIn(915, 750, 180), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.text('15:00–15:30'), findsOneWidget);
    expect(find.text('较上一时段'), findsNothing);
    // ‹ 往前一段：09:30–12:30，解读收起
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text('今日 09:30–12:30'), findsOneWidget);
    expect(find.text('往前 1 段'), findsOneWidget);
    expect(find.byKey(panelKey), findsNothing);
    await tester.tapAt(Offset(xIn(610, 570, 180), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.text('10:00–10:30'), findsOneWidget);
    expect(find.text('这段时间没有快照，算不出增量。'), findsOneWidget);
    // 回到 24 小时：没有翻页条，解读收起
    await tester.tap(find.text('24小时'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lh-intraday-window-nav')), findsNothing);
    expect(find.byKey(panelKey), findsNothing);
  });

  testWidgets('点柱拉时段利润构成：一句话讲来源 + 产品 · 子项目 · 省份 · 渠道', (tester) async {
    final calls = <String>[];
    await pump(
      tester,
      clockMinute: 925,
      fetchBreakdown: (date, start, end) async {
        calls.add('$date|$start|$end');
        return sampleBreakdown(start, end);
      },
    );
    final box = tester.getRect(find.byKey(const ValueKey('lh-intraday-minute-chart')));
    final at = Offset(box.left + 36 + (box.width - 44) * (930 / 1440), box.top + 80);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(calls, ['2026-11-23|900|960']);
    expect(find.text('利润从哪来'), findsOneWidget);
    expect(find.textContaining('主要来自中石油特惠现金券（特惠二） +4.07万和平安亿力-优惠买单（湖北） +1.28万'), findsOneWidget);
    expect(find.text('中石油特惠现金券'), findsOneWidget);
    expect(find.text('特惠二 · 重庆 · 渠道A'), findsOneWidget);
    expect(find.text('无子项目 · 湖北 · 渠道B'), findsOneWidget);
    expect(find.text('76%'), findsOneWidget);
    // 同一时段再打开不重复拉
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(calls.length, 1);
  });

  testWidgets('非利润指标不拉构成，解读用指标名说', (tester) async {
    var called = false;
    await pump(
      tester,
      metric: 'verifiedSales',
      label: '核销额',
      value: 2600000,
      clockMinute: 925,
      fetchBreakdown: (date, start, end) async {
        called = true;
        return sampleBreakdown(start, end);
      },
    );
    final box = tester.getRect(find.byKey(const ValueKey('lh-intraday-minute-chart')));
    await tester.tapAt(Offset(box.left + 36 + (box.width - 44) * (930 / 1440), box.top + 80));
    await tester.pumpAndSettle();
    expect(find.byKey(panelKey), findsOneWidget);
    expect(find.textContaining('核销额增加'), findsOneWidget);
    expect(called, isFalse);
    expect(find.text('利润从哪来'), findsNothing);
  });

  test('停更判断与中文时长格式化', () {
    expect(lhIntradayStaleFor(lastMinute: 912, clockMinute: 941), isNull);
    expect(lhIntradayStaleFor(lastMinute: 912, clockMinute: 942), 30);
    expect(lhIntradayStaleFor(lastMinute: 912, clockMinute: 1062), 150);
    expect(lhDurationText(30), '30分钟');
    expect(lhDurationText(120), '2小时');
    expect(lhDurationText(150), '2小时30分');
  });

  test('预计全天：仅使用昨日真实快照，无昨日快照返回 null', () {
    final projected = lhProjectFullDay(value: 73500, asOfMinute: 912, data: data);
    expect(projected, isNotNull);
    expect(projected!.fromSnapshot, isTrue);
    expect(projected.full, closeTo(73500 * 156500 / 61500, 1));

    final noPrev = LhIntradayData.fromJson({'available': true, 'date': '2026-11-23', 'today': [], 'prev': []});
    expect(lhProjectFullDay(value: 73500, asOfMinute: 912, data: noPrev), isNull);
    expect(lhProjectFullDay(value: 73500, asOfMinute: 912, data: null), isNull);
  });

  testWidgets('已停更标签：超过 30 分钟无新快照显示已停更时长', (tester) async {
    await pump(tester, clockMinute: 1062); // 17:42 vs 15:12 = 2小时30分
    expect(find.text('截至 15:12 · 已停更 2小时30分'), findsOneWidget);
  });

  testWidgets('进行中：距上次快照不足 30 分钟仍显示进行中', (tester) async {
    await pump(tester, clockMinute: 925); // 15:25 vs 15:12 = 13分钟
    expect(find.text('截至 15:12 · 进行中'), findsOneWidget);
  });

  testWidgets('今天无快照：不推算曲线，显示暂无分时数据', (tester) async {
    final emptyToday = LhIntradayData.fromJson({
      'available': true,
      'date': '2026-11-23',
      'today': [],
      'prev': [],
    });
    await pump(tester, customData: emptyToday, clockMinute: 925);
    expect(find.text('暂无分时数据'), findsOneWidget);
    expect(find.text('曲线按日内节奏推算'), findsNothing);
  });

  testWidgets('受限账号：隐藏分时切换，自动展示近7天，日期条标题改为选择日期查看', (tester) async {
    final restrictedData = LhIntradayData.fromJson({
      'restricted': true,
      'date': '2026-11-23',
      'today': [],
      'prev': [],
    });
    await pump(tester, customData: restrictedData, view: 'min');
    expect(find.text('分时'), findsNothing);
    expect(find.text('近7天 · 每日盈利'), findsOneWidget);
    expect(find.text('选择日期查看'), findsOneWidget);
    expect(find.text('选择日期查看分时'), findsNothing);
  });
}
