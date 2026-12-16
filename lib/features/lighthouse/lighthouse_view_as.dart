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
  const LhViewAs({required this.userId, required this.name});

  final int userId;
  final String name;
}

/// 现在以谁的视角看灯塔；null = 自己。
final ValueNotifier<LhViewAs?> lighthouseViewAs = ValueNotifier<LhViewAs?>(null);

/// 请求头：lighthouse-go 见 cmd/lighthouse-svc/view_as.go。
const String kLighthouseViewAsHeader = 'X-Lighthouse-View-As';

void lighthouseEnterViewAs(int userId, String name) {
  if (userId <= 0) return;
  _clearSharedCaches();
  lighthouseViewAs.value = LhViewAs(userId: userId, name: name);
}

void lighthouseExitViewAs() {
  if (lighthouseViewAs.value == null) return;
  _clearSharedCaches();
  lighthouseViewAs.value = null;
}

void _clearSharedCaches() {
  LighthouseAssetTrendLoader.clearCache();
  lighthouseBizClearCache();
  LhVisibilityCounts.instance.invalidateAll();
}
