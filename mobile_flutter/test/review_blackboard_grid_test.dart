import 'package:arcvault_mobile/core/review_blackboard_grid.dart';
import 'package:arcvault_mobile/core/review_stickers.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/review_split_workspace.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AnnotationItem _makeAnn(
  String id,
  AnnotationType type,
  int anchorStart, {
  AnnotationStatus status = AnnotationStatus.open,
}) {
  return AnnotationItem(
    id: id,
    type: type,
    revisionKind:
        type == AnnotationType.revision ? RevisionKind.replace : null,
    author: '审稿人',
    date: '2026-12-02',
    originalText: '原文-$id',
    commentText: type == AnnotationType.comment ? '批注-$id' : null,
    suggestedText: type == AnnotationType.revision ? '修订-$id' : null,
    anchorStart: anchorStart,
    anchorEnd: anchorStart + 4,
    status: status,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('review_blackboard_grid pure logic', () {
    test('extracts only Level-1 headings and computes 3x2 horizontal grid for 6 headings', () {
      const doc = '''# 一、引言
引言内容
## 1.1 背景
### 1.1.1 细节
# 二、方法
方法内容
# 三、设计
设计内容
# 四、实验
实验内容
# 五、讨论
讨论内容
# 六、结论
结论内容''';

      final h1 = extractLevel1Sections(doc);
      expect(h1.map((e) => e.title).toList(), [
        '一、引言',
        '二、方法',
        '三、设计',
        '四、实验',
        '五、讨论',
        '六、结论',
      ]);

      final dims = computeBlackboardGridDimensions(h1.length);
      expect(dims.cols, 3);
      expect(dims.rows, 2);

      final notes = [
        _makeAnn('c1', AnnotationType.comment, h1[0].start + 2),
        _makeAnn('r1', AnnotationType.revision, h1[0].start + 4),
        _makeAnn('c2', AnnotationType.comment, h1[3].start + 2),
      ];
      final partitions = buildBlackboardGridPartitions(
        documentText: doc,
        notes: notes,
        isZh: true,
      );
      expect(partitions.length, 6);
      expect(partitions[0].commentNotes.map((e) => e.id).toList(), ['c1']);
      expect(partitions[0].revisionNotes.map((e) => e.id).toList(), ['r1']);
      expect(partitions[3].commentNotes.map((e) => e.id).toList(), ['c2']);
      expect(partitions[3].revisionNotes, isEmpty);
    });

    test('chunks notes into rows of at most 6 items', () {
      final notes = List.generate(
        13,
        (i) => _makeAnn('n$i', AnnotationType.comment, i),
      );
      final chunks = chunkBlackboardNotes(notes);
      expect(chunks.map((c) => c.length).toList(), [6, 6, 1]);
      expect(chunkBlackboardNotes(const <AnnotationItem>[]), isEmpty);
    });
  });

  group('ReviewSplitWorkspace blackboard grid & capsule behavior', () {
    testWidgets(
      'shows 3x2 grid by H1, navigates into partition with <=6 notes per row, capsule switches partition without jumping document, and wheel on capsule scrolls horizontally without zooming board',
      (tester) async {
        tester.view.physicalSize = const Size(480, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const doc = '''# 一、引言章节内容很长标题
正文一
## 1.1 二级小节不应出现在悬浮栏
### 1.1.1 三级小节不应出现
# 二、相关工作与文献综述
正文二
# 三、核心架构与算法设计
正文三
# 四、实验评估与消融分析
正文四
# 五、应用限制与未来工作
正文五
# 六、总结与展望章节
正文六''';

        final h1 = extractLevel1Sections(doc);
        expect(h1.length, 6);

        // 8 comments + 7 revisions inside Section 2; 1 comment in Section 1
        final anns = <AnnotationItem>[
          _makeAnn('s1_c0', AnnotationType.comment, h1[0].start + 2),
          for (var i = 0; i < 8; i++)
            _makeAnn('s2_c$i', AnnotationType.comment, h1[1].start + 2),
          for (var i = 0; i < 7; i++)
            _makeAnn('s2_r$i', AnnotationType.revision, h1[1].start + 4),
        ];

        final jumpedPositions = <int>[];
        bool Function()? backFn;

        await tester.pumpWidget(
          MaterialApp(
            theme: ArcThemeTokens.fromSettings(const AppSettingsModel())
                .toMaterialTheme(),
            home: Scaffold(
              body: ReviewSplitWorkspace(
                docId: 'doc_grid',
                annotations: anns,
                selectedId: 's1_c0',
                documentText: doc,
                settings: const AppSettingsModel(),
                effectiveAiPolicy: AiPrivacyPolicy.cloudOrLocal,
                readOnly: false,
                allStickers: [
                  ...kJournalStripStickers,
                  ...kDefaultBasicStickers,
                ],
                archiveStickers: const [],
                onAddCustomSticker: (_) {},
                onAddArchiveSticker: (_) {},
                onUpdateArchiveSticker: (_, {stickerId, textOverlay}) {},
                onSelect: (_) {},
                onLocate: (_) {},
                onJumpToPosition: jumpedPositions.add,
                onAcceptRevision: (_) {},
                onRejectRevision: (_) {},
                onToggleResolveComment: (_) {},
                onReplyComment: (_, __) {},
                onApplyAiSuggestion: (_, __) {},
                onHaptic: (_) {},
                onRegisterBackHandler: (fn) => backFn = fn,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter Blackboard
        await tester.tap(find.text('黑板'));
        await tester.pumpAndSettle();

        // Verify 3x2 grid overview
        expect(find.text('3×2'), findsOneWidget);
        expect(
          find.byKey(const Key('arc_blackboard_grid_overview')),
          findsOneWidget,
        );
        for (final sec in h1) {
          expect(
            find.byKey(Key('arc_bb_grid_card_${sec.id}')),
            findsOneWidget,
          );
        }

        // Verify bottom floating capsule ONLY displays H1 headings (no H2/H3)
        final capsuleFinder =
            find.byKey(const Key('arc_blackboard_capsule'));
        expect(capsuleFinder, findsOneWidget);
        expect(
          find.descendant(
            of: capsuleFinder,
            matching: find.textContaining('二级小节'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: capsuleFinder,
            matching: find.textContaining('三级小节'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: capsuleFinder,
            matching: find.text('二、相关工作与文献综述'),
          ),
          findsOneWidget,
        );

        // Mouse wheel over capsule scrolls capsule horizontally without zooming InteractiveViewer
        final viewerBefore = tester.widget<InteractiveViewer>(
          find.byKey(const Key('arc_blackboard_interactive_viewer')),
        );
        final scaleBefore =
            viewerBefore.transformationController!.value.getMaxScaleOnAxis();
        final capsuleScrollFinder = find.descendant(
          of: capsuleFinder,
          matching: find.byType(SingleChildScrollView),
        );
        final capsuleScrollView =
            tester.widget<SingleChildScrollView>(capsuleScrollFinder);
        final initialCapsuleOffset = capsuleScrollView.controller!.offset;

        final capsuleCenter = tester.getCenter(capsuleScrollFinder);
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.hover(capsuleCenter));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
        await tester.pump();

        expect(
          capsuleScrollView.controller!.offset,
          greaterThan(initialCapsuleOffset),
        );
        expect(
          viewerBefore.transformationController!.value.getMaxScaleOnAxis(),
          closeTo(scaleBefore, 1e-6),
        );

        // Tap Section 2 pill in floating capsule -> enters Section 2 partition WITHOUT calling onJumpToPosition
        await tester.tap(
          find.descendant(
            of: capsuleFinder,
            matching: find.text('二、相关工作与文献综述'),
          ),
        );
        await tester.pumpAndSettle();

        expect(jumpedPositions, isEmpty);
        expect(
          find.byKey(Key('arc_blackboard_partition_${h1[1].id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('arc_bb_grid_back_btn')),
          findsOneWidget,
        );

        // Verify independent comment rows (6 + 2) and revision rows (6 + 1)
        final commentRowsCol = tester.widget<Column>(
          find.byKey(const Key('arc_bb_comment_rows')),
        );
        final commentRowWidgets =
            commentRowsCol.children.whereType<Row>().toList();
        expect(commentRowWidgets.length, 2);
        // 6 notes + 5 SizedBox spacers = 11 children in row 0; 2 notes + 1 spacer = 3 in row 1
        expect(
          commentRowWidgets[0].children.where((w) => w is! SizedBox).length,
          6,
        );
        expect(
          commentRowWidgets[1].children.where((w) => w is! SizedBox).length,
          2,
        );

        final revisionRowsCol = tester.widget<Column>(
          find.byKey(const Key('arc_bb_revision_rows')),
        );
        final revisionRowWidgets =
            revisionRowsCol.children.whereType<Row>().toList();
        expect(revisionRowWidgets.length, 2);
        expect(
          revisionRowWidgets[0].children.where((w) => w is! SizedBox).length,
          6,
        );
        expect(
          revisionRowWidgets[1].children.where((w) => w is! SizedBox).length,
          1,
        );

        // Tap top-left back icon -> returns to Grid Overview
        await tester.tap(find.byKey(const Key('arc_bb_grid_back_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('arc_blackboard_grid_overview')),
          findsOneWidget,
        );

        // Tap grid card 1 -> enters Section 1; system Back returns to Grid Overview, then closes Blackboard
        await tester.tap(find.byKey(Key('arc_bb_grid_card_${h1[0].id}')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(Key('arc_blackboard_partition_${h1[0].id}')),
          findsOneWidget,
        );

        expect(backFn?.call(), isTrue);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('arc_blackboard_grid_overview')),
          findsOneWidget,
        );

        expect(backFn?.call(), isTrue);
        await tester.pumpAndSettle();
        expect(find.text('审阅黑板'), findsNothing);
      },
    );

    testWidgets(
      'blackboard top toolbar renders all elements on a single line without wrapping or overlapping on narrow phone width (360dp)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ArcThemeTokens.fromSettings(const AppSettingsModel())
                .toMaterialTheme(),
            home: Scaffold(
              body: ReviewSplitWorkspace(
                docId: 'doc_narrow',
                annotations: [
                  _makeAnn('c1', AnnotationType.comment, 4),
                ],
                selectedId: 'c1',
                documentText: '# 第一章\n正文',
                settings: const AppSettingsModel(),
                effectiveAiPolicy: AiPrivacyPolicy.cloudOrLocal,
                readOnly: false,
                allStickers: [
                  ...kJournalStripStickers,
                  ...kDefaultBasicStickers,
                ],
                archiveStickers: const [],
                onAddCustomSticker: (_) {},
                onAddArchiveSticker: (_) {},
                onUpdateArchiveSticker: (_, {stickerId, textOverlay}) {},
                onSelect: (_) {},
                onLocate: (_) {},
                onJumpToPosition: (_) {},
                onAcceptRevision: (_) {},
                onRejectRevision: (_) {},
                onToggleResolveComment: (_) {},
                onReplyComment: (_, __) {},
                onApplyAiSuggestion: (_, __) {},
                onHaptic: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('黑板'));
        await tester.pumpAndSettle();

        final toolbarFinder = find.byKey(const Key('arc_blackboard_toolbar'));
        expect(toolbarFinder, findsOneWidget);
        expect(tester.getSize(toolbarFinder).height, lessThanOrEqualTo(44));

        final titleRect = tester.getRect(find.text('审阅黑板'));
        final stickerRect = tester.getRect(find.text('贴纸库'));
        final centerRect = tester.getRect(find.text('回到中心'));
        final editRect = tester.getRect(find.text('返回编辑'));

        // All elements share the same single line (center Y within 4px)
        expect((titleRect.center.dy - stickerRect.center.dy).abs(), lessThan(4));
        expect((stickerRect.center.dy - centerRect.center.dy).abs(), lessThan(4));
        expect((centerRect.center.dy - editRect.center.dy).abs(), lessThan(4));

        // Strictly ordered left-to-right with no overlap
        expect(titleRect.right, lessThan(stickerRect.left));
        expect(stickerRect.right, lessThan(centerRect.left));
        expect(centerRect.right, lessThan(editRect.left));
      },
    );
  });
}
