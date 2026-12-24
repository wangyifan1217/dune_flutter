import 'package:dunes_app/features/chat/quick_reply_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('filterQuickReplies filters by category and keyword', () {
    final items = defaultQuickReplyPhrases();
    expect(filterQuickReplies(items).length, items.length);

    final approval = filterQuickReplies(items, category: '审批');
    expect(approval, isNotEmpty);
    expect(approval.every((p) => p.category == '审批'), isTrue);

    final hit = filterQuickReplies(items, query: '发票');
    expect(hit.length, 1);
    expect(hit.first.text.contains('发票'), isTrue);
  });

  test('QuickReplyStore persists add, update, and delete per user', () async {
    final store = QuickReplyStore(userId: 9001);
    await store.ensureLoaded();
    final initialCount = store.items.length;

    await store.addPhrase(category: '自定义', text: '测试常用语 123');
    expect(store.items.length, initialCount + 1);
    final added = store.items.first;
    expect(added.text, '测试常用语 123');
    expect(added.isBuiltin, isFalse);

    await store.updatePhrase(
      added.id,
      category: '审批',
      text: '已更新常用语 456',
    );
    expect(store.items.first.category, '审批');
    expect(store.items.first.text, '已更新常用语 456');

    final reloaded = QuickReplyStore(userId: 9001);
    await reloaded.ensureLoaded();
    expect(reloaded.items.first.text, '已更新常用语 456');

    await reloaded.deletePhrase(added.id);
    expect(reloaded.items.length, initialCount);

    final afterDeleteReload = QuickReplyStore(userId: 9001);
    await afterDeleteReload.ensureLoaded();
    expect(afterDeleteReload.items.any((p) => p.id == added.id), isFalse);
  });

  test('QuickReplyStore keeps list empty after deleting all phrases and restarting', () async {
    final store = QuickReplyStore(userId: 9002);
    await store.ensureLoaded();
    for (final p in List<QuickReplyPhrase>.from(store.items)) {
      await store.deletePhrase(p.id);
    }
    expect(store.items, isEmpty);

    final restarted = QuickReplyStore(userId: 9002);
    await restarted.ensureLoaded();
    expect(restarted.items, isEmpty);
  });
}
