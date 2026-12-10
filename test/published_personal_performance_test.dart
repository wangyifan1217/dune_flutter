import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/hr_performance/hr_performance_service.dart';
import 'package:dunes_app/features/profile/native_work_profile_perf_page.dart';
import 'package:dunes_app/features/profile/work_profile_kpi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const session = AuthSession(
  phone: '13800000000',
  userId: 1,
  token: '',
  apiBase: '',
  roles: [],
);

HrPerformanceRecord record(String stage) => HrPerformanceRecord.fromJson({
  'id': 1,
  'userId': 1,
  'month': '2026-11',
  'stage': stage,
  'snapshot': {
    'name': '员工',
    'total': 90,
    'grade': '良',
    'coefficient': 1,
    'lines': [],
    'workflow': {},
  },
});

void main() {
  testWidgets('published HR result takes priority over business', (
    tester,
  ) async {
    var businessCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: NativeWorkProfilePerfPage(
          session: session,
          onBack: () {},
          showPublishedHr: true,
          now: DateTime(2026, 12, 10),
          loadHrRecords: (_) async => [record('result')],
          loadScore: (month) async {
            businessCalls++;
            return WorkProfileKpiScore(month: month, prevMonth: '');
          },
          listMyAppeals: (_) async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已发布绩效考核'), findsOneWidget);
    expect(businessCalls, 0);
  });

  testWidgets('unpublished HR record falls back to business', (tester) async {
    var businessCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: NativeWorkProfilePerfPage(
          session: session,
          onBack: () {},
          showPublishedHr: true,
          now: DateTime(2026, 12, 10),
          loadHrRecords: (_) async => [record('hr')],
          loadScore: (month) async {
            businessCalls++;
            return WorkProfileKpiScore(month: month, prevMonth: '');
          },
          listMyAppeals: (_) async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(businessCalls, 1);
    expect(find.text('该月暂无已发布绩效'), findsOneWidget);
  });

  testWidgets('HR query failure does not fall back to business', (
    tester,
  ) async {
    var businessCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: NativeWorkProfilePerfPage(
          session: session,
          onBack: () {},
          showPublishedHr: true,
          now: DateTime(2026, 12, 10),
          loadHrRecords: (_) async => throw Exception('failed'),
          loadScore: (month) async {
            businessCalls++;
            return WorkProfileKpiScore(month: month, prevMonth: '');
          },
          listMyAppeals: (_) async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(businessCalls, 0);
    expect(find.text('加载失败，请稍后重试'), findsOneWidget);
  });
}
