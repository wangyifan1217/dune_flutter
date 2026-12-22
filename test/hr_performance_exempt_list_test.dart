import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/hr_performance/hr_performance_service.dart';
import 'package:dunes_app/features/hr_performance/native_hr_performance_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AuthSession _session(int id) => AuthSession(
  phone: '13800138000',
  userId: id,
  token: 'test',
  apiBase: 'https://example.com/api/v1',
  roles: const [],
);

Map<String, dynamic> _record({
  required int id,
  required String name,
  String department = '研发部',
  String stage = 'opening',
  bool missingTemplate = false,
  bool started = false,
  bool exemptionEligible = false,
  String exemptionReason = '',
  String exemptionNote = '',
  List<String> actions = const [],
}) => {
  'id': id,
  'userId': id,
  'version': 1,
  'month': '2026-10',
  'stage': stage,
  'startedAt': started ? '2026-11-01T00:00:00Z' : null,
  'actions': actions,
  'todoGroups': const [],
  'draftVisible': false,
  'adjustmentDueAt': '2026-11-04T23:59:59+08:00',
  'snapshot': {
    'name': name,
    'departmentName': department,
    'positionName': '工程师',
    'templateId': missingTemplate ? '' : 'tech',
    'templateName': missingTemplate ? '' : '技术模板',
    'exemptionEligible': exemptionEligible,
    'blockers': missingTemplate ? ['待匹配考核表'] : <String>[],
    'historyVerified': true,
    'workflow': {
      'requests': const [],
      'bonuses': const [],
      if (exemptionReason.isNotEmpty) 'exemptionReason': exemptionReason,
      if (exemptionNote.isNotEmpty) 'exemptionNote': exemptionNote,
      if (stage == 'exempt') 'archivedAt': '2026-11-02T02:00:00Z',
    },
    'lines': missingTemplate
        ? const []
        : const [
            {
              'indicatorId': 'target',
              'name': '目标完成度',
              'weight': 100,
              'taskIds': [],
            },
          ],
    'evidence': const [],
  },
};

class _FakeExemptService extends HrPerformanceService {
  _FakeExemptService(
    super.session,
    this.rows, {
    this.hr = true,
    this.manager = false,
  });

  final bool hr;
  final bool manager;
  final List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> commands = [];

  @override
  Future<HrPerformanceAccess> access() async => HrPerformanceAccess(
    allowed: hr || manager,
    hr: hr,
    all: hr,
    team: manager,
  );

  @override
  Future<({bool started, bool canStart, bool supportsBatch})> monthStatus(
    String month,
  ) async => (started: true, canStart: false, supportsBatch: true);

  @override
  Future<List<HrPerformanceRecord>> records(String month, String scope) async =>
      rows
          .where((r) => scope != 'mine' || r['userId'] == session.userId)
          .map((r) => HrPerformanceRecord.fromJson({...r, 'month': month}))
          .toList();

  @override
  Future<List<Map<String, dynamic>>> alerts() async => const [];

  @override
  Future<Map<String, dynamic>> options(int id) async => {
    'config': {
      'rules': {'decimalPlaces': 1, 'remarkBelow': 60, 'appealMinLength': 10},
      'exemptionReasons': ['长期病假', '事假', '入职不满整月', '其他'],
    },
    'tasks': const [],
    'missingTaskIds': const [],
  };

  void _applyLocal(int id, String action, String target, String reason) {
    final index = rows.indexWhere((r) => r['id'] == id);
    if (index < 0) return;
    final current = Map<String, dynamic>.from(rows[index]);
    final snap = Map<String, dynamic>.from(current['snapshot'] as Map);
    final wf = Map<String, dynamic>.from(snap['workflow'] as Map);
    if (action == 'exempt') {
      current['stage'] = 'exempt';
      current['actions'] = ['undo_exempt'];
      wf['exemptionReason'] = target;
      wf['exemptionNote'] = reason;
      wf['archivedAt'] = '2026-11-02T03:00:00Z';
    } else if (action == 'undo_exempt') {
      current['stage'] = 'opening';
      current['actions'] = ['exempt'];
      wf.remove('exemptionReason');
      wf.remove('exemptionNote');
      wf.remove('archivedAt');
    }
    snap['workflow'] = wf;
    current['snapshot'] = snap;
    current['version'] = (current['version'] as int) + 1;
    rows[index] = current;
  }

  @override
  Future<HrPerformanceRecord> action(
    HrPerformanceRecord record,
    Map<String, dynamic> command,
  ) async {
    commands.add({'id': record.id, ...command});
    _applyLocal(
      record.id,
      '${command['action']}',
      '${command['target'] ?? ''}',
      '${command['reason'] ?? ''}',
    );
    return HrPerformanceRecord.fromJson(
      rows.firstWhere((r) => r['id'] == record.id),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> batchManaged(
    List<HrPerformanceRecord> records,
    String action,
    String reason, {
    Map<String, dynamic> values = const {},
  }) async {
    final target = '${values['target'] ?? ''}';
    for (final r in records) {
      commands.add({
        'id': r.id,
        'action': action,
        'target': target,
        'reason': reason,
      });
      _applyLocal(r.id, action, target, reason);
    }
    return [
      for (final r in records) {'id': r.id, 'success': true, 'message': ''},
    ];
  }
}

Future<void> _mount(
  WidgetTester tester,
  _FakeExemptService service, {
  double width = 1280,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: NativeHrPerformancePage(
          session: service.session,
          service: service,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'HR separates exempt list, marks missing-template person exempt, filters and batch-undoes',
    (tester) async {
      final service = _FakeExemptService(_session(99), [
        _record(
          id: 1,
          name: '正常员工',
          stage: 'review',
          started: true,
          actions: ['exempt'],
        ),
        _record(
          id: 2,
          name: '未配模板乙',
          stage: 'opening',
          missingTemplate: true,
          actions: ['exempt'],
        ),
        _record(
          id: 3,
          name: '已免考丙',
          department: '行政部',
          stage: 'exempt',
          missingTemplate: true,
          exemptionReason: '事假',
          exemptionNote: '个人事务',
          actions: ['undo_exempt'],
        ),
      ]);
      await _mount(tester, service);

      // Exempt user is separated out of the main assessment list.
      expect(find.text('正常员工'), findsOneWidget);
      expect(find.text('未配模板乙'), findsOneWidget);
      expect(find.text('已免考丙'), findsNothing);
      expect(
        find.byKey(const ValueKey('hr-missing-template-banner')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('hr-quick-exempt-2')), findsOneWidget);

      // One-click mark exempt on missing-template person from table row.
      await tester.tap(find.byKey(const ValueKey('hr-quick-exempt-2')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('hr-reason')),
        '岗位调整过渡期',
      );
      await tester.tap(find.byKey(const ValueKey('hr-sheet-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hr-confirm-action')));
      await tester.pumpAndSettle();

      expect(service.commands.last['action'], 'exempt');
      expect(service.commands.last['id'], 2);
      expect(find.text('未配模板乙'), findsNothing);
      expect(find.text('正常员工'), findsOneWidget);

      // Switch to dedicated exempt list tab.
      await tester.tap(find.text('免考核列表'));
      await tester.pumpAndSettle();
      expect(find.text('正常员工'), findsNothing);
      expect(find.text('未配模板乙'), findsOneWidget);
      expect(find.text('已免考丙'), findsOneWidget);

      // Filter by exemption reason chip.
      await tester.tap(find.byKey(const ValueKey('hr-exempt-reason-事假')));
      await tester.pumpAndSettle();
      expect(find.text('已免考丙'), findsOneWidget);
      expect(find.text('未配模板乙'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('hr-exempt-reason-all')));
      await tester.pumpAndSettle();
      expect(find.text('未配模板乙'), findsOneWidget);

      // Select all exempt rows and batch undo exemption.
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hr-batch-undo-exempt')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('hr-reason')),
        '误标记，恢复考核',
      );
      await tester.tap(find.byKey(const ValueKey('hr-sheet-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hr-confirm-action')));
      await tester.pumpAndSettle();

      expect(
        service.commands.where((c) => c['action'] == 'undo_exempt').length,
        2,
      );
      expect(find.text('本月暂无免考核人员'), findsOneWidget);

      await tester.tap(find.text('考核列表'));
      await tester.pumpAndSettle();
      expect(find.text('未配模板乙'), findsOneWidget);
      expect(find.text('已免考丙'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('non-HR manager can view exempt list without HR action buttons', (
    tester,
  ) async {
    final service = _FakeExemptService(
      _session(99),
      [
        _record(id: 1, name: '团队甲', stage: 'review', started: true),
        _record(
          id: 2,
          name: '免考乙',
          stage: 'exempt',
          missingTemplate: true,
          exemptionReason: '长期病假',
        ),
      ],
      hr: false,
      manager: true,
    );
    await _mount(tester, service);

    expect(find.text('免考核列表'), findsOneWidget);
    expect(find.byKey(const ValueKey('hr-missing-template-banner')), findsNothing);
    expect(find.byKey(const ValueKey('hr-quick-exempt-1')), findsNothing);

    await tester.tap(find.text('免考核列表'));
    await tester.pumpAndSettle();
    expect(find.text('免考乙'), findsOneWidget);
    expect(find.byKey(const ValueKey('hr-batch-undo-exempt')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
