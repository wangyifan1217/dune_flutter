import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// desktop_drop 是窗口级监听，看不见的 DropTarget 仍按屏幕矩形收拖放。
/// keep-alive 切走（TickerMode 关）或上面盖着 Dialog 时不要挂监听。
bool desktopDropLive(BuildContext context) {
  if (!TickerMode.valuesOf(context).enabled) return false;
  final route = ModalRoute.of(context);
  if (route != null && !route.isCurrent) return false;
  return true;
}

/// 桌面端（Windows / macOS）：与手机 APP 分 channel；侧栏含通讯 / NOVA / 灯塔 / 我的。
bool get isDesktopCommOnly =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// 兼容旧命名。
bool get isWindowsDesktopCommOnly => isDesktopCommOnly;

/// 桌面端允许进入的屏。
bool isDesktopAllowedCommScreen(String screenId) {
  return const <String>{
    // 通讯
    'C1',
    'C2',
    'C3',
    'C4',
    'C5',
    'C6',
    'C7',
    'CR',
    'C9',
    'C10',
    'C11',
    'C12',
    'C13',
    'CF',
    'Z2',
    'Z4',
    'AS1',
    'AS2',
    'AS3',
    'AA1',
    'AA2',
    'AA3',
    'TA1',
    'KA1',
    'DA1',
    'XA1',
    'WS1',
    'RA1',
    'AN1',
    'HP1',
    // 我的及审批 / 知识库 / 企业微盘
    'B2',
    'B2P',
    'B2RHYTHM',
    'B2COLLAB',
    'B2KNOWLEDGE',
    'B2BUSINESS',
    'B2PERF_CENTER',
    'B2TAG4',
    'B2PERF',
    'B2HR',
    'B2SALES',
    'B2PURCHASE',
    'B1',
    'B3',
    'B10',
    'B13',
    'B14',
    'P1',
    'XFP',
    'XFU',
    'XF',
    'XFS',
    'K1',
    'K2',
    'K3',
    'FD1',
    'WX',
    // 会议纪要（桌面端可上传 MM0，不含现场录音）
    'MM-L',
    'MM0',
    'MM',
    // 千机 / 灯塔
    'QJ',
    'QJC',
    'QJCD',
    'QJD',
    'QJI',
    'QJA',
    'CT1',
    'XR1',
    'AM1',
    'OD1',
    'QJT',
    'QJP',
    'QJM',
    'QJMT',
    'QJTD',
    'QJMM',
    'QJMD',
    'QJMA',
    'QJTO',
    'QJAM',
    'QJDE',
    'QJSS',
    'QJKB',
    'QJTS',
    'QJDR',
    'QJGR',
    'QJSL',
    'QJMO',
    'QJPA',
    'QJEA',
    'QJEAB',
    'QJWP',
    'QJUH',
    'QJUHD',
    'QJFS',
    'QJFSD',
    'QJTR',
    'QJTRI',
    'QJTI',
    'QJCF',
    'QJMB',
    'QJR',
    'QJRA',
    'QJRC',
    'LH',
    'LM',
  }.contains(screenId);
}

/// 兼容旧命名。
bool isWindowsAllowedCommScreen(String screenId) =>
    isDesktopAllowedCommScreen(screenId);

/// PC 端按住 Ctrl / Command 点击时进入多选。
bool desktopMultiSelectModifierHeld() {
  if (!isDesktopCommOnly) return false;
  return HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;
}
