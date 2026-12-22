import 'dart:convert';

import 'package:http/http.dart' as http;

import 'turtle_data_scope.dart';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;

import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import '../kb/native_kb_service.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;

/// 沙丘知识库进程内 MCP 引擎：
/// 每次调用均基于当前登录用户的沙丘 Session 鉴权，由后端严格按用户权限返回
/// 自己及有权访问的他人的知识库目录、文档与语义片段。
class DunesKbMcpEngine implements InMemoryMcpEngine {
  DunesKbMcpEngine({required this.originalSession, this.client});
  final http.Client? client;

  final AuthSession originalSession;
  bool _closed = false;

  static const String serverId = 'dunes_kb';
  static const String serverName = '沙丘知识库';

  @override
  Future<dynamic> handleMessage(dynamic message) async {
    if (_closed) return null;
    if (message is List) {
      final out = <dynamic>[];
      for (final item in message) {
        final res = await _handleSingle(item);
        if (res != null) out.add(res);
      }
      return out;
    }
    return _handleSingle(message);
  }

  Future<Map<String, dynamic>?> _handleSingle(dynamic raw) async {
    try {
      if (raw is! Map) {
        return _jsonRpcError(null, -32600, 'Invalid Request');
      }
      final req = raw.cast<String, dynamic>();
      final id = req['id'];
      final method = (req['method'] ?? '').toString();
      final params = req['params'] is Map
          ? (req['params'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};

      switch (method) {
        case 'initialize':
          return _jsonRpcOk(id, {
            'serverInfo': {'name': serverName, 'version': '1.0.0'},
            'protocolVersion': '2024-11-05',
            'capabilities': {
              'tools': {'listChanged': false},
            },
          });
        case 'notifications/initialized':
          return null;
        case 'ping':
          return _jsonRpcOk(id, const <String, dynamic>{});
        case 'tools/list':
          return _jsonRpcOk(id, {'tools': _toolDefinitions()});
        case 'tools/call':
          final name = (params['name'] ?? '').toString();
          final args = params['arguments'] is Map
              ? (params['arguments'] as Map).cast<String, dynamic>()
              : const <String, dynamic>{};
          final result = await _callTool(name, args).timeout(
            const Duration(seconds: 60),
            onTimeout: () => _toolError('请求沙丘知识库服务超时，请稍后重试。'),
          );
          if (_closed || _activeSession() == null)
            return _jsonRpcOk(id, _toolError('登录状态已变化，请重试。'));
          return _jsonRpcOk(id, result);
        default:
          if (id == null) return null;
          return _jsonRpcError(id, -32601, 'Method not found: $method');
      }
    } catch (e) {
      return _jsonRpcError(null, -32603, 'Internal error: $e');
    }
  }

  AuthSession? _activeSession() {
    final current = AuthSessionCoordinator.instance.session;
    if (!turtleSessionMatches(originalSession, current)) return null;
    return current;
  }

  Future<Map<String, dynamic>> _callTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    final session = _activeSession();
    if (session == null) {
      return _toolError('当前沙丘登录状态已失效，请返回沙丘重新登录后再访问知识库。');
    }
    final kb = NativeKbService(session: session, client: client);
    try {
      switch (name) {
        case 'dunes_kb_list_folders':
          return await _handleListFolders(kb, args);
        case 'dunes_kb_access':
          return _toolJson(await kb.accessScope());
        case 'dunes_kb_search_documents':
          return await _handleSearchDocuments(kb, args);
        case 'dunes_kb_retrieve':
          return await _handleRetrieve(kb, args);
        case 'dunes_kb_read_document':
          return await _handleReadDocument(kb, args);
        default:
          return _toolError('未知工具: $name');
      }
    } catch (e) {
      return _toolError('沙丘知识库查询失败: $e');
    } finally {
      kb.close();
    }
  }

  Future<Map<String, dynamic>> _handleListFolders(
    NativeKbService kb,
    Map<String, dynamic> args,
  ) async {
    final folders = await kb.listFolders(scope: turtleDataScope(args));
    final items = [
      for (final f in folders)
        {
          'folder_id': f.id,
          'name': f.name,
          if (f.ownerUserId > 0) 'owner_id': f.ownerUserId,
          if (f.ownerName.isNotEmpty) 'owner': f.ownerName,
        },
    ];
    return _toolJson({
      'scope': turtleDataScope(args),
      'total': items.length,
      'folders': items,
      'note': turtleDataScope(args) == 'mine' ? '仅本人目录' : '全部授权可见目录',
    });
  }

  Future<Map<String, dynamic>> _handleSearchDocuments(
    NativeKbService kb,
    Map<String, dynamic> args,
  ) async {
    final keyword = (args['keyword'] ?? '').toString().trim();
    final folderId = (args['folder_id'] ?? '').toString().trim();
    final page = _asInt(args['page'], fallback: 0, min: 0, max: 100);
    final size = _asInt(args['size'], fallback: 20, min: 1, max: 50);

    final result = await kb.listDocuments(
      keyword: keyword,
      page: page,
      size: size,
      folderId: folderId.isEmpty ? null : folderId,
      scope: turtleDataScope(args),
    );
    final docs = [
      for (final d in result.items)
        {
          'doc_id': d.dunesDocumentId.isNotEmpty ? d.dunesDocumentId : d.id,
          'title': d.title.isNotEmpty ? d.title : d.fileName,
          'file_name': d.fileName,
          'extension': d.fileExtension,
          'folder_id': d.folderId,
          if (d.ownerUserId > 0) 'owner_id': d.ownerUserId,
          if (d.ownerName.isNotEmpty) 'owner': d.ownerName,
          'status': d.statusLabel,
          'indexed': d.indexed,
        },
    ];
    return _toolJson({
      'scope': turtleDataScope(args),
      'page': result.page,
      'size': result.size,
      'total': result.total,
      'has_more': (result.page + 1) * result.size < result.total,
      'documents': docs,
    });
  }

  Future<Map<String, dynamic>> _handleRetrieve(
    NativeKbService kb,
    Map<String, dynamic> args,
  ) async {
    final query = (args['query'] ?? '').toString().trim();
    if (query.isEmpty) {
      return _toolError('query 参数不能为空');
    }
    final topK = _asInt(args['top_k'], fallback: 8, min: 1, max: 20);
    final rawIds = args['doc_ids'];
    final explicitIds = <int>[];
    final ragIds = <String>[];
    if (rawIds is List) {
      for (final item in rawIds) {
        final s = item.toString().trim();
        final n = int.tryParse(s);
        if (n != null && n > 0) {
          explicitIds.add(n);
        } else if (s.isNotEmpty) {
          ragIds.add(s);
        }
      }
    }

    final localIds = await kb.resolveLocalDocumentIds(
      documentIds: explicitIds,
      ragflowDocIds: ragIds,
    );

    // 并行执行标题匹配与语义检索，避免两次串行网络请求放大耗时。
    if (rawIds is List && rawIds.isNotEmpty && localIds.isEmpty) {
      return _toolError('指定文档无法解析，请核对文档 ID。');
    }
    final scope = turtleDataScope(args);
    final keywordFuture = localIds.isEmpty
        ? kb
            .listDocuments(keyword: query, size: 10, scope: scope)
            .then<List<Map<String, dynamic>>>(
              (page) => <Map<String, dynamic>>[
                for (final d in page.items)
                  <String, dynamic>{
                    'doc_id': d.dunesDocumentId.isNotEmpty
                        ? d.dunesDocumentId
                        : d.id,
                    'title': d.title.isNotEmpty ? d.title : d.fileName,
                    if (d.ownerUserId > 0) 'owner_id': d.ownerUserId,
                    if (d.ownerName.isNotEmpty) 'owner': d.ownerName,
                    'status': d.statusLabel,
                  },
              ],
            )
            .catchError((_) => const <Map<String, dynamic>>[])
        : Future.value(const <Map<String, dynamic>>[]);

    final chunksFuture = kb.retrieveScoped(
      query: query,
      documentIds: localIds,
      topK: topK,
      scope: scope,
    );

    final (keywordMatchedDocs, chunks) = await (
      keywordFuture,
      chunksFuture,
    ).wait;
    return _toolJson({
      'scope': turtleDataScope(args),
      'query': query,
      if (localIds.isNotEmpty) 'requested_doc_count': localIds.length,
      'chunks': [
        for (final c in chunks)
          {
            'doc_id': c.docId,
            'title': c.title,
            if (c.ownerName.isNotEmpty) 'owner': c.ownerName,
            'content': c.chunk,
          },
      ],
      if (chunks.isEmpty && keywordMatchedDocs.isNotEmpty)
        'keyword_matched_documents': keywordMatchedDocs,
      if (chunks.isEmpty && keywordMatchedDocs.isNotEmpty)
        'hint': '语义检索暂无片段，但已通过标题匹配到上述文档，可调用 dunes_kb_read_document 直接精读全文。',
    });
  }

  Future<Map<String, dynamic>> _handleReadDocument(
    NativeKbService kb,
    Map<String, dynamic> args,
  ) async {
    final rawId = (args['doc_id'] ?? '').toString().trim();
    if (rawId.isEmpty) {
      return _toolError('doc_id 参数不能为空');
    }
    final maxChars = _asInt(
      args['max_chars'],
      fallback: 12000,
      min: 500,
      max: 40000,
    );
    final resolved = await kb.resolveLocalDocumentIds(fallbackId: rawId);
    if (resolved.isEmpty) {
      return _toolError('未找到或无权访问文档: $rawId');
    }
    if (turtleDataScope(args) == 'mine' &&
        (await kb.accessScope(documentId: resolved.first))['owned'] != true) {
      return _toolError('该文档不在本人知识库中。请核对文档和用户指定范围。');
    }
    final chunks = await kb.fetchDocumentInlineChunks(
      documentIds: [resolved.first],
      maxCharsEach: maxChars,
      maxDocs: 1,
    );
    if (chunks.isEmpty) {
      return _toolError('该文档暂无可读取的文本内容（可能仍在解析或为纯二进制文件）。');
    }
    final first = chunks.first;
    return _toolJson({
      'scope': turtleDataScope(args),
      'doc_id': first.docId,
      'title': first.title,
      'content': first.chunk,
      'truncated': first.chunk.length >= maxChars,
    });
  }

  static int _asInt(
    Object? raw, {
    required int fallback,
    required int min,
    required int max,
  }) {
    final parsed = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    if (parsed == null) return fallback;
    if (parsed < min) return min;
    if (parsed > max) return max;
    return parsed;
  }

  static List<Map<String, dynamic>> _toolDefinitions() => const [
    {
      'name': 'dunes_kb_access',
      'description': '查询当前账号的知识库查看权限。$turtleAccessDescription',
      'inputSchema': {'type': 'object', 'properties': <String, dynamic>{}},
    },
    {
      'name': 'dunes_kb_list_folders',
      'description': '列出当前沙丘用户有权访问的知识库目录。',
      'inputSchema': {
        'type': 'object',
        'properties': {'scope': turtleScopeSchema},
      },
    },
    {
      'name': 'dunes_kb_search_documents',
      'description': '按关键词或目录分页搜索当前沙丘用户有权访问的知识库文档，返回文档 ID、标题、文件名与状态。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': turtleScopeSchema,
          'keyword': {'type': 'string', 'description': '搜索关键词，留空则返回指定范围内的文档'},
          'folder_id': {
            'type': 'string',
            'description': '可选，限定在某个知识库目录 ID 下搜索',
          },
          'page': {'type': 'integer', 'description': '页码（从 0 开始）'},
          'size': {'type': 'integer', 'description': '每页条数（1-50，默认 20）'},
        },
      },
    },
    {
      'name': 'dunes_kb_retrieve',
      'description': '在当前沙丘用户有权访问的知识库中进行语义检索，返回与问题最相关的原文片段与文档出处。回答公司制度、项目方案等知识库问题时使用；查会议纪要请用会议工具。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': turtleScopeSchema,
          'query': {'type': 'string', 'description': '自然语言查询问题或关键词'},
          'doc_ids': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': '可选，限定检索的文档 ID 列表；不传则在指定范围中检索',
          },
          'top_k': {'type': 'integer', 'description': '返回片段数量（1-20，默认 8）'},
        },
        'required': ['query'],
      },
    },
    {
      'name': 'dunes_kb_read_document',
      'description': '读取指定沙丘知识库文档的完整 Markdown 正文内容，需传入 dunes_kb_search_documents 或 dunes_kb_retrieve 返回的 doc_id。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': turtleScopeSchema,
          'doc_id': {'type': 'string', 'description': '知识库文档 ID'},
          'max_chars': {
            'type': 'integer',
            'description': '最大返回字符数（默认 12000，最大 40000）',
          },
        },
        'required': ['doc_id'],
      },
    },
  ];

  static Map<String, dynamic> _toolJson(Map<String, dynamic> data) => {
    'content': [
      {
        'type': 'text',
        'text': const JsonEncoder.withIndent('  ').convert(data),
      },
    ],
    'isError': false,
  };

  static Map<String, dynamic> _toolError(String message) => {
    'content': [
      {'type': 'text', 'text': message},
    ],
    'isError': true,
  };

  static Map<String, dynamic> _jsonRpcOk(
    dynamic id,
    Map<String, dynamic> result,
  ) => {'jsonrpc': '2.0', 'id': id, 'result': result};

  static Map<String, dynamic> _jsonRpcError(
    dynamic id,
    int code,
    String message,
  ) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  @override
  void close() {
    _closed = true;
  }
}
