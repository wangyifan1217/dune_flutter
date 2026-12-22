import 'package:dunes_app/features/xflow/task_todo_actions.dart';
import 'package:dunes_app/features/xflow/task_todo_fields.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:flutter_test/flutter_test.dart';

XflowProposalItem _item(String action) => XflowProposalItem(
  id: 1,
  businessType: 'INVOICE',
  code: 'S-302',
  title: '发票申请',
  status: 'OPEN',
  createdByName: '李博睿',
  createdAt: DateTime(2026, 8, 28),
  primaryAction: action,
  actionTitle: '开具发票',
);

void main() {
  test('issue and re-upload invoice todos require files', () {
    expect(taskTodoNeedsInvoiceFiles('ISSUE_INVOICE'), isTrue);
    expect(taskTodoNeedsInvoiceFiles('UPLOAD_INVOICE'), isTrue);
    expect(taskTodoNeedsInvoiceFiles('PAY'), isFalse);
    expect(taskTodoNeedsInvoiceFiles('VERIFY_INVOICE'), isFalse);
  });

  test('issue invoice copy asks for drag-and-drop files', () {
    final copy = taskTodoConfirmCopy(_item('ISSUE_INVOICE'));
    expect(copy.body, contains('发票文件'));
    expect(copy.body, contains('拖拽'));
  });

  test('admin procurement paid todo drops payment voucher', () {
    final item = XflowProposalItem(
      id: 385,
      businessType: 'FINANCE_ADMIN_PROCUREMENT',
      code: 'S-385',
      title: '朱虹旭 - 行政采购申请单',
      status: 'OPEN',
      createdByName: '朱虹旭',
      createdAt: DateTime(2026, 9, 10),
      primaryAction: 'MARK_PAID',
      actionTitle: '已付款',
      templateKey: 'finance-admin-procurement',
      proposalType: '行政采购申请单',
      requiredFields: const ['actualPayAmount', 'paymentVoucher'],
    );
    expect(taskTodoIsAdminProcurement(item), isTrue);
    expect(taskTodoCompleteKeys(item), ['actualPayAmount']);
    expect(taskTodoConfirmCopy(item).body, contains('实付金额'));
    expect(taskTodoConfirmCopy(item).body, isNot(contains('支付凭证')));
  });

  test('loan mark paid drops payment voucher', () {
    final item = XflowProposalItem(
      id: 729,
      businessType: 'LOAN_REQUEST',
      code: 'S-729',
      title: '匡乐 - 借款申请单',
      status: 'OPEN',
      createdByName: '匡乐',
      createdAt: DateTime(2026, 9, 24),
      primaryAction: 'MARK_PAID',
      actionTitle: '已付款',
      templateKey: 'loan-request',
      requiredFields: const ['actualPayAmount', 'paymentVoucher'],
    );
    expect(taskTodoCompleteKeys(item), ['actualPayAmount']);
    expect(taskTodoConfirmCopy(item).body, contains('实付金额'));
    expect(taskTodoConfirmCopy(item).body, isNot(contains('支付凭证')));
  });

  test('urge only reminds the applicant', () {
    final item = _item('URGE');
    final copy = taskTodoConfirmCopy(item);
    expect(copy.body, contains('提醒申请人'));
    expect(copy.body, contains('不办结'));
    expect(copy.body, isNot(contains('无法收回')));
  });

  test('loan repay still asks for payment voucher', () {
    final item = XflowProposalItem(
      id: 730,
      businessType: 'LOAN_REQUEST',
      code: 'S-730',
      title: '匡乐 - 借款申请单',
      status: 'OPEN',
      createdByName: '匡乐',
      createdAt: DateTime(2026, 9, 24),
      primaryAction: 'REPAY',
      actionTitle: '已还款',
      templateKey: 'loan-request',
      requiredFields: const ['repayAmount', 'paymentVoucher'],
    );
    expect(taskTodoCompleteKeys(item), ['repayAmount', 'paymentVoucher']);
  });

  test('requiredFieldDefs treat payment voucher as upload on complete', () {
    final item = XflowProposalItem(
      id: 1,
      businessType: 'FINANCE_CONTRACT_PAYMENT',
      code: 'S-1',
      title: '合同付款',
      status: 'OPEN',
      createdByName: '出纳',
      createdAt: DateTime(2026, 9, 14),
      primaryAction: 'MARK_PAID',
      requiredFields: const ['actualPayAmount', 'paymentVoucher'],
      requiredFieldDefs: const [
        XflowTodoFieldDef(
          key: 'paymentVoucher',
          label: '支付凭证',
          type: 'upload',
        ),
      ],
    );
    expect(taskTodoCompleteKeys(item), ['actualPayAmount', 'paymentVoucher']);
    expect(
      taskTodoFieldIsUpload(
        'paymentVoucher',
        defs: item.requiredFieldDefs,
      ),
      isTrue,
    );
  });

  test('upload invoice copy mentions OCR amount check and shortfall', () {
    final copy = taskTodoConfirmCopy(_item('UPLOAD_INVOICE'));
    expect(copy.body, contains('自动识别金额'));
    expect(copy.body, contains('付款金额'));
    expect(copy.body, contains('补传差额'));
  });

  test('target payment amount prioritizes actualPayAmount', () {
    expect(taskTodoTargetPaymentAmount(const {}), 0);
    expect(
      taskTodoTargetPaymentAmount(const {
        'totalAmount': '1,200.00',
        'paymentAmount': '1,100.50',
        'actualPayAmount': '1,000.25',
      }),
      1000.25,
    );
    expect(
      taskTodoTargetPaymentAmount(const {
        'prepaymentAmount': {'value': '800.50'},
        'totalAmount': '900.00',
      }),
      800.5,
    );
  });

  test('ocr file extension detection supports pdf and images', () {
    expect(taskTodoIsInvoiceOcrName('inv.PDF'), isTrue);
    expect(taskTodoIsInvoiceOcrName('a.jpg'), isTrue);
    expect(taskTodoIsInvoiceOcrName('b.jpeg'), isTrue);
    expect(taskTodoIsInvoiceOcrName('c.png'), isTrue);
    expect(taskTodoIsInvoiceOcrName('d.docx'), isFalse);
  });

  test('returned invoice summary tracks shortfall and unrecognized items', () {
    final short = taskTodoReturnedInvoiceSummary([
      {
        'status': 'done',
        'invoiceRecordId': 1,
        'invoice': {'invoiceNo': '26440000000000000001', 'total': '600.00'},
      },
      {
        'status': 'done',
        'invoiceUnrecognized': true,
        'invoice': {'invoiceNo': '', 'total': '400.00'},
      },
    ], targetAmount: 1000);
    expect(short.count, 1);
    expect(short.unrecognized, 1);
    expect(short.recognizedTotal, 600);
    expect(short.shortfall, isTrue);
    expect(short.remaining, 400);

    final met = taskTodoReturnedInvoiceSummary([
      {
        'status': 'done',
        'invoiceRecordId': 1,
        'invoice': {'invoiceNo': '26440000000000000001', 'total': '600.00'},
      },
      {
        'status': 'done',
        'invoiceRecordId': 2,
        'invoice': {'invoiceNo': '26440000000000000002', 'total': '400.00'},
      },
    ], targetAmount: 1000);
    expect(met.count, 2);
    expect(met.recognizedTotal, 1000);
    expect(met.shortfall, isFalse);
    expect(met.remaining, 0);
  });
}
