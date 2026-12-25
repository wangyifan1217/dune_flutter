import 'package:flutter/material.dart';

const Color _kPlanAccent = Color(0xFF4F46E5);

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A1E2B) : Colors.white;
    final surface = isDark ? const Color(0xFF23283A) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF2E354A) : const Color(0xFFE5EAF2);
    final textPrimary = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final isCompact = MediaQuery.sizeOf(context).width < 460;

    return Card(
      color: bg,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: _kPlanAccent.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: EdgeInsets.all(isCompact ? 12 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome, size: 17, color: _kPlanAccent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '方案大纲确认 · v${widget.planVersion}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: _kPlanAccent.withValues(alpha: isDark ? 0.24 : 0.11),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '待确认',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? const Color(0xFFC7D2FE) : _kPlanAccent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: isCompact ? 220 : 280),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: border),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  widget.planText,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _feedbackCtrl,
                    enabled: !widget.busy,
                    style: TextStyle(fontSize: 12.5, color: textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: surface,
                      hintText: isCompact
                          ? '输入修改意见继续打磨…'
                          : '输入修改意见继续打磨大纲（如：第4页合并、文件名叫…）',
                      hintStyle: TextStyle(fontSize: 12, color: muted),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: border),
                      ),
                    ),
                    onSubmitted: (_) => _submitRevise(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kPlanAccent,
                    side: BorderSide(
                      color: _kPlanAccent.withValues(alpha: 0.45),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: isCompact ? 10 : 12,
                      vertical: 9,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: widget.busy ? null : _submitRevise,
                  child: Text(
                    isCompact ? '打磨' : '继续打磨',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: widget.busy ? null : widget.onCancel,
                    child: const Text('取消'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _kPlanAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: widget.busy ? null : widget.onConfirm,
                    icon: const Icon(Icons.play_arrow_rounded, size: 17),
                    label: const Text(
                      '确认方案，开始生成',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
