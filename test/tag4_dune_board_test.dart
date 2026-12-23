import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/conversation/conversation_service.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_board.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_people.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_stage.dart';
import 'package:dunes_app/features/profile/tag4/tag4_models.dart';

Tag4TeamMember _member(
  int id, {
  int? score = 80,
  String grade = '良',
  double coefficient = 1,
  bool attention = false,
  int department = 1,
  double netSalary = 0,
}) => Tag4TeamMember(
  id: 'u-$id',
  userId: id,
  departmentId: department,
  department: '第$department组',
  name: '员工$id',
  role: '工程师',
  grade: grade,
  coefficient: coefficient,
  hasPayroll: netSalary > 0,
  netSalary: netSalary,
  rewardPenaltyNet: 0,
  onTimeRate: 90,
  tags: const [],
  highlight: '',
  needsAttention: attention,
  recentRecord: '',
  dimensions: [
    for (final kind in Tag4DimensionKind.values)
      Tag4DimensionScore(
        name: kind.name,
        score: score ?? 0,
        hasData: score != null,
        hint: '',
        color: Colors.deepPurple,
        kind: kind,
      ),
  ],
);

void main() {
  test('综合分只算有样本的维度', () {
    expect(_member(1, score: 84).duneScore, 84);
    expect(_member(2, score: null).duneScore, isNull);
  });

  test('状态认得两套档位', () {
    expect(_member(1, grade: '优').duneState, Tag4DuneState.high);
    expect(_member(1, grade: 'S').duneState, Tag4DuneState.high);
    expect(_member(1, grade: '良').duneState, Tag4DuneState.steady);
    expect(_member(1, grade: '待评').duneState, Tag4DuneState.pending);
    expect(
      _member(1, grade: '优', attention: true).duneState,
      Tag4DuneState.attention,
    );
  });

  test('全年：分数取平均、工资相加、待评月份不计入档位', () {
    final merged = mergeTag4Year([
      [_member(1, score: 80, grade: '良', coefficient: 1, netSalary: 100)],
      [_member(1, score: 90, grade: '优', coefficient: 1.1, netSalary: 120)],
      [_member(1, score: null, grade: '待评')],
    ]);
    final person = merged.single;
    expect(person.duneScore, 85);
    expect(person.netSalary, 220);
    expect(person.coefficient, closeTo(1.05, 0.001));
    expect(['优', '良'], contains(person.grade));
  });

  final session = AuthSession.fromJson(const {
    'userId': 1,
    'displayName': '员工1',
  });

  Tag4MonthSnapshot snapshot(List<Tag4TeamMember> people) {
    final base = Tag4MockRepository.load(monthKey: '2026-11', userName: '员工1');
    return Tag4MonthSnapshot(
      monthKey: base.monthKey,
      monthLabel: base.monthLabel,
      totalDays: base.totalDays,
      todayDay: base.todayDay,
      subjectUserId: 1,
      userName: base.userName,
      userTitle: base.userTitle,
      grade: base.grade,
      coefficient: base.coefficient,
      grossSalary: 0,
      netSalary: 0,
      rewardPenaltyNet: 0,
      payrollStatus: '',
      taskOnTimeRate: 96,
      personalTags: const [],
      dimensions: base.dimensions,
      salaryItems: const [],
      rewardPenaltyRecords: const [],
      personalGantt: const [],
      teamName: '',
      teamBudgetUsage: 0,
      teamMembers: people,
      pendingDecisions: const [],
      teamGantt: const [],
      companyTotalPayroll: 0,
      companyPayrollMom: 0,
      companyHeadcount: people.length,
      companyRewardTotal: 0,
      companyPenaltyTotal: 0,
      companyEfficiencyRatio: '',
      departments: const [],
      gradeDistribution: const [],
      companyAlerts: const [],
      companyGantt: const [],
      companyDirectory: people,
    );
  }

  for (final (name, size) in const [
    ('手机', Size(390, 844)),
    ('小屏手机', Size(340, 700)),
    ('电脑', Size(1280, 900)),
  ]) {
    testWidgets('$name：换排法、对比都不溢出', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final data = snapshot([
        for (var i = 1; i <= 60; i++)
          _member(
            i,
            score: i == 60 ? null : 58 + i % 38,
            department: i % 6 + 1,
            attention: i % 17 == 0,
            netSalary: 9000,
          ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Tag4DuneBoard(
                perspective: Tag4Perspective.executive,
                data: data,
                loading: false,
                masked: true,
                selfUserId: 1,
                avatarService: ConversationService(session: session),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Tag4DuneStage), findsOneWidget);
      expect(find.text('全公司，60 人'), findsOneWidget);
      expect(find.textContaining('9,000'), findsNothing, reason: '金额默认打码');

      for (final arrange in ['按档位', '按小组', '按综合分']) {
        await tester.tap(find.text(arrange));
        // 飞到一半再换，不能出错。
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('比本组'));
      await tester.tap(find.text('比本组'));
      await tester.pumpAndSettle();
      expect(find.text('结束对比'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$name：首页模式不带总表，手机详情点开才展开', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Tag4DuneBoard(
                perspective: Tag4Perspective.executive,
                data: snapshot([for (var i = 1; i <= 30; i++) _member(i)]),
                loading: false,
                masked: true,
                embedded: true,
                selfUserId: 1,
                avatarService: ConversationService(session: session),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('每个组，每个人'), findsNothing);
      if (size.width < 820) {
        expect(find.text('比本组'), findsNothing);
        final bar = find.byIcon(Icons.keyboard_arrow_down_rounded);
        await tester.ensureVisible(bar);
        await tester.tap(bar);
        await tester.pumpAndSettle();
      }
      expect(find.text('比本组'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
