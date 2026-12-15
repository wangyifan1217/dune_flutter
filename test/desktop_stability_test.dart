import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/chat/chat_media_cache.dart';
import 'package:dunes_app/features/chat/desktop_message_window.dart';
import 'package:dunes_app/features/conversation/chat_message_cache.dart';
import 'package:dunes_app/features/conversation/conversation_models.dart';
import 'package:dunes_app/features/conversation/conversation_service.dart';
import 'package:dunes_app/features/conversation/presence_refresh.dart';
import 'package:dunes_app/features/desktop/tray_icon_writer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

NativeChatMessage msg(int id) => NativeChatMessage(
  id: id,
  senderUserId: 1,
  senderName: 'a',
  kind: 'TEXT',
  bodyText: 'test',
  createdAt: null,
);

void main() {
  test('桌面连续加载80张原图后，缓存不超过48MB，后台收缩不影响已打开图片', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final first = await cachedChatMediaBytes(
        'probe0',
        () async => Uint8List(1 << 20),
      );
      first[0] = 123;
      for (int i = 1; i < 80; i++) {
        await cachedChatMediaBytes('probe$i', () async => Uint8List(1 << 20));
      }
      expect(chatMediaBytesCache.length, 48);
      trimDesktopChatMedia();
      expect(chatMediaBytesCache.length, 12);
      expect(first[0], 123);
    } finally {
      for (int i = 0; i < 80; i++) {
        invalidateChatMediaCache(objectKey: 'probe$i');
      }
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('托盘写入期间只保留最后一次切换', (tester) async {
    final pending = Completer<void>();
    final calls = <String>[];
    final writer = TrayIconWriter((path) async {
      calls.add(path);
      if (calls.length == 1) await pending.future;
    }, () {});
    final finished = writer.set('blank');
    await tester.pump();
    unawaited(writer.set('old'));
    unawaited(writer.set('main'));
    pending.complete();
    await finished;
    expect(calls, ['blank', 'main']);
    writer.dispose();
  });

  testWidgets('托盘异常只试三次，冷却后可恢复', (tester) async {
    int calls = 0, stops = 0;
    final writer = TrayIconWriter(
      (_) async {
        if (++calls <= 3) throw StateError('absent');
      },
      () {
        stops++;
      },
    );
    await writer.set('main');
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(stops, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 3);
    await writer.set('main');
    expect(calls, 4);
    writer.dispose();
  });
  testWidgets('托盘合并更新，超时后退出取消重试', (tester) async {
    final requests = <String>[];
    final pending = Completer<void>();
    final writer = TrayIconWriter((path) {
      requests.add(path);
      return pending.future;
    }, () {});
    unawaited(writer.set('main'));
    await tester.pump();
    unawaited(writer.set('blank'));
    await tester.pump(const Duration(milliseconds: 501));
    writer.dispose();
    pending.complete();
    await tester.pump(const Duration(minutes: 1));
    expect(requests, ['main']);
  });
  test('图片缓存限制总字节和数量，命中提升优先级', () async {
    final cache = ChatMediaCache<Uint8List>(3, 8, (b) => b.length);
    Future<Uint8List> load(String k, int size) =>
        cache.load(k, () async => Uint8List(size));
    await load('a', 4);
    await load('b', 4);
    await load('a', 4);
    await load('c', 4);
    expect(cache.entries.keys, ['a', 'c']);
    expect((await load('d', 10)).length, 10);
    expect(cache.entries.keys, ['a', 'c']);
    cache.trim(0);
    for (var i = 0; i < 10; i++) {
      await load('$i', 1);
    }
    expect(cache.entries.keys, ['7', '8', '9']);
  });
  test('并发下载复用，淘汰不取消，失败能重试', () async {
    final cache = ChatMediaCache<int>(1, 4, (n) => n);
    final pending = Completer<int>();
    final a = cache.load('x', () => pending.future);
    expect(identical(a, cache.load('x', () async => 0)), isTrue);
    cache.remove('x');
    await cache.load('x', () async => 1);
    pending.complete(9);
    expect(await a, 9);
    expect(await cache.entries['x'], 1);
    await expectLater(
      cache.load('y', () async => throw StateError('failed')),
      throwsStateError,
    );
    expect(await cache.load('y', () async => 2), 2);
  });
  testWidgets('在线状态突发事件合并，慢请求保留一次补刷，断开取消', (tester) async {
    final first = Completer<void>();
    int count = 0;
    final gate = PresenceRefresh(() async {
      if (++count == 1) await first.future;
    });
    for (int i = 0; i < 100; i++) {
      gate.schedule();
    }
    await tester.pump(const Duration(milliseconds: 351));
    expect(count, 1);
    for (int i = 0; i < 100; i++) {
      unawaited(gate.refresh());
    }
    first.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 351));
    expect(count, 2);
    gate.schedule();
    gate.close();
    await tester.pump(const Duration(seconds: 1));
    expect(count, 2);
  });
  test('聊天最新页有界，浏览历史时不丢行，会话缓存保留末尾80条', () {
    final rows = List.generate(600, (i) => msg(i + 1));
    final next = appendDesktopMessage(rows, msg(601), canRoll: true);
    expect(next.length, 480);
    expect(next.first.id, 122);
    expect(next.last.id, 601);
    expect(appendDesktopMessage(rows, msg(601), canRoll: false).length, 601);
    expect(rows.length, 600);
    final cache = ChatMessageCache.instance;
    cache.put(101, [...next, msg(-1)]);
    final cached = cache.peek(101)!;
    expect(cached.first.id, 522);
    expect(cached.last.id, 601);
    expect(cached.length, 80);
    cache.remove(101);
  });
  test('桌面大响应在后台解析并保持中文及顺序', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final body = jsonEncode({
        'success': true,
        'data': [
          {'id': 1, 'title': '会话甲', 'kind': 'GROUP'},
          {'id': 2, 'title': '会话乙', 'kind': 'GROUP'},
        ],
        'padding': 'x' * 300000,
      });
      final service = ConversationService(
        session: const AuthSession(
          phone: '',
          userId: 1,
          roles: [],
          apiBase: 'https://example.test/api/v1',
          token: 'test',
        ),
        client: MockClient(
          (_) async => http.Response.bytes(utf8.encode(body), 200),
        ),
      );
      final rows = await service.fetchConversations();
      expect(rows.map((e) => e.id), [1, 2]);
      expect(rows.first.title, '会话甲');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
