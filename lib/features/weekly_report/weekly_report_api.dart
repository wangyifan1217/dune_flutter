import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import 'weekly_report_models.dart';

class WeeklyReportApi {
  WeeklyReportApi(this.session);

  final AuthSession session;

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
  };

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = session.apiBase.replaceAll(RegExp(r'/+$'), '');
    final p = path.replaceAll(RegExp(r'^/+'), '');
    return Uri.parse('$base/qianji/$p').replace(queryParameters: query);
  }

  dynamic _unwrap(http.Response resp) {
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    if (body is! Map) throw Exception('invalid response');
    if (body['success'] == false || resp.statusCode >= 400) {
      throw Exception('${body['message'] ?? 'HTTP ${resp.statusCode}'}');
    }
    return body['data'];
  }

  Future<WeeklyMyBundle> fetchMy({
    required String periodType,
    required String date,
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/my', {'periodType': periodType, 'date': date}),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return WeeklyMyBundle(
      period: WeeklyPeriodRange.fromJson(
        Map<String, dynamic>.from((data['period'] as Map?) ?? const {}),
      ),
      report: data['report'] is Map
          ? WeeklyReportModel.fromJson(
              Map<String, dynamic>.from(data['report'] as Map),
            )
          : null,
      candidates: (data['candidates'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => WeeklyReportItemModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
      techTree: (data['techTree'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => TechProductNode.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
      defaultSector: '${data['defaultSector'] ?? ''}'.trim(),
      canViewDualTree: data.containsKey('canViewDualTree')
          ? data['canViewDualTree'] == true
          : null,
    );
  }

  Future<List<WeeklyReportItemModel>> searchCandidates({
    String query = '',
    int limit = 50,
  }) async {
    final trimmed = query.trim();
    final primaryQuery = Uri(
      queryParameters: {
        if (trimmed.isNotEmpty) 'q': trimmed,
        'limit': '$limit',
      },
    ).query;

    Future<List<WeeklyReportItemModel>> fetchPrimary() async {
      final resp = await dunesHttpGet(
        session,
        '/qianji/weekly-reports/candidates?$primaryQuery',
      ).timeout(const Duration(seconds: 12));
      final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
      return (data['items'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => WeeklyReportItemModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false);
    }

    Future<List<WeeklyReportItemModel>> fetchMyTasks() async {
      final qs = Uri(
        queryParameters: {
          'scope': 'mine',
          'page': '0',
          'size': '30',
          if (trimmed.isNotEmpty) 'q': trimmed,
        },
      ).query;
      final resp = await dunesHttpGet(
        session,
        '/qianji/tasks?$qs',
      ).timeout(const Duration(seconds: 10));
      final data = _unwrap(resp);
      final rawList = data is Map && data['items'] is List
          ? data['items'] as List
          : (data is List ? data : const []);
      final out = <WeeklyReportItemModel>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final id = (raw['id'] as num?)?.toInt();
        if (id == null || id <= 0) continue;
        final title = '${raw['title'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        final ownerId = (raw['ownerId'] as num?)?.toInt();
        final sourceRole = ownerId == session.userId ? 'owner' : 'participant';
        final progress = (raw['progress'] as num?)?.toInt() ?? 0;
        final proposalId = (raw['proposalId'] as num?)?.toInt();
        final proposalKind = '${raw['proposalKind'] ?? ''}'.trim();
        out.add(
          WeeklyReportItemModel(
            taskId: id,
            proposalId: (proposalId != null && proposalId > 0)
                ? proposalId
                : null,
            proposalKind: proposalKind,
            sourceRole: sourceRole,
            marketSector: '${raw['marketSector'] ?? raw['sector'] ?? ''}'.trim(),
            marketTagL1: '${raw['marketTagL1'] ?? ''}'.trim(),
            techProductL1: '${raw['techProductL1'] ?? ''}'.trim(),
            taskTitle: title,
            selfEvalProgress: progress.clamp(0, 100),
          ),
        );
      }
      return out;
    }

    Future<List<WeeklyReportItemModel>> fetchRelatedIntakes() async {
      final qs = Uri(
        queryParameters: {
          'related': '1',
          'page': '0',
          'pageSize': '30',
          if (trimmed.isNotEmpty) 'q': trimmed,
        },
      ).query;
      final resp = await dunesHttpGet(
        session,
        '/proposal-intakes?$qs',
      ).timeout(const Duration(seconds: 10));
      final data = _unwrap(resp);
      final rawList = data is Map && data['items'] is List
          ? data['items'] as List
          : (data is List ? data : const []);
      final out = <WeeklyReportItemModel>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final id = (raw['id'] as num?)?.toInt();
        if (id == null || id <= 0) continue;
        final title =
            '${raw['title'] ?? raw['projectName'] ?? raw['customerName'] ?? ''}'
                .trim();
        if (title.isEmpty) continue;
        final sector = '${raw['sector'] ?? raw['marketSector'] ?? ''}'.trim();
        out.add(
          WeeklyReportItemModel(
            proposalId: id,
            proposalKind: 'intake',
            sourceRole: 'proposal_checkin',
            marketSector: sector,
            taskTitle: title,
          ),
        );
      }
      return out;
    }

    Future<List<WeeklyReportItemModel>> fetchRelatedFunding() async {
      final qs = Uri(
        queryParameters: {
          'scope': 'mine',
          'page': '0',
          'pageSize': '30',
          if (trimmed.isNotEmpty) 'q': trimmed,
        },
      ).query;
      final resp = await dunesHttpGet(
        session,
        '/funding-proposals?$qs',
      ).timeout(const Duration(seconds: 10));
      final data = _unwrap(resp);
      final rawList = data is Map && data['items'] is List
          ? data['items'] as List
          : (data is List ? data : const []);
      final out = <WeeklyReportItemModel>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final id = (raw['id'] as num?)?.toInt();
        if (id == null || id <= 0) continue;
        final title =
            '${raw['title'] ?? raw['projectName'] ?? raw['proposalNo'] ?? ''}'
                .trim();
        if (title.isEmpty) continue;
        out.add(
          WeeklyReportItemModel(
            proposalId: id,
            proposalKind: 'funding',
            sourceRole: 'proposal_checkin',
            marketSector: '${raw['sector'] ?? ''}'.trim(),
            taskTitle: title,
          ),
        );
      }
      return out;
    }

    Future<List<WeeklyReportItemModel>> safeFetch(
      Future<List<WeeklyReportItemModel>> Function() loader,
    ) async {
      try {
        return await loader();
      } catch (_) {
        return const <WeeklyReportItemModel>[];
      }
    }

    final results = await Future.wait<List<WeeklyReportItemModel>>([
      safeFetch(fetchPrimary),
      safeFetch(fetchMyTasks),
      safeFetch(fetchRelatedIntakes),
      safeFetch(fetchRelatedFunding),
    ]);

    final merged = <WeeklyReportItemModel>[];
    final seenTaskIds = <int>{};
    final seenProposalKeys = <String>{};

    for (final list in results) {
      for (final item in list) {
        if (item.taskId != null && item.taskId! > 0) {
          if (!seenTaskIds.add(item.taskId!)) continue;
          merged.add(item);
        } else if (item.proposalId != null && item.proposalId! > 0) {
          final kind = item.proposalKind.trim().toLowerCase();
          final normalizedKind = kind.isEmpty ? 'intake' : kind;
          final key = '$normalizedKind:${item.proposalId}';
          if (!seenProposalKeys.add(key)) continue;
          merged.add(item);
        } else {
          merged.add(item);
        }
      }
    }
    return merged;
  }

  Future<WeeklyReportModel> saveMy({
    required String periodType,
    required String periodStart,
    required String sector,
    required String departmentType,
    required bool submit,
    required String summary,
    required String highlights,
    required String risks,
    required String nextPlan,
    required List<WeeklyReportItemModel> items,
  }) async {
    final resp = await http.put(
      _uri('weekly-reports/my'),
      headers: _headers,
      body: jsonEncode({
        'periodType': periodType,
        'periodStart': periodStart,
        'sector': sector,
        'departmentType': departmentType,
        'submit': submit,
        'summary': summary,
        'highlights': highlights,
        'risks': risks,
        'nextPlan': nextPlan,
        'items': [for (final item in items) item.toJson()],
      }),
    );
    return WeeklyReportModel.fromJson(
      Map<String, dynamic>.from(_unwrap(resp) as Map),
    );
  }

  Future<WeeklyDualTreeReportModel> fetchDualTree({
    required String periodType,
    required String date,
    String sector = '',
    String view = 'executive',
    String groupBy = 'market',
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/dual-tree', {
        'periodType': periodType,
        'date': date,
        if (sector.trim().isNotEmpty) 'sector': sector.trim(),
        'view': view,
        'groupBy': groupBy,
      }),
      headers: _headers,
    );
    return WeeklyDualTreeReportModel.fromJson(
      Map<String, dynamic>.from(_unwrap(resp) as Map),
    );
  }

  Future<({String markdown, Map<String, dynamic> payload})>
  fetchDualTreeMarkdown({
    required String periodType,
    required String date,
    String sector = '',
    String view = 'executive',
    String groupBy = 'market',
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/dual-tree/markdown', {
        'periodType': periodType,
        'date': date,
        if (sector.trim().isNotEmpty) 'sector': sector.trim(),
        'view': view,
        'groupBy': groupBy,
      }),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return (
      markdown: '${data['markdown'] ?? ''}',
      payload: Map<String, dynamic>.from((data['payload'] as Map?) ?? const {}),
    );
  }

  Future<WeeklyHybridReportModel?> fetchHybrid({
    required String periodType,
    required String date,
    String sector = '',
    bool refresh = false,
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/hybrid', {
        'periodType': periodType,
        'date': date,
        if (sector.trim().isNotEmpty) 'sector': sector.trim(),
        if (refresh) 'refresh': 'true',
      }),
      headers: _headers,
    );
    final raw = _unwrap(resp);
    if (raw is! Map) return null;
    return WeeklyHybridReportModel.fromJson(
      Map<String, dynamic>.from(raw),
    );
  }

  Future<WeeklyHybridReportModel> regenerateHybrid({
    required String periodType,
    required String date,
    String sector = '',
  }) async {
    final resp = await http.post(
      _uri('weekly-reports/hybrid/regenerate'),
      headers: _headers,
      body: jsonEncode({
        'periodType': periodType,
        'date': date,
        'sector': sector.trim(),
      }),
    );
    return WeeklyHybridReportModel.fromJson(
      Map<String, dynamic>.from(_unwrap(resp) as Map),
    );
  }

  Future<WeeklyHybridReportModel> confirmHybrid({
    required String periodType,
    required String date,
    String sector = '',
    List<String> resolvedProjectKeys = const [],
  }) async {
    final resp = await http.post(
      _uri('weekly-reports/hybrid/confirm'),
      headers: _headers,
      body: jsonEncode({
        'periodType': periodType,
        'date': date,
        'sector': sector.trim(),
        'resolvedProjectKeys': resolvedProjectKeys,
      }),
    );
    return WeeklyHybridReportModel.fromJson(
      Map<String, dynamic>.from(_unwrap(resp) as Map),
    );
  }

  Future<List<WeeklyReportHistoryItemModel>> fetchMyHistory({
    int limit = 30,
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/my-history', {'limit': '$limit'}),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => WeeklyReportHistoryItemModel.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .toList(growable: false);
  }

  Future<List<WeeklyReviewedHistoryItemModel>> fetchReviewedHistory({
    int limit = 30,
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/reviewed-history', {'limit': '$limit'}),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => WeeklyReviewedHistoryItemModel.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .toList(growable: false);
  }

  Future<List<WeeklyHybridHistoryItemModel>> fetchHybridHistory({
    String periodType = '',
    String sector = '',
    int limit = 24,
  }) async {
    final resp = await http.get(
      _uri('weekly-reports/hybrid/history', {
        if (periodType.trim().isNotEmpty) 'periodType': periodType.trim(),
        if (sector.trim().isNotEmpty) 'sector': sector.trim(),
        'limit': '$limit',
      }),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => WeeklyHybridHistoryItemModel.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .toList(growable: false);
  }

  Future<List<WeeklyReportModel>> fetchPendingReviews() async {
    final resp = await http.get(
      _uri('weekly-reports/pending-review'),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => WeeklyReportModel.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<void> withdrawReport(int reportId) async {
    final resp = await http.post(
      _uri('weekly-reports/$reportId/withdraw'),
      headers: _headers,
      body: '{}',
    );
    _unwrap(resp);
  }

  Future<void> escalateReport(
    int reportId, {
    required String action, // escalated | approved | returned
    String actorRole = 'reviewer',
    String comment = '',
  }) async {
    final resp = await http.post(
      _uri('weekly-reports/$reportId/escalate'),
      headers: _headers,
      body: jsonEncode({
        'action': action,
        'actorRole': actorRole,
        'comment': comment,
      }),
    );
    _unwrap(resp);
  }
}
