import 'package:dunes_app/core/theme/dunes_theme.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/dunes_requirement/dunes_requirement_service.dart';
import 'package:dunes_app/features/dunes_requirement/native_dunes_requirements_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDunesRequirementService extends DunesRequirementService {
  _FakeDunesRequirementService(super.session);

  final List<({String? status, String? module, String? q, String sort})>
  fetchCalls = [];

  static const _sampleItem = DunesRequirementItem(
    id: 2,
    title: '沙丘需求池 APP 端页面视觉与交互体验全面优化',
    reqType: 'ux',
    module: 'workbench',
    description: '沙丘需求池在移动端呈现较为粗糙，排版、间距、配色和交互体验有待提升。',
    expectedEffect: '视觉更精致、操作更流畅，与主流移动端体验保持一致。',
    priority: 'mid',
    status: 'in_progress',
    images: [],
    source: 'turtle',
    creatorId: 2,
    creatorName: '王奕凡',
    creatorDepartment: '科技研发中心 · AI 研发部',
    officialReply: '已排期至本周迭代，将同步适配深色模式与窄屏布局。',
    handlerName: '王奕凡',
    voteCount: 12,
    commentCount: 3,
    hasVoted: true,
    aiTriage: DunesReqAITriage(
      platforms: ['app', 'pc'],
      complexity: 'medium',
      suggestedModule: 'workbench',
      summary: '建议按窄屏与宽屏做响应式布局拆分，避免标签与底部栏溢出。',
      acceptanceCriteria: ['320px 宽度下无 RenderFlex 溢出', '深色模式文本对比度良好'],
    ),
    createdAt: '2026-12-21 20:36',
    updatedAt: '2026-12-21 20:49',
  );

  @override
  Future<DunesRequirementListResult> fetchList({
    String? status,
    String? module,
    String? reqType,
    String? priority,
    String? q,
    String sort = 'latest',
    bool mineOnly = false,
  }) async {
    fetchCalls.add((status: status, module: module, q: q, sort: sort));
    return const DunesRequirementListResult(
      items: [_sampleItem],
      stats: {
        'all': 1,
        'pending': 0,
        'planned': 0,
        'in_progress': 1,
        'in_review': 0,
        'done': 0,
        'rejected': 0,
      },
    );
  }

  @override
  Future<DunesRequirementDetailResult> fetchDetail(int id) async {
    return const DunesRequirementDetailResult(
      requirement: _sampleItem,
      comments: [
        DunesRequirementComment(
          id: 1,
          requirementId: 2,
          userId: 5,
          userName: '张三丰',
          content: '手机上看卡片底部和筛选栏确实比较挤，改完会舒服很多。',
          images: [],
          createdAt: '2026-12-21 20:40',
        ),
      ],
      devJobs: [
        DunesReqDevJob(
          id: 2,
          requirementId: 2,
          status: 'running',
          targetRepo: 'frontend',
          branchName: 'feat/req-2',
          prUrl: 'https://cnb.cool/wangyifan_1994/new_dune_flutter/-/compare/master...feat/req-2',
          runnerId: 'antigravity-mac',
          summary: '正在优化 APP 端排版、间距、深浅色与底部弹层体验。',
          createdByName: '王奕凡',
          createdAt: '2026-12-21 20:36',
        ),
      ],
      runnerStatus: DunesReqRunnerStatus(
        online: true,
        runnerId: 'antigravity-mac',
        hint: 'Runner 在线，随时可派发任务',
      ),
    );
  }
}

const _session = AuthSession(
  phone: '13800000000',
  userId: 2,
  token: 'test-token',
  apiBase: 'https://nova.heunion.com/api/v1',
  roles: ['admin'],
  dunesRequirementAccess: true,
);

Future<void> _pumpPage(
  WidgetTester tester, {
  required _FakeDunesRequirementService service,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark
          ? ThemeData.dark(useMaterial3: true)
          : DunesTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: NativeDunesRequirementsPage(
            session: _session,
            embedded: true,
            service: service,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('narrow mobile viewport renders card and filters without overflow', (
    tester,
  ) async {
    final svc = _FakeDunesRequirementService(_session);
    await _pumpPage(
      tester,
      service: svc,
      size: const Size(320, 740),
      textScale: 1.15,
    );

    expect(tester.takeException(), isNull);
    expect(find.text('沙丘需求池 APP 端页面视觉与交互体验全面优化'), findsOneWidget);
    expect(find.text('提需求'), findsOneWidget);
    expect(find.text('+12'), findsOneWidget);
    expect(find.text('Turtle'), findsOneWidget);
  });

  testWidgets('dark mode mobile renders cleanly and opens create/detail sheets', (
    tester,
  ) async {
    final svc = _FakeDunesRequirementService(_session);
    await _pumpPage(
      tester,
      service: svc,
      size: const Size(375, 812),
      brightness: Brightness.dark,
    );
    expect(tester.takeException(), isNull);

    // 打开提需求底部弹层
    await tester.tap(find.text('提需求'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('提交沙丘需求'), findsOneWidget);
    expect(find.text('提交入池'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 打开需求详情底部弹层
    await tester.tap(find.text('沙丘需求池 APP 端页面视觉与交互体验全面优化'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('AI 自动分诊'), findsOneWidget);
    expect(find.text('AI 自动研发派发'), findsOneWidget);
    expect(find.text('张三丰'), findsOneWidget);
  });

  testWidgets('desktop toolbar renders inline actions and filters update query', (
    tester,
  ) async {
    final svc = _FakeDunesRequirementService(_session);
    await _pumpPage(tester, service: svc, size: const Size(1024, 768));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('呼声'));
    await tester.pumpAndSettle();
    expect(svc.fetchCalls.last.sort, 'votes');

    await tester.tap(find.text('已排期'));
    await tester.pumpAndSettle();
    expect(svc.fetchCalls.last.status, 'planned');
  });
}
