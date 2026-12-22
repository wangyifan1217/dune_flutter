import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';

class TurtleMacModelException implements Exception {
  const TurtleMacModelException(this.message);
  final String message;

  @override
  String toString() => message;
}

class TurtleMacModelInfo {
  const TurtleMacModelInfo({
    required this.id,
    required this.label,
    required this.enabled,
    required this.authorized,
    required this.available,
  });

  final String id;
  final String label;
  final bool enabled;
  final bool authorized;
  final bool available;

  factory TurtleMacModelInfo.fromJson(Map<String, dynamic> json) {
    return TurtleMacModelInfo(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      enabled: json['enabled'] == true,
      authorized: json['authorized'] == true,
      available: json['available'] == true,
    );
  }
}

class TurtleMacInputFile {
  const TurtleMacInputFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'contentBase64': base64Encode(bytes),
  };
}

class TurtleMacArtifact {
  const TurtleMacArtifact({
    required this.name,
    required this.size,
    required this.contentType,
    required this.sha256,
    required this.downloadPath,
  });

  final String name;
  final int size;
  final String contentType;
  final String sha256;
  final String downloadPath;

  factory TurtleMacArtifact.fromJson(Map<String, dynamic> json) {
    return TurtleMacArtifact(
      name: (json['name'] ?? '').toString(),
      size: (json['size'] as num?)?.toInt() ?? 0,
      contentType: (json['contentType'] ?? 'application/octet-stream')
          .toString(),
      sha256: (json['sha256'] ?? '').toString(),
      downloadPath: (json['downloadPath'] ?? '').toString(),
    );
  }
}

class TurtleMacRunResult {
  const TurtleMacRunResult({
    required this.taskId,
    required this.model,
    required this.text,
    required this.files,
    required this.durationMs,
    required this.exitCode,
  });

  final String taskId;
  final String model;
  final String text;
  final List<TurtleMacArtifact> files;
  final int durationMs;
  final int exitCode;

  factory TurtleMacRunResult.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    final parsedFiles = rawFiles is List
        ? rawFiles
              .whereType<Map<String, dynamic>>()
              .map(TurtleMacArtifact.fromJson)
              .toList(growable: false)
        : const <TurtleMacArtifact>[];
    return TurtleMacRunResult(
      taskId: (json['taskId'] ?? '').toString(),
      model: (json['model'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
      files: parsedFiles,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      exitCode: (json['exitCode'] as num?)?.toInt() ?? 0,
    );
  }
}

class TurtleMacModelApi {
  TurtleMacModelApi(this.session);

  final AuthSession session;

  String get _base => session.apiBase.replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => <String, String>{
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
  };

  Future<({bool configured, List<TurtleMacModelInfo> models})>
  listModels() async {
    final uri = Uri.parse('$_base/conversations/turtle/mac-models');
    final resp = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = _decodeJsonMap(resp.bodyBytes);
    if (resp.statusCode != 200) {
      throw TurtleMacModelException(_errorText(body, resp.statusCode));
    }
    final raw = body['models'];
    final models = raw is List
        ? raw
              .whereType<Map<String, dynamic>>()
              .map(TurtleMacModelInfo.fromJson)
              .toList(growable: false)
        : const <TurtleMacModelInfo>[];
    return (configured: body['configured'] == true, models: models);
  }

  Future<TurtleMacRunResult> runTask({
    required String model,
    required String prompt,
    List<TurtleMacInputFile> files = const <TurtleMacInputFile>[],
    int timeoutSec = 180,
  }) async {
    final uri = Uri.parse('$_base/conversations/turtle/mac-models/run');
    final payload = <String, dynamic>{
      'model': model,
      'prompt': prompt,
      if (files.isNotEmpty) 'files': files.map((f) => f.toJson()).toList(),
      'timeoutSec': timeoutSec,
    };
    final resp = await http
        .post(uri, headers: _headers, body: jsonEncode(payload))
        .timeout(Duration(seconds: timeoutSec + 30));
    final body = _decodeJsonMap(resp.bodyBytes);
    if (resp.statusCode != 200) {
      throw TurtleMacModelException(_errorText(body, resp.statusCode));
    }
    return TurtleMacRunResult.fromJson(body);
  }

  Future<Uint8List> downloadArtifact(TurtleMacArtifact artifact) async {
    final path = artifact.downloadPath.startsWith('/')
        ? artifact.downloadPath
        : '/${artifact.downloadPath}';
    final uri = Uri.parse('$_base$path');
    final resp = await http
        .get(uri, headers: <String, String>{'Authorization': 'Bearer ${session.token}'})
        .timeout(const Duration(seconds: 60));
    if (resp.statusCode != 200) {
      final body = _decodeJsonMap(resp.bodyBytes);
      throw TurtleMacModelException(_errorText(body, resp.statusCode));
    }
    return resp.bodyBytes;
  }

  Future<({Uint8List bytes, String contentType})> downloadTaskFile({
    required String taskId,
    required String name,
  }) async {
    final segments = name.split('/').map(Uri.encodeComponent).join('/');
    final uri = Uri.parse(
      '$_base/conversations/turtle/mac-models/tasks/${Uri.encodeComponent(taskId)}/files/$segments',
    );
    final resp = await http
        .get(
          uri,
          headers: <String, String>{'Authorization': 'Bearer ${session.token}'},
        )
        .timeout(const Duration(seconds: 60));
    if (resp.statusCode != 200) {
      final body = _decodeJsonMap(resp.bodyBytes);
      throw TurtleMacModelException(_errorText(body, resp.statusCode));
    }
    final ct = (resp.headers['content-type'] ?? 'application/octet-stream')
        .split(';')
        .first
        .trim();
    return (
      bytes: resp.bodyBytes,
      contentType: ct.isEmpty ? 'application/octet-stream' : ct,
    );
  }

  Future<void> cleanupTask(String taskId) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/mac-models/tasks/${Uri.encodeComponent(taskId)}',
    );
    await http
        .delete(uri, headers: _headers)
        .timeout(const Duration(seconds: 10));
  }

  static Map<String, dynamic> _decodeJsonMap(Uint8List bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const <String, dynamic>{};
  }

  static String _errorText(Map<String, dynamic> body, int statusCode) {
    final msg = (body['error'] ?? body['message'] ?? '').toString().trim();
    if (msg.isNotEmpty) return msg;
    if (statusCode == 403) return '当前账号未授权使用该模型';
    if (statusCode == 503) return '本机隔离执行服务未启用或不可达';
    return '请求失败（HTTP $statusCode）';
  }
}
