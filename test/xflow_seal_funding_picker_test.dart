import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/xflow/xflow_detail_logic.dart';
import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:dunes_app/features/xflow/xflow_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class SealService extends XflowService {
  bool failFunding = false;
  SealService()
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
  Future<List<Map<String, dynamic>>> searchCompletedProposalIntakes(
    String query,
  ) async => [
    {'id': 1, 'code': 'TA-1', 'title': '销售提案', 'kind': 'sales'},
  ];

  @override
  Future<Map<String, dynamic>> fetchApprovedFundingProposals({
    String query = '',
    int page = 1,
    int pageSize = 20,
  }) async {
    if (failFunding) throw Exception('funding unavailable');
    return {
      'items': [
        {
          'id': 2,
          'code': 'ZJ-2',
          'title': '资金提案',
          'kind': 'funding',
          'source': 'funding_proposal',
        },
      ],
    };
  }

  @override
  Future<List<Map<String, dynamic>>> searchOrgUsers(
    String keyword, {
    String? roleCode,
  }) async => keyword == '第二'
      ? [
          {'id': 4, 'displayName': '第二同事'},
        ]
      : [
          {'id': 3, 'displayName': '协助同事'},
        ];
}

void main() {
  testWidgets('资金提案服务暂时不可用时仍可选择销售提案', (tester) async {
    final service = SealService()..failFunding = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XflowFormRenderer(
            fields: [
              XflowField.fromJson({
                'key': 'linkedProposal',
                'label': '关联提案',
                'type': 'proposal',
                'includeFunding': true,
              }),
            ],
            values: const {},
            layout: const {},
            service: service,
            showProgressCard: false,
            showActionBar: false,
            onChanged: (_, _) {},
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(find.text('[销售] TA-1 · 销售提案'), findsOneWidget);
  });
  testWidgets('非合同用印可选择资金提案及多名协助人员', (tester) async {
    final values = <String, dynamic>{};
    final fields = [
      XflowField.fromJson({
        'key': 'linkedProposal',
        'label': '关联提案',
        'type': 'proposal',
        'includeFunding': true,
      }),
      XflowField.fromJson({
        'key': 'assistants',
        'label': '协助人员',
        'type': 'user',
        'multiple': true,
      }),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: XflowFormRenderer(
                fields: fields,
                values: values,
                layout: const {},
                service: SealService(),
                showProgressCard: false,
                showActionBar: false,
                onChanged: (key, value) => setState(() => values[key] = value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(find.text('[销售] TA-1 · 销售提案'), findsOneWidget);
    await tester.tap(find.text('[资金] ZJ-2 · 资金提案'));
    await tester.pumpAndSettle();
    expect(values['linkedProposal']['source'], 'funding_proposal');
    expect(values['linkedProposal']['proposalId'], 2);
    await tester.enterText(find.byType(TextField).last, '协助');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('协助同事').last);
    await tester.pumpAndSettle();
    expect((values['assistants'] as List).single['userId'], 3);
    await tester.enterText(find.byType(TextField).last, '第二');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二同事').last);
    await tester.pumpAndSettle();
    expect((values['assistants'] as List).map((e) => e['userId']), [3, 4]);
    expect(formatUserDisplay(values['assistants']), '协助同事、第二同事');
  });
}
