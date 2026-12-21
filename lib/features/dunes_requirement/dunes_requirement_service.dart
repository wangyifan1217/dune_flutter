import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';

class DunesReqOption {
  const DunesReqOption(this.value, this.label, [this.color]);
  final String value;
  final String label;
  final Color? color;
}

const List<DunesReqOption> kDunesReqStatusOptions = [
  DunesReqOption('pending', '待处理', Color(0xFFD97706)),
  DunesReqOption('planned', '已排期', Color(0xFF2563EB)),
  DunesReqOption('in_progress', '开发中', Color(0xFF7C3AED)),
  DunesReqOption('done', '已完成', Color(0xFF059669)),
  DunesReqOption('rejected', '已驳回', Color(0xFF6B7280)),
];

const List<DunesReqOption> kDunesReqTypeOptions = [
  DunesReqOption('feature', '新功能', Color(0xFF7C3AED)),
  DunesReqOption('ux', '体验优化', Color(0xFF2563EB)),
  DunesReqOption('bug', 'Bug 反馈', Color(0xFFDC2626)),
  DunesReqOption('data', '数据报表', Color(0xFF0F766E)),
  DunesReqOption('ai', 'AI 能力', Color(0xFF9333EA)),
];

const List<DunesReqOption> kDunesReqModuleOptions = [
  DunesReqOption('approval', '审批'),
  DunesReqOption('im', 'IM 沟通'),
  DunesReqOption('meeting', '会议纪要'),
  DunesReqOption('kb', '知识库'),
  DunesReqOption('drive', '企业微盘'),
  DunesReqOption('tag4', '标签四'),
  DunesReqOption('turtle', 'Turtle'),
  DunesReqOption('workbench', '工作台'),
  DunesReqOption('other', '其他'),
];

const List<DunesReqOption> kDunesReqPriorityOptions = [
  DunesReqOption('high', '高', Color(0xFFDC2626)),
  DunesReqOption('mid', '中', Color(0xFFD97706)),
  DunesReqOption('low', '低', Color(0xFF6B7280)),
];

String dunesReqStatusLabel(String v) => kDunesReqStatusOptions
    .firstWhere(
      (e) => e.value == v,
      orElse: () => DunesReqOption(v, v),
    )
    .label;

Color dunesReqStatusColor(String v) =>
    kDunesReqStatusOptions
        .firstWhere(
          (e) => e.value == v,
          orElse: () => const DunesReqOption('', '', Color(0xFF6B7280)),
        )
        .color ??
    const Color(0xFF6B7280);

String dunesReqTypeLabel(String v) => kDunesReqTypeOptions
    .firstWhere(
      (e) => e.value == v,
      orElse: () => DunesReqOption(v, v),
    )
    .label;

Color dunesReqTypeColor(String v) =>
    kDunesReqTypeOptions
        .firstWhere(
          (e) => e.value == v,
          orElse: () => const DunesReqOption('', '', Color(0xFF7C3AED)),
        )
        .color ??
    const Color(0xFF7C3AED);

String dunesReqModuleLabel(String v) => kDunesReqModuleOptions
    .firstWhere(
      (e) => e.value == v,
      orElse: () => DunesReqOption(v, v),
    )
    .label;

String dunesReqPriorityLabel(String v) => kDunesReqPriorityOptions
    .firstWhere(
      (e) => e.value == v,
      orElse: () => DunesReqOption(v, v),
    )
    .label;

Color dunesReqPriorityColor(String v) =>
    kDunesReqPriorityOptions
        .firstWhere(
          (e) => e.value == v,
          orElse: () => const DunesReqOption('', '', Color(0xFF6B7280)),
        )
        .color ??
    const Color(0xFF6B7280);

class DunesReqImage {
  const DunesReqImage({
    required this.url,
    this.objectKey = '',
    this.name = '',
  });

  final String url;
  final String objectKey;
  final String name;

  String resolveUrl(AuthSession session) {
    final u = url.trim();
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    final base = session.apiBase.trim().replaceAll(RegExp(r'/+$'), '');
    if (u.startsWith('/api/v1/')) {
      final origin = base.replaceFirst(RegExp(r'/api/v1$'), '');
      return '$origin$u';
    }
    if (u.startsWith('/')) {
      return '$base$u';
    }
    final key = objectKey.trim().isNotEmpty ? objectKey.trim() : u;
    if (key.isEmpty) return '';
    return '$base/storage/download?bucket=im-attachments&objectKey=${Uri.encodeComponent(key)}';
  }

  Map<String, String> toJson() => {
    'url': url,
    if (objectKey.isNotEmpty) 'objectKey': objectKey,
    if (name.isNotEmpty) 'name': name,
  };

  factory DunesReqImage.fromJson(Map<String, dynamic> json) => DunesReqImage(
    url: (json['url'] ?? '').toString(),
    objectKey: (json['objectKey'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
  );
}

class DunesRequirementItem {
  const DunesRequirementItem({
    required this.id,
    required this.title,
    required this.reqType,
    required this.module,
    required this.description,
    required this.expectedEffect,
    required this.priority,
    required this.status,
    required this.images,
    required this.source,
    required this.creatorId,
    required this.creatorName,
    required this.creatorDepartment,
    required this.officialReply,
    required this.handlerName,
    required this.voteCount,
    required this.commentCount,
    required this.hasVoted,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String title;
  final String reqType;
  final String module;
  final String description;
  final String expectedEffect;
  final String priority;
  final String status;
  final List<DunesReqImage> images;
  final String source;
  final int creatorId;
  final String creatorName;
  final String creatorDepartment;
  final String officialReply;
  final String handlerName;
  final int voteCount;
  final int commentCount;
  final bool hasVoted;
  final String createdAt;
  final String updatedAt;

  factory DunesRequirementItem.fromJson(Map<String, dynamic> json) {
    final imgs = (json['images'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => DunesReqImage.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    return DunesRequirementItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      reqType: (json['reqType'] ?? 'feature').toString(),
      module: (json['module'] ?? 'other').toString(),
      description: (json['description'] ?? '').toString(),
      expectedEffect: (json['expectedEffect'] ?? '').toString(),
      priority: (json['priority'] ?? 'mid').toString(),
      status: (json['status'] ?? 'pending').toString(),
      images: imgs,
      source: (json['source'] ?? 'manual').toString(),
      creatorId: (json['creatorId'] as num?)?.toInt() ?? 0,
      creatorName: (json['creatorName'] ?? '').toString(),
      creatorDepartment: (json['creatorDepartment'] ?? '').toString(),
      officialReply: (json['officialReply'] ?? '').toString(),
      handlerName: (json['handlerName'] ?? '').toString(),
      voteCount: (json['voteCount'] as num?)?.toInt() ?? 0,
      commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
      hasVoted: json['hasVoted'] == true,
      createdAt: (json['createdAt'] ?? '').toString(),
      updatedAt: (json['updatedAt'] ?? '').toString(),
    );
  }
}

class DunesRequirementComment {
  const DunesRequirementComment({
    required this.id,
    required this.requirementId,
    required this.userId,
    required this.userName,
    required this.content,
    required this.images,
    required this.createdAt,
  });

  final int id;
  final int requirementId;
  final int userId;
  final String userName;
  final String content;
  final List<DunesReqImage> images;
  final String createdAt;

  factory DunesRequirementComment.fromJson(Map<String, dynamic> json) {
    final imgs = (json['images'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => DunesReqImage.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    return DunesRequirementComment(
      id: (json['id'] as num?)?.toInt() ?? 0,
      requirementId: (json['requirementId'] as num?)?.toInt() ?? 0,
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      userName: (json['userName'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      images: imgs,
      createdAt: (json['createdAt'] ?? '').toString(),
    );
  }
}

class DunesRequirementListResult {
  const DunesRequirementListResult({
    required this.items,
    required this.stats,
  });

  final List<DunesRequirementItem> items;
  final Map<String, int> stats;
}

class DunesRequirementDetailResult {
  const DunesRequirementDetailResult({
    required this.requirement,
    required this.comments,
  });

  final DunesRequirementItem requirement;
  final List<DunesRequirementComment> comments;
}

class DunesRequirementService {
  DunesRequirementService(this.session);

  final AuthSession session;

  Future<DunesReqImage> uploadImage({
    required Uint8List bytes,
    required String filename,
  }) async {
    final base = session.apiBase.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/storage/upload');
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer ${session.token}'
      ..fields['bucket'] = 'im-attachments'
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename.trim().isEmpty ? 'screenshot.png' : filename.trim(),
        ),
      );
    final streamed = await request.send().timeout(const Duration(seconds: 60));
    final resp = await http.Response.fromStream(streamed);
    final data = _unwrap(resp);
    if (data is! Map) {
      throw Exception('图片上传返回格式异常');
    }
    final map = Map<String, dynamic>.from(data);
    final url = (map['url'] ?? map['downloadUrl'] ?? '').toString().trim();
    final objectKey = (map['objectKey'] ?? map['key'] ?? '').toString().trim();
    if (url.isEmpty && objectKey.isEmpty) {
      throw Exception('图片上传未返回可用地址');
    }
    return DunesReqImage(
      url: url.isNotEmpty
          ? url
          : '$base/storage/download?bucket=im-attachments&objectKey=${Uri.encodeComponent(objectKey)}',
      objectKey: objectKey,
      name: filename,
    );
  }

  Future<DunesRequirementListResult> fetchList({
    String? status,
    String? module,
    String? reqType,
    String? priority,
    String? q,
    String sort = 'latest',
    bool mineOnly = false,
  }) async {
    final params = <String, String>{'sort': sort};
    if (status != null && status.isNotEmpty && status != 'all') {
      params['status'] = status;
    }
    if (module != null && module.isNotEmpty && module != 'all') {
      params['module'] = module;
    }
    if (reqType != null && reqType.isNotEmpty && reqType != 'all') {
      params['reqType'] = reqType;
    }
    if (priority != null && priority.isNotEmpty && priority != 'all') {
      params['priority'] = priority;
    }
    if (q != null && q.trim().isNotEmpty) {
      params['q'] = q.trim();
    }
    if (mineOnly) {
      params['mine'] = 'true';
    }
    final queryStr = Uri(queryParameters: params).query;
    final resp = await dunesHttpGet(session, '/dunes-requirements?$queryStr');
    final data = _unwrap(resp) as Map;
    final items = (data['items'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(
          (e) => DunesRequirementItem.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(growable: false);
    final stats = <String, int>{};
    if (data['stats'] is Map) {
      (data['stats'] as Map).forEach((k, v) {
        stats[k.toString()] = (v as num?)?.toInt() ?? 0;
      });
    }
    return DunesRequirementListResult(items: items, stats: stats);
  }

  Future<List<DunesRequirementItem>> fetchMine() async {
    final resp = await dunesHttpGet(session, '/dunes-requirements/my');
    final data = _unwrap(resp) as Map;
    return (data['items'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => DunesRequirementItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<List<DunesRequirementItem>> searchSimilar({
    String q = '',
    String module = '',
  }) async {
    final params = <String, String>{};
    if (q.trim().isNotEmpty) params['q'] = q.trim();
    if (module.trim().isNotEmpty && module != 'all') {
      params['module'] = module.trim();
    }
    final qs = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    final resp = await dunesHttpGet(session, '/dunes-requirements/search$qs');
    final data = _unwrap(resp) as Map;
    return (data['items'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => DunesRequirementItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<DunesRequirementItem> createRequirement({
    required String title,
    String reqType = 'feature',
    String module = 'other',
    String description = '',
    String expectedEffect = '',
    String priority = 'mid',
    String source = 'manual',
    List<DunesReqImage> images = const [],
  }) async {
    final resp = await dunesHttpPost(
      session,
      '/dunes-requirements',
      body: jsonEncode({
        'title': title,
        'reqType': reqType,
        'module': module,
        'description': description,
        'expectedEffect': expectedEffect,
        'priority': priority,
        'source': source,
        'images': images.map((e) => e.toJson()).toList(growable: false),
      }),
    );
    final data = _unwrap(resp);
    return DunesRequirementItem.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<DunesRequirementDetailResult> fetchDetail(int id) async {
    final resp = await dunesHttpGet(session, '/dunes-requirements/$id');
    final data = _unwrap(resp) as Map;
    final req = DunesRequirementItem.fromJson(
      Map<String, dynamic>.from(data['requirement'] as Map),
    );
    final comments = (data['comments'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(
          (e) =>
              DunesRequirementComment.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(growable: false);
    return DunesRequirementDetailResult(requirement: req, comments: comments);
  }

  Future<DunesRequirementItem> updateRequirement(
    int id, {
    String? status,
    String? priority,
    String? module,
    String? reqType,
    String? officialReply,
  }) async {
    final body = <String, dynamic>{};
    if (status != null) body['status'] = status;
    if (priority != null) body['priority'] = priority;
    if (module != null) body['module'] = module;
    if (reqType != null) body['reqType'] = reqType;
    if (officialReply != null) body['officialReply'] = officialReply;
    final resp = await dunesHttpPatch(
      session,
      '/dunes-requirements/$id',
      body: jsonEncode(body),
    );
    final data = _unwrap(resp);
    return DunesRequirementItem.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<({int voteCount, bool hasVoted})> toggleVote(int id) async {
    final resp = await dunesHttpPost(session, '/dunes-requirements/$id/vote');
    final data = _unwrap(resp) as Map;
    return (
      voteCount: (data['voteCount'] as num?)?.toInt() ?? 0,
      hasVoted: data['hasVoted'] == true,
    );
  }

  Future<DunesRequirementComment> addComment(
    int id, {
    required String content,
    List<DunesReqImage> images = const [],
  }) async {
    final resp = await dunesHttpPost(
      session,
      '/dunes-requirements/$id/comments',
      body: jsonEncode({
        'content': content,
        'images': images.map((e) => e.toJson()).toList(growable: false),
      }),
    );
    final data = _unwrap(resp);
    return DunesRequirementComment.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  dynamic _unwrap(http.Response resp) {
    final text = utf8.decode(resp.bodyBytes);
    Map<String, dynamic>? decoded;
    try {
      final parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) decoded = parsed;
    } catch (_) {}

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      if (decoded != null && decoded.containsKey('data')) {
        if (decoded['success'] == false) {
          throw Exception(decoded['message'] ?? '请求失败');
        }
        return decoded['data'];
      }
      return decoded ?? text;
    }
    final msg =
        decoded?['message']?.toString() ??
        decoded?['error']?.toString() ??
        '请求失败';
    throw Exception('$msg (${resp.statusCode})');
  }
}
