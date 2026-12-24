import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/models/chat_message.dart';
import '../main.dart' show MyApp, resetEmbeddedStartupFlags;
import '../core/providers/settings_provider.dart' show ProviderConfig;
import '../core/services/search/search_service.dart' show SearchServiceOptions;
import 'embedded_navigation_scope.dart'
    show EmbeddedComposerSendRequest, EmbeddedPromptPayload;
import 'embedded_runtime.dart';
import 'embedded_asset_bundle.dart';
import 'host_bridge.dart' show HostSyncedSession, HostWorkspaceAssistant;
import 'host_inmemory_mcp.dart';

export 'embedded_navigation_scope.dart'
    show
        EmbeddedComposerDocument,
        EmbeddedComposerSendRequest,
        EmbeddedPromptPayload;
export 'host_bridge.dart' show HostSyncedSession, HostWorkspaceAssistant;
export 'host_inmemory_mcp.dart' show HostInMemoryMcpServer, InMemoryMcpEngine;

/// Displays Kelivo's original app inside a host route with isolated storage.
class KelivoEmbeddedView extends StatefulWidget {
  const KelivoEmbeddedView({
    super.key,
    required this.dataDirectory,
    required this.onReturn,
    required this.returnLabel,
    this.openRuntime,
    this.hostName,
    this.hostAvatarBuilder,
    this.hostModel,
    this.hostSearchService,
    this.hostMcpServers = const [],
    this.loadingBuilder,
    this.onReady,
    this.onWorkingStateChanged,
    this.onTaskCompleted,
    this.focusConversationRequest,
    this.onHostUriTap,
    this.promptRequest,
    this.onPromptConsumed,
    this.syncedSessions,
    this.onAssistantsChanged,
    this.assistantFooterActionsBuilder,
    this.assistantAttachmentsBuilder,
    this.emptyHomeTopBuilder,
    this.composerLeadingActionBuilder,
    this.composerBannerBuilder,
    this.composerHintBuilder,
    this.shouldInterceptSend,
    this.onInterceptSend,
  });

  final Directory dataDirectory;
  final VoidCallback onReturn;
  final String returnLabel;
  final String? hostName;
  final Widget Function(BuildContext context, double size)? hostAvatarBuilder;
  final ProviderConfig Function()? hostModel;
  final SearchServiceOptions Function()? hostSearchService;
  final List<HostInMemoryMcpServer> hostMcpServers;
  final WidgetBuilder? loadingBuilder;
  final VoidCallback? onReady;

  /// 只读状态回调：当前是否有后台流式生成任务进行中。
  final void Function(bool working, String? activeTitle)? onWorkingStateChanged;

  /// 只读完成回调：某个流式任务从运行中结束时触发。
  final void Function(String conversationId, String title)? onTaskCompleted;

  /// 宿主请求定位到指定会话（如点击完成浮岛直达结果）。
  final ValueListenable<String?>? focusConversationRequest;

  /// 宿主自定义 DeepLink（如 `dunes://...`）点击回调。
  final bool Function(Uri uri)? onHostUriTap;

  /// 宿主发来的上下文提问请求（自动新建会话并发送或预填）。
  final ValueListenable<EmbeddedPromptPayload?>? promptRequest;

  /// 当嵌入聊天控制器已接手处理某条宿主提问请求后触发，用于宿主清空待消费请求避免重复触发。
  final ValueChanged<String>? onPromptConsumed;

  /// 宿主轻副驾驶自动同步进工作台「话题」明细的会话列表。
  final ValueListenable<List<HostSyncedSession>>? syncedSessions;

  /// 向宿主推送当前工作台配置的助手列表，供轻副驾驶选择复用。
  final void Function(List<HostWorkspaceAssistant> assistants)?
  onAssistantsChanged;

  /// 宿主注入到每条 AI 回答底部的快捷微按钮（如回填沙丘、存知识库、存微盘）。
  final List<Widget> Function(BuildContext context, String messageText)?
  assistantFooterActionsBuilder;

  /// 宿主注入到每条 AI 回答正文下方的附件卡片（接收原始 Markdown，如生成文件卡片）。
  final Widget? Function(BuildContext context, String rawMessageContent)?
  assistantAttachmentsBuilder;

  /// 宿主注入到空白新会话首页顶部的个性化动态卡片区（如今日优先待办、继续上次工作）。
  final Widget? Function(
    BuildContext context,
    ValueChanged<String> onSelectPrompt,
  )?
  emptyHomeTopBuilder;

  /// 宿主注入到输入框左下角工具栏最前方的模式选择器（如「✦ 专业」）。
  final Widget? Function(BuildContext context, String? conversationId)?
  composerLeadingActionBuilder;

  /// 宿主注入到输入框内部上方的模式状态条（如当前选中的专业能力、续改版本与高级选项）。
  final Widget? Function(BuildContext context, String? conversationId)?
  composerBannerBuilder;

  /// 宿主覆盖输入框占位提示语。
  final String? Function(BuildContext context, String? conversationId)?
  composerHintBuilder;

  /// 是否由宿主拦截本次发送（如专业模式任务直发到沙箱 Runner 并内联落入对话流）。
  final bool Function(String? conversationId)? shouldInterceptSend;

  /// 宿主拦截发送的实际处理回调；返回 true 表示已成功处理并清空输入框。
  final Future<bool> Function(
    BuildContext context,
    EmbeddedComposerSendRequest request,
  )?
  onInterceptSend;

  @visibleForTesting
  final Future<KelivoEmbeddedRuntime> Function(Directory)? openRuntime;

  @override
  State<KelivoEmbeddedView> createState() => _KelivoEmbeddedViewState();
}

class _KelivoEmbeddedViewState extends State<KelivoEmbeddedView> {
  /// 串行化上一次 runtime.close()，防止销毁后迅速重进时抢占 SQLite 租约导致永久白屏。
  static Future<void> _pendingClose = Future<void>.value();

  late Future<KelivoEmbeddedRuntime> _opening;
  KelivoEmbeddedRuntime? _runtime;
  bool _notifiedReady = false;
  final Map<String, String> _streamingConversations = <String, String>{};
  bool _lastWorking = false;
  String? _lastWorkingTitle;
  Timer? _chatScanTimer;
  Timer? _workingWatchdogTimer;
  static const String _kSyncedInlineConvMapKey = 'host_synced_inline_conv_map_v1';
  static const String _kDeletedSyncedConvMarker = '__deleted__';
  final Map<String, String> _syncedConversationIds = <String, String>{};
  bool _syncedMapLoaded = false;
  bool _syncInFlight = false;
  bool _syncQueued = false;

  @override
  void initState() {
    super.initState();
    widget.focusConversationRequest?.addListener(_handleFocusConversation);
    widget.syncedSessions?.addListener(_scheduleSyncSessions);
    _opening = _open();
  }

  @override
  void didUpdateWidget(covariant KelivoEmbeddedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusConversationRequest != widget.focusConversationRequest) {
      oldWidget.focusConversationRequest?.removeListener(
        _handleFocusConversation,
      );
      widget.focusConversationRequest?.addListener(_handleFocusConversation);
    }
    if (oldWidget.syncedSessions != widget.syncedSessions) {
      oldWidget.syncedSessions?.removeListener(_scheduleSyncSessions);
      widget.syncedSessions?.addListener(_scheduleSyncSessions);
      _scheduleSyncSessions();
    }
  }

  void _emitWorkspaceAssistants(KelivoEmbeddedRuntime runtime) {
    final cb = widget.onAssistantsChanged;
    if (cb == null) return;
    try {
      final raw = runtime.preferences.getString('assistants_v1');
      if (raw == null || raw.trim().isEmpty) {
        cb(const <HostWorkspaceAssistant>[]);
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final out = <HostWorkspaceAssistant>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = '${item['id'] ?? ''}'.trim();
        final name = '${item['name'] ?? ''}'.trim();
        if (id.isEmpty || name.isEmpty) continue;
        final prompt = '${item['systemPrompt'] ?? ''}'.trim();
        out.add(
          HostWorkspaceAssistant(
            id: id,
            name: name,
            systemPrompt: prompt,
          ),
        );
      }
      cb(out);
    } catch (_) {}
  }

  void _scheduleSyncSessions() {
    if (_runtime == null || !mounted) return;
    if (_syncInFlight) {
      _syncQueued = true;
      return;
    }
    unawaited(_syncSessionsToWorkspace());
  }

  void _loadSyncedConversationMap(KelivoEmbeddedRuntime runtime) {
    if (_syncedMapLoaded) return;
    _syncedMapLoaded = true;
    try {
      final raw = runtime.preferences.getString(_kSyncedInlineConvMapKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final k = '${entry.key}'.trim();
        final v = '${entry.value}'.trim();
        if (k.isNotEmpty && v.isNotEmpty) {
          _syncedConversationIds[k] = v;
        }
      }
    } catch (_) {}
  }

  Future<void> _persistSyncedConversationMap(
    KelivoEmbeddedRuntime runtime,
  ) async {
    try {
      await runtime.preferences.setString(
        _kSyncedInlineConvMapKey,
        jsonEncode(_syncedConversationIds),
      );
    } catch (_) {}
  }

  bool _inlineDuplicatesCleaned = false;

  Future<void> _syncSessionsToWorkspace() async {
    final runtime = _runtime;
    final sessions = widget.syncedSessions?.value ?? const <HostSyncedSession>[];
    if (runtime == null || (sessions.isEmpty && _inlineDuplicatesCleaned)) {
      return;
    }
    _syncInFlight = true;
    try {
      // 必须先等待 ChatService.init() 完成，否则 getAllConversations/getConversation 会返回空导致每次都新建重复会话。
      await runtime.chat.init();
      if (!mounted || _runtime != runtime) return;
      _loadSyncedConversationMap(runtime);
      var mapDirty = false;
      Map<String, String>? inlineConvIndex;

      Future<Map<String, String>> ensureInlineConvIndex() async {
        if (inlineConvIndex != null) return inlineConvIndex!;
        final index = <String, String>{};
        final groupedByPrefix = <String, List<({String convId, int msgCount})>>{};
        for (final c in runtime.chat.getAllConversations()) {
          final cached = runtime.chat.getMessages(c.id);
          final msgs = cached.isNotEmpty
              ? cached
              : await runtime.chat.loadMessages(c.id);
          for (final m in msgs) {
            if (m.id.startsWith('inline:')) {
              final sep = m.id.indexOf(':', 7);
              if (sep > 7) {
                final prefix = m.id.substring(0, sep + 1);
                groupedByPrefix.putIfAbsent(prefix, () => []).add((
                  convId: c.id,
                  msgCount: msgs.length,
                ));
              }
              break;
            }
          }
        }
        // 自动清理历史遗留的同一轻驾驶舱会话重复副本：保留消息最全的一条，删除多余重复会话。
        for (final entry in groupedByPrefix.entries) {
          final list = entry.value;
          list.sort((a, b) => b.msgCount.compareTo(a.msgCount));
          final keeper = list.first.convId;
          index[entry.key] = keeper;
          if (!_inlineDuplicatesCleaned && list.length > 1) {
            for (final dup in list.skip(1)) {
              try {
                await runtime.chat.deleteConversation(dup.convId);
              } catch (_) {}
            }
          }
        }
        _inlineDuplicatesCleaned = true;
        inlineConvIndex = index;
        return index;
      }

      // 首次进入先执行一次索引与历史重复清理，即使本地映射已存在也顺带清掉之前累积的重复会话。
      if (!_inlineDuplicatesCleaned) {
        await ensureInlineConvIndex();
      }

      for (final s in sessions) {
        if (s.messages.isEmpty) continue;
        var convId = _syncedConversationIds[s.sessionId];
        if (convId == _kDeletedSyncedConvMarker) {
          // 用户已在 Turtle 工作台中删除过该同步会话，不再重新恢复。
          continue;
        }
        if (convId == null || runtime.chat.getConversation(convId) == null) {
          final prefix = 'inline:${s.sessionId}:';
          final index = await ensureInlineConvIndex();
          final matchedConvId = index[prefix];
          if (matchedConvId != null &&
              runtime.chat.getConversation(matchedConvId) != null) {
            convId = matchedConvId;
          } else if (convId != null) {
            // 之前曾同步过（convId 有记录），但现在工作台中已找不到且无其他副本，说明被用户手动删除。
            _syncedConversationIds[s.sessionId] = _kDeletedSyncedConvMarker;
            mapDirty = true;
            continue;
          } else {
            final created = await runtime.chat.createConversation(
              title: s.title,
              assistantId: s.assistantId,
              activate: false,
            );
            convId = created.id;
          }
          _syncedConversationIds[s.sessionId] = convId;
          index[prefix] = convId;
          mapDirty = true;
        }
        final cachedMsgs = runtime.chat.getMessages(convId);
        final existingMsgs = cachedMsgs.isNotEmpty
            ? cachedMsgs
            : await runtime.chat.loadMessages(convId);
        final existingMsgIds = existingMsgs.map((m) => m.id).toSet();
        for (final m in s.messages) {
          final targetId = 'inline:${s.sessionId}:${m.id}';
          if (existingMsgIds.contains(targetId)) continue;
          await runtime.chat.addMessageDirectly(
            convId,
            ChatMessage(
              id: targetId,
              role: m.role == 'user' ? 'user' : 'assistant',
              content: m.content,
              conversationId: convId,
              timestamp: DateTime.fromMillisecondsSinceEpoch(m.createdAtMs),
            ),
          );
          existingMsgIds.add(targetId);
        }
      }
      if (mapDirty) {
        await _persistSyncedConversationMap(runtime);
      }
    } catch (_) {
    } finally {
      _syncInFlight = false;
      if (_syncQueued && mounted) {
        _syncQueued = false;
        _scheduleSyncSessions();
      }
    }
  }

  void _handleFocusConversation() {
    final runtime = _runtime;
    final id = widget.focusConversationRequest?.value?.trim();
    if (runtime == null || id == null || id.isEmpty) return;
    if (runtime.chat.getConversation(id) != null) {
      runtime.chat.setCurrentConversation(id);
    }
  }

  String _resolveTaskTitle(KelivoEmbeddedRuntime runtime, String convId) {
    final conv = runtime.chat.getConversation(convId);
    final rawTitle = (conv?.title ?? '').trim();
    if (rawTitle.isNotEmpty &&
        rawTitle != '新对话' &&
        rawTitle.toLowerCase() != 'new chat') {
      return rawTitle;
    }
    final messages = runtime.chat.getMessages(convId);
    for (var i = messages.length - 1; i >= 0; i--) {
      final msg = messages[i];
      if (msg.role == 'user') {
        final text = msg.content.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isNotEmpty) {
          return text.length > 18 ? '${text.substring(0, 18)}…' : text;
        }
      }
    }
    return rawTitle.isNotEmpty ? rawTitle : '当前任务';
  }

  void _onChatChanged() {
    if (_runtime == null || !mounted) return;
    if (widget.onWorkingStateChanged == null && widget.onTaskCompleted == null) {
      return;
    }
    if (_chatScanTimer?.isActive == true) return;
    _chatScanTimer = Timer(const Duration(milliseconds: 250), () {
      _chatScanTimer = null;
      _scanStreamingConversations();
    });
  }

  void _scanStreamingConversations() {
    final runtime = _runtime;
    if (runtime == null || !mounted) return;
    if (widget.onWorkingStateChanged == null && widget.onTaskCompleted == null) {
      return;
    }

    final currentStreaming = <String, String>{};
    for (final conv in runtime.chat.getAllConversations()) {
      final messages = runtime.chat.getMessages(conv.id);
      if (messages.any((m) => m.isStreaming)) {
        currentStreaming[conv.id] = _resolveTaskTitle(runtime, conv.id);
      }
    }

    // 检查刚刚结束的流式任务
    if (_streamingConversations.isNotEmpty && widget.onTaskCompleted != null) {
      for (final entry in _streamingConversations.entries) {
        if (!currentStreaming.containsKey(entry.key)) {
          final messages = runtime.chat.getMessages(entry.key);
          final hasAssistantContent = messages.any(
            (m) =>
                m.role == 'assistant' &&
                !m.isStreaming &&
                m.content.trim().isNotEmpty,
          );
          if (hasAssistantContent) {
            final title = _resolveTaskTitle(runtime, entry.key);
            widget.onTaskCompleted?.call(entry.key, title);
          }
        }
      }
    }

    _streamingConversations
      ..clear()
      ..addAll(currentStreaming);

    final working = _streamingConversations.isNotEmpty;
    final activeTitle = working ? _streamingConversations.values.first : null;
    if (working) {
      _workingWatchdogTimer ??= Timer.periodic(
        const Duration(seconds: 2),
        (_) => _scanStreamingConversations(),
      );
    } else {
      _workingWatchdogTimer?.cancel();
      _workingWatchdogTimer = null;
    }
    if (working != _lastWorking || activeTitle != _lastWorkingTitle) {
      _lastWorking = working;
      _lastWorkingTitle = activeTitle;
      widget.onWorkingStateChanged?.call(working, activeTitle);
    }
  }

  Future<KelivoEmbeddedRuntime> _open() async {
    // 等待前一个实例完成关闭释放锁，避免重新打开时报错卡在空白页。
    await _pendingClose.catchError((_) {});
    final runtime = await (widget.openRuntime ?? KelivoEmbeddedRuntime.open)(
      widget.dataDirectory,
    );
    if (!mounted) {
      _pendingClose = _pendingClose
          .catchError((_) {})
          .then((_) => runtime.close());
      return runtime;
    }
    resetEmbeddedStartupFlags();
    _runtime = runtime;
    runtime.chat.addListener(_onChatChanged);
    _handleFocusConversation();
    _emitWorkspaceAssistants(runtime);
    _scheduleSyncSessions();
    if (!_notifiedReady) {
      _notifiedReady = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onReady?.call();
      });
    }
    return runtime;
  }

  void _retryOpen() {
    if (!mounted) return;
    setState(() {
      _notifiedReady = false;
      _opening = _open();
    });
  }

  @override
  void dispose() {
    _chatScanTimer?.cancel();
    _workingWatchdogTimer?.cancel();
    _workingWatchdogTimer = null;
    if (_lastWorking) {
      _lastWorking = false;
      _lastWorkingTitle = null;
      widget.onWorkingStateChanged?.call(false, null);
    }
    widget.focusConversationRequest?.removeListener(_handleFocusConversation);
    widget.syncedSessions?.removeListener(_scheduleSyncSessions);
    final runtime = _runtime;
    _runtime = null;
    if (runtime != null) {
      runtime.chat.removeListener(_onChatChanged);
      _pendingClose = _pendingClose
          .catchError((_) {})
          .then((_) => runtime.close());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<KelivoEmbeddedRuntime>(
    future: _opening,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        if (!_notifiedReady) {
          _notifiedReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onReady?.call();
          });
        }
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Turtle 工作区加载遇到异常，请重试',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.tonal(
                      onPressed: _retryOpen,
                      child: const Text('重新加载'),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: widget.onReturn,
                      child: Text(widget.returnLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }
      final runtime = snapshot.data;
      if (runtime == null) {
        if (widget.loadingBuilder != null) {
          return widget.loadingBuilder!(context);
        }
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return DefaultAssetBundle(
        bundle: KelivoEmbeddedAssetBundle(DefaultAssetBundle.of(context)),
        child: MyApp(
          databaseLease: runtime.lease,
          chatService: runtime.chat,
          mediaRunner: runtime.media,
          businessPreferences: runtime.preferences,
          appDataDirectory: runtime.directory,
          onReturnToHost: widget.onReturn,
          returnToHostLabel: widget.returnLabel,
          hostName: widget.hostName,
          hostAvatarBuilder: widget.hostAvatarBuilder,
          hostModel: widget.hostModel,
          hostSearchService: widget.hostSearchService,
          hostMcpServers: widget.hostMcpServers,
          onHostUriTap: widget.onHostUriTap,
          hostPromptRequest: widget.promptRequest,
          onHostPromptConsumed: widget.onPromptConsumed,
          assistantFooterActionsBuilder: widget.assistantFooterActionsBuilder,
          assistantAttachmentsBuilder: widget.assistantAttachmentsBuilder,
          emptyHomeTopBuilder: widget.emptyHomeTopBuilder,
          composerLeadingActionBuilder: widget.composerLeadingActionBuilder,
          composerBannerBuilder: widget.composerBannerBuilder,
          composerHintBuilder: widget.composerHintBuilder,
          shouldInterceptSend: widget.shouldInterceptSend,
          onInterceptSend: widget.onInterceptSend,
        ),
      );
    },
  );
}
