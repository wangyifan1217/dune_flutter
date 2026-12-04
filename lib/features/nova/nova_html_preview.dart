import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import 'nova_deliverable.dart';
import 'nova_file_utils.dart';
import 'nova_media.dart';

bool novaIsHtmlPresentationFile(String name, {String ext = ''}) {
  final e = ext.trim().isNotEmpty
      ? ext.trim().toLowerCase()
      : novaFileExt(name).toLowerCase();
  return e == 'html' || e == 'htm';
}

/// 打开 HTML 交互演示稿：移动端进入端内全屏 WebView 演示页，桌面端直接用系统浏览器打开。
Future<void> openNovaHtmlSlidePreview(
  BuildContext context, {
  required NovaMediaResolver resolver,
  required NovaDeliverableItem file,
}) async {
  if (kIsWeb || isDesktopCommOnly) {
    await openNovaDeliverableDownloadOnly(
      context,
      resolver: resolver,
      file: file,
      openAfterDownload: true,
    );
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => NovaHtmlSlidePreviewPage(resolver: resolver, file: file),
    ),
  );
}

class NovaHtmlSlidePreviewPage extends StatefulWidget {
  const NovaHtmlSlidePreviewPage({
    super.key,
    required this.resolver,
    required this.file,
  });

  final NovaMediaResolver resolver;
  final NovaDeliverableItem file;

  @override
  State<NovaHtmlSlidePreviewPage> createState() =>
      _NovaHtmlSlidePreviewPageState();
}

class _NovaHtmlSlidePreviewPageState extends State<NovaHtmlSlidePreviewPage> {
  WebViewController? _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadHtml();
  }

  Future<void> _loadHtml() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      String html = '';
      final url = widget.file.url.trim();
      if (url.isNotEmpty && isDirectHttpUrl(url)) {
        final isNovaApi = RegExp(
          r'/v1/files/download',
          caseSensitive: false,
        ).hasMatch(url);
        final isStorageProxy = RegExp(
          r'/storage/download',
          caseSensitive: false,
        ).hasMatch(url);
        Map<String, String>? headers;
        if (isNovaApi) {
          headers = widget.resolver.novaDownloadHeaders();
        } else if (isStorageProxy && widget.resolver.session.token.isNotEmpty) {
          headers = <String, String>{
            'Authorization': 'Bearer ${widget.resolver.session.token}',
          };
        }
        final resp = await http
            .get(Uri.parse(url), headers: headers)
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 200 &&
            resp.statusCode < 300 &&
            resp.bodyBytes.isNotEmpty) {
          html = utf8.decode(resp.bodyBytes, allowMalformed: true);
        }
      }
      if (html.trim().isEmpty) {
        html = await widget.resolver.fetchAgentFileText(
          fileName: widget.file.name,
          agentPath: widget.file.effectiveAgentPath,
          agentPathCandidates: widget.file.agentPathCandidates,
        );
      }
      if (!mounted) return;
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF0F172A));
      await ctrl.loadHtmlString(html);
      if (!mounted) return;
      setState(() {
        _controller = ctrl;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = sanitizeNovaDeliverableName(widget.file.name);
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DunesTypography.sans(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            context: context,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '保存到本地',
            icon: const Icon(Icons.download_rounded, size: 20),
            onPressed: () => openNovaDeliverableDownloadOnly(
              context,
              resolver: widget.resolver,
              file: widget.file,
            ),
          ),
          IconButton(
            tooltip: '用外部浏览器打开',
            icon: const Icon(Icons.open_in_new_rounded, size: 20),
            onPressed: () => openNovaDeliverableDownloadOnly(
              context,
              resolver: widget.resolver,
              file: widget.file,
              openAfterDownload: true,
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                  SizedBox(height: 12),
                  Text(
                    '正在加载演示文稿…',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            )
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Colors.white54,
                      size: 36,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '演示稿加载失败：$_error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _loadHtml,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : _controller != null
          ? WebViewWidget(controller: _controller!)
          : const SizedBox.shrink(),
    );
  }
}
