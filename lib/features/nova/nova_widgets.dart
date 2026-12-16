import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/desktop_feedback_surface.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../../core/widgets/dunes_text_selection_toolbar.dart';
import '../chat/user_avatar_widget.dart';
import '../conversation/conversation_service.dart';
import '../shell/dunes_toast.dart';
import 'native_nova_service.dart';
import 'nova_icon.dart';
import 'nova_deliverable.dart';
import 'nova_markdown.dart';
import 'nova_markdown_preview.dart';
import 'nova_media.dart';
import 'nova_file_utils.dart';
import 'nova_models_service.dart';
import 'nova_personal_query.dart';
import 'nova_reply_presentation.dart';
import 'nova_reply_blocks.dart';

const kNovaName = '小饕';
const kNovaIdentityReply = '我是小饕';
const kNovaIntro = '你好，我是你的小饕AI助手。可以帮你检索知识库、读文档、整理会议纪要；直接问我即可。';
const kNovaInputPlaceholder = '问小饕...';
const kNovaInputBusyHint = '小饕正在生成中，请稍候…';

bool novaIsFileGeneratingStatus(String status) {
  final v = status.trim();
  if (v.isEmpty) return false;
  return v.contains('Word') ||
      v.contains('docx') ||
      v.contains('Excel') ||
      v.contains('xlsx') ||
      v.contains('PPT') ||
      v.contains('PDF') ||
      v.contains('生成图片') ||
      v.contains('写入生成文件') ||
      v.contains('运行脚本生成');
}

String novaThinkingStatusLabel(String status) {
  final value = status.trim();
  if (value.isEmpty) return '正在整理你的问题';
  // 文件生成与具体工具阶段文案直接保留，避免被洗成通用提示。
  if (novaIsFileGeneratingStatus(value) ||
      value.contains('识别图片') ||
      value.contains('听懂语音')) {
    return value.replaceFirst(RegExp(r'[.…。]+$'), '').trim();
  }
  if (value.contains('查询你的任务')) return '正在查看你的任务';
  if (value.contains('灯塔数据')) return '正在查询灯塔数据';
  if (value.contains('知识库') || value.contains('检索') || value.contains('搜索')) {
    return '正在查找相关资料';
  }
  if (value.contains('生成') || value.contains('组织回复')) return '正在整理回复';
  // 灯塔查询读完数据后的分析阶段：不能映射回「整理你的问题」，否则状态看起来倒退了。
  if (value.contains('分析数据')) return '正在分析数据';
  if (value.contains('分析') || value.contains('思考') || value.contains('理解')) {
    return '正在整理你的问题';
  }
  if (value.contains('调用工具') || value.contains('执行工具')) {
    return '正在调用工具处理';
  }
  return value.replaceFirst(RegExp(r'[.…。]+$'), '').trim();
}

String novaModelDisplayName(String id) => id.trim().toUpperCase();

class NovaAiBadge extends StatelessWidget {
  const NovaAiBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFFFFD580),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFFFFA850),
              role: DunesColorRole.surface,
            ),
          ],
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        'AI',
        style: DunesTypography.mono(
          fontSize: 7.5,
          fontWeight: FontWeight.w700,
          color: DunesColors.resolve(context, const Color(0xFF5D3508)),
          context: context,
        ),
      ),
    );
  }
}

class NovaAiAvatar extends StatelessWidget {
  const NovaAiAvatar({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return NovaIconImage(size: size, borderRadius: 9);
  }
}

class NovaPageHeader extends StatelessWidget {
  const NovaPageHeader({
    super.key,
    required this.onBack,
    required this.tabController,
    this.onNewChat,
    this.onHistory,
    this.onOpenKb,
    this.onVoiceCall,
    this.onOpenDrawer,
    this.onOpenComputeMonitor,
    this.actionsEnabled = true,
    this.voiceCallBlocked = false,
  });

  final VoidCallback onBack;
  final TabController tabController;
  final VoidCallback? onNewChat;
  final VoidCallback? onHistory;
  final VoidCallback? onOpenKb;
  final VoidCallback? onVoiceCall;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenComputeMonitor;
  final bool actionsEnabled;
  final bool voiceCallBlocked;

  static const tabLabels = ['服务', '小饕'];

  @override
  Widget build(BuildContext context) {
    final actionOpacity = actionsEnabled ? 1.0 : 0.40;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: isDesktopCommOnly
              ? 68 +
                    (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                      0,
                      28,
                    )
              : 54,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ).withValues(alpha: 0.88),
            border: Border(
              bottom: DunesColors.topBarHairline(context),
            ),
          ),
          child: Row(
            children: [
              Opacity(
                opacity: actionOpacity,
                child: _HeaderCircleButton(
                  icon: Icons.notes_rounded,
                  iconSize: 20,
                  tooltip: '个人与历史记录',
                  onTap: actionsEnabled ? onOpenDrawer : null,
                ),
              ),
              if (onOpenComputeMonitor != null) const SizedBox(width: 42),
              Expanded(
                child: Center(
                  child: _NovaSegmentedTabs(controller: tabController),
                ),
              ),
              if (onOpenComputeMonitor != null) ...[
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _HeaderCircleButton(
                      icon: Icons.bolt_rounded,
                      iconSize: 20,
                      tooltip: '实时算力监控',
                      onTap: onOpenComputeMonitor,
                    ),
                    Positioned(
                      right: 4,
                      top: 4,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.2),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
              ],
              _HeaderCircleButton(
                icon: Icons.close_rounded,
                iconSize: 20,
                tooltip: '关闭',
                onTap: onBack,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NovaSegmentedTabs extends StatelessWidget {
  const _NovaSegmentedTabs({required this.controller});

  final TabController controller;

  @override
  Widget build(BuildContext context) {
    final animation = controller.animation ?? controller;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = (controller.animation?.value ?? controller.index.toDouble())
            .clamp(0.0, 1.0);
        return Container(
          width: 164,
          height: isDesktopCommOnly
              ? 34 +
                    (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                      0,
                      28,
                    )
              : 34,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              const Color(0xFFEEEEF3),
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(17),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final segmentWidth = constraints.maxWidth / 2;
              return Stack(
                children: [
                  Positioned(
                    left: t * segmentWidth,
                    top: 0,
                    bottom: 0,
                    width: segmentWidth,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          Colors.white,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 6,
                            offset: Offset(0, 1.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < NovaPageHeader.tabLabels.length; i++)
                        Expanded(
                          child: DesktopTapTarget(
                            selected: controller.index == i,
                            onTap: () {
                              if (controller.index != i) {
                                HapticFeedback.selectionClick();
                                controller.animateTo(i);
                              }
                            },
                            child: Center(
                              child: Text(
                                NovaPageHeader.tabLabels[i],
                                style: DunesTypography.sans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                  color: Color.lerp(
                                    DunesColors.resolve(
                                      context,
                                      const Color(0xFF63636B),
                                    ),
                                    DunesColors.resolve(
                                      context,
                                      DunesColors.brandPurple,
                                    ),
                                    i == 0 ? (1 - t) : t,
                                  ),
                                  context: context,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  const _HeaderCircleButton({
    required this.icon,
    this.iconSize = 18,
    this.iconOffset = Offset.zero,
    this.tooltip,
    this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final double iconSize;
  final Offset iconOffset;
  final String? tooltip;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (isDesktopCommOnly) {
      return IconButton(
        tooltip: tooltip,
        onPressed: enabled && onTap != null
            ? () {
                Tooltip.dismissAllToolTips();
                onTap!();
              }
            : null,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        padding: const EdgeInsets.all(8),
        icon: Transform.translate(
          offset: iconOffset,
          child: Icon(icon, size: iconSize),
        ),
        color: DunesColors.resolve(context, DunesColors.text2),
      );
    }
    final button = Material(
      color: Colors.transparent,
      child: Ink(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            const Color(0xFFF5F6F9),
            role: DunesColorRole.surface,
          ),
          shape: BoxShape.circle,
          border: Border.all(
            color: DunesColors.resolve(
              context,
              const Color(0xFFE8EAF0),
              role: DunesColorRole.border,
            ),
            width: 0.8,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled
              ? () {
                  Tooltip.dismissAllToolTips();
                  onTap?.call();
                }
              : null,
          child: Center(
            child: Transform.translate(
              offset: iconOffset,
              child: Icon(
                icon,
                size: iconSize,
                color: DunesColors.resolve(context, const Color(0xFF2C323E)),
              ),
            ),
          ),
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

enum _NovaHeaderAction { newChat, history, knowledgeBase }

class _NovaHeaderMenuItem extends StatelessWidget {
  const _NovaHeaderMenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: DunesColors.resolve(context, const Color(0xFF333333)),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: DunesTypography.sans(fontSize: 14, context: context),
        ),
      ],
    );
  }
}

class NovaC4ModelPicker extends StatelessWidget {
  const NovaC4ModelPicker({
    super.key,
    required this.models,
    required this.selected,
    required this.onTap,
    this.modelCatalog = const <NovaModelCatalogEntry>[],
    this.enabled = true,
  });

  final List<String> models;
  final String selected;
  final VoidCallback? onTap;
  final List<NovaModelCatalogEntry> modelCatalog;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (models.isEmpty) return const SizedBox.shrink();
    // 生成中禁止切换模型。
    final multi = models.length > 1 && enabled;
    final label = novaModelDisplayName(
      selected.isNotEmpty ? selected : models.first,
    );
    final dimmed = !enabled && models.length > 1;

    return Opacity(
      opacity: dimmed ? 0.55 : 1,
      child: Container(
        alignment: Alignment.centerLeft,
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        padding: const EdgeInsets.fromLTRB(52, 2, 16, 10),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: multi ? onTap : null,
            borderRadius: BorderRadius.circular(18),
            child: Ink(
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  const Color(0xFFF5F1FB),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFDFD4F0),
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: DunesColors.resolveNullable(
                        context,
                        Color(0xFF7E64BD),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF553B96),
                        ),
                        context: context,
                      ),
                    ),
                    if (multi)
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: DunesColors.resolveNullable(
                          context,
                          Color(0xFF7E64BD),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showNovaModelSheet(
  BuildContext context, {
  required List<String> models,
  required String selected,
  required ValueChanged<String> onPick,
  List<NovaModelCatalogEntry> modelCatalog = const <NovaModelCatalogEntry>[],
  String title = '选择对话模型',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              ctx,
              Colors.white,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    ctx,
                    DunesColors.borderSoft,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: DunesTypography.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(ctx, DunesColors.text2),
                      context: ctx,
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.52,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                  itemCount: models.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final id = models[i];
                    final active = id == selected;
                    final intro = novaModelDisplayIntro(id, modelCatalog);
                    return Material(
                      color: active
                          ? DunesColors.resolve(
                              ctx,
                              const Color(0x14553B96),
                              role: DunesColorRole.surface,
                            )
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          onPick(id);
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: active
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: DunesColors.resolve(
                                      ctx,
                                      const Color(0x2E553B96),
                                      role: DunesColorRole.border,
                                    ),
                                  ),
                                )
                              : null,
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient: active
                                      ? LinearGradient(
                                          colors: [
                                            DunesColors.resolve(
                                              ctx,
                                              Color(0xFF553B96),
                                              role: DunesColorRole.surface,
                                            ),
                                            DunesColors.resolve(
                                              ctx,
                                              Color(0xFF7B5CB8),
                                              role: DunesColorRole.surface,
                                            ),
                                          ],
                                        )
                                      : null,
                                  color: active
                                      ? null
                                      : DunesColors.resolve(
                                          ctx,
                                          DunesColors.bgApp,
                                          role: DunesColorRole.surface,
                                        ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.memory,
                                  size: 18,
                                  color: active
                                      ? DunesColors.resolve(ctx, Colors.white)
                                      : DunesColors.resolve(
                                          ctx,
                                          DunesColors.accent,
                                        ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      novaModelDisplayName(id),
                                      style: DunesTypography.mono(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: DunesColors.resolve(
                                          ctx,
                                          DunesColors.text,
                                        ),
                                        context: ctx,
                                      ),
                                    ),
                                    if (intro.isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        intro,
                                        style: DunesTypography.sans(
                                          fontSize: 11,
                                          color: DunesColors.resolve(
                                            ctx,
                                            DunesColors.text3,
                                          ),
                                          height: 1.45,
                                          context: ctx,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (active)
                                Container(
                                  width: 22,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        DunesColors.resolve(
                                          ctx,
                                          Color(0xFF553B96),
                                          role: DunesColorRole.surface,
                                        ),
                                        DunesColors.resolve(
                                          ctx,
                                          Color(0xFF7B5CB8),
                                          role: DunesColorRole.surface,
                                        ),
                                      ],
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.check,
                                    size: 13,
                                    color: DunesColors.resolve(
                                      ctx,
                                      Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              // 仅去掉底部说明文字，保留原有的占位空间，避免列表贴边。
              const SizedBox(height: 35),
            ],
          ),
        ),
      );
    },
  );
}

class NovaStatusBanner extends StatelessWidget {
  const NovaStatusBanner({
    super.key,
    required this.message,
    this.onRetry,
    this.warning = true,
  });

  final String message;
  final VoidCallback? onRetry;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final bg = warning
        ? DunesColors.resolve(
            context,
            DunesColors.coralSoft,
            role: DunesColorRole.surface,
          )
        : DunesColors.resolve(
            context,
            DunesColors.accentSoft,
            role: DunesColorRole.surface,
          );
    final fg = warning
        ? DunesColors.resolve(context, DunesColors.coral)
        : DunesColors.resolve(context, DunesColors.accentDeep);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          bg,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warning ? Icons.info_outline : Icons.check_circle_outline,
            size: 15,
            color: DunesColors.resolveNullable(context, fg),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: DunesTypography.sans(
                fontSize: 12,
                color: fg,
                height: 1.35,
                context: context,
              ),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 6),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '重试',
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolveNullable(context, fg),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class NovaC4BusyHint extends StatelessWidget {
  const NovaC4BusyHint({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = text.trim();
    // 检索/分析类状态不再展示，避免输入栏上方留下灰色小字。
    if (t.isEmpty ||
        t.contains('正在分析') ||
        t.contains('正在按所选材料检索') ||
        t.contains('正在检查知识库') ||
        t.contains('正在加载') ||
        t.contains('正在生成') ||
        t.contains('已停止') ||
        t.contains('请稍候')) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: DunesTypography.sans(
          fontSize: 12,
          color: DunesColors.resolve(context, DunesColors.text3),
          height: 1.4,
          context: context,
        ),
      ),
    );
  }
}

/// 文件/文档生成期间的专属骨架 Loading 卡片（带格式彩色徽标、动态进度条与实时计时）。
class NovaFileGeneratingCard extends StatefulWidget {
  const NovaFileGeneratingCard({super.key, required this.status});

  final String status;

  @override
  State<NovaFileGeneratingCard> createState() => _NovaFileGeneratingCardState();
}

class _NovaFileGeneratingCardState extends State<NovaFileGeneratingCard> {
  late final Timer _timer;
  int _elapsedSec = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSec++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  ({Color accent, IconData icon, String title}) _meta() {
    final s = widget.status;
    if (s.contains('Word') || s.contains('docx')) {
      return (
        accent: const Color(0xFF2563EB),
        icon: Icons.description_rounded,
        title: '正在生成 Word 文档',
      );
    }
    if (s.contains('Excel') || s.contains('xlsx')) {
      return (
        accent: const Color(0xFF16A34A),
        icon: Icons.table_chart_rounded,
        title: '正在生成 Excel 表格',
      );
    }
    if (s.contains('PPT')) {
      return (
        accent: const Color(0xFFEA580C),
        icon: Icons.slideshow_rounded,
        title: '正在制作 PPT 演示文稿',
      );
    }
    if (s.contains('PDF')) {
      return (
        accent: const Color(0xFFDC2626),
        icon: Icons.picture_as_pdf_rounded,
        title: '正在生成 PDF 文档',
      );
    }
    if (s.contains('图片')) {
      return (
        accent: const Color(0xFF7C3AED),
        icon: Icons.image_rounded,
        title: '正在生成图片',
      );
    }
    return (
      accent: const Color(0xFF4F46E5),
      icon: Icons.auto_awesome_rounded,
      title: '正在生成文件',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final meta = _meta();
    final detail = novaThinkingStatusLabel(widget.status);
    final elapsedText = _elapsedSec > 0 ? '已用 ${_elapsedSec}s' : '准备中…';
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 2),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFDFDFE),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: meta.accent.withValues(alpha: isDark ? 0.32 : 0.22),
        ),
        boxShadow: [
          BoxShadow(
            color: meta.accent.withValues(alpha: isDark ? 0.10 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: meta.accent.withValues(alpha: isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(meta.icon, size: 20, color: meta.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            meta.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          elapsedText,
                          style: DunesTypography.mono(
                            fontSize: 11,
                            color: meta.accent,
                            context: context,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 11.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        context: context,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: meta.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              minHeight: 3.5,
              backgroundColor: meta.accent.withValues(
                alpha: isDark ? 0.16 : 0.10,
              ),
              valueColor: AlwaysStoppedAnimation<Color>(meta.accent),
            ),
          ),
        ],
      ),
    );
  }
}

class NovaC4ThinkPanel extends StatefulWidget {
  const NovaC4ThinkPanel({
    super.key,
    required this.status,
    required this.body,
    this.initialCollapsed = true,
    this.streaming = false,
  });

  final String status;
  final String body;
  final bool initialCollapsed;
  final bool streaming;

  @override
  State<NovaC4ThinkPanel> createState() => _NovaC4ThinkPanelState();
}

class _NovaC4ThinkPanelState extends State<NovaC4ThinkPanel> {
  late bool _collapsed =
      widget.initialCollapsed || widget.status.contains('已完成');

  @override
  void didUpdateWidget(NovaC4ThinkPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streaming &&
        !widget.streaming &&
        widget.body.trim().isNotEmpty) {
      _collapsed = true;
    }
    if (widget.status.contains('已完成') && !oldWidget.status.contains('已完成')) {
      _collapsed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.body.trim().isEmpty && widget.status.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _collapsed = !_collapsed),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 13.5,
                    color: DunesColors.resolve(context, DunesColors.brandPurple),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '深度思考',
                          style: DunesTypography.sans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                            context: context,
                          ),
                        ),
                        if (widget.status.isNotEmpty)
                          Text(
                            widget.status,
                            style: DunesTypography.sans(
                              fontSize: 11,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              height: 1.4,
                              context: context,
                            ),
                          ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _collapsed ? -0.25 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_collapsed && widget.body.trim().isNotEmpty
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            DunesColors.borderSoft,
                            role: DunesColorRole.border,
                          ),
                        ),
                      ),
                    ),
                    child: Text(
                      widget.body,
                      style: DunesTypography.sans(
                        fontSize: 11,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        height: 1.55,
                        context: context,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class NovaC4AiBubble extends StatelessWidget {
  const NovaC4AiBubble({super.key, required this.child, this.compact = false});

  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = screenW > 800;
    // 无框文档流排版：去掉空洞白底大矩形框，无论一句短问候还是长 Markdown 表格都自然舒展。
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: isWide ? (compact ? 680 : 740) : screenW * 0.88,
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 4, right: 8),
        child: DefaultTextStyle(
          style: DunesTypography.sans(
            fontSize: 15,
            color: DunesColors.resolve(context, DunesColors.text),
            height: 1.68,
            context: context,
          ),
          child: child,
        ),
      ),
    );
  }
}

class NovaC4SentBubble extends StatelessWidget {
  const NovaC4SentBubble({
    super.key,
    this.text = '',
    this.child,
    this.highlighted = false,
    this.compactMedia = false,
  });

  final String text;
  final Widget? child;
  final bool highlighted;

  /// 图片/语音等媒体消息：减小内边距。
  final bool compactMedia;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenW = MediaQuery.sizeOf(context).width;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      constraints: BoxConstraints(
        maxWidth: (screenW * 0.72).clamp(160.0, 540.0),
      ),
      padding: compactMedia
          ? const EdgeInsets.all(4)
          : const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: BoxDecoration(
        gradient: compactMedia
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [
                        Color(0xFF8E6FEB),
                        Color(0xFF7655D6),
                        Color(0xFF6242BE),
                      ]
                    : const [
                        Color(0xFF9172EC),
                        Color(0xFF7B5CD8),
                        Color(0xFF6848C6),
                      ],
              ),
        color: compactMedia
            ? DunesColors.resolve(
                context,
                DunesColors.brandPurpleSoft,
                role: DunesColorRole.surface,
              )
            : null,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(18),
          topRight: Radius.circular(6),
          bottomLeft: Radius.circular(18),
          bottomRight: Radius.circular(18),
        ),
        boxShadow: [
          BoxShadow(
            color: DunesColors.brandPurple.withValues(
              alpha: isDark ? 0.28 : 0.20,
            ),
            blurRadius: 14,
            spreadRadius: -3,
            offset: const Offset(0, 5),
          ),
        ],
        border: highlighted
            ? Border.all(
                color: Colors.white.withValues(alpha: 0.85),
                width: 1.5,
              )
            : Border.all(
                color: Colors.white.withValues(alpha: 0.16),
                width: 0.6,
              ),
      ),
      child: DefaultTextStyle(
        style: DunesTypography.sans(
          fontSize: 14.5,
          color: compactMedia
              ? DunesColors.resolve(context, DunesColors.text)
              : Colors.white,
          height: 1.5,
          context: context,
        ),
        child:
            child ??
            Text(
              text,
              style: DunesTypography.sans(
                fontSize: 14.5,
                color: Colors.white,
                height: 1.5,
                context: context,
              ),
            ),
      ),
    );
  }
}

class NovaC4ThinkingDots extends StatefulWidget {
  const NovaC4ThinkingDots({super.key, this.label = '小饕正在思考'});

  final String label;

  @override
  State<NovaC4ThinkingDots> createState() => _NovaC4ThinkingDotsState();
}

class _NovaC4ThinkingDotsState extends State<NovaC4ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...List.generate(3, (i) {
              return AnimatedBuilder(
                animation: _controller,
                builder: (_, __) {
                  final t = (_controller.value + i * 0.18) % 1.0;
                  final bounce = (t < 0.5 ? t : 1 - t) * 2;
                  final dy = reduceMotion
                      ? 0.0
                      : -3.5 * Curves.easeOut.transform(bounce);
                  final opacity = 0.35 + bounce * 0.65;
                  return Transform.translate(
                    offset: Offset(0, dy),
                    child: Container(
                      width: 6,
                      height: 6,
                      margin: EdgeInsets.only(right: i < 2 ? 5 : 8),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          DunesColors.brandPurple,
                          role: DunesColorRole.surface,
                        ).withValues(alpha: opacity),
                        shape: BoxShape.circle,
                      ),
                    ),
                  );
                },
              );
            }),
            if (widget.label.trim().isNotEmpty)
              DunesShimmerText(
                widget.label,
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  color: DunesColors.resolve(context, const Color(0xFF7B7A8C)),
                  fontWeight: FontWeight.w500,
                  context: context,
                ),
              ),
          ],
        ),
        if (!reduceMotion) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              width: 128,
              height: 3,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (_, __) {
                  final slide = _controller.value * 2.0 - 0.5;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0xFFEDE8F8),
                    ),
                    child: FractionallySizedBox(
                      alignment: Alignment(slide.clamp(-1.0, 1.0), 0),
                      widthFactor: 0.42,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: const LinearGradient(
                            colors: [
                              Color(0x007B5CD8),
                              DunesColors.brandPurple,
                              Color(0xFFB69BFF),
                              Color(0x00B69BFF),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class NovaC4MessageStream extends StatelessWidget {
  const NovaC4MessageStream({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [Color(0xFF191724), Color(0xFF14121D)]
              : const [Color(0xFFFCFBFE), Color(0xFFF6F4FB)],
        ),
      ),
      child: child,
    );
  }
}

/// NOVA 新会话的轻量引导页；不承载业务操作，避免改变既有会话能力。
class NovaC4EmptyState extends StatelessWidget {
  const NovaC4EmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 54),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 42,
              height: 27,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _NovaAnimatedEye(),
                  SizedBox(width: 7),
                  _NovaAnimatedEye(),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '今天想做些什么呢？',
              style: DunesTypography.sans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, const Color(0xFF222222)),
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NovaAnimatedEye extends StatelessWidget {
  const _NovaAnimatedEye();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          Color(0xFF7E64BD),
          role: DunesColorRole.surface,
        ),
        shape: BoxShape.circle,
      ),
    );
  }
}

class NovaMsgDateDivider extends StatelessWidget {
  const NovaMsgDateDivider({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              const Color(0xFFEDEFF5),
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              fontSize: 11,
              color: DunesColors.resolve(context, const Color(0xFF86909C)),
              fontWeight: FontWeight.w500,
              context: context,
            ),
          ),
        ),
      ),
    );
  }
}

class NovaC11Header extends StatelessWidget {
  const NovaC11Header({
    super.key,
    required this.onBack,
    required this.onToggleSearch,
    this.searchOpen = false,
  });

  final VoidCallback onBack;
  final VoidCallback onToggleSearch;
  final bool searchOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 8, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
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
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.chevron_left_rounded, size: 28),
          ),
          Expanded(
            child: Text(
              '${kNovaName}对话历史',
              style: DunesTypography.sans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                context: context,
              ),
            ),
          ),
          IconButton(
            onPressed: onToggleSearch,
            icon: Icon(searchOpen ? Icons.close : Icons.search, size: 20),
            tooltip: searchOpen ? '关闭搜索' : '搜索',
          ),
        ],
      ),
    );
  }
}

class NovaC11SearchBar extends StatelessWidget {
  const NovaC11SearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            DunesColors.bgSoft,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              DunesColors.borderSoft,
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.search,
              size: 15,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '搜索历史对话',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
                style: DunesTypography.sans(
                  fontSize: 13,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
            ),
            if (controller.text.isNotEmpty)
              GestureDetector(
                onTap: onClear,
                child: Icon(
                  Icons.close,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class NovaHistoryDayLabel extends StatelessWidget {
  const NovaHistoryDayLabel({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return NovaMsgDateDivider(label: label);
  }
}

class NovaHistoryCard extends StatelessWidget {
  const NovaHistoryCard({
    super.key,
    required this.title,
    required this.preview,
    required this.timeLabel,
    required this.onTap,
    this.onDelete,
  });

  final String title;
  final String preview;
  final String timeLabel;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Material(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: DunesColors.resolve(
              context,
              Color(0xFFEDEFF5),
              role: DunesColorRole.border,
            ),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: const BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: Color(0x0818274B),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: DunesColors.resolve(
                        context,
                        Colors.white,
                        role: DunesColorRole.border,
                      ),
                      width: 1.2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x146B3FE2),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: NovaPersonAvatarImage(width: 36, height: 36),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              title.isEmpty ? '新对话' : title,
                              style: DunesTypography.sans(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: DunesColors.resolve(
                                  context,
                                  const Color(0xFF1D2129),
                                ),
                                height: 1.35,
                                context: context,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (timeLabel.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              timeLabel,
                              style: DunesTypography.sans(
                                fontSize: 11,
                                color: DunesColors.resolve(
                                  context,
                                  const Color(0xFF86909C),
                                ),
                                context: context,
                              ),
                            ),
                          ],
                          if (onDelete != null) ...[
                            const SizedBox(width: 4),
                            IconButton(
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                                color: DunesColors.resolveNullable(
                                  context,
                                  Color(0xFFC2C7D0),
                                ),
                              ),
                              tooltip: '删除对话',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 26,
                                minHeight: 26,
                              ),
                              onPressed: onDelete,
                            ),
                          ],
                        ],
                      ),
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          preview,
                          style: DunesTypography.sans(
                            fontSize: 12.5,
                            color: DunesColors.resolve(
                              context,
                              const Color(0xFF4E5969),
                            ),
                            height: 1.45,
                            context: context,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NovaC4MessageRow extends StatelessWidget {
  const NovaC4MessageRow({
    super.key,
    required this.mine,
    required this.text,
    this.messageId = 0,
    this.time = '',
    this.userName = '',
    this.userInitial = '?',
    this.userSeed = 0,
    this.userAvatarPreset = '',
    this.userAvatarObjectKey = '',
    this.userAvatarUrl = '',
    this.avatarService,
    this.thinking = false,
    this.showAiBadge = true,
    this.thinkText = '',
    this.thinkStatus = '',
    this.streaming = false,
    this.attachments = const <NovaMessageAttachment>[],
    this.kind = 'TEXT',
    this.durationSec = 0,
    this.mediaResolver,
    this.highlighted = false,
    this.ragUsed = false,
    this.onResend,
    this.onRetryReply,
    this.onCopyReply,
    this.onForwardReply,
    this.onRegenerateReply,
    this.onContinueEditFile,
  });

  final bool mine;
  final String text;
  final int messageId;
  final String time;
  final String userName;
  final String userInitial;
  final int userSeed;
  final String userAvatarPreset;
  final String userAvatarObjectKey;
  final String userAvatarUrl;
  final ConversationService? avatarService;
  final bool thinking;
  final bool showAiBadge;
  final String thinkText;
  final String thinkStatus;
  final bool streaming;
  final List<NovaMessageAttachment> attachments;
  final String kind;
  final int durationSec;
  final NovaMediaResolver? mediaResolver;
  final bool highlighted;
  final bool ragUsed;
  final VoidCallback? onResend;
  final VoidCallback? onRetryReply;
  final VoidCallback? onCopyReply;
  final VoidCallback? onForwardReply;
  final VoidCallback? onRegenerateReply;
  final ValueChanged<NovaDeliverableItem>? onContinueEditFile;

  bool _isImageAttachment(NovaMessageAttachment a) {
    final k = a.kind.toUpperCase();
    if (k == 'IMAGE') return true;
    if (a.mimeType.startsWith('image/')) return true;
    final ext = a.fileName.split('.').last.toLowerCase();
    return ext == 'jpg' ||
        ext == 'jpeg' ||
        ext == 'png' ||
        ext == 'gif' ||
        ext == 'webp';
  }

  bool _isImagePlaceholderLabel(String text) {
    final t = text.trim();
    return t == '[图片]' || t.startsWith('[图片]');
  }

  bool _shouldShowUserText(
    String text,
    List<NovaMessageAttachment> attachments,
  ) {
    if (text.trim().isEmpty) return false;
    if (attachments.isEmpty) return true;
    if (_isImagePlaceholderLabel(text)) return false;
    if (text.trim() == '已上传 1 张图片' && attachments.every(_isImageAttachment))
      return false;
    return true;
  }

  Widget? _buildKindMedia(
    BuildContext context,
    NovaMediaResolver? resolver, {
    required bool onDarkBubble,
  }) {
    if (resolver == null) return null;
    final upperKind = kind.toUpperCase();
    if ((upperKind == 'IMAGE' || _isImagePlaceholderLabel(text)) &&
        attachments.isNotEmpty) {
      final a = attachments.first;
      return NovaC4ImageThumb(
        resolver: resolver,
        url: a.url,
        objectKey: a.objectKey,
        fileName: a.fileName,
        previewBytes: a.previewBytes,
      );
    }
    if (upperKind == 'AUDIO') {
      final a = attachments.isNotEmpty ? attachments.first : null;
      return NovaC4VoiceBubble(
        resolver: resolver,
        url: a?.url ?? '',
        objectKey: a?.objectKey ?? '',
        durationSec: durationSec > 0 ? durationSec : 1,
        messageKey: 'nova-$messageId',
      );
    }
    if (upperKind == 'FILE' && attachments.isNotEmpty) {
      final a = attachments.first;
      final name = a.fileName.isNotEmpty ? a.fileName : text;
      return NovaC4FileLink(
        resolver: resolver,
        url: a.url,
        objectKey: a.objectKey,
        fileName: name,
        previewBytes: a.previewBytes,
        onDarkBubble: onDarkBubble,
        onTap: novaIsPreviewableDocument(name, mimeType: a.mimeType)
            ? () => openNovaMarkdownPreview(
                context,
                resolver: resolver,
                fileName: name,
                url: a.url,
                objectKey: a.objectKey,
                previewBytes: a.previewBytes,
              )
            : null,
      );
    }
    return null;
  }

  Widget _buildUserBubbleContent(BuildContext context) {
    final resolver = mediaResolver;
    final upperKind = kind.toUpperCase();
    final hasAttachments = attachments.isNotEmpty;

    // WebView sendNovaDraftMessage：TEXT + combined attachments 同气泡。
    // 有本地 previewBytes 时即使 resolver 暂不可用也先展示缩略图。
    if (upperKind == 'TEXT' && hasAttachments) {
      final uniqueAttachments = dedupeNovaMessageAttachments(attachments);
      final imageAtts = uniqueAttachments.where(_isImageAttachment).toList();
      final otherAtts = uniqueAttachments
          .where((a) => !_isImageAttachment(a))
          .toList();
      final multiImages = imageAtts.length >= 2;
      final tileSize = imageAtts.length >= 3 ? 86.0 : 108.0;
      return NovaC4SentBubble(
        highlighted: highlighted,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_shouldShowUserText(text, uniqueAttachments))
              Text(
                text,
                style: DunesTypography.sans(
                  fontSize: 13,
                  color: Colors.white,
                  height: 1.5,
                  context: context,
                ),
              ),
            if (multiImages)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: imageAtts.map((a) {
                    if (resolver != null) {
                      return SizedBox(
                        width: tileSize,
                        height: tileSize,
                        child: NovaC4ImageThumb(
                          resolver: resolver,
                          url: a.url,
                          objectKey: a.objectKey,
                          fileName: a.fileName,
                          maxWidth: tileSize,
                          previewBytes: a.previewBytes,
                        ),
                      );
                    }
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: tileSize,
                        height: tileSize,
                        child: a.previewBytes != null &&
                                a.previewBytes!.isNotEmpty
                            ? Image.memory(a.previewBytes!, fit: BoxFit.cover)
                            : const SizedBox.shrink(),
                      ),
                    );
                  }).toList(),
                ),
              )
            else
              ...imageAtts.map(
                (a) => resolver != null
                    ? _combinedAttachment(context, resolver, a)
                    : _localAttachmentFallback(context, a),
              ),
            ...otherAtts.map(
              (a) => resolver != null
                  ? _combinedAttachment(context, resolver, a)
                  : _localAttachmentFallback(context, a),
            ),
          ],
        ),
      );
    }

    final kindMedia = _buildKindMedia(context, resolver, onDarkBubble: true);
    if (kindMedia != null) {
      return NovaC4SentBubble(
        highlighted: highlighted,
        compactMedia: true,
        child: kindMedia,
      );
    }
    return NovaC4SentBubble(text: text, highlighted: highlighted);
  }

  Widget _localAttachmentFallback(
    BuildContext context,
    NovaMessageAttachment a,
  ) {
    if (_isImageAttachment(a) &&
        a.previewBytes != null &&
        a.previewBytes!.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(a.previewBytes!, width: 170, fit: BoxFit.cover),
        ),
      );
    }
    final name = a.fileName.trim().isNotEmpty ? a.fileName.trim() : '附件';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        name,
        style: DunesTypography.sans(
          fontSize: 12,
          color: DunesColors.resolve(context, Colors.white70),
          context: context,
        ),
      ),
    );
  }

  Widget _buildAiBubbleContent(BuildContext context) {
    final resolver = mediaResolver;
    final presentation = NovaLighthouseReplyPresentation.tryParse(text);
    final files = extractNovaMarkdownFileLinks(text);
    final fileReply =
        !streaming &&
        presentation == null &&
        files.isNotEmpty &&
        text.runes.length > 350;
    var fileBody = text;
    for (final file in files) {
      fileBody = fileBody.replaceAll('[${file.name}](${file.url})', '');
    }
    final kindMedia = _buildKindMedia(context, resolver, onDarkBubble: false);
    if (kindMedia != null) return kindMedia;
    final isFileGen = novaIsFileGeneratingStatus(thinkStatus);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (thinkText.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: NovaC4ThinkPanel(
              status: streaming
                  ? novaThinkingStatusLabel(thinkStatus)
                  : '思考已完成',
              body: thinkText,
              initialCollapsed: true,
              streaming: streaming,
            ),
          ),
        if (thinking)
          isFileGen
              ? NovaFileGeneratingCard(status: thinkStatus)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: NovaC4ThinkingDots(
                    label: novaThinkingStatusLabel(thinkStatus),
                  ),
                )
        else ...[
          if (presentation?.empty == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '暂未找到匹配数据',
                style: DunesTypography.sans(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
            ),
          if (presentation != null && !streaming)
            NovaReplyBlocksView(body: presentation.body)
          else if (fileReply) ...[
            NovaMarkdownBody(
              text: files.map((f) => '[${f.name}](${f.url})').join('\n\n'),
              mediaResolver: resolver,
              manageSelection: false,
              onContinueEditFile: onContinueEditFile,
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('查看完整内容'),
              children: [
                NovaMarkdownBody(
                  text: fileBody.trim(),
                  mediaResolver: resolver,
                  manageSelection: false,
                  onContinueEditFile: onContinueEditFile,
                ),
              ],
            ),
          ]
          else
            NovaMarkdownBody(
              text: presentation?.body ?? text,
              streaming: streaming,
              mediaResolver: resolver,
              manageSelection: false,
              onContinueEditFile: onContinueEditFile,
            ),
          if (streaming && isFileGen)
            NovaFileGeneratingCard(status: thinkStatus)
          else if (streaming &&
              thinkStatus.trim().isNotEmpty &&
              !thinkStatus.contains('中断') &&
              (thinkStatus.contains('工具') ||
                  thinkStatus.contains('检索') ||
                  thinkStatus.contains('查询') ||
                  thinkStatus.contains('分析')))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: NovaC4ThinkingDots(
                label: novaThinkingStatusLabel(thinkStatus),
              ),
            ),
          if (presentation != null)
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.text3,
                    ).withValues(alpha: .12),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    presentation.scope,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                  if (presentation.period.isNotEmpty)
                    Text(
                      presentation.period,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                ],
              ),
            ),
          if (!streaming && thinkStatus.contains('中断'))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    '回复已中断',
                    style: TextStyle(
                      fontSize: 12,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                  if (onRetryReply != null)
                    TextButton(
                      onPressed: onRetryReply,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('重新生成'),
                    ),
                ],
              ),
            ),
          if (attachments.isNotEmpty && resolver != null)
            ...attachments.map(
              (a) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _combinedAttachment(
                  context,
                  resolver,
                  a,
                  onDarkBubble: false,
                ),
              ),
            ),
          if (ragUsed && text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '已参考您的文档',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _combinedAttachment(
    BuildContext context,
    NovaMediaResolver resolver,
    NovaMessageAttachment a, {
    bool onDarkBubble = true,
  }) {
    if (_isImageAttachment(a)) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: NovaC4ImageThumb(
          resolver: resolver,
          url: a.url,
          objectKey: a.objectKey,
          fileName: a.fileName,
          previewBytes: a.previewBytes,
        ),
      );
    }
    final name = a.fileName.trim().isNotEmpty ? a.fileName.trim() : '附件';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: NovaC4FileLink(
        resolver: resolver,
        url: a.url,
        objectKey: a.objectKey,
        fileName: name,
        previewBytes: a.previewBytes,
        onDarkBubble: onDarkBubble,
        onTap: novaIsPreviewableDocument(name, mimeType: a.mimeType)
            ? () => openNovaMarkdownPreview(
                context,
                resolver: resolver,
                fileName: name,
                url: a.url,
                objectKey: a.objectKey,
                previewBytes: a.previewBytes,
              )
            : null,
      ),
    );
  }

  /// 选区由这一层 SelectionArea 独占。菜单里的「复制」只复制当前节选，
  /// 「复制全部」放在后面，避免节选后一点就复制整段。
  Widget _wrapCopyable(BuildContext context, Widget bubble, String copyText) {
    if (copyText.trim().isEmpty) return bubble;
    return SelectionArea(
      contextMenuBuilder: (menuContext, selectableRegionState) {
        final items = <ContextMenuButtonItem>[
          ...selectableRegionState.contextMenuButtonItems,
          ContextMenuButtonItem(
            label: '复制全部',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: copyText));
              selectableRegionState.hideToolbar();
              HapticFeedback.selectionClick();
              if (menuContext.mounted) {
                showDunesToast(
                  menuContext,
                  '已复制整条回复',
                  duration: const Duration(milliseconds: 1200),
                );
              }
            },
          ),
        ];
        return DunesTextSelectionToolbar.buttonItems(
          anchors: selectableRegionState.contextMenuAnchors,
          buttonItems: items,
        );
      },
      child: bubble,
    );
  }

  String get _userCopyText =>
      kind.toUpperCase() == 'TEXT' && _shouldShowUserText(text, attachments)
      ? text
      : '';

  String get _aiCopyText {
    if (thinking) return '';
    // 小饕回复的 kind 是 AI_ASSISTANT，不是 TEXT。只排除纯媒体消息。
    final upper = kind.toUpperCase();
    if (upper == 'IMAGE' || upper == 'AUDIO' || upper == 'FILE') return '';
    return novaAssistantCopyText(text);
  }

  bool get _showReplyActions =>
      !mine &&
      !thinking &&
      !streaming &&
      _aiCopyText.trim().isNotEmpty &&
      (onCopyReply != null ||
          onForwardReply != null ||
          onRegenerateReply != null);

  Widget _buildUserAvatar(BuildContext context) {
    final initial = userInitial.isNotEmpty
        ? userInitial
        : (userName.isNotEmpty ? userName[0] : '我');
    return Container(
      width: 38,
      height: 38,
      margin: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: DunesColors.resolveNullable(
          context,
          const Color(0xFFF0F4FC),
          role: DunesColorRole.surface,
        ),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.border,
          ),
          width: 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: ImUserAvatar(
        initial: initial,
        seed: userSeed,
        size: 38,
        avatarPreset: userAvatarPreset.trim().isEmpty ? null : userAvatarPreset,
        avatarObjectKey: userAvatarObjectKey.trim().isEmpty
            ? null
            : userAvatarObjectKey,
        avatarUrl: userAvatarUrl.trim().isEmpty ? null : userAvatarUrl,
        avatarService: avatarService,
        fallbackBackground: DunesColors.resolve(
          context,
          const Color(0xFFF0F4FC),
          role: DunesColorRole.surface,
        ),
        fallbackForeground: DunesColors.resolve(
          context,
          const Color(0xFF2E75FF),
        ),
      ),
    );
  }

  Widget _buildAiAvatar(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      margin: const EdgeInsets.only(right: 8),
      child: NovaPersonAvatarImage(
        width: 38,
        height: 38,
        animate: true,
        thinking: thinking,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = mine ? _buildMineColumn(context) : _buildAiRow(context);
    // AI 气泡头部已展示时间戳，不再重复包 _NovaTappableTime；仅用户气泡点击展示时间。
    final wrapped = mine
        ? _NovaTappableTime(time: time, alignEnd: true, child: body)
        : body;
    // 仅新发送/流式中的气泡播放淡入动画，避免回翻历史时老消息反复闪烁。
    if (!streaming && !thinking && messageId > 0) {
      return wrapped;
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey('nova-anim-$messageId-$mine'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 8),
            child: child,
          ),
        );
      },
      child: wrapped,
    );
  }

  Widget _buildMineColumn(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: _wrapCopyable(
                  context,
                  _buildUserBubbleContent(context),
                  _userCopyText,
                ),
              ),
              _buildUserAvatar(context),
            ],
          ),
          if (onResend != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 46),
              child: TextButton(
                onPressed: onResend,
                style: TextButton.styleFrom(
                  foregroundColor: DunesColors.resolve(
                    context,
                    DunesColors.text3,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 0,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(
                  '重新发送',
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAiRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildAiAvatar(context),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showAiBadge || time.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showAiBadge)
                          Text(
                            '小饕',
                            style: DunesTypography.sans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text2,
                              ),
                              context: context,
                            ),
                          ),
                        if (showAiBadge && time.isNotEmpty)
                          const SizedBox(width: 8),
                        if (time.isNotEmpty)
                          Text(
                            time,
                            style: DunesTypography.sans(
                              fontSize: 11,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                      ],
                    ),
                  ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: highlighted
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: DunesColors.brandPurple.withValues(alpha: 0.06),
                          border: Border.all(
                            color: DunesColors.resolve(
                              context,
                              DunesColors.brandPurple,
                              role: DunesColorRole.border,
                            ),
                            width: 1.4,
                          ),
                        )
                      : null,
                  padding: highlighted
                      ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
                      : EdgeInsets.zero,
                  child: _wrapCopyable(
                    context,
                    NovaC4AiBubble(
                      compact:
                          NovaLighthouseReplyPresentation.tryParse(text) !=
                          null,
                      child: _buildAiBubbleContent(context),
                    ),
                    _aiCopyText,
                  ),
                ),
                if (_showReplyActions)
                  _NovaReplyIconActions(
                    onCopy: onCopyReply,
                    onRegenerate: onRegenerateReply,
                    onForward: onForwardReply,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NovaReplyIconActions extends StatefulWidget {
  const _NovaReplyIconActions({
    this.onCopy,
    this.onRegenerate,
    this.onForward,
  });

  final VoidCallback? onCopy;
  final VoidCallback? onRegenerate;
  final VoidCallback? onForward;

  @override
  State<_NovaReplyIconActions> createState() => _NovaReplyIconActionsState();
}

class _NovaReplyIconActionsState extends State<_NovaReplyIconActions> {
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  void _handleCopy() {
    widget.onCopy?.call();
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.onCopy != null)
            _NovaReplyIconButton(
              icon: _copied ? Icons.check_rounded : Icons.copy_outlined,
              tooltip: _copied ? '已复制' : '复制',
              active: _copied,
              onTap: _handleCopy,
            ),
          if (widget.onRegenerate != null) ...[
            const SizedBox(width: 2),
            _NovaReplyIconButton(
              icon: Icons.refresh_rounded,
              tooltip: '重新生成',
              onTap: widget.onRegenerate!,
            ),
          ],
          if (widget.onForward != null) ...[
            const SizedBox(width: 2),
            _NovaReplyIconButton(
              icon: Icons.shortcut_outlined,
              tooltip: '转发到 IM',
              onTap: widget.onForward!,
            ),
          ],
        ],
      ),
    );
  }
}

class _NovaReplyIconButton extends StatelessWidget {
  const _NovaReplyIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? DunesColors.brandPurple
        : DunesColors.resolve(context, const Color(0xFF86909C));
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Icon(icon, size: 15.5, color: color),
        ),
      ),
    );
  }
}

class _NovaTappableTime extends StatefulWidget {
  const _NovaTappableTime({
    required this.time,
    required this.alignEnd,
    required this.child,
  });

  final String time;
  final bool alignEnd;
  final Widget child;

  @override
  State<_NovaTappableTime> createState() => _NovaTappableTimeState();
}

class _NovaTappableTimeState extends State<_NovaTappableTime> {
  bool _pinned = false;
  bool _hovering = false;

  bool get _showTime => widget.time.isNotEmpty && (_pinned || _hovering);

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: widget.time.isEmpty
          ? null
          : (_) => setState(() => _hovering = true),
      onExit: widget.time.isEmpty
          ? null
          : (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.time.isEmpty
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _pinned = !_pinned);
              },
        behavior: HitTestBehavior.deferToChild,
        child: Column(
          crossAxisAlignment: widget.alignEnd
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            widget.child,
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: _showTime
                  ? Padding(
                      padding: EdgeInsets.only(
                        top: 4,
                        left: widget.alignEnd ? 0 : 46,
                        right: widget.alignEnd ? 46 : 0,
                      ),
                      child: Text(
                        widget.time,
                        style: DunesTypography.sans(
                          fontSize: 11,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFF86909C),
                          ),
                          context: context,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class NovaC4QuickActions extends StatelessWidget {
  const NovaC4QuickActions({
    super.key,
    required this.onCamera,
    required this.onAlbum,
    required this.onOpenMeeting,
    required this.onMeetingPrd,
    this.enabled = true,
  });

  final VoidCallback onCamera;
  final VoidCallback onAlbum;
  final VoidCallback onOpenMeeting;
  final VoidCallback onMeetingPrd;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final cells = <_NovaQaCell>[
      _NovaQaCell(
        icon: Icons.photo_camera_outlined,
        label: '拍照',
        onTap: enabled ? onCamera : null,
      ),
      _NovaQaCell(
        icon: Icons.photo_library_outlined,
        label: '图片',
        onTap: enabled ? onAlbum : null,
      ),
      _NovaQaCell(
        icon: Icons.groups_2_rounded,
        label: '会议纪要',
        onTap: enabled ? onOpenMeeting : null,
      ),
      _NovaQaCell(
        icon: Icons.article_outlined,
        label: 'PRD',
        onTap: enabled ? onMeetingPrd : null,
      ),
    ];
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          border: Border(
            top: BorderSide(
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
          ),
        ),
        child: Row(
          children: cells
              .map(
                (c) => Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: c.onTap,
                    child: SizedBox(
                      height: 46,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            c.icon,
                            size: 18,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            c.label,
                            style: DunesTypography.sans(
                              fontSize: 9.5,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

/// 桌面回车发送：Enter 会先变成换行，这里在按键仍按住时把末尾换行收回并发送。
/// Shift+Enter 保留换行。输入法组字过程中不发送。
String? novaStripDesktopEnter(
  String text, {
  required bool enterDown,
  required bool shiftDown,
  required bool composing,
}) {
  if (!enterDown || shiftDown || composing) return null;
  if (!text.endsWith('\n')) return null;
  return text.substring(0, text.length - 1);
}

String novaCapabilityLabel(NovaPersonalCapability? capability) {
  switch (capability) {
    case NovaPersonalCapability.tasks:
      return '任务';
    case NovaPersonalCapability.lighthouse:
      return '灯塔';
    case null:
      return '通用';
  }
}

class _CapabilityPick {
  const _CapabilityPick(this.value);
  final NovaPersonalCapability? value;
}

class _NovaCapabilitySwitch extends StatelessWidget {
  const _NovaCapabilitySwitch({
    required this.capability,
    required this.onChanged,
  });

  final NovaPersonalCapability? capability;
  final ValueChanged<NovaPersonalCapability?>? onChanged;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject();
    final overlay = Navigator.of(context).overlay?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || overlay is! RenderBox) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final picked = await showGeneralDialog<_CapabilityPick>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭功能菜单',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialogContext, _, _) {
        return _NovaCapabilityMenu(
          anchor: origin,
          anchorSize: box.size,
          overlaySize: overlay.size,
          current: capability,
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
            alignment: Alignment.bottomLeft,
            child: child,
          ),
        );
      },
    );
    if (picked == null) return;
    onChanged?.call(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final active = capability != null;
    final color = active
        ? const Color(0xFF6E5AA8)
        : DunesColors.resolve(context, const Color(0xFF4E5969));
    return Tooltip(
      message: '切换功能',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onChanged == null ? null : () => _open(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  novaCapabilityLabel(capability),
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: color,
                    context: context,
                  ),
                ),
                Icon(Icons.expand_more_rounded, size: 16, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NovaCapabilityMenu extends StatelessWidget {
  const _NovaCapabilityMenu({
    required this.anchor,
    required this.anchorSize,
    required this.overlaySize,
    required this.current,
  });

  final Offset anchor;
  final Size anchorSize;
  final Size overlaySize;
  final NovaPersonalCapability? current;

  @override
  Widget build(BuildContext context) {
    const width = 176.0;
    const height = 132.0;
    var left = anchor.dx;
    var top = anchor.dy - height - 8;
    if (left + width > overlaySize.width - 12) {
      left = overlaySize.width - width - 12;
    }
    if (left < 12) left = 12;
    if (top < 12) top = anchor.dy + anchorSize.height + 8;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? const Color(0xE62C2C2E) : const Color(0xF2F7F7F8);
    final ink = dark ? Colors.white : const Color(0xFF1C1C1E);
    final line = dark ? const Color(0x22FFFFFF) : const Color(0x14000000);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: width,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x24000000),
                  blurRadius: 28,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: fill,
                    border: Border.all(color: line),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _row(context, null, '通用', ink, line),
                      _row(
                        context,
                        NovaPersonalCapability.tasks,
                        '任务',
                        ink,
                        line,
                      ),
                      _row(
                        context,
                        NovaPersonalCapability.lighthouse,
                        '灯塔',
                        ink,
                        line,
                        last: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    NovaPersonalCapability? value,
    String label,
    Color ink,
    Color line, {
    bool last = false,
  }) {
    final selected = current == value;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => Navigator.of(context).pop(_CapabilityPick(value)),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: line, width: 0.6)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: DunesTypography.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: ink,
                    context: context,
                  ),
                ),
              ),
              if (selected) Icon(Icons.check_rounded, size: 18, color: ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _NovaComposerField extends StatefulWidget {
  const _NovaComposerField({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.locked,
    required this.hintText,
    required this.onInputFocused,
    required this.onSend,
    this.onPasteClipboard,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool locked;
  final String hintText;
  final VoidCallback onInputFocused;
  final VoidCallback onSend;
  final VoidCallback? onPasteClipboard;

  @override
  State<_NovaComposerField> createState() => _NovaComposerFieldState();
}

class _NovaComposerFieldState extends State<_NovaComposerField> {
  DateTime? _sentAt;
  var _rewriting = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant _NovaComposerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_onText);
    widget.controller.addListener(_onText);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    if (_rewriting || widget.locked || !isDesktopCommOnly) return;
    if (!widget.focusNode.hasFocus) return;
    final value = widget.controller.value;
    final composing = value.composing.isValid && !value.composing.isCollapsed;
    final next = novaStripDesktopEnter(
      value.text,
      enterDown: HardwareKeyboard.instance.logicalKeysPressed.contains(
        LogicalKeyboardKey.enter,
      ),
      shiftDown: HardwareKeyboard.instance.isShiftPressed,
      composing: composing,
    );
    if (next == null) return;
    _rewriting = true;
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _rewriting = false;
    _send();
  }

  void _send() {
    final now = DateTime.now();
    if (_sentAt != null &&
        now.difference(_sentAt!) < const Duration(milliseconds: 400)) {
      return;
    }
    _sentAt = now;
    widget.onSend();
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      minLines: 1,
      maxLines: 4,
      textInputAction: isDesktopCommOnly
          ? TextInputAction.send
          : TextInputAction.newline,
      onTap: widget.onInputFocused,
      onSubmitted: widget.locked ? null : (_) => _send(),
      style: DunesTypography.sans(
        fontSize: 14.5,
        color: DunesColors.resolve(context, const Color(0xFF1D2129)),
        context: context,
      ),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        hintText: widget.hintText,
        hintStyle: DunesTypography.sans(
          fontSize: 14,
          color: DunesColors.resolve(context, const Color(0xFF86909C)),
          context: context,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
      ),
    );
    if (widget.onPasteClipboard == null) return field;
    return Focus(
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.keyV &&
            (HardwareKeyboard.instance.isControlPressed ||
                HardwareKeyboard.instance.isMetaPressed)) {
          widget.onPasteClipboard?.call();
        }
        return KeyEventResult.ignored;
      },
      child: field,
    );
  }
}

/// NOVA 专用输入栏。布局与 AI 助手的双层输入面板一致，交互仍由页面传入。
class NovaC4InputBar extends StatelessWidget {
  const NovaC4InputBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.voiceMode,
    required this.sending,
    required this.enabled,
    required this.hintText,
    required this.modelLabel,
    required this.quickActionsOpen,
    required this.onToggleVoice,
    required this.onSend,
    required this.onPickModel,
    required this.onInputFocused,
    required this.onToggleQuickActions,
    this.onStop,
    this.onAttach,
    this.onCamera,
    this.onAlbum,
    this.onOpenMeeting,
    this.onMeetingPrd,
    this.onOpenKb,
    this.onPickSkill,
    this.skillActive = false,
    this.onVoiceCall,
    this.onNewChat,
    this.onHistory,
    this.voiceCallBlocked = false,
    this.recording = false,
    this.recordWillCancel = false,
    this.recordDurationMs = 0,
    this.onVoiceHoldStart,
    this.onVoiceHoldMove,
    this.onVoiceHoldEnd,
    this.onVoiceHoldCancel,
    this.capability,
    this.onCapabilityChanged,
    this.hasAttachments = false,
    this.onPasteClipboard,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool voiceMode;
  final bool sending;
  final bool enabled;
  final String hintText;
  final String modelLabel;
  final bool quickActionsOpen;
  final VoidCallback onToggleVoice;
  final VoidCallback onSend;
  final VoidCallback onPickModel;
  final VoidCallback onInputFocused;
  final VoidCallback onToggleQuickActions;
  final VoidCallback? onStop;
  final VoidCallback? onAttach;
  final VoidCallback? onCamera;
  final VoidCallback? onAlbum;
  final VoidCallback? onOpenMeeting;
  final VoidCallback? onMeetingPrd;
  final VoidCallback? onOpenKb;
  final VoidCallback? onPickSkill;
  final bool skillActive;
  final VoidCallback? onVoiceCall;
  final VoidCallback? onNewChat;
  final VoidCallback? onHistory;
  final bool voiceCallBlocked;
  final bool recording;
  final bool recordWillCancel;
  final int recordDurationMs;
  final GestureLongPressStartCallback? onVoiceHoldStart;
  final GestureLongPressMoveUpdateCallback? onVoiceHoldMove;
  final GestureLongPressEndCallback? onVoiceHoldEnd;
  final VoidCallback? onVoiceHoldCancel;
  final NovaPersonalCapability? capability;
  final ValueChanged<NovaPersonalCapability?>? onCapabilityChanged;
  final bool hasAttachments;
  final VoidCallback? onPasteClipboard;

  @override
  Widget build(BuildContext context) {
    final showStop = sending && onStop != null;
    final locked = !enabled || (sending && !showStop);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width > 820;

    return Container(
      color: Colors.transparent,
      padding: EdgeInsets.fromLTRB(
        isWide ? 24 : 14,
        4,
        isWide ? 24 : 14,
        bottomInset > 0 ? bottomInset + 6 : (isWide ? 14 : 10),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isWide ? 820 : double.infinity,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 悬浮圆角输入卡（聚焦时品牌紫微光描边，PC 与 APP 统一质感）
              ListenableBuilder(
                listenable: focusNode,
                builder: (context, child) {
                  final focused = focusNode.hasFocus;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: focused
                              ? DunesColors.brandPurple.withValues(
                                  alpha: isDark ? 0.24 : 0.14,
                                )
                              : (isDark
                                    ? const Color(0x2A000000)
                                    : const Color(0x10583EA8)),
                          blurRadius: focused ? 22 : 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Container(
                          padding: voiceMode
                              ? const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                )
                              : const EdgeInsets.fromLTRB(12, 8, 10, 8),
                          decoration: BoxDecoration(
                            color: (isDark
                                    ? const Color(0xFF222030)
                                    : Colors.white)
                                .withValues(alpha: isDark ? 0.92 : 0.96),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: focused
                                  ? DunesColors.brandPurple.withValues(
                                      alpha: 0.65,
                                    )
                                  : (isDark
                                        ? Colors.white.withValues(alpha: 0.09)
                                        : const Color(0xFFE5E0F4)),
                              width: focused ? 1.2 : 0.9,
                            ),
                          ),
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
                child: voiceMode
                ? Row(
                    children: [
                      if (_hasQuickActions)
                        _NovaInputIcon(
                          icon: quickActionsOpen
                              ? Icons.close_rounded
                              : Icons.add_rounded,
                          onTap: locked ? null : onToggleQuickActions,
                        ),
                      const SizedBox(width: 6),
                      _NovaCapabilitySwitch(
                        capability: capability,
                        onChanged: locked ? null : onCapabilityChanged,
                      ),
                      _capabilityDivider(context),
                      Expanded(
                        child: _NovaVoiceHoldField(
                          locked: locked,
                          recording: recording,
                          recordWillCancel: recordWillCancel,
                          recordDurationMs: recordDurationMs,
                          onLongPressStart: onVoiceHoldStart,
                          onLongPressMoveUpdate: onVoiceHoldMove,
                          onLongPressEnd: onVoiceHoldEnd,
                          onLongPressCancel: onVoiceHoldCancel,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _NovaInputIcon(
                        icon: Icons.keyboard_outlined,
                        onTap: onToggleVoice,
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 第一行：全宽输入区，手机端不再被左侧按钮挤压
                      _NovaComposerField(
                        controller: controller,
                        focusNode: focusNode,
                        // 生成中仍可输入下一句；保持焦点，移动端键盘不会被收起。
                        enabled: enabled,
                        locked: locked,
                        hintText: hintText,
                        onInputFocused: onInputFocused,
                        onSend: onSend,
                        onPasteClipboard: onPasteClipboard,
                      ),
                      const SizedBox(height: 6),
                      // 第二行：轻量高频胶囊 + 更多(+) / 发送按钮
                      Row(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _NovaCapabilitySwitch(
                                    capability: capability,
                                    onChanged: locked
                                        ? null
                                        : onCapabilityChanged,
                                  ),
                                  if (onOpenKb != null) ...[
                                    const SizedBox(width: 6),
                                    _NovaToolbarChip(
                                      icon: Icons.menu_book_rounded,
                                      label: '知识库',
                                      onTap: locked ? null : onOpenKb,
                                    ),
                                  ],
                                  if (onOpenMeeting != null) ...[
                                    const SizedBox(width: 6),
                                    _NovaToolbarChip(
                                      icon: Icons.groups_2_rounded,
                                      label: '会议',
                                      onTap: locked ? null : onOpenMeeting,
                                    ),
                                  ],
                                  if (onPickSkill != null) ...[
                                    const SizedBox(width: 6),
                                    _NovaToolbarChip(
                                      icon: Icons.slideshow_rounded,
                                      label: 'PPT技能',
                                      active: skillActive,
                                      onTap: locked ? null : onPickSkill,
                                    ),
                                  ],
                                  if (onNewChat != null) ...[
                                    const SizedBox(width: 6),
                                    _NovaToolbarChip(
                                      icon: Icons.add_comment_outlined,
                                      label: '新对话',
                                      onTap: locked ? null : onNewChat,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          if (_hasQuickActions) ...[
                            const SizedBox(width: 6),
                            _NovaInputIcon(
                              icon: quickActionsOpen
                                  ? Icons.close_rounded
                                  : Icons.add_rounded,
                              onTap: locked ? null : onToggleQuickActions,
                            ),
                          ],
                          const SizedBox(width: 6),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: controller,
                            builder: (context, value, _) {
                              final canSend =
                                  value.text.trim().isNotEmpty ||
                                  hasAttachments;
                              return _NovaInputIcon(
                                icon: showStop
                                    ? Icons.stop_rounded
                                    : canSend
                                    ? Icons.arrow_upward_rounded
                                    : Icons.graphic_eq_rounded,
                                onTap: showStop
                                    ? onStop
                                    : (locked
                                          ? null
                                          : (canSend ? onSend : onToggleVoice)),
                                filled: showStop || canSend,
                                accentBlue: canSend && !showStop,
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
              ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: quickActionsOpen && !voiceMode
                ? _NovaMoreGrid(
                    onAttach: onAttach,
                    onCamera: onCamera,
                    onAlbum: onAlbum,
                    onMeetingPrd: onMeetingPrd,
                    onVoiceCall: voiceCallBlocked ? null : onVoiceCall,
                    onHistory: onHistory,
                    onPickModel: onPickModel,
                    modelLabel: modelLabel,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
        ),
      ),
    );
  }

  Widget _capabilityDivider(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        width: 1,
        height: 16,
        child: ColoredBox(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE4E6EE),
            role: DunesColorRole.border,
          ),
        ),
      ),
    );
  }

  bool get _hasQuickActions =>
      onAttach != null ||
      onCamera != null ||
      onAlbum != null ||
      onOpenMeeting != null ||
      onMeetingPrd != null ||
      onOpenKb != null ||
      onVoiceCall != null ||
      onNewChat != null ||
      onHistory != null;
}

class _NovaShortcutItem {
  const _NovaShortcutItem({
    required this.icon,
    required this.label,
    this.color,
    this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback? onTap;
  final bool active;
}

class _NovaToolbarChip extends StatelessWidget {
  const _NovaToolbarChip({
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onTap != null;
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final bg = active
        ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : (isDark
              ? Colors.white.withValues(alpha: 0.06)
              : const Color(0xFFF4F4F7));
    final fg = active
        ? accent
        : DunesColors.resolve(context, DunesColors.text2);

    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(14),
              border: active
                  ? Border.all(color: accent.withValues(alpha: 0.35), width: 0.8)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13.5, color: fg),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NovaCircleAction extends StatefulWidget {
  const _NovaCircleAction({
    required this.icon,
    required this.label,
    this.color,
    this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback? onTap;
  final bool active;

  @override
  State<_NovaCircleAction> createState() => _NovaCircleActionState();
}

class _NovaCircleActionState extends State<_NovaCircleAction> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onTap != null;
    final baseColor = DunesColors.resolve(
      context,
      widget.color ?? DunesColors.brandPurple,
    );

    return Opacity(
      opacity: enabled ? 1.0 : 0.48,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  widget.onTap!();
                },
          onHighlightChanged: (v) {
            if (_pressed != v) setState(() => _pressed = v);
          },
          borderRadius: BorderRadius.circular(16),
          hoverColor: Colors.transparent,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: _pressed ? 0.92 : 1.0,
                  duration: const Duration(milliseconds: 110),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: baseColor.withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: baseColor.withValues(
                          alpha: widget.active ? 0.45 : (isDark ? 0.22 : 0.14),
                        ),
                        width: widget.active ? 1.2 : 0.8,
                      ),
                    ),
                    child: Icon(widget.icon, size: 21, color: baseColor),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    fontWeight: widget.active
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: widget.active
                        ? DunesColors.resolve(context, DunesColors.brandPurple)
                        : DunesColors.resolve(context, DunesColors.text2),
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NovaMoreGrid extends StatelessWidget {
  const _NovaMoreGrid({
    this.onAttach,
    this.onCamera,
    this.onAlbum,
    this.onMeetingPrd,
    this.onVoiceCall,
    this.onHistory,
    this.onPickModel,
    this.modelLabel = '',
  });

  final VoidCallback? onAttach;
  final VoidCallback? onCamera;
  final VoidCallback? onAlbum;
  final VoidCallback? onMeetingPrd;
  final VoidCallback? onVoiceCall;
  final VoidCallback? onHistory;
  final VoidCallback? onPickModel;
  final String modelLabel;

  @override
  Widget build(BuildContext context) {
    final actions = <_NovaShortcutItem>[
      if (onCamera != null)
        _NovaShortcutItem(
          icon: Icons.photo_camera_rounded,
          label: '拍照',
          color: DunesColors.blue,
          onTap: onCamera,
        ),
      if (onAlbum != null)
        _NovaShortcutItem(
          icon: Icons.photo_library_rounded,
          label: '图片',
          color: DunesColors.green,
          onTap: onAlbum,
        ),
      if (onAttach != null)
        _NovaShortcutItem(
          icon: Icons.attach_file_rounded,
          label: '文件',
          color: DunesColors.amber,
          onTap: onAttach,
        ),
      if (onMeetingPrd != null)
        _NovaShortcutItem(
          icon: Icons.article_rounded,
          label: 'PRD',
          color: DunesColors.brandPurple,
          onTap: onMeetingPrd,
        ),
      if (onVoiceCall != null)
        _NovaShortcutItem(
          icon: Icons.phone_in_talk_rounded,
          label: '电话',
          color: DunesColors.green,
          onTap: onVoiceCall,
        ),
      if (onHistory != null)
        _NovaShortcutItem(
          icon: Icons.history_rounded,
          label: '历史',
          color: DunesColors.accent,
          onTap: onHistory,
        ),
      if (onPickModel != null)
        _NovaShortcutItem(
          icon: Icons.auto_awesome_rounded,
          label: modelLabel.trim().isEmpty ? '模型' : modelLabel,
          color: DunesColors.pink,
          onTap: onPickModel,
        ),
    ];

    if (actions.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Wrap(
        alignment: WrapAlignment.start,
        runSpacing: 6,
        children: [
          for (final action in actions)
            SizedBox(
              width: MediaQuery.sizeOf(context).width < 420
                  ? (MediaQuery.sizeOf(context).width - 28) / 4
                  : 88,
              child: _NovaCircleAction(
                icon: action.icon,
                label: action.label,
                color: action.color,
                onTap: action.onTap,
              ),
            ),
        ],
      ),
    );
  }
}

class _NovaModelChip extends StatelessWidget {
  const _NovaModelChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              const Color(0xFFF5F1FB),
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                const Color(0xFFDFD4F0),
                role: DunesColorRole.border,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 13,
                color: DunesColors.resolveNullable(context, Color(0xFF7E64BD)),
              ),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 142),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFF553B96),
                    ),
                    context: context,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NovaInputIcon extends StatelessWidget {
  const _NovaInputIcon({
    required this.icon,
    required this.onTap,
    this.filled = false,
    this.accentBlue = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  final bool accentBlue;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          width: filled ? 32 : 30,
          height: filled ? 32 : 30,
          decoration: BoxDecoration(
            color: filled
                ? (accentBlue
                      ? DunesColors.resolve(
                          context,
                          DunesColors.brandPurple,
                          role: DunesColorRole.surface,
                        )
                      : DunesColors.resolve(
                          context,
                          DunesColors.text2,
                          role: DunesColorRole.surface,
                        ))
                : DunesColors.resolve(
                    context,
                    const Color(0xFFF2F2F7),
                    role: DunesColorRole.surface,
                  ),
            shape: BoxShape.circle,
            boxShadow: filled
                ? [
                    BoxShadow(
                      color: DunesColors.brandPurple.withValues(alpha: 0.22),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Icon(
            icon,
            size: filled ? 18 : 17,
            color: filled
                ? DunesColors.resolve(context, Colors.white)
                : DunesColors.resolve(context, DunesColors.text2),
          ),
        ),
      ),
    );
  }
}

class _NovaVoiceHoldField extends StatelessWidget {
  const _NovaVoiceHoldField({
    required this.locked,
    required this.recording,
    required this.recordWillCancel,
    required this.recordDurationMs,
    this.onLongPressStart,
    this.onLongPressMoveUpdate,
    this.onLongPressEnd,
    this.onLongPressCancel,
  });

  final bool locked;
  final bool recording;
  final bool recordWillCancel;
  final int recordDurationMs;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMoveUpdate;
  final GestureLongPressEndCallback? onLongPressEnd;
  final VoidCallback? onLongPressCancel;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPressStart: locked ? null : onLongPressStart,
      onLongPressMoveUpdate: locked ? null : onLongPressMoveUpdate,
      onLongPressEnd: locked ? null : onLongPressEnd,
      onLongPressCancel: locked ? null : onLongPressCancel,
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: recording
              ? (recordWillCancel
                    ? DunesColors.resolve(
                        context,
                        DunesColors.coral,
                        role: DunesColorRole.surface,
                      )
                    : DunesColors.resolve(
                        context,
                        const Color(0xFF2E75FF),
                        role: DunesColorRole.surface,
                      ))
              : DunesColors.resolve(
                  context,
                  const Color(0xFFF3F7FF),
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(23),
          border: Border.all(
            color: recording
                ? Colors.transparent
                : DunesColors.resolve(
                    context,
                    const Color(0xFFD6E4FF),
                    role: DunesColorRole.border,
                  ),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!recording) ...[
              Icon(
                Icons.mic_none_rounded,
                size: 20,
                color: DunesColors.resolveNullable(context, Color(0xFF2E75FF)),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              recording
                  ? (recordWillCancel
                        ? '松开取消'
                        : '松开发送 ${(recordDurationMs / 1000).toStringAsFixed(1)}s')
                  : '按住说话',
              style: DunesTypography.sans(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: recording
                    ? DunesColors.resolve(context, Colors.white)
                    : DunesColors.resolve(context, const Color(0xFF2E75FF)),
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NovaQaCell {
  const _NovaQaCell({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
}
