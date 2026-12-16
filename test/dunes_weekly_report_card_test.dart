import 'package:dunes_app/features/robots/dunes_weekly_report_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders week totals and province bars in a narrow IM card', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 266,
              child: DunesWeeklyReportCard(
                markdown: """
# 沙丘经营周报
2026.11.16 – 11.22

## 灯塔资管
流入 **1260.00 万元**　流出 **1080.00 万元**　净流入 **180.00 万元**

渠道应收 **820.00 万元**

## 提案进展
| 类型 | 新建 | 通过／完成 | 当前审批中 |
| --- | ---: | ---: | ---: |
| 资金 | 2 | 1 | 2 |

## 成本审批
通过 **23 笔**

## 会议纪要
已生成 **13 份**

## 差旅
已入库费用 **6.80 万元**
- 广东 **2.40 万元**
- 北京 **1.60 万元**
- 上海 **1.10 万元**
- 其他 **1.70 万元**

用车 0.30 万元（4 单）
""",
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('净流入'), findsOneWidget);
    expect(find.text('+180万'), findsOneWidget);
    expect(find.text('广东'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders proposal metrics and a full-width table, keeping the footer while submitting',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var forwarded = 0;
      Future<void> render({required bool busy}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: SizedBox(
                width: 300,
                child: DunesWeeklyReportCard(
                  deliveryLabel: '周六 18:10',
                  scheduledDelivery: true,
                  forwardBusy: busy,
                  onForward: () => forwarded++,
                  markdown: """
# 沙丘经营周报
2026.11.16 – 11.22

## 提案进展
新建 **12 笔**　通过／完成 **8 笔**　当前审批中 **9 笔**

| 类型 | 新建 | 通过／完成 | 当前审批中 |
| --- | ---: | ---: | ---: |
| 资金 | 2 | 1 | 2 |

**销售提案 · 上周完成 4 笔**

预计年化总规模 **8600.00 万元** · 覆盖 4／4 笔
- 三桶油 4 笔 · **8600.00 万元**

## 成本审批
通过 **3 笔**　归集获批金额 **36.00 万元**

| 类别 | 笔数 | 金额 |
| --- | ---: | ---: |
| 项目 | 2 | 24.00 万元 |
| 业务 | 1 | 12.00 万元 |

## 会议纪要
录入 **8 场**　已生成 **6 份**

纪要覆盖率 **75%**

| 部门 | 会议场数 | 已生成 | 覆盖率 |
| --- | ---: | ---: | ---: |
| 市场 | 8 场 | 6 份 | 75% |
""",
                ),
              ),
            ),
          ),
        ),
      );

      await render(busy: false);
      expect(find.text('周一 08:30'), findsOneWidget);
      expect(
        find.byTooltip('北京时间每周一 08:30 自动投递 · 实际收到 周六 18:10'),
        findsOneWidget,
      );
      expect(find.text('12'), findsOneWidget);
      expect(find.byType(Table), findsNWidgets(2));
      expect(find.text('8,600万'), findsOneWidget);
      expect(find.text('项目 24万'), findsOneWidget);
      final coverage = find.descendant(
        of: find.byType(Table).last,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(tester.widget<LinearProgressIndicator>(coverage).value, 0.75);
      final forward = find.text('转发');
      await tester.ensureVisible(forward);
      final footerY = tester.getCenter(forward).dy;
      await tester.tap(forward);
      expect(forwarded, 1);
      await render(busy: true);
      expect(tester.getCenter(forward).dy, closeTo(footerY, 0.1));
      await tester.tap(forward);
      expect(forwarded, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a forwarded report opens directly from chat without a weekly subscription',
    (tester) async {
      const payload = {
        'robotKey': 'r_dunes_weekly_report',
        'robotMarkdown': true,
        'forwardedFromRobot': true,
      };
      expect(isForwardedDunesWeeklyReport(payload), isTrue);
      expect(isForwardedDunesWeeklyReport({'robotMarkdown': true}), isFalse);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DunesWeeklyReportShareTile(
              markdown: """
# 沙丘经营周报
2026.11.16 – 11.22

## 灯塔资管
流入 **10746.66 万元**　流出 **9.00 万元**　净流入 **10737.66 万元**
""",
            ),
          ),
        ),
      );
      await tester.tap(find.text('沙丘经营周报'));
      await tester.pumpAndSettle();
      expect(find.text('流入'), findsOneWidget);
      final inflow = tester.widget<Text>(find.text('10,746.66万'));
      final outflow = tester.widget<Text>(find.text('9万'));
      expect(inflow.style!.fontSize, 16);
      expect(outflow.style!.fontSize, inflow.style!.fontSize);
      expect(find.text('转发'), findsNothing);
      await tester.tap(find.byTooltip('关闭周报'));
      await tester.pumpAndSettle();
      expect(find.text('流入'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('forwarded report adapts to a narrow screen and large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const Scaffold(
          body: DunesWeeklyReportShareTile(
            markdown: """
# 沙丘经营周报
2026.11.16 – 11.22

## 灯塔资管
流入 **10746.66 万元**　流出 **9.00 万元**　净流入 **10737.66 万元**

## 部门一览
| 部门 | 提案完成 | 成本获批 | 纪要 | 差旅 |
| --- | ---: | ---: | ---: | ---: |
| 企业服务与运营管理部 | 15 笔 | 536.22 万元 | 31 份 | 19.25 万元 |
""",
          ),
        ),
      ),
    );
    await tester.tap(find.text('沙丘经营周报'));
    await tester.pumpAndSettle();

    final report = find.byType(DunesWeeklyReportCard);
    expect(tester.getSize(report).width, greaterThanOrEqualTo(296));
    final inflow = find.text('10,746.66万');
    final outflow = find.text('9万');
    expect(
      tester.getTopLeft(outflow).dy,
      greaterThan(tester.getTopLeft(inflow).dy),
    );
    expect(tester.widget<Text>(inflow).style!.fontSize, 16);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders structured executiveReport sections and opens traceable drill-down modals',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload = <String, dynamic>{
        'executiveReport': {
          'periodLabel': '11月30日–12月6日',
          'sections': {
            '实际经营': {
              'title': '实际经营',
              'subtitle': '第 49 周经营核对',
              'sourceLabel': '经营对账台账（reconciliation）',
              'formulaNote': '周环比 = (本周 - 上周) / 上周',
              'metrics': [
                {
                  'label': '销售额',
                  'currentValue': '12,599.48万',
                  'previousValue': '9,967.94万',
                  'deltaLabel': '+26.4%',
                },
              ],
            },
            '提案进展': {
              'title': '提案进展',
              'sourceLabel': '提案审批系统（proposal-intakes / funding-proposals）',
              'groups': [
                {
                  'key': 'overdue',
                  'label': '超时提案',
                  'badge': '2',
                  'items': [
                    {
                      'title': '华东能源资金授信提案',
                      'value': '438万',
                      'status': '超时3天',
                      'statusTone': 'red',
                      'department': '能源业务部',
                      'owner': '张三',
                      'sourceLabel': 'funding-proposals#102',
                    },
                  ],
                },
              ],
            },
          },
          'departmentAnalysis': {
            'sourceLabel': '千机填报周报（/qianji/weekly-reports）',
            'submittedCount': 6,
            'expectedCount': 7,
            'missingDepartments': ['法务合规部'],
            'highlights': [
              {
                'summary': '完成运营商积分点播大单签约',
                'department': '运营商业务部',
                'author': '李四',
                'reportId': 881,
                'quote': '本周完成省公司积分点播合同签署，预计年化 2000 万。',
              },
            ],
            'risks': [
              {
                'summary': '部分省公司回款对账延迟 5 天',
                'department': '财务运营部',
                'author': '王五',
                'reportId': 882,
                'quote': '江苏及浙江两省 11 月结算单尚未盖章回传。',
                'urgency': 'high',
              },
            ],
            'coordinations': [
              {
                'summary': '需研发支持对账自动导数接口',
                'department': '财务运营部',
                'author': '王五',
                'reportId': 882,
                'quote': '请产研下周优先排期对账明细导出接口。',
              },
            ],
            'rawReports': [
              {
                'reportId': 881,
                'department': '运营商业务部',
                'author': '李四',
                'submittedAt': '12-06 18:20',
                'summary': '本周完成省公司积分点播合同签署，预计年化 2000 万。',
                'nextPlan': '下周推进接口联调并上线首期活动。',
              },
            ],
          },
          'planComparison': {
            'sourceLabel': '双周填报周报比对（T-1 下周计划 vs T 本周实际）',
            'previousPeriodLabel': '11月23日–11月29日',
            'currentPeriodLabel': '11月30日–12月6日',
            'missingLastWeekDepartments': ['法务合规部'],
            'items': [
              {
                'department': '运营商业务部',
                'author': '李四',
                'previousReportId': 840,
                'previousPlanQuote': '完成省公司积分点播合同盖章',
                'status': 'achieved',
                'currentReportId': 881,
                'currentEvidenceQuote': '本周完成省公司积分点播合同签署，预计年化 2000 万。',
                'systemEvidence': '提案 #512 状态已变更为已完成',
                'comparisonReason': '上周承诺的合同盖章已在本周周报及提案系统中闭环。',
              },
              {
                'department': '财务运营部',
                'author': '王五',
                'previousReportId': 841,
                'previousPlanQuote': '完成江苏与浙江 11 月应收对账单核销',
                'status': 'unmentioned',
                'currentReportId': 882,
                'currentEvidenceQuote': '',
                'comparisonReason': '本周周报仅提及未盖章，未说明核销推进节点。',
              },
            ],
          },
          'departmentRows': [
            {
              'department': '运营商业务部',
              'proposalDone': '2 笔',
              'costApproved': '50万',
              'minutesCount': '4 份',
              'travelAmount': '1.2万',
              'weeklyReportSubmitted': true,
              'planRateLabel': '100%',
            },
          ],
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: 520,
                  child: DunesWeeklyReportCard(
                    payload: payload,
                    markdown: """
# 沙丘经营周报
2026.11.30 – 12.06

## 实际经营
- 销售额 **12599.48 万元** · 周环比 +26.4%

## 提案进展
新建 **10 笔**　通过／完成 **3 笔**　当前审批中 **15 笔**

**待复核节点** · 超时提案 2 笔
- 发起填写 4 笔
""",
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. 主卡片展示新增的「部门周报」「计划兑现」「部门一览」紧凑区块
      expect(find.text('部门周报'), findsOneWidget);
      expect(find.text('已交 6 份'), findsOneWidget);
      expect(find.text('计划兑现'), findsOneWidget);
      expect(find.text('达成率 50%'), findsOneWidget);
      expect(find.text('运营商业务部'), findsOneWidget);

      // 2. 点击「实际经营」打开明细弹框，校验数据来源与环比对比表
      await tester.tap(find.text('实际经营'));
      await tester.pumpAndSettle();
      expect(find.text('实际经营 · 明细'), findsOneWidget);
      expect(find.textContaining('经营对账台账'), findsOneWidget);
      expect(find.text('9,967.94万'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 3. 点击「部门周报」打开洞察弹框，校验原文依据与「部门原始周报」Tab
      await tester.ensureVisible(find.text('部门周报'));
      await tester.tap(find.text('部门周报'));
      await tester.pumpAndSettle();
      expect(find.text('部门周报洞察'), findsOneWidget);
      expect(find.textContaining('千机填报周报'), findsOneWidget);
      expect(find.textContaining('预计年化 2000 万'), findsOneWidget);
      await tester.tap(find.text('部门原始周报 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('下周推进接口联调并上线首期活动。'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 4. 点击「计划兑现」打开双周对比弹框，校验 T-1 原文、系统佐证与滞后筛选
      await tester.ensureVisible(find.text('计划兑现'));
      await tester.tap(find.text('计划兑现'));
      await tester.pumpAndSettle();
      expect(find.text('上周计划 vs 本周落地对比'), findsOneWidget);
      expect(find.textContaining('提案 #512 状态已变更为已完成'), findsOneWidget);
      await tester.tap(find.text('滞后/未提及 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('本周周报未提及该计划项'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 5. 点击「部门一览」中的部门行，打开部门综合档案弹框
      await tester.ensureVisible(find.text('运营商业务部'));
      await tester.tap(find.text('运营商业务部'));
      await tester.pumpAndSettle();
      expect(find.text('运营商业务部 · 综合档案'), findsOneWidget);
      expect(find.text('完成省公司积分点播合同盖章'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'adapts cleanly to APP narrow screen (360px, 1.25x text) and PC wide screen (1280px) without overflow',
    (tester) async {
      final payload = <String, dynamic>{
        'executiveReport': {
          'periodLabel': '2026.12.07 – 12.13',
          'viewScope': 'executive',
          'scopeBadge': '老板全局视角 · 6 大核心板块',
          'overviewTableTitle': '核心板块一览（6 大板块 × 11 位负责人）',
          'sections': {
            '实际经营': {
              'title': '实际经营',
              'subtitle': '全公司周度销售、核销与利润及分板块拆解',
              'sourceLabel': '灯塔 · 经营账本',
              'summaryKpis': [
                {'label': '销售额', 'value': '1.18亿', 'note': '周环比 +6.4%', 'tone': 'teal'},
                {'label': '核销额', 'value': '1.15亿', 'note': '核销率 97.3%', 'tone': 'blue'},
                {'label': '利润', 'value': '105.87万', 'note': '利润率 0.90%', 'tone': 'gold'},
              ],
              'trendPoints': [
                {'label': '11.16周', 'value': 9800, 'displayValue': '9,800万', 'secondaryLabel': '利82.0万'},
                {'label': '11.23周', 'value': 10900, 'displayValue': '1.09亿', 'secondaryLabel': '利91.0万'},
                {'label': '11.30周', 'value': 12599.48, 'displayValue': '1.26亿', 'secondaryLabel': '利218.3万'},
                {'label': '12.07周', 'value': 11796.93, 'displayValue': '1.18亿', 'secondaryLabel': '利105.9万'},
              ],
              'groups': [
                {
                  'key': 'sectors',
                  'label': '分板块经营拆解',
                  'badge': '2 板块',
                  'items': [
                    {
                      'title': '能源板块',
                      'subtitle': '销售 8,800万 · 核销 8,600万',
                      'value': '利润 93.77万',
                      'status': '正利润',
                      'statusTone': 'teal',
                      'owner': '王一凡、钟昕',
                      'department': '能源板块',
                    },
                  ],
                },
              ],
            },
          },
          'departmentRows': [
            {
              'department': '能源板块',
              'leaderNames': '王一凡、钟昕',
              'isBusiness': true,
              'proposalDone': '3 笔',
              'costApproved': '50.00万',
              'weeklyReportSubmitted': true,
              'weeklyReportStatusLabel': '已交 2 份',
              'planRateLabel': '1/2',
            },
          ],
        },
      };

      const sampleMd = '''
# 沙丘经营周报
2026.12.07 – 12.13 · 取数 12.14 08:15

## 实际经营
- 销售额 **11796.93 万元** · 周环比 +6.4%
- 核销额 **11476.06 万元** · 周环比 +1.3%
- 利润 **105.87 万元** · 周环比 +51.6%
''';

      // 1. APP narrow screen (360x780) + 1.25x text scale -> opens BottomSheet
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(1.25),
              viewPadding: EdgeInsets.only(bottom: 34),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: DunesWeeklyReportCard(
                  markdown: sampleMd,
                  payload: payload,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('实际经营'));
      await tester.pumpAndSettle();
      expect(find.text('11.30周'), findsOneWidget);
      expect(find.text('利润 93.77万'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 2. PC wide screen (1280x800) -> opens centered Dialog
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SingleChildScrollView(
                  child: DunesWeeklyReportCard(
                    markdown: sampleMd,
                    payload: payload,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('实际经营'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('能源板块'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
