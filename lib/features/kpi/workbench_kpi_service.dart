import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../profile/work_profile_kpi.dart';
import 'kpi_followup.dart';

class WorkbenchKpiAccess {
  const WorkbenchKpiAccess({
    required this.allowed,
    this.followup = false,
    this.taskManager = false,
  });
  final bool allowed;
  final bool followup;
  final bool taskManager;
}

class WorkbenchKpiPersonRef {
  const WorkbenchKpiPersonRef({
    required this.userId,
    required this.displayName,
    this.dept = '',
    this.title = '',
  });

  final int userId;
  final String displayName;
  final String dept;
  final String title;

  factory WorkbenchKpiPersonRef.fromJson(Map<String, dynamic> json) {
    return WorkbenchKpiPersonRef(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      displayName: '${json['displayName'] ?? ''}',
      dept: '${json['departmentName'] ?? ''}',
      title: '${json['title'] ?? json['positionName'] ?? ''}',
    );
  }
}

class WorkbenchKpiTask {
  const WorkbenchKpiTask({
    required this.id,
    required this.userId,
    required this.name,
    this.userName = '',
    this.phone = '',
    this.content = '',
    this.province = '',
    this.taskType = '',
    this.startDate = '',
    this.endDate = '',
    this.tagName = '',
    this.isCounted = true,
    this.isReported = false,
  });

  final int id;
  final int userId;
  final String userName;
  final String phone;
  final String name;
  final String content;
  final String province;
  final String taskType;
  final String startDate;
  final String endDate;
  final String tagName;
  final bool isCounted;
  final bool isReported;

  factory WorkbenchKpiTask.fromJson(Map<String, dynamic> json) {
    return WorkbenchKpiTask(
      id: (json['id'] as num?)?.toInt() ?? 0,
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      userName: '${json['userName'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      name: '${json['name'] ?? ''}',
      content: '${json['content'] ?? ''}',
      province: '${json['province'] ?? ''}',
      taskType: '${json['taskType'] ?? ''}',
      startDate: '${json['startDate'] ?? ''}',
      endDate: '${json['endDate'] ?? ''}',
      tagName: '${json['tagName'] ?? ''}',
      isCounted: json['isCounted'] != false,
      isReported: json['isReported'] == true,
    );
  }

  Map<String, dynamic> toInputJson() => {
    'userId': userId,
    'name': name.trim(),
    'content': content.trim(),
    'province': province.trim(),
    'taskType': taskType.trim(),
    'startDate': startDate.trim(),
    'endDate': endDate.trim(),
    'tagName': tagName.trim(),
    'isCounted': isCounted,
    'isReported': isReported,
  };

  WorkbenchKpiTask copyWith({
    int? id,
    int? userId,
    String? userName,
    String? phone,
    String? name,
    String? content,
    String? province,
    String? taskType,
    String? startDate,
    String? endDate,
    String? tagName,
    bool? isCounted,
    bool? isReported,
  }) {
    return WorkbenchKpiTask(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      userName: userName ?? this.userName,
      phone: phone ?? this.phone,
      name: name ?? this.name,
      content: content ?? this.content,
      province: province ?? this.province,
      taskType: taskType ?? this.taskType,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      tagName: tagName ?? this.tagName,
      isCounted: isCounted ?? this.isCounted,
      isReported: isReported ?? this.isReported,
    );
  }
}

class WorkbenchKpiOverrideItem {
  const WorkbenchKpiOverrideItem({
    required this.taskId,
    this.weightPct,
    this.scoreAdj,
    this.remark = '',
  });

  final int taskId;
  final double? weightPct;
  final double? scoreAdj;
  final String remark;

  Map<String, dynamic> toJson() => {
    'taskId': taskId,
    if (weightPct != null) 'weightPct': weightPct,
    if (scoreAdj != null) 'scoreAdj': scoreAdj,
    'remark': remark.trim(),
  };
}

/// 运营商 / 能源板块间占比。随「保存变更」提交；不传表示不动。
class WorkbenchKpiCategoryWeight {
  const WorkbenchKpiCategoryWeight.manual({
    required double this.telecomPct,
    required double this.energyPct,
  }) : auto = false;

  const WorkbenchKpiCategoryWeight.auto()
    : auto = true,
      telecomPct = null,
      energyPct = null;

  final bool auto;
  final double? telecomPct;
  final double? energyPct;

  Map<String, dynamic> toJson() => auto
      ? {'auto': true}
      : {'telecomPct': telecomPct, 'energyPct': energyPct};
}

class WorkbenchKpiRubricItem {
  const WorkbenchKpiRubricItem({
    required this.key,
    required this.points,
    this.remark = '',
  });

  final String key;
  final double points;
  final String remark;

  Map<String, dynamic> toJson() => {
    'key': key,
    'points': points,
    'remark': remark.trim(),
  };
}

class WorkbenchKpiRubricImportResult {
  const WorkbenchKpiRubricImportResult({
    required this.month,
    this.imported = 0,
    this.skipped = 0,
    this.people = const [],
    this.teamHint = '',
  });

  final String month;
  final int imported;
  final int skipped;
  final List<String> people;
  final String teamHint;

  factory WorkbenchKpiRubricImportResult.fromJson(Map<String, dynamic> json) {
    final rows = json['people'] as List? ?? const [];
    final team = json['team'];
    var teamHint = '';
    if (team is Map) {
      final name = '${team['departmentName'] ?? ''}';
      final rawCoef = (team['coefficient'] as num?)?.toDouble() ?? 0;
      final project = (team['projectScore'] as num?)?.toDouble() ?? 0;
      if (name.isNotEmpty) {
        final coef = formatKpiProjectCoefficient(
          kpiProjectCoefficient(project, fallback: rawCoef),
        );
        teamHint = kpiProjectScoreOnTenScale(project)
            ? '$name 项目绩效系数 $coef（项目得分 ${formatKpiProjectScore(project)}）'
            : '$name 项目绩效系数 $coef';
      }
    }
    return WorkbenchKpiRubricImportResult(
      month: '${json['month'] ?? ''}',
      imported: (json['imported'] as num?)?.toInt() ?? 0,
      skipped: (json['skipped'] as num?)?.toInt() ?? 0,
      people: [
        for (final row in rows)
          if (row is Map)
            '${row['userName'] ?? ''} ${row['message'] ?? ''}'.trim(),
      ],
      teamHint: teamHint,
    );
  }
}

class WorkbenchKpiRubricPublishResult {
  const WorkbenchKpiRubricPublishResult({
    required this.month,
    this.notified = 0,
    this.updated = 0,
    this.pending = 0,
    this.unchanged = 0,
    this.skipped = 0,
    this.pendingNames = const [],
  });

  final String month;
  final int notified;
  final int updated;
  final int pending;
  final int unchanged;
  final int skipped;
  final List<String> pendingNames;

  factory WorkbenchKpiRubricPublishResult.fromJson(Map<String, dynamic> json) {
    final names = json['pendingNames'] as List? ?? const [];
    return WorkbenchKpiRubricPublishResult(
      month: '${json['month'] ?? ''}',
      notified: (json['published'] as num?)?.toInt() ?? (json['notified'] as num?)?.toInt() ?? 0,
      updated: (json['updated'] as num?)?.toInt() ?? 0,
      pending: (json['pending'] as num?)?.toInt() ?? 0,
      unchanged: (json['unchanged'] as num?)?.toInt() ?? 0,
      skipped: (json['skipped'] as num?)?.toInt() ?? 0,
      pendingNames: [
        for (final name in names)
          if ('$name'.trim().isNotEmpty) '$name'.trim(),
      ],
    );
  }

  int get sent => notified + updated;
}

class WorkbenchKpiService {
  WorkbenchKpiService({required this.session, http.Client? client})
    : _client = client;

  final AuthSession session;
  final http.Client? _client;

  dynamic _unwrap(http.Response response) {
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final msg = decoded is Map
          ? (decoded['message'] ?? decoded['error'] ?? decoded)
          : decoded;
      throw Exception('${msg ?? '绩效请求失败：HTTP ${response.statusCode}'}');
    }
    if (decoded is Map && decoded['success'] == false) {
      throw Exception((decoded['message'] ?? '绩效请求失败').toString());
    }
    if (decoded is Map && decoded.containsKey('data')) return decoded['data'];
    return decoded;
  }

  Future<WorkbenchKpiAccess> fetchAccess() async {
    final resp = await dunesHttpGet(session, '/kpi/access', client: _client);
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkbenchKpiAccess(
      allowed: map['allowed'] == true,
      followup: map['followup'] == true,
      taskManager: map['taskManager'] == true,
    );
  }

  Future<List<Map<String, dynamic>>> listScopeRules() async {
    final response = await dunesHttpGet(
      session,
      '/kpi/scope-rules',
      client: _client,
    );
    final data = _unwrap(response);
    return (data as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listScopeCatalog() async {
    final response = await dunesHttpGet(
      session,
      '/kpi/scope-catalog',
      client: _client,
    );
    final data = _unwrap(response);
    return (data as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listLighthouseScopeOptions() async {
    final response = await dunesHttpGet(
      session,
      '/kpi/scope-options',
      client: _client,
    );
    final data = _unwrap(response);
    return (data as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<void> saveScopeRule(Map<String, dynamic> rule) async {
    final id = (rule['id'] as num?)?.toInt() ?? 0;
    final response = id == 0
        ? await dunesHttpPost(
            session,
            '/kpi/scope-rules',
            body: jsonEncode(rule),
            client: _client,
          )
        : await dunesHttpPatch(
            session,
            '/kpi/scope-rules/$id',
            body: jsonEncode(rule),
            client: _client,
          );
    _unwrap(response);
  }

  Future<List<WorkbenchKpiTask>> listMyTasks({
    String q = '',
    bool countedOnly = false,
    String month = '',
  }) async {
    final query = <String, String>{};
    if (q.trim().isNotEmpty) query['q'] = q.trim();
    if (countedOnly) query['counted'] = '1';
    if (month.trim().isNotEmpty) query['month'] = month.trim();
    final qs = query.isEmpty
        ? ''
        : '?${query.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final resp = await dunesHttpGet(
      session,
      '/kpi/my-tasks$qs',
      client: _client,
    );
    final data = _unwrap(resp);
    final rows = data is List ? data : const [];
    return rows
        .whereType<Map>()
        .map((e) => WorkbenchKpiTask.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<WorkbenchKpiTask> createMyTask(WorkbenchKpiTask draft) async {
    final resp = await dunesHttpPost(
      session,
      '/kpi/my-tasks',
      body: jsonEncode(draft.toInputJson()),
      client: _client,
    );
    final data = _unwrap(resp);
    return WorkbenchKpiTask.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<WorkbenchKpiTask> updateMyTask(WorkbenchKpiTask draft) async {
    final resp = await dunesHttpPatch(
      session,
      '/kpi/my-tasks/${draft.id}',
      body: jsonEncode(draft.toInputJson()),
      client: _client,
    );
    final data = _unwrap(resp);
    return WorkbenchKpiTask.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> deleteMyTask(int id) async {
    final resp = await dunesHttpDelete(
      session,
      '/kpi/my-tasks/$id',
      client: _client,
    );
    _unwrap(resp);
  }

  Future<List<WorkbenchKpiTask>> listTasks({
    String q = '',
    bool countedOnly = false,
  }) async {
    final query = <String, String>{};
    if (q.trim().isNotEmpty) query['q'] = q.trim();
    if (countedOnly) query['counted'] = '1';
    final qs = query.isEmpty
        ? ''
        : '?${query.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final resp = await dunesHttpGet(session, '/kpi/tasks$qs', client: _client);
    final data = _unwrap(resp);
    final rows = data is List ? data : const [];
    return rows
        .whereType<Map>()
        .map((e) => WorkbenchKpiTask.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<WorkbenchKpiTask> createTask(WorkbenchKpiTask draft) async {
    final resp = await dunesHttpPost(
      session,
      '/kpi/tasks',
      body: jsonEncode(draft.toInputJson()),
      client: _client,
    );
    final data = _unwrap(resp);
    return WorkbenchKpiTask.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<WorkbenchKpiTask> updateTask(WorkbenchKpiTask draft) async {
    final resp = await dunesHttpPatch(
      session,
      '/kpi/tasks/${draft.id}',
      body: jsonEncode(draft.toInputJson()),
      client: _client,
    );
    final data = _unwrap(resp);
    return WorkbenchKpiTask.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> deleteTask(int id) async {
    final resp = await dunesHttpDelete(
      session,
      '/kpi/tasks/$id',
      client: _client,
    );
    _unwrap(resp);
  }

  Future<WorkProfileKpiScore> rerunScore(String month) async {
    final resp = await dunesHttpPost(
      session,
      '/kpi/score',
      body: jsonEncode({'month': month.trim()}),
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkProfileKpiScore.fromJson(map);
  }

  Future<Uint8List> exportScore(String month) async {
    final q = Uri.encodeQueryComponent(month.trim());
    final resp = await dunesHttpGet(
      session,
      '/kpi/score/export?month=$q',
      headers: const {
        'Accept':
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      },
      client: _client,
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      _unwrap(resp);
    }
    return resp.bodyBytes;
  }

  Future<WorkProfileKpiScore> fetchScore({
    required String month,
    int userId = 0,
  }) async {
    final query = <String, String>{'month': month.trim()};
    if (userId > 0) query['userId'] = '$userId';
    final qs = query.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    final resp = await dunesHttpGet(session, '/kpi/score?$qs', client: _client);
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkProfileKpiScore.fromJson(map);
  }

  Future<KpiFollowupBoard> fetchFollowup({required String month}) async {
    final q = Uri.encodeQueryComponent(month.trim());
    final resp = await dunesHttpGet(
      session,
      '/kpi/rubric-progress?month=$q',
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return KpiFollowupBoard.fromJson(map);
  }

  Future<WorkProfileKpiScore> saveOverrides({
    required String month,
    required int userId,
    required List<WorkbenchKpiOverrideItem> items,
    WorkbenchKpiCategoryWeight? categoryWeight,
  }) async {
    final resp = await dunesHttpPut(
      session,
      '/kpi/score/overrides',
      body: jsonEncode({
        'month': month.trim(),
        'userId': userId,
        'items': [for (final item in items) item.toJson()],
        if (categoryWeight != null) 'categoryWeight': categoryWeight.toJson(),
      }),
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkProfileKpiScore.fromJson(map);
  }

  Future<WorkProfileKpiScore> saveRubricScore({
    required String month,
    required int userId,
    required List<WorkbenchKpiRubricItem> items,
  }) async {
    final resp = await dunesHttpPut(
      session,
      '/kpi/rubric-score',
      body: jsonEncode({
        'month': month.trim(),
        'userId': userId,
        'items': [for (final item in items) item.toJson()],
      }),
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkProfileKpiScore.fromJson(map);
  }

  Future<WorkProfileKpiScore> saveSkip({
    required String month,
    required int userId,
    required String reason,
    String note = '',
  }) async {
    final resp = await dunesHttpPut(
      session,
      '/kpi/score/skip',
      body: jsonEncode({
        'month': month.trim(),
        'userId': userId,
        'reason': reason.trim(),
        'note': note.trim(),
      }),
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkProfileKpiScore.fromJson(map);
  }

  Future<WorkbenchKpiRubricImportResult> importRubricScore({
    required String month,
    required List<int> bytes,
    required String fileName,
  }) async {
    final req = http.MultipartRequest(
      'POST',
      dunesApiUri(
        session,
        '/kpi/rubric-score/import',
      ).replace(queryParameters: {'month': month.trim()}),
    );
    req.headers['Authorization'] = 'Bearer ${session.token}';
    req.headers['Accept'] = 'application/json';
    req.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: fileName),
    );
    final c = _client ?? http.Client();
    final streamed = await c.send(req);
    final resp = await http.Response.fromStream(streamed);
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkbenchKpiRubricImportResult.fromJson(map);
  }

  Future<WorkbenchKpiRubricPublishResult> publishRubricScore({
    required String month,
    required List<int> userIds,
  }) async {
    final resp = await dunesHttpPost(
      session,
      '/kpi/rubric-score/publish',
      body: jsonEncode({'month': month.trim(), 'userIds': userIds}),
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkbenchKpiRubricPublishResult.fromJson(map);
  }

  Future<WorkProfileKpiScore> ackRubricScore({required String month}) async {
    final q = '?month=${Uri.encodeQueryComponent(month.trim())}';
    final resp = await dunesHttpPost(
      session,
      '/kpi/rubric-ack$q',
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return WorkProfileKpiScore.fromJson(map);
  }

  Future<List<WorkbenchKpiPersonRef>> searchPeople(String q) async {
    final needle = q.trim();
    if (needle.isEmpty) return const [];
    final resp = await dunesHttpGet(
      session,
      '/org/users?q=${Uri.encodeQueryComponent(needle)}',
      client: _client,
    );
    final data = _unwrap(resp);
    final rows = data is List ? data : const [];
    return rows
        .whereType<Map>()
        .map(
          (e) => WorkbenchKpiPersonRef.fromJson(Map<String, dynamic>.from(e)),
        )
        .where((e) => e.userId > 0 && e.displayName.isNotEmpty)
        .toList();
  }

  Future<List<KpiAppeal>> listAppeals({
    required String month,
    String status = '',
  }) async {
    final query = <String, String>{'month': month.trim()};
    if (status.trim().isNotEmpty) query['status'] = status.trim();
    final qs = query.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    final resp = await dunesHttpGet(
      session,
      '/kpi/appeals?$qs',
      client: _client,
    );
    return kpiAppealsFromData(_unwrap(resp));
  }

  Future<KpiAppeal> closeAppeal(int id) async {
    return resolveAppeal(id, decision: 'approved', resolution: '已核验并完成处理');
  }

  Future<KpiAppeal> resolveAppeal(
    int id, {
    required String decision,
    required String resolution,
  }) async {
    final resp = await dunesHttpPatch(
      session,
      '/kpi/appeals/$id',
      body: jsonEncode({
        'status': 'done',
        'decision': decision.trim(),
        'resolution': resolution.trim(),
      }),
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return KpiAppeal.fromJson(map);
  }

  Future<KpiAppeal> claimAppeal(int id) async {
    final resp = await dunesHttpPost(
      session,
      '/kpi/appeals/$id/claim',
      client: _client,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return KpiAppeal.fromJson(map);
  }
}
