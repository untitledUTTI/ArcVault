import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Check, RotateCw, Sparkles, X } from 'lucide-react';
import type {
  AiInlineRevisionResult,
  InlineRevisionStage,
  RelativeHighlightSpan,
} from '../core/aiInlineRevision';
import type { HapticPattern, MonetSettings, ThemeId } from '../types/archive';

export interface AiInlineAuraPalette {
  mode: 'classic-rainbow' | 'themed';
  borderStops: [string, string, string, string];
  noiseRgb: [number, number, number];
  noiseAccentRgb: [number, number, number];
  particleColor: string;
  markOriginalBg: string;
  markOriginalGlow: string;
  markRevisedBg: string;
  markRevisedGlow: string;
  scrimBg: string;
}

function hexToRgbTuple(hex: string): [number, number, number] {
  const clean = hex.replace('#', '').trim();
  if (clean.length === 3) {
    const r = parseInt(clean[0] + clean[0], 16);
    const g = parseInt(clean[1] + clean[1], 16);
    const b = parseInt(clean[2] + clean[2], 16);
    return [r, g, b];
  }
  if (clean.length >= 6) {
    const r = parseInt(clean.slice(0, 2), 16);
    const g = parseInt(clean.slice(2, 4), 16);
    const b = parseInt(clean.slice(4, 6), 16);
    if (!Number.isNaN(r) && !Number.isNaN(g) && !Number.isNaN(b)) {
      return [r, g, b];
    }
  }
  return [59, 91, 219];
}

export function resolveInlineAuraPalette(
  theme: ThemeId,
  monet?: MonetSettings,
): AiInlineAuraPalette {
  if (theme === 'light') {
    return {
      mode: 'classic-rainbow',
      borderStops: ['#3B5BDB', '#4F46E5', '#D97706', '#0EA5E9'],
      noiseRgb: [59, 91, 219],
      noiseAccentRgb: [79, 70, 229],
      particleColor: 'rgba(59, 91, 219, 0.2)',
      markOriginalBg: 'rgba(217, 119, 6, 0.16)',
      markOriginalGlow: 'none',
      markRevisedBg: 'rgba(59, 91, 219, 0.14)',
      markRevisedGlow: 'none',
      scrimBg: '#ffffff',
    };
  }
  if (theme === 'dark') {
    return {
      mode: 'classic-rainbow',
      borderStops: ['#60A5FA', '#818CF8', '#FBBF24', '#38BDF8'],
      noiseRgb: [96, 165, 250],
      noiseAccentRgb: [129, 140, 248],
      particleColor: 'rgba(96, 165, 250, 0.2)',
      markOriginalBg: 'rgba(251, 191, 36, 0.18)',
      markOriginalGlow: 'none',
      markRevisedBg: 'rgba(96, 165, 250, 0.2)',
      markRevisedGlow: 'none',
      scrimBg: '#1a222e',
    };
  }
  if (theme === 'paper') {
    return {
      mode: 'themed',
      borderStops: ['#8C5A2B', '#B47843', '#D99B52', '#6B8F71'],
      noiseRgb: [140, 90, 43],
      noiseAccentRgb: [180, 120, 67],
      particleColor: 'rgba(140, 90, 43, 0.2)',
      markOriginalBg: 'rgba(180, 120, 67, 0.18)',
      markOriginalGlow: 'none',
      markRevisedBg: 'rgba(107, 143, 113, 0.18)',
      markRevisedGlow: 'none',
      scrimBg: '#fffdf7',
    };
  }
  if (theme === 'm3-expressive') {
    const seedRgb = hexToRgbTuple(monet?.seedColor ?? '#6750a4');
    const isDark = monet?.isDark ?? false;
    return {
      mode: 'themed',
      borderStops: [monet?.seedColor ?? '#6750A4', '#7D5260', '#9B5DE5', '#38BDF8'],
      noiseRgb: seedRgb,
      noiseAccentRgb: [125, 82, 96],
      particleColor: `rgba(${seedRgb[0]}, ${seedRgb[1]}, ${seedRgb[2]}, 0.2)`,
      markOriginalBg: 'rgba(217, 119, 6, 0.16)',
      markOriginalGlow: 'none',
      markRevisedBg: `rgba(${seedRgb[0]}, ${seedRgb[1]}, ${seedRgb[2]}, 0.18)`,
      markRevisedGlow: 'none',
      scrimBg: isDark ? '#1d1629' : '#ffffff',
    };
  }
  if (theme === 'celestial-optics') {
    return {
      mode: 'themed',
      borderStops: ['#7DD3FC', '#C4B5FD', '#F472B6', '#38BDF8'],
      noiseRgb: [125, 211, 252],
      noiseAccentRgb: [196, 181, 253],
      particleColor: 'rgba(125, 211, 252, 0.2)',
      markOriginalBg: 'rgba(244, 114, 182, 0.18)',
      markOriginalGlow: 'none',
      markRevisedBg: 'rgba(125, 211, 252, 0.18)',
      markRevisedGlow: 'none',
      scrimBg: 'rgba(14, 21, 44, 0.92)',
    };
  }
  return {
    mode: 'themed',
    borderStops: ['#38BDF8', '#818CF8', '#2DD4BF', '#FBBF24'],
    noiseRgb: [56, 189, 248],
    noiseAccentRgb: [45, 212, 191],
    particleColor: 'rgba(56, 189, 248, 0.2)',
    markOriginalBg: 'rgba(251, 191, 36, 0.18)',
    markOriginalGlow: 'none',
    markRevisedBg: 'rgba(45, 212, 191, 0.18)',
    markRevisedGlow: 'none',
    scrimBg: 'rgba(12, 19, 34, 0.92)',
  };
}

function renderHighlightedSegments(
  text: string,
  spans: RelativeHighlightSpan[],
  variant: 'original' | 'revised',
): React.ReactNode {
  if (!text) return '\u200B';
  if (!spans.length) return text;

  const sorted = [...spans]
    .map((s) => ({
      start: Math.max(0, Math.min(text.length, s.start)),
      end: Math.max(0, Math.min(text.length, s.end)),
    }))
    .filter((s) => s.end > s.start)
    .sort((a, b) => a.start - b.start);

  const nodes: React.ReactNode[] = [];
  let cursor = 0;

  sorted.forEach((sp, idx) => {
    if (sp.start > cursor) {
      nodes.push(text.slice(cursor, sp.start));
    }
    const segStart = Math.max(cursor, sp.start);
    if (sp.end > segStart) {
      nodes.push(
        <mark
          key={`hl-${idx}-${segStart}`}
          className={`arc-ai-rev-mark is-${variant}`}
        >
          {text.slice(segStart, sp.end)}
        </mark>,
      );
      cursor = sp.end;
    }
  });

  if (cursor < text.length) {
    nodes.push(text.slice(cursor));
  }
  return nodes;
}

export interface AiInlineRevisionCardProps {
  theme: ThemeId;
  monet?: MonetSettings;
  isZh: boolean;
  phase: 'generating' | 'ready';
  stage: InlineRevisionStage;
  originalContainerText: string;
  result: AiInlineRevisionResult | null;
  shouldAutoDemo: boolean;
  onAutoDemoFinished?: () => void;
  onConfirmReplace: () => void;
  onRegenerate: () => void;
  onDiscard: () => void;
  onHaptic?: (pattern: HapticPattern) => void;
  onHeightChange?: () => void;
  labels: {
    thinkingSkills: string;
    thinkingPhrasebank: string;
    thinkingConstraints: string;
    thinkingCoherence: string;
    phrasebankMatched: string;
    phrasebankFallback: string;
    tabOriginal: string;
    tabAi: string;
    swipeHint: string;
    confirmReplace: string;
    regenerate: string;
    discard: string;
  };
}

export const AiInlineRevisionCard: React.FC<AiInlineRevisionCardProps> = ({
  theme,
  monet,
  isZh,
  phase,
  stage,
  originalContainerText,
  result,
  shouldAutoDemo,
  onAutoDemoFinished,
  onConfirmReplace,
  onRegenerate,
  onDiscard,
  onHaptic,
  onHeightChange,
  labels,
}) => {
  const palette = useMemo(() => resolveInlineAuraPalette(theme, monet), [theme, monet]);
  const viewportRef = useRef<HTMLDivElement>(null);
  const origPaneRef = useRef<HTMLDivElement>(null);
  const aiPaneRef = useRef<HTMLDivElement>(null);

  const [paneHeight, setPaneHeight] = useState<number>(48);
  const [activeSide, setActiveSide] = useState<'original' | 'ai'>('original');
  const [dragRatio, setDragRatio] = useState<number | null>(null);
  const dragStartRef = useRef<{ x: number; y: number; baseProg: number; decided: boolean } | null>(
    null,
  );
  const wheelAccRef = useRef(0);
  const wheelTimerRef = useRef<number | null>(null);

  const stageLabel = useMemo(() => {
    switch (stage) {
      case 'skills':
        return labels.thinkingSkills;
      case 'phrasebank':
        return labels.thinkingPhrasebank;
      case 'constraints':
        return labels.thinkingConstraints;
      case 'coherence':
      default:
        return labels.thinkingCoherence;
    }
  }, [stage, labels]);

  const remeasureHeights = useCallback(() => {
    const origH = origPaneRef.current?.scrollHeight ?? 0;
    const aiH = aiPaneRef.current?.scrollHeight ?? 0;
    const nextH = Math.max(40, origH, aiH);
    setPaneHeight((prev) => {
      if (Math.abs(prev - nextH) > 0.5) {
        onHeightChange?.();
        return nextH;
      }
      return prev;
    });
  }, [onHeightChange]);

  useEffect(() => {
    remeasureHeights();
    if (typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(remeasureHeights);
    if (origPaneRef.current) ro.observe(origPaneRef.current);
    if (aiPaneRef.current) ro.observe(aiPaneRef.current);
    return () => ro.disconnect();
  }, [remeasureHeights, phase, result, originalContainerText]);

  // Show AI result immediately when ready for maximum efficiency
  useEffect(() => {
    if (phase === 'ready' && result) {
      setActiveSide('ai');
      setDragRatio(null);
      if (shouldAutoDemo) {
        onAutoDemoFinished?.();
      }
      onHaptic?.('success');
    } else {
      setActiveSide('original');
      setDragRatio(null);
    }
  }, [phase, result, shouldAutoDemo, onAutoDemoFinished, onHaptic]);

  useEffect(() => {
    return () => {
      if (wheelTimerRef.current !== null) {
        window.clearTimeout(wheelTimerRef.current);
      }
    };
  }, []);

  const progress = dragRatio ?? (activeSide === 'ai' ? 1 : 0);

  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (phase !== 'ready') return;
    const target = e.target as HTMLElement | null;
    if (target?.closest('button')) return;
    if (e.button !== 0 && e.pointerType === 'mouse') return;
    dragStartRef.current = {
      x: e.clientX,
      y: e.clientY,
      baseProg: activeSide === 'ai' ? 1 : 0,
      decided: false,
    };
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const start = dragStartRef.current;
    if (!start || phase !== 'ready') return;
    const dx = e.clientX - start.x;
    const dy = e.clientY - start.y;
    if (!start.decided) {
      if (Math.hypot(dx, dy) < 6) return;
      if (Math.abs(dy) > Math.abs(dx) * 1.15) {
        dragStartRef.current = null;
        return;
      }
      start.decided = true;
      e.currentTarget.setPointerCapture?.(e.pointerId);
    }
    const vpW = Math.max(120, viewportRef.current?.clientWidth ?? 320);
    setDragRatio(Math.max(0, Math.min(1, start.baseProg - dx / vpW)));
  };

  const handlePointerUp = () => {
    const start = dragStartRef.current;
    dragStartRef.current = null;
    if (!start || !start.decided) return;
    const nextSide = (dragRatio ?? (activeSide === 'ai' ? 1 : 0)) >= 0.45 ? 'ai' : 'original';
    setDragRatio(null);
    if (nextSide !== activeSide) {
      setActiveSide(nextSide);
      onHaptic?.('light');
    }
  };

  const handleWheel = (e: React.WheelEvent<HTMLDivElement>) => {
    if (phase !== 'ready') return;
    if (Math.abs(e.deltaX) <= Math.abs(e.deltaY) || Math.abs(e.deltaX) < 2) return;
    e.preventDefault();
    wheelAccRef.current += e.deltaX;
    if (wheelTimerRef.current !== null) {
      window.clearTimeout(wheelTimerRef.current);
    }
    wheelTimerRef.current = window.setTimeout(() => {
      const dx = wheelAccRef.current;
      wheelAccRef.current = 0;
      wheelTimerRef.current = null;
      if (dx > 24 && activeSide !== 'ai') {
        setActiveSide('ai');
        onHaptic?.('light');
      } else if (dx < -24 && activeSide !== 'original') {
        setActiveSide('original');
        onHaptic?.('light');
      }
    }, 80);
  };

  const cardCssVars = {
    '--arc-ai-mark-orig-bg': palette.markOriginalBg,
    '--arc-ai-mark-rev-bg': palette.markRevisedBg,
  } as React.CSSProperties;

  return (
    <div
      className={`arc-ai-rev-card is-${phase}`}
      style={cardCssVars}
      onMouseDown={(e) => e.stopPropagation()}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={handlePointerUp}
      onPointerCancel={handlePointerUp}
      onWheel={handleWheel}
    >
      {/* Plain Header */}
      <div className="arc-ai-rev-header">
        <div className="arc-ai-rev-header-left">
          <Sparkles size={13} className="arc-ai-rev-sparkle" />
          {phase === 'generating' ? (
            <span className="arc-ai-rev-stage-text">{stageLabel}</span>
          ) : (
            <div className="arc-ai-rev-tabs" role="tablist">
              <button
                type="button"
                role="tab"
                aria-selected={activeSide === 'original'}
                className={`arc-ai-rev-tab ${activeSide === 'original' ? 'is-active' : ''}`}
                onClick={() => {
                  onHaptic?.('selection');
                  setDragRatio(null);
                  setActiveSide('original');
                }}
              >
                {labels.tabOriginal}
              </button>
              <button
                type="button"
                role="tab"
                aria-selected={activeSide === 'ai'}
                className={`arc-ai-rev-tab ${activeSide === 'ai' ? 'is-active' : ''}`}
                onClick={() => {
                  onHaptic?.('selection');
                  setDragRatio(null);
                  setActiveSide('ai');
                }}
              >
                {labels.tabAi}
              </button>
            </div>
          )}
        </div>

        {phase === 'ready' && result && (
          <span
            className={`arc-ai-rev-status-whisper ${result.phrasebankFallback ? 'is-fallback' : ''}`}
            title={result.phrasebankReason}
          >
            {result.phrasebankFallback ? labels.phrasebankFallback : labels.phrasebankMatched}
            {result.appliedSkillNames.length > 0
              ? ` · Skills ×${result.appliedSkillNames.length}`
              : ''}
          </span>
        )}
      </div>

      {/* Horizontal Swipe Viewport (Original left, AI right; height = max(orig, ai)) */}
      <div
        ref={viewportRef}
        className="arc-ai-rev-viewport"
        style={{ height: paneHeight }}
      >
        <div
          className={`arc-ai-rev-pane is-original ${dragRatio !== null ? 'is-dragging' : ''}`}
          ref={origPaneRef}
          aria-hidden={phase === 'ready' && activeSide !== 'original' && dragRatio === null}
          style={{
            transform: `translate3d(${(-progress * 100).toFixed(2)}%, 0, 0)`,
            opacity: progress > 0.985 ? 0 : 1,
          }}
        >
          <div className="arc-ai-rev-text">
            {result
              ? renderHighlightedSegments(
                  result.originalContainerText,
                  result.originalHighlightSpans,
                  'original',
                )
              : originalContainerText}
          </div>
        </div>

        <div
          className={`arc-ai-rev-pane is-ai ${dragRatio !== null ? 'is-dragging' : ''}`}
          ref={aiPaneRef}
          aria-hidden={phase !== 'ready' || (activeSide !== 'ai' && dragRatio === null)}
          style={{
            transform: `translate3d(${((1 - progress) * 100).toFixed(2)}%, 0, 0)`,
            opacity: phase === 'ready' && progress > 0.015 ? 1 : 0,
            pointerEvents: phase === 'ready' && activeSide === 'ai' ? 'auto' : 'none',
          }}
        >
          <div className="arc-ai-rev-text">
            {result
              ? renderHighlightedSegments(
                  result.revisedContainerText,
                  result.revisedHighlightSpans,
                  'revised',
                )
              : ''}
          </div>
        </div>
      </div>

      {/* Plain Footer Actions */}
      <div className="arc-ai-rev-footer">
        <span className="arc-ai-rev-hint">
          {phase === 'generating'
            ? isZh
              ? '正在生成并执行连贯性检验...'
              : 'Generating & verifying coherence...'
            : labels.swipeHint}
        </span>
        <div className="arc-ai-rev-actions">
          <button
            type="button"
            className="arc-btn arc-ai-rev-btn"
            onClick={() => {
              onHaptic?.('light');
              onDiscard();
            }}
          >
            <X size={12} />
            <span>{labels.discard}</span>
          </button>
          <button
            type="button"
            className="arc-btn arc-ai-rev-btn"
            disabled={phase === 'generating'}
            onClick={() => {
              onHaptic?.('medium');
              onRegenerate();
            }}
          >
            <RotateCw size={12} className={phase === 'generating' ? 'arc-spin' : ''} />
            <span>{labels.regenerate}</span>
          </button>
          <button
            type="button"
            className="arc-btn arc-btn-primary arc-ai-rev-btn"
            disabled={phase !== 'ready' || !result}
            onClick={() => {
              onHaptic?.('success');
              onConfirmReplace();
            }}
          >
            <Check size={12} />
            <span>{labels.confirmReplace}</span>
          </button>
        </div>
      </div>
    </div>
  );
};
