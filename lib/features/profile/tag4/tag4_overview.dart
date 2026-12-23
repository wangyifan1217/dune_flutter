import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/http/session_http.dart';
import '../../auth/auth_session.dart';
import '../../tasks/task_models.dart';
import '../work_profile_service.dart';
import 'tag4_models.dart';

class Tag4Overview {
  const Tag4Overview(
    this.scope,
    this.departments,
    this.teamUserIds,
    this.people, {
    this.tasks = const [],
    this.hasTaskSource = false,
    this.windowDays = 30,
    this.windowLabel = '近 30 天',
    this.canViewAs = false,
    this.trend = const [],
  });

  final String scope;
  final List<Tag4OrganizationDepartment> departments;
  final Set<int> teamUserIds;
  final Map<int, Tag4OverviewPerson> people;
  final List<TaskItem> tasks;
  final bool hasTaskSource;
  final int windowDays;
  final String windowLabel;
  final bool canViewAs;

  /// 只在切换到其他员工时由后端带回；本人的走工作画像接口。
  final List<WorkProfileTrendPoint> trend;

  /// [windowDays] 传 30 / 60 / 90 走滚动窗口，传 0 按自然月计分。
  /// [viewAs] 只对个人视角有效，需要后端授权。
  static Future<Tag4Overview> fetch(
    AuthSession session,
    String month, {
    int windowDays = 30,
    String scopeView = 'personal',
    int? viewAs,
  }) async {
    final subject = scopeView == 'personal' ? viewAs : null;
    final query = StringBuffer(
      '/tag4/overview?month=${Uri.encodeQueryComponent(month)}'
      '&scopeView=${Uri.encodeQueryComponent(scopeView)}',
    );
    if (windowDays == 30 || windowDays == 60 || windowDays == 90) {
      query.write('&windowDays=$windowDays');
    }
    if (subject != null) {
      query.write('&viewAs=$subject');
    } else if (scopeView == 'personal') {
      query.write('&includeTasks=false');
    }
    final response = await dunesHttpGet(session, query.toString());
    if (response.statusCode == 403) {
      return const Tag4Overview('none', [], {}, {});
    }
    if (response.statusCode != 200) {
      throw StateError('Tag4 overview HTTP ${response.statusCode}');
    }
    final envelope = _object(jsonDecode(utf8.decode(response.bodyBytes)));
    final data = _object(envelope['data']);
    final scope = data['scope'];
    if (envelope['success'] != true ||
        data['month'] != month ||
        scope is! String ||
        !const {'none', 'self', 'team', 'all'}.contains(scope) ||
        data['people'] is! List ||
        data['departments'] is! List ||
        data['teamUserIds'] is! List) {
      throw const FormatException('Invalid Tag4 overview');
    }

    final departments =
        _rows(scopeView == 'personal' ? null : data['departments'])
            .where((row) => _id(row['id']) > 0)
            .map(
              (row) => Tag4OrganizationDepartment(
                id: _id(row['id']),
                parentId: _id(row['parentId']) > 0
                    ? _id(row['parentId'])
                    : null,
                name: '${row['name'] ?? ''}',
              ),
            )
            .toList(growable: false);
    final teamUserIds =
        (scopeView == 'personal' ? const [] : data['teamUserIds'] as List)
            .map(_id)
            .where((id) => id > 0)
            .toSet();
    final people = <int, Tag4OverviewPerson>{};
    for (final row in _rows(data['people'])) {
      final userId = _id(row['userId']);
      if (userId <= 0 ||
          (scopeView == 'personal' &&
              userId != (subject ?? session.userId)) ||
          (scopeView == 'team' &&
              userId != session.userId &&
              !teamUserIds.contains(userId))) {
        continue;
      }
      final profile = WorkProfileSafePerson.fromJson({
        'userId': userId,
        'name': row['name'],
        'title': row['title'],
        'departmentId': _id(row['departmentId']),
        'departmentName': row['departmentName'],
      });
      people[userId] = Tag4OverviewPerson(
        profile,
        tag4Dimensions(row['dimensions']),
        '${row['profile'] ?? ''}'.trim(),
      );
    }
    final hasTaskSource =
        data['tasksStatus'] == 'ready' && data['tasks'] is List;
    final tasks = [
      if (hasTaskSource)
        for (final row in _rows(data['tasks']))
          if (_id(row['id']) > 0 && people.containsKey(_id(row['ownerUserId'])))
            TaskItem.fromJson(row),
    ];
    final resolvedWindowDays = _id(data['windowDays']) > 0
        ? _id(data['windowDays'])
        : windowDays;
    final resolvedWindowLabel = '${data['windowLabel'] ?? ''}'.trim().isNotEmpty
        ? '${data['windowLabel']}'.trim()
        : '近 $resolvedWindowDays 天';
    return Tag4Overview(
      scope,
      departments,
      teamUserIds,
      people,
      tasks: tasks,
      hasTaskSource: hasTaskSource,
      windowDays: resolvedWindowDays,
      windowLabel: resolvedWindowLabel,
      canViewAs: data['canViewAs'] == true,
      trend: tag4Trend(data['trend']),
    );
  }
}

class Tag4OverviewPerson {
  const Tag4OverviewPerson(this.profile, this.dimensions, this.scoringProfile);

  final WorkProfileSafePerson profile;
  final List<Tag4DimensionScore> dimensions;
  final String scoringProfile;
}

List<WorkProfileTrendPoint> tag4Trend(Object? value) =>
    _rows(value).map(WorkProfileTrendPoint.fromJson).toList(growable: false);

List<Tag4DimensionScore> tag4Dimensions([Object? value]) {
  const labels = {
    Tag4DimensionKind.task: ('任务交付力', Color(0xFF7B5CD8)),
    Tag4DimensionKind.collaboration: ('协同响应力', Color(0xFF3B6E96)),
    Tag4DimensionKind.knowledge: ('知识沉淀力', Color(0xFF2F8F7E)),
    Tag4DimensionKind.ai: ('AI 提效力', Color(0xFFB07A2B)),
  };
  final byKey = {for (final row in _rows(value)) '${row['key']}': row};
  return [
    for (final entry in labels.entries)
      _dimension(
        entry.key,
        entry.value.$1,
        entry.value.$2,
        byKey[entry.key.name],
      ),
  ];
}

Tag4DimensionScore _dimension(
  Tag4DimensionKind kind,
  String name,
  Color color,
  Map<String, dynamic>? row,
) {
  final status = '${row?['status'] ?? 'unavailable'}';
  final score = row?['score'];
  final numericScore = score is num ? score : null;
  final hasData =
      (status == 'ready' || status == 'partial') && numericScore != null;
  final rows = _rows(row?['evidence']).toList();
  final rawWeights = row?['weights'];
  final weights = rawWeights is List ? rawWeights : const [];
  return Tag4DimensionScore(
    name: name,
    color: color,
    kind: kind,
    score: numericScore?.round().clamp(0, 100) ?? 0,
    hasData: hasData,
    status: status,
    hint: '${row?['explanation'] ?? ''}'.trim(),
    evidence: [
      for (var i = 0; i < rows.length; i++)
        Tag4DimensionEvidence(
          source: '${rows[i]['source'] ?? ''}',
          label: '${rows[i]['label'] ?? ''}',
          numerator: _number(rows[i]['numerator']),
          denominator: _number(rows[i]['denominator']),
          weight: i < weights.length ? _number(weights[i]) : null,
        ),
    ],
  );
}

Map<String, dynamic> _object(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

Iterable<Map<String, dynamic>> _rows(Object? value) =>
    value is List ? value.whereType<Map>().map(_object) : const [];

int _id(Object? value) => _number(value)?.toInt() ?? 0;

num? _number(Object? value) =>
    value is num ? value : num.tryParse('${value ?? ''}');
