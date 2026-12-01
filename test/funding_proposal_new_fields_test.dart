import 'package:dunes_app/features/funding_proposal/funding_proposal_models.dart';
import 'package:dunes_app/features/funding_proposal/native_funding_proposal_page.dart';
import 'package:dunes_app/features/proposal_intake/proposal_intake_service.dart';
import 'package:dunes_app/features/proposal_intake/proposal_intake_models.dart';
import 'package:dunes_app/features/proposal_intake/proposal_intake_select.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'funding_proposal_carrier_test.dart' as fixture;

void main() {
  testWidgets('手机左边缘右滑返回，未保存时先提醒', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var backs = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FundingProposalEditor(
      initial: fixture.row({'proposalType': 'factoring'}),
      service: fixture.FakeService(),
      intake: ProposalIntakeService(session: fixture.session),
      options: const FundingOptions(),
      people: const [],
      ourEntities: const [],
      counterparties: const [],
      onBack: () => backs++,
    ))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('funding-field-financingAmount')), '100');
    await tester.pump();
    await tester.dragFrom(const Offset(8, 400), const Offset(140, 0));
    await tester.pumpAndSettle();
    expect(find.text('还没保存'), findsOneWidget);
    expect(backs, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(backs, 0);
    await tester.dragFrom(const Offset(8, 400), const Offset(140, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(backs, 1);
  });

  testWidgets('融资类型不可清空且保理信用贷可切换', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FundingProposalEditor(
          initial: fixture.row({'proposalType': 'factoring'}),
          service: fixture.FakeService(),
          intake: ProposalIntakeService(session: fixture.session),
          options: const FundingOptions(),
          people: const [],
          ourEntities: const [],
          counterparties: const [],
          onBack: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final select = tester.widget<ProposalSelectField<String>>(
      find.byType(ProposalSelectField<String>).first,
    );
    expect(select.allowClear, isFalse);
    expect(find.text('对应业务'), findsOneWidget);
    await tester.tap(find.text('保理').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('信用贷').last);
    await tester.pumpAndSettle();
    expect(find.text('对应业务'), findsNothing);
    expect(find.text('贷后要求'), findsWidgets);
    expect(find.text('主体与业务'), findsNothing);
    await tester.tap(find.text('信用贷').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保理').last);
    await tester.pumpAndSettle();
    expect(find.text('对应业务'), findsOneWidget);
    expect(find.text('贷后要求'), findsNothing);
  });

  testWidgets('手机打开已保存的保理提案显示新版字段', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final proposal = fixture.row({
      'proposalType': 'factoring',
      'factoringRules': [
        {'rowId': 'r1', 'type': '深担保理'},
      ],
    }, editable: false);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FundingProposalEditor(
          initial: proposal,
          service: fixture.FakeService(),
          intake: ProposalIntakeService(session: fixture.session),
          options: const FundingOptions(),
          people: const [],
          ourEntities: const [],
          counterparties: const [],
          onBack: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('融资信息'), findsOneWidget);
    expect(find.text('主体与业务'), findsNothing);
    expect(find.text('直属主管'), findsOneWidget);
    expect(find.text('总裁'), findsOneWidget);
    await tester.ensureVisible(find.text('固定规则说明'));
    expect(find.text('放款金额 ÷ 80% = 资产金额'), findsOneWidget);
  });

  testWidgets('信用贷默认展开授信主体与贷后要求并可删除', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = fixture.FakeService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FundingProposalEditor(
            initial: fixture.row({'proposalType': 'credit'}),
            service: service,
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [],
            ourEntities: const [],
            counterparties: const [],
            onBack: () {},
            showBusinessApprovals: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('银行名称'), findsOneWidget);
    expect(find.text('指标'), findsOneWidget);
    expect(find.text('担保方 / 抵押物（协商填写）'), findsOneWidget);
    await tester.ensureVisible(find.text('指标'));
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(find.text('指标'), findsNothing);
    await tester.ensureVisible(find.text('添加贷后要求'));
    await tester.tap(find.text('添加贷后要求'));
    await tester.pumpAndSettle();
    expect(find.text('指标'), findsOneWidget);
  });
  testWidgets('保理单独展示业务板块', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FundingProposalEditor(
            initial: fixture.row({'proposalType': 'factoring'}),
            service: fixture.FakeService(),
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [],
            ourEntities: const [],
            counterparties: const [],
            onBack: () {},
            showBusinessApprovals: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('对应业务'), findsOneWidget);
    expect(find.text('融资要求（保理账期规则）'), findsNothing);
    expect(find.text('业务主体'), findsOneWidget);
    expect(find.text('规则类型'), findsOneWidget);
    expect(find.text('放款比例（%）'), findsOneWidget);
    await tester.ensureVisible(find.text('规则类型'));
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(find.text('规则类型'), findsNothing);
  });
  testWidgets('总裁审批展示摘要与操作', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final proposal = FundingProposal.fromJson({
      'id': 1,
      'status': 'reviewing',
      'currentNode': 'president',
      'currentNodeLabel': '总裁',
      'permissions': {'canDecide': true},
      'form': {
        'proposalType': 'credit',
        'financingAmount': '100',
        'institution': '示例支行',
        'factoringRules': [
          {'rowId': 'r1', 'type': '深担保理'},
        ],
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FundingProposalEditor(
            initial: proposal,
            service: fixture.FakeService(),
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [],
            ourEntities: const [],
            counterparties: const [],
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('业务审批'), findsNothing);
    expect(find.text('融资提案 · 审批摘要'), findsOneWidget);
    expect(find.text('100 万元'), findsOneWidget);
    expect(find.text('示例支行'), findsWidgets);
    expect(find.text('同意'), findsOneWidget);
    expect(find.text('驳回'), findsOneWidget);
    expect(find.text('放款金额 ÷ 80% = 资产金额'), findsWidgets);
  });
  testWidgets('固定资金方规则显示各自的填写项', (tester) async {
    tester.view.physicalSize = const Size(1400, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final entry in {
      '连连保理': '近 3 个月开具的发票金额 × 80% 高于融资额度。',
      '深担保理': '放款金额 ÷ 80% = 资产金额',
      '杭金投': '出款金额 = 15 日合计回款 ≥ 双重验证制券金额的 60%',
      '深圳工行': '主体业务规模提升',
    }.entries) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(entry.key),
          home: Scaffold(
            body: FundingProposalEditor(
              initial: fixture.row({
                'proposalType': 'credit',
                'factoringRules': [
                  {'rowId': 'test', 'type': entry.key},
                ],
              }),
              service: fixture.FakeService(),
              intake: ProposalIntakeService(session: fixture.session),
              options: const FundingOptions(),
              people: const [],
              ourEntities: const [],
              counterparties: const [],
              onBack: () {},
              showBusinessApprovals: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(find.text('固定规则说明'), findsOneWidget);
      expect(find.textContaining('待确认'), findsNothing);
      expect(find.text('上传数据金额（万元）'), findsNothing);
      expect(find.text('制券邮件资产金额（万元）'), findsNothing);
      expect(find.text('双重验证制券金额（万元）'), findsNothing);
      expect(find.text('佐证材料'), findsOneWidget);
    }
  });
  testWidgets('融资负责人可查询人员并保存账号和姓名', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = fixture.FakeService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FundingProposalEditor(
            initial: fixture.row({'proposalType': 'credit'}),
            service: service,
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [
              ProposalPerson(
                userId: 88,
                name: '李小明',
                positionName: '经理',
                departmentName: '财务部',
              ),
            ],
            ourEntities: const [],
            counterparties: const [],
            onBack: () {},
            showBusinessApprovals: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('funding-financing-manager'));
    await tester.ensureVisible(picker);
    final input = find.descendant(of: picker, matching: find.byType(TextField));
    await tester.enterText(input, '李小');
    await tester.pumpAndSettle();
    await tester.tap(find.text('李小明').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存').first);
    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();
    expect(service.saved?['financingManagerId'], '88');
    expect(service.saved?['financingManager'], '李小明');
    expect(find.text('李小明'), findsWidgets);
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('readonly'),
        home: Scaffold(
          body: FundingProposalEditor(
            initial: fixture.row(service.saved!, editable: false),
            service: service,
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [],
            ourEntities: const [],
            counterparties: const [],
            onBack: () {},
            showBusinessApprovals: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('李小明'), findsOneWidget);
  });
}
