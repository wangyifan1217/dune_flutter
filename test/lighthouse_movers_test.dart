import 'package:dunes_app/features/lighthouse/lighthouse_intraday_hero.dart';
import 'package:dunes_app/features/lighthouse/lighthouse_movers.dart';
import 'package:dunes_app/features/lighthouse/lighthouse_profit_split.dart' show LhProfitSplitReveal;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json({int count = 4, bool early = false}) => {
  'available': true,
  'restricted': false,
  'date': '2026-11-25',
  'at': '15:21',
  'minute': 921,
  'baselineDays': 7,
  'productDays': 7,
  'productBasis': 'snapshot',
  'early': early,
  'overall': {'today': 50500, 'baseline': 73500, 'diff': -23000, 'pct': -0.3129, 'flagged': true},
  'products': [
    {'name': '运营商点播（积分）', 'kind': 'slower', 'actual': 6200, 'baseline': 11900, 'diff': -5700, 'pct': -0.479},
    {'name': '满减券（交易）', 'kind': 'turnLoss', 'actual': -1600, 'baseline': 2200, 'diff': -3800, 'pct': 0},
    {'name': '中石化普惠现金券（交易）', 'kind': 'faster', 'actual': 9600, 'baseline': 5900, 'diff': 3700, 'pct': 0.627},
  ],
  'count': count,
  'series': {
    'minutes': [for (var m = 0; m <= 1440; m += 20) m],
    'median': [for (var m = 0; m <= 1440; m += 20) m * 100.0],
    'low': [for (var m = 0; m <= 1440; m += 20) m * 90.0],
    'high': [for (var m = 0; m <= 1440; m += 20) m * 110.0],
    'todayMinutes': [5, 300, 600, 921],
    'today': [0, 8000, 25000, 50500],
  },
};

/// 2026-12-22 新后端：带正常范围、断流、单个项目。
Map<String, dynamic> _ranged() => {
  ..._json(),
  'at': '14:20',
  'minute': 860,
  'baselineDays': 20,
  'projectBasis': 'snapshot',
  'overall': {
    'today': 73200, 'baseline': 92000, 'diff': -18800, 'pct': -0.204, 'flagged': true,
    'lo': 84000, 'hi': 100000, 'flatSince': '12:20',
  },
  'products': [
    {
      'name': '中石油特惠现金券（交易）', 'kind': 'stalled', 'actual': 28000, 'baseline': 50000, 'diff': -22000,
      'pct': -0.44, 'lo': 43000, 'hi': 56000, 'since': '12:20', 'cover': 0.93,
      'projects': [
        {'name': '湖南中石油加油', 'actual': 10000, 'baseline': 26000, 'diff': -16000, 'pct': -0.62},
        {'name': '广东中石油加油', 'actual': 9000, 'baseline': 13500, 'diff': -4500, 'pct': -0.33},
      ],
    },
    {'name': '中石化普惠现金券（交易）', 'kind': 'faster', 'actual': 13600, 'baseline': 5900, 'diff': 7700, 'pct': 1.31, 'lo': 4500, 'hi': 8000},
    {'name': '运营商点播（积分）', 'kind': 'slower', 'actual': 6200, 'baseline': 11900, 'diff': -5700, 'pct': -0.48, 'lo': 9500, 'hi': 14000},
  ],
  'hiddenProjects': [
    {
      'product': '中石化特惠现金券（交易）', 'name': '湖南中石化加油', 'kind': 'slower',
      'actual': 6300, 'baseline': 17500, 'diff': -11200, 'pct': -0.64, 'productPct': -0.08, 'lo': 13000, 'hi': 22000,
    },
  ],
};

void main() {
  testWidgets('真实数据、基准不足和接口失败不会显示示例', (tester) async {
    expect(lhMoversForDisplay(null)!.available, isFalse);
    expect(lhMoversForDisplay(const LhMovers(restricted: true)), isNull);
    final real = LhMovers.fromJson({..._json(), 'baselineDays': 1, 'simulated': true});
    expect(identical(lhMoversForDisplay(real), real), isTrue);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      LhMoversChip(movers: real, open: false, onTap: () {}),
      LhMoversChip(movers: lhMoversForDisplay(null)!, open: false, onTap: () {}, loadFailed: true),
    ]))));
    expect(find.textContaining('运营商点播'), findsOneWidget);
    expect(find.text('获取失败，稍后再试'), findsOneWidget);
    expect(find.text('示例'), findsNothing);
  });

  test('解析后端返回，徽标文案按类型', () {
    final m = LhMovers.fromJson(_json());
    expect(m.usable, isTrue);
    expect(m.hasMovers, isTrue);
    expect(m.hasSeries, isTrue);
    expect(m.compareLabel, '对比近 7 天同一时刻');
    expect(m.products.map((e) => e.badge).toList(), ['↓ 低 48%', '由盈转亏', '↑ 高 63%']);
    expect(m.products[2].up, isTrue);
    expect(m.products[1].up, isFalse);
  });

  test('太早或没有基准：不算有异动', () {
    expect(LhMovers.fromJson(_json(early: true)).hasMovers, isFalse);
    expect(LhMovers.fromJson(const {'available': true, 'baselineDays': 0}).usable, isFalse);
    expect(LhMovers.fromJson(const {'restricted': true}).usable, isFalse);
  });

  test('产品和项目排成一列，断流 / 忽略 / 列表标签', () {
    final m = LhMovers.fromJson(_ranged());
    expect(m.items.map((e) => e.title).toList(), ['中石油特惠现金券（交易）', '湖南中石化加油', '中石化普惠现金券（交易）', '运营商点播（积分）']);
    expect(m.items.first.stalled, isTrue);
    expect(m.items.first.since, '12:20');
    expect(m.items[1].product, '中石化特惠现金券（交易）');
    expect(m.tagKindOf('中石油特惠现金券（交易）'), 'stalled');
    expect(m.tagKindOf('满减券（交易）'), isNull);
    // 忽略：只动那一条，能撤销。
    final muted = m.withMuted(m.items.first, true);
    expect(muted.activeItems.length, 3);
    expect(muted.tagKindOf('中石油特惠现金券（交易）'), isNull);
    expect(muted.withMuted(muted.items.first, false).activeItems.length, 4);
    final hiddenMuted = m.withMuted(m.items[1], true);
    expect(hiddenMuted.hiddenProjects.single.muted, isTrue);
    expect(hiddenMuted.products.any((p) => p.muted), isFalse);
    // 太早、基准不足时列表不挂标签。
    expect(LhMovers.fromJson({..._ranged(), 'early': true}).tagKindOf('中石油特惠现金券（交易）'), isNull);
    expect(LhMovers.fromJson({..._ranged(), 'simulated': true}).tagKindOf('中石油特惠现金券（交易）'), isNull);
  });

  testWidgets('小卡只说最要紧的一条；全忽略后仍可点开撤销', (tester) async {
    var taps = 0;
    Future<void> show(LhMovers m) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Center(child: LhMoversChip(movers: m, open: false, onTap: () => taps++)))),
    );
    var m = LhMovers.fromJson(_ranged());
    await show(m);
    expect(tester.takeException(), isNull);
    expect(find.text('断流'), findsOneWidget);
    expect(find.text('中石油特惠现金券'), findsOneWidget);
    expect(find.text('−2.20 万'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.byType(LhMoversChip));
    expect(taps, 1);

    for (final i in m.items) {
      m = m.withMuted(i, true);
    }
    await show(LhMovers.fromJson({..._ranged(), 'overall': const {'pct': 0.01}, 'products': const [], 'hiddenProjects': const []}));
    expect(find.text('都正常'), findsOneWidget);
    // 产品都忽略了，但整体还偏低：小卡说整体。
    await show(m);
    expect(find.text('整体'), findsOneWidget);
    expect(find.text('−1.88 万'), findsOneWidget);
  });

  testWidgets('面板：一列排下，展开看原因和项目，看产品 / 不算异动', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final width in [316.0, 390.0, 540.0]) {
      tester.view.physicalSize = Size(width, 1400);
      String? opened;
      (String, bool)? muted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            key: ValueKey(width),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: LhMoversPanel(
                movers: LhMovers.fromJson(_ranged()),
                onClose: () {},
                onProductTap: (n) => opened = n,
                onMute: (item, v) => muted = (item.id, v),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('4 项 · 截至 14:20'), findsOneWidget);
      expect(find.text('整体偏低'), findsOneWidget);
      expect(find.text('正常 8.40 – 10.00 万'), findsOneWidget);
      expect(find.text('正常 4.30 – 5.60 万'), findsOneWidget);
      // 第一行默认展开
      expect(find.text('12:20 起几乎没进数'), findsOneWidget);
      expect(find.text('湖南中石油加油'), findsOneWidget);
      await tester.tap(find.text('看产品'));
      expect(opened, '中石油特惠现金券（交易）');
      await tester.tap(find.text('不算异动'));
      expect(muted, ('中石油特惠现金券（交易）|', true));
      // 点另一行：只开一行
      await tester.tap(find.text('湖南中石化加油'));
      await tester.pumpAndSettle();
      expect(find.text('12:20 起几乎没进数'), findsNothing);
      expect(find.text('属于中石化特惠现金券，产品整体正常'), findsOneWidget);
    }
  });

  testWidgets('老后端没给范围：不画条，写「平常」', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LhMoversPanel(movers: LhMovers.fromJson(_json()))))),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('平常 1.19 万'), findsOneWidget);
    expect(find.text('近 4 周正常范围'), findsNothing);
    expect(find.text('看产品'), findsNothing);
  });

  testWidgets('没有快照或同期基准时显示原因', (tester) async {
    for (final (movers, message) in const [
      (LhMovers(), '数据准备中'),
      (LhMovers(available: true), '历史基准不足'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LhMoversChip(
              movers: movers,
              open: false,
              onTap: () => fail('没有数据时不该能展开'),
            ),
          ),
        ),
      );
      expect(find.text('今日异动'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(find.text('今日平稳'), findsNothing);
    }
  });

  testWidgets('平稳：灰色小卡，不可点', (tester) async {
    final m = LhMovers.fromJson({..._json(count: 0), 'products': const [], 'overall': const {'pct': 0.04}});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: LhMoversChip(movers: m, open: false, onTap: () => fail('平稳时不该能点'))),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('都正常'), findsOneWidget);
  });

  test('前端模拟：昨日同一时刻做基准，标「模拟」并给出明天起正式', () {
    final data = LhIntradayData.fromJson({
      'available': true,
      'date': '2026-11-25',
      'today': [
        {'at': '00:05', 'minute': 5, 'profit': 0},
        {'at': '15:21', 'minute': 921, 'profit': 50500},
      ],
      'prev': [
        {'at': '00:05', 'minute': 5, 'profit': 0},
        {'at': '15:20', 'minute': 920, 'profit': 73500},
        {'at': '23:58', 'minute': 1438, 'profit': 147000},
      ],
    });
    final m = lhSimulateMovers(
      intraday: data,
      todayRows: const [
        {'name': '运营商点播（积分）', 'profit': 5800},
        {'name': '满减券（交易）', 'profit': -1600},
        {'name': '中石化普惠现金券（交易）', 'profit': 9600},
      ],
      yesterdayRows: const [
        {'name': '运营商点播（积分）', 'profit': 23800},
        {'name': '满减券（交易）', 'profit': 4400},
        {'name': '中石化普惠现金券（交易）', 'profit': 11800},
      ],
      today: DateTime(2026, 11, 25, 15, 21),
    );
    expect(m.usable, isTrue);
    expect(m.simulated, isTrue);
    expect(m.formalLabel, '11/26');
    expect(m.overall.baseline, 73500);
    expect(m.overall.flagged, isTrue);
    // 昨日此刻完成度 0.5：基准 = 昨日全天 × 0.5
    expect(m.products.map((e) => e.name).toList(), ['运营商点播（积分）', '满减券（交易）', '中石化普惠现金券（交易）']);
    expect(m.products.map((e) => e.kind).toList(), ['slower', 'turnLoss', 'faster']);
    expect(m.count, 4);
  });

  test('前端模拟：完全没有分时快照（本地没配 Postgres）→ 按时间进度粗估', () {
    final noSnap = LhIntradayData.fromJson(const {'available': false});
    final m = lhSimulateMovers(
      intraday: noSnap,
      todayRows: const [
        {'name': '运营商点播（积分）', 'profit': 5800},
        {'name': '中石化普惠现金券（交易）', 'profit': 52800},
      ],
      yesterdayRows: const [
        {'name': '运营商点播（积分）', 'profit': 23800},
        {'name': '中石化普惠现金券（交易）', 'profit': 92800},
      ],
      today: DateTime(2026, 11, 25, 17, 24),
      nowMinute: 720, // 12:00，过了一半
    );
    expect(m.usable, isTrue);
    expect(m.simulated, isTrue);
    expect(m.simBasis, 'time');
    expect(m.overall.baseline, (23800 + 92800) / 2);
    expect(m.overall.today, 5800 + 52800);
    // 运营商：应有 11900，实际 5800 → 慢 51%；中石化：应有 46400，实际 52800 → 只快 14%，不报
    expect(m.products.map((e) => e.name).toList(), ['运营商点播（积分）']);
    expect(m.hasSeries, isTrue);
    // 受数据规则限制：不模拟
    expect(
      lhSimulateMovers(
        intraday: LhIntradayData.fromJson(const {'restricted': true}),
        todayRows: const [{'name': 'A', 'profit': 1}],
        yesterdayRows: const [{'name': 'A', 'profit': 1}],
        today: DateTime(2026, 11, 25),
      ).usable,
      isFalse,
    );
  });

  test('前端模拟：没有昨天的快照就不可用', () {
    final data = LhIntradayData.fromJson({
      'available': true,
      'today': [
        {'minute': 921, 'profit': 50500},
      ],
    });
    expect(
      lhSimulateMovers(intraday: data, todayRows: const [], yesterdayRows: const [], today: DateTime(2026, 11, 25)).usable,
      isFalse,
    );
  });

  test('示例：整体按今天真实利润推，产品 / 项目是示例；不是正式', () {
    final m = lhDemoMovers(today: 58800, minute: 17 * 60 + 24, now: DateTime(2026, 11, 25, 17, 24));
    expect(m.isDemo, isTrue);
    expect(m.isFormal, isFalse);
    expect(m.hasMovers, isTrue);
    expect(m.hasSeries, isTrue);
    expect(m.count, 5);
    expect(m.formalLabel, '11/26');
    expect(m.overall.today, 58800);
    expect((m.overall.pct * 100).round(), -31);
    expect(m.products.first.projects, isNotEmpty);
    expect(m.hiddenProjects.single.name, '湖南中石油加油');
  });

  testWidgets('示例：面板有说明、不能点进详情', (tester) async {
    tester.view.physicalSize = const Size(375 * 3, 2000 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final m = lhDemoMovers(today: 58800, minute: 17 * 60 + 24, now: DateTime(2026, 11, 25, 17, 24));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LhMoversPanel(movers: m)))),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('以下为示例效果'), findsOneWidget);
    expect(find.text('看产品'), findsNothing);
    expect(find.text('湖南中石油加油'), findsOneWidget);
  });

  testWidgets('盖满 Hero 的模式：右上角 ×、不画小尖角、点 × 回调', (tester) async {
    tester.view.physicalSize = const Size(375 * 3, 2000 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var closed = 0;
    final m = lhDemoMovers(today: 59700, minute: 17 * 60 + 35, now: DateTime(2026, 11, 25, 17, 35));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LhProfitSplitReveal(
              open: true,
              originFromTopRight: const Offset(kLhMoversChipWidth / 2, 56),
              child: const SizedBox(height: 600, child: Text('原 Hero')),
              overlayBuilder: (_) => LhMoversPanel(movers: m, onClose: () => closed++),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.text('今日异动'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    expect(closed, 1);
  });
}
