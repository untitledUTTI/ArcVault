import React, { useEffect, useRef, useState } from 'react';
import {
  BookmarkPlus,
  Camera,
  Eye,
  EyeOff,
  GraduationCap,
  Layers,
  MessageSquare,
  Move,
  Redo2,
  Undo2,
} from 'lucide-react';
import { resolveFreeCursorDisabled } from '../core/freeCursor';
import type { EditorFormat, HapticPattern } from '../types/archive';

interface MobileQuickFormatBarProps {
  isZh?: boolean;
  inRevisionMode?: boolean;
  keyboardDocked?: boolean;
  readOnly: boolean;
  activeFormat: EditorFormat;
  splitPreview: boolean;
  canUndo: boolean;
  canRedo: boolean;
  openAnnotationCount: number;
  phrasebankActive: boolean;
  freeCursorDisabled?: boolean;
  onFreeCursorStart?: () => boolean;
  onFreeCursorMove?: (dx: number, dy: number) => void;
  onFreeCursorEnd?: (cancelled: boolean) => void;
  onUndo: () => void;
  onRedo: () => void;
  onInsertSnippet: (snippet: string, wrapPair?: [string, string]) => void;
  onToggleFormat: () => void;
  onToggleSplitPreview: () => void;
  onOpenAnnotations: () => void;
  onTogglePhrasebank: () => void;
  onOpenDocumentLayout?: () => void;
  onOpenCameraScan: () => void;
  onSaveMilestone: () => void;
  onHaptic: (pattern: HapticPattern) => void;
}

export const MobileQuickFormatBar: React.FC<MobileQuickFormatBarProps> = ({
  isZh = true,
  inRevisionMode = false,
  keyboardDocked = false,
  readOnly,
  activeFormat,
  splitPreview,
  canUndo,
  canRedo,
  openAnnotationCount,
  phrasebankActive,
  freeCursorDisabled,
  onFreeCursorStart,
  onFreeCursorMove,
  onFreeCursorEnd,
  onUndo,
  onRedo,
  onInsertSnippet,
  onToggleFormat,
  onToggleSplitPreview,
  onOpenAnnotations,
  onTogglePhrasebank,
  onOpenDocumentLayout,
  onOpenCameraScan,
  onSaveMilestone,
  onHaptic,
}) => {
  const freeCursorBtnRef = useRef<HTMLButtonElement | null>(null);
  const activePointerIdRef = useRef<number | null>(null);
  const lastPointRef = useRef<{ x: number; y: number } | null>(null);
  const draggingRef = useRef(false);
  const [freeCursorDragging, setFreeCursorDragging] = useState(false);

  const isFreeCursorDisabled =
    freeCursorDisabled ??
    resolveFreeCursorDisabled({
      readOnly,
      inRevisionMode,
      splitPreview,
    });

  const latestCallbacksRef = useRef({
    onFreeCursorStart,
    onFreeCursorMove,
    onFreeCursorEnd,
  });
  latestCallbacksRef.current = {
    onFreeCursorStart,
    onFreeCursorMove,
    onFreeCursorEnd,
  };

  useEffect(() => {
    const btn = freeCursorBtnRef.current;
    if (!btn) return;
    const preventTouch = (e: TouchEvent) => {
      if (!isFreeCursorDisabled) {
        e.preventDefault();
      }
    };
    btn.addEventListener('touchstart', preventTouch, { passive: false });
    btn.addEventListener('touchmove', preventTouch, { passive: false });
    return () => {
      btn.removeEventListener('touchstart', preventTouch);
      btn.removeEventListener('touchmove', preventTouch);
    };
  }, [isFreeCursorDisabled]);

  const finishDrag = (cancelled: boolean) => {
    if (!draggingRef.current) return;
    draggingRef.current = false;
    activePointerIdRef.current = null;
    lastPointRef.current = null;
    setFreeCursorDragging(false);
    latestCallbacksRef.current.onFreeCursorEnd?.(cancelled);
  };

  useEffect(() => {
    const onBlur = () => {
      if (draggingRef.current) {
        finishDrag(true);
      }
    };
    const onVisibility = () => {
      if (document.hidden && draggingRef.current) {
        finishDrag(true);
      }
    };
    window.addEventListener('blur', onBlur);
    document.addEventListener('visibilitychange', onVisibility);
    return () => {
      window.removeEventListener('blur', onBlur);
      document.removeEventListener('visibilitychange', onVisibility);
      if (draggingRef.current) {
        draggingRef.current = false;
        activePointerIdRef.current = null;
        lastPointRef.current = null;
        latestCallbacksRef.current.onFreeCursorEnd?.(true);
      }
    };
  }, []);

  useEffect(() => {
    if (isFreeCursorDisabled && draggingRef.current) {
      finishDrag(true);
    }
  }, [isFreeCursorDisabled]);

  return (
    <div
      className={`arc-mobile-quickbar ${inRevisionMode ? 'is-revision-bar' : ''} ${keyboardDocked ? 'is-keyboard-docked' : ''}`}
      data-tour="mobile-format-bar"
      role="toolbar"
      aria-label={isZh ? '移动端快捷学术工具栏' : 'Mobile Quick Format Bar'}
      onMouseDown={(e) => e.preventDefault()}
    >
      <div className="arc-mobile-quickbar-scroll">
        <button
          type="button"
          className="arc-quick-btn"
          disabled={!canUndo || readOnly}
          onClick={() => {
            onHaptic('light');
            onUndo();
          }}
          aria-label={isZh ? '撤销' : 'Undo'}
        >
          <Undo2 size={15} />
        </button>

        <button
          type="button"
          className="arc-quick-btn"
          disabled={!canRedo || readOnly}
          onClick={() => {
            onHaptic('light');
            onRedo();
          }}
          aria-label={isZh ? '重做' : 'Redo'}
        >
          <Redo2 size={15} />
        </button>

        <button
          ref={freeCursorBtnRef}
          type="button"
          tabIndex={-1}
          disabled={isFreeCursorDisabled}
          className={`arc-quick-btn arc-quick-free-cursor-btn ${freeCursorDragging ? 'is-active' : ''}`}
          aria-label={isZh ? '自由光标' : 'Free Cursor'}
          title={isZh ? '按住拖动自由光标' : 'Hold and drag free cursor'}
          onMouseDown={(e) => e.preventDefault()}
          onPointerDown={(e) => {
            if (isFreeCursorDisabled || activePointerIdRef.current !== null) return;
            e.preventDefault();
            e.stopPropagation();
            const started = latestCallbacksRef.current.onFreeCursorStart?.() ?? false;
            if (!started) return;
            activePointerIdRef.current = e.pointerId;
            lastPointRef.current = { x: e.clientX, y: e.clientY };
            draggingRef.current = true;
            setFreeCursorDragging(true);
            try {
              e.currentTarget.setPointerCapture(e.pointerId);
            } catch {
              // ignore pointer capture unavailability in simulated environments
            }
          }}
          onPointerMove={(e) => {
            if (
              !draggingRef.current ||
              activePointerIdRef.current !== e.pointerId ||
              !lastPointRef.current
            ) {
              return;
            }
            e.preventDefault();
            e.stopPropagation();
            const dx = e.clientX - lastPointRef.current.x;
            const dy = e.clientY - lastPointRef.current.y;
            lastPointRef.current = { x: e.clientX, y: e.clientY };
            latestCallbacksRef.current.onFreeCursorMove?.(dx, dy);
          }}
          onPointerUp={(e) => {
            if (activePointerIdRef.current !== e.pointerId) return;
            e.preventDefault();
            e.stopPropagation();
            finishDrag(false);
            try {
              if (e.currentTarget.hasPointerCapture(e.pointerId)) {
                e.currentTarget.releasePointerCapture(e.pointerId);
              }
            } catch {
              // ignore
            }
          }}
          onPointerCancel={(e) => {
            if (activePointerIdRef.current !== e.pointerId) return;
            e.preventDefault();
            e.stopPropagation();
            finishDrag(true);
          }}
          onLostPointerCapture={(e) => {
            if (activePointerIdRef.current !== e.pointerId) return;
            finishDrag(true);
          }}
        >
          <Move size={15} />
        </button>

        <span className="arc-quick-sep" />

        <button
          type="button"
          className="arc-quick-btn arc-quick-mono"
          disabled={readOnly}
          onClick={() => {
            onHaptic('selection');
            onInsertSnippet(isZh ? '**粗体**' : '**bold**', ['**', '**']);
          }}
        >
          B
        </button>

        <button
          type="button"
          className="arc-quick-btn arc-quick-mono"
          disabled={readOnly}
          onClick={() => {
            onHaptic('selection');
            onInsertSnippet('$x$', ['$', '$']);
          }}
        >
          $
        </button>

        <button
          type="button"
          className="arc-quick-btn arc-quick-mono"
          disabled={readOnly}
          onClick={() => {
            onHaptic('selection');
            onInsertSnippet('\n$$\nE = mc^2\n$$\n', ['\n$$\n', '\n$$\n']);
          }}
        >
          $$
        </button>

        <button
          type="button"
          className="arc-quick-btn arc-quick-mono"
          disabled={readOnly}
          onClick={() => {
            onHaptic('selection');
            onInsertSnippet(activeFormat === 'latex' ? '\\section{}' : '## ');
          }}
        >
          #
        </button>

        <button
          type="button"
          className="arc-quick-btn arc-quick-mono"
          disabled={readOnly}
          onClick={() => {
            onHaptic('selection');
            onInsertSnippet('> ');
          }}
        >
          &gt;
        </button>

        <span className="arc-quick-sep" />

        <button
          type="button"
          className="arc-quick-btn arc-quick-pill"
          onClick={() => {
            onHaptic('selection');
            onToggleFormat();
          }}
        >
          {activeFormat === 'markdown' ? 'MD' : 'LaTeX'}
        </button>

        <button
          type="button"
          data-tour="format-preview-btn"
          className={`arc-quick-btn arc-quick-pill ${splitPreview ? 'is-active' : ''}`}
          onClick={() => {
            onHaptic('selection');
            onToggleSplitPreview();
          }}
        >
          {splitPreview ? <EyeOff size={14} /> : <Eye size={14} />}
          <span>{splitPreview ? (isZh ? '编辑' : 'Edit') : isZh ? '预览' : 'Preview'}</span>
        </button>

        <button
          type="button"
          className={`arc-quick-btn arc-quick-pill ${inRevisionMode ? 'is-active' : ''}`}
          onClick={() => {
            onHaptic('light');
            onOpenAnnotations();
          }}
        >
          <MessageSquare size={14} />
          <span>
            {inRevisionMode
              ? isZh
                ? '退出审阅模式'
                : 'Exit Review Mode'
              : isZh
                ? '审阅'
                : 'Review'}
          </span>
          {!inRevisionMode && openAnnotationCount > 0 && (
            <span className="arc-quick-badge">{openAnnotationCount}</span>
          )}
        </button>

        <button
          type="button"
          className={`arc-quick-btn arc-quick-pill ${phrasebankActive ? 'is-active' : ''}`}
          onClick={() => {
            onHaptic('light');
            onTogglePhrasebank();
          }}
        >
          <GraduationCap size={14} />
          <span>{isZh ? '句库' : 'Phrases'}</span>
        </button>

        {onOpenDocumentLayout && (
          <button
            type="button"
            className="arc-quick-btn arc-quick-pill"
            onClick={() => {
              onHaptic('light');
              onOpenDocumentLayout();
            }}
          >
            <Layers size={14} />
            <span>{isZh ? '结构' : 'Layout'}</span>
          </button>
        )}

        <button
          type="button"
          className="arc-quick-btn arc-quick-pill"
          onClick={() => {
            onHaptic('light');
            onOpenCameraScan();
          }}
        >
          <Camera size={14} />
          <span>{isZh ? '扫描' : 'Scan'}</span>
        </button>

        <button
          type="button"
          className="arc-quick-btn arc-quick-pill is-primary"
          onClick={() => {
            onHaptic('success');
            onSaveMilestone();
          }}
        >
          <BookmarkPlus size={14} />
          <span>{isZh ? '快照' : 'Snap'}</span>
        </button>
      </div>
    </div>
  );
};
