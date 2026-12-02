import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

const String kFreeCursorNoCaretToastZh = '请先点击上方任意文字';
const String kFreeCursorNoCaretToastEn = 'Tap any text above first';

class FreeCursorBounds {
  const FreeCursorBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
}

class FreeCursorVisualState {
  const FreeCursorVisualState({
    required this.x,
    required this.y,
    required this.height,
    required this.color,
  });

  final double x;
  final double y;
  final double height;
  final Color color;

  FreeCursorVisualState copyWith({
    double? x,
    double? y,
    double? height,
    Color? color,
  }) {
    return FreeCursorVisualState(
      x: x ?? this.x,
      y: y ?? this.y,
      height: height ?? this.height,
      color: color ?? this.color,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FreeCursorVisualState &&
          x == other.x &&
          y == other.y &&
          height == other.height &&
          color == other.color;

  @override
  int get hashCode => Object.hash(x, y, height, color);
}

class FreeCursorSessionSnapshot {
  const FreeCursorSessionSnapshot({
    required this.initialX,
    required this.initialY,
    required this.caretHeight,
    required this.bounds,
    required this.hadSelection,
    required this.accentColor,
    this.scrollController,
  });

  final double initialX;
  final double initialY;
  final double caretHeight;
  final FreeCursorBounds bounds;
  final bool hadSelection;
  final Color accentColor;
  final ScrollController? scrollController;
}

class FreeCursorAutoScrollConfig {
  const FreeCursorAutoScrollConfig({
    this.edgeZonePx = 36.0,
    this.minEdgeSpeed = 90.0,
    this.maxBaseEdgeSpeed = 420.0,
    this.vxDeadzone = 45.0,
    this.vxBoostGain = 1.15,
    this.maxScrollSpeed = 1600.0,
    this.vxRiseTauSeconds = 0.06,
    this.vxDecayTauSeconds = 0.11,
    this.vxInstantCap = 3000.0,
  });

  final double edgeZonePx;
  final double minEdgeSpeed;
  final double maxBaseEdgeSpeed;
  final double vxDeadzone;
  final double vxBoostGain;
  final double maxScrollSpeed;
  final double vxRiseTauSeconds;
  final double vxDecayTauSeconds;
  final double vxInstantCap;
}

const FreeCursorAutoScrollConfig kDefaultFreeCursorAutoScrollConfig =
    FreeCursorAutoScrollConfig();

const double kFreeCursorMaxScrollSpeedMin = 400.0;
const double kFreeCursorMaxScrollSpeedMax = 4000.0;

double normalizeFreeCursorMaxScrollSpeed(double? value) {
  if (value == null || !value.isFinite) {
    return kDefaultFreeCursorAutoScrollConfig.maxScrollSpeed;
  }
  return value
      .clamp(kFreeCursorMaxScrollSpeedMin, kFreeCursorMaxScrollSpeedMax)
      .roundToDouble();
}

class FreeCursorEdgeZone {
  const FreeCursorEdgeZone({
    required this.direction,
    required this.proximity,
    required this.distanceToEdge,
  });

  /// -1 = scroll up (top edge), 0 = neutral, 1 = scroll down (bottom edge).
  final int direction;
  final double proximity;
  final double distanceToEdge;
}

class FreeCursorScrollVelocity {
  const FreeCursorScrollVelocity({
    required this.direction,
    required this.proximity,
    required this.baseSpeed,
    required this.boostSpeed,
    required this.speed,
    required this.signedSpeed,
  });

  final int direction;
  final double proximity;
  final double baseSpeed;
  final double boostSpeed;
  final double speed;
  final double signedSpeed;
}

class FreeCursorParagraphRect {
  const FreeCursorParagraphRect({
    required this.paraStart,
    required this.top,
    required this.bottom,
  });

  final int paraStart;
  final double top;
  final double bottom;
}

/// Resolve which paragraph in split-review mode should receive the dropped free cursor.
/// Prefers an exact vertical hit [top, bottom]; otherwise picks the nearest paragraph vertically.
int? resolveFreeCursorParagraphStart(
  List<FreeCursorParagraphRect> paragraphs,
  double globalY,
) {
  if (!globalY.isFinite || paragraphs.isEmpty) {
    return null;
  }
  int? bestParaStart;
  double bestDist = double.infinity;
  for (final p in paragraphs) {
    if (!p.top.isFinite || !p.bottom.isFinite) continue;
    if (globalY >= p.top && globalY <= p.bottom) {
      return p.paraStart;
    }
    final dist = globalY < p.top ? p.top - globalY : globalY - p.bottom;
    if (dist < bestDist) {
      bestDist = dist;
      bestParaStart = p.paraStart;
    }
  }
  return bestParaStart;
}

class FreeCursorScrollStep {
  const FreeCursorScrollStep({
    required this.nextScrollOffset,
    required this.delta,
    required this.reachedBoundary,
  });

  final double nextScrollOffset;
  final double delta;
  final bool reachedBoundary;
}

bool resolveFreeCursorDisabled({
  required bool readOnly,
  required bool inReviewMode,
  required bool splitPreview,
  bool isOfficePreview = false,
}) {
  return readOnly || (!inReviewMode && (splitPreview || isOfficePreview));
}

bool isCaretVisibleInBounds({
  required double caretTop,
  required double caretBottom,
  required FreeCursorBounds bounds,
}) {
  if (!caretTop.isFinite ||
      !caretBottom.isFinite ||
      !bounds.left.isFinite ||
      !bounds.top.isFinite ||
      !bounds.right.isFinite ||
      !bounds.bottom.isFinite) {
    return false;
  }
  if (bounds.right <= bounds.left || bounds.bottom <= bounds.top) {
    return false;
  }
  return caretBottom >= bounds.top && caretTop <= bounds.bottom;
}

Offset clampFreeCursorPoint({
  required Offset point,
  required FreeCursorBounds bounds,
  required double caretHeight,
}) {
  final safeHeight = caretHeight.isFinite ? math.max(0.0, caretHeight) : 0.0;
  final maxX = math.max(bounds.left, bounds.right);
  final maxY = math.max(bounds.top, bounds.bottom - safeHeight);
  return Offset(
    point.dx.clamp(bounds.left, maxX).toDouble(),
    point.dy.clamp(bounds.top, maxY).toDouble(),
  );
}

Offset applyFreeCursorDelta({
  required Offset current,
  required Offset delta,
  required FreeCursorBounds bounds,
  required double caretHeight,
}) {
  return clampFreeCursorPoint(
    point: current + delta,
    bounds: bounds,
    caretHeight: caretHeight,
  );
}

FreeCursorEdgeZone detectFreeCursorEdgeZone({
  required double cursorY,
  required double caretHeight,
  required FreeCursorBounds bounds,
  double edgeZonePx = 36.0,
}) {
  if (!cursorY.isFinite ||
      !caretHeight.isFinite ||
      !bounds.top.isFinite ||
      !bounds.bottom.isFinite ||
      !edgeZonePx.isFinite ||
      edgeZonePx <= 0 ||
      bounds.bottom <= bounds.top) {
    return const FreeCursorEdgeZone(
      direction: 0,
      proximity: 0,
      distanceToEdge: double.infinity,
    );
  }

  final safeHeight = math.max(0.0, caretHeight);
  final maxY = bounds.bottom - safeHeight;
  if (maxY <= bounds.top) {
    return const FreeCursorEdgeZone(
      direction: 0,
      proximity: 0,
      distanceToEdge: double.infinity,
    );
  }

  final effectiveZone = math.min(edgeZonePx, (maxY - bounds.top) * 0.5);
  if (effectiveZone <= 0) {
    return const FreeCursorEdgeZone(
      direction: 0,
      proximity: 0,
      distanceToEdge: double.infinity,
    );
  }

  final distTop = cursorY - bounds.top;
  final distBottom = maxY - cursorY;

  if (distTop <= effectiveZone && distTop <= distBottom) {
    final clampedDist = math.max(0.0, distTop);
    final proximity = (1.0 - clampedDist / effectiveZone).clamp(0.0, 1.0).toDouble();
    return FreeCursorEdgeZone(
      direction: -1,
      proximity: proximity,
      distanceToEdge: clampedDist,
    );
  }

  if (distBottom <= effectiveZone) {
    final clampedDist = math.max(0.0, distBottom);
    final proximity = (1.0 - clampedDist / effectiveZone).clamp(0.0, 1.0).toDouble();
    return FreeCursorEdgeZone(
      direction: 1,
      proximity: proximity,
      distanceToEdge: clampedDist,
    );
  }

  return const FreeCursorEdgeZone(
    direction: 0,
    proximity: 0,
    distanceToEdge: double.infinity,
  );
}

double smoothFreeCursorHorizontalSpeed({
  required double prevSmoothedVx,
  required double rawAbsVx,
  required double dtSeconds,
  FreeCursorAutoScrollConfig config = kDefaultFreeCursorAutoScrollConfig,
}) {
  final safePrev =
      prevSmoothedVx.isFinite && prevSmoothedVx > 0 ? prevSmoothedVx : 0.0;
  if (!dtSeconds.isFinite || dtSeconds <= 0) {
    return safePrev;
  }

  final dt = math.min(0.1, dtSeconds);
  final clampedRaw = rawAbsVx.isFinite
      ? math.min(config.vxInstantCap, math.max(0.0, rawAbsVx.abs()))
      : 0.0;
  final targetVx = clampedRaw <= config.vxDeadzone
      ? 0.0
      : clampedRaw - config.vxDeadzone;
  final tau =
      targetVx > safePrev ? config.vxRiseTauSeconds : config.vxDecayTauSeconds;
  final alpha = tau <= 0 ? 1.0 : 1.0 - math.exp(-dt / tau);
  final next = safePrev + (targetVx - safePrev) * alpha;
  if (targetVx == 0.0 && next < 0.5) {
    return 0.0;
  }
  return next;
}

FreeCursorScrollVelocity computeFreeCursorAutoScrollSpeed({
  required double cursorY,
  required double caretHeight,
  required FreeCursorBounds bounds,
  required double smoothedAbsVx,
  FreeCursorAutoScrollConfig config = kDefaultFreeCursorAutoScrollConfig,
}) {
  final edge = detectFreeCursorEdgeZone(
    cursorY: cursorY,
    caretHeight: caretHeight,
    bounds: bounds,
    edgeZonePx: config.edgeZonePx,
  );
  if (edge.direction == 0) {
    return const FreeCursorScrollVelocity(
      direction: 0,
      proximity: 0,
      baseSpeed: 0,
      boostSpeed: 0,
      speed: 0,
      signedSpeed: 0,
    );
  }

  final baseSpeed = config.minEdgeSpeed +
      (config.maxBaseEdgeSpeed - config.minEdgeSpeed) *
          edge.proximity *
          edge.proximity;
  final safeVx = smoothedAbsVx.isFinite ? math.max(0.0, smoothedAbsVx) : 0.0;
  final boostSpeed = safeVx * config.vxBoostGain;
  final speed = math.min(
    config.maxScrollSpeed,
    math.max(0.0, baseSpeed + boostSpeed),
  );
  return FreeCursorScrollVelocity(
    direction: edge.direction,
    proximity: edge.proximity,
    baseSpeed: baseSpeed,
    boostSpeed: boostSpeed,
    speed: speed,
    signedSpeed: edge.direction * speed,
  );
}

FreeCursorScrollStep computeFreeCursorScrollStep({
  required double currentScrollOffset,
  required double minScrollOffset,
  required double maxScrollOffset,
  required double signedSpeed,
  required double dtSeconds,
}) {
  final safeMin = minScrollOffset.isFinite ? minScrollOffset : 0.0;
  final safeMax = maxScrollOffset.isFinite
      ? math.max(safeMin, maxScrollOffset)
      : safeMin;
  final rawCurrent =
      currentScrollOffset.isFinite ? currentScrollOffset : safeMin;
  final clampedCurrent = rawCurrent.clamp(safeMin, safeMax).toDouble();

  if (!signedSpeed.isFinite ||
      signedSpeed == 0.0 ||
      !dtSeconds.isFinite ||
      dtSeconds <= 0.0) {
    return FreeCursorScrollStep(
      nextScrollOffset: clampedCurrent,
      delta: 0.0,
      reachedBoundary: false,
    );
  }

  if ((signedSpeed < 0 && clampedCurrent <= safeMin) ||
      (signedSpeed > 0 && clampedCurrent >= safeMax)) {
    return FreeCursorScrollStep(
      nextScrollOffset: signedSpeed < 0 ? safeMin : safeMax,
      delta: 0.0,
      reachedBoundary: true,
    );
  }

  final next = (clampedCurrent + signedSpeed * dtSeconds)
      .clamp(safeMin, safeMax)
      .toDouble();
  final delta = next - clampedCurrent;
  final reachedBoundary =
      (signedSpeed < 0 && next <= safeMin) || (signedSpeed > 0 && next >= safeMax);

  return FreeCursorScrollStep(
    nextScrollOffset: next,
    delta: delta,
    reachedBoundary: reachedBoundary,
  );
}

abstract class FreeCursorTarget {
  FreeCursorSessionSnapshot? resolveSnapshot(Color accentColor);
  void beginDrag();
  void endDrag({
    Offset? commitGlobalPoint,
    required bool didMove,
    required bool cancelled,
  });
}

class FreeCursorController {
  FreeCursorController({
    FreeCursorAutoScrollConfig scrollConfig = kDefaultFreeCursorAutoScrollConfig,
  }) : _scrollConfig = scrollConfig;

  FreeCursorAutoScrollConfig _scrollConfig;
  FreeCursorAutoScrollConfig get scrollConfig => _scrollConfig;

  void updateScrollConfig(FreeCursorAutoScrollConfig config) {
    _scrollConfig = config;
  }
  final ValueNotifier<FreeCursorVisualState?> visualState =
      ValueNotifier<FreeCursorVisualState?>(null);
  final ValueNotifier<bool> isActive = ValueNotifier<bool>(false);

  FreeCursorTarget? _target;
  OverlayEntry? _overlayEntry;
  FreeCursorBounds? _currentBounds;
  ScrollController? _scrollController;
  Ticker? _autoScrollTicker;
  double _caretHeight = 20.0;
  bool _didMove = false;
  bool _didScroll = false;
  bool _disposed = false;
  double _pendingAbsDx = 0.0;
  double _smoothedAbsVx = 0.0;
  Duration? _lastTickElapsed;

  void attachTarget(FreeCursorTarget target) {
    _target = target;
  }

  void detachTarget(FreeCursorTarget target) {
    if (identical(_target, target)) {
      if (isActive.value) {
        cancelDrag();
      }
      _target = null;
    }
  }

  void _stopAutoScroll() {
    final ticker = _autoScrollTicker;
    if (ticker != null && ticker.isActive) {
      ticker.stop();
    }
    _lastTickElapsed = null;
    _pendingAbsDx = 0.0;
    _smoothedAbsVx = 0.0;
  }

  void _syncAutoScrollTicker() {
    if (_disposed || !isActive.value) {
      _stopAutoScroll();
      return;
    }
    final cur = visualState.value;
    final bounds = _currentBounds;
    final sc = _scrollController;
    if (cur == null ||
        bounds == null ||
        sc == null ||
        sc.positions.length != 1) {
      _stopAutoScroll();
      return;
    }

    final edge = detectFreeCursorEdgeZone(
      cursorY: cur.y,
      caretHeight: _caretHeight,
      bounds: bounds,
      edgeZonePx: scrollConfig.edgeZonePx,
    );
    if (edge.direction == 0) {
      _stopAutoScroll();
      return;
    }

    final pos = sc.position;
    final canScroll = (edge.direction < 0 && pos.pixels > pos.minScrollExtent) ||
        (edge.direction > 0 && pos.pixels < pos.maxScrollExtent);
    if (!canScroll) {
      _stopAutoScroll();
      return;
    }

    final ticker = _autoScrollTicker ??= Ticker(_onAutoScrollTick);
    if (!ticker.isActive) {
      _lastTickElapsed = null;
      ticker.start();
    }
  }

  void _onAutoScrollTick(Duration elapsed) {
    if (_disposed || !isActive.value) {
      _stopAutoScroll();
      return;
    }

    final cur = visualState.value;
    final bounds = _currentBounds;
    final sc = _scrollController;
    if (cur == null ||
        bounds == null ||
        sc == null ||
        sc.positions.length != 1) {
      _stopAutoScroll();
      return;
    }

    final prevElapsed = _lastTickElapsed;
    final double dt;
    if (prevElapsed == null) {
      dt = 1.0 / 60.0;
    } else {
      final rawDt = (elapsed - prevElapsed).inMicroseconds / 1000000.0;
      dt = rawDt.clamp(0.001, 0.05).toDouble();
    }
    _lastTickElapsed = elapsed;

    final rawAbsVx = _pendingAbsDx / dt;
    _pendingAbsDx = 0.0;
    _smoothedAbsVx = smoothFreeCursorHorizontalSpeed(
      prevSmoothedVx: _smoothedAbsVx,
      rawAbsVx: rawAbsVx,
      dtSeconds: dt,
      config: scrollConfig,
    );

    final vel = computeFreeCursorAutoScrollSpeed(
      cursorY: cur.y,
      caretHeight: _caretHeight,
      bounds: bounds,
      smoothedAbsVx: _smoothedAbsVx,
      config: scrollConfig,
    );
    if (vel.direction == 0) {
      _stopAutoScroll();
      return;
    }

    final pos = sc.position;
    final step = computeFreeCursorScrollStep(
      currentScrollOffset: pos.pixels,
      minScrollOffset: pos.minScrollExtent,
      maxScrollOffset: pos.maxScrollExtent,
      signedSpeed: vel.signedSpeed,
      dtSeconds: dt,
    );
    if (step.delta.abs() > 0.0001) {
      sc.jumpTo(step.nextScrollOffset);
      _didScroll = true;
      _didMove = true;
    }
    if (step.reachedBoundary || step.delta == 0.0) {
      _stopAutoScroll();
    }
  }

  bool startDrag({
    required BuildContext context,
    required Color accentColor,
  }) {
    if (_disposed) return false;
    final target = _target;
    if (target == null) return false;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return false;

    if (isActive.value) {
      cancelDrag();
    }

    final snap = target.resolveSnapshot(accentColor);
    if (snap == null) return false;

    target.beginDrag();
    _currentBounds = snap.bounds;
    _scrollController = snap.scrollController;
    _caretHeight = snap.caretHeight;
    _didMove = false;
    _didScroll = false;
    _pendingAbsDx = 0.0;
    _smoothedAbsVx = 0.0;
    _lastTickElapsed = null;

    visualState.value = FreeCursorVisualState(
      x: snap.initialX,
      y: snap.initialY,
      height: snap.caretHeight,
      color: snap.accentColor,
    );
    isActive.value = true;

    final entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: RepaintBoundary(
          child: ValueListenableBuilder<FreeCursorVisualState?>(
            valueListenable: visualState,
            builder: (_, state, __) {
              if (state == null) return const SizedBox.shrink();
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    child: Transform.translate(
                      offset: Offset(state.x - 1.5, state.y),
                      child: Container(
                        key: const Key('arc_free_cursor_overlay'),
                        width: 3.0,
                        height: state.height,
                        decoration: BoxDecoration(
                          color: state.color,
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: [
                            BoxShadow(
                              color: state.color.withValues(alpha: 0.45),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    _overlayEntry = entry;
    overlay.insert(entry);
    return true;
  }

  void updateDelta(Offset delta) {
    if (_disposed || !isActive.value) return;
    final cur = visualState.value;
    final bounds = _currentBounds;
    if (cur == null || bounds == null) return;

    _pendingAbsDx += delta.dx.abs();
    if (delta.distanceSquared > 0.01) {
      _didMove = true;
    }
    final next = applyFreeCursorDelta(
      current: Offset(cur.x, cur.y),
      delta: delta,
      bounds: bounds,
      caretHeight: _caretHeight,
    );
    visualState.value = cur.copyWith(x: next.dx, y: next.dy);
    _syncAutoScrollTicker();
  }

  bool endDrag({bool cancelled = false}) {
    _stopAutoScroll();
    _scrollController = null;
    final wasActive = isActive.value;
    final state = visualState.value;
    final entry = _overlayEntry;
    _overlayEntry = null;
    if (entry != null) {
      if (entry.mounted) {
        entry.remove();
      }
      entry.dispose();
    }

    _currentBounds = null;
    final moved = _didMove || _didScroll;
    _didMove = false;
    _didScroll = false;
    if (!_disposed) {
      visualState.value = null;
      isActive.value = false;
    }

    if (wasActive) {
      _target?.endDrag(
        commitGlobalPoint:
            state == null ? null : Offset(state.x, state.y + state.height * 0.5),
        didMove: moved,
        cancelled: cancelled,
      );
    }
    return wasActive && !cancelled;
  }

  void cancelDrag() {
    endDrag(cancelled: true);
  }

  void dispose() {
    if (_disposed) return;
    if (isActive.value) {
      cancelDrag();
    }
    _stopAutoScroll();
    _autoScrollTicker?.dispose();
    _autoScrollTicker = null;
    _disposed = true;
    _target = null;
    visualState.dispose();
    isActive.dispose();
  }
}
