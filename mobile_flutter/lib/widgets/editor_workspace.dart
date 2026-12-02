import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/ai_inline_revision.dart';
import '../core/academic_engines.dart';
import '../core/arc_typography.dart';
import '../core/command_history.dart';
import '../core/device_layout.dart';
import '../core/document_layout_engine.dart';
import '../core/free_cursor.dart';
import '../core/quick_format.dart';
import '../core/review_stickers.dart';
import '../core/selection_scope.dart';
import '../core/tutorial_flow.dart';
import '../i18n/dictionaries.dart';
import '../models/archive_models.dart';
import '../state/app_controller.dart';
import '../theme/arc_theme.dart';
import 'ai_inline_revision_card.dart';
import 'mobile_quick_format_bar.dart';
import 'review_split_workspace.dart';
import 'sticker_picker_tabs.dart';
import 'sticker_text_style_controls.dart';
import 'sticker_visual.dart';
import 'touch_scroll_scrubber.dart';

class AnnotationHighlightTextController extends TextEditingController {
  AnnotationHighlightTextController({
    super.text,
    required List<AnnotationItem> annotations,
    required this.selectedAnnotationId,
    required this.commentColor,
    required this.revisionColor,
    required this.accentColor,
    this.anchorOffset = 0,
    this.includeAllStatuses = false,
  }) : _annotations = annotations;

  List<AnnotationItem> _annotations;
  List<AnnotationItem>? _cachedOpenSorted;
  String? selectedAnnotationId;
  Color commentColor;
  Color revisionColor;
  Color accentColor;
  int anchorOffset;
  bool includeAllStatuses;

  List<AnnotationItem> get annotations => _annotations;
  set annotations(List<AnnotationItem> next) {
    if (identical(_annotations, next)) return;
    _annotations = next;
    _cachedOpenSorted = null;
  }

  List<AnnotationItem> _getSortedOpenAnnotations() {
    final cached = _cachedOpenSorted;
    if (cached != null) return cached;
    final list = _annotations
        .where((a) =>
            (includeAllStatuses || a.status == AnnotationStatus.open) &&
            a.anchorEnd > a.anchorStart)
        .toList()
      ..sort((a, b) => a.anchorStart.compareTo(b.anchorStart));
    _cachedOpenSorted = list;
    return list;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final full = text;
    if (full.isEmpty) {
      return super.buildTextSpan(
          context: context, style: style, withComposing: withComposing);
    }

    final openAnns =
        _annotations.isEmpty ? const <AnnotationItem>[] : _getSortedOpenAnnotations();
    final structAnchors = DocumentLayoutEngine.scanDocumentStructureAnchors(full);
    if (openAnns.isEmpty && structAnchors.isEmpty) {
      return TextSpan(style: style, text: full);
    }

    final highlights = <({int start, int end, TextStyle style})>[];
    for (final ann in openAnns) {
      final rawStart = ann.anchorStart - anchorOffset;
      final rawEnd = ann.anchorEnd - anchorOffset;
      if (rawEnd <= 0 || rawStart >= full.length) continue;
      final start = rawStart.clamp(0, full.length);
      final end = rawEnd.clamp(start, full.length);
      if (end <= start) continue;
      final isSelected = ann.id == selectedAnnotationId;
      final baseColor =
          ann.type == AnnotationType.comment ? commentColor : revisionColor;
      highlights.add((
        start: start,
        end: end,
        style: TextStyle(
          backgroundColor: baseColor.withValues(alpha: isSelected ? 0.34 : 0.17),
          decoration: TextDecoration.underline,
          decorationColor: baseColor,
          decorationThickness: isSelected ? 2.2 : 1.3,
        ),
      ));
    }

    for (final a in structAnchors) {
      final start = a.fromOffset.clamp(0, full.length);
      final end = a.toOffset.clamp(start, full.length);
      if (end <= start) continue;
      final Color chipColor = a.kind == 'section-break'
          ? const Color(0xFF7C3AED)
          : a.kind == 'toc'
              ? const Color(0xFF0D9488)
              : commentColor;
      highlights.add((
        start: start,
        end: end,
        style: TextStyle(
          backgroundColor: chipColor.withValues(alpha: 0.16),
          color: chipColor,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
        ),
      ));
    }

    if (highlights.isEmpty) {
      return TextSpan(style: style, text: full);
    }
    highlights.sort((a, b) => a.start.compareTo(b.start));

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final h in highlights) {
      if (h.start < cursor) continue;
      if (h.start > cursor) {
        spans.add(TextSpan(text: full.substring(cursor, h.start)));
      }
      spans.add(TextSpan(
        text: full.substring(h.start, h.end),
        style: h.style,
      ));
      cursor = h.end;
    }
    if (cursor < full.length) {
      spans.add(TextSpan(text: full.substring(cursor)));
    }
    return TextSpan(style: style, children: spans);
  }
}

class _ParaEditSession {
  _ParaEditSession({
    required this.paraStart,
    required this.annId,
    required this.originalFullText,
    required this.originalParaText,
    required this.latestParaText,
    this.dirty = false,
  });

  final int paraStart;
  final String annId;
  final String originalFullText;
  final String originalParaText;
  String latestParaText;
  bool dirty;
}

enum _ParaConfirmStep { confirm, pickSticker }

class _PendingParaConfirm {
  const _PendingParaConfirm({
    required this.paraStart,
    required this.annId,
    required this.originalFullText,
    required this.originalParaText,
    required this.latestParaText,
    this.step = _ParaConfirmStep.confirm,
    this.revertConfirm = false,
    required this.pickedStickerId,
    required this.pickerTab,
    required this.textOverlay,
    this.showTextCustomizer = true,
    this.userTouchedColor = false,
    this.nextAnnId,
    this.exitReviewAfter = false,
  });

  final int paraStart;
  final String annId;
  final String originalFullText;
  final String originalParaText;
  final String latestParaText;
  final _ParaConfirmStep step;
  final bool revertConfirm;
  final String pickedStickerId;
  final StickerCategory pickerTab;
  final StickerTextStyle textOverlay;
  final bool showTextCustomizer;
  final bool userTouchedColor;
  final String? nextAnnId;
  final bool exitReviewAfter;

  _PendingParaConfirm copyWith({
    _ParaConfirmStep? step,
    bool? revertConfirm,
    String? pickedStickerId,
    StickerCategory? pickerTab,
    StickerTextStyle? textOverlay,
    bool? showTextCustomizer,
    bool? userTouchedColor,
  }) {
    return _PendingParaConfirm(
      paraStart: paraStart,
      annId: annId,
      originalFullText: originalFullText,
      originalParaText: originalParaText,
      latestParaText: latestParaText,
      step: step ?? this.step,
      revertConfirm: revertConfirm ?? this.revertConfirm,
      pickedStickerId: pickedStickerId ?? this.pickedStickerId,
      pickerTab: pickerTab ?? this.pickerTab,
      textOverlay: textOverlay ?? this.textOverlay,
      showTextCustomizer: showTextCustomizer ?? this.showTextCustomizer,
      userTouchedColor: userTouchedColor ?? this.userTouchedColor,
      nextAnnId: nextAnnId,
      exitReviewAfter: exitReviewAfter,
    );
  }
}

class EditorWorkspace extends StatefulWidget {
  const EditorWorkspace({
    super.key,
    required this.controller,
    required this.isCompact,
    this.reviewMode = false,
    this.keyboardOpen,
    this.onSetReviewMode,
    this.onRegisterReviewBackHandler,
    this.onRegisterExitReviewGuard,
    this.onSaveMilestone,
    this.onOpenCameraScan,
    this.quickFormatScrollController,
    this.freeCursorController,
    required this.onOpenCoverSplit,
    required this.onOpenSkillsSettings,
    required this.onTogglePhrasebank,
    required this.onTapHighlightedAnnotation,
    this.onOpenDocumentLayout,
  });

  final AppController controller;
  final bool isCompact;
  final bool reviewMode;
  final bool? keyboardOpen;
  final ValueChanged<bool>? onSetReviewMode;
  final ValueChanged<bool Function()?>? onRegisterReviewBackHandler;
  final ValueChanged<bool Function()?>? onRegisterExitReviewGuard;
  final VoidCallback? onSaveMilestone;
  final VoidCallback? onOpenCameraScan;
  final ScrollController? quickFormatScrollController;
  final FreeCursorController? freeCursorController;
  final VoidCallback onOpenCoverSplit;
  final VoidCallback onOpenSkillsSettings;
  final VoidCallback onTogglePhrasebank;
  final void Function(String annId) onTapHighlightedAnnotation;
  final void Function({String? tab, String? sectionId, String? tocId})?
      onOpenDocumentLayout;

  @override
  State<EditorWorkspace> createState() => _EditorWorkspaceState();
}

class _EditorWorkspaceState extends State<EditorWorkspace>
    implements FreeCursorTarget {
  late AnnotationHighlightTextController _textController;
  late AnnotationHighlightTextController _paraEditCtrl;
  final ScrollController _editorScroll = ScrollController();
  final ScrollController _previewScroll = ScrollController();
  final ScrollController _reviewParaScroll = ScrollController();
  final FocusNode _editorFocusNode = FocusNode();
  final FocusNode _paraFocusNode = FocusNode();
  final GlobalKey _editorTextFieldKey = GlobalKey();
  final GlobalKey _editorViewportKey = GlobalKey();
  final GlobalKey _paraTextFieldKey = GlobalKey();
  final GlobalKey _reviewViewportKey = GlobalKey();

  EditableTextState? _dragEditableState;
  RenderEditable? _dragRenderEditable;
  Color? _savedCursorColor;
  TextEditingController? _dragTextController;
  TextSelection? _dragInitialSelection;
  int? _dragInitialFocusOffset;
  TextAffinity _dragInitialAffinity = TextAffinity.downstream;
  bool _dragHadSelection = false;
  bool _freeCursorActive = false;
  bool _disposed = false;

  String? _lastDocId;
  EditorFormat? _lastFmt;
  int _lastLocateNonce = 0;

  // Shared sticker library & per-doc archive stickers
  List<ReviewStickerDef> _customStickers = [];
  List<ReviewArchiveStickerItem> _archiveStickers = [];
  List<ReviewStickerDef> get _allStickers => [
        ...kJournalStripStickers,
        ...kDefaultBasicStickers,
        ..._customStickers,
      ];

  // Review mode split & interaction state
  double _splitRatio = 0.5;
  String _keyboardFocusZone = 'original';
  bool _prevKeyboardOpen = false;
  bool Function()? _boardBackHandler;
  ({Offset globalPos, String? annotationId})? _longPressMenu;
  final Map<int, GlobalKey> _paraKeys = {};
  final Map<int, GlobalKey> _paraRichKeys = {};
  int? _pendingDoubleTapOffset;
  final List<TapGestureRecognizer> _spanRecognizers = [];

  int? _editingParaStart;
  _ParaEditSession? _paraSession;
  _PendingParaConfirm? _pendingParaConfirm;
  bool _suppressBlurConfirm = false;

  static bool _hasPlayedFirstInlineDemo = false;
  ({
    String id,
    String phase,
    InlineRevisionStage stage,
    int targetFrom,
    int targetTo,
    int containerFrom,
    int containerTo,
    bool isSubParagraphSelection,
    String originalContainerText,
    String userInstruction,
    bool shouldAutoDemo,
    AiInlineRevisionResult? result,
  })? _aiInlineSession;
  ({int from, int to})? _selectionCapsuleRange;
  ({int from, int to})? _selectionAnchorRange;
  bool _capsulePromptExpanded = false;
  final TextEditingController _capsuleInstructionCtrl = TextEditingController();
  Timer? _selectionDebounceTimer;
  String _lastSelSig = '';
  int _inlineRunNonce = 0;

  @override
  void initState() {
    super.initState();
    final t = ArcThemeTokens.fromSettings(widget.controller.settings);
    final doc = widget.controller.activeDoc;
    _textController = AnnotationHighlightTextController(
      text: doc?.activeText ?? '',
      annotations: doc?.annotations ?? const [],
      selectedAnnotationId: widget.controller.selectedAnnotationId,
      commentColor: t.commentColor,
      revisionColor: t.revisionColor,
      accentColor: t.accent,
    );
    _paraEditCtrl = AnnotationHighlightTextController(
      text: '',
      annotations: doc?.annotations ?? const [],
      selectedAnnotationId: widget.controller.selectedAnnotationId,
      commentColor: t.commentColor,
      revisionColor: t.revisionColor,
      accentColor: t.accent,
      includeAllStatuses: true,
    );
    _lastDocId = doc?.id;
    _lastFmt = doc?.activeFormat;
    _lastLocateNonce = widget.controller.locateNonce;
    _paraFocusNode.addListener(_onParaFocusChanged);
    _textController.addListener(_onEditorSelectionChanged);
    _paraEditCtrl.addListener(_onParaSelectionChanged);

    _loadCustomStickers();
    if (doc != null) {
      _loadArchiveStickers(doc.id);
    }
    widget.onRegisterReviewBackHandler?.call(_handleReviewBack);
    widget.onRegisterExitReviewGuard?.call(() => _triggerDirtyParaConfirm(true));
    widget.freeCursorController?.attachTarget(this);
    widget.controller.registerQuickFormatHandler(_handleQuickFormat);
  }

  @override
  void didUpdateWidget(covariant EditorWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    final doc = widget.controller.activeDoc;
    if (oldWidget.freeCursorController != widget.freeCursorController) {
      oldWidget.freeCursorController?.detachTarget(this);
      widget.freeCursorController?.attachTarget(this);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.unregisterQuickFormatHandler(_handleQuickFormat);
      widget.controller.registerQuickFormatHandler(_handleQuickFormat);
    }
    if ((doc != null &&
            (doc.id != _lastDocId || doc.activeFormat != _lastFmt)) ||
        oldWidget.reviewMode != widget.reviewMode) {
      widget.freeCursorController?.cancelDrag();
    }
    if (doc != null && doc.id != _lastDocId) {
      _aiInlineSession = null;
      _selectionCapsuleRange = null;
      _selectionAnchorRange = null;
      _capsulePromptExpanded = false;
      _capsuleInstructionCtrl.clear();
    }
    final t = ArcThemeTokens.fromSettings(widget.controller.settings);
    _textController.commentColor = t.commentColor;
    _textController.revisionColor = t.revisionColor;
    _textController.accentColor = t.accent;
    _textController.annotations = doc?.annotations ?? const [];
    _textController.selectedAnnotationId = widget.controller.selectedAnnotationId;

    _paraEditCtrl.commentColor = t.commentColor;
    _paraEditCtrl.revisionColor = t.revisionColor;
    _paraEditCtrl.accentColor = t.accent;
    _paraEditCtrl.annotations = doc?.annotations ?? const [];
    _paraEditCtrl.selectedAnnotationId = widget.controller.selectedAnnotationId;

    if (doc != null && doc.id != _lastDocId) {
      _editingParaStart = null;
      _paraSession = null;
      _pendingParaConfirm = null;
      _longPressMenu = null;
      _paraKeys.clear();
      _paraRichKeys.clear();
      _loadArchiveStickers(doc.id);
    }

    if (doc != null &&
        (doc.id != _lastDocId ||
            doc.activeFormat != _lastFmt ||
            _textController.text != doc.activeText)) {
      _lastDocId = doc.id;
      _lastFmt = doc.activeFormat;
      final prevSel = _textController.selection;
      _textController.value = TextEditingValue(
        text: doc.activeText,
        selection: prevSel.isValid && prevSel.end <= doc.activeText.length
            ? prevSel
            : TextSelection.collapsed(offset: doc.activeText.length),
      );
    }

    if (doc != null &&
        widget.controller.locateNonce != _lastLocateNonce &&
        widget.controller.locateOffset != null) {
      _lastLocateNonce = widget.controller.locateNonce;
      _jumpToOffset(doc.activeText, widget.controller.locateOffset!);
    }

    if (oldWidget.onRegisterReviewBackHandler != widget.onRegisterReviewBackHandler) {
      widget.onRegisterReviewBackHandler?.call(_handleReviewBack);
    }
    if (oldWidget.onRegisterExitReviewGuard != widget.onRegisterExitReviewGuard) {
      widget.onRegisterExitReviewGuard?.call(() => _triggerDirtyParaConfirm(true));
    }
  }

  void _handleQuickFormat(
    QuickFormatCommandId commandId,
    QuickFormatOptions options,
  ) {
    final doc = widget.controller.activeDoc;
    if (doc == null || doc.isSealed) return;
    final inParaReview = widget.reviewMode && _editingParaStart != null;
    if (widget.reviewMode && !inParaReview) return;
    final ctrl = inParaReview ? _paraEditCtrl : _textController;
    final sel = ctrl.selection;
    final len = ctrl.text.length;
    final start = sel.isValid ? sel.start.clamp(0, len) : len;
    final end = sel.isValid ? sel.end.clamp(start, len) : len;
    final res = applyQuickFormatEdit(
      ctrl.text,
      start,
      end,
      commandId,
      doc.activeFormat,
      options: options,
    );
    ctrl.value = TextEditingValue(
      text: res.text,
      selection: TextSelection(
        baseOffset: res.selectionStart,
        extentOffset: res.selectionEnd,
      ),
    );
    if (!inParaReview) {
      widget.controller.updateActiveDocumentText(
        res.text,
        historyLabel: '快捷格式',
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    widget.controller.unregisterQuickFormatHandler(_handleQuickFormat);
    widget.freeCursorController?.detachTarget(this);
    widget.onRegisterReviewBackHandler?.call(null);
    widget.onRegisterExitReviewGuard?.call(null);
    _editorFocusNode.dispose();
    _paraFocusNode.removeListener(_onParaFocusChanged);
    _textController.removeListener(_onEditorSelectionChanged);
    _paraEditCtrl.removeListener(_onParaSelectionChanged);
    _selectionDebounceTimer?.cancel();
    _capsuleInstructionCtrl.dispose();
    _paraFocusNode.dispose();
    _paraEditCtrl.dispose();
    _textController.dispose();
    _editorScroll.dispose();
    _previewScroll.dispose();
    _reviewParaScroll.dispose();
    _disposeSpanRecognizers();
    super.dispose();
  }

  EditableTextState? _findEditableTextState(GlobalKey key) {
    final rootCtx = key.currentContext;
    if (rootCtx == null) return null;
    EditableTextState? found;
    void visit(Element el) {
      if (found != null) return;
      if (el is StatefulElement && el.state is EditableTextState) {
        found = el.state as EditableTextState;
        return;
      }
      el.visitChildren(visit);
    }

    if (rootCtx is Element) {
      visit(rootCtx);
    }
    return found;
  }

  void _scheduleSelectionCapsule(int from, int to) {
    final doc = widget.controller.activeDoc;
    final s = widget.controller.settings;
    if (!s.aiInlineRevisionEnabled || doc == null || doc.isSealed || _aiInlineSession != null) {
      return;
    }
    final safeFrom = from.clamp(0, doc.activeText.length);
    final safeTo = to.clamp(safeFrom, doc.activeText.length);
    if (safeTo <= safeFrom) {
      if (_selectionCapsuleRange != null && mounted) {
        setState(() {
          _selectionCapsuleRange = null;
          _selectionAnchorRange = null;
          _capsulePromptExpanded = false;
        });
      }
      _lastSelSig = '';
      return;
    }
    final sig = '$safeFrom:$safeTo';
    if (sig == _lastSelSig) return;
    _selectionDebounceTimer?.cancel();
    _selectionDebounceTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || _disposed || _aiInlineSession != null) return;
      final txt = doc.activeText.substring(safeFrom, safeTo);
      if (txt.trim().isEmpty) return;
      _lastSelSig = sig;
      setState(() {
        _selectionCapsuleRange = (from: safeFrom, to: safeTo);
        _selectionAnchorRange ??= (from: safeFrom, to: safeTo);
      });
    });
  }

  void _onEditorSelectionChanged() {
    if (widget.reviewMode) return;
    final sel = _textController.selection;
    if (!sel.isValid || sel.isCollapsed) {
      _scheduleSelectionCapsule(0, 0);
      return;
    }
    _scheduleSelectionCapsule(sel.start, sel.end);
  }

  void _onParaSelectionChanged() {
    if (!widget.reviewMode || _editingParaStart == null) return;
    final sel = _paraEditCtrl.selection;
    if (!sel.isValid || sel.isCollapsed) {
      _scheduleSelectionCapsule(0, 0);
      return;
    }
    final base = _editingParaStart!;
    _scheduleSelectionCapsule(base + sel.start, base + sel.end);
  }

  void _cycleSelectionScope(ArchiveDocument doc) {
    final cur = _selectionCapsuleRange;
    if (cur == null) return;
    final anchor = _selectionAnchorRange ?? cur;
    final state = inspectSelectionCycle(
      doc.activeText,
      TextSpanRange(from: anchor.from, to: anchor.to),
      TextSpanRange(from: cur.from, to: cur.to),
      format: doc.activeFormat,
    );
    widget.controller.triggerHaptic(HapticPattern.selection);
    final nextFrom = state.nextRange.from;
    final nextTo = state.nextRange.to;
    _lastSelSig = '$nextFrom:$nextTo';

    if (!widget.reviewMode) {
      _textController.selection = TextSelection(baseOffset: nextFrom, extentOffset: nextTo);
    } else if (_editingParaStart != null) {
      final base = _editingParaStart!;
      if (nextFrom >= base && nextTo <= base + _paraEditCtrl.text.length) {
        _paraEditCtrl.selection = TextSelection(
          baseOffset: nextFrom - base,
          extentOffset: nextTo - base,
        );
      }
    }
    setState(() {
      _selectionCapsuleRange = (from: nextFrom, to: nextTo);
    });
  }

  Future<void> _startAiInlineGeneration({
    required ArchiveDocument doc,
    required AppSettingsModel s,
    required int targetFrom,
    required int targetTo,
    required String userInstruction,
    bool isRegenerate = false,
  }) async {
    if (doc.isSealed) return;
    final policy = widget.controller.effectiveAiPolicy;
    if (policy == AiPrivacyPolicy.disabled && s.aiProvider != 'offline-smart') {
      widget.controller.showToast(
        s.locale.isZh
            ? '当前文档已禁用 AI 访问，请切换安全策略后重试。'
            : 'AI access is disabled for this document.',
      );
      return;
    }

    final runNonce = ++_inlineRunNonce;
    final fullText = doc.activeText;
    final container = resolveContainerBlockRange(
      fullText,
      targetFrom,
      targetTo,
      format: doc.activeFormat,
    );
    final originalContainerText =
        fullText.substring(container.containerFrom, container.containerTo);
    final shouldAutoDemo = !isRegenerate && !_hasPlayedFirstInlineDemo;

    setState(() {
      _selectionCapsuleRange = null;
      _selectionAnchorRange = null;
      _capsulePromptExpanded = false;
      _editingParaStart = null;
      _aiInlineSession = (
        id: 'ai_rev_${runNonce}_${DateTime.now().millisecondsSinceEpoch}',
        phase: 'generating',
        stage: InlineRevisionStage.skills,
        targetFrom: targetFrom,
        targetTo: targetTo,
        containerFrom: container.containerFrom,
        containerTo: container.containerTo,
        isSubParagraphSelection: container.isSubParagraphSelection,
        originalContainerText: originalContainerText,
        userInstruction: userInstruction,
        shouldAutoDemo: shouldAutoDemo,
        result: null,
      );
    });

    try {
      final res = await runAiInlineRevisionPipeline(
        fullText: fullText,
        targetFrom: targetFrom,
        targetTo: targetTo,
        containerFrom: container.containerFrom,
        containerTo: container.containerTo,
        isSubParagraphSelection: container.isSubParagraphSelection,
        format: doc.activeFormat,
        settings: s,
        policy: policy,
        annotations: doc.annotations,
        citationsSidecar: doc.citationsSidecar,
        userInstruction: userInstruction,
        onStageChange: (stage) {
          if (!mounted || _inlineRunNonce != runNonce || _aiInlineSession == null) return;
          final cur = _aiInlineSession!;
          setState(() {
            _aiInlineSession = (
              id: cur.id,
              phase: cur.phase,
              stage: stage,
              targetFrom: cur.targetFrom,
              targetTo: cur.targetTo,
              containerFrom: cur.containerFrom,
              containerTo: cur.containerTo,
              isSubParagraphSelection: cur.isSubParagraphSelection,
              originalContainerText: cur.originalContainerText,
              userInstruction: cur.userInstruction,
              shouldAutoDemo: cur.shouldAutoDemo,
              result: cur.result,
            );
          });
        },
      );
      if (!mounted || _inlineRunNonce != runNonce || _aiInlineSession == null) return;
      if (res.phrasebankFallback) {
        widget.controller.showToast(
          s.locale.isZh
              ? '当前语境未匹配到合适的学术句库句式，AI 已自由发挥生成。'
              : 'No suitable Phrasebank frame matched; composed freely.',
        );
      }
      final cur = _aiInlineSession!;
      setState(() {
        _aiInlineSession = (
          id: cur.id,
          phase: 'ready',
          stage: InlineRevisionStage.coherence,
          targetFrom: cur.targetFrom,
          targetTo: cur.targetTo,
          containerFrom: cur.containerFrom,
          containerTo: cur.containerTo,
          isSubParagraphSelection: cur.isSubParagraphSelection,
          originalContainerText: cur.originalContainerText,
          userInstruction: cur.userInstruction,
          shouldAutoDemo: cur.shouldAutoDemo,
          result: res,
        );
      });
    } catch (e) {
      if (!mounted || _inlineRunNonce != runNonce) return;
      setState(() => _aiInlineSession = null);
      widget.controller.showToast(
        s.locale.isZh ? 'AI 修改生成失败：$e' : 'AI revision failed: $e',
      );
    }
  }

  Widget _buildActiveInlineCard(
    ArchiveDocument doc,
    AppSettingsModel s,
    ArcThemeTokens t,
  ) {
    final sess = _aiInlineSession!;
    return AiInlineRevisionCard(
      key: ValueKey(sess.id),
      theme: s.theme,
      monet: s.monet,
      typography: s.typography,
      isZh: s.locale.isZh,
      phase: sess.phase,
      stage: sess.stage,
      originalContainerText: sess.originalContainerText,
      result: sess.result,
      shouldAutoDemo: sess.shouldAutoDemo,
      onAutoDemoFinished: () {
        _hasPlayedFirstInlineDemo = true;
      },
      onConfirmReplace: () {
        final res = sess.result;
        if (res == null) return;
        if (sess.shouldAutoDemo) _hasPlayedFirstInlineDemo = true;
        widget.controller.commitAiInlineRevision(
          targetFrom: sess.targetFrom,
          targetTo: sess.targetTo,
          replacementText: res.revisedTargetText,
          matchedAnnotationIds: res.matchedAnnotationIds,
        );
        setState(() => _aiInlineSession = null);
      },
      onRegenerate: () {
        _hasPlayedFirstInlineDemo = true;
        _startAiInlineGeneration(
          doc: doc,
          s: s,
          targetFrom: sess.targetFrom,
          targetTo: sess.targetTo,
          userInstruction: sess.userInstruction,
          isRegenerate: true,
        );
      },
      onDiscard: () {
        _inlineRunNonce++;
        setState(() => _aiInlineSession = null);
      },
      onHaptic: widget.controller.triggerHaptic,
    );
  }

  Widget _buildSelectionAiCapsule(
    ArchiveDocument doc,
    AppSettingsModel s,
    ArcThemeTokens t,
  ) {
    final cur = _selectionCapsuleRange!;
    final anchor = _selectionAnchorRange ?? cur;
    final state = inspectSelectionCycle(
      doc.activeText,
      TextSpanRange(from: anchor.from, to: anchor.to),
      TextSpanRange(from: cur.from, to: cur.to),
      format: doc.activeFormat,
    );
    final cycleLabel = cycleActionLabel(state.nextAction, isZh: s.locale.isZh);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, left: 12, right: 12),
        child: ArcSurface(
          borderRadius: _capsulePromptExpanded ? 18 : 999,
          borderColor: t.borderStrong,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _cycleSelectionScope(doc),
                    icon: const Icon(LucideIcons.maximize2, size: 12),
                    label: Text(cycleLabel, style: const TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: const StadiumBorder(),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () {
                      widget.controller.triggerHaptic(HapticPattern.medium);
                      if (!_capsulePromptExpanded) {
                        setState(() => _capsulePromptExpanded = true);
                        return;
                      }
                      _startAiInlineGeneration(
                        doc: doc,
                        s: s,
                        targetFrom: cur.from,
                        targetTo: cur.to,
                        userInstruction: _capsuleInstructionCtrl.text,
                      );
                    },
                    icon: const Icon(LucideIcons.sparkles, size: 12),
                    label: Text(
                      _capsulePromptExpanded
                          ? (s.locale.isZh ? '开始生成' : 'Generate')
                          : (s.locale.isZh ? '确定' : 'Confirm'),
                      style: const TextStyle(fontSize: 12),
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: const StadiumBorder(),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    onPressed: () => setState(() {
                      _selectionCapsuleRange = null;
                      _selectionAnchorRange = null;
                      _capsulePromptExpanded = false;
                    }),
                    icon: const Icon(LucideIcons.x),
                  ),
                ],
              ),
              if (_capsulePromptExpanded) ...[
                const SizedBox(height: 6),
                Container(
                  width: 300,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 2),
                  decoration: BoxDecoration(
                    color: t.bgSubtle.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: t.borderSubtle.withValues(alpha: 0.85),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.sparkles, size: 12, color: t.accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: TextField(
                          controller: _capsuleInstructionCtrl,
                          autofocus: true,
                          style: TextStyle(fontSize: 12, color: t.textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: s.locale.isZh
                                ? '可选：补充微调要求（如“更凝练”），回车生成'
                                : 'Optional tweak prompt, press Enter',
                            hintStyle: TextStyle(fontSize: 11.5, color: t.textMuted),
                            contentPadding: const EdgeInsets.symmetric(vertical: 6),
                          ),
                          onSubmitted: (val) {
                            widget.controller.triggerHaptic(HapticPattern.medium);
                            _startAiInlineGeneration(
                              doc: doc,
                              s: s,
                              targetFrom: cur.from,
                              targetTo: cur.to,
                              userInstruction: val,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  FreeCursorSessionSnapshot? resolveSnapshot(Color accentColor) {
    final doc = widget.controller.activeDoc;
    if (doc == null || doc.isSealed) return null;

    late final TextEditingController ctrl;
    late final GlobalKey fieldKey;
    late final GlobalKey viewportKey;

    if (widget.reviewMode) {
      if (_editingParaStart == null || !_paraFocusNode.hasFocus) return null;
      ctrl = _paraEditCtrl;
      fieldKey = _paraTextFieldKey;
      viewportKey = _reviewViewportKey;
    } else {
      if (widget.controller.splitPreview ||
          doc.officePreview != null ||
          !_editorFocusNode.hasFocus) {
        return null;
      }
      ctrl = _textController;
      fieldKey = _editorTextFieldKey;
      viewportKey = _editorViewportKey;
    }

    final sel = ctrl.selection;
    if (!sel.isValid) return null;

    final extentOffset = sel.extentOffset.clamp(0, ctrl.text.length);
    final caretPos = TextPosition(offset: extentOffset, affinity: sel.affinity);
    final editableState = _findEditableTextState(fieldKey);
    final renderEditable = editableState?.renderEditable;
    final viewportBox =
        viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (editableState == null ||
        renderEditable == null ||
        !renderEditable.attached ||
        viewportBox == null ||
        !viewportBox.attached) {
      return null;
    }

    final localCaret = renderEditable.getLocalRectForCaret(caretPos);
    final globalTopLeft = renderEditable.localToGlobal(localCaret.topLeft);
    final caretHeight = localCaret.height >= 10.0
        ? localCaret.height
        : renderEditable.preferredLineHeight;

    final vpTopLeft = viewportBox.localToGlobal(Offset.zero);
    final vpRect = vpTopLeft & viewportBox.size;
    final reTopLeft = renderEditable.localToGlobal(Offset.zero);
    final reWidth = renderEditable.size.width;
    final boundsLeft =
        reWidth > 0 ? math.max(vpRect.left, reTopLeft.dx) : vpRect.left;
    final boundsRight = reWidth > 0
        ? math.min(vpRect.right, reTopLeft.dx + reWidth)
        : vpRect.right;
    final bounds = FreeCursorBounds(
      left: boundsLeft,
      top: vpRect.top,
      right: boundsRight,
      bottom: vpRect.bottom,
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

    _dragEditableState = editableState;
    _dragRenderEditable = renderEditable;
    _dragTextController = ctrl;
    _dragInitialSelection = sel;
    _dragInitialFocusOffset = extentOffset;
    _dragInitialAffinity = sel.affinity;
    _dragHadSelection = !sel.isCollapsed;

    return FreeCursorSessionSnapshot(
      initialX: clamped.dx,
      initialY: clamped.dy,
      caretHeight: caretHeight,
      bounds: bounds,
      hadSelection: !sel.isCollapsed,
      accentColor: accentColor,
      scrollController: widget.reviewMode ? _reviewParaScroll : _editorScroll,
    );
  }

  void _setFreeCursorActive(bool active) {
    if (_freeCursorActive == active) return;
    _freeCursorActive = active;
    if (!_disposed &&
        mounted &&
        SchedulerBinding.instance.schedulerPhase !=
            SchedulerPhase.persistentCallbacks) {
      setState(() {});
    }
  }

  @override
  void beginDrag() {
    final re = _dragRenderEditable;
    if (re != null && re.attached) {
      _savedCursorColor = re.cursorColor;
      re.cursorColor = Colors.transparent;
      re.showCursor.value = false;
    }
    _dragEditableState?.hideToolbar();
    _setFreeCursorActive(true);
  }

  @override
  void endDrag({
    Offset? commitGlobalPoint,
    required bool didMove,
    required bool cancelled,
  }) {
    final re = _dragRenderEditable;
    final ctrl = _dragTextController;
    final savedColor = _savedCursorColor;
    final initialSelection = _dragInitialSelection;
    final initialOffset = _dragInitialFocusOffset;
    final initialAffinity = _dragInitialAffinity;
    final hadSelection = _dragHadSelection;

    _dragEditableState = null;
    _dragRenderEditable = null;
    _savedCursorColor = null;
    _dragTextController = null;
    _dragInitialSelection = null;
    _dragInitialFocusOffset = null;
    _dragHadSelection = false;

    if (re != null && re.attached) {
      re.cursorColor = savedColor;
    }
    _setFreeCursorActive(false);

    if (ctrl == null) return;

    if (cancelled) {
      if (initialSelection != null && ctrl.selection != initialSelection) {
        final len = ctrl.text.length;
        ctrl.selection = TextSelection(
          baseOffset: initialSelection.baseOffset.clamp(0, len),
          extentOffset: initialSelection.extentOffset.clamp(0, len),
          affinity: initialSelection.affinity,
          isDirectional: initialSelection.isDirectional,
        );
      }
      return;
    }

    if (didMove && commitGlobalPoint != null) {
      final doc = widget.controller.activeDoc;
      final currentEditingStart = _editingParaStart;
      if (widget.reviewMode && doc != null && currentEditingStart != null) {
        final annotatedParas =
            extractAnnotatedParagraphs(doc.activeText, doc.annotations);
        final paraRects = <FreeCursorParagraphRect>[];
        for (final p in annotatedParas) {
          RenderBox? box;
          if (p.start == currentEditingStart && re != null && re.attached) {
            box = re;
          } else {
            final ro = _paraRichKeys[p.start]?.currentContext?.findRenderObject();
            if (ro is RenderBox && ro.attached) {
              box = ro;
            }
          }
          if (box != null) {
            final top = box.localToGlobal(Offset.zero).dy;
            paraRects.add(FreeCursorParagraphRect(
              paraStart: p.start,
              top: top,
              bottom: top + box.size.height,
            ));
          }
        }
        final hitParaStart =
            resolveFreeCursorParagraphStart(paraRects, commitGlobalPoint.dy);
        if (hitParaStart != null && hitParaStart != currentEditingStart) {
          AnnotatedParagraphBlock? targetPara;
          for (final p in annotatedParas) {
            if (p.start == hitParaStart) {
              targetPara = p;
              break;
            }
          }
          if (targetPara != null) {
            final sess = _paraSession;
            if (sess != null &&
                sess.paraStart == currentEditingStart &&
                sess.dirty) {
              _triggerDirtyParaConfirm(false);
              return;
            }
            int offset = targetPara.text.length;
            final ro = _paraRichKeys[hitParaStart]?.currentContext?.findRenderObject();
            if (ro is RenderParagraph && ro.attached) {
              final localPos = ro.globalToLocal(commitGlobalPoint);
              offset = ro
                  .getPositionForOffset(localPos)
                  .offset
                  .clamp(0, targetPara.text.length);
            }
            _startParaEditSession(
              doc,
              targetPara,
              widget.controller.selectedAnnotationId,
              cursorOffset: offset,
            );
            widget.controller.triggerHaptic(HapticPattern.selection);
            return;
          }
        }
      }
      if (re != null && re.attached) {
        final pos = re.getPositionForPoint(commitGlobalPoint);
        final safeOffset = pos.offset.clamp(0, ctrl.text.length);
        ctrl.selection = TextSelection.collapsed(
          offset: safeOffset,
          affinity: pos.affinity,
        );
      }
    } else if (hadSelection && initialOffset != null) {
      final safeOffset = initialOffset.clamp(0, ctrl.text.length);
      ctrl.selection = TextSelection.collapsed(
        offset: safeOffset,
        affinity: initialAffinity,
      );
    }
  }

  void _disposeSpanRecognizers() {
    for (final r in _spanRecognizers) {
      r.dispose();
    }
    _spanRecognizers.clear();
  }

  Future<void> _loadCustomStickers() async {
    final loaded = await ReviewStickerStore.loadCustomStickers();
    if (!mounted) return;
    setState(() => _customStickers = loaded);
  }

  Future<void> _loadArchiveStickers(String docId) async {
    final loaded = await ReviewStickerStore.loadDocArchiveStickers(docId);
    if (!mounted || widget.controller.activeDoc?.id != docId) return;
    setState(() => _archiveStickers = loaded);
  }

  void _onParaFocusChanged() {
    if (_paraFocusNode.hasFocus) return;
    final currentStart = _editingParaStart;
    if (currentStart == null) return;
    setState(() => _editingParaStart = null);
    if (_suppressBlurConfirm) return;
    final sess = _paraSession;
    if (sess != null && sess.paraStart == currentStart && sess.dirty) {
      setState(() {
        _pendingParaConfirm ??= _buildParaConfirmState(sess);
      });
    } else {
      _paraSession = null;
    }
  }

  _PendingParaConfirm _buildParaConfirmState(
    _ParaEditSession sess, {
    String? nextAnnId,
    bool exitReviewAfter = false,
  }) {
    final defaultStk = _allStickers.isNotEmpty
        ? _allStickers.first
        : kDefaultBasicStickers.first;
    final trimmed = sess.latestParaText.trim();
    final clipped = trimmed.length > 18 ? trimmed.substring(0, 18) : trimmed;
    return _PendingParaConfirm(
      paraStart: sess.paraStart,
      annId: sess.annId,
      originalFullText: sess.originalFullText,
      originalParaText: sess.originalParaText,
      latestParaText: sess.latestParaText,
      pickedStickerId: defaultStk.id,
      pickerTab: getStickerCategory(defaultStk),
      textOverlay: createDefaultStickerTextStyle(defaultStk, clipped),
      nextAnnId: nextAnnId,
      exitReviewAfter: exitReviewAfter,
    );
  }

  void _focusParaEditor(int paraStart, String paraText, {int? cursorOffset}) {
    final safeCursor = (cursorOffset ?? paraText.length).clamp(0, paraText.length);
    setState(() {
      _editingParaStart = paraStart;
      _keyboardFocusZone = 'original';
      _paraEditCtrl.anchorOffset = paraStart;
      _paraEditCtrl.value = TextEditingValue(
        text: paraText,
        selection: TextSelection.collapsed(offset: safeCursor),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _paraFocusNode.requestFocus();
      }
    });
  }

  int _resolveTapOffset(int paraStart, Offset localPos, int fallbackLen) {
    final richKey = _paraRichKeys[paraStart];
    final ro = richKey?.currentContext?.findRenderObject();
    if (ro is RenderParagraph) {
      return ro.getPositionForOffset(localPos).offset.clamp(0, fallbackLen);
    }
    return fallbackLen;
  }

  AnnotationItem? _findParaAnnotationAtOffset(AnnotatedParagraphBlock p, int docOffset) {
    for (final ann in p.annotations) {
      if (docOffset >= ann.anchorStart && docOffset <= ann.anchorEnd) {
        return ann;
      }
    }
    return null;
  }

  void _startParaEditSession(
    ArchiveDocument doc,
    AnnotatedParagraphBlock p,
    String? selectedId, {
    int? cursorOffset,
  }) {
    if (doc.isSealed) return;
    final sess = _paraSession;
    if (sess != null && sess.paraStart != p.start && sess.dirty) {
      _triggerDirtyParaConfirm(false);
      return;
    }
    if (sess == null || sess.paraStart != p.start) {
      final annId = (selectedId != null && p.annotations.any((a) => a.id == selectedId))
          ? selectedId
          : p.annotations.first.id;
      _paraSession = _ParaEditSession(
        paraStart: p.start,
        annId: annId,
        originalFullText: doc.activeText,
        originalParaText: p.text,
        latestParaText: p.text,
      );
    }
    _focusParaEditor(p.start, p.text, cursorOffset: cursorOffset);
  }

  bool _triggerDirtyParaConfirm(bool exitReviewAfter) {
    if (_pendingParaConfirm != null) return true;
    final sess = _paraSession;
    if (sess == null || !sess.dirty) return false;
    _suppressBlurConfirm = true;
    _paraFocusNode.unfocus();
    widget.controller.triggerHaptic(HapticPattern.warning);
    setState(() {
      _editingParaStart = null;
      _pendingParaConfirm ??= _buildParaConfirmState(
        sess,
        exitReviewAfter: exitReviewAfter,
      );
    });
    Future.delayed(const Duration(milliseconds: 60), () {
      _suppressBlurConfirm = false;
    });
    return true;
  }

  bool _handleReviewBack() {
    if (_pendingParaConfirm != null) {
      final p = _pendingParaConfirm!;
      if (p.step == _ParaConfirmStep.pickSticker) {
        setState(() => _pendingParaConfirm = p.copyWith(step: _ParaConfirmStep.confirm));
        return true;
      }
      if (p.revertConfirm) {
        setState(() => _pendingParaConfirm = p.copyWith(revertConfirm: false));
        return true;
      }
      setState(() => _pendingParaConfirm = null);
      _focusParaEditor(p.paraStart, p.latestParaText);
      return true;
    }
    if (_longPressMenu != null) {
      setState(() => _longPressMenu = null);
      return true;
    }
    if (_boardBackHandler?.call() ?? false) {
      return true;
    }
    if (widget.reviewMode && (_paraSession?.dirty ?? false)) {
      return _triggerDirtyParaConfirm(false);
    }
    if (widget.reviewMode && _editingParaStart != null) {
      _paraFocusNode.unfocus();
      setState(() {
        _editingParaStart = null;
        _paraSession = null;
      });
      return true;
    }
    return false;
  }

  void _handleReviewSelectNote(String nextId) {
    final sess = _paraSession;
    if (sess != null && sess.dirty && _pendingParaConfirm == null) {
      setState(() {
        _pendingParaConfirm = _buildParaConfirmState(sess, nextAnnId: nextId);
      });
      return;
    }
    widget.controller.selectAnnotation(nextId);
    widget.controller.notifyTutorialAction(TutorialActionId.selectAnnotation);
  }

  void _handleReviewApplyAiSuggestion(String annId, String rewrite) {
    final doc = widget.controller.activeDoc;
    if (doc == null || doc.isSealed) return;
    final currentText = doc.activeText;
    final annotatedParas = extractAnnotatedParagraphs(currentText, doc.annotations);
    AnnotatedParagraphBlock? targetPara;
    for (final p in annotatedParas) {
      if (p.annotations.any((a) => a.id == annId)) {
        targetPara = p;
        break;
      }
    }
    final targetAnn = doc.annotations.where((a) => a.id == annId).firstOrNull;
    final existingSess =
        _paraSession != null && targetPara != null && _paraSession!.paraStart == targetPara.start
            ? _paraSession
            : null;

    final originalFullText = existingSess?.originalFullText ?? currentText;
    final originalParaText = existingSess?.originalParaText ??
        (targetPara?.text ??
            (targetAnn != null
                ? extractParagraphAtOffset(currentText, targetAnn.anchorStart).text
                : currentText));

    final mutated = applyAnnotationTextReplacement(
      text: currentText,
      annotations: doc.annotations,
      targetAnnotationId: annId,
      replacement: rewrite,
      nextStatus: AnnotationStatus.resolved,
    );
    final updatedAnn =
        mutated.annotations.where((a) => a.id == annId).firstOrNull;
    final updatedPara = extractParagraphAtOffset(
      mutated.text,
      updatedAnn?.anchorStart ?? targetPara?.start ?? 0,
    );

    widget.controller.applyAiRewriteToAnnotation(annId, rewrite);
    if (mutated.text == originalFullText) return;

    final nextSess = _ParaEditSession(
      paraStart: updatedPara.start,
      annId: annId,
      originalFullText: originalFullText,
      originalParaText: originalParaText,
      latestParaText: updatedPara.text,
      dirty: true,
    );
    _paraSession = nextSess;

    final isFocused =
        _editingParaStart == updatedPara.start && _paraFocusNode.hasFocus;
    if (!isFocused) {
      widget.controller.triggerHaptic(HapticPattern.warning);
      setState(() {
        _editingParaStart = null;
        _pendingParaConfirm ??= _buildParaConfirmState(nextSess);
      });
    } else {
      _paraEditCtrl.value = TextEditingValue(
        text: updatedPara.text,
        selection: TextSelection.collapsed(offset: updatedPara.text.length),
      );
    }
  }

  void _scrollReviewParaToAnn(String annId) {
    final doc = widget.controller.activeDoc;
    if (doc == null) return;
    final paras = extractAnnotatedParagraphs(doc.activeText, doc.annotations);
    for (final p in paras) {
      if (p.annotations.any((a) => a.id == annId)) {
        _ensureParaVisible(p.start);
        return;
      }
    }
  }

  void _scrollReviewParaToPos(int pos) {
    final doc = widget.controller.activeDoc;
    if (doc == null) return;
    final paras = extractAnnotatedParagraphs(doc.activeText, doc.annotations);
    if (paras.isEmpty) return;
    var best = paras.first;
    var bestDist = (best.start - pos).abs();
    for (final p in paras) {
      final d = (p.start - pos).abs();
      if (d < bestDist) {
        bestDist = d;
        best = p;
      }
    }
    _ensureParaVisible(best.start);
  }

  void _ensureParaVisible(int paraStart) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _paraKeys[paraStart];
      final ctx = key?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: 0.3,
        );
      }
    });
  }

  void _jumpToOffset(String text, int rawOffset) {
    final safeOffset = rawOffset.clamp(0, text.length);
    _textController.selection = TextSelection.collapsed(offset: safeOffset);

    var linesBefore = 0;
    for (var i = 0; i < safeOffset; i++) {
      if (text.codeUnitAt(i) == 10) linesBefore++;
    }
    var totalLines = linesBefore;
    for (var i = safeOffset; i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) totalLines++;
    }
    final ratio = totalLines > 0
        ? (linesBefore / totalLines).clamp(0.0, 1.0)
        : (text.isNotEmpty ? (safeOffset / text.length).clamp(0.0, 1.0) : 0.0);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editorScroll.hasClients) return;
      final pos = _editorScroll.position;
      if (pos.maxScrollExtent <= 0) return;
      final target =
          (ratio * pos.maxScrollExtent - pos.viewportDimension * 0.25)
              .clamp(0.0, pos.maxScrollExtent);
      _editorScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _checkSelectionForAnnotation() {
    final doc = widget.controller.activeDoc;
    if (doc == null) return;
    final sel = _textController.selection;
    if (!sel.isValid) return;
    final offset = sel.baseOffset;
    for (final ann in doc.annotations) {
      if (ann.status == AnnotationStatus.open &&
          offset >= ann.anchorStart &&
          offset <= ann.anchorEnd) {
        widget.controller.selectAnnotation(ann.id);
        widget.onTapHighlightedAnnotation(ann.id);
        break;
      }
    }
  }

  String? _findAnnotationAtOffset(ArchiveDocument doc, int offset) {
    for (final ann in doc.annotations) {
      if (offset >= ann.anchorStart && offset <= ann.anchorEnd) {
        return ann.id;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final c = widget.controller;
    final s = c.settings;
    final d = ArcStrings.of(s.locale);
    final doc = c.activeDoc;

    final view = View.maybeOf(context);
    final rawViewInsetBottom =
        view != null ? view.viewInsets.bottom / view.devicePixelRatio : 0.0;
    final keyboardOpen = widget.keyboardOpen ??
        (math.max(MediaQuery.viewInsetsOf(context).bottom, rawViewInsetBottom) >
            60);
    if (_prevKeyboardOpen && !keyboardOpen) {
      final shouldTriggerConfirm = widget.reviewMode &&
          _editingParaStart != null &&
          (_paraSession?.dirty ?? false) &&
          _pendingParaConfirm == null;
      final shouldResetZone = _keyboardFocusZone != 'original';
      if (shouldTriggerConfirm || shouldResetZone) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_keyboardFocusZone != 'original') {
            setState(() => _keyboardFocusZone = 'original');
          }
          if (shouldTriggerConfirm &&
              widget.reviewMode &&
              (_paraSession?.dirty ?? false) &&
              _pendingParaConfirm == null) {
            _triggerDirtyParaConfirm(false);
          }
        });
      }
    }
    _prevKeyboardOpen = keyboardOpen;

    if (doc == null) {
      return Center(
        child: Text(
          d.sidebarEmpty,
          style: TextStyle(color: t.textMuted, fontSize: 13),
        ),
      );
    }

    if (widget.reviewMode) {
      return _buildReviewModeBody(context, doc, s, d, t, keyboardOpen);
    }

    final policy = c.effectiveAiPolicy;
    final enabledSkills = SkillRegistry.enabledSkills(s.skills);
    final layout = DeviceLayoutInfo.fromContext(
      context,
      cornerMode: s.displayCornerMode,
    );

    return Container(
      key: c.tourTargets.keyFor(TutorialTargetId.workspaceMain),
      color: t.bgApp,
      child: Column(
        children: [
          // Metadata / Privacy / Cover / Citations Bar
          Container(
            key: c.tourTargets.keyFor(TutorialTargetId.editorAiBar),
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              math.max(12.0, layout.leftPadding + 12),
              7,
              math.max(12.0, layout.rightPadding + 12),
              7,
            ),
            decoration: BoxDecoration(
              color: t.bgSubtle,
              border: Border(bottom: BorderSide(color: t.borderSubtle)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (doc.coverRule.coverBlockCount > 0) ...[
                    InkWell(
                      onTap: onOpenCoverSplitOrNoop,
                      borderRadius: BorderRadius.circular(10),
                      child: _BannerChip(
                        icon: LucideIcons.scissors,
                        label: s.locale.isZh
                            ? '已保护 ${doc.coverRule.coverBlockCount} 段原封面'
                            : 'Protected ${doc.coverRule.coverBlockCount} cover blocks',
                        color: t.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  InkWell(
                    key: c.tourTargets.keyFor(TutorialTargetId.editorAiPolicyBtn),
                    onTap: () {
                      c.cycleActiveDocAiPolicy();
                      c.notifyTutorialAction(TutorialActionId.cycleAiPolicy);
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: _BannerChip(
                      icon: LucideIcons.shieldCheck,
                      label:
                          '${d.aiPolicyLabel}${policy == AiPrivacyPolicy.cloudOrLocal ? d.aiCloudLocal : policy == AiPrivacyPolicy.localOnly ? d.aiLocalOnly : d.aiDisabled}',
                      color: policy == AiPrivacyPolicy.disabled
                          ? t.revisionColor
                          : t.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: widget.onOpenSkillsSettings,
                    borderRadius: BorderRadius.circular(10),
                    child: _BannerChip(
                      icon: LucideIcons.sparkles,
                      label: enabledSkills.isEmpty
                          ? (s.locale.isZh ? 'Skills 未开启' : 'Skills Off')
                          : 'Skills: ${enabledSkills.length}',
                      color: t.textSecondary,
                    ),
                  ),
                  if (doc.citationsSidecar.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _BannerChip(
                      icon: LucideIcons.quote,
                      label: s.locale.isZh
                          ? '已保护 ${doc.citationsSidecar.length} 处引文域'
                          : '${doc.citationsSidecar.length} Citations Locked',
                      color: t.commentColor,
                    ),
                  ],
                  if (doc.isSealed) ...[
                    const SizedBox(width: 8),
                    _BannerChip(
                      icon: LucideIcons.lock,
                      label: s.locale.isZh ? '只读封存锁定中' : 'Sealed Read-Only',
                      color: t.revisionColor,
                    ),
                  ],
                  const SizedBox(width: 8),
                  Builder(builder: (context) {
                    final sidecar = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
                      doc.layoutSidecar,
                      doc.activeText,
                      isZh: s.locale.isZh,
                    );
                    final secCount = sidecar.sections.length;
                    final tocCount = sidecar.tocBlocks.length;
                    final label = s.locale.isZh
                        ? '布局 $secCount节${tocCount > 0 ? ' · $tocCount目录' : ''}'
                        : 'Layout ${secCount}s${tocCount > 0 ? ' · $tocCount TOC' : ''}';
                    return _BannerChip(
                      icon: LucideIcons.layers,
                      label: label,
                      color: t.accent,
                      onTap: widget.onOpenDocumentLayout == null
                          ? null
                          : () => widget.onOpenDocumentLayout!(tab: 'structure'),
                    );
                  }),
                ],
              ),
            ),
          ),

          // Main Content Area (Editor / Split Preview / Office Preview)
          Expanded(
            child: doc.officePreview != null && !c.splitPreview
                ? _OfficePreviewBody(
                    preview: doc.officePreview!,
                    onSwitchToText: c.toggleSplitPreview,
                    isZh: s.locale.isZh,
                  )
                : widget.isCompact
                    ? (c.splitPreview
                        ? _buildPreviewPane(doc, s, t)
                        : _buildEditorPane(doc, s, d, t))
                    : Row(
                        children: [
                          Expanded(child: _buildEditorPane(doc, s, d, t)),
                          if (c.splitPreview) ...[
                            VerticalDivider(width: 1, color: t.borderSubtle),
                            Expanded(child: _buildPreviewPane(doc, s, t)),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewModeBody(
    BuildContext context,
    ArchiveDocument doc,
    AppSettingsModel s,
    ArcStrings d,
    ArcThemeTokens t,
    bool keyboardOpen,
  ) {
    final isLandscapeSplit = !widget.isCompact;
    final hideReviewPane =
        !isLandscapeSplit && keyboardOpen && _keyboardFocusZone != 'review';
    final effectiveRatio = (!isLandscapeSplit && keyboardOpen)
        ? (_keyboardFocusZone == 'original'
            ? math.max(_splitRatio, 0.70)
            : math.min(_splitRatio, 0.30))
        : _splitRatio;

    final originalPane = _buildReviewOriginalPane(
      doc,
      s,
      d,
      t,
      keyboardOpen: keyboardOpen,
    );
    final reviewWorkspace = Focus(
      onFocusChange: (hasFocus) {
        if (hasFocus && _keyboardFocusZone != 'review') {
          setState(() => _keyboardFocusZone = 'review');
        } else if (!hasFocus && _keyboardFocusZone == 'review') {
          setState(() => _keyboardFocusZone = 'original');
        }
      },
      child: ReviewSplitWorkspace(
        docId: doc.id,
        annotations: doc.annotations,
        selectedId: widget.controller.selectedAnnotationId,
        documentText: doc.activeText,
        settings: s,
        effectiveAiPolicy: widget.controller.effectiveAiPolicy,
        readOnly: doc.isSealed,
        allStickers: _allStickers,
        archiveStickers: _archiveStickers,
        onAddCustomSticker: (stk) {
          final next = [..._customStickers, stk];
          setState(() => _customStickers = next);
          ReviewStickerStore.saveCustomStickers(next);
        },
        onDeleteCustomSticker: (id) {
          final next = _customStickers.where((s) => s.id != id).toList();
          setState(() => _customStickers = next);
          ReviewStickerStore.saveCustomStickers(next);
        },
        onAddArchiveSticker: (item) {
          final next = [..._archiveStickers, item];
          setState(() => _archiveStickers = next);
          ReviewStickerStore.saveDocArchiveStickers(doc.id, next);
        },
        onUpdateArchiveSticker: (archiveId, {stickerId, textOverlay}) {
          final next = _archiveStickers.map((a) {
            if (a.id != archiveId) return a;
            return a.copyWith(
              stickerId: stickerId ?? a.stickerId,
              textOverlay: textOverlay ?? a.textOverlay,
            );
          }).toList();
          setState(() => _archiveStickers = next);
          ReviewStickerStore.saveDocArchiveStickers(doc.id, next);
        },
        onSelect: _handleReviewSelectNote,
        onLocate: _scrollReviewParaToAnn,
        onJumpToPosition: _scrollReviewParaToPos,
        onAcceptRevision: widget.controller.acceptRevision,
        onRejectRevision: widget.controller.rejectRevision,
        onToggleResolveComment: widget.controller.toggleResolveComment,
        onReplyComment: widget.controller.replyToComment,
        onApplyAiSuggestion: _handleReviewApplyAiSuggestion,
        onHaptic: widget.controller.triggerHaptic,
        tourKey: widget.controller.tourTargets.keyFor(TutorialTargetId.annotationSidebar),
        onRegisterBackHandler: (fn) => _boardBackHandler = fn,
      ),
    );

    return Container(
      key: widget.controller.tourTargets.keyFor(TutorialTargetId.workspaceMain),
      color: t.bgApp,
      child: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (isLandscapeSplit) {
                      final totalW = math.max(1.0, constraints.maxWidth - 10);
                      final leftW = (totalW * effectiveRatio).clamp(totalW * 0.24, totalW * 0.76);
                      return Row(
                        children: [
                          SizedBox(width: leftW, child: originalPane),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (details) {
                              setState(() {
                                _splitRatio = ((_splitRatio * totalW + details.delta.dx) / totalW)
                                    .clamp(0.24, 0.76);
                              });
                            },
                            child: Container(
                              width: 10,
                              color: t.bgSubtle,
                              child: Center(
                                child: Container(
                                  width: 3,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: t.borderStrong,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: reviewWorkspace),
                        ],
                      );
                    } else {
                      final totalH = math.max(1.0, constraints.maxHeight - 12);
                      final topH = (totalH * effectiveRatio)
                          .clamp(totalH * 0.24, totalH * 0.76)
                          .toDouble();
                      final sashTop = topH
                          .clamp(0.0, math.max(0.0, constraints.maxHeight - 12.0))
                          .toDouble();
                      final reviewTop =
                          (sashTop + 12.0).clamp(0.0, constraints.maxHeight).toDouble();
                      return Stack(
                        children: [
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: hideReviewPane ? constraints.maxHeight : sashTop,
                            child: originalPane,
                          ),
                          if (!hideReviewPane)
                            Positioned(
                              top: sashTop,
                              left: 0,
                              right: 0,
                              height: 12.0,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onVerticalDragUpdate: (details) {
                                  setState(() {
                                    _splitRatio = ((_splitRatio * totalH + details.delta.dy) / totalH)
                                        .clamp(0.24, 0.76);
                                  });
                                },
                                child: Container(
                                  height: 12,
                                  width: double.infinity,
                                  color: t.bgSubtle,
                                  child: Center(
                                    child: Container(
                                      width: 34,
                                      height: 3.5,
                                      decoration: BoxDecoration(
                                        color: t.borderStrong,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            top: reviewTop,
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Offstage(
                              offstage: hideReviewPane,
                              child: reviewWorkspace,
                            ),
                          ),
                        ],
                      );
                    }
                  },
                ),
              ),
              if (widget.isCompact && doc.officePreview == null && keyboardOpen)
                _buildReviewQuickFormatBar(doc, s, keyboardDocked: true),
            ],
          ),
          if (_pendingParaConfirm != null)
            _buildPendingParaConfirmOverlay(doc, s.locale.isZh, t),
          if (_longPressMenu != null)
            _buildLongPressCapsuleOverlay(d, t),
          if (_selectionCapsuleRange != null && _aiInlineSession == null)
            _buildSelectionAiCapsule(doc, s, t),
        ],
      ),
    );
  }

  Widget _buildReviewQuickFormatBar(
    ArchiveDocument doc,
    AppSettingsModel s, {
    bool keyboardDocked = false,
  }) {
    final c = widget.controller;
    final openCount =
        doc.annotations.where((a) => a.status == AnnotationStatus.open).length;
    return MobileQuickFormatBar(
      barKey: c.tourTargets.keyFor(TutorialTargetId.mobileFormatBar),
      snapshotBtnKey:
          c.tourTargets.keyFor(TutorialTargetId.mobileSnapshotBtn),
      scrollController: widget.quickFormatScrollController,
      isZh: s.locale.isZh,
      inReviewMode: true,
      keyboardDocked: keyboardDocked,
      showFormatCategories: widget.keyboardOpen,
      cornerMode: s.displayCornerMode,
      readOnly: doc.isSealed,
      activeFormat: doc.activeFormat,
      splitPreview: c.splitPreview,
      canUndo: c.canUndo,
      canRedo: c.canRedo,
      openAnnotationCount: openCount,
      phrasebankActive: s.phrasebank.enabled && !s.phrasebank.dismissed,
      freeCursorController: widget.freeCursorController,
      freeCursorDisabled: doc.isSealed,
      onFreeCursorNoCursor: () => c.showToast(
        s.locale.isZh
            ? kFreeCursorNoCaretToastZh
            : kFreeCursorNoCaretToastEn,
      ),
      onUndo: c.undo,
      onRedo: c.redo,
      onInsertSnippet: c.insertSnippet,
      onApplyFormat: (cmd, opts) => c.applyQuickFormat(cmd, options: opts),
      onToggleFormat: c.toggleActiveFormat,
      onToggleSplitPreview: c.toggleSplitPreview,
      onOpenAnnotations: () {
        if (!_triggerDirtyParaConfirm(true)) {
          widget.onSetReviewMode?.call(false);
        }
      },
      onTogglePhrasebank: widget.onTogglePhrasebank,
      onOpenCameraScan: widget.onOpenCameraScan ?? () {},
      onSaveMilestone: widget.onSaveMilestone ?? c.saveMilestoneSnapshot,
      onHaptic: c.triggerHaptic,
    );
  }

  Widget _buildReviewOriginalPane(
    ArchiveDocument doc,
    AppSettingsModel s,
    ArcStrings d,
    ArcThemeTokens t, {
    required bool keyboardOpen,
  }) {
    final c = widget.controller;
    final annotatedParas = extractAnnotatedParagraphs(doc.activeText, doc.annotations);
    final selectedId = c.selectedAnnotationId;
    final layout = DeviceLayoutInfo.fromContext(
      context,
      cornerMode: s.displayCornerMode,
    );
    final topPad = layout.topBarTopPadding;

    _disposeSpanRecognizers();

    return Focus(
      onFocusChange: (hasFocus) {
        if (hasFocus && _keyboardFocusZone != 'original') {
          setState(() => _keyboardFocusZone = 'original');
        }
      },
      child: Column(
        children: [
          Expanded(
            child: KeyedSubtree(
              key: _reviewViewportKey,
              child: Container(
                key: c.tourTargets.keyFor(TutorialTargetId.revisionOriginalPane),
              color: t.bgApp,
              child: annotatedParas.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          s.locale.isZh
                              ? '当前文档暂无批注或修订对应的段落'
                              : 'No annotated or revised paragraphs in this document',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: t.textMuted),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _reviewParaScroll,
                      padding: EdgeInsets.fromLTRB(
                        math.max(8.0, layout.leftPadding + 8),
                        topPad + (widget.isCompact ? 34 : 16),
                        math.max(8.0, layout.rightPadding + 8),
                        18,
                      ),
                    itemCount: annotatedParas.length,
                    itemBuilder: (context, index) {
                      final p = annotatedParas[index];
                      final sess = _aiInlineSession;
                      final overlapsInline = sess != null &&
                          p.start <= sess.containerTo &&
                          p.end >= sess.containerFrom;
                      final isFirstOverlappingInline = overlapsInline &&
                          !annotatedParas
                              .take(index)
                              .any((prev) =>
                                  prev.start <= sess.containerTo &&
                                  prev.end >= sess.containerFrom);
                      if (overlapsInline && !isFirstOverlappingInline) {
                        return const SizedBox.shrink();
                      }
                      final hasSelected =
                          p.annotations.any((a) => a.id == selectedId);
                      final isEditingThis =
                          _editingParaStart == p.start && !doc.isSealed;
                      final paraKey =
                          _paraKeys.putIfAbsent(p.start, () => GlobalKey());
                      final richKey =
                          _paraRichKeys.putIfAbsent(p.start, () => GlobalKey());
                      final prevPara = index > 0 ? annotatedParas[index - 1] : null;
                      final hasSkippedText = prevPara != null &&
                          doc.activeText
                              .substring(
                                prevPara.end.clamp(0, doc.activeText.length),
                                p.start.clamp(0, doc.activeText.length),
                              )
                              .trim()
                              .isNotEmpty;
                      final paraTextStyle = ArcTypography.resolveEditorTextStyle(
                        s.typography,
                        baseStyle: TextStyle(color: t.textPrimary),
                      );

                      return Column(
                        key: paraKey,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (hasSkippedText)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Divider(
                                      height: 1,
                                      color: t.borderSubtle.withValues(alpha: 0.65),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Text(
                                      s.locale.isZh
                                          ? '已略过无批注正文'
                                          : 'Unannotated text omitted',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: t.textMuted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Divider(
                                      height: 1,
                                      color: t.borderSubtle.withValues(alpha: 0.65),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 14),
                            decoration: BoxDecoration(
                              color: (hasSelected || isEditingThis)
                                  ? t.accent.withValues(alpha: 0.045)
                                  : Colors.transparent,
                              border: Border(
                                left: BorderSide(
                                  color: (hasSelected || isEditingThis)
                                      ? t.accent
                                      : Colors.transparent,
                                  width: 3,
                                ),
                                bottom: BorderSide(
                                  color: t.borderSubtle.withValues(alpha: 0.55),
                                  width: 0.8,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        s.locale.isZh
                                            ? '关联片段 ${index + 1} · ${p.annotations.length} 处标记'
                                            : 'Segment ${index + 1} · ${p.annotations.length} mark(s)',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: t.textMuted,
                                        ),
                                      ),
                                    ),
                                    if (!doc.isSealed)
                                      InkWell(
                                        borderRadius: BorderRadius.circular(999),
                                        onTap: () {
                                          if (isEditingThis) {
                                            _paraFocusNode.unfocus();
                                            return;
                                          }
                                          c.triggerHaptic(HapticPattern.light);
                                          _startParaEditSession(
                                            doc,
                                            p,
                                            selectedId,
                                            cursorOffset: p.text.length,
                                          );
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: isEditingThis
                                                ? t.accentSoft
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                isEditingThis
                                                    ? LucideIcons.check
                                                    : LucideIcons.pencil,
                                                size: 11,
                                                color: isEditingThis
                                                    ? t.accent
                                                    : t.textMuted,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                isEditingThis
                                                    ? (s.locale.isZh ? '完成' : 'Done')
                                                    : (s.locale.isZh ? '编辑' : 'Edit'),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isEditingThis
                                                      ? t.accent
                                                      : t.textMuted,
                                                  fontWeight: isEditingThis
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                if (isFirstOverlappingInline)
                                  _buildActiveInlineCard(doc, s, t)
                                else if (isEditingThis)
                                  TextField(
                                        key: _paraTextFieldKey,
                                        controller: _paraEditCtrl,
                                        focusNode: _paraFocusNode,
                                        showCursor:
                                            _freeCursorActive ? false : null,
                                        cursorColor: _freeCursorActive
                                            ? Colors.transparent
                                            : null,
                                        maxLines: null,
                                        keyboardType: TextInputType.multiline,
                                        style: paraTextStyle,
                                        decoration: const InputDecoration.collapsed(
                                          hintText: '',
                                        ),
                                        onChanged: (nextPara) {
                                          final full = doc.activeText;
                                          final safeStart =
                                              p.start.clamp(0, full.length);
                                          final safeEnd =
                                              p.end.clamp(safeStart, full.length);
                                          final nextFull =
                                              full.substring(0, safeStart) +
                                                  nextPara +
                                                  full.substring(safeEnd);
                                          if (_paraSession != null &&
                                              _paraSession!.paraStart == p.start) {
                                            _paraSession!.dirty = nextPara !=
                                                _paraSession!.originalParaText;
                                            _paraSession!.latestParaText =
                                                nextPara;
                                          }
                                          c.updateActiveDocumentText(nextFull);
                                        },
                                      )
                                else
                                  GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapUp: (details) {
                                          final offset = _resolveTapOffset(
                                            p.start,
                                            details.localPosition,
                                            p.text.length,
                                          );
                                          final tappedAnn =
                                              _findParaAnnotationAtOffset(
                                                  p, p.start + offset);
                                          if (tappedAnn != null) {
                                            c.triggerHaptic(
                                                HapticPattern.selection);
                                            c.selectAnnotation(tappedAnn.id);
                                            return;
                                          }
                                          if (doc.isSealed) return;
                                          if (s.reviewEditStrategy ==
                                              ReviewEditStrategy.smartSplit) {
                                            c.triggerHaptic(HapticPattern.light);
                                            _startParaEditSession(
                                              doc,
                                              p,
                                              selectedId,
                                              cursorOffset: offset,
                                            );
                                          } else {
                                            c.triggerHaptic(
                                                HapticPattern.selection);
                                            if (!hasSelected &&
                                                p.annotations.isNotEmpty) {
                                              c.selectAnnotation(
                                                  p.annotations.first.id);
                                            }
                                          }
                                        },
                                        onDoubleTapDown: (details) {
                                          _pendingDoubleTapOffset =
                                              _resolveTapOffset(
                                            p.start,
                                            details.localPosition,
                                            p.text.length,
                                          );
                                        },
                                        onDoubleTap: () {
                                          final offset =
                                              _pendingDoubleTapOffset ??
                                                  p.text.length;
                                          _pendingDoubleTapOffset = null;
                                          if (doc.isSealed) return;
                                          final tappedAnn =
                                              _findParaAnnotationAtOffset(
                                                  p, p.start + offset);
                                          if (tappedAnn != null) {
                                            c.selectAnnotation(tappedAnn.id);
                                          }
                                          c.triggerHaptic(HapticPattern.light);
                                          _startParaEditSession(
                                            doc,
                                            p,
                                            tappedAnn?.id ?? selectedId,
                                            cursorOffset: offset,
                                          );
                                        },
                                        onLongPressStart: (details) {
                                          c.triggerHaptic(HapticPattern.medium);
                                          final annId = (selectedId != null &&
                                                  p.annotations.any(
                                                      (a) => a.id == selectedId))
                                              ? selectedId
                                              : p.annotations.firstOrNull?.id;
                                          setState(() {
                                            _longPressMenu = (
                                              globalPos: details.globalPosition,
                                              annotationId: annId,
                                            );
                                          });
                                        },
                                        child: _buildRichParagraphText(
                                          p,
                                          s,
                                          t,
                                          selectedId,
                                          paraTextStyle,
                                          richKey,
                                        ),
                                      ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
              ),
            ),
          ),
          if (widget.isCompact && doc.officePreview == null && !keyboardOpen)
            _buildReviewQuickFormatBar(doc, s),
        ],
      ),
    );
  }

  Widget _buildRichParagraphText(
    AnnotatedParagraphBlock p,
    AppSettingsModel s,
    ArcThemeTokens t,
    String? selectedId,
    TextStyle textStyle,
    GlobalKey richKey,
  ) {
    final sorted = p.annotations
        .map((a) => (
              ann: a,
              relStart: math.max(0, a.anchorStart - p.start),
              relEnd: math.min(p.text.length, a.anchorEnd - p.start),
            ))
        .where((r) => r.relEnd > r.relStart)
        .toList()
      ..sort((a, b) => a.relStart.compareTo(b.relStart));

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final item in sorted) {
      if (item.relStart > cursor) {
        spans.add(TextSpan(text: p.text.substring(cursor, item.relStart)));
      }
      final start = math.max(cursor, item.relStart);
      if (item.relEnd > start) {
        final isComment = item.ann.type == AnnotationType.comment;
        final baseColor = isComment ? t.commentColor : t.revisionColor;
        final isSel = selectedId == item.ann.id;
        spans.add(TextSpan(
          text: p.text.substring(start, item.relEnd),
          style: TextStyle(
            backgroundColor: baseColor.withValues(alpha: isSel ? 0.34 : 0.17),
            decoration: TextDecoration.underline,
            decorationColor: baseColor,
            decorationThickness: isSel ? 2.2 : 1.3,
          ),
        ));
        cursor = item.relEnd;
      }
    }
    if (cursor < p.text.length) {
      spans.add(TextSpan(text: p.text.substring(cursor)));
    }

    return RichText(
      key: richKey,
      text: TextSpan(
        style: textStyle,
        children: spans,
      ),
    );
  }

  Widget _buildLongPressCapsuleOverlay(ArcStrings d, ArcThemeTokens t) {
    final menu = _longPressMenu!;
    final size = MediaQuery.sizeOf(context);
    final left = (menu.globalPos.dx - 90)
        .clamp(12.0, math.max(12.0, size.width - 240.0))
        .toDouble();
    final top = (menu.globalPos.dy - 70)
        .clamp(16.0, math.max(16.0, size.height - 90.0))
        .toDouble();

    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _longPressMenu = null),
        behavior: HitTestBehavior.translucent,
        child: Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: GestureDetector(
                onTap: () {},
                child: ArcSurface(
                  borderRadius: 999,
                  borderColor: t.borderStrong,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        onPressed: () {
                          widget.controller.triggerHaptic(HapticPattern.medium);
                          if (menu.annotationId != null) {
                            widget.controller.selectAnnotation(menu.annotationId);
                          }
                          setState(() => _longPressMenu = null);
                          if (!_triggerDirtyParaConfirm(true)) {
                            widget.onSetReviewMode?.call(false);
                          }
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          d.exitReviewMode,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (menu.annotationId != null) ...[
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () {
                            widget.controller.triggerHaptic(HapticPattern.selection);
                            widget.controller.selectAnnotation(menu.annotationId);
                            setState(() => _longPressMenu = null);
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 30),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            d.isZh ? '选中批注' : 'Focus Note',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingParaConfirmOverlay(
    ArchiveDocument doc,
    bool isZh,
    ArcThemeTokens t,
  ) {
    final p = _pendingParaConfirm!;
    final pickedSticker = _allStickers.firstWhere(
      (s) => s.id == p.pickedStickerId,
      orElse: () => _allStickers.isNotEmpty
          ? _allStickers.first
          : kDefaultBasicStickers.first,
    );

    return Positioned.fill(
      child: GestureDetector(
        onTap: () {},
        child: Container(
          color: const Color(0x88000000),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: p.step == _ParaConfirmStep.pickSticker ? 500 : 420,
              maxHeight: MediaQuery.sizeOf(context).height * 0.84,
            ),
            child: ArcSurface(
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (p.step == _ParaConfirmStep.confirm) ...[
                      if (p.revertConfirm) ...[
                        Text(
                          isZh ? '二次确认：回退段落修改？' : 'Confirm Revert?',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: t.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isZh
                              ? '确定要放弃并撤销刚才对该段落的修改，并重新聚焦该段落吗？'
                              : 'Discard and revert your recent edits to this paragraph and refocus it?',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: t.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              onPressed: () => setState(() {
                                _pendingParaConfirm =
                                    p.copyWith(revertConfirm: false);
                              }),
                              child: Text(isZh ? '返回' : 'Back'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () {
                                widget.controller
                                    .triggerHaptic(HapticPattern.warning);
                                widget.controller
                                    .updateActiveDocumentText(p.originalFullText);
                                _paraSession = null;
                                setState(() => _pendingParaConfirm = null);
                                if (p.exitReviewAfter) {
                                  widget.onSetReviewMode?.call(false);
                                } else {
                                  _focusParaEditor(p.paraStart, p.originalParaText);
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFDC2626),
                              ),
                              child: Text(isZh ? '确认回退' : 'Confirm Revert'),
                            ),
                          ],
                        ),
                      ] else ...[
                        Text(
                          isZh ? '确认保存刚才的修改？' : 'Save Paragraph Changes?',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: t.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 160),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: t.bgSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: t.borderSubtle),
                          ),
                          child: SingleChildScrollView(
                            child: Text(
                              p.latestParaText,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: t.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                widget.controller
                                    .triggerHaptic(HapticPattern.selection);
                                setState(() => _pendingParaConfirm = null);
                                _focusParaEditor(p.paraStart, p.latestParaText);
                              },
                              child: Text(isZh ? '取消' : 'Cancel'),
                            ),
                            OutlinedButton(
                              onPressed: () {
                                widget.controller
                                    .triggerHaptic(HapticPattern.warning);
                                setState(() {
                                  _pendingParaConfirm =
                                      p.copyWith(revertConfirm: true);
                                });
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFDC2626),
                              ),
                              child: Text(isZh ? '取消并回退修改' : 'Cancel & Revert'),
                            ),
                            FilledButton(
                              onPressed: () {
                                widget.controller
                                    .triggerHaptic(HapticPattern.light);
                                setState(() {
                                  _pendingParaConfirm =
                                      p.copyWith(step: _ParaConfirmStep.pickSticker);
                                });
                              },
                              child: Text(isZh ? '选择贴纸保存' : 'Save with Sticker'),
                            ),
                          ],
                        ),
                      ],
                    ] else ...[
                      Text(
                        isZh ? '从贴纸库选择贴纸' : 'Choose a Sticker',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: t.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            vertical: 14, horizontal: 10),
                        decoration: BoxDecoration(
                          color: t.bgSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.borderSubtle),
                        ),
                        child: Center(
                          child: StickerVisual(
                            sticker: pickedSticker,
                            textStyle: p.textOverlay,
                            fallbackText: p.latestParaText,
                            mode: StickerVisualMode.preview,
                            isZh: isZh,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      StickerPickerTabs(
                        allStickers: _allStickers,
                        selectedStickerId: p.pickedStickerId,
                        activeTab: p.pickerTab,
                        onTabChange: (tab) => setState(() {
                          _pendingParaConfirm = p.copyWith(pickerTab: tab);
                        }),
                        onSelect: (stk) {
                          widget.controller
                              .triggerHaptic(HapticPattern.selection);
                          final nextOverlay = stk.defaultTextStyle != null
                              ? stk.defaultTextStyle!.copyWith(
                                  text: p.textOverlay.text.isNotEmpty
                                      ? p.textOverlay.text
                                      : stk.defaultTextStyle!.text,
                                )
                              : (p.userTouchedColor
                                  ? p.textOverlay
                                  : p.textOverlay.copyWith(
                                      color: stk.defaultTextColor ??
                                          p.textOverlay.color,
                                      strokeColor: stk.defaultStrokeColor ??
                                          p.textOverlay.strokeColor,
                                    ));
                          setState(() {
                            _pendingParaConfirm = p.copyWith(
                              pickedStickerId: stk.id,
                              textOverlay: nextOverlay,
                            );
                          });
                        },
                        isZh: isZh,
                        surface: StickerSurface.theme,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isZh ? '贴纸叠加文字与样式' : 'Overlay Text & Style',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: t.textSecondary,
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _pendingParaConfirm = p.copyWith(
                                showTextCustomizer: !p.showTextCustomizer,
                              );
                            }),
                            child: Text(
                              p.showTextCustomizer
                                  ? (isZh ? '收起样式' : 'Hide')
                                  : (isZh ? '展开样式' : 'Customize'),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      if (p.showTextCustomizer) ...[
                        StickerTextStyleControls(
                          value: p.textOverlay,
                          onChange: (nextStyle) => setState(() {
                            _pendingParaConfirm =
                                p.copyWith(textOverlay: nextStyle);
                          }),
                          onColorTouched: () => setState(() {
                            _pendingParaConfirm =
                                p.copyWith(userTouchedColor: true);
                          }),
                          draftFallbackText: p.latestParaText,
                          isZh: isZh,
                          surface: StickerSurface.theme,
                          compact: true,
                        ),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton(
                            onPressed: () => setState(() {
                              _pendingParaConfirm =
                                  p.copyWith(step: _ParaConfirmStep.confirm);
                            }),
                            child: Text(isZh ? '返回' : 'Back'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () {
                              final ann = doc.annotations
                                  .where((a) => a.id == p.annId)
                                  .firstOrNull;
                              final now = DateTime.now().millisecondsSinceEpoch;
                              final snippet = (ann != null &&
                                      ann.originalText.isNotEmpty)
                                  ? (ann.originalText.length > 24
                                      ? ann.originalText.substring(0, 24)
                                      : ann.originalText)
                                  : (ann?.author ?? '段落修改');
                              final nextItem = ReviewArchiveStickerItem(
                                id: 'arcstk-$now-${math.Random().nextInt(9999)}',
                                annId: p.annId,
                                stickerId: p.pickedStickerId,
                                draftText: p.latestParaText,
                                snippet: snippet,
                                savedAt: now,
                                textOverlay: p.textOverlay,
                              );
                              final nextList = [..._archiveStickers, nextItem];
                              _paraSession = null;
                              setState(() {
                                _archiveStickers = nextList;
                                _pendingParaConfirm = null;
                              });
                              ReviewStickerStore.saveDocArchiveStickers(
                                  doc.id, nextList);
                              if (p.exitReviewAfter) {
                                widget.onSetReviewMode?.call(false);
                              } else if (p.nextAnnId != null) {
                                widget.controller.selectAnnotation(p.nextAnnId);
                              }
                            },
                            child: Text(isZh ? '就要这个' : 'Use This'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void onOpenCoverSplitOrNoop() {
    if (widget.controller.activeDoc?.baseDocxBase64 != null) {
      widget.onOpenCoverSplit();
    }
  }

  Widget _buildEditorPane(
    ArchiveDocument doc,
    AppSettingsModel s,
    ArcStrings d,
    ArcThemeTokens t,
  ) {
    final editorStyle = ArcTypography.resolveEditorTextStyle(
      s.typography,
      baseStyle: TextStyle(color: t.textPrimary),
    );
    final sess = _aiInlineSession;
    final activeText = doc.activeText;

    return TouchScrollScrubberOverlay(
      scrollController: _editorScroll,
      documentText: activeText,
      fallbackTitle: doc.title,
      scrubberSettings: s.scrollScrubber,
      onHaptic: widget.controller.triggerHaptic,
      isZh: s.locale.isZh,
      child: KeyedSubtree(
        key: _editorViewportKey,
        child: Stack(
          children: [
            SingleChildScrollView(
              controller: _editorScroll,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 80),
              child: sess != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (sess.containerFrom > 0)
                          SelectableText(
                            activeText.substring(
                              0,
                              sess.containerFrom.clamp(0, activeText.length),
                            ),
                            style: editorStyle,
                          ),
                        _buildActiveInlineCard(doc, s, t),
                        if (sess.containerTo < activeText.length)
                          SelectableText(
                            activeText.substring(
                              sess.containerTo.clamp(0, activeText.length),
                            ),
                            style: editorStyle,
                          ),
                      ],
                    )
                  : TextField(
                      key: _editorTextFieldKey,
                      controller: _textController,
                      focusNode: _editorFocusNode,
                      readOnly: doc.isSealed,
                      showCursor: _freeCursorActive ? false : null,
                      cursorColor: _freeCursorActive ? Colors.transparent : null,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      onTap: _checkSelectionForAnnotation,
                      onChanged: (val) => widget.controller.updateActiveDocumentText(val),
                      contextMenuBuilder: (context, editableTextState) {
                        final items = <ContextMenuButtonItem>[
                          if (widget.onSetReviewMode != null)
                            ContextMenuButtonItem(
                              label: d.enterReviewMode,
                              onPressed: () {
                                final sel = _textController.selection;
                                if (sel.isValid) {
                                  final annId = _findAnnotationAtOffset(doc, sel.baseOffset);
                                  if (annId != null) {
                                    widget.controller.selectAnnotation(annId);
                                  }
                                }
                                editableTextState.hideToolbar();
                                widget.controller.triggerHaptic(HapticPattern.medium);
                                widget.onSetReviewMode?.call(true);
                              },
                            ),
                          ...editableTextState.contextMenuButtonItems,
                        ];
                        return AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: editableTextState.contextMenuAnchors,
                          buttonItems: items,
                        );
                      },
                      style: editorStyle,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: s.locale.isZh
                            ? '在此开始学术写作或导入 .docx...'
                            : 'Start writing or import a .docx file...',
                        hintStyle: TextStyle(color: t.textMuted),
                      ),
                    ),
            ),
            if (_selectionCapsuleRange != null && sess == null)
              _buildSelectionAiCapsule(doc, s, t),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewPane(
      ArchiveDocument doc, AppSettingsModel s, ArcThemeTokens t) {
    final raw = doc.markdownText;
    final previewSegments = _extractPreviewSegments(raw);

    return TouchScrollScrubberOverlay(
      scrollController: _previewScroll,
      documentText: raw,
      fallbackTitle: doc.title,
      scrubberSettings: s.scrollScrubber,
      onHaptic: widget.controller.triggerHaptic,
      isZh: s.locale.isZh,
      child: ListView.builder(
        controller: _previewScroll,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 80),
        itemCount: previewSegments.length,
        itemBuilder: (context, index) {
          final seg = previewSegments[index];
          if (seg.structureAnchor != null) {
            return _buildStructurePreviewWidget(
              doc,
              seg.structureAnchor!,
              s.locale.isZh,
              t,
            );
          }
          if (seg.isMath) {
            return Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.bgSubtle.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  seg.content,
                  textStyle: TextStyle(fontSize: 16, color: t.textPrimary),
                  onErrorFallback: (err) => Text(
                    '\$\$${seg.content}\$\$',
                    style: TextStyle(
                        fontFamily: 'monospace', color: t.revisionColor),
                  ),
                ),
              ),
            );
          }

          final previewBase = ArcTypography.resolveEditorTextStyle(
            s.typography,
            baseStyle: TextStyle(color: t.textPrimary),
          );
          final body = MarkdownBody(
            data: seg.content,
            selectable: true,
            styleSheet: MarkdownStyleSheet(
              p: previewBase,
              h1: previewBase.copyWith(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                height: 1.35,
              ),
              h2: previewBase.copyWith(
                fontSize: 17.5,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
              h3: previewBase.copyWith(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
              tableHead: previewBase.copyWith(fontWeight: FontWeight.w700),
              tableBody: previewBase,
              listBullet: previewBase,
              tableBorder: TableBorder.all(color: t.borderSubtle),
              blockquoteDecoration: BoxDecoration(
                color: t.accentSoft,
                border: Border(left: BorderSide(color: t.accent, width: 3)),
              ),
            ),
          );

          if (seg.headingTitle != null) {
            return ScrubberSectionAnchor(
              title: seg.headingTitle!,
              child: body,
            );
          }
          return body;
        },
      ),
    );
  }

  Widget _buildStructurePreviewWidget(
    ArchiveDocument doc,
    ParsedStructureAnchor anchor,
    bool isZh,
    ArcThemeTokens t,
  ) {
    if (anchor.kind == 'page-break') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(child: Divider(color: t.borderSubtle, thickness: 1)),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: t.bgSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.borderSubtle),
              ),
              child: Text(
                isZh ? '分页符 · Page Break' : 'Page Break',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: t.textMuted,
                ),
              ),
            ),
            Expanded(child: Divider(color: t.borderSubtle, thickness: 1)),
          ],
        ),
      );
    }

    if (anchor.kind == 'section-break') {
      const violet = Color(0xFF7C3AED);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => widget.onOpenDocumentLayout?.call(
            tab: 'sections',
            sectionId: anchor.id,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: violet.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: violet.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.columns2, size: 15, color: violet),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isZh
                        ? '分节符 (${anchor.breakType ?? 'nextPage'})${anchor.id != null ? ' · ${anchor.id}' : ''}'
                        : 'Section Break (${anchor.breakType ?? 'nextPage'})${anchor.id != null ? ' · ${anchor.id}' : ''}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: violet,
                    ),
                  ),
                ),
                Text(
                  isZh ? '配置本节' : 'Configure',
                  style: const TextStyle(fontSize: 11, color: violet),
                ),
              ],
            ),
          ),
        ),
      );
    }

    const teal = Color(0xFF0D9488);
    final sidecar = DocumentLayoutEngine.ensureDocumentLayoutSidecar(
      doc.layoutSidecar,
      doc.activeText,
      isZh: isZh,
    );
    final tocCfg = sidecar.tocBlocks.firstWhere(
      (b) => b.id == (anchor.id ?? 'toc-1'),
      orElse: () => DocumentLayoutEngine.createDefaultTocConfig(
        id: anchor.id ?? 'toc-1',
        isZh: isZh,
      ),
    );
    final headings = DocumentLayoutEngine.extractDocumentHeadingsForToc(
      doc.activeText,
      doc.activeFormat,
      minLevel: anchor.minLevel ?? tocCfg.minLevel,
      maxLevel: anchor.maxLevel ?? tocCfg.maxLevel,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => widget.onOpenDocumentLayout?.call(
          tab: 'toc',
          tocId: tocCfg.id,
        ),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: teal.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: teal.withValues(alpha: 0.32)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.list, size: 15, color: teal),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tocCfg.title.trim().isEmpty
                          ? (isZh ? '目录' : 'Table of Contents')
                          : tocCfg.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    isZh ? '目录配置' : 'TOC Settings',
                    style: const TextStyle(fontSize: 11, color: teal),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (headings.isEmpty)
                Text(
                  isZh ? '（导出 Word 时自动生成动态目录域）' : '(Word TOC field generated on export)',
                  style: TextStyle(fontSize: 11.5, color: t.textMuted),
                )
              else
                ...headings.take(12).map((h) {
                  final indent = ((h.level - tocCfg.minLevel).clamp(0, 4)) * 12.0;
                  return Padding(
                    padding: EdgeInsets.fromLTRB(indent, 2, 0, 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            h.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: t.textPrimary),
                          ),
                        ),
                        if (tocCfg.showPageNumbers)
                          Text(
                            ' ··· ${h.lineIndex + 1}',
                            style: TextStyle(fontSize: 11, color: t.textMuted),
                          ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  List<({bool isMath, String content, String? headingTitle, ParsedStructureAnchor? structureAnchor})>
      _extractPreviewSegments(String text) {
    final mathBlocks = _extractDisplayMathBlocks(text);
    final out = <({bool isMath, String content, String? headingTitle, ParsedStructureAnchor? structureAnchor})>[];
    for (final block in mathBlocks) {
      if (block.isMath) {
        out.add((isMath: true, content: block.content, headingTitle: null, structureAnchor: null));
      } else {
        out.addAll(_splitMarkdownChunkByHeadings(block.content));
      }
    }
    if (out.isEmpty) {
      out.add((isMath: false, content: text, headingTitle: null, structureAnchor: null));
    }
    return out;
  }

  List<({bool isMath, String content, String? headingTitle, ParsedStructureAnchor? structureAnchor})>
      _splitMarkdownChunkByHeadings(String chunk) {
    if (chunk.isEmpty) return const [];
    final lines = chunk.split(RegExp(r'\r?\n'));
    final out = <({bool isMath, String content, String? headingTitle, ParsedStructureAnchor? structureAnchor})>[];
    final buffer = <String>[];
    String? activeHeading;
    var inCodeFence = false;

    void flush() {
      if (buffer.isEmpty) return;
      final joined = buffer.join('\n');
      if (joined.trim().isNotEmpty || activeHeading != null) {
        out.add((
          isMath: false,
          content: joined,
          headingTitle: activeHeading,
          structureAnchor: null,
        ));
      }
      buffer.clear();
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        inCodeFence = !inCodeFence;
        buffer.add(line);
        continue;
      }
      if (!inCodeFence && trimmed.isNotEmpty) {
        final anchor = DocumentLayoutEngine.parseStructureAnchorLine(trimmed);
        if (anchor != null) {
          flush();
          activeHeading = null;
          out.add((
            isMath: false,
            content: trimmed,
            headingTitle: null,
            structureAnchor: anchor,
          ));
          continue;
        }
        final headings = TouchScrollScrubber.extractHeadings(trimmed);
        if (headings.isNotEmpty) {
          flush();
          activeHeading = headings.first.title;
        }
      }
      buffer.add(line);
    }
    flush();
    return out;
  }

  List<({bool isMath, String content})> _extractDisplayMathBlocks(String text) {
    final out = <({bool isMath, String content})>[];
    final pattern = RegExp(r'\$\$([\s\S]+?)\$\$');
    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        out.add((isMath: false, content: text.substring(last, m.start)));
      }
      out.add((isMath: true, content: m.group(1)!.trim()));
      last = m.end;
    }
    if (last < text.length) {
      out.add((isMath: false, content: text.substring(last)));
    }
    if (out.isEmpty) out.add((isMath: false, content: text));
    return out;
  }
}

class _BannerChip extends StatelessWidget {
  const _BannerChip({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
    if (onTap == null) return box;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: box,
    );
  }
}

class _OfficePreviewBody extends StatelessWidget {
  const _OfficePreviewBody({
    required this.preview,
    required this.onSwitchToText,
    required this.isZh,
  });

  final OfficePreviewData preview;
  final VoidCallback onSwitchToText;
  final bool isZh;

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isZh
                    ? 'Office 内置结构化预览 (${preview.kind.toUpperCase()})'
                    : 'Office Built-in Preview (${preview.kind.toUpperCase()})',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: t.textPrimary),
              ),
            ),
            TextButton.icon(
              onPressed: onSwitchToText,
              icon: const Icon(LucideIcons.fileText, size: 14),
              label: Text(isZh ? '切换到源码编辑' : 'Edit Source'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (preview.kind == 'pptx')
          ...preview.slides.map((sl) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ArcCardSurface(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Slide ${sl.index} · ${sl.title}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: t.accent),
                      ),
                      const SizedBox(height: 6),
                      ...sl.bullets.map((b) => Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text('• $b',
                                style: TextStyle(color: t.textPrimary)),
                          )),
                      if (sl.notes != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Notes: ${sl.notes}',
                            style: TextStyle(fontSize: 11.5, color: t.textMuted),
                          ),
                        ),
                    ],
                  ),
                ),
              )),
        if (preview.kind == 'xlsx')
          ...preview.sheets.map((sh) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ArcCardSurface(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(sh.name,
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: t.accent)),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Table(
                          defaultColumnWidth: const IntrinsicColumnWidth(),
                          border: TableBorder.all(color: t.borderSubtle),
                          children: sh.rows
                              .map((r) => TableRow(
                                    children: r
                                        .map((c) => Padding(
                                              padding: const EdgeInsets.all(6),
                                              child: Text(c,
                                                  style: TextStyle(
                                                      color: t.textPrimary,
                                                      fontSize: 12)),
                                            ))
                                        .toList(),
                                  ))
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              )),
      ],
    );
  }
}

/// Optical Bezier Arc-Link curve connecting active editor anchor to annotation card on Tablet Landscape.
class ArcLinkOverlayPainter extends CustomPainter {
  const ArcLinkOverlayPainter({
    required this.start,
    required this.end,
    required this.color,
  });

  final Offset start;
  final Offset end;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final midX = (start.dx + end.dx) / 2;
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(midX, start.dy, midX, end.dy, end.dx, end.dy);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = color.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = color,
    );
    canvas.drawCircle(start, 4, Paint()..color = color);
    canvas.drawCircle(end, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant ArcLinkOverlayPainter oldDelegate) =>
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.color != color;
}
