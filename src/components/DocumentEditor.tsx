import React, { useCallback, useEffect, useImperativeHandle, useRef } from 'react';
import { EditorState, StateEffect, StateField, RangeSetBuilder } from '@codemirror/state';
import { EditorView, Decoration, type DecorationSet, keymap } from '@codemirror/view';
import { markdown } from '@codemirror/lang-markdown';
import { defaultKeymap } from '@codemirror/commands';
import { estimateOffscreenAnchorTop } from '../core/annotationLayout';
import {
  type FreeCursorBounds,
  type FreeCursorSessionSnapshot,
  clampFreeCursorPoint,
  isCaretVisibleInBounds,
} from '../core/freeCursor';
import type { AnnotationItem, EditorFormat } from '../types/archive';

export interface AnchorGeometry {
  id: string;
  top: number;
  left: number;
  right: number;
  height: number;
}

export interface EditorSelectionInfo {
  from: number;
  to: number;
  selectedText: string;
  cursorPos: number;
  currentLineText: string;
  currentParagraph: string;
  paragraphStart: number;
  paragraphEnd: number;
}

export interface DocumentEditorHandle {
  insertAtCursor: (text: string) => void;
  replaceRange: (from: number, to: number, text: string) => void;
  selectAndScrollTo: (from: number, to: number, shouldFocus?: boolean) => void;
  getPositionTop: (pos: number) => number | null;
  focus: () => void;
  getFreeCursorSnapshot: (visibleBottomLimit?: number) => FreeCursorSessionSnapshot | null;
  setFreeCursorHidden: (hidden: boolean) => void;
  commitFreeCursorAtClientPoint: (clientX: number, clientY: number, fallbackPos?: number) => void;
  collapseFreeCursorToPos: (pos: number) => void;
  restoreFreeCursorSelection: (anchor: number, head: number) => void;
}

interface DocumentEditorProps {
  value: string;
  format: EditorFormat;
  readOnly: boolean;
  typographyKey?: string;
  annotations: AnnotationItem[];
  hoveredAnnotationId: string | null;
  selectedAnnotationId?: string | null;
  onChange: (nextText: string) => void;
  onHoverAnnotation: (id: string | null) => void;
  onClickAnnotation: (id: string) => void;
  onLongPressMenu?: (info: { x: number; y: number; annotationId: string | null }) => void;
  onAnchorsMeasured: (geometries: Record<string, AnchorGeometry>) => void;
  onSelectionChange?: (info: EditorSelectionInfo) => void;
  scrollContainerRef: React.RefObject<HTMLDivElement | null>;
}

function extractSelectionInfo(state: EditorState): EditorSelectionInfo {
  const main = state.selection.main;
  const from = Math.min(main.from, main.to);
  const to = Math.max(main.from, main.to);
  const cursorPos = main.head;
  const doc = state.doc;
  const currentLine = doc.lineAt(cursorPos);

  let startLineNum = currentLine.number;
  while (startLineNum > 1 && doc.line(startLineNum - 1).text.trim().length > 0) {
    startLineNum -= 1;
  }

  let endLineNum = currentLine.number;
  while (endLineNum < doc.lines && doc.line(endLineNum + 1).text.trim().length > 0) {
    endLineNum += 1;
  }

  const paragraphStart = doc.line(startLineNum).from;
  const paragraphEnd = doc.line(endLineNum).to;

  return {
    from,
    to,
    selectedText: from < to ? state.sliceDoc(from, to) : '',
    cursorPos,
    currentLineText: currentLine.text,
    currentParagraph: state.sliceDoc(paragraphStart, paragraphEnd),
    paragraphStart,
    paragraphEnd,
  };
}

const setDecorationsPayload = StateEffect.define<{
  annotations: AnnotationItem[];
  hoveredId: string | null;
  selectedId: string | null;
}>();

function buildDecorations(
  docLen: number,
  annotations: AnnotationItem[],
  hoveredId: string | null,
  selectedId: string | null,
  docText: string,
): DecorationSet {
  const ranges: Array<{ from: number; to: number; deco: Decoration }> = [];

  for (const ann of annotations) {
    if (ann.status === 'resolved' || ann.status === 'accepted' || ann.status === 'rejected') {
      continue;
    }
    const from = Math.max(0, Math.min(docLen, ann.anchorStart));
    const to = Math.max(from, Math.min(docLen, ann.anchorEnd));
    if (to <= from) continue;

    const baseCls = ann.type === 'comment' ? 'cm-arc-comment' : 'cm-arc-revision';
    const hoverCls = hoveredId === ann.id ? ' cm-arc-hovered' : '';
    const selectedCls = selectedId === ann.id ? ' cm-arc-selected' : '';
    ranges.push({
      from,
      to,
      deco: Decoration.mark({
        class: `${baseCls}${hoverCls}${selectedCls}`,
        attributes: { 'data-ann-id': ann.id },
      }),
    });
  }

  // Highlight protected Zotero / EndNote citation tokens
  if (docText.includes('[@')) {
    const citRegex = /\[@(?:zotero|endnote):\d{3}\]/g;
    for (const match of docText.matchAll(citRegex)) {
      const start = match.index ?? 0;
      const end = start + match[0].length;
      if (end <= docLen) {
        ranges.push({
          from: start,
          to: end,
          deco: Decoration.mark({
            class: 'cm-arc-citation-shield',
            attributes: { title: 'Protected Zotero/EndNote citation field' },
          }),
        });
      }
    }
  }

  ranges.sort((a, b) => a.from - b.from || a.to - b.to);
  const builder = new RangeSetBuilder<Decoration>();
  for (const r of ranges) {
    builder.add(r.from, r.to, r.deco);
  }
  return builder.finish();
}

const annotationDecoField = StateField.define<DecorationSet>({
  create() {
    return Decoration.none;
  },
  update(decos, tr) {
    for (const eff of tr.effects) {
      if (eff.is(setDecorationsPayload)) {
        return buildDecorations(
          tr.state.doc.length,
          eff.value.annotations,
          eff.value.hoveredId,
          eff.value.selectedId,
          tr.state.doc.toString(),
        );
      }
    }
    if (tr.docChanged) {
      return decos.map(tr.changes);
    }
    return decos;
  },
  provide: (f) => EditorView.decorations.from(f),
});

interface CachedLayoutRects {
  scrollerLeft: number;
  scrollerTop: number;
  scrollTop: number;
  contentTop: number;
  contentLeft: number;
  contentRight: number;
  contentHeight: number;
}

function readLayoutRects(view: EditorView, scroller: HTMLElement): CachedLayoutRects {
  const scrollerRect = scroller.getBoundingClientRect();
  const contentRect = view.contentDOM.getBoundingClientRect();
  const scrollTop = scroller.scrollTop;
  return {
    scrollerLeft: scrollerRect.left,
    scrollerTop: scrollerRect.top,
    scrollTop,
    contentTop: contentRect.top - scrollerRect.top + scrollTop,
    contentLeft: Math.round(contentRect.left - scrollerRect.left),
    contentRight: Math.round(contentRect.right - scrollerRect.left),
    contentHeight: Math.max(1, contentRect.height),
  };
}

function measurePosGeometryWithRects(
  view: EditorView,
  rects: CachedLayoutRects,
  fromPos: number,
  toPos: number,
): { top: number; left: number; right: number; height: number } | null {
  const docLen = view.state.doc.length;
  const safeFrom = Math.max(0, Math.min(docLen, fromPos));
  const safeTo = Math.max(safeFrom, Math.min(docLen, toPos));

  try {
    const cStart = view.coordsAtPos(safeFrom);
    if (cStart) {
      const cEnd = view.coordsAtPos(Math.max(safeFrom, safeTo - 1));
      return {
        top: Math.round(cStart.top - rects.scrollerTop + rects.scrollTop),
        left: Math.round(cStart.left - rects.scrollerLeft),
        right: Math.round((cEnd?.right ?? cStart.right) - rects.scrollerLeft),
        height: Math.round(Math.max(20, (cEnd?.bottom ?? cStart.bottom) - cStart.top)),
      };
    }
  } catch {
    // Fall back to lineBlockAt for off-screen virtualized positions
  }

  try {
    const block = view.lineBlockAt(safeFrom);
    return {
      top: Math.round(rects.contentTop + block.top),
      left: rects.contentLeft,
      right: Math.max(rects.contentLeft + 80, rects.contentRight - 24),
      height: Math.round(Math.max(20, block.height)),
    };
  } catch {
    return null;
  }
}

function measurePosGeometry(
  view: EditorView,
  scroller: HTMLElement,
  fromPos: number,
  toPos: number,
): { top: number; left: number; right: number; height: number } | null {
  return measurePosGeometryWithRects(view, readLayoutRects(view, scroller), fromPos, toPos);
}

export const DocumentEditor = React.forwardRef<DocumentEditorHandle, DocumentEditorProps>(({
  value,
  readOnly,
  typographyKey,
  annotations,
  hoveredAnnotationId,
  selectedAnnotationId = null,
  onChange,
  onHoverAnnotation,
  onClickAnnotation,
  onLongPressMenu,
  onAnchorsMeasured,
  onSelectionChange,
  scrollContainerRef,
}, ref) => {
  const hostRef = useRef<HTMLDivElement>(null);
  const viewRef = useRef<EditorView | null>(null);
  const anchorCacheRef = useRef<Record<string, AnchorGeometry>>({});
  const measureRafRef = useRef<number | null>(null);
  const pendingMeasureReasonRef = useRef<'scroll' | 'layout' | null>(null);
  const lastSelSigRef = useRef<string>('');
  const prevLayoutKeyRef = useRef<{
    annotations: AnnotationItem[];
    typographyKey?: string;
  }>({ annotations, typographyKey });
  const latestPropsRef = useRef({
    readOnly,
    annotations,
    hoveredAnnotationId,
    selectedAnnotationId,
    onChange,
    onHoverAnnotation,
    onClickAnnotation,
    onLongPressMenu,
    onAnchorsMeasured,
    onSelectionChange,
  });
  latestPropsRef.current = {
    readOnly,
    annotations,
    hoveredAnnotationId,
    selectedAnnotationId,
    onChange,
    onHoverAnnotation,
    onClickAnnotation,
    onLongPressMenu,
    onAnchorsMeasured,
    onSelectionChange,
  };

  useImperativeHandle(
    ref,
    () => ({
      insertAtCursor(text: string) {
        const view = viewRef.current;
        if (!view || latestPropsRef.current.readOnly) return;
        const main = view.state.selection.main;
        const from = Math.min(main.from, main.to);
        const to = Math.max(main.from, main.to);
        const caret = from + text.length;
        view.dispatch({
          changes: { from, to, insert: text },
          selection: { anchor: caret },
          effects: EditorView.scrollIntoView(caret, { y: 'nearest' }),
        });
        view.focus();
      },
      replaceRange(from: number, to: number, text: string) {
        const view = viewRef.current;
        if (!view || latestPropsRef.current.readOnly) return;
        const docLen = view.state.doc.length;
        const safeFrom = Math.max(0, Math.min(docLen, from));
        const safeTo = Math.max(safeFrom, Math.min(docLen, to));
        const caret = safeFrom + text.length;
        view.dispatch({
          changes: { from: safeFrom, to: safeTo, insert: text },
          selection: { anchor: caret },
          effects: EditorView.scrollIntoView(caret, { y: 'center' }),
        });
        view.focus();
      },
      selectAndScrollTo(from: number, to: number, shouldFocus = true) {
        const view = viewRef.current;
        if (!view) return;
        const docLen = view.state.doc.length;
        const safeFrom = Math.max(0, Math.min(docLen, from));
        const safeTo = Math.max(safeFrom, Math.min(docLen, to));
        view.dispatch({
          selection: { anchor: safeFrom, head: safeTo },
          effects: EditorView.scrollIntoView(safeFrom, { y: 'center' }),
        });
        if (shouldFocus) {
          view.focus();
        }
      },
      getPositionTop(pos: number) {
        const view = viewRef.current;
        const scroller = scrollContainerRef.current;
        if (!view || !scroller) return null;
        return measurePosGeometry(view, scroller, pos, pos)?.top ?? null;
      },
      focus() {
        viewRef.current?.focus();
      },
      getFreeCursorSnapshot(visibleBottomLimit?: number): FreeCursorSessionSnapshot | null {
        const view = viewRef.current;
        const host = hostRef.current;
        const scroller = scrollContainerRef.current;
        if (!view || !host || !scroller || latestPropsRef.current.readOnly || !view.hasFocus) {
          return null;
        }
        const main = view.state.selection.main;
        const focusPos = main.head;
        const anchorPos = main.anchor;
        const hadSelection = main.from !== main.to;
        let coords: { left: number; right: number; top: number; bottom: number } | null = null;
        try {
          coords = view.coordsAtPos(focusPos, main.assoc || 1) ?? view.coordsAtPos(focusPos);
        } catch {
          coords = null;
        }
        if (!coords) return null;

        const scrollRect = scroller.getBoundingClientRect();
        const contentRect = view.contentDOM.getBoundingClientRect();
        const vvBottom =
          typeof window !== 'undefined'
            ? window.visualViewport
              ? window.visualViewport.offsetTop + window.visualViewport.height
              : window.innerHeight
            : scrollRect.bottom;
        const bounds: FreeCursorBounds = {
          left: Math.max(scrollRect.left, contentRect.left),
          right: Math.min(scrollRect.right, contentRect.right),
          top: scrollRect.top,
          bottom: Math.min(scrollRect.bottom, vvBottom, visibleBottomLimit ?? Infinity),
        };
        if (!isCaretVisibleInBounds(coords.top, coords.bottom, bounds)) {
          return null;
        }
        const rawHeight = coords.bottom - coords.top;
        const height =
          Number.isFinite(rawHeight) && rawHeight >= 10
            ? rawHeight
            : Math.max(16, view.defaultLineHeight || 22);
        const clamped = clampFreeCursorPoint(
          { x: coords.left, y: coords.top },
          bounds,
          height,
        );
        return {
          x: clamped.x,
          y: clamped.y,
          height,
          bounds,
          hadSelection,
          focusPos,
          anchorPos,
        };
      },
      setFreeCursorHidden(hidden: boolean) {
        const host = hostRef.current;
        if (!host) return;
        host.classList.toggle('arc-free-cursor-dragging', hidden);
      },
      commitFreeCursorAtClientPoint(clientX: number, clientY: number, fallbackPos?: number) {
        const view = viewRef.current;
        if (!view) return;
        let rawPos: number | null = null;
        try {
          rawPos = view.posAtCoords({ x: clientX, y: clientY }, false);
          if (rawPos === null) {
            const contentRect = view.contentDOM.getBoundingClientRect();
            if (contentRect.width > 2 && contentRect.height > 2) {
              const clampedX = Math.max(
                contentRect.left + 1,
                Math.min(contentRect.right - 1, clientX),
              );
              const clampedY = Math.max(
                contentRect.top + 1,
                Math.min(contentRect.bottom - 1, clientY),
              );
              rawPos = view.posAtCoords({ x: clampedX, y: clampedY }, false);
            }
          }
        } catch {
          rawPos = null;
        }
        const targetPos = Math.max(
          0,
          Math.min(
            view.state.doc.length,
            rawPos ?? fallbackPos ?? view.state.selection.main.head,
          ),
        );
        view.dispatch({
          selection: { anchor: targetPos, head: targetPos },
        });
        if (!view.hasFocus) {
          view.focus();
        }
      },
      collapseFreeCursorToPos(pos: number) {
        const view = viewRef.current;
        if (!view) return;
        const targetPos = Math.max(0, Math.min(view.state.doc.length, pos));
        view.dispatch({
          selection: { anchor: targetPos, head: targetPos },
        });
        if (!view.hasFocus) {
          view.focus();
        }
      },
      restoreFreeCursorSelection(anchor: number, head: number) {
        const view = viewRef.current;
        if (!view) return;
        const docLen = view.state.doc.length;
        const safeAnchor = Math.max(0, Math.min(docLen, anchor));
        const safeHead = Math.max(0, Math.min(docLen, head));
        const main = view.state.selection.main;
        if (main.anchor !== safeAnchor || main.head !== safeHead) {
          view.dispatch({
            selection: { anchor: safeAnchor, head: safeHead },
          });
        }
        if (!view.hasFocus) {
          view.focus();
        }
      },
    }),
    [scrollContainerRef],
  );

  const measureAnchors = useCallback((reason: 'scroll' | 'layout' = 'layout') => {
    const view = viewRef.current;
    const scroller = scrollContainerRef.current;
    if (!view || !scroller) return;

    const anns = latestPropsRef.current.annotations;
    const hoveredId = latestPropsRef.current.hoveredAnnotationId;
    const selectedId = latestPropsRef.current.selectedAnnotationId;

    if (anns.length === 0) {
      if (Object.keys(anchorCacheRef.current).length > 0) {
        anchorCacheRef.current = {};
        latestPropsRef.current.onAnchorsMeasured({});
      }
      return;
    }

    const docLen = view.state.doc.length;
    const rects = readLayoutRects(view, scroller);
    const vp = view.viewport;
    const vpFrom = Math.max(0, vp.from - 1500);
    const vpTo = Math.min(docLen, vp.to + 1500);

    const isNearViewport = (ann: AnnotationItem): boolean => {
      if (ann.id === hoveredId || ann.id === selectedId) return true;
      const s = Math.max(0, Math.min(docLen, ann.anchorStart));
      const e = Math.max(s, Math.min(docLen, ann.anchorEnd));
      return e >= vpFrom && s <= vpTo;
    };

    if (reason === 'scroll' && Object.keys(anchorCacheRef.current).length > 0) {
      const prev = anchorCacheRef.current;
      let changed = false;
      let nextCache: Record<string, AnchorGeometry> | null = null;

      for (const ann of anns) {
        if (!isNearViewport(ann) && prev[ann.id]) continue;
        const geo = isNearViewport(ann)
          ? measurePosGeometryWithRects(view, rects, ann.anchorStart, ann.anchorEnd)
          : {
              top: estimateOffscreenAnchorTop({
                pos: ann.anchorStart,
                docLength: docLen,
                contentTop: rects.contentTop,
                contentHeight: rects.contentHeight,
              }),
              left: rects.contentLeft,
              right: Math.max(rects.contentLeft + 80, rects.contentRight - 24),
              height: 20,
            };
        if (!geo) continue;
        const old = prev[ann.id];
        if (
          !old ||
          Math.abs(old.top - geo.top) > 1 ||
          Math.abs(old.right - geo.right) > 1
        ) {
          if (!nextCache) nextCache = { ...prev };
          nextCache[ann.id] = { id: ann.id, ...geo };
          changed = true;
        }
      }

      if (changed && nextCache) {
        anchorCacheRef.current = nextCache;
        latestPropsRef.current.onAnchorsMeasured(nextCache);
      }
      return;
    }

    const prev = anchorCacheRef.current;
    const geometries: Record<string, AnchorGeometry> = {};
    const prevCount = Object.keys(prev).length;
    let nextCount = 0;
    let changed = false;

    for (const ann of anns) {
      const geo = isNearViewport(ann)
        ? measurePosGeometryWithRects(view, rects, ann.anchorStart, ann.anchorEnd)
        : {
            top: estimateOffscreenAnchorTop({
              pos: ann.anchorStart,
              docLength: docLen,
              contentTop: rects.contentTop,
              contentHeight: rects.contentHeight,
            }),
            left: rects.contentLeft,
            right: Math.max(rects.contentLeft + 80, rects.contentRight - 24),
            height: 20,
          };
      if (!geo) continue;
      geometries[ann.id] = { id: ann.id, ...geo };
      nextCount += 1;
      const old = prev[ann.id];
      if (
        !old ||
        Math.abs(old.top - geo.top) > 1 ||
        Math.abs(old.right - geo.right) > 1
      ) {
        changed = true;
      }
    }

    if (changed || prevCount !== nextCount) {
      anchorCacheRef.current = geometries;
      latestPropsRef.current.onAnchorsMeasured(geometries);
    }
  }, [scrollContainerRef]);

  const scheduleMeasureAnchors = useCallback(
    (reason: 'scroll' | 'layout' = 'layout') => {
      if (pendingMeasureReasonRef.current !== 'layout') {
        pendingMeasureReasonRef.current = reason;
      }
      if (measureRafRef.current !== null) return;
      measureRafRef.current = requestAnimationFrame(() => {
        measureRafRef.current = null;
        const r = pendingMeasureReasonRef.current ?? 'layout';
        pendingMeasureReasonRef.current = null;
        measureAnchors(r);
      });
    },
    [measureAnchors],
  );

  useEffect(() => {
    if (!hostRef.current) return;

    // Exclude built-in Ctrl+Z/Y from CodeMirror so our unified CommandHistory handles Undo/Redo globally
    const filteredKeymap = defaultKeymap.filter(
      (k) => k.key !== 'Mod-z' && k.key !== 'Mod-y' && k.key !== 'Mod-Shift-z',
    );

    const caretTheme = EditorView.theme({
      '& .cm-content': {
        caretColor: 'var(--arc-caret-color)',
      },
      '&.cm-focused .cm-cursor': {
        borderLeftColor: 'var(--arc-caret-color)',
      },
      '& .cm-dropCursor': {
        borderLeftColor: 'var(--arc-caret-color)',
      },
    });

    const view = new EditorView({
      state: EditorState.create({
        doc: value,
        extensions: [
          markdown(),
          EditorView.lineWrapping,
          caretTheme,
          EditorState.readOnly.of(readOnly),
          keymap.of(filteredKeymap),
          annotationDecoField,
          EditorView.updateListener.of((update) => {
            if (update.docChanged) {
              latestPropsRef.current.onChange(update.state.doc.toString());
            }
            if (update.selectionSet || update.docChanged) {
              const info = extractSelectionInfo(update.state);
              const selSig = `${info.from}:${info.to}:${info.paragraphStart}:${info.paragraphEnd}:${info.currentParagraph.length}`;
              if (selSig !== lastSelSigRef.current) {
                lastSelSigRef.current = selSig;
                latestPropsRef.current.onSelectionChange?.(info);
              }
            }
            if (update.docChanged || update.geometryChanged) {
              scheduleMeasureAnchors('layout');
            } else if (update.viewportChanged) {
              scheduleMeasureAnchors('scroll');
            }
          }),
          EditorView.domEventHandlers({
            mousemove(event) {
              const target = event.target as HTMLElement | null;
              const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
              const id = annEl?.getAttribute('data-ann-id') ?? null;
              if (id !== latestPropsRef.current.hoveredAnnotationId) {
                latestPropsRef.current.onHoverAnnotation(id);
              }
            },
            mouseleave() {
              if (latestPropsRef.current.hoveredAnnotationId !== null) {
                latestPropsRef.current.onHoverAnnotation(null);
              }
            },
            mousedown(event) {
              const target = event.target as HTMLElement | null;
              const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
              const id = annEl?.getAttribute('data-ann-id');
              if (id) {
                latestPropsRef.current.onClickAnnotation(id);
              }
            },
            contextmenu(event) {
              if (!latestPropsRef.current.onLongPressMenu) return;
              // Allow native Android/iOS touch selection & handles; intercept only desktop right-click
              if (typeof navigator !== 'undefined' && navigator.maxTouchPoints > 0) return;
              event.preventDefault();
              const target = event.target as HTMLElement | null;
              const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
              const id = annEl?.getAttribute('data-ann-id') ?? null;
              latestPropsRef.current.onLongPressMenu({
                x: event.clientX,
                y: event.clientY,
                annotationId: id,
              });
            },
          }),
        ],
      }),
      parent: hostRef.current,
    });

    const hostEl = hostRef.current;
    let longPressTimer: number | null = null;
    let startX = 0;
    let startY = 0;
    const clearLp = () => {
      if (longPressTimer !== null) {
        window.clearTimeout(longPressTimer);
        longPressTimer = null;
      }
    };
    const onPointerDownLp = (e: PointerEvent) => {
      if (e.button !== 0 && e.pointerType === 'mouse') return;
      if (!latestPropsRef.current.onLongPressMenu) return;
      // Do not hijack native cursor/selection handle dragging when text is already selected
      const sel = view.state.selection.main;
      const domSel = typeof window !== 'undefined' ? window.getSelection()?.toString() ?? '' : '';
      if (sel.from !== sel.to || domSel.length > 0) {
        clearLp();
        return;
      }
      clearLp();
      startX = e.clientX;
      startY = e.clientY;
      const target = e.target as HTMLElement | null;
      const annEl = target?.closest('[data-ann-id]') as HTMLElement | null;
      const annId = annEl?.getAttribute('data-ann-id') ?? null;
      longPressTimer = window.setTimeout(() => {
        longPressTimer = null;
        const curSel = view.state.selection.main;
        const curDomSel = typeof window !== 'undefined' ? window.getSelection()?.toString() ?? '' : '';
        if (curSel.from !== curSel.to || curDomSel.length > 0) return;
        latestPropsRef.current.onLongPressMenu?.({
          x: startX,
          y: startY,
          annotationId: annId,
        });
      }, 480);
    };
    const onPointerMoveLp = (e: PointerEvent) => {
      if (longPressTimer === null) return;
      if (Math.hypot(e.clientX - startX, e.clientY - startY) > 8) {
        clearLp();
      }
    };
    document.addEventListener('selectionchange', clearLp);
    hostEl.addEventListener('pointerdown', onPointerDownLp, { passive: true });
    hostEl.addEventListener('pointermove', onPointerMoveLp, { passive: true });
    hostEl.addEventListener('pointerup', clearLp, { passive: true });
    hostEl.addEventListener('pointercancel', clearLp, { passive: true });

    viewRef.current = view;
    const initSel = extractSelectionInfo(view.state);
    lastSelSigRef.current = `${initSel.from}:${initSel.to}:${initSel.paragraphStart}:${initSel.paragraphEnd}:${initSel.currentParagraph.length}`;
    latestPropsRef.current.onSelectionChange?.(initSel);
    view.dispatch({
      effects: setDecorationsPayload.of({
        annotations,
        hoveredId: hoveredAnnotationId,
        selectedId: selectedAnnotationId,
      }),
    });
    scheduleMeasureAnchors('layout');

    return () => {
      clearLp();
      document.removeEventListener('selectionchange', clearLp);
      hostEl.removeEventListener('pointerdown', onPointerDownLp);
      hostEl.removeEventListener('pointermove', onPointerMoveLp);
      hostEl.removeEventListener('pointerup', clearLp);
      hostEl.removeEventListener('pointercancel', clearLp);
      view.destroy();
      viewRef.current = null;
    };
    // Re-create only on readOnly toggle; text & annotations sync below
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [readOnly]);

  // Single reused ResizeObserver + passive scroll listener for viewport-nearby anchor measurement
  useEffect(() => {
    const scroller = scrollContainerRef.current;
    const hostEl = hostRef.current;
    const onScroll = () => scheduleMeasureAnchors('scroll');
    scroller?.addEventListener('scroll', onScroll, { passive: true });

    let ro: ResizeObserver | null = null;
    if (typeof ResizeObserver !== 'undefined') {
      ro = new ResizeObserver(() => scheduleMeasureAnchors('layout'));
      if (scroller) ro.observe(scroller);
      if (hostEl) ro.observe(hostEl);
    }

    return () => {
      scroller?.removeEventListener('scroll', onScroll);
      ro?.disconnect();
      if (measureRafRef.current !== null) {
        cancelAnimationFrame(measureRafRef.current);
        measureRafRef.current = null;
      }
    };
  }, [scrollContainerRef, scheduleMeasureAnchors]);

  // Sync external text changes (Undo/Redo, format switch, accept revision)
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    const current = view.state.doc.toString();
    if (current !== value) {
      view.dispatch({
        changes: { from: 0, to: current.length, insert: value },
      });
    }
  }, [value]);

  // Sync annotation highlights & hover/selected state
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    view.dispatch({
      effects: setDecorationsPayload.of({
        annotations,
        hoveredId: hoveredAnnotationId,
        selectedId: selectedAnnotationId,
      }),
    });
    const layoutChanged =
      prevLayoutKeyRef.current.annotations !== annotations ||
      prevLayoutKeyRef.current.typographyKey !== typographyKey;
    prevLayoutKeyRef.current = { annotations, typographyKey };
    scheduleMeasureAnchors(layoutChanged ? 'layout' : 'scroll');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [annotations, hoveredAnnotationId, selectedAnnotationId, typographyKey]);

  return <div ref={hostRef} />;
});

DocumentEditor.displayName = 'DocumentEditor';
