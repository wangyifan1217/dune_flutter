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
        '只看这个月已到期的任务。按时完成率和完成率分别按任务权重计算，再按岗位比例合成分数。',
        [
          '在千机任务页点「新建任务」，选择负责人和结束时间。',
          '「通讯」→「任务助手」→「进入任务」。打开任务后点「更新进度」，办结时点「标记完成」。',
        ],
        '任务创建人维护负责人和结束时间，任务负责人更新进度并办结。系统按千机记录的任务权重计分。',
      ),
      Tag4DimensionKind.collaboration => (
        '看两项是否及时。审批分到你以后 24 小时内处理，工作群里需要回复的 @ 在 15 分钟内引用回复。两项及时率按岗位比例合成。',
        ['「我的」→「待我审批」，打开单据点「通过」或「驳回」。', '「通讯」→ 对应工作群，在 @ 你的消息下点「回复此条」，再点「发送」。'],
        '审批人处理单据，被 @ 的同事回复。系统记录处理和回复时间。',
      ),
      Tag4DimensionKind.knowledge => (
        '看这个月上传成功的文档，有多少被其他同事在知识库问答里引用。既看被引用的比例，也看是否达到当月目标。同一份文档只算一次。',
        ['「我的」→「知识库」→「上传文档」，等文档可以检索。', '同事在知识库助手输入问题后点「发送」，回答实际引用文档时，系统才记录。'],
        '文档作者或知识库维护人上传和更新文档，成绩记在上传人名下。其他同事正常提问，引用由系统记录。',
      ),
      Tag4DimensionKind.ai => (
        '每天最多记 1 个小饕使用日，每类 AI 产出最多记 2 份。使用天数和产出分别与当月目标比，再按岗位比例合成。',
        [
          '在「小饕」提问并点「发送」，收到有效回复才计入。有效语音通话也会计入。',
          '「我的」→「会议纪要」→「上传录音」，再点「开始转写并生成纪要」。',
          '「通讯」→「智能总结」→「新建总结」，选会话后点「开始总结」。',
          '在知识库助手提问后点「发送」，有来源引用的回答才计入。',
        ],
        '使用人发起对话和总结，会议记录人生成纪要。AI 周报取报表服务中已提交的记录，由周报作者或报表负责人核对。桌面的「周报汇报」保存在千机。',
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
              const Text('本月用到的数字和比例，在「查看计算依据」里。'),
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
