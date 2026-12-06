import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../auth/auth_session.dart';
import 'kelivo/chat_input_overlay_layout.dart';
import 'kelivo/sidebar_resize_handle.dart';
import 'workspace_chat.dart';
import 'workspace_message.dart';

/// Independent Kelivo-inspired workspace. Its data and model integration are
/// intentionally separate from the existing Nova conversations.
class AiWorkspacePage extends StatefulWidget {
  const AiWorkspacePage({super.key, required this.session, this.chatClient});

  final AuthSession session;
  final WorkspaceChatClient? chatClient;

  @override
  State<AiWorkspacePage> createState() => _AiWorkspacePageState();
}

class _AiWorkspacePageState extends State<AiWorkspacePage> {
  final _input = TextEditingController();
  final _search = TextEditingController();
  bool _sidebarOpen = true;
  int _sidebarTab = 0;
  double _sidebarWidth = 276;
  late final WorkspaceStore _store;
  late final WorkspaceChatClient _client;
  List<WorkspaceConversation> _conversations = [];
  WorkspaceConversation? _current;
  String _model = '';
  String _query = '';
  bool _sending = false;
  bool _stopped = false;
  bool _storageReady = false;

  @override
  void initState() {
    super.initState();
    _store = WorkspaceStore(widget.session);
    _client = widget.chatClient ?? WorkspaceChatClient(widget.session);
    _model = _client.defaultModel;
    _load();
  }

  Future<void> _load() async {
    try {
      final conversations = await _store.load();
      if (!mounted) return;
      setState(() {
        _conversations = conversations;
        _current = conversations.isEmpty ? null : conversations.first;
        _storageReady = true;
      });
    } catch (_) {
      if (mounted) _notice('本地会话读取失败，请检查存储空间');
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    try {
      await _store.save(_conversations);
    } catch (_) {
      if (mounted) _notice('会话保存失败，请检查存储空间');
    }
  }

  void _newConversation() {
    if (_sending) return;
    setState(() {
      _current = null;
      _input.clear();
    });
  }

  Future<void> _deleteConversation(WorkspaceConversation conversation) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除对话'),
        content: Text('确定删除“${conversation.title}”吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true || _sending) return;
    setState(() {
      _conversations.remove(conversation);
      if (identical(_current, conversation)) _current = null;
    });
    await _save();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    if (!_storageReady) {
      _notice('本地会话尚未就绪，请稍后重试');
      return;
    }
    final current =
        _current ??
        WorkspaceConversation(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          title: text.characters.length > 30
              ? '${text.characters.take(30)}…'
              : text,
          turns: [],
        );
    final user = WorkspaceTurn(role: 'user', text: text);
    final assistant = WorkspaceTurn(role: 'assistant', text: '');
    setState(() {
      if (_current == null) _conversations.insert(0, current);
      _current = current;
      current.turns.add(user);
      current.turns.add(assistant);
      _sending = true;
      _stopped = false;
      _input.clear();
    });
    await _save();
    try {
      final context = current.turns.where((t) => t != assistant).toList();
      await for (final delta in _client.send(model: _model, turns: context)) {
        if (!mounted || _stopped) break;
        setState(() => assistant.text += delta);
      }
      if (!_stopped && assistant.text.trim().isEmpty) {
        throw StateError('模型没有返回正文');
      }
    } catch (_) {
      if (mounted && !_stopped) _notice('模型请求失败，请检查模型配置或稍后重试');
    } finally {
      if (assistant.text.isEmpty) current.turns.remove(assistant);
      await _save();
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _chooseModel() async {
    final models = <String>{
      _model,
      ..._client.models,
    }.where((s) => s.isNotEmpty).toList();
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择模型'),
        children: [
          for (final model in models)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, model),
              child: Text(model),
            ),
        ],
      ),
    );
    if (mounted && picked != null) setState(() => _model = picked);
  }

  @override
  void dispose() {
    _client.cancel();
    _input.dispose();
    _search.dispose();
    super.dispose();
  }

  void _notConnected() => _notice('该功能尚未接入');

  Widget _rail(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 64,
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            CircleAvatar(
              radius: 18,
              backgroundColor: scheme.primary.withValues(alpha: .14),
              child: Icon(
                LucideIcons.userRound,
                color: scheme.primary,
                size: 20,
              ),
            ),
            const SizedBox(height: 16),
            IconButton(
              tooltip: '对话',
              onPressed: () {},
              icon: Icon(
                LucideIcons.messageCircle,
                color: scheme.primary,
                size: 21,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: '返回沙丘',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(LucideIcons.arrowLeft, size: 21),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _sidebar(BuildContext context, {required bool compact}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: TextField(
                key: const ValueKey('workspace-search'),
                controller: _search,
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: _sidebarTab == 0 ? '搜索助手' : '搜索话题',
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.onSurface.withValues(alpha: .045),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Container(
                height: 40,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: .045),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < 2; i++)
                      Expanded(
                        child: Material(
                          color: _sidebarTab == i
                              ? scheme.primary.withValues(alpha: .12)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => setState(() => _sidebarTab = i),
                            child: Center(
                              child: Text(
                                i == 0 ? '助手' : '话题',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: _sidebarTab == i
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_sidebarTab == 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Material(
                  color: Colors.transparent,
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tileColor: scheme.primary.withValues(alpha: .08),
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: scheme.primary.withValues(alpha: .12),
                      child: Icon(
                        LucideIcons.bot,
                        size: 19,
                        color: scheme.primary,
                      ),
                    ),
                    title: const Text('AI 助手', style: TextStyle(fontSize: 14)),
                    subtitle: const Text('新对话', style: TextStyle(fontSize: 12)),
                  ),
                ),
              )
            else
              Expanded(
                child: _conversations.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 18,
                        ),
                        child: Text(
                          '暂无对话',
                          style: TextStyle(fontSize: 13, color: Colors.grey),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          for (final conversation in _conversations.where(
                            (c) => c.title.toLowerCase().contains(_query),
                          ))
                            Material(
                              color: Colors.transparent,
                              child: ListTile(
                                dense: true,
                                selected: identical(conversation, _current),
                                leading: const Icon(
                                  LucideIcons.messageCircle,
                                  size: 17,
                                ),
                                trailing: IconButton(
                                  tooltip: '删除对话',
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 17,
                                  ),
                                  onPressed: _sending
                                      ? null
                                      : () => _deleteConversation(conversation),
                                ),
                                title: Text(
                                  conversation.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: _sending
                                    ? null
                                    : () {
                                        setState(() => _current = conversation);
                                        if (compact) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                              ),
                            ),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _composer(BuildContext context, bool compact) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 30,
        0,
        compact ? 16 : 30,
        compact ? 12 : 24,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('workspace-input'),
                controller: _input,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: '给 AI 发送消息',
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.fromLTRB(18, 16, 18, 4),
                ),
                onSubmitted: (_) => _send(),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: '选择模型',
                              onPressed: _sending ? null : _chooseModel,
                              icon: const Icon(LucideIcons.bot, size: 20),
                            ),
                            IconButton(
                              tooltip: '联网搜索（尚未接入）',
                              onPressed: _notConnected,
                              icon: const Icon(LucideIcons.earth, size: 20),
                            ),
                            IconButton(
                              tooltip: '深度思考（尚未接入）',
                              onPressed: _notConnected,
                              icon: const Icon(LucideIcons.brain, size: 20),
                            ),
                            IconButton(
                              tooltip: '工具与技能（尚未接入）',
                              onPressed: _notConnected,
                              icon: const Icon(LucideIcons.toolbox, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '添加附件（尚未接入）',
                      onPressed: _notConnected,
                      icon: const Icon(LucideIcons.plus, size: 22),
                    ),
                    IconButton.filled(
                      tooltip: _sending ? '停止生成' : '发送',
                      onPressed: _sending
                          ? () {
                              _stopped = true;
                              _client.cancel();
                            }
                          : _send,
                      icon: Icon(
                        _sending ? LucideIcons.square : LucideIcons.arrowUp,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chat(BuildContext context, bool compact) {
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: Row(
            children: [
              const SizedBox(width: 8),
              if (compact)
                Builder(
                  builder: (inner) => IconButton(
                    tooltip: '打开会话列表',
                    onPressed: () => Scaffold.of(inner).openDrawer(),
                    icon: SvgPicture.asset(
                      'assets/kelivo/list.svg',
                      width: 14,
                      height: 14,
                      colorFilter: ColorFilter.mode(
                        Theme.of(context).colorScheme.onSurface,
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: _sidebarOpen ? '收起会话列表' : '展开会话列表',
                  onPressed: () => setState(() => _sidebarOpen = !_sidebarOpen),
                  icon: SvgPicture.asset(
                    'assets/kelivo/list.svg',
                    width: 14,
                    height: 14,
                    colorFilter: ColorFilter.mode(
                      Theme.of(context).colorScheme.onSurface,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  _current?.title ?? '新对话',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '新建对话',
                onPressed: _sending ? null : _newConversation,
                icon: const Icon(LucideIcons.messageCirclePlus, size: 21),
              ),
              if (compact)
                IconButton(
                  tooltip: '返回沙丘',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(LucideIcons.arrowLeft, size: 21),
                ),
              const SizedBox(width: 8),
            ],
          ),
        ),
        Expanded(
          child: ChatInputOverlayLayout(
            topInset: 0,
            content: _current == null || _current!.turns.isEmpty
                ? Center(
                    child: Text(
                      '有什么可以帮你？',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 22,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 180),
                    itemCount: _current!.turns.length,
                    itemBuilder: (context, index) {
                      final turn = _current!.turns[index];
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: WorkspaceMessage(
                            isUser: turn.role == 'user',
                            text: turn.text,
                            author: _model.isEmpty ? 'AI 助手' : _model,
                            progress:
                                _sending &&
                                    turn.role == 'assistant' &&
                                    turn.text.isEmpty
                                ? '正在生成…'
                                : null,
                            isStreaming:
                                _sending &&
                                identical(turn, _current!.turns.last),
                          ),
                        ),
                      );
                    },
                  ),
            bottomOverlay: _composer(context, compact),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff5265a0),
      brightness: brightness,
      surface: brightness == Brightness.light
          ? const Color(0xfff6f6f7)
          : const Color(0xff17171b),
    );
    return Theme(
      data: Theme.of(
        context,
      ).copyWith(colorScheme: scheme, scaffoldBackgroundColor: scheme.surface),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 720;
          return Scaffold(
            drawer: compact
                ? Drawer(width: 276, child: _sidebar(context, compact: true))
                : null,
            body: SafeArea(
              child: Row(
                children: [
                  if (!compact) _rail(context),
                  if (!compact && _sidebarOpen) ...[
                    SizedBox(
                      width: _sidebarWidth,
                      child: _sidebar(context, compact: false),
                    ),
                    SidebarResizeHandle(
                      visible: true,
                      hitWidth: 6,
                      onDrag: (dx) => setState(() {
                        _sidebarWidth = (_sidebarWidth + dx).clamp(220, 400);
                      }),
                    ),
                  ],
                  Expanded(child: _chat(context, compact)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
