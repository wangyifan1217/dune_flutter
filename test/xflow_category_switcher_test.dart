import 'dart:ui' show Tristate;

import 'package:dunes_app/features/xflow/proposal_launch_config.dart';
import 'package:dunes_app/features/xflow/xflow_approval_catalog.dart';
import 'package:dunes_app/features/xflow/xflow_category_switcher.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('审批模板在每一边的目录里不重复，电子报销可以两边都有', () {
    expect(xflowApprovalCatalogKeys, hasLength(46));
    expect(xflowApprovalCatalogKeys.toSet(), hasLength(45));
    for (final category in ['biz', 'adm']) {
      final keys = xflowApprovalGroupsForCategory(category)
          .expand((group) => group.templateKeys)
          .toList();
      expect(keys.toSet(), hasLength(keys.length), reason: category);
    }
    expect(
      xflowApprovalGroupsForCategory('biz')
          .expand((group) => group.templateKeys),
      contains('electronic-reimbursement'),
    );
    expect(
      xflowApprovalGroupsForCategory('adm')
          .expand((group) => group.templateKeys),
      contains('electronic-reimbursement'),
    );
    expect(xflowApprovalGroupsForCategory('biz'), hasLength(7));
    expect(xflowApprovalGroupsForCategory('adm'), hasLength(6));

    expect(
      xflowApprovalGroupForTemplate('finance-invoice-request').title,
      '客户与回款',
    );
    expect(
      xflowApprovalGroupForTemplate('electronic-reimbursement').title,
      '内部费用与报销',
    );
    expect(
      xflowApprovalGroupForTemplate('hr-computer-subsidy', category: 'adm').id,
      'adm-reimbursement',
    );
    final admGroups = xflowApprovalGroupsForCategory('adm');
    final hrGroup = admGroups.singleWhere((group) => group.id == 'adm-hr');
    final reimbGroup = admGroups.singleWhere(
      (group) => group.id == 'adm-reimbursement',
    );
    expect(hrGroup.templateKeys, isNot(contains('hr-computer-subsidy')));
    expect(hrGroup.description, isNot(contains('电脑补贴')));
    expect(reimbGroup.templateKeys, contains('hr-computer-subsidy'));
    expect(reimbGroup.description, contains('电脑补贴'));
    expect(xflowApprovalGroupForTemplate('unknown-template').title, '其他');
  });

  test('同一模板可以同时归入业务和非业务子分类', () {
    const catalog = [
      XflowApprovalGroup(
        id: 'biz-expense',
        category: 'biz',
        title: '经营费用',
        description: '招待、礼品与业务差旅',
        icon: Icons.receipt_long_outlined,
        templateKeys: ['finance-travel-expense'],
      ),
      XflowApprovalGroup(
        id: 'adm-reimbursement',
        category: 'adm',
        title: '内部费用与报销',
        description: '员工报销、商旅与行政采购',
        icon: Icons.luggage_outlined,
        templateKeys: ['finance-travel-expense'],
      ),
    ];
    const card = XflowTemplateCard(
      templateKey: 'finance-travel-expense',
      title: '差旅费申请',
      subtitle: '',
      endpoint: '',
      tagLabel: '',
      category: 'biz',
    );
    final biz = xflowPopulatedApprovalGroups(
      [card],
      category: 'biz',
      catalog: catalog,
    );
    final adm = xflowPopulatedApprovalGroups(
      [card],
      category: 'adm',
      catalog: catalog,
    );
    expect(biz.single.templates.single.templateKey, 'finance-travel-expense');
    expect(adm.single.templates.single.templateKey, 'finance-travel-expense');
    expect(
      xflowApprovalGroupForTemplate(
        'finance-travel-expense',
        catalog: catalog,
        category: 'adm',
      ).id,
      'adm-reimbursement',
    );
    expect(
      xflowApprovalGroupForTemplate(
        'finance-travel-expense',
        catalog: catalog,
        category: 'biz',
      ).id,
      'biz-expense',
    );
  });

  test('V321：业务资质切到业务证照，停用单不再进目录', () {
    final license = xflowApprovalGroupForTemplate('admin-business-qualification');
    expect(license.id, 'biz-license');
    expect(license.category, 'biz');
    for (final key in [
      'finance-equipment-rental',
      'finance-voucher-refund',
      'finance-customer-compensation',
    ]) {
      expect(xflowApprovalCatalogKeys, isNot(contains(key)));
    }
    final bizReimbursement = xflowApprovalGroupsForCategory(
      'biz',
    ).singleWhere((group) => group.id == 'biz-reimbursement');
    expect(bizReimbursement.templateKeys, ['electronic-reimbursement']);
    // 当前列表里没有电子报销时，这个子分类不出现。
    final groups = xflowPopulatedApprovalGroups([
      XflowTemplateCard(
        templateKey: 'admin-business-qualification',
        title: '业务资质申请',
        subtitle: '',
        endpoint: '',
        tagLabel: '',
        category: 'biz',
      ),
    ], category: 'biz');
    expect(groups.map((group) => group.id), ['biz-license']);
  });

  test('后台目录覆盖内置子分类，未分配单据进入其他', () {
    XflowTemplateCard template(String key) => XflowTemplateCard(
      templateKey: key,
      title: key,
      subtitle: '',
      endpoint: '',
      tagLabel: '',
      category: 'biz',
    );
    final catalog = [
      const XflowApprovalGroup(
        id: 'biz-custom',
        category: 'biz',
        title: '自定义付款',
        description: '后台配置',
        icon: Icons.folder_outlined,
        templateKeys: ['finance-contract-payment', 'finance-deposit'],
      ),
    ];
    final groups = xflowPopulatedApprovalGroups(
      [
        template('finance-contract-payment'),
        template('finance-deposit'),
        template('finance-invoice-request'),
      ],
      category: 'biz',
      catalog: catalog,
    );
    expect(groups.map((group) => group.title), ['自定义付款', '其他']);
    expect(
      groups.first.templates.map((item) => item.templateKey),
      ['finance-contract-payment', 'finance-deposit'],
    );
    expect(
      xflowSearchApprovalTemplates(
        [template('finance-deposit')],
        '自定义付款',
        catalog: catalog,
      ).single.templateKey,
      'finance-deposit',
    );
  });

  test('二级目录按接口实际模板计算数量并过滤空组', () {
    XflowTemplateCard template(String key, String category) =>
        XflowTemplateCard(
          templateKey: key,
          title: key,
          subtitle: '',
          endpoint: '',
          tagLabel: '',
          category: category,
        );

    final groups = xflowPopulatedApprovalGroups([
      template('sales-proposal', 'biz'),
      template('finance-invoice-request', 'biz'),
      template('new-biz-template', 'biz'),
    ], category: 'biz');

    expect(groups.map((group) => group.group.title), ['客户与回款', '其他']);
    expect(groups.map((group) => group.templates.length), [1, 1]);
    expect(
      groups.expand((group) => group.templates).map((item) => item.templateKey),
      isNot(contains('sales-proposal')),
    );
  });

  test('搜索可按二级目录名称命中模板', () {
    final templates = [
      XflowTemplateCard(
        templateKey: 'finance-invoice-request',
        title: '发票申请',
        subtitle: '增值税发票',
        endpoint: '',
        tagLabel: '',
        category: 'biz',
      ),
      XflowTemplateCard(
        templateKey: 'finance-contract-payment',
        title: '合同付款申请单',
        subtitle: '合同项下付款',
        endpoint: '',
        tagLabel: '',
        category: 'biz',
      ),
    ];

    expect(
      xflowSearchApprovalTemplates(templates, '客户与回款').single.templateKey,
      'finance-invoice-request',
    );
  });

  testWidgets('审批入口清楚区分业务与非业务并切换 category', (tester) async {
    var selected = 'biz';

    Widget app() => MaterialApp(
      home: Material(
        child: SizedBox(
          width: 390,
          height: 48,
          child: XflowApprovalCategorySwitcher(
            selectedCategory: selected,
            businessCount: 18,
            administrationCount: 20,
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    await tester.pumpWidget(app());
    expect(find.text('业务审批'), findsOneWidget);
    expect(find.text('非业务审批'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('xflow-category-adm')));
    expect(selected, 'adm');
    await tester.pumpWidget(app());

    final admSemantics = tester.getSemantics(
      find.byKey(const ValueKey('xflow-category-adm')),
    );
    expect(admSemantics.flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('二级目录显示数量、选中状态并可切换', (tester) async {
    var selected = 'biz-initiative';
    const groups = [
      XflowPopulatedApprovalGroup.preview(
        groupId: 'biz-initiative',
        title: '业务立项',
        count: 1,
      ),
      XflowPopulatedApprovalGroup.preview(
        groupId: 'biz-payment',
        title: '经营付款',
        count: 5,
      ),
    ];

    Widget app() => MaterialApp(
      home: Material(
        child: SizedBox(
          width: 390,
          child: XflowApprovalGroupRail(
            groups: groups,
            selectedGroupId: selected,
            isAdm: false,
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    await tester.pumpWidget(app());
    expect(find.text('业务立项'), findsOneWidget);
    expect(find.text('经营付款'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('xflow-group-biz-payment')));
    expect(selected, 'biz-payment');
    await tester.pumpWidget(app());
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('xflow-group-biz-payment')))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
  });

  testWidgets('390px 手机宽度下目录与模板面板无溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final templates = [
      const XflowTemplateCard(
        templateKey: 'finance-invoice-request',
        title: '发票申请',
        subtitle: '增值税专票、普票、电子发票',
        endpoint: '',
        tagLabel: '回款审批',
        category: 'biz',
      ),
      const XflowTemplateCard(
        templateKey: 'finance-receipt-request',
        title: '收据申请',
        subtitle: '非发票凭证收据开具',
        endpoint: '',
        tagLabel: '回款审批',
        category: 'biz',
      ),
    ];
    final groups = xflowPopulatedApprovalGroups(templates, category: 'biz');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const XflowApprovalCategorySwitcher(
                selectedCategory: 'biz',
                businessCount: 18,
                administrationCount: 20,
                onChanged: _ignoreCategory,
              ),
              const SizedBox(height: 12),
              XflowApprovalGroupRail(
                groups: groups,
                selectedGroupId: groups.single.id,
                isAdm: false,
                onChanged: _ignoreCategory,
              ),
              const SizedBox(height: 12),
              ProposalTemplateGroupPanel(
                title: '业务审批 / 客户与回款',
                description: '客户服务、开票与回款',
                templates: templates,
                isAdm: false,
                onOpen: (_) {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('业务审批 / 客户与回款'), findsOneWidget);
  });

  test('模板图标随后台 icon 与单据语义变化', () {
    XflowTemplateCard template({
      required String key,
      required String category,
      String icon = '',
    }) => XflowTemplateCard(
      templateKey: key,
      title: key,
      subtitle: '',
      endpoint: '',
      tagLabel: '',
      category: category,
      icon: icon,
    );

    expect(
      xflowTemplateIcon(
        template(key: 'ctrip-travel-approval', category: 'adm', icon: 'plane'),
      ),
      Icons.flight_takeoff_rounded,
    );
    expect(
      xflowTemplateIcon(
        template(key: 'finance-invoice-request', category: 'biz'),
      ),
      Icons.receipt_long_outlined,
    );
    expect(
      XflowTemplateCard.fromJson({
        'templateKey': 'admin-account-opening',
        'category': 'adm',
        'icon': 'bank',
      }).icon,
      'bank',
    );
  });
}

void _ignoreCategory(String _) {}
