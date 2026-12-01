import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/device_layout.dart';
import '../models/archive_models.dart';
import '../theme/arc_theme.dart';

class ScrubberHeading {
  const ScrubberHeading({
    required this.title,
    required this.level,
    required this.ratio,
  });

  final String title;
  final int level;
  final double ratio;
}

class ScrubberMetrics {
  const ScrubberMetrics({
    required this.scrollable,
    required this.ratio,
    required this.percent,
    required this.thumbHeight,
    required this.thumbTop,
  });

  static const ScrubberMetrics empty = ScrubberMetrics(
    scrollable: false,
    ratio: 0.0,
    percent: 0,
    thumbHeight: 0.0,
    thumbTop: 0.0,
  );

  final bool scrollable;
  final double ratio;
  final int percent;
  final double thumbHeight;
  final double thumbTop;
}

/// Tracks visible section/card titles inside a scrollable subtree so
/// [TouchScrollScrubber] can display the active visible heading on scroll.
class ScrubberSectionRegistry {
  final Map<BuildContext, String> _entries = <BuildContext, String>{};

  void register(BuildContext context, String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      _entries.remove(context);
      return;
    }
    _entries[context] = trimmed;
  }

  void unregister(BuildContext context) {
    _entries.remove(context);
  }

  String? resolveVisibleHeading(BuildContext containerContext) {
    if (_entries.isEmpty || !containerContext.mounted) return null;
    final containerObj = containerContext.findRenderObject();
    if (containerObj is! RenderBox || !containerObj.attached || !containerObj.hasSize) {
      return null;
    }

    final containerTop = containerObj.localToGlobal(Offset.zero).dy;
    final threshold = containerTop + math.min(96.0, containerObj.size.height * 0.25);

    final mountedEntries = <({double top, String title})>[];
    final staleContexts = <BuildContext>[];

    for (final entry in _entries.entries) {
      final ctx = entry.key;
      if (!ctx.mounted) {
        staleContexts.add(ctx);
        continue;
      }
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      if (ro.size.width <= 0 || ro.size.height <= 0) continue;
      mountedEntries.add((top: ro.localToGlobal(Offset.zero).dy, title: entry.value));
    }

    for (final stale in staleContexts) {
      _entries.remove(stale);
    }

    if (mountedEntries.isEmpty) return null;
    mountedEntries.sort((a, b) => a.top.compareTo(b.top));

    String? matched;
    final firstTitle = mountedEntries.first.title;
    for (final item in mountedEntries) {
      if (item.top <= threshold) {
        matched = item.title;
      } else {
        break;
      }
    }
    return matched ?? firstTitle;
  }
}

class ScrubberSectionScope extends InheritedWidget {
  const ScrubberSectionScope({
    super.key,
    required this.registry,
    required super.child,
  });

  final ScrubberSectionRegistry registry;

  static ScrubberSectionRegistry? maybeOf(BuildContext context) {
    return context.getInheritedWidgetOfExactType<ScrubberSectionScope>()?.registry;
  }

  @override
  bool updateShouldNotify(ScrubberSectionScope oldWidget) => registry != oldWidget.registry;
}

/// Marks a widget (preview heading chunk, settings card, or document card)
/// with a title for [TouchScrollScrubber] to read while scrolling.
class ScrubberSectionAnchor extends StatefulWidget {
  const ScrubberSectionAnchor({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  State<ScrubberSectionAnchor> createState() => _ScrubberSectionAnchorState();
}

class _ScrubberSectionAnchorState extends State<ScrubberSectionAnchor> {
  ScrubberSectionRegistry? _registry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextRegistry = ScrubberSectionScope.maybeOf(context);
    if (_registry != nextRegistry) {
      _registry?.unregister(context);
      _registry = nextRegistry;
    }
    _registry?.register(context, widget.title);
  }

  @override
  void didUpdateWidget(covariant ScrubberSectionAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) {
      _registry?.register(context, widget.title);
    }
  }

  @override
  void deactivate() {
    _registry?.unregister(context);
    super.deactivate();
  }

  @override
  void dispose() {
    _registry?.unregister(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Wraps a scrollable subtree with [ScrubberSectionScope], hides native
/// scrollbars, and overlays a floating [TouchScrollScrubber].
class TouchScrollScrubberOverlay extends StatefulWidget {
  const TouchScrollScrubberOverlay({
    super.key,
    required this.scrollController,
    required this.scrubberSettings,
    required this.onHaptic,
    required this.child,
    this.documentText = '',
    this.fallbackTitle = '',
    this.isZh = true,
    this.enabled = true,
    this.labelResolver,
    this.resetToken,
  });

  final ScrollController scrollController;
  final ScrollScrubberSettingsModel scrubberSettings;
  final void Function(HapticPattern) onHaptic;
  final Widget child;
  final String documentText;
  final String fallbackTitle;
  final bool isZh;
  final bool enabled;
  final String? Function(double ratio, int percent)? labelResolver;
  final Object? resetToken;

  @override
  State<TouchScrollScrubberOverlay> createState() => _TouchScrollScrubberOverlayState();
}

class _TouchScrollScrubberOverlayState extends State<TouchScrollScrubberOverlay> {
  final ScrubberSectionRegistry _registry = ScrubberSectionRegistry();
  final GlobalKey _containerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return ScrubberSectionScope(
      registry: _registry,
      child: Stack(
        key: _containerKey,
        children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: widget.child,
          ),
          Positioned.fill(
            child: TouchScrollScrubber(
              scrollController: widget.scrollController,
              documentText: widget.documentText,
              fallbackTitle: widget.fallbackTitle,
              scrubberSettings: widget.scrubberSettings,
              onHaptic: widget.onHaptic,
              isZh: widget.isZh,
              enabled: widget.enabled,
              sectionRegistry: _registry,
              containerKey: _containerKey,
              labelResolver: widget.labelResolver,
              resetToken: widget.resetToken,
            ),
          ),
        ],
      ),
    );
  }
}

class TouchScrollScrubber extends StatefulWidget {
  const TouchScrollScrubber({
    super.key,
    required this.scrollController,
    required this.scrubberSettings,
    required this.onHaptic,
    this.documentText = '',
    this.fallbackTitle = '',
    this.isZh = true,
    this.enabled = true,
    this.sectionRegistry,
    this.containerKey,
    this.labelResolver,
    this.resetToken,
  });

  static const Duration fadeOutDelay = Duration(milliseconds: 2000);
  static const double minOverflowPx = 24.0;
  static const double minTrackHeightPx = 56.0;

  static final RegExp _citationRegex = RegExp(r'\[@(?:zotero|endnote):\d{3}\]');
  static final RegExp _boldRegex = RegExp(r'\*\*(.+?)\*\*');
  static final RegExp _italicRegex = RegExp(r'\*(.+?)\*');
  static final RegExp _codeRegex = RegExp(r'`([^`]+)`');
  static final RegExp _bracesRegex = RegExp(r'\{|\}');
  static final RegExp _spacesRegex = RegExp(r'\s+');
  static final RegExp _mdHeadingRegex = RegExp(r'^(#{1,6})\s+(.+?)\s*#*$');
  static final RegExp _latexHeadingRegex = RegExp(
    r'^\\(part|chapter|section|subsection|subsubsection)\*?\{([^}]+)\}',
  );
  static final RegExp _zhHeadingRegex = RegExp(
    r'^第[一二三四五六七八九十百零\d]+[章节篇部](?:\s+|[:：、.]|$)',
  );

  final ScrollController scrollController;
  final String documentText;
  final String fallbackTitle;
  final ScrollScrubberSettingsModel scrubberSettings;
  final void Function(HapticPattern) onHaptic;
  final bool isZh;
  final bool enabled;
  final ScrubberSectionRegistry? sectionRegistry;
  final GlobalKey? containerKey;
  final String? Function(double ratio, int percent)? labelResolver;
  final Object? resetToken;

  static ScrollScrubberShape resolveShape(MobileThemeId theme, ScrollScrubberShape override) {
    if (override != ScrollScrubberShape.auto) return override;
    switch (theme) {
      case MobileThemeId.m3Expressive:
        return ScrollScrubberShape.m3Burst;
      case MobileThemeId.light:
      case MobileThemeId.paper:
        return ScrollScrubberShape.squircle;
      case MobileThemeId.dark:
        return ScrollScrubberShape.orb;
    }
  }

  static String cleanHeadingTitle(String raw) {
    return raw
        .replaceAll(_citationRegex, '')
        .replaceAllMapped(_boldRegex, (m) => m.group(1)!)
        .replaceAllMapped(_italicRegex, (m) => m.group(1)!)
        .replaceAllMapped(_codeRegex, (m) => m.group(1)!)
        .replaceAll(_bracesRegex, '')
        .replaceAll(_spacesRegex, ' ')
        .trim();
  }

  static List<ScrubberHeading> extractHeadings(String text) {
    if (text.isEmpty) return const [];
    final lines = text.split(RegExp(r'\r?\n'));
    final totalLines = lines.length;
    final out = <ScrubberHeading>[];
    var inCodeFence = false;

    for (var i = 0; i < totalLines; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      if (line.startsWith('```')) {
        inCodeFence = !inCodeFence;
        continue;
      }
      if (inCodeFence) continue;

      final ratio = totalLines <= 1 ? 0.0 : i / (totalLines - 1);

      final md = _mdHeadingRegex.firstMatch(line);
      if (md != null) {
        final title = cleanHeadingTitle(md.group(2)!);
        if (title.isNotEmpty) {
          out.add(ScrubberHeading(title: title, level: md.group(1)!.length, ratio: ratio));
        }
        continue;
      }

      final tex = _latexHeadingRegex.firstMatch(line);
      if (tex != null) {
        final cmd = tex.group(1)!;
        final level = switch (cmd) {
          'part' || 'chapter' => 1,
          'section' => 2,
          'subsection' => 3,
          _ => 4,
        };
        final title = cleanHeadingTitle(tex.group(2)!);
        if (title.isNotEmpty) {
          out.add(ScrubberHeading(title: title, level: level, ratio: ratio));
        }
        continue;
      }

      if (line.length <= 48 && _zhHeadingRegex.hasMatch(line)) {
        final title = cleanHeadingTitle(line);
        if (title.isNotEmpty) {
          out.add(ScrubberHeading(title: title, level: 2, ratio: ratio));
        }
      }
    }

    return out;
  }

  static ScrubberHeading? resolveHeadingAtRatio(List<ScrubberHeading> headings, double ratio) {
    if (headings.isEmpty) return null;
    ScrubberHeading? active;
    for (final h in headings) {
      if (h.ratio <= ratio + 0.015) {
        active = h;
      } else {
        break;
      }
    }
    if (active == null && headings.first.ratio < 0.08) {
      return headings.first;
    }
    return active;
  }

  static ScrubberMetrics computeMetrics({
    required double scrollOffset,
    required double maxScrollExtent,
    required double viewportExtent,
    required double trackHeight,
    double minThumbHeight = 40.0,
  }) {
    if (maxScrollExtent <= minOverflowPx || viewportExtent <= 0 || trackHeight < minTrackHeightPx) {
      return ScrubberMetrics.empty;
    }
    final ratio = (scrollOffset / maxScrollExtent).clamp(0.0, 1.0);
    final thumbHeight = math.min(minThumbHeight, trackHeight);
    final usableSpan = math.max(0.0, trackHeight - thumbHeight);
    final thumbTop = usableSpan * ratio;
    return ScrubberMetrics(
      scrollable: true,
      ratio: ratio,
      percent: (ratio * 100).round(),
      thumbHeight: thumbHeight,
      thumbTop: thumbTop,
    );
  }

  static double computeRatioFromPointerY({
    required double pointerY,
    required double trackTop,
    required double trackHeight,
    required double thumbHeight,
    required double grabOffset,
  }) {
    final usableSpan = math.max(1.0, trackHeight - thumbHeight);
    return ((pointerY - trackTop - grabOffset) / usableSpan).clamp(0.0, 1.0);
  }

  @override
  State<TouchScrollScrubber> createState() => _TouchScrollScrubberState();
}

class _TouchScrollScrubberState extends State<TouchScrollScrubber> {
  final GlobalKey _hostKey = GlobalKey();
  final GlobalKey _handleHitKey = GlobalKey();

  Timer? _hideTimer;
  bool _globalRouteRegistered = false;
  bool _postFrameLabelPending = false;
  late List<ScrubberHeading> _cachedHeadings;

  bool _visible = false;
  bool _dragging = false;
  double _ratio = 0.0;
  int _percent = 0;
  String _headingLabel = '';
  double? _lastScrollOffset;
  String? _lastHeadingTitle;

  double _dragTrackGlobalTop = 0.0;
  double _dragTrackHeight = 0.0;
  double _dragThumbHeight = 40.0;
  double _dragGrabOffset = 20.0;
  double? _dragDownGlobalY;
  String? _hitEdge;

  @override
  void initState() {
    super.initState();
    _cachedHeadings = TouchScrollScrubber.extractHeadings(widget.documentText);
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant TouchScrollScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.documentText != widget.documentText) {
      _cachedHeadings = TouchScrollScrubber.extractHeadings(widget.documentText);
    }
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
      _lastScrollOffset = null;
      _dismissNow();
    }
    if (!widget.enabled && oldWidget.enabled) {
      _lastScrollOffset = null;
      _dismissNow();
    } else if (oldWidget.resetToken != widget.resetToken) {
      _lastScrollOffset = null;
      _dismissNow();
    }
  }

  @override
  void dispose() {
    _clearHideTimer();
    _removeGlobalRoute();
    widget.scrollController.removeListener(_onScroll);
    super.dispose();
  }

  void _clearHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _scheduleHide() {
    _clearHideTimer();
    _hideTimer = Timer(TouchScrollScrubber.fadeOutDelay, () {
      if (!mounted || _dragging) return;
      _removeGlobalRoute();
      if (_visible) {
        setState(() {
          _visible = false;
          _dragging = false;
        });
      }
    });
  }

  void _ensureGlobalRoute() {
    if (_globalRouteRegistered) return;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handleGlobalPointerEvent);
    _globalRouteRegistered = true;
  }

  void _removeGlobalRoute() {
    if (!_globalRouteRegistered) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handleGlobalPointerEvent);
    _globalRouteRegistered = false;
  }

  void _handleGlobalPointerEvent(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    if (!mounted || !_visible || _dragging) return;

    final hitRo = _handleHitKey.currentContext?.findRenderObject();
    if (hitRo is RenderBox && hitRo.attached && hitRo.hasSize) {
      final local = hitRo.globalToLocal(event.position);
      if (hitRo.paintBounds.contains(local)) {
        return;
      }
    }
    _dismissNow();
  }

  void _dismissNow() {
    _clearHideTimer();
    _removeGlobalRoute();
    _dragDownGlobalY = null;
    if (mounted && (_visible || _dragging)) {
      setState(() {
        _visible = false;
        _dragging = false;
      });
    }
  }

  String _resolveLabel(double ratio, int percent) {
    final custom = widget.labelResolver?.call(ratio, percent)?.trim();
    if (custom != null && custom.isNotEmpty) return custom;

    final containerCtx = widget.containerKey?.currentContext ?? _hostKey.currentContext;
    if (containerCtx != null) {
      final scopeRegistry = widget.sectionRegistry ?? ScrubberSectionScope.maybeOf(containerCtx);
      final visibleHeading = scopeRegistry?.resolveVisibleHeading(containerCtx);
      if (visibleHeading != null && visibleHeading.isNotEmpty) {
        return visibleHeading;
      }
    }

    final textHeading = TouchScrollScrubber.resolveHeadingAtRatio(_cachedHeadings, ratio);
    if (textHeading != null && textHeading.title.isNotEmpty) {
      return textHeading.title;
    }

    final fallback = widget.fallbackTitle.trim();
    if (fallback.isNotEmpty) return fallback;

    return widget.isZh ? '正文 $percent%' : 'Body $percent%';
  }

  void _onScroll() {
    if (!mounted || !widget.enabled) return;
    if (widget.scrollController.positions.length != 1) return;

    final pos = widget.scrollController.position;
    final currentOffset = pos.pixels;
    final prevOffset = _lastScrollOffset;
    _lastScrollOffset = currentOffset;

    if (_dragging) return;

    if (prevOffset != null) {
      if ((currentOffset - prevOffset).abs() < 0.5) return;
    } else if (currentOffset == 0.0) {
      return;
    }

    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= TouchScrollScrubber.minOverflowPx || pos.viewportDimension <= 0) {
      if (_visible) _dismissNow();
      return;
    }

    final nextRatio = (currentOffset / maxExtent).clamp(0.0, 1.0);
    final nextPercent = (nextRatio * 100).round();
    final nextLabel = _resolveLabel(nextRatio, nextPercent);
    _lastHeadingTitle = nextLabel;

    _ensureGlobalRoute();
    setState(() {
      _visible = true;
      _dragging = false;
      _ratio = nextRatio;
      _percent = nextPercent;
      _headingLabel = nextLabel;
    });
    _schedulePostFrameLabelRefresh();
    _scheduleHide();
  }

  void _schedulePostFrameLabelRefresh() {
    if (_postFrameLabelPending) return;
    if (widget.sectionRegistry == null && widget.labelResolver == null) return;
    _postFrameLabelPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameLabelPending = false;
      if (!mounted || !_visible) return;
      final refreshed = _resolveLabel(_ratio, _percent);
      if (refreshed.isNotEmpty && refreshed != _headingLabel) {
        _lastHeadingTitle = refreshed;
        setState(() => _headingLabel = refreshed);
      }
    });
  }

  void _startDrag(
    DragStartDetails details,
    double padY,
    double trackHeight,
    double thumbHeight,
  ) {
    if (!widget.enabled || widget.scrollController.positions.length != 1) return;
    final hostRo = _hostKey.currentContext?.findRenderObject();
    if (hostRo is! RenderBox || !hostRo.attached) return;

    _clearHideTimer();
    _ensureGlobalRoute();

    final pos = widget.scrollController.position;
    final maxExtent = pos.maxScrollExtent;
    final liveRatio = maxExtent > 0 ? (pos.pixels / maxExtent).clamp(0.0, 1.0) : 0.0;
    final usableSpan = math.max(0.0, trackHeight - thumbHeight);
    final liveThumbTop = usableSpan * liveRatio;

    final hostGlobalTop = hostRo.localToGlobal(Offset.zero).dy;
    final trackGlobalTop = hostGlobalTop + padY;
    final anchorDownY = _dragDownGlobalY ?? details.globalPosition.dy;
    final grabOffset = (anchorDownY - trackGlobalTop - liveThumbTop).clamp(-6.0, thumbHeight + 6.0);
    _dragDownGlobalY = null;

    _dragTrackGlobalTop = trackGlobalTop;
    _dragTrackHeight = trackHeight;
    _dragThumbHeight = thumbHeight;
    _dragGrabOffset = grabOffset;
    _hitEdge = null;

    widget.onHaptic(HapticPattern.light);

    final percent = (liveRatio * 100).round();
    final label = _resolveLabel(liveRatio, percent);
    _lastHeadingTitle = label;

    setState(() {
      _visible = true;
      _dragging = true;
      _ratio = liveRatio;
      _percent = percent;
      _headingLabel = label;
    });
  }

  void _updateDrag(DragUpdateDetails details) {
    if (!_dragging || widget.scrollController.positions.length != 1) return;

    final nextRatio = TouchScrollScrubber.computeRatioFromPointerY(
      pointerY: details.globalPosition.dy,
      trackTop: _dragTrackGlobalTop,
      trackHeight: _dragTrackHeight,
      thumbHeight: _dragThumbHeight,
      grabOffset: _dragGrabOffset,
    );

    final pos = widget.scrollController.position;
    final maxExtent = pos.maxScrollExtent;
    final targetOffset = nextRatio * maxExtent;
    _lastScrollOffset = targetOffset;
    widget.scrollController.jumpTo(targetOffset);

    final nextPercent = (nextRatio * 100).round();
    final nextLabel = _resolveLabel(nextRatio, nextPercent);
    if (nextLabel.isNotEmpty && nextLabel != _lastHeadingTitle) {
      _lastHeadingTitle = nextLabel;
      widget.onHaptic(HapticPattern.selection);
    }

    if (nextRatio <= 0.002) {
      if (_hitEdge != 'top') {
        _hitEdge = 'top';
        widget.onHaptic(HapticPattern.selection);
      }
    } else if (nextRatio >= 0.998) {
      if (_hitEdge != 'bottom') {
        _hitEdge = 'bottom';
        widget.onHaptic(HapticPattern.selection);
      }
    } else {
      _hitEdge = null;
    }

    setState(() {
      _visible = true;
      _dragging = true;
      _ratio = nextRatio;
      _percent = nextPercent;
      _headingLabel = nextLabel;
    });
    _schedulePostFrameLabelRefresh();
  }

  void _finishDrag() {
    _dragDownGlobalY = null;
    if (!_dragging) return;
    setState(() => _dragging = false);
    _scheduleHide();
  }

  void _cancelDrag() {
    _dragDownGlobalY = null;
    if (_dragging) {
      setState(() => _dragging = false);
    }
    if (_visible) {
      _scheduleHide();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();

    final t = context.arcTheme;
    final layout = DeviceLayoutInfo.fromContext(context);
    final handleSize = widget.scrubberSettings.size.toDouble().clamp(28.0, 60.0);
    final shape = TouchScrollScrubber.resolveShape(t.themeId, widget.scrubberSettings.shape);
    final isM3Shape = shape == ScrollScrubberShape.m3Burst || shape == ScrollScrubberShape.m3Clover;
    final rotationDeg = isM3Shape ? _ratio * 90.0 : 0.0;

    return LayoutBuilder(
      key: _hostKey,
      builder: (context, constraints) {
        final hostH = constraints.maxHeight;
        if (!hostH.isFinite || hostH <= 0) return const SizedBox.shrink();

        final padY = math.max(
          layout.scrubberVerticalInset,
          math.min(18.0, math.max(8.0, hostH * 0.055)),
        );
        final trackHeight = hostH - padY * 2;
        if (trackHeight < TouchScrollScrubber.minTrackHeightPx) {
          return const SizedBox.shrink();
        }

        final thumbHeight = math.min(handleSize, trackHeight);
        final usableSpan = math.max(0.0, trackHeight - thumbHeight);
        final thumbTop = usableSpan * _ratio;
        final anchorTop = padY + thumbTop;
        final rightInset = math.max(0.0, layout.scrubberRightInset - 2.0);
        final displayTitle = _headingLabel.isNotEmpty
            ? _headingLabel
            : (widget.isZh ? '位置 $_percent%' : 'Position $_percent%');

        final fadeDuration = _visible
            ? const Duration(milliseconds: 160)
            : const Duration(milliseconds: 360);
        final slideDuration = _visible
            ? const Duration(milliseconds: 200)
            : const Duration(milliseconds: 360);
        final fadeCurve = _visible ? Curves.easeOut : const Cubic(0.22, 1.0, 0.36, 1.0);
        final slideCurve = const Cubic(0.22, 1.0, 0.36, 1.0);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: rightInset,
              top: anchorTop - 6.0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _visible ? 1.0 : 0.0,
                      duration: fadeDuration,
                      curve: fadeCurve,
                      child: AnimatedSlide(
                        offset: _visible ? Offset.zero : const Offset(0.12, 0.0),
                        duration: slideDuration,
                        curve: slideCurve,
                        child: ScrubberLabelPill(
                          title: displayTitle,
                          percent: _percent,
                          theme: t,
                          maxWidth: math.min(216.0, constraints.maxWidth * 0.56),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IgnorePointer(
                    ignoring: !_visible,
                    child: AnimatedOpacity(
                      opacity: _visible ? 1.0 : 0.0,
                      duration: fadeDuration,
                      curve: fadeCurve,
                      child: AnimatedSlide(
                        offset: _visible ? Offset.zero : const Offset(0.25, 0.0),
                        duration: slideDuration,
                        curve: slideCurve,
                        child: AnimatedScale(
                          scale: _visible ? (_dragging ? 1.10 : 1.0) : 0.92,
                          duration: const Duration(milliseconds: 160),
                          curve: slideCurve,
                          child: GestureDetector(
                            key: _handleHitKey,
                            behavior: HitTestBehavior.opaque,
                            dragStartBehavior: DragStartBehavior.down,
                            onVerticalDragDown: (d) {
                              _dragDownGlobalY = d.globalPosition.dy;
                              _clearHideTimer();
                              _ensureGlobalRoute();
                            },
                            onVerticalDragStart: (d) =>
                                _startDrag(d, padY, trackHeight, thumbHeight),
                            onVerticalDragUpdate: _updateDrag,
                            onVerticalDragEnd: (_) => _finishDrag(),
                            onVerticalDragCancel: _cancelDrag,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(6, 6, 2, 6),
                              child: ScrubberHandleGlyph(
                                shape: shape,
                                size: handleSize,
                                theme: t,
                                dragging: _dragging,
                                rotationDeg: rotationDeg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class ScrubberLabelPill extends StatelessWidget {
  const ScrubberLabelPill({
    super.key,
    required this.title,
    required this.percent,
    required this.theme,
    this.maxWidth = 216.0,
  });

  final String title;
  final int percent;
  final ArcThemeTokens theme;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius;
    final Color bgColor;
    final Color borderColor;
    final Color textColor;
    final Color pctBg;
    final Color pctText;

    switch (theme.themeId) {
      case MobileThemeId.light:
        radius = BorderRadius.circular(999);
        bgColor = Colors.white.withValues(alpha: 0.94);
        borderColor = const Color(0xFF3B5BDB).withValues(alpha: 0.24);
        textColor = const Color(0xFF141824);
        pctBg = theme.accentSoft;
        pctText = theme.accent;
      case MobileThemeId.dark:
        radius = BorderRadius.circular(999);
        bgColor = const Color(0xFF141B26).withValues(alpha: 0.92);
        borderColor = const Color(0xFF60A5FA).withValues(alpha: 0.38);
        textColor = const Color(0xFFE6EDF7);
        pctBg = theme.accentSoft;
        pctText = theme.accent;
      case MobileThemeId.paper:
        radius = BorderRadius.circular(10);
        bgColor = const Color(0xFFFFFDF7);
        borderColor = const Color(0xFFC5B89D);
        textColor = const Color(0xFF2C251B);
        pctBg = theme.accentSoft;
        pctText = theme.accent;
      case MobileThemeId.m3Expressive:
        radius = BorderRadius.circular(16);
        bgColor = theme.accentSoft;
        borderColor = theme.accent.withValues(alpha: 0.34);
        textColor = theme.textPrimary;
        pctBg = theme.accent;
        pctText = theme.accentText;
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: radius,
          border: Border.all(color: borderColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: theme.isDark ? 0.36 : 0.12),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                  color: textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: pctBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$percent%',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: pctText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ScrubberHandleGlyph extends StatelessWidget {
  const ScrubberHandleGlyph({
    super.key,
    required this.shape,
    required this.size,
    required this.theme,
    this.dragging = false,
    this.rotationDeg = 0.0,
  });

  final ScrollScrubberShape shape;
  final double size;
  final ArcThemeTokens theme;
  final bool dragging;
  final double rotationDeg;

  @override
  Widget build(BuildContext context) {
    final resolvedShape =
        shape == ScrollScrubberShape.auto ? TouchScrollScrubber.resolveShape(theme.themeId, shape) : shape;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ScrubberGlyphPainter(
          shape: resolvedShape,
          theme: theme,
          dragging: dragging,
          rotationDeg: rotationDeg,
        ),
      ),
    );
  }
}

class _ScrubberGlyphPainter extends CustomPainter {
  const _ScrubberGlyphPainter({
    required this.shape,
    required this.theme,
    required this.dragging,
    required this.rotationDeg,
  });

  final ScrollScrubberShape shape;
  final ArcThemeTokens theme;
  final bool dragging;
  final double rotationDeg;

  (List<Color> colors, Color iconColor, Color borderColor) _palette() {
    switch (theme.themeId) {
      case MobileThemeId.light:
        return (
          const [Color(0xFF3B5BDB), Color(0xFF5C7CFA)],
          Colors.white,
          Colors.white.withValues(alpha: 0.56),
        );
      case MobileThemeId.dark:
        return (
          const [Color(0xFF60A5FA), Color(0xFF818CF8), Color(0xFF38BDF8)],
          const Color(0xFF061326),
          const Color(0xFFBAE6FD).withValues(alpha: 0.45),
        );
      case MobileThemeId.paper:
        return (
          const [Color(0xFFA66F38), Color(0xFF8C5A2B), Color(0xFF72451D)],
          const Color(0xFFFFFDF7),
          const Color(0xFFFFF8E8).withValues(alpha: 0.48),
        );
      case MobileThemeId.m3Expressive:
        final end = Color.lerp(theme.accent, const Color(0xFFA855F7), 0.32) ?? theme.accent;
        return (
          [theme.accent, end],
          theme.accentText,
          theme.accentSoft.withValues(alpha: 0.7),
        );
    }
  }

  Path _buildScallopPath(Offset center, double halfSize, int lobes, double baseScale, double ampScale) {
    const steps = 96;
    final path = Path();
    final rotRad = rotationDeg * math.pi / 180.0;
    for (var i = 0; i <= steps; i++) {
      final theta = (i / steps) * math.pi * 2;
      final rad = halfSize * (baseScale + ampScale * math.cos(lobes * theta));
      final angle = theta + rotRad;
      final x = center.dx + rad * math.cos(angle);
      final y = center.dy + rad * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Offset.zero & size;
    final (gradientColors, iconColor, borderColor) = _palette();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: gradientColors,
      ).createShader(rect);

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = dragging ? 1.5 : 1.0
      ..color = borderColor;

    final shadowColor = theme.accent.withValues(alpha: dragging ? 0.48 : 0.34);

    if (shape == ScrollScrubberShape.m3Clover || shape == ScrollScrubberShape.m3Burst) {
      final lobes = shape == ScrollScrubberShape.m3Clover ? 4 : 8;
      final baseScale = shape == ScrollScrubberShape.m3Clover ? 0.78 : 0.81;
      final ampScale = shape == ScrollScrubberShape.m3Clover ? 0.17 : 0.124;
      final path = _buildScallopPath(center, size.width / 2, lobes, baseScale, ampScale);
      canvas.drawShadow(path, shadowColor, dragging ? 9 : 6, true);
      canvas.drawPath(path, fillPaint);
    } else if (shape == ScrollScrubberShape.squircle) {
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(size.width * 0.30));
      final path = Path()..addRRect(rr);
      canvas.drawShadow(path, shadowColor, dragging ? 9 : 6, true);
      canvas.drawRRect(rr, fillPaint);
      canvas.drawRRect(rr, borderPaint);
    } else {
      final path = Path()..addOval(rect);
      canvas.drawShadow(path, shadowColor, dragging ? 9 : 6, true);
      canvas.drawOval(rect, fillPaint);
      canvas.drawOval(rect, borderPaint);
    }

    // Upright double-chevron grip (matching SVG M8 9l4-4 4 4 & M8 15l4 4 4-4)
    final iconSize = (size.width * 0.44).clamp(13.0, 24.0);
    final s = iconSize / 24.0;
    final origin = Offset(center.dx - iconSize / 2, center.dy - iconSize / 2);
    final chevronPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.35 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = iconColor;

    final upChevron = Path()
      ..moveTo(origin.dx + 8 * s, origin.dy + 9 * s)
      ..lineTo(origin.dx + 12 * s, origin.dy + 5 * s)
      ..lineTo(origin.dx + 16 * s, origin.dy + 9 * s);
    final downChevron = Path()
      ..moveTo(origin.dx + 8 * s, origin.dy + 15 * s)
      ..lineTo(origin.dx + 12 * s, origin.dy + 19 * s)
      ..lineTo(origin.dx + 16 * s, origin.dy + 15 * s);

    canvas.drawPath(upChevron, chevronPaint);
    canvas.drawPath(downChevron, chevronPaint);
  }

  @override
  bool shouldRepaint(covariant _ScrubberGlyphPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.theme.themeId != theme.themeId ||
      oldDelegate.theme.accent != theme.accent ||
      oldDelegate.dragging != dragging ||
      (oldDelegate.rotationDeg - rotationDeg).abs() > 0.1;
}
