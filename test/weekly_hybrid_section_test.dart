import 'package:dunes_app/features/weekly_report/weekly_hybrid_section.dart';
import 'package:dunes_app/features/weekly_report/weekly_report_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    expect(find.text('市场进展'), findsNothing);
    expect(find.text('本期未填报'), findsNothing);
    expect(find.text('查看原文 (0)'), findsNothing);
  });
}
