import 'package:flutter/material.dart';

import 'tag4_models.dart';

class Tag4DimensionHelpButton extends StatelessWidget {
  const Tag4DimensionHelpButton({required this.dimension, super.key});

  final Tag4DimensionScore dimension;

  @override
  Widget build(BuildContext context) {
    final kind = dimension.kind;
    if (kind == null) return const SizedBox.shrink();
    return Tooltip(
      message: '${dimension.name}怎么算、去哪里维护',
      child: TextButton.icon(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) =>
              _DimensionHelpDialog(dimension: dimension, kind: kind),
        ),
        icon: const Icon(Icons.info_outline_rounded, size: 16),
        label: const Text('怎么算'),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _DimensionHelpDialog extends StatelessWidget {
  const _DimensionHelpDialog({required this.dimension, required this.kind});

  final Tag4DimensionScore dimension;
  final Tag4DimensionKind kind;

  @override
  Widget build(BuildContext context) {
    final (calculation, paths, owners) = switch (kind) {
      Tag4DimensionKind.task => (
        '按近 30 / 60 / 90 天滚动统计。完成率占 55%，阶梯按时占 35%（按期 100%、超期 48 小时内 75%、超期办结 50%），窗口内有更新进度或日报加 10%。无到期任务但持续更新进度可获最高 80 分过程激励。',
        [
          '在千机任务页点「新建任务」，选择负责人和结束时间。',
          '「通讯」→「任务助手」→「进入任务」。推进中记得点「更新进度」，完成后及时点「标记完成」。',
        ],
        '任务创建人维护负责人和结束时间，任务负责人更新进度并按期办结。单任务权重范围 1–5。',
      ),
      Tag4DimensionKind.collaboration => (
        '按近 30 / 60 / 90 天滚动统计，采用阶梯容错计分：审批 24 小时内满分、48 小时内 80%、窗口内办结 65%；工作群 @ 15 分钟内满分、1 小时内 80%、当天回复 65%。未到期事项不扣分。',
        ['「我的」→「待我审批」，打开单据点「通过」或「驳回」。', '「通讯」→ 对应工作群，在 @ 你的消息下点「回复此条」，再点「发送」。'],
        '审批人处理单据，被 @ 的同事引用回复。系统自动记录分配、处理和回复时间。',
      ),
      Tag4DimensionKind.knowledge => (
        '按近 30 / 60 / 90 天滚动统计：上传已索引文档先享 60 分基础激励（近 30 天 1 篇 40 分、2 篇 52 分、3 篇拿满 60 分）；名下文档（含历史文档）被其他同事阅读、收藏或 AI 问答引用再叠加 40 分冲满分（近 30 天 3 次拿满；60/90 天目标分别为 5 / 7）。',
        ['「我的」→「知识库」→「上传文档」，等文档完成索引即可计入上传基础分。', '把好文档分享给同事阅读、收藏，或在知识库助手里提问引用，即可叠加复用进阶分。'],
        '文档作者负责上传与维护干货，成绩记在上传人名下；历史精品文档只要近期持续被他人使用同样计分。',
      ),
      Tag4DimensionKind.ai => (
        '按近 30 / 60 / 90 天滚动统计：日常 AI 使用天数占 35%（小饕对话/语音、千机 AI 问答、本地 AI 工具 ChatGPT / Antigravity / DeepSeek Harness 均计入，近 30/60/90 天目标 5/9/12 天）；可核验 AI 产出占 65%（会议纪要、AI 周报、群聊摘要、知识库引用问答、本地 AI 成果任选组合，近 30/60/90 天目标及单类封顶均为 4/7/10 份）。',
        [
          '在「小饕」对话或语音通话，或在千机中使用 AI 助手，每天都会累计使用天数。',
          '点「接入本地 AI（MCP）」一键复制配置给 ChatGPT / Antigravity / DeepSeek Harness，完成任务后会自动上报工作摘要（不含源码与密钥）。',
          '「我的」→「会议纪要」生成 AI 纪要、「通讯」→「智能总结」生成群摘要、在知识库助手提问或提交 AI 周报，均可直接累计 AI 产出。',
        ],
        '深用任意 1 个常用 AI 场景即可拿高分，多场景叠加轻松冲 95–100 分。',
      ),
    };
    final heading = Theme.of(context).textTheme.titleSmall;
    return AlertDialog(
      scrollable: true,
      title: Text('${dimension.name}怎么算？'),
      content: SizedBox(
        width: 448,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(calculation),
            if (dimension.evidence.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('当前统计窗口用到的数字和比例，在「查看计算依据」里。'),
            ],
            const SizedBox(height: 16),
            Text('去哪里操作', style: heading),
            const SizedBox(height: 6),
            for (final path in paths)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(path),
              ),
            const SizedBox(height: 8),
            Text('谁负责维护', style: heading),
            const SizedBox(height: 6),
            Text(owners),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('知道了'),
        ),
      ],
    );
  }
}
