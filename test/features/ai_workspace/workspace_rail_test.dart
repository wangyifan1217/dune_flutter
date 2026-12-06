import 'package:dunes_app/core/navigation/navigation_controller.dart';
import 'package:dunes_app/features/shell/dunes_main_tab_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mobile workspace has its own entry', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final navigation = DunesNavigationController();
    addTearDown(navigation.dispose);
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: DunesMainTabBar(
              navigation: navigation,
              activeScreen: 'C1',
              onOpenAiWorkspace: () => opened++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('AI'));
    expect(opened, 1);
    expect(navigation.currentScreen, 'C1');
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets('PC workspace entry invokes its own callback', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final navigation = DunesNavigationController();
    addTearDown(navigation.dispose);
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: 760,
              child: DunesMainTabBar(
                navigation: navigation,
                activeScreen: 'C1',
                axis: Axis.vertical,
                onOpenAiWorkspace: () => opened++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('AI 工作区'));
    expect(opened, 1);
    expect(navigation.currentScreen, 'C1');
    debugDefaultTargetPlatformOverride = null;
  });
}
