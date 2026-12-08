import 'dart:async';
import 'dart:convert';

import 'package:dunes_app/features/ai_workspace/dunes_lighthouse_mcp_engine.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/auth/auth_session_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AuthSession session(int id) => AuthSession(
  phone: '',
  userId: id,
  token: 'token$id',
  apiBase: 'https://example.test/api/v1',
  roles: const [],
);
Future<Map> call(
  DunesLighthouseMcpEngine e, [
  Map<String, dynamic> args = const {
    'tab': 'product',
    'period': 'month',
    'date': '2026-02-14',
  },
]) async {
  final r = await e.handleMessage({
    'jsonrpc': '2.0',
    'id': 1,
    'method': 'tools/call',
    'params': {'name': 'dunes_lighthouse_sales', 'arguments': args},
  }) as Map;
  return r['result'] as Map;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AuthSessionCoordinator.instance.clear());
  test('uses session and strips unapproved fields', () async {
    final s = session(7);
    AuthSessionCoordinator.instance.bind(s);
    final client = MockClient((r) async {
      expect(r.headers['Authorization'], 'Bearer token7');
      expect(r.url.path, '/api/v1/lighthouse/turtle/sales');
      expect(r.url.queryParameters['offset'], '0');
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'tab': 'product',
            'period': 'month',
            'referenceDate': '2026-02-14',
            'metric': 'sales',
            'periodWindow': '02.01–02.14',
            'startDate': '2026-02-01',
            'endDate': '2026-02-14',
            'offset': 0,
            'total': 1,
            'truncated': false,
            'stale': false,
            'unit': '元',
            'definition': '下单张数 × 面值',
            'secret': 123,
            'rows': [
              {'name': 'A', 'group': 'G', 'sales': 1, 'profit': 99},
            ],
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final engine = DunesLighthouseMcpEngine(originalSession: s, client: client);
    final result = await call(engine);
    expect(result['isError'], false);
    final text = result['content'][0]['text'] as String;
    expect(text, isNot(contains('profit')));
    expect(text, isNot(contains('secret')));
    expect(text, contains('sales'));
    engine.close();
    client.close();
  });
  test('denies forbidden and invalid input', () async {
    final s = session(7);
    AuthSessionCoordinator.instance.bind(s);
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('', 403);
    });
    final engine = DunesLighthouseMcpEngine(originalSession: s, client: client);
    expect((await call(engine))['isError'], true);
    expect(
      (await call(engine, {
        'tab': 'product',
        'period': 'day',
        'date': '2026-02-30',
      }))['isError'],
      true,
    );
    expect(requests, 1);
    engine.close();
    client.close();
  });
  test(
    'passes pagination and returns the next offset and actual dates',
    () async {
      final s = session(7);
      AuthSessionCoordinator.instance.bind(s);
      final client = MockClient((r) async {
        expect(r.url.queryParameters['offset'], '100');
        expect(r.url.queryParameters['snapshot'], 'a' * 64);
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'tab': 'channel',
              'period': 'year',
              'referenceDate': '2026-02-14',
              'startDate': '2026-01-01',
              'endDate': '2026-12-31',
              'metric': 'sales',
              'periodWindow': '2026',
              'stale': false,
              'unit': '元',
              'definition': '下单张数 × 面值',
              'offset': 100,
              'total': 101,
              'truncated': false,
              'snapshot': 'a' * 64,
              'rows': [
                {'name': 'A', 'group': 'G', 'sales': 1},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final engine = DunesLighthouseMcpEngine(
        originalSession: s,
        client: client,
      );
      final result = await call(engine, {
        'tab': 'channel',
        'period': 'year',
        'date': '2026-02-14',
        'offset': 100,
        'snapshot': 'a' * 64,
      });
      final data = jsonDecode(result['content'][0]['text'] as String) as Map;
      expect(data['total'], 101);
      expect(data['endDate'], '2026-12-31');
      expect(
        (await call(engine, {
          'tab': 'channel',
          'period': 'year',
          'date': '2026-02-14',
          'offset': -1,
        }))['isError'],
        true,
      );
      engine.close();
      client.close();
    },
  );
  test('rejects inconsistent pagination metadata', () async {
    final s = session(7);
    AuthSessionCoordinator.instance.bind(s);
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'tab': 'product',
            'period': 'month',
            'referenceDate': '2026-02-14',
            'metric': 'sales',
            'startDate': '2026-02-01',
            'endDate': '2026-02-14',
            'periodWindow': '02.01-02.14',
            'unit': '元',
            'definition': '下单张数 × 面值',
            'offset': 0,
            'total': 2,
            'truncated': false,
            'stale': false,
            'rows': [
              {'name': 'A', 'group': 'G', 'sales': 1},
            ],
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final engine = DunesLighthouseMcpEngine(originalSession: s, client: client);
    expect((await call(engine))['isError'], true);
    engine.close();
    client.close();
  });
  test('reports changed data and missing page token', () async {
    final s = session(7);
    AuthSessionCoordinator.instance.bind(s);
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('', 409);
    });
    final engine = DunesLighthouseMcpEngine(originalSession: s, client: client);
    final args = <String, dynamic>{
      'tab': 'product',
      'period': 'day',
      'date': '2026-02-14',
      'offset': 100,
    };
    expect((await call(engine, args))['isError'], true);
    expect(calls, 0);
    args['snapshot'] = 'a' * 64;
    final result = await call(engine, args);
    expect(result['isError'], true);
    expect(result['content'][0]['text'], contains('重新查询'));
    expect(calls, 1);
    engine.close();
    client.close();
  });
  test('discards result when account changes during request', () async {
    final s = session(7);
    AuthSessionCoordinator.instance.bind(s);
    final started = Completer<void>();
    final finish = Completer<http.Response>();
    final client = MockClient((_) {
      started.complete();
      return finish.future;
    });
    final engine = DunesLighthouseMcpEngine(originalSession: s, client: client);
    final pending = call(engine);
    await started.future;
    AuthSessionCoordinator.instance.bind(session(8));
    finish.complete(http.Response('{}', 200));
    expect((await pending)['isError'], true);
    engine.close();
    client.close();
  });
}
