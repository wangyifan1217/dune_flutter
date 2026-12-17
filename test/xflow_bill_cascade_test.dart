import 'package:dunes_app/features/xflow/xflow_bill_cascade.dart';
import 'package:dunes_app/features/xflow/xflow_bill_cascade_field.dart';
import 'package:dunes_app/features/xflow/xflow_detail_logic.dart';
import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_form_styles.dart';
import 'package:dunes_app/features/xflow/xflow_linkage.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bill cascade remaining follows 开票看可开、付款看应付', () {
    final row = {
      'billAmount': 100,
      'paidAmount': 20,
      'invoiceAmount': 10,
      'remainingPayable': 80,
      'remainingInvoiceable': 90,
    };
    expect(xflowBillPrimaryRemaining(row, 'payable'), 80);
    expect(xflowBillPrimaryRemaining(row, 'invoice'), 90);
    expect(xflowBillAmountLabels('payable'), ['默认金额', '已付', '剩余应付']);
    expect(xflowBillAmountLabels('payable', billDirection: 'AR'), [
      '默认金额',
      '已收',
      '剩余应收',
    ]);
    expect(xflowBillAmountLabels('invoice'), ['默认金额', '已开票', '剩余可开']);
  });

  test('selected snapshot keeps billId and label', () {
    final snap = xflowBillSnapshot(
      {
        'id': 184,
        'billNo': 'AR-20260903-184',
        'ourEntityName': '上海卓悦',
        'counterpartyName': '湖北电信',
        'billPeriod': '09.01-09.03',
        'billAmount': 100,
        'paidAmount': 0,
        'remainingPayable': 100,
        'remainingInvoiceable': 100,
        'label': '上海卓悦 - 湖北电信 - 09.01-09.03',
      },
      remainingKind: 'payable',
      billDirection: 'AR',
    );
    expect(snap['billId'], 184);
    expect(snap['billDirection'], 'AR');
    expect(snap['label'], '上海卓悦 - 湖北电信 - 09.01-09.03');
    expect(xflowBillHasId(snap, 184), isTrue);
    expect(xflowBillHasId(snap, 1), isFalse);
  });

  test('selected card keeps bill type and project', () {
    final snap = xflowBillSnapshot(
      {
        'id': 184,
        'billTypeCode': 'COUPON',
        'billTypeName': '券包销售款',
        'projectName': '吉林移动',
        'ourEntityName': '宁波纵横',
        'counterpartyName': '能链石化',
        'billPeriod': '2026-07-31',
        'billAmount': 100,
        'remainingPayable': 100,
      },
      remainingKind: 'payable',
      billDirection: 'AP',
    );
    expect(snap['billTypeName'], '券包销售款');
    expect(snap['projectName'], '吉林移动');
    expect(xflowBillTypeProjectLine(snap), '券包销售款 · 吉林移动');
  });

  test('snapshot keeps reconcile amount, pnl and remark', () {
    final snap = xflowBillSnapshot(
      {
        'id': 9,
        'billAmount': 100,
        'reconcileAmount': 80,
        'pnlAmount': 20,
        'reconcileRemark': '尾差',
      },
      remainingKind: 'payable',
      billDirection: 'AR',
    );
    expect(snap['reconcileAmount'], 80);
    expect(snap['pnlAmount'], 20);
    expect(snap['reconcileRemark'], '尾差');
    expect(xflowBillReconcileAmount({}), 0);
    expect(xflowBillReconcileRemark({}), '');
  });

  test('仅显式开启的账单字段允许未对账', () {
    expect(
      XflowBillCascadeConfig.fromField({
        'billDirection': 'AP',
      }).allowUnreconciled,
      isFalse,
    );
    expect(
      XflowBillCascadeConfig.fromField({
        'billDirection': 'AP',
        'allowUnreconciled': true,
      }).allowUnreconciled,
      isTrue,
    );
  });

  test('empty reconcile status is 未对账 and cannot be selected', () {
    expect(xflowBillReconcileStatus({}), 'UNRECONCILED');
    expect(xflowBillReconcileStatusLabel({}), '未对账');
    expect(xflowBillReconcileSelectable({}), isFalse);
    expect(
      xflowBillReconcileStatusLabel({'reconcileStatus': 'PARTIAL'}),
      '部分对账',
    );
    expect(
      xflowBillReconcileSelectable({
        'reconcileStatus': 'RECONCILED',
        'reconcileStatusLabel': '已对账',
      }),
      isTrue,
    );
    expect(
      xflowBillReconcileStatusLabel({
        'reconcileStatus': 'RECONCILED',
        'reconcileStatusLabel': '已对账',
      }),
      '已对账',
    );
    expect(
      xflowUnreconciledBillProblem(
        label: '关联应付账单',
        value: [
          {'reconcileStatus': 'UNRECONCILED'},
        ],
      ),
      '关联应付账单含未对账账单，需要对账才能进行审批',
    );
    expect(
      xflowUnreconciledBillProblem(
        label: '关联应付账单',
        value: [
          {'reconcileStatus': 'PARTIAL'},
        ],
      ),
      isNull,
    );
  });

  test('detail line lists selected bills, expandable', () {
    final field = XflowField.fromJson({
      'key': 'linkedArBills',
      'type': 'billCascade',
      'label': '关联应收账单',
      'remainingKind': 'invoice',
    });
    final val = [
      {
        'billId': 1,
        'label': '甲 - 乙 - 09月',
        'billAmount': 100,
        'remainingInvoiceable': 40,
      },
    ];
    expect(formatFieldValue(field, val), '甲 - 乙 - 09月（剩余可开 40.00 元）');
    expect(isExpandableField(field, val), isTrue);
    expect(formatFieldValue(field, []), '');

    final sections = buildFieldSections(
      [field],
      {
        'linkedArBills': [
          val.first,
          {'billId': 2, 'label': '丙 - 丁 - 09月', 'remainingInvoiceable': 15},
        ],
      },
      const XflowProposalDetail(
        id: 1,
        code: 'T-1',
        title: 't',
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
      ),
    );
    expect(sections, isNotEmpty);
    expect(sections.first.items.single.value, '2笔');
    expect(sections.first.items.single.expandable, isTrue);
  });

  test('selected remaining sum and preview keep 对应金额', () {
    final rows = [
      {'billAmount': 100, 'paidAmount': 20, 'remainingPayable': 80},
      {'billAmount': 50, 'paidAmount': 50, 'remainingPayable': 0},
    ];
    expect(xflowBillSelectedRemainingSum(rows, 'payable'), 80);
    expect(
      xflowBillRemainingSummaryLabel('payable', billDirection: 'AR'),
      '剩余应收合计',
    );
    expect(
      xflowBillRemainingSummaryLabel('payable', billDirection: 'AP'),
      '剩余应付合计',
    );
    expect(xflowBillRemainingSummaryLabel('invoice'), '剩余可开合计');
    expect(
      xflowBillPreviewLine(rows.first, 'payable', billDirection: 'AP'),
      contains('剩余应付 80.00 元'),
    );
  });

  test('负账单和超付余额参与应付及应收汇总，单笔余额仍显示零', () {
    final rows = [
      {'billAmount': 150, 'paidAmount': 10, 'remainingPayable': 140},
      {'billAmount': -25, 'paidAmount': 0, 'remainingPayable': 0},
      {'billAmount': 20, 'paidAmount': 25, 'remainingPayable': 0},
    ];
    expect(xflowBillPrimaryRemaining(rows[1], 'payable'), 0);
    expect(xflowBillPrimaryRemaining(rows[2], 'payable'), 0);
    expect(xflowBillSelectedRemainingSum(rows, 'payable'), 110);
    final snap = xflowBillSnapshot(rows[1], remainingKind: 'payable');
    expect(xflowBillSelectedRemainingSum([snap], 'payable'), -25);
    expect(
      xflowBillSelectedRemainingSum([
        {'remainingPayable': -3},
      ], 'payable'),
      -3,
    );
  });

  test('付款总额预填保留负数，开票剩余口径保持不变', () {
    final fields = [
      XflowField.fromJson({'key': 'paymentAmount', 'type': 'money'}),
    ];
    final values = <String, dynamic>{
      'linkedApBills': [
        {'billAmount': 100, 'paidAmount': 0, 'remainingPayable': 100},
        {'billAmount': -20, 'paidAmount': 0, 'remainingPayable': 0},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['paymentAmount'], '80.00');
    expect(
      xflowBillSelectedRemainingSum([
        {'billAmount': -20, 'remainingInvoiceable': 0},
        {'billAmount': 100, 'remainingInvoiceable': 90},
      ], 'invoice'),
      90,
    );
  });

  test('invoice remaining computed field follows selected AR bills', () {
    final fields = [
      XflowField.fromJson({
        'key': 'remainingInvoiceAmount',
        'type': 'computed',
        'readonly': true,
      }),
    ];
    final values = <String, dynamic>{
      'linkedArBills': [
        {'remainingInvoiceable': 40},
        {'remainingInvoiceable': 15},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['remainingInvoiceAmount'], '55.00');
  });

  test('empty paymentAmount fills from selected AP remaining', () {
    final fields = [
      XflowField.fromJson({'key': 'paymentAmount', 'type': 'money'}),
    ];
    final values = <String, dynamic>{
      'linkedApBills': [
        {'remainingPayable': 80},
        {'remainingPayable': 20},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['paymentAmount'], '100.00');
    values['paymentAmount'] = '30.00';
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['paymentAmount'], '30.00');
  });

  test('zero paymentAmount is treated as empty and fills from AP', () {
    final fields = [
      XflowField.fromJson({'key': 'paymentAmount', 'type': 'money'}),
    ];
    final values = <String, dynamic>{
      'paymentAmount': '0.00',
      'linkedApBills': [
        {'remainingPayable': 80},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['paymentAmount'], '80.00');
  });

  test('zero totalAmount fills from AR remaining when AP is empty', () {
    final fields = [
      XflowField.fromJson({
        'key': 'linkedArBills',
        'type': 'billCascade',
        'billDirection': 'AR',
        'remainingKind': 'payable',
      }),
      XflowField.fromJson({'key': 'totalAmount', 'type': 'money'}),
    ];
    final values = <String, dynamic>{
      'totalAmount': '0.00',
      'linkedArBills': [
        {'remainingPayable': 24372},
        {'remainingPayable': 52738},
        {'remainingPayable': 25922.01},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['totalAmount'], '103032.01');
    values['totalAmount'] = '30.00';
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['totalAmount'], '30.00');
  });

  test('totalAmount prefers AP remaining when both AR and AP are selected', () {
    final fields = [
      XflowField.fromJson({
        'key': 'linkedArBills',
        'type': 'billCascade',
        'billDirection': 'AR',
        'remainingKind': 'payable',
      }),
      XflowField.fromJson({
        'key': 'linkedApBills',
        'type': 'billCascade',
        'billDirection': 'AP',
        'remainingKind': 'payable',
      }),
      XflowField.fromJson({'key': 'totalAmount', 'type': 'money'}),
    ];
    final values = <String, dynamic>{
      'totalAmount': 0,
      'linkedArBills': [
        {'remainingPayable': 100},
      ],
      'linkedApBills': [
        {'remainingPayable': 20},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['totalAmount'], '20.00');
  });

  test('readonly totalAmount stays on payment card sum when non-zero', () {
    final fields = [
      XflowField.fromJson({
        'key': 'paymentItems',
        'type': 'dynamicList',
        'itemLayout': 'card',
        'columns': [
          {'key': 'paymentAmount', 'type': 'money'},
        ],
      }),
      XflowField.fromJson({
        'key': 'totalAmount',
        'type': 'money',
        'readonly': true,
      }),
      XflowField.fromJson({
        'key': 'linkedArBills',
        'type': 'billCascade',
        'billDirection': 'AR',
        'remainingKind': 'payable',
      }),
    ];
    final values = <String, dynamic>{
      'paymentItems': [
        {'paymentAmount': '50.00'},
      ],
      'linkedArBills': [
        {'remainingPayable': 100},
      ],
    };
    XflowLinkage.recompute(fields, const {}, values);
    expect(values['totalAmount'], '50.00');
  });

  test(
    'readonly totalAmount fills from bills when payment cards are empty',
    () {
      final fields = [
        XflowField.fromJson({
          'key': 'paymentItems',
          'type': 'dynamicList',
          'itemLayout': 'card',
          'columns': [
            {'key': 'paymentAmount', 'type': 'money'},
          ],
        }),
        XflowField.fromJson({
          'key': 'totalAmount',
          'type': 'money',
          'readonly': true,
        }),
        XflowField.fromJson({
          'key': 'linkedArBills',
          'type': 'billCascade',
          'billDirection': 'AR',
          'remainingKind': 'payable',
        }),
      ];
      final values = <String, dynamic>{
        'paymentItems': [
          {'paymentAmount': '0.00'},
        ],
        'linkedArBills': [
          {'remainingPayable': 100},
        ],
      };
      XflowLinkage.recompute(fields, const {}, values);
      expect(values['totalAmount'], '100.00');
    },
  );

  test('bill period start/end can be picked and swapped if reversed', () {
    expect(xflowBillFormatYmd(DateTime(2026, 9, 1)), '2026-09-01');
    expect(
      xflowBillNormalizePeriod(
        start: DateTime(2026, 9, 30),
        end: DateTime(2026, 9, 1),
      ),
      (start: DateTime(2026, 9, 1), end: DateTime(2026, 9, 30)),
    );
    expect(
      xflowBillNormalizePeriod(start: DateTime(2026, 9, 1), end: null),
      isNull,
    );
  });

  test('bill cycle query is a calendar month, display drops timestamps', () {
    expect(xflowBillMonthBounds(DateTime(2026, 9, 18)), (
      start: DateTime(2026, 9, 1),
      end: DateTime(2026, 9, 30),
    ));
    expect(xflowBillMonthBounds(DateTime(2026, 2, 1)), (
      start: DateTime(2026, 2, 1),
      end: DateTime(2026, 2, 28),
    ));
    expect(
      xflowBillCompactPeriod('2026-09-03 00:00:00 至 2026-09-03 23:59:59'),
      '2026-09-03',
    );
    expect(
      xflowBillCompactPeriod('2026-09-01 00:00:00 至 2026-09-30 23:59:59'),
      '2026.09',
    );
    expect(
      xflowBillCompactPeriod('2026-09-03 00:00:00 至 2026-09-10 23:59:59'),
      '09.03-09.10',
    );
    expect(xflowBillCompactPeriod('09.01-09.03'), '09.01-09.03');
    expect(
      xflowBillLabelOf({
        'ourEntityName': '广州亿力',
        'counterpartyName': '深圳万里通',
        'billPeriod': '2026-09-03 00:00:00 至 2026-09-03 23:59:59',
      }),
      '广州亿力 - 深圳万里通 - 2026-09-03',
    );
    expect(
      xflowBillLabelOf({
        'ourEntityName': '北海星和',
        'counterpartyName': '广东车旺科技有限公司',
        'billPeriod': '2026.01',
        'provinceName': '云南',
        'billTypeName': '能源saas',
        'projectName': '中交车旺',
        'label': '北海星和 - 广东车旺科技有限公司 - 2026.01',
      }),
      '北海星和 - 广东车旺科技有限公司 - 2026.01 · 云南',
    );
    expect(xflowBillProvinceOf({'province': '四川省'}), '四川省');
  });

  testWidgets('selected cards stay on the form; picker opens as a dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XflowBillCascadeField(
            field: XflowField.fromJson({
              'key': 'linkedArBills',
              'type': 'billCascade',
              'label': '关联应收账单',
            }),
            value: const [
              {
                'billId': 1,
                'label': '宁波纵横 - 能链石化 - 2026-07-31',
                'billTypeName': '券包销售款',
                'projectName': '吉林移动',
                'billAmount': 100,
                'paidAmount': 0,
                'remainingPayable': 100,
              },
            ],
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('宁波纵横 - 能链石化 - 2026-07-31'), findsOneWidget);
    expect(find.text('券包销售款 · 吉林移动'), findsOneWidget);
    expect(find.text('对账金额'), findsOneWidget);
    expect(find.text('损益金额'), findsOneWidget);
    expect(find.text('差异原因'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('+ 添加账单'), findsOneWidget);
    expect(find.byType(XfAddRowButton), findsOneWidget);
    expect(find.text('账单类型'), findsNothing);
    expect(find.text('完成'), findsNothing);

    await tester.tap(find.text('+ 添加账单'));
    await tester.pump();
    expect(find.text('完成'), findsOneWidget);
    expect(find.text('账单类型'), findsOneWidget);
    expect(find.text('项目'), findsOneWidget);
    expect(find.text('账单周期'), findsOneWidget);
    expect(find.text('关键词'), findsOneWidget);
  });

  testWidgets(
    'dynamic-list date cells open a date picker instead of text input',
    (tester) async {
      final values = <String, dynamic>{
        'flightItems': [
          {'fromCity': '上海', 'toCity': '北京', 'date': ''},
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: XflowFormRenderer(
              fields: [
                XflowField.fromJson({
                  'key': 'flightItems',
                  'label': '机票行程',
                  'type': 'dynamicList',
                  'columns': [
                    {'key': 'fromCity', 'label': '出发城市', 'type': 'text'},
                    {'key': 'toCity', 'label': '到达城市', 'type': 'text'},
                    {'key': 'date', 'label': '起飞日期', 'type': 'date'},
                  ],
                }),
              ],
              values: values,
              layout: const {},
              showProgressCard: false,
              showActionBar: false,
              onChanged: (key, value) => values[key] = value,
            ),
          ),
        ),
      );

      final dateCell = find.byKey(const ValueKey('dyn_flightItems_0_date'));
      expect(dateCell, findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.tap(dateCell);
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
    },
  );

  testWidgets('dynamic-list itinerary stays usable on a phone-width screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final values = <String, dynamic>{
      'flightItems': [
        {'fromCity': '上海', 'toCity': '北京', 'date': ''},
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XflowFormRenderer(
            fields: [
              XflowField.fromJson({
                'key': 'flightItems',
                'label': '机票行程',
                'type': 'dynamicList',
                'columns': [
                  {'key': 'fromCity', 'label': '出发城市', 'type': 'text'},
                  {'key': 'toCity', 'label': '到达城市', 'type': 'text'},
                  {'key': 'date', 'label': '起飞日期', 'type': 'date'},
                ],
              }),
            ],
            values: values,
            layout: const {},
            showProgressCard: false,
            showActionBar: false,
            onChanged: (key, value) => values[key] = value,
          ),
        ),
      ),
    );

    expect(find.text('出发城市'), findsOneWidget);
    expect(find.text('到达城市'), findsOneWidget);
    expect(find.text('起飞日期'), findsOneWidget);
    expect(find.text('+ 添加一行'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));

    final dateCell = find.byKey(const ValueKey('dyn_flightItems_0_date'));
    expect(dateCell, findsOneWidget);
    await tester.ensureVisible(dateCell);
    await tester.tap(dateCell);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);

    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 添加一行'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('dyn_flightItems_1_date')),
      findsOneWidget,
    );
    expect((values['flightItems'] as List).length, 2);
  });

  testWidgets('row date fields stay usable on a phone-width screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final values = <String, dynamic>{'startDate': '', 'endDate': ''};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XflowFormRenderer(
            fields: [
              XflowField.fromJson({
                'key': 'dateRange',
                'type': 'row',
                'connector': '至',
                'children': ['startDate', 'endDate'],
              }),
              XflowField.fromJson({
                'key': 'startDate',
                'label': '开始日期',
                'type': 'date',
              }),
              XflowField.fromJson({
                'key': 'endDate',
                'label': '结束日期',
                'type': 'date',
              }),
            ],
            values: values,
            layout: const {},
            showProgressCard: false,
            showActionBar: false,
            onChanged: (key, value) => values[key] = value,
          ),
        ),
      ),
    );

    expect(find.text('开始日期'), findsOneWidget);
    expect(find.text('结束日期'), findsOneWidget);
    expect(find.text('至'), findsOneWidget);

    await tester.tap(find.text('年 / 月 / 日').first);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });
}
