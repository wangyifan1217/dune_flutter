import 'package:dunes_app/features/xflow/approval_todo_export.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('csv quotes commas and keeps the visible columns', () {
    final csv = approvalTodoCsv([
      XflowProposalItem(
        id: 1,
        businessType: 'FINANCE',
        code: 'S-1',
        title: '采购,补票',
        status: 'OPEN',
        createdByName: '朱子姝',
        createdAt: DateTime.utc(2026, 10, 26, 2, 8),
        actionTitle: '补传发票',
        templateKey: 'finance-admin-procurement',
        highlights: const [
          ApprovalListHighlight(label: '付款类型', value: '先款后票'),
        ],
        todoHint: const XflowTodoHint(
          id: 9,
          businessType: 'FINANCE',
          businessId: 1,
          status: 'OPEN',
        ),
      ),
    ]);
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('编号,单据名称,提交人,办理动作,待办状态,模板,摘要,创建时间'));
    expect(csv, contains('"采购,补票"'));
    expect(csv, contains('朱子姝'));
    expect(csv, contains('补传发票'));
    expect(csv, contains('待办理'));
    expect(csv, contains('付款类型:先款后票'));
  });

  test('date filter matches presets and custom ranges', () {
    final now = DateTime(2026, 12, 22, 15, 0);
    expect(
      approvalTodoMatchesDateFilter(null, preset: 'ALL', now: now),
      isTrue,
    );
    expect(
      approvalTodoMatchesDateFilter(null, preset: 'TODAY', now: now),
      isFalse,
    );
    expect(
      approvalTodoMatchesDateFilter(
        DateTime(2026, 12, 22, 8, 30),
        preset: 'TODAY',
        now: now,
      ),
      isTrue,
    );
    expect(
      approvalTodoMatchesDateFilter(
        DateTime(2026, 12, 16, 23, 59),
        preset: 'LAST_7',
        now: now,
      ),
      isTrue,
    );
    expect(
      approvalTodoMatchesDateFilter(
        DateTime(2026, 12, 15, 23, 59),
        preset: 'LAST_7',
        now: now,
      ),
      isFalse,
    );
    expect(
      approvalTodoMatchesDateFilter(
        DateTime(2026, 12, 1, 0, 0),
        preset: 'THIS_MONTH',
        now: now,
      ),
      isTrue,
    );
    expect(
      approvalTodoMatchesDateFilter(
        DateTime(2026, 11, 30, 23, 59),
        preset: 'THIS_MONTH',
        now: now,
      ),
      isFalse,
    );
    expect(
      approvalTodoMatchesDateFilter(
        DateTime(2026, 11, 10, 12, 0),
        preset: 'CUSTOM',
        customStart: DateTime(2026, 11, 1),
        customEnd: DateTime(2026, 11, 15),
        now: now,
      ),
      isTrue,
    );
    expect(
      approvalTodoDateFilterLabel(
        'CUSTOM',
        customStart: DateTime(2026, 11, 1),
        customEnd: DateTime(2026, 11, 15),
      ),
      '11-01~11-15',
    );
  });

  test('invoice return filter matches statuses and labels', () {
    final needUrge = XflowProposalItem(
      id: 1,
      businessType: 'FINANCE',
      code: 'S-1',
      title: '未回票单据',
      status: 'OPEN',
      createdByName: '张三',
      createdAt: DateTime.utc(2026, 12, 22),
      invoiceReturnStatus: 'NEED_URGE',
      invoiceReturnDetail: '未回票',
      canUrgeInvoice: true,
    );
    final returned = XflowProposalItem(
      id: 2,
      businessType: 'FINANCE',
      code: 'S-2',
      title: '已回票单据',
      status: 'DONE',
      createdByName: '李四',
      createdAt: DateTime.utc(2026, 12, 22),
      invoiceReturnStatus: 'RETURNED',
      invoiceReturnDetail: '已回票',
    );
    final notRequired = XflowProposalItem(
      id: 3,
      businessType: 'FINANCE',
      code: 'S-3',
      title: '用印单据',
      status: 'OPEN',
      createdByName: '王五',
      createdAt: DateTime.utc(2026, 12, 22),
    );

    expect(approvalTodoInvoiceFilterLabel('ALL'), '全部回票');
    expect(approvalTodoInvoiceFilterLabel('NEED_URGE'), '需催办');
    expect(approvalTodoInvoiceFilterLabel('RETURNED'), '已回票');
    expect(approvalTodoInvoiceFilterLabel('NOT_REQUIRED'), '无需回票');

    expect(approvalTodoMatchesInvoiceFilter(needUrge, filter: 'ALL'), isTrue);
    expect(
      approvalTodoMatchesInvoiceFilter(needUrge, filter: 'NEED_URGE'),
      isTrue,
    );
    expect(
      approvalTodoMatchesInvoiceFilter(returned, filter: 'NEED_URGE'),
      isFalse,
    );
    expect(
      approvalTodoMatchesInvoiceFilter(returned, filter: 'RETURNED'),
      isTrue,
    );
    expect(
      approvalTodoMatchesInvoiceFilter(notRequired, filter: 'NOT_REQUIRED'),
      isTrue,
    );
    expect(approvalTodoInvoiceStatusText(needUrge), '未回票');
    expect(approvalTodoInvoiceStatusText(returned), '已回票');
    expect(approvalTodoInvoiceStatusText(notRequired), '无需回票');

    final csv = approvalTodoCsv([needUrge, returned, notRequired]);
    expect(csv, contains('编号,单据名称,提交人,办理动作,待办状态,模板,摘要,创建时间,回票状态'));
    expect(csv, contains(',未回票'));
    expect(csv, contains(',已回票'));
    expect(csv, contains(',无需回票'));
  });
}
