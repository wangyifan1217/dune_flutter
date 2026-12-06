import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:Kelivo/embedded/embedded_navigation_scope.dart';
import 'package:Kelivo/features/settings/widgets/custom_theme_widgets.dart';

void main() {
  testWidgets('embedded dialogs keep Turtle providers and close locally', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Provider<String>.value(
          value: 'Turtle state',
          child: MaterialApp(
            builder: (context, child) => EmbeddedNavigationScope(
              onReturn: () {},
              returnLabel: '返回沙丘',
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAppDialog<void>(
                    context,
                    child: Builder(
                      builder: (context) => Text(context.read<String>()),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Turtle state'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Turtle state'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
