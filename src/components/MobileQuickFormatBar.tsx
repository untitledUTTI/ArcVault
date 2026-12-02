import React, { useEffect, useRef, useState } from 'react';
import {
  BookmarkPlus,
  Camera,
  ChevronUp,
  Eye,
  EyeOff,
  GraduationCap,
  Layers,
  MessageSquare,
  Move,
  Redo2,
  Undo2,
  X,
} from 'lucide-react';
import { resolveFreeCursorDisabled } from '../core/freeCursor';
import {
  QUICK_FORMAT_CATEGORIES,
  type QuickFormatCategoryId,
  type QuickFormatCommandId,
  type QuickFormatOptions,
} from '../core/quickFormat';
import type { EditorFormat, HapticPattern } from '../types/archive';

interface MobileQuickFormatBarProps {
  isZh?: boolean;
  inRevisionMode?: boolean;
  keyboardDocked?: boolean;
  showFormatCategories?: boolean;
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
  onInsertSnippet?: (snippet: string, wrapPair?: [string, string]) => void;
  onApplyFormat?: (commandId: QuickFormatCommandId, options?: QuickFormatOptions) => void;
  onToggleFormat: () => void;
  onToggleSplitPreview: () => void;
  onOpenAnnotations: () => void;
  onTogglePhrasebank: () => void;
  onOpenDocumentLayout?: () => void;
  onOpenCameraScan: () => void;
  onSaveMilestone: () => void;
  onHaptic: (pattern: HapticPattern) => void;
}

const TABLE_GRID_ROWS = 6;
const TABLE_GRID_COLS = 6;

export const MobileQuickFormatBar: React.FC<MobileQuickFormatBarProps> = ({
  isZh = true,
  inRevisionMode = false,
  keyboardDocked = false,
  showFormatCategories,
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
  onApplyFormat,
  onToggleFormat,
  onToggleSplitPreview,
  onOpenAnnotations,
  onTogglePhrasebank,
  onOpenDocumentLayout,
  onOpenCameraScan,
  onSaveMilestone,
  onHaptic,
}) => {
  const barRef = useRef<HTMLDivElement | null>(null);
  const freeCursorBtnRef = useRef<HTMLButtonElement | null>(null);
  const activePointerIdRef = useRef<number | null>(null);
  const lastPointRef = useRef<{ x: number; y: number } | null>(null);
  const draggingRef = useRef(false);
  const [freeCursorDragging, setFreeCursorDragging] = useState(false);
  const [activeCategory, setActiveCategory] = useState<QuickFormatCategoryId | null>(null);
  const [tableHover, setTableHover] = useState<{ rows: number; cols: number }>({
    rows: 3,
    cols: 3,
  });

  const formatGroupVisible = showFormatCategories ?? keyboardDocked;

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
    if (!formatGroupVisible || readOnly) {
      setActiveCategory(null);
    }
  }, [formatGroupVisible, readOnly]);

  useEffect(() => {
    if (!activeCategory) return;
    const onPointerDown = (e: PointerEvent) => {
      if (barRef.current?.contains(e.target as Node)) return;
      setActiveCategory(null);
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setActiveCategory(null);
    };
    window.addEventListener('pointerdown', onPointerDown, true);
    window.addEventListener('keydown', onKeyDown);
    return () => {
      window.removeEventListener('pointerdown', onPointerDown, true);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [activeCategory]);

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

  const executeFormatAction = (
    commandId: QuickFormatCommandId,
    options?: QuickFormatOptions,
  ) => {
    onHaptic('selection');
    if (onApplyFormat) {
      onApplyFormat(commandId, options);
    } else if (onInsertSnippet) {
      onInsertSnippet('');
    }
    setActiveCategory(null);
  };

  const activeCategoryMeta = activeCategory
    ? QUICK_FORMAT_CATEGORIES.find((c) => c.id === activeCategory) ?? null
    : null;

  return (
    <div
      ref={barRef}
      className={`arc-mobile-quickbar ${inRevisionMode ? 'is-revision-bar' : ''} ${keyboardDocked ? 'is-keyboard-docked' : ''}`}
      data-tour="mobile-format-bar"
      role="toolbar"
      aria-label={isZh ? '移动端快捷学术工具栏' : 'Mobile Quick Format Bar'}
      onMouseDown={(e) => e.preventDefault()}
    >
      {formatGroupVisible && activeCategoryMeta && !readOnly && (
        <div
          className="arc-quick-popover"
          role="dialog"
          aria-label={isZh ? activeCategoryMeta.labelZh : activeCategoryMeta.labelEn}
          onMouseDown={(e) => e.preventDefault()}
        >
          <div className="arc-quick-popover-header">
            <span className="arc-quick-popover-title">
              {isZh ? activeCategoryMeta.labelZh : activeCategoryMeta.labelEn}
              <span className="arc-quick-popover-mode">
                {activeFormat === 'latex' ? 'LaTeX' : 'MD'}
              </span>
            </span>
            <button
              type="button"
              className="arc-quick-popover-close"
              aria-label={isZh ? '关闭菜单' : 'Close menu'}
              onClick={() => setActiveCategory(null)}
            >
              <X size={14} />
            </button>
          </div>

          {activeCategoryMeta.id === 'tableMath' && (
            <div className="arc-quick-table-picker">
              <div className="arc-quick-table-picker-label">
                {isZh
                  ? `插入 ${tableHover.rows} × ${tableHover.cols} 表格`
                  : `Insert ${tableHover.rows} × ${tableHover.cols} Table`}
              </div>
              <div
                className="arc-quick-table-grid"
                style={{ gridTemplateColumns: `repeat(${TABLE_GRID_COLS}, 1fr)` }}
                onMouseLeave={() => setTableHover({ rows: 3, cols: 3 })}
              >
                {Array.from({ length: TABLE_GRID_ROWS * TABLE_GRID_COLS }, (_, idx) => {
                  const r = Math.floor(idx / TABLE_GRID_COLS) + 1;
                  const c = (idx % TABLE_GRID_COLS) + 1;
                  const active = r <= tableHover.rows && c <= tableHover.cols;
                  return (
                    <button
                      key={`${r}-${c}`}
                      type="button"
                      className={`arc-quick-table-cell ${active ? 'is-selected' : ''}`}
                      aria-label={`${r} x ${c}`}
                      onMouseEnter={() => setTableHover({ rows: r, cols: c })}
                      onFocus={() => setTableHover({ rows: r, cols: c })}
                      onClick={() => executeFormatAction('tableGrid', { rows: r, cols: c })}
                    />
                  );
                })}
              </div>
            </div>
          )}

          <div className="arc-quick-popover-grid">
            {activeCategoryMeta.actions.map((action) => (
              <button
                key={action.id}
                type="button"
                className="arc-quick-popover-action"
                onClick={() => executeFormatAction(action.id)}
              >
                {action.shortTag && (
                  <span className="arc-quick-popover-tag">{action.shortTag}</span>
                )}
                <span className="arc-quick-popover-label">
                  {isZh ? action.labelZh : action.labelEn}
                </span>
              </button>
            ))}
          </div>
        </div>
      )}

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

        {formatGroupVisible && (
          <>
            <span className="arc-quick-sep" />
            {QUICK_FORMAT_CATEGORIES.map((cat) => {
              const isOpen = activeCategory === cat.id;
              return (
                <button
                  key={cat.id}
                  type="button"
                  className={`arc-quick-btn arc-quick-category ${isOpen ? 'is-active' : ''}`}
                  disabled={readOnly}
                  aria-expanded={isOpen}
                  onClick={() => {
                    onHaptic('selection');
                    setActiveCategory((prev) => (prev === cat.id ? null : cat.id));
                  }}
                >
                  <span>{isZh ? cat.labelZh : cat.labelEn}</span>
                  <ChevronUp
                    size={12}
                    className={`arc-quick-category-chevron ${isOpen ? 'is-open' : ''}`}
                  />
                </button>
              );
            })}
          </>
        )}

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
