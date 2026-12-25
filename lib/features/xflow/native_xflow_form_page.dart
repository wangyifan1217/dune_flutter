import 'computer_subsidy.dart';
import 'hr_approval_fields.dart';

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import '../funding_proposal/funding_proposal_opener.dart';
import '../proposal_intake/proposal_intake_overlay.dart';
import 'xflow_detail_logic.dart';
import 'proposal_reference_picker.dart';
import 'xflow_approval_flow_ui.dart';
import 'xflow_form_styles.dart';
import 'xflow_form_renderer.dart';
import 'xflow_linkage.dart';
import 'xflow_models.dart';
import 'xflow_service.dart';
import 'xflow_shared_widgets.dart';
import 'proposal_upload_config.dart';
import 'electronic_reimbursement_form.dart';
import 'xflow_bill_cascade.dart';
import 'xflow_upload_field.dart' show xflowInvoiceSubmitProblem;

class NativeXflowFormPage extends StatefulWidget {
  const NativeXflowFormPage({
    super.key,
    required this.session,
    required this.navigation,
    required this.templateKey,
    required this.editProposalId,
    required this.onSubmitted,
    this.editBusinessType = 'PROPOSAL',
    this.backScreen = 'B3',
    this.onDeleted,
    this.initialLinkedProposal,
    this.service,
    this.entryCategory,
  });

  final AuthSession session;
  final DunesNavigationController navigation;
  final String templateKey;
  final Map<String, dynamic>? initialLinkedProposal;
  final XflowService? service;
  final int? editProposalId;

  /// 第二个参数为业务类型；非 PROPOSAL 时应跳转动态审批详情。
  final void Function(int businessId, String businessType) onSubmitted;
  final String editBusinessType;

  /// 返回 / 删除后跳转的目标屏（新建来自 B3，编辑草稿来自 B14）。
  final String backScreen;

  /// 草稿删除成功后的回调（用于刷新来源列表）。
  final VoidCallback? onDeleted;

  /// `biz` 从业务审批打开，`adm` 从非业务审批打开。
  final String? entryCategory;

  @override
  State<NativeXflowFormPage> createState() => _NativeXflowFormPageState();
}

class _NativeXflowFormPageState extends State<NativeXflowFormPage>
    with WidgetsBindingObserver {
  late final XflowService _service;
  XflowTemplateDetail? _template;
  String _hrError = '';
  bool _syncingGoals = false;
  Future<void> _refreshGoals() async {
    if (_syncingGoals) return;
    setState(() => _syncingGoals = true);
    try {
      final data = await _service.fetchHrPrefill(
        templateKey: widget.templateKey,
      );
      if (!mounted) return;
      setState(() {
        _values['hireDate'] = data['hireDate'] ?? '';
        _values['probationSnapshot'] = data['probationSnapshot'] ?? [];
        _hrError = data['syncError']?.toString() ?? '';
      });
    } catch (_) {
      if (mounted) setState(() => _hrError = '同步失败，请重试');
    } finally {
      if (mounted) setState(() => _syncingGoals = false);
    }
  }

  XflowProposalDetail? _editingDetail;
  XflowSubmissionDetail? _editingSubmission;
  Map<String, dynamic> _detailConfig = const {};
  final Map<String, dynamic> _values = <String, dynamic>{};
  List<Map<String, dynamic>> _ccRules = const [];
  bool _loading = true;
  bool _ccLoading = true;
  String? _error;
  String? _loadFailureDetails;
  String? _draftRecoveryWarning;
  String? _ccError;
  bool _submitting = false;
  bool _checkingPolicy = false;

  String? get _entryCategory =>
      _launchEntry(_values['entryCategory']) ??
      _launchEntry(widget.entryCategory);

  /// 模板要求关联提案，或者是从提案内发起（带着当前提案）时，都展示关联提案卡片。
  bool get _proposalLinkRequired =>
      !(widget.templateKey == 'finance-promotion-payment' &&
          _values['businessCategory'] == '易推宝返佣') &&
      (_template?.raw['proposalLinkRequired'] == true ||
          (widget.initialLinkedProposal != null &&
              !_isEditing &&
              (_template?.fields.any(
                    (field) => field.key == 'linkedProposal',
                  ) ??
                  false)));
  bool get _showProposalLink =>
      _proposalLinkRequired ||
      (widget.templateKey == 'finance-promotion-payment' &&
          _values['businessCategory'] == '易推宝返佣');
  bool _submitSucceeded = false;
  int? _draftProposalId;

  /// 自动保存草稿对应的业务类型（非销售模板也可能拿到服务端草稿 id）。
  String? _draftBusinessType;
  Timer? _autosaveTimer;
  int _autosaveSeq = 0;
  String _autosaveHint = '填写中将自动保存草稿';
  bool _autosaving = false;

  /// 保存进行中又有新编辑时置位，finally 里补一次 schedule，避免 silent drop。
  bool _needsAutosave = false;
  Map<int, String> _stageUserNames = const {};
  Map<int, Map<String, dynamic>> _applicantProfiles = const {};

  /// 仅渲染 preview-approval 返回的 stages；失败不回退模板全量列表。
  List<Map<String, dynamic>>? _previewStages;
  Timer? _previewTimer;
  int _previewSeq = 0;
  bool _previewFailed = false;
  bool _previewLoading = false;
  bool _keyboardWasVisible = false;

  void _dismissKeyboard() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && !focus.hasPrimaryFocus) {
      focus.unfocus();
      return;
    }
    focus?.unfocus();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    final keyboardVisible =
        WidgetsBinding
            .instance
            .platformDispatcher
            .views
            .first
            .viewInsets
            .bottom >
        0;
    if (_keyboardWasVisible && !keyboardVisible) {
      _dismissKeyboard();
    }
    _keyboardWasVisible = keyboardVisible;
  }

  String? _launchEntry(dynamic raw) {
    if (raw == null) return null;
    final text = raw.toString().trim().toLowerCase();
    if (text == 'biz' || text == 'adm') return text;
    return null;
  }

  bool get _isEditing =>
      widget.editProposalId != null && widget.editProposalId! > 0;
  bool get _isDynamicSubmission =>
      _isEditing && widget.editBusinessType.toUpperCase() != 'PROPOSAL';

  /// 模板自身的业务类型（新建非销售表单时 editBusinessType 仍可能是 PROPOSAL）。
  String get _templateBusinessType {
    final raw = _template?.raw;
    if (raw != null) {
      final nested = raw['template'];
      if (nested is Map) {
        final bt = (nested['businessType'] ?? '').toString().trim();
        if (bt.isNotEmpty) return bt;
      }
      final bt = (raw['businessType'] ?? '').toString().trim();
      if (bt.isNotEmpty) return bt;
    }
    final edit = widget.editBusinessType.trim();
    return edit.isEmpty ? 'PROPOSAL' : edit;
  }

  bool get _isNonProposalTemplate =>
      _templateBusinessType.toUpperCase() != 'PROPOSAL';

  /// 本地草稿桶的业务类型：新建非销售表单用模板类型，其余跟编辑上下文。
  String get _localDraftBusinessType => _isNonProposalTemplate
      ? _templateBusinessType
      : (widget.editBusinessType.trim().isEmpty
            ? 'PROPOSAL'
            : widget.editBusinessType);

  String get _trackedDraftBusinessType {
    final tracked = (_draftBusinessType ?? '').trim();
    if (tracked.isNotEmpty) return tracked;
    return _localDraftBusinessType;
  }

  String get _editingStatus => _isDynamicSubmission
      ? (_editingSubmission?.status.toLowerCase() ?? '')
      : (_editingDetail?.status.toLowerCase() ?? '');
  bool get _isDelegatedPendingInitiate =>
      _isEditing &&
      (_editingDetail?.status.toLowerCase() == 'pending_initiate');

  int? get _activeDraftId =>
      _draftProposalId ??
      (widget.editProposalId != null && widget.editProposalId! > 0
          ? widget.editProposalId
          : null);

  bool get _canAutosave {
    if (_loading ||
        _submitting ||
        _submitSucceeded ||
        _isDelegatedPendingInitiate) {
      return false;
    }
    final st = _editingStatus;
    if (st.isEmpty) return true;
    return st == 'draft' ||
        st == 'rejected' ||
        st == 'withdrawn' ||
        st == 'pending_initiate';
  }

  bool _isDelegatedClearActionKind(String kind) {
    final k = kind.trim().toLowerCase();
    return k == 'clear-form' ||
        k == 'clear_form' ||
        k == 'clearform' ||
        k == 'reset-form';
  }

  /// 仅创建人本人的草稿(DRAFT)可删除；已推送的「待发起」由代发起人处理，不在此删除。
  bool get _canDeleteDraft {
    if (!_isEditing) return false;
    if (_isDynamicSubmission) {
      final st = _editingSubmission?.status.toUpperCase() ?? '';
      if (st != 'DRAFT') return false;
      final createdBy = _editingSubmission?.createdById ?? 0;
      return createdBy > 0 && createdBy == widget.session.userId;
    }
    final st = _editingDetail?.status.toUpperCase() ?? '';
    if (st != 'DRAFT') return false;
    final createdBy = _editingDetail?.createdById ?? 0;
    return createdBy > 0 && createdBy == widget.session.userId;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service =
        widget.service ??
        XflowService(session: widget.session, templateKey: widget.templateKey);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autosaveTimer?.cancel();
    _previewTimer?.cancel();
    // 离开页：先本地再服务端；不走带 setState 的 _runAutosave。
    if (_canAutosave && XflowService.hasMeaningfulDraftValues(_values)) {
      unawaited(_flushAutosaveLeaving(Map<String, dynamic>.from(_values)));
    }
    super.dispose();
  }

  Future<void> _flushAutosaveLeaving(Map<String, dynamic> values) async {
    if (!XflowService.hasMeaningfulDraftValues(values)) return;
    final payload = Map<String, dynamic>.from(values);
    try {
      await _service.saveLocalDraft(
        payload,
        businessType: _localDraftBusinessType,
        businessId: _activeDraftId,
      );
    } catch (_) {}
    try {
      if (_isDynamicSubmission) {
        await _service.updateSubmissionDraft(
          businessType: widget.editBusinessType,
          businessId: widget.editProposalId!,
          formValues: payload,
        );
      } else {
        await _service.submitDraft(
          formValues: payload,
          proposalId: _activeDraftId,
          templateKey: widget.templateKey,
        );
      }
    } catch (_) {}
  }

  List<Map<String, dynamic>> get _displayApprovalStages =>
      _previewStages ?? const <Map<String, dynamic>>[];

  String? get _approvalEmptyHint {
    if (_previewLoading && _previewStages == null) {
      return '正在预览审批流…';
    }
    if (_previewFailed && _previewStages == null) {
      return '暂无法预览审批流';
    }
    return null;
  }

  void _scheduleApprovalPreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_refreshApprovalPreview());
    });
  }

  Future<void> _refreshApprovalPreview() async {
    final key = widget.templateKey.trim();
    if (key.isEmpty) return;
    final seq = ++_previewSeq;
    if (mounted) {
      setState(() {
        _previewLoading = true;
        if (_previewStages == null) _previewFailed = false;
      });
    }
    try {
      final stages = await _service.previewApproval(
        templateKey: key,
        formData: Map<String, dynamic>.from(_values),
      );
      if (!mounted || seq != _previewSeq) return;
      final names = await _service.fetchUserDisplayNames(
        collectApproverIdsFromStages(stages),
      );
      if (!mounted || seq != _previewSeq) return;
      setState(() {
        _previewStages = stages;
        _previewFailed = false;
        _previewLoading = false;
        _stageUserNames = names;
      });
    } catch (_) {
      if (!mounted || seq != _previewSeq) return;
      setState(() {
        _previewLoading = false;
        // 保留上一次成功预览；首次失败则空态提示，绝不回退模板全量 stages。
        if (_previewStages == null) _previewFailed = true;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // inactive 常见于弹层/选人，勿取消 debounce；paused/hidden/detached 才刷盘。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _autosaveTimer?.cancel();
      unawaited(_runAutosave(silent: true, forceLocalFirst: true));
    }
  }

  void _scheduleAutosave() {
    if (!_canAutosave) return;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 800), () {
      unawaited(_runAutosave(silent: true));
    });
  }

  Future<void> _runAutosave({
    bool silent = true,
    bool forceLocalFirst = false,
  }) async {
    if (!_canAutosave) return;
    if (!XflowService.hasMeaningfulDraftValues(_values)) return;
    if (_autosaving && !forceLocalFirst) {
      _needsAutosave = true;
      return;
    }
    final seq = ++_autosaveSeq;
    _autosaving = true;
    _needsAutosave = false;
    if (mounted && silent) {
      setState(() => _autosaveHint = '正在自动保存…');
    }
    try {
      if (forceLocalFirst) {
        await _service.saveLocalDraft(
          Map<String, dynamic>.from(_values),
          businessType: _localDraftBusinessType,
          businessId: _activeDraftId,
        );
      }
      if (_isDynamicSubmission) {
        await _service.updateSubmissionDraft(
          businessType: widget.editBusinessType,
          businessId: widget.editProposalId!,
          formValues: Map<String, dynamic>.from(_values),
        );
      } else {
        // 销售 / 非销售统一走模板草稿 API；后端按 businessType 分流落库。
        final res = await _service.submitDraft(
          formValues: Map<String, dynamic>.from(_values),
          proposalId: _activeDraftId,
          templateKey: widget.templateKey,
        );
        final pid = _int(res['proposalId'] ?? res['businessId'] ?? res['id']);
        if (pid > 0) _draftProposalId = pid;
        final bt = (res['businessType'] ?? _templateBusinessType)
            .toString()
            .trim();
        if (bt.isNotEmpty) _draftBusinessType = bt;
        final code = '${res['applicationNo'] ?? res['code'] ?? ''}'.trim();
        if (code.isNotEmpty &&
            '${_values['applicationNo'] ?? ''}'.trim().isEmpty) {
          _values['applicationNo'] = code;
        }
      }
      if (!mounted || seq != _autosaveSeq) return;
      setState(() => _autosaveHint = '已自动保存');
      if (!silent) showDunesToast(context, '草稿已保存');
    } catch (_) {
      await _service.saveLocalDraft(
        Map<String, dynamic>.from(_values),
        businessType: _localDraftBusinessType,
        businessId: _activeDraftId,
      );
      if (!mounted || seq != _autosaveSeq) return;
      setState(() => _autosaveHint = '网络异常，已暂存到本机');
      if (!silent) {
        showDunesToast(context, '网络不可用，草稿已暂存到本机');
      }
    } finally {
      _autosaving = false;
      if (_needsAutosave && mounted) {
        _needsAutosave = false;
        _scheduleAutosave();
      }
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _loadFailureDetails = null;
      _draftRecoveryWarning = null;
      _ccLoading = true;
      _ccError = null;
    });
    // Attach error handling immediately; a fast CC failure must not escape
    // while the main template/draft requests are still running.
    unawaited(_loadCcRules());
    var loadStage = 'template';
    try {
      var entry = _launchEntry(widget.entryCategory);
      XflowSubmissionDetail? editingSubmission;
      if (_isDynamicSubmission) {
        loadStage = 'submission';
        editingSubmission = await _service.fetchSubmissionDetail(
          businessType: widget.editBusinessType,
          businessId: widget.editProposalId!,
        );
        entry =
            _launchEntry(editingSubmission.formData['entryCategory']) ?? entry;
      }
      loadStage = 'template';
      var template = applyElectronicReimbursementTemplate(
        await _service.fetchTemplateDetail(
          templateKey: widget.templateKey,
          entryCategory: entry,
        ),
      );
      // 先挂上模板，便于 _localDraftBusinessType 取到真实业务类型。
      _template = template;
      var local = <String, dynamic>{};
      if (widget.initialLinkedProposal == null || _isEditing) {
        try {
          local = await _service.loadLocalDraft(
            businessType: _localDraftBusinessType,
            businessId: widget.editProposalId,
          );
        } catch (error, stackTrace) {
          _draftRecoveryWarning = '本机草稿暂时无法恢复，可继续填写；已有草稿未删除。';
          developer.log(
            'Local draft recovery failed',
            name: 'dunes.xflow',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      _values
        ..clear()
        ..addAll(local);
      if (widget.initialLinkedProposal != null && !_isEditing) {
        _values['linkedProposal'] = widget.initialLinkedProposal;
      }
      applyLinkedProposalProject(_values);
      if (entry == 'biz' || entry == 'adm') {
        _values['entryCategory'] = entry;
      }
      XflowProposalDetail? detail;
      if (editingSubmission != null) {
        _editingSubmission = editingSubmission;
        _values.addAll(editingSubmission.formData);
        if (entry == 'biz' || entry == 'adm') {
          _values['entryCategory'] = entry;
        }
        _draftBusinessType = widget.editBusinessType;
      } else if (_isEditing) {
        loadStage = 'submission';
        detail = await _service.fetchProposalDetail(widget.editProposalId!);
        _mergeProposalToForm(detail);
        _draftProposalId = widget.editProposalId;
        _draftBusinessType = 'PROPOSAL';
      }
      Map<String, dynamic> detailCfg = const {};
      try {
        detailCfg = await _service.fetchDetailConfig(
          templateKey: widget.templateKey,
        );
      } catch (_) {}
      // 初次渲染前先重算计算字段（如印花税），避免编辑/草稿预填时显示为空。
      loadStage = 'defaults';
      template = await _applySubmitterDefaults(template);
      if (_isEditing) {
        stripCopiedApprovalTitle(_values, [
          widget.session.displayName ?? '',
          _editingSubmission?.createdByName ?? '',
          detail?.ownerName ?? '',
        ]);
      }
      if (!mounted) return;
      if (!_isEditing &&
          widget.templateKey != 'finance-promotion-payment' &&
          _proposalLinkRequired &&
          parseLinkedProposalId(_values['linkedProposal']) <= 0) {
        loadStage = 'proposal-picker';
        final selected = await showCompletedProposalPicker(context, _service);
        if (!mounted) return;
        if (selected == null) {
          widget.navigation.back();
          return;
        }
        _values['linkedProposal'] = selected;
      }
      applyLinkedProposalProject(_values);
      if (!_isEditing) await _ensureApplicationNo();
      setState(() {
        _template = template;
        _editingDetail = detail;
        _detailConfig = detailCfg;
        _loading = false;
        _autosaveHint = _canAutosave ? '填写中将自动保存草稿' : '';
      });
      // 条件阶段 / 人名补齐走预览接口，不本地拼审批链。
      unawaited(_refreshApprovalPreview());
    } catch (e, stackTrace) {
      if (!mounted) return;
      developer.log(
        'Approval form load failed: ${widget.templateKey} / $loadStage',
        name: 'dunes.xflow',
        error: e,
        stackTrace: stackTrace,
      );
      setState(() {
        _error = friendlyErrorText(e, fallback: '审批表单加载失败，请重试或联系管理员');
        _loadFailureDetails = [
          '审批表单加载失败',
          'time=${DateTime.now().toUtc().toIso8601String()}',
          'platform=${kIsWeb ? 'web' : defaultTargetPlatform.name}',
          'template=${widget.templateKey}',
          'stage=$loadStage',
          'errorType=${e.runtimeType}',
          'stack=${stackTrace.toString().split('\n').take(8).join('\n')}',
          if (e is XflowRequestException) ...[
            'httpStatus=${e.statusCode}',
            'path=${e.path}',
          ],
        ].join('\n');
        _loading = false;
      });
    }
  }

  Future<void> _loadCcRules() async {
    try {
      final rules = await _service.fetchCcRulesList(
        templateKey: widget.templateKey,
      );
      if (!mounted) return;
      setState(() {
        _ccRules = rules;
        _ccLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ccError = friendlyErrorText(e);
        _ccLoading = false;
      });
    }
  }

  /// 重算计算只读字段（印花税等）与 layout 联动，需在 _values 变化后调用。
  void _recompute() {
    final template = _template;
    if (template == null) return;
    XflowLinkage.recompute(template.fields, template.layout, _values);
    if (widget.templateKey == hrLaborChangeKey) {
      _values['title'] = hrLaborChangeTitle(_values['effectiveDate']);
    }
    if (widget.templateKey == kElectronicReimbursementTemplateKey) {
      applyElectronicReimbursementSettlement(_values);
    }
  }

  Future<XflowTemplateDetail> _applySubmitterDefaults(
    XflowTemplateDetail template,
  ) async {
    final actorId = widget.session.userId;
    final actorName = (widget.session.displayName ?? '').trim().isNotEmpty
        ? widget.session.displayName!.trim()
        : widget.session.phone;
    var submitterId = actorId;
    var submitterName = actorName;
    var fields = template.fields;
    _applicantProfiles = const {};
    if (widget.session.userType.toUpperCase() == 'ORG' &&
        widget.templateKey == kElectronicReimbursementTemplateKey &&
        actorName == '朱虹旭') {
      try {
        final matches = await _service.searchOrgUsers('郑咏熹');
        final target = matches
            .where((row) {
              final name = (row['displayName'] ?? row['name'] ?? '')
                  .toString()
                  .trim();
              return name == '郑咏熹';
            })
            .toList(growable: false);
        if (target.length == 1) {
          final delegatedId = _int(
            target.single['userId'] ?? target.single['id'],
          );
          if (delegatedId > 0) {
            final ownProfile = await _service.fetchOrgUserProfile(
              userId: actorId,
              displayName: actorName,
            );
            final delegatedProfile = await _service.fetchOrgUserProfile(
              userId: delegatedId,
              displayName: '郑咏熹',
            );
            _applicantProfiles = {
              actorId: _submitterProfile(ownProfile),
              delegatedId: delegatedProfile ?? <String, dynamic>{},
            };
            fields = [
              for (final field in template.fields)
                if (field.key == 'applicant')
                  XflowField.fromJson({
                    ...field.raw,
                    'type': 'select',
                    'readonly': false,
                    'readOnly': false,
                    'defaultFrom': null,
                    'dataSource': null,
                    'placeholder': '请选择申请人',
                    'options': [
                      {'label': actorName, 'value': '$actorId'},
                      {'label': '郑咏熹', 'value': '$delegatedId'},
                    ],
                  })
                else
                  field,
            ];
            final existing = _values['applicant'];
            final existingId = existing is Map
                ? _int(existing['userId'] ?? existing['id'])
                : _int(existing);
            submitterId = existingId == delegatedId ? delegatedId : actorId;
            submitterName = submitterId == delegatedId ? '郑咏熹' : actorName;
            _values['applicant'] = '$submitterId';
            _applyApplicantProfile(_applicantProfiles[submitterId]);
          }
        }
      } catch (_) {}
    }
    Map<String, dynamic>? profile;
    try {
      profile = await _service.fetchOrgUserProfile(
        userId: submitterId,
        displayName: submitterName,
      );
    } catch (_) {}
    applySubmitterDefaults(
      fields: fields,
      values: _values,
      userId: submitterId,
      displayName: submitterName,
      profile: submitterId == actorId ? _submitterProfile(profile) : profile,
    );
    if (widget.templateKey.startsWith('hr-')) {
      fields = await _applyHrPrefillAndOptions(fields);
    }
    XflowLinkage.recompute(fields, template.layout, _values);
    return XflowTemplateDetail(
      templateKey: template.templateKey,
      title: template.title,
      fields: fields,
      stages: template.stages,
      layout: template.layout,
      raw: template.raw,
    );
  }

  Future<List<XflowField>> _applyHrPrefillAndOptions(
    List<XflowField> fields,
  ) async {
    final key = widget.templateKey;
    if (key == 'hr-recruitment' && !_values.containsKey('probationGoals')) {
      final old = [
        for (var i = 1; i <= 3; i++)
          if (_values['probationGoal$i'] != null)
            {
              'goal': _values['probationGoal$i'],
              'metric1': _values['probationMetric$i'],
            },
      ];
      if (old.isNotEmpty) _values['probationGoals'] = old;
    }
    if (key == 'hr-onboarding') {
      _values.remove('postApprovalStatus');
      _applyHrDerivedValues('probationBaseSalary');
      _applyHrDerivedValues('regularBaseSalary');
    }
    if (key == hrLaborChangeKey) {
      _values['initiatorName'] = widget.session.displayName ?? '';
      _values['departmentName'] = widget.session.departmentName;
      _values['title'] = hrLaborChangeTitle(_values['effectiveDate']);
    }
    try {
      final prefill = await _service.fetchHrPrefill(templateKey: key);
      _hrError = '';
      if (key == hrLaborChangeKey) {
        for (final k in ['initiatorName', 'departmentName']) {
          _values[k] = prefill[k] ?? _values[k];
        }
      } else if (key == computerKey) {
        _values.remove('applicantType');
        for (final k in ['initiatorName', 'departmentName', 'postCategory']) {
          _values[k] = prefill[k] ?? '';
        }
        updateComputerAmounts(_values);
      } else if (key == 'hr-probation' || key == 'hr-resignation') {
        for (final k in [
          'initiatorName',
          'departmentName',
          'jobTitle',
          'hireDate',
        ]) {
          _values[k] = prefill[k] ?? '';
        }
        if (key == 'hr-probation') {
          _values['probationSnapshot'] = prefill['probationSnapshot'] ?? [];
          _hrError = prefill['syncError']?.toString() ?? '';
          if ((_values['confirmationDate'] ?? '').toString().isEmpty)
            _values['confirmationDate'] = prefill['confirmationDate'] ?? '';
        }
      } else if (key != 'hr-onboarding' && key != 'hr-recruitment') {
        for (final k in [
          'initiatorName',
          'departmentName',
          'jobTitle',
          'hireDate',
          'postCategory',
        ]) {
          if ((_values[k] ?? '').toString().isEmpty)
            _values[k] = prefill[k] ?? '';
        }
      }
      final deptOpts = (prefill['departments'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => XflowFieldOption(
              label: '${e['name'] ?? ''}',
              value: '${e['id'] ?? ''}',
            ),
          )
          .where((o) => o.label.isNotEmpty && o.value.isNotEmpty)
          .toList(growable: false);
      final posOpts = (prefill['positions'] as List? ?? const [])
          .map((e) => '$e'.trim())
          .where((s) => s.isNotEmpty)
          .map((s) => XflowFieldOption(label: s, value: s))
          .toList(growable: false);
      final entityOpts = (prefill['entities'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => XflowFieldOption(
              label: '${e['name'] ?? ''}',
              value: '${e['name'] ?? ''}',
            ),
          )
          .where((o) => o.label.isNotEmpty)
          .toList(growable: false);
      final taskOpts = (prefill['myTasks'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => XflowFieldOption(
              label: '${e['title'] ?? ''}',
              value: '${e['id'] ?? ''}',
            ),
          )
          .where((o) => o.label.isNotEmpty && o.value.isNotEmpty)
          .toList(growable: false);

      XflowField applyOpts(XflowField f) {
        final ds = '${f.raw['dataSource'] ?? ''}';
        final opts = switch (ds) {
          'org_department' => deptOpts,
          'org_position' => posOpts,
          'org_entity' => entityOpts,
          'my_tasks' => taskOpts,
          _ => const <XflowFieldOption>[],
        };
        var raw = f.raw;
        if (opts.isNotEmpty) {
          raw = {
            ...raw,
            'options': [
              for (final o in opts) {'label': o.label, 'value': o.value},
            ],
          };
        }
        final cols = raw['columns'];
        if (cols is List && cols.isNotEmpty) {
          var colsChanged = false;
          final nextCols = [
            for (final item in cols)
              if (item is Map)
                () {
                  final col = XflowField.fromJson(
                    Map<String, dynamic>.from(item),
                  );
                  final nextCol = applyOpts(col);
                  if (!identical(nextCol, col)) colsChanged = true;
                  return nextCol.raw;
                }()
              else
                item,
          ];
          if (colsChanged) {
            raw = {...raw, 'columns': nextCols};
          }
        }
        return identical(raw, f.raw) ? f : XflowField.fromJson(raw);
      }

      return fields.map(applyOpts).toList(growable: false);
    } catch (_) {
      _hrError = '人事信息加载失败，请重试';
      if (key == 'hr-probation' || key == 'hr-resignation')
        _values.remove('hireDate');
      return fields;
    }
  }

  void _applyHrDerivedValues(String changedKey) {
    if (!widget.templateKey.startsWith('hr-')) return;
    if (widget.templateKey == computerKey) {
      if (changedKey == 'invoiceAttachments') {
        final files = _values[changedKey] as List? ?? [];
        final file = files.whereType<Map>().firstOrNull;
        if (file == null || file['status'] != 'done') {
          _values.remove('invoiceAmount');
        } else if (file['invoiceTotal'] != null) {
          _values['invoiceAmount'] = file['invoiceTotal'];
        }
      }
      updateComputerAmounts(_values);
      return;
    }
    if (changedKey == 'departmentId') {
      final deptField = _template?.fields
          .where((f) => f.key == 'departmentId')
          .firstOrNull;
      final selected = '${_values['departmentId'] ?? ''}'.trim();
      final opt = deptField?.options
          .where((o) => o.value == selected)
          .firstOrNull;
      _values['departmentName'] = opt?.label ?? selected;
    }
    if (widget.templateKey == 'hr-onboarding') {
      if (changedKey == 'hasEmploymentLegalRisk' &&
          '${_values[changedKey] ?? ''}'.trim() != '是') {
        _values.remove('employmentLegalRiskDetail');
      }
      if (changedKey == 'hireDate' || changedKey == 'probationMonths') {
        final rawHire = '${_values['hireDate'] ?? ''}'.trim();
        final rawProb = '${_values['probationMonths'] ?? ''}'.trim();
        final hire = DateTime.tryParse(rawHire);
        final months = rawProb.contains('6')
            ? 6
            : (rawProb.contains('3') ? 3 : 0);
        if (hire != null && months > 0) {
          final targetFirst = DateTime(hire.year, hire.month + months, 1);
          final lastDay = DateTime(
            targetFirst.year,
            targetFirst.month + 1,
            0,
          ).day;
          final day = hire.day > lastDay ? lastDay : hire.day;
          final confirm = DateTime(targetFirst.year, targetFirst.month, day);
          _values['confirmationDate'] =
              '${confirm.year}-${confirm.month.toString().padLeft(2, '0')}-${confirm.day.toString().padLeft(2, '0')}';
        }
      }
      double numVal(String k) =>
          double.tryParse('${_values[k] ?? ''}'.trim()) ?? 0;
      if (changedKey == 'probationBaseSalary' ||
          changedKey == 'probationPerfSalary' ||
          changedKey == 'probationSocialSubsidy') {
        final total =
            numVal('probationBaseSalary') +
            numVal('probationPerfSalary') +
            numVal('probationSocialSubsidy');
        _values['probationTotalSalary'] = total == total.roundToDouble()
            ? '${total.round()}'
            : total.toStringAsFixed(2);
      }
      if (changedKey == 'regularBaseSalary' ||
          changedKey == 'regularPerfSalary' ||
          changedKey == 'regularSocialSubsidy') {
        final total =
            numVal('regularBaseSalary') +
            numVal('regularPerfSalary') +
            numVal('regularSocialSubsidy');
        _values['regularTotalSalary'] = total == total.roundToDouble()
            ? '${total.round()}'
            : total.toStringAsFixed(2);
      }
    }
  }

  void _applyApplicantProfile(Map<String, dynamic>? profile) {
    if (profile == null) return;
    final department = orgDepartmentText(profile);
    final position = orgPositionText(profile);
    final rank = orgRankText(profile);
    if (department.isNotEmpty) _values['applicantDepartment'] = department;
    if (position.isNotEmpty) _values['applicantPosition'] = position;
    if (rank.isNotEmpty) _values['applicantRank'] = rank;
  }

  Map<String, dynamic> _submitterProfile(Map<String, dynamic>? profile) {
    final merged = <String, dynamic>{
      'departmentName': widget.session.departmentName,
      'department': widget.session.departmentName,
      'positionName': widget.session.jobTitle,
      'jobTitle': widget.session.jobTitle,
      ...?profile,
    };
    if ('${merged['departmentName'] ?? merged['department'] ?? ''}'
            .trim()
            .isEmpty &&
        widget.session.departmentName.trim().isNotEmpty) {
      merged['departmentName'] = widget.session.departmentName.trim();
    }
    if ('${merged['positionName'] ?? merged['jobTitle'] ?? ''}'
            .trim()
            .isEmpty &&
        widget.session.jobTitle.trim().isNotEmpty) {
      merged['positionName'] = widget.session.jobTitle.trim();
    }
    return merged;
  }

  void _stripCopiedApprovalTitle() {
    stripCopiedApprovalTitle(_values, [
      widget.session.displayName ?? '',
      _editingSubmission?.createdByName ?? '',
      _editingDetail?.ownerName ?? '',
    ]);
  }

  void _mergeProposalToForm(XflowProposalDetail detail) {
    _values
      ..addAll(detail.formValues)
      ..putIfAbsent('title', () => detail.title)
      ..putIfAbsent('proposalCode', () => detail.code)
      ..putIfAbsent('owner1', () => detail.ownerName);
  }

  Future<void> _submit() async {
    if (_loading ||
        _error != null ||
        _template == null ||
        _submitting ||
        _checkingPolicy) {
      return;
    }
    setState(() => _checkingPolicy = true);
    try {
      final fresh = applyElectronicReimbursementTemplate(
        await _service.fetchTemplateDetail(
          templateKey: widget.templateKey,
          entryCategory: _entryCategory,
        ),
      );
      if (!mounted) return;
      // Refresh rules without reloading or clearing user-entered form values.
      final fields = widget.templateKey.startsWith('hr-')
          ? await _applyHrPrefillAndOptions(fresh.fields)
          : fresh.fields;
      if (!mounted) return;
      setState(
        () => _template = XflowTemplateDetail(
          templateKey: fresh.templateKey,
          title: fresh.title,
          fields: fields,
          stages: fresh.stages,
          layout: fresh.layout,
          raw: fresh.raw,
        ),
      );
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '读取审批规则失败：${friendlyErrorText(e)}',
          kind: DunesToastKind.error,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _checkingPolicy = false);
    }
    if (!mounted) return;
    if (widget.templateKey == 'hr-recruitment') {
      final lo = double.tryParse('${_values["salaryMin"]}');
      final hi = double.tryParse('${_values["salaryMax"]}');
      if (lo != null && hi != null && (lo < 0 || hi < lo)) {
        showDunesToast(context, '薪酬下限不能为负数或高于上限', kind: DunesToastKind.error);
        return;
      }
    }
    if (widget.templateKey == computerKey && _hrError.isNotEmpty) {
      showDunesToast(context, _hrError, kind: DunesToastKind.error);
      return;
    }
    final miss = _missingRequired();
    if (miss.isNotEmpty) {
      showDunesToast(
        context,
        '请填写：${miss.take(3).join('、')}${miss.length > 3 ? '…' : ''}',
        kind: DunesToastKind.error,
      );
      return;
    }
    if (widget.templateKey == hrLaborChangeKey &&
        !validLaborChangeCount(_values['affectedCount'])) {
      showDunesToast(context, '涉及变更人数必须为正整数', kind: DunesToastKind.error);
      return;
    }
    final invoiceProblem = xflowInvoiceSubmitProblem(
      _template?.fields ?? const [],
      _values,
    );
    if (invoiceProblem != null) {
      showDunesToast(context, invoiceProblem, kind: DunesToastKind.error);
      return;
    }
    for (final field in _template?.fields ?? const []) {
      if (field.type != 'billCascade' ||
          XflowBillCascadeConfig.fromField(field.raw).allowUnreconciled)
        continue;
      final blocked = xflowUnreconciledBillProblem(
        label: field.label,
        value: _values[field.key],
      );
      if (blocked != null) {
        showDunesToast(context, blocked, kind: DunesToastKind.error);
        return;
      }
    }
    final status = _editingStatus;
    if (_isEditing && status == 'pending_initiate') {
      final ok = await confirmInitiateProposal(context);
      if (!ok || !mounted) return;
    } else {
      final ok = await confirmSubmitForApproval(context);
      if (!ok || !mounted) return;
    }
    _autosaveTimer?.cancel();
    _autosaveSeq++;
    if (_isEditing) _stripCopiedApprovalTitle();
    _recompute();
    setState(() => _submitting = true);
    try {
      Map<String, dynamic> res;
      // 动态审批：草稿 / 已驳回 / 已撤回 均走 submissions resubmit。
      if (_isDynamicSubmission &&
          (status == 'draft' ||
              status == 'rejected' ||
              status == 'withdrawn')) {
        res = await _service.resubmitSubmission(
          businessType: widget.editBusinessType,
          businessId: widget.editProposalId!,
          formValues: _values,
        );
      } else if (_isEditing && status == 'rejected') {
        res = await _service.resubmitProposal(
          proposalId: widget.editProposalId!,
          formValues: _values,
        );
      } else if (_isEditing && status == 'pending_initiate') {
        await _service.submitDraft(
          formValues: _values,
          proposalId: widget.editProposalId,
          templateKey: widget.templateKey,
        );
        await _service.initiateProposal(widget.editProposalId!);
        if (!mounted) return;
        _submitSucceeded = true;
        await _clearDraftsAfterSubmit(
          businessType: 'PROPOSAL',
          businessId: widget.editProposalId,
          reusedDraft: true,
        );
        if (!mounted) return;
        showDunesToast(context, '已提交审批');
        widget.onSubmitted(widget.editProposalId!, 'PROPOSAL');
        return;
      } else {
        // 提交时带上自动保存草稿 id，让后端复用 DRAFT 记录（与 admin-web 对齐）。
        final formValues = Map<String, dynamic>.from(_values);
        final draftId = _activeDraftId;
        if (draftId != null && draftId > 0) {
          formValues['proposalId'] = draftId;
          formValues['businessId'] = draftId;
        }
        res = await _service.submitProposal(
          formValues: formValues,
          templateKey: widget.templateKey,
          clearDraftBusinessId: draftId,
          clearDraftBusinessType: _trackedDraftBusinessType,
        );
      }
      final pid = _int(res['businessId'] ?? res['proposalId'] ?? res['id']);
      final bt = (res['businessType'] ?? _trackedDraftBusinessType)
          .toString()
          .trim();
      final businessType = bt.isEmpty ? 'PROPOSAL' : bt;
      if (!mounted) return;
      _submitSucceeded = true;
      await _clearDraftsAfterSubmit(
        businessType: businessType,
        businessId: pid > 0 ? pid : _activeDraftId,
        reusedDraft: pid > 0 && pid == (_activeDraftId ?? 0),
      );
      if (!mounted) return;
      showDunesToast(context, '已提交审批');
      if (pid > 0) widget.onSubmitted(pid, businessType);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '提交失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 提交成功后清理本地草稿；若服务端未复用自动保存草稿，再删掉残留 DRAFT。
  Future<void> _clearDraftsAfterSubmit({
    required String businessType,
    int? businessId,
    bool reusedDraft = false,
  }) async {
    final draftId = _draftProposalId;
    final draftBt = _trackedDraftBusinessType;
    if (draftId != null && draftId > 0) {
      if (!reusedDraft) {
        try {
          await _service.deleteDraft(
            businessType: draftBt,
            businessId: draftId,
          );
        } catch (_) {}
      }
      _draftProposalId = null;
      _draftBusinessType = null;
    } else if (!reusedDraft &&
        _isEditing &&
        !_isDynamicSubmission &&
        (_editingStatus == 'draft') &&
        widget.editProposalId != null) {
      try {
        await _service.deleteDraft(
          businessType: widget.editBusinessType,
          businessId: widget.editProposalId!,
        );
      } catch (_) {}
    }
    await _service.clearLocalDraft(
      businessType: businessType,
      businessId: businessId,
    );
    await _service.clearLocalDraft(
      businessType: businessType,
      businessId: null,
    );
    await _service.clearLocalDraft(
      businessType: widget.editBusinessType,
      businessId: null,
    );
    if (_templateBusinessType.toUpperCase() !=
        widget.editBusinessType.toUpperCase()) {
      await _service.clearLocalDraft(
        businessType: _templateBusinessType,
        businessId: null,
      );
    }
  }

  Future<void> _confirmDeleteDraft() async {
    final id = widget.editProposalId;
    if (id == null || id <= 0) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除草稿'),
        content: const Text('确认删除该草稿？删除后不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              '删除',
              style: TextStyle(
                color: DunesColors.resolve(ctx, DunesColors.coral),
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _service.deleteDraft(
        businessType: widget.editBusinessType,
        businessId: id,
      );
      await _service.clearLocalDraft(
        businessType: widget.editBusinessType,
        businessId: id,
      );
      await _service.clearLocalDraft(
        businessType: widget.editBusinessType,
        businessId: null,
      );
      if (!mounted) return;
      showDunesToast(context, '草稿已删除');
      widget.onDeleted?.call();
      widget.navigation.popTo(widget.backScreen);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '删除失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _handleAction(String kind) async {
    if (_isDelegatedPendingInitiate &&
        (kind == 'save-draft' ||
            kind == 'load-draft' ||
            kind == 'push-colleague')) {
      showDunesToast(context, '代发起提案请直接继续填写并提交审批');
      return;
    }
    switch (kind) {
      case 'save-draft':
        await _saveDraft();
      case 'load-draft':
        await _loadDraft();
      case 'push-colleague':
        await _pushToColleague();
      case 'clear-form':
        await _clearForm();
      default:
        showDunesToast(context, '操作：$kind');
    }
  }

  Future<void> _ensureApplicationNo() async {
    final fields = _template?.fields ?? const <XflowField>[];
    if (!fields.any((field) => field.key == 'applicationNo')) return;
    if ('${_values['applicationNo'] ?? ''}'.trim().isNotEmpty) return;
    try {
      final res = await _service.submitDraft(
        formValues: Map<String, dynamic>.from(_values),
        proposalId: _activeDraftId,
        templateKey: widget.templateKey,
      );
      if (!mounted) return;
      final pid = _int(res['proposalId'] ?? res['businessId'] ?? res['id']);
      if (pid > 0) _draftProposalId = pid;
      final bt = (res['businessType'] ?? '').toString().trim();
      if (bt.isNotEmpty) _draftBusinessType = bt;
      final code = '${res['applicationNo'] ?? res['code'] ?? ''}'.trim();
      if (code.isNotEmpty) _values['applicationNo'] = code;
    } catch (_) {}
  }

  Future<void> _saveDraft() async {
    if (!_canAutosave && _isDelegatedPendingInitiate) {
      showDunesToast(context, '代发起提案请直接继续填写并提交审批');
      return;
    }
    showDunesToast(context, '正在保存草稿到服务端…');
    await _runAutosave(silent: false);
  }

  Future<void> _loadDraft() async {
    final draft = await _service.loadLocalDraft(
      businessType: _localDraftBusinessType,
      businessId: _activeDraftId,
    );
    if (!mounted) return;
    if (!XflowService.hasMeaningfulDraftValues(draft)) {
      showDunesToast(
        context,
        '当前模板暂无本地草稿，填写后会自动保存',
        kind: DunesToastKind.error,
      );
      return;
    }
    setState(() {
      _values
        ..clear()
        ..addAll(draft);
      _recompute();
    });
    if (!mounted) return;
    showDunesToast(context, '已恢复本地草稿，请核对后继续填写');
  }

  Future<void> _clearForm() async {
    setState(_values.clear);
    final oldId = _activeDraftId;
    final oldBt = _trackedDraftBusinessType;
    _draftProposalId = null;
    _draftBusinessType = null;
    await _service.clearLocalDraft(businessType: oldBt, businessId: oldId);
    await _service.clearLocalDraft(businessType: oldBt, businessId: null);
    await _service.clearLocalDraft(
      businessType: _localDraftBusinessType,
      businessId: null,
    );
    if (_template != null) {
      await _applySubmitterDefaults(_template!);
    }
    if (!mounted) return;
    setState(() => _autosaveHint = '填写中将自动保存草稿');
    showDunesToast(context, '表单已清空');
  }

  Future<void> _pushToColleague() async {
    try {
      final res = await _service.submitDraft(
        formValues: _values,
        proposalId: _draftProposalId ?? widget.editProposalId,
        templateKey: widget.templateKey,
      );
      if (!mounted) return;
      final pid = _int(res['proposalId'] ?? res['businessId'] ?? res['id']);
      if (pid <= 0) {
        showDunesToast(context, '草稿保存失败，无法推送', kind: DunesToastKind.error);
        return;
      }
      _draftProposalId = pid;
      final bt = (res['businessType'] ?? _templateBusinessType)
          .toString()
          .trim();
      if (bt.isNotEmpty) _draftBusinessType = bt;
      if (!mounted) return;
      await _showPushDialog(pid);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '推送失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _showPushDialog(int proposalId) async {
    final suggested = _whitelistSuggestions(_detailConfig['pushRules']);
    if (!mounted) return;
    final target = await showXflowPushSheet(
      context: context,
      service: _service,
      subtitle: '在运营推送白名单同事中选择；对方可代为填写并确认发起',
      suggested: suggested,
    );
    if (target == null || !mounted) return;
    try {
      await _service.pushProposal(
        proposalId: proposalId,
        initiatorUserId: target.userId,
        message: target.message,
      );
      if (!mounted) return;
      showDunesToast(context, '已推送给同事，对方可代为填写并确认发起');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '推送失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
  }

  List<Map<String, dynamic>> _whitelistSuggestions(dynamic rules) {
    final users = <Map<String, dynamic>>[];
    if (rules is List) {
      for (final rule in rules) {
        if (rule is! Map) continue;
        if (rule['enabled'] == false) continue;
        final uid = _int(rule['userId'] ?? rule['id']);
        if (uid <= 0) continue;
        users.add(<String, dynamic>{
          'userId': uid,
          'displayName':
              rule['displayName'] ??
              rule['userName'] ??
              rule['name'] ??
              '用户#$uid',
          'departmentName': rule['department'] ?? rule['departmentName'] ?? '',
        });
      }
    }
    return users;
  }

  List<String> _missingRequired() {
    final template = _template;
    if (template == null) return const [];
    return xflowMissingRequiredLabels(_effectiveFields, _values);
  }

  List<XflowField> get _effectiveFields {
    final fields = _template?.fields ?? const <XflowField>[];
    if (widget.templateKey != 'finance-contract-payment' ||
        !linkedProposalOpensFunding(
          parseLinkedProposalSource(_values['linkedProposal']),
        )) {
      return fields;
    }
    return fields.map((field) {
      if (field.key != 'respNational' && field.key != 'respProvince') {
        return field;
      }
      return XflowField.fromJson({
        ...field.raw,
        'required': false,
        'isRequired': false,
        'requiredWhen': '',
      });
    }).toList();
  }

  String get _submitLabel => '提交审批';

  String get _templateName {
    final name = _template?.title.trim() ?? '';
    return name.isEmpty ? '提案' : name;
  }

  String get _pageTitle {
    if (widget.templateKey == hrLaborChangeKey &&
        (_values['effectiveDate'] ?? '').toString().isNotEmpty) {
      return hrLaborChangeTitle(_values['effectiveDate']);
    }
    return _isEditing ? '编辑$_templateName' : '新建$_templateName';
  }

  String get _pageCrumb {
    final templateObj = _template?.raw['template'];
    final submitRoute = templateObj is Map
        ? (templateObj['submitRoute'] ?? '').toString().trim()
        : '';
    if (submitRoute.isNotEmpty) return '$_templateName · $submitRoute';
    return _templateName;
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: DunesColors.resolve(
        context,
        XfProposalUi.bg,
        role: DunesColorRole.surface,
      ),
      child: SafeArea(
        child: Column(
          children: [
            XflowDsBar(
              crumb: _pageCrumb,
              title: '填写申请',
              onBack: () => widget.navigation.popTo(widget.backScreen),
              onMore: _canDeleteDraft ? _confirmDeleteDraft : null,
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _error != null
                  ? _errorView()
                  : GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _dismissKeyboard,
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.fromLTRB(
                            14,
                            10,
                            14,
                            10 + MediaQuery.viewInsetsOf(context).bottom,
                          ),
                          children: [
                            if (_draftRecoveryWarning != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(_draftRecoveryWarning!),
                              ),
                            Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.fromLTRB(
                                17,
                                16,
                                17,
                                15,
                              ),
                              decoration: BoxDecoration(
                                color: DunesColors.resolve(
                                  context,
                                  Colors.white,
                                  role: DunesColorRole.surface,
                                ),
                                borderRadius: BorderRadius.circular(21),
                                border: Border.all(
                                  color: DunesColors.resolve(
                                    context,
                                    const Color(0xFFE5E5EA),
                                    role: DunesColorRole.border,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: DunesColors.resolveNullable(
                                            context,
                                            Color(0xFF8064E6),
                                            role: DunesColorRole.surface,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Text(
                                        _isEditing ? '编辑申请' : '新建申请',
                                        style: DunesTypography.sans(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: DunesColors.resolve(
                                            context,
                                            const Color(0xFF817B90),
                                          ),
                                          letterSpacing: 1.0,
                                          context: context,
                                        ),
                                      ),
                                      const Spacer(),
                                      if (_autosaveHint.isNotEmpty)
                                        Flexible(
                                          child: Text(
                                            _autosaveHint,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.right,
                                            style: DunesTypography.sans(
                                              fontSize: 9.5,
                                              color: DunesColors.resolve(
                                                context,
                                                const Color(0xFF9691A0),
                                              ),
                                              context: context,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _pageTitle,
                                    style: DunesTypography.sans(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      height: 1.25,
                                      color: DunesColors.resolve(
                                        context,
                                        const Color(0xFF23212A),
                                      ),
                                      context: context,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  RichText(
                                    text: TextSpan(
                                      style: DunesTypography.sans(
                                        fontSize: 11,
                                        color: DunesColors.resolve(
                                          context,
                                          const Color(0xFF969F99),
                                        ),
                                        context: context,
                                      ),
                                      children: [
                                        TextSpan(text: '请填写申请信息，带 '),
                                        TextSpan(
                                          text: '*',
                                          style: TextStyle(
                                            color: DunesColors.resolveNullable(
                                              context,
                                              Color(0xFFD46B6B),
                                            ),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        TextSpan(text: ' 为必填项'),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_showProposalLink) _proposalReferenceCard(),
                            if (widget.templateKey ==
                                    kElectronicReimbursementTemplateKey &&
                                _values['reimbursementType'] == '补贴报销')
                              ComputerBalance(service: _service),
                            XflowFormRenderer(
                              fields: _isDelegatedPendingInitiate
                                  ? _effectiveFields
                                        .where((f) {
                                          if (f.type != 'action') return true;
                                          final kind =
                                              (f.raw['actionKind'] ?? f.key)
                                                  .toString();
                                          return _isDelegatedClearActionKind(
                                            kind,
                                          );
                                        })
                                        .toList(growable: false)
                                  : _effectiveFields
                                        .where(
                                          (f) =>
                                              f.key != 'linkedProposal' ||
                                              (!_showProposalLink &&
                                                  (widget.templateKey !=
                                                          'finance-promotion-payment' ||
                                                      _values['businessCategory'] !=
                                                          '易推宝返佣')),
                                        )
                                        .toList(),
                              values: _values,
                              layout: {
                                ..._template!.layout,
                                if (widget.templateKey.startsWith('hr-'))
                                  'hrForm': widget.templateKey,
                              },
                              fieldOverride: (f) {
                                if (widget.templateKey == 'hr-probation' &&
                                    f.key == 'probationSnapshot') {
                                  return HrGoalOverview(
                                    goals:
                                        _values['probationSnapshot'] as List? ??
                                        const [],
                                    error: _hrError,
                                    onRefresh: _refreshGoals,
                                    loading: _syncingGoals,
                                  );
                                }
                                if ((widget.templateKey == 'hr-probation' ||
                                        widget.templateKey ==
                                            'hr-resignation') &&
                                    f.key == 'hireDate' &&
                                    (_values['hireDate'] ?? '')
                                        .toString()
                                        .isEmpty) {
                                  return const Text('入职时间缺失，请联系人事核对薪人薪事花名册');
                                }
                                return null;
                              },
                              service: _service,
                              embedded: true,
                              showProgressCard:
                                  widget.templateKey !=
                                  kElectronicReimbursementTemplateKey,
                              allowedActionKinds: _isDelegatedPendingInitiate
                                  ? <String>{
                                      'clear-form',
                                      'clear_form',
                                      'clearform',
                                      'reset-form',
                                    }
                                  : null,
                              onChanged: (key, value) {
                                setState(() {
                                  _values[key] = value;
                                  if (key == 'applicant' && value != null) {
                                    _applyApplicantProfile(
                                      _applicantProfiles[_int(value)],
                                    );
                                  }
                                  if (key == 'linkedProposal') {
                                    applyLinkedProposalProject(_values);
                                  }
                                  _applyHrDerivedValues(key);
                                  _recompute();
                                });
                                _scheduleAutosave();
                                _scheduleApprovalPreview();
                              },
                              onAction: _handleAction,
                            ),
                            XflowApprovalFlowSection(
                              stages: _displayApprovalStages,
                              layout: _template!.layout,
                              userNames: _stageUserNames,
                              emptyHint: _approvalEmptyHint,
                            ),
                            XflowCcRulesCard(
                              rules:
                                  widget.session.isExternalUser &&
                                      widget.session.phone.trim() ==
                                          '18127906706' &&
                                      widget.templateKey ==
                                          'finance-customer-complaint' &&
                                      const {
                                        'CUSTOMER_COMPENSATION',
                                        'VOUCHER_REFUND',
                                      }.contains('${_values['complaintType']}')
                                  ? const [
                                      {
                                        'title': '莫步榆',
                                        'deptLabel': '财务部',
                                        'triggerType': 'always',
                                      },
                                      {
                                        'title': '吴谋芳',
                                        'deptLabel': '运营部',
                                        'triggerType': 'always',
                                      },
                                      {
                                        'title': '吴秀华',
                                        'deptLabel': '运营部',
                                        'triggerType': 'always',
                                      },
                                    ]
                                  : _ccRules,
                              loading: _ccLoading,
                              error: _ccError,
                              hideWhenEmpty: true,
                            ),
                            const SizedBox(height: 4),
                          ],
                        ),
                      ),
                    ),
            ),
            XflowXfActionBar(
              label: _submitLabel,
              loading: _submitting || _checkingPolicy,
              onPressed:
                  _loading ||
                      _error != null ||
                      _template == null ||
                      _submitting ||
                      _checkingPolicy
                  ? null
                  : _submit,
              secondaryLabel: _canDeleteDraft ? '删除草稿' : null,
              secondaryDanger: true,
              onSecondaryPressed: _canDeleteDraft && !_submitting
                  ? _confirmDeleteDraft
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
            if (_loadFailureDetails != null)
              TextButton(
                onPressed: _copyLoadFailureDetails,
                child: const Text('复制故障信息'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _copyLoadFailureDetails() async {
    final details = _loadFailureDetails;
    if (details == null) return;
    var version = 'unknown';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {}
    await Clipboard.setData(
      ClipboardData(text: '$details\nappVersion=$version'),
    );
    if (mounted) showDunesToast(context, '故障信息已复制，可发给管理员排查');
  }

  int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  Widget _proposalReferenceCard() {
    final raw = _values['linkedProposal'];
    final id = parseLinkedProposalId(raw);
    final kind = raw is Map ? raw['kind'] : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '业务审批依据 · 已完成提案',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (kind != null)
                Text(
                  kind == 'purchase'
                      ? '采购提案'
                      : kind == 'funding'
                      ? '资金提案'
                      : '销售提案',
                  style: const TextStyle(fontSize: 12),
                ),
              if (id > 0 &&
                  linkedProposalOpensFunding(
                    parseLinkedProposalSource(raw),
                    parseLinkedProposalBusinessType(raw),
                  ))
                TextButton(
                  onPressed: () {
                    final open = openFundingProposalFromApproval;
                    if (open == null) {
                      showDunesToast(context, '暂时无法打开资金提案');
                      return;
                    }
                    unawaited(
                      open(
                        context: context,
                        session: widget.session,
                        proposalId: id,
                      ),
                    );
                  },
                  child: const Text('查看提案'),
                )
              else if (id > 0 &&
                  linkedProposalOpensIntake(parseLinkedProposalSource(raw)))
                TextButton(
                  onPressed: () => showProposalIntakeOverlay(
                    context: context,
                    session: widget.session,
                    proposalId: id,
                    linkedFromApproval: true,
                  ),
                  child: const Text('查看提案'),
                ),
            ],
          ),
        ),
        XflowFormRenderer(
          fields: _template!.fields
              .where((f) => f.key == 'linkedProposal')
              .toList(),
          values: _values,
          layout: const {},
          service: _service,
          showProgressCard: false,
          showActionBar: false,
          fieldOverride: (_) => ProposalReferencePicker(
            service: _service,
            value: raw,
            onChanged: (value) {
              setState(() {
                _values['linkedProposal'] = value;
                _recompute();
              });
              _scheduleAutosave();
              _scheduleApprovalPreview();
            },
          ),
          onChanged: (key, value) {
            setState(() {
              _values[key] = value;
              _recompute();
            });
            _scheduleAutosave();
            _scheduleApprovalPreview();
          },
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
