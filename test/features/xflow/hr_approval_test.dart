import 'dart:convert';

import 'package:dunes_app/features/xflow/approval_list_digest.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/xflow/xflow_detail_logic.dart';
import 'package:dunes_app/features/xflow/xflow_file_open.dart';
import 'package:dunes_app/features/xflow/xflow_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/material.dart';
import 'package:dunes_app/features/xflow/xflow_form_styles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/xflow/hr_approval_fields.dart';
import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';

Widget host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);
void main() {
  test('劳动关系变更按生效月份生成标题，只接受正整数人数', () {
    expect(hrLaborChangeTitle('2026-12-01'), '2026年12月员工劳动关系变更申请');
    expect(hrLaborChangeTitle('2027-01-31'), '2027年1月员工劳动关系变更申请');
    expect(hrLaborChangeTitle('2027-02-29'), '劳动关系变更申请');
    expect(validLaborChangeCount('12'), isTrue);
    for (final count in [null, '', 0, -1, '1.5', '0x10']) {
      expect(validLaborChangeCount(count), isFalse);
    }
  });

  test('劳动关系变更摘要不包含附件和原因', () {
    final lines = buildApprovalListHighlights(
      form: {
        'effectiveDate': '2026-12-01',
        'affectedCount': 12,
        'changeMatter': '合同主体变更',
        'changeReason': '内部说明',
        'attachments': [
          {'fileName': '人员名单.xlsx'},
        ],
      },
    );
    expect(lines.map((e) => e.value), ['2026-12-01', '12人', '合同主体变更']);
  });

  test('招聘摘要展示部门岗位人数，隐藏薪酬和联系方式', () {
    final lines = buildApprovalListHighlights(
      form: {
        'departmentName': '研发',
        'headcountType': '新增编制',
        'jobTitle': '开发',
        'headcount': 2,
        'salaryMin': 10000,
        'phone': 'private',
      },
    );
    expect(lines.map((l) => l.value), ['研发', '新增编制 · 开发 · 2人']);
  });

  test('人事附件忽略外部链接，通过登录会话向当前服务器请求', () async {
    const id = '0123456789abcdef0123456789abcdef';
    var count = 0;
    final client = MockClient((r) async {
      count++;
      expect(
        r.url.toString(),
        'https://flow.example.test/api/v1/hr/private-attachments/$id',
      );
      expect(r.headers['Authorization'], 'Bearer test-session');
      return http.Response.bytes([1, 2, 3], 200);
    });
    final service = XflowService(
      session: const AuthSession(
        phone: '',
        userId: 1,
        token: 'test-session',
        apiBase: 'https://flow.example.test/api/v1',
        roles: [],
      ),
      client: client,
    );
    final item = {
      'hrPrivate': true,
      'id': id,
      'url': 'https://other.example.test/document.pdf',
      'fileName': 'document.pdf',
    };
    expect(await fetchXflowAttachmentBytes(service: service, item: item), [
      1,
      2,
      3,
    ]);
    await expectLater(
      fetchXflowAttachmentBytes(
        service: service,
        item: {...item, 'id': 'invalid'},
      ),
      throwsException,
    );
    expect(count, 1);
  });
  testWidgets('部门可搜索选择，也可直接填写新部门', (t) async {
    dynamic value = '';
    final field = XflowField.fromJson({
      'key': 'departmentId',
      'type': 'select',
      'label': '部门',
      'options': [
        {'label': '研发中心', 'value': '9'},
      ],
    });
    await t.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, set) => HrSearchField(
            field: field,
            value: value,
            onChanged: (v) => set(() => value = v),
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), '研发');
    await t.pumpAndSettle();
    await t.tap(find.text('研发中心'));
    await t.pumpAndSettle();
    expect(value, '9');
    await t.enterText(find.byType(TextField), '新部门');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(value, '新部门');
  });

  testWidgets('公司搜索、多选、回车添加和去重', (t) async {
    dynamic values = <String>[];
    final field = XflowField.fromJson({
      'key': 'payEntities',
      'type': 'multiSelect',
      'label': '公司',
      'options': [
        {'label': '北海星辰', 'value': '北海星辰'},
        {'label': '上海', 'value': '上海'},
      ],
    });
    await t.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, set) => HrSearchField(
            field: field,
            value: values,
            onChanged: (v) => set(() => values = v),
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), '星辰');
    await t.pumpAndSettle();
    expect(find.text('上海'), findsNothing);
    await t.tap(find.text('北海星辰'));
    await t.pumpAndSettle();
    for (final name in ['新主体', '新主体']) {
      await t.enterText(find.byType(TextField), name);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }
    expect(values, ['北海星辰', '新主体']);
  });
  testWidgets('薪资分列，详情展示单行薪酬区间', (t) async {
    await t.pumpWidget(
      host(
        const SizedBox(
          width: 310,
          child: HrSalary(
            values: {'regularTotalSalary': 12000, 'probationTotalSalary': 9000},
          ),
        ),
      ),
    );
    expect(find.text('12000'), findsOneWidget);
    expect(find.text('9000'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(
      host(
        const HrSalary(
          range: true,
          values: {'salaryMin': 8000, 'salaryMax': 10000},
        ),
      ),
    );
    expect(find.text('8000 - 10000 元'), findsOneWidget);
  });
  testWidgets('目标首页不展开阶段，点击查看详情', (t) async {
    await t.pumpWidget(
      host(
        const HrGoalOverview(
          goals: [
            {
              'title': '目标甲',
              'progress': 60,
              'stages': [
                {
                  'title': '联调验收',
                  'progress': 100,
                  'updates': [
                    {'date': '12-01', 'note': '按期完成', 'progress': 100},
                  ],
                },
              ],
            },
          ],
        ),
      ),
    );
    expect(find.text('60%'), findsOneWidget);
    expect(find.textContaining('联调验收'), findsNothing);
    await t.tap(find.textContaining('目标甲'));
    await t.pumpAndSettle();
    expect(find.textContaining('联调验收'), findsOneWidget);
    expect(find.textContaining('按期完成'), findsOneWidget);
  });
  testWidgets('目标动态增加，备注支持换行', (t) async {
    final values = <String, dynamic>{};
    final fields = [
      XflowField.fromJson({
        'key': 'probationGoals',
        'label': '考核',
        'type': 'dynamicList',
        'itemLayout': 'card',
        'addText': '新增考核目标',
        'itemTitle': '目标',
        'required': true,
        'minItems': 1,
        'columns': [
          {'key': 'goal', 'label': '目标名称', 'type': 'text', 'required': true},
          {'key': 'description', 'label': '目标描述', 'type': 'textarea'},
        ],
      }),
    ];
    await t.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, set) => XflowFormRenderer(
            fields: fields,
            values: values,
            onChanged: (k, v) => set(() => values[k] = v),
            layout: const {},
            showProgressCard: false,
            showActionBar: false,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).last, '第一行\n第二行');
    await t.pumpAndSettle();
    await t.tap(find.textContaining('新增考核目标'));
    await t.pumpAndSettle();
    expect(values['probationGoals'].length, 2);
    expect(values['probationGoals'][0]['description'], '第一行\n第二行');
    await t.tap(find.byType(XfRemoveButton).last);
    await t.pumpAndSettle();
    expect(values['probationGoals'].length, 1);
  });

  test('劳动关系变更员工部门去重汇总与详情格式化', () {
    expect(
      formatLaborChangeEmployeeDepartments([
        {'userId': 1, 'name': '张三', 'dept': '人事部'},
        {'userId': 2, 'name': '李四', 'departmentName': '研发中心'},
        {'userId': 3, 'name': '王五', 'dept': '人事部'},
        {'userId': 4, 'name': '赵六', 'dept': ''},
      ]),
      '人事部、研发中心',
    );
    expect(
      formatLaborChangeEmployeeDepartments({'userId': 1, 'dept': '财务部'}),
      '财务部',
    );
    expect(formatLaborChangeEmployeeDepartments(null), '');
    expect(
      formatCellDisplay(
        [
          {'userId': 1, 'name': '张三', 'dept': '人事部'},
          {'userId': 2, 'name': '李四', 'dept': '研发中心'},
        ],
        {'key': 'employees', 'type': 'user'},
        const {},
      ),
      '张三（人事部）、李四（研发中心）',
    );
    expect(
      formatCellDisplay([], {'key': 'employees', 'type': 'user'}, const {}),
      '—',
    );
  });

  testWidgets('劳动关系变更明细支持多选员工自动带出部门、主体搜索与增删分组', (t) async {
    final client = MockClient((r) async {
      if (r.url.path.endsWith('/org/users')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'id': 1, 'displayName': '张三', 'departmentName': '人事部'},
              {'id': 2, 'displayName': '李四', 'departmentName': '研发中心'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });
    final service = XflowService(
      session: const AuthSession(
        phone: '',
        userId: 5,
        token: 'test-session',
        apiBase: 'https://flow.example.test/api/v1',
        roles: [],
      ),
      client: client,
    );
    final values = <String, dynamic>{};
    final fields = [
      XflowField.fromJson({
        'key': 'changeDetails',
        'label': '变更人员明细',
        'type': 'dynamicList',
        'itemLayout': 'card',
        'itemTitle': '变更人员 ',
        'addText': '添加变更人员',
        'minItems': 1,
        'required': true,
        'columns': [
          {
            'key': 'employees',
            'label': '变更人员',
            'type': 'user',
            'dataSource': 'org_user',
            'multiple': true,
            'required': true,
            'placeholder': '搜索并多选组织架构人员',
          },
          {
            'key': 'employeeDepartment',
            'label': '变更人员部门',
            'type': 'text',
            'readOnly': true,
            'placeholder': '选择变更人员后自动带出',
          },
          {
            'key': 'beforeEntity',
            'label': '变更前主体',
            'type': 'select',
            'dataSource': 'org_entity',
            'allowCustom': true,
            'hrSearch': true,
            'required': true,
            'placeholder': '搜索或输入变更前公司主体',
            'options': [
              {'label': '北海星辰', 'value': '北海星辰'},
              {'label': '上海星和', 'value': '上海星和'},
            ],
          },
          {
            'key': 'afterEntity',
            'label': '变更后主体',
            'type': 'select',
            'dataSource': 'org_entity',
            'allowCustom': true,
            'hrSearch': true,
            'required': true,
            'placeholder': '搜索或输入变更后公司主体',
            'options': [
              {'label': '北海星辰', 'value': '北海星辰'},
              {'label': '上海星和', 'value': '上海星和'},
            ],
          },
          {
            'key': 'effectiveDate',
            'label': '变更生效时间',
            'type': 'date',
            'required': true,
          },
        ],
      }),
    ];
    await t.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, set) => XflowFormRenderer(
            fields: fields,
            values: values,
            onChanged: (k, v) => set(() => values[k] = v),
            layout: const {},
            service: service,
            showProgressCard: false,
            showActionBar: false,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    // 搜索并多选两位不同部门员工，验证部门自动去重带出
    await t.enterText(find.byType(TextField).first, '张');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    await t.tap(find.text('张三 · 人事部'));
    await t.pumpAndSettle();
    expect(values['changeDetails'][0]['employeeDepartment'], '人事部');

    await t.enterText(find.byType(TextField).first, '李');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    await t.tap(find.text('李四 · 研发中心'));
    await t.pumpAndSettle();
    expect(values['changeDetails'][0]['employees'].length, 2);
    expect(values['changeDetails'][0]['employeeDepartment'], '人事部、研发中心');

    // 搜索并选择变更前/后公司主体
    final beforeSearch = find.byKey(
      const ValueKey('group-hr-search-changeDetails-0-beforeEntity'),
    );
    await t.enterText(
      find.descendant(of: beforeSearch, matching: find.byType(TextField)),
      '星辰',
    );
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: beforeSearch, matching: find.text('北海星辰')));
    await t.pumpAndSettle();
    expect(values['changeDetails'][0]['beforeEntity'], '北海星辰');

    final afterSearch = find.byKey(
      const ValueKey('group-hr-search-changeDetails-0-afterEntity'),
    );
    await t.enterText(
      find.descendant(of: afterSearch, matching: find.byType(TextField)),
      '星和',
    );
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: afterSearch, matching: find.text('上海星和')));
    await t.pumpAndSettle();
    expect(values['changeDetails'][0]['afterEntity'], '上海星和');

    // 新增和删除分组
    await t.tap(find.textContaining('添加变更人员'));
    await t.pumpAndSettle();
    expect(values['changeDetails'].length, 2);
    await t.tap(find.byType(XfRemoveButton).last);
    await t.pumpAndSettle();
    expect(values['changeDetails'].length, 1);
  });
}
