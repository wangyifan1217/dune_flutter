import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/docs/office_docs_service.dart';
import 'package:dunes_app/features/docs/office_collaboration.dart';

const user = AuthSession(
  userId: 1,
  phone: '',
  roles: [],
  token: 'test',
  apiBase: 'https://test.invalid',
);

class TestOffice extends OfficeDocsService {
  TestOffice({this.owner = true}) : super(user);
  final bool owner;
  final calls = <String>[];
  Map<String, dynamic>? grant;
  @override
  Future<Map<String, dynamic>> manage(
    int itemId,
    String action, [
    Map<String, dynamic>? body,
  ]) async {
    expect(itemId, 7);
    calls.add(action);
    if (action == 'collaborators') return {'canManage': owner};
    expect(body?['conversationId'], 42);
    if (action == 'recipients') return {'count': 3, 'snapshot': 'members'};
    grant = body;
    return {'ok': true};
  }
}

Future<void> open(WidgetTester tester, TestOffice service) async {
  addTearDown(service.close);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => sendOfficeCard(ctx, service, 7, 42, () async {
              service.calls.add('send');
            }),
            child: const Text('share'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('share'));
  await tester.pumpAndSettle();
}

void main() {
  test('筛选、最近打开排序、默认权限', () {
    final a = OfficeDocItem.fromJson({
      'id': 1,
      'createdBy': 1,
      'lastOpened': '2026-12-11T01:00:00Z',
    });
    final b = OfficeDocItem.fromJson({
      'id': 2,
      'favorite': true,
      'sharedWithMe': true,
      'lastOpened': '2026-12-12T01:00:00Z',
    });
    final items = [a, b, const OfficeDocItem(id: 3, spaceId: 1, name: 'sheet')];
    expect(OfficeView.recent.apply(items, 1), [b, a]);
    expect(OfficeView.mine.apply(items, 1), [a]);
    expect(OfficeView.shared.apply(items, 1), [b]);
    expect(OfficeView.favorites.apply(items, 1), [b]);
    expect(a.canEdit, false);
    expect(a.canManage, false);
  });
  testWidgets('取消授权不发送卡片，也不修改权限', (tester) async {
    final service = TestOffice();
    await open(tester, service);
    expect(find.text('授权并发送给 3 位会话成员'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(service.calls, ['collaborators', 'recipients']);
  });
  for (final role in {'仅查看': 'VIEWER', '可编辑': 'EDITOR'}.entries) {
    testWidgets('确认${role.key}和原成员范围后发送', (tester) async {
      final service = TestOffice();
      await open(tester, service);
      await tester.tap(find.text(role.key));
      await tester.pumpAndSettle();
      expect(service.grant, {
        'conversationId': 42,
        'role': role.value,
        'snapshot': 'members',
      });
      expect(service.calls, ['collaborators', 'recipients', 'share', 'send']);
    });
  }
  testWidgets('非管理者转发不能扩大权限', (tester) async {
    final service = TestOffice(owner: false);
    await open(tester, service);
    expect(find.text('可编辑'), findsNothing);
    await tester.tap(find.text('仅发送卡片'));
    await tester.pumpAndSettle();
    expect(service.calls, ['collaborators', 'send']);
  });
}
