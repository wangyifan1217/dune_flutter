import 'package:dunes_app/features/funding_proposal/funding_proposal_models.dart';
import 'package:dunes_app/features/funding_proposal/native_funding_proposal_page.dart';
import 'package:dunes_app/features/proposal_intake/proposal_intake_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'funding_proposal_carrier_test.dart' as fixture;

void main() {
  FundingProposal proposal({
    String node = 'gm',
    bool canDecide = false,
    List<Object> events = const [],
  }) => FundingProposal.fromJson({
    'id': 1,
    'status': 'reviewing',
    'currentNode': node,
    'currentNodeLabel': '总经理',
    'round': 1,
    'form': {
      'proposalType': 'carrier',
      'approvers': {
        'risk': {'userId': 3, 'name': '石淼'},
      },
    },
    'events': events,
    'permissions': {'canDecide': canDecide},
  });

  test('旧单仅在风控实际参与本轮时展示风控节点', () {
    expect(fundingLegacyDisplayNodes(proposal()), ['funding', 'finance', 'gm']);
    expect(fundingLegacyDisplayNodes(proposal(node: 'risk')), contains('risk'));
    expect(
      fundingLegacyDisplayNodes(
        proposal(
          events: [
            {'round': 1, 'node': 'risk', 'action': 'approve'},
          ],
        ),
      ),
      contains('risk'),
    );
    expect(
      fundingLegacyDisplayNodes(
        proposal(
          events: [
            {'round': 0, 'node': 'risk', 'action': 'approve'},
          ],
        ),
      ),
      isNot(contains('risk')),
    );
  });

  test('新提交的运营商提案使用四级审批，旧单保留原进度', () {
    expect(fundingUsesStandardApproval(proposal()), isFalse);
    final standard = FundingProposal.fromJson({
      'status': 'reviewing',
      'form': {'proposalType': 'carrier', '_approvalFlow': 'standard'},
    });
    expect(fundingUsesStandardApproval(standard), isTrue);
    expect(kFundingStandardNodeOrder, [
      'direct',
      'division',
      'finance_director',
      'president',
    ]);
    final draft = FundingProposal.fromJson({
      'status': 'draft',
      'form': {'proposalType': 'carrier'},
    });
    expect(fundingUsesStandardApproval(draft), isTrue);
  });

  testWidgets('仅当前审批人可从顶部进入审批', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget editor(FundingProposal row) => MaterialApp(
      home: Scaffold(
        body: FundingProposalEditor(
          key: ValueKey(row.permissions.canDecide),
          initial: row,
          service: fixture.FakeService(),
          intake: ProposalIntakeService(session: fixture.session),
          options: const FundingOptions(),
          people: const [],
          ourEntities: const [],
          counterparties: const [],
          onBack: () {},
        ),
      ),
    );
    await tester.pumpWidget(editor(proposal()));
    await tester.pumpAndSettle();
    expect(find.textContaining('石淼'), findsNothing);
    expect(find.text('去审批'), findsNothing);

    await tester.pumpWidget(editor(proposal(canDecide: true)));
    await tester.pumpAndSettle();
    expect(find.text('去审批'), findsOneWidget);
    await tester.tap(find.text('去审批'));
    await tester.pumpAndSettle();
    expect(find.text('待你以总经理身份审批'), findsOneWidget);
    expect(find.text('同意'), findsWidgets);
  });
}
