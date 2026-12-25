import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_text_selection_toolbar.dart';
import '../auth/auth_session.dart';
import '../conversation/conversation_models.dart';
import '../conversation/conversation_service.dart';
import '../conversation/inbox_widgets.dart';
import '../shell/dunes_toast.dart';
import '../tasks/task_chat_share.dart';
import '../tasks/task_chat_share_card.dart';
import '../xflow/approval_chat_share.dart';
import 'chat_file_preview_page.dart';
import 'chat_media_widgets.dart';
import 'chat_pdf_preview.dart';
import 'chat_video_widgets.dart';
import 'chat_widgets.dart';
import 'file_download.dart' as file_dl;
import 'im_ui_kit.dart';

/// 企微式「我的收藏」：文本 / 图片预览 / 文件打开 + 来源人/群 + 收藏日期。
class NativeFavoritesPage extends StatefulWidget {
  const NativeFavoritesPage({
    super.key,
    required this.session,
    required this.onBack,
    this.onOpenApprovalShare,
    this.onOpenTaskShare,
  });

  final AuthSession session;
  final VoidCallback onBack;
  final ValueChanged<ApprovalChatShare>? onOpenApprovalShare;
  final ValueChanged<TaskChatShare>? onOpenTaskShare;

  @override
  State<NativeFavoritesPage> createState() => _NativeFavoritesPageState();
}

class _NativeFavoritesPageState extends State<NativeFavoritesPage> {
  late final ConversationService _service;
  final _scroll = ScrollController();
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  String _query = '';
  List<NativeMessageFavorite> _items = const <NativeMessageFavorite>[];
  final Map<int, double> _downloadingProgress = <int, double>{};

  @override
  void initState() {
    super.initState();
    _service = ConversationService(session: widget.session);
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scroll.dispose();
    _service.close();
    super.dispose();
  }

  void _onScroll() {
    if (!_hasMore || _loadingMore || _loading) return;
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 240) {
      _load(reset: false);
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 280), () {
      final next = value.trim();
      if (next == _query) return;
      setState(() => _query = next);
      _load(reset: true);
    });
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    showDunesToast(
      context,
      message,
      kind: error ? DunesToastKind.error : DunesToastKind.normal,
    );
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      if (_loadingMore || !_hasMore || _items.isEmpty) return;
      setState(() => _loadingMore = true);
    }
    try {
      final page = await _service.fetchFavorites(
        beforeId: reset ? null : _items.last.id,
        query: _query,
      );
      if (!mounted) return;
      setState(() {
        _items = reset
            ? page.items
            : <NativeMessageFavorite>[..._items, ...page.items];
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) _error = friendlyErrorText(e);
      });
      if (!reset) {
        _toast('加载失败：${friendlyErrorText(e)}', error: true);
      }
    }
  }

  Future<void> _remove(NativeMessageFavorite item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消收藏'),
        content: const Text('确定从收藏中移除这条消息？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _service.deleteFavorite(item.id);
      if (!mounted) return;
      setState(() {
        _items = _items.where((e) => e.id != item.id).toList(growable: false);
      });
      _toast('已取消收藏');
    } catch (e) {
      _toast('取消失败：${friendlyErrorText(e)}', error: true);
    }
  }

  Future<void> _openImage(NativeMessageFavorite item) async {
    final payload = item.payload;
    if (payload == null) {
      _toast('图片地址为空', error: true);
      return;
    }
    try {
      await showChatImagePreview(
        context,
        service: _service,
        payload: payload,
        fileName: ConversationService.mediaFileName(
          payload,
          fallback: 'image.jpg',
        ),
        conversationId: item.conversationId,
      );
    } catch (e) {
      _toast('预览失败：${friendlyErrorText(e)}', error: true);
    }
  }

  Future<void> _openVideo(NativeMessageFavorite item) async {
    try {
      await showChatVideoPlayer(
        context,
        service: _service,
        payload: item.payload,
      );
    } catch (e) {
      _toast('播放失败：${friendlyErrorText(e)}', error: true);
    }
  }

  Future<void> _openFile(NativeMessageFavorite item) async {
    final payload = item.payload;
    if (payload == null) {
      _toast('附件地址为空', error: true);
      return;
    }
    final fileName = ConversationService.mediaFileName(
      payload,
      fallback: item.bodyText.isEmpty
          ? '文件'
          : item.bodyText.replaceAll(RegExp(r'^\[[^\]]+\]\s*'), ''),
    );

    if (chatPayloadIsPdf(payload, fileName)) {
      await showChatPdfPreview(
        context: context,
        service: _service,
        payload: payload,
        fileName: fileName,
        saveToDriveSession: widget.session,
      );
      return;
    }

    if (isDesktopCommOnly) {
      await _openFileOnDesktop(item.id, payload, fileName, item.conversationId);
      return;
    }

    if (!mounted) return;
    await showChatFilePreview(
      context: context,
      service: _service,
      payload: payload,
      fileName: fileName,
      conversationId: item.conversationId,
      saveToKbSession: widget.session,
      saveToDriveSession: widget.session,
    );
  }

  Future<void> _openFileOnDesktop(
    int favoriteId,
    Map<String, dynamic> payload,
    String fileName,
    int conversationId,
  ) async {
    if (_downloadingProgress.containsKey(favoriteId)) {
      _toast('正在下载，请稍候…');
      return;
    }
    final cacheKey = () {
      final objectKey = (payload['objectKey'] ?? '').toString().trim();
      if (objectKey.isNotEmpty) return objectKey;
      return ConversationService.mediaDirectUrl(payload);
    }();

    if (!kIsWeb && (cacheKey.isNotEmpty || conversationId > 0)) {
      final cached = await file_dl.findCachedChatFile(
        cacheKey,
        fileName,
        conversationId: conversationId,
      );
      if (cached != null && cached.isNotEmpty) {
        try {
          await file_dl.openLocalFile(cached);
          return;
        } catch (_) {}
      }
    }

    setState(() => _downloadingProgress[favoriteId] = 0);
    try {
      final path = await file_dl.downloadChatAttachment(
        _service,
        payload,
        fileName,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _downloadingProgress[favoriteId] = p.clamp(0.0, 1.0));
        },
        cacheKey: cacheKey.isEmpty ? null : cacheKey,
        conversationId: conversationId,
      );
      if (path != null && path.isNotEmpty) {
        try {
          await file_dl.openLocalFile(path);
        } catch (_) {
          if (!mounted) return;
          _toast('已下载到本地，请在文件夹中打开');
          try {
            await file_dl.revealLocalFile(path);
          } catch (_) {}
        }
      } else {
        _toast('下载完成');
      }
    } catch (e) {
      _toast('打开失败：${friendlyErrorText(e)}', error: true);
    } finally {
      if (mounted) {
        setState(() => _downloadingProgress.remove(favoriteId));
      }
    }
  }

  String _copyableText(NativeMessageFavorite item) {
    final body = item.bodyText.trim();
    if (body.isNotEmpty) return body;
    return ConversationService.mediaFileName(item.payload, fallback: '').trim();
  }

  Future<void> _copy(NativeMessageFavorite item) async {
    final text = _copyableText(item);
    if (text.isEmpty) {
      _toast('该消息无可复制文本');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast('已复制');
  }

  void _openApproval(NativeMessageFavorite item) {
    final share = ApprovalChatShare.fromPayload(item.payload);
    if (share == null) {
      _toast('审批/提案信息不完整', error: true);
      return;
    }
    final open = widget.onOpenApprovalShare;
    if (open == null) {
      _toast('当前页面暂不支持打开该单据', error: true);
      return;
    }
    open(
      item.conversationId > 0 && item.messageId > 0
          ? share.withChatAnchor(
              conversationId: item.conversationId,
              messageId: item.messageId,
            )
          : share,
    );
  }

  void _openTask(NativeMessageFavorite item) {
    final share = TaskChatShare.fromPayload(item.payload);
    if (share == null) {
      _toast('任务信息不完整', error: true);
      return;
    }
    final open = widget.onOpenTaskShare;
    if (open == null) {
      _toast('当前页面暂不支持打开该任务', error: true);
      return;
    }
    open(share);
  }

  Future<void> _openForward(NativeMessageFavorite item) async {
    final raw = item.payload?['forward'];
    if (raw is! Map) {
      _toast('聊天记录内容为空', error: true);
      return;
    }
    final rawItems = raw['items'];
    final items = rawItems is List
        ? rawItems.whereType<Map>().toList(growable: false)
        : const <Map>[];
    final title = (raw['title'] ?? '聊天记录').toString().trim();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) {
        final bg = DunesColors.resolve(
          ctx,
          Colors.white,
          role: DunesColorRole.surface,
        );
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title.isEmpty ? '聊天记录' : title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          context: ctx,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: items.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('暂无记录'),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(14),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 16),
                        itemBuilder: (_, idx) {
                          final entry = items[idx];
                          final sender =
                              (entry['senderName'] ?? '').toString().trim();
                          final timeLabel =
                              (entry['timeLabel'] ?? '').toString().trim();
                          final text = (entry['text'] ??
                                  entry['bodyText'] ??
                                  entry['previewText'] ??
                                  '')
                              .toString()
                              .trim();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    sender.isEmpty ? '成员' : sender,
                                    style: DunesTypography.sans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: DunesColors.resolve(
                                        ctx,
                                        DunesColors.text2,
                                      ),
                                      context: ctx,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (timeLabel.isNotEmpty)
                                    Text(
                                      timeLabel,
                                      style: DunesTypography.sans(
                                        fontSize: 11.5,
                                        color: DunesColors.resolve(
                                          ctx,
                                          DunesColors.text3,
                                        ),
                                        context: ctx,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                text.isEmpty ? '[消息]' : text,
                                style: DunesTypography.sans(
                                  fontSize: 14,
                                  height: 1.45,
                                  context: ctx,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _onCardAction(NativeMessageFavorite item, String action) {
    final kind = _favoriteContentKind(item);
    switch (action) {
      case 'open':
        if (kind == 'IMAGE') unawaited(_openImage(item));
        if (kind == 'VIDEO') unawaited(_openVideo(item));
        if (kind == 'FILE') unawaited(_openFile(item));
        if (kind == 'APPROVAL') _openApproval(item);
        if (kind == 'TASK') _openTask(item);
        if (kind == 'FORWARD') unawaited(_openForward(item));
      case 'copy':
        unawaited(_copy(item));
      case 'remove':
        unawaited(_remove(item));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ImVisualTokens.groupedBackground(context),
      body: SafeArea(
        child: Column(
          children: [
            ChatConvHeader(
              title: '我的收藏',
              subtitle: _query.isEmpty
                  ? (_items.isEmpty ? '收藏的消息' : '下滑可加载更多')
                  : (_items.isEmpty ? '无匹配结果' : '搜索结果'),
              onBack: widget.onBack,
            ),
            ChatInboxSearchBar(
              controller: _searchController,
              onChanged: _onSearchChanged,
            ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _items.isEmpty) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: ImVisualTokens.accent(context),
        ),
      );
    }
    if (_error != null && _items.isEmpty) {
      return ImEmptyState(
        icon: Icons.error_outline_rounded,
        title: _error!,
        action: OutlinedButton(
          onPressed: () => _load(reset: true),
          child: const Text('重试'),
        ),
      );
    }
    if (_items.isEmpty) {
      return ImEmptyState(
        icon: Icons.bookmark_border_rounded,
        title: _query.isEmpty ? '暂无收藏' : '未找到相关收藏',
        subtitle: _query.isEmpty ? '在聊天中长按消息即可收藏' : '试试其他关键词',
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        itemCount: _items.length + (_loadingMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index >= _items.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final item = _items[index];
          final kind = _favoriteContentKind(item);
          return _FavoriteCard(
            item: item,
            kind: kind,
            service: _service,
            canCopy: _copyableText(item).isNotEmpty,
            downloadProgress: _downloadingProgress[item.id],
            onAction: (action) => _onCardAction(item, action),
            onOpenImage: () => unawaited(_openImage(item)),
            onOpenVideo: () => unawaited(_openVideo(item)),
            onOpenFile: () => unawaited(_openFile(item)),
            onOpenApproval: () => _openApproval(item),
            onOpenTask: () => _openTask(item),
            onOpenForward: () => unawaited(_openForward(item)),
          );
        },
      ),
    );
  }
}

/// 收藏列表只展示日期，不带时分秒。
String _favoriteDateLabel(DateTime? at) {
  if (at == null) return '';
  final local = at.isUtc ? at.toLocal() : at;
  final now = DateTime.now();
  if (local.year == now.year) {
    return '${local.month}月${local.day}日';
  }
  return '${local.year}年${local.month}月${local.day}日';
}

/// 收藏内容类型：FILE 优先于「文件名像图片」的误判。
String _favoriteContentKind(NativeMessageFavorite item) {
  final kind = item.kind.trim().toUpperCase();
  final body = item.bodyText.trim();
  final bodyLower = body.toLowerCase();

  if (ApprovalChatShare.fromPayload(item.payload) != null) return 'APPROVAL';
  if (TaskChatShare.fromPayload(item.payload) != null) return 'TASK';
  if (item.payload?['forward'] is Map) return 'FORWARD';

  if (kind == 'FILE' || bodyLower.startsWith('[文件]')) return 'FILE';
  if (kind == 'VIDEO' || bodyLower.startsWith('[视频]')) return 'VIDEO';
  if (kind == 'AUDIO' || kind == 'VOICE' || bodyLower.startsWith('[语音]')) {
    return 'AUDIO';
  }
  if (kind == 'IMAGE' ||
      bodyLower.startsWith('[图片]') ||
      bodyLower.startsWith('[相册]') ||
      bodyLower.startsWith('[拍照]') ||
      bodyLower.startsWith('[gif]')) {
    return 'IMAGE';
  }

  // kind 缺失时才按 payload 推断；有明确 FILE 时绝不能落到 IMAGE。
  if (kind.isEmpty || kind == 'TEXT') {
    final mime = (item.payload?['mimeType'] ?? '').toString().toLowerCase();
    final name = ConversationService.mediaFileName(
      item.payload,
      fallback: body.replaceAll(RegExp(r'^\[[^\]]+\]\s*'), ''),
    ).toLowerCase();
    if (mime.startsWith('video/') ||
        name.endsWith('.mp4') ||
        name.endsWith('.mov') ||
        name.endsWith('.webm')) {
      return 'VIDEO';
    }
    if (mime.startsWith('audio/') ||
        name.endsWith('.m4a') ||
        name.endsWith('.aac') ||
        name.endsWith('.mp3')) {
      return 'AUDIO';
    }
    if (mime.startsWith('image/') ||
        name.endsWith('.png') ||
        name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.gif') ||
        name.endsWith('.webp') ||
        name.endsWith('.bmp') ||
        name.endsWith('.heic') ||
        name.endsWith('.heif')) {
      return 'IMAGE';
    }
    if (item.payload != null &&
        (ConversationService.hasAuthMedia(item.payload) ||
            ConversationService.mediaDirectUrl(item.payload).isNotEmpty ||
            ConversationService.mediaFileName(item.payload).isNotEmpty)) {
      return 'FILE';
    }
  }
  return kind.isEmpty ? 'TEXT' : kind;
}

class _FavoriteCard extends StatelessWidget {
  const _FavoriteCard({
    required this.item,
    required this.kind,
    required this.service,
    required this.canCopy,
    this.downloadProgress,
    required this.onAction,
    required this.onOpenImage,
    required this.onOpenVideo,
    required this.onOpenFile,
    required this.onOpenApproval,
    required this.onOpenTask,
    required this.onOpenForward,
  });

  final NativeMessageFavorite item;
  final String kind;
  final ConversationService service;
  final bool canCopy;
  final double? downloadProgress;
  final ValueChanged<String> onAction;
  final VoidCallback onOpenImage;
  final VoidCallback onOpenVideo;
  final VoidCallback onOpenFile;
  final VoidCallback onOpenApproval;
  final VoidCallback onOpenTask;
  final VoidCallback onOpenForward;

  @override
  Widget build(BuildContext context) {
    final dateLabel = _favoriteDateLabel(item.favoritedAt);
    final accent = ImVisualTokens.accent(context);
    return Container(
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ImVisualTokens.hairlineBorder(context),
          width: 0.7,
        ),
        boxShadow: ImVisualTokens.softCardShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_kindIcon(kind), size: 13, color: accent),
                      const SizedBox(width: 4),
                      Text(
                        _kindLabel(kind),
                        style: DunesTypography.sans(
                          fontSize: 11,
                          color: ImVisualTokens.accentText(context),
                          fontWeight: FontWeight.w600,
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (dateLabel.isNotEmpty)
                  Text(
                    dateLabel,
                    style: DunesTypography.sans(
                      fontSize: 11.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _buildContent(context),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  item.isGroup
                      ? Icons.groups_outlined
                      : Icons.person_outline_rounded,
                  size: 15,
                  color: DunesColors.resolve(context, const Color(0xFF6B7280)),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    item.sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 12.5,
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFF6B7280),
                      ),
                      context: context,
                    ),
                  ),
                ),
                if (item.senderName.isNotEmpty && item.isGroup) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      item.senderName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF9CA3AF),
                        ),
                        context: context,
                      ),
                    ),
                  ),
                ],
                PopupMenuButton<String>(
                  tooltip: '更多',
                  padding: EdgeInsets.zero,
                  offset: const Offset(0, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  onSelected: onAction,
                  itemBuilder: (ctx) => <PopupMenuEntry<String>>[
                    if (kind == 'IMAGE')
                      const PopupMenuItem(value: 'open', child: Text('查看图片')),
                    if (kind == 'VIDEO')
                      const PopupMenuItem(value: 'open', child: Text('播放视频')),
                    if (kind == 'FILE')
                      const PopupMenuItem(value: 'open', child: Text('打开文件')),
                    if (kind == 'APPROVAL' ||
                        kind == 'TASK' ||
                        kind == 'FORWARD')
                      const PopupMenuItem(value: 'open', child: Text('查看详情')),
                    if (canCopy)
                      const PopupMenuItem(value: 'copy', child: Text('复制')),
                    const PopupMenuItem(value: 'remove', child: Text('取消收藏')),
                  ],
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, 4, 4, 4),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 20,
                      color: DunesColors.resolveNullable(
                        context,
                        Color(0xFF9CA3AF),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    switch (kind) {
      case 'APPROVAL':
        final share = ApprovalChatShare.fromPayload(item.payload);
        if (share == null) {
          return _selectableBodyText(context, item.previewText);
        }
        final statusLabel = switch (share.status.trim().toUpperCase()) {
          'PENDING' => '审批中',
          'APPROVED' => '已通过',
          'REJECTED' => '已驳回',
          'WITHDRAWN' || 'CANCELLED' => '已撤回',
          _ => '',
        };
        return Align(
          alignment: Alignment.centerLeft,
          child: ChatApprovalCard(
            title: share.title.isNotEmpty ? share.title : item.previewText,
            statusLabel: share.isProposalIntake || share.isFundingProposal
                ? ''
                : statusLabel,
            subtitle: share.isFundingProposal
                ? share.fundingCardLine
                : share.isProposalIntake
                ? '点击查看提案详情'
                : '点击查看审批详情',
            brandLabel: share.isProposalIntake || share.isFundingProposal
                ? '沙丘提案'
                : '沙丘审批',
            onTap: onOpenApproval,
          ),
        );
      case 'TASK':
        final taskShare = TaskChatShare.fromPayload(item.payload);
        if (taskShare == null) {
          return _selectableBodyText(context, item.previewText);
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: TaskChatShareCard(share: taskShare, onTap: onOpenTask),
        );
      case 'FORWARD':
        final raw = item.payload?['forward'];
        final rawItems = raw is Map && raw['items'] is List
            ? (raw['items'] as List).whereType<Map>().toList(growable: false)
            : const <Map>[];
        final title = raw is Map && (raw['title'] ?? '').toString().trim().isNotEmpty
            ? raw['title'].toString().trim()
            : '聊天记录';
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onOpenForward,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: ImVisualTokens.groupedBackground(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: ImVisualTokens.hairlineBorder(context),
                width: 0.7,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    context: context,
                  ),
                ),
                const SizedBox(height: 5),
                for (final entry in rawItems.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '${(entry['senderName'] ?? '').toString().trim()}: ${(entry['text'] ?? entry['bodyText'] ?? '[消息]').toString().trim()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        context: context,
                      ),
                    ),
                  ),
                if (rawItems.length > 3)
                  Text(
                    '共 ${rawItems.length} 条记录，点击查看详情',
                    style: DunesTypography.sans(
                      fontSize: 11.5,
                      color: ImVisualTokens.accentText(context),
                      context: context,
                    ),
                  ),
              ],
            ),
          ),
        );
      case 'IMAGE':
        if (item.payload == null) {
          return _selectableBodyText(context, item.previewText);
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: ChatAuthImageBubble(
            service: service,
            payload: item.payload,
            mine: false,
            conversationId: item.conversationId,
            onTap: onOpenImage,
          ),
        );
      case 'VIDEO':
        if (item.payload == null) {
          return _selectableBodyText(context, item.previewText);
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: ChatAuthVideoBubble(
            service: service,
            payload: item.payload,
            mine: false,
            onTap: onOpenVideo,
          ),
        );
      case 'FILE':
        final fileName = ConversationService.mediaFileName(
          item.payload,
          fallback: item.bodyText.isEmpty
              ? '文件'
              : item.bodyText.replaceAll(RegExp(r'^\[[^\]]+\]\s*'), ''),
        );
        return Align(
          alignment: Alignment.centerLeft,
          child: ChatFileAttach(
            fileName: fileName,
            mine: false,
            fileSizeBytes: (item.payload?['size'] as num?)?.toInt(),
            downloadProgress: downloadProgress,
            onTap: onOpenFile,
          ),
        );
      case 'AUDIO':
      case 'VOICE':
        final sec = (item.payload?['durationSec'] as num?)?.toInt() ?? 0;
        final label = sec > 0 ? '语音 $sec″' : '语音消息';
        return Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: DunesColors.resolveNullable(
                  context,
                  DunesColors.accentSoft,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.mic_none_rounded,
                color: DunesColors.resolveNullable(
                  context,
                  DunesColors.accentDeep,
                ),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: DunesTypography.sans(
                fontSize: 15,
                color: DunesColors.resolve(context, const Color(0xFF1C1C1C)),
                fontWeight: FontWeight.w500,
                context: context,
              ),
            ),
          ],
        );
      default:
        return _selectableBodyText(
          context,
          item.bodyText.trim().isNotEmpty ? item.bodyText : item.previewText,
        );
    }
  }

  Widget _selectableBodyText(BuildContext context, String text) {
    final style = DunesTypography.sans(
      fontSize: 15,
      height: 1.45,
      color: DunesColors.resolve(context, const Color(0xFF1C1C1C)),
      context: context,
    );
    // PC：拖拽选区 + 右键复制；APP：长按选区 + 系统复制菜单。
    return SelectableText(
      text,
      style: style,
      contextMenuBuilder: (context, editableTextState) {
        return DunesTextSelectionToolbar.editableText(
          editableTextState: editableTextState,
        );
      },
    );
  }

  IconData _kindIcon(String kind) {
    switch (kind) {
      case 'APPROVAL':
        return Icons.fact_check_outlined;
      case 'TASK':
        return Icons.task_alt_rounded;
      case 'FORWARD':
        return Icons.forum_outlined;
      case 'IMAGE':
        return Icons.image_outlined;
      case 'FILE':
        return Icons.insert_drive_file_outlined;
      case 'AUDIO':
      case 'VOICE':
        return Icons.mic_none_rounded;
      case 'VIDEO':
        return Icons.videocam_outlined;
      default:
        return Icons.chat_bubble_outline_rounded;
    }
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'APPROVAL':
        final share = ApprovalChatShare.fromPayload(item.payload);
        if (share != null &&
            (share.isProposalIntake || share.isFundingProposal)) {
          return '提案';
        }
        return '审批';
      case 'TASK':
        return '任务';
      case 'FORWARD':
        return '聊天记录';
      case 'IMAGE':
        return '图片';
      case 'FILE':
        return '文件';
      case 'AUDIO':
      case 'VOICE':
        return '语音';
      case 'VIDEO':
        return '视频';
      default:
        return '文本';
    }
  }
}
