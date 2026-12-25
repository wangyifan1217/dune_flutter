import 'package:dunes_app/features/ai_workspace/turtle_dsh_tasks_api.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';

AuthSession _sess(int userId) => AuthSession(
  phone: '13900000$userId',
  userId: userId,
  token: 'tok-$userId',
  apiBase: 'https://dunes.example.com',
  roles: const ['USER'],
  turtleProModeAccess: true,
);

void main() {
  group('Phase 5 (A05) Event cursor, ACK retry, and delete-conversation cleanup', () {
    test('TurtleDshEventCursor enforces monotonic seq and drops stale events', () {
      final cursor = TurtleDshEventCursor(jobId: 'dsh_1', attemptId: 'att_1');
      final ev1 = const TurtleDshTaskEvent(
        jobId: 'dsh_1',
        attemptId: 'att_1',
        seq: 1,
        stateVersion: 1,
        type: 'task.queued',
        ts: 100,
      );
      final ev2 = const TurtleDshTaskEvent(
        jobId: 'dsh_1',
        attemptId: 'att_1',
        seq: 2,
        stateVersion: 2,
        type: 'task.running',
        ts: 200,
      );
      final staleAttempt = const TurtleDshTaskEvent(
        jobId: 'dsh_1',
        attemptId: 'att_0',
        seq: 99,
        stateVersion: 99,
        type: 'task.failed',
        ts: 300,
      );

      final batch1 = cursor.filterNewEvents([ev1, ev2, ev1, staleAttempt]);
      expect(batch1.length, 2);
      expect(cursor.lastSeq, 2);

      // Older snapshot must be rejected
      final oldSnap = const TurtleDshTaskRecord(
        jobId: 'dsh_1',
        attemptId: 'att_1',
        requestId: 'r1',
        preset: 'chat',
        phase: 'queued',
        stateVersion: 1,
        seq: 1,
        deliveryAck: false,
      );
      expect(cursor.acceptSnapshot(oldSnap), isFalse);

      // Newer snapshot accepted
      final newSnap = const TurtleDshTaskRecord(
        jobId: 'dsh_1',
        attemptId: 'att_1',
        requestId: 'r1',
        preset: 'chat',
        phase: 'pending_delivery',
        stateVersion: 3,
        seq: 3,
        deliveryAck: false,
      );
      expect(cursor.acceptSnapshot(newSnap), isTrue);
      expect(cursor.lastStateVersion, 3);
    });

    test('TurtleDshPendingAckQueue retries idempotently only for matching account', () async {
      final q = TurtleDshPendingAckQueue();
      final userA = _sess(10);
      final userB = _sess(20);
      q.enqueue(session: userA, jobId: 'dsh_a1', resultVersion: 1);
      expect(q.length, 1);

      final flushedByB = await q.flushForSession(userB, (_, __) async {});
      expect(flushedByB, 0);
      expect(q.length, 1);

      var attempts = 0;
      final flushedFail = await q.flushForSession(userA, (_, __) async {
        attempts++;
        throw Exception('offline');
      });
      expect(flushedFail, 0);
      expect(attempts, 1);
      expect(q.length, 1);

      final flushedOk = await q.flushForSession(userA, (_, __) async {});
      expect(flushedOk, 1);
      expect(q.length, 0);
    });

    test('TurtleDshCleanupQueue marks deleted conv and flushes body-free job IDs on reconnect', () async {
      final q = TurtleDshCleanupQueue();
      final userA = _sess(10);
      final userB = _sess(20);
      q.markConversationDeleted(
        session: userA,
        conversationId: 'conv_del_1',
        associatedJobIds: const ['dsh_a1', 'dsh_a2'],
      );
      expect(q.isConversationDeleted('conv_del_1'), isTrue);
      expect(q.pendingCount, 2);

      // Account B cannot flush Account A's cleanup markers
      expect(await q.flushForSession(userB, (_) async {}), 0);
      expect(q.pendingCount, 2);

      // Account A flushes all markers on reconnect
      final cleaned = <String>[];
      final count = await q.flushForSession(userA, (id) async => cleaned.add(id));
      expect(count, 2);
      expect(cleaned, containsAll(['dsh_a1', 'dsh_a2']));
      expect(q.pendingCount, 0);
    });
  });
}
