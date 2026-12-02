import { describe, expect, it } from 'vitest';
import {
  DEFAULT_FREE_CURSOR_SCROLL_CONFIG,
  FREE_CURSOR_NO_CARET_TOAST_EN,
  FREE_CURSOR_NO_CARET_TOAST_ZH,
  applyFreeCursorDelta,
  clampFreeCursorPoint,
  computeFreeCursorAutoScrollSpeed,
  computeFreeCursorScrollStep,
  detectFreeCursorEdgeZone,
  isCaretVisibleInBounds,
  normalizeFreeCursorMaxScrollSpeed,
  resolveFreeCursorDisabled,
  resolveFreeCursorParagraphStart,
  smoothFreeCursorHorizontalSpeed,
  type FreeCursorBounds,
} from '../freeCursor';

describe('Free Cursor core helpers', () => {
  const bounds: FreeCursorBounds = {
    left: 20,
    top: 80,
    right: 360,
    bottom: 500,
  };

  it('resolves disabled state for sealed, preview, office preview, and revision modes', () => {
    expect(
      resolveFreeCursorDisabled({
        readOnly: false,
        inRevisionMode: false,
        splitPreview: false,
      }),
    ).toBe(false);

    expect(
      resolveFreeCursorDisabled({
        readOnly: true,
        inRevisionMode: false,
        splitPreview: false,
      }),
    ).toBe(true);

    expect(
      resolveFreeCursorDisabled({
        readOnly: false,
        inRevisionMode: false,
        splitPreview: true,
      }),
    ).toBe(true);

    expect(
      resolveFreeCursorDisabled({
        readOnly: false,
        inRevisionMode: false,
        splitPreview: false,
        isOfficePreview: true,
      }),
    ).toBe(true);

    // Split review mode allows Free Cursor on active paragraph editor unless document is sealed
    expect(
      resolveFreeCursorDisabled({
        readOnly: false,
        inRevisionMode: true,
        splitPreview: true,
      }),
    ).toBe(false);

    expect(
      resolveFreeCursorDisabled({
        readOnly: true,
        inRevisionMode: true,
        splitPreview: false,
      }),
    ).toBe(true);
  });

  it('checks caret visibility within editor bounds', () => {
    expect(isCaretVisibleInBounds(100, 122, bounds)).toBe(true);
    expect(isCaretVisibleInBounds(70, 82, bounds)).toBe(true);
    expect(isCaretVisibleInBounds(495, 515, bounds)).toBe(true);
    expect(isCaretVisibleInBounds(40, 79, bounds)).toBe(false);
    expect(isCaretVisibleInBounds(501, 520, bounds)).toBe(false);
    expect(isCaretVisibleInBounds(Number.NaN, 120, bounds)).toBe(false);
    expect(
      isCaretVisibleInBounds(100, 120, { left: 100, top: 80, right: 100, bottom: 500 }),
    ).toBe(false);
  });

  it('clamps points and preserves relative distance inside bounds while reversing with zero deadzone', () => {
    const caretHeight = 22;

    // Interior movement preserves exact dx, dy
    let pos = clampFreeCursorPoint({ x: 150, y: 200 }, bounds, caretHeight);
    expect(pos).toEqual({ x: 150, y: 200 });

    pos = applyFreeCursorDelta(pos, 18, -30, bounds, caretHeight);
    expect(pos).toEqual({ x: 168, y: 170 });

    // Push past top boundary: clamps to bounds.top (80), shortening finger-to-cursor distance
    pos = applyFreeCursorDelta(pos, 0, -200, bounds, caretHeight);
    expect(pos.y).toBe(80);

    // Immediate reverse delta moves downward on the very first frame (zero deadzone)
    pos = applyFreeCursorDelta(pos, 0, 5, bounds, caretHeight);
    expect(pos.y).toBe(85);

    // Push past bottom boundary: clamps to bounds.bottom - caretHeight (478)
    pos = applyFreeCursorDelta(pos, 0, 900, bounds, caretHeight);
    expect(pos.y).toBe(478);

    // Immediate upward reverse moves upward on the very first frame (zero deadzone)
    pos = applyFreeCursorDelta(pos, 0, -4, bounds, caretHeight);
    expect(pos.y).toBe(474);

    // Horizontal clamping
    pos = applyFreeCursorDelta(pos, -500, 0, bounds, caretHeight);
    expect(pos.x).toBe(20);
    pos = applyFreeCursorDelta(pos, 1000, 0, bounds, caretHeight);
    expect(pos.x).toBe(360);
    pos = applyFreeCursorDelta(pos, -7, 0, bounds, caretHeight);
    expect(pos.x).toBe(353);
  });

  it('exposes expected localized no-caret toast strings', () => {
    expect(FREE_CURSOR_NO_CARET_TOAST_ZH).toBe('请先点击上方任意文字');
    expect(FREE_CURSOR_NO_CARET_TOAST_EN.length).toBeGreaterThan(0);
  });

  it('detects top and bottom edge trigger zones (<= 36px) with accurate proximity', () => {
    const caretHeight = 20;
    // bounds: top=80, bottom=500 -> maxY=480

    // Neutral middle region
    expect(detectFreeCursorEdgeZone(250, caretHeight, bounds)).toEqual({
      direction: 0,
      proximity: 0,
      distanceToEdge: Infinity,
    });

    // Just outside top trigger band (80 + 37 = 117)
    expect(detectFreeCursorEdgeZone(117, caretHeight, bounds).direction).toBe(0);

    // Exact boundary of top trigger band (80 + 36 = 116)
    const topEnter = detectFreeCursorEdgeZone(116, caretHeight, bounds);
    expect(topEnter.direction).toBe(-1);
    expect(topEnter.proximity).toBeCloseTo(0, 6);
    expect(topEnter.distanceToEdge).toBeCloseTo(36, 6);

    // Midway in top trigger band (80 + 18 = 98)
    const topMid = detectFreeCursorEdgeZone(98, caretHeight, bounds);
    expect(topMid.direction).toBe(-1);
    expect(topMid.proximity).toBeCloseTo(0.5, 6);

    // Pressed against top edge (or pushed above)
    const topPinned = detectFreeCursorEdgeZone(80, caretHeight, bounds);
    expect(topPinned.direction).toBe(-1);
    expect(topPinned.proximity).toBeCloseTo(1, 6);
    expect(detectFreeCursorEdgeZone(60, caretHeight, bounds).proximity).toBe(1);

    // Just outside bottom trigger band (480 - 37 = 443)
    expect(detectFreeCursorEdgeZone(443, caretHeight, bounds).direction).toBe(0);

    // Exact boundary of bottom trigger band (480 - 36 = 444)
    const botEnter = detectFreeCursorEdgeZone(444, caretHeight, bounds);
    expect(botEnter.direction).toBe(1);
    expect(botEnter.proximity).toBeCloseTo(0, 6);

    // Pressed against bottom edge (480)
    const botPinned = detectFreeCursorEdgeZone(480, caretHeight, bounds);
    expect(botPinned.direction).toBe(1);
    expect(botPinned.proximity).toBeCloseTo(1, 6);

    // Short viewport non-overlapping zones
    const shortBounds: FreeCursorBounds = { left: 0, top: 0, right: 300, bottom: 60 };
    // maxY = 40 -> effectiveZone = 20
    expect(detectFreeCursorEdgeZone(10, 20, shortBounds)).toMatchObject({
      direction: -1,
      proximity: 0.5,
    });
    expect(detectFreeCursorEdgeZone(30, 20, shortBounds)).toMatchObject({
      direction: 1,
      proximity: 0.5,
    });

    // Invalid / NaN bounds
    expect(detectFreeCursorEdgeZone(Number.NaN, 20, bounds).direction).toBe(0);
    expect(
      detectFreeCursorEdgeZone(10, 20, { left: 0, top: 100, right: 200, bottom: 100 }).direction,
    ).toBe(0);
  });

  it('filters horizontal micro-tremor deadzone, smooths rise, and decays smoothly to zero', () => {
    const dt = 1 / 60;

    // Micro-tremors <= deadzone produce zero smoothed velocity
    let vx = 0;
    for (let i = 0; i < 10; i++) {
      vx = smoothFreeCursorHorizontalSpeed(vx, DEFAULT_FREE_CURSOR_SCROLL_CONFIG.vxDeadzone, dt);
    }
    expect(vx).toBe(0);

    // Sustained fast horizontal swipe ramps up monotonically
    let prev = 0;
    for (let i = 0; i < 15; i++) {
      vx = smoothFreeCursorHorizontalSpeed(vx, 900, dt);
      expect(vx).toBeGreaterThan(prev);
      prev = vx;
    }
    expect(vx).toBeGreaterThan(600);

    // Stopping horizontal motion decays smoothly rather than snapping abruptly
    const decayed1 = smoothFreeCursorHorizontalSpeed(vx, 0, dt);
    expect(decayed1).toBeGreaterThan(0);
    expect(decayed1).toBeLessThan(vx);

    let settled = decayed1;
    for (let i = 0; i < 90; i++) {
      settled = smoothFreeCursorHorizontalSpeed(settled, 0, dt);
    }
    expect(settled).toBe(0);

    // Instant velocity cap & invalid dt guard
    expect(smoothFreeCursorHorizontalSpeed(123, 500, 0)).toBe(123);
    const capped = smoothFreeCursorHorizontalSpeed(0, 999999, 1);
    expect(capped).toBeLessThanOrEqual(DEFAULT_FREE_CURSOR_SCROLL_CONFIG.vxInstantCap);
  });

  it('scales auto-scroll speed by edge proximity and |vx| boost while enforcing 1600 px/s cap', () => {
    const caretHeight = 20;
    // Neutral -> 0
    expect(
      computeFreeCursorAutoScrollSpeed({
        cursorY: 250,
        caretHeight,
        bounds,
        smoothedAbsVx: 800,
      }).speed,
    ).toBe(0);

    // Deeper into top edge increases base speed
    const shallowTop = computeFreeCursorAutoScrollSpeed({
      cursorY: 112,
      caretHeight,
      bounds,
      smoothedAbsVx: 0,
    });
    const pinnedTop = computeFreeCursorAutoScrollSpeed({
      cursorY: 80,
      caretHeight,
      bounds,
      smoothedAbsVx: 0,
    });
    expect(shallowTop.direction).toBe(-1);
    expect(pinnedTop.direction).toBe(-1);
    expect(pinnedTop.baseSpeed).toBeGreaterThan(shallowTop.baseSpeed);
    expect(pinnedTop.signedSpeed).toBe(-pinnedTop.speed);

    // Horizontal swipe adds boost above base speed
    const boostedBottom = computeFreeCursorAutoScrollSpeed({
      cursorY: 470,
      caretHeight,
      bounds,
      smoothedAbsVx: 400,
    });
    expect(boostedBottom.direction).toBe(1);
    expect(boostedBottom.boostSpeed).toBeGreaterThan(0);
    expect(boostedBottom.speed).toBeGreaterThan(boostedBottom.baseSpeed);

    // Extreme horizontal velocity never exceeds maxScrollSpeed (1600 px/s)
    const extreme = computeFreeCursorAutoScrollSpeed({
      cursorY: 480,
      caretHeight,
      bounds,
      smoothedAbsVx: 50000,
    });
    expect(extreme.speed).toBe(DEFAULT_FREE_CURSOR_SCROLL_CONFIG.maxScrollSpeed);
    expect(extreme.speed).toBe(1600);
  });

  it('computes scroll steps and stops cleanly at document top and bottom boundaries', () => {
    // Normal downward step
    const down = computeFreeCursorScrollStep({
      currentScrollOffset: 100,
      minScrollOffset: 0,
      maxScrollOffset: 500,
      signedSpeed: 600,
      dtSeconds: 0.05,
    });
    expect(down.nextScrollOffset).toBeCloseTo(130, 6);
    expect(down.delta).toBeCloseTo(30, 6);
    expect(down.reachedBoundary).toBe(false);

    // Hits bottom boundary and clamps
    const hitBottom = computeFreeCursorScrollStep({
      currentScrollOffset: 490,
      minScrollOffset: 0,
      maxScrollOffset: 500,
      signedSpeed: 600,
      dtSeconds: 0.05,
    });
    expect(hitBottom.nextScrollOffset).toBe(500);
    expect(hitBottom.delta).toBeCloseTo(10, 6);
    expect(hitBottom.reachedBoundary).toBe(true);

    // Already at bottom -> delta = 0, reachedBoundary = true
    const atBottom = computeFreeCursorScrollStep({
      currentScrollOffset: 500,
      minScrollOffset: 0,
      maxScrollOffset: 500,
      signedSpeed: 600,
      dtSeconds: 0.05,
    });
    expect(atBottom).toEqual({
      nextScrollOffset: 500,
      delta: 0,
      reachedBoundary: true,
    });

    // Hits top boundary and stops
    const hitTop = computeFreeCursorScrollStep({
      currentScrollOffset: 8,
      minScrollOffset: 0,
      maxScrollOffset: 500,
      signedSpeed: -400,
      dtSeconds: 0.05,
    });
    expect(hitTop).toEqual({
      nextScrollOffset: 0,
      delta: -8,
      reachedBoundary: true,
    });

    // Already at top
    const atTop = computeFreeCursorScrollStep({
      currentScrollOffset: 0,
      minScrollOffset: 0,
      maxScrollOffset: 500,
      signedSpeed: -400,
      dtSeconds: 0.05,
    });
    expect(atTop).toEqual({
      nextScrollOffset: 0,
      delta: 0,
      reachedBoundary: true,
    });
  });

  it('normalizes customizable maxScrollSpeed within [400, 4000] and applies it to auto-scroll', () => {
    expect(normalizeFreeCursorMaxScrollSpeed(undefined)).toBe(1600);
    expect(normalizeFreeCursorMaxScrollSpeed(Number.NaN)).toBe(1600);
    expect(normalizeFreeCursorMaxScrollSpeed(150)).toBe(400);
    expect(normalizeFreeCursorMaxScrollSpeed(9999)).toBe(4000);
    expect(normalizeFreeCursorMaxScrollSpeed(2450.6)).toBe(2451);

    const customFast = computeFreeCursorAutoScrollSpeed({
      cursorY: 480,
      caretHeight: 20,
      bounds,
      smoothedAbsVx: 50000,
      config: { maxScrollSpeed: normalizeFreeCursorMaxScrollSpeed(3200) },
    });
    expect(customFast.speed).toBe(3200);

    const customGentle = computeFreeCursorAutoScrollSpeed({
      cursorY: 480,
      caretHeight: 20,
      bounds,
      smoothedAbsVx: 50000,
      config: { maxScrollSpeed: normalizeFreeCursorMaxScrollSpeed(800) },
    });
    expect(customGentle.speed).toBe(800);
  });

  it('resolves target paragraph start for split-review free cursor drops', () => {
    const paragraphs = [
      { paraStart: 0, top: 100, bottom: 180 },
      { paraStart: 42, top: 210, bottom: 300 },
      { paraStart: 95, top: 340, bottom: 420 },
    ];
    expect(resolveFreeCursorParagraphStart([], 200)).toBeNull();
    expect(resolveFreeCursorParagraphStart(paragraphs, 140)).toBe(0);
    expect(resolveFreeCursorParagraphStart(paragraphs, 250)).toBe(42);
    // In gap between para 0 (bottom 180) and para 42 (top 210):
    expect(resolveFreeCursorParagraphStart(paragraphs, 190)).toBe(0);
    expect(resolveFreeCursorParagraphStart(paragraphs, 200)).toBe(42);
    // Above first / below last:
    expect(resolveFreeCursorParagraphStart(paragraphs, 40)).toBe(0);
    expect(resolveFreeCursorParagraphStart(paragraphs, 500)).toBe(95);
  });
});
