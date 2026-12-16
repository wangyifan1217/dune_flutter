import 'package:flutter/foundation.dart';

import 'lighthouse_asset_board.dart';
import 'lighthouse_biz.dart' show lighthouseBizClearCache;
import 'lighthouse_visibility_sheet.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 · 视角切换（2026-12-16）
//
//   授权管理人（或权限页里开了「可切换视角」的人）在权限页点「看他的灯塔」，
//   整个灯塔按那个人的权限显示（只读）。只在灯塔内：只有 lighthouse-go 认请求头。
//   切换 / 退出时外壳按 [lighthouseViewAs] 换 key 重建灯塔页（页面里的缓存跟着清），
//   这里再清掉几个跨页面的静态缓存，免得两个人的数混在一起。
// ═════════════════════════════════════════════════════════════════════════════

class LhViewAs {
  const LhViewAs({required this.userId, required this.name, this.avatarUrl = ''});

  final int userId;
  final String name;
  final String avatarUrl;
}

/// 现在以谁的视角看灯塔；null = 自己。
final ValueNotifier<LhViewAs?> lighthouseViewAs = ValueNotifier<LhViewAs?>(null);

/// 本人是否有切换视角权限（视角模式下灯塔会按目标人重建，靠它保留顶部「眼睛 / 换人」与弹窗快捷眼）。
final ValueNotifier<bool> lighthouseSelfCanViewAs = ValueNotifier<bool>(false);

/// 本次会话最近查看过的人（最多保留 6 个，供灯塔「切换视角」抽屉快捷点击）。
final List<LhViewAs> lighthouseRecentViewAs = <LhViewAs>[];

/// 请求头：lighthouse-go 见 cmd/lighthouse-svc/view_as.go。
const String kLighthouseViewAsHeader = 'X-Lighthouse-View-As';

void lighthouseEnterViewAs(int userId, String name, {String avatarUrl = ''}) {
  if (userId <= 0) return;
  final trimmed = name.trim().isEmpty ? '用户$userId' : name.trim();
  final av = avatarUrl.trim();
  lighthouseRecentViewAs.removeWhere((e) => e.userId == userId);
  lighthouseRecentViewAs.insert(0, LhViewAs(userId: userId, name: trimmed, avatarUrl: av));
  if (lighthouseRecentViewAs.length > 6) {
    lighthouseRecentViewAs.removeRange(6, lighthouseRecentViewAs.length);
  }
  if (lighthouseViewAs.value?.userId == userId) {
    if (av.isNotEmpty && lighthouseViewAs.value?.avatarUrl != av) {
      lighthouseViewAs.value = LhViewAs(userId: userId, name: trimmed, avatarUrl: av);
    }
    return;
  }
  _clearSharedCaches();
  lighthouseViewAs.value = LhViewAs(userId: userId, name: trimmed, avatarUrl: av);
}

void lighthouseExitViewAs() {
  if (lighthouseViewAs.value == null) return;
  _clearSharedCaches();
  lighthouseViewAs.value = null;
}

/// 每次切换 / 退出视角递增，避免跨人或改完权限再切回时命中旧的静态曲线缓存。
int lighthouseViewAsGeneration = 0;

final Set<VoidCallback> _viewAsCacheClearers = <VoidCallback>{};

void lighthouseRegisterViewAsCacheClearer(VoidCallback clearer) {
  _viewAsCacheClearers.add(clearer);
}

void _clearSharedCaches() {
  lighthouseViewAsGeneration++;
  LighthouseAssetTrendLoader.clearCache();
  lighthouseBizClearCache();
  LhVisibilityCounts.instance.invalidateAll();
  for (final clearer in _viewAsCacheClearers) {
    clearer();
  }
}
