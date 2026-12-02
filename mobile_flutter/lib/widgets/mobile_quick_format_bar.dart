import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../core/device_layout.dart';
import '../core/free_cursor.dart';
import '../core/quick_format.dart';
import '../models/archive_models.dart';
import '../theme/arc_theme.dart';

class MobileQuickFormatBar extends StatefulWidget {
  const MobileQuickFormatBar({
    super.key,
    this.barKey,
    this.snapshotBtnKey,
    this.scrollController,
    required this.isZh,
    this.inReviewMode = false,
    this.keyboardDocked = false,
    this.showFormatCategories,
    this.cornerMode = DisplayCornerAdaptationMode.auto,
    required this.readOnly,
    required this.activeFormat,
    required this.splitPreview,
    required this.canUndo,
    required this.canRedo,
    required this.openAnnotationCount,
    required this.phrasebankActive,
    this.widthFraction = 1.0,
    this.onWidthFractionChanged,
    this.freeCursorController,
    this.freeCursorDisabled,
    this.onFreeCursorNoCursor,
    required this.onUndo,
    required this.onRedo,
    required this.onInsertSnippet,
    this.onApplyFormat,
    required this.onToggleFormat,
    required this.onToggleSplitPreview,
    required this.onOpenAnnotations,
    required this.onTogglePhrasebank,
    this.onOpenDocumentLayout,
    required this.onOpenCameraScan,
    required this.onSaveMilestone,
    required this.onHaptic,
  });

  final GlobalKey? barKey;
  final GlobalKey? snapshotBtnKey;
  final ScrollController? scrollController;
  final bool isZh;
  final bool inReviewMode;
  final bool keyboardDocked;
  final bool? showFormatCategories;
  final DisplayCornerAdaptationMode cornerMode;
  final bool readOnly;
  final EditorFormat activeFormat;
  final bool splitPreview;
  final bool canUndo;
  final bool canRedo;
  final int openAnnotationCount;
  final bool phrasebankActive;
  final double widthFraction;
  final ValueChanged<double>? onWidthFractionChanged;
  final FreeCursorController? freeCursorController;
  final bool? freeCursorDisabled;
  final VoidCallback? onFreeCursorNoCursor;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final void Function(String snippet) onInsertSnippet;
  final void Function(QuickFormatCommandId commandId, QuickFormatOptions options)?
      onApplyFormat;
  final VoidCallback onToggleFormat;
  final VoidCallback onToggleSplitPreview;
  final VoidCallback onOpenAnnotations;
  final VoidCallback onTogglePhrasebank;
  final VoidCallback? onOpenDocumentLayout;
  final VoidCallback onOpenCameraScan;
  final VoidCallback onSaveMilestone;
  final void Function(HapticPattern) onHaptic;

  @override
  State<MobileQuickFormatBar> createState() => _MobileQuickFormatBarState();
}

class _MobileQuickFormatBarState extends State<MobileQuickFormatBar> {
  final OverlayPortalController _popoverController = OverlayPortalController();
  final LayerLink _barLink = LayerLink();
  QuickFormatCategoryId? _activeCategory;
  int _tableRows = 3;
  int _tableCols = 3;

  bool get _formatGroupVisible =>
      widget.showFormatCategories ?? widget.keyboardDocked;

  bool get _isFreeCursorEnabled => !(widget.freeCursorDisabled ??
      resolveFreeCursorDisabled(
        readOnly: widget.readOnly,
        inReviewMode: widget.inReviewMode,
        splitPreview: widget.splitPreview,
      ));

  void _setActiveCategory(QuickFormatCategoryId? next) {
    if (_activeCategory == next) return;
    setState(() {
      _activeCategory = next;
      if (next != null) {
        _tableRows = 3;
        _tableCols = 3;
      }
    });
    if (next != null) {
      if (!_popoverController.isShowing) {
        _popoverController.show();
      }
    } else {
      if (_popoverController.isShowing) {
        _popoverController.hide();
      }
    }
  }

  void _executeAction(
    QuickFormatCommandId commandId, [
    QuickFormatOptions options = const QuickFormatOptions(),
  ]) {
    widget.onHaptic(HapticPattern.selection);
    if (widget.onApplyFormat != null) {
      widget.onApplyFormat!(commandId, options);
    } else {
      widget.onInsertSnippet('');
    }
    _setActiveCategory(null);
  }

  @override
  void didUpdateWidget(covariant MobileQuickFormatBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isFreeCursorEnabled &&
        (widget.freeCursorController?.isActive.value ?? false)) {
      widget.freeCursorController?.cancelDrag();
    }
    if ((!_formatGroupVisible || widget.readOnly) && _activeCategory != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _setActiveCategory(null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final layout = DeviceLayoutInfo.fromContext(context, cornerMode: widget.cornerMode);
    final inner = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.borderSubtle)),
      ),
      padding: EdgeInsets.fromLTRB(
        widget.keyboardDocked
            ? math.max(8.0, layout.leftPadding)
            : math.max(8.0, layout.bottomBarLeftInset - 2),
        widget.inReviewMode ? 5 : 6,
        widget.keyboardDocked
            ? math.max(8.0, layout.rightPadding)
            : math.max(8.0, layout.bottomBarRightInset - 2),
        widget.inReviewMode ? 5 : 6,
      ),
      child: _buildButtonsScroll(t),
    );

    return TextFieldTapRegion(
      child: TapRegion(
        onTapOutside: (_) {
          if (_activeCategory != null) {
            _setActiveCategory(null);
          }
        },
        child: CompositedTransformTarget(
          link: _barLink,
          child: OverlayPortal(
            controller: _popoverController,
            overlayChildBuilder: (overlayContext) {
              final catId = _activeCategory;
              if (catId == null || !_formatGroupVisible || widget.readOnly) {
                return const SizedBox.shrink();
              }
              final cat = kQuickFormatCategories.firstWhere(
                (c) => c.id == catId,
                orElse: () => kQuickFormatCategories.first,
              );
              return _QuickFormatPopoverOverlay(
                link: _barLink,
                category: cat,
                isZh: widget.isZh,
                activeFormat: widget.activeFormat,
                tableRows: _tableRows,
                tableCols: _tableCols,
                onTableHoverChanged: (r, c) {
                  setState(() {
                    _tableRows = r;
                    _tableCols = c;
                  });
                },
                onExecuteAction: _executeAction,
                onClose: () => _setActiveCategory(null),
              );
            },
            child: Material(
              key: widget.barKey,
              color: t.bgSurface.withValues(alpha: 0.96),
              child: widget.keyboardDocked
                  ? inner
                  : SafeArea(top: false, child: inner),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildButtonsScroll(ArcThemeTokens t) {
    final freeCursorEnabled = _isFreeCursorEnabled;

    Widget buildScroll(bool lockScroll) {
      return SingleChildScrollView(
        controller: widget.scrollController,
        scrollDirection: Axis.horizontal,
        physics: lockScroll ? const NeverScrollableScrollPhysics() : null,
        child: Row(
          children: [
            _IconQuickBtn(
              icon: LucideIcons.undo2,
              enabled: widget.canUndo && !widget.readOnly,
              onTap: () {
                widget.onHaptic(HapticPattern.light);
                widget.onUndo();
              },
            ),
            _IconQuickBtn(
              icon: LucideIcons.redo2,
              enabled: widget.canRedo && !widget.readOnly,
              onTap: () {
                widget.onHaptic(HapticPattern.light);
                widget.onRedo();
              },
            ),
            _FreeCursorQuickBtn(
              enabled: freeCursorEnabled,
              isZh: widget.isZh,
              controller: widget.freeCursorController,
              accentColor: t.accent,
              onCommit: () => widget.onHaptic(HapticPattern.selection),
              onNoCursor: () {
                widget.onHaptic(HapticPattern.light);
                widget.onFreeCursorNoCursor?.call();
              },
            ),
            if (_formatGroupVisible) ...[
              _Sep(color: t.borderSubtle),
              for (final cat in kQuickFormatCategories) ...[
                _CategoryQuickBtn(
                  label: widget.isZh ? cat.labelZh : cat.labelEn,
                  active: _activeCategory == cat.id,
                  enabled: !widget.readOnly,
                  onTap: () {
                    widget.onHaptic(HapticPattern.selection);
                    _setActiveCategory(
                        _activeCategory == cat.id ? null : cat.id);
                  },
                ),
                const SizedBox(width: 4),
              ],
            ],
            _Sep(color: t.borderSubtle),
          _PillBtn(
            label: widget.activeFormat == EditorFormat.markdown ? 'MD' : 'LaTeX',
            onTap: () {
              widget.onHaptic(HapticPattern.selection);
              widget.onToggleFormat();
            },
          ),
          const SizedBox(width: 6),
          _PillBtn(
            icon: widget.splitPreview ? LucideIcons.eyeOff : LucideIcons.eye,
            label: widget.splitPreview
                ? (widget.isZh ? '编辑' : 'Edit')
                : (widget.isZh ? '预览' : 'Preview'),
            active: widget.splitPreview,
            onTap: () {
              widget.onHaptic(HapticPattern.selection);
              widget.onToggleSplitPreview();
            },
          ),
          const SizedBox(width: 6),
          _PillBtn(
            icon: LucideIcons.messageSquare,
            label: widget.inReviewMode
                ? (widget.isZh ? '退出审阅' : 'Exit Review')
                : (widget.isZh ? '审阅' : 'Review'),
            active: widget.inReviewMode,
            badgeCount: widget.openAnnotationCount,
            onTap: () {
              widget.onHaptic(HapticPattern.light);
              widget.onOpenAnnotations();
            },
          ),
          const SizedBox(width: 6),
          _PillBtn(
            icon: LucideIcons.graduationCap,
            label: widget.isZh ? '句库' : 'Phrases',
            active: widget.phrasebankActive,
            onTap: () {
              widget.onHaptic(HapticPattern.light);
              widget.onTogglePhrasebank();
            },
          ),
          if (widget.onOpenDocumentLayout != null) ...[
            const SizedBox(width: 6),
            _PillBtn(
              icon: LucideIcons.layers,
              label: widget.isZh ? '结构' : 'Layout',
              onTap: () {
                widget.onHaptic(HapticPattern.light);
                widget.onOpenDocumentLayout!();
              },
            ),
          ],
          const SizedBox(width: 6),
          _PillBtn(
            icon: LucideIcons.camera,
            label: widget.isZh ? '扫描' : 'Scan',
            onTap: () {
              widget.onHaptic(HapticPattern.light);
              widget.onOpenCameraScan();
            },
          ),
          const SizedBox(width: 6),
          KeyedSubtree(
            key: widget.snapshotBtnKey,
            child: _PillBtn(
              icon: LucideIcons.bookmarkPlus,
              label: widget.isZh ? '快照' : 'Snap',
              primary: true,
              onTap: () {
                widget.onHaptic(HapticPattern.success);
                widget.onSaveMilestone();
              },
            ),
          ),
        ],
      ),
    );
    }

    final fc = widget.freeCursorController;
    if (fc == null) {
      return buildScroll(false);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: fc.isActive,
      builder: (_, active, __) => buildScroll(active),
    );
  }
}

class _FreeCursorQuickBtn extends StatelessWidget {
  const _FreeCursorQuickBtn({
    required this.enabled,
    required this.isZh,
    required this.controller,
    required this.accentColor,
    required this.onCommit,
    required this.onNoCursor,
  });

  final bool enabled;
  final bool isZh;
  final FreeCursorController? controller;
  final Color accentColor;
  final VoidCallback onCommit;
  final VoidCallback onNoCursor;

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final isActiveListenable = controller?.isActive;

    Widget buildIconBox(bool active) {
      return ExcludeFocus(
        child: Semantics(
          button: true,
          enabled: enabled,
          label: isZh ? '自由光标' : 'Free Cursor',
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: <Type, GestureRecognizerFactory>{
              _EagerFreeCursorDragRecognizer:
                  GestureRecognizerFactoryWithHandlers<_EagerFreeCursorDragRecognizer>(
                () => _EagerFreeCursorDragRecognizer(),
                (_EagerFreeCursorDragRecognizer instance) {
                  instance
                    ..enabled = enabled
                    ..onStart = () {
                      final ctrl = controller;
                      if (ctrl == null) {
                        onNoCursor();
                        return false;
                      }
                      final started = ctrl.startDrag(
                        context: context,
                        accentColor: accentColor,
                      );
                      if (!started) {
                        onNoCursor();
                      }
                      return started;
                    }
                    ..onMove = (delta) {
                      controller?.updateDelta(delta);
                    }
                    ..onEnd = (cancelled) {
                      final committed =
                          controller?.endDrag(cancelled: cancelled) ?? false;
                      if (committed) {
                        onCommit();
                      }
                    };
                },
              ),
            },
            child: SizedBox(
              key: const Key('arc_free_cursor_btn'),
              width: 34,
              height: 34,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: active ? t.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    border: active ? Border.all(color: t.accent, width: 1.1) : null,
                  ),
                  child: Icon(
                    LucideIcons.move,
                    size: 16,
                    color: !enabled
                        ? t.textMuted.withValues(alpha: 0.45)
                        : active
                            ? t.accent
                            : t.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (isActiveListenable == null) {
      return buildIconBox(false);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: isActiveListenable,
      builder: (_, active, __) => buildIconBox(active),
    );
  }
}

class _EagerFreeCursorDragRecognizer extends OneSequenceGestureRecognizer {
  bool enabled = true;
  bool Function()? onStart;
  void Function(Offset delta)? onMove;
  void Function(bool cancelled)? onEnd;

  int? _activePointer;
  Offset? _lastGlobalPos;
  bool _dragStarted = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!enabled || _activePointer != null) return;
    super.addAllowedPointer(event);
    _activePointer = event.pointer;
    _lastGlobalPos = event.position;
    resolve(GestureDisposition.accepted);
    _dragStarted = onStart?.call() ?? false;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    if (event is PointerMoveEvent) {
      final prev = _lastGlobalPos ?? event.position;
      final delta = event.position - prev;
      _lastGlobalPos = event.position;
      if (_dragStarted) {
        onMove?.call(delta);
      }
    } else if (event is PointerUpEvent) {
      final wasDragging = _dragStarted;
      _reset();
      stopTrackingPointer(event.pointer);
      if (wasDragging) {
        onEnd?.call(false);
      }
    } else if (event is PointerCancelEvent) {
      final wasDragging = _dragStarted;
      _reset();
      stopTrackingPointer(event.pointer);
      if (wasDragging) {
        onEnd?.call(true);
      }
    }
  }

  void _reset() {
    _activePointer = null;
    _lastGlobalPos = null;
    _dragStarted = false;
  }

  @override
  void rejectGesture(int pointer) {
    if (_activePointer == pointer && _dragStarted) {
      _reset();
      onEnd?.call(true);
    }
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    final wasDragging = _dragStarted;
    _reset();
    if (wasDragging) {
      onEnd?.call(true);
    }
  }

  @override
  void dispose() {
    if (_dragStarted) {
      _reset();
      onEnd?.call(true);
    }
    super.dispose();
  }

  @override
  String get debugDescription => 'eagerFreeCursorDrag';
}

class _Sep extends StatelessWidget {
  const _Sep({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: color,
    );
  }
}

class _IconQuickBtn extends StatelessWidget {
  const _IconQuickBtn({required this.icon, required this.enabled, required this.onTap});
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    return IconButton(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 16, color: enabled ? t.textPrimary : t.textMuted.withValues(alpha: 0.45)),
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      padding: EdgeInsets.zero,
    );
  }
}

class _CategoryQuickBtn extends StatelessWidget {
  const _CategoryQuickBtn({
    required this.label,
    required this.active,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final bg = active ? t.accent : t.bgElevated;
    final fg = active
        ? t.accentText
        : enabled
            ? t.textPrimary
            : t.textMuted.withValues(alpha: 0.45);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? t.accent : t.borderSubtle,
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              active ? LucideIcons.chevronDown : LucideIcons.chevronUp,
              size: 12,
              color: fg.withValues(alpha: active ? 1.0 : 0.72),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickFormatPopoverOverlay extends StatelessWidget {
  const _QuickFormatPopoverOverlay({
    required this.link,
    required this.category,
    required this.isZh,
    required this.activeFormat,
    required this.tableRows,
    required this.tableCols,
    required this.onTableHoverChanged,
    required this.onExecuteAction,
    required this.onClose,
  });

  static const int _gridRows = 6;
  static const int _gridCols = 6;

  final LayerLink link;
  final QuickFormatCategoryMeta category;
  final bool isZh;
  final EditorFormat activeFormat;
  final int tableRows;
  final int tableCols;
  final void Function(int rows, int cols) onTableHoverChanged;
  final void Function(
    QuickFormatCommandId commandId, [
    QuickFormatOptions options,
  ]) onExecuteAction;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final screenW = MediaQuery.sizeOf(context).width;
    final panelW = math.min(screenW - 16, 400.0);

    return Positioned.fill(
      child: Stack(
        children: [
          CompositedTransformFollower(
            link: link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            offset: const Offset(0, -6),
            child: TextFieldTapRegion(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: panelW,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.bgSurface.withValues(alpha: 0.98),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.borderSubtle),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            isZh ? category.labelZh : category.labelEn,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: t.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: t.accentSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              activeFormat == EditorFormat.latex
                                  ? 'LaTeX'
                                  : 'MD',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: t.accent,
                              ),
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: onClose,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                LucideIcons.x,
                                size: 14,
                                color: t.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (category.id == QuickFormatCategoryId.tableMath) ...[
                        _buildTableGridPicker(t),
                        const SizedBox(height: 8),
                      ],
                      _buildActionsGrid(t),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableGridPicker(ArcThemeTokens t) {
    const double cellSize = 24;
    const double gap = 4;
    const double totalW = _gridCols * cellSize + (_gridCols - 1) * gap;
    const double totalH = _gridRows * cellSize + (_gridRows - 1) * gap;

    void updateFromLocal(Offset pos) {
      final col = ((pos.dx / (cellSize + gap)).floor() + 1).clamp(1, _gridCols);
      final row = ((pos.dy / (cellSize + gap)).floor() + 1).clamp(1, _gridRows);
      if (row != tableRows || col != tableCols) {
        onTableHoverChanged(row, col);
      }
    }

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: t.bgElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.borderSubtle),
      ),
      child: Column(
        children: [
          Text(
            isZh
                ? '插入 $tableRows × $tableCols 表格'
                : 'Insert $tableRows × $tableCols Table',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: t.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => updateFromLocal(d.localPosition),
            onPanUpdate: (d) => updateFromLocal(d.localPosition),
            onPanEnd: (_) => onExecuteAction(
              QuickFormatCommandId.tableGrid,
              QuickFormatOptions(rows: tableRows, cols: tableCols),
            ),
            child: SizedBox(
              width: totalW,
              height: totalH,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var r = 1; r <= _gridRows; r++)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var c = 1; c <= _gridCols; c++)
                          GestureDetector(
                            onTap: () => onExecuteAction(
                              QuickFormatCommandId.tableGrid,
                              QuickFormatOptions(rows: r, cols: c),
                            ),
                            child: Container(
                              width: cellSize,
                              height: cellSize,
                              decoration: BoxDecoration(
                                color: (r <= tableRows && c <= tableCols)
                                    ? t.accent.withValues(alpha: 0.28)
                                    : t.bgSurface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: (r <= tableRows && c <= tableCols)
                                      ? t.accent
                                      : t.borderSubtle,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionsGrid(ArcThemeTokens t) {
    final actions = category.actions;
    return LayoutBuilder(
      builder: (context, constraints) {
        const cols = 3;
        const gap = 6.0;
        final itemW = (constraints.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final action in actions)
              SizedBox(
                width: itemW,
                child: InkWell(
                  onTap: () => onExecuteAction(action.id),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: t.bgElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: t.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        if (action.shortTag != null) ...[
                          Container(
                            constraints: const BoxConstraints(minWidth: 22),
                            height: 20,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: t.textPrimary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              action.shortTag!,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: t.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            isZh ? action.labelZh : action.labelEn,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: t.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PillBtn extends StatelessWidget {
  const _PillBtn({
    this.icon,
    required this.label,
    this.active = false,
    this.primary = false,
    this.badgeCount = 0,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final bool active;
  final bool primary;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.arcTheme;
    final bg = primary
        ? t.accent
        : active
            ? t.accentSoft
            : t.bgSubtle.withValues(alpha: 0.9);
    final fg = primary
        ? t.accentText
        : active
            ? t.accent
            : t.textPrimary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? t.accent : t.borderSubtle,
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13.5, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: t.revisionColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badgeCount',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
