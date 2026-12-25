import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session.dart';

/// Copy lifecycle state for a single page (separated from artifact state per V6 §4).
enum TurtleProCopyState { discussing, draft, confirmed }

/// Artifact lifecycle state for a single page (separated from copy state per V6 §4).
enum TurtleProArtifactState { none, rendering, ready, stale, failed }

/// Immutable content revision for a page. Rollback always appends a new revision.
class TurtleProRevision {
  const TurtleProRevision({
    required this.revisionId,
    required this.pageId,
    required this.content,
    required this.createdAtMs,
    this.parentId,
    this.preservedQuotes = const <String>[],
    this.evidenceIds = const <String>[],
    this.styleRef = '',
  });

  final String revisionId;
  final String? parentId;
  final String pageId;
  final String content;
  final List<String> preservedQuotes;
  final List<String> evidenceIds;
  final String styleRef;
  final int createdAtMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'revisionId': revisionId,
    if (parentId != null) 'parentId': parentId,
    'pageId': pageId,
    'content': content,
    if (preservedQuotes.isNotEmpty) 'preservedQuotes': preservedQuotes,
    if (evidenceIds.isNotEmpty) 'evidenceIds': evidenceIds,
    if (styleRef.isNotEmpty) 'styleRef': styleRef,
    'createdAtMs': createdAtMs,
  };

  factory TurtleProRevision.fromJson(Map<String, dynamic> json) {
    return TurtleProRevision(
      revisionId: '${json['revisionId'] ?? ''}',
      parentId: json['parentId']?.toString(),
      pageId: '${json['pageId'] ?? ''}',
      content: '${json['content'] ?? ''}',
      preservedQuotes: _stringList(json['preservedQuotes']),
      evidenceIds: _stringList(json['evidenceIds']),
      styleRef: '${json['styleRef'] ?? ''}',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Traceable research/KB/MCP evidence entry. Never stores access keys or tokens.
class TurtleProEvidence {
  const TurtleProEvidence({
    required this.sourceId,
    required this.origin,
    required this.fetchedAtMs,
    this.period = '',
    this.unit = '',
    this.snapshot = '',
    this.authScopeTag = '',
    this.citedFields = const <String>[],
    this.pageIds = const <String>[],
    this.revoked = false,
  });

  final String sourceId;
  final String origin;
  final String period;
  final String unit;
  final int fetchedAtMs;
  final String snapshot;
  final String authScopeTag;
  final List<String> citedFields;
  final List<String> pageIds;
  final bool revoked;

  TurtleProEvidence copyWith({
    bool? revoked,
    List<String>? pageIds,
    String? snapshot,
  }) {
    return TurtleProEvidence(
      sourceId: sourceId,
      origin: origin,
      period: period,
      unit: unit,
      fetchedAtMs: fetchedAtMs,
      snapshot: snapshot ?? this.snapshot,
      authScopeTag: authScopeTag,
      citedFields: citedFields,
      pageIds: pageIds ?? this.pageIds,
      revoked: revoked ?? this.revoked,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sourceId': sourceId,
    'origin': origin,
    if (period.isNotEmpty) 'period': period,
    if (unit.isNotEmpty) 'unit': unit,
    'fetchedAtMs': fetchedAtMs,
    if (snapshot.isNotEmpty) 'snapshot': snapshot,
    if (authScopeTag.isNotEmpty) 'authScopeTag': authScopeTag,
    if (citedFields.isNotEmpty) 'citedFields': citedFields,
    if (pageIds.isNotEmpty) 'pageIds': pageIds,
    if (revoked) 'revoked': true,
  };

  factory TurtleProEvidence.fromJson(Map<String, dynamic> json) {
    return TurtleProEvidence(
      sourceId: '${json['sourceId'] ?? ''}',
      origin: '${json['origin'] ?? ''}',
      period: '${json['period'] ?? ''}',
      unit: '${json['unit'] ?? ''}',
      fetchedAtMs: (json['fetchedAtMs'] as num?)?.toInt() ?? 0,
      snapshot: '${json['snapshot'] ?? ''}',
      authScopeTag: '${json['authScopeTag'] ?? ''}',
      citedFields: _stringList(json['citedFields']),
      pageIds: _stringList(json['pageIds']),
      revoked: json['revoked'] == true,
    );
  }
}

/// Local rendered artifact metadata. Multiple revisions can reference the same file.
class TurtleProArtifact {
  const TurtleProArtifact({
    required this.artifactId,
    required this.sourceRevisionId,
    required this.fileType,
    required this.createdAtMs,
    this.localRelativePath = '',
    this.size = 0,
    this.sha256 = '',
    this.previewPath = '',
    this.generatorVersion = '',
    this.available = true,
    this.jobId = '',
    this.storedName = '',
    this.version = 1,
  });

  final String artifactId;
  final String sourceRevisionId;
  final String fileType; // 'pptx' | 'pdf' | 'html'
  final String localRelativePath;
  final int size;
  final String sha256;
  final String previewPath;
  final String generatorVersion;
  final bool available;
  final String jobId;
  final String storedName;
  final int version;
  final int createdAtMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'artifactId': artifactId,
    'sourceRevisionId': sourceRevisionId,
    'fileType': fileType,
    if (localRelativePath.isNotEmpty) 'localRelativePath': localRelativePath,
    'size': size,
    if (sha256.isNotEmpty) 'sha256': sha256,
    if (previewPath.isNotEmpty) 'previewPath': previewPath,
    if (generatorVersion.isNotEmpty) 'generatorVersion': generatorVersion,
    'available': available,
    if (jobId.isNotEmpty) 'jobId': jobId,
    if (storedName.isNotEmpty) 'storedName': storedName,
    'version': version,
    'createdAtMs': createdAtMs,
  };

  factory TurtleProArtifact.fromJson(Map<String, dynamic> json) {
    return TurtleProArtifact(
      artifactId: '${json['artifactId'] ?? ''}',
      sourceRevisionId: '${json['sourceRevisionId'] ?? ''}',
      fileType: '${json['fileType'] ?? 'pptx'}',
      localRelativePath: '${json['localRelativePath'] ?? ''}',
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: '${json['sha256'] ?? ''}',
      previewPath: '${json['previewPath'] ?? ''}',
      generatorVersion: '${json['generatorVersion'] ?? ''}',
      available: json['available'] != false,
      jobId: '${json['jobId'] ?? ''}',
      storedName: '${json['storedName'] ?? ''}',
      version: (json['version'] as num?)?.toInt() ?? 1,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class TurtleProManifestEntry {
  const TurtleProManifestEntry({
    required this.pageId,
    required this.artifactId,
    required this.artifactVersion,
    this.sha256 = '',
    this.jobId = '',
  });

  final String pageId;
  final String artifactId;
  final int artifactVersion;
  final String sha256;
  final String jobId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'pageId': pageId,
    'artifactId': artifactId,
    'artifactVersion': artifactVersion,
    if (sha256.isNotEmpty) 'sha256': sha256,
    if (jobId.isNotEmpty) 'jobId': jobId,
  };

  factory TurtleProManifestEntry.fromJson(Map<String, dynamic> json) {
    return TurtleProManifestEntry(
      pageId: '${json['pageId'] ?? ''}',
      artifactId: '${json['artifactId'] ?? ''}',
      artifactVersion: (json['artifactVersion'] as num?)?.toInt() ?? 1,
      sha256: '${json['sha256'] ?? ''}',
      jobId: '${json['jobId'] ?? ''}',
    );
  }
}

/// Immutable merge/export manifest binding an ordered list of page artifacts.
class TurtleProManifest {
  const TurtleProManifest({
    required this.manifestId,
    required this.mergeVersion,
    required this.orderRevision,
    required this.entries,
    required this.outputFormat,
    required this.createdAtMs,
    this.slideSize = '16:9',
    this.exportArtifactId = '',
    this.pdfArtifactId = '',
  });

  final String manifestId;
  final int mergeVersion;
  final int orderRevision;
  final List<TurtleProManifestEntry> entries;
  final String slideSize;
  final String outputFormat; // 'pptx' | 'pdf'
  final String exportArtifactId;
  final String pdfArtifactId;
  final int createdAtMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'manifestId': manifestId,
    'mergeVersion': mergeVersion,
    'orderRevision': orderRevision,
    'entries': entries.map((e) => e.toJson()).toList(growable: false),
    'slideSize': slideSize,
    'outputFormat': outputFormat,
    if (exportArtifactId.isNotEmpty) 'exportArtifactId': exportArtifactId,
    if (pdfArtifactId.isNotEmpty) 'pdfArtifactId': pdfArtifactId,
    'createdAtMs': createdAtMs,
  };

  factory TurtleProManifest.fromJson(Map<String, dynamic> json) {
    final rawEntries = json['entries'];
    final entries = rawEntries is List
        ? rawEntries
              .whereType<Map>()
              .map(
                (e) => TurtleProManifestEntry.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList(growable: false)
        : const <TurtleProManifestEntry>[];
    return TurtleProManifest(
      manifestId: '${json['manifestId'] ?? ''}',
      mergeVersion: (json['mergeVersion'] as num?)?.toInt() ?? 1,
      orderRevision: (json['orderRevision'] as num?)?.toInt() ?? 0,
      entries: entries,
      slideSize: '${json['slideSize'] ?? '16:9'}',
      outputFormat: '${json['outputFormat'] ?? 'pptx'}',
      exportArtifactId: '${json['exportArtifactId'] ?? ''}',
      pdfArtifactId: '${json['pdfArtifactId'] ?? ''}',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Tracked async operation keyed by account + requestId for idempotency & recovery.
class TurtleProOperation {
  const TurtleProOperation({
    required this.requestId,
    required this.status,
    required this.updatedAtMs,
    this.jobId = '',
    this.attemptId = '',
    this.targetSnapshot = const <String, dynamic>{},
    this.lastSeq = 0,
    this.pendingAck = false,
    this.errorType = '',
  });

  final String requestId;
  final String jobId;
  final String attemptId;
  final Map<String, dynamic> targetSnapshot;
  final String status;
  final int lastSeq;
  final bool pendingAck;
  final String errorType;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'requestId': requestId,
    if (jobId.isNotEmpty) 'jobId': jobId,
    if (attemptId.isNotEmpty) 'attemptId': attemptId,
    if (targetSnapshot.isNotEmpty) 'targetSnapshot': targetSnapshot,
    'status': status,
    'lastSeq': lastSeq,
    if (pendingAck) 'pendingAck': true,
    if (errorType.isNotEmpty) 'errorType': errorType,
    'updatedAtMs': updatedAtMs,
  };

  factory TurtleProOperation.fromJson(Map<String, dynamic> json) {
    return TurtleProOperation(
      requestId: '${json['requestId'] ?? ''}',
      jobId: '${json['jobId'] ?? ''}',
      attemptId: '${json['attemptId'] ?? ''}',
      targetSnapshot: json['targetSnapshot'] is Map
          ? Map<String, dynamic>.from(json['targetSnapshot'] as Map)
          : const <String, dynamic>{},
      status: '${json['status'] ?? 'accepted'}',
      lastSeq: (json['lastSeq'] as num?)?.toInt() ?? 0,
      pendingAck: json['pendingAck'] == true,
      errorType: '${json['errorType'] ?? ''}',
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Page entity inside a project. Page number is always derived from `project.pageOrder`.
class TurtleProPage {
  const TurtleProPage({
    required this.pageId,
    required this.title,
    this.draftRevId,
    this.confirmedRevId,
    this.currentArtifactId,
    this.copyState = TurtleProCopyState.discussing,
    this.artifactState = TurtleProArtifactState.none,
    this.locked = false,
    this.evidenceStale = false,
    this.deletedAtMs,
    this.candidateArtifactIds = const <String>[],
  });

  final String pageId;
  final String title;
  final String? draftRevId;
  final String? confirmedRevId;
  final String? currentArtifactId;
  final TurtleProCopyState copyState;
  final TurtleProArtifactState artifactState;
  final bool locked;
  final bool evidenceStale;
  final int? deletedAtMs;
  final List<String> candidateArtifactIds;

  bool get isDeleted => deletedAtMs != null;

  TurtleProPage copyWith({
    String? title,
    String? draftRevId,
    bool clearDraftRev = false,
    String? confirmedRevId,
    bool clearConfirmedRev = false,
    String? currentArtifactId,
    bool clearCurrentArtifact = false,
    TurtleProCopyState? copyState,
    TurtleProArtifactState? artifactState,
    bool? locked,
    bool? evidenceStale,
    int? deletedAtMs,
    bool clearDeletedAt = false,
    List<String>? candidateArtifactIds,
  }) {
    return TurtleProPage(
      pageId: pageId,
      title: title ?? this.title,
      draftRevId: clearDraftRev ? null : (draftRevId ?? this.draftRevId),
      confirmedRevId: clearConfirmedRev
          ? null
          : (confirmedRevId ?? this.confirmedRevId),
      currentArtifactId: clearCurrentArtifact
          ? null
          : (currentArtifactId ?? this.currentArtifactId),
      copyState: copyState ?? this.copyState,
      artifactState: artifactState ?? this.artifactState,
      locked: locked ?? this.locked,
      evidenceStale: evidenceStale ?? this.evidenceStale,
      deletedAtMs: clearDeletedAt ? null : (deletedAtMs ?? this.deletedAtMs),
      candidateArtifactIds: candidateArtifactIds ?? this.candidateArtifactIds,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'pageId': pageId,
    'title': title,
    if (draftRevId != null) 'draftRevId': draftRevId,
    if (confirmedRevId != null) 'confirmedRevId': confirmedRevId,
    if (currentArtifactId != null) 'currentArtifactId': currentArtifactId,
    'copyState': copyState.name,
    'artifactState': artifactState.name,
    if (locked) 'locked': true,
    if (evidenceStale) 'evidenceStale': true,
    if (deletedAtMs != null) 'deletedAtMs': deletedAtMs,
    if (candidateArtifactIds.isNotEmpty)
      'candidateArtifactIds': candidateArtifactIds,
  };

  factory TurtleProPage.fromJson(Map<String, dynamic> json) {
    return TurtleProPage(
      pageId: '${json['pageId'] ?? ''}',
      title: '${json['title'] ?? ''}',
      draftRevId: json['draftRevId']?.toString(),
      confirmedRevId: json['confirmedRevId']?.toString(),
      currentArtifactId: json['currentArtifactId']?.toString(),
      copyState: TurtleProCopyState.values.firstWhere(
        (e) => e.name == json['copyState'],
        orElse: () => TurtleProCopyState.discussing,
      ),
      artifactState: TurtleProArtifactState.values.firstWhere(
        (e) => e.name == json['artifactState'],
        orElse: () => TurtleProArtifactState.none,
      ),
      locked: json['locked'] == true,
      evidenceStale: json['evidenceStale'] == true,
      deletedAtMs: (json['deletedAtMs'] as num?)?.toInt(),
      candidateArtifactIds: _stringList(json['candidateArtifactIds']),
    );
  }
}

/// Top-level local creation project (V6 §4).
class TurtleProProject {
  const TurtleProProject({
    required this.accountScope,
    required this.conversationId,
    required this.projectId,
    required this.title,
    required this.revision,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.goal = '',
    this.audience = '',
    this.language = 'zh-CN',
    this.styleRevision = 'auto',
    this.pageOrder = const <String>[],
    this.activePageId,
    this.pages = const <String, TurtleProPage>{},
    this.revisions = const <String, TurtleProRevision>{},
    this.evidences = const <String, TurtleProEvidence>{},
    this.artifacts = const <String, TurtleProArtifact>{},
    this.manifests = const <TurtleProManifest>[],
    this.operations = const <String, TurtleProOperation>{},
  });

  final String accountScope;
  final String conversationId;
  final String projectId;
  final String title;
  final int revision;
  final String goal;
  final String audience;
  final String language;
  final String styleRevision;
  final List<String> pageOrder;
  final String? activePageId;
  final Map<String, TurtleProPage> pages;
  final Map<String, TurtleProRevision> revisions;
  final Map<String, TurtleProEvidence> evidences;
  final Map<String, TurtleProArtifact> artifacts;
  final List<TurtleProManifest> manifests;
  final Map<String, TurtleProOperation> operations;
  final int createdAtMs;
  final int updatedAtMs;

  List<TurtleProPage> get activePages => <TurtleProPage>[
    for (final id in pageOrder)
      if (pages[id] != null && !pages[id]!.isDeleted) pages[id]!,
  ];

  List<TurtleProPage> get deletedPages =>
      pages.values.where((p) => p.isDeleted).toList(growable: false);

  TurtleProPage? get activePage =>
      activePageId == null ? null : pages[activePageId!];

  int pageNumberOf(String pageId) {
    final idx = pageOrder.indexOf(pageId);
    return idx < 0 ? 0 : idx + 1;
  }

  TurtleProManifest? get latestManifest =>
      manifests.isEmpty ? null : manifests.last;

  /// Whether the latest merged deck is stale relative to current page order or artifacts.
  bool get isLatestManifestStale {
    final m = latestManifest;
    if (m == null) return false;
    final active = activePages;
    if (m.entries.length != active.length) return true;
    for (var i = 0; i < active.length; i++) {
      if (m.entries[i].pageId != active[i].pageId) return true;
      if (m.entries[i].artifactId != (active[i].currentArtifactId ?? '')) {
        return true;
      }
    }
    return false;
  }

  TurtleProProject copyWith({
    String? title,
    int? revision,
    String? goal,
    String? audience,
    String? language,
    String? styleRevision,
    List<String>? pageOrder,
    String? activePageId,
    bool clearActivePage = false,
    Map<String, TurtleProPage>? pages,
    Map<String, TurtleProRevision>? revisions,
    Map<String, TurtleProEvidence>? evidences,
    Map<String, TurtleProArtifact>? artifacts,
    List<TurtleProManifest>? manifests,
    Map<String, TurtleProOperation>? operations,
    int? updatedAtMs,
  }) {
    return TurtleProProject(
      accountScope: accountScope,
      conversationId: conversationId,
      projectId: projectId,
      title: title ?? this.title,
      revision: revision ?? this.revision,
      goal: goal ?? this.goal,
      audience: audience ?? this.audience,
      language: language ?? this.language,
      styleRevision: styleRevision ?? this.styleRevision,
      pageOrder: pageOrder ?? this.pageOrder,
      activePageId: clearActivePage ? null : (activePageId ?? this.activePageId),
      pages: pages ?? this.pages,
      revisions: revisions ?? this.revisions,
      evidences: evidences ?? this.evidences,
      artifacts: artifacts ?? this.artifacts,
      manifests: manifests ?? this.manifests,
      operations: operations ?? this.operations,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'accountScope': accountScope,
    'conversationId': conversationId,
    'projectId': projectId,
    'title': title,
    'revision': revision,
    if (goal.isNotEmpty) 'goal': goal,
    if (audience.isNotEmpty) 'audience': audience,
    'language': language,
    'styleRevision': styleRevision,
    'pageOrder': pageOrder,
    if (activePageId != null) 'activePageId': activePageId,
    'pages': pages.map((k, v) => MapEntry(k, v.toJson())),
    'revisions': revisions.map((k, v) => MapEntry(k, v.toJson())),
    'evidences': evidences.map((k, v) => MapEntry(k, v.toJson())),
    'artifacts': artifacts.map((k, v) => MapEntry(k, v.toJson())),
    'manifests': manifests.map((e) => e.toJson()).toList(growable: false),
    'operations': operations.map((k, v) => MapEntry(k, v.toJson())),
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  factory TurtleProProject.fromJson(Map<String, dynamic> json) {
    final pagesRaw = json['pages'];
    final pages = <String, TurtleProPage>{};
    if (pagesRaw is Map) {
      for (final entry in pagesRaw.entries) {
        if (entry.value is Map) {
          final p = TurtleProPage.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (p.pageId.isNotEmpty) pages[p.pageId] = p;
        }
      }
    }
    // Index self-repair: keep only unique, existing, non-deleted page IDs in pageOrder.
    final seenOrder = <String>{};
    final repairedOrder = <String>[];
    for (final id in _stringList(json['pageOrder'])) {
      final p = pages[id];
      if (p != null && !p.isDeleted && seenOrder.add(id)) {
        repairedOrder.add(id);
      }
    }
    for (final p in pages.values) {
      if (!p.isDeleted && seenOrder.add(p.pageId)) {
        repairedOrder.add(p.pageId);
      }
    }

    final revisions = <String, TurtleProRevision>{};
    if (json['revisions'] is Map) {
      for (final entry in (json['revisions'] as Map).entries) {
        if (entry.value is Map) {
          final r = TurtleProRevision.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (r.revisionId.isNotEmpty) revisions[r.revisionId] = r;
        }
      }
    }
    final evidences = <String, TurtleProEvidence>{};
    if (json['evidences'] is Map) {
      for (final entry in (json['evidences'] as Map).entries) {
        if (entry.value is Map) {
          final e = TurtleProEvidence.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (e.sourceId.isNotEmpty) evidences[e.sourceId] = e;
        }
      }
    }
    final artifacts = <String, TurtleProArtifact>{};
    if (json['artifacts'] is Map) {
      for (final entry in (json['artifacts'] as Map).entries) {
        if (entry.value is Map) {
          final a = TurtleProArtifact.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (a.artifactId.isNotEmpty) artifacts[a.artifactId] = a;
        }
      }
    }
    final manifests = <TurtleProManifest>[];
    if (json['manifests'] is List) {
      for (final item in json['manifests'] as List) {
        if (item is Map) {
          manifests.add(
            TurtleProManifest.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final operations = <String, TurtleProOperation>{};
    if (json['operations'] is Map) {
      for (final entry in (json['operations'] as Map).entries) {
        if (entry.value is Map) {
          final o = TurtleProOperation.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (o.requestId.isNotEmpty) operations[o.requestId] = o;
        }
      }
    }

    final rawActive = json['activePageId']?.toString();
    final repairedActive =
        rawActive != null && repairedOrder.contains(rawActive)
        ? rawActive
        : (repairedOrder.isNotEmpty ? repairedOrder.first : null);

    return TurtleProProject(
      accountScope: '${json['accountScope'] ?? ''}',
      conversationId: '${json['conversationId'] ?? ''}',
      projectId: '${json['projectId'] ?? ''}',
      title: '${json['title'] ?? '未命名创作项目'}',
      revision: (json['revision'] as num?)?.toInt() ?? 1,
      goal: '${json['goal'] ?? ''}',
      audience: '${json['audience'] ?? ''}',
      language: '${json['language'] ?? 'zh-CN'}',
      styleRevision: '${json['styleRevision'] ?? 'auto'}',
      pageOrder: repairedOrder,
      activePageId: repairedActive,
      pages: pages,
      revisions: revisions,
      evidences: evidences,
      artifacts: artifacts,
      manifests: manifests,
      operations: operations,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persisted pending plan record (V6 §1: survives app restart instead of living only in memory).
class TurtleProPersistedPlanSpec {
  const TurtleProPersistedPlanSpec({
    required this.dshJobId,
    required this.accountScope,
    required this.conversationId,
    required this.assistantMessageId,
    required this.optTitle,
    required this.targetCapability,
    required this.selectedSkill,
    required this.selectedKbScope,
    required this.useKbEvidence,
    required this.kbQuery,
    required this.originalInstruction,
    required this.createdAtMs,
    this.projectId = '',
    this.pageId = '',
    this.targetPageCount,
    this.singlePageOnly = false,
    this.useWebSearch = false,
    this.referenceEvidence = const <Map<String, dynamic>>[],
    this.styleReference,
  });

  final String dshJobId;
  final String accountScope;
  final String conversationId;
  final String assistantMessageId;
  final String optTitle;
  final String targetCapability;
  final String selectedSkill;
  final String selectedKbScope;
  final bool useKbEvidence;
  final String kbQuery;
  final String originalInstruction;
  final int createdAtMs;
  final String projectId;
  final String pageId;
  final int? targetPageCount;
  final bool singlePageOnly;
  final bool useWebSearch;
  final List<Map<String, dynamic>> referenceEvidence;
  final Map<String, dynamic>? styleReference;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'dshJobId': dshJobId,
    'accountScope': accountScope,
    'conversationId': conversationId,
    'assistantMessageId': assistantMessageId,
    'optTitle': optTitle,
    'targetCapability': targetCapability,
    'selectedSkill': selectedSkill,
    'selectedKbScope': selectedKbScope,
    'useKbEvidence': useKbEvidence,
    'kbQuery': kbQuery,
    'originalInstruction': originalInstruction,
    'createdAtMs': createdAtMs,
    if (projectId.isNotEmpty) 'projectId': projectId,
    if (pageId.isNotEmpty) 'pageId': pageId,
    if (targetPageCount != null) 'targetPageCount': targetPageCount,
    if (singlePageOnly) 'singlePageOnly': true,
    if (useWebSearch) 'useWebSearch': true,
    if (referenceEvidence.isNotEmpty) 'referenceEvidence': referenceEvidence,
    if (styleReference != null) 'styleReference': styleReference,
  };

  factory TurtleProPersistedPlanSpec.fromJson(Map<String, dynamic> json) {
    final evRaw = json['referenceEvidence'];
    final ev = evRaw is List
        ? evRaw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    return TurtleProPersistedPlanSpec(
      dshJobId: '${json['dshJobId'] ?? ''}',
      accountScope: '${json['accountScope'] ?? ''}',
      conversationId: '${json['conversationId'] ?? ''}',
      assistantMessageId: '${json['assistantMessageId'] ?? ''}',
      optTitle: '${json['optTitle'] ?? 'PPT 制作与精修'}',
      targetCapability: '${json['targetCapability'] ?? 'ppt_create'}',
      selectedSkill: '${json['selectedSkill'] ?? 'auto'}',
      selectedKbScope: '${json['selectedKbScope'] ?? 'authorized'}',
      useKbEvidence: json['useKbEvidence'] != false,
      kbQuery: '${json['kbQuery'] ?? ''}',
      originalInstruction: '${json['originalInstruction'] ?? ''}',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      projectId: '${json['projectId'] ?? ''}',
      pageId: '${json['pageId'] ?? ''}',
      targetPageCount: (json['targetPageCount'] as num?)?.toInt(),
      singlePageOnly: json['singlePageOnly'] == true,
      useWebSearch: json['useWebSearch'] == true,
      referenceEvidence: ev,
      styleReference: json['styleReference'] is Map
          ? Map<String, dynamic>.from(json['styleReference'] as Map)
          : null,
    );
  }
}

/// Outcome of applying an async render result to a page (V6 §4 concurrency rules).
enum TurtleProRenderApplyOutcome {
  applied,
  savedAsCandidateBranch,
  ignoredStaleOrDeleted,
}

/// Per-account local project, page, version, and pending-plan store (V6 §4).
class TurtleProProjectStore extends ChangeNotifier {
  TurtleProProjectStore._();

  static final TurtleProProjectStore instance = TurtleProProjectStore._();

  /// Visible for unit testing to construct isolated store instances.
  @visibleForTesting
  factory TurtleProProjectStore.forTest() => TurtleProProjectStore._();

  static const String _projectsKeyPrefix = 'turtle_pro_v6_projects_v1_';
  static const String _plansKeyPrefix = 'turtle_pro_v6_pending_plans_v1_';
  static final Random _rng = Random();

  String _accountScope = '';
  bool _loaded = false;
  final Map<String, TurtleProProject> _projects = <String, TurtleProProject>{};
  final Map<String, String> _activeProjectByConversation = <String, String>{};
  final Map<String, TurtleProPersistedPlanSpec> _pendingPlans =
      <String, TurtleProPersistedPlanSpec>{};

  String get accountScope => _accountScope;
  bool get isLoaded => _loaded;

  static String scopeForSession(AuthSession session) =>
      '${session.apiBase.trim()}|${session.userId}';

  static String _newId(String prefix) {
    final now = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _rng.nextInt(1 << 20).toRadixString(36).padLeft(4, '0');
    return '${prefix}_${now}_$rand';
  }

  Future<void> ensureLoadedForSession(AuthSession session) =>
      ensureLoadedForScope(scopeForSession(session));

  /// Loads projects & pending plans strictly scoped to [scope].
  /// Switching accounts clears in-memory state first so data never leaks across accounts.
  Future<void> ensureLoadedForScope(String scope) async {
    final normalized = scope.trim();
    if (_loaded && _accountScope == normalized) return;
    _accountScope = normalized;
    _projects.clear();
    _activeProjectByConversation.clear();
    _pendingPlans.clear();
    _loaded = false;

    if (normalized.isEmpty) {
      _loaded = true;
      notifyListeners();
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final rawProjects = prefs.getString('$_projectsKeyPrefix$normalized');
      if (rawProjects != null && rawProjects.isNotEmpty) {
        final decoded = jsonDecode(rawProjects);
        if (decoded is Map) {
          final list = decoded['projects'];
          if (list is List) {
            for (final item in list) {
              if (item is Map) {
                final proj = TurtleProProject.fromJson(
                  Map<String, dynamic>.from(item),
                );
                if (proj.projectId.isNotEmpty &&
                    proj.accountScope == normalized) {
                  _projects[proj.projectId] = proj;
                }
              }
            }
          }
          final activeMap = decoded['activeByConversation'];
          if (activeMap is Map) {
            for (final entry in activeMap.entries) {
              final pid = '${entry.value ?? ''}';
              if (_projects.containsKey(pid)) {
                _activeProjectByConversation['${entry.key}'] = pid;
              }
            }
          }
        }
      }

      final rawPlans = prefs.getString('$_plansKeyPrefix$normalized');
      if (rawPlans != null && rawPlans.isNotEmpty) {
        final decoded = jsonDecode(rawPlans);
        if (decoded is List) {
          final cutoff =
              DateTime.now().millisecondsSinceEpoch -
              const Duration(hours: 24).inMilliseconds;
          for (final item in decoded) {
            if (item is Map) {
              final spec = TurtleProPersistedPlanSpec.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (spec.dshJobId.isNotEmpty &&
                  spec.accountScope == normalized &&
                  (spec.createdAtMs == 0 || spec.createdAtMs >= cutoff)) {
                _pendingPlans[spec.dshJobId] = spec;
              }
            }
          }
        }
      }
    } catch (_) {
      // Preserve readability even if a corrupted snapshot is encountered (V6 §4).
    }

    _loaded = true;
    notifyListeners();
  }

  Future<void> _persistProjects() async {
    if (_accountScope.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'accountScope': _accountScope,
        'projects': _projects.values
            .map((p) => p.toJson())
            .toList(growable: false),
        'activeByConversation': _activeProjectByConversation,
      });
      await prefs.setString('$_projectsKeyPrefix$_accountScope', payload);
    } catch (_) {}
  }

  Future<void> _persistPendingPlans() async {
    if (_accountScope.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode(
        _pendingPlans.values.map((p) => p.toJson()).toList(growable: false),
      );
      await prefs.setString('$_plansKeyPrefix$_accountScope', payload);
    } catch (_) {}
  }

  // ---- Pending Plan Persistence (V6 §1) ----

  TurtleProPersistedPlanSpec? pendingPlanFor(String dshJobId) =>
      _pendingPlans[dshJobId];

  bool hasPendingPlan(String dshJobId) => _pendingPlans.containsKey(dshJobId);

  Future<void> savePendingPlan(TurtleProPersistedPlanSpec spec) async {
    if (spec.accountScope != _accountScope && _accountScope.isNotEmpty) return;
    _pendingPlans[spec.dshJobId] = spec;
    notifyListeners();
    await _persistPendingPlans();
  }

  Future<TurtleProPersistedPlanSpec?> removePendingPlan(String dshJobId) async {
    final removed = _pendingPlans.remove(dshJobId);
    if (removed != null) {
      notifyListeners();
      await _persistPendingPlans();
    }
    return removed;
  }

  // ---- Project Queries ----

  List<TurtleProProject> projectsForConversation(String conversationId) {
    final list =
        _projects.values
            .where((p) => p.conversationId == conversationId)
            .toList(growable: false)
          ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  TurtleProProject? projectById(String projectId) => _projects[projectId];

  TurtleProProject? activeProjectForConversation(String conversationId) {
    final pid = _activeProjectByConversation[conversationId];
    if (pid != null && _projects.containsKey(pid)) {
      return _projects[pid];
    }
    final list = projectsForConversation(conversationId);
    return list.isEmpty ? null : list.first;
  }

  Future<void> setActiveProject(String conversationId, String projectId) async {
    if (!_projects.containsKey(projectId)) return;
    _activeProjectByConversation[conversationId] = projectId;
    notifyListeners();
    await _persistProjects();
  }

  /// Creates a new local project (no forced total page count per V6 §3).
  Future<TurtleProProject> createProject({
    required String conversationId,
    required String title,
    String goal = '',
    String audience = '',
    String styleRevision = 'auto',
    bool createInitialPage = true,
    String initialPageTitle = '第 1 页',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final projectId = _newId('proj');
    final pages = <String, TurtleProPage>{};
    final order = <String>[];
    String? activePageId;

    if (createInitialPage) {
      final pid = _newId('pg');
      pages[pid] = TurtleProPage(pageId: pid, title: initialPageTitle);
      order.add(pid);
      activePageId = pid;
    }

    final project = TurtleProProject(
      accountScope: _accountScope,
      conversationId: conversationId,
      projectId: projectId,
      title: title.trim().isEmpty ? '未命名创作项目' : title.trim(),
      revision: 1,
      goal: goal.trim(),
      audience: audience.trim(),
      styleRevision: styleRevision,
      pageOrder: order,
      activePageId: activePageId,
      pages: pages,
      createdAtMs: now,
      updatedAtMs: now,
    );
    _projects[projectId] = project;
    _activeProjectByConversation[conversationId] = projectId;
    notifyListeners();
    await _persistProjects();
    return project;
  }

  Future<TurtleProProject> ensureProjectForConversation({
    required String conversationId,
    required String fallbackTitle,
  }) async {
    final existing = activeProjectForConversation(conversationId);
    if (existing != null) return existing;
    return createProject(
      conversationId: conversationId,
      title: fallbackTitle,
    );
  }

  Future<void> setActivePage(String projectId, String? pageId) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    if (pageId != null && !proj.pageOrder.contains(pageId)) return;
    _projects[projectId] = proj.copyWith(
      activePageId: pageId,
      clearActivePage: pageId == null,
    );
    notifyListeners();
    await _persistProjects();
  }

  Future<TurtleProPage?> addPage(
    String projectId, {
    String? title,
    bool select = true,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) return null;
    final pid = _newId('pg');
    final nextNum = proj.pageOrder.length + 1;
    final page = TurtleProPage(
      pageId: pid,
      title: (title ?? '').trim().isEmpty ? '第 $nextNum 页' : title!.trim(),
    );
    final nextPages = Map<String, TurtleProPage>.from(proj.pages)..[pid] = page;
    final nextOrder = List<String>.from(proj.pageOrder)..add(pid);
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pages: nextPages,
      pageOrder: nextOrder,
      activePageId: select ? pid : proj.activePageId,
    );
    notifyListeners();
    await _persistProjects();
    return page;
  }

  /// Appends a new immutable draft revision for [pageId].
  /// Throws [StateError] if the page is locked or deleted.
  /// Never overwrites `confirmedRevId` or `currentArtifactId` (V6 §4).
  Future<TurtleProRevision> addDraftRevision({
    required String projectId,
    required String pageId,
    required String content,
    String? title,
    List<String> preservedQuotes = const <String>[],
    List<String> evidenceIds = const <String>[],
    String styleRef = '',
  }) async {
    final proj = _projects[projectId];
    if (proj == null) throw StateError('Project not found: $projectId');
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) {
      throw StateError('Page not found or deleted: $pageId');
    }
    if (page.locked) {
      throw StateError('页面「${page.title}」已锁定，请先解锁再修改内容');
    }
    final revId = _newId('rev');
    final rev = TurtleProRevision(
      revisionId: revId,
      parentId: page.draftRevId ?? page.confirmedRevId,
      pageId: pageId,
      content: content,
      preservedQuotes: preservedQuotes,
      evidenceIds: evidenceIds,
      styleRef: styleRef.isEmpty ? proj.styleRevision : styleRef,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final updatedPage = page.copyWith(
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : null,
      draftRevId: revId,
      copyState: TurtleProCopyState.draft,
    );
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pages: Map<String, TurtleProPage>.from(proj.pages)..[pageId] = updatedPage,
      revisions: Map<String, TurtleProRevision>.from(proj.revisions)
        ..[revId] = rev,
    );
    notifyListeners();
    await _persistProjects();
    return rev;
  }

  /// Confirms [revisionId] (or current draft) on [pageId].
  /// Does NOT trigger rendering (V6 §2). Marks existing artifact `stale` if source rev changed.
  Future<void> confirmPageRevision({
    required String projectId,
    required String pageId,
    String? revisionId,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) return;
    if (page.locked) {
      throw StateError('页面「${page.title}」已锁定，请先解锁再确认新版本');
    }
    final targetRev = revisionId ?? page.draftRevId;
    if (targetRev == null || !proj.revisions.containsKey(targetRev)) return;

    var nextArtifactState = page.artifactState;
    if (page.currentArtifactId != null) {
      final art = proj.artifacts[page.currentArtifactId!];
      if (art != null && art.sourceRevisionId != targetRev) {
        nextArtifactState = TurtleProArtifactState.stale;
      }
    }

    final updatedPage = page.copyWith(
      confirmedRevId: targetRev,
      copyState: TurtleProCopyState.confirmed,
      artifactState: nextArtifactState,
    );
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pages: Map<String, TurtleProPage>.from(proj.pages)..[pageId] = updatedPage,
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Non-destructive rollback: creates a new revision copying [targetRevisionId].
  Future<TurtleProRevision> rollbackPageRevision({
    required String projectId,
    required String pageId,
    required String targetRevisionId,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) throw StateError('Project not found');
    final target = proj.revisions[targetRevisionId];
    if (target == null || target.pageId != pageId) {
      throw StateError('Target revision not found on page');
    }
    return addDraftRevision(
      projectId: projectId,
      pageId: pageId,
      content: target.content,
      preservedQuotes: target.preservedQuotes,
      evidenceIds: target.evidenceIds,
      styleRef: target.styleRef,
    );
  }

  Future<void> setPageLocked(String projectId, String pageId, bool locked) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) return;
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(locked: locked),
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Renames a page title (allowed even when unlocked; blocked if locked).
  Future<void> renamePage(
    String projectId,
    String pageId,
    String newTitle,
  ) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) return;
    if (page.locked) {
      throw StateError('页面「${page.title}」已锁定，请先解锁再重命名');
    }
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(title: trimmed),
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Restores a specific historical or candidate artifact as the page's active artifact.
  Future<void> restorePageArtifact({
    required String projectId,
    required String pageId,
    required String artifactId,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) return;
    if (page.locked) {
      throw StateError('页面「${page.title}」已锁定，请先解锁再切换版本');
    }
    if (!proj.artifacts.containsKey(artifactId)) return;
    final nextCandidates = List<String>.from(page.candidateArtifactIds);
    if (page.currentArtifactId != null &&
        page.currentArtifactId != artifactId &&
        !nextCandidates.contains(page.currentArtifactId)) {
      nextCandidates.add(page.currentArtifactId!);
    }
    nextCandidates.remove(artifactId);
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(
          currentArtifactId: artifactId,
          artifactState: TurtleProArtifactState.ready,
          candidateArtifactIds: nextCandidates,
        ),
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Reorders active pages. Locked pages MAY be moved (V6 §2).
  /// Individual page artifacts remain valid; merged manifest staleness is computed automatically.
  Future<void> reorderPages(String projectId, List<String> newOrder) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final activeSet = proj.pageOrder.toSet();
    final unique = <String>[];
    final seen = <String>{};
    for (final id in newOrder) {
      if (activeSet.contains(id) && seen.add(id)) {
        unique.add(id);
      }
    }
    for (final id in proj.pageOrder) {
      if (seen.add(id)) unique.add(id);
    }
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pageOrder: unique,
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Duplicates [pageId] into a new unlocked page with a fresh ID.
  Future<TurtleProPage?> duplicatePage(String projectId, String pageId) async {
    final proj = _projects[projectId];
    if (proj == null) return null;
    final src = proj.pages[pageId];
    if (src == null || src.isDeleted) return null;

    final newPageId = _newId('pg');
    final nextRevs = Map<String, TurtleProRevision>.from(proj.revisions);
    String? copiedRevId;
    final srcRevId = src.draftRevId ?? src.confirmedRevId;
    if (srcRevId != null && proj.revisions[srcRevId] != null) {
      final srcRev = proj.revisions[srcRevId]!;
      copiedRevId = _newId('rev');
      nextRevs[copiedRevId] = TurtleProRevision(
        revisionId: copiedRevId,
        parentId: srcRevId,
        pageId: newPageId,
        content: srcRev.content,
        preservedQuotes: srcRev.preservedQuotes,
        evidenceIds: srcRev.evidenceIds,
        styleRef: srcRev.styleRef,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    final copied = TurtleProPage(
      pageId: newPageId,
      title: '${src.title}（副本）',
      draftRevId: copiedRevId,
      copyState: copiedRevId != null
          ? TurtleProCopyState.draft
          : TurtleProCopyState.discussing,
      locked: false,
    );
    final idx = proj.pageOrder.indexOf(pageId);
    final nextOrder = List<String>.from(proj.pageOrder);
    if (idx >= 0) {
      nextOrder.insert(idx + 1, newPageId);
    } else {
      nextOrder.add(newPageId);
    }
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pageOrder: nextOrder,
      activePageId: newPageId,
      pages: Map<String, TurtleProPage>.from(proj.pages)..[newPageId] = copied,
      revisions: nextRevs,
    );
    notifyListeners();
    await _persistProjects();
    return copied;
  }

  /// Soft-deletes a page into the local recycle bin (undoable).
  /// Refuses if locked (V6 §2).
  Future<void> softDeletePage(String projectId, String pageId) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) return;
    if (page.locked) {
      throw StateError('页面「${page.title}」已锁定，请先解锁再删除');
    }
    final nextOrder = proj.pageOrder
        .where((id) => id != pageId)
        .toList(growable: false);
    final nextActive = proj.activePageId == pageId
        ? (nextOrder.isNotEmpty ? nextOrder.first : null)
        : proj.activePageId;
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pageOrder: nextOrder,
      activePageId: nextActive,
      clearActivePage: nextActive == null,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(
          deletedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Restores a soft-deleted page from the local recycle bin.
  Future<void> restorePage(String projectId, String pageId) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || !page.isDeleted) return;
    final nextOrder = List<String>.from(proj.pageOrder);
    if (!nextOrder.contains(pageId)) nextOrder.add(pageId);
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      pageOrder: nextOrder,
      activePageId: pageId,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(clearDeletedAt: true),
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Marks a page as currently rendering so the project panel immediately
  /// reflects live generation progress without clearing any prior usable artifact.
  Future<void> markPageRendering({
    required String projectId,
    required String pageId,
    String? title,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) return;
    _projects[projectId] = proj.copyWith(
      activePageId: pageId,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(
          title: (title != null && title.trim().isNotEmpty)
              ? title.trim()
              : null,
          artifactState: TurtleProArtifactState.rendering,
        ),
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Applies an async render completion under V6 §4 concurrency guards:
  /// - Deleted page: never resurrected -> ignored.
  /// - Locked page or source revision changed while rendering -> saved as candidate branch,
  ///   never silently overwrites `currentArtifactId`.
  /// - Failed render: never clears last usable `currentArtifactId`.
  Future<TurtleProRenderApplyOutcome> applyPageRenderResult({
    required String projectId,
    required String pageId,
    required String baseRevisionId,
    TurtleProArtifact? artifact,
    bool failed = false,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) return TurtleProRenderApplyOutcome.ignoredStaleOrDeleted;
    final page = proj.pages[pageId];
    if (page == null || page.isDeleted) {
      return TurtleProRenderApplyOutcome.ignoredStaleOrDeleted;
    }

    if (failed || artifact == null) {
      // Never clear currentArtifactId on failure (V6 §4).
      final nextState = page.currentArtifactId != null
          ? page.artifactState
          : TurtleProArtifactState.failed;
      _projects[projectId] = proj.copyWith(
        pages: Map<String, TurtleProPage>.from(proj.pages)
          ..[pageId] = page.copyWith(artifactState: nextState),
      );
      notifyListeners();
      await _persistProjects();
      return TurtleProRenderApplyOutcome.applied;
    }

    final nextArtifacts = Map<String, TurtleProArtifact>.from(proj.artifacts)
      ..[artifact.artifactId] = artifact;

    final currentTargetRev = page.confirmedRevId ?? page.draftRevId ?? '';
    final revDrifted =
        baseRevisionId.isNotEmpty &&
        currentTargetRev.isNotEmpty &&
        currentTargetRev != baseRevisionId;

    if (page.locked || revDrifted) {
      final nextCandidates = List<String>.from(page.candidateArtifactIds)
        ..add(artifact.artifactId);
      _projects[projectId] = proj.copyWith(
        artifacts: nextArtifacts,
        pages: Map<String, TurtleProPage>.from(proj.pages)
          ..[pageId] = page.copyWith(candidateArtifactIds: nextCandidates),
      );
      notifyListeners();
      await _persistProjects();
      return TurtleProRenderApplyOutcome.savedAsCandidateBranch;
    }

    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      artifacts: nextArtifacts,
      pages: Map<String, TurtleProPage>.from(proj.pages)
        ..[pageId] = page.copyWith(
          currentArtifactId: artifact.artifactId,
          artifactState: TurtleProArtifactState.ready,
          copyState: page.copyState == TurtleProCopyState.discussing
              ? TurtleProCopyState.confirmed
              : page.copyState,
        ),
    );
    notifyListeners();
    await _persistProjects();
    return TurtleProRenderApplyOutcome.applied;
  }

  Future<void> recordManifest({
    required String projectId,
    required TurtleProManifest manifest,
    TurtleProArtifact? exportArtifact,
  }) async {
    final proj = _projects[projectId];
    if (proj == null) return;
    final nextArtifacts = Map<String, TurtleProArtifact>.from(proj.artifacts);
    if (exportArtifact != null) {
      nextArtifacts[exportArtifact.artifactId] = exportArtifact;
    }
    final nextManifests = List<TurtleProManifest>.from(proj.manifests)
      ..add(manifest);
    _projects[projectId] = proj.copyWith(
      revision: proj.revision + 1,
      artifacts: nextArtifacts,
      manifests: nextManifests,
    );
    notifyListeners();
    await _persistProjects();
  }

  /// Deletes a local project (never deletes copies user saved to Drive per V6 §4).
  Future<void> deleteProject(String projectId) async {
    final removed = _projects.remove(projectId);
    if (removed == null) return;
    _activeProjectByConversation.removeWhere((_, v) => v == projectId);
    notifyListeners();
    await _persistProjects();
  }
}

List<String> _stringList(dynamic raw) {
  if (raw is! List) return const <String>[];
  return raw.map((e) => '$e').where((s) => s.isNotEmpty).toList(growable: false);
}
