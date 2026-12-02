import 'package:arcvault_mobile/core/free_cursor.dart';
import 'package:arcvault_mobile/models/archive_models.dart';
import 'package:arcvault_mobile/theme/arc_theme.dart';
import 'package:arcvault_mobile/widgets/mobile_quick_format_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

Widget _wrapWithTheme(Widget child) {
  final tokens = ArcThemeTokens.fromSettings(const AppSettingsModel());
  return MaterialApp(
    theme: tokens.toMaterialTheme(),
    home: Scaffold(body: child),
  );
}

class _TestFreeCursorHarness extends StatefulWidget {
  const _TestFreeCursorHarness({
    required this.initialText,
    this.readOnly = false,
    this.splitPreview = false,
    this.onHaptic,
    this.onNoCursor,
    this.onSelectionChangeLog,
  });

  final String initialText;
  final bool readOnly;
  final bool splitPreview;
  final void Function(HapticPattern)? onHaptic;
  final VoidCallback? onNoCursor;
  final void Function(TextSelection)? onSelectionChangeLog;

  @override
  State<_TestFreeCursorHarness> createState() => _TestFreeCursorHarnessState();
}

class _TestFreeCursorHarnessState extends State<_TestFreeCursorHarness>
    implements FreeCursorTarget {
  late final TextEditingController _textCtrl;
  final FocusNode _focusNode = FocusNode();
  final ScrollController _editorScroll = ScrollController();
  final ScrollController _barScroll = ScrollController();
  final FreeCursorController _freeCursorCtrl = FreeCursorController();
  final GlobalKey _fieldKey = GlobalKey();
  final GlobalKey _viewportKey = GlobalKey();

  EditableTextState? _dragEditable;
  RenderEditable? _dragRenderEditable;
  Color? _savedCursorColor;
  TextSelection? _dragInitialSelection;
  int? _dragFocusOffset;
  TextAffinity _dragAffinity = TextAffinity.downstream;
  bool _dragHadSelection = false;
  bool _freeCursorActive = false;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText);
    _textCtrl.addListener(() {
      widget.onSelectionChangeLog?.call(_textCtrl.selection);
    });
    _freeCursorCtrl.attachTarget(this);
  }

  @override
  void dispose() {
    _freeCursorCtrl.detachTarget(this);
    _freeCursorCtrl.dispose();
    _focusNode.dispose();
    _editorScroll.dispose();
    _barScroll.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  EditableTextState? _findEditable(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null) return null;
    EditableTextState? found;
    void visit(Element el) {
      if (found != null) return;
      if (el is StatefulElement && el.state is EditableTextState) {
        found = el.state as EditableTextState;
        return;
      }
      el.visitChildren(visit);
    }

    if (ctx is Element) visit(ctx);
    return found;
  }

  @override
  FreeCursorSessionSnapshot? resolveSnapshot(Color accentColor) {
    if (widget.readOnly || widget.splitPreview || !_focusNode.hasFocus) {
      return null;
    }
    final sel = _textCtrl.selection;
    if (!sel.isValid) return null;
    final editable = _findEditable(_fieldKey);
    final re = editable?.renderEditable;
    final vpBox = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (editable == null || re == null || !re.attached || vpBox == null) {
      return null;
    }
    final focusOffset = sel.extentOffset.clamp(0, _textCtrl.text.length);
    final localRect = re.getLocalRectForCaret(
      TextPosition(offset: focusOffset, affinity: sel.affinity),
    );
    final globalTopLeft = re.localToGlobal(localRect.topLeft);
    final caretHeight =
        localRect.height >= 10 ? localRect.height : re.preferredLineHeight;
    final vpTopLeft = vpBox.localToGlobal(Offset.zero);
    final bounds = FreeCursorBounds(
      left: vpTopLeft.dx,
      top: vpTopLeft.dy,
      right: vpTopLeft.dx + vpBox.size.width,
      bottom: vpTopLeft.dy + vpBox.size.height,
    );
    if (!isCaretVisibleInBounds(
      caretTop: globalTopLeft.dy,
      caretBottom: globalTopLeft.dy + caretHeight,
      bounds: bounds,
    )) {
      return null;
    }
    final clamped = clampFreeCursorPoint(
      point: globalTopLeft,
      bounds: bounds,
      caretHeight: caretHeight,
    );
    _dragEditable = editable;
    _dragRenderEditable = re;
    _dragInitialSelection = sel;
    _dragFocusOffset = focusOffset;
    _dragAffinity = sel.affinity;
    _dragHadSelection = !sel.isCollapsed;

    return FreeCursorSessionSnapshot(
      initialX: clamped.dx,
      initialY: clamped.dy,
      caretHeight: caretHeight,
      bounds: bounds,
      hadSelection: !sel.isCollapsed,
      accentColor: accentColor,
      scrollController: _editorScroll,
    );
  }

  @override
  void beginDrag() {
    final re = _dragRenderEditable;
    if (re != null && re.attached) {
      _savedCursorColor = re.cursorColor;
      re.cursorColor = Colors.transparent;
      re.showCursor.value = false;
    }
    _dragEditable?.hideToolbar();
    if (!_freeCursorActive && mounted) {
      setState(() {
        _freeCursorActive = true;
      });
    }
  }

  @override
  void endDrag({
    Offset? commitGlobalPoint,
    required bool didMove,
    required bool cancelled,
  }) {
    final re = _dragRenderEditable;
    final savedColor = _savedCursorColor;
    final initSel = _dragInitialSelection;
    final initOffset = _dragFocusOffset;
    final initAffinity = _dragAffinity;
    final hadSel = _dragHadSelection;
    _dragEditable = null;
    _dragRenderEditable = null;
    _savedCursorColor = null;
    _dragInitialSelection = null;
    _dragFocusOffset = null;
    _dragHadSelection = false;

    if (re != null && re.attached) {
      re.cursorColor = savedColor;
    }
    if (_freeCursorActive && mounted) {
      setState(() {
        _freeCursorActive = false;
      });
    }
    if (cancelled) {
      if (initSel != null && _textCtrl.selection != initSel) {
        final len = _textCtrl.text.length;
        _textCtrl.selection = TextSelection(
          baseOffset: initSel.baseOffset.clamp(0, len),
          extentOffset: initSel.extentOffset.clamp(0, len),
          affinity: initSel.affinity,
          isDirectional: initSel.isDirectional,
        );
      }
      return;
    }
    if (didMove && commitGlobalPoint != null && re != null && re.attached) {
      final pos = re.getPositionForPoint(commitGlobalPoint);
      _textCtrl.selection = TextSelection.collapsed(
        offset: pos.offset.clamp(0, _textCtrl.text.length),
        affinity: pos.affinity,
      );
    } else if (hadSel && initOffset != null) {
      _textCtrl.selection = TextSelection.collapsed(
        offset: initOffset.clamp(0, _textCtrl.text.length),
        affinity: initAffinity,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: KeyedSubtree(
            key: _viewportKey,
            child: SingleChildScrollView(
              controller: _editorScroll,
              padding: const EdgeInsets.all(16),
              child: TextField(
                key: _fieldKey,
                controller: _textCtrl,
                focusNode: _focusNode,
                readOnly: widget.readOnly,
                showCursor: _freeCursorActive ? false : null,
                cursorColor: _freeCursorActive ? Colors.transparent : null,
                maxLines: null,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),
          ),
        ),
        MobileQuickFormatBar(
          scrollController: _barScroll,
          isZh: true,
          readOnly: widget.readOnly,
          activeFormat: EditorFormat.markdown,
          splitPreview: widget.splitPreview,
          canUndo: true,
          canRedo: true,
          openAnnotationCount: 0,
          phrasebankActive: false,
          freeCursorController: _freeCursorCtrl,
          onFreeCursorNoCursor: widget.onNoCursor,
          onUndo: () {},
          onRedo: () {},
          onInsertSnippet: (_) {},
          onToggleFormat: () {},
          onToggleSplitPreview: () {},
          onOpenAnnotations: () {},
          onTogglePhrasebank: () {},
          onOpenCameraScan: () {},
          onSaveMilestone: () {},
          onHaptic: widget.onHaptic ?? (_) {},
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Free Cursor Pure Math & State', () {
    const bounds = FreeCursorBounds(left: 16, top: 60, right: 360, bottom: 480);

    test('resolveFreeCursorDisabled handles readOnly, preview, office, and review modes', () {
      expect(
        resolveFreeCursorDisabled(
          readOnly: false,
          inReviewMode: false,
          splitPreview: false,
        ),
        isFalse,
      );
      expect(
        resolveFreeCursorDisabled(
          readOnly: true,
          inReviewMode: false,
          splitPreview: false,
        ),
        isTrue,
      );
      expect(
        resolveFreeCursorDisabled(
          readOnly: false,
          inReviewMode: false,
          splitPreview: true,
        ),
        isTrue,
      );
      expect(
        resolveFreeCursorDisabled(
          readOnly: false,
          inReviewMode: false,
          splitPreview: false,
          isOfficePreview: true,
        ),
        isTrue,
      );
      expect(
        resolveFreeCursorDisabled(
          readOnly: false,
          inReviewMode: true,
          splitPreview: true,
        ),
        isFalse,
      );
    });

    test('delta accumulation clamps at bounds and reverses with zero deadzone', () {
      const caretH = 24.0;
      var pos = clampFreeCursorPoint(
        point: const Offset(120, 200),
        bounds: bounds,
        caretHeight: caretH,
      );
      expect(pos, const Offset(120, 200));

      pos = applyFreeCursorDelta(
        current: pos,
        delta: const Offset(15, -20),
        bounds: bounds,
        caretHeight: caretH,
      );
      expect(pos, const Offset(135, 180));

      // Push above top edge -> clamped to 60.0
      pos = applyFreeCursorDelta(
        current: pos,
        delta: const Offset(0, -300),
        bounds: bounds,
        caretHeight: caretH,
      );
      expect(pos.dy, 60.0);

      // Immediate downward delta moves cursor right away (no deadzone)
      pos = applyFreeCursorDelta(
        current: pos,
        delta: const Offset(0, 6),
        bounds: bounds,
        caretHeight: caretH,
      );
      expect(pos.dy, 66.0);

      // Push below bottom edge -> clamped to 480 - 24 = 456
      pos = applyFreeCursorDelta(
        current: pos,
        delta: const Offset(0, 700),
        bounds: bounds,
        caretHeight: caretH,
      );
      expect(pos.dy, 456.0);

      // Immediate upward delta moves cursor right away
      pos = applyFreeCursorDelta(
        current: pos,
        delta: const Offset(0, -5),
        bounds: bounds,
        caretHeight: caretH,
      );
      expect(pos.dy, 451.0);
    });

    test('detectFreeCursorEdgeZone identifies <= 36px top/bottom zones and proximity', () {
      const caretH = 20.0;
      // bounds: top=60, bottom=480 -> maxY=460

      // Neutral middle
      final mid = detectFreeCursorEdgeZone(
        cursorY: 240,
        caretHeight: caretH,
        bounds: bounds,
      );
      expect(mid.direction, 0);
      expect(mid.proximity, 0.0);

      // Outside top zone (60 + 37 = 97)
      expect(
        detectFreeCursorEdgeZone(cursorY: 97, caretHeight: caretH, bounds: bounds)
            .direction,
        0,
      );

      // Inside top zone (60 + 18 = 78 -> proximity 0.5)
      final topMid = detectFreeCursorEdgeZone(
        cursorY: 78,
        caretHeight: caretH,
        bounds: bounds,
      );
      expect(topMid.direction, -1);
      expect(topMid.proximity, closeTo(0.5, 1e-6));

      // Pinned to top edge (60 -> proximity 1.0)
      final topPin = detectFreeCursorEdgeZone(
        cursorY: 60,
        caretHeight: caretH,
        bounds: bounds,
      );
      expect(topPin.direction, -1);
      expect(topPin.proximity, closeTo(1.0, 1e-6));

      // Inside bottom zone (460 - 9 = 451 -> proximity 0.75)
      final botMid = detectFreeCursorEdgeZone(
        cursorY: 451,
        caretHeight: caretH,
        bounds: bounds,
      );
      expect(botMid.direction, 1);
      expect(botMid.proximity, closeTo(0.75, 1e-6));

      // Pinned to bottom edge (460 -> proximity 1.0)
      final botPin = detectFreeCursorEdgeZone(
        cursorY: 460,
        caretHeight: caretH,
        bounds: bounds,
      );
      expect(botPin.direction, 1);
      expect(botPin.proximity, closeTo(1.0, 1e-6));

      // Short viewport avoids overlapping edge zones
      const shortBounds = FreeCursorBounds(left: 0, top: 0, right: 300, bottom: 60);
      expect(
        detectFreeCursorEdgeZone(
          cursorY: 10,
          caretHeight: 20,
          bounds: shortBounds,
        ).direction,
        -1,
      );
      expect(
        detectFreeCursorEdgeZone(
          cursorY: 30,
          caretHeight: 20,
          bounds: shortBounds,
        ).direction,
        1,
      );
    });

    test('smoothFreeCursorHorizontalSpeed filters deadzone, ramps up, and decays smoothly', () {
      const dt = 1.0 / 60.0;

      // Micro-tremors <= deadzone remain 0
      var vx = 0.0;
      for (var i = 0; i < 10; i++) {
        vx = smoothFreeCursorHorizontalSpeed(
          prevSmoothedVx: vx,
          rawAbsVx: kDefaultFreeCursorAutoScrollConfig.vxDeadzone,
          dtSeconds: dt,
        );
      }
      expect(vx, 0.0);

      // Sustained horizontal swipe rises monotonically
      var prev = 0.0;
      for (var i = 0; i < 15; i++) {
        vx = smoothFreeCursorHorizontalSpeed(
          prevSmoothedVx: vx,
          rawAbsVx: 900.0,
          dtSeconds: dt,
        );
        expect(vx, greaterThan(prev));
        prev = vx;
      }
      expect(vx, greaterThan(600.0));

      // Stopping swipe decays smoothly back to 0
      final decayed = smoothFreeCursorHorizontalSpeed(
        prevSmoothedVx: vx,
        rawAbsVx: 0.0,
        dtSeconds: dt,
      );
      expect(decayed, greaterThan(0.0));
      expect(decayed, lessThan(vx));

      var settled = decayed;
      for (var i = 0; i < 90; i++) {
        settled = smoothFreeCursorHorizontalSpeed(
          prevSmoothedVx: settled,
          rawAbsVx: 0.0,
          dtSeconds: dt,
        );
      }
      expect(settled, 0.0);
    });

    test('computeFreeCursorAutoScrollSpeed scales with proximity & |vx| and caps at 1600 px/s', () {
      const caretH = 20.0;
      final shallow = computeFreeCursorAutoScrollSpeed(
        cursorY: 92,
        caretHeight: caretH,
        bounds: bounds,
        smoothedAbsVx: 0,
      );
      final deep = computeFreeCursorAutoScrollSpeed(
        cursorY: 60,
        caretHeight: caretH,
        bounds: bounds,
        smoothedAbsVx: 0,
      );
      expect(deep.direction, -1);
      expect(deep.baseSpeed, greaterThan(shallow.baseSpeed));
      expect(deep.signedSpeed, -deep.speed);

      final boosted = computeFreeCursorAutoScrollSpeed(
        cursorY: 455,
        caretHeight: caretH,
        bounds: bounds,
        smoothedAbsVx: 400,
      );
      expect(boosted.direction, 1);
      expect(boosted.boostSpeed, greaterThan(0));
      expect(boosted.speed, greaterThan(boosted.baseSpeed));

      final extreme = computeFreeCursorAutoScrollSpeed(
        cursorY: 460,
        caretHeight: caretH,
        bounds: bounds,
        smoothedAbsVx: 50000,
      );
      expect(extreme.speed, 1600.0);
    });

    test('computeFreeCursorScrollStep clamps at scroll boundaries', () {
      final step = computeFreeCursorScrollStep(
        currentScrollOffset: 100,
        minScrollOffset: 0,
        maxScrollOffset: 500,
        signedSpeed: 600,
        dtSeconds: 0.05,
      );
      expect(step.nextScrollOffset, closeTo(130.0, 1e-6));
      expect(step.delta, closeTo(30.0, 1e-6));
      expect(step.reachedBoundary, isFalse);

      final hitBottom = computeFreeCursorScrollStep(
        currentScrollOffset: 492,
        minScrollOffset: 0,
        maxScrollOffset: 500,
        signedSpeed: 600,
        dtSeconds: 0.05,
      );
      expect(hitBottom.nextScrollOffset, 500.0);
      expect(hitBottom.delta, closeTo(8.0, 1e-6));
      expect(hitBottom.reachedBoundary, isTrue);

      final atTop = computeFreeCursorScrollStep(
        currentScrollOffset: 0,
        minScrollOffset: 0,
        maxScrollOffset: 500,
        signedSpeed: -400,
        dtSeconds: 0.05,
      );
      expect(atTop.nextScrollOffset, 0.0);
      expect(atTop.delta, 0.0);
      expect(atTop.reachedBoundary, isTrue);
    });
  });

  group('Free Cursor Widget Behavior', () {
    testWidgets('unfocused press triggers light haptic & toast callback without overlay',
        (tester) async {
      final haptics = <HapticPattern>[];
      var noCursorCalls = 0;

      await tester.pumpWidget(
        _wrapWithTheme(
          _TestFreeCursorHarness(
            initialText: 'First line\nSecond line',
            onHaptic: haptics.add,
            onNoCursor: () => noCursorCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify button is positioned immediately after Undo & Redo
      final undoX = tester.getCenter(find.byIcon(LucideIcons.undo2)).dx;
      final redoX = tester.getCenter(find.byIcon(LucideIcons.redo2)).dx;
      final freeX = tester.getCenter(find.byKey(const Key('arc_free_cursor_btn'))).dx;
      expect(redoX, greaterThan(undoX));
      expect(freeX, greaterThan(redoX));

      await tester.tap(find.byKey(const Key('arc_free_cursor_btn')));
      await tester.pump();

      expect(haptics, [HapticPattern.light]);
      expect(noCursorCalls, 1);
      expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
    });

    testWidgets('disabled in readOnly and preview modes', (tester) async {
      var noCursorCalls = 0;

      await tester.pumpWidget(
        _wrapWithTheme(
          _TestFreeCursorHarness(
            initialText: 'Sealed document',
            readOnly: true,
            onNoCursor: () => noCursorCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('arc_free_cursor_btn')));
      await tester.pump();
      expect(noCursorCalls, 0);
      expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);

      await tester.pumpWidget(
        _wrapWithTheme(
          _TestFreeCursorHarness(
            initialText: 'Preview mode document',
            splitPreview: true,
            onNoCursor: () => noCursorCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('arc_free_cursor_btn')));
      await tester.pump();
      expect(noCursorCalls, 0);
      expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
    });

    testWidgets(
      'drag shows overlay at real caret, keeps focus, locks bar scroll, avoids selection spam, and commits on release with selection haptic',
      (tester) async {
        final selectionChanges = <TextSelection>[];
        final haptics = <HapticPattern>[];

        await tester.pumpWidget(
          _wrapWithTheme(
            _TestFreeCursorHarness(
              initialText: 'Alpha beta gamma delta\nSecond line of academic text\nThird line here',
              onHaptic: haptics.add,
              onSelectionChangeLog: selectionChanges.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state =
            tester.state<_TestFreeCursorHarnessState>(find.byType(_TestFreeCursorHarness));

        // Focus editor at offset 5 (inside first line)
        await tester.tap(find.byType(TextField));
        await tester.pump();
        state._textCtrl.selection = const TextSelection.collapsed(offset: 5);
        await tester.pump();
        expect(state._focusNode.hasFocus, isTrue);

        selectionChanges.clear();
        haptics.clear();

        final btnFinder = find.byKey(const Key('arc_free_cursor_btn'));
        final btnCenter = tester.getCenter(btnFinder);

        final gesture = await tester.startGesture(btnCenter);
        await tester.pump();

        // Overlay appears and real caret is hidden
        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsOneWidget);
        expect(state._focusNode.hasFocus, isTrue);
        expect(state._dragRenderEditable?.cursorColor, Colors.transparent);

        final initialOverlayTopLeft =
            tester.getTopLeft(find.byKey(const Key('arc_free_cursor_overlay')));

        // Drag diagonally: right & up/down across multiple move events
        await gesture.moveBy(const Offset(40, 24));
        await tester.pump();
        await gesture.moveBy(const Offset(20, 0));
        await tester.pump();

        // Button stays fixed in place; quickbar did not scroll; TextSelection did not mutate mid-drag
        expect(tester.getCenter(btnFinder), btnCenter);
        expect(state._barScroll.offset, 0.0);
        expect(selectionChanges, isEmpty);
        expect(state._focusNode.hasFocus, isTrue);

        final movedOverlayTopLeft =
            tester.getTopLeft(find.byKey(const Key('arc_free_cursor_overlay')));
        expect(movedOverlayTopLeft.dx, closeTo(initialOverlayTopLeft.dx + 60, 0.5));
        expect(movedOverlayTopLeft.dy, closeTo(initialOverlayTopLeft.dy + 24, 0.5));

        // Release commits new single-point cursor, triggers selection haptic, and removes overlay
        await gesture.up();
        await tester.pump();

        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
        expect(state._focusNode.hasFocus, isTrue);
        expect(state._textCtrl.selection.isCollapsed, isTrue);
        expect(state._textCtrl.selection.baseOffset, greaterThan(5));
        expect(haptics, [HapticPattern.selection]);
      },
    );

    testWidgets('active text selection uses focus end and collapses on release',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          const _TestFreeCursorHarness(
            initialText: 'ArcVault free cursor selection test',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final state =
          tester.state<_TestFreeCursorHarnessState>(find.byType(_TestFreeCursorHarness));

      await tester.tap(find.byType(TextField));
      await tester.pump();
      state._textCtrl.selection = const TextSelection(baseOffset: 2, extentOffset: 12);
      await tester.pump();

      final btnCenter = tester.getCenter(find.byKey(const Key('arc_free_cursor_btn')));
      final gesture = await tester.startGesture(btnCenter);
      await tester.pump();

      expect(find.byKey(const Key('arc_free_cursor_overlay')), findsOneWidget);
      final overlayTopLeft =
          tester.getTopLeft(find.byKey(const Key('arc_free_cursor_overlay')));

      // Verify initial fake caret aligns horizontally with extentOffset (12), not baseOffset (2)
      final editable = state._findEditable(state._fieldKey)!;
      final extentGlobal = editable.renderEditable
          .localToGlobal(
            editable.renderEditable
                .getLocalRectForCaret(const TextPosition(offset: 12))
                .topLeft,
          );
      expect(overlayTopLeft.dx + 1.5, closeTo(extentGlobal.dx, 2.0));

      await gesture.up();
      await tester.pump();

      expect(state._textCtrl.selection.isCollapsed, isTrue);
      expect(state._textCtrl.selection.baseOffset, 12);
    });

    testWidgets(
      'edge auto-scroll accelerates on horizontal swipe, decays on pause, stops at bottom, and commits on release',
      (tester) async {
        final haptics = <HapticPattern>[];
        final longText = List.generate(
          80,
          (i) => 'Line ${i.toString().padLeft(2, '0')} academic paragraph text for scrolling.',
        ).join('\n');

        await tester.pumpWidget(
          _wrapWithTheme(
            _TestFreeCursorHarness(
              initialText: longText,
              onHaptic: haptics.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state =
            tester.state<_TestFreeCursorHarnessState>(find.byType(_TestFreeCursorHarness));
        await tester.tapAt(
          tester.getTopLeft(find.byKey(state._viewportKey)) + const Offset(32, 32),
        );
        await tester.pump();
        state._textCtrl.selection = const TextSelection.collapsed(offset: 10);
        await tester.pump();
        haptics.clear();

        expect(state._editorScroll.position.maxScrollExtent, greaterThan(600));
        expect(state._editorScroll.offset, 0.0);

        final btnCenter = tester.getCenter(find.byKey(const Key('arc_free_cursor_btn')));
        final gesture = await tester.startGesture(btnCenter);
        await tester.pump();

        // Push fake cursor into bottom edge trigger zone
        await gesture.moveBy(const Offset(0, 700));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));

        final beforeBase = state._editorScroll.offset;
        await tester.pump(const Duration(milliseconds: 16));
        final baseStep = state._editorScroll.offset - beforeBase;
        expect(baseStep, greaterThan(0.0));

        // Rapid horizontal swipe while staying pinned to bottom edge accelerates scrolling
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(Offset(i.isEven ? 35 : -35, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final beforeBoosted = state._editorScroll.offset;
        await gesture.moveBy(const Offset(35, 0));
        await tester.pump(const Duration(milliseconds: 16));
        final boostedStep = state._editorScroll.offset - beforeBoosted;
        expect(boostedStep, greaterThan(baseStep * 1.4));
        expect(boostedStep, lessThanOrEqualTo(1600 * 0.05 + 0.5));

        // Stop horizontal swipe: speed decays back down toward base edge speed
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final beforeDecayed = state._editorScroll.offset;
        await tester.pump(const Duration(milliseconds: 16));
        final decayedStep = state._editorScroll.offset - beforeDecayed;
        if (state._editorScroll.offset < state._editorScroll.position.maxScrollExtent) {
          expect(decayedStep, lessThan(boostedStep));
        }

        // Pump until bottom boundary is reached and verify it stops cleanly at maxScrollExtent
        for (var i = 0; i < 200; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (state._editorScroll.offset >= state._editorScroll.position.maxScrollExtent) {
            break;
          }
        }
        expect(
          state._editorScroll.offset,
          closeTo(state._editorScroll.position.maxScrollExtent, 0.5),
        );
        final settledAtBottom = state._editorScroll.offset;
        await tester.pump(const Duration(milliseconds: 32));
        expect(state._editorScroll.offset, settledAtBottom);

        await gesture.up();
        await tester.pump();

        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
        expect(state._textCtrl.selection.isCollapsed, isTrue);
        expect(state._textCtrl.selection.baseOffset, greaterThan(500));
        expect(haptics, [HapticPattern.selection]);
      },
    );

    testWidgets(
      'system pointer cancel stops auto-scroll, removes overlay, restores real selection, and leaves zero residual state',
      (tester) async {
        final haptics = <HapticPattern>[];
        final longText = List.generate(
          60,
          (i) => 'Line ${i.toString().padLeft(2, '0')} cancel fallback verification text.',
        ).join('\n');

        await tester.pumpWidget(
          _wrapWithTheme(
            _TestFreeCursorHarness(
              initialText: longText,
              onHaptic: haptics.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state =
            tester.state<_TestFreeCursorHarnessState>(find.byType(_TestFreeCursorHarness));
        await tester.tapAt(
          tester.getTopLeft(find.byKey(state._viewportKey)) + const Offset(32, 32),
        );
        await tester.pump();
        const originalSel = TextSelection(baseOffset: 3, extentOffset: 18);
        state._textCtrl.selection = originalSel;
        await tester.pump();
        haptics.clear();

        final btnCenter = tester.getCenter(find.byKey(const Key('arc_free_cursor_btn')));
        final gesture = await tester.startGesture(btnCenter);
        await tester.pump();

        // Enter bottom edge zone so Ticker auto-scroll starts
        await gesture.moveBy(const Offset(12, 700));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));
        expect(state._editorScroll.offset, greaterThan(0.0));

        // Cancel gesture mid-scroll
        await gesture.cancel();
        await tester.pump();

        final scrollAtCancel = state._editorScroll.offset;
        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
        expect(state._freeCursorCtrl.isActive.value, isFalse);
        expect(state._textCtrl.selection, originalSel);
        expect(haptics, isEmpty);

        // Further frames must not scroll (Ticker stopped cleanly)
        await tester.pump(const Duration(milliseconds: 100));
        expect(state._editorScroll.offset, scrollAtCancel);

        // Subsequent drag still works with no stuck pointer or residual state
        final gesture2 = await tester.startGesture(btnCenter);
        await tester.pump();
        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsOneWidget);
        await gesture2.moveBy(const Offset(20, -40));
        await tester.pump();
        await gesture2.up();
        await tester.pump();
        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
        expect(haptics, [HapticPattern.selection]);
      },
    );

    test('normalizes customizable maxScrollSpeed and resolves split-review paragraph drops', () {
      expect(normalizeFreeCursorMaxScrollSpeed(null), 1600.0);
      expect(normalizeFreeCursorMaxScrollSpeed(double.nan), 1600.0);
      expect(normalizeFreeCursorMaxScrollSpeed(100.0), 400.0);
      expect(normalizeFreeCursorMaxScrollSpeed(9000.0), 4000.0);
      expect(normalizeFreeCursorMaxScrollSpeed(2450.6), 2451.0);

      final ctrl = FreeCursorController();
      expect(ctrl.scrollConfig.maxScrollSpeed, 1600.0);
      ctrl.updateScrollConfig(const FreeCursorAutoScrollConfig(maxScrollSpeed: 3200.0));
      expect(ctrl.scrollConfig.maxScrollSpeed, 3200.0);

      final customFast = computeFreeCursorAutoScrollSpeed(
        cursorY: 460,
        caretHeight: 20,
        bounds: const FreeCursorBounds(left: 20, top: 60, right: 320, bottom: 480),
        smoothedAbsVx: 50000,
        config: ctrl.scrollConfig,
      );
      expect(customFast.speed, 3200.0);

      const paragraphs = [
        FreeCursorParagraphRect(paraStart: 0, top: 100, bottom: 180),
        FreeCursorParagraphRect(paraStart: 42, top: 210, bottom: 300),
        FreeCursorParagraphRect(paraStart: 95, top: 340, bottom: 420),
      ];
      expect(resolveFreeCursorParagraphStart(const [], 200), isNull);
      expect(resolveFreeCursorParagraphStart(paragraphs, 140), 0);
      expect(resolveFreeCursorParagraphStart(paragraphs, 250), 42);
      expect(resolveFreeCursorParagraphStart(paragraphs, 190), 0);
      expect(resolveFreeCursorParagraphStart(paragraphs, 200), 42);
      expect(resolveFreeCursorParagraphStart(paragraphs, 40), 0);
      expect(resolveFreeCursorParagraphStart(paragraphs, 500), 95);
    });

    testWidgets(
      'real caret remains hidden across cursor blink intervals while free cursor is active',
      (tester) async {
        await tester.pumpWidget(
          _wrapWithTheme(
            const _TestFreeCursorHarness(
              initialText: 'Alpha beta gamma delta\nSecond line of text',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state = tester.state<_TestFreeCursorHarnessState>(
          find.byType(_TestFreeCursorHarness),
        );

        await tester.tap(find.byType(TextField));
        await tester.pump();
        state._textCtrl.selection = const TextSelection.collapsed(offset: 5);
        await tester.pump();

        final editableState = state._findEditable(state._fieldKey);
        expect(editableState, isNotNull);
        final renderEditable = editableState!.renderEditable;
        expect(renderEditable.showCursor.value, isTrue);

        final btnCenter =
            tester.getCenter(find.byKey(const Key('arc_free_cursor_btn')));
        final gesture = await tester.startGesture(btnCenter);
        await tester.pump();

        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsOneWidget);
        expect(renderEditable.showCursor.value, isFalse);
        expect(renderEditable.cursorColor?.a ?? 0.0, 0.0);

        // Advance past multiple 500ms cursor blink intervals; real caret must stay hidden.
        await tester.pump(const Duration(milliseconds: 600));
        expect(renderEditable.showCursor.value, isFalse);
        expect(renderEditable.cursorColor?.a ?? 0.0, 0.0);

        await tester.pump(const Duration(milliseconds: 600));
        expect(renderEditable.showCursor.value, isFalse);
        expect(renderEditable.cursorColor?.a ?? 0.0, 0.0);

        await gesture.up();
        await tester.pump();

        expect(find.byKey(const Key('arc_free_cursor_overlay')), findsNothing);
        expect(renderEditable.showCursor.value, isTrue);
        expect((renderEditable.cursorColor?.a ?? 0.0) > 0.0, isTrue);
      },
    );
  });
}
