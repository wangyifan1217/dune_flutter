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
}
