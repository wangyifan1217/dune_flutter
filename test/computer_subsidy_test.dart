import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/xflow/xflow_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/xflow/computer_subsidy.dart';
import 'package:dunes_app/features/xflow/electronic_reimbursement_form.dart';

void main() {
  testWidgets('审批人必须逐项核对，上传购机发票回填价税合计', (tester) async {
    final service = XflowService(
      session: const AuthSession(
        phone: '',
        userId: 7,
        token: 'test',
        apiBase: 'https://flow.example.test/api/v1',
        roles: [],
      ),
      client: MockClient((request) async {
        final invoice = request.url.path.endsWith('private-attachments');
        if (invoice) {
          expect(request.url.queryParameters['computer'], 'invoice');
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'success': true,
              'data': invoice
                  ? {'invoiceTotal': '7890.50'}
                  : {
                      'checks': ['核对规格', '核对真实性'],
                    },
            }),
          ),
          200,
          headers: {"content-type": "application/json; charset=utf-8"},
        );
      }),
    );
    final file = await service.uploadHrPrivateAttachment(
      bytes: Uint8List.fromList([1]),
      fileName: '发票.png',
      computer: 'invoice',
    );
    expect(file['invoiceTotal'], '7890.50');
    List<String>? checks;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                checks = await confirmComputerChecks(context, service, 11);
              },
              child: const Text('通过'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('通过'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('核对规格'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tap(find.text('核对真实性'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认并通过'));
    await tester.pumpAndSettle();
    expect(checks, ['核对规格', '核对真实性']);
  });

  test('电脑补贴按岗位封顶并折算已使用月数，精确到分', () {
    final values = <String, dynamic>{
      'postCategory': '非研发',
      'invoiceAmount': '9800',
      'purchaseDate': '2026-06-30',
    };
    final now = DateTime.utc(2026, 12, 15);
    updateComputerAmounts(values, now: now);
    expect(values['usedMonths'], 6);
    expect(values['eligibleAmount'], '6666.67');
    expect(values['monthlySubsidy'], '185.19');
    values['postCategory'] = 'AI研发';
    updateComputerAmounts(values, now: now);
    expect(values['monthlySubsidy'], '226.85');
    values['invoiceAmount'] = '';
    updateComputerAmounts(values, now: now);
    expect(values['monthlySubsidy'], isNull);
    expect(kReimbursementExpenseTypes, contains('电脑补贴'));
  });
}
