import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The same sand artwork used in the motion preview, with independent parts.
class NovaSandAvatar extends StatefulWidget {
  const NovaSandAvatar({
    super.key,
    required this.size,
    this.thinking = false,
    this.unread = false,
    this.animate = true,
  });

  final double size;
  final bool thinking;
  final bool unread;
  final bool animate;

  @override
  State<NovaSandAvatar> createState() => _NovaSandAvatarState();
}

class _NovaSandAvatarState extends State<NovaSandAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..addStatusListener(_finished);
  Timer? _timer;
  ui.Image? _base;
  ui.Image? _parts;
  bool _greeting = false;
  bool _hover = false;
  bool _ready = false;

  bool get _animationsEnabled =>
      widget.animate &&
      TickerMode.valuesOf(context).enabled &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void initState() {
    super.initState();
    _loadImages();
  }

  Future<void> _loadImages() async {
    final images = await Future.wait([
      _decode('assets/images/xiaotao_base.png'),
      _decode('assets/images/xiaotao_parts.png'),
    ]);
    if (!mounted) {
      for (final image in images) {
        image.dispose();
      }
      return;
    }
    setState(() {
      _base = images[0];
      _parts = images[1];
    });
  }

  Future<ui.Image> _decode(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ready = true;
    _schedule();
  }

  @override
  void didUpdateWidget(covariant NovaSandAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thinking != widget.thinking ||
        oldWidget.unread != widget.unread ||
        oldWidget.animate != widget.animate) {
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (!_ready || !_animationsEnabled) {
      _motion.stop();
      return;
    }
    final delay = _greeting || _hover
        ? Duration.zero
        : widget.thinking || widget.unread
        ? const Duration(milliseconds: 200)
        : const Duration(seconds: 3);
    _timer = Timer(delay, () {
      if (mounted && _animationsEnabled) _motion.forward(from: 0);
    });
  }

  void _finished(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    _greeting = false;
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _motion.dispose();
    _base?.dispose();
    _parts?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        _hover = true;
        _schedule();
      },
      onExit: (_) {
        _hover = false;
        _schedule();
      },
      child: Listener(
        onPointerDown: (_) {
          _greeting = true;
          _schedule();
        },
        child: SizedBox.square(
          dimension: widget.size,
          child: AnimatedBuilder(
            animation: _motion,
            builder: (context, _) => CustomPaint(
              painter: _SandPainter(
                base: _base,
                parts: _parts,
                progress: _animationsEnabled ? _motion.value : 0,
                thinking: widget.thinking,
                waving:
                    !widget.thinking && (_greeting || _hover || widget.unread),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SandPainter extends CustomPainter {
  const _SandPainter({
    required this.base,
    required this.parts,
    required this.progress,
    required this.thinking,
    required this.waving,
  });

  final ui.Image? base;
  final ui.Image? parts;
  final double progress;
  final bool thinking;
  final bool waving;

  @override
  void paint(Canvas canvas, Size size) {
    final background = base;
    final overlay = parts;
    if (background == null || overlay == null) return;
    canvas.save();
    canvas.scale(size.width / 1280, size.height / 1280);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    const full = Rect.fromLTWH(0, 0, 1280, 1280);
    canvas.drawImageRect(background, full, full, paint);

    final blink = !thinking && !waving
        ? math.max(0.07, 1 - math.sin(progress * math.pi))
        : 1.0;
    final gaze = thinking ? 20 * math.sin(progress * math.pi * 2) : 0.0;
    for (final x in [380.0, 720.0]) {
      canvas.save();
      canvas.translate(x + 70 + gaze, 745);
      canvas.scale(1, blink);
      canvas.drawImageRect(
        overlay,
        Rect.fromLTWH(x, 670, 140, 150),
        const Rect.fromLTWH(-70, -75, 140, 150),
        paint,
      );
      canvas.restore();
    }

    canvas.save();
    canvas.translate(975, 930);
    if (waving) canvas.rotate(math.sin(progress * math.pi * 4) * 0.25);
    canvas.drawImageRect(
      overlay,
      const Rect.fromLTWH(930, 780, 200, 210),
      const Rect.fromLTWH(-45, -150, 200, 210),
      paint,
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SandPainter old) =>
      old.base != base ||
      old.parts != parts ||
      old.progress != progress ||
      old.thinking != thinking ||
      old.waving != waving;
}
