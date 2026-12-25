import 'package:flutter/material.dart';

/// Interactive Pro Mode card for the "先共创打磨（Brainstorm/Plan）→ 确认再生成（Execute）"
/// workflow. Displays the drafted outline + verified data sources, allows unlimited
/// lightweight refinement rounds, and only launches heavy rendering once confirmed.
class TurtleProPlanApprovalCard extends StatefulWidget {
  const TurtleProPlanApprovalCard({
    super.key,
    required this.planVersion,
    required this.planText,
    required this.onRevise,
    required this.onConfirm,
    required this.onCancel,
    this.busy = false,
  });

  final int planVersion;
  final String planText;
  final Future<void> Function(String feedback) onRevise;
  final Future<void> Function() onConfirm;
  final Future<void> Function() onCancel;
  final bool busy;

  @override
  State<TurtleProPlanApprovalCard> createState() =>
      _TurtleProPlanApprovalCardState();
}

class _TurtleProPlanApprovalCardState extends State<TurtleProPlanApprovalCard> {
  final TextEditingController _feedbackCtrl = TextEditingController();

  @override
  void dispose() {
    _feedbackCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitRevise() async {
    final text = _feedbackCtrl.text.trim();
    if (text.isEmpty || widget.busy) return;
    await widget.onRevise(text);
    if (mounted) _feedbackCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.primary.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '方案共创与大纲确认 · 第 ${widget.planVersion} 版',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '待确认',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: SingleChildScrollView(
                child: SelectableText(
                  widget.planText,
                  style: const TextStyle(fontSize: 13, height: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _feedbackCtrl,
                    enabled: !widget.busy,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '输入修改意见继续打磨大纲（如：第4页合并、文件名叫…）',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _submitRevise(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: widget.busy ? null : _submitRevise,
                  child: const Text('继续打磨'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: widget.busy ? null : widget.onCancel,
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: widget.busy ? null : widget.onConfirm,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('确认方案，开始生成'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
