import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../shell/dunes_toast.dart';
import 'issue_invoice_todo.dart';
import 'xflow_models.dart';
import 'xflow_service.dart';
import 'task_todo_fields.dart';
import 'xflow_file_open.dart';
import 'xflow_upload_field.dart';

part 'promotion_payment_todo.dart';

const kTaskTodoMaxInvoiceFiles = 6;
const kTaskTodoMaxInvoiceBytes = 20 * 1024 * 1024;

String _taskFieldLabel(
  String key, {
  bool loanWan = false,
  List<XflowTodoFieldDef> defs = const [],
}) {
  final label = taskTodoFieldLabel(key, defs: defs);
  if (label == key) {
    const labels = <String, String>{
      'bankAccountName': '户名',
      'bankName': '开户行',
      'bankAccountNo': '账号',
      'merchantPlatform': '开户平台',
      'merchantNo': '商户号',
      'merchantName': '商户名称',
      'writeOffReason': '无法收回原因',
    };
    final mapped = labels[key] ?? key;
    if (loanWan && (key == 'actualPayAmount' || key == 'repayAmount')) {
      return '$mapped（万）';
    }
    return mapped;
  }
  if (loanWan && (key == 'actualPayAmount' || key == 'repayAmount')) {
    return '$label（万）';
  }
  return label;
}

bool _isLoanRequestItem(XflowProposalItem item) {
  final bt = item.businessType.trim().toUpperCase();
  final key = (item.templateKey ?? '').trim().toLowerCase();
  return bt == 'LOAN_REQUEST' || key == 'loan-request';
}

bool taskTodoIsAdminProcurement(XflowProposalItem item) {
  final key = (item.templateKey ?? '').trim().toLowerCase();
  if (key == 'finance-admin-procurement') return true;
  final text =
      '${item.proposalType ?? ''} ${item.documentKind ?? ''} ${item.title}';
  return text.contains('行政采购');
}

bool taskTodoSkipsPaymentVoucher(XflowProposalItem item) {
  if (taskTodoIsAdminProcurement(item)) return true;
  return _isLoanRequestItem(item) &&
      (item.primaryAction ?? '').trim().toUpperCase() == 'MARK_PAID';
}

List<String> taskTodoCompleteKeys(XflowProposalItem item) {
  final action = item.primaryAction?.toUpperCase();
  final keys = <String>{
    ...item.requiredFields,
    for (final def in item.requiredFieldDefs)
      if (def.isUpload) def.key,
  };
  keys.remove('verifyResult');
  if (taskTodoSkipsPaymentVoucher(item)) keys.remove('paymentVoucher');
  if (action == 'UPLOAD_INVOICE') {
    keys.remove('invoiceFiles');
    keys.add('returnedInvoice');
  }
  return keys.toList();
}

class TaskTodoConfirmCopy {
  const TaskTodoConfirmCopy({
    required this.title,
    required this.body,
    required this.okText,
    required this.needComment,
    this.danger = false,
  });

  final String title;
  final String body;
  final String okText;
  final bool needComment;
  final bool danger;
}

bool taskTodoNeedsInvoiceFiles(String action) {
  final key = action.toUpperCase();
  return key == 'ISSUE_INVOICE' || key == 'UPLOAD_INVOICE';
}

bool taskTodoIsInvoiceOcrName(String fileName) {
  final lower = fileName.trim().toLowerCase();
  return lower.endsWith('.pdf') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png');
}

const _kReturnedInvoiceTargetKeys = <String>[
  'actualPayAmount',
  'paymentAmount',
  'prepaymentAmount',
  'totalAmount',
  'appliedAmount',
  'applyAmount',
  'amount',
];

double taskTodoTargetPaymentAmount(Map<String, dynamic> form) {
  for (final key in _kReturnedInvoiceTargetKeys) {
    var raw = form[key];
    if (raw is Map && raw.containsKey('value')) {
      raw = raw['value'];
    }
    final text = '${raw ?? ''}'.replaceAll(',', '').trim();
    if (text.isEmpty) continue;
    final val = double.tryParse(text);
    if (val != null && val.isFinite && val > 0) {
      return (val * 100).roundToDouble() / 100;
    }
  }
  return 0;
}

class TaskTodoReturnedInvoiceSummary {
  const TaskTodoReturnedInvoiceSummary({
    required this.count,
    required this.recognizedTotal,
    required this.targetAmount,
    required this.remaining,
    required this.unrecognized,
    required this.blocked,
    required this.pending,
    required this.shortfall,
  });

  final int count;
  final double recognizedTotal;
  final double targetAmount;
  final double remaining;
  final int unrecognized;
  final int blocked;
  final int pending;
  final bool shortfall;
}

TaskTodoReturnedInvoiceSummary taskTodoReturnedInvoiceSummary(
  List<Map<String, dynamic>> items, {
  required double targetAmount,
}) {
  final summary = xflowInvoiceSummary(items);
  final targetCents = (targetAmount * 100).round();
  final recognizedCents = (summary.total * 100).round();
  final shortfall = targetCents > 0 && recognizedCents < targetCents;
  final remaining = shortfall ? (targetCents - recognizedCents) / 100.0 : 0.0;
  return TaskTodoReturnedInvoiceSummary(
    count: summary.count,
    recognizedTotal: summary.total,
    targetAmount: targetAmount,
    remaining: remaining,
    unrecognized: summary.unrecognized,
    blocked: summary.blocked,
    pending: summary.pending,
    shortfall: shortfall,
  );
}

TaskTodoConfirmCopy taskTodoConfirmCopy(
  XflowProposalItem item, {
  bool? verifyPassed,
}) {
  if (verifyPassed == false) {
    return const TaskTodoConfirmCopy(
      title: '确认核验失败？',
      okText: '确认失败并退回补票',
      needComment: true,
      danger: true,
      body:
          '不会退回重审。确认后：\n'
          '1. 本条核验待办关闭\n'
          '2. 发起人收到「补传发票」，审批助手也会通知\n'
          '3. 补传完成后，核验人再次收到「核验发票」\n'
          '请填写失败原因，发起人可在单据详情评论中看到。',
    );
  }
  if (verifyPassed == true) {
    return const TaskTodoConfirmCopy(
      title: '确认核验通过？',
      okText: '确认通过',
      needComment: false,
      body: '请确认销方、购方、金额已核对一致。本条待办关闭，不重审。',
    );
  }
  final action = (item.primaryAction ?? '').toUpperCase();
  final loan = _isLoanRequestItem(item);
  final adminProc = taskTodoIsAdminProcurement(item);
  final body = switch (action) {
    'PAY' =>
      loan
          ? '确认后进入「已付款」待办。完成已付款并填写实付金额后，才会进入资金借调。不重审。'
          : adminProc
          ? '确认后进入「已付款」待办（填实付金额）。不重审。'
          : '确认后进入「已付款」待办（填实付金额，凭证选传）。不重审。',
    'MARK_PAID' =>
      loan
          ? '提交实付金额后进入资金借调，借出金额以实付为准。不重审。'
          : adminProc
          ? '提交实付金额后，按先票/先款进入核验或补票。不重审。'
          : '提交实付金额后（凭证选传），按先票/先款进入核验或补票。不重审。',
    'UPLOAD_INVOICE' => '支持 PDF / JPG / PNG，上传后自动识别金额并与付款金额比对。累计金额 ≥ 付款金额后才流转至审核人核验；不足时暂存并继续留在待办中补传差额。',
    'URGE' => '只会提醒申请人上传发票，并保留申请人的「补传发票」待办。本条催办不办结，回票流程不会因此结束。',
    'ISSUE_INVOICE' => '已开具的发票文件可以选传或拖拽。登记后可以继续开票，全部完成后手动完结待办。',
    'SEAL' => '确认盖章后，合同用印进入「填写快递单号」。不重审。',
    'REPAY' => loan ? '提交还款金额后冲减资金借调剩余未还。不重审。' : '提交还款金额后（凭证选传）关闭本条待办。不重审。',
    'OPEN_ACCOUNT' => '请回填开户信息到本单。提交后抄送出纳，不重审。',
    _ => '确认完成该待办？提交后写入原单，不重新走审批。',
  };
  return TaskTodoConfirmCopy(
    title: '确认${item.actionTitle ?? '办理'}？',
    okText: '确认办理',
    needComment: action == 'WRITE_OFF',
    body: body,
  );
}

bool isPromotionPaidTodo(XflowProposalItem item) =>
    item.primaryAction?.toUpperCase() == 'MARK_PAID' &&
    (item.templateKey == 'finance-promotion-payment' ||
        item.businessType.toUpperCase() == 'FINANCE_PROMOTION_PAYMENT');

/// 二次确认后调用 complete-task。成功返回 true。
Future<bool> confirmAndCompleteTaskTodo({
  required BuildContext context,
  required XflowService service,
  required XflowProposalItem item,
  bool? verifyPassed,
}) async {
  final todoId = item.todoHint?.id ?? 0;
  if (todoId <= 0) return false;
  final action = (item.primaryAction ?? '').toUpperCase();
  if (action == 'ISSUE_INVOICE') {
    return confirmIssueInvoiceBatch(
      context: context,
      service: service,
      item: item,
    );
  }
  if (isPromotionPaidTodo(item)) {
    return await showDialog<bool>(
          context: context,
          builder: (_) => _PromotionPaymentDialog(service: service, item: item),
        ) ??
        false;
  }
  final extra = <String, dynamic>{};
  if (action == 'VERIFY_INVOICE') {
    extra['verifyResult'] = (verifyPassed ?? false) ? '通过' : '失败';
  }
  final keys = taskTodoCompleteKeys(item);
  final copy = taskTodoConfirmCopy(item, verifyPassed: verifyPassed);
  final result = await showDialog<_TaskTodoCompleteResult>(
    context: context,
    builder: (ctx) => _TaskTodoCompleteDialog(
      copy: copy,
      keys: keys,
      fieldDefs: item.requiredFieldDefs,
      loanWan: _isLoanRequestItem(item),
      service: service,
      item: item,
      action: action,
    ),
  );
  if (result == null) return false;
  final payload = Map<String, dynamic>.from(extra)..addAll(result.payload);
  try {
    final resp = await service.completeTask(
      todoId: todoId,
      action: item.primaryAction ?? '',
      payload: payload,
      comment: result.comment,
    );
    if (context.mounted) {
      final isShortfall =
          action == 'UPLOAD_INVOICE' && resp['shortfall'] == true;
      final serverMessage = '${resp['message'] ?? ''}'.trim();
      showDunesToast(
        context,
        verifyPassed == false
            ? '已退回补票，发起人将收到「补传发票」'
            : action == 'URGE'
            ? '已提醒申请人上传发票'
            : isShortfall
            ? (serverMessage.isNotEmpty
                  ? serverMessage
                  : '已暂存发票，金额不足付款金额，请补传差额发票')
            : (action == 'UPLOAD_INVOICE' && serverMessage.isNotEmpty
                  ? serverMessage
                  : '已办理'),
        duration: isShortfall
            ? const Duration(milliseconds: 4500)
            : const Duration(milliseconds: 2800),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showDunesToast(
        context,
        '办理失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
    return false;
  }
}

class _TaskTodoCompleteResult {
  const _TaskTodoCompleteResult({required this.payload, required this.comment});

  final Map<String, dynamic> payload;
  final String comment;
}

enum _InvoiceFileStatus { uploading, done, error }

class _InvoiceFileItem {
  _InvoiceFileItem({
    required this.name,
    required this.size,
    this.mimeType = '',
  });

  final String name;
  final int size;
  final String mimeType;
  _InvoiceFileStatus status = _InvoiceFileStatus.uploading;
  String objectKey = '';
  String url = '';
  String error = '';
  Map<String, dynamic> invoice = const {};
  Object? recordId;
  bool recognizing = false;
  bool blocked = false;
  bool unrecognized = false;
  String invoiceMessage = '';

  factory _InvoiceFileItem.fromExisting(Map<String, dynamic> raw) {
    final name = '${raw['fileName'] ?? raw['name'] ?? '发票'}'.trim();
    final sizeRaw = raw['size'] ?? raw['sizeBytes'];
    final size = sizeRaw is num ? sizeRaw.toInt() : int.tryParse('$sizeRaw') ?? 0;
    final inv = raw['invoice'];
    final invMap = inv is Map ? Map<String, dynamic>.from(inv) : const <String, dynamic>{};
    final item = _InvoiceFileItem(
      name: name.isEmpty ? '发票' : name,
      size: size,
      mimeType: '${raw['mimeType'] ?? raw['mime_type'] ?? ''}'.trim(),
    )
      ..status = _InvoiceFileStatus.done
      ..objectKey = '${raw['objectKey'] ?? raw['object_key'] ?? raw['url'] ?? ''}'.trim()
      ..url = '${raw['url'] ?? ''}'.trim()
      ..invoice = invMap
      ..recordId = raw['invoiceRecordId'] ?? invMap['recordId']
      ..blocked = raw['invoiceBlocked'] == true
      ..unrecognized = raw['invoiceUnrecognized'] == true
      ..invoiceMessage = '${raw['invoiceMessage'] ?? ''}'.trim();
    if (!item.unrecognized &&
        (item.recordId == null || '${item.recordId}'.isEmpty || '${invMap['invoiceNo'] ?? ''}'.trim().isEmpty)) {
      item.unrecognized = true;
    }
    return item;
  }

  Map<String, dynamic> toViewMap() => <String, dynamic>{
    'fileName': name,
    'status': status == _InvoiceFileStatus.uploading
        ? 'uploading'
        : status == _InvoiceFileStatus.error
        ? 'error'
        : 'done',
    'objectKey': objectKey,
    if (url.isNotEmpty) 'url': url,
    'invoiceStatus': recognizing ? 'recognizing' : 'done',
    if (invoice.isNotEmpty) 'invoice': invoice,
    if (recordId != null) 'invoiceRecordId': recordId,
    'invoiceBlocked': blocked,
    'invoiceUnrecognized': unrecognized,
    if (invoiceMessage.isNotEmpty) 'invoiceMessage': invoiceMessage,
  };

  Map<String, dynamic> toPayloadMap() => <String, dynamic>{
    'fileName': name,
    'objectKey': objectKey,
    if (url.isNotEmpty) 'url': url,
    if (mimeType.isNotEmpty) 'mimeType': mimeType,
    if (size > 0) 'size': size,
    'bucket': 'xflow-proposals',
    'status': 'done',
    if (recordId != null) 'invoiceRecordId': recordId,
    if (invoice.isNotEmpty) 'invoice': invoice,
    if (unrecognized) 'invoiceUnrecognized': true,
    if (invoiceMessage.isNotEmpty) 'invoiceMessage': invoiceMessage,
  };
}

class _TaskTodoCompleteDialog extends StatefulWidget {
  const _TaskTodoCompleteDialog({
    required this.copy,
    required this.keys,
    required this.service,
    this.fieldDefs = const [],
    this.loanWan = false,
    this.onSave,
    this.item,
    this.action = '',
  });

  final TaskTodoConfirmCopy copy;
  final List<String> keys;
  final List<XflowTodoFieldDef> fieldDefs;
  final XflowService service;
  final bool loanWan;
  final Future<void> Function(_TaskTodoCompleteResult)? onSave;
  final XflowProposalItem? item;
  final String action;

  @override
  State<_TaskTodoCompleteDialog> createState() =>
      _TaskTodoCompleteDialogState();
}

class _TaskTodoCompleteDialogState extends State<_TaskTodoCompleteDialog> {
  final _commentCtrl = TextEditingController();
  final _fieldValues = <String, String>{};
  final _filesByKey = <String, List<_InvoiceFileItem>>{};
  String _pickingKey = 'invoiceFiles';
  bool _picking = false;
  bool _dragging = false;
  bool _saving = false;
  bool _loadingInvoiceCtx = false;
  bool _invoiceCtxLoaded = false;
  bool _invoiceCtxFailed = false;
  double _targetPaymentAmount = 0;

  bool get _isUploadInvoice => widget.action.toUpperCase() == 'UPLOAD_INVOICE';

  bool get _anyRecognizing => _filesByKey.values.any(
    (list) => list.any((item) => item.recognizing),
  );

  List<_InvoiceFileItem> _filesOf(String key) =>
      _filesByKey.putIfAbsent(key, () => <_InvoiceFileItem>[]);

  bool _isUploadKey(String key) =>
      taskTodoFieldIsUpload(key, defs: widget.fieldDefs);

  bool get _supportsDesktopDrop {
    if (kIsWeb) return true;
    return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  }

  TaskTodoReturnedInvoiceSummary get _invoiceSummary =>
      taskTodoReturnedInvoiceSummary(
        [for (final item in _filesOf('returnedInvoice')) item.toViewMap()],
        targetAmount: _targetPaymentAmount,
      );

  @override
  void initState() {
    super.initState();
    if (_isUploadInvoice && widget.item != null) {
      unawaited(_loadReturnedInvoiceContext());
    }
  }

  Future<void> _loadReturnedInvoiceContext() async {
    final proposal = widget.item;
    if (proposal == null) return;
    final businessId = (proposal.todoHint?.businessId ?? 0) > 0
        ? proposal.todoHint!.businessId
        : proposal.id;
    if (businessId <= 0 || proposal.businessType.trim().isEmpty) return;
    setState(() {
      _loadingInvoiceCtx = true;
      _invoiceCtxFailed = false;
    });
    try {
      final detail = await widget.service.fetchSubmissionDetail(
        businessType: proposal.businessType,
        businessId: businessId,
      );
      if (!mounted) return;
      final existing = normalizeUploadItems(detail.formData['returnedInvoice']);
      final list = _filesOf('returnedInvoice');
      setState(() {
        _targetPaymentAmount = taskTodoTargetPaymentAmount(detail.formData);
        for (final raw in existing) {
          final parsed = _InvoiceFileItem.fromExisting(raw);
          if (parsed.objectKey.isEmpty) continue;
          if (list.any((f) => f.objectKey == parsed.objectKey)) continue;
          list.add(parsed);
        }
        _loadingInvoiceCtx = false;
        _invoiceCtxLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingInvoiceCtx = false;
        _invoiceCtxFailed = true;
      });
    }
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFiles(String key) async {
    if (_picking || _saving) return;
    final remain = kTaskTodoMaxInvoiceFiles - _filesOf(key).length;
    if (remain <= 0) {
      showDunesToast(context, '最多上传 $kTaskTodoMaxInvoiceFiles 个文件');
      return;
    }
    setState(() {
      _picking = true;
      _pickingKey = key;
    });
    List<XFile> picked = const [];
    try {
      picked = await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'images',
            extensions: ['jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'gif'],
          ),
          XTypeGroup(label: 'files', extensions: ['pdf', 'doc', 'docx']),
        ],
      );
    } catch (_) {
      picked = const [];
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    if (picked.isEmpty || !mounted) return;
    await _addFiles(key, picked);
  }

  Future<void> _onDesktopDrop(String key, DropDoneDetails detail) async {
    if (_picking || _saving) return;
    setState(() {
      _picking = true;
      _pickingKey = key;
      _dragging = false;
    });
    final accessed = <Uint8List>[];
    try {
      final files = <XFile>[];
      for (final item in detail.files) {
        if (item is DropItemDirectory) continue;
        final bookmark = item.extraAppleBookmark;
        if (bookmark != null && bookmark.isNotEmpty) {
          try {
            final ok = await DesktopDrop.instance
                .startAccessingSecurityScopedResource(bookmark: bookmark);
            if (ok) accessed.add(bookmark);
          } catch (_) {}
        }
        files.add(XFile(item.path, name: item.name));
      }
      if (files.isEmpty) {
        if (mounted) showDunesToast(context, '请拖入文件（不支持文件夹）');
        return;
      }
      await _addFiles(key, files);
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '拖拽上传失败：${friendlyErrorText(e, fallback: '无法读取拖入的文件')}',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      for (final bookmark in accessed) {
        try {
          await DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: bookmark,
          );
        } catch (_) {}
      }
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _addFiles(String key, List<XFile> files) async {
    final remain = kTaskTodoMaxInvoiceFiles - _filesOf(key).length;
    if (remain <= 0) {
      showDunesToast(context, '最多上传 $kTaskTodoMaxInvoiceFiles 个文件');
      return;
    }
    var list = files;
    if (list.length > remain) {
      list = list.sublist(0, remain);
      showDunesToast(context, '最多 $kTaskTodoMaxInvoiceFiles 个，已截取前 $remain 个');
    }
    for (final file in list) {
      Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (_) {
        if (mounted) {
          showDunesToast(
            context,
            '无法读取「${file.name}」',
            kind: DunesToastKind.error,
          );
        }
        continue;
      }
      if (!mounted) return;
      await _uploadBytes(key, file.name, bytes);
    }
  }

  Future<void> _uploadBytes(String key, String rawName, Uint8List bytes) async {
    final name = rawName.trim().isEmpty ? '凭证文件' : rawName.trim();
    if (bytes.length > kTaskTodoMaxInvoiceBytes) {
      showDunesToast(context, '「$name」超过 20MB，未添加', kind: DunesToastKind.error);
      return;
    }
    final pending = _InvoiceFileItem(
      name: name,
      size: bytes.length,
      mimeType: lookupMimeType(name) ?? '',
    );
    setState(() => _filesOf(key).add(pending));
    try {
      final data = await widget.service.uploadProposalFile(
        bytes: bytes,
        fileName: name,
      );
      if (!mounted) return;
      final uploadedKey = (data['objectKey'] ?? data['url'] ?? '').toString();
      setState(() {
        if (uploadedKey.isEmpty) {
          pending
            ..status = _InvoiceFileStatus.error
            ..error = '上传失败';
        } else {
          pending
            ..status = _InvoiceFileStatus.done
            ..objectKey = uploadedKey
            ..url = (data['url'] ?? '').toString();
        }
      });
      if (_isUploadInvoice &&
          key == 'returnedInvoice' &&
          pending.status == _InvoiceFileStatus.done) {
        if (taskTodoIsInvoiceOcrName(name)) {
          await _recognizeReturnedInvoice(pending, bytes);
        } else {
          setState(() {
            pending
              ..unrecognized = true
              ..invoiceMessage = '非 PDF/JPG/PNG 文件无法自动识别金额，不计入合计';
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        pending
          ..status = _InvoiceFileStatus.error
          ..error = friendlyErrorText(e, fallback: '上传失败');
      });
    }
  }

  Future<void> _recognizeReturnedInvoice(
    _InvoiceFileItem pending,
    Uint8List bytes,
  ) async {
    setState(() => pending.recognizing = true);
    try {
      final proposal = widget.item;
      final businessId = proposal == null
          ? ''
          : '${(proposal.todoHint?.businessId ?? 0) > 0 ? proposal.todoHint!.businessId : proposal.id}';
      final data = await widget.service.recognizeInvoice(
        bytes: bytes,
        fileName: pending.name,
        objectKey: pending.objectKey,
        templateKey: proposal?.templateKey ?? '',
        businessType: proposal?.businessType ?? '',
        businessId: businessId,
      );
      if (!mounted) return;
      final invoice = data['invoice'];
      final invMap = invoice is Map
          ? Map<String, dynamic>.from(invoice)
          : <String, dynamic>{};
      final no = '${invMap['invoiceNo'] ?? ''}'.trim();
      final dupLocal =
          no.isNotEmpty &&
          _filesOf('returnedInvoice').any(
            (other) =>
                !identical(other, pending) &&
                '${other.invoice['invoiceNo'] ?? ''}'.trim() == no,
          );
      setState(() {
        pending
          ..recognizing = false
          ..invoice = invMap
          ..recordId = invMap['recordId']
          ..blocked = dupLocal || data['blocked'] == true
          ..unrecognized = data['unrecognized'] == true
          ..invoiceMessage = dupLocal
              ? '发票 $no 在当前列表中重复上传，请移除重复项'
              : '${data['message'] ?? ''}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        pending
          ..recognizing = false
          ..blocked = false
          ..unrecognized = true
          ..invoiceMessage =
              '识别失败（${friendlyErrorText(e, fallback: '服务暂不可用')}），金额不计入合计，请上传清晰电子发票';
      });
    }
  }

  List<Map<String, dynamic>> _filePayload(String key) {
    return [
      for (final item in _filesOf(key))
        if (item.status == _InvoiceFileStatus.done && item.objectKey.isNotEmpty)
          item.toPayloadMap(),
    ];
  }

  bool _validateFiles(String key, String label) {
    final files = _filesOf(key);
    if (files.any((item) => item.status == _InvoiceFileStatus.uploading)) {
      showDunesToast(context, '$label还在上传，请稍候');
      return false;
    }
    if (files.any((item) => item.recognizing)) {
      showDunesToast(context, '$label还在识别金额，请稍候');
      return false;
    }
    if (files.any((item) => item.status == _InvoiceFileStatus.error)) {
      showDunesToast(context, '有文件上传失败，请移除后重试', kind: DunesToastKind.error);
      return false;
    }
    if (files.any((item) => item.objectKey.isEmpty)) {
      showDunesToast(context, '$label未上传完成', kind: DunesToastKind.error);
      return false;
    }
    if (_isUploadInvoice && key == 'returnedInvoice') {
      if (files.any((item) => item.blocked)) {
        showDunesToast(context, '存在重复或不可用的发票，请移除后再提交', kind: DunesToastKind.error);
        return false;
      }
      final seen = <String>{};
      for (final item in files) {
        final no = '${item.invoice['invoiceNo'] ?? ''}'.trim();
        if (no.isNotEmpty && !seen.add(no)) {
          showDunesToast(context, '发票 $no 重复上传，请先移除重复项', kind: DunesToastKind.error);
          return false;
        }
      }
    }
    return true;
  }

  Future<void> _submit() async {
    if (_saving || _picking || _anyRecognizing || _loadingInvoiceCtx) return;
    if (widget.copy.needComment && _commentCtrl.text.trim().isEmpty) {
      showDunesToast(context, '请填写原因', kind: DunesToastKind.error);
      return;
    }
    for (final key in widget.keys) {
      if (!_isUploadKey(key)) continue;
      if (!_validateFiles(key, _taskFieldLabel(key, defs: widget.fieldDefs))) {
        return;
      }
    }
    if (_isUploadInvoice && _filesOf('returnedInvoice').isEmpty) {
      showDunesToast(context, '请先上传发票文件', kind: DunesToastKind.error);
      return;
    }
    final payload = <String, dynamic>{};
    for (final key in widget.keys) {
      if (_isUploadKey(key)) {
        final files = _filePayload(key);
        if (files.isNotEmpty || (_isUploadInvoice && key == 'returnedInvoice' && _invoiceCtxLoaded)) {
          payload[key] = files;
        }
      } else {
        payload[key] = _fieldValues[key] ?? '';
      }
    }
    if (_isUploadInvoice && _invoiceCtxLoaded) {
      payload['replaceReturnedInvoice'] = true;
    }
    final result = _TaskTodoCompleteResult(
      payload: payload,
      comment: _commentCtrl.text.trim(),
    );
    final save = widget.onSave;
    if (save != null) {
      setState(() => _saving = true);
      try {
        await save(result);
      } catch (e) {
        if (mounted) {
          setState(() => _saving = false);
          showDunesToast(
            context,
            friendlyErrorText(e),
            kind: DunesToastKind.error,
          );
        }
        return;
      }
    }
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(copy.body),
        const SizedBox(height: 12),
        TextField(
          controller: _commentCtrl,
          enabled: !_saving,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: copy.needComment
                ? '原因（必填，会写到单据详情评论）'
                : widget.onSave != null
                ? '办理意见（随本次付款记录保存）'
                : '办理意见（会写到单据详情评论）',
          ),
        ),
        if (widget.keys.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final key in widget.keys)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _isUploadKey(key)
                  ? _fileDropZone(
                      key,
                      _taskFieldLabel(key, defs: widget.fieldDefs),
                    )
                  : key == 'merchantPlatform'
                  ? DropdownButtonFormField<String>(
                      value: (_fieldValues[key] ?? '').isEmpty
                          ? null
                          : _fieldValues[key],
                      decoration: InputDecoration(
                        labelText: _taskFieldLabel(key, defs: widget.fieldDefs),
                      ),
                      items: const [
                        DropdownMenuItem(value: '壹钱包', child: Text('壹钱包')),
                        DropdownMenuItem(value: '银联', child: Text('银联')),
                        DropdownMenuItem(value: '微信', child: Text('微信')),
                        DropdownMenuItem(value: '支付宝', child: Text('支付宝')),
                        DropdownMenuItem(value: '其他', child: Text('其他')),
                      ],
                      onChanged: (v) => setState(() {
                        _fieldValues[key] = v ?? '';
                      }),
                    )
                  : TextField(
                      enabled: !_saving,
                      decoration: InputDecoration(
                        labelText: _taskFieldLabel(
                          key,
                          loanWan: widget.loanWan,
                          defs: widget.fieldDefs,
                        ),
                      ),
                      keyboardType:
                          key == 'actualPayAmount' || key == 'repayAmount'
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : TextInputType.text,
                      onChanged: (v) => _fieldValues[key] = v,
                    ),
            ),
        ],
      ],
    );
    if (widget.keys.any(_isUploadKey)) {
      body = SizedBox(width: 460, child: SingleChildScrollView(child: body));
    }
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(copy.title),
        content: body,
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _saving || _picking || _anyRecognizing || _loadingInvoiceCtx
                ? null
                : _submit,
            style: copy.danger
                ? FilledButton.styleFrom(
                    backgroundColor: DunesColors.resolve(
                      context,
                      DunesColors.coral,
                      role: DunesColorRole.surface,
                    ),
                  )
                : null,
            child: Text(
              _saving
                  ? '正在保存…'
                  : _isUploadInvoice
                  ? (_targetPaymentAmount > 0 && _invoiceSummary.shortfall
                        ? '暂存欠票待补'
                        : '提交审核')
                  : copy.okText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fileDropZone(String key, String label) {
    final files = _filesOf(key);
    final full = files.length >= kTaskTodoMaxInvoiceFiles;
    final zone = Material(
      color: _dragging && _pickingKey == key
          ? DunesColors.resolve(
              context,
              const Color(0xFFFFF1DC),
              role: DunesColorRole.surface,
            )
          : DunesColors.resolve(
              context,
              const Color(0xFFFFF6E8),
              role: DunesColorRole.surface,
            ),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: full || _picking || _saving ? null : () => _pickFiles(key),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _dragging && _pickingKey == key
                  ? DunesColors.resolve(
                      context,
                      const Color(0xFFD59A4A),
                      role: DunesColorRole.border,
                    )
                  : DunesColors.resolve(
                      context,
                      const Color(0xFFE5BD85),
                      role: DunesColorRole.border,
                    ),
              width: _dragging && _pickingKey == key ? 1.6 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                Icons.add_photo_alternate_outlined,
                size: 22,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
              const SizedBox(height: 6),
              Text(
                _dragging && _pickingKey == key
                    ? '松开即可上传'
                    : (_supportsDesktopDrop ? '点击选择或拖拽$label' : '点击选择$label'),
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '选传 · 图片 / PDF · 最多 $kTaskTodoMaxInvoiceFiles 个，单个不超过 20MB',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
              if (files.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final item in files) _fileRow(key, item),
              ],
            ],
          ),
        ),
      ),
    );
    Widget content = !_supportsDesktopDrop
        ? zone
        : DropTarget(
            onDragEntered: (_) => setState(() {
              _dragging = true;
              _pickingKey = key;
            }),
            onDragExited: (_) => setState(() => _dragging = false),
            onDragDone: (detail) => _onDesktopDrop(key, detail),
            child: zone,
          );
    if (_isUploadInvoice && key == 'returnedInvoice') {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadingInvoiceCtx)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_invoiceCtxFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '暂未读取到已传发票与付款金额，提交时服务端仍会自动校验金额。',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ),
          content,
          if (_targetPaymentAmount > 0) ...[
            const SizedBox(height: 8),
            _invoiceCompareBanner(_invoiceSummary),
          ],
        ],
      );
    }
    return content;
  }

  Widget _invoiceCompareBanner(TaskTodoReturnedInvoiceSummary summary) {
    final ok = !summary.shortfall;
    final fg = DunesColors.resolve(
      context,
      ok ? DunesColors.green : DunesColors.coral,
    );
    final bg = DunesColors.resolve(
      context,
      ok ? DunesColors.greenSoft : const Color(0xFFFFF1EE),
      role: DunesColorRole.surface,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ok
                ? '付款金额 ¥${summary.targetAmount.toStringAsFixed(2)} · 已识别 ¥${summary.recognizedTotal.toStringAsFixed(2)} · 已满足'
                : '付款金额 ¥${summary.targetAmount.toStringAsFixed(2)} · 已识别 ¥${summary.recognizedTotal.toStringAsFixed(2)} · 还差 ¥${summary.remaining.toStringAsFixed(2)}',
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg,
              context: context,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            ok
                ? '发票金额已满足付款金额，提交后将流转至审核人核验。'
                : '发票金额不足付款金额，提交后将暂存并继续留在您的欠票待办中，需补传差额发票。${summary.unrecognized > 0 ? '（${summary.unrecognized} 张未能识别金额，不计入合计）' : ''}',
            style: DunesTypography.sans(
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fileRow(String key, _InvoiceFileItem item) {
    final isInvoice = _isUploadInvoice && key == 'returnedInvoice';
    final viewMap = isInvoice ? item.toViewMap() : const <String, dynamic>{};
    final recognizedLine = isInvoice ? xflowInvoiceLine(viewMap) : '';
    final String meta;
    if (item.status == _InvoiceFileStatus.uploading) {
      meta = '上传中';
    } else if (item.status == _InvoiceFileStatus.error) {
      meta = item.error.isEmpty ? '上传失败' : item.error;
    } else if (isInvoice && item.recognizing) {
      meta = '正在识别发票…';
    } else if (isInvoice && item.blocked) {
      meta = xflowInvoiceProblem(viewMap);
    } else if (isInvoice && item.unrecognized) {
      meta = item.invoiceMessage.isNotEmpty
          ? item.invoiceMessage
          : '未能自动识别金额，不计入合计';
    } else if (isInvoice && recognizedLine.isNotEmpty) {
      meta = recognizedLine;
    } else {
      meta = '已上传';
    }
    final isErr =
        item.status == _InvoiceFileStatus.error || (isInvoice && item.blocked);
    final isWarn = isInvoice && !isErr && !item.recognizing && item.unrecognized;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
                Text(
                  meta,
                  style: DunesTypography.sans(
                    fontSize: 11,
                    color: isErr
                        ? DunesColors.resolve(context, DunesColors.coral)
                        : isWarn
                        ? DunesColors.resolve(context, const Color(0xFFB4690E))
                        : DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _saving
                ? null
                : () => setState(() => _filesOf(key).remove(item)),
            icon: const Icon(Icons.close, size: 16),
          ),
        ],
      ),
    );
  }
}
