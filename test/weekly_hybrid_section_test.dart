import 'package:dunes_app/features/weekly_report/dual_tree_weekly_report_card.dart';
import 'package:dunes_app/features/weekly_report/weekly_hybrid_section.dart';
import 'package:dunes_app/features/weekly_report/weekly_report_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('同一项目按四个维度分别展示，协调事项不重复', () {
    final groups = reportAreas(
      WeeklyHybridReportModel.fromJson({
        'projects': [
          {
            'projectName': '能源平台',
            'marketProgress': '客户确认',
            'techProgress': '联调完成',
            'businessResult': '合同已签',
            'risks': '验收延迟',
            'nextStep': '协调排期',
            'coordinations': ['确认日期'],
          },
        ],
        'coordinations': [
          {'projectName': '能源平台', 'content': '确认日期', 'owner': '业务组'},
        ],
      }),
    );
    expect(groups.keys, ReportArea.values);
    expect(groups[ReportArea.market]!.single.body, '客户确认');
    expect(groups[ReportArea.tech]!.single.body, '联调完成');
    expect(groups[ReportArea.results]!.single.body, '合同已签');
    expect(groups[ReportArea.risks]!.first.body, '验收延迟\n下一步：协调排期');
    expect(groups[ReportArea.risks]!.last.body, contains('责任人：业务组'));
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
                      {'projectName': '交付验证', 'techProgress': '主流程验证通过'},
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
    expect(find.text('科技进展'), findsNWidgets(2));
    await tester.tap(find.text('科技进展').last);
    await tester.pumpAndSettle();
    expect(find.text('主流程验证通过'), findsNothing);
    await tester.tap(find.text('科技进展').first);
    await tester.pumpAndSettle();
    expect(find.text('主流程验证通过'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭周报'));
    await tester.pumpAndSettle();
    expect(find.text('查看详情'), findsOneWidget);
  });
}
