import 'package:flutter/material.dart';

import 'features/robots/dunes_weekly_report_card.dart';

/// 沙丘经营周报（升级版 · 2026.12.07–12.13 真实数据 · 多角色视角交互预览）：
/// - 老板全局视角：6 大口 × 11 位主要负责人（已去保险科技，明细上收至负责人层）
/// - 负责人视角（科技研发中心 / 财务与资金）：屏蔽公司总利润与他部门数据，下沉至本部门下属明细
void main() {
  runApp(const _WeeklyReportPreviewApp());
}

enum _PreviewPerspective { boss, commLeader, energyLeader, rdLeader, financeLeader }

class _WeeklyReportPreviewApp extends StatefulWidget {
  const _WeeklyReportPreviewApp();

  @override
  State<_WeeklyReportPreviewApp> createState() =>
      _WeeklyReportPreviewAppState();
}

class _WeeklyReportPreviewAppState extends State<_WeeklyReportPreviewApp> {
  _PreviewPerspective _perspective = _PreviewPerspective.boss;
  bool _mobileWidth = false;
  bool _darkMode = false;

  @override
  Widget build(BuildContext context) {
    final (md, payload) = switch (_perspective) {
      _PreviewPerspective.boss => (_bossMarkdown, _bossPayload),
      _PreviewPerspective.commLeader => (_commLeaderMarkdown, _commLeaderPayload),
      _PreviewPerspective.energyLeader => (
        _energyLeaderMarkdown,
        _energyLeaderPayload,
      ),
      _PreviewPerspective.rdLeader => (_rdLeaderMarkdown, _rdLeaderPayload),
      _PreviewPerspective.financeLeader => (
        _financeLeaderMarkdown,
        _financeLeaderPayload,
      ),
    };

    return MaterialApp(
      title: '沙丘经营周报 · 真实数据多视角预览 (12.07–12.13)',
      debugShowCheckedModeBanner: false,
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF3B10B9),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF3B10B9),
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                '沙丘经营周报',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              _perspectiveChip(_PreviewPerspective.boss, '老板全局'),
              _perspectiveChip(_PreviewPerspective.commLeader, '通信板块'),
              _perspectiveChip(_PreviewPerspective.energyLeader, '能源板块'),
              _perspectiveChip(_PreviewPerspective.rdLeader, '科技研发'),
              _perspectiveChip(_PreviewPerspective.financeLeader, '财务与资金'),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () => setState(() => _mobileWidth = !_mobileWidth),
              icon: Icon(
                _mobileWidth
                    ? Icons.desktop_windows_outlined
                    : Icons.phone_android_outlined,
                size: 18,
              ),
              label: Text(_mobileWidth ? '切宽屏' : '切窄屏'),
            ),
            IconButton(
              tooltip: '切换深浅色',
              onPressed: () => setState(() => _darkMode = !_darkMode),
              icon: Icon(
                _darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: _mobileWidth ? 380 : 560),
              child: DunesWeeklyReportCard(
                key: ValueKey(_perspective),
                markdown: md,
                payload: payload,
                deliveryLabel: '周一 08:15',
                scheduledDelivery: true,
                onForward: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已确认转发（预览模式）'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _perspectiveChip(_PreviewPerspective value, String label) {
    final selected = _perspective == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _perspective = value),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 1. 老板全局视角（6 大口 × 11 位主要负责人，去掉保险科技，明细上收至负责人层）
// ═══════════════════════════════════════════════════════════════════════════

const _bossMarkdown = '''
# 沙丘经营周报
2026.12.07 – 12.13 · 取数 12.14 08:15

## 灯塔资管
资金流水已覆盖 **5／7 天**，待更新：2026-12-12、2026-12-13。

渠道应收 **10375.36 万元**，其中逾期 **2888.14 万元／3159 张**（截至 2026-12-14）

数据来源：灯塔 · 资管 · 资金流水、未结往来、资金计划

## 实际经营
- 销售额 **11796.93 万元** · 周环比 +6.4%
- 核销额 **11476.06 万元** · 周环比 +1.3%
- 利润 **105.87 万元** · 周环比 +51.6%

数据来源：灯塔 · 经营账本

## 提案进展
新建 **9 笔**　通过／完成 **8 笔**　当前审批中 **14 笔**

| 类型 | 新建 | 通过／完成 | 当前审批中 |
| --- | ---: | ---: | ---: |
| 资金 | 1 | 2 | 4 |
| 销售 | 6 | 5 | 7 |
| 采购 | 2 | 1 | 3 |

**销售提案 · 上周完成 5 笔**

预计年化总规模 **122684.00 万元** · 覆盖 5／5 笔
- 中石油普惠现金券（交易） 1 笔 · **78630.00 万元**
- 中石油特惠现金券（交易） 2 笔 · **43200.00 万元**
- 公共出行 1 笔 · **654.00 万元**
- 会员套餐订阅 1 笔 · **200.00 万元**

能源资金提案 · 申请融资 **0.03 万元** · 覆盖 1 笔已通过提案

运营商资金提案 · 实际授信 **1000.00 万元** · 覆盖 1 笔已通过提案

**采购完成 · 供给类别**
- 未分类 1 笔

**待复核节点** · 超时提案 7 笔
- 板块复核 6 笔
- 财务复核 1 笔

上周生效提案变更 **1 笔**

数据来源：提案、提案时效、合同归集

## 成本审批
通过 **45 笔**　归集获批金额 **166.67 万元**

| 类别 | 笔数 | 金额 |
| --- | ---: | ---: |
| 项目成本 | 2 | 150.20 万元 |
| 业务成本 | 30 | 0.26 万元 |
| 税务成本 | 4 | 0.00 万元 |
| 经营成本 | 9 | 16.21 万元 |

数据来源：审批 · 成本归集（按通过时间）

## 会议纪要
录入 **87 场**　已生成 **72 份**

数据来源：会议纪要台账

## 知识库（非会议纪要）
本周新增 **16 篇**　覆盖卫健委方案、技术规范与归档（已排除会议纪要）

数据来源：知识库文档台账

## 差旅
已入库费用 **3.19 万元**　**15 人**　**8 个省级地区**

数据来源：差旅管理 · 携程已入库订单

## 消息履约
本周必回 **80 条**　回复率 **67.5%**　待回复 **26 条**（按 6 大口归口）

数据来源：消息回复履约台账
''';

const _bossPayload = <String, dynamic>{
  'executiveReport': {
    'periodLabel': '2026.12.07 – 12.13 · 取数 12.14 08:15',
    'viewScope': 'executive',
    'scopeBadge': '高管全局版',
    'overviewTableTitle': '部门一览',
    'sections': {
      '灯塔资管': {
        'title': '灯塔资管',
        'subtitle': '截至 2026-12-14 资金流水与渠道应收核验',
        'sourceLabel': '灯塔 · 资管 · 资金流水、未结往来、资金计划',
        'formulaNote': '资金流水按自然日统计（本周 5/7 天）；渠道应收与逾期按 2026-12-14 快照口径。',
        'summaryKpis': [
          {
            'label': '渠道应收',
            'value': '10,375.36万',
            'note': '截至 12-14',
            'tone': 'purple',
          },
          {
            'label': '其中逾期',
            'value': '2,888.14万',
            'note': '占比 27.8% · 3,159张',
            'tone': 'red',
          },
          {
            'label': '待追回返利',
            'value': '805.8万',
            'note': '下周目标 142.8万',
            'tone': 'gold',
          },
        ],
        'groups': [
          {
            'key': 'pool_events',
            'label': '资金池与返利',
            'badge': '2',
            'items': [
              {
                'title': '本周资金池净增 459 万，全程无断券',
                'value': '+459万',
                'status': '正常',
                'statusTone': 'teal',
                'department': '运营中心',
                'owner': '欧阳巍',
                'sourceLabel': '周报#35',
                'facts': [
                  {'label': '杭金投注入', 'value': '+300万'},
                  {'label': '平安D+1释放', 'value': '+384万'},
                  {'label': '自然流流出', 'value': '-225万'},
                ],
                'detailText': '杭金投 300 万中 150 万用于接入云南省、150 万预留用于四川；本周完成云南石油普惠打款，下周从平安侧切回云南普惠业务。',
              },
              {
                'title': '待追回资金总额 805.8 万（本周 0 追回）',
                'value': '805.8万',
                'status': '重点催收',
                'statusTone': 'red',
                'department': '运营中心',
                'owner': '欧阳巍',
                'sourceLabel': '周报#35',
                'facts': [
                  {'label': '下周目标', 'value': '142.8万'},
                  {'label': '本月目标', 'value': '380.8万'},
                  {'label': '难点省份', 'value': '266万'},
                ],
                'detailText': '• 下周目标（142.8万）：广东上海卓悦退款 73 万、河南对账差异 33.2 万、内蒙返利 28 万、福建 5.6 万、贵州 3 万。\n• 本月目标（238万）：四川上线添加 163 万、陕西历史差异 40 万、安徽清退 15 万、其他 20 万。\n• 难点省份（266万）：黑龙江余额 85 万 + 票务机构 119 万、海南协议断档 62 万。',
              },
            ],
          },
          {
            'key': 'oil_alerts',
            'label': '油品资金预警',
            'badge': '6,016次',
            'items': [
              {
                'title': '云南省 · 资金库存预警',
                'value': '671 次',
                'status': '高频',
                'statusTone': 'red',
                'department': '运营中心',
                'owner': '欧阳巍',
                'sourceLabel': '油品资金监控预警',
                'facts': [
                  {'label': '预警类型', 'value': '资金库存预警'},
                  {'label': '本周状态', 'value': '无断券'},
                ],
              },
              {
                'title': '内蒙古自治区 · 资金/库存小时预警',
                'value': '581 次',
                'status': '高频',
                'statusTone': 'gold',
                'department': '运营中心',
                'owner': '欧阳巍',
                'sourceLabel': '油品资金监控预警',
                'facts': [
                  {'label': '预警类型', 'value': '小时级预警'},
                  {'label': '待追返利', 'value': '28万'},
                ],
              },
              {
                'title': '吉林省 / 河南省 · 资金/库存小时预警',
                'value': '407 / 401 次',
                'status': '关注',
                'statusTone': 'gold',
                'department': '运营中心',
                'owner': '欧阳巍',
                'sourceLabel': '油品资金监控预警',
                'facts': [
                  {'label': '全网总触发', 'value': '6,016 次'},
                  {'label': '已人工确认', 'value': '114 次'},
                ],
              },
            ],
          },
          {
            'key': 'missing_cashflow',
            'label': '待更新流水',
            'badge': '2天',
            'items': [
              {
                'title': '2026-12-12、2026-12-13 资金流水待更新',
                'status': '待更新',
                'statusTone': 'gold',
                'department': '财务与资金',
                'owner': '邓艳丽',
                'sourceLabel': '灯塔资管流水监测',
                'facts': [
                  {'label': '本周已覆盖', 'value': '5 / 7 天'},
                  {'label': '归口负责人', 'value': '邓艳丽'},
                ],
              },
            ],
          },
        ],
      },
      '实际经营': {
        'title': '实际经营',
        'subtitle': '2026.12.07 – 12.13 实际周度经营数据',
        'sourceLabel': '灯塔 · 经营账本',
        'formulaNote': '周环比由灯塔经营账本按自然周实际发生额自动计算；近 4 周趋势取自近 4 期周报归档。',
        'trendPoints': [
          {
            'label': '11.16周',
            'value': 9497.06,
            'displayValue': '9,497万',
            'secondaryLabel': '利103.6万',
          },
          {
            'label': '11.23周',
            'value': 9939.38,
            'displayValue': '9,939万',
            'secondaryLabel': '利97.6万',
          },
          {
            'label': '11.30周',
            'value': 12599.48,
            'displayValue': '1.26亿',
            'secondaryLabel': '利218.3万',
          },
          {
            'label': '12.07周',
            'value': 11796.93,
            'displayValue': '1.18亿',
            'secondaryLabel': '利105.9万',
          },
        ],
        'metrics': [
          {
            'label': '销售额',
            'currentValue': '11,796.93万',
            'previousValue': '约 11,087.34万',
            'deltaLabel': '+6.4%',
          },
          {
            'label': '核销额',
            'currentValue': '11,476.06万',
            'previousValue': '约 11,328.79万',
            'deltaLabel': '+1.3% · 核销率97.3%',
          },
          {
            'label': '利润',
            'currentValue': '105.87万',
            'previousValue': '约 69.84万',
            'deltaLabel': '+51.6% · 利润率0.90%',
          },
        ],
        'groups': [
          {
            'key': 'by_sector',
            'label': '分板块经营拆解',
            'badge': '2板块',
            'items': [
              {
                'title': '能源板块（负责人：王一凡、钟昕）',
                'value': '+93.77万',
                'status': '利润主力',
                'statusTone': 'teal',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '灯塔产品线快照（5个统计日）',
                'facts': [
                  {'label': '中石油特惠', 'value': '+58.89万'},
                  {'label': '中石化普惠', 'value': '+26.33万'},
                  {'label': '中石油普惠', 'value': '+6.29万'},
                  {'label': '民营/科技服务', 'value': '+2.26万'},
                ],
              },
              {
                'title': '通信板块（负责人：石淼、徐峥、陈晨）',
                'value': '+0.60万',
                'status': '含亏损项',
                'statusTone': 'gold',
                'department': '通信板块',
                'owner': '石淼 / 徐峥 / 陈晨',
                'sourceLabel': '灯塔产品线快照（5个统计日）',
                'facts': [
                  {'label': '会员套餐订阅', 'value': '+2.34万'},
                  {'label': '运营商点播', 'value': '+2.22万'},
                  {'label': '满减券（交易）', 'value': '-3.96万'},
                ],
                'detailText': '通信板块盈利主力为会员套餐订阅（+2.34万）与运营商点播积分（+2.22万），满减券（交易）本周 -3.96 万拉低板块整体毛利。',
              },
            ],
          },
        ],
      },
      '提案进展': {
        'title': '提案进展',
        'subtitle': '新建 9 笔 · 通过/完成 8 笔 · 在审 14 笔（生效变更 1 笔）',
        'sourceLabel': '提案、提案时效、合同归集',
        'summaryKpis': [
          {
            'label': '销售完成年化',
            'value': '12.27亿',
            'note': '5 笔全部覆盖',
            'tone': 'purple',
          },
          {
            'label': '超时卡单',
            'value': '7 笔',
            'note': '最久 183.0 小时',
            'tone': 'red',
          },
          {
            'label': '资金授信/融资',
            'value': '1,000万',
            'note': '运营商授信 1 笔',
            'tone': 'teal',
          },
        ],
        'groups': [
          {
            'key': 'overdue',
            'label': '超时卡单',
            'badge': '7',
            'items': [
              {
                'title': '积分兑换业务提案',
                'status': '超时183h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '提案#347',
                'proposalId': 347,
                'facts': [
                  {'label': '卡单环节', 'value': '财务整板块复核'},
                  {'label': '负责人', 'value': '邓艳丽'},
                  {'label': '已耗时', 'value': '183.0 小时'},
                  {'label': '已催办', 'value': '36 次'},
                ],
              },
              {
                'title': '平安-返费业务提案',
                'status': '超时171h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '提案#401',
                'proposalId': 401,
                'facts': [
                  {'label': '卡单环节', 'value': '财务整板块复核'},
                  {'label': '负责人', 'value': '邓艳丽'},
                  {'label': '已耗时', 'value': '171.2 小时'},
                  {'label': '已催办', 'value': '36 次'},
                ],
              },
              {
                'title': '中石油板块-平安特惠营销活动提案（宁夏）',
                'status': '超时130h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '提案#209',
                'proposalId': 209,
                'facts': [
                  {'label': '卡单环节', 'value': '合同复核 / 财务逐条'},
                  {'label': '负责人', 'value': '邓艳丽'},
                  {'label': '已耗时', 'value': '129.5 小时'},
                  {'label': '已催办', 'value': '21 次'},
                ],
              },
              {
                'title': '众安-返费业务提案',
                'status': '超时92h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '提案#408',
                'proposalId': 408,
                'facts': [
                  {'label': '卡单环节', 'value': '财务整板块复核'},
                  {'label': '负责人', 'value': '邓艳丽'},
                  {'label': '已耗时', 'value': '92.0 小时'},
                  {'label': '已催办', 'value': '17 次'},
                ],
              },
              {
                'title': '浙江产险渠道业务提案',
                'status': '超时66h',
                'statusTone': 'red',
                'owner': '王一凡 / 邓艳丽',
                'department': '能源板块 / 财务与资金',
                'sourceLabel': '提案#410',
                'proposalId': 410,
                'facts': [
                  {'label': '卡单环节', 'value': '市场板块 / 财务复核'},
                  {'label': '负责人', 'value': '王一凡、邓艳丽'},
                  {'label': '已耗时', 'value': '66.3 小时'},
                  {'label': '已催办', 'value': '11 次'},
                ],
              },
              {
                'title': '抖音家政业务提案',
                'status': '超时49h',
                'statusTone': 'gold',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '提案#251',
                'proposalId': 251,
                'facts': [
                  {'label': '卡单环节', 'value': '财务整板块复核'},
                  {'label': '负责人', 'value': '邓艳丽'},
                  {'label': '已耗时', 'value': '48.6 小时'},
                  {'label': '已催办', 'value': '8 次'},
                ],
              },
            ],
          },
          {
            'key': 'sales',
            'label': '销售完成',
            'badge': '5',
            'items': [
              {
                'title': '中石油普惠现金券（交易）',
                'value': '7.86亿/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '提案归集',
                'facts': [
                  {'label': '完成笔数', 'value': '1 笔'},
                  {'label': '预计年化流水', 'value': '78,630 万'},
                ],
              },
              {
                'title': '中石油特惠现金券（交易）',
                'value': '4.32亿/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '提案归集',
                'facts': [
                  {'label': '完成笔数', 'value': '2 笔'},
                  {'label': '预计年化流水', 'value': '43,200 万'},
                ],
              },
              {
                'title': '公共出行',
                'value': '654万/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '通信板块',
                'owner': '石淼 / 徐峥 / 陈晨',
                'sourceLabel': '提案归集',
                'facts': [
                  {'label': '完成笔数', 'value': '1 笔'},
                  {'label': '预计年化', 'value': '654 万'},
                ],
              },
              {
                'title': '会员套餐订阅',
                'value': '200万/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '通信板块',
                'owner': '石淼 / 徐峥 / 陈晨',
                'sourceLabel': '提案归集',
                'facts': [
                  {'label': '完成笔数', 'value': '1 笔'},
                  {'label': '预计年化', 'value': '200 万'},
                ],
              },
            ],
          },
        ],
      },
      '成本审批': {
        'title': '成本审批',
        'subtitle': '本周通过 45 笔 · 归集获批金额 166.67 万元',
        'sourceLabel': '审批 · 成本归集（按通过时间）',
        'summaryKpis': [
          {
            'label': '获批总额',
            'value': '166.67万',
            'note': '共通过 45 笔',
            'tone': 'purple',
          },
          {
            'label': '项目成本占比',
            'value': '90.1%',
            'note': '仅 2 笔 · 150.20万',
            'tone': 'gold',
          },
          {
            'label': '最大支出大口',
            'value': '能源板块',
            'note': '王一凡/钟昕 · 150.20万',
            'tone': 'blue',
          },
        ],
        'groups': [
          {
            'key': 'by_dept',
            'label': '按部门归集',
            'badge': '4部门',
            'items': [
              {
                'title': '能源板块（负责人：王一凡、钟昕）',
                'value': '150.20万',
                'status': '占比 90.1%',
                'statusTone': 'gold',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '主要类别', 'value': '项目成本（2 笔）'},
                  {'label': '占比', 'value': '90.1%'},
                ],
              },
              {
                'title': '行政人事部（负责人：胡珏）',
                'value': '11.68万',
                'status': '占比 7.0%',
                'statusTone': 'blue',
                'department': '行政人事部',
                'owner': '胡珏',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '主要类别', 'value': '经营成本'},
                  {'label': '占比', 'value': '7.0%'},
                ],
              },
              {
                'title': '通信板块（负责人：石淼、徐峥、陈晨）',
                'value': '4.64万',
                'status': '占比 2.8%',
                'statusTone': 'purple',
                'department': '通信板块',
                'owner': '石淼 / 徐峥 / 陈晨',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '主要类别', 'value': '经营/业务成本'},
                  {'label': '占比', 'value': '2.8%'},
                ],
              },
              {
                'title': '科技研发中心（负责人：李凡伊、朱子姝、刘帆）',
                'value': '0.15万',
                'status': '占比 0.1%',
                'statusTone': 'teal',
                'department': '科技研发中心',
                'owner': '李凡伊 / 朱子姝 / 刘帆',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '占比', 'value': '0.1%'},
                ],
              },
            ],
          },
          {
            'key': 'by_type',
            'label': '按费用类别',
            'badge': '4类',
            'items': [
              {
                'title': '项目成本',
                'value': '150.20万',
                'status': '2 笔',
                'statusTone': 'gold',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '笔均金额', 'value': '75.10 万'},
                  {'label': '占总额比', 'value': '90.1%'},
                ],
              },
              {
                'title': '经营成本',
                'value': '16.21万',
                'status': '9 笔',
                'statusTone': 'blue',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '笔均金额', 'value': '1.80 万'},
                  {'label': '占总额比', 'value': '9.7%'},
                ],
              },
              {
                'title': '业务成本',
                'value': '0.26万',
                'status': '30 笔',
                'statusTone': 'teal',
                'sourceLabel': '成本归集',
                'facts': [
                  {'label': '笔均金额', 'value': '87 元'},
                  {'label': '占总额比', 'value': '0.2%'},
                ],
              },
              {
                'title': '税务成本',
                'value': '0.00万',
                'status': '4 笔',
                'statusTone': 'purple',
                'sourceLabel': '成本归集',
              },
            ],
          },
        ],
      },
      '会议纪要': {
        'title': '会议纪要',
        'subtitle': '本周录入 87 场 · 已生成 72 份（按 6 大口归并）',
        'sourceLabel': '会议纪要台账（2026-12-07 至 12-13）',
        'metrics': [
          {
            'label': '科技研发中心',
            'currentValue': '47 场',
            'previousValue': '42 份',
            'deltaLabel': '李凡伊/朱子姝/刘帆',
          },
          {
            'label': '运营中心',
            'currentValue': '16 场',
            'previousValue': '11 份',
            'deltaLabel': '欧阳巍',
          },
          {
            'label': '通信板块',
            'currentValue': '10 场',
            'previousValue': '7 份',
            'deltaLabel': '石淼/徐峥/陈晨',
          },
          {
            'label': '总裁办',
            'currentValue': '5 场',
            'previousValue': '4 份',
            'deltaLabel': '-',
          },
          {
            'label': '能源板块',
            'currentValue': '4 场',
            'previousValue': '3 份',
            'deltaLabel': '王一凡/钟昕',
          },
          {
            'label': '财务与资金',
            'currentValue': '3 场',
            'previousValue': '3 份',
            'deltaLabel': '邓艳丽',
          },
          {
            'label': '行政人事部',
            'currentValue': '2 场',
            'previousValue': '2 份',
            'deltaLabel': '胡珏',
          },
        ],
      },
      '知识库（非会议纪要）': {
        'title': '知识库（非会议纪要）',
        'subtitle': '本周新增 16 篇业务/技术方案沉淀（已过滤 99 篇会议纪要）',
        'sourceLabel': '知识库文档台账（2026-12-07 至 12-13）',
        'formulaNote': '按专题方向归集，已自动排除系统同步及手动上传的会议纪要。',
        'summaryKpis': [
          {'label': '本周新增', 'value': '16 篇', 'note': '非会议纪要', 'tone': 'purple'},
          {'label': '卫健委专题', 'value': '12 篇', 'note': '占比 75%', 'tone': 'teal'},
          {'label': '技术规范/归档', 'value': '4 篇', 'note': '占比 25%', 'tone': 'blue'},
        ],
        'groups': [
          {
            'key': 'kb_topics',
            'label': '按专题归集',
            'badge': '3专题',
            'items': [
              {
                'title': '卫健委与家医智管通科研方案专题',
                'value': '12 篇',
                'status': '重点沉淀',
                'statusTone': 'purple',
                'department': '通信板块',
                'owner': '陈晨（归口）',
                'sourceLabel': '知识库文档台账',
                'facts': [
                  {'label': '涵盖内容', 'value': '科研专项建议、利润测算、转化实施方案、规划建议稿'},
                ],
              },
              {
                'title': '出行与卡规范技术文档',
                'value': '2 篇',
                'status': '技术规范',
                'statusTone': 'blue',
                'department': '科技研发中心',
                'owner': '李凡伊 / 朱子姝 / 刘帆',
                'sourceLabel': '知识库文档台账',
                'facts': [
                  {'label': '涵盖内容', 'value': 'GP-卡规范 V2.1.1、和包出行能力外放文档'},
                ],
              },
              {
                'title': '行政归档与例会材料',
                'value': '2 篇',
                'status': '归档',
                'statusTone': 'teal',
                'department': '财务与资金 / 科技研发',
                'sourceLabel': '知识库文档台账',
              },
            ],
          },
        ],
      },
      '差旅': {
        'title': '差旅',
        'subtitle': '已入库费用 3.19 万元 · 15 人 · 8 个省级地区 · 用车待核查 72 条',
        'sourceLabel': '差旅管理 · 携程已入库订单（最近入库 12-12 00:10）',
        'summaryKpis': [
          {'label': '已入库费用', 'value': '3.19万', 'note': '15 人 · 8 省', 'tone': 'purple'},
          {'label': '机酒占比', 'value': '88.1%', 'note': '机1.43万 · 酒1.38万', 'tone': 'blue'},
          {'label': '用车待核查', 'value': '72 条', 'note': '0.33万 · 已确认 0', 'tone': 'gold'},
        ],
        'metrics': [
          {'label': '北京', 'currentValue': '1.30万', 'previousValue': '-', 'deltaLabel': '占比 40.8%'},
          {'label': '湖北', 'currentValue': '0.78万', 'previousValue': '-', 'deltaLabel': '占比 24.5%'},
          {'label': '广西', 'currentValue': '0.55万', 'previousValue': '-', 'deltaLabel': '占比 17.2%'},
          {'label': '其他 5 省', 'currentValue': '0.57万', 'previousValue': '-', 'deltaLabel': '占比 17.9%'},
        ],
      },
      '消息履约': {
        'title': '消息履约（按部门负责人归口）',
        'subtitle': '本周必回 80 条 · 已回 54 条（67.5%）· 待回 26 条 · 短信催办 40 次',
        'sourceLabel': '消息回复履约台账（2026-12-07 至 12-13）',
        'formulaNote': '老板全局视角按 6 大口与归口主要负责人汇总，不越级列出一线基层员工；负责人版可查看本部门下属明细。',
        'summaryKpis': [
          {'label': '本周必回', 'value': '80 条', 'note': '已回 54 条', 'tone': 'purple'},
          {'label': '回复率', 'value': '67.5%', 'note': '待回 26 条', 'tone': 'gold'},
          {'label': '短信催办', 'value': '40 次', 'note': '超时升级提醒', 'tone': 'red'},
        ],
        'groups': [
          {
            'key': 'by_dept_leader',
            'label': '按部门归口汇总',
            'badge': '26条待回',
            'items': [
              {
                'title': '财务与资金',
                'value': '待回 8+',
                'status': '高频催办',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '消息履约汇总',
                'facts': [
                  {'label': '归口负责人', 'value': '邓艳丽'},
                  {'label': '重点待回', 'value': '8 条'},
                  {'label': '触发短信催办', 'value': '11 次'},
                ],
              },
              {
                'title': '能源板块',
                'value': '待回 5',
                'status': '待跟进',
                'statusTone': 'red',
                'owner': '王一凡 / 钟昕',
                'department': '能源板块',
                'sourceLabel': '消息履约汇总',
                'facts': [
                  {'label': '归口负责人', 'value': '王一凡、钟昕'},
                  {'label': '重点待回', 'value': '5 条'},
                  {'label': '触发短信催办', 'value': '5 次'},
                ],
              },
              {
                'title': '行政人事部',
                'value': '待回 3',
                'status': '待跟进',
                'statusTone': 'gold',
                'owner': '胡珏',
                'department': '行政人事部',
                'sourceLabel': '消息履约汇总',
                'facts': [
                  {'label': '归口负责人', 'value': '胡珏'},
                  {'label': '重点待回', 'value': '3 条'},
                  {'label': '触发短信催办', 'value': '4 次'},
                ],
              },
              {
                'title': '通信板块',
                'value': '待回 2',
                'status': '关注',
                'statusTone': 'gold',
                'owner': '石淼 / 徐峥 / 陈晨',
                'department': '通信板块',
                'sourceLabel': '消息履约汇总',
                'facts': [
                  {'label': '归口负责人', 'value': '石淼、徐峥、陈晨'},
                  {'label': '重点待回', 'value': '2 条'},
                  {'label': '触发短信催办', 'value': '2 次'},
                ],
              },
            ],
          },
        ],
      },
      '逾期任务': {
        'title': '逾期主任务（按部门负责人归口）',
        'subtitle': '非业务线当前逾期主任务共 28 项（行政人事 13 · 研发 9 · 财务 4 · 运营 2）',
        'sourceLabel': '千机主任务台账（截至 2026-12-13）',
        'formulaNote': '仅统计主任务（不含子任务）；老板视角按 4 个非业务大口与归口负责人汇总。',
        'summaryKpis': [
          {'label': '逾期主任务', 'value': '28 项', 'note': '非业务线合计', 'tone': 'red'},
          {'label': '最高逾期部门', 'value': '行政人事', 'note': '胡珏 · 13 项', 'tone': 'gold'},
          {'label': '研发 / 财务 / 运营', 'value': '9 / 4 / 2', 'note': '按归口统计', 'tone': 'blue'},
        ],
        'groups': [
          {
            'key': 'overdue_by_dept',
            'label': '按部门归口',
            'badge': '28项',
            'items': [
              {
                'title': '行政人事部（负责人：胡珏）',
                'value': '逾期 13 项',
                'status': '重点督办',
                'statusTone': 'red',
                'owner': '胡珏',
                'department': '行政人事部',
                'sourceLabel': '千机主任务台账',
                'facts': [
                  {'label': '本周完成主任务', 'value': '0 项'},
                  {'label': '推进中', 'value': '2 项'},
                  {'label': '超期最久', 'value': '2026-09-30'},
                ],
                'detailText': '代表性超期主任务：主任务#296「确定新业务主体（锦仙、纵横）法人人选」（截止 2026-09-30，进度 0%）。',
              },
              {
                'title': '科技研发中心（负责人：李凡伊、朱子姝、刘帆）',
                'value': '逾期 9 项',
                'status': '待清理',
                'statusTone': 'gold',
                'owner': '李凡伊 / 朱子姝 / 刘帆',
                'department': '科技研发中心',
                'sourceLabel': '千机主任务台账',
                'facts': [
                  {'label': '本周完成主任务', 'value': '46 项'},
                  {'label': 'AI研发 / 出行 / 能源', 'value': '逾 4 / 4 / 1'},
                ],
                'detailText': '代表性超期主任务：主任务#254「建设人员真实动态AI评价」（进度 0%）、主任务#382「AI豆充值测试支撑」（进度 0%）、主任务#421「车生活对接特来电」（进度 98% 待收尾）。',
              },
              {
                'title': '财务与资金（负责人：邓艳丽）',
                'value': '逾期 4 项',
                'status': '关注',
                'statusTone': 'gold',
                'owner': '邓艳丽',
                'department': '财务与资金',
                'sourceLabel': '千机主任务台账',
                'facts': [
                  {'label': '本周完成主任务', 'value': '4 项'},
                  {'label': '推进中', 'value': '8 项'},
                ],
              },
              {
                'title': '运营中心（负责人：欧阳巍）',
                'value': '逾期 2 项',
                'status': '待验收',
                'statusTone': 'blue',
                'owner': '欧阳巍',
                'department': '运营中心',
                'sourceLabel': '千机主任务台账',
                'facts': [
                  {'label': '本周完成主任务', 'value': '0 项'},
                  {'label': '代表项', 'value': '#303 接口联调 / #302 客诉机制待关闭'},
                ],
              },
            ],
          },
        ],
      },
    },
    'departmentAnalysis': {
      'sourceLabel': '千机填报周报（11 位主要负责人 · 2026-12-06 至 12-12）',
      'submittedCount': 7,
      'expectedCount': 11,
      'submittedDepartments': ['通信板块(3)', '能源板块(1)', '科技研发(2)', '运营中心(1)'],
      'highlights': [
        {
          'summary': '平安 3 个石油主体完成 D+1 回款切换，释放资金 384 万；杭金投 3,000 万额度已出款完毕',
          'department': '能源板块',
          'author': '王一凡',
          'reportId': 38,
          'quote': '本周完成3个主体石油业务D+1回款切换，预计释放1天资金，金额384万；杭州金投本周出款500万，总计已出款3000万，初步合作额度已出款完毕。',
        },
        {
          'summary': '通用应收自动对账引擎落地平安渠道，并清理 654 万混收错账（消除 582.91 万账面偏差）',
          'department': '科技研发中心',
          'author': '李凡伊',
          'reportId': 30,
          'quote': '查清平安返费与优惠买单 20 笔共 654 万元混收流水并配合财务完成拆分核销，已消除 582.91 万元账面偏差；能源经营总资产统一全站 14 项核心财务指标口径。',
        },
        {
          'summary': '宁夏加油会员、贵州出行会员启动推广完成 1,000+ 新增；确认越宸能源承接石油数字商品三方签约',
          'department': '通信板块',
          'author': '徐峥',
          'reportId': 27,
          'quote': '宁夏加油会员、贵州出行会员本周已启动推广，完成1000+用户新增；金科积分业务可收取油品发票，我司确认主体为“越宸能源”承接三方协议签约。',
        },
        {
          'summary': '易推宝完成 Go→Java 迁移与两轮闭环改造，中山地推单周从 917 笔升至 1,217 笔',
          'department': '科技研发中心',
          'author': '刘帆',
          'reportId': 19,
          'quote': '易推宝配合运营部门完成了两轮改造，完成了后台创建任务-站员推销-核销提现及C端购券核销两个场景的闭环开发工作。',
        },
      ],
      'risks': [
        {
          'summary': '运营中心本周未追回返利，待追回资金总额升至 805.8 万（含难点省 266 万）',
          'department': '运营中心',
          'author': '欧阳巍',
          'reportId': 35,
          'quote': '本周未追回资金，待追回资金，总计金额约805.8万（含下月目标及难点省），本月合计目标追回380.8万，其中下周目标142.8万元。',
          'urgency': 'high',
        },
        {
          'summary': '金科出行金模式切换缓慢，贵州出行会员试推后叫停',
          'department': '通信板块',
          'author': '石淼',
          'reportId': 28,
          'quote': '出行金模式切换缓慢，与金科侧领导沟通，安排专人跟进，按照1月内必须完成推进；出行会员：贵州推广试推后叫停。',
          'urgency': 'high',
        },
        {
          'summary': '联通政企部商户保走保司路径行不通，被迫改走权益引入重新发起流程',
          'department': '通信板块',
          'author': '陈晨',
          'reportId': 4,
          'quote': '政企部的商户保引入流程走保司路径行不通，还是需要走权益引入模式，政企部正在重新发起权益引入流程。',
          'urgency': 'normal',
        },
        {
          'summary': '盛付通 2 笔合计约 17.8 万进账待核查是否漏导；新封板规则待存量切换复核',
          'department': '科技研发中心',
          'author': '李凡伊',
          'reportId': 30,
          'quote': '盛付通 2 月 12 日、13 日两笔合计约 17.8 万元进账仍需核查是否漏导；平安应收自动对账与能源经营总资产新封板规则还需配合完成存量数据切换与最终复核。',
          'urgency': 'normal',
        },
      ],
      'coordinations': [
        {
          'summary': '抖音-保险产险总部仅同意少儿百万医与慢病（与加油场景无关），需领导介入协调产品调整',
          'department': '通信板块',
          'author': '徐峥',
          'reportId': 27,
          'quote': '产品这块反馈产险总部只同意少儿百万医和慢病，已经在申报中，但这类产品与加油场景基本不关联，已反馈产险及壹钱包领导看是否可介入调整保险产品。',
          'urgency': 'high',
        },
      ],
      'rawReports': [
        {
          'reportId': 38,
          'department': '能源板块',
          'author': '王一凡',
          'submittedAt': '2026-12-13',
          'summary': '1. 易推宝地推：中山上周917笔、本周1217笔（日均破170笔），目标250-300笔/天；广东确认10%特惠活动，河南确认差异33万。\n2. 省份切换：云南确认制券链路（利润率0.55%，规模1300万）；四川协议已用印（利润率1.1%，规模4000万）；平安3主体切换D+1回款释放384万。\n3. 石化：沟通5-11月历史开票预计7.47亿；补充协议二我司与平安已用印。\n4. Fintech：杭金投本周出款500万（累计3000万完毕）；中金同盛目标融资5000万预计下周上会；深圳工行300万预计下周五放款。',
          'nextPlan': '下周完成易推宝小程序提测上线交付；云南/四川打款切换上线；浙江协同壹钱包拜访石油；中金同盛上会及深圳工行面签放款。',
        },
        {
          'reportId': 27,
          'department': '通信板块',
          'author': '徐峥',
          'submittedAt': '2026-12-13',
          'summary': '一、提案进度：整体20个，完成17个，审核中3个；新增发起中石油-银联云闪券项目合作提案。\n二、产品：华润万家虚拟卡券完成开网并提供UAT域名，实物初审中；高德打车方案设计中；中国石油确认“越宸能源”承接三方协议签约；宁夏加油会员、贵州出行会员启动推广完成1000+新增。\n三、渠道：抖音-保险湖北产险报合规与消保评估，产品与加油场景不关联已反馈领导介入。',
          'nextPlan': '1、新增提报华润万家项目提案；2、完成华润万家数字卡券技术对接及配置、实物初审；3、分省会员套餐推广提量，解决广东移动明星来电问题；4、推进产险侧抖音-保险费用链路及产品优化。',
        },
        {
          'reportId': 28,
          'department': '通信板块',
          'author': '石淼',
          'submittedAt': '2026-12-13',
          'summary': '金科出行业务完成7个提案、流程中5个；DICT四期协议下周返回用印；权益金结算定为107%核销结算；金陵通下周用印、潇湘卡下周发函；贵州出行会员试推后叫停，广西月内恢复，湖北待启动；完成大新银行保理，加快推进深圳星和500万保理放款；蚂蚁数科协议流程中。',
          'risks': '出行金模式切换缓慢，与金科侧领导沟通，安排专人跟进，按照1月内必须完成推进。',
          'nextPlan': '1.四期协议完成签约并加快保理业务。2.金陵通潇湘卡切换推进。3.出行平台资源引入推进：包括高德、高铁、商旅等。',
        },
        {
          'reportId': 4,
          'department': '通信板块',
          'author': '陈晨',
          'submittedAt': '2026-12-12',
          'summary': '1. 联通加油会员：到联通沃支付沟通，政企部商户保走保司路径行不通，重新发起权益引入流程；按公众部要求修改个人保险上会材料。\n2. 卫健委项目：完成进度汇报，明确央行支付通道、可信数字身份(CTID+DID)、区块链存证及医生端A科研平台底座。\n3. 渠道：山西移动平安好车主CPA 21元渠道已上报待签字；湖北/湖南电信待销售品政策确认；北京中抚与江苏太保合同预计18日前签订。',
          'nextPlan': '跟进联通权益上会进展；卫健委完成底层能力接口对接；联系广东联通拜访推进权益合作。',
        },
        {
          'reportId': 35,
          'department': '运营中心',
          'author': '欧阳巍',
          'submittedAt': '2026-12-13',
          'summary': '1. 日清月结：本周资金增加459万（杭金投300万+平安D+1释放384万-自然流流出225万），无断券；本周未追回资金，待追回总计约805.8万（下周目标142.8万）。\n2. 发票：12.5-12.9石油回票242万（河南180.9万、湖南49万、江西6.9万、内蒙5.4万）。\n3. AI智能客服：完成语音回复测试验收，持续更新知识库。\n4. 其它：完成多渠道/地推管理办法文案；湖北移动加油权益完成16地市沟通。',
          'nextPlan': '1、内蒙/贵州/福建返利跟进；2、河南/陕西/安徽资金追回；3、云南/宁夏历史对账清算；4、各省中石油开票跟进；5、AI客服优化；6、地推系统完善；7、运营商推广渠道6～9月账单对账流程发起。',
        },
        {
          'reportId': 30,
          'department': '科技研发中心',
          'author': '李凡伊',
          'submittedAt': '2026-12-13',
          'summary': '1. 通用应收自动对账引擎在平安渠道落地；\n2. 能源经营总资产新版本落地，统一14项核心财务指标口径，建立业财比对与日度封板回溯；\n3. 对齐43个核心能源项目主数据层级；\n4. 查清平安返费与优惠买单20笔654万混收流水并完成拆分核销，消除582.91万账面偏差；完成浙江中石油4-11月补贴取数。',
          'risks': '1. 盛付通2月12/13日两笔合计约17.8万进账需核查是否漏导；2. 平安自动对账与新封板规则需配合完成存量数据切换与复核。',
          'nextPlan': '1. 跟进能源经营总资产存量切换与复核；2. 跟踪平安自动对账效果并核实盛付通进账；3. 推进贵州出行会员对接收尾与客诉管理模块开发。',
        },
        {
          'reportId': 19,
          'department': '科技研发中心',
          'author': '刘帆',
          'submittedAt': '2026-12-12',
          'summary': '1. 易推宝完成 Go→Java 架构迁移及两轮改造，打通 C 端购券核销与站员推销佣金提现闭环；\n2. 推进中石油 3.0 与多渠道产品进度；\n3. AI 营销平台新增自进化策略巡检、决策卡片与营销活动日历。',
          'nextPlan': '1. 易推宝小程序提测、上线、交付（配 C 端与站长操作小视频）；2. 多渠道完成一期交付；3. 整理银联云闪券与平安四方支付对接需求。',
        },
      ],
    },
    'planComparison': {
      'sourceLabel': '双周负责人填报周报逐字比对（11.29–12.05 下周计划 vs 12.06–12.12 实际）',
      'previousPeriodLabel': '11月29日–12月5日',
      'currentPeriodLabel': '12月6日–12月12日',
      'missingLastWeekDepartments': [
        '能源板块（王一凡/钟昕）',
        '科技研发中心（李凡伊/朱子姝/刘帆）',
        '财务与资金（邓艳丽）',
        '行政人事部（胡珏）',
      ],
      'items': [
        {
          'department': '通信板块',
          'author': '徐峥',
          'previousReportId': 5,
          'previousPlanQuote': '3、启动分省会员套餐订阅产品的推广。',
          'status': 'achieved',
          'currentReportId': 27,
          'currentEvidenceQuote': '宁夏加油会员、贵州出行会员本周已启动推广，完成1000+用户新增。',
          'comparisonReason': '宁夏与贵州分省会员套餐已如期启动推广并产生 1,000+ 新增用户。',
        },
        {
          'department': '通信板块',
          'author': '陈晨',
          'previousReportId': 6,
          'previousPlanQuote': '继续沟通山西移动愿意做CPA模式的电渠资源。',
          'status': 'achieved',
          'currentReportId': 4,
          'currentEvidenceQuote': '山西移动平安好车主投流渠道已确认，cpa模式投流价格21元。渠道已经报给移动，目前等待省公司魏总签字。',
          'comparisonReason': 'CPA 投流渠道及 21 元单价已确认并上报省公司签批。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '4.出行业务结构调整',
          'status': 'achieved',
          'currentReportId': 28,
          'currentEvidenceQuote': '权益金结算溢价模式完成沟通，定为107%核销结算…新增2b产品线规划完成沟通，准备企业车服方案，商旅资源引入。',
          'comparisonReason': '107% 结算溢价模式与 2B 企业车服规划均已完成沟通定调。',
        },
        {
          'department': '运营中心',
          'author': '欧阳巍',
          'previousReportId': 11,
          'previousPlanQuote': '4、AI客服系统产品演示；',
          'status': 'achieved',
          'currentReportId': 35,
          'currentEvidenceQuote': 'AI通话智能语音回复测试验收，可根据知识库进行基础问答；持续更新售后话术知识库。',
          'comparisonReason': 'AI 智能客服语音回复已完成测试验收并可进行基础问答。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '1.金科保理业务完成提款。',
          'status': 'in_progress',
          'currentReportId': 28,
          'currentEvidenceQuote': '完成大新银行保理；加快推进深圳星和保理，目标月内完成放款500万元。',
          'comparisonReason': '大新银行保理已完成，但深圳星和 500 万放款仍在推进，尚未全部提款。',
        },
        {
          'department': '通信板块',
          'author': '徐峥',
          'previousReportId': 5,
          'previousPlanQuote': '2、完成金科爱购积分商城华润万家数字卡券商品的技术对接及产品配置；完成实物商品的入驻初审。',
          'status': 'in_progress',
          'currentReportId': 27,
          'currentEvidenceQuote': '虚拟卡券类-本周华润万家侧已完成开网并提供了正式的uat域名…下周一将沟通金科侧接入号、商户密钥；实物商品申报初审中，预计下周进入待上会评审阶段。',
          'comparisonReason': '华润万家已完成开网给 UAT 域名，但金科技术直连配置与实物初审尚未完结。',
        },
        {
          'department': '通信板块',
          'author': '陈晨',
          'previousReportId': 6,
          'previousPlanQuote': '前往联通沃支付拜访推进保险会员产品上线。',
          'status': 'in_progress',
          'currentReportId': 4,
          'currentEvidenceQuote': '本周到联通沃支付沟通，政企部的商户保引入流程走保司路径行不通，还是需要走权益引入模式，政企部正在重新发起权益引入流程。',
          'comparisonReason': '已完成拜访，但因原保司路径走不通改为权益引入重新发起，上线延后。',
        },
        {
          'department': '通信板块',
          'author': '陈晨',
          'previousReportId': 6,
          'previousPlanQuote': '卫健委项目：下周明确知识产权标的物的拆分，并梳理政策性资源、商业变现框架及支付通道详细情况。',
          'status': 'in_progress',
          'currentReportId': 4,
          'currentEvidenceQuote': '本周与卫健委科研所进行项目进展汇报，明确现阶段搭建平台基础能力底座，包括央行支付通道、可信数字身份(CTID+DID)…医生端接入A科研平台。',
          'comparisonReason': '已明确央行支付通道和基础底座，但知识产权标的物拆分与商业变现框架未提及。',
        },
        {
          'department': '运营中心',
          'author': '欧阳巍',
          'previousReportId': 11,
          'previousPlanQuote': '3、各省中石油开票跟进（内蒙、山东、上海、湖北、江苏、山西）；',
          'status': 'in_progress',
          'currentReportId': 35,
          'currentEvidenceQuote': '本周12.5-12.9石油回票242万（内蒙5.4万、河南180.9万、湖南49万、江西6.9万）；持续重点推进内蒙、山东、上海、湖北、江苏、山西开具发票。',
          'comparisonReason': '本周回票 242 万（较上周 4,003 万明显回落），重点省仍需持续推进。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '2.广西，贵州，湖北三省业务恢复。',
          'status': 'delayed',
          'currentReportId': 28,
          'currentEvidenceQuote': '出行会员：贵州推广试推后叫停；广西线下渠道完成沟通，月内恢复省内推广。加油会员：湖北待开始推广。',
          'comparisonReason': '三省均未真正恢复放量（贵州试推叫停、广西待月内恢复、湖北待启动）。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '3.dict协议签约',
          'status': 'delayed',
          'currentReportId': 28,
          'currentEvidenceQuote': '四期：协议下周返回我司用印。',
          'comparisonReason': '上周预计中旬签约，本周仍停留在等待协议返回用印阶段。',
        },
        {
          'department': '通信板块',
          'author': '徐峥',
          'previousReportId': 5,
          'previousPlanQuote': '1、新增提报提案：运营商点播（积分）-爱购积分商城华润万家项目提案、中石化-银联云闪券项目提案。',
          'status': 'delayed',
          'currentReportId': 27,
          'currentEvidenceQuote': '按积分商城规则提报华润项目子提案（下周计划仍列：新增提报华润万家项目提案）；中石化-银联云闪券提案本周未提及。',
          'comparisonReason': '华润万家提案延续至下周计划，中石化-银联云闪券提案本周无进展记录。',
        },
        {
          'department': '运营中心',
          'author': '欧阳巍',
          'previousReportId': 11,
          'previousPlanQuote': '1、中石油内蒙（28万）、贵州（3万）返利追回，同步跟进其它省返利；',
          'status': 'delayed',
          'currentReportId': 35,
          'currentEvidenceQuote': '本周未追回资金…下周待返利省：内蒙28万，贵州3万，福建5.6万，合计36.6万。',
          'comparisonReason': '上周预计本周催回的内蒙 28 万与贵州 3 万均未到账，原样顺延至下周。',
        },
        {
          'department': '运营中心',
          'author': '欧阳巍',
          'previousReportId': 11,
          'previousPlanQuote': '7、运营商推广渠道6～9月份账单对账。',
          'status': 'unmentioned',
          'currentReportId': 35,
          'currentEvidenceQuote': '',
          'comparisonReason': '本周周报总结完全未提及进展，且原样顺延出现在下周计划第 7 条。',
        },
      ],
    },
    'departmentRows': [
      {
        'department': '通信板块',
        'leaderNames': '石淼、徐峥、陈晨',
        'subDepartments': ['数字化解决方案中心 · 通信板块（13人）'],
        'isBusiness': true,
        'proposalDone': '4 笔',
        'costApproved': '4.64万',
        'minutesCount': '7 份',
        'travelAmount': '1.58万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '3/3人',
        'planRateLabel': '3/10',
      },
      {
        'department': '能源板块',
        'leaderNames': '王一凡、钟昕',
        'subDepartments': ['数字化解决方案中心 · 能源板块（10人）'],
        'missingSubDepartments': ['钟昕（负责人本周未提交周报）'],
        'isBusiness': true,
        'proposalDone': '4 笔',
        'costApproved': '150.20万',
        'minutesCount': '3 份',
        'travelAmount': '1.00万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '1/2人',
        'planRateLabel': '-',
      },
      {
        'department': '科技研发中心',
        'leaderNames': '李凡伊、朱子姝、刘帆',
        'subDepartments': [
          '科技研发中心 · AI研发（9人）',
          '产业研发 · 出行组（18人）',
          '产业研发 · 能源组（6人）',
        ],
        'missingSubDepartments': ['朱子姝（未交）', '产业研发 · 出行组（18人无归口周报）'],
        'isBusiness': false,
        'taskDone': '46',
        'taskOverdueCount': 9,
        'taskDetailNote': '主任务：AI研发23 / 出行组19 / 能源组4 · 逾期9',
        'costApproved': '0.15万',
        'minutesCount': '42 份',
        'travelAmount': '0.07万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '2/3人',
        'planRateLabel': '-',
      },
      {
        'department': '运营中心',
        'leaderNames': '欧阳巍',
        'subDepartments': ['运营中心（9人）'],
        'isBusiness': false,
        'taskDone': '0',
        'taskOverdueCount': 2,
        'taskDetailNote': '主任务逾期2',
        'costApproved': '0万',
        'minutesCount': '11 份',
        'travelAmount': '0万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '1/1人',
        'planRateLabel': '1/4',
      },
      {
        'department': '财务与资金',
        'leaderNames': '邓艳丽',
        'subDepartments': ['财务数据中心（12人）', '资金运营部（2人）'],
        'isBusiness': false,
        'taskDone': '4',
        'taskOverdueCount': 4,
        'taskDetailNote': '主任务：推进中8 · 逾期4',
        'costApproved': '0万',
        'minutesCount': '3 份',
        'travelAmount': '0.28万',
        'weeklyReportSubmitted': false,
        'weeklyReportStatusLabel': '-',
        'planRateLabel': '-',
      },
      {
        'department': '行政人事部',
        'leaderNames': '胡珏',
        'subDepartments': ['行政人事部（6人）'],
        'isBusiness': false,
        'taskDone': '0',
        'taskOverdueCount': 13,
        'taskDetailNote': '主任务：推进中2 · 逾期13',
        'costApproved': '11.68万',
        'minutesCount': '2 份',
        'travelAmount': '0.08万',
        'weeklyReportSubmitted': false,
        'weeklyReportStatusLabel': '-',
        'planRateLabel': '-',
      },
    ],
  },
};

// ═══════════════════════════════════════════════════════════════════════════
// 2. 业务负责人视角 A：通信板块（石淼 / 徐峥 / 陈晨）
//    - 屏蔽公司总利润与能源板块财务数据
//    - 聚焦本板块提案完成、3 位负责人双周计划对比（3/10）、卫健委知识沉淀与本板块消息履约
// ═══════════════════════════════════════════════════════════════════════════

const _commLeaderMarkdown = '''
# 通信板块周报
2026.12.07 – 12.13 · 业务操盘视图

## 实际经营
- 利润 **0.60 万元** · 本板块 3 条产品线归集（已覆盖 5 个统计日）

| 通信板块产品线 | 本周利润 |
| --- | ---: |
| 会员套餐订阅 | 2.34 万元 |
| 运营商点播（积分） | 2.22 万元 |
| 满减券（交易） | -3.96 万元 |

数据来源：灯塔 · 经营账本（通信板块产品线归集）

## 提案进展
通过／完成 **4 笔**（含销售提案 2 笔、运营商授信 1 笔）

**销售提案 · 本板块完成 2 笔**

预计年化总规模 **854.00 万元** · 覆盖 2／2 笔
- 公共出行 1 笔 · **654.00 万元**
- 会员套餐订阅 1 笔 · **200.00 万元**

运营商资金提案 · 实际授信 **1000.00 万元** · 覆盖 1 笔已通过提案

数据来源：提案审批与合同归集（通信板块）

## 成本审批
本板块获批 **4.64 万元**（差旅已入库 1.58 万元）

数据来源：审批 · 成本归集（通信板块）

## 会议纪要
录入 **10 场**　已生成 **7 份**

数据来源：会议纪要台账（通信板块）

## 知识库（非会议纪要）
本周新增 **12 篇**（卫健委科研专项与家医智管通方案专题）

数据来源：知识库文档台账（通信板块）

## 消息履约
本板块待回复 **2 条**（触发短信催办 2 次）

数据来源：消息回复履约台账（通信板块）
''';

const _commLeaderPayload = <String, dynamic>{
  'executiveReport': {
    'periodLabel': '2026.12.07 – 12.13 · 业务操盘视图',
    'viewScope': 'leader',
    'scopeBadge': '业务负责人版 · 通信板块',
    'overviewTableTitle': '本板块负责人一览',
    'sections': {
      '实际经营': {
        'title': '实际经营（通信板块）',
        'subtitle': '本板块 3 条产品线合计利润 0.60 万元（不含能源与公司级汇总）',
        'sourceLabel': '灯塔 · 经营账本（通信板块产品线 · 12.07 至 12.13）',
        'formulaNote': '仅汇总通信板块归属的会员套餐订阅、运营商点播（积分）、满减券（交易）3 条产品线真实日度快照利润。',
        'summaryKpis': [
          {'label': '本板块合计利润', 'value': '0.60万', 'note': '3 条产品线归集', 'tone': 'purple'},
          {'label': '盈利主力', 'value': '+4.56万', 'note': '会员2.34 · 积分2.22', 'tone': 'teal'},
          {'label': '亏损关注项', 'value': '-3.96万', 'note': '满减券（交易）', 'tone': 'red'},
        ],
        'groups': [
          {
            'key': 'comm_products',
            'label': '按产品线拆解',
            'badge': '3条',
            'items': [
              {
                'title': '会员套餐订阅',
                'value': '+2.34万',
                'status': '盈利',
                'statusTone': 'teal',
                'department': '通信板块',
                'owner': '徐峥 / 陈晨',
                'sourceLabel': '灯塔产品线快照',
                'facts': [{'label': '已同步天数', 'value': '5 天'}],
              },
              {
                'title': '运营商点播（积分）',
                'value': '+2.22万',
                'status': '盈利',
                'statusTone': 'teal',
                'department': '通信板块',
                'owner': '徐峥',
                'sourceLabel': '灯塔产品线快照',
                'facts': [{'label': '已同步天数', 'value': '5 天'}],
              },
              {
                'title': '满减券（交易）',
                'value': '-3.96万',
                'status': '负毛利',
                'statusTone': 'red',
                'department': '通信板块',
                'owner': '石淼',
                'sourceLabel': '灯塔产品线快照',
                'facts': [
                  {'label': '已同步天数', 'value': '5 天'},
                  {'label': '待跟进', 'value': '核查结算模式切换进度'},
                ],
              },
            ],
          },
        ],
      },
      '提案进展': {
        'title': '通信板块 · 提案进展',
        'subtitle': '本周通过/完成 4 笔（销售年化 854 万 · 运营商授信 1,000 万）',
        'sourceLabel': '提案审批与合同归集（通信板块）',
        'summaryKpis': [
          {'label': '本周完成提案', 'value': '4 笔', 'note': '销售2 / 授信1 / 其他1', 'tone': 'teal'},
          {'label': '销售年化规模', 'value': '854万', 'note': '出行654万 · 会员200万', 'tone': 'purple'},
          {'label': '运营商实际授信', 'value': '1,000万', 'note': '1 笔已通过', 'tone': 'blue'},
        ],
        'groups': [
          {
            'key': 'sales',
            'label': '本板块已完成销售提案',
            'badge': '2',
            'items': [
              {
                'title': '公共出行',
                'value': '654万/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '通信板块',
                'owner': '石淼 / 徐峥',
                'sourceLabel': '提案归集',
                'facts': [{'label': '完成笔数', 'value': '1 笔'}],
              },
              {
                'title': '会员套餐订阅',
                'value': '200万/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '通信板块',
                'owner': '徐峥 / 陈晨',
                'sourceLabel': '提案归集',
                'facts': [{'label': '完成笔数', 'value': '1 笔'}],
              },
            ],
          },
        ],
      },
      '会议纪要': {
        'title': '通信板块 · 会议纪要',
        'subtitle': '本周录入 10 场 · 已生成 7 份',
        'sourceLabel': '会议纪要台账（通信板块）',
        'metrics': [
          {'label': '通信板块', 'currentValue': '10 场', 'previousValue': '7 份', 'deltaLabel': '13人'},
        ],
      },
      '知识库（非会议纪要）': {
        'title': '通信板块 · 知识库沉淀',
        'subtitle': '本周新增 12 篇卫健委与家医智管通方案文档',
        'sourceLabel': '知识库文档台账（通信板块）',
        'groups': [
          {
            'key': 'comm_kb',
            'label': '本周沉淀文档',
            'badge': '12',
            'items': [
              {
                'title': '卫生健康治理结构优化科研专项建议（意义·必要性·可行性）',
                'status': '方案',
                'statusTone': 'purple',
                'owner': '陈晨',
                'sourceLabel': '知识库文档#2889',
                'facts': [{'label': '上传日期', 'value': '2026-12-12'}],
              },
              {
                'title': '卫健委（科研所）家医智管通项目利润点分析',
                'status': '商业分析',
                'statusTone': 'gold',
                'owner': '丁涛',
                'sourceLabel': '知识库文档#2863',
                'facts': [{'label': '上传日期', 'value': '2026-12-09'}],
              },
              {
                'title': '家医智管通系统科技成果转化实施方案',
                'status': '实施方案',
                'statusTone': 'teal',
                'owner': '丁涛',
                'sourceLabel': '知识库文档#2861',
                'facts': [{'label': '上传日期', 'value': '2026-12-09'}],
              },
            ],
          },
        ],
      },
      '消息履约': {
        'title': '通信板块 · 消息履约明细',
        'subtitle': '本板块待回复 2 条 · 触发短信催办 2 次',
        'sourceLabel': '消息回复履约台账（通信板块）',
        'groups': [
          {
            'key': 'comm_reply',
            'label': '本板块待回',
            'badge': '2条',
            'items': [
              {
                'title': '石淼',
                'value': '待回 2',
                'status': '待回复',
                'statusTone': 'gold',
                'owner': '石淼',
                'department': '通信板块',
                'sourceLabel': '消息履约明细',
                'facts': [
                  {'label': '必回总数', 'value': '2 条'},
                  {'label': '待回复', 'value': '2 条'},
                  {'label': '短信催办', 'value': '2 次'},
                ],
              },
            ],
          },
        ],
      },
    },
    'planComparison': {
      'sourceLabel': '通信板块双周周报比对（11.29–12.05 下周计划 vs 12.06–12.12 实际）',
      'previousPeriodLabel': '11月29日–12月5日',
      'currentPeriodLabel': '12月6日–12月12日',
      'items': [
        {
          'department': '通信板块',
          'author': '徐峥',
          'previousReportId': 5,
          'previousPlanQuote': '3、启动分省会员套餐订阅产品的推广。',
          'status': 'achieved',
          'currentReportId': 27,
          'currentEvidenceQuote': '宁夏加油会员、贵州出行会员本周已启动推广，完成1000+用户新增。',
          'comparisonReason': '宁夏与贵州分省会员套餐已如期启动推广并产生 1,000+ 新增用户。',
        },
        {
          'department': '通信板块',
          'author': '陈晨',
          'previousReportId': 6,
          'previousPlanQuote': '继续沟通山西移动愿意做CPA模式的电渠资源。',
          'status': 'achieved',
          'currentReportId': 4,
          'currentEvidenceQuote': '山西移动平安好车主投流渠道已确认，cpa模式投流价格21元。渠道已经报给移动，目前等待省公司魏总签字。',
          'comparisonReason': 'CPA 投流渠道及 21 元单价已确认并上报省公司签批。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '4.出行业务结构调整',
          'status': 'achieved',
          'currentReportId': 28,
          'currentEvidenceQuote': '权益金结算溢价模式完成沟通，定为107%核销结算…新增2b产品线规划完成沟通，准备企业车服方案。',
          'comparisonReason': '107% 结算溢价模式与 2B 企业车服规划均已完成沟通定调。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '1.金科保理业务完成提款。',
          'status': 'in_progress',
          'currentReportId': 28,
          'currentEvidenceQuote': '完成大新银行保理；加快推进深圳星和保理，目标月内完成放款500万元。',
          'comparisonReason': '大新银行保理已完成，但深圳星和 500 万放款仍在推进。',
        },
        {
          'department': '通信板块',
          'author': '徐峥',
          'previousReportId': 5,
          'previousPlanQuote': '2、完成金科爱购积分商城华润万家数字卡券商品的技术对接及产品配置；完成实物商品的入驻初审。',
          'status': 'in_progress',
          'currentReportId': 27,
          'currentEvidenceQuote': '虚拟卡券类-本周华润万家侧已完成开网并提供了正式的uat域名…实物商品申报初审中。',
          'comparisonReason': '华润万家已开网给 UAT 域名，但金科技术直连配置与实物初审尚未完结。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '2.广西，贵州，湖北三省业务恢复。',
          'status': 'delayed',
          'currentReportId': 28,
          'currentEvidenceQuote': '出行会员：贵州推广试推后叫停；广西线下渠道完成沟通，月内恢复；湖北待开始推广。',
          'comparisonReason': '三省均未真正恢复放量。',
        },
        {
          'department': '通信板块',
          'author': '石淼',
          'previousReportId': 8,
          'previousPlanQuote': '3.dict协议签约',
          'status': 'delayed',
          'currentReportId': 28,
          'currentEvidenceQuote': '四期：协议下周返回我司用印。',
          'comparisonReason': '仍停留在等待协议返回用印阶段。',
        },
        {
          'department': '通信板块',
          'author': '徐峥',
          'previousReportId': 5,
          'previousPlanQuote': '1、新增提报提案：运营商点播（积分）-爱购积分商城华润万家项目提案、中石化-银联云闪券项目提案。',
          'status': 'delayed',
          'currentReportId': 27,
          'currentEvidenceQuote': '按积分商城规则提报华润项目子提案（下周计划仍列华润提案）；中石化-银联云闪券提案本周未提及。',
          'comparisonReason': '华润万家提案延续至下周，中石化提案无进展记录。',
        },
      ],
    },
    'departmentAnalysis': {
      'sourceLabel': '通信板块本周填报周报（12.06 至 12.12）',
      'submittedCount': 3,
      'expectedCount': 3,
      'submittedDepartments': ['石淼', '徐峥', '陈晨'],
      'highlights': [
        {
          'summary': '宁夏加油会员、贵州出行会员启动推广完成 1,000+ 新增；确认越宸能源承接石油数字商品三方签约',
          'department': '通信板块',
          'author': '徐峥',
          'reportId': 27,
          'quote': '宁夏加油会员、贵州出行会员本周已启动推广，完成1000+用户新增；我司确认主体为“越宸能源”承接三方协议签约。',
        },
        {
          'summary': '山西移动平安好车主 CPA 21 元投流渠道确认并上报；卫健委平台基础能力底座明确',
          'department': '通信板块',
          'author': '陈晨',
          'reportId': 4,
          'quote': '山西移动平安好车主投流渠道已确认，cpa模式投流价格21元；卫健委明确央行支付通道、可信数字身份与区块链存证底座。',
        },
      ],
      'risks': [
        {
          'summary': '金科出行金模式切换缓慢，贵州出行会员试推后叫停',
          'department': '通信板块',
          'author': '石淼',
          'reportId': 28,
          'quote': '出行金模式切换缓慢，与金科侧领导沟通，安排专人跟进，按照1月内必须完成推进；贵州推广试推后叫停。',
          'urgency': 'high',
        },
        {
          'summary': '联通政企部商户保走保司路径行不通，改为权益引入重新发起流程',
          'department': '通信板块',
          'author': '陈晨',
          'reportId': 4,
          'quote': '政企部的商户保引入流程走保司路径行不通，还是需要走权益引入模式，政企部正在重新发起权益引入流程。',
        },
      ],
      'coordinations': [
        {
          'summary': '抖音-保险产险总部仅同意少儿百万医与慢病，需产险及壹钱包领导介入协调产品调整',
          'department': '通信板块',
          'author': '徐峥',
          'reportId': 27,
          'quote': '产险总部只同意少儿百万医和慢病，与加油场景基本不关联，已反馈产险及壹钱包领导看是否可介入调整。',
          'urgency': 'high',
        },
      ],
      'rawReports': [
        {
          'reportId': 27,
          'department': '通信板块',
          'author': '徐峥',
          'submittedAt': '2026-12-13',
          'summary': '整体提案20个（完成17、审核3）；华润万家虚拟卡券开网给UAT域名，实物初审中；宁夏加油/贵州出行会员完成1000+新增。',
          'nextPlan': '提报华润万家提案、完成技术对接配置、分省会员提量、优化抖音-保险产品。',
        },
        {
          'reportId': 28,
          'department': '通信板块',
          'author': '石淼',
          'submittedAt': '2026-12-13',
          'summary': 'DICT四期协议下周返回用印；权益金定为107%核销结算；完成大新银行保理，推进深圳星和500万放款；贵州试推叫停、广西月内恢复。',
          'risks': '出行金模式切换缓慢，按照1月内必须完成推进。',
          'nextPlan': '四期签约与保理放款、金陵通/潇湘卡切换、高德/高铁/商旅资源引入。',
        },
        {
          'reportId': 4,
          'department': '通信板块',
          'author': '陈晨',
          'submittedAt': '2026-12-12',
          'summary': '联通商户保改走权益引入；卫健委明确央行支付通道与数字身份底座；山西移动CPA 21元渠道待省公司签字；北京中抚合同预计18日前签订。',
          'nextPlan': '跟进联通权益上会、卫健委底层接口对接、拜访广东联通。',
        },
      ],
    },
    'departmentRows': [
      {
        'department': '石淼',
        'leaderNames': '通信板块 · 数字化解决方案架构师',
        'subDepartments': ['金科出行 / 保理 / DICT'],
        'isBusiness': true,
        'proposalDone': '7 累计',
        'costApproved': '-',
        'minutesCount': '-',
        'travelAmount': '-',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '已交',
        'planRateLabel': '1/4',
      },
      {
        'department': '徐峥',
        'leaderNames': '通信板块 · 数字化解决方案高级专家',
        'subDepartments': ['积分商城 / 会员订阅 / 抖音保险'],
        'isBusiness': true,
        'proposalDone': '17 累计',
        'costApproved': '-',
        'minutesCount': '-',
        'travelAmount': '-',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '已交',
        'planRateLabel': '1/3',
      },
      {
        'department': '陈晨',
        'leaderNames': '通信板块 · 数字化解决方案高级专家',
        'subDepartments': ['联通保险 / 卫健委 / 权益渠道'],
        'isBusiness': true,
        'proposalDone': '-',
        'costApproved': '-',
        'minutesCount': '-',
        'travelAmount': '-',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '已交',
        'planRateLabel': '1/3',
      },
    ],
  },
};

// ═══════════════════════════════════════════════════════════════════════════
// 3. 业务负责人视角 B：能源板块（王一凡 / 钟昕）
//    - 聚焦能源板块大额现金券提案（12.18亿/年）、名下卡单 #410、150.20万项目成本、本板块消息履约下沉明细
// ═══════════════════════════════════════════════════════════════════════════

const _energyLeaderMarkdown = '''
# 能源板块周报
2026.12.07 – 12.13 · 业务操盘视图

## 实际经营
- 利润 **93.77 万元** · 本板块 5 条产品线归集（已覆盖 5 个统计日）

| 能源板块产品线 | 本周利润 |
| --- | ---: |
| 中石油特惠现金券（交易） | 58.89 万元 |
| 中石化普惠现金券（交易） | 26.33 万元 |
| 中石油普惠现金券（交易） | 6.29 万元 |
| 民营加油（交易） | 2.20 万元 |
| 石油科技服务 | 0.06 万元 |

数据来源：灯塔 · 经营账本（能源板块产品线归集）

## 提案进展
通过／完成 **4 笔**（含销售提案 3 笔、能源资金提案 1 笔）

**销售提案 · 本板块完成 3 笔**

预计年化总规模 **121830.00 万元** · 覆盖 3／3 笔
- 中石油普惠现金券（交易） 1 笔 · **78630.00 万元**
- 中石油特惠现金券（交易） 2 笔 · **43200.00 万元**

**待复核节点** · 超时提案 1 笔
- 市场板块复核 1 笔（浙江产险渠道业务提案）

数据来源：提案审批与时效监控（能源板块）

## 成本审批
本板块获批 **150.20 万元**（项目成本 2 笔 · 差旅已入库 1.00 万元）

数据来源：审批 · 成本归集（能源板块）

## 会议纪要
录入 **4 场**　已生成 **3 份**

数据来源：会议纪要台账（能源板块）

## 消息履约
本板块待回复 **5 条**（触发短信催办 5 次 · 下沉至本板块成员）

数据来源：消息回复履约台账（能源板块）
''';

const _energyLeaderPayload = <String, dynamic>{
  'executiveReport': {
    'periodLabel': '2026.12.07 – 12.13 · 业务操盘视图',
    'viewScope': 'leader',
    'scopeBadge': '业务负责人版 · 能源板块',
    'overviewTableTitle': '本板块概况',
    'sections': {
      '实际经营': {
        'title': '实际经营（能源板块）',
        'subtitle': '本板块 5 条产品线合计利润 93.77 万元（不含通信与其他板块）',
        'sourceLabel': '灯塔 · 经营账本（能源板块产品线 · 12.07 至 12.13）',
        'formulaNote': '仅汇总能源板块归属的中石油特惠/普惠、中石化普惠、民营加油、石油科技服务 5 条产品线真实日度快照利润。',
        'summaryKpis': [
          {'label': '本板块合计利润', 'value': '93.77万', 'note': '5 条产品线归集', 'tone': 'teal'},
          {'label': '中石油特惠', 'value': '58.89万', 'note': '占比 62.8%', 'tone': 'purple'},
          {'label': '中石化普惠', 'value': '26.33万', 'note': '占比 28.1%', 'tone': 'blue'},
        ],
        'groups': [
          {
            'key': 'energy_products',
            'label': '按产品线拆解',
            'badge': '5条',
            'items': [
              {
                'title': '中石油特惠现金券（交易）',
                'value': '+58.89万',
                'status': '占比 62.8%',
                'statusTone': 'purple',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '灯塔产品线快照',
                'facts': [{'label': '已同步天数', 'value': '5 天'}],
              },
              {
                'title': '中石化普惠现金券（交易）',
                'value': '+26.33万',
                'status': '占比 28.1%',
                'statusTone': 'blue',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '灯塔产品线快照',
                'facts': [{'label': '已同步天数', 'value': '5 天'}],
              },
              {
                'title': '中石油普惠现金券（交易）',
                'value': '+6.29万',
                'status': '占比 6.7%',
                'statusTone': 'teal',
                'department': '能源板块',
                'owner': '王一凡 / 钟昕',
                'sourceLabel': '灯塔产品线快照',
                'facts': [{'label': '已同步天数', 'value': '5 天'}],
              },
              {
                'title': '民营加油（交易） / 石油科技服务',
                'value': '+2.26万',
                'status': '占比 2.4%',
                'statusTone': 'teal',
                'department': '能源板块',
                'sourceLabel': '灯塔产品线快照',
                'facts': [
                  {'label': '民营加油', 'value': '+2.20万'},
                  {'label': '石油科技服务', 'value': '+0.06万'},
                ],
              },
            ],
          },
        ],
      },
      '提案进展': {
        'title': '能源板块 · 提案进展与待办',
        'subtitle': '本周完成 3 笔中石油现金券销售提案（年化 12.18 亿）· 1 笔市场复核超时',
        'sourceLabel': '提案审批与时效监控（能源板块）',
        'summaryKpis': [
          {'label': '本周销售年化', 'value': '12.18亿', 'note': '3 笔全部覆盖', 'tone': 'purple'},
          {'label': '名下待复核超时', 'value': '1 笔', 'note': '提案#410 · 66.3h', 'tone': 'red'},
          {'label': '资金释放/融资', 'value': '384万', 'note': '平安D+1 · 杭金投3000万毕', 'tone': 'teal'},
        ],
        'groups': [
          {
            'key': 'overdue',
            'label': '名下超时待复核',
            'badge': '1',
            'items': [
              {
                'title': '浙江产险渠道业务提案',
                'status': '超时66h',
                'statusTone': 'red',
                'owner': '王一凡',
                'department': '能源板块',
                'sourceLabel': '提案#410',
                'proposalId': 410,
                'facts': [
                  {'label': '卡单环节', 'value': '市场板块复核'},
                  {'label': '已耗时', 'value': '66.3 小时'},
                  {'label': '已催办', 'value': '11 次'},
                ],
              },
            ],
          },
          {
            'key': 'sales',
            'label': '本板块已完成销售提案',
            'badge': '3',
            'items': [
              {
                'title': '中石油普惠现金券（交易）',
                'value': '7.86亿/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '能源板块',
                'sourceLabel': '提案归集',
                'facts': [{'label': '完成笔数', 'value': '1 笔'}],
              },
              {
                'title': '中石油特惠现金券（交易）',
                'value': '4.32亿/年',
                'status': '已完成',
                'statusTone': 'teal',
                'department': '能源板块',
                'sourceLabel': '提案归集',
                'facts': [{'label': '完成笔数', 'value': '2 笔'}],
              },
            ],
          },
        ],
      },
      '会议纪要': {
        'title': '能源板块 · 会议纪要',
        'subtitle': '本周录入 4 场 · 已生成 3 份',
        'sourceLabel': '会议纪要台账（能源板块）',
        'metrics': [
          {'label': '能源板块', 'currentValue': '4 场', 'previousValue': '3 份', 'deltaLabel': '10人'},
        ],
      },
      '消息履约': {
        'title': '能源板块 · 消息履约明细',
        'subtitle': '负责人视角可查看本板块具体成员待回复情况，便于内部督办',
        'sourceLabel': '消息回复履约台账（能源板块）',
        'groups': [
          {
            'key': 'energy_reply',
            'label': '本板块待回成员',
            'badge': '5条',
            'items': [
              {
                'title': '徐朝',
                'value': '待回 5',
                'status': '0%回复',
                'statusTone': 'red',
                'owner': '徐朝',
                'department': '能源板块',
                'sourceLabel': '消息履约明细',
                'facts': [
                  {'label': '必回总数', 'value': '5 条'},
                  {'label': '待回复', 'value': '5 条'},
                  {'label': '短信催办', 'value': '5 次'},
                ],
              },
            ],
          },
        ],
      },
    },
    'departmentAnalysis': {
      'sourceLabel': '能源板块本周填报周报（12.06 至 12.12）',
      'submittedCount': 1,
      'expectedCount': 2,
      'submittedDepartments': ['王一凡'],
      'highlights': [
        {
          'summary': '平安 3 主体切换 D+1 回款释放 384 万；杭金投累计出款 3,000 万完毕；中山地推升至 1,217 笔',
          'department': '能源板块',
          'author': '王一凡',
          'reportId': 38,
          'quote': '本周完成3个主体石油业务D+1回款切换释放384万；杭金投累计已出款3000万；中山地推上周917本周1217笔。',
        },
        {
          'summary': '云南（规模1,300万）与四川（规模4,000万）切回在即；石化沟通 5-11 月历史开票预计 7.47 亿',
          'department': '能源板块',
          'author': '王一凡',
          'reportId': 38,
          'quote': '云南完成制券链路确认利润率0.55%规模1300万；四川协议已用印利润率1.1%规模4000万；石化5-11月预计开票7.47亿。',
        },
      ],
      'risks': [
        {
          'summary': '提案#410（浙江产险渠道业务提案）在市场板块复核已超时 66.3 小时，需尽快处理',
          'department': '能源板块',
          'author': '提案时效监控',
          'quote': '提案#410 停留在市场板块复核节点 66.3 小时，已催办 11 次。',
          'urgency': 'high',
        },
      ],
      'coordinations': [
        {
          'summary': '协同产研（刘帆）下周完成易推宝小程序提测上线，协同运营推进云南/四川切换上线',
          'department': '跨部门协同',
          'author': '王一凡',
          'reportId': 38,
          'quote': '下周完成易推宝小程序提测上线交付；云南/四川打款切换上线；中金同盛 5,000 万融资上会与深圳工行 300 万面签放款。',
        },
      ],
      'rawReports': [
        {
          'reportId': 38,
          'department': '能源板块',
          'author': '王一凡',
          'submittedAt': '2026-12-13',
          'summary': '1. 中山易推宝地推上周917本周1217笔（日均破170笔）；广东确认10%特惠活动；河南确认差异33万。\n2. 云南/四川切回在即；平安3主体切换D+1释放384万。\n3. 石化5-11月历史开票预计7.47亿；补充协议二已用印。\n4. 杭金投3000万出款完毕；中金同盛目标5000万下周上会；深圳工行300万预计下周五放款。',
          'nextPlan': '易推宝小程序提测上线；云南/四川打款上线；浙江拜访石油；中金同盛上会与深圳工行面签放款。',
        },
      ],
    },
    'departmentRows': [
      {
        'department': '能源板块',
        'leaderNames': '王一凡、钟昕',
        'subDepartments': ['数字化解决方案中心 · 能源板块（10人）'],
        'isBusiness': true,
        'proposalDone': '4 笔',
        'costApproved': '150.20万',
        'minutesCount': '3 份',
        'travelAmount': '1.00万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '已交',
        'planRateLabel': '-',
      },
    ],
  },
};

// ═══════════════════════════════════════════════════════════════════════════
// 4. 负责人视角示例 C：科技研发中心（李凡伊 / 朱子姝 / 刘帆）
//    - 不展示全公司利润、资金池与他部门数据
//    - 下沉至本部门 3 个子组与一线研发人员明细，方便开研发周例会
// ═══════════════════════════════════════════════════════════════════════════

const _rdLeaderMarkdown = '''
# 科技研发中心周报
2026.12.07 – 12.13 · 部门操盘视图

## 会议纪要
录入 **47 场**　已生成 **42 份**（出行组 25 场 · 能源组 12 场 · AI研发 10 场）

数据来源：会议纪要台账（本部门）

## 知识库（非会议纪要）
本周新增 **2 篇** 技术规范沉淀（GP-卡规范、和包出行能力外放文档）

数据来源：知识库文档台账（本部门）
''';

const _rdLeaderPayload = <String, dynamic>{
  'executiveReport': {
    'periodLabel': '2026.12.07 – 12.13 · 部门操盘视图',
    'viewScope': 'leader',
    'scopeBadge': '负责人版 · 科技研发中心',
    'overviewTableTitle': '本部门子组一览',
    'sections': {
      '会议纪要': {
        'title': '会议纪要（科技研发中心）',
        'subtitle': '本周录入 47 场 · 已生成 42 份',
        'sourceLabel': '会议纪要台账（本部门）',
        'metrics': [
          {'label': '出行组', 'currentValue': '25 场', 'previousValue': '24 份', 'deltaLabel': '18人'},
          {'label': '能源组', 'currentValue': '12 场', 'previousValue': '9 份', 'deltaLabel': '6人'},
          {'label': 'AI研发', 'currentValue': '10 场', 'previousValue': '9 份', 'deltaLabel': '9人'},
        ],
      },
      '知识库（非会议纪要）': {
        'title': '知识库（本部门技术沉淀）',
        'subtitle': '本周新增 2 篇技术规范文档',
        'sourceLabel': '知识库文档台账（本部门）',
        'groups': [
          {
            'key': 'rd_kb',
            'label': '本周新增',
            'badge': '2',
            'items': [
              {
                'title': 'GP-卡规范V2.1.1中文',
                'status': '技术规范',
                'statusTone': 'blue',
                'owner': '孙伟',
                'sourceLabel': '知识库文档#2884',
                'facts': [{'label': '上传日期', 'value': '2026-12-11'}],
              },
              {
                'title': '和包出行&BIP能力外放文档0428',
                'status': '技术规范',
                'statusTone': 'blue',
                'owner': '孙伟',
                'sourceLabel': '知识库文档#2883',
                'facts': [{'label': '上传日期', 'value': '2026-12-11'}],
              },
            ],
          },
        ],
      },
      '逾期任务': {
        'title': '本部门逾期主任务',
        'subtitle': '科技研发中心当前逾期主任务 9 项（AI研发 4 · 出行组 4 · 能源组 1）',
        'sourceLabel': '千机主任务台账（科技研发中心）',
        'summaryKpis': [
          {'label': '本周完成主任务', 'value': '46 项', 'note': 'AI23 / 出行19 / 能源4', 'tone': 'teal'},
          {'label': '当前逾期主任务', 'value': '9 项', 'note': '需逐项清理关闭', 'tone': 'red'},
        ],
        'groups': [
          {
            'key': 'rd_overdue',
            'label': '本部门逾期明细',
            'badge': '9',
            'items': [
              {
                'title': '建设人员真实动态AI评价',
                'status': '严重逾期',
                'statusTone': 'red',
                'department': 'AI研发',
                'sourceLabel': '主任务#254',
                'taskId': 254,
                'facts': [
                  {'label': '原定截止', 'value': '2026-09-30'},
                  {'label': '当前进度', 'value': '0%'},
                ],
              },
              {
                'title': 'AI豆充值测试支撑',
                'status': '逾期',
                'statusTone': 'red',
                'department': '出行组',
                'sourceLabel': '主任务#382',
                'taskId': 382,
                'facts': [
                  {'label': '原定截止', 'value': '2026-10-10'},
                  {'label': '当前进度', 'value': '0%'},
                ],
              },
              {
                'title': '关于资管与业务相关配置的优化方案',
                'status': '逾期',
                'statusTone': 'red',
                'department': 'AI研发',
                'sourceLabel': '主任务#666',
                'taskId': 666,
                'facts': [
                  {'label': '原定截止', 'value': '2026-10-16'},
                  {'label': '当前进度', 'value': '0%'},
                ],
              },
              {
                'title': '车生活对接特来电',
                'status': '临近收尾',
                'statusTone': 'gold',
                'department': '出行组',
                'sourceLabel': '主任务#421',
                'taskId': 421,
                'facts': [
                  {'label': '原定截止', 'value': '2026-10-30'},
                  {'label': '当前进度', 'value': '98%'},
                ],
              },
            ],
          },
        ],
      },
    },
    'departmentAnalysis': {
      'sourceLabel': '科技研发中心成员周报（下沉至下属明细 · 12.06 至 12.12）',
      'submittedCount': 6,
      'expectedCount': 6,
      'submittedDepartments': ['AI研发(3)', '能源组(3)'],
      'highlights': [
        {
          'summary': '通用应收自动对账引擎落地平安渠道，清理 654 万混收错账',
          'department': 'AI研发',
          'author': '李凡伊',
          'reportId': 30,
          'quote': '查清平安返费与优惠买单 20 笔共 654 万元混收流水并配合财务完成拆分核销，已消除 582.91 万元账面偏差。',
        },
        {
          'summary': '资管工作台连发 0.0.2/0.0.3 两版，落地「大白话取数」与自定义页面',
          'department': 'AI研发',
          'author': '张承宇',
          'reportId': 13,
          'quote': '把工作台接到公司现有结算后台，打通登录、智能问答和数据查询，落地用大白话查流水自动出图。',
        },
        {
          'summary': '易推宝完成 Go→Java 迁移，打通拉卡拉聚合主扫 5 条支付链路',
          'department': '能源组',
          'author': '刘帆 / 陶俊清',
          'reportId': 19,
          'quote': '支付通道切换为拉卡拉聚合主扫，下单、付款、查单、关单、退款五条链路全部打通。',
        },
      ],
      'risks': [
        {
          'summary': '应收应付入出账逻辑优化阻塞；盛付通 17.8 万进账待核查',
          'department': 'AI研发',
          'author': '赵勇正 / 李凡伊',
          'reportId': 16,
          'quote': '阻塞：未进行入账出账逻辑优化；盛付通 2 月 12 日、13 日两笔合计约 17.8 万元进账仍需核查是否漏导。',
          'urgency': 'high',
        },
      ],
      'coordinations': [
        {
          'summary': '配合财务与运营推进平安自动对账存量切换、易推宝下周提测上线',
          'department': '跨部门协同',
          'author': '李凡伊 / 刘帆',
          'reportId': 30,
          'quote': '平安应收自动对账与能源经营总资产新封板规则需配合财务完成存量数据切换与最终复核。',
        },
      ],
      'rawReports': [
        {
          'reportId': 30,
          'department': 'AI研发',
          'author': '李凡伊',
          'submittedAt': '2026-12-13',
          'summary': '通用应收自动对账引擎落地平安渠道；能源经营总资产统一 14 项核心财务指标口径；清理 654 万混收错账。',
          'nextPlan': '跟进存量数据切换与复核；推进贵州出行会员对接收尾与客诉管理模块开发。',
        },
        {
          'reportId': 13,
          'department': 'AI研发',
          'author': '张承宇',
          'submittedAt': '2026-12-12',
          'summary': '资管工作台连发 0.0.2/0.0.3 两版；落地大白话查流水/取数与自定义页面能力。',
          'nextPlan': '打磨自然语言取数准确率与图表效果；验证应用内更新与 Windows 免登。',
        },
        {
          'reportId': 16,
          'department': 'AI研发',
          'author': '赵勇正',
          'submittedAt': '2026-12-12',
          'summary': '完成民营账单冲抵规则调整、资金计划页面重构；修复石油余额汇总表期初余额问题。',
          'risks': '阻塞：未进行入账出账逻辑优化',
          'nextPlan': '梳理石油账期逻辑；优化应收应付入出账逻辑与千万级数据表。',
        },
        {
          'reportId': 19,
          'department': '能源组',
          'author': '刘帆',
          'submittedAt': '2026-12-12',
          'summary': '易推宝 Go→Java 迁移与两轮闭环改造；推进中石油 3.0 与多渠道；AI 营销平台新增策略巡检。',
          'nextPlan': '易推宝小程序提测上线交付；多渠道一期交付；整理银联云闪券与平安四方支付需求。',
        },
      ],
    },
    'departmentRows': [
      {
        'department': 'AI研发',
        'leaderNames': '李凡伊、朱子姝',
        'subDepartments': ['AI研发（9人）'],
        'missingSubDepartments': ['朱子姝（本周未交周报）'],
        'isBusiness': false,
        'taskDone': '23',
        'taskOverdueCount': 4,
        'taskDetailNote': '主任务完成23 · 逾期4',
        'costApproved': '0.15万',
        'minutesCount': '9 份',
        'travelAmount': '0万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '3份',
        'planRateLabel': '-',
      },
      {
        'department': '产业研发 · 能源组',
        'leaderNames': '刘帆',
        'subDepartments': ['能源组（6人）'],
        'isBusiness': false,
        'taskDone': '4',
        'taskOverdueCount': 1,
        'taskDetailNote': '主任务完成4 · 推进2 · 逾期1',
        'costApproved': '0万',
        'minutesCount': '9 份',
        'travelAmount': '0万',
        'weeklyReportSubmitted': true,
        'weeklyReportStatusLabel': '3份',
        'planRateLabel': '-',
      },
      {
        'department': '产业研发 · 出行组',
        'leaderNames': '待指定归口',
        'subDepartments': ['出行组（18人）'],
        'missingSubDepartments': ['全组 18 人本周 0 份周报'],
        'isBusiness': false,
        'taskDone': '19',
        'taskOverdueCount': 4,
        'taskDetailNote': '主任务完成19 · 推进2 · 逾期4',
        'costApproved': '0万',
        'minutesCount': '24 份',
        'travelAmount': '0.07万',
        'weeklyReportSubmitted': false,
        'weeklyReportStatusLabel': '未交',
        'planRateLabel': '-',
      },
    ],
  },
};

// ═══════════════════════════════════════════════════════════════════════════
// 3. 负责人视角示例 B：财务与资金（邓艳丽）
//    - 看到灯塔资管、成本审批、卡在自己名下的 6 笔超时提案
//    - 下沉至本部门下属消息履约明细（陈彩风 / 冯静 / 刘雨滴）
// ═══════════════════════════════════════════════════════════════════════════

const _financeLeaderMarkdown = '''
# 财务与资金周报
2026.12.07 – 12.13 · 部门操盘视图

## 灯塔资管
资金流水已覆盖 **5／7 天**，待更新：2026-12-12、2026-12-13。

渠道应收 **10375.36 万元**，其中逾期 **2888.14 万元／3159 张**（截至 2026-12-14）

数据来源：灯塔 · 资管 · 资金流水、未结往来、资金计划

## 提案进展
**待复核节点** · 超时提案 6 笔
- 财务整板块复核 5 笔
- 合同与财务逐条复核 1 笔

数据来源：提案时效监控（本人待办）

## 成本审批
通过 **45 笔**　归集获批金额 **166.67 万元**

| 类别 | 笔数 | 金额 |
| --- | ---: | ---: |
| 项目成本 | 2 | 150.20 万元 |
| 业务成本 | 30 | 0.26 万元 |
| 税务成本 | 4 | 0.00 万元 |
| 经营成本 | 9 | 16.21 万元 |

数据来源：审批 · 成本归集

## 消息履约
本部门重点待回复 **8 条**　触发短信催办 **11 次**（下沉至本部门成员）

数据来源：消息回复履约台账（本部门）
''';

const _financeLeaderPayload = <String, dynamic>{
  'executiveReport': {
    'periodLabel': '2026.12.07 – 12.13 · 部门操盘视图',
    'viewScope': 'leader',
    'scopeBadge': '负责人版 · 财务与资金',
    'overviewTableTitle': '本部门团队一览',
    'sections': {
      '提案进展': {
        'title': '本人名下超时待复核提案',
        'subtitle': '当前共有 6 笔提案停留在邓艳丽复核节点，最久已超 183 小时',
        'sourceLabel': '提案时效监控（本人待办）',
        'summaryKpis': [
          {'label': '名下超时提案', 'value': '6 笔', 'note': '需优先清理', 'tone': 'red'},
          {'label': '最久卡单', 'value': '183.0h', 'note': '积分兑换提案', 'tone': 'gold'},
        ],
        'groups': [
          {
            'key': 'overdue',
            'label': '待我复核',
            'badge': '6',
            'items': [
              {
                'title': '积分兑换业务提案',
                'status': '超时183h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'sourceLabel': '提案#347',
                'proposalId': 347,
                'facts': [
                  {'label': '节点', 'value': '财务整板块复核'},
                  {'label': '已催办', 'value': '36 次'},
                ],
              },
              {
                'title': '平安-返费业务提案',
                'status': '超时171h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'sourceLabel': '提案#401',
                'proposalId': 401,
                'facts': [
                  {'label': '节点', 'value': '财务整板块复核'},
                  {'label': '已催办', 'value': '36 次'},
                ],
              },
              {
                'title': '中石油板块-平安特惠营销活动提案（宁夏）',
                'status': '超时130h',
                'statusTone': 'red',
                'owner': '邓艳丽',
                'sourceLabel': '提案#209',
                'proposalId': 209,
                'facts': [
                  {'label': '节点', 'value': '合同复核 / 财务逐条'},
                  {'label': '已催办', 'value': '21 次'},
                ],
              },
            ],
          },
        ],
      },
      '消息履约': {
        'title': '本部门消息履约明细（财务数据中心）',
        'subtitle': '负责人视角可查看本部门具体成员待回复情况，便于内部跟进',
        'sourceLabel': '消息回复履约台账（本部门）',
        'groups': [
          {
            'key': 'fin_reply',
            'label': '本部门待回成员',
            'badge': '8条',
            'items': [
              {
                'title': '陈彩风',
                'value': '待回 4',
                'status': '催办5次',
                'statusTone': 'red',
                'owner': '陈彩风',
                'department': '财务数据中心',
                'sourceLabel': '消息履约明细',
                'facts': [
                  {'label': '必回总数', 'value': '11 条'},
                  {'label': '待回复', 'value': '4 条'},
                  {'label': '短信催办', 'value': '5 次'},
                ],
              },
              {
                'title': '冯静',
                'value': '待回 2',
                'status': '催办4次',
                'statusTone': 'gold',
                'owner': '冯静',
                'department': '财务数据中心',
                'sourceLabel': '消息履约明细',
                'facts': [
                  {'label': '必回总数', 'value': '8 条'},
                  {'label': '待回复', 'value': '2 条'},
                  {'label': '短信催办', 'value': '4 次'},
                ],
              },
              {
                'title': '刘雨滴',
                'value': '待回 2',
                'status': '待回复',
                'statusTone': 'gold',
                'owner': '刘雨滴',
                'department': '财务数据中心',
                'sourceLabel': '消息履约明细',
                'facts': [
                  {'label': '必回总数', 'value': '3 条'},
                  {'label': '待回复', 'value': '2 条'},
                  {'label': '短信催办', 'value': '2 次'},
                ],
              },
            ],
          },
        ],
      },
    },
    'departmentAnalysis': {
      'sourceLabel': '财务与资金周报提交状态',
      'submittedCount': 0,
      'expectedCount': 1,
      'missingDepartments': ['财务与资金（邓艳丽）'],
      'highlights': [],
      'risks': [
        {
          'summary': '本期尚未提交填报周报，且有 2 天银行资金流水（12-12/13）待补录',
          'department': '财务与资金',
          'author': '系统核验',
          'quote': '请及时补录 12-12/13 资金流水并提交本周填报周报，同时配合研发完成平安自动对账存量切换复核。',
          'urgency': 'high',
        },
      ],
      'coordinations': [
        {
          'summary': '科技研发中心（李凡伊）请求配合完成平安自动对账与能源总资产新封板规则存量复核',
          'department': '科技研发中心',
          'author': '李凡伊',
          'reportId': 30,
          'quote': '平安应收自动对账与能源经营总资产新封板规则还需配合完成存量数据切换与最终复核。',
        },
      ],
      'rawReports': [],
    },
    'departmentRows': [
      {
        'department': '财务数据中心',
        'leaderNames': '邓艳丽',
        'subDepartments': ['财务数据中心（12人）'],
        'isBusiness': false,
        'taskDone': '4',
        'taskOverdueCount': 4,
        'taskDetailNote': '主任务：完成4 · 推进8 · 逾期4',
        'costApproved': '0万',
        'minutesCount': '3 份',
        'travelAmount': '0.28万',
        'weeklyReportSubmitted': false,
        'weeklyReportStatusLabel': '未交',
        'planRateLabel': '-',
      },
      {
        'department': '资金运营部',
        'leaderNames': '邓艳丽（归口）',
        'subDepartments': ['资金运营部（2人）'],
        'isBusiness': false,
        'taskDone': '0',
        'taskOverdueCount': 0,
        'taskDetailNote': '本周无逾期主任务',
        'costApproved': '0万',
        'minutesCount': '0 份',
        'travelAmount': '0万',
        'weeklyReportSubmitted': false,
        'weeklyReportStatusLabel': '未交',
        'planRateLabel': '-',
      },
    ],
  },
};
