import 'package:Kelivo/embedded/embedded_navigation_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('exposes host return action to descendants', (tester) async {
    var returned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EmbeddedNavigationScope(
          returnLabel: 'Return to host',
          onReturn: () => returned = true,
          child: Builder(
            builder: (context) {
              final host = EmbeddedNavigationScope.maybeOf(context)!;
              return TextButton(
                onPressed: host.onReturn,
                child: Text(host.returnLabel),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Return to host'));
    expect(returned, isTrue);
  });
}
