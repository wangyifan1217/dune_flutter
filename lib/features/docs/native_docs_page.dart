import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_home_pane.dart';
import 'native_office_editor_page.dart';
import 'office_doc_chat_share.dart';
import 'office_docs_service.dart';
import 'office_collaboration.dart';

/// 沙丘云文档中心（在线表格 Excel / 在线文档 Word / 在线演示 PPT）。
///
/// - 顶部支持一键新建空白 Excel / Word / PPT 并直接在 App 内打开协同编辑；
/// - 列表展示当前用户有权限访问的所有在线 Office 文档（存放在企业微盘中）；
/// - 从工作台打开：支持点开编辑、一键转发到任意 IM 会话；
/// - 从 IM 聊天 `+` 号打开（传 `onSendToChat`）：支持选中或新建后一键发到当前会话。
class NativeDocsPage extends StatefulWidget {
  const NativeDocsPage({
    super.key,
    required this.session,
    this.navigation,
    this.onBack,
    this.onChromeChanged,
    this.onSendToChat,
    this.targetConversationId,
    this.sendToChatLabel = '发到当前会话',
  });

  final AuthSession session;
  final DunesNavigationController? navigation;
  final VoidCallback? onBack;
  final ValueChanged<TaskShellChrome>? onChromeChanged;
  final Future<void> Function(OfficeDocChatShare share)? onSendToChat;
  final String sendToChatLabel;
  final int? targetConversationId;

  @override
  State<NativeDocsPage> createState() => _NativeDocsPageState();
}

class _NativeDocsPageState extends State<NativeDocsPage> {
  late final OfficeDocsService _service = OfficeDocsService(widget.session);
  late final ConversationService _chatService = ConversationService(
    session: widget.session,
  );
  final TextEditingController _searchController = TextEditingController();

  List<OfficeDocItem> _items = const [];
  String? _error;
  bool _loading = true;
  bool _creating = false;
  OfficeView _view = OfficeView.all;
  bool _sharing = false;
  int _loadId = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.navigation
      ?..backInterceptor = _exitToApp
      ..canBackInterceptor = () => widget.onBack != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _publishChrome();
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    if (widget.navigation?.backInterceptor == _exitToApp) {
      widget.navigation
        ?..backInterceptor = null
        ..canBackInterceptor = null;
    }
    widget.onChromeChanged?.call(const TaskShellChrome());
    _service.close();
    super.dispose();
  }

  bool _exitToApp() {
    if (widget.onBack != null) {
      widget.onBack!();
      return true;
    }
    Navigator.of(context).maybePop();
    return true;
  }

  void _publishChrome() {
    if (!mounted) return;
    widget.onChromeChanged?.call(
      TaskShellChrome(
        onBack: _exitToApp,
        trailing: IconButton(
          tooltip: '刷新',
          onPressed: _loading ? null : () => unawaited(_load()),
          icon: const Icon(Icons.refresh_rounded, size: 20),
          color: DunesColors.resolve(context, DunesColors.text2),
        ),
      ),
    );
  }

  Future<void> _load() async {
    final loadId = ++_loadId;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final list = await _service.listOfficeItems(
        query: _searchController.text.trim(),
      );
      if (!mounted || loadId != _loadId) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || loadId != _loadId) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(error, fallback: '无法加载在线文档列表');
      });
    } finally {
      if (mounted) _publishChrome();
    }
  }

  Future<void> _createNew(String kind, String label) async {
    if (_creating) return;
    final nameController = TextEditingController();
    final confirmedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('新建$label'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: '输入名称（留空自动命名）',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameController.text),
            child: const Text('创建并打开'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (confirmedName == null || !mounted) return;

    setState(() => _creating = true);
    try {
      final created = await _service.createBlankOfficeFile(
        kind: kind,
        name: confirmedName.trim(),
      );
      if (!mounted) return;
      unawaited(_load());
      await _openEditor(created);
    } catch (error) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(error, fallback: '创建失败，请稍后重试'),
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _openEditor(OfficeDocItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (routeCtx) => NativeOfficeEditorPage(
          session: widget.session,
          itemId: item.id,
          fileName: item.name,
          mimeType: item.mimeType,
          sizeBytes: item.sizeBytes,
          onBack: () => Navigator.of(routeCtx).pop(),
          onSendToChat: widget.onSendToChat,
          targetConversationId: widget.targetConversationId,
          sendToChatLabel: widget.sendToChatLabel,
        ),
      ),
    );
    if (mounted) {
      unawaited(_load());
    }
  }

  Future<void> _shareItem(OfficeDocItem item) async {
    if (_sharing) return;
    _sharing = true;
    try {
      await _sendItem(item);
    } finally {
      _sharing = false;
    }
  }

  Future<void> _sendItem(OfficeDocItem item) async {
    final share = OfficeDocChatShare.fromItem(item);
    final sendToChat = widget.onSendToChat;
    if (sendToChat != null) {
      try {
        final target = widget.targetConversationId;
        if (target == null ||
            !await sendOfficeCard(
              context,
              _service,
              share.itemId,
              target,
              () => sendToChat(share),
            ))
          return;
        if (!mounted) return;
        _exitToApp();
      } catch (error) {
        if (!mounted) return;
        showDunesToast(
          context,
          friendlyErrorText(error, fallback: '发送失败，请稍后重试'),
          kind: DunesToastKind.error,
        );
      }
      return;
    }

    try {
      final conversationId = await showConversationPickerSheet(
        context: context,
        service: _chatService,
        title: '转发在线文档至',
      );
      if (conversationId == null || conversationId <= 0 || !mounted) return;
      if (!await sendOfficeCard(
        context,
        _service,
        share.itemId,
        conversationId,
        () async {
          await _chatService.sendText(
            conversationId,
            share.bodyText,
            payload: share.toMessagePayload(),
          );
        },
      ))
        return;
      if (!mounted) return;
      showDunesToast(context, '已转发到会话');
    } catch (error) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(error, fallback: '转发失败，请稍后重试'),
        kind: DunesToastKind.error,
      );
    }
  }

  String _formatUpdatedAt(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final mm = local.month.toString().padLeft(2, '0');
    final dd = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$mm-$dd $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(52 + topInset),
        child: _buildTopBar(),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              _buildCreateStrip(),
              _buildSearchBar(),
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final tab in OfficeView.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tab.title),
                          showCheckmark: false,
                          selected: tab == _view,
                          onSelected: (_) => setState(() => _view = tab),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(child: _buildListBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final accent = DunesColors.resolve(context, DunesColors.accentDeep);
    return Material(
      color: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: DunesColors.resolve(
                  context,
                  DunesColors.borderSoft,
                  role: DunesColorRole.border,
                ),
              ),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: _exitToApp,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.arrow_back_ios_new, size: 16),
                label: Text(
                  '返回',
                  style: DunesTypography.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: accent,
                    context: context,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  widget.onSendToChat != null ? '选择或新建在线文档' : '云文档',
                  textAlign: TextAlign.center,
                  style: DunesTypography.sans(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ),
              IconButton(
                tooltip: '刷新',
                onPressed: _loading ? null : () => unawaited(_load()),
                icon: const Icon(Icons.refresh_rounded, size: 21),
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCreateStrip() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: _CreateOfficeButton(
              icon: Icons.table_chart_outlined,
              label: '新建表格',
              subtitle: 'Excel (.xlsx)',
              color: const Color(0xFF16A34A),
              busy: _creating,
              onTap: () => unawaited(_createNew('xlsx', '在线表格')),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _CreateOfficeButton(
              icon: Icons.description_outlined,
              label: '新建文档',
              subtitle: 'Word (.docx)',
              color: const Color(0xFF2563EB),
              busy: _creating,
              onTap: () => unawaited(_createNew('docx', '在线文档')),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _CreateOfficeButton(
              icon: Icons.slideshow_outlined,
              label: '新建演示',
              subtitle: 'PPT (.pptx)',
              color: const Color(0xFFEA580C),
              busy: _creating,
              onTap: () => unawaited(_createNew('pptx', '在线演示')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: TextField(
        controller: _searchController,
        onChanged: (_) {
          _debounce?.cancel();
          setState(() {});
          _debounce = Timer(const Duration(milliseconds: 300), _load);
        },
        onSubmitted: (_) {
          _debounce?.cancel();
          unawaited(_load());
        },
        decoration: InputDecoration(
          hintText: '搜索表格、文档、演示名称...',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 18),
                  onPressed: () {
                    _debounce?.cancel();
                    _searchController.clear();
                    unawaited(_load());
                  },
                )
              : null,
          filled: true,
          fillColor: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _manage(OfficeDocItem item, String action) async {
    try {
      switch (action) {
        case 'favorite':
          await _service.manage(item.id, 'favorite', {
            'favorite': !item.favorite,
          });
        case 'people':
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => OfficePeople(service: _service, id: item.id),
            ),
          );
        case 'versions':
          await showOfficeVersions(context, _service, item);
      }
      if (mounted) await _load();
    } catch (e) {
      if (mounted)
        showDunesToast(
          context,
          e.toString().replaceFirst('Exception: ', ''),
          kind: DunesToastKind.error,
        );
    }
  }

  Widget _buildListBody() {
    final items = _view.apply(_items, widget.session.userId);
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: DunesTypography.sans(
                  fontSize: 14,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => unawaited(_load()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.table_chart_outlined,
                size: 42,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
              const SizedBox(height: 10),
              Text(
                _searchController.text.trim().isNotEmpty
                    ? '未找到匹配的文档'
                    : _view == OfficeView.all
                    ? '暂无在线文档，点击上方按钮即可新建'
                    : '这里还没有文档',
                textAlign: TextAlign.center,
                style: DunesTypography.sans(
                  fontSize: 14,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = items[index];
          final accent = officeAccentColor(item.name);
          final updated = _formatUpdatedAt(item.updatedAt);
          final meta = [
            if (item.favorite) '★',
            item.canEdit ? '可编辑' : '仅查看',
            'V${item.version}',
            if (item.sizeLabel.isNotEmpty) item.sizeLabel,
            if (updated.isNotEmpty) '更新于 $updated',
          ].join(' · ');

          return Material(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => unawaited(_openEditor(item)),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: border),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        officeCategoryIcon(item.name),
                        color: accent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 12,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text2,
                              ),
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PopupMenuButton<String>(
                      tooltip: '文档管理',
                      onSelected: (value) => _manage(item, value),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'favorite',
                          child: Text(item.favorite ? '取消收藏' : '收藏'),
                        ),
                        if (item.canManage) ...[
                          const PopupMenuItem(
                            value: 'people',
                            child: Text('管理协作者'),
                          ),
                          const PopupMenuItem(
                            value: 'versions',
                            child: Text('历史版本'),
                          ),
                        ],
                      ],
                    ),
                    if (widget.onSendToChat != null)
                      TextButton(
                        onPressed: () => unawaited(_shareItem(item)),
                        style: TextButton.styleFrom(
                          backgroundColor: accent.withValues(alpha: 0.10),
                          foregroundColor: accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 32),
                        ),
                        child: Text(
                          '发送',
                          style: DunesTypography.sans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: accent,
                            context: context,
                          ),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: '转发到会话',
                        onPressed: () => unawaited(_shareItem(item)),
                        icon: const Icon(Icons.share_outlined, size: 19),
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CreateOfficeButton extends StatelessWidget {
  const _CreateOfficeButton({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: busy ? null : onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: DunesTypography.sans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
