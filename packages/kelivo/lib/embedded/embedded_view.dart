import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../main.dart' show MyApp, resetEmbeddedStartupFlags;
import '../core/providers/settings_provider.dart' show ProviderConfig;
import 'embedded_navigation_scope.dart' show EmbeddedPromptPayload;
import 'embedded_runtime.dart';
import 'embedded_asset_bundle.dart';
import 'host_inmemory_mcp.dart';

export 'embedded_navigation_scope.dart' show EmbeddedPromptPayload;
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
    this.hostMcpServers = const [],
    this.loadingBuilder,
    this.onReady,
    this.onWorkingStateChanged,
    this.onTaskCompleted,
    this.focusConversationRequest,
    this.onHostUriTap,
    this.promptRequest,
    this.assistantFooterActionsBuilder,
  });

  final Directory dataDirectory;
  final VoidCallback onReturn;
  final String returnLabel;
  final String? hostName;
  final Widget Function(BuildContext context, double size)? hostAvatarBuilder;
  final ProviderConfig Function()? hostModel;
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

  /// 宿主注入到每条 AI 回答底部的快捷微按钮（如回填沙丘、存知识库、存微盘）。
  final List<Widget> Function(BuildContext context, String messageText)?
  assistantFooterActionsBuilder;

  @visibleForTesting
  final Future<KelivoEmbeddedRuntime> Function(Directory)? openRuntime;

  @override
  State<KelivoEmbeddedView> createState() => _KelivoEmbeddedViewState();
}

class _KelivoEmbeddedViewState extends State<KelivoEmbeddedView> {
  late final Future<KelivoEmbeddedRuntime> _opening;
  KelivoEmbeddedRuntime? _runtime;
  bool _notifiedReady = false;
  final Map<String, String> _streamingConversations = <String, String>{};
  bool _lastWorking = false;
  String? _lastWorkingTitle;
  Timer? _chatScanTimer;

  @override
  void initState() {
    super.initState();
    widget.focusConversationRequest?.addListener(_handleFocusConversation);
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
    if (working != _lastWorking || activeTitle != _lastWorkingTitle) {
      _lastWorking = working;
      _lastWorkingTitle = activeTitle;
      widget.onWorkingStateChanged?.call(working, activeTitle);
    }
  }

  Future<KelivoEmbeddedRuntime> _open() async {
    final runtime = await (widget.openRuntime ?? KelivoEmbeddedRuntime.open)(
      widget.dataDirectory,
    );
    if (!mounted) {
      await runtime.close();
      return runtime;
    }
    resetEmbeddedStartupFlags();
    _runtime = runtime;
    runtime.chat.addListener(_onChatChanged);
    _handleFocusConversation();
    if (!_notifiedReady) {
      _notifiedReady = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onReady?.call();
      });
    }
    return runtime;
  }

  @override
  void dispose() {
    _chatScanTimer?.cancel();
    widget.focusConversationRequest?.removeListener(_handleFocusConversation);
    final runtime = _runtime;
    if (runtime != null) {
      runtime.chat.removeListener(_onChatChanged);
      unawaited(runtime.close());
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
            child: TextButton(
              onPressed: widget.onReturn,
              child: Text(widget.returnLabel),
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
          hostMcpServers: widget.hostMcpServers,
          onHostUriTap: widget.onHostUriTap,
          hostPromptRequest: widget.promptRequest,
          assistantFooterActionsBuilder: widget.assistantFooterActionsBuilder,
        ),
      );
    },
  );
}
