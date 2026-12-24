import 'dart:convert';

import '../../../core/http/session_http.dart';
import '../../auth/auth_session.dart';
import '../../hr_performance/hr_performance_service.dart';

// 11 月尚未评分，仅本期月度沙丘沿用 10 月绩效。
String tag4PerformanceMonth(String month) =>
    month == '2026-11' ? '2026-10' : month;

/// 一个指标的当月值和环比。[momPct] 为 null 表示上月没有可比的数据。
class Tag4Figure {
  const Tag4Figure(this.value, [this.momPct]);

  static Tag4Figure? parse(Object? raw) {
    if (raw is! Map) return null;
    final value = _number(raw['value']);
    return value == null ? null : Tag4Figure(value, _number(raw['momPct']));
  }

  final double value;
  final double? momPct;
}

/// 灯塔里的一个项目（产品 × 省份 / 渠道）。
class Tag4LighthouseTask {
  const Tag4LighthouseTask({
    required this.name,
    required this.weight,
    required this.score,
    required this.revenue,
    required this.profit,
    this.province = '',
    this.users,
  });

  final String name;
  final String province;

  /// 在这个人总分里的占比，0~100。
  final double weight;
  final double score;
  final Tag4Figure revenue;
  final Tag4Figure profit;
  final Tag4Figure? users;
}

/// 一个人当月的灯塔情况，口径和「月度绩效考评」一致。
class Tag4Lighthouse {
  const Tag4Lighthouse({
    required this.userId,
    required this.revenue,
    required this.profit,
    required this.tasks,
    this.score,
    this.users,
    this.skipLabel = '',
  });

  static Tag4Lighthouse? parse(Object? raw) {
    if (raw is! Map) return null;
    final userId = _number(raw['userId'])?.toInt() ?? 0;
    final tasks = <Tag4LighthouseTask>[
      for (final item in _maps(raw['tasks']))
        Tag4LighthouseTask(
          name: '${item['name'] ?? ''}',
          province: '${item['province'] ?? ''}',
          weight: _number(item['weightPct']) ?? 0,
          score: _number(item['score']) ?? 0,
          revenue: Tag4Figure.parse(item['revenue']) ?? const Tag4Figure(0),
          profit: Tag4Figure.parse(item['profit']) ?? const Tag4Figure(0),
          users: Tag4Figure.parse(item['users']),
        ),
    ];
    if (userId <= 0 || tasks.isEmpty) return null;
    return Tag4Lighthouse(
      userId: userId,
      score: _number(raw['score']),
      skipLabel: '${raw['skipLabel'] ?? ''}',
      revenue: Tag4Figure.parse(raw['revenue']) ?? const Tag4Figure(0),
      profit: Tag4Figure.parse(raw['profit']) ?? const Tag4Figure(0),
      users: Tag4Figure.parse(raw['users']),
      tasks: tasks,
    );
  }

  final int userId;

  /// 灯塔得分。null 表示本月不考核（见 [skipLabel]）或还没有分。
  final double? score;
  final String skipLabel;
  final Tag4Figure revenue;
  final Tag4Figure profit;
  final Tag4Figure? users;
  final List<Tag4LighthouseTask> tasks;
}

class Tag4PerformanceLine {
  const Tag4PerformanceLine(this.name, this.weight, this.score);

  final String name;
  final double weight;
  final double? score;
}

/// 一个人当月的绩效考核进度和结果。没公布、又没有权限看草稿时只有环节。
class Tag4Performance {
  const Tag4Performance({
    required this.stage,
    required this.released,
    this.total,
    this.grade = '',
    this.coefficient,
    this.lines = const [],
  });

  factory Tag4Performance.fromRecord(HrPerformanceRecord record) {
    final show = record.scoresVisible;
    return Tag4Performance(
      stage: record.stage,
      released: record.released,
      total: show ? _number(record.snapshot['total']) : null,
      grade: show ? '${record.snapshot['grade'] ?? ''}'.trim() : '',
      coefficient: show ? _number(record.snapshot['coefficient']) : null,
      lines: _lines(record.lines, show),
    );
  }

  static Tag4Performance? parse(Object? raw) {
    if (raw is! Map) return null;
    return Tag4Performance(
      stage: '${raw['stage'] ?? ''}',
      released: raw['released'] == true,
      total: _number(raw['total']),
      grade: '${raw['grade'] ?? ''}'.trim(),
      coefficient: _number(raw['coefficient']),
      lines: _lines(_maps(raw['lines']), true),
    );
  }

  static List<Tag4PerformanceLine> _lines(
    Iterable<Map<String, dynamic>> rows,
    bool show,
  ) => [
    for (final row in rows)
      Tag4PerformanceLine(
        '${row['name'] ?? ''}',
        _number(row['weight']) ?? 0,
        show ? _number(row['score']) : null,
      ),
  ];

  /// 卡片上的 7 步。待发终审和总裁办终审合成一步，确认和面谈合成一步。
  static const List<String> steps = ['自评', '初评', '校准', 'HR', '终审', '确认', '归档'];

  final String stage;
  final bool released;
  final double? total;
  final String grade;
  final double? coefficient;
  final List<Tag4PerformanceLine> lines;

  String get stageLabel => hrPerformanceStageLabels[stage] ?? stage;

  /// 走到第几步，1~7；还没发起是 0，免考核是 null。
  int? get step => switch (stage) {
    'self' => 1,
    'review' => 2,
    'calibration' => 3,
    'hr' => 4,
    'ready_final' || 'final' => 5,
    'result' || 'interview' => 6,
    'archived' => 7,
    'exempt' => null,
    _ => 0,
  };
}

class Tag4HistoryPoint {
  const Tag4HistoryPoint({
    required this.month,
    this.revenue,
    this.stage = '',
    this.grade = '',
  });

  final String month;
  final double? revenue;
  final String stage;
  final String grade;

  int get monthNumber => int.tryParse(month.split('-').last) ?? 0;
}

enum Tag4LighthouseStatus {
  ready,

  /// 灯塔库暂时读不到，绩效仍然可用。
  unavailable,

  /// 没有权限看这个范围的灯塔明细。
  forbidden,
}

/// 某个视角、某个月里所有人的灯塔和（授权补充的）绩效。
class Tag4PersonCards {
  const Tag4PersonCards({
    required this.status,
    this.lighthouse = const {},
    this.performance = const {},
  });

  final Tag4LighthouseStatus status;
  final Map<int, Tag4Lighthouse> lighthouse;

  /// 只有授权看全公司的人才有，补上人事接口没给到的已公布结果。
  final Map<int, Tag4Performance> performance;

  static Future<Tag4PersonCards> fetch(
    AuthSession session, {
    required String month,
    required String scopeView,
    int? viewAs,
  }) async {
    final query = Uri(
      queryParameters: {
        'month': month,
        'scopeView': scopeView,
        if (tag4PerformanceMonth(month) != month)
          'performanceMonth': tag4PerformanceMonth(month),
        if (viewAs != null) 'viewAs': '$viewAs',
      },
    ).query;
    final response = await dunesHttpGet(session, '/tag4/lighthouse?$query');
    if (response.statusCode == 403) {
      return const Tag4PersonCards(status: Tag4LighthouseStatus.forbidden);
    }
    final data = _data(response.statusCode, response.bodyBytes);
    if (data['month'] != month) {
      throw const FormatException('Invalid Tag4 lighthouse');
    }
    final people = _maps(data['people']).map(Tag4Lighthouse.parse).nonNulls;
    return Tag4PersonCards(
      status: data['status'] == 'ready'
          ? Tag4LighthouseStatus.ready
          : Tag4LighthouseStatus.unavailable,
      lighthouse: {for (final person in people) person.userId: person},
      performance: {
        if ((data['performanceMonth'] ?? month) == tag4PerformanceMonth(month))
          for (final row in _maps(data['performance']))
            if (_number(row['userId']) case final id?)
              id.toInt(): Tag4Performance.parse(row)!,
      },
    );
  }

  /// 一个人近 6 个月的营收和档位，从早到晚。
  static Future<List<Tag4HistoryPoint>> fetchHistory(
    AuthSession session, {
    required String month,
    required int userId,
  }) async {
    final response = await dunesHttpGet(
      session,
      '/tag4/person-history?month=${Uri.encodeQueryComponent(month)}'
      '&userId=$userId',
    );
    final data = _data(response.statusCode, response.bodyBytes);
    return [
      for (final row in _maps(data['months']))
        Tag4HistoryPoint(
          month: '${row['month'] ?? ''}',
          revenue: _number(row['revenue']),
          stage: '${row['stage'] ?? ''}',
          grade: '${row['grade'] ?? ''}'.trim(),
        ),
    ];
  }

  static Map<String, dynamic> _data(int statusCode, List<int> bytes) {
    if (statusCode != 200) {
      throw StateError('Tag4 lighthouse HTTP $statusCode');
    }
    final body = jsonDecode(utf8.decode(bytes));
    if (body is! Map || body['success'] != true || body['data'] is! Map) {
      throw const FormatException('Invalid Tag4 lighthouse');
    }
    return Map<String, dynamic>.from(body['data'] as Map);
  }
}

/// 营收、利润按万、亿压短；后端给的是元。
String tag4CompactMoney(double yuan) {
  final abs = yuan.abs();
  if (abs >= 100000000) return '${(yuan / 100000000).toStringAsFixed(2)} 亿';
  if (abs >= 1000000) return '${(yuan / 10000).toStringAsFixed(0)} 万';
  if (abs >= 10000) return '${(yuan / 10000).toStringAsFixed(1)} 万';
  return yuan.toStringAsFixed(0);
}

String tag4CompactCount(double value) {
  if (value.abs() >= 1000000) return '${(value / 10000).toStringAsFixed(0)} 万';
  return value.round().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
}

/// 环比文字：+12.6%、−8.3%、持平；没有可比的上月是空。
String tag4MomText(double? pct) {
  if (pct == null) return '';
  if (pct.abs() < 0.05) return '持平';
  final text = pct.abs() >= 1000
      ? '超 10 倍'
      : '${pct.abs().toStringAsFixed(1)}%';
  return '${pct > 0 ? '+' : '−'}$text';
}

double? _number(Object? value) => value is num
    ? value.toDouble()
    : (value is String ? double.tryParse(value) : null);

Iterable<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map>().map((row) => Map<String, dynamic>.from(row))
    : const [];
