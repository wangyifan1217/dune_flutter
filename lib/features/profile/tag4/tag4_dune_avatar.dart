import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/widgets/cached_network_image.dart';
import '../../conversation/conversation_service.dart';
import '../../workbench/native_avatar_presets.dart';
import 'tag4_dune_avatar_disk.dart';

/// 一粒沙用哪张头像。取图顺序和 [ImUserAvatar] 一致：
/// 直链 > objectKey > 系统预设；都没有就是没设置过头像。
@immutable
class DuneAvatar {
  const DuneAvatar._(this.key, {this.url, this.svg, this.fileKey});

  final String key;
  final String? url;
  final String? svg;

  /// 本机缓存用的名字。直链可能带会过期的签名，只有 objectKey 才稳定。
  final String? fileKey;

  static DuneAvatar? resolve({
    required ConversationService service,
    String? preset,
    String? objectKey,
    String? url,
  }) {
    bool isUrl(String value) {
      final lower = value.toLowerCase();
      return lower.startsWith('http://') || lower.startsWith('https://');
    }

    final rawKey = (objectKey ?? '').trim();
    final fileKey = rawKey.isEmpty || isUrl(rawKey) ? null : rawKey;
    final direct = (url ?? '').trim();
    final source = direct.isNotEmpty ? direct : (isUrl(rawKey) ? rawKey : '');
    if (source.isNotEmpty) {
      final address = isUrl(source)
          ? source
          : service.mediaProxyUrl(source, bucket: 'user-avatars');
      return DuneAvatar._(address, url: address, fileKey: fileKey);
    }
    if (rawKey.isNotEmpty) {
      final cached = dunesAvatarResolvedUrlCache[rawKey] ?? '';
      final address = cached.isNotEmpty
          ? cached
          : service.mediaProxyUrl(rawKey, bucket: 'user-avatars');
      return DuneAvatar._(address, url: address, fileKey: fileKey);
    }
    final id = (preset ?? '').trim();
    final svg = id.isEmpty ? null : nativeAvatarPresetSvg(id);
    return svg == null ? null : DuneAvatar._('preset:$id', svg: svg);
  }

  @override
  bool operator ==(Object other) => other is DuneAvatar && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// 沙丘头像库：把头像提前裁成统一大小的圆角方图，画布里直接贴。
///
/// 首页和标签四页面共用一份；同时最多下载 [_parallel] 张，
/// 避免全公司头像一起请求把网关打满。加载完一张就通知画布重画。
class DuneAvatarStore extends ChangeNotifier {
  DuneAvatarStore._();

  static final DuneAvatarStore instance = DuneAvatarStore._();

  static const int _side = 128;
  static const int _capacity = 600;
  static const int _parallel = 12;
  static const Duration _retryAfter = Duration(minutes: 1);

  final LinkedHashMap<String, ui.Image> _images =
      LinkedHashMap<String, ui.Image>();
  final Queue<DuneAvatar> _queue = Queue<DuneAvatar>();
  final Set<String> _pending = <String>{};
  final Map<String, DateTime> _failedAt = <String, DateTime>{};
  int _running = 0;
  bool _notifying = false;

  /// 已经可以画的头像；还没下载好或失败返回 null。
  ui.Image? imageOf(DuneAvatar avatar) => _images[avatar.key];

  void request(Iterable<DuneAvatar> avatars) {
    for (final avatar in avatars) {
      final key = avatar.key;
      final ready = _images.remove(key);
      if (ready != null) {
        // 重新放到末尾：最近用到的最后才淘汰。
        _images[key] = ready;
        continue;
      }
      if (_pending.contains(key)) continue;
      final failed = _failedAt[key];
      if (failed != null && DateTime.now().difference(failed) < _retryAfter) {
        continue;
      }
      _pending.add(key);
      _queue.add(avatar);
    }
    _pump();
  }

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      _running++;
      unawaited(_loadOne(_queue.removeFirst()));
    }
  }

  Future<void> _loadOne(DuneAvatar avatar) async {
    try {
      final ui.Image image;
      if (avatar.svg != null) {
        image = await _fromSvg(avatar.svg!);
      } else if (await _fromFile(avatar) case final saved?) {
        image = saved;
      } else {
        image = await _fromNetwork(avatar.url!);
        final key = avatar.fileKey;
        // 存的是副本，内存里那张随时可能被淘汰。
        if (key != null) unawaited(_save(key, image.clone()));
      }
      _failedAt.remove(avatar.key);
      _images[avatar.key] = image;
      while (_images.length > _capacity) {
        _images.remove(_images.keys.first)?.dispose();
      }
      _notify();
    } catch (_) {
      // 下载失败就先显示姓氏，一分钟后再次用到时重试。
      _failedAt[avatar.key] = DateTime.now();
    } finally {
      _pending.remove(avatar.key);
      _running--;
      _pump();
    }
  }

  /// 一批头像往往前后脚到，合到一起再通知，画布一帧只重画一次。
  void _notify() {
    if (_notifying) return;
    _notifying = true;
    Timer(const Duration(milliseconds: 16), () {
      _notifying = false;
      notifyListeners();
    });
  }

  Future<ui.Image?> _fromFile(DuneAvatar avatar) async {
    final key = avatar.fileKey;
    if (key == null) return null;
    final bytes = await readDuneAvatarFile(key);
    if (bytes == null) return null;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(String key, ui.Image image) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      await writeDuneAvatarFile(
        key,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } catch (_) {
      // 存不下来就下次再下载。
    } finally {
      image.dispose();
    }
  }

  Future<ui.Image> _fromSvg(String svg) async {
    final info = await vg.loadPicture(SvgStringLoader(svg), null);
    try {
      return await _compose((canvas) {
        canvas
          ..scale(_side / info.size.width, _side / info.size.height)
          ..drawPicture(info.picture);
      });
    } finally {
      info.picture.dispose();
    }
  }

  Future<ui.Image> _fromNetwork(String url) async {
    final loaded = Completer<ImageInfo>();
    // 只限宽，保持原比例，下面再居中裁成方形，长方形照片不会被压扁。
    final stream = ResizeImage(
      NetworkImage(url),
      width: _side,
      policy: ResizeImagePolicy.exact,
    ).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        // 动图只用第一帧。
        if (loaded.isCompleted) {
          info.dispose();
        } else {
          loaded.complete(info);
        }
      },
      onError: (error, stack) {
        if (!loaded.isCompleted) loaded.completeError(error, stack);
      },
    );
    stream.addListener(listener);
    try {
      final info = await loaded.future.timeout(const Duration(seconds: 20));
      try {
        return await _compose((canvas) {
          final image = info.image;
          final edge = math.min(image.width, image.height).toDouble();
          canvas.drawImageRect(
            image,
            Rect.fromLTWH(
              (image.width - edge) / 2,
              // 竖图偏上取景，尽量留住脸。
              (image.height - edge) * 0.3,
              edge,
              edge,
            ),
            Rect.fromLTWH(0, 0, _side.toDouble(), _side.toDouble()),
            Paint()..filterQuality = FilterQuality.medium,
          );
        });
      } finally {
        info.dispose();
      }
    } finally {
      stream.removeListener(listener);
    }
  }

  Future<ui.Image> _compose(void Function(Canvas canvas) draw) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final side = _side.toDouble();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, side, side),
        Radius.circular(side * 0.16),
      ),
    );
    draw(canvas);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(_side, _side);
    } finally {
      picture.dispose();
    }
  }
}
