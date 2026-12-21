import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';

const Set<String> kOfficeEditableExts = <String>{
  'xlsx',
  'xls',
  'xlsm',
  'ods',
  'csv',
  'docx',
  'doc',
  'docm',
  'odt',
  'rtf',
  'pptx',
  'ppt',
  'pptm',
  'odp',
};

String officeExtensionOf(String fileName) {
  final clean = fileName.trim().toLowerCase();
  final dot = clean.lastIndexOf('.');
  if (dot < 0 || dot >= clean.length - 1) return '';
  return clean.substring(dot + 1);
}

bool isOfficeFileName(String fileName) {
  return kOfficeEditableExts.contains(officeExtensionOf(fileName));
}

String officeCategoryOf(String fileName) {
  switch (officeExtensionOf(fileName)) {
    case 'xlsx':
    case 'xls':
    case 'xlsm':
    case 'ods':
    case 'csv':
      return 'sheet';
    case 'pptx':
    case 'ppt':
    case 'pptm':
    case 'odp':
      return 'slide';
    default:
      return 'doc';
  }
}

String officeKindLabelOf(String fileName) {
  switch (officeCategoryOf(fileName)) {
    case 'sheet':
      return '在线表格';
    case 'slide':
      return '在线演示';
    default:
      return '在线文档';
  }
}

class OfficeDocItem {
  const OfficeDocItem({
    required this.id,
    required this.spaceId,
    required this.name,
    this.mimeType = '',
    this.sizeBytes = 0,
    this.version = 1,
    this.updatedAt,
    this.canEdit = false,
    this.canManage = false,
    this.favorite = false,
    this.sharedWithMe = false,
    this.createdBy = 0,
    this.lastOpened,
  });

  final int id;
  final int spaceId;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final int version;
  final DateTime? updatedAt;
  final bool canEdit;
  final bool canManage, favorite, sharedWithMe;
  final int createdBy;
  final DateTime? lastOpened;

  String get ext => officeExtensionOf(name);
  String get category => officeCategoryOf(name);
  String get kindLabel => officeKindLabelOf(name);

  String get sizeLabel {
    if (sizeBytes <= 0) return '';
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory OfficeDocItem.fromJson(Map<String, dynamic> json) {
    return OfficeDocItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      spaceId: (json['spaceId'] as num?)?.toInt() ?? 0,
      name: '${json['name'] ?? ''}'.trim(),
      mimeType: '${json['mimeType'] ?? ''}'.trim(),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      version: (json['version'] as num?)?.toInt() ?? 1,
      updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}'),
      canEdit: json['canEdit'] == true,
      canManage: json['canManage'] == true,
      favorite: json['favorite'] == true,
      sharedWithMe: json['sharedWithMe'] == true,
      createdBy: (json['createdBy'] as num?)?.toInt() ?? 0,
      lastOpened: DateTime.tryParse('${json['lastOpened'] ?? ""}'),
    );
  }
}

enum OfficeView {
  all('全部'),
  recent('最近打开'),
  mine('我创建的'),
  shared('共享给我'),
  favorites('收藏');

  const OfficeView(this.title);
  final String title;
  List<OfficeDocItem> apply(List<OfficeDocItem> items, int uid) {
    final rows = items
        .where(
          (it) => switch (this) {
            OfficeView.all => true,
            OfficeView.recent => it.lastOpened != null,
            OfficeView.mine => it.createdBy == uid,
            OfficeView.shared => it.sharedWithMe,
            OfficeView.favorites => it.favorite,
          },
        )
        .toList();
    if (this == OfficeView.recent)
      rows.sort((a, b) => b.lastOpened!.compareTo(a.lastOpened!));
    return rows;
  }
}

class OfficeEditorSession {
  const OfficeEditorSession({
    required this.itemId,
    required this.fileName,
    required this.editorUrl,
    required this.accessToken,
    required this.accessTokenTtl,
    required this.canEdit,
    required this.launchHtml,
    this.launchUrl = '',
  });

  final int itemId;
  final String fileName;
  final String editorUrl;
  final String accessToken;
  final int accessTokenTtl;
  final bool canEdit;
  final String launchHtml;
  final String launchUrl;

  Uri? get editorUri => Uri.tryParse(editorUrl);

  String get editorOrigin {
    final u = editorUri;
    if (u == null || !u.hasScheme || u.host.isEmpty) return '';
    final port = u.hasPort ? ':${u.port}' : '';
    return '${u.scheme}://${u.host}$port';
  }

  factory OfficeEditorSession.fromJson(Map<String, dynamic> json) {
    return OfficeEditorSession(
      itemId: (json['itemId'] as num?)?.toInt() ?? 0,
      fileName: '${json['fileName'] ?? ''}'.trim(),
      editorUrl: '${json['editorUrl'] ?? ''}'.trim(),
      accessToken: '${json['accessToken'] ?? ''}'.trim(),
      accessTokenTtl: (json['accessTokenTtl'] as num?)?.toInt() ?? 0,
      canEdit: json['canEdit'] == true,
      launchHtml: '${json['launchHtml'] ?? ''}',
      launchUrl: '${json['launchUrl'] ?? ''}'.trim(),
    );
  }
}

class OfficeDocsService {
  OfficeDocsService(this.session, {http.Client? client})
    : _client = client ?? http.Client();

  final AuthSession session;
  final http.Client _client;

  void close() => _client.close();

  Future<Map<String, dynamic>> manage(
    int itemId,
    String action, [
    Map<String, dynamic>? body,
  ]) async {
    final path = '/drive/office/$action?itemId=$itemId';
    final response =
        await (body == null
                ? dunesHttpGet(session, path, client: _client)
                : dunesHttpPost(
                    session,
                    path,
                    body: jsonEncode(body),
                    client: _client,
                  ))
            .timeout(const Duration(seconds: 15));
    final payload = _decode(response);
    if (response.statusCode ~/ 100 != 2 || payload['success'] != true)
      throw Exception(_message(payload, fallback: '操作未完成，请稍后重试'));
    return Map<String, dynamic>.from(payload['data'] as Map);
  }

  Future<List<OfficeDocItem>> listOfficeItems({String query = ''}) async {
    var path = '/drive/office/items';
    final q = query.trim();
    if (q.isNotEmpty) {
      path = '$path?q=${Uri.encodeQueryComponent(q)}';
    }
    final response = await dunesHttpGet(session, path, client: _client);
    final payload = _decode(response);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        payload['success'] != true) {
      throw Exception(_message(payload, fallback: '无法加载在线文档列表'));
    }
    final data = payload['data'];
    final rawList = data is Map ? data['items'] : null;
    if (rawList is! List) return const [];
    return rawList
        .whereType<Map>()
        .map((e) => OfficeDocItem.fromJson(Map<String, dynamic>.from(e)))
        .where((item) => item.id > 0)
        .toList();
  }

  Future<OfficeDocItem> createBlankOfficeFile({
    required String kind,
    String name = '',
    dynamic spaceId,
    int? parentId,
  }) async {
    final body = <String, dynamic>{
      'kind': kind,
      if (name.trim().isNotEmpty) 'name': name.trim(),
      'spaceId': ?spaceId,
      if (parentId != null && parentId > 0) 'parentId': parentId,
    };
    final response = await dunesHttpPost(
      session,
      '/drive/office/new',
      body: jsonEncode(body),
      client: _client,
    );
    final payload = _decode(response);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        payload['success'] != true) {
      throw Exception(_message(payload, fallback: '创建在线文档失败'));
    }
    final data = payload['data'];
    if (data is! Map) {
      throw Exception('服务返回的数据格式不正确');
    }
    return OfficeDocItem.fromJson(Map<String, dynamic>.from(data));
  }

  Future<OfficeEditorSession> fetchEditorSession(int itemId) async {
    final response = await dunesHttpGet(
      session,
      '/drive/office/session?itemId=$itemId',
      client: _client,
    );
    final payload = _decode(response);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        payload['success'] != true) {
      throw Exception(_message(payload, fallback: '无法打开在线编辑器'));
    }
    final data = payload['data'];
    if (data is! Map) {
      throw Exception('在线编辑器会话格式不正确');
    }
    final editor = OfficeEditorSession.fromJson(
      Map<String, dynamic>.from(data),
    );
    if (editor.editorUrl.isEmpty || editor.launchHtml.isEmpty) {
      throw Exception('在线编辑器地址为空');
    }
    final uri = editor.editorUri;
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !(uri.scheme == 'https' || uri.scheme == 'http')) {
      throw Exception('在线编辑器地址格式不正确，请联系管理员');
    }
    return editor;
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      return value is Map<String, dynamic>
          ? value
          : <String, dynamic>{'message': '服务返回格式不正确'};
    } catch (_) {
      return <String, dynamic>{'message': '服务返回格式不正确'};
    }
  }

  String _message(Map<String, dynamic> payload, {required String fallback}) {
    final message = '${payload['message'] ?? ''}'.trim();
    return message.isEmpty ? fallback : message;
  }
}
