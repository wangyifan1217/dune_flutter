import 'dart:async';
import 'dart:convert';

import 'package:dunes_app/features/ai_workspace/dunes_meeting_mcp_engine.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/auth/auth_session_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AuthSession _session({int userId = 7, String token = 'token'}) => AuthSession(
  phone: '',
  userId: userId,
  token: token,
  apiBase: 'https://example.test/api/v1',
  roles: const [],
);

Future<Map> _call(
  DunesMeetingMcpEngine engine,
  String name,
  Map<String, dynamic> arguments,
) async {
  final response = await engine.handleMessage({
    'jsonrpc': '2.0',
    'id': 1,
    'method': 'tools/call',
    'params': {'name': name, 'arguments': arguments},
  }) as Map;
  return response['result'] as Map;
}

Map _data(Map result) =>
    jsonDecode((result['content'] as List).first['text'] as String) as Map;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AuthSessionCoordinator.instance.clear());

  test('search cursor advances only by returned evidence', () async {
    final session = _session();
    AuthSessionCoordinator.instance.bind(session);
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'data': [
            {'segmentId': 4, 'text': 'x' * 9500},
            {'segmentId': 5, 'text': 'y' * 9500},
          ],
        }),
        200,
      ),
    );
    final engine = DunesMeetingMcpEngine(
      originalSession: session,
      client: client,
    );
    final page = _data(
      await _call(engine, 'dunes_meetings_search', {
        'terms': ['项目'],
        'offset': 3,
        'limit': 8,
      }),
    );
    expect(page['returnedCount'], 1);
    expect(page['mayHaveMore'], true);
    expect(page['nextOffset'], 4);
    engine.close();
    client.close();
  });

  test(
    'permission check and accessible meetings do not force mineOnly',
    () async {
      final session = _session();
      AuthSessionCoordinator.instance.bind(session);
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/access-scope')) {
          return http.Response(
            '{"data":{"canViewOthers":true,"superviseAll":false}}',
            200,
          );
        }
        expect(request.url.queryParameters['mineOnly'], isNull);
        return http.Response(
          '{"data":{"content":[{"organizerUserId":12}]}}',
          200,
        );
      });
      final engine = DunesMeetingMcpEngine(
        originalSession: session,
        client: client,
      );
      expect(
        _data(
          await _call(engine, 'dunes_meetings_access', {}),
        )['canViewOthers'],
        true,
      );
      final result = _data(
        await _call(engine, 'dunes_meetings_list', {'scope': 'accessible'}),
      );
      expect(result['meetings'].single['organizerUserId'], 12);
      engine.close();
      client.close();
    },
  );

  test(
    'list uses the current user token and meeting supervision scope',
    () async {
      final session = _session();
      AuthSessionCoordinator.instance.bind(session);
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/ai/meeting-minutes');
        expect(request.url.queryParameters['scope'], 'supervise');
        expect(request.url.queryParameters['mineOnly'], 'true');
        expect(request.headers['Authorization'], 'Bearer token');
        return http.Response(
          jsonEncode({
            'data': {
              'content': [
                {'meetingId': 12, 'title': '项目会议', 'audioPlayUrl': 'private'},
              ],
              'total': 1,
              'page': 0,
              'size': 20,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final engine = DunesMeetingMcpEngine(
        originalSession: session,
        client: client,
      );
      final result = _data(await _call(engine, 'dunes_meetings_list', {}));
      expect((result['meetings'] as List).single['meetingId'], 12);
      expect(
        (result['meetings'] as List).single.containsKey('audioPlayUrl'),
        isFalse,
      );
      engine.close();
      client.close();
    },
  );

  test(
    'search and read use the permission-checked evidence endpoint',
    () async {
      final session = _session();
      AuthSessionCoordinator.instance.bind(session);
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/ai/meeting-minutes/evidence');
        final body = jsonDecode(request.body) as Map;
        expect(body['mineOnly'], isTrue);
        if (body.containsKey('terms')) {
          expect(body['terms'], ['项目']);
          return http.Response(
            jsonEncode({
              'data': [
                {'meetingId': 12, 'segmentId': 33, 'content': '讨论项目'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(body['meetingId'], 12);
        return http.Response(
          jsonEncode({
            'data': {
              'meetingId': 12,
              'summary': '摘要',
              'audioPlayUrl': 'private',
              'transcript': [
                {'text': '逐字记录'},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final engine = DunesMeetingMcpEngine(
        originalSession: session,
        client: client,
      );
      expect(
        (_data(
                  await _call(engine, 'dunes_meetings_search', {
                    'terms': ['项目'],
                  }),
                )['results']
                as List)
            .single['segmentId'],
        33,
      );
      final read = _data(
        await _call(engine, 'dunes_meetings_read', {'meeting_id': 12}),
      );
      expect(read['summary'], '摘要');
      expect(read.containsKey('audioPlayUrl'), isFalse);
      expect(read.containsKey('transcript'), isFalse);
      final transcript = _data(
        await _call(engine, 'dunes_meetings_read', {
          'meeting_id': 12,
          'include_transcript': true,
          'segment_id': 33,
        }),
      );
      expect(transcript['transcript'], isNotEmpty);
      engine.close();
      client.close();
    },
  );

  test('denied meeting and switched account do not expose data', () async {
    final session = _session();
    AuthSessionCoordinator.instance.bind(session);
    final pending = Completer<http.Response>();
    final client = MockClient((request) => pending.future);
    final engine = DunesMeetingMcpEngine(
      originalSession: session,
      client: client,
    );
    final future = _call(engine, 'dunes_meetings_read', {'meeting_id': 12});
    await Future<void>.delayed(Duration.zero);
    AuthSessionCoordinator.instance.bind(_session(userId: 8));
    pending.complete(
      http.Response(
        jsonEncode({
          'data': {'meetingId': 12, 'summary': 'private'},
        }),
        200,
      ),
    );
    expect((await future)['isError'], isTrue);
    expect(
      (await _call(engine, 'dunes_meetings_read', {
        'meeting_id': 12,
      }))['isError'],
      isTrue,
    );
    engine.close();
    client.close();
  });

  test('a denied meeting remains an error', () async {
    final session = _session();
    AuthSessionCoordinator.instance.bind(session);
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'data': {'allowed': false},
        }),
        200,
      ),
    );
    final engine = DunesMeetingMcpEngine(
      originalSession: session,
      client: client,
    );
    expect(
      (await _call(engine, 'dunes_meetings_read', {
        'meeting_id': 999,
      }))['isError'],
      isTrue,
    );
    engine.close();
    client.close();
  });

  test(
    'date filtering requires confirmation from the meeting service',
    () async {
      final session = _session();
      AuthSessionCoordinator.instance.bind(session);
      var acknowledge = false;
      final client = MockClient((request) async {
        expect(request.url.queryParameters['from'], '2026-12-01');
        return http.Response(
          jsonEncode({
            'data': {
              'content': [],
              if (acknowledge) 'filterFrom': '2026-12-01',
            },
          }),
          200,
        );
      });
      final engine = DunesMeetingMcpEngine(
        originalSession: session,
        client: client,
      );
      expect(
        (await _call(engine, 'dunes_meetings_list', {
          'from_date': '2026-12-01',
        }))['isError'],
        isTrue,
      );
      acknowledge = true;
      expect(
        (await _call(engine, 'dunes_meetings_list', {
          'from_date': '2026-12-01',
        }))['isError'],
        isFalse,
      );
      expect(
        (await _call(engine, 'dunes_meetings_list', {
          'from_date': '2026-02-30',
        }))['isError'],
        isTrue,
      );
      engine.close();
      client.close();
    },
  );
}
