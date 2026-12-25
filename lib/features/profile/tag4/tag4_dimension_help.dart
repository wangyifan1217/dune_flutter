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
        '按近 30 / 60 / 90 天滚动统计，支持「千机任务 + 业务提案」双轨计分：有千机任务的岗位按完成率 55% + 阶梯按时 35%（按期 100%、超期 48h 内 75%、超期办结 50%）+ 活跃推进 10% 计分；无任务的业务部门自动按协作提案 SLA 节点（办结率 55% + 有效工作时长按时率 45%）计分；两者皆有时双轨合并。跨月推进无到期任务享 65–90 分过程激励。',
        [
          '产研/交付岗：在千机任务页推进并按期办结任务，推进中及时点「更新进度」或提交日报。',
          '业务/市场/财务岗：及时推进名下业务提案的填报、板块复核与终审节点，避免 SLA 超期。',
        ],
        '任务负责人维护进度与按期办结，业务提案各环节负责人按 SLA 时限推进并完成节点。',
      ),
      Tag4DimensionKind.collaboration => (
        '按近 30 / 60 / 90 天滚动统计，采用工作日 09:00–19:00 计时（自动扣除周末与深夜非工作时段）：审批 24 工作小时内满分、48 小时内 80%、办结 65%；工作群 @ 15 分钟内满分、1 小时内 80%、当天回复 65%。未到期事项不扣分。',
        ['「我的」→「待我审批」，打开单据点「通过」或「驳回」。', '「通讯」→ 对应工作群，在 @ 你的消息下点「回复此条」，再点「发送」。'],
        '审批人处理单据，被 @ 的同事引用回复。系统自动扣除周末与非工作时段计算响应时长。',
      ),
      Tag4DimensionKind.knowledge => (
        '按近 30 / 60 / 90 天滚动统计：上传已索引文档享 60% 基础激励（新文档冷启动保底，不会因刚起步拉低综合分）；名下文档（含历史文档）被其他同事阅读、收藏或 AI 问答引用再叠加 40% 冲满分（近 30/60/90 天目标分别为 3 / 5 / 7）。',
        ['「我的」→「知识库」→「上传文档」，等文档完成索引即可计入上传基础分。', '把好文档分享给同事阅读、收藏，或在知识库/Turtle 里引用，即可叠加复用进阶分。'],
        '文档作者负责上传与维护干货，成绩记在上传人名下；历史精品文档只要近期持续被他人使用同样计分。',
      ),
      Tag4DimensionKind.ai => (
        '按近 30 / 60 / 90 天滚动统计：日常 AI 使用天数占 35%（Turtle 工作台、千机 AI、本地 AI 工具 ChatGPT / Antigravity / DeepSeek Harness 跨端去重，近 30/60/90 天目标 5/9/12 天）；可核验 AI 产出占 65%（Turtle 深度分析与成稿、会议纪要、AI 周报、群聊摘要、知识库引用问答、本地 AI 成果任选组合，起步享保底激励不拉低综合分）。',
        [
          '在「Turtle 工作台」进行日常对话、检索业务数据或生成 PPT/文档/表格，自动累计活跃天数与产出。',
          '点「接入本地 AI（MCP）」一键复制配置给 ChatGPT / Antigravity / DeepSeek Harness，完成任务后会自动上报工作摘要（不含源码与密钥）。',
          '「我的」→「会议纪要」生成 AI 纪要、「通讯」→「智能总结」生成群摘要、在知识库提问或提交 AI 周报，均可直接累计 AI 产出。',
        ],
        '深用 Turtle 或任意常用 AI 场景即可拿高分，多场景叠加轻松冲 95–100 分。',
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
