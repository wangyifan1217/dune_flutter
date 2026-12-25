import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/xflow/xflow_detail_logic.dart';
import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:dunes_app/features/xflow/xflow_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ProbationUserService extends XflowService {
  _ProbationUserService()
    : super(
        session: const AuthSession(
          phone: '1',
          userId: 1,
          token: 'x',
          apiBase: 'https://example.com',
          roles: [],
        ),
      );

  @override
  Future<List<Map<String, dynamic>>> searchOrgUsers(
    String keyword, {
    String? roleCode,
  }) async => keyword == '乙'
      ? [
          {'id': 12, 'displayName': '李四'},
        ]
      : [
          {'id': 11, 'displayName': '张三'},
        ];
}

void main() {
  for (final flagKey in ['multi', 'multiple']) {
    testWidgets('转正审批答辩参会人($flagKey:true)支持多选与校验', (tester) async {
      final values = <String, dynamic>{};
      final fields = [
        XflowField.fromJson({
          'key': 'defenseAttendees',
          'label': '答辩参会人',
          'type': 'user',
          'dataSource': 'org_user',
          flagKey: true,
          'required': true,
          'group': '答辩',
        }),
      ];
      expect(xflowMissingRequiredLabels(fields, values), ['答辩参会人']);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: XflowFormRenderer(
                  fields: fields,
                  values: values,
                  layout: const {},
                  service: _ProbationUserService(),
                  showProgressCard: false,
                  showActionBar: false,
                  onChanged: (key, value) => setState(() => values[key] = value),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField).first, '甲');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('张三').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '乙');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('李四').last);
      await tester.pumpAndSettle();

      expect((values['defenseAttendees'] as List).map((e) => e['userId']), [
        11,
        12,
      ]);
      expect(xflowMissingRequiredLabels(fields, values), isEmpty);

      final sections = buildFieldSections(
        fields,
        values,
        const XflowProposalDetail(
          id: 1,
          code: 'HRZZ-1',
          title: '转正申请',
          status: 'PENDING',
          summary: '',
          beaconId: '',
          ownerName: '',
          amountText: '',
          formValues: {},
          products: [],
          slots: [],
          createdById: 1,
          raw: {},
        ),
      );
      final item = sections.single.items.single;
      expect(item.value, '张三、李四');
      expect(item.expandable, isFalse);

      // 删除全部已选参会人后应重新拦截必填校验。
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();
      expect(values['defenseAttendees'], isEmpty);
      expect(xflowMissingRequiredLabels(fields, values), ['答辩参会人']);
    });
  }
}
