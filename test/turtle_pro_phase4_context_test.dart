import 'package:dunes_app/features/ai_workspace/turtle_context_sanitizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 4 (A01) Unified effective context builder', () {
    test('uses compression summary + recent tail without old raw markers', () {
      const oldMarker = 'UNIQUE_RAW_MARKER_MSG_001_SHOULD_NOT_LEAK';
      final effective = <TurtleEffectiveContextEntry>[
        const TurtleEffectiveContextEntry(
          role: 'system',
          content: '项目青松47：预算8600元，原已用2300元。',
          isCompressionSummary: true,
        ),
        const TurtleEffectiveContextEntry(
          role: 'user',
          content: '新增支出400元，请记住最新余额。',
        ),
        const TurtleEffectiveContextEntry(
          role: 'assistant',
          content: '已记录，总支出2700元，余额5900元。[[TURTLE_PRO_JOB:ppt_123]]',
        ),
      ];

      final res = TurtleContextSanitizer.buildEffectiveProContext(effective);
      expect(res.hasContext, isTrue);
      expect(res.usedSummary, isTrue);
      expect(res.hasMissingOlderBackground, isFalse);
      expect(res.contextBlock, contains('青松47'));
      expect(res.contextBlock, contains('新增支出400元'));
      expect(res.contextBlock, isNot(contains(oldMarker)));
      expect(res.contextBlock, isNot(contains('TURTLE_PRO_JOB')));
    });

    test(
      'empty or opaque native compaction falls back to recent tail with warning, never full history',
      () {
        final effective = <TurtleEffectiveContextEntry>[
          const TurtleEffectiveContextEntry(
            role: 'system',
            content: '',
            isCompressionSummary: true,
            isOpaqueNativeCompaction: true,
          ),
          for (var i = 1; i <= 12; i++)
            TurtleEffectiveContextEntry(
              role: i.isOdd ? 'user' : 'assistant',
              content: '消息_$i 内容',
            ),
        ];

        final res = TurtleContextSanitizer.buildEffectiveProContext(
          effective,
          maxTailMessages: 4,
        );
        expect(res.usedSummary, isFalse);
        expect(res.hasMissingOlderBackground, isTrue);
        expect(res.warnings, isNotEmpty);
        expect(res.includedMessageCount, 4);
        // Only the last 4 messages (9..12) are kept; older messages (1..8) are NOT included
        expect(res.contextBlock, contains('消息_12'));
        expect(res.contextBlock, contains('消息_9'));
        expect(res.contextBlock, isNot(contains('消息_1 ')));
        expect(res.contextBlock, isNot(contains('消息_8 ')));
      },
    );

    test('redacts credentials and strips internal markers from effective context', () {
      final effective = <TurtleEffectiveContextEntry>[
        const TurtleEffectiveContextEntry(
          role: 'user',
          content: 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.secretpayload 请整理汇报',
        ),
      ];

      final res = TurtleContextSanitizer.buildEffectiveProContext(effective);
      expect(res.contextBlock, contains('***已脱敏***'));
      expect(res.contextBlock, isNot(contains('secretpayload')));
      expect(res.contextBlock, contains('请整理汇报'));
    });

    test('returns empty context cleanly when conversation was cleared', () {
      final res = TurtleContextSanitizer.buildEffectiveProContext(const []);
      expect(res.hasContext, isFalse);
      expect(res.usedSummary, isFalse);
      expect(res.hasMissingOlderBackground, isFalse);
      expect(res.includedMessageCount, 0);
    });
  });
}
