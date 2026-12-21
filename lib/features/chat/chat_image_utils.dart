import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

import '../../core/layout/chat_layout.dart';

/// 表情包（GIF）固定展示框。
///
/// 微信、QQ 都不按原图像素或图片气泡的百分比缩放：原图常见 240～800，
/// 按 80% 会忽大忽小。会话里固定进约 120 的方框（与后台相册宫格一致），
/// 点开预览仍看原图。小图不放大。
const Size kChatGifBubbleMaxSize = Size(120, 120);

/// 表情包上限：不超过 [photoMax]，窄屏时跟着图片气泡一起变小。
Size chatGifBubbleMaxSize(Size photoMax) {
  final w = photoMax.width < kChatGifBubbleMaxSize.width
      ? photoMax.width
      : kChatGifBubbleMaxSize.width;
  final h = photoMax.height < kChatGifBubbleMaxSize.height
      ? photoMax.height
      : kChatGifBubbleMaxSize.height;
  return Size(w, h);
}

/// 微信 / 工作台 IM 风格：会话内图片上限。
/// 宽屏用绝对上限，避免按整窗宽度比例把气泡撑得过高。
Size chatImageBubbleMaxSize(BuildContext context) {
  final screenW = MediaQuery.sizeOf(context).width;
  if (!shouldExpandChatBubbles) {
    if (screenW >= 900) {
      // 对齐 admin-web `.im-msg-image`：max-width 200 / max-height 240
      return const Size(200, 240);
    }
    return Size(screenW * 0.32, screenW * 0.38);
  }
  // Android：直板机比例不变；折叠展开后按栏宽约 45%。
  if (screenW <= kChatPhoneWidthCap) {
    return Size(screenW * 0.32, screenW * 0.38);
  }
  return Size(
    screenW * kChatImageFoldWidthFactor,
    screenW * kChatImageFoldWidthFactor * (0.38 / 0.32),
  );
}

/// 按原图比例缩放到上限框内，保证完整可见。
Size chatImageBubbleDisplaySize(
  double sourceWidth,
  double sourceHeight, {
  required double maxWidth,
  required double maxHeight,
}) {
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    return Size(maxWidth, maxWidth * 0.75);
  }
  var w = sourceWidth;
  var h = sourceHeight;
  final widthScale = maxWidth / w;
  final heightScale = maxHeight / h;
  final scale = widthScale < heightScale ? widthScale : heightScale;
  if (scale < 1) {
    w *= scale;
    h *= scale;
  }
  return Size(w, h);
}

class _ImageDimensionRequest {
  const _ImageDimensionRequest(this.bytes);

  final Uint8List bytes;
}

(int, int)? _decodeImageDimensions(_ImageDimensionRequest req) {
  final decoded = img.decodeImage(req.bytes);
  if (decoded == null) return null;
  return (decoded.width, decoded.height);
}

/// 解析图片像素尺寸（后台 isolate）。
Future<(int width, int height)?> decodeChatImageDimensions(Uint8List bytes) {
  return compute(_decodeImageDimensions, _ImageDimensionRequest(bytes));
}

/// 选图/编辑链路最长边（IM 场景足够，显著加快导出）。
const double kChatImagePickMaxEdge = 2048;

/// 选图压缩质量（Android/iOS 原生缩放时使用）。
const int kChatImagePickQuality = 90;

/// 编辑器导出最长边上限。选图阶段不再主动缩放；常见手机原图（4K/8K）
/// 可以保留原始像素，超过上限时才做保护性缩放。
const int kChatImageEditorMaxOutputEdge = 8192;

/// 编辑器导出 JPEG 质量。查看原图时优先保证清晰度，预览图仍由单独的
/// [buildChatImagePreview] 生成并上传。
const int kChatImageEditorJpegQuality = 100;

/// 聊天图片压缩产物：用于在会话中展示的缩略/预览图。
class ChatImagePreview {
  const ChatImagePreview({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

class _PreviewRequest {
  const _PreviewRequest(this.bytes, this.maxDim, this.quality);

  final Uint8List bytes;
  final int maxDim;
  final int quality;
}

Uint8List? _encodePreview(_PreviewRequest req) {
  final decoded = img.decodeImage(req.bytes);
  if (decoded == null) return null;
  final w = decoded.width;
  final h = decoded.height;
  final longest = w > h ? w : h;
  final resized = longest > req.maxDim
      ? img.copyResize(
          decoded,
          width: w >= h ? req.maxDim : (w * req.maxDim / h).round(),
          height: h > w ? req.maxDim : (h * req.maxDim / w).round(),
        )
      : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: req.quality));
}

class _RgbaJpegRequest {
  const _RgbaJpegRequest(this.pixels, this.width, this.height, this.quality);

  final Uint8List pixels;
  final int width;
  final int height;
  final int quality;
}

Uint8List _encodeRgbaJpeg(_RgbaJpegRequest req) {
  // ui.ImageByteFormat.rawRgba 返回的是预乘 Alpha 的 RGBA 字节。
  // 转 JPEG（无 Alpha 通道）前先按白底合成到 3 通道 RGB，避免透明 PNG 或桌面剪贴板图变黑/异常。
  final pixelCount = req.width * req.height;
  final rgb = Uint8List(pixelCount * 3);
  final src = req.pixels;
  for (var i = 0, s = 0, d = 0; i < pixelCount && s + 3 < src.length; i++, s += 4, d += 3) {
    final a = src[s + 3];
    if (a == 255) {
      rgb[d] = src[s];
      rgb[d + 1] = src[s + 1];
      rgb[d + 2] = src[s + 2];
    } else if (a == 0) {
      rgb[d] = 255;
      rgb[d + 1] = 255;
      rgb[d + 2] = 255;
    } else {
      final inv = 255 - a;
      final r = src[s] + inv;
      final g = src[s + 1] + inv;
      final b = src[s + 2] + inv;
      rgb[d] = r > 255 ? 255 : r;
      rgb[d + 1] = g > 255 ? 255 : g;
      rgb[d + 2] = b > 255 ? 255 : b;
    }
  }
  final image = img.Image.fromBytes(
    width: req.width,
    height: req.height,
    bytes: rgb.buffer,
    numChannels: 3,
    order: img.ChannelOrder.rgb,
  );
  return Uint8List.fromList(img.encodeJpg(image, quality: req.quality));
}

/// 用引擎解码并缩到最长边，再在后台线程压成 JPEG。
///
/// `package:image` 的纯 Dart 解码在大图、PNG 截图上会占住界面十几秒。
/// 引擎解码走系统图像库，界面可以继续响应。
Future<Uint8List?> _jpegFromEngine(
  Uint8List bytes,
  int maxDim,
  int quality,
) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width;
    final h = descriptor.height;
    if (w <= 0 || h <= 0) return null;
    final codecFuture = descriptor.instantiateCodec(
      targetWidth: w >= h && (w > maxDim || h > maxDim) ? maxDim : null,
      targetHeight: h > w && (w > maxDim || h > maxDim) ? maxDim : null,
    );
    codec = await codecFuture;
    final frame = await codec.getNextFrame();
    image = frame.image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (rgba == null) return null;
    final pixels = Uint8List.fromList(
      rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
    );
    return compute(
      _encodeRgbaJpeg,
      _RgbaJpegRequest(pixels, image.width, image.height, quality),
    );
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

Future<Uint8List?> _jpegFromEncoded(
  Uint8List bytes,
  int maxDim,
  int quality,
) async {
  if (!kIsWeb) {
    try {
      final native = await _jpegFromEngine(bytes, maxDim, quality);
      if (native != null && native.isNotEmpty) return native;
    } catch (error, stack) {
      debugPrint('[Chat] native image encode failed: $error\n$stack');
    }
  }
  return compute(_encodePreview, _PreviewRequest(bytes, maxDim, quality));
}

Future<(int, int)?> _encodedPixelSize(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width;
    final h = descriptor.height;
    if (w <= 0 || h <= 0) return null;
    return (w, h);
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// 非「原图」发送时的默认压缩：最长边 [kChatImagePickMaxEdge]，质量 [kChatImagePickQuality]。
/// 返回 null 表示无需压缩（已更小或无法解码），调用方应回退源文件。
Future<Uint8List?> compressChatImageForSend(
  Uint8List bytes, {
  String fileName = 'image.jpg',
  int maxDim = 0,
  int quality = 0,
}) async {
  final dim = maxDim > 0 ? maxDim : kChatImagePickMaxEdge.round();
  final q = quality > 0 ? quality : kChatImagePickQuality;
  try {
    final jpeg = await _jpegFromEncoded(bytes, dim, q);
    if (jpeg == null || jpeg.isEmpty) return null;
    if (jpeg.length >= bytes.length) return null;
    return jpeg;
  } catch (_) {
    return null;
  }
}

bool _bytesLookLikeGif(Uint8List bytes) {
  return bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61;
}

/// 生成用于会话内展示的压缩预览图（最长边 [maxDim]px，JPEG [quality]% 质量）。
///
/// 返回 null 表示无需/无法生成（GIF、解码失败，或压缩后体积反而更大），
/// 调用方应回退为直接使用原图展示。解码走系统图像库，JPEG 编码在后台线程。
Future<ChatImagePreview?> buildChatImagePreview(
  Uint8List bytes, {
  String fileName = 'image.jpg',
  int maxDim = 1280,
  int quality = 70,
}) async {
  // GIF 抽成 JPEG 只会留下一帧，而且常常是不完整的小帧。会话直接播原文件。
  if (fileName.toLowerCase().endsWith('.gif') || _bytesLookLikeGif(bytes)) {
    return null;
  }
  try {
    final jpeg = await _jpegFromEncoded(bytes, maxDim, quality);
    if (jpeg == null || jpeg.isEmpty) return null;
    // 压缩后没有更小（例如本身就是很小的图）就不生成预览，避免无意义的二次上传。
    if (jpeg.length >= bytes.length) return null;
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    return ChatImagePreview(
      bytes: jpeg,
      fileName: '$base-preview.jpg',
      mimeType: 'image/jpeg',
    );
  } catch (_) {
    return null;
  }
}

class _EditorPrepareRequest {
  const _EditorPrepareRequest(this.bytes, this.maxDim, this.quality);

  final Uint8List bytes;
  final int maxDim;
  final int quality;
}

Uint8List _prepareForEditor(_EditorPrepareRequest req) {
  final decoded = img.decodeImage(req.bytes);
  if (decoded == null) return req.bytes;
  final w = decoded.width;
  final h = decoded.height;
  final longest = w > h ? w : h;
  if (longest <= req.maxDim) return req.bytes;
  final resized = img.copyResize(
    decoded,
    width: w >= h ? req.maxDim : (w * req.maxDim / h).round(),
    height: h > w ? req.maxDim : (h * req.maxDim / w).round(),
  );
  return Uint8List.fromList(img.encodeJpg(resized, quality: req.quality));
}

/// 进入编辑器前按需缩小超大原图，减轻截屏导出耗时。
Future<Uint8List> prepareChatImageForEditor(
  Uint8List bytes, {
  int maxDim = kChatImageEditorMaxOutputEdge,
  int quality = kChatImageEditorJpegQuality,
}) async {
  if (!kIsWeb) {
    try {
      final size = await _encodedPixelSize(bytes);
      if (size != null) {
        final longest = size.$1 > size.$2 ? size.$1 : size.$2;
        if (longest <= maxDim) return bytes;
        final jpeg = await _jpegFromEngine(bytes, maxDim, quality);
        if (jpeg != null && jpeg.isNotEmpty) return jpeg;
      }
    } catch (error) {
      debugPrint('[Chat] prepare editor image failed: $error');
    }
  }
  return compute(
    _prepareForEditor,
    _EditorPrepareRequest(bytes, maxDim, quality),
  );
}
