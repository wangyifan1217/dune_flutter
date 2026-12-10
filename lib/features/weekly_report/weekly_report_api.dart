import 'dart:convert';

import 'package:http/http.dart' as http;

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
    final resp = await http.get(
      _uri('weekly-reports/candidates', {
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'limit': '$limit',
      }),
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(_unwrap(resp) as Map);
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => WeeklyReportItemModel.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(growable: false);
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
