import 'package:dunes_app/features/weekly_report/dual_tree_weekly_report_card.dart';
import 'package:dunes_app/features/weekly_report/weekly_hybrid_section.dart';
import 'package:dunes_app/features/weekly_report/weekly_report_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('联合项目只出现一次，按来源部门展示全部维度', () {
    final groups = departmentProjects(
      WeeklyHybridReportModel.fromJson({
        'projects': [
          {
            'projectName': '能源平台',
            'marketProgress': '客户确认',
            'techProgress': '联调完成',
            'businessResult': '合同已签',
            'risks': '验收延期',
            'sources': [
              {'sector': '研发中心'},
              {'sector': '能源组'},
              {'sector': '研发中心'},
            ],
          },
          {'projectName': '待核实', 'nextStep': '核实计划'},
        ],
      }),
    );
    expect(groups.length, 2);
    expect(groups['研发中心 · 能源组']!.single.businessResult, '合同已签');
    expect(groups['其他项目']!.single.projectName, '待核实');
    expect(reportLines('业务侧项目签约。科技侧主流程验证；系统升级至 2.0。'), [
      '业务侧项目签约。',
      '科技侧主流程验证；',
      '系统升级至 2.0。',
    ]);
  });

  testWidgets('周报隐藏空项目、缺失字段和无来源入口', (tester) async {
    final report = WeeklyHybridReportModel.fromJson({
      'projects': [
        {'projectName': '未归类标签一', 'progressPct': 86},
        {'projectName': '功能质量保障', 'techProgress': '回归验证完成'},
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeeklyHybridSection(report: report, readOnly: true),
          ),
        ),
      ),
    );
    expect(find.text('未归类标签一'), findsNothing);
    expect(find.text('回归验证完成'), findsOneWidget);
    expect(find.text('业务进展'), findsNothing);
    expect(find.text('本期未填报'), findsNothing);
    expect(find.text('查看原文 (0)'), findsNothing);
  });

  testWidgets('窄屏 IM 卡片可展开和转发，详情直接显示概览', (tester) async {
    var forwards = 0;
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 245,
              child: DualTreeWeeklyReportShareTile(
                markdown: '### 12/06 至 12/12 · 公司级汇总',
                onForward: () => forwards++,
                payload: const {
                  'hybridSummary': {
                    'period': {
                      'startDate': '2026-12-06',
                      'endDate': '2026-12-12',
                    },
                    'overview': {'summaryText': '交付验证已完成', 'projectCount': 1},
                    'projects': [
                      {
                        'projectName': '交付验证',
                        'techProgress': '主流程验证通过',
                        'marketProgress': '客户验收',
                        'sources': [
                          {'sector': '技术中心', 'text': '测试'},
                        ],
                      },
                    ],
                  },
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('交付验证已完成'), findsOneWidget);
    await tester.tap(find.byTooltip('转发'));
    expect(forwards, 1);
    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    expect(find.text('本周概览'), findsOneWidget);
    expect(find.textContaining('待复核'), findsNothing);
    expect(find.text('AI 结构化融合'), findsNothing);
    // 所有部门默认全收起：项目明细初始不可见
    expect(find.text('交付验证'), findsNothing);
    expect(find.text('主流程验证通过'), findsNothing);
    // 吸顶导航 + 概览胶囊 + 部门卡片头共 3 处「技术中心」
    expect(find.text('技术中心'), findsNWidgets(3));
    // 点击吸顶导航条自动展开部门并显示项目明细
    await tester.tap(find.text('技术中心').first);
    await tester.pumpAndSettle();
    expect(find.text('交付验证'), findsOneWidget);
    expect(find.text('客户验收'), findsOneWidget);
    expect(find.text('科技进展'), findsOneWidget);
    expect(find.text('主流程验证通过'), findsOneWidget);
    // 再次点击部门卡片头可收起
    await tester.tap(find.text('技术中心').last);
    await tester.pumpAndSettle();
    expect(find.text('主流程验证通过'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭周报'));
    await tester.pumpAndSettle();
    expect(find.text('查看详情'), findsOneWidget);
  });
}
