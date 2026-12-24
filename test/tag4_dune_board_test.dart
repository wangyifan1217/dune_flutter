import 'dart:async';
import 'dart:convert';

import 'package:dunes_app/features/profile/tag4/tag4_dune_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/contacts/contact_models.dart';
import 'package:dunes_app/features/conversation/conversation_service.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_board.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_people.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_stage.dart';
import 'package:dunes_app/features/profile/tag4/tag4_finder.dart';
import 'package:dunes_app/features/profile/tag4/tag4_lighthouse.dart';
import 'package:dunes_app/features/profile/tag4/tag4_models.dart';
import 'package:dunes_app/features/profile/tag4/tag4_versus.dart';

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

      final arranges = size.width < 820
          ? ['档位', '小组', '综合分']
          : ['按档位', '按小组', '按综合分'];
      for (final arrange in arranges) {
        // 详情里也有「综合分」三个字，排法按钮排在最前面。
        await tester.tap(find.text(arrange).first);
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

    testWidgets('$name：首页模式不带总表，手机点人头后卡片原地展开', (tester) async {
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
        expect(find.text('点头像，看这个人的灯塔和绩效'), findsOneWidget);
        tester.widget<Tag4DuneStage>(find.byType(Tag4DuneStage)).onTapSpeck!(
          'p:2',
        );
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
      }
      expect(find.text('比本组'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('手机上 4 个人的卡片不超过半屏多一点', (tester) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Tag4DuneBoard(
              perspective: Tag4Perspective.manager,
              data: snapshot([for (var i = 1; i <= 4; i++) _member(i)]),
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
    await tester.tap(find.text('小组').first);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Tag4DuneBoard)).height, lessThan(470));
    expect(tester.takeException(), isNull);
  });

  testWidgets('分数没到先摆头像，到了用同一个舞台接着飞', (tester) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preview = [
      for (var i = 1; i <= 30; i++)
        NativeContact(userId: i, displayName: '员工$i'),
    ];
    Widget app(Tag4MonthSnapshot? data) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Tag4DuneBoard(
            perspective: Tag4Perspective.executive,
            data: data,
            loading: data == null,
            masked: true,
            embedded: true,
            preview: preview,
            selfUserId: 1,
            avatarService: ConversationService(session: session),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(null));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在算每个人的分…'), findsOneWidget);
    final before = tester.state(find.byType(Tag4DuneStage));

    await tester.pumpWidget(
      app(snapshot([for (var i = 1; i <= 30; i++) _member(i)])),
    );
    await tester.pumpAndSettle();
    expect(find.text('全公司，30 人'), findsOneWidget);
    expect(tester.state(find.byType(Tag4DuneStage)), same(before));
    expect(tester.takeException(), isNull);
  });

  Future<void> pumpHome(
    WidgetTester tester,
    List<Tag4TeamMember> people, {
    Tag4PersonCards? cards,
    Tag4Perspective perspective = Tag4Perspective.executive,
    Tag4Finder? finder,
  }) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 115, 16, 0),
            child: Tag4DuneBoard(
              perspective: perspective,
              finder: finder,
              data: snapshot(people),
              loading: false,
              masked: true,
              embedded: true,
              selfUserId: 1,
              avatarService: ConversationService(session: session),
              loadCards: cards == null ? null : (_, _) async => cards,
              loadHistory: (_, _) async => const [
                Tag4HistoryPoint(month: '2026-10', revenue: 100000),
                Tag4HistoryPoint(
                  month: '2026-11',
                  revenue: 120000,
                  stage: 'archived',
                  grade: '良',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Tag4DuneStage stage(WidgetTester tester) =>
      tester.widget<Tag4DuneStage>(find.byType(Tag4DuneStage));

  Offset spot(WidgetTester tester, String id) {
    final slot = stage(tester).scene.slots[id]!;
    return tester.getTopLeft(find.byType(Tag4DuneStage)) +
        Offset(slot.centerX, slot.centerY);
  }

  // 分数 95、94、93……，1 号最高。
  List<Tag4TeamMember> ranked(int count) => [
    for (var i = 1; i <= count; i++)
      _member(i, score: 96 - i, attention: i == 5 || i == 9, department: i % 3),
  ];

  testWidgets('转发预览默认隐藏成员信息，切换后可恢复，取消不发送', (tester) async {
    await pumpHome(tester, ranked(67));
    await tester.tap(find.byTooltip('转发到 IM'));
    await tester.pumpAndSettle();
    Tag4DuneStage preview() => tester.widget<Tag4DuneStage>(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Tag4DuneStage),
      ),
    );
    expect(preview().specks, hasLength(67));
    expect(preview().specks.map((m) => m.compactLabel).toSet(), hasLength(67));
    expect(tester.getSize(find.byType(DuneChatCard)).height, lessThan(510));
    expect(
      tester.getSize(find.byType(DuneChatCard)).width,
      lessThanOrEqualTo(360),
    );
    expect(
      preview().specks.every(
        (s) => s.label.startsWith('成员') && s.avatar == null,
      ),
      isTrue,
    );
    expect(find.text('选择会话'), findsOneWidget);
    await tester.tap(find.text('实名分享'));
    await tester.pumpAndSettle();
    expect(preview().specks.map((s) => s.label), contains('员工1'));
    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(stage(tester).specks, hasLength(67));
  });

  testWidgets('IM 卡片 JSON 往返后切换三种排法，单击头像查看绩效详情', (tester) async {
    final people = [
      _member(1, netSalary: 987654),
      _member(2, department: 2, score: 70),
    ];
    final message = DuneShare.encode(
      data: snapshot(people),
      view: Tag4Perspective.manager,
      arrange: Tag4DuneArrange.grade,
      year: true,
      members: people,
      named: true,
    );
    final json = jsonEncode(message);
    expect(json, isNot(contains('987654')));
    final share = DuneShare.parse(jsonDecode(json))!;
    expect(share.period, '2026 全年');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 280,
              child: DuneChatCard(
                share: share,
                service: ConversationService(session: session),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(stage(tester).sceneKey, contains('grade'));
    for (final arrange in [
      Tag4DuneArrange.group,
      Tag4DuneArrange.score,
      Tag4DuneArrange.grade,
    ]) {
      await tester.tap(find.text(arrange.shortLabel).first);
      await tester.pumpAndSettle();
      expect(stage(tester).sceneKey, contains(arrange.name));
    }
    await tester.tapAt(spot(tester, 'p:2'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('绩效'), findsOneWidget);
    expect(find.textContaining('实发'), findsNothing);
    expect(find.textContaining('奖惩'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('IM 里的百人公司沙丘可在窄屏切换小组，隐藏身份后消息里没有员工姓名', (tester) async {
    final people = [
      for (int i = 1; i <= 100; i++)
        _member(i, department: 1 + i % 9, score: i),
    ];
    final message = DuneShare.encode(
      data: snapshot(people),
      view: Tag4Perspective.executive,
      arrange: Tag4DuneArrange.score,
      year: false,
      members: people,
      named: false,
    );
    expect(jsonEncode(message), isNot(contains('员工')));
    final share = DuneShare.parse(jsonDecode(jsonEncode(message)))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 240,
              child: DuneChatCard(
                share: share,
                service: ConversationService(session: session),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('小组').first);
    await tester.pumpAndSettle();
    expect(stage(tester).scene.slots, hasLength(100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('IM 倒序列表：展开后滑动换人、比本组，不触发引用', (tester) async {
    final people = ranked(12);
    final message = DuneShare.encode(
      data: snapshot(people),
      view: Tag4Perspective.executive,
      arrange: Tag4DuneArrange.score,
      year: false,
      members: people,
      named: true,
    );
    final share = DuneShare.parse(jsonDecode(jsonEncode(message)))!;
    var quoted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              height: 540,
              child: ListView(
                reverse: true,
                children: [
                  GestureDetector(
                    onHorizontalDragEnd: (_) => quoted = true,
                    child: DuneChatCard(
                      share: share,
                      service: ConversationService(session: session),
                      loadHistory: (_, _) async => const [],
                      loadCards: (_, _) async => const Tag4PersonCards(
                        status: Tag4LighthouseStatus.forbidden,
                      ),
                    ),
                  ),
                  const SizedBox(height: 700),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    expect(find.text('档位'), findsOneWidget);
    expect(find.text('没有查看权限'), findsOneWidget);
    await tester.fling(find.text('员工3'), const Offset(-140, 0), 900);
    await tester.pumpAndSettle();
    expect(stage(tester).primaryIds, {'p:4'});
    expect(quoted, isFalse);
    await tester.ensureVisible(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('本组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本组'));
    await tester.pumpAndSettle();
    expect(find.text('结束对比'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('箭头按综合分逐个看，筛选后只在筛出来的人里走', (tester) async {
    await pumpHome(tester, ranked(20));
    expect(stage(tester).primaryIds, isEmpty, reason: '没点人之前不圈人');
    await tester.tapAt(spot(tester, 'p:1'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 20'), findsOneWidget);
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(stage(tester).primaryIds, {'p:2'});

    // 收起后筛选，再从第一个需关注的人开始逐个看。
    await tester.tap(find.byTooltip('收起'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('需关注'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('逐个看 2 人'));
    await tester.pumpAndSettle();
    expect(find.text('需关注，2 人'), findsOneWidget);
    expect(stage(tester).primaryIds, {'p:5'});
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(stage(tester).primaryIds, {'p:9'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('左右滑动沙丘换排法', (tester) async {
    await pumpHome(tester, ranked(20));
    expect(stage(tester).sceneKey, contains('score'));
    await tester.fling(find.byType(Tag4DuneStage), const Offset(-160, 0), 900);
    await tester.pumpAndSettle();
    expect(stage(tester).sceneKey, contains('grade'));
    await tester.fling(find.byType(Tag4DuneStage), const Offset(160, 0), 900);
    await tester.pumpAndSettle();
    expect(stage(tester).sceneKey, contains('score'));
  });

  testWidgets('按住滑动，松手选中手指下的人', (tester) async {
    await pumpHome(tester, ranked(20));
    final gesture = await tester.startGesture(spot(tester, 'p:12'));
    await tester.pump(const Duration(milliseconds: 260));
    await gesture.moveTo(spot(tester, 'p:7'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(stage(tester).primaryIds, isEmpty, reason: '松手前不改选中');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(stage(tester).primaryIds, {'p:7'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('点人头沙丘缩小、卡片在下面展开；再点一次收起；对比原地出结果', (tester) async {
    await pumpHome(tester, ranked(20));
    final full = stage(tester).scene.height;
    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    expect(stage(tester).scene.height, lessThan(full * 0.85));
    expect(stage(tester).scene.slots, hasLength(20), reason: '人头一个不少');
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('选人或组对比'), findsOneWidget);

    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    expect(find.text('选人或组对比'), findsNothing);
    expect(stage(tester).scene.height, full);

    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('选人或组对比'));
    await tester.tap(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    await tester.tapAt(spot(tester, 'p:8'));
    await tester.pumpAndSettle();
    expect(find.text('结束对比'), findsOneWidget);
    expect(stage(tester).primaryIds, {'p:3'});
    expect(stage(tester).secondaryIds, {'p:8'});
    expect(tester.takeException(), isNull);
  });

  Tag4Lighthouse lighthouse(int id, double score) => Tag4Lighthouse(
    userId: id,
    score: score,
    revenue: const Tag4Figure(663000, 11.8),
    profit: const Tag4Figure(71000, -3.2),
    users: const Tag4Figure(7788),
    tasks: const [
      Tag4LighthouseTask(
        name: '保险客户福利',
        province: '湖南',
        weight: 62,
        score: 90.9,
        revenue: Tag4Figure(411000, 11.3),
        profit: Tag4Figure(44000, 17.8),
      ),
      Tag4LighthouseTask(
        name: '车主权益平台',
        weight: 38,
        score: 88.3,
        revenue: Tag4Figure(252000),
        profit: Tag4Figure(27000),
        users: Tag4Figure(2043, 4),
      ),
    ],
  );

  testWidgets('实名 IM 只用接收人权限读取灯塔和考核，原地展开与收起', (tester) async {
    final people = [_member(84), _member(187, department: 2)];
    final payload = DuneShare.encode(
      data: snapshot(people),
      view: Tag4Perspective.executive,
      arrange: Tag4DuneArrange.lighthouse,
      year: false,
      members: people,
      named: true,
    );
    final share = DuneShare.parse(jsonDecode(jsonEncode(payload)))!;
    expect(share.linked, isTrue);
    expect(share.data.companyDirectory.first.grade, kTag4PendingGrade);
    expect(jsonEncode(payload), isNot(contains('663000')));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 280,
              child: DuneChatCard(
                share: share,
                service: ConversationService(session: session),
                loadHistory: (id, month) async => const [],
                loadCards: (view, data) async => Tag4PersonCards(
                  status: Tag4LighthouseStatus.ready,
                  lighthouse: {187: lighthouse(187, 89.4)},
                  performance: const {
                    84: Tag4Performance(
                      stage: 'final',
                      released: false,
                      total: 87.5,
                      grade: '优',
                      lines: [Tag4PerformanceLine('草稿指标', 80, 89)],
                    ),
                    187: Tag4Performance(
                      stage: 'archived',
                      released: true,
                      total: 93.5,
                      grade: '良',
                      coefficient: 1,
                      lines: [Tag4PerformanceLine('营收目标', 40, 96)],
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(stage(tester).sceneKey, contains('lighthouse'));
    await tester.tapAt(spot(tester, 'p:187'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('考核得分 93.5'), findsOneWidget);
    await tester.ensureVisible(find.text('灯塔').last);
    await tester.tap(find.text('灯塔').last);
    await tester.pumpAndSettle();
    expect(find.text('保险客户福利，湖南'), findsOneWidget);
    await tester.tap(find.text('绩效').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('营收目标'), findsWidgets);
    await tester.ensureVisible(find.byType(Tag4DuneStage));
    await tester.tapAt(spot(tester, 'p:187'));
    await tester.pumpAndSettle();
    expect(find.textContaining('营收目标'), findsNothing);
    await tester.tapAt(spot(tester, 'p:84'));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂评'), findsNothing);
    expect(find.text('结果确认后显示得分'), findsOneWidget);
    await tester.ensureVisible(find.text('绩效').last);
    await tester.tap(find.text('绩效').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('草稿指标'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('灯塔、绩效两张小卡：能展开，没有灯塔项目不显示成 0', (tester) async {
    await pumpHome(
      tester,
      ranked(20),
      cards: Tag4PersonCards(
        status: Tag4LighthouseStatus.ready,
        lighthouse: {3: lighthouse(3, 89.4)},
        performance: const {
          3: Tag4Performance(
            stage: 'archived',
            released: true,
            total: 93.5,
            grade: '良',
            coefficient: 1,
            lines: [Tag4PerformanceLine('营收目标', 40, 96)],
          ),
          4: Tag4Performance(stage: 'final', released: false),
        },
      ),
    );
    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('66.3 万'), findsOneWidget);
    expect(find.textContaining('+11.8%'), findsOneWidget);
    expect(find.text('考核得分 93.5'), findsOneWidget);

    await tester.tap(find.text('灯塔').last);
    await tester.pumpAndSettle();
    expect(find.text('负责的项目'), findsOneWidget);
    expect(find.text('保险客户福利，湖南'), findsOneWidget);
    await tester.tap(find.text('绩效'));
    await tester.pumpAndSettle();
    expect(find.text('负责的项目'), findsNothing);
    expect(find.text('营收目标'), findsOneWidget);
    expect(find.text('近 2 个月'), findsOneWidget);

    // 展开着从详情底部换下一个人：没有灯塔项目、考核没走完。
    await tester.ensureVisible(find.text('员工4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('员工4'));
    await tester.pumpAndSettle();
    expect(stage(tester).primaryIds, {'p:4'});
    expect(find.text('没有灯塔项目'), findsOneWidget);
    expect(find.textContaining('93.5'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('按灯塔得分排：没有灯塔分的人单独一堆，数据没到时没有这个选项', (tester) async {
    await pumpHome(tester, ranked(12));
    expect(find.text('灯塔'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await pumpHome(
      tester,
      ranked(12),
      cards: Tag4PersonCards(
        status: Tag4LighthouseStatus.ready,
        lighthouse: {9: lighthouse(9, 96), 2: lighthouse(2, 71)},
      ),
    );
    await tester.tap(find.text('灯塔').first);
    await tester.pumpAndSettle();
    expect(stage(tester).sceneKey, contains('lighthouse'));
    final slots = stage(tester).scene.slots;
    expect(slots['p:9']!.x, greaterThan(slots['p:2']!.x));
    expect(slots['p:2']!.x, greaterThan(slots['p:1']!.x));
    expect(find.text('没有灯塔分'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有权限或灯塔读不到时写明原因，不影响沙丘', (tester) async {
    await pumpHome(
      tester,
      ranked(6),
      cards: const Tag4PersonCards(status: Tag4LighthouseStatus.forbidden),
    );
    await tester.tapAt(spot(tester, 'p:2'));
    await tester.pumpAndSettle();
    expect(find.text('没有查看权限'), findsOneWidget);
    expect(find.text('没有考核记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('展开后还能切换排法，人和卡片都不变；卡片左右滑换人；对比提示条能直接选本组', (tester) async {
    await pumpHome(tester, ranked(20));
    expect(find.text('档位'), findsOneWidget);
    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    expect(find.text('需关注'), findsNothing, reason: '筛选那一行先收起');
    expect(find.text('3 / 20'), findsOneWidget);

    final before = stage(tester).scene.slots['p:3']!;
    for (final arrange in [
      Tag4DuneArrange.grade,
      Tag4DuneArrange.group,
      Tag4DuneArrange.score,
    ]) {
      await tester.tap(find.text(arrange.shortLabel).first);
      await tester.pumpAndSettle();
      expect(stage(tester).sceneKey, contains(arrange.name));
      expect(stage(tester).primaryIds, {'p:3'});
      expect(find.text('选人或组对比'), findsOneWidget, reason: '卡片不收起');
    }
    expect(stage(tester).scene.slots['p:3']!.centerX, before.centerX);

    await tester.fling(find.text('员工3'), const Offset(-160, 0), 900);
    await tester.pumpAndSettle();
    expect(stage(tester).primaryIds, {'p:4'});

    await tester.ensureVisible(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本组'));
    await tester.pumpAndSettle();
    expect(find.text('结束对比'), findsOneWidget);
    expect(stage(tester).primaryIds, {'p:4'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('灯塔还在取数时先占位，取到后补上', (tester) async {
    final cards = Completer<Tag4PersonCards>();
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Tag4DuneBoard(
              perspective: Tag4Perspective.executive,
              data: snapshot(ranked(6)),
              loading: false,
              masked: true,
              embedded: true,
              selfUserId: 1,
              avatarService: ConversationService(session: session),
              loadCards: (_, _) => cards.future,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(spot(tester, 'p:2'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('正在取灯塔数据'), findsOneWidget);
    cards.complete(
      Tag4PersonCards(
        status: Tag4LighthouseStatus.ready,
        lighthouse: {2: lighthouse(2, 90)},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('66.3 万'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选部门：沙丘只留这个部门，箭头也只在部门里走，能回到全公司', (tester) async {
    final finder = Tag4Finder();
    addTearDown(finder.dispose);
    await pumpHome(tester, ranked(20), finder: finder);
    expect(find.byType(Tag4FinderTray), findsNothing);
    finder.show();
    await tester.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);

    await tester.tap(find.text('第1组').first);
    await tester.pumpAndSettle();
    expect(find.text('第1组，7 人'), findsOneWidget);
    expect(stage(tester).scene.slots.keys, {
      for (var i = 1; i <= 20; i += 3) 'p:$i',
    });
    expect(find.text('看全公司'), findsOneWidget);

    finder.close();
    await tester.pumpAndSettle();
    await tester.tapAt(spot(tester, 'p:4'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 7'), findsOneWidget);
    await tester.tap(find.byTooltip('看全公司'));
    await tester.pumpAndSettle();
    expect(stage(tester).scene.slots, hasLength(20));
    expect(stage(tester).primaryIds, {'p:4'}, reason: '打开的人不变');
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索：找到的人亮着，点一下打开卡片并收起搜索；找不到时说明', (tester) async {
    final finder = Tag4Finder();
    addTearDown(finder.dispose);
    await pumpHome(tester, ranked(20), finder: finder);
    finder
      ..show()
      ..text.text = '员工17';
    await tester.pumpAndSettle();
    expect(find.text('找到 1 人'), findsOneWidget);
    expect(
      [
        for (final speck in stage(tester).specks)
          if (!speck.dimmed) speck.id,
      ],
      ['p:17'],
    );
    await tester.tap(find.text('员工17'));
    await tester.pumpAndSettle();
    expect(finder.open, isFalse);
    expect(stage(tester).primaryIds, {'p:17'});
    expect(find.text('选人或组对比'), findsOneWidget);

    finder
      ..show()
      ..text.text = '没这个人';
    await tester.pumpAndSettle();
    expect(find.textContaining('没有找到'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('对比：先等对手，搜名字也能选；换对手时原地切换', (tester) async {
    final finder = Tag4Finder();
    addTearDown(finder.dispose);
    await pumpHome(tester, ranked(20), finder: finder);
    await tester.tapAt(spot(tester, 'p:3'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选人或组对比'));
    await tester.pumpAndSettle();
    expect(find.text('和谁比？'), findsOneWidget);
    expect(find.text('点一个人或组，和员工3比'), findsOneWidget);

    await tester.ensureVisible(find.text('搜名字'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜名字'));
    finder.text.text = '员工13';
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('员工13'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('员工13'));
    await tester.pumpAndSettle();
    expect(stage(tester).secondaryIds, {'p:13'});
    expect(find.text('10 分'), findsOneWidget);

    await tester.ensureVisible(find.text('全公司'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全公司'));
    await tester.pumpAndSettle();
    expect(find.text('20 人平均'), findsOneWidget);
    await tester.ensureVisible(find.text('结束对比'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('结束对比'));
    await tester.pumpAndSettle();
    expect(find.byType(Tag4VersusBand), findsNothing);
    expect(find.text('选人或组对比'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('对阵的沙丘：分高的高，打平一样高，没有分的最矮', () {
    final (left, right) = Tag4VersusBand.heights(91, 85);
    expect(left, greaterThan(right));
    expect(Tag4VersusBand.heights(80, 80), (66, 66));
    expect(Tag4VersusBand.heights(60, 95).$1, 30);
    expect(Tag4VersusBand.heights(null, 95), (30, 66));
  });

  test('搜索：名字对上的排前面，几个词要同时满足', () {
    final people = ranked(6);
    expect([for (final m in tag4FinderHits(people, '员工4')) m.userId], [4]);
    expect(
      [for (final m in tag4FinderHits(people, '第1组 员工')) m.userId],
      [1, 4],
    );
    expect(tag4FinderHits(people, ''), isEmpty);
  });

  testWidgets('选了部门再转发，只发这个部门的人', (tester) async {
    final finder = Tag4Finder();
    addTearDown(finder.dispose);
    await pumpHome(tester, ranked(20), finder: finder);
    finder.selectGroup(1);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('转发到 IM'));
    await tester.pumpAndSettle();
    final dialog = find.byType(Dialog);
    expect(find.text('第1组，7 人，2026-11'), findsOneWidget);
    expect(
      tester
          .widget<Tag4DuneStage>(
            find.descendant(of: dialog, matching: find.byType(Tag4DuneStage)),
          )
          .specks,
      hasLength(7),
    );
    expect(
      find.descendant(of: dialog, matching: find.byTooltip('选部门')),
      findsNothing,
      reason: '预览不给选，免得以为发出去的会变',
    );
    expect(tester.takeException(), isNull);
  });

  test('转发卡片带上部门名，来回转换不丢；个人卡片没有', () {
    final people = ranked(6);
    Map<String, dynamic> message(Tag4Perspective view, String? scope) =>
        jsonDecode(
              jsonEncode(
                DuneShare.encode(
                  data: snapshot(people),
                  view: view,
                  arrange: Tag4DuneArrange.score,
                  year: false,
                  members: people,
                  named: true,
                  scope: scope,
                ),
              ),
            )
            as Map<String, dynamic>;
    final scoped = DuneShare.parse(message(Tag4Perspective.executive, '第1组'))!;
    expect(scoped.scope, '第1组');
    expect(scoped.title, '第1组');
    final whole = DuneShare.parse(message(Tag4Perspective.executive, null))!;
    expect(whole.scope, isNull);
    expect(whole.title, '全公司');
  });

  testWidgets('聊天卡片：实名能搜人和选部门，匿名只能选部门', (tester) async {
    final people = ranked(12);
    Future<void> pumpCard({required bool named}) async {
      final share = DuneShare.parse(
        jsonDecode(
          jsonEncode(
            DuneShare.encode(
              data: snapshot(people),
              view: Tag4Perspective.executive,
              arrange: Tag4DuneArrange.score,
              year: false,
              members: people,
              named: named,
            ),
          ),
        ),
      )!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 280,
                child: DuneChatCard(
                  key: ValueKey(named),
                  share: share,
                  service: ConversationService(session: session),
                  loadHistory: (_, _) async => const [],
                  loadCards: (_, _) async => const Tag4PersonCards(
                    status: Tag4LighthouseStatus.forbidden,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpCard(named: true);
    await tester.tap(find.byTooltip('找人、选部门'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '员工11');
    await tester.pumpAndSettle();
    expect(find.text('找到 1 人'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(Tag4FinderTray),
        matching: find.text('员工11'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(stage(tester).primaryIds, {'p:11'});
    expect(tester.takeException(), isNull);

    await pumpCard(named: false);
    await tester.tap(find.byTooltip('选部门'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('第1组'));
    await tester.pumpAndSettle();
    expect(find.text('第1组，4 人'), findsOneWidget);
    expect(stage(tester).scene.slots, hasLength(4));
    expect(tester.takeException(), isNull);
  });
}
