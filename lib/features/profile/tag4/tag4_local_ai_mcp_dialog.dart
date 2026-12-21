import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/http/session_http.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../auth/auth_session.dart';
import '../../shell/dunes_toast.dart';

const List<FontFeature> _kMcpTnum = <FontFeature>[FontFeature.tabularFigures()];

enum _McpClient {
  codex('ChatGPT (Codex)', 'TOML', 'codexToml'),
  antigravity('Antigravity (反重力)', 'JSON', 'antigravityJson'),
  deepseek('DeepSeek Harness', 'JSON', 'deepseekHarnessJson');

  const _McpClient(this.label, this.format, this.configKey);

  final String label;
  final String format;
  final String configKey;
}

const _defaultRules =
    '完成一项实质性工作后，请通过已经配置的沙丘 MCP 工具 '
    'report_local_ai_work 上报工作摘要。tool 填写实际使用的客户端 '
    'chatgpt、antigravity 或 deepseek_harness。提供当前项目、工作类型和简短成果，'
    '使用同一任务唯一的 sessionKey 防止重复上报。摘要不得包含源码正文、密码、密钥或客户隐私。';

class _LocalAIMcpConfig {
  const _LocalAIMcpConfig({
    required this.tokenVersion,
    required this.mcpConfigJson,
    required this.clientConfigs,
    required this.rulesPrompt,
    required this.last30DaysByTool,
    required this.recentLogs,
  });

  final int tokenVersion;
  final String mcpConfigJson;
  final Map<_McpClient, String> clientConfigs;
  final String rulesPrompt;
  final Map<String, int> last30DaysByTool;
  final List<_LocalAIMcpLog> recentLogs;

  factory _LocalAIMcpConfig.fromJson(Map<String, dynamic> map) {
    final rawByTool = map['last30DaysByTool'];
    final byTool = <String, int>{
      'chatgpt': 0,
      'antigravity': 0,
      'deepseek_harness': 0,
    };
    if (rawByTool is Map) {
      for (final entry in rawByTool.entries) {
        final v = entry.value;
        if (v is num) byTool[entry.key.toString()] = v.toInt();
      }
    }
    final rawLogs = map['recentLogs'];
    final logs = <_LocalAIMcpLog>[];
    if (rawLogs is List) {
      for (final item in rawLogs) {
        if (item is Map) {
          logs.add(
            _LocalAIMcpLog(
              toolLabel: item['toolLabel']?.toString() ?? '本地 AI',
              workType: item['workType']?.toString() ?? '',
              project: item['project']?.toString() ?? '',
              summary: item['summary']?.toString() ?? '',
              workDate: item['workDate']?.toString() ?? '',
            ),
          );
        }
      }
    }
    final clientConfigs = <_McpClient, String>{};
    final rawConfigs = map['clientConfigs'];
    if (rawConfigs is Map) {
      for (final client in _McpClient.values) {
        final value = rawConfigs[client.configKey];
        if (value is String && value.trim().isNotEmpty) {
          clientConfigs[client] = value;
        }
      }
    }
    final token = map['token']?.toString() ?? '';
    final rules = map['rulesPrompt']?.toString().trim() ?? '';
    return _LocalAIMcpConfig(
      tokenVersion: (map['tokenVersion'] as num?)?.toInt() ?? 1,
      mcpConfigJson: map['mcpConfigJson']?.toString() ?? '',
      clientConfigs: clientConfigs,
      rulesPrompt: rules.isEmpty || (token.isNotEmpty && rules.contains(token))
          ? _defaultRules
          : rules,
      last30DaysByTool: byTool,
      recentLogs: logs,
    );
  }
}

class _LocalAIMcpLog {
  const _LocalAIMcpLog({
    required this.toolLabel,
    required this.workType,
    required this.project,
    required this.summary,
    required this.workDate,
  });

  final String toolLabel;
  final String workType;
  final String project;
  final String summary;
  final String workDate;
}

/// 打开「接入本地 AI（MCP）」弹窗，支持 ChatGPT / Antigravity / DeepSeek Harness 一键复制接入。
Future<void> showTag4LocalAIMcpDialog(
  BuildContext context, {
  required AuthSession session,
  VoidCallback? onUpdated,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) =>
        _Tag4LocalAIMcpDialog(session: session, onUpdated: onUpdated),
  );
}

class _Tag4LocalAIMcpDialog extends StatefulWidget {
  const _Tag4LocalAIMcpDialog({required this.session, this.onUpdated});

  final AuthSession session;
  final VoidCallback? onUpdated;

  @override
  State<_Tag4LocalAIMcpDialog> createState() => _Tag4LocalAIMcpDialogState();
}

class _Tag4LocalAIMcpDialogState extends State<_Tag4LocalAIMcpDialog> {
  _LocalAIMcpConfig? _config;
  _McpClient _client = _McpClient.codex;
  bool _loading = true;
  bool _rotating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resp = await dunesHttpGet(
        widget.session,
        '/tag4/local-ai/mcp-config',
      );
      if (resp.statusCode != 200) {
        throw Exception('获取配置失败（HTTP ${resp.statusCode}）');
      }
      final body =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final data = body['data'];
      if (data is! Map<String, dynamic>) {
        throw Exception(body['message']?.toString() ?? '响应格式异常');
      }
      if (!mounted) return;
      setState(() {
        _config = _LocalAIMcpConfig.fromJson(data);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _resetToken() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置本地 AI 上报密钥？'),
        content: const Text(
          '重置后旧密钥立即失效，需要把新配置重新粘贴到你的 ChatGPT / Antigravity / DeepSeek Harness 中。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: DunesColors.brandPurple,
            ),
            child: const Text('确认重置'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _rotating = true);
    try {
      final resp = await dunesHttpPost(
        widget.session,
        '/tag4/local-ai/mcp-token/reset',
        body: '{}',
      );
      if (resp.statusCode != 200) {
        throw Exception('重置失败（HTTP ${resp.statusCode}）');
      }
      final body =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final data = body['data'];
      if (data is! Map<String, dynamic>) {
        throw const FormatException('响应格式异常');
      }
      if (mounted) {
        setState(() {
          _config = _LocalAIMcpConfig.fromJson(data);
          _rotating = false;
        });
        showDunesToast(context, '已生成新版 MCP 上报密钥');
        widget.onUpdated?.call();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _rotating = false);
      showDunesToast(context, '重置失败：$e');
    }
  }

  Future<void> _copy(String text, String toast) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showDunesToast(context, toast);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark ? Colors.white70 : const Color(0xFF6B6680);
    final codeBg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF6F4FB);

    return AlertDialog(
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 16, 8),
      title: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: DunesColors.brandPurple.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.hub_rounded,
              size: 17,
              color: DunesColors.brandPurple,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              '接入本地 AI（MCP 自动上报）',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : _error != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: TextStyle(color: sub)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('重试')),
                ],
              )
            : _buildContent(_config!, ink: ink, sub: sub, codeBg: codeBg),
      ),
      actions: [
        if (_config != null)
          TextButton.icon(
            onPressed: _rotating ? null : _resetToken,
            icon: const Icon(Icons.key_off_rounded, size: 15),
            label: Text(_rotating ? '重置中…' : '重置密钥'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }

  Widget _buildContent(
    _LocalAIMcpConfig cfg, {
    required Color ink,
    required Color sub,
    required Color codeBg,
  }) {
    final nativeConfig = cfg.clientConfigs[_client];
    final config = nativeConfig ?? cfg.mcpConfigJson;
    final format = nativeConfig != null ? _client.format : '通用 JSON';
    final toolStats = <(String, String, int)>[
      ('ChatGPT', 'chatgpt', cfg.last30DaysByTool['chatgpt'] ?? 0),
      ('Antigravity', 'antigravity', cfg.last30DaysByTool['antigravity'] ?? 0),
      (
        'DeepSeek Harness',
        'deepseek_harness',
        cfg.last30DaysByTool['deepseek_harness'] ?? 0,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '将 MCP 配置粘贴到所用客户端，再把常驻工作规则写入项目或全局规则文件。任务完成后，本地 AI 可上报工作摘要并计入 AI 提效分。',
          style: TextStyle(fontSize: 12.5, color: sub, height: 1.45),
        ),
        const SizedBox(height: 12),
        // 三工具近 30 天统计
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, _, days) in toolStats)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: codeBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: DunesColors.brandPurple.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '近 30 天 $days 天',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.brandPurple,
                        fontFeatures: _kMcpTnum,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final client in _McpClient.values)
              ChoiceChip(
                label: Text(client.label),
                selected: client == _client,
                selectedColor: DunesColors.brandPurple.withValues(alpha: 0.14),
                onSelected: (_) => setState(() => _client = client),
              ),
          ],
        ),
        const SizedBox(height: 10),
        // 一键复制按钮组
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: config.isEmpty
                  ? null
                  : () => _copy(config, '已复制 MCP 配置'),
              style: FilledButton.styleFrom(
                backgroundColor: DunesColors.brandPurple,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              icon: const Icon(Icons.copy_rounded, size: 15),
              label: Text('复制 MCP 配置（$format）'),
            ),
            OutlinedButton.icon(
              onPressed: () => _copy(cfg.rulesPrompt, '已复制常驻工作规则'),
              style: OutlinedButton.styleFrom(
                foregroundColor: DunesColors.brandPurple,
                side: BorderSide(
                  color: DunesColors.brandPurple.withValues(alpha: 0.4),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 15),
              label: const Text('复制常驻工作规则（不含密钥）'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          '$format 配置预览（v${cfg.tokenVersion}）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: DunesColors.brandPurple.withValues(alpha: 0.14),
            ),
          ),
          child: SelectableText(
            config.isEmpty ? '暂无可复制的配置' : config,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'Consolas',
              color: ink,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '最近上报记录（仅保留工作摘要）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        if (cfg.recentLogs.isEmpty)
          Text(
            '暂无本地 AI 上报记录。粘贴上方配置并让本地 AI 完成一次工作上报后，这里会立即显示。',
            style: TextStyle(fontSize: 12, color: sub),
          )
        else
          for (final log in cfg.recentLogs)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: codeBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        log.toolLabel,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.brandPurple,
                        ),
                      ),
                      if (log.project.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          '· ${log.project}',
                          style: TextStyle(fontSize: 11.5, color: sub),
                        ),
                      ],
                      const Spacer(),
                      Text(
                        log.workDate,
                        style: TextStyle(
                          fontSize: 11,
                          color: sub,
                          fontFeatures: _kMcpTnum,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    log.summary,
                    style: TextStyle(fontSize: 12, color: ink, height: 1.35),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
