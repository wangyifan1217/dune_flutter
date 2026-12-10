import 'package:flutter/widgets.dart';

Widget buildCorsSafeImageImpl({
  required String url,
  required double width,
  required double height,
  required BoxFit fit,
  bool hitTestOverlay = false,
  VoidCallback? onError,
}) {
  return Image.network(
    url,
    width: width,
    height: height,
    fit: fit,
    gaplessPlayback: true,
    errorBuilder: onError == null
        ? null
        : (_, _, _) {
            onError();
            return const SizedBox.shrink();
          },
  );
}
