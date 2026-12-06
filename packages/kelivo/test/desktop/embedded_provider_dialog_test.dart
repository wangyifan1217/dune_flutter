import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:Kelivo/core/providers/assistant_provider.dart';
import 'package:Kelivo/core/providers/settings_provider.dart';
import 'package:Kelivo/desktop/desktop_settings_navigation_bus.dart';
import 'package:Kelivo/desktop/desktop_settings_page.dart';
import 'package:Kelivo/embedded/embedded_navigation_scope.dart';
import 'package:Kelivo/l10n/app_localizations.dart';

import '../support/business_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('embedded provider connection dialog keeps Turtle localization', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = SettingsProvider(createBusinessTestPreferences());
    addTearDown(settings.dispose);
    await tester.runAsync(() => settings.loaded);
    DesktopSettingsNavigationBus.instance.openProviders(providerKey: 'OpenAI');
    await tester.pumpWidget(
      MaterialApp(
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<AssistantProvider>(
              create: (_) => AssistantProvider(
                preferences: createBusinessTestPreferences(),
              ),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) => EmbeddedNavigationScope(
              onReturn: () {},
              returnLabel: '返回沙丘',
              child: child!,
            ),
            home: const Scaffold(body: DesktopSettingsPage()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    final context = tester.element(find.byType(DesktopSettingsPage));
    final l10n = AppLocalizations.of(context)!;
    await tester.tap(find.byTooltip(l10n.providerDetailPageTestButton).first);
    await tester.pumpAndSettle();
    expect(
      find.text(l10n.providerDetailPageTestConnectionTitle),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
