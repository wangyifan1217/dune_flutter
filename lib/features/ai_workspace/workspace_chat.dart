import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session.dart';
import '../nova/native_nova_service.dart';

class WorkspaceTurn {
  WorkspaceTurn({required this.role, required this.text});
  final String role;
  String text;
  Map<String, dynamic> toJson() => {'role': role, 'text': text};
  factory WorkspaceTurn.fromJson(Map<String, dynamic> json) => WorkspaceTurn(
    role: json['role']?.toString() ?? '',
    text: json['text']?.toString() ?? '',
  );
}

class WorkspaceConversation {
  WorkspaceConversation({
    required this.id,
    required this.title,
    required this.turns,
  });
  final String id;
  String title;
  final List<WorkspaceTurn> turns;
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'turns': turns.map((t) => t.toJson()).toList(),
  };
  factory WorkspaceConversation.fromJson(Map<String, dynamic> json) =>
      WorkspaceConversation(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '新对话',
        turns: (json['turns'] as List? ?? [])
            .whereType<Map>()
            .map((t) => WorkspaceTurn.fromJson(Map<String, dynamic>.from(t)))
            .toList(),
      );
}

/// Local storage uses a separate namespace per server and user.
class WorkspaceStore {
  WorkspaceStore(AuthSession session)
    : _key =
          'independent_ai_workspace_v1_${session.userId}_${base64Url.encode(utf8.encode(session.apiBase))}';
  final String _key;
  Future<List<WorkspaceConversation>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    final data = jsonDecode(raw);
    if (data is! List) throw const FormatException('会话数据格式异常');
    return data
        .whereType<Map>()
        .map(
          (e) => WorkspaceConversation.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList();
  }

  Future<void> save(List<WorkspaceConversation> conversations) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(_key, jsonEncode(conversations));
    if (!saved) throw StateError('会话保存失败');
  }
}

/// Uses the signed-in user's model credentials; never opens a Nova session or
/// sends a Nova session identifier, so old messages cannot enter the request.
class WorkspaceChatClient {
  WorkspaceChatClient(AuthSession session)
    : _credentials = NativeNovaService(session: session);
  final NativeNovaService _credentials;
  http.Client? _active;
  int _epoch = 0;
  String get defaultModel => _credentials.selectedModel;
  List<String> get models => _credentials.availableChatModels;
  void cancel() {
    _epoch++;
    _active?.close();
    _active = null;
  }

  Stream<String> send({
    required String model,
    required List<WorkspaceTurn> turns,
  }) async* {
    final epoch = _epoch;
    final readiness = await _credentials.checkReadiness();
    if (epoch != _epoch) return;
    if (!readiness.ready) throw StateError(readiness.message ?? '模型服务未就绪');
    final client = http.Client();
    _active = client;
    try {
      final request = http.Request(
        'POST',
        Uri.parse('${_credentials.novaBase}/v1/chat/completions'),
      );
      request.headers.addAll(
        _credentials.novaHeaders({
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream',
        }),
      );
      request.body = jsonEncode({
        'model': model,
        'stream': true,
        if (_credentials.novaBizUserId.trim().isNotEmpty)
          'user': _credentials.novaBizUserId.trim(),
        'messages': turns
            .where((t) => t.text.trim().isNotEmpty)
            .map((t) => {'role': t.role, 'content': t.text})
            .toList(),
      });
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('模型请求失败（HTTP ${response.statusCode}）');
      }
      await for (final line
          in response.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;
        final chunk = workspaceTextFromSse(payload);
        if (chunk.isNotEmpty) yield chunk;
      }
    } finally {
      client.close();
      if (identical(_active, client)) _active = null;
    }
  }
}

String workspaceTextFromSse(String payload) {
  final json = jsonDecode(payload);
  if (json is! Map) return '';
  if (json['error'] != null) throw StateError('模型返回错误');
  final choices = json['choices'];
  if (choices is! List || choices.isEmpty || choices.first is! Map) return '';
  final delta = (choices.first as Map)['delta'];
  return delta is Map && delta['content'] is String
      ? delta['content'] as String
      : '';
}
