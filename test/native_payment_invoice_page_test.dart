import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/payment_invoice/native_payment_invoice_page.dart';
import 'package:dunes_app/features/payment_invoice/payment_invoice_service.dart';

void main() {
  Future<void> pumpWide(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(child);
  }

  const denied = AuthSession(
    phone: '13800138000',
    userId: 7,
    token: 'token',
    apiBase: 'http://example.test/api/v1',
    roles: [],
  );
  const allowed = AuthSession(
    phone: '13800138000',
    userId: 7,
    token: 'token',
    apiBase: 'http://example.test/api/v1',
    roles: [],
    paymentInvoiceAccess: true,
  );

  testWidgets('hides ledger when payment invoice access is off', (tester) async {
    await pumpWide(
      tester,
      const MaterialApp(
        home: Scaffold(
          body: NativePaymentInvoicePage(session: denied, staticPreview: false),
        ),
      ),
    );
    expect(find.text('暂无权限查看付款发票审批'), findsOneWidget);
    expect(find.text('付款审批'), findsNothing);
  });

  testWidgets('shows payment ledger filters and purpose column', (tester) async {
    final service = PaymentInvoiceService(
      session: allowed,
      progressStore: MemoryPaymentInvoiceProgressStore(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/payment-invoices')) {
          final kind = request.url.queryParameters['kind'];
          final items = kind == 'invoice'
              ? [
                  {
                    'businessId': 22,
                    'businessType': 'INVOICE',
                    'title': '发票申请',
                    'tagLabel': '发票审批',
                    'status': 'APPROVED',
                    'createdByName': '赵六',
                    'createdAt': '2026-09-04T02:00:00Z',
                    'formData': {
                      'appliedAmount': 2000,
                      'issuedAmount': 500,
                      'customerName': '平安',
                      'expensePurpose': '信息服务费',
                    },
                  },
                ]
              : [
                  {
                    'businessId': 21,
                    'businessType': 'FINANCE_PROMOTION_PAYMENT',
                    'templateKey': 'finance-promotion-payment',
                    'title': '推广费付款',
                    'tagLabel': '付款审批',
                    'status': 'APPROVED',
                    'createdByName': '王五',
                    'createdAt': '2026-09-03T02:00:00Z',
                    'formData': {
                      'expensePurpose': '渠道推广投放',
                      'payeeAccount': '对公户 9988',
                      'payAccountType': '对公',
                    },
                  },
                  {
                    'businessId': 23,
                    'businessType': 'FINANCE_ADMIN_PROCUREMENT',
                    'templateKey': 'finance-admin-procurement',
                    'tagLabel': '付款审批',
                    'title': '待审采购',
                    'status': 'PENDING',
                    'createdByName': '钱七',
                    'createdAt': '2026-09-05T02:00:00Z',
                    'formData': {
                      'expensePurpose': '待审办公费',
                      'payeeAccount': '对公户 1001',
                      'payAccountType': '对公',
                    },
                  },
                ];
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {
                  'items': items,
                  'total': items.length,
                  'page': 1,
                  'pageSize': 10,
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      }),
    );

    await pumpWide(
      tester,
      MaterialApp(
        home: Scaffold(
          body: NativePaymentInvoicePage(
            session: allowed,
            service: service,
            staticPreview: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('付款审批'), findsOneWidget);
    expect(find.text('发票审批'), findsOneWidget);
    expect(find.text('ID'), findsNothing);
    expect(find.text('渠道推广投放'), findsOneWidget);
    expect(find.text('待审办公费'), findsOneWidget);
    expect(find.text('当前仅展示我发起的单据'), findsNothing);
    expect(find.text('查看'), findsNWidgets(2));
    expect(find.text('打印'), findsNWidgets(2));

    await tester.tap(find.text('发票审批'));
    await tester.pumpAndSettle();
    expect(find.text('信息服务费'), findsOneWidget);
    expect(find.text('平安'), findsOneWidget);
    expect(find.text('完结'), findsOneWidget);
    expect(find.text('下一页'), findsOneWidget);
  });

  testWidgets('static preview shows sample payment ledger without access', (
    tester,
  ) async {
    await pumpWide(
      tester,
      const MaterialApp(
        home: Scaffold(
          body: NativePaymentInvoicePage(session: denied, staticPreview: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('叶子扬行政采购审批'), findsWidgets);
    expect(find.text('查看'), findsWidgets);
    expect(find.text('打印'), findsWidgets);
    expect(find.textContaining('每页 10 条'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.text('下一页'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('年会场地布置及物料'), findsOneWidget);
  });

  testWidgets('supports dragging, auto-fitting, resetting, and persisting column widths', (
    tester,
  ) async {
    final widthStore = MemoryPaymentInvoiceColumnWidthStore();
    final service = PaymentInvoiceService(
      session: allowed,
      progressStore: MemoryPaymentInvoiceProgressStore(),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/payment-invoices')) {
          final kind = request.url.queryParameters['kind'];
          final items = kind == 'invoice'
              ? [
                  {
                    'businessId': 31,
                    'businessType': 'INVOICE',
                    'title': '发票申请',
                    'tagLabel': '发票审批',
                    'status': 'APPROVED',
                    'createdByName': '赵六',
                    'createdAt': '2026-09-04T02:00:00Z',
                    'formData': {
                      'appliedAmount': 1234567.89,
                      'issuedAmount': 500000,
                      'customerName': '平安科技',
                      'expensePurpose': '年度信息服务费结算',
                    },
                  },
                ]
              : [
                  {
                    'businessId': 32,
                    'businessType': 'FINANCE_ADMIN_PROCUREMENT',
                    'templateKey': 'finance-admin-procurement',
                    'title': '行政采购审批',
                    'tagLabel': '付款审批',
                    'status': 'APPROVED',
                    'createdByName': '叶子扬',
                    'createdAt': '2026-09-03T02:00:00Z',
                    'formData': {
                      'appliedAmount': 1234567.89,
                      'expensePurpose': '服务器托管与网络专线年费',
                      'payeeAccount': '招商银行 571900112233',
                      'payAccountType': '对公',
                    },
                  },
                ];
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {
                  'items': items,
                  'total': items.length,
                  'page': 1,
                  'pageSize': 10,
                },
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      }),
    );

    Widget buildPage() => MaterialApp(
      home: Scaffold(
        body: NativePaymentInvoicePage(
          session: allowed,
          service: service,
          columnWidthStore: widthStore,
          staticPreview: false,
        ),
      ),
    );

    double headerCellWidth(String key) {
      final handle = find.byKey(ValueKey('payment_invoice_resize_$key'));
      final sizedBox = find.ancestor(
        of: handle,
        matching: find.byType(SizedBox),
      );
      for (final elem in sizedBox.evaluate()) {
        final widget = elem.widget as SizedBox;
        if (widget.width != null && widget.width! > 20) {
          return widget.width!;
        }
      }
      fail('Could not find header SizedBox width for $key');
    }

    await pumpWide(tester, buildPage());
    await tester.pumpAndSettle();

    expect(headerCellWidth('date'), 118);
    expect(headerCellWidth('appliedAmount'), 128);
    expect(find.text('自动适应列宽'), findsOneWidget);
    expect(find.text('恢复默认列宽'), findsNothing);

    await tester.drag(
      find.byKey(const ValueKey('payment_invoice_resize_date')),
      const Offset(40, 0),
    );
    await tester.pumpAndSettle();
    expect(headerCellWidth('date'), 158);
    expect(find.text('恢复默认列宽'), findsOneWidget);

    final persisted = await widthStore.load();
    expect(persisted['payment']?['date'], 158);

    // Rebuild page to simulate refresh and ensure width restores from store.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await pumpWide(tester, buildPage());
    await tester.pumpAndSettle();
    expect(headerCellWidth('date'), 158);

    // Switching to invoice tab keeps its own independent defaults.
    await tester.tap(find.text('发票审批'));
    await tester.pumpAndSettle();
    expect(headerCellWidth('date'), 118);
    expect(headerCellWidth('appliedAmount'), 128);
    expect(headerCellWidth('issuedAmount'), 128);
    expect(headerCellWidth('unissuedAmount'), 128);

    // Auto-fit all columns on invoice tab persists widths independently.
    await tester.tap(find.text('自动适应列宽'));
    await tester.pumpAndSettle();
    final afterAutoFit = await widthStore.load();
    expect(afterAutoFit['invoice']?['appliedAmount'], isNotNull);
    expect(afterAutoFit['payment']?['date'], 158);

    // Resetting invoice tab leaves payment tab's saved width untouched.
    await tester.tap(find.text('恢复默认列宽'));
    await tester.pumpAndSettle();
    expect(headerCellWidth('appliedAmount'), 128);
    final afterReset = await widthStore.load();
    expect(afterReset['invoice'], isNull);
    expect(afterReset['payment']?['date'], 158);
  });
}
