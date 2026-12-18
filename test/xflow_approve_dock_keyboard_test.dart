import 'package:dunes_app/core/navigation/navigation_controller.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/xflow/native_b10_page.dart';
import 'package:dunes_app/features/xflow/native_xflow_submission_page.dart';
import 'package:dunes_app/features/xflow/xflow_detail_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const session = AuthSession(
    phone: '13800138000',
    userId: 7,
    token: 't',
    apiBase: 'http://127.0.0.1:1',
    roles: [],
  );

  testWidgets('approval dock stays above soft keyboard inside non-resizing shell', (
    tester,
  ) async {
    const screenSize = Size(390, 844);
    const keyboardHeight = 320.0;

    tester.view.physicalSize = screenSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget buildHost(double bottomInset) {
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: screenSize,
            viewInsets: EdgeInsets.only(bottom: bottomInset),
          ),
          // 模拟 DunesShell 外层 Scaffold(resizeToAvoidBottomInset: false)
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Builder(
              builder: (context) {
                final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
                return Scaffold(
                  resizeToAvoidBottomInset: true,
                  body: Column(
                    children: [
                      const Expanded(
                        child: ColoredBox(color: Colors.transparent),
                      ),
                      XfDetApproveDock(
                        onApprove: (_) async {},
                        onReject: (_) async {},
                        compact: keyboardOpen,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(buildHost(0));
    expect(find.text('填写审批意见...'), findsOneWidget);

    // 模拟其它输入区域弹起键盘：未点击审批意见框时不应强行展开审批卡片
    await tester.pumpWidget(buildHost(keyboardHeight));
    expect(find.text('填写审批意见...'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    // 点击「填写审批意见...」并弹出软键盘
    await tester.tap(find.text('填写审批意见...'));
    await tester.pumpAndSettle();

    final fieldFinder = find.byType(TextField);
    expect(fieldFinder, findsOneWidget);

    await tester.enterText(fieldFinder, '这个采购跟和包三期有什么关系？');
    await tester.pump();

    final fieldRect = tester.getRect(fieldFinder);
    final dockRect = tester.getRect(find.byType(XfDetApproveDock));
    final visibleBottom = screenSize.height - keyboardHeight;

    expect(fieldRect.bottom, lessThanOrEqualTo(visibleBottom));
    expect(dockRect.bottom, lessThanOrEqualTo(visibleBottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('NativeXflowSubmissionPage owns a keyboard-resizing Scaffold', (
    tester,
  ) async {
    final nav = DunesNavigationController(initialScreen: 'XFS');
    addTearDown(nav.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: NativeXflowSubmissionPage(
            session: session,
            navigation: nav,
            businessType: 'CONTRACT_SEAL',
            businessId: 1,
            backScreen: 'B1',
            onEdit: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(NativeXflowSubmissionPage),
        matching: find.byType(Scaffold),
      ),
    );
    expect(scaffold.resizeToAvoidBottomInset, isTrue);
  });

  testWidgets('NativeB10Page owns a keyboard-resizing Scaffold', (tester) async {
    final nav = DunesNavigationController(initialScreen: 'B10');
    addTearDown(nav.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: NativeB10Page(
            session: session,
            navigation: nav,
            proposalId: 1,
            todoHint: null,
            backScreen: 'B1',
            onReedit: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(NativeB10Page),
        matching: find.byType(Scaffold),
      ),
    );
    expect(scaffold.resizeToAvoidBottomInset, isTrue);
  });
}
