import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';

class _ProgressMultipartRequest extends http.MultipartRequest {
  _ProgressMultipartRequest(super.method, super.url, {this.onProgress});

  final void Function(double progress)? onProgress;

  @override
  http.ByteStream finalize() {
    final byteStream = super.finalize();
    final cb = onProgress;
    if (cb == null) return byteStream;
    final total = contentLength;
    var sent = 0;
    final transformer = StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleData: (data, sink) {
        sent += data.length;
        if (total > 0) {
          cb((sent / total).clamp(0.0, 1.0));
        }
        sink.add(data);
      },
    );
    return http.ByteStream(byteStream.transform(transformer));
  }
}

class TurtlePptJobException implements Exception {
  const TurtlePptJobException(this.message);
  final String message;

  @override
  String toString() => message;
}

class TurtlePptJobAccess {
  const TurtlePptJobAccess({
    required this.enabled,
    required this.configured,
    required this.allowed,
  });

  final bool enabled;
  final bool configured;
  final bool allowed;

  factory TurtlePptJobAccess.fromJson(Map<String, dynamic> json) =>
      TurtlePptJobAccess(
        enabled: json['enabled'] == true,
        configured: json['configured'] == true,
        allowed: json['allowed'] == true,
      );
}

class TurtlePptJob {
  const TurtlePptJob({
    required this.jobId,
    required this.status,
    required this.step,
    this.error = '',
    this.fileName = '',
    this.storedName = '',
    this.previewName = '',
    this.size = 0,
    this.sha256 = '',
    this.touchedPages = const <int>[],
    this.summary,
    this.diff,
    this.queuePosition = 0,
    this.elapsedMs = 0,
    this.repairRound = 0,
    this.version = 1,
    this.parentJobId = '',
    this.capability = 'ppt_edit',
    this.skill = 'ppt-master',
    this.kbScope = 'authorized',
    this.evidenceCount = 0,
    this.evidenceRefs = const <String>[],
    this.sourceFileName = '',
    this.instruction = '',
    this.createdAt = '',
    this.canRetry = false,
    this.retryCount = 0,
  });

  final String jobId;
  final String status;
  final String step;
  final String error;
  final String fileName;
  final String storedName;
  final String previewName;
  final int size;
  final String sha256;
  final List<int> touchedPages;
  final Map<String, dynamic>? summary;
  final Map<String, dynamic>? diff;
  final int queuePosition;
  final int elapsedMs;
  final int repairRound;
  final int version;
  final String parentJobId;
  final String capability;
  final String skill;
  final String kbScope;
  final int evidenceCount;
  final List<String> evidenceRefs;
  final String sourceFileName;
  final String instruction;
  final String createdAt;
  final bool canRetry;
  final int retryCount;

  bool get isTerminal =>
      status == 'succeeded' || status == 'failed' || status == 'cancelled';
  bool get isSucceeded => status == 'succeeded' && storedName.isNotEmpty;
  bool get hasPreview => isSucceeded && previewName.isNotEmpty;

  factory TurtlePptJob.fromJson(Map<String, dynamic> json) {
    final res = json['result'] is Map
        ? Map<String, dynamic>.from(json['result'] as Map)
        : const <String, dynamic>{};
    final src = json['source'] is Map
        ? Map<String, dynamic>.from(json['source'] as Map)
        : const <String, dynamic>{};
    final pagesRaw = res['touched_pages'];
    final pages = pagesRaw is List
        ? pagesRaw
              .map((e) => int.tryParse(e.toString()))
              .whereType<int>()
              .toList(growable: false)
        : const <int>[];
    final evidenceRaw = json['evidence'];
    final evCount = (json['evidence_count'] as num?)?.toInt() ??
        (evidenceRaw is List ? evidenceRaw.length : 0);
    final evRefs = <String>[];
    if (evidenceRaw is List) {
      final seen = <String>{};
      for (final item in evidenceRaw) {
        if (item is Map) {
          final ref = (item['source_ref'] ?? '').toString().trim();
          if (ref.isNotEmpty && seen.add(ref)) {
            evRefs.add(ref);
          }
        }
      }
    }
    return TurtlePptJob(
      jobId: (json['job_id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      step: (json['step'] ?? '').toString(),
      error: (json['error'] ?? '').toString(),
      fileName: (res['file_name'] ?? '').toString(),
      storedName: (res['stored_name'] ?? '').toString(),
      previewName: (res['preview_name'] ?? '').toString(),
      size: (res['size'] as num?)?.toInt() ?? 0,
      sha256: (res['sha256'] ?? '').toString(),
      touchedPages: pages,
      summary: json['summary'] is Map
          ? Map<String, dynamic>.from(json['summary'] as Map)
          : null,
      diff: json['diff'] is Map
          ? Map<String, dynamic>.from(json['diff'] as Map)
          : null,
      queuePosition: (json['queue_position'] as num?)?.toInt() ?? 0,
      elapsedMs: (json['elapsed_ms'] as num?)?.toInt() ?? 0,
      repairRound: (json['repair_round'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 1,
      parentJobId: (json['parent_job_id'] ?? '').toString(),
      capability: (json['capability'] ?? 'ppt_edit').toString(),
      skill: (json['skill'] ?? 'ppt-master').toString(),
      kbScope: (json['kb_scope'] ?? 'authorized').toString(),
      evidenceCount: evCount,
      evidenceRefs: evRefs,
      sourceFileName: (src['file_name'] ?? '').toString(),
      instruction: (json['instruction'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      canRetry: json['can_retry'] == true,
      retryCount: (json['retry_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class TurtleProCapability {
  const TurtleProCapability({
    required this.id,
    required this.title,
    required this.description,
    required this.engine,
    required this.enabled,
    this.comingSoon = false,
  });

  final String id;
  final String title;
  final String description;
  final String engine;
  final bool enabled;
  final bool comingSoon;

  factory TurtleProCapability.fromJson(Map<String, dynamic> json) =>
      TurtleProCapability(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        engine: (json['engine'] ?? '').toString(),
        enabled: json['enabled'] == true,
        comingSoon: json['comingSoon'] == true,
      );
}

class TurtleProKBScope {
  const TurtleProKBScope({
    required this.id,
    required this.title,
    required this.description,
    required this.available,
  });

  final String id;
  final String title;
  final String description;
  final bool available;

  factory TurtleProKBScope.fromJson(Map<String, dynamic> json) =>
      TurtleProKBScope(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        available: json['available'] == true,
      );
}

class TurtleProSkill {
  const TurtleProSkill({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
  });

  final String id;
  final String title;
  final String description;
  final String category;

  factory TurtleProSkill.fromJson(Map<String, dynamic> json) => TurtleProSkill(
    id: (json['id'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    description: (json['description'] ?? '').toString(),
    category: (json['category'] ?? '').toString(),
  );
}

class TurtleProCatalog {
  const TurtleProCatalog({
    required this.enabled,
    required this.configured,
    required this.allowed,
    required this.hasProAccess,
    required this.capabilities,
    required this.kbScopes,
    required this.skills,
  });

  final bool enabled;
  final bool configured;
  final bool allowed;
  final bool hasProAccess;
  final List<TurtleProCapability> capabilities;
  final List<TurtleProKBScope> kbScopes;
  final List<TurtleProSkill> skills;

  factory TurtleProCatalog.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(
      dynamic raw,
      T Function(Map<String, dynamic>) builder,
    ) {
      if (raw is! List) return <T>[];
      return raw
          .whereType<Map>()
          .map((e) => builder(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }

    return TurtleProCatalog(
      enabled: json['enabled'] == true,
      configured: json['configured'] == true,
      allowed: json['allowed'] == true,
      hasProAccess: json['hasProAccess'] == true,
      capabilities: parseList(json['capabilities'], TurtleProCapability.fromJson),
      kbScopes: parseList(json['kbScopes'], TurtleProKBScope.fromJson),
      skills: parseList(json['skills'], TurtleProSkill.fromJson),
    );
  }
}

/// Client for the DSH-backed asynchronous PPT partial-edit pilot.
class TurtlePptJobsApi {
  TurtlePptJobsApi(this.session);

  final AuthSession session;

  String get _base => session.apiBase.replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => <String, String>{
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
  };

  Future<TurtleProCatalog> fetchProCatalog() async {
    final uri = Uri.parse('$_base/conversations/turtle/pro/catalog');
    final resp = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    final data = _decodeMap(resp.bodyBytes);
    final payload = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;
    return TurtleProCatalog.fromJson(payload);
  }

  Future<TurtlePptJobAccess> checkAccess() async {
    final uri = Uri.parse('$_base/conversations/turtle/ppt-jobs/access');
    final resp = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    final data = _decodeMap(resp.bodyBytes);
    final payload = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;
    return TurtlePptJobAccess.fromJson(payload);
  }

  Future<List<TurtlePptJob>> listJobs({int limit = 20}) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/ppt-jobs?limit=${limit.clamp(1, 50)}',
    );
    final resp = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    final data = _decodeMap(resp.bodyBytes);
    final raw = data['jobs'];
    if (raw is! List) return const <TurtlePptJob>[];
    return raw
        .whereType<Map>()
        .map((e) => TurtlePptJob.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<TurtlePptJob> submitJob({
    String? sourceFileName,
    Uint8List? sourceBytes,
    String parentJobId = '',
    required String instruction,
    String capability = 'ppt_edit',
    String skill = 'ppt-master',
    String kbScope = 'authorized',
    bool useKbEvidence = false,
    String kbQuery = '',
    bool useWebSearch = false,
    String webQuery = '',
    List<int> scopePages = const <int>[],
    List<Map<String, dynamic>> operations = const <Map<String, dynamic>>[],
    List<({String name, Uint8List bytes})> assets = const [],
    List<Map<String, dynamic>> evidence = const <Map<String, dynamic>>[],
    ({String name, Uint8List bytes})? styleReference,
    String idempotencyKey = '',
    void Function(double progress)? onUploadProgress,
  }) async {
    final uri = Uri.parse('$_base/conversations/turtle/ppt-jobs');
    final meta = <String, dynamic>{
      if (sourceFileName != null && sourceFileName.isNotEmpty)
        'sourceFileName': sourceFileName,
      if (parentJobId.isNotEmpty) 'parentJobId': parentJobId,
      'instruction': instruction,
      'capability': capability,
      'skill': skill,
      'kbScope': kbScope,
      if (useKbEvidence) 'useKbEvidence': true,
      if (kbQuery.isNotEmpty) 'kbQuery': kbQuery,
      if (useWebSearch) 'useWebSearch': true,
      if (webQuery.isNotEmpty) 'webQuery': webQuery,
      if (scopePages.isNotEmpty) 'scopePages': scopePages,
      if (operations.isNotEmpty) 'operations': operations,
      if (evidence.isNotEmpty) 'evidence': evidence,
      if (idempotencyKey.isNotEmpty) 'idempotencyKey': idempotencyKey,
    };

    final req = _ProgressMultipartRequest(
      'POST',
      uri,
      onProgress: onUploadProgress,
    );
    req.headers['Authorization'] = 'Bearer ${session.token}';
    req.fields['payload'] = jsonEncode(meta);
    if (sourceBytes != null && sourceBytes.isNotEmpty) {
      req.files.add(
        http.MultipartFile.fromBytes(
          'source_file',
          sourceBytes,
          filename: (sourceFileName != null && sourceFileName.isNotEmpty)
              ? sourceFileName
              : 'input.pptx',
        ),
      );
    }
    if (styleReference != null && styleReference.bytes.isNotEmpty) {
      req.files.add(
        http.MultipartFile.fromBytes(
          'style_reference',
          styleReference.bytes,
          filename: styleReference.name,
        ),
      );
    }
    for (final a in assets) {
      if (a.bytes.isEmpty) continue;
      req.files.add(
        http.MultipartFile.fromBytes('assets', a.bytes, filename: a.name),
      );
    }

    final streamed = await req.send().timeout(const Duration(seconds: 600));
    final resp = await http.Response.fromStream(
      streamed,
    ).timeout(const Duration(seconds: 600));
    if (resp.statusCode != 202 && resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    return TurtlePptJob.fromJson(_decodeMap(resp.bodyBytes));
  }

  /// V6 §6 deterministic merge/export endpoint.
  /// Merges explicitly ordered page artifacts without rewriting slide content.
  Future<TurtlePptJob> mergePages({
    required String requestId,
    required String projectId,
    required int orderRevision,
    required List<Map<String, dynamic>> pages,
    String format = 'pptx',
    bool rewriteContent = false,
    String slideSizePolicy = 'letterbox',
  }) async {
    final uri = Uri.parse('$_base/conversations/turtle/ppt-jobs/merge');
    final resp = await http
        .post(
          uri,
          headers: <String, String>{
            ..._headers,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(<String, dynamic>{
            'action': 'merge',
            'request_id': requestId,
            'project_id': projectId,
            'order_revision': orderRevision,
            'pages': pages,
            'format': format,
            'rewrite_content': rewriteContent,
            'slide_size_policy': slideSizePolicy,
          }),
        )
        .timeout(const Duration(seconds: 600));
    if (resp.statusCode != 202 && resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    return TurtlePptJob.fromJson(_decodeMap(resp.bodyBytes));
  }

  Future<TurtlePptJob> getJob(String jobId) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/ppt-jobs/${Uri.encodeComponent(jobId)}',
    );
    final resp = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    return TurtlePptJob.fromJson(_decodeMap(resp.bodyBytes));
  }

  Future<TurtlePptJob> cancelJob(String jobId) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/ppt-jobs/${Uri.encodeComponent(jobId)}/cancel',
    );
    final resp = await http
        .post(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    return TurtlePptJob.fromJson(_decodeMap(resp.bodyBytes));
  }

  Future<TurtlePptJob> retryJob(String jobId) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/ppt-jobs/${Uri.encodeComponent(jobId)}/retry',
    );
    final resp = await http
        .post(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 202 && resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    return TurtlePptJob.fromJson(_decodeMap(resp.bodyBytes));
  }

  Future<void> deleteJob(String jobId) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/ppt-jobs/${Uri.encodeComponent(jobId)}',
    );
    final resp = await http
        .delete(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200 && resp.statusCode != 204) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
  }

  Future<Uint8List> downloadFile({
    required String jobId,
    required String storedName,
  }) async {
    final uri = Uri.parse(
      '$_base/conversations/turtle/ppt-jobs/${Uri.encodeComponent(jobId)}/files/${Uri.encodeComponent(storedName)}',
    );
    final resp = await http
        .get(
          uri,
          headers: <String, String>{'Authorization': 'Bearer ${session.token}'},
        )
        .timeout(const Duration(seconds: 600));
    if (resp.statusCode != 200) {
      throw TurtlePptJobException(_extractError(resp.bodyBytes, resp.statusCode));
    }
    return resp.bodyBytes;
  }

  Map<String, dynamic> _decodeMap(Uint8List bytes) {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return <String, dynamic>{};
  }

  String _extractError(Uint8List bytes, int statusCode) {
    try {
      final m = _decodeMap(bytes);
      final msg = (m['error'] ?? m['message'] ?? '').toString().trim();
      if (msg.isNotEmpty) return msg;
    } catch (_) {}
    return 'PPT 修改服务请求失败（HTTP $statusCode）';
  }
}
