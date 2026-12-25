import 'package:dunes_app/features/xflow/approval_list_digest.dart';
import 'package:dunes_app/features/xflow/xflow_detail_logic.dart';
import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fields = [
    XflowField.fromJson({
      'key': 'hasEmploymentLegalRisk',
      'label': '是否存在用工/法务风险',
      'type': 'select',
      'required': true,
      'group': '工作经历',
      'options': [
        {'label': '否', 'value': '否'},
        {'label': '是', 'value': '是'},
      ],
      'guide': '记录与前单位的纠纷、仲裁、诉讼等情况；若选择「是」请补充说明',
    }),
    XflowField.fromJson({
      'key': 'employmentLegalRiskDetail',
      'label': '用工/法务风险说明',
      'type': 'textarea',
      'group': '工作经历',
      'visibleWhen': 'hasEmploymentLegalRisk=是',
      'requiredWhen': 'hasEmploymentLegalRisk=是',
      'placeholder': '请说明与前单位的纠纷、仲裁、诉讼等具体情况',
    }),
  ];

  test('入职用工/法务风险必填与条件说明校验', () {
    expect(xflowMissingRequiredLabels(fields, {}), ['是否存在用工/法务风险']);
    expect(
      xflowMissingRequiredLabels(fields, {'hasEmploymentLegalRisk': '否'}),
      isEmpty,
    );
    expect(
      xflowMissingRequiredLabels(fields, {'hasEmploymentLegalRisk': '是'}),
      ['用工/法务风险说明'],
    );
    expect(
      xflowMissingRequiredLabels(fields, {
        'hasEmploymentLegalRisk': '是',
        'employmentLegalRiskDetail': '   ',
      }),
      ['用工/法务风险说明'],
    );
    expect(
      xflowMissingRequiredLabels(fields, {
        'hasEmploymentLegalRisk': '是',
        'employmentLegalRiskDetail': '存在劳动仲裁待开庭',
      }),
      isEmpty,
    );
  });

  test('详情仅在选择有风险时展示风险说明', () {
    const detail = XflowProposalDetail(
      id: 1,
      code: 'HRRZ-1',
      title: '入职申请 · 研发部 工程师 张三',
      status: 'pending',
      summary: '',
      beaconId: '',
      ownerName: '',
      amountText: '',
      formValues: {},
      products: [],
      slots: [],
      createdById: 1,
      raw: {},
    );

    final hidden = buildFieldSections(fields, {
      'hasEmploymentLegalRisk': '否',
      'employmentLegalRiskDetail': '旧说明不应显示',
    }, detail);
    expect(hidden.single.items.map((item) => item.label), ['是否存在用工/法务风险']);
    expect(hidden.single.items.single.value, '否');

    final shown = buildFieldSections(fields, {
      'hasEmploymentLegalRisk': '是',
      'employmentLegalRiskDetail': '存在劳动仲裁待开庭',
    }, detail);
    expect(shown.single.items.map((item) => item.label), [
      '是否存在用工/法务风险',
      '用工/法务风险说明',
    ]);
    expect(shown.single.items.last.value, '存在劳动仲裁待开庭');
  });

  test('入职列表摘要不泄露用工/法务风险字段', () {
    final lines = buildApprovalListHighlights(
      form: {
        'departmentName': '研发部',
        'name': '张三',
        'jobTitle': '工程师',
        'hireDate': '2026-12-30',
        'probationBaseSalary': 10000,
        'hasEmploymentLegalRisk': '是',
        'employmentLegalRiskDetail': '内部风险明细',
      },
    );
    expect(lines.map((l) => l.value), ['研发部', '张三', '工程师 · 入职 2026-12-30']);
  });

  testWidgets('表单按风险选择联动显示说明输入框', (tester) async {
    final values = <String, dynamic>{'hasEmploymentLegalRisk': '否'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => XflowFormRenderer(
                fields: fields,
                values: values,
                onChanged: (k, v) => setState(() => values[k] = v),
                layout: const {'hrForm': 'hr-onboarding'},
                showProgressCard: false,
                showActionBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('是否存在用工/法务风险'), findsOneWidget);
    expect(
      find.text('记录与前单位的纠纷、仲裁、诉讼等情况；若选择「是」请补充说明'),
      findsOneWidget,
    );
    expect(find.text('用工/法务风险说明'), findsNothing);

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('是').last);
    await tester.pumpAndSettle();
    expect(find.text('用工/法务风险说明'), findsOneWidget);

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('否').last);
    await tester.pumpAndSettle();
    expect(find.text('用工/法务风险说明'), findsNothing);
  });
}
