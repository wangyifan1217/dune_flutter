import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../auth/auth_session.dart';

class QianjiChatService {
  QianjiChatService(this.session, {http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;
  final AuthSession session;
  final http.Client Function() _clientFactory;
  http.Client? _activeStreamClient;

  /// 中止当前正在进行的流式查询请求。
  void cancelActiveStream() {
    final client = _activeStreamClient;
    _activeStreamClient = null;
    client?.close();
  }
  Uri _uri(String path) => Uri.parse(
    '${session.apiBase.replaceAll(RegExp(r'/+$'), '')}/qianji/chat$path',
  );
  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
  };
  Future<dynamic> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final uri = _uri(path);
    // A contextual query may recheck the previous result, parse an intent and
    // call a board's detail endpoint before responding.
    final timeout = Duration(
      seconds: method == 'POST' && path.endsWith('/turns') ? 100 : 45,
    );
    final response = switch (method) {
      'GET' => await http.get(uri, headers: _headers).timeout(timeout),
      'DELETE' => await http.delete(uri, headers: _headers).timeout(timeout),
      _ =>
        await http
            .post(uri, headers: _headers, body: jsonEncode(body ?? {}))
            .timeout(timeout),
    };
    if (response.statusCode >= 400) {
      throw Exception(
        response.statusCode == 403 ? '当前没有饕的访问权限' : '服务暂不可用，请稍后重试',
      );
    }
    if (response.bodyBytes.isEmpty) return null;
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    return data is Map && data.containsKey('data') ? data['data'] : data;
  }

  Future<List<dynamic>> conversations({int offset = 0}) async =>
      (await _request('GET', '?offset=$offset') as List);
  Future<int> create() async =>
      ((await _request('POST', ''))['id'] as num).toInt();
  Future<void> delete(int id) async => _request('DELETE', '/$id');
  Future<List<dynamic>> turns(int id, {int? before}) async =>
      (await _request(
            'GET',
            '/$id/turns${before == null ? '' : '?before=$before'}',
          )
          as List);
  Future<Map<String, dynamic>> send(
    int id,
    String scope,
    String question,
  ) async => Map<String, dynamic>.from(
    await _request('POST', '/$id/turns', {'scope': scope, 'question': question})
        as Map,
  );

  /// Uses server-sent events when supported; older servers can still return
  /// the normal JSON response on the same request.
  Future<Map<String, dynamic>> sendStreaming(
    int id,
    String scope,
    String question, {
    required void Function(String) onProgress,
    required void Function(String, List<dynamic>) onDelta,
  }) async {
    final client = _clientFactory();
    _activeStreamClient = client;
    try {
      final request = http.Request('POST', _uri('/$id/turns'))
        ..headers.addAll({..._headers, 'Accept': 'text/event-stream'})
        ..body = jsonEncode({'scope': scope, 'question': question});
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 100));
      if (response.statusCode >= 400) {
        throw Exception(
          response.statusCode == 403 ? '当前没有饕的访问权限' : '服务暂不可用，请稍后重试',
        );
      }
      if (!(response.headers['content-type'] ?? '').contains(
        'text/event-stream',
      )) {
        final text = await response.stream
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 100));
        final envelope = jsonDecode(text);
        final data = envelope is Map && envelope.containsKey('data')
            ? envelope['data']
            : envelope;
        return Map<String, dynamic>.from(data as Map);
      }
      String event = '';
      final dataLines = <String>[];
      Map<String, dynamic>? result;
      void flushEvent() {
        if (dataLines.isEmpty) {
          event = '';
          return;
        }
        final raw = dataLines.join('\n');
        final currentEvent = event;
        event = '';
        dataLines.clear();
        dynamic data;
        try {
          data = jsonDecode(raw);
        } catch (_) {
          return;
        }
        if (currentEvent == 'progress' && data is Map) {
          onProgress('${data['message'] ?? ''}');
        }
        if (currentEvent == 'delta' && data is Map) {
          onDelta(
            '${data['text'] ?? ''}',
            data['meetingSources'] is List
                ? data['meetingSources'] as List
                : const [],
          );
        }
        if (currentEvent == 'done' && data is Map) {
          result = Map<String, dynamic>.from(data);
        }
        if (currentEvent == 'error') {
          throw Exception(
            data is Map ? '${data['message'] ?? '处理失败'}' : '处理失败',
          );
        }
      }

      await for (final line
          in response.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .timeout(const Duration(seconds: 100))) {
        if (line.isEmpty) {
          flushEvent();
        } else if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.add(line.substring(5).trimLeft());
        }
      }
      flushEvent();
      final out = result;
      if (out == null) throw Exception('连接中断，未收到完整结果');
      return out;
    } finally {
      if (_activeStreamClient == client) {
        _activeStreamClient = null;
      }
      client.close();
    }
  }

  /// 回答有没有帮助（后端记日志）。
  Future<void> feedback(
    int conversationId,
    int turnId,
    bool helpful, {
    String comment = '',
  }) async => _request('POST', '/$conversationId/turns/feedback', {
    'turnId': turnId,
    'helpful': helpful,
    if (comment.isNotEmpty) 'comment': comment,
  });

  Future<Uint8List> exportTurn(int conversationId, int turnId) async {
    final uri = _uri('/$conversationId/turns/export?turnId=$turnId');
    final response = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 90));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        response.statusCode == 403
            ? '当前没有查看该查询结果的权限'
            : '无法生成 Excel，请确认这轮查询包含明细数据',
      );
    }
    return response.bodyBytes;
  }
}
