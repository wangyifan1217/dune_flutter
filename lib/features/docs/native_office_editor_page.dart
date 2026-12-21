import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../chat/file_download.dart' as file_dl;
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'office_doc_chat_share.dart';
import 'office_docs_service.dart';
import 'office_collaboration.dart';

/// 应用内在线协同编辑器（Collabora Online / WOPI）。
///
/// 在手机 App、PC 客户端均通过 `InAppWebView` 直接内嵌打开，
/// 支持多人实时编辑 Excel / Word / PPT，自动保存回企业微盘，
/// 并支持一键下载到本地与转发到 IM 会话。
class NativeOfficeEditorPage extends StatefulWidget {
  const NativeOfficeEditorPage({
    super.key,
    required this.session,
    required this.itemId,
    this.fileName = '',
    this.mimeType = '',
    this.sizeBytes = 0,
    this.onBack,
    this.onSendToChat,
    this.targetConversationId,
    this.sendToChatLabel = '发到当前会话',
  });

  final AuthSession session;
  final int itemId;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final VoidCallback? onBack;
  final Future<void> Function(OfficeDocChatShare share)? onSendToChat;
  final String sendToChatLabel;
  final int? targetConversationId;

  @override
  State<NativeOfficeEditorPage> createState() => _NativeOfficeEditorPageState();
}

class _NativeOfficeEditorPageState extends State<NativeOfficeEditorPage>
    with WidgetsBindingObserver {
  late final OfficeDocsService _officeService = OfficeDocsService(
    widget.session,
  );
  late final NativeDriveService _driveService = NativeDriveService(
    session: widget.session,
  );
  late final ConversationService _chatService = ConversationService(
    session: widget.session,
  );

  InAppWebViewController? _controller;
  OfficeEditorSession? _editor;
  String? _error;
  bool _loading = true;
  bool _downloading = false;
  bool _sharing = false;
  int _progress = 0;

  String get _displayName {
    final fromEditor = _editor?.fileName.trim() ?? '';
    if (fromEditor.isNotEmpty) return fromEditor;
    final fromWidget = widget.fileName.trim();
    return fromWidget.isEmpty ? '在线文档' : fromWidget;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadSession());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSave?.cancel();
    _readyTimer?.cancel();
    _finishSave(false);
    _driveService.close();
    _officeService.close();
    super.dispose();
  }

  Timer? _autoSave, _readyTimer;
  Completer<bool>? _saving;
  bool _ready = false, _leaving = false, _dirty = false, _failed = false;
  String _saveLabel = '正在打开';
  int _generation = 0;
  int _edits = 0, _submittedEdits = 0;
  void _finishSave(bool value) {
    final pending = _saving;
    _saving = null;
    if (pending != null && !pending.isCompleted) pending.complete(value);
  }

  void _status(String event) {
    if (!mounted) return;
    if (event == 'ready') {
      if (_ready) return;
      _readyTimer?.cancel();
      setState(() {
        _ready = true;
        _failed = false;
        _saveLabel = '自动保存已开启';
      });
      _autoSave?.cancel();
      if (_editor?.canEdit == true)
        _autoSave = Timer.periodic(const Duration(seconds: 30), (_) {
          if (!_failed &&
              !_leaving &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)
            unawaited(_save(quiet: true));
        });
    } else if (event == 'dirty') {
      setState(() {
        _dirty = true;
        _edits++;
        if (!_failed) _saveLabel = '有更改待保存';
      });
    } else if (event == 'saved' || event == 'failed') {
      final ok = event == 'saved';
      setState(() {
        _failed = !ok;
        if (ok && _edits == _submittedEdits) _dirty = false;
        _saveLabel = !ok
            ? '保存未确认，点击重试'
            : _dirty
            ? '有新更改待保存'
            : '已保存';
      });
      _finishSave(ok && !_dirty);
    } else if (event == 'loadFailed') {
      _readyTimer?.cancel();
      _autoSave?.cancel();
      if (_ready) {
        _status('failed');
        return;
      }
      setState(() {
        _error = '未能打开文档，请检查网络和文档权限后重试';
      });
    }
  }

  Future<bool> _save({bool quiet = false}) async {
    if (_editor?.canEdit != true) return true;
    if (_error != null) return !_ready;
    if (!_ready || _controller == null) return false;
    final prior = _saving;
    if (prior != null) {
      if (quiet) return prior.future;
      if (!await prior.future || !mounted) return false;
      return _save();
    }
    _submittedEdits = _edits;
    final pending = _saving = Completer<bool>();
    if (!quiet || _dirty) setState(() => _saveLabel = '正在保存…');
    try {
      final sent = await _controller!
          .evaluateJavascript(
            source: 'window.officeSave && window.officeSave($quiet)',
          )
          .timeout(const Duration(seconds: 4));
      if (sent == false) throw StateError('save unavailable');
      return await pending.future.timeout(const Duration(seconds: 12));
    } catch (_) {
      if (identical(pending, _saving)) _status('failed');
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && _ready && !_leaving)
      unawaited(_save(quiet: true));
  }

  Future<bool> _confirmLeave() async {
    if (await _save()) return true;
    if (!mounted) return false;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('还没有收到保存确认'),
        content: const Text('离开可能丢失最后的修改。建议保留页面，网络恢复后重试。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'stay'),
            child: const Text('留在文档'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'leave'),
            child: const Text('仍然离开'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'retry'),
            child: const Text('重试保存'),
          ),
        ],
      ),
    );
    if (action == 'retry' && mounted) return _save();
    return action == 'leave';
  }

  Future<void> _refresh() async {
    if (_leaving) return;
    _leaving = true;
    try {
      if (await _confirmLeave() && mounted) await _loadSession();
    } finally {
      _leaving = false;
    }
  }

  Future<void> _exit() async {
    if (_leaving) return;
    _leaving = true;
    try {
      if (await _confirmLeave() && mounted) _closePage();
    } finally {
      _leaving = false;
    }
  }

  void _closePage() {
    if (widget.onBack != null) {
      widget.onBack!();
      return;
    }
    Navigator.of(context).maybePop();
  }

  Future<void> _loadSession() async {
    _generation++;
    _readyTimer?.cancel();
    _autoSave?.cancel();
    _ready = _dirty = _failed = false;
    _edits = _submittedEdits = 0;
    _saveLabel = '正在打开';
    _controller = null;
    _editor = null;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _progress = 0;
      });
    }
    try {
      final editor = await _officeService.fetchEditorSession(widget.itemId);
      if (!mounted) return;
      setState(() {
        _editor = editor;
        _loading = false;
      });
      _readyTimer = Timer(const Duration(seconds: 30), () {
        if (mounted && !_ready)
          setState(() {
            _failed = true;
            _saveLabel = '连接未确认，请刷新';
          });
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _downloadLatest() async {
    if (_downloading || _editor == null) return;
    if (!await _save() || !mounted || _downloading) return;
    setState(() => _downloading = true);
    final client = http.Client();
    try {
      final req = http.Request('GET', _driveService.contentUri(widget.itemId));
      req.headers.addAll(_driveService.contentHeaders());
      final resp = await client.send(req);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('下载失败（HTTP ${resp.statusCode}）');
      }
      final bytes = Uint8List.fromList(await resp.stream.toBytes());
      if (bytes.isEmpty) throw Exception('文件内容为空');
      final savedPath = await file_dl.saveBytesAsDriveFile(
        bytes,
        _displayName,
        cacheKey: 'drive-item-${widget.itemId}',
      );
      if (!mounted) return;
      showDunesToast(
        context,
        savedPath != null && savedPath.isNotEmpty ? '已下载最新文档到本地' : '已开始下载',
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        try {
          await file_dl.revealLocalFile(savedPath);
        } catch (_) {}
      }
    } catch (error) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(error, fallback: '下载失败，请稍后重试'),
        kind: DunesToastKind.error,
      );
    } finally {
      client.close();
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _shareToIm() async {
    if (_sharing || _editor == null) return;
    if (!await _save() || !mounted || _sharing) return;
    setState(() => _sharing = true);
    try {
      final share = OfficeDocChatShare(
        itemId: widget.itemId,
        name: _displayName,
        mimeType: widget.mimeType,
        sizeBytes: widget.sizeBytes,
      );
      final sendToChat = widget.onSendToChat;
      if (sendToChat != null) {
        final target = widget.targetConversationId;
        if (target == null ||
            !await sendOfficeCard(
              context,
              _officeService,
              share.itemId,
              target,
              () => sendToChat(share),
            ))
          return;
        if (!mounted) return;
        _closePage();
        return;
      }
      final conversationId = await showConversationPickerSheet(
        context: context,
        service: _chatService,
        title: '转发在线文档至',
      );
      if (conversationId == null || conversationId <= 0 || !mounted) return;
      if (!await sendOfficeCard(
        context,
        _officeService,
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
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  String _friendlyError(Object error) {
    final text = '$error'.replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    return text.isEmpty ? '在线编辑器暂时无法打开，请稍后重试' : text;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final isMobileViewport = media.size.width < 600;
    final keyboardOpen = isMobileViewport && media.viewInsets.bottom > 100;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_exit());
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(52 + topInset),
          child: _buildTopBar(keyboardOpen: keyboardOpen),
        ),
        body: Column(
          children: [
            if (_editor != null &&
                _error == null &&
                (_failed || (_editor!.canEdit && !keyboardOpen)))
              Material(
                color: _failed
                    ? Theme.of(context).colorScheme.errorContainer
                    : Theme.of(context).colorScheme.surface,
                child: InkWell(
                  onTap: _ready
                      ? () => unawaited(_save())
                      : _failed
                      ? _refresh
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _failed
                              ? Icons.cloud_off_outlined
                              : _dirty
                              ? Icons.cloud_upload_outlined
                              : Icons.cloud_done_outlined,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _saveLabel,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (_ready)
                          Text(
                            _failed ? '重试保存' : '立即保存',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar({bool keyboardOpen = false}) {
    final accent = officeAccentColor(_displayName);
    final textPrimary = DunesColors.resolve(context, DunesColors.text);
    final textSecondary = DunesColors.resolve(context, DunesColors.text2);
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
                onPressed: _exit,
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
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      officeCategoryIcon(_displayName),
                      size: 18,
                      color: accent,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                          context: context,
                        ),
                      ),
                    ),
                    if (_editor != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          _editor!.canEdit ? '可协同编辑' : '仅查看',
                          style: DunesTypography.sans(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: accent,
                            context: context,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.onSendToChat != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: TextButton(
                    onPressed: _sharing ? null : () => unawaited(_shareToIm()),
                    style: TextButton.styleFrom(
                      backgroundColor: accent.withValues(alpha: 0.12),
                      foregroundColor: accent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      widget.sendToChatLabel,
                      style: DunesTypography.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: accent,
                        context: context,
                      ),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: '转发到会话',
                  onPressed: _sharing ? null : () => unawaited(_shareToIm()),
                  icon: const Icon(Icons.share_outlined, size: 20),
                  color: accent,
                ),
              IconButton(
                tooltip: '下载到本地',
                onPressed: _downloading
                    ? null
                    : () => unawaited(_downloadLatest()),
                icon: _downloading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: textSecondary,
                        ),
                      )
                    : const Icon(Icons.download_outlined, size: 21),
                color: textSecondary,
              ),
              if (keyboardOpen)
                IconButton(
                  tooltip: '收起键盘',
                  onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
                  icon: const Icon(Icons.keyboard_hide_rounded, size: 21),
                  color: textSecondary,
                ),
              IconButton(
                tooltip: '刷新',
                onPressed: _loading ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded, size: 21),
                color: textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                officeCategoryIcon(_displayName),
                size: 42,
                color: officeAccentColor(_displayName),
              ),
              const SizedBox(height: 14),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: DunesTypography.sans(
                  fontSize: 14,
                  height: 1.5,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                children: [
                  FilledButton.icon(
                    onPressed: () => unawaited(_loadSession()),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重试'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _downloading
                        ? null
                        : () => unawaited(_downloadLatest()),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('下载到本地'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final editor = _editor;
    if (editor == null) {
      return const SizedBox.shrink();
    }
    final isMobileViewport = MediaQuery.sizeOf(context).width < 600;
    final baseUri = editor.editorOrigin.isNotEmpty
        ? WebUri(editor.editorOrigin)
        : null;
    WebUri? launchUri;
    if (editor.launchUrl.isNotEmpty) {
      final parsed = Uri.tryParse(editor.launchUrl);
      if (parsed != null) {
        final next = isMobileViewport
            ? parsed.replace(
                queryParameters: <String, String>{
                  ...parsed.queryParameters,
                  'mobile': '1',
                },
              )
            : parsed;
        launchUri = WebUri(next.toString());
      }
    }

    return Stack(
      children: [
        InAppWebView(
          key: ValueKey(_generation),
          initialUrlRequest: launchUri != null
              ? URLRequest(url: launchUri)
              : null,
          initialData: launchUri == null
              ? InAppWebViewInitialData(
                  data: editor.launchHtml,
                  baseUrl: baseUri,
                )
              : null,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            domStorageEnabled: true,
            databaseEnabled: true,
            thirdPartyCookiesEnabled: true,
            supportZoom: true,
            builtInZoomControls: isMobileViewport,
            displayZoomControls: false,
            useHybridComposition: true,
            useShouldOverrideUrlLoading: false,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
          ),
          onWebViewCreated: (controller) {
            _controller = controller;
            controller.addJavaScriptHandler(
              handlerName: 'officeStatus',
              callback: (args) {
                if (mounted &&
                    identical(controller, _controller) &&
                    args.isNotEmpty)
                  _status(args.first.toString());
                return null;
              },
            );
          },
          onProgressChanged: (controller, progress) {
            if (!identical(controller, _controller)) return;
            if (!mounted) return;
            setState(() => _progress = progress);
          },
          onReceivedError: (controller, request, error) {
            if (!mounted ||
                !identical(controller, _controller) ||
                request.isForMainFrame != true)
              return;
            if (_ready) {
              _status('failed');
              return;
            }
            setState(() {
              _error = '在线编辑器加载失败：${error.description}';
            });
          },
        ),
        if (_progress > 0 && _progress < 100)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: _progress / 100.0,
              minHeight: 2.5,
              color: officeAccentColor(_displayName),
              backgroundColor: Colors.transparent,
            ),
          ),
      ],
    );
  }
}
