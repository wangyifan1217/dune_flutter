import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';

class TurtleJobUnavailable implements Exception {
  const TurtleJobUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

class TurtleJobApi {
  TurtleJobApi(this.session, this.id);
  final AuthSession session;
  final String id;
  static String newId() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Uri get uri => Uri.parse(
    '${session.apiBase.replaceAll(RegExp(r"/+$"), "")}/conversations/turtle/jobs/$id',
  );
  Map<String, String> get headers => {
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
  };

  Future<bool> signal(String method) async {
    final client = http.Client();
    try {
      final response = await client
          .send(http.Request(method, uri)..headers.addAll(headers))
          .timeout(const Duration(seconds: 6));
      await response.stream.drain().timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>?> status() async {
    final response = await http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 404) return null;
    _check(response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  void _check(int code) {
    if (code == 401 || code == 403)
      throw const TurtleJobUnavailable('请重新登录或检查 Turtle 权限');
    if (code >= 400 && code < 500 && code != 429)
      throw const TurtleJobUnavailable('后台分析未受理，请检查服务版本后重试');
    if (code != 200) throw http.ClientException('任务连接中断');
  }

  Completer<Map<String, dynamic>>? _foreground;
  Future<void> resume() async {
    final pending = _foreground;
    if (pending == null || pending.isCompleted) return;
    try {
      final ev = await status();
      if (ev != null &&
          ev['state'] != 'running' &&
          identical(pending, _foreground) &&
          !pending.isCompleted)
        pending.complete(ev);
    } catch (_) {
      /* the stream or the reconnect loop still owns the request */
    }
  }

  Future<Map<String, dynamic>> start(
    http.Client client,
    Map<String, dynamic> payload,
    void Function(String, String) onDelta,
    bool Function() stopped,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    _foreground = pending;
    try {
      return await Future.any([
        pending.future,
        _stream(
          client,
          payload,
          onDelta,
          () => stopped() || pending.isCompleted,
        ),
      ]);
    } finally {
      _foreground = null;
    }
  }

  Future<Map<String, dynamic>> _stream(
    http.Client client,
    Map<String, dynamic> payload,
    void Function(String, String) onDelta,
    bool Function() stopped,
  ) async {
    final body = jsonEncode(payload);
    var submitted = false;
    final elapsed = Stopwatch()..start();
    for (int attempt = 0; attempt < 2 && !submitted; attempt++) {
      if (stopped()) break;
      try {
        final req = http.Request('POST', uri)
          ..headers.addAll(headers)
          ..body = body;
        final res = await client.send(req).timeout(const Duration(seconds: 18));
        _check(res.statusCode);
        submitted = true;
        final text = StringBuffer();
        int? paint;
        final lines = res.stream
            .timeout(const Duration(seconds: 90))
            .transform(utf8.decoder)
            .transform(const LineSplitter());
        await for (final line in lines) {
          if (stopped()) break;
          if (line.trim().isEmpty) continue;
          Map<String, dynamic> ev;
          try {
            final decoded = jsonDecode(line);
            if (decoded is! Map<String, dynamic>) continue;
            ev = decoded;
          } catch (_) {
            continue;
          }
          if (ev['heartbeat'] == true) continue;
          if (ev['state'] != null && ev['state'] != 'running') {
            // Publish the committed snapshot before waiting for HTTP subscription teardown.
            final pending = _foreground;
            if (pending != null && !pending.isCompleted) pending.complete(ev);
            return ev;
          }
          if (ev['status'] is String) {
            text.clear();
            paint = null;
            onDelta('', ev['status']);
          }
          if (ev['delta'] is String) {
            text.write(ev['delta']);
            final now = elapsed.elapsedMilliseconds;
            if (paint == null || now - paint >= 65) {
              paint = now;
              onDelta(text.toString(), '');
            }
          }
        }
      } on TurtleJobUnavailable {
        rethrow;
      } catch (_) {
        if (!submitted)
          await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (!stopped()) onDelta('', '正在恢复后台分析…');
    // Never create a new task on reconnect. The final snapshot replaces partial text.
    var delay = 1;
    while (!stopped() && elapsed.elapsed < const Duration(minutes: 5)) {
      try {
        final ev = await status();
        if (ev == null && elapsed.elapsed > const Duration(seconds: 20))
          throw const TurtleJobUnavailable('任务未受理，请重试');
        if (ev != null && ev['state'] != 'running') return ev;
      } on TurtleJobUnavailable {
        rethrow;
      } catch (_) {}
      await Future<void>.delayed(Duration(seconds: delay));
      delay = min(delay + 1, 5);
    }
    throw TimeoutException('稍后恢复后台分析');
  }
}
