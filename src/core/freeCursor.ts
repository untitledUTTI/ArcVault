export interface FreeCursorBounds {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

export interface FreeCursorPoint {
  x: number;
  y: number;
}

export interface FreeCursorSessionSnapshot {
  x: number;
  y: number;
  height: number;
  bounds: FreeCursorBounds;
  hadSelection: boolean;
  focusPos: number;
  anchorPos?: number;
}

export interface FreeCursorAutoScrollConfig {
  edgeZonePx: number;
  minEdgeSpeed: number;
  maxBaseEdgeSpeed: number;
  vxDeadzone: number;
  vxBoostGain: number;
  maxScrollSpeed: number;
  vxRiseTauSeconds: number;
  vxDecayTauSeconds: number;
  vxInstantCap: number;
}

export const DEFAULT_FREE_CURSOR_SCROLL_CONFIG: FreeCursorAutoScrollConfig = {
  edgeZonePx: 36,
  minEdgeSpeed: 90,
  maxBaseEdgeSpeed: 420,
  vxDeadzone: 45,
  vxBoostGain: 1.15,
  maxScrollSpeed: 1600,
  vxRiseTauSeconds: 0.06,
  vxDecayTauSeconds: 0.11,
  vxInstantCap: 3000,
};

export const FREE_CURSOR_MAX_SCROLL_SPEED_MIN = 400;
export const FREE_CURSOR_MAX_SCROLL_SPEED_MAX = 4000;

export function normalizeFreeCursorMaxScrollSpeed(value?: number): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    return DEFAULT_FREE_CURSOR_SCROLL_CONFIG.maxScrollSpeed;
  }
  return Math.round(
    Math.min(
      FREE_CURSOR_MAX_SCROLL_SPEED_MAX,
      Math.max(FREE_CURSOR_MAX_SCROLL_SPEED_MIN, value),
    ),
  );
}

export interface FreeCursorEdgeZone {
  direction: -1 | 0 | 1;
  proximity: number;
  distanceToEdge: number;
}

export interface FreeCursorScrollVelocity {
  direction: -1 | 0 | 1;
  proximity: number;
  baseSpeed: number;
  boostSpeed: number;
  speed: number;
  signedSpeed: number;
}

export interface FreeCursorParagraphRect {
  paraStart: number;
  top: number;
  bottom: number;
}

/**
 * Resolve which paragraph in split-review mode should receive the dropped free cursor.
 * Prefers an exact vertical hit [top, bottom]; otherwise picks the nearest paragraph vertically.
 */
export function resolveFreeCursorParagraphStart(
  paragraphs: readonly FreeCursorParagraphRect[],
  clientY: number,
): number | null {
  if (!Number.isFinite(clientY) || paragraphs.length === 0) {
    return null;
  }
  let bestParaStart: number | null = null;
  let bestDist = Infinity;
  for (const p of paragraphs) {
    if (!Number.isFinite(p.top) || !Number.isFinite(p.bottom)) continue;
    if (clientY >= p.top && clientY <= p.bottom) {
      return p.paraStart;
    }
    const dist = clientY < p.top ? p.top - clientY : clientY - p.bottom;
    if (dist < bestDist) {
      bestDist = dist;
      bestParaStart = p.paraStart;
    }
  }
  return bestParaStart;
}

export interface FreeCursorScrollStep {
  nextScrollOffset: number;
  delta: number;
  reachedBoundary: boolean;
}

export const FREE_CURSOR_NO_CARET_TOAST_ZH = '请先点击上方任意文字';
export const FREE_CURSOR_NO_CARET_TOAST_EN = 'Tap any text above first';

export function resolveFreeCursorDisabled(params: {
  readOnly: boolean;
  inRevisionMode: boolean;
  splitPreview: boolean;
  isOfficePreview?: boolean;
}): boolean {
  return (
    params.readOnly ||
    (!params.inRevisionMode && (params.splitPreview || Boolean(params.isOfficePreview)))
  );
}

export function isCaretVisibleInBounds(
  caretTop: number,
  caretBottom: number,
  bounds: FreeCursorBounds,
): boolean {
  if (
    !Number.isFinite(caretTop) ||
    !Number.isFinite(caretBottom) ||
    !Number.isFinite(bounds.left) ||
    !Number.isFinite(bounds.top) ||
    !Number.isFinite(bounds.right) ||
    !Number.isFinite(bounds.bottom)
  ) {
    return false;
  }
  if (bounds.right <= bounds.left || bounds.bottom <= bounds.top) {
    return false;
  }
  return caretBottom >= bounds.top && caretTop <= bounds.bottom;
}

export function clampFreeCursorPoint(
  point: FreeCursorPoint,
  bounds: FreeCursorBounds,
  caretHeight: number,
): FreeCursorPoint {
  const safeHeight = Number.isFinite(caretHeight) ? Math.max(0, caretHeight) : 0;
  const maxX = Math.max(bounds.left, bounds.right);
  const maxY = Math.max(bounds.top, bounds.bottom - safeHeight);
  const x = Math.min(maxX, Math.max(bounds.left, point.x));
  const y = Math.min(maxY, Math.max(bounds.top, point.y));
  return { x, y };
}

export function applyFreeCursorDelta(
  current: FreeCursorPoint,
  dx: number,
  dy: number,
  bounds: FreeCursorBounds,
  caretHeight: number,
): FreeCursorPoint {
  return clampFreeCursorPoint(
    {
      x: current.x + dx,
      y: current.y + dy,
    },
    bounds,
    caretHeight,
  );
}

/**
 * Detect whether the fake cursor's vertical span enters the top or bottom edge
 * auto-scroll trigger band (<= edgeZonePx from bounds) and return normalized
 * proximity [0, 1].
 */
export function detectFreeCursorEdgeZone(
  cursorY: number,
  caretHeight: number,
  bounds: FreeCursorBounds,
  edgeZonePx: number = DEFAULT_FREE_CURSOR_SCROLL_CONFIG.edgeZonePx,
): FreeCursorEdgeZone {
  if (
    !Number.isFinite(cursorY) ||
    !Number.isFinite(caretHeight) ||
    !Number.isFinite(bounds.top) ||
    !Number.isFinite(bounds.bottom) ||
    !Number.isFinite(edgeZonePx) ||
    edgeZonePx <= 0 ||
    bounds.bottom <= bounds.top
  ) {
    return { direction: 0, proximity: 0, distanceToEdge: Infinity };
  }

  const safeHeight = Math.max(0, caretHeight);
  const maxY = bounds.bottom - safeHeight;
  if (maxY <= bounds.top) {
    return { direction: 0, proximity: 0, distanceToEdge: Infinity };
  }

  const effectiveZone = Math.min(edgeZonePx, (maxY - bounds.top) * 0.5);
  if (effectiveZone <= 0) {
    return { direction: 0, proximity: 0, distanceToEdge: Infinity };
  }

  const distTop = cursorY - bounds.top;
  const distBottom = maxY - cursorY;

  if (distTop <= effectiveZone && distTop <= distBottom) {
    const clampedDist = Math.max(0, distTop);
    const proximity = Math.max(0, Math.min(1, 1 - clampedDist / effectiveZone));
    return { direction: -1, proximity, distanceToEdge: clampedDist };
  }

  if (distBottom <= effectiveZone) {
    const clampedDist = Math.max(0, distBottom);
    const proximity = Math.max(0, Math.min(1, 1 - clampedDist / effectiveZone));
    return { direction: 1, proximity, distanceToEdge: clampedDist };
  }

  return { direction: 0, proximity: 0, distanceToEdge: Infinity };
}

/**
 * Low-pass filter instantaneous horizontal finger speed |vx| with a micro-tremor
 * deadzone and asymmetric rise/decay constants so horizontal flicks boost
 * auto-scroll smoothly and decay gracefully back to base speed on pause.
 */
export function smoothFreeCursorHorizontalSpeed(
  prevSmoothedVx: number,
  rawAbsVx: number,
  dtSeconds: number,
  config: Partial<FreeCursorAutoScrollConfig> = {},
): number {
  const safePrev = Number.isFinite(prevSmoothedVx) && prevSmoothedVx > 0 ? prevSmoothedVx : 0;
  if (!Number.isFinite(dtSeconds) || dtSeconds <= 0) {
    return safePrev;
  }

  const cfg: FreeCursorAutoScrollConfig = {
    ...DEFAULT_FREE_CURSOR_SCROLL_CONFIG,
    ...config,
  };
  const dt = Math.min(0.1, dtSeconds);
  const clampedRaw = Number.isFinite(rawAbsVx)
    ? Math.min(cfg.vxInstantCap, Math.max(0, Math.abs(rawAbsVx)))
    : 0;
  const targetVx = clampedRaw <= cfg.vxDeadzone ? 0 : clampedRaw - cfg.vxDeadzone;
  const tau = targetVx > safePrev ? cfg.vxRiseTauSeconds : cfg.vxDecayTauSeconds;
  const alpha = tau <= 0 ? 1 : 1 - Math.exp(-dt / tau);
  const next = safePrev + (targetVx - safePrev) * alpha;
  if (targetVx === 0 && next < 0.5) {
    return 0;
  }
  return next;
}

/**
 * Compute vertical auto-scroll velocity (base proximity speed + horizontal
 * swipe boost), strictly capped at maxScrollSpeed.
 */
export function computeFreeCursorAutoScrollSpeed(params: {
  cursorY: number;
  caretHeight: number;
  bounds: FreeCursorBounds;
  smoothedAbsVx: number;
  config?: Partial<FreeCursorAutoScrollConfig>;
}): FreeCursorScrollVelocity {
  const cfg: FreeCursorAutoScrollConfig = {
    ...DEFAULT_FREE_CURSOR_SCROLL_CONFIG,
    ...params.config,
  };
  const edge = detectFreeCursorEdgeZone(
    params.cursorY,
    params.caretHeight,
    params.bounds,
    cfg.edgeZonePx,
  );
  if (edge.direction === 0) {
    return {
      direction: 0,
      proximity: 0,
      baseSpeed: 0,
      boostSpeed: 0,
      speed: 0,
      signedSpeed: 0,
    };
  }

  const baseSpeed =
    cfg.minEdgeSpeed +
    (cfg.maxBaseEdgeSpeed - cfg.minEdgeSpeed) * edge.proximity * edge.proximity;
  const safeVx = Number.isFinite(params.smoothedAbsVx) ? Math.max(0, params.smoothedAbsVx) : 0;
  const boostSpeed = safeVx * cfg.vxBoostGain;
  const speed = Math.min(cfg.maxScrollSpeed, Math.max(0, baseSpeed + boostSpeed));
  return {
    direction: edge.direction,
    proximity: edge.proximity,
    baseSpeed,
    boostSpeed,
    speed,
    signedSpeed: edge.direction * speed,
  };
}

/**
 * Advance scroll offset by signedSpeed * dtSeconds within [minScrollOffset, maxScrollOffset]
 * and report whether the document scroll boundary has been reached.
 */
export function computeFreeCursorScrollStep(params: {
  currentScrollOffset: number;
  minScrollOffset: number;
  maxScrollOffset: number;
  signedSpeed: number;
  dtSeconds: number;
}): FreeCursorScrollStep {
  const safeMin = Number.isFinite(params.minScrollOffset) ? params.minScrollOffset : 0;
  const safeMax = Number.isFinite(params.maxScrollOffset)
    ? Math.max(safeMin, params.maxScrollOffset)
    : safeMin;
  const rawCurrent = Number.isFinite(params.currentScrollOffset)
    ? params.currentScrollOffset
    : safeMin;
  const clampedCurrent = Math.max(safeMin, Math.min(safeMax, rawCurrent));

  if (
    !Number.isFinite(params.signedSpeed) ||
    params.signedSpeed === 0 ||
    !Number.isFinite(params.dtSeconds) ||
    params.dtSeconds <= 0
  ) {
    return {
      nextScrollOffset: clampedCurrent,
      delta: 0,
      reachedBoundary: false,
    };
  }

  if (
    (params.signedSpeed < 0 && clampedCurrent <= safeMin) ||
    (params.signedSpeed > 0 && clampedCurrent >= safeMax)
  ) {
    return {
      nextScrollOffset: params.signedSpeed < 0 ? safeMin : safeMax,
      delta: 0,
      reachedBoundary: true,
    };
  }

  const next = Math.max(
    safeMin,
    Math.min(safeMax, clampedCurrent + params.signedSpeed * params.dtSeconds),
  );
  const delta = next - clampedCurrent;
  const reachedBoundary =
    (params.signedSpeed < 0 && next <= safeMin) ||
    (params.signedSpeed > 0 && next >= safeMax);

  return {
    nextScrollOffset: next,
    delta,
    reachedBoundary,
  };
}
