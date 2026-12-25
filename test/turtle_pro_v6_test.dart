import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dunes_app/features/ai_workspace/turtle_pro_intent_router.dart';
import 'package:dunes_app/features/ai_workspace/turtle_pro_project_store.dart';

void main() {
  group('TurtleProIntentRouter (V6 §2 / C01-C03)', () {
    test('C01: discussion, candidate refinement, confirm-only & guards never trigger file job', () {
      for (final msg in [
        '先讨论第一页，给三个方向',
        '第二个再简洁一点，保留这句',
        '就用这个',
        '就这个，先别做',
        '先别生成，让我再想想',
        '怎么生成 PPT？',
        '明天再改第二页数字',
      ]) {
        final intent = TurtleProIntentRouter.parse(msg);
        expect(intent.triggersFileJob, isFalse, reason: 'Failed for: $msg');
      }

      final cand = TurtleProIntentRouter.parse('第二个再简洁一点，保留这句');
      expect(cand.candidateIndex, 2);
      expect(cand.explicitPageNumbers, isEmpty);

      final confirm = TurtleProIntentRouter.parse('就用这个');
      expect(confirm.kind, TurtleProIntentKind.confirmCopy);
      expect(confirm.triggersFileJob, isFalse);
    });

    test('C02: distinguishes single-page render from full-deck render', () {
      final p1 = TurtleProIntentRouter.parse('生成第一页');
      expect(p1.kind, TurtleProIntentKind.renderSinglePage);
      expect(p1.explicitPageNumbers, [1]);
      expect(p1.requestedTotalPages, 1);
      expect(p1.triggersFileJob, isTrue);

      final p1Short = TurtleProIntentRouter.parse('生成 1P');
      expect(p1Short.kind, TurtleProIntentKind.renderSinglePage);
      expect(p1Short.explicitPageNumbers, [1]);

      final p2Natural = TurtleProIntentRouter.parse('单独把第二页做出来');
      expect(p2Natural.kind, TurtleProIntentKind.renderSinglePage);
      expect(p2Natural.explicitPageNumbers, [2]);
      expect(p2Natural.triggersFileJob, isTrue);

      final deck = TurtleProIntentRouter.parse('直接生成整份 12 页');
      expect(deck.kind, TurtleProIntentKind.renderDeck);
      expect(deck.requestedTotalPages, 12);
      expect(deck.triggersFileJob, isTrue);
    });

    test('Scope parser supports ranges, P-notation, and ignores candidate phrases', () {
      expect(
        TurtleProIntentRouter.parseExplicitPageNumbers('修改第 2–4 页'),
        [2, 3, 4],
      );
      expect(
        TurtleProIntentRouter.parseExplicitPageNumbers('只改 P2 和 5P'),
        [2, 5],
      );
      expect(
        TurtleProIntentRouter.parseExplicitPageNumbers('第二个标题改短一点'),
        isEmpty,
      );
    });

    test('C03: explicit no-web directive overrides web search', () {
      final intent = TurtleProIntentRouter.parse('第二页讲行业规模，禁网，只查知识库');
      expect(intent.disallowWebSearch, isTrue);
      expect(intent.requestWebSearch, isFalse);
      expect(intent.requestKbSearch, isTrue);
    });

    test('Merge & PDF export intent parsing', () {
      final mergeOnly = TurtleProIntentRouter.parse('把两页合并，先不要美化');
      expect(mergeOnly.kind, TurtleProIntentKind.merge);
      expect(mergeOnly.preserveNoBeautify, isTrue);
      expect(mergeOnly.exportPdf, isFalse);

      final mergePdf = TurtleProIntentRouter.parse('重新合并并导出 PDF');
      expect(mergePdf.kind, TurtleProIntentKind.merge);
      expect(mergePdf.exportPdf, isTrue);
    });
  });

  group('TurtleProProjectStore (V6 §4 / C04, C05, C10)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('C04: account isolation & pending plan recovery across restarts', () async {
      final storeA = TurtleProProjectStore.forTest();
      await storeA.ensureLoadedForScope('https://a.test|101');
      final proj = await storeA.createProject(
        conversationId: 'conv-1',
        title: '能源 BP',
      );
      await storeA.savePendingPlan(
        TurtleProPersistedPlanSpec(
          dshJobId: 'dsh-job-1',
          accountScope: 'https://a.test|101',
          conversationId: 'conv-1',
          assistantMessageId: 'msg-1',
          optTitle: 'PPT 制作与精修',
          targetCapability: 'ppt_create',
          selectedSkill: 'mckinsey-bp',
          selectedKbScope: 'authorized',
          useKbEvidence: true,
          kbQuery: '能源',
          originalInstruction: '生成能源 BP',
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          projectId: proj.projectId,
        ),
      );

      // Simulate restart under same account -> recovers project & pending plan
      final storeARestarted = TurtleProProjectStore.forTest();
      await storeARestarted.ensureLoadedForScope('https://a.test|101');
      expect(
        storeARestarted.activeProjectForConversation('conv-1')?.title,
        '能源 BP',
      );
      expect(storeARestarted.hasPendingPlan('dsh-job-1'), isTrue);

      // Switch to different account -> complete isolation
      await storeARestarted.ensureLoadedForScope('https://a.test|202');
      expect(storeARestarted.activeProjectForConversation('conv-1'), isNull);
      expect(storeARestarted.hasPendingPlan('dsh-job-1'), isFalse);
    });

    test('C05 & C10: lock, reorder, non-destructive rollback, and stale render branch', () async {
      final store = TurtleProProjectStore.forTest();
      await store.ensureLoadedForScope('https://a.test|101');
      final proj = await store.createProject(
        conversationId: 'conv-2',
        title: '汇报',
      );
      final p1 = proj.activePages.first;
      final p2 = (await store.addPage(proj.projectId, title: '第 2 页'))!;

      // Draft -> confirm -> render P1
      final rev1 = await store.addDraftRevision(
        projectId: proj.projectId,
        pageId: p1.pageId,
        content: '第一页初稿',
      );
      await store.confirmPageRevision(
        projectId: proj.projectId,
        pageId: p1.pageId,
      );
      final art1 = TurtleProArtifact(
        artifactId: 'art-1',
        sourceRevisionId: rev1.revisionId,
        fileType: 'pptx',
        createdAtMs: 1000,
      );
      final outcome1 = await store.applyPageRenderResult(
        projectId: proj.projectId,
        pageId: p1.pageId,
        baseRevisionId: rev1.revisionId,
        artifact: art1,
      );
      expect(outcome1, TurtleProRenderApplyOutcome.applied);

      // Lock P1 -> editing or deleting throws, but reordering succeeds!
      await store.setPageLocked(proj.projectId, p1.pageId, true);
      expect(
        () => store.addDraftRevision(
          projectId: proj.projectId,
          pageId: p1.pageId,
          content: '试图改锁定页',
        ),
        throwsStateError,
      );
      expect(
        () => store.softDeletePage(proj.projectId, p1.pageId),
        throwsStateError,
      );
      await store.reorderPages(proj.projectId, [p2.pageId, p1.pageId]);
      expect(
        store.projectById(proj.projectId)!.pageOrder,
        [p2.pageId, p1.pageId],
      );

      // Late render arriving while locked -> saved as candidate branch, never overwrites art1
      final lateArt = TurtleProArtifact(
        artifactId: 'art-late',
        sourceRevisionId: rev1.revisionId,
        fileType: 'pptx',
        createdAtMs: 2000,
      );
      final lateOutcome = await store.applyPageRenderResult(
        projectId: proj.projectId,
        pageId: p1.pageId,
        baseRevisionId: rev1.revisionId,
        artifact: lateArt,
      );
      expect(lateOutcome, TurtleProRenderApplyOutcome.savedAsCandidateBranch);
      final updatedP1 = store.projectById(proj.projectId)!.pages[p1.pageId]!;
      expect(updatedP1.currentArtifactId, 'art-1');
      expect(updatedP1.candidateArtifactIds, contains('art-late'));

      // Failed render never clears currentArtifactId
      await store.applyPageRenderResult(
        projectId: proj.projectId,
        pageId: p1.pageId,
        baseRevisionId: rev1.revisionId,
        failed: true,
      );
      expect(
        store.projectById(proj.projectId)!.pages[p1.pageId]!.currentArtifactId,
        'art-1',
      );

      // Unlock + draft v2 + non-destructive rollback to v1
      await store.setPageLocked(proj.projectId, p1.pageId, false);
      await store.addDraftRevision(
        projectId: proj.projectId,
        pageId: p1.pageId,
        content: '第一页二稿',
      );
      final rolled = await store.rollbackPageRevision(
        projectId: proj.projectId,
        pageId: p1.pageId,
        targetRevisionId: rev1.revisionId,
      );
      expect(rolled.revisionId, isNot(rev1.revisionId));
      expect(rolled.content, '第一页初稿');

      // Soft-delete & undo restore on P2
      await store.softDeletePage(proj.projectId, p2.pageId);
      expect(store.projectById(proj.projectId)!.pageOrder, [p1.pageId]);
      await store.restorePage(proj.projectId, p2.pageId);
      expect(
        store.projectById(proj.projectId)!.pageOrder,
        contains(p2.pageId),
      );
    });
  });
}
