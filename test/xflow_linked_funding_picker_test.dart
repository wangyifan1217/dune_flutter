import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:dunes_app/features/xflow/xflow_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ProposalService extends XflowService {
  _ProposalService()
    : super(
        session: const AuthSession(
          phone: 'test',
          userId: 7,
          token: 'test',
          apiBase: 'http://localhost',
          roles: [],
        ),
      );

  @override
  Future<List<Map<String, dynamic>>> searchCompletedProposalIntakes(
    String query,
  ) async => [
    {'id': 1, 'code': 'S-1', 'title': '销售项目', 'kind': 'sales'},
  ];

  @override
  Future<Map<String, dynamic>> fetchApprovedFundingProposals({
    String query = '',
    int page = 1,
    int pageSize = 20,
  }) async => {
    'items': [
      {
        'id': 1,
        'code': 'F-1',
        'title': '融资项目',
        'kind': 'funding',
        'projectName': '融资项目',
      },
    ],
  };
}

void main() {
  testWidgets('关联提案搜索并选择资金提案时保留来源', (tester) async {
    final values = <String, dynamic>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XflowFormRenderer(
            fields: [
              XflowField.fromJson({
                'key': 'linkedProposal',
                'label': '关联提案',
                'type': 'proposal',
              }),
            ],
            values: values,
            layout: const {},
            service: _ProposalService(),
            showProgressCard: false,
            showActionBar: false,
            onChanged: (key, value) => values[key] = value,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.text('[销售] S-1 · 销售项目'), findsOneWidget);
    expect(find.text('[资金] F-1 · 融资项目'), findsOneWidget);
    await tester.tap(find.text('[资金] F-1 · 融资项目'));
    await tester.pumpAndSettle();
    expect(values['linkedProposal']['source'], 'funding_proposal');
    expect(values['linkedProposal']['businessType'], 'FUNDING_PROPOSAL');
    expect(values['linkedProposal']['proposalId'], 1);
  });
}
