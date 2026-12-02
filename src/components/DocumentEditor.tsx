import React, { useCallback, useEffect, useImperativeHandle, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { EditorState, StateEffect, StateField, RangeSetBuilder } from '@codemirror/state';
import {
  EditorView,
  Decoration,
  WidgetType,
  type DecorationSet,
  keymap,
} from '@codemirror/view';
import { markdown } from '@codemirror/lang-markdown';
import { defaultKeymap } from '@codemirror/commands';
import { estimateOffscreenAnchorTop } from '../core/annotationLayout';
import {
  applyQuickFormatEdit,
  type QuickFormatCommandId,
  type QuickFormatOptions,
} from '../core/quickFormat';
import {
  type FreeCursorBounds,
  type FreeCursorSessionSnapshot,
  clampFreeCursorPoint,
  isCaretVisibleInBounds,
} from '../core/freeCursor';
import {
  createDefaultSectionConfig,
  createDefaultTocConfig,
  extractDocumentHeadingsForToc,
  formatPageNumberSample,
  parseStructureAnchorLine,
} from '../core/ooxml/documentLayoutEngine';
import type {
  AnnotationItem,
  DocumentLayoutSidecar,
  DocxSectionBreakType,
  EditorFormat,
} from '../types/archive';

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
  applyQuickFormat: (
    commandId: QuickFormatCommandId,
    format: EditorFormat,
    options?: QuickFormatOptions,
  ) => void;
  replaceRange: (from: number, to: number, text: string) => void;
  selectAndScrollTo: (from: number, to: number, shouldFocus?: boolean) => void;
  getPositionTop: (pos: number) => number | null;
  focus: () => void;
  getFreeCursorSnapshot: (visibleBottomLimit?: number) => FreeCursorSessionSnapshot | null;
  setFreeCursorHidden: (hidden: boolean) => void;
  commitFreeCursorAtClientPoint: (clientX: number, clientY: number, fallbackPos?: number) => void;
  collapseFreeCursorToPos: (pos: number) => void;
  restoreFreeCursorSelection: (anchor: number, head: number) => void;
  requestLayoutMeasure: () => void;
}

interface DocumentEditorProps {
  value: string;
  format: EditorFormat;
  readOnly: boolean;
  isZh?: boolean;
  typographyKey?: string;
  annotations: AnnotationItem[];
  layoutSidecar?: DocumentLayoutSidecar;
  hoveredAnnotationId: string | null;
  selectedAnnotationId?: string | null;
  aiInlineRevisionEnabled?: boolean;
  aiInlineBlockRange?: { from: number; to: number; id: string } | null;
  renderAiInlineCard?: () => React.ReactNode;
  onChange: (nextText: string) => void;
  onHoverAnnotation: (id: string | null) => void;
  onClickAnnotation: (id: string) => void;
  onEditStructureAnchor?: (target: { kind: 'section-break' | 'toc'; id: string }) => void;
  onDeleteStructureAnchor?: (from: number, to: number) => void;
  onLongPressMenu?: (info: {
    x: number;
    y: number;
    annotationId: string | null;
    hasSelection?: boolean;
    selectedText?: string;
    selectionFrom?: number;
    selectionTo?: number;
  }) => void;
  onSelectionCapsuleTrigger?: (info: {
    x: number;
    y: number;
    annotationId: string | null;
    hasSelection: boolean;
    selectedText: string;
    selectionFrom: number;
    selectionTo: number;
  }) => void;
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

interface StructureWidgetCallbacks {
  onEdit?: (target: { kind: 'section-break' | 'toc'; id: string }) => void;
  onDelete?: (from: number, to: number) => void;
}

const setStructurePayload = StateEffect.define<{
  layoutSidecar?: DocumentLayoutSidecar;
  format: EditorFormat;
  isZh: boolean;
  readOnly: boolean;
  callbacksRef: React.MutableRefObject<StructureWidgetCallbacks>;
}>();

function breakTypeLabel(bt: DocxSectionBreakType | undefined, isZh: boolean): string {
  switch (bt) {
    case 'continuous':
      return isZh ? '连续' : 'Continuous';
    case 'evenPage':
      return isZh ? '偶数页' : 'Even Page';
    case 'oddPage':
      return isZh ? '奇数页' : 'Odd Page';
    default:
      return isZh ? '下一页' : 'Next Page';
  }
}

class PageBreakWidget extends WidgetType {
  constructor(
    readonly from: number,
    readonly to: number,
    readonly isZh: boolean,
    readonly readOnly: boolean,
    readonly callbacksRef: React.MutableRefObject<StructureWidgetCallbacks>,
  ) {
    super();
  }

  eq(other: PageBreakWidget): boolean {
    return (
      other.from === this.from &&
      other.to === this.to &&
      other.isZh === this.isZh &&
      other.readOnly === this.readOnly
    );
  }

  toDOM(): HTMLElement {
    const wrap = document.createElement('div');
    wrap.className = 'cm-arc-struct-divider cm-arc-struct-page-break';
    wrap.setAttribute('contenteditable', 'false');

    const lineL = document.createElement('span');
    lineL.className = 'cm-arc-struct-line';
    const pill = document.createElement('span');
    pill.className = 'cm-arc-struct-pill';
    pill.textContent = this.isZh ? '分页符 · Page Break' : 'Page Break';

    const lineR = document.createElement('span');
    lineR.className = 'cm-arc-struct-line';

    wrap.appendChild(lineL);
    wrap.appendChild(pill);
    wrap.appendChild(lineR);

    if (!this.readOnly) {
      const delBtn = document.createElement('button');
      delBtn.type = 'button';
      delBtn.className = 'cm-arc-struct-del';
      delBtn.title = this.isZh ? '删除分页符' : 'Remove Page Break';
      delBtn.textContent = '×';
      delBtn.addEventListener('mousedown', (e) => e.preventDefault());
      delBtn.addEventListener('click', (e) => {
        e.preventDefault();
        e.stopPropagation();
        this.callbacksRef.current.onDelete?.(this.from, this.to);
      });
      wrap.appendChild(delBtn);
    }

    return wrap;
  }

  ignoreEvent(): boolean {
    return true;
  }
}

class SectionBreakWidget extends WidgetType {
  constructor(
    readonly from: number,
    readonly to: number,
    readonly sectionId: string,
    readonly summary: string,
    readonly isZh: boolean,
    readonly readOnly: boolean,
    readonly callbacksRef: React.MutableRefObject<StructureWidgetCallbacks>,
  ) {
    super();
  }

  eq(other: SectionBreakWidget): boolean {
    return (
      other.from === this.from &&
      other.to === this.to &&
      other.sectionId === this.sectionId &&
      other.summary === this.summary &&
      other.isZh === this.isZh &&
      other.readOnly === this.readOnly
    );
  }

  toDOM(): HTMLElement {
    const wrap = document.createElement('div');
    wrap.className = 'cm-arc-struct-divider cm-arc-struct-section-break';
    wrap.setAttribute('contenteditable', 'false');

    const lineL = document.createElement('span');
    lineL.className = 'cm-arc-struct-line is-double';

    const pillBtn = document.createElement('button');
    pillBtn.type = 'button';
    pillBtn.className = 'cm-arc-struct-pill is-interactive';
    pillBtn.textContent = this.summary;
    pillBtn.title = this.isZh ? '点击配置此分节与页眉页脚' : 'Configure section, headers & page numbers';
    pillBtn.addEventListener('mousedown', (e) => e.preventDefault());
    pillBtn.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      this.callbacksRef.current.onEdit?.({ kind: 'section-break', id: this.sectionId });
    });

    const lineR = document.createElement('span');
    lineR.className = 'cm-arc-struct-line is-double';

    wrap.appendChild(lineL);
    wrap.appendChild(pillBtn);
    wrap.appendChild(lineR);

    if (!this.readOnly) {
      const delBtn = document.createElement('button');
      delBtn.type = 'button';
      delBtn.className = 'cm-arc-struct-del';
      delBtn.title = this.isZh ? '删除分节符' : 'Remove Section Break';
      delBtn.textContent = '×';
      delBtn.addEventListener('mousedown', (e) => e.preventDefault());
      delBtn.addEventListener('click', (e) => {
        e.preventDefault();
        e.stopPropagation();
        this.callbacksRef.current.onDelete?.(this.from, this.to);
      });
      wrap.appendChild(delBtn);
    }

    return wrap;
  }

  ignoreEvent(): boolean {
    return true;
  }
}

class TocCardWidget extends WidgetType {
  constructor(
    readonly from: number,
    readonly to: number,
    readonly tocId: string,
    readonly title: string,
    readonly levelBadge: string,
    readonly headingPreviews: Array<{ level: number; text: string }>,
    readonly sig: string,
    readonly isZh: boolean,
    readonly readOnly: boolean,
    readonly callbacksRef: React.MutableRefObject<StructureWidgetCallbacks>,
  ) {
    super();
  }

  eq(other: TocCardWidget): boolean {
    return (
      other.from === this.from &&
      other.to === this.to &&
      other.tocId === this.tocId &&
      other.sig === this.sig &&
      other.isZh === this.isZh &&
      other.readOnly === this.readOnly
    );
  }

  toDOM(): HTMLElement {
    const card = document.createElement('div');
    card.className = 'cm-arc-struct-toc-card';
    card.setAttribute('contenteditable', 'false');

    const header = document.createElement('div');
    header.className = 'cm-arc-struct-toc-header';

    const titleWrap = document.createElement('div');
    titleWrap.className = 'cm-arc-struct-toc-title-wrap';
    const titleEl = document.createElement('strong');
    titleEl.textContent = this.title;
    const badge = document.createElement('span');
    badge.className = 'cm-arc-struct-toc-badge';
    badge.textContent = this.levelBadge;
    titleWrap.appendChild(titleEl);
    titleWrap.appendChild(badge);

    const actions = document.createElement('div');
    actions.className = 'cm-arc-struct-toc-actions';
    const cfgBtn = document.createElement('button');
    cfgBtn.type = 'button';
    cfgBtn.className = 'cm-arc-struct-toc-btn';
    cfgBtn.textContent = this.isZh ? '配置目录' : 'Configure TOC';
    cfgBtn.addEventListener('mousedown', (e) => e.preventDefault());
    cfgBtn.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      this.callbacksRef.current.onEdit?.({ kind: 'toc', id: this.tocId });
    });
    actions.appendChild(cfgBtn);

    if (!this.readOnly) {
      const delBtn = document.createElement('button');
      delBtn.type = 'button';
      delBtn.className = 'cm-arc-struct-del';
      delBtn.title = this.isZh ? '删除目录' : 'Remove TOC';
      delBtn.textContent = '×';
      delBtn.addEventListener('mousedown', (e) => e.preventDefault());
      delBtn.addEventListener('click', (e) => {
        e.preventDefault();
        e.stopPropagation();
        this.callbacksRef.current.onDelete?.(this.from, this.to);
      });
      actions.appendChild(delBtn);
    }

    header.appendChild(titleWrap);
    header.appendChild(actions);
    card.appendChild(header);

    const list = document.createElement('div');
    list.className = 'cm-arc-struct-toc-list';
    if (this.headingPreviews.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'cm-arc-struct-toc-empty';
      empty.textContent = this.isZh
        ? '暂无匹配标题，导出 Word 后可自动更新目录域'
        : 'No matching headings yet · Word updates TOC field automatically';
      list.appendChild(empty);
    } else {
      for (const h of this.headingPreviews) {
        const row = document.createElement('div');
        row.className = 'cm-arc-struct-toc-row';
        row.style.paddingLeft = `${Math.max(0, h.level - 1) * 14}px`;
        const lbl = document.createElement('span');
        lbl.className = 'cm-arc-struct-toc-row-text';
        lbl.textContent = h.text;
        const dots = document.createElement('span');
        dots.className = 'cm-arc-struct-toc-dots';
        const pg = document.createElement('span');
        pg.className = 'cm-arc-struct-toc-pg';
        pg.textContent = '••';
        row.appendChild(lbl);
        row.appendChild(dots);
        row.appendChild(pg);
        list.appendChild(row);
      }
    }
    card.appendChild(list);

    return card;
  }

  ignoreEvent(): boolean {
    return true;
  }
}

interface StructureFieldConfig {
  layoutSidecar?: DocumentLayoutSidecar;
  format: EditorFormat;
  isZh: boolean;
  readOnly: boolean;
  callbacksRef: React.MutableRefObject<StructureWidgetCallbacks>;
}

function buildStructureDecorations(
  state: EditorState,
  cfg: StructureFieldConfig,
): DecorationSet {
  const builder = new RangeSetBuilder<Decoration>();
  const doc = state.doc;
  const fullText = doc.toString();
  const headings = extractDocumentHeadingsForToc(fullText, cfg.format, 1, 6);

  for (let ln = 1; ln <= doc.lines; ln++) {
    const line = doc.line(ln);
    const parsed = parseStructureAnchorLine(line.text);
    if (!parsed) continue;

    if (parsed.kind === 'page-break') {
      builder.add(
        line.from,
        line.to,
        Decoration.replace({
          widget: new PageBreakWidget(
            line.from,
            line.to,
            cfg.isZh,
            cfg.readOnly,
            cfg.callbacksRef,
          ),
        }),
      );
    } else if (parsed.kind === 'section-break') {
      const secId = parsed.id || 'sec-2';
      const sec =
        cfg.layoutSidecar?.sections.find((s) => s.id === secId) ??
        createDefaultSectionConfig(secId, { breakType: parsed.breakType ?? 'nextPage' });
      const btLabel = breakTypeLabel(sec.breakType ?? parsed.breakType, cfg.isZh);
      const orientLabel =
        sec.orientation === 'landscape'
          ? cfg.isZh
            ? '横向'
            : 'Landscape'
          : cfg.isZh
            ? '纵向'
            : 'Portrait';
      const pnLabel = !sec.pageNumber.enabled || sec.pageNumber.format === 'none'
        ? cfg.isZh
          ? '无页码'
          : 'No page#'
        : `${formatPageNumberSample(sec.pageNumber.format, sec.pageNumber.startAt)}${
            sec.pageNumber.restartNumbering ? (cfg.isZh ? '(重起)' : '(restart)') : ''
          }`;
      const linkLabel = sec.linkToPrevious
        ? cfg.isZh
          ? '同前节'
          : 'Linked'
        : cfg.isZh
          ? '独立页眉页脚'
          : 'Independent';
      const summary = `${
        cfg.isZh ? '分节符' : 'Section'
      } (${btLabel}) · ${orientLabel} · ${pnLabel} · ${linkLabel} ⚙`;
      builder.add(
        line.from,
        line.to,
        Decoration.replace({
          widget: new SectionBreakWidget(
            line.from,
            line.to,
            secId,
            summary,
            cfg.isZh,
            cfg.readOnly,
            cfg.callbacksRef,
          ),
        }),
      );
    } else if (parsed.kind === 'toc') {
      const tocId = parsed.id || 'toc-1';
      const toc =
        cfg.layoutSidecar?.tocBlocks.find((t) => t.id === tocId) ??
        createDefaultTocConfig(tocId, cfg.isZh);
      const lo = parsed.minLevel ?? toc.minLevel;
      const hi = parsed.maxLevel ?? toc.maxLevel;
      const matchedHeadings = headings
        .filter((h) => h.level >= lo && h.level <= hi)
        .slice(0, 5)
        .map((h) => ({ level: h.level, text: h.text }));
      const levelBadge = `H${lo}–H${hi}`;
      const sig = `${toc.title}|${levelBadge}|${matchedHeadings.map((m) => `${m.level}:${m.text}`).join(';')}`;
      builder.add(
        line.from,
        line.to,
        Decoration.replace({
          widget: new TocCardWidget(
            line.from,
            line.to,
            tocId,
            toc.title || (cfg.isZh ? '目录' : 'Table of Contents'),
            levelBadge,
            matchedHeadings,
            sig,
            cfg.isZh,
            cfg.readOnly,
            cfg.callbacksRef,
          ),
        }),
      );
    }
  }

  return builder.finish();
}

const structureConfigField = StateField.define<StructureFieldConfig>({
  create() {
    return {
      format: 'markdown',
      isZh: true,
      readOnly: false,
      callbacksRef: { current: {} },
    };
  },
  update(val, tr) {
    for (const eff of tr.effects) {
      if (eff.is(setStructurePayload)) {
        return eff.value;
      }
    }
    return val;
  },
});

const structureDecoField = StateField.define<DecorationSet>({
  create(state) {
    return buildStructureDecorations(state, state.field(structureConfigField));
  },
  update(decos, tr) {
    const hasEffect = tr.effects.some((e) => e.is(setStructurePayload));
    if (hasEffect || tr.docChanged) {
      return buildStructureDecorations(tr.state, tr.state.field(structureConfigField));
    }
    return decos;
  },
  provide: (f) => EditorView.decorations.from(f),
});

interface AiInlineSlotPayload {
  range: { from: number; to: number; id: string } | null;
  onMountSlot: (el: HTMLDivElement | null) => void;
}

const setAiInlineSlotPayload = StateEffect.define<AiInlineSlotPayload>();

class AiInlineSlotWidget extends WidgetType {
  constructor(
    private readonly id: string,
    private readonly onMountSlot: (el: HTMLDivElement | null) => void,
  ) {
    super();
  }

  eq(other: WidgetType): boolean {
    return other instanceof AiInlineSlotWidget && other.id === this.id;
  }

  toDOM(): HTMLElement {
    const el = document.createElement('div');
    el.className = 'arc-ai-rev-cm-slot';
    el.setAttribute('data-ai-rev-slot', this.id);
    this.onMountSlot(el);
    return el;
  }

  destroy(): void {
    this.onMountSlot(null);
  }

  ignoreEvent(): boolean {
    return true;
  }
}

const aiInlineSlotField = StateField.define<DecorationSet>({
  create() {
    return Decoration.none;
  },
  update(decos, tr) {
    for (const eff of tr.effects) {
      if (eff.is(setAiInlineSlotPayload)) {
        const { range, onMountSlot } = eff.value;
        if (!range) return Decoration.none;
        const docLen = tr.state.doc.length;
        const from = Math.max(0, Math.min(docLen, range.from));
        const to = Math.max(from, Math.min(docLen, range.to));
        if (to <= from) return Decoration.none;
        const builder = new RangeSetBuilder<Decoration>();
        builder.add(
          from,
          to,
          Decoration.replace({
            widget: new AiInlineSlotWidget(range.id, onMountSlot),
            block: true,
          }),
        );
        return builder.finish();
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
  format,
  readOnly,
  isZh = true,
  typographyKey,
  annotations,
  layoutSidecar,
  hoveredAnnotationId,
  selectedAnnotationId = null,
  aiInlineRevisionEnabled = true,
  aiInlineBlockRange = null,
  renderAiInlineCard,
  onChange,
  onHoverAnnotation,
  onClickAnnotation,
  onEditStructureAnchor,
  onDeleteStructureAnchor,
  onLongPressMenu,
  onSelectionCapsuleTrigger,
  onAnchorsMeasured,
  onSelectionChange,
  scrollContainerRef,
}, ref) => {
  const hostRef = useRef<HTMLDivElement>(null);
  const viewRef = useRef<EditorView | null>(null);
  const [aiSlotNode, setAiSlotNode] = useState<HTMLDivElement | null>(null);
  const suppressNextCapsuleRef = useRef(false);
  const pointerDownInsideRef = useRef(false);
  const selectionCapsuleTimerRef = useRef<number | null>(null);
  const lastTriggeredSelRef = useRef<string>('');
  const structureCallbacksRef = useRef<StructureWidgetCallbacks>({
    onEdit: onEditStructureAnchor,
    onDelete: onDeleteStructureAnchor,
  });
  structureCallbacksRef.current = {
    onEdit: onEditStructureAnchor,
    onDelete: onDeleteStructureAnchor,
  };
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
    aiInlineRevisionEnabled,
    aiInlineBlockRange,
    onChange,
    onHoverAnnotation,
    onClickAnnotation,
    onLongPressMenu,
    onSelectionCapsuleTrigger,
    onAnchorsMeasured,
    onSelectionChange,
  });
  latestPropsRef.current = {
    readOnly,
    annotations,
    hoveredAnnotationId,
    selectedAnnotationId,
    aiInlineRevisionEnabled,
    aiInlineBlockRange,
    onChange,
    onHoverAnnotation,
    onClickAnnotation,
    onLongPressMenu,
    onSelectionCapsuleTrigger,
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
      applyQuickFormat(
        commandId: QuickFormatCommandId,
        format: EditorFormat,
        options?: QuickFormatOptions,
      ) {
        const view = viewRef.current;
        if (!view || latestPropsRef.current.readOnly) return;
        const docText = view.state.doc.toString();
        const main = view.state.selection.main;
        const from = Math.min(main.from, main.to);
        const to = Math.max(main.from, main.to);
        const result = applyQuickFormatEdit(docText, from, to, commandId, format, options);
        if (result.text === docText && result.selectionStart === from && result.selectionEnd === to) {
          view.focus();
          return;
        }
        view.dispatch({
          changes: { from: 0, to: docText.length, insert: result.text },
          selection: { anchor: result.selectionStart, head: result.selectionEnd },
          effects: EditorView.scrollIntoView(result.selectionEnd, { y: 'nearest' }),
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
        suppressNextCapsuleRef.current = true;
        view.dispatch({
          selection: { anchor: safeFrom, head: safeTo },
          effects: EditorView.scrollIntoView(safeFrom, { y: 'center' }),
        });
        requestAnimationFrame(() => {
          suppressNextCapsuleRef.current = false;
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
      requestLayoutMeasure() {
        const view = viewRef.current;
        view?.requestMeasure();
        scheduleMeasureAnchors('layout');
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
          structureConfigField.init(() => ({
            layoutSidecar,
            format,
            isZh,
            readOnly,
            callbacksRef: structureCallbacksRef,
          })),
          structureDecoField,
          aiInlineSlotField,
          EditorView.atomicRanges.of((v) => v.state.field(aiInlineSlotField)),
          EditorState.changeFilter.of((tr) => {
            const activeRange = latestPropsRef.current.aiInlineBlockRange;
            if (!activeRange || !tr.docChanged) return true;
            // Allow full-doc programmatic sync / replacement while blocking user edits inside locked AI range
            let touchesLocked = false;
            tr.changes.iterChangedRanges((fromA, toA) => {
              if (fromA === 0 && toA === tr.startState.doc.length) return;
              if (fromA < activeRange.to && toA > activeRange.from) {
                touchesLocked = true;
              }
            });
            return !touchesLocked;
          }),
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
              if (update.selectionSet && !update.docChanged) {
                if (selectionCapsuleTimerRef.current !== null) {
                  window.clearTimeout(selectionCapsuleTimerRef.current);
                  selectionCapsuleTimerRef.current = null;
                }
                const main = update.state.selection.main;
                const sFrom = Math.min(main.from, main.to);
                const sTo = Math.max(main.from, main.to);
                if (
                  sTo > sFrom &&
                  !pointerDownInsideRef.current &&
                  !suppressNextCapsuleRef.current &&
                  latestPropsRef.current.aiInlineRevisionEnabled &&
                  !latestPropsRef.current.readOnly &&
                  !latestPropsRef.current.aiInlineBlockRange &&
                  latestPropsRef.current.onSelectionCapsuleTrigger
                ) {
                  const sig = `${sFrom}:${sTo}`;
                  if (sig !== lastTriggeredSelRef.current) {
                    selectionCapsuleTimerRef.current = window.setTimeout(() => {
                      selectionCapsuleTimerRef.current = null;
                      const curView = viewRef.current;
                      if (!curView || pointerDownInsideRef.current || suppressNextCapsuleRef.current) return;
                      const curMain = curView.state.selection.main;
                      const curFrom = Math.min(curMain.from, curMain.to);
                      const curTo = Math.max(curMain.from, curMain.to);
                      if (curTo <= curFrom) return;
                      const selText = curView.state.doc.sliceString(curFrom, curTo);
                      if (!selText.trim()) return;
                      lastTriggeredSelRef.current = `${curFrom}:${curTo}`;
                      const coords = curView.coordsAtPos(curTo) ?? curView.coordsAtPos(curFrom);
                      if (coords) {
                        latestPropsRef.current.onSelectionCapsuleTrigger?.({
                          x: (coords.left + coords.right) * 0.5,
                          y: coords.top,
                          annotationId: null,
                          hasSelection: true,
                          selectedText: selText,
                          selectionFrom: curFrom,
                          selectionTo: curTo,
                        });
                      }
                    }, 220);
                  }
                } else if (sTo <= sFrom) {
                  lastTriggeredSelRef.current = '';
                }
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
              const main = view.state.selection.main;
              const from = Math.min(main.from, main.to);
              const to = Math.max(main.from, main.to);
              const selectedText = from !== to ? view.state.doc.sliceString(from, to) : '';
              latestPropsRef.current.onLongPressMenu({
                x: event.clientX,
                y: event.clientY,
                annotationId: id,
                hasSelection: selectedText.length > 0,
                selectedText,
                selectionFrom: from,
                selectionTo: to,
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
      if (e.button === 0 || e.pointerType !== 'mouse') {
        pointerDownInsideRef.current = true;
      }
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
    const onPointerUpLp = (e: PointerEvent) => {
      clearLp();
      pointerDownInsideRef.current = false;
      if (
        latestPropsRef.current.aiInlineRevisionEnabled &&
        !latestPropsRef.current.readOnly &&
        !latestPropsRef.current.aiInlineBlockRange &&
        latestPropsRef.current.onSelectionCapsuleTrigger &&
        !suppressNextCapsuleRef.current
      ) {
        const main = view.state.selection.main;
        const sFrom = Math.min(main.from, main.to);
        const sTo = Math.max(main.from, main.to);
        if (sTo > sFrom) {
          const selText = view.state.doc.sliceString(sFrom, sTo);
          if (selText.trim()) {
            lastTriggeredSelRef.current = `${sFrom}:${sTo}`;
            const coords = view.coordsAtPos(sTo);
            latestPropsRef.current.onSelectionCapsuleTrigger({
              x: coords ? (coords.left + coords.right) * 0.5 : e.clientX,
              y: coords ? coords.top : e.clientY,
              annotationId: null,
              hasSelection: true,
              selectedText: selText,
              selectionFrom: sFrom,
              selectionTo: sTo,
            });
          }
        }
      }
    };
    const onPointerCancelLp = () => {
      clearLp();
      pointerDownInsideRef.current = false;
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
    hostEl.addEventListener('pointerup', onPointerUpLp, { passive: true });
    hostEl.addEventListener('pointercancel', onPointerCancelLp, { passive: true });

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
      if (selectionCapsuleTimerRef.current !== null) {
        window.clearTimeout(selectionCapsuleTimerRef.current);
        selectionCapsuleTimerRef.current = null;
      }
      document.removeEventListener('selectionchange', clearLp);
      hostEl.removeEventListener('pointerdown', onPointerDownLp);
      hostEl.removeEventListener('pointermove', onPointerMoveLp);
      hostEl.removeEventListener('pointerup', onPointerUpLp);
      hostEl.removeEventListener('pointercancel', onPointerCancelLp);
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

  // Sync structure widget decorations when layoutSidecar / format / locale / readOnly change
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    view.dispatch({
      effects: setStructurePayload.of({
        layoutSidecar,
        format,
        isZh,
        readOnly,
        callbacksRef: structureCallbacksRef,
      }),
    });
  }, [layoutSidecar, format, isZh, readOnly]);

  // Sync AI inline revision block widget slot
  useEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    if (!aiInlineBlockRange) {
      setAiSlotNode(null);
    }
    view.dispatch({
      effects: setAiInlineSlotPayload.of({
        range: aiInlineBlockRange,
        onMountSlot: setAiSlotNode,
      }),
    });
    scheduleMeasureAnchors('layout');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [aiInlineBlockRange?.id, aiInlineBlockRange?.from, aiInlineBlockRange?.to]);

  return (
    <>
      <div ref={hostRef} />
      {aiSlotNode && renderAiInlineCard ? createPortal(renderAiInlineCard(), aiSlotNode) : null}
    </>
  );
});

DocumentEditor.displayName = 'DocumentEditor';
