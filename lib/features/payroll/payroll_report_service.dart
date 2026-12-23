import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';

class PayrollReportAccess {
  const PayrollReportAccess({required this.allowed});
  final bool allowed;

  factory PayrollReportAccess.fromJson(Map<String, dynamic> json) =>
      PayrollReportAccess(
        allowed: json['allowed'] == true || json['access'] == true,
      );
}

class PayslipService {
  PayslipService(this.session);
  final AuthSession session;

  Future<Map<String, dynamic>> ledger({
    required String month,
    required String kind,
    String person = '',
    String department = '',
    int page = 1,
  }) async {
    final query = Uri(
      queryParameters: {
        'yearmo': month.replaceAll('-', ''),
        'kind': kind,
        'person': person,
        'department': department,
        'page': '$page',
      },
    ).query;
    return Map<String, dynamic>.from(
      _unwrap(await dunesHttpGet(session, '/payroll-ledger?$query')) as Map,
    );
  }

  Future<Map<String, dynamic>> importJobs(int page) async {
    return Map<String, dynamic>.from(
      _unwrap(await dunesHttpGet(session, '/payroll-imports?page=$page'))
          as Map,
    );
  }

  Future<void> queueImport(
    Uint8List bytes,
    String filename,
    String kind,
  ) async {
    _unwrap(
      await dunesHttpPost(
        session,
        '/payroll-imports',
        body: jsonEncode({
          'content': base64Encode(bytes),
          'filename': filename,
          'kind': kind,
        }),
      ),
    );
  }

  dynamic _unwrap(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        (decoded is Map && decoded['success'] == false)) {
      throw Exception(
        decoded is Map
            ? (decoded['message'] ?? decoded['error'] ?? '请求失败')
            : '请求失败',
      );
    }
    return decoded is Map && decoded.containsKey('data')
        ? decoded['data']
        : decoded;
  }

  Future<bool> configured() async {
    final data = _unwrap(
      await dunesHttpGet(session, '/payslip/password-status'),
    );
    return data is Map && data['configured'] == true;
  }

  Future<void> setPassword(String password) async {
    _unwrap(
      await dunesHttpPost(
        session,
        '/payslip/password',
        body: jsonEncode({'password': password}),
      ),
    );
  }

  Future<void> requestResetCode() async {
    _unwrap(await dunesHttpPost(session, '/payslip/reset-code', body: '{}'));
  }

  Future<void> resetPassword(String code, String password) async {
    _unwrap(
      await dunesHttpPost(
        session,
        '/payslip/reset-password',
        body: jsonEncode({'code': code, 'password': password}),
      ),
    );
  }

  /// [viewAs] 切换到其他员工的视角，需要后端 tag4_view_as 授权。
  Future<Map<String, dynamic>> personalPayroll(
    String month, {
    int? viewAs,
  }) async {
    final data = _unwrap(
      await dunesHttpGet(
        session,
        '/tag4/my-payroll?yearmo=${month.replaceAll('-', '')}'
        '${viewAs == null ? '' : '&viewAs=$viewAs'}',
      ),
    );
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> scopedPayroll(
    String month, {
    String? scopeView,
  }) async {
    final query = Uri(
      queryParameters: {
        'yearmo': month.replaceAll('-', ''),
        if (scopeView != null) 'scopeView': scopeView,
      },
    ).query;
    final data = _unwrap(
      await dunesHttpGet(session, '/tag4/scoped-payroll?$query'),
    );
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> fetchMyPayslip(String month) async {
    final yearmo = month.replaceAll('-', '');
    final data = _unwrap(
      await dunesHttpGet(session, '/payslip/my?yearmo=$yearmo'),
    );
    return Map<String, dynamic>.from((data as Map)['amounts'] as Map);
  }

  Future<Map<String, dynamic>> view(String month, String password) async {
    final data = _unwrap(
      await dunesHttpPost(
        session,
        '/payslip/view',
        body: jsonEncode({
          'yearmo': month.replaceAll('-', ''),
          'password': password,
        }),
      ),
    );
    return Map<String, dynamic>.from((data as Map)['amounts'] as Map);
  }

  Future<List<Map<String, dynamic>>> preview(Uint8List bytes) async {
    final data = _unwrap(
      await dunesHttpPost(
        session,
        '/payroll-reports/payslip-import-preview',
        body: jsonEncode({'content': base64Encode(bytes)}),
      ),
    );
    return ((data as Map)['rows'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> import(
    Uint8List bytes, {
    required bool overwrite,
    required List<Map<String, dynamic>> preview,
  }) async {
    _unwrap(
      await dunesHttpPost(
        session,
        '/payroll-reports/payslip-import',
        body: jsonEncode({
          'content': base64Encode(bytes),
          'overwrite': overwrite,
          'preview': [
            for (final row in preview)
              {
                'userId': row['userId'],
                'yearmo': row['yearmo'],
                'version': row['version'],
              },
          ],
        }),
      ),
    );
  }
}

class PayrollReportSheet {
  const PayrollReportSheet({
    required this.reportId,
    required this.subReportId,
    required this.name,
  });

  final String reportId;
  final String subReportId;
  final String name;

  factory PayrollReportSheet.fromJson(Map<String, dynamic> json) {
    return PayrollReportSheet(
      reportId: '${json['reportId'] ?? json['id'] ?? ''}',
      subReportId:
          '${json['subReportId'] ?? json['sheetId'] ?? json['subId'] ?? ''}',
      name:
          '${json['subReportName'] ?? json['sheetName'] ?? json['name'] ?? json['reportName'] ?? '未命名报表'}',
    );
  }
}

class PayrollReportTable {
  const PayrollReportTable({required this.columns, required this.rows});
  final List<PayrollReportColumn> columns;
  final List<Map<String, dynamic>> rows;

  factory PayrollReportTable.fromJson(Object? raw) {
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final rawRows = data['rows'] ?? data['list'] ?? data['items'] ?? const [];
    final rows = rawRows is List
        ? rawRows
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
        : <Map<String, dynamic>>[];
    final rawColumns =
        data['columns'] ?? data['headers'] ?? data['fields'] ?? const [];
    final columns = rawColumns is List
        ? rawColumns
              .map((value) {
                if (value is Map) {
                  return PayrollReportColumn.fromJson(
                    Map<String, dynamic>.from(value),
                  );
                }
                final key = '$value';
                return PayrollReportColumn(key: key, name: key);
              })
              .where((value) => value.key.isNotEmpty)
              .toList()
        : <PayrollReportColumn>[];
    return PayrollReportTable(
      columns: columns.isNotEmpty
          ? columns
          : rows
                .expand((row) => row.keys)
                .toSet()
                .map((key) => PayrollReportColumn(key: key, name: key))
                .toList(growable: false),
      rows: rows,
    );
  }
}

class PayrollReportColumn {
  const PayrollReportColumn({required this.key, required this.name});
  final String key;
  final String name;

  factory PayrollReportColumn.fromJson(Map<String, dynamic> json) {
    final key = '${json['key'] ?? json['field'] ?? json['name'] ?? ''}';
    return PayrollReportColumn(
      key: key,
      name: '${json['name'] ?? json['label'] ?? key}',
    );
  }
}

class PayrollReportService {
  PayrollReportService({required this.session, http.Client? client})
    : _client = client;
  final AuthSession session;
  final http.Client? _client;

  dynamic _unwrap(http.Response response) {
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map
          ? decoded['message'] ?? decoded['error']
          : decoded;
      throw Exception('${message ?? '工资报表请求失败：HTTP ${response.statusCode}'}');
    }
    if (decoded is Map && decoded['success'] == false) {
      throw Exception('${decoded['message'] ?? '工资报表请求失败'}');
    }
    return decoded is Map && decoded.containsKey('data')
        ? decoded['data']
        : decoded;
  }

  Future<PayrollReportAccess> fetchAccess() async {
    final response = await dunesHttpGet(
      session,
      '/payroll-reports/access',
      client: _client,
    );
    final data = _unwrap(response);
    return PayrollReportAccess.fromJson(
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
    );
  }

  Future<List<PayrollReportSheet>> listSheets(String yearmo) async {
    final response = await dunesHttpGet(
      session,
      '/payroll-reports?yearmo=${Uri.encodeQueryComponent(yearmo)}',
      client: _client,
    );
    final data = _unwrap(response);
    final root = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    final source = data is List
        ? data
        : root['reports'] ?? root['sheets'] ?? root['items'] ?? const [];
    final output = <PayrollReportSheet>[];
    if (source is List) {
      for (final item in source.whereType<Map>()) {
        final report = Map<String, dynamic>.from(item);
        final children = report['sheets'] ?? report['subReports'];
        if (children is List) {
          for (final child in children.whereType<Map>()) {
            output.add(
              PayrollReportSheet.fromJson({
                ...report,
                ...Map<String, dynamic>.from(child),
              }),
            );
          }
        } else {
          output.add(PayrollReportSheet.fromJson(report));
        }
      }
    }
    return output.where((sheet) => sheet.reportId.isNotEmpty).toList();
  }

  Future<void> sync(String yearmo) async {
    final response = await dunesHttpPost(
      session,
      '/payroll-reports/sync',
      body: jsonEncode({'yearmo': yearmo}),
      client: _client,
    );
    _unwrap(response);
  }

  Future<PayrollReportTable> fetchRows({
    required String yearmo,
    required PayrollReportSheet sheet,
    String q = '',
  }) async {
    final query = <String, String>{
      'yearmo': yearmo,
      'reportId': sheet.reportId,
      if (sheet.subReportId.isNotEmpty) 'subReportId': sheet.subReportId,
      if (q.trim().isNotEmpty) 'q': q.trim(),
    };
    final response = await dunesHttpGet(
      session,
      '/payroll-reports/rows?${_query(query)}',
      client: _client,
    );
    return PayrollReportTable.fromJson(_unwrap(response));
  }

  Future<Uint8List> export({
    required String yearmo,
    required PayrollReportSheet sheet,
    String q = '',
  }) async {
    final response = await dunesHttpGet(
      session,
      '/payroll-reports/export?${_query({'yearmo': yearmo, 'reportId': sheet.reportId, if (sheet.subReportId.isNotEmpty) 'subReportId': sheet.subReportId, if (q.trim().isNotEmpty) 'q': q.trim()})}',
      headers: const {
        'Accept':
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      },
      client: _client,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _unwrap(response);
    }
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> createShare({
    required String yearmo,
    required PayrollReportSheet sheet,
    required String kind,
    required String department,
    String personName = '',
  }) async {
    final response = await dunesHttpPost(
      session,
      '/payroll-reports/shares',
      body: jsonEncode({
        'yearmo': yearmo,
        'reportId': sheet.reportId,
        'subReportId': sheet.subReportId,
        'kind': kind,
        'department': department,
        if (personName.isNotEmpty) 'personName': personName,
      }),
      client: _client,
    );
    final data = _unwrap(response);
    return data is Map<String, dynamic>
        ? data
        : Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> fetchShare(String shareRef) async {
    final response = await dunesHttpGet(
      session,
      '/payroll-reports/shares/${Uri.encodeComponent(shareRef)}',
      client: _client,
    );
    final data = _unwrap(response);
    return data is Map<String, dynamic>
        ? data
        : Map<String, dynamic>.from(data as Map);
  }

  Future<void> revokeShare(String shareRef) async {
    final response = await dunesHttpDelete(
      session,
      '/payroll-reports/shares/${Uri.encodeComponent(shareRef)}',
      client: _client,
    );
    _unwrap(response);
  }

  String _query(Map<String, String> values) => values.entries
      .map(
        (entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
      )
      .join('&');
}
