import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Kelivo/core/services/chat/document_text_extractor.dart'
    show DocumentTextExtractor;
import 'package:Kelivo/embedded/embedded_view.dart'
    show EmbeddedComposerSendRequest;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../auth/auth_session.dart';
import '../chat/file_download.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_context_sanitizer.dart'
    show TurtleContextSanitizer, TurtleEffectiveContextEntry;
import 'turtle_dsh_tasks_api.dart'
    show TurtleDshTaskRecord, TurtleDshTasksApi, TurtleProExecutionPolicy;
import 'turtle_ppt_jobs_api.dart';
import 'turtle_pro_plan_approval_card.dart' show TurtleProPlanApprovalCard;
import 'turtle_pro_mode_sheet.dart'
    show
        TurtleProJobMonitor,
        mimeTypeForProDeliverable,
        pickWritableDriveSpaceForProSave;

const Color kTurtleProAccent = Color(0xFF4F46E5);
const Color kTurtleProAccentEnd = Color(0xFF0EA5E9);

/// User-facing Pro Mode capability option shown in the in-chat "✦ 专业" menu.
/// Designed so future capabilities (Excel, Word, Deep Research, etc.) returned
/// by `/conversations/turtle/pro/catalog` plug into the exact same UI.
class TurtleProModeOption {
  const TurtleProModeOption({
    required this.id,
    required this.shortLabel,
    required this.title,
    required this.description,
    required this.icon,
    required this.hintText,
    this.badge = 'DSH',
    this.enabled = true,
    this.comingSoon = false,
    this.supportsScopePages = false,
    this.acceptedSourceExtensions = const <String>[],
  });

  final String id;
  final String shortLabel;
  final String title;
  final String description;
  final IconData icon;
  final String hintText;
  final String badge;
  final bool enabled;
  final bool comingSoon;
  final bool supportsScopePages;
  final List<String> acceptedSourceExtensions;

  static const TurtleProModeOption defaultPpt = TurtleProModeOption(
    id: 'ppt',
    shortLabel: 'PPT',
    title: 'PPT 制作与精修',
    description: '上传 .pptx 局部修改并校验结构，或不传原稿直接结合知识库从零生成',
    icon: Icons.slideshow_rounded,
    hintText: '输入 PPT 需求（可附带 .pptx 原稿局部精修，或直接描述从零生成）…',
    badge: 'DSH',
    enabled: true,
    supportsScopePages: true,
    acceptedSourceExtensions: <String>['pptx'],
  );

  static List<TurtleProModeOption> fromCatalog(TurtleProCatalog? catalog) {
    if (catalog == null || catalog.capabilities.isEmpty) {
      return const <TurtleProModeOption>[defaultPpt];
    }
    final out = <TurtleProModeOption>[];
    final pptCaps = catalog.capabilities
        .where((c) => c.id == 'ppt_edit' || c.id == 'ppt_create' || c.id == 'ppt')
        .toList(growable: false);
    if (pptCaps.isNotEmpty) {
      final anyEnabled = pptCaps.any((c) => c.enabled);
      final allComingSoon = pptCaps.every((c) => c.comingSoon);
      out.add(
        TurtleProModeOption(
          id: 'ppt',
          shortLabel: 'PPT',
          title: 'PPT 制作与精修',
          description: '上传 .pptx 局部修改并校验结构，或不传原稿直接结合知识库从零生成',
          icon: Icons.slideshow_rounded,
          hintText: '输入 PPT 需求（可附带 .pptx 原稿局部精修，或直接描述从零生成）…',
          badge: pptCaps.first.engine.isNotEmpty
              ? pptCaps.first.engine.toUpperCase()
              : 'DSH',
          enabled: anyEnabled,
          comingSoon: allComingSoon,
          supportsScopePages: true,
          acceptedSourceExtensions: const <String>['pptx'],
        ),
      );
    }
    for (final cap in catalog.capabilities) {
      if (cap.id == 'ppt_edit' || cap.id == 'ppt_create' || cap.id == 'ppt') {
        continue;
      }
      out.add(_fromGenericCapability(cap));
    }
    if (out.isEmpty) {
      return const <TurtleProModeOption>[defaultPpt];
    }
    return out;
  }

  static TurtleProModeOption _fromGenericCapability(TurtleProCapability cap) {
    final lower = cap.id.toLowerCase();
    IconData icon = Icons.auto_awesome_rounded;
    String shortLabel = cap.title;
    String hintText = '输入「${cap.title}」任务需求…';
    List<String> exts = const <String>[];
    if (lower.contains('html')) {
      icon = Icons.web_rounded;
      shortLabel = 'HTML';
      hintText = '输入 HTML 交互演示或网页报告需求（可附带参考文件仿风格）…';
      exts = const <String>['html', 'htm', 'pdf'];
    } else if (lower.contains('pdf')) {
      icon = Icons.picture_as_pdf_rounded;
      shortLabel = 'PDF';
      hintText = '输入 PDF 专业简报或方案需求（可附带参考文档仿风格）…';
      exts = const <String>['pdf', 'docx'];
    } else if (lower.contains('excel') || lower.contains('sheet') || lower.contains('data')) {
      icon = Icons.table_chart_rounded;
      shortLabel = 'Excel';
      exts = const <String>['xlsx', 'xls', 'csv'];
    } else if (lower.contains('doc') || lower.contains('word')) {
      icon = Icons.description_rounded;
      shortLabel = '文档';
      exts = const <String>['docx', 'pdf'];
    } else if (lower.contains('research') || lower.contains('report')) {
      icon = Icons.analytics_rounded;
      shortLabel = '研报';
    } else if (shortLabel.length > 6) {
      shortLabel = shortLabel.substring(0, 6);
    }
    return TurtleProModeOption(
      id: cap.id,
      shortLabel: shortLabel,
      title: cap.title.isNotEmpty ? cap.title : cap.id,
      description: cap.description,
      icon: icon,
      hintText: hintText,
      badge: cap.engine.isNotEmpty ? cap.engine.toUpperCase() : 'PRO',
      enabled: cap.enabled,
      comingSoon: cap.comingSoon,
      acceptedSourceExtensions: exts,
    );
  }
}

/// Manages in-chat Turtle Pro Mode selection, advanced options, per-conversation
/// continuation state, and job submission directly into the Kelivo message stream.
class TurtleProModeController extends ChangeNotifier {
  TurtleProModeController({required this.session});

  AuthSession session;

  TurtleProCatalog? _catalog;
  TurtleProCatalog? get catalog => _catalog;

  bool _loadingCatalog = false;
  bool get loadingCatalog => _loadingCatalog;

  String? _catalogError;
  String? get catalogError => _catalogError;

  String? _activeCapabilityId;
  String? get activeCapabilityId => _activeCapabilityId;
  bool get isProModeActive => _activeCapabilityId != null;

  String _selectedKbScope = 'authorized';
  String get selectedKbScope => _selectedKbScope;

  bool _useKbEvidence = true;
  bool get useKbEvidence => _useKbEvidence;

  String _selectedSkill = 'auto';
  String get selectedSkill => _selectedSkill;

  String _scopePages = '';
  String get scopePages => _scopePages;

  String _kbQuery = '';
  String get kbQuery => _kbQuery;

  /// Whether from-scratch Pro Mode creations first brainstorm & confirm an
  /// outline (`plan_first`) before launching heavy PPT/HTML/PDF rendering.
  bool _planFirstEnabled = true;
  bool get planFirstEnabled => _planFirstEnabled;

  final Map<String, _PendingApprovedPlanSpec> _pendingPlanSpecs =
      <String, _PendingApprovedPlanSpec>{};

  bool hasPendingPlanSpec(String dshJobId) =>
      _pendingPlanSpecs.containsKey(dshJobId);

  Future<void> cancelPendingPlan(String dshJobId) async {
    final spec = _pendingPlanSpecs.remove(dshJobId);
    try {
      await TurtleDshTasksApi(session).cancelTask(dshJobId);
    } catch (_) {}
    if (spec != null) {
      await spec.updateAssistantMessage(
        spec.assistantMessageId,
        '已取消「${spec.optTitle}」大纲共创任务。',
      );
    }
  }

  /// Called when the user clicks "确认方案，开始生成" on [TurtleProPlanApprovalCard].
  /// Launches the actual PPT/HTML/PDF rendering with the approved outline &
  /// original attachments, then morphs the chat bubble into [TurtleProJobMessageCard].
  Future<void> executeApprovedPlan({
    required String dshJobId,
    required String approvedPlanText,
  }) async {
    final spec = _pendingPlanSpecs.remove(dshJobId);
    // Clean up temporary plan copy on sdk-adapter
    unawaited(
      TurtleDshTasksApi(session).cancelTask(dshJobId).catchError((_) async {
        return const TurtleDshTaskRecord(
          jobId: '',
          attemptId: '',
          requestId: '',
          preset: 'standard',
          phase: 'cancelled',
          stateVersion: 0,
          seq: 0,
          deliveryAck: false,
        );
      }),
    );
    if (spec == null) return;

    final finalInstruction = [
      spec.originalInstruction,
      '',
      '【用户已确认定稿的方案大纲（请严格按此大纲与已核实数据执行生成）】',
      approvedPlanText.trim(),
    ].join('\n');

    final api = TurtlePptJobsApi(session);
    final job = await api.submitJob(
      sourceFileName: null,
      sourceBytes: null,
      parentJobId: '',
      instruction: finalInstruction,
      capability: spec.targetCapability,
      skill: spec.selectedSkill,
      kbScope: spec.selectedKbScope,
      useKbEvidence: spec.useKbEvidence,
      kbQuery: spec.kbQuery,
      scopePages: const <int>[],
      assets: spec.assets,
      evidence: spec.referenceEvidence,
      styleReference: spec.styleReference,
      idempotencyKey:
          'plan_exec_${dshJobId}_${DateTime.now().millisecondsSinceEpoch ~/ 5000}',
    );
    TurtleProJobMonitor.instance.track(
      session,
      job.jobId,
      conversationId: spec.conversationId,
      title: spec.optTitle,
    );
    final markerPayload = jsonEncode(<String, dynamic>{
      'jobId': job.jobId,
      'title': spec.optTitle,
      'capability': spec.targetCapability,
      'conversationId': spec.conversationId,
    });
    await spec.updateAssistantMessage(
      spec.assistantMessageId,
      '大纲已定稿，已启动 **${spec.optTitle}** 正式生成（任务号 `${job.jobId}`）：\n'
      '<!--turtle_pro_job:$markerPayload-->',
    );
  }

  /// Optional page-count hint when creating a PPT from scratch (null = auto).
  int? _targetPageCount;
  int? get targetPageCount => _targetPageCount;

  /// Optional .pptx source picked directly from the Pro banner shortcut.
  String? _pickedSourceName;
  Uint8List? _pickedSourceBytes;
  String? get pickedSourceName => _pickedSourceName;
  bool get hasPickedSource =>
      _pickedSourceName != null &&
      _pickedSourceBytes != null &&
      _pickedSourceBytes!.isNotEmpty;

  bool _submitting = false;
  bool get submitting => _submitting;

  String _submittingStage = '';
  String get submittingStage => _submittingStage;

  final Map<String, ({String stage, String detail, int stepIndex})>
  _pendingSubmissions = {};

  ({String stage, String detail, int stepIndex})? pendingSubmissionFor(
    String pendingId,
  ) => _pendingSubmissions[pendingId];

  void _updatePendingSubmission(
    String pendingId, {
    required String stage,
    String detail = '',
    required int stepIndex,
  }) {
    _pendingSubmissions[pendingId] = (
      stage: stage,
      detail: detail,
      stepIndex: stepIndex,
    );
    _submittingStage = stage;
    notifyListeners();
  }

  final Map<String, TurtlePptJob> _continueFromByConversation =
      <String, TurtlePptJob>{};
  TurtlePptJob? _pendingContinueJob;

  void updateSession(AuthSession next) {
    final identityChanged =
        next.userId != session.userId ||
        next.apiBase.trim() != session.apiBase.trim();
    final tokenChanged = next.token != session.token;
    session = next;
    if (identityChanged) {
      _catalog = null;
      _catalogError = null;
      _loadingCatalog = false;
      _activeCapabilityId = null;
      _selectedKbScope = 'authorized';
      _scopePages = '';
      _kbQuery = '';
      _targetPageCount = null;
      _planFirstEnabled = true;
      _pendingPlanSpecs.clear();
      _pickedSourceName = null;
      _pickedSourceBytes = null;
      _submitting = false;
      _submittingStage = '';
      _pendingSubmissions.clear();
      _continueFromByConversation.clear();
      _pendingContinueJob = null;
      TurtleProJobMonitor.instance.resetForSession(next);
      notifyListeners();
      return;
    }
    if (tokenChanged) {
      _catalog = null;
      _catalogError = null;
      if (!next.canUseTurtleProMode && _activeCapabilityId != null) {
        _activeCapabilityId = null;
      }
      TurtleProJobMonitor.instance.updateSession(next);
      notifyListeners();
    }
  }

  List<TurtleProModeOption> get options =>
      TurtleProModeOption.fromCatalog(_catalog);

  TurtleProModeOption? get activeOption {
    final id = _activeCapabilityId;
    if (id == null) return null;
    for (final opt in options) {
      if (opt.id == id) return opt;
    }
    return TurtleProModeOption.defaultPpt;
  }

  TurtlePptJob? continueFromJobFor(String? conversationId) {
    if (conversationId != null && conversationId.isNotEmpty) {
      final scoped = _continueFromByConversation[conversationId];
      if (scoped != null) return scoped;
    }
    return _pendingContinueJob;
  }

  Future<void> ensureCatalogLoaded({bool force = false}) async {
    if (!session.canUseTurtleProMode) return;
    if (_loadingCatalog) return;
    if (_catalog != null && !force) return;
    _loadingCatalog = true;
    _catalogError = null;
    notifyListeners();
    try {
      final api = TurtlePptJobsApi(session);
      final cat = await api.fetchProCatalog();
      _catalog = cat;
      if (cat.skills.isNotEmpty &&
          !cat.skills.any((s) => s.id == _selectedSkill)) {
        _selectedSkill = cat.skills.first.id;
      }
      if (cat.kbScopes.isNotEmpty &&
          !cat.kbScopes.any((s) => s.id == _selectedKbScope && s.available)) {
        final avail = cat.kbScopes.where((s) => s.available);
        _selectedKbScope = avail.isNotEmpty
            ? avail.first.id
            : cat.kbScopes.first.id;
      }
    } catch (e) {
      _catalogError = e.toString();
    } finally {
      _loadingCatalog = false;
      notifyListeners();
    }
  }

  void selectCapability(String? id) {
    if (_activeCapabilityId == id) return;
    _activeCapabilityId = id;
    notifyListeners();
    if (id != null) {
      unawaited(ensureCatalogLoaded());
    }
  }

  void exitProMode() {
    if (_activeCapabilityId == null) return;
    _activeCapabilityId = null;
    notifyListeners();
  }

  void updateOptions({
    String? kbScope,
    bool? useKbEvidence,
    String? skill,
    String? scopePages,
    String? kbQuery,
    int? targetPageCount,
    bool clearTargetPageCount = false,
    bool? planFirstEnabled,
  }) {
    if (kbScope != null) _selectedKbScope = kbScope;
    if (useKbEvidence != null) _useKbEvidence = useKbEvidence;
    if (skill != null) _selectedSkill = skill;
    if (scopePages != null) _scopePages = scopePages;
    if (kbQuery != null) _kbQuery = kbQuery;
    if (planFirstEnabled != null) _planFirstEnabled = planFirstEnabled;
    if (clearTargetPageCount) {
      _targetPageCount = null;
    } else if (targetPageCount != null) {
      _targetPageCount = targetPageCount;
    }
    notifyListeners();
  }

  Future<void> pickSourcePptx(
    BuildContext context, {
    String? conversationId,
  }) async {
    try {
      const typeGroup = XTypeGroup(label: 'PowerPoint', extensions: ['pptx']);
      final file = await openFile(acceptedTypeGroups: [typeGroup]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        if (context.mounted) {
          showDunesToast(context, '文件内容为空', kind: DunesToastKind.error);
        }
        return;
      }
      if (bytes.length > 50 * 1024 * 1024) {
        if (context.mounted) {
          showDunesToast(
            context,
            '文件超过 50MB 上限',
            kind: DunesToastKind.error,
          );
        }
        return;
      }
      _pickedSourceName = file.name;
      _pickedSourceBytes = bytes;
      if (conversationId != null && conversationId.isNotEmpty) {
        _continueFromByConversation.remove(conversationId);
      }
      notifyListeners();
    } catch (e) {
      if (context.mounted) {
        showDunesToast(context, '选择文件失败：$e', kind: DunesToastKind.error);
      }
    }
  }

  void clearPickedSource() {
    if (_pickedSourceName == null && _pickedSourceBytes == null) return;
    _pickedSourceName = null;
    _pickedSourceBytes = null;
    notifyListeners();
  }

  String selectedSkillLabel() {
    final cat = _catalog;
    return cat?.skills
            .where((s) => s.id == _selectedSkill)
            .map((s) => s.title.split('（').first)
            .firstOrNull ??
        (_selectedSkill == 'auto' ? '智能匹配' : _selectedSkill);
  }

  String selectedKbLabel() {
    if (!_useKbEvidence) return '不查知识库';
    final cat = _catalog;
    return cat?.kbScopes
            .where((s) => s.id == _selectedKbScope)
            .map((s) => s.title)
            .firstOrNull ??
        (_selectedKbScope == 'all_kb' ? '全量知识库' : '默认授权');
  }

  void setContinueFromJob(String? conversationId, TurtlePptJob job) {
    if (conversationId != null && conversationId.isNotEmpty) {
      _continueFromByConversation[conversationId] = job;
      _pendingContinueJob = null;
    } else {
      _pendingContinueJob = job;
    }
    _activeCapabilityId ??= 'ppt';
    if (job.skill.isNotEmpty) _selectedSkill = job.skill;
    if (job.kbScope.isNotEmpty) _selectedKbScope = job.kbScope;
    notifyListeners();
  }

  void clearContinueFromJob(String? conversationId) {
    var changed = false;
    if (conversationId != null &&
        conversationId.isNotEmpty &&
        _continueFromByConversation.remove(conversationId) != null) {
      changed = true;
    }
    if (_pendingContinueJob != null) {
      _pendingContinueJob = null;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  String advancedSummary() {
    final parts = <String>[];
    final cat = _catalog;
    final skillLabel =
        cat?.skills
            .where((s) => s.id == _selectedSkill)
            .map((s) => s.title.split('（').first)
            .firstOrNull ??
        (_selectedSkill == 'auto' ? '自动 Skill' : _selectedSkill);
    parts.add(skillLabel);
    if (_useKbEvidence) {
      final scopeLabel =
          cat?.kbScopes
              .where((s) => s.id == _selectedKbScope)
              .map((s) => s.title)
              .firstOrNull ??
          (_selectedKbScope == 'all_kb' ? '全量知识库' : '默认知识库');
      parts.add(scopeLabel);
    } else {
      parts.add('不查知识库');
    }
    final pages = _scopePages.trim();
    if (pages.isNotEmpty) {
      parts.add('第 $pages 页');
    }
    return parts.join(' · ');
  }

  List<int> _parseScopePages() {
    final raw = _scopePages.trim();
    if (raw.isEmpty) return const <int>[];
    final out = <int>{};
    for (final part in raw.split(RegExp(r'[,，\s]+'))) {
      final n = int.tryParse(part.trim());
      if (n != null && n > 0 && n <= 200) out.add(n);
    }
    return out.toList()..sort();
  }

  static bool _isImageFileName(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp');
  }

  static String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  static String _inferDocumentMime(String fileName, String providedMime) {
    final clean = providedMime.trim();
    if (clean.isNotEmpty && clean != 'application/octet-stream') return clean;
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (lower.endsWith('.doc')) return 'application/msword';
    return 'text/plain';
  }

  static bool _isStyleRefFileName(String fileName) {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.pdf') ||
        lower.endsWith('.html') ||
        lower.endsWith('.htm');
  }

  /// Strips Pro Mode header/attachment lines from a previous user message so we
  /// can extract the clean business topic for follow-up turns.
  static String _stripProMessageMeta(String raw) {
    final lines = raw.split(RegExp(r'\r?\n'));
    final kept = <String>[];
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (t.startsWith('[✦ 专业') && t.endsWith(']')) continue;
      if (t.startsWith('📎 ') || t.startsWith('🖼️ ')) continue;
      kept.add(t);
    }
    return kept.join('\n').trim();
  }

  /// Returns a substantive prior user prompt from this conversation when the
  /// current instruction is a short follow-up or style-imitation prompt (e.g.
  /// "参考这个pdf的风格做一版").
  static String? _extractPriorTopicPrompt(
    String currentInstruction,
    List<String> recentUserPrompts,
  ) {
    if (recentUserPrompts.isEmpty) return null;
    final looksLikeFollowUp =
        currentInstruction.length <= 45 ||
        RegExp(
          r'参考|仿照|模仿|按这个|用这个|风格|模板|样式|重做|再做一版|改一版|换个|继续',
        ).hasMatch(currentInstruction);
    if (!looksLikeFollowUp) return null;

    for (var i = recentUserPrompts.length - 1; i >= 0; i--) {
      final cleaned = _stripProMessageMeta(recentUserPrompts[i]);
      if (cleaned.isEmpty || cleaned == currentInstruction) continue;
      // Skip purely generic follow-up turns without a topic.
      if (cleaned.length < 6) continue;
      return cleaned.length > 360 ? '${cleaned.substring(0, 360)}…' : cleaned;
    }
    return null;
  }

  /// Intercepts chat send when Pro Mode is active: immediately echoes the user
  /// message and a live pending progress card into the conversation stream so
  /// the composer clears right away, then parses attachments and submits the
  /// DSH job asynchronously, updating the card in-place when ready.
  Future<bool> handleInterceptSend(
    BuildContext context,
    EmbeddedComposerSendRequest request,
  ) async {
    final opt = activeOption;
    if (opt == null || !session.canUseTurtleProMode) return false;
    if (_submitting) return false;

    final instruction = request.text.trim();
    if (instruction.isEmpty) {
      if (context.mounted) {
        showDunesToast(
          context,
          '请输入需求说明（做什么或怎么修改）',
          kind: DunesToastKind.error,
        );
      }
      return false;
    }

    // Snapshot composer options before clearing one-shot attachments.
    final pickedSourceName = _pickedSourceName;
    final pickedSourceBytes = _pickedSourceBytes;
    final hasPptxDoc = request.documents.any(
      (d) => d.fileName.toLowerCase().endsWith('.pptx'),
    );
    final parent = (pickedSourceBytes == null && !hasPptxDoc)
        ? (_continueFromByConversation[request.conversationId] ??
              _pendingContinueJob)
        : null;
    final selectedSkill = _selectedSkill;
    final selectedKbScope = _selectedKbScope;
    final useKbEvidence = _useKbEvidence;
    final kbQuery = _kbQuery.trim();
    final targetPageCount = _targetPageCount;
    final scopePages = _parseScopePages();

    // Build immediate user message content so attachments appear in-stream right away.
    String? previewSourceName = pickedSourceName;
    final previewStyleRefs = <String>[];
    final previewOtherDocs = <String>[];
    final previewImages = <String>[];
    for (final doc in request.documents) {
      final lower = doc.fileName.toLowerCase();
      if (lower.endsWith('.pptx')) {
        previewSourceName = doc.fileName;
      } else if (_isImageFileName(doc.fileName)) {
        previewImages.add(doc.fileName);
      } else if (_isStyleRefFileName(doc.fileName)) {
        previewStyleRefs.add(doc.fileName);
      } else {
        previewOtherDocs.add(doc.fileName);
      }
    }
    for (final imgPath in request.imagePaths) {
      if (!imgPath.startsWith('data:')) {
        previewImages.add(_baseName(imgPath));
      }
    }

    final userTags = <String>['✦ 专业 · ${opt.shortLabel}'];
    if (parent != null) {
      userTags.add('续改 v${parent.version}');
    } else if (previewSourceName != null) {
      userTags.add('局部精修');
    } else if (previewStyleRefs.isNotEmpty) {
      userTags.add('风格参考生成');
    } else {
      userTags.add('从零生成');
    }
    final attachmentLines = <String>[];
    if (previewSourceName != null && parent == null) {
      attachmentLines.add('📎 原稿：$previewSourceName');
    }
    for (final name in previewStyleRefs) {
      attachmentLines.add('📎 风格/内容参考：$name');
    }
    for (final name in previewOtherDocs) {
      attachmentLines.add('📎 参考文档：$name');
    }
    if (previewImages.isNotEmpty) {
      attachmentLines.add('🖼️ 配图：${previewImages.join('、')}');
    }
    final userContent = [
      '[${userTags.join(' · ')}]',
      ...attachmentLines,
      instruction,
    ].join('\n');

    final shortTitle = instruction.replaceAll(RegExp(r'\s+'), ' ');
    final convTitle =
        '${opt.shortLabel}: ${shortTitle.length > 18 ? '${shortTitle.substring(0, 18)}…' : shortTitle}';

    final pendingId = 'pending_${DateTime.now().microsecondsSinceEpoch}';
    final initialStage = previewStyleRefs.isNotEmpty
        ? '正在读取「${previewStyleRefs.first}」并提取视觉风格…'
        : request.documents.isNotEmpty
        ? '正在解析附件与参考文档…'
        : '正在准备「${opt.title}」任务…';

    // Clear one-shot state immediately so composer is fresh for next message.
    _pickedSourceName = null;
    _pickedSourceBytes = null;
    _continueFromByConversation.remove(request.conversationId);
    _pendingContinueJob = null;
    if (_scopePages.isNotEmpty) {
      _scopePages = '';
    }

    _submitting = true;
    _updatePendingSubmission(
      pendingId,
      stage: initialStage,
      detail: previewStyleRefs.isNotEmpty
          ? '已识别风格参考文件：${previewStyleRefs.join('、')}'
          : '',
      stepIndex: 0,
    );

    final pendingJson = jsonEncode(<String, dynamic>{
      'pendingId': pendingId,
      'title': opt.title,
      'capability': opt.id,
      'stage': initialStage,
    });
    final pendingAssistantContent =
        '已收到请求，正在准备 **${opt.title}** 任务…\n'
        '<!--turtle_pro_pending:$pendingJson-->';

    // Capture a mounted-guarded toast callback before the async gap.
    void showErrorToast(String msg) {
      if (context.mounted) {
        showDunesToast(context, msg, kind: DunesToastKind.error);
      }
    }

    final String assistantMessageId;
    try {
      assistantMessageId = await request.appendMessages(
        userContent: userContent,
        assistantContent: pendingAssistantContent,
        conversationTitle: convTitle,
      );
    } catch (e) {
      _pendingSubmissions.remove(pendingId);
      _submitting = false;
      _submittingStage = '';
      notifyListeners();
      showErrorToast('发送消息失败：$e');
      return false;
    }

    // Run heavy attachment parsing, style prep, KB retrieval and job creation
    // asynchronously so the composer clears immediately.
    unawaited(
      _runProSubmitAsync(
        onErrorToast: showErrorToast,
        request: request,
        opt: opt,
        instruction: instruction,
        convTitle: convTitle,
        pendingId: pendingId,
        assistantMessageId: assistantMessageId,
        pickedSourceName: pickedSourceName,
        pickedSourceBytes: pickedSourceBytes,
        parent: parent,
        selectedSkill: selectedSkill,
        selectedKbScope: selectedKbScope,
        useKbEvidence: useKbEvidence,
        kbQuery: kbQuery,
        targetPageCount: targetPageCount,
        scopePages: scopePages,
      ),
    );
    return true;
  }

  Future<void> _runProSubmitAsync({
    required void Function(String message) onErrorToast,
    required EmbeddedComposerSendRequest request,
    required TurtleProModeOption opt,
    required String instruction,
    required String convTitle,
    required String pendingId,
    required String assistantMessageId,
    required String? pickedSourceName,
    required Uint8List? pickedSourceBytes,
    required TurtlePptJob? parent,
    required String selectedSkill,
    required String selectedKbScope,
    required bool useKbEvidence,
    required String kbQuery,
    required int? targetPageCount,
    required List<int> scopePages,
  }) async {
    try {
      String? sourceFileName = pickedSourceName;
      Uint8List? sourceBytes = pickedSourceBytes;
      final assets = <({String name, Uint8List bytes})>[];
      final referenceEvidence = <Map<String, dynamic>>[];
      ({String name, Uint8List bytes})? styleReference;
      var totalRefChars = 0;

      for (final doc in request.documents) {
        final lower = doc.fileName.toLowerCase();
        if (lower.endsWith('.pptx')) {
          final f = File(doc.path);
          if (await f.exists()) {
            final bytes = await f.readAsBytes();
            if (bytes.length > 50 * 1024 * 1024) {
              throw Exception('${doc.fileName} 超过 50MB 上限');
            }
            if (bytes.isNotEmpty) {
              sourceFileName = doc.fileName;
              sourceBytes = bytes;
            }
          }
        } else if (_isImageFileName(doc.fileName) && assets.length < 10) {
          final f = File(doc.path);
          if (await f.exists()) {
            final bytes = await f.readAsBytes();
            if (bytes.isNotEmpty && bytes.length <= 20 * 1024 * 1024) {
              assets.add((name: doc.fileName, bytes: bytes));
            }
          }
        } else {
          // Capture raw bytes for PDF / HTML so server can extract visual style
          // DNA (color palette, dark/light tone, font) alongside text content.
          if (styleReference == null && _isStyleRefFileName(doc.fileName)) {
            final f = File(doc.path);
            if (await f.exists()) {
              final rawBytes = await f.readAsBytes();
              if (rawBytes.isNotEmpty && rawBytes.length <= 30 * 1024 * 1024) {
                styleReference = (name: doc.fileName, bytes: rawBytes);
              }
            }
          }
          final extracted = await DocumentTextExtractor.extractResolved(
            path: doc.path,
            mime: _inferDocumentMime(doc.fileName, doc.mime),
            name: doc.fileName,
          );
          var text = extracted.text.trim();
          final isUnreadablePdf =
              text.isEmpty ||
              text == '[PDF] Unable to extract text from file.' ||
              text.startsWith('[[Failed to read PDF:');
          if (isUnreadablePdf) {
            if (styleReference == null) {
              throw Exception(
                '「${doc.fileName}」无法提取文字（可能是纯图片扫描件 PDF），请转文字版或截图上传',
              );
            }
            continue;
          }
          final remaining = 10500 - totalRefChars;
          if (remaining > 200) {
            if (text.length > remaining) {
              text = '${text.substring(0, remaining)}\n...(已截断)';
            }
            totalRefChars += text.length;
            referenceEvidence.add(<String, dynamic>{
              'id': 'ref_${referenceEvidence.length + 1}',
              'source_ref': '用户上传参考文档: ${doc.fileName}',
              'scope': 'user_attachment',
              'status': 'uploaded',
              'excerpt': text,
            });
          }
        }
      }

      for (final imgPath in request.imagePaths) {
        if (assets.length >= 10) break;
        if (imgPath.startsWith('data:')) continue;
        final f = File(imgPath);
        if (!await f.exists()) continue;
        final bytes = await f.readAsBytes();
        if (bytes.isEmpty || bytes.length > 20 * 1024 * 1024) continue;
        assets.add((name: _baseName(imgPath), bytes: bytes));
      }

      final effectiveParent = sourceBytes == null ? parent : null;
      final isCreate = effectiveParent == null && sourceBytes == null;
      var effectiveInstruction =
          isCreate && targetPageCount != null && !instruction.contains('页')
          ? '$instruction（约 $targetPageCount 页）'
          : instruction;

      // V5 A01: Build minimal necessary context strictly from effective local
      // history (loadSelectedContextMessages), never raw full history.
      final effectiveEntries = request.effectiveContextMessages
          .map(
            (m) => TurtleEffectiveContextEntry(
              role: m.role,
              content: m.content,
              isCompressionSummary: m.isCompressionSummary,
              isOpaqueNativeCompaction: m.isOpaqueNativeCompaction,
            ),
          )
          .toList(growable: false);
      final proCtx = TurtleContextSanitizer.buildEffectiveProContext(
        effectiveEntries,
        maxChars: 6000,
        maxTailMessages: 6,
      );

      // Preserve the ongoing conversation's topic when the user sends a short
      // follow-up like "参考这个pdf的风格做一版" without repeating the whole brief.
      final priorTopic = effectiveParent == null
          ? _extractPriorTopicPrompt(instruction, request.recentUserPrompts)
          : null;
      var effectiveKbQuery = kbQuery;
      if (proCtx.hasContext) {
        effectiveInstruction =
            '$effectiveInstruction\n\n${proCtx.contextBlock}';
        if (effectiveKbQuery.isEmpty && priorTopic != null) {
          effectiveKbQuery = priorTopic;
        }
      } else if (priorTopic != null) {
        effectiveInstruction =
            '$effectiveInstruction\n\n'
            '【当前对话历史需求参考（请延续以下业务主题，同时结合本次指令与新上传文件）】\n'
            '$priorTopic';
        if (effectiveKbQuery.isEmpty) {
          effectiveKbQuery = priorTopic;
        }
      }

      final keySeed = effectiveParent != null
          ? 'parent_${effectiveParent.jobId}'
          : isCreate
          ? 'create_${effectiveInstruction.hashCode}'
          : '${sourceFileName}_${sourceBytes!.length}';

      final hasUploadFiles =
          (sourceBytes != null && sourceBytes.isNotEmpty) ||
          (styleReference != null && styleReference.bytes.isNotEmpty) ||
          assets.isNotEmpty;
      final submitStage = hasUploadFiles
          ? '正在上传文件并提交「${opt.title}」任务…'
          : '正在提交「${opt.title}」任务到隔离沙箱…';
      final stageDetail = proCtx.hasMissingOlderBackground
          ? proCtx.warnings.first
          : proCtx.usedSummary
          ? '已关联本地压缩摘要与近期有效上下文'
          : (priorTopic != null ? '已自动关联当前会话主题上下文' : '');
      _updatePendingSubmission(
        pendingId,
        stage: submitStage,
        detail: stageDetail,
        stepIndex: 1,
      );

      final targetCapability = opt.id == 'ppt'
          ? (isCreate ? 'ppt_create' : 'ppt_edit')
          : opt.id;
      final execMode = isCreate
          ? TurtleProExecutionPolicy.decideExecutionMode(
              instruction: instruction,
              planFirstEnabled: _planFirstEnabled,
              hasParentJob: effectiveParent != null,
              scopePages: scopePages,
            )
          : 'direct';

      // Two-phase workflow: for broad from-scratch creations, enter `plan_first`
      // so the user can brainstorm & iteratively refine the outline before
      // launching heavy PPT/HTML/PDF rendering.
      if (execMode == 'plan_first') {
        _updatePendingSubmission(
          pendingId,
          stage: '正在调取授权资料并起草方案大纲（确认后再生成）…',
          detail: stageDetail,
          stepIndex: 1,
        );
        try {
          final dshApi = TurtleDshTasksApi(session);
          final dshTask = await dshApi.submitTask(
            requestId: 'plan_${pendingId}_${DateTime.now().millisecondsSinceEpoch}',
            preset: 'standard',
            prompt: effectiveInstruction,
            contextVersion: request.contextVersion,
            allowWebSearch: false,
            executionMode: 'plan_first',
          );
          _pendingPlanSpecs[dshTask.jobId] = _PendingApprovedPlanSpec(
            conversationId: request.conversationId,
            assistantMessageId: assistantMessageId,
            optTitle: opt.title,
            targetCapability: targetCapability,
            selectedSkill: selectedSkill,
            selectedKbScope: selectedKbScope,
            useKbEvidence: useKbEvidence,
            kbQuery: effectiveKbQuery,
            assets: assets,
            referenceEvidence: referenceEvidence,
            styleReference: styleReference,
            originalInstruction: effectiveInstruction,
            updateAssistantMessage: request.updateAssistantMessage,
          );
          final planMarker = jsonEncode(<String, dynamic>{
            'dshJobId': dshTask.jobId,
            'title': opt.title,
            'conversationId': request.conversationId,
          });
          await request.updateAssistantMessage(
            assistantMessageId,
            '已进入 **${opt.title} · 方案共创模式**，请先审阅并打磨大纲，确认后再开始正式生成：\n'
            '<!--turtle_pro_plan:$planMarker-->',
          );
          return;
        } catch (_) {
          // Graceful fallback to direct /ppt-jobs if DSH plan_first switch is disabled
        }
      }

      final api = TurtlePptJobsApi(session);
      var lastPct = -1;
      final job = await api.submitJob(
        sourceFileName: isCreate || effectiveParent != null
            ? null
            : sourceFileName,
        sourceBytes: isCreate || effectiveParent != null ? null : sourceBytes,
        parentJobId: effectiveParent?.jobId ?? '',
        instruction: effectiveInstruction,
        capability: targetCapability,
        skill: selectedSkill,
        kbScope: selectedKbScope,
        useKbEvidence: useKbEvidence,
        kbQuery: effectiveKbQuery,
        scopePages: isCreate ? const <int>[] : scopePages,
        assets: assets,
        evidence: referenceEvidence,
        styleReference: styleReference,
        idempotencyKey:
            '${keySeed}_${DateTime.now().millisecondsSinceEpoch ~/ 5000}',
        onUploadProgress: hasUploadFiles
            ? (progress) {
                final pct = (progress * 100).round().clamp(0, 100);
                if (pct == lastPct || (pct < 100 && (pct - lastPct).abs() < 5)) {
                  return;
                }
                lastPct = pct;
                _updatePendingSubmission(
                  pendingId,
                  stage: pct >= 100
                      ? '文件已上传，正在创建沙箱任务…'
                      : '正在上传文件并提交任务（$pct%）…',
                  detail: priorTopic != null ? '已自动关联当前会话主题上下文' : '',
                  stepIndex: pct >= 100 ? 2 : 1,
                );
              }
            : null,
      );

      TurtleProJobMonitor.instance.track(
        session,
        job.jobId,
        conversationId: request.conversationId,
        title: convTitle,
      );

      final markerJson = jsonEncode(<String, dynamic>{
        'jobId': job.jobId,
        'capability': opt.id,
        'title': opt.title,
        'version': job.version,
        'conversationId': request.conversationId,
      });
      final assistantContent =
          '已提交 **${opt.title}** 任务，正在隔离沙箱中执行，你可以继续对话或离开页面。\n'
          '<!--turtle_pro_job:$markerJson-->';

      _pendingSubmissions.remove(pendingId);
      _submitting = false;
      _submittingStage = '';
      notifyListeners();

      await request.updateAssistantMessage(
        assistantMessageId,
        assistantContent,
      );
    } catch (e) {
      _pendingSubmissions.remove(pendingId);
      _submitting = false;
      _submittingStage = '';
      notifyListeners();

      final errMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      try {
        await request.updateAssistantMessage(
          assistantMessageId,
          '⚠️ 提交 **${opt.title}** 任务失败：$errMsg\n\n请调整说明或重新上传文件后再试。',
        );
      } catch (_) {}
      onErrorToast('提交专业任务失败：$errMsg');
    }
  }
}

/// Compact "✦ 专业" pill placed in the chat input bar's bottom-left toolbar.
/// Tapping opens a capability picker menu (PPT today, more capabilities later).
class TurtleProModeTriggerButton extends StatelessWidget {
  const TurtleProModeTriggerButton({
    super.key,
    required this.controller,
  });

  final TurtleProModeController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final activeOpt = controller.activeOption;
        final isActive = activeOpt != null;
        final cs = Theme.of(context).colorScheme;
        final inactiveFg = cs.onSurface.withValues(alpha: isDark ? 0.72 : 0.65);
        final inactiveBorder = cs.outline.withValues(
          alpha: isDark ? 0.32 : 0.26,
        );

        return Tooltip(
          message: isActive ? '当前：${activeOpt.title}' : '切换专业模式',
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openCapabilityPicker(context),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: isActive ? null : Colors.transparent,
                gradient: isActive
                    ? const LinearGradient(
                        colors: [kTurtleProAccent, kTurtleProAccentEnd],
                      )
                    : null,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isActive ? Colors.transparent : inactiveBorder,
                  width: 0.85,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isActive ? activeOpt.icon : Icons.auto_awesome_outlined,
                    size: 14,
                    color: isActive ? Colors.white : inactiveFg,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isActive ? activeOpt.shortLabel : '专业',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive ? Colors.white : inactiveFg,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 14,
                    color: isActive
                        ? Colors.white.withValues(alpha: 0.9)
                        : inactiveFg,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openCapabilityPicker(BuildContext context) async {
    unawaited(controller.ensureCatalogLoaded());
    final screen = MediaQuery.sizeOf(context);
    final isWide = screen.width >= 680;
    if (!isWide) {
      FocusScope.of(context).unfocus();
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => SafeArea(
          top: false,
          child: _ProCapabilityPickerPanel(
            controller: controller,
            isBottomSheet: true,
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
        ),
      );
      return;
    }

    final box = context.findRenderObject() as RenderBox?;
    final anchor = box != null
        ? box.localToGlobal(Offset.zero)
        : Offset(screen.width * 0.2, screen.height - 100);
    const panelWidth = 340.0;
    final left = anchor.dx.clamp(12.0, (screen.width - panelWidth - 12.0).clamp(12.0, screen.width));
    final bottom = (screen.height - anchor.dy + 8.0).clamp(12.0, screen.height - 120.0);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭专业能力菜单',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (dialogCtx, _, _) => Stack(
        children: [
          Positioned(
            left: left,
            bottom: bottom,
            width: panelWidth,
            child: Material(
              color: Colors.transparent,
              child: _ProCapabilityPickerPanel(
                controller: controller,
                isBottomSheet: false,
                onClose: () => Navigator.of(dialogCtx).pop(),
              ),
            ),
          ),
        ],
      ),
      transitionBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(
            CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
          ),
          alignment: Alignment.bottomLeft,
          child: child,
        ),
      ),
    );
  }
}

class _ProCapabilityPickerPanel extends StatelessWidget {
  const _ProCapabilityPickerPanel({
    required this.controller,
    required this.isBottomSheet,
    required this.onClose,
  });

  final TurtleProModeController controller;
  final bool isBottomSheet;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF181B24) : Colors.white;
    final border = isDark ? const Color(0xFF2C3242) : const Color(0xFFE5E9F2);
    final textPrimary = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final opts = controller.options;
        final activeId = controller.activeCapabilityId;

        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: isBottomSheet
                ? const BorderRadius.vertical(top: Radius.circular(20))
                : BorderRadius.circular(16),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          padding: EdgeInsets.fromLTRB(
            14,
            isBottomSheet ? 10 : 14,
            14,
            isBottomSheet ? 16 : 12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isBottomSheet)
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [kTurtleProAccent, kTurtleProAccentEnd],
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '专业模式',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          '在对话流内直接交付 · 隔离沙箱执行',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (controller.loadingCatalog)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: kTurtleProAccent,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              for (final opt in opts) ...[
                _CapabilityMenuItem(
                  option: opt,
                  selected: activeId == opt.id,
                  isDark: isDark,
                  border: border,
                  textPrimary: textPrimary,
                  muted: muted,
                  onTap: (!opt.enabled || opt.comingSoon)
                      ? null
                      : () {
                          controller.selectCapability(opt.id);
                          onClose();
                        },
                ),
                const SizedBox(height: 6),
              ],
              if (activeId != null) ...[
                Divider(height: 12, color: border),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    controller.exitProMode();
                    onClose();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 15,
                          color: muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '退出专业模式（回到普通对话）',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CapabilityMenuItem extends StatelessWidget {
  const _CapabilityMenuItem({
    required this.option,
    required this.selected,
    required this.isDark,
    required this.border,
    required this.textPrimary,
    required this.muted,
    required this.onTap,
  });

  final TurtleProModeOption option;
  final bool selected;
  final bool isDark;
  final Color border;
  final Color textPrimary;
  final Color muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final tileBg = selected
        ? kTurtleProAccent.withValues(alpha: isDark ? 0.20 : 0.08)
        : (isDark ? const Color(0xFF1F2430) : const Color(0xFFF8FAFC));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Opacity(
        opacity: disabled ? 0.55 : 1.0,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: tileBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? kTurtleProAccent.withValues(alpha: 0.55)
                  : border,
              width: selected ? 1.1 : 0.8,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: kTurtleProAccent.withValues(
                    alpha: selected ? 0.18 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  option.icon,
                  size: 17,
                  color: isDark ? const Color(0xFFA5B4FC) : kTurtleProAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            option.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: option.comingSoon
                                ? muted.withValues(alpha: 0.16)
                                : kTurtleProAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            option.comingSoon ? '即将上线' : option.badge,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: option.comingSoon
                                  ? muted
                                  : (isDark
                                        ? const Color(0xFFA5B4FC)
                                        : kTurtleProAccent),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      option.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Padding(
                  padding: EdgeInsets.only(left: 6, top: 2),
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 17,
                    color: kTurtleProAccent,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact inline banner rendered inside the composer box when Pro Mode is active.
/// Shows the active capability pill, optional continuation badge, and an
/// expandable advanced-options popover button.
class TurtleProComposerBanner extends StatelessWidget {
  const TurtleProComposerBanner({
    super.key,
    required this.controller,
    required this.conversationId,
  });

  final TurtleProModeController controller;
  final String? conversationId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final opt = controller.activeOption;
        if (opt == null) return const SizedBox.shrink();

        final isDark = Theme.of(context).brightness == Brightness.dark;
        final continueJob = controller.continueFromJobFor(conversationId);
        final hasSource = controller.hasPickedSource;
        final isEditContext = hasSource || continueJob != null;
        final border = isDark
            ? kTurtleProAccent.withValues(alpha: 0.30)
            : kTurtleProAccent.withValues(alpha: 0.20);
        final bg = isDark
            ? kTurtleProAccent.withValues(alpha: 0.12)
            : kTurtleProAccent.withValues(alpha: 0.06);
        final chipBg = isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.88);
        final textColor = isDark
            ? const Color(0xFFC7D2FE)
            : const Color(0xFF3730A3);
        final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

        Widget optionChip({
          required IconData icon,
          required String label,
          bool highlighted = false,
          bool showArrow = true,
          VoidCallback? onTap,
        }) {
          final fg = highlighted ? textColor : muted;
          return InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
              decoration: BoxDecoration(
                color: highlighted
                    ? kTurtleProAccent.withValues(alpha: isDark ? 0.22 : 0.10)
                    : chipBg,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: highlighted
                      ? kTurtleProAccent.withValues(alpha: 0.45)
                      : border,
                  width: 0.7,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 12.5, color: fg),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: highlighted
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                  if (showArrow) ...[
                    const SizedBox(width: 1),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 13,
                      color: fg,
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: bg,
            border: Border(bottom: BorderSide(color: border, width: 0.7)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (controller.submitting) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: kTurtleProAccent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          controller.submittingStage.isNotEmpty
                              ? controller.submittingStage
                              : '正在提交「${opt.title}」任务，请稍候…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                LinearProgressIndicator(
                  minHeight: 2.5,
                  color: kTurtleProAccent,
                  backgroundColor: kTurtleProAccent.withValues(alpha: 0.14),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
              // Active capability badge with quick exit
              Container(
                padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
                decoration: BoxDecoration(
                  color: kTurtleProAccent.withValues(
                    alpha: isDark ? 0.28 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(opt.icon, size: 13, color: textColor),
                    const SizedBox(width: 4),
                    Text(
                      '专业 · ${opt.shortLabel}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(width: 2),
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: controller.exitProMode,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: textColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 1. Style / Skill quick picker
              optionChip(
                icon: Icons.palette_outlined,
                label: '风格：${controller.selectedSkillLabel()}',
                highlighted: controller.selectedSkill != 'auto',
                onTap: () => _showSkillPicker(context, controller),
              ),
              // 2. KB Scope quick picker
              optionChip(
                icon: Icons.auto_stories_outlined,
                label: '知识库：${controller.selectedKbLabel()}',
                highlighted:
                    !controller.useKbEvidence ||
                    controller.selectedKbScope != 'authorized',
                onTap: () => _showAdvancedOptionsDialog(context, controller),
              ),
              // 2b. Plan-First brainstorm toggle
              optionChip(
                icon: controller.planFirstEnabled
                    ? Icons.forum_outlined
                    : Icons.bolt_rounded,
                label: controller.planFirstEnabled ? '先打磨大纲' : '直接生成',
                highlighted: controller.planFirstEnabled,
                onTap: () => controller.updateOptions(
                  planFirstEnabled: !controller.planFirstEnabled,
                ),
              ),
              // 3. Page count (when creating from scratch) OR Scope pages (when editing)
              if (!isEditContext && opt.supportsScopePages) ...[
                optionChip(
                  icon: Icons.layers_outlined,
                  label: controller.targetPageCount == null
                      ? '页数：自动'
                      : '约 ${controller.targetPageCount} 页',
                  highlighted: controller.targetPageCount != null,
                  onTap: () => _showPageCountPicker(context, controller),
                ),
                optionChip(
                  icon: Icons.upload_file_rounded,
                  label: '传原稿(.pptx)',
                  showArrow: false,
                  onTap: () => controller.pickSourcePptx(
                    context,
                    conversationId: conversationId,
                  ),
                ),
              ],
              if (hasSource)
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(
                      alpha: isDark ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.slideshow_rounded,
                        size: 13,
                        color: Color(0xFFD97706),
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Text(
                          controller.pickedSourceName ?? '原稿.pptx',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: controller.clearPickedSource,
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (continueJob != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(
                      alpha: isDark ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.history_edu_rounded,
                        size: 13,
                        color: Color(0xFF10B981),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '基于 v${continueJob.version} 续改',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(width: 2),
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () =>
                            controller.clearContinueFromJob(conversationId),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: Color(0xFF10B981),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (isEditContext && opt.supportsScopePages)
                optionChip(
                  icon: Icons.pin_outlined,
                  label: controller.scopePages.trim().isEmpty
                      ? '锁定页码：自动'
                      : '锁定第 ${controller.scopePages.trim()} 页',
                  highlighted: controller.scopePages.trim().isNotEmpty,
                  onTap: () => _showAdvancedOptionsDialog(context, controller),
                ),
            ],
          ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSkillPicker(
    BuildContext context,
    TurtleProModeController controller,
  ) async {
    FocusScope.of(context).unfocus();
    unawaited(controller.ensureCatalogLoaded());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF161922) : Colors.white;
        final border = isDark
            ? const Color(0xFF2B3140)
            : const Color(0xFFE6EAF2);
        final textPrimary = isDark
            ? const Color(0xFFF1F5F9)
            : const Color(0xFF0F172A);
        final muted = isDark
            ? const Color(0xFF94A3B8)
            : const Color(0xFF64748B);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 520),
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) {
                final allSkills = controller.catalog?.skills ?? const [];
                final activeId = controller.activeCapabilityId ?? 'ppt';
                final isHtml = activeId.toLowerCase().contains('html');
                final skills = allSkills.where((sk) {
                  if (sk.category.isEmpty ||
                      sk.category == 'auto' ||
                      sk.category == 'design') {
                    return true;
                  }
                  return isHtml ? sk.category == 'html' : sk.category == 'ppt';
                }).toList(growable: false);
                return Container(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                    border: Border.all(color: border),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: border,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                        Text(
                          '选择 PPT 风格 / Skill',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (skills.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: controller.loadingCatalog
                                  ? const CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: kTurtleProAccent,
                                    )
                                  : Text(
                                      '暂无可选风格，将使用智能匹配',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: muted,
                                      ),
                                    ),
                            ),
                          )
                        else
                          Flexible(
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: skills.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 6),
                              itemBuilder: (_, i) {
                                final sk = skills[i];
                                final selected =
                                    controller.selectedSkill == sk.id;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    controller.updateOptions(skill: sk.id);
                                    Navigator.of(sheetCtx).pop();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? kTurtleProAccent.withValues(
                                              alpha: isDark ? 0.20 : 0.08,
                                            )
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: selected
                                            ? kTurtleProAccent.withValues(
                                                alpha: 0.5,
                                              )
                                            : border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                sk.title,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: textPrimary,
                                                ),
                                              ),
                                              if (sk.description.isNotEmpty) ...[
                                                const SizedBox(height: 3),
                                                Text(
                                                  sk.description,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: muted,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        if (selected)
                                          const Icon(
                                            Icons.check_circle_rounded,
                                            size: 18,
                                            color: kTurtleProAccent,
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _showPageCountPicker(
    BuildContext context,
    TurtleProModeController controller,
  ) async {
    FocusScope.of(context).unfocus();
    const choices = <int?>[null, 8, 12, 16, 20];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF161922) : Colors.white;
        final border = isDark
            ? const Color(0xFF2B3140)
            : const Color(0xFFE6EAF2);
        final textPrimary = isDark
            ? const Color(0xFFF1F5F9)
            : const Color(0xFF0F172A);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
                border: Border.all(color: border),
              ),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Text(
                      '期望页数（从零生成）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in choices)
                          ChoiceChip(
                            label: Text(c == null ? '自动决定' : '约 $c 页'),
                            selected: controller.targetPageCount == c,
                            onSelected: (_) {
                              if (c == null) {
                                controller.updateOptions(
                                  clearTargetPageCount: true,
                                );
                              } else {
                                controller.updateOptions(targetPageCount: c);
                              }
                              Navigator.of(sheetCtx).pop();
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showAdvancedOptionsDialog(
    BuildContext context,
    TurtleProModeController controller,
  ) async {
    unawaited(controller.ensureCatalogLoaded());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: _ProAdvancedOptionsSheet(
              controller: controller,
              onClose: () => Navigator.of(sheetCtx).pop(),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProAdvancedOptionsSheet extends StatefulWidget {
  const _ProAdvancedOptionsSheet({
    required this.controller,
    required this.onClose,
  });

  final TurtleProModeController controller;
  final VoidCallback onClose;

  @override
  State<_ProAdvancedOptionsSheet> createState() =>
      _ProAdvancedOptionsSheetState();
}

class _ProAdvancedOptionsSheetState extends State<_ProAdvancedOptionsSheet> {
  late final TextEditingController _pagesCtrl = TextEditingController(
    text: widget.controller.scopePages,
  );
  late final TextEditingController _kbQueryCtrl = TextEditingController(
    text: widget.controller.kbQuery,
  );

  @override
  void dispose() {
    _pagesCtrl.dispose();
    _kbQueryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF161922) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1E2230) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF2B3140) : const Color(0xFFE6EAF2);
    final textPrimary = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final cat = widget.controller.catalog;
        final opt = widget.controller.activeOption;
        final scopes = cat?.kbScopes ?? const <TurtleProKBScope>[];
        final skills = cat?.skills ?? const <TurtleProSkill>[];

        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: border),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: border,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(
                        Icons.tune_rounded,
                        size: 18,
                        color: kTurtleProAccent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${opt?.title ?? '专业模式'} · 高级选项',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onClose,
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (opt?.supportsScopePages ?? true) ...[
                    Text(
                      '锁定页码（可选）',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _pagesCtrl,
                      onChanged: (v) =>
                          widget.controller.updateOptions(scopePages: v),
                      style: TextStyle(fontSize: 13, color: textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '留空自动定位；填写如：8, 12, 18 则强制锁定其他页',
                        hintStyle: TextStyle(fontSize: 12, color: muted),
                        filled: true,
                        fillColor: cardBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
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
                    ),
                    const SizedBox(height: 14),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '提交时自动检索并附带知识库证据',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                            ),
                            Text(
                              '复用沙丘统一知识库权限体系',
                              style: TextStyle(fontSize: 11.5, color: muted),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: widget.controller.useKbEvidence,
                        activeTrackColor: kTurtleProAccent,
                        onChanged: (v) =>
                            widget.controller.updateOptions(useKbEvidence: v),
                      ),
                    ],
                  ),
                  if (widget.controller.useKbEvidence) ...[
                    if (scopes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in scopes)
                            ChoiceChip(
                              label: Text(
                                s.available ? s.title : '${s.title}（未开通）',
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected:
                                  widget.controller.selectedKbScope == s.id,
                              onSelected: s.available
                                  ? (_) => widget.controller.updateOptions(
                                      kbScope: s.id,
                                    )
                                  : null,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _kbQueryCtrl,
                      onChanged: (v) =>
                          widget.controller.updateOptions(kbQuery: v),
                      style: TextStyle(fontSize: 13, color: textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '指定知识库检索关键词（可选，留空自动按需求检索）',
                        hintStyle: TextStyle(fontSize: 12, color: muted),
                        filled: true,
                        fillColor: cardBg,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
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
                    ),
                  ],
                  if (skills.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Skill 策略',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final sk in skills)
                          ChoiceChip(
                            label: Text(
                              sk.title.split('（').first,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: widget.controller.selectedSkill == sk.id,
                            onSelected: (_) =>
                                widget.controller.updateOptions(skill: sk.id),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Inline chat message card for Turtle Pro Mode jobs (progress, diff, download,
/// save to Drive, retry, and one-tap continue-editing in the same conversation).
class TurtleProJobMessageCard extends StatefulWidget {
  const TurtleProJobMessageCard({
    super.key,
    required this.session,
    required this.jobId,
    required this.title,
    this.conversationId,
    this.controller,
    this.initialJob,
    this.onAfterContinueSelected,
  });

  final AuthSession session;
  final String jobId;
  final String title;
  final String? conversationId;
  final TurtleProModeController? controller;
  final TurtlePptJob? initialJob;
  final VoidCallback? onAfterContinueSelected;

  static final RegExp _kMarkerRe = RegExp(
    r'<!--turtle_pro_job:(\{.*?\})-->',
    dotAll: true,
  );

  static final RegExp _kPendingMarkerRe = RegExp(
    r'<!--turtle_pro_pending:(\{.*?\})-->',
    dotAll: true,
  );

  static final RegExp _kPlanMarkerRe = RegExp(
    r'<!--turtle_pro_plan:(\{.*?\})-->',
    dotAll: true,
  );

  static Widget? maybeBuild(
    BuildContext context, {
    required AuthSession session,
    required String rawMessageContent,
    TurtleProModeController? controller,
  }) {
    final planMatch = _kPlanMarkerRe.firstMatch(rawMessageContent);
    if (planMatch != null) {
      try {
        final decoded = jsonDecode(planMatch.group(1)!);
        if (decoded is Map) {
          final dshJobId = (decoded['dshJobId'] ?? '').toString().trim();
          final title = (decoded['title'] ?? 'PPT 制作与精修').toString().trim();
          final convId = (decoded['conversationId'] ?? '').toString().trim();
          if (dshJobId.isNotEmpty) {
            return _TurtleProPlanLiveCard(
              key: ValueKey<String>('turtle_pro_plan:$dshJobId'),
              session: session,
              dshJobId: dshJobId,
              title: title.isEmpty ? 'PPT 制作与精修' : title,
              conversationId: convId.isEmpty ? null : convId,
              controller: controller,
            );
          }
        }
      } catch (_) {}
    }
    final pendingMatch = _kPendingMarkerRe.firstMatch(rawMessageContent);
    if (pendingMatch != null) {
      try {
        final decoded = jsonDecode(pendingMatch.group(1)!);
        if (decoded is Map) {
          final pendingId = (decoded['pendingId'] ?? '').toString().trim();
          final title = (decoded['title'] ?? 'PPT 制作与精修').toString().trim();
          final fallbackStage = (decoded['stage'] ?? '正在准备任务…')
              .toString()
              .trim();
          if (pendingId.isNotEmpty) {
            return _TurtleProPendingCard(
              key: ValueKey<String>('turtle_pro_pending:$pendingId'),
              pendingId: pendingId,
              title: title.isEmpty ? 'PPT 制作与精修' : title,
              fallbackStage: fallbackStage,
              controller: controller,
            );
          }
        }
      } catch (_) {}
    }
    final m = _kMarkerRe.firstMatch(rawMessageContent);
    if (m == null) return null;
    try {
      final decoded = jsonDecode(m.group(1)!);
      if (decoded is! Map) return null;
      final jobId = (decoded['jobId'] ?? '').toString().trim();
      if (jobId.isEmpty) return null;
      final title = (decoded['title'] ?? 'PPT 制作与精修').toString().trim();
      final convId = (decoded['conversationId'] ?? '').toString().trim();
      return TurtleProJobMessageCard(
        key: ValueKey<String>('turtle_pro_job:$jobId'),
        session: session,
        jobId: jobId,
        title: title.isEmpty ? 'PPT 制作与精修' : title,
        conversationId: convId.isEmpty ? null : convId,
        controller: controller,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  State<TurtleProJobMessageCard> createState() =>
      _TurtleProJobMessageCardState();
}

class _TurtleProJobMessageCardState extends State<TurtleProJobMessageCard>
    with WidgetsBindingObserver {
  static const List<({String id, String label})> _kSteps = [
    (id: 'retrieving_kb', label: '查知识库'),
    (id: 'queued', label: '排队'),
    (id: 'inspecting', label: '读原稿'),
    (id: 'planning_with_dsh', label: 'DSH规划'),
    (id: 'applying_edits', label: '改写'),
    (id: 'verifying_structure', label: '校验'),
    (id: 'done', label: '完成'),
  ];

  late TurtlePptJobsApi _api = TurtlePptJobsApi(widget.session);
  late TurtlePptJob? _job = widget.initialJob;
  String? _loadError;
  Timer? _pollTimer;
  int _pollEpoch = 0;
  bool _paused = false;
  bool _downloading = false;
  bool _savingToDrive = false;
  bool _retrying = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachMonitorListener(widget.jobId);
    if (_job == null || !_job!.isTerminal) {
      _fetchAndPoll();
    }
  }

  ValueNotifier<TurtlePptJob?>? _monitorNotifier;

  void _attachMonitorListener(String jobId) {
    _detachMonitorListener();
    final n = TurtleProJobMonitor.instance.jobNotifier(jobId);
    _monitorNotifier = n;
    n.addListener(_onMonitorJobUpdate);
  }

  void _detachMonitorListener() {
    _monitorNotifier?.removeListener(_onMonitorJobUpdate);
    _monitorNotifier = null;
  }

  void _onMonitorJobUpdate() {
    final latest = _monitorNotifier?.value;
    if (!mounted || latest == null || latest.jobId != widget.jobId) return;
    setState(() {
      _job = latest;
      _loadError = null;
    });
    if (latest.isTerminal) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  void didUpdateWidget(covariant TurtleProJobMessageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final identityChanged =
        oldWidget.session.userId != widget.session.userId ||
        oldWidget.session.apiBase.trim() != widget.session.apiBase.trim();
    if (identityChanged || oldWidget.session.token != widget.session.token) {
      _api = TurtlePptJobsApi(widget.session);
    }
    if (identityChanged) {
      _pollEpoch++;
      _pollTimer?.cancel();
      _pollTimer = null;
      _job = null;
      _loadError = null;
      return;
    }
    if (oldWidget.jobId != widget.jobId) {
      _pollEpoch++;
      _pollTimer?.cancel();
      _job = null;
      _loadError = null;
      _attachMonitorListener(widget.jobId);
      _fetchAndPoll();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      if (_job == null || !_job!.isTerminal) {
        _fetchAndPoll();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _paused = true;
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detachMonitorListener();
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchAndPoll() async {
    await _pollOnce();
    if (!mounted || _paused) return;
    if (_job != null && !_job!.isTerminal) {
      // Single-channel sync (V5.1 T5.2): delegate ongoing polling to
      // TurtleProJobMonitor instead of running a second overlapping 1.8s timer.
      TurtleProJobMonitor.instance.track(
        widget.session,
        widget.jobId,
        conversationId: widget.conversationId,
      );
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) async {
      if (_paused || !mounted) {
        _pollTimer?.cancel();
        return;
      }
      await _pollOnce();
      if (_job != null && _job!.isTerminal) {
        _pollTimer?.cancel();
        _pollTimer = null;
      }
    });
  }

  Future<void> _pollOnce() async {
    final epoch = _pollEpoch;
    final ownerId = widget.session.userId;
    final apiBase = widget.session.apiBase.trim();
    try {
      final job = await _api.getJob(widget.jobId);
      if (!mounted ||
          _pollEpoch != epoch ||
          widget.session.userId != ownerId ||
          widget.session.apiBase.trim() != apiBase) {
        return;
      }
      setState(() {
        _job = job;
        _loadError = null;
      });
      if (!job.isTerminal) {
        TurtleProJobMonitor.instance.track(
          widget.session,
          job.jobId,
          conversationId: widget.conversationId,
        );
      }
    } catch (e) {
      if (!mounted ||
          _pollEpoch != epoch ||
          widget.session.userId != ownerId ||
          widget.session.apiBase.trim() != apiBase) {
        return;
      }
      if (_job == null) {
        setState(() => _loadError = e.toString());
      }
    }
  }

  int _stepIndexFor(TurtlePptJob job) {
    if (job.isSucceeded) return _kSteps.length - 1;
    if (job.step == 'repairing_with_dsh') return 4;
    final idx = _kSteps.indexWhere((s) => s.id == job.step);
    return idx >= 0 ? idx : 0;
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatElapsed(int ms) {
    final sec = (ms / 1000).floor();
    if (sec < 60) return '${sec}s';
    final min = sec ~/ 60;
    final rem = sec % 60;
    return '${min}m ${rem.toString().padLeft(2, '0')}s';
  }

  Future<void> _download(TurtlePptJob job) async {
    if (!job.isSucceeded || _downloading) return;
    setState(() => _downloading = true);
    try {
      final bytes = await _api.downloadFile(
        jobId: job.jobId,
        storedName: job.storedName,
      );
      final fileName = job.fileName.isNotEmpty ? job.fileName : 'edited.pptx';
      final saved = await saveBytesAsFile(bytes, fileName);
      if (!mounted) return;
      if (saved != null && saved.isNotEmpty) {
        showDunesToast(context, '已保存 $fileName');
        try {
          await openLocalFile(saved);
        } catch (_) {}
      } else {
        showDunesToast(context, '已开始下载');
      }
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '下载失败：$e', kind: DunesToastKind.error);
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _saveToDrive(TurtlePptJob job) async {
    if (!job.isSucceeded || _savingToDrive) return;
    setState(() => _savingToDrive = true);
    final drive = NativeDriveService(session: widget.session);
    try {
      final spaces = await drive.fetchSpaces();
      final hasAnyWritable = spaces.any((s) => s.canEdit);
      if (!hasAnyWritable) {
        if (mounted) {
          showDunesToast(context, '未找到可写入的微盘空间', kind: DunesToastKind.error);
        }
        return;
      }
      if (!mounted) return;
      final target = await pickWritableDriveSpaceForProSave(context, spaces);
      if (target == null || !target.canEdit) {
        return;
      }
      if (mounted) {
        showDunesToast(context, '正在上传到微盘「${target.name}」…');
      }
      final bytes = await _api.downloadFile(
        jobId: job.jobId,
        storedName: job.storedName,
      );
      final fileName = job.fileName.isNotEmpty ? job.fileName : 'edited.pptx';
      await drive.uploadBytes(
        spaceId: target.id,
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeTypeForProDeliverable(fileName),
      );
      if (mounted) {
        showDunesToast(context, '已存入微盘「${target.name}」：$fileName');
      }
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '存入微盘失败：$e', kind: DunesToastKind.error);
      }
    } finally {
      if (mounted) setState(() => _savingToDrive = false);
    }
  }

  Future<void> _cancel(TurtlePptJob job) async {
    if (_cancelling) return;
    setState(() => _cancelling = true);
    try {
      final updated = await _api.cancelJob(job.jobId);
      _pollTimer?.cancel();
      TurtleProJobMonitor.instance.untrack(job.jobId);
      TurtleProJobMonitor.instance.publishJob(updated);
      if (mounted) {
        setState(() => _job = updated);
        if (updated.isSucceeded) {
          showDunesToast(context, '任务已完成，仍可打开成品');
        } else {
          showDunesToast(context, '已取消任务');
        }
      }
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '取消失败：$e', kind: DunesToastKind.error);
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _retry(TurtlePptJob job) async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final restarted = await _api.retryJob(job.jobId);
      if (!mounted) return;
      setState(() => _job = restarted);
      TurtleProJobMonitor.instance.track(
        widget.session,
        restarted.jobId,
        conversationId: widget.conversationId,
      );
      showDunesToast(context, '已免重传原稿，重新进入 DSH 队列执行');
      _startPolling();
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '重试失败：$e', kind: DunesToastKind.error);
      }
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF181C26) : Colors.white;
    final border = isDark ? const Color(0xFF2B3245) : const Color(0xFFE4E8F4);
    final textPrimary = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final job = _job;

    return Container(
      constraints: const BoxConstraints(maxWidth: 520),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: kTurtleProAccent.withValues(alpha: 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      padding: const EdgeInsets.all(14),
      child: job == null
          ? _buildLoadingOrError(textPrimary, muted)
          : _buildJobBody(job, isDark, border, textPrimary, muted),
    );
  }

  Widget _buildLoadingOrError(Color textPrimary, Color muted) {
    if (_loadError != null) {
      return Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '加载任务状态失败：$_loadError',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
          TextButton(onPressed: _fetchAndPoll, child: const Text('重试')),
        ],
      );
    }
    return Row(
      children: [
        const SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: kTurtleProAccent,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '正在同步 ${widget.title} 任务状态…',
          style: TextStyle(fontSize: 12.5, color: muted),
        ),
      ],
    );
  }

  Widget _buildJobBody(
    TurtlePptJob job,
    bool isDark,
    Color border,
    Color textPrimary,
    Color muted,
  ) {
    final isRunning = !job.isTerminal;
    final isFailed = job.status == 'failed';
    final isCancelled = job.status == 'cancelled';
    final statusColor = job.isSucceeded
        ? const Color(0xFF10B981)
        : isFailed
        ? const Color(0xFFEF4444)
        : isCancelled
        ? muted
        : kTurtleProAccent;
    final statusLabel = job.isSucceeded
        ? '已完成'
        : isFailed
        ? '执行失败'
        : isCancelled
        ? '已取消'
        : job.status == 'queued'
        ? (job.queuePosition > 0 ? '排队中 (#${job.queuePosition})' : '排队中')
        : '执行中';

    final stepIdx = _stepIndexFor(job);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header row
        Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [kTurtleProAccent, kTurtleProAccentEnd],
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.slideshow_rounded,
                size: 16,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: kTurtleProAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      'v${job.version}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: kTurtleProAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isRunning) ...[
                    SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (job.elapsedMs > 0 || job.repairRound > 0 || job.evidenceCount > 0) ...[
          const SizedBox(height: 6),
          Text(
            [
              if (job.elapsedMs > 0) '耗时 ${_formatElapsed(job.elapsedMs)}',
              if (job.repairRound > 0) '自动修复第 ${job.repairRound} 轮',
              if (job.evidenceCount > 0) '引用 ${job.evidenceCount} 条知识库/参考证据',
            ].join(' · '),
            style: TextStyle(fontSize: 11, color: muted),
          ),
        ],
        if (job.evidenceRefs.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(
                alpha: isDark ? 0.14 : 0.07,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.28),
                width: 0.7,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.auto_stories_rounded,
                    size: 13.5,
                    color: Color(0xFF10B981),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '已引用知识库/参考 (${job.evidenceCount})：${job.evidenceRefs.take(4).join('、')}${job.evidenceRefs.length > 4 ? ' 等' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? const Color(0xFF6EE7B7)
                          : const Color(0xFF047857),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        // Progress stepper while running
        if (isRunning) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 4,
              color: kTurtleProAccent,
              backgroundColor: kTurtleProAccent.withValues(alpha: 0.14),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '当前阶段：${_kSteps[stepIdx].label}（第 ${stepIdx + 1}/${_kSteps.length} 步）',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: kTurtleProAccent,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (int i = 0; i < _kSteps.length; i++) ...[
                if (i > 0)
                  Expanded(
                    child: Container(
                      height: 2,
                      color: i <= stepIdx
                          ? kTurtleProAccent
                          : border.withValues(alpha: 0.8),
                    ),
                  ),
                Column(
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < stepIdx
                            ? kTurtleProAccent
                            : i == stepIdx
                            ? kTurtleProAccent.withValues(alpha: 0.18)
                            : Colors.transparent,
                        border: Border.all(
                          color: i <= stepIdx ? kTurtleProAccent : border,
                          width: 1.4,
                        ),
                      ),
                      child: i < stepIdx
                          ? const Icon(
                              Icons.check_rounded,
                              size: 11,
                              color: Colors.white,
                            )
                          : i == stepIdx
                          ? Center(
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: kTurtleProAccent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _kSteps[i].label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: i == stepIdx
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: i <= stepIdx ? textPrimary : muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _cancelling ? null : () => _cancel(job),
              style: TextButton.styleFrom(
                foregroundColor: muted,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.stop_circle_outlined, size: 15),
              label: Text(_cancelling ? '取消中…' : '取消任务'),
            ),
          ),
        ],
        // Succeeded deliverable card
        if (job.isSucceeded) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1F2433) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.slideshow_rounded,
                    size: 18,
                    color: Color(0xFFD97706),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.fileName.isNotEmpty ? job.fileName : 'edited.pptx',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (job.size > 0) _formatSize(job.size),
                          if (job.touchedPages.isNotEmpty)
                            '改动第 ${job.touchedPages.join('、')} 页',
                        ].join(' · '),
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _downloading ? null : () => _download(job),
                style: FilledButton.styleFrom(
                  backgroundColor: kTurtleProAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                icon: _downloading
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.download_rounded, size: 15),
                label: Text(_downloading ? '下载中…' : '下载并打开'),
              ),
              OutlinedButton.icon(
                onPressed: _savingToDrive ? null : () => _saveToDrive(job),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  side: BorderSide(color: border),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                icon: const Icon(Icons.cloud_upload_outlined, size: 15),
                label: Text(_savingToDrive ? '上传中…' : '存微盘'),
              ),
              if (widget.controller != null)
                OutlinedButton.icon(
                  onPressed: () {
                    widget.controller!.setContinueFromJob(
                      widget.conversationId,
                      job,
                    );
                    widget.onAfterContinueSelected?.call();
                    showDunesToast(
                      context,
                      '已选中 v${job.version}，直接在下方输入修改指令即可续改',
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kTurtleProAccent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    side: BorderSide(
                      color: kTurtleProAccent.withValues(alpha: 0.45),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.edit_note_rounded, size: 15),
                  label: const Text('继续修改此版本'),
                ),
            ],
          ),
        ],
        // Failed / cancelled footer
        if (isFailed || isCancelled) ...[
          if (job.error.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(
                  alpha: isDark ? 0.14 : 0.07,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                job.error,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark
                      ? const Color(0xFFFCA5A5)
                      : const Color(0xFFB91C1C),
                ),
              ),
            ),
          ],
          if (job.canRetry) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _retrying ? null : () => _retry(job),
                style: FilledButton.styleFrom(
                  backgroundColor: kTurtleProAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: Text(_retrying ? '重试中…' : '免重传重试'),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// In-stream live progress card shown immediately after the user hits Send,
/// while attachments are parsed, style DNA is prepared, KB is queried, and the
/// DSH sandbox job is created. Morphs into [TurtleProJobMessageCard] in-place.
class _TurtleProPendingCard extends StatelessWidget {
  const _TurtleProPendingCard({
    super.key,
    required this.pendingId,
    required this.title,
    required this.fallbackStage,
    this.controller,
  });

  final String pendingId;
  final String title;
  final String fallbackStage;
  final TurtleProModeController? controller;

  static const List<String> _kPendingSteps = ['解析附件', '风格与资料', '创建任务'];

  @override
  Widget build(BuildContext context) {
    final ctrl = controller;
    if (ctrl == null) {
      return _buildCard(context, stage: fallbackStage, detail: '', stepIndex: 0, active: false);
    }
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final state = ctrl.pendingSubmissionFor(pendingId);
        if (state == null) {
          return _buildCard(
            context,
            stage: '任务提交已中断，请重新发送',
            detail: '',
            stepIndex: 0,
            active: false,
          );
        }
        return _buildCard(
          context,
          stage: state.stage,
          detail: state.detail,
          stepIndex: state.stepIndex,
          active: true,
        );
      },
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required String stage,
    required String detail,
    required int stepIndex,
    required bool active,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF171B24) : const Color(0xFFFDFDFF);
    final border = isDark ? const Color(0xFF2B3140) : const Color(0xFFE3E7F4);
    final textPrimary = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxWidth: 520),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [kTurtleProAccent, kTurtleProAccentEnd],
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.slideshow_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (active ? kTurtleProAccent : muted).withValues(
                    alpha: isDark ? 0.24 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active) ...[
                      const SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: kTurtleProAccent,
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      active ? '准备中' : '已中断',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: active ? kTurtleProAccent : muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (active) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 4,
                color: kTurtleProAccent,
                backgroundColor: kTurtleProAccent.withValues(alpha: 0.14),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            stage,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: active ? kTurtleProAccent : muted,
            ),
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              detail,
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ],
          if (active) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                for (int i = 0; i < _kPendingSteps.length; i++) ...[
                  if (i > 0)
                    Expanded(
                      child: Container(
                        height: 2,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        color: i <= stepIndex
                            ? kTurtleProAccent
                            : border.withValues(alpha: 0.8),
                      ),
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        i < stepIndex
                            ? Icons.check_circle_rounded
                            : i == stepIndex
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 14,
                        color: i <= stepIndex ? kTurtleProAccent : muted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _kPendingSteps[i],
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: i == stepIndex
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: i <= stepIndex ? textPrimary : muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingApprovedPlanSpec {
  const _PendingApprovedPlanSpec({
    required this.conversationId,
    required this.assistantMessageId,
    required this.optTitle,
    required this.targetCapability,
    required this.selectedSkill,
    required this.selectedKbScope,
    required this.useKbEvidence,
    required this.kbQuery,
    required this.assets,
    required this.referenceEvidence,
    required this.styleReference,
    required this.originalInstruction,
    required this.updateAssistantMessage,
  });

  final String conversationId;
  final String assistantMessageId;
  final String optTitle;
  final String targetCapability;
  final String selectedSkill;
  final String selectedKbScope;
  final bool useKbEvidence;
  final String kbQuery;
  final List<({String name, Uint8List bytes})> assets;
  final List<Map<String, dynamic>> referenceEvidence;
  final ({String name, Uint8List bytes})? styleReference;
  final String originalInstruction;
  final Future<void> Function(String messageId, String content)
  updateAssistantMessage;
}

/// Live in-chat card for `<!--turtle_pro_plan:...-->`:
/// Polls `TurtleDshTasksApi` during `plan_first` & `revise-plan`, displays
/// [TurtleProPlanApprovalCard] for unlimited user refinement rounds, and
/// morphs into [TurtleProJobMessageCard] once the user confirms.
class _TurtleProPlanLiveCard extends StatefulWidget {
  const _TurtleProPlanLiveCard({
    super.key,
    required this.session,
    required this.dshJobId,
    required this.title,
    this.conversationId,
    this.controller,
  });

  final AuthSession session;
  final String dshJobId;
  final String title;
  final String? conversationId;
  final TurtleProModeController? controller;

  @override
  State<_TurtleProPlanLiveCard> createState() => _TurtleProPlanLiveCardState();
}

class _TurtleProPlanLiveCardState extends State<_TurtleProPlanLiveCard> {
  late TurtleDshTasksApi _api = TurtleDshTasksApi(widget.session);
  TurtleDshTaskRecord? _record;
  String _planText = '';
  int _loadedPlanVersion = 0;
  String? _error;
  bool _busy = false;
  Timer? _pollTimer;
  int _pollEpoch = 0;

  @override
  void initState() {
    super.initState();
    _pollOnce();
  }

  @override
  void didUpdateWidget(covariant _TurtleProPlanLiveCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final idChanged =
        oldWidget.session.userId != widget.session.userId ||
        oldWidget.session.apiBase.trim() != widget.session.apiBase.trim();
    if (idChanged || oldWidget.session.token != widget.session.token) {
      _api = TurtleDshTasksApi(widget.session);
    }
    if (idChanged || oldWidget.dshJobId != widget.dshJobId) {
      _pollEpoch++;
      _pollTimer?.cancel();
      _record = null;
      _planText = '';
      _loadedPlanVersion = 0;
      _error = null;
      if (!idChanged) _pollOnce();
    }
  }

  @override
  void dispose() {
    _pollEpoch++;
    _pollTimer?.cancel();
    super.dispose();
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer(const Duration(seconds: 2), _pollOnce);
  }

  Future<void> _pollOnce() async {
    final epoch = _pollEpoch;
    try {
      final rec = await _api.getTask(widget.dshJobId);
      if (!mounted || _pollEpoch != epoch) return;
      String nextText = _planText;
      int nextVer = _loadedPlanVersion;
      if (rec.isAwaitingPlanApproval && rec.planVersion > _loadedPlanVersion) {
        final raw = await _api.downloadResult(widget.dshJobId);
        if (!mounted || _pollEpoch != epoch) return;
        try {
          final parsed = jsonDecode(utf8.decode(raw));
          if (parsed is Map && parsed['text'] is String) {
            nextText = (parsed['text'] as String).trim();
          }
        } catch (_) {
          nextText = utf8.decode(raw, allowMalformed: true).trim();
        }
        nextVer = rec.planVersion;
      }
      setState(() {
        _record = rec;
        _planText = nextText;
        _loadedPlanVersion = nextVer;
        _error = null;
        if (rec.isAwaitingPlanApproval || rec.isTerminal) {
          _busy = false;
        }
      });
      if (!rec.isAwaitingPlanApproval && !rec.isTerminal) {
        _schedulePoll();
      }
    } catch (e) {
      if (!mounted || _pollEpoch != epoch) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  Future<void> _handleRevise(String feedback) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.revisePlan(jobId: widget.dshJobId, feedback: feedback);
      if (!mounted) return;
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '修订大纲失败：$e';
      });
    }
  }

  Future<void> _handleConfirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ctrl = widget.controller;
      if (ctrl != null && ctrl.hasPendingPlanSpec(widget.dshJobId)) {
        await ctrl.executeApprovedPlan(
          dshJobId: widget.dshJobId,
          approvedPlanText: _planText,
        );
      } else {
        await _api.confirmPlan(jobId: widget.dshJobId);
        if (mounted) _schedulePoll();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '启动生成失败：$e';
      });
    }
  }

  Future<void> _handleCancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ctrl = widget.controller;
      if (ctrl != null && ctrl.hasPendingPlanSpec(widget.dshJobId)) {
        await ctrl.cancelPendingPlan(widget.dshJobId);
      } else {
        await _api.cancelTask(widget.dshJobId);
      }
      if (mounted) {
        setState(() => _busy = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '取消失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rec = _record;
    if (_error != null) {
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            '方案共创异常：$_error',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      );
    }
    if (rec != null && rec.isAwaitingPlanApproval && _planText.isNotEmpty) {
      return TurtleProPlanApprovalCard(
        planVersion: rec.planVersion,
        planText: _planText,
        busy: _busy,
        onRevise: _handleRevise,
        onConfirm: _handleConfirm,
        onCancel: _handleCancel,
      );
    }
    if (rec != null && rec.phase == 'cancelled') {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Text('已取消方案共创。', style: TextStyle(fontSize: 12.5)),
      );
    }
    if (rec != null && rec.phase == 'failed') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          '方案起草失败（${rec.errorCode ?? 'ERROR'}），请重试。',
          style: TextStyle(
            fontSize: 12.5,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _loadedPlanVersion > 0
                    ? '正在按你的意见打磨第 ${_loadedPlanVersion + 1} 版方案大纲…'
                    : '正在调取授权知识库与经营数据，起草「${widget.title}」方案大纲…',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
