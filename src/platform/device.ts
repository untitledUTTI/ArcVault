import { useEffect, useMemo, useState } from 'react';
import type {
  DeviceFormFactor,
  DevicePreviewOverride,
  DisplayCornerMode,
  PlatformOS,
} from '../types/archive';

export interface DisplayCornerRadii {
  topLeft: number;
  topRight: number;
  bottomLeft: number;
  bottomRight: number;
}

export interface DisplayCornerMetrics {
  radii: DisplayCornerRadii;
  topInsetX: number;
  topInsetY: number;
  bottomInsetX: number;
  bottomInsetY: number;
  concentricRadius: number;
}

export interface DeviceEnvironment {
  os: PlatformOS;
  formFactor: DeviceFormFactor;
  isPhone: boolean;
  isTablet: boolean;
  isTabletPortrait: boolean;
  isTabletLandscape: boolean;
  isDesktop: boolean;
  isMobileOS: boolean;
  isTouch: boolean;
  isMacLike: boolean;
  prefersReducedMotion: boolean;
  keyboardOffset: number;
  viewportWidth: number;
  viewportHeight: number;
  isSimulatedPreview: boolean;
  cornerMode: DisplayCornerMode;
  cornerMetrics: DisplayCornerMetrics;
}

export function detectPlatformOS(
  ua?: string,
  platform?: string,
  maxTouchPoints?: number,
): PlatformOS {
  const userAgent =
    ua ?? (typeof navigator !== 'undefined' ? navigator.userAgent : '');
  const plat =
    platform ?? (typeof navigator !== 'undefined' ? navigator.platform : '');
  const touchPts =
    maxTouchPoints ??
    (typeof navigator !== 'undefined' ? navigator.maxTouchPoints ?? 0 : 0);

  if (/iPad/i.test(userAgent)) return 'ipados';
  // iPadOS 13+ reports Macintosh / MacIntel with multi-touch points
  if (
    (/Macintosh|MacIntel/i.test(plat) || /Macintosh/i.test(userAgent)) &&
    touchPts > 1
  ) {
    return 'ipados';
  }
  if (/iPhone|iPod/i.test(userAgent)) return 'ios';
  if (/Android/i.test(userAgent)) return 'android';
  if (/Win/i.test(plat) || /Windows/i.test(userAgent)) return 'windows';
  if (/Mac/i.test(plat) || /Macintosh/i.test(userAgent)) return 'macos';
  return 'web';
}

export function resolveDeviceFormFactor(
  width: number,
  height: number,
  os: PlatformOS,
  isTouch: boolean,
  override: DevicePreviewOverride = 'auto',
): DeviceFormFactor {
  if (override !== 'auto') {
    return override;
  }

  const shortEdge = Math.min(width, height);
  const longEdge = Math.max(width, height);

  if (os === 'ios') {
    return shortEdge >= 600 ? (height > width ? 'tablet-portrait' : 'tablet-landscape') : 'phone';
  }

  if (os === 'ipados') {
    return height > width ? 'tablet-portrait' : 'tablet-landscape';
  }

  if (os === 'android') {
    if (shortEdge < 600 || width < 680) return 'phone';
    return height > width ? 'tablet-portrait' : 'tablet-landscape';
  }

  if (width < 700) {
    return 'phone';
  }

  if (width < 1180 && (isTouch || longEdge <= 1380)) {
    return height > width ? 'tablet-portrait' : 'tablet-landscape';
  }

  if (width < 980) {
    return height > width ? 'tablet-portrait' : 'tablet-landscape';
  }

  return 'desktop';
}

export function isAppleShortcutPlatform(os: PlatformOS): boolean {
  return os === 'macos' || os === 'ipados' || os === 'ios';
}

export type ShortcutChord =
  | 'Mod+Z'
  | 'Mod+Shift+Z'
  | 'Mod+S'
  | 'Alt+P'
  | 'Mod+,';

export function formatShortcut(chord: ShortcutChord, os: PlatformOS): string {
  const apple = isAppleShortcutPlatform(os);
  switch (chord) {
    case 'Mod+Z':
      return apple ? '⌘Z' : 'Ctrl+Z';
    case 'Mod+Shift+Z':
      return apple ? '⌘⇧Z' : 'Ctrl+Y';
    case 'Mod+S':
      return apple ? '⌘S' : 'Ctrl+S';
    case 'Alt+P':
      return apple ? '⌥P' : 'Alt+P';
    case 'Mod+,':
      return apple ? '⌘,' : 'Ctrl+,';
  }
}

export function getSimulatedFrameDimensions(
  formFactor: DeviceFormFactor,
): { width: number; height: number; label: string } {
  switch (formFactor) {
    case 'phone':
      return { width: 390, height: 844, label: '手机 · 390×844' };
    case 'tablet-portrait':
      return { width: 820, height: 1120, label: '平板竖屏 · 820×1120' };
    case 'tablet-landscape':
      return { width: 1180, height: 800, label: '平板横屏 · 1180×800' };
    default:
      return { width: 1360, height: 860, label: '桌面工作台' };
  }
}

export function computeCornerChordInset(radius: number, distFromEdge: number): number {
  if (radius <= 0 || distFromEdge >= radius) return 0;
  const d = Math.max(0, Math.min(radius, radius - distFromEdge));
  const root = Math.sqrt(Math.max(0, radius * radius - d * d));
  return Math.max(0, Math.min(radius, Math.round((radius - root) * 10) / 10));
}

export function resolveDisplayCornerMetrics(params: {
  os: PlatformOS;
  formFactor: DeviceFormFactor;
  mode?: DisplayCornerMode;
  nativeCorners?: Partial<DisplayCornerRadii> | null;
}): DisplayCornerMetrics {
  const { os, formFactor, mode = 'auto', nativeCorners } = params;
  const zero: DisplayCornerMetrics = {
    radii: { topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0 },
    topInsetX: 0,
    topInsetY: 0,
    bottomInsetX: 0,
    bottomInsetY: 0,
    concentricRadius: 16,
  };

  if (formFactor === 'desktop' || mode === 'compact') {
    return zero;
  }

  const isPhone = formFactor === 'phone';
  const cleanNative = {
    topLeft: Math.max(0, Number(nativeCorners?.topLeft ?? 0) || 0),
    topRight: Math.max(0, Number(nativeCorners?.topRight ?? 0) || 0),
    bottomLeft: Math.max(0, Number(nativeCorners?.bottomLeft ?? 0) || 0),
    bottomRight: Math.max(0, Number(nativeCorners?.bottomRight ?? 0) || 0),
  };
  const hasNative =
    Math.max(
      cleanNative.topLeft,
      cleanNative.topRight,
      cleanNative.bottomLeft,
      cleanNative.bottomRight,
    ) > 0;

  let radii: DisplayCornerRadii;
  if (mode === 'large-r') {
    const floor = isPhone ? 46 : 30;
    radii = {
      topLeft: Math.max(cleanNative.topLeft, floor),
      topRight: Math.max(cleanNative.topRight, floor),
      bottomLeft: Math.max(cleanNative.bottomLeft, floor),
      bottomRight: Math.max(cleanNative.bottomRight, floor),
    };
  } else if (mode === 'standard') {
    const floor = isPhone ? 24 : 18;
    radii = {
      topLeft: Math.max(cleanNative.topLeft, floor),
      topRight: Math.max(cleanNative.topRight, floor),
      bottomLeft: Math.max(cleanNative.bottomLeft, floor),
      bottomRight: Math.max(cleanNative.bottomRight, floor),
    };
  } else if (hasNative) {
    radii = cleanNative;
  } else {
    const inferred =
      os === 'ios'
        ? isPhone
          ? 44
          : 22
        : os === 'ipados'
          ? 22
          : os === 'android'
            ? isPhone
              ? 38
              : 24
            : isPhone
              ? 38
              : 22;
    radii = {
      topLeft: inferred,
      topRight: inferred,
      bottomLeft: inferred,
      bottomRight: inferred,
    };
  }

  const maxTop = Math.max(radii.topLeft, radii.topRight);
  const maxBottom = Math.max(radii.bottomLeft, radii.bottomRight);
  const maxAll = Math.max(maxTop, maxBottom);
  const topInsetY = maxTop > 0 ? Math.round(maxTop * 0.28) : 0;
  const bottomInsetY = maxBottom > 0 ? Math.round(maxBottom * 0.34) : 0;
  const topInsetX =
    maxTop >= 18
      ? Math.round(
          computeCornerChordInset(maxTop, Math.max(8, topInsetY)) +
            Math.min(10, Math.max(4, maxTop * 0.16)),
        )
      : 0;
  const bottomInsetX =
    maxBottom >= 18
      ? Math.round(
          computeCornerChordInset(maxBottom, Math.max(12, bottomInsetY)) +
            Math.min(10, Math.max(4, maxBottom * 0.16)),
        )
      : 0;
  const concentricRadius =
    maxAll >= 18
      ? Math.max(18, Math.min(34, Math.round(maxAll - Math.min(topInsetX, bottomInsetX || topInsetX))))
      : 16;

  return {
    radii,
    topInsetX,
    topInsetY,
    bottomInsetX,
    bottomInsetY,
    concentricRadius,
  };
}

function readNativeDisplayCorners(): Partial<DisplayCornerRadii> | null {
  if (typeof window === 'undefined') return null;
  const raw = (window as unknown as { __ARC_NATIVE_DISPLAY_CORNERS__?: Partial<DisplayCornerRadii> })
    .__ARC_NATIVE_DISPLAY_CORNERS__;
  return raw ?? null;
}

function readViewportMetrics() {
  if (typeof window === 'undefined') {
    return {
      width: 1360,
      height: 860,
      isTouch: false,
      prefersReducedMotion: false,
      keyboardOffset: 0,
    };
  }
  const vv = window.visualViewport;
  const width = window.innerWidth;
  const height = window.innerHeight;
  const isTouch =
    (typeof navigator !== 'undefined' && (navigator.maxTouchPoints ?? 0) > 0) ||
    window.matchMedia?.('(pointer: coarse)').matches === true;
  const prefersReducedMotion =
    window.matchMedia?.('(prefers-reduced-motion: reduce)').matches === true;
  const keyboardOffset = vv
    ? Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop))
    : 0;
  return { width, height, isTouch, prefersReducedMotion, keyboardOffset };
}

export function useDeviceEnvironment(
  override: DevicePreviewOverride = 'auto',
  cornerMode: DisplayCornerMode = 'auto',
): DeviceEnvironment {
  const [metrics, setMetrics] = useState(readViewportMetrics);
  const [nativeCorners, setNativeCorners] = useState<Partial<DisplayCornerRadii> | null>(
    readNativeDisplayCorners,
  );

  useEffect(() => {
    const update = () => setMetrics(readViewportMetrics());
    const updateCorners = (ev: Event) => {
      const detail = (ev as CustomEvent<Partial<DisplayCornerRadii>>).detail;
      setNativeCorners(detail ?? readNativeDisplayCorners());
    };
    window.addEventListener('resize', update);
    window.addEventListener('orientationchange', update);
    window.addEventListener('arc-display-corners', updateCorners);
    const vv = window.visualViewport;
    vv?.addEventListener('resize', update);
    vv?.addEventListener('scroll', update);

    const motionMq = window.matchMedia?.('(prefers-reduced-motion: reduce)');
    const pointerMq = window.matchMedia?.('(pointer: coarse)');
    motionMq?.addEventListener?.('change', update);
    pointerMq?.addEventListener?.('change', update);

    return () => {
      window.removeEventListener('resize', update);
      window.removeEventListener('orientationchange', update);
      window.removeEventListener('arc-display-corners', updateCorners);
      vv?.removeEventListener('resize', update);
      vv?.removeEventListener('scroll', update);
      motionMq?.removeEventListener?.('change', update);
      pointerMq?.removeEventListener?.('change', update);
    };
  }, []);

  const os = useMemo(() => detectPlatformOS(), []);
  const isSimulatedPreview = override !== 'auto';

  const env = useMemo<DeviceEnvironment>(() => {
    const formFactor = resolveDeviceFormFactor(
      metrics.width,
      metrics.height,
      os,
      metrics.isTouch,
      override,
    );
    const simDims = isSimulatedPreview
      ? getSimulatedFrameDimensions(formFactor)
      : null;
    const effectiveTouch =
      metrics.isTouch ||
      formFactor === 'phone' ||
      formFactor === 'tablet-portrait' ||
      formFactor === 'tablet-landscape';
    const isPhone = formFactor === 'phone';
    const isTabletPortrait = formFactor === 'tablet-portrait';
    const isTabletLandscape = formFactor === 'tablet-landscape';
    const isTablet = isTabletPortrait || isTabletLandscape;
    const isDesktop = formFactor === 'desktop';
    const isMobileOS = os === 'ios' || os === 'ipados' || os === 'android';
    const cornerMetrics = resolveDisplayCornerMetrics({
      os,
      formFactor,
      mode: cornerMode,
      nativeCorners,
    });

    return {
      os,
      formFactor,
      isPhone,
      isTablet,
      isTabletPortrait,
      isTabletLandscape,
      isDesktop,
      isMobileOS,
      isTouch: effectiveTouch,
      isMacLike: isAppleShortcutPlatform(os),
      prefersReducedMotion: metrics.prefersReducedMotion,
      keyboardOffset: metrics.keyboardOffset,
      viewportWidth: simDims ? simDims.width : metrics.width,
      viewportHeight: simDims ? simDims.height : metrics.height,
      isSimulatedPreview,
      cornerMode,
      cornerMetrics,
    };
  }, [metrics, os, override, isSimulatedPreview, cornerMode, nativeCorners]);

  useEffect(() => {
    const root = document.documentElement;
    root.dataset.device = env.formFactor;
    root.dataset.os = env.os;
    root.dataset.touch = env.isTouch ? 'true' : 'false';
    root.dataset.simulatedPreview = env.isSimulatedPreview ? 'true' : 'false';
    root.dataset.cornerMode = env.cornerMode;
    root.style.setProperty('--arc-keyboard-offset', `${env.keyboardOffset}px`);
    root.style.setProperty('--arc-corner-tl', `${env.cornerMetrics.radii.topLeft}px`);
    root.style.setProperty('--arc-corner-tr', `${env.cornerMetrics.radii.topRight}px`);
    root.style.setProperty('--arc-corner-bl', `${env.cornerMetrics.radii.bottomLeft}px`);
    root.style.setProperty('--arc-corner-br', `${env.cornerMetrics.radii.bottomRight}px`);
    root.style.setProperty('--arc-corner-inset-top-x', `${env.cornerMetrics.topInsetX}px`);
    root.style.setProperty('--arc-corner-inset-top-y', `${env.cornerMetrics.topInsetY}px`);
    root.style.setProperty('--arc-corner-inset-bottom-x', `${env.cornerMetrics.bottomInsetX}px`);
    root.style.setProperty('--arc-corner-inset-bottom-y', `${env.cornerMetrics.bottomInsetY}px`);
    root.style.setProperty(
      '--arc-corner-concentric-radius',
      `${env.cornerMetrics.concentricRadius}px`,
    );
  }, [env]);

  return env;
}
