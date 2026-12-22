import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'turtle_mac_model_api.dart';

class TurtleMacModelPage extends StatefulWidget {
  const TurtleMacModelPage({super.key, required this.session});

  final AuthSession session;

  @override
  State<TurtleMacModelPage> createState() => _TurtleMacModelPageState();
}

class _TurtleMacModelPageState extends State<TurtleMacModelPage> {
  late final TurtleMacModelApi _api = TurtleMacModelApi(widget.session);
  final TextEditingController _promptCtrl = TextEditingController();

  bool _loadingModels = true;
  bool _running = false;
  bool _configured = false;
  String? _loadError;
  List<TurtleMacModelInfo> _models = const <TurtleMacModelInfo>[];
  String _selectedModel = 'codex';
  final List<TurtleMacInputFile> _attachments = <TurtleMacInputFile>[];
  final List<({String prompt, TurtleMacRunResult result})> _history =
      <({String prompt, TurtleMacRunResult result})>[];
  final Set<String> _downloadingKeys = <String>{};

  @override
  void initState() {
    super.initState();
    if (!widget.session.canUseTurtleCodex &&
        widget.session.canUseTurtleAntigravity) {
      _selectedModel = 'antigravity';
    }
    _refreshModels();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshModels() async {
    setState(() {
      _loadingModels = true;
      _loadError = null;
    });
    try {
      final res = await _api.listModels();
      if (!mounted) return;
      var selected = _selectedModel;
      final available = res.models.where((m) => m.available).toList();
      if (available.isNotEmpty && !available.any((m) => m.id == selected)) {
        selected = available.first.id;
      }
      setState(() {
        _configured = res.configured;
        _models = res.models;
        _selectedModel = selected;
        _loadingModels = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _loadError = e.toString();
      });
    }
  }

  Future<void> _pickAttachments() async {
    if (_running) return;
    if (_attachments.length >= 10) {
      showDunesToast(context, '单次最多附加 10 个文件');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    setState(() {
      for (final f in picked.files) {
        if (_attachments.length >= 10) break;
        final bytes = f.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        if (bytes.length > 10 * 1024 * 1024) {
          showDunesToast(context, '${f.name} 超过 10MB 限制，已跳过');
          continue;
        }
        _attachments.add(TurtleMacInputFile(name: f.name, bytes: bytes));
      }
    });
  }

  Future<void> _submit() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty || _running) return;
    setState(() => _running = true);
    try {
      final result = await _api.runTask(
        model: _selectedModel,
        prompt: prompt,
        files: List<TurtleMacInputFile>.from(_attachments),
      );
      if (!mounted) return;
      setState(() {
        _history.insert(0, (prompt: prompt, result: result));
        _promptCtrl.clear();
        _attachments.clear();
      });
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _downloadFile(
    TurtleMacRunResult run,
    TurtleMacArtifact file,
  ) async {
    final key = '${run.taskId}/${file.name}';
    if (_downloadingKeys.contains(key)) return;
    setState(() => _downloadingKeys.add(key));
    try {
      final bytes = await _api.downloadArtifact(file);
      if (!mounted) return;
      if (kIsWeb) {
        showDunesToast(context, '已下载 ${file.name}（${_formatBytes(bytes.length)}）');
        return;
      }
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: '保存生成文件',
        fileName: file.name.split('/').last,
      );
      if (savePath == null || savePath.trim().isEmpty || !mounted) return;
      await File(savePath).writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      showDunesToast(context, '已保存到 $savePath');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, '下载失败：$e');
    } finally {
      if (mounted) setState(() => _downloadingKeys.remove(key));
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121118) : const Color(0xFFF7F5FB);
    final surface = isDark ? const Color(0xFF1C1926) : Colors.white;
    final border = isDark ? const Color(0xFF2C273A) : const Color(0xFFEAE4F5);
    final ink = isDark ? const Color(0xFFF3F0FA) : const Color(0xFF1E192B);
    final muted = isDark ? const Color(0xFF9F98B2) : const Color(0xFF746E85);

    final selectedInfo = _models
        .where((m) => m.id == _selectedModel)
        .cast<TurtleMacModelInfo?>()
        .firstWhere((m) => m != null, orElse: () => null);
    final canSubmit = !_running &&
        !_loadingModels &&
        (selectedInfo?.available ?? false);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        title: Text(
          'Turtle · Codex / 反重力（隔离执行）',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '刷新可用状态',
            onPressed: _loadingModels ? null : _refreshModels,
            icon: Icon(Icons.refresh_rounded, color: ink),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: surface,
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '选择模型：',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_loadingModels)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        children: _models.map((m) {
                          final active = _selectedModel == m.id;
                          return ChoiceChip(
                            label: Text(
                              m.available
                                  ? m.label
                                  : '${m.label}（${m.authorized ? "未启用" : "未授权"}）',
                            ),
                            selected: active,
                            onSelected: m.available
                                ? (_) => setState(() => _selectedModel = m.id)
                                : null,
                          );
                        }).toList(),
                      ),
                  ],
                ),
                if (_loadError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    '状态检查失败：$_loadError',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ] else if (!_loadingModels && !_configured) ...[
                  const SizedBox(height: 8),
                  Text(
                    '服务端尚未配置本机隔离执行服务（TURTLE_MAC_RUNNER_URL / TOKEN）。',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ] else ...[
                  const SizedBox(height: 6),
                  Text(
                    '每次任务在独立临时目录中执行，仅返回文字与新建交付文件，不触碰本机代码和个人文件。',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _history.isEmpty
                ? Center(
                    child: Text(
                      '输入任务描述，可附带只读参考文件，模型将返回文字与生成文件。',
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _history.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final entry = _history[index];
                      final run = entry.result;
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DunesColors.brandPurple.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    run.model == 'codex' ? 'Codex' : '反重力',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: DunesColors.brandPurple,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '耗时 ${(run.durationMs / 1000).toStringAsFixed(1)}s',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                                const Spacer(),
                                IconButton(
                                  tooltip: '复制正文',
                                  icon: Icon(
                                    Icons.copy_rounded,
                                    size: 16,
                                    color: muted,
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: run.text),
                                    );
                                    showDunesToast(context, '已复制正文');
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              entry.prompt,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: muted,
                              ),
                            ),
                            const Divider(height: 16),
                            SelectableText(
                              run.text.isEmpty ? '（无文本正文，请查看生成文件）' : run.text,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.55,
                                color: ink,
                              ),
                            ),
                            if (run.files.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                '生成文件（${run.files.length}）：',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: muted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: run.files.map((f) {
                                  final key = '${run.taskId}/${f.name}';
                                  final busy = _downloadingKeys.contains(key);
                                  return OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () => _downloadFile(run, f),
                                    icon: busy
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.download_rounded,
                                            size: 16,
                                          ),
                                    label: Text(
                                      '${f.name} (${_formatBytes(f.size)})',
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: surface,
              border: Border(top: BorderSide(color: border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_attachments.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _attachments.asMap().entries.map((e) {
                      return InputChip(
                        label: Text(
                          '${e.value.name} (${_formatBytes(e.value.bytes.length)})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onDeleted: _running
                            ? null
                            : () => setState(() => _attachments.removeAt(e.key)),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    IconButton(
                      tooltip: '添加参考附件',
                      onPressed: _running ? null : _pickAttachments,
                      icon: Icon(Icons.attach_file_rounded, color: muted),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _promptCtrl,
                        minLines: 1,
                        maxLines: 4,
                        enabled: !_running,
                        decoration: InputDecoration(
                          hintText: '描述要生成的文字或文件任务…',
                          isDense: true,
                          filled: true,
                          fillColor: bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: border),
                          ),
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: canSubmit ? _submit : null,
                      icon: _running
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded, size: 16),
                      label: Text(_running ? '执行中' : '运行'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
