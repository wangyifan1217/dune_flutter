import 'package:dunes_app/features/xflow/xflow_detail_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('XfDetApproveDock hides transfer button when disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XfDetApproveDock(
            onApprove: (_) async {},
            onReject: (_) async {},
          ),
        ),
      ),
    );
    expect(find.text('转签'), findsNothing);
    expect(find.text('驳回'), findsOneWidget);
    expect(find.text('通过'), findsOneWidget);
  });

  testWidgets('XfDetApproveDock shows and triggers transfer in both states', (
    tester,
  ) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XfDetApproveDock(
            onApprove: (_) async {},
            onReject: (_) async {},
            onTransfer: () async {
              count++;
            },
          ),
        ),
      ),
    );

    expect(find.text('转签'), findsOneWidget);
    await tester.tap(find.text('转签'));
    await tester.pumpAndSettle();
    expect(count, 1);

    await tester.tap(find.text('填写审批意见...'));
    await tester.pumpAndSettle();
    expect(find.text('转签'), findsOneWidget);
    await tester.tap(find.text('转签'));
    await tester.pumpAndSettle();
    expect(count, 2);
  });
}
