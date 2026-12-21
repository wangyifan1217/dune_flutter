import 'package:Kelivo/core/database/business_preferences.dart';
import 'package:Kelivo/core/database/extension_entity_store.dart';
import 'package:Kelivo/core/models/assistant.dart';
import 'package:Kelivo/core/models/conversation.dart';
import 'package:Kelivo/core/providers/assistant_provider.dart';
import 'package:Kelivo/core/providers/environment_provider.dart';
import 'package:Kelivo/core/providers/mcp_provider.dart';
import 'package:Kelivo/core/providers/settings_provider.dart';
import 'package:Kelivo/core/providers/workspace_provider.dart';
import 'package:Kelivo/core/services/chat/chat_service.dart';
import 'package:Kelivo/core/services/sandbox/environment_manager.dart';
import 'package:Kelivo/core/services/workspace/workspace_runtime.dart';
import 'package:Kelivo/desktop/tools_popover.dart';
import 'package:Kelivo/embedded/host_inmemory_mcp.dart';
import 'package:Kelivo/features/chat/widgets/chat_tools_sheet.dart';
import 'package:Kelivo/features/mcp/widgets/mcp_conversation_sheet.dart';
import 'package:Kelivo/features/mcp/widgets/mcp_selection_guide.dart';
import 'package:Kelivo/l10n/app_localizations.dart';
import 'package:Kelivo/shared/widgets/ios_switch.dart';
import 'package:Kelivo/theme/palettes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../../support/business_test_harness.dart';

class _GuidedMcpProvider extends McpProvider {
  _GuidedMcpProvider({
    required super.preferences,
    super.hostMcpServers = const [],
    required this.fakeServers,
  });

  final List<McpServerConfig> fakeServers;

  @override
  List<McpServerConfig> get servers => fakeServers;

  @override
  List<McpServerConfig> get connectedServers => fakeServers;

  @override
  McpStatus statusFor(String id) => McpStatus.connected;

  @override
  bool canSelectServer(McpServerConfig s) => s.enabled;

  @override
  bool get hasAnyEnabled => fakeServers.any((s) => s.enabled);
}

class _SimpleChatService extends ChatService {
  _SimpleChatService(this._conversation);

  Conversation _conversation;

  @override
  String? get currentConversationId => _conversation.id;

  @override
  Conversation? getConversation(String id) =>
      _conversation.id == id ? _conversation : null;

  @override
  List<String> getConversationMcpServers(String id) =>
      _conversation.id == id ? _conversation.mcpServerIds : const <String>[];

  @override
  Future<void> setConversationMcpServers(
    String conversationId,
    List<String>? ids,
  ) async {
    _conversation = _conversation.copyWith(mcpServerIds: ids ?? const []);
    notifyListeners();
  }

  @override
  Future<void> toggleConversationMcpServer(
    String conversationId,
    String serverId,
    bool enabled,
  ) async {
    final next = _conversation.mcpServerIds.toSet();
    if (enabled) {
      next.add(serverId);
    } else {
      next.remove(serverId);
    }
    await setConversationMcpServers(conversationId, next.toList());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const assistantId = 'assistant-guide';

  Future<
    ({
      BusinessTestHarness harness,
      AssistantProvider assistants,
      SettingsProvider settings,
      EnvironmentProvider environment,
      _GuidedMcpProvider mcp,
      _SimpleChatService chat,
      WorkspaceProvider workspaces,
    })
  >
  createDeps(WidgetTester tester) async {
    final harness = await createBusinessTestHarness(
      initial: {
        'assistants_v1': Assistant.encodeList(const [
          Assistant(id: assistantId, name: '默认助手', mcpServerIds: []),
        ]),
      },
    );
    final assistants = AssistantProvider(preferences: harness.preferences);
    await assistants.loaded;
    final settings = SettingsProvider(harness.preferences);
    await settings.loaded;
    final environment = EnvironmentProvider(preferences: harness.preferences);
    await environment.loaded;
    final workspaces = WorkspaceProvider(
      store: ExtensionEntityStore(harness.database),
    );
    await workspaces.loaded;
    final chat = _SimpleChatService(
      Conversation(id: 'conv-1', title: '测试对话', assistantId: assistantId),
    );
    final mcp = _GuidedMcpProvider(
      preferences: harness.preferences,
      hostMcpServers: [
        HostInMemoryMcpServer(
          id: 'dunes_kb',
          name: '沙丘知识库',
          description: '按你的权限搜索并读取个人与团队知识库文档',
          recommendedFor: '查公司制度、业务规范、沉淀文档与资料',
          engineFactory: () => throw UnimplementedError(),
        ),
      ],
      fakeServers: [
        McpServerConfig(
          id: 'dunes_kb',
          enabled: true,
          name: '沙丘知识库',
          transport: McpTransportType.inmemory,
          tools: [McpToolConfig(enabled: true, name: 'search_docs')],
        ),
        McpServerConfig(
          id: 'kelivo_fetch',
          enabled: true,
          name: '@kelivo/fetch',
          transport: McpTransportType.inmemory,
          tools: [McpToolConfig(enabled: true, name: 'fetch')],
        ),
      ],
    );
    return (
      harness: harness,
      assistants: assistants,
      settings: settings,
      environment: environment,
      mcp: mcp,
      chat: chat,
      workspaces: workspaces,
    );
  }

  Widget wrap({
    required BusinessTestHarness harness,
    required AssistantProvider assistants,
    required SettingsProvider settings,
    required EnvironmentProvider environment,
    required _GuidedMcpProvider mcp,
    required _SimpleChatService chat,
    required WorkspaceProvider workspaces,
    required Widget child,
    Brightness brightness = Brightness.light,
    double textScale = 1.0,
  }) {
    final palette = ThemePalettes.defaultPalette;
    return MultiProvider(
      providers: [
        Provider<BusinessPreferences>.value(value: harness.preferences),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider<EnvironmentProvider>.value(value: environment),
        ChangeNotifierProvider<WorkspaceRuntimeProvider>(
          create: (_) => WorkspaceRuntimeProvider(),
        ),
        Provider<EnvironmentManager?>.value(value: null),
        ChangeNotifierProvider<AssistantProvider>.value(value: assistants),
        ChangeNotifierProvider<McpProvider>.value(value: mcp),
        ChangeNotifierProvider<ChatService>.value(value: chat),
        ChangeNotifierProvider<WorkspaceProvider>.value(value: workspaces),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          colorScheme: brightness == Brightness.dark
              ? palette.dark
              : palette.light,
        ),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  testWidgets(
    'ChatToolsSheet shows plain-language guide when all MCPs are off and keeps descriptions after enabling one',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final deps = await createDeps(tester);
      await tester.pumpWidget(
        wrap(
          harness: deps.harness,
          assistants: deps.assistants,
          settings: deps.settings,
          environment: deps.environment,
          mcp: deps.mcp,
          chat: deps.chat,
          workspaces: deps.workspaces,
          child: const ChatToolsSheet(assistantId: assistantId),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(McpAllOffGuideCard.cardKey), findsOneWidget);
      expect(find.text('当前未开启扩展能力（MCP）'), findsOneWidget);
      expect(
        find.textContaining('按你的权限搜索并读取个人与团队知识库文档'),
        findsOneWidget,
      );
      expect(find.textContaining('适用：查公司制度'), findsOneWidget);
      expect(find.textContaining('读取你在对话中提供的公开网页链接'), findsOneWidget);

      final kbRow = find.byKey(ChatToolsSheet.mcpServerKey('dunes_kb'));
      await tester.tap(
        find.descendant(of: kbRow, matching: find.byType(IosSwitch)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(McpAllOffGuideCard.cardKey), findsNothing);
      expect(
        find.textContaining('按你的权限搜索并读取个人与团队知识库文档'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ChatToolsSheet guidance stays readable at 1.3 text scale in both themes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final deps = await createDeps(tester);
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          wrap(
            harness: deps.harness,
            assistants: deps.assistants,
            settings: deps.settings,
            environment: deps.environment,
            mcp: deps.mcp,
            chat: deps.chat,
            workspaces: deps.workspaces,
            brightness: brightness,
            textScale: 1.3,
            child: const ChatToolsSheet(assistantId: assistantId),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(McpAllOffGuideCard.cardKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('Desktop tools popover shows friendly guide when all MCPs off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final deps = await createDeps(tester);
    final anchor = GlobalKey();
    await tester.pumpWidget(
      wrap(
        harness: deps.harness,
        assistants: deps.assistants,
        settings: deps.settings,
        environment: deps.environment,
        mcp: deps.mcp,
        chat: deps.chat,
        workspaces: deps.workspaces,
        child: Builder(
          builder: (context) => Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              key: anchor,
              width: 420,
              height: 44,
              child: TextButton(
                onPressed: () => showDesktopToolsPopover(
                  context,
                  anchorKey: anchor,
                  assistantId: assistantId,
                  supportsModelTools: true,
                ),
                child: const Text('打开工具'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开工具'));
    await tester.pumpAndSettle();

    expect(find.byKey(McpAllOffGuideCard.cardKey), findsOneWidget);
    expect(find.textContaining('查公司制度'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Conversation MCP sheet shows friendly guide when all MCPs off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final deps = await createDeps(tester);
    await tester.pumpWidget(
      wrap(
        harness: deps.harness,
        assistants: deps.assistants,
        settings: deps.settings,
        environment: deps.environment,
        mcp: deps.mcp,
        chat: deps.chat,
        workspaces: deps.workspaces,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showConversationMcpSheet(
              context,
              conversationId: 'conv-1',
            ),
            child: const Text('选择 MCP'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('选择 MCP'));
    await tester.pumpAndSettle();

    expect(find.byKey(McpAllOffGuideCard.cardKey), findsOneWidget);
    expect(find.textContaining('按你的权限搜索并读取个人与团队知识库文档'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
