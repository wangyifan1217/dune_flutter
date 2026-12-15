import 'package:dunes_app/features/desktop/windows_frame_binding.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('visible windows pass through every request', (tester) async {
    var frames = 0;
    final limiter = HiddenFrameLimiter(() => false, () => frames++);
    for (var i = 0; i < 100; i++) {
      limiter.schedule();
    }
    expect(frames, 100);
  });

  testWidgets('hidden bursts coalesce and idle does not poll', (tester) async {
    var frames = 0;
    final limiter = HiddenFrameLimiter(() => true, () => frames++);
    for (var i = 0; i < 100; i++) {
      limiter.schedule();
    }
    await tester.pump(const Duration(milliseconds: 499));
    expect(frames, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(frames, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(frames, 1);
  });

  testWidgets('restore flushes once and cancels delayed work', (tester) async {
    var hidden = true;
    var frames = 0;
    final limiter = HiddenFrameLimiter(() => hidden, () => frames++);
    limiter.schedule();
    hidden = false;
    limiter.flush();
    limiter.flush();
    expect(frames, 1);
    limiter.schedule();
    expect(frames, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(frames, 2);
  });

  testWidgets('a visible request beats a late restore event', (tester) async {
    var hidden = true;
    var frames = 0;
    final limiter = HiddenFrameLimiter(() => hidden, () => frames++);
    limiter.schedule();
    hidden = false;
    limiter.schedule();
    expect(frames, 1);
    limiter.flush();
    await tester.pump(const Duration(seconds: 1));
    expect(frames, 1);
  });

  testWidgets('continuous hidden animation still makes progress', (
    tester,
  ) async {
    var frames = 0;
    late final HiddenFrameLimiter limiter;
    limiter = HiddenFrameLimiter(() => true, () {
      if (++frames < 4) limiter.schedule();
    });
    limiter.schedule();
    await tester.pump(const Duration(seconds: 2));
    expect(frames, 4);
  });
}
