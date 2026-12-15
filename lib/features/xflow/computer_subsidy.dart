import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../chat/file_download.dart' as file_dl;
import '../shell/dunes_toast.dart';
import 'xflow_service.dart';

const computerKey = 'hr-computer-subsidy';
const computerVersion = '2026-11';

void updateComputerAmounts(Map<String, dynamic> values, {DateTime? now}) {
  for (final key in ['usedMonths', 'eligibleAmount', 'monthlySubsidy']) {
    values.remove(key);
  }
  final date = DateTime.tryParse('${values['purchaseDate']}');
  final raw = '${values['invoiceAmount']}'.trim();
  final cap = const {
    '非研发': 800000,
    '产业研发': 1000000,
    'AI研发': 1500000,
  }[values['postCategory']];
  if (date == null ||
      cap == null ||
      !RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(raw))
    return;
  final parts = raw.split('.');
  final fen =
      int.parse(parts.first) * 100 +
      (parts.length > 1 ? int.parse(parts.last.padRight(2, '0')) : 0);
  final today = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 8));
  final used = (today.year - date.year) * 12 + today.month - date.month;
  if (used < 0 || fen <= 0) return;
  final total = (fen.clamp(0, cap) * (36 - used.clamp(0, 36)) + 18) ~/ 36;
  values['usedMonths'] = used.clamp(0, 36);
  values['eligibleAmount'] = (total / 100).toStringAsFixed(2);
  values['monthlySubsidy'] = (((total + 18) ~/ 36) / 100).toStringAsFixed(2);
}

class ComputerCommitment extends StatelessWidget {
  const ComputerCommitment({
    super.key,
    required this.service,
    required this.value,
    this.onChanged,
  });
  final XflowService service;
  final dynamic value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '信息安全管理及合规使用承诺书',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      TextButton.icon(
        icon: const Icon(Icons.download_outlined),
        label: const Text('下载承诺书原件（Word）'),
        onPressed: () async {
          try {
            final file = await service.downloadConfiguredFile(
              path: '/hr/computer-subsidies/commitment',
              fileName: '员工自购电脑补贴信息安全承诺书.docx',
            );
            final path = await file_dl.saveBytesAsFile(
              file.bytes,
              file.fileName,
            );
            if (!context.mounted) return;
            if (kIsWeb) {
              showDunesToast(context, '已开始下载承诺书');
              return;
            }
            if (path == null || path.isEmpty) {
              showDunesToast(context, '未能保存承诺书，请重新下载');
              return;
            }
            await file_dl.openLocalFile(path);
          } catch (_) {
            if (context.mounted)
              showDunesToast(context, '承诺书下载或打开失败，请检查下载目录后重试');
          }
        },
      ),
      if (onChanged != null)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('我已阅读并同意遵守上述承诺书'),
          value: value == computerVersion,
          onChanged: (v) => onChanged!(v == true ? computerVersion : ''),
        )
      else
        Text(value == computerVersion ? '已阅读确认 · 2026 年 11 月版' : '未确认'),
    ],
  );
}

Future<List<String>?> confirmComputerChecks(
  BuildContext context,
  XflowService service,
  int todoID,
) async {
  final result = await service.computerChecks(todoID);
  final items = List<String>.from(result['checks'] as List);
  if (!context.mounted || items.isEmpty) return null;
  final checked = <String>{};
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) => AlertDialog(
        title: const Text('本环节核对确认'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in items)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(item),
                  value: checked.contains(item),
                  onChanged: (v) => refresh(() {
                    if (v == true) {
                      checked.add(item);
                    } else {
                      checked.remove(item);
                    }
                  }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('返回'),
          ),
          FilledButton(
            onPressed: checked.length == items.length
                ? () => Navigator.pop(ctx, items)
                : null,
            child: const Text('确认并通过'),
          ),
        ],
      ),
    ),
  );
}

class ComputerBalance extends StatefulWidget {
  const ComputerBalance({super.key, required this.service});
  final XflowService service;
  @override
  State<ComputerBalance> createState() => _ComputerBalanceState();
}

class _ComputerBalanceState extends State<ComputerBalance> {
  late final balance = widget.service.computerBalance();
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: balance,
    builder: (context, snapshot) {
      final data = snapshot.data;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          data == null
              ? (snapshot.hasError ? '电脑补贴额度暂时无法读取，提交时将重新核验' : '查询本月电脑补贴额度…')
              : '${data['month']} 电脑补贴 · 可报销 ${data['available']} 元 / 月额度 ${data['limit']} 元\n在费用明细中选择“电脑补贴”，其他费用不占用此额度。',
        ),
      );
    },
  );
}
