import 'package:dunes_app/core/theme/dunes_theme.dart';
import 'package:dunes_app/features/nova/nova_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('NovaC4ThinkPanel is collapsed by default even while streaming', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: DunesTheme.light(),
        home: const Scaffold(
          body: NovaC4ThinkPanel(
            status: '思考中…',
            body: 'SELECT * FROM orders LIMIT 10;',
            streaming: true,
          ),
        ),
      ),
    );

    expect(find.text('深度思考'), findsOneWidget);
    expect(find.text('思考中…'), findsOneWidget);
    expect(find.text('SELECT * FROM orders LIMIT 10;'), findsNothing);

    await tester.tap(find.text('深度思考'));
    await tester.pumpAndSettle();

    expect(find.text('SELECT * FROM orders LIMIT 10;'), findsOneWidget);
  });

  testWidgets('NovaC4MessageBubble keeps think panel collapsed while streaming', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: DunesTheme.light(),
        home: const Scaffold(
          body: NovaC4MessageRow(
            mine: false,
            text: '',
            thinking: true,
            streaming: true,
            thinkText: '内部推理代码片段',
            thinkStatus: '思考中…',
          ),
        ),
      ),
    );

    expect(find.text('深度思考'), findsOneWidget);
    expect(find.text('内部推理代码片段'), findsNothing);
  });
}
